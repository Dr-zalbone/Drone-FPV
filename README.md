# Drone FPV VR (Godot 4.7, Meta Quest 3S)

VR drone simulator. You can fly a DJI Mini 5 Pro, a DJI FPV or a DJI FlyCart 30 in
imported Sketchfab worlds. Every view gives a full 360° look-around.

New in v5.0:
- Redesigned menus.
- Detailed drone models built to real dimensions.
- A ring time-trial on Valley Town.
- A loading screen with a map preview and flight-plan stats.
- Weather, including live real-world weather: wind, rain, thunderstorms and lightning.

## Menus

The start menu has five tabs:
- **Fly:** map, with an aerial preview; view and flight mode; the mission.
- **Drone:** specs and performance bars. The selected drone also turns on a display pad to the right of the menu.
- **Weather:** pick the conditions.
- **Settings**
- **Credits**

While a map loads, the menu shows a slowly panning aerial view of the map, with its size and detail, your drone, the weather, your best time and a tip.

The preview images are `assets/previews/<map id>.jpg`. After adding a map, render them on a desktop (not headless):

```bash
godot --path . --script res://tools/render_previews.gd [-- map_id]
```

The pause menu shows the flight options, the weather (changeable mid-flight) and the mission status, with a **Restart run** button.

## Drone models

The drones are built in code (`scripts/drone/drone_visual.gd`, using `MeshKit`) from DJI's published sizes:

| Drone | Real size (with props) | What is modelled |
|---|---|---|
| Mini 5 Pro | 304 × 380 × 91 mm, 249.9 g | Tapered body, top/belly vision sensors, 1" gimbal camera, front arms high and rear arms low, fold-down front legs, 2-blade 6" props |
| DJI FPV | 255 × 312 × 127 mm, 245 mm diagonal, 795 g | Low wedge shell, top-loading battery, single-axis nose camera at its 20° uptilt, arm LED strips, legs under all four motors, 3-blade 5.3" props |
| FlyCart 30 | 2800 × 3085 × 947 mm, 2.2 m wheelbase, 65 kg | Fuselage with two DB2000 batteries, front/rear radar pods, FPV camera ball, carbon arms with coaxial motors, 54" orange-tipped props, splayed legs, 70 L cargo case |

Parts are merged per material, so a whole drone is about 8 draw calls plus props. Spinning props fade into a motion-blur disc.
Front LEDs are green and rear LEDs red, so you can tell the heading in 3rd person.
Dropping `assets/drones/<id>.glb` in still replaces a procedural model.

## Weather

Pick a preset (Clear, Breezy, Strong wind, Rain, Thunderstorm) or **Live** in the Weather tab.

