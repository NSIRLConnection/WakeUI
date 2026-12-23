import SwiftUI
import Metal
import Testing
@testable import WakeUI

@MainActor
struct FlowFeedbackTests {
    @Test func adaptiveQualityReturnsToTheOriginalRateAndGrid() {
        let config = FluidConfiguration(framesPerSecond: 120, quality: .adaptive)
        let space = FlowSpace(size: CGSize(width: 1024, height: 512), direction: .right)
        #expect(config.resolved(constrained: false).framesPerSecond == 120)
        #expect(config.resolved(constrained: true).framesPerSecond == 30)
        #expect(space.grid(quality: config.resolved(constrained: true).quality) == SIMD2(320, 160))
        #expect(space.grid(quality: config.resolved(constrained: false).quality) == SIMD2(512, 256))
        #expect(FluidConfiguration(framesPerSecond: 10, quality: .reduced).resolvingQuality().framesPerSecond == 10)
        #expect(FluidConfiguration().resolved(constrained: true).framesPerSecond == 60)
        #expect(PowerMonitor.shouldReduce(lowPower: true, thermal: .nominal))
        #expect(PowerMonitor.shouldReduce(lowPower: false, thermal: .serious))
        #expect(PowerMonitor.shouldReduce(lowPower: false, thermal: .critical))
        #expect(!PowerMonitor.shouldReduce(lowPower: false, thermal: .fair))
    }

    @Test func driftEdgesSmoothingAndLifecycle() {
        let field = FluidField()
        let node = DriftNode()
        let size = CGSize(width: 100, height: 100)
        field.size = size
        #expect(field.unitPoint(CGPoint(x: 30, y: 80)) == UnitPoint(x: 0.3, y: 0.8))
        node.attach(to: field, at: .init(x: 0.99, y: 0.01), drag: 1, edges: .wrap)
        node.advance([100, -100], size: size, step: 0, now: 1)
        #expect(node.published == nil)
        node.advance([100, -100], size: size, step: 0.1, now: 2)
        #expect(node.position!.x < 0.1 && node.position!.y > 0.9)
        let last = node.published
        node.advance([20, 10], size: size, step: 0.01, now: 2.01)
        #expect(node.position != last && node.published == last)
        node.edges = .clamp
        node.advance([-200, 200], size: size, step: 0.1, now: 2.11)
        #expect(node.published == UnitPoint(x: 0, y: 1))
        node.move(to: UnitPoint(x: .nan, y: 0))
        #expect(node.position == .center)
        node.detach()
        #expect(field.nodes.isEmpty)
    }

    @Test func cancelledOrInvalidVelocityQueriesFinishWithoutADraw() async {
        let controller = FluidController()
        let invalid = await controller.velocity(at: .init(x: 3, y: 0))
        #expect(invalid == nil)
        let query = Task { await controller.velocity(at: .center) }
        await Task.yield()
        query.cancel()
        let result = await query.value
        #expect(result == nil && controller.queries.isEmpty)
    }

    @Test(arguments: [true, false])
    func frameTimesJoinExactlyOnce(gpuFirst: Bool) {
        var samples = [Double]()
        let timer = FrameTiming { presented, gpu in
            #expect(gpu == 0.003)
            samples.append(presented)
        }
        if gpuFirst { timer.completed(in: 0.003) } else { timer.presented(at: 10.0) }
        #expect(samples.isEmpty)
        if gpuFirst { timer.presented(at: 10.0) } else { timer.completed(in: 0.003) }
        timer.presented(at: 11.0)
        #expect(samples == [10])
        #expect(FrameObserver(step: .nan, action: { _ in }).fixedStep == nil)
        #expect(FrameObserver(step: 10, action: { _ in }).fixedStep == 0.05)
    }
}

extension MetalTests {
    @Test func samplerBoundsAndInvalidation() throws {
        let field = FluidField()
        let sampler = VelocitySampler()
        let device = makeEngine().pipelines.device
        #expect(sampler.prepare(device: device, field: field, controller: nil, step: 1) == nil)
        for _ in 0..<40 { DriftNode().attach(to: field, at: .center, drag: 1, edges: .wrap) }
        let buffers = (0..<4).compactMap { _ in sampler.prepare(device: device, field: field, controller: nil, step: 1) }
        #expect(buffers.count == 3)
        #expect(buffers.allSatisfy { $0.count == 32 })
        sampler.invalidate()
        for buffer in buffers {
            sampler.complete(buffer, success: true, size: CGSize(width: 160, height: 160), now: 1)
        }
        #expect(field.nodes.allSatisfy { $0.position == .center })
        let batch = try #require(sampler.prepare(device: device, field: field, controller: nil, step: 1))
        let moved = field.nodes[0]
        moved.move(to: .topLeading)
        sampler.complete(batch, success: true, size: CGSize(width: 160, height: 160), now: 2)
        #expect(moved.position == .topLeading)
    }

