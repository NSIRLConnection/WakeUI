import MetalKit
import SwiftUI
import os

#if os(macOS)
typealias PlatformSurface = NSViewRepresentable
#else
typealias PlatformSurface = UIViewRepresentable
#endif

struct FluidSurface: PlatformSurface {
    let configuration: FluidConfiguration
    let isPaused: Bool
    let controller: FluidController
    let elements: [FluidElement]
    let backdrop: FlowBackdrop?

    private static let log = Logger(subsystem: "WakeUI", category: "Renderer")

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        var engine: FluidEngine?
        var backdrop: FlowBackdrop?
        var controller: FluidController?
        var configuration = FluidConfiguration()
        var elements: [FluidElement] = []
        var lastTime: CFTimeInterval?

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            lastTime = nil
            if view.isPaused { requestFrame(view) }
        }

        func requestFrame(_ view: MTKView) {
            #if os(macOS)
            view.needsDisplay = true
            #else
            view.setNeedsDisplay()
            #endif
        }

        func draw(in view: MTKView) {
            guard let engine, view.bounds.width > 0, view.bounds.height > 0,
                  let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let command = engine.pipelines.queue.makeCommandBuffer() else { return }
            let now = CACurrentMediaTime()
            let step = view.isPaused ? 0 : Float(now - (lastTime ?? now))
            lastTime = now
            do {
                try engine.encode(into: command, pass: pass, size: view.bounds.size,
                                  configuration: configuration, elements: elements, step: step,
                                  input: controller?.sample(at: now) ?? .init(), backdrop: backdrop)
                command.present(drawable)
                command.commit()
            } catch {
                Self.reportFailure(error)
                view.isPaused = true
                self.engine = nil
            }
        }

        static func reportFailure(_ error: Error) {
            FluidSurface.log.error("Unable to render WakeUI: \(String(describing: error), privacy: .public)")
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func makeSurface(_ coordinator: Coordinator) -> MTKView {
        do {
            coordinator.engine = try FluidEngine()
        } catch {
            Coordinator.reportFailure(error)
        }
        let view = MTKView(frame: .zero, device: coordinator.engine?.pipelines.device)
        view.colorPixelFormat = .bgra8Unorm
        #if os(macOS)
        view.layer?.isOpaque = backdrop?.standalone != true
        #else
        view.isOpaque = backdrop?.standalone != true
        if !view.isOpaque { view.backgroundColor = .clear }
        #endif
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.delegate = coordinator
        view.isPaused = true
        return view
    }

    private func update(_ view: MTKView, _ coordinator: Coordinator) {
        guard coordinator.engine != nil else { return }
        let pause = isPaused
        coordinator.controller = controller
        let changed = configuration != coordinator.configuration || elements != coordinator.elements
            || coordinator.backdrop?.texture !== backdrop?.texture
            || coordinator.backdrop?.optics != backdrop?.optics
        coordinator.backdrop = backdrop
        coordinator.configuration = configuration
        coordinator.elements = elements
        view.preferredFramesPerSecond = min(120, max(1, configuration.framesPerSecond))
        let modeChanged = view.isPaused != pause || view.enableSetNeedsDisplay != pause
        if modeChanged {
            coordinator.lastTime = nil
            view.isPaused = pause
            view.enableSetNeedsDisplay = pause
        }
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
