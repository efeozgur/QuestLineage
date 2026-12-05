-- Your own routes on dungeon maps: drawn by hand on the Dungeons tab's map, kept per dungeon (account
-- wide), loaded when you enter the dungeon, shown in a map window while you play.
--
-- The game gives no walls or corridors, and inside instances it may hide your position; a route is
-- the points you put down, in order. With a position the next point moves on by itself; without
-- one, ‹ › move it on. Points are 0-1 on their floor's picture (DungeonMap.lua floors), which is
-- the floor's uiMap frame, so the player's map position lands on the same spot.
--
-- Data (QuestLineageDB.dungeonRoutes[area] = { active = name, routes = { [name] = { points =
-- { {floor, x, y}, ... }, savedAt } } }):
--   QL.DRoutes(area) -> names (sorted)          QL.DRouteActive(area) -> name | nil
--   QL.DRouteSelect(area, name)                  QL.DRouteNew(area, name?) -> name ("Route 1", ...)
--   QL.DRouteDelete(area, name?)                 QL.DRouteRename(area, old, new) -> true | nil
--   QL.DRoutePoints(area, name?) -> points
--   QL.DRouteAdd(area, floor, x, y, at?)          QL.DRouteMove(area, i, floor, x, y)
--   QL.DRouteRemove(area, i)  QL.DRouteUndo(area)  QL.DRouteClear(area)   (the active route)
--   QL.DRouteNearestPiece(points, floor, x, y) -> index to insert at (between a piece's ends)
--   QL.DRouteNext(area, floor, x, y) -> the next point's index (moves on within REACH)
--   QL.DRouteStep(area, d) -> index    QL.DRouteProgress(area) -> index
--   QL.PlayerDungeon() -> area | nil (inside an instance only)
-- Every change fires DUNGEON_ROUTE_CHANGED (area).
-- Drawing: QL.DrawDungeonRoute(map, view) on a ZoneMap (Map:ShowDungeon calls it); view.edit turns
-- editing on (click = add, Shift-click = insert, drag a badge = move, right-click = remove).
-- Window: QL.ShowDungeonMapWindow(area), QL.ToggleDungeonMapWindow(); opens by itself in a dungeon
-- (setting dungeonMapAuto) with a "ROUTE LOADED" card (dungeonRouteToast).

local _, QL = ...
local function L(s) return QL.L(s) end
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local REACH = 0.02     -- map units: a point is reached within this distance
local UNDO_MAX = 20

-- Data ---------------------------------------------------------------------------------------------

local function store(area, create)
	local db = QL.DB()
	if type(db.dungeonRoutes) ~= "table" then
		if not create then return nil end
		db.dungeonRoutes = {}
	end
	local d = db.dungeonRoutes[area]
	if type(d) ~= "table" then
		if not create then return nil end
		d = { routes = {} }
		db.dungeonRoutes[area] = d
	end
	if type(d.routes) ~= "table" then d.routes = {} end
	return d
end

local function changed(area) QL.Fire("DUNGEON_ROUTE_CHANGED", area) end

local undo = {}       -- [area] = { {name, points copy}, ... } this session
local progress = {}   -- [area] = index of the next point, this session

local function copyPoints(points)
	local out = {}
	for i, p in ipairs(points or {}) do out[i] = { p[1], p[2], p[3], p[4], p[5] } end
	return out
end

-- The creatures living in a dungeon (Data.lua index.dungeonNpcs: their zone is it), the likely
-- bosses first: rank (boss, rare elite, elite), then level. The database gives no places inside
-- dungeons, so a boss is put on the map by linking it to a route point (QL.DRouteSetBoss).
--   -> { {npc, name, level, rank, elite}, ... }
local creatureCache = {}
QL.On("INDEX_READY", function() creatureCache = {} end)
local RANK_ORDER = { [3] = 4, [2] = 3, [1] = 2, [4] = 1, [0] = 0 }

function QL.DungeonCreatures(area)
	if creatureCache[area] then return creatureCache[area] end
	local ids = QL.index and QL.index.dungeonNpcs and QL.index.dungeonNpcs[area] or {}
	local out, seen = {}, {}
	for _, id in ipairs(ids) do
		local name = QL.N(id, "name")
		if type(name) == "string" and name ~= "" and not seen[name] then
			seen[name] = true
			local rank = tonumber(QL.N(id, "rank")) or 0
			out[#out + 1] = { npc = id, name = name, rank = rank, elite = rank == 1 or rank == 2 or rank == 3,
				level = tonumber(QL.N(id, "maxLevel")) or tonumber(QL.N(id, "minLevel")) }
		end
	end
	table.sort(out, function(a, b)
		local ra, rb = RANK_ORDER[a.rank] or 0, RANK_ORDER[b.rank] or 0
		if ra ~= rb then return ra > rb end
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		return a.name < b.name
	end)
	if QL.index then creatureCache[area] = out end
	return out
end

function QL.DRoutes(area)
	local d = store(area)
	local out = {}
	for name, r in pairs(d and d.routes or {}) do
		if type(r) == "table" then out[#out + 1] = name end
	end
	table.sort(out)
	return out
end

function QL.DRouteActive(area)
	local d = store(area)
	if not d then return nil end
	if d.active and d.routes[d.active] then return d.active end
	local names = QL.DRoutes(area)
	d.active = names[1]
	return d.active
end

function QL.DRouteSelect(area, name)
	local d = store(area)
	if not (d and d.routes[name]) then return false end
	d.active = name
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteNew(area, name)
	local d = store(area, true)
	if not name or name == "" or d.routes[name] then
		local n = 1
		repeat name = L("Route %d"):format(n); n = n + 1 until not d.routes[name]
	end
	d.routes[name] = { points = {}, savedAt = time and time() or 0 }
	d.active = name
	progress[area] = nil
	changed(area)
	return name
end

function QL.DRouteDelete(area, name)
	local d = store(area)
	name = name or (d and d.active)
	if not (d and name and d.routes[name]) then return false end
	d.routes[name] = nil
	if d.active == name then d.active = nil end
	QL.DRouteActive(area)
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteRename(area, old, new)
	local d = store(area)
	if not (d and d.routes[old]) or type(new) ~= "string" or new == "" or d.routes[new] then return nil end
	d.routes[new], d.routes[old] = d.routes[old], nil
	if d.active == old then d.active = new end
	changed(area)
	return true
end

function QL.DRoutePoints(area, name)
	local d = store(area)
	name = name or QL.DRouteActive(area)
	local r = d and name and d.routes[name]
	return r and r.points or {}
end

-- the active route, made when there is none (a first click on the map starts "Route 1")
local function activeRoute(area)
	local d = store(area, true)
	local name = QL.DRouteActive(area) or QL.DRouteNew(area)
	return d.routes[name], name
end

local function remember(area, r, name)
	undo[area] = undo[area] or {}
	local list = undo[area]
	list[#list + 1] = { name = name, points = copyPoints(r.points) }
	if #list > UNDO_MAX then table.remove(list, 1) end
end

local function clamp(v) return math.max(0, math.min(1, v)) end

function QL.DRouteAdd(area, floor, x, y, at)
	if type(floor) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	local r, name = activeRoute(area)
	remember(area, r, name)
	local p = { floor, clamp(x), clamp(y) }
	if at and at >= 1 and at <= #r.points then table.insert(r.points, at, p) else r.points[#r.points + 1] = p; at = #r.points end
	r.savedAt = time and time() or r.savedAt
	changed(area)
	return at
end

function QL.DRouteMove(area, i, floor, x, y)
	local r, name = activeRoute(area)
	if not r.points[i] then return false end
	remember(area, r, name)
	r.points[i] = { floor or r.points[i][1], clamp(x), clamp(y), r.points[i][4], r.points[i][5] }
	changed(area)
	return true
end

-- link a boss to a point of the active route: a creature id (its face) and/or the game's encounter id
-- (its kill moves the route on); both nil unlink it
function QL.DRouteSetBoss(area, i, npc, encounter)
	local r, name = activeRoute(area)
	local p = r.points[i]
	if not p then return false end
	remember(area, r, name)
	p[4] = tonumber(npc)
	p[5] = tonumber(encounter)
	changed(area)
	return true
end

-- The game's boss list of a dungeon (ForeverDungeonRoutes' copy of the DungeonEncounter table,
-- FDREncounters.lua), in the game's order; each with the creature of the same name when the database
-- knows one (for its face).
--   QL.DungeonEncounters(area) -> { {id, ids, name, npc}, ... }
local encounterCache = {}
-- A boss's name as a key: the game's boss list and the database's creatures do not always write a
-- name alike ("Rhahk'Zor" / "Rhahk'zor", "The Unforgiven" / "Unforgiven", punctuation), so names are
-- compared lower case, without "the ", punctuation and extra spaces.
function QL.BossKey(name)
	if type(name) ~= "string" then return nil end
	local k = name:lower():gsub("^the%s+", ""):gsub("[%p]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	return k ~= "" and k or nil
end

-- A boss's level: the highest level of the dungeon's creatures with its name (QuestieDB), else the
-- dungeon's top level as an estimate. -> level, approximate (true when it is the dungeon's)
function QL.BossLevel(area, entry)
	if not entry then return nil end
	local want = QL.BossKey(entry.name)
	local best
	local function take(npc)
		local lv = tonumber(QL.N(npc, "maxLevel")) or tonumber(QL.N(npc, "minLevel"))
		if lv and lv > 0 and (not best or lv > best) then best = lv end
	end
	if entry.npc then take(entry.npc) end
	for _, npc in ipairs(QL.index and QL.index.dungeonNpcs and QL.index.dungeonNpcs[area] or {}) do
		if want and QL.BossKey(QL.N(npc, "name")) == want then take(npc) end
	end
	if best then return best, false end
	for _, d in ipairs(QL.DungeonOverview and QL.DungeonOverview(QL.Context()) or {}) do
		if d.area == area and d.maxLevel then return d.maxLevel, true end
	end
	return nil
end

function QL.DungeonEncounters(area)
	if encounterCache[area] then return encounterCache[area] end
	local d = QL.FDRDungeon and QL.FDRDungeon(area)
	local list = d and QL.FDR and QL.FDR.Encounters and QL.FDR.Encounters[d.instanceID]
	local byName = {}
	for _, c in ipairs(QL.DungeonCreatures(area)) do byName[QL.BossKey(c.name) or ""] = c.npc end
	local out = {}
	for _, e in ipairs(type(list) == "table" and list or {}) do
		if type(e.ids) == "table" and e.ids[1] and type(e.name) == "string" then
			out[#out + 1] = { id = e.ids[1], ids = e.ids, name = e.name, npc = byName[QL.BossKey(e.name) or ""] }
		end
	end
	if QL.index then encounterCache[area] = out end
	return out
end

-- Loot ------------------------------------------------------------------------------------------------
-- What a dungeon's creatures drop: QuestieDB's npcDrops (index.dropsByNpc, Data.lua) and what the player
-- looted inside themselves (QuestLineageDB.dungeonLoot[npc][item], below: QuestieDB lists drops mainly
-- for quest items, so this fills the rest over time). Grouped by boss in the game's order
-- (QL.DungeonEncounters; every creature of the dungeon with a boss's name counts as that boss), then
-- the dungeon's other creatures. No drop rates: no source QuestLineage may ship has them.
--   QL.DungeonLoot(area) -> { bosses = { {name, npc, encounter, items = {item ids}} }, others = {ids}, total }
local lootCache = {}
QL.On("INDEX_READY", function() lootCache = {} end)

local function learnedLoot()
	local db = QuestLineageDB
	if type(db) ~= "table" then return nil end
	db.dungeonLoot = type(db.dungeonLoot) == "table" and db.dungeonLoot or {}
	return db.dungeonLoot
end

-- index.dropsByNpc[npc] = { items }: built in the index pass at login (Data.lua). Before, each dungeon
-- scanned every item with drops (tens of thousands of checks per dungeon: the Loot tab's list asks for
-- all of them, and the window took seconds to open), then a map was built when the tab first opened.
local function dropsByNpc(index)
	index.dropsByNpc = index.dropsByNpc or {}
	return index.dropsByNpc
end
QL.DropsByNpc = function() return QL.index and dropsByNpc(QL.index) or {} end

-- A world drop: an item dozens of creatures drop (QuestieDB lists the random greens "...of the Bear" on
-- every creature that can drop them), not a boss's own loot. More than WORLD_DROP_MIN creatures.
local WORLD_DROP_MIN = 15
QL.WORLD_DROP_MIN = WORLD_DROP_MIN
function QL.IsWorldDrop(item)
	local c = QL.index and QL.index.dropCount and QL.index.dropCount[item]
	return c ~= nil and c > WORLD_DROP_MIN
end

function QL.DungeonLoot(area)
	if lootCache[area] then return lootCache[area] end
	local res = { bosses = {}, others = {}, world = {}, total = 0 }
	local index = QL.index
	if not index then return res end
	local inDungeon, bossOf = {}, {}
	local bosses = {}
	for i, e in ipairs(QL.DungeonEncounters(area)) do
		local b = { name = e.name, npc = e.npc, encounter = e.id, items = {}, has = {} }
		res.bosses[i] = b
		bosses[QL.BossKey(e.name) or ""] = b
	end
	for _, npc in ipairs(index.dungeonNpcs and index.dungeonNpcs[area] or {}) do
		inDungeon[npc] = true
		local name = QL.N(npc, "name")
		local b = type(name) == "string" and bosses[QL.BossKey(name) or ""]
		if b then bossOf[npc] = b end
	end
	local others, otherHas, counted = res.others, {}, {}
	local worldHas = {}
	local function add(item, npc)
		-- world drops apart: they would bury each boss's own loot
		if QL.IsWorldDrop(item) then
			if (bossOf[npc] or inDungeon[npc]) and not worldHas[item] then worldHas[item] = true; res.world[#res.world + 1] = item end
			return
		end
		local b = bossOf[npc]
		if b then
			if not b.has[item] then b.has[item] = true; b.items[#b.items + 1] = item end
		elseif inDungeon[npc] then
			if not otherHas[item] then otherHas[item] = true; others[#others + 1] = item end
		else
			return
		end
		if not counted[item] then counted[item] = true; res.total = res.total + 1 end
	end
	local byNpc = dropsByNpc(index)
	for npc in pairs(inDungeon) do
		for _, item in ipairs(byNpc[npc] or {}) do add(item, npc) end
	end
	for npc, items in pairs(learnedLoot() or {}) do
		if type(items) == "table" then for item in pairs(items) do add(tonumber(item), tonumber(npc)) end end
	end
	-- an item a boss drops is not listed again under the other creatures
	local kept = {}
	for _, item in ipairs(others) do
		local onBoss = false
		for _, b in ipairs(res.bosses) do if b.has[item] then onBoss = true end end
		if not onBoss then kept[#kept + 1] = item end
	end
	res.others = kept
	if QL.index then lootCache[area] = res end
	return res
end

-- Inside a dungeon, what a creature of it drops (uncommon or better) is remembered: the loot list fills
-- in where the database has nothing (QuestLineageDB.dungeonLoot[npc][item] = true, account wide).
local function npcOfGuid(guid)
	if type(guid) ~= "string" then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
	return tonumber(id)
end

function QL.LearnDungeonLoot(npc, item)
	local store = learnedLoot()
	if not (store and npc and item) then return false end
	store[npc] = type(store[npc]) == "table" and store[npc] or {}
	if store[npc][item] then return false end
	store[npc][item] = true
	lootCache = {}
	return true
end

QL.Event("LOOT_OPENED", function()
	if QL.DB().lootLearn == false then return end
	local area = QL.PlayerDungeon and QL.PlayerDungeon()
	if not area then return end
	if not (GetNumLootItems and GetLootSlotLink and GetLootSourceInfo and strsplit) then return end
	local okN, n = pcall(GetNumLootItems)
	if not okN or type(n) ~= "number" then return end
	local mine = {}
	for _, id in ipairs(QL.index and QL.index.dungeonNpcs and QL.index.dungeonNpcs[area] or {}) do mine[id] = true end
	for slot = 1, n do
		local okL, link = pcall(GetLootSlotLink, slot)
		local item = okL and type(link) == "string" and tonumber(link:match("item:(%d+)"))
		local quality
		if GetLootSlotInfo then
			local okI, _, _, _, _, q = pcall(GetLootSlotInfo, slot)
			if okI then quality = tonumber(q) end
		end
		if item and (quality == nil or quality >= 2) then
			local okS, guid = pcall(GetLootSourceInfo, slot)
			local npc = okS and npcOfGuid(guid)
			if npc and mine[npc] then QL.LearnDungeonLoot(npc, item) end
		end
	end
end)

-- the client sends item details later than asked: an open dungeon's loot is drawn again (at most every
-- 0.5 s), only when the item that came is one it shows. The dungeon list is never redrawn for it.
local lootRedrawDue = false
QL.Event("GET_ITEM_INFO_RECEIVED", function(_, item)
	if lootRedrawDue then return end
	local w = rawget(_G, "QuestLineageFrame")
	if not (w and w:IsShown() and QL.DB().page == "loot" and type(QL.DB().lootArea) == "number") then return end
	local data = w.lootView and w.lootView.lootData
	item = tonumber(item)
	if not (data and item) then return end
	local shown = false
	for _, e in ipairs(data.entries or {}) do
		for _, it in ipairs(e.items) do if it == item then shown = true; break end end
		if shown then break end
	end
	if not shown then return end
	lootRedrawDue = true
	local function go() lootRedrawDue = false; if QL.RenderWindow then pcall(QL.RenderWindow, false) end end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
end)

-- the creatures that count as a boss: its own and every creature of the dungeon with its name
local function bossNpcSet(area, entry)
	local set = {}
	if entry.npc then set[entry.npc] = true end
	local want = QL.BossKey(entry.name)
	for _, npc in ipairs(QL.index and QL.index.dungeonNpcs and QL.index.dungeonNpcs[area] or {}) do
		if want and QL.BossKey(QL.N(npc, "name")) == want then set[npc] = true end
	end
	return set
end

-- the quests of a dungeon that need this boss: its creature as a task, or an item it drops
function QL.BossQuests(area, entry, ctx)
	local out = {}
	if not entry or entry.other then return out end
	local npcs = bossNpcSet(area, entry)
	local drops = {}
	for _, b in ipairs((QL.DungeonLoot and QL.DungeonLoot(area) or {}).bosses or {}) do
		if b.name == entry.name then for _, item in ipairs(b.items) do drops[item] = true end end
	end
	for _, row in ipairs(QL.DungeonRelated and QL.DungeonRelated(area, ctx) or {}) do
		if row.mine ~= false then
			for _, t in ipairs(QL.QuestTasks(row.id)) do
				if (t.kind == "npc" and (npcs[t.id] or (t.npc and npcs[t.npc]))) or (t.kind == "item" and drops[t.id]) then
					out[#out + 1] = row
					break
				end
			end
		end
	end
	return out
end

-- /ql dungeon loot [area]: what the loot list is made of
function QL.DungeonLootDebug(area)
	area = tonumber(area) or QL.PlayerDungeon() or QL.DB().dungeonsArea
	if type(area) ~= "number" then QL.Chat(L("Open a dungeon on the Dungeons tab, or go into one.")); return end
	local clock = rawget(_G, "debugprofilestop")
	local t0 = type(clock) == "function" and clock() or nil
	local loot = QL.DungeonLoot(area)
	local ms = t0 and (clock() - t0) or nil
	local info = QL.DungeonInfo(area)
	QL.Chat(("loot of %s (%d): %d items · database items with drops: %d"):format(tostring(info and info.name), area, loot.total, QL.index and QL.index.dropItems or 0))
	for _, b in ipairs(loot.bosses) do
		QL.Chat(("  %s (creature %s): %d items"):format(b.name, tostring(b.npc), #b.items))
	end
	QL.Chat(("  other creatures: %d items"):format(#loot.others))
	QL.Chat(("  world drops (more than %d creatures drop them): %d items"):format(WORLD_DROP_MIN, #(loot.world or {})))
	if ms then QL.Chat(("  worked out in %.1f ms (cached after the first time)"):format(ms)) end
end

-- a point's boss name: the creature's, else the encounter's
function QL.DRouteBossName(area, p)
	if not p then return nil end
	if p[4] then
		local n = QL.N(p[4], "name")
		if type(n) == "string" then return n end
	end
	if p[5] then
		for _, e in ipairs(QL.DungeonEncounters(area)) do
			for _, id in ipairs(e.ids) do if id == p[5] then return e.name end end
		end
	end
	return nil
end

-- A boss died (ENCOUNTER_END with success, or a linked creature's death): the first point not yet passed
-- that holds it is reached, the route moves on past it. Returns the point's index or nil.
--   what = { encounter = id, npc = id, name = text }
function QL.DungeonBossKilled(area, what)
	local points = QL.DRoutePoints(area)
	local groups = {}
	for _, e in ipairs(QL.DungeonEncounters(area)) do
		for _, id in ipairs(e.ids) do groups[id] = e end
	end
	local killedGroup = what.encounter and groups[what.encounter]
	local name = what.name and what.name:lower()
	for j, p in ipairs(points) do
		local hit = false
		if p[5] and killedGroup and groups[p[5]] == killedGroup then hit = true end
		if p[4] and what.npc and p[4] == what.npc then hit = true end
		if not hit and name and (p[4] or p[5]) then
			local pn = QL.DRouteBossName(area, p)
			hit = pn ~= nil and pn:lower() == name
		end
		if hit then
			if QL.DRouteProgress(area) <= j then
				progress[area] = math.min(#points, j + 1)
				if j == #points then progress[area] = #points end
				changed(area)
			end
			return j
		end
	end
	return nil
end

function QL.DRouteRemove(area, i)
	local r, name = activeRoute(area)
	if not r.points[i] then return false end
	remember(area, r, name)
	table.remove(r.points, i)
	if progress[area] and progress[area] > i then progress[area] = progress[area] - 1 end
	changed(area)
	return true
end

function QL.DRouteClear(area)
	local r, name = activeRoute(area)
	if #r.points == 0 then return false end
	remember(area, r, name)
	r.points = {}
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteUndo(area)
	local list = undo[area]
	local last = list and table.remove(list)
	if not last then return false end
	local d = store(area, true)
	local r = d.routes[last.name]
	if not r then return false end
	r.points = last.points
	d.active = last.name
	changed(area)
	return true
end

-- the piece (between two points on this floor) nearest a spot: insert there (returns the index
-- of the piece's second point); nil without a piece on the floor
function QL.DRouteNearestPiece(points, floor, x, y)
	local best, bestD
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if a[1] == floor and b[1] == floor then
			local dx, dy = b[2] - a[2], b[3] - a[3]
			local len2 = dx * dx + dy * dy
			local t = len2 > 0 and math.max(0, math.min(1, ((x - a[2]) * dx + (y - a[3]) * dy) / len2)) or 0
			local px, py = a[2] + dx * t, a[3] + dy * t
			local d = (x - px) ^ 2 + (y - py) ^ 2
			if not bestD or d < bestD then best, bestD = i, d end
		end
	end
	return best
end

function QL.DRouteProgress(area)
	local n = #QL.DRoutePoints(area)
	local i = progress[area] or 1
	return math.max(1, math.min(i, math.max(1, n)))
end

function QL.DRouteStep(area, d)
	local n = #QL.DRoutePoints(area)
	if n == 0 then return 1 end
	progress[area] = math.max(1, math.min(n, QL.DRouteProgress(area) + (d or 1)))
	changed(area)
	return progress[area]
end

-- With a position: the next point is reached within REACH (then the one after it is next); a later
-- point already reached on the same floor (a skipped bit) moves it on too.
function QL.DRouteNext(area, floor, x, y)
	local points = QL.DRoutePoints(area)
	local i = QL.DRouteProgress(area)
	if #points == 0 or type(x) ~= "number" then return i end
	local before = i
	for j = #points, i, -1 do
		local p = points[j]
		if p[1] == floor and (p[2] - x) ^ 2 + (p[3] - y) ^ 2 <= REACH * REACH then
			i = math.min(#points, j + 1)
			break
		end
	end
	progress[area] = i
	if i ~= before then changed(area) end
	return i
end

-- Bosses learned from your kills ----------------------------------------------------------------------
-- No database has boss places inside dungeons, but the game says which boss died (ENCOUNTER_END) and
-- the locator says where you stand: the first measured place within LEARN_WAIT seconds after a kill
-- (you stand at the corpse to loot) becomes that boss's spot; without one, the last place measured
-- before the pull (ENCOUNTER_START). Kept account wide, averaged over kills that agree.
--   QuestLineageDB.dungeonBossSpots[area][encounterID] = { floor, x, y, n }
--   QL.DungeonBossSpots(area) -> that table     QL.LearnBossSpot(area, encounter, floor, x, y)
--   QL.DungeonBossesKilled(area) -> { [encounterID] = true } this entry
--   QL.DungeonLearnTick(area)   (the map window's refresh: takes the place after a kill)
local LEARN_WAIT = 45
local AGREE = 0.08 -- map units: a new kill farther than this from a spot known twice is not averaged in
local killed = {}       -- [area] = { [encounter] = true } since entering
local pendingKill       -- { area, encounter, t, before = { floor, x, y } }
local pullSpot = {}     -- [encounter] = { floor, x, y } at ENCOUNTER_START

local function nowTime() return GetTime and GetTime() or 0 end

function QL.DungeonBossSpots(area)
	local db = QL.DB()
	if type(db.dungeonBossSpots) ~= "table" then db.dungeonBossSpots = {} end
	local t = db.dungeonBossSpots[area]
	if type(t) ~= "table" then t = {}; db.dungeonBossSpots[area] = t end
	return t
end

function QL.LearnBossSpot(area, encounter, floor, x, y)
	if not (area and encounter and floor and x and y) then return false end
	local spots = QL.DungeonBossSpots(area)
	local s = spots[encounter]
	if s and s[1] == floor then
		local d = math.sqrt((s[2] - x) ^ 2 + (s[3] - y) ^ 2)
		if d > AGREE and (s[4] or 1) >= 2 then return false end
		local n = s[4] or 1
		s[2], s[3], s[4] = (s[2] * n + x) / (n + 1), (s[3] * n + y) / (n + 1), n + 1
	else
		spots[encounter] = { floor, x, y, 1 }
	end
	changed(area)
	return true
end

function QL.DungeonBossesKilled(area)
	killed[area] = killed[area] or {}
	return killed[area]
end

local function spotNow(area, allowHeld)
	if not QL.DungeonPlayerSpot then return nil end
	local floor, x, y, held = QL.DungeonPlayerSpot(area)
	if floor and (allowHeld or not held) then return { floor, x, y } end
	return nil
end

function QL.DungeonEncounterStart(area, encounter)
	if area and encounter then pullSpot[encounter] = spotNow(area, true) end
end

function QL.DungeonEncounterKilled(area, encounter)
	if not (area and encounter) then return end
	QL.DungeonBossesKilled(area)[encounter] = true
	pendingKill = { area = area, encounter = encounter, t = nowTime(), before = pullSpot[encounter] }
	QL.DungeonLearnTick(area)
	changed(area)
end

function QL.DungeonLearnTick(area)
	local p = pendingKill
	if not p or p.area ~= area then return end
	local s = spotNow(area, false)
	if s then
		pendingKill = nil
		QL.LearnBossSpot(area, p.encounter, s[1], s[2], s[3])
	elseif nowTime() - p.t > LEARN_WAIT then
		pendingKill = nil
		if p.before then QL.LearnBossSpot(area, p.encounter, p.before[1], p.before[2], p.before[3]) end
	end
end

function QL.ResetDungeonRouteSession()
	undo, progress, killed, pendingKill, pullSpot = {}, {}, {}, nil, {}
end

-- The dungeon you are in (inside an instance only): the instance's name, else the map's area.
function QL.PlayerDungeon()
	local okI, inside = pcall(IsInInstance or function() return false end)
	if not (okI and (inside == true or inside == 1)) then return nil end
	local okN, name, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo or function() return nil end)
	-- the instance's id first (the game's tables know which dungeon it is), then its name
	local byId = okN and QL.DungeonOfInstance and QL.DungeonOfInstance(instanceID)
	if byId then return byId end
	if okN and type(name) == "string" then
		local low = name:lower()
		for _, d in ipairs(QL.DungeonList and QL.DungeonList() or {}) do
			if d.name:lower() == low then return d.area end
		end
	end
	local map = QL.PlayerPosition and QL.PlayerPosition()
	local area = map and QL.AreaForMap and QL.AreaForMap(map)
	return area and QL.DungeonAreaOf and QL.DungeonAreaOf(area) or nil
end

-- Drawing on a ZoneMap ------------------------------------------------------------------------------

local function parts(map)
	if map.droute then return map.droute end
	local dr = { lines = {}, dots = {}, arrows = {}, badges = {}, marks = {}, bossPins = {} }
	dr.layer = CreateFrame("Frame", nil, map.pinLayer)
	-- on the canvas (ZoneMap.lua): it is the box's size, or larger and moved while zoomed
	dr.layer:SetAllPoints(map.canvas or map.pinLayer)
	dr.layer:SetFrameLevel(map.pinLayer:GetFrameLevel() + 2)
	map.droute = dr
	return dr
end

local function lineOf(dr, n)
	local l = dr.lines[n]
	if not l then
		if not dr.layer.CreateLine then return nil end
		l = dr.layer:CreateLine(nil, "ARTWORK")
		dr.lines[n] = l
	end
	l:Show()
	return l
end

local function texOf(dr, kind, n)
	local pool = kind == "arrow" and dr.arrows or dr.dots
	local t = pool[n]
	if not t then
		t = dr.layer:CreateTexture(nil, "ARTWORK")
		t:SetTexture(MEDIA .. (kind == "arrow" and "arrow" or "disc"))
		pool[n] = t
	end
	t:Show()
	return t
end

-- the cursor on the map box, 0-1 (nil off the box)
function QL.DungeonMapCursor(map)
	if not (GetCursorPosition and map.box and map.w and map.w > 0) then return nil end
	local cx, cy = GetCursorPosition()
	local s = map.box:GetEffectiveScale() or 1
	local left, top = map.box:GetLeft(), map.box:GetTop()
	if not (cx and left and top) then return nil end
	local panX = map.dungeonView and map.dungeonView.panX or 0
	local panY = map.dungeonView and map.dungeonView.panY or 0
	local bx, by = cx / s - left, top - cy / s
	if bx < 0 or bx > map.w or by < 0 or by > map.h then return nil end
	local x, y = (bx + panX) / (map.cw or map.w), (by + panY) / (map.ch or map.h)
	if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return x, y
end

local function badgeOf(map, dr, n)
	local b = dr.badges[n]
	if b then return b end
	local T, C = QL.Theme, QL.Theme.C
	b = CreateFrame("Button", nil, dr.layer)
	b:SetSize(20, 20)
	b:SetFrameLevel(dr.layer:GetFrameLevel() + 4)
	b.halo = b:CreateTexture(nil, "BACKGROUND")
	b.halo:SetTexture(MEDIA .. "disc")
	b.halo:SetPoint("CENTER")
	b.halo:SetSize(34, 34)
	b.disc = b:CreateTexture(nil, "ARTWORK")
	b.disc:SetTexture(MEDIA .. "disc")
	b.disc:SetAllPoints(b)
	b.ring = b:CreateTexture(nil, "OVERLAY")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetAllPoints(b)
	b.ring:SetVertexColor(1, 1, 1, 0.9)
	b.text = T.Text(b, 10, C.text, "OVERLAY", true)
	b.text:SetPoint("CENTER", 0, 0)
	b.text:SetJustifyH("CENTER")
	-- a boss's look: its frozen 3D face in a framed square, the number in a corner chip, its name
	-- under it (the skull where the client gives no model)
	b.face = CreateFrame("Frame", nil, b)
	b.face:SetAllPoints(b)
	b.face.bg = T.Fill(b.face, C.canvas)
	b.face.skull = b.face:CreateTexture(nil, "ARTWORK")
	b.face.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	b.face.skull:SetPoint("CENTER")
	b.face.skull:SetSize(26, 26)
	b.face.model = QL.NewCreatureModel and QL.NewCreatureModel(b.face)
	if b.face.model then
		b.face.model:SetPoint("TOPLEFT", 2, -2)
		b.face.model:SetPoint("BOTTOMRIGHT", -2, 2)
	end
	b.face.edge = CreateFrame("Frame", nil, b.face)
	b.face.edge:SetAllPoints(b.face)
	b.face.edge:SetFrameLevel(b.face:GetFrameLevel() + 3)
	b.face.lines = {}
	for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do b.face.lines[i] = T.Line(b.face.edge, C.accent, side, 2) end
	b.chip = CreateFrame("Frame", nil, b)
	b.chip:SetSize(18, 18)
	b.chip:SetPoint("TOPLEFT", b, "TOPLEFT", -7, 7)
	b.chip:SetFrameLevel(b:GetFrameLevel() + 8)
	b.chip.disc = b.chip:CreateTexture(nil, "ARTWORK")
	b.chip.disc:SetTexture(MEDIA .. "disc")
	b.chip.disc:SetAllPoints(b.chip)
	b.chip.text = T.Text(b.chip, 10, C.text, "OVERLAY", true)
	b.chip.text:SetPoint("CENTER", 0, 0)
	b.chip.text:SetJustifyH("CENTER")
	b.name = T.Text(b, 11, C.text, "OVERLAY", true)
	b.name:SetPoint("TOP", b, "BOTTOM", 0, -3)
	b.name:SetJustifyH("CENTER")
	if b.name.SetShadowColor then b.name:SetShadowColor(0, 0, 0, 1); b.name:SetShadowOffset(1, -1) end
	if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnClick", function(self, button)
		local view = map.dungeonView
		if not view then return end
		if button == "RightButton" then
			if view.edit then QL.DRouteRemove(view.area, self.index) end
			return
		end
		if self.justDragged then self.justDragged = nil; return end
		-- while editing: who is here (a boss on this point); else it becomes the next point
		if view.edit then
			QL.ShowBossPicker(self, view.area, self.index)
			return
		end
		local cur = QL.DRouteProgress(view.area)
		QL.DRouteStep(view.area, self.index - cur)
	end)
	b:SetScript("OnDragStart", function(self)
		if map.dungeonView and map.dungeonView.edit then self.dragging = true end
	end)
	b:SetScript("OnDragStop", function(self)
		if not self.dragging then return end
		self.dragging = nil
		self.justDragged = true
		local view = map.dungeonView
		local x, y = QL.DungeonMapCursor(map)
		if view and x then QL.DRouteMove(view.area, self.index, view.floor, x, y) end
	end)
	b:SetScript("OnUpdate", function(self)
		if not self.dragging then return end
		local x, y = QL.DungeonMapCursor(map)
		if x then
			self:ClearAllPoints()
			self:SetPoint("CENTER", dr.layer, "TOPLEFT", x * (map.cw or map.w), -y * (map.ch or map.h))
		end
	end)
	b:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		if self.bossName then
			if self.npc and tip.SetPortrait then pcall(tip.SetPortrait, tip, self.npc) end
			tip:AddLine(self.bossName, 1, 1, 1)
			local lv = self.npc and tonumber(QL.N(self.npc, "maxLevel"))
			tip:AddLine(L("Point %d"):format(self.index) .. (lv and ("  ·  " .. L("Lv %d"):format(lv)) or ""), 0.8, 0.8, 0.8)
		else
			tip:AddLine(L("Point %d"):format(self.index), 1, 1, 1)
		end
		local view = map.dungeonView
		if view and view.edit then
			tip:AddLine(L("Click: choose who is here. Drag: move it. Right-click: remove it."), 0.7, 0.7, 0.7, true)
		else
			tip:AddLine(L("Click: make it the next point."), 0.7, 0.7, 0.7, true)
		end
		tip:Show()
	end)
	b:SetScript("OnLeave", function() QL.Tip():Hide() end)
	dr.badges[n] = b
	return b
end

-- a click on the map while editing: add a point (Shift: into the nearest piece)
function QL.DungeonMapClick(map, x, y, button, shift)
	local view = map.dungeonView
	if not (view and view.edit and x and y) then return false end
	if button == "RightButton" then return false end
	local at
	if shift then at = QL.DRouteNearestPiece(QL.DRoutePoints(view.area), view.floor, x, y) end
	QL.DRouteAdd(view.area, view.floor, x, y, at)
	return true
end

-- a click on the map (not a drag: ZoneMap.lua's Map:EnableZoom tells them apart)
local function hookClicks(map)
	if map.dungeonClicks or not map.box then return end
	map.dungeonClicks = true
	map.onMapClick = function(button)
		local x, y = QL.DungeonMapCursor(map)
		QL.DungeonMapClick(map, x, y, button, IsShiftKeyDown and IsShiftKeyDown())
	end
end

function QL.HideDungeonRoute(map)
	local dr = map.droute
	if not dr then return end
	for _, l in ipairs(dr.lines) do l:Hide() end
	for _, t in ipairs(dr.dots) do t:Hide() end
	for _, t in ipairs(dr.arrows) do t:Hide() end
	for _, b in ipairs(dr.badges) do b:Hide() end
	for _, m in ipairs(dr.marks) do m:Hide() end
	for _, p in ipairs(dr.bossPins) do p:Hide() end
	dr.layer:Hide()
end

local function markOf(dr, n)
	local m = dr.marks[n]
	if not m then
		local T, C = QL.Theme, QL.Theme.C
		m = CreateFrame("Frame", nil, dr.layer)
		m:SetSize(70, 18)
		m.bg = T.Fill(m, { C.card[1], C.card[2], C.card[3], 0.9 })
		T.Border(m, C.accent)
		m.text = T.Text(m, 10, C.text, nil, true)
		m.text:SetPoint("CENTER")
		m.text:SetJustifyH("CENTER")
		dr.marks[n] = m
	end
	m:Show()
	return m
end

function QL.DrawDungeonRoute(map, view)
	if not (map and view and map.w) then return end
	if not map.compact then hookClicks(map) end
	local dr = parts(map)
	dr.layer:Show()
	local points = QL.DRoutePoints(view.area)
	local nextIndex = QL.DRouteProgress(view.area)
	local w, h = map.cw or map.w, map.ch or map.h
	local style, width = "glow", 1
	if QL.RouteLineLook then style, width = QL.RouteLineLook() end
	local nl, nd, na, nb, nm = 0, 0, 0, 0, 0
	local T, C = QL.Theme, QL.Theme.C
	for i, p in ipairs(points) do
		local prev = points[i - 1]
		-- the line from the point before (both on this floor); a line already passed is faded
		if prev and prev[1] == view.floor and p[1] == view.floor then
			local c, fade = C.accent, 1
			if QL.RouteLineColor then c, fade = QL.RouteLineColor(i < nextIndex and 3 or (i == nextIndex and 1 or 2)) end
			fade = fade or 1
			if i < nextIndex then fade = fade * 0.45 end
			for _, piece in ipairs(QL.RouteStrokePieces(prev[2] * w, -prev[3] * h, p[2] * w, -p[3] * h, style, width * 0.8, 0)) do
				if piece.kind == "line" then
					nl = nl + 1
					local l = lineOf(dr, nl)
					if l then
						l:SetThickness(piece.thick)
						l:SetColorTexture(c[1], c[2], c[3], piece.alpha * fade)
						l:SetStartPoint("TOPLEFT", dr.layer, piece.x1, piece.y1)
						l:SetEndPoint("TOPLEFT", dr.layer, piece.x2, piece.y2)
					end
				else
					local t
					if piece.kind == "dot" then nd = nd + 1; t = texOf(dr, "dot", nd)
					else na = na + 1; t = texOf(dr, "arrow", na); if QL.RoutePieceTexture then QL.RoutePieceTexture(t, piece) end end
					t:SetSize(piece.size, piece.size)
					t:SetVertexColor(c[1], c[2], c[3], piece.alpha * fade)
					t:ClearAllPoints()
					t:SetPoint("CENTER", dr.layer, "TOPLEFT", piece.x, piece.y)
				end
			end
		end
		if p[1] == view.floor then
			nb = nb + 1
			local b = badgeOf(map, dr, nb)
			b.index = i
			local c = i == nextIndex and C.accent or (i < nextIndex and T.STATUS.done or C.accent2)
			local boss = tonumber(p[4])
			b.npc = boss
			if boss or p[5] then
				-- a boss: its face, larger, with its name; passed ones dimmed
				local size = map.compact and 40 or 46
				b:SetSize(size, size)
				b.disc:Hide(); b.ring:Hide(); b.text:Hide()
				b.face:Show()
				local face = boss and b.face.model and QL.SetCreatureModel and QL.SetCreatureModel(b.face.model, boss, 1.05, true)
				if not face and b.face.model then b.face.model:Hide(); b.face.model.npcId = nil end
				b.face.skull:SetShown(not face)
				for _, ln in ipairs(b.face.lines) do T.Color(ln, { c[1], c[2], c[3], 1 }) end
				b.face:SetAlpha(i < nextIndex and 0.55 or 1)
				b.chip:Show()
				b.chip.disc:SetVertexColor(c[1], c[2], c[3], 1)
				b.chip.text:SetText(tostring(i))
				b.bossName = QL.DRouteBossName(view.area, p) or ("#" .. tostring(boss or p[5]))
				b.name:SetText(b.bossName)
				b.name:Show()
				b.halo:SetSize(size + 26, size + 26)
			else
				b:SetSize(20, 20)
				b.face:Hide(); b.chip:Hide(); b.name:Hide()
				b.disc:Show(); b.ring:Show(); b.text:Show()
				b.text:SetText(tostring(i))
				b.disc:SetVertexColor(c[1], c[2], c[3], i < nextIndex and 0.6 or 1)
				b.bossName = nil
				b.halo:SetSize(34, 34)
			end
			b.halo:SetVertexColor(c[1], c[2], c[3], 0.35)
			b.halo:SetShown(i == nextIndex)
			b:ClearAllPoints()
			b:SetPoint("CENTER", dr.layer, "TOPLEFT", p[2] * w, -p[3] * h)
			b:Show()
			-- the route goes on (or comes in) on another floor
			local nxt = points[i + 1]
			if nxt and nxt[1] ~= view.floor then
				nm = nm + 1
				local m = markOf(dr, nm)
				m.text:SetText("→ " .. L("Floor %d"):format(nxt[1]))
				m:ClearAllPoints()
				m:SetPoint("TOP", b, "BOTTOM", 0, -2)
			end
			if prev and prev[1] ~= view.floor then
				nm = nm + 1
				local m = markOf(dr, nm)
				m.text:SetText(L("Floor %d"):format(prev[1]) .. " →")
				m:ClearAllPoints()
				m:SetPoint("BOTTOM", b, "TOP", 0, 2)
			end
		end
	end
	for i = nl + 1, #dr.lines do dr.lines[i]:Hide() end
	for i = nd + 1, #dr.dots do dr.dots[i]:Hide() end
	for i = na + 1, #dr.arrows do dr.arrows[i]:Hide() end
	for i = nb + 1, #dr.badges do dr.badges[i]:Hide() end
	for i = nm + 1, #dr.marks do dr.marks[i]:Hide() end
	local bosses = 0
	for k = 1, nb do if dr.badges[k].bossName then bosses = bosses + 1 end end
	-- the bosses learned from your kills, on this floor, unless a route point already holds them
	local onRoute = {}
	for _, p in ipairs(points) do if p[5] then onRoute[p[5]] = true end end
	local spots = QL.DungeonBossSpots(view.area)
	local dead = QL.DungeonBossesKilled(view.area)
	local np = 0
	for _, e in ipairs(QL.DungeonEncounters(view.area)) do
		local s
		for _, id in ipairs(e.ids) do s = s or spots[id] end
		local held = false
		for _, id in ipairs(e.ids) do if onRoute[id] then held = true end end
		if s and s[1] == view.floor and not held then
			np = np + 1
			local pin = QL.DungeonBossPin(map, dr, np)
			local isDead = false
			for _, id in ipairs(e.ids) do if dead[id] then isDead = true end end
			pin.encounter, pin.npc, pin.bossName, pin.learned, pin.dead = e.id, e.npc, e.name, s[4] or 1, isDead
			local face = e.npc and pin.model and QL.SetCreatureModel and QL.SetCreatureModel(pin.model, e.npc, 1.05, true)
			if not face and pin.model then pin.model:Hide(); pin.model.npcId = nil end
			pin.skull:SetShown(not face)
			pin.name:SetText(e.name)
			pin.check:SetShown(isDead)
			pin.body:SetAlpha(isDead and 0.45 or 1)
			pin:ClearAllPoints()
			pin:SetPoint("CENTER", dr.layer, "TOPLEFT", s[2] * w, -s[3] * h)
			pin:Show()
		end
	end
	for i = np + 1, #dr.bossPins do dr.bossPins[i]:Hide() end
	map.dungeonDrawn = { badges = nb, lines = nl, marks = nm, next = nextIndex, total = #points, bosses = bosses, learned = np }
end

-- A boss learned from your kills: its face (the skull without a creature), its name, a tick once
-- killed this entry. While editing, a click puts a route point there with that boss.
function QL.DungeonBossPin(map, dr, n)
	local pin = dr.bossPins[n]
	if pin then return pin end
	local T, C = QL.Theme, QL.Theme.C
	local size = map.compact and 32 or 38
	pin = CreateFrame("Button", nil, dr.layer)
	pin:SetSize(size, size)
	pin:SetFrameLevel(dr.layer:GetFrameLevel() + 3)
	pin.body = CreateFrame("Frame", nil, pin)
	pin.body:SetAllPoints(pin)
	pin.bg = T.Fill(pin.body, C.canvas)
	pin.skull = pin.body:CreateTexture(nil, "ARTWORK")
	pin.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	pin.skull:SetPoint("CENTER")
	pin.skull:SetSize(size - 12, size - 12)
	pin.model = QL.NewCreatureModel and QL.NewCreatureModel(pin.body)
	if pin.model then pin.model:SetPoint("TOPLEFT", 2, -2); pin.model:SetPoint("BOTTOMRIGHT", -2, 2) end
	local edge = CreateFrame("Frame", nil, pin.body)
	edge:SetAllPoints(pin.body)
	edge:SetFrameLevel(pin.body:GetFrameLevel() + 3)
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do T.Line(edge, { 0.86, 0.27, 0.27, 1 }, side, 2) end
	pin.check = pin:CreateTexture(nil, "OVERLAY")
	pin.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	pin.check:SetSize(20, 20)
	pin.check:SetPoint("BOTTOMRIGHT", 6, -6)
	pin.check:Hide()
	pin.name = T.Text(pin, 10, C.text, "OVERLAY", true)
	pin.name:SetPoint("TOP", pin, "BOTTOM", 0, -2)
	pin.name:SetJustifyH("CENTER")
	if pin.name.SetShadowColor then pin.name:SetShadowColor(0, 0, 0, 1); pin.name:SetShadowOffset(1, -1) end
	pin:SetScript("OnClick", function(self)
		local view = map.dungeonView
		if not (view and view.edit) then return end
		local spot = QL.DungeonBossSpots(view.area)[self.encounter]
		if not spot then return end
		local at = QL.DRouteAdd(view.area, spot[1], spot[2], spot[3])
		if at then QL.DRouteSetBoss(view.area, at, self.npc, self.encounter) end
	end)
	pin:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		if self.npc and tip.SetPortrait then pcall(tip.SetPortrait, tip, self.npc) end
		tip:AddLine(self.bossName or "?", 1, 1, 1)
		tip:AddLine(self.dead and L("Killed this time") or L("Still up"), 0.8, 0.8, 0.8)
		tip:AddLine(L("Place learned from your kills (%d)"):format(self.learned or 1), 0.6, 0.65, 0.7, true)
		local view = map.dungeonView
		if view and view.edit then tip:AddLine(L("Click: put a route point here with this boss."), 0.7, 0.7, 0.7, true) end
		tip:Show()
	end)
	pin:SetScript("OnLeave", function() QL.Tip():Hide() end)
	dr.bossPins[n] = pin
	return pin
end

-- Who is here: a list of the dungeon's creatures (likely bosses first) beside a point; a pick
-- links it to the point (its face then shows on the map), "No boss" unlinks it.
local picker

local function buildPicker()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageBossPicker", UIParent)
	f:SetSize(250, 330)
	f:SetFrameStrata("DIALOG")
	f:EnableMouse(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	T.Fill(f, C.bg)
	T.Border(f, C.accent)
	f.title = T.Text(f, 12, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", 12, -10)
	f.sub = T.Text(f, 10, C.muted)
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
	f.sub:SetPoint("RIGHT", f, "RIGHT", -30, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -4, -4)
	f.list = T.Scroll(f)
	f.list:SetPoint("TOPLEFT", 4, -46)
	f.list:SetPoint("BOTTOMRIGHT", -4, 6)
	f.rows = {}
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageBossPicker") end
	f:Hide()
	return f
end

local function pickerRow(f, i)
	local r = f.rows[i]
	if r then return r end
	local T, C = QL.Theme, QL.Theme.C
	r = CreateFrame("Button", nil, f.list.child)
	r:SetHeight(26)
	r:SetPoint("TOPLEFT", f.list.child, "TOPLEFT", 0, -(i - 1) * 26)
	r:SetPoint("RIGHT", f.list, "RIGHT", 0, 0)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.title = T.Text(r, 11, C.text, nil, true)
	r.title:SetPoint("LEFT", 10, 0)
	r.title:SetPoint("RIGHT", r, "RIGHT", -70, 0)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		if self.npc or self.encounter then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			if self.npc and tip.SetPortrait then pcall(tip.SetPortrait, tip, self.npc) end
			tip:AddLine(self.title:GetText() or "", 1, 1, 1)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	r:SetScript("OnClick", function(self)
		QL.DRouteSetBoss(f.area, f.index, self.npc, self.encounter)
		f:Hide()
	end)
	f.rows[i] = r
	return r
end

function QL.ShowBossPicker(anchor, area, index)
	if not picker then
		local ok, f = pcall(buildPicker)
		if not ok then QL.Debug("boss picker: " .. tostring(f)); return end
		picker = f
		QL.bossPicker = f
	end
	local f = picker
	local T, C = QL.Theme, QL.Theme.C
	f.area, f.index = area, index
	f.title:SetText(L("Who is here? Point %d"):format(index))
	local list = QL.DungeonCreatures(area)
	local bosses = QL.DungeonEncounters(area)
	f.sub:SetText(#bosses > 0 and L("The game's bosses first, in its order; then the other creatures.")
		or (#list > 0 and L("Likely bosses first (elites, then by level).") or L("The database knows no creatures in this dungeon.")))
	local n = 1
	local none = pickerRow(f, 1)
	none.npc, none.encounter = nil, nil
	none.title:SetText(L("No boss"))
	none.title:SetTextColor(unpack(C.muted))
	none.sub:SetText("")
	none:Show()
	-- the game's bosses (their kills move the route on), then every creature living there
	local taken = {}
	for _, e in ipairs(bosses) do
		n = n + 1
		local r = pickerRow(f, n)
		r.npc, r.encounter = e.npc, e.id
		r.title:SetText(e.name)
		r.title:SetTextColor(unpack(C.text))
		r.sub:SetText(QL.Theme.Hex(C.accent) .. L("Boss") .. "|r")
		r:Show()
		taken[e.name:lower()] = true
	end
	for _, c in ipairs(list) do
		if not taken[c.name:lower()] then
		n = n + 1
		local r = pickerRow(f, n)
		r.npc, r.encounter = c.npc, nil
		r.title:SetText(c.name)
		r.title:SetTextColor(unpack(c.elite and C.text or C.muted))
		local parts = {}
		if c.level then parts[#parts + 1] = L("Lv %d"):format(c.level) end
		if c.rank == 3 then parts[#parts + 1] = L("Boss") elseif c.elite then parts[#parts + 1] = L("Elite") end
		r.sub:SetText(table.concat(parts, " · "))
		r:Show()
		end
	end
	for i = n + 1, #f.rows do f.rows[i]:Hide() end
	f.list:SetContentHeight(n * 26 + 4)
	f:ClearAllPoints()
	f:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
	f:Show()
end

-- The route bar under the Dungeons tab's map ------------------------------------------------------

local function confirm(title, text, fn)
	if QL.Theme.Confirm then QL.Theme.Confirm(title, text, L("Yes"), fn) else fn() end
end

function QL.DungeonRouteBar(map)
	if map.routeBar then return map.routeBar end
	local T, C = QL.Theme, QL.Theme.C
	local bar = CreateFrame("Frame", nil, map.footFrame)
	bar:SetPoint("TOPLEFT", 12, -5)
	bar:SetPoint("TOPRIGHT", -12, -5)
	bar:SetHeight(26)
	local function area() return map.dungeonView and map.dungeonView.area end
	local function redraw() if QL.RenderWindow then QL.RenderWindow(false) end end
	local x = 0
	local function button(w, key, fn, tipKey)
		local b = T.Button(bar, w, 24)
		b:SetPoint("LEFT", x, 0)
		x = x + w + 4
		b.key, b.tipKey = key, tipKey
		b:SetScript("OnClick", function() if area() then fn(area()) end end)
		if tipKey then
			local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
			b:SetScript("OnEnter", function(self)
				if enter then enter(self) end
				local tip = QL.Tip()
				tip:SetOwner(self, "ANCHOR_TOP")
				tip:AddLine(L(self.key), 1, 1, 1)
				tip:AddLine(L(self.tipKey), 0.7, 0.7, 0.7, true)
				tip:Show()
			end)
			b:SetScript("OnLeave", function(self) if leave then leave(self) end; QL.Tip():Hide() end)
		end
		return b
	end
	local function cycle(a, d)
		local names = QL.DRoutes(a)
		if #names < 2 then return end
		local cur = QL.DRouteActive(a)
		local i = 1
		for n, name in ipairs(names) do if name == cur then i = n end end
		QL.DRouteSelect(a, names[(i - 1 + d) % #names + 1])
	end
	bar.prev = button(20, "‹", function(a) cycle(a, -1) end)
	bar.name = T.Text(bar, 11, C.text, nil, true)
	bar.name:SetPoint("LEFT", x, 0)
	bar.name:SetWidth(92)
	bar.name:SetJustifyH("CENTER")
	x = x + 96
	bar.next = button(20, "›", function(a) cycle(a, 1) end)
	bar.new = button(44, "New", function(a) QL.DRouteNew(a) end, "A new, empty route for this dungeon; the one shown now is kept.")
	bar.edit = button(64, "Edit", function()
		map.dungeonView.edit = not map.dungeonView.edit
		redraw()
	end, "Click on the map to add a point, Shift-click to put one between two, drag a point to move it, right-click to remove it.")
	if QL.NewDot then QL.NewDot(bar.edit, "dungeonEdit") end
	bar.undo = button(48, "Undo", function(a) QL.DRouteUndo(a) end, "Takes back the last change.")
	bar.clear = button(54, "Clear", function(a)
		confirm(L("CLEAR ROUTE"), L("Remove every point of this route?"), function() QL.DRouteClear(a) end)
	end, "Removes every point (Undo brings them back).")
	bar.delete = button(44, "Delete", function(a)
		local name = QL.DRouteActive(a)
		if not name then return end
		confirm(L("DELETE ROUTE"), L("Delete the route \"%s\"?"):format(name), function() QL.DRouteDelete(a, name) end)
	end, "Deletes this route for good.")
	map.routeBar = bar
	return bar
end

function QL.RefreshDungeonRouteBar(map)
	local bar = QL.DungeonRouteBar(map)
	local view = map.dungeonView
	local a = view and view.area
	bar:Show()
	local names = a and QL.DRoutes(a) or {}
	local name = a and QL.DRouteActive(a)
	local n = a and #QL.DRoutePoints(a) or 0
	bar.name:SetText(name and (name .. " (" .. n .. ")") or L("No route yet"))
	bar.prev:SetAlpha(#names > 1 and 1 or 0.35)
	bar.next:SetAlpha(#names > 1 and 1 or 0.35)
	for _, b in ipairs({ bar.prev, bar.next, bar.new, bar.edit, bar.undo, bar.clear, bar.delete }) do
		b:SetLabel(L(b.key))
	end
	bar.edit:SetActive(view and view.edit or false)
	bar.undo:SetAlpha(undo[a] and #undo[a] > 0 and 1 or 0.35)
	bar.clear:SetAlpha(n > 0 and 1 or 0.35)
	bar.delete:SetAlpha(name and 1 or 0.35)
end

-- The map window while you play ---------------------------------------------------------------------

local win

local function savePoint(f)
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then
		QL.DB().dungeonMapPoint = { left, top, f:GetWidth(), f:GetHeight() }
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
end

-- Bigger: most of the screen's height (up to 1600 x 1100), kept on screen; again: the size before.
function QL.ToggleDungeonMapSize()
	local f = win
	if not f then return end
	local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 1600
	local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 1000
	if f.bigFrom then
		f:SetSize(f.bigFrom[1], f.bigFrom[2])
		f.bigFrom = nil
	else
		f.bigFrom = { f:GetWidth(), f:GetHeight() }
		local h = math.min(1100, math.floor(sh * 0.8))
		local w = math.min(1600, math.floor(sw * 0.8), math.floor(h * 1.4))
		f:SetSize(w, h)
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	savePoint(f)
	f.drawnKey = nil
	QL.RefreshDungeonMapWindow()
end

local function hasPosition()
	local map, x = QL.PlayerPosition and QL.PlayerPosition()
	return map ~= nil and x ~= nil
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageDungeonMap", UIParent)
	local pt = QL.DB().dungeonMapPoint
	local w = type(pt) == "table" and tonumber(pt[3]) or 520
	local h = type(pt) == "table" and tonumber(pt[4]) or 400
	f:SetSize(math.max(400, math.min(1600, w)), math.max(300, math.min(1100, h)))
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40)
	end
	-- above the current quest window (MEDIUM): on the same strata their frame levels interleaved and
	-- the map's parts showed through it; a click brings it to the front among HIGH windows
	f:SetFrameStrata("HIGH")
	if f.SetToplevel then f:SetToplevel(true) end
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetResizable then f:SetResizable(true) end
	if f.SetResizeBounds then pcall(f.SetResizeBounds, f, 400, 300, 1600, 1100)
	elseif f.SetMinResize then pcall(f.SetMinResize, f, 400, 300); pcall(f.SetMaxResize, f, 1600, 1100) end
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint(self) end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	f.kicker = T.Text(f, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 14, -10)
	f.title = T.Text(f, 15, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", 14, -24)
	f.title:SetPoint("RIGHT", f, "RIGHT", -116, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -6)
	-- bigger / smaller in one click (the grip in the corner sizes it freely)
	f.sizeBtn = T.Button(f, 70, 22)
	f.sizeBtn:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
	f.sizeBtn:SetScript("OnClick", function() QL.ToggleDungeonMapSize() end)
	f.mapBox = CreateFrame("Frame", nil, f)
	f.mapBox:SetPoint("TOPLEFT", 10, -48)
	f.mapBox:SetPoint("BOTTOMRIGHT", -10, 46)
	local ok, m = pcall(QL.ZoneMap.New, f.mapBox, { compact = true })
	if ok then f.map = m end
	-- under the map: floors, the next point (‹ ›), what is known
	f.floorButtons = {}
	f.back = T.Button(f, 26, 24)
	f.back:SetPoint("BOTTOMRIGHT", -44, 12)
	f.back:SetScript("OnClick", function() if f.area then QL.DRouteStep(f.area, -1) end end)
	f.fwd = T.Button(f, 26, 24)
	f.fwd:SetPoint("BOTTOMRIGHT", -12, 12)
	f.fwd:SetScript("OnClick", function() if f.area then QL.DRouteStep(f.area, 1) end end)
	f.back:SetLabel("‹"); f.fwd:SetLabel("›")
	f.step = T.Text(f, 11, C.text, nil, true)
	f.step:SetPoint("RIGHT", f.back, "LEFT", -8, 0)
	f.note = T.Text(f, 10, C.dim)
	f.note:SetPoint("BOTTOMLEFT", 14, 6)
	f.note:SetPoint("RIGHT", f.step, "LEFT", -10, 0)
	f.note:SetJustifyH("LEFT")
	-- resize grip
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -1, 1)
	grip.tex = grip:CreateTexture(nil, "OVERLAY")
	grip.tex:SetTexture(T.WHITE)
	grip.tex:SetAllPoints(grip)
	T.Color(grip.tex, { C.accent[1], C.accent[2], C.accent[3], 0.35 })
	grip:SetScript("OnMouseDown", function() if f.StartSizing then f:StartSizing("BOTTOMRIGHT") end end)
	grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); savePoint(f); QL.RefreshDungeonMapWindow() end)
	-- the player's floor and the next point, a few times a second
	f.clock = 0
	f:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		if self.clock < 0.2 then return end
		self.clock = 0
		QL.RefreshDungeonMapWindow(true)
	end)
	if QL.Theme.RewriteOnFirstShow then QL.Theme.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageDungeonMap") end
	f:Hide()
	return f
end

local function floorButton(f, i)
	local b = f.floorButtons[i]
	if b then return b end
	b = QL.Theme.Button(f, 58, 24)
	b:SetScript("OnClick", function(self)
		f.view.floor = self.floor
		f.view.picked = true
		QL.RefreshDungeonMapWindow()
	end)
	f.floorButtons[i] = b
	return b
end

-- live: the floor follows the player's map (unless a floor was picked by hand), the next point
-- moves on with a position; the map is redrawn only when something changed
function QL.RefreshDungeonMapWindow(tick)
	local f = win
	if not (f and f:IsShown() and f.area and f.map) then return end
	local area = f.area
	-- where you are: the game's position or the locator's (QL.DungeonPlayerSpot), else the game's map
	local spotFloor, sx, sy, held
	if QL.DungeonPlayerSpot then spotFloor, sx, sy, held = QL.DungeonPlayerSpot(area, f.view.floor) end
	local pmap = QL.PlayerPosition and QL.PlayerPosition()
	local here = spotFloor or (QL.DungeonFloorOf and QL.DungeonFloorOf(area, pmap))
	if here and (not f.view.picked or f.view.lastHere ~= here) then
		f.view.floor, f.view.picked = here, nil
	end
	f.view.lastHere = here
	if spotFloor and not held then QL.DRouteNext(area, spotFloor, sx, sy) end
	QL.DungeonLearnTick(area)
	local key = table.concat({ tostring(f.view.floor), tostring(QL.DRouteProgress(area)), tostring(#QL.DRoutePoints(area)),
		tostring(QL.DRouteActive(area)), tostring(f.mapBox:GetWidth()), tostring(f.mapBox:GetHeight()),
		tostring(spotFloor ~= nil), tostring(held) }, ":")
	if tick and key == f.drawnKey then
		pcall(f.map.PlacePlayer, f.map)
		return
	end
	f.drawnKey = key
	f.map:ShowDungeon(f.view, false)
	local floors = QL.DungeonFloors(area)
	local info = QL.DungeonInfo(area)
	local name = QL.DRouteActive(area)
	local n = #QL.DRoutePoints(area)
	f.kicker:SetText(L("DUNGEON MAP") .. (#floors > 1 and ("  ·  " .. L("Floor %d of %d"):format(f.view.floor, #floors)) or ""))
	f.title:SetText((info and info.name or "?") .. (name and ("  ·  " .. name) or ""))
	f.step:SetText(n > 0 and L("Point %d/%d"):format(QL.DRouteProgress(area), n) or "")
	f.sizeBtn:SetLabel(f.bigFrom and L("Smaller") or L("Bigger"))
	f.back:SetShown(n > 0); f.fwd:SetShown(n > 0)
	if n == 0 then
		f.note:SetText(L("No route for this dungeon yet: draw one on the Dungeons tab's map."))
	elseif QL.PlayerDungeon() ~= area then
		f.note:SetText(L("You are not in this dungeon now: move the next point on with ‹ ›."))
	elseif spotFloor and held then
		f.note:SetText(L("Your last measured place (faint): stand still a moment to measure again. Bosses killed move the route on."))
	elseif spotFloor then
		f.note:SetText(L("Your place is measured from the game's distances to flight masters; the next point moves on as you reach it."))
	elseif QL.DB().dungeonLocate ~= false and QL.Locator and QL.Locator.Describe and not tostring(QL.Locator:Describe()):find("stopped", 1, true)
		and not tostring(QL.Locator:Describe()):find("not available", 1, true) then
		f.note:SetText(L("Stand still a moment: QuestLineage works out your place. Bosses killed move the route on."))
	else
		f.note:SetText(L("The game does not show your position here: bosses killed move the route on, or use ‹ ›."))
	end
	-- floor buttons over the map's bottom left
	local bi = 0
	if #floors > 1 then
		for i = 1, #floors do
			bi = bi + 1
			local b = floorButton(f, bi)
			b.floor = i
			b:SetLabel(L("Floor %d"):format(i))
			b:SetActive(i == f.view.floor)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", f.mapBox, "TOPLEFT", 6 + (i - 1) * 62, -6)
			b:SetFrameLevel(f.mapBox:GetFrameLevel() + 60)
			b:Show()
		end
	end
	for i = bi + 1, #f.floorButtons do f.floorButtons[i]:Hide() end
end

function QL.ShowDungeonMapWindow(area)
	area = area or QL.PlayerDungeon() or QL.DB().dungeonsArea
	if type(area) ~= "number" then
		QL.Print(L("Open a dungeon on the Dungeons tab, or go into one."), "info")
		return false
	end
	if not win then
		local ok, f = pcall(build)
		if not ok then QL.Debug("dungeon map window: " .. tostring(f)); return false end
		win = f
		QL.dungeonMapWindow = f
	end
	if win.area ~= area then win.view = { area = area } end
	win.area = area
	win.drawnKey = nil
	win:Show()
	QL.RefreshDungeonMapWindow()
	return true
end

-- /ql dungeon map test: what the Dungeons tab's map and the map window each drew, side by side, to
-- find why one shows the picture and the other does not.
function QL.DungeonMapDebug()
	local function n(v) return type(v) == "number" and ("%.0f"):format(v) or tostring(v) end
	local function report(label, m)
		if not m then QL.Chat(label .. ": not built"); return end
		local v = m.dungeonView
		local area = v and v.area
		local floors = area and QL.DungeonFloors(area) or {}
		local fl = v and floors[v.floor or 0]
		local shown = 0
		for _, t in ipairs(m.tiles or {}) do if t.IsShown and t:IsShown() then shown = shown + 1 end end
		local _, files, source = QL.ZoneMapArt(m.uiMap)
		QL.Chat(("%s: shown %s · area %s · floor %s of %d · floor map %s art %s · drawn map %s"):format(label,
			tostring(m.frame and m.frame:IsShown()), tostring(area), tostring(v and v.floor), #floors,
			tostring(fl and fl.map), tostring(fl and fl.art), tostring(m.uiMap)))
		QL.Chat(("   picture: %s files from %s · tiles %d made, %d shown · frame %sx%s · box %sx%s · canvas %sx%s · zoom %s"):format(
			type(files) == "table" and #files or 0, tostring(source), #(m.tiles or {}), shown,
			n(m.frame and m.frame:GetWidth()), n(m.frame and m.frame:GetHeight()), n(m.w), n(m.h), n(m.cw), n(m.ch), tostring(m.zoom)))
		QL.Chat("   note on the map: " .. tostring(m.noArt and m.noArt:GetText()))
	end
	report("Dungeons tab", QL.zoneMapWidget)
	report("Map window", win and win.map)
	if win then QL.Chat(("   window: shown %s · area %s · map box %sx%s"):format(tostring(win:IsShown()), tostring(win.area),
		n(win.mapBox:GetWidth()), n(win.mapBox:GetHeight()))) end
end

function QL.ToggleDungeonMapWindow(area)
	if win and win:IsShown() and (not area or win.area == area) then win:Hide(); return end
	QL.ShowDungeonMapWindow(area)
end

-- ForeverDungeonRoutes' locator (DungeonLocator.lua) measures only while this asks for it: inside a
-- dungeon, the dungeon map window shown, setting dungeonLocate on. It moves the game's tracking (the
-- tracked quest or pin) to flight masters for a moment and puts it back.
function QL.DungeonLocatorWanted()
	if QL.DB().dungeonLocate == false then return false end
	return win ~= nil and win:IsShown() == true and win.area ~= nil and QL.PlayerDungeon() == win.area
end

-- Boss kills move the route on (no position needed): the game's ENCOUNTER_END. Never the combat log:
-- WoW: Forever runs the Midnight rules, where registering COMBAT_LOG_EVENT_UNFILTERED is forbidden to
-- addons (ADDON_ACTION_FORBIDDEN at login; the taint log named this file). A point linked only to a
-- creature (not one of the game's bosses) is therefore moved past by hand or by reaching it.
QL.Event("ENCOUNTER_START", function(_, encounterID)
	local area = QL.PlayerDungeon()
	if area then QL.DungeonEncounterStart(area, tonumber(encounterID)) end
end)
QL.Event("ENCOUNTER_END", function(_, encounterID, name, _, _, success)
	if success ~= 1 and success ~= true then return end
	local area = QL.PlayerDungeon()
	if not area then return end
	QL.DungeonEncounterKilled(area, tonumber(encounterID))
	QL.DungeonBossKilled(area, { encounter = tonumber(encounterID), name = name })
end)

QL.On("DUNGEON_ROUTE_CHANGED", function(area)
	if win and win:IsShown() and win.area == area then win.drawnKey = nil; QL.RefreshDungeonMapWindow() end
	local zm = QL.zoneMapWidget
	if zm and zm.dungeonView and zm.dungeonView.area == area and QL.RenderWindow then QL.RenderWindow(false) end
end)

-- Entering a dungeon --------------------------------------------------------------------------------
-- The route of the dungeon you walk into is loaded: the map window opens (setting dungeonMapAuto)
-- and a card says which route (dungeonRouteToast). Once per entry.

local lastEntered
function QL.CheckDungeonEntry()
	local area = QL.PlayerDungeon()
	if area == lastEntered then return area end
	lastEntered = area
	if not area then return nil end
	local db = QL.DB()
	local info = QL.DungeonInfo and QL.DungeonInfo(area)
	local name = QL.DRouteActive(area)
	local n = #QL.DRoutePoints(area)
	progress[area] = nil
	killed[area] = {} -- a new entry: every boss is up again
	if db.dungeonMapAuto ~= false then QL.ShowDungeonMapWindow(area) end
	if db.dungeonRouteToast ~= false and QL.Toast then
		local dname = info and info.name or "?"
		local text = name and n > 0 and L("%s · %s (%d points)"):format(dname, name, n)
			or L("%s: no route yet. Draw one on the Dungeons tab's map."):format(dname)
		pcall(QL.Toast, text, name and n > 0 and "success" or "info", {
			head = name and n > 0 and L("ROUTE LOADED") or L("DUNGEON"),
			onClick = function() QL.ShowDungeonMapWindow(area) end,
		})
	end
	QL.lastDungeonEntry = { area = area, route = name, points = n }
	return area
end

for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
	QL.Event(ev, function()
		if C_Timer and C_Timer.After then C_Timer.After(1, function() pcall(QL.CheckDungeonEntry) end)
		else pcall(QL.CheckDungeonEntry) end
	end)
end
