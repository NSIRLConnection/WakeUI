import SwiftUI
import WakeUI

private struct BinaryStars {
    struct Star {
        let system: Int
        let radius: Double
        let angle: Double
        let brightness: Int
        var shift = PlayVector.zero
        var velocity = PlayVector.zero
        var point = PlayVector.zero
    }

    static let home = [PlayVector(0.34, 0.34), PlayVector(0.66, 0.66)]
    var cores = home
    var target = home
    var fingers = [ObjectIdentifier: Int]()
    var joined = false
    var merging = false
    var time = 0.0
    var fusion = 0.0
    var stars: [Star] = Self.disk()

    private static func disk() -> [Star] {
        // Deterministic initial positions let paused and moving versions share
        // the same star chart. Dense, warm centers have wider scattered halos.
        var seed = UInt64(318)
        func sample() -> Double {
            seed = seed &* 6364136223846793005 &+ 1
            return Double(seed >> 32) / 4294967296
        }
        var particles: [Star] = []
        for i in 0..<3100 {
            let r = pow(sample(), 1.46) * 0.44 + 0.006
            let orbit = sample() * .pi * 2
            let jitter = i % 11 == 0 ? 2 : (i % 4 == 0 ? 1 : 0)
            particles.append(Star(system: i%2, radius: r, angle: orbit, brightness: jitter))
        }
        return particles
    }

    mutating func contact(_ id: ObjectIdentifier, _ phase: UITouch.Phase, _ point: PlayVector, in size: CGSize) {
        if phase == .ended || phase == .cancelled {
            fingers.removeValue(forKey: id)
            return
        }
        let world = PlayVector(play: size)
        if phase == .began {
            let pending = cores.indices.filter { !fingers.values.contains($0) }
            fingers[id] = pending.min {
                (cores[$0] * world - point).playLength < (cores[$1] * world - point).playLength
            }
        }
        guard let center = fingers[id] else { return }
        let padding = PlayVector(0.035, min(0.30, 66 / max(1, size.height)))
        target[center] = (point / world).clamped(lowerBound: padding, upperBound: PlayVector(repeating: 1) - padding)
        joined = ((target[0] - target[1]) * world).playLength < min(size.width, size.height) * 0.16
    }

    mutating func toggle() {
        joined.toggle()
        target = joined ? [[0.48, 0.5], [0.52, 0.5]] : Self.home
    }

    mutating func step(_ dt: Double, in size: CGSize, cinema: Bool) -> Bool {
        let world = PlayVector(play: size)
        let unit = max(1, min(size.width, size.height))
        time += dt
        if cinema {
            let phase = 0.76 * time
            let delta = PlayVector(0.23 * cos(phase), 0.177 * cos(phase + 0.25))
            target = [PlayVector(repeating: 0.5) - delta, PlayVector(repeating: 0.5) + delta]
        }
        for i in cores.indices {
            cores[i] += (target[i] - cores[i]) * (1 - exp(-dt * 11))
        }
        let half = ((cores[0] + cores[1]) * 0.5) * world / unit
        let diff = (cores[1] - cores[0]) * world / unit
        let closeness = max(0, min(1, (0.48 - diff.playLength) / 0.38))
        fusion = closeness * closeness * (3 - 2 * closeness)
        let newBurst = !merging && fusion > 0.87
        if newBurst { merging = true }
        if fusion < 0.56 { merging = false }

        let axis = diff.playUnit
        let tilt = cos(time * 0.11 + 0.8) * 0.46
        let rotation = PlayVector(cos(tilt), sin(tilt))
        let origins = cores.map { $0 * world / unit }
        for i in stars.indices {
            var star = stars[i]
            let sign = star.system == 0 ? 1.0 : -1.0
            let r = star.radius
            // A slower pattern speed lets stars pass through three spiral
            // arms. Compress their angular spacing on entry to brighten each arm.
            let phase = 0.49 * time + 3.6 * log((r + 0.08) / 0.22)
            let drift = (0.49 / sqrt(r + 0.02) - 0.49) * time
            let q = star.angle + drift
            let orbit = phase + q - (star.brightness == 2 ? 0.11 : 0.306) * sin(3 * q)
            let base = PlayVector(cos(orbit), sin(orbit) * (0.62 + 0.12 * sign)) * r
            let rotated = PlayVector(base.x * rotation.x - base.y * rotation.y * sign,
                                     base.x * rotation.y * sign + base.y * rotation.x)
            let origin = origins[star.system]
            let shared = half - origin
            let relative = diff * sign - rotated - star.shift
            let pull = relative * (0.085 / (0.045 + relative.playLength * relative.playLength))
            let stretch = axis * (0.38 * (rotated.x * axis.x + rotated.y * axis.y))
            let displacement = (shared + stretch + pull) * fusion
            // Damped tidal displacement accelerates stars toward the companion.
            let acceleration = (displacement - star.shift) * 48 - star.velocity * 11
            star.velocity += acceleration * dt
            star.shift += star.velocity * dt
            star.point = (origin + rotated + star.shift) * unit
            stars[i] = star
        }
        return newBurst
    }
}

