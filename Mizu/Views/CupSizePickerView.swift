import SwiftUI

struct CupSizePickerView: View {
    @Binding var servingMl: Int
    @Binding var cupPreset: CupPreset
    @Binding var gymBottleMl: Int
    let dailyTargetMl: Int
    let priorityIntervalMinutes: Int
    let priorityWindowText: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var presetNamespace
    @State private var isDraggingSlider = false
    @State private var dragValue = 0.0
    @State private var dragStartMl = 0
    @State private var dropCount = 0
    @State private var pourCount = 0

    static let stepMl = 25
    private static let gymBottleChoices = [500, 750, 1000]
    private static let presetRows = [Array(CupPreset.allCases.prefix(3)), Array(CupPreset.allCases.dropFirst(3))]

    init(
        servingMl: Binding<Int>,
        cupPreset: Binding<CupPreset>,
        gymBottleMl: Binding<Int>,
        dailyTargetMl: Int,
        priorityIntervalMinutes: Int,
        priorityWindowText: String
    ) {
        _servingMl = servingMl
        _cupPreset = cupPreset
        _gymBottleMl = gymBottleMl
        self.dailyTargetMl = dailyTargetMl
        self.priorityIntervalMinutes = priorityIntervalMinutes
        self.priorityWindowText = priorityWindowText
    }

