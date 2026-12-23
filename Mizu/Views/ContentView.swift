import SwiftUI

struct ContentView: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showingSettings = false
    @State private var showingHistory = false
    @State private var showingCupSwitcher = false
    @State private var now = Date()

    // Amount in the floating "+250 ml" pour confirmation
    @State private var driftAmountMl = 0

    // Tiered haptic triggers
    @State private var logHapticTrigger = 0
    @State private var undoHapticTrigger = 0
    @State private var goalReachedTrigger = 0
    @State private var capReachedTrigger = 0

    private var evaluation: PacingEvaluation {
        HydrationEngine.evaluate(
            cycle: store.cycle,
            wake: store.wake,
            settings: store.settings,
            now: now,
            snoozeUntil: store.snoozeUntil
        )
    }

    private var hasAlertPermissionOrScheduleIssue: Bool {
        !store.hasActiveAlertPermission || store.scheduleConfirmation.lastErrorMessage != nil
    }

    var body: some View {
        ZStack {
            obsidianBackground

            MizuStepReveal {
                dashboard
            }
        }
        .overlay(alignment: .top) { toastOverlay }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                now = Date()
            }
        }
        .task(id: store.statusBanner) {
            guard store.statusBanner != nil else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            store.clearStatusBanner()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                now = Date()
            }
        }
        // Every new drink pours, from any source. An undo exposes an older entry, so it does not.
        .onChange(of: store.cycle.entries.last) { oldEntry, newEntry in
            guard let newEntry, newEntry.id != oldEntry?.id,
                  newEntry.timestamp > (oldEntry?.timestamp ?? .distantPast) else { return }
            now = Date()
            driftAmountMl = newEntry.amountMl
            logHapticTrigger += 1
        }
        .onChange(of: evaluation.reachedTarget) { oldValue, newValue in
            if !oldValue && newValue && !evaluation.reachedUpperLimit {
                goalReachedTrigger += 1
            }
        }
        .onChange(of: evaluation.reachedUpperLimit) { oldValue, newValue in
            if !oldValue && newValue {
                capReachedTrigger += 1
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.72), trigger: logHapticTrigger)
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.5), trigger: undoHapticTrigger)
        .sensoryFeedback(.success, trigger: goalReachedTrigger)
        .sensoryFeedback(.warning, trigger: capReachedTrigger)
        .sheet(isPresented: $showingSettings) {
            SettingsView()
                .environment(store)
        }
        .sheet(isPresented: $showingHistory) {
            HistorySheetView()
                .environment(store)
        }
        .sheet(isPresented: $showingCupSwitcher) {
            CupSwitcherSheet()
                .environment(store)
        }
    }

    // MARK: - Sections

    private var dashboard: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.top, 6)
                .padding(.horizontal, 18)
                .mizuStaggered(0, offsetY: 10)

            brandHeader
                .padding(.top, 10)
                .mizuStaggered(1, offsetY: 10)

            Spacer(minLength: 8)

            LiquidVesselView(
                intakeMl: evaluation.totalIntakeMl,
                targetMl: evaluation.effectiveTargetMl,
                upperLimitMl: evaluation.upperLimitMl,
                reachedUpperLimit: evaluation.reachedUpperLimit,
                isAwake: store.wake.isAwake,
                pourTrigger: logHapticTrigger
            )
            .overlay { pourConfirmation }
            .mizuStaggered(2)

            priorityPaceRail
                .padding(.top, 12)
                .padding(.horizontal, 26)
                .mizuStaggered(3)

            Spacer(minLength: 10)

            metricsStrip
                .padding(.horizontal, 20)
                .mizuStaggered(4)

            VStack(spacing: 6) {
                bottomLogControls
                    .padding(.horizontal, 20)
                undoRow
            }
            .padding(.top, 14)
            .padding(.bottom, 10)
            .mizuStaggered(5)
        }
    }

    private var pourConfirmation: some View {
        KeyframeAnimator(initialValue: DriftFrame(), trigger: logHapticTrigger) { frame in
            Text(verbatim: "+\(driftAmountMl) ml")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(MizuTheme.cyan)
                .shadow(color: MizuTheme.cyan.opacity(0.6), radius: 8)
                .fixedSize()
                .offset(y: reduceMotion ? -52 : frame.y)
                .opacity(frame.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                MoveKeyframe(-34)
                LinearKeyframe(-94, duration: 0.9, timingCurve: .easeOut)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: reduceMotion ? 0.25 : 0.08)
                LinearKeyframe(1, duration: reduceMotion ? 0.5 : 0.3)
                LinearKeyframe(0, duration: 0.52)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var toastOverlay: some View {
        ZStack(alignment: .top) {
            if let banner = store.statusBanner {
                statusToast(banner)
                    .padding(.top, 58)
                    .padding(.horizontal, 20)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(
            reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.82),
            value: store.statusBanner
        )
    }

    private func gentle(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : animation
    }

    private var obsidianBackground: some View {
        ZStack {
            MizuTheme.obsidian
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color(red: 0.06, green: 0.14, blue: 0.24).opacity(0.65),
                    Color.clear,
                ],
                center: .init(x: 0.5, y: 0.34),
                startRadius: 20,
                endRadius: 360
            )
            .ignoresSafeArea()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                if store.wake.isAwake {
                    Button {
                        Task {
                            await store.markSleeping(source: "Manual")
                            now = Date()
                        }
                    } label: {
                        Label("Pause for Sleep", systemImage: "moon.zzz.fill")
                    }
                } else {
                    Button {
                        Task {
                            await store.markAwake(source: "Manual")
                            now = Date()
                        }
                    } label: {
                        Label("Resume Awake Mode", systemImage: "sun.max.fill")
                    }
                }

                Button {
                    Task {
                        await store.toggleGymMode()
                        now = Date()
                    }
                } label: {
                    Label(
                        store.settings.gymModeActive ? "Exit Gym Mode" : "Toggle Gym Mode",
                        systemImage: "figure.strengthtraining.traditional"
                    )
                }

                Button {
                    Task {
                        await store.snoozeAlerts(minutes: 15)
                        now = Date()
                    }
                } label: {
                    Label("Snooze 15 min", systemImage: "bell.slash.fill")
                }
                .disabled(!store.wake.isAwake || evaluation.reachedUpperLimit)

                Divider()

                Button {
                    Task {
                        await store.syncFromAppleHealth(silent: false)
                        now = Date()
                    }
                } label: {
                    Label("Sync Apple Health Now", systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(wakeDotColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: wakeDotColor.opacity(0.8), radius: 4)

                    Text(wakePillText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.opacity)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(MizuTheme.cardSurface.opacity(0.92))
                .overlay(
                    Capsule()
                        .strokeBorder(wakePillBorderColor, lineWidth: 1.1)
                )
                .clipShape(Capsule())
                .contentShape(Capsule())
                .animation(gentle(.smooth(duration: 0.4)), value: wakePillText)
                .animation(gentle(.smooth(duration: 0.4)), value: wakeDotColor)
            }
            .accessibilityLabel("Hydration state menu")

            Spacer()

            Button {
                showingHistory = true
            } label: {
                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(
                MizuGlassButtonStyle(
                    cornerRadius: 22,
                    accentBorder: MizuTheme.subtleBorder,
                    fill: MizuTheme.cardSurface.opacity(0.85)
                )
            )
            .accessibilityLabel("Hydration history")

            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(
                MizuGlassButtonStyle(
                    cornerRadius: 22,
                    accentBorder: MizuTheme.subtleBorder,
                    fill: MizuTheme.cardSurface.opacity(0.85)
                )
            )
            .accessibilityLabel("Settings")
        }
    }

    private var brandHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("水")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(MizuTheme.cyan)
                Text("M I Z U")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(3.2)
                    .foregroundStyle(Color.white.opacity(0.65))
            }

            if hasAlertPermissionOrScheduleIssue {
                Button {
                    showingSettings = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Alerts need permission — Fix")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(MizuTheme.amber)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(MizuTheme.amber.opacity(0.14))
                    .overlay(
                        Capsule()
                            .strokeBorder(MizuTheme.amber.opacity(0.42), lineWidth: 1)
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text(evaluation.statusReason)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(whisperColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
            }

            if let workoutSummary = store.wake.lastWorkoutSummary, store.settings.workoutBonusEnabled {
                Text(workoutSummary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(MizuTheme.emerald)
            }
        }
    }

    private enum PaceRailMode {
        case hidden, live, summary
    }

    private var paceRailMode: PaceRailMode {
        guard store.wake.isAwake else { return .hidden }
        return evaluation.inPriorityWindow ? .live : .summary
    }

    /// The fixed height keeps the vessel still when the mode changes.
    private var priorityPaceRail: some View {
        ZStack(alignment: .top) {
            switch paceRailMode {
            case .hidden:
                EmptyView()
            case .live:
                livePaceRail
                    .transition(.opacity)
            case .summary:
                Text(
                    "\(store.settings.priorityStart.formattedShort)–\(store.settings.priorityEnd.formattedShort) logged: \(VolumeFormatter.liters(evaluation.priorityIntakeMl)) L"
                )
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.50))
                .contentTransition(rollingNumber(Double(evaluation.priorityIntakeMl)))
                .animation(gentle(.snappy(duration: 0.35)), value: evaluation.priorityIntakeMl)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .top)
        .animation(gentle(.smooth(duration: 0.4)), value: paceRailMode)
    }

    private var livePaceRail: some View {
        let fillFrac = min(
            1.0,
            max(0.0, Double(evaluation.priorityIntakeMl) / Double(max(1, evaluation.priorityTargetMl)))
        )
        let timeFrac = min(1.0, max(0.0, evaluation.priorityTimeProgress))
        let isBehind = evaluation.cupsBehindPriority > 0

        return VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let needleX = min(width - 1, max(1, width * CGFloat(timeFrac)))
                let fillWidth = fillFrac > 0 ? max(5, width * CGFloat(fillFrac)) : 0
                // The gap starts below the rounded end of the fill, so no track shows between them.
                let gapStart = max(0, fillWidth - 2.5)

                // Each bar stays mounted. Only its width changes, so a bar never pops in or out.
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 5)

                    Capsule()
                        .fill(MizuTheme.amber.opacity(0.68))
                        .frame(width: max(0, needleX - gapStart), height: 5)
                        .offset(x: gapStart)
                        .opacity(fillFrac < timeFrac ? 1 : 0)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [MizuTheme.deepCyan, MizuTheme.cyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth, height: 5)

                    Capsule()
                        .fill(.white)
                        .frame(width: 2, height: 11)
                        .shadow(color: Color.black.opacity(0.65), radius: 2)
                        .offset(x: needleX - 1)
                }
                .frame(height: 11)
                .animation(gentle(.spring(duration: 0.7, bounce: 0)), value: [fillFrac, timeFrac])
            }
            .frame(height: 11)

            HStack(spacing: 6) {
                Text(
                    "\(VolumeFormatter.liters(evaluation.priorityIntakeMl)) / \(VolumeFormatter.liters(evaluation.priorityTargetMl)) L"
                )
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.82))
                .contentTransition(rollingNumber(Double(evaluation.priorityIntakeMl)))

                Text("·")
                    .foregroundStyle(Color.white.opacity(0.35))

                Text(priorityStatusText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isBehind ? MizuTheme.amber : MizuTheme.emerald)
                    .contentTransition(.opacity)
            }
            .animation(gentle(.snappy(duration: 0.35)), value: evaluation.priorityIntakeMl)
            .animation(gentle(.snappy(duration: 0.35)), value: priorityStatusText)
        }
    }

    private func rollingNumber(_ value: Double) -> ContentTransition {
        reduceMotion ? .opacity : .numericText(value: value)
    }

    private var priorityStatusText: String {
        if evaluation.cupsBehindPriority > 0 {
            let count = evaluation.cupsBehindPriority
            let noun = store.settings.cupPreset.shortNoun
            let plural = count == 1 ? noun : (noun.hasSuffix("s") ? "\(noun)es" : "\(noun)s")
            return "\(count) \(plural) behind"
        }
        return "On track"
    }

    private func statusToast(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(MizuTheme.cyan)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.clearStatusBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.60))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(MizuTheme.cardSurfaceElevated.opacity(0.96))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(MizuTheme.cyan.opacity(0.30), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.black.opacity(0.45), radius: 12, y: 6)
    }

    private var metricsStrip: some View {
        HStack(spacing: 0) {
            metricCell(
                value: evaluation.reachedTarget ? "Goal met" : "\(VolumeFormatter.liters(evaluation.remainingToTargetMl)) L",
                label: "Remaining",
                valueColor: evaluation.reachedTarget ? MizuTheme.emerald : .white,
                transition: rollingNumber(Double(evaluation.remainingToTargetMl))
            )

            dividerLine

            Button {
                showingSettings = true
            } label: {
                metricCell(
                    value: store.settings.alertMode.shortTitle,
                    label: "Alert Mode",
                    valueColor: .white
                )
            }
            .buttonStyle(.plain)

            dividerLine

            metricCell(
                value: nextAlertLabel,
                label: "Next Alert",
                valueColor: nextAlertValueColor,
                transition: rollingNumber(nextAlertDate?.timeIntervalSince(now) ?? 0)
            )
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(width: 1, height: 26)
    }

    private func metricCell(
        value: String,
        label: String,
        valueColor: Color,
        transition: ContentTransition = .opacity
    ) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .contentTransition(transition)
                .animation(gentle(.snappy(duration: 0.35)), value: value)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
    }

    private var bottomLogControls: some View {
        VStack(spacing: 10) {
            // Hero primary cup-driven log button
            Button {
                performLog(
                    amountMl: store.settings.servingMl,
                    vesselLabel: "1 \(store.settings.cupPreset.shortNoun.capitalized) · \(store.settings.servingMl) ml"
                )
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "drop.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.78, green: 0.95, blue: 1.0))
                    Text("I drank 1 \(store.settings.cupPreset.shortNoun) · +\(store.settings.servingMl) ml")
                        .monospacedDigit()
                }
            }
            .buttonStyle(MizuPrimaryPillButtonStyle(isEnabled: !evaluation.reachedUpperLimit))

            // Secondary 3-pill row: Half, Gym Bottle, Cup Switcher
            HStack(spacing: 9) {
                Button {
                    performLog(
                        amountMl: store.settings.halfServingMl,
                        vesselLabel: "Half \(store.settings.cupPreset.shortNoun) · \(store.settings.halfServingMl) ml"
                    )
                } label: {
                    Text("Half · +\(store.settings.halfServingMl) ml")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(MizuGlassButtonStyle())

                Button {
                    performLog(
                        amountMl: store.settings.gymBottleMl,
                        vesselLabel: "Gym bottle · \(store.settings.gymBottleMl) ml"
                    )
                } label: {
                    Text("Gym · +\(store.settings.gymBottleMl) ml")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(
                    MizuGlassButtonStyle(
                        accentBorder: store.settings.gymModeActive
                            ? MizuTheme.emerald.opacity(0.55)
                            : MizuTheme.cyan.opacity(0.28)
                    )
                )

                Button {
                    showingCupSwitcher = true
                } label: {
                    HStack(spacing: 4) {
                        Text("\(store.settings.servingMl) ml")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.65))
                    }
                    .foregroundStyle(Color.white.opacity(0.92))
                    .frame(height: 44)
                    .padding(.horizontal, 14)
                }
                .buttonStyle(
                    MizuGlassButtonStyle(
                        accentBorder: MizuTheme.strongBorder,
                        fill: MizuTheme.cardSurfaceElevated
                    )
                )
                .accessibilityLabel("Change cup size")
            }
        }
    }

    private var undoRow: some View {
        HStack {
            Button {
                undoHapticTrigger += 1
                Task {
                    await store.undoLastEntry()
                    now = Date()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Undo")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(store.cycle.entries.isEmpty ? Color.white.opacity(0.22) : Color.white.opacity(0.62))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
            }
            .buttonStyle(.plain)
            .disabled(store.cycle.entries.isEmpty)
        }
    }

    // MARK: - Actions

    private func performLog(amountMl: Int, vesselLabel: String) {
        Task {
            await store.logWater(amountMl: amountMl, source: .app, vesselLabel: vesselLabel)
            now = Date()
        }
    }

    // MARK: - Computed Labels & Colors

    private var wakeDotColor: Color {
        if evaluation.reachedUpperLimit {
            return MizuTheme.rose
        }
        if !store.wake.isAwake {
            return MizuTheme.indigo
        }
        if store.settings.gymModeActive {
            return MizuTheme.amber
        }
        return MizuTheme.emerald
    }

    private var wakePillBorderColor: Color {
        if !store.wake.isAwake {
            return MizuTheme.indigo.opacity(0.40)
        }
        if store.settings.gymModeActive {
            return MizuTheme.amber.opacity(0.40)
        }
        return MizuTheme.subtleBorder
    }

    private var wakePillText: String {
        if !store.wake.isAwake {
            return "Sleeping"
        }
        if store.settings.gymModeActive {
            return "Gym · 20m"
        }
        if let wakeDate = store.wake.lastWakeDate {
            let formatted = wakeDate.formatted(date: .omitted, time: .shortened)
            return "Awake · \(formatted)"
        }
        return "Awake"
    }

    private var whisperColor: Color {
        if evaluation.reachedUpperLimit {
            return MizuTheme.roseSoft
        }
        if !store.wake.isAwake || evaluation.inQuietWindow {
            return MizuTheme.indigoSoft
        }
        if store.settings.gymModeActive {
            return MizuTheme.amber
        }
        return Color(red: 0.56, green: 0.76, blue: 0.92)
    }

    private var nextAlertLabel: String {
        if hasAlertPermissionOrScheduleIssue {
            return "Off"
        }
        if evaluation.reachedUpperLimit {
            return "Cap Stop"
        }
        if evaluation.reachedTarget {
            return "Done"
        }
        if !store.wake.isAwake || evaluation.inQuietWindow {
            return "Paused"
        }
        guard let nextAlertDate else { return "Paused" }
        return VolumeFormatter.durationUntil(nextAlertDate, from: now)
    }

    private var nextAlertDate: Date? {
        store.scheduleConfirmation.nextConfirmedFireDate ?? evaluation.nextAlertDate
    }

    private var nextAlertValueColor: Color {
        if hasAlertPermissionOrScheduleIssue {
            return MizuTheme.amber
        }
        if evaluation.reachedUpperLimit {
            return MizuTheme.roseSoft
        }
        if evaluation.reachedTarget {
            return MizuTheme.emerald
        }
        return .white
    }
}

private struct DriftFrame {
    var y: CGFloat = -34
    var opacity: Double = 0
}
