import SwiftUI

struct LiquidVesselView: View {
    let intakeMl: Int
    let targetMl: Int
    let upperLimitMl: Int
    let reachedUpperLimit: Bool
    let isAwake: Bool
    var compact: Bool = false
    var showsReadout: Bool = true
    var pourTrigger: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var displayedMl: Int?
    @State private var didDecrease = false
    @State private var goalArrived = false
    @State private var goalPulse = 0

    private func ratio(_ ml: Int) -> Double {
        guard upperLimitMl > 0 else { return 0 }
        return min(1, max(0, Double(ml) / Double(upperLimitMl)))
    }

    private var glow: Color {
        reachedUpperLimit ? MizuTheme.rose : (isAwake ? MizuTheme.cyan : MizuTheme.indigo)
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let radius = size.width * (96 / 228)
            let glass = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let top: CGFloat = compact ? 22 : 28
            let bottom: CGFloat = compact ? 8 : 10

            ZStack {
                glass.fill(
                    LinearGradient(
                        colors: [MizuTheme.cardSurface, MizuTheme.obsidian],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                MizuLiquidFillView(
                    fillRatio: ratio(intakeMl),
                    isAwake: isAwake,
                    reachedUpperLimit: reachedUpperLimit,
                    compact: compact,
                    pourTrigger: pourTrigger,
                    topPadding: top,
                    bottomPadding: bottom
                )
                .clipShape(glass)

                glass.inset(by: size.width * 0.065)
                    .stroke(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.15), .white.opacity(0.06), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: size.width * 0.045
                    )
                    .mask(LinearGradient(colors: [.white, .clear, .clear], startPoint: .leading, endPoint: .trailing))
                    .blur(radius: 2.5)

                if showsReadout {
                    markers(in: size, radius: radius, top: top, bottom: bottom)
                    readout
                        .frame(maxWidth: size.width * 0.58)
                }

                rim(glass)
            }
            .frame(width: size.width, height: size.height)
            .background {
                RadialGradient(
                    colors: [glow.opacity(isAwake ? 0.24 : 0.16), glow.opacity(0.06), .clear],
                    center: .center,
                    startRadius: 12,
                    endRadius: size.width * 0.78
                )
                .frame(width: size.width * 1.6, height: size.width * 1.6)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: glow)
            }
        }
        .aspectRatio(compact ? (190.0 / 240.0) : (228.0 / 330.0), contentMode: .fit)
        .frame(maxWidth: compact ? 190 : nil, maxHeight: compact ? 240 : 320)
        .onChange(of: intakeMl, initial: true) { old, new in
            didDecrease = new < old
            displayedMl = new
            if old == 0, new > 0 { goalArrived = true }
            if !reduceMotion, old < targetMl, new >= targetMl {
                goalPulse += 1
            }
        }
        .task(id: scenePhase) {
            guard showsReadout, !goalArrived, scenePhase == .active else { return }
            if !reduceMotion {
                // Allow a staged preview's first pour to start both springs together.
                let delay = compact && intakeMl == 0 ? 200 : 60
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            }
            goalArrived = true
        }
        .accessibilityHidden(!showsReadout)
    }

    private func rim(_ glass: RoundedRectangle) -> some View {
        glass.strokeBorder(
            LinearGradient(
                colors: [.white.opacity(0.35), glow.opacity(0.28), .white.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1.25
        )
        .shadow(color: glow.opacity(0.4), radius: 6)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: glow)
        .overlay {
            glass.strokeBorder(MizuTheme.emerald, lineWidth: 2)
                .shadow(color: MizuTheme.emerald, radius: 9)
                .keyframeAnimator(initialValue: 0.0, trigger: goalPulse) { [reduceMotion] view, intensity in
                    view.opacity(reduceMotion ? 0 : intensity)
                } keyframes: { _ in
                    CubicKeyframe(1, duration: 0.16)
                    CubicKeyframe(0, duration: 0.72)
                }
        }
    }

    private var readout: some View {
        let amount = displayedMl ?? intakeMl
        let percent = targetMl > 0 ? Int((Double(amount) / Double(targetMl) * 100).rounded()) : 0
        let radius: CGFloat = compact ? 86 : 110

        return VStack(spacing: compact ? 3 : 5) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(VolumeFormatter.liters(amount))
                    .font(.system(size: compact ? 36 : 48, weight: .light, design: .rounded))
                    .contentTransition(.numericText(countsDown: didDecrease))
                Text("L")
                    .font(.system(size: compact ? 16 : 20, weight: .light, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }

            Text("of \(VolumeFormatter.litersShort(targetMl)) L · \(percent)%")
                .font(.system(size: compact ? 11 : 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .contentTransition(.numericText(countsDown: didDecrease))
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .monospacedDigit()
        .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: amount)
        .background {
            RadialGradient(
                colors: [MizuTheme.obsidian.opacity(0.6), MizuTheme.obsidian.opacity(0.24), .clear],
                center: .center,
                startRadius: 12,
                endRadius: radius
            )
            .frame(width: radius * 2 + 4, height: radius * 2 + 4)
        }
    }

    @ViewBuilder
    private func markers(in size: CGSize, radius: CGFloat, top: CGFloat, bottom: CGFloat) -> some View {
        let separate = targetMl < upperLimitMl
        let cap = VolumeFormatter.litersShort(upperLimitMl)
        let capInset = domeInset(at: top, radius: radius) + 10

        ZStack {
            hairline(MizuTheme.rose.opacity(0.55))
            badge(separate ? "\(cap) L CAP" : "\(cap) L GOAL · CAP", color: MizuTheme.roseSoft)
        }
        .padding(.horizontal, capInset)
        .position(x: size.width / 2, y: top)

        if separate {
            let goal = goalArrived || reduceMotion ? ratio(targetMl) : 0
            let lineY = size.height - bottom - goal * (size.height - top - bottom)
            let badgeY = max(top + (compact ? 21 : 24), lineY - 11)
            let nearReadout = abs(badgeY - size.height / 2) < (compact ? 40 : 50)
            let badgeInset = nearReadout ? 6 : domeInset(at: min(badgeY - 8, size.height - badgeY - 8), radius: radius) + 10
            let label = nearReadout ? "GOAL" : "\(VolumeFormatter.litersShort(targetMl)) L GOAL"

            ZStack {
                hairline(.white.opacity(0.28))
                    .padding(.horizontal, domeInset(at: min(lineY, size.height - lineY), radius: radius) + 10)
                    .position(x: size.width / 2, y: lineY)

                badge(label, color: .white.opacity(0.86), short: nearReadout)
                    .frame(maxWidth: nearReadout ? max(0, size.width * 0.2 - badgeInset) : nil)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, badgeInset)
                    .position(x: size.width / 2, y: badgeY)
            }
            .opacity(goal > 0 ? 1 : 0)
            .animation(reduceMotion ? nil : MizuMotion.liquid, value: goal)
        }
    }

    private func badge(_ label: String, color: Color, short: Bool = false) -> some View {
        Text(label)
            .font(.system(size: compact ? 8.5 : 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, short ? 3 : 6)
            .padding(.vertical, 2)
            .background(MizuTheme.obsidian.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
    }

    private func hairline(_ color: Color) -> some View {
        DashedHorizontalLine()
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(height: 1)
    }

    private func domeInset(at y: CGFloat, radius: CGFloat) -> CGFloat {
        let dy = max(0, radius - y)
        return max(4, radius - sqrt(max(0, radius * radius - dy * dy)))
    }
}

private struct DashedHorizontalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.width, y: rect.midY))
        return path
    }
}