    @Test func driftCatchesUpOnlyForSamplesSkippedSinceTheLastMove() throws {
        let field = FluidField(), sampler = VelocitySampler()
        let device = makeEngine().pipelines.device
        let size = CGSize(width: 160, height: 160)
        let steady = DriftNode(), moved = DriftNode()
        for node in [steady, moved] { node.attach(to: field, at: .center, drag: 1, edges: .clamp) }
        func prepare() -> VelocitySampler.Batch? {
            sampler.prepare(device: device, field: field, controller: nil, step: 0.02)
        }
        let buffers = (0..<3).compactMap { _ in prepare() }
        try #require(buffers.count == 3)
        #expect(prepare() == nil)
        moved.move(to: .center)
        for batch in buffers {
            sampler.complete(batch, success: false, size: size, now: 0)
        }
        let next = try #require(prepare())
        let samples = next.buffer.contents().assumingMemoryBound(to: SIMD2<Float>.self)
        samples[0] = [80, 0]
        samples[1] = [80, 0]
        sampler.complete(next, success: true, size: size, now: 1)
        for (node, time) in [(steady, 0.04), (moved, 0.02)] {
            let expected = 0.5 + (1 - exp(-60 * time)) * time * 0.5
            let point = try #require(node.position)
            #expect(abs(point.x - expected) < 0.00001)
        }
        #expect(prepare()?.nodes.first?.step == 0.02)
    }

    @Test func velocityMatchesScreenDirectionAndStopsInsideSolids() async throws {
        let size = CGSize(width: 240, height: 160)
        let engine = makeEngine(), sampler = VelocitySampler()
        let controller = FluidController()
        let field = FluidField()
        let node = DriftNode()
        node.attach(to: field, at: .center, drag: 1, edges: .wrap)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                            width: 240, height: 160, mipmapped: false)
        desc.usage = .renderTarget
        let pass = MTLRenderPassDescriptor()
        let texture = try #require(engine.pipelines.device.makeTexture(descriptor: desc))
        pass.colorAttachments[0].texture = texture
        let body = try #require(FluidEffect.obstacle(.circle).resolve(
            id: UUID(), in: CGRect(x: 90, y: 50, width: 60, height: 60)))
        for direction in FluidConfiguration.Direction.allCases {
            for solid in [false, true] {
                node.move(to: .center)
                let query = Task { await controller.velocity(at: .center) }
                for _ in 0..<100 where controller.queries.isEmpty { await Task.yield() }
                let batch = try #require(sampler.prepare(device: engine.pipelines.device,
                                                        field: field, controller: controller, step: 0.02))
                try #require(batch.count == 2)
                let command = try #require(engine.pipelines.queue.makeCommandBuffer())
                let config = FluidConfiguration(speed: 100, turbulence: 0, direction: direction, quality: .reduced)
                _ = try engine.encode(into: command, pass: pass, size: size, configuration: config,
                                      elements: solid ? [body] : [], step: 0.02, samples: batch)
                let finished = await withCheckedContinuation { done in
                    command.addCompletedHandler { buffer in done.resume(returning: buffer.status == .completed) }
                    command.commit()
                }
                try #require(finished)
                sampler.complete(batch, success: true, size: size, now: 1)
                let answer = await query.value
                let vector = try #require(answer)
                let axis = FlowSpace(size: size, direction: direction).axis
                let speed: Float = solid ? 0 : 100
                #expect(abs(Float(vector.dx) - axis.x * speed) < 1.5)
                #expect(abs(Float(vector.dy) - axis.y * speed) < 1.5)
                #expect((node.position == .center) == solid)
            }
        }
    }
}

#if os(macOS)
@MainActor @Observable private final class DriftModel { var point: UnitPoint = .center }

extension BackdropTests {
    @Test func frameObserverStaysOnTheOuterContainer() async throws {
        let size = CGSize(width: 240, height: 160)
        let content = FluidContainer(isPaused: true) {
            FluidContainer(isPaused: true) { Color.clear }.frame(width: 100, height: 80)
            Image(systemName: "star").resizable().fluidRefraction(isPaused: true)
                .frame(width: 48, height: 48)
        }
        .onFluidFrame(simulationStep: 0.02) { _ in }
        .environment(\._accessibilityReduceMotion, false)
        let host = HostedSurface(content, size: size)
        defer { host.close() }
        try await host.waitUntil { host.surfaces.count == 3 }
        for view in host.surfaces {
            let owner = try #require(view.delegate as? FluidSurface.Coordinator)
            if view.bounds.size == size {
                #expect(owner.observer?.fixedStep == 0.02)
            } else {
                #expect(owner.observer == nil)
            }
        }
        #expect(host.surfaces.filter { $0.bounds.size == size }.count == 1)
    }

    @Test func offsetDrifterDrawsAtThePointItSamples() async throws {
        let size = CGSize(width: 240, height: 160)
        let content = FluidContainer(isPaused: true) {
            Circle().frame(width: 12, height: 12)
                // The emitter gives the test a resolved anchor for the center.
                .fluidEmitter()
                .fluidDrift(position: .constant(UnitPoint(x: 0.25, y: 0.75)))
                .frame(width: 100, height: 80)
                .offset(x: -15, y: 7)
        }
        let host = HostedSurface(content, size: size)
        defer { host.close() }
        try await host.waitUntil { host.coordinator?.elements.count == 1 }
        let anchor = try #require(host.coordinator?.elements.first)
        #expect(abs(anchor.frame.midX - size.width * 0.25) < 0.01)
        #expect(abs(anchor.frame.midY - size.height * 0.75) < 0.01)
    }

