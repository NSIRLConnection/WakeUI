import SwiftUI
import WakeUI

@main
struct WakeUIDemoApp: App {
    init() {
        ShowcaseFile.removeAbandonedExports()
    }

    var body: some Scene {
        WindowGroup {
            ShowcaseRoot()
                .preferredColorScheme(.dark)
        }
    }
}

enum Interaction: String, CaseIterable {
    case obstacle = "Obstacle"
    case emitter = "Emitter"
    case attractor = "Attractor"
    case text = "Text"
    case symbol = "Symbol"
    case image = "Image"
    case touch = "Touch"
    case scroll = "Scroll"
    case tilt = "Tilt"
    case shapes = "Shapes"
    case glass = "Glass"
    case bench = "Bench"

    static let experiments: [Self] = [.touch, .scroll, .tilt, .shapes, .glass, .bench]
    var isStudio: Bool { Self.experiments.contains(self) }
    var tabs: [Self] { isStudio ? Self.experiments : [.obstacle, .emitter, .attractor, .text, .symbol, .image] }

    static var initial: Self {
        let arguments = ProcessInfo.processInfo.arguments
        return allCases.first { arguments.contains("-show" + $0.rawValue) } ?? .obstacle
    }

    var usesContour: Bool { self == .text || self == .symbol || self == .image }

    var symbol: String {
        switch self {
        case .obstacle: "circle.lefthalf.filled"
        case .emitter: "sun.max"
        case .attractor: "arrow.down.right.and.arrow.up.left"
        case .text: "textformat"
        case .symbol: "star"
        case .image: "photo"
        case .touch: "hand.draw"
        case .scroll: "arrow.up.and.down"
        case .tilt: "gyroscope"
        case .shapes: "circle.hexagongrid"
        case .glass: "drop"
        case .bench: "gauge.with.dots.needle.67percent"
        }
    }

    var tip: String {
        switch self {
        case .obstacle: "Drag the button to split the current."
        case .emitter: "Drag the button to leave a trail of ink."
        case .attractor: "Drag the button to pull the lines together."
        case .text: "Drag the word to move it."
        case .symbol: "Drag the symbol."
        case .image: "Drag the cutout."
        case .touch: "Drag with one or more fingers."
        case .scroll: "Scroll the depth scale to steer the flow."
        case .tilt: "Tilt your device to steer the flow."
        case .shapes: "Watch the flow follow the edges."
        case .glass: "Slide to reveal or distort the image."
        case .bench: "Measure the six styles on this device."
        }
    }
}

struct Playground: View {
    var isCovered = false
    var onShowcase: () -> Void = {}
    private static let sample = "WAKE"
    static let backdrop = Color(red: 0.026, green: 0.038, blue: 0.092)
    @State private var settings: Settings = .initial
    @State private var mode: Interaction = .initial
    @State private var playgroundMode: Interaction = .obstacle
    @State private var playbackOverride: Bool?
    @State private var showSettings = false
    @State private var point = UnitPoint.center
    @State private var contourPoints: [Interaction: UnitPoint] = [:]
    @State private var word = Playground.sample
    @State private var symbol = SampleSymbol.airplane
    @State private var photo: UIImage?
    @State private var subjectSize = CGSize.zero
    @State private var editing = false
    @State private var draft = ""
    @State private var dragOrigin: CGPoint?
    @State private var resetID = UUID()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var heightClass

