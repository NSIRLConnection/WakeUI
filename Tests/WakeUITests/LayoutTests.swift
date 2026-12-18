import Foundation
import Testing
@testable import WakeUI

struct LayoutTests {
    private let bounds = CGRect(x: 16, y: 24, width: 112, height: 48)

    @Test func circleIsInscribedInTheView() throws {
        let effect = FluidEffect.obstacle(.circle)
        let wide = try #require(effect.resolve(id: UUID(), in: bounds))
        #expect(wide.frame == CGRect(x: 48, y: 24, width: 48, height: 48))
        #expect(wide.radius == 24)
        let tall = CGRect(x: 0, y: 0, width: 30, height: 90)
        #expect(effect.resolve(id: UUID(), in: tall)?.frame == CGRect(x: 0, y: 30, width: 30, height: 30))
    }

    @Test func movingACapsuleKeepsItsIdentityAndFullBounds() throws {
        let id = UUID()
        let effect = FluidEffect.obstacle(.capsule)
        let moved = bounds.offsetBy(dx: -35, dy: 10.5)
        let before = try #require(effect.resolve(id: id, in: bounds))
        let after = try #require(effect.resolve(id: id, in: moved))
        #expect(before.kind == .obstacle)
        #expect(before.id == after.id)
        #expect(before.frame == bounds)
        #expect(after.frame == moved)
        #expect(after.radius == 24)
    }

    @Test func roundedCornersFitTheShorterSide() {
        func radius(_ requested: CGFloat) -> CGFloat? {
            let effect = FluidEffect.obstacle(.roundedRectangle(cornerRadius: requested))
            return effect.resolve(id: UUID(), in: bounds)?.radius
        }
        #expect(radius(-4) == 0)
        #expect(radius(7.5) == 7.5)
        #expect(radius(100) == 24)
        #expect(radius(.nan) == 0)
    }

    @Test func sourcesUseFinitePositiveStrength() throws {
        let source = try #require(FluidEffect.emitter(0.25).resolve(id: UUID(), in: bounds))
        #expect(source.kind == .emitter)
        #expect(source.strength == 0.25)
        #expect(source.radius == 24)
        #expect(source.frame == bounds)
        let sink = try #require(FluidEffect.attractor(200).resolve(id: UUID(), in: bounds))
        #expect(sink.kind == .attractor)
        #expect(sink.strength == 4)
        for disabled in [0, -1, Double.nan, Double.infinity] {
            #expect(FluidEffect.emitter(disabled).resolve(id: UUID(), in: bounds) == nil)
            #expect(FluidEffect.attractor(disabled).resolve(id: UUID(), in: bounds) == nil)
        }
    }

    @Test func invalidGeometryIsExcluded() {
        let invalid: [CGRect] = [
            .zero, .infinite, .null,
            CGRect(x: 0, y: 0, width: 0.5, height: 100),
            CGRect(x: 0, y: 0, width: 10, height: CGFloat.nan),
            CGRect(x: CGFloat.infinity, y: 0, width: 10, height: 10),
        ]
        for frame in invalid {
            #expect(FluidEffect.obstacle(.circle).resolve(id: UUID(), in: frame) == nil)
        }
    }
}
