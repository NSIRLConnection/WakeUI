# WakeUI 1.1.1

- Added an optional `clearance` to `.fluidDrift`. Drifters slide around geometric obstacles instead of passing under them, and move aside when an obstacle moves over them, even while paused. Existing drifters behave as before.
- Fixed Paper Boats hiding under stones, or stalling there.
- Moved the demo videos to [WakeUI-Media](https://github.com/NSIRLConnection/WakeUI-Media). Adding the package no longer downloads them.

# WakeUI 1.1.0

- Added `.fluidDrift` for SwiftUI views that ride the current and `await controller.velocity(at:)` for sampling the field.
- Added trigger-driven `.fluidPulse` and `.transition(.fluidReveal)`.
- Added optional adaptive quality, reduced quality and a frame timing callback. Existing configurations keep standard quality.
- Fixed 2D rotation of geometric obstacles, text and image contours. Apply the rotation after registration.
- Added Paper Boats and Checkout to the demo and extended the tour to 54 seconds. Studio’s Bench measures all six styles and exports CSV.

# WakeUI 1.0.1

- Preserved steering and moving-obstacle glow while paused, including at zero speed. Smoothed steering on resume and kept stir taps through small follow-up movements.
- Accounted for uneven frame intervals and timed touch input within slow frames.
- Kept static image and text obstacles in place while resizing. Improved recovery from temporary rendering failures.
- Restarted Ocean Depths at the surface when re-entering Cinematic Mode. Added coverage for the exported wallpaper itself.

- Added Intel macOS builds with the same half-float texture format. Apple silicon keeps its native `Float16` path.
- Moved shared Metal pipeline creation off the main actor. A failed load can be retried. The macOS surface now specifies sRGB explicitly.
- Preserved paused input, ink and particles across layout changes and wallpaper export. Backdrop and refraction uploads now wait for resizing to settle.
- Fixed slow drags, crosswind reversals and motion at low requested frame rates.
- Improved long-running animation precision. Ink, Smoke and backdrop reveal use a new noise pattern to preserve fine detail over time.
- Fixed right-to-left reveals and preserved shadows and badges when fully revealed or using Reduce Motion. Apply `.clipped()` to keep a hard edge.
- Kept the selected song and city after cinematic previews. The demo prevents Auto-Lock while recording, reports interruptions and cleans up abandoned exports on launch.

# Demo update

- Added [16 interactive showcases](Documentation/Showcase.md), a hands-free tour, wallpaper export and silent recording.
- Added UI tests for the scene browser, all sixteen interactions and the export previews. The Swift package API and renderer are unchanged.

# WakeUI 1.0.0

First public release for Swift 6, iOS 17 and macOS 14. Existing `FluidContainer`, obstacle, emitter, attractor, text and image call sites are supported. The default presentation remains Filaments with touch, scroll and tilt disabled.

## Features

- Stir, inject ink, repel and create vortices with multiple touches on iOS or a pointer on macOS. `FluidReader` provides a controller for programmatic impulses.
- Select Filaments, Ink, Silk, Particles, Smoke or Topographic independently of the palette.
- Use a SwiftUI shape or an explicitly invalidated view as a contour. Animated masks coalesce changes at up to 15 Hz.
- Steer the field with scroll gestures or opt in to device tilt on iOS.
- Reveal SwiftUI content, refract a static image or render a backdrop through the current around obstacles.
- Try the five experiments in Studio. The original six playground modes are still available.

## Compatibility and accessibility

- Whole threadgroups with guarded edges and separate read and write stream fields support the iOS Simulator.
- Motion-sensitive effects honor Reduce Motion by default. Standalone reveals use a crossfade and standalone refraction shows the source image under Reduce Motion.
- The SwiftUI demo provides labeled controls, pause and reset, and a simulator gust button for the tilt scene.
- Use [the performance notes](Documentation/Performance.md) for measured iPhone results, scope and tuning options.