    private var paused: Bool { isCovered || (playbackOverride ?? reduceMotion) }
    private var compact: Bool { heightClass == .compact }
    private var activePoint: UnitPoint {
        get { mode.usesContour ? contourPoints[mode, default: .center] : point }
        nonmutating set {
            if mode.usesContour { contourPoints[mode] = newValue }
            else { point = newValue }
        }
    }
    private var editedWord: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if mode.isStudio {
                Studio(mode: mode, configuration: settings.configuration(for: mode),
                       paused: paused, photo: photo)
                    .id(resetID)
            } else {
                playground
            }
            dock
        }
        .background(Self.backdrop.ignoresSafeArea())
        .onChange(of: mode) { dragOrigin = nil }
        .onChange(of: reduceMotion) { playbackOverride = nil }
        .sheet(isPresented: $showSettings) {
            FlowSettings(settings: $settings, mode: mode)
                .presentationDetents([.height(mode.isStudio ? 520 : 566), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        .alert("Edit text", isPresented: $editing) {
            TextField("Word", text: $draft)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
            Button("Cancel", role: .cancel) {}
            Button("Apply") { word = editedWord }
                .disabled(editedWord.isEmpty || editedWord.count > 10)
        } message: {
            Text("Enter up to 10 characters.")
        }
    }

    private var playground: some View {
        GeometryReader { proxy in
            FluidContainer(configuration: settings.configuration(for: mode), isPaused: paused) {
                EdgeFade()
                subject(in: proxy.size)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { subjectSize = $0 }
                    .position(position(in: proxy.size))
                    .highPriorityGesture(drag(in: proxy.size))
            }
            .fluidInteraction(settings.touch)
            .coordinateSpace(name: "tank")
            .id(resetID)
            .onChange(of: proxy.size) { dragOrigin = nil }
        }
        .padding(.vertical, compact ? 0 : 4)
        .ignoresSafeArea(.container, edges: .horizontal)
    }

    private var header: some View {
        HStack(spacing: 5) {
            if mode.isStudio {
                Button("Close Studio", systemImage: "xmark") { mode = playgroundMode }
                    .accessibilityIdentifier("closeStudio")
                Text("Studio").font(.system(.title2, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        logo
                        Text("WakeUI").font(.system(.title2, design: .rounded, weight: .bold))
                    }
                    .fixedSize()
                    Text("WakeUI").font(.system(.title2, design: .rounded, weight: .bold)).fixedSize()
                    logo
                }
                Button {
                    playgroundMode = mode
                    mode = .touch
                } label: {
                    Label("Studio", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(.cyan.opacity(0.12), in: Capsule())
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .labelStyle(.titleAndIcon)
                .fixedSize()
                .accessibilityIdentifier("openStudio")
                .accessibilityHint("Explore touch, scroll, tilt, shapes, glass and performance.")
                Button(action: onShowcase) {
                    ViewThatFits(in: .horizontal) {
                        Text("Showcase").font(.subheadline.weight(.semibold)).fixedSize()
                        Image(systemName: "square.grid.2x2.fill")
                    }
                    .foregroundStyle(Color(red: 0.87, green: 0.79, blue: 1))
                    .padding(.horizontal, 10)
                    .frame(minWidth: 40, minHeight: 34)
                    .background(Color.purple.opacity(0.22), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityLabel("Showcase")
                .accessibilityIdentifier("openShowcase")
                .accessibilityHint("Browse eighteen scenes or play the cinematic tour.")
            }
            Spacer(minLength: 0)
            if mode.usesContour || (mode.isStudio && mode != .bench) {
                Button(paused ? "Play" : "Pause", systemImage: paused ? "play.fill" : "pause.fill") {
                    playbackOverride = !paused
                }
                .accessibilityIdentifier("playback")
            }
            Button("Reset", systemImage: "arrow.counterclockwise") {
                settings = Settings()
                if mode.isStudio {
                    mode = .touch
                } else {
                    point = .center
                    contourPoints = [:]
                    symbol = .airplane
                    photo = nil
                    word = Self.sample
                    mode = .obstacle
                }
                playbackOverride = nil
                resetID = UUID()
            }
            .accessibilityIdentifier("reset")
            if mode != .bench {
                Button("Flow settings", systemImage: "slider.horizontal.3") { showSettings = true }
                    .accessibilityIdentifier("settings")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(RoundButtonStyle())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 14)
        .padding(.top, compact ? 4 : 10)
    }

    private var logo: some View {
        WakeMark()
            .stroke(settings.colors.gradient, style: .init(lineWidth: 2.5, lineCap: .round))
            .frame(width: 30, height: 24)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func subject(in size: CGSize) -> some View {
        switch mode {
        case .obstacle: playbackButton.fluidObstacle()
        case .emitter: playbackButton.fluidEmitter(strength: 1.8)
        case .attractor: playbackButton.fluidAttractor(strength: 2.1)
        case .text, .symbol, .image:
            contour(in: size)
                .shadow(color: .black.opacity(0.55), radius: 5, y: 2)
                .contentShape(Rectangle())
                .accessibilityAction(named: "Recenter") { activePoint = .center }
                .accessibilityAdjustableAction { direction in
                    let amount: CGFloat = direction == .increment ? 0.08 : -0.08
                    activePoint.y = min(0.8, max(0.2, activePoint.y + amount))
                }
        default: EmptyView()
        }
    }

    @ViewBuilder private func contour(in size: CGSize) -> some View {
        switch mode {
        case .symbol:
            let side = min(240, size.width * 0.44, size.height * 0.55)
            Image(systemName: symbol.rawValue)
                .resizable()
                .symbolRenderingMode(.monochrome)
                .fluidImageObstacle()
                .scaledToFit()
                .frame(width: side, height: side)
                .foregroundStyle(.white)
                .accessibilityLabel(symbol.title)
                .accessibilityIdentifier("symbolObstacle")
        case .image:
            let cutout = photo.map { Image(uiImage: $0) } ?? Image("Koi")
            cutout.resizable()
                .fluidImageObstacle()
                .scaledToFit()
                .frame(maxWidth: min(300, size.width * 0.55), maxHeight: size.height * 0.58)
                .accessibilityLabel(photo == nil ? "Koi" : "Imported cutout")
                .accessibilityIdentifier("imageObstacle")
        case .text:
            let fontSize = min(140, size.width * 0.22, size.height * 0.54)
            Text(verbatim: word)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .tracking(fontSize * 0.12)
                .foregroundStyle(.white)
                .fluidTextObstacle()
                .lineLimit(1)
                .minimumScaleFactor(0.2)
                .frame(maxWidth: size.width * 0.88)
                .accessibilityIdentifier("letterWord")
        default: EmptyView()
        }
    }

    private var playbackButton: some View {
        Button {
            playbackOverride = !paused
        } label: {
            Label(paused ? "Play" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                .font(.system(.headline, design: .rounded))
                .frame(minWidth: 92, minHeight: 34)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .background(.indigo.opacity(0.35), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.48), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("playback")
        .accessibilityHint(mode.tip)
        .accessibilityAction(named: "Recenter") { point = .center }
        .accessibilityAdjustableAction { direction in
            let amount: CGFloat = direction == .increment ? 0.08 : -0.08
            point.y = min(0.8, max(0.2, point.y + amount))
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Constrain the visible subject even after editing or rotating.
    private func position(in size: CGSize) -> CGPoint {
        let point = activePoint
        let marginX = min(subjectSize.width * 0.5 + 6, size.width * 0.5)
        let marginY = min(subjectSize.height * 0.5 + 6, size.height * 0.5)
        return CGPoint(x: min(max(point.x * size.width, marginX), size.width - marginX),
                       y: min(max(point.y * size.height, marginY), size.height - marginY))
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("tank"))
            .onChanged { value in
                if dragOrigin == nil {
                    dragOrigin = position(in: size)
                }
                guard let start = dragOrigin else { return }
                let x = start.x + value.translation.width
                let y = start.y + value.translation.height
                activePoint = UnitPoint(
                    x: min(1, max(0, x / max(1, size.width))),
                    y: min(1, max(0, y / max(1, size.height)))
                )
            }
            .onEnded { _ in dragOrigin = nil }
    }

    private var dock: some View {
        VStack(spacing: compact ? 4 : 18) {
            if !mode.isStudio && (!compact || mode.usesContour) {
                HStack(spacing: 12) {
                    if mode != .image || photo == nil {
                        Text(mode.tip)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    switch mode {
                    case .symbol:
                        Menu {
                            Picker("SF Symbol", selection: $symbol) {
                                ForEach(SampleSymbol.allCases, id: \.self) { item in
                                    Label(item.title, systemImage: item.rawValue).tag(item)
                                }
                            }
                        } label: {
                            Label(symbol.title, systemImage: "chevron.up.chevron.down")
                        }
                        .accessibilityIdentifier("chooseSymbol")
                    case .image:
                        if photo != nil {
                            Button("Show koi", systemImage: "fish") { photo = nil }
                                .accessibilityIdentifier("showKoi")
                        }
                        PhotoImportButton { photo = $0 }
                    case .text:
                        Button("Edit text", systemImage: "pencil") {
                            draft = word
                            editing = true
                        }
                        .accessibilityIdentifier("editText")
                    default: EmptyView()
                    }
                }
                .font(.subheadline)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            HStack(spacing: 2) {
                ForEach(mode.tabs, id: \.self) { option in
                    let selected = mode == option
                    Button {
                        mode = option
                    } label: {
                        VStack(spacing: 8) {
                            if !compact {
                                Image(systemName: option.symbol)
                                    .font(.system(size: 20, weight: .medium))
                                    .frame(height: 24)
                            }
                            Text(option.rawValue)
                                .font(.caption.weight(.semibold))
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: compact ? 44 : 70)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 17)
                                    .fill(settings.colors.gradient.opacity(0.2))
                                    .overlay(RoundedRectangle(cornerRadius: 17)
                                        .stroke(settings.colors.gradient.opacity(0.8), lineWidth: 1))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected ? .white : .white.opacity(0.64))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier(option.rawValue)
                }
            }
            .padding(6)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.09)))
            .frame(maxWidth: 530)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, compact ? 2 : 18)
    }
}

/// Match the top and bottom of the current to the background behind the controls.
struct EdgeFade: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: Playground.backdrop, location: 0),
            .init(color: .clear, location: 0.12),
            .init(color: .clear, location: 0.88),
            .init(color: Playground.backdrop, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private enum SampleSymbol: String, CaseIterable {
    case airplane
    case star
    case bird = "bird.fill"
    case snowflake
    case music = "music.note"
    case paw = "pawprint.fill"
    case bicycle
    case bolt = "bolt.fill"

    var title: String {
        switch self {
        case .music: "Music note"
        case .paw: "Paw print"
        default: rawValue.components(separatedBy: ".")[0].capitalized
        }
    }
}

private struct RoundButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(width: 44, height: 44)
            .background(.white.opacity(configuration.isPressed ? 0.21 : 0.08), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.1)))
    }
}

private struct WakeMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0...3 {
            let y = CGFloat(i) * 5
            path.move(to: CGPoint(x: 0, y: y + 8))
            path.addCurve(to: CGPoint(x: rect.width, y: y),
                          control1: CGPoint(x: 14, y: y + 12), control2: CGPoint(x: 18, y: y - 4))
        }
        return path
    }
}

#Preview { Playground().preferredColorScheme(.dark) }
