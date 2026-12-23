import AlarmKit
import SwiftUI
import UIKit
import UserNotifications

struct OnboardingFlowView: View {
    @Environment(HydrationStore.self) private var store

    var body: some View {
        OnboardingContent(settings: store.settings)
    }
}

private enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case schedule = 1
    case cup = 2
    case goal = 3
    case alerts = 4
    case sleepFocus = 5

    static let setupStepCount = 5
}

private enum ArrivalPhase: Int, Comparable {
    case initial = 0
    case dropletFall = 1
    case impact = 2
    case halo = 3
    case title = 4
    case pills = 5
    case ready = 6

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

private struct OnboardingContent: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @Namespace private var alertModeNamespace

    @State private var step: OnboardingStep = .welcome
    @State private var movesForward = true
    @State private var draft: MizuSettings

    // Welcome choreography state
    @State private var arrivalPhase: ArrivalPhase = .initial
    @State private var arrivalSkipped = false
    @State private var heroIntakeMl = 0
    @State private var heroPour = 0
    @State private var rippleExpanded = false
    @State private var impactHapticTrigger = 0

    // Permissions & WHOOP state
    @State private var requestInFlight: PermissionKind?
    @State private var askedForHealth = false
    @State private var checkedForWhoopSleep = false
    @State private var permissionGrantedTrigger = 0

    // Exit curtain state
    @State private var isFinishing = false
    @State private var exitWaveStartDate: Date?
    @State private var exitFadeOpacity: Double = 0
    @State private var finishHapticTrigger = 0

    private enum PermissionKind {
        case notifications
        case alarms
        case health
    }

    init(settings: MizuSettings) {
        _draft = State(initialValue: settings)
    }

