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