    private struct Drifter: View {
        @Binding var point: UnitPoint
        let visible: Bool

        var body: some View {
            FluidContainer(isPaused: true) {
                if visible {
                    Circle().frame(width: 16, height: 16).fluidDrift(position: $point)
                }
            }
        }
    }

    @Test func runningSurfaceReportsPresentationMovesAndPausesADrifter() async throws {
        @Bindable var model = DriftModel()
        var frames: [FluidFrameMetrics] = []
        let size = CGSize(width: 240, height: 160)
        func content(paused: Bool) -> some View {
            FluidContainer(configuration: .init(speed: 80, turbulence: 0), isPaused: paused) {
                Circle().frame(width: 12, height: 12).fluidDrift(position: $model.point, edges: .clamp)
            }
            .onFluidFrame(simulationStep: 1.0 / 60) { frames.append($0) }
            .environment(\.scenePhase, .active)
            .environment(\._accessibilityReduceMotion, false)
        }
        let host = HostedSurface(content(paused: false), size: size)
        defer { host.close() }
        try await host.waitUntil { host.surface != nil }
        let view = try #require(host.surface)
        // Allow the window server to present real drawables without taking focus.
        view.window?.orderBack(nil)
        // AppKit can stop the automatic display link behind another window.
        // Ask for frames directly, while allowing GPU completions to reach
        // the main actor between draws.
        for _ in 0..<60 {
            if frames.count >= 8 && model.point.x > 0.5 &&
                frames.contains(where: { $0.isPresented && $0.frameDuration > 0 }) { break }
            view.draw()
            try await Task.sleep(for: .milliseconds(16))
        }
        #expect(frames.count >= 8)
        #expect(model.point.x > 0.5)
        // The first few frames or an occluded window can have no presentation time.
        #expect(frames.contains { $0.frameDuration > 0 })
        if view.window?.occlusionState.contains(.visible) == true {
            #expect(frames.contains { $0.isPresented && $0.frameDuration > 0 })
        }
        #expect(frames.allSatisfy { $0.gridWidth == 156 && $0.gridHeight == 104 })
        host.update(content(paused: true))
        try await host.waitUntil { view.isPaused }
        let node = try #require(host.coordinator?.field?.nodes.first)
        let stopped = node.position
        try await Task.sleep(for: .milliseconds(100))
        #expect(node.position == stopped)
    }

    @Test func drifterPublishesWithoutResettingAndAcceptsExternalMoves() async throws {
        @Bindable var model = DriftModel()
        let size = CGSize(width: 160, height: 160)
        let host = HostedSurface(Drifter(point: $model.point, visible: true), size: size)
        defer { host.close() }
        try await host.waitUntil { host.coordinator?.field?.nodes.count == 1 }
        let field = try #require(host.coordinator?.field)
        let node = try #require(field.nodes.first)
        let revision = node.revision
        // Drive the node directly so that display timing can't affect the test.
        node.advance([80, 0], size: size, step: 0.02, now: 1)
        try await host.waitUntil { model.point.x > 0.5 }
        #expect(node.revision == revision)
        #expect(model.point == node.position)
        let destination = UnitPoint(x: 0.15, y: 0.75)
        model.point = destination
        try await host.waitUntil { node.position == destination }
        #expect(node.revision == revision + 1)
        host.update(Drifter(point: $model.point, visible: false))
        try await host.waitUntil { field.nodes.isEmpty }
        #expect(node.field == nil)
    }

    private struct TriggerExample: View {
        let count: Int
        var body: some View {
            FluidContainer(isPaused: true) {
                Circle().frame(width: 30, height: 30)
                    .fluidPulse(.repel, trigger: count, strength: 2, radius: 36)
                    .position(x: 40, y: 120)
                if count > 0 { Text("Done").transition(.fluidReveal) }
            }
        }
    }

    @Test func declarativePulseUsesTheLocalViewCenterAndSkipsInitialValue() async throws {
        let host = HostedSurface(TriggerExample(count: 0), size: CGSize(width: 160, height: 160))
        defer { host.close() }
        try await host.waitUntil { host.coordinator?.controller != nil }
        let controller = try #require(host.coordinator?.controller)
        #expect(controller.sample(at: CACurrentMediaTime()).pulses.isEmpty)
        host.update(TriggerExample(count: 1))
        try await host.waitUntil { !controller.sample(at: CACurrentMediaTime(), lookback: 1).pulses.isEmpty }
        let sample = controller.sample(at: CACurrentMediaTime(), lookback: 1)
        let pulse = try #require(sample.pulses.first)
        #expect(pulse.point == SIMD2<Float>(0.25, 0.75))
        #expect(pulse.mode == .repel && pulse.strength == 2 && pulse.radius == 36)
    }
}
#endif
