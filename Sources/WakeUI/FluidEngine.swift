import Metal
import Foundation
import Observation

enum FlowError: Error {
    case noGPU, missingShader, allocationFailed, unavailableEncoder, unsupportedThreadgroup, gpuFailure
}

extension MTLComputeCommandEncoder {
    /// Simulator can require full threadgroups. Every WakeUI kernel checks the
    /// actual texture bounds before reading or writing the rounded-up edges.
    func dispatchCovering(_ texture: MTLTexture) {
        let tile = MTLSize(width: 16, height: 16, depth: 1)
        let groups = MTLSize(width: (texture.width + tile.width - 1) / tile.width,
                             height: (texture.height + tile.height - 1) / tile.height, depth: 1)
        dispatchThreadgroups(groups, threadsPerThreadgroup: tile)
    }
}

/// All surfaces join a single compilation. A failed attempt can be retried
/// when the next surface appears. Only the creator retires a pending task.
@MainActor @Observable
final class PipelineCache {
    static let shared = PipelineCache()
    private(set) var ready: FlowPipelines?
    @ObservationIgnored private var pending: Task<FlowPipelines, Error>?
    private let build: @Sendable () throws -> FlowPipelines

    init(build: @escaping @Sendable () throws -> FlowPipelines = { try FlowPipelines() }) {
        self.build = build
    }

    func load() async throws -> FlowPipelines {
        if let ready { return ready }
        if let pending { return try await pending.value }
        let work = Task.detached(priority: .userInitiated, operation: build)
        pending = work
        defer { pending = nil }
        let pipelines = try await work.value
        ready = pipelines
        return pipelines
    }
}

/// Immutable pipelines can be shared, but each surface owns its history textures.
final class FlowPipelines: Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let field: MTLComputePipelineState
    let relaxContours: MTLComputePipelineState
    let applyContours: MTLComputePipelineState
    let transport: MTLComputePipelineState
    let shading: MTLRenderPipelineState
    let pigment: MTLComputePipelineState
    let particles: MTLComputePipelineState
    let drawParticles: MTLRenderPipelineState
    let sampleVelocities: MTLComputePipelineState

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw FlowError.noGPU }
        self.device = device
        self.queue = queue
        guard let url = Bundle.module.url(forResource: "Wake", withExtension: "metal", subdirectory: "Shaders")
        else { throw FlowError.missingShader }
        let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        func function(_ name: String) throws -> MTLFunction {
            guard let fn = library.makeFunction(name: name) else { throw FlowError.missingShader }
            return fn
        }
        sampleVelocities = try device.makeComputePipelineState(function: function("sampleVelocities"))
        field = try device.makeComputePipelineState(function: function("streamField"))
        relaxContours = try device.makeComputePipelineState(function: function("relaxContours"))
        applyContours = try device.makeComputePipelineState(function: function("applyContours"))
        transport = try device.makeComputePipelineState(function: function("advect"))
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = try function("fullscreen")
        descriptor.fragmentFunction = try function("shade")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        shading = try device.makeRenderPipelineState(descriptor: descriptor)
        pigment = try device.makeComputePipelineState(function: function("pigmentDensity"))
        particles = try device.makeComputePipelineState(function: function("moveParticles"))
        descriptor.vertexFunction = try function("pointVertex")
        descriptor.fragmentFunction = try function("pointShade")
        let color = descriptor.colorAttachments[0]!
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .sourceAlpha
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        drawParticles = try device.makeRenderPipelineState(descriptor: descriptor)

        let tiled = [field, relaxContours, applyContours, transport, pigment]
        guard tiled.allSatisfy({ $0.maxTotalThreadsPerThreadgroup >= 16 * 16 }),
              particles.maxTotalThreadsPerThreadgroup >= 128 else { throw FlowError.unsupportedThreadgroup }
    }
}

private struct FlowTextures {
    let grid: SIMD2<Int>
    var field: MTLTexture
    var scratch: MTLTexture?
    var density: MTLTexture?
    private var previous: MTLTexture
    var next: MTLTexture
    // A resize can happen many times during a pause. Keep the original
    // texture until a real step resamples it into the new grid.
    private var carried: MTLTexture?
    // The field reads displacement *before* transport, while shading reads
    // dye *after* it. A paused redraw needs both sides of that same step.
    private(set) var fieldSource: MTLTexture?
    var history: MTLTexture { carried ?? previous }

    mutating func advance(reset: Bool) {
        fieldSource = reset ? nil : history
        swap(&previous, &next)
        carried = nil
    }

