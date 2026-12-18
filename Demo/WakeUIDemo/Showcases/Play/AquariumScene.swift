import SwiftUI
import WakeUI

struct PondFish: Identifiable {
    let id: Int
    var location: PlayVector
    var heading: Double
    var phase: Double
    var speed = 0.0
    var turn = 0.0
    var tailBeat = 0.0
    var course = 0.0

    var direction: PlayVector { [cos(heading), sin(heading)] }

    func length(in size: CGSize) -> Double {
        let base = min(475, min(size.width, size.height))
        return base * [0.47, 0.34, 0.395][id]
    }

    // The actual tail tip drives the wake, displaced from the direction of travel.
    @MainActor func wake(in size: CGSize) -> PlayVector {
        let across = PlayVector(-direction.y, direction.x)
        let q = KoiArt(fish: self, length: length(in: size)).tailOffset
        return location * PlayVector(play: size) + (direction * q.x + across * q.y) * length(in: size)
    }
}

private struct Pond {
    var fish: [PondFish] = [
        PondFish(id: 0, location: [0.39, 0.48], heading: -1.12, phase: 0.2, course: 3.5),
        PondFish(id: 1, location: [0.68, 0.28], heading: 0.6, phase: 1.8, course: 5.8),
        PondFish(id: 2, location: [0.61, 0.72], heading: 2.58, phase: 3.6, course: 1.4)
    ]
    var age = 0.0
    var food: PlayVector?
    var lastFeed = -30.0
    var feeds = 0

    mutating func feed(_ point: PlayVector) {
        food = point.clamped(lowerBound: .init(repeating: 0.03), upperBound: .init(repeating: 0.97))
        lastFeed = age
        feeds += 1
    }

    @MainActor mutating func step(_ dt: Double, in size: CGSize, controller: FluidController, cinema: Bool) {
        age += dt
        if food != nil, age - lastFeed > 4.5 { food = nil }
        let world = PlayVector(play: size)
        let old = fish
        for i in fish.indices {
            var f = old[i]
            let pos = f.location * world
            let length = f.length(in: size)
            let pad = PlayVector(length * 0.48, min(length * 0.48 + (cinema ? 0 : 42), size.height * 0.41))
            f.course += dt * (0.31 + 0.045 * Double(i))
            let margin = (world - pad * 2) * 0.34
            let path = PlayVector(cos(f.course), sin(f.course * 1.09)) * margin
            var target = world * 0.5 + path
            if let food {
                // Each koi approaches a slightly different side of the food.
                let offset = Double(i) * .pi * 2 / 3 + (age - lastFeed) * 0.74
                target = food * world + PlayVector(cos(offset), sin(offset)) * length * 0.27
            }
            let delta = target - pos
            var desired = delta.playUnit
            // Local separation combined with a weak alignment force.
            for other in old where other.id != i {
                let gap = pos - other.location * world
                let clearance = (length + other.length(in: size)) * 0.337
                let proximity = max(0, 1 - gap.playLength / clearance)
                desired += gap.playUnit * (2.6 * proximity)
                if food == nil { desired += other.direction * 0.095 }
            }
            // Begin banking before the fish reaches a wall. The hard bounds
            // guard against resizing or a sharp turn close to an edge.
            for axis in 0..<2 {
                let distance = pad[axis] + length * 0.21
                let low = max(0, (distance - pos[axis]) / (length * 0.23))
                let high = max(0, (distance + pos[axis] - world[axis]) / (length * 0.23))
                desired[axis] += 1.7 * (low - high)
            }
            let angle = atan2(desired.y, desired.x) - f.heading
            let arc = atan2(sin(angle), cos(angle))
            let amount = min(1, max(-1, arc * 1.12))
            f.turn += (amount - f.turn) * min(1, dt * 5.3)
            f.heading += f.turn * (food == nil ? 1.65 : 2.45) * dt
            let cruise = food == nil ? 0.39 + 0.08 * cos(f.phase) : min(0.84, 0.16 + delta.playLength / length)
            f.speed += (cruise * length - f.speed) * min(1, dt * 2)
            // Body waves accelerate with thrust and banking.
            f.phase += dt * (3.8 + 5 * f.speed / length + abs(f.turn))
            let edge = PlayVector(repeating: length * 0.23)
            let next = (pos + f.direction * f.speed * dt).clamped(lowerBound: edge, upperBound: world - edge)
            f.location = next / world
            f.tailBeat -= dt
            if f.tailBeat <= 0 {
                let tip = f.wake(in: size)
                let across = PlayVector(-f.direction.y, f.direction.x)
                let v = across * (210 * cos(f.phase - 5.6)) - f.direction * 175
                controller.impulse(at: tip.playLocation(in: size), mode: .stir, strength: 0.52,
                                   radius: length * 0.155, velocity: CGVector(dx: v.x, dy: v.y))
                f.tailBeat = 0.15 + 0.018 * Double(i)
            }
            fish[i] = f
        }
    }
}

