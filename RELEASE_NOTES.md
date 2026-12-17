# V1 Simple Car Rig 1.1.0

Traffic, and quicker ground changes. Scenes rigged with 1.0.x keep working.

## New
- **Traffic.** In the Paths section, and on every rig's Car Rig modifier (traffic on this spline). Fill a spline with instanced copies of your built cars. Tick which cars can go on it, set how many copies, the spacing and a random extra gap, a start offset, a side offset with a random spread, and a seed. Each copy is a random pick from the ticked cars and gets its own rig with that car's settings and keys. Copies share their car's meshes, so the scene stays light. The settings are kept on the spline, and the same seed gives the same traffic again. Clear copies takes them all off. The spline list has every path Detect found, any spline that already has traffic, and any spline you add or pick. Copies sit on a `<spline>_Traffic` layer and don't clutter the Cars list.
- **Make BOTTOM.** Edit rig and the rig's ground and spline panel can make a new BOTTOM under the car and use it straight away. Move it, then press Update rig from helpers. Pick BOTTOM still takes one you placed yourself.
- **Build bar fixed at the bottom.** Mode, Build, Refresh, Remove, Own layers, Proxies and Fast preview stay at the bottom of the panel, whatever you scroll or fold.
- **Coloured section bars.** Each section's title bar has a muted colour for its job: blue for cars and paths, ochre for ground and options, green for presets and editing, rust for masks and baking.
- **Refresh ground on the rig.** The rig's own ground panel (and Edit rig) has a Refresh ground button. Edit the road, press it, and the rig reads the ground again at once, along with every other rig on the same ground. Nothing is rebuilt.
- **Add ground under spline.** Adds whatever the rig's spline runs over that isn't ground yet, such as a new stretch of road.
- **Ground changes without a rebuild.** Adding or removing a rig's ground now swaps it in place instead of rebuilding the rig, so it takes a moment instead of seconds. Select rig rectangles along with the new ground in Edit rig to add it to several rigs at once.

## Tests
- The self-test now checks Refresh ground (on the test scene it makes the speed bump taller first and checks the tyres still meet it), taking a ground off and on without a rebuild, and Traffic: copies are instances, keep their spacing, stay out of the Cars list, come out the same with the same seed, and clear cleanly.

## Known limits
- On a spline with open ends, copies that reach the end stop there, on top of each other. Use a closed spline for traffic that never stops, or keep the run short.
- Rigs built with 1.0.x show the new buttons on their own Car Rig modifier after a Refresh. Edit rig in the panel has them straight away.

# V1 Simple Car Rig 1.0.1

A new look and a new way to work. The tool now opens as a dockable panel inside 3ds Max, laid out in two columns with every panel in one place. The rigs underneath work exactly as before, so scenes rigged with 0.26 to 0.28 keep working.

1.0.1 is the first public 1.0 release. It includes everything planned for 1.0.0 plus the fixes found while testing it.

## Install
1. Drag `V1_SimpleCarRig_1.0.1.mzp` onto a 3ds Max viewport.
2. The panel opens, and the SCR button is added under the V1_Scripts category for toolbars and hotkeys.
3. In scenes rigged with an older version, select each rig and press Refresh to give it the new scripts.

The panel needs 3ds Max 2025 or newer and is built for 3ds Max 2026. On older versions, or if you Shift+click SCR, the classic MaxScript window opens instead.

## New in 1.0
- **Dockable panel.** It docks left or right or floats, and remembers where you put it and which sections you folded. It switches to one column when it's narrow.
- **Cars table.** Each car shows its colour, Matte ID, speed and status. Click a car to see its parts. Drag a part onto another part, or onto another car, to swap them. Double-click a part to select it in the scene. Ctrl+click and Shift+click pick several cars.
- **Everything in one panel.** Cars, Selected car, Paths, Ground, Options, Build, Edit rig, Render masks, Bake, Testing and About. Short labels, with the full help in tooltips.
- **Presets.** Save, Load and Delete named presets. A preset holds the build settings, the masks setup, a car speed and the selected rig's settings (suspension, collision detail, easing, bank, corners, camera and display). Loading one applies them to the selected rigs and to every rig you build while it's loaded.
- **Frame rate.** Set the scene to 24, 25, 30, 50, 60 or a custom fps from the bottom bar. Animation keeps its timing in seconds, so the cars keep their speeds. The panel checks the rate really changed.
- **Size.** About > Size scales the whole panel from 80% to 125%.
- **Ground found for you.** If no objects are named CAR SURFACE, Detect fills the ground list with whatever lies under the paths, so Body and Per wheel builds sit on the road.
- **Proxies off by default.** New rigs show the real car mesh. The Proxies box is ticked only when the scene already shows proxies.
- **Testing tucked away.** The Testing section is hidden in the panel. Click the Visualisation One logo 10 times quickly to show it.

