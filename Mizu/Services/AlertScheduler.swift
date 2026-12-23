import ActivityKit
import AlarmKit
import Foundation
import SwiftUI
import UserNotifications

struct MizuAlarmMetadata: AlarmMetadata {
    var suggestedMl: Int
    var remainingMl: Int
    var isTest: Bool
}

extension UNAuthorizationStatus {
    var allowsNotifications: Bool {
        self == .authorized || self == .provisional || self == .ephemeral
    }
}

@MainActor
final class AlertScheduler {
    static let shared = AlertScheduler()

    static let notificationCategoryID = "MIZU_HYDRATION"
    static let wakeCategoryID = "MIZU_WAKE_CHECK"
    static let actionLogID = "MIZU_LOG_SERVING"
    static let actionHalfID = "MIZU_LOG_HALF"
    static let actionSnoozeID = "MIZU_SNOOZE"
    static let actionSleepID = "MIZU_SLEEP"
    static let actionWakeID = "MIZU_WAKE_NOW"
    static let actionStillSleepingID = "MIZU_STILL_SLEEPING"

    private let scheduledAlarmIDsKey = "mizu.scheduledAlarmIDs"
    private let notificationPrefix = "mizu.hydration."
    private let testNotificationPrefix = "mizu.hydration.test."
    private let center = UNUserNotificationCenter.current()
    private var scheduleRevision: UInt64 = 0
    private var activeTestAlarmIDs: Set<UUID> = []

    private init() {}

    func registerNotificationCategories(settings: MizuSettings) {
        let noun = settings.cupPreset.shortNoun
        let hydration = UNNotificationCategory(
            identifier: Self.notificationCategoryID,
            actions: [
                UNNotificationAction(identifier: Self.actionLogID, title: "Drank 1 \(noun) (\(settings.servingMl) ml)"),
                UNNotificationAction(identifier: Self.actionHalfID, title: "Half \(noun) (\(settings.halfServingMl) ml)"),
                UNNotificationAction(identifier: Self.actionSnoozeID, title: "Snooze \(settings.snoozeMinutes)m"),
                UNNotificationAction(identifier: Self.actionSleepID, title: "Going to Sleep"),
            ],
            intentIdentifiers: []
        )
        let wake = UNNotificationCategory(
            identifier: Self.wakeCategoryID,
            actions: [
                UNNotificationAction(identifier: Self.actionWakeID, title: "I am Awake"),
                UNNotificationAction(identifier: Self.actionStillSleepingID, title: "Still Sleeping"),
            ],
            intentIdentifiers: []
        )
        center.setNotificationCategories([hydration, wake])
    }

    func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func timeSensitiveAuthorized() async -> Bool {
        await center.notificationSettings().timeSensitiveSetting == .enabled
    }

    func requestNotificationPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func alarmAuthorizationState() -> AlarmManager.AuthorizationState {
        AlarmManager.shared.authorizationState
    }

    func requestAlarmPermission() async -> AlarmManager.AuthorizationState {
        do {
            return try await AlarmManager.shared.requestAuthorization()
        } catch {
            return alarmAuthorizationState()
        }
    }

    @discardableResult
    func cancelAll() async -> ScheduleConfirmation {
        scheduleRevision += 1
        return await clearSchedule(revision: scheduleRevision, preserveTests: false)
    }

