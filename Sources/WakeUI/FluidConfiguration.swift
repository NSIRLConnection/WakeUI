/// Four sRGB color stops across the current. Components are in the range 0...1.
public struct FluidPalette: Equatable, Sendable {
    public var start: SIMD3<Float>
    public var middleStart: SIMD3<Float>
    public var middleEnd: SIMD3<Float>
    public var end: SIMD3<Float>

    public init(_ start: SIMD3<Float>, _ middleStart: SIMD3<Float>,
                _ middleEnd: SIMD3<Float>, _ end: SIMD3<Float>) {
        self.start = start
        self.middleStart = middleStart
        self.middleEnd = middleEnd
        self.end = end
    }

    public static let aurora = Self([0.03, 0.58, 1], [0.15, 0.96, 0.95],
                                    [0.61, 0.39, 1], [1, 0.36, 0.57])
    public static let tide = Self([0.17, 0.32, 1], [0.06, 0.66, 1],
                                  [0.03, 0.96, 0.78], [0.81, 1, 0.64])
    public static let ember = Self([0.73, 0.11, 0.71], [1, 0.18, 0.37],
                                   [1, 0.49, 0.12], [1, 0.92, 0.48])
}

/// Appearance and timing for an entire fluid container.
public struct FluidConfiguration: Equatable, Sendable {
    public enum Direction: CaseIterable, Sendable {
        case right, down, left, up
    }

    /// The standard policy keeps the requested rate and original grid.
    /// Adaptive switches to reduced quality in Low Power Mode or at serious
    /// or critical thermal pressure, and restores the request on recovery.
    public enum Quality: Sendable { case standard, adaptive, reduced }

    public var quality: Quality = .standard
    public var style: FluidStyle
    public var palette: FluidPalette
    /// Nominal speed in points per second, limited to 0...480.
    public var speed: Double
    /// Strength of the ambient eddies, from 0 (laminar) to 1.
    public var turbulence: Double
    public var direction: Direction
    /// Target refresh rate, limited to 1...120. Actual rates depend on the display.
    public var framesPerSecond: Int
    /// Defaults to a still image when Reduce Motion is on. Disable only to offer your own control.
    public var respectsReduceMotion: Bool

    public init(
        palette: FluidPalette = .aurora,
        speed: Double = 125,
        turbulence: Double = 0.55,
        direction: Direction = .right,
        framesPerSecond: Int = 60,
        respectsReduceMotion: Bool = true,
        style: FluidStyle = .filaments
    ) {
        self.style = style
        self.palette = palette
        self.speed = speed
        self.turbulence = turbulence
        self.direction = direction
        self.framesPerSecond = framesPerSecond
        self.respectsReduceMotion = respectsReduceMotion
    }

    public init(
        palette: FluidPalette = .aurora,
        speed: Double = 125,
        turbulence: Double = 0.55,
        direction: Direction = .right,
        framesPerSecond: Int = 60,
        respectsReduceMotion: Bool = true,
        style: FluidStyle = .filaments,
        quality: Quality
    ) {
        self.init(palette: palette, speed: speed, turbulence: turbulence, direction: direction,
                  framesPerSecond: framesPerSecond, respectsReduceMotion: respectsReduceMotion, style: style)
        self.quality = quality
    }
}
