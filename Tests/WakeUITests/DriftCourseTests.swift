import SwiftUI
import Testing
@testable import WakeUI

/// These run without a GPU. They drive the drift nodes with chosen velocities.
@MainActor
struct DriftCourseTests {
    private let size = CGSize(width: 400, height: 600)

    private func obstacle(_ shape: FluidShape = .circle, at center: CGPoint, width: CGFloat,
                          height: CGFloat, angle: Double = 0, drifter: UUID? = nil) throws -> FluidElement {
        let bounds = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        var element = try #require(FluidEffect.obstacle(shape).resolve(id: UUID(), in: bounds))
        element.basis = [Float(cos(angle)), Float(sin(angle)), Float(-sin(angle)), Float(cos(angle))]
        element.drifter = drifter
        return element
    }

    private func gap(_ node: DriftNode, _ field: FluidField) throws -> Double {
        let position = try #require(node.position)
        let point = SIMD2(Double(position.x * size.width), Double(position.y * size.height))
        return field.obstacles.outlines.map { $0.distance(to: point) }.min() ?? .infinity
    }

    private func launch(at point: UnitPoint, clearance: CGFloat?, edges: FluidDriftEdges = .clamp,
                        around elements: [FluidElement]) -> (DriftNode, FluidField) {
        let field = FluidField(), node = DriftNode()
        field.obstacles = DriftObstacles(size: size, elements: elements)
        node.attach(to: field, at: point, drag: 1, edges: edges, clearance: clearance)
        return (node, field)
    }

    @Test(arguments: [FluidShape.circle, .capsule, .roundedRectangle(cornerRadius: 12),
                      .roundedRectangle(cornerRadius: 0)])
    func rimStaysAtTheClearanceFromRotatedShapes(shape: FluidShape) throws {
        let element = try obstacle(shape, at: CGPoint(x: 210, y: 280), width: 150, height: 60, angle: 0.6)
        let outline = try #require(DriftOutline(element))
        for i in 0..<100 {
            let point = outline.rim(Double(i) / 100, clearance: 20)
            #expect(abs(outline.distance(to: point) - 20) < 0.0001)
            let inside = outline.center + (point - outline.center) * 0.3
            #expect(abs(outline.distance(to: outline.exit(from: inside, clearance: 20)) - 20) < 0.0001)
        }
        #expect(outline.distance(to: outline.center) < 0)
    }

    @Test(arguments: [0.0, 0.7])
    func headOnDrifterRoundsAnObstacleAndKeepsItsMomentum(angle: Double) throws {
        let shape = FluidShape.roundedRectangle(cornerRadius: 10)
        let element = try obstacle(shape, at: CGPoint(x: 200, y: 300), width: 120, height: 50, angle: angle)
        let (node, field) = launch(at: UnitPoint(x: 0.5, y: 0.2), clearance: 30, around: [element])
        let revision = node.revision
        for frame in 0..<400 {
            node.advance([0, 120], size: size, step: 1.0 / 60, now: Double(frame) / 60)
            #expect(try gap(node, field) > 29.999)
        }
        #expect(try #require(node.position).y > 0.9)
        // A correction must not discard velocity samples that are in flight.
        #expect(node.revision == revision)
    }

    @Test func passiveDriftersIgnoreObstacles() throws {
        let element = try obstacle(at: CGPoint(x: 200, y: 300), width: 100, height: 100)
        let (node, field) = launch(at: UnitPoint(x: 0.5, y: 0.45), clearance: nil, around: [element])
        #expect(node.position == UnitPoint(x: 0.5, y: 0.45) && node.published == nil)
        #expect(try gap(node, field) < 0)
    }

    @Test func narrowGapHoldsADrifterUntilItOpens() throws {
        let left = try obstacle(at: CGPoint(x: 115, y: 300), width: 150, height: 150)
        let right = try obstacle(at: CGPoint(x: 285, y: 300), width: 150, height: 150)
        let (node, field) = launch(at: UnitPoint(x: 0.5, y: 0.1), clearance: 30, around: [left, right])
        func drift(_ frames: Int) throws {
            for frame in 0..<frames {
                node.advance([0, 120], size: size, step: 1.0 / 60, now: Double(frame) / 60)
                #expect(try gap(node, field) > 29.999)
            }
        }
        try drift(300)
        let resting = try #require(node.position)
        #expect(resting.y < 0.5)
        try drift(60)
        // It waits there without rattling between the two.
        #expect(node.position == resting)
        let moved = try obstacle(at: CGPoint(x: 340, y: 300), width: 150, height: 150)
        field.obstacles = DriftObstacles(size: size, elements: [left, moved])
        try drift(300)
        #expect(try #require(node.position).y > 0.9)
    }