private struct FillMotion {
    static let spring = Spring(duration: 0.85, bounce: 0.14)
    static let settleTime = 1.45

    var origin: Double = 0
    var target: Double = 0
    var velocity: Double = 0
    var startedAt: Date = .distantPast

    func value(at date: Date) -> Double {
        let elapsed = max(0, date.timeIntervalSince(startedAt))
        guard elapsed < Self.settleTime else { return target }
        return origin + Self.spring.value(target: target - origin, initialVelocity: velocity, time: elapsed)
    }

    mutating func retarget(to next: Double, at date: Date) {
        guard next != target else { return }
        let elapsed = max(0, date.timeIntervalSince(startedAt))
        let current = value(at: date)
        velocity = elapsed < Self.settleTime
            ? Self.spring.velocity(target: target - origin, initialVelocity: velocity, time: elapsed)
            : 0
        origin = current
        target = next
        startedAt = date
    }
}

private struct PourImpulse {
    var startedAt: Date = .distantPast
    private var displacement = 0.0
    private var momentum = 0.0

    func sample(after elapsed: Double) -> (tilt: Double, speed: Double) {
        guard elapsed < FillMotion.settleTime else { return (0, 0) }
        let phase = 10.5 * elapsed
        let decay = exp(-3.25 * elapsed)
        let c = cos(phase) * decay
        let s = sin(phase) * decay
        return (displacement * c + momentum * s, momentum * c - displacement * s)
    }