    private func clearSchedule(revision: UInt64, preserveTests: Bool) async -> ScheduleConfirmation {
        guard revision == scheduleRevision else { return ScheduleConfirmation() }
        var result = ScheduleConfirmation()
        let manager = AlarmManager.shared
        let ids = (try? manager.alarms.map(\.id)) ?? storedAlarmIDs
        var remaining: [UUID] = []
        for id in ids {
            if preserveTests && activeTestAlarmIDs.contains(id) {
                remaining.append(id)
                continue
            }
            do {
                try manager.cancel(id: id)
                activeTestAlarmIDs.remove(id)
            } catch {
                remaining.append(id)
                result.lastErrorMessage = error.localizedDescription
            }
        }
        storedAlarmIDs = remaining

        let pending = await center.pendingNotificationRequests()
        guard revision == scheduleRevision else { return result }
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter {
            $0.hasPrefix(notificationPrefix) && !(preserveTests && $0.hasPrefix(testNotificationPrefix))
        })
        let delivered = await center.deliveredNotifications()
        guard revision == scheduleRevision else { return result }
        center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter {
            $0.hasPrefix(notificationPrefix) && !(preserveTests && $0.hasPrefix(testNotificationPrefix))
        })
        return result
    }

    func syncSchedule(evaluation: PacingEvaluation, settings: MizuSettings) async -> ScheduleConfirmation {
        scheduleRevision += 1
        let revision = scheduleRevision
        var result = await clearSchedule(revision: revision, preserveTests: true)
        guard revision == scheduleRevision else { return result }
        registerNotificationCategories(settings: settings)
        let notificationsAllowed = await notificationAuthorizationStatus().allowsNotifications
        guard revision == scheduleRevision else { return result }
        let alarmStatus = alarmAuthorizationState()
        let alarmsAllowed = alarmStatus == .authorized
        var errors = [result.lastErrorMessage].compactMap { $0 }
        if settings.alertMode != .notifications && !alarmsAllowed {
            let message = settings.alertMode == .both && notificationsAllowed
                ? "Notifications are available. Allow AlarmKit in Settings for ringing reminders."
                : "Allow AlarmKit in Settings for ringing reminders."
            errors.append(message)
        }
        if settings.alertMode != .alarmKit && !notificationsAllowed {
            errors.append("Allow notifications in Settings to receive hydration reminders.")
        }

        var slots = evaluation.nextSlots
        if let date = evaluation.wakeCheckDate {
            slots.append(ScheduledAlertSlot(
                slotID: "wake", fireDate: date, kind: .wakeCheckNotification,
                nudgeIndex: 0, suggestedMl: 0, inPriorityWindow: false
            ))
        }

        for slot in slots {
            guard revision == scheduleRevision else { return ScheduleConfirmation() }
            guard slot.fireDate > Date(), slot.isAlarm ? alarmsAllowed : notificationsAllowed else { continue }
            do {
                try await schedule(slot, settings: settings, remainingMl: evaluation.remainingToTargetMl,
                                   isTest: false, revision: revision)
                guard revision == scheduleRevision else { return ScheduleConfirmation() }
                if slot.isAlarm {
                    result.scheduledAlarmCount += 1
                } else {
                    result.scheduledNotificationCount += 1
                }
                result.nextConfirmedFireDate = min(result.nextConfirmedFireDate ?? slot.fireDate, slot.fireDate)
            } catch {
                guard revision == scheduleRevision else { return ScheduleConfirmation() }
                if !errors.contains(error.localizedDescription) { errors.append(error.localizedDescription) }
            }
        }
        result.lastErrorMessage = errors.isEmpty ? nil : errors.joined(separator: " ")
        result.updatedAt = Date()
        return result
    }

    func scheduleTestAlert(settings: MizuSettings, delaySeconds: TimeInterval = 5) async -> String {
        let revision = scheduleRevision
        let notificationsAllowed = await notificationAuthorizationStatus().allowsNotifications
        let date = Date().addingTimeInterval(delaySeconds)
        var parts: [String] = []
        var errors: [String] = []
        for kind in [ScheduledSlotKind.primaryNotification, .primaryAlarm] {
            guard revision == scheduleRevision else { return "Test cancelled because reminders changed." }
            let slot = ScheduledAlertSlot(
                slotID: "test", fireDate: date, kind: kind, nudgeIndex: 0,
                suggestedMl: settings.servingMl, inPriorityWindow: false
            )
            if slot.isAlarm {
                guard settings.alertMode != .notifications, alarmAuthorizationState() == .authorized else { continue }
            } else {
                guard settings.alertMode != .alarmKit, notificationsAllowed else { continue }
            }
            do {
                try await schedule(slot, settings: settings, remainingMl: 0, isTest: true, revision: revision)
                parts.append(slot.isAlarm ? "alarm" : "notification")
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        guard revision == scheduleRevision else { return "Test cancelled because reminders changed." }
        if parts.isEmpty && errors.isEmpty { return "Grant permission in Settings to test alerts." }
        if !parts.isEmpty {
            errors.insert("Test \(parts.joined(separator: " + ")) in \(Int(delaySeconds))s.", at: 0)
        }
        return errors.joined(separator: " ")
    }

    private func schedule(
        _ slot: ScheduledAlertSlot, settings: MizuSettings, remainingMl: Int, isTest: Bool, revision: UInt64
    ) async throws {
        guard revision == scheduleRevision else { throw CancellationError() }
        // A cancelled request can finish after the next schedule has already replaced its slot.
        let id = UUID()
        if slot.isAlarm {
            let configuration = makeAlarm(slot: slot, remainingMl: remainingMl, isTest: isTest)
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
            guard revision == scheduleRevision else {
                try AlarmManager.shared.cancel(id: id)
                throw CancellationError()
            }
            if isTest {
                activeTestAlarmIDs.insert(id)
            }
            storedAlarmIDs.append(id)
        } else {
            let identifier = notificationPrefix + slot.slotID + "." + id.uuidString
            let content = notificationContent(slot: slot, settings: settings, isTest: isTest)
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, slot.fireDate.timeIntervalSinceNow), repeats: false
            )
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            guard revision == scheduleRevision else {
                center.removePendingNotificationRequests(withIdentifiers: [identifier])
                center.removeDeliveredNotifications(withIdentifiers: [identifier])
                throw CancellationError()
            }
        }
    }

    private func notificationContent(
        slot: ScheduledAlertSlot, settings: MizuSettings, isTest: Bool
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.userInfo = [
            "amountMl": settings.servingMl, "halfAmountMl": settings.halfServingMl,
            "isTest": isTest, "slotID": slot.slotID,
        ]
        if slot.kind == .wakeCheckNotification {
            content.categoryIdentifier = Self.wakeCategoryID
            content.title = "Are you awake?"
            content.body = "Resume water reminders when you’re ready."
            content.interruptionLevel = .passive
            return content
        }
        content.categoryIdentifier = Self.notificationCategoryID
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        if isTest {
            content.title = "Mizu test reminder"
            content.body = "This is only a test. No water will be logged."
        } else {
            content.title = slot.kind == .followUpNudge ? "A gentle reminder" : "Time for a water break"
            content.body = "When you’re ready, try \(slot.suggestedMl) ml. Hold to log a drink or snooze."
        }
        return content
    }

    private func makeAlarm(
        slot: ScheduledAlertSlot, remainingMl: Int, isTest: Bool
    ) -> sending AlarmManager.AlarmConfiguration<MizuAlarmMetadata> {
        let title: LocalizedStringResource = isTest ? "Mizu test alarm" : "Water break · \(slot.suggestedMl) ml"
        let drinkButton = isTest ? nil : AlarmButton(
            text: "Drank \(slot.suggestedMl) ml", textColor: .white, systemImageName: "drop.fill"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(
                title: title, secondaryButton: drinkButton, secondaryButtonBehavior: isTest ? nil : .custom
            )
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                secondaryButton: drinkButton, secondaryButtonBehavior: isTest ? nil : .custom
            )
        }
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: MizuAlarmMetadata(suggestedMl: slot.suggestedMl, remainingMl: remainingMl, isTest: isTest),
            tintColor: MizuTheme.cyan
        )
        return .alarm(
            schedule: .fixed(slot.fireDate),
            attributes: attributes,
            stopIntent: nil,
            secondaryIntent: isTest ? nil : MizuLogDrinkFromAlarmIntent(amountMl: slot.suggestedMl),
            sound: .default
        )
    }

    private var storedAlarmIDs: [UUID] {
        get {
            (UserDefaults.standard.stringArray(forKey: scheduledAlarmIDsKey) ?? []).compactMap(UUID.init(uuidString:))
        }
        set {
            UserDefaults.standard.set(newValue.map(\.uuidString), forKey: scheduledAlarmIDsKey)
        }
    }
}
