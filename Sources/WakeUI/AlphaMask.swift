import SwiftUI

/// Coverage at the view's laid-out size. Rows start at the top, matching SwiftUI and Metal.
struct AlphaMask: Equatable, Sendable {
    let width: Int
    let height: Int
    let coverage: [UInt8]

    /// Use the same SwiftUI layout, including font fallback and symbol variants.
    @MainActor
    static func render(_ content: some View, size: CGSize, environment: EnvironmentValues,
                       pixelLimit: Int = 1024) -> AlphaMask? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else {
            return nil
        }

        let scale = min(1.5, CGFloat(min(pixelLimit, 1024)) / max(size.width, size.height))
        guard size.width * scale >= 1, size.height * scale >= 1 else { return nil }
        let renderer = ImageRenderer(content: content
            .frame(width: size.width, height: size.height)
            .environment(\.self, environment))
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }

        // Opaque black and opaque white must give identical masks.
        let width = image.width
        let height = image.height
        var coverage = [UInt8](repeating: 0, count: width * height)
        coverage.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width, space: nil,
                                    bitmapInfo: CGBitmapInfo(alpha: .alphaOnly))
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard coverage.contains(where: { $0 > 0 }) else { return nil }
        return AlphaMask(width: width, height: height, coverage: coverage)
    }
}
