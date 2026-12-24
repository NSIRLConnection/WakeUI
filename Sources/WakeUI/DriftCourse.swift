import Foundation

/// Geometric obstacles in container points. Rebuilt when the layout changes,
/// so an ordinary frame only reads them.
struct DriftObstacles: Equatable, Sendable {
    var size: CGSize = .zero
    var outlines: [DriftOutline] = []

    init() {}

    init(size: CGSize, elements: [FluidElement]) {
        self.size = size
        outlines = elements.prefix(FlowFrame.maximumBodies).compactMap(DriftOutline.init)
    }

    /// A view that is both a drifter and an obstacle must not avoid itself.
    func course(clearance: CGFloat, excluding drifter: UUID) -> DriftCourse? {
        let others = outlines.filter { $0.drifter != drifter }
        guard !others.isEmpty, size.width > 0, size.height > 0 else { return nil }
        return DriftCourse(size: SIMD2(Double(size.width), Double(size.height)), outlines: others,
                           clearance: clearance.isFinite ? max(0, Double(clearance)) : 0)
    }
}

/// A rounded box stored as its core rectangle and the radius around that core.
/// Growing the radius gives the exact curve at a fixed distance from the edge.
struct DriftOutline: Equatable, Sendable {
    let drifter: UUID?
    let center: SIMD2<Double>
    let core: SIMD2<Double>
    let radius: Double
    private let x: SIMD2<Double>  // Local axes in screen space.
    private let y: SIMD2<Double>

    init?(_ element: FluidElement) {
        guard element.kind == .obstacle else { return nil }
        drifter = element.drifter
        center = SIMD2(Double(element.frame.midX), Double(element.frame.midY))
        radius = Double(element.radius)
        let half = SIMD2(Double(element.frame.width), Double(element.frame.height)) / 2
        core = pointwiseMax(half - radius, .zero)
        x = SIMD2(Double(element.basis.x), Double(element.basis.y))
        y = SIMD2(Double(element.basis.z), Double(element.basis.w))
    }

    private func local(_ point: SIMD2<Double>) -> SIMD2<Double> {
        let delta = point - center
        let determinant = x.x * y.y - x.y * y.x
        return SIMD2(y.y * delta.x - y.x * delta.y, x.x * delta.y - x.y * delta.x) / determinant
    }

    private func screen(_ point: SIMD2<Double>) -> SIMD2<Double> {
        center + x * point.x + y * point.y
    }

    /// Distance from the edge to a point outside, negative inside.
    func distance(to point: SIMD2<Double>) -> Double {
        let p = local(point)
        let q = pointwiseMax(p, -p) - core
        return pointwiseMax(q, .zero).length + min(max(q.x, q.y), 0) - radius
    }

    /// The closest point at this distance from the edge.
    func exit(from point: SIMD2<Double>, clearance: Double) -> SIMD2<Double> {
        let reach = radius + clearance
        let p = local(point)
        let anchor = pointwiseMin(pointwiseMax(p, -core), core)
        let offset = p - anchor
        if offset.length > 0 { return screen(anchor + offset * (reach / offset.length)) }
        // Inside the core. Leave through the nearer side.
        let room = core - pointwiseMax(p, -p)
        var side = p
        if room.x < room.y {
            side.x = p.x < 0 ? -core.x - reach : core.x + reach
        } else {
            side.y = p.y < 0 ? -core.y - reach : core.y + reach
        }
        return screen(side)
    }

    /// Walk once around the outline at this distance, with progress in 0..<1.
    func rim(_ progress: Double, clearance: Double) -> SIMD2<Double> {
        let reach = radius + clearance
        let arc = reach * .pi / 2
        var rest = progress * 4 * (core.x + core.y + arc)
        // Each quarter runs along one side, then turns its corner.
        var normal = SIMD2<Double>(1, 0)
        for quarter in 0..<4 {
            let along = SIMD2(-normal.y, normal.x)
            let side = quarter.isMultiple(of: 2) ? core.y : core.x
            let face = quarter.isMultiple(of: 2) ? core.x : core.y
            if rest < 2 * side {
                let edge: SIMD2<Double> = normal * (face + reach)
                return screen(edge + along * (rest - side))
            }
            rest -= 2 * side
            if rest < arc || quarter == 3 {
                let turn = reach > 0 ? rest / reach : 0
                let corner: SIMD2<Double> = normal * face + along * side
                let across: SIMD2<Double> = normal * cos(turn)
                let around: SIMD2<Double> = along * sin(turn)
                return screen(corner + (across + around) * reach)
            }
            rest -= arc
            normal = along
        }
        return center
    }
}