    var body: some View {
        ZStack {
            OnboardingAmbientBackdrop(
                step: step,
                welcomeHaloVisible: arrivalPhase >= .halo,
                reduceMotion: reduceMotion,
                isActiveScene: scenePhase == .active
            )

            VStack(spacing: 0) {
                if step != .welcome {
                    topBar
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                ScrollViewReader { scrollProxy in
                    GeometryReader { geo in
                        ScrollView {
                            Color.clear
                                .frame(height: 0)
                                .id("onboardingStepTop")

                            stepContainer(minWelcomeHeight: max(0, geo.size.height - 28))
                                .padding(.horizontal, 20)
                                .padding(.top, step == .welcome ? 8 : 14)
                                .padding(.bottom, 24)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: step) { _, _ in
                            scrollProxy.scrollTo("onboardingStepTop", anchor: .top)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }

            if let exitWaveStartDate {
                ExitWaveCurtainView(startDate: exitWaveStartDate)
                    .ignoresSafeArea()
                    .allowsHitTesting(true)
            }

            if exitFadeOpacity > 0 {
                MizuTheme.obsidian
                    .opacity(exitFadeOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(true)
            }
        }
        .tint(MizuTheme.cyan)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .light), trigger: step)
        .sensoryFeedback(.impact(weight: .medium), trigger: impactHapticTrigger)
        .sensoryFeedback(.success, trigger: permissionGrantedTrigger)
        .sensoryFeedback(.success, trigger: finishHapticTrigger)
        .onChange(of: store.notificationStatus) { oldValue, newValue in
            if MizuPermissionState(oldValue) != .allowed && MizuPermissionState(newValue) == .allowed {
                permissionGrantedTrigger += 1
            }
        }
        .onChange(of: store.alarmStatus) { oldValue, newValue in
            if MizuPermissionState(oldValue) != .allowed && MizuPermissionState(newValue) == .allowed {
                permissionGrantedTrigger += 1
            }
        }
        .onChange(of: store.healthAuthorized) { oldValue, newValue in
            if !oldValue && newValue {
                permissionGrantedTrigger += 1
            }
        }
        .onChange(of: store.wake.lastWhoopSleepEnd) { oldValue, newValue in
            if oldValue == nil && newValue != nil {
                permissionGrantedTrigger += 1
            }
        }
    }

    // MARK: - Chrome

    private var topBar: some View {
        let progress = CGFloat(max(1, step.rawValue)) / CGFloat(OnboardingStep.setupStepCount)

        return HStack(spacing: 10) {
            Button {
                move(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            .disabled(isFinishing)

            GeometryReader { geo in
                let fillWidth = max(6, geo.size.width * progress)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 3)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [MizuTheme.deepCyan, MizuTheme.cyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillWidth, height: 3)
                        .shadow(color: MizuTheme.cyan.opacity(0.70), radius: 6)
                        .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: step)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue) of \(OnboardingStep.setupStepCount)")

            Image(systemName: "drop.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MizuTheme.cyan)
                .shadow(color: MizuTheme.cyan.opacity(0.75), radius: 6)
                .symbolEffect(.bounce, value: step)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
    }

    private var bottomBar: some View {
        let welcomeCtaRevealed = step != .welcome || arrivalPhase >= .ready || reduceMotion

        return Button {
            if step == .sleepFocus {
                finish()
            } else {
                move(by: 1)
            }
        } label: {
            Text(primaryTitle)
                .contentTransition(.opacity)
        }
        .buttonStyle(MizuPrimaryPillButtonStyle(isEnabled: canContinue, isBusy: isFinishing))
        .disabled(!canContinue)
        .opacity(welcomeCtaRevealed ? 1 : 0.02)
        .offset(y: welcomeCtaRevealed ? 0 : 16)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.entrance, value: welcomeCtaRevealed)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background {
            LinearGradient(
                stops: [
                    .init(color: MizuTheme.obsidian.opacity(0), location: 0),
                    .init(color: MizuTheme.obsidian.opacity(step == .welcome ? 0.85 : 1), location: 0.32),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Begin Setup"
        case .schedule: "Continue"
        case .cup: "Use \(draft.servingMl) ml"
        case .goal: "Set \(VolumeFormatter.litersShort(draft.dailyTargetMl)) L Goal"
        case .alerts: hasActiveAlertPermission ? "Continue" : "Continue Without Alerts"
        case .sleepFocus: "Start Mizu"
        }
    }

    private var hasActiveAlertPermission: Bool {
        let notificationsAllowed = MizuPermissionState(store.notificationStatus) == .allowed
        let alarmsAllowed = MizuPermissionState(store.alarmStatus) == .allowed
        switch draft.alertMode {
        case .notifications: return notificationsAllowed
        case .alarmKit: return alarmsAllowed
        case .both: return notificationsAllowed || alarmsAllowed
        }
    }

    private var canContinue: Bool {
        switch step {
        case .welcome: !isFinishing
        case .schedule: draft.priorityStart != draft.priorityEnd && draft.quietStart != draft.quietEnd
        case .cup, .goal: true
        case .alerts: requestInFlight == nil
        case .sleepFocus: !isFinishing
        }
    }

    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: movesForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: movesForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private func move(by offset: Int) {
        guard let next = OnboardingStep(rawValue: step.rawValue + offset) else { return }
        if step == .welcome {
            arrivalSkipped = true
            arrivalPhase = .ready
            heroIntakeMl = draft.dailyTargetMl
            rippleExpanded = true
        }
        movesForward = offset > 0
        if step != .welcome {
            saveDraft()
        }
        withAnimation(reduceMotion ? .easeOut(duration: 0.22) : MizuMotion.step) {
            step = next
        }
    }

    /// Copies only the fields that onboarding owns, so other settings keep their stored values.
    private func saveDraft() {
        let snapshot = draft
        Task {
            await persistDraft(snapshot)
        }
    }

    private func persistDraft(_ snapshot: MizuSettings) async {
        await store.updateSettings {
            $0.priorityStart = snapshot.priorityStart
            $0.priorityEnd = snapshot.priorityEnd
            $0.quietStart = snapshot.quietStart
            $0.quietEnd = snapshot.quietEnd
            $0.enforceQuietWindow = snapshot.enforceQuietWindow
            $0.servingMl = snapshot.servingMl
            $0.cupPreset = snapshot.cupPreset
            $0.gymBottleMl = snapshot.gymBottleMl
            $0.dailyTargetMl = snapshot.dailyTargetMl
            $0.alertMode = snapshot.alertMode
        }
    }

    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        finishHapticTrigger += 1
        let finalDraft = draft

        Task {
            store.clearStatusBanner()
            async let saved: Void = persistDraft(finalDraft)

            if reduceMotion {
                withAnimation(.easeInOut(duration: 0.30)) {
                    exitFadeOpacity = 1
                }
                try? await Task.sleep(for: .milliseconds(300))
            } else {
                exitWaveStartDate = Date()
                try? await Task.sleep(for: .milliseconds(650))
            }

            _ = await saved
            await store.completeOnboarding()
            isFinishing = false
        }
    }

    // MARK: - Step Routing

    @ViewBuilder
    private func stepContainer(minWelcomeHeight: CGFloat) -> some View {
        switch step {
        case .welcome:
            welcomeStep(minHeight: minWelcomeHeight)
                .transition(stepTransition)
        case .schedule:
            MizuStepReveal { scheduleStep }
                .transition(stepTransition)
        case .cup:
            MizuStepReveal { cupStep }
                .transition(stepTransition)
        case .goal:
            MizuStepReveal {
                GoalStepView(draft: $draft)
            }
            .transition(stepTransition)
        case .alerts:
            MizuStepReveal { alertsStep }
                .transition(stepTransition)
        case .sleepFocus:
            MizuStepReveal { sleepFocusStep }
                .transition(stepTransition)
        }
    }

    private func stepHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.title, design: .rounded, weight: .light))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }

    // MARK: - Step 0: Cinematic Welcome

    private func welcomeStep(minHeight: CGFloat) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 10)

            welcomeHeroStage

            VStack(spacing: 10) {
                Text("水")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(MizuTheme.cyan)
                    .shadow(color: MizuTheme.cyan.opacity(0.55), radius: 12)
                    .blur(radius: (arrivalPhase >= .title || reduceMotion) ? 0 : 12)
                    .opacity((arrivalPhase >= .title || reduceMotion) ? 1 : 0)
                    .scaleEffect((arrivalPhase >= .title || reduceMotion) ? 1 : 0.86)
                    .animation(reduceMotion ? .easeOut(duration: 0.25) : MizuMotion.entrance, value: arrivalPhase)

                Text("MIZU")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .tracking((arrivalPhase >= .title || reduceMotion) ? 5 : 12)
                    .foregroundStyle(.white.opacity(0.88))
                    .opacity((arrivalPhase >= .title || reduceMotion) ? 1 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.65, bounce: 0.10), value: arrivalPhase)

                Text("Stay hydrated on your shift.")
                    .font(.system(.title3, design: .rounded, weight: .light))
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity((arrivalPhase >= .title || reduceMotion) ? 1 : 0)
                    .offset(y: (arrivalPhase >= .title || reduceMotion) ? 0 : 14)
                    .animation(
                        reduceMotion ? .easeOut(duration: 0.25) : MizuMotion.entrance.delay(0.08),
                        value: arrivalPhase
                    )
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Mizu. Stay hydrated on your shift.")

            welcomeValuePills

            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            skipWelcomeChoreography()
        }
        .task {
            await runWelcomeChoreography()
        }
    }

    private var welcomeHeroStage: some View {
        let vesselShown = arrivalPhase >= .impact || reduceMotion
        let dropletVisible = arrivalPhase == .dropletFall && !reduceMotion

        return ZStack {
            if arrivalPhase >= .halo {
                WelcomeBreathingHalo(
                    reduceMotion: reduceMotion,
                    isActiveScene: scenePhase == .active
                )
                .transition(.opacity)
            }

            if !reduceMotion && arrivalPhase >= .impact {
                Circle()
                    .strokeBorder(
                        MizuTheme.cyan.opacity(rippleExpanded ? 0 : 0.85),
                        lineWidth: rippleExpanded ? 1.0 : 2.6
                    )
                    .frame(width: 96, height: 96)
                    .scaleEffect(rippleExpanded ? 2.45 : 0.35)
                    .animation(.easeOut(duration: 0.72), value: rippleExpanded)
                    .allowsHitTesting(false)

                Circle()
                    .strokeBorder(
                        MizuTheme.cyan.opacity(rippleExpanded ? 0 : 0.45),
                        lineWidth: 1.4
                    )
                    .frame(width: 72, height: 72)
                    .scaleEffect(rippleExpanded ? 1.95 : 0.25)
                    .animation(.easeOut(duration: 0.58).delay(0.06), value: rippleExpanded)
                    .allowsHitTesting(false)
            }

            LiquidVesselView(
                intakeMl: heroIntakeMl,
                targetMl: draft.dailyTargetMl,
                upperLimitMl: draft.upperLimitMl,
                reachedUpperLimit: false,
                isAwake: true,
                compact: true,
                showsReadout: false,
                pourTrigger: heroPour
            )
            .scaleEffect(vesselShown ? 1.0 : 0.25)
            .opacity(vesselShown ? 1.0 : 0.0)
            .animation(reduceMotion ? .easeOut(duration: 0.30) : MizuMotion.hero, value: vesselShown)
            .accessibilityHidden(true)

            if !reduceMotion {
                Image(systemName: "drop.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.76, green: 0.96, blue: 1.0), MizuTheme.cyan, MizuTheme.deepCyan],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: MizuTheme.cyan.opacity(0.90), radius: 14)
                    .scaleEffect(
                        x: arrivalPhase >= .impact ? 1.45 : (dropletVisible ? 0.84 : 0.72),
                        y: arrivalPhase >= .impact ? 0.42 : (dropletVisible ? 1.24 : 0.95)
                    )
                    .offset(y: arrivalPhase >= .dropletFall ? 0 : -156)
                    .opacity(dropletVisible ? 1 : 0)
                    .animation(
                        arrivalPhase == .dropletFall
                            ? .easeIn(duration: 0.46)
                            : .easeOut(duration: 0.16),
                        value: arrivalPhase
                    )
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 236)
        .frame(maxWidth: .infinity)
    }

    private var welcomeValuePills: some View {
        let pills: [(icon: String, text: String, color: Color)] = [
            ("drop.fill", "\(draft.priorityWindowText) pacing", MizuTheme.cyan),
            ("bell.and.waves.left.and.right.fill", "Smart alarm escalation", MizuTheme.amber),
            ("moon.zzz.fill", "Quiet while you sleep", MizuTheme.indigo),
        ]

        return ViewThatFits(in: .horizontal) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    welcomePill(icon: pills[0].icon, text: pills[0].text, color: pills[0].color, index: 0)
                    welcomePill(icon: pills[1].icon, text: pills[1].text, color: pills[1].color, index: 1)
                }
                welcomePill(icon: pills[2].icon, text: pills[2].text, color: pills[2].color, index: 2)
            }

            VStack(spacing: 8) {
                ForEach(Array(pills.enumerated()), id: \.offset) { index, pill in
                    welcomePill(icon: pill.icon, text: pill.text, color: pill.color, index: index)
                }
            }
        }
    }

    private func welcomePill(icon: String, text: String, color: Color, index: Int) -> some View {
        let shown = arrivalPhase >= .pills || reduceMotion

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(MizuTheme.cardSurface.opacity(0.86), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.28), lineWidth: 1)
        )
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 14)
        .scaleEffect(shown ? 1 : 0.94)
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.22)
                : MizuMotion.entrance.delay(Double(index) * 0.08),
            value: shown
        )
    }

    private func skipWelcomeChoreography() {
        guard arrivalPhase < .ready else { return }
        arrivalSkipped = true
        let needsPour = heroIntakeMl == 0
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.entrance) {
            arrivalPhase = .ready
            heroIntakeMl = draft.dailyTargetMl
            rippleExpanded = true
            if needsPour {
                heroPour += 1
            }
        }
    }

    private func runWelcomeChoreography() async {
        guard arrivalPhase < .ready else {
            heroIntakeMl = draft.dailyTargetMl
            return
        }

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.30)) {
                arrivalPhase = .ready
                heroIntakeMl = draft.dailyTargetMl
                rippleExpanded = true
            }
            return
        }

        do {
            try await Task.sleep(for: .milliseconds(80))
            guard !arrivalSkipped else { return }
            arrivalPhase = .dropletFall

            try await Task.sleep(for: .milliseconds(470))
            guard !arrivalSkipped else { return }
            impactHapticTrigger += 1
            withAnimation(MizuMotion.hero) {
                arrivalPhase = .impact
                heroIntakeMl = draft.dailyTargetMl
                heroPour += 1
            }

            try await Task.sleep(for: .milliseconds(20))
            guard !arrivalSkipped else { return }
            rippleExpanded = true

            try await Task.sleep(for: .milliseconds(280))
            guard !arrivalSkipped else { return }
            withAnimation(.easeInOut(duration: 0.55)) {
                arrivalPhase = .halo
            }

            try await Task.sleep(for: .milliseconds(250))
            guard !arrivalSkipped else { return }
            withAnimation(MizuMotion.entrance) {
                arrivalPhase = .title
            }

            try await Task.sleep(for: .milliseconds(400))
            guard !arrivalSkipped else { return }
            withAnimation(MizuMotion.entrance) {
                arrivalPhase = .pills
            }

            try await Task.sleep(for: .milliseconds(300))
            guard !arrivalSkipped else { return }
            withAnimation(MizuMotion.entrance) {
                arrivalPhase = .ready
            }
        } catch {
            return
        }
    }

    // MARK: - Step 1: Schedule

    private var scheduleStep: some View {
        let priorityTrigger = draft.priorityStart.minutesFromMidnight * 1440 + draft.priorityEnd.minutesFromMidnight
        let quietTrigger = draft.quietStart.minutesFromMidnight * 1440 + draft.quietEnd.minutesFromMidnight + (draft.enforceQuietWindow ? 1 : 0)

        return VStack(spacing: 14) {
            stepHeader(
                "Hydration built for your shift.",
                "Drink early in your priority hours. Sleep without alerts."
            )
            .mizuStaggered(0)

            ShiftDayBar(
                settings: draft,
                reduceMotion: reduceMotion,
                isActiveScene: scenePhase == .active
            )
            .mizuSetupCard()
            .mizuStaggered(1)

            timeWindowCard(
                title: "Priority hours",
                detail: "Mizu asks more often here, so you do not catch up late.",
                systemImage: "drop.fill",
                color: MizuTheme.cyan,
                iconTrigger: priorityTrigger,
                start: clockBinding(\.priorityStart),
                end: clockBinding(\.priorityEnd)
            )
            .mizuStaggered(2)

            timeWindowCard(
                title: "Quiet hours",
                detail: draft.enforceQuietWindow
                    ? "No alerts and no alarms while you sleep."
                    : "Quiet hours are off. Change a time to turn them on.",
                systemImage: "moon.zzz.fill",
                color: MizuTheme.indigo,
                iconTrigger: quietTrigger,
                start: quietBinding(\.quietStart),
                end: quietBinding(\.quietEnd)
            )
            .mizuStaggered(3)

            if let scheduleWarning {
                Label(scheduleWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(MizuTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .mizuStaggered(4)
            }
        }
    }

    private var scheduleWarning: String? {
        if draft.priorityStart == draft.priorityEnd {
            return "Priority hours need a different start and end time."
        }
        if draft.quietStart == draft.quietEnd {
            return "Quiet hours need a different start and end time."
        }
        if ShiftDayBreakdown(settings: draft).overlapMinutes > 0 {
            return "These hours overlap. Quiet hours win, so alerts stay paused in the overlap."
        }
        return nil
    }

    private func timeWindowCard(
        title: String,
        detail: String,
        systemImage: String,
        color: Color,
        iconTrigger: Int,
        start: Binding<Date>,
        end: Binding<Date>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title).foregroundStyle(.white.opacity(0.92))
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: iconTrigger)
            }
            .font(.subheadline.weight(.medium))

            HStack(spacing: 8) {
                DatePicker("\(title) start", selection: start, displayedComponents: .hourAndMinute)
                Image(systemName: "arrow.right")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.4))
                    .accessibilityHidden(true)
                DatePicker("\(title) end", selection: end, displayedComponents: .hourAndMinute)
                Spacer(minLength: 0)
            }
            .labelsHidden()
            .datePickerStyle(.compact)

            Text(detail)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .mizuSetupCard()
    }

    private func clockBinding(_ keyPath: WritableKeyPath<MizuSettings, ClockTime>) -> Binding<Date> {
        Binding(
            get: { draft[keyPath: keyPath].asDate() },
            set: { newDate in
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step) {
                    draft[keyPath: keyPath] = ClockTime.from(date: newDate)
                }
            }
        )
    }

    private func quietBinding(_ keyPath: WritableKeyPath<MizuSettings, ClockTime>) -> Binding<Date> {
        let base = clockBinding(keyPath)
        return Binding(
            get: { base.wrappedValue },
            set: { newDate in
                base.wrappedValue = newDate
                draft.enforceQuietWindow = true
            }
        )
    }

    // MARK: - Step 2: Cup

    private var cupStep: some View {
        VStack(spacing: 14) {
            stepHeader(
                "Pick the cup you really use.",
                "Every alert asks for one of these. A smaller cup means more frequent sips."
            )
            .mizuStaggered(0)

            CupSizePickerView(
                servingMl: $draft.servingMl,
                cupPreset: $draft.cupPreset,
                gymBottleMl: $draft.gymBottleMl,
                dailyTargetMl: draft.dailyTargetMl,
                priorityIntervalMinutes: HydrationEngine.adaptiveIntervals(for: draft).priority,
                priorityWindowText: draft.priorityWindowText
            )
            .mizuStaggered(1)
        }
    }

    // MARK: - Step 4: Alerts

    private var alertsStep: some View {
        VStack(spacing: 14) {
            stepHeader(
                "Choose how Mizu alerts you.",
                "You can change this at any time in Settings."
            )
            .mizuStaggered(0)

            VStack(spacing: 10) {
                ForEach(AlertMode.allCases) { mode in
                    alertModeCard(mode)
                }
            }
            .sensoryFeedback(.selection, trigger: draft.alertMode)
            .mizuStaggered(1)

            VStack(spacing: 0) {
                MizuPermissionRow(
                    title: "Notifications",
                    rationale: draft.alertMode == .alarmKit
                        ? "Quiet alerts replace alarms after 4 alarms in a shift."
                        : "Shows each drink alert, also during a Focus.",
                    systemImage: "bell.badge.fill",
                    state: MizuPermissionState(store.notificationStatus),
                    isBusy: requestInFlight == .notifications
                ) {
                    request(.notifications) { _ = await store.requestNotificationPermission() }
                }

                if draft.alertMode != .notifications {
                    rowDivider
                    MizuPermissionRow(
                        title: "AlarmKit",
                        rationale: "Lets an alarm ring when your iPhone is silent.",
                        systemImage: "alarm.fill",
                        state: MizuPermissionState(store.alarmStatus),
                        isBusy: requestInFlight == .alarms
                    ) {
                        request(.alarms) { _ = await store.requestAlarmPermission() }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .disabled(requestInFlight != nil)
            .mizuSetupCard()
            .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.entrance, value: draft.alertMode)
            .mizuStaggered(2)

            whoopVerificationCard
                .disabled(requestInFlight != nil)
                .mizuStaggered(3)

            if !hasActiveAlertPermission {
                Label("Mizu cannot remind you until you allow alerts.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(MizuTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mizuStaggered(4)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(MizuTheme.subtleBorder)
            .frame(height: 1)
            .padding(.vertical, 12)
    }

    private func alertModeCard(_ mode: AlertMode) -> some View {
        let isActive = draft.alertMode == mode
        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.entrance) {
                draft.alertMode = mode
            }
            saveDraft()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(isActive ? MizuTheme.cyan : .white.opacity(0.3))
                    .contentTransition(.symbolEffect(.replace))

                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { alertModeTitle(mode) }
                        VStack(alignment: .leading, spacing: 6) { alertModeTitle(mode) }
                    }
                    Text(mode.behaviorCopy(for: draft))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(
            MizuGlassButtonStyle(
                cornerRadius: 20,
                accentBorder: isActive ? .clear : MizuTheme.subtleBorder,
                fill: isActive ? MizuTheme.cardSurfaceElevated : MizuTheme.cardSurface
            )
        )
        .overlay {
            if isActive {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [MizuTheme.cyan, MizuTheme.cyan.opacity(0.65), MizuTheme.deepCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.6
                    )
                    .shadow(color: MizuTheme.cyan.opacity(0.45), radius: 8)
                    .matchedGeometryEffect(id: "alertModeRing", in: alertModeNamespace)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    @ViewBuilder
    private func alertModeTitle(_ mode: AlertMode) -> some View {
        Text(mode.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
        if mode == .both {
            MizuStatusBadge(text: "Recommended", color: MizuTheme.cyan)
        }
    }

    private var whoopVerificationCard: some View {
        let verifiedEnd = store.wake.lastWhoopSleepEnd
        let isVerified = verifiedEnd != nil
        let sourceName = store.wake.lastHealthSleepSource ?? "Apple Health"

        return VStack(alignment: .leading, spacing: 10) {
            if let verifiedEnd {
                MizuPermissionRow(
                    title: "Apple Health Sleep & Workouts",
                    rationale: "Works with Apple Watch, iPhone Sleep, Oura, Garmin, or WHOOP.",
                    systemImage: "heart.text.square.fill",
                    state: .allowed,
                    allowedText: sourceName == "WHOOP" ? "WHOOP Verified" : "Sleep Synced"
                )

                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MizuTheme.emerald)
                    Text("Latest wake (\(sourceName)) · \(verifiedEnd.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(MizuTheme.emerald.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 38)
                .transition(.opacity)
            } else {
                MizuPermissionRow(
                    title: "Apple Health Sleep & Workouts",
                    rationale: "Works with Apple Watch, iPhone Sleep, or any Health tracker. Even better with WHOOP.",
                    systemImage: "heart.text.square.fill",
                    state: healthState,
                    allowedText: "Connected",
                    isBusy: requestInFlight == .health
                ) {
                    request(.health) { await connectHealth() }
                }

                if healthState != .notSet {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(whoopHelpText)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.65))
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            MizuInlineButton(
                                title: "Check Again",
                                systemImage: "arrow.clockwise",
                                isBusy: requestInFlight == .health
                            ) {
                                request(.health) {
                                    await store.syncFromAppleHealth(silent: false)
                                    checkedForWhoopSleep = true
                                }
                            }
                        }
                    }
                    .padding(.leading, 38)
                }
            }
        }
        .mizuSetupCard(border: isVerified ? MizuTheme.emerald.opacity(0.40) : MizuTheme.subtleBorder)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.entrance, value: isVerified)
    }

    /// HealthKit hides a denied read. Only the missing write access after a request shows a denial.
    private var healthState: MizuPermissionState {
        if store.healthAuthorized { return .allowed }
        return askedForHealth ? .denied : .notSet
    }

    private var whoopHelpText: String {
        if healthState == .denied {
            return "Mizu cannot save water. Open iOS Settings or Health → Profile → Apps → Mizu and allow access."
        }
        let setup = "Mizu reads sleep from iPhone Sleep Schedule, Apple Watch, Oura, Garmin, or WHOOP (More → App Settings → Integrations → Apple Health). No wearable is required."
        return checkedForWhoopSleep ? "No sleep found yet. \(setup)" : setup
    }

    private func connectHealth() async {
        if !store.settings.appleHealthSyncEnabled {
            await store.updateSettings { $0.appleHealthSyncEnabled = true }
        }
        await store.requestAppleHealthPermission()
        askedForHealth = true
    }

    private func request(_ kind: PermissionKind, _ work: @escaping @MainActor () async -> Void) {
        guard requestInFlight == nil else { return }
        requestInFlight = kind
        Task {
            await work()
            await store.refreshPermissionStates()
            withAnimation(.snappy) { requestInFlight = nil }
        }
    }

    // MARK: - Step 5: Sleep Focus

    private var sleepFocusStep: some View {
        VStack(spacing: 14) {
            stepHeader(
                "Let Sleep Focus pause Mizu.",
                "Make two automations in Shortcuts. You can also do this later."
            )
            .mizuStaggered(0)

            VStack(alignment: .leading, spacing: 16) {
                numberedRow(1, "Open **Shortcuts**, tap **Automation**, then **+**. Choose the **Sleep** Focus.")
                numberedRow(
                    2,
                    "Choose **When Turning On**. Add the action **Pause Mizu for Sleep**.",
                    showsRunImmediately: true
                )
                numberedRow(
                    3,
                    "Make a second one. Choose **When Turning Off**. Add **Start Mizu Awake Mode**.",
                    showsRunImmediately: true
                )

                MizuInlineButton(title: "Open Shortcuts", systemImage: "arrow.up.forward.app") {
                    openURL(MizuLinks.shortcuts)
                }
            }
            .mizuSetupCard()
            .mizuStaggered(1)

            VStack(alignment: .leading, spacing: 12) {
                MizuVerificationRow(title: "Pause Mizu for Sleep", isVerified: store.wake.sleepFocusPauseVerified)
                MizuVerificationRow(title: "Start Mizu Awake Mode", isVerified: store.wake.sleepFocusWakeVerified)

                if !(store.wake.sleepFocusPauseVerified && store.wake.sleepFocusWakeVerified) {
                    Text("Turn Sleep Focus on, then off. Each check turns green when its automation runs.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .mizuSetupCard(
                border: (store.wake.sleepFocusPauseVerified && store.wake.sleepFocusWakeVerified)
                    ? MizuTheme.emerald.opacity(0.40)
                    : MizuTheme.subtleBorder
            )
            .animation(.snappy, value: store.wake)
            .mizuStaggered(2)

            TestAlertCard(
                hasPermission: hasActiveAlertPermission,
                isActiveScene: scenePhase == .active
            )
            .mizuStaggered(3)
        }
    }

    private func numberedRow(
        _ number: Int,
        _ text: LocalizedStringKey,
        showsRunImmediately: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(MizuTheme.cyan)
                .frame(width: 28, height: 28)
                .background(MizuTheme.cyan.opacity(0.14), in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(MizuTheme.cyan.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: MizuTheme.cyan.opacity(0.25), radius: 5)

            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)

                if showsRunImmediately {
                    Label("Select Run Immediately", systemImage: "bolt.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(MizuTheme.amber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(MizuTheme.amber.opacity(0.13), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(MizuTheme.amber.opacity(0.32), lineWidth: 1)
                        )
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Step 3: Goal View

private struct GoalStepView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var draft: MizuSettings

    @State private var previewIntakeMl = 0
    @State private var pourTrigger = 0

    private static let goalChoicesMl = [3500, 4000, 4500, 5000, 5500]

    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set your daily goal.")
                    .font(.system(.title, design: .rounded, weight: .light))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text("Alerts stop for the day when you reach it.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 4)
            .mizuStaggered(0)

            VStack(spacing: 10) {
                LiquidVesselView(
                    intakeMl: previewIntakeMl,
                    targetMl: draft.dailyTargetMl,
                    upperLimitMl: draft.upperLimitMl,
                    reachedUpperLimit: false,
                    isAwake: true,
                    compact: true,
                    showsReadout: true,
                    pourTrigger: pourTrigger
                )
                .accessibilityHidden(true)

                Text("Preview of a full day")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity)
            .mizuStaggered(1)

            HStack(spacing: 7) {
                ForEach(Self.goalChoicesMl, id: \.self) { ml in
                    GoalChoiceChip(
                        title: "\(VolumeFormatter.litersShort(ml)) L",
                        isActive: draft.dailyTargetMl == ml,
                        reduceMotion: reduceMotion
                    ) {
                        selectGoal(ml)
                    }
                    .disabled(ml > draft.upperLimitMl)
                }
            }
            .sensoryFeedback(.selection, trigger: draft.dailyTargetMl)
            .mizuStaggered(2)

            goalBreakdownView
                .mizuStaggered(3)

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(MizuTheme.rose)
                Text("Hard \(capText) L stop — Mizu cancels every alert at \(capText) L.")
                    .foregroundStyle(MizuTheme.roseSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .mizuSetupCard(border: MizuTheme.rose.opacity(0.38))
            .accessibilityElement(children: .combine)
            .mizuStaggered(4)
        }
        .task {
            guard previewIntakeMl == 0 else { return }
            if reduceMotion {
                previewIntakeMl = draft.dailyTargetMl
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(130))
            } catch {
                return
            }
            guard previewIntakeMl == 0 else { return }
            withAnimation(MizuMotion.liquid) {
                previewIntakeMl = draft.dailyTargetMl
                pourTrigger += 1
            }
        }
    }

    private var capText: String {
        VolumeFormatter.litersShort(draft.upperLimitMl)
    }

    private var goalBreakdownView: some View {
        let cups = VolumeFormatter.cupsText(
            totalMl: draft.dailyTargetMl - draft.gymBottleMl,
            servingMl: draft.servingMl,
            noun: draft.cupPreset.shortNoun
        )
        let liters = VolumeFormatter.litersShort(draft.dailyTargetMl)

        return HStack(spacing: 4) {
            Text("\(liters) L")
                .foregroundStyle(MizuTheme.cyan)
                .contentTransition(.numericText(value: Double(draft.dailyTargetMl)))
            Text("=")
                .foregroundStyle(.white.opacity(0.55))
            Text(cups)
                .foregroundStyle(.white.opacity(0.95))
                .contentTransition(.numericText(value: Double(draft.dailyTargetMl)))
            Text("+ 1 gym bottle")
                .foregroundStyle(.white.opacity(0.78))
        }
        .font(.subheadline.weight(.medium))
        .monospacedDigit()
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .multilineTextAlignment(.center)
        .animation(.snappy(duration: 0.32), value: draft.dailyTargetMl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func selectGoal(_ ml: Int) {
        let increased = ml > draft.dailyTargetMl
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.liquid) {
            draft.dailyTargetMl = ml
            previewIntakeMl = ml
            if increased {
                pourTrigger += 1
            }
        }
    }
}

private struct GoalChoiceChip: View {
    let title: String
    let isActive: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            ZStack {
                LinearGradient(
                    colors: [MizuTheme.cyan.opacity(0.42), MizuTheme.deepCyan.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [MizuTheme.cyan.opacity(0.25), .white.opacity(0.80), MizuTheme.cyan.opacity(0.25)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1.5)
                }
                .scaleEffect(y: isActive ? 1.0 : 0.001, anchor: .bottom)
                .opacity(isActive ? 1 : 0)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.liquid, value: isActive)

                Text(title)
                    .font(.subheadline.weight(isActive ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isActive ? .white : .white.opacity(isEnabled ? 0.75 : 0.28))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(
            MizuGlassButtonStyle(
                cornerRadius: 16,
                accentBorder: isActive ? MizuTheme.cyan : MizuTheme.subtleBorder,
                fill: MizuTheme.cardSurface
            )
        )
        .shadow(color: isActive ? MizuTheme.cyan.opacity(0.28) : .clear, radius: 8)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Step 5: Rich Test Alert Card

private struct TestAlertCard: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let hasPermission: Bool
    let isActiveScene: Bool

    @State private var countdownStart: Date?
    @State private var isScheduling = false
    @State private var finishedRecently = false
    @State private var statusNote: String?
    @State private var testStartHaptic = 0
    @State private var testDoneHaptic = 0

    private static let durationSeconds: Double = 5.0

    private var isWaiting: Bool {
        countdownStart != nil || isScheduling
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: countdownStart == nil || !isActiveScene)) { timeline in
            let elapsed: Double = {
                guard let countdownStart else { return 0 }
                return max(0, timeline.date.timeIntervalSince(countdownStart))
            }()
            let remaining = max(0, Self.durationSeconds - elapsed)
            let progress = countdownStart == nil ? 0 : min(1, remaining / Self.durationSeconds)
            let secondsDisplay = max(1, Int(ceil(remaining)))

            VStack(alignment: .leading, spacing: 12) {
                Button(action: triggerTest) {
                    HStack(spacing: 14) {
                        bellOrb(elapsed: elapsed, remainingProgress: progress)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(buttonTitle(secondsLeft: secondsDisplay))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(hasPermission ? .white : .white.opacity(0.4))
                                .contentTransition(.numericText(countsDown: true))

                            Text(buttonSubtitle)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.62))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)

                        if countdownStart != nil {
                            Text("\(secondsDisplay)s")
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(MizuTheme.cyan)
                                .contentTransition(.numericText(countsDown: true))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(MizuTheme.cyan.opacity(0.14), in: Capsule())
                        } else if finishedRecently {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(MizuTheme.emerald)
                                .transition(.symbolEffect(.drawOn))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(
                    MizuGlassButtonStyle(
                        cornerRadius: 18,
                        accentBorder: isWaiting
                            ? MizuTheme.cyan.opacity(0.65)
                            : (hasPermission ? MizuTheme.cyan.opacity(0.32) : MizuTheme.subtleBorder),
                        fill: isWaiting ? MizuTheme.cyan.opacity(0.12) : MizuTheme.cyan.opacity(hasPermission ? 0.07 : 0.02)
                    )
                )
                .disabled(!hasPermission || isWaiting)

                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .mizuSetupCard()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: testStartHaptic)
        .sensoryFeedback(.success, trigger: testDoneHaptic)
        .task(id: countdownStart) {
            guard countdownStart != nil else { return }
            do {
                try await Task.sleep(for: .seconds(Self.durationSeconds))
            } catch {
                return
            }
            withAnimation(.snappy) {
                countdownStart = nil
                finishedRecently = true
            }
            testDoneHaptic += 1
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.easeOut(duration: 0.3)) {
                finishedRecently = false
            }
        }
    }

    private func bellOrb(elapsed: Double, remainingProgress: Double) -> some View {
        let active = countdownStart != nil

        return ZStack {
            if active && !reduceMotion {
                sonarRing(phase: (elapsed / 1.4).truncatingRemainder(dividingBy: 1.0))
                sonarRing(phase: ((elapsed + 0.7) / 1.4).truncatingRemainder(dividingBy: 1.0))
            }

            Circle()
                .fill(active ? MizuTheme.cyan.opacity(0.18) : MizuTheme.cardSurfaceElevated)
                .frame(width: 44, height: 44)

            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 2.5)
                .frame(width: 44, height: 44)

            if active {
                Circle()
                    .trim(from: CGFloat(1.0 - remainingProgress), to: 1.0)
                    .stroke(
                        AngularGradient(
                            colors: [MizuTheme.cyan, MizuTheme.deepCyan, MizuTheme.cyan],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 44, height: 44)
                    .shadow(color: MizuTheme.cyan.opacity(0.65), radius: 5)
            }

            if isScheduling {
                ProgressView()
                    .controlSize(.small)
                    .tint(MizuTheme.cyan)
            } else {
                Image(systemName: "bell.and.waves.left.and.right.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(hasPermission ? MizuTheme.cyan : .white.opacity(0.32))
                    .symbolEffect(.wiggle, options: .repeating, isActive: active && !reduceMotion && isActiveScene)
            }
        }
        .frame(width: 48, height: 48)
    }

    private func sonarRing(phase: Double) -> some View {
        Circle()
            .stroke(MizuTheme.cyan.opacity((1.0 - phase) * 0.55), lineWidth: 1.4)
            .frame(width: 44, height: 44)
            .scaleEffect(1.0 + CGFloat(phase) * 0.65)
            .allowsHitTesting(false)
    }

    private func buttonTitle(secondsLeft: Int) -> String {
        if isScheduling { return "Scheduling Test Alert…" }
        if countdownStart != nil { return "Alert arriving in \(secondsLeft)s" }
        if finishedRecently { return "Test Alert Fired" }
        return "Test Alert (5s)"
    }

    private var buttonSubtitle: String {
        if !hasPermission {
            return "Allow alerts on the previous step first."
        }
        if countdownStart != nil {
            return "Lock your phone or stay here to preview it."
        }
        return "Preview your sound, haptic, or alarm right now."
    }

    private var footnote: String {
        guard hasPermission else {
            return "Go back one step and allow alerts to send a test."
        }
        return statusNote ?? "A test alert never logs water."
    }

    private func triggerTest() {
        guard !isWaiting else { return }
        isScheduling = true
        finishedRecently = false
        testStartHaptic += 1

        Task {
            await store.triggerTestAlert()
            statusNote = store.statusBanner.map { "\($0) A test alert never logs water." }
            withAnimation(.snappy) {
                isScheduling = false
                countdownStart = Date()
            }
        }
    }
}

// MARK: - Ambient Backdrop & Welcome Halo

private struct OnboardingAmbientBackdrop: View {
    let step: OnboardingStep
    let welcomeHaloVisible: Bool
    let reduceMotion: Bool
    let isActiveScene: Bool

    private var palette: (primary: Color, primaryCenter: UnitPoint, secondary: Color, secondaryCenter: UnitPoint) {
        switch step {
        case .welcome:
            (MizuTheme.cyan.opacity(0.18), UnitPoint(x: 0.50, y: 0.28), MizuTheme.deepCyan.opacity(0.10), UnitPoint(x: 0.50, y: 0.56))
        case .schedule:
            (MizuTheme.cyan.opacity(0.18), UnitPoint(x: 0.24, y: 0.14), MizuTheme.indigo.opacity(0.16), UnitPoint(x: 0.80, y: 0.42))
        case .cup:
            (MizuTheme.cyan.opacity(0.20), UnitPoint(x: 0.50, y: 0.16), MizuTheme.deepCyan.opacity(0.12), UnitPoint(x: 0.22, y: 0.54))
        case .goal:
            (MizuTheme.cyan.opacity(0.18), UnitPoint(x: 0.50, y: 0.18), MizuTheme.emerald.opacity(0.15), UnitPoint(x: 0.78, y: 0.50))
        case .alerts:
            (MizuTheme.cyan.opacity(0.17), UnitPoint(x: 0.26, y: 0.14), MizuTheme.amber.opacity(0.14), UnitPoint(x: 0.80, y: 0.46))
        case .sleepFocus:
            (MizuTheme.indigo.opacity(0.22), UnitPoint(x: 0.50, y: 0.16), MizuTheme.cyan.opacity(0.14), UnitPoint(x: 0.24, y: 0.54))
        }
    }

    var body: some View {
        let glowOpacity: Double = (step == .welcome && !welcomeHaloVisible && !reduceMotion) ? 0 : 1
        let paused = reduceMotion || !isActiveScene

        ZStack {
            MizuTheme.obsidian

            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: paused)) { timeline in
                let scale: CGFloat = {
                    guard !reduceMotion else { return 1.0 }
                    let phase = sin(timeline.date.timeIntervalSinceReferenceDate * (2.0 * .pi / 5.0))
                    return 1.04 + CGFloat(phase) * 0.045
                }()

                GeometryReader { geo in
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [palette.primary, palette.primary.opacity(0.25), .clear],
                                    center: .center,
                                    startRadius: 12,
                                    endRadius: 360
                                )
                            )
                            .frame(width: 720, height: 720)
                            .position(
                                x: geo.size.width * palette.primaryCenter.x,
                                y: geo.size.height * palette.primaryCenter.y
                            )

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [palette.secondary, palette.secondary.opacity(0.20), .clear],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: 320
                                )
                            )
                            .frame(width: 640, height: 640)
                            .position(
                                x: geo.size.width * palette.secondaryCenter.x,
                                y: geo.size.height * palette.secondaryCenter.y
                            )
                    }
                    .animation(reduceMotion ? .easeOut(duration: 0.25) : MizuMotion.step, value: step)
                }
                .scaleEffect(scale)
            }
            .opacity(glowOpacity)
            .animation(.easeInOut(duration: 0.65), value: glowOpacity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct WelcomeBreathingHalo: View {
    let reduceMotion: Bool
    let isActiveScene: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion || !isActiveScene)) { timeline in
            let wave: Double = {
                guard !reduceMotion else { return 0.5 }
                return 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * (2.0 * .pi / MizuMotion.breathDuration))
            }()

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            MizuTheme.cyan.opacity(0.24 + wave * 0.14),
                            MizuTheme.deepCyan.opacity(0.10 + wave * 0.06),
                            .clear,
                        ],
                        center: .center,
                        startRadius: 16,
                        endRadius: 148
                    )
                )
                .frame(width: 280, height: 280)
                .scaleEffect(0.95 + CGFloat(wave) * 0.12)
                .blur(radius: 12)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Celebratory Exit Wave Curtain

