# V1 Simple Car Rig: full guide

This guide takes you from a car model to a finished, baked drive. It covers every button in the tool and every setting on the rig. Version 0.27.0.

Read this first:

1. Name your parts (section 2). Auto detect cars then lists every car in the scene, ready to build.
2. Every setting you will want to change after building is on the rig's Car Rig modifier (section 6), not in the tool window.
3. For smooth playback, or to take the drive to Chaos Vantage, bake it (section 9).
4. Something wrong? Press Open log in the tool and send the log.

## 1. Install

1. Drag `dist/V1_SimpleCarRig.mzp` onto any 3ds Max viewport. The tool window opens.
2. To open it again later, add the SCR button to a toolbar: Customize > Customize User Interface > Toolbars, category V1_Scripts, drag "V1 - Simple Car Rig" onto a toolbar. You can give it a hotkey on the Keyboard tab in the same way.

You can also run `CarRig.ms` with Scripting > Run Script. To update, drag the new .mzp onto a viewport. Rigs already in your scenes keep working as they are, and you can open and play them on a PC without the tool.

### Updating to 0.26

Rigs built with an older version keep their old scripts until you select each one and press Refresh selected rig. Do that once per rig: it brings in the faster playback with several cars and the fix below, and keeps every setting and key.

If a scene shows a flood of Script Controller "Call stack overflow" errors, two cars are using each other as ground (older versions could do this in Exclude list mode). Click through the errors, open the tool, and say yes when it offers to rebuild those rigs. Then save the scene.

## 2. Get your car ready

### Name the parts

Auto detect finds parts by name. Spaces, dashes and upper or lower case do not matter, so `Front Left`, `front-left` and `FRONT_LEFT` all work.

- BODY: the car body. The whole car can be one group, with the wheel groups inside it.
- FRONT_LEFT, FRONT_RIGHT, BACK_LEFT, BACK_RIGHT: the wheels. REAR_LEFT, FL, RR and similar short names work too. A wheel can be a group (rim, tyre, brake).
- CAR PATH: the spline to drive along.
- CAR SURFACE: the road or ground. Every object whose name starts with CAR SURFACE counts (CAR SURFACE001, CAR SURFACE Kerb and so on), and so does everything inside them.

### Several cars in one scene

Copies of a car keep working: a number on the end of a name is ignored, so BODY001 and FRONT_LEFT001 are found like BODY and FRONT_LEFT. Auto detect cars lists them all. Parts already in a rig are skipped, wheels inside or nearest the car win, and each car gets its own BOTTOM. Cars can share one spline and one road, each with its own speed and settings.

Naming rule for several cars: give every part of one car the same name before the part, or the same number after it. Plain names (BODY, FRONT_LEFT, CAR PATH) still work for the first car.

| Car | Body | Wheels | Spline |
| --- | --- | --- | --- |
| Prefix style | RED_BODY | RED_FRONT_LEFT, RED_FRONT_RIGHT, RED_BACK_LEFT, RED_BACK_RIGHT | RED_CAR_PATH |
| Number style | BODY_2 | FRONT_LEFT_2, FRONT_RIGHT_2, BACK_LEFT_2, BACK_RIGHT_2 | CAR_PATH_2 |
| Clones | BODY001 | FRONT_LEFT001 and so on | CAR_PATH001 |

Prefix and number can be combined (RED_BODY_2). Short wheel names (FL, RR) take a number but not a prefix, so use the long names with a prefix. A car with no spline of its own shares the nearest one. CAR SURFACE is shared by all cars and needs no prefix.

To move cars to another spline later, select their rigs and press New spline for selected rigs: settings and keys are kept.

### Wheel pivots

Put each wheel's pivot in its centre: select the wheel, Hierarchy panel > Affect Pivot Only > Center to Object. If you would rather not move pivots, set Wheel centre to Tyre centre in the tool (section 3).

### Which way the car faces

The car can face any world direction. With both front wheels in the car's list, the tool works out which way the car faces from them. Without them, set Car front faces (world) to the axis the nose points along.

## 3. The tool window, top to bottom

