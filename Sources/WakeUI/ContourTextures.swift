import Metal

/// Cache in local view coordinates so dragging can reuse solved contours.
/// Dropping a registration also drops its texture on the next frame.
@MainActor
final class ContourTextures {
    private var textures = [ContourField: MTLTexture]()

    func prepare(elements: [FluidElement], pipelines: FlowPipelines,
                 command: MTLCommandBuffer) throws -> [(Int, MTLTexture)] {
        var active: [(Int, MTLTexture)] = []
        for (index, element) in elements.prefix(FlowFrame.maximumBodies).enumerated() {
            guard case let .contour(field) = element.kind else { continue }
            if textures[field] == nil {
                let texture = try solve(field, pipelines: pipelines, command: command)
                textures[field] = texture
                // Watch new solves only. A late failure must not evict a new
                // solve for the same field after a view disappears and returns.
                command.addCompletedHandler { [weak self, id = ObjectIdentifier(texture)] buffer in
                    guard buffer.status == .error else { return }
                    Task { @MainActor in self?.invalidate(field, textureID: id) }
                }
            }
            if let texture = textures[field] { active.append((index, texture)) }
        }
        if textures.count > active.count {
            textures = textures.filter { _, value in active.contains { $0.1 === value } }
        }
        return active
    }

    func invalidate(_ field: ContourField, textureID: ObjectIdentifier) {
        if let current = textures[field], ObjectIdentifier(current) == textureID { textures[field] = nil }
    }

    private func solve(_ field: ContourField, pipelines: FlowPipelines,
                       command: MTLCommandBuffer) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: field.width, height: field.height, mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite]
        guard var source = pipelines.device.makeTexture(descriptor: desc) else {
            throw FlowError.allocationFailed
        }
        desc.storageMode = .private
        guard var target = pipelines.device.makeTexture(descriptor: desc) else {
            throw FlowError.allocationFailed
        }
        source.replace(region: MTLRegionMake2D(0, 0, field.width, field.height),
                       mipmapLevel: 0, withBytes: field.texels,
                       bytesPerRow: field.width * MemoryLayout<ContourField.Texel>.stride)

        guard let encoder = command.makeComputeCommandEncoder() else { throw FlowError.unavailableEncoder }
        encoder.label = "WakeUI • Contour relaxation"
        encoder.setComputePipelineState(pipelines.relaxContours)
        for (distance, passes) in [(8, 16), (4, 8), (2, 8), (1, 11)] {
            var stride = UInt32(distance)
            encoder.setBytes(&stride, length: MemoryLayout<UInt32>.size, index: 0)
            for _ in 0..<passes {
                encoder.setTexture(source, index: 0)
                encoder.setTexture(target, index: 1)
                encoder.dispatchCovering(target)
                swap(&source, &target)
            }
        }
        encoder.endEncoding()
        return source
    }
}
