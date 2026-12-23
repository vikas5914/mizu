import AlarmKit
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var confirmReset = false
    @State private var showingCupPicker = false
    @State private var isRequestingPermission = false
    @State private var isTesting = false
    @State private var isSyncing = false
    @State private var testMessage: String?
    @State private var syncMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    alertModeSection
                    cupAndTargetsSection
                    pacingSection
                    sleepSafetySection
                    whoopHealthSection
                    cycleSection
                }
                .listRowBackground(MizuTheme.cardSurface)
                .listRowSeparatorTint(MizuTheme.subtleBorder)
            }
            .scrollContentBackground(.hidden)
            .background(MizuTheme.sheetBackground)
            .navigationTitle("Mizu Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Start a fresh hydration cycle?",
                isPresented: $confirmReset,
                titleVisibility: .visible
            ) {
                Button("Start New Cycle (0.00 L)", role: .destructive) {
                    Task {
                        await store.startNewCycleManually()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This resets today's counter to 0.00 L and reschedules your alerts.")
            }
        }
        .tint(MizuTheme.cyan)
        .sheet(isPresented: $showingCupPicker) {
            CupSwitcherSheet(showsLogger: false)
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(MizuTheme.sheetBackground)
        .presentationCornerRadius(28)
    }

    // MARK: - Alert Mode & Permissions

    private var alertModeSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Alert Mode", selection: binding(\.alertMode)) {
                    ForEach(AlertMode.allCases) { mode in
                        Text(mode.shortTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(store.settings.alertMode.behaviorCopy(for: store.settings))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)

            permissionRow("Notifications", systemImage: "bell.badge.fill", state: notificationState)

            if notificationState == .allowed {
                statusRow(
                    "Time Sensitive",
                    systemImage: "clock.badge.exclamationmark.fill",
                    badge: store.timeSensitiveEnabled
                        ? MizuStatusBadge(text: "On", color: MizuTheme.emerald)
                        : MizuStatusBadge(text: "Off", color: MizuTheme.amber)
                )
            }

            if usesAlarms {
                permissionRow("AlarmKit", systemImage: "alarm.fill", state: alarmState)
            }

            if needsGrant {
                Button {
                    grantMissingPermissions()
                } label: {
                    actionLabel(
                        "Grant Alert Permissions",
                        systemImage: "checkmark.shield.fill",
                        isBusy: isRequestingPermission
                    )
                }
                .disabled(isRequestingPermission)
            }

            if needsSystemSettings {
                Button {
                    openURL(MizuLinks.appSettings)
                } label: {
                    actionLabel("Open iOS Settings", systemImage: "gear")
                }
            }

            Button(action: sendTestAlert) {
                actionLabel(
                    "Send 5s Test Alert",
                    systemImage: "bell.fill",
                    isBusy: isTesting,
                    isEnabled: store.hasActiveAlertPermission
                )
            }
            .disabled(isTesting || !store.hasActiveAlertPermission)
        } header: {
            Text("Alert Mode & Permissions")
        } footer: {
            Text(testMessage ?? "A test alert never logs water.")
        }
    }

    private var notificationState: MizuPermissionState {
        MizuPermissionState(store.notificationStatus)
    }

    private var alarmState: MizuPermissionState {
        MizuPermissionState(store.alarmStatus)
    }

    private var usesAlarms: Bool {
        store.settings.alertMode != .notifications
    }

    private var needsGrant: Bool {
        notificationState == .notSet || (usesAlarms && alarmState == .notSet)
    }

    private var needsSystemSettings: Bool {
        notificationState == .denied
            || (usesAlarms && alarmState == .denied)
            || (notificationState == .allowed && !store.timeSensitiveEnabled)
    }

    private func grantMissingPermissions() {
        isRequestingPermission = true
        Task {
            if notificationState == .notSet {
                _ = await store.requestNotificationPermission()
            }
            if usesAlarms && alarmState == .notSet {
                _ = await store.requestAlarmPermission()
            }
            await store.refreshPermissionStates()
            isRequestingPermission = false
        }
    }

    private func sendTestAlert() {
        isTesting = true
        Task {
            await store.triggerTestAlert()
            testMessage = store.statusBanner.map { "\($0) A test alert never logs water." }
            isTesting = false
        }
    }

    // MARK: - Cup & Targets

    private var cupAndTargetsSection: some View {
        Section {
            Button {
                showingCupPicker = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: store.settings.cupPreset.systemImage)
                        .font(.system(size: 18))
                        .foregroundStyle(MizuTheme.cyan)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(store.settings.cupPreset.title) · \(store.settings.servingMl) ml")
                            .foregroundStyle(.white)
                        Text(verbatim: "Gym bottle · \(store.settings.gymBottleMl) ml")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .monospacedDigit()
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .contentShape(Rectangle())
            }
            .accessibilityHint("Changes your cup and gym bottle sizes")

            stepperRow(
                "Daily Target",
                value: "\(VolumeFormatter.litersShort(store.settings.dailyTargetMl)) L",
                color: MizuTheme.cyan,
                keyPath: \.dailyTargetMl,
                range: MizuLimits.minDailyTargetMl...store.settings.upperLimitMl,
                step: 250
            )

            stepperRow(
                "Hard Upper Limit",
                value: "\(VolumeFormatter.litersShort(store.settings.upperLimitMl)) L",
                color: MizuTheme.roseSoft,
                keyPath: \.upperLimitMl,
                range: MizuLimits.minUpperLimitMl...MizuLimits.hardUpperLimitCeilingMl,
                step: 250
            )
        } header: {
            Text("Cup & Targets")
        } footer: {
            Text("Mizu cancels every alert at your Hard Upper Limit. The limit cannot go above \(VolumeFormatter.litersShort(MizuLimits.hardUpperLimitCeilingMl)) L.")
        }
    }

    // MARK: - Dynamic Priority Pacing

    private var pacingSection: some View {
        let settings = store.settings
        let intervals = HydrationEngine.adaptiveIntervals(for: settings)

        return Section {
            DatePicker("Priority Start", selection: clockBinding(\.priorityStart), displayedComponents: .hourAndMinute)
            DatePicker("Priority End", selection: clockBinding(\.priorityEnd), displayedComponents: .hourAndMinute)

            Toggle(isOn: binding(\.useAdaptivePacing)) {
                titled(
                    "Adaptive Pacing",
                    settings.useAdaptivePacing
                        ? "1 \(settings.cupPreset.shortNoun) every \(intervals.priority)m in priority hours, every \(intervals.standard)m at night."
                        : "Off. Mizu uses your own intervals."
                )
            }

            if !settings.useAdaptivePacing {
                stepperRow(
                    "Priority Interval",
                    value: "\(settings.priorityIntervalMinutes)m",
                    keyPath: \.priorityIntervalMinutes,
                    range: 20...120,
                    step: 5
                )
                stepperRow(
                    "Night / Gym Interval",
                    value: "\(settings.standardIntervalMinutes)m",
                    keyPath: \.standardIntervalMinutes,
                    range: 25...180,
                    step: 5
                )
            }

            Toggle(isOn: Binding(
                get: { store.settings.gymModeActive },
                set: { isOn in
                    guard isOn != store.settings.gymModeActive else { return }
                    Task { await store.toggleGymMode() }
                }
            )) {
                titled("Gym Mode", "Quiet sip alerts every 20m. No alarms.")
            }

            if settings.alertMode != .alarmKit {
                stepperRow(
                    "Repeat Nudge",
                    value: "After \(settings.repeatNudgeMinutes)m",
                    keyPath: \.repeatNudgeMinutes,
                    range: 5...30,
                    step: 5
                )
            }

            if settings.alertMode == .both {
                stepperRow(
                    "Escalate to Alarm",
                    value: "After \(settings.escalationAlarmAfterMinutes)m",
                    keyPath: \.escalationAlarmAfterMinutes,
                    range: (settings.repeatNudgeMinutes + 5)...45,
                    step: 5
                )
            }
        } header: {
            Text("\(settings.priorityStart.formattedShort)–\(settings.priorityEnd.formattedShort) Pacing")
        } footer: {
            if escalationIsTooLate(priorityInterval: intervals.priority) {
                Text("The alarm cannot ring in priority hours. The next alert comes after \(intervals.priority)m, before the alarm time.")
                    .foregroundStyle(MizuTheme.amber)
            } else {
                Text("Shorter intervals in priority hours help you drink early.")
            }
        }
    }

    /// The engine drops an escalation alarm that lands within 2 minutes of the next round.
    private func escalationIsTooLate(priorityInterval: Int) -> Bool {
        store.settings.alertMode == .both
            && !store.settings.gymModeActive
            && store.settings.escalationAlarmAfterMinutes >= priorityInterval - 2
    }

    // MARK: - Sleep Safety & Shortcuts

    private var sleepSafetySection: some View {
        Section {
            Toggle(isOn: binding(\.enforceQuietWindow)) {
                titled("Quiet Window", "Pauses every alert at these hours, also without Sleep Focus.")
            }

            if store.settings.enforceQuietWindow {
                DatePicker("Quiet Start", selection: clockBinding(\.quietStart), displayedComponents: .hourAndMinute)
                DatePicker("Quiet End", selection: clockBinding(\.quietEnd), displayedComponents: .hourAndMinute)
            }

            MizuVerificationRow(title: "Pause Mizu for Sleep", isVerified: store.wake.sleepFocusPauseVerified)
            MizuVerificationRow(title: "Start Mizu Awake Mode", isVerified: store.wake.sleepFocusWakeVerified)

            Button {
                openURL(MizuLinks.shortcuts)
            } label: {
                actionLabel("Open Shortcuts", systemImage: "arrow.up.forward.app")
            }
        } header: {
            Text("Sleep Safety & Shortcuts")
        } footer: {
            Text("In Shortcuts, add two Sleep Focus automations. When Turning On runs \"Pause Mizu for Sleep\". When Turning Off runs \"Start Mizu Awake Mode\". Select Run Immediately for both.")
        }
    }

    // MARK: - Apple Health & Wearables

    private var whoopHealthSection: some View {
        Section {
            Toggle("Sync Sleep & Workouts via Apple Health", isOn: Binding(
                get: { store.settings.appleHealthSyncEnabled },
                set: { isOn in
                    Task {
                        await store.updateSettings { $0.appleHealthSyncEnabled = isOn }
                        if isOn {
                            await store.requestAppleHealthPermission()
                        }
                    }
                }
            ))

            Toggle("Save Water to Apple Health", isOn: binding(\.writeWaterToAppleHealth))

            Toggle(isOn: binding(\.workoutBonusEnabled)) {
                titled("Gym Workout Bonus", "Raises your goal after a workout. The hard limit does not change.")
            }

            if store.settings.workoutBonusEnabled {
                stepperRow(
                    "Bonus Amount",
                    value: "+\(store.settings.workoutBonusMl) ml",
                    keyPath: \.workoutBonusMl,
                    range: 0...1000,
                    step: 50
                )
            }

            Button(action: syncWhoop) {
                HStack {
                    actionLabel(
                        "Sync Apple Health Now",
                        systemImage: "heart.text.square.fill",
                        isBusy: isSyncing,
                        isEnabled: store.settings.appleHealthSyncEnabled
                    )
                    Spacer(minLength: 0)
                    if let lastSync = store.wake.lastHealthSyncDate {
                        Text(lastSync, format: .relative(presentation: .named))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .disabled(isSyncing || !store.settings.appleHealthSyncEnabled)
        } header: {
            Text("Apple Health & Wearables")
        } footer: {
            Text(syncMessage ?? "Works with Apple Watch, iPhone Sleep Schedule, Oura, Garmin, or any app writing to Apple Health. If you use WHOOP (More → App Settings → Integrations → Apple Health), Mizu prioritizes its wake-up and workouts automatically.")
        }
    }

    private func syncWhoop() {
        isSyncing = true
        Task {
            if store.healthAuthorized {
                await store.syncFromAppleHealth(silent: false)
            } else {
                await store.requestAppleHealthPermission()
            }
            syncMessage = store.statusBanner
            isSyncing = false
        }
    }

    // MARK: - Cycle & Setup

    private var cycleSection: some View {
        Section("Cycle & Setup") {
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                Label("Start Fresh Cycle", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(MizuTheme.rose)
            }

            Button(action: rerunOnboarding) {
                actionLabel("Re-run Onboarding", systemImage: "sparkles")
            }
        }
    }

    private func rerunOnboarding() {
        dismiss()
        Task { await store.updateSettings { $0.hasCompletedOnboarding = false } }
    }

    // MARK: - Row builders

    private func titled(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionLabel(
        _ title: String,
        systemImage: String,
        isBusy: Bool = false,
        isEnabled: Bool = true
    ) -> some View {
        Label {
            Text(title).fontWeight(.medium)
        } icon: {
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: systemImage)
            }
        }
        .foregroundStyle(isEnabled ? MizuTheme.cyan : .white.opacity(0.35))
    }

    private func permissionRow(_ title: String, systemImage: String, state: MizuPermissionState) -> some View {
        let badge = switch state {
        case .allowed: MizuStatusBadge(text: "Allowed", color: MizuTheme.emerald)
        case .denied: MizuStatusBadge(text: "Denied", color: MizuTheme.rose)
        case .notSet: MizuStatusBadge(text: "Not Set", color: MizuTheme.amber)
        }
        return statusRow(title, systemImage: systemImage, badge: badge)
    }

    private func statusRow(_ title: String, systemImage: String, badge: MizuStatusBadge) -> some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(MizuTheme.cyan)
            }
            Spacer(minLength: 0)
            badge
        }
        .accessibilityElement(children: .combine)
    }

    private func stepperRow(
        _ title: String,
        value: String,
        color: Color = .secondary,
        keyPath: WritableKeyPath<MizuSettings, Int> & Sendable,
        range: ClosedRange<Int>,
        step: Int
    ) -> some View {
        Stepper(value: binding(keyPath), in: range, step: step) {
            HStack {
                Text(title)
                Spacer(minLength: 4)
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
    }

    // MARK: - Bindings

    private func binding<Value>(_ keyPath: WritableKeyPath<MizuSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                Task { await store.updateSettings { $0[keyPath: keyPath] = newValue } }
            }
        )
    }

    private func clockBinding(_ keyPath: WritableKeyPath<MizuSettings, ClockTime>) -> Binding<Date> {
        let clock = binding(keyPath)
        return Binding(
            get: { clock.wrappedValue.asDate() },
            set: { clock.wrappedValue = ClockTime.from(date: $0) }
        )
    }
}
