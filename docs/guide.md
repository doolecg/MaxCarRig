# V1 Simple Car Rig: guide

How to rig a car so it drives itself along a road in 3ds Max. Version 1.1.0.

## 1. How it works

Learn these five ideas and the rest of the tool makes sense.

- **Spline.** The line the car drives along. Draw it down the middle of the lane.
- **Progress.** How far along the spline the car is, from 0% (start) to 100% (end). Two keys on Progress, one at the start and one at the end, make the car drive. Their timing sets the speed.
- **Ground.** The objects the car sits on, such as the road and kerbs. The rig looks straight down from the spline to find them.
- **BOTTOM.** A small helper under the car that marks where the car touches the ground.
- **The rig.** A rectangle round the car called `<car>_CarRig`. Select it to change anything about that car.

Every frame is worked out from these, so the car does the same thing each time you play, scrub or render. There is no physics to go wrong.

## 2. Install

1. Drag `V1_SimpleCarRig.mzp` onto any 3ds Max viewport. The panel opens.
2. To open it again later, add the SCR button to a toolbar: Customize > Customize User Interface > Toolbars, category V1_Scripts.

Shift+click SCR opens the classic window instead. It does the same jobs.

## 3. Get the car ready

The tool finds the parts by their names. Case, spaces and dashes don't matter.

| Part | Name it | Notes |
| --- | --- | --- |
| Car body | `BODY` | The whole car can be one group. |
| Wheels | `FRONT_LEFT`, `FRONT_RIGHT`, `BACK_LEFT`, `BACK_RIGHT` | A wheel can be a group (rim, tyre, brake). `FL`, `RR` also work. |
| Spline | anything with `PATH` in it | `PATH1`, `CAR_PATH`. |
| Ground | `CAR SURFACE...` | Optional. With none, the tool uses whatever is under the paths. |

**Several cars:** give each car its own prefix, such as `CAR1_BODY`, `CAR1_FRONT_LEFT`, then `CAR2_BODY`. A number on the end works too (`BODY_2`).

**Wheel pivots:** put each wheel's pivot in its centre (Hierarchy > Affect Pivot Only > Center to Object). If you'd rather not, set Wheel centre to Tyre centre under Options.

## 4. Your first car

1. Press **Detect**. Each car is listed with its parts. Paths and ground fill in too.
2. Check the list. A missing part shows in orange. To fix one, drag a part onto another to swap them, or click it and press Pick.
3. Pick a mode (see below).
4. Press **Build**. Tick All cars first to build every car.
5. Press Play.

No spline or BOTTOM yet? Build still works. It makes a straight 30 m spline and a BOTTOM under the car, and you can swap them later.

### Which mode?

| Mode | What the car does | Use it for |
| --- | --- | --- |
| Simple | Follows the spline. No ground. | Quick tests and flat roads. The lightest. |
| Body | Sits on the ground at one point, BOTTOM. | Most shots. |
| Per wheel | Each tyre finds the ground on its own, so it rolls up kerbs. | Kerbs, bumps and close-ups. Needs four wheels and ground. |

## 5. Speed and timing

Select a car in the list, type a speed under Selected car and pick km/h, mph or m/s. The rig is keyed to drive at that speed.

- **Run frames** sets how long the drive lasts. 0 means it drives to the end of the spline. Fewer frames than the spline needs and the car stops part way. More, and it arrives early and waits.
- To change it later, select the rig and use **Set run from speed** on its Car Rig modifier.
- Or move the last Progress key yourself. Closer keys mean a faster car.

Progress keys are always straight lines, so the car never rolls backwards between them.

## 6. Paths and start points

The Paths list shows every path, how long it is and which cars use it.

- **Place cars** puts the cars on the paths. With several paths, cars are shared out evenly at random.
- **Random starts** gives each car a random start point, so cars on one path don't sit on top of each other.
- **Shuffle** shares them out again in a new order.

## 7. Traffic: lots of cars on one spline

Traffic fills a spline with copies of cars you've already built. It works like a scatter tool.

1. In **Paths**, click the path you want traffic on. To use another spline, select it and press +, or press the target button and click it.
2. Under **Traffic on ...**, tick the cars that can go on it. Each copy is a random one of them. Only built cars are listed.
3. Set Copies (0 means no traffic) and the numbers below.
4. Press **Make copies**, or just Build: Build makes the traffic on every path that has some set. Random starts and Shuffle give the copies new places too.

| Setting | What it does |
| --- | --- |
| Copies | The most cars on the path. 0 means no traffic. Fewer are made if the path fills up. |
| Spacing | The gap from one car's front to the next car's front. |
| Random gap | Adds up to this much extra to each gap, so the traffic looks natural. |
| Start offset | How far along the spline the first copy sits. |
| Side | Moves all copies off the spline, for another lane. Left is plus. |
| Random side | Moves each copy up to this far either way. |
| Seed | Change it for a different mix. The same seed always gives the same traffic. |
| Rig as | Simple is the lightest. Body sits on the ground. Same copies the car's own mode. |

Good to know:

