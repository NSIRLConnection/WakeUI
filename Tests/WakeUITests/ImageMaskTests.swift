import SwiftUI
import Testing
@testable import WakeUI

@MainActor
struct ImageMaskTests {
    private let size = CGSize(width: 100, height: 60)

    // Opaque black pixels deliberately have zero luminance. The ring has a
    // transparent center and a separate translucent dot at the upper right.
    private func rasterImage(empty: Bool = false) throws -> Image {
        let alpha: [UInt8] = [
            255, 255, 255, 0, 85,
            255,   0, 255, 0,  0,
            255, 255, 255, 0,  0
        ]
        let rgba: [UInt8] = alpha.flatMap { [0, 0, 0, empty ? 0 : $0] }
        let provider = try #require(CGDataProvider(data: Data(rgba) as CFData))
        let image = try #require(CGImage(
            width: 5, height: 3, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 20,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(alpha: .premultipliedLast),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        return Image(decorative: image, scale: 1).resizable().interpolation(.none)
    }

    @Test func symbolOutlinesAndFilledSymbolsProduceDifferentMasks() throws {
        let square = CGSize(width: 96, height: 96)
        func mask(_ name: String) throws -> AlphaMask {
            let image = Image(systemName: name).resizable()
            return try #require(AlphaMask.render(image, size: square, environment: EnvironmentValues()))
        }
        let ring = try mask("circle")
        let disk = try mask("circle.fill")
        let start = ring.height / 2 * ring.width
        let middle = ring.coverage[start..<(start + ring.width)]
        #expect(middle.split(whereSeparator: { $0 < 128 }).count == 2)
        #expect(ring.coverage[start + ring.width / 2] == 0)
        // The default symbol tint can be translucent on macOS. The filled
        // center should meet the default obstacle threshold on either platform.
        #expect(disk.coverage[disk.height / 2 * disk.width + disk.width / 2] >= 128)
        #expect(disk.coverage[0] == 0)
    }

    @Test func resizableRasterPreservesTransparentRegionsAndOrientation() throws {
        let image = try rasterImage()
        for bounds in [size, CGSize(width: 60, height: 120)] {
            let mask = try #require(AlphaMask.render(image, size: bounds, environment: EnvironmentValues()))
            func sample(_ x: Int, _ y: Int) -> UInt8 {
                let column = (2 * x + 1) * mask.width / 10
                let row = (2 * y + 1) * mask.height / 6
                return mask.coverage[row * mask.width + column]
            }
            #expect(sample(0, 1) == 255)
            #expect(sample(1, 1) == 0)
            #expect(sample(2, 1) == 255)
            #expect(sample(3, 1) == 0)
            #expect((83...87).contains(sample(4, 0)))
            #expect(sample(4, 2) == 0)
        }
    }

    @Test func thresholdSelectsTranslucentPixelsWithoutFillingTheBackground() throws {
        let image = try rasterImage()
        let mask = try #require(AlphaMask.render(image, size: size, environment: EnvironmentValues()))
        let standard = try #require(ContourField(mask: mask))
        let sensitive = try #require(ContourField(mask: mask, alphaThreshold: 0.2))
        func solid(_ field: ContourField, _ x: Int, _ y: Int) -> Float {
            let column = (2 * x + 1) * mask.width / 10 + field.padding
            let row = (2 * y + 1) * mask.height / 6 + field.padding
            return field.rgba(at: row * field.width + column).z
        }
        #expect(solid(standard, 4, 0) == 0)
        #expect(solid(sensitive, 4, 0) == 1)
        #expect(solid(sensitive, 1, 1) == 0)
    }

    @Test func fullyTransparentRasterContributesNoBoundary() throws {
        let image = try rasterImage(empty: true)
        let empty = AlphaMask.render(image, size: size, environment: EnvironmentValues())
        #expect(empty == nil)
    }
}
