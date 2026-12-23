import QuartzCore
import SwiftUI
import Testing
@testable import WakeUI

@MainActor
struct InteractionInputTests {
    private let bounds = CGRect(x: 15, y: 20, width: 200, height: 120)

    @Test func optInAndStrengthLimits() {
        #expect(!InputSettings().listensToPointer)
        #expect(!InputSettings(mode: .none, strength: 4, tilt: 1).listensToPointer)
        #expect(!InputSettings(mode: .stir, strength: 0).listensToPointer)
        #expect(InputSettings(scroll: 1).listensToPointer)
        #expect(InputSettings(mode: .inject, strength: 0.2).listensToPointer)
        #expect(InputSettings.clamp(.nan) == 0)
        #expect(InputSettings.clamp(.infinity) == 0)
        #expect(InputSettings.clamp(-0.1) == 0)
        #expect(InputSettings.clamp(10) == 4)
    }

    @Test func locationsStayLocalAndIgnoreOutsideTouches() {
        let sample = PointerSample(location: CGPoint(x: 65, y: 110), time: 2)
        #expect(sample.unitPoint(in: bounds) == UnitPoint(x: 0.25, y: 0.75))
        #expect(sample.unitPoint(in: bounds.offsetBy(dx: 100, dy: 0)) == nil)
        #expect(sample.unitPoint(in: .zero) == nil)
    }

    @Test func velocitiesTrackTheFingerWhenTheViewScrolls() {
        let previous = PointerSample(location: .zero, time: 3, screen: CGPoint(x: 70, y: 180))
        let current = PointerSample(location: .zero, time: 3.125, screen: CGPoint(x: 75, y: 120))
        #expect(current.velocity(from: previous) == CGVector(dx: 40, dy: -480))
        #expect(previous.velocity(from: current) == .zero)
        #expect(current.velocity(from: current) == .zero)
        #expect(PointerSample(location: .zero, time: 4).velocity(from: current) == .zero)
    }

    @Test func momentumIsBoundedPreservesDirectionAndCoastsToZero() {
        let drag = CGVector(dx: 3_000, dy: -4_000)
        let initial = InputRelay.momentum(drag, strength: 1, elapsed: 0)
        let coasting = InputRelay.momentum(drag, strength: 1, elapsed: 0.2)
        #expect(initial == CGVector(dx: 180, dy: -240))
        #expect(coasting.dx > 0 && coasting.dx < initial.dx)
        #expect(coasting.dy < 0 && coasting.dy > initial.dy)
        #expect(InputRelay.momentum(drag, strength: 1, elapsed: 2) == .zero)
        #expect(InputRelay.momentum(drag, strength: 0, elapsed: 0) == .zero)
        #expect(InputRelay.momentum(.zero, strength: 1, elapsed: 0) == .zero)
    }

    @Test func stationaryDragDoesNotTriggerAnotherTap() throws {
        let relay = InputRelay()
        let controller = FluidController()
        relay.configure(controller, InputSettings(mode: .stir, strength: 1))
        let sample = PointerSample(location: CGPoint(x: 65, y: 80), time: 1)
        relay.receive(sample, previous: nil, in: bounds)
        let start = try #require(controller.sample(at: CACurrentMediaTime()).pulses.last)
        #expect(start.isTap)
        relay.receive(sample, previous: sample, in: bounds)
        let drag = try #require(controller.sample(at: CACurrentMediaTime()).pulses.last)
        #expect(controller.sample(at: CACurrentMediaTime()).pulses.first?.isTap == true)
        #expect(!drag.isTap)
        #expect(drag.velocity == .zero)
        controller.impulse(at: .center)
        #expect(controller.sample(at: CACurrentMediaTime()).pulses.last?.isTap == true)
    }

    @Test func multipleContactsProduceDistinctImpulses() {
        let controller = FluidController()
        let relay = InputRelay()
        relay.configure(controller, InputSettings(mode: .vortex, strength: 1.5))
        for x in [65.0, 165.0, 250.0] {
            let contact = PointerSample(location: CGPoint(x: x, y: 80), time: 5)
            relay.receive(contact, previous: nil, in: bounds)
        }
        let input = controller.sample(at: CACurrentMediaTime())
        #expect(input.pulses.count == 2)
        #expect(input.pulses.map(\.point) == [SIMD2(0.25, 0.5), SIMD2(0.75, 0.5)])
        #expect(input.pulses.allSatisfy { $0.mode == .vortex && $0.strength == 1.5 })
        #expect(input.wind == .zero)
    }

    @Test func disablingOrRemovingInputsClearsBothWinds() async {
        let controller = FluidController()
        let relay = InputRelay()
        relay.configure(controller, InputSettings(scroll: 1, tilt: 1))
        let start = PointerSample(location: CGPoint(x: 65, y: 80), time: 1)
        let next = PointerSample(location: CGPoint(x: 85, y: 80), time: 1.125)
        relay.receive(next, previous: start, in: bounds)
        relay.tilt(CGVector(dx: 0, dy: -0.5))
        let active = controller.sample(at: CACurrentMediaTime())
        #expect(active.pulses.isEmpty)
        #expect(active.wind.x > 0 && active.wind.y == -90)
        relay.configure(controller, InputSettings(tilt: 1))
        #expect(controller.sample(at: CACurrentMediaTime()).wind == SIMD2(0, -90))
        relay.stop()
        await Task.yield()
        #expect(controller.sample(at: CACurrentMediaTime()).wind == .zero)
    }

    #if os(iOS)
    @Test func gravityRotatesWithTheInterface() {
        let right = CGVector(dx: 1, dy: 0)
        let down = CGVector(dx: 0, dy: 1)
        #expect(DeviceGravity.convert(right, to: .portrait) == right)
        #expect(DeviceGravity.convert(right, to: .landscapeLeft) == down)
        #expect(DeviceGravity.convert(right, to: .landscapeRight) == CGVector(dx: 0, dy: -1))
        #expect(DeviceGravity.convert(down, to: .portraitUpsideDown) == down)
    }
    #endif
}
