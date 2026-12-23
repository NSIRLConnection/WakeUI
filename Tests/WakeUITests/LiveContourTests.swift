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
        #expect(shape.rgba(at: center + shape.padding + mask.width / 5).z == 1)
        #expect(shape.rgba(at: center + shape.width / 2).z == 0)
        #expect(shape.rgba(at: center + shape.padding + mask.width * 4 / 5).z == 1)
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
        let size = CGSize(width: 2, height: 1)
        let mask = AlphaMask(width: 2, height: 1, coverage: [255, 0])
        var samples = [Int]()
        var previousWasVisible = false
        sampler.submit(1, size: size, threshold: 0.5, live: true) {
            samples.append(1)
            for key in 2...30 {
                sampler.submit(key, size: size, threshold: 0.5, live: true) {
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
        #expect(field.rgba(at: start).z == 0)
        #expect(field.rgba(at: start + 1).z == 1)
        #expect(sampler.worker == nil)
    }

    @Test func resizingReusesStaticMaskUntilTheFinalSize() async throws {
        let sampler = ContourSampler<String>()
        var widths = [Int]()
        var early = [Int]()
        func resize(_ width: Int) {
            let start = ContinuousClock.now
            sampler.submit("symbol", size: CGSize(width: width, height: 1), threshold: 0.5, live: false) {
                widths.append(width)
                if width > 1 && ContinuousClock.now - start < .milliseconds(100) {
                    early.append(width)
                }
                return AlphaMask(width: width, height: 1, coverage: Array(repeating: 255, count: width))
            }
        }

        resize(1)
        await sampler.worker?.value
        for width in 2...31 {
            let prior = ObjectIdentifier(try #require(sampler.field(for: "symbol", live: false)))
            let start = ContinuousClock.now
            resize(width)
            #expect(sampler.field(for: "symbol", live: false).map(ObjectIdentifier.init) == prior)
            try await Task.sleep(for: .milliseconds(8))
            // If another suite occupied the main actor for a full debounce
            // interval, this size legitimately had time to settle.
            if ContinuousClock.now - start < .milliseconds(100) {
                #expect(sampler.field(for: "symbol", live: false).map(ObjectIdentifier.init) == prior)
            }
        }
        await sampler.worker?.value
        let final = try #require(sampler.field(for: "symbol", live: false))
        #expect(final.width - 2 * final.padding == 31)
        #expect(early.isEmpty)
        #expect(widths.first == 1 && widths.last == 31)
        let beforeRoundTrip = widths

        // A temporary size change, such as entering and exiting a preview.
        resize(40)
        resize(31)
        await sampler.worker?.value
        #expect(sampler.field(for: "symbol", live: false) === final)
        #expect(widths == beforeRoundTrip)
    }

    @Test func replacementOrDisappearanceCancelsDeferredStaticResize() async throws {
        let sampler = ContourSampler<String>()
        let mask = AlphaMask(width: 1, height: 1, coverage: [255])
        let initial = CGSize(width: 1, height: 1)
        let larger = CGSize(width: 2, height: 1)
        var discardedRenders = 0
        sampler.submit("A", size: initial, threshold: 0.5, live: false) { mask }
        await sampler.worker?.value
        let first = try #require(sampler.field(for: "A", live: false))
        sampler.submit("A", size: larger, threshold: 0.5, live: false) {
            discardedRenders += 1
            return mask
        }
        let resize = sampler.worker
        #expect(sampler.field(for: "A", live: false) === first)
        #expect(sampler.field(for: "B", live: false) == nil)
        sampler.submit("B", size: initial, threshold: 0.5, live: false) { mask }
        #expect(sampler.field(for: "A", live: false) == nil)
        await resize?.value
        await sampler.worker?.value
        let replacement = try #require(sampler.field(for: "B", live: false))
        #expect(replacement !== first)

        sampler.submit("B", size: larger, threshold: 0.5, live: false) {
            discardedRenders += 1
            return mask
        }
        let pending = sampler.worker
        sampler.stop()
        await pending?.value
        #expect(sampler.field(for: "B", live: false) == nil)
        #expect(discardedRenders == 0)
    }

    @Test func discreteReplacementNeverUsesStaleInkAndStopCancelsPendingWork() async {
        let sampler = ContourSampler<String>()
        let mask = AlphaMask(width: 1, height: 1, coverage: [255])
        let size = CGSize(width: 1, height: 1)
        sampler.submit("original", size: size, threshold: 0.5, live: false) { mask }
        await sampler.worker?.value
        #expect(sampler.field(for: "original", live: false) != nil)
        #expect(sampler.field(for: "new", live: false) == nil)

        var rendered = false
        sampler.submit("new", size: size, threshold: 0.5, live: true) {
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
