import SwiftUI
import WakeUI

/// Move the stones, then let WakeUI carry the boats around them. The scene reads
/// positions only to bank the folded hulls and count crossings between the buoys.
struct BoatsScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    @Environment(\.showcasePaused) private var paused
    @State private var fleet = Fleet()
    @State private var preview = Fleet()
    @State private var stones = Self.start
    private static let start = [
        UnitPoint(x: 0.27, y: 0.36), UnitPoint(x: 0.71, y: 0.46), UnitPoint(x: 0.43, y: 0.61)
    ]
    private let water = FluidPalette([0.04,0.26,0.50], [0.07,0.88,0.79],
                                     [0.14,0.63,0.93], [0.08,0.34,0.58])
    private var sailing: Fleet { cinematic && !exporting ? preview : fleet }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let side = min(86, max(48, min(size.width, size.height) * 0.17))
            let river = FluidConfiguration(palette: water, speed: min(125, max(40, size.height / 8)),
                                           turbulence: 0.53, direction: .down, respectsReduceMotion: false)
            FluidContainer(configuration: river, isPaused: paused) {
                LinearGradient(colors: [.black.opacity(0.2), .teal.opacity(0.09), .black.opacity(0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        guard !cinematic else { return }
                        launch(x: point.x / max(1, size.width), in: size)
                    }
                    .accessibilityHidden(true)

                HarborGate()
                    .frame(width: size.width * 2 * Fleet.halfWidth, height: 32)
                    .position(x: size.width / 2, y: size.height * Fleet.finish)
                    .allowsHitTesting(false).accessibilityHidden(true)

                ForEach(sailing.boats) { boat in
                    DriftingBoat(boat: boat, length: side, river: size, fleet: sailing)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                ForEach(stones.indices, id: \.self) { i in
                    RiverStone(index: i, point: $stones[i], size: size,
                               diameter: side * [1.17, 1.30, 0.93][i])
                        .allowsHitTesting(!cinematic).accessibilityHidden(cinematic)
                }
            }
            .coordinateSpace(name: "paperRiver")
            .fluidInteraction(cinematic ? .none : .stir, strength: 2.2)
            .clipped()
            .overlay {
                if !cinematic { controls(size: size) }
            }
            .onChange(of: cinematic) { if !cinematic { preview = Fleet() } }
        }
    }

    private func launch(x: CGFloat, in size: CGSize) {
        let origin = UnitPoint(x: min(0.89, max(0.11, x)),
                               y: min(0.29, max(0.14, 88 / max(1, size.height))))
        fleet.launch(at: origin)
    }

    private func controls(size: CGSize) -> some View {
        VStack(spacing: 0) {
            if size.height > 490, fleet.boats.count == 4 {
                PlayHint(symbol: "water.waves", text: "Tap to launch. Drag stones to steer.")
                    .padding(.horizontal, 24).padding(.top, 58)
            }
            Spacer()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(fleet.arrivals) home").font(.headline.monospacedDigit())
                        .accessibilityIdentifier("boatsHome")
                    Text("\(fleet.boats.count) afloat").font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.78))
                        .accessibilityIdentifier("boatsAfloat")
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Button("Launch", systemImage: "paperplane.fill") { launch(x: 0.5, in: size) }
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.72)
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .tint(.mint).foregroundStyle(.black).controlSize(.large)
                    .accessibilityIdentifier("boatsLaunch")
                    .accessibilityHint("Send a paper boat downstream toward the two buoys")
                Button("Reset river", systemImage: "arrow.counterclockwise") {
                    fleet = Fleet()
                    stones = Self.start
                }
                .buttonStyle(DailyRound(diameter: 44))
                .accessibilityIdentifier("boatsReset")
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 7)
            .background(.black.opacity(0.7), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .frame(maxWidth: 400)
            .padding(.horizontal, 12).padding(.bottom, size.height > 490 ? 14 : 2)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}

@MainActor @Observable
private final class Fleet {
    static let finish = 0.79
    static let halfWidth = 0.19
    var arrivals = 0
    private(set) var boats = [
        Boat(.init(x: 0.54, y: 0.20), .orange),
        Boat(.init(x: 0.78, y: 0.32), .white),
        Boat(.init(x: 0.24, y: 0.54), .yellow),
        Boat(.init(x: 0.62, y: 0.67), .pink)
    ]
    private var launches = 0

    func launch(at point: UnitPoint) {
        let colors: [Color] = [.white, .yellow, .pink, .orange]
        // Replace the oldest boat when the river fills up.
        if boats.count == 12 { boats.removeFirst() }
        boats.append(Boat(point, colors[launches % colors.count]))
        launches += 1
    }
}

@MainActor @Observable
private final class Boat: Identifiable {
    let id = UUID()
    var point: UnitPoint
    let color: Color
    var arrived = false

    init(_ point: UnitPoint, _ color: Color) {
        self.point = point
        self.color = color
    }
}