    @Test func movedObstaclePushesADrifterAsideWithoutASample() throws {
        let (node, field) = launch(at: UnitPoint(x: 0.6, y: 0.5), clearance: 25, around: [])
        let revision = node.revision
        #expect(node.published == nil)
        let element = try obstacle(at: CGPoint(x: 230, y: 300), width: 100, height: 100)
        field.obstacles = DriftObstacles(size: size, elements: [element])
        #expect(try gap(node, field) > 24.999)
        #expect(node.published == node.position && node.revision == revision)
        // The app can place a drifter anywhere. It gets the same correction.
        node.move(to: UnitPoint(x: 230.0 / 400, y: 0.5))
        #expect(try gap(node, field) > 24.999)
        #expect(node.published == node.position)
    }

    @Test func fastDrifterCannotCrossAThinObstacle() throws {
        let bar = try obstacle(.capsule, at: CGPoint(x: 200, y: 300), width: 400, height: 4)
        let (node, field) = launch(at: UnitPoint(x: 0.5, y: 0.4), clearance: 6, around: [bar])
        for frame in 0..<30 {
            node.advance([0, 540], size: size, step: 0.4, now: Double(frame))
            #expect(try gap(node, field) > 5.999)
        }
        let position = try #require(node.position)
        #expect(position.y < 0.5 && (0...1).contains(position.x))
    }

    @Test func ownObstacleOtherEffectsAndFullContainersLeaveADrifterAlone() throws {
        let field = FluidField(), node = DriftNode()
        node.attach(to: field, at: .center, drag: 1, edges: .wrap, clearance: 40)
        let own = try obstacle(at: CGPoint(x: 200, y: 300), width: 80, height: 80, drifter: node.id)
        let bounds = CGRect(x: 160, y: 260, width: 80, height: 80)
        let emitter = try #require(FluidEffect.emitter(1).resolve(id: UUID(), in: bounds))
        field.obstacles = DriftObstacles(size: size, elements: [own, emitter])
        #expect(node.position == .center && node.published == nil)
        let wall = try obstacle(.roundedRectangle(cornerRadius: 0), at: CGPoint(x: 200, y: 300),
                                width: 400, height: 600)
        field.obstacles = DriftObstacles(size: size, elements: [wall])
        #expect(node.position == .center)
        node.advance([80, 0], size: size, step: 0.02, now: 1)
        #expect(node.position == .center)
    }
}

#if os(macOS)
@MainActor @Observable private final class Harbor {
    var boat = UnitPoint.center
    var stone: CGFloat = 40
}

extension BackdropTests {
    private struct Crossing: View {
        @Bindable var harbor: Harbor

        var body: some View {
            FluidContainer(isPaused: true) {
                Circle().frame(width: 40, height: 40)
                    .fluidObstacle(.circle)
                    .position(x: harbor.stone, y: 80)
                // This one carries its own obstacle and must not flee from it.
                Capsule().frame(width: 36, height: 16)
                    .fluidObstacle()
                    .fluidDrift(position: $harbor.boat, clearance: 20)
            }
        }
    }

    @Test func pausedDrifterClearsAMovedObstacleAndUpdatesItsBinding() async throws {
        let harbor = Harbor(), size = CGSize(width: 240, height: 160)
        let host = HostedSurface(Crossing(harbor: harbor), size: size)
        defer { host.close() }
        try await host.waitUntil { host.coordinator?.elements.count == 2 }
        #expect(harbor.boat == .center)
        func gap() -> CGFloat {
            hypot(harbor.boat.x * size.width - harbor.stone, harbor.boat.y * size.height - 80) - 20
        }
        harbor.stone = 118
        try await host.waitUntil { gap() > 19.99 }
        let node = try #require(host.coordinator?.field?.nodes.first)
        #expect(node.position == harbor.boat)
        // Put it back on the stone twice. Both have to be corrected.
        for _ in 0..<2 {
            harbor.boat = .center
            try await host.waitUntil { gap() > 19.99 }
            #expect(node.position == harbor.boat)
        }
    }
}
#endif
