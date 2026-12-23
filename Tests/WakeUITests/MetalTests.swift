import Foundation
import MetalKit
import SwiftUI
import os
import Testing
@testable import WakeUI

/// Fail the first build without depending on an actual Metal outage.
final class PipelineBuilder: Sendable {
    private let count = OSAllocatedUnfairLock(initialState: 0)
    private let result: FlowPipelines
    private let failures: Int
    var attempts: Int { count.withLock { $0 } }

    init(_ result: FlowPipelines, failures: Int = 1) {
        self.result = result
        self.failures = failures
    }

    func build() throws -> FlowPipelines {
        #expect(!Thread.isMainThread)
        let attempt = count.withLock { $0 += 1; return $0 }
        guard attempt > failures else { throw FlowError.missingShader }
        return result
    }
}

/// Exercise the bundled shaders and the same render pass as the onscreen view.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct MetalTests {
    let size = 160
    private let pipelines: FlowPipelines

    init() async throws {
        pipelines = try await PipelineCache.shared.load()
    }

    private func makeEngine() -> FluidEngine { FluidEngine(pipelines: pipelines) }

    private func draw(_ engine: FluidEngine, _ elements: [FluidElement],
                      step: Float = 0, direction: FluidConfiguration.Direction = .right,
                      style: FluidStyle = .filaments, input: FluidInput = .init(),
                      backdrop: FlowBackdrop? = nil, width: Int? = nil, fps: Int = 60,
                      speed: Double = 125, report: ((FluidEngine.Submission) -> Void)? = nil) throws -> [UInt32] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false
        )
        descriptor.usage = .renderTarget
        // Use the device default for CPU-visible textures. Intel Macs may
        // require managed storage, including when testing on a discrete GPU.
        let target = try #require(engine.pipelines.device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store
        let command = try #require(engine.pipelines.queue.makeCommandBuffer())
        let submission = try engine.encode(
            into: command, pass: pass, size: CGSize(width: width ?? size, height: size),
            configuration: .init(speed: speed, direction: direction, framesPerSecond: fps, style: style),
            elements: elements, step: step, input: input, backdrop: backdrop
        )
        #if os(macOS) && arch(x86_64)
        if target.storageMode == .managed {
            let blit = try #require(command.makeBlitCommandEncoder())
            blit.synchronize(resource: target)
            blit.endEncoding()
        }
        #endif
        command.commit()
        command.waitUntilCompleted()
        try #require(command.status == .completed, "GPU error: \(String(describing: command.error))")
        var pixels = [UInt32](repeating: 0, count: size * size)
        pixels.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: size * 4,
                            from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        report?(submission)
        return pixels
    }

    private func differences(_ a: [UInt32], _ b: [UInt32]) -> Int {
        zip(a, b).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
    }

    @Test func pipelineCompilationRetriesAndSharesSuccess() async throws {
        let existing = pipelines
        let builder = PipelineBuilder(existing)
        let cache = PipelineCache { try builder.build() }
        do {
            _ = try await cache.load()
            Issue.record("A failed build must reach the caller")
        } catch FlowError.missingShader {}
        #expect(cache.ready == nil)
        let retry = try await cache.load()
        let reused = try await cache.load()
        #expect(retry === existing && reused === existing)
        #expect(builder.attempts == 2)
    }

    @Test func pausedSurfaceFreezesWindAndExpiringPulsesThenResamplesOnResume() throws {
        let coordinator = FluidSurface.Coordinator()
        let controller = FluidController()
        coordinator.controller = controller
        let engine = makeEngine()
        controller.setWind(CGVector(dx: 0, dy: 60), source: .tilt)
        controller.enqueue(at: .center, mode: .vortex, strength: 1, radius: 42, velocity: .zero, now: 1)
        let running = try draw(engine, [], input: coordinator.input(at: 1.1, paused: false))
        controller.setWind(.zero, source: .tilt)
        let frozen = try draw(engine, [], input: coordinator.input(at: 2, paused: true))
        #expect(differences(running, frozen) == 0)
        let resumed = try draw(engine, [], input: coordinator.input(at: 2.1, paused: false))
        #expect(differences(resumed, running) > 100)
        let steeringOnly = try draw(makeEngine(), [], input: .init(wind: [0, 60]))
        #expect(differences(resumed, steeringOnly) == 0)
        let coast = coordinator.input(at: 2.25, paused: false)
        #expect(abs(coast.wind.y - 30) < 0.001)
        let settled = coordinator.input(at: 2.41, paused: false)
        #expect(settled.wind == .zero && settled.pulses.isEmpty)
    }

    @Test func stoppingAnIdleTiltRelayDoesNotDelaySharedScroll() {
        let coordinator = FluidSurface.Coordinator()
        let controller = FluidController()
        coordinator.controller = controller
        let tiltOnly = InputRelay()
        tiltOnly.configure(controller, .init(tilt: 1))
        controller.setWind(CGVector(dx: 0, dy: 60), source: .scroll)
        _ = coordinator.input(at: 1, paused: false)
        // A macOS view without a pointer monitor can stop on every update.
        tiltOnly.stop()
        controller.setWind(CGVector(dx: 0, dy: 25), source: .scroll)
        let latest = coordinator.input(at: 1.02, paused: false, step: 0.02)
        #expect(latest.wind.y == 25)
    }

    @Test(arguments: [0.02, 2.0])
    func tiltAfterATabSwitchBlendsFromTheLastVisibleWind(gap: Float) {
        let coordinator = FluidSurface.Coordinator()
        let controller = FluidController()
        coordinator.controller = controller
        let relay = InputRelay()
        relay.configure(controller, .init(tilt: 1))
        relay.tilt(CGVector(dx: 0, dy: 1))
        _ = coordinator.input(at: 0, paused: false)
        // A missed frame with a live relay must still use fresh input.
        relay.tilt(CGVector(dx: 0, dy: 0.5))
        let visible = coordinator.input(at: 1, paused: false, step: 1)
        #expect(visible.wind.y == 90)
        relay.stop()
        let returned = coordinator.input(at: 1 + Double(gap), paused: false, step: gap)
        #expect(returned.wind == visible.wind)
        let midway = coordinator.input(at: 1.15 + Double(gap), paused: false, step: 0.15)
        #expect(abs(midway.wind.y - visible.wind.y / 2) < 0.001)
        let settled = coordinator.input(at: 1.31 + Double(gap), paused: false, step: 0.16)
        #expect(settled.wind == .zero)
    }

    @Test(arguments: [FluidStyle.ink, .particles])
    func failedPausedRedrawRetainsSimulation(style: FluidStyle) async throws {
        let coordinator = FluidSurface.Coordinator()
        let surface = MTKView(frame: .zero, device: pipelines.device)
        surface.isPaused = true
        surface.enableSetNeedsDisplay = true
        coordinator.surface = surface
        let engine = makeEngine()
        coordinator.engine = engine
        let emitter = try #require(FluidEffect.emitter(3).resolve(
            id: UUID(), in: CGRect(x: 36, y: 58, width: 44, height: 44)))
        for _ in 0..<6 {
            _ = try draw(engine, [emitter], step: 0.04, style: style) { #expect($0 == .simulation) }
        }
        let before = try draw(engine, [], style: style)
        // Inject failure at the same boundary as the Metal completion handler.
        _ = try draw(engine, [], style: style, width: 234) { submission in
            #expect(submission == .redraw)
            coordinator.completedPausedFrame(submission, failed: true)
        }
        await coordinator.retry?.value
        let preserved = try #require(coordinator.engine)
        #expect(preserved === engine)
        #expect(try differences(before, draw(preserved, [], style: style)) == 0)
        // Resetting the flow direction writes new history even while paused.
        _ = try draw(preserved, [], direction: .up, style: style) { submission in
            #expect(submission == .simulation)
            coordinator.completedPausedFrame(submission, failed: true)
        }
        #expect(coordinator.engine !== preserved)
        await coordinator.retry?.value
    }

    @Test func zeroSpeedAndTiltRestartRespectTheDisplayedSlope() throws {
        let coordinator = FluidSurface.Coordinator()
        let controller = FluidController()
        coordinator.controller = controller
        let relay = InputRelay()
        relay.configure(controller, .init(tilt: 1))
        relay.tilt(CGVector(dx: 0, dy: 1))
        let engine = makeEngine()
        let first = try draw(engine, [], step: 0.04, input: coordinator.input(at: 1, paused: false))
        relay.stop()
        let still = try draw(engine, [], input: coordinator.input(at: 2, paused: true), speed: 0)
        let beforeSensor = try draw(engine, [], input: coordinator.input(at: 3, paused: false))
        relay.tilt(CGVector(dx: 0, dy: 1))
        let afterSensor = try draw(engine, [], input: coordinator.input(at: 3.03, paused: false))
        #expect(differences(first, still) == 0)
        #expect(differences(first, beforeSensor) == 0)
        #expect(differences(first, afterSensor) == 0)
    }

    @Test(arguments: [false, true])
    func movingObstacleGlowSurvivesPausedRedraws(contour: Bool) throws {
        let field = try #require(ContourField(mask: .init(width: 32, height: 32,
                                                         coverage: .init(repeating: 255, count: 1024))))
        let effect: FluidEffect = contour ? .contour(field) : .obstacle(.circle)
        let id = UUID()
        func obstacle(_ y: CGFloat) throws -> FluidElement {
            try #require(effect.resolve(id: id, in: CGRect(x: 40, y: y, width: 40, height: 40)))
        }
        let engine = makeEngine(), reference = makeEngine()
        let moving = try obstacle(60)
        for current in [engine, reference] {
            _ = try draw(current, [obstacle(50)], step: 0.02)
        }
        let before = try draw(engine, [moving], step: 0.02)
        _ = try draw(reference, [moving], step: 0.02)
        #expect(try differences(before, draw(engine, [moving])) == 0)
        _ = try draw(engine, [obstacle(85)], width: 234)
        #expect(try differences(before, draw(engine, [moving])) == 0)
        let resumed = try draw(engine, [moving], step: 0.02)
        #expect(try differences(resumed, draw(reference, [moving], step: 0.02)) == 0)
    }

    @Test(arguments: [0.0, 12.0, 40.0])
    func gentleMotionDoesNotEraseTap(speed: Double) throws {
        let controller = FluidController()
        controller.enqueue(at: .center, mode: .stir, strength: 1, radius: 42, velocity: .zero, now: 1, isTap: true)
        let point = UnitPoint(x: 0.5 + speed * 0.01 / 160, y: 0.5)
        controller.enqueue(at: point, mode: .stir, strength: 1, radius: 42,
                           velocity: .init(dx: speed, dy: 0), now: 1.01)
        let sample = controller.sample(at: 1.01)
        #expect(sample.pulses.map(\.isTap) == [true, false])
        let combined = try draw(makeEngine(), [], input: sample)
        let drag = try draw(makeEngine(), [], input: .init(pulses: sample.pulses.filter { !$0.isTap }))
        #expect(differences(combined, drag) > 100)
    }

    @Test(arguments: [1, 5])
    func pulseIsAppliedOnlyDuringItsLifetime(fps: Int) throws {
        let controller = FluidController()
        let coordinator = FluidSurface.Coordinator()
        coordinator.controller = controller
        coordinator.configuration.framesPerSecond = fps
        controller.enqueue(at: .center, mode: .inject, strength: 1, radius: 30, velocity: .zero, now: 0.19)
        let single = makeEngine(), reference = makeEngine(), clear = makeEngine()
        for engine in [single, reference, clear] { _ = try draw(engine, [], style: .ink) }
        let dt = 1 / Float(fps)
        var rapid: [UInt32] = []
        for i in 1...(20 / fps) {
            let sample = controller.sample(at: Double(i) / 20)
            rapid = try draw(reference, [], step: 0.05, style: .ink, input: sample, fps: 20)
        }
        // A second reader has already sampled and may have seen the pulse expire.
        let sample = coordinator.input(at: 1 / Double(fps), paused: false, step: dt)
        let slow = try draw(single, [], step: dt, style: .ink, input: sample, fps: fps)
        let empty = try draw(clear, [], step: dt, style: .ink, fps: fps)
        #expect(differences(slow, empty) > 100)
        #expect(differences(slow, rapid) < 10)
        let still = try draw(single, [], style: .ink, input: coordinator.input(at: 2, paused: true))
        #expect(differences(slow, still) == 0)
    }

    @Test func pausingDoesNotAdvanceDisplacementByOneFrame() throws {
        let engine = makeEngine()
        let source = try #require(FluidEffect.emitter(3).resolve(
            id: UUID(), in: CGRect(x: 36, y: 58, width: 44, height: 44)))
        for _ in 0..<3 {
            let moving = try draw(engine, [source], step: 0.04)
            let still = try draw(engine, [source])
            #expect(differences(moving, still) == 0)
            _ = try draw(engine, [source], width: 234)
            #expect(try differences(moving, draw(engine, [source])) == 0)
        }
    }

    @Test func pausedObstacleAndResizeDoNotEraseDye() throws {
        let source = try #require(FluidEffect.emitter(2).resolve(
            id: UUID(), in: CGRect(x: 36, y: 58, width: 44, height: 44)))
        let circle = try #require(FluidEffect.obstacle(.circle).resolve(
            id: UUID(), in: CGRect(x: 20, y: 20, width: 120, height: 120)))
        let engine = makeEngine()
        let clean = makeEngine()
        for _ in 0..<12 {
            _ = try draw(engine, [source], step: 0.02, style: .ink)
            _ = try draw(clean, [], step: 0.02, style: .ink)
        }
        let before = try draw(engine, [], style: .ink)
        #expect(try differences(before, draw(clean, [], style: .ink)) > 100)
        let covered = try draw(engine, [circle], style: .ink)
        #expect(differences(before, covered) > 100)
        #expect(try differences(before, draw(engine, [], style: .ink)) == 0)
        for width in [164, 245, 82] {
            _ = try draw(engine, [], style: .ink, width: width)
        }
        #expect(try differences(before, draw(engine, [], style: .ink)) == 0)
        for _ in 0..<2 {
            let moved = try draw(engine, [], step: 0.02, style: .ink, width: 210)
            let empty = try draw(clean, [], step: 0.02, style: .ink, width: 210)
            #expect(differences(moved, empty) > 100)
        }
    }

    @Test func particleResizeRetainsTheExistingPopulation() throws {
        let engine = makeEngine()
        for _ in 0..<10 { _ = try draw(engine, [], step: 0.02, style: .particles) }
        let original = try draw(engine, [], style: .particles)
        for width in [164, 300, 110] {
            _ = try draw(engine, [], style: .particles, width: width)
        }
        #expect(try differences(original, draw(engine, [], style: .particles)) == 0)
        // An active resize also grows the GPU buffer. Check that existing
        // particles survive the copy using a tiny step and a near-identical size.
        let resized = try draw(engine, [], step: 0.00001, style: .particles, width: 161)
        func bright(_ image: [UInt32]) -> Set<Int> {
            Set(image.indices.filter { image[$0] & 255 > 80 })
        }
        let retained = bright(original).intersection(bright(resized))
        #expect(retained.count > bright(original).count / 2)
    }

    @Test(arguments: [Float(12), 16])
    func oppositeStirsPointInOppositeDirections(speed: Float) throws {
        func stir(_ velocity: Float) throws -> [UInt32] {
            let pulse = FluidInput.Pulse(point: [0.5, 0.5], mode: .stir, strength: 1,
                                         radius: 42, velocity: [velocity, 0], age: 0)
            return try draw(makeEngine(), [], input: .init(pulses: [pulse]))
        }
        #expect(try differences(stir(speed), stir(-speed)) > 100)
    }

    @Test(arguments: [FluidStyle.particles, .ink])
    func slowFramesIntegrateInBoundedSteps(style: FluidStyle) throws {
        let source = try #require(FluidEffect.emitter(2).resolve(
            id: UUID(), in: CGRect(x: 36, y: 58, width: 44, height: 44)))
        let slow = try draw(makeEngine(), [source], step: 0.2, style: style, fps: 5)
        let reference = makeEngine()
        var fast: [UInt32] = []
        for _ in 0..<4 { fast = try draw(reference, [source], step: 0.05, style: style, fps: 20) }
        #expect(differences(slow, fast) == 0)
    }

    @Test func stylesAreDistinctAndAdvanceOnlyWithTime() throws {
        var stills: [[UInt32]] = []
        for style in FluidStyle.allCases {
            let engine = makeEngine()
            let first = try draw(engine, [], style: style)
            #expect(Set(first).count > 32, "Flat output for \(style)")
            #expect(stills.allSatisfy { differences($0, first) > 100 }, "Duplicate style \(style)")
            stills.append(first)
            let paused = try draw(engine, [], style: style)
            #expect(differences(first, paused) == 0, "Unexpected movement in \(style)")
            let moving = try draw(engine, [], step: 0.04, style: style)
            #expect(differences(paused, moving) > 100, "No motion in \(style)")
        }
    }

    @Test func particlesMoveIndependentlyOfTheirDimBackgroundAndFreezeOnPause() throws {
        // The particle style's background never reaches this intensity.
        // Counting bright pixels detects a missing point draw or blend pass.
        func brightPixels(_ pixels: [UInt32]) -> Set<Int> {
            Set(pixels.indices.filter { i in
                let color = pixels[i]
                return max(color & 255, (color >> 8) & 255, (color >> 16) & 255) > 80
            })
        }
        let engine = makeEngine()
        let first = try draw(engine, [], style: .particles)
        let moved = try draw(engine, [], step: 0.04, style: .particles)
        let frozen = try draw(engine, [], style: .particles)
        let before = brightPixels(first)
        let after = brightPixels(moved)
        #expect(before.count > 20)
        #expect(after.count > 20)
        #expect(before.symmetricDifference(after).count > 20)
        #expect(differences(moved, frozen) == 0)
    }

    @Test func pulsesAreLocalDistinctAndClearedByAFieldReset() throws {
        let reference = makeEngine()
        let clear = try draw(reference, [], step: 0.025, direction: .down)
        let reset = try draw(reference, [], step: 0.025, direction: .right)
        var images: [[UInt32]] = []
        for mode in FluidInteraction.allCases where mode != .none {
            let engine = makeEngine()
            let pulse = FluidInput.Pulse(point: [0.25, 0.625], mode: mode, strength: 2,
                                         radius: 15, velocity: [64, -80], age: 0.15)
            let disturbed = try draw(engine, [], step: 0.025, direction: .down,
                                     input: .init(pulses: [pulse]))
            // Screen-space (40,100) must still receive the pulse in a downward flow.
            let near = (90..<110).reduce(0) { sum, y in
                let row = (y * size + 30)..<(y * size + 50)
                return sum + row.filter { disturbed[$0] != clear[$0] }.count
            }
            #expect(near > 40)
            #expect(disturbed[60 * size + 120] == clear[60 * size + 120])
            #expect(images.allSatisfy { differences($0, disturbed) > 100 })
            images.append(disturbed)
            let cleared = try draw(engine, [], step: 0.025, direction: .right)
            #expect(differences(cleared, reset) == 0)
        }
    }

    @Test func crosswindSteersWhileTailwindAcceleratesTravel() throws {
        let engine = makeEngine()
        let clear = try draw(engine, [])
        let down = try draw(engine, [], input: .init(wind: [0, 60]))
        let up = try draw(engine, [], input: .init(wind: [0, -60]))
        #expect(differences(clear, down) > 100)
        #expect(differences(up, down) > 100)
        #expect(try differences(draw(engine, []), clear) == 0)

        // A tailwind equal to the base speed doubles the distance traveled.
        let fast = try draw(engine, [], step: 0.02, input: .init(wind: [125, 0]))
        let normal = try draw(makeEngine(), [], step: 0.04)
        #expect(differences(fast, normal) == 0)
        #expect(differences(fast, clear) > 100)
    }

    @Test func revealAndRefractionUseScreenCoordinatesAndPreserveAlpha() throws {
        let engine = makeEngine()
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
        desc.usage = .shaderRead
        let texture = try #require(engine.pipelines.device.makeTexture(descriptor: desc))
        var pixels = [UInt8]()
        for y in 0..<size {
            for x in 0..<size {
                if x < 15 { pixels += [0,0,0,0] }
                else { pixels += [UInt8(x), UInt8(y), 50, 255] }
            }
        }
        texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                        withBytes: pixels, bytesPerRow: size * 4)
        func image(_ progress: Double, _ strength: Double = 0, alone: Bool = true) -> FlowBackdrop {
            FlowBackdrop(texture: texture, standalone: alone, refraction: strength, reveal: progress)
        }
        let original = try draw(engine, [], backdrop: image(1))
        #expect(original[8] == 0)
        #expect(original[32 * size + 87] == 0xff572032)
        for direction in FluidConfiguration.Direction.allCases {
            let plain = try draw(engine, [], direction: direction)
            let hidden = try draw(engine, [], direction: direction, backdrop: image(0, alone: false))
            #expect(plain == hidden)
            let all = try draw(engine, [], direction: direction, backdrop: image(1))
            #expect(all == original)
            let none = try draw(engine, [], direction: direction, backdrop: image(0))
            #expect(none.allSatisfy { $0 == 0 })
            let half = try draw(engine, [], direction: direction, backdrop: image(0.5))
            #expect((0.3...0.7).contains(Double(half.filter { $0 != 0 }.count) / Double(half.count)))
            let wet = try draw(engine, [], direction: direction, backdrop: image(1, 1))
            #expect(differences(wet, all) > all.count / 2)
            let frozen = try draw(engine, [], direction: direction, backdrop: image(1, 1))
            #expect(frozen == wet)
            let next = try draw(engine, [], step: 0.03, direction: direction, backdrop: image(1, 1))
            #expect(differences(wet, next) > all.count / 3)
        }
    }

    @Test func opaqueBackdropAndMovingSolidsOccludePausedParticles() throws {
        let engine = makeEngine()
        let plain = try draw(engine, [], style: .particles)
        let circle = try #require(FluidEffect.obstacle(.circle).resolve(
            id: UUID(), in: CGRect(x: 20, y: 20, width: 120, height: 120)))
        let masked = try draw(engine, [circle], style: .particles)
        let region = (52..<108).flatMap { y in (52..<108).map { x in y * size + x } }
        #expect(Set(region.map { plain[$0] }).count > 10)
        #expect(Set(region.map { masked[$0] }).count == 1)
        #expect(try draw(engine, [], style: .particles) == plain)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
            width: 1, height: 1, mipmapped: false)
        desc.usage = .shaderRead
        let texture = try #require(engine.pipelines.device.makeTexture(descriptor: desc))
        var pixel: UInt32 = 0xff353332
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        let picture = FlowBackdrop(texture: texture, standalone: false, refraction: 0, reveal: 1)
        let composite = try draw(engine, [], style: .particles, backdrop: picture)
        #expect(Set(composite).count == 1)
    }

    @Test func pauseAndObstacle() throws {
        let engine = makeEngine()
        let still = try draw(engine, [])
        let repeated = try draw(engine, [])
        #expect(still == repeated)
        #expect(Set(still).count > 100)
        let frame = CGRect(x: 60, y: 60, width: 40, height: 40)
        let obstacle = try #require(FluidEffect.obstacle(.circle).resolve(id: UUID(), in: frame))
        let blocked = try draw(engine, [obstacle])
        let center = size * 80 + 80
        #expect(blocked[center] == blocked[center + 4])
        #expect(still[center] != blocked[center])
        // The flow outside the silhouette also changed.
        #expect(still[center - 32] != blocked[center - 32])
        let moving = try draw(engine, [obstacle], step: 0.03)
        #expect(moving[center - 32] != blocked[center - 32])
    }

    @Test func dyePersistsAfterEmitterLeaves() throws {
        let engine = makeEngine()
        let frame = CGRect(x: 36, y: 58, width: 44, height: 44)
        let source = try #require(FluidEffect.emitter(2).resolve(id: UUID(), in: frame))
        for _ in 0..<6 { _ = try draw(engine, [source], step: 0.025) }
        let wake = try draw(engine, [], step: 0.025)
        let reference = makeEngine()
        for _ in 0..<6 { _ = try draw(reference, [], step: 0.025) }
        let clear = try draw(reference, [], step: 0.025)
        let downstream = 80 * size + 80
        #expect(wake[downstream] != clear[downstream])
        #expect(wake[0] == clear[0])
    }

    @Test func multipleBodiesShareOneField() throws {
        let engine = makeEngine()
        let bounds = CGRect(x: 20, y: 40, width: 32, height: 32)
        let a = try #require(FluidEffect.obstacle(.circle).resolve(id: UUID(), in: bounds))
        let b = try #require(FluidEffect.obstacle(.capsule).resolve(
            id: UUID(), in: bounds.offsetBy(dx: 86, dy: 44)
        ))
        let pull = try #require(FluidEffect.attractor(2).resolve(
            id: UUID(), in: bounds.offsetBy(dx: 44, dy: 24)
        ))
        let baseline = try draw(engine, [a, b])
        let bent = try draw(engine, [a, b, pull])
        let reversed = try draw(engine, [b, a, pull])
        #expect(bent == reversed)
        #expect(bent[56 * size + 36] == bent[100 * size + 122])
        #expect(bent[68 * size + 80] != baseline[68 * size + 80])
    }

    @Test func failedContourIsRetriedAndLateFailureCannotEvictReplacement() throws {
        let cache = ContourTextures()
        let field = try #require(ContourField(mask: AlphaMask(width: 1, height: 1, coverage: [255])))
        let item = try #require(FluidEffect.contour(field).resolve(
            id: UUID(), in: CGRect(x: 10, y: 10, width: 80, height: 80)))
        let command = try #require(pipelines.queue.makeCommandBuffer())
        func prepare() throws -> MTLTexture {
            let results = try cache.prepare(elements: [item], pipelines: pipelines, command: command)
            return try #require(results.first?.1)
        }
        let initial = try prepare()
        #expect(try prepare() === initial)
        cache.invalidate(field, textureID: ObjectIdentifier(initial))
        let replacement = try prepare()
        #expect(replacement !== initial)
        cache.invalidate(field, textureID: ObjectIdentifier(initial))
        #expect(try prepare() === replacement)
        command.commit()
        command.waitUntilCompleted()
        #expect(command.status == .completed)
    }

    @Test func contoursPreserveHolesAndReachTheLastPartialThreadgroup() throws {
        let engine = makeEngine()
        func symbol(_ name: String, center: CGFloat) throws -> FluidElement {
            let rect = CGRect(x: center - 31, y: 49, width: 62, height: 62)
            let image = Image(systemName: name).resizable()
            let mask = try #require(AlphaMask.render(image, size: rect.size, environment: EnvironmentValues()))
            let field = try #require(ContourField(mask: mask))
            #expect(!field.width.isMultiple(of: 16))
            return try #require(FluidEffect.contour(field).resolve(id: UUID(), in: rect))
        }
        let ring = try symbol("circle", center: 50)
        let disk = try symbol("circle.fill", center: 155)
        let bare = try draw(engine, [])
        let pair = try draw(engine, [ring, disk])
        let row = 80 * size
        let solid = pair[row + 155]
        #expect(solid == pair[row + size - 1])
        #expect(solid != bare[row + size - 1])
        #expect(pair[row + 50] != solid)
        #expect((19..<38).contains { pair[row + $0] == solid })
        #expect((62..<81).contains { pair[row + $0] == solid })
        #expect(try draw(engine, [ring, disk]) == pair)
        #expect(try draw(engine, []) == bare)
    }

    @Test func textDeflectsOutsideTheInkAndLeavesGapsInEveryDirection() throws {
        let engine = makeEngine()
        let rect = CGRect(x: 32, y: 48, width: 96, height: 64)
        // Two separated vertical stems of different heights. The asymmetry
        // detects reflections and transpositions when changing direction.
        var coverage = [UInt8](repeating: 0, count: 96 * 64)
        for y in 6..<58 {
            for x in 14..<28 { coverage[y * 96 + x] = 255 }
            if y < 32 {
                for x in 68..<82 { coverage[y * 96 + x] = 255 }
            }
        }
        let mask = AlphaMask(width: 96, height: 64, coverage: coverage)
        let shape = try #require(ContourField(mask: mask))
        let text = try #require(FluidEffect.contour(shape).resolve(id: UUID(), in: rect))
        for direction in FluidConfiguration.Direction.allCases {
            let bare = try draw(engine, [], direction: direction)
            let ink = try draw(engine, [text], direction: direction)
            let solid = ink[66 * size + 53]
            #expect(solid == ink[66 * size + 107])
            #expect(solid != ink[94 * size + 107])
            #expect(solid != ink[66 * size + 80])
            // Outside the shape the stream must actually bend, even on a still frame.
            #expect((60..<90).contains { y in ink[y * size + 40] != bare[y * size + 40] })
            let again = try draw(engine, [text], direction: direction)
            #expect(ink == again)
        }
    }
}
