import SwiftUI
import Observation
import simd

/// Behavior of a drifting view's center at the edge of its container.
public enum FluidDriftEdges: Sendable {
    case wrap, clamp
}

public extension View {
    /// Carry a passive SwiftUI view along the current. Its center is normalized
    /// from the top left of the enclosing FluidContainer.
    /// Higher drag follows changes in local velocity more closely (0...1).
    /// Up to 32 views drift independently of the obstacle budget.
    func fluidDrift(position: Binding<UnitPoint>, drag: Double = 0.8,
                    edges: FluidDriftEdges = .wrap) -> some View {
        modifier(DriftingView(position: position, drag: drag, edges: edges))
    }
}

private struct DriftingView: ViewModifier {
    @Binding var position: UnitPoint
    let drag: Double
    let edges: FluidDriftEdges
    @Environment(\.fluidField) private var field
    @State private var node = DriftNode()

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let center = node.position ?? DriftNode.sanitized(position)
            // Resolve the container in this local layout, even through padding
            // or an offset group. Rendering and sampling share one unit point.
            let bounds = field.flatMap { proxy.bounds(of: .named($0.id)) }
                ?? CGRect(origin: .zero, size: proxy.size)
            content.position(x: bounds.minX + center.x * bounds.width,
                             y: bounds.minY + center.y * bounds.height)
        }
        .onAppear { node.attach(to: field, at: position, drag: drag, edges: edges) }
        .onChange(of: field?.id) { node.attach(to: field, at: position, drag: drag, edges: edges) }
        .onChange(of: drag) { node.drag = drag }
        .onChange(of: edges) { node.edges = edges }
        .onChange(of: position) {
            if position != node.published { node.move(to: position) }
        }
        .onChange(of: node.published) {
            if let next = node.published, position != next { position = next }
        }
        .onDisappear { node.detach() }
    }
}

@MainActor
final class FluidField {
    nonisolated let id = UUID()
    var size: CGSize = .zero
    private(set) var nodes: [DriftNode] = []

    func unitPoint(_ center: CGPoint?) -> UnitPoint {
        guard let center, size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: center.x / size.width, y: center.y / size.height)
    }

    func add(_ node: DriftNode) { nodes.append(node) }
    func remove(_ node: DriftNode) { nodes.removeAll { $0 === node } }
}

@Observable @MainActor
final class DriftNode {
    private(set) var position: UnitPoint?
    private(set) var published: UnitPoint?
    @ObservationIgnored weak var field: FluidField?
    @ObservationIgnored var drag = 0.8
    @ObservationIgnored var edges = FluidDriftEdges.wrap
    @ObservationIgnored private(set) var revision: UInt64 = 0
    @ObservationIgnored private var velocity = SIMD2<Double>.zero
    @ObservationIgnored private var lastWrite = -Double.infinity

    static func sanitized(_ point: UnitPoint) -> UnitPoint {
        guard point.x.isFinite, point.y.isFinite else { return .center }
        return UnitPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
    }

    func attach(to field: FluidField?, at point: UnitPoint, drag: Double, edges: FluidDriftEdges) {
        detach()
        self.field = field
        self.drag = drag
        self.edges = edges
        move(to: point)
        field?.add(self)
    }

    func detach() {
        revision &+= 1
        field?.remove(self)
        field = nil
    }

    func move(to point: UnitPoint) {
        revision &+= 1
        velocity = .zero
        position = Self.sanitized(point)
        published = nil
        lastWrite = -Double.infinity
    }

    func advance(_ sample: SIMD2<Float>, size: CGSize, step: Double, now: Double) {
        guard let position, step > 0, step.isFinite, sample.x.isFinite, sample.y.isFinite,
              size.width > 0, size.height > 0 else { return }
        let coupling = drag.isFinite ? min(1, max(0, drag)) : 0.8
        let target = SIMD2<Double>(sample) * min(1, 540 / max(1, Double(length(sample))))
        let responseRate: Double = 3 + 57 * coupling
        let blend: Double = 1 - exp(-responseRate * step)
        velocity += (target - velocity) * blend
        func resolve(_ x: Double) -> Double {
            switch edges {
            case .wrap: x - floor(x)
            case .clamp: min(1, max(0, x))
            }
        }
        let next = UnitPoint(x: resolve(position.x + velocity.x * step / size.width),
                             y: resolve(position.y + velocity.y * step / size.height))
        self.position = next
        // Animate locally every frame, publishing less often to the parent.
        if now - lastWrite >= 1.0 / 30 - 0.0005 {
            published = next
            lastWrite = now
        }
    }
}

public extension FluidController {
    /// Sample the next running container's current in screen points/second.
    /// Use separate readers to target individual containers. A paused or missing
    /// surface, invalid point, cancelled task or full queue can return nil.
    func velocity(at point: UnitPoint) async -> CGVector? {
        guard !Task.isCancelled, point.x.isFinite, point.y.isFinite,
              (0...1).contains(point.x), (0...1).contains(point.y),
              queries.count < 32 else { return nil }
        let query = VelocityQuery(point)
        queries.append(query)
        defer { queries.removeAll { $0 === query } }
        return await withTaskCancellationHandler {
            await query.wait()
        } onCancel: {
            Task { @MainActor in query.finish(nil) }
        }
    }
}

@MainActor
final class VelocityQuery {
    let point: UnitPoint
    private var continuation: CheckedContinuation<CGVector?, Never>?
    private var timeout: Task<Void, Never>?
    private(set) var finished = false
    init(_ point: UnitPoint) { self.point = point }

    func wait() async -> CGVector? {
        guard !finished, !Task.isCancelled else { return nil }
        return await withCheckedContinuation { completion in
            continuation = completion
            timeout = Task {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                finish(nil)
            }
        }
    }

    func finish(_ result: CGVector?) {
        guard !finished else { return }
        finished = true
        timeout?.cancel()
        timeout = nil
        continuation?.resume(returning: result)
        continuation = nil
    }
}
