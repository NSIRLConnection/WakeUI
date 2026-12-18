import Observation

/// At most one solve in flight and one pending snapshot per view. While a
/// shape animates, finish the current solve and then sample its latest pose.
@Observable @MainActor
final class ContourSampler<Key: Equatable> {
    private struct Request {
        let key: Key
        let threshold: Double
        let render: @MainActor () -> AlphaMask?
    }

    private var solved: (key: Key, field: ContourField?)?
    @ObservationIgnored private var pending: Request?
    @ObservationIgnored private var nextSample: ContinuousClock.Instant?
    @ObservationIgnored private(set) var worker: Task<Void, Never>?

    func field(for key: Key, live: Bool) -> ContourField? {
        // Keep flow continuous during animation. Discrete text and image
        // changes must never show the silhouette of the replaced content.
        live || solved?.key == key ? solved?.field : nil
    }

    func submit(_ key: Key, threshold: Double, live: Bool,
                render: @escaping @MainActor () -> AlphaMask?) {
        if !live { stop() }
        pending = Request(key: key, threshold: threshold, render: render)
        guard worker == nil else { return }
        worker = Task { await drain(live: live) }
    }

    func stop() {
        worker?.cancel()
        worker = nil
        pending = nil
        nextSample = nil
        solved = nil
    }

    private func drain(live: Bool) async {
        while pending != nil {
            if let nextSample {
                try? await Task.sleep(until: nextSample, clock: .continuous)
            }
            guard !Task.isCancelled, let request = pending else { return }
            pending = nil
            if live { nextSample = .now + .seconds(1.0 / 15) }
            var field: ContourField?
            if let mask = request.render() {
                field = await makeField(mask, threshold: request.threshold)
            }
            guard !Task.isCancelled else { return }
            solved = (request.key, field)
        }
        worker = nil
    }
}

// Only the alpha bytes cross to the cooperative thread pool.
private func makeField(_ mask: AlphaMask, threshold: Double) async -> ContourField? {
    ContourField(mask: mask, alphaThreshold: threshold)
}