    var body: some View {
        VStack(spacing: 14) {
            previewStage
            presetGrid
            precisionSlider
            gymBottleRow
        }
        .onChange(of: servingMl) { oldValue, newValue in
            if newValue > oldValue && !isDraggingSlider {
                releaseDroplet()
            }
        }
        // A drag ticks once per 100 ml. Every other change ticks each time.
        .sensoryFeedback(.selection, trigger: servingMl) { oldValue, newValue in
            !isDraggingSlider || oldValue / 100 != newValue / 100
        }
        .sensoryFeedback(.selection, trigger: gymBottleMl)
    }

    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : animation
    }

    private func rollingNumber(_ value: Int) -> ContentTransition {
        reduceMotion ? .opacity : .numericText(value: Double(value))
    }

    /// The pour starts when the droplet lands. A held "+" button lets each droplet land before the next one falls.
    private func releaseDroplet() {
        guard !reduceMotion, dropCount == pourCount else { return }
        dropCount += 1
        Task {
            try? await Task.sleep(for: .seconds(DropletFrame.fallDuration))
            pourCount = dropCount
        }
    }

    // MARK: - Live preview

    private var previewStage: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ServingVesselPreview(
                    servingMl: servingMl,
                    showsHandle: showsHandle,
                    isDragging: isDraggingSlider,
                    dropCount: dropCount,
                    pourCount: pourCount
                )
                .frame(width: 128, height: 172)

                VStack(alignment: .leading, spacing: 4) {
                    Text(cupPreset.title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(MizuTheme.cyan)
                        .contentTransition(.opacity)

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: "\(servingMl)")
                            .font(.system(size: 50, weight: .ultraLight, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(rollingNumber(servingMl))
                            .foregroundStyle(.white)
                        Text("ml")
                            .font(.system(size: 20, weight: .light, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 10) {
                        MizuStepButton(
                            systemImage: "minus",
                            label: "Decrease by 25 milliliters",
                            isEnabled: servingMl > MizuLimits.minServingMl
                        ) {
                            select(ml: Self.stepped(servingMl, up: false))
                        }
                        MizuStepButton(
                            systemImage: "plus",
                            label: "Increase by 25 milliliters",
                            isEnabled: servingMl < MizuLimits.maxServingMl
                        ) {
                            select(ml: Self.stepped(servingMl, up: true))
                        }
                    }
                    .padding(.top, 6)
                }

                Spacer(minLength: 0)
            }

            VStack(spacing: 4) {
                // Two reserved lines keep the slider still under the finger when the text length changes.
                Text(cadenceText)
                    .lineLimit(2...)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(rollingNumber(servingMl))
                    .foregroundStyle(.white.opacity(0.92))
                Text("Mizu never asks for more than 1 \(cupPreset.shortNoun) at a time.")
                    .font(.footnote)
                    .contentTransition(.opacity)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .background(
            ZStack {
                MizuTheme.sheetBackground
                RadialGradient(
                    colors: [MizuTheme.cyan.opacity(0.13), .clear],
                    center: UnitPoint(x: 0.22, y: 0.42),
                    startRadius: 4,
                    endRadius: 190
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(MizuTheme.subtleBorder, lineWidth: 1)
        )
    }

    private var cadenceText: String {
        let cups = VolumeFormatter.cupsText(
            totalMl: dailyTargetMl,
            servingMl: servingMl,
            noun: cupPreset.shortNoun
        )
        // Non-breaking characters keep "4 PM–11 PM" on one line.
        let window = priorityWindowText
            .replacingOccurrences(of: " ", with: "\u{00A0}")
            .replacingOccurrences(of: "–", with: "\u{2060}–\u{2060}")
        return "\(VolumeFormatter.litersShort(dailyTargetMl)) L = \(cups) · 1 every \(priorityIntervalMinutes)m in \(window)"
    }

    private var showsHandle: Bool {
        cupPreset == .everydayCup || cupPreset == .mug
    }

    // MARK: - Presets

    private var presetGrid: some View {
        // Not lazy: the highlight needs the frame of the selected card, also when the card is off screen.
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Self.presetRows, id: \.self) { row in
                GridRow {
                    ForEach(row) { preset in
                        presetCard(preset)
                            .matchedGeometryEffect(id: Self.highlightID(preset), in: presetNamespace)
                    }
                }
            }
        }
        .overlay {
            PresetHighlight()
                .matchedGeometryEffect(id: Self.highlightID(cupPreset), in: presetNamespace, isSource: false)
                // With Reduce Motion, a new identity makes the highlight fade and not slide.
                .id(reduceMotion ? cupPreset : nil)
                .allowsHitTesting(false)
        }
        .animation(motion(.spring(duration: 0.45, bounce: 0.2)), value: cupPreset)
    }

    private static func highlightID(_ preset: CupPreset) -> String {
        "cupPresetHighlight.\(preset.rawValue)"
    }

    private func presetCard(_ preset: CupPreset) -> some View {
        let isActive = cupPreset == preset
        return Button {
            withAnimation(motion(.spring(duration: 0.45, bounce: 0.2))) {
                cupPreset = preset
                if preset != .custom {
                    servingMl = preset.defaultMl
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: preset.systemImage)
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 24)
                    .foregroundStyle(isActive ? MizuTheme.cyan : .white.opacity(0.55))
                Text(preset.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(isActive ? 1 : 0.85))
                Text(preset == .custom ? customDetail : "\(preset.defaultMl) ml")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(
            MizuGlassButtonStyle(
                cornerRadius: 20,
                accentBorder: MizuTheme.subtleBorder,
                fill: isActive ? MizuTheme.cardSurfaceElevated : MizuTheme.cardSurface
            )
        )
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var customDetail: String {
        cupPreset == .custom ? "\(servingMl) ml" : "\(MizuLimits.minServingMl)–\(MizuLimits.maxServingMl) ml"
    }

    // MARK: - Precision

    private var precisionSlider: some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(MizuLimits.minServingMl)")
            Slider(
                value: Binding(
                    get: { isDraggingSlider ? dragValue : Double(servingMl) },
                    set: {
                        dragValue = $0
                        select(ml: Int(($0 / Double(Self.stepMl)).rounded()) * Self.stepMl)
                    }
                ),
                in: Double(MizuLimits.minServingMl)...Double(MizuLimits.maxServingMl),
                onEditingChanged: sliderEditingChanged
            )
            .tint(MizuTheme.cyan)
            .accessibilityLabel("Cup size")
            .accessibilityValue("\(servingMl) milliliters")
            Text(verbatim: "\(MizuLimits.maxServingMl)")
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.55))
        .padding(.horizontal, 4)
        .frame(minHeight: 44)
    }

    /// The thumb follows the finger freely during a drag, then settles on the nearest 25 ml mark.
    private func sliderEditingChanged(_ isEditing: Bool) {
        if isEditing {
            dragStartMl = servingMl
            dragValue = Double(servingMl)
            isDraggingSlider = true
        } else {
            withAnimation(motion(.spring(duration: 0.35, bounce: 0.15))) {
                isDraggingSlider = false
            }
            if servingMl > dragStartMl {
                releaseDroplet()
            }
        }
    }

    private func select(ml: Int) {
        let clamped = min(MizuLimits.maxServingMl, max(MizuLimits.minServingMl, ml))
        guard clamped != servingMl else { return }
        withAnimation(isDraggingSlider ? nil : motion(.spring(duration: 0.35, bounce: 0.15))) {
            servingMl = clamped
            cupPreset = CupPreset.matching(ml: clamped)
        }
    }

    /// Moves to the next 25 ml mark, so values saved by an older version snap to the grid.
    static func stepped(_ ml: Int, up: Bool) -> Int {
        up ? (ml / stepMl + 1) * stepMl : ((ml - 1) / stepMl) * stepMl
    }

    // MARK: - Gym bottle

    private var gymBottleRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Gym bottle", systemImage: "dumbbell.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                Text(verbatim: "\(gymBottleMl) ml")
                    .font(.subheadline)
                    .monospacedDigit()
                    .contentTransition(rollingNumber(gymBottleMl))
                    .foregroundStyle(.white.opacity(0.6))
            }

            HStack(spacing: 8) {
                ForEach(Self.gymBottleChoices, id: \.self) { ml in
                    MizuChip(title: "\(ml) ml", isActive: gymBottleMl == ml) {
                        withAnimation(motion(.snappy)) { gymBottleMl = ml }
                    }
                }
            }
        }
        .mizuSetupCard()
    }
}

