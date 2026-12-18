import SwiftUI
import WakeUI

/// An in-app keyboard. The whole layout uses 31 geometric key obstacles
/// plus one contour for the current line, fitting a single registration set.
struct KeyboardScene: View {
    @Environment(\.showcasePaused) private var paused
    @Environment(\.showcaseCinematic) private var cinematic
    @Environment(\.showcaseExporting) private var exporting
    private var autoplay: Bool { cinematic && !exporting }

    @State private var input = KeyboardLine("FLOW")
    @State private var demo = KeyboardLine("")
    @State private var highlighted: InkKey?
    @State private var event = 0
    @FocusState private var focused: Bool

    private var line: KeyboardLine { autoplay ? demo : input }
    private let accent = Color(red: 0.55, green: 0.98, blue: 0.89)

    var body: some View {
        FluidReader { controller in
            GeometryReader { proxy in
                let grid = KeyGrid(size: proxy.size)
                FluidContainer(configuration: .init(palette: .aurora, speed: 118, turbulence: 0.39,
                                                    direction: .down, respectsReduceMotion: false),
                               isPaused: paused) {
                    display(in: grid)
                    ForEach(grid.cells) { cell in
                        key(cell, grid: grid, controller: controller)
                    }
                }
                .focusable(!cinematic)
                .focused($focused)
                .onAppear { focused = !cinematic }
                .onChange(of: cinematic) { focused = !cinematic }
                .onKeyPress(phases: [.down, .repeat]) { press in
                    guard !cinematic, let key = InkKey(press: press) else { return .ignored }
                    if case let .letter(c) = key {
                        input.uppercase = press.characters == c
                    }
                    type(key, grid: grid, controller: controller)
                    return .handled
                }
                .task(id: event) {
                    guard highlighted != nil else { return }
                    do { try await Task.sleep(for: .milliseconds(145)) } catch { return }
                    highlighted = nil
                }
                .task(id: autoplay && !paused ? grid.size : nil) {
                    guard autoplay && !paused, grid.size.width > 1, grid.size.height > 1 else { return }
                    let phrases = ["MAKE WAVES", "HELLO", "IN MOTION"]
                    while !Task.isCancelled {
                        for phrase in phrases {
                            demo = KeyboardLine("")
                            for character in phrase {
                                guard !Task.isCancelled else { return }
                                let key: InkKey = character == " " ? .space : .letter(String(character))
                                type(key, grid: grid, controller: controller)
                                do { try await Task.sleep(for: .milliseconds(265)) } catch { return }
                            }
                            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                        }
                    }
                }
            }
        }
        .padding(.top, cinematic ? 0 : 54)
    }

    private func display(in grid: KeyGrid) -> some View {
        let area = grid.top
        let size = min(102, grid.size.width * 0.235, area * 0.48)
        return ZStack(alignment: .bottom) {
            Text(verbatim: exporting ? line.text : line.markedText)
                .font(.system(size: size, weight: .black, design: .rounded))
                .tracking(1)
                .foregroundStyle(.white)
                .fluidTextObstacle()
                .lineLimit(1)
                .minimumScaleFactor(0.11)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .shadow(color: .black.opacity(0.68), radius: 8, y: 3)
                .opacity(line.text.isEmpty ? 0.63 : 1)
                .accessibilityLabel(line.text.isEmpty ? "Empty" : line.text)
                .accessibilityIdentifier("keyboardWord")
            if !cinematic && area > 112 {
                HStack {
                    Text("\(line.count) / \(KeyboardLine.limit)")
                        .font(.caption.monospacedDigit())
                        .accessibilityLabel("\(line.count) of \(KeyboardLine.limit) characters")
                    Spacer()
                    clear
                }
                .shadow(color: .black.opacity(0.6), radius: 3)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                .frame(maxWidth: grid.width)
            }
        }
        .overlay(alignment: .trailing) {
            if !cinematic && area <= 112 { clear.padding(.trailing, 5) }
        }
        .frame(width: grid.size.width, height: area)
        .position(x: grid.size.width / 2, y: area / 2)
    }