Live weather fetches the current conditions from [Open-Meteo](https://open-meteo.com/):
- No API key is needed. Only the coordinates of the chosen place are sent.
- Scanned maps with a known real location (Loarre, Èze, Leipzig, Manhattan, Osaka) use that place.
- Otherwise, pick a city.
- The Quest build has the internet permission for this.

What the weather does:
- **Wind** pushes the drone through aerodynamic drag on its frontal area. The wind is stronger with height (power law) and comes in gusts. In storms, it can also blow down in downdrafts. Angle modes fight it like real drones, so light drones drift.
- The Drone tab shows "holds position in wind up to". It is about 12 m/s for the FlyCart, which matches DJI's rating.
- **Rain** draws streaks that slant with the wind and adds a little drag.
- **Clouds and storms** darken the sky and sun. Low visibility pulls the fog in.
- **Thunderstorms** bring distant lightning with thunder delayed by distance.
- **Above 60 m above the ground**, each second carries a small chance that lightning strikes your drone (about 0.4 %/s at 60 m, up to 3 %/s at 200 m). A strike knocks it out of the sky. The HUD warns you with "LIGHTNING RISK".

The HUD shows the wind speed and direction while it blows.

## Mission: Valley Rings

Valley Town has a 16-ring time-trial (toggle in the Fly tab):
- Glowing rings lead from the lookout down the hillside, over the town, through a tilted ring and a big ring above the skyline. Then it threads a tight pair, crosses the river and loops back to the lookout.
- Fly through **START** to begin. The next ring glows cyan, and an arrow above your view points at it. The HUD shows the ring count, the time and the distance.
- Medal times scale with the drone's top speed, so every drone can earn gold.
- Best times are saved per drone in `user://records.cfg`.
- The big skyline ring is 100 m up, inside the lightning zone in a thunderstorm.

## Views

| View | Who can use it | Head movement |
|---|---|---|
| **FPV (goggles)** | all drones | **Looking steers the drone** (DJI goggles head-tracking style): look left/right and the drone turns to face there; look up/down to tilt the camera. The yaw stick turns view and drone together. In Manual (acro) mode the view simply turns with the drone. |
| **3rd person** | all drones | **Chase camera**: it sits behind the drone and turns with it. Turning your head only looks around from there. |
| **Flyer (pilot)** | all drones | You stand still as the pilot. Your body turns only on yaw with your head, and the RC is held at chest height, so looking down always shows its live drone-camera screen and telemetry. |

The flight data (speed, altitude) sits low in the view. Hide it with "Show flight data" in the menu or pause menu.
In the pause menu, you can also turn on "FPV horizon tilts with drone" (real goggles feel, harder on the stomach).
While paused, the view holds still, so the pause menu stays put in the world.
Menus draw on top of the world, so terrain and buildings never cut into them.

**Measuring tape.** Pause, then press **📏 Measure**.
- Point at the world with the right controller (or the mouse) and click two spots.
- It shows the distance, with its vertical (↕) and horizontal (↔) parts. A third click starts over.
- Menu or Esc goes back to the pause menu.
- Use it to check map scale: a door should be about 2.1 m, a storey 3–3.5 m, a car about 4.5 m.

**Landing.** The drone counts as landed when it rests upright on the ground, still, with the throttle off, for 0.6 s.
- If it lands 8 m or more from the pilot, the pilot walks over and stands next to it, facing it, so the Flyer view picks it up there.
- While it is landed, the pause menu's **Drone** row swaps it in place for another drone. In the air the row shows "Land the drone to swap it".

## Flight modes

| Drone | Modes | Character |
|---|---|---|
| DJI Mini 5 Pro (249 g) | Cine / Normal / Sport | Very steady and smooth, made for cinematic shots |
| DJI FPV (795 g) | Normal / Sport / **Manual** | Fast and agile. Manual is full acro mode (rate control, no self-levelling) |
| DJI FlyCart 30 (~65 kg) | Normal / Sport | Heavy, slow and sluggish |

In Manual mode the centred throttle stick means **hover thrust**, because Quest sticks spring back to centre.

## Controls (Mode 2)

| Quest | Desktop | Action |
|---|---|---|
| Left stick | W/S, A/D or gamepad left stick | Throttle / yaw |
| Right stick | Arrow keys or gamepad right stick | Pitch / roll |
| A | M | Next flight mode |
| B | R | Reset the drone |
| Y | V | Next view |
| Right grip | Middle mouse button | Recenter the view |
| Menu (left) | Esc | Pause menu |
| Right trigger | Left mouse button | Click on menus |

When no OpenXR runtime is found, the game runs in desktop mode with mouse look.
OpenXR is switched off for Windows runs (`xr/openxr/enabled.windows=false` in `project.godot`), so testing on the PC without a headset shows no popup. Delete that line to use PC VR (Quest Link). Quest/Android builds are not affected.

## Maps

| Map | Source | Licence |
|---|---|---|
| Cathedral | [patrix on Sketchfab](https://sketchfab.com/3d-models/faed84a829114e378be255414a7826ca) | CC BY-SA 4.0 |
| Èze Village - France | [Azad Balabanian on Sketchfab](https://sketchfab.com/3d-models/a18a1449661643e6ab98640a3e7eafc1) | CC BY 4.0 |
| Lakeside - Exterior Scene | [aurelien_martel on Sketchfab](https://sketchfab.com/3d-models/07dfe01fb78c441db081646ff4c1d9e0) | CC BY 4.0 |
| New York City. Manhattan | [truekit on Sketchfab](https://sketchfab.com/3d-models/372bc495b3a941308f4a3198bc45e17b) | CC BY 4.0 |
| Osaka downtown (night) | [matousekfoto on Sketchfab](https://sketchfab.com/3d-models/53e0980d555a4af6b921cc00c208e4a3) | CC BY 4.0 |
| Leipzig industrial area | [333DDD on Sketchfab](https://sketchfab.com/3d-models/0f7a50194345495984458bb4c5e562ba) | CC BY 4.0 |
| Castle of Loarre | [matousekfoto on Sketchfab](https://sketchfab.com/3d-models/2876fc98a198429ca34ea7f0a2dae014) | Sketchfab Free Standard |
| Monastery of Batalha | [shahriyarshahrabi on Sketchfab](https://sketchfab.com/3d-models/76b0b60b24aa471c9d0cf719db236045) | CC BY 4.0 |
| Kokura Castle | [avatta on Sketchfab](https://sketchfab.com/3d-models/aba23531911c45439067a6e0aaccad07) | CC BY 4.0 |
| Valley Town (built-in) | generated in code (`scripts/world/test_field.gd`) | — |

The pilot starts on a **lookout**: a raised, flat spot with a wide view near the middle of the map, facing into the map, with flat ground for the drone close by (`WorldBuilder.find_pilot_spawn`). Dioramas such as the Cathedral set `spawn_low` instead: the pilot stands on the diorama's ground, facing the building.

The Cathedral's lighting is baked into its **emissive** texture (it has no base colour). With `unshaded`, `MapDressing` uses that texture as the colour, as Sketchfab shows it; lit, it would render almost white.
Maps with `surround` in their manifest entry get a sea or ground plane out to the horizon, so there is no grey void past the scanned area (`MapDressing`).

### Sky, edge fog and bounds

- **Sky** (`shaders/sky.gdshader`, `SkyLook`):
  - A sun disc with glow, sitting 28° up so it shows without looking straight up.
  - A cloud layer projected onto a flat ceiling. Weather sets the cloud cover, and storms turn the clouds grey.
  - Three layers of hazy mountain ridges on the horizon.
- **Past the far plane:** the sky shows hazy land, or sea on sea maps. The ground and sea planes fade into that same colour (`ground.gdshader`, `sea.gdshader`; `MapDressing.set_surround_sky` keeps their colours in step with the sky), so there is no seam.
- **Edge fog** (`MapBoundary`): a fog bank around each map, a rounded rectangle just outside its footprint, hides where the scan ends. It is thick at the ground, thins upwards, and turns see-through close to the camera.
- **Bounds:** the playable area is the inside of that fog bank, up to a ceiling of at least 150 m above the map's top.
  - Outside it, the HUD warns "OUT OF BOUNDS / TOO HIGH - turn back" every 2 s with the distance.
  - It says "Back in bounds" once you return. Nothing stops the drone.

## Map scale

Scanned maps come in arbitrary units. Models built from drone video carry no real-world scale at all. Each map's `scale` in `tools/process_models.py` is therefore set from real references, and at least two references must agree:

| Map | Scale | Evidence |
|---|---|---|
| Cathedral | ×3.33 | Minecraft build. One block measured 0.30 units, so ×3.33 makes 1 block = 1 m. |
| Èze | ×0.0115 | Parked cars 3.9 m and bays 2.15 m at ×0.01, against real ~4.4 m and ~2.5 m. |
| Leipzig | ×2.4 | Cars 1.9 units (real 4.4 m). Storeys of the old apartment blocks 1.27 units (real ~3.2 m). |
| Manhattan | ×180 | 40 Wall Street's tip, 283 m real, and Castle Clinton to the Alfred E. Smith Houses, 1.7 km real, both gave ×0.72 of the old ×250. |
| Batalha | ×135 | Church length about 80 m and nave about 32.5 m. |
| Kokura | ×0.65 | Keep with its stone base, 47.5 m real, measured 73 units. |
| Loarre | ×1 | Wall towers 3–4 m across (real 3.2–4.5 m). Outer wall loop 170–200 m (real 172 m). Keep top 18–27 m above the ground around it (real ~22 m). The castle is genuinely compact. |
| Osaka | ×12 | Tower floors about 4.8 m and rooftop helipad about 16 m disagree only slightly, around ×1 of the current scale. |

`tools/survey_map.gd` renders orthographic top and side views with a labelled metre grid for this. It needs a window: `godot --path . --script res://tools/survey_map.gd -- <map_id> <out_dir> [scale] [cx cz half]`.
In the game, the pause menu's **📏 Measure** tape checks doors, storeys and cars directly.
`run_tests.gd` checks every map's size against the table, so a scale change cannot slip in unnoticed.

## Adding models

Raw source models are **not in git**. They are large, and they can be downloaded again.
`tools/sources.json` lists each model's Sketchfab ID, author and licence. To download them all:

1. Get a Sketchfab API token (free accounts work): sketchfab.com → Settings → Password & API.
2. Store it as a user environment variable named `SKETCHFAB_API_TOKEN`.
3. Run `python tools/fetch_sources.py` (or `py tools/fetch_sources.py` on Windows).

The script downloads Sketchfab's **glTF zip**, because it holds the original textures (for example 4096 px).
Sketchfab's "glb" download is a downscaled 1024 px version, so do not use it for maps.
Each model lands in a root folder named after its attribution, with a `.gdignore` so Godot skips it.

To add a new model, add an entry to `tools/sources.json` and run the fetch script.
You can also drop a file in the project root. The file or folder name must carry the attribution:

```
<title>_attribution-<author>_on_<site>.glb      (.gltf / .fbx / .obj also work, or a folder holding a .gltf)
```

- Names containing `flycart`, `mini` or `fpv` are drones. They replace the built-in placeholder for that drone.
- Names containing `pilot`, `flyer`, `person` or `human` are the pilot figure.
- Every other model is a world (map).

Then run the pipeline. It needs Blender and Godot. It finds them on the PATH, as Linux flatpaks, or in the default Windows install folders (Blender Foundation, Steam). Override them with `BLENDER=`, `GODOT=` or `PYTHON=`.

```bash
tools/process_models.sh            # on Windows, run it from Git Bash
```

The pipeline does the following:
- Keeps map visuals at the **original** geometry. Map textures are capped at 4096 px and stored as WebP (quality 90) to keep the repo small. Godot re-compresses them to VRAM formats (ASTC 4×4 on Quest) on import anyway.
- Splits each map into spatial chunks: 48–190 m cells, or 12 m for the cathedral.
- Gives each chunk LOD0 (the original), LOD1 (50 %) and LOD2 (20 %). Before decimating, each LOD copy is welded and its open-edge vertices are pinned.
  - **Welding:** photogrammetry arrives as one island per texture patch, and collapse decimation shrinks every island on its own. Without welding, the far terrain turned into "Swiss cheese" on the Quest presets.
  - **Pinning:** the open-edge vertices include chunk borders, so neighbouring chunks keep meeting.
  - `tests/test_lod_holes.gd` checks that no LOD adds open edges over LOD0.
- Builds a merged collision mesh of up to 60k triangles. The mesh name ends in `-colonly`, so Godot imports it as a trimesh `StaticBody3D`.
- Writes `assets/maps/*.glb`, `assets/drones/*.glb`, `assets/pilot/pilot.glb`, `assets/maps/manifest.json` and `assets/credits.json`, with each model's licence from `tools/sources.json`.

The credits panel on the start screen reads `credits.json`.
Processed assets under `assets/` are stored with **Git LFS**. Run `git lfs install` once per machine.

To reprocess only one model, pass part of its file name: `tools/process_models.sh cathedral`.

Per-map tuning lives in `MAP_OVERRIDES` in `tools/process_models.py`:

| Map | Override | Why |
|---|---|---|
| Eze Village | `scale 0.01`, skybox mesh dropped, `unshaded`, `surround: sea` | The photogrammetry is authored about 100× too large, and its lighting is baked into the photos. Èze is on the coast. |
| New York City Manhattan | `scale 250`, `facade_detail`, `surround: sea` | The source is an 8 × 11 m miniature. Manhattan is an island. |
| Cathedral | 12 m chunks, no LOD1/LOD2, `visual_dissolve`, collision voxel-remeshed at 0.35 m | It is voxel art: decimation shatters the cubes, but merging flat runs of same-coloured faces is lossless. |
| Lakeside | `surround: sea`, skydome mesh dropped | An island in a square lake: open water past the lake's edge hides the square. |
| Osaka downtown | `scale 12`, `night`, `visual_tris 350k` | A night scan authored as a ~50 m miniature; `night` switches the sky, fog and sun to night. |
| Leipzig / Castle of Loarre | `visual_tris 350k / 450k` | Dense scans of small areas, where distance LODs never kick in. |

All photogrammetry maps also set `unshaded` (the light is baked into the photos) and a `surround` plane.

Other override keys:
- `spawn: [x, y, z]`: fixed pilot position instead of the lookout search.
- `chunk_size`, `lods`, `visual_tris`, `collision_collapse`, `collision_voxel`.

## LOD and graphics quality

Choose **Graphics** in the menu or the pause menu.

| Preset | LOD switch distance | View distance | MSAA | Render scale |
|---|---|---|---|---|
| Low (Quest 2) | ×0.6 | 700 m | off | 0.8 |
| Medium (Quest 3S) | ×1.0 (LOD1 from 250 m+, LOD2 from 625 m+) | 1500 m | 2× | 1.0 |
| High (PC VR) | ×2.0 | 4000 m | 4× | 1.0 |

Foveated rendering is fixed at **High** (`xr/openxr/foveation_level=3`, dynamic): lower resolution at the lens edges, which saves GPU time.

`MapLod` swaps the chunk LODs by distance using visibility ranges, with no hysteresis margins. With fade disabled, margins left whole chunks hidden on a stale "was in range" state. Depth fog hides the view-distance cut-off.
`tests/lod_stats.gd` prints rendered triangles per preset. With the Medium preset, Manhattan renders about 95k triangles in a typical view, against 337k in the full map.

Note on Manhattan: its source has one 4096×4096 photo atlas for the whole city, about 0.5 texture pixels per metre.
To make up for it, the map turns on `facade_detail`.
- `shaders/facade_detail.gdshader` keeps the photo texture as the base colour.
- It draws a procedural window grid on vertical walls: 3.6 m storeys and 3.2 m bays, varied per facade.
- The grid fades out between 120 and 450 m.

To enable it on another low-resolution map, add `"facade_detail": True` to that map's entry in `MAP_OVERRIDES`.

## Quest export (Quest 3S and Quest 2)

One APK runs on both headsets (OpenXR, arm64). On a Quest 2, pick **Graphics: Low (Quest 2)** in the menu.

The Quest needs an OpenXR **loader** inside the APK. It comes from the *Godot OpenXR Vendors* plugin (`addons/godotopenxrvendors`, v5.2.0, binaries in Git LFS), and the plugin needs a **Gradle build**. That is why the preset sets `use_gradle_build` and `enable_meta_plugin`. Without them the game starts in the headset as a flat window: "OpenXR loader not found".

Editor setup (done once per PC):
1. Install the Godot 4.7.2 Android export templates (Editor → Manage Export Templates).
2. Editor Settings → Export → Android: set the **Android SDK path** (Android Studio: `%LOCALAPPDATA%\Android\Sdk`) and the **Java SDK path** to a **JDK 17**. Gradle 8.11 cannot run on newer JDKs such as 26.
3. The debug keystore at that same settings page must exist. Godot creates it when a JDK is set, or create it with `keytool`.
4. The Android build template (`android/`, git-ignored) is created by the install scripts, or by Project → Install Android Build Template. The first Gradle build downloads Gradle and its libraries, so it takes several minutes.

Headset setup (done once):
1. Create a free Meta developer organisation at developers.meta.com (Meta asks for this before allowing developer mode).
2. In the Meta Horizon phone app: Devices → your headset → Headset settings → **Developer mode** on.
3. Connect the headset by USB, put it on, and accept **Allow USB debugging** (tick "Always allow").

Build, install and launch:

```powershell
powershell -ExecutionPolicy Bypass -File tools\quest_install.ps1
```

Or in the editor: Project → Export → Quest 3S → Export Project, then `adb install -r build\drone_fpv_vr.apk`.
In the headset the game is under Library → **Unknown Sources**.

### Quest from Linux

```bash
git pull && git lfs pull          # once per machine before that: git lfs install
tools/quest_install.sh            # export + install + launch
tools/quest_install.sh --apk ~/Downloads/drone_fpv_vr.apk   # install an APK built on another PC
```

- Installing only needs `adb` (`sudo apt install adb`). Exporting also needs the Godot editor setup above, done on the laptop.
- If `adb devices` shows `no permissions`, add a udev rule for Meta's USB vendor ID, then replug:
  ```bash
  echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="2833", MODE="0666"' | sudo tee /etc/udev/rules.d/51-quest.rules
  sudo udevadm control --reload-rules && sudo udevadm trigger
  ```
- With the Godot flatpak, the Android SDK and JDK must be inside folders the flatpak can see (the script grants it your home folder).

### PC VR testing (Quest Link)

Windows runs skip VR by default. To test in the headset through Quest Link: start Link in the headset, then in Godot set **Debug → Customize Run Instances → Main Run Args** to `--xr-mode on --rendering-driver vulkan` and press Play.

Quest builds use the **Compatibility** renderer (OpenGL ES, `renderer/rendering_method.mobile` in `project.godot`). PC keeps the Mobile renderer (Vulkan/D3D12). On the Quest 2, the Vulkan Mobile renderer showed three fixed horizontal bands of scrambled pixels, holding pieces of the menu and HUD images. It is likely an Adreno driver problem, and foveation was not the cause.

Performance settings: 2× MSAA, dynamic foveation, no realtime shadows, auto mesh LODs, and a 90 Hz refresh/physics rate with physics interpolation.
Photogrammetry maps with `unshaded` skip real-time lighting.
The RC screen viewport renders only in Flyer view. The RC sits on its own render layer (`rc_controller`), which the drone camera never draws: the screen shows that camera's image, so seeing it would be a feedback loop.

## Tests

```bash
flatpak run --filesystem=$PWD org.godotengine.Godot --headless --path . --script res://tests/run_tests.gd
```

```bash
flatpak run --filesystem=$PWD org.godotengine.Godot --headless --path . --script res://tests/smoke_main.gd
```

- `run_tests.gd` holds the unit tests and integration tests:
  - Flight math, attribution parsing, drone catalog and view rules.
  - Drone model sizes, prop blur and mesh winding.
  - Menu stats and weather selection.
  - Wind drift and lightning, plus a physics integration test.
- `test_weather.gd`: Open-Meteo parsing, wind/gust/drag math, lightning odds.
- `test_weather_fx.gd`: rain, storm sky, bolts.
- `test_race.gd`: ring logic, crossing math, records, and a full simulated run of the Valley course.
- `test_measure.gd`: the measuring tape (text, clicks, pause-menu flow).
- `test_lod_holes.gd`: LOD1/LOD2 chunks add no holes over LOD0 (open-edge length, per map).
- `test_sky_bounds.gd`: the sky (SkyLook, weather tint and restore) and the map boundary (shape, hysteresis, in-game warning).
- `test_landing.gd`: landing detection, the pilot walking over, and swapping drones (main scene).
- `course_probe.gd` checks that every Valley ring opening and the straight path to the next ring are clear of terrain and buildings.
- `screenshot_ui.gd` and `render_drones.gd` need a window. They save menu, loading, storm and drone images: `-- <out_dir>`.
- `smoke_main.gd` loads every map with every drone, cycles all views, pauses, resets and returns to the menu.
- `screenshot_maps.gd` needs a window (no `--headless`). It saves `shot_<map>_<view>.png` and `shot_<map>_rc.png` (the flyer view looking down at the RC) to the user data folder.
- `lod_stats.gd` needs a window. It prints triangles and draw calls per quality preset.