## Fixes in 1.0.1
- Detect no longer gives several cars the same leftover BOTTOM. Remove rig keeps BOTTOM helpers and puts cars back in one spot, so every car found the same old one. Each car now gets its own, the nearest free one.
- Grounds deleted from the scene (or lost when a scene reloads, as after the Test scene self-test) are dropped from the ground list. Before, they showed as "-" and made an empty list look full, so ground wasn't found and one car could build in Per wheel with no ground.
- Self-test: the tyre ground check no longer reports spinning tyres as sunk (it measured a turned bounding box), and its Add selection test runs again.
- The log records the frame rate whenever a scene opens.

## Also since 0.27
- Car colours: each car's rig is drawn in its own colour.
- Rigs in a scene are listed again when you open it.
- Render masks: V-Ray MultiMatte with one ID, one per car or random IDs.
- Paths list: place cars over several paths, random start points and shuffle.
- Speed in km/h, mph or m/s, with run length in frames. Progress keys are always linear, so cars never roll back.
- Change a built rig's mode (Simple, Body, Per wheel) from Edit rig.
- Self-test: run it on a test scene or your own. Your scene is held and put back afterwards.
- Fixes: tyres sinking into the road, faster ground rays, and several 3ds Max 2026 errors.

## Known issues
- Opening or fetching a scene restores that scene's own frame rate. If the fps looks wrong after a reload, set it again from the bottom bar.
- Per wheel with several ground objects costs about 150 to 190 ms a frame per rig. Use Fast preview or Proxies for smoother playback with many cars.
- The panel drives the classic window, which stays open off screen. If the panel ever stops responding, close it and press SCR again.

# V1 Simple Car Rig 0.28.0

0.27.0 only went out as test builds (fix1 to fix15). Everything in them is in this release.

## Cars panel layout
- Short labels with the help text in tooltips (hover a control to read it).
- Small buttons in one row under each list: Cars (Pick part, Clear part, Remove car, BOTTOM Pick and Make), Paths (+, -, Find, Place cars, Random starts, Shuffle) and Ground (+, -, Clear).
- Detect and Add selected sit at the top of the Cars box; Guide is a small button at the top.
- Selected car: colour, ID, speed, unit and frames on one line.
- Build strip at the bottom: mode (Simple, Body, Per wheel), All cars, then Build, Refresh and Remove, then Own layers, Proxies and Fast preview. The scene's units, frame rate and frame range show under it.
- The V1 strip at the top is gone; the version shows in the window title and About.
- Button names are shorter: Detect, Add selected, Build, Refresh, Remove (Build all, Refresh all, Remove all with All cars ticked).

## New
- Car colours: every car in the Cars list gets its own colour, shown as a square before its name, and its rig (rectangle, BOTTOM, aim, wheel helpers, tyre outlines, camera mounts) is drawn in it. Rig colour changes it for the selected car. Refresh keeps it.
- Rigs in the scene are listed: when the tool opens and when a scene is opened, every rig is read back into the Cars list with its parts, colour and ID. Rigs built before 0.27 get a colour the first time.
- Render masks panel (V-Ray MultiMatte): one ID for all cars or one ID per car. Sets each car's Object ID and adds CarRig_MultiMatte_... render elements, three IDs each.
- Random IDs in Render masks: each car gets a random ID in a range (all different while the range allows).
- Paths: pick one spline or several and Put cars on paths. One path: every car drives it. Several: cars are spread over them at random, evenly. Built rigs too moves rigged cars (rebuilt, settings and keys kept). Random start points puts each car at a random point in the first 70% of its path, never on top of another car (the Forward offset).
- Pick several cars in the list (Ctrl+click, Shift+click): Remove car, Build selected car, Rig colour and Matte ID act on all of them, and their rigs are selected for Edit rig.
- Playback speed: car-shaped viewport proxies (body and cylinder wheels, never render; the real car is hidden in viewports and shown for renders), switchable per rig on the modifier's new display panel (Proxy or Car mesh, plus Show rig helpers); Fast preview (Collision detail 4 on every rig, old value kept, also applied to rigs built while it is on).
- Speed before rigging: set km/h or mph for the selected or picked cars; used at build (like Set run from speed), applied at once to built cars.
- Paths list: Auto detect cars lists every spline with PATH in its name (PATH1, PATH2, CAR PATH, any case). The list shows each path's length and which cars drive it, with Add selected, Remove and Find PATH splines.
- Run frames and frame rate: set a speed (km/h, mph or now m/s) and how many frames the run lasts, e.g. 15 m/s over 700 frames, on the rig (with a frame rate: Scene, 24, 25, 30, 50, 60) or in the Cars panel. The rig shows how far that is against the spline; short of it the car stops part way, past the end it arrives early and waits.
- Matte ID in the Cars panel changes one car's ID afterwards; the MultiMatte elements follow.

