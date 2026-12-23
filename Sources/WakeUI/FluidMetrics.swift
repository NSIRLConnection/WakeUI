import Metal
import SwiftUI

/// Timing of a single rendered frame. All times are in seconds.
public struct FluidFrameMetrics: Sendable {
    public let style: FluidStyle
    public let timestamp: TimeInterval
    /// True when timestamp is the drawable presentation time. Otherwise it
    /// is the CPU submission time, as on Simulator.
    public let isPresented: Bool
    /// Time since the previous frame using the same clock. Zero at startup.
    public let frameDuration: TimeInterval
    /// Time spent on the GPU for this command buffer, if reported by Metal.
    public let gpuDuration: TimeInterval?
    public let gridWidth: Int
    public let gridHeight: Int
    public let drawableWidth: Int
    public let drawableHeight: Int
    public let elementCount: Int
    /// Requested cadence after applying the quality policy.
    public let framesPerSecond: Int
}

public extension View {
    /// Observe the nearest descendant containers on the main actor. A container
    /// consumes the observer, leaving its content and refractions independent.
    /// For repeatable measurements, optionally fix the simulation step (up to 1/20 s).
    func onFluidFrame(simulationStep: TimeInterval? = nil,
                      perform action: @escaping @MainActor (FluidFrameMetrics) -> Void) -> some View {
        environment(\.fluidFrameObserver, FrameObserver(step: simulationStep, action: action))
    }
}

struct FrameObserver {
    let step: TimeInterval?
    let action: @MainActor (FluidFrameMetrics) -> Void

    var fixedStep: Float? {
        guard let step, step > 0, step.isFinite else { return nil }
        return min(FlowFrame.maximumStep, Float(step))
    }
}

extension EnvironmentValues {
    @Entry var fluidFrameObserver: FrameObserver? = nil
}

/// The GPU completion and presentation handlers can arrive in either order.
/// Keep their correlation local to this frame, without retaining the drawable.
@MainActor
final class FrameTiming {
    private var gpuFinished = false
    private var gpuDuration: TimeInterval?
    private var presentation: TimeInterval?
    private var deliver: ((TimeInterval, TimeInterval?) -> Void)?

    init(deliver: @escaping (TimeInterval, TimeInterval?) -> Void) {
        self.deliver = deliver
    }

    func observe(_ command: MTLCommandBuffer, drawable: MTLDrawable) {
        #if targetEnvironment(simulator)
        presented(at: 0)
        #else
        drawable.addPresentedHandler { @Sendable [self] drawable in
            let time = drawable.presentedTime
            Task { @MainActor in presented(at: time) }
        }
        #endif
        command.addCompletedHandler { @Sendable [self] buffer in
            guard buffer.status == .completed else { return }
            let duration = buffer.gpuEndTime - buffer.gpuStartTime
            Task { @MainActor in completed(in: duration) }
        }
    }

    func presented(at time: TimeInterval) {
        presentation = time
        finish()
    }

    func completed(in seconds: TimeInterval) {
        gpuDuration = seconds > 0 && seconds.isFinite ? seconds : nil
        gpuFinished = true
        finish()
    }

    private func finish() {
        guard gpuFinished, let presentation else { return }
        deliver?(presentation, gpuDuration)
        deliver = nil
    }
}
