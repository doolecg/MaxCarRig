-- MaxCarRig: a simple car rig for 3ds Max.
-- The car follows a spline. Simple mode keeps it on the spline; Body mode sits it on
-- ground geometry under one BOTTOM helper; Per wheel mode fits it to four wheel contacts.
-- Front wheels steer towards an aim null further along the spline, and the body banks.
-- Run this file once (Scripting > Run Script, or drop it on a viewport). It opens the
-- tool and adds the "SCR" action under category "V1_Scripts" for toolbars and hotkeys.
--
-- How this file is laid out (search for "PART" to jump between them):
--   PART 1  Tool state: what the dialog has picked so far.
--   PART 2  Rig scripts: controller code kept as text and written into the scene at build time, so a
--           rigged scene plays on a PC without this tool. %NAME% markers are filled in by buildRig.
--   PART 3  The "Car Rig" modifier: the animatable settings and their panels on the rig root.
--   PART 4  Small helpers: logging, bounding boxes, finding wheels, tyres and groups.
--   PART 5  Building and removing a rig (buildRig, removeRig, layers).
--   PART 6  The dialog's controls.
--   PART 7  Rig records and watchers: what each rig was built from, Keep speed, spline and ground edits.
--   PART 8  Button handlers, plus Refresh, cameras and changing a built rig.
--   PART 9  Actions the buttons call, and the bridge the PySide panel (CarRigUI.py) uses: pyState, pySelect.

macroScript V1_SimpleCarRig
category:"V1_Scripts"
toolTip:"V1 - Simple Car Rig"
buttonText:"SCR"
(
	global MaxCarRig_UI, MaxCarRig_Change, MaxCarRig_Traffic, MaxCarRig_Matte, MaxCarRig_Bake, MaxCarRig_Test, MaxCarRig_About, MaxCarRig_Floater, MaxCarRig_Main

	rollout MaxCarRig_UI "Cars" width:540
	(
		-- PART 1. Tool state: what the dialog has picked so far.
		local carNodes = #(), groundList = #(), wheelNodes = #(undefined, undefined, undefined, undefined)
		-- Tyre collision shapes as the user left them (place, Radius, Height per wheel), handed from a rebuild
		-- to buildRig so hand-fitted shapes survive Refresh / Update.
		local tyreEdits = undefined
		local wheelTags = #( \
			#("FRONT_LEFT", "FL", "LEFT_FRONT", "WHEEL_FL", "FRONT_LEFT_WHEEL"), \
			#("FRONT_RIGHT", "FR", "RIGHT_FRONT", "WHEEL_FR", "FRONT_RIGHT_WHEEL"), \
			#("BACK_LEFT", "REAR_LEFT", "RL", "BL", "LEFT_REAR", "LEFT_BACK", "WHEEL_RL", "BACK_LEFT_WHEEL", "REAR_LEFT_WHEEL"), \
			#("BACK_RIGHT", "REAR_RIGHT", "RR", "BR", "RIGHT_REAR", "RIGHT_BACK", "WHEEL_RR", "BACK_RIGHT_WHEEL", "REAR_RIGHT_WHEEL"))
		local pathShape = undefined, bottomNode = undefined
		-- RadioButtons cannot read their labels back, so the log uses these.
		local modeNames = #("Simple", "Body", "Per wheel"), groundNames = #("Include list", "Exclude list")

		-- PART 2. Rig scripts. The controller scripts below live in the scene file, so a rigged scene keeps
		-- working on a PC without this tool. Inside them, F is the frame, sp the spline and rigCA the
		-- Car Rig modifier's settings.

		-- Spline lookup functions shared by the rig scripts (pasted in when the tool opens).
		local splineFns = @"-- Spline lookups from a table: the spline is sampled once into points with running lengths and kept in
	-- a global. lengthInterp re-measures the whole spline on every call (about 100 ms on a long road), and
	-- the rig asked several times a frame. The table is rebuilt when the spline moves, its knot count changes,
	-- or its shape changes: a sum of its knots and handles is re-checked at most every 0.2 seconds.
	-- One table per spline and Path smoothing value, so several cars on one spline with different smoothing
	-- each keep their own instead of throwing each other's away on every frame.
	global MaxCarRig_splines5
	-- Path smoothing: each rig script sets this from its rig before any spline lookup (scripts run one at a
	-- time), so every part of the rig drives the same smoothed path.
	global MaxCarRig_sm
	-- How far either way path smoothing averages the spline, in scene units (15 m at 100%).
	fn smoothOf ca = try (ca.pathSmooth / 100.0 * 15.0 * ca.metre) catch (0.0)
	-- A fingerprint of the spline's shape (sum of knots and handles), to spot edits cheaply.
	fn splinePrint sp =
	(
		local fp = [0,0,0], i
		try (for i = 1 to numKnots sp 1 do fp += (getKnotPoint sp 1 i) + 0.5 * (getInVec sp 1 i) + 0.25 * (getOutVec sp 1 i)) catch ()
		fp
	)
	-- Returns the sampled spline: #(points, running lengths, total length, directions, turn so far).
	fn splineTable sp =
	(
		local tab, key1, key2, e, pts, lens, tans, ns, i, j, total, steps = 24, fp, turns, a, b, sm, raw, rl, w, ws, acc, h
		if MaxCarRig_splines5 == undefined do MaxCarRig_splines5 = #()
		sm = if MaxCarRig_sm == undefined then 0.0 else MaxCarRig_sm
		key1 = (sp.transform as string) + (sm as string)
		key2 = numKnots sp 1
		for i = MaxCarRig_splines5.count to 1 by -1 do
		(
			e = MaxCarRig_splines5[i]
			if not isValidNode e[1] then deleteItem MaxCarRig_splines5 i
			else if e[1] == sp and e[7] == sm do
			(
				if e[2] == key1 and e[3] == key2 then
				(
					if abs (timeStamp() - e[5]) < 200 then tab = e[4]
					else
					(
						fp = splinePrint sp
						if distance fp e[6] < 0.0001 then (e[5] = timeStamp(); tab = e[4])
						else deleteItem MaxCarRig_splines5 i
					)
				)
				else deleteItem MaxCarRig_splines5 i
			)
		)
		if tab == undefined do
		(
			pts = #()
			ns = numSegments sp 1
			for i = 1 to ns do
				for j = (if i == 1 then 0 else 1) to steps do
					append pts (in coordsys world interpBezier3D sp 1 i ((j as float) / steps))
			-- Path smoothing: every point becomes a weighted average of the spline around it, up to sm either
			-- way along the spline (less near the ends, so the start and end stay put). Bends get rounder and
			-- the car cuts them a little, like a driver taking a smoother line; 0 follows the spline exactly.
			if sm > 0.0 do
			(
				raw = pts
				rl = #(0.0)
				for i = 2 to raw.count do append rl (rl[i - 1] + distance raw[i] raw[i - 1])
				pts = for i = 1 to raw.count collect
				(
					h = amin sm (amin rl[i] (rl[raw.count] - rl[i]))
					if h <= 0.0 then raw[i]
					else
					(
						acc = [0, 0, 0]
						ws = 0.0
						for j = 1 to raw.count where (abs (rl[j] - rl[i])) < h do
						(
							w = 1.0 - (abs (rl[j] - rl[i])) / h
							acc += raw[j] * w
							ws += w
						)
						acc / ws
					)
				)
			)
			lens = #(0.0)
			total = 0.0
			for i = 2 to pts.count do
			(
				total += distance pts[i] pts[i - 1]
				append lens total
			)
			-- A smooth direction at every point (from its two neighbours), blended between points,
			-- so the car turns smoothly instead of snapping at each sample.
			tans = for i = 1 to pts.count collect normalize (pts[amin pts.count (i + 1)] - pts[amax 1 (i - 1)])
			-- How far the road has turned (radians, left positive) from its start to every point.
			turns = #(0.0)
			for i = 2 to pts.count do
			(
				a = [tans[i - 1].x, tans[i - 1].y, 0.0]
				b = [tans[i].x, tans[i].y, 0.0]
				append turns (turns[i - 1] + (if (length a) < 0.0001 or (length b) < 0.0001 then 0.0 else (atan2 ((cross a b).z) (dot a b)) * pi / 180.0))
			)
			tab = #(pts, lens, amax 0.001 total, tans, turns)
			append MaxCarRig_splines5 #(sp, key1, key2, tab, timeStamp(), splinePrint sp, sm)
		)
		tab
	)
	-- Ease in / out: the car speeds up from rest over the first part of the run and slows to rest over the
	-- last (a and b are those parts as shares of the run). Speed rises and falls in a straight line, so the
	-- car brakes evenly into the stop; the middle runs a little faster so start and finish stay on the keys.
	fn rampQ q a b =
	(
		local k, v, r
		if q <= 0.0 or q >= 1.0 then q
		else
		(
			a = amax 0.0 a
			b = amax 0.0 b
			if a + b > 1.0 do
			(
				k = 1.0 / (a + b)
				a = a * k
				b = b * k
			)
			v = 1.0 / (1.0 - a / 2.0 - b / 2.0)
			r = if q < a then v * q * q / (2.0 * a) else if q <= 1.0 - b then v * (a / 2.0 + (q - a)) else 1.0 - v * (1.0 - q) * (1.0 - q) / (2.0 * b)
			r
		)
	)
	-- Length of the run in frames: from the first to the last Progress key.
	fn progFrames ca =
	(
		local c, n
		c = try (getPropertyController ca #progress) catch (undefined)
		n = if c == undefined then 0 else c.keys.count
		if n >= 2 then (c.keys[n].time - c.keys[1].time).frame else (animationRange.end - animationRange.start).frame
	)
	-- Corner speed. With Slow on corners on, the car is driven by a simple speed planner instead of by the
	-- Progress keys directly: it pulls away from rest (Start frames), cruises at the top speed of the Progress
	-- keys, never goes faster than each bend allows, brakes for bends at Braking g, and stops at the end of the
	-- spline (Stop frames). Corner speed is the limit for a bend of Tight radius; gentler bends allow more
	-- (the same sideways grip). If the car is already slow enough for a bend it keeps its speed.
	-- The plan (distance travelled at each frame) is built once per setting and kept in a global, one per rig:
	-- a rig's new plan replaces its old one, so any number of cars keep theirs (a shared list of 8 made a
	-- ninth car rebuild every plan on every frame).
	global MaxCarRig_plans2
	-- The Progress setting at frame f, as 0..1.
	fn progAt ca f =
	(
		local c = try (getPropertyController ca #progress) catch (undefined)
		if c == undefined then ca.progress / 100.0 else (at time (f as time) c.value) / 100.0
	)
	-- Returns the corner speed plan for this spline and these settings, built on first use.
	fn planTable sp ca =
	(
		local tab, c, key, e, plan, i, n, pts, lens, tans, kap, cap, a, b, d, len, t0, t1, f, s, v, vCruise
		local qPrev, q, aAcc, aStop, aLat, aBrake, vC, lo, hi, mid, capS, pos, guard, bumps, vb, sb, j, capW, w, sEnd
		tab = splineTable sp
		c = try (getPropertyController ca #progress) catch (undefined)
		key = (if c == undefined then #() else (for k in c.keys collect #(k.time, k.value))) as string
		key += (#(tab[3], tab[1].count, ca.easeOn, ca.easeStart, ca.easeStop, ca.cornerSpeed, ca.speedUnit, ca.cornerRadius, ca.brakeG, ca.reverse, frameRate, ca.metre, ca.cornerSlow)) as string
		bumps = try (if ca.kerbSlow then #(ca.bumpU as array, ca.bumpH as array) else #(#(), #())) catch (#(#(), #()))
		key += bumps as string
		if MaxCarRig_plans2 == undefined do MaxCarRig_plans2 = #()
		for e in MaxCarRig_plans2 where e[1] == sp and e[2] == key do plan = e[3]
		if plan == undefined do
		(
			pts = tab[1]
			lens = tab[2]
			tans = tab[4]
			n = pts.count
			len = tab[3]
			-- how sharp the bend is at every sample, in 1 / scene units
			kap = #()
			for i = 1 to n do
			(
				a = tans[amax 1 (i - 1)] * [1, 1, 0]
				b = tans[amin n (i + 1)] * [1, 1, 0]
				d = lens[amin n (i + 1)] - lens[amax 1 (i - 1)]
				append kap (if d < 0.0001 or (length a) < 0.0001 or (length b) < 0.0001 then 0.0 else (acos (amax (-1.0) (amin 1.0 (dot (normalize a) (normalize b))))) * pi / 180.0 / d)
			)
			-- speeds in scene units per frame
			vC = (if ca.speedUnit == 2 then ca.cornerSpeed / 2.23694 else if ca.speedUnit == 3 then ca.cornerSpeed else ca.cornerSpeed / 3.6) * ca.metre / frameRate
			aLat = vC * vC / (amax 0.001 ca.cornerRadius)
			aBrake = ca.brakeG * 9.81 * ca.metre / (frameRate * frameRate)
			cap = for i = 1 to n collect (if not ca.cornerSlow or kap[i] < 0.0000001 then 1e12 else sqrt (aLat / kap[i]))
			-- Kerbs and bumps: the car crosses each one slowly, the taller the slower (about 8 km/h for a
			-- 125 mm kerb, 10 km/h for a road hump, 18 km/h for a dropped kerb), from 3 m before to 3 m after
			-- so both axles are over it at that speed.
			for j = 1 to bumps[1].count do
			(
				vb = 2.5 * (sqrt (0.1 / (amax 0.005 (bumps[2][j] / ca.metre)))) * ca.metre / frameRate
				sb = bumps[1][j] * len
				for i = 1 to n where (abs (lens[i] - sb)) <= 3.0 * ca.metre do cap[i] = amin cap[i] vb
			)
			-- A driver does not speed up for a moment in the middle of a bend: each point takes the lowest limit
			-- within 5 m either side. The bend measured from the samples dips where two spline sections meet,
			-- and the car used to speed up there and brake back.
			capW = for i = 1 to n collect
			(
				w = cap[i]
				for j = 1 to n where (abs (lens[j] - lens[i])) <= 5.0 * ca.metre do w = amin w cap[j]
				w
			)
			cap = capW
			-- brake before bends: a bend's limit reaches back along the road at Braking g
			for i = n - 1 to 1 by -1 do cap[i] = amin cap[i] (sqrt (cap[i + 1] * cap[i + 1] + 2.0 * aBrake * (lens[i + 1] - lens[i])))
			-- run timing from the Progress keys
			t0 = if c != undefined and c.keys.count >= 1 then c.keys[1].time.frame else animationRange.start.frame
			t1 = if c != undefined and c.keys.count >= 2 then c.keys[c.keys.count].time.frame else animationRange.end.frame
			vCruise = 0.0
			qPrev = progAt ca t0
			for f = t0 + 1 to t1 do
			(
				q = progAt ca f
				vCruise = amax vCruise ((q - qPrev) * len)
				qPrev = q
			)
			vCruise = amax 0.001 vCruise
			aAcc = if ca.easeOn and ca.easeStart > 0.0 then vCruise / ca.easeStart else 1e12
			-- Pull away from a kerb or bend gently (0.3 g at most), not in one frame.
			aAcc = amin aAcc (0.3 * 9.81 * ca.metre / (frameRate * frameRate))
			aStop = if ca.easeOn and ca.easeStop > 0.0 then vCruise / ca.easeStop else 1e12
			plan = #(t0, #(0.0))
			s = 0.0
			v = 0.0
			guard = 0
			-- A run set to stop part way (its last Progress key under 100%) plans to that point, not the spline's end.
			sEnd = if c != undefined and c.keys.count >= 2 then len * (amax 0.0 (amin 1.0 (c.keys[c.keys.count].value / 100.0))) else len
			while s < sEnd and guard < 200000 do
			(
				-- the limit for the bend where the car is now (reverse drives the spline from its far end)
				pos = if ca.reverse then len - s else s
				lo = 1
				hi = n
				while hi - lo > 1 do
				(
					mid = (lo + hi) / 2
					if lens[mid] <= pos then lo = mid else hi = mid
				)
				capS = amin cap[lo] cap[hi]
				v = amin (amin (v + aAcc) vCruise) (amin capS (sqrt (2.0 * aStop * (amax 0.0 (sEnd - s)))))
				v = amax v (0.0005 * vCruise)
				s = amin sEnd (s + v)
				append plan[2] s
				guard += 1
			)
			for i = MaxCarRig_plans2.count to 1 by -1 where MaxCarRig_plans2[i][4] == ca or not isValidNode MaxCarRig_plans2[i][1] do deleteItem MaxCarRig_plans2 i
			append MaxCarRig_plans2 #(sp, key, plan, ca)
		)
		plan
	)
	-- Travelled fraction (0 to 1) at frame f, with ease in / out, and the corner speed planner when on.
	-- Forward offset moves the car along the spline by a fixed distance (keyable), so every part of the rig
	-- (body, steering, aim, wheel spin) shifts together.
	fn travelAt sp f ca =
	(
		local q, total, plan, k, i, a, fwdShift, c, q0, q1
		fwdShift = try (ca.offFwd / (splineTable sp)[3]) catch (0.0)
		fwdShift + (if ca.cornerSlow or (try (ca.kerbSlow and ca.bumpU.count > 0) catch (false)) then
		(
			plan = planTable sp ca
			k = f - plan[1]
			if k <= 0 then 0.0
			else
			(
				i = (floor k) as integer
				a = k - i
				if i + 2 > plan[2].count then plan[2][plan[2].count] / (splineTable sp)[3] else (plan[2][i + 1] * (1.0 - a) + plan[2][i + 2] * a) / (splineTable sp)[3]
			)
		)
		else
		(
			q = progAt ca f
			total = progFrames ca
			-- The ease works on the run between the first and last Progress keys, so a run that stops part way
			-- along the spline slows to a stop there too.
			if ca.easeOn and total > 0.0 do
			(
				c = try (getPropertyController ca #progress) catch (undefined)
				q0 = if c != undefined and c.keys.count >= 2 then c.keys[1].value / 100.0 else 0.0
				q1 = if c != undefined and c.keys.count >= 2 then c.keys[c.keys.count].value / 100.0 else 1.0
				if q1 - q0 > 0.000001 do q = q0 + (q1 - q0) * (rampQ ((q - q0) / (q1 - q0)) (ca.easeStart / total) (ca.easeStop / total))
			)
			q
		))
	)
	-- Side offset (keyable): how far left of the spline the car drives, left of its direction of travel.
	fn sideOf ca = try (ca.offSide) catch (0.0)
	fn leftOf d = normalize (cross [0,0,1] [d.x, d.y, 0.0])
	-- Point and direction at share f (0..1) along the spline's length.
	fn splineAt sp f =
	(
		local tab, pts, lens, target, lo, hi, mid, a
		tab = splineTable sp
		pts = tab[1]
		lens = tab[2]
		target = f * tab[3]
		lo = 1
		hi = pts.count
		while hi - lo > 1 do
		(
			mid = (lo + hi) / 2
			if lens[mid] <= target then lo = mid else hi = mid
		)
		a = if lens[hi] > lens[lo] then (target - lens[lo]) / (lens[hi] - lens[lo]) else 0.0
		#(pts[lo] + (pts[hi] - pts[lo]) * a, normalize (tab[4][lo] * (1.0 - a) + tab[4][hi] * a))
	)
	-- How far the road has turned (radians, left positive) from its start to fraction f.
	fn turnAt sp f =
	(
		local tab, lens, target, lo, hi, mid, a
		tab = splineTable sp
		lens = tab[2]
		target = f * tab[3]
		lo = 1
		hi = lens.count
		while hi - lo > 1 do
		(
			mid = (lo + hi) / 2
			if lens[mid] <= target then lo = mid else hi = mid
		)
		a = if lens[hi] > lens[lo] then (target - lens[lo]) / (lens[hi] - lens[lo]) else 0.0
		tab[5][lo] * (1.0 - a) + tab[5][hi] * a
	)"

		-- Ground ray functions shared by the rig root and the suspension scripts (pasted in at build).
		local rayFns = @"-- Ray tests use a voxel grid per ground object (RayMeshGridIntersect), built once and kept
	-- in a global; plain intersectRay tests every face on every frame and makes playback lag.
	-- A grid is rebuilt when its object moves or its face count changes.
	global MaxCarRig_grids2, MaxCarRig_rayMemo, MaxCarRig_rayMemoN
	-- The ray grid entry for ground object g, built on first use: #(g, transform, face count, grid, last
	-- checked, box min, box max). Whether g moved or changed is checked at most once a second: reading its
	-- transform, face count and box on every ray was most of the playback time.
	fn gridFor g =
	(
		local e, rm, i, now = timeStamp()
		if MaxCarRig_grids2 == undefined do MaxCarRig_grids2 = #()
		for i = MaxCarRig_grids2.count to 1 by -1 where not isValidNode MaxCarRig_grids2[i][1] do deleteItem MaxCarRig_grids2 i
		for i = MaxCarRig_grids2.count to 1 by -1 where e == undefined and MaxCarRig_grids2[i][1] == g do
		(
			e = MaxCarRig_grids2[i]
			if now < e[5] or now - e[5] > 1000 do
			(
				e[5] = now
				if e[2] != (g.transform as string) or e[3] != (getPolygonCount g)[1] do
				(
					deleteItem MaxCarRig_grids2 i
					e = undefined
					MaxCarRig_rayMemo = undefined
				)
			)
		)
		if e == undefined do
		(
			rm = RayMeshGridIntersect()
			rm.Initialize 40
			rm.addNode g
			rm.buildGrid()
			e = #(g, g.transform as string, (getPolygonCount g)[1], rm, now, g.min, g.max)
			append MaxCarRig_grids2 e
		)
		e
	)
	-- False for ground that hangs under a rig (another car's body or wheels). Its place depends on that rig, so
	-- reading it here made two cars that use each other as ground loop until Max's call stack overflowed.
	-- Only parents and user properties are read, which never runs another controller.
	fn freeGround g =
	(
		local ok = isValidNode g, p
		if ok do p = g.parent
		while ok and p != undefined do
		(
			if getUserProp p (#MaxCarRig as string) == true or getUserProp p (#MaxCarRig_helper as string) == true do ok = false
			p = p.parent
		)
		ok
	)
	-- The highest ground hit straight below point p (rays start rayUp above it), or undefined.
	-- Each answer is remembered by where the ray starts (to half a percent of rayUp) and which grounds it
	-- tests: the body, suspension and spin scripts, and the next frames, cast the same rays again.
	fn castDown grounds p rayUp =
	(
		local best = undefined, o, e, rm, n, i, d, tries, lift, q, key, kept
		q = amax 0.001 (rayUp * 0.005)
		key = ((floor (p.x / q)) as integer) as string + (#x as string) + ((floor (p.y / q)) as integer) as string + (#y as string) + \
			((floor (p.z / (q * 50.0))) as integer) as string + (#r as string) + (rayUp as string)
		for g in grounds where isValidNode g do key += (#g as string) + (g.inode.handle as string)
		if MaxCarRig_rayMemo == undefined or MaxCarRig_rayMemoN == undefined or MaxCarRig_rayMemoN > 200000 do
		(
			MaxCarRig_rayMemo = Dictionary #string
			MaxCarRig_rayMemoN = 0
		)
		if HasDictValue MaxCarRig_rayMemo key do kept = GetDictValue MaxCarRig_rayMemo key
		if kept != undefined then kept[1]
		else
		(
			-- If nothing is hit (the spline dips under the road there), try again from 100 times higher.
			for tries = 1 to 2 while best == undefined do
			(
				lift = if tries == 1 then rayUp else (amax 1.0 rayUp) * 100.0
				o = p + [0, 0, lift]
				for g in grounds where isValidNode g do
				(
					e = gridFor g
					if p.x >= e[6].x and p.x <= e[7].x and p.y >= e[6].y and p.y <= e[7].y do
					(
						rm = e[4]
						-- Both sides of every face count: imported or built ground often has faces pointing down, and
						-- one-sided rays went straight through it. The closest hit from above is still the top surface.
						n = rm.intersectRay o [0,0,-1] true
						if n > 0 do
						(
							i = rm.getClosestHit()
							d = rm.getHitDist i
							if best == undefined or (o.z - d) > best.pos.z do best = ray (o - [0,0,d]) (rm.getHitNormal i)
						)
					)
				)
			)
			PutDictValue MaxCarRig_rayMemo key #(best)
			MaxCarRig_rayMemoN += 1
			best
		)
	)
	-- A tyre is round and has width, so it meets a kerb or bump before its centre is over it and rolls up the
	-- edge instead of sinking into it. Ground is sampled along both tyre edges at points fixed in the world (a
	-- grid along the direction of travel, half a radius apart), so the lift grows smoothly as the tyre moves
	-- instead of jumping when one ray crosses an edge. Returns the contact as a ray (point lifted to where
	-- the tyre rests, ground normal under the centre), or undefined if there is no ground.
	fn tyreDown grounds p fwd r hw rayUp steps soft =
	(
		local mid, fh, side, re, st, u, k0, k1, k, x, q, h, best = undefined, lines, ln, xs, zs, i, xa, xb, za, zb, m, xm, cand, c, z
		mid = castDown grounds p rayUp
		if r <= 0.0 or (length [fwd.x, fwd.y, 0.0]) < 0.0001 then mid
		else
		(
			fh = normalize [fwd.x, fwd.y, 0.0]
			side = [-fh.y, fh.x, 0.0]
			-- Lift smoothing makes the shape that meets the ground a larger, softer circle (like a tyre that
			-- gives a little), so the wheel starts to rise earlier and climbs more gently. Flat ground is unchanged.
			re = r * (1.0 + (amax 0.0 soft))
			st = 2.0 * re / (amax 2 steps)
			u = dot p fh
			k0 = (floor ((u - re) / st)) as integer
			k1 = (ceil ((u + re) / st)) as integer
			lines = if hw > 0.0 then #(-hw, hw) else #(0.0)
			-- The ground between two samples is taken as a straight slope, and the circle is rolled over those
			-- slopes: the highest the tyre must sit on each slope is found exactly (where the slope touches the
			-- circle), so the lift changes smoothly as the tyre moves instead of stepping from sample to sample.
			for ln in lines do
			(
				xs = #()
				zs = #()
				for k = k0 to k1 do
				(
					x = k * st - u
					h = castDown grounds (p + fh * x + side * ln) rayUp
					append xs x
					append zs (if h == undefined then undefined else h.pos.z)
				)
				for i = 1 to xs.count - 1 where zs[i] != undefined and zs[i + 1] != undefined do
				(
					m = (zs[i + 1] - zs[i]) / (xs[i + 1] - xs[i])
					xa = amax (-re) xs[i]
					xb = amin re xs[i + 1]
					if xa < xb do
					(
						xm = m * re / (sqrt (1.0 + m * m))
						cand = #(xa, xb)
						if xm > xa and xm < xb do append cand xm
						for c in cand do
						(
							z = zs[i] + m * (c - xs[i]) - (re - sqrt (amax 0.0 (re * re - c * c)))
							if best == undefined or z > best do best = z
						)
					)
				)
			)
			if best == undefined then mid else ray [p.x, p.y, best] (if mid != undefined then mid.dir else [0, 0, 1])
		)
	)"

		-- Rig root (Transform Script). Mode 1 = simple, 2 = body, 3 = per wheel.
		-- sp is the spline; progress and rayUp come from the Car Rig modifier.
		local rootScript = @"(
	local mode = %MODE%
	local grounds = #(%GROUNDS%)
	local wb = %WB%, rearD = %REAR%, dS, len
	local offs = #(%OFFSETS%)
	local tyres = #(%TYRES%)
	-- All locals up front: Max throws a Bad free thunk error for locals declared in a nested block and read in a loop.
	local u, p, fwd, y, h, up, guess, hits, w, x, tm, mid, offMid, sa, missed, nh, zs, i, res
	%RAYFNS%
	%SPLINEFNS%
	grounds = for gr in grounds where freeGround gr collect gr
	MaxCarRig_sm = smoothOf rigCA
	fn frameFrom x z pos =
	(
		local y = normalize (cross z x)
		matrix3 (cross y z) y z pos
	)
	fn wrapU sp x = if isClosed sp 1 then (mod ((mod x 1.0) + 1.0) 1.0) else (amax 0.0 (amin 1.0 x))
	u = travelAt sp F rigCA
	if rigCA.reverse do u = 1.0 - u
	u = if isClosed sp 1 then (mod ((mod u 1.0) + 1.0) 1.0) else (amax 0.0 (amin 1.0 u))
	sa = splineAt sp u
	p = sa[1]
	fwd = sa[2]
	if rigCA.reverse do fwd = -fwd
	p += (leftOf fwd) * (sideOf rigCA)
	-- Grip: a real car's rear wheels roll along their line and never slide sideways, so the rear axle sits
	-- on the spline and the car points along the spline there. The front swings slightly wide in a bend and
	-- the front wheels steer to match (see the steering script), as on the road. Rigs without rear wheels keep
	-- the car centred on the spline.
	if wb > 0.0 do
	(
		dS = if rigCA.reverse then -1.0 else 1.0
		len = (splineTable sp)[3]
		sa = splineAt sp (wrapU sp (u - dS * rearD / len))
		fwd = dS * sa[2]
		p = sa[1] + (leftOf fwd) * (sideOf rigCA) + fwd * rearD
	)
	-- Height offset (keyable) lifts or drops the whole car along its up axis; the wheels move with it (the
	-- suspension measures the ground as if it were not lifted).
	res = case mode of
	(
		1:
		(
			y = normalize (cross [0,0,1] fwd)
			matrix3 fwd y (cross fwd y) p
		)
		2:
		(
			h = tyreDown grounds p fwd rigCA.wheelR 0.0 rayUp (rigCA.tyreSteps / 2) rigCA.liftSmooth
			if h == undefined then frameFrom fwd [0,0,1] p
			else
			(
				up = normalize h.dir
				if up.z < 0 do up = -up
				frameFrom fwd up h.pos
			)
		)
		default:
		(
			guess = frameFrom (normalize [fwd.x, fwd.y, 0]) [0,0,1] p
			hits = #()
			missed = #()
			for i = 1 to offs.count do
			(
				w = offs[i] * guess
				h = tyreDown grounds w fwd tyres[i].radius 0.0 rayUp (rigCA.tyreSteps / 2) rigCA.liftSmooth
				append hits (if h == undefined then w else h.pos)
				append missed (h == undefined)
			)
			-- A wheel over a gap (no ground under it) takes the average height of the wheels that did find
			-- ground, so the car stays level instead of tipping towards the spline height.
			nh = 0
			zs = 0.0
			for i = 1 to hits.count where not missed[i] do (zs += hits[i].z; nh += 1)
			if nh > 0 do for i = 1 to hits.count where missed[i] do hits[i] = [hits[i].x, hits[i].y, zs / nh]
			-- Wheel order is FL, FR, RL, RR: front minus rear is forward, left minus right is left.
			x = (hits[1] + hits[2]) - (hits[3] + hits[4])
			y = (hits[1] + hits[3]) - (hits[2] + hits[4])
			tm = frameFrom (normalize x) (normalize (cross x y)) [0,0,0]
			mid = (hits[1] + hits[2] + hits[3] + hits[4]) / 4
			offMid = (offs[1] + offs[2] + offs[3] + offs[4]) / 4
			tm.row4 = mid - offMid * tm
			tm
		)
	)
	res.row4 += (normalize res.row3) * (try (rigCA.offZ) catch (0.0))
	res
)"

		-- Aim null (Position Script): Look ahead units further along the spline than the car.
		local aimScript = @"(
	%SPLINEFNS%
	MaxCarRig_sm = smoothOf rigCA
	local len = (splineTable sp)[3]
	local a = if len < 0.001 then 0.0 else ahead / len
	local u = travelAt sp F rigCA
	u = if rigCA.reverse then 1.0 - u - a else u + a
	u = if isClosed sp 1 then (mod ((mod u 1.0) + 1.0) 1.0) else (amax 0.0 (amin 1.0 u))
	local sa = splineAt sp u
	sa[1] + (leftOf (if rigCA.reverse then -sa[2] else sa[2])) * (sideOf rigCA)
)"

		-- Steering (Rotation Script). One instance drives both front wheels, so they always turn together.
		-- The angle comes only from the spline: the travel direction at the car versus the line from the
		-- front axle to the look-ahead point. No rig, world or car-front axes are involved, so it cannot
		-- be thrown off by which way the car or its pivots face. Positive = turn left, about the car up axis.
		local steerScript = @"(
	local len, u, s, uf, ua, t, v, ang, k, ur, rad, dn, kap
	local wb = %WB%, rearD = %REAR%, side = %SIDE%
	%SPLINEFNS%
	MaxCarRig_sm = smoothOf rigCA
	fn wrapU sp x = if isClosed sp 1 then (mod ((mod x 1.0) + 1.0) 1.0) else (amax 0.0 (amin 1.0 x))
	len = (splineTable sp)[3]
	s = if rigCA.reverse then -1.0 else 1.0
	u = travelAt sp F rigCA
	if rigCA.reverse do u = 1.0 - u
	if wb > 0.0 then
	(
		-- The rear axle follows the spline (as the rig root does), so the car turns about a point on the rear
		-- axle line at the bend's radius there. Each front wheel points at right angles to the line from that
		-- point, so it rolls without sliding, and the inner wheel turns a little more (Ackermann). side is this
		-- wheel's offset to the left of the centre line; how sharp the bend is comes from the road's turn
		-- over 1.5 m either side of the rear axle (shorter read the dips where spline sections meet).
		ur = wrapU sp (u - s * rearD / len)
		k = 1.5 * rigCA.metre / len
		kap = ((turnAt sp (wrapU sp (ur + s * k))) - (turnAt sp (wrapU sp (ur - s * k)))) / (2.0 * k * len)
		ang = 0.0
		if (abs kap) > 0.0000001 do
		(
			rad = 1.0 / kap
			dn = rad - side - (sideOf rigCA)
			ang = if (abs dn) < 0.001 then (if kap > 0.0 then 90.0 else -90.0) else atan (wb / dn)
			if ang * kap < 0.0 do ang = if kap > 0.0 then 90.0 else -90.0
		)
	)
	else
	(
		uf = wrapU sp (u + s * %FRONTDIST% / len)
		ua = wrapU sp (u + s * ahead / len)
		t = s * (splineAt sp (wrapU sp u))[2]
		v = (splineAt sp ua)[1] - (splineAt sp uf)[1]
		t.z = 0.0
		v.z = 0.0
		ang = if (length v) < 0.001 or (length t) < 0.001 then 0.0 else atan2 ((cross t v).z) (dot t v)
	)
	(eulerAngles 0 0 (amax (-steerMax) (amin steerMax ang))) as quat
)"

		-- Body (Transform Script, parent-relative). Bank and dive/squat come from smooth sources, not the rig's
		-- own position (its ground fit is bumpy, and measuring acceleration from it doubled the bumps):
		--   cornering = speed (from the Progress keys) squared x how sharp the bend is (from the spline);
		--   starting and stopping = the change of speed (from the Progress keys).
		-- Each is averaged over a window of frames before and after (Bank ease, Stop/start ease), so the body
		-- eases into and out of a lean. Sharper turns, faster cornering and harder stops lean more.
		-- With Realistic body motion on, the body also follows the ground's rise, pitch and roll late (Body lag).
		local bankScript = @"(
	%SPLINEFNS%
	MaxCarRig_sm = smoothOf rigCA
	local rest = %REST%
	local metre = %METRE%
	local dh = 0.0, dp = 0.0, dr = 0.0, n, i, k, j, w, wsum, tk, uk, pk, hh, pp, rr, h0, p0, r0, out
	local len, dirS, toG, sigB, sigP, sigS, nB, nP, nS, nMax, prog = #(), idx, d0, d1, d2, v, q, ua, ub, ta, tb, kap, lon, lat
	local sumB = 0.0, sumP = 0.0, sumS = 0.0, wbs = 0.0, wps = 0.0, wss = 0.0, ax = 0.0, ay = 0.0, delta, mats = #(), realistic, roll, pitch
	local hs = #(), ps = #(), rs = #(), wn, wd, zeta, e, st, fade, half, c, ts, tf
	fn wrapU sp x = if isClosed sp 1 then (mod ((mod x 1.0) + 1.0) 1.0) else (amax 0.0 (amin 1.0 x))
	len = (splineTable sp)[3]
	dirS = if rigCA.reverse then -1.0 else 1.0
	toG = frameRate * frameRate / (metre * 9.81)
	sigB = amax 0.5 (rigCA.bankTime / 2.0)
	sigP = amax 0.5 (rigCA.pitchTime / 2.0)
	sigS = amax 0.5 (rigCA.startTime / 2.0)
	nB = (amin 30 (ceil (2.0 * sigB))) as integer
	nP = (amin 30 (ceil (2.0 * sigP))) as integer
	nS = (amin 30 (ceil (2.0 * sigS))) as integer
	nMax = amax nB (amax nP nS)
	-- prog[k + nMax + 2] is the travelled fraction at frame F + k
	for k = -(nMax + 1) to nMax + 1 do append prog (travelAt sp (F + k) rigCA)
	-- bends are measured over 1 m either side
	delta = metre / len
	for k = -nMax to nMax do
	(
		idx = k + nMax + 2
		d0 = prog[idx - 1] * len
		d1 = prog[idx] * len
		d2 = prog[idx + 1] * len
		lon = (d2 - 2.0 * d1 + d0) * toG
		-- Braking is eased over Stop ease, speeding up over Start ease.
		if (abs k) <= nP do
		(
			w = exp (-((k * k) / (sigP * sigP)))
			sumP += w * lon
			wps += w
		)
		if (abs k) <= nS do
		(
			w = exp (-((k * k) / (sigS * sigS)))
			sumS += w * lon
			wss += w
		)
		if (abs k) <= nB do
		(
			v = (d2 - d0) / 2.0
			q = prog[idx]
			ua = wrapU sp (if rigCA.reverse then 1.0 - (q + delta) else q + delta)
			ub = wrapU sp (if rigCA.reverse then 1.0 - (q - delta) else q - delta)
			ta = dirS * (splineAt sp ua)[2]
			tb = dirS * (splineAt sp ub)[2]
			ta.z = 0.0
			tb.z = 0.0
			kap = if (length ta) < 0.001 or (length tb) < 0.001 then 0.0 else (atan2 ((cross tb ta).z) (dot tb ta)) * pi / 180.0 / (2.0 * metre)
			lat = v * v * kap * toG
			w = exp (-((k * k) / (sigB * sigB)))
			sumB += w * lat
			wbs += w
		)
	)
	ax = (amax 0.0 (sumS / wss)) + (amin 0.0 (sumP / wps))
	ay = sumB / wbs
	realistic = rigCA.realistic and rigCA.bodyLag > 0.0 and rigCA.bodyFollow > 0.0
	if realistic do
	(
		-- The body rides on a damped spring: when the ground under the rig steps (a kerb, a bump) the body
		-- catches up a little late, goes slightly past and settles, without wobbling on. Each past frame's change
		-- in height, pitch and roll is weighed by how far a spring would still be from it now (step response
		-- minus 1). Damping 0.6 gives about a tenth of overshoot and one soft bounce. Body lag sets the
		-- spring's speed: about 2 pi x Body lag frames per bounce. The oldest frames fade out of the window
		-- so a change leaving it never pops.
		zeta = 0.6
		wn = 1.0 / rigCA.bodyLag
		wd = wn * sqrt (1.0 - zeta * zeta)
		n = (amin 20 (ceil (rigCA.bodyLag * 8.0))) as integer
		half = n / 2.0
		-- Every other earlier frame is enough for a smooth spring and halves the cost (each needs the rig's
		-- ground fit again). They are the even frames, fixed in time, so a kerb is not seen on alternate frames
		-- (sampling at fixed steps back from F made the body move in two-frame stairs).
		ts = #(F)
		for tf = 2.0 * ((ceil (F / 2.0)) - 1.0) to F - n - 2 by -2 do append ts tf
		for i = 1 to ts.count do
		(
			tk = ts[i] as time
			j = at time tk rig.transform
			uk = travelAt sp ts[i] rigCA
			if rigCA.reverse do uk = 1.0 - uk
			pk = (splineAt sp (wrapU sp uk))[1]
			append hs (j.row4.z - pk.z)
			append ps (asin (amax (-1.0) (amin 1.0 (normalize j.row1).z)))
			append rs (asin (amax (-1.0) (amin 1.0 (normalize j.row2).z)))
		)
		for k = 1 to hs.count - 1 do
		(
			-- the change between two samples happened around the middle of the pair, i frames ago
			i = F - (ts[k] + ts[k + 1]) / 2.0
			e = exp (-zeta * wn * i)
			st = 1.0 - e * ((cos (wd * i * 180.0 / pi)) + zeta / (sqrt (1.0 - zeta * zeta)) * (sin (wd * i * 180.0 / pi)))
			fade = if i <= half then 1.0 else 0.5 + 0.5 * (cos (180.0 * (amin 1.0 ((i - half) / (n + 2 - half)))))
			c = (st - 1.0) * fade
			dh += c * (hs[k] - hs[k + 1])
			dp += c * (ps[k] - ps[k + 1])
			dr += c * (rs[k] - rs[k + 1])
		)
		dh *= rigCA.bodyFollow
		-- The springs bottom out: the body can lag below the wheels only as far as the suspension travel.
		dh = amax dh (-rigCA.travel)
		dp *= rigCA.bodyFollow
		dr *= rigCA.bodyFollow
	)
	-- Turning left pulls the car left (ay above 0): the body leans right, left side up = positive roll.
	-- Speeding up (ax above 0) lifts the nose; braking dips it. Capped so nothing can flip the car.
	-- Soft limits: the lean eases towards Max bank / Max dive-squat instead of hitting a hard stop.
	roll = (amax 0.01 rigCA.maxBank) * (tanh ((bank * ay) / (amax 0.01 rigCA.maxBank))) + dr
	pitch = (amax 0.01 rigCA.maxPitch) * (tanh ((rigCA.diveSquat * ax) / (amax 0.01 rigCA.maxPitch))) + dp
	global MaxCarRig_lastBody
	MaxCarRig_lastBody = #(F, ax, ay, roll, pitch, dh, dp, dr, rig)
	-- Roll about X, pitch about Y (nose up is negative about Y).
	out = (rotateXMatrix roll) * (rotateYMatrix (-pitch))
	out.row4 = rest + [0, 0, dh]
	out
)"

		-- Camera mount (Transform Script, under the rig root): follows the rig, so a camera linked under it
		-- rides with the car wherever it is placed. Stabiliser smooths the mount over frames around this one
		-- (five samples, up to 12 frames either way), so bumps and kerbs do not shake the shot; Keep horizon
		-- level stops the camera rolling and pitching with the body. Returns the mount relative to the rig.
		local camScript = @"(
	local tm, stepF, k, j, acc = [0, 0, 0], xs = [0, 0, 0], zs = [0, 0, 0], n = 0, x, y, z
	tm = rig.transform
	stepF = (floor (rigCA.camStab * 6.0 + 0.5)) as integer
	for k = -2 to 2 where stepF > 0 or k == 0 do
	(
		j = at time ((F + k * stepF) as time) rig.transform
		acc += j.row4
		xs += j.row1
		zs += j.row3
		n += 1
	)
	x = normalize xs
	z = if rigCA.camLevel then [0, 0, 1] else normalize zs
	y = normalize (cross z x)
	x = cross y z
	(matrix3 x y z (acc / n)) * (inverse tm)
)"

		-- Suspension (Position Script, one per wheel): the tyre's contact (round and wide, see tyreDown); the
		-- wheel moves along the rig's up axis by how far the ground there is above or below the body's plane,
		-- up to Travel, scaled by Suspension (0 = off, 1 = full).
		local suspScript = @"(
	local grounds = #(%GROUNDS%)
	local rest = %REST%
	local contact = %CONTACT%
	local tm, c, h, dz
	%RAYFNS%
	grounds = for gr in grounds where freeGround gr collect gr
	tm = rig.transform
	c = contact * tm - (normalize tm.row3) * (try (rigCA.offZ) catch (0.0))
	h = tyreDown grounds c tm.row1 tyreShape.radius (tyreShape.height / 2.0) rayUp rigCA.tyreSteps rigCA.liftSmooth
	dz = 0.0
	if h != undefined do dz = dot (h.pos - c) (normalize tm.row3)
	dz = suspension * (amax (-travel) (amin travel dz))
	rest + [0, 0, dz]
)"

		-- Tyre spin (Rotation Script, one per wheel): distance travelled / radius, so the tyre rolls
		-- without sliding. spin scales it: 1 = rolling, 0 = stopped, more = wheelspin.
		-- The helper carries the wheel pivot's own orientation (%BASE%) and spins about the pivot axis
		-- that points across the car (%AXIS%), so a wheel spins about its own axle.
		local spinScript = @"(
	%SPLINEFNS%
	MaxCarRig_sm = smoothOf rigCA
	local q = travelAt sp F rigCA, dist, turn
	-- Differential: in a bend the outer wheels roll further than the inner ones. Each wheel rolls the road's
	-- length less its offset to the left times how far the car has turned (left turns positive), so the
	-- outside wheels spin faster.
	dist = q * (splineTable sp)[3]
	turn = if rigCA.reverse then (turnAt sp (1.0 - q)) - (turnAt sp 1.0) else (turnAt sp q) - (turnAt sp 0.0)
	dist -= %SIDE% * turn
	((%AXIS% (%SIGN% * spin * dist / %RADIUS% * 180.0 / pi)) * %BASE%) as quat
)"

		-- PART 3. The Car Rig modifier. All its controls are animatable.
		-- Each parameter block has its own panel in the command panel, so the settings sit in short folding panels instead of one long column. Scripts read values as rigCA.<name>; the tool
		-- reaches animated values with getPropertyController, which works whichever block they are in.
		fn paramsCA = attributes MaxCarRigParams attribID:#(0x5a1c3e01, 0x2b7d4fa2)
		(
			parameters pPresets rollout:rPresets
			(
				carType type:#integer ui:ddCarType default:1
				suspType type:#integer ui:ddSusp default:1
				lookType type:#integer ui:ddLook default:2
			)
			parameters main rollout:rDrive
			(
				progress type:#float ui:spProgress default:0.0
				lookAhead type:#worldUnits ui:spAhead default:4000.0
				steerMax type:#float ui:spSteer default:35.0
				reverse type:#boolean ui:cbReverse default:false
				easeOn type:#boolean ui:cbEase default:true
				easeStart type:#float ui:spEaseStart default:40.0
				easeStop type:#float ui:spEaseStop default:40.0
				speedSet type:#float ui:spSpeedSet default:30.0
				speedUnit type:#integer ui:ddUnit default:2
				speedLocked type:#boolean ui:cbKeepSpeed default:false
				-- Set run from speed: frames for the run (0 = until the spline ends) and the frame rate (1 = the scene's).
				runFrames type:#integer ui:spRunFrames default:0
				fpsPick type:#integer ui:ddFps default:1
				-- Set at build: one metre in scene units, and the spline, for the speed tools.
				metre type:#float default:1000.0
				pathHandle type:#integer default:0
				pathSmooth type:#float ui:spPathSmooth default:0.0
				offSide type:#worldUnits ui:spOffSide default:0.0
				offFwd type:#worldUnits ui:spOffFwd default:0.0
				offZ type:#worldUnits ui:spOffZ default:0.0
			)
			parameters pBank rollout:rBank
			(
				bank type:#float ui:spBank default:70.0
				bankTime type:#float ui:spBankTime default:60.0
				maxBank type:#float ui:spMaxBank default:45.0
				diveSquat type:#float ui:spDive default:42.0
				startTime type:#float ui:spStartTime default:8.0
				pitchTime type:#float ui:spPitchTime default:8.0
				maxPitch type:#float ui:spMaxPitch default:4.0
			)
			parameters pWheels rollout:rWheels
			(
				spin type:#float ui:spSpin default:1.0
				suspension type:#float ui:spSusp default:1.0
				travel type:#worldUnits ui:spTravel default:100.0
				rayUp type:#worldUnits ui:spRay default:200.0
				-- The tyre radius, set at build; suspension presets set Travel as a share of it.
				wheelR type:#worldUnits default:350.0
				tyreSteps type:#integer ui:spSteps default:12
				liftSmooth type:#float ui:spSmooth default:0.3
			)
			parameters pBody rollout:rBody
			(
				realistic type:#boolean ui:cbRealistic default:true
				bodyFollow type:#float ui:spFollow default:1.0
				bodyLag type:#float ui:spLag default:3.0
				-- Viewport proxy on (car shape) or off (car mesh); switched from the display panel by the tool.
				proxyOn type:#boolean default:false
			)
			parameters pChange rollout:rDisplay
			(
				showHelpers type:#boolean ui:cbHelpers default:true
			)
			parameters pCamera rollout:rCamera
			(
				camStab type:#float ui:spCamStab default:0.5
				camLevel type:#boolean ui:cbCamLevel default:true
				camType type:#integer ui:ddCamType default:1
			)
			-- Traffic settings live on the spline (so every rig on it, and the tool's Paths panel, share them).
			-- This block only gives the traffic panel its place on the modifier.
			parameters pTraffic rollout:rTraffic
			(
				trafficShown type:#boolean default:false
			)
			parameters pCorner rollout:rCorner
			(
				cornerSlow type:#boolean ui:cbCorner default:false
				cornerSpeed type:#float ui:spCornerSpeed default:10.0
				cornerRadius type:#worldUnits ui:spCornerRad default:20000.0
				brakeG type:#float ui:spBrakeG default:0.5
				kerbSlow type:#boolean ui:cbKerb default:true
				bumpU type:#floatTab tabSizeVariable:true
				bumpH type:#floatTab tabSizeVariable:true
			)

			-- Presets stay showing what was picked. Changing a value afterwards keeps the preset name shown.
			rollout rPresets "Car Rig: presets"
			(
				-- Suspension feel. Values: suspension, travel (share of tyre radius), body follow, body lag,
				-- bank ease, start ease, stop ease. Soft settles slowly and moves a lot; hard is quick and tight.
				fn applySuspension k =
				(
					local p
					p = case k of
					(
						1: #(1.0, 0.7, 1.0, 5.0, 40.0, 12.0, 10.0)
						2: #(1.0, 0.5, 0.8, 3.0, 25.0, 8.0, 6.0)
						default: #(0.8, 0.25, 0.5, 2.0, 12.0, 5.0, 3.0)
					)
					this.suspension = p[1]
					this.travel = this.wheelR * p[2]
					this.bodyFollow = p[3]
					this.bodyLag = p[4]
					this.bankTime = p[5]
					this.startTime = p[6]
					this.pitchTime = p[7]
					this.realistic = true
				)
				-- How car types usually handle. Values: bank per g, max bank, dive per g, max dive, max steer,
				-- suspension feel (1 soft, 2 mid, 3 hard), corner speed in mph (0 = leave corners as they are).
				dropdownlist ddCarType "Car type" items:#("Custom", "Saloon", "Hatchback", "Sports car", "Supercar", "Muscle car", "SUV / 4x4", "Van", "Truck / lorry", "Off-road buggy", "Classic car")
				dropdownlist ddSusp "Suspension" items:#("Custom", "Soft", "Mid", "Hard")
				-- Body look: bank, bank ease, max bank, dive, start ease, stop ease, max dive, follow, lag,
				-- realistic. V1 default is the studio's approved look.
				dropdownlist ddLook "Body look" items:#("Custom", "V1 default", "Subtle", "Sporty", "Exaggerated", "Off (no body motion)")
				on ddSusp selected i do if i > 1 do applySuspension (i - 1)
				on ddCarType selected i do
				(
					local c
					c = case i of
					(
						2: #(30.0, 15.0, 18.0, 4.0, 35.0, 2, 0.0)
						3: #(28.0, 14.0, 15.0, 4.0, 38.0, 2, 0.0)
						4: #(14.0, 8.0, 8.0, 2.5, 32.0, 3, 0.0)
						5: #(9.0, 6.0, 6.0, 2.0, 30.0, 3, 0.0)
						6: #(40.0, 18.0, 25.0, 6.0, 33.0, 1, 0.0)
						7: #(50.0, 22.0, 25.0, 6.0, 36.0, 1, 0.0)
						8: #(55.0, 25.0, 22.0, 5.0, 38.0, 1, 15.0)
						9: #(60.0, 28.0, 15.0, 4.0, 40.0, 2, 10.0)
						10: #(25.0, 16.0, 20.0, 6.0, 35.0, 1, 0.0)
						11: #(55.0, 25.0, 30.0, 6.0, 38.0, 1, 0.0)
						default: undefined
					)
					if c != undefined do
					(
						applySuspension c[6]
						this.suspType = c[6] + 1
						this.bank = c[1]
						this.maxBank = c[2]
						this.diveSquat = c[3]
						this.maxPitch = c[4]
						this.steerMax = c[5]
						if c[7] > 0.0 do
						(
							this.cornerSlow = true
							this.cornerSpeed = if this.speedUnit == 2 then c[7] else if this.speedUnit == 3 then c[7] * 0.44704 else c[7] * 1.60934
						)
					)
				)
				on ddLook selected i do
				(
					local p = case i of
					(
						2: #(70.0, 60.0, 45.0, 42.0, 8.0, 8.0, 4.0, 1.0, 3.0, true)
						3: #(6.0, 12.0, 8.0, 3.0, 10.0, 6.0, 3.0, 0.5, 4.0, true)
						4: #(25.0, 20.0, 20.0, 10.0, 8.0, 5.0, 6.0, 0.8, 3.0, true)
						5: #(120.0, 40.0, 70.0, 60.0, 6.0, 4.0, 15.0, 1.0, 2.0, true)
						6: #(0.0, 10.0, 0.0, 0.0, 8.0, 8.0, 0.0, 0.0, 4.0, false)
						default: undefined
					)
					if p != undefined do
					(
						this.bank = p[1]
						this.bankTime = p[2]
						this.maxBank = p[3]
						this.diveSquat = p[4]
						this.startTime = p[5]
						this.pitchTime = p[6]
						this.maxPitch = p[7]
						this.bodyFollow = p[8]
						this.bodyLag = p[9]
						this.realistic = p[10]
					)
				)
			)

			-- Drive and speed. The speed readout measures the rig's real motion (ease, corners and all) and turns
			-- it into km/h and mph from the scene units. Set run from speed moves only the last Progress key so the
			-- car cruises at that speed along this spline, allowing for the ease in and out. The first key stays where
			-- it is (frame 0 if there are no keys yet).
			-- What the viewports show for this rig: the proxy (a car shape and cylinder wheels, quick to draw) or the
			-- car mesh, and whether the rig helpers show. Renders always use the real car.
			rollout rDisplay "Car Rig: display"
			(
				radiobuttons rbDisplay "Viewports show" labels:#("Proxy (fast)", "Car mesh") columns:1 align:#left
				checkbox cbHelpers "Show rig helpers"
				fn rigNode =
				(
					local m = custAttributes.getOwner this
					if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
				)
				on rDisplay open do rbDisplay.state = if proxyOn then 1 else 2
				on rbDisplay changed st do
				(
					global MaxCarRig_setProxy
					if MaxCarRig_setProxy != undefined then MaxCarRig_setProxy this (st == 1)
					else
					(
						messageBox "Open the Car Rig tool once (the SCR button), then switch the display." title:"Car Rig"
						rbDisplay.state = if proxyOn then 1 else 2
					)
				)
				-- Hides or shows every rig helper (steer, bank, suspension, spin, tyre shapes, aim). The rig rectangle
				-- stays so the rig can still be selected, and the proxy stays (it is the car in the viewports).
				on cbHelpers changed state do
				(
					local r = rigNode(), all, h, i
					if r != undefined do
					(
						all = #(r)
						i = 1
						while i <= all.count do (join all (for c in all[i].children collect c); i += 1)
						h = getUserProp r "MaxCarRig_aim"
						if h != undefined do append all (maxOps.getNodeByHandle h)
						for n in all where isValidNode n and getUserProp n "MaxCarRig_helper" == true and getUserProp n "MaxCarRig_proxy" != true do n.isHidden = not state
					)
				)
			)

			rollout rDrive "Car Rig: drive and speed"
			(
				local readSpeed
				fn rigNode =
				(
					local m = custAttributes.getOwner this
					if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
				)
				fn speedAt n t =
				(
					local mps = (distance (at time (t + 1) n.transform).row4 (at time (t - 1) n.transform).row4) / 2.0 * frameRate / (amax 0.0001 this.metre)
					#(mps * 3.6, mps * 2.23694, mps)
				)
				fn showSpeed =
				(
					local n = rigNode(), v
					if n != undefined and readSpeed != undefined do
					(
						v = speedAt n sliderTime
						readSpeed.text = "Now: " + (formattedPrint v[1] format:".0f") + " km/h, " + (formattedPrint v[2] format:".0f") + " mph, " + (formattedPrint v[3] format:".1f") + " m/s"
					)
				)
				spinner spProgress "Progress %" range:[-1e6, 1e6, 0] fieldwidth:64
				spinner spAhead "Look ahead" type:#worldunits range:[0, 1e6, 4000] fieldwidth:64
				spinner spSteer "Max steer" range:[0, 89, 35] fieldwidth:64
				checkbox cbReverse "Reverse along spline"
				-- 0 follows the spline exactly; higher takes a smoother line through bends (up to 15 m either way).
				spinner spPathSmooth "Path smoothing %" range:[0, 100, 0] fieldwidth:64
				-- Offsets from the spline and the ground; all keyable (Auto Key on, change the value).
				group "Offset"
				(
					spinner spOffSide "Side (left +)" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:64
					spinner spOffFwd "Forward" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:64
					spinner spOffZ "Height" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:64
				)
				checkbox cbEase "Ease in / out"
				spinner spEaseStart "Start frames" range:[0, 1000, 40] fieldwidth:64
				spinner spEaseStop "Stop frames" range:[0, 1000, 40] fieldwidth:64
				group "Speed"
				(
					label lblSpeed "Speed now: -" align:#left
					button btnTop "Measure speed" width:140
					label lblTop "" align:#left
					spinner spSpeedSet "Cruise speed" range:[0.1, 1000, 30] fieldwidth:64
					dropdownlist ddUnit "Unit" items:#("km/h", "mph", "m/s") width:70 align:#right
					spinner spRunFrames "Run frames" type:#integer range:[0, 1000000, 0] fieldwidth:64 \
						tooltip:"How many frames the run lasts. 0 = until the car reaches the end of the spline."
					dropdownlist ddFps "Frame rate" items:#("Scene", "24 fps", "25 fps", "30 fps", "50 fps", "60 fps") width:70 align:#right \
						tooltip:"Scene keeps the scene's rate. Any other sets the scene to it (asks first)."
					button btnSetSpeed "Set run from speed" width:140
					label lblRun1 "" align:#left width:150
					label lblRun2 "" align:#left width:150
					checkbox cbKeepSpeed "Keep speed if spline changes"
				)
				on rDrive open do readSpeed = lblSpeed
				on rDrive close do readSpeed = undefined
				on btnTop pressed do
				(
					local n = rigNode(), c, t0, t1, best = #(0.0, 0.0), v
					showSpeed()
					if n != undefined do
					(
						c = getPropertyController this "progress"
						t0 = if c != undefined and c.keys.count >= 2 then c.keys[1].time else animationRange.start
						t1 = if c != undefined and c.keys.count >= 2 then c.keys[c.keys.count].time else animationRange.end
						for t = t0 to t1 do
						(
							v = speedAt n t
							if v[1] > best[1] do best = v
						)
						lblTop.text = "Top: " + (formattedPrint best[1] format:".0f") + " km/h, " + (formattedPrint best[2] format:".0f") + " mph, " + (formattedPrint best[3] format:".1f") + " m/s"
					)
				)
				-- The work is done by the Car Rig tool (MaxCarRig_setRun), so the panel and the tool's Cars list agree.
				on btnSetSpeed pressed do
				(
					local r
					global MaxCarRig_setRun
					if MaxCarRig_setRun == undefined then messageBox "Open the Car Rig tool once (the SCR button), then press Set run from speed." title:"Car Rig"
					else
					(
						undo "Set run from speed" on (r = MaxCarRig_setRun this this.speedSet this.speedUnit this.runFrames this.fpsPick)
						lblRun1.text = r[2]
						lblRun2.text = r[3]
						showSpeed()
					)
				)
			)

			rollout rBank "Car Rig: bank and dive"
			(
				group "Bank (turns)"
				(
					spinner spBank "Deg per g" range:[-500, 500, 70] fieldwidth:64
					spinner spBankTime "Ease frames" range:[1, 120, 60] fieldwidth:64
					spinner spMaxBank "Max deg" range:[0, 90, 45] fieldwidth:64
				)
				group "Dive / squat (stop, start)"
				(
					spinner spDive "Deg per g" range:[-500, 500, 42] fieldwidth:64
					spinner spStartTime "Start ease" range:[1, 120, 8] fieldwidth:64
					spinner spPitchTime "Stop ease" range:[1, 120, 8] fieldwidth:64
					spinner spMaxPitch "Max deg" range:[0, 90, 4] fieldwidth:64
				)
			)

			-- Change this rig's ground and spline. The rebuild is done by the Car Rig tool, which opens if needed.
			rollout rChange "Car Rig: ground and spline"
			(
				fn isShape o = superClassOf o == Shape
				-- Edited the road (made it longer, moved a kerb)? This reads the ground again, for every rig on it.
				button btnGround "Refresh ground" width:140 height:28 \
					tooltip:"Reads the ground again after you edit it, for this rig and every rig sharing its ground. Quick: nothing is rebuilt."
				listbox lbGround "Ground" height:4
				pickbutton pbAdd "Pick ground to add" width:140
				button btnFind "Add ground under spline" width:140 \
					tooltip:"Adds every object the spline runs over that is not ground yet (new road pieces, kerbs)."
				button btnDel "Remove from list" width:140
				button btnSurf "Add CAR SURFACE" width:140
				pickbutton pbPath "Pick new spline" filter:isShape width:140
				button btnBottom "Make new BOTTOM" width:140 \
					tooltip:"Puts a new BOTTOM under the car and uses it. Move it if the car sits too high or low, then press Update rig from helpers."
				-- After moving or resizing a tyre shape (..._CarRig_Tyre..) or moving BOTTOM, rebuild the rig from them.
				button btnUpdate "Update rig from helpers" width:140
				fn rigNode =
				(
					local m = custAttributes.getOwner this
					if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
				)
				fn listGrounds =
				(
					local r = rigNode(), txt
					-- Read as raw text: getUserProp tries to turn "n12_15" into a value and gives nothing back.
					if r != undefined do
						for l in filterString (getUserPropBuffer r) "\r\n" where matchPattern l pattern:"MaxCarRig_inGrounds*=*" do
							txt = trimLeft (substring l ((findString l "=") + 1) -1)
					lbGround.items = if txt == undefined then #() else \
						for h in filterString (txt as string) "n_" where isValidNode (maxOps.getNodeByHandle (h as integer)) collect (maxOps.getNodeByHandle (h as integer)).name
				)
				fn ask action arg =
				(
					global MaxCarRig_UI, MaxCarRig_changeLater
					if MaxCarRig_UI == undefined or not MaxCarRig_UI.open do (try (macros.run "V1_Scripts" "V1_SimpleCarRig") catch ())
					if MaxCarRig_changeLater == undefined then messageBox "Install the Car Rig tool (V1_SimpleCarRig.mzp) to change the ground or spline." title:"Car Rig"
					else MaxCarRig_changeLater (rigNode()) action arg
				)
				on rChange open do listGrounds()
				on pbAdd picked o do ask #add #(o)
				on btnDel pressed do if lbGround.selection > 0 do ask #remove lbGround.selection
				on btnSurf pressed do ask #surface undefined
				on btnGround pressed do ask #ground undefined
				on btnBottom pressed do ask #makeBottom undefined
				on btnFind pressed do ask #find undefined
				on pbPath picked o do ask #path o
				on btnUpdate pressed do ask #refresh undefined
			)

			-- Traffic on this rig's spline: the same settings as the tool's Paths panel, read from and saved on the
			-- spline. Make copies and Clear copies are done by the Car Rig tool once the click is over, since they
			-- can delete this very rig (when it is a copy).
			rollout rTraffic "Car Rig: instances on this spline"
			(
				checkbox cbOn "Instances on this spline"
				multiListBox mlbCars "Rigged cars to use" height:4
				spinner spCount "Number" type:#integer range:[1, 500, 10] fieldwidth:56
				spinner spGap "Offset (m)" range:[1, 10000, 12] fieldwidth:56
				button btnMake "Update instances" width:140 height:26
				label lblCopies "" align:#left
				local srcs = #(), bodies = #(), seedKept = "1"
				fn rawLine r key = (
					local hit
					for l in filterString (getUserPropBuffer r) "\r\n" where hit == undefined and matchPattern l pattern:(key + "*=*") do
						hit = trimLeft (substring l ((findString l "=") + 1) -1)
					hit
				)
				fn handlesOf txt = for h in filterString ((txt as string) + "") "n_" collect (h as integer)
				fn pathNode = maxOps.getNodeByHandle this.pathHandle
				fn fillCars = (
					local h
					srcs = #()
					bodies = #()
					for r in shapes where getUserProp r "MaxCarRig" == true and getUserProp r "MaxCarRig_copy" != true do (
						h = handlesOf (rawLine r "MaxCarRig_inCars")
						if h.count > 0 do (append srcs r; append bodies h[1])
					)
					mlbCars.items = for r in srcs collect r.name
				)
				-- The same settings the tool's Paths panel shows, kept on the spline: "t<number>|<offset>|<seed>|<on>".
				fn loadAll = (
					local sp = pathNode(), t, v, hs, sel = #{}, n = 0
					fillCars()
					cbOn.checked = false
					if isValidNode sp do (
						t = rawLine sp "MaxCarRig_traffic"
						if t != undefined do (
							v = filterString t "t|"
							if v.count >= 8 then (
								spCount.value = amax 1 (v[1] as integer)
								spGap.value = v[2] as float
								seedKept = v[7]
								cbOn.checked = (v[1] as integer) > 0
							) else if v.count >= 4 do (
								spCount.value = v[1] as integer
								spGap.value = v[2] as float
								seedKept = v[3]
								cbOn.checked = v[4] == "1"
							)
						)
						hs = handlesOf (rawLine sp "MaxCarRig_trafficCars")
						for i = 1 to bodies.count where findItem hs bodies[i] != 0 do sel[i] = true
						mlbCars.selection = sel
						for r in shapes where getUserProp r "MaxCarRig_copy" == true and getUserProp r "MaxCarRig_copyPath" == sp.handle do n += 1
						lblCopies.text = n as string + " instances on " + sp.name
					)
				)
				fn saveAll = (
					local sp = pathNode(), t = "n"
					if isValidNode sp do (
						setUserProp sp "MaxCarRig_traffic" ("t" + spCount.value as string + "|" + spGap.value as string + "|" + seedKept + "|" + (if cbOn.checked then "1" else "0"))
						for i in (mlbCars.selection as array) where i <= bodies.count do t += (if t == "n" then "" else "_") + bodies[i] as string
						setUserProp sp "MaxCarRig_trafficCars" t
					)
				)
				-- Done by the Car Rig tool once the click is over: updating can delete this very rig (if it is one).
				fn ask = (
					global MaxCarRig_UI, MaxCarRig_changeLater
					local m = custAttributes.getOwner this, r
					r = if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
					saveAll()
					if MaxCarRig_UI == undefined or not MaxCarRig_UI.open do (try (macros.run "V1_Scripts" "V1_SimpleCarRig") catch ())
					if MaxCarRig_changeLater == undefined then messageBox "Install the Car Rig tool (V1_SimpleCarRig.mzp) to make instances." title:"Car Rig"
					else MaxCarRig_changeLater r #traffic (pathNode())
				)
				on rTraffic open do loadAll()
				on mlbCars selectionEnd do saveAll()
				on spCount changed v do saveAll()
				on spGap changed v do saveAll()
				on cbOn changed st do ask()
				on btnMake pressed do ask()
			)

			rollout rWheels "Car Rig: wheels"
			(
				spinner spSpin "Tyre spin x" range:[-100, 100, 1] fieldwidth:64
				spinner spSusp "Suspension" range:[0, 1, 1] fieldwidth:64
				spinner spTravel "Travel" type:#worldunits range:[0, 1e6, 100] fieldwidth:64
				spinner spRay "Ray height" type:#worldunits range:[0, 1e6, 200] fieldwidth:64
				-- Ground samples along each tyre (more is more exact over kerbs, but slower to play back).
				spinner spSteps "Collision detail" type:#integer range:[4, 48, 12] fieldwidth:64
				-- How soft the tyre meets kerbs and bumps: 0 is the true tyre size, higher rises earlier and gentler.
				spinner spSmooth "Lift smoothing" range:[0, 2, 0.3] fieldwidth:64
			)

			rollout rBody "Car Rig: body"
			(
				checkbox cbRealistic "Realistic motion"
				spinner spFollow "Follow" range:[0, 1, 1] fieldwidth:64
				spinner spLag "Lag frames" range:[0, 12, 3] fieldwidth:64
			)

			-- Cameras that ride with the car. Add camera makes one behind and above the car; move and turn it
			-- anywhere and it stays put relative to the car. The Car Rig tool does the adding (it opens if needed).
			rollout rCamera "Car Rig: camera"
			(
				fn isCam o = superClassOf o == camera
				dropdownlist ddCamType "New camera type" items:#("Standard", "V-Ray Physical", "Physical (3ds Max)") width:140
				button btnCam "Add camera" width:140
				-- Any camera already in the scene (V-Ray, Physical, Standard, with or without a target) rides with
				-- the car from where it stands.
				pickbutton pbCam "Attach a camera" filter:isCam width:140
				spinner spCamStab "Stabiliser" range:[0, 1, 0.5] fieldwidth:64
				checkbox cbCamLevel "Keep horizon level"
				on btnCam pressed do
				(
					global MaxCarRig_UI, MaxCarRig_changeLater
					local m = custAttributes.getOwner this, r
					r = if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
					if MaxCarRig_UI == undefined or not MaxCarRig_UI.open do (try (macros.run "V1_Scripts" "V1_SimpleCarRig") catch ())
					if MaxCarRig_changeLater == undefined then messageBox "Install the Car Rig tool (V1_SimpleCarRig.mzp) to add a camera." title:"Car Rig"
					else MaxCarRig_changeLater r #camera this.camType
				)
				on pbCam picked o do
				(
					global MaxCarRig_UI, MaxCarRig_changeLater
					local m = custAttributes.getOwner this, r
					r = if m == undefined then undefined else (for n in refs.dependentNodes m where isValidNode n collect n)[1]
					if MaxCarRig_UI == undefined or not MaxCarRig_UI.open do (try (macros.run "V1_Scripts" "V1_SimpleCarRig") catch ())
					if MaxCarRig_changeLater == undefined then messageBox "Install the Car Rig tool (V1_SimpleCarRig.mzp) to attach a camera." title:"Car Rig"
					else MaxCarRig_changeLater r #attachCam o
				)
			)

			rollout rCorner "Car Rig: corner slowdown"
			(
				checkbox cbCorner "Slow on corners"
				spinner spCornerSpeed "Corner speed" range:[1, 500, 10] fieldwidth:64
				label lblCornerUnit "(unit as in Drive panel)" align:#right
				spinner spCornerRad "Tight radius" type:#worldunits range:[0, 1e9, 20000] fieldwidth:64
				spinner spBrakeG "Braking g" range:[0.05, 2, 0.5] fieldwidth:64
				checkbox cbKerb "Slow for kerbs and bumps"
			)
		)

		-- PART 4. Small helpers used by the tool (not by the rig scripts).

		local toolVersion = "1.1.0"
		-- The test build within a version, so a log or the About panel says exactly which file is loaded.
		local toolBuild = "beta13"
		-- The V1 header is drawn in Max's own UI colours so it reads in any theme. V1's typeface
		-- (ABC Arizona) is not free to ship, so it uses Georgia, a serif on every Windows PC.
		fn uiColour key = (
			local p = (colorMan.getColor key) * 255
			(dotNetClass "System.Drawing.Color").FromArgb (p.x as integer) (p.y as integer) (p.z as integer)
		)

		-- Pick button filters: splines only, meshes only.
		fn shapeFilt o = superClassOf o == Shape
		fn geoFilt o = superClassOf o == GeometryClass

		-- Log helpers: everything the tool does is written to logPath (Show log button).
		fn listText items = (
			local s = ""
			for i = 1 to items.count do s += (if i > 1 then ", " else "") + (items[i] as string)
			s
		)

		-- Every step goes to the MAXScript Listener and to this file, for bug reports.
		local logPath = (getDir #temp) + "\\V1_SimpleCarRig.log"
		fn logLine msg = (
			local line = (localTime as string) + "  " + msg
			format "[SCR] %\n" line
			local f = if doesFileExist logPath then openFile logPath mode:"a" else createFile logPath
			if f != undefined do (
				format "%\n" line to:f
				close f
			)
		)
		-- The self-test runs every feature without pop-ups: with MaxCarRig_quiet set, messages go to the log and
		-- questions are answered yes.
		fn say txt title:"Car Rig" = (
			global MaxCarRig_quiet
			if MaxCarRig_quiet == true then logLine ("  [message] " + substituteString (txt as string) "\n" " | ")
			else messageBox txt title:title
			ok
		)
		fn askYes txt title:"Car Rig" = (
			global MaxCarRig_quiet
			if MaxCarRig_quiet == true then (logLine ("  [question, answered yes] " + substituteString (txt as string) "\n" " | "); true)
			else queryBox txt title:title
		)
		-- Bounding box, top-level parts and all children of a set of nodes.
		fn names nodes = (
			local s = listText (for n in nodes collect (if isValidNode n then n.name else "-"))
			"(" + nodes.count as string + ") " + s
		)

		fn bboxOf nodes = (
			local bmin = nodes[1].min, bmax = nodes[1].max
			for n in nodes do (
				bmin = [amin bmin.x n.min.x, amin bmin.y n.min.y, amin bmin.z n.min.z]
				bmax = [amax bmax.x n.max.x, amax bmax.y n.max.y, amax bmax.z n.max.z]
			)
			#(bmin, bmax)
		)

		fn topLevel nodes = for n in nodes where findItem nodes n.parent == 0 collect n

		fn withDescendants nodes = (
			local all = for n in nodes collect n
			local i = 1
			while i <= all.count do (
				for c in all[i].children where findItem all c == 0 do append all c
				i += 1
			)
			all
		)

		-- True for anything already hanging under a rig (a rigged car's parts, its BOTTOM), so a second car's
		-- Auto detect, BOTTOM and ground never take them.
		fn inRig n = (
			local p = n.parent, hit = false
			while p != undefined and not hit do (
				hit = getUserProp p "MaxCarRig" == true or getUserProp p "MaxCarRig_helper" == true
				p = p.parent
			)
			hit
		)

		-- A yellow BOTTOM helper under the middle of the car, on its lowest point.
		-- With the wheels given, BOTTOM goes at the lowest point of the tyres: the body's underside sits a ground
		-- clearance higher, and a BOTTOM there sank every tyre into the road by that much.
		fn makeBottom cars wheels:#() = (
			local bb = bboxOf cars, wb, z, ws = #()
			local c = (bb[1] + bb[2]) / 2
			for w in wheels where isValidNode w do append ws w
			z = bb[1].z
			if ws.count > 0 do (
				wb = bboxOf (withDescendants ws)
				z = wb[1].z
			)
			Point name:(uniqueName "CarRig_BOTTOM") pos:[c.x, c.y, z] \
				size:((amin (bb[2].x - bb[1].x) (bb[2].y - bb[1].y)) * 0.3) \
				box:true cross:true axisTripod:false centerMarker:false wirecolor:yellow
		)

		-- Rig root starts at BOTTOM, local X = car front, local Y = car left, Z = world up.
		fn startFrame bottom fwdIndex = (
			local fronts = #([1,0,0], [-1,0,0], [0,1,0], [0,-1,0])
			local x = fronts[fwdIndex]
			local z = [0,0,1]
			matrix3 x (cross z x) z bottom.pos
		)

		-- Brake discs and calipers are skipped when looking for the tyre.
		fn isBrake n = matchPattern n.name pattern:"*brake*" or matchPattern n.name pattern:"*calip*" or matchPattern n.name pattern:"*callip*"
		-- The tyre is the tallest mesh in a wheel group, so its box gives the true axle centre and radius.
		-- Picking by height (not overall size) and skipping brakes matters: one brake mesh can span
		-- the whole axle, and its centre is the middle of the car.
		fn tyreOf w = (
			local best = w, size = -1.0, sz
			for n in withDescendants #(w) where superClassOf n == GeometryClass and not isGroupHead n and not isBrake n do (
				sz = n.max.z - n.min.z
				if sz > size do (size = sz; best = n)
			)
			best
		)
		-- Wheel centre, radius and half-width, from the pivot or the tyre's box.
		fn wheelCentre w usePivot = if usePivot then w.pos else (local t = tyreOf w; (t.min + t.max) / 2)
		fn wheelRadius w = (local t = tyreOf w; (t.max.z - t.min.z) / 2)
		-- Half the tyre's width, measured across the car (side is the car's left).
		fn tyreHalfWidth w side = (local t = tyreOf w; abs (dot (t.max - t.min) (normalize side)) / 2)

		-- Kerbs and bumps along the path, found once at build: the ground height every 10 cm under the spline,
		-- and a bump wherever a point stands out from the average of the ground 1 m before and after it by more
		-- than 12 mm (a slope alone does not count). Returns #(positions along the spline 0..1, heights).
		fn findBumps path grounds = (
			local len, stp, n, i, j, p, r, top, hs = #(), us = #(), hts = #(), b, inRun = false, peak, peakI, lo, hi, w
			if grounds.count == 0 or not isValidNode path do return #(#(), #())
			len = curveLength path 1
			stp = units.decodeValue "0.1m"
			n = (amax 2 (len / stp)) as integer
			w = 10
			for i = 0 to n do (
				p = lengthInterp path 1 ((i as float) / n)
				top = undefined
				for g in grounds where isValidNode g do (
					r = intersectRay g (ray (p + [0, 0, units.decodeValue "100m"]) [0, 0, -1])
					if r != undefined and (top == undefined or r.pos.z > top) do top = r.pos.z
				)
				append hs top
			)
			for i = w + 1 to hs.count - w do (
				b = if hs[i] == undefined or hs[i - w] == undefined or hs[i + w] == undefined then 0.0 \
					else abs (hs[i] - (hs[i - w] + hs[i + w]) / 2.0)
				if b > units.decodeValue "0.012m" then (
					if not inRun or b > peak do (peak = b; peakI = i)
					inRun = true
				) else if inRun do (
					lo = 1e12
					hi = -1e12
					for j = peakI - w to peakI + w where hs[j] != undefined do (lo = amin lo hs[j]; hi = amax hi hs[j])
					append us (((peakI - 1) as float) / n)
					append hts (hi - lo)
					inRun = false
				)
			)
			#(us, hts)
		)

		-- PART 5. Building and removing a rig.

		-- Parents a car part to a rig helper, first saving its old parent, place and group so Remove can restore them.
		fn linkTo n parent = (
			setUserProp n "MaxCarRig_oldParent" (if n.parent == undefined then 0 else n.parent.handle)
			setUserProp n "MaxCarRig_oldTM" (n.transform as string)
			-- A group member must leave its group before it can follow a rig helper; Remove puts it back.
			setUserProp n "MaxCarRig_wasGroupMember" (isGroupMember n)
			-- detachNodesFromGroup refuses some nested members ("invalid input"); clearing the flag does the same job.
			if isGroupMember n do (try (detachNodesFromGroup #(n)) catch (setGroupMember n false))
			n.parent = parent
		)

		-- A part picked inside a closed group stands for that whole group (a wheel group: rim, tyre, brake).
		-- Nested groups are climbed, but never up to the car's own top group, so a wheel group inside a
		-- grouped car stays the wheel.
		fn partOf o = (
			local tops = topLevel (for n in carNodes where isValidNode n collect n)
			while isGroupMember o and not isOpenGroupMember o and o.parent != undefined and isGroupHead o.parent and findItem tops o.parent == 0 do o = o.parent
			o
		)

		-- Wires the spline and the steering settings into a steering script controller.
		fn addSteerInputs ctrl path ca = (
			ctrl.AddNode "sp" path
			ctrl.AddTarget "progress" (getPropertyController ca "progress")
			ctrl.AddTarget "ahead" (getPropertyController ca "lookAhead")
			ctrl.AddTarget "steerMax" (getPropertyController ca "steerMax")
			ctrl.AddObject "rigCA" ca
		)

		-- A Point helper tagged as part of the rig, so Remove deletes it.
		fn rigHelper nm tm sz col isBox = (
			local h = Point name:(uniqueName nm) transform:tm size:sz box:isBox cross:(not isBox) \
				axisTripod:false centerMarker:false wirecolor:col
			setUserProp h "MaxCarRig_helper" true
			h
		)

		-- mode: 1 simple, 2 body, 3 per wheel. wheels: #(FL, FR, RL, RR), entries may be undefined.
		-- Every local is declared at the top: Max 2026 throws "Bad free thunk" for locals
		-- declared inside if/else blocks and then read in a for-loop.
		-- bumps: the kerbs and bumps along the path if already found (Traffic builds many copies on one path).
		fn buildRig cars path grounds bottom fwdIndex mode rayUp wheels usePivot lookAhead steerMax bank bumps:undefined = (
			local picked, base, tm, inv, bb, carLen, carWid, carSize, wheelSize, root, m, ca, offs, lenText, suspH, psc, cw, rest, bankRest, b, tyreCyls = #(), later = #(), wb = 0.0, rearD = 0.0, rearC
			-- The spline length is measured once here and written into the scripts: measuring it every frame
			-- in every script was a large share of the playback cost. Rebuild the rig after editing the spline.
			lenText = (amax 0.001 (curveLength path 1)) as string
			local aim, ac, fl, fr, steering, front, axleZ, bankTm, bankH, bc, sc, st, sh, wheelParts, bodyNodes, c, s, ctrl, spinH, spc, wheelHolder, wt, axisK, axisSign, baseRot, cyl, axle, tw
			local steerHs = #(undefined, undefined), corners = #("FL", "FR", "RL", "RR"), axisNames = #("rotateXMatrix", "rotateYMatrix", "rotateZMatrix")

			picked = for w in wheels where w != undefined collect w
			base = (topLevel cars)[1].name
			tm = startFrame bottom fwdIndex
			inv = inverse tm

			-- Sizes come from the car and wheels so the helpers are readable at any scale.
			bb = bboxOf (cars + picked)
			carLen = if fwdIndex <= 2 then bb[2].x - bb[1].x else bb[2].y - bb[1].y
			carWid = if fwdIndex <= 2 then bb[2].y - bb[1].y else bb[2].x - bb[1].x
			carSize = amax carLen carWid
			wheelSize = carSize * 0.15
			if picked.count > 0 do (
				wheelSize = 0.0
				for w in picked do wheelSize += wheelRadius w * 2 / picked.count
			)

			-- The root is a rectangle round the car's footprint: helpers cannot hold modifiers, shapes can.
			root = Rectangle name:(uniqueName (base + "_CarRig")) transform:tm \
				width:(carLen * 1.15) length:(carWid * 1.25) wirecolor:(color 210 200 185)
			setUserProp root "MaxCarRig" true
			m = EmptyModifier name:"Car Rig"
			addModifier root m
			custAttributes.add m (paramsCA())
			ca = custAttributes.get m 1
			for p in #(#progress, #lookAhead, #steerMax, #bank, #rayUp, #spin, #suspension, #travel) do setPropertyController ca (p as string) (bezier_float())
			-- Wheels may move up or down by half a wheel radius by default.
			ca.travel = if picked.count > 0 then wheelRadius picked[1] * 0.5 else carSize * 0.03
			ca.lookAhead = lookAhead
			ca.steerMax = steerMax
			ca.bank = bank
			ca.rayUp = rayUp
			ca.cornerRadius = units.decodeValue "20m"
ca.metre = units.decodeValue "1m"
			ca.pathHandle = path.handle
			ca.wheelR = if picked.count > 0 then wheelRadius picked[1] else carSize * 0.06
			b = if bumps != undefined then bumps else findBumps path grounds
			ca.bumpU = b[1]
			ca.bumpH = b[2]
			-- Progress runs 0 to 100 over the active time range on linear keys, so the speed is constant.
			with animate on (
				at time animationRange.start ca.progress = 0.0
				at time animationRange.end ca.progress = 100.0
			)
			for k in (getPropertyController ca "progress").keys do (
				k.inTangentType = #linear
				k.outTangentType = #linear
			)

			offs = #()
			if mode == 1 then (
				for n in topLevel cars do linkTo n root
			) else (
				aim = rigHelper (base + "_CarRig_Aim") (matrix3 1) (wheelSize * 0.8) (color 243 240 237) true
				ac = position_script()
				aim.position.controller = ac
				ac.AddNode "sp" path
				ac.AddTarget "progress" (getPropertyController ca "progress")
				ac.AddTarget "ahead" (getPropertyController ca "lookAhead")
				ac.AddObject "rigCA" ca
				ac.script = substituteString aimScript "%LEN%" lenText
				setUserProp root "MaxCarRig_aim" aim.handle

				fl = wheels[1]
				fr = wheels[2]
				steering = isValidNode fl and isValidNode fr
				front = if steering then ((wheelCentre fl usePivot + wheelCentre fr usePivot) / 2) * inv else [0,0,0]
				-- Steer from the car centre line: the aim sits on the spline, which is the root X axis,
				-- so a straight spline gives exactly zero steer even if the two wheels are not symmetric.
				front.y = 0.0
				-- Wheelbase and where the rear axle sits behind the rig root, for rear-axle tracking and steering.
				if steering and isValidNode wheels[3] and isValidNode wheels[4] do (
					rearC = ((wheelCentre wheels[3] usePivot + wheelCentre wheels[4] usePivot) / 2) * inv
					wb = front.x - rearC.x
					rearD = -rearC.x
					if wb <= 0.0 do (wb = 0.0; rearD = 0.0)
				)

				-- Bank pivots at wheel centre height so the body rolls about its axle line, not the ground.
				axleZ = 0.0
				for w in picked do axleZ += ((wheelCentre w usePivot) * inv).z / picked.count
				bankTm = copy tm
				bankTm.row4 = tm.pos + [0, 0, axleZ]
				bankH = rigHelper (base + "_CarRig_Bank") bankTm (carSize * 0.4) (color 150 138 122) false
				bankH.parent = root
				bankRest = bankH.position.controller.value
				bc = transform_script()
				addSteerInputs bc path ca
				bc.AddTarget "bank" (getPropertyController ca "bank")
				bc.AddNode "rig" root
				bc.AddObject "progCtrl" (getPropertyController ca "progress")
				bc.script = substituteString (substituteString bankScript "%METRE%" ((units.decodeValue "1m") as string)) "%REST%" (bankRest as string)
				append later #(bankH, #transform, bc)

				if steering do (
					for i = 1 to 2 do (
						-- One script per front wheel: the inner wheel steers a little more (Ackermann).
						sc = rotation_script()
						addSteerInputs sc path ca
						s = substituteString (substituteString steerScript "%FRONTDIST%" (front.x as string)) "%LEN%" lenText
						s = substituteString (substituteString s "%WB%" (wb as string)) "%REAR%" (rearD as string)
						sc.script = substituteString s "%SIDE%" ((((wheelCentre wheels[i] usePivot) * inv).y) as string)
						st = copy tm
						st.row4 = wheelCentre wheels[i] usePivot
						sh = rigHelper (base + (if i == 1 then "_CarRig_SteerFL" else "_CarRig_SteerFR")) st (wheelSize * 1.3) (color 196 120 90) true
						sh.parent = root
						append later #(sh, #rotation, sc)
						steerHs[i] = sh
					)
				)
				-- Each wheel hangs from a spin helper at its centre, under its steer helper (front) or the root.
				for i = 1 to 4 where isValidNode wheels[i] do (
					wheelHolder = if i <= 2 and steering then steerHs[i] else root
					-- Start from the wheel pivot rotation (scale removed) so the spin axis is the wheel own axle.
					wt = wheels[i].transform
					st = matrix3 (normalize wt.row1) (normalize wt.row2) (normalize wt.row3) (wheelCentre wheels[i] usePivot)
					axisK = 1
					for k = 2 to 3 do if abs (dot st[k] tm.row2) > abs (dot st[axisK] tm.row2) do axisK = k
					axisSign = if (dot st[axisK] tm.row2) < 0 then -1 else 1
					spinH = rigHelper (base + "_CarRig_Spin" + corners[i]) st (wheelSize * 1.1) (color 225 214 198) false
					-- Suspension helper at the wheel centre, in the rig's orientation, between the holder and the spin.
					cw = copy tm
					cw.row4 = wheelCentre wheels[i] usePivot
					suspH = rigHelper (base + "_CarRig_Susp" + corners[i]) cw (wheelSize * 0.9) (color 170 160 150) false
					suspH.parent = wheelHolder
					rest = suspH.position.controller.value
					-- The tyre's collision shape: a cylinder gizmo (outline only, never renders) the size of the tyre
					-- that steers and rises with the wheel (it does not spin). The ground scripts read its Radius and
					-- Height, so editing those changes how the tyre meets kerbs and bumps.
					axle = normalize tm.row2
					tw = 2.0 * (amax 0.001 (tyreHalfWidth wheels[i] tm.row2))
					-- Placed on the tyre mesh itself (not the wheel pivot), and centred by its own box so it sits on
					-- the tyre whichever end of the gizmo its pivot is.
					c = wheelCentre wheels[i] false
					if tyreEdits != undefined and tyreEdits[i] != undefined then (
						cyl = CylGizmo name:(uniqueName (base + "_CarRig_Tyre" + corners[i])) radius:tyreEdits[i][2] height:tyreEdits[i][3]
						cyl.transform = tyreEdits[i][1] * cw
					) else (
						cyl = CylGizmo name:(uniqueName (base + "_CarRig_Tyre" + corners[i])) radius:(wheelRadius wheels[i]) height:tw
						cyl.transform = matrix3 (normalize tm.row1) (cross axle (normalize tm.row1)) axle c
						cyl.pos += c - (cyl.min + cyl.max) / 2.0
					)
					setUserProp cyl "MaxCarRig_tyre" i
					cyl.wirecolor = color 120 200 255
					setUserProp cyl "MaxCarRig_helper" true
					cyl.parent = suspH
					tyreCyls[i] = cyl
					psc = position_script()
					psc.AddNode "rig" root
					for g = 1 to grounds.count do psc.AddNode ("g" + g as string) grounds[g]
					psc.AddTarget "rayUp" (getPropertyController ca "rayUp")
					psc.AddTarget "suspension" (getPropertyController ca "suspension")
					psc.AddTarget "travel" (getPropertyController ca "travel")
					psc.AddObject "tyreShape" cyl.baseObject
					psc.AddObject "rigCA" ca
					s = substituteString suspScript "%RAYFNS%" rayFns
					s = substituteString s "%GROUNDS%" (listText (for g = 1 to grounds.count collect ("g" + g as string)))
					s = substituteString s "%REST%" (rest as string)
					-- The contact is the bottom of the tyre collision shape (its box centre less its radius), so a
					-- wheel pivot off the tyre's centre cannot push the tyre into the ground, and a hand-fitted
					-- shape is where the tyre meets the ground.
					c = (cyl.min + cyl.max) / 2.0
					s = substituteString s "%CONTACT%" (([c.x, c.y, c.z - cyl.radius] * inv) as string)
					psc.script = s
					append later #(suspH, #position, psc)
					spinH.parent = suspH
					baseRot = (spinH.rotation.controller.value) as matrix3
					spc = rotation_script()
					spc.AddNode "sp" path
					spc.AddTarget "progress" (getPropertyController ca "progress")
					spc.AddTarget "spin" (getPropertyController ca "spin")
					spc.AddObject "rigCA" ca
					s = substituteString spinScript "%RADIUS%" ((amax 0.001 (wheelRadius wheels[i])) as string)
					s = substituteString s "%SIDE%" ((((wheelCentre wheels[i] usePivot) * inv).y) as string)
					s = substituteString s "%AXIS%" axisNames[axisK]
					s = substituteString s "%SIGN%" (axisSign as string)
					spc.script = substituteString (substituteString s "%BASE%" ("(" + baseRot as string + ")")) "%LEN%" lenText
					append later #(spinH, #rotation, spc)
					linkTo wheels[i] spinH
					-- Brakes and callipers steer with the wheel but must not spin with it.
					for n in withDescendants #(wheels[i]) where n != wheels[i] and isBrake n do linkTo n wheelHolder
				)
				-- Anything under a picked wheel (hubcaps, brakes) stays with that wheel.
				wheelParts = withDescendants picked
				bodyNodes = for n in cars where findItem wheelParts n == 0 collect n
				for n in topLevel bodyNodes do linkTo n bankH

				if mode == 3 do (
					for i = 1 to 4 do (
						c = (tyreCyls[i].min + tyreCyls[i].max) / 2.0
						append offs ([c.x, c.y, c.z - tyreCyls[i].radius] * inv)
					)
				)
			)
			linkTo bottom root

			s = substituteString (substituteString rootScript "%RAYFNS%" rayFns) "%MODE%" (mode as string)
			s = substituteString s "%GROUNDS%" (listText (for i = 1 to grounds.count collect ("g" + i as string)))
			s = substituteString s "%OFFSETS%" (listText offs)
			s = substituteString (substituteString s "%WB%" (wb as string)) "%REAR%" (rearD as string)
			s = substituteString s "%TYRES%" (if mode == 3 then "tyre1, tyre2, tyre3, tyre4" else "")
			-- The helper scripts go on only now, with every wheel and body part linked. A script put on earlier
			-- moved its helper at once (the suspension to the ground under the car, steering to the bend), and
			-- whatever was linked to it afterwards kept that as a fixed offset: wheels sat 5 cm into the road.
			for e in later do case e[2] of (
				#position: e[1].position.controller = e[3]
				#rotation: e[1].rotation.controller = e[3]
				#transform: e[1].transform.controller = e[3]
			)
			ctrl = transform_script()
			root.transform.controller = ctrl
			ctrl.AddNode "sp" path
			ctrl.AddTarget "progress" (getPropertyController ca "progress")
			ctrl.AddTarget "rayUp" (getPropertyController ca "rayUp")
			ctrl.AddObject "rigCA" ca
			if mode == 3 do for i = 1 to 4 do ctrl.AddObject ("tyre" + i as string) tyreCyls[i].baseObject
			for i = 1 to grounds.count do ctrl.AddNode ("g" + i as string) grounds[i]
			ctrl.script = s
			root
		)

		-- Puts the rig, its helpers, the aim and every car part on one layer named after the rig, and
		-- remembers each node's old layer so Remove can put it back.
		fn moveToRigLayer root = (
			local lay, nodes, h
			lay = LayerManager.getLayerFromName root.name
			if lay == undefined do lay = LayerManager.newLayerFromName root.name
			nodes = withDescendants #(root)
			h = getUserProp root "MaxCarRig_aim"
			if h != undefined do append nodes (maxOps.getNodeByHandle h)
			for n in nodes where isValidNode n do (
				setUserProp n "MaxCarRig_oldLayer" n.layer.name
				lay.addNode n
			)
		)

		-- Deletes a rig and puts the car back as it was: old parents, places, groups and layers.
		fn removeRig root = (
			local all, h, extras, oldLayer, lay, rigLayerName, moved, depths, d, p, i
			all = withDescendants #(root)
			rigLayerName = root.name
			-- Back to the layers they came from (a layer called 0 reads back as a number, hence as string).
			h = getUserProp root "MaxCarRig_aim"
			for n in all + (if h == undefined then #() else #(maxOps.getNodeByHandle h)) where isValidNode n do (
				oldLayer = getUserProp n "MaxCarRig_oldLayer"
				if oldLayer != undefined do (
					lay = LayerManager.getLayerFromName (oldLayer as string)
					if lay != undefined do lay.addNode n
				)
			)
			-- Parts hidden behind the viewport proxy show again.
			for n in all where getUserProp n "MaxCarRig_proxyHid" == true do (
				n.isHidden = false
				setUserProp n "MaxCarRig_proxyHid" false
			)
			for n in all where getUserProp n "MaxCarRig_oldParent" != undefined and getUserProp n "MaxCarRig_helper" != true do (
				h = getUserProp n "MaxCarRig_oldParent"
				n.parent = if h == 0 then undefined else maxOps.getNodeByHandle h
				-- Parts taken out of a group at build time go back into it.
				if getUserProp n "MaxCarRig_wasGroupMember" == true and n.parent != undefined and isGroupHead n.parent do
					(try (attachNodesToGroup #(n) n.parent) catch (setGroupMember n true))
			)
			-- Every part goes back to where it was before the rig (the car's own spot, usually 0,0,0), parents
			-- first so children are not moved twice. Rigs built before 0.13.1 have no record and stay put.
			moved = for n in all where isValidNode n and getUserProp n "MaxCarRig_oldTM" != undefined collect n
			depths = for n in moved collect (d = 0; p = n.parent; while p != undefined do (d += 1; p = p.parent); d)
			with animate off for d = 0 to (if depths.count == 0 then -1 else amax depths) do
				for i = 1 to moved.count where depths[i] == d do moved[i].transform = execute ((getUserProp moved[i] "MaxCarRig_oldTM") as string)
			-- Delete the scripted nodes before the nodes their scripts read (aim, old path helper),
			-- or Max re-evaluates a script whose target has gone and throws errors.
			extras = #()
			for k in #("MaxCarRig_aim", "MaxCarRig_path") do (
				h = getUserProp root k
				if h != undefined do append extras (maxOps.getNodeByHandle h)
			)
			clearSelection()
			delete (for n in all where isValidNode n and getUserProp n "MaxCarRig_helper" == true collect n)
			delete root
			for n in extras where isValidNode n do delete n
			LayerManager.deleteLayerByName rigLayerName
		)

		-- PART 6. The dialog's controls.
		-- One width scale throughout so edges line up: 500 full width outside groups, 488 inside a group, and
		-- columns (across:2 / across:3) a few pixels under their share so neighbours never touch.
		-- Layout (fix16, after the approved v2 mockup): short labels with the help in tooltips, small buttons in
		-- rows of six under each list, the selected car's settings on one line, and a build strip at the bottom.
		-- Rows of small buttons use across:6 (cells about 81 wide, buttons 76) so their edges line up panel to panel.
		button btnGuide "Guide" width:76 height:22 align:#right offset:[0,2] tooltip:"How to name and set up the cars, step by step."
		-- Cars: Detect lists every car not rigged yet, each with its parts. Fix a part by dragging it onto
		-- another (the two swap) or by picking it in the scene, then build the selected car or all of them.
		group "Cars"
		(
			label lblCarsHint "Ctrl/Shift+click picks several" align:#left width:160 across:3 offset:[0,6]
			button btnAuto "Detect" width:150 height:24 align:#right \
				tooltip:"Finds every car not rigged yet by name, and lists splines named PATH. Several cars: give each car's parts one prefix (RED_BODY, RED_FRONT_LEFT, RED_CAR_PATH) or one number (BODY_2, FRONT_LEFT_2, CAR_PATH_2)."
			button btnCar "Add selected" width:150 height:24 align:#right \
				tooltip:"Adds the objects selected in the viewport as one car. Wheels inside it are found by name; pick the rest in the list."
			dotNetControl tv "System.Windows.Forms.TreeView" width:488 height:132 offset:[0,4]
			pickbutton pbSlot "Pick part" width:76 height:24 across:6 offset:[0,4] tooltip:"Select a part in the list, then pick its object in the viewport."
			button btnClearSlot "Clear part" width:76 height:24 offset:[0,4] tooltip:"Empties the selected part of the car."
			button btnDelCar "Remove car" width:76 height:24 offset:[0,4] \
				tooltip:"Takes the selected car (or every Ctrl/Shift-picked car) off the list. Rigs stay in the scene."
			label lblBottom "BOTTOM:" align:#right offset:[0,8]
			-- BOTTOM is where the car meets the ground: the lowest point of the tyres, centred under the car.
			pickbutton pbBottom "Pick" width:76 height:24 offset:[0,4] \
				tooltip:"Set BOTTOM: select the car in the list, then pick the helper (or any object) that marks the bottom of the car."
			button btnMakeBottom "Make" width:76 height:24 offset:[0,4] \
				tooltip:"Makes a BOTTOM helper at the bottom of the selected car's tyres and selects it, so you can move it before building."
		)
		-- Settings for the car selected in the list, or for every picked car (Ctrl+click, Shift+click), on one line.
		-- Each car has its own colour (the swatch in the list) and its rig is drawn in it. ID is the car's Object ID
		-- for MultiMatte. Speed and Frames are used when the car is built (like Set run from speed); a built rig
		-- changes at once.
		group "Selected car"
		(
			colorpicker cpCar "" color:(color 255 91 35) modal:false width:80 height:20 across:5 align:#left offset:[0,2] enabled:false \
				tooltip:"The car's colour. Its rig (rectangle, BOTTOM, helpers, tyre outlines, proxy) is drawn in it."
			spinner spMatte "ID" type:#integer range:[0, 999, 0] fieldwidth:40 align:#right offset:[0,4] enabled:false \
				tooltip:"Matte ID: the car's Object ID (G-Buffer) for MultiMatte. 0 = none. The tool's MultiMatte elements follow."
			spinner spCarSpeed "Speed" range:[0, 500, 0] fieldwidth:40 align:#right offset:[0,4] enabled:false \
				tooltip:"Cruise speed. 0 = fit the timeline. Used when the car is built; a built car's rig changes at once (its last Progress key moves)."
			dropdownlist ddCarUnit items:#("km/h", "mph", "m/s") selection:2 width:64 align:#right offset:[0,2] enabled:false \
				tooltip:"Speed unit."
			spinner spCarFrames "Frames" type:#integer range:[0, 1000000, 0] fieldwidth:44 align:#right offset:[0,4] enabled:false \
				tooltip:"Run frames at the scene's frame rate. 0 = until the car reaches the end of its spline. Short of the spline: the car stops part way. Past its end: the car arrives early and waits."
		)
		-- Paths: the list shows each path's length and its cars. Detect fills it with splines named PATH.
		-- One path: every car drives it. Several: the cars are shuffled and dealt out in turn (an even share each).
		group "Paths"
		(
			listbox lbPaths height:4 width:488
			button btnPathAdd "+" width:76 height:24 across:6 offset:[0,2] \
				tooltip:"Adds the splines selected in the viewport to the list."
			button btnPathDel "-" width:76 height:24 offset:[0,2] \
				tooltip:"Takes the highlighted path off the list (the spline stays in the scene)."
			button btnPathFind "Find" width:76 height:24 offset:[0,2] \
				tooltip:"Lists every spline with PATH in its name (PATH1, PATH_2, CAR PATH...). Detect does this too."
			button btnPaths "Place cars" width:76 height:24 offset:[0,2] \
				tooltip:"Puts the cars on the listed paths. One path: every car drives it. Several: cars are spread over them at random, evenly. With splines selected and none listed, the selection is used."
			button btnStarts "Random starts" width:76 height:24 offset:[0,2] \
				tooltip:"Gives the picked cars (or all cars) a random start point along the path they have now, without changing paths. Built rigs move at once."
			button btnSpread "Shuffle" width:76 height:24 offset:[0,2] \
				tooltip:"Deals the cars out over the listed paths again, in a new random order."
			checkbox cbSpreadBuilt "Built rigs too" checked:true across:3 offset:[0,4] \
				tooltip:"Place cars and Shuffle also move cars that are already rigged (each rig is rebuilt, settings and keys kept)."
			checkbox cbSpreadGap "Random starts" checked:true offset:[0,4] \
				tooltip:"Place cars also gives each car a random start point along its path."
			label lblPathsGap "" offset:[0,4]
		)
		-- Ground for every car built from here: the meshes the tyres ride on (Include) or the ones to ignore (Exclude).
		group "Ground"
		(
			radiobuttons rbGround labels:#("Include", "Exclude") columns:2 align:#left across:2 offset:[0,2]
			spinner spRay "Ray start" range:[0, 1e6, 200] type:#worldunits fieldwidth:60 align:#right \
				tooltip:"How far above the spline the ground rays start. Raise it if the road sits above the spline."
			listbox lbGround height:3 width:488 offset:[0,4]
			button btnGroundAdd "+" width:76 height:24 across:6 offset:[0,2] tooltip:"Adds the objects selected in the viewport."
			button btnGroundDel "-" width:76 height:24 offset:[0,2] tooltip:"Takes the highlighted object off the list."
			button btnGroundClear "Clear" width:76 height:24 offset:[0,2] tooltip:"Empties the list."
			label lblGroundGap1 ""
			label lblGroundGap2 ""
			label lblGroundGap3 ""
		)
		group "Options"
		(
			dropdownlist ddCentre "Wheel centre" items:#("Pivot point", "Tyre centre") width:240 across:2 \
				tooltip:"Where each wheel turns: its pivot, or the middle of the tyre."
			dropdownlist ddFwd "Car front faces" items:#("+X", "-X", "+Y", "-Y") width:240 \
				tooltip:"The world direction the car's nose points. With four wheels found, the wheels decide."
			spinner spAhead "Look ahead" range:[0, 1e6, 100] type:#worldunits fieldwidth:56 across:3 offset:[0,6] \
				tooltip:"How far ahead along the spline the car aims. More is smoother, less follows bends tighter."
			spinner spSteer "Max steer" range:[0, 89, 35] fieldwidth:44 offset:[0,6] tooltip:"Most the front wheels turn, in degrees."
			spinner spBank "Bank" range:[-500, 500, 70] fieldwidth:44 offset:[0,6] tooltip:"Body lean in turns, degrees per g."
		)
		-- The build strip: mode, Build (the main action, tallest), Refresh and Remove, then rig and viewport ticks.
		-- All cars (advanced) makes the three buttons act on every car or rig. Proxies stand in for the cars in the
		-- viewports (renders use the real car); Fast preview drops every rig's Collision detail to 4.
		group "Build"
		(
			radiobuttons rbMode labels:#("Simple", "Body", "Per wheel") columns:3 align:#left default:2 across:2 offset:[0,2]
			checkbox cbAllCars "All cars" align:#right offset:[0,2] \
				tooltip:"Advanced: Build, Refresh and Remove act on every car in the list or rig in the scene, not just the selected one."
			button btnBuild "Build" width:158 height:36 across:3 offset:[0,4] align:#left \
				tooltip:"Builds the selected car (Simple: rides the spline; Body: one BOTTOM on the ground; Per wheel: each wheel on the ground)."
			button btnRefresh "Refresh" width:158 height:36 offset:[0,4] align:#center \
				tooltip:"Rebuilds the selected rig with the current tool, keeping its settings, keys and mode."
			button btnRemove "Remove" width:158 height:36 offset:[0,4] align:#right \
				tooltip:"Deletes the selected rig and puts the car back where it was."
			checkbox cbRigLayer "Own layers" checked:true across:3 offset:[0,4] tooltip:"Each rig and its car go on a layer of their own."
			checkbox cbProxy "Proxies" checked:false offset:[0,4] \
				tooltip:"Every rig shows a simple car shape with cylinder wheels instead of the real car (renders use the real car). Each rig can choose for itself on its Car Rig modifier (display panel)."
			checkbox cbFast "Fast preview" offset:[0,4] \
				tooltip:"Sets every rig's Collision detail to 4 for quicker playback and keeps the old value. Untick before rendering or baking."
		)
		label lblCarFps "" align:#left width:500 offset:[0,2]
		-- PART 7. Rig records and watchers.

		-- Build stores what each rig was built from on the rig itself, so Refresh can rebuild it the same way.
		-- Handles are written as "n12_15_0" (a leading letter keeps getUserProp from reading it as a number).
		fn handlesText nodes = (
			local s = "n"
			for i = 1 to nodes.count do s += (if i > 1 then "_" else "") + (if isValidNode nodes[i] then nodes[i].handle else 0) as string
			s
		)
		fn nodesFrom txt = (
			local parts = filterString ((txt as string) + "") "n_"
			for h in parts collect maxOps.getNodeByHandle (h as integer)
		)
		-- Reads a user property as raw text (getUserProp would try to turn "n12_15" into a value).
		fn rawProp node key = (
			local hit = undefined, p
			for l in filterString (getUserPropBuffer node) "\r\n" where hit == undefined do (
				p = findString l "="
				if p != undefined and trimRight (trimLeft (substring l 1 (p - 1))) == key do hit = trimLeft (substring l (p + 1) -1)
			)
			hit
		)
		-- Writes what the rig was built from onto the rig root (read back by Refresh and Change).
		fn saveBuildInfo root cars path grounds bottom fwdIndex mode wheels usePivot useLayer = (
			setUserProp root "MaxCarRig_inCars" (handlesText cars)
			setUserProp root "MaxCarRig_inPath" (handlesText #(path))
			setUserProp root "MaxCarRig_inGrounds" (handlesText grounds)
			setUserProp root "MaxCarRig_inBottom" (handlesText #(bottom))
			setUserProp root "MaxCarRig_inWheels" (handlesText wheels)
			setUserProp root "MaxCarRig_inMode" mode
			setUserProp root "MaxCarRig_inFwd" fwdIndex
			setUserProp root "MaxCarRig_inPivot" usePivot
			setUserProp root "MaxCarRig_inLayer" useLayer
		)
		-- The Car Rig modifier's settings on a rig root.
		fn rigParams root = (
			local m = (for x in root.modifiers where classOf x == EmptyModifier collect x)[1]
			if m == undefined then undefined else custAttributes.get m 1
		)

		-- (After rigParams: a rollout function can only call functions defined above it.)
		-- Viewport proxy: a simple car shape (a lower body and a cabin, sized from the car body's own box) and a
		-- 12-sided cylinder for each tyre (from the tyre outlines), drawn in the car's colour. They ride with the
		-- rig (body on the bank helper, wheels on the suspension) and never render. While the proxy is on, the real
		-- car parts are hidden in the viewports and shown again for renders by two callbacks saved in the scene.
		fn makeProxy root = (
			local all, old, bank, frame, parts, bb, lo, hi, L, W, H, cy, lower, cabin, w, c, made = #()
			all = withDescendants #(root)
			old = for n in all where getUserProp n "MaxCarRig_proxy" == true collect n
			if old.count > 0 do delete old
			all = withDescendants #(root)
			bank = (for n in all where getUserProp n "MaxCarRig_helper" == true and matchPattern n.name pattern:"*_CarRig_Bank*" collect n)[1]
			frame = if bank != undefined then bank else root
			parts = for n in withDescendants #(frame) where n != frame and superClassOf n == GeometryClass and getUserProp n "MaxCarRig_helper" != true collect n
			for n in parts do (
				bb = nodeGetBoundingBox n frame.transform
				if lo == undefined then (lo = bb[1]; hi = bb[2])
				else (
					lo = [amin lo.x bb[1].x, amin lo.y bb[1].y, amin lo.z bb[1].z]
					hi = [amax hi.x bb[2].x, amax hi.y bb[2].y, amax hi.z bb[2].z]
				)
			)
			if lo != undefined do (
				L = hi.x - lo.x
				W = hi.y - lo.y
				H = hi.z - lo.z
				cy = (lo.y + hi.y) / 2.0
				-- The frame's X axis is the car's front: the cabin sits a little back from the middle.
				lower = Box width:L length:(W * 0.96) height:(H * 0.5)
				lower.transform = (transMatrix [(lo.x + hi.x) / 2.0, cy, lo.z + H * 0.05]) * frame.transform
				cabin = Box width:(L * 0.42) length:(W * 0.82) height:(H * 0.45)
				cabin.transform = (transMatrix [lo.x + L * 0.47, cy, lo.z + H * 0.55]) * frame.transform
				convertToMesh lower
				attach lower cabin
				lower.name = uniqueName (root.name + "_Proxy")
				lower.parent = frame
				append made lower
			)
			for cyl in all where classOf cyl == CylGizmo and isValidNode cyl.parent do (
				w = Cylinder radius:cyl.radius height:cyl.height sides:12 heightsegs:1 capsegs:1 smooth:true
				w.transform = cyl.transform
				c = (cyl.min + cyl.max) / 2.0
				w.pos += c - (w.min + w.max) / 2.0
				w.name = uniqueName (root.name + "_ProxyWheel")
				w.parent = cyl.parent
				append made w
			)
			for n in made do (
				n.renderable = false
				n.wirecolor = root.wirecolor
				setUserProp n "MaxCarRig_helper" true
				setUserProp n "MaxCarRig_proxy" true
			)
			if made.count > 0 do try (root.layer.addNode made) catch (for n in made do root.layer.addNode n)
			made
		)
		-- Shows the real car again for renders: saved in the scene, so it works on any PC and render node.
		fn installRenderSwap = (
			callbacks.removeScripts id:#MaxCarRigProxy
			callbacks.addScript #preRender "for o in objects where getUserProp o \"MaxCarRig_proxyHid\" == true do o.isHidden = false" id:#MaxCarRigProxy persistent:true
			callbacks.addScript #postRender "for o in objects where getUserProp o \"MaxCarRig_proxyHid\" == true do o.isHidden = true" id:#MaxCarRigProxy persistent:true
		)
		-- Turns one rig's proxy on or off (made first if the rig has none). Returns how many proxy objects it has.
		fn setRigProxy root state = (
			local all, prox, parts, ca
			if not isValidNode root do return 0
			all = withDescendants #(root)
			prox = for n in all where getUserProp n "MaxCarRig_proxy" == true collect n
			if state and prox.count == 0 do prox = makeProxy root
			if prox.count == 0 do state = false
			parts = for n in withDescendants #(root) where superClassOf n == GeometryClass and getUserProp n "MaxCarRig_helper" != true collect n
			for n in prox do n.isHidden = not state
			for n in parts do (
				n.boxmode = false
				if state then (
					if not n.isHidden do (
						n.isHidden = true
						setUserProp n "MaxCarRig_proxyHid" true
					)
				) else if getUserProp n "MaxCarRig_proxyHid" == true do (
					n.isHidden = false
					setUserProp n "MaxCarRig_proxyHid" false
				)
			)
			ca = rigParams root
			if ca != undefined do try (ca.proxyOn = state) catch ()
			if state do installRenderSwap()
			prox.count
		)
		-- The Car Rig modifier's Viewport proxy box calls this with its own settings.
		fn proxyFromCA ca state = (
			local r = (for o in shapes where getUserProp o "MaxCarRig" == true and rigParams o == ca collect o)[1]
			if r != undefined do undo "Car rig proxy" on (setRigProxy r state)
		)


		-- Keep speed: when a spline's length changes, the rig's Progress keys are stretched by the same amount, so
		-- the speed stays the same and any keys edited in the Curve Editor keep their shape. Max also fires change
		-- events when nothing really changed (selecting things, opening panels), so the length is compared first.
		-- Editing the Progress keys by hand (Curve Editor, Auto Key) turns Keep speed off, so a later spline edit
		-- cannot change them, and says so on the status bar. Each redraw compares every Keep speed rig's keys with
		-- a snapshot; the rig's own re-timing updates the snapshot so it is not taken for a hand edit.
		fn progressSig ca = (
			local c = getPropertyController ca "progress"
			if c == undefined then "" else (for k in c.keys collect #(k.time, k.value)) as string
		)
		fn checkSpeedKeys = (
			local s
			global MaxCarRig_rigCAs
			if MaxCarRig_rigCAs != undefined do for e in MaxCarRig_rigCAs do try (
				if not e[1].speedLocked then e[2] = undefined
				else (
					s = progressSig e[1]
					if e[2] == undefined then e[2] = s
					else if s != e[2] do (
						e[2] = undefined
						undo off e[1].speedLocked = false
						displayTempPrompt "Car Rig: Progress keys edited by hand, so Keep speed is now off. Press Set run from speed to turn it back on." 10000
					)
				)
			) catch ()
		)
		fn stretchProgress ca ratio = (
			local c, n, t0, k
			c = getPropertyController ca "progress"
			n = if c == undefined then 0 else c.keys.count
			if n >= 2 do (
				t0 = c.keys[1].time
				-- move keys from the far end when stretching and from the near end when shrinking, so none pass another
				for i in (if ratio > 1.0 then (for j = n to 2 by -1 collect j) else (for j = 2 to n collect j)) do (
					k = c.keys[i]
					k.time = t0 + (k.time - t0) * ratio
				)
				if c.keys[n].time > animationRange.end do animationRange = interval animationRange.start c.keys[n].time
			)
		)

		-- Edits to a rig's spline or ground are picked up at once: the stored spline table, speed plan and
		-- ground grid for that object are dropped (rebuilt on the next frame), and rigs with Keep speed on get
		-- their Progress keys stretched to the new spline length. Watchers are set up for every rig in the scene
		-- when the tool opens and when a rig is built or refreshed.
		fn onSplineChanged sp = (
			local i, ca, len, oldLen
			global MaxCarRig_splines5, MaxCarRig_plans2, MaxCarRig_lens, MaxCarRig_rigCAs
			if MaxCarRig_splines5 != undefined do for i = MaxCarRig_splines5.count to 1 by -1 where MaxCarRig_splines5[i][1] == sp do deleteItem MaxCarRig_splines5 i
			if MaxCarRig_plans2 != undefined do for i = MaxCarRig_plans2.count to 1 by -1 where MaxCarRig_plans2[i][1] == sp do deleteItem MaxCarRig_plans2 i
			if MaxCarRig_lens == undefined do MaxCarRig_lens = #()
			len = curveLength sp 1
			for e in MaxCarRig_lens where e[1] == sp do (oldLen = e[2]; e[2] = len)
			if oldLen == undefined then append MaxCarRig_lens #(sp, len)
			else if oldLen > 0.0 and abs (len - oldLen) > oldLen * 1e-6 do
				for r in objects where getUserProp r "MaxCarRig" == true do (
					ca = rigParams r
					if ca != undefined and ca.pathHandle == sp.handle and (try (ca.speedLocked) catch (false)) do (
						stretchProgress ca (len / oldLen)
						if MaxCarRig_rigCAs != undefined do for e in MaxCarRig_rigCAs where e[1] == ca do e[2] = progressSig ca
					)
				)
		)
		fn onGroundChanged g = (
			local i
			global MaxCarRig_grids, MaxCarRig_grids2, MaxCarRig_rayMemo
			if MaxCarRig_grids != undefined do for i = MaxCarRig_grids.count to 1 by -1 where MaxCarRig_grids[i][1] == g do deleteItem MaxCarRig_grids i
			if MaxCarRig_grids2 != undefined do for i = MaxCarRig_grids2.count to 1 by -1 where MaxCarRig_grids2[i][1] == g do deleteItem MaxCarRig_grids2 i
			MaxCarRig_rayMemo = undefined
		)
		fn watchRigs = (
			local splines = #(), grounds = #(), h, ca
			global MaxCarRig_onSpline, MaxCarRig_onGround, MaxCarRig_lens, MaxCarRig_rigCAs, MaxCarRig_onRedraw
			MaxCarRig_onSpline = onSplineChanged
			MaxCarRig_onGround = onGroundChanged
			deleteAllChangeHandlers id:#MaxCarRigWatch
			for r in objects where getUserProp r "MaxCarRig" == true do (
				h = rawProp r "MaxCarRig_inPath"
				if h != undefined do for n in nodesFrom h where isValidNode n and findItem splines n == 0 do append splines n
				h = rawProp r "MaxCarRig_inGrounds"
				if h != undefined do for n in nodesFrom h where isValidNode n and findItem grounds n == 0 do append grounds n
			)
			MaxCarRig_lens = for sp in splines collect #(sp, curveLength sp 1)
			MaxCarRig_rigCAs = for r in objects where getUserProp r "MaxCarRig" == true and (ca = rigParams r) != undefined collect #(ca, undefined)
			if MaxCarRig_onRedraw != undefined do unRegisterRedrawViewsCallback MaxCarRig_onRedraw
			MaxCarRig_onRedraw = checkSpeedKeys
			registerRedrawViewsCallback MaxCarRig_onRedraw
			if splines.count > 0 do (
				when geometry splines changes id:#MaxCarRigWatch handleAt:#redrawViews sp do MaxCarRig_onSpline sp
				when transform splines changes id:#MaxCarRigWatch handleAt:#redrawViews sp do MaxCarRig_onSpline sp
			)
			if grounds.count > 0 do
				when geometry grounds changes id:#MaxCarRigWatch handleAt:#redrawViews g do MaxCarRig_onGround g
		)

		-- Greys out the ground and wheel controls in Simple mode.
		fn refreshUI = (
			local full = rbMode.state > 1
			for c in #(rbGround, lbGround, btnGroundAdd, btnGroundDel, btnGroundClear, spRay, ddCentre, \
				spAhead, spSteer, spBank) do c.enabled = full
			lbGround.items = for g in groundList where isValidNode g collect g.name
		)
		-- Fills the Edit rig panel from the rig it is following.
		fn showEditRig = (
			global MaxCarRig_editRoot
			local r = MaxCarRig_editRoot, lblEdit, lbEditGround, ca, md
			-- The panel's controls live on the Edit rig panel, which may not be added yet.
			if MaxCarRig_Change == undefined or not MaxCarRig_Change.open do return undefined
			lblEdit = MaxCarRig_Change.lblEdit
			lbEditGround = MaxCarRig_Change.lbEditGround
			if isValidNode r and getUserProp r "MaxCarRig" == true and rawProp r "MaxCarRig_inCars" != undefined then (
				lblEdit.text = "Changing: " + r.name + (if getUserProp r "MaxCarRig_inMode" == 1 then "  (Simple mode does not use ground)" else "")
				lbEditGround.items = for n in nodesFrom (rawProp r "MaxCarRig_inGrounds") where isValidNode n collect n.name
				md = getUserProp r "MaxCarRig_inMode"
				MaxCarRig_Change.rbEditMode.state = if isKindOf md Integer and md >= 1 and md <= 3 then md else 2
				ca = rigParams r
				if ca != undefined do (
					MaxCarRig_Change.spOffSide.value = try (ca.offSide) catch (0.0)
					MaxCarRig_Change.spOffFwd.value = try (ca.offFwd) catch (0.0)
					MaxCarRig_Change.spOffZ.value = try (ca.offZ) catch (0.0)
				)
			) else (
				MaxCarRig_editRoot = undefined
				lblEdit.text = "No rig selected"
				lbEditGround.items = #()
			)
		)
		-- Selection callback: the Change group follows the last rig selected.
		fn onSelChanged = (
			global MaxCarRig_editRoot
			local r = (for o in selection where getUserProp o "MaxCarRig" == true collect o)[1]
			if r != undefined do MaxCarRig_editRoot = r
			showEditRig()
		)

		-- PART 8. Button handlers. Long jobs (Build, Refresh, Change) are further down.

		on MaxCarRig_UI open do (
			-- Rays start 2 m above the spline whatever the scene units (200 units was only 20 cm in a mm scene).
			spRay.value = units.decodeValue "2m"
			watchRigs()
			-- Re-reading the modifier definition brings rigs built with older versions up to date (new panels).
			paramsCA()
			global MaxCarRig_onSel
			MaxCarRig_onSel = onSelChanged
			callbacks.removeScripts id:#MaxCarRigSel
			callbacks.addScript #selectionSetChanged "MaxCarRig_onSel()" id:#MaxCarRigSel
			onSelChanged()
			for t in #(#root, #aim, #steer, #bank, #spin) do case t of (
				#root: rootScript = substituteString rootScript "%SPLINEFNS%" splineFns
				#aim: aimScript = substituteString aimScript "%SPLINEFNS%" splineFns
				#steer: steerScript = substituteString steerScript "%SPLINEFNS%" splineFns
				#bank: bankScript = substituteString bankScript "%SPLINEFNS%" splineFns
				#spin: spinScript = substituteString spinScript "%SPLINEFNS%" splineFns
			)
			spAhead.value = units.decodeValue "4m"
			tv.AllowDrop = true
			tv.HideSelection = false
			tv.ItemHeight = 22
			tv.Font = dotNetObject "System.Drawing.Font" "Segoe UI" 9
			try (tv.BackColor = uiColour #window; tv.ForeColor = uiColour #windowText) catch (
				try (tv.BackColor = uiColour #background; tv.ForeColor = uiColour #text) catch ())
			logLine ("Opened tool v" + toolVersion + " (" + toolBuild + "). Max version " + ((maxVersion())[1] as string) + ", log: " + logPath)
			refreshUI()
		)
		on rbMode changed s do (
			logLine ("Mode " + modeNames[s])
			refreshUI()
		)
		on rbGround changed s do logLine ("Ground " + groundNames[s])

		-- Auto detect finds the parts by name: FRONT_LEFT, FRONT_RIGHT, BACK_LEFT, BACK_RIGHT (or REAR_),
		-- BODY, CAR PATH and CAR SURFACE. Spaces, dashes and upper or lower case do not matter.
		-- A clone's number is ignored (FRONT_LEFT001, BODY_2), so a copied car is found by the same names.
		fn rawTag n = toUpper (substituteString (substituteString n.name " " "_") "-" "_")
		fn tagOf n = (
			local t = rawTag n, k
			k = t.count
			while k > 1 and findString "0123456789" t[k] != undefined do k -= 1
			while k > 1 and t[k] == "_" do k -= 1
			substring t 1 k
		)
		-- Naming several cars: the parts of one car share a name before the part (RED_BODY, RED_FRONT_LEFT,
		-- RED_CAR_PATH) or a number after it (BODY_2, FRONT_LEFT_2, CAR_PATH_2; clones get BODY001, FRONT_LEFT001).
		-- Returns that car key ("RED#", "#2", "#" for plain names), or undefined if the name is not one of tags.
		-- Only long names take a prefix: FL, RR and the like stay exact so ordinary meshes are not mistaken.
		fn carKey n tags = (
			local t = tagOf n, raw = rawTag n, num, hit = undefined, best = 0
			num = substituteString (substring raw (t.count + 1) -1) "_" ""
			for g in tags where g.count > best do (
				if t == g then (hit = ""; best = g.count)
				else if g.count > 2 and t.count > g.count + 1 and substring t (t.count - g.count) -1 == "_" + g do (
					hit = substring t 1 (t.count - g.count - 1)
					best = g.count
				)
			)
			if hit == undefined then undefined else hit + "#" + num
		)
		-- With several cars in the scene: parts already in a rig are skipped, then parts in pool win (the
		-- selection, or the car found), then parts with the car's key, then exact names over numbered ones,
		-- then the nearest to centre.
		fn findTagged tags pool:#() centre:undefined key:undefined = (
			local best = undefined, bestKey, k, nk
			for n in objects where (nk = carKey n tags) != undefined and not inRig n do (
				k = #((if findItem pool n != 0 then 0 else 1) * 2 + (if key != undefined and nk == key then 0 else 1), (if findItem tags (rawTag n) != 0 then 0 else 1), (if centre == undefined then 0.0 else distance n.center centre))
				if best == undefined or k[1] < bestKey[1] or (k[1] == bestKey[1] and (k[2] < bestKey[2] or (k[2] == bestKey[2] and k[3] < bestKey[3]))) do (
					best = n
					bestKey = k
				)
			)
			best
		)
		-- Forgets the car, its wheels and its BOTTOM, so the next car starts clean (after a build, or before
		-- Auto detect and Use selection as car). Spline and ground stay: cars often share them.
		fn resetCar = (
			carNodes = #()
			wheelNodes = #(undefined, undefined, undefined, undefined)
			bottomNode = undefined
		)

		fn doGuide = say ( \
			"How it works: the car follows a spline. Progress (0 to 100%) says how far along it is.\n" + \
			"The rig looks down from the spline to find the ground. BOTTOM marks where the car touches it.\n\n" + \
			"1. Name the parts: BODY, FRONT_LEFT, FRONT_RIGHT, BACK_LEFT, BACK_RIGHT.\n" + \
			"    Several cars: one prefix each (CAR1_BODY, CAR2_BODY). Splines: PATH in the name.\n" + \
			"    Ground: CAR SURFACE (optional; with none, whatever is under the paths is used).\n\n" + \
			"2. Press Detect. Missing parts show in orange. Drag one part onto another to swap them.\n\n" + \
			"3. Pick a mode: Simple (spline only), Body (sits on the ground) or Per wheel (rolls up kerbs).\n\n" + \
			"4. Press Build (tick All cars for every car), then play.\n\n" + \
			"5. Speed: select a car and type a speed under Selected car.\n\n" + \
			"6. Edited the road? Select the rig and press Refresh ground. It is quick: nothing is rebuilt.\n\n" + \
			"7. Traffic: pick a spline, tick built cars, set Copies and Spacing, press Make copies.\n" + \
			"    Copies are instances, so they keep the scene light.\n\n" + \
			"8. Everything else about one car is on its rig rectangle's Car Rig modifier.\n\n" + \
			"9. For smooth playback or Vantage, bake.\n\n" + \
			"Something wrong? Open the log and send it. The full guide is docs/guide.md.") title:("V1 Simple Car Rig " + toolVersion + " - Setup guide")

		-- Every object named CAR SURFACE..., CAR SURFACE001, CAR SURFACE_02 and so on, plus everything inside them,
		-- becomes the ground list (Include). Returns the named objects; an empty result leaves the list alone.
		fn findSurfaces = (
			local surfs = for n in objects where (matchPattern (tagOf n) pattern:"CAR_SURFACE*" or tagOf n == "SURFACE") and not inRig n collect n
			if surfs.count > 0 do (
				groundList = #()
				for g in withDescendants surfs where geoFilt g and findItem groundList g == 0 and not inRig g do append groundList g
				rbGround.state = 1
			)
			surfs
		)
		-- Finds one car's parts by name and fills the dialog with them. sel: the car to prefer (the selection, or one
		-- car's BODY for Build all cars). nearestPath: take the CAR PATH whose start is nearest this car (Build all
		-- cars, so each car drives the spline it sits on). Returns #(found, missing) for the report.
		fn detectCar sel nearestPath:false newBottom:true = (
			local body, w, surf, surfs, found = #(), missing = #(), i, bb, centre, used, d, best, key
			local cornerNames = #("FL", "FR", "RL", "RR"), pathTags = #("CAR_PATH", "PATH")

			resetCar()
			body = findTagged #("BODY", "CAR_BODY") pool:sel
			key = if body == undefined then undefined else carKey body #("BODY", "CAR_BODY")
			if body != undefined then (
				carNodes = withDescendants #(body)
				append found ("car " + body.name + " (" + carNodes.count as string + " parts)")
			) else append missing "BODY"

			-- Wheels inside this car win, then wheels named for it (RED_FRONT_LEFT for RED_BODY), then the nearest.
			centre = if carNodes.count > 0 then (bb = bboxOf carNodes; (bb[1] + bb[2]) / 2) else undefined
			for i = 1 to 4 do (
				w = findTagged wheelTags[i] pool:carNodes centre:centre key:key
				if w != undefined then (
					wheelNodes[i] = w
					append found (cornerNames[i] + " " + w.name)
				) else append missing wheelTags[i][1]
			)

			-- A selected spline wins, then one named for this car (RED_CAR_PATH, CAR_PATH_2), then (Build all cars)
			-- the one whose start is nearest, then one no rig drives yet, then any (cars can share one spline).
			used = for r in objects where getUserProp r "MaxCarRig" == true and rawProp r "MaxCarRig_inPath" != undefined collect (nodesFrom (rawProp r "MaxCarRig_inPath"))[1]
			w = undefined
			for n in objects where w == undefined and shapeFilt n and findItem sel n != 0 and carKey n pathTags != undefined do w = n
			if key != undefined do for n in objects where w == undefined and shapeFilt n and not inRig n and carKey n pathTags == key do w = n
			if w == undefined and nearestPath and centre != undefined do (
				best = 1e30
				for n in objects where shapeFilt n and carKey n pathTags != undefined and not inRig n do (
					d = try (distance [centre.x, centre.y, 0] ((in coordsys world getKnotPoint n 1 1) * [1, 1, 0])) catch (1e30)
					if d < best do (best = d; w = n)
				)
			)
			for n in objects where w == undefined and shapeFilt n and findItem used n == 0 and carKey n pathTags != undefined do w = n
			if w == undefined do w = findTagged pathTags
			if w != undefined and shapeFilt w then (
				pathShape = w
				append found ("path " + w.name)
			) else append missing "CAR PATH"

			surfs = findSurfaces()
			if surfs.count > 0 then append found ("ground " + names surfs + " (" + groundList.count as string + " meshes)")
			else append missing "CAR SURFACE"

			-- BOTTOM is looked up by the tool's own helper name only: cars often have a mesh called "bottom".
			-- Only a free one under this car counts; another car's BOTTOM is left alone, rigged or only listed.
			-- Removed rigs leave their BOTTOMs behind and park the cars at the same spot, so several cars can
			-- sit over one old BOTTOM: the first car listed keeps it and the nearest one wins.
			w = undefined
			if carNodes.count > 0 do (
				bb = bboxOf carNodes
				centre = (bb[1] + bb[2]) / 2.0
				used = #()
				for e in MaxCarRig_UI.carList where isValidNode e[1][6] and findItem carNodes e[1][1] == 0 do append used e[1][6]
				best = 1e30
				for n in objects where matchPattern n.name pattern:"CarRig_BOTTOM*" and findItem carNodes n == 0 and findItem used n == 0 and not inRig n \
					and n.pos.x >= bb[1].x and n.pos.x <= bb[2].x and n.pos.y >= bb[1].y and n.pos.y <= bb[2].y do (
					d = distance [centre.x, centre.y, 0] [n.pos.x, n.pos.y, 0]
					if d < best do (best = d; w = n)
				)
			)
			if w == undefined and carNodes.count > 0 and newBottom do undo "Create BOTTOM" on (w = makeBottom carNodes wheels:wheelNodes)
			if w != undefined do (
				bottomNode = w
				append found ("BOTTOM " + w.name)
			)

			-- Per wheel with four wheels and ground; a car without them cannot use it, so it drops to Body.
			if (for x in wheelNodes where isValidNode x collect x).count == 4 and groundList.count > 0 then rbMode.state = 3
			else if rbMode.state == 3 do rbMode.state = 2
			refreshUI()
			logLine ("Auto detect. Found: " + listText found + " | missing: " + listText missing)
			#(found, missing)
		)

		-- Bakes a copy: instance copies of every car part (geometry shared, so they stay light), keyed on every
		-- frame of the range, on their own layer. The live rig is left as it was and hidden, so its scripts cost
		-- nothing during playback. Unhide it to change things and bake again.
		fn bakeCopy = (
			local root, all, parts, srcs, copies, depths, order, d, maxD, frames, cancelled, fromT, toT, lay, layerName, h, aimH, n
			root = (for o in selection where getUserProp o "MaxCarRig" == true collect o)[1]
			if root == undefined then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else if askYes "Bake a copy of this car to keys on every frame?\n\nThe copy goes on its own layer and the live rig is hidden. Unhide the rig to change it and bake again." title:"Car Rig" do (
				all = withDescendants #(root)
				h = getUserProp root "MaxCarRig_aim"
				aimH = if h == undefined then undefined else maxOps.getNodeByHandle h
				-- Car parts only: no rig root, rig helpers or BOTTOM marker.
				parts = for x in all where x != root and getUserProp x "MaxCarRig_helper" != true and not matchPattern x.name pattern:"CarRig_BOTTOM*" collect x
				-- Outside a custom range the copy holds its first and last baked positions.
				fromT = if MaxCarRig_Bake.rbBakeRange.state == 2 then (amin MaxCarRig_Bake.spBakeFrom.value MaxCarRig_Bake.spBakeTo.value) as time else animationRange.start
				toT = if MaxCarRig_Bake.rbBakeRange.state == 2 then (amax MaxCarRig_Bake.spBakeFrom.value MaxCarRig_Bake.spBakeTo.value) as time else animationRange.end
				frames = #()
				for f = fromT to toT do append frames f

				cancelled = false
				-- Esc cancels like the Cancel button. Max's own Esc interrupt is off meanwhile: it would stop the
				-- script mid-bake and skip the clean-up below, leaving a half-made copy.
				escapeEnable = false
				progressStart "Baking car copy (Esc or Cancel to stop)"
				undo "Bake car copy" on (
					srcs = #()
					copies = #()
					maxOps.cloneNodes parts cloneType:#instance actualNodeList:&srcs newNodes:&copies
					layerName = root.name + "_Baked"
					lay = LayerManager.getLayerFromName layerName
					if lay == undefined do lay = LayerManager.newLayerFromName layerName
					for i = 1 to copies.count do (
						copies[i].name = uniqueName (srcs[i].name + "_baked")
						-- A copy whose parent was not copied (a rig helper) would still follow the rig: unlink it.
						if copies[i].parent != undefined and findItem copies copies[i].parent == 0 do copies[i].parent = undefined
						copies[i].transform.controller = prs()
						setUserProp copies[i] "MaxCarRig_baked" true
						-- A copy of a part hidden behind a proxy shows like any other object.
						if getUserProp copies[i] "MaxCarRig_proxyHid" == true do (copies[i].isHidden = false; setUserProp copies[i] "MaxCarRig_proxyHid" false)
						lay.addNode copies[i]
					)
					-- Key parents before children, so each child's key lands relative to an already-keyed parent.
					depths = #()
					for c in copies do (
						d = 0
						n = c.parent
						while n != undefined do (d += 1; n = n.parent)
						append depths d
					)
					maxD = 0
					for dv in depths do maxD = amax maxD dv
					order = #()
					for lv = 0 to maxD do for i = 1 to copies.count where depths[i] == lv do append order i
					with animate on (
						for k = 1 to frames.count while not cancelled do (
							for i in order do at time frames[k] copies[i].transform = (at time frames[k] srcs[i].transform)
							if not (progressUpdate (100.0 * k / frames.count)) or keyboard.escPressed do cancelled = true
						)
					)
					if not cancelled do (
						for x in all do x.isHidden = true
						if isValidNode aimH do aimH.isHidden = true
					)
				)
				if cancelled do max undo
				progressEnd()
				escapeEnable = true
				if cancelled then logLine ("Bake of " + root.name + " cancelled; nothing changed")
				else logLine ("Baked a copy of " + root.name + ": " + copies.count as string + " parts on layer " + layerName + ", frames " + fromT as string + " to " + toT as string + ". Live rig hidden.")
			)
		)

		-- Bake for Vantage: Vantage plays a .vrscene's keyed transforms, so the scripts are taken out of the picture.
		-- Every car part and rig camera is sampled on every frame first (while the rig still drives it), then keyed:
		-- on instance copies on a _Baked layer with the rig hidden (as Bake a copy), or with Replace on the car's own
		-- parts after the rig is removed, which leaves nothing scripted in the scene.
		fn bakeAll = (
			local roots, replace = MaxCarRig_Bake.cbBakeReplace.checked, fromT, toT, frames = #(), cancelled = false, done = #()
			local all, parts, tms, targets, srcs, copies, lay, depths, order, d, maxD, n, step = 0, steps
			roots = for o in selection where getUserProp o "MaxCarRig" == true collect o
			if roots.count == 0 do roots = for o in objects where getUserProp o "MaxCarRig" == true and not o.isHidden collect o
			fromT = if MaxCarRig_Bake.rbBakeRange.state == 2 then (amin MaxCarRig_Bake.spBakeFrom.value MaxCarRig_Bake.spBakeTo.value) as time else animationRange.start
			toT = if MaxCarRig_Bake.rbBakeRange.state == 2 then (amax MaxCarRig_Bake.spBakeFrom.value MaxCarRig_Bake.spBakeTo.value) as time else animationRange.end
			for f = fromT to toT do append frames f
			if roots.count == 0 then say "No rigs to bake (hidden rigs are already baked)." title:"Car Rig"
			else if askYes ("Bake " + roots.count as string + " rig(s), frames " + ((fromT.frame as integer) as string) + " to " + ((toT.frame as integer) as string) + "?\n\n" + \
				(if replace then "Replace is on: each rig is removed and its car keeps the motion as keys. Undo brings the rig back." \
				else "Each car gets a keyed copy on its own layer and the live rig is hidden.")) title:"Car Rig" do (
				escapeEnable = false
				steps = roots.count * frames.count * 2
				progressStart "Baking for Vantage (Esc or Cancel to stop)"
				undo "Bake rigs for Vantage" on (
					for root in roots while not cancelled do if isValidNode root do (
						all = withDescendants #(root)
						-- Car parts and cameras (with targets) only: no rig helpers, rig root or BOTTOM.
						parts = for x in all where x != root and getUserProp x "MaxCarRig_helper" != true and not matchPattern x.name pattern:"CarRig_BOTTOM*" collect x
						tms = for x in parts collect #()
						for k = 1 to frames.count while not cancelled do (
							for i = 1 to parts.count do append tms[i] (at time frames[k] parts[i].transform)
							step += 1
							if not (progressUpdate (100.0 * step / steps)) or keyboard.escPressed do cancelled = true
						)
						if not cancelled do (
							if replace then (
								logLine ("Bake for Vantage (replace): " + root.name)
								removeRig root
								targets = for x in parts where isValidNode x collect x
								tms = for i = 1 to parts.count where isValidNode parts[i] collect tms[i]
							) else (
								srcs = #()
								copies = #()
								maxOps.cloneNodes parts cloneType:#instance actualNodeList:&srcs newNodes:&copies
								lay = LayerManager.getLayerFromName (root.name + "_Baked")
								if lay == undefined do lay = LayerManager.newLayerFromName (root.name + "_Baked")
								for i = 1 to copies.count do (
									copies[i].name = uniqueName (srcs[i].name + "_baked")
									if copies[i].parent != undefined and findItem copies copies[i].parent == 0 do copies[i].parent = undefined
									setUserProp copies[i] "MaxCarRig_baked" true
									-- A copy of a part hidden behind a proxy shows like any other object.
									if getUserProp copies[i] "MaxCarRig_proxyHid" == true do (copies[i].isHidden = false; setUserProp copies[i] "MaxCarRig_proxyHid" false)
									lay.addNode copies[i]
								)
								-- cloneNodes may return them in another order: match each copy's samples to its source.
								tms = for i = 1 to copies.count collect tms[findItem parts srcs[i]]
								targets = copies
							)
							for x in targets do x.transform.controller = prs()
							-- Parents before children, so each child's key lands relative to an already-keyed parent.
							depths = #()
							for x in targets do (
								d = 0
								n = x.parent
								while n != undefined do (d += 1; n = n.parent)
								append depths d
							)
							maxD = 0
							for dv in depths do maxD = amax maxD dv
							order = #()
							for lv = 0 to maxD do for i = 1 to targets.count where depths[i] == lv do append order i
							with animate on for k = 1 to frames.count while not cancelled do (
								for i in order do at time frames[k] targets[i].transform = tms[i][k]
								step += 1
								if not (progressUpdate (100.0 * step / steps)) or keyboard.escPressed do cancelled = true
							)
							if not replace and not cancelled do (
								for x in withDescendants #(root) do x.isHidden = true
								n = getUserProp root "MaxCarRig_aim"
								if n != undefined and isValidNode (maxOps.getNodeByHandle n) do (maxOps.getNodeByHandle n).isHidden = true
							)
							append done (targets.count as string + " parts of " + (if isValidNode root then root.name else "a removed rig"))
						)
					)
				)
				if cancelled do max undo
				progressEnd()
				escapeEnable = true
				watchRigs()
				if cancelled then (logLine "Bake for Vantage cancelled; nothing changed"; say "Bake cancelled. Nothing changed." title:"Car Rig")
				else (
					logLine ("Bake for Vantage done: " + listText done)
					say ("Baked " + done.count as string + " rig(s) to keys on every frame.\n\nFor Vantage: File > Export > V-Ray scene (.vrscene) with animation on, frames " + \
						((fromT.frame as integer) as string) + " to " + ((toT.frame as integer) as string) + ", then open it in Vantage. Hidden rigs are not exported.") title:"Car Rig"
				)
			)
		)

		on btnGroundAdd pressed do doGroundAdd()
		on btnGroundDel pressed do doGroundDel()
		on btnGroundClear pressed do doGroundClear()
		-- Quick speed test: times the rig root, the aim and one helper of each kind over 3 frames, then the
		-- viewport redraw with the car shown and hidden. Esc or Cancel stops it; what was measured is kept.
		fn speedTest = (
			local root, all, rigParts, wasHidden, aimH, h, t0, tNow, frames = 3, start, span, probes, kinds, hit, stopped, timeAt
			root = (for o in selection where getUserProp o "MaxCarRig" == true collect o)[1]
			if root == undefined then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else (
				all = withDescendants #(root)
				rigParts = for n in all where n != root and getUserProp n "MaxCarRig_helper" != true collect n
				h = getUserProp root "MaxCarRig_aim"
				aimH = if h == undefined then undefined else maxOps.getNodeByHandle h
				start = animationRange.start
				span = animationRange.end - animationRange.start
				tNow = sliderTime
				probes = #(#("rig root (ground rays)", root))
				if isValidNode aimH do append probes #("aim null", aimH)
				kinds = #(#("body", "*_CarRig_Bank*"), #("steering", "*_CarRig_Steer*"), #("suspension", "*_CarRig_Susp*"), #("tyre spin", "*_CarRig_Spin*"))
				for k in kinds do (
					hit = undefined
					for n in all where hit == undefined and matchPattern n.name pattern:k[2] do hit = n
					if hit != undefined do append probes #(k[1], hit)
				)
				logLine ("Speed test on " + root.name + ": " + frames as string + " frames, " + rigParts.count as string + " car parts")
				stopped = false
				escapeEnable = false
				progressStart "Speed test (Esc or Cancel to stop)"
				for k = 1 to probes.count while not stopped do (
					t0 = timeStamp()
					for i = 1 to frames do at time (start + span * i / frames) probes[k][2].transform
					logLine ("  " + probes[k][1] + ": " + ((timeStamp() - t0) / frames as float) as string + " ms per frame")
					if not (progressUpdate (100.0 * k / (probes.count + 2))) or keyboard.escPressed do stopped = true
				)
				if not stopped do (
					t0 = timeStamp()
					for i = 1 to frames do (sliderTime = start + span * i / frames; completeRedraw())
					logLine ("  viewport redraw, car shown: " + ((timeStamp() - t0) / frames as float) as string + " ms per frame")
					if not (progressUpdate (100.0 * (probes.count + 1) / (probes.count + 2))) or keyboard.escPressed do stopped = true
				)
				if not stopped do (
					wasHidden = for n in rigParts collect n.isHidden
					for n in rigParts do n.isHidden = true
					t0 = timeStamp()
					for i = 1 to frames do (sliderTime = start + span * i / frames; completeRedraw())
					logLine ("  viewport redraw, car hidden: " + ((timeStamp() - t0) / frames as float) as string + " ms per frame")
					for i = 1 to rigParts.count do rigParts[i].isHidden = wasHidden[i]
				)
				progressEnd()
				escapeEnable = true
				sliderTime = tNow
				if stopped do logLine "  speed test stopped early"
				say ("Speed test done. Press Open log and send me the Speed test lines.") title:"Car Rig"
			)
		)
		-- Writes the real numbers behind the steering at the current frame, for bug reports.
		fn checkSteering = (
			local root, tm, h, aimH, a, all, rel
			root = (for o in selection where getUserProp o "MaxCarRig" == true collect o)[1]
			if root == undefined then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else (
				tm = root.transform
				all = withDescendants #(root)
				h = getUserProp root "MaxCarRig_aim"
				aimH = if h == undefined then undefined else maxOps.getNodeByHandle h
				logLine ("Check steering on " + root.name + " at frame " + sliderTime as string)
				logLine ("  rig pos " + tm.row4 as string + ", X " + tm.row1 as string + ", Y " + tm.row2 as string + ", Z " + tm.row3 as string)
				if isValidNode aimH do (
					a = aimH.pos * inverse tm
					logLine ("  aim world " + aimH.pos as string + ", aim in rig space " + a as string)
				)
				for n in all where matchPattern n.name pattern:"*_CarRig_Steer*" do (
					logLine ("  " + n.name + ": local rotation " + (n.rotation.controller.value as eulerAngles) as string + ", world X " + n.transform.row1 as string)
					logLine ("    script: " + substituteString (substituteString n.rotation.controller.script "\n" " ") "\t" "")
				)
				for n in all where matchPattern n.name pattern:"*_CarRig_Susp*" do
					logLine ("  " + n.name + ": local position " + n.position.controller.value as string + " (z is the suspension height)")
				for n in all where matchPattern n.name pattern:"*_CarRig_Bank*" do (
					-- Worked out a frame away and back, so the body maths below come from this rig (every rig
					-- writes them as it plays).
					at time (sliderTime + 1f) n.transform
					rel = n.transform * inverse n.parent.transform
					logLine ("  " + n.name + ": body tilt " + (rel.rotationpart as eulerAngles) as string + ", offset " + rel.row4 as string)
				)
				if MaxCarRig_lastBody != undefined and MaxCarRig_lastBody.count >= 9 and MaxCarRig_lastBody[9] == root do
					logLine ("  body maths at frame " + MaxCarRig_lastBody[1] as string + ": forward g " + MaxCarRig_lastBody[2] as string + ", sideways g " + MaxCarRig_lastBody[3] as string + ", roll " + MaxCarRig_lastBody[4] as string + ", pitch " + MaxCarRig_lastBody[5] as string + ", ground lag rise/pitch/roll " + MaxCarRig_lastBody[6] as string + " / " + MaxCarRig_lastBody[7] as string + " / " + MaxCarRig_lastBody[8] as string)
				for n in all where matchPattern n.name pattern:"*_CarRig_Spin*" do
					logLine ("  " + n.name + ": world X " + n.transform.row1 as string + ", Y " + n.transform.row2 as string + ", Z " + n.transform.row3 as string)
				say "Steering check written. Press Open log and send me the Check steering lines." title:"Car Rig"
			)
		)
		fn openLog = (
			if doesFileExist logPath then shellLaunch logPath "" else say ("No log yet: " + logPath) title:"Car Rig"
		)
		-- Builds a rig from what the dialog holds. Returns #(rig root or undefined, error text or undefined).
		-- batch: errors go to the log and the result instead of a message box (Build all cars reports them once).
		fn buildCurrent batch:false = (
			local pivotGap, fc, rc, dirv, fwdUse, tyre, madePath = false, root = undefined, failed = undefined, fwdTm
			local mode = rbMode.state
			carNodes = for n in carNodes where isValidNode n collect n
			groundList = for n in groundList where isValidNode n collect n
			local wheels = if mode == 1 then #(undefined, undefined, undefined, undefined) \
				else for w in wheelNodes collect (if isValidNode w then w else undefined)
			local picked = for w in wheels where w != undefined collect w
			local carAll = if carNodes.count == 0 then #() else withDescendants (carNodes + picked)

			-- Exclude mode takes a snapshot of every visible geometry object that is not the car or on the list.
			local grounds = case of (
				(mode == 1): #()
				(rbGround.state == 1): groundList
				-- Other rigged cars and baked copies are never ground: a car would ride over the one beside it.
				default: for g in geometry where not g.isHidden and findItem groundList g == 0 and findItem carAll g == 0 and not inRig g and getUserProp g "MaxCarRig_baked" != true collect g
			)

			local err = case of (
				(carNodes.count == 0): "This car has no body. Pick one in the list (Body), or select the car and press Add selected."
				(not isValidNode bottomNode): "Create or pick the BOTTOM helper."
				(findItem carAll bottomNode != 0): "BOTTOM must not be part of the car."
				(isValidNode pathShape and inRig pathShape): "The spline is linked under a rigged car. Unlink it (or pick another spline): a rig cannot drive along something that moves with a rig."
				(inRig bottomNode): "That BOTTOM belongs to another car's rig. Press Create at car bottom to make one for this car."
				((for n in carAll where n.parent != undefined and (getUserProp n.parent "MaxCarRig" == true or getUserProp n.parent "MaxCarRig_helper" == true) collect n).count > 0): "This car is already rigged. Remove the rig first."
				((for g in grounds where findItem carAll g != 0 collect g).count > 0): \
					("These are both car and ground: " + listText (for g in grounds where findItem carAll g != 0 collect g.name) + \
					". Take them off the ground list, or press Use selection as car again with only the car selected.")
				((wheels[1] == undefined) != (wheels[2] == undefined)): "Pick both front wheels, or neither."
				(mode == 3 and picked.count < 4): "Per wheel mode needs all four wheels."
				default: undefined
			)
			logLine ("Build pressed. Mode " + modeNames[mode] + ", ground " + groundNames[rbGround.state] + \
				", front " + ddFwd.selected + ", centre " + ddCentre.selected + ", ray " + spRay.value as string + \
				", ahead " + spAhead.value as string + ", steer " + spSteer.value as string + ", bank " + spBank.value as string)
			logLine ("  car: " + names carNodes)
			logLine ("  car with children and wheels: " + names carAll)
			logLine ("  ground list: " + names groundList)
			logLine ("  grounds used: " + names grounds)
			logLine ("  path: " + (if isValidNode pathShape then pathShape.name else "-") + ", BOTTOM: " + (if isValidNode bottomNode then bottomNode.name else "-"))
			logLine ("  wheels FL FR RL RR: " + names wheels)
			for w in wheels where isValidNode w do (
				tyre = tyreOf w
				logLine ("  " + w.name + ": tyre mesh " + tyre.name + ", tyre centre " + (wheelCentre w false) as string + ", radius " + (wheelRadius w) as string + 					", pivot " + w.pos as string + ", parts " + names (withDescendants #(w)))
			)
			for w in wheels where isValidNode w do (
				pivotGap = distance w.pos ((w.min + w.max) / 2)
				if pivotGap > (w.max.z - w.min.z) * 0.25 do
					logLine ("  warning: " + w.name + " pivot is " + pivotGap as string + " units from its centre. Use Wheel centre: Tyre centre, or fix the pivot.")
			)
			-- With both front wheels picked, the wheels say where the front is; the dropdown is only a fallback.
			-- A wrong dropdown made the rig face backwards in Per wheel mode, so the steering went to full lock.
			fwdUse = ddFwd.selection
			if mode > 1 and isValidNode wheels[1] and isValidNode wheels[2] and isValidNode bottomNode do (
				fc = (wheelCentre wheels[1] false + wheelCentre wheels[2] false) / 2
				rc = if isValidNode wheels[3] and isValidNode wheels[4] then (wheelCentre wheels[3] false + wheelCentre wheels[4] false) / 2 else bottomNode.pos
				dirv = fc - rc
				fwdUse = if (abs dirv.x) >= (abs dirv.y) then (if dirv.x > 0 then 1 else 2) else (if dirv.y > 0 then 3 else 4)
				if fwdUse != ddFwd.selection do
					logLine ("  front taken from the front wheels: " + ddFwd.items[fwdUse] + " (dropdown said " + ddFwd.selected + ")")
			)
			if err != undefined then (
				logLine ("  stopped: " + err)
				if not batch do say err title:"Car Rig"
				failed = err
			)
			else (
				undo "Build car rig" on (
					try (
						-- No spline yet: a straight 30 m one from the car forwards, so the rig can be built now and
						-- given its real spline (and ground) later from its modifier. With no ground the car rides
						-- on the spline.
						madePath = not isValidNode pathShape
						if madePath do (
							fwdTm = startFrame bottomNode fwdUse
							pathShape = SplineShape name:(uniqueName ((topLevel carNodes)[1].name + "_Path")) wirecolor:yellow
							addNewSpline pathShape
							addKnot pathShape 1 #corner #line fwdTm.row4
							addKnot pathShape 1 #corner #line (fwdTm.row4 + fwdTm.row1 * (units.decodeValue "30m"))
							updateShape pathShape
							logLine ("  no spline picked: made " + pathShape.name)
						)
						if grounds.count == 0 do logLine "  no ground: the car rides on the spline until ground is added"
						root = buildRig carNodes pathShape grounds bottomNode fwdUse mode spRay.value \
							wheels (ddCentre.selection == 1) spAhead.value spSteer.value spBank.value
						-- New rigs show the car mesh; with Show proxies ticked the proxy goes on (renders always use the car).
						-- A proxy problem must never cost the build (fix4/5 left half-built rigs when it failed here).
						try (setRigProxy root cbProxy.checked) catch (logLine ("  proxy failed: " + getCurrentException()))
						if cbRigLayer.checked do moveToRigLayer root
						saveBuildInfo root carNodes pathShape grounds bottomNode fwdUse mode wheels (ddCentre.selection == 1) cbRigLayer.checked
						watchRigs()
						select root
						logLine ("  built: " + root.name + ", children: " + names (withDescendants #(root)))
						-- Ready for the next car. A spline made just for this car is forgotten too.
						resetCar()
						if madePath do pathShape = undefined
					)
					catch (
						root = undefined
						failed = getCurrentException()
						logLine ("  build failed: " + failed)
						if not batch do say ("Build failed:\n" + failed + "\n\nLog: " + logPath) title:"Car Rig"
					)
				)
			)
			#(root, failed)
		)

		-- The car list. carList[i] = #(slots, status, parts, colour, matte ID, rig): slots #(body, FL, FR, RL, RR,
		-- BOTTOM, spline); status "" until built or failed; parts = the car's objects when it was added from a
		-- selection (else the body and everything inside it); colour = the car's swatch and rig colour; matte ID =
		-- its Object ID (0 none); rig = its rig root once built (or found in the scene), else undefined.
		local carList = #(), dragTag = undefined, builtNow = #(), swatches = undefined, pathList = #(), picks = #(), lastPick = undefined
		-- Car colours, far apart and readable on a dark viewport. After these, hues are spread round the wheel.
		local carPalette = #((color 255 91 35), (color 60 170 255), (color 120 220 60), (color 255 215 40), \
			(color 230 70 200), (color 40 220 200), (color 255 130 130), (color 160 120 255), \
			(color 255 160 40), (color 110 255 170), (color 190 190 255), (color 220 40 60))
		-- Rigs built before 0.27 all have this colour, so they are given a car colour when read from the scene.
		local oldRigColour = color 210 200 185
		local slotNames = #("Body", "Front left", "Front right", "Rear left", "Rear right", "BOTTOM", "Spline")
		-- Every car in the scene with a BODY name (BODY, RED_BODY, BODY_2...) not rigged yet; a BODY inside
		-- another BODY is part of that car.
		fn findBodies = (
			local bodies = for n in objects where carKey n #("BODY", "CAR_BODY") != undefined and not inRig n collect n
			for b in bodies where (for o in bodies where o != b and findItem (withDescendants #(o)) b != 0 collect o).count == 0 collect b
		)
		-- One car's slots, found by name. No BOTTOM is made yet: Build makes it if the slot is empty.
		fn detectSlots body = (
			local sl
			pathShape = undefined
			detectCar (withDescendants #(body)) nearestPath:true newBottom:false
			sl = #(body, wheelNodes[1], wheelNodes[2], wheelNodes[3], wheelNodes[4], bottomNode, pathShape)
			logLine ("  car " + body.name + ": " + names sl)
			sl
		)
		fn dnColour r g b = (dotNetClass "System.Drawing.Color").FromArgb r g b
		-- The selected list entry as #(car) or #(car, part), or undefined.
		-- The list only exists while this panel is open. Rigs are also rebuilt from their own modifier panel, which
		-- can reach a closed copy of this panel (the tool closed, or an older copy from before the tool was run
		-- again) whose list is gone ("dotNetControl:tv:(null)"). So every list function asks the list itself first.
		fn listOpen = try (tv.Nodes != undefined) catch (false)
		fn chosen = (
			local n = if listOpen() then tv.SelectedNode else undefined
			if n == undefined then undefined else for x in filterString (n.Tag as string) "_" collect (x as integer)
		)
		fn isBuilt c = matchPattern carList[c][2] pattern:"built*"
		-- Several cars can be picked: Ctrl+click adds or drops a car, Shift+click picks a run of cars. Remove car,
		-- Build selected car, Rig colour and Matte ID then act on all of them. With none picked, the selected car.
		fn chosenCars = (
			local p = chosen()
			picks = for c in picks where c <= carList.count collect c
			if picks.count > 0 then picks else if p != undefined and p[1] <= carList.count then #(p[1]) else #()
		)

		-- A colour no car in the list and no rig in the scene has yet.
		fn freeColour = (
			local used = (for e in carList collect e[4]), c
			-- Rig roots are rectangles, so only shapes are looked at: reading user properties on every object in a
			-- big scene, once per car, made Auto detect slow.
			for r in shapes where getUserProp r "MaxCarRig" == true do append used r.wirecolor
			c = (for p in carPalette where findItem used p == 0 collect p)[1]
			if c == undefined do (
				c = color 255 0 0
				c.h = mod (used.count * 158.0) 256.0
				c.s = 200
				c.v = 240
			)
			c
		)
		-- A rig's saved car colour, or undefined.
		fn savedColour root = (
			local t = rawProp root "MaxCarRig_colour", v
			if t == undefined then undefined else (
				v = #()
				for x in filterString t "c_" do append v (x as integer)
				if v.count == 3 and findItem v undefined == 0 then color v[1] v[2] v[3] else undefined
			)
		)
		fn newEntry sl parts = #(sl, "", parts, freeColour(), 0, undefined)

		-- Draws a rig in its car's colour: the rig rectangle, every rig helper (aim, bank, steer, spin, suspension,
		-- tyre outlines, camera mounts) and BOTTOM. The car's own objects keep their colours.
		fn paintRig root col = (
			local h
			if isValidNode root do (
				-- Kept as text too ("c255_91_35"), so the car's colour survives anything that resets the rectangle's.
				setUserProp root "MaxCarRig_colour" ("c" + (col.r as integer) as string + "_" + (col.g as integer) as string + "_" + (col.b as integer) as string)
				root.wirecolor = col
				for n in withDescendants #(root) where getUserProp n "MaxCarRig_helper" == true do n.wirecolor = col
				h = getUserProp root "MaxCarRig_aim"
				if h != undefined do (h = maxOps.getNodeByHandle h; if isValidNode h do h.wirecolor = col)
				h = rawProp root "MaxCarRig_inBottom"
				if h != undefined do for b in nodesFrom h where isValidNode b do b.wirecolor = col
			)
		)

		-- A car's start gap along its path: the rig's Forward offset, set without a key.
		fn setStartGap root d = (
			local ca = rigParams root
			if ca != undefined do with animate off (try (ca.offFwd = d) catch ())
		)

		-- Progress must never go backwards: every key is made linear (smooth Bezier tangents overshoot between
		-- keys, so a car could roll back for a few frames) and any key lower than one before it is dropped.
		fn tidyProgress ca = (
			local c, i, top, fixed = 0
			c = try (getPropertyController ca "progress") catch (undefined)
			if c != undefined do (
				top = -1e9
				i = 1
				while i <= c.keys.count do (
					if c.keys[i].value < top then (deleteKey c i; fixed += 1)
					else (
						top = c.keys[i].value
						if c.keys[i].inTangentType != #linear or c.keys[i].outTangentType != #linear do fixed += 1
						c.keys[i].inTangentType = #linear
						c.keys[i].outTangentType = #linear
						i += 1
					)
				)
			)
			fixed
		)
		fn unitName u = if u == 2 then "mph" else if u == 3 then "m/s" else "km/h"
		fn metresText m = if m >= 1000.0 then (formattedPrint (m / 1000.0) format:".2f") + " km" else (formattedPrint m format:".0f") + " m"
		-- Sets a rig's run from a speed (unit 1 km/h, 2 mph, 3 m/s), and optionally a run length in frames and a
		-- frame rate (fpsPick 1 = the scene's, 2-6 = 24, 25, 30, 50, 60 fps; another rate than the scene's is set on
		-- the scene after asking). Frames 0: the car drives to the end of the spline at that speed. Frames set: the
		-- run lasts that many frames; if it covers less than the spline the last key stops short of 100% (the car
		-- slows to a stop there with Ease on), if it would run off the end the car reaches the end and waits.
		-- The Progress keys become: the first key as it is, one linear key at the end, nothing between.
		-- Returns #(done, line 1, line 2) for the modifier panel; the tool's log gets the same.
		fn runSpeed ca v unit frames fpsPick = (
			global MaxCarRig_rigCAs
			local sp, c, n, t0, v0, lenM, leftM, mps, ease, needF, runF, endV, distM, fps, hold, t1, k, msg1, msg2, rigName
			if ca == undefined or v <= 0.0 do return #(false, "No speed set.", "")
			sp = maxOps.getNodeByHandle ca.pathHandle
			if not isValidNode sp do return #(false, "The rig's spline is missing.", "Build the rig again.")
			fps = #(0, 24, 25, 30, 50, 60)[amax 1 (amin 6 fpsPick)]
			if fps > 0 and fps != frameRate do (
				if askYes ("The scene runs at " + frameRate as string + " fps. Set it to " + fps as string + " fps?\n\nOther animation keeps its timing in seconds, so its frame numbers change.") then frameRate = fps
				else return #(false, "Frame rate not changed.", "Pick Scene to use " + frameRate as string + " fps.")
			)
			c = getPropertyController ca "progress"
			if c == undefined or c.keys.count < 2 do (
				if c != undefined do deleteKeys c #allKeys
				with animate on (
					at time animationRange.start ca.progress = 0.0
					at time animationRange.end ca.progress = 100.0
				)
				c = getPropertyController ca "progress"
			)
			tidyProgress ca
			n = c.keys.count
			-- one steady speed: keys between the first and last go
			for i = n - 1 to 2 by -1 do deleteKey c i
			ca.speedSet = v
			ca.speedUnit = unit
			try (ca.runFrames = frames; ca.fpsPick = fpsPick) catch ()
			t0 = c.keys[1].time
			v0 = amax 0.0 (amin 100.0 c.keys[1].value)
			lenM = (curveLength sp 1) / (amax 0.0001 ca.metre)
			leftM = lenM * (100.0 - v0) / 100.0
			mps = amax 0.01 (if unit == 2 then v / 2.23694 else if unit == 3 then v else v / 3.6)
			-- speeding up and slowing down average half speed, so each ease costs half its frames
			ease = if ca.easeOn then (ca.easeStart + ca.easeStop) / 2.0 else 0.0
			needF = leftM / mps * frameRate + ease
			hold = 0.0
			if frames <= 0 then (
				runF = needF
				endV = 100.0
				msg1 = "Drives " + metresText leftM + " in " + (needF as integer) as string + " frames"
				msg2 = "at " + frameRate as string + " fps, to the end."
			) else (
				distM = mps * (amax 0.0 (frames - ease)) / frameRate
				if distM >= leftM then (
					runF = needF
					endV = 100.0
					hold = frames
					msg1 = "Needs " + metresText distM + ", spline has " + metresText leftM + "."
					msg2 = "Ends at frame " + ((t0.frame + needF) as integer) as string + ", waits to " + ((t0.frame + frames) as integer) as string + "."
				) else (
					runF = frames
					endV = v0 + distM / (amax 0.0001 lenM) * 100.0
					msg1 = "Drives " + metresText distM + " of " + metresText leftM + "."
					msg2 = "Stops at " + (formattedPrint endV format:".0f") + "% on frame " + ((t0.frame + frames) as integer) as string + "."
				)
				if frames <= ease do msg2 = "Run shorter than the eases: it barely moves."
			)
			runF = amax 1.0 runF
			k = c.keys[c.keys.count]
			k.time = t0 + runF as time
			k.value = endV
			tidyProgress ca
			t1 = t0 + (amax runF hold) as time
			if t1 > animationRange.end do animationRange = interval (amin animationRange.start t0) t1
			ca.speedLocked = true
			if MaxCarRig_rigCAs != undefined do for e in MaxCarRig_rigCAs where e[1] == ca do e[2] = undefined
			rigName = "rig"
			for o in shapes where getUserProp o "MaxCarRig" == true do if rigParams o == ca do rigName = o.name
			logLine ("Speed " + rigName + ": " + v as string + " " + unitName unit + (if frames > 0 then ", " + frames as string + " frames" else "") + " at " + frameRate as string + " fps. " + msg1 + " " + msg2)
			#(true, msg1, msg2)
		)
		-- Sets a rig's speed the way Set run from speed does on its modifier (the scene's frame rate).
		fn setRigSpeed root v unit frames:0 = (
			local ca = rigParams root
			if ca == undefined or v <= 0.0 do return false
			(runSpeed ca v unit frames 1)[1]
		)
		-- A car's speed as #(value, unit), or undefined (entries made before speeds existed have no 8th item).
		fn carSpeed c = if carList[c].count >= 8 then carList[c][8] else undefined
		-- Run frames stored with a car's speed (0 = to the end of the spline; entries before fix12 have none).
		fn carFrames c = if carSpeed c == undefined or (carSpeed c).count < 3 then 0 else (carSpeed c)[3]

		-- The car's render objects, which get its Object ID. A built car: every mesh under its rig that is not a rig
		-- helper. A car not built yet: its body (or the objects it was added from) and wheels, with their children.
		fn carParts c = (
			local e = carList[c], sl = carList[c][1], base = #(), found = #()
			if isValidNode e[6] then base = #(e[6])
			else (
				if e[3].count > 0 then (for pn in e[3] where isValidNode pn do append base pn)
				else if isValidNode sl[1] do append base sl[1]
				for pk = 2 to 5 where isValidNode sl[pk] do append base sl[pk]
			)
			for pn in withDescendants base where superClassOf pn == GeometryClass and getUserProp pn "MaxCarRig_helper" != true do append found pn
			found
		)

		-- Small colour squares for the list: image 0 is blank (parts), image c is car c's colour.
		fn swatchImage col = (
			local b = dotNetObject "System.Drawing.Bitmap" 14 14, g, br, pn
			g = (dotNetClass "System.Drawing.Graphics").FromImage b
			br = dotNetObject "System.Drawing.SolidBrush" (dnColour (col.r as integer) (col.g as integer) (col.b as integer))
			pn = dotNetObject "System.Drawing.Pen" (dnColour 20 20 20)
			g.Clear (dotNetClass "System.Drawing.Color").Transparent
			g.FillRectangle br 1 1 12 12
			g.DrawRectangle pn 1 1 11 11
			br.Dispose()
			pn.Dispose()
			g.Dispose()
			b
		)
		-- Paths list: each path with its length and the cars on it (a built car's rig spline, else its Spline part).
		fn carsOnPath sp = (
			local txt = "", p
			for ci = 1 to carList.count do (
				p = if isValidNode carList[ci][6] then (nodesFrom (rawProp carList[ci][6] "MaxCarRig_inPath"))[1] else carList[ci][1][7]
				if p == sp do txt += (if txt == "" then "" else ", ") + ci as string
			)
			txt
		)
		fn showPaths = (
			local items = #(), m = units.decodeValue "1m", cs
			pathList = for pp in pathList where isValidNode pp collect pp
			for pp in pathList do (
				cs = carsOnPath pp
				append items (pp.name + "   " + (formattedPrint ((curveLength pp 1) / m) format:".0f") + " m   " + (if cs == "" then "no cars" else "cars " + cs))
			)
			if items.count == 0 do append items "No paths. Find PATH splines, or select splines and Add selected."
			lbPaths.items = items
		)
		fn fillTree = (
			if not listOpen() do return undefined
			local tn, sn, sl, miss, n, txt, sel = chosen()
			if swatches == undefined do (
				swatches = dotNetObject "System.Windows.Forms.ImageList"
				swatches.ColorDepth = (dotNetClass "System.Windows.Forms.ColorDepth").Depth32Bit
				swatches.ImageSize = dotNetObject "System.Drawing.Size" 14 14
				dotNet.setLifetimeControl swatches #mxs
				tv.ImageList = swatches
			)
			tv.BeginUpdate()
			tv.Nodes.Clear()
			swatches.Images.Clear()
			swatches.Images.Add (dotNetObject "System.Drawing.Bitmap" 14 14)
			for c = 1 to carList.count do swatches.Images.Add (swatchImage carList[c][4])
			for c = 1 to carList.count do (
				sl = carList[c][1]
				miss = for k = 1 to 5 where not isValidNode sl[k] collect slotNames[k]
				txt = "Car " + c as string + ":  " + (if isValidNode sl[1] then sl[1].name else "(no body)") + \
					(if carList[c][3].count > 0 and not isBuilt c then (" + " + carList[c][3].count as string + " objects") else "") + \
					(if carList[c][5] > 0 then ("   ID " + carList[c][5] as string) else "") + \
					(if carSpeed c != undefined then ("   " + (carSpeed c)[1] as string + " " + unitName (carSpeed c)[2] + (if carFrames c > 0 then (", " + (carFrames c) as string + " fr") else "")) else "") + "   -   " + \
					(if carList[c][2] != "" then carList[c][2] else if miss.count == 0 then "ready" else ("missing " + listText miss))
				tn = tv.Nodes.Add txt
				tn.Tag = c as string
				tn.ImageIndex = c
				tn.SelectedImageIndex = c
				if isBuilt c then tn.ForeColor = dnColour 140 140 140
				else if miss.count > 0 do tn.ForeColor = dnColour 255 140 60
				if findItem picks c != 0 do (
					tn.BackColor = dnColour 60 95 140
					tn.ForeColor = dnColour 255 255 255
				)
				for k = 1 to 7 do (
					n = sl[k]
					txt = slotNames[k] + ":  " + (if isValidNode n then n.name else if k == 6 then "(made at build)" else if k == 7 then "(straight 30 m spline made at build)" else "(missing)")
					sn = tn.Nodes.Add txt
					sn.Tag = c as string + "_" + k as string
					sn.ImageIndex = 0
					sn.SelectedImageIndex = 0
					if isBuilt c then sn.ForeColor = dnColour 140 140 140
					else if not isValidNode n and k <= 5 do sn.ForeColor = dnColour 255 140 60
				)
				-- Built cars fold away; the rest stay open to check.
				if not isBuilt c do tn.Expand()
			)
			tv.EndUpdate()
			if sel != undefined and sel[1] <= carList.count do
				tv.SelectedNode = if sel.count > 1 then tv.Nodes.Item[sel[1] - 1].Nodes.Item[sel[2] - 1] else tv.Nodes.Item[sel[1] - 1]
			-- the Paths list shows which cars drive each path
			showPaths()
		)
		-- Shows which cars are picked, without rebuilding the list.
		fn paintPicks = (
			if not listOpen() do return undefined
			local tn, none = (dotNetClass "System.Drawing.Color").Empty, missing
			for pc = 1 to amin tv.Nodes.Count carList.count do (
				tn = tv.Nodes.Item[pc - 1]
				missing = false
				for pk = 1 to 5 where not isValidNode carList[pc][1][pk] do missing = true
				if findItem picks pc != 0 then (
					tn.BackColor = dnColour 60 95 140
					tn.ForeColor = dnColour 255 255 255
				) else (
					tn.BackColor = none
					tn.ForeColor = if isBuilt pc then dnColour 140 140 140 else if missing then dnColour 255 140 60 else none
				)
			)
		)
		-- The colour and Matte ID controls follow the car selected in the list.
		fn showCarProps = (
			if not listOpen() do return undefined
			local p = chosen()
			local has = p != undefined and p[1] <= carList.count
			cpCar.enabled = has
			spMatte.enabled = has
			spCarSpeed.enabled = has
			ddCarUnit.enabled = has
			spCarFrames.enabled = has
			lblCarFps.text = "Scene: " + (units.SystemType as string) + ", " + frameRate as string + " fps, frames " + (animationRange.start.frame as integer) as string + "-" + (animationRange.end.frame as integer) as string + "   (Frames in Selected car use this rate)"
			if has do (
				cpCar.color = carList[p[1]][4]
				spMatte.value = carList[p[1]][5]
				spCarSpeed.value = if carSpeed p[1] == undefined then 0.0 else (carSpeed p[1])[1]
				if carSpeed p[1] != undefined do ddCarUnit.selection = (carSpeed p[1])[2]
				spCarFrames.value = carFrames p[1]
			)
		)

		-- Reads the rigs already in the scene into the list, so a reopened scene shows what is what. Rigs keep what
		-- they were built from on the rig root (MaxCarRig_in... user properties), their colour as the rig's
		-- wireframe colour and their Matte ID as MaxCarRig_matteID. A list entry whose rig was refreshed (a new rig
		-- root) follows the new rig; one whose rig was removed can be built again.
		fn syncScene = (
			local rigs, cars, w, b, sp, sl, col, id, hit, ca, spd
			-- Traffic copies are never listed: they belong to their spline (Traffic panel), not the Cars list.
			rigs = for r in shapes where getUserProp r "MaxCarRig" == true and rawProp r "MaxCarRig_inCars" != undefined and getUserProp r "MaxCarRig_copy" != true collect r
			-- Every listed rig is drawn in its car's colour again, whatever reset it.
			for e in carList where isValidNode e[6] do paintRig e[6] e[4]
			for e in carList where e[6] != undefined and not isValidNode e[6] do (
				hit = undefined
				if isValidNode e[1][1] do
					for rg in rigs where hit == undefined and findItem (nodesFrom (rawProp rg "MaxCarRig_inCars")) e[1][1] != 0 do hit = rg
				e[6] = hit
				e[2] = if hit == undefined then "" else ("built " + hit.name)
				if hit != undefined do paintRig hit e[4]
			)
			for r in rigs where (for e in carList where e[6] == r collect e).count == 0 do (
				cars = for n in nodesFrom (rawProp r "MaxCarRig_inCars") where isValidNode n collect n
				if cars.count > 0 do (
					w = for n in nodesFrom (rawProp r "MaxCarRig_inWheels") collect (if isValidNode n then n else undefined)
					b = (nodesFrom (rawProp r "MaxCarRig_inBottom"))[1]
					sp = (nodesFrom (rawProp r "MaxCarRig_inPath"))[1]
					sl = #((topLevel cars)[1], undefined, undefined, undefined, undefined, (if isValidNode b then b else undefined), (if isValidNode sp then sp else undefined))
					for i = 1 to 4 where i <= w.count do sl[i + 1] = w[i]
					col = savedColour r
					if col == undefined do col = if r.wirecolor == oldRigColour then freeColour() else r.wirecolor
					id = getUserProp r "MaxCarRig_matteID"
					if classOf id != Integer do id = 0
					ca = rigParams r
					spd = if ca != undefined and (try (ca.speedLocked) catch (false)) then #(ca.speedSet, ca.speedUnit, (try (ca.runFrames) catch (0))) else undefined
					append carList #(sl, ("built " + r.name), cars, col, id, r, undefined, spd)
					paintRig r col
					logLine ("Found rig in scene: " + r.name + ", car " + sl[1].name + (if id > 0 then (", ID " + id as string) else ""))
				)
			)
			fillTree()
			showCarProps()
		)
		-- Rigs with no record of what they were built from: built before 0.13, or left half-built by a failed
		-- build (fix4 and fix5 did this). They can't be listed, refreshed or changed; remove and build them again.
		fn brokenRigs = for r in shapes where getUserProp r "MaxCarRig" == true and rawProp r "MaxCarRig_inCars" == undefined collect r
		-- A scene opened, reset or new: the list is read again from the scene.
		fn onSceneOpened = (
			logLine ("Scene opened: " + (if maxFileName == "" then "(new scene)" else maxFileName) + ", " + frameRate as string + " fps")
			carList = #()
			picks = #()
			syncScene()
		)
		fn watchScene = (
			callbacks.removeScripts id:#MaxCarRigFile
			for ev in #(#filePostOpen, #systemPostReset, #systemPostNew) do
				callbacks.addScript ev "try (MaxCarRig_UI.onSceneOpened(); MaxCarRig_UI.showSpeedState()) catch ()" id:#MaxCarRigFile
		)

		-- MultiMatte (V-Ray): each car's Matte ID is the Object ID (G-Buffer channel) of all its render objects.
		-- The tool's MultiMatte elements are named CarRig_MultiMatte_..., hold three IDs each (red, green, blue) and
		-- are made again from the cars' IDs whenever they change. Other render elements are left alone.
		fn ourMattes = (
			local re = maxOps.GetCurRenderElementMgr(), els
			els = for i = 0 to re.NumRenderElements() - 1 collect re.GetRenderElement i
			for el in els where matchPattern ((try (el.elementName) catch ("")) as string) pattern:"CarRig_MultiMatte*" collect el
		)
		fn isVray = matchPattern ((classOf renderers.current) as string) pattern:"V_Ray*"
		-- Makes the MultiMatte elements again. Returns how many, or an error text.
		fn makeMattes = (
			local re = maxOps.GetCurRenderElementMgr(), ids, el, n = 0, nm
			if not isVray() then "The renderer is not V-Ray, so no MultiMatte elements were made. The IDs are set on the cars (Object ID), which other renderers' ID masks can use."
			else (
				for oldEl in ourMattes() do re.RemoveRenderElement oldEl
				ids = sort (makeUniqueArray (for e in carList where e[5] > 0 collect e[5]))
				for i = 1 to ids.count by 3 do (
					nm = "CarRig_MultiMatte"
					for k = i to amin (i + 2) ids.count do nm += "_" + ids[k] as string
					el = MultiMatteElement elementname:nm
					el.R_gbufIDOn = true
					el.R_gbufID = ids[i]
					el.G_gbufIDOn = ids.count >= i + 1
					el.G_gbufID = if ids.count >= i + 1 then ids[i + 1] else 0
					el.B_gbufIDOn = ids.count >= i + 2
					el.B_gbufID = if ids.count >= i + 2 then ids[i + 2] else 0
					re.AddRenderElement el
					n += 1
				)
				logLine ("MultiMatte: " + n as string + " element(s) for IDs " + listText ids)
				n
			)
		)
		-- Sets one car's Matte ID on its objects and its rig.
		fn setMatteID c id = (
			carList[c][5] = id
			for n in carParts c do n.gbufferChannel = id
			if isValidNode carList[c][6] do setUserProp carList[c][6] "MaxCarRig_matteID" id
		)
		-- Set up MultiMatte. mode 1: every car gets firstID. 2: car 1 gets firstID, car 2 the next, and so on.
		-- 3: each car gets a random ID from firstID to lastID, all different while the range has enough IDs.
		fn setupMatte mode firstID lastID = (
			-- Flat on purpose (early return, loop variables never declared): see randomStarts.
			local r, ids = #(), pool = #(), pick, how, lo = amin firstID lastID, hi = amax firstID lastID
			if carList.count == 0 do (
				say "No cars in the list. Press Detect, or open a scene with rigs." title:"Car Rig"
				return undefined
			)
			for ci = 1 to carList.count do (
				if mode == 1 then append ids lo
				else if mode == 2 then append ids (lo + ci - 1)
				else (
					if pool.count == 0 do for v = lo to hi do append pool v
					pick = random 1 pool.count
					append ids pool[pick]
					deleteItem pool pick
				)
			)
			undo "Set car matte IDs" on (for ci = 1 to carList.count do setMatteID ci ids[ci])
			r = try (makeMattes()) catch ("Could not make the MultiMatte elements: " + getCurrentException())
			fillTree()
			showCarProps()
			how = case mode of (
				1: "Every car has ID " + lo as string + "."
				2: "Cars have IDs " + lo as string + " to " + (lo + carList.count - 1) as string + ", in list order."
				default: "Cars have random IDs from " + lo as string + " to " + hi as string + \
					(if hi - lo + 1 < carList.count then " (more cars than IDs, so some share)." else ", each different.")
			)
			logLine ("Matte IDs: " + how)
			if isKindOf r String then how += "\n\n" + r
			else how += "\n\n" + r as string + " MultiMatte element(s) added (three IDs each: red, green, blue)."
			say (how + "\n\nChange one car's ID: select it in the Cars list and set Matte ID.") title:"Car Rig"
		)
		-- A part may sit in one slot only: a later car loses a part an earlier car already has (splines can be shared).
		fn dedupe = (
			local seen = #(), sl
			for c = 1 to carList.count do (
				sl = carList[c][1]
				for k = 1 to 6 where isValidNode sl[k] do (
					if findItem seen sl[k] != 0 then sl[k] = undefined
					else append seen sl[k]
				)
			)
		)
		fn canChange c = (
			if isBuilt c do say ("Car " + c as string + " is already built. Remove its rig to change it.") title:"Car Rig"
			not isBuilt c
		)
		-- Swaps two parts (dragged a onto b). Dropped on a car's own line, it swaps with the same part of that car.
		fn swapSlots a b = (
			local t
			if a != undefined and b != undefined and a.count == 2 do (
				if b.count == 1 do b = #(b[1], a[2])
				if (a[1] != b[1] or a[2] != b[2]) and canChange a[1] and canChange b[1] do (
					t = carList[a[1]][1][a[2]]
					carList[a[1]][1][a[2]] = carList[b[1]][1][b[2]]
					carList[b[1]][1][b[2]] = t
					fillTree()
				)
			)
		)
		-- Builds one car from its list entry; the result shows on the car's line.
		fn buildCar c = (
			local sl = carList[c][1], r, wasMode, fca, fellBack, nWheels
			if isBuilt c or not isValidNode sl[1] do return undefined
			resetCar()
			carNodes = if carList[c][3].count > 0 then (for n in carList[c][3] where isValidNode n collect n) else withDescendants #(sl[1])
			for i = 1 to 4 do wheelNodes[i] = if isValidNode sl[i + 1] then sl[i + 1] else undefined
			bottomNode = if isValidNode sl[6] then sl[6] else undefined
			if bottomNode == undefined and carNodes.count > 0 do undo "Create BOTTOM" on (bottomNode = makeBottom carNodes wheels:wheelNodes)
			sl[6] = bottomNode
			pathShape = if isValidNode sl[7] then sl[7] else undefined
			-- Add selection as a car never looked for CAR SURFACE, so those cars were built with no ground and
			-- rode on the spline. An empty Include list is filled from the names before every build.
			-- Grounds deleted since they were listed (the self-test's test scene, a scene reload) count as none,
			-- or the checks below see a list that the build then finds empty.
			groundList = for g in groundList where isValidNode g collect g
			if rbGround.state == 1 and groundList.count == 0 do findSurfaces()
			-- Per wheel needs four wheels and ground: a car without them is built in Body mode.
			wasMode = rbMode.state
			nWheels = 0
			for w in wheelNodes where w != undefined do nWheels += 1
			fellBack = rbMode.state == 3 and (nWheels < 4 or groundList.count == 0)
			if fellBack do (
				rbMode.state = 2
				logLine ("Car " + c as string + ": Per wheel needs 4 wheels and ground, built in Body mode")
			)
			r = buildCurrent batch:true
			rbMode.state = wasMode
			carList[c][2] = if r[1] == undefined then ("not built: " + r[2] as string) \
				else if rbMode.state > 1 and rbGround.state == 1 and groundList.count == 0 then ("built " + r[1].name + ", NO GROUND: rides on the spline, Body mode. Add ground, then Rig mode Per wheel in Edit rig.") \
				else if fellBack then ("built " + r[1].name + " in Body mode (Per wheel needs 4 wheels and ground)") \
				else ("built " + r[1].name)
			if r[1] != undefined do (
				append builtNow r[1]
				carList[c][6] = r[1]
				paintRig r[1] carList[c][4]
				if carList[c].count >= 7 and carList[c][7] != undefined do setStartGap r[1] carList[c][7]
				if not cbProxy.checked do setRigProxy r[1] false
				-- Fast preview ticked before any rig existed (the log showed it on with 0 rigs): new rigs follow it.
				if cbFast.checked do (
					fca = rigParams r[1]
					if fca != undefined and (getUserProp r[1] "MaxCarRig_fullSteps" == undefined or getUserProp r[1] "MaxCarRig_fullSteps" == 0) do (
						setUserProp r[1] "MaxCarRig_fullSteps" fca.tyreSteps
						fca.tyreSteps = amin fca.tyreSteps 4
					)
				)
				if carSpeed c != undefined do setRigSpeed r[1] (carSpeed c)[1] (carSpeed c)[2] frames:(carFrames c)
				if carList[c][5] > 0 do setMatteID c carList[c][5]
			)
			resetCar()
		)

		-- Splines with PATH anywhere in the name, any case (PATH1, PATH_2, CAR PATH, Road_path), not rig parts.
		fn findPathSplines = (
			local res = #()
			for o in shapes where shapeFilt o and not inRig o and getUserProp o "MaxCarRig" != true and findString (toUpper o.name) "PATH" != undefined do append res o
			res
		)
		-- Adds splines to the list (no doubles) and returns how many were new.
		fn addPaths nodes = (
			local added = 0
			for o in nodes where isValidNode o and findItem pathList o == 0 do (append pathList o; added += 1)
			showPaths()
			added
		)
		on btnPathFind pressed do doPathFind()
		on btnPathAdd pressed do doPathAdd()
		on btnPathDel pressed do doPathDel()
		on btnAuto pressed do doDetect()
		-- The selection is one car: wheels inside it are found by name, the rest picked in the list.
		on btnCar pressed do doAddSelected()
		-- Takes the cars off the list only: their rigs stay in the scene (Remove selected rig deletes a rig).
		on btnDelCar pressed do doRemoveCars()
		-- BOTTOM must stay free: not part of this car, and not another rig's (the theft guard).
		fn setBottom c o = (
			local carAll = if carList[c][3].count > 0 then withDescendants carList[c][3] else if isValidNode carList[c][1][1] then withDescendants #(carList[c][1][1]) else #()
			if findItem carAll o != 0 then say (o.name + " is part of this car. BOTTOM must be a separate object (a Point helper is best).") title:"Car Rig"
			else if inRig o then say (o.name + " already belongs to a rig.") title:"Car Rig"
			else if canChange c do (
				for e in carList where e[1][6] == o do e[1][6] = undefined
				carList[c][1][6] = o
				logLine ("BOTTOM for car " + c as string + ": " + o.name)
				fillTree()
			)
		)
		on pbBottom picked o do doPickBottom o
		on btnMakeBottom pressed do doMakeBottom()
		on pbSlot picked o do doPickSlot o
		on btnClearSlot pressed do doClearSlot()
		-- Drag and drop: the dragged part is remembered here rather than read back from the drag data.
		on tv ItemDrag s e do (
			dragTag = for x in filterString (e.Item.Tag as string) "_" collect (x as integer)
			tv.DoDragDrop e.Item (dotNetClass "System.Windows.Forms.DragDropEffects").Move
		)
		on tv DragEnter s e do e.Effect = (dotNetClass "System.Windows.Forms.DragDropEffects").Move
		on tv DragOver s e do e.Effect = (dotNetClass "System.Windows.Forms.DragDropEffects").Move
		on tv DragDrop s e do (
			local t = tv.GetNodeAt (tv.PointToClient (dotNetObject "System.Drawing.Point" e.X e.Y))
			if t != undefined do swapSlots dragTag (for x in filterString (t.Tag as string) "_" collect (x as integer))
			dragTag = undefined
		)
		on tv NodeMouseDoubleClick s e do (
			local p = for x in filterString (e.Node.Tag as string) "_" collect (x as integer), n
			n = carList[p[1]][1][(if p.count == 2 then p[2] else 1)]
			if isValidNode n do select n
		)
		on tv AfterSelect s e do showCarProps()
		-- Speed for every picked car: stored for cars not built yet, applied at once to built ones.
		fn applyCarSpeed = (
			local v = spCarSpeed.value, u = ddCarUnit.selection, f = spCarFrames.value
			for c in chosenCars() do (
				while carList[c].count < 8 do append carList[c] undefined
				carList[c][8] = if v > 0.0 then #(v, u, f) else undefined
				if v > 0.0 and isValidNode carList[c][6] do undo "Set car speed" on (setRigSpeed carList[c][6] v u frames:f)
			)
			fillTree()
		)
		on spCarFrames changed v inSpin do if not inSpin and spCarSpeed.value > 0.0 do applyCarSpeed()
		on spCarFrames entered inSpin inCancel do if not inCancel and spCarSpeed.value > 0.0 do applyCarSpeed()
		on spCarSpeed changed v inSpin do if not inSpin do applyCarSpeed()
		on spCarSpeed entered inSpin inCancel do if not inCancel do applyCarSpeed()
		on ddCarUnit selected i do if spCarSpeed.value > 0.0 do applyCarSpeed()
		-- Ctrl+click and Shift+click pick several cars; a plain click picks one. Picking several cars with rigs selects
		-- those rigs in the scene too, so Edit rig (offsets, new spline) changes them all at once.
		on tv NodeMouseClick s e do (
			local c = (filterString (e.Node.Tag as string) "_")[1] as integer, i, a, b, roots
			if keyboard.controlPressed then (
				i = findItem picks c
				if i != 0 then deleteItem picks i else append picks c
			) else if keyboard.shiftPressed and lastPick != undefined then (
				a = amin lastPick c
				b = amax lastPick c
				picks = #()
				for pc = a to b do append picks pc
			) else picks = #(c)
			if not keyboard.shiftPressed do lastPick = c
			-- Only the colours change: rebuilding the list inside its own click event would drop the clicked line.
			paintPicks()
			if picks.count > 1 do (
				roots = #()
				for pc in picks where isValidNode carList[pc][6] do append roots carList[pc][6]
				if roots.count > 0 do select roots
			)
		)
		-- A new colour shows on the car's swatch at once and redraws its rig, if it has one.
		on cpCar changed col do doCarColour col
		-- A new Matte ID goes on the car's objects and rig, and the tool's MultiMatte elements follow if there are any.
		on spMatte changed v do doCarMatte v
		fn buildAll = (
			local todo = for c = 1 to carList.count where not isBuilt c and isValidNode carList[c][1][1] collect c
			if todo.count == 0 then say (if carList.count == 0 then "Press Detect first." else "Nothing left to build.") title:"Car Rig"
			else (
				builtNow = #()
				for c in todo do buildCar c
				fillTree()
				if builtNow.count > 0 do select builtNow
				say ("Built " + builtNow.count as string + " of " + todo.count as string + ". Cars not built say why in the list; details are in the log.") title:"Car Rig"
			)
		)
		on cbAllCars changed st do (
			btnBuild.text = if st then "Build all" else "Build"
			btnRefresh.text = if st then "Refresh all" else "Refresh"
			btnRemove.text = if st then "Remove all" else "Remove"
		)
		on btnBuild pressed do doBuild()

		-- A camera mount under the rig root, and under it a camera: a new one behind and above the car looking at
		-- it (camType 1 Standard, 2 V-Ray Physical, 3 3ds Max Physical), an existing camera attached where it
		-- stands (camTm undefined), or a kept one put back where it was on the car (camTm and tgtTm = its and
		-- its target's place relative to its old mount). A target, if the camera has one, rides along too.
		fn addCamera root cam camTm tgtTm:undefined camType:1 = (
			local mount, ctrl, ca = rigParams root, len, tmc, d, nm
			mount = Point name:(uniqueName (root.name + "_CamMount")) transform:root.transform size:(root.width * 0.15) box:true cross:false axisTripod:false centerMarker:false wirecolor:root.wirecolor
			setUserProp mount "MaxCarRig_helper" true
			setUserProp mount "MaxCarRig_camMount" true
			mount.parent = root
			ctrl = transform_script()
			ctrl.AddNode "rig" root
			ctrl.AddObject "rigCA" ca
			ctrl.script = camScript
			mount.transform.controller = ctrl
			if cam == undefined then (
				len = root.width
				-- Behind and above the car, looking forward and a little down at it (a camera looks down its -Z, so
				-- d, its Z axis, points back and up).
				d = normalize [-1, 0, 0.25]
				tmc = matrix3 (normalize (cross [0, 0, 1] d)) (normalize (cross d (cross [0, 0, 1] d))) d [-len * 0.9, 0, len * 0.3]
				nm = uniqueName (root.name + "_Cam")
				-- V-Ray and Physical cameras only exist when V-Ray / Max 2016+ are there: fall back to Standard.
				cam = case camType of (
					2: try (VRayPhysicalCamera name:nm targeted:false) catch (undefined)
					3: try (Physical name:nm targeted:false) catch (undefined)
					default: undefined
				)
				if cam == undefined do (
					if camType > 1 do say "That camera type is not available here (is V-Ray installed?). A Standard camera was made instead." title:"Car Rig"
					cam = Freecamera name:nm fov:50
				)
				cam.transform = tmc * mount.transform
			) else if camTm != undefined do (
				cam.transform = camTm * mount.transform
				if tgtTm != undefined and (try (isValidNode cam.target) catch (false)) do cam.target.transform = tgtTm * mount.transform
			)
			cam.parent = mount
			if (try (isValidNode cam.target) catch (false)) do cam.target.parent = mount
			cam
		)

		-- Rebuilds a rig with the given spline and ground, keeping every Car Rig modifier setting and the Progress
		-- keys. The spline and ground are read fresh, so edits to them are picked up. If the spline is swapped and
		-- Keep speed is on, the Progress keys are stretched to the new spline's length.
		fn rebuildRig root path grounds newBottom:undefined newMode:undefined = (
			local ca, saved, keep, cars, oldPath, bottom, wheels, mode, fwdIndex, usePivot, useLayer, newRoot, newCa, c, v
			local edits = #(undefined, undefined, undefined, undefined), bottomLocal, loc, sc, k, cams = #(), col, mid, copyInfo
			global MaxCarRig_grids, MaxCarRig_grids2, MaxCarRig_rayMemo, MaxCarRig_splines5, MaxCarRig_rigCAs
			-- Another car is never ground (rigs from before 0.26 could have one, and it made Max loop).
			grounds = for g in grounds where not inRig g collect g
			cars = for n in nodesFrom (rawProp root "MaxCarRig_inCars") where isValidNode n collect n
			oldPath = (nodesFrom (rawProp root "MaxCarRig_inPath"))[1]
			bottom = (nodesFrom (rawProp root "MaxCarRig_inBottom"))[1]
			-- A new BOTTOM is taken where it stands now, relative to the rig, like a moved one.
			if newBottom != undefined do bottom = newBottom
			wheels = for n in nodesFrom (rawProp root "MaxCarRig_inWheels") collect (if isValidNode n then n else undefined)
			mode = getUserProp root "MaxCarRig_inMode"
			if newMode != undefined do mode = newMode
			fwdIndex = getUserProp root "MaxCarRig_inFwd"
			usePivot = getUserProp root "MaxCarRig_inPivot" == true
			useLayer = getUserProp root "MaxCarRig_inLayer" == true
			if not isValidNode path or not isValidNode bottom or cars.count == 0 then
				say "The spline, the BOTTOM helper or the car of this rig no longer exists. Build it again." title:"Car Rig"
			else (
				-- Keep every modifier setting: animated ones as a copy of their controller (keys included).
				ca = rigParams root
				keep = #(#progress, #lookAhead, #steerMax, #bank, #rayUp, #spin, #suspension, #travel, #diveSquat, #bankTime, #pitchTime, #startTime, #bodyFollow, #bodyLag, #reverse, #realistic, #maxBank, #maxPitch, #cornerSlow, #cornerSpeed, #cornerRadius, #brakeG, #easeOn, #easeStart, #easeStop, #speedSet, #speedUnit, #carType, #suspType, #lookType, #speedLocked, #kerbSlow, #tyreSteps, #liftSmooth, #pathSmooth, #camStab, #camLevel, #camType, #offSide, #offFwd, #offZ, #proxyOn, #runFrames, #fpsPick)
				saved = #()
				for n in keep do (
					c = try (getPropertyController ca (n as string)) catch (undefined)
					v = try (getProperty ca n) catch (undefined)
					append saved #(n, (if c != undefined then copy c else undefined), v)
				)
				logLine ("Rebuild " + root.name + ": mode " + mode as string + ", " + cars.count as string + " car parts, path " + path.name + ", grounds " + names grounds)
				-- Hand-fitted helpers are kept: each tyre shape's place on its wheel and its size (a scaled gizmo
				-- has the scale folded into Radius and Height), and where BOTTOM sits on the rig.
				for n in withDescendants #(root) where classOf n == CylGizmo and isValidNode n.parent do (
					k = getUserProp n "MaxCarRig_tyre"
					if k == undefined do for j = 1 to 4 where findString n.name (#("_CarRig_TyreFL", "_CarRig_TyreFR", "_CarRig_TyreRL", "_CarRig_TyreRR")[j]) != undefined do k = j
					if k != undefined do (
						loc = n.transform * inverse n.parent.transform
						sc = loc.scale
						loc = matrix3 (normalize loc.row1) (normalize loc.row2) (normalize loc.row3) loc.row4
						edits[k] = #(loc, n.radius * (amax sc.x sc.y), n.height * sc.z)
					)
				)
				bottomLocal = bottom.transform * inverse root.transform
				-- A new BOTTOM keeps its place on the car: measured from the car now, put back once the car is at rest.
				if newBottom != undefined do bottomLocal = bottom.transform * inverse cars[1].transform
				-- Cameras on the rig are kept, each at its place on the car.
				for mt in withDescendants #(root) where getUserProp mt "MaxCarRig_camMount" == true do
					for cm in mt.children where not isKindOf cm TargetObject do
						append cams #(cm, cm.transform * inverse mt.transform, \
							(if (try (isValidNode cm.target) catch (false)) then cm.target.transform * inverse mt.transform else undefined))
				for e in cams do (
					e[1].parent = undefined
					if e[3] != undefined do e[1].target.parent = undefined
				)
				-- The rig's colour and Matte ID carry over to the new rig.
				col = root.wirecolor
				copyInfo = #(getUserProp root "MaxCarRig_copy", getUserProp root "MaxCarRig_copyPath")
				mid = getUserProp root "MaxCarRig_matteID"
				undo "Refresh car rig" on (
					try (
						removeRig root
						-- BOTTOM goes where it was moved to on the rig (relative to the car's rest place).
						bottom.transform = if newBottom != undefined then bottomLocal * cars[1].transform else bottomLocal * (startFrame bottom fwdIndex)
						-- Fresh spline and ground lookups.
						MaxCarRig_grids = undefined
						MaxCarRig_grids2 = undefined
						MaxCarRig_rayMemo = undefined
						MaxCarRig_splines5 = undefined
						tyreEdits = edits
						newRoot = buildRig cars path grounds bottom fwdIndex mode spRay.value wheels usePivot spAhead.value spSteer.value spBank.value
						tyreEdits = undefined
						newCa = rigParams newRoot
						for e in saved where e[3] != undefined do (
							if e[2] != undefined then (try (setPropertyController newCa (e[1] as string) e[2]) catch ())
							else (try (setProperty newCa e[1] e[3]) catch ())
						)
						if path != oldPath and isValidNode oldPath and newCa.speedLocked and curveLength oldPath 1 > 0.0 do
							stretchProgress newCa ((curveLength path 1) / (curveLength oldPath 1))
						-- Older rigs (and keys set by hand) may have smooth Progress keys that dip between keys.
						if tidyProgress newCa > 0 do (
							logLine ("  Progress keys made linear so the car never rolls back: " + newRoot.name)
							if MaxCarRig_rigCAs != undefined do for e2 in MaxCarRig_rigCAs where e2[1] == newCa do e2[2] = undefined
						)
						try (setRigProxy newRoot (try (newCa.proxyOn) catch (false))) catch (logLine ("  proxy failed: " + getCurrentException()))
						if useLayer do moveToRigLayer newRoot
						saveBuildInfo newRoot cars path grounds bottom fwdIndex mode wheels usePivot useLayer
						for e in cams where isValidNode e[1] do addCamera newRoot e[1] e[2] tgtTm:e[3]
						paintRig newRoot col
						if mid != undefined do setUserProp newRoot "MaxCarRig_matteID" mid
						-- A traffic copy stays one (so Clear copies still finds it).
						if copyInfo[1] == true do (
							setUserProp newRoot "MaxCarRig_copy" true
							setUserProp newRoot "MaxCarRig_copyPath" copyInfo[2]
						)
						watchRigs()
						select newRoot
						logLine ("  rebuilt: " + newRoot.name)
					)
					catch (
						newRoot = undefined
						tyreEdits = undefined
						logLine ("  rebuild failed: " + getCurrentException())
						say ("Refresh failed:\n" + getCurrentException() + "\n\nLog: " + logPath) title:"Car Rig"
					)
				)
			)
			syncScene()
			newRoot
		)

		on btnRefresh pressed do doRefresh()

		-- Edit rig: the panel follows the last rig selected, so ground objects can then be selected and
		-- added without losing it. Each change rebuilds the rig at once (as Refresh does) with the new spline or
		-- ground list.
		fn rigGrounds r = for n in nodesFrom (rawProp r "MaxCarRig_inGrounds") where isValidNode n collect n

		-- Changes a rig's ground without rebuilding it: each script that reads the ground (the rig root, and every
		-- wheel's suspension in Per wheel mode) gets the new objects and its ground line rewritten, which also makes
		-- it work the frame out again. With the same list it is Refresh ground: ray grids, remembered hits and the
		-- kerbs along the path are read again, so an edited road (made longer, kerb moved) is picked up at once.
		-- Returns false for rigs whose scripts predate this (they need a full Refresh).
		fn setRigGrounds r grounds = (
			local ctrls = #(), txt, a, b, gl, ca, bm, path, nOld, ok
			global MaxCarRig_grids, MaxCarRig_grids2, MaxCarRig_rayMemo
			-- Another rigged car is never ground (it made Max loop before 0.26).
			grounds = for g in grounds where isValidNode g and not inRig g and getUserProp g "MaxCarRig" != true collect g
			txt = (try (r.transform.controller.script) catch ("")) as string
			if findString txt "local grounds = #(" != undefined do append ctrls r.transform.controller
			for n in withDescendants #(r) where n != r and getUserProp n "MaxCarRig_helper" == true do (
				txt = (try (n.position.controller.script) catch ("")) as string
				if findString txt "local grounds = #(" != undefined do append ctrls n.position.controller
			)
			ok = ctrls.count > 0
			if ok do (
				gl = "local grounds = #("
				for i = 1 to grounds.count do gl += (if i > 1 then ", " else "") + "g" + i as string
				gl += ")"
				-- Any failure leaves ok false and the caller rebuilds the rig, which makes every script afresh.
				try (
					for c in ctrls do (
						txt = c.script
						a = findString txt "local grounds = #("
						b = findString (substring txt a -1) ")"
						-- First with no ground at all, so the script never reads a variable that is being swapped.
						c.script = (substring txt 1 (a - 1)) + "local grounds = #()" + (substring txt (a + b) -1)
						nOld = 1
						while c.VariableExists ("g" + nOld as string) do (
							c.DeleteVariable ("g" + nOld as string)
							nOld += 1
						)
						for i = 1 to grounds.count do c.AddNode ("g" + i as string) grounds[i]
						c.script = (substring txt 1 (a - 1)) + gl + (substring txt (a + b) -1)
					)
				) catch (
					ok = false
					logLine ("Ground swap failed on " + r.name + ", rebuilding instead: " + getCurrentException())
				)
			)
			if ok do (
				setUserProp r "MaxCarRig_inGrounds" (handlesText grounds)
				MaxCarRig_grids = undefined
				MaxCarRig_grids2 = undefined
				MaxCarRig_rayMemo = undefined
				-- Kerbs along the path are only read with Slow for kerbs and bumps on (it is slow on long roads).
				ca = rigParams r
				path = (nodesFrom (rawProp r "MaxCarRig_inPath"))[1]
				if ca != undefined and isValidNode path and (try (ca.kerbSlow) catch (false)) do (
					bm = findBumps path grounds
					ca.bumpU = bm[1]
					ca.bumpH = bm[2]
				)
				watchRigs()
				logLine ("Ground set without rebuild: " + r.name + ", " + ctrls.count as string + " scripts, grounds " + names grounds)
			)
			ok
		)
		-- Refresh ground: this rig and every other rig that shares one of its ground objects (one road edit
		-- touches every car on it). Returns how many rigs were refreshed.
		fn refreshGround r = (
			local mine, n = 0, other, shared
			mine = rigGrounds r
			for o in shapes where getUserProp o "MaxCarRig" == true and rawProp o "MaxCarRig_inCars" != undefined do (
				other = rigGrounds o
				shared = o == r
				for g in other where findItem mine g != 0 do shared = true
				if shared and setRigGrounds o other do n += 1
			)
			redrawViews()
			logLine ("Refresh ground from " + r.name + ": " + n as string + " rig(s)")
			n
		)
		fn changeRig r path grounds newBottom:undefined newMode:undefined = (
			global MaxCarRig_editRoot
			local newRoot = rebuildRig r path grounds newBottom:newBottom newMode:newMode
			if newRoot != undefined do MaxCarRig_editRoot = newRoot
			showEditRig()
		)
		-- A new ground list for a rig: swapped in place when the rig's scripts allow it (quick, nothing rebuilt),
		-- else the rig is rebuilt with it.
		fn groundsTo r path grounds = (
			global MaxCarRig_editRoot
			local wasSel = r.isSelected
			if path == (nodesFrom (rawProp r "MaxCarRig_inPath"))[1] and setRigGrounds r grounds then (
				MaxCarRig_editRoot = r
				showEditRig()
				redrawViews()
				-- The rig's own ground list (on its modifier) is filled when its panel opens.
				if wasSel do (clearSelection(); select r)
			)
			else changeRig r path grounds
		)
		-- One change to a built rig. action: #add (arg = nodes; groups count as their meshes), #remove (arg = list
		-- index), #surface (every CAR SURFACE object not yet in the list), #find (what lies under the spline),
		-- #ground (Refresh ground: read the ground again after editing it), #path (arg = the new spline).
		fn doChange r action arg = (
			local grounds, path, carAll, surfs, added = #(), wheels, bm, nb
			if not isValidNode r then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else if action == #refresh and rawProp r "MaxCarRig_inCars" != undefined then
				changeRig r (nodesFrom (rawProp r "MaxCarRig_inPath"))[1] (rigGrounds r)
			else if action == #camera then
				undo "Add rig camera" on (select (addCamera r undefined undefined camType:(if arg == undefined then 1 else arg)))
			else if action == #attachCam then
				undo "Attach camera to rig" on (addCamera r arg undefined; select arg)
			-- Traffic from the rig's own panel: arg is the spline, whose saved settings are used.
			else if action == #traffic or action == #trafficClear then
				MaxCarRig_Traffic.runFor arg action
			else if rawProp r "MaxCarRig_inCars" == undefined then say "This rig was built with an older version. Remove it and build it once more; after that it can be changed." title:"Car Rig"
			else if action == #mode then (
				-- Per wheel needs the rig's four wheels and some ground; the other modes rebuild as they are.
				wheels = for n in nodesFrom (rawProp r "MaxCarRig_inWheels") where isValidNode n collect n
				grounds = rigGrounds r
				if arg == getUserProp r "MaxCarRig_inMode" then say ("This rig is already in " + modeNames[arg] + " mode.") title:"Car Rig"
				else if arg == 3 and wheels.count < 4 then say "Per wheel needs the car's four wheels, and this rig was built without them.\n\nRemove the rig, set the four wheels in the Cars list, choose Per wheel and build again." title:"Car Rig"
				else if arg == 3 and grounds.count == 0 then say "Per wheel needs ground under the wheels, and this rig has none.\n\nAdd ground first (Add selected ground or Add CAR SURFACE), then change the mode." title:"Car Rig"
				else (
					logLine ("Rig mode: " + r.name + " to " + modeNames[arg])
					changeRig r (nodesFrom (rawProp r "MaxCarRig_inPath"))[1] grounds newMode:arg
				)
			)
			else if action != #path and action != #bottom and action != #makeBottom and getUserProp r "MaxCarRig_inMode" == 1 then say "This rig is in Simple mode, which does not use ground." title:"Car Rig"
			else (
				grounds = rigGrounds r
				path = (nodesFrom (rawProp r "MaxCarRig_inPath"))[1]
				carAll = withDescendants (for n in nodesFrom (rawProp r "MaxCarRig_inCars") where isValidNode n collect n)
				case action of (
					#add: added = for o in withDescendants arg where geoFilt o and not isGroupHead o and findItem grounds o == 0 and findItem carAll o == 0 and getUserProp o "MaxCarRig" != true and not inRig o collect o
					#surface: (
						surfs = for n in objects where matchPattern (tagOf n) pattern:"CAR_SURFACE*" or tagOf n == "SURFACE" collect n
						added = for g in withDescendants surfs where geoFilt g and findItem grounds g == 0 collect g
					)
					#remove: if arg >= 1 and arg <= grounds.count do (deleteItem grounds arg; added = #(); groundsTo r path grounds)
					#find: added = for g in (MaxCarRig_Test.findGroundUnder #(path) carAll) where findItem grounds g == 0 collect g
					#ground: (
						added = #()
						say ("Ground read again on " + (refreshGround r) as string + " rig(s).") title:"Car Rig"
					)
					#path: (path = arg; added = undefined)
					#bottom: (
						added = #()
						if findItem carAll arg != 0 then say (arg.name + " is part of this car. BOTTOM must be a separate object (a Point helper is best).") title:"Car Rig"
						else if inRig arg then say (arg.name + " already belongs to a rig.") title:"Car Rig"
						else changeRig r path grounds newBottom:arg
					)
					-- Make BOTTOM: a new one under the car where it is now (on the tyres' lowest point), used at once
					-- and selected, so it can be moved and then Update rig from helpers pressed. The old one goes if the
					-- tool made it (a leftover BOTTOM once made Detect give several cars the same one).
					#makeBottom: (
						added = #()
						bm = (nodesFrom (rawProp r "MaxCarRig_inBottom"))[1]
						wheels = for n in nodesFrom (rawProp r "MaxCarRig_inWheels") where isValidNode n collect n
						nb = makeBottom (for n in carAll where superClassOf n == GeometryClass and findItem wheels n == 0 collect n) wheels:wheels
						changeRig r path grounds newBottom:nb
						if isValidNode bm and bm != nb and matchPattern bm.name pattern:"CarRig_BOTTOM*" and not inRig bm do delete bm
						if isValidNode nb do select nb
						logLine ("Made BOTTOM " + nb.name + " for " + r.name)
					)
				)
				if action != #bottom and action != #makeBottom and action != #remove and action != #ground do case of (
					(added == undefined): changeRig r path grounds
					(added.count > 0): groundsTo r path (grounds + added)
					(action == #add): say "Nothing to add. Pick ground objects that are not the car, the rig or already in the list." title:"Car Rig"
					(action == #surface): say "No new CAR SURFACE objects found. Every one is already in this rig's ground list." title:"Car Rig"
					(action == #find): say "Nothing new under the spline. Everything the spline runs over is already ground." title:"Car Rig"
				)
			)
		)
		-- The rig's own modifier panel asks for changes through here. The rebuild deletes that modifier, so it
		-- waits for the button click to finish (a short timer) instead of running inside it.
		fn runQueued s e = (
			global MaxCarRig_job
			local j = MaxCarRig_job
			s.Stop()
			MaxCarRig_job = undefined
			if j != undefined do doChange j[1] j[2] j[3]
		)
		fn queueChange r action arg = (
			global MaxCarRig_job, MaxCarRig_jobTimer
			MaxCarRig_job = #(r, action, arg)
			if MaxCarRig_jobTimer == undefined do (
				MaxCarRig_jobTimer = dotNetObject "System.Windows.Forms.Timer"
				MaxCarRig_jobTimer.Interval = 50
				dotNet.addEventHandler MaxCarRig_jobTimer "Tick" runQueued
				dotNet.setLifetimeControl MaxCarRig_jobTimer #mxs
			)
			MaxCarRig_jobTimer.Start()
		)
		-- Puts the cars on the paths: shuffled, then dealt out one path at a time, so each path gets an even share.
		-- Cars not built get the path in their Spline part; with Built rigs too, rigged cars are rebuilt on theirs.
		-- Random start points for cars cs, on the path each one has now (a rig's spline, or a listed car's Spline
		-- part). The first 70% of each path is cut into one stretch per car on it, in random order, and each car
		-- starts at a random point in the first 70% of its stretch: even a car alone on a path gets a random start,
		-- and cars sharing a path never start on top of each other. A path too short for 8 m stretches falls back
		-- to 8 m gaps squeezed to fit. The start point is the rig's Forward offset: set now on built rigs, at build
		-- on the rest. Returns #(cars placed, cars with no path, rigs whose scripts are too old for an offset).
		fn randomStarts cs = (
			-- Max 2026 throws "Bad free thunk" when a for-loop's variable has the name of a declared local, or a
			-- for-collect inside a nested expression reads the function's locals. So: loop variables (ci, pk, pj,
			-- pq) are never declared, and every list is built in its own statement.
			local keys = #(), groups = #(), sp, kk, len, slot, tmp, sw, d, pos, car, done = 0, noPath = 0, old = #(), spaceM = units.decodeValue "8m", scr
			for ci in cs do (
				sp = if isValidNode carList[ci][6] then (nodesFrom (rawProp carList[ci][6] "MaxCarRig_inPath"))[1] else carList[ci][1][7]
				if isValidNode sp then (
					kk = findItem keys sp
					if kk == 0 do (
						append keys sp
						append groups #()
						kk = keys.count
					)
					append groups[kk] ci
				) else noPath += 1
			)
			for pk = 1 to keys.count do (
				for pq = groups[pk].count to 2 by -1 do (
					sw = random 1 pq
					tmp = groups[pk][pq]
					groups[pk][pq] = groups[pk][sw]
					groups[pk][sw] = tmp
				)
				len = curveLength keys[pk] 1
				slot = len * 0.7 / groups[pk].count
				pos = #()
				for pj = 1 to groups[pk].count do
					append pos (if slot >= spaceM then (pj - 1 + random 0.0 0.7) * slot else amin ((pj - 1) * spaceM) (len * 0.7))
				for pj = 1 to groups[pk].count do (
					car = groups[pk][pj]
					d = pos[pj]
					while carList[car].count < 7 do append carList[car] undefined
					carList[car][7] = d
					if isValidNode carList[car][6] do (
						-- Rigs built before 0.26.1 have scripts without the Forward offset until they are refreshed.
						scr = (try (carList[car][6].transform.controller.script) catch ("")) as string
						if findString scr "offFwd" == undefined then append old carList[car][6].name
						else setStartGap carList[car][6] d
					)
					logLine ("Start point: car " + car as string + " " + (units.formatValue d) + " along " + keys[pk].name)
					done += 1
				)
			)
			#(done, noPath, old)
		)
		-- Puts the cars on the paths: shuffled, then dealt out one path at a time, so each path gets an even share.
		-- Cars not built get the path in their Spline part; with Built rigs too, rigged cars are rebuilt on theirs.
		-- Written flat (early return, one statement per list, loop variables never declared) for Max 2026's
		-- "Bad free thunk" error, which fix6 hit here.
		fn spreadCars withBuilt withStarts = (
			local todo = #(), kk, tmp, sw, sp, car, cur, moved = 0, rebuilt = 0, tally = #(), r = undefined, msg
			showPaths()
			if pathList.count == 0 do (
				say "No paths listed. Press Find PATH splines, or select splines and press Add selected." title:"Car Rig"
				return undefined
			)
			for ci = 1 to carList.count do
				if isValidNode carList[ci][1][1] and (if isValidNode carList[ci][6] then withBuilt else not isBuilt ci) do append todo ci
			for ti = todo.count to 2 by -1 do (
				sw = random 1 ti
				tmp = todo[ti]
				todo[ti] = todo[sw]
				todo[sw] = tmp
			)
			for pk = 1 to pathList.count do append tally 0
			for ti = 1 to todo.count do (
				car = todo[ti]
				kk = (mod (ti - 1) pathList.count) as integer + 1
				sp = pathList[kk]
				tally[kk] += 1
				if isValidNode carList[car][6] then (
					cur = (nodesFrom (rawProp carList[car][6] "MaxCarRig_inPath"))[1]
					if cur != sp do (
						logLine ("Paths: rebuild " + carList[car][6].name + " on " + sp.name)
						doChange carList[car][6] #path sp
						rebuilt += 1
						-- A rebuild makes a new rig root: the list follows it.
						syncScene()
					)
				) else (
					carList[car][1][7] = sp
					logLine ("Paths: car " + car as string + " on " + sp.name)
				)
				moved += 1
			)
			if withStarts do r = randomStarts todo
			if MaxCarRig_Traffic != undefined do try (MaxCarRig_Traffic.makeAll withStarts) catch (logLine ("Traffic with Shuffle failed: " + getCurrentException()))
			syncScene()
			if todo.count == 0 then msg = "No cars to place. Built cars are only moved with Built rigs too ticked."
			else (
				msg = moved as string + " car(s) placed"
				if rebuilt > 0 do msg += ", " + rebuilt as string + " rig(s) rebuilt"
				msg += ":"
				for pk = 1 to pathList.count do msg += "\n  " + pathList[pk].name + ": " + tally[pk] as string
				if r != undefined and r[3].count > 0 do
					msg += "\n\nThese rigs are too old for start points; press Refresh on them, then Random start points:\n" + listText r[3]
			)
			say msg title:"Car Rig"
		)
		-- Random start points on their current paths, for the picked cars (or all cars when one or none is picked).
		on btnStarts pressed do doStarts()
		on btnPaths pressed do doPlace()
		on btnSpread pressed do spreadCars cbSpreadBuilt.checked cbSpreadGap.checked

		-- Proxies for every rig in the scene (and no more Display as Box left from earlier builds).
		fn setProxies state = (
			local n = 0
			for c = 1 to carList.count do for o in carParts c do o.boxmode = false
			for r in shapes where getUserProp r "MaxCarRig" == true do (setRigProxy r state; n += 1)
			logLine ("Proxies " + (if state then "on" else "off") + ": " + n as string + " rigs")
			n
		)
		-- Fast preview: each rig keeps its own Collision detail in MaxCarRig_fullSteps (0 = none kept) and gets 4.
		fn setFastPreview state = (
			local ca, keep, n = 0
			for r in shapes where getUserProp r "MaxCarRig" == true and (ca = rigParams r) != undefined do (
				keep = getUserProp r "MaxCarRig_fullSteps"
				if state then (
					if keep == undefined or keep == 0 do (
						setUserProp r "MaxCarRig_fullSteps" ca.tyreSteps
						ca.tyreSteps = amin ca.tyreSteps 4
					)
				) else if keep != undefined and keep != 0 do (
					ca.tyreSteps = keep
					setUserProp r "MaxCarRig_fullSteps" 0
				)
				n += 1
			)
			logLine ("Fast preview " + (if state then "on" else "off") + ": " + n as string + " rigs")
			n
		)
		-- The two boxes show what the scene holds (read with the rigs on open).
		fn showSpeedState = (
			local anyFast = false, k
			-- Ticked only when the scene shows proxies: new rigs show the car mesh unless asked.
			cbProxy.checked = (for o in geometry where getUserProp o "MaxCarRig_proxy" == true and not o.isHidden collect o).count > 0
			for r in shapes where getUserProp r "MaxCarRig" == true do (
				k = getUserProp r "MaxCarRig_fullSteps"
				if k != undefined and k != 0 do anyFast = true
			)
			cbFast.checked = anyFast
		)
		on cbProxy changed st do undo "Car rig proxies" on (setProxies st)
		on cbFast changed st do doFast st

		-- Rigs built before 0.26 could use another rigged car as ground, which loops ("Call stack overflow" from
		-- every Script Controller). Runs when the tool opens: such rigs are rebuilt (as Refresh does, settings and
		-- keys kept) without that ground and with the 0.26 scripts.
		fn repairLoops = (
			local bad, h
			bad = for r in objects where getUserProp r "MaxCarRig" == true and (h = rawProp r "MaxCarRig_inGrounds") != undefined and \
				rawProp r "MaxCarRig_inCars" != undefined and findString ((try (r.transform.controller.script) catch ("")) as string) "freeGround" == undefined and \
				(for g in nodesFrom h where isValidNode g and inRig g collect g).count > 0 collect r
			if bad.count > 0 and askYes (bad.count as string + " car rig(s) use another rigged car as ground, which makes 3ds Max loop (Call stack overflow errors).\n\nRebuild them now without that ground? Settings and keys are kept.") title:"Car Rig" do
				for r in bad where isValidNode r do (
					logLine ("Repair loop: " + r.name)
					rebuildRig r (nodesFrom (rawProp r "MaxCarRig_inPath"))[1] (rigGrounds r)
				)
		)
		on MaxCarRig_UI close do (
			callbacks.removeScripts id:#MaxCarRigSel
			callbacks.removeScripts id:#MaxCarRigFile
		)

		on btnRemove pressed do doRemove()

		-- PART 9. Actions. The button handlers above call these, and so does the PySide panel (CarRigUI.py), which
		-- drives this rollout from a hidden copy of the dialog. They sit last so they can call every fn above.
		fn doPathFind = (
			local n = addPaths (findPathSplines())
			logLine ("Paths found: " + n as string + " new, " + names pathList)
			if pathList.count == 0 do say "No splines with PATH in the name." title:"Car Rig"
		)
		fn doPathAdd = (
			local picked = for o in selection where shapeFilt o and not inRig o and getUserProp o "MaxCarRig" != true collect o
			if picked.count == 0 then say "Select one or more splines in the viewport first (not a rig rectangle)." title:"Car Rig"
			else (addPaths picked; logLine ("Paths: " + names pathList))
		)
		fn doPathDel = (
			local i = lbPaths.selection
			if i > 0 and i <= pathList.count do (deleteItem pathList i; showPaths())
		)
		fn doDetect = (
			local bodies, t0 = timeStamp(), skip, found
			logLine "Auto detect cars"
			bodies = findBodies()
			-- Built cars stay in the list; the rest are found again.
			carList = for e in carList where isValidNode e[6] collect e
			picks = #()
			-- The call is in brackets: inside a function call's arguments a bare call can be misread.
			for b in bodies do append carList (newEntry (detectSlots b) #())
			dedupe()
			refreshUI()
			syncScene()
			addPaths (findPathSplines())
			logLine ("Paths listed: " + names pathList)
			-- No CAR SURFACE names: the ground list is filled from what lies under the paths (the cars themselves
			-- skipped), the same search the self-test uses, so Body and Per wheel builds have ground.
			groundList = for g in groundList where isValidNode g collect g
			if groundList.count == 0 and pathList.count > 0 and MaxCarRig_Test != undefined do (
				skip = #()
				for li = 1 to carList.count do join skip (carParts li)
				found = MaxCarRig_Test.findGroundUnder pathList skip
				if found.count > 0 do (
					groundList = found
					rbGround.state = 1
					refreshUI()
				)
				logLine ("Ground found under the paths: " + names found)
			)
			logLine ("Auto detect took " + (timeStamp() - t0) as string + " ms for " + carList.count as string + " cars")
			if bodies.count == 0 do say "No cars found. Name each car's body BODY (RED_BODY, BODY_2... for several cars), or select a car and press Add selected. Cars already rigged are skipped." title:"Car Rig"
		)
		fn doAddSelected = (
			local sel = for o in selection collect o, inside, w, sl, tops
			if sel.count == 0 then say "Select the car (body and wheels, or its group) first." title:"Car Rig"
			else (
				inside = withDescendants sel
				tops = topLevel sel
				sl = #(tops[1], undefined, undefined, undefined, undefined, undefined, undefined)
				for i = 1 to 4 do (
					w = (for n in inside where carKey n wheelTags[i] != undefined collect n)[1]
					if w != undefined do sl[i + 1] = w
				)
				append carList (newEntry sl (if tops.count > 1 then sel else #()))
				if groundList.count == 0 do findSurfaces()
				refreshUI()
				logLine ("Car added from selection: " + names sel)
				dedupe()
				fillTree()
				tv.SelectedNode = tv.Nodes.Item[carList.count - 1]
			)
		)
		fn doRemoveCars = (
			local cs = sort (chosenCars())
			for i = cs.count to 1 by -1 do deleteItem carList cs[i]
			picks = #()
			lastPick = undefined
			fillTree()
			showCarProps()
		)
		fn doPickBottom o = (
			local p = chosen()
			if p == undefined then say "Select a car in the list first." title:"Car Rig"
			else setBottom p[1] o
		)
		fn doMakeBottom = (
			local p = chosen(), c, parts, b
			if p == undefined then say "Select a car in the list first." title:"Car Rig"
			else (
				c = p[1]
				parts = if carList[c][3].count > 0 then (for n in carList[c][3] where isValidNode n collect n) else if isValidNode carList[c][1][1] then withDescendants #(carList[c][1][1]) else #()
				parts += for k = 2 to 5 where isValidNode carList[c][1][k] collect carList[c][1][k]
				if parts.count == 0 then say "This car has no body yet." title:"Car Rig"
				else if canChange c do (
					undo "Create BOTTOM" on (b = makeBottom parts)
					setBottom c b
					select b
				)
			)
		)
		fn doPickSlot o = (
			local p = chosen()
			if p == undefined or p.count < 2 then say "Select a part in the list first (Body, a wheel, BOTTOM or Spline)." title:"Car Rig"
			else if p[2] == 7 and not shapeFilt o then say "The Spline part takes a spline." title:"Car Rig"
			else if inRig o then say (o.name + " is already part of a rig.") title:"Car Rig"
			else if canChange p[1] do (
				-- A wheel picked inside a closed group stands for that wheel group.
				if p[2] >= 2 and p[2] <= 5 do (
					carNodes = if isValidNode carList[p[1]][1][1] then withDescendants #(carList[p[1]][1][1]) else #()
					o = partOf o
				)
				for c in carList do for k = 1 to 6 where c[1][k] == o do c[1][k] = undefined
				carList[p[1]][1][p[2]] = o
				fillTree()
			)
		)
		fn doClearSlot = (
			local p = chosen()
			if p != undefined and p.count == 2 and canChange p[1] do (carList[p[1]][1][p[2]] = undefined; fillTree())
		)
		fn doCarColour col = (
			for c in chosenCars() do (
				carList[c][4] = col
				paintRig carList[c][6] col
			)
			fillTree()
		)
		fn doCarMatte v = (
			local cs = chosenCars(), mattes
			if cs.count > 0 do (
				for c in cs do setMatteID c v
				-- A call's result is put in a variable before reading .count: MaxScript cannot parse f().count.
				if isVray() do (
					mattes = ourMattes()
					if mattes.count > 0 do try (makeMattes()) catch (logLine ("MultiMatte update failed: " + getCurrentException()))
				)
				fillTree()
			)
		)
		fn doBuild = (
			local cs = chosenCars(), msg
			if cbAllCars.checked then buildAll()
			else if cs.count == 0 then say (if carList.count == 0 then "Press Detect first." else "Select a car (or any of its parts) in the list.") title:"Car Rig"
			else (
				builtNow = #()
				for c in cs do buildCar c
				fillTree()
				msg = ""
				for ci in cs do msg += carList[ci][2] + "\n"
				if builtNow.count > 0 then select builtNow else say (msg + "\nLog: " + logPath) title:"Car Rig"
			)
			-- Traffic set on the paths is made with the build.
			if MaxCarRig_Traffic != undefined do try (
				msg = MaxCarRig_Traffic.makeAll false
				if msg != "" do logLine ("Traffic with Build:" + substituteString msg "\n" " | ")
			) catch (logLine ("Traffic with Build failed: " + getCurrentException()))
		)
		fn doRefresh = (
			local root = (for o in selection where getUserProp o "MaxCarRig" == true collect o)[1], all
			if cbAllCars.checked then (
				all = for o in shapes where getUserProp o "MaxCarRig" == true and rawProp o "MaxCarRig_inCars" != undefined collect o
				if all.count == 0 then say "No rigs in the scene to refresh." title:"Car Rig"
				else for r in all where isValidNode r do rebuildRig r (nodesFrom (rawProp r "MaxCarRig_inPath"))[1] (for g in nodesFrom (rawProp r "MaxCarRig_inGrounds") where isValidNode g collect g)
			)
			else if root == undefined then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else if rawProp root "MaxCarRig_inCars" == undefined then say "This rig was built with an older version. Remove it and build it once more; after that Refresh works." title:"Car Rig"
			else rebuildRig root (nodesFrom (rawProp root "MaxCarRig_inPath"))[1] (for n in nodesFrom (rawProp root "MaxCarRig_inGrounds") where isValidNode n collect n)
		)
		fn doRemove = (
			local roots = for o in selection where getUserProp o "MaxCarRig" == true collect o
			if cbAllCars.checked do roots = for o in shapes where getUserProp o "MaxCarRig" == true collect o
			if roots.count == 0 then say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else if askYes ("Remove " + roots.count as string + " rig(s)? The car stays where it is on the current frame and the rig helpers are deleted.") title:"Car Rig" do
				undo "Remove car rig" on (for r in roots do (logLine ("Remove rig: " + r.name); removeRig r))
			syncScene()
		)
		fn doStarts = (
			local cs = chosenCars(), r
			if cs.count < 2 do (
				cs = #()
				for ci = 1 to carList.count do append cs ci
			)
			if cs.count == 0 then say "No cars in the list. Press Detect, or open a scene with rigs." title:"Car Rig"
			else (
				undo "Random start points" on (r = randomStarts cs)
				-- Traffic copies get new places too (a new seed on each path with traffic).
				if MaxCarRig_Traffic != undefined do try (MaxCarRig_Traffic.makeAll true) catch (logLine ("Traffic with Random starts failed: " + getCurrentException()))
				syncScene()
				say (r[1] as string + " car(s) given a random start point. Built rigs move now; the rest when built." + \
					(if r[2] > 0 then ("\n" + r[2] as string + " car(s) have no spline yet: give them one first (Paths, or their Spline part).") else "") + \
					(if r[3].count > 0 then ("\n\nThese rigs are too old for start points; press Refresh on them, then try again:\n" + listText r[3]) else "")) title:"Car Rig"
			)
		)
		fn doPlace = (
			local picked = for o in selection where shapeFilt o and not inRig o and getUserProp o "MaxCarRig" != true collect o
			pathList = for pp in pathList where isValidNode pp collect pp
			if pathList.count == 0 do addPaths picked
			logLine ("Paths: " + names pathList)
			spreadCars cbSpreadBuilt.checked cbSpreadGap.checked
			showPaths()
		)
		fn doGroundAdd = (
			-- The car is usually still selected here; skip its parts so it never becomes its own ground.
			local carAll = withDescendants (for n in carNodes where isValidNode n collect n)
			local sel = for o in selection collect o
			local added = #(), skipped = #(), why
			-- Grounds deleted from the scene (or lost to a scene reload) drop out first, or they show as "-".
			groundList = for g in groundList where isValidNode g collect g
			for o in sel do (
				-- Group heads are skipped quietly: their member meshes in the same selection are the ground.
				why = case of (
					(findItem groundList o != 0): undefined
					(findItem carAll o != 0): "part of the car"
					(inRig o): "part of a rigged car"
					(isGroupHead o): undefined
					(not geoFilt o): "not geometry (" + (classOf o) as string + ")"
					default: undefined
				)
				if why != undefined then append skipped (o.name + ": " + why)
				else if findItem groundList o == 0 and not isGroupHead o do append added o
			)
			join groundList added
			logLine ("Ground add. Selected: " + names sel + " | added: " + names added + " | skipped: " + listText skipped + " | list now: " + names groundList)
			refreshUI()
			if sel.count == 0 then say "Select the ground objects in the viewport first, then press Add selected." title:"Car Rig"
			else if added.count == 0 and skipped.count > 0 do
				say ("Nothing added.\n\n" + listText skipped + "\n\nIf a ground object shows as part of the car, press Use selection as car again with only the car selected.") title:"Car Rig"
		)
		fn doGroundDel = (
			local valid = for g in groundList where isValidNode g collect g
			if lbGround.selection > 0 do deleteItem valid lbGround.selection
			groundList = valid
			logLine ("Ground remove. List now: " + names groundList)
			refreshUI()
		)
		fn doGroundClear = (
			groundList = #()
			logLine "Ground list cleared"
			refreshUI()
		)
		fn doFast st = (
			if setFastPreview st == 0 do say "No rigs in the scene yet. Fast preview works on built rigs." title:"Car Rig"
		)
		-- The PySide panel's view of the tool: one JSON text with the car list, paths, ground and settings. The panel
		-- asks for it a few times a second and redraws when it changes. Plain loops only (Max 2026 thunk errors).
		fn jsStr s = (
			s = substituteString (s as string) "\\" "\\\\"
			s = substituteString s "\"" "\\\""
			s = substituteString s "\r" ""
			s = substituteString s "\n" " "
			s = substituteString s "\t" " "
			"\"" + s + "\""
		)
		-- Numbers for the panel's JSON: undefined, nan or infinity would make the whole state unreadable.
		fn jsNum v = (
			local f = try (v as float) catch (undefined)
			if not isKindOf f Float or f != f or abs f > 1e30 do f = 0.0
			formattedPrint f format:".4f"
		)
		fn jsInt v = (
			local n = try (v as integer) catch (undefined)
			if isKindOf n Integer then n as string else "0"
		)
		fn jsBool b = if b == true then "true" else "false"
		fn jsInts a = (
			local s = "["
			for i = 1 to a.count do s += (if i > 1 then "," else "") + (a[i] as integer) as string
			s + "]"
		)
		local trafficLogged = false
		fn pyState = (
			global MaxCarRig_editRoot
			local s, e, sl, miss, spd, rigs = 0, p = chosen(), m = units.decodeValue "1m", nm, col, fr, cnt
			for r in shapes where getUserProp r "MaxCarRig" == true do rigs += 1
			s = "{\"version\":" + jsStr toolVersion + ",\"build\":" + jsStr toolBuild + ",\"rigs\":" + rigs as string
			s += ",\"cars\":["
			for c = 1 to carList.count do (
				e = carList[c]
				sl = e[1]
				miss = #()
				for k = 1 to 5 where not isValidNode sl[k] do append miss slotNames[k]
				nm = "["
				for k = 1 to 7 do nm += (if k > 1 then "," else "") + jsStr (if isValidNode sl[k] then sl[k].name else "")
				nm += "]"
				spd = carSpeed c
				col = if isKindOf e[4] Color then e[4] else (color 210 200 185)
				fr = carFrames c
				s += (if c > 1 then "," else "") + "{\"slots\":" + nm + \
					",\"status\":" + jsStr e[2] + ",\"built\":" + jsBool (isBuilt c) + ",\"objects\":" + e[3].count as string + \
					",\"colour\":" + jsInts #(col.r, col.g, col.b) + ",\"id\":" + jsInt e[5] + \
					",\"speed\":" + (if spd == undefined then "0" else jsNum spd[1]) + ",\"unit\":" + (if spd == undefined then "0" else jsInt spd[2]) + \
					",\"frames\":" + jsInt fr + ",\"missing\":" + miss.count as string + \
					",\"rig\":" + jsStr (if isValidNode e[6] then e[6].name else "") + "}"
			)
			s += "],\"picks\":" + jsInts picks + ",\"chosen\":" + (if p == undefined then "[]" else jsInts p)
			s += ",\"paths\":["
			cnt = 0
			for pp in pathList where isValidNode pp do (
				cnt += 1
				s += (if cnt > 1 then "," else "") + "{\"name\":" + jsStr pp.name + ",\"metres\":" + jsNum ((curveLength pp 1) / m) + ",\"cars\":" + jsStr (carsOnPath pp) + "}"
			)
			s += "],\"grounds\":["
			cnt = 0
			for g in groundList where isValidNode g do (
				cnt += 1
				s += (if cnt > 1 then "," else "") + jsStr g.name
			)
			s += "],\"mode\":" + rbMode.state as string + ",\"groundMode\":" + rbGround.state as string + \
				",\"allCars\":" + jsBool cbAllCars.checked + ",\"ownLayers\":" + jsBool cbRigLayer.checked + \
				",\"proxies\":" + jsBool cbProxy.checked + ",\"fast\":" + jsBool cbFast.checked + \
				",\"spreadBuilt\":" + jsBool cbSpreadBuilt.checked + ",\"spreadGap\":" + jsBool cbSpreadGap.checked + \
				",\"ray\":" + jsNum spRay.value + ",\"centre\":" + ddCentre.selection as string + ",\"fwd\":" + ddFwd.selection as string + \
				",\"ahead\":" + jsNum spAhead.value + ",\"steer\":" + jsNum spSteer.value + ",\"bank\":" + jsNum spBank.value
			s += ",\"units\":" + jsStr (units.SystemType as string) + ",\"fps\":" + frameRate as string + \
				",\"start\":" + (animationRange.start.frame as integer) as string + ",\"end\":" + (animationRange.end.frame as integer) as string + \
				",\"editRig\":" + jsStr (if isValidNode MaxCarRig_editRoot then MaxCarRig_editRoot.name else "") + ",\"metre\":" + jsNum m
			-- The right-hand panels keep their settings on their own rollouts.
			if MaxCarRig_Change != undefined and MaxCarRig_Change.open do (
				s += ",\"edit\":{\"grounds\":["
				cnt = 0
				for g in MaxCarRig_Change.lbEditGround.items do (
					cnt += 1
					s += (if cnt > 1 then "," else "") + jsStr g
				)
				s += "],\"label\":" + jsStr MaxCarRig_Change.lblEdit.text + ",\"mode\":" + MaxCarRig_Change.rbEditMode.state as string + \
					",\"side\":" + jsNum MaxCarRig_Change.spOffSide.value + ",\"fwd\":" + jsNum MaxCarRig_Change.spOffFwd.value + \
					",\"z\":" + jsNum MaxCarRig_Change.spOffZ.value + "}"
			)
			-- A Traffic failure must never cost the panel the rest of the state; it goes to the log once.
			-- Traffic is read whatever its .open says: in Max 2026 it read false in the hidden window while its
			-- functions and controls worked (the self-test used them), and that hid Instances from the panel.
			if MaxCarRig_Traffic != undefined do try (
				MaxCarRig_Traffic.fillTraffic()
				s += ",\"traffic\":" + MaxCarRig_Traffic.pyTrState()
			) catch (
				if not trafficLogged do (logLine ("Traffic state failed: " + getCurrentException()); trafficLogged = true)
			)
			if MaxCarRig_Matte != undefined and MaxCarRig_Matte.open do
				s += ",\"matte\":{\"mode\":" + MaxCarRig_Matte.rbMatte.state as string + ",\"first\":" + MaxCarRig_Matte.spMatteFirst.value as string + \
					",\"last\":" + MaxCarRig_Matte.spMatteLast.value as string + "}"
			if MaxCarRig_Bake != undefined and MaxCarRig_Bake.open do
				s += ",\"bake\":{\"range\":" + MaxCarRig_Bake.rbBakeRange.state as string + ",\"from\":" + MaxCarRig_Bake.spBakeFrom.value as string + \
					",\"to\":" + MaxCarRig_Bake.spBakeTo.value as string + ",\"all\":" + jsBool MaxCarRig_Bake.cbBakeAllRigs.checked + \
					",\"replace\":" + jsBool MaxCarRig_Bake.cbBakeReplace.checked + "}"
			if MaxCarRig_Test != undefined and MaxCarRig_Test.open do
				s += ",\"test\":{\"scene\":" + MaxCarRig_Test.rbTestScene.state as string + ",\"pass\":" + MaxCarRig_Test.nPass as string + \
					",\"warn\":" + MaxCarRig_Test.nWarn as string + ",\"fail\":" + MaxCarRig_Test.nFail as string + "}"
			s + "}"
		)
		-- The panel's list selection: cur is the car with the focus (0 = none), cs every picked car, part 1-7 a part
		-- of cur (0 = the car itself). As in the classic list, picking several cars selects their rigs.
		fn pySelect cur cs part = (
			local roots = #(), n
			picks = #()
			for x in cs where x >= 1 and x <= carList.count do append picks x
			if cur >= 1 and cur <= carList.count and listOpen() and cur <= tv.Nodes.Count then (
				lastPick = cur
				n = tv.Nodes.Item[cur - 1]
				if part >= 1 and part <= 7 and part <= n.Nodes.Count do n = n.Nodes.Item[part - 1]
				tv.SelectedNode = n
			) else if listOpen() do try (tv.SelectedNode = undefined) catch ()
			paintPicks()
			showCarProps()
			if picks.count > 1 do (
				for pc in picks where isValidNode carList[pc][6] do append roots carList[pc][6]
				if roots.count > 0 do select roots
			)
		)
		-- Presets (saved by the PySide panel as JSON files): the rig part is these Car Rig modifier settings.
		-- Per-car things (spline, progress, speed keys, offsets, wheel size, bumps) stay out. Lengths are kept in
		-- metres so a preset works in any scene units.
		fn presetKeys = #(#carType, #suspType, #lookType, #lookAhead, #steerMax, #reverse, #easeOn, #easeStart, #easeStop, \
			#pathSmooth, #bank, #bankTime, #maxBank, #diveSquat, #startTime, #pitchTime, #maxPitch, #spin, #suspension, #travel, \
			#rayUp, #tyreSteps, #liftSmooth, #realistic, #bodyFollow, #bodyLag, #proxyOn, #showHelpers, #camStab, #camLevel, \
			#camType, #cornerSlow, #cornerSpeed, #cornerRadius, #brakeG, #kerbSlow)
		fn presetLengths = #(#lookAhead, #travel, #rayUp, #cornerRadius)
		-- The rigs a preset is read from or applied to: the selected rigs, else the one Edit rig follows.
		fn presetRoots = (
			global MaxCarRig_editRoot
			local roots = for o in selection where getUserProp o "MaxCarRig" == true and rigParams o != undefined collect o
			if roots.count == 0 and isValidNode MaxCarRig_editRoot and rigParams MaxCarRig_editRoot != undefined do roots = #(MaxCarRig_editRoot)
			roots
		)
		-- One rig's settings as JSON, or "{}" when no rig is selected.
		fn rigPresetText = (
			local roots = presetRoots(), ca, v, s = "", m = units.decodeValue "1m", keys = presetKeys(), lens = presetLengths()
			if roots.count == 0 do return "{}"
			ca = rigParams roots[1]
			for k in keys do (
				v = try (getProperty ca k) catch (undefined)
				if v != undefined do (
					if findItem lens k != 0 do v = v / m
					s += (if s == "" then "" else ",") + jsStr (k as string) + ":" + (if isKindOf v BooleanClass then jsBool v else jsNum v)
				)
			)
			"{" + s + "}"
		)
		-- Sets the preset's rig settings on roots (the selected rigs when roots is undefined). Returns how many rigs.
		fn applyRigPreset roots pKeys pVals = (
			local ca, cur, v, m = units.decodeValue "1m", n = 0, known = presetKeys(), lens = presetLengths()
			if roots == undefined do roots = presetRoots()
			for r in roots where isValidNode r and (ca = rigParams r) != undefined do (
				for i = 1 to pKeys.count where findItem known pKeys[i] != 0 do (
					cur = try (getProperty ca pKeys[i]) catch (undefined)
					if cur != undefined do (
						v = pVals[i]
						if findItem lens pKeys[i] != 0 do v = v * m
						if isKindOf cur Integer then v = v as integer
						else if isKindOf cur BooleanClass then v = (v == true or v == 1)
						else v = v as float
						with animate off (try (setProperty ca pKeys[i] v) catch (logLine ("Preset " + pKeys[i] as string + " on " + r.name + " failed: " + getCurrentException())))
					)
				)
				if findItem pKeys #proxyOn != 0 do try (setRigProxy r ca.proxyOn) catch ()
				n += 1
			)
			logLine ("Preset rig settings applied to " + n as string + " rig(s)")
			n
		)

		-- Double-click on a part: select it in the viewport.
		fn pyShowPart c k = (
			local n
			if c >= 1 and c <= carList.count do (
				n = carList[c][1][(if k >= 1 and k <= 7 then k else 1)]
				if isValidNode n do select n
			)
		)
		on btnGuide pressed do doGuide()
	)

	-- The rest of the tool as folding panels under the main one (all in one floater, see on execute).
	rollout MaxCarRig_Change "Edit rig" width:540
	(
		fn isShape o = superClassOf o == Shape
		group "Select a rig rectangle first"
		(
			label lblEdit "No rig selected" align:#left
			listbox lbEditGround height:3 width:488
			button btnEditAdd "Add selected ground" width:240 height:26 across:2
			button btnEditDel "Remove from list" width:240 height:26
			button btnEditSurf "Add CAR SURFACE" width:240 height:26 across:2
			pickbutton pbEditPath "New spline for selected rigs" filter:isShape width:240 height:26
			button btnEditFind "Add ground under spline" width:240 height:26 across:2 \
				tooltip:"Adds every object this rig's spline runs over that is not ground yet."
			button btnEditGround "Refresh ground" width:240 height:26 \
				tooltip:"Reads the ground again after you edit it, for this rig and every rig sharing its ground."
			button btnEditMakeBottom "Make new BOTTOM" width:240 height:26 across:2 \
				tooltip:"Puts a new BOTTOM under the car and uses it. Move it, then Update rig from helpers on the rig."
			pickbutton pbEditBottom "Pick BOTTOM for this rig" width:240 height:26 \
				tooltip:"Place a helper where the car should meet the ground (at the current frame), then pick it. Settings and keys are kept."
			radiobuttons rbEditMode "Rig mode" labels:#("Simple (spline only)", "Body (BOTTOM)", "Per wheel (4 wheels)") columns:3 align:#left default:2
			button btnEditMode "Change rig mode" width:488 height:26 \
				tooltip:"Rebuilds this rig in the mode picked above. Settings and keys are kept. Per wheel needs four wheels and ground."
		)
		-- Moves the car off the spline's line and up or down from the ground. Changes every selected rig;
		-- with Auto Key on it sets a key at the current frame.
		group "Offset from spline and ground (selected rigs)"
		(
			spinner spOffSide "Side (left +)" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:60 across:3
			spinner spOffFwd "Forward" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:60
			spinner spOffZ "Height" type:#worldunits range:[-1e6, 1e6, 0] fieldwidth:60
		)
		fn offsetRigs prop v = (
			global MaxCarRig_editRoot
			local roots = for r in selection where getUserProp r "MaxCarRig" == true collect r, ca, old = #()
			if roots.count == 0 and isValidNode MaxCarRig_editRoot do roots = #(MaxCarRig_editRoot)
			for r in roots do (
				ca = MaxCarRig_UI.rigParams r
				-- Rigs built before 0.26.1 have scripts without offsets until they are refreshed.
				if findString ((try (r.transform.controller.script) catch ("")) as string) "sideOf" == undefined then append old r.name
				else if ca != undefined do with animate animButtonState (at time currentTime (setProperty ca prop v))
			)
			if old.count > 0 do messageBox ("Press Refresh first (built with an older version):\n" + MaxCarRig_UI.listText old) title:"Car Rig"
		)
		on spOffSide changed v do offsetRigs #offSide v
		on spOffFwd changed v do offsetRigs #offFwd v
		on spOffZ changed v do offsetRigs #offZ v
		on MaxCarRig_Change open do MaxCarRig_UI.showEditRig()
		on btnEditAdd pressed do doEditAdd()
		on btnEditDel pressed do doEditDel()
		on pbEditBottom picked o do doEditBottom o
		on btnEditMode pressed do doEditMode()
		on btnEditSurf pressed do doEditSurf()
		on btnEditFind pressed do doEditFind()
		on btnEditGround pressed do doEditGround()
		on btnEditMakeBottom pressed do doEditMakeBottom()
		-- Every selected rig moves to the new spline (settings and keys kept), or the rig the panel follows.
		on pbEditPath picked o do doEditPath o

		-- Actions: the handlers above call these, and so does the PySide panel (CarRigUI.py).
		-- Select the new ground objects (and, to change several rigs at once, their rig rectangles too).
		fn doEditAdd = (
			global MaxCarRig_editRoot
			local roots, picked
			roots = for o in selection where getUserProp o "MaxCarRig" == true collect o
			picked = for o in selection where getUserProp o "MaxCarRig" != true collect o
			if roots.count == 0 and isValidNode MaxCarRig_editRoot do roots = #(MaxCarRig_editRoot)
			if picked.count == 0 then MaxCarRig_UI.say "Select the new ground objects in the viewport first, then press Add selected." title:"Car Rig"
			else if roots.count == 0 then MaxCarRig_UI.say "Select a rig first (the ..._CarRig rectangle)." title:"Car Rig"
			else for r in roots where isValidNode r do MaxCarRig_UI.doChange r #add picked
		)
		fn doEditFind = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #find undefined
		)
		fn doEditMakeBottom = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #makeBottom undefined
		)
		fn doEditGround = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #ground undefined
		)
		fn doEditDel = (
			global MaxCarRig_editRoot
			if MaxCarRig_Change.lbEditGround.selection > 0 do MaxCarRig_UI.doChange MaxCarRig_editRoot #remove MaxCarRig_Change.lbEditGround.selection
		)
		fn doEditBottom o = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #bottom o
		)
		fn doEditMode = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #mode MaxCarRig_Change.rbEditMode.state
		)
		fn doEditSurf = (
			global MaxCarRig_editRoot
			MaxCarRig_UI.doChange MaxCarRig_editRoot #surface undefined
		)
		fn doEditPath o = (
			global MaxCarRig_editRoot
			local roots, done = #()
			roots = for r in selection where getUserProp r "MaxCarRig" == true collect r
			if roots.count == 0 and isValidNode MaxCarRig_editRoot do roots = #(MaxCarRig_editRoot)
			if roots.count == 0 then messageBox "Select the rigs first (their ..._CarRig rectangles), then pick the new spline." title:"Car Rig"
			else (
				for r in roots where isValidNode r do (
					MaxCarRig_UI.doChange r #path o
					if isValidNode MaxCarRig_editRoot do append done MaxCarRig_editRoot
				)
				if done.count > 1 do select done
			)
		)
	)

	-- Traffic: instanced copies of built cars along a spline, like a scatter tool. Tick which cars go on the
	-- spline; each copy is a random one of them, set a spacing and random gap, a start offset and a side offset
	-- (with a random spread), and a seed. Copies share their car's meshes (instances), so the scene stays light,
	-- and each gets its own rig with the car's settings and Progress keys, pushed along by its Forward offset.
	-- The settings are kept on the spline, so Make copies again gives the same traffic.
	rollout MaxCarRig_Traffic "Traffic" width:540
	(
		group "Copies of built cars along a spline (instances)"
		(
			dropdownlist ddTrPath "Spline" width:330 across:3
			button btnTrAdd "Add selected" width:72 offset:[88, 16] tooltip:"Adds the splines selected in the viewport (they join the Paths list too)."
			pickbutton pbTrPick "Pick" width:72 offset:[10, 16] tooltip:"Pick any spline in the scene."

			checkbox cbTrOn "Instances on this spline" checked:false
			multiListBox mlbTrCars "Rigged cars to use (each instance is a random one of them)" height:5 width:488
			spinner spTrCount "Number" type:#integer range:[1, 500, 10] fieldwidth:50 across:2 align:#left
			spinner spTrGap "Offset (m)" range:[1, 10000, 12] fieldwidth:50 align:#left
			button btnTrMake "Update instances" width:240 height:26 across:2
			button btnTrClear "Clear instances" width:240 height:26
			label lblTr "" align:#left width:488
		)
		-- The splines on offer: the Paths list, plus any spline a rig drives or that has copies on it.
		local trPaths = #(), trCars = #()
		-- Rig settings a copy takes from its car (offsets are its own).
		local copyKeys = #(#progress, #lookAhead, #steerMax, #bank, #rayUp, #spin, #suspension, #travel, #diveSquat, #bankTime, #pitchTime, #startTime, #bodyFollow, #bodyLag, #reverse, #realistic, #maxBank, #maxPitch, #cornerSlow, #cornerSpeed, #cornerRadius, #brakeG, #easeOn, #easeStart, #easeStop, #speedSet, #speedUnit, #carType, #suspType, #lookType, #speedLocked, #kerbSlow, #tyreSteps, #liftSmooth, #pathSmooth, #camStab, #camLevel, #camType, #offZ, #proxyOn, #runFrames, #fpsPick)

		fn isCopy r = getUserProp r "MaxCarRig_copy" == true
		-- Copy rigs on spline sp.
		fn copiesOn sp = for r in shapes where getUserProp r "MaxCarRig" == true and getUserProp r "MaxCarRig_copy" == true and getUserProp r "MaxCarRig_copyPath" == sp.handle collect r
		-- Built cars that can be copied: rigs in the Cars list (copies are never listed).
		fn sourceRigs = (
			local res = #()
			for e in MaxCarRig_UI.carList where isValidNode e[6] and getUserProp e[6] "MaxCarRig_copy" != true do append res e[6]
			res
		)
		-- The car body a rig was built from: it stays the same when the rig is rebuilt, so ticks are kept by it.
		fn bodyOf r = (MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inCars"))[1]

		-- Instances work like a scatter along a spline: on or off, a number and an offset (the gap from one car's
		-- front to the next). The rest is fixed so it stays simple: each gap gets up to half an offset more at
		-- random, the first car sits one offset in, copies ride the spline's centre in Body mode (Simple with no
		-- ground), and a seed kept on the spline makes the same layout until Random starts or Shuffle picks a new one.
		local trSeed = 1
		-- Kept on the spline as "t<number>|<offset>|<seed>|<on>". 1.1.0 betas 1-5 wrote 8 fields; those still read.
		fn saveSettings sp = (
			local t = "t" + spTrCount.value as string + "|" + spTrGap.value as string + "|" + trSeed as string + "|" + (if cbTrOn.checked then "1" else "0"), bodies = #()
			for i in (mlbTrCars.selection as array) where i <= trCars.count do append bodies (bodyOf trCars[i])
			setUserProp sp "MaxCarRig_traffic" t
			setUserProp sp "MaxCarRig_trafficCars" (MaxCarRig_UI.handlesText bodies)
		)
		fn loadSettings sp = (
			local t = MaxCarRig_UI.rawProp sp "MaxCarRig_traffic", v, hs, sel = #{}
			cbTrOn.checked = false
			if t != undefined do (
				v = filterString t "t|"
				if v.count >= 8 then (
					spTrCount.value = amax 1 (v[1] as integer)
					spTrGap.value = v[2] as float
					trSeed = v[7] as integer
					cbTrOn.checked = (v[1] as integer) > 0
				) else if v.count >= 4 do (
					spTrCount.value = v[1] as integer
					spTrGap.value = v[2] as float
					trSeed = v[3] as integer
					cbTrOn.checked = v[4] == "1"
				)
			)
			t = MaxCarRig_UI.rawProp sp "MaxCarRig_trafficCars"
			if t != undefined do (
				hs = MaxCarRig_UI.nodesFrom t
				for i = 1 to trCars.count where findItem hs (bodyOf trCars[i]) != 0 do sel[i] = true
			)
			mlbTrCars.selection = sel
		)
		fn curPath = if ddTrPath.selection >= 1 and ddTrPath.selection <= trPaths.count and isValidNode trPaths[ddTrPath.selection] then trPaths[ddTrPath.selection] else undefined
		fn showCount = (
			local sp = curPath()
			lblTr.text = if sp == undefined then "No spline. Press Find PATH splines in Paths, or build a car first." \
				else ((copiesOn sp).count as string + " copies on " + sp.name)
		)
		-- Fills the spline and car lists from the scene; keeps the spline picked if it is still there.
		-- The panel calls this every half second, so lists are only set again when they change (setting them
		-- clears the ticks), and saved settings are only loaded when the spline picked changes.
		fn fillTraffic = (
			local old = curPath(), sp, k, ticked = #(), sel = #{}, pathNames, carNames
			for i in (mlbTrCars.selection as array) where i <= trCars.count and isValidNode trCars[i] do append ticked (bodyOf trCars[i])
			-- One list of splines: the tool's Paths list (Detect fills it; + and Pick add to it).
			trPaths = for p in MaxCarRig_UI.pathList where isValidNode p collect p
			trCars = sourceRigs()
			pathNames = for p in trPaths collect p.name
			carNames = for r in trCars collect r.name
			if (pathNames as string) != (ddTrPath.items as string) do ddTrPath.items = pathNames
			if (carNames as string) != (mlbTrCars.items as string) do (
				mlbTrCars.items = carNames
				for i = 1 to trCars.count where findItem ticked (bodyOf trCars[i]) != 0 do sel[i] = true
				mlbTrCars.selection = sel
			)
			k = if old == undefined then 0 else findItem trPaths old
			ddTrPath.selection = if k > 0 then k else (if trPaths.count > 0 then 1 else 0)
			sp = curPath()
			if sp != undefined and sp != old do loadSettings sp
			showCount()
		)

		-- Takes the copies off spline sp: their rigs, the copied car objects and their BOTTOMs. Returns how many.
		fn clearTraffic sp = (
			local rigs = copiesOn sp, parts = #(), b, n = 0
			for r in rigs do (
				join parts (MaxCarRig_UI.withDescendants (for c in MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inCars") where isValidNode c collect c))
				for w in MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inWheels") where isValidNode w do join parts (MaxCarRig_UI.withDescendants #(w))
				b = (MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inBottom"))[1]
				if isValidNode b do append parts b
			)
			for r in rigs where isValidNode r do (MaxCarRig_UI.removeRig r; n += 1)
			parts = for o in parts where isValidNode o and getUserProp o "MaxCarRig_copyPart" == true collect o
			if parts.count > 0 do delete parts
			-- Leftovers of copies that failed part way in 1.1.0 betas 3-6: copy parts that no rig holds.
			parts = for o in objects where getUserProp o "MaxCarRig_copyPart" == true and not (MaxCarRig_UI.inRig o) collect o
			if parts.count > 0 do (
				for o in parts where isValidNode o and isGroupHead o do try (setGroupHead o false) catch ()
				for o in parts do try (if isValidNode o do delete o) catch ()
				MaxCarRig_UI.logLine ("Traffic: deleted " + parts.count as string + " parts left by a failed copy")
			)
			-- The spline's traffic layer goes once it is empty (Max keeps a layer that still holds anything).
			LayerManager.deleteLayerByName (sp.name + "_Traffic")
			MaxCarRig_UI.logLine ("Traffic: cleared " + n as string + " copies on " + sp.name)
			n
		)

		-- One instanced copy of the car on rig src, built as a rig on spline sp, d along it and side off it.
		-- The car objects are instanced where they stood before the rig (each part's saved place), so the copy
		-- is built from the car at rest, not from wherever the rig has it on this frame.
		fn copyRig src sp d side mode grounds bumps = (
			local cars, wheels, bottom, parts, rest, clones, one, p, k, tm, op, newCars, newWheels, newBottom, root, ca, srcCa, c, v, buf, keepLines, usePivot, fwd, lay, cSrc, spare, step = "start", made = #(), failMsg
			cars = for n in MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp src "MaxCarRig_inCars") where isValidNode n collect n
			wheels = for n in MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp src "MaxCarRig_inWheels") collect (if isValidNode n then n else undefined)
			bottom = (MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp src "MaxCarRig_inBottom"))[1]
			if cars.count == 0 or not isValidNode bottom do return undefined
			parts = #()
			for n in MaxCarRig_UI.withDescendants (cars + (for w in wheels where w != undefined collect w)) where getUserProp n "MaxCarRig_helper" != true and getUserProp n "MaxCarRig_proxy" != true do append parts n
			-- Rest places, parents first (withDescendants lists a parent before its children).
			rest = #()
			for i = 1 to parts.count do (
				p = parts[i]
				tm = getUserProp p "MaxCarRig_oldTM"
				if tm != undefined then append rest (execute (tm as string))
				else (
					k = findItem parts p.parent
					append rest (if k > 0 and k < i then (p.transform * inverse p.parent.transform) * rest[k] else p.transform)
				)
			)
			-- Every part is cloned in one go, so a closed group comes over whole and nothing has to be deleted while
			-- other clones still hang off it (1.1.0 betas 1-6 cloned part by part and deleted the extras Max made,
			-- which could take kept clones with them: "Attempt to access deleted scene object").
			step = "cloning " + parts.count as string + " parts"
			cSrc = #()
			one = #()
			maxOps.cloneNodes parts cloneType:#instance actualNodeList:&cSrc newNodes:&one
			made = one + #()
			clones = #()
			for i = 1 to parts.count do (
				k = findItem cSrc parts[i]
				append clones (if k > 0 and k <= one.count then one[k] else undefined)
			)
			-- Groups come over whole: a group head is cloned like any part, so each copy is the same group as the car.
			-- Only clones Max added that aren't parts (rig helpers, proxies) are spare and go at the end.
			spare = for j = 1 to one.count where findItem clones one[j] == 0 collect one[j]
			for i = 1 to parts.count where clones[i] == undefined do (clones[i] = instance parts[i]; append made clones[i])
			try (
				-- Each copy part: no rig notes from the original, linked and grouped as the car was before the rig,
				-- at rest.
				for i = 1 to clones.count do (
					c = clones[i]
					buf = getUserPropBuffer c
					keepLines = ""
					for ln in filterString buf "\r\n" where not matchPattern ln pattern:"MaxCarRig*" do keepLines += ln + "\r\n"
					setUserPropBuffer c keepLines
					setUserProp c "MaxCarRig_copyPart" true
					c.isHidden = false
				)
				step = "linking parts"
				for i = 1 to clones.count do (
					p = parts[i]
					op = getUserProp p "MaxCarRig_oldParent"
					op = if op == undefined then p.parent else (if op == 0 then undefined else maxOps.getNodeByHandle op)
					k = if op == undefined then 0 else findItem parts op
					if k > 0 then (if clones[i].parent != clones[k] do clones[i].parent = clones[k])
					else if clones[i].parent != undefined do clones[i].parent = undefined
				)
				for i = 1 to clones.count where isValidNode clones[i] and isGroupMember clones[i] and \
					(clones[i].parent == undefined or not isGroupHead clones[i].parent) do try (setGroupMember clones[i] false) catch ()
				-- Max deletes a group head that has lost every member: a part that went that way becomes a plain Dummy.
				for i = 1 to clones.count where not isValidNode clones[i] do (clones[i] = Dummy name:(uniqueName parts[i].name) boxsize:[1, 1, 1]; append made clones[i])
				with animate off for i = 1 to clones.count do clones[i].transform = rest[i]
				step = "tidying spare clones"
				-- Max deletes a group head by itself once its last member leaves, so a spare can already be gone
				-- (beta8: "Child array for deleted node"). Each one is tried on its own.
				for n in spare do try (
					if isValidNode n do (
						if isGroupHead n do setGroupHead n false
						delete n
					)
				) catch ()
				newWheels = for w in wheels collect (if w == undefined or mode == 1 then undefined else clones[findItem parts w])
				-- The body is every top-level copy part that is not a rigged wheel, so wheels ride with it in Simple mode.
				newCars = for n in clones where n.parent == undefined and findItem newWheels n == 0 collect n
				step = "copying the BOTTOM"
				newBottom = copy bottom
				append made newBottom
				buf = getUserPropBuffer newBottom
				keepLines = ""
				for ln in filterString buf "\r\n" where not matchPattern ln pattern:"MaxCarRig*" do keepLines += ln + "\r\n"
				setUserPropBuffer newBottom keepLines
				setUserProp newBottom "MaxCarRig_copyPart" true
				newBottom.parent = undefined
				tm = getUserProp bottom "MaxCarRig_oldTM"
				with animate off newBottom.transform = if tm != undefined then execute (tm as string) else bottom.transform
				newBottom.name = uniqueName "CarRig_BOTTOM"
				srcCa = MaxCarRig_UI.rigParams src
				fwd = getUserProp src "MaxCarRig_inFwd"
				usePivot = getUserProp src "MaxCarRig_inPivot" == true
				step = "building the rig"
				root = MaxCarRig_UI.buildRig newCars sp (if mode == 1 then #() else grounds) newBottom fwd mode srcCa.rayUp newWheels usePivot \
					srcCa.lookAhead srcCa.steerMax srcCa.bank bumps:bumps
				ca = MaxCarRig_UI.rigParams root
				step = "copying settings"
				-- The car's settings and keys (controllers copied, so keys come too).
				for kk in copyKeys do (
					c = try (getPropertyController srcCa (kk as string)) catch (undefined)
					v = try (getProperty srcCa kk) catch (undefined)
					if c != undefined then (try (setPropertyController ca (kk as string) (copy c)) catch ())
					else if v != undefined do (try (setProperty ca kk v) catch ())
				)
				with animate off (
					ca.offFwd = d
					ca.offSide = side
				)
				try (MaxCarRig_UI.setRigProxy root (try (ca.proxyOn) catch (false))) catch ()
				-- Every copy on a spline shares one layer, <spline>_Traffic, instead of a layer each.
				lay = LayerManager.getLayerFromName (sp.name + "_Traffic")
				if lay == undefined do lay = LayerManager.newLayerFromName (sp.name + "_Traffic")
				for n in MaxCarRig_UI.withDescendants #(root) do lay.addNode n
				tm = getUserProp root "MaxCarRig_aim"
				if tm != undefined do (tm = maxOps.getNodeByHandle tm; if isValidNode tm do lay.addNode tm)
				MaxCarRig_UI.saveBuildInfo root newCars sp (if mode == 1 then #() else grounds) newBottom fwd mode newWheels usePivot false
				MaxCarRig_UI.paintRig root src.wirecolor
				setUserProp root "MaxCarRig_copy" true
				setUserProp root "MaxCarRig_copyPath" sp.handle
			) catch (
				-- Nothing half made is left behind: the clones, BOTTOM and any rig made so far go.
				if root != undefined and isValidNode root do for n in MaxCarRig_UI.withDescendants #(root) do append made n
				for n in made where isValidNode n do try (delete n) catch ()
				-- MaxScript only allows a bare throw inside catch, so the message is thrown just below.
				failMsg = step + ": " + getCurrentException()
			)
			if failMsg != undefined do throw failMsg
			root
		)

		-- Makes the traffic on spline sp from rigs srcs: count copies, each a random one of srcs, at random places
		-- along the spline, never closer than gap (metres) to another copy or to a built car's start on sp. Open
		-- splines use the first 70% (as Random starts does) so cars don't pile up at the end; closed ones all of it.
		-- Old copies on sp go first. start and jitter are no longer used (kept so older calls still work).
		-- modePick: 1 Simple, 2 Body, 3 the car's own mode. Returns #(copies made, message).
		fn makeTraffic sp srcs count gap jitter start side sideRand seedVal modePick = (
			local m = units.decodeValue "1m", len, d, made = 0, src, mode, grounds, skip = #(), bumps = undefined, root, t0 = timeStamp(), msg, full = false, sd, taken = #(), span, tries = 0, fits, dd, closedSp
			srcs = for r in srcs where isValidNode r and getUserProp r "MaxCarRig" == true collect r
			if not isValidNode sp then return #(0, "Pick a spline first.")
			if srcs.count == 0 then return #(0, "Tick at least one built car to copy. Only built cars (with a rig) can be copied.")
			clearTraffic sp
			len = curveLength sp 1
			-- Ground: every source rig's ground, plus whatever lies under this spline.
			grounds = #()
			for r in srcs do for g in MaxCarRig_UI.rigGrounds r where findItem grounds g == 0 do append grounds g
			for r in srcs do join skip (MaxCarRig_UI.withDescendants (for n in MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inCars") where isValidNode n collect n))
			for g in (MaxCarRig_Test.findGroundUnder #(sp) skip) where findItem grounds g == 0 do append grounds g
			-- Kerbs along the spline are found once for every copy (it is the slow part of a build).
			if grounds.count > 0 do bumps = MaxCarRig_UI.findBumps sp grounds
			seed seedVal
			MaxCarRig_UI.logLine ("Traffic on " + sp.name + ": up to " + count as string + " copies of " + MaxCarRig_UI.names srcs + ", grounds " + MaxCarRig_UI.names grounds)
			closedSp = isClosed sp 1
			span = if closedSp then len else len * 0.7
			-- Built cars already on this spline keep their room: their start is their Forward offset.
			for r in shapes where getUserProp r "MaxCarRig" == true and getUserProp r "MaxCarRig_copy" != true and \
				(MaxCarRig_UI.nodesFrom (MaxCarRig_UI.rawProp r "MaxCarRig_inPath"))[1] == sp do
				try (append taken (MaxCarRig_UI.rigParams r).offFwd) catch ()
			undo "Car Rig traffic" on (
				while made < count and tries < count * 40 do (
					tries += 1
					d = random 0.0 span
					fits = true
					for t in taken do (
						dd = abs (t - d)
						if closedSp do dd = amin dd (len - dd)
						if dd < gap * m do fits = false
					)
					if fits do (
						append taken d
						src = srcs[random 1 srcs.count]
						mode = if modePick == 3 then getUserProp src "MaxCarRig_inMode" else modePick
						if not isKindOf mode Integer do mode = 2
						if mode > 1 and grounds.count == 0 do mode = 1
						sd = side * m + (if sideRand > 0.0 then random (-sideRand * m) (sideRand * m) else 0.0)
						root = try (copyRig src sp d sd mode grounds bumps) catch (MaxCarRig_UI.logLine ("  copy failed: " + getCurrentException()); undefined)
						if root != undefined then (
							made += 1
							MaxCarRig_UI.logLine ("  copy " + made as string + ": " + root.name + " of " + src.name + ", " + units.formatValue d + " along, " + units.formatValue sd + " to the side, mode " + MaxCarRig_UI.modeNames[mode])
						)
						-- A copy that failed won't work on the next try either: stop rather than log it count times.
						else tries = count * 40
					)
				)
			)
			full = made < count
			MaxCarRig_UI.watchRigs()
			msg = made as string + " copies on " + sp.name + " in " + ((timeStamp() - t0) / 1000.0) as string + " s"
			if full do msg += " (no more room: lower Offset or Number)"
			MaxCarRig_UI.logLine ("  " + msg)
			#(made, msg)
		)

		-- Make or clear traffic on spline sp with its saved settings (the rig's own traffic panel asks for this).
		-- Instances on sp from the settings shown: off (or no ticked car) clears them. Returns #(count, message).
		fn trMake sp = (
			local srcs = #(), n
			for i in (mlbTrCars.selection as array) where i <= trCars.count do append srcs trCars[i]
			if not cbTrOn.checked or srcs.count == 0 then (
				n = clearTraffic sp
				#(0, (if n > 0 then n as string + " instances taken off " + sp.name else "Instances are off on " + sp.name))
			)
			else makeTraffic sp srcs spTrCount.value spTrGap.value (spTrGap.value * 0.5) spTrGap.value 0.0 0.0 trSeed 2
		)
		fn runFor sp action = (
			local k, srcs = #(), hs, res, n
			if not isValidNode sp do return undefined
			fillTraffic()
			k = findItem trPaths sp
			if k == 0 do (
				MaxCarRig_UI.addPaths #(sp)
				fillTraffic()
				k = findItem trPaths sp
			)
			ddTrPath.selection = k
			loadSettings sp
			if action == #trafficClear then (
				undo "Clear Car Rig traffic" on (n = clearTraffic sp)
				MaxCarRig_UI.say (n as string + " copies taken off " + sp.name + ".") title:"Car Rig traffic"
			) else (
				res = trMake sp
				MaxCarRig_UI.say res[2] title:"Car Rig traffic"
			)
			showCount()
		)

		on MaxCarRig_Traffic open do try (fillTraffic()) catch (MaxCarRig_UI.logLine ("Traffic panel open failed: " + getCurrentException()))
		on ddTrPath selected i do (local sp = curPath(); if sp != undefined do loadSettings sp; showCount())
		on btnTrMake pressed do doMake()
		on btnTrAdd pressed do doTrAdd()
		on pbTrPick picked o do doTrPick o
		on btnTrClear pressed do doClear()
		on cbTrOn changed st do pyTrSet #on st

		-- Actions: the handlers above call these, and so does the PySide panel (CarRigUI.py).
		fn doMake = (
			local sp = curPath(), srcs = #(), res
			fillTraffic()
			sp = curPath()
			if sp == undefined then MaxCarRig_UI.say "Pick a spline first." title:"Car Rig traffic"
			else (
				saveSettings sp
				res = trMake sp
				showCount()
				MaxCarRig_UI.say res[2] title:"Car Rig traffic"
			)
		)
		fn doClear = (
			local sp = curPath(), n
			if sp != undefined do (
				undo "Clear Car Rig traffic" on (n = clearTraffic sp)
				showCount()
				MaxCarRig_UI.say (n as string + " instances taken off " + sp.name + ".") title:"Car Rig traffic"
			)
		)
		-- The panel's settings: each change is kept on the spline at once, so Build uses it.
		fn pyTrSet key v = (
			case key of (
				#on: cbTrOn.checked = v
				#count: spTrCount.value = v
				#gap: spTrGap.value = v
			)
			if curPath() != undefined do (
				saveSettings (curPath())
				-- Turning the mode off takes the instances away straight off; on waits for Update or Build.
				if key == #on and not v do (
					undo "Clear Car Rig traffic" on clearTraffic (curPath())
					showCount()
				)
			)
		)
		-- The panel's car ticks (car numbers in the list above) and spline pick.
		fn pyTrCars ids = (
			local sel = #{}
			for i in ids where i >= 1 and i <= trCars.count do sel[i] = true
			mlbTrCars.selection = sel
			if curPath() != undefined do saveSettings (curPath())
		)
		fn pyTrPath i = (
			ddTrPath.selection = i
			if curPath() != undefined do loadSettings (curPath())
			showCount()
		)
		-- Any spline in the scene can carry traffic: added splines join the Paths list too, and the last one added
		-- is picked here.
		fn useSplines nodes = (
			local ok = for o in nodes where isValidNode o and superClassOf o == Shape and getUserProp o "MaxCarRig" != true and not (MaxCarRig_UI.inRig o) collect o
			if ok.count == 0 then MaxCarRig_UI.say "Select one or more splines first (not a rig rectangle)." title:"Car Rig traffic"
			else (
				MaxCarRig_UI.addPaths ok
				fillTraffic()
				pyTrPath (findItem trPaths ok[ok.count])
			)
		)
		fn doTrAdd = useSplines (for o in selection collect o)
		fn doTrPick o = useSplines #(o)
		-- Traffic on spline sp from its saved settings, with no message. reseed: a new seed first (Random starts and
		-- Shuffle give the copies new places too). Returns #(copies made, message), or undefined when sp has no
		-- traffic set (Copies 0, or no ticked car built).
		fn makeFor sp reseed = (
			local hs, k
			if not isValidNode sp or MaxCarRig_UI.rawProp sp "MaxCarRig_traffic" == undefined do return undefined
			fillTraffic()
			k = findItem trPaths sp
			if k == 0 do return undefined
			ddTrPath.selection = k
			loadSettings sp
			-- Off with nothing to clear: nothing to do.
			if not cbTrOn.checked and (copiesOn sp).count == 0 do return undefined
			if reseed and cbTrOn.checked do (
				trSeed = random 1 99999
				saveSettings sp
			)
			trMake sp
		)
		-- Every listed path with traffic set: run after Build, Random starts and Shuffle. Returns a line per path.
		fn makeAll reseed = (
			local msg = "", res, keep = curPath()
			for sp in (for p in MaxCarRig_UI.pathList where isValidNode p collect p) do (
				res = makeFor sp reseed
				if res != undefined do msg += "\n" + res[2]
			)
			fillTraffic()
			if keep != undefined and findItem trPaths keep != 0 do pyTrPath (findItem trPaths keep)
			msg
		)
		fn pyTrState = (
			local s, sp = curPath(), sel = mlbTrCars.selection as array
			s = "{\"paths\":["
			for i = 1 to trPaths.count do s += (if i > 1 then "," else "") + MaxCarRig_UI.jsStr (if isValidNode trPaths[i] then trPaths[i].name else "-")
			s += "],\"path\":" + ddTrPath.selection as string + ",\"cars\":["
			for i = 1 to trCars.count do s += (if i > 1 then "," else "") + MaxCarRig_UI.jsStr (if isValidNode trCars[i] then trCars[i].name else "-")
			s += "],\"ticked\":" + MaxCarRig_UI.jsInts sel + ",\"count\":" + spTrCount.value as string + ",\"gap\":" + MaxCarRig_UI.jsNum spTrGap.value + \
				",\"on\":" + MaxCarRig_UI.jsBool cbTrOn.checked + \
				",\"copies\":" + (if sp == undefined then "0" else (copiesOn sp).count as string) + ",\"label\":" + MaxCarRig_UI.jsStr lblTr.text + "}"
			s
		)
	)

	-- Render masks for the cars: V-Ray MultiMatte elements from each car's Object ID.
	rollout MaxCarRig_Matte "Render masks" width:540
	(
		group "MultiMatte for the cars in the list (V-Ray)"
		(
			radiobuttons rbMatte labels:#("One ID for all cars", "One ID per car", "Random IDs") columns:3 align:#left offset:[0,4]
			spinner spMatteFirst "First ID" type:#integer range:[1, 999, 1] fieldwidth:40 across:2 align:#left offset:[0,4]
			spinner spMatteLast "Last ID (random)" type:#integer range:[1, 999, 10] fieldwidth:40 align:#left offset:[0,4] enabled:false
			button btnMatte "Set up MultiMatte" width:488 height:32 offset:[0,4] \
				tooltip:"Gives the cars Object IDs and adds MultiMatte render elements (CarRig_MultiMatte_..., three IDs each). Run again to start over."
			label lblMatte1 "Change one car's ID afterwards: select it in the Cars list and set Matte ID." align:#left offset:[0,4]
			label lblMatte2 "Cars sharing an ID share a mask. Other render elements are left alone." align:#left
		)
		on rbMatte changed st do spMatteLast.enabled = (st == 3)
		on btnMatte pressed do MaxCarRig_UI.setupMatte rbMatte.state spMatteFirst.value spMatteLast.value
	)

	rollout MaxCarRig_Bake "Bake" width:540
	(
		group "Frames"
		(
			radiobuttons rbBakeRange labels:#("Timeline", "Custom range") columns:2 align:#left across:3 offset:[0,2]
			spinner spBakeFrom "From frame" type:#integer range:[-100000, 100000, 0] fieldwidth:56 enabled:false offset:[0,2]
			spinner spBakeTo "To" type:#integer range:[-100000, 100000, 100] fieldwidth:56 enabled:false offset:[0,2]
			checkbox cbBakeAllRigs "All rigs (advanced): both bakes act on every rig in the scene" offset:[0,4]
		)
		group "Smooth playback"
		(
			button btnBake "Bake a copy of the selected rig" width:488 height:32 offset:[0,2] \
				tooltip:"A keyed copy of the car on its own layer; the live rig is hidden. Unhide the rig to change it and bake again."
		)
		group "Vantage / .vrscene"
		(
			checkbox cbBakeReplace "Replace rigs with keys on the car (no live rig left; undo brings it back)" offset:[0,2]
			button btnBakeAll "Bake selected rigs for Vantage / .vrscene" width:488 height:32 offset:[0,4] \
				tooltip:"Keys every car part (and rig cameras) on every frame, so V-Ray scene export and Vantage get plain keyframes, not script controllers."
		)
		on rbBakeRange changed s do doBakeRange s

		on cbBakeAllRigs changed st do doBakeAllRigs st
		on btnBake pressed do doBake()
		on btnBakeAll pressed do doBakeAll()

		-- Actions: the handlers above call these, and so does the PySide panel (CarRigUI.py).
		fn doBakeRange s = (
			spBakeFrom.enabled = (s == 2)
			spBakeTo.enabled = (s == 2)
			if s == 2 do (
				spBakeFrom.value = animationRange.start.frame as integer
				spBakeTo.value = animationRange.end.frame as integer
			)
		)
		fn doBakeAllRigs st = (
			btnBake.text = if st then "Bake a copy of every rig" else "Bake a copy of the selected rig"
			btnBakeAll.text = if st then "Bake every rig for Vantage / .vrscene" else "Bake selected rigs for Vantage / .vrscene"
		)
		fn doBake = (
			global MaxCarRig_quiet
			local all = for o in shapes where getUserProp o "MaxCarRig" == true and not o.isHidden collect o
			if not cbBakeAllRigs.checked then MaxCarRig_UI.bakeCopy()
			else if all.count == 0 then messageBox "No visible rigs in the scene." title:"Car Rig"
			else if queryBox ("Bake a copy of each of the " + all.count as string + " rigs?\n\nEach copy goes on its own layer and its live rig is hidden.") title:"Car Rig" do (
				-- Asked once here, so each rig's own question is answered yes.
				MaxCarRig_quiet = true
				for r in all where isValidNode r do (
					select r
					try (MaxCarRig_UI.bakeCopy()) catch (MaxCarRig_UI.logLine ("Bake " + r.name + " failed: " + getCurrentException()))
				)
				MaxCarRig_quiet = false
			)
		)
		fn doBakeAll = (
			if cbBakeAllRigs.checked do select (for o in shapes where getUserProp o "MaxCarRig" == true collect o)
			MaxCarRig_UI.bakeAll()
		)
	)

	-- Testing: measurements for fault-finding, written to the log.
	rollout MaxCarRig_Test "Testing" width:540
	(
		group "Measurements"
		(
			button btnCheck "Check steering" width:158 height:26 across:3 offset:[0,2]
			button btnSpeed "Speed test" width:158 height:26 offset:[0,2]
			button btnLog "Open log" width:158 height:26 offset:[0,2]
		)
		group "Self-test (writes one report to the log; your scene is put back afterwards)"
		(
			radiobuttons rbTestScene labels:#("Test scene (made by the test)", "Current scene") columns:2 align:#left offset:[0,2]
			button btnSelfTest "Run self-test" width:488 height:32 offset:[0,4] \
				tooltip:"Runs every feature with no pop-ups and logs PASS, WARN or FAIL for each. Save your scene first: it is held and put back at the end."
		)
		on btnCheck pressed do MaxCarRig_UI.checkSteering()
		on btnSpeed pressed do MaxCarRig_UI.speedTest()
		on btnLog pressed do MaxCarRig_UI.openLog()

		-- The self-test is written flat on purpose (all locals at the top, loop variables never declared, no
		-- nested functions), for 3ds Max 2026's "Bad free thunk" errors.
		local nPass = 0, nWarn = 0, nFail = 0, issues = #()
		fn tRes kind name detail = (
			MaxCarRig_UI.logLine ("  " + kind + "  " + name + (if detail == "" then "" else ": " + detail as string))
			case kind of (
				"PASS": nPass += 1
				"WARN": (nWarn += 1; append issues ("WARN " + name + ": " + detail as string))
				"FAIL": (nFail += 1; append issues ("FAIL " + name + ": " + detail as string))
				default: ()
			)
		)
		fn tCheck name good detail = tRes (if good then "PASS" else "FAIL") name detail
		fn tFail name err = tRes "FAIL" name ("error: " + err as string)
		fn sceneRigs = for o in shapes where getUserProp o "MaxCarRig" == true and MaxCarRig_UI.rawProp o "MaxCarRig_inCars" != undefined collect o
		fn rigNodes root key = (
			local txt = MaxCarRig_UI.rawProp root key, res = #(), found
			if txt != undefined do (
				found = MaxCarRig_UI.nodesFrom txt
				for fn_n in found where isValidNode fn_n do append res fn_n
			)
			res
		)		-- The first mesh of a rig's car (a group head or Dummy at the top is no use for instance checks).
		fn carMesh root = (
			local res = undefined, cars = rigNodes root "MaxCarRig_inCars"
			for cm_n in (MaxCarRig_UI.withDescendants cars) where res == undefined and superClassOf cm_n == GeometryClass and not isGroupHead cm_n do res = cm_n
			res
		)

		fn listIndexOf root = (
			local hit = 0
			for li = 1 to MaxCarRig_UI.carList.count where MaxCarRig_UI.carList[li][6] == root do hit = li
			hit
		)
		-- Highest ground under point p (rays from 3 m above), or undefined.
		fn groundZAt grounds p = (
			local best = undefined, r, hit
			r = ray (p + [0, 0, units.decodeValue "3m"]) [0, 0, -1]
			for g in grounds where isValidNode g and p.x >= g.min.x and p.x <= g.max.x and p.y >= g.min.y and p.y <= g.max.y do (
				hit = intersectRay g r
				if hit != undefined and (best == undefined or hit.pos.z > best) do best = hit.pos.z
			)
			best
		)
		fn rigInfo root = (
			local ca = MaxCarRig_UI.rigParams root, mode = getUserProp root "MaxCarRig_inMode", cars, wheels, grounds, path, s, h
			cars = rigNodes root "MaxCarRig_inCars"
			wheels = rigNodes root "MaxCarRig_inWheels"
			grounds = rigNodes root "MaxCarRig_inGrounds"
			path = rigNodes root "MaxCarRig_inPath"
			s = root.name + ": mode " + (if isKindOf mode Integer and mode >= 1 and mode <= 3 then MaxCarRig_UI.modeNames[mode] else mode as string)
			s += ", car " + MaxCarRig_UI.names cars + ", wheels " + wheels.count as string + ", grounds " + grounds.count as string
			s += ", path " + (if path.count > 0 then path[1].name else "MISSING")
			h = getUserProp root "MaxCarRig_matteID"
			s += ", colour " + root.wirecolor as string + ", matte ID " + (if h == undefined or h == 0 then "none" else h as string)
			if ca != undefined do
				s += ", proxy " + (try (ca.proxyOn as string) catch ("?")) + ", collision detail " + (try (ca.tyreSteps as string) catch ("?")) + \
					", speed " + (try (if ca.speedLocked then ca.speedSet as string + " " + MaxCarRig_UI.unitName ca.speedUnit + (if (try (ca.runFrames) catch (0)) > 0 then ", " + ca.runFrames as string + " frames" else "") else "from keys") catch ("?"))
			s
		)
		-- Plays the rig over the sample frames: time per frame, and how far each tyre is from the ground under it
		-- (sunk below or floating above). Returns the worst gap.
		-- Progress must never go down (smooth keys overshoot and the car rolls back).
		fn progressRises root = (
			local pc, pv, pPrev, drops = 0, dropAt = ""
			pc = try (getPropertyController (MaxCarRig_UI.rigParams root) "progress") catch (undefined)
			if pc != undefined and pc.keys.count >= 2 do (
				pPrev = at time pc.keys[1].time pc.value
				for pf = pc.keys[1].time.frame to pc.keys[pc.keys.count].time.frame do (
					pv = at time pf pc.value
					if pv < pPrev - 0.0001 do (
						drops += 1
						if dropAt == "" do dropAt = " (first at frame " + (pf as integer) as string + ")"
					)
					pPrev = pv
				)
				tRes (if drops > 0 then "FAIL" else "PASS") ("Progress rises " + root.name) (if drops > 0 then drops as string + " frame(s) where Progress goes down" + dropAt + ". Refresh the rig or press Set run from speed." else "never goes down over " + pc.keys.count as string + " keys")
			)
			drops
		)
		fn checkRig root samples = (
			local mode, cars, wheels, grounds, body = undefined, t0, ms, tol, big, worst = 0.0, worstAt = "", tested = 0, sunk = 0, floats = 0
			local tyre, mn, mx, gz, gap, bmin, bmax, under = 0, wheelSet = #(), msg, bot, lowT, ca, wr, cz
			mode = getUserProp root "MaxCarRig_inMode"
			cars = rigNodes root "MaxCarRig_inCars"
			wheels = rigNodes root "MaxCarRig_inWheels"
			grounds = rigNodes root "MaxCarRig_inGrounds"
			for cw in wheels do append wheelSet cw
			for cn in cars where body == undefined and findItem wheelSet cn == 0 do body = cn
			tol = units.decodeValue "3cm"
			big = units.decodeValue "15cm"
			-- A spinning tyre's world bounding box is its local box turned with it: at 45 degrees its bottom sits
			-- r x (sqrt 2 - 1) below the real tyre (137 mm on a 330 mm wheel), which read as sinking. So the tyre
			-- bottom is its centre (the box centre, which spinning does not move) minus the rig's wheel radius.
			ca = MaxCarRig_UI.rigParams root
			wr = if ca != undefined then (try (ca.wheelR) catch (undefined)) else undefined
			t0 = timeStamp()
			for st in samples do at time st (
				root.transform
				for cn in cars do cn.transform
				for cw in wheels do cw.transform
			)
			ms = (timeStamp() - t0) as float / samples.count
			if mode != 1 and grounds.count > 0 do for st in samples do (
				for wi = 1 to wheels.count do (
					tyre = MaxCarRig_UI.tyreOf wheels[wi]
					mn = at time st tyre.min
					mx = at time st tyre.max
					gz = groundZAt grounds ((mn + mx) / 2)
					cz = (mn.z + mx.z) / 2
					if gz != undefined do (
						gap = (if wr != undefined then cz - wr else mn.z) - gz
						tested += 1
						if gap < -tol do sunk += 1
						if gap > tol do floats += 1
						if abs gap > abs worst do (worst = gap; worstAt = wheels[wi].name + " at frame " + (st.frame as integer) as string)
					)
				)
				if body != undefined do (
					bmin = at time st body.min
					bmax = at time st body.max
					gz = groundZAt grounds ((bmin + bmax) / 2)
					if gz != undefined and bmin.z < gz - big do under += 1
				)
			)
			msg = rigInfo root + " | " + (ms as integer) as string + " ms per frame to evaluate"
			-- BOTTOM should sit at the bottom of the tyres; above it, every tyre sinks by the difference.
			bot = rigNodes root "MaxCarRig_inBottom"
			if bot.count > 0 and wheels.count > 0 do (
				lowT = 1e30
				for cw in wheels do (
					mn = at time samples[1] (MaxCarRig_UI.tyreOf cw).min
					mx = at time samples[1] (MaxCarRig_UI.tyreOf cw).max
					lowT = amin lowT (if wr != undefined then (mn.z + mx.z) / 2 - wr else mn.z)
				)
				msg += " | BOTTOM is " + units.formatValue ((at time samples[1] bot[1].pos.z) - lowT) + " above the lowest tyre"
			)
			tRes "INFO" ("Rig " + root.name) msg
			progressRises root
			if mode == 1 or grounds.count == 0 then tRes "WARN" ("Ground contact " + root.name) "no ground on this rig, so the car rides on the spline (Simple mode or empty ground list)"
			else if wheels.count < 4 then tRes "INFO" ("Ground contact " + root.name) "no wheels stored on this rig, tyres not checked"
			else if tested == 0 then tRes "WARN" ("Ground contact " + root.name) "no ground found under any tyre on the sample frames"
			else (
				msg = tested as string + " tyre samples, " + sunk as string + " sunk, " + floats as string + " floating, worst " + units.formatValue worst + " (" + worstAt + ")"
				tRes (if abs worst > big then "FAIL" else if abs worst > tol then "WARN" else "PASS") ("Ground contact " + root.name) msg
			)
			if under > 0 do tRes "WARN" ("Body height " + root.name) (under as string + " sample frame(s) with the body bottom more than 15 cm under the ground")
			worst
		)
		-- Test scene: a road with a speed bump, two paths, three named cars and one unnamed van.
		fn makeTestScene = (
			local m = units.decodeValue "1m", p1, p2, body, w, x0, tags = #("FRONT_LEFT", "FRONT_RIGHT", "BACK_LEFT", "BACK_RIGHT"), offs, van
			offs = #([1.4, 0.8], [1.4, -0.8], [-1.4, 0.8], [-1.4, -0.8])
			Plane name:"CAR SURFACE_Road" length:(40 * m) width:(220 * m) lengthsegs:8 widthsegs:44 pos:[90 * m, 0, 0]
			Box name:"CAR SURFACE_Bump" width:(0.8 * m) length:(30 * m) height:(0.1 * m) pos:[45 * m, 0, 0]
			p1 = SplineShape name:"CAR PATH"
			addNewSpline p1
			for kp in #([0, 0, 0], [40, 0, 0], [80, 8, 0], [120, 8, 0], [160, 0, 0]) do addKnot p1 1 #smooth #curve (kp * m)
			updateShape p1
			p2 = SplineShape name:"Test lane 2"
			addNewSpline p2
			for kp in #([0, -6, 0], [40, -6, 0], [80, 2, 0], [120, 2, 0], [160, -6, 0]) do addKnot p2 1 #smooth #curve (kp * m)
			updateShape p2
			for ci = 1 to 4 do (
				x0 = (2 + (ci - 1) * 12) * m
				body = Box name:(if ci == 4 then "Van shell" else "TEST" + ci as string + "_BODY") width:(4.4 * m) length:(1.8 * m) height:(1.1 * m) pos:[x0, (if ci == 4 then -6 * m else 0), 0.35 * m]
				if ci == 4 do van = body
				for wi = 1 to 4 do (
					w = Cylinder name:((if ci == 4 then "Van_" else "TEST" + ci as string + "_") + tags[wi]) radius:(0.33 * m) height:(0.22 * m) sides:24
					rotate w (angleaxis 90 [1, 0, 0])
					centerPivot w
					w.pos = [x0 + offs[wi][1] * m, offs[wi][2] * m + (if ci == 4 then -6 * m else 0), 0.33 * m]
				)
			)
			animationRange = interval 0 150
			#(p1, p2, van)
		)

		-- Ground for Per wheel when the scene names none: whatever rays straight down from the cars' paths hit
		-- first (road, kerbs, paving), leaving out the cars and rigs.
		fn findGroundUnder paths skip = (
			local res = #(), pt, hits, best, bestZ, up = units.decodeValue "5m"
			for sp in paths where isValidNode sp do (
				for si = 0 to 40 do (
					pt = lengthInterp sp 1 (si / 40.0)
					hits = intersectRayScene (ray (pt + [0, 0, up]) [0, 0, -1])
					best = undefined
					bestZ = -1e30
					for hh in hits where isValidNode hh[1] and superClassOf hh[1] == GeometryClass and not hh[1].isHidden and \
						findItem skip hh[1] == 0 and not (MaxCarRig_UI.inRig hh[1]) and getUserProp hh[1] "MaxCarRig" != true and hh[2].pos.z > bestZ do (
						best = hh[1]
						bestZ = hh[2].pos.z
					)
					if best != undefined and findItem res best == 0 do append res best
				)
			)
			res
		)
		fn selfTest synthetic = (
			global MaxCarRig_quiet, MaxCarRig_editRoot
			local t0, tAll, mv, rigs, root, ca, ci, msg, good, samples, made, bodies, col, ids, parts
			local hidList, prox, wheels, grounds, path, body, z0, z1, oldRoot, oldMode, newMode, res, picked, cs, bakedBefore, bakedAfter, bakedCopy, live
			local skip, nSurf, nPaths, nw, helpers, h, nLeft, nHelp, nHid, found, keepRange, keepFrom, keepTo, keepReplace, redrawOn, redrawOff, steps0, n0, built, sel, used, wasSlider, held = false, cars, keepMode, runRes, pk, keyEnd
			local offs1, offs2, gapOk, nCopy, oldPaths, nA, nB, srcAll, usedSrc, cmA, gMin, gMax, offs3, srcOf, closedP, spanP
			nPass = 0
			nWarn = 0
			nFail = 0
			issues = #()
			tAll = timeStamp()
			MaxCarRig_UI.logLine "=============================================================="
			MaxCarRig_UI.logLine ("SELF-TEST " + (if synthetic then "test scene" else "current scene: " + maxFilePath + maxFileName))
			mv = maxVersion()
			MaxCarRig_UI.logLine ("  tool " + MaxCarRig_UI.toolVersion + ", 3ds Max " + mv as string + ", renderer " + (classOf renderers.current) as string + \
				", units " + units.SystemType as string + " x" + units.SystemScale as string + ", frames " + animationRange as string + ", " + objects.count as string + " objects")
			wasSlider = sliderTime
			keepRange = MaxCarRig_Bake.rbBakeRange.state
			keepFrom = MaxCarRig_Bake.spBakeFrom.value
			keepTo = MaxCarRig_Bake.spBakeTo.value
			keepReplace = MaxCarRig_Bake.cbBakeReplace.checked
			keepMode = MaxCarRig_UI.rbMode.state
			try (
				holdMaxFile()
				held = true
				MaxCarRig_quiet = true
				if synthetic do (
					resetMaxFile #noPrompt
					made = makeTestScene()
					tRes "PASS" "Test scene" ("road, speed bump, 2 paths, 3 named cars and an unnamed van: " + objects.count as string + " objects")
				)
				samples = #()
				for si = 0 to 7 do append samples (animationRange.start + (animationRange.end - animationRange.start) * si / 7)

				-- What the scene holds.
				-- Max 2026 misreads a function's locals inside a for-collect that sits inside a bigger expression
				-- ("Unknown property ... in Scene", "Bad free thunk"), so every count here is its own loop.
				rigs = sceneRigs()
				bodies = MaxCarRig_UI.findBodies()
				nSurf = 0
				for o in objects where matchPattern (MaxCarRig_UI.tagOf o) pattern:"CAR_SURFACE*" do nSurf += 1
				nPaths = 0
				for o in shapes where MaxCarRig_UI.carKey o #("CAR_PATH", "PATH") != undefined do nPaths += 1
				tRes "INFO" "Scene" (rigs.count as string + " rigs, " + (MaxCarRig_UI.brokenRigs()).count as string + " broken rigs, " + bodies.count as string + " unrigged BODY names, " + \
					nSurf as string + " CAR SURFACE objects, " + nPaths as string + " CAR PATH splines, " + shapes.count as string + " shapes")
				if (MaxCarRig_UI.brokenRigs()).count > 0 do tRes "WARN" "Broken rigs" (MaxCarRig_UI.names (MaxCarRig_UI.brokenRigs()))

				-- Rigs read back into the list.
				try (
					MaxCarRig_UI.carList = #()
					MaxCarRig_UI.syncScene()
					n0 = 0
					for e in MaxCarRig_UI.carList where isValidNode e[6] do n0 += 1
					tCheck "Read rigs from scene" (n0 == rigs.count) (n0 as string + " of " + rigs.count as string + " rigs listed")
				) catch (tFail "Read rigs from scene" (getCurrentException()))

				-- Existing rigs: playback check and timing.
				for rr in rigs do try (checkRig rr samples) catch (tFail ("Check " + rr.name) (getCurrentException()))
				try (
					t0 = timeStamp()
					for st in samples do (sliderTime = st; completeRedraw())
					tRes "INFO" "Viewport redraw" (((timeStamp() - t0) / samples.count) as string + " ms per frame, whole scene as it is")
				) catch (tFail "Viewport redraw" (getCurrentException()))

				-- Auto detect (cars not rigged yet).
				try (
					t0 = timeStamp()
					n0 = MaxCarRig_UI.carList.count
					bodies = MaxCarRig_UI.findBodies()
					for b in bodies do append MaxCarRig_UI.carList (MaxCarRig_UI.newEntry (MaxCarRig_UI.detectSlots b) #())
					MaxCarRig_UI.dedupe()
					MaxCarRig_UI.refreshUI()
					MaxCarRig_UI.syncScene()
					msg = (MaxCarRig_UI.carList.count - n0) as string + " new cars in " + (timeStamp() - t0) as string + " ms"
					for li = n0 + 1 to MaxCarRig_UI.carList.count do (
						nw = 0
						for wi = 2 to 5 where isValidNode MaxCarRig_UI.carList[li][1][wi] do nw += 1
						msg += " | " + MaxCarRig_UI.carList[li][1][1].name + ": " + nw as string + " wheels, path " + \
							(if isValidNode MaxCarRig_UI.carList[li][1][7] then MaxCarRig_UI.carList[li][1][7].name else "none")
					)
					if synthetic then tCheck "Auto detect" (MaxCarRig_UI.carList.count - n0 == 3) msg else tRes "INFO" "Auto detect" msg
				) catch (tFail "Auto detect" (getCurrentException()))

				-- Add selection as a car (the van has no BODY name).
				if synthetic do try (
					sel = MaxCarRig_UI.withDescendants #(made[3])
					for o in objects where matchPattern o.name pattern:"Van_*" do append sel o
					picked = #(made[3], undefined, undefined, undefined, undefined, undefined, undefined)
					for wi = 1 to 4 do (
						for o in sel where picked[wi + 1] == undefined and MaxCarRig_UI.carKey o MaxCarRig_UI.wheelTags[wi] != undefined do picked[wi + 1] = o
					)
					append MaxCarRig_UI.carList (MaxCarRig_UI.newEntry picked #())
					MaxCarRig_UI.dedupe()
					MaxCarRig_UI.fillTree()
					nw = 0
					for wi = 2 to 5 where picked[wi] != undefined do nw += 1
					tCheck "Add selection as a car" (nw == 4) (MaxCarRig_UI.names picked)
				) catch (tFail "Add selection as a car" (getCurrentException()))

				-- Colours: every car its own.
				try (
					cs = #()
					for e in MaxCarRig_UI.carList where findItem cs (e[4] as string) == 0 do append cs (e[4] as string)
					tCheck "Car colours" (cs.count == MaxCarRig_UI.carList.count) (cs.count as string + " colours for " + MaxCarRig_UI.carList.count as string + " cars")
				) catch (tFail "Car colours" (getCurrentException()))

				-- Speed before rigging, then build every car not built yet (Per wheel where it can).
				built = #()
				try (
					cs = for li = 1 to MaxCarRig_UI.carList.count where not MaxCarRig_UI.isBuilt li and isValidNode MaxCarRig_UI.carList[li][1][1] collect li
					if cs.count > 0 do (
						MaxCarRig_UI.picks = #(cs[1])
						MaxCarRig_UI.spCarSpeed.value = 60.0
						MaxCarRig_UI.ddCarUnit.selection = 1
						MaxCarRig_UI.spCarFrames.value = 0
						MaxCarRig_UI.applyCarSpeed()
						MaxCarRig_UI.spCarSpeed.value = 0.0
						MaxCarRig_UI.picks = #()
						tCheck "Speed before rigging" ((MaxCarRig_UI.carSpeed cs[1]) != undefined) ("car " + cs[1] as string + ": " + (MaxCarRig_UI.carSpeed cs[1]) as string)
					)
					-- Per wheel needs ground: an empty ground list is filled from what lies under the cars' paths.
					-- The test scene's grounds are gone once the scene is put back, so dead entries are dropped first.
					MaxCarRig_UI.groundList = for g in MaxCarRig_UI.groundList where isValidNode g collect g
					if MaxCarRig_UI.groundList.count == 0 and cs.count > 0 do (
						found = #()
						for li in cs where isValidNode MaxCarRig_UI.carList[li][1][7] and findItem found MaxCarRig_UI.carList[li][1][7] == 0 do append found MaxCarRig_UI.carList[li][1][7]
						skip = #()
						for li = 1 to MaxCarRig_UI.carList.count do join skip (MaxCarRig_UI.carParts li)
						found = findGroundUnder found skip
						MaxCarRig_UI.groundList = found
						MaxCarRig_UI.rbGround.state = 1
						MaxCarRig_UI.refreshUI()
						tRes (if found.count > 0 then "INFO" else "WARN") "Ground for Per wheel" (if found.count > 0 then "found under the paths: " + MaxCarRig_UI.names found else "nothing found under the paths, cars will build in Body mode")
					)
					MaxCarRig_UI.rbMode.state = 3
					MaxCarRig_UI.builtNow = #()
					for li in cs do (
						t0 = timeStamp()
						MaxCarRig_UI.buildCar li
						tRes (if MaxCarRig_UI.isBuilt li then "PASS" else "FAIL") ("Build car " + li as string) (MaxCarRig_UI.carList[li][2] + " (" + (timeStamp() - t0) as string + " ms)")
						if MaxCarRig_UI.isBuilt li do append built li
					)
					if cs.count == 0 do tRes "INFO" "Build" "no unbuilt cars in the list"
					MaxCarRig_UI.fillTree()
				) catch (tFail "Build" (getCurrentException()))
				-- The speed set before rigging reached the rig.
				try (
					if built.count > 0 and cs[1] == built[1] do (
						ca = MaxCarRig_UI.rigParams MaxCarRig_UI.carList[built[1]][6]
						tCheck "Speed on the built rig" (ca != undefined and ca.speedLocked and abs (ca.speedSet - 60.0) < 0.01) ("speedSet " + (try (ca.speedSet as string) catch ("?")))
					)
				) catch (tFail "Speed on the built rig" (getCurrentException()))
				for li in built where isValidNode MaxCarRig_UI.carList[li][6] do try (checkRig MaxCarRig_UI.carList[li][6] samples) catch (tFail ("Check new rig " + li as string) (getCurrentException()))

				-- The rest works on one rig: a new one if the test built one, else the first in the scene.
				rigs = sceneRigs()
				root = if built.count > 0 and isValidNode MaxCarRig_UI.carList[built[1]][6] then MaxCarRig_UI.carList[built[1]][6] else rigs[1]
				if root == undefined then tRes "WARN" "Rig tests" "no rig to test on: build one first"
				else (
					MaxCarRig_UI.logLine ("  Rig tests on " + root.name)

					-- Speed with a run length: 15 m/s over 100 frames stops part way; over 5000 frames reaches the end
					-- and waits. Progress must keep rising either way.
					try (
						ca = MaxCarRig_UI.rigParams root
						runRes = MaxCarRig_UI.runSpeed ca 15.0 3 100 1
						pk = getPropertyController ca "progress"
						keyEnd = pk.keys[pk.keys.count].value
						tCheck "Run frames, short run" (runRes[1] and keyEnd < 100.0 and pk.keys.count == 2) (runRes[2] + " " + runRes[3] + " Last key " + (formattedPrint keyEnd format:".1f") + "%")
						runRes = MaxCarRig_UI.runSpeed ca 15.0 3 5000 1
						keyEnd = pk.keys[pk.keys.count].value
						tCheck "Run frames, past the end" (runRes[1] and abs (keyEnd - 100.0) < 0.01 and animationRange.end.frame >= pk.keys[1].time.frame + 4999) (runRes[2] + " " + runRes[3])
						MaxCarRig_UI.runSpeed ca 60.0 1 0 1
						progressRises root
					) catch (tFail "Run frames" (getCurrentException()))

					-- Colour, kept when the list is read again.
					try (
						col = color 20 200 120
						ci = listIndexOf root
						MaxCarRig_UI.carList[ci][4] = col
						MaxCarRig_UI.paintRig root col
						MaxCarRig_UI.syncScene()
						ci = listIndexOf root
						tCheck "Rig colour" (root.wirecolor == col and ci > 0 and MaxCarRig_UI.carList[ci][4] == col) ("rig " + root.wirecolor as string + ", list " + (if ci > 0 then MaxCarRig_UI.carList[ci][4] as string else "not listed"))
					) catch (tFail "Rig colour" (getCurrentException()))

					-- Matte ID on every render object of the car.
					try (
						ci = listIndexOf root
						MaxCarRig_UI.setMatteID ci 7
						parts = MaxCarRig_UI.carParts ci
						good = parts.count > 0
						for o in parts where o.gbufferChannel != 7 do good = false
						tCheck "Matte ID" (good and getUserProp root "MaxCarRig_matteID" == 7) (parts.count as string + " objects")
					) catch (tFail "Matte ID" (getCurrentException()))

					-- MultiMatte in its three modes.
					if not MaxCarRig_UI.isVray() then tRes "WARN" "MultiMatte" "V-Ray is not the renderer: skipped"
					else try (
						MaxCarRig_UI.setupMatte 1 3 3
						good = true
						for li = 1 to MaxCarRig_UI.carList.count where MaxCarRig_UI.carList[li][5] != 3 do good = false
						res = MaxCarRig_UI.ourMattes()
						tCheck "MultiMatte one ID" (good and res.count > 0) (res.count as string + " elements")
						MaxCarRig_UI.setupMatte 2 4 4
						good = true
						for li = 1 to MaxCarRig_UI.carList.count where MaxCarRig_UI.carList[li][5] != 3 + li do good = false
						tCheck "MultiMatte per car" good ""
						MaxCarRig_UI.setupMatte 3 10 40
						ids = #()
						for e in MaxCarRig_UI.carList where findItem ids e[5] == 0 do append ids e[5]
						tCheck "MultiMatte random" (ids.count == MaxCarRig_UI.carList.count or MaxCarRig_UI.carList.count > 31) (ids.count as string + " different IDs for " + MaxCarRig_UI.carList.count as string + " cars")
					) catch (tFail "MultiMatte" (getCurrentException()))

					-- Proxies: from the Cars panel and from the rig's own Display panel; playback with and without.
					try (
						ca = MaxCarRig_UI.rigParams root
						MaxCarRig_UI.setProxies true
						prox = for o in (MaxCarRig_UI.withDescendants #(root)) where getUserProp o "MaxCarRig_proxy" == true and not o.isHidden collect o
						hidList = for o in (MaxCarRig_UI.withDescendants #(root)) where getUserProp o "MaxCarRig_proxyHid" == true and o.isHidden collect o
						tCheck "Proxy on" (prox.count > 0 and hidList.count > 0) (prox.count as string + " proxy objects shown, " + hidList.count as string + " car objects hidden")
						t0 = timeStamp()
						for st in samples do (sliderTime = st; completeRedraw())
						redrawOn = (timeStamp() - t0) / samples.count
						MaxCarRig_UI.proxyFromCA ca false
						prox = for o in (MaxCarRig_UI.withDescendants #(root)) where getUserProp o "MaxCarRig_proxy" == true and not o.isHidden collect o
						hidList = for o in (MaxCarRig_UI.withDescendants #(root)) where getUserProp o "MaxCarRig_proxyHid" == true collect o
						tCheck "Display: Car mesh" (prox.count == 0 and hidList.count == 0 and not ca.proxyOn) ""
						MaxCarRig_UI.proxyFromCA ca true
						prox = for o in (MaxCarRig_UI.withDescendants #(root)) where getUserProp o "MaxCarRig_proxy" == true and not o.isHidden collect o
						tCheck "Display: Proxy" (prox.count > 0 and ca.proxyOn) ""
						MaxCarRig_UI.setProxies false
						t0 = timeStamp()
						for st in samples do (sliderTime = st; completeRedraw())
						redrawOff = (timeStamp() - t0) / samples.count
						tRes "INFO" "Viewport redraw" ("proxies on " + redrawOn as string + " ms, off " + redrawOff as string + " ms per frame")
					) catch (tFail "Proxies" (getCurrentException()))

					-- Fast preview, and back.
					try (
						ca = MaxCarRig_UI.rigParams root
						steps0 = ca.tyreSteps
						MaxCarRig_UI.setFastPreview true
						good = ca.tyreSteps <= 4
						MaxCarRig_UI.setFastPreview false
						tCheck "Fast preview" (good and ca.tyreSteps == steps0) ("collision detail " + steps0 as string + " > 4 > " + ca.tyreSteps as string)
					) catch (tFail "Fast preview" (getCurrentException()))

					-- Height offset moves the car.
					try (
						ca = MaxCarRig_UI.rigParams root
						body = (rigNodes root "MaxCarRig_inCars")[1]
						z0 = at time samples[3] body.pos.z
						ca.offZ = units.decodeValue "10cm"
						z1 = at time samples[3] body.pos.z
						ca.offZ = 0.0
						tCheck "Height offset" (abs (z1 - z0 - units.decodeValue "10cm") < units.decodeValue "1cm") ("moved " + units.formatValue (z1 - z0) + " for 10 cm")
					) catch (tFail "Height offset" (getCurrentException()))

					-- Refresh keeps mode, colour and settings.
					try (
						ca = MaxCarRig_UI.rigParams root
						ca.offSide = units.decodeValue "5cm"
						oldMode = getUserProp root "MaxCarRig_inMode"
						col = root.wirecolor
						path = (rigNodes root "MaxCarRig_inPath")[1]
						grounds = rigNodes root "MaxCarRig_inGrounds"
						t0 = timeStamp()
						res = MaxCarRig_UI.rebuildRig root path grounds
						good = isValidNode res
						if good do (
							root = res
							ca = MaxCarRig_UI.rigParams root
							good = getUserProp root "MaxCarRig_inMode" == oldMode and root.wirecolor == col and abs (ca.offSide - units.decodeValue "5cm") < 0.001
							ca.offSide = 0.0
						)
						tCheck "Refresh" good ((timeStamp() - t0) as string + " ms")
					) catch (tFail "Refresh" (getCurrentException()))

					-- Ground changed without a rebuild: Refresh ground, then the last ground off and back on. The rig
					-- must stay the same node (nothing rebuilt). On the test scene the bump is made 10 cm taller first
					-- (same faces, so only Refresh ground picks it up), and the tyres must then still meet it.
					try (
						grounds = rigNodes root "MaxCarRig_inGrounds"
						if getUserProp root "MaxCarRig_inMode" == 1 or grounds.count == 0 then tRes "INFO" "Refresh ground" "this rig has no ground: not tested"
						else (
							h = root.handle
							body = getNodeByName "CAR SURFACE_Bump"
							if synthetic and isValidNode body do body.height += units.decodeValue "10cm"
							t0 = timeStamp()
							n0 = MaxCarRig_UI.refreshGround root
							tCheck "Refresh ground" (isValidNode root and root.handle == h and n0 >= 1 and (rigNodes root "MaxCarRig_inGrounds").count == grounds.count) \
								(n0 as string + " rig(s) in " + (timeStamp() - t0) as string + " ms, nothing rebuilt" + (if synthetic then ", bump 10 cm taller" else ""))
							checkRig root samples
							if synthetic and isValidNode body do (
								body.height -= units.decodeValue "10cm"
								MaxCarRig_UI.refreshGround root
							)
							MaxCarRig_editRoot = root
							t0 = timeStamp()
							MaxCarRig_UI.doChange root #remove grounds.count
							nw = (rigNodes root "MaxCarRig_inGrounds").count
							MaxCarRig_UI.doChange root #add #(grounds[grounds.count])
							tCheck "Ground off and on, no rebuild" (isValidNode root and root.handle == h and nw == grounds.count - 1 and (rigNodes root "MaxCarRig_inGrounds").count == grounds.count) \
								("ground list " + grounds.count as string + " > " + nw as string + " > " + (rigNodes root "MaxCarRig_inGrounds").count as string + " in " + (timeStamp() - t0) as string + " ms")
						)
					) catch (tFail "Refresh ground" (getCurrentException()))

					-- Rig mode: Body and Per wheel both ways.
					try (
						wheels = rigNodes root "MaxCarRig_inWheels"
						grounds = rigNodes root "MaxCarRig_inGrounds"
						oldMode = getUserProp root "MaxCarRig_inMode"
						if wheels.count < 4 or grounds.count == 0 then tRes "INFO" "Rig mode" "this rig has no 4 wheels or no ground: Per wheel not possible, not tested"
						else (
							newMode = if oldMode == 3 then 2 else 3
							MaxCarRig_editRoot = root
							MaxCarRig_UI.doChange root #mode newMode
							root = MaxCarRig_editRoot
							good = isValidNode root and getUserProp root "MaxCarRig_inMode" == newMode
							tCheck ("Rig mode to " + MaxCarRig_UI.modeNames[newMode]) good ""
							if good do checkRig root samples
							if good do (
								MaxCarRig_UI.doChange root #mode oldMode
								root = MaxCarRig_editRoot
								tCheck ("Rig mode back to " + MaxCarRig_UI.modeNames[oldMode]) (isValidNode root and getUserProp root "MaxCarRig_inMode" == oldMode) ""
							)
						)
					) catch (tFail "Rig mode" (getCurrentException()))

					-- Speed test (its numbers go to the log).
					try (
						select root
						MaxCarRig_UI.speedTest()
						tRes "PASS" "Speed test" "see the lines above"
					) catch (tFail "Speed test" (getCurrentException()))
				)

				-- Paths and random starts (test scene: both paths; current scene: random starts only).
				if synthetic do try (
					found = MaxCarRig_UI.findPathSplines()
					tCheck "Find PATH splines" (findItem found made[1] != 0 and findItem found made[2] == 0) ("found " + MaxCarRig_UI.names found + " (CAR PATH yes, Test lane 2 no)")
					MaxCarRig_UI.pathList = #(made[1], made[2])
					MaxCarRig_UI.spreadCars true true
					used = #()
					good = true
					for rr in sceneRigs() do (
						path = (rigNodes rr "MaxCarRig_inPath")[1]
						if findItem MaxCarRig_UI.pathList path == 0 then good = false
						else if findItem used path == 0 do append used path
					)
					tCheck "Put cars on paths" (good and used.count == 2) (used.count as string + " paths in use")
				) catch (tFail "Put cars on paths" (getCurrentException()))
				try (
					cs = for li = 1 to MaxCarRig_UI.carList.count where isValidNode MaxCarRig_UI.carList[li][6] collect li
					if cs.count > 0 do (
						res = MaxCarRig_UI.randomStarts cs
						good = res[1] == cs.count
						msg = res[1] as string + " of " + cs.count as string + " cars"
						if res[3].count > 0 do msg += ", too old for start points: " + MaxCarRig_UI.listText res[3]
						tCheck "Random start points" good msg
					)
				) catch (tFail "Random start points" (getCurrentException()))

				-- Traffic: three instanced copies of a built car along its spline (Body mode), made twice with the same
				-- seed (same spacing both times), checked, then cleared. Copies never join the Cars list.
				try (
					root = undefined
					for rr in sceneRigs() where root == undefined and getUserProp rr "MaxCarRig_copy" != true do root = rr
					if root == undefined then tRes "INFO" "Traffic" "no built car to copy: not tested"
					else (
						path = (rigNodes root "MaxCarRig_inPath")[1]
						MaxCarRig_UI.syncScene()
						n0 = MaxCarRig_UI.carList.count
						t0 = timeStamp()
						res = MaxCarRig_Traffic.makeTraffic path #(root) 3 8.0 2.0 5.0 0.0 0.5 7 2
						cs = MaxCarRig_Traffic.copiesOn path
						offs1 = sort (for rr in cs collect (MaxCarRig_UI.rigParams rr).offFwd)
						gapOk = true
						for oi = 2 to offs1.count where offs1[oi] - offs1[oi - 1] < units.decodeValue "8m" - 0.01 do gapOk = false
						nCopy = 0
						for rr in cs do (
							found = #()
							if carMesh rr != undefined do InstanceMgr.GetInstances (carMesh rr) &found
							if found.count > 1 do nCopy += 1
						)
						msg = ""
						for o in offs1 do msg += " " + units.formatValue o
						tCheck "Traffic copies" (res[1] >= 1 and res[1] == cs.count and gapOk and nCopy == cs.count) \
							(res[2] + "; " + nCopy as string + " instanced; forward offsets" + msg)
						MaxCarRig_UI.syncScene()
						tCheck "Traffic not in the Cars list" (MaxCarRig_UI.carList.count == n0) (MaxCarRig_UI.carList.count as string + " cars, " + n0 as string + " before")
						if cs.count > 0 do checkRig cs[1] samples
						MaxCarRig_Traffic.makeTraffic path #(root) 3 8.0 2.0 5.0 0.0 0.5 7 2
						cs = MaxCarRig_Traffic.copiesOn path
						offs2 = sort (for rr in cs collect (MaxCarRig_UI.rigParams rr).offFwd)
						tCheck "Traffic same seed, same spacing" (offs1 as string == offs2 as string) ""
						MaxCarRig_Traffic.clearTraffic path
						nw = 0
						for o in objects where getUserProp o "MaxCarRig_copyPart" == true do nw += 1
						tCheck "Clear traffic" ((MaxCarRig_Traffic.copiesOn path).count == 0 and nw == 0) (nw as string + " copied objects left")

						-- Random pick and random places: every built car offered, 8 copies, Offset 8 m. More than one car is
						-- used (when there is more than one), every copy is an instance of the car it came from, no two are
						-- closer than 8 m, the gaps are uneven (random, not a fixed spacing), and the same seed repeats.
						srcAll = MaxCarRig_Traffic.sourceRigs()
						res = MaxCarRig_Traffic.makeTraffic path srcAll 8 8.0 0.0 0.0 0.0 0.0 11 2
						cs = MaxCarRig_Traffic.copiesOn path
						usedSrc = #()
						nCopy = 0
						for rr in cs do (
							cmA = carMesh rr
							srcOf = undefined
							for sr in srcAll where srcOf == undefined and cmA != undefined and carMesh sr != undefined and (carMesh sr).baseObject == cmA.baseObject do srcOf = sr
							if srcOf != undefined do (
								nCopy += 1
								if findItem usedSrc srcOf == 0 do append usedSrc srcOf
							)
						)
						offs3 = sort (for rr in cs collect (MaxCarRig_UI.rigParams rr).offFwd)
						gMin = 1e30
						gMax = 0.0
						for oi = 2 to offs3.count do (
							gMin = amin gMin (offs3[oi] - offs3[oi - 1])
							gMax = amax gMax (offs3[oi] - offs3[oi - 1])
						)
						tCheck "Instances pick from every ticked car" (srcAll.count < 2 or cs.count < 2 or usedSrc.count > 1) \
							(usedSrc.count as string + " of " + srcAll.count as string + " cars used in " + cs.count as string + " copies: " + MaxCarRig_UI.names usedSrc)
						tCheck "Instances are instances of their car" (cs.count > 0 and nCopy == cs.count) (nCopy as string + " of " + cs.count as string + " share their car's mesh")
						closedP = isClosed path 1
						spanP = if closedP then curveLength path 1 else (curveLength path 1) * 0.7
						tCheck "Instances placed at random" (offs3.count < 3 or (gMin >= units.decodeValue "8m" - 0.01 and gMax - gMin > units.decodeValue "1m" and offs3[offs3.count] <= spanP + 0.01)) \
							("gaps " + units.formatValue gMin + " to " + units.formatValue gMax + ", last at " + units.formatValue (if offs3.count > 0 then offs3[offs3.count] else 0.0) + " of " + units.formatValue spanP)
						MaxCarRig_Traffic.makeTraffic path srcAll 8 8.0 0.0 0.0 0.0 0.0 11 2
						offs2 = sort (for rr in (MaxCarRig_Traffic.copiesOn path) collect (MaxCarRig_UI.rigParams rr).offFwd)
						tCheck "Instances same seed, same places" (offs3 as string == offs2 as string) ""
						MaxCarRig_Traffic.clearTraffic path

						-- Instances as a mode on the spline, the way Build and Random starts run it: on, Number 3, Offset 8 m,
						-- this car ticked. makeAll false (Build) makes them; makeAll true (Random starts) moves them; off clears.
						oldPaths = MaxCarRig_UI.pathList
						if findItem MaxCarRig_UI.pathList path == 0 do MaxCarRig_UI.pathList = MaxCarRig_UI.pathList + #(path)
						setUserProp path "MaxCarRig_traffic" "t3|8.0|7|1"
						setUserProp path "MaxCarRig_trafficCars" (MaxCarRig_UI.handlesText #(MaxCarRig_Traffic.bodyOf root))
						MaxCarRig_Traffic.makeAll false
						cs = MaxCarRig_Traffic.copiesOn path
						nA = cs.count
						offs1 = sort (for rr in cs collect (MaxCarRig_UI.rigParams rr).offFwd)
						tCheck "Instances made by Build" (nA >= 1 and nA <= 3) (nA as string + " instances on " + path.name)
						MaxCarRig_Traffic.makeAll true
						cs = MaxCarRig_Traffic.copiesOn path
						nB = cs.count
						offs2 = sort (for rr in cs collect (MaxCarRig_UI.rigParams rr).offFwd)
						tCheck "Instances moved by Random starts" (nB >= 1 and offs1 as string != offs2 as string) \
							(nB as string + " instances; seed now " + MaxCarRig_UI.rawProp path "MaxCarRig_traffic")
						setUserProp path "MaxCarRig_traffic" "t3|8.0|7|0"
						MaxCarRig_Traffic.makeAll false
						tCheck "Instances off clears them" ((MaxCarRig_Traffic.copiesOn path).count == 0) ""
						MaxCarRig_UI.pathList = oldPaths
					)
				) catch (tFail "Traffic" (getCurrentException()))

				-- Bake a copy (10 frames), checked against the live rig.
				rigs = sceneRigs()
				if rigs.count > 0 do try (
					root = rigs[1]
					MaxCarRig_Bake.rbBakeRange.state = 2
					MaxCarRig_Bake.spBakeFrom.value = animationRange.start.frame as integer
					MaxCarRig_Bake.spBakeTo.value = animationRange.start.frame as integer + 10
					bakedBefore = 0
					for o in objects where getUserProp o "MaxCarRig_baked" == true do bakedBefore += 1
					body = (rigNodes root "MaxCarRig_inCars")[1]
					select root
					t0 = timeStamp()
					MaxCarRig_UI.bakeCopy()
					bakedAfter = 0
					for o in objects where getUserProp o "MaxCarRig_baked" == true do bakedAfter += 1
					bakedCopy = undefined
					for o in objects where bakedCopy == undefined and getUserProp o "MaxCarRig_baked" == true and matchPattern o.name pattern:(body.name + "_baked*") do bakedCopy = o
					good = bakedAfter > bakedBefore and bakedCopy != undefined
					if good do (
						live = at time (animationRange.start + 5) body.pos
						good = distance live (at time (animationRange.start + 5) bakedCopy.pos) < units.decodeValue "1cm"
					)
					tCheck "Bake a copy" good ((bakedAfter - bakedBefore) as string + " baked objects in " + (timeStamp() - t0) as string + " ms")
					for o in MaxCarRig_UI.withDescendants #(root) do o.isHidden = false
				) catch (tFail "Bake a copy" (getCurrentException()))
				if rigs.count > 0 do try (
					MaxCarRig_Bake.cbBakeReplace.checked = false
					bakedBefore = 0
					for o in objects where getUserProp o "MaxCarRig_baked" == true do bakedBefore += 1
					select rigs[rigs.count]
					MaxCarRig_UI.bakeAll()
					bakedAfter = 0
					for o in objects where getUserProp o "MaxCarRig_baked" == true do bakedAfter += 1
					tCheck "Bake for Vantage" (bakedAfter > bakedBefore) ((bakedAfter - bakedBefore) as string + " baked objects")
					for o in MaxCarRig_UI.withDescendants #(rigs[rigs.count]) do o.isHidden = false
				) catch (tFail "Bake for Vantage" (getCurrentException()))

				-- Picking two cars and taking them off the list.
				try (
					MaxCarRig_UI.syncScene()
					n0 = MaxCarRig_UI.carList.count
					if n0 >= 2 do (
						MaxCarRig_UI.picks = #(1, 2)
						cs = sort (MaxCarRig_UI.chosenCars())
						for li = cs.count to 1 by -1 do deleteItem MaxCarRig_UI.carList cs[li]
						MaxCarRig_UI.picks = #()
						MaxCarRig_UI.fillTree()
						tCheck "Remove 2 picked cars from the list" (MaxCarRig_UI.carList.count == n0 - 2) ""
					)
				) catch (tFail "Remove picked cars from the list" (getCurrentException()))

				-- Remove rigs: test scene all of them, current scene one.
				try (
					rigs = sceneRigs()
					if not synthetic and rigs.count > 1 do rigs = #(rigs[1])
					-- Only these rigs' own helpers count: other rigs keep theirs (their aim nulls sit outside the rig).
					cars = #()
					helpers = #()
					for rr in rigs do (
						join cars (rigNodes rr "MaxCarRig_inCars")
						for o in MaxCarRig_UI.withDescendants #(rr) where getUserProp o "MaxCarRig_helper" == true do append helpers o
						h = getUserProp rr "MaxCarRig_aim"
						if h != undefined do (
							o = maxOps.getNodeByHandle h
							if isValidNode o do append helpers o
						)
					)
					for rr in rigs do MaxCarRig_UI.removeRig rr
					nLeft = 0
					for rr in rigs where isValidNode rr do nLeft += 1
					nHelp = 0
					for o in helpers where isValidNode o do nHelp += 1
					nHid = 0
					for o in MaxCarRig_UI.withDescendants cars where isValidNode o and (getUserProp o "MaxCarRig_proxyHid" == true or o.isHidden) do nHid += 1
					tCheck "Remove rig" (nLeft == 0 and nHelp == 0 and nHid == 0) (rigs.count as string + " rig(s): " + nLeft as string + " rigs left, " + \
						nHelp as string + " of " + helpers.count as string + " helpers left, " + nHid as string + " car objects still hidden")
				) catch (tFail "Remove rig" (getCurrentException()))
			) catch (
				tFail "Self-test stopped" (getCurrentException())
			)
			MaxCarRig_quiet = false
			try (
				MaxCarRig_UI.rbMode.state = keepMode
				MaxCarRig_Bake.rbBakeRange.state = keepRange
				MaxCarRig_Bake.spBakeFrom.value = keepFrom
				MaxCarRig_Bake.spBakeTo.value = keepTo
				MaxCarRig_Bake.cbBakeReplace.checked = keepReplace
				MaxCarRig_Bake.spBakeFrom.enabled = keepRange == 2
				MaxCarRig_Bake.spBakeTo.enabled = keepRange == 2
			) catch ()
			if held do (
				fetchMaxFile quiet:true
				sliderTime = wasSlider
				MaxCarRig_UI.onSceneOpened()
				MaxCarRig_UI.showSpeedState()
			)
			MaxCarRig_UI.logLine ("SELF-TEST done in " + ((timeStamp() - tAll) / 1000) as string + " s: " + nPass as string + " pass, " + nWarn as string + " warn, " + nFail as string + " fail" + \
				(if held then ". Scene put back: " + maxFilePath + maxFileName else ""))
			for s in issues do MaxCarRig_UI.logLine ("  " + s)
			MaxCarRig_UI.logLine "=============================================================="
			msg = nPass as string + " passed, " + nWarn as string + " warnings, " + nFail as string + " failed."
			if issues.count > 0 do (
				msg += "\n"
				for ii = 1 to (amin 12 issues.count) do msg += "\n" + issues[ii]
				if issues.count > 12 do msg += "\n..."
			)
			if queryBox (msg + "\n\nThe full report is in the log. Open the log now?") title:"Car Rig self-test" do MaxCarRig_UI.openLog()
		)
		on btnSelfTest pressed do doSelfTest()

		-- Actions: the handlers above call these, and so does the PySide panel (CarRigUI.py).
		fn doSelfTest = (
			local synthetic = rbTestScene.state == 1, go = true
			if getSaveRequired() do go = checkForSave()
			if go and queryBox ((if synthetic then "The test makes its own scene with three test cars." else "The test runs on this scene: it builds, changes, bakes and removes rigs here.") + \
				"\n\nYour scene is held first and put back at the end, as with Edit > Hold and Fetch. It can take a few minutes. Run it?") title:"Car Rig self-test" do
				selfTest synthetic
		)
	)

	rollout MaxCarRig_About "About" width:540
	(
		group "About"
		(
			label lblVer "" align:#left width:488
			label lblA0 "(c) 2026 Visualisation One. All rights reserved." align:#left
			label lblA1 "Provided \"as is\", without warranty. To the extent permitted by law, the authors are" align:#left
			label lblA2 "not liable for any loss or damage from using it. Back up your work." align:#left
		)
	)

	-- One floater: Several cars and the one-car setup open at the top; the other panels fold away (click a
	-- panel's title to open or close it).
	-- Wide screens get two columns side by side, so there is less scrolling: Cars on the left, the other panels
	-- on the right. Each column scrolls on its own and both follow the window's height.
	rollout MaxCarRig_Main "V1 Simple Car Rig" width:1150 height:800
	(
		subRollout srLeft "" pos:[4, 4] width:568 height:792
		subRollout srRight "" pos:[578, 4] width:568 height:792
		on MaxCarRig_Main resized sz do (
			srLeft.height = sz.y - 8
			srRight.height = sz.y - 8
		)
	)

	-- Opens the tool. hidden: the window goes off screen and the PySide panel (CarRigUI.py) drives it, so every
	-- button keeps working the way it does here; MaxCarRig_showClassic brings it on screen. Otherwise this is the
	-- classic MaxScript window: two columns on wide screens, one floater on narrow ones.
	fn openTool hidden = (
		local h = amin 1100 (sysInfo.desktopSize.y - 120)
		try (destroyDialog MaxCarRig_UI) catch ()
		try (destroyDialog MaxCarRig_Main) catch ()
		try (closeRolloutFloater MaxCarRig_Floater) catch ()
		if hidden or sysInfo.desktopSize.x >= 1300 then (
			if hidden then createDialog MaxCarRig_Main 1150 h pos:[-30000, -30000] style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox, #style_resizing)
			else createDialog MaxCarRig_Main 1150 h style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox, #style_resizing)
			MaxCarRig_Main.srLeft.height = h - 8
			MaxCarRig_Main.srRight.height = h - 8
			AddSubRollout MaxCarRig_Main.srLeft MaxCarRig_UI
			AddSubRollout MaxCarRig_Main.srRight MaxCarRig_Change
			try (AddSubRollout MaxCarRig_Main.srRight MaxCarRig_Traffic rolledUp:true) catch (MaxCarRig_UI.logLine ("Traffic panel failed to open: " + getCurrentException()))
			AddSubRollout MaxCarRig_Main.srRight MaxCarRig_Matte rolledUp:true
			AddSubRollout MaxCarRig_Main.srRight MaxCarRig_Bake rolledUp:true
			AddSubRollout MaxCarRig_Main.srRight MaxCarRig_Test rolledUp:true
			AddSubRollout MaxCarRig_Main.srRight MaxCarRig_About rolledUp:true
			MaxCarRig_Main.title = "V1 Simple Car Rig " + MaxCarRig_UI.toolVersion
		) else (
			MaxCarRig_Floater = newRolloutFloater ("V1 Simple Car Rig " + MaxCarRig_UI.toolVersion) 572 h
			addRollout MaxCarRig_UI MaxCarRig_Floater
			addRollout MaxCarRig_Change MaxCarRig_Floater rolledUp:true
			addRollout MaxCarRig_Traffic MaxCarRig_Floater rolledUp:true
			addRollout MaxCarRig_Matte MaxCarRig_Floater rolledUp:true
			addRollout MaxCarRig_Bake MaxCarRig_Floater rolledUp:true
			addRollout MaxCarRig_Test MaxCarRig_Floater rolledUp:true
			addRollout MaxCarRig_About MaxCarRig_Floater rolledUp:true
		)
		MaxCarRig_About.lblVer.text = "VISUALISATION ONE  |  V1 Simple Car Rig v" + MaxCarRig_UI.toolVersion + " (" + MaxCarRig_UI.toolBuild + ")"
		global MaxCarRig_changeLater
		MaxCarRig_changeLater = MaxCarRig_UI.queueChange
		global MaxCarRig_setProxy
		MaxCarRig_setProxy = MaxCarRig_UI.proxyFromCA
		global MaxCarRig_setRun
		MaxCarRig_setRun = MaxCarRig_UI.runSpeed
		MaxCarRig_UI.repairLoops()
		-- Rigs already in the scene are listed with their colours and IDs.
		MaxCarRig_UI.syncScene()
		MaxCarRig_UI.showSpeedState()
		MaxCarRig_UI.watchScene()
		local broken = MaxCarRig_UI.brokenRigs(), brokenMsg = ""
		for br in broken do brokenMsg += "\n  " + br.name
		if broken.count > 0 do (
			select broken
			messageBox (broken.count as string + " rig(s) can't be read (half-built by an earlier failed build, or very old):" + brokenMsg + \
				"\n\nThey are selected now. Press Remove, then Detect, tick All cars and Build.") title:"Car Rig"
		)
	)
	fn showClassic = try (SetDialogPos MaxCarRig_Main [80, 80]) catch ()

	-- The PySide panel opens when 3ds Max has Python and CarRigUI.py was installed with the tool (Max 2025 and
	-- later ship PySide6). Shift+click on the button opens the classic window instead, and so does any failure.
	on execute do (
		global MaxCarRig_openTool, MaxCarRig_showClassic, MaxCarRig_pyOK
		local py = (getDir #userScripts) + "\\V1_SimpleCarRig\\CarRigUI.py"
		MaxCarRig_openTool = openTool
		MaxCarRig_showClassic = showClassic
		if doesFileExist py and not keyboard.shiftPressed and python != undefined then (
			openTool true
			MaxCarRig_pyOK = false
			try (python.ExecuteFile py) catch (MaxCarRig_UI.logLine ("PySide panel failed: " + getCurrentException()))
			if MaxCarRig_pyOK != true do (
				MaxCarRig_UI.logLine "PySide panel did not open; showing the classic window."
				showClassic()
			)
		) else openTool false
	)
)

-- Installing: the PySide panel ships next to this file (in the mzp). It is copied to the user scripts folder, where
-- the SCR button looks for it every time it opens the tool.
(
	local src = getFilenamePath (getSourceFileName()) + "CarRigUI.py", dir = (getDir #userScripts) + "\\V1_SimpleCarRig"
	if doesFileExist src do (
		makeDir dir all:true
		deleteFile (dir + "\\CarRigUI.py")
		copyFile src (dir + "\\CarRigUI.py")
	)
)
macros.run "V1_Scripts" "V1_SimpleCarRig"
