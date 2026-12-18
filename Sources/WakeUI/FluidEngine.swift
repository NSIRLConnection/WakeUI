import Metal
import Foundation

enum FlowError: Error {
    case noGPU, missingShader, allocationFailed, unavailableEncoder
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

/// Immutable pipelines can be shared, but each surface owns its two history textures.
@MainActor
final class FlowPipelines {
    static let shared = Result { try FlowPipelines() }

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

    private init() throws {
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
    }
}

private struct FlowTextures {
    let grid: SIMD2<Int>
    var field: MTLTexture
    var scratch: MTLTexture?
    var density: MTLTexture?
    var previous: MTLTexture
    var next: MTLTexture

    init(device: MTLDevice, grid: SIMD2<Int>) throws {
        self.grid = grid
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
    private var contours = ContourTextures()
    private var points: MTLBuffer?

    init() throws {
        pipelines = try FlowPipelines.shared.get()
    }

    /// Supply a single-sample BGRA8 target. The caller owns submission and presentation.
    func encode(into command: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
                size: CGSize, configuration: FluidConfiguration, elements: [FluidElement],
                step: Float, input: FluidInput = .init(), backdrop: FlowBackdrop? = nil) throws {
        let space = FlowSpace(size: size, direction: configuration.direction)
        if textures?.grid != space.grid {
            textures = try FlowTextures(device: pipelines.device, grid: space.grid)
        }
        guard var grid = textures else { throw FlowError.allocationFailed }
        let boundaries = try contours.prepare(elements: elements, pipelines: pipelines, command: command)
        try grid.prepareContours(!boundaries.isEmpty)
        try grid.prepareDensity(configuration.style)
        var (uniforms, bodies) = frame.update(space: space, configuration: configuration,
                                              elements: elements, step: step, input: input)
        if let backdrop { uniforms.optics = backdrop.optics }
        var pulses = input.pulses.map { FlowPulse($0, space: space) }
        if pulses.isEmpty { pulses.append(FlowPulse()) }
        // Metal requires the pointer binding even when the shader will execute zero iterations.
        if bodies.isEmpty { bodies.append(FlowBody(bounds: .zero, properties: .zero)) }
        guard let compute = command.makeComputeCommandEncoder() else { throw FlowError.unavailableEncoder }
        compute.label = "WakeUI • Stream function and transport"
        compute.setComputePipelineState(pipelines.field)
        compute.setBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
        bodies.withUnsafeBytes { bytes in
            compute.setBytes(bytes.baseAddress!, length: bytes.count, index: 1)
        }
        pulses.withUnsafeBytes { bytes in
            compute.setBytes(bytes.baseAddress!, length: bytes.count, index: 2)
        }
        compute.setTexture(grid.field, index: 0)
        compute.setTexture(grid.previous, index: 1)
        compute.dispatchCovering(grid.field)

        // Some GPUs cannot read and write an RGBA16Float texture in the same pass.
        // Alternate the two fields so each contour sees the preceding result.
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

        // Dispatches in a serial compute encoder are ordered. Transport consumes the field above.
        compute.setComputePipelineState(pipelines.transport)
        compute.setTexture(grid.previous, index: 1)
        compute.setTexture(grid.next, index: 2)
        compute.dispatchCovering(grid.next)
        if let density = grid.density {
            compute.setComputePipelineState(pipelines.pigment)
            compute.setTexture(density, index: 3)
            compute.dispatchCovering(density)
        }

        // A roughly constant point density, independent of Retina scale.
        let count = Int(min(16_384, max(512, space.size.x * space.size.y / 34)))
        if configuration.style == .particles && backdrop?.standalone != true {
            let length = count * MemoryLayout<SIMD4<Float>>.stride
            let reset = points?.length != length
            if reset {
                points = pipelines.device.makeBuffer(length: length, options: .storageModePrivate)
            }
            guard let points else {
                compute.endEncoding()
                throw FlowError.allocationFailed
            }
            var params = SIMD2<UInt32>(UInt32(count), reset ? 1 : 0)
            compute.setComputePipelineState(pipelines.particles)
            compute.setBuffer(points, offset: 0, index: 1)
            compute.setBytes(&params, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 2)
            compute.dispatchThreadgroups(MTLSize(width: (count + 127) / 128, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
        } else {
            points = nil
        }
        compute.endEncoding()

        guard let render = command.makeRenderCommandEncoder(descriptor: pass) else {
            throw FlowError.unavailableEncoder
        }
        render.label = "WakeUI • \(configuration.style.rawValue)"
        render.setRenderPipelineState(pipelines.shading)
        render.setFragmentBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
        render.setFragmentTexture(grid.field, index: 0)
        render.setFragmentTexture(grid.next, index: 1)
        render.setFragmentTexture(backdrop?.texture ?? grid.field, index: 2)
        render.setFragmentTexture(grid.density ?? grid.field, index: 3)
        render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let points {
            render.setRenderPipelineState(pipelines.drawParticles)
            render.setVertexBytes(&uniforms, length: MemoryLayout<FlowUniforms>.stride, index: 0)
            render.setVertexBuffer(points, offset: 0, index: 1)
            render.setVertexTexture(grid.field, index: 0)
            render.setVertexTexture(grid.next, index: 1)
            render.setVertexTexture(backdrop?.texture ?? grid.field, index: 2)
            var scale = Float(pass.colorAttachments[0].texture?.width ?? 1) / max(1, Float(size.width))
            render.setVertexBytes(&scale, length: MemoryLayout<Float>.stride, index: 2)
            render.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        render.endEncoding()
        swap(&grid.previous, &grid.next)
        textures = grid
    }
}
