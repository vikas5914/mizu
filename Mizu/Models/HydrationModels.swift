import Foundation

enum MizuLimits {
    static let hardUpperLimitCeilingMl = 6000
    static let minUpperLimitMl = 3000
    static let minDailyTargetMl = 1500
    static let minServingMl = 100
    static let maxServingMl = 1000
    static let minGymBottleMl = 300
    static let maxGymBottleMl = 1500
    static let maxPendingNotificationsBudget = 44
    static let maxArchivedCycles = 14
}

enum AlertMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case both
    case notifications
    case alarmKit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: "Both (Smart Escalation)"
        case .notifications: "Repeating Alerts"
        case .alarmKit: "AlarmKit Alarms"
        }
    }

    var shortTitle: String {
        switch self {
        case .both: "Both"
        case .notifications: "Alerts"
        case .alarmKit: "Alarms"
        }
    }

    var subtitle: String {
        switch self {
        case .both:
            "Quiet alert first. Follow-up at 10m. Alarm rings at 20m only if missed."
        case .notifications:
            "Time Sensitive notifications that repeat quietly. Never rings an alarm."
        case .alarmKit:
            "Ringing system alarms that override Silent Mode and Focus."
        }
    }
}

enum CupPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case smallGlass
    case glass
    case everydayCup
    case mug
    case bottle
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smallGlass: "Small Cup"
        case .glass: "Glass"
        case .everydayCup: "Everyday Cup"
        case .mug: "Tall Mug"
        case .bottle: "Bottle Sip"
        case .custom: "Custom"
        }
    }

    var shortNoun: String {
        switch self {
        case .smallGlass: "small cup"
        case .glass: "glass"
        case .everydayCup: "cup"
        case .mug: "mug"
        case .bottle: "bottle"
        case .custom: "serving"
        }
    }

    var defaultMl: Int {
        switch self {
        case .smallGlass: 150
        case .glass: 200
        case .everydayCup: 250
        case .mug: 350
        case .bottle: 500
        case .custom: 250
        }
    }

    var systemImage: String {
        switch self {
        case .smallGlass: "cup.and.saucer.fill"
        case .glass: "drop.fill"
        case .everydayCup: "mug.fill"
        case .mug: "takeoutbag.and.cup.and.straw.fill"
        case .bottle: "waterbottle.fill"
        case .custom: "slider.horizontal.3"
        }
    }

    static func matching(ml: Int) -> CupPreset {
        switch ml {
        case 150: .smallGlass
        case 200: .glass
        case 250: .everydayCup
        case 350: .mug
        case 500: .bottle
        default: .custom
        }
    }
}

enum DrinkType: String, Codable, CaseIterable, Identifiable, Sendable {
    case water
    case electrolytes
    case protein
    case tea
    case coffee
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .water: "Water"
        case .electrolytes: "Electrolytes"
        case .protein: "Protein"
        case .tea: "Tea"
        case .coffee: "Coffee"
        case .other: "Other"
        }
    }

    var systemImage: String {
        switch self {
        case .water: "drop.fill"
        case .electrolytes: "bolt.fill"
        case .protein: "dumbbell.fill"
        case .tea: "leaf.fill"
        case .coffee: "cup.and.saucer.fill"
        case .other: "mug.fill"
        }
    }

    /// Approximate hydration credit relative to plain water.
    var hydrationFactor: Double {
        switch self {
        case .water, .electrolytes, .other: 1.0
        case .tea: 0.90
        case .protein: 0.85
        case .coffee: 0.80
        }
    }

    func effectiveHydrationMl(for volumeMl: Int, applyFactor: Bool) -> Int {
        guard applyFactor, hydrationFactor < 1.0 else { return volumeMl }
        return max(10, Int((Double(volumeMl) * hydrationFactor).rounded()))
    }
}

enum DrinkSource: String, Codable, Sendable {
    case app
    case alarmAction
    case notificationAction
    case shortcut
}

