import SwiftUI
import WakeUI

struct PaintScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    @Environment(\.showcasePaused) private var paused
    @State private var pins: [Pin] = []
    @State private var tool = Tool.paint
    @State private var pigment = 0
    @State private var style = FluidStyle.ink
    @State private var canvasID = UUID()

    private enum Tool: String, CaseIterable {
        case paint = "Paint", whirl = "Whirl", obstacle = "Stone", source = "Source", sink = "Drain"
        var icon: String {
            switch self {
            case .paint: "paintbrush.pointed.fill"
            case .whirl: "hurricane"
            case .obstacle: "circle.inset.filled"
            case .source: "arrow.up.left.and.arrow.down.right"
            case .sink: "arrow.down.right.and.arrow.up.left"
            }
        }
        var interaction: FluidInteraction {
            switch self {
            case .paint: .inject
            case .whirl: .vortex
            default: .none
            }
        }
    }

    private struct Pin: Identifiable {
        let id = UUID()
        let tool: Tool
        var point: UnitPoint
    }

    private static let colors: [(String, FluidPalette)] = [
        ("Opal", .init([0.23, 0.16, 0.88], [0.93, 0.2, 0.6], [1, 0.53, 0.1], [1, 0.92, 0.78])),
        ("Tide", .tide), ("Aurora", .aurora), ("Ember", .ember),
        ("Porcelain", .init([0.16, 0.22, 0.31], [0.53, 0.67, 0.79], [0.97, 0.88, 0.8], [1, 1, 1]))
    ]

    private var automatic: Bool { cinematic && !exporting && !paused }
    private var configuration: FluidConfiguration {
        .init(palette: Self.colors[pigment].1, speed: 68, turbulence: 0.78,
              direction: .up, respectsReduceMotion: false, style: style)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            FluidReader { reader in
                FluidContainer(configuration: configuration, isPaused: paused) {
                    if tool.interaction == .none && !cinematic {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { p in
                                guard pins.count < 24 else { return }
                                pins.append(.init(tool: tool, point: location(p, size)))
                            }
                            .accessibilityLabel("Add " + tool.rawValue)
                    }
                    ForEach($pins) { $pin in
                        handle(for: pin)
                            .gesture(DragGesture(coordinateSpace: .named("paint")).onChanged { event in
                                pin.point = location(event.location, size)
                            })
                            .position(x: pin.point.x * size.width, y: pin.point.y * size.height)
                            .allowsHitTesting(!cinematic)
                    }
                }
                .fluidInteraction(tool.interaction, strength: 3.4)
                .coordinateSpace(name: "paint")
                .task(id: automatic) {
                    guard automatic else { return }
                    var t = 0.0
                    while !Task.isCancelled {
                        let p = UnitPoint(x: 0.5 + 0.34 * sin(2 * t), y: 0.5 + 0.31 * cos(t * 1.4))
                        reader.impulse(at: p, mode: .inject, strength: 3.6, radius: 55)
                        reader.impulse(at: .init(x: 1 - p.x, y: 1 - p.y), mode: .vortex,
                                       strength: 3.8, radius: 95)
                        t += 0.07
                        do { try await Task.sleep(for: .milliseconds(74)) } catch { return }
                    }
                }
            }
            .id(canvasID)
            .overlay(alignment: .bottom) {
                if !cinematic { tools(compact: size.height < 460) }
            }
        }
    }

    private func location(_ p: CGPoint, _ size: CGSize) -> UnitPoint {
        UnitPoint(x: min(0.95, max(0.05, p.x / max(size.width, 1))),
                  y: min(0.93, max(0.07, p.y / max(size.height, 1))))
    }

    @ViewBuilder private func handle(for pin: Pin) -> some View {
        let handle = Image(systemName: pin.tool.icon).foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(.black.opacity(0.65), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1.5))
            .contentShape(Circle()).opacity(cinematic ? 0 : 1)
            .accessibilityLabel(pin.tool.rawValue)
        switch pin.tool {
        case .source: handle.fluidEmitter(strength: 3)
        case .sink: handle.fluidAttractor(strength: 3)
        default: handle.fluidObstacle(.circle)
        }
    }

    private func tools(compact: Bool) -> some View {
        VStack(spacing: 8) {
            if !compact {
                Text(tool.interaction != .none ? "Paint with one or more fingers" :
                        (pins.count == 24 ? "Undo a pin to add another" : "Tap to place · Drag to move"))
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(Tool.allCases, id: \.self) { option in
                    Button { tool = option } label: {
                        VStack(spacing: 3) {
                            Image(systemName: option.icon).font(.body)
                            Text(option.rawValue).font(.caption2.weight(.medium)).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 49)
                        .foregroundStyle(tool == option ? .black : .white)
                        .background(tool == option ? .white : .clear, in: .rect(cornerRadius: 14))
                    }
                    .accessibilityAddTraits(option == tool ? .isSelected : [])
                    .accessibilityIdentifier("brush." + option.rawValue)
                }
            }
            HStack(spacing: 2) {
                Menu {
                    Picker("Color", selection: $pigment) {
                        ForEach(Self.colors.indices, id: \.self) { i in Text(Self.colors[i].0).tag(i) }
                    }
                } label: {
                    Circle().fill(LinearGradient(colors: Self.colors[pigment].1.dailyColors,
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 30, height: 30).overlay(Circle().stroke(.white, lineWidth: 1))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Canvas palette")
                .accessibilityValue(Self.colors[pigment].0)
                Menu {
                    Picker("Style", selection: $style) {
                        ForEach(FluidStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                } label: {
                    HStack {
                        Text(style.rawValue.capitalized).font(.subheadline.bold())
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }.frame(minHeight: 44)
                }.accessibilityIdentifier("canvasStyle")
                Spacer()
                Button("Undo pin", systemImage: "arrow.uturn.backward") { _ = pins.popLast() }
                    .buttonStyle(DailyRound(diameter: 44))
                    .disabled(pins.isEmpty).opacity(pins.isEmpty ? 0.35 : 1)
                Button("Clear canvas", systemImage: "trash") {
                    pins = []
                    canvasID = UUID()
                }.buttonStyle(DailyRound(diameter: 44))
            }
        }
        .buttonStyle(.plain).tint(.white)
        .padding(12)
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 26))
        .frame(maxWidth: 470).padding(.horizontal, 14).padding(.bottom, compact ? 20 : 34)
    }
}
