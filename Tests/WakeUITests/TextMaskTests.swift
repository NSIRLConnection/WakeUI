import SwiftUI
import Testing
@testable import WakeUI

@MainActor
struct TextMaskTests {
    private let size = CGSize(width: 100, height: 100)

    @Test func closedLetterHasAnOpenCounter() throws {
        var environment = EnvironmentValues()
        environment.font = .system(size: 80, weight: .bold)
        let mask = try #require(AlphaMask.render(Text(verbatim: "O"), size: size, environment: environment))
        #expect(mask.coverage.count == mask.width * mask.height)

        let start = (mask.height / 2) * mask.width
        let row = mask.coverage[start..<(start + mask.width)]
        let left = try #require(row.firstIndex { $0 > 127 })
        let right = try #require(row.lastIndex { $0 > 127 })
        #expect(right - left > mask.width / 3) // The inherited font size was applied.
        #expect(row[(left + right) / 2] == 0)
        #expect(row.first == 0)
        #expect(row.last == 0)
    }

    @Test func crossbarIsAtTheTop() throws {
        let text = Text(verbatim: "T").font(.system(size: 80, weight: .black)).foregroundStyle(.black)
        let mask = try #require(AlphaMask.render(text, size: size, environment: EnvironmentValues()))
        let rows = (0..<mask.height).map { y in
            mask.coverage[(y * mask.width)..<((y + 1) * mask.width)].filter { $0 > 127 }.count
        }.filter { $0 > 0 }
        let top = rows.prefix(rows.count / 3).reduce(0, +)
        let bottom = rows.suffix(rows.count / 3).reduce(0, +)
        #expect(top > bottom * 3 / 2)
    }

    @Test func trackingWidensThePassageBetweenLetters() throws {
        func gap(_ tracking: CGFloat) throws -> Int {
            let text = Text(verbatim: "HH").font(.system(size: 64, weight: .heavy)).tracking(tracking)
            let bounds = CGSize(width: 200, height: 96)
            let mask = try #require(AlphaMask.render(text, size: bounds, environment: EnvironmentValues()))
            var occupied = [Bool](repeating: false, count: mask.width)
            for (index, alpha) in mask.coverage.enumerated() where alpha > 127 {
                occupied[index % mask.width] = true
            }
            let letters = occupied.split(separator: false)
            try #require(letters.count == 2)
            return letters[1].startIndex - letters[0].endIndex
        }
        let narrow = try gap(4)
        let wide = try gap(24)
        #expect(wide > narrow + 15)
    }

    @Test func whitespaceAndInvalidSizesContributeNoObstacle() {
        let environment = EnvironmentValues()
        #expect(AlphaMask.render(Text(verbatim: "   "), size: size, environment: environment) == nil)
        for width: CGFloat in [0, 0.5, .nan, .infinity] {
            let bounds = CGSize(width: width, height: 80)
            #expect(AlphaMask.render(Text(verbatim: "A"), size: bounds, environment: environment) == nil)
        }
    }

    @Test func largeBoundsLimitTextureSize() throws {
        let text = Text(verbatim: "A").font(.system(size: 128))
        let bounds = CGSize(width: 2048, height: 256)
        let mask = try #require(AlphaMask.render(text, size: bounds, environment: EnvironmentValues()))
        #expect(mask.width == 1024)
        #expect(mask.height == 128)
    }
}
