import AlarmKit
import Foundation
import Observation
import UserNotifications

private struct PersistedMizuState: Codable {
    var settings: MizuSettings
    var wake: WakeMetadata
    var cycle: HydrationCycle
    var archivedCycles: [CycleArchive]
    var snoozeUntil: Date?
    var scheduleConfirmation: ScheduleConfirmation
}

extension PersistedMizuState {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        settings = try values.decode(MizuSettings.self, forKey: .settings)
        wake = try values.decode(WakeMetadata.self, forKey: .wake)
        cycle = try values.decode(HydrationCycle.self, forKey: .cycle)
        archivedCycles = try values.decodeIfPresent([CycleArchive].self, forKey: .archivedCycles) ?? []
        snoozeUntil = try values.decodeIfPresent(Date.self, forKey: .snoozeUntil)
        scheduleConfirmation = try values.decodeIfPresent(ScheduleConfirmation.self, forKey: .scheduleConfirmation)
            ?? ScheduleConfirmation()
    }
}

@Observable
@MainActor
final class HydrationStore {
    static let shared = HydrationStore()

    private static let storageKey = "mizu.persistedState.v1"
    private let scheduler = AlertScheduler.shared
    private let health = HealthKitManager.shared
    @ObservationIgnored private var scheduleRequest: UInt64 = 0
    @ObservationIgnored private var pendingWrites: Set<UUID> = []

    var settings: MizuSettings
    var wake: WakeMetadata
    var cycle: HydrationCycle
    var archivedCycles: [CycleArchive]
    var snoozeUntil: Date?
    var scheduleConfirmation: ScheduleConfirmation
    var notificationStatus: UNAuthorizationStatus = .notDetermined
    var timeSensitiveEnabled = false
    var alarmStatus: AlarmManager.AuthorizationState = .notDetermined
    var healthAuthorized = false
    var statusBanner: String?

    var evaluation: PacingEvaluation {
        HydrationEngine.evaluate(cycle: cycle, wake: wake, settings: settings, snoozeUntil: snoozeUntil)
    }

    var hasActiveAlertPermission: Bool {
        switch settings.alertMode {
        case .notifications: notificationStatus.allowsNotifications
        case .alarmKit: alarmStatus == .authorized
        case .both: notificationStatus.allowsNotifications || alarmStatus == .authorized
        }
    }

    private init() {
        let loaded = UserDefaults.standard.data(forKey: Self.storageKey).flatMap {
            try? JSONDecoder().decode(PersistedMizuState.self, from: $0)
        }
        let now = Date()
        settings = loaded?.settings ?? MizuSettings()
        wake = loaded?.wake ?? WakeMetadata(lastWakeDate: now, wakeSource: "Ready")
        cycle = loaded?.cycle ?? HydrationCycle(startedAt: now)
        archivedCycles = Array((loaded?.archivedCycles ?? []).prefix(MizuLimits.maxArchivedCycles))
        snoozeUntil = loaded?.snoozeUntil
        scheduleConfirmation = loaded?.scheduleConfirmation ?? ScheduleConfirmation()
    }

    // MARK: - Lifecycle and permissions

    func bootstrap() async {
        scheduler.registerNotificationCategories(settings: settings)
        await refreshPermissionStates()
        if settings.appleHealthSyncEnabled {
            observeHealthUpdates()
            await importHealthUpdates(silent: true)
        }
        rolloverIfStale(at: Date())
        persist()
        await rescheduleAlerts()
    }

    private func observeHealthUpdates() {
        health.startBackgroundObservers {
            await HydrationStore.shared.syncFromAppleHealth(silent: true)
        }
    }

    func refreshPermissionStates() async {
        notificationStatus = await scheduler.notificationAuthorizationStatus()
        timeSensitiveEnabled = await scheduler.timeSensitiveAuthorized()
        alarmStatus = scheduler.alarmAuthorizationState()
        healthAuthorized = health.canWriteWater
    }

