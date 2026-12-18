import SwiftUI
import WakeUI

/// Each tile opens its own interactive flow. The home screen and the detail
/// use the same container, so the user's drag continues into the transition.
private struct LensApp {
    let name: String
    let symbol: String
    let tint: Color
    let style: FluidStyle
    let palette: FluidPalette
    let interaction: FluidInteraction
    let direction: FluidConfiguration.Direction

    init(_ name: String, _ symbol: String, _ tint: Color, _ style: FluidStyle,
         _ palette: FluidPalette, _ interaction: FluidInteraction, _ direction: FluidConfiguration.Direction) {
        self.name = name
        self.symbol = symbol
        self.tint = tint
        self.style = style
        self.palette = palette
        self.interaction = interaction
        self.direction = direction
    }

    static let catalog = [
        LensApp("Tide", "water.waves", .cyan, .silk, .tide, .stir, .right),
        LensApp("Bloom", "camera.macro", .pink, .ink, .ember, .inject, .up),
        LensApp("Orbit", "globe.americas.fill", .indigo, .particles, .aurora, .vortex, .left),
        LensApp("Drift", "wind", .mint, .filaments, .tide, .stir, .up),
        LensApp("Solar", "sun.max.fill", .orange, .topographic, .ember, .repel, .right),
        LensApp("Haze", "cloud.fog.fill", .blue, .smoke, .aurora, .vortex, .left),
        LensApp("Dune", "mountain.2.fill", .yellow, .silk, .ember, .stir, .down),
        LensApp("Delta", "triangle.fill", .purple, .topographic, .aurora, .vortex, .up),
        LensApp("Reef", "leaf.fill", .green, .ink, .tide, .inject, .left),
        LensApp("Mist", "drop.fill", .teal, .smoke, .tide, .repel, .down),
        LensApp("Spark", "sparkles", .red, .particles, .ember, .inject, .up),
        LensApp("Luna", "moon.stars.fill", .purple, .filaments, .aurora, .repel, .left)
    ]
}

private struct LensGrid {
    let centers: [CGPoint]
    let tile: CGFloat
    let labels: Bool

    init(size: CGSize, cinema: Bool) {
        let wide = size.width > size.height
        let cols = wide ? 6 : 3
        let rows = LensApp.catalog.count / cols
        let top: CGFloat = cinema ? 0 : 60
        let bottom: CGFloat = cinema ? 0 : 64
        let dx = min(175, (size.width - 20) / CGFloat(cols))
        let dy = min(165, max(1, size.height - top - bottom) / CGFloat(rows))
        labels = dy > 80
        tile = max(1, min(100, min(dx * 0.68, dy - (labels ? 29 : 10))))
        centers = LensApp.catalog.indices.map { i in
            let x = CGFloat(i % cols) - CGFloat(cols - 1) * 0.5
            let y = CGFloat(i / cols) - CGFloat(rows - 1) * 0.5
            return CGPoint(x: size.width * 0.5 + x * dx, y: (size.height + top - bottom) * 0.5 + y * dy)
        }
    }

    func destination(_ point: CGPoint) -> Int? {
        centers.firstIndex { hypot(point.x - $0.x, point.y - $0.y) < tile * 0.7 }
    }
}