private struct ExitWaveCurtainView: View {
    let startDate: Date

    private static let duration: Double = 0.65

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
            let raw = min(1.0, elapsed / Self.duration)
            let progress = raw < 0.5
                ? 4.0 * raw * raw * raw
                : 1.0 - pow(-2.0 * raw + 2.0, 3.0) / 2.0

            Canvas { context, size in
                let travel = size.height + 110
                let baseY = size.height + 55 - CGFloat(progress) * travel
                let ampScale = CGFloat(sin(raw * .pi))
                let backAmp: CGFloat = 10 + 14 * ampScale
                let frontAmp: CGFloat = 12 + 18 * ampScale

                let backPath = waveFillPath(
                    in: size,
                    baseY: baseY - 14,
                    amplitude: backAmp,
                    wavelength: size.width * 1.15,
                    phase: -elapsed * 4.4
                )
                context.fill(
                    backPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.45, green: 0.88, blue: 1.0).opacity(0.55),
                            MizuTheme.deepCyan.opacity(0.88),
                            MizuTheme.obsidian,
                        ]),
                        startPoint: CGPoint(x: size.width / 2, y: baseY - 26),
                        endPoint: CGPoint(x: size.width / 2, y: size.height)
                    )
                )

                let frontPhase = elapsed * 5.8
                let frontWavelength = size.width * 0.92
                let frontPath = waveFillPath(
                    in: size,
                    baseY: baseY,
                    amplitude: frontAmp,
                    wavelength: frontWavelength,
                    phase: frontPhase
                )
                context.fill(
                    frontPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            MizuTheme.cyan.opacity(0.95),
                            MizuTheme.deepCyan.opacity(0.98),
                            MizuTheme.obsidian,
                        ]),
                        startPoint: CGPoint(x: size.width / 2, y: baseY),
                        endPoint: CGPoint(x: size.width / 2, y: size.height + 40)
                    )
                )

                let crestPath = waveCrestPath(
                    in: size,
                    baseY: baseY,
                    amplitude: frontAmp,
                    wavelength: frontWavelength,
                    phase: frontPhase
                )
                context.stroke(
                    crestPath,
                    with: .color(MizuTheme.cyan.opacity(0.45)),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    crestPath,
                    with: .color(Color.white.opacity(0.82)),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )

                // Rising bubbles inside the wave curtain
                let seeds: [(CGFloat, CGFloat, CGFloat, Double)] = [
                    (0.14, 4.5, 40, 1.15),
                    (0.24, 3.0, 95, 1.35),
                    (0.33, 5.5, 65, 1.05),
                    (0.44, 3.6, 130, 1.25),
                    (0.55, 6.0, 50, 1.10),
                    (0.64, 3.2, 110, 1.40),
                    (0.74, 4.8, 75, 1.20),
                    (0.85, 3.8, 90, 1.30),
                    (0.20, 2.8, 170, 1.45),
                    (0.50, 4.2, 190, 1.18),
                    (0.78, 5.0, 160, 1.12),
                ]
                for (xFrac, radius, offsetBelow, speed) in seeds {
                    let y = baseY + offsetBelow - CGFloat(elapsed * speed * 140)
                    guard y > baseY + 14 && y < size.height else { continue }
                    let wobble = sin(elapsed * 8.0 + Double(xFrac) * 16.0) * 6.0
                    let x = size.width * xFrac + wobble
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color.white.opacity(0.32 * (1.0 - raw * 0.35)))
                    )
                }
            }
        }
    }

    private func waveFillPath(
        in size: CGSize,
        baseY: CGFloat,
        amplitude: CGFloat,
        wavelength: CGFloat,
        phase: Double
    ) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height + 60))
        path.addLine(to: CGPoint(x: 0, y: baseY))
        let step: CGFloat = 6
        var x: CGFloat = 0
        while x <= size.width + step {
            let y = baseY + sin(Double(x / wavelength) * 2.0 * .pi + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height + 60))
        path.closeSubpath()
        return path
    }

    private func waveCrestPath(
        in size: CGSize,
        baseY: CGFloat,
        amplitude: CGFloat,
        wavelength: CGFloat,
        phase: Double
    ) -> Path {
        var path = Path()
        let step: CGFloat = 6
        var x: CGFloat = 0
        while x <= size.width + step {
            let y = baseY + sin(Double(x / wavelength) * 2.0 * .pi + phase) * amplitude
            if x == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
            x += step
        }
        return path
    }
}

