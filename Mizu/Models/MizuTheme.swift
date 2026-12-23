import SwiftUI

enum MizuTheme {
    static let obsidian = Color(red: 0.024, green: 0.043, blue: 0.071)
    static let sheetBackground = Color(red: 0.031, green: 0.051, blue: 0.082)
    static let cardSurface = Color(red: 0.058, green: 0.098, blue: 0.149)
    static let cardSurfaceElevated = Color(red: 0.078, green: 0.133, blue: 0.200)
    static let cyan = Color(red: 0.220, green: 0.741, blue: 0.973)
    static let deepCyan = Color(red: 0.020, green: 0.480, blue: 0.780)
    static let emerald = Color(red: 0.200, green: 0.850, blue: 0.550)
    static let amber = Color(red: 0.960, green: 0.650, blue: 0.220)
    static let rose = Color(red: 0.980, green: 0.440, blue: 0.520)
    static let roseSoft = Color(red: 0.990, green: 0.640, blue: 0.690)
    static let indigo = Color(red: 0.520, green: 0.580, blue: 0.980)
    static let indigoSoft = Color(red: 0.650, green: 0.700, blue: 0.980)

    static let subtleBorder = Color.white.opacity(0.09)
    static let strongBorder = Color.white.opacity(0.18)
}

enum MizuMotion {
    static let entrance = Animation.spring(duration: 0.52, bounce: 0.18)
    static let step = Animation.spring(duration: 0.55, bounce: 0.08)
    static let hero = Animation.spring(duration: 0.90, bounce: 0.16)
    static let liquid = Animation.spring(duration: 0.85, bounce: 0.14)
    static let stagger: Double = 0.06
    static let breathDuration: Double = 4.8
}

extension EnvironmentValues {
    @Entry var mizuStepAppeared: Bool = true
}

struct MizuStepReveal<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content()
            .environment(\.mizuStepAppeared, appeared)
            .task {
                guard !appeared else { return }
                if reduceMotion {
                    appeared = true
                    return
                }
                do {
                    try await Task.sleep(for: .milliseconds(45))
                } catch {
                    return
                }
                withAnimation(MizuMotion.entrance) {
                    appeared = true
                }
            }
    }
}

private struct MizuStaggeredModifier: ViewModifier {
    @Environment(\.mizuStepAppeared) private var appeared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    let offsetY: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: (appeared || reduceMotion) ? 0 : offsetY)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.2)
                    : MizuMotion.entrance.delay(Double(index) * MizuMotion.stagger),
                value: appeared
            )
    }
}

extension View {
    func mizuStaggered(_ index: Int, offsetY: CGFloat = 16) -> some View {
        modifier(MizuStaggeredModifier(index: index, offsetY: offsetY))
    }
}

struct MizuGlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var cornerRadius: CGFloat = 999
    var accentBorder: Color = MizuTheme.cyan.opacity(0.28)
    var fill: Color = MizuTheme.cardSurface

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(fill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        configuration.isPressed ? accentBorder.opacity(2.0) : accentBorder,
                        lineWidth: 1.1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .opacity(configuration.isPressed && reduceMotion ? 0.82 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

struct MizuPrimaryPillButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isEnabled: Bool = true
    var isBusy: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let activeVisual = isEnabled || isBusy
        ZStack {
            configuration.label
                .opacity(isBusy ? 0 : 1)
            if isBusy {
                ProgressView()
                    .tint(.white)
            }
        }
        .font(.system(size: 16, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(
            LinearGradient(
                colors: activeVisual
                    ? [Color(red: 0.14, green: 0.58, blue: 0.84), Color(red: 0.05, green: 0.36, blue: 0.62)]
                    : [Color.white.opacity(0.10), Color.white.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    activeVisual ? MizuTheme.cyan.opacity(configuration.isPressed ? 0.9 : 0.55) : Color.white.opacity(0.1),
                    lineWidth: 1.2
                )
        )
        .clipShape(Capsule())
        .scaleEffect(configuration.isPressed && isEnabled && !isBusy && !reduceMotion ? 0.97 : 1.0)
        .opacity(configuration.isPressed && isEnabled && !isBusy && reduceMotion ? 0.84 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
