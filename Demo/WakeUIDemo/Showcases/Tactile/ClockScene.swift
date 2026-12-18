import SwiftUI
import WakeUI

struct ClockScene: View {
    @Environment(\.showcasePaused) private var paused
    @State private var instant = Date()
    @State private var city = Meridian.local
    @State private var military = true

    private enum Meridian: String, CaseIterable {
        case local = "Local", honolulu = "Honolulu", newYork = "New York"
        case london = "London", tokyo = "Tokyo", sydney = "Sydney"

        var zone: TimeZone {
            let id: String
            switch self {
            case .local: return .autoupdatingCurrent
            case .honolulu: id = "Pacific/Honolulu"
            case .newYork: id = "America/New_York"
            case .london: id = "Europe/London"
            case .tokyo: id = "Asia/Tokyo"
            case .sydney: id = "Australia/Sydney"
            }
            return TimeZone(identifier: id) ?? .autoupdatingCurrent
        }
    }

    private let accent = Color(red: 0.59, green: 1, blue: 0.73)

    var body: some View {
        FluidReader { controller in
            TactileFrame { size in
                let diameter = min(570, min(size.width, size.height) * 0.91)
                let face = DialTime(instant: instant, zone: city.zone, military: military)
                let palette = FluidPalette([0.11, 0.24, 0.66], [0.12, 0.79, 0.86],
                                           [0.42, 1, 0.69], [0.09, 0.54, 0.64])
                FluidContainer(configuration: .init(palette: palette, speed: 65, turbulence: 0.61,
                                                    direction: .up, respectsReduceMotion: false,
                                                    style: .topographic), isPaused: paused) {
                    dial(face, diameter: diameter)
                }
                .fluidInteraction(.repel, strength: 1.5)
                .task(id: paused) {
                    guard !paused else { return }
                    while !Task.isCancelled {
                        let now = Date()
                        instant = now
                        let next = now.timeIntervalSinceReferenceDate.rounded(.down) + 1
                        let wait = next - now.timeIntervalSinceReferenceDate
                        do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    }
                }
                .onChange(of: face.second) {
                    guard !paused, size.width > 0, size.height > 0 else { return }
                    let dot = face.offset(radius: diameter * 0.455)
                    let p = UnitPoint(x: 0.5 + dot.width / size.width,
                                      y: 0.5 + dot.height / size.height)
                    controller.impulse(at: p, mode: .repel, strength: 1.45, radius: diameter * 0.088)
                }
            } controls: {
                HStack(spacing: 12) {
                    Menu {
                        Picker("Time zone", selection: $city) {
                            ForEach(Meridian.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label(city.rawValue, systemImage: "globe")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .accessibilityLabel(city.rawValue)
                    .accessibilityIdentifier("clockCity")
                    Spacer(minLength: 0)
                    Picker("Display", selection: $military) {
                        Text("12h").tag(false)
                        Text("24h").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(minWidth: 90, maxWidth: 136)
                }
                .tint(accent)
            }
        }
    }

    private func dial(_ time: DialTime, diameter: CGFloat) -> some View {
        let radius = diameter * 0.455
        let offset = time.offset(radius: radius)
        return ZStack {
            RadialGradient(colors: [.black.opacity(0.42), .black.opacity(0.06), .clear],
                           center: .center, startRadius: 0, endRadius: diameter * 0.5)
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for tick in 0..<60 {
                    let angle = CGFloat(tick) * .pi / 30
                    let isHour = tick.isMultiple(of: 5)
                    let length = diameter * (isHour ? 0.038 : 0.015)
                    func point(_ r: CGFloat) -> CGPoint {
                        CGPoint(x: center.x + sin(angle) * r, y: center.y - cos(angle) * r)
                    }
                    var stroke = Path()
                    stroke.move(to: point(radius - length))
                    stroke.addLine(to: point(radius))
                    let tint = tick < time.second ? accent : .white.opacity(isHour ? 0.82 : 0.50)
                    context.stroke(stroke, with: .color(tint), lineWidth: isHour ? 2.8 : 1.2)
                }
            }
            .accessibilityHidden(true)
            Circle()
                .fill(accent)
                .frame(width: diameter * 0.037)
                .shadow(color: accent, radius: 8)
                .offset(offset)
                .accessibilityHidden(true)
            VStack(spacing: diameter * 0.037) {
                Text(time.date.uppercased())
                    .font(.system(size: diameter * 0.036, weight: .semibold, design: .monospaced))
                    .tracking(diameter * 0.003)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: diameter * 0.63)
                Text(verbatim: time.main)
                    .font(.system(size: diameter * 0.227, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .fluidTextObstacle()
                    .minimumScaleFactor(0.68)
                    .lineLimit(1)
                    .frame(width: diameter * 0.74)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("clockMain")
                HStack(alignment: .center, spacing: diameter * 0.02) {
                    Text(verbatim: time.seconds)
                        .font(.system(size: diameter * 0.115, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .fluidTextObstacle()
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("clockSecond")
                    if let suffix = time.suffix {
                        Text(suffix)
                            .font(.system(size: diameter * 0.041, weight: .bold, design: .rounded))
                    }
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
            .animation(paused ? nil : .easeOut(duration: 0.18), value: time.second)
        }
        .frame(width: diameter, height: diameter)
    }
}

private struct DialTime {
    let date: String
    let main: String
    let second: Int
    let suffix: String?

    var seconds: String { String(format: "%02d", second) }

    init(instant: Date, zone: TimeZone, military: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let h = calendar.component(.hour, from: instant)
        let m = calendar.component(.minute, from: instant)
        second = calendar.component(.second, from: instant)
        main = String(format: "%02d:%02d", military ? h : ((h + 11) % 12 + 1), m)
        suffix = military ? nil : (h >= 12 ? "PM" : "AM")
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        format.timeZone = zone
        date = instant.formatted(format)
    }

    func offset(radius: CGFloat) -> CGSize {
        let angle = CGFloat(second) * .pi / 30
        return CGSize(width: sin(angle) * radius, height: -cos(angle) * radius)
    }
}
