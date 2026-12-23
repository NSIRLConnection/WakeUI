import SwiftUI

extension EnvironmentValues {
    @Entry var pulseController: FluidController? = nil
    @Entry var fluidField: FluidField? = nil
}

public extension View {
    /// Emit an impulse when the trigger changes. Apply to a view inside a
    /// container to originate at its center, or to the entire container.
    func fluidPulse<Value: Equatable>(_ mode: FluidInteraction, trigger: Value,
                                      strength: Double = 1, radius: CGFloat = 42) -> some View {
        modifier(PulseTrigger(mode: mode, trigger: trigger, strength: strength, radius: radius))
    }
}

private struct PulseTrigger<Value: Equatable>: ViewModifier {
    let mode: FluidInteraction
    let trigger: Value
    let strength: Double
    let radius: CGFloat
    @Environment(\.fluidField) private var field
    @Environment(\.pulseController) private var parent
    @Environment(\.fluidController) private var reader
    @State private var local = FluidController()
    @State private var center: CGPoint?

    func body(content: Content) -> some View {
        if let field, let parent {
            content
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let frame = proxy.frame(in: .named(field.id))
                    return CGPoint(x: frame.midX, y: frame.midY)
                } action: { center = $0 }
                .onChange(of: trigger) {
                    parent.impulse(at: field.unitPoint(center), mode: mode, strength: strength, radius: radius)
                }
        } else {
            let controller = reader ?? local
            content.environment(\.fluidController, controller)
                .onChange(of: trigger) {
                    controller.impulse(at: .center, mode: mode, strength: strength, radius: radius)
                }
        }
    }
}