- Copies are **instances**: they share their car's mesh, so a long queue adds little to the file. Change the original's mesh and every copy changes too.
- Each copy has its own rig with the car's speed and settings. Select it to tweak one car.
- Every rig on the path has the same Traffic settings on its Car Rig modifier (traffic on this spline), so you can change them and press Make copies from there too.
- Make copies again to replace the traffic. Clear copies removes it. Your original cars are never touched.
- Copies live on a layer called `<spline>_Traffic` and don't appear in the Cars list.
- On a spline with open ends, cars that reach the end stop there. For traffic that keeps moving, use a closed spline or a short run.

## 8. Changing the ground

Select the rig, then use Edit rig in the panel (or the ground and spline panel on the rig's own Car Rig modifier).

- **Refresh ground.** Use it after you edit the road, for example after making it longer or moving a kerb. The rig reads the ground again straight away, and so does every other rig on the same ground.
- **Add ground under spline.** Adds anything the spline runs over that isn't ground yet, such as a new piece of road.
- **+** adds the objects you've selected. Select some rig rectangles as well to add the ground to all of them at once.
- **-** takes the highlighted object off.

These are quick: the rig isn't rebuilt, so settings and keys stay exactly as they are.

## 9. Changing a built rig

Edit rig in the panel:

- **New spline** moves the selected rigs to another spline.
- **Make BOTTOM** puts a new BOTTOM under the car, uses it and selects it. Move it if the car sits too high or low, then press Update rig from helpers on the rig.
- **Pick BOTTOM**: place your own helper where the car should touch the ground, then pick it.
- **Mode** switches between Simple, Body and Per wheel.
- **Side, Forward, Height** move the car off the spline. With Auto Key on, they set keys, so a car can change lanes.

**Refresh** (in Build) rebuilds the rig from the same car, spline and ground. Use it after editing the car itself. Settings and keys are kept.

**Remove** takes the rig off and puts the car back where it was.

## 10. The Car Rig modifier

Select the rig rectangle and open the Modify panel. Everything here can be keyed.

| Panel | What's in it |
| --- | --- |
| Presets | Car type, suspension (soft, mid, hard) and body look. A quick start; change anything afterwards. |
| Drive and speed | Progress, look ahead, max steer, reverse, path smoothing, offsets, ease in and out, speed tools. |
| Bank and dive | How far the body leans in turns and dips when braking. |
| Ground and spline | Refresh ground, the ground list, add or remove ground, pick a new spline, Make new BOTTOM, Update rig from helpers. |
| Traffic on this spline | The same Traffic settings as in Paths, kept on this rig's spline, with Make copies and Clear copies. |
| Display | Show a quick proxy or the real car in the viewport, and show or hide the helpers. |
| Wheels | Tyre spin, suspension, travel, ray height, collision detail, lift smoothing. |
| Body | How the body follows the ground and how late. |
| Camera | Add or attach a camera that rides with the car. |
| Corner slowdown | Slow for tight bends and for kerbs and bumps. |

## 11. Fitting the tyres

In Per wheel mode the tyre outlines (`..._CarRig_Tyre..`) are what touch the ground. If a wheel sinks or floats:

1. Tick Show rig helpers on the rig's Display panel.
2. Move or resize each outline so it hugs its tyre.
3. Move BOTTOM if the whole car sits too high or low.
4. Press **Update rig from helpers**. Your fit is kept from then on.

## 12. Render masks

For V-Ray. Each car gets an Object ID and the tool adds MultiMatte render elements.

- **One ID for all cars**: one mask covers every car.
- **One ID per car**: a mask for each car.
- **Random IDs**: each car gets a different random ID.

On other renderers the Object IDs are still set, so your renderer's own ID masks can use them.

## 13. Baking

A live rig works out every frame as you play. Baking turns it into plain keys, which play fast and work anywhere.

- **Bake copy** makes a keyed copy of the selected rig and hides the rig.
- **Bake for Vantage** keys every car part for a Chaos Vantage `.vrscene` export. Tick Replace to swap the rigs for keys.

Pick Timeline or a custom range first. Esc cancels.

## 14. Fixing problems

| Problem | Fix |
| --- | --- |
| The car faces the wrong way | Put both front wheels in the car's list and build again. To drive the spline backwards, tick Reverse. |
| The car floats or sinks | Move BOTTOM, or fit the tyre outlines (section 11). |
| The car ignores a road you just edited | Press Refresh ground. |
| The car drops through the road in places | The spline dips under the road there. Raise Ray height or lift the spline. |
| The car jumps up onto a bridge | Lower Ray height so the rays start under the bridge. |
| Wheels jitter | Raise Lift smoothing or Collision detail. |
| Playback is slow | Turn on Fast preview or Proxies, use Simple for traffic, or bake. |
| A car isn't listed | It needs a BODY name, or it's already rigged. Or select it and press Add selected. |
| Anything else | Open the log (Testing > Log) and send it. |

To show the hidden Testing section, click the Visualisation One name at the top of the panel 10 times quickly. Run self-test checks every feature and writes the results to the log.
