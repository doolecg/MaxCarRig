<h1 align="center">V1 Simple Car Rig</h1>

<p align="center">
  <strong>Put any car model on a spline in 3ds Max and it drives like a real one.</strong><br>
  It sits on the road, steers to a point ahead, spins its wheels, rides kerbs on its suspension, leans and dives.<br>
  No physics to babysit: the same result every time you scrub or render. Nothing leaves your computer.
</p>

<p align="center">
  <a href="LICENSE"><img alt="Licence: proprietary" src="https://img.shields.io/badge/licence-proprietary-f2a516?style=flat-square&labelColor=161616"></a>
  <img alt="3ds Max 2017 or newer" src="https://img.shields.io/badge/3ds%20Max-2017%2B-f2a516?style=flat-square&labelColor=161616">
  <img alt="Version 1.1.0" src="https://img.shields.io/badge/version-1.1.0-f2a516?style=flat-square&labelColor=161616">
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#the-panel">The panel</a> ·
  <a href="#rig-modes">Rig modes</a> ·
  <a href="#known-limits">Known limits</a> ·
  <a href="docs/guide.md">Full guide</a>
</p>

<p align="center">
  <img src="docs/images/panel.png" alt="The Car Rig panel with four cars listed, CAR2 open showing its body, wheels, BOTTOM and path, two paths, four ground objects and Build all ready" width="900">
</p>

Animating a car by hand means keying the body, four wheels, steering, suspension and body roll, then doing it all again when the road changes. This tool rigs the car to a spline instead. Every frame is worked out from the spline, the ground and one Progress value, so it plays the same in the viewport, on a render farm and after a bake.

The rig is a set of script controllers saved in the .max file, so a rigged scene opens and plays on a PC without the tool. Remove puts the car back where it was, on its old layers and in its old groups.

## Install

Needs 3ds Max 2017 or newer on Windows. The panel shown here needs 3ds Max 2025 or newer and is built for 3ds Max 2026. Older versions open the classic MaxScript window, which does the same jobs.