// MARK: - 24-hour bar

private struct ShiftDayBreakdown {
    static let minutesPerDay = 24 * 60

    let priorityMinutes: Int
    let quietMinutes: Int
    let overlapMinutes: Int
    let prioritySpans: [Range<Int>]
    let quietSpans: [Range<Int>]

    init(settings: MizuSettings) {
        prioritySpans = Self.spans(from: settings.priorityStart, to: settings.priorityEnd)
        quietSpans = settings.enforceQuietWindow
            ? Self.spans(from: settings.quietStart, to: settings.quietEnd)
            : []
        priorityMinutes = prioritySpans.reduce(0) { $0 + $1.count }
        quietMinutes = quietSpans.reduce(0) { $0 + $1.count }

        var overlap = 0
        for priority in prioritySpans {
            for quiet in quietSpans {
                overlap += priority.clamped(to: quiet).count
            }
        }
        overlapMinutes = overlap
    }

    var otherMinutes: Int {
        Self.minutesPerDay - priorityMinutes - quietMinutes + overlapMinutes
    }

    /// Splits a window that passes midnight into two spans.
    private static func spans(from start: ClockTime, to end: ClockTime) -> [Range<Int>] {
        let s = start.minutesFromMidnight
        let e = end.minutesFromMidnight
        if s == e { return [] }
        if s < e { return [s..<e] }
        return [s..<minutesPerDay, 0..<e].filter { !$0.isEmpty }
    }
}