struct GalaxyScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    @Environment(\.showcasePaused) private var paused
    @State private var galaxy = BinaryStars()
    @State private var savedTargets: [PlayVector]?
    private let nebula = FluidConfiguration(
        palette: .init([0.07,0.13,0.48], [0.04,0.62,0.94], [0.72,0.22,0.94], [1,0.34,0.07]),
        speed: 38, turbulence: 0.95, direction: .up, respectsReduceMotion: false, style: .smoke)

    var body: some View {
        FluidReader { controller in
            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .bottom) {
                    FluidContainer(configuration: nebula, isPaused: paused) {
                        Color.black.opacity(0.47)
                        ForEach(0..<2, id: \.self) { i in
                            Color.clear.frame(width: 108, height: 108)
                                .fluidAttractor(strength: 2.7)
                                .position((galaxy.cores[i] * PlayVector(play: size)).playPoint)
                        }
                        StarDust(galaxy: galaxy)
                    }
                    PlayTouchPad { id, phase, p in
                        guard !paused && !cinematic else { return }
                        galaxy.contact(id, phase, PlayVector(play: p), in: size)
                    }
                    .allowsHitTesting(!cinematic && !paused)
                    .accessibilityHidden(true)
                    if !cinematic {
                        HStack(spacing: 14) {
                            Text("Drag both cores with two fingers")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(2).minimumScaleFactor(0.8)
                            Button(galaxy.joined ? "Separate" : "Merge",
                                   systemImage: galaxy.joined ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left") {
                                galaxy.toggle()
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(.indigo).font(.subheadline.weight(.semibold))
                            .fixedSize()
                            .accessibilityIdentifier("galaxyMerge")
                            .disabled(paused)
                        }
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 22).padding(.bottom, 14)
                    }
                }
                .onChange(of: size, initial: true) {
                    _ = galaxy.step(0, in: size, cinema: cinematic && !exporting)
                }
                .onChange(of: cinematic) {
                    galaxy.fingers.removeAll()
                    if cinematic {
                        savedTargets = galaxy.target
                    } else if let savedTargets {
                        galaxy.target = savedTargets
                        self.savedTargets = nil
                    }
                }
                .onChange(of: paused) { galaxy.fingers.removeAll() }
                .playFrames(in: size, paused: paused, cinematic: cinematic, fps: 40) { dt in
                    if galaxy.step(dt, in: size, cinema: cinematic && !exporting) {
                        let p = (galaxy.cores[0] + galaxy.cores[1]) * 0.5
                        controller.impulse(at: UnitPoint(x: p.x, y: p.y), mode: .vortex, strength: 3.7,
                                           radius: min(size.width, size.height) * 0.23)
                    }
                }
            }
        }
    }
}

private struct StarDust: View {
    let galaxy: BinaryStars

    var body: some View {
        Canvas { ctx, size in
            let unit = min(size.width, size.height)
            let colors: [Color] = [Color(red: 0.15, green: 0.65, blue: 1),
                                   Color(red: 1, green: 0.39, blue: 0.61)]
            ctx.blendMode = .plusLighter
            var paths = [Path](repeating: Path(), count: 6)
            for s in galaxy.stars {
                let point = s.point
                let r = [0.56, 0.96, 1.35][s.brightness] * min(1.75, unit/380)
                let tail = point - s.velocity * (unit * 0.024)
                let box = CGRect(x: point.x-r, y: point.y-r, width: 2*r, height: 2*r)
                let j = s.system * 3 + s.brightness
                paths[j].addEllipse(in: box)
                if s.velocity.playLength > 0.10 && s.brightness == 2 {
                    paths[j].move(to: point.playPoint)
                    paths[j].addLine(to: tail.playPoint)
                    paths[j].addLine(to: CGPoint(x: point.x+r, y: point.y+r))
                    paths[j].closeSubpath()
                }
            }
            let midpoint = (galaxy.cores[0] + galaxy.cores[1]) * 0.5
            for i in 0..<2 {
                let core = galaxy.cores[i]
                let light = core + (midpoint - core) * galaxy.fusion
                let center = (light * PlayVector(play: size)).playPoint
                for level in 0..<3 {
                    let color = [colors[i].opacity(0.73), colors[i], Color.white.opacity(0.89)][level]
                    ctx.fill(paths[i*3+level], with: .color(color))
                }
                func glow(_ radius: Double, _ stops: [Color]) {
                    let circle = Path(ellipseIn: CGRect(x: center.x-radius, y: center.y-radius,
                                                        width: radius*2, height: radius*2))
                    ctx.fill(circle, with: .radialGradient(Gradient(colors: stops), center: center,
                                                         startRadius: 0, endRadius: radius))
                }
                glow(unit * 0.40, [colors[i].opacity(0.83), colors[i].opacity(0.17), .clear])
                glow(unit * 0.119, [.white, colors[i].opacity(0.53), .clear])
                glow(unit * 0.044, [.white, .white.opacity(0.95), .clear])
            }
        }
        .accessibilityHidden(true)
    }
}
