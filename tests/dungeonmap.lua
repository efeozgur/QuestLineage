-- Dungeon maps: floors by name and picture files, the stand-ins without maps, the art handed to the map.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq
assert(loadfile("DungeonMap.lua"))("QuestLineage", QL)
QL.BuildIndexNow()

Eq(table.concat(QL.DungeonDirNames("The Deadmines"), ","), "TheDeadmines,Deadmines,The", "folder names to try")
Eq(table.concat(QL.DungeonDirNames("Ragefire Chasm"), ","), "RagefireChasm,Ragefire", "without 'The', the first word")

-- The Deadmines: two uiMaps named like it (no client art), picture files for two floors
local files = { ["Interface\\WorldMap\\TheDeadmines\\TheDeadmines1_1"] = 101, ["Interface\\WorldMap\\TheDeadmines\\TheDeadmines2_1"] = 102 }
GetFileIDFromPath = function(path) return files[path] end
C_Map = {
	GetMapInfo = function(id)
		if id == 291 or id == 292 then return { name = "The Deadmines", mapType = 4 } end
		if id == 1411 then return { name = "Durotar", mapType = 3 } end
		return nil
	end,
	GetMapArtLayerTextures = function() return nil end,
}
local floors = QL.DungeonFloors(1581)
Eq(#floors, 2, "two floors")
Eq(floors[1].map, 291, "floor 1 is the lower map id")
Eq(floors[2].map, 292, "floor 2")
Eq(floors[1].tiles, "Interface\\WorldMap\\TheDeadmines\\TheDeadmines1_", "floor 1's picture files")
Eq(floors[2].art, "files", "art from the files, not the client")
Eq(QL.DungeonFloorTiles(292), "Interface\\WorldMap\\TheDeadmines\\TheDeadmines2_", "the map asks by uiMap")
Eq(QL.DungeonFloorOf(1581, 292), 2, "a map's floor")
Eq(QL.DungeonFloorOf(1581, 1411), nil, "not a floor of it")
Check(QL.DungeonFloors(1581) == floors, "cached")

-- the folder named without "The"; more floors in files than maps: stand-in keys
QL.ResetDungeonFloors()
files = { ["Interface\\WorldMap\\Deadmines\\Deadmines1_1"] = 1, ["Interface\\WorldMap\\Deadmines\\Deadmines2_1"] = 2, ["Interface\\WorldMap\\Deadmines\\Deadmines3_1"] = 3 }
floors = QL.DungeonFloors(1581)
Eq(#floors, 3, "three floors of files")
Eq(floors[3].map, -(1581 * 10 + 3), "a stand-in key for a floor without a map")
Eq(floors[3].tiles, "Interface\\WorldMap\\Deadmines\\Deadmines3_", "its files")

-- floor 2's map not named like the dungeon: the next id under the same parent and type is taken
QL.ResetDungeonFloors()
files = { ["Interface\\WorldMap\\TheDeadmines\\TheDeadmines1_1"] = 1, ["Interface\\WorldMap\\TheDeadmines\\TheDeadmines2_1"] = 2 }
local info = C_Map.GetMapInfo
C_Map.GetMapInfo = function(id)
	if id == 291 then return { name = "The Deadmines", mapType = 4, parentMapID = 1436 } end
	if id == 292 then return { name = "Deadmines Lower", mapType = 4, parentMapID = 1436 } end
	if id == 293 then return { name = "Elsewhere", mapType = 4, parentMapID = 1 } end
	return nil
end
floors = QL.DungeonFloors(1581)
Eq(floors[2].map, 292, "the next id becomes floor 2")
QL.ResetDungeonFloors()
files["Interface\\WorldMap\\TheDeadmines\\TheDeadmines3_1"] = 3
floors = QL.DungeonFloors(1581)
Eq(floors[3].map, -(1581 * 10 + 3), "a map under another parent is not taken")
C_Map.GetMapInfo = info

-- no files at all: maps only, no art
QL.ResetDungeonFloors()
files = {}
floors = QL.DungeonFloors(1581)
Eq(#floors, 2, "the two maps")
Eq(floors[1].art, nil, "no picture")
Eq(QL.DungeonFloorTiles(291), nil, "nothing to draw")

-- the client's own art wins
QL.ResetDungeonFloors()
C_Map.GetMapArtLayerTextures = function(id) return id == 291 and { 1, 2, 3 } or nil end
floors = QL.DungeonFloors(1581)
Eq(floors[1].art, "client", "client art")

Eq(#QL.DungeonFloors(14), 0, "a field zone has no floors")
-- factions from the race mask
GetFileIDFromPath = nil
Eq(QL.QuestFaction(8), "horde", "Horde Only (Orc) is Horde")
Eq(QL.QuestFaction(25), "both", "no mask: both")
QL.QUESTS[90] = { name = "Alliance Run", requiredRaces = 77 }
QL.QUESTS[91] = { name = "Everyone", requiredRaces = 255 }
QL.QUESTS[92] = { name = "Gnome Only", requiredRaces = 64 }
Eq(QL.QuestFaction(90), "alliance", "77: Alliance")
Eq(QL.QuestFaction(91), "both", "every race: both")
Eq(QL.QuestFaction(92), "alliance", "one Alliance race")
Check(QL.FactionMarkup("horde"):find("UI-PVP-Horde", 1, true), "Horde emblem")
Check(QL.FactionMarkup("both"):find("UI-PVP-Alliance", 1, true) and QL.FactionMarkup("both"):find("UI-PVP-Horde", 1, true), "both emblems")
for _, id in ipairs({ 90, 91, 92 }) do QL.QUESTS[id] = nil end

-- your routes on a dungeon's map
assert(loadfile("DungeonRoute.lua"))("QuestLineage", QL)
local fired = 0
QL.On("DUNGEON_ROUTE_CHANGED", function() fired = fired + 1 end)
Eq(#QL.DRoutes(1581), 0, "no routes yet")
Eq(QL.DRouteActive(1581), nil, "none active")
Eq(QL.DRouteAdd(1581, 1, 0.1, 0.2), 1, "a first point starts a route")
Eq(QL.DRouteActive(1581), "Route 1", "named Route 1")
QL.DRouteAdd(1581, 1, 0.3, 0.2)
QL.DRouteAdd(1581, 2, 0.5, 0.5)
local pts = QL.DRoutePoints(1581)
Eq(#pts, 3, "three points")
Eq(pts[3][1], 2, "the last on floor 2")
Eq(QL.DRouteNearestPiece(pts, 1, 0.2, 0.25), 2, "between points 1 and 2")
Eq(QL.DRouteAdd(1581, 1, 0.2, 0.25, 2), 2, "inserted between them")
Eq(QL.DRoutePoints(1581)[2][2], 0.2, "at its place")
QL.DRouteMove(1581, 2, 1, 2, -1)
Eq(QL.DRoutePoints(1581)[2][2], 1, "moved, kept on the map (x)")
Eq(QL.DRoutePoints(1581)[2][3], 0, "moved, kept on the map (y)")
QL.DRouteUndo(1581)
Eq(QL.DRoutePoints(1581)[2][2], 0.2, "undo takes the move back")
QL.DRouteRemove(1581, 2)
Eq(#QL.DRoutePoints(1581), 3, "removed")
Check(fired > 0, "changes are announced")
-- saved in the account's data, kept per dungeon
Eq(#QuestLineageDB.dungeonRoutes[1581].routes["Route 1"].points, 3, "saved")
-- a second route; switching; deleting
Eq(QL.DRouteNew(1581), "Route 2", "the next free name")
Eq(#QL.DRoutePoints(1581), 0, "the new one is empty and active")
Eq(QL.DRouteSelect(1581, "Route 1"), true, "back to Route 1")
Eq(#QL.DRoutePoints(1581), 3, "its points")
Eq(QL.DRouteRename(1581, "Route 2", "Boss run"), true, "renamed")
Eq(table.concat(QL.DRoutes(1581), ","), "Boss run,Route 1", "names sorted")
Eq(QL.DRouteRename(1581, "Boss run", "Route 1"), nil, "no rename onto another route")
QL.DRouteDelete(1581, "Boss run")
Eq(#QL.DRoutes(1581), 1, "deleted")
-- the next point: by hand, and by reaching it
Eq(QL.DRouteProgress(1581), 1, "starts at point 1")
Eq(QL.DRouteStep(1581, 1), 2, "› moves on")
Eq(QL.DRouteStep(1581, 5), 3, "not past the last")
Eq(QL.DRouteStep(1581, -5), 1, "not before the first")
Eq(QL.DRouteNext(1581, 1, 0.5, 0.9), 1, "far away: stays")
Eq(QL.DRouteNext(1581, 1, 0.105, 0.2), 2, "point 1 reached: point 2 is next")
Eq(QL.DRouteNext(1581, 2, 0.5, 0.51), 3, "a later point reached: moves there (the last stays)")
-- bosses: the dungeon's creatures (elites first), linked to a point
local creatures = QL.DungeonCreatures(1581)
Eq(#creatures, 1, "the Deadmines' creatures (its alternative area counts)")
Eq(creatures[1].name, "Pirate Captain", "by name")
Eq(QL.DRouteSetBoss(1581, 2, 103), true, "a boss linked to point 2")
Eq(QL.DRoutePoints(1581)[2][4], 103, "kept with the point")
QL.DRouteMove(1581, 2, 1, 0.4, 0.4)
Eq(QL.DRoutePoints(1581)[2][4], 103, "kept when the point moves")
QL.DRouteSetBoss(1581, 2, nil)
Eq(QL.DRoutePoints(1581)[2][4], nil, "unlinked")
QL.DRouteUndo(1581)
Eq(QL.DRoutePoints(1581)[2][4], 103, "undo brings it back")
Eq(QL.DRouteSetBoss(1581, 9, 103), false, "no such point")

QL.DRouteClear(1581)
Eq(#QL.DRoutePoints(1581), 0, "cleared")
QL.DRouteUndo(1581)
Eq(#QL.DRoutePoints(1581), 3, "undo brings them back")

-- going into a dungeon: which one, and its route loaded once per entry
IsInInstance = function() return true, "party" end
GetInstanceInfo = function() return "The Deadmines", "party" end
Eq(QL.PlayerDungeon(), 1581, "the instance's name")
QuestLineageDB.dungeonMapAuto, QuestLineageDB.dungeonRouteToast = false, false
Eq(QL.CheckDungeonEntry(), 1581, "entered")
Eq(QL.lastDungeonEntry.route, "Route 1", "its route loaded")
Eq(QL.lastDungeonEntry.points, 3, "with its points")
QL.lastDungeonEntry = nil
QL.CheckDungeonEntry()
Eq(QL.lastDungeonEntry, nil, "once per entry")
IsInInstance = function() return false end
Eq(QL.PlayerDungeon(), nil, "outside: none")
QL.CheckDungeonEntry()
IsInInstance = function() return true, "party" end
QL.CheckDungeonEntry()
Check(QL.lastDungeonEntry and QL.lastDungeonEntry.area == 1581, "entering again loads it again")
-- Ragefire Chasm on WoW Forever: inside, the game gives no map and no position at all; the
-- instance's name still finds the dungeon
C_Map.GetBestMapForUnit = function() return nil end
Eq(QL.PlayerDungeon(), 1581, "found by name with no map")
IsInInstance, GetInstanceInfo = nil, nil

-- ForeverDungeonRoutes' game-table data: floors, encounters, flight masters, and its locator's solver
for _, file in ipairs({ "FDRDungeons.lua", "FDRFloors.lua", "FDREncounters.lua", "FDRTaxiNodes.lua", "DungeonLocator.lua" }) do
	assert(loadfile(file))("QuestLineage", QL)
end
QL.ResetDungeonFloors()
local fdr = QL.FDRDungeon(1581)
Eq(fdr and fdr.instanceID, 36, "The Deadmines found by name (\"The\" aside)")
Eq(QL.DungeonOfInstance(36), 1581, "and back from the instance id")
floors = QL.DungeonFloors(1581)
Eq(#floors, 2, "its two floors from the game's tables")
Eq(floors[1].map, 291, "Deadmines")
Eq(floors[2].map, 292, "Ironclad Cove")
Eq(floors[2].name, "Ironclad Cove", "named")
Eq(#QL.DungeonFloorTiles(291), 12, "twelve tile file ids")
Eq(type(QL.DungeonFloorTiles(291)[1]), "number", "as file ids")
-- a world spot on floor 1 (x north, y west; world = { minX, minY, maxX, maxY })
local u, v = QL.WorldToDungeonFloor(floors[1], (-337.51 + 35.33) / 2, (-796.62 + -237.36) / 2)
Check(math.abs(u - 0.5) < 1e-6 and math.abs(v - 0.5) < 1e-6, "the floor's middle")
Eq(QL.WorldToDungeonFloor(floors[1], 5000, 5000), nil, "off the floor")
-- the player's spot: the game's position inside the instance, else the locator's
UnitPosition = function() return -151.09, -516.99, 0, 36 end
local fl, px2, py2 = QL.DungeonPlayerSpot(1581)
Eq(fl, 1, "on floor 1")
Check(px2 and math.abs(px2 - 0.5) < 0.01 and math.abs(py2 - 0.5) < 0.01, "in its middle")
UnitPosition = function() return -151.09, -516.99, 0, 0 end
Eq(QL.DungeonPlayerSpot(1581), nil, "a position in another instance (the open world) is not taken")
UnitPosition = function() return nil end
local fixed = { -151.09, -516.99, 36 }
QL.Locator.Get = function() return fixed[1], fixed[2], fixed[3] end
QL.Locator.Held = function() return true end
local _, _, _, held = QL.DungeonPlayerSpot(1581)
Eq(QL.DungeonPlayerSpot(1581), 1, "the locator's place")
Eq(held, true, "an older fix is said so")
QL.Locator.Get, QL.Locator.Held = nil, nil
UnitPosition = nil
-- the solver: distances to six flight masters give back the place
local truth = { x = -150, y = -520, z = 40 }
local readings = {}
for _, id in ipairs({ 2, 4, 5, 6, 8, 12 }) do
	local n = QL.FDR.TaxiNodes[id]
	if n then
		local d = math.sqrt((n[3] - truth.x) ^ 2 + (n[4] - truth.y) ^ 2 + (n[5] - truth.z) ^ 2)
		readings[#readings + 1] = { x = n[3], y = n[4], z = n[5], d = d, id = id }
	end
end
local sx, sy, _, misfit = QL.Locator.Solve(readings)
Check(sx and math.abs(sx - truth.x) < 1 and math.abs(sy - truth.y) < 1, "the locator finds the place from distances")
Check(misfit < 1, "with a small misfit")
-- the game's bosses, and a kill moving the route on
local enc = QL.DungeonEncounters(1581)
Eq(enc[1].name, "Rhahk'Zor", "the game's first boss of The Deadmines")
Eq(enc[1].id, 2741, "its encounter")
QL.DRouteClear(1581)
QL.DRouteAdd(1581, 1, 0.1, 0.1)
QL.DRouteAdd(1581, 1, 0.2, 0.2)
QL.DRouteSetBoss(1581, 2, nil, 2741)
QL.DRouteAdd(1581, 1, 0.3, 0.3)
Eq(QL.DRouteBossName(1581, QL.DRoutePoints(1581)[2]), "Rhahk'Zor", "a point's boss by its encounter")
QL.DRouteStep(1581, -10)
Eq(QL.DungeonBossKilled(1581, { encounter = 2741 }), 2, "the kill is that point's")
Eq(QL.DRouteProgress(1581), 3, "the route moves on past it")
Eq(QL.DungeonBossKilled(1581, { encounter = 9999 }), nil, "another boss: nothing")
Eq(QL.DungeonLocatorWanted(), false, "the locator waits for the dungeon map window")

-- bosses learned from your kills: the place measured after the kill, averaged over kills that agree
local spot = nil
local realSpot = QL.DungeonPlayerSpot
QL.DungeonPlayerSpot = function() if spot then return spot[1], spot[2], spot[3], spot[4] end end
spot = { 1, 0.40, 0.50, true }         -- before the pull: an older fix
QL.DungeonEncounterStart(1581, 2742)
spot = nil                             -- in combat: no fix
QL.DungeonEncounterKilled(1581, 2742)
Eq(QL.DungeonBossesKilled(1581)[2742], true, "marked killed")
Eq(QL.DungeonBossSpots(1581)[2742], nil, "no place yet: waiting for a fix")
spot = { 1, 0.42, 0.52, false }        -- standing at the corpse
QL.DungeonLearnTick(1581)
local learned = QL.DungeonBossSpots(1581)[2742]
Eq(learned and learned[2], 0.42, "the place after the kill is learned")
Eq(learned[4], 1, "from one kill")
Eq(QuestLineageDB.dungeonBossSpots[1581][2742][1], 1, "saved account wide")
QL.LearnBossSpot(1581, 2742, 1, 0.44, 0.54)
learned = QL.DungeonBossSpots(1581)[2742]
Check(math.abs(learned[2] - 0.43) < 1e-9 and learned[4] == 2, "a second kill that agrees is averaged in")
Eq(QL.LearnBossSpot(1581, 2742, 1, 0.9, 0.9), false, "a far-off one is not, once known twice")
-- no fix within the wait: the place before the pull
local clock = 0
GetTime = function() return clock end
spot = { 1, 0.20, 0.30, true }
QL.DungeonEncounterStart(1581, 2743)
spot = nil
QL.DungeonEncounterKilled(1581, 2743)
clock = 60
QL.DungeonLearnTick(1581)
Eq(QL.DungeonBossSpots(1581)[2743] and QL.DungeonBossSpots(1581)[2743][2], 0.20, "the pull's place when none came after")
GetTime = nil
QL.DungeonPlayerSpot = realSpot

-- loot: the database's drops and what you looted, by boss, then the dungeon's other creatures
do
	-- the index's creature -> drops map (Data.lua builds it at login)
	local byNpc = QL.index.dropsByNpc or {}
	QL.index.dropsByNpc = byNpc
	local saved103, saved102 = byNpc[103], byNpc[102]
	byNpc[103] = { 600, 603 }   -- dropped by the Pirate Captain (in the dungeon); 603 a world drop
	byNpc[102] = { 601 }   -- a Boar's: not the dungeon's
	QL.index.dropCount = QL.index.dropCount or {}
	QL.index.dropCount[600], QL.index.dropCount[603] = 1, 120
	local realEnc = QL.DungeonEncounters
	QL.DungeonEncounters = function() return { { id = 1, ids = { 1 }, name = "Pirate Captain", npc = 103 }, { id = 2, ids = { 2 }, name = "Nobody" } } end
	QL.Fire("INDEX_READY")
	local loot = QL.DungeonLoot(1581)
	Eq(#loot.bosses, 2, "every boss of the game's list")
	Eq(loot.bosses[1].items[1], 600, "the boss's drop from the database")
	Eq(#loot.bosses[1].items, 1, "a world drop is not the boss's own loot")
	Eq(loot.world[1], 603, "it goes with the world drops")
	Eq(QL.IsWorldDrop(603), true, "120 creatures drop it: a world drop")
	Eq(QL.IsWorldDrop(600), false, "one creature: the boss's own")
	Eq(#loot.bosses[2].items, 0, "a boss without known drops")
	Eq(loot.total, 1, "a creature outside the dungeon does not count")
	Eq(QL.LearnDungeonLoot(103, 602), true, "a drop you looted inside is remembered")
	Eq(QL.LearnDungeonLoot(103, 602), false, "once")
	loot = QL.DungeonLoot(1581)
	Eq(#loot.bosses[1].items, 2, "and listed under its boss")
	Eq(loot.total, 2, "counted")
	-- a creature that is not a boss: its drops under the other creatures
	QL.DungeonEncounters = function() return {} end
	QL.Fire("INDEX_READY")
	loot = QL.DungeonLoot(1581)
	Eq(#loot.others, 2, "no boss by that name: the other creatures")
	-- the quests that need a boss: its creature as a task, or an item it drops
	do
		local realRel, realTasks = QL.DungeonRelated, QL.QuestTasks
		QL.DungeonRelated = function() return { { id = 25, status = "available" }, { id = 26, status = "available" }, { id = 27, status = "available", mine = false } } end
		QL.QuestTasks = function(id)
			if id == 25 then return { { kind = "npc", id = 103 } } end
			if id == 26 then return { { kind = "item", id = 602 } } end
			if id == 27 then return { { kind = "npc", id = 103 } } end
			return {}
		end
		QL.DungeonEncounters = function() return { { id = 1, ids = { 1 }, name = "Pirate Captain", npc = 103 } } end
		QL.Fire("INDEX_READY")
		local quests = QL.BossQuests(1581, { name = "Pirate Captain", npc = 103 }, {})
		Eq(#quests, 2, "its creature, and an item it drops (not another faction's quest)")
		Eq(#QL.BossQuests(1581, { name = "Others", other = true }, {}), 0, "none for the other creatures")
		QL.DungeonRelated, QL.QuestTasks = realRel, realTasks
	end
	QL.DungeonEncounters = realEnc
	QuestLineageDB.dungeonLoot = nil
	byNpc[103], byNpc[102] = saved103, saved102
	QL.Fire("INDEX_READY")
end

-- boss names compared loosely; a boss's level, else the dungeon's as an estimate
Eq(QL.BossKey("The Unforgiven"), "unforgiven", "without the \"the\"")
Eq(QL.BossKey("Rhahk'Zor"), QL.BossKey("rhahk'zor"), "case does not matter")
Eq(QL.BossKey("Mr. Smite"), "mr smite", "punctuation dropped")
do
	local realN = QL.N
	QL.N = function(id, field)
		if id == 103 and field == "maxLevel" then return 20 end
		return realN(id, field)
	end
	local lv, approx = QL.BossLevel(1581, { name = "Pirate Captain" })
	Eq(lv, 20, "the level of the dungeon's creature with that name")
	Eq(approx, false, "from the database")
	QL.N = realN
end

print("dungeonmap: ok")
