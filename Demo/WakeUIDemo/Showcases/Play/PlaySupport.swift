import SwiftUI
import UIKit

// A view-scoped task leaves no display link behind on a cinematic cut. Measure
// elapsed time instead of advancing by one fixed step per SwiftUI evaluation.
private struct PlaySchedule: Equatable {
    var size: CGSize
    var paused: Bool
    var cinematic: Bool
}

extension View {
    func playFrames(in size: CGSize, paused: Bool, cinematic: Bool, fps: Double,
                    update: @escaping @MainActor (Double) -> Void) -> some View {
        let schedule = PlaySchedule(size: size, paused: paused, cinematic: cinematic)
        return task(id: schedule) { @MainActor in
            guard !paused, min(size.width, size.height) > 1 else { return }
            let clock = ContinuousClock()
            var last = clock.now
            let tick = Duration.seconds(1 / fps)
            while !Task.isCancelled {
                do { try await clock.sleep(until: last + tick) } catch { return }
                guard !Task.isCancelled else { return }
                let now = clock.now
                let delta = last.duration(to: now).components
                last = now
                let dt = Double(delta.seconds) + Double(delta.attoseconds) * 1e-18
                update(min(1 / 15, max(0, dt)))
            }
        }
    }
}

typealias PlayVector = SIMD2<Double>

extension SIMD2 where Scalar == Double {
    init(play point: CGPoint) { self.init(point.x, point.y) }
    init(play size: CGSize) { self.init(size.width, size.height) }
    var playPoint: CGPoint { CGPoint(x: x, y: y) }
    var playLength: Double { hypot(x, y) }
    var playUnit: Self { self / Swift.max(0.0001, playLength) }
    func playLocation(in size: CGSize) -> UnitPoint {
        UnitPoint(x: x / Swift.max(1, size.width), y: y / Swift.max(1, size.height))
    }
}

/// Keep identities across crossings. An ordinary DragGesture only reports a
/// single location, which isn't enough for opposing paddles or orbit centers.
struct PlayTouchPad: UIViewRepresentable {
    var onContact: (ObjectIdentifier, UITouch.Phase, CGPoint) -> Void

    func makeUIView(context: Context) -> Pad {
        let pad = Pad()
        pad.isMultipleTouchEnabled = true
        pad.backgroundColor = .clear
        return pad
    }

    func updateUIView(_ view: Pad, context: Context) {
        view.onContact = onContact
    }

    final class Pad: UIView {
        var onContact: ((ObjectIdentifier, UITouch.Phase, CGPoint) -> Void)?

        private func report(_ touches: Set<UITouch>) {
            for touch in touches {
                onContact?(ObjectIdentifier(touch), touch.phase, touch.location(in: self))
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { report(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { report(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { report(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { report(touches) }
    }
}

struct PlayHint: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(.footnote, design: .rounded, weight: .medium))
            .lineLimit(2).multilineTextAlignment(.center)
            .foregroundStyle(.white.opacity(0.92))
            .padding(.vertical, 11).padding(.horizontal, 17)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.16)))
            .allowsHitTesting(false)
    }
}
