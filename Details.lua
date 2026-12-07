-- Everything the detail panel says about one quest, gathered from QuestieDB, its support data,
-- WoWTR and (for quests in the log) the client. No frames here.
--
--   QL.QuestXP(id) -> xp | nil                QuestieDB support "QuestXP": db[id] = {level, xp}
--   QL.QuestReputation(id) -> { {factionId, value, name}, ... }
--   QL.QuestTasks(id) -> { {kind = npc|object|item|rep, id, name, text, npc}, ... }  from the DB
--   QL.LiveObjectives(id) -> { {text, have, need, done}, ... } | nil   quest in the log only
--   QL.QuestPlace(kind, id) -> zoneName, x, y   kind "npc" | "object": its first spawn
--   QL.QuestStarter(id) / QL.QuestFinisher(id) -> { kind, id, name } | nil
--   QL.RewardItems(id) -> item ids             reverse of the items' questRewards (Data.lua index)
--   QL.QuestDescription(id) -> text | nil      WoWTR (Turkish), else the client for a logged quest
--   QL.ItemIcon(id), QL.ItemQuality(id), QL.AreaName(area)

local _, QL = ...

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if ok then return a, b, c end
	return nil
end

local function support(name)
	local lib = _G.LibQuestieDB
	local s = lib and lib.Support
	if not (s and s.Get) then return nil end
	local m = call(s.Get, name)
	return type(m) == "table" and m or nil
end

function QL.QuestXP(id)
	local m = support("QuestXP")
	local row = m and type(m.db) == "table" and m.db[id]
	if type(row) == "table" and type(row[2]) == "number" and row[2] > 0 then return row[2] end
	return nil
end

-- Dungeons ---------------------------------------------------------------------------------------
--   QL.QuestDungeon(id) -> { area, name, kind = dungeon|raid|battleground } | nil
--   QL.QuestDungeonArea(id) -> main area | nil;  QL.DungeonInfo(area);  QL.DungeonList()
-- From QuestieDB's support data (ZoneDB.private.dungeons: [area] = {name, altAreas, parent, ...}):
-- a quest is a dungeon quest when its zone is one, or a creature it needs lives in one.

local RAIDS = { [1977] = true, [2159] = true, [2677] = true, [2717] = true, [3428] = true, [3429] = true, [3456] = true, [3606] = true }
local BATTLEGROUNDS = { [2597] = true, [3277] = true, [3358] = true }

local dungeonAreas -- area (or alternative area) -> main area
local function dungeonTable()
	local m = support("ZoneDB")
	local d = m and m.private and m.private.dungeons
	return type(d) == "table" and d or nil
end

local function dungeonArea(area)
	if type(area) ~= "number" or area <= 0 then return nil end
	if not dungeonAreas then
		dungeonAreas = {}
		for main, entry in pairs(dungeonTable() or {}) do
			dungeonAreas[main] = main
			if type(entry) == "table" and type(entry[2]) == "table" then
				for _, alt in ipairs(entry[2]) do dungeonAreas[alt] = main end
			end
		end
	end
	return dungeonAreas[area]
end

-- the dungeon (main area) an area belongs to, or nil
function QL.DungeonAreaOf(area) return dungeonArea(area) end

local dungeonCache = {}
local dungeonList
QL.On("INDEX_READY", function() dungeonCache = {}; dungeonAreas = nil; dungeonList = nil end)

-- The dungeon a quest belongs to (its main area), or nil: the quest's zone, else the zone of a
-- creature it needs. Also used by the index pass (Data.lua: index.byDungeon).
function QL.QuestDungeonArea(id)
	local main = dungeonArea(QL.Q(id, "zoneOrSort"))
	if not main then
		for _, t in ipairs(QL.QuestTasks(id)) do
			if t.npc then
				main = dungeonArea(QL.N(t.npc, "zoneID"))
				if main then break end
			end
		end
	end
	-- a quest with no creature to find, only a person to meet inside ("Deathstalkers in Shadowfang": handed
	-- in to Deathstalker Vincent in the keep): the one who takes it or gives it lives in the dungeon
	if not main then
		for _, who in ipairs({ QL.QuestFinisher(id) or false, QL.QuestStarter(id) or false }) do
			if who and who.kind == "npc" then
				main = dungeonArea(QL.N(who.id, "zoneID"))
				if main then break end
			end
		end
	end
	return main
end

local function dungeonKind(area)
	return RAIDS[area] and "raid" or (BATTLEGROUNDS[area] and "battleground" or "dungeon")
end

local function dungeonName(area, entry)
	return QL.AreaName(area) or (type(entry) == "table" and type(entry[1]) == "string" and entry[1]) or ("#" .. area)
end

function QL.QuestDungeon(id)
	local cached = dungeonCache[id]
	if cached ~= nil then return cached or nil end
	local main = QL.QuestDungeonArea(id)
	local result = false
	if main then
		local entry = (dungeonTable() or {})[main]
		result = { area = main, name = dungeonName(main, entry), kind = dungeonKind(main) }
	end
	dungeonCache[id] = result
	return result or nil
end

