-- Navigation logic for the arrow: where a quest sends you now, where you are, and the way.
-- No frames here (Arrow.lua draws); client calls are pcall-guarded, and values the client may
-- hand back as "secret" (issecretvalue) read as nil.
--
--   QL.QuestTarget(id, ctx) -> { kind = pickup|objective|turnin, label, points = { {map, x, y}, ... } } | nil
--       pickup     the quest is not in the log: where its giver stands
--       objective  in the log and not complete: the creatures, objects and item droppers of
--                  its unfinished objectives (or its exploration spot)
--       turnin     complete (or nothing else known): where it is handed in
--   QL.PlayerPosition() -> map, x, y        (0-1 on the player's best map)
--   QL.ProjectToMap(fromMap, x, y, toMap) -> x, y   through world coordinates, same continent only
--   QL.Bearing(dx, dy, facing) -> radians to rotate an up-pointing arrow
--   QL.Locate(target) -> { dist, dx, dy, point, map, px, py } | { otherMap = point } | nil

local _, QL = ...

local atan2 = math.atan2 or math.atan
local TWO_PI = math.pi * 2
local MAX_POINTS = 150

local function plain(v)
	if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function xyOf(pos)
	if type(pos) ~= "table" then return nil end
	if pos.GetXY then
		local ok, x, y = pcall(pos.GetXY, pos)
		if ok then return plain(x), plain(y) end
	end
	return plain(pos.x), plain(pos.y)
end

-- Targets ------------------------------------------------------------------------------------

-- Spawn points of an NPC or object, as {map, x 0-1, y 0-1}; instance markers (-1, -1) skipped.
local function addSpawns(points, kind, id)
	local spawns = kind == "npc" and QL.N(id, "spawns") or QL.O(id, "spawns")
	if type(spawns) ~= "table" then return end
	for area, list in pairs(spawns) do
		local map = QL.AreaUiMap(area)
		if map and type(list) == "table" then
			for _, p in ipairs(list) do
				if #points >= MAX_POINTS then return end
				if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
					points[#points + 1] = { map = map, x = p[1] / 100, y = p[2] / 100 }
				end
			end
		end
	end
end

-- An NPC's patrol from the database (QuestieDB's "waypoints", read through its public API like every
-- other field): per zone either one path { {x, y}, ... } or several { { {x, y}, ... }, ... }, 0-100;
-- both shapes are taken. -> { {map, points = { {x, y} 0-1 }} }, paths of two points or more; cached.
local patrols = {}
function QL.NpcPatrol(npc)
	npc = tonumber(npc)
	if not npc then return {} end
	if patrols[npc] then return patrols[npc] end
	local out = {}
	local wp = QL.N(npc, "waypoints")
	if type(wp) == "table" then
		for area, list in pairs(wp) do
			local map = QL.AreaUiMap(area)
			if map and type(list) == "table" then
				local paths = (type(list[1]) == "table" and type(list[1][1]) == "table") and list or { list }
				for _, path in ipairs(paths) do
					local pts = {}
					for _, p in ipairs(type(path) == "table" and path or {}) do
						if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
							pts[#pts + 1] = { x = p[1] / 100, y = p[2] / 100 }
						end
					end
					if #pts >= 2 then out[#out + 1] = { map = map, points = pts } end
				end
			end
		end
	end
	patrols[npc] = out
	return out
end
QL.ClearPatrols = function() patrols = {} end
-- asked before the database was ready, a patrol would stay empty: ask again once it is
if QL.On then QL.On("INDEX_READY", function() patrols = {} end) end

-- A wanderer (an NPC with at most two spawn points and a patrol): the points along its way join its
-- spawn points (at most 24 per path), so the arrow leads to the nearest part of its route, where
-- it can be met, and not only to where the database saw it first.
local function addPatrol(points, npc)
	local n = 0
	local spawns = QL.N(npc, "spawns")
	if type(spawns) == "table" then
		for _, list in pairs(spawns) do if type(list) == "table" then n = n + #list end end
	end
	if n > 2 then return end
	for _, path in ipairs(QL.NpcPatrol(npc)) do
		local step = math.max(1, math.ceil(#path.points / 24))
		for i = 1, #path.points, step do
			if #points >= MAX_POINTS then return end
			local p = path.points[i]
			points[#points + 1] = { map = path.map, x = p.x, y = p.y, patrol = true }
		end
	end
end

-- /ql devriye [npc]: what the database holds for an NPC's patrol (the target's when no id)
function QL.PatrolDebug(rest)
	local chat = QL.Chat or print
	local npc = tonumber(rest)
	if not npc and UnitGUID then
		local ok, guid = pcall(UnitGUID, "target")
		local kind, id = nil, nil
		if ok and type(guid) == "string" then
			local parts = { strsplit and strsplit("-", guid) }
			kind, id = parts[1], parts[6]
		end
		if kind == "Creature" then npc = tonumber(id) end
	end
	if not npc then chat("QuestLineage: /ql devriye <npc id>, or target the creature"); return end
	local wp = QL.N(npc, "waypoints")
	chat(("QuestLineage: %s (%d) · waypoints: %s"):format(tostring(QL.N(npc, "name")), npc, type(wp)))
	if type(wp) == "table" then
		for area, list in pairs(wp) do
			local nested = type(list) == "table" and type(list[1]) == "table" and type(list[1][1]) == "table"
			chat(("  zone %s -> map %s · %s · %d entries"):format(tostring(area), tostring(QL.AreaUiMap(area)), nested and "several paths" or "one path", type(list) == "table" and #list or 0))
		end
	end
	for i, path in ipairs(QL.NpcPatrol(npc)) do chat(("  path %d: map %d, %d points"):format(i, path.map, #path.points)) end
end

-- A quest's exploration objective ("Scout the gazebo ..."): QuestieDB's triggerEnd
-- {text, {[area] = {{x, y}, ...}}} -> { {map, x, y}, ... }, text
function QL.ExplorePoints(questId)
	local points = {}
	local trigger = QL.Q(questId, "triggerEnd")
	if type(trigger) ~= "table" then return points, nil end
	if type(trigger[2]) == "table" then
		for area, list in pairs(trigger[2]) do
			local map = QL.AreaUiMap(area)
			if map and type(list) == "table" then
				for _, p in ipairs(list) do
					if #points >= MAX_POINTS then break end
					if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
						points[#points + 1] = { map = map, x = p[1] / 100, y = p[2] / 100 }
					end
				end
			end
		end
	end
	return points, type(trigger[1]) == "string" and trigger[1] or nil
end

-- The words of an exploration objective in the chosen language. QuestieDB's text is English; with
-- Turkish on, WoWTR's objective text stands in for it, but only for a quest whose one objective is
-- the exploration (no creature, object or item tasks), where that text is about this spot alone.
function QL.ExploreTitle(questId, english)
	if QL.UseTurkish and QL.UseTurkish() and QL.QuestText and #QL.QuestTasks(questId) == 0 then
		local tr = QL.QuestText(questId, "Objectives")
		if tr then return tr end
	end
	return english
end

-- Other ways to get an item when no creature or object is listed as dropping it, from what
-- the database has about it: the quest that rewards it (its hand-in), an item it comes out of (a
-- crate, a bag: where that one drops) and the vendors that sell it. Each field is asked
-- through the public API and may be missing on this build: nothing is guessed.
-- -> { {kind = "reward"|"container"|"vendor", id, name, points = { {map, x, y} }}, ... } (a few)
function QL.ItemOtherSources(item)
	local out = {}
	local function points(list, cap)
		local pts = {}
		for _, p in ipairs(list or {}) do
			if #pts >= (cap or 40) then break end
			pts[#pts + 1] = p
		end
		return pts
	end
	for n, q in ipairs(QL.Ids(QL.I(item, "questRewards"))) do
		if n > 3 then break end
		local t = QL.QuestStageTarget and QL.QuestStageTarget(q, "turnin")
		if t and t.points and #t.points > 0 then
			out[#out + 1] = { kind = "reward", id = q, name = (QL.L("Reward: ")) .. (QL.QuestTitle and QL.QuestTitle(q) or ("#" .. q)), points = points(t.points) }
		end
	end
	for n, box in ipairs(QL.Ids(QL.I(item, "itemDrops"))) do
		if n > 4 then break end
		local pts = {}
		for m, npc in ipairs(QL.Ids(QL.I(box, "npcDrops"))) do
			if m > 4 then break end
			addSpawns(pts, "npc", npc)
		end
		for m, obj in ipairs(QL.Ids(QL.I(box, "objectDrops"))) do
			if m > 4 then break end
			addSpawns(pts, "object", obj)
		end
		if #pts > 0 then
			local name = QL.I(box, "name")
			out[#out + 1] = { kind = "container", id = box, name = QL.L("Inside: ") .. (type(name) == "string" and name or ("#" .. box)), points = points(pts) }
		end
	end
	for n, npc in ipairs(QL.Ids(QL.I(item, "vendors"))) do
		if n > 6 then break end
		local pts = {}
		addSpawns(pts, "npc", npc)
		if #pts > 0 then
			local name = QL.N(npc, "name")
			out[#out + 1] = { kind = "vendor", id = npc, name = QL.L("Sold by: ") .. (type(name) == "string" and name or ("#" .. npc)), points = points(pts) }
		end
	end
	return out
end

-- /ql item <id | name>: what the database holds about a quest item, field by field (to see why no
-- place is known)
function QL.ItemDebug(rest)
	local chat = QL.Chat or print
	local id = tonumber(rest)
	if not id and rest and rest ~= "" and QL.SearchItems then
		local found = QL.SearchItems(rest)
		id = found[1] and found[1].id
	end
	if not id then chat("QuestLineage: /ql item <item id or name>"); return end
	chat(("QuestLineage: item %d · %s"):format(id, tostring(QL.I(id, "name"))))
	for _, field in ipairs({ "npcDrops", "objectDrops", "itemDrops", "vendors", "questRewards", "startQuest", "class", "subClass", "itemLevel", "requiredLevel" }) do
		local v = QL.I(id, field)
		local desc = type(v)
		if type(v) == "table" then desc = "table (" .. #QL.Ids(v) .. ")" elseif v ~= nil then desc = desc .. " " .. tostring(v) end
		chat(("  %s: %s"):format(field, desc))
	end
	local needs = QL.index and QL.index.itemNeeds and QL.index.itemNeeds[id] or {}
	for i, q in ipairs(needs) do
		if i > 5 then break end
		chat(("  needed by quest %d (%s)"):format(q, tostring(QL.QuestTitle(q))))
	end
	for i, s in ipairs(QL.ItemOtherSources(id)) do chat(("  other source %d: %s · %d points"):format(i, s.name, #s.points)) end
end

-- Where an NPC or object stands, or (an item) where it drops: { {map, x, y}, ... }
-- kind "area": a quest's exploration spots (id = the quest)
function QL.SpawnPoints(kind, id)
	local points = {}
	if kind == "area" then
		points = QL.ExplorePoints(id)
	elseif kind == "npc" or kind == "object" then
		addSpawns(points, kind, id)
		if kind == "npc" then addPatrol(points, id) end
	elseif kind == "item" then
		local droppers = QL.ItemDroppers and QL.ItemDroppers(id) or QL.Ids(QL.I(id, "npcDrops"))
		for n, npc in ipairs(droppers) do
			if n > 5 then break end
			addSpawns(points, "npc", npc)
		end
		for n, obj in ipairs(QL.Ids(QL.I(id, "objectDrops"))) do
			if n > 5 then break end
			addSpawns(points, "object", obj)
		end
		-- nobody listed: the reward quest's hand-in, a container it comes from, a vendor
		if #points == 0 then
			for _, src in ipairs(QL.ItemOtherSources(id)) do
				for _, p in ipairs(src.points) do
					if #points >= MAX_POINTS then break end
					points[#points + 1] = p
				end
			end
		end
	end
	return points
end

local function personPoints(field, id)
	local by = QL.Q(id, field)
	local points = {}
	if type(by) ~= "table" then return points, nil end
	local name
	for _, npc in ipairs(QL.Ids(by[1])) do
		addSpawns(points, "npc", npc)
		addPatrol(points, npc) -- a wandering giver or ender: met along its way
		name = name or QL.N(npc, "name")
	end
	for _, obj in ipairs(QL.Ids(by[2])) do
		addSpawns(points, "object", obj)
		name = name or QL.O(obj, "name")
	end
	return points, name
end

local function objectivePoints(id)
	local L = QL.L
	local tasks = QL.QuestTasks(id)
	local live = QL.LiveObjectives(id)
	local points, labels = {}, {}
	for i, t in ipairs(tasks) do
		local done = live and live[i] and live[i].done
		if not done then
			local before = #points
			if t.kind == "npc" then
				addSpawns(points, "npc", t.id)
				addPatrol(points, t.id)
			elseif t.kind == "object" then
				addSpawns(points, "object", t.id)
			elseif t.kind == "item" then
				-- the database's droppers and the creatures you looted it from yourself
				local droppers = QL.ItemDroppers and QL.ItemDroppers(t.id) or QL.Ids(QL.I(t.id, "npcDrops"))
				for n, npc in ipairs(droppers) do
					if n > 8 then break end
					addSpawns(points, "npc", npc)
				end
				for n, obj in ipairs(QL.Ids(QL.I(t.id, "objectDrops"))) do
					if n > 5 then break end
					addSpawns(points, "object", obj)
				end
			end
			if #points > before then
				local verb = t.kind == "npc" and L("Slay") or (t.kind == "item" and L("Collect") or L("Use"))
				labels[#labels + 1] = verb .. ": " .. (t.text or t.name or "?")
			end
		end
	end
	-- an exploration objective: {text, {[area] = {{x, y}, ...}}}
	if #points == 0 then
		local trigger = QL.Q(id, "triggerEnd")
		if type(trigger) == "table" and type(trigger[2]) == "table" then
			for area, list in pairs(trigger[2]) do
				local map = QL.AreaUiMap(area)
				if map and type(list) == "table" then
					for _, p in ipairs(list) do
						if type(p) == "table" and type(p[1]) == "number" and p[1] >= 0 then
							points[#points + 1] = { map = map, x = p[1] / 100, y = p[2] / 100 }
						end
					end
				end
			end
			if #points > 0 then labels[#labels + 1] = type(trigger[1]) == "string" and trigger[1] or L("Explore") end
		end
	end
	return points, table.concat(labels, " · ")
end

-- Does the quest still have work to do (objectives not done), whether or not the database knows where?
-- A logged quest: its live objectives, any not done. Not logged: the database's tasks (not
-- reputation) or an exploration spot. Used so a quest with unfinished objectives is never treated as
-- ready to hand in just because their places are unknown.
function QL.HasOpenObjectives(id)
	local live = QL.LiveObjectives and QL.LiveObjectives(id)
	if type(live) == "table" and #live > 0 then
		for _, o in ipairs(live) do
			if not o.done then return true end
		end
		return false
	end
	local ok, tasks = pcall(QL.QuestTasks, id)
	if ok and type(tasks) == "table" then
		for _, t in ipairs(tasks) do
			if t.kind ~= "rep" then return true end
		end
	end
	local pts, text = QL.ExplorePoints(id)
	return #pts > 0 or text ~= nil
end

-- What the arrow says for a quest not in your log: "Pick up" only when it can be taken now. A quest
-- that cannot (a quest before it is not done, your level is too low, it is closed or not for your
-- character) still points at its giver, but says so.
local function pickupLabel(status, id, name)
	local L = QL.L
	name = name or L("unknown")
	if status == "toolow" then
		local req = tonumber(QL.Q(id, "requiredLevel"))
		return (req and L("Level %d needed: "):format(req) or L("Level too low: ")) .. name
	elseif status == "locked" then
		return L("Not available yet: ") .. name
	elseif status == "closed" then
		return L("No longer available: ") .. name
	elseif status == "other" then
		return L("Not for your character: ") .. name
	end
	return L("Pick up: ") .. name
end

function QL.QuestTarget(id, ctx)
	local L = QL.L
	ctx = ctx or QL.Context()
	local s = QL.NodeStatus(id, ctx)
	if s == "done" then return nil end
	-- a timed quest whose time ran out cannot be finished: it has to be taken again from its giver
	if ctx.failed and ctx.failed[id] then
		local points, name = personPoints("startedBy", id)
		return { kind = "pickup", label = L("Time ran out, take it again: ") .. (name or L("unknown")), points = points, questId = id }
	end
	if s == "active" then
		local points, label = objectivePoints(id)
		if #points > 0 then return { kind = "objective", label = label, points = points, questId = id } end
		-- objectives left but no known place: still an objective target (no points: the arrow says
		-- "No location data"), never the hand-in, which the quest cannot be handed in at yet
		if not (ctx.complete and ctx.complete[id]) and QL.HasOpenObjectives(id) then
			return { kind = "objective", label = L("Objectives: no known place"), points = {}, questId = id }
		end
	end
	if s == "active" or s == "ready" then
		local points, name = personPoints("finishedBy", id)
		return { kind = "turnin", label = L("Turn in: ") .. (name or L("unknown")), points = points, questId = id }
	end
	local points, name = personPoints("startedBy", id)
	return { kind = "pickup", label = pickupLabel(s, id, name), points = points, questId = id }
end

-- Where one stage of a quest happens, whatever its state now: "pickup" (the giver), "objective" (the
-- unfinished objectives' spots; nil when the database has none) or "turnin" (the finisher). Same shape
-- as QL.QuestTarget; used by the plan to order the stages of quests not reached yet.
function QL.QuestStageTarget(id, stage)
	local L = QL.L
	if stage == "objective" then
		local points, label = objectivePoints(id)
		if #points == 0 then return nil end
		return { kind = "objective", label = label, points = points, questId = id }
	elseif stage == "turnin" then
		local points, name = personPoints("finishedBy", id)
		return { kind = "turnin", label = L("Turn in: ") .. (name or L("unknown")), points = points, questId = id, who = name }
	end
	local points, name = personPoints("startedBy", id)
	return { kind = "pickup", label = L("Pick up: ") .. (name or L("unknown")), points = points, questId = id, who = name }
end

-- Position and geometry ------------------------------------------------------------------------

function QL.PlayerPosition()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
	local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
	map = ok and plain(map) or nil
	if not map then return nil end
	local got, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
	if not got or not pos then return map end
	local x, y = xyOf(pos)
	if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return map end
	return map, x, y
end

function QL.ProjectToMap(fromMap, x, y, toMap)
	if fromMap == toMap then return x, y end
	if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local ok, inst, world = pcall(C_Map.GetWorldPosFromMapPos, fromMap, CreateVector2D(x, y))
	inst = ok and plain(inst) or nil
	if inst == nil or not world then return nil end
	local ok2, map, pos = pcall(C_Map.GetMapPosFromWorldPos, inst, world, toMap)
	if not ok2 or plain(map) ~= toMap then return nil end
	local px, py = xyOf(pos)
	if type(px) ~= "number" or type(py) ~= "number" then return nil end
	return px, py
end

-- A map spot in world yards: instance (continent) id, x, y. Points on different continents
-- have different instances; distances only make sense within one.
function QL.WorldPoint(map, x, y)
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	inst = ok and plain(inst) or nil
	if inst == nil or not pos then return nil end
	local wx, wy = xyOf(pos)
	if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
	return inst, wx, wy
end

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	w, h = ok and plain(w) or nil, ok and plain(h) or nil
	if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
	return w, h
end

-- dx, dy: target minus player on the map (y down). facing: GetPlayerFacing (radians,
-- counter-clockwise, north = 0). The result rotates an up-pointing arrow to the target.
function QL.Bearing(dx, dy, facing)
	return (atan2(-dx, -dy) - (facing or 0)) % TWO_PI
end

-- Projected points are cached per player map until the target changes.
local projCache = setmetatable({}, { __mode = "k" })

function QL.Locate(target)
	if not target or not target.points or #target.points == 0 then return nil end
	local map, px, py = QL.PlayerPosition()
	if not map or not px then return nil end
	local w, h = mapSize(map)
	if not w then return nil end
	local cache = projCache[target]
	if not cache or cache.map ~= map then
		cache = { map = map, pts = {} }
		for _, p in ipairs(target.points) do
			local x, y = QL.ProjectToMap(p.map, p.x, p.y, map)
			if x then cache.pts[#cache.pts + 1] = { x = x, y = y, src = p } end
		end
		projCache[target] = cache
	end
	if #cache.pts == 0 then return { otherMap = target.points[1] } end
	local best, bestD2, bdx, bdy
	for _, p in ipairs(cache.pts) do
		local dx, dy = (p.x - px) * w, (p.y - py) * h
		local d2 = dx * dx + dy * dy
		if not bestD2 or d2 < bestD2 then best, bestD2, bdx, bdy = p, d2, dx, dy end
	end
	return { dist = math.sqrt(bestD2), dx = bdx, dy = bdy, point = best.src, map = map, px = px, py = py }
end

-- Distances for lists: each quest's target is built once and kept until the quest log or the
-- data changes (the projection cache above then makes a re-measure cheap), so the list can
-- refresh distances every second while you move.
--   QL.QuestDistance(id, ctx) -> yards | nil, mapName (when the spot is on another map)
--   QL.DistanceText(id, ctx) -> "120 yd" | "Mulgore" | nil
local targetCache = {}
local function clearTargets() targetCache = {} end
QL.On("STATE_CHANGED", clearTargets)
QL.On("INDEX_READY", clearTargets)

function QL.QuestDistance(id, ctx)
	local t = targetCache[id]
	if t == nil then
		t = QL.QuestTarget(id, ctx) or false
		targetCache[id] = t
	end
	if not t then return nil end
	local loc = QL.Locate(t)
	if not loc then return nil end
	if loc.otherMap then return nil, QL.MapName(loc.otherMap.map) end
	return loc.dist
end

-- Length unit (setting distanceUnit: yd | m | km). The game measures in yards; 1 yd = 0.9144 m.
--   QL.DistanceParts(yards) -> number text, unit text   (the arrow shows them apart)
--   QL.FormatDistance(yards) -> "120 yd" | "110 m" | "1.4 km"
local function decimal(v, places)
	local s = ("%." .. places .. "f"):format(v)
	if QL.UseTurkish and QL.UseTurkish() then s = s:gsub("%.", ",") end
	return s
end

function QL.DistanceUnit()
	local u = QL.DB().distanceUnit
	if u == "m" or u == "km" then return u end
	return "yd"
end

function QL.DistanceParts(y)
	y = tonumber(y) or 0
	local unit = QL.DistanceUnit()
	if unit == "yd" then return tostring(math.floor(y + 0.5)), QL.L("yd") end
	local m = y * 0.9144
	if unit == "km" then
		return decimal(m / 1000, m < 1000 and 2 or 1), QL.L("km")
	end
	if m >= 1000 then return decimal(m / 1000, 1), QL.L("km") end
	return tostring(math.floor(m + 0.5)), QL.L("m")
end

function QL.FormatDistance(y)
	y = tonumber(y) or 0
	if QL.DistanceUnit() == "yd" and y >= 1000 then
		return QL.L("%s k yd"):format(decimal(y / 1000, 1))
	end
	local n, u = QL.DistanceParts(y)
	return n .. " " .. u
end

function QL.DistanceText(id, ctx)
	local d, other = QL.QuestDistance(id, ctx)
	if d then return QL.FormatDistance(d) end
	return other
end

-- Distance with a small arrow mark in front, coloured by how near it is: within 100 yards the
-- accent, farther the text colour, on another map muted.
--   QL.DistanceMarkup(id, ctx, iconSize) -> "|T...|t 191 yd" | nil
local NEAR = 100
function QL.DistanceMarkup(id, ctx, iconSize)
	local text = QL.DistanceText(id, ctx)
	if not text then return nil end
	local T = QL.Theme
	local d = QL.QuestDistance(id, ctx)
	local c = (not d and T.C.muted) or (d < NEAR and T.C.accent) or T.C.text
	local size = iconSize or 11
	local icon = ("|TInterface\\AddOns\\QuestLineage\\Media\\arrow:%d:%d:0:0:128:128:0:128:0:128:%d:%d:%d|t"):format(
		size, size, math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
	return icon .. " " .. T.Hex(c) .. text .. "|r"
end

-- Statuses with somewhere to go: a quest you can take, are on, or can hand in.
local GOES = { available = true, active = true, ready = true }
function QL.HasPlace(status) return GOES[status] or false end

function QL.MapName(map)
	if not (C_Map and C_Map.GetMapInfo) then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, map)
	return ok and type(info) == "table" and info.name or nil
end
