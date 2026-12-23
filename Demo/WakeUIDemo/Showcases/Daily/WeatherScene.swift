import SwiftUI
import WakeUI

private struct WeatherCard {
    enum Sky { case rain, sun, snow, stars }
    let city: String
    let degrees: Int
    let condition: String
    let breeze: Int
    let direction: FluidConfiguration.Direction
    let sky: Sky
    let precipitation: Int
    let ridges: Int

    static let places: [Self] = [
        .init(city: "Bergen", degrees: 12, condition: "Rain showers", breeze: 26,
              direction: .right, sky: .rain, precipitation: 84, ridges: 3),
        .init(city: "Lisbon", degrees: 28, condition: "Golden hour", breeze: 10,
              direction: .left, sky: .sun, precipitation: 0, ridges: 1),
        .init(city: "Sapporo", degrees: -4, condition: "Snow flurries", breeze: 17,
              direction: .down, sky: .snow, precipitation: 63, ridges: 2),
        .init(city: "Kyoto", degrees: 18, condition: "Clear night", breeze: 6,
              direction: .up, sky: .stars, precipitation: 0, ridges: 4)
    ]

    var palette: FluidPalette {
        if sky == .stars {
            return FluidPalette([0.28,0.15,0.65],[0.6,0.25,1],[0.25,0.5,1],[0.65,0.5,1])
        } else if degrees < 0 {
            return FluidPalette([0.32,0.32,0.93],[0.56,0.79,1],[0.58,0.95,1],[0.3,0.35,0.8])
        } else if degrees > 24 {
            return FluidPalette([0.42,0.11,0.88],[1,0.29,0.24],[1,0.74,0.18],[0.93,0.12,0.3])
        }
        return .tide
    }

    var windIcon: String {
        switch direction {
        case .right: "arrow.right"
        case .left: "arrow.left"
        case .down: "arrow.down"
        case .up: "arrow.up"
        }
    }
    var configuration: FluidConfiguration {
        FluidConfiguration(palette: palette, speed: Double(breeze * 7),
                           turbulence: 0.18 + Double(precipitation) * 0.009,
                           direction: direction, respectsReduceMotion: false,
                           style: sky == .rain ? .ink : sky == .sun ? .silk : .smoke)
    }
}

struct WeatherScene: View {
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseExporting) private var exporting
    @State private var index = 0
    @State private var previewIndex: Int?
    private var autoAdvance: Bool { cinematic && !exporting && !paused }
    private var card: WeatherCard {
        WeatherCard.places[cinematic && !exporting ? previewIndex ?? index : index]
    }

    var body: some View {
        GeometryReader { bounds in
            let size = bounds.size
            let compact = size.height < 490
            let top: CGFloat = cinematic ? 0 : 52
            // Full-bleed cinematic frames also extend behind the sensor housing.
            let inset: CGFloat = cinematic ? (compact ? 24 : 72) : top + (compact ? 7 : 36)
            let landscape = size.width > size.height
            FluidContainer(configuration: card.configuration, isPaused: paused) {
                LinearGradient(colors: [card.palette.dailyColors[0].opacity(0.30), .clear, .black.opacity(0.45)],
                               startPoint: .top, endPoint: .bottom)
                DailyShade(top: 0.6, bottom: 0.3)
                if card.sky != .rain {
                    let diameter = min(size.width, size.height) * (compact ? 0.18 : 0.235)
                    Circle()
                        .fill(LinearGradient(colors: [.white, card.palette.dailyColors[2]],
                                             startPoint: .topLeading, endPoint: .bottom))
                        .shadow(color: card.palette.dailyColors[2].opacity(0.95), radius: 24)
                        .frame(width: diameter, height: diameter)
                        .fluidObstacle(.circle)
                        .position(x: size.width * 0.79, y: top + (size.height - top) * 0.22)
                }
                DailyTimeline(paused: paused) { time in
                    WeatherLandscape(card: card, time: time)
                }
                .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: compact ? 0 : 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.europe.africa")
                        Text("OFFLINE PREVIEW").tracking(1.8)
                    }
                    .font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
                    Text(card.city)
                        .font(.system(size: compact ? 32 : 44, weight: .medium, design: .serif))
                        .accessibilityIdentifier("dailyCity")
                    if !compact { Spacer(minLength: 5) }
                    Text("\(card.degrees)°")
                        .font(.system(size: min(size.width * 0.43, size.height * 0.29, 188),
                                      weight: .ultraLight, design: .rounded))
                        .foregroundStyle(.white)
                        .fluidTextObstacle()
                        .lineLimit(1).minimumScaleFactor(0.52)
                        .accessibilityLabel("\(card.degrees) degrees Celsius")
                    Text(card.condition)
                        .font(compact ? .headline : .title2.weight(.semibold))
                    HStack(spacing: 20) {
                        Label("\(card.breeze) km/h", systemImage: card.windIcon)
                        Label("\(card.precipitation)%", systemImage: "drop.fill")
                    }
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .padding(.top, 5)
                    Spacer(minLength: 0)
                    if !compact { Spacer(minLength: 0) }
                }
                .shadow(color: .black.opacity(0.35), radius: 8)
                .padding(.top, inset)
                .padding(.bottom, cinematic || compact ? 0 : 66)
                .padding(.horizontal, cinematic && landscape ? 76 : 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                if !cinematic {
                    VStack {
                        Spacer()
                        HStack(spacing: 0) {
                            ForEach(WeatherCard.places.indices, id: \.self) { i in
                                Button {
                                    index = i
                                } label: {
                                    Capsule().fill(.white.opacity(index == i ? 1 : 0.38))
                                        .frame(width: index == i ? 26 : 8, height: 8)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(WeatherCard.places[i].city)
                                .accessibilityAddTraits(index == i ? .isSelected : [])
                                .accessibilityIdentifier("weatherCity\(i)")
                            }
                        }
                        .background(.black.opacity(0.4), in: Capsule())
                        .padding(.bottom, compact ? 6 : 20)
                    }
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                let d = drag.translation
                guard abs(d.width) > abs(d.height) && abs(d.width) > 36 else { return }
                change(by: d.width < 0 ? 1 : -1)
            })
            .accessibilityAction(named: "Next city") { change(by: 1) }
            .onChange(of: cinematic) { previewIndex = nil }
            .task(id: autoAdvance) {
                guard autoAdvance else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(3.6)) } catch { return }
                    guard !Task.isCancelled else { return }
                    previewIndex = ((previewIndex ?? index) + 1) % WeatherCard.places.count
                }
            }
        }
    }

    private func change(by step: Int) {
        guard !cinematic else { return }
        let count = WeatherCard.places.count
        index = (index + count + step) % count
    }
}

