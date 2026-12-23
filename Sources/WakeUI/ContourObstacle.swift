import SwiftUI

public extension Text {
    /// Deflects the current around the visible ink of this Text.
    ///
    /// Style the text first, then apply layout modifiers such as a frame or
    /// position. Connected marks share a boundary. Spaces remain open.
    @MainActor func fluidTextObstacle() -> some View {
        contourObstacle(id: self, alphaThreshold: 0.5, live: false)
    }
}

public extension Image {
    /// Deflects the current around an SF Symbol or an image's opaque regions.
    ///
    /// Apply after `resizable()` and before `scaledToFit()`, `frame` or positioning.
    /// Pixels with alpha at or above the threshold (0...1) act as solid material.
    /// Fully transparent pixels always remain open.
    @MainActor func fluidImageObstacle(alphaThreshold: Double = 0.5) -> some View {
        contourObstacle(id: self, alphaThreshold: alphaThreshold, live: false)
    }
}

public extension Shape {
    /// Deflects flow around the filled path, tracking changes to the shape's
    /// animatable data. Apply directly to the shape before styling and sizing it.
    /// Animated masks follow the path at up to 15 Hz and 384 pixels per axis.
    ///
    /// For stroked outlines or even-odd fills, style the shape first and use
    /// `fluidContour(id:alphaThreshold:)` on the resulting view.
    @MainActor func fluidShapeObstacle() -> some View {
        background {
            ShapeBoundary(shape: self)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

public extension View {
    /// Uses a SwiftUI snapshot of this view as one obstacle.
    ///
    /// Change `id` whenever the visible silhouette changes. Sizing, font and
    /// layout changes are tracked automatically. Moving the obstacle reuses
    /// its mask. Include styling and clipping before this modifier.
    ///
    /// Pixels meeting `alphaThreshold` (0...1) are solid, except fully clear
    /// pixels. Live masks sample up to 15 times per second at up to 384 pixels
    /// on their longest side. SwiftUI's ImageRenderer draws an independent
    /// copy of the content. Use value-driven views. Platform views, video
    /// layers and content relying on private child state may render differently.
    @MainActor func fluidContour<ID: Hashable>(id: ID, alphaThreshold: Double = 0.5) -> some View {
        contourObstacle(id: id, alphaThreshold: alphaThreshold, live: true)
    }

}

private extension View {
    @MainActor func contourObstacle<ID: Equatable>(id: ID, alphaThreshold: Double,
                                                  live: Bool) -> some View {
        let threshold = alphaThreshold.isFinite ? min(1, max(0, alphaThreshold)) : 0.5
        return background {
            GeometryReader { proxy in
                ContourBoundary(id: id, content: self, size: proxy.size, threshold: threshold, live: live)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// Interpolate alongside the visible Shape. Keying by its actual path also
// handles changes to values that do not participate in animatableData.
struct ShapeBoundary<S: Shape>: View, Animatable {
    nonisolated var shape: S
    nonisolated var animatableData: S.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let path = shape.path(in: CGRect(origin: .zero, size: proxy.size))
            ContourBoundary(id: path, content: shape.fill(.white), size: proxy.size,
                            threshold: 0.5, live: true)
        }
    }
}

private struct ContourBoundary<ID: Equatable, Content: View>: View {
    let id: ID
    let content: Content
    let size: CGSize
    let threshold: Double
    let live: Bool

    @Environment(\.self) private var environment
    @State private var sampler = ContourSampler<MaskKey>()

    private struct Layout: Equatable {
        let key: MaskKey
        let size: CGSize
    }

    // The shader maps a mask to the element's current bounds. Changing
    // only the size can reuse the last mask while a replacement is pending.
    private struct MaskKey: Equatable {
        let id: ID
        let threshold: Double
        let imageScale: Image.Scale
        let variants: SymbolVariants
        let colorScheme: ColorScheme
        let displayScale: CGFloat
        let font: Font?
        let dynamicType: DynamicTypeSize
        let weight: LegibilityWeight?
        let direction: LayoutDirection
        let locale: Locale
        let alignment: TextAlignment
        let caseStyle: Text.Case?
        let lineLimit: Int?
        let lineSpacing: CGFloat
        let minimumScale: CGFloat
        let truncation: Text.TruncationMode
        let tightening: Bool
    }

    var body: some View {
        let key = MaskKey(
            id: id, threshold: threshold,
            imageScale: environment.imageScale, variants: environment.symbolVariants,
            colorScheme: environment.colorScheme, displayScale: environment.displayScale,
            font: environment.font, dynamicType: environment.dynamicTypeSize,
            weight: environment.legibilityWeight, direction: environment.layoutDirection,
            locale: environment.locale, alignment: environment.multilineTextAlignment,
            caseStyle: environment.textCase, lineLimit: environment.lineLimit,
            lineSpacing: environment.lineSpacing, minimumScale: environment.minimumScaleFactor,
            truncation: environment.truncationMode, tightening: environment.allowsTightening
        )
        let field = sampler.field(for: key, live: live)
        Color.clear
            .modifier(FluidRegistration(effect: .contour(field)))
            .task(id: Layout(key: key, size: size)) {
                // A retained tab can reappear with exactly the same layout.
                guard !Task.isCancelled else { return }
                sampler.submit(key, size: size, threshold: threshold, live: live) { [content, size, environment, live] in
                    AlphaMask.render(content, size: size, environment: environment,
                                     pixelLimit: live ? 384 : 1024)
                }
            }
            .onDisappear { sampler.stop() }
    }
}
