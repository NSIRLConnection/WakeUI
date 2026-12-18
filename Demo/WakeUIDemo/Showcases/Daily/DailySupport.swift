import SwiftUI
import WakeUI

/// A pausable timeline with no catch-up jump on return to the foreground.
struct DailyTimeline<Content: View>: View {
    let paused: Bool
    var fps = 24
    var duration: Double? = nil
    @ViewBuilder let content: (Double) -> Content
    @State private var elapsed: Double = 0

    var body: some View {
        content(elapsed)
            .task(id: paused ? -1 : duration) {
                guard !paused else { return }
                let origin = CACurrentMediaTime() - elapsed
                while !Task.isCancelled && elapsed < (duration ?? .infinity) {
                    do { try await Task.sleep(for: .seconds(1 / Double(fps))) } catch { return }
                    elapsed = CACurrentMediaTime() - origin
                }
            }
    }
}

extension Color {
    init(daily rgb: SIMD3<Float>) {
        self.init(.sRGB, red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }
}

extension FluidPalette {
    var dailyColors: [Color] { [start, middleStart, middleEnd, end].map(Color.init(daily:)) }
}

struct DailyShade: View {
    var top: Double = 0.8
    var bottom: Double = 0.94

    var body: some View {
        LinearGradient(stops: [
            .init(color: Color.black.opacity(top), location: 0),
            .init(color: .clear, location: 0.24),
            .init(color: .clear, location: 0.59),
            .init(color: Color.black.opacity(bottom), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false)
    }
}

struct DailyRound: ButtonStyle {
    var diameter: CGFloat = 48
    var color: Color = .white.opacity(0.1)
    var ink: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: diameter * 0.385, weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: diameter, height: diameter)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.12)))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
    }
}
