import SwiftUI
import UserNotifications

final class MizuNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = MizuNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .sound, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard info["isTest"] as? Bool != true else { return }
        let amount = info["amountMl"] as? Int
        let halfAmount = info["halfAmountMl"] as? Int
        let action = response.actionIdentifier
        await handle(action: action, amount: amount, halfAmount: halfAmount)
    }

    @MainActor
    private func handle(action: String, amount: Int?, halfAmount: Int?) async {
        let store = HydrationStore.shared
        switch action {
        case AlertScheduler.actionLogID:
            await store.logWater(amountMl: amount ?? store.settings.servingMl, source: .notificationAction)
        case AlertScheduler.actionHalfID:
            await store.logWater(amountMl: halfAmount ?? store.settings.halfServingMl, source: .notificationAction)
        case AlertScheduler.actionSnoozeID:
            await store.snoozeAlerts()
        case AlertScheduler.actionSleepID, AlertScheduler.actionStillSleepingID:
            await store.markSleeping(source: "Alert Action")
        case AlertScheduler.actionWakeID:
            await store.markAwake(source: "Wake Check")
        default:
            break
        }
    }
}

@main
struct MizuApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let store = HydrationStore.shared

    init() {
        UNUserNotificationCenter.current().delegate = MizuNotificationDelegate.shared
        AlertScheduler.shared.registerNotificationCategories(settings: store.settings)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                MizuTheme.obsidian.ignoresSafeArea()
                if store.settings.hasCompletedOnboarding {
                    ContentView()
                } else {
                    OnboardingFlowView()
                }
            }
            .environment(store)
            .tint(MizuTheme.cyan)
            .preferredColorScheme(.dark)
            .task {
                await store.bootstrap()
            }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                if oldPhase != .active && newPhase == .active {
                    Task { await store.bootstrap() }
                }
            }
        }
    }
}
