import SwiftUI
import WakeUI

private enum DemoMetric: Int, CaseIterable {
    case move, active, climb

    var name: String { ["Move", "Active", "Climb"][rawValue] }
    var unit: String { ["kcal", "min", "floors"][rawValue] }
    var target: Int { [600, 45, 20][rawValue] }
    var icon: String { ["flame.fill", "figure.run", "figure.stairs"][rawValue] }
    var color: Color {
        switch self {
        case .move: Color(red: 1, green: 0.22, blue: 0.48)
        case .active: Color(red: 0.74, green: 1, blue: 0.19)
        case .climb: Color(red: 0.03, green: 0.89, blue: 1)
        }
    }
}

struct FitnessScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseExporting) private var exporting
    @State private var selected = DemoMetric.move
    @State private var goals = [0.83, 0.67, 0.48]

    private let palette = FluidPalette([0.1,0.46,0.97], [0.12,0.97,1], [0.75,1,0.21], [1,0.15,0.42])

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let top: CGFloat = cinematic ? 0 : 52
            let h = geo.size.height - top
            let available = min(h - (wide || cinematic ? 0 : 200),
                                geo.size.width * (wide && !cinematic ? 0.48 : 1))
            let side = min(470, max(120, available * 0.82))
            DailyTimeline(paused: paused, fps: 15, duration: cinematic && !exporting ? nil : 1.65) { t in
                let values = progress(at: t)
                let total = values.reduce(0, +) / 3
                FluidContainer(configuration: .init(palette: palette, speed: 44 + 305 * total,
                                                   turbulence: 0.58, direction: .up,
                                                   respectsReduceMotion: false, style: .particles),
                               isPaused: paused) {
                    DailyShade(top: 0.6, bottom: 0.77)
                    let layout = wide && !cinematic ? AnyLayout(HStackLayout(spacing: 12))
                                                  : AnyLayout(VStackLayout(spacing: 0))
                    layout {
                        rings(values, total: total, side: side)
                            .frame(maxHeight: .infinity)
                        if !cinematic { controls }
                    }
                    .padding(.top, top)
                    .padding(.horizontal, 16)
                    .padding(.bottom, wide || cinematic ? 0 : 18)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func progress(at t: Double) -> [Double] {
        if exporting || (paused && t == 0) { return goals }
        return goals.enumerated().map { i, target in
            if cinematic {
                return 0.58 - 0.41 * cos(t * 1.06 + Double(i) * 1.4)
            }
            let normalized = max(0, min(1, (t - Double(i) * 0.10) / 1.45))
            return target * (1 - pow(1 - normalized, 3))
        }
    }

    private func rings(_ values: [Double], total: Double, side: CGFloat) -> some View {
        let width = side * 0.071
        return ZStack {
            ForEach(DemoMetric.allCases, id: \.self) { metric in
                let d = diameter(metric, width: width, side: side)
                Circle().stroke(metric.color.opacity(0.17), lineWidth: width)
                    .frame(width: d, height: d)
            }
            ZStack {
                ForEach(DemoMetric.allCases, id: \.self) { metric in
                    let d = diameter(metric, width: width, side: side)
                    Circle()
                        .trim(from: 0, to: values[metric.rawValue])
                        .stroke(AngularGradient(colors: [metric.color, metric.color.opacity(0.85), metric.color],
                                                center: .center),
                                style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: d, height: d)
                }
            }
            .frame(width: side, height: side)
            .fluidContour(id: values)
            .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
            VStack(spacing: side * 0.018) {
                Text(total.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: side * 0.112, weight: .bold, design: .rounded))
                    .monospacedDigit().minimumScaleFactor(0.7)
                Text("OF GOALS").font(.system(size: side * 0.03, weight: .semibold))
                    .tracking(1.5).foregroundStyle(.white.opacity(0.82))
            }
            .frame(width: side * 0.42)
            .background {
                Circle().fill(.radialGradient(colors: [.black.opacity(0.74), .clear],
                                              center: .center, startRadius: side * 0.10, endRadius: side * 0.24))
                    .frame(width: side * 0.5, height: side * 0.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Average goal completion")
        .accessibilityValue(total.formatted(.percent.precision(.fractionLength(0))))
    }

    private func diameter(_ metric: DemoMetric, width: CGFloat, side: CGFloat) -> CGFloat {
        side - width - CGFloat(metric.rawValue) * width * 2.49
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(DemoMetric.allCases, id: \.self) { metric in
                    Button {
                        selected = metric
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: metric.icon).font(.headline)
                            Text(metric.name).font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(metric.color)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(metric.color.opacity(selected == metric ? 0.19 : 0.035),
                                    in: RoundedRectangle(cornerRadius: 15))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15)
                                .stroke(metric.color.opacity(selected == metric ? 0.63 : 0.12))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == metric ? .isSelected : [])
                    .accessibilityIdentifier("dailyMetric\(metric.rawValue)")
                }
            }
            HStack {
                Text("Sample activity").foregroundStyle(.secondary)
                Spacer()
                let current = Int((goals[selected.rawValue] * Double(selected.target)).rounded())
                Text("\(current) / \(selected.target) \(selected.unit)")
                    .monospacedDigit().fontWeight(.semibold)
                    .accessibilityIdentifier("dailyValue")
            }
            .font(.subheadline)
            .lineLimit(1).minimumScaleFactor(0.72)
            Slider(value: $goals[selected.rawValue], in: 0...1)
                .tint(selected.color)
                .accessibilityLabel("Goal progress")
                .accessibilityIdentifier("dailyProgress")
        }
        .padding(18)
        .frame(maxWidth: 400)
        .background(.black.opacity(0.57), in: RoundedRectangle(cornerRadius: 24))
    }
}
