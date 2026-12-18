import SwiftUI
import WakeUI

struct InvisibleScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    private var autoplay: Bool { cinematic && !exporting }

    @Environment(\.showcasePaused) private var paused
    @State private var mystery = Mystery.hush
    @State private var mask = PaintedMask()
    @State private var lastPoint: CGPoint?
    @State private var illuminated = false
    @State private var demoMystery = Mystery.hush
    @State private var demoMask = PaintedMask()
    @State private var demoReveal = false

    private let accent = Color(red: 0.38, green: 0.93, blue: 1)

    private enum Mystery: String, CaseIterable {
        case hush = "Hush", bird = "Bird", tide = "Tide", koi = "Koi", leaf = "Leaf"

        var next: Mystery {
            let all = Self.allCases
            return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
        }
    }

    var body: some View {
        FluidReader { controller in
            TactileFrame { size in
                let mystery = autoplay ? demoMystery : self.mystery
                let illuminated = autoplay ? demoReveal : self.illuminated
                FluidContainer(configuration: .init(palette: .tide, speed: 85, turbulence: 0.64,
                                                    direction: .down, respectsReduceMotion: false,
                                                    style: .ink), isPaused: paused) {
                    // The hidden copy still displaces the current. Painting the
                    // foreground never changes this boundary or rebuilds its field.
                    artwork(mystery, in: size)
                        .fluidContour(id: mystery)
                        .opacity(0.001)
                        .accessibilityHidden(true)
                    artwork(mystery, in: size)
                        .mask {
                            if illuminated { Color.white }
                            else { PaintedInk(mask: autoplay ? demoMask : mask) }
                        }
                        .shadow(color: accent.opacity(0.4), radius: 12)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !cinematic else { return }
                        paint(from: lastPoint, to: drag.location, in: size, using: controller)
                        lastPoint = drag.location
                    }
                    .onEnded { _ in lastPoint = nil })
                .onChange(of: size) { lastPoint = nil }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("inkSecret")
                .accessibilityLabel(illuminated ? mystery.rawValue : "Hidden artwork")
                .accessibilityHint("Draw to paint the artwork or use Reveal.")
                .task(id: autoplay && !paused ? size : nil) {
                    guard autoplay && !paused, size.width > 1, size.height > 1 else { return }
                    while !Task.isCancelled {
                        demoMask = PaintedMask()
                        demoReveal = false
                        let radius = min(size.width, size.height) * 0.35
                        var previous: CGPoint?
                        // Sweep a brush diagonally while keeping its glow in the flow field.
                        for step in 0...130 {
                            if Task.isCancelled { return }
                            let t = CGFloat(step) / 130
                            let point = CGPoint(x: size.width * (0.07 + t * 0.86),
                                                y: size.height / 2 + radius * 0.69 * sin(t * 14 * .pi))
                            paint(from: previous, to: point, in: size, using: controller)
                            previous = point
                            do { try await Task.sleep(for: .milliseconds(21)) } catch { return }
                        }
                        withAnimation(.easeOut(duration: 0.45)) { demoReveal = true }
                        do { try await Task.sleep(for: .seconds(1.3)) } catch { return }
                        demoMystery = demoMystery.next
                    }
                }
            } controls: {
                VStack(spacing: 15) {
                    Text(illuminated ? mystery.rawValue : "Brush the current to uncover the secret.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(illuminated ? accent : .white.opacity(0.8))
                    HStack(spacing: 12) {
                        Button("Erase", systemImage: "eraser") { erase() }
                            .labelStyle(.iconOnly)
                            .accessibilityIdentifier("inkErase")
                        Button(illuminated ? "Hide" : "Reveal", systemImage: illuminated ? "eye.slash" : "eye") {
                            withAnimation(paused ? nil : .easeOut(duration: 0.40)) {
                                illuminated.toggle()
                            }
                        }
                        .accessibilityIdentifier("inkReveal")
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(.black)
                        Button("Next", systemImage: "shuffle") {
                            erase()
                            mystery = mystery.next
                        }
                        .accessibilityIdentifier("inkNext")
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .tint(accent)
                }
            }
        }
    }

    private func erase() {
        mask = PaintedMask()
        lastPoint = nil
        illuminated = false
    }

    private func paint(from previous: CGPoint?, to point: CGPoint, in size: CGSize, using controller: FluidController) {
        guard size.width > 1, size.height > 1 else { return }
        if autoplay { demoMask.draw(from: previous ?? point, to: point, in: size) }
        else if !illuminated { mask.draw(from: previous ?? point, to: point, in: size) }
        if !paused {
            controller.impulse(at: UnitPoint(x: point.x / size.width, y: point.y / size.height),
                               mode: .inject, strength: 1.3, radius: 45)
        }
    }

    private func artwork(_ mystery: Mystery, in size: CGSize) -> some View {
        let length = min(size.width * 0.87, size.height * 0.82, 530)
        let color = LinearGradient(colors: [.white, accent, .white, .mint],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
        return Group {
            switch mystery {
            case .hush, .tide:
                Text(mystery.rawValue.uppercased())
                    .font(.system(size: min(size.height * 0.44, size.width * 0.285), weight: .black, design: .rounded))
                    .tracking(4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .foregroundStyle(color)
                    .frame(width: size.width * 0.87)
            case .bird, .leaf:
                Image(systemName: mystery == .bird ? "bird.fill" : "leaf.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: length, height: length)
                    .foregroundStyle(color)
            case .koi:
                Image("Koi").resizable().scaledToFit().frame(width: length, height: length)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// A finite brush grid preserves painted regions on rotation. Short, interpolated
/// segments prevent gaps when the finger moves faster than gesture updates.
private struct PaintedMask {
    static let columns = 64
    static let rows = 96
    var dabs: Set<Int> = []

    mutating func draw(from origin: CGPoint, to point: CGPoint, in size: CGSize) {
        let steps = max(1, min(160, Int(hypot(point.x - origin.x, point.y - origin.y) / 8)))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = origin.x + (point.x - origin.x) * t
            let y = origin.y + (point.y - origin.y) * t
            guard x >= 0, y >= 0, x < size.width, y < size.height else { continue }
            let col = Int(x * CGFloat(Self.columns) / size.width)
            let row = Int(y * CGFloat(Self.rows) / size.height)
            dabs.insert(row * Self.columns + col)
        }
    }
}

private struct PaintedInk: View {
    let mask: PaintedMask

    var body: some View {
        Canvas { context, size in
            let brush = min(104, max(58, min(size.width, size.height) * 0.21))
            let dx = size.width / CGFloat(PaintedMask.columns)
            let dy = size.height / CGFloat(PaintedMask.rows)
            var path = Path()
            for cell in mask.dabs {
                let x = dx * (CGFloat(cell % PaintedMask.columns) + 0.5)
                let y = dy * (CGFloat(cell / PaintedMask.columns) + 0.5)
                path.addEllipse(in: CGRect(x: x - brush / 2, y: y - brush / 2, width: brush, height: brush))
            }
            context.addFilter(.blur(radius: brush * 0.085))
            context.fill(path, with: .color(.white))
        }
    }
}