struct WaterLogEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let amountMl: Int
    let timestamp: Date
    let source: DrinkSource
    var healthSampleUUID: UUID?
    var vesselLabel: String?
    var drinkType: DrinkType

    init(
        id: UUID = UUID(),
        amountMl: Int,
        timestamp: Date = Date(),
        source: DrinkSource = .app,
        healthSampleUUID: UUID? = nil,
        vesselLabel: String? = nil,
        drinkType: DrinkType = .water
    ) {
        self.id = id
        self.amountMl = amountMl
        self.timestamp = timestamp
        self.source = source
        self.healthSampleUUID = healthSampleUUID
        self.vesselLabel = vesselLabel
        self.drinkType = drinkType
    }

    enum CodingKeys: String, CodingKey {
        case id, amountMl, timestamp, source, healthSampleUUID, vesselLabel, drinkType
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        amountMl = try c.decodeIfPresent(Int.self, forKey: .amountMl) ?? 250
        timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        source = try c.decodeIfPresent(DrinkSource.self, forKey: .source) ?? .app
        healthSampleUUID = try c.decodeIfPresent(UUID.self, forKey: .healthSampleUUID)
        vesselLabel = try c.decodeIfPresent(String.self, forKey: .vesselLabel)
        drinkType = try c.decodeIfPresent(DrinkType.self, forKey: .drinkType) ?? .water
    }
}

struct ClockTime: Codable, Equatable, Hashable, Sendable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int = 0) {
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
    }

    var minutesFromMidnight: Int {
        hour * 60 + minute
    }

    var formattedShort: String {
        let period = hour >= 12 ? "PM" : "AM"
        let displayHour = hour % 12 == 0 ? 12 : hour % 12
        if minute == 0 {
            return "\(displayHour) \(period)"
        }
        return String(format: "%d:%02d %@", displayHour, minute, period)
    }

    func asDate(on referenceDate: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(
            bySettingHour: hour,
            minute: minute,
            second: 0,
            of: referenceDate
        ) ?? referenceDate
    }

    static func from(date: Date, calendar: Calendar = .current) -> ClockTime {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return ClockTime(hour: comps.hour ?? 0, minute: comps.minute ?? 0)
    }
}

struct MizuSettings: Codable, Equatable, Sendable {
    var hasCompletedOnboarding: Bool = false

    var dailyTargetMl: Int = 4500
    var upperLimitMl: Int = 6000
    var alertMode: AlertMode = .both

    var cupPreset: CupPreset = .everydayCup
    var servingMl: Int = 250
    var gymBottleMl: Int = 750

    var priorityStart: ClockTime = ClockTime(hour: 16, minute: 0)
    var priorityEnd: ClockTime = ClockTime(hour: 23, minute: 0)
    var useAdaptivePacing: Bool = true
    var priorityIntervalMinutes: Int = 45
    var standardIntervalMinutes: Int = 75

    var repeatNudgeMinutes: Int = 10
    var escalationAlarmAfterMinutes: Int = 20
    var maxNudgesPerSlot: Int = 2
    var snoozeMinutes: Int = 10

    var quietStart: ClockTime = ClockTime(hour: 8, minute: 0)
    var quietEnd: ClockTime = ClockTime(hour: 15, minute: 30)
    var enforceQuietWindow: Bool = true

    var appleHealthSyncEnabled: Bool = true
    var writeWaterToAppleHealth: Bool = true
    var workoutBonusEnabled: Bool = false
    var workoutBonusMl: Int = 500
    var gymModeActive: Bool = false

    var halfServingMl: Int {
        max(50, ((servingMl / 2) / 25) * 25)
    }

    init() {}

    enum CodingKeys: String, CodingKey {
        case hasCompletedOnboarding
        case dailyTargetMl, upperLimitMl, alertMode
        case cupPreset, servingMl, gymBottleMl
        case priorityStart, priorityEnd, useAdaptivePacing
        case priorityIntervalMinutes, standardIntervalMinutes
        case repeatNudgeMinutes, escalationAlarmAfterMinutes, maxNudgesPerSlot, snoozeMinutes
        case quietStart, quietEnd, enforceQuietWindow
        case appleHealthSyncEnabled, writeWaterToAppleHealth, workoutBonusEnabled, workoutBonusMl
        case gymModeActive
        case alarmQuickLogMl // Legacy v1.0 key for smooth migration
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        dailyTargetMl = try c.decodeIfPresent(Int.self, forKey: .dailyTargetMl) ?? 4500
        upperLimitMl = try c.decodeIfPresent(Int.self, forKey: .upperLimitMl) ?? 6000
        alertMode = try c.decodeIfPresent(AlertMode.self, forKey: .alertMode) ?? .both