struct LauncherScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    @Environment(\.showcasePaused) private var paused
    @State private var order = Array(LensApp.catalog.indices)
    @State private var lifted: Int?
    @State private var finger = CGPoint.zero
    @State private var opened: Int?
    @State private var speed = 120.0
    @State private var elapsed = 0.0
    @Namespace private var gridSpace

    private var app: LensApp? { cinematic && !exporting ? nil : opened.map { LensApp.catalog[$0] } }
    private var flow: FluidConfiguration {
        FluidConfiguration(palette: app?.palette ?? .aurora, speed: app == nil ? 76 : speed, turbulence: 0.68,
                           direction: app?.direction ?? .right, respectsReduceMotion: false, style: app?.style ?? .silk)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let grid = LensGrid(size: size, cinema: cinematic)
            FluidReader { controller in
                FluidContainer(configuration: flow, isPaused: paused) {
                    if let app {
                        if !cinematic {
                            panel(app, controller: controller, size: size)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        } else {
                            Color.clear
                        }
                    } else {
                        ForEach(LensApp.catalog.indices, id: \.self) { index in
                            tile(index, grid, size, controller)
                        }
                        if !cinematic {
                            VStack {
                                Spacer()
                                PlayHint(symbol: "hand.draw", text: "Tap to open  ·  Drag to rearrange")
                                    .padding(.horizontal).padding(.bottom, 12)
                            }
                            .allowsHitTesting(false)
                        }
                    }
                }
                .coordinateSpace(name: gridSpace)
                .fluidBackdrop(Self.wallpaper, refraction: 0.9, reveal: app == nil ? 1 : 0)
                .fluidInteraction(app?.interaction ?? .stir, strength: app == nil ? 0.9 : 2.6)
                .playFrames(in: size, paused: paused || !cinematic, cinematic: cinematic, fps: 30) { dt in
                    elapsed += dt
                    let t = elapsed.truncatingRemainder(dividingBy: 4) / 4
                    if t < dt / 4 {
                        let index = Int(elapsed / 4) % order.count
                        controller.impulse(at: PlayVector(play: grid.centers[index]).playLocation(in: size),
                                           mode: .vortex, strength: 2.4, radius: grid.tile)
                    }
                }
            }
            .onChange(of: size) { lifted = nil }
            .onChange(of: paused) { lifted = nil }
            .onChange(of: cinematic) { lifted = nil }
        }
    }

    private func tile(_ i: Int, _ grid: LensGrid, _ size: CGSize, _ controller: FluidController) -> some View {
        let item = LensApp.catalog[i]
        let slot = order.firstIndex(of: i) ?? i
        let center = grid.centers[slot]
        let position = lifted == i ? finger : center
        let phase = elapsed * 1.8 - Double(slot) * 0.97
        let dx = cinematic ? cos(phase) * grid.tile * 0.18 : 0
        let dy = cinematic ? sin(phase) * grid.tile * 0.18 : 0
        let touch = DragGesture(minimumDistance: 8, coordinateSpace: .named(gridSpace))
            .onChanged { drag in
                guard lifted == nil || lifted == i else { return }
                lifted = i
                finger = CGPoint(x: min(size.width, max(0, drag.location.x)),
                                 y: min(size.height, max(54, drag.location.y)))
                if let target = grid.destination(finger) { move(i, to: target) }
            }
            .exclusively(before: TapGesture())
            .onEnded { value in
                if case .second = value, lifted == nil {
                    open(i, center, size, controller)
                } else if lifted == i {
                    withAnimation(.snappy(duration: 0.22)) { lifted = nil }
                }
            }
        let interactive = lens(item, grid)
            .contentShape(Rectangle())
            .gesture(touch)
            .allowsHitTesting(!cinematic && !paused)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.name)
            .accessibilityValue("Position \(slot + 1)")
            .accessibilityIdentifier("launcher\(item.name)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if !paused { open(i, center, size, controller) } }
            .accessibilityAction(named: "Move earlier") { if !paused { move(i, to: slot - 1) } }
            .accessibilityAction(named: "Move later") { if !paused { move(i, to: slot + 1) } }
        return interactive
            .scaleEffect(lifted == i ? 1.15 : 1)
            .position(x: position.x + dx, y: position.y + dy)
            .animation(lifted == i || paused ? nil : .snappy(duration: 0.24), value: slot)
            .zIndex(lifted == i ? 1 : 0)
    }

    private func lens(_ item: LensApp, _ grid: LensGrid) -> some View {
        let shape = RoundedRectangle(cornerRadius: grid.tile * 0.275, style: .continuous)
        return VStack(spacing: 5) {
            Image(systemName: item.symbol)
                .font(.system(size: grid.tile * 0.43, weight: .medium))
                .foregroundStyle(.white.gradient)
                .shadow(color: .black.opacity(0.26), radius: 4, y: 3)
                .frame(width: grid.tile, height: grid.tile)
                .background {
                    if #available(iOS 26.0, *) {
                        Color.clear.glassEffect(.clear.tint(item.tint.opacity(0.48)), in: shape)
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(item.tint.gradient).opacity(0.48)
                    }
                }
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .clear, .white.opacity(0.45)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.25)
                }
                .shadow(color: .black.opacity(0.28), radius: 9, y: 6)
                .fluidObstacle(.roundedRectangle(cornerRadius: grid.tile * 0.275))
            if grid.labels {
                Text(item.name)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .lineLimit(1).shadow(color: .black, radius: 2)
            }
        }
    }

    private func move(_ i: Int, to target: Int) {
        guard order.indices.contains(target), let current = order.firstIndex(of: i), current != target else { return }
        order.remove(at: current)
        order.insert(i, at: target)
    }

    private func open(_ i: Int, _ center: CGPoint, _ size: CGSize, _ controller: FluidController) {
        guard !paused && !cinematic else { return }
        controller.impulse(at: PlayVector(play: center).playLocation(in: size), mode: .repel, strength: 3, radius: 100)
        withAnimation(.smooth(duration: 0.36)) { opened = i }
    }

    private func panel(_ app: LensApp, controller: FluidController, size: CGSize) -> some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: app.symbol).foregroundStyle(app.tint)
                Text(app.name)
                Spacer()
                Button("Close", systemImage: "xmark") {
                    withAnimation(paused ? nil : .smooth(duration: 0.36)) { opened = nil }
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
                .accessibilityIdentifier("launcherClose")
            }
            .font(.system(.title2, design: .rounded, weight: .bold))
            .padding(.leading, 10)
            Spacer()
            if size.height > 350 {
                PlayHint(symbol: "hand.draw", text: "Draw in the current")
            }
            HStack(spacing: 16) {
                Image(systemName: "speedometer")
                Slider(value: $speed, in: 25...300)
                    .accessibilityLabel("Current speed")
                Button("Burst", systemImage: "sparkles") {
                    controller.impulse(at: .center, mode: app.interaction, strength: 4, radius: size.width * 0.35,
                                       velocity: CGVector(dx: 560, dy: -460))
                }
                .labelStyle(.iconOnly).buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                .accessibilityIdentifier("launcherBurst")
            }
            .tint(app.tint)
            .padding(12).padding(.leading, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .disabled(paused)
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 22).padding(.top, 62).padding(.bottom, 14)
    }

    /// Draw a translucent ribbon wallpaper once. Metal samples its alpha over
    /// the same field that bends around the tiles, including during a drag.
    @MainActor private static let wallpaper: Image = makeWallpaper()

    @MainActor private static func makeWallpaper() -> Image {
        let renderer = ImageRenderer(content: Canvas { ctx, _ in
            let spectrum = Gradient(colors: [.mint, .cyan, .indigo, .purple, .pink, .orange])
            for i in 0..<180 {
                let u = Double(i) / 180
                var path = Path()
                path.move(to: CGPoint(x: -10, y: 140 + u * 380))
                path.addCurve(to: CGPoint(x: 730, y: 760 + u * 390),
                              control1: CGPoint(x: 540 + u * 360, y: 400 - 720 * u),
                              control2: CGPoint(x: 10 - u * 490, y: 980 + 740 * u))
                ctx.opacity = 0.28 + 0.46 * cos(u * 6.2) * cos(u * 6.2)
                ctx.stroke(path, with: .linearGradient(spectrum, startPoint: .zero,
                                                      endPoint: CGPoint(x: 720, y: 1440)),
                           lineWidth: i.isMultiple(of: 10) ? 3.5 : 1.3)
            }
        }.frame(width: 720, height: 1440))
        return renderer.uiImage.map { Image(uiImage: $0) } ?? Image(systemName: "water.waves")
    }
}
