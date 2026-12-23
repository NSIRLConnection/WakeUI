import Metal
import SwiftUI

/// Reuse at most three small shared buffers. A busy GPU can skip a sample
/// without blocking the main actor or overwriting an in-flight result.
@MainActor
final class VelocitySampler {
    private var free: [MTLBuffer] = []
    private var allocated = 0
    private var epoch: UInt64 = 0
    private var sequence: UInt64 = 0
    private var lastApplied: UInt64 = 0

    // Retain missed time only for nodes that were already drifting at the
    // same location. Detaching or explicitly moving a node changes its revision.
    struct Target {
        let node: DriftNode
        let revision: UInt64
        let step: Float
    }
    private var skipped: [Target] = []

    @MainActor final class Batch {
        let buffer: MTLBuffer
        let nodes: [Target]
        let queries: [VelocityQuery]
        let epoch: UInt64
        let sequence: UInt64
        var count: Int { nodes.count + queries.count }

        init(buffer: MTLBuffer, nodes: [Target], queries: [VelocityQuery],
             epoch: UInt64, sequence: UInt64) {
            self.buffer = buffer
            self.nodes = nodes
            self.queries = queries
            self.epoch = epoch
            self.sequence = sequence
        }
    }

    func invalidate() {
        epoch &+= 1
        skipped.removeAll()
    }

    func prepare(device: MTLDevice, field: FluidField?, controller: FluidController?, step: Float) -> Batch? {
        guard field?.nodes.isEmpty == false || controller?.queries.isEmpty == false else {
            if !skipped.isEmpty { skipped.removeAll() }
            return nil
        }
        let nodes: [Target] = field?.nodes.prefix(32).map { node in
            let missed = skipped.first { $0.node === node && $0.revision == node.revision }?.step ?? 0
            return Target(node: node, revision: node.revision, step: min(FlowFrame.maximumCatchUp, missed + step))
        } ?? []
        let buffer: MTLBuffer
        if let reused = free.popLast() {
            buffer = reused
        } else {
            guard allocated < 3, let new = device.makeBuffer(
                length: 64 * MemoryLayout<SIMD2<Float>>.stride, options: .storageModeShared
            ) else {
                skipped = nodes
                return nil
            }
            allocated += 1
            buffer = new
        }
        if !skipped.isEmpty { skipped.removeAll() }
        let queries = controller?.queries ?? []
        controller?.queries.removeAll(keepingCapacity: true)
        let values = buffer.contents().bindMemory(to: SIMD2<Float>.self, capacity: 64)
        for (index, pair) in nodes.enumerated() {
            let point = pair.node.position ?? .center
            values[index] = [Float(point.x), Float(point.y)]
        }
        for (index, query) in queries.enumerated() {
            values[nodes.count + index] = [Float(query.point.x), Float(query.point.y)]
        }
        sequence &+= 1
        return Batch(buffer: buffer, nodes: nodes, queries: queries, epoch: epoch, sequence: sequence)
    }

    func complete(_ batch: Batch, success: Bool, size: CGSize, now: Double) {
        defer { free.append(batch.buffer) }
        guard success, batch.epoch == epoch else {
            for query in batch.queries { query.finish(nil) }
            return
        }
        let samples = batch.buffer.contents().assumingMemoryBound(to: SIMD2<Float>.self)
        for (index, query) in batch.queries.enumerated() {
            let value = samples[batch.nodes.count + index]
            query.finish(value.x.isFinite && value.y.isFinite
                         ? CGVector(dx: CGFloat(value.x), dy: CGFloat(value.y)) : nil)
        }
        guard batch.sequence > lastApplied else { return }
        lastApplied = batch.sequence
        for (index, pair) in batch.nodes.enumerated() where pair.node.revision == pair.revision {
            pair.node.advance(samples[index], size: size, step: Double(pair.step), now: now)
        }
    }
}