## Changed
- About shows the full version and build; the log's Opened tool line has it too.
- New rigs show the car mesh in viewports; proxies are off by default (tick Show proxies or pick Proxy on the rig for faster playback).
- Wide screens (1300 px and up): the tool opens in two columns, Cars on the left and Edit rig, Render masks, Bake, Testing and About on the right, each scrolling on its own. The Cars list is shorter (about 7 rows).
- Fixed: Progress could dip between keys (smooth tangents overshoot), so the car rolled back for a few frames. Every Progress key the tool writes is linear, Refresh makes old keys linear and drops any that go backwards, and Set run from speed keeps only the first and last key. The self-test checks every frame of every rig.
- Auto detect cars keeps built cars in the list instead of clearing it.
- Fixed: the Car Rig modifier's Ground list was always empty.
- Rig colours are kept on the rig and drawn again whenever the list is read, so they can't drift.
- Shorter panel names: Cars, Edit rig, Render masks, Bake, Testing, About.
- Edit rig: Rig mode and Change rig mode switch a built rig between Simple, Body and Per wheel (settings and keys kept). Refresh keeps the rig's mode.
- Fixed: tyres sank into the road by the car's ground clearance. A BOTTOM made by the tool now sits at the bottom of the tyres, not under the body. Rigs built before need Remove and Build again (Refresh keeps the old BOTTOM).
- Faster ground: each ground ray is remembered and reused (body, suspension, spin and nearby frames cast the same rays), and ground objects are checked for changes once a second instead of on every ray.
- Self-test: with no CAR SURFACE names, it finds the ground under the cars' paths and builds Per wheel; Remove rig check only counts the removed rigs' helpers; matte ID shows none until set.
- Fixed: the self-test stopped at once on Max 2026 ("Unknown property: tagOf in Scene"); its counts no longer sit inside larger expressions.
- Self-test (Testing panel): runs every feature on a test scene or your own scene (held and put back), logs PASS, WARN or FAIL per step, timings, and tyre-to-ground gaps.
- Build all cars and Bake all rigs are now an All cars / All rigs tick box beside the single buttons.
- A car set to Per wheel but built in Body mode (no ground or fewer than four wheels) now says so in the Cars list and the log.
- Fixed: "Bad free thunk local member index" from Put cars on paths (3ds Max 2026). Every loop in the tool that reused a local's name now has its own name, including Bake and Speed test.

---

# V1 Simple Car Rig 0.26.1

## New
- Offset per rig: Side (left or right of the spline), Forward (along it) and Height (above the ground, wheels move with the body). On the Car Rig modifier and in Change a built rig for every selected rig. All keyable, kept by Refresh and baked. Older rigs need Refresh selected rig first.
- Set BOTTOM by hand again: Set BOTTOM for selected car and Make BOTTOM now in the Cars panel, and New BOTTOM for this rig in Change a built rig.

## Fixed
- Cars added with Add selection as a car were built with no ground and rode on the spline instead of the road. The CAR SURFACE objects are now found for them too, and an empty ground list is filled from those names before every build.
- A car built with no ground now says so on its line in the Cars list.

---

# V1 Simple Car Rig 0.26.0

