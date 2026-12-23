import SwiftUI
import Testing
@testable import WakeUI

// A 100 × 30 rectangle centered on (80, 80), rotated by atan2(4, 3).
private let diagonal = [CGPoint(x: 62, y: 31), CGPoint(x: 122, y: 111), CGPoint(x: 38, y: 49)]

struct RotationTests {
    @Test func rotationPreservesLocalSizeAndExcludesCollapsedEdges() throws {
        let capsule = FluidEffect.obstacle(.capsule)
        let bar = try #require(capsule.resolve(id: UUID(), corners: diagonal))
        #expect(bar.frame == CGRect(x: 30, y: 65, width: 100, height: 30))
        #expect(bar.basis == SIMD4<Float>(0.6, 0.8, -0.8, 0.6))
        #expect(bar.radius == 15)
        let circle = try #require(FluidEffect.obstacle(.circle).resolve(id: UUID(), corners: diagonal))
        #expect(circle.frame == CGRect(x: 65, y: 65, width: 30, height: 30))
        let line: [CGPoint] = [.zero, CGPoint(x: 30, y: 40), CGPoint(x: 60, y: 80)]
        #expect(capsule.resolve(id: UUID(), corners: line) == nil)
        #expect(capsule.resolve(id: UUID(), corners: [.zero, .zero, .zero]) == nil)
    }
}

extension MetalTests {
    @Test func quarterTurnMatchesRotatingTheInkBeforeSampling() throws {
        // These masks describe the same off-center stem. Comparing the whole
        // image checks the displacement outside the ink as well as the solid.
        var horizontal = [UInt8](repeating: 0, count: 3_000)
        var vertical = horizontal
        for y in 0..<30 {
            for x in 0..<34 {
                horizontal[y * 100 + x] = 255
                vertical[x * 30 + (29 - y)] = 255
            }
        }
        let stem = try #require(ContourField(mask: .init(width: 100, height: 30, coverage: horizontal)))
        let upright = try #require(ContourField(mask: .init(width: 30, height: 100, coverage: vertical)))
        let points = [CGPoint(x: 95, y: 30), CGPoint(x: 95, y: 130), CGPoint(x: 65, y: 30)]
        let rotated = try #require(FluidEffect.contour(stem).resolve(id: UUID(), corners: points))
        let box = CGRect(x: 65, y: 30, width: 30, height: 100)
        let reference = try #require(FluidEffect.contour(upright).resolve(id: UUID(), in: box))
        let engine = makeEngine()
        for direction in FluidConfiguration.Direction.allCases {
            let expected = try draw(engine, [reference], direction: direction)
            let actual = try draw(engine, [rotated], direction: direction)
            // Allow small floating-point differences between GPU families.
            let mismatches = zip(expected, actual).filter { $0 != $1 }.count
            #expect(mismatches < expected.count / 50)
        }
    }

    @Test func rotatedObstaclesAndAsymmetricInkMatchTheirVisibleAxes() throws {
        let engine = makeEngine()
        let bar = try #require(FluidEffect.obstacle(.capsule).resolve(id: UUID(), corners: diagonal))
        // Only the first third of the mask is opaque. Rotate the mask and its
        // displacement together, preserving which end of the bar contains ink.
        var coverage = [UInt8](repeating: 0, count: 100 * 30)
        for y in 0..<30 {
            for x in 0..<34 { coverage[y * 100 + x] = 255 }
        }
        let mask = AlphaMask(width: 100, height: 30, coverage: coverage)
        let field = try #require(ContourField(mask: mask))
        let shape = try #require(FluidEffect.contour(field).resolve(id: UUID(), corners: diagonal))
        let left = 56 * size + 62, right = 104 * size + 98, across = 98 * size + 56
        for direction in FluidConfiguration.Direction.allCases {
            let pixels = try draw(engine, [bar], direction: direction)
            let solid = pixels[80 * size + 80]
            #expect(pixels[left] == solid)
            #expect(pixels[right] == solid)
            #expect(pixels[across] != solid)
            let contour = try draw(engine, [shape], direction: direction)
            #expect(contour[left] == solid)
            #expect(contour[right] != solid)
            #expect(contour[across] != solid)
        }
    }
}

#if os(macOS)
extension ContourLifecycleTests {
    @Test func rightToLeftLayoutReordersViewsWithoutMirroringTheirLocalAxes() async throws {
        let content = FluidContainer(isPaused: true) {
            HStack(spacing: 12) {
                Text("F7").font(.system(size: 48, weight: .bold)).fluidTextObstacle()
                Capsule().frame(width: 72, height: 28).fluidObstacle()
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        let host = HostedSurface(content, size: CGSize(width: 240, height: 100))
        defer { host.close() }
        try await host.waitUntil { host.coordinator?.elements.count == 2 }
        let elements = try #require(host.coordinator?.elements)
        let bar = try #require(elements.first { $0.kind == .obstacle })
        let text = try #require(elements.first { if case .contour = $0.kind { true } else { false } })
        // The glyphs are already rasterized in physical pixel order.
        #expect(text.frame.minX > bar.frame.maxX)
        #expect(text.basis == SIMD4<Float>(1, 0, 0, 1))
        #expect(bar.basis == SIMD4<Float>(1, 0, 0, 1))
    }

    private struct RotatedGroup: View {
        let angle: Double

        var body: some View {
            FluidContainer(isPaused: true) {
                ZStack {
                    Capsule().frame(width: 100, height: 30).fluidObstacle()
                    Image(systemName: "arrow.right").resizable().fluidImageObstacle()
                        .frame(width: 100, height: 30)
                }
                .rotationEffect(.degrees(angle))
            }
        }
    }

    @Test func rotatingAnAncestorReusesTheContourAndRotatesBothRegistrations() async throws {
        let host = HostedSurface(RotatedGroup(angle: 0), size: CGSize(width: 160, height: 160))
        defer { host.close() }
        func mask() -> ContourField? {
            guard let elements = host.coordinator?.elements else { return nil }
            for element in elements {
                if case let .contour(field) = element.kind { return field }
            }
            return nil
        }
        try await host.waitUntil { mask() != nil }
        let original = try #require(mask())
        host.update(RotatedGroup(angle: 30))
        try await host.waitUntil {
            guard let elements = host.coordinator?.elements, elements.count == 2 else { return false }
            return elements.allSatisfy { abs($0.basis.y - 0.5) < 0.001 }
        }
        let elements = try #require(host.coordinator?.elements)
        for element in elements {
            #expect(abs(element.frame.width - 100) < 0.001)
            #expect(abs(element.frame.height - 30) < 0.001)
        }
        #expect(mask() === original)
    }
}
#endif
