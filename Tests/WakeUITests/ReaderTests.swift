import SwiftUI
import Testing
@testable import WakeUI

@MainActor
struct ReaderTests {
    @Test func inputBatchIsBoundedNonDestructiveAndExpires() {
        let controller = FluidController()
        for i in 0..<25 {
            controller.enqueue(at: UnitPoint(x: Double(i) / 24, y: 0.6), mode: .vortex, strength: 3,
                               radius: 66, velocity: .zero, now: 5)
        }
        let first = controller.sample(at: 5)
        #expect(first.pulses.count == FluidController.limit)
        #expect(first.pulses.last?.point.x == 1)
        let later = controller.sample(at: 5 + FluidController.duration / 2)
        #expect(later.pulses.count == first.pulses.count)
        #expect(later.pulses.last?.age == 0.5)
        #expect(controller.sample(at: 6).pulses.isEmpty)
    }

    @Test func invalidAndRepeatedInputIsSanitized() throws {
        let c = FluidController()
        for mode in FluidInteraction.allCases {
            c.enqueue(at: .center, mode: mode, strength: .nan, radius: 20, velocity: .zero, now: 12)
            c.enqueue(at: .center, mode: mode, strength: 1, radius: 0, velocity: .zero, now: 12)
        }
        #expect(c.sample(at: 12).pulses.isEmpty)
        for strength in [2.0, 1000] {
            c.enqueue(at: UnitPoint(x: -0.4, y: 1.1), mode: .stir, strength: strength,
                      radius: .greatestFiniteMagnitude, velocity: CGVector(dx: 0, dy: -1700), now: 12)
        }
        let sample = c.sample(at: 12)
        #expect(sample.pulses.count == 1)
        let point = try #require(sample.pulses.first)
        #expect(point.point == SIMD2(0,1))
        #expect(point.velocity == SIMD2(0,-1600))
        #expect(point.strength == 4)
        #expect(point.radius == 512)
    }

    @Test func scrollAndTiltClearIndependently() {
        let controller = FluidController()
        controller.setWind(CGVector(dx: 0, dy: -600), source: .tilt)
        controller.setWind(CGVector(dx: 100, dy: 20), source: .scroll)
        #expect(controller.sample(at: 0).wind == SIMD2(100,-280))
        controller.setWind(.zero, source: .tilt)
        #expect(controller.sample(at: 0).wind == SIMD2(100,20))
        controller.setWind(.zero, source: .scroll)
        #expect(controller.sample(at: 0).wind == .zero)
    }

    @Test func revealFullyOpensAndCloses() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 140)
        #expect(RippleFront(progress: 0).path(in: rect).isEmpty)
        #expect(RippleFront(progress: 1).path(in: rect).boundingRect == rect)
        let half = RippleFront(progress: 0.5).path(in: rect)
        #expect(half.contains(CGPoint(x: 40, y: 70)))
        #expect(!half.contains(CGPoint(x: 170, y: 70)))
    }
}