    init(device: MTLDevice, grid: SIMD2<Int>, resizing old: FlowTextures?) throws {
        self.grid = grid
        carried = old?.history
        fieldSource = old?.fieldSource
        // 16-bit storage also permits bilinear sampling on mobile GPUs
        // without support for filtering 32-bit floating-point textures.
        field = try Self.texture(.rgba16Float, grid: grid, device: device)
        previous = try Self.texture(.rg16Float, grid: grid, device: device)
        next = try Self.texture(.rg16Float, grid: grid, device: device)
    }

    private static func texture(_ format: MTLPixelFormat, grid: SIMD2<Int>,
                                device: MTLDevice) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: grid.x, height: grid.y, mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc) else { throw FlowError.allocationFailed }
        return texture
    }

    mutating func prepareDensity(_ style: FluidStyle) throws {
        if style == .ink || style == .smoke {
            if density == nil { density = try Self.texture(.r16Float, grid: grid, device: field.device) }
        } else {
            density = nil
        }
    }

    mutating func prepareContours(_ needed: Bool) throws {
        if needed && scratch == nil {
            scratch = try Self.texture(.rgba16Float, grid: grid, device: field.device)
        } else if !needed {
            scratch = nil
        }
    }
}

@MainActor
final class FluidEngine {
    let pipelines: FlowPipelines
    private var textures: FlowTextures?
    private var frame = FlowFrame()
    private let contours = ContourTextures()
    private var points: MTLBuffer?
    private var pointCount = 0

    init(pipelines: FlowPipelines) {
        self.pipelines = pipelines
    }

    // Positions are normalized. Keep the existing prefix when density grows,
    // and never change the visible population during a paused resize.
    private func preparePoints(count: Int, command: MTLCommandBuffer) throws {
        let stride = MemoryLayout<SIMD4<Float>>.stride
        if let points, points.length >= count * stride { return }
        let capacity = min(16_384, max(count, pointCount * 2))
        guard let buffer = pipelines.device.makeBuffer(length: capacity * stride, options: .storageModePrivate)
        else { throw FlowError.allocationFailed }
        if let points {
            guard let blit = command.makeBlitCommandEncoder() else { throw FlowError.unavailableEncoder }
            blit.copy(from: points, sourceOffset: 0, to: buffer, destinationOffset: 0, size: pointCount * stride)
            blit.endEncoding()
        }
        points = buffer
    }

    // A failed presentation can be retried with the existing history. Only
    // transport and particle updates write state that the next frame reads.
    enum Submission: Sendable { case redraw, simulation }

