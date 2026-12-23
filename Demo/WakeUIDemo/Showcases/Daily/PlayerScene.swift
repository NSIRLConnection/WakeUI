import AVFoundation
import SwiftUI
import WakeUI

struct PlayerScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseExporting) private var exporting
    @State private var selected = LocalRecord.halcyon
    @State private var previewRecord: LocalRecord?
    @State private var player: AVAudioPlayer?
    @State private var requested = false
    @State private var elapsed = 0.0
    @State private var previewTime = 0.0
    @State private var unavailable = false

    private var record: LocalRecord { cinematic && !exporting ? previewRecord ?? selected : selected }
    private var playing: Bool { (requested || cinematic) && !paused }
    private var loadKey: LocalRecord? { requested && !paused && !cinematic ? record : nil }
    private var visualTime: Double { cinematic ? previewTime : elapsed }
    private var beat: Int { Int(visualTime / record.beatLength) }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let top: CGFloat = cinematic ? 0 : 52
            let height = max(120, geo.size.height - top)
            let side = min(wide ? height * 0.76 : geo.size.width * 0.72,
                           cinematic ? height * 0.69 : height * (wide ? 0.78 : 0.5), 410)
            FluidReader { proxy in
                FluidContainer(configuration: .init(palette: record.flowPalette,
                    speed: Double(record.bpm) * 1.4, turbulence: 0.8,
                    respectsReduceMotion: false, style: .silk), isPaused: paused) {
                    DailyShade()
                    let layout = wide && !cinematic ? AnyLayout(HStackLayout(spacing: 36))
                                                   : AnyLayout(VStackLayout(spacing: 22))
                    layout {
                        cover(side: side)
                        if !cinematic { transport(compact: height < 540) }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, top)
                }
                .onChange(of: beat) {
                    guard playing else { return }
                    let location = UnitPoint(x: wide && !cinematic ? 0.26 : 0.5,
                                             y: cinematic || wide ? 0.5 : 0.37)
                    proxy.impulse(at: location, mode: .repel, strength: 1.7, radius: side * 0.57)
                }
                .task(id: playing ? (cinematic ? 2 : 1) : 0) {
                    guard playing else { return }
                    var last = CACurrentMediaTime()
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                        guard !Task.isCancelled else { return }
                        let now = CACurrentMediaTime()
                        if cinematic {
                            previewTime += now - last
                            if !exporting && previewTime > record.beatLength * 6 {
                                previewRecord = record.advanced(by: 1)
                                previewTime = 0
                            }
                        } else if let player {
                            elapsed = player.currentTime
                            if !player.isPlaying { requested = false }
                        }
                        last = now
                    }
                }
            }
        }
        .task(id: loadKey) { if loadKey != nil && player == nil { await prepare() } }
        .onChange(of: paused) { if paused { stop() } }
        .onChange(of: cinematic) {
            stop()
            previewRecord = nil
            previewTime = 0
        }
        .onDisappear { stop(); player = nil }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func cover(side: CGFloat) -> some View {
        let phase = visualTime / record.beatLength
        let bump = playing ? exp(-8 * (phase - floor(phase))) : 0
        return RecordSleeve(record: record).equatable()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.26)))
            .shadow(color: .black.opacity(0.52), radius: 23, y: 12)
            .fluidObstacle(.roundedRectangle(cornerRadius: 14))
            .scaleEffect(1 + 0.028 * bump)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(record.title)
            .accessibilityIdentifier("previewSong")
            .accessibilityHidden(!cinematic)
    }

    private func transport(compact: Bool) -> some View {
        VStack(spacing: compact ? 10 : 17) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.title).font(.system(size: compact ? 25 : 31, weight: .bold, design: .rounded))
                        .accessibilityIdentifier("dailySong")
                    Text(unavailable ? "Audio unavailable" : "WakeUI Originals")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(record.bpm) BPM").font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.white.opacity(0.1), in: Capsule())
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            VStack(spacing: 0) {
                Slider(value: Binding(get: { min(record.duration, elapsed) }, set: {
                    elapsed = $0
                    player?.currentTime = $0
                }), in: 0...record.duration)
                .tint(Color(daily: record.artwork.middleEnd))
                .accessibilityLabel("Track position")
                HStack {
                    Text(timestamp(elapsed))
                    Spacer()
                    Image(systemName: "repeat.1")
                    Spacer()
                    Text(timestamp(record.duration))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: compact ? 20 : 34) {
                Button("Previous loop", systemImage: "backward.end.fill") { select(-1) }
                    .buttonStyle(DailyRound(color: .clear))
                    .accessibilityIdentifier("dailyPrevious")
                Button(requested ? "Pause music" : "Play music",
                       systemImage: requested ? "pause.fill" : "play.fill") {
                    if requested { stop() }
                    else {
                        requested = true
                        if let player { start(player) }
                    }
                }
                .buttonStyle(DailyRound(diameter: compact ? 58 : 70, color: .white, ink: .black))
                .disabled(paused)
                .accessibilityIdentifier("dailyPlay")
                Button("Next loop", systemImage: "forward.end.fill") { select(1) }
                    .buttonStyle(DailyRound(color: .clear))
                    .accessibilityIdentifier("dailyNext")
            }
        }
        .frame(maxWidth: 386)
        .padding(18)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 24))
    }

    private func timestamp(_ t: Double) -> String {
        String(format: "%d:%02d", Int(t)/60, Int(t)%60)
    }

    private func select(_ delta: Int) {
        player?.stop()
        player = nil
        elapsed = 0
        unavailable = false
        selected = selected.advanced(by: delta)
    }

    private func stop() {
        requested = false
        player?.pause()
    }

    private func prepare() async {
        let track = record
        let generation = Task.detached(priority: .userInitiated) { try OriginalLoops.render(track) }
        do {
            let audio = try await withTaskCancellationHandler {
                try await generation.value
            } onCancel: { generation.cancel() }
            guard !Task.isCancelled, requested, !paused, !cinematic, track == record else { return }
            try AVAudioSession.sharedInstance().setCategory(.ambient)
            let newPlayer = try AVAudioPlayer(data: audio)
            newPlayer.numberOfLoops = -1
            newPlayer.currentTime = elapsed
            player = newPlayer
            start(newPlayer)
        } catch {
            if !Task.isCancelled && track == record { unavailable = true; stop() }
        }
    }

    private func start(_ player: AVAudioPlayer) {
        unavailable = !player.play()
        if unavailable { requested = false }
    }
}

