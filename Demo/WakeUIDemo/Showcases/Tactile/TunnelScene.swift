import SwiftUI
import WakeUI

struct TunnelScene: View {
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    private var autoplay: Bool { cinematic && !exporting }

    @State private var primary = TestBody.wing
    @State private var secondary = TestBody.car
    @State private var firstSketch = TunnelProfile.sample
    @State private var secondSketch = TunnelProfile.sample
    @State private var editing: Lane?
    @State private var compare = false
    @State private var angle = 12.0
    @State private var speed = 154.0
    @State private var turbulence = 0.26
    @State private var sweep = 0

    private var showingBoth: Bool { compare || autoplay }
    private var attack: Double { autoplay ? 20 * sin(Double(sweep) * 0.059) : angle }

    private enum Lane: String, Identifiable {
        case a = "A", b = "B"
        var id: String { rawValue }
    }

    var body: some View {
        FluidReader { controller in
            TactileFrame { size in
                let height = max(1, showingBoth ? (size.height - 1) / 2 : size.height)
                VStack(spacing: 0) {
                    stream(.a, body: primary, height: height, width: size.width)
                    if showingBoth {
                        Rectangle().fill(.white.opacity(0.19)).frame(height: 1)
                        stream(.b, body: secondary, height: height, width: size.width)
                    }
                }
                .task(id: autoplay && !paused) {
                    guard autoplay && !paused else { return }
                    while !Task.isCancelled {
                        if sweep.isMultiple(of: 15) { inject(using: controller) }
                        do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                        sweep += 1
                    }
                }
            } controls: {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Button(compare ? "Single" : "Compare",
                               systemImage: compare ? "rectangle" : "rectangle.split.1x2") {
                            compare.toggle()
                        }
                        .accessibilityIdentifier("tunnelCompare")
                        Spacer(minLength: 0)
                        Button("Dye", systemImage: "drop.fill") { inject(using: controller) }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(.black)
                            .disabled(paused)
                            .accessibilityLabel("Inject dye")
                            .accessibilityIdentifier("tunnelDye")
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    TactileSlider(name: "Angle", value: "\(Int(angle))°", selection: $angle,
                                  range: -30...30, step: 1)
                    TactileSlider(name: "Speed", value: "\(Int(speed)) pt/s", selection: $speed,
                                  range: 25...340, step: 1)
                    TactileSlider(name: "Turbulence", value: turbulence.formatted(.percent),
                                  selection: $turbulence, range: 0...1, step: 0.01)
                    Text("Illustrative flow • Tap a model name to change it.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .tint(.cyan)
            }
        }
        .sheet(item: $editing) { lane in
            ProfileEditor(original: lane == .a ? firstSketch : secondSketch) { new in
                if lane == .a {
                    firstSketch = new
                    primary = .custom
                } else {
                    secondSketch = new
                    secondary = .custom
                }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
    }

    private func stream(_ lane: Lane, body model: TestBody, height: CGFloat, width: CGFloat) -> some View {
        let config = FluidConfiguration(palette: lane == .a ? .tide : .ember,
                                        speed: speed, turbulence: turbulence,
                                        respectsReduceMotion: false)
        let span = min(345, width * 0.55, height * 0.97)
        return FluidContainer(configuration: config, isPaused: paused || editing != nil) {
            if !cinematic {
                Canvas { context, size in
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: size.height / 2))
                    line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                    context.stroke(line, with: .color(.white.opacity(0.42)),
                                   style: .init(lineWidth: 1, dash: [4, 7]))
                    var scale = Path()
                    for tick in 0...30 {
                        let x = size.width * CGFloat(tick) / 30
                        let h: CGFloat = tick.isMultiple(of: 5) ? 11 : 5
                        scale.move(to: CGPoint(x: x, y: size.height - h))
                        scale.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    context.stroke(scale, with: .color(.white.opacity(0.26)), lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
            TunnelProfile(model: model, angle: attack, sketch: lane == .a ? firstSketch : secondSketch)
                .fluidShapeObstacle()
                .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.86)],
                                                startPoint: .top, endPoint: .bottom))
                .frame(width: span, height: span)
                .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
                .accessibilityElement()
                .accessibilityLabel("\(model.rawValue), \(Int(attack)) degrees")
        }
        .fluidInteraction(.inject, strength: 0.75)
        .frame(width: width, height: height)
        .clipped()
        .overlay(alignment: .topLeading) {
            if !cinematic {
                Menu {
                    ForEach(TestBody.allCases, id: \.self) { option in
                        Button {
                            if option == .custom { editing = lane }
                            else if lane == .a { primary = option }
                            else { secondary = option }
                        } label: {
                            Label(option.rawValue, systemImage: option.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        if showingBoth {
                            Text(lane.rawValue)
                                .font(.caption.monospaced().bold())
                                .foregroundStyle(lane == .a ? .cyan : .orange)
                        }
                        Text(model.rawValue)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("tunnel" + lane.rawValue)
                .accessibilityLabel(model.rawValue)
                .accessibilityHint("Choose an object for lane \(lane.rawValue).")
                .padding(.leading, 10)
            }
        }
    }

    // A shared reader puts the same impulses at equivalent coordinates in both lanes.
    private func inject(using controller: FluidController) {
        for y in [0.33, 0.50, 0.67] {
            controller.impulse(at: UnitPoint(x: 0.12, y: y), mode: .inject, strength: 2,
                               radius: showingBoth ? 24 : 36, velocity: CGVector(dx: speed, dy: 0))
        }
    }
}

private enum TestBody: String, CaseIterable {
    case airplane = "Airplane", car = "Car", wing = "Wing", custom = "Custom"
    var icon: String {
        switch self {
        case .airplane: "airplane"
        case .car: "car.side.fill"
        case .wing: "wind"
        case .custom: "pencil.and.outline"
        }
    }
}

/// Unit-square paths. The oncoming current reaches the left side first.
/// Rotate the path itself so the sampled obstacle follows every angle adjustment.
private struct TunnelProfile: Shape {
    let model: TestBody
    var angle: Double
    let sketch: [CGPoint]

    static let sample: [CGPoint] = [
        CGPoint(x: 0.03, y: 0.5), CGPoint(x: 0.46, y: 0.2),
        CGPoint(x: 0.64, y: 0.38), CGPoint(x: 0.94, y: 0.32),
        CGPoint(x: 0.81, y: 0.51), CGPoint(x: 0.91, y: 0.7),
        CGPoint(x: 0.61, y: 0.63), CGPoint(x: 0.47, y: 0.78)
    ]

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch model {
        case .wing:
            p.move(to: CGPoint(x: 0.98, y: 0.53))
            p.addCurve(to: CGPoint(x: 0.035, y: 0.465),
                       control1: CGPoint(x: 0.68, y: 0.45), control2: CGPoint(x: 0.21, y: 0.275))
            p.addCurve(to: CGPoint(x: 0.98, y: 0.53),
                       control1: CGPoint(x: -0.09, y: 0.63), control2: CGPoint(x: 0.68, y: 0.47))
        case .airplane:
            p.move(to: CGPoint(x: 0.04, y: 0.5))
            p.addQuadCurve(to: CGPoint(x: 0.16, y: 0.45), control: CGPoint(x: 0.07, y: 0.45))
            for pt in Self.planeTop { p.addLine(to: pt) }
            p.addLine(to: CGPoint(x: 0.96, y: 0.5))
            for pt in Self.planeTop.reversed() { p.addLine(to: CGPoint(x: pt.x, y: 1 - pt.y)) }
            p.addLine(to: CGPoint(x: 0.16, y: 0.55))
            p.addQuadCurve(to: CGPoint(x: 0.04, y: 0.5), control: CGPoint(x: 0.07, y: 0.55))
        case .car:
            p.move(to: CGPoint(x: 0.025, y: 0.60))
            p.addQuadCurve(to: CGPoint(x: 0.07, y: 0.48), control: CGPoint(x: 0.015, y: 0.5))
            p.addLine(to: CGPoint(x: 0.25, y: 0.44))
            p.addCurve(to: CGPoint(x: 0.73, y: 0.38),
                       control1: CGPoint(x: 0.39, y: 0.31), control2: CGPoint(x: 0.52, y: 0.29))
            p.addLine(to: CGPoint(x: 0.93, y: 0.44))
            p.addQuadCurve(to: CGPoint(x: 0.97, y: 0.60), control: CGPoint(x: 0.99, y: 0.45))
            for x in [0.78, 0.23] {
                p.addLine(to: CGPoint(x: x + 0.083, y: 0.6))
                p.addArc(center: CGPoint(x: x, y: 0.6), radius: 0.083, startAngle: .zero,
                         endAngle: .degrees(180), clockwise: false)
            }
        case .custom:
            guard sketch.count > 2 else { return Path() }
            p.addLines(sketch)
        }
        p.closeSubpath()
        // Keep the rotated silhouette within the sampling frame.
        let rotated = p.applying(CGAffineTransform(rotationAngle: angle * .pi / 180))
        let box = rotated.boundingRect
        let scale = min(rect.width / max(1, box.width), rect.height / max(1, box.height))
        let matrix = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -box.midX, y: -box.midY)
        return rotated.applying(matrix)
    }

    private static let planeTop: [CGPoint] = [
        CGPoint(x: 0.34, y: 0.45), CGPoint(x: 0.62, y: 0.04),
        CGPoint(x: 0.69, y: 0.04), CGPoint(x: 0.56, y: 0.45),
        CGPoint(x: 0.82, y: 0.47), CGPoint(x: 0.91, y: 0.33),
        CGPoint(x: 0.96, y: 0.33), CGPoint(x: 0.93, y: 0.47)
    ]
}

private struct ProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CGPoint]
    @State private var drawing = false
    let save: ([CGPoint]) -> Void

    init(original: [CGPoint], save: @escaping ([CGPoint]) -> Void) {
        _path = State(initialValue: original)
        self.save = save
    }

    private var valid: Bool {
        guard path.count >= 3 else { return false }
        var twiceArea = 0.0
        for i in path.indices {
            let p = path[i], q = path[(i + 1) % path.count]
            twiceArea += p.x * q.y - p.y * q.x
        }
        return abs(twiceArea) > 0.012
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text("Draw one outline. Lift your finger to close it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                GeometryReader { proxy in
                    let outline = Path { trace in
                        guard path.count >= 2 else { return }
                        trace.addLines(path.map {
                            CGPoint(x: $0.x * proxy.size.width, y: $0.y * proxy.size.height)
                        })
                        if !drawing { trace.closeSubpath() }
                    }
                    outline
                        .fill(.cyan.opacity(0.30))
                        .overlay { outline.stroke(.cyan, lineWidth: 2) }
                        .background(.white.opacity(0.065))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                guard min(proxy.size.width, proxy.size.height) > 0 else { return }
                                if !drawing {
                                    drawing = true
                                    path.removeAll(keepingCapacity: true)
                                }
                                let pt = CGPoint(x: min(1, max(0, drag.location.x / proxy.size.width)),
                                                 y: min(1, max(0, drag.location.y / proxy.size.height)))
                                if let prev = path.last, hypot(pt.x - prev.x, pt.y - prev.y) < 0.006 { return }
                                if path.count < 512 { path.append(pt) }
                            }
                            .onEnded { _ in drawing = false })
                }
                .aspectRatio(1, contentMode: .fit)
                .accessibilityElement()
                .accessibilityLabel("Draw your silhouette")
                .accessibilityIdentifier("tunnelSketch")
                Button("Reset drawing", systemImage: "arrow.counterclockwise") {
                    path = TunnelProfile.sample
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .navigationTitle("Custom silhouette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use shape") {
                        save(path)
                        dismiss()
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier("tunnelUse")
                }
            }
        }
    }
}
