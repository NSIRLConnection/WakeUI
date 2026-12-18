import Foundation

/// Positions are fractions of the court. Resolve angles and velocities in
/// points so that the same shot keeps its angle in a tall or a wide layout.
struct Rally {
    static let goal = 5

    struct Court {
        let world: PlayVector
        let radius: Double
        let length: Double
        let thickness: Double
        let inset: Double

        init(_ size: CGSize) {
            world = [max(1, size.width), max(1, size.height)]
            let unit = min(world.x, world.y)
            radius = min(14, unit * 0.024)
            length = world.x * 0.245
            thickness = min(19, unit * 0.038)
            inset = min(world.y * 0.146, 68)
        }

        var margin: Double { length * 0.5 / world.x }
        func paddleY(_ side: Int) -> Double { side == 0 ? inset : world.y - inset }
    }

    struct Flash {
        var location: PlayVector
        var age = 0.0
        var goal: Bool
        var side: Int
    }

    var score = [0, 0]
    var paddles = [0.5, 0.5]
    var target = [0.5, 0.5]
    var ball = PlayVector(repeating: 0.5)
    var velocity = PlayVector.zero
    private(set) var trail: [PlayVector] = []
    private var traceClock = 0.0
    var flash: Flash?
    var playing = false
    var hits = 0
    var winner: Int? { score.firstIndex(of: Self.goal) }
    private var wait = 0.0
    private var spin = 0.0
    private var time = 0.0
    private var serveIndex = 0

    mutating func start() {
        if winner != nil { self = Self() }
        playing = true
        wait = 0.2
    }

    mutating func update(_ dt: Double, court: Court, solo: Bool, autoplay: Bool) -> Flash? {
        if autoplay && !playing { start() }
        let slices = max(1, Int(ceil(dt * 180)))
        let tickDuration = dt / Double(slices)
        var event: Flash?
        for _ in 0..<slices {
            if let contact = tick(tickDuration, court, solo, autoplay) {
                flash = contact
                event = contact
            }
        }
        return event
    }

    private mutating func tick(_ dt: Double, _ court: Court, _ solo: Bool, _ autoplay: Bool) -> Flash? {
        if let old = flash {
            if old.age > (old.goal ? 0.95 : 0.36) { flash = nil } else { flash?.age += dt }
        }
        guard playing else { return nil }
        time += dt
        let world = court.world
        let scale = min(world.y, world.x * 2.1)
        let before = paddles
        for side in 0..<2 {
            let robot = autoplay || (solo && side == 0)
            if robot {
                // Lead the approaching ball slightly, with tracking error that
                // grows during long rallies. Return to center on a retreat.
                let approaching = side == 0 ? velocity.y < 0 : velocity.y > 0
                let error = (0.065 + 0.012 * Double(min(hits, 9))) * sin(time * 2.9 + Double(side))
                let lead = 0.047 * velocity.x / world.x
                target[side] = approaching ? ball.x + lead + error : 0.5 + (ball.x - 0.5) * 0.4
            }
            let aim = min(1 - court.margin, max(court.margin, target[side]))
            let advance = (robot ? 0.82 : 2.5) * dt
            paddles[side] += min(advance, max(-advance, aim - paddles[side]))
        }

        if wait > 0 {
            wait = max(0, wait - dt)
            if wait == 0 {
                if winner != nil {
                    self = Self()
                    start()
                } else {
                    serveIndex += 1
                    let x = [0.4, -0.28, -0.46, 0.34][serveIndex % 4]
                    velocity = PlayVector(x, serveIndex.isMultiple(of: 2) ? 1 : -1).playUnit * (scale * 0.70)
                }
            }
            return nil
        }

        // Record the real path at a steady cadence across display rates.
        traceClock += dt
        if traceClock >= 1.0 / 90 {
            traceClock -= 1.0 / 90
            trail.append(ball)
            if trail.count > 11 { trail.removeFirst() }
        }
        velocity.x += spin * dt
        spin *= exp(-2.2 * dt)
        var next = ball * world + velocity * dt
        let r = court.radius
        var event: Flash?
        if next.x < r || next.x > world.x - r {
            next.x = next.x < r ? 2 * r - next.x : 2 * (world.x - r) - next.x
            velocity.x *= -1
            spin *= -0.62
            event = Flash(location: next / world, goal: false, side: velocity.y > 0 ? 0 : 1)
        }

        let side = velocity.y < 0 ? 0 : 1
        let sign = side == 0 ? 1.0 : -1.0
        let contactY = court.paddleY(side) + sign * (court.thickness / 2 + r)
        let offset = (next.x - paddles[side] * world.x) / (court.length / 2 + r * 0.75)
        if (ball.y * world.y - contactY) * sign >= 0, (next.y - contactY) * sign <= 0, abs(offset) <= 1 {
            hits += 1
            let speed = min(1.45 * scale, velocity.playLength * 1.067)
            let swing = (paddles[side] - before[side]) / max(dt, 0.0001)
            let angle = min(1.1, max(-1.1, offset * 0.98 + swing * 0.15))
            velocity = PlayVector(sin(angle), sign * cos(angle)) * speed
            spin = swing * scale * 0.44
            next.y = 2 * contactY - next.y
            event = Flash(location: next / world, goal: false, side: side)
        }
        if next.y < -r || next.y > world.y + r {
            score[1 - side] += 1
            hits = 0
            velocity = .zero
            trail.removeAll(keepingCapacity: true)
            spin = 0
            ball = PlayVector(repeating: 0.5)
            wait = 1.05
            if winner != nil && !autoplay { playing = false }
            return Flash(location: [next.x / world.x, Double(side)], goal: true, side: 1 - side)
        }
        ball = next / world
        return event
    }
}
