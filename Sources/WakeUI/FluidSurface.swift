import MetalKit
import SwiftUI
import os

#if os(macOS)
typealias PlatformSurface = NSViewRepresentable
#else
typealias PlatformSurface = UIViewRepresentable
#endif

struct FluidSurface: PlatformSurface {
    let pipelines: FlowPipelines
    let configuration: FluidConfiguration
    let isPaused: Bool
    let controller: FluidController
    let elements: [FluidElement]
    let backdrop: FlowBackdrop?

    @Environment(\.scenePhase) private var scene
    @Environment(\.fluidField) private var field
    let observer: FrameObserver?
    private static let log = Logger(subsystem: "WakeUI", category: "Renderer")

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        var engine: FluidEngine?
        var backdrop: FlowBackdrop?
        var controller: FluidController?
        var field: FluidField?
        var observer: FrameObserver?
        let sampler = VelocitySampler()
        private var previousFrame: (time: TimeInterval, presented: Bool)?
        private var lastReported: UInt64 = 0
        var configuration = FluidConfiguration()
        var elements: [FluidElement] = []
        var lastTime: CFTimeInterval?
        weak var surface: MTKView?
        private var phase: ScenePhase?
        private var serial: UInt64 = 0
        private var retries = 0
        private(set) var retry: Task<Void, Never>?
        private(set) var suspended = false
        private var displayedInput = FluidInput()
        private var wasPaused = false
        private var observedTiltStops: UInt64 = 0
        private var resumeWind: (start: CFTimeInterval, wind: SIMD2<Float>)?

        func pauseInput() {
            sampler.invalidate()
            previousFrame = nil
            wasPaused = true
            resumeWind = nil
        }

        func input(at time: CFTimeInterval, paused: Bool, step: Float = 0) -> FluidInput {
            if paused {
                pauseInput()
                return displayedInput
            }
            let elapsed = wasPaused ? 0 : FlowFrame.elapsed(step, fps: configuration.framesPerSecond)
            // A retained tab can lose its tilt relay without pausing the
            // surface. Ease from the last visible wind while Core Motion starts.
            let stops = controller?.tiltStops ?? 0
            if (wasPaused || stops != observedTiltStops) && displayedInput.wind != .zero {
                resumeWind = (time, displayedInput.wind)
            }
            observedTiltStops = stops
            wasPaused = false
            let lookback = elapsed > FlowFrame.maximumStep ? elapsed : 0
            var sample = controller?.sample(at: time, lookback: lookback) ?? .init()
            if let ramp = resumeWind {
                let t = Float(max(0, (time - ramp.start) / 0.3))
                if t < 1 {
                    sample.wind = ramp.wind + (sample.wind - ramp.wind) * (t * t * (3 - 2 * t))
                } else {
                    resumeWind = nil
                }
            }
            displayedInput = sample
            return sample
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            sampler.invalidate()
            refresh(view)
        }

        func updateScene(_ scene: ScenePhase, in view: MTKView) {
            let previous = phase
            phase = scene
            if previous != nil, previous != .active, scene == .active { refresh(view) }
        }

        private func refresh(_ view: MTKView) {
            // Suspension forces isPaused even for a continuous surface.
            // enableSetNeedsDisplay still reflects the requested drawing mode.
            if suspended {
                restartIfNeeded()
                view.isPaused = view.enableSetNeedsDisplay
            }
            if view.isPaused { requestFrame(view) }
        }

        func requestFrame(_ view: MTKView) {
            #if os(macOS)
            view.needsDisplay = true
            #else
            view.setNeedsDisplay()
            #endif
        }

        // A fresh SwiftUI update can restart a surface after bounded retries.
        func restartIfNeeded() {
            if suspended {
                suspended = false
                retries = 0
                lastTime = nil
            }
        }