private struct ShiftDayBar: View {
    let settings: MizuSettings
    let reduceMotion: Bool
    let isActiveScene: Bool

    @State private var now = Date()

    private static let slate = Color(red: 0.26, green: 0.32, blue: 0.41)

    var body: some View {
        let day = ShiftDayBreakdown(settings: settings)
        let nowFraction = CGFloat(ClockTime.from(date: now).minutesFromMidnight) / CGFloat(ShiftDayBreakdown.minutesPerDay)

        VStack(spacing: 12) {
            VStack(spacing: 6) {
                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let needleX = min(max(2, width * nowFraction), width - 2)

                    ZStack(alignment: .leading) {
                        ZStack(alignment: .leading) {
                            Self.slate
                            spans(day.prioritySpans, color: MizuTheme.cyan, width: width, showsSheen: true)
                            spans(day.quietSpans, color: MizuTheme.indigo, width: width, showsSheen: false)
                        }
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))

                        // Crisp 2 pt white "Now" needle
                        Capsule()
                            .fill(.white)
                            .frame(width: 2, height: 32)
                            .shadow(color: .white.opacity(0.55), radius: 3)
                            .shadow(color: .black.opacity(0.70), radius: 2)
                            .offset(x: needleX - 1)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: 26)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: settings.priorityStart)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: settings.priorityEnd)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: settings.quietStart)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: settings.quietEnd)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : MizuMotion.step, value: settings.enforceQuietWindow)

                HStack {
                    Text("12 AM")
                    Spacer()
                    Text("12 AM")
                }
                .overlay {
                    GeometryReader { geo in
                        ForEach(Array(["6 AM", "12 PM", "6 PM"].enumerated()), id: \.offset) { index, tick in
                            Text(tick)
                                .fixedSize()
                                .position(x: geo.size.width * CGFloat(index + 1) / 4, y: geo.size.height / 2)
                        }
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            }

            HStack(alignment: .top, spacing: 8) {
                legend("Quiet", minutes: day.quietMinutes, color: MizuTheme.indigo)
                legend("Priority", minutes: day.priorityMinutes, color: MizuTheme.cyan)
                legend("Night & Gym", minutes: day.otherMinutes, color: Self.slate)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                now = Date()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Quiet \(settings.quietStart.formattedShort) to \(settings.quietEnd.formattedShort). Priority \(settings.priorityStart.formattedShort) to \(settings.priorityEnd.formattedShort)."
        )
    }

    private func spans(_ spans: [Range<Int>], color: Color, width: CGFloat, showsSheen: Bool) -> some View {
        ForEach(Array(spans.enumerated()), id: \.offset) { _, span in
            let spanWidth = max(0, width * CGFloat(span.count) / CGFloat(ShiftDayBreakdown.minutesPerDay))
            let spanOffset = width * CGFloat(span.lowerBound) / CGFloat(ShiftDayBreakdown.minutesPerDay)

            LinearGradient(colors: [color, color.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                .overlay {
                    if showsSheen && !reduceMotion {
                        PrioritySpanSheen(isActiveScene: isActiveScene)
                    }
                }
                .clipped()
                .frame(width: spanWidth)
                .offset(x: spanOffset)
        }
    }

    private func legend(_ title: String, minutes: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title).foregroundStyle(.white.opacity(0.65))
            }
            .font(.caption)
            Text(durationText(minutes))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.92))
                .contentTransition(.numericText(value: Double(minutes)))
                .animation(.snappy(duration: 0.30), value: minutes)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func durationText(_ minutes: Int) -> String {
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        if minutes == 0 { return "Off" }
        if rest == 0 { return "\(hours)h" }
        return hours == 0 ? "\(rest)m" : "\(hours)h \(rest)m"
    }
}