        let legacyQuick = try c.decodeIfPresent(Int.self, forKey: .alarmQuickLogMl)
        servingMl = try c.decodeIfPresent(Int.self, forKey: .servingMl) ?? min(350, legacyQuick ?? 250)
        cupPreset = try c.decodeIfPresent(CupPreset.self, forKey: .cupPreset) ?? CupPreset.matching(ml: servingMl)
        gymBottleMl = try c.decodeIfPresent(Int.self, forKey: .gymBottleMl) ?? 750

        priorityStart = try c.decodeIfPresent(ClockTime.self, forKey: .priorityStart) ?? ClockTime(hour: 16, minute: 0)
        priorityEnd = try c.decodeIfPresent(ClockTime.self, forKey: .priorityEnd) ?? ClockTime(hour: 23, minute: 0)
        useAdaptivePacing = try c.decodeIfPresent(Bool.self, forKey: .useAdaptivePacing) ?? true
        priorityIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .priorityIntervalMinutes) ?? 45
        standardIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .standardIntervalMinutes) ?? 75

        repeatNudgeMinutes = try c.decodeIfPresent(Int.self, forKey: .repeatNudgeMinutes) ?? 10
        escalationAlarmAfterMinutes = try c.decodeIfPresent(Int.self, forKey: .escalationAlarmAfterMinutes) ?? 20
        maxNudgesPerSlot = try c.decodeIfPresent(Int.self, forKey: .maxNudgesPerSlot) ?? 2
        snoozeMinutes = try c.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 10

        quietStart = try c.decodeIfPresent(ClockTime.self, forKey: .quietStart) ?? ClockTime(hour: 8, minute: 0)
        quietEnd = try c.decodeIfPresent(ClockTime.self, forKey: .quietEnd) ?? ClockTime(hour: 15, minute: 30)
        enforceQuietWindow = try c.decodeIfPresent(Bool.self, forKey: .enforceQuietWindow) ?? true

        appleHealthSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .appleHealthSyncEnabled) ?? true
        writeWaterToAppleHealth = try c.decodeIfPresent(Bool.self, forKey: .writeWaterToAppleHealth) ?? true
        workoutBonusEnabled = try c.decodeIfPresent(Bool.self, forKey: .workoutBonusEnabled) ?? false
        workoutBonusMl = try c.decodeIfPresent(Int.self, forKey: .workoutBonusMl) ?? 500
        gymModeActive = try c.decodeIfPresent(Bool.self, forKey: .gymModeActive) ?? false
        sanitize()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
        try c.encode(dailyTargetMl, forKey: .dailyTargetMl)
        try c.encode(upperLimitMl, forKey: .upperLimitMl)
        try c.encode(alertMode, forKey: .alertMode)
        try c.encode(cupPreset, forKey: .cupPreset)
        try c.encode(servingMl, forKey: .servingMl)
        try c.encode(gymBottleMl, forKey: .gymBottleMl)
        try c.encode(priorityStart, forKey: .priorityStart)
        try c.encode(priorityEnd, forKey: .priorityEnd)
        try c.encode(useAdaptivePacing, forKey: .useAdaptivePacing)
        try c.encode(priorityIntervalMinutes, forKey: .priorityIntervalMinutes)
        try c.encode(standardIntervalMinutes, forKey: .standardIntervalMinutes)
        try c.encode(repeatNudgeMinutes, forKey: .repeatNudgeMinutes)
        try c.encode(escalationAlarmAfterMinutes, forKey: .escalationAlarmAfterMinutes)
        try c.encode(maxNudgesPerSlot, forKey: .maxNudgesPerSlot)
        try c.encode(snoozeMinutes, forKey: .snoozeMinutes)
        try c.encode(quietStart, forKey: .quietStart)
        try c.encode(quietEnd, forKey: .quietEnd)
        try c.encode(enforceQuietWindow, forKey: .enforceQuietWindow)
        try c.encode(appleHealthSyncEnabled, forKey: .appleHealthSyncEnabled)
        try c.encode(writeWaterToAppleHealth, forKey: .writeWaterToAppleHealth)
        try c.encode(workoutBonusEnabled, forKey: .workoutBonusEnabled)
        try c.encode(workoutBonusMl, forKey: .workoutBonusMl)
        try c.encode(gymModeActive, forKey: .gymModeActive)
    }

    mutating func sanitize() {
        upperLimitMl = max(MizuLimits.minUpperLimitMl, min(MizuLimits.hardUpperLimitCeilingMl, upperLimitMl))
        dailyTargetMl = max(MizuLimits.minDailyTargetMl, min(upperLimitMl, dailyTargetMl))
        servingMl = max(MizuLimits.minServingMl, min(MizuLimits.maxServingMl, servingMl))
        gymBottleMl = max(MizuLimits.minGymBottleMl, min(MizuLimits.maxGymBottleMl, gymBottleMl))
        priorityIntervalMinutes = max(20, min(120, priorityIntervalMinutes))
        standardIntervalMinutes = max(25, min(180, standardIntervalMinutes))
        repeatNudgeMinutes = max(5, min(30, repeatNudgeMinutes))
        escalationAlarmAfterMinutes = max(repeatNudgeMinutes + 5, min(45, escalationAlarmAfterMinutes))
        maxNudgesPerSlot = max(1, min(4, maxNudgesPerSlot))
        snoozeMinutes = max(5, min(30, snoozeMinutes))
        workoutBonusMl = max(0, min(1000, workoutBonusMl))
    }
}

