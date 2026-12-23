# WakeUI performance

## Run Bench in 1.1

[Watch a 16-second Bench run](https://github.com/NSIRLConnection/WakeUI-Media/blob/1.1.0/Documentation/Demos/bench.mp4) from setup through results. The video speeds up setup by 1.5× and measurement by 2×. It shows a Release build in Simulator, where FPS measures submission cadence.

Open **Studio → Bench** or launch the demo with `-showBench`. Select one rate or **All**, then start the run. Keep the app active and the window size fixed. Use a Release build on hardware with the debugger and Metal validation off for representative numbers.

For each requested rate (30, 60 or 120 fps), Bench cycles through all six styles in forward and reverse order. Each pass warms up for 60 frames at the start and 20 after each style change. It measures 60 frames per block, giving 720 samples per rate and 2,160 for **All**. The scene uses a single WAKE contour, the Aurora palette, a downward current and a fixed 1/60-second step. Requested rates can exceed the panel’s refresh rate.

The report shows median, p95 and maximum GPU duration and the measured frame rate. Bench samples Low Power Mode and thermal state at the first measured frame of each block. The results flag conditions that may affect timings. Export the per-frame data as CSV to compare runs on the same device and at matching grid sizes. A blank GPU duration means Metal did not report a valid measurement. Simulator uses submission timestamps. A submission rate does not measure display refresh. The CSV records the clock used for each sample.

## WakeUI 1.0 reference measurements

On a physical iPhone 11 Pro Max, all six styles sustained about 60 fps in the demo’s WAKE scene. The final run recorded 720 frames, with a maximum measured GPU time of 5.94 ms. At 60 fps, each display interval is approximately 16.67 ms. A real application also needs time for layout, compositing and other work.

## GPU time by style

The first two numeric columns compare medians from two runs. All GPU times are in milliseconds. The 95th percentile, maximum and frame rate describe the final run.

| Style | Initial median | Final median | Final p95 | Final max | Displayed fps |
| --- | ---: | ---: | ---: | ---: | ---: |
| Filaments | 6.04 | 5.77 | 5.87 | 5.94 | 59.84 |
| Ink | 12.13 | 4.58 | 4.69 | 4.82 | 59.84 |
| Silk | 4.19 | 4.02 | 4.12 | 4.17 | 59.84 |
| Particles | 6.96 | 3.34 | 3.41 | 3.45 | 59.83 |
| Smoke | 12.87 | 4.30 | 4.41 | 4.56 | 59.83 |
| Topographic | 4.42 | 4.19 | 4.28 | 4.37 | 59.83 |

Ink and Smoke originally evaluated several layers of noise at each drawable pixel. The optimized shader evaluates the density on a 394 × 270 simulation grid and samples it in stream coordinates, keeping edge shading at drawable resolution. This adds a single R16Float texture only for those two styles. Particle visibility now uses the current positions of solids and the alpha of a revealed backdrop.

The two builds also differ in lighting and occlusion. The device can change GPU frequency between runs. Treat these figures as measurements of the builds as a whole. They do not isolate any individual edit.

## Test setup

- Apple A13 GPU, iPhone 11 Pro Max, iOS 27.3, Xcode 27.2, Release, portrait, Low Power Mode off. The observed thermal state was nominal at each sample block.
- The demo rendered WAKE with a single cached text contour, the default Aurora palette and a downward current on a 1242 × 1818 drawable. There was no active touch or motion input.
- A temporary timing build cycled through the six styles in declaration order, then in reverse. Each pass used 60 initial warm-up frames, 20 warm-up frames after each change and 60 measured frames per block. Each build yielded 120 measured frames per style, or 720 in total. Simulation time advanced by a fixed 1/60 second per frame, independently of the measured presentation timestamps.
- GPU time measures the full WakeUI Metal command buffer from GPU start to completion. The display rate uses the mean interval between successive drawable presentation timestamps within each block. No within-block interval exceeded 25 ms during the final run. All measured timestamps were valid. The first frame of each block has a relative presentation time of zero.
- The timing build ran without a debugger or Metal validation attached. Separate correctness tests exercised the shaders with API validation. This historical build predates the optional 1.1 frame observer.
- The test excludes initial shader compilation, first-time contour solving, continuous mask changes, sustained thermal load, memory pressure and battery use. It does not establish performance on other hardware or at 120 Hz.

[Download all 1,440 frame samples](StyleTimings.csv).

## Tuning an app

Use a 30 fps configuration for a subtle or persistent background. Keep a single container behind a group of controls when they should share a current. Reuse the same contour ID when moving a view. Change the ID when the silhouette changes. Use `isPaused` for an offscreen surface that remains in the hierarchy.

A container uses a pair of dye history textures and a stream field. Contour scenes add one shared scratch stream texture plus a cached displacement texture for each active mask. Particles allocate a separate buffer for up to 16,384 points. The contour textures do not depend on screen scale. Test the actual mix of effects on the slowest device you support.