## New
- One Cars panel: Auto detect cars lists every car not rigged yet with its body, four wheels, BOTTOM and spline. Missing parts show in orange.
- Fix a part by dragging it onto another (the two swap, in one car or between cars) or with Pick from scene. Then Build selected car or Build all cars; each car shows whether it was built and why not.
- Naming rule for several cars: one prefix per car (RED_BODY, RED_FRONT_LEFT, RED_CAR_PATH) or one number (BODY_2, FRONT_LEFT_2, CAR_PATH_2). Clones (BODY001) work too.
- Add selection as a car, for a car without a BODY name.
- New spline for selected rigs: moves several rigs to a spline at once, keeping settings and keys.
- Bake all rigs for Vantage / .vrscene: keys every car part and rig camera on every frame, as a keyed copy or replacing the rig with keys on the car.
- Opening the tool offers to rebuild older rigs that use another rigged car as ground.

---

## Changed
- The tool is one window of folding panels: Cars at the top; Change a built rig, Bake, Testing and About folded underneath.
- Mode, ground and options apply to every car. A car without four wheels or ground is built in Body mode.
- Thin logo strip, even spacing and aligned button widths.
- The single-car pickers (Use selection as car, Pick spline, BOTTOM and wheel buttons) are replaced by the car list. An empty BOTTOM is made at build.
- Rigs from older versions need Refresh selected rig once to get the new scripts.

---

## Fixed
- "Call stack overflow" from every Script Controller when two cars used each other as ground. Rig scripts now skip any ground that belongs to a rig.
- Cars on one spline with different Path smoothing no longer rebuild each other's spline table every frame.
- More than eight cars with corner slowdown no longer rebuild their speed plans every frame.
- Auto detect no longer takes another car's parts or BOTTOM. Exclude list never uses other rigged cars or baked copies as ground.
- Build refuses a spline linked under a rigged car.

---

# V1 Simple Car Rig 0.25.x

## New
- Rig cameras can be V-Ray Physical or 3ds Max Physical, and any existing camera can be attached to ride with the car (0.25.0).

## Changed
- CarRig.ms has a contents map, part headers and comments (0.25.1).

---

# V1 Simple Car Rig 0.24.x

## New
- Rig cameras with a stabiliser and a level horizon (0.24.0).

## Changed
- Setup guide covers grouped cars, building without spline or ground, fitting tyres and cameras (0.24.1).

## Fixed
- No brief speed-up mid-bend; steadier steering where spline sections join (0.24.2).

---

# V1 Simple Car Rig 0.23.0

## New
- Path smoothing %: the car takes a smoother line through bends.

---

# V1 Simple Car Rig 0.22.x

## New
- The rear axle tracks the spline (no rear slip), Ackermann front steering, and each wheel spins by its own distance (differential).

## Fixed
- Steering script cut short by a quote inside it (0.22.1).

---

# V1 Simple Car Rig 0.21.0

## New
- Hand-fit the tyre shapes and BOTTOM, then Update rig from helpers keeps them on every rebuild.

---

# V1 Simple Car Rig 0.20.0

## New
- Rolling-circle tyre contact: wheels lift smoothly over kerbs without jitter. Collision detail and Lift smoothing settings.

---

# V1 Simple Car Rig 0.19.x

## New
- Tyre shapes as outline gizmos, and a Show helpers toggle (0.19.0).

## Fixed
- No wheel jitter on flat ground (0.19.0).
- Tyre gizmo and ground contact sit on the tyre mesh, not the pivot (0.19.1).
- Wheels no longer sit into the road: helper scripts go on after every part is linked (0.19.2).

---

# V1 Simple Car Rig 0.18.x

## New
- Tyre collision cylinders drive the ground contact (0.18.0).

## Fixed
- Ground rays hit both sides of faces, and start 2 m up in any scene units (0.18.1).

---

# V1 Simple Car Rig 0.17.0

## New
- Round, wide tyre contact. Slow for kerbs and bumps. The body stays within the suspension travel.

---

# V1 Simple Car Rig 0.16.0

## New
- Build a rig without a spline or ground, and set them later on the rig.

---

# V1 Simple Car Rig 0.15.0

## New
- Ground and spline panel on the rig's own Car Rig modifier.
- Test scene script (tools/test-scene.ms).

---

# V1 Simple Car Rig 0.14.0

## New
- Grouped cars with nested wheel groups.
- The body settles on a damped spring over kerbs.

