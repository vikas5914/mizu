import AppIntents
import Foundation

// MARK: - AlarmKit LiveActivityIntents (run directly from the ringing Lock Screen alarm)

struct MizuLogDrinkFromAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Water from Mizu Alarm"
    static let description = IntentDescription("Logs a water drink and schedules your next Mizu reminder.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Amount (ml)")
    var amountMl: Int

    init() {
        self.amountMl = 0
    }

    init(amountMl: Int) {
        self.amountMl = amountMl
    }

    func perform() async throws -> some IntentResult {
        await HydrationStore.shared.logWater(amountMl: amountMl, source: .alarmAction)
        return .result()
    }
}

// MARK: - iOS Shortcuts & Sleep Focus Automation Intents

struct PauseMizuForSleepIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Mizu for Sleep"
    static let description = IntentDescription(
        "Pauses Mizu water reminders. Connect this action to your Sleep Focus automation."
    )
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await HydrationStore.shared.markSleeping(source: "Sleep Focus")
        return .result(dialog: "Mizu alerts are paused for sleep.")
    }
}

struct StartMizuAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Mizu Awake Mode"
    static let description = IntentDescription(
        "Marks you as awake, checks Apple Health for recent sleep, and resumes hydration alerts."
    )
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await HydrationStore.shared.markAwake(source: "Sleep Focus", startFreshIfRested: true)
        await HydrationStore.shared.syncFromAppleHealth(silent: true)
        return .result(dialog: "Mizu awake mode is active.")
    }
}

struct LogWaterInMizuIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water in Mizu"
    static let description = IntentDescription("Adds a water drink to your active Mizu hydration cycle.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Amount (ml)")
    var amountMl: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = HydrationStore.shared
        let amount = amountMl ?? 0
        guard amount >= 0 else { return .result(dialog: "Use a positive amount of water.") }
        let volume = amount == 0 ? store.settings.servingMl : amount
        await store.logWater(amountMl: volume, source: .shortcut)
        let total = VolumeFormatter.liters(store.cycle.totalIntakeMl)
        return .result(dialog: "Logged \(volume) ml. Total is now \(total) liters.")
    }
}

struct ToggleGymModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Mizu Gym Mode"
    static let description = IntentDescription("Switches between quiet gym reminders and your usual water reminders.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = HydrationStore.shared
        await store.toggleGymMode()
        if store.settings.gymModeActive {
            return .result(dialog: "Mizu Gym Mode is on.")
        }
        return .result(dialog: "Mizu Gym Mode is off.")
    }
}

struct MizuShortcutsProvider: AppShortcutsProvider {
    // AppShortcut lacks Sendable conformance. This catalog is immutable after initialization.
    nonisolated(unsafe) static let appShortcuts: [AppShortcut] = [
        AppShortcut(
            intent: PauseMizuForSleepIntent(),
            phrases: [
                "Pause \(.applicationName) for sleep",
                "Going to sleep in \(.applicationName)",
            ],
            shortTitle: "Pause for Sleep",
            systemImageName: "moon.zzz.fill"
        ),
        AppShortcut(
            intent: StartMizuAwakeIntent(),
            phrases: [
                "Start \(.applicationName) awake mode",
                "I am awake in \(.applicationName)",
            ],
            shortTitle: "Start Awake Mode",
            systemImageName: "sun.max.fill"
        ),
        AppShortcut(
            intent: LogWaterInMizuIntent(),
            phrases: [
                "Log water in \(.applicationName)",
                "Drank water in \(.applicationName)",
            ],
            shortTitle: "Log Water",
            systemImageName: "drop.fill"
        ),
        AppShortcut(
            intent: ToggleGymModeIntent(),
            phrases: ["Toggle gym mode in \(.applicationName)"],
            shortTitle: "Toggle Gym Mode",
            systemImageName: "dumbbell.fill"
        ),
    ]
}
