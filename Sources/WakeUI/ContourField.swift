/// A cached set of boundary conditions. Offsets and padding are in mask pixels.
/// Each connected region gets an anchor. The whole mask needs just one body.
final class ContourField: Sendable, Hashable {
    static func == (lhs: ContourField, rhs: ContourField) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    let width: Int
    let height: Int
    let padding: Int
    let texels: [Texel]

    #if arch(x86_64)
    // Swift has no Float16 on Intel. Store the same RGBA16Float bits directly.
    typealias Texel = SIMD4<UInt16>
    private typealias Coordinate = Float
    private static let halfOne: UInt16 = 0x3c00

    // Offsets are multiples of 0.5 in -511.5...511.5 for a 1024-pixel mask.
    // Every nonzero value fits binary16 exactly, without rounding or subnormals.
    private static func halfOffset(_ value: Float) -> UInt16 {
        guard value != 0 else { return 0 }
        let sign: UInt16 = value < 0 ? 0x8000 : 0
        let exponent = UInt16(value.exponent + 15) << 10
        let fraction = UInt16(value.significandBitPattern >> (Float.significandBitCount - 10))
        return sign | exponent | fraction
    }
    #else
    typealias Texel = SIMD4<Float16>
    private typealias Coordinate = Float16
    #endif

    init?(mask: AlphaMask, alphaThreshold: Double = 0.5) {
        guard (1...1024).contains(mask.width), (1...1024).contains(mask.height),
              mask.coverage.count == mask.width * mask.height else { return nil }

        // Keep fully transparent pixels open even at threshold zero.
        let fraction = alphaThreshold.isFinite ? min(1, max(0, alphaThreshold)) : 0.5
        let cutoff = max(1, UInt8((fraction * 255).rounded(.up)))
        guard mask.coverage.contains(where: { $0 >= cutoff }) else { return nil }

        // An empty border lets the flow begin turning before it reaches the silhouette.
        let margin = 64
        let stride = mask.width + margin * 2
        let rows = mask.height + margin * 2
        var pixels = [Texel](repeating: .zero, count: stride * rows)
        var unvisited = mask.coverage
        var region = [Int]()
        for seed in unvisited.indices where unvisited[seed] >= cutoff {
            if Task.isCancelled { return nil }
            unvisited[seed] = 0
            region.removeAll(keepingCapacity: true)
            region.append(seed)
            var left = mask.width, right = 0, top = mask.height, bottom = 0
            var next = 0
            while next < region.count {
                if next.isMultiple(of: 4096), Task.isCancelled { return nil }
                let i = region[next]
                next += 1
                let x = i % mask.width, y = i / mask.width
                left = min(left, x)
                top = min(top, y)
                right = max(right, x)
                bottom = max(bottom, y)
                for ny in max(0, y - 1)...min(mask.height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(mask.width - 1, x + 1) {
                        let neighbor = ny * mask.width + nx
                        if unvisited[neighbor] >= cutoff {
                            unvisited[neighbor] = 0
                            region.append(neighbor)
                        }
                    }
                }
            }

            // Fix x and y at the same center for every point on this boundary.
            // Both components are stored so changing flow direction needs no rebuild.
            let midX = Coordinate(left + right) / 2, midY = Coordinate(top + bottom) / 2
            for i in region {
                let x = i % mask.width, y = i / mask.width
                let dx = midX - Coordinate(x), dy = midY - Coordinate(y)
                #if arch(x86_64)
                let texel: Texel = [Self.halfOffset(dx), Self.halfOffset(dy), Self.halfOne, Self.halfOne]
                #else
                let texel: Texel = [dx, dy, 1, 1]
                #endif
                pixels[(y + margin) * stride + x + margin] = texel
            }
        }
        width = stride
        height = rows
        padding = margin
        texels = pixels
    }
}