## Changed
- Remove puts the car back in its original place.

---

# V1 Simple Car Rig 0.13.0

## New
- Panel to change a built rig's ground objects and spline.

---

# V1 Simple Car Rig 0.12.x

## Changed
- Set run from speed moves only the last Progress key (0.12.2).

## Fixed
- Progress keys no longer reset on selection; editing them by hand turns Keep speed off (0.12.1).

---

# V1 Simple Car Rig 0.12.0

## New
- Keep speed if spline changes: after Set run from speed, editing the spline re-times the Progress keys so the car keeps that speed.
- Auto detect finds every object named CAR SURFACE (CAR SURFACE001, CAR SURFACE_02 and so on) and all meshes inside them.

---

## Changed
- Set run from speed starts the run on frame 0.
- Edits to a rig's spline or ground refresh the rig at once, instead of up to 0.2 seconds later.

---

## Fixed
- A wheel over a gap between ground pieces no longer tips the car: it takes the height of the wheels that found ground.

---

# V1 Simple Car Rig 0.11.0

## New
- Corner speed: with Slow on corners on, the car never goes faster than each bend allows, brakes for bends at Braking g, keeps its speed if it is already slow enough, then pulls away again.
- Speed readout in km/h and mph from the scene units, top speed, and Set run from speed.
- Car Rig modifier split into six folding panels: presets, drive and speed, bank and dive, wheels, body, corners.
- Presets stay showing what was picked and are saved with the scene.

---

## Changed
- More bank on corners: V1 default 70 degrees per g, car types lean about 1.5 times more.
- Speed unit defaults to mph.
- Wider number boxes and shorter labels.

---

## Fixed
- Panels flickering while scrubbing (the speed readout now updates on a button).
- Speed readout error "Unknown property pos".

---

# V1 Simple Car Rig 0.9.6

## New
- Bank on turns from real cornering: speed squared times how sharp the bend is. Sharper and faster turns lean more.
- Dive and squat: the nose dips when braking and lifts when pulling away, with separate Start ease and Stop ease.
- Ease in / out: the car pulls away from rest and brakes to a stop before the end of the spline, still on your Progress keys.
- Corner slowdown (optional): the car slows into bends and makes the time up on straights.
- Presets on the Car Rig modifier: Car type (10 types), Suspension (soft, mid, hard) and Body look.
- Refresh selected rig: rebuilds from the same parts, keeping every modifier setting and the Progress keys.
- Check steering now also reports body and suspension numbers.

---

## Changed
- Bank and dive limits ease in softly (Max bank, Max dive / squat) and can be pushed far for a stylised look.
- Car Rig modifier laid out in short groups so no labels are cut off.
- Defaults: V1 look (bank 45 per g, 60-frame ease), 4 m look ahead.
- Spline edits are picked up automatically.

---

## Fixed
- Jittery banking: the lean now comes from the spline and Progress keys, not the bumpy ground fit.
- Ground rays that miss (spline under the road) try again from higher up.

---

# V1 Simple Car Rig 0.6.1

## New
- Auto detect by name: FRONT_LEFT, FRONT_RIGHT, BACK_LEFT, BACK_RIGHT, BODY, CAR PATH and CAR SURFACE.
- Per-wheel suspension, with Suspension and Travel on the Car Rig modifier.
- Realistic body motion: the body rises, pitches and rolls with the ground a few frames late (Body follow, Body lag).
- Bake a copy: instance copies of the car keyed on every frame, on their own layer, with a frame range, progress bar and Esc to cancel.
- Rig and car go on their own layer when built (optional); Remove puts everything back.
- Setup guide button, Speed test and Check steering buttons, and a log.

---

## Changed
- Playback is about 300 times faster: spline lookups come from a table built once instead of being re-measured every frame. Redraw went from about 4.7 seconds to about 14 ms per frame in testing.
- Steering reads only the spline: travel direction against the line to the look-ahead point.
- Wider dialog in two columns, in Max's own colours with the V1 header and version number.
- Look ahead defaults to 8 m.
- Licence: proprietary, Visualisation One.

---

## Fixed
- The car turns smoothly along the spline instead of in steps.
- Wheels spin about their own axle (pivot orientation) and brakes no longer spin.
- Front wheels no longer lock to one side.
- Build errors in Max 2026 ("Bad free thunk", group detach, reserved word).