struct AquariumScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @State private var pond = Pond()

    private let water = FluidConfiguration(
        palette: FluidPalette([0.05,0.19,0.47], [0.02,0.65,0.76], [0.08,0.89,0.82], [0.02,0.3,0.7]),
        speed: 42, turbulence: 0.75, direction: .down, respectsReduceMotion: false, style: .ink)

    var body: some View {
        FluidReader { controller in
            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .bottom) {
                    FluidContainer(configuration: water, isPaused: paused) {
                        LinearGradient(colors: [.black.opacity(0.20), .black.opacity(0.05), .black.opacity(0.36)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        PondLight(time: pond.age, food: pond.food, elapsed: pond.age - pond.lastFeed)
                        ForEach(pond.fish) { fish in
                            KoiArt(fish: fish, length: fish.length(in: size))
                                // Keep the contour's origin tracking every frame,
                                // staggering the expensive silhouette snapshots.
                                .fluidContour(id: Int(pond.age * 8 + Double(fish.id) / 3))
                                .shadow(color: .black.opacity(0.42), radius: 6, x: 1, y: 9)
                                .position((fish.location * PlayVector(play: size)).playPoint)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        guard !paused else { return }
                        feed(PlayVector(play: point) / PlayVector(play: size), controller)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Three koi. Feed the school")
                    .accessibilityValue("Feedings \(pond.feeds)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("pond")
                    .accessibilityAction { if !paused { feed([0.5, 0.5], controller) } }

                    if !cinematic {
                        PlayHint(symbol: "hand.tap", text: "Tap the water to feed the koi")
                            .padding(.bottom, 16)
                    }
                }
                .playFrames(in: size, paused: paused, cinematic: cinematic, fps: 40) { dt in
                    pond.step(dt, in: size, controller: controller, cinema: cinematic)
                }
            }
        }
    }

    private func feed(_ point: PlayVector, _ controller: FluidController) {
        pond.feed(point)
        controller.impulse(at: UnitPoint(x: point.x, y: point.y), mode: .repel, strength: 1.1, radius: 39)
    }
}

private struct PondLight: View {
    let time: Double
    let food: PlayVector?
    let elapsed: Double

    var body: some View {
        Canvas { ctx, size in
            for i in 0..<74 {
                let k = Double(i)
                let x = (k * 0.618).truncatingRemainder(dividingBy: 1) * size.width + 5 * sin(time * 0.7 + k)
                let y = (k * 0.756 + time * (0.015 + 0.002 * Double(i%8))).truncatingRemainder(dividingBy: 1)
                let r = i.isMultiple(of: 5) ? 2.4 : 0.97
                let mote = Path(ellipseIn: CGRect(x: x-r, y: y * size.height-r, width: 2*r, height: 2*r))
                if i.isMultiple(of: 5) { ctx.stroke(mote, with: .color(.white.opacity(0.32)), lineWidth: 0.65) }
                else { ctx.fill(mote, with: .color(.white.opacity(0.35))) }
            }
            guard let food else { return }
            ctx.translateBy(x: food.x * size.width, y: food.y * size.height)
            for i in 0..<3 {
                let t = (elapsed - Double(i) * 0.21) / 1.5
                guard t > 0 && t < 1 else { continue }
                let r = 95 * sqrt(t)
                ctx.stroke(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r)),
                           with: .color(.white.opacity(0.6 * (1-t))), lineWidth: 1.5 - t)
            }
            for i in 0..<13 {
                let k = Double(i)
                let a = k * 2.4 + elapsed * 0.36
                let r = (7 + k * 1.74) * min(1, elapsed * 2.2)
                let d = max(0, min(4.8, (4.5 - elapsed - k * 0.15) * 5.4))
                let bit = CGRect(x: r * cos(a), y: r * sin(a), width: d, height: d)
                ctx.fill(Path(ellipseIn: bit), with: .color(.orange))
                ctx.stroke(Path(ellipseIn: bit), with: .color(.white.opacity(0.75)), lineWidth: 0.9)
            }
        }
        .allowsHitTesting(false)
    }
}
