import SwiftUI
import WakeUI

/// Each experiment gets its own controller. Leaving a page cancels its gestures
/// and its transient effects without resetting the shared appearance controls.
struct Studio: View {
    let mode: Interaction
    let configuration: FluidConfiguration
    let paused: Bool
    let photo: UIImage?

    @State private var tool = FluidInteraction.stir
    @State private var steer = false
    @State private var orbit = false
    @State private var animate = true
    @State private var useBackdrop = ProcessInfo.processInfo.arguments.contains("-backdrop")
    @State private var reveal = 0.84
    @State private var refraction = 0.55

    @Environment(\.verticalSizeClass) private var heightClass
    private var compact: Bool { heightClass == .compact }

    var body: some View {
        if mode == .bench {
            Bench()
        } else {
            interactive
        }
    }

    private var interactive: some View {
        FluidReader { controller in
            VStack(spacing: 0) {
                GeometryReader { bounds in
                    experiment(in: bounds.size)
                }
                .padding(.vertical, compact ? 0 : 4)
                .ignoresSafeArea(.container, edges: .horizontal)

                controls(controller)
                    .font(.subheadline)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.cyan)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 18)
                    .padding(.bottom, compact ? 4 : 16)
            }
        }
        .id(mode)
        .onChange(of: mode) { steer = false }
    }

    @ViewBuilder private func experiment(in size: CGSize) -> some View {
        switch mode {
        case .touch:
            FluidContainer(configuration: configuration, isPaused: paused) {
                EdgeFade()
            }
            .fluidInteraction(tool)
        case .scroll:
            FluidContainer(configuration: configuration, isPaused: paused) {
                DepthScale()
                EdgeFade()
            }
            .fluidScrollInteraction(strength: 1.3)
        case .tilt:
            FluidContainer(configuration: configuration, isPaused: paused) {
                EdgeFade()
                Image(systemName: "sailboat.fill")
                    .resizable()
                    .fluidImageObstacle()
                    .scaledToFit()
                    .frame(width: min(142, size.width * 0.37, size.height * 0.45))
                    .foregroundStyle(.white)
                    .accessibilityLabel("Sailboat")
            }
            .fluidTilt(strength: steer ? 1 : 0)
        case .shapes:
            let side = min(212, size.width * 0.52, size.height * 0.65)
            FluidContainer(configuration: configuration, isPaused: paused) {
                EdgeFade()
                LivingShape(orbit: orbit, running: animate && !paused)
                    .frame(width: side, height: side)
            }
        case .glass:
            let image = photo.map { Image(uiImage: $0) } ?? Image("Koi")
            if useBackdrop {
                FluidContainer(configuration: configuration, isPaused: paused) {
                    EdgeFade()
                    MovableRing(size: size)
                }
                .fluidBackdrop(image, refraction: refraction, reveal: reveal)
            } else {
                FluidContainer(configuration: configuration, isPaused: paused) {
                    EdgeFade()
                    image.resizable()
                        .fluidRefraction(strength: refraction, isPaused: paused)
                        .scaledToFit()
                        .frame(maxWidth: min(350, size.width * 0.68), maxHeight: size.height * 0.78)
                        .fluidReveal(progress: reveal)
                        .accessibilityLabel(photo == nil ? "Refracted koi" : "Refracted cutout")
                }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private func controls(_ controller: FluidController) -> some View {
        switch mode {
        case .touch:
            HStack(spacing: 14) {
                VStack(spacing: 10) {
                    if !compact { hint(mode.tip) }
                    Picker("Touch effect", selection: $tool) {
                        TouchOptions()
                    }
                    .pickerStyle(.segmented)
                }
                Button {
                    controller.impulse(at: .center, mode: tool, strength: 2.6, radius: 76,
                                       velocity: CGVector(dx: 200, dy: -600))
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "waveform").font(.title3)
                        if !compact { Text("Pulse").font(.caption.weight(.medium)) }
                    }
                    .frame(minWidth: 36, minHeight: compact ? 28 : 48)
                }
                .accessibilityLabel("Pulse")
                .accessibilityHint("Send the selected effect through the center.")
                .accessibilityIdentifier("pulse")
                .disabled(paused)
            }
        case .scroll:
            hint(mode.tip).frame(minHeight: 38)
        case .tilt:
            HStack(spacing: 18) {
                #if targetEnvironment(simulator)
                hint("Tilt requires a device. Try a gust here.")
                #else
                Toggle("Device tilt", isOn: $steer)
                    .fixedSize()
                    .accessibilityIdentifier("deviceTilt")
                    .accessibilityHint(mode.tip)
                    .disabled(paused)
                #endif
                Button("Gust", systemImage: "wind") {
                    controller.impulse(at: UnitPoint(x: 0.34, y: 0.62), mode: .stir,
                                       strength: 3, radius: 100, velocity: CGVector(dx: 700, dy: -650))
                }
                .fixedSize()
                .accessibilityIdentifier("gust")
                .disabled(paused)
            }
        case .shapes:
            HStack(spacing: 14) {
                Picker("Contour", selection: $orbit) {
                    Text("Bloom").tag(false)
                    Text("Orbit").tag(true)
                }
                .pickerStyle(.segmented)
                Button(animate ? "Freeze" : "Animate", systemImage: animate ? "snowflake" : "play.fill") {
                    animate.toggle()
                }
                .fixedSize()
                .accessibilityIdentifier("shapeAnimation")
                .disabled(paused)
            }
        case .glass:
            VStack(spacing: compact ? 4 : 10) {
                HStack(spacing: 12) {
                    Picker("Image effect", selection: $useBackdrop) {
                        Text("Image").tag(false)
                        Text("Flow").tag(true)
                    }
                    .frame(maxWidth: 210)
                    .pickerStyle(.segmented)
                    if useBackdrop { hint("Drag the ring.") }
                }
                let layout = compact ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 6))
                layout {
                    slider("Reveal", amount: $reveal)
                    slider("Refraction", amount: $refraction)
                }
            }
        default: EmptyView()
        }
    }

    private func slider(_ title: String, amount: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 94, alignment: .leading).minimumScaleFactor(0.7).lineLimit(1)
            Slider(value: amount, in: 0...1)
                .accessibilityLabel(title)
                .accessibilityValue(amount.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
    }
}