1. Download `V1_SimpleCarRig_1.0.1.mzp` from the [latest release](https://github.com/doolecg/MaxCarRig/releases/latest) (or use `dist/V1_SimpleCarRig.mzp` from this repo).
2. Drag it onto any 3ds Max viewport. The panel opens.
3. To open it again later, add the SCR button to a toolbar: Customize > Customize User Interface > Toolbars, category V1_Scripts. Shift+click SCR opens only the classic window.

Updating from an older version? Drag the new .mzp in the same way, then select each rig in your old scenes and press Refresh to give it the new scripts. Settings and keys are kept.

## Quick start

1. **Name the parts.** Give every part of one car the same prefix: `CAR1_BODY`, `CAR1_FRONT_LEFT`, `CAR1_FRONT_RIGHT`, `CAR1_BACK_LEFT`, `CAR1_BACK_RIGHT`. The next car is `CAR2_...`, and so on. Case, spaces and dashes don't matter.
2. **Draw the paths.** Any spline with PATH in its name is picked up (`PATH1`, `PATH2`, `CAR_PATH`). Several cars can share one path.
3. **Press Detect.** Every car is listed with its parts, and the paths and ground are filled in. Ground is anything named `CAR SURFACE`, or, if there is none, whatever lies under the paths.
4. **Check the list.** Missing parts show in orange. Drag a part onto another to swap them, or click it and use Pick.
5. **Tick All cars and press Build all.** Then play.

Each car gets a `<car>_CarRig` rectangle. Select it to change speed, steering, suspension, bank, camera and more on its Car Rig modifier. No path or ground yet? Build still works: the car rides a straight 30 m spline until you give it a real one.

## The panel

The panel docks left or right of the viewports or floats, and remembers where you put it and which sections you folded. Click a section's title to fold it. Wide, it shows two columns; docked narrow, it stacks into one.

<p align="center">
  <img src="docs/images/panel-narrow.png" alt="The panel docked narrow, in one column, with the lower sections folded" width="360">
</p>

**Left column: setting up cars**

| Section | What it does |
| --- | --- |
| Cars | Detect, Add selected, and the car table: colour, Matte ID, speed and status. Click a car to see its parts. Drag a part onto another part or car to swap. Double-click selects it in the scene. Ctrl+click and Shift+click pick several cars. BOTTOM Pick and Make set where a car meets the ground. |
| Selected car | Rig colour, Matte ID, speed (km/h, mph or m/s) and how many frames the run lasts. |
| Paths | Every path with its length and the cars on it. Add, remove or find paths, Place cars, Random starts and Shuffle. Traffic fills a spline with instanced copies of built cars: tick the cars, set copies, spacing, random gap, start and side offsets and a seed. |
| Ground | Include list (only these are ground) or Exclude list (everything else is), and how far above the path the ground rays start. |
| Options | Wheel centre, which way the car faces, look ahead, max steer and bank. |
| Build | Rig mode, Build, Refresh and Remove (for every car when All cars is ticked), Own layers, Proxies and Fast preview. |

**Right column: working with built rigs**

<p align="center">
  <img src="docs/images/panel-right.png" alt="The right column open: Presets, Edit rig, Render masks, Bake, Testing showing 42 pass and 1 warn, and About" width="900">
</p>

| Section | What it does |
| --- | --- |
| Presets | Save, Load and Delete named presets: build settings, masks, car speed and the rig's own settings. |
| Edit rig | Follows the rig you select. Refresh ground after editing the road, add or remove ground without a rebuild, move it to a new spline, make or pick a new BOTTOM, switch its mode, and offset it sideways, forwards or up. |
| Render masks | V-Ray MultiMatte with one ID for all cars, one per car, or random IDs. |
| Bake | Bake a keyed copy for smooth playback and render farms, or bake every rig to keys for Chaos Vantage (.vrscene). |
| About | Version, and Size to scale the whole panel from 80% to 125%. |

The bottom bar shows the scene's units, frame rate and timeline. Set 24, 25, 30, 50 or 60 fps there; animation keeps its timing in seconds, so cars keep their speeds.

## Rig modes

| Mode | What the car does | Use it for |
| --- | --- | --- |
| Simple | Rides the spline at the BOTTOM height, pitched along it. No ground, steering or bank. | Quick blocking, flat roads. |
| Body | Sits on the ground under one BOTTOM point, tilted to the surface. | Most shots, and cars without four separate wheels. |
| Per wheel | Each tyre finds the ground under it as a round, wide contact, so it rolls up kerbs instead of jumping. | Kerbs, bumps and close-ups. Needs four wheels and ground, or it falls back to Body. |

Edit rig > Mode changes a built rig's mode and keeps its settings and keys.

## Self-test

The panel has a hidden Testing section for checking a build. Click the Visualisation One name at the top left 10 times quickly to show it (10 more hides it). Run self-test works through every feature on a test scene it makes itself, or on your open scene, and writes PASS, WARN or FAIL for each to the log. Your scene is held first and put back afterwards, but save it before you start. Steering, Speed and Log write and open measurements for fault-finding.

## Known limits

- Per wheel with several ground objects costs about 150 to 190 ms a frame per rig. With many cars, use Fast preview or Proxies, or bake.
- Opening or reloading a scene restores that scene's frame rate. If the fps looks wrong, set it again from the bottom bar.
- The panel drives the classic window, which stays open off screen. If the panel stops responding, close it and press SCR again.
- Render masks need V-Ray for the MultiMatte elements. On other renderers the Object IDs are still set.
- Rigs built with an older version keep their old scripts until you press Refresh on them.

## Privacy

Nothing leaves your computer. The tool makes no network calls. It writes a log, `V1_SimpleCarRig.log` in 3ds Max's temp folder, which Log opens. Installing copies the panel, `CarRigUI.py`, to `V1_SimpleCarRig` in your user scripts folder.

## Development

The tool is `CarRig.ms`, which holds the rigs and every action, plus `CarRigUI.py`, the PySide panel that drives it (it reads the tool's state from `pyState` and calls the PART 9 functions). Build the installer into `dist/` with:

```powershell
powershell -File tools/build-mzp.ps1    # dist\V1_SimpleCarRig.mzp
```

`tools/test-scene.ms` builds a test scene at real-world size: a street with a cambered road, a hump, dropped kerbs, a test car named for Detect and two paths. How the parts fit together is in [docs/systems.md](docs/systems.md), the reasons behind them in [docs/design.md](docs/design.md), and every button and setting in [docs/guide.md](docs/guide.md). Changes are in [RELEASE_NOTES.md](RELEASE_NOTES.md).

The screenshots in this README are of the real panel code, rendered outside 3ds Max with a stand-in scene (four cars, two paths, four ground objects), so fonts differ slightly from Windows.

## Licence

Proprietary. Copyright (c) 2026 Visualisation One. All rights reserved; see [LICENSE](LICENSE). Not affiliated with or endorsed by Autodesk. 3ds Max is a trademark of Autodesk, Inc.

## Disclaimer

Copyright (c) 2026 Visualisation One. All rights reserved. No licence is granted to copy, change or share this code unless Visualisation One says so in writing.

This software is provided "as is", without warranty of any kind. To the extent permitted by law, the authors are not liable for any loss or damage from using it, including lost data, lost work or damage to files or projects. Nothing here limits liability that cannot be limited by law, such as for death or personal injury caused by negligence.

Back up your work before using it. You use it at your own risk.