-- A dungeon's entrances from the database entry's 4th field. Each spot is read as
-- {area, x, y} (0-100 on that area's map); a bare {x, y} is taken on the parent area's map.
-- Anything else is skipped: the entrance is then unknown (never guessed).
local function entrances(entry)
	local out = {}
	local list = type(entry) == "table" and entry[4]
	if type(list) ~= "table" then return out end
	local parent = type(entry[3]) == "number" and entry[3] or nil
	for _, e in ipairs(list) do
		if type(e) == "table" then
			local area, x, y
			if type(e[3]) == "number" then area, x, y = e[1], e[2], e[3] else area, x, y = parent, e[1], e[2] end
			local map = type(area) == "number" and QL.AreaUiMap and QL.AreaUiMap(area)
			if map and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
				out[#out + 1] = { map = map, x = x / 100, y = y / 100 }
			end
		end
	end
	return out
end

--   QL.DungeonInfo(area) -> { area, name, kind, parent, entrances = { {map, x, y} } } | nil
function QL.DungeonInfo(area)
	local entry = type(area) == "number" and (dungeonTable() or {})[area]
	if not entry then return nil end
	return {
		area = area,
		name = dungeonName(area, entry),
		kind = dungeonKind(area),
		parent = type(entry) == "table" and type(entry[3]) == "number" and entry[3] or nil,
		entrances = entrances(entry),
	}
end

--   QL.DungeonList() -> every dungeon, raid and battleground the database knows (cached)
function QL.DungeonList()
	if dungeonList then return dungeonList end
	local list = {}
	for area in pairs(dungeonTable() or {}) do
		local info = type(area) == "number" and QL.DungeonInfo(area)
		if info then list[#list + 1] = info end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	dungeonList = list
	return list
end

-- /ql dungeon [area]: what the database gives for a dungeon (default: the one open on the Dungeons
-- tab): its raw entry and the entrances read from it, so the entrance format can be checked in game.
-- /ql dungeon test [area]: what the client and the database give inside a dungeon, before dungeon
-- maps and routes are built on it: position (hidden in instances on some clients), floors, map art,
-- and whether the database's creatures in it have real spots. Prints only; changes nothing.
local function plainValue(v)
	if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
	return v
end

local function xyOfPos(pos)
	if type(pos) ~= "table" then return nil end
	local x, y = pos.x, pos.y
	if (x == nil or y == nil) and pos.GetXY then
		local ok, a, b = pcall(pos.GetXY, pos)
		if ok then x, y = a, b end
	end
	return plainValue(x), plainValue(y)
end

-- Part of /ql dungeon test: does this client have the Encounter Journal (EJ_*), and what does it
-- give for the dungeon: its bosses (encounter, creature id, picture) and, through
-- C_EncounterJournal.GetEncountersOnMap / EJ_GetMapEncounter, their spots on each floor map.
-- Prints only. say = the line printer.
function QL.DungeonJournalProbe(area, say)
	local G = _G
	local function has(name) return type(rawget(G, name)) == "function" end
	local CEJ = rawget(G, "C_EncounterJournal")
	local names = { "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetInstanceByIndex", "EJ_SelectInstance",
		"EJ_GetEncounterInfoByIndex", "EJ_GetCreatureInfo", "EJ_GetMapEncounter" }
	local present = {}
	for _, n in ipairs(names) do if has(n) then present[#present + 1] = n end end
	local onMap = type(CEJ) == "table" and type(CEJ.GetEncountersOnMap) == "function"
	say(("  encounter journal: %s; C_EncounterJournal.GetEncountersOnMap: %s"):format(
		#present > 0 and table.concat(present, ", ") or "|cffff6060none|r", onMap and "yes" or "no"))
	local info = QL.DungeonInfo(area)
	local want = info and info.name and info.name:lower()
	-- the dungeon in the journal (dungeons, then raids, in every tier)
	local instanceID
	if has("EJ_GetInstanceByIndex") and want then
		local tiers = 1
		if has("EJ_GetNumTiers") then
			local ok, n = pcall(G.EJ_GetNumTiers)
			if ok and type(n) == "number" and n > 0 then tiers = n end
		end
		for tier = 1, tiers do
			if has("EJ_SelectTier") then pcall(G.EJ_SelectTier, tier) end
			for _, raid in ipairs({ false, true }) do
				for i = 1, 200 do
					local ok, id, name = pcall(G.EJ_GetInstanceByIndex, i, raid)
					if not ok or not id then break end
					if type(name) == "string" and name:lower() == want then instanceID = id end
				end
				if instanceID then break end
			end
			if instanceID then break end
		end
		say("  journal instance: " .. tostring(instanceID or "not found"))
	end
	-- its bosses
	if instanceID and has("EJ_GetEncounterInfoByIndex") then
		if has("EJ_SelectInstance") then pcall(G.EJ_SelectInstance, instanceID) end
		for i = 1, 30 do
			local ok, name, _, encounterID = pcall(G.EJ_GetEncounterInfoByIndex, i, instanceID)
			if not ok or not name then break end
			local creature, icon
			if has("EJ_GetCreatureInfo") then
				local okC, _, cname, _, displayInfo, iconImage = pcall(G.EJ_GetCreatureInfo, 1, encounterID)
				if okC then creature, icon = displayInfo, iconImage end
				if okC and cname and cname ~= name then name = name .. " / " .. tostring(cname) end
			end
			say(("    boss %d: %s (encounter %s, display %s, picture %s)"):format(i, tostring(name), tostring(encounterID), tostring(creature), tostring(icon)))
		end
	end
	-- their spots on the floor maps
	local floors = QL.DungeonFloors and QL.DungeonFloors(area) or {}
	for _, f in ipairs(floors) do
		if f.map and f.map > 0 then
			if onMap then
				local ok, list = pcall(CEJ.GetEncountersOnMap, f.map)
				local n = ok and type(list) == "table" and #list or 0
				say(("    floor %d map %d: %d bosses on the map"):format(f.index, f.map, n))
				for i = 1, math.min(n, 8) do
					local e = list[i]
					say(("      encounter %s at %.3f, %.3f"):format(tostring(e.encounterID), tonumber(e.mapX) or -1, tonumber(e.mapY) or -1))
				end
			end
			if has("EJ_GetMapEncounter") then
				for i = 1, 8 do
					local ok, x, y, _, name = pcall(G.EJ_GetMapEncounter, f.map, i)
					if not ok or not x then
						if i == 1 then say(("    floor %d map %d: EJ_GetMapEncounter gives nothing"):format(f.index, f.map)) end
						break
					end
					say(("      %s at %.3f, %.3f"):format(tostring(name), tonumber(x) or -1, tonumber(y) or -1))
				end
			end
		end
	end
end

function QL.DungeonProbe(arg)
	local say = QL.Chat
	local C = rawget(_G, "C_Map") or {}
	local function try(fn, ...)
		if type(fn) ~= "function" then return false, "no such call" end
		return pcall(fn, ...)
	end
	say("|cff8b7cf6QuestLineage dungeon test|r")
	-- where we are
	local okI, inside, kind = try(rawget(_G, "IsInInstance"))
	say(("  in an instance: %s (%s)"):format(tostring(okI and plainValue(inside)), tostring(okI and plainValue(kind))))
	local okN, iname, itype, _, _, _, _, _, instanceId = try(rawget(_G, "GetInstanceInfo"))
	if okN then say(("  instance: %s, type %s, id %s"):format(tostring(plainValue(iname)), tostring(plainValue(itype)), tostring(plainValue(instanceId)))) end
	local okS, sub = try(rawget(_G, "GetSubZoneText"))
	say("  subzone: " .. tostring(okS and plainValue(sub) or "?"))
	local okM, map = try(C.GetBestMapForUnit, "player")
	map = okM and plainValue(map) or nil
	local mapInfo = map and select(2, try(C.GetMapInfo, map))
	say(("  map for the player: %s (%s, map type %s, parent %s)"):format(tostring(map),
		tostring(type(mapInfo) == "table" and mapInfo.name), tostring(type(mapInfo) == "table" and mapInfo.mapType),
		tostring(type(mapInfo) == "table" and mapInfo.parentMapID)))
	-- position: the thing everything live depends on
	if map then
		local okP, pos = try(C.GetPlayerMapPosition, map, "player")
		local x, y = xyOfPos(okP and pos or nil)
		say(("  map position: %s"):format((x and y) and ("%.4f, %.4f"):format(x, y) or "|cffff6060none (hidden here)|r"))
		local okW, w, h = try(C.GetMapWorldSize, map)
		say(("  map size: %s x %s yd"):format(tostring(okW and plainValue(w)), tostring(okW and plainValue(h))))
	end
	local okU, uy, ux, _, uinst = try(rawget(_G, "UnitPosition"), "player")
	uy, ux = okU and plainValue(uy) or nil, okU and plainValue(ux) or nil
	say(("  world position: %s"):format((ux and uy) and ("%.1f, %.1f (instance %s)"):format(ux, uy, tostring(plainValue(uinst))) or "|cffff6060none|r"))
	-- which dungeon
	local area = tonumber(arg)
	if not area and map and QL.AreaForMap then area = QL.AreaForMap(map) end
	if area and not dungeonArea(area) and type(iname) == "string" then area = nil end
	if not area and type(iname) == "string" then
		for _, d in ipairs(QL.DungeonList()) do if d.name == iname then area = d.area end end
	end
	area = area and (dungeonArea(area) or area)
	if not (area and dungeonArea(area)) then
		say("  no dungeon found: you are not inside one. Go into a dungeon and run it again (or give an area id: /ql dungeon test 1581)")
		return
	end
	say(("  dungeon: %s (area %d)"):format(dungeonName(area, (dungeonTable() or {})[area]), area))
	-- floors: the database's map for the area, its map group, art on each
	local base = QL.AreaUiMap and QL.AreaUiMap(area) or nil
	say("  database map for the area: " .. tostring(base))
	local floors = {}
	local start = base or map
	if start then
		local okG, group = try(C.GetMapGroupID, start)
		group = okG and plainValue(group) or nil
		say("  map group: " .. tostring(group))
		if group then
			local okF, members = try(C.GetMapGroupMembersInfo, group)
			for _, m in ipairs(okF and type(members) == "table" and members or {}) do
				floors[#floors + 1] = { map = m.mapID, name = m.name, index = m.relativeHeightIndex }
			end
		end
		if #floors == 0 then floors[1] = { map = start } end
	end
	for _, f in ipairs(floors) do
		local okA, layers = try(C.GetMapArtLayers, f.map)
		local okT, tex = try(C.GetMapArtLayerTextures, f.map, 1)
		local okW, w, h = try(C.GetMapWorldSize, f.map)
		say(("  floor %s: map %s %s, art layers %d, tiles %d, size %s x %s"):format(tostring(f.index), tostring(f.map), tostring(f.name or ""),
			okA and type(layers) == "table" and #layers or 0, okT and type(tex) == "table" and #tex or 0,
			tostring(okW and plainValue(w)), tostring(okW and plainValue(h))))
	end
	-- the floors QuestLineage draws (DungeonMap.lua): maps named like the dungeon, picture files
	if QL.DungeonFloors then
		if QL.ResetDungeonFloors then QL.ResetDungeonFloors() end
		local found = QL.DungeonFloors(area)
		say(("  floors QuestLineage finds: %d"):format(#found))
		for _, f in ipairs(found) do
			local fi = f.map and f.map > 0 and select(2, try(C.GetMapInfo, f.map))
			say(("    floor %d: map %s %s, picture %s (%s)"):format(f.index, tostring(f.map),
				type(fi) == "table" and ("[" .. tostring(fi.name) .. ", type " .. tostring(fi.mapType) .. ", parent " .. tostring(fi.parentMapID) .. "]") or "",
				tostring(f.art or "none"), tostring(f.tiles or "no files")))
		end
	end
	-- ForeverDungeonRoutes' locator (DungeonLocator.lua): can it work out the place here?
	if QL.Locator and QL.Locator.Describe then
		local ok, text = pcall(QL.Locator.Describe, QL.Locator)
		say("  " .. tostring(ok and text or "locator: error"))
		if QL.DungeonPlayerSpot then
			local fl, x, y, held = QL.DungeonPlayerSpot(area)
			say(fl and ("  your place: floor %d, %.3f, %.3f%s"):format(fl, x, y, held and " (older fix)" or "") or "  your place: not known yet (open /ql dungeon map and stand still a moment)")
		end
	end
	-- the game's own Encounter Journal: a boss list, boss pictures and maybe their map spots
	if QL.DungeonJournalProbe then QL.DungeonJournalProbe(area, say) end
	-- the database's creatures in it: real spots, or placeholders?
	local lib = _G.LibQuestieDB
	local okIds, ids = false, nil
	if lib and lib.Npc and lib.Npc.GetAllIds then okIds, ids = pcall(lib.Npc.GetAllIds) end
	if not (okIds and type(ids) == "table") then say("  creatures: the database gives no list"); return end
	local total, spotted, real, keys, ranks, samples = 0, 0, 0, {}, {}, {}
	for _, id in ipairs(ids) do
		local zone = QL.N(id, "zoneID")
		if type(zone) == "number" and dungeonArea(zone) == area then
			total = total + 1
			local rank = QL.N(id, "rank") or 0
			ranks[rank] = (ranks[rank] or 0) + 1
			local spawns = QL.N(id, "spawns")
			if type(spawns) == "table" then
				for key, list in pairs(spawns) do
					keys[key] = (keys[key] or 0) + 1
					spotted = spotted + 1
					local p = type(list) == "table" and list[1]
					if type(p) == "table" and type(p[1]) == "number" and p[1] >= 0 and p[2] >= 0 then
						real = real + 1
						if rank >= 1 and #samples < 6 then
							samples[#samples + 1] = ("%s (rank %d, %d) at %s: %.1f, %.1f"):format(tostring(QL.N(id, "name")), rank, id, tostring(key), p[1], p[2])
						end
					end
					break
				end
			end
		end
	end
	local rankText = {}
	for r, n in pairs(ranks) do rankText[#rankText + 1] = ("rank %s: %d"):format(tostring(r), n) end
	table.sort(rankText)
	say(("  creatures here: %d, with spawns %d, with real spots %d (%s)"):format(total, spotted, real, table.concat(rankText, ", ")))
	local keyText = {}
	for k, n in pairs(keys) do keyText[#keyText + 1] = ("%s (%d)"):format(tostring(k), n) end
	say("  spawn areas used: " .. table.concat(keyText, ", "))
	for _, s in ipairs(samples) do say("    " .. s) end
end

-- /ql dungeon quest <id or name>: why a quest is (not) a dungeon quest: its zone, the creatures it needs, who
-- gives and who takes it, and the dungeon each of them lives in
function QL.DungeonQuestDebug(text)
	local ids = QL.SearchQuests(text)
	local id = ids[1]
	if not id then QL.Chat("dungeon quest: no quest found for \"" .. tostring(text) .. "\""); return end
	local function area(a)
		local main = type(a) == "number" and dungeonArea(a) or nil
		return tostring(a) .. (main and (" -> dungeon " .. main) or " (not a dungeon)")
	end
	QL.Chat(("dungeon quest %d: %s"):format(id, tostring(QL.QuestTitle(id))))
	QL.Chat("  quest zone: " .. area(QL.Q(id, "zoneOrSort")))
	local tasks = QL.QuestTasks(id)
	QL.Chat("  creatures it needs: " .. (#tasks == 0 and "none" or ""))
	for _, t in ipairs(tasks) do
		if t.npc then QL.Chat(("    npc %d %s: zone %s"):format(t.npc, tostring(t.name), area(QL.N(t.npc, "zoneID")))) end
	end
	for _, pair in ipairs({ { "starts at", QL.QuestStarter(id) }, { "ends at", QL.QuestFinisher(id) } }) do
		local who = pair[2]
		if who and who.kind == "npc" then
			QL.Chat(("  %s: npc %d %s, zone %s"):format(pair[1], who.id, tostring(who.name), area(QL.N(who.id, "zoneID"))))
		else
			QL.Chat(("  %s: %s"):format(pair[1], who and (who.kind .. " " .. tostring(who.id)) or "unknown"))
		end
	end
	local d = QL.QuestDungeon(id)
	QL.Chat("  result: " .. (d and (d.kind .. " " .. tostring(d.name) .. " (" .. tostring(d.area) .. ")") or "not a dungeon quest"))
end

function QL.DungeonDebug(arg)
	local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	if word == "test" then return QL.DungeonProbe(rest) end
	if word == "quest" or word == "gorev" then return QL.DungeonQuestDebug(rest) end
	if (word == "loot" or word == "ganimet") and QL.DungeonLootDebug then return QL.DungeonLootDebug(rest) end
	if word == "map" or word == "harita" then
		if (rest == "test" or rest == "debug") and QL.DungeonMapDebug then return QL.DungeonMapDebug() end
		if QL.ToggleDungeonMapWindow then QL.ToggleDungeonMapWindow(tonumber(rest)) end
		return
	end
	local area = tonumber(arg) or QL.DB().dungeonsArea
	local raw = type(area) == "number" and (dungeonTable() or {})[area]
	if not raw then
		QL.Chat(QL.L("Usage: /ql dungeon <area id> (or open a dungeon on the Dungeons tab)"))
		return
	end
	local function show(v)
		if type(v) ~= "table" then return tostring(v) end
		local parts = {}
		for i = 1, #v do parts[#parts + 1] = show(v[i]) end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	QL.Chat(("dungeon %d: %s"):format(area, show(raw)))
	local info = QL.DungeonInfo(area)
	for i, e in ipairs(info and info.entrances or {}) do
		QL.Chat(("  entrance %d: map %d, x %.3f, y %.3f"):format(i, e.map, e.x, e.y))
	end
	QL.Chat(("  %d quests in the index"):format(#(QL.DungeonQuests and QL.DungeonQuests(area) or {})))
end

-- Difficulty ------------------------------------------------------------------------------------
--   QL.QuestDifficulty(questLevel, playerLevel) -> key, { r, g, b, label }
-- The game's own scale: 5+ levels above you very hard, 3-4 hard, within 2 normal, below that
-- easy while it still gives full-ish XP, trivial at the grey level.

QL.DIFFICULTY = {
	impossible = { 0.973, 0.443, 0.443, "Very hard" },
	hard       = { 0.984, 0.573, 0.235, "Hard" },
	normal     = { 0.980, 0.800, 0.082, "Normal" },
	easy       = { 0.290, 0.871, 0.502, "Easy" },
	trivial    = { 0.500, 0.530, 0.580, "Trivial" },
}

-- The level at and below which a quest is grey for a player (Classic's grey-level rule).
function QL.GreyLevel(p)
	if p <= 5 then return 0 end
	if p <= 39 then return p - math.floor(p / 10) - 5 end
	if p <= 59 then return p - math.floor(p / 5) - 1 end
	return p - 9
end

function QL.QuestDifficulty(level, player)
	if type(level) ~= "number" then return nil end
	player = player or QL.PlayerLevel()
	local d = level - player
	local key
	if d >= 5 then key = "impossible"
	elseif d >= 3 then key = "hard"
	elseif d >= -2 then key = "normal"
	elseif level > QL.GreyLevel(player) then key = "easy"
	else key = "trivial" end
	return key, QL.DIFFICULTY[key]
end

-- "Lv 12" in the quest's difficulty colour.
function QL.LevelMarkup(id, ctx, fmt)
	local level = QL.QuestLevel(id)
	if not level then return "" end
	local _, c = QL.QuestDifficulty(level, ctx and ctx.level)
	local text = QL.L(fmt or "Lv %d"):format(level)
	return c and (QL.Theme.Hex(c) .. text .. "|r") or text
end

-- The colour a quest's title takes: hard and very hard stand out, trivial fades; nil = default.
function QL.TitleColor(id, ctx)
	local key, c = QL.QuestDifficulty(QL.QuestLevel(id), ctx and ctx.level)
	-- r, g, b only: the label in slot 4 must never reach SetTextColor as alpha
	if key == "impossible" or key == "hard" or key == "trivial" then return { c[1], c[2], c[3] } end
	return nil
end

-- Faction -----------------------------------------------------------------------------------------
--   QL.QuestFaction(id) -> "horde" | "alliance" | "both"   from the quest's race mask (Classic races:
--     Alliance 1+4+8+64 = 77, Horde 2+16+32+128 = 178); no mask, or races of both sides = "both"
--   QL.FactionMarkup(faction, size) -> the faction's emblem as text markup (both: the two side by
--     side); "H" / "A" in the faction colour when the client has no such picture
local ALLIANCE_RACES, HORDE_RACES = 77, 178

local function maskHas(mask, bits)
	local m, b = mask, bits
	local bit = 1
	while m > 0 and b > 0 do
		if m % 2 == 1 and b % 2 == 1 then return true end
		m, b, bit = math.floor(m / 2), math.floor(b / 2), bit * 2
	end
	return false
end

function QL.QuestFaction(id)
	local mask = QL.Q(id, "requiredRaces")
	if type(mask) ~= "number" or mask <= 0 then return "both" end
	local a, h = maskHas(mask, ALLIANCE_RACES), maskHas(mask, HORDE_RACES)
	if a and not h then return "alliance" end
	if h and not a then return "horde" end
	return "both"
end

local EMBLEM = {
	horde = { "Interface\\TargetingFrame\\UI-PVP-Horde", "|cffe0453aH|r" },
	alliance = { "Interface\\TargetingFrame\\UI-PVP-Alliance", "|cff4a8fe7A|r" },
}
local emblemThere = {}
local function emblem(side, size)
	local e = EMBLEM[side]
	if emblemThere[side] == nil then
		local fn = rawget(_G, "GetFileIDFromPath")
		local ok, id = false, nil
		if type(fn) == "function" then ok, id = pcall(fn, e[1]) end
		-- without the call the picture is assumed (every Classic client has it)
		emblemThere[side] = type(fn) ~= "function" or (ok and type(id) == "number" and id > 0)
	end
	if not emblemThere[side] then return e[2] end
	return ("|T%s:%d:%d:0:0:64:64:0:40:0:40|t"):format(e[1], size, size)
end

function QL.FactionMarkup(faction, size)
	size = size or 14
	if faction == "horde" or faction == "alliance" then return emblem(faction, size) end
	return emblem("horde", size) .. emblem("alliance", size)
end

-- "Dungeon: The Deadmines" in violet, or nil.
function QL.DungeonMarkup(id, short)
	local d = QL.QuestDungeon(id)
	if not d then return nil end
	local L = QL.L
	local label = d.kind == "raid" and L("Raid") or (d.kind == "battleground" and L("Battleground") or L("Dungeon"))
	return QL.Theme.Hex(QL.Theme.C.accent2) .. (short and label or (label .. ": " .. d.name)) .. "|r"
end

-- XP and levels --------------------------------------------------------------------------------
--   QL.QuestXPAt(id, playerLevel) -> xp, full   the XP the quest gives at that level (Classic's
--                                            reduction for quests far below you), and its full XP
--   QL.ChainXP(ids, ctx) -> { total, done, remaining, unknown, count }
--   QL.LevelGain(xp) -> { levels, level, frac, startLevel, startFrac, approx, capped }
--   QL.FormatNumber(n) -> "12,450" ("12.450" in Turkish)

-- XP to the next level, levels 1-59 (Classic's table). The current level uses the client's own
-- UnitXPMax; later levels use this table, so a projection past the current level is approximate.
local XP_TO_LEVEL = {
	400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
	16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400,
	44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800,
	101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400,
	167100, 173900, 180800, 187900, 195000, 202300, 209800,
}
QL.XP_TO_LEVEL = XP_TO_LEVEL

-- Classic: full XP up to 5 levels above the quest, then 80/60/40/20%, and 10% from 10 above.
local XP_FACTOR = { [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 }

function QL.XPFactor(playerLevel, questLevel)
	if not playerLevel or not questLevel then return 1 end
	local over = playerLevel - questLevel
	if over <= 5 then return 1 end
	return XP_FACTOR[over] or 0.1
end

local function roundXP(xp)
	-- the client rounds rewards to 5 below 100 XP, to 10 above
	if xp >= 100 then return math.floor(xp / 10 + 0.5) * 10 end
	return math.floor(xp / 5 + 0.5) * 5
end

function QL.QuestXPAt(id, playerLevel)
	local full = QL.QuestXP(id)
	if not full then return nil end
	local f = QL.XPFactor(playerLevel, QL.QuestLevel(id))
	if f >= 1 then return full, full end
	return roundXP(full * f), full
end

function QL.PlayerLevel()
	local lvl = UnitLevel and call(UnitLevel, "player")
	return type(lvl) == "number" and lvl > 0 and lvl or 1
end

function QL.MaxLevel()
	for _, fn in ipairs({ GetMaxLevelForPlayerExpansion, GetMaxPlayerLevel }) do
		local v = call(fn)
		if type(v) == "number" and v > 0 then return v end
	end
	return 60
end

-- The XP of a chain's quests for this character: those it can still do (at its level now),
-- those already done (full XP), and how many quests have no XP data.
function QL.ChainXP(ids, ctx)
	local level = ctx and ctx.level or QL.PlayerLevel()
	local r = { total = 0, done = 0, remaining = 0, unknown = 0, count = 0 }
	for _, id in ipairs(ids) do
		local s = QL.NodeStatus(id, ctx)
		if s ~= "other" and s ~= "closed" then
			r.count = r.count + 1
			if s == "done" then
				local full = QL.QuestXP(id)
				if full then r.done = r.done + full; r.total = r.total + full else r.unknown = r.unknown + 1 end
			else
				local xp = QL.QuestXPAt(id, level)
				if xp then r.remaining = r.remaining + xp; r.total = r.total + xp else r.unknown = r.unknown + 1 end
			end
		end
	end
	return r
end

-- Where xp more would take the character: whole and fractional levels gained, the level and
-- fraction it ends at. approx when it runs past the current level (table thresholds).
function QL.LevelGain(xp, level, have, need)
	level = level or QL.PlayerLevel()
	have = have or (UnitXP and call(UnitXP, "player")) or 0
	need = need or (UnitXPMax and call(UnitXPMax, "player")) or 0
	if type(need) ~= "number" or need <= 0 then need = XP_TO_LEVEL[level] or 1 end
	local startFrac = math.min(1, have / need)
	local maxLevel = QL.MaxLevel()
	local r = { startLevel = level, startFrac = startFrac, approx = false, capped = false }
	local lvl, cur, gain = level, have, xp or 0
	if lvl >= maxLevel then
		r.level, r.frac, r.levels, r.capped = lvl, startFrac, 0, true
		return r
	end
	while gain > 0 do
		if cur + gain < need then
			cur = cur + gain
			gain = 0
		else
			gain = gain - (need - cur)
			lvl, cur = lvl + 1, 0
			r.approx = true
			if lvl >= maxLevel then r.capped = true; break end
			need = XP_TO_LEVEL[lvl] or math.floor(need * 1.07)
		end
	end
	r.level = lvl
	r.frac = (lvl >= maxLevel) and 0 or (cur / need)
	r.levels = (lvl - level) + r.frac - startFrac
	return r
end

-- Where a list of quests (a route, a plan) leaves the character, in order: each quest's XP at the
-- level the character will have reached by then (Classic's reduction), the sum and the level gain.
-- Done quests are skipped; quests without XP data are counted in unknown (the forecast is then low).
-- Kill XP is not counted. Levels past the current one use the game's table, so they are approximate.
--   QL.QuestsForecast(ids, ctx) -> { xp, count, unknown, quests = { {id, xp, at} }, gain = QL.LevelGain }
local forecastCache = setmetatable({}, { __mode = "k" })
function QL.QuestsForecast(ids, ctx)
	local key = table.concat(ids or {}, ",")
	local byCtx = ctx and forecastCache[ctx]
	if byCtx and byCtx[key] then return byCtx[key] end
	local level = (ctx and ctx.level) or QL.PlayerLevel()
	local have = (UnitXP and call(UnitXP, "player")) or 0
	local need = (UnitXPMax and call(UnitXPMax, "player")) or 0
	if type(have) ~= "number" then have = 0 end
	if type(need) ~= "number" then need = 0 end
	local r = { xp = 0, count = 0, unknown = 0, quests = {} }
	local lvl = level
	for _, id in ipairs(ids or {}) do
		if not (ctx and ctx.done and ctx.done[id]) then
			r.count = r.count + 1
			local xp = QL.QuestXPAt(id, lvl)
			if xp then
				r.xp = r.xp + xp
				r.quests[#r.quests + 1] = { id = id, xp = xp, at = lvl }
				lvl = QL.LevelGain(r.xp, level, have, need).level
			else
				r.unknown = r.unknown + 1
				r.quests[#r.quests + 1] = { id = id }
			end
		end
	end
	r.gain = QL.LevelGain(r.xp, level, have, need)
	if ctx then
		forecastCache[ctx] = forecastCache[ctx] or {}
		forecastCache[ctx][key] = r
	end
	return r
end

function QL.FormatNumber(n)
	n = math.floor((n or 0) + 0.5)
	local sep = QL.UseTurkish() and "." or ","
	local s = tostring(math.abs(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1" .. sep):reverse()
	if out:sub(1, 1) == sep then out = out:sub(2) end
	return (n < 0 and "-" or "") .. out
end

-- "+2,450 XP"
function QL.XPText(xp)
	return QL.L("%s XP"):format(QL.FormatNumber(xp))
end

-- "~+1.4 level · reaches Lv 12 (40%)" / "+0.3 level · Lv 11: 20% » 50%" / "max level"
function QL.GainText(gain)
	local L = QL.L
	if gain.capped and gain.levels <= 0 then return L("max level") end
	local parts = {}
	local lv = ("%.1f"):format(gain.levels)
	if QL.UseTurkish() then lv = lv:gsub("%.", ",") end
	parts[1] = (gain.approx and "~" or "") .. L("+%s level"):format(lv)
	if gain.level > gain.startLevel then
		parts[2] = L("reaches Lv %d (%d%%)"):format(gain.level, math.floor(gain.frac * 100))
	else
		parts[2] = L("Lv %d: %d%% » %d%%"):format(gain.level, math.floor(gain.startFrac * 100), math.floor(gain.frac * 100))
	end
	return table.concat(parts, "  ·  ")
end

function QL.FactionName(factionId)
	if C_Reputation and C_Reputation.GetFactionDataByID then
		local data = call(C_Reputation.GetFactionDataByID, factionId)
		if type(data) == "table" and data.name then return data.name end
	end
	if GetFactionInfoByID then
		local name = call(GetFactionInfoByID, factionId)
		if type(name) == "string" and name ~= "" then return name end
	end
	return nil
end

function QL.QuestReputation(id)
	local out = {}
	local rep = QL.Q(id, "reputationReward")
	if type(rep) ~= "table" then return out end
	for _, pair in ipairs(rep) do
		if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number" and pair[2] ~= 0 then
			out[#out + 1] = { pair[1], pair[2], QL.FactionName(pair[1]) }
		end
	end
	return out
end

function QL.AreaName(area)
	if type(area) ~= "number" then return nil end
	if C_Map and C_Map.GetAreaInfo then
		local name = call(C_Map.GetAreaInfo, area)
		if type(name) == "string" and name ~= "" then return name end
	end
	return nil
end

function QL.ItemIcon(itemId)
	if C_Item and C_Item.GetItemIconByID then
		local icon = call(C_Item.GetItemIconByID, itemId)
		if icon then return icon end
	end
	if GetItemIcon then return call(GetItemIcon, itemId) end
	return nil
end

function QL.ItemQuality(itemId)
	if C_Item and C_Item.GetItemQualityByID then
		local q = call(C_Item.GetItemQualityByID, itemId)
		if type(q) == "number" then return q end
	end
	if GetItemInfo then
		local _, _, q = call(GetItemInfo, itemId)
		if type(q) == "number" then return q end
	end
	return nil
end

-- The first spawn of an NPC or object: zone name and map percentages.
-- A spawn in the player's zone wins, so a giver who also stands elsewhere shows the near one.
function QL.QuestPlace(kind, id)
	local spawns = kind == "npc" and QL.N(id, "spawns") or (kind == "object" and QL.O(id, "spawns"))
	if type(spawns) ~= "table" then return nil end
	local here = QL.PlayerZone and QL.PlayerZone()
	local bestArea, bestPoint
	for area, points in pairs(spawns) do
		if type(points) == "table" and type(points[1]) == "table" then
			local top = QL.TopArea and QL.TopArea(area) or area
			if not bestArea or (here and top == here) then
				bestArea, bestPoint = area, points[1]
				if here and top == here then break end
			end
		end
	end
	if not bestArea then return nil end
	local name = QL.AreaName(bestArea) or QL.AreaName(QL.TopArea and QL.TopArea(bestArea) or bestArea)
	return name, bestPoint[1], bestPoint[2]
end

local function firstOf(by, slot, kind, get)
	if type(by) ~= "table" then return nil end
	for _, id in ipairs(QL.Ids(by[slot])) do
		local name = get(id, "name")
		if type(name) == "string" then return { kind = kind, id = id, name = name } end
	end
	return nil
end

local function person(field, id)
	local by = QL.Q(id, field)
	return firstOf(by, 1, "npc", QL.N) or firstOf(by, 2, "object", QL.O) or (field == "startedBy" and firstOf(by, 3, "item", QL.I)) or nil
end
function QL.QuestStarter(id) return person("startedBy", id) end
function QL.QuestFinisher(id) return person("finishedBy", id) end

-- Objectives from the database: {creatures, objects, items, reputation, killCredit, spell}.
function QL.QuestTasks(id)
	local out = {}
	local obj = QL.Q(id, "objectives")
	if type(obj) ~= "table" then return out end
	local function list(slot, kind, get)
		if type(obj[slot]) ~= "table" then return end
		for _, entry in ipairs(obj[slot]) do
			local oid = type(entry) == "table" and entry[1] or entry
			if type(oid) == "number" then
				local name = get(oid, "name")
				out[#out + 1] = {
					kind = kind, id = oid,
					name = type(name) == "string" and name or nil,
					text = type(entry) == "table" and type(entry[2]) == "string" and entry[2] or nil,
					npc = kind == "npc" and oid or nil,
				}
			end
		end
	end
	list(1, "npc", QL.N)
	list(2, "object", QL.O)
	list(3, "item", QL.I)
	-- kill credit: { {npcIds}, baseNpc, text }
	if type(obj[5]) == "table" then
		for _, kc in ipairs(obj[5]) do
			if type(kc) == "table" and type(kc[2]) == "number" then
				local name = QL.N(kc[2], "name")
				out[#out + 1] = { kind = "npc", id = kc[2], npc = kc[2], name = type(name) == "string" and name or nil, text = type(kc[3]) == "string" and kc[3] or nil }
			end
		end
	end
	if type(obj[4]) == "table" and type(obj[4][1]) == "number" then
		out[#out + 1] = { kind = "rep", id = obj[4][1], name = QL.FactionName(obj[4][1]), value = obj[4][2] }
	end
	-- an item that drops from a creature: show the creature as the picture
	for _, t in ipairs(out) do
		if t.kind == "item" then
			local drops = QL.Ids(QL.I(t.id, "npcDrops"))
			t.npc = drops[1]
		end
	end
	return out
end

-- How strong the creatures a quest sends you to are (the user's call, 2026-12-05): a quest of level 10
-- may ask for a level 20 creature in the same zone. From QuestieDB's creature data (minLevel, maxLevel,
-- rank: Classic's data, so an estimate on Forever). A creature's effective level = its maxLevel (else
-- minLevel), +3 when elite (rank 1 elite, 2 rare elite, 3 boss); an item counts its easiest dropper; a
-- quest = its hardest creature task still to do (done objectives of a logged quest skipped; nothing for
-- a quest ready to hand in; objects and reputation never). Creatures without a level are not counted.
--   QL.QuestMobLevel(id, ctx) -> { level, elite, name, npc } | nil
--   QL.MobTooHigh(id, ctx) -> true, info when level > yours + setting mobLevelAbove (3; 10 = off)
QL.ELITE_EXTRA = 3
local mobCache = {}
local function mobLevel(npc)
	if mobCache[npc] == nil then
		local hi = tonumber(QL.N(npc, "maxLevel")) or tonumber(QL.N(npc, "minLevel"))
		if not hi or hi <= 0 then
			mobCache[npc] = false
		else
			local rank = tonumber(QL.N(npc, "rank")) or 0
			local elite = rank == 1 or rank == 2 or rank == 3
			local name = QL.N(npc, "name")
			mobCache[npc] = { level = hi + (elite and QL.ELITE_EXTRA or 0), shown = hi, elite = elite, npc = npc,
				name = type(name) == "string" and name or nil }
		end
	end
	return mobCache[npc] or nil
end
if QL.On then QL.On("INDEX_READY", function() mobCache = {} end) end

function QL.QuestMobLevel(id, ctx)
	ctx = ctx or (QL.Context and QL.Context()) or {}
	if ctx.complete and ctx.complete[id] then return nil end
	-- the tasks still open: a logged quest's undone objective rows, else every task of the quest
	local tasks = {}
	if ctx.log and ctx.log[id] and QL.ObjectiveRows then
		local ok, rows = pcall(QL.ObjectiveRows, id, ctx)
		if ok and type(rows) == "table" and #rows > 0 then
			for _, row in ipairs(rows) do if not row.done and row.task then tasks[#tasks + 1] = row.task end end
		else
			tasks = QL.QuestTasks(id)
		end
	else
		tasks = QL.QuestTasks(id)
	end
	local worst
	for _, task in ipairs(tasks) do
		local pick
		if task.kind == "npc" and task.id then
			pick = mobLevel(task.id)
		elseif task.kind == "item" and task.id and QL.ItemDroppers then
			-- the easiest creature that drops it
			for _, npc in ipairs(QL.ItemDroppers(task.id)) do
				local m = mobLevel(npc)
				if m and (not pick or m.level < pick.level) then pick = m end
			end
		end
		if pick and (not worst or pick.level > worst.level) then worst = pick end
	end
	return worst
end

function QL.MobTooHigh(id, ctx)
	ctx = ctx or (QL.Context and QL.Context()) or {}
	local above = tonumber(QL.DB().mobLevelAbove) or 3
	if above >= 10 then return false end
	local level = tonumber(ctx.level)
	if not level then return false end
	local m = QL.QuestMobLevel(id, ctx)
	if m and m.level > level + above then return true, m end
	return false, m
end

-- "Lv 20 elite" for a QL.QuestMobLevel answer
function QL.MobText(m)
	if not m then return "" end
	return QL.L("Lv %d"):format(m.shown or m.level) .. (m.elite and (" " .. QL.L("elite")) or "")
end

-- What an objective asks for, for its icon (Media/obj_<kind>.tga): "slay" | "loot" | "use" |
-- "talk" | nil. task = a QL.QuestTasks entry (or an ObjectiveRows row's task); text and need from
-- the live objective when there is one. A creature is to slay unless its text says to talk to it
-- (the client's own words, English: "Bob questioned", "Speak with ..."); an item is loot; an object
-- is used. Reputation and tasks without a database entry have none.
local TALK_WORDS = { "question", "spoke", "speak", "talk", "inform", "greet", "consult", "listen" }
local SLAY_WORDS = { "slain", "kill", "destroy", "defeat", "slay" }
function QL.ObjectiveKind(task, text, need)
	if type(task) ~= "table" then return nil end
	if task.kind == "item" then return "loot" end
	if task.kind == "object" then return "use" end
	if task.kind ~= "npc" then return nil end
	local low = type(text) == "string" and text:lower() or ""
	if low == "" and type(task.text) == "string" then low = task.text:lower() end
	for _, w in ipairs(SLAY_WORDS) do if low:find(w, 1, true) then return "slay" end end
	if (tonumber(need) or 0) <= 1 then
		for _, w in ipairs(TALK_WORDS) do if low:find(w, 1, true) then return "talk" end end
	end
	return "slay"
end
-- Questie draws quest icons, patrols and quest-giver marks on the maps itself: while it is loaded
-- (asked of the game's addon list; nothing of Questie is read) and setting yieldToQuestie is on,
-- QuestLineage's own layers of that kind stay off the maps (QuestIcons.lua, the automatic zone
-- marks of ZoneMap.lua, the patrol lines of QuestAreas.lua) so nothing is drawn twice.
function QL.QuestieLoaded()
	-- its global table, once it has loaded (a name in memory, not its files)
	if type(rawget(_G, "Questie")) == "table" then return true end
	-- both ways asked in turn (a list would stop at the first missing one: ipairs ends at a nil)
	local ways = {}
	if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then ways[#ways + 1] = C_AddOns.IsAddOnLoaded end
	if type(rawget(_G, "IsAddOnLoaded")) == "function" then ways[#ways + 1] = rawget(_G, "IsAddOnLoaded") end
	for _, f in ipairs(ways) do
		do
			for _, name in ipairs({ "Questie", "Questie-Classic" }) do
				-- older clients answer 1 / nil, newer true / false: any true value counts
				local ok, loaded = pcall(f, name)
				if ok and loaded and loaded ~= 0 then return true end
			end
		end
	end
	return false
end
function QL.LeaveMapsToQuestie() return QL.DB().yieldToQuestie ~= false and QL.QuestieLoaded() end

-- Does Questie offer this quest on its map right now? Questie keeps the quests it draws a "!" for
-- in a table of its AvailableQuests module (level, requirements, running holiday, hidden quests all
-- decided). No public call gives it, so it is read, never changed, the way Questie's own modules reach
-- each other: QuestieLoader:ImportModule. Every step is guarded; true / false, or nil when the answer
-- is not known (Questie absent or not ready, the module or table not found, nothing calculated yet),
-- and then QuestLineage's own rules decide. Questie's files are never read.
local questieModule
local function questieAvailableTable()
	local api = type(rawget(_G, "Questie")) == "table" and rawget(_G, "Questie").API
	if type(api) ~= "table" or api.isReady ~= true then return nil, "Questie.API is not ready" end
	local loader = rawget(_G, "QuestieLoader")
	if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil, "QuestieLoader not found" end
	if not questieModule then
		local ok, mod = pcall(loader.ImportModule, loader, "AvailableQuests")
		if not ok or type(mod) ~= "table" then return nil, "module AvailableQuests not found" end
		questieModule = mod
	end
	local tbl = questieModule.__availableQuests
	if type(tbl) ~= "table" then questieModule = nil; return nil, "its table of available quests not found" end
	if next(tbl) == nil then return nil, "its table is empty (not calculated yet)" end
	return tbl
end
function QL.QuestieAvailable(id)
	if QL.DB().followQuestie == false then return nil end
	local ok, tbl = pcall(questieAvailableTable)
	if not ok or type(tbl) ~= "table" then return nil end
	return tbl[id] == true
end
-- Questie's list fills in asynchronously: once it says it is ready, and a moment after the events
-- that change it, QuestLineage looks again (statuses are cached per context)
local function questieChanged()
	questieModule = nil
	if QL.ResetContext then QL.ResetContext() end
	if QL.FireStateChanged then QL.FireStateChanged() else QL.Fire("STATE_CHANGED") end
end
local function questieLater()
	if C_Timer and C_Timer.After and QL.DB().followQuestie ~= false and QL.QuestieLoaded() then
		C_Timer.After(1.5, function() pcall(questieChanged) end)
	end
end
QL.Event("PLAYER_ENTERING_WORLD", function()
	local q = rawget(_G, "Questie")
	local api = type(q) == "table" and q.API
	if type(api) == "table" and type(api.RegisterOnReady) == "function" then
		pcall(api.RegisterOnReady, function() pcall(questieChanged) end)
	end
end)
for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }) do QL.Event(ev, questieLater) end

-- The icons Questie draws on the world map for one map (user-approved exception, 2026-12-04, the
-- same kind as the list above): read only, never changed. Questie keeps the frame names of every
-- quest icon in QuestieMap.questIdFrames[questId]; each frame holds the map (UiMapID), the spot
-- (x, y, 0-100), its texture and `data` (Id, Type, Name, ObjectiveData.Color). Every step is guarded
-- and only the plain values are copied out; nil = Questie absent or not ready, so the caller draws
-- nothing. At most MAX icons.
local QUESTIE_ICON_MAX = 400
local questieMapModule
function QL.QuestieIcons(uiMap)
	if QL.DB().questieIcons == false or type(uiMap) ~= "number" then return nil end
	local ok, list = pcall(function()
		local q = rawget(_G, "Questie")
		local api = type(q) == "table" and q.API
		if type(api) ~= "table" or api.isReady ~= true then return nil end
		local loader = rawget(_G, "QuestieLoader")
		if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
		if not questieMapModule then
			local okm, mod = pcall(loader.ImportModule, loader, "QuestieMap")
			if not okm or type(mod) ~= "table" then return nil end
			questieMapModule = mod
		end
		local byQuest = questieMapModule.questIdFrames
		if type(byQuest) ~= "table" then questieMapModule = nil; return nil end
		local out = {}
		for questId, names in pairs(byQuest) do
			if type(names) == "table" then
				for _, name in pairs(names) do
					local icon = type(name) == "string" and rawget(_G, name)
					if type(icon) == "table" and icon.UiMapID == uiMap and not icon.miniMapIcon and icon.hidden ~= true
						and type(icon.x) == "number" and type(icon.y) == "number" then
						local data = type(icon.data) == "table" and icon.data or {}
						-- the picture it really shows (UpdateTexture sets it on the frame's texture; its
						-- data.Icon is not always a file); data.Icon only when that is a path
						local tex
						if type(icon.texture) == "table" and icon.texture.GetTexture then
							local okt, t = pcall(icon.texture.GetTexture, icon.texture)
							if okt and (type(t) == "number" or (type(t) == "string" and t ~= "")) then tex = t end
						end
						if tex == nil and type(data.Icon) == "string" and data.Icon:find("[\\/]") then tex = data.Icon end
						if tex ~= nil then
							local color = type(data.ObjectiveData) == "table" and type(data.ObjectiveData.Color) == "table" and data.ObjectiveData.Color or nil
							out[#out + 1] = {
								x = icon.x / 100, y = icon.y / 100, texture = tex,
								id = type(questId) == "number" and questId or nil,
								kind = type(data.Type) == "string" and data.Type or nil,
								name = type(data.Name) == "string" and data.Name or nil,
								color = color and type(color[1]) == "number" and { color[1], color[2], color[3] } or nil,
							}
							if #out >= QUESTIE_ICON_MAX then return out end
						end
					end
				end
			end
		end
		return out
	end)
	if not ok or type(list) ~= "table" then return nil end
	return list
end

-- /ql questie: what the above finds, step by step
function QL.QuestieDebug(rest)
	local chat = QL.Chat or print
	chat(("QuestLineage: Questie loaded: %s · follow setting: %s"):format(tostring(QL.QuestieLoaded()), tostring(QL.DB().followQuestie ~= false)))
	local ok, tbl, why = pcall(questieAvailableTable)
	if not ok then chat("  error: " .. tostring(tbl)); return end
	if type(tbl) ~= "table" then chat("  not usable: " .. tostring(why)); return end
	local n = 0
	for _ in pairs(tbl) do n = n + 1 end
	chat(("  Questie's available quests: %d"):format(n))
	local id = tonumber(rest) or (QL.ArrowQuest and QL.ArrowQuest())
	if id then chat(("  quest %d (%s): Questie offers it: %s"):format(id, tostring(QL.QuestTitle(id)), tostring(tbl[id] == true))) end
	-- its map icons on the map you stand on (what the zone map draws)
	local map = QL.PlayerPosition and QL.PlayerPosition()
	local icons = map and QL.QuestieIcons(map)
	if type(icons) ~= "table" then
		chat(("  map icons on map %s: not readable"):format(tostring(map)))
	else
		chat(("  map icons on map %s: %d"):format(tostring(map), #icons))
		for i = 1, math.min(3, #icons) do
			local ic = icons[i]
			chat(("    %d: %s · %s · %.1f, %.1f · %s"):format(i, tostring(ic.name or ic.id), tostring(ic.kind), ic.x * 100, ic.y * 100, tostring(ic.texture)))
		end
	end
end

-- A repeatable quest (its giver's "!" and "?" are blue, as the game draws them): QuestieDB's
-- "specialFlags" bitmask through the public API, bit 1 = repeatable. /ql isaret <id> prints the raw
-- value, to check the field in game.
function QL.QuestRepeatable(id)
	local f = tonumber(QL.Q(id, "specialFlags"))
	return f ~= nil and f % 2 == 1
end

-- Rescue and escort quests: the person to free or to walk with is often not there yet when you
-- arrive (it appears after a moment, or after an event) and you have to wait for it. The game's quest
-- tag (84 = escort) where the client gives one, else the quest's English name and objective text.
local WAIT_WORDS = { "^rescue", "^free ", "^save ", "escort", "accompany", "^release ", "^liberate" }
local waitCache = {}
function QL.QuestWaitNpc(id)
	if type(id) ~= "number" then return false end
	local hit = waitCache[id]
	if hit ~= nil then return hit end
	hit = false
	if C_QuestLog and C_QuestLog.GetQuestTagInfo then
		local ok, info = pcall(C_QuestLog.GetQuestTagInfo, id)
		if ok and type(info) == "table" and info.tagID == 84 then hit = true end
	end
	if not hit then
		local texts = { QL.Q(id, "name") }
		local obj = QL.Q(id, "objectivesText")
		if type(obj) == "table" then for _, t in ipairs(obj) do texts[#texts + 1] = t end
		elseif type(obj) == "string" then texts[#texts + 1] = obj end
		for _, t in ipairs(texts) do
			if type(t) == "string" then
				local low = t:lower()
				for _, w in ipairs(WAIT_WORDS) do
					if low:find(w) then hit = true; break end
				end
			end
			if hit then break end
		end
	end
	waitCache[id] = hit
	return hit
end
QL.On("INDEX_READY", function() waitCache = {} end)

-- The line that says so, or nil
function QL.QuestWaitNote(id, ctx)
	if not QL.QuestWaitNpc(id) then return nil end
	ctx = ctx or QL.Context()
	if QL.NodeStatus(id, ctx) == "done" then return nil end
	return QL.L("Rescue or escort quest: wait at the spot, the person may only appear after a while.")
end

QL.OBJECTIVE_ICON_PATH ="Interface\\AddOns\\QuestLineage\\Media\\obj_"

-- A logged quest's objectives from the client. Two sources, the longer list wins: C_QuestLog's
-- GetQuestObjectives, and the quest log's own leader boards (GetNumQuestLeaderBoards /
-- GetQuestLogLeaderBoard, "Name slain: 3/10"), which classic clients fill in full even where the
-- other gives only part of the list.
local function fromObjectives(id)
	if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
	local list = call(C_QuestLog.GetQuestObjectives, id)
	if type(list) ~= "table" then return nil end
	local out = {}
	for _, o in ipairs(list) do
		if type(o) == "table" then
			out[#out + 1] = { text = o.text or "", have = o.numFulfilled or 0, need = o.numRequired or 0, done = o.finished and true or false }
		end
	end
	return out
end

local function fromLeaderBoards(id)
	if not (GetNumQuestLeaderBoards and GetQuestLogLeaderBoard and QL.QuestLogIndex) then return nil end
	local index = QL.QuestLogIndex(id)
	if not index then return nil end
	local out = {}
	for i = 1, tonumber(call(GetNumQuestLeaderBoards, index)) or 0 do
		local text, _, finished = call(GetQuestLogLeaderBoard, i, index)
		if type(text) == "string" and text ~= "" then
			local have, need = text:match("(%d+)%s*/%s*(%d+)")
			local done = finished == true or finished == 1
			out[#out + 1] = { text = text, have = tonumber(have) or (done and 1 or 0), need = tonumber(need) or 0, done = done }
		end
	end
	return out
end
QL.ObjectiveSources = function(id) return fromObjectives(id), fromLeaderBoards(id) end

-- Pure: the two sources line by line. The longer list is the base; a line without a count
-- (numRequired 0, as some clients give for items) takes the other source's count, else the "3/8"
-- in its own text. -> list or nil
local function countIn(text)
	local have, need = tostring(text or ""):match("(%d+)%s*/%s*(%d+)")
	return tonumber(have), tonumber(need)
end
function QL.MergeObjectives(a, b)
	a = (type(a) == "table" and #a > 0) and a or nil
	b = (type(b) == "table" and #b > 0) and b or nil
	if not a and not b then return nil end
	local base, other = a, b
	if b and #b > (a and #a or 0) then base, other = b, a end
	local out = {}
	for i, o in ipairs(base) do
		local m = { text = o.text, have = o.have, need = o.need, done = o.done }
		local x = other and other[i]
		if not (tonumber(m.need) and m.need > 0) then
			if x and tonumber(x.need) and x.need > 0 then
				m.have, m.need = x.have, x.need
			else
				local h, n = countIn(m.text)
				if not n and x then h, n = countIn(x.text) end
				if n and n > 0 then m.have, m.need = h, n end
			end
		end
		if (m.text == nil or m.text == "") and x and x.text and x.text ~= "" then m.text = x.text end
		if x and x.done then m.done = true end
		out[#out + 1] = m
	end
	return out
end

function QL.LiveObjectives(id)
	local ctx = QL.Context and QL.Context()
	if not ctx or not ctx.log[id] then return nil end
	return QL.MergeObjectives(fromObjectives(id), fromLeaderBoards(id))
end

-- /ql hedef [id]: what each source says about a quest's objectives (the current quest by default).
function QL.ObjectiveDebug(arg)
	local id = tonumber(arg) or (QL.CurrentQuest and QL.CurrentQuest())
	if not id then QL.Chat(QL.L("No current quest: /ql hedef <quest id>")); return end
	QL.Chat(("%s (%d) · %s"):format(QL.QuestTitle(id), id, QL.Context().log[id] and "in the log" or "not in the log"))
	local a, b = fromObjectives(id), fromLeaderBoards(id)
	QL.Chat(("C_QuestLog.GetQuestObjectives: %s"):format(a and (#a .. " objectives") or "unavailable"))
	for _, o in ipairs(a or {}) do QL.Chat(("   %s  %d/%d%s"):format(o.text, o.have, o.need, o.done and " done" or "")) end
	QL.Chat(("quest log leader boards: %s (log line %s)"):format(b and (#b .. " objectives") or "unavailable", tostring(QL.QuestLogIndex and QL.QuestLogIndex(id))))
	for _, o in ipairs(b or {}) do QL.Chat(("   %s  %d/%d%s"):format(o.text, o.have, o.need, o.done and " done" or "")) end
	local tasks = QL.QuestTasks(id)
	QL.Chat(("database tasks: %d"):format(#tasks))
	for _, t in ipairs(tasks) do QL.Chat(("   %s %s: %s"):format(t.kind, tostring(t.id), tostring(t.name or t.text))) end
	QL.Chat(("rows for it: %d"):format(#(QL.ObjectiveRows and QL.ObjectiveRows(id, QL.Context()) or {})))
end

function QL.RewardItems(id)
	local index = QL.index
	return index and index.rewards and index.rewards[id] or {}
end

-- The quest's story text. WoWTR has it for every translated quest (Turkish); otherwise the
-- client only knows it for quests in the log, read without leaving the log's selection changed.
function QL.QuestDescription(id)
	-- WoWTR's text, with $B, $N, $R, $C and $G filled in as the game does (Locale.lua)
	local tr = QL.QuestText and QL.QuestText(id, "Description")
	if tr then return tr end
	local ctx = QL.Context and QL.Context()
	if not ctx or not ctx.log[id] then return nil end
	if C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.SetSelectedQuest and GetQuestLogQuestText then
		local before = call(C_QuestLog.GetSelectedQuest)
		if QL.Trace then QL.Trace("quest log selection (description) " .. tostring(id)) end
		call(C_QuestLog.SetSelectedQuest, id)
		local text = call(GetQuestLogQuestText)
		if before then call(C_QuestLog.SetSelectedQuest, before) end
		if type(text) == "string" and text ~= "" then return text end
	end
	return nil
end

-- A holiday quest (Midsummer, Brewfest, Hallow's End ...): QuestieDB lists it, and its giver's
-- spawn, all year, though the game gives it only while the event runs. WoW's quest sort ids of the
-- seasonal categories, in "zoneOrSort" (negative = a sort, not a zone). /ql skill <id> prints it.
local SEASONAL_SORTS = {
	[-22] = true, [-366] = true, [-369] = true, [-370] = true, [-374] = true, [-375] = true,
	[-376] = true, [-1001] = true, [-1002] = true, [-1003] = true, [-1005] = true, [-1006] = true,
	[-1007] = true,
}
function QL.QuestSeasonal(id)
	local z = QL.Q(id, "zoneOrSort")
	return type(z) == "number" and SEASONAL_SORTS[z] == true
end

-- What a quest's state is called. A quest locked by a profession says which one ("Needs Skinning",
-- or "Needs Skinning 20" when the character has it but not enough skill).
function QL.StatusLabel(id, status, ctx)
	if status == "locked" and QL.QuestSeasonal(id) and not QL.DB().seasonalQuests
		and not (ctx or QL.Context()).log[id] then
		return QL.L("Seasonal event")
	end
	if status == "locked" and QL.SkillGap then
		local name, min, rank = QL.SkillGap(id, ctx or QL.Context())
		if name then
			if rank then return QL.L("Needs %s %d"):format(QL.L(name), min) end
			return QL.L("Needs %s"):format(QL.L(name))
		end
	end
	-- locked only because Questie leaves it off its map (our own rules say available)
	if status == "locked" and QL.QuestieAvailable(id) == false and QL.NodeStatus(id, ctx or QL.Context(), true) == "available" then
		return QL.L("Questie does not show it")
	end
	local s = QL.Theme and QL.Theme.STATUS[status]
	return QL.L(s and s[4] or "Locked")
end

-- /ql skill [id]: the raw requirement fields of a quest and what the character has.
function QL.SkillDebug(rest)
	local id = tonumber(rest)
	if not id and QL.ArrowQuest then id = QL.ArrowQuest() end
	if not id then QL.Chat("/ql skill <quest id>"); return end
	local function show(v)
		if type(v) ~= "table" then return tostring(v) end
		local out = {}
		for k, x in pairs(v) do out[#out + 1] = tostring(k) .. "=" .. show(x) end
		return "{" .. table.concat(out, ", ") .. "}"
	end
	QL.Chat(("quest %d: %s"):format(id, QL.QuestTitle(id)))
	for _, field in ipairs({ "zoneOrSort", "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredLevel", "specialFlags", "questFlags" }) do
		QL.Chat(("  %s = %s"):format(field, show(QL.Q(id, field))))
	end
	local ctx = QL.Context()
	local name, min, rank = QL.SkillGap(id, ctx)
	local reqName, reqMin = QL.SkillRequirement(id)
	QL.Chat(("  requirement: %s %s · missing: %s"):format(tostring(reqName), tostring(reqMin), name and ((rank and ("skill " .. rank) or "not learnt")) or "no"))
	local ranks = QL.ProfessionRanks and QL.ProfessionRanks()
	QL.Chat("  your skills: " .. (ranks and show(ranks) or "the client gives no skill list"))
	QL.Chat("  status: " .. QL.NodeStatus(id, ctx))
end