/// The depth scale uses a real ScrollView. Its symbols move with the content
/// while their alpha contours and scroll-driven current share the same surface.
private struct DepthScale: View {
    private let symbols = ["sailboat.fill", "water.waves", "fish.fill", "bubbles.and.sparkles.fill",
                           "tortoise.fill", "star.fill", "moon.fill"]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(symbols.indices, id: \.self) { index in
                    ZStack {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<10) { tick in
                                HStack {
                                    Capsule().frame(width: tick == 0 ? 28 : tick == 5 ? 17 : 8, height: 1)
                                    if tick == 0 {
                                        Text("\(index * 10) m")
                                            .font(.footnote.monospacedDigit())
                                            .accessibilityIdentifier("depth\(index)")
                                    }
                                }
                                .frame(height: 19)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: symbols[index])
                            .resizable()
                            .fluidImageObstacle()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.vertical, 64)
            .padding(.leading, 12)
            .padding(.trailing, 12)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("depthScroll")
    }
}

private struct MovableRing: View {
    let size: CGSize
    @State private var point = UnitPoint(x: 0.35, y: 0.38)
    private var radius: CGFloat { min(58, size.width * 0.15, size.height * 0.20) }

    var body: some View {
        Circle()
            .strokeBorder(.white, lineWidth: 10)
            .fluidContour(id: "lens")
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel("Ring")
            .accessibilityIdentifier("flowRing")
            .accessibilityAction(named: "Recenter") { point = .center }
            .accessibilityAdjustableAction { direction in
                let step: CGFloat = direction == .increment ? 0.08 : -0.08
                point.x = min(0.85, max(0.15, point.x + step))
            }
            .position(x: min(size.width - radius, max(radius, size.width * point.x)),
                      y: min(size.height - radius, max(radius, size.height * point.y)))
            .gesture(DragGesture(coordinateSpace: .named("glass")).onChanged { drag in
                guard size.width > 0, size.height > 0 else { return }
                point = UnitPoint(x: drag.location.x / size.width, y: drag.location.y / size.height)
            })
            .coordinateSpace(name: "glass")
    }
}