// MARK: - Vessel preview

private struct ServingVesselPreview: View {
    let servingMl: Int
    let showsHandle: Bool
    let isDragging: Bool
    let dropCount: Int
    let pourCount: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sizeFraction: Double {
        let span = Double(MizuLimits.maxServingMl - MizuLimits.minServingMl)
        return min(1, max(0, Double(servingMl - MizuLimits.minServingMl) / span))
    }

    private var scale: CGFloat {
        CGFloat(sizeFraction.squareRoot())
    }

    /// Depends on the serving only. The neck shape must not change it, or a larger serving can look emptier.
    private var liquidFillRatio: Double {
        0.42 + 0.42 * sizeFraction
    }

    /// Cups have no neck. The bottle neck forms between 350 ml and 500 ml.
    private var neck: CGFloat {
        let t = min(1, max(0, CGFloat(servingMl - 350) / 150))
        return t * t * (3 - 2 * t)
    }

    private var width: CGFloat { 62 + 22 * scale }
    private var height: CGFloat { 60 + 102 * scale }

    var body: some View {
        let shape = ServingVesselShape(neck: neck)

        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(MizuTheme.cyan.opacity(0.22))
                .frame(width: width * 1.25, height: 14)
                .blur(radius: 9)
                .offset(y: 5)

            ZStack(alignment: .bottom) {
                handle

                shape.fill(
                    LinearGradient(
                        colors: [MizuTheme.cardSurfaceElevated.opacity(0.85), MizuTheme.obsidian],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                MizuLiquidFillView(
                    fillRatio: liquidFillRatio,
                    isAwake: true,
                    reachedUpperLimit: false,
                    compact: true,
                    pourTrigger: pourCount,
                    waveAmplitudeScale: 0.55
                )
                .frame(width: width, height: height)
                .clipShape(shape)

                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(width: 3, height: height * 0.42)
                    .blur(radius: 0.6)
                    .offset(x: -width * 0.33, y: -height * 0.24)

                shape.stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.42), MizuTheme.cyan.opacity(0.32), .white.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.3
                )
            }
            .frame(width: width, height: height)
            .overlay(alignment: .top) { droplet }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 6)
        .animation(vesselAnimation, value: servingMl)
        .accessibilityHidden(true)
    }

    private var vesselAnimation: Animation? {
        if isDragging { return nil }
        return reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.22)
    }

    private var handle: some View {
        let isTucked = !showsHandle && !reduceMotion
        return RoundedRectangle(cornerRadius: 13, style: .continuous)
            .strokeBorder(.white.opacity(0.26), lineWidth: 5)
            .frame(width: 30, height: height * 0.46)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.34)) { content in
                content
                    .scaleEffect(isTucked ? 0.4 : 1, anchor: .leading)
                    .rotationEffect(.degrees(isTucked ? -22 : 0), anchor: .leading)
                    .opacity(showsHandle ? 1 : 0)
            }
            .offset(x: width / 2 + 5, y: -height * 0.3)
    }

    private var droplet: some View {
        let startY: CGFloat = -14
        let surfaceY = height * CGFloat(1 - liquidFillRatio)

        return KeyframeAnimator(initialValue: DropletFrame(), trigger: dropCount) { frame in
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [.white, MizuTheme.cyan],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 5, height: 8)
                .scaleEffect(y: frame.stretch)
                .shadow(color: MizuTheme.cyan, radius: 5)
                .opacity(frame.opacity)
                .offset(y: startY + (surfaceY - startY) * frame.progress - 4)
        } keyframes: { _ in
            KeyframeTrack(\.progress) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: DropletFrame.fallDuration, timingCurve: .easeIn)
            }
            KeyframeTrack(\.stretch) {
                MoveKeyframe(0.8)
                LinearKeyframe(1.5, duration: DropletFrame.fallDuration)
                LinearKeyframe(0.4, duration: 0.08)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.05)
                LinearKeyframe(1, duration: DropletFrame.fallDuration - 0.05)
                LinearKeyframe(0, duration: 0.08)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct DropletFrame {
    static let fallDuration = 0.24

    var progress: CGFloat = 0
    var stretch: CGFloat = 1
    var opacity: Double = 0
}