    /// Supply a single-sample BGRA8 target. The caller owns submission and presentation.
    func encode(into command: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
                size: CGSize, configuration: FluidConfiguration, elements: [FluidElement],
                step: Float, input: FluidInput = .init(), backdrop: FlowBackdrop? = nil,
                samples: VelocitySampler.Batch? = nil) throws -> Submission {
        let space = FlowSpace(size: size, direction: configuration.direction)
        let resolution = space.grid(quality: configuration.quality)
        if textures?.grid != resolution {
            textures = try FlowTextures(device: pipelines.device, grid: resolution, resizing: textures)
        }
        guard var grid = textures else { throw FlowError.allocationFailed }
        let boundaries = try contours.prepare(elements: elements, pipelines: pipelines, command: command)
        try grid.prepareContours(!boundaries.isEmpty)
        try grid.prepareDensity(configuration.style)
        var (uniforms, bodies) = frame.update(space: space, configuration: configuration,
                                              elements: elements, step: step, input: input)
        if let backdrop { uniforms.optics = backdrop.optics }
        var pulses: [FlowPulse] = []
        pulses.reserveCapacity(max(1, input.pulses.count))
        // Metal requires the pointer binding even when the shader will execute zero iterations.
        if bodies.isEmpty { bodies.append(FlowBody(bounds: .zero, properties: .zero)) }
        var count = 0
        if configuration.style == .particles && backdrop?.standalone != true {
            count = uniforms.viewport.w == 0 && pointCount > 0 ? pointCount
                : Int(min(16_384, max(512, space.size.x * space.size.y / 34)))
            try preparePoints(count: count, command: command)
        } else {
            points = nil
            pointCount = 0
        }

        guard let compute = command.makeComputeCommandEncoder() else { throw FlowError.unavailableEncoder }
        compute.label = "WakeUI • Stream function and transport"
        // Subdivide slow frames only. Reuse the input, contour solutions and
        // command encoder, and shade just the last step.
        var submission = Submission.redraw
        let end = uniforms.viewport.z
        let steps = max(1, Int(ceil(uniforms.viewport.w / FlowFrame.maximumStep)))
        uniforms.viewport.w /= Float(steps)
        for remaining in (0..<steps).reversed() {
            let offset = Float(remaining) * uniforms.viewport.w
            uniforms.viewport.z = end - offset * uniforms.settings.x
            // Each step sees only events active at its end. A new touch near
            // presentation time must not inject dye into earlier steps.
            pulses.removeAll(keepingCapacity: true)
            for var pulse in input.pulses {
                pulse.age -= offset / Float(FluidController.duration)
                guard pulse.age >= -0.000001, pulse.age < 1 else { continue }
                pulse.age = max(0, pulse.age)
                pulses.append(FlowPulse(pulse, space: space))
            }
            uniforms.motion.y = Float(pulses.count)
            if pulses.isEmpty { pulses.append(FlowPulse()) }
            let advance = uniforms.viewport.w > 0 || uniforms.settings.w != 0
            let source = advance ? grid.history : grid.fieldSource
            if source == nil { uniforms.settings.w = 1 }
            compute.setComputePipelineState(pipelines.field)
            compute.setBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
            bodies.withUnsafeBytes { bytes in
                compute.setBytes(bytes.baseAddress!, length: bytes.count, index: 1)
            }
            pulses.withUnsafeBytes { bytes in
                compute.setBytes(bytes.baseAddress!, length: bytes.count, index: 2)
            }
            compute.setTexture(grid.field, index: 0)
            compute.setTexture(source ?? grid.history, index: 1)
            compute.dispatchCovering(grid.field)

            // Separate input/output fields support GPUs without read-write RGBA16Float.
            if var target = grid.scratch {
                compute.setComputePipelineState(pipelines.applyContours)
                for (index, texture) in boundaries {
                    compute.setTexture(texture, index: 1)
                    compute.setTexture(target, index: 2)
                    compute.setBytes(&bodies[index], length: MemoryLayout<FlowBody>.stride, index: 1)
                    compute.dispatchCovering(target)
                    swap(&grid.field, &target)
                    compute.setTexture(grid.field, index: 0)
                }
                grid.scratch = target
            }

            // Rebuild the visible field on pause, but never stamp the current
            // obstacles into the stored dye. A fresh field still needs initialization.
            if advance {
                compute.setComputePipelineState(pipelines.transport)
                compute.setTexture(grid.history, index: 1)
                compute.setTexture(grid.next, index: 2)
                compute.dispatchCovering(grid.next)
                grid.advance(reset: uniforms.settings.w != 0)
                submission = .simulation
            }
            if let points, advance || count != pointCount {
                var params = SIMD2<UInt32>(UInt32(count), UInt32(pointCount))
                compute.setComputePipelineState(pipelines.particles)
                compute.setBuffer(points, offset: 0, index: 1)
                compute.setBytes(&params, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 2)
                compute.dispatchThreadgroups(MTLSize(width: (count + 127) / 128, height: 1, depth: 1),
                                             threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
                pointCount = count
                submission = .simulation
            }
            uniforms.settings.w = 0
        }
        if let samples {
            var count = UInt32(samples.count)
            compute.setComputePipelineState(pipelines.sampleVelocities)
            compute.setBuffer(samples.buffer, offset: 0, index: 1)
            compute.setBytes(&count, length: MemoryLayout<UInt32>.size, index: 2)
            compute.dispatchThreadgroups(MTLSize(width: (samples.count + 31) / 32, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1))
        }
        if let density = grid.density {
            compute.setComputePipelineState(pipelines.pigment)
            compute.setTexture(density, index: 3)
            compute.dispatchCovering(density)
        }
        compute.endEncoding()

        guard let render = command.makeRenderCommandEncoder(descriptor: pass) else {
            throw FlowError.unavailableEncoder
        }
        render.label = "WakeUI • \(configuration.style.rawValue)"
        render.setRenderPipelineState(pipelines.shading)
        render.setFragmentBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
        render.setFragmentTexture(grid.field, index: 0)
        render.setFragmentTexture(grid.history, index: 1)
        render.setFragmentTexture(backdrop?.texture ?? grid.field, index: 2)
        render.setFragmentTexture(grid.density ?? grid.field, index: 3)
        render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let points {
            render.setRenderPipelineState(pipelines.drawParticles)
            render.setVertexBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
            render.setVertexBuffer(points, offset: 0, index: 1)
            render.setVertexTexture(grid.field, index: 0)
            render.setVertexTexture(grid.history, index: 1)
            render.setVertexTexture(backdrop?.texture ?? grid.field, index: 2)
            var scale = Float(pass.colorAttachments[0].texture?.width ?? 1) / max(1, Float(size.width))
            render.setVertexBytes(&scale, length: MemoryLayout<Float>.stride, index: 2)
            render.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        render.endEncoding()
        textures = grid
        return submission
    }
}
