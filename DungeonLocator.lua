-- From ForeverDungeonRoutes by Checkov23 (MIT, LICENSE-ForeverDungeonRoutes.txt),
-- https://github.com/Checkov23/ForeverDungeonRoutes, Locator.lua (its technique after Dungeon Maps
-- Navigation by Stiven_RS, written anew there). Copied by tools/import_fdr.py with QuestLineage's
-- small changes marked "QuestLineage" (PATCHES there: it may also measure while walking); do not edit by hand.
-- The shim below answers what it asks of its addon from QuestLineage; the locator lands in QL.Locator.
local _, QL = ...
local DR = {}
local function safeValue(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end
DR.Safe = safeValue
local function currentInstance()
	if not (IsInInstance and GetInstanceInfo) then return nil end
	if safeValue(IsInInstance()) ~= true then return nil end
	return safeValue((select(8, GetInstanceInfo())))
end
local hidden = { IsShown = function() return false end }
setmetatable(DR, { __index = function(_, k)
	if k == "TaxiNodes" or k == "Floors" then return QL.FDR and QL.FDR[k] end
	if k == "db" then return { locate = QL.DB().dungeonLocate ~= false, showPlayer = true } end
	-- QuestLineage's own: also measure while walking (setting dungeonLocateMoving; see PATCHES)
	if k == "measureMoving" then return QL.DB().dungeonLocateMoving ~= false end
	if k == "currentInstanceID" then return currentInstance() end
	if k == "currentKey" then return currentInstance() and true or nil end
	-- it measures only while QuestLineage shows a dungeon map (QL.DungeonLocatorWanted, DungeonRoute.lua)
	if k == "Window" then return (QL.DungeonLocatorWanted and QL.DungeonLocatorWanted()) and { IsShown = function() return true end } or hidden end
end })
function DR:GetDungeonsForInstance(id)
	local out = {}
	for _, d in ipairs(QL.FDR and QL.FDR.Dungeons or {}) do if d.instanceID == id then out[#out + 1] = d end end
	return out
end

-- Where the player stands inside a dungeon (since 1.4.0). Inside instances the game gives addons no position
-- (UnitPosition and the map position stay empty), but it still says how far it is to the map pin the player tracks
-- (C_Navigation.GetDistance). The locator has the game track a few flight masters in turn (super-tracking a map pin
-- of the kind TaxiNode), reads the distance to each and works out the position from these distances and the places
-- of the flight masters (Data/TaxiNodes.lua, from the game's TaxiNodes table). Assumed: the game measures the
-- straight distance between the two points in world coordinates, also from inside an instance; a fix whose distances
-- do not fit one place (MAX_RESIDUAL) is dropped, so a wrong assumption shows nothing instead of a wrong place.
--
-- The technique is the one of the addon Dungeon Maps Navigation by Stiven_RS (CurseForge). Since 1.4.1 this file also
-- follows it in three ways: it reads a distance within the call that switches the pin, it hides the game's navigation
-- marker while it measures, and it takes moving and standing from the game's events. Written anew for this addon, no
-- code of Dungeon Maps Navigation taken over. Dungeon Maps Navigation © Stiven_RS.
--
-- Since 1.4.1 the locator is off at first and calm. Players of 1.4.0, which measured all the time, saw the arrows at
-- the minimap flicker, the game stutter and tooltips vanish (CurseForge, 29.11.2026). Now it measures once when the
-- player has stood still for a moment after moving (or has no place yet), never while moving, in combat, as a ghost,
-- while a tooltip is shown or (since 1.4.3) while the world map with the quest log is open. Where the game answers within the call, a whole round, the player's own tracking put back
-- included, runs within one frame, before the game draws anything. While the player moves or fights, the last place
-- stays on the map, faint (Held), until the next fix. Since 1.4.2 the map shows the place as an arrow pointing the way
-- the player last walked (Heading): the game gives no facing inside dungeons.
--
-- Limits, on purpose: only the player's own position; only while one of the addon's maps is shown and the setting is
-- on; never where the game gives a position anyway. The player's own tracking (quest, map pin, waypoint) is noted
-- before each round and put back after it. Should the game stop answering (a patch can close this), the locator stops
-- for the session, without errors.

local Locator = {}
DR.Locator = Locator

local TAXI = (Enum and Enum.SuperTrackingMapPinType and Enum.SuperTrackingMapPinType.TaxiNode) or 2
-- the kinds of tracking (SuperTrackManagerSharedDocumentation of 1.60.1.71091), for clients without the enum
local TYPE = Enum and Enum.SuperTrackingType
	or { Quest = 0, UserWaypoint = 1, Corpse = 2, Scenario = 3, Content = 4, PartyMember = 5, MapPin = 6, Vignette = 7 }
local ANCHORS = 6        -- flight masters per round
local MIN_READINGS = 4   -- distances needed for a fix
local PAUSE = 0.5        -- seconds after a round before the locator looks again
local SETTLE = 0.3       -- seconds the player stands still before a round
local RETRY = 5          -- seconds before the next try where a round gave no fix
local WAIT_FRAMES = 5    -- frames to wait for the game's distance to one flight master where the call gave none
local SAME_READING = 3   -- yards: a distance that changed less within the call may still be the one to the last target
local MAX_RESIDUAL = 4   -- yards: distances that disagree more than this give no fix
local MIN_STEP = 3       -- yards between two fixes for a new heading (since 1.4.2)
local GIVE_UP = 6        -- rounds in a row without a single distance: the game no longer answers
local BACK_OFF = 5       -- seconds without rounds after the player (or another addon) changed the tracking
-- the game's alphas of its navigation marker per state (SuperTrackedFrame.lua of 1.60.1.71091), back after a round
local NAV_ALPHA = { Occluded = 0.6, InRange = 1.0 }

local fix          -- { x, y, z, instance, t, residual, n }
local heading      -- { x, y }: the way the player last walked, a unit vector in world coordinates (since 1.4.2)
local stale = false    -- moved or fought since the fix: the map draws it faint (Held) until the next one
local moving = false   -- the player moves (PLAYER_STARTED_MOVING, PLAYER_STOPPED_MOVING, IsPlayerMoving)
local stillSince = 0   -- since when the player stands still
local round        -- the round under way
local blocked      -- why the locator stopped for the session ("no answer"), or nil
local silent = 0   -- rounds in a row without a single distance
local waitUntil = 0
local markerHidden = false
-- distances within the call are taken until a round with them gives no fix; then, for the session, only distances in
-- the frames after the switch count (the way of 1.4.0, which a game test confirmed on 28.11.2026)
local trustCall = true
local anchorsFor = {} -- [instanceID .. faction] = { nodeID, ... }
local refused = {}    -- [nodeID] = true: the game did not track this flight master
local last            -- the last round, for /fdr pos: { readings, frames, residual, anchors, refused, why }

local function now()
	return GetTime and GetTime() or time()
end

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local result = { pcall(fn, ...) }
	if not result[1] then return nil end
	return unpack(result, 2)
end

local function supported()
	return C_SuperTrack and C_Navigation and type(C_SuperTrack.SetSuperTrackedMapPin) == "function"
		and type(C_SuperTrack.GetSuperTrackedMapPin) == "function" and type(C_Navigation.GetDistance) == "function"
		and DR.TaxiNodes ~= nil
end

-- What the player tracks now, to put it back after a round; nil where something of it is secret (then no round).
local function noteTracking()
	local st = C_SuperTrack
	local saved = {}
	saved.kind = call(st.GetHighestPrioritySuperTrackingType)
	saved.pinType, saved.pinID = call(st.GetSuperTrackedMapPin)
	saved.quest = call(st.GetSuperTrackedQuestID)
	saved.waypoint = call(st.IsSuperTrackingUserWaypoint)
	saved.contentType, saved.contentID = call(st.GetSuperTrackedContent)
	saved.vignette = call(st.GetSuperTrackedVignette)
	for _, v in pairs(saved) do
		if issecretvalue and issecretvalue(v) then return nil end
	end
	return saved
end

local function restoreTracking(saved)
	local st = C_SuperTrack
	if not saved then return end
	local kind = saved.kind
	if kind == TYPE.MapPin and saved.pinType and saved.pinID then
		call(st.SetSuperTrackedMapPin, saved.pinType, saved.pinID)
	elseif (kind == TYPE.UserWaypoint or (kind == nil and saved.waypoint)) and saved.waypoint then
		call(st.SetSuperTrackedUserWaypoint, true)
	elseif kind == TYPE.Content and saved.contentType and saved.contentID then
		call(st.SetSuperTrackedContent, saved.contentType, saved.contentID)
	elseif kind == TYPE.Vignette and saved.vignette then
		call(st.SetSuperTrackedVignette, saved.vignette)
	elseif type(saved.quest) == "number" and saved.quest > 0 then
		call(st.SetSuperTrackedQuestID, saved.quest)
	else
		call(st.ClearSuperTrackedMapPin)
	end
end

-- The middle of an instance's floors in world coordinates (x north, y west): of the world rectangles, or of the
-- frame of a picture floor (Data/Pictures.lua) at the middle of the map.
local function instanceMiddle(instanceID)
	local sx, sy, n = 0, 0, 0
	for _, dungeon in ipairs(DR:GetDungeonsForInstance(instanceID)) do
		for _, floor in ipairs(dungeon.floors) do
			local info = DR.Floors[floor]
			local w, f = info and info.world, info and info.frame
			if w then
				sx, sy, n = sx + (w[1] + w[3]) / 2, sy + (w[2] + w[4]) / 2, n + 1
			elseif f then
				local det = f[1] * f[5] - f[2] * f[4]
				if det ~= 0 then
					local du, dv = 0.5 - f[3], 0.5 - f[6]
					sx, sy, n = sx + (du * f[5] - f[2] * dv) / det, sy + (f[1] * dv - du * f[4]) / det, n + 1
				end
			end
		end
	end
	if n == 0 then return nil end
	return sx / n, sy / n
end

-- Flight masters of the player's side around the instance's middle, one per direction (ANCHORS sectors), the
-- nearest in each: distances from all sides fix a place best.
local function pickAnchors(instanceID)
	local faction = DR.Safe(UnitFactionGroup and UnitFactionGroup("player"))
	local side = faction == "Alliance" and 1 or faction == "Horde" and 2 or 3
	local cacheKey = tostring(instanceID) .. ":" .. side
	local list = anchorsFor[cacheKey]
	if list then return list end
	local mx, my = instanceMiddle(instanceID)
	if not mx then return nil end
	local sectors, rest = {}, {}
	for id, node in pairs(DR.TaxiNodes) do
		if node[2] == 3 or side == 3 or node[2] == side then
			local dx, dy = node[3] - mx, node[4] - my
			local dist = math.sqrt(dx * dx + dy * dy)
			local s = math.floor(((math.atan2(dy, dx) + math.pi) / (2 * math.pi)) * ANCHORS) % ANCHORS + 1
			local entry = { id = id, dist = dist }
			if not sectors[s] or dist < sectors[s].dist then
				if sectors[s] then table.insert(rest, sectors[s]) end
				sectors[s] = entry
			else
				table.insert(rest, entry)
			end
		end
	end
	list = {}
	for s = 1, ANCHORS do
		if sectors[s] then table.insert(list, sectors[s].id) end
	end
	table.sort(rest, function(a, b) return a.dist < b.dist end)
	for _, entry in ipairs(rest) do
		if #list >= ANCHORS + 3 then break end -- a few spares for flight masters the game refuses
		table.insert(list, entry.id)
	end
	anchorsFor[cacheKey] = list
	return list
end

-- Solve a 3 x 3 system A p = b (Gauss with pivoting); nil when it has no single answer.
local function solve3(A, b)
	local m = { { A[1][1], A[1][2], A[1][3], b[1] }, { A[2][1], A[2][2], A[2][3], b[2] }, { A[3][1], A[3][2], A[3][3], b[3] } }
	for col = 1, 3 do
		local pivot = col
		for r = col + 1, 3 do
			if math.abs(m[r][col]) > math.abs(m[pivot][col]) then pivot = r end
		end
		if math.abs(m[pivot][col]) < 1e-12 then return nil end
		m[col], m[pivot] = m[pivot], m[col]
		for r = col + 1, 3 do
			local f = m[r][col] / m[col][col]
			for c = col, 4 do m[r][c] = m[r][c] - f * m[col][c] end
		end
	end
	local p = {}
	for r = 3, 1, -1 do
		local s = m[r][4]
		for c = r + 1, 3 do s = s - m[r][c] * p[c] end
		p[r] = s / m[r][r]
	end
	return p
end

-- Gauss-Newton from one start: x, y, z and the root mean square misfit in yards, or nil.
local function newton(readings, x, y, z)
	for _ = 1, 25 do
		local JtJ = { { 1e-6, 0, 0 }, { 0, 1e-6, 0 }, { 0, 0, 1e-6 } }
		local Jtr = { 0, 0, 0 }
		for _, r in ipairs(readings) do
			local dx, dy, dz = x - r.x, y - r.y, z - r.z
			local range = math.sqrt(dx * dx + dy * dy + dz * dz)
			if range < 1e-6 then return nil end
			local j = { dx / range, dy / range, dz / range }
			local misfit = range - r.d
			for a = 1, 3 do
				Jtr[a] = Jtr[a] + j[a] * misfit
				for b = 1, 3 do JtJ[a][b] = JtJ[a][b] + j[a] * j[b] end
			end
		end
		local step = solve3(JtJ, Jtr)
		if not step then return nil end
		x, y, z = x - step[1], y - step[2], z - step[3]
		if x ~= x or y ~= y or z ~= z then return nil end -- not a number: the start led nowhere
		if math.abs(step[1]) + math.abs(step[2]) + math.abs(step[3]) < 1e-4 then break end
	end
	local sum = 0
	for _, r in ipairs(readings) do
		local range = math.sqrt((x - r.x) ^ 2 + (y - r.y) ^ 2 + (z - r.z) ^ 2)
		sum = sum + (range - r.d) ^ 2
	end
	return x, y, z, math.sqrt(sum / #readings)
end

-- x and y from the differences of the equations (straight lines, least squares), the height taken as the flight
-- masters' mean height: a start close to the answer.
local function linearStart(readings, meanZ)
	local a1 = readings[1]
	local q1 = a1.x * a1.x + a1.y * a1.y + (a1.z - meanZ) ^ 2
	local s11, s12, s22, v1, v2 = 0, 0, 0, 0, 0
	for i = 2, #readings do
		local r = readings[i]
		local ax, ay = r.x - a1.x, r.y - a1.y
		local rhs = (a1.d * a1.d - r.d * r.d + r.x * r.x + r.y * r.y + (r.z - meanZ) ^ 2 - q1) / 2
		s11, s12, s22 = s11 + ax * ax, s12 + ax * ay, s22 + ay * ay
		v1, v2 = v1 + ax * rhs, v2 + ay * rhs
	end
	local det = s11 * s22 - s12 * s12
	if math.abs(det) < 1e-9 then return nil end
	return (v1 * s22 - s12 * v2) / det, (s11 * v2 - v1 * s12) / det
end

-- The place whose straight distances to the flight masters fit the measured ones best (least squares). The flight
-- masters stand at much the same height, so a place below them fits nearly as well as its mirror image above them:
-- Gauss-Newton runs from four heights (HEIGHT_STARTS around their mean) and the best fit wins. Checked in a copy of
-- this calculation (28.11.2026) at 2,130 random places on the 71 floors with a world rectangle, both factions: always
-- the right place (from one start only, 12 to 23 % were wrong); with the distances rounded to whole yards (1,420
-- places) within 1.6 yards. Returns x, y, z and the misfit in yards.
local HEIGHT_STARTS = { -900, -300, 300, 900 }
function Locator.Solve(readings, startX, startY)
	if #readings < MIN_READINGS then return nil end
	local meanZ = 0
	for _, r in ipairs(readings) do meanZ = meanZ + r.z end
	meanZ = meanZ / #readings
	local sx, sy = linearStart(readings, meanZ)
	if not sx or sx ~= sx or sy ~= sy then sx, sy = startX or 0, startY or 0 end
	local best
	for _, dz in ipairs(HEIGHT_STARTS) do
		local x, y, z, misfit = newton(readings, sx, sy, meanZ + dz)
		if x and (not best or misfit < best[4]) then best = { x, y, z, misfit } end
	end
	if not best then return nil end
	return best[1], best[2], best[3], best[4]
end

local function inCombat()
	return DR.Safe(InCombatLockdown and InCombatLockdown()) == true
		or DR.Safe(UnitAffectingCombat and UnitAffectingCombat("player")) == true
end

-- Whether a round may run now at all.
function Locator:Wanted()
	if blocked or not supported() or not DR.db or DR.db.locate == false or not DR.db.showPlayer then return false end
	if not DR.currentKey or not DR.currentInstanceID or not DR.Window or not DR.Window:IsShown() then return false end
	local inInstance = DR.Safe(IsInInstance())
	if inInstance ~= true then return false end
	local x, y = UnitPosition("player")
	if type(DR.Safe(x)) == "number" and type(DR.Safe(y)) == "number" then return false end -- the game tells it
	if inCombat() or DR.Safe(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) == true then return false end
	return true
end

local function tooltipShown()
	return GameTooltip ~= nil and GameTooltip:IsShown() == true
end

-- The game's world map with its quest log (QuestMapFrame): every change of the tracking closes the quest details there
-- when the quest shown is not the tracked one (QuestMapFrame_UpdateSuperTrackedQuest), so no round while it is open
-- (since 1.4.3, GitHub issue 3 by tryptotran).
local function worldMapShown()
	return WorldMapFrame ~= nil and WorldMapFrame:IsShown() == true
end

-- The game's navigation marker (the sign that points to what is tracked) is hidden while a round runs, so that it
-- does not jump from flight master to flight master; the game's own alphas come back after the round.
local function showMarker(shown)
	if markerHidden == not shown then return end
	local states, marker = Enum and Enum.NavigationState, SuperTrackedFrame
	if not states or not marker or type(marker.SetTargetAlphaForState) ~= "function" then return end
	for name, alpha in pairs(NAV_ALPHA) do
		if states[name] then call(marker.SetTargetAlphaForState, marker, states[name], shown and alpha or 0) end
	end
	markerHidden = not shown
end

-- Moving makes the place a stale one; standing still starts the wait for the next round.
local function setMoving(on)
	if on == moving then return end
	moving = on
	if on then
		if fix then stale = true end
	else
		stillSince = now()
	end
end

-- true or false; nil where the game does not say.
local function movingNow()
	local m = DR.Safe(call(IsPlayerMoving))
	if type(m) == "boolean" then return m end
	return nil
end

-- Whether there is something to find: no place yet (in this instance), or one from before moving or fighting; and the
-- player has stood still for SETTLE seconds and looks at no tooltip and no world map.
local MOVE_PAUSE = 1 -- QuestLineage: seconds between rounds while walking
local function due()
	-- QuestLineage: also while walking (setting dungeonLocateMoving)
	if moving and DR.measureMoving and not tooltipShown() and not worldMapShown() then return true end
	if moving or tooltipShown() or worldMapShown() or now() - stillSince < SETTLE then return false end
	return not fix or fix.instance ~= DR.currentInstanceID or stale
end

local function distanceNow()
	local d = DR.Safe(call(C_Navigation.GetDistance))
	if type(d) == "number" and d > 0 and d < 1e6 then return d end
	return nil
end

local function trackedIs(id)
	local kind, typeID = call(C_SuperTrack.GetSuperTrackedMapPin)
	return DR.Safe(kind) == TAXI and DR.Safe(typeID) == id
end

local function addReading(r, id, d)
	local node = DR.TaxiNodes[id]
	table.insert(r.readings, { x = node[3], y = node[4], z = node[5], d = d, id = id })
	r.previous = d
end

-- Has the game track a flight master; returns its distance where the game answers within the call (the distance
-- jumps away from the one before), else nil: step() waits for it in the next frames.
local function track(r, id)
	r.expect, r.frames, r.switched = id, 0, true
	local before = distanceNow()
	call(C_SuperTrack.SetSuperTrackedMapPin, TAXI, id)
	local after = distanceNow()
	r.previous = before
	if trustCall and after and trackedIs(id) and (not before or math.abs(after - before) > SAME_READING) then
		r.inCall = r.inCall + 1
		return after
	end
	return nil
end

-- On to the next flight master; distances the game gives within the call are taken at once, so that a round can run
-- within one frame. true while waiting for the game; false when the round has its readings, no flight master is left
-- or the round was dropped meanwhile (SUPER_TRACKING_CHANGED).
local function nextAnchor(r)
	while #r.readings < ANCHORS do
		r.i = r.i + 1
		while r.anchors[r.i] and refused[r.anchors[r.i]] do
			r.i = r.i + 1
		end
		local id = r.anchors[r.i]
		if not id then return false end
		local d = track(r, id)
		if round ~= r then return false end
		if not d then return true end
		addReading(r, id, d)
	end
	return false
end

-- The round is over: the player's tracking and the game's marker come back, the distances give a fix or none.
local function finish(why)
	local r = round
	round = nil
	if r.switched then restoreTracking(r.saved) end
	showMarker(true)
	local n = #r.readings
	if not why then -- a round that ran to its end
		if n == 0 then
			silent = silent + 1
			if silent >= GIVE_UP then blocked = "no answer" end
		else
			silent = 0
		end
	end
	local x, y, z, residual = Locator.Solve(r.readings, r.mx, r.my)
	local good = x and residual <= MAX_RESIDUAL
	if good then
		local before = fix
		fix = { x = x, y = y, z = z, instance = r.instance, t = now(), residual = residual, n = n }
		-- the way from the fix before to this one; a step of less than MIN_STEP yards keeps the heading
		if before and before.instance == r.instance then
			local dx, dy = x - before.x, y - before.y
			local d = math.sqrt(dx * dx + dy * dy)
			if d >= MIN_STEP then heading = { x = dx / d, y = dy / d } end
		else
			heading = nil
		end
		stale = (moving and not DR.measureMoving) or inCombat()
	elseif not why and r.inCall > 0 then
		trustCall = false
	end
	waitUntil = now() + ((good or why) and ((moving and DR.measureMoving) and MOVE_PAUSE or PAUSE) or RETRY)
	local refusedCount = 0
	for _ in pairs(refused) do refusedCount = refusedCount + 1 end
	last = { readings = n, frames = r.used, residual = residual, anchors = #r.anchors, refused = refusedCount,
		why = why or (good and "fix") or (x and "misfit") or "too few" }
end

-- Stop a round now: in combat, on moving, for a tooltip, on leaving or when the setting goes off (the player's
-- tracking comes back).
local function abort(why)
	if round then finish(why) end
end

local function advance(r)
	if not nextAnchor(r) and round == r then finish() end
end

-- A frame: the game's distance to the flight master tracked since the last frame, or wait for it.
local function step()
	local r = round
	r.frames, r.used = r.frames + 1, r.used + 1
	local id = r.anchors[r.i]
	local d = distanceNow()
	if trackedIs(id) and d and d ~= r.previous then
		addReading(r, id, d)
		advance(r)
		return
	end
	if r.frames >= WAIT_FRAMES then
		if not trackedIs(id) then refused[id] = true end
		advance(r)
	end
end

local function start()
	local instanceID = DR.currentInstanceID
	local anchors = pickAnchors(instanceID)
	if not anchors or #anchors < MIN_READINGS then
		waitUntil = now() + RETRY
		return
	end
	local saved = noteTracking()
	if not saved then
		waitUntil = now() + BACK_OFF
		return
	end
	local mx, my = instanceMiddle(instanceID)
	round = { anchors = anchors, i = 0, readings = {}, saved = saved, instance = instanceID, mx = mx, my = my,
		frames = 0, used = 1, inCall = 0 }
	showMarker(false)
	advance(round)
end

QL.Locator = Locator
if not CreateFrame then return end
local frame = CreateFrame("Frame")
Locator.frame = frame
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:RegisterEvent("SUPER_TRACKING_CHANGED")
frame:RegisterEvent("PLAYER_STARTED_MOVING")
frame:RegisterEvent("PLAYER_STOPPED_MOVING")
frame:SetScript("OnEvent", function(_, event)
	if event == "SUPER_TRACKING_CHANGED" then
		-- while a round runs, only its own flight masters may be tracked: anything else is the player's (or another
		-- addon's) choice, which stays; no rounds for a while then
		if round then
			local kind, typeID = call(C_SuperTrack.GetSuperTrackedMapPin)
			kind, typeID = DR.Safe(kind), DR.Safe(typeID)
			local ours = false
			if kind == TAXI then
				for _, id in ipairs(round.anchors) do
					if id == typeID then ours = true break end
				end
			end
			if not ours then
				round = nil
				showMarker(true)
				waitUntil = now() + BACK_OFF
			end
		end
		return
	end
	if event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STOPPED_MOVING" then
		setMoving(event == "PLAYER_STARTED_MOVING")
		return
	end
	abort(event == "PLAYER_REGEN_DISABLED" and "combat" or "left")
	if event == "PLAYER_REGEN_DISABLED" then
		-- the last place stays on the map, faint (MapView), until the first fix after the fight
		if fix then stale = true end
	else
		fix, stale, heading = nil, false, nil
	end
end)
local IDLE_CHECK = 0.25 -- seconds between two looks whether a round is due
frame:SetScript("OnUpdate", function()
	local m = movingNow()
	if m ~= nil then setMoving(m) end
	if round then
		if not Locator:Wanted() then
			abort("paused")
		elseif moving and not DR.measureMoving then
			abort("moved")
		elseif tooltipShown() then
			abort("tooltip")
		elseif worldMapShown() then
			abort("world map")
		else
			step()
		end
	elseif now() >= waitUntil then
		if Locator:Wanted() and due() then
			start()
		else
			waitUntil = now() + IDLE_CHECK
		end
	end
end)

-- Whether the place shown is one from before moving or fighting (no rounds then): the map draws it faint.
function Locator:Held()
	return fix ~= nil and stale
end

-- The last position found in the instance the player is in (Held tells whether it is from before moving or
-- fighting): x (north), y (west), instanceID.
function Locator:Get()
	if not fix or blocked or not DR.db or DR.db.locate == false then return nil end
	if fix.instance ~= DR.currentInstanceID then return nil end
	return fix.x, fix.y, fix.instance
end

-- The way the player last walked (since 1.4.2): x and y of a unit vector in world coordinates (x north, y west), from
-- the place of the fix before to the place of the last one; nil before the first walk. The game gives no facing inside
-- dungeons, so the map's arrow points this way (MapView); it does not turn while the player stands and turns.
function Locator:Heading()
	if not heading or not self:Get() then return nil end
	return heading.x, heading.y
end

-- For /fdr pos: a short line about the locator.
function Locator:Describe()
	if not supported() then return "locator: not available in this client" end
	if blocked then return "locator: stopped (" .. blocked .. ")" end
	local state = DR.db and DR.db.locate == false and "off" or (round and "measuring" or "on")
	local text = "locator: " .. state
	if fix then
		text = text .. (", fix %.1fs old, misfit %.1f yd from %d distances"):format(now() - fix.t, fix.residual, fix.n)
		if self:Held() then
			text = text .. (inCombat() and ", kept through the fight" or ", kept until you stand still")
		end
	end
	if last then
		local frames = last.frames or 0
		text = text .. (", last round %s: %d distances in %d frame%s, %d flight masters, %d refused"):format(
			tostring(last.why), last.readings, frames, frames == 1 and "" or "s", last.anchors, last.refused)
	end
	if not trustCall then text = text .. ", waits for the game's distances" end
	return text
end

-- For the tests: whether a round is under way, and the flight masters chosen for an instance.
function Locator:Busy()
	return round ~= nil
end
Locator.PickAnchors = pickAnchors

-- For the tests: forget everything (fix, refusals, stop) as after a reload.
function Locator:Reset()
	if round then finish("reset") end
	fix, heading, blocked, silent, waitUntil, last = nil, nil, nil, 0, 0, nil
	stale, moving, stillSince, trustCall = false, false, 0, true
	anchorsFor, refused = {}, {}
	showMarker(true)
end