private struct DriftingBoat: View {
    @Bindable var boat: Boat
    let length: CGFloat
    let river: CGSize
    let fleet: Fleet
    @State private var bank = 0.0

    var body: some View {
        FoldedPaper(color: boat.color)
            .frame(width: length, height: length * 0.66)
            .shadow(color: .black.opacity(0.55), radius: 5, y: 6)
            .rotationEffect(.radians(bank))
            // Half a hull, plus a little water between the paper and the stone.
            .fluidDrift(position: $boat.point, drag: 0.8, edges: .wrap, clearance: length / 2 + 2)
            .onChange(of: boat.point) { old, point in
                let dx = point.x - old.x, dy = point.y - old.y
                if point.y < 0.25 { boat.arrived = false }
                // Skip a wrap to the other bank and a shove from a moved stone.
                guard hypot(dx * river.width, dy * river.height) < length / 2 else { return }
                let angle = atan2(dx, max(0.0005, abs(dy)))
                bank += (angle * 0.35 - bank) * 0.32
                if !boat.arrived && old.y < Fleet.finish && point.y >= Fleet.finish &&
                    abs(point.x - 0.5) < Fleet.halfWidth {
                    boat.arrived = true
                    fleet.arrivals += 1
                }
            }
    }
}

private struct FoldedPaper: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 66)
            func fold(_ points: [CGPoint], _ shade: Color, _ opacity: Double) {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                context.fill(path, with: .color(color))
                context.fill(path, with: .color(shade.opacity(opacity)))
                context.stroke(path, with: .color(.white.opacity(0.58)), lineWidth: 0.7)
            }
            let left = CGPoint(x: 1, y: 26), right = CGPoint(x: 99, y: 26)
            let peak = CGPoint(x: 47, y: 1), middle = CGPoint(x: 50, y: 43)
            let keel = CGPoint(x: 50, y: 64)
            fold([left, .init(x: 52, y: 18), right, middle], .black, 0.32)
            fold([.init(x: 14, y: 41), peak, middle], .white, 0.66)
            fold([peak, .init(x: 86, y: 41), middle], .black, 0.11)
            fold([left, middle, keel, .init(x: 26, y: 62)], .white, 0.27)
            fold([middle, right, .init(x: 75, y: 62), keel], .black, 0.18)
        }
    }
}

private struct RiverStone: View {
    let index: Int
    @Binding var point: UnitPoint
    let size: CGSize
    let diameter: CGFloat

    private func move(x: CGFloat, y: CGFloat) {
        let inset = diameter / 2 / max(size.width, diameter)
        let top = min(0.38, max(0.20, (52 + diameter / 2) / max(size.height, 1)))
        point = UnitPoint(x: min(1 - inset, max(inset, x)), y: min(0.70, max(top, y)))
    }

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(red: 0.48, green: 0.62, blue: 0.64),
                                          Color(red: 0.19, green: 0.30, blue: 0.35),
                                          Color(red: 0.05, green: 0.12, blue: 0.18)],
                                 center: .init(x: 0.32, y: 0.22), startRadius: 0, endRadius: diameter * 0.75))
            .overlay {
                ForEach(0..<3) { line in
                    Circle().trim(from: 0.55, to: 0.86)
                        .stroke(.white.opacity(line == 0 ? 0.74 : 0.24), style: .init(lineWidth: 1.5, lineCap: .round))
                        .padding(CGFloat(line * 5) - 2)
                }
            }
            .frame(width: diameter, height: diameter)
            .fluidObstacle(.circle)
            .shadow(color: .black.opacity(0.56), radius: 9, y: 10)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("paperRiver"))
                .onChanged { value in
                    move(x: value.location.x / max(size.width, 1), y: value.location.y / max(size.height, 1))
                })
            .accessibilityElement()
            .accessibilityLabel("Stone \(index + 1)")
            .accessibilityIdentifier("riverStone\(index)")
            .accessibilityValue("\(Int(point.x * 100)) percent across, \(Int(point.y * 100)) percent down")
            .accessibilityAdjustableAction { direction in
                move(x: point.x + (direction == .increment ? 0.08 : -0.08), y: point.y)
            }
            .accessibilityAction(named: "Move upstream") { move(x: point.x, y: point.y - 0.08) }
            .accessibilityAction(named: "Move downstream") { move(x: point.x, y: point.y + 0.08) }
            .position(x: size.width * point.x, y: size.height * point.y)
    }
}

private struct HarborGate: View {
    var body: some View {
        HStack(spacing: 0) {
            buoy(.orange)
            Rectangle()
                .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
                .frame(height: 0.5)
            buoy(.mint)
        }
        .shadow(color: .black.opacity(0.55), radius: 4, y: 3)
    }

    private func buoy(_ color: Color) -> some View {
        Capsule()
            .fill(color.gradient)
            .frame(width: 16, height: 28)
            .overlay(Rectangle().fill(.white).frame(height: 6))
            .overlay(Capsule().strokeBorder(.white.opacity(0.85)))
            .shadow(color: color.opacity(0.76), radius: 10)
    }
}
