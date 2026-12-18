import SwiftUI
import WakeUI

struct PongScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @State private var game = Rally()
    @State private var savedGame: Rally?
    @State private var solo = true
    @State private var touches = [ObjectIdentifier: Int]()
    private let colors = [Color(red: 1, green: 0.23, blue: 0.49), Color(red: 0.1, green: 0.96, blue: 1)]
    private let current = FluidConfiguration(
        palette: .init([1,0.15,0.35], [0.76,0.18,1], [0.24,0.41,1], [0.05,1,0.96]),
        speed: 94, turbulence: 0.42, direction: .right, respectsReduceMotion: false, style: .particles)

    var body: some View {
        VStack(spacing: 8) {
            FluidReader { controller in
                GeometryReader { geo in
                    let court = Rally.Court(geo.size)
                    ZStack {
                        FluidContainer(configuration: current, isPaused: paused) {
                            Color.black.opacity(0.28)
                            field(court)
                            trace(court)
                            ForEach(0..<2, id: \.self) { i in paddle(i, court) }
                            Circle()
                                .fill(.white)
                                .frame(width: court.radius * 2, height: court.radius * 2)
                                .shadow(color: colors[game.velocity.y > 0 ? 0 : 1], radius: 7)
                                .fluidEmitter(strength: 2.0)
                                .position((game.ball * court.world).playPoint)
                                .opacity(game.playing || cinematic ? 1 : 0)
                            if let flash = game.flash {
                                RallySparks(flash: flash, tint: colors[flash.side])
                            }
                        }
                        if !cinematic {
                            controls(court)
                            if !game.playing { startPanel(court) }
                        }
                    }
                    .playFrames(in: geo.size, paused: paused || (!cinematic && !game.playing && game.flash == nil),
                                cinematic: cinematic, fps: 60) { dt in
                        if let flash = game.update(dt, court: court, solo: solo, autoplay: cinematic) {
                            let p = flash.location
                            controller.impulse(at: UnitPoint(x: p.x, y: p.y), mode: flash.goal ? .vortex : .repel,
                                               strength: flash.goal ? 4 : 1.6, radius: flash.goal ? 125 : 48)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cinematic ? 0 : 24))
            .overlay {
                if !cinematic { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.22)) }
            }
            if !cinematic {
                HStack(spacing: 14) {
                    Picker("Players", selection: $solo) {
                        Text("Solo").tag(true)
                        Text("Versus").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: solo) { reset() }
                    Button("Reset", systemImage: "arrow.counterclockwise") { reset() }
                        .buttonStyle(.bordered).buttonBorderShape(.circle)
                        .labelStyle(.iconOnly).accessibilityIdentifier("pongReset")
                }
                .frame(maxWidth: 430).padding(.horizontal, 6)
                .disabled(paused)
            }
        }
        .padding(.top, cinematic ? 0 : 56)
        .padding(.horizontal, cinematic ? 0 : 12)
        .padding(.bottom, cinematic ? 0 : 6)
        .onChange(of: paused) { touches.removeAll() }
        .onChange(of: cinematic) {
            touches.removeAll()
            if cinematic {
                savedGame = game
            } else if let savedGame {
                game = savedGame
                self.savedGame = nil
            }
        }
    }

    private func reset() {
        touches.removeAll()
        game = Rally()
    }

    private func controls(_ court: Rally.Court) -> some View {
        PlayTouchPad { id, phase, point in
            if phase == .ended || phase == .cancelled {
                touches.removeValue(forKey: id)
                return
            }
            guard !paused && game.playing else { return }
            if phase == .began {
                let side = point.y < court.world.y / 2 ? 0 : 1
                guard !(solo && side == 0), !touches.values.contains(side) else { return }
                touches[id] = side
            }
            if let side = touches[id] { game.target[side] = point.x / court.world.x }
        }
        .allowsHitTesting(game.playing && !paused)
        .accessibilityHidden(true)
    }

    private func paddle(_ i: Int, _ court: Rally.Court) -> some View {
        Capsule()
            .fill(LinearGradient(colors: [.white, colors[i], colors[i]], startPoint: .top, endPoint: .bottom))
            .overlay { Capsule().strokeBorder(.white.opacity(0.65)) }
            .frame(width: court.length, height: court.thickness)
            .shadow(color: colors[i], radius: 9)
            .fluidObstacle(.roundedRectangle(cornerRadius: court.thickness / 2))
            .accessibilityElement()
            .accessibilityLabel(i == 0 ? "Rose paddle" : "Ice paddle")
            .accessibilityValue("\(Int(game.paddles[i] * 100)) percent")
            .accessibilityHidden(cinematic || (solo && i == 0))
            .accessibilityAdjustableAction { direction in
                guard !paused && game.playing else { return }
                let next = game.target[i] + (direction == .increment ? 0.1 : -0.1)
                game.target[i] = min(1 - court.margin, max(court.margin, next))
            }
            .position(x: game.paddles[i] * court.world.x, y: court.paddleY(i))
    }

    private func trace(_ court: Rally.Court) -> some View {
        let tint = colors[game.velocity.y > 0 ? 0 : 1]
        let trail = game.trail
        return Canvas { ctx, _ in
            ctx.blendMode = .plusLighter
            for index in trail.indices {
                let head = trail[index] * court.world
                let next = index + 1 < trail.count ? trail[index + 1] : game.ball
                let u = Double(index + 1) / Double(trail.count)
                let line = Path { path in
                    path.move(to: head.playPoint)
                    path.addLine(to: (next * court.world).playPoint)
                }
                ctx.stroke(line, with: .color(tint.opacity(u * u * 0.52)),
                           style: StrokeStyle(lineWidth: 1.2 * u * court.radius, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }

    private func field(_ court: Rally.Court) -> some View {
        ZStack {
            Path { path in
                let y = court.world.y / 2
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: court.world.x, y: y))
            }
            .stroke(.white.opacity(0.44), style: StrokeStyle(lineWidth: 1.35, dash: [4, 5]))
            Circle().stroke(.white.opacity(0.29), lineWidth: 1.25)
                .frame(width: min(court.world.x * 0.32, court.world.y * 0.32))
            ForEach(0..<2, id: \.self) { i in
                Text("\(game.score[i])")
                    .font(.system(size: min(court.world.y * 0.1, 60), weight: .black, design: .rounded))
                    .foregroundStyle(colors[i].opacity(0.92))
                    .shadow(color: .black, radius: 3)
                    .position(x: court.world.x * 0.12, y: court.world.y * (i == 0 ? 0.41 : 0.59))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rose \(game.score[0]), Ice \(game.score[1])")
        .accessibilityIdentifier("pongScore")
    }

    private func startPanel(_ court: Rally.Court) -> some View {
        VStack(spacing: 10) {
            if let winner = game.winner {
                Text(winner == 0 ? "Rose wins" : "Ice wins")
                    .foregroundStyle(colors[winner])
            } else {
                Text("First to \(Rally.goal)")
                Text(solo ? "Drag below the line to play" : "Drag on your half to play")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button(game.winner == nil ? "Serve" : "Play again", systemImage: "play.fill") {
                touches.removeAll()
                game.start()
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .tint(colors[1]).foregroundStyle(.black).font(.subheadline.bold())
            .accessibilityIdentifier("pongServe")
            .disabled(paused)
        }
        .font(.system(.headline, design: .rounded))
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: min(court.world.x * 0.68, 300))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 23))
    }
}

private struct RallySparks: View {
    let flash: Rally.Flash
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            let world = PlayVector(play: size)
            let origin = flash.location * world
            let u = min(1, flash.age / (flash.goal ? 0.95 : 0.36))
            let reach = min(size.width, size.height) * (flash.goal ? 0.82 : 0.17)
            let radius = (1 - exp(-3.4 * u)) * reach
            ctx.blendMode = .plusLighter
            ctx.opacity = 1 - u
            let rect = CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2)
            ctx.stroke(Path(ellipseIn: rect), with: .color(tint), lineWidth: 2)
            let rainbow: [Color] = [.mint, .orange, .pink, .indigo, .yellow, .cyan, .white]
            for i in 0..<(flash.goal ? 92 : 14) {
                let angle = Double(i) * 2.39996
                let axis = PlayVector(cos(angle), sin(angle))
                var p = origin + axis * (radius * (0.75 + 0.4 * sin(4.1 * angle)))
                p.y += u * u * reach * 0.25
                var path = Path()
                path.move(to: p.playPoint)
                path.addLine(to: (p + axis * ((flash.goal ? 17 : 8) * (1 - u))).playPoint)
                let color = flash.goal ? rainbow[i % rainbow.count] : tint
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}