    private var clear: some View {
        Button("Clear") { input = KeyboardLine("") }
            .font(.subheadline.bold())
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.white)
            .disabled(line.text.isEmpty)
            .accessibilityIdentifier("keyboardClear")
    }

    private func key(_ cell: KeyGrid.Cell, grid: KeyGrid, controller: FluidController) -> some View {
        let active = cell.id == highlighted
        let caps = line.uppercase && cell.id == .shift
        let radius = min(11, cell.size.width * 0.25)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let label = cell.id.label(uppercase: line.uppercase)
        return Button {
            type(cell.id, grid: grid, controller: controller)
            focused = true
        } label: {
            Group {
                if let icon = cell.id.icon {
                    Image(systemName: icon)
                } else {
                    Text(verbatim: label)
                }
            }
            .font(.system(size: min(cell.size.height * 0.54, grid.pitch * 0.52, 24),
                          weight: .semibold, design: .rounded))
            .lineLimit(1)
            .foregroundStyle(active || caps ? .black : .white)
            .frame(width: cell.size.width, height: cell.size.height)
            .background {
                shape.fill(active ? .white : caps ? accent : Color(red: 0.095, green: 0.107, blue: 0.186))
                    .overlay(shape.stroke(.white.opacity(active ? 1 : 0.18), lineWidth: 1))
                    .shadow(color: active ? accent : .clear, radius: 12)
                    .fluidObstacle(.roundedRectangle(cornerRadius: radius))
            }
            // Allow taps throughout the gutters while keeping the flow channels open.
            .padding(grid.gap / 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("key" + cell.id.name)
        .accessibilityLabel(label)
        .accessibilityAddTraits(caps ? .isSelected : [])
        .allowsHitTesting(!cinematic)
        .position(cell.center)
    }

    private func type(_ key: InkKey, grid: KeyGrid, controller: FluidController) {
        if autoplay { demo.type(key) }
        else { input.type(key) }
        highlighted = key
        event += 1
        guard !paused, grid.size.width > 0, grid.size.height > 0,
              let cell = grid.cells.first(where: { $0.id == key }) else { return }
        let x = cell.center.x / grid.size.width
        let y = (cell.center.y - cell.size.height * 0.5) / grid.size.height
        controller.impulse(at: UnitPoint(x: x, y: y), mode: .inject, strength: 2.8,
                           radius: max(33, grid.pitch * 1.55))
        controller.impulse(at: UnitPoint(x: x, y: y), mode: .stir, strength: 0.8,
                           radius: grid.pitch * 1.3, velocity: CGVector(dx: 80, dy: 450))
    }
}

private enum InkKey: Hashable {
    case letter(String), shift, delete, space, left, right

    init?(press: KeyPress) {
        guard press.modifiers.intersection([.command, .option, .control]).isEmpty else { return nil }
        switch press.key {
        case .space: self = .space
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .delete: self = .delete
        default:
            let c = press.characters.uppercased()
            guard c.count == 1, "ABCDEFGHIJKLMNOPQRSTUVWXYZ".contains(c) else { return nil }
            self = .letter(c)
        }
    }

    var icon: String? {
        switch self {
        case .shift: "shift.fill"
        case .delete: "delete.left"
        case .left: "chevron.left"
        case .right: "chevron.right"
        default: nil
        }
    }

    var name: String {
        switch self {
        case let .letter(c): c
        case .shift: "Shift"
        case .delete: "Delete"
        case .space: "Space"
        case .left: "Left"
        case .right: "Right"
        }
    }

    func label(uppercase: Bool) -> String {
        switch self {
        case let .letter(c): uppercase ? c : c.lowercased()
        case .space: "space"
        case .left: "Move cursor left"
        case .right: "Move cursor right"
        default: name
        }
    }
}

private struct KeyboardLine {
    static let limit = 24
    private var letters: [Character]
    private var caret: Int
    var uppercase = true

    init(_ word: String) {
        letters = Array(word.prefix(Self.limit))
        caret = letters.count
    }

    var text: String { String(letters) }
    var count: Int { letters.count }
    var markedText: String {
        if letters.isEmpty { return "Type" }
        if caret == letters.count { return text }
        return String(letters.prefix(caret)) + "│" + String(letters.dropFirst(caret))
    }

    mutating func type(_ key: InkKey) {
        switch key {
        case .shift: uppercase.toggle()
        case .left: caret = max(0, caret - 1)
        case .right: caret = min(letters.count, caret + 1)
        case .delete:
            if caret > 0 {
                caret -= 1
                letters.remove(at: caret)
            }
        case .space: insert(" ")
        case let .letter(c):
            if let first = (uppercase ? c : c.lowercased()).first { insert(first) }
        }
    }

    private mutating func insert(_ c: Character) {
        guard letters.count < Self.limit else { return }
        letters.insert(c, at: caret)
        caret += 1
    }
}

private struct KeyGrid {
    struct Cell: Identifiable {
        let id: InkKey
        let size: CGSize
        let center: CGPoint
    }

    let size: CGSize
    let width: CGFloat
    let pitch: CGFloat
    let gap: CGFloat
    let top: CGFloat
    let cells: [Cell]

    init(size: CGSize) {
        self.size = size
        width = min(max(1, size.width - 14), 650)
        pitch = width / 10
        gap = min(8, pitch * 0.17)
        let row = min(72, size.height * 0.146, pitch * 1.54)
        top = max(0, size.height - 4 * row - 10)
        let rows: [[InkKey]] = [
            "QWERTYUIOP".map { .letter(String($0)) },
            "ASDFGHJKL".map { .letter(String($0)) },
            [.shift] + "ZXCVBNM".map { .letter(String($0)) } + [.delete],
            [.left, .space, .right]
        ]
        var result = [Cell]()
        for (r, keys) in rows.enumerated() {
            var x = (size.width - width) / 2 + (r == 1 ? pitch / 2 : 0)
            for key in keys {
                let units: CGFloat = switch key {
                case .letter: 1
                case .delete, .shift: 1.5
                case .left, .right: 2
                case .space: 6
                }
                let cellSize = CGSize(width: max(1, units * pitch - gap), height: max(1, row - gap))
                let position = CGPoint(x: x + units * pitch / 2, y: top + row * (CGFloat(r) + 0.5))
                result.append(Cell(id: key, size: cellSize, center: position))
                x += units * pitch
            }
        }
        cells = result
    }
}
