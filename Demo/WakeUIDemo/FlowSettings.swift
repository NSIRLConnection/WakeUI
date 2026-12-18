import SwiftUI
import WakeUI

struct Settings {
    enum Colors: String, CaseIterable {
        case aurora = "Aurora", tide = "Tide", ember = "Ember"

        var palette: FluidPalette {
            switch self {
            case .aurora: .aurora
            case .tide: .tide
            case .ember: .ember
            }
        }

        var gradient: LinearGradient {
            let stops = [palette.start, palette.middleStart, palette.middleEnd, palette.end]
            return LinearGradient(colors: stops.map {
                Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z))
            }, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    var colors: Colors = .aurora
    var style: FluidStyle = .filaments
    var touch: FluidInteraction = .none
    var speed = 125.0
    var turbulence = 0.6
    var direction: FluidConfiguration.Direction = .right
    // Across a word, the gaps between strokes are clearest with a vertical current.
    var textDirection: FluidConfiguration.Direction = .down
    var imageDirection: FluidConfiguration.Direction = .down
    var symbolDirection: FluidConfiguration.Direction = .left
    var scrollDirection: FluidConfiguration.Direction = .down

    static var initial: Settings {
        var settings = Settings()
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-style"), index + 1 < arguments.count,
           let style = FluidStyle(rawValue: arguments[index + 1]) {
            settings.style = style
        }
        return settings
    }

    subscript(mode: Interaction) -> FluidConfiguration.Direction {
        get {
            switch mode {
            case .text: textDirection
            case .image: imageDirection
            case .symbol: symbolDirection
            case .scroll: scrollDirection
            default: direction
            }
        }
        set {
            switch mode {
            case .text: textDirection = newValue
            case .image: imageDirection = newValue
            case .symbol: symbolDirection = newValue
            case .scroll: scrollDirection = newValue
            default: direction = newValue
            }
        }
    }

    func configuration(for mode: Interaction) -> FluidConfiguration {
        // Playground starts paused under Reduce Motion and allows explicit playback.
        FluidConfiguration(palette: colors.palette, speed: speed, turbulence: turbulence,
                           direction: self[mode],
                           respectsReduceMotion: false, style: style)
    }
}

struct FlowSettings: View {
    @Binding var settings: Settings
    let mode: Interaction
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ForEach(Settings.Colors.allCases, id: \.self) { colors in
                            let selected = settings.colors == colors
                            Button {
                                settings.colors = colors
                            } label: {
                                VStack(spacing: 7) {
                                    Capsule().fill(colors.gradient).frame(height: 28)
                                        .overlay {
                                            if selected {
                                                Image(systemName: "checkmark")
                                                    .font(.subheadline.bold()).foregroundStyle(.black)
                                            }
                                        }
                                    Text(colors.rawValue).font(.subheadline)
                                        .foregroundStyle(selected ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                    Picker("Style", selection: $settings.style) {
                        ForEach(FluidStyle.allCases, id: \.self) { style in
                            Text(style.rawValue.capitalized).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("stylePicker")
                    .tint(.secondary)
                    if !mode.isStudio {
                        Picker("Touch", selection: $settings.touch) {
                            Text("Off").tag(FluidInteraction.none)
                            TouchOptions()
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("touchPicker")
                        .tint(.secondary)
                    }
                    Picker("Direction", selection: $settings[mode]) {
                        Label("Right", systemImage: "arrow.right").tag(FluidConfiguration.Direction.right)
                        Label("Down", systemImage: "arrow.down").tag(FluidConfiguration.Direction.down)
                        Label("Left", systemImage: "arrow.left").tag(FluidConfiguration.Direction.left)
                        Label("Up", systemImage: "arrow.up").tag(FluidConfiguration.Direction.up)
                    }
                    .tint(.secondary)
                }
                Section {
                    VStack(spacing: 6) {
                        parameter("Speed", value: "\(Int(settings.speed)) pt/s")
                        Slider(value: $settings.speed, in: 25...350, step: 5)
                            .accessibilityLabel("Speed")
                            .accessibilityValue("\(Int(settings.speed)) points per second")
                    }
                    VStack(spacing: 6) {
                        parameter("Turbulence", value: settings.turbulence.formatted(.percent))
                        Slider(value: $settings.turbulence, in: 0...1, step: 0.01)
                            .accessibilityLabel("Turbulence")
                    }
                }
                .listRowSeparator(.hidden)
                .tint(.cyan)
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Flow settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func parameter(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

struct TouchOptions: View {
    var body: some View {
        Text("Stir").tag(FluidInteraction.stir)
        Text("Inject").tag(FluidInteraction.inject)
        Text("Repel").tag(FluidInteraction.repel)
        Text("Vortex").tag(FluidInteraction.vortex)
    }
}