        func retryFrame(rebuild: Bool) {
            guard let view = surface, let engine else { return }
            lastTime = nil
            // Encoded work may have advanced CPU state without writing its GPU
            // resources. The next frame must start with a consistent pair.
            if rebuild {
                sampler.invalidate()
                self.engine = FluidEngine(pipelines: engine.pipelines)
            }
            guard retry == nil, !suspended else { return }
            guard retries < 2 else {
                suspended = true
                view.isPaused = true
                return
            }
            retries += 1
            let delay = retries * 100
            retry = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self else { return }
                self.retry = nil
                if let surface, surface.isPaused { requestFrame(surface) }
            }
        }

        func completedPausedFrame(_ submission: FluidEngine.Submission, failed: Bool, superseded: Bool = false) {
            if superseded {
                // A newer frame can reuse a contour solved by an older one.
                // If that solve failed, a paused view needs a fresh draw after
                // the cache evicts it. Running surfaces redraw automatically.
                guard failed, submission == .simulation || surface?.isPaused == true else { return }
            }
            if failed {
                Self.reportFailure(FlowError.gpuFailure)
                retryFrame(rebuild: submission == .simulation)
            } else {
                retries = 0
            }
        }

        private func measure(_ observer: FrameObserver, command: MTLCommandBuffer,
                             drawable: CAMetalDrawable, size: CGSize, now: Double) {
            let grid = FlowSpace(size: size, direction: configuration.direction).grid(quality: configuration.quality)
            let width = drawable.texture.width, height = drawable.texture.height
            let count = min(FlowFrame.maximumBodies, elements.count)
            let timing = FrameTiming { [weak self, configuration, serial] time, gpu in
                guard let self, self.observer != nil, serial > self.lastReported else { return }
                self.lastReported = serial
                let presented = time > 0 && time.isFinite
                let timestamp = presented ? time : now
                let previous = self.previousFrame
                let duration = previous?.presented == presented ? max(0, timestamp - (previous?.time ?? timestamp)) : 0
                self.previousFrame = (timestamp, presented)
                observer.action(FluidFrameMetrics(
                    style: configuration.style, timestamp: timestamp, isPresented: presented,
                    frameDuration: duration, gpuDuration: gpu, gridWidth: grid.x, gridHeight: grid.y,
                    drawableWidth: width, drawableHeight: height, elementCount: count,
                    framesPerSecond: min(120, max(1, configuration.framesPerSecond))
                ))
            }
            timing.observe(command, drawable: drawable)
        }

        func draw(in view: MTKView) {
            guard let engine, phase != .background, retry == nil, !suspended,
                  view.bounds.width > 0, view.bounds.height > 0 else { return }
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let command = engine.pipelines.queue.makeCommandBuffer() else {
                if view.isPaused, view.window != nil { retryFrame(rebuild: false) }
                return
            }
            serial &+= 1
            let now = CACurrentMediaTime()
            let step = view.isPaused ? 0 : (observer?.fixedStep ?? Float(now - (lastTime ?? now)))
            let size = view.bounds.size
            let samples = view.isPaused || backdrop?.standalone == true ? nil
                : sampler.prepare(device: engine.pipelines.device, field: field, controller: controller,
                                  step: FlowFrame.elapsed(step, fps: configuration.framesPerSecond))
            lastTime = now
            do {
                let submission = try engine.encode(
                    into: command, pass: pass, size: view.bounds.size,
                    configuration: configuration, elements: elements, step: step,
                    input: input(at: now, paused: view.isPaused, step: step), backdrop: backdrop, samples: samples
                )
                // A paused view won't get another draw automatically. Watch
                // just these submissions.
                if view.isPaused {
                    command.addCompletedHandler { [weak self, serial, engine] buffer in
                        let failed = buffer.status == .error
                        Task { @MainActor in
                            // Only recover the engine that submitted this frame.
                            guard let self, self.engine === engine else { return }
                            self.completedPausedFrame(submission, failed: failed, superseded: self.serial != serial)
                        }
                    }
                } else {
                    retries = 0
                    if let samples {
                        command.addCompletedHandler { @Sendable [sampler] buffer in
                            let success = buffer.status == .completed
                            Task { @MainActor in
                                sampler.complete(samples, success: success, size: size, now: now)
                            }
                        }
                    }
                    if let observer { measure(observer, command: command, drawable: drawable, size: size, now: now) }
                }
                command.present(drawable)
                command.commit()
            } catch {
                if let samples { sampler.complete(samples, success: false, size: size, now: now) }
                Self.reportFailure(error)
                retryFrame(rebuild: true)
            }
        }

        static func reportFailure(_ error: Error) {
            FluidSurface.log.error("Unable to render WakeUI: \(String(describing: error), privacy: .public)")
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    #if os(macOS)
    static func dismantleNSView(_ view: MTKView, coordinator: Coordinator) {
        coordinator.sampler.invalidate()
        view.delegate = nil
    }
    #else
    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        coordinator.sampler.invalidate()
        view.delegate = nil
    }
    #endif

    private func makeSurface(_ coordinator: Coordinator) -> MTKView {
        coordinator.engine = FluidEngine(pipelines: pipelines)
        let view = MTKView(frame: .zero, device: pipelines.device)
        view.colorPixelFormat = .bgra8Unorm
        #if os(macOS)
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.layer?.isOpaque = backdrop?.standalone != true
        #else
        view.isOpaque = backdrop?.standalone != true
        if !view.isOpaque { view.backgroundColor = .clear }
        #endif
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        coordinator.surface = view
        view.delegate = coordinator
        view.isPaused = true
        return view
    }

    private func update(_ view: MTKView, _ coordinator: Coordinator) {
        guard coordinator.engine != nil else { return }
        let pause = isPaused
        if coordinator.field !== field || coordinator.controller !== controller ||
            coordinator.configuration.direction != configuration.direction {
            coordinator.sampler.invalidate()
        }
        coordinator.field = field
        coordinator.observer = observer
        coordinator.controller = controller
        let changed = configuration != coordinator.configuration || elements != coordinator.elements
            || coordinator.backdrop?.texture !== backdrop?.texture
            || coordinator.backdrop?.optics != backdrop?.optics
        coordinator.backdrop = backdrop
        coordinator.configuration = configuration
        coordinator.elements = elements
        view.preferredFramesPerSecond = min(120, max(1, configuration.framesPerSecond))
        let modeChanged = view.isPaused != pause || view.enableSetNeedsDisplay != pause
        if changed || modeChanged { coordinator.restartIfNeeded() }
        if modeChanged {
            coordinator.lastTime = nil
            if pause { coordinator.pauseInput() }
            view.isPaused = pause
            view.enableSetNeedsDisplay = pause
        }
        coordinator.updateScene(scene, in: view)
        if pause && (changed || modeChanged) { coordinator.requestFrame(view) }
    }

    #if os(macOS)
    func makeNSView(context: Context) -> MTKView { makeSurface(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
    #else
    func makeUIView(context: Context) -> MTKView { makeSurface(context.coordinator) }
    func updateUIView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
    #endif
}