The tool is one window of folding panels: click a panel's title to open or close it. Cars is open at the top, under a thin strip with the version; Edit rig, Render masks, Bake, Testing and About start folded.

### Setup guide

A short version of this guide in a pop-up.

### Cars

- Auto detect cars: lists every car not rigged yet, each with its parts: Body, the four wheels, BOTTOM and Spline. It finds CAR SURFACE as ground too. Missing parts show in orange and each car's line says ready or what is missing.
- Add selection as a car: for a car without a BODY name. Select it (its group, or body and wheels) first; wheels inside are found by name.
- Fix a part: drag it onto another part and the two swap (in one car or between cars; dropped on a car's line, it swaps with the same part of that car). Or select the part, press Pick from scene and click its object in the viewport. Picking one part of a closed group picks the whole wheel group. Clear part empties it, Remove car takes the car off the list, and double-clicking a part selects it in the scene.
- An empty BOTTOM is made under the middle of the car at build, on its lowest point; move it up or down later if the car sits too low or high. An empty Spline gets a straight 30 m one.
- Set BOTTOM for selected car: select the car in the list, then pick the helper that marks where the car meets the ground. Make BOTTOM now puts one at the car's lowest point and selects it, so you can move it before building. A BOTTOM can't be part of the car or belong to another rig.
- Colours: every car gets its own colour, shown as a square before its name. Its rig (rectangle, BOTTOM, aim, wheel helpers, tyre outlines, camera mounts) is drawn in that colour, so you can tell the rigs apart in the viewport. Select a car and use Rig colour to change it.
- Matte ID: the selected car's Object ID, for render masks (see MultiMatte below). 0 means none.
- Several cars at once: Ctrl+click cars in the list to pick or drop them, Shift+click to pick a run. Remove car, Build selected car, Rig colour and Matte ID then act on all of them. Picking several rigged cars also selects their rigs in the scene, so Edit rig's offsets and New spline change them together.
- Viewport (all rigs): Show proxies (off by default, so new rigs show the car mesh) shows each rig as a simple car shape with cylinder wheels in the car's colour instead of the real car; renders use the real car (two callbacks saved in the scene show it again while rendering). Each rig can choose for itself on its Car Rig modifier's display panel (Viewports show: Proxy or Car mesh). Turn proxies off before a Vantage live link or .vrscene export, which may not run those callbacks. Fast preview sets every rig's Collision detail to 4 for quicker playback and keeps the old value; untick it before rendering or baking. For the smoothest playback, bake (section 9).
- Speed: set a speed (km/h, mph or m/s) for the selected or picked cars before building; the car is built to drive its spline at that speed, like Set run from speed on the rig. On a built car the rig changes at once. 0 keeps the default (the whole spline over the timeline).
- Run frames: how long the run lasts at that speed, at the scene's frame rate. 0 drives to the end of the spline. Short of the spline, the car stops part way; past its end, it arrives early and waits.
- Paths: the list shows each path with its length and the cars on it. Auto detect cars (or Find PATH splines) lists every spline with PATH in its name, any case (PATH1, PATH_2, CAR PATH). Add selected adds the splines selected in the viewport; Remove takes the highlighted one off the list. Put cars on listed paths then gives every car in the list a path: with one path they all drive it; with several, the cars are shuffled and dealt out in turn, so each path gets a random, even share. Cars already rigged only move when Built rigs too is ticked (each is rebuilt on its new path, settings and keys kept). With random start points ticked, each car starts at a random point in the first 70% of its path, and cars sharing a path never start on top of each other (each gets its own stretch). The start point is the rig's Forward offset, so you can change it later in Edit rig. Built rigs too is on by default. To shuffle start points without changing paths, pick cars (or none for all) and press Random start points.
- Rigs already in the scene are listed when the tool opens and when you open another scene, with their colour, ID and parts, so a scene you come back to shows what is what. Rigs built before 0.27 get a colour the first time they are listed.

### Mode

- Simple (spline only): the car rides the spline at the BOTTOM height, pitched along it. No ground, steering or bank.
- Body (BOTTOM): the car sits on the ground under the BOTTOM helper, tilted to the surface.
- Per wheel (4 wheels): cars without four wheels or ground are built in Body mode. Each tyre finds the ground under it, as a round, wide tyre, so it rolls up kerbs instead of jumping. This gives the best result over kerbs and bumps.

### Ground (all cars)

- Include list: only the objects in the list are ground.
- Exclude list: every visible mesh except the list and the car is ground (the tool takes the list when you press Build). Other rigged cars and baked copies never count as ground.
- Ray start above spline: how far above the spline the tool looks down for ground. Keep it above the highest bump but below any bridge the car drives under.
- Add selected, Remove, Clear: change the list.

### Options (all cars)

- Wheel centre: Pivot point, or Tyre centre (the middle of the tyre's box, if your pivots are not centred).
- Car front faces (world): only used when the front wheels are missing.
- Look ahead: how far ahead along the spline the steering aims.
- Max steer (deg): the furthest the front wheels turn.
- Bank (deg per g): how far the body leans in a turn.
- Own layer for each rig and its car: on by default. Untick it to leave them on their own layers.

### Build, Refresh, Remove

- Build selected car: builds the car selected in the list (or the car of the selected part). Undo works.
- All cars (advanced): tick it and Build, Refresh and Remove act on every car in the list or rig in the scene, and the buttons say so (Build all cars, Refresh all rigs, Remove all rigs). Each car's line then says built, or why not.
- Refresh selected rig: rebuilds the selected rig from the same car, spline and ground, keeping every setting and your Progress keys. Use it after editing the car.
- Remove selected rig: takes the rig off and puts the car back where it was, in its old groups and on its old layers. Cameras you added stay.

### Edit rig

Select the rig's rectangle first. The panel then follows that rig, so you can select ground objects without losing it.

- Add selected ground, Remove from list, Add CAR SURFACE: change the rig's ground. Each change rebuilds the rig at once.
- New spline for selected rigs: move every selected rig (or the one shown) to another spline, keeping settings and keys.
- New BOTTOM for this rig: place a helper where the car should meet the ground (at the current frame), then pick it. The rig is rebuilt with it, keeping settings and keys.
- Rig mode and Change rig mode: switch a built rig between Simple, Body and Per wheel. The rig is rebuilt, keeping settings and keys. Refresh keeps the mode the rig was built in, so use this to change it. Per wheel needs the car's four wheels and ground on the rig: add ground first.
- Offset from spline and ground: Side moves the car left (+) or right (-) of the spline, Forward moves it along the spline, Height lifts or drops it so it sits right on the road. They change every selected rig. With Auto Key on they set a key, so a car can drift across a lane or pull ahead. Rigs built before 0.26.1 need Refresh selected rig first.

### Render masks (MultiMatte)

For V-Ray. Works on every car in the Cars list.

- One ID for all cars: every car gets First ID, so one mask covers all of them.
- One ID per car: car 1 gets First ID, car 2 the next, and so on, in list order.
- Random IDs: each car gets a random ID from First ID to Last ID, all different while the range has enough IDs.
- Set up MultiMatte: sets each car's Object ID on all its render objects and adds MultiMatte render elements named `CarRig_MultiMatte_...`, three IDs to each (red, green, blue). Press it again to start over; other render elements are left alone.
- To change one car afterwards, select it in the Cars list and set Matte ID. Cars sharing an ID share a mask. The MultiMatte elements update to match.
- Not on V-Ray? The IDs are still set on the cars, so your renderer's own Object ID mask can use them.

### Bake

- Timeline or Custom range: which frames to bake.
- Bake a copy of the selected rig: see section 9.
- Replace rigs with keys on the car, and Bake selected rigs for Vantage / .vrscene: see Baking for Chaos Vantage in section 9.
- All rigs (advanced): both bakes act on every rig in the scene.

### Testing

- Check steering and Speed test: write measurements to the log for fault-finding.
- Open log: opens `V1_SimpleCarRig.log` from 3ds Max's temp folder.
- Run self-test: runs every feature with no pop-ups and writes PASS, WARN or FAIL for each to the log, with timings and how far each tyre sits from the ground. Test scene makes its own road, paths and three cars; Current scene works on your open scene. Either way your scene is held first and put back at the end (save it first). Send the log back if anything fails.

## 4. What Build makes

- `<car>_CarRig`: the rectangle round the car, in the car's colour. This is the rig root. Select it to change settings.
- `<car>_CarRig_Aim`: the point the front wheels steer at, riding the spline ahead of the car.
- Steering, spin and suspension helpers for each wheel, and an outline for each tyre (`..._CarRig_Tyre..`).
- A layer named after the rig, holding the rig and the car (unless you unticked it).

The car runs from the start to the end of the spline over the timeline. Scrub the time slider to check it.

## 5. Fitting the tyres

In Per wheel mode, the tyre outlines are what touch the ground. If a wheel sinks into the road or floats above it:

1. Select the rig and tick Show rig helpers on the "display" panel of its Car Rig modifier.
2. Move or resize each tyre outline so it hugs its tyre.
3. Move BOTTOM if the whole car sits too high or low.
4. Press Update rig from helpers. Your fitted outlines are kept on every later Refresh.

## 6. The Car Rig modifier

Select the rig rectangle and open the Modify panel. Every setting here can be animated with Auto Key.

### Presets

- Car type: saloon, hatchback, sports car, supercar, muscle car, SUV / 4x4, van, truck / lorry, off-road buggy or classic car. Sets suspension and body motion to suit.
- Suspension: soft, mid or hard.
- Body look: V1 default, subtle, sporty, exaggerated, or off (no body motion).

The chosen preset stays showing. You can change any value after.

### Drive and speed

- Progress %: where the car is along the spline, keyed 0 to 100 over the timeline. Move or add keys to change the timing.
- Look ahead and Max steer: as in the tool window.
- Reverse along spline: drive from the last vertex to the first, nose first.
- Path smoothing %: takes a smoother line through bends, cutting them a little like a real driver. 0 follows the spline exactly.
- Offset Side, Forward, Height: the same offsets as in the tool's Edit rig panel. All keyable.
- Ease in / out, Start frames, Stop frames: the car pulls away from rest and brakes to a stop, still leaving and arriving on your Progress keys.
- Speed now: the car's speed at the current frame, in km/h, mph and m/s.
- Measure speed: finds the top speed over the run.
- Cruise speed, Unit (km/h, mph, m/s), Run frames, Frame rate, Set run from speed: sets the Progress keys so the car cruises at that speed. Run frames 0 drives to the end of the spline. With Run frames set (say 15 m/s over 700 frames), the two lines under the button say how far that is against the spline: short of it, the car stops part way (and slows to a stop with Ease on); past its end, the car reaches the end early and waits until the last frame. Frame rate Scene keeps the scene's rate; 24, 25, 30, 50 or 60 sets the scene to it after asking (other animation keeps its timing in seconds).
- The Progress keys are always linear, so the car never rolls back between keys. Set run from speed leaves just the first and last key.
- Keep speed if spline changes: when you edit the spline, the Progress keys are stretched so the speed stays the same. Editing the Progress keys by hand turns this off, and the status bar tells you.

### Bank and dive

- Bank (turns): Deg per g, Ease frames and Max deg. How far the body leans out of a turn, how quickly, and the most it can lean.
- Dive / squat: Deg per g, Start ease, Stop ease and Max deg. The nose lifts when the car speeds up and dips when it brakes.

### Ground and spline

The same ground and spline controls as the Edit rig panel, plus Update rig from helpers (section 5). The Ground list shows the rig's ground objects.

### Display

Viewports show: Proxy (a car shape and cylinder wheels, quick to draw) or Car mesh (the default). Renders always use the real car. Show rig helpers hides or shows the steer, bank, suspension, spin and tyre helpers.

### Wheels

- Tyre spin x: 1 is real rolling, 0 stops the wheels, above 1 gives wheelspin.
- Suspension: 0 to 1, how much each wheel follows the ground under it.
- Travel: how far a wheel can move up and down.
- Ray height: the same as Ray start above spline in the tool window.
- Collision detail: how many points each tyre is tested at. Higher is smoother over sharp kerbs, but slower.
- Lift smoothing: softens the wheels rising and falling. Raise it if wheels jitter.

### Body

- Realistic motion: the body rides on springs, rising, falling, pitching and rolling a few frames after the ground. Untick for a stiff body.
- Follow: 0 to 1, how much of the ground's movement the body takes.
- Lag frames: how late the body follows.

### Camera

- New camera type: Standard, V-Ray Physical or Physical (3ds Max).
- Add camera: puts a camera behind and above the car, looking at it. Move it anywhere; it rides with the car.
- Attach a camera: pick a camera you already have. It rides with the car from where it stands.
- Stabiliser: 0 to 1, smooths out shakes from kerbs and bumps.
- Keep horizon level: stops the camera rolling and pitching with the body.

### Corner slowdown

- Slow on corners: the car never goes faster than each bend allows, and brakes before tight bends.
- Corner speed: the speed for a bend of Tight radius. Gentler bends allow more.
- Braking g: how hard the car brakes for a bend.
- Slow for kerbs and bumps: the car crosses each kerb or bump slowly; the taller it is, the slower.

With these on, the car can arrive later than your last Progress key.

## 7. Changing the timing

- Move the last Progress key to make the whole run faster or slower.
- Add keys in between to speed up or slow down part of the run.
- Or type a speed into Cruise speed (and Run frames if the run has a set length) and press Set run from speed. The keys in between go, the last key moves.
- Keys you add are made linear on Refresh, so Progress never goes down. Smooth keys overshoot and made the car roll back for a few frames.

## 8. Building without a spline or ground

You can build first and choose later. With an empty Spline in the car's list, the tool makes a straight 30 m spline and the car rides on it. With no ground, the car rides on the spline. Set the real ones on the rig's ground and spline panel.

## 9. Baking for smooth playback

A live rig works out every frame as you play, so a long road or a detailed ground can play slowly. Baking makes a plain keyed copy:

1. Select the rig rectangle.
2. Choose Timeline or Custom range.
3. Press Bake a copy of the selected rig. Esc cancels.

The copy goes on its own `<rig>_Baked` layer and the live rig is hidden. To change the drive, unhide the rig, change it, and bake again. Outside a custom range, the copy holds its first and last positions.

### Baking for Chaos Vantage (.vrscene)

Vantage plays the keyed motion in a .vrscene, so bake the rigs to plain keys before exporting:

1. Select the rigs to bake, or select none to bake every visible rig.
2. Choose Timeline or Custom range.
3. Tick Replace the rigs with keys if you want no live rig left in the scene (undo brings it back). Leave it off to keep the rig hidden and bake a keyed copy, as Bake a copy does.
4. Select the rigs (or tick All rigs) and press Bake selected rigs for Vantage. Every car part and every rig camera gets a key on every frame.
5. File > Export > V-Ray scene (.vrscene) with animation on, over the same frames, then open the file in Vantage.

Hidden rigs are not exported, so the copy is what Vantage sees.

## 10. Removing a rig

Select the rig rectangle and press Remove selected rig. The car goes back to where it was before the rig, with its old parents, groups and layers. Cameras you added stay in the scene.

## 11. Problems and fixes

- The car sits sideways or drives backwards: the front direction was wrong. Put both front wheels in the car's list, or set Car front faces (world), then Remove and Build again. To drive the other way along the spline, tick Reverse along spline.
- The car floats or sinks: move BOTTOM, or fit the tyre outlines (section 5).
- A wheel sits in the road: fit its tyre outline and press Update rig from helpers.
- The car falls through the road in places: the spline dips under the road there. Raise Ray start above spline, or lift the spline.
- The car jumps onto a bridge above it: lower Ray start above spline so the rays start under the bridge.
- Wheels jitter: raise Lift smoothing, or raise Collision detail.
- Playback is slow: bake a copy (section 9).
- A car is missing from the list: its body needs a BODY name (see the naming rule in section 2), or it is already rigged. Or select it and press Add selection as a car.
- A car took another car's wheel: drag the wheel onto the right car's slot (the two swap), or give each car's parts their own prefix or number.
- A car's line says not built: the reason follows it, and the log has the details.
- "Call stack overflow" errors from every Script Controller: see Updating to 0.26 (section 1).
- The rig says it was built with an older version: Remove it and build it again.
- Anything else: press Open log and send the log.