/// Moves a center through one container while keeping it clear of obstacles.
/// This is a constraint on position only. It never changes the current.
struct DriftCourse {
    let size: SIMD2<Double>
    let outlines: [DriftOutline]
    let clearance: Double

    // Come to rest just past the limit so rounding can't count as contact.
    private static let slack = 0.25

    /// The obstacle a center at this point intrudes on most, if any.
    func contact(at point: SIMD2<Double>) -> DriftOutline? {
        var nearest = clearance
        var result: DriftOutline?
        for outline in outlines {
            let distance = outline.distance(to: point)
            if distance < nearest {
                nearest = distance
                result = outline
            }
        }
        return result
    }

    /// Push out of each contact in turn. A gap narrower than the drifter has
    /// no answer nearby, so give up after a few rounds.
    private func settle(_ point: SIMD2<Double>) -> SIMD2<Double>? {
        var p = point
        for _ in 0..<12 {
            p = pointwiseMin(pointwiseMax(p, .zero), size)
            guard let hit = contact(at: p) else { return p }
            p = hit.exit(from: p, clearance: clearance + Self.slack)
        }
        return nil
    }

    /// Place a center after an obstacle, the layout or the app moved it. If no
    /// part of the container has room, it stays where it is.
    func place(_ point: SIMD2<Double>) -> SIMD2<Double> {
        if let p = settle(point) { return p }
        var best: (point: SIMD2<Double>, distance: Double)?
        for outline in outlines {
            for i in 0..<64 {
                let p = outline.rim(Double(i) / 64, clearance: clearance + Self.slack)
                guard p.x >= 0, p.y >= 0, p.x <= size.x, p.y <= size.y else { continue }
                let distance = (p - point).length
                if distance < best?.distance ?? .infinity, contact(at: p) == nil { best = (p, distance) }
            }
        }
        return best?.point ?? point
    }

    func advance(from start: SIMD2<Double>, by travel: SIMD2<Double>,
                 edges: FluidDriftEdges) -> SIMD2<Double> {
        // Short steps stop a fast drifter from crossing a thin obstacle.
        let count = max(1, min(256, (travel.length / 4).rounded(.up)))
        let step = travel / count
        var p = start
        for _ in 0..<Int(count) {
            let next = p + step
            let inside = SIMD2(edges.resolve(next.x / size.x), edges.resolve(next.y / size.y)) * size
            if contact(at: inside) == nil {
                p = inside
            } else if (inside - next).length > step.length + 0.001 {
                p = place(inside)  // Wrapped onto an obstacle at the other edge.
            } else {
                p = slide(from: p, by: step)
            }
        }
        return p
    }

    /// Follow the outline instead of entering it. Without room, wait there.
    private func slide(from p: SIMD2<Double>, by step: SIMD2<Double>) -> SIMD2<Double> {
        guard let hit = contact(at: p + step) else { return settle(p + step) ?? p }
        let outward = hit.exit(from: p, clearance: clearance + 1) - p
        let normal = outward.length > 0 ? outward / outward.length : SIMD2(0, -1)
        let tangent = SIMD2(-normal.y, normal.x)
        var along = (step * tangent).sum()
        // A head-on approach leaves no motion along the edge and would stall.
        // Keep some speed, toward the side the drifter is already on.
        let minimum = step.length * 0.4
        if abs(along) < minimum, (step * normal).sum() < 0 {
            let offset = ((p - hit.center) * tangent).sum()
            let side = abs(along) > step.length * 0.01 ? along : offset
            along = side < 0 ? -minimum : minimum
        }
        // Two obstacles can each push toward the other. Rest between them
        // instead of rattling back upstream.
        guard let next = settle(p + tangent * along), ((next - p) * step).sum() > -0.001 else { return p }
        return next
    }
}

private extension SIMD2<Double> {
    var length: Double { (self * self).sum().squareRoot() }
}
