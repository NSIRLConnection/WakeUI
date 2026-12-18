import Foundation
import WakeUI

enum LocalRecord: Int, CaseIterable, Sendable {
    case halcyon, tide, afterglow

    var title: String {
        switch self {
        case .halcyon: "Halcyon"
        case .tide: "Glass Tide"
        case .afterglow: "Afterglow"
        }
    }

    var bpm: Int { [96, 78, 112][rawValue] }
    var beatLength: Double { 60 / Double(bpm) }
    var duration: Double { 32 * beatLength }
    var artwork: FluidPalette {
        switch self {
        case .halcyon:
            FluidPalette([0.22, 0.09, 0.55], [0.98, 0.24, 0.35], [1, 0.7, 0.31], [0.97, 0.28, 0.62])
        case .tide:
            FluidPalette([0.1, 0.19, 0.58], [0.02, 0.68, 0.86], [0.47, 1, 0.76], [0.13, 0.40, 0.91])
        case .afterglow:
            FluidPalette([0.24, 0.03, 0.36], [0.79, 0.3, 1], [0.99, 0.51, 0.76], [0.44, 0.22, 0.99])
        }
    }
}

/// Original short arrangements rendered to a memory-only mono PCM loop.
/// No microphone, music library, streaming service or bundled audio assets.
enum OriginalLoops {
    private static let rate = 22_050
    private static let tau = Double.pi * 2

    static func render(_ record: LocalRecord) throws -> Data {
        let beat = record.beatLength
        let root = [55.0, 49.0, 65.406][record.rawValue]
        let changes = [[0, -3, 5, 7], [0, 5, -2, -5], [0, 3, -2, -5]][record.rawValue]
        let motif = [[12, 19, 26, 24, 19, 31, 26, 19],
                     [24, 31, 19, 24, 36, 31, 19, 26],
                     [24, 28, 19, 31, 26, 31, 36, 28]][record.rawValue]
        let frames = Int((record.duration * Double(rate)).rounded())
        var mix = [Double](repeating: 0, count: frames)

        // Overlapping bell tails wrap into the next loop, including the last note.
        for halfBeat in 0..<64 {
            try Task.checkCancellation()
            let start = halfBeat * frames / 64
            let bar = halfBeat / 8
            let chord = changes[bar % 4]
            let note = motif[(halfBeat + (bar > 3 ? 3 : 0)) % 8]
            let pitch = root * pow(2, Double(chord + note) / 12)
            let decay = record == .tide ? 2.3 : 4.3
            let size = Int(2.1 * Double(rate))
            for j in 0..<size {
                let t = Double(j) / Double(rate)
                let phase = tau * pitch * t
                let tone = sin(phase) + 0.2 * sin(phase * 2.003) + 0.09 * sin(phase * 3.01)
                let envelope = exp(-decay * t) * min(1, t * 200) * min(1, (2.1 - t) * 16)
                let sample = tone * envelope * (halfBeat.isMultiple(of: 2) ? 0.165 : 0.092)
                mix[(start + j) % frames] += sample
                mix[(start + j + frames * 3 / 128) % frames] += sample * 0.22
            }
            guard halfBeat.isMultiple(of: 2) else { continue }
            let bass = root * pow(2, Double(chord) / 12)
            for j in 0..<Int(beat * Double(rate)) {
                let t = Double(j) / Double(rate)
                let body = sin(tau * bass * t) * sin(.pi * t / beat) * 0.19
                let kick = sin(tau * (51 * t + 4 * (1 - exp(-t * 21)))) * exp(-t * 13)
                mix[(start + j) % frames] += body + kick * 0.42
            }
        }

        let pcm = mix.map { Int16(27_000 * tanh($0)) }
        let bytes = UInt32(pcm.count * 2)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(36 + bytes)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(bytes)
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