    @discardableResult
    func requestNotificationPermission() async -> Bool {
        scheduler.registerNotificationCategories(settings: settings)
        let granted = await scheduler.requestNotificationPermission()
        await refreshPermissionStates()
        await rescheduleAlerts()
        return granted
    }

    @discardableResult
    func requestAlarmPermission() async -> AlarmManager.AuthorizationState {
        alarmStatus = await scheduler.requestAlarmPermission()
        await rescheduleAlerts()
        return alarmStatus
    }

    func requestAppleHealthPermission() async {
        let completed = await health.requestAuthorization()
        healthAuthorized = health.canWriteWater
        if completed && settings.appleHealthSyncEnabled {
            observeHealthUpdates()
            await syncFromAppleHealth()
        }
    }

    func requestAllPermissions() async {
        scheduler.registerNotificationCategories(settings: settings)
        _ = await scheduler.requestNotificationPermission()
        if settings.alertMode != .notifications {
            _ = await scheduler.requestAlarmPermission()
        }
        if settings.appleHealthSyncEnabled {
            await requestAppleHealthPermission()
        }
        await refreshPermissionStates()
        await rescheduleAlerts()
    }

    // MARK: - Water log

    func logWater(
        amountMl: Int,
        source: DrinkSource = .app,
        vesselLabel: String? = nil,
        drinkType: DrinkType = .water,
        timestamp: Date? = nil
    ) async {
        guard amountMl > 0, amountMl <= Int.max - cycle.totalIntakeMl else { return }
        let now = Date()
        if !wake.isAwake && (source == .app || source == .shortcut) {
            resumeAwake(at: now, source: "Manual", startFreshIfRested: true)
        } else {
            rolloverIfStale(at: now)
        }
        let earliestAllowed = now.addingTimeInterval(-12 * 3600)
        let entryTime = min(now, max(earliestAllowed, timestamp ?? now))
        if entryTime < cycle.startedAt {
            cycle.startedAt = entryTime
        }
        let entry = WaterLogEntry(
            amountMl: amountMl,
            timestamp: entryTime,
            source: source,
            vesselLabel: vesselLabel,
            drinkType: drinkType
        )
        cycle.entries.append(entry)
        cycle.entries.sort { $0.timestamp < $1.timestamp }
        snoozeUntil = nil
        let writeToHealth = settings.appleHealthSyncEnabled && settings.writeWaterToAppleHealth
        if writeToHealth { pendingWrites.insert(entry.id) }
        persist()

        if cycle.totalIntakeMl >= settings.upperLimitMl {
            scheduleRequest += 1
            let request = scheduleRequest
            let cancelled = await scheduler.cancelAll()
            if request == scheduleRequest {
                scheduleConfirmation = cancelled
                persist()
            }
        }

        if writeToHealth {
            let uuid = await health.saveWaterIntake(amountMl: entry.amountMl, date: entry.timestamp)
            let wasDeleted = pendingWrites.remove(entry.id) == nil
            if let uuid {
                if wasDeleted {
                    await health.deleteWaterSample(uuid: uuid)
                } else if let index = cycle.entries.firstIndex(where: { $0.id == entry.id }) {
                    cycle.entries[index].healthSampleUUID = uuid
                    persist()
                }
            }
        }
        await rescheduleAlerts()
    }

    func undoLastEntry() async {
        guard let id = cycle.entries.last?.id else { return }
        await deleteEntry(id: id)
    }

    func deleteEntry(id: UUID) async {
        guard let index = cycle.entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = cycle.entries.remove(at: index)
        pendingWrites.remove(id)
        persist()
        if let uuid = entry.healthSampleUUID {
            await health.deleteWaterSample(uuid: uuid)
        }
        await rescheduleAlerts()
    }

    func snoozeAlerts(minutes: Int? = nil) async {
        let mins = minutes ?? settings.snoozeMinutes
        snoozeUntil = Date().addingTimeInterval(TimeInterval(mins) * 60)
        statusBanner = "Snoozed alerts for \(mins) minutes."
        persist()
        await rescheduleAlerts()
    }

