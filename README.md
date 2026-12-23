# WakeUI 1.0.1

WakeUI draws a Metal current behind SwiftUI controls on iOS and macOS. Drag a button to split the current, stir the flow with your fingers, or watch particles follow the contours of a moving shape.

[Install](#add-wakeui-to-an-app) · [Watch the 48-second showcase](https://github.com/NSIRLConnection/WakeUI-Media/blob/1.0.1/Documentation/Showcase.mp4) · [Studio demo](https://github.com/NSIRLConnection/WakeUI-Media/blob/1.0.1/Documentation/Studio.mp4) · [Release notes](CHANGELOG.md) · [iPhone measurements](Documentation/Performance.md) · [MIT license](LICENSE) · [Branding](BRANDING.md)

<img src="Documentation/Studio/Image.png" width="200" alt="Ink flowing around a koi cutout"> <img src="Documentation/Studio/Smoke.png" width="200" alt="Smoke around a moving six-petal bloom"> <img src="Documentation/Studio/Symbol.png" width="200" alt="Silk curving around an airplane SF Symbol"> <img src="Documentation/Studio/Scroll.png" width="200" alt="A scrollable depth scale with topographic currents">

## Try the demo

Clone the repository, open [Demo/WakeUIDemo.xcodeproj](Demo/WakeUIDemo.xcodeproj), choose the **WakeUIDemo** scheme and an iPhone or iPad simulator, then press **⌘R**. The app links the local package. To run on a physical device, set `DEVELOPMENT_TEAM` and a unique `PRODUCT_BUNDLE_IDENTIFIER` in `Demo/Signing.local.xcconfig`. Git ignores this file.

Tap **Showcase** to try [16 interactive scenes](Documentation/Showcase.md). Feed the koi, draw a wing in Wind Tunnel or play Fluid Pong with a friend. Tap **Cinematic Mode** for a continuous tour, the record button for a 48-second movie, or the share button in a scene to export a wallpaper or a 12-second clip.

<img src="Documentation/Showcase/Aquarium.jpg" width="200" alt="Koi and their wakes"> <img src="Documentation/Showcase/NowPlaying.jpg" width="200" alt="Beat-driven flow around album art"> <img src="Documentation/Showcase/WindTunnel.jpg" width="200" alt="Wind tunnel comparison"> <img src="Documentation/Showcase/GlassHome.jpg" width="200" alt="Glass tiles in a moving current">

### Playground and Studio

- Drag the center button to move it. Tap it to pause or resume.
- Choose **Obstacle**, **Emitter** or **Attractor** to change how it affects the current.
- Select **Text** and tap **Edit text** to try up to ten characters.
- Select **Symbol** and tap **Airplane** to choose from eight SF Symbols. Try **Star** to see the open center.
- Select **Image** to drag the koi by its fins. Tap **Choose photo** to import a cutout with transparency from Photos. **Show koi** returns to the sample. The demo holds the selection in memory until you replace it, restore the sample, reset or quit.
- In these three modes, drag the subject to move it and use the header button to pause. Each remembers its own position and flow direction. Launch directly with `-showText`, `-showSymbol` or `-showImage`.
- Open **Flow settings** to change the palette, style, direction, speed or turbulence. The playground also has an optional Touch setting.
- Tap the circular arrow to restore the initial settings and clear the field.

Tap **Studio** for five more experiments. Tap the close button to return to the playground.

| Experiment | Try it | Launch argument |
| --- | --- | --- |
| Touch | Drag with several fingers or send a pulse with the selected tool. | `-showTouch` |
| Scroll | Swipe the depth scale to steer the flow past each symbol. | `-showScroll` |
| Tilt | Enable device tilt on an iPhone or tap Gust in Simulator. | `-showTilt` |
| Shapes | Switch between a breathing bloom and an orbiting group of stars. Freeze either silhouette independently. | `-showShapes` |
| Glass | Move the Reveal and Refraction sliders. Select Flow and drag the ring. The photo chosen in Image is available here. | `-showGlass` or `-showGlass -backdrop` |

Combine any launch argument with `-style ink`, `-style particles` or another style name. For a quick tour, try `-showShapes -style smoke` first.

## Add WakeUI to an app

The package uses Swift 6, iOS 17+ or macOS 14+, and Metal. There are no third-party dependencies.

In Xcode, choose **File → Add Package Dependencies**, enter `https://github.com/NSIRLConnection/WakeUI.git` and link the **WakeUI** product to your app target.

For Swift Package Manager, add this entry to your package dependencies and add `"WakeUI"` to the target's dependencies.

```swift
.package(url: "https://github.com/NSIRLConnection/WakeUI.git", from: "1.0.0")
```

To work with a local checkout, use `.package(path: "../WakeUI")` instead.

```swift
import SwiftUI
import WakeUI

struct CurrentView: View {
    @State private var paused = false

    var body: some View {
        FluidContainer(configuration: .init(palette: .tide), isPaused: paused) {
            Button(paused ? "Play" : "Pause") {
                paused.toggle()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .fluidObstacle()
        }
        .frame(height: 300)
    }
}
```

## Play with the current

```swift
FluidReader { proxy in
    FluidContainer {
        Button("Swirl") {
            proxy.impulse(at: .center, mode: .vortex, strength: 2, radius: 68)
        }
        .buttonStyle(.borderedProminent)
        .fluidObstacle()
    }
    .fluidStyle(.ink)
    .fluidInteraction(.stir)
}
.frame(height: 360)
```

`FluidReader` shares the controller with its child containers. A pulse uses a `UnitPoint` measured from the top left, a radius in points and an optional `CGVector` velocity in points per second. It lasts 0.55 seconds. You can trigger pulses from buttons or app events without enabling touch. Give each container its own reader if their inputs should stay separate.

| Input | Effect |
| --- | --- |
| `.fluidInteraction(.stir)` | Drag the current in the direction of a finger or pointer. |
| `.fluidInteraction(.inject)` | Leave a trail of dye. |
| `.fluidInteraction(.repel)` | Push the current away from an expanding ring. |
| `.fluidInteraction(.vortex)` | Create a rotating eddy. |
| `.fluidScrollInteraction(strength: 1)` | Steer with drag velocity, then coast. macOS also accepts the scroll wheel. |
| `.fluidTilt(strength: 1)` | Steer with gravity on devices that provide Core Motion data. |

Apply input modifiers to the container or an enclosing view. Input is opt-in, with strength from 0 to 4. Use `.none` to turn off touch. iOS tracks simultaneous touches and macOS uses the primary mouse button. Up to 16 recent impulses are retained, separately from obstacle registrations. Scroll interaction responds to user gestures, including drags in an enclosed ScrollView. Changing the scroll position in code does not generate an impulse.

For iOS tilt, include a description in your app’s `NSMotionUsageDescription` Info.plist key and offer a way to turn steering off. The sensor stops when there are no active subscribers. The simulator and macOS do not supply tilt input.

## Choose a style

Set `FluidConfiguration(style: .silk)` or use `.fluidStyle(.silk)` on an enclosing view to override the style. The default is `.filaments`. All styles use the same palette, current and obstacles.

| Style | Appearance |
| --- | --- |
| `.filaments` | Fine streaks with moving highlights. |
| `.ink` | Folded veins of color carried by the current. |
| `.silk` | Smooth ribbons with bright ridges. |
| `.particles` | Individual points moving through the velocity field. |
| `.smoke` | Soft rolling clouds of pigment. |
| `.topographic` | Major and minor lines of the stream function. |

## Follow a shape or a group of views

```swift
FluidContainer {
    HStack(spacing: 36) {
        Capsule()
            .fluidShapeObstacle()
            .foregroundStyle(.white)
            .frame(width: 52, height: 120)

        VStack(spacing: 20) {
            Image(systemName: "moon.fill")
            Image(systemName: "sparkles")
        }
        .font(.system(size: 54))
        .foregroundStyle(.white)
        .fluidContour(id: "night")
    }
}
.fluidStyle(.smoke)
.frame(height: 340)
```

Use `.fluidShapeObstacle()` on a filled `Shape`. The mask follows its interpolated path. For a stroke, a clipped view or several elements, finish composing the view before applying `.fluidContour(id:)`. Supply a new ID whenever the silhouette changes. A changing ID can be a phase index, a value describing the shape, or the text displayed in a badge. A fixed ID works for a static composition. Movement alone does not require a new ID.

Live contours keep the most recent completed field while a new one is prepared. They sample at most 15 times per second and cap the mask at 384 pixels on the longer side. Geometry can lead the current slightly during fast changes. Use the dedicated text and image modifiers below for sharper static edges. Snapshots use SwiftUI’s ImageRenderer and work best with value-driven views. Embedded platform views, video and state held inside a child view may differ from their snapshots.

## Reveal and refract an image

```swift
struct WaterGlass: View {
    @State private var progress = 0.65

    var body: some View {
        VStack {
            Image("Koi")
                .resizable()
                .fluidRefraction(strength: 0.55)
                .scaledToFit()
                .frame(height: 260)
                .fluidReveal(progress: progress)
            Slider(value: $progress, in: 0...1)
        }
    }
}
```

The standalone `.fluidReveal(progress:)` animates a rippling edge from leading to trailing, following the layout direction. It works on any view, including live controls. Progress 0 hides the view and progress 1 shows the entire view, including shadows and overhanging badges. Under Reduce Motion it uses opacity. `.fluidRefraction(strength:isPaused:)` distorts a static SwiftUI `Image` using an independent current, preserving alpha. Strength ranges from 0 to 1. With Reduce Motion enabled the source image stays still.

For an image that bends around actual obstacles, put it **behind the current** instead.

```swift
FluidContainer {
    Circle()
        .strokeBorder(.white, lineWidth: 8)
        .fluidContour(id: "ring")
        .frame(width: 110, height: 110)
}
.fluidBackdrop(Image("Koi"), refraction: 0.7, reveal: 0.8)
.fluidInteraction(.vortex)
.frame(height: 380)
```

A backdrop fills and clips to the container. Transparent and unrevealed areas show the underlying style. The reveal advances along the flow direction. Both image effects rasterize the supplied static image at its displayed size, up to 2,048 pixels on the longer axis. While resizing, the previous texture stretches to fit. WakeUI uploads the new size after the layout settles for 100 ms. Both effects use static images.

## Let the current pass between letters

```swift
FluidContainer(configuration: .init(direction: .down)) {
    Text("WAKE")
        .font(.system(size: 72, weight: .black, design: .rounded))
        .tracking(9)
        .foregroundStyle(.white)
        .fluidTextObstacle()
        .lineLimit(1)
        .minimumScaleFactor(0.4)
}
.frame(height: 400)
```

Call `.fluidTextObstacle()` on a SwiftUI `Text` after styling the letters and before modifiers that return a general view, such as `.frame`, `.padding`, or `.position`. A word uses one registration regardless of its length. Larger type and positive tracking make narrow passages easier to see.

WakeUI rasterizes the laid-out text with `ImageRenderer` and gives each connected ink region its own boundary. Touching letters and ligatures may share one boundary, and detached accents can have their own. The mask is capped at 1,024 pixels on the longer axis. Fine strokes or gaps smaller than a simulation cell can disappear. The effect is designed for ordinary static or editable text. Live timer strings and transformations such as rotation are not tracked pixel by pixel.

## Follow an SF Symbol or a transparent image

```swift
FluidContainer(configuration: .init(direction: .left)) {
    Image(systemName: "airplane")
        .resizable()
        .symbolRenderingMode(.monochrome)
        .fluidImageObstacle()
        .scaledToFit()
        .frame(width: 160, height: 160)
        .foregroundStyle(.white)
}
.frame(height: 360)

FluidContainer(configuration: .init(direction: .down)) {
    Image("Koi")
        .resizable()
        .fluidImageObstacle(alphaThreshold: 0.5)
        .scaledToFit()
        .frame(height: 240)
}
.frame(height: 400)
```

Call `.fluidImageObstacle()` on a SwiftUI `Image` after image-specific styling such as `.resizable()` and before `.scaledToFit()`, `.frame` or `.position`. The second example uses the demo’s [transparent koi PNG](Demo/WakeUIDemo/Assets.xcassets/Koi.imageset/Koi.png). Add it to your asset catalog or substitute your own image.

Pixels with rendered alpha at or above `alphaThreshold` (default 0.5, range 0...1) form the obstacle. Lower it to include translucent edges or raise it to ignore soft shadows. Fully transparent pixels always remain open. An opaque background creates a rectangular obstacle, even if it looks white or black. The demo picker checks for both solid and transparent regions.

The mask captures a static image at its laid-out size. Later view effects such as clipping, rotation and animated symbol effects are outside the mask. Fine details are limited by the same mask and simulation resolutions as text.

## Layout and controls

The container fills its proposal and centers the supplied content in a ZStack. Give it a height in a vertical scroll view. For geometric obstacles, emitters and attractors, apply the modifier after sizing the view and before adding outside padding. The Metal surface sits behind the views and ignores hit testing. Normal SwiftUI gestures and accessibility remain with the controls.

| Modifier | Behavior |
| --- | --- |
| `.fluidObstacle()` | Bends the current around a capsule matching the view's bounds. |
| `.fluidObstacle(.circle)` | Inscribes a circle in the shorter dimension. |
| `.fluidObstacle(.roundedRectangle(cornerRadius: 12))` | Deflects flow around a rounded rectangle. Use zero for sharp corners. |
| `Text("Flow").fluidTextObstacle()` | Follows the ink outlines, leaving spaces and letter openings clear. |
| `Image(systemName: "star").fluidImageObstacle()` | Follows the symbol outline and leaves the center open. |
| `Image("Koi").fluidImageObstacle()` | Uses the image’s alpha channel to identify the solid regions. |
| `.fluidEmitter(strength: 1.5)` | Injects bright ink and motion at the center. Ink keeps traveling when the view moves. |
| `.fluidAttractor(strength: 1.5)` | Concentrates nearby streamlines around the center. |

Emitter and attractor strength defaults to 1 and is limited to 0...4. Zero disables the effect. Each container uses the first 32 active registrations in its own coordinate space. Shapes follow axis-aligned bounds, including for rotated views. Nested containers own their registrations.

`FluidConfiguration` accepts a palette (`.aurora`, `.tide`, `.ember`, or four custom sRGB stops), speed in points per second, turbulence from 0 to 1, direction (`.right`, `.down`, `.left`, `.up`), and a preferred frame rate. The default is 60 fps. Use 30 for a less demanding background. WakeUI allows for uneven frame intervals and splits longer frames into simulation steps of at most 50 ms. Each step uses the touch events active at that time. Long stalls have a catch-up limit, and each frame draws once.

Setting `isPaused` or zero speed suspends continuous draws. Paused redraws keep the last steering, touch sample and moving-obstacle glow. Steering blends back to live input over 0.3 seconds on resume. You can move an obstacle over ink and uncover it again without erasing the trail. The container pauses when its scene is inactive and respects Reduce Motion by default. The demo allows explicit playback when Reduce Motion is enabled.

## Rendering model

[Wake.metal](Sources/WakeUI/Shaders/Wake.metal) computes a two-dimensional stream function. Its perpendicular gradient drives a semi-Lagrangian transport pass for dye and displacement. A fragment shader draws the filaments at drawable resolution. The simulation grid is capped at 512 cells on its longest side. When the view resizes, dye and particles keep their relative positions. Changing the flow direction clears the history.

Text and images share a displacement field cached in each view’s local coordinates. Each connected region gets its own boundary. Dragging and direction changes reuse the field. During resizing, the last mask stretches to fit. WakeUI rebuilds it after the size settles for 100 ms. Content, styling or alpha threshold changes invalidate the old mask immediately. Each text or image counts as one registration.

Two-dimensional compute passes use complete 16×16 threadgroups. Particle updates use groups of 128 threads. Each kernel skips out-of-range threads. While contours are present, WakeUI alternates between two stream textures to support GPUs that cannot read and write the same RGBA16Float texture in one pass.

This is a stylized flow effect for interfaces. Obstacles are geometric approximations. There is no free liquid surface, pressure solver or rigid-body feedback into SwiftUI. The shader source ships with the package. On first use, containers share one background compilation. If Metal initialization fails, controls stay usable. WakeUI retries twice and logs persistent failures. A later successful load also restores waiting surfaces. If a paused redraw fails, WakeUI reuses the existing ink and particles. Failed encoding or a failed GPU update to simulation state can still require a reset.

## Tests

Run `swift test` from this directory on macOS for layout, timing, buffer layout and offscreen rendering tests. The GPU suite requires a Metal device and skips when one is unavailable. Run [`.github/ci/test-metal.sh`](.github/ci/test-metal.sh) on a Mac before release to require hardware rendering tests. Hosted CI compiles the shaders offline when no GPU is available, builds the unsigned iOS demo and runs the contour tests on Intel. To check the Intel macOS build on an Apple silicon Mac, run `swift build -c release --triple x86_64-apple-macosx14.0`. Both architectures upload the same RGBA16Float contour data. Apple silicon uses native `Float16` throughout. Open the package in Xcode and run the **WakeUI** scheme on an iOS simulator to include orientation handling. To run the demo's interaction tests, use **⌘U** with the **WakeUIDemo** scheme. These launch with Metal validation enabled.

## License

The Swift package, Metal shaders, tests, demo source and original documentation are available under the [MIT License](LICENSE). Include the copyright and permission notices in copies or substantial portions of the software.

Michael Yau reserves the WakeUI name, wordmark, wave logo and app icon. The [branding guidelines](BRANDING.md) explain how to credit WakeUI, share the demo and name a fork.

Third-party media retain their own terms. See the [Webb image credits and usage notes](Documentation/Showcase.md#data-and-credits) for the gallery, preview and tour.
