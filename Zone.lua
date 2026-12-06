-- Zones: which zone the player is in, and the quest chains that belong to a zone.
--
-- QuestieDB keeps zones as AreaTable ids; the client gives a uiMapID. The mapping comes from
-- QuestieDB's support data (LibQuestieDB.Support.Get("ZoneDB").private: uiMapIdToAreaId,
-- subZoneToParentZone, each with an Override), stored as Lua source strings ("return {...}").
-- Subzones are folded into their parent zone, so "Valley of Trials" counts as Durotar.
--
--   QL.PlayerZone() -> area, uiMapId, name
--   QL.TopArea(area) -> the zone a subzone belongs to
--   QL.ZoneChains(area, ctx) -> { { head, ids, minLevel, maxLevel, size }, ... } (cached)
--   QL.ChainProgress(entry, ctx) -> { done, inLog, total, state, focus }

local _, QL = ...

local maps

local function asTable(v)
	if type(v) == "table" then return v end
	if type(v) == "string" and loadstring then
		local fn = loadstring(v)
		if fn then
			local ok, t = pcall(fn)
			if ok and type(t) == "table" then return t end
		end
	end
	return {}
end

local function zoneData()
	if maps then return maps end
	maps = { ui = {}, parent = {}, area = {} }
	local lib = _G.LibQuestieDB
	local support = lib and lib.Support
	local zoneDB
	if support and support.Get then
		local ok, m = pcall(support.Get, "ZoneDB")
		if ok then zoneDB = m end
	end
	local private = type(zoneDB) == "table" and zoneDB.private or {}
	for _, key in ipairs({ "uiMapIdToAreaId", "uiMapIdToAreaIdOverride" }) do
		for k, v in pairs(asTable(private[key])) do maps.ui[k] = v end
	end
	for _, key in ipairs({ "subZoneToParentZone", "subZoneToParentZoneOverride" }) do
		for k, v in pairs(asTable(private[key])) do maps.parent[k] = v end
	end
	for _, key in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
		for k, v in pairs(asTable(private[key])) do maps.area[k] = v end
	end
	return maps
end

function QL.ResetZones()
	maps = nil
	QL.zoneChainCache = {}
end

-- The uiMapID a spawn's area is drawn on: the area's own map, else its zone's.
function QL.AreaUiMap(area)
	if type(area) ~= "number" then return nil end
	local m = zoneData().area
	return m[area] or m[QL.TopArea(area) or area]
end

function QL.TopArea(area)
	if type(area) ~= "number" or area <= 0 then return nil end
	local parent = zoneData().parent
	for _ = 1, 5 do
		local p = parent[area]
		if not p or p == area then break end
		area = p
	end
	return area
end

local function mapInfo(uiMap)
	if not (C_Map and C_Map.GetMapInfo) then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, uiMap)
	if ok and type(info) == "table" then return info end
	return nil
end

-- A uiMapID's zone area: the mapping, else the nearest parent map that has one.
function QL.AreaForMap(uiMap)
	local ui = zoneData().ui
	for _ = 1, 5 do
		if type(uiMap) ~= "number" then return nil end
		local area = ui[uiMap]
		if area then return QL.TopArea(area) end
		local info = mapInfo(uiMap)
		uiMap = info and info.parentMapID
		if uiMap == 0 then return nil end
	end
	return nil
end

function QL.PlayerZone()
	local uiMap
	if C_Map and C_Map.GetBestMapForUnit then
		local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
		if ok then uiMap = m end
	end
	local area = uiMap and QL.AreaForMap(uiMap)
	local info = uiMap and mapInfo(uiMap)
	local name = info and info.name
	if (not name or name == "") and GetZoneText then
		local ok, z = pcall(GetZoneText)
		if ok then name = z end
	end
	return area, uiMap, name
end

-- Zone chains ------------------------------------------------------------------

QL.zoneChainCache = {}
QL.On("INDEX_READY", function() QL.zoneChainCache = {} end)
QL.On("SETTING_CHANGED", function(key) if key == "hideOther" then QL.zoneChainCache = {} end end)

function QL.ZoneQuests(area)
	local index = QL.index
	return index and index.byZone[area] or {}
end

-- A zone's level band, from the quests that belong to it (QuestieDB has no level range of its own):
-- the 10th to the 90th percentile of the quest levels the character could take (a few odd high or
-- low quests do not stretch it). nil with fewer than 3 quests. Cached per zone.
--   QL.ZoneLevels(area, ctx) -> min, max, count
QL.zoneLevelCache = {}
QL.On("INDEX_READY", function() QL.zoneLevelCache = {} end)
QL.On("SETTING_CHANGED", function(key) if key == "hideOther" then QL.zoneLevelCache = {} end end)

