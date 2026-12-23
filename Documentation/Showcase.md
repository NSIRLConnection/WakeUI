# WakeUI Showcase

[Watch the 48-second tour](https://github.com/NSIRLConnection/WakeUI-Media/blob/1.0.1/Documentation/Showcase.mp4) · [Open the Xcode project](../Demo/WakeUIDemo.xcodeproj) · [Browse scene sources](../Demo/WakeUIDemo/Showcases)

<img src="Showcase/Aquarium.jpg" width="175" alt="Swimming koi bending turquoise currents"> <img src="Showcase/NowPlaying.jpg" width="175" alt="A vinyl sleeve surrounded by copper and plum silk"> <img src="Showcase/WindTunnel.jpg" width="175" alt="Wind flowing around a wing and a car in two separate lanes"> <img src="Showcase/GlassHome.jpg" width="175" alt="A grid of glass icons splitting a blue and rose current">

Run the **WakeUIDemo** scheme and tap **Showcase** on the playground. The browser uses still images from the simulator. Opening a card starts its live scene. Use the back arrow to return to the grid, or tap **×** from the grid to resume the playground.

## Pick a scene

The rows follow the movie in order. To jump straight to a scene, add `-showcase` and the ID as two launch arguments in Xcode. For example, use `-showcase aquarium`. Use `-showcase browser` to start in the grid, or add `-cleanFrame` to a specific scene for a full-screen preview.

| Scene | ID | Try this |
| --- | --- | --- |
| Aquarium | `aquarium` | Tap to feed three koi. Watch the current follow each bending body and the pulses at the tips of their tails. |
| Now Playing | `player` | Press Play, scrub a loop, then change tracks. The sleeve sets the colors and the beat sends out a pulse. |
| Two-Finger Galaxy | `galaxy` | Drag each core with a different finger. Use Merge and Separate to try the interaction with one pointer. |
| Weather | `weather` | Swipe between four offline forecasts. Compare the wind and precipitation in Bergen and Sapporo. |
| Liquid Canvas | `canvas` | Paint with several fingers. Place stones, sources and drains, drag them into position, then choose Whirl. Try all six styles and five palettes. |
| Breathing | `breathe` | Choose a cycle length. Follow the changing outline through an inhale and exhale, then restart the counter. |
| Wind Tunnel | `tunnel` | Put two silhouettes side by side in separate lanes. Draw a custom profile, change the angle and inject dye. This illustrates flow without calculating lift or drag. |
| Liquid Gallery | `gallery` | Swipe between photographs, swirl the image, change refraction or use the photo picker. The trash button removes an import from this session. |
| Fluid Pong | `pong` | Serve against the computer or share the screen in Versus. Slide the paddles to change the return angle. First to five wins. |
| Liquid Typography | `type` | Enter up to 12 characters and compare serif, rounded, sans and monospace type. Change weight and tracking to narrow the gaps. |
| Invisible Ink | `invisible` | Rub the canvas to uncover a word, symbol or koi. Reveal the whole silhouette, erase your marks or try another. |
| Fitness | `fitness` | Adjust the three sample goals independently and watch the arcs and particle speed respond. |
| Interactive Clock | `clock` | Choose local time or another time zone and switch between 12 and 24 hours. Each tick pushes the current near the seconds marker. |
| Fluid Keyboard | `keyboard` | Type, change case, move the cursor and delete a letter. The in-app editor holds 24 characters. Each key and the text above it deflect the flow. |
| Glass Home | `launcher` | Rearrange the twelve glass tiles. Tap a tile to open its effect, adjust speed and send a burst. |
| Ocean Depths | `depths` | Scroll through five underwater zones or use Dive deeper. Each animal has a moving silhouette, and the current changes with depth. |

## Cinematic Mode and export

- Tap the **play banner** to loop all 16 scenes, seven seconds each. Tap anywhere to return to the grid. The viewfinder in a scene plays only that scene. Tap again to restore its controls. The song, city and ocean depth you chose are restored when their previews end. Each Ocean Depths preview starts at the surface.
- The **record button** next to the browser title makes a silent movie with three seconds per scene. Tap the tour to cancel. The sample tour starts fresh. Both the tour and the gallery’s automatic slideshow use only built-in photos.
- The **share button** in an individual scene offers a wallpaper PNG or a 12-second silent movie. The scene fills the display and the toolbar disappears. During a movie, tap Cancel recording to stop without saving. The demo keeps the display awake while recording. Keep the demo active and the device in one orientation until the preview opens. If the recording is interrupted, return to the scene and try again. The preview lets you save or share the result using the system share sheet.
- **Pause** stops the scene. Reduce Motion starts interactive scenes paused. Press Resume for motion or explicitly start a cinematic preview.
- Exports capture just the scene. A photo or text you added to that scene may appear. The demo writes a temporary file and removes it when you dismiss its preview. If the demo quits unexpectedly, it removes abandoned exports on the next launch. Movies use H.264 with a 1,440-pixel maximum long edge and target 24 fps. The recorder can skip frames under load.

## Data and credits

Weather and Fitness use sample values. The three original Now Playing loops are synthesized locally and play only on request. The showcases require no health, location, streaming account, camera or microphone access. The gallery holds up to four imports in memory until you leave it. The picker reads only the photos you choose.

Liquid Gallery uses resized photographs from the James Webb Space Telescope, credited to NASA, ESA, CSA and STScI. The demo crops and refracts the images in motion. These photographs, including their appearances in the gallery preview and the tour, are outside WakeUI's [MIT License](../LICENSE). See [NASA's media guidelines](https://www.nasa.gov/nasa-brand-center/images-and-media/) and the individual source credits before reusing them.

- [Cosmic Cliffs in the Carina Nebula, NIRCam](https://science.nasa.gov/asset/webb/cosmic-cliffs-in-the-carina-nebula-nircam-image/)
- [Southern Ring Nebula, NIRCam](https://science.nasa.gov/asset/webb/southern-ring-nebula-nircam-image/)
- [Pillars of Creation, NIRCam and MIRI composite](https://science.nasa.gov/asset/webb/pillars-of-creation-nircam-and-miri-composite-image/), processed by Joseph DePasquale, Alyssa Pagan and Anton Koekemoer at STScI.
