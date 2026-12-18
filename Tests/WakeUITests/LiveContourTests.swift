import SwiftUI
import Testing
@testable import WakeUI

@MainActor
struct LiveContourTests {
    private struct Bar: Shape {
        var fraction: CGFloat

        var animatableData: CGFloat {
            get { fraction }
            set { fraction = newValue }
        }

        func path(in rect: CGRect) -> Path {
            Path(CGRect(x: rect.minX, y: rect.minY,
                        width: rect.width * fraction, height: rect.height))
        }
    }

    @Test func interpolatedShapeUsesCurrentGeometryAndPreservesForeground() throws {
        let size = CGSize(width: 80, height: 50)
        var boundary = ShapeBoundary(shape: Bar(fraction: 0.25))
        let initial = boundary.shape.path(in: CGRect(origin: .zero, size: size))
        boundary.animatableData = 0.75
        let updated = boundary.shape.path(in: CGRect(origin: .zero, size: size))
        #expect(initial != updated)
        #expect(updated.boundingRect.width == 60)
        let displayed = boundary.shape.fluidShapeObstacle().foregroundStyle(.black)
        let mask = try #require(AlphaMask.render(displayed, size: size, environment: EnvironmentValues()))
        #expect(mask.coverage[mask.width / 2] == 255)
        #expect(mask.coverage[mask.width - 1] == 0)
    }

    @Test func groupedContentPreservesGapsAndTheThreshold() throws {
        let badge = HStack(spacing: 20) {
            Circle().fill(.black)
            Rectangle().fill(.white.opacity(0.3))
        }
        .frame(width: 100, height: 40)
        .fluidContour(id: "badge", alphaThreshold: 0.25)
        let mask = try #require(AlphaMask.render(badge, size: CGSize(width: 100, height: 40),
                                                environment: EnvironmentValues()))
        let shape = try #require(ContourField(mask: mask, alphaThreshold: 0.25))
        let center = shape.height / 2 * shape.width
        #expect(shape.texels[center + shape.padding + mask.width / 5].z == 1)
        #expect(shape.texels[center + shape.width / 2].z == 0)
        #expect(shape.texels[center + shape.padding + mask.width * 4 / 5].z == 1)
    }

    @Test func liveMaskResolutionHasASeparateBudget() throws {
        let bounds = CGSize(width: 768, height: 1536)
        let mask = try #require(AlphaMask.render(Rectangle(), size: bounds,
                                                environment: EnvironmentValues(), pixelLimit: 384))
        #expect(mask.width == 192)
        #expect(mask.height == 384)
    }

    @Test func animationCoalescesPendingChangesWithoutStarvingCurrentSolve() async throws {
        let sampler = ContourSampler<Int>()
        let mask = AlphaMask(width: 2, height: 1, coverage: [255, 0])
        var samples = [Int]()
        var previousWasVisible = false
        sampler.submit(1, threshold: 0.5, live: true) {
            samples.append(1)
            for key in 2...30 {
                sampler.submit(key, threshold: 0.5, live: true) {
                    samples.append(key)
                    previousWasVisible = sampler.field(for: key, live: true) != nil
                    return AlphaMask(width: 2, height: 1, coverage: [0, 255])
                }
            }
            return mask
        }
        await sampler.worker?.value
        #expect(samples == [1, 30])
        #expect(previousWasVisible)
        let field = try #require(sampler.field(for: 30, live: false))
        let start = field.padding * field.width + field.padding
        #expect(field.texels[start].z == 0)
        #expect(field.texels[start + 1].z == 1)
        #expect(sampler.worker == nil)
    }

    @Test func discreteReplacementNeverUsesStaleInkAndStopCancelsPendingWork() async {
        let sampler = ContourSampler<String>()
        let mask = AlphaMask(width: 1, height: 1, coverage: [255])
        sampler.submit("original", threshold: 0.5, live: false) { mask }
        await sampler.worker?.value
        #expect(sampler.field(for: "original", live: false) != nil)
        #expect(sampler.field(for: "new", live: false) == nil)

        var rendered = false
        sampler.submit("new", threshold: 0.5, live: true) {
            rendered = true
            return mask
        }
        let task = sampler.worker
        sampler.stop()
        await task?.value
        #expect(!rendered)
        #expect(sampler.field(for: "new", live: true) == nil)
    }
}
