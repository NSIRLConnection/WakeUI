#if os(macOS)
import MetalKit
import SwiftUI
import Testing
@testable import WakeUI

/// A hidden AppKit window drives normal SwiftUI appearance and layout updates.
@MainActor
struct HostedSurface<Content: View> {
    private let host: NSHostingView<Content>
    private let window: NSWindow

    init(_ content: Content, size: CGSize) {
        host = NSHostingView(rootView: content)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    func update(_ content: Content) {
        host.rootView = content
        host.layoutSubtreeIfNeeded()
    }

    var surface: MTKView? {
        func find(in view: NSView) -> MTKView? {
            if let metalView = view as? MTKView { return metalView }
            for child in view.subviews {
                if let metalView = find(in: child) { return metalView }
            }
            return nil
        }
        return find(in: host)
    }

    var coordinator: FluidSurface.Coordinator? { surface?.delegate as? FluidSurface.Coordinator }

    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && .now < deadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}

@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct BackdropTests {
    private struct Photo: View {
        let standalone: Bool
        let width: CGFloat
        let progress: Double

        var body: some View {
            let image = Image(systemName: "paperplane.fill")
            Group {
                if standalone {
                    image.resizable().fluidRefraction(isPaused: true)
                } else {
                    FluidContainer(isPaused: true) { Color.clear }.fluidBackdrop(image)
                }
            }
            .frame(width: width, height: 120)
            .fluidReveal(progress: progress)
            .frame(width: 360, height: 160)
            .environment(\.displayScale, 1)
            // Reduce Motion deliberately replaces standalone refraction with
            // a static image. Exercise the Metal surface on every test host.
            .environment(\._accessibilityReduceMotion, false)
        }
    }

    private final class RedrawView: MTKView {
        var requested = false
        override var needsDisplay: Bool {
            get { super.needsDisplay }
            set {
                if newValue { requested = true }
                super.needsDisplay = newValue
            }
        }
    }

    @Test func supersededContourFailureStillRefreshesAPausedSurface() async throws {
        let pipelines = try await PipelineCache.shared.load()
        let surface = RedrawView(frame: .zero, device: pipelines.device)
        surface.isPaused = true
        surface.enableSetNeedsDisplay = true
        let coordinator = FluidSurface.Coordinator()
        let engine = FluidEngine(pipelines: pipelines)
        coordinator.surface = surface
        coordinator.engine = engine
        surface.requested = false
        coordinator.completedPausedFrame(.redraw, failed: true, superseded: true)
        await coordinator.retry?.value
        #expect(surface.requested)
        #expect(coordinator.engine === engine)
    }

    @Test(arguments: [true, false])
    func pausedRetryRequestsRedrawAndBoundsRepeatedFailures(reactivate: Bool) async throws {
        let pipelines = try await PipelineCache.shared.load()
        let surface = RedrawView(frame: .zero, device: pipelines.device)
        surface.isPaused = true
        surface.enableSetNeedsDisplay = true
        let coordinator = FluidSurface.Coordinator()
        coordinator.surface = surface
        let initial = FluidEngine(pipelines: pipelines)
        coordinator.engine = initial
        surface.requested = false
        coordinator.retryFrame(rebuild: false)
        await coordinator.retry?.value
        #expect(surface.requested)
        #expect(coordinator.engine === initial)
        surface.requested = false
        coordinator.retryFrame(rebuild: true)
        await coordinator.retry?.value
        #expect(surface.requested)
        #expect(coordinator.engine !== initial && coordinator.engine != nil)
        coordinator.retryFrame(rebuild: true)
        #expect(coordinator.suspended)
        surface.requested = false
        if reactivate {
            coordinator.updateScene(.background, in: surface)
            #expect(coordinator.suspended)
            coordinator.updateScene(.active, in: surface)
        } else {
            coordinator.mtkView(surface, drawableSizeWillChange: CGSize(width: 240, height: 120))
        }
        #expect(!coordinator.suspended && surface.requested && surface.isPaused)
    }

    @Test(arguments: [1, 3])
    func mountedLayerRecoversFromCompilationFailure(failures: Int) async throws {
        let pipelines = try await PipelineCache.shared.load()
        let builder = PipelineBuilder(pipelines, failures: failures)
        let cache = PipelineCache { try builder.build() }
        let size = CGSize(width: 160, height: 160)
        let layer = FluidLayer(configuration: .init(), isPaused: true, controller: FluidController(),
                               elements: [], size: size, picture: nil, cache: cache)
        let host = HostedSurface(layer, size: size)
        defer { host.close() }
        if failures == 3 {
            // Exhaust local retries, then simulate a successful later container.
            try await host.waitUntil { builder.attempts == 3 }
            try await Task.sleep(for: .milliseconds(40))
            #expect(host.surface == nil)
            _ = try await cache.load()
        }
        try await host.waitUntil { host.surface != nil }
        #expect(builder.attempts == failures + 1)
    }

    @Test(arguments: [true, false])
    func revealAndResizeKeepTheSurfaceMounted(standalone: Bool) async throws {
        let host = HostedSurface(Photo(standalone: standalone, width: 160, progress: 0.5),
                                 size: CGSize(width: 360, height: 160))
        defer { host.close() }

        func waitForTexture(width: Int) async throws -> MTLTexture {
            try await host.waitUntil { host.coordinator?.backdrop?.texture.width == width }
            let image = try #require(host.coordinator?.backdrop?.texture)
            #expect(image.height == 120)
            return image
        }

        let first = try await waitForTexture(width: 160)
        let mounted = try #require(host.surface)
        #expect(mounted.colorspace?.name == CGColorSpace.sRGB)
        // Cross the reveal endpoint, then deliver a burst of distinct layouts.
        for width in stride(from: 160, through: 280, by: 4) {
            let prior = try #require(host.coordinator?.backdrop?.texture)
            let start = ContinuousClock.now
            host.update(Photo(standalone: standalone, width: CGFloat(width), progress: 1))
            #expect(host.surface === mounted)
            #expect(mounted.bounds.width == CGFloat(width))
            try await Task.sleep(for: .milliseconds(8))
            if ContinuousClock.now - start < .milliseconds(100) {
                #expect(host.coordinator?.backdrop?.texture === prior)
            }
        }
        let final = try await waitForTexture(width: 280)
        #expect(final !== first)
        #expect(host.surface === mounted)
    }
}
#endif
