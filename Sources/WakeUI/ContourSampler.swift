import Foundation
import Observation

/// At most one solve in flight and one pending snapshot per view. While a
/// shape animates, finish the current solve and then sample its latest pose.
@Observable @MainActor
final class ContourSampler<Key: Equatable> {
    private struct Request {
        let key: Key
        let size: CGSize
        let threshold: Double
        let render: @MainActor () -> AlphaMask?
    }

    private var solved: (key: Key, size: CGSize, field: ContourField?)?
    @ObservationIgnored private var staticKey: Key?
    @ObservationIgnored private var pending: Request?
    @ObservationIgnored private var nextSample: ContinuousClock.Instant?
    @ObservationIgnored private(set) var worker: Task<Void, Never>?

    func field(for key: Key, live: Bool) -> ContourField? {
        // Keep flow continuous during animation. Discrete text and image
        // changes must never show the silhouette of the replaced content.
        live || solved?.key == key ? solved?.field : nil
    }

    func submit(_ key: Key, size: CGSize, threshold: Double, live: Bool,
                render: @escaping @MainActor () -> AlphaMask?) {
        let identity = live ? nil : key
        if staticKey != identity {
            stop()
            staticKey = identity
        }
        if !live { nextSample = .now + .milliseconds(100) }
        pending = Request(key: key, size: size, threshold: threshold, render: render)
        guard worker == nil else { return }
        worker = Task { await drain(live: live) }
    }

    func stop() {
        worker?.cancel()
        worker = nil
        staticKey = nil
        pending = nil
        nextSample = nil
        solved = nil
    }

    private func drain(live: Bool) async {
        while !Task.isCancelled {
            guard let request = pending else { worker = nil; return }
            // Render the first mask immediately, even during a resize. Later
            // size changes extend the deadline until the layout settles.
            if !live, solved?.size == request.size {
                pending = nil
                continue
            }
            if solved != nil, let nextSample, .now < nextSample {
                do { try await Task.sleep(until: nextSample, clock: .continuous) }
                catch { return }
                continue
            }
            pending = nil
            if live { nextSample = .now + .seconds(1.0 / 15) }
            var field: ContourField?
            if let mask = request.render() {
                field = await makeField(mask, threshold: request.threshold)
            }
            guard !Task.isCancelled else { return }
            // A resize can arrive during the off-actor solve. Don't install a
            // superseded size over an already visible mask. Live masks still
            // publish each completed sample so animation can't starve them.
            if !live, solved != nil, let pending, pending.size != request.size { continue }
            solved = (request.key, request.size, field)
        }
    }
}

// Only the alpha bytes cross to the cooperative thread pool.
private func makeField(_ mask: AlphaMask, threshold: Double) async -> ContourField? {
    ContourField(mask: mask, alphaThreshold: threshold)
}
