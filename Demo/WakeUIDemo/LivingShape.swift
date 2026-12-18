import SwiftUI
import WakeUI

/// The bloom uses a custom Shape. The orbit uses one SwiftUI view made from
/// several children whose relative positions change at each step.
struct LivingShape: View {
    let orbit: Bool
    let running: Bool

    @Environment(\.scenePhase) private var scene
    @State private var step = 0
    private var phase: CGFloat { 2 * .pi * CGFloat(step) / 96 }
    private var advancing: Bool { running && scene == .active }

    var body: some View {
        Group {
            if orbit {
                Constellation(phase: phase)
                    .fluidContour(id: step)
            } else {
                Bloom(phase: phase)
                    .fluidShapeObstacle()
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(orbit ? "Moon and orbiting stars" : "Six-petal bloom")
        .task(id: advancing) {
            guard advancing else { return }
            // Step below the mask refresh limit. The current still renders at
            // the chosen frame rate, and pausing preserves the exact silhouette.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(84)) } catch { return }
                step = (step + 1) % 96
            }
        }
    }
}

private struct Bloom: Shape {
    var phase: CGFloat

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let amplitude = 0.19 + 0.07 * sin(phase * 2)
        var path = Path()
        // Reverse the inner contour's winding to leave a circular opening.
        for outer in [true, false] {
            for i in 0..<144 {
                let theta = 2 * CGFloat.pi * CGFloat(i) / 144 * (outer ? 1 : -1)
                let r = outer ? 0.73 + amplitude * cos(6 * theta - phase * 2) : 0.23 + 0.04 * cos(phase * 2)
                let p = CGPoint(x: rect.midX + radius * r * cos(theta),
                                y: rect.midY + radius * r * sin(theta))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        return path
    }
}

private struct Constellation: View {
    let phase: CGFloat

    var body: some View {
        GeometryReader { bounds in
            let side = min(bounds.size.width, bounds.size.height)
            ZStack {
                Image(systemName: "moon.fill").font(.system(size: side * 0.39))
                ForEach(0..<4) { star in
                    let angle = phase + CGFloat(star) * .pi * 0.5
                    Image(systemName: "sparkle")
                        .font(.system(size: side * (star.isMultiple(of: 2) ? 0.16 : 0.11)))
                        .offset(x: cos(angle) * side * 0.41, y: sin(angle) * side * 0.41)
                }
            }
            .frame(width: side, height: side)
        }
    }
}
