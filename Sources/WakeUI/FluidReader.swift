import QuartzCore
import SwiftUI
import simd

/// The drawing treatment for a container. All six styles share its flow field.
public enum FluidStyle: String, CaseIterable, Sendable {
    case filaments, ink, silk, particles, smoke, topographic

    var shaderIndex: Float {
        switch self {
        case .filaments: 0
        case .ink: 1
        case .silk: 2
        case .particles: 3
        case .smoke: 4
        case .topographic: 5
        }
    }
}

extension EnvironmentValues {
    @Entry var fluidStyle: FluidStyle? = nil
    @Entry var fluidController: FluidController? = nil
}

public extension View {
    /// Overrides the rendering style of descendant fluid containers.
    func fluidStyle(_ style: FluidStyle) -> some View {
        environment(\.fluidStyle, style)
    }
}

/// Supplies a controller to this closure and the fluid containers it encloses.
/// A reader shared by multiple containers broadcasts events to all of them.
public struct FluidReader<Content: View>: View {
    @State private var controller = FluidController()
    private let content: (FluidController) -> Content

    public init(@ViewBuilder content: @escaping (FluidController) -> Content) {
        self.content = content
    }

    public var body: some View {
        content(controller).environment(\.fluidController, controller)
    }
}

enum WindSource { case scroll, tilt }

/// Snapshot sampled by the render loop without invalidating the SwiftUI tree.
struct FluidInput {
    var pulses: [Pulse] = []
    var wind: SIMD2<Float> = .zero

    struct Pulse {
        let point: SIMD2<Float>
        let mode: FluidInteraction
        let strength: Float
        let radius: Float
        let velocity: SIMD2<Float>
        var age: Float
        var isTap = false
    }
}

/// Send localized, transient disturbances to a FluidReader's containers.
@MainActor
public final class FluidController {
    static let limit = 16
    nonisolated static let duration: TimeInterval = 0.55

    var queries: [VelocityQuery] = []
    private var events: [(start: TimeInterval, pulse: FluidInput.Pulse)] = []
    private var scroll = SIMD2<Float>.zero
    private var tilt = SIMD2<Float>.zero
    private(set) var tiltStops: UInt64 = 0

    /// The point is normalized to the container, with the origin at top left.
    /// Strength is clamped to 0...4, radius is in points and velocity in points/s.
    /// A short burst fades automatically. Stale events do not replay after a pause.
    public func impulse(at point: UnitPoint, mode: FluidInteraction = .stir,
                        strength: Double = 1, radius: CGFloat = 42, velocity: CGVector = .zero) {
        enqueue(at: point, mode: mode, strength: strength, radius: radius,
                velocity: velocity, now: CACurrentMediaTime(), isTap: velocity == .zero)
    }

    func enqueue(at point: UnitPoint, mode: FluidInteraction, strength: Double,
                 radius: CGFloat, velocity: CGVector, now: TimeInterval, isTap: Bool = false) {
        guard mode != .none, point.x.isFinite, point.y.isFinite, now.isFinite,
              strength.isFinite, strength > 0, radius.isFinite, radius > 0 else { return }
        let position = SIMD2(Float(min(1, max(0, point.x))), Float(min(1, max(0, point.y))))
        let pulse = FluidInput.Pulse(point: position, mode: mode, strength: Float(min(4, strength)),
                                     radius: Float(min(512, max(4, radius))),
                                     velocity: Self.vector(velocity, limit: 1600), age: 0, isTap: isTap)
        // A 120 Hz drag can report several samples inside one display interval.
        // Coalesce close samples, keeping independent touches spatially distinct.
        // Stir taps and drags produce different flow patterns. Keep the first
        // tap even when a single pixel of motion reports a high velocity.
        if let i = events.lastIndex(where: {
            now - $0.start < 1.0 / 40 && $0.pulse.mode == mode &&
            (mode != .stir || $0.pulse.isTap == isTap) &&
            distance_squared($0.pulse.point, position) < 0.0004
        }) {
            events.remove(at: i)
        }
        if events.count >= Self.limit { events.removeFirst() }
        events.append((now, pulse))
    }

    private static func vector(_ value: CGVector, limit: Float) -> SIMD2<Float> {
        guard value.dx.isFinite, value.dy.isFinite else { return .zero }
        let length = hypot(value.dx, value.dy)
        let scale = CGFloat(limit) / max(CGFloat(limit), length)
        return SIMD2(Float(value.dx * scale), Float(value.dy * scale))
    }

    func stopTilt() {
        guard tilt != .zero else { return }
        tilt = .zero
        // Every surface sharing this controller can notice a relay restart.
        tiltStops &+= 1
    }

    func setWind(_ vector: CGVector, source: WindSource) {
        let value = Self.vector(vector, limit: 300)
        switch source {
        case .scroll: scroll = value
        case .tilt: tilt = value
        }
    }

    func sample(at time: TimeInterval, lookback: Float = 0) -> FluidInput {
        // A fast surface sharing this reader must not retire events that a
        // slower one still needs. The queue is also bounded by limit.
        events.removeAll { time - $0.start >= Self.duration + Double(FlowFrame.maximumCatchUp) }
        var input = FluidInput(wind: scroll + tilt)
        for event in events {
            let elapsed = time - event.start
            guard elapsed >= 0, elapsed < Self.duration + Double(lookback) else { continue }
            var pulse = event.pulse
            pulse.age = Float(elapsed / Self.duration)
            input.pulses.append(pulse)
        }
        return input
    }
}
