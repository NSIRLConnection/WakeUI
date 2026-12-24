import SwiftUI
import Observation
import simd

/// Behavior of a drifting view's center at the edge of its container.
public enum FluidDriftEdges: Sendable {
    case wrap, clamp

    func resolve(_ x: Double) -> Double {
        switch self {
        case .wrap: x - floor(x)
        case .clamp: min(1, max(0, x))
        }
    }
}

public extension View {
    /// Carry a passive SwiftUI view along the current. Its center is normalized
    /// from the top left of the enclosing FluidContainer.
    /// Higher drag follows changes in local velocity more closely (0...1).
    /// Up to 32 views drift independently of the obstacle budget.
    func fluidDrift(position: Binding<UnitPoint>, drag: Double = 0.8,
                    edges: FluidDriftEdges = .wrap) -> some View {
        modifier(DriftingView(position: position, drag: drag, edges: edges, clearance: nil))
    }

    /// Carry a view along the current and around geometric obstacles. Clearance
    /// is the smallest distance, in points, from this view's center to the edge
    /// of an obstacle. Half the view's longest side keeps the whole view clear.
    /// A gap too narrow for the clearance holds the view until something moves.
    /// Text, image, shape and contour obstacles redirect the current as usual
    /// but aren't avoided.
    func fluidDrift(position: Binding<UnitPoint>, drag: Double = 0.8,
                    edges: FluidDriftEdges = .wrap, clearance: CGFloat) -> some View {
        modifier(DriftingView(position: position, drag: drag, edges: edges, clearance: clearance))
    }
}

private struct DriftingView: ViewModifier {
    @Binding var position: UnitPoint
    let drag: Double
    let edges: FluidDriftEdges
    let clearance: CGFloat?
    @Environment(\.fluidField) private var field
    @State private var node = DriftNode()

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let center = node.position ?? DriftNode.sanitized(position)
            // Resolve the container in this local layout, even through padding
            // or an offset group. Rendering and sampling share one unit point.
            let bounds = field.flatMap { proxy.bounds(of: .named($0.id)) }
                ?? CGRect(origin: .zero, size: proxy.size)
            content
                .transformPreference(FluidAnchors.self) { [id = node.id] anchors in
                    for i in anchors.indices { anchors[i].drifter = id }
                }
                .position(x: bounds.minX + center.x * bounds.width,
                          y: bounds.minY + center.y * bounds.height)
        }
        .onAppear { attach() }
        .onChange(of: field?.id) { attach() }
        .onChange(of: drag) { node.drag = drag }
        .onChange(of: edges) { node.edges = edges }
        .onChange(of: clearance) {
            node.clearance = clearance
            node.avoidObstacles()
        }
        .onChange(of: position) {
            guard position != node.published else { return }
            node.move(to: position)
            // The same blocked point can be set twice. Its correction would
            // match the last published value and go unnoticed below.
            if let next = node.published { position = next }
        }
        .onChange(of: node.published) {
            if let next = node.published, position != next { position = next }
        }
        .onDisappear { node.detach() }
    }

    private func attach() {
        node.attach(to: field, at: position, drag: drag, edges: edges, clearance: clearance)
    }
}

@MainActor
final class FluidField {
    nonisolated let id = UUID()
    var size: CGSize = .zero
    private(set) var nodes: [DriftNode] = []
    var obstacles = DriftObstacles() {
        didSet { for node in nodes { node.avoidObstacles() } }
    }

    func unitPoint(_ center: CGPoint?) -> UnitPoint {
        guard let center, size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: center.x / size.width, y: center.y / size.height)
    }

    func add(_ node: DriftNode) { nodes.append(node) }
    func remove(_ node: DriftNode) { nodes.removeAll { $0 === node } }
}

@Observable @MainActor
final class DriftNode {
    nonisolated let id = UUID()
    private(set) var position: UnitPoint?
    private(set) var published: UnitPoint?
    @ObservationIgnored weak var field: FluidField?
    @ObservationIgnored var drag = 0.8
    @ObservationIgnored var edges = FluidDriftEdges.wrap
    @ObservationIgnored var clearance: CGFloat?
    @ObservationIgnored private var course: DriftCourse?
    @ObservationIgnored private(set) var revision: UInt64 = 0
    @ObservationIgnored private var velocity = SIMD2<Double>.zero
    @ObservationIgnored private var lastWrite = -Double.infinity

    static func sanitized(_ point: UnitPoint) -> UnitPoint {
        guard point.x.isFinite, point.y.isFinite else { return .center }
        return UnitPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
    }

    func attach(to field: FluidField?, at point: UnitPoint, drag: Double, edges: FluidDriftEdges,
                clearance: CGFloat? = nil) {
        detach()
        self.field = field
        self.drag = drag
        self.edges = edges
        self.clearance = clearance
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
        avoidObstacles()
    }

    /// Apply a new clearance, layout or position at once, even while paused.
    /// This isn't an external move. Velocity and samples in flight stay valid.
    func avoidObstacles() {
        course = clearance.flatMap { field?.obstacles.course(clearance: $0, excluding: id) }
        guard let course, let position else { return }
        let point = SIMD2(Double(position.x), Double(position.y)) * course.size
        let clear = course.place(point)
        guard clear != point else { return }
        let next = clear / course.size
        self.position = UnitPoint(x: next.x, y: next.y)
        published = self.position
    }

    func advance(_ sample: SIMD2<Float>, size: CGSize, step: Double, now: Double) {
        guard let position, step > 0, step.isFinite, sample.x.isFinite, sample.y.isFinite,
              size.width > 0, size.height > 0 else { return }
        let coupling = drag.isFinite ? min(1, max(0, drag)) : 0.8
        let target = SIMD2<Double>(sample) * min(1, 540 / max(1, Double(length(sample))))
        let responseRate: Double = 3 + 57 * coupling
        let blend: Double = 1 - exp(-responseRate * step)
        velocity += (target - velocity) * blend
        let next: UnitPoint
        if let course {
            let start = SIMD2(Double(position.x), Double(position.y)) * course.size
            let end = course.advance(from: start, by: velocity * step, edges: edges) / course.size
            next = UnitPoint(x: end.x, y: end.y)
        } else {
            next = UnitPoint(x: edges.resolve(position.x + velocity.x * step / size.width),
                             y: edges.resolve(position.y + velocity.y * step / size.height))
        }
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
