import SwiftUI
import WakeUI

struct BreathingScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @State private var pace = 10
    @State private var reset = 0

    private let colors = FluidPalette([0.05,0.23,0.57], [0.07,0.69,0.8],
                                      [0.49,0.97,0.76], [0.13,0.29,0.76])

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let top: CGFloat = cinematic ? 0 : 52
            let bottom: CGFloat = cinematic || wide ? 0 : 96
            let expected = min(geo.size.height-top-bottom, geo.size.width * (wide && !cinematic ? 0.53 : 1))
            let side = min(max(126, expected * 0.83), 480)
            DailyTimeline(paused: paused, fps: 30) { time in
                let cycle = Double(pace)
                let progress = (time / cycle).truncatingRemainder(dividingBy: 1)
                let expansion = (1 - cos(progress * 2 * .pi)) / 2
                let diameter = side * (0.53 + 0.4 * expansion)
                let count = Int(time / cycle)
                FluidContainer(configuration: .init(palette: colors, speed: 38 + expansion * 46,
                                                    turbulence: 0.42, direction: .up,
                                                    respectsReduceMotion: false, style: .silk),
                               isPaused: paused) {
                    DailyShade()
                    let layout = wide ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: 0))
                    layout {
                        ZStack {
                            BreathGuides(progress: progress)
                                .frame(width: side, height: side)
                                .accessibilityHidden(true)
                            Circle()
                                .fill(.radialGradient(colors: [
                                    Color(red: 0.03, green: 0.17, blue: 0.26),
                                    Color(red: 0.015, green: 0.05, blue: 0.14)
                                ], center: .center, startRadius: 0, endRadius: diameter * 0.5))
                                .overlay(Circle().stroke(.linearGradient(colors: [.mint, .cyan, .white],
                                    startPoint: .bottomLeading, endPoint: .topTrailing), lineWidth: 1.8))
                                .shadow(color: .mint.opacity(0.35 + 0.3 * expansion), radius: 18)
                                .frame(width: diameter, height: diameter)
                                .fluidObstacle(.circle)
                                .accessibilityHidden(true)
                            VStack(spacing: side * 0.025) {
                                Text(progress < 0.5 ? "Inhale" : "Exhale")
                                    .font(.system(size: side * 0.105, weight: .light, design: .rounded))
                                    .accessibilityIdentifier("breathPhase")
                                let remaining = (progress < 0.5 ? 0.5 - progress : 1 - progress) * cycle
                                Text("\(Int(ceil(remaining))) s")
                                    .font(.system(size: max(13, side * 0.052), weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.mint)
                            }
                        }
                        .frame(maxWidth: wide ? side : .infinity, maxHeight: .infinity)
                        if !cinematic { settings(cycles: count) }
                    }
                    .padding(.top, top)
                    .padding(.bottom, cinematic || wide ? 0 : 20)
                }
            }
            .id(reset)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func settings(cycles: Int) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("Breath length").fontWeight(.medium)
                Spacer()
                Text("\(cycles) complete").monospacedDigit().foregroundStyle(.mint)
                    .accessibilityIdentifier("breathCount")
            }
            HStack(spacing: 16) {
                Picker("Breath length", selection: $pace) {
                    ForEach([6, 8, 10, 12], id: \.self) { duration in
                        Text("\(duration) s").tag(duration)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: pace) { reset += 1 }
                Button("Restart cycle", systemImage: "arrow.counterclockwise") {
                    reset += 1
                }
                .buttonStyle(DailyRound(diameter: 44))
                .accessibilityIdentifier("breathReset")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(maxWidth: 400)
        .background(.black.opacity(0.54), in: RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 16)
    }
}

private struct BreathGuides: View {
    let progress: Double

    var body: some View {
        Canvas { g, size in
            let r = size.width * 0.5
            g.translateBy(x: r, y: r)
            for i in 0..<72 {
                let angle = Double(i) * 2 * .pi / 72 - .pi/2
                let active = Double(i)/72 <= progress
                let major = i.isMultiple(of: 6)
                let scale = major ? 0.935 : 0.968
                let x = r * cos(angle), y = r * sin(angle)
                var tick = Path()
                tick.move(to: CGPoint(x: x * scale, y: y * scale))
                tick.addLine(to: CGPoint(x: x, y: y))
                g.stroke(tick, with: .color(.white.opacity(active ? 0.95 : 0.36)), lineWidth: major ? 2 : 1)
            }
            let angle = progress * 2 * .pi - .pi / 2
            let center = CGPoint(x: r * cos(angle), y: r * sin(angle))
            g.fill(Path(ellipseIn: CGRect(x: center.x-5, y: center.y-5, width: 10, height: 10)),
                   with: .color(.white))
        }
    }
}