struct WakeMetadata: Codable, Equatable, Sendable {
    var isAwake: Bool = true
    var lastWakeDate: Date?
    var lastSleepMarkedDate: Date?
    var wakeSource: String = "Manual"
    var lastWhoopSleepStart: Date?
    var lastWhoopSleepEnd: Date?
    var lastHealthSleepSource: String?
    var lastHealthSyncDate: Date?
    var sleepFocusPauseVerified: Bool = false
    var sleepFocusWakeVerified: Bool = false
    var workoutBonusAppliedMl: Int = 0
    var lastWorkoutSummary: String?

    init(
        isAwake: Bool = true,
        lastWakeDate: Date? = nil,
        lastSleepMarkedDate: Date? = nil,
        wakeSource: String = "Manual",
        lastWhoopSleepStart: Date? = nil,
        lastWhoopSleepEnd: Date? = nil,
        lastHealthSleepSource: String? = nil,
        lastHealthSyncDate: Date? = nil,
        sleepFocusPauseVerified: Bool = false,
        sleepFocusWakeVerified: Bool = false,
        workoutBonusAppliedMl: Int = 0,
        lastWorkoutSummary: String? = nil
    ) {
        self.isAwake = isAwake
        self.lastWakeDate = lastWakeDate
        self.lastSleepMarkedDate = lastSleepMarkedDate
        self.wakeSource = wakeSource
        self.lastWhoopSleepStart = lastWhoopSleepStart
        self.lastWhoopSleepEnd = lastWhoopSleepEnd
        self.lastHealthSleepSource = lastHealthSleepSource
        self.lastHealthSyncDate = lastHealthSyncDate
        self.sleepFocusPauseVerified = sleepFocusPauseVerified
        self.sleepFocusWakeVerified = sleepFocusWakeVerified
        self.workoutBonusAppliedMl = workoutBonusAppliedMl
        self.lastWorkoutSummary = lastWorkoutSummary
    }

    enum CodingKeys: String, CodingKey {
        case isAwake, lastWakeDate, lastSleepMarkedDate, wakeSource
        case lastWhoopSleepStart, lastWhoopSleepEnd, lastHealthSleepSource, lastHealthSyncDate
        case sleepFocusPauseVerified, sleepFocusWakeVerified
        case workoutBonusAppliedMl, lastWorkoutSummary
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isAwake = try c.decodeIfPresent(Bool.self, forKey: .isAwake) ?? true
        lastWakeDate = try c.decodeIfPresent(Date.self, forKey: .lastWakeDate)
        lastSleepMarkedDate = try c.decodeIfPresent(Date.self, forKey: .lastSleepMarkedDate)
        wakeSource = try c.decodeIfPresent(String.self, forKey: .wakeSource) ?? "Manual"
        lastWhoopSleepStart = try c.decodeIfPresent(Date.self, forKey: .lastWhoopSleepStart)
        lastWhoopSleepEnd = try c.decodeIfPresent(Date.self, forKey: .lastWhoopSleepEnd)
        lastHealthSleepSource = try c.decodeIfPresent(String.self, forKey: .lastHealthSleepSource)
        lastHealthSyncDate = try c.decodeIfPresent(Date.self, forKey: .lastHealthSyncDate)
        sleepFocusPauseVerified = try c.decodeIfPresent(Bool.self, forKey: .sleepFocusPauseVerified) ?? false
        sleepFocusWakeVerified = try c.decodeIfPresent(Bool.self, forKey: .sleepFocusWakeVerified) ?? false
        workoutBonusAppliedMl = try c.decodeIfPresent(Int.self, forKey: .workoutBonusAppliedMl) ?? 0
        lastWorkoutSummary = try c.decodeIfPresent(String.self, forKey: .lastWorkoutSummary)
    }
}