private struct WeatherLandscape: View {
    let card: WeatherCard
    let time: Double

    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height
            if card.sky != .sun {
                let count = card.sky == .stars ? 95 : 60 + card.precipitation
                for i in 1...count {
                    let a = Double(i)
                    let lapse = card.sky == .stars ? 0 : time
                    let speed = card.sky == .snow ? 0.095 : 0.73
                    let along = a * 0.618 + lapse * 0.004 * Double(card.breeze)
                    let across = a * 0.415 + lapse * speed * (1 + a.truncatingRemainder(dividingBy: 5) * 0.09)
                    let x = w * (along - floor(along)) + 7 * sin(a + lapse * 1.3)
                    let y = h * (across - floor(across))
                    let opacity = card.sky == .stars ? 0.44 + 0.39 * sin(time + a) : 0.18 + 0.105 * Double(i%5)
                    let shade = GraphicsContext.Shading.color(.white.opacity(opacity))
                    if card.sky == .rain {
                        var drop = Path()
                        drop.move(to: CGPoint(x: x, y: y))
                        drop.addLine(to: CGPoint(x: x+3, y: y+13))
                        g.stroke(drop, with: shade, lineWidth: 0.8)
                    } else {
                        let r = (card.sky == .snow ? 1.6 : 0.7) + Double(i%4) * 0.7
                        g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: shade)
                    }
                }
            }
            for layer in 0..<3 {
                var land = Path()
                land.move(to: CGPoint(x: 0, y: h))
                for step in 0...88 {
                    let u = Double(step) / 88
                    let angle = u * Double(card.ridges + layer + 5) + Double(layer) * 1.7
                    let ridge = 0.043 * sin(angle) + 0.024 * cos(angle * 2.21)
                    let roughness = sin(angle * 11.2) * 0.003 + sin(angle * 4.8) * 0.006
                    let y = h * (0.746 + Double(layer)*0.052 + ridge + roughness)
                    land.addLine(to: CGPoint(x: w*u, y: y))
                }
                land.addLine(to: CGPoint(x: w, y: h))
                let alpha = 0.35 + Double(layer) * 0.30
                g.fill(land, with: .color(Color(red: 0.02, green: 0.04, blue: 0.105).opacity(alpha)))
                g.stroke(land, with: .color(.white.opacity(0.19)), lineWidth: 0.75)
            }
        }
    }
}