private struct PresetHighlight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isDimmed = false

    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        shape
            .fill(MizuTheme.cyan.opacity(0.07))
            .overlay {
                // The scoped animation touches the opacity only, so it cannot slow the slide between cards.
                shape
                    .strokeBorder(MizuTheme.cyan, lineWidth: 1.3)
                    .shadow(color: MizuTheme.cyan.opacity(0.45), radius: 8)
                    .animation(breathing) { $0.opacity(isDimmed ? 0.6 : 1) }
            }
            .onAppear { isDimmed = !reduceMotion }
            .onChange(of: reduceMotion) { isDimmed = !reduceMotion }
    }

    private var breathing: Animation? {
        reduceMotion ? nil : .easeInOut(duration: MizuMotion.breathDuration / 2).repeatForever(autoreverses: true)
    }
}

/// One outline for every size: a tapered tumbler at `neck == 0`, a shouldered bottle at `neck == 1`.
private struct ServingVesselShape: Shape {
    var neck: CGFloat

    var animatableData: CGFloat {
        get { neck }
        set { neck = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let half = rect.width / 2
        let mouthHalf = half * (1 - 0.56 * neck)
        let baseHalf = half * (0.78 + 0.18 * neck)
        let neckY = rect.minY + rect.height * 0.12 * neck
        let shoulderY = neckY + rect.height * 0.15 * neck
        let bend = (shoulderY - neckY) * 0.6
        let radius = min(16, baseHalf * 0.6)
        let cx = rect.midX

        var path = Path()
        path.move(to: CGPoint(x: cx - mouthHalf, y: rect.minY))
        path.addLine(to: CGPoint(x: cx - mouthHalf, y: neckY))
        path.addCurve(
            to: CGPoint(x: cx - half, y: shoulderY),
            control1: CGPoint(x: cx - mouthHalf, y: neckY + bend),
            control2: CGPoint(x: cx - half, y: shoulderY - bend)
        )
        path.addLine(to: CGPoint(x: cx - baseHalf, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: cx - baseHalf + radius, y: rect.maxY),
            control: CGPoint(x: cx - baseHalf, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: cx + baseHalf - radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: cx + baseHalf, y: rect.maxY - radius),
            control: CGPoint(x: cx + baseHalf, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: cx + half, y: shoulderY))
        path.addCurve(
            to: CGPoint(x: cx + mouthHalf, y: neckY),
            control1: CGPoint(x: cx + half, y: shoulderY - bend),
            control2: CGPoint(x: cx + mouthHalf, y: neckY + bend)
        )
        path.addLine(to: CGPoint(x: cx + mouthHalf, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Shared setup controls

struct MizuStepButton: View {
    let systemImage: String
    let label: String
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(isEnabled ? 0.92 : 0.3))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MizuGlassButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

struct MizuChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(title: String, isActive: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isActive = isActive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isActive ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isActive ? .white : .white.opacity(isEnabled ? 0.75 : 0.28))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(
            MizuGlassButtonStyle(
                accentBorder: isActive ? MizuTheme.cyan : MizuTheme.subtleBorder,
                fill: isActive ? MizuTheme.cyan.opacity(0.18) : MizuTheme.cardSurface
            )
        )
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

extension View {
    func mizuSetupCard(border: Color = MizuTheme.subtleBorder) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MizuTheme.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
    }
}

// MARK: - Cup switcher sheet

struct CupSwitcherSheet: View {
    @Environment(HydrationStore.self) private var store
    private let showsLogger: Bool

    init(showsLogger: Bool = true) {
        self.showsLogger = showsLogger
    }

    var body: some View {
        CupSwitcherContent(settings: store.settings, showsLogger: showsLogger)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(MizuTheme.sheetBackground)
            .presentationCornerRadius(28)
    }
}

private enum LogTimeOption: String, CaseIterable, Identifiable {
    case now
    case min15
    case min30
    case hour1
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .now: "Now"
        case .min15: "15m ago"
        case .min30: "30m ago"
        case .hour1: "1h ago"
        case .custom: "Pick time"
        }
    }

    func resolvedDate(customDate: Date, now: Date = Date()) -> Date {
        switch self {
        case .now: now
        case .min15: now.addingTimeInterval(-15 * 60)
        case .min30: now.addingTimeInterval(-30 * 60)
        case .hour1: now.addingTimeInterval(-60 * 60)
        case .custom: min(now, customDate)
        }
    }
}

private struct PendingManualLog {
    let amountMl: Int
    let label: String
    let drinkType: DrinkType
    let timestamp: Date
}

/// Edits a draft and saves it once, so a slider drag does not reschedule every alert at each step.
private struct CupSwitcherContent: View {
    @Environment(HydrationStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let quickLogPresets = [150, 250, 330, 500, 750, 1000]
    private static let minManualMl = 25
    private static let maxManualMl = 2000

    private let showsLogger: Bool
    @State private var servingMl: Int
    @State private var cupPreset: CupPreset
    @State private var gymBottleMl: Int

    @State private var logMl: Int
    @State private var amountText: String
    @State private var drinkType: DrinkType = .water
    @State private var applyHydrationFactor = true
    @State private var timeOption: LogTimeOption = .now
    @State private var customTime: Date = Date()
    @State private var pendingLog: PendingManualLog?
    @FocusState private var amountFocused: Bool

    init(settings: MizuSettings, showsLogger: Bool) {
        self.showsLogger = showsLogger
        _servingMl = State(initialValue: settings.servingMl)
        _cupPreset = State(initialValue: settings.cupPreset)
        _gymBottleMl = State(initialValue: settings.gymBottleMl)
        _logMl = State(initialValue: settings.servingMl)
        _amountText = State(initialValue: "\(settings.servingMl)")
    }

    private var draft: MizuSettings {
        var settings = store.settings
        settings.servingMl = servingMl
        settings.cupPreset = cupPreset
        settings.gymBottleMl = gymBottleMl
        return settings
    }

    private var effectiveLogMl: Int {
        drinkType.effectiveHydrationMl(for: logMl, applyFactor: applyHydrationFactor)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if showsLogger {
                        customLogger
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        if showsLogger {
                            Text("Default Cup & Gym Bottle")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.horizontal, 4)
                        }

                        CupSizePickerView(
                            servingMl: $servingMl,
                            cupPreset: $cupPreset,
                            gymBottleMl: $gymBottleMl,
                            dailyTargetMl: draft.dailyTargetMl,
                            priorityIntervalMinutes: HydrationEngine.adaptiveIntervals(for: draft).priority,
                            priorityWindowText: draft.priorityWindowText
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            .background(MizuTheme.sheetBackground)
            .navigationTitle(showsLogger ? "Log Drink & Cup" : "Your Cup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        amountFocused = false
                        saveIfChanged()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        commitTypedAmount()
                        amountFocused = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(MizuTheme.cyan)
        .onDisappear {
            saveIfChanged()
            logPendingAmount()
        }
    }

    private var customLogger: some View {
        let limitMl = store.evaluation.upperLimitMl
        let passesLimit = store.cycle.totalIntakeMl + effectiveLogMl > limitMl

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Log a Drink Manually")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
                Spacer()
                Text("Type exact ml, drink & time")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }

            // Drink type strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DrinkType.allCases) { type in
                        let selected = drinkType == type
                        let tint = drinkColor(type)
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                drinkType = type
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: type.systemImage)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selected ? tint : .white.opacity(0.6))
                                Text(type.title)
                                    .font(.footnote.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .white : .white.opacity(0.75))
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                        }
                        .buttonStyle(
                            MizuGlassButtonStyle(
                                accentBorder: selected ? tint : MizuTheme.subtleBorder,
                                fill: selected ? tint.opacity(0.18) : MizuTheme.sheetBackground
                            )
                        )
                    }
                }
            }

            // Exact keyboard amount input + steppers
            HStack(spacing: 10) {
                MizuStepButton(
                    systemImage: "minus",
                    label: "Log 25 milliliters less",
                    isEnabled: logMl > Self.minManualMl
                ) {
                    amountFocused = false
                    setManualAmount(logMl - 25)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("250", text: $amountText)
                        .keyboardType(.numberPad)
                        .focused($amountFocused)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 32, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .onChange(of: amountText) { _, newText in
                            let digits = newText.filter(\.isNumber)
                            if digits != newText {
                                amountText = digits
                                return
                            }
                            if let parsed = Int(digits), parsed > 0 {
                                logMl = min(Self.maxManualMl, max(1, parsed))
                            }
                        }
                        .onSubmit { commitTypedAmount() }

                    Text("ml")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .padding(.horizontal, 12)
                .background(MizuTheme.sheetBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(amountFocused ? MizuTheme.cyan : MizuTheme.subtleBorder, lineWidth: 1.1)
                )

                MizuStepButton(
                    systemImage: "plus",
                    label: "Log 25 milliliters more",
                    isEnabled: logMl < Self.maxManualMl
                ) {
                    amountFocused = false
                    setManualAmount(logMl + 25)
                }
            }

            // Quick amount chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Self.quickLogPresets, id: \.self) { presetMl in
                        let active = logMl == presetMl
                        Button {
                            amountFocused = false
                            setManualAmount(presetMl)
                        } label: {
                            Text("\(presetMl) ml")
                                .font(.caption.weight(active ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(active ? .white : .white.opacity(0.72))
                                .padding(.horizontal, 11)
                                .frame(height: 32)
                        }
                        .buttonStyle(
                            MizuGlassButtonStyle(
                                accentBorder: active ? MizuTheme.cyan : MizuTheme.subtleBorder,
                                fill: active ? MizuTheme.cyan.opacity(0.18) : MizuTheme.sheetBackground
                            )
                        )
                    }
                }
            }

            // Optional hydration factor notice for Tea / Protein / Coffee
            if drinkType.hydrationFactor < 1.0 {
                HStack(spacing: 8) {
                    Toggle(isOn: $applyHydrationFactor.animation(.snappy)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hydration credit (\(Int((drinkType.hydrationFactor * 100).rounded()))%)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.88))
                            Text(
                                applyHydrationFactor
                                    ? "\(logMl) ml \(drinkType.title) counts as \(effectiveLogMl) ml water."
                                    : "Counting full \(logMl) ml toward your goal."
                            )
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.58))
                        }
                    }
                    .toggleStyle(.switch)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(MizuTheme.sheetBackground.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            // Time selector (Now / past drink)
            VStack(alignment: .leading, spacing: 8) {
                Text("Time")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.55))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(LogTimeOption.allCases) { option in
                            let active = timeOption == option
                            Button {
                                amountFocused = false
                                withAnimation(.snappy(duration: 0.25)) {
                                    timeOption = option
                                    if option == .custom {
                                        customTime = Date().addingTimeInterval(-20 * 60)
                                    }
                                }
                            } label: {
                                Text(option.label)
                                    .font(.caption.weight(active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : .white.opacity(0.72))
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                            }
                            .buttonStyle(
                                MizuGlassButtonStyle(
                                    accentBorder: active ? MizuTheme.cyan : MizuTheme.subtleBorder,
                                    fill: active ? MizuTheme.cyan.opacity(0.18) : MizuTheme.sheetBackground
                                )
                            )
                        }
                    }
                }

                if timeOption == .custom {
                    DatePicker(
                        "Drink Time",
                        selection: $customTime,
                        in: Date().addingTimeInterval(-12 * 3600)...Date(),
                        displayedComponents: [.hourAndMinute]
                    )
                    .datePickerStyle(.compact)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                }
            }

            // Primary log CTA
            Button {
                commitTypedAmount()
                amountFocused = false
                let effective = effectiveLogMl
                let label: String
                if drinkType == .water {
                    label = "Custom · \(effective) ml"
                } else if effective != logMl {
                    label = "\(drinkType.title) · \(logMl) ml (+\(effective) ml)"
                } else {
                    label = "\(drinkType.title) · \(effective) ml"
                }
                pendingLog = PendingManualLog(
                    amountMl: effective,
                    label: label,
                    drinkType: drinkType,
                    timestamp: timeOption.resolvedDate(customDate: customTime)
                )
                saveIfChanged()
                dismiss()
            } label: {
                Label(
                    "Log \(effectiveLogMl) ml \(drinkType.title)",
                    systemImage: drinkType.systemImage
                )
                .monospacedDigit()
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(effectiveLogMl)))
            }
            .buttonStyle(MizuPrimaryPillButtonStyle(isEnabled: logMl >= Self.minManualMl))
            .disabled(pendingLog != nil || logMl < Self.minManualMl)

            if passesLimit {
                Label(
                    "This goes over your \(VolumeFormatter.litersShort(limitMl)) L limit.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(MizuTheme.roseSoft)
            }
        }
        .mizuSetupCard()
        .sensoryFeedback(.selection, trigger: logMl)
        .sensoryFeedback(.selection, trigger: drinkType)
    }

    private func setManualAmount(_ value: Int) {
        let clamped = min(Self.maxManualMl, max(Self.minManualMl, value))
        withAnimation(.snappy(duration: 0.25)) {
            logMl = clamped
            amountText = "\(clamped)"
        }
    }

    private func commitTypedAmount() {
        let parsed = Int(amountText.filter(\.isNumber)) ?? logMl
        let clamped = min(Self.maxManualMl, max(Self.minManualMl, parsed))
        logMl = clamped
        amountText = "\(clamped)"
    }

    private func drinkColor(_ type: DrinkType) -> Color {
        switch type {
        case .water: MizuTheme.cyan
        case .electrolytes: MizuTheme.amber
        case .protein: MizuTheme.indigo
        case .tea: MizuTheme.emerald
        case .coffee: Color(red: 0.85, green: 0.62, blue: 0.42)
        case .other: Color.white.opacity(0.85)
        }
    }

    /// Logs after the sheet is gone, so the dashboard pour is visible from its first frame.
    private func logPendingAmount() {
        guard let item = pendingLog else { return }
        pendingLog = nil
        Task {
            await store.logWater(
                amountMl: item.amountMl,
                source: .app,
                vesselLabel: item.label,
                drinkType: item.drinkType,
                timestamp: item.timestamp
            )
        }
    }

    private func saveIfChanged() {
        let current = store.settings
        guard current.servingMl != servingMl
            || current.cupPreset != cupPreset
            || current.gymBottleMl != gymBottleMl else { return }

        let (serving, preset, gym) = (servingMl, cupPreset, gymBottleMl)
        Task {
            await store.updateSettings {
                $0.servingMl = serving
                $0.cupPreset = preset
                $0.gymBottleMl = gym
            }
        }
    }
}

extension MizuSettings {
    var priorityWindowText: String {
        "\(priorityStart.formattedShort)–\(priorityEnd.formattedShort)"
    }
}
