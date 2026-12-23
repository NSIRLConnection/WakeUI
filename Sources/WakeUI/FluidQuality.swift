import Foundation
import Observation

extension FluidConfiguration {
    @MainActor func resolvingQuality() -> Self {
        guard quality == .adaptive else { return resolved(constrained: false) }
        return resolved(constrained: PowerMonitor.shared.constrained)
    }

    func resolved(constrained: Bool) -> Self {
        var result = self
        if quality == .adaptive { result.quality = constrained ? .reduced : .standard }
        if result.quality == .reduced { result.framesPerSecond = min(30, framesPerSecond) }
        return result
    }
}

// One observer for the whole process, created only by an adaptive container.
@Observable @MainActor
final class PowerMonitor: NSObject {
    static let shared = PowerMonitor()
    private(set) var constrained = false

    static func shouldReduce(lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Bool {
        lowPower || thermal == .serious || thermal == .critical
    }

    private override init() {
        super.init()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(update(_:)), name: name, object: nil)
        }
        refresh()
    }

    @objc private nonisolated func update(_ notification: Notification) {
        Task { @MainActor in self.refresh() }
    }

    private func refresh() {
        let process = ProcessInfo.processInfo
        constrained = Self.shouldReduce(lowPower: process.isLowPowerModeEnabled, thermal: process.thermalState)
    }
}
