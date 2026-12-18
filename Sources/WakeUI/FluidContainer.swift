import Foundation
import SwiftUI

/// A shared fluid surface behind a centered stack of SwiftUI views.
///
/// The container fills the proposed space. Give it an explicit height inside a
/// vertical scroll view. Each modifier contributes its axis-aligned bounds to
/// the nearest container. Views smaller than one point on either axis are ignored.
public struct FluidContainer<Content: View>: View {
    private let configuration: FluidConfiguration
    private let isPaused: Bool
    private let content: Content
    @Environment(\.fluidPicture) private var picture
    @Environment(\.fluidController) private var reader
    @Environment(\.fluidStyle) private var style
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var local = FluidController()

    private var effective: FluidConfiguration {
        var result = configuration
        if let style { result.style = style }
        return result
    }

    public init(
        configuration: FluidConfiguration = .init(),
        isPaused: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.configuration = configuration
        self.isPaused = isPaused
        self.content = content()
    }

    public var body: some View {
        let controller = reader ?? local
        let paused = isPaused || scene != .active || (configuration.respectsReduceMotion && reduceMotion)
            || !configuration.speed.isFinite || configuration.speed <= 0
        ZStack { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backgroundPreferenceValue(FluidAnchors.self) { anchors in
                GeometryReader { proxy in
                    FluidLayer(
                        configuration: effective,
                        isPaused: paused,
                        controller: controller,
                        elements: anchors.compactMap { anchor in
                            anchor.effect.resolve(id: anchor.id, in: proxy[anchor.bounds])
                        },
                        size: proxy.size,
                        picture: picture
                    )
                    .allowsHitTesting(false)
                    FluidInputLayer(controller: controller, paused: paused)
                }
                .accessibilityHidden(true)
            }
            // A nested container owns its anchors. Keep them out of the outer field.
            .transformPreference(FluidAnchors.self) { $0 = [] }
    }
}

/// The outline that deflects the current around a view.
public enum FluidShape: Equatable, Sendable {
    /// A circle centered in the view, sized to its shorter dimension.
    case circle
    /// A capsule spanning the full bounds of the view.
    case capsule
    /// A rectangle with the corner radius in points, capped at half the shorter side.
    case roundedRectangle(cornerRadius: CGFloat)
}

public extension View {
    /// Deflects the current around this view. Apply after sizing the control
    /// and before adding any spacing that should remain open to the flow.
    func fluidObstacle(_ shape: FluidShape = .capsule) -> some View {
        modifier(FluidRegistration(effect: .obstacle(shape)))
    }

    /// Emits fluid at this view's center. Strength is limited to 0...4, with 0 disabling emission.
    func fluidEmitter(strength: Double = 1) -> some View {
        modifier(FluidRegistration(effect: .emitter(strength)))
    }

    /// Pulls fluid toward this view's center. Strength is limited to 0...4, with 0 disabling attraction.
    func fluidAttractor(strength: Double = 1) -> some View {
        modifier(FluidRegistration(effect: .attractor(strength)))
    }
}

struct FluidRegistration: ViewModifier {
    @State private var id = UUID()
    let effect: FluidEffect

    func body(content: Content) -> some View {
        // Append so that stacked modifiers and registered descendants coexist.
        content.transformAnchorPreference(key: FluidAnchors.self, value: .bounds) { [id, effect] values, bounds in
            values.append(FluidAnchor(id: id, effect: effect, bounds: bounds))
        }
    }
}

private struct FluidAnchor {
    let id: UUID
    let effect: FluidEffect
    let bounds: Anchor<CGRect>
}

private enum FluidAnchors: PreferenceKey {
    static var defaultValue: [FluidAnchor] { [] }

    static func reduce(value: inout [FluidAnchor], nextValue: () -> [FluidAnchor]) {
        value.append(contentsOf: nextValue())
    }
}

/// Resolved in container-local points, independent of the drawable's pixel scale.
struct FluidElement: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case obstacle, emitter, attractor, contour(ContourField) }

    let id: UUID
    let frame: CGRect
    let kind: Kind
    let radius: CGFloat
    let strength: Double
}

enum FluidEffect: Equatable, Sendable {
    case obstacle(FluidShape)
    case emitter(Double)
    case attractor(Double)
    case contour(ContourField?)

    func resolve(id: UUID, in bounds: CGRect) -> FluidElement? {
        guard bounds.size.width >= 1, bounds.size.height >= 1,
              Float(bounds.midX).isFinite, Float(bounds.midY).isFinite,
              Float(bounds.width).isFinite, Float(bounds.height).isFinite else { return nil }

        let diameter = min(bounds.width, bounds.height)
        var radius = diameter / 2
        var frame = bounds
        let kind: FluidElement.Kind
        let strength: Double
        switch self {
        case .obstacle(let shape):
            kind = .obstacle
            strength = 1
            switch shape {
            case .circle:
                frame = CGRect(x: bounds.midX - radius, y: bounds.midY - radius,
                               width: diameter, height: diameter)
            case .capsule:
                break
            case .roundedRectangle(let requested):
                radius = requested.isFinite ? min(max(0, requested), radius) : 0
            }
        case .emitter(let value):
            kind = .emitter
            strength = value
        case .attractor(let value):
            kind = .attractor
            strength = value
        case .contour(let field):
            guard let field else { return nil }
            kind = .contour(field)
            strength = 1
        }
        guard strength.isFinite, strength > 0 else { return nil }
        return FluidElement(id: id, frame: frame, kind: kind, radius: radius, strength: min(strength, 4))
    }
}
