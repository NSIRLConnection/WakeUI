import Accelerate
import Testing
@testable import WakeUI

extension ContourField {
    // Read the upload bytes as RGBA16Float independently of the CPU representation.
    func rgba(at index: Int) -> SIMD4<Float> {
        var raw = texels[index]
        var result = SIMD4<Float>.zero
        withUnsafeMutableBytes(of: &raw) { input in
            withUnsafeMutableBytes(of: &result) { output in
                var source = vImage_Buffer(data: input.baseAddress, height: 1, width: 4, rowBytes: input.count)
                var target = vImage_Buffer(data: output.baseAddress, height: 1, width: 4, rowBytes: output.count)
                let status = vImageConvert_Planar16FtoPlanarF(&source, &target, 0)
                precondition(status == kvImageNoError)
            }
        }
        return result
    }
}

struct ContourFieldTests {
    private func mask(_ ink: (Int, Int) -> Bool) -> AlphaMask {
        let coverage: [UInt8] = (0..<(13 * 13)).map { ink($0 % 13, $0 / 13) ? 255 : 0 }
        return AlphaMask(width: 13, height: 13, coverage: coverage)
    }

    private func pixel(_ field: ContourField, _ x: Int, _ y: Int) -> SIMD4<Float> {
        field.rgba(at: (y + field.padding) * field.width + x + field.padding)
    }

    @Test func rgba16FloatLayoutCoversEveryHalfPixelOffset() throws {
        #expect(MemoryLayout<ContourField.Texel>.stride == 8)
        // Odd widths give integer offsets and even widths give half-integers.
        for width in [1023, 1024] {
            let row = AlphaMask(width: width, height: 1, coverage: .init(repeating: 255, count: width))
            let field = try #require(ContourField(mask: row))
            for x in 0..<width {
                let offset = Float(width - 1) / 2 - Float(x)
                #expect(pixel(field, x, 0) == SIMD4<Float>(offset, 0, 1, 1))
            }
            #expect(pixel(field, -1, 0) == .zero)
        }
    }

    @Test func adjacentStemsHaveSeparateCenters() throws {
        let stems = mask { x, y in
            (1...11).contains(y) && ((1...5).contains(x) || (7...11).contains(x))
        }
        let field = try #require(ContourField(mask: stems))
        // Facing edges point toward their own stems, away from the one-pixel gap.
        #expect(pixel(field, 5, 6).x < -1)
        #expect(pixel(field, 7, 6).x > 1)
        #expect(pixel(field, 6, 6).z == 0)
    }

    @Test func diagonalStrokesStayConnected() throws {
        let stroke = mask { x, y in x == y && (1...11).contains(x) }
        let field = try #require(ContourField(mask: stroke))
        let upper = pixel(field, 3, 3)
        let lower = pixel(field, 9, 9)
        #expect(upper.x > 1 && upper.y > 1)
        #expect(lower.x < -1 && lower.y < -1)
    }

    @Test func hollowLetterLeavesItsCounterOpen() throws {
        let ring = mask { x, y in
            let distance = max(abs(x - 6), abs(y - 6))
            return (3...5).contains(distance)
        }
        let field = try #require(ContourField(mask: ring))
        #expect(field.width == ring.width + 2 * field.padding)
        #expect(field.height == ring.height + 2 * field.padding)
        #expect(pixel(field, 6, 6).z == 0)
        #expect(pixel(field, 6, 2).z == 1)
        #expect(pixel(field, 6, 0).z == 0)
        #expect(field.texels.indices.allSatisfy { (0...1).contains(field.rgba(at: $0).w) })
    }

    @Test func thresholdIncludesEqualAlphaAndNeverFillsClearPixels() throws {
        let samples = AlphaMask(width: 6, height: 1, coverage: [0, 1, 127, 128, 254, 255])
        func solids(_ threshold: Double) throws -> [Bool] {
            let field = try #require(ContourField(mask: samples, alphaThreshold: threshold))
            return (0..<samples.width).map { pixel(field, $0, 0).z == 1 }
        }
        #expect(try solids(0) == [false, true, true, true, true, true])
        #expect(try solids(0.5) == [false, false, false, true, true, true])
        #expect(try solids(1) == [false, false, false, false, false, true])
        #expect(try solids(.nan) == solids(0.5))
    }

    @Test func blankAndMalformedMasksHaveNoField() {
        #expect(ContourField(mask: mask { _, _ in false }) == nil)
        #expect(ContourField(mask: AlphaMask(width: 0, height: 0, coverage: [])) == nil)
        #expect(ContourField(mask: AlphaMask(width: 3, height: 2, coverage: [255])) == nil)
    }
}