private extension LocalRecord {
    func advanced(by delta: Int) -> Self {
        let count = Self.allCases.count
        return Self.allCases[(rawValue + delta + count) % count]
    }

    // The four ink colors of each procedural print also color its current.
    var flowPalette: FluidPalette {
        let cover = artwork
        return FluidPalette(cover.middleStart, cover.middleEnd, cover.end, cover.start)
    }
}

private struct RecordSleeve: View, Equatable {
    let record: LocalRecord

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            let colors = record.artwork.dailyColors
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { g, size in
                    let center = CGPoint(x: s * 0.54, y: s * 0.42)
                    for i in 0..<19 {
                        let r = s * (0.18 + 0.018 * CGFloat(i))
                        let ring = Path(ellipseIn: CGRect(x: center.x-r, y: center.y-r, width: 2*r, height: 2*r))
                        g.stroke(ring, with: .color(.white.opacity(0.24)), lineWidth: 0.65)
                    }
                    let disk = Path(ellipseIn: CGRect(x: s * 0.31, y: s * 0.19, width: s * 0.46, height: s * 0.46))
                    g.fill(disk, with: .linearGradient(Gradient(colors: [.white, colors[2]]),
                           startPoint: .zero, endPoint: center))
                    if record == .tide {
                        g.fill(Path(ellipseIn: CGRect(x: s*0.4, y: s*0.17, width: s*0.35, height: s*0.35)),
                               with: .color(colors[0]))
                    }
                    for i in 0..<18 {
                        var ridge = Path()
                        let progress = CGFloat(i) / 18
                        let baseline = s * (0.45 + progress * 0.46)
                        ridge.move(to: CGPoint(x: 0, y: s))
                        for x in 0...96 {
                            let f = CGFloat(x)/96
                            let phase = f * CGFloat(6 + 3 * record.rawValue) - progress * 3.6
                            let y = baseline + s * 0.12 * sin(phase) + s * 0.035 * sin(2.8 * phase + progress)
                            ridge.addLine(to: CGPoint(x: s*f, y: y))
                        }
                        ridge.addLine(to: CGPoint(x: s, y: s))
                        let tint = colors[i < 6 ? 1 : 0]
                        g.fill(ridge, with: .color(tint))
                        g.fill(ridge, with: .color(.black.opacity(0.64 * progress)))
                        g.stroke(ridge, with: .color(colors[2].opacity(0.85)), lineWidth: 1)
                    }
                }
                VStack(alignment: .leading) {
                    HStack {
                        Image(systemName: "waveform")
                        Spacer()
                        Text("W / 0\(record.rawValue+1)").monospaced()
                    }
                    .font(.system(size: s * 0.045, weight: .medium))
                    Spacer()
                    Text(record.title.uppercased())
                        .font(.system(size: s * 0.088, weight: .light))
                        .tracking(s * 0.012)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white).padding(s * 0.065)
            }
        }
    }
}
