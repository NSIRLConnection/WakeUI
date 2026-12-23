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

    @Test func rapidMovesCoalesceAndKeepTheInitialStirTap() {
        for mode in [FluidInteraction.stir, .inject] {
            let controller = FluidController()
            controller.enqueue(at: .center, mode: mode, strength: 1, radius: 42,
                               velocity: .zero, now: 1, isTap: true)
            // One pixel on a 3× screen at 60 Hz, followed by a faster drag sample.
            controller.enqueue(at: UnitPoint(x: 0.5 + 1.0 / 480, y: 0.5), mode: mode,
                               strength: 1, radius: 42, velocity: CGVector(dx: 20, dy: 0),
                               now: 1 + 1.0 / 60)
            controller.enqueue(at: UnitPoint(x: 0.5 + 2.0 / 480, y: 0.5), mode: mode,
                               strength: 1, radius: 42, velocity: CGVector(dx: 40, dy: 0),
                               now: 1 + 1.0 / 40)
            let pulses = controller.sample(at: 1.03).pulses
            let expected = mode == .stir ? [true, false] : [false]
            #expect(pulses.map(\.isTap) == expected)
            #expect(pulses.last?.velocity.x == 40)
        }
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
        #expect(RippleFront(progress: 1).path(in: rect).boundingRect.contains(rect))
        let half = RippleFront(progress: 0.5).path(in: rect)
        #expect(half.contains(CGPoint(x: -8, y: -8)))
        #expect(half.contains(CGPoint(x: 40, y: 70)))
        #expect(!half.contains(CGPoint(x: 170, y: 70)))
    }

    @Test func revealStartsAtTheLeadingEdge() throws {
        let size = CGSize(width: 200, height: 140)
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            var environment = EnvironmentValues()
            environment.layoutDirection = direction
            let mask = try #require(AlphaMask.render(Color.white.fluidReveal(progress: 0.5),
                                                     size: size, environment: environment))
            let row = mask.height / 2 * mask.width
            #expect(mask.coverage[row + mask.width / 5] == (direction == .leftToRight ? 255 : 0))
            #expect(mask.coverage[row + 4 * mask.width / 5] == (direction == .rightToLeft ? 255 : 0))
        }
    }

    @Test func fullRevealPreservesShadowsAndOverflowingBadges() throws {
        let tile = Color.white.frame(width: 40, height: 40)
            .shadow(color: .black.opacity(0.85), radius: 6, x: 4, y: 4)
            .overlay(alignment: .trailing) {
                Color.white.frame(width: 20, height: 16).offset(x: 10)
            }
        func snapshot(_ view: some View) throws -> AlphaMask {
            try #require(AlphaMask.render(view, size: CGSize(width: 88, height: 88),
                                          environment: EnvironmentValues()))
        }
        let original = try snapshot(tile)
        let revealed = try snapshot(tile.fluidReveal(progress: 1))
        #expect(original == revealed)
    }
}