private struct PrioritySpanSheen: View {
    let isActiveScene: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActiveScene)) { timeline in
            let cycle = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.6) / 3.6
            GeometryReader { geo in
                let sheenWidth = max(24, geo.size.width * 0.45)
                let startX = -sheenWidth
                let endX = geo.size.width + sheenWidth
                let x = startX + CGFloat(cycle) * (endX - startX)

                LinearGradient(
                    colors: [.clear, .white.opacity(0.32), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: sheenWidth)
                .offset(x: x)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Shared permission and status views

enum MizuLinks {
    static let shortcuts = URL(string: "shortcuts://")!
    @MainActor static var appSettings: URL { URL(string: UIApplication.openSettingsURLString)! }
}

enum MizuPermissionState: Equatable {
    case allowed
    case denied
    case notSet

    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional, .ephemeral: self = .allowed
        case .denied: self = .denied
        case .notDetermined: self = .notSet
        @unknown default: self = .notSet
        }
    }

    init(_ status: AlarmManager.AuthorizationState) {
        switch status {
        case .authorized: self = .allowed
        case .denied: self = .denied
        case .notDetermined: self = .notSet
        @unknown default: self = .notSet
        }
    }
}

struct MizuStatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct MizuPermissionRow: View {
    let title: String
    let rationale: String
    let systemImage: String
    let state: MizuPermissionState
    var allowedText: String = "Allowed"
    var isBusy: Bool = false
    var onRequest: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        title: String,
        rationale: String,
        systemImage: String,
        state: MizuPermissionState,
        allowedText: String = "Allowed",
        isBusy: Bool = false,
        onRequest: @escaping () -> Void = {}
    ) {
        self.title = title
        self.rationale = rationale
        self.systemImage = systemImage
        self.state = state
        self.allowedText = allowedText
        self.isBusy = isBusy
        self.onRequest = onRequest
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(state == .allowed ? MizuTheme.emerald : MizuTheme.cyan)
                .symbolEffect(.pulse, options: .repeating, isActive: isBusy && !reduceMotion)
                .frame(width: 26, height: 22)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer(minLength: 0)
                        badge
                    }
                    Text(rationale)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                switch state {
                case .allowed:
                    EmptyView()
                case .denied:
                    MizuInlineButton(title: "Open iOS Settings", systemImage: "gear") {
                        openURL(MizuLinks.appSettings)
                    }
                case .notSet:
                    MizuInlineButton(
                        title: "Allow",
                        systemImage: "checkmark.shield",
                        isBusy: isBusy,
                        action: onRequest
                    )
                    .accessibilityLabel("Allow \(title)")
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: state)
    }

    @ViewBuilder
    private var badge: some View {
        switch state {
        case .allowed:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(MizuTheme.emerald)
                    .transition(.symbolEffect(.drawOn))
                Text(allowedText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(MizuTheme.emerald)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(MizuTheme.emerald.opacity(0.14), in: Capsule())
        case .denied:
            MizuStatusBadge(text: "Denied", color: MizuTheme.rose)
        case .notSet:
            MizuStatusBadge(text: "Not Set", color: MizuTheme.amber)
        }
    }
}