    // MARK: - Sleep and cycles

    func markSleeping(source: String = "Manual") async {
        if wake.isAwake || wake.lastSleepMarkedDate == nil {
            wake.lastSleepMarkedDate = Date()
        }
        wake.isAwake = false
        wake.wakeSource = source
        if source == "Sleep Focus" { wake.sleepFocusPauseVerified = true }
        snoozeUntil = nil
        statusBanner = "Water reminders paused for sleep."
        persist()
        await rescheduleAlerts()
    }

    func markAwake(source: String = "Manual", startFreshIfRested: Bool = true) async {
        resumeAwake(at: Date(), source: source, startFreshIfRested: startFreshIfRested)
        statusBanner = "Awake mode is active."
        persist()
        await rescheduleAlerts()
    }

    private func resumeAwake(at now: Date, source: String, startFreshIfRested: Bool) {
        let rested = wake.lastSleepMarkedDate.map { now.timeIntervalSince($0) >= 3 * 3600 } ?? false
        if source == "Sleep Focus" { wake.sleepFocusWakeVerified = true }
        if startFreshIfRested && rested {
            startCycle(at: now, source: source)
        } else {
            wake.isAwake = true
            wake.lastWakeDate = now
            wake.lastSleepMarkedDate = nil
            wake.wakeSource = source
            snoozeUntil = nil
            if startFreshIfRested { rolloverIfStale(at: now) }
        }
    }

    private func rolloverIfStale(at now: Date) {
        guard wake.isAwake,
              HydrationEngine.shouldAutoRolloverStaleCycle(cycle: cycle, settings: settings, now: now) else {
            return
        }
        startCycle(at: now, source: "Daily reset")
    }

    func startNewCycleManually() async {
        startCycle(at: Date(), source: "Manual")
        statusBanner = "Started a fresh hydration cycle."
        persist()
        await rescheduleAlerts()
    }

    private func startCycle(at date: Date, source: String, preserveWakeDrinks: Bool = false) {
        var carried: [WaterLogEntry] = []
        if preserveWakeDrinks {
            carried = cycle.entries.filter { $0.timestamp >= date }
            cycle.entries.removeAll { $0.timestamp >= date }
        }
        archiveCurrentCycle(endedAt: date)
        cycle = HydrationCycle(startedAt: date, entries: carried)
        wake.isAwake = true
        wake.lastSleepMarkedDate = nil
        wake.lastWakeDate = date
        wake.wakeSource = source
        wake.workoutBonusAppliedMl = 0
        wake.lastWorkoutSummary = nil
        snoozeUntil = nil
    }

    private func archiveCurrentCycle(endedAt: Date) {
        guard !cycle.entries.isEmpty else { return }
        let archive = CycleArchive(
            id: cycle.id,
            startedAt: cycle.startedAt,
            endedAt: endedAt,
            goalMl: HydrationEngine.effectiveTargetMl(settings: settings, workoutBonusMl: wake.workoutBonusAppliedMl),
            totalIntakeMl: cycle.totalIntakeMl,
            priorityIntakeMl: HydrationEngine.priorityWindowIntakeMl(cycle: cycle, settings: settings),
            entryCount: cycle.entries.count
        )
        archivedCycles.insert(archive, at: 0)
        if archivedCycles.count > MizuLimits.maxArchivedCycles {
            archivedCycles.removeLast(archivedCycles.count - MizuLimits.maxArchivedCycles)
        }
    }

    // MARK: - Apple Health

    func syncFromAppleHealth(silent: Bool = false) async {
        guard settings.appleHealthSyncEnabled, health.isHealthDataAvailable else { return }
        let previousCycle = cycle.id
        let previousBonus = wake.workoutBonusAppliedMl
        await importHealthUpdates(silent: silent)
        persist()
        if cycle.id != previousCycle || wake.workoutBonusAppliedMl != previousBonus {
            await rescheduleAlerts()
        }
    }

