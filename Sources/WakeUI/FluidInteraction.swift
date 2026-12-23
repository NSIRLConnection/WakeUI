import QuartzCore
import SwiftUI

/// The local disturbance produced by a pointer, finger or programmatic impulse.
public enum FluidInteraction: Int, Sendable, Equatable, CaseIterable {
    case none, stir, inject, repel, vortex
}

struct InputSettings: Equatable, Sendable {
    var mode: FluidInteraction = .none
    var strength = 0.0
    var scroll = 0.0
    var tilt = 0.0

    var listensToPointer: Bool { (mode != .none && strength > 0) || scroll > 0 }

    static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(4, max(0, value)) : 0
    }
}

private extension EnvironmentValues {
    @Entry var fluidInputs = InputSettings()
}

public extension View {
    /// Reacts to taps and drags inside a descendant fluid container.
    /// iOS tracks fingers independently. macOS uses the primary mouse button.
    /// Strength is limited to 0...4. Use zero or `.none` to turn off touch effects.
    func fluidInteraction(_ mode: FluidInteraction, strength: Double = 1) -> some View {
        transformEnvironment(\.fluidInputs) { inputs in
            inputs.mode = mode
            inputs.strength = InputSettings.clamp(strength)
        }
    }

    /// Steers the current with drag velocity, including over a scroll view.
    /// On macOS this also follows wheel events. The current coasts to rest
    /// after input stops. Programmatic scroll position changes are ignored.
    /// Strength is limited to 0...4, with zero disabling the effect.
    func fluidScrollInteraction(strength: Double = 1) -> some View {
        transformEnvironment(\.fluidInputs) { $0.scroll = InputSettings.clamp(strength) }
    }

    /// Steers the current downhill with the device's gravity vector on iOS.
    /// Inactive when device motion is unavailable. Strength is limited to
    /// 0...4, with zero disabling motion updates for this container.
    func fluidTilt(strength: Double = 1) -> some View {
        transformEnvironment(\.fluidInputs) { $0.tilt = InputSettings.clamp(strength) }
    }
}

struct FluidInputLayer: View {
    let controller: FluidController
    let paused: Bool
    @Environment(\.fluidInputs) private var settings
    @State private var visible = true

    var body: some View {
        if !paused && (settings.listensToPointer || settings.tilt > 0) {
            ZStack {
                if visible { PlatformInput(controller: controller, settings: settings) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
            // A TabView can retain a hidden page and its representable.
            .onAppear { visible = true }
            .onDisappear { visible = false }
        }
    }
}

struct PointerSample {
    let location: CGPoint
    let time: TimeInterval
    // A scrolling parent can move under a stationary finger. Measure the
    // velocity in window coordinates and the impulse position locally.
    var screen: CGPoint?

    func unitPoint(in bounds: CGRect) -> UnitPoint? {
        guard bounds.width > 0, bounds.height > 0, bounds.contains(location),
              bounds.width.isFinite, bounds.height.isFinite else { return nil }
        return UnitPoint(x: (location.x - bounds.minX) / bounds.width,
                         y: (location.y - bounds.minY) / bounds.height)
    }

    func velocity(from previous: Self) -> CGVector {
        let elapsed = time - previous.time
        guard elapsed > 0, elapsed <= 0.2 else { return .zero }
        let a = previous.screen ?? previous.location, b = screen ?? location
        return CGVector(dx: (b.x - a.x) / elapsed, dy: (b.y - a.y) / elapsed)
    }
}

/// Relays events directly to the renderer without publishing a SwiftUI update
/// for every input sample. A single decay task serves an entire scroll gesture.
@MainActor
final class InputRelay {
    private(set) var settings = InputSettings()
    private weak var controller: FluidController?
    private var coast: Task<Void, Never>?
    private var wind = CGVector.zero
    private var lastScroll = 0.0

    func configure(_ controller: FluidController, _ settings: InputSettings) {
        if self.controller !== controller { stop() }
        if settings.scroll == 0 && self.settings.scroll > 0 { stopScroll() }
        if settings.tilt == 0 && self.settings.tilt > 0 { self.controller?.setWind(.zero, source: .tilt) }
        self.controller = controller
        self.settings = settings
    }

    func receive(_ sample: PointerSample, previous: PointerSample?, in bounds: CGRect) {
        guard let point = sample.unitPoint(in: bounds) else { return }
        let velocity = previous.map { sample.velocity(from: $0) } ?? .zero
        if settings.mode != .none && settings.strength > 0 {
            controller?.enqueue(at: point, mode: settings.mode, strength: settings.strength,
                                radius: 42, velocity: velocity, now: CACurrentMediaTime(),
                                isTap: previous == nil)
        }
        if previous != nil { scroll(velocity) }
    }

    func tilt(_ vector: CGVector) {
        guard settings.tilt > 0 else { return }
        let scale = 180 * settings.tilt
        controller?.setWind(CGVector(dx: scale * vector.dx, dy: scale * vector.dy), source: .tilt)
    }

    static func momentum(_ velocity: CGVector, strength: Double, elapsed: TimeInterval) -> CGVector {
        let speed = hypot(velocity.dx, velocity.dy)
        guard speed > 0, speed.isFinite, elapsed.isFinite else { return .zero }
        let magnitude = min(300, 0.28 * speed * strength) * exp(-max(0, elapsed) / 0.2)
        guard magnitude >= 1 else { return .zero }
        return CGVector(dx: velocity.dx / speed * magnitude, dy: velocity.dy / speed * magnitude)
    }

    func scroll(_ velocity: CGVector) {
        guard settings.scroll > 0, velocity != .zero else { return }
        lastScroll = CACurrentMediaTime()
        wind = velocity
        _ = updateScroll()
        guard coast == nil else { return }
        coast = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                if !self.updateScroll() {
                    self.coast = nil
                    return
                }
            }
        }
    }

    private func updateScroll() -> Bool {
        let value = Self.momentum(wind, strength: settings.scroll,
                                  elapsed: CACurrentMediaTime() - lastScroll)
        controller?.setWind(value, source: .scroll)
        return value != .zero
    }

    private func stopScroll() {
        coast?.cancel()
        coast = nil
        controller?.setWind(.zero, source: .scroll)
    }

    func stop() {
        if settings.scroll > 0 { stopScroll() }
        if settings.tilt > 0 { controller?.stopTilt() }
    }
}