struct HydrationCycle: Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var startedAt: Date
    var entries: [WaterLogEntry] = []

    var totalIntakeMl: Int {
        entries.reduce(0) { $0 + $1.amountMl }
    }
}

struct CycleArchive: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let goalMl: Int
    let totalIntakeMl: Int
    let priorityIntakeMl: Int
    let entryCount: Int

    var goalPercent: Int {
        guard goalMl > 0 else { return 0 }
        return Int((Double(totalIntakeMl) / Double(goalMl) * 100.0).rounded())
    }

    var earlyPercent: Int {
        guard goalMl > 0 else { return 0 }
        return Int((Double(priorityIntakeMl) / Double(goalMl) * 100.0).rounded())
    }
}

enum ScheduledSlotKind: String, Codable, Sendable {
    case primaryNotification
    case followUpNudge
    case escalationAlarm
    case primaryAlarm
    case wakeCheckNotification
}

struct ScheduledAlertSlot: Equatable, Sendable {
    let slotID: String
    let fireDate: Date
    let kind: ScheduledSlotKind
    let nudgeIndex: Int
    let suggestedMl: Int
    let inPriorityWindow: Bool

    var isAlarm: Bool {
        kind == .escalationAlarm || kind == .primaryAlarm
    }

    var isNotification: Bool {
        !isAlarm
    }
}

struct ScheduleConfirmation: Codable, Equatable, Sendable {
    var scheduledNotificationCount: Int = 0
    var scheduledAlarmCount: Int = 0
    var nextConfirmedFireDate: Date?
    var lastErrorMessage: String?
    var updatedAt: Date = Date()
}

struct PacingEvaluation: Equatable, Sendable {
    let effectiveTargetMl: Int
    let upperLimitMl: Int
    let totalIntakeMl: Int
    let remainingToTargetMl: Int
    let remainingToUpperLimitMl: Int
    let reachedTarget: Bool
    let reachedUpperLimit: Bool
    let inPriorityWindow: Bool
    let inQuietWindow: Bool
    let alertsActive: Bool
    let statusReason: String

    let priorityIntakeMl: Int
    let priorityTargetMl: Int
    let priorityTimeProgress: Double
    let expectedPriorityIntakeMl: Int
    let cupsBehindPriority: Int

    let computedPriorityIntervalMinutes: Int
    let computedStandardIntervalMinutes: Int

    let nextSlots: [ScheduledAlertSlot]
    let wakeCheckDate: Date?

    var nextAlertDate: Date? {
        nextSlots.first?.fireDate
    }

    var progressToTarget: Double {
        guard effectiveTargetMl > 0 else { return 0 }
        return min(1.0, Double(totalIntakeMl) / Double(effectiveTargetMl))
    }

    var progressToUpperLimit: Double {
        guard upperLimitMl > 0 else { return 0 }
        return min(1.0, Double(totalIntakeMl) / Double(upperLimitMl))
    }
}

enum VolumeFormatter {
    static func liters(_ ml: Int) -> String {
        String(format: "%.2f", Double(ml) / 1000.0)
    }

    static func litersShort(_ ml: Int) -> String {
        let value = Double(ml) / 1000.0
        if ml % 100 == 0 {
            return String(format: "%.1f", value)
        }
        return String(format: "%.2f", value)
    }

    static func durationUntil(_ target: Date, from now: Date = Date()) -> String {
        let seconds = max(0, Int(target.timeIntervalSince(now)))
        let minutes = (seconds + 59) / 60
        if minutes <= 1 {
            return "1m"
        }
        if minutes < 60 {
            return "\(minutes)m"
        }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(rem)m"
    }

    static func cupsText(totalMl: Int, servingMl: Int, noun: String) -> String {
        let safeServing = max(100, servingMl)
        let count = Int(ceil(Double(max(0, totalMl)) / Double(safeServing)))
        let plural = count == 1 ? noun : (noun.hasSuffix("s") ? "\(noun)es" : "\(noun)s")
        return "\(count) \(plural)"
    }
}