    private func importHealthUpdates(silent: Bool) async {
        guard settings.appleHealthSyncEnabled, health.isHealthDataAvailable else { return }
        let session = await health.fetchLatestSleepSession()
        guard settings.appleHealthSyncEnabled else { return }
        var message = "Apple Health checked."
        if let session, session.end > (wake.lastWhoopSleepEnd ?? .distantPast) {
            let startsCycle = HydrationEngine.shouldStartNewCycleFromSleep(
                sleepStart: session.start,
                sleepEnd: session.end,
                currentCycle: cycle,
                lastProcessedSleepEnd: wake.lastWhoopSleepEnd
            )
            wake.lastWhoopSleepStart = session.start
            wake.lastWhoopSleepEnd = session.end
            wake.lastHealthSleepSource = session.sourceName
            if startsCycle && session.end > (wake.lastSleepMarkedDate ?? .distantPast) {
                startCycle(at: session.end, source: session.sourceName, preserveWakeDrinks: true)
                message = "Synced wake-up from \(session.sourceName)."
                persist()
            }
        }

        let activeCycle = cycle.id
        if settings.workoutBonusEnabled,
           let workout = await health.fetchWorkouts(since: cycle.startedAt),
           cycle.id == activeCycle, settings.appleHealthSyncEnabled, settings.workoutBonusEnabled {
            wake.workoutBonusAppliedMl = settings.workoutBonusMl
            wake.lastWorkoutSummary = "\(workout.sourceName) · \(workout.totalMinutes)m workout (+\(settings.workoutBonusMl) ml goal)"
        }
        wake.lastHealthSyncDate = Date()
        if !silent { statusBanner = message }
    }

    // MARK: - Settings and scheduling

    func toggleGymMode() async {
        await updateSettings { $0.gymModeActive.toggle() }
        statusBanner = settings.gymModeActive ? "Gym Mode on." : "Gym Mode off."
    }

    func updateSettings(_ mutate: (inout MizuSettings) -> Void) async {
        let previous = settings
        mutate(&settings)
        settings.sanitize()
        if !settings.workoutBonusEnabled {
            wake.workoutBonusAppliedMl = 0
            wake.lastWorkoutSummary = nil
        }
        persist()
        if settings.appleHealthSyncEnabled && (!previous.appleHealthSyncEnabled ||
            settings.workoutBonusEnabled != previous.workoutBonusEnabled || settings.workoutBonusMl != previous.workoutBonusMl) {
            observeHealthUpdates()
            await importHealthUpdates(silent: true)
            persist()
        }
        await rescheduleAlerts()
    }

    func completeOnboarding() async {
        await updateSettings { $0.hasCompletedOnboarding = true }
    }

    func rescheduleAlerts() async {
        scheduleRequest += 1
        let request = scheduleRequest
        let result = await scheduler.syncSchedule(evaluation: evaluation, settings: settings)
        guard request == scheduleRequest else { return }
        scheduleConfirmation = result
        persist()
    }

    func triggerTestAlert() async {
        if settings.alertMode != .alarmKit, await scheduler.notificationAuthorizationStatus() == .notDetermined {
            _ = await scheduler.requestNotificationPermission()
        }
        if settings.alertMode != .notifications, scheduler.alarmAuthorizationState() == .notDetermined {
            _ = await scheduler.requestAlarmPermission()
        }
        await refreshPermissionStates()
        statusBanner = await scheduler.scheduleTestAlert(settings: settings)
    }

    func clearStatusBanner() {
        statusBanner = nil
    }

    private func persist() {
        let payload = PersistedMizuState(
            settings: settings, wake: wake, cycle: cycle, archivedCycles: archivedCycles,
            snoozeUntil: snoozeUntil, scheduleConfirmation: scheduleConfirmation
        )
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