    mutating func push(at date: Date) {
        let current = sample(after: max(0, date.timeIntervalSince(startedAt)))
        displacement = current.tilt
        // Bound the oscillator's energy without moving the surface at the instant of a pour.
        let limit = sqrt(max(0, 1.8 * 1.8 - displacement * displacement))
        momentum = min(limit, current.speed + 1)
        startedAt = date
    }
}

struct MizuLiquidFillView: View {
    let fillRatio: Double
    let isAwake: Bool
    let reachedUpperLimit: Bool
    let compact: Bool
    let pourTrigger: Int
    var waveAmplitudeScale: Double = 1.0
    var topPadding: CGFloat = 0
    var bottomPadding: CGFloat = 0
    var animateFromZeroOnAppear: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var fill = FillMotion()
    @State private var rose = FillMotion()
    @State private var pour = PourImpulse()
    @State private var previousTrigger: Int?
    @State private var lastEvent: Date?

    private struct Input: Equatable {
        let ratio: Double
        let trigger: Int
        let capped: Bool
        let reduced: Bool
        let active: Bool
    }

    var body: some View {
        let input = Input(
            ratio: min(1, max(0, fillRatio)), trigger: pourTrigger, capped: reachedUpperLimit,
            reduced: reduceMotion, active: scenePhase == .active
        )
        let paused = !input.active || input.reduced || (lastEvent == nil && (!isAwake || input.ratio <= 0.001))
        let pending = previousTrigger == nil

        TimelineView(.animation(minimumInterval: nil, paused: paused)) { timeline in
            let date = timeline.date
            let level = input.reduced || (pending && !animateFromZeroOnAppear) ? input.ratio : fill.value(at: date)
            let capTint = input.reduced || pending ? (input.capped ? 1.0 : 0.0) : rose.value(at: date)
            let elapsed = input.reduced ? FillMotion.settleTime : max(0, date.timeIntervalSince(pour.startedAt))
            let tilt = pour.sample(after: elapsed).tilt
            let time = input.reduced ? 0 : date.timeIntervalSinceReferenceDate

            Canvas { context, size in
                guard level > 0.001, size.width > 0, size.height > 0 else { return }
                drawLiquid(
                    in: &context, size: size, level: min(1, level), time: time,
                    tilt: tilt, pourElapsed: elapsed, capTint: min(1, max(0, capTint))
                )
            }
        }
        .task(id: input) {
            guard input.active || input.reduced else { return }
            let initial = previousTrigger == nil
            if initial && animateFromZeroOnAppear && !input.reduced {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            let tint = input.capped ? 1.0 : 0.0
            if input.reduced || (initial && !animateFromZeroOnAppear) {
                fill = FillMotion(origin: input.ratio, target: input.ratio)
                rose = FillMotion(origin: tint, target: tint)
                pour = PourImpulse()
                lastEvent = nil
            } else {
                if initial { rose = FillMotion(origin: tint, target: tint) }
                let now = Date()
                let impulse = input.ratio > fill.target || input.trigger > (previousTrigger ?? input.trigger)
                if impulse || input.ratio != fill.target || tint != rose.target {
                    if impulse { pour.push(at: now) }
                    fill.retarget(to: input.ratio, at: now)
                    rose.retarget(to: tint, at: now)
                    lastEvent = now
                }
            }
            previousTrigger = input.trigger
        }
        .task(id: lastEvent) {
            guard let event = lastEvent else { return }
            let remaining = max(0, FillMotion.settleTime + event.timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            if lastEvent == event { lastEvent = nil }
        }
        .accessibilityHidden(true)
    }

    private func drawLiquid(
        in context: inout GraphicsContext, size: CGSize, level: Double, time: Double,
        tilt: Double, pourElapsed: Double, capTint: Double
    ) {
        let usableHeight = max(0, size.height - topPadding - bottomPadding)
        let depth = level * usableHeight + bottomPadding * min(1, level / 0.025)
        let surfaceY = size.height - depth
        let amplitude = min(compact ? 5.0 : 6.5, depth * 0.22) * waveAmplitudeScale
        let light = isAwake ? MizuTheme.cyan : MizuTheme.indigo
        let dark = isAwake ? MizuTheme.deepCyan : Color(red: 0.22, green: 0.28, blue: 0.64)
        let top = light.mix(with: MizuTheme.rose, by: capTint)
        let base = dark.mix(with: Color(red: 0.72, green: 0.18, blue: 0.32), by: capTint)
        let highlight = top.mix(with: .white, by: 0.56)
        let start = CGPoint(x: size.width / 2, y: surfaceY)
        let end = CGPoint(x: size.width / 2, y: size.height)
        context.opacity = min(1, (level - 0.001) / 0.004)

        func surface(back: Bool) -> Path {
            let phase = time * (back ? -1.15 : 1.55)
            let frequency = 2 * Double.pi / (back ? 1.15 : 0.95)
            let steps = max(24, Int(ceil(size.width / 3)))
            var path = Path()
            for index in 0...steps {
                let u = Double(index) / Double(steps)
                let normalizedX = 2 * u - 1
                let wave = sin(phase + frequency * u) * (back ? 0.82 : 1)
                let ripple = tilt * sin(4 * .pi * u - time * 9) * 0.48
                let slosh = 1.65 * tilt * normalizedX + ripple
                let y = surfaceY + amplitude * (wave + slosh - (back ? 0.55 : 0))
                let point = CGPoint(x: size.width * u, y: min(size.height, y))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }

        func closed(_ surface: Path) -> Path {
            var path = surface
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
            path.closeSubpath()
            return path
        }

        context.fill(
            closed(surface(back: true)),
            with: .linearGradient(
                Gradient(colors: [highlight.opacity(0.4), base.opacity(0.52)]),
                startPoint: start, endPoint: end
            )
        )

        let meniscus = surface(back: false)
        let liquid = closed(meniscus)
        context.fill(
            liquid,
            with: .linearGradient(
                Gradient(colors: [top.opacity(0.9), base.opacity(0.96)]),
                startPoint: start, endPoint: end
            )
        )

        var bubbles = context
        bubbles.clip(to: liquid)
        drawBubbles(in: &bubbles, size: size, depth: depth, time: time, pourElapsed: pourElapsed)

        context.stroke(meniscus, with: .color(highlight.opacity(0.18 + abs(tilt) * 0.12)), lineWidth: 3.2)
        context.stroke(
            meniscus,
            with: .linearGradient(
                Gradient(colors: [highlight.opacity(0.3), .white.opacity(0.8), highlight, .white.opacity(0.42)]),
                startPoint: CGPoint(x: 0, y: surfaceY),
                endPoint: CGPoint(x: size.width, y: surfaceY)
            ),
            lineWidth: 1.2
        )
    }

    private func drawBubbles(
        in context: inout GraphicsContext, size: CGSize, depth: CGFloat, time: Double, pourElapsed: Double
    ) {
        let burst = pourElapsed < FillMotion.settleTime
        for index in 0..<(burst ? 9 : 3) {
            let seed = Double(index)
            let ambient = index < 3
            let progress = ambient
                ? (time * (0.22 + seed * 0.08) + seed * 0.37).truncatingRemainder(dividingBy: 1)
                : (pourElapsed - (seed - 3) * 0.045) / (1.0 + 0.08 * sin(seed))
            guard progress > 0, progress < 1 else { continue }
            let fraction = ambient ? 0.32 + seed * 0.18 : 0.26 + (seed - 3) * 0.096
            let x = size.width * fraction + sin(time * 2.4 + seed * 4) * 3.5
            let y = size.height - depth * progress
            let radius = min(depth * 0.14, (compact ? 1.95 : 2.65) + 0.8 * sin(seed * 4))
            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            let alpha = sin(progress * .pi) * (ambient ? 0.24 : 0.5)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(alpha)))
        }
    }
}