struct MizuInlineButton: View {
    let title: String
    let systemImage: String
    let isBusy: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(title: String, systemImage: String, isBusy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isBusy = isBusy
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isEnabled ? MizuTheme.cyan : .white.opacity(0.35))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(
            MizuGlassButtonStyle(
                accentBorder: isEnabled ? MizuTheme.cyan.opacity(0.35) : MizuTheme.subtleBorder,
                fill: MizuTheme.cyan.opacity(isEnabled ? 0.1 : 0.03)
            )
        )
        .disabled(isBusy)
    }
}

struct MizuVerificationRow: View {
    let title: String
    let isVerified: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var verifiedTrigger = 0

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if isVerified && !reduceMotion {
                    Circle()
                        .fill(MizuTheme.emerald.opacity(0.22))
                        .frame(width: 24, height: 24)
                        .blur(radius: 3)
                        .transition(.scale.combined(with: .opacity))
                }

                Image(systemName: isVerified ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 18))
                    .foregroundStyle(isVerified ? MizuTheme.emerald : .white.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, options: .repeating, isActive: isVerified && !reduceMotion && scenePhase == .active)
            }
            .frame(width: 24, height: 24)

            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.92))

            Spacer(minLength: 0)

            Text(isVerified ? "Verified" : "Not run yet")
                .font(.footnote.weight(isVerified ? .medium : .regular))
                .foregroundStyle(isVerified ? MizuTheme.emerald : .white.opacity(0.55))
        }
        .onChange(of: isVerified) { oldValue, newValue in
            if !oldValue && newValue {
                verifiedTrigger += 1
            }
        }
        .sensoryFeedback(.success, trigger: verifiedTrigger)
        .accessibilityElement(children: .combine)
    }
}

extension AlertMode {
    /// Uses the live intervals. `subtitle` has fixed numbers.
    func behaviorCopy(for settings: MizuSettings) -> String {
        switch self {
        case .both:
            "Quiet alert first. Follow-up at \(settings.repeatNudgeMinutes)m. An alarm rings at \(settings.escalationAlarmAfterMinutes)m only if you miss both."
        case .notifications:
            "Quiet alerts that repeat until you log a drink. An alarm never rings."
        case .alarmKit:
            "Alarms ring through Silent Mode and Focus. After 4 alarms in a shift, Mizu uses quiet alerts."
        }
    }
}