function QL.ZoneLevels(area, ctx)
	if type(area) ~= "number" then return nil end
	local hit = QL.zoneLevelCache[area]
	if hit == nil then
		ctx = ctx or QL.Context()
		local hide = QL.DB().hideOther
		local levels = {}
		for _, id in ipairs(QL.ZoneQuests(area)) do
			local lvl = QL.QuestLevel(id)
			if lvl and (not hide or QL.Eligible(id, ctx)) then levels[#levels + 1] = lvl end
		end
		table.sort(levels)
		local n = #levels
		if n >= 3 then
			hit = { levels[math.max(1, math.ceil(n * 0.1))], levels[math.min(n, math.ceil(n * 0.9))], n }
		else
			hit = false
		end
		if QL.IndexReady and QL.IndexReady() then QL.zoneLevelCache[area] = hit end
	end
	if not hit then return nil end
	return hit[1], hit[2], hit[3]
end

-- The chains with at least one quest in the zone, each once. The grouping is cached per zone
-- (it only depends on the data and the character's race/class); progress is computed apart.
-- Group quests into chains, each once: the first quest not yet placed starts a chain and every
-- quest it reaches is placed. inSet marks the quests the list is about (a zone's, a class's):
-- the head is one of them when it can be. keepSingles keeps one-quest "chains" too.
--   -> { { head, ids (by generation), minLevel, maxLevel, size, generations }, ... }
function QL.GroupChains(questIds, ctx, keepSingles)
	local hide = QL.DB().hideOther
	local quests, inSet = {}, {}
	for _, id in ipairs(questIds) do
		if not inSet[id] and (not hide or QL.Eligible(id, ctx)) then
			quests[#quests + 1] = id
			inSet[id] = true
		end
	end
	table.sort(quests, function(a, b)
		local la, lb = QL.QuestLevel(a) or 0, QL.QuestLevel(b) or 0
		if la ~= lb then return la < lb end
		return a < b
	end)
	local assigned, list = {}, {}
	for _, q in ipairs(quests) do
		if not assigned[q] then
			local chain = QL.BuildChain(q, ctx)
			if chain then
				for _, id in ipairs(chain.order) do assigned[id] = true end
				if chain.total >= 2 or keepSingles then
					-- head: a first-generation quest, one of the set's if there is one
					local head
					for _, id in ipairs(chain.layers[1]) do
						if inSet[id] and (not head or (QL.QuestLevel(id) or 0) < (QL.QuestLevel(head) or 0)) then head = id end
					end
					head = head or chain.layers[1][1]
					local lo, hi
					local ids = {}
					for _, id in ipairs(chain.order) do
						ids[#ids + 1] = id
						local l = QL.QuestLevel(id)
						if l then
							if not lo or l < lo then lo = l end
							if not hi or l > hi then hi = l end
						end
					end
					table.sort(ids, function(a, b)
						local na, nb = chain.nodes[a], chain.nodes[b]
						if na.layer ~= nb.layer then return na.layer < nb.layer end
						return na.row < nb.row
					end)
					list[#list + 1] = { head = head, ids = ids, minLevel = lo, maxLevel = hi, size = chain.total, generations = #chain.layers }
				end
			end
		end
	end
	return list
end

function QL.ZoneChains(area, ctx)
	if not area or not QL.IndexReady() then return {} end
	local cached = QL.zoneChainCache[area]
	if cached then return cached end
	local list = QL.GroupChains(QL.ZoneQuests(area), ctx)
	QL.zoneChainCache[area] = list
	return list
end

-- Class quests -------------------------------------------------------------------------------------
-- A class quest is one whose class mask names at most three classes, the character's among them
-- (Data.lua indexes them as index.byClass[class bit]).
--   QL.ClassQuests(classFlag) -> quest ids
--   QL.ClassChains(ctx) -> the class's quests grouped into chains (single quests kept), cached
--   QL.PlayerClass() -> { name, file, color = {r, g, b}, coords = {l, r, t, b} | nil }

function QL.ClassQuests(classFlag)
	local index = QL.index
	return index and index.byClass and classFlag and index.byClass[classFlag] or {}
end

local classCache = {}
QL.On("INDEX_READY", function() classCache = {} end)
QL.On("SETTING_CHANGED", function(key) if key == "hideOther" then classCache = {} end end)

function QL.ClassChains(ctx)
	if not QL.IndexReady() or not ctx.classFlag then return {} end
	local cached = classCache[ctx.classFlag]
	if cached then return cached end
	local list = QL.GroupChains(QL.ClassQuests(ctx.classFlag), ctx, true)
	classCache[ctx.classFlag] = list
	return list
end

function QL.PlayerClass()
	local name, file = nil, nil
	if UnitClass then
		local ok, n, f = pcall(UnitClass, "player")
		if ok then name, file = n, f end
	end
	local color = { 1, 1, 1 }
	local c = file and ((C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(file)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]))
	if type(c) == "table" and c.r then color = { c.r, c.g, c.b } end
	local coords = file and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[file]
	return { name = name or "?", file = file, color = color, coords = coords }
end

-- Normal quests: every quest in the log (wherever it is) and every quest of the zone this
-- character can take now, most XP first (at its level; quests without XP data last).
--   QL.ZoneQuestList(area, ctx, opts) -> { { id, status, xp, inLog }, ... }
-- opts.noChains leaves out quests that belong to a chain (they have the Chains tab).
function QL.ZoneQuestList(area, ctx, opts)
	local seen, out = {}, {}
	local noChains = opts and opts.noChains
	local function add(id)
		if seen[id] then return end
		seen[id] = true
		if noChains and QL.ChainSummary(id, ctx) then return end
		local s = QL.NodeStatus(id, ctx)
		if s == "active" or s == "ready" or s == "available" then
			out[#out + 1] = { id = id, status = s, xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level) or nil, inLog = s ~= "available" }
		end
	end
	for id in pairs(ctx.log or {}) do
		if QL.QuestExists(id) then add(id) end
	end
	if area then
		for _, id in ipairs(QL.ZoneQuests(area)) do add(id) end
	end
	table.sort(out, function(a, b)
		local xa, xb = a.xp or -1, b.xp or -1
		if xa ~= xb then return xa > xb end
		local la, lb = QL.QuestLevel(a.id) or 0, QL.QuestLevel(b.id) or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	return out
end

local STATE_ORDER = { active = 1, available = 2, toolow = 3, locked = 4, done = 5 }
QL.CHAIN_STATE_ORDER = STATE_ORDER

-- Where the character stands in one chain, and which quest to open it at.
function QL.ChainProgress(entry, ctx)
	local done, inLog, total, counted = 0, 0, 0, 0
	local firstLog, firstAvail, firstOpen, anyLow
	for _, id in ipairs(entry.ids) do
		local s = QL.NodeStatus(id, ctx)
		if s ~= "other" then
			total = total + 1
			if s ~= "closed" then counted = counted + 1 end
		end
		if s == "done" then done = done + 1
		elseif s == "active" or s == "ready" then
			inLog = inLog + 1
			firstLog = firstLog or id
		elseif s == "available" then firstAvail = firstAvail or id
		elseif s == "toolow" then anyLow = true; firstOpen = firstOpen or id
		elseif s == "locked" then firstOpen = firstOpen or id end
	end
	local state
	if inLog > 0 then state = "active"
	elseif firstAvail then state = "available"
	elseif done >= counted then state = "done"
	elseif anyLow then state = "toolow"
	else state = "locked" end
	return {
		done = done,
		inLog = inLog,
		total = math.max(counted, 1),
		state = state,
		focus = firstLog or firstAvail or firstOpen or entry.head,
	}
end

-- Every zone, for the Zones tab -------------------------------------------------------------------
-- The zones that hold quests this character can take (index.byZone, subzones already folded), each
-- with its continent (the uiMap's parents up to a continent map, mapType 2; none for dungeons and
-- places without a map), its level band (QL.ZoneLevels) and counts by state. Built for one context
-- (QL.Context() is the same table until the quest log changes), so it is cached against it.
--   QL.ZoneOverview(ctx) -> { { area, name, continent, minLevel, maxLevel, total, done, active, available, later }, ... }
--   QL.ZoneQuestRows(area, ctx) -> { { id, status, level }, ... } (open first, then by level)
--   QL.ZoneBand(lo, hi, level) -> colour, relation ("inside" | "above" | "below" | nil)

local overviewCache
QL.On("INDEX_READY", function() overviewCache = nil end)
QL.On("SETTING_CHANGED", function(key) if key == "hideOther" then overviewCache = nil end end)

local continentCache = {}

function QL.ZoneContinent(area)
	local hit = continentCache[area]
	if hit ~= nil then return hit or nil end
	local name
	local ui = QL.AreaUiMap(area)
	for _ = 1, 6 do
		if type(ui) ~= "number" or ui <= 0 then break end
		local info = mapInfo(ui)
		if not info then break end
		if info.mapType == 2 then name = info.name; break end
		ui = info.parentMapID
	end
	if type(name) ~= "string" or name == "" then name = nil end
	continentCache[area] = name or false
	return name
end

local function zoneName(area)
	return (QL.AreaName and QL.AreaName(area)) or ("#" .. tostring(area))
end

function QL.ZoneOverview(ctx)
	if not QL.IndexReady or not QL.IndexReady() or not QL.index then return {} end
	ctx = ctx or QL.Context()
	if overviewCache and overviewCache.ctx == ctx then return overviewCache.list end
	local list = {}
	for area, ids in pairs(QL.index.byZone) do
		local z = { area = area, total = 0, done = 0, active = 0, available = 0, later = 0 }
		for _, id in ipairs(ids) do
			local s = QL.NodeStatus(id, ctx)
			if s ~= "other" and s ~= "closed" then
				z.total = z.total + 1
				if s == "done" then z.done = z.done + 1
				elseif s == "active" or s == "ready" then z.active = z.active + 1
				elseif s == "available" then z.available = z.available + 1
				else z.later = z.later + 1 end
			end
		end
		if z.total > 0 then
			z.name = zoneName(area)
			z.continent = QL.ZoneContinent(area)
			z.minLevel, z.maxLevel = QL.ZoneLevels(area, ctx)
			list[#list + 1] = z
		end
	end
	table.sort(list, function(a, b)
		local la, lb = a.minLevel or 999, b.minLevel or 999
		if la ~= lb then return la < lb end
		return a.name < b.name
	end)
	overviewCache = { ctx = ctx, list = list }
	return list
end

-- Who a zone belongs to ----------------------------------------------------------------------------------
-- The database has no such field. The races' starting zones are a short table (the race is said by name);
-- every other zone is Alliance, Horde or shared by whom its quest givers are friendly to (the NPCs'
-- friendlyToFaction "A" / "H", a sample of at most ~60 quests per zone; at least four fifths one way = that
-- side's). With too little to go on a zone stays "shared": never guessed from nothing.
--   QL.ZoneOwner(area)      -> { races = {raceFile...} | nil, text = "Human zone" | nil, faction = "A" | "H" | "both" }
--   QL.ZoneOwnerText(area)  -> text, kind ("race" | "A" | "H" | "both")
--   QL.ZoneOwnerRank(area)  -> 0 your race's own zone, 1 your side's, 2 shared, 3 the other side's
local START_ZONES = {
	[12] = { text = "Human zone", races = { "Human" } },
	[1] = { text = "Dwarf and Gnome zone", races = { "Dwarf", "Gnome" } },
	[141] = { text = "Night Elf zone", races = { "NightElf" } },
	[14] = { text = "Orc and Troll zone", races = { "Orc", "Troll" } },
	[215] = { text = "Tauren zone", races = { "Tauren" } },
	[85] = { text = "Undead zone", races = { "Scourge" } },
	[3430] = { text = "Blood Elf zone", races = { "BloodElf" } },
	[3524] = { text = "Draenei zone", races = { "Draenei" } },
}
local RACE_SIDE = { Human = "A", Dwarf = "A", Gnome = "A", NightElf = "A", Draenei = "A",
	Orc = "H", Troll = "H", Tauren = "H", Scourge = "H", BloodElf = "H" }
local OWNER_SAMPLE = 60

local ownerCache = {}
QL.On("INDEX_READY", function() ownerCache = {} end)

function QL.ZoneOwner(area)
	local hit = ownerCache[area]
	if hit then return hit end
	local start = START_ZONES[area]
	local owner
	if start then
		owner = { races = start.races, text = start.text, faction = RACE_SIDE[start.races[1]] or "both" }
	else
		local a, h = 0, 0
		local ids = QL.index and QL.index.byZone and QL.index.byZone[area]
		if type(ids) == "table" and QL.QuestStarter and QL.N then
			local step = math.max(1, math.floor(#ids / OWNER_SAMPLE))
			for i = 1, #ids, step do
				local giver = QL.QuestStarter(ids[i])
				if giver and giver.kind == "npc" then
					local f = QL.N(giver.id, "friendlyToFaction")
					if f == "A" then a = a + 1 elseif f == "H" then h = h + 1 end
				end
			end
		end
		local faction = "both"
		if a + h >= 3 then
			local share = a / (a + h)
			if share >= 0.8 then faction = "A" elseif share <= 0.2 then faction = "H" end
		end
		owner = { faction = faction }
	end
	if QL.IndexReady and QL.IndexReady() then ownerCache[area] = owner end
	return owner
end

function QL.ZoneOwnerText(area)
	local o = QL.ZoneOwner(area)
	local L = QL.L or function(s) return s end
	if o.text then return L(o.text), "race" end
	if o.faction == "A" then return L("Alliance"), "A" end
	if o.faction == "H" then return L("Horde"), "H" end
	return L("Shared"), "both"
end

local function playerRaceFile()
	if not UnitRace then return nil end
	local ok, _, file = pcall(UnitRace, "player")
	return ok and type(file) == "string" and file or nil
end

local function playerSide()
	if not UnitFactionGroup then return nil end
	local ok, f = pcall(UnitFactionGroup, "player")
	if not ok then return nil end
	return f == "Alliance" and "A" or (f == "Horde" and "H" or nil)
end

function QL.ZoneOwnerRank(area)
	local o = QL.ZoneOwner(area)
	local race, side = playerRaceFile(), playerSide()
	if o.races and race then
		for _, r in ipairs(o.races) do if r == race then return 0 end end
	end
	if side and o.faction == side then return 1 end
	if o.faction == "both" or not side then return 2 end
	return 3
end

-- One zone's progress for the zone progress window (ZoneProgress.lua): counted exactly like
-- QL.ZoneOverview (the same quests, the same statuses), so the window and the Zones tab agree.
-- { area, name, minLevel, maxLevel, total, done, active, available, later, percent, xp, xpMissing,
--   remaining = { {id, status, level} } (ready, in the log, available, later; each by level),
--   finished = { {id, level} } (by level) }. xp: quest XP at your level of what you can do now.
local progressCache = setmetatable({}, { __mode = "k" })
local PROGRESS_ORDER = { ready = 1, active = 2, available = 3, toolow = 4, locked = 5 }

function QL.ZoneProgress(area, ctx)
	if not area or not QL.index or not QL.index.byZone then return nil end
	ctx = ctx or QL.Context()
	local byCtx = progressCache[ctx]
	if not byCtx then byCtx = {}; progressCache[ctx] = byCtx end
	if byCtx[area] then return byCtx[area] end
	local z = { area = area, name = zoneName(area), total = 0, done = 0, active = 0, available = 0, later = 0,
		xp = 0, xpMissing = 0, remaining = {}, finished = {} }
	local seen = {}
	for _, id in ipairs(QL.index.byZone[area] or {}) do
		if not seen[id] then
			seen[id] = true
			local s = QL.NodeStatus(id, ctx)
			if s ~= "other" and s ~= "closed" then
				z.total = z.total + 1
				local level = QL.QuestLevel(id)
				if s == "done" then
					z.done = z.done + 1
					z.finished[#z.finished + 1] = { id = id, level = level }
				else
					if s == "active" or s == "ready" then z.active = z.active + 1
					elseif s == "available" then z.available = z.available + 1
					else z.later = z.later + 1 end
					z.remaining[#z.remaining + 1] = { id = id, status = s, level = level }
					if s == "active" or s == "ready" or s == "available" then
						local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
						if type(xp) == "number" and xp > 0 then z.xp = z.xp + xp else z.xpMissing = z.xpMissing + 1 end
					end
				end
			end
		end
	end
	if z.total == 0 then byCtx[area] = false; return nil end
	z.percent = math.floor(z.done / z.total * 100 + 0.5)
	z.minLevel, z.maxLevel = QL.ZoneLevels(area, ctx)
	table.sort(z.remaining, function(a, b)
		local oa, ob = PROGRESS_ORDER[a.status] or 9, PROGRESS_ORDER[b.status] or 9
		if oa ~= ob then return oa < ob end
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
		return a.id < b.id
	end)
	table.sort(z.finished, function(a, b)
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
		return a.id < b.id
	end)
	byCtx[area] = z
	return z
end

local ROW_ORDER = { ready = 1, active = 2, available = 3, toolow = 4, locked = 5, done = 6, closed = 7, other = 8 }

function QL.ZoneQuestRows(area, ctx)
	ctx = ctx or QL.Context()
	local hide = QL.DB().hideOther
	local out, seen = {}, {}
	for _, id in ipairs(QL.ZoneQuests(area)) do
		if not seen[id] then
			seen[id] = true
			local s = QL.NodeStatus(id, ctx)
			if not (hide and s == "other") then
				out[#out + 1] = { id = id, status = s, level = QL.QuestLevel(id) }
			end
		end
	end
	table.sort(out, function(a, b)
		local oa, ob = ROW_ORDER[a.status] or 9, ROW_ORDER[b.status] or 9
		if oa ~= ob then return oa < ob end
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	return out
end

-- Dungeons ------------------------------------------------------------------------------------
-- The Dungeons tab (Window.lua): every dungeon, raid and battleground with quests for the
-- character, and one dungeon's quests. A dungeon's quests are index.byDungeon (Data.lua: the
-- quest's zone is the dungeon, or a creature it needs lives there; QL.QuestDungeonArea).
--   QL.DungeonQuests(area) -> quest ids
--   QL.DungeonOverview(ctx) -> { {area, name, kind, entrances, minLevel, maxLevel, total, done,
--                                active, available, later}, ... } by level band (cached per context);
--                                every dungeon of the database, total = 0 when none of its quests
--                                is for you (band then from all its quests)
--   QL.DungeonQuestRows(area, ctx) -> { {id, status, level}, ... } as QL.ZoneQuestRows

function QL.DungeonQuests(area)
	local index = QL.index
	return index and index.byDungeon and index.byDungeon[area] or {}
end

local dungeonOverviewCache
QL.On("INDEX_READY", function() dungeonOverviewCache = nil end)
QL.On("SETTING_CHANGED", function(key) if key == "hideOther" then dungeonOverviewCache = nil end end)

function QL.DungeonOverview(ctx)
	if not QL.IndexReady or not QL.IndexReady() or not QL.index or not QL.DungeonInfo then return {} end
	ctx = ctx or QL.Context()
	if dungeonOverviewCache and dungeonOverviewCache.ctx == ctx then return dungeonOverviewCache.list end
	local hide = QL.DB().hideOther
	local list = {}
	-- every dungeon the database knows, with quests for you or not (its map and routes are for
	-- everyone: a Horde character still runs The Deadmines)
	for _, info in ipairs(QL.DungeonList and QL.DungeonList() or {}) do
		local area = info.area
		local ids = QL.index.byDungeon and QL.index.byDungeon[area] or {}
		do
			local d = { area = area, name = info.name, kind = info.kind, entrances = info.entrances,
				total = 0, done = 0, active = 0, available = 0, later = 0 }
			local levels = {}
			for _, id in ipairs(ids) do
				local s = QL.NodeStatus(id, ctx)
				if s ~= "other" and s ~= "closed" then
					d.total = d.total + 1
					if s == "done" then d.done = d.done + 1
					elseif s == "active" or s == "ready" then d.active = d.active + 1
					elseif s == "available" then d.available = d.available + 1
					else d.later = d.later + 1 end
				end
				local lvl = QL.QuestLevel(id)
				if lvl and (not hide or QL.Eligible(id, ctx)) then levels[#levels + 1] = lvl end
			end
			-- none of its quests is for you: its band from all of them, so it still sorts by level
			if #levels == 0 then
				for _, id in ipairs(ids) do
					local lvl = QL.QuestLevel(id)
					if lvl then levels[#levels + 1] = lvl end
				end
			end
			table.sort(levels)
			local n = #levels
			if n > 0 then
				d.minLevel = levels[math.max(1, math.ceil(n * 0.1))]
				d.maxLevel = levels[math.min(n, math.ceil(n * 0.9))]
			end
			list[#list + 1] = d
		end
	end
	table.sort(list, function(a, b)
		local la, lb = a.minLevel or 999, b.minLevel or 999
		if la ~= lb then return la < lb end
		return a.name < b.name
	end)
	dungeonOverviewCache = { ctx = ctx, list = list }
	return list
end

function QL.DungeonQuestRows(area, ctx)
	ctx = ctx or QL.Context()
	local hide = QL.DB().hideOther
	local out, seen = {}, {}
	for _, id in ipairs(QL.DungeonQuests(area)) do
		if not seen[id] then
			seen[id] = true
			local s = QL.NodeStatus(id, ctx)
			if not (hide and s == "other") then
				out[#out + 1] = { id = id, status = s, level = QL.QuestLevel(id) }
			end
		end
	end
	table.sort(out, function(a, b)
		local oa, ob = ROW_ORDER[a.status] or 9, ROW_ORDER[b.status] or 9
		if oa ~= ob then return oa < ob end
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	return out
end

-- Inside and outside a dungeon, and a plan for it ---------------------------------------------
--   QL.StageInDungeon(id, stage, area) -> true (inside) | false (outside) | nil (unknown)
--     pickup / turnin: where the quest's givers / enders stand (every known one inside = inside);
--     objective: inside for the dungeon's own quests, outside for others.
--   QL.DungeonRelated(area, ctx) -> rows { id, status, level, rel, place, depth, pickupOut, turninOut }
--     rel "dungeon" (its own quests, place "inside"), "before" (prerequisites done outside, up to 6
--     steps back), "breadcrumb" (quests that lead to one), "after" (a dungeon quest opens it); the
--     others have place "outside". Each row also has faction (QL.QuestFaction) and mine (false for
--     another faction's or class's quest: shown only when the list asks for them). Cached per context.
--   QL.DungeonPlan(area, ctx) -> { before, inside, after (steps {id, stage}), steps (all three in
--     turn), ids, tooHigh, locked }: outside work first (prerequisites, breadcrumbs, pick-ups
--     outside), then what is done inside, then the turn-ins outside. A quest goes in when it can be
--     taken now, is in the log, or every missing prerequisite is done or in the plan.

local function enderAreas(list)
	local areas = {}
	if type(list) ~= "table" then return areas end
	for _, npc in ipairs(QL.Ids(list[1])) do areas[#areas + 1] = QL.N(npc, "zoneID") or false end
	for _, obj in ipairs(QL.Ids(list[2])) do areas[#areas + 1] = QL.O(obj, "zoneID") or false end
	return areas
end

function QL.StageInDungeon(id, stage, area)
	if stage == "objective" then
		return (QL.QuestDungeonArea and QL.QuestDungeonArea(id)) == area
	end
	local areas = enderAreas(QL.Q(id, stage == "pickup" and "startedBy" or "finishedBy"))
	if #areas == 0 then return nil end
	for _, a in ipairs(areas) do
		if not (a and QL.DungeonAreaOf and QL.DungeonAreaOf(a) == area) then return false end
	end
	return true
end

local relatedCache = setmetatable({}, { __mode = "k" })
QL.On("INDEX_READY", function() relatedCache = setmetatable({}, { __mode = "k" }) end)

local function prerequisites(id)
	local out = {}
	for _, p in ipairs(QL.Ids(QL.Q(id, "preQuestGroup"))) do out[#out + 1] = p end
	for _, p in ipairs(QL.Ids(QL.Q(id, "preQuestSingle"))) do out[#out + 1] = p end
	return out
end

function QL.DungeonRelated(area, ctx)
	ctx = ctx or QL.Context()
	local byCtx = relatedCache[ctx]
	if not byCtx then byCtx = {}; relatedCache[ctx] = byCtx end
	if byCtx[area] then return byCtx[area] end
	local own, rows, seen = {}, {}, {}
	for _, id in ipairs(QL.DungeonQuests(area)) do own[id] = true end
	local function add(id, rel, depth)
		local had = seen[id]
		if had then
			if had.rel == "before" and (depth or 0) > had.depth then had.depth = depth end
			return
		end
		local s = QL.NodeStatus(id, ctx)
		-- another faction's (or class's) quests are kept, marked: the list can show them on request
		local row = { id = id, status = s, level = QL.QuestLevel(id), rel = rel, depth = depth or 0,
			place = rel == "dungeon" and "inside" or "outside", mine = s ~= "other",
			faction = QL.QuestFaction and QL.QuestFaction(id) or "both" }
		if rel == "dungeon" then
			row.pickupOut = QL.StageInDungeon(id, "pickup", area) == false
			row.turninOut = QL.StageInDungeon(id, "turnin", area) == false
		end
		seen[id] = row
		rows[#rows + 1] = row
	end
	local ownIds = {}
	for id in pairs(own) do ownIds[#ownIds + 1] = id end
	table.sort(ownIds)
	for _, id in ipairs(ownIds) do add(id, "dungeon") end
	-- prerequisites outside, a few steps back (a long attunement chain stays bounded)
	local function walk(id, depth)
		if depth > 6 or #rows > 80 then return end
		for _, p in ipairs(prerequisites(id)) do
			if not own[p] then add(p, "before", depth) end
			walk(p, depth + 1)
		end
		for _, b in ipairs(QL.Ids(QL.Q(id, "breadcrumbs"))) do
			if not own[b] then add(b, "breadcrumb", depth) end
		end
	end
	for _, id in ipairs(ownIds) do walk(id, 1) end
	-- what the dungeon's quests open, one step on
	for _, id in ipairs(ownIds) do
		for _, d in ipairs(QL.Dependents(id)) do
			local did = type(d) == "table" and d[1] or d
			if type(did) == "number" and not own[did] and not (type(d) == "table" and d[2] == "parent") then add(did, "after") end
		end
		local nxt = QL.Q(id, "nextQuestInChain")
		if type(nxt) == "number" and nxt > 0 and not own[nxt] then add(nxt, "after") end
	end
	local REL = { before = 1, breadcrumb = 2, dungeon = 3, after = 4 }
	table.sort(rows, function(a, b)
		local oa, ob = ROW_ORDER[a.status] or 9, ROW_ORDER[b.status] or 9
		if oa ~= ob then return oa < ob end
		if a.rel ~= b.rel then return REL[a.rel] < REL[b.rel] end
		if a.rel == "before" and a.depth ~= b.depth then return a.depth > b.depth end
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	byCtx[area] = rows
	return rows
end

local OPEN = { available = true, active = true, ready = true }

function QL.DungeonPlan(area, ctx)
	ctx = ctx or QL.Context()
	local rows = QL.DungeonRelated(area, ctx)
	local plan = { before = {}, inside = {}, after = {}, steps = {}, ids = {}, tooHigh = 0, locked = 0 }
	-- who goes in: open quests, then (again and again) locked ones whose missing prerequisites are in
	local inPlan, candidates = {}, {}
	for _, r in ipairs(rows) do
		if r.rel ~= "after" then
			if OPEN[r.status] then inPlan[r.id] = true
			elseif r.status == "locked" then candidates[#candidates + 1] = r
			elseif r.status == "toolow" then plan.tooHigh = plan.tooHigh + 1 end
		end
	end
	local done = ctx.done or {}
	local function covered(id)
		for _, p in ipairs(QL.Ids(QL.Q(id, "preQuestGroup"))) do
			if not (done[p] or inPlan[p]) then return false end
		end
		local single = QL.Ids(QL.Q(id, "preQuestSingle"))
		if #single > 0 then
			for _, p in ipairs(single) do if done[p] or inPlan[p] then return true end end
			return false
		end
		return true
	end
	local grew = true
	while grew do
		grew = false
		for _, r in ipairs(candidates) do
			if not inPlan[r.id] and covered(r.id) then inPlan[r.id] = true; grew = true end
		end
	end
	for _, r in ipairs(candidates) do if not inPlan[r.id] then plan.locked = plan.locked + 1 end end
	-- outside quests in chain order (the oldest prerequisite first), then the dungeon's own
	local order = {}
	for _, r in ipairs(rows) do if inPlan[r.id] then order[#order + 1] = r end end
	local REL = { before = 1, breadcrumb = 2, dungeon = 3 }
	table.sort(order, function(a, b)
		if a.rel ~= b.rel then return REL[a.rel] < REL[b.rel] end
		if a.rel == "before" and a.depth ~= b.depth then return a.depth > b.depth end
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	local stages = QL.PLAN_STAGES or { "pickup", "objective", "turnin" }
	for _, r in ipairs(order) do
		local now = QL.QuestStage and QL.QuestStage(r.id, ctx) or "pickup"
		if now then
			plan.ids[#plan.ids + 1] = r.id
			local on = false
			for _, st in ipairs(stages) do
				if st == now then on = true end
				-- an outside quest with nothing to do in the database: pick up and hand in only
				if on and not (st == "objective" and r.rel ~= "dungeon" and #QL.QuestTasks(r.id) == 0) then
					local step = { id = r.id, stage = st }
					local part
					if r.rel ~= "dungeon" then part = plan.before
					elseif st == "objective" then part = plan.inside
					elseif QL.StageInDungeon(r.id, st, area) == true then part = plan.inside
					else part = st == "pickup" and plan.before or plan.after end
					part[#part + 1] = step
				end
			end
		end
	end
	for _, part in ipairs({ plan.before, plan.inside, plan.after }) do
		for _, s in ipairs(part) do plan.steps[#plan.steps + 1] = s end
	end
	return plan
end

-- How a zone's level band sits against your level: teal inside it, the quests' difficulty colour
-- when you are below it (orange/red) or above it (green/grey).
function QL.ZoneBand(lo, hi, level)
	local C = QL.Theme.C
	if not lo or not level then return C.muted, nil end
	if level < lo then
		local _, dc = QL.QuestDifficulty(lo, level)
		return dc or C.accent, "above"
	elseif level > hi then
		local _, dc = QL.QuestDifficulty(hi, level)
		return dc or C.muted, "below"
	end
	return C.accent, "inside"
end
