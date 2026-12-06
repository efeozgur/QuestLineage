-- Zones: map -> area, subzones folded, the zone index, chains of a zone and their progress.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq

-- mapping from QuestieDB's support strings
Eq(QL.AreaForMap(1411), 14, "Durotar's map")
Eq(QL.AreaForMap(1412), 215, "Mulgore's map")
Eq(QL.TopArea(220), 215, "subzone folded into its zone")
Eq(QL.TopArea(14), 14, "a zone is its own top")
Eq(QL.AreaForMap(9999), nil, "unknown map")

-- an unknown map climbs to its parent
C_Map = {
	GetMapInfo = function(id)
		if id == 2000 then return { name = "Valley Cave", parentMapID = 1411 } end
		if id == 1411 then return { name = "Durotar", parentMapID = 1414 } end
		return nil
	end,
	GetBestMapForUnit = function() return 2000 end,
}
Eq(QL.AreaForMap(2000), 14, "cave map climbs to Durotar")
local area, uiMap, name = QL.PlayerZone()
Eq(area, 14, "player area")
Eq(uiMap, 2000, "player map")
Eq(name, "Valley Cave", "player map name")

-- the zone index
QL.BuildIndexNow()
local inDurotar = {}
for _, id in ipairs(QL.ZoneQuests(14)) do inDurotar[id] = true end
Check(inDurotar[1], "quest 1 is in Durotar through its giver")
Check(inDurotar[3] and inDurotar[12], "quests with Durotar as their zone")
Check(not inDurotar[14], "Mulgore quest not in Durotar")
local inMulgore = {}
for _, id in ipairs(QL.ZoneQuests(215)) do inMulgore[id] = true end
Check(inMulgore[14] and inMulgore[15], "subzone quest counted in Mulgore")

-- chains of a zone: the big web and the loop; the lone quest 10 is no chain
local ctx = QL.TestContext()
local chains = QL.ZoneChains(14, ctx)
Eq(#chains, 2, "two chains in Durotar")
local big = chains[1].size > chains[2].size and chains[1] or chains[2]
Eq(big.size, 8, "the web without the Orc quest")
Check(big.head == 1 or big.head == 5, "head is a first-generation quest: " .. tostring(big.head))
Eq(big.minLevel, 2, "lowest level")
Eq(big.maxLevel, 7, "highest level")
Eq(big.ids[1] == 1 or big.ids[1] == 5, true, "ids ordered by generation")
Check(QL.ZoneChains(14, ctx) == chains, "cached")
Eq(#QL.ZoneChains(215, ctx), 1, "one chain in Mulgore")
Eq(#QL.ZoneChains(999, ctx), 0, "nothing in an unknown zone")

-- progress
local p = QL.ChainProgress(big, QL.TestContext())
Eq(p.state, "available", "nothing done yet")
Eq(p.done, 0, "none done")
Eq(p.total, 8, "eight counted")
Check(p.focus == 1 or p.focus == 5, "opens at the first takeable quest")
p = QL.ChainProgress(big, QL.TestContext({ done = { [1] = true }, log = { [2] = true } }))
Eq(p.state, "active", "a quest in the log")
Eq(p.focus, 2, "opens at the quest in the log")
Eq(p.inLog, 1, "one in the log")
local all = {}
for _, id in ipairs(big.ids) do all[id] = true end
all[7] = nil -- closed by 6
p = QL.ChainProgress(big, QL.TestContext({ level = 20, done = all }))
Eq(p.state, "done", "every open quest done (7 closed)")
Eq(p.total, 7, "closed quest not counted")

print("zone: ok")

-- Class quests: a mask naming up to three classes; the warrior's (class bit 1)
QL.ResetData()
QL.BuildIndexNow()
local wq = {}
for _, id in ipairs(QL.ClassQuests(1)) do wq[id] = true end
Check(wq[20] and wq[21] and wq[22], "the warrior's quests")
Check(not wq[23], "a mage quest is not the warrior's")
Check(not wq[24], "a quest open to every class is no class quest")
local cc = QL.ClassChains(QL.TestContext())
Eq(#cc, 2, "a two-quest class chain and a single class quest")
local sizes = {}
for _, e in ipairs(cc) do sizes[e.head] = e.size end
Eq(sizes[20], 2, "Warrior's Trial heads its chain")
Eq(sizes[22], 1, "a single class quest is kept")
Check(QL.ClassChains(QL.TestContext()) == cc, "cached")
Eq(#QL.ClassChains(QL.TestContext({ classFlag = 2 })), 0, "no paladin quests in the fixture")
UnitClass = function() return "Savaşçı", "WARRIOR", 1 end
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
local pc = QL.PlayerClass()
Eq(pc.name, "Savaşçı", "class name from the client")
Eq(pc.color[1], 0.78, "class colour")

-- a zone's level band from its quests
local lo, hi, n = QL.ZoneLevels(14, QL.TestContext())
Check(lo and hi and n, "Durotar has a level band")
Check(lo >= 2 and hi <= 10 and lo <= hi, ("band inside the quest levels: %s-%s"):format(tostring(lo), tostring(hi)))
Check(n >= 8, "counted from its quests: " .. tostring(n))
Eq(QL.ZoneLevels(99999, QL.TestContext()), nil, "no band for a zone without quests")
Eq(QL.ZoneLevels(nil, QL.TestContext()), nil, "no band without a zone")

-- a zone's progress (the zone progress window): the same counts as the Zones tab's
do
	local ctx = QL.TestContext({ level = 10, done = { [1] = true, [2] = true }, log = { [3] = true } })
	local z = QL.ZoneProgress(14, ctx)
	Check(z and z.total > 0, "the fixture zone has quests")
	local o
	for _, e in ipairs(QL.ZoneOverview(ctx)) do if e.area == 14 then o = e end end
	Check(o, "and is in the overview")
	Eq(z.total, o.total, "the same total as the Zones tab")
	Eq(z.done, o.done, "the same done count")
	Eq(z.active, o.active, "the same in-log count")
	Eq(z.available, o.available, "the same to-take count")
	Eq(z.later, o.later, "the same later count")
	Eq(#z.finished, z.done, "every done quest listed")
	Eq(#z.remaining, z.total - z.done, "every other one listed as remaining")
	Eq(z.percent, math.floor(z.done / z.total * 100 + 0.5), "the share in per cent")
	local order = { ready = 1, active = 2, available = 3, toolow = 4, locked = 5 }
	for i = 2, #z.remaining do
		Check((order[z.remaining[i - 1].status] or 9) <= (order[z.remaining[i].status] or 9), "remaining: in the log first, then to take, then later")
	end
	Check(z.xp >= 0 and z.xpMissing >= 0, "XP still to take is counted")
	Eq(QL.ZoneProgress(99999, ctx), nil, "no progress for a zone without quests")
	Check(QL.ZoneProgress(14, ctx) == z, "cached per quest-log state")
end

-- dungeons: the index by dungeon, the overview and one dungeon's rows
do
	Eq(#QL.DungeonQuests(1581), 2, "two quests belong to the Deadmines (by zone, by creature)")
	local inMines = {}
	for _, id in ipairs(QL.DungeonQuests(1581)) do inMines[id] = true end
	Check(inMines[25] and inMines[26], "quests 25 and 26")
	Eq(#QL.DungeonQuests(14), 0, "a field zone has no dungeon quests")
	local ctx = QL.TestContext({ level = 16, done = {}, log = {} })
	local list = QL.DungeonOverview(ctx)
	Eq(#list, 2, "every dungeon is listed, with quests for you or not")
	local d = list[1]
	Eq(d.name, "The Deadmines", "its name")
	Eq(d.kind, "dungeon", "its kind")
	Eq(d.total, 2, "both quests counted")
	Eq(d.minLevel, 18, "band from the quest levels")
	Eq(d.maxLevel, 20, "band top")
	Eq(#d.entrances, 1, "entrance carried along")
	Eq(list[2].name, "Molten Core", "a dungeon without quests comes last")
	Eq(list[2].total, 0, "no quests for you there")
	Check(QL.DungeonOverview(ctx) == list, "cached per context")
	local rows = QL.DungeonQuestRows(1581, ctx)
	Eq(#rows, 2, "both rows")
	Eq(rows[1].id, 25, "lower level first")
	Eq(rows[1].status, "available", "Into the Mines can be taken at 16")
	local low = QL.DungeonQuestRows(1581, QL.TestContext({ level = 15 }))
	Eq(low[1].id, 25, "open quests before ones that are too high")
	Eq(low[2].status, "toolow", "Captain's Orders needs level 16")
end

print("zone (classes): ok")

-- inside and outside a dungeon, and its plan (a small web of its own: 28 -> 29 -> 30)
do
	QL.QUESTS[28] = { zoneOrSort = 14, name = "Mine Rumours", questLevel = 16, requiredLevel = 12 }
	QL.QUESTS[29] = { zoneOrSort = 1581, name = "Deep Trouble", questLevel = 18, requiredLevel = 14, preQuestSingle = { 28 },
		startedBy = { { 104 } }, finishedBy = { { 105 } } }
	QL.QUESTS[30] = { zoneOrSort = 14, name = "Aftermath", questLevel = 19, requiredLevel = 14, preQuestSingle = { 29 } }
	QL.QUESTS[31] = { zoneOrSort = 1581, name = "Lost Lantern", questLevel = 17, requiredLevel = 14, startedBy = { { 105 } }, finishedBy = { { 105 } } }
	QL.NPCS[104] = { name = "Scout", zoneID = 14 }
	QL.NPCS[105] = { name = "Miner Ghost", zoneID = 10029 }
	QL.BuildIndexNow()
	local ctx = QL.TestContext({ level = 18 })
	Eq(QL.StageInDungeon(29, "pickup", 1581), false, "picked up outside")
	Eq(QL.StageInDungeon(29, "turnin", 1581), true, "handed in inside (alternative area)")
	Eq(QL.StageInDungeon(29, "objective", 1581), true, "done inside")
	Eq(QL.StageInDungeon(25, "pickup", 1581), nil, "no giver: unknown")
	local rel = {}
	for _, r in ipairs(QL.DungeonRelated(1581, ctx)) do rel[r.id] = r end
	Eq(rel[29].rel, "dungeon", "its own quest")
	Eq(rel[29].place, "inside", "inside")
	Eq(rel[29].pickupOut, true, "its pick-up is outside")
	Eq(rel[28].rel, "before", "the prerequisite")
	Eq(rel[28].place, "outside", "done outside")
	Eq(rel[30].rel, "after", "what it opens")
	Check(QL.DungeonRelated(1581, ctx) == QL.DungeonRelated(1581, ctx), "cached per context")
	local plan = QL.DungeonPlan(1581, ctx)
	local function list(part)
		local t = {}
		for _, s in ipairs(part) do t[#t + 1] = s.id .. ":" .. s.stage end
		return table.concat(t, ",")
	end
	Eq(list(plan.before):sub(1, 20), "28:pickup,28:turnin,", "outside first: the prerequisite (nothing to do: no objective step)")
	Check(list(plan.before):find("29:pickup", 1, true), "the pick-up outside: " .. list(plan.before))
	Check(list(plan.before):find("25:pickup", 1, true), "a giver not known: outside")
	Check(list(plan.inside):find("29:objective", 1, true) and list(plan.inside):find("31:pickup", 1, true), "inside: " .. list(plan.inside))
	Check(list(plan.after):find("25:turnin", 1, true) and not list(plan.after):find("29:", 1, true), "after: turn-ins outside only: " .. list(plan.after))
	Eq(#plan.steps, #plan.before + #plan.inside + #plan.after, "every step in turn")
	Check(not list(plan.steps):find("30:", 1, true), "what opens after is not planned")
	-- done prerequisite: the quest is open, its prerequisite drops out
	local later = QL.DungeonPlan(1581, QL.TestContext({ level = 18, done = { [28] = true } }))
	Check(not list(later.before):find("28:", 1, true), "a done prerequisite is not planned")
	-- too low for it all
	local low = QL.DungeonPlan(1581, QL.TestContext({ level = 5 }))
	Eq(#low.steps, 0, "nothing to plan at level 5")
	Check(low.tooHigh > 0, "too high counted")
	for _, id in ipairs({ 28, 29, 30, 31 }) do QL.QUESTS[id] = nil end
	QL.NPCS[104], QL.NPCS[105] = nil, nil
	QL.BuildIndexNow()
end

print("zone (dungeons): ok")

-- who a zone belongs to: the starting zones by race, the others by whom their quest givers are friendly to
do
	local savedRace, savedFaction = UnitRace, UnitFactionGroup
	local realStarter, realN, realByZone = QL.QuestStarter, QL.N, QL.index.byZone
	local race, faction = "Orc", "Horde"
	UnitRace = function() return race, race, 2 end
	UnitFactionGroup = function() return faction end
	local text, kind = QL.ZoneOwnerText(14)
	Eq(text, "Orc and Troll zone", "Durotar is the Orc and Troll zone")
	Eq(kind, "race", "its kind is a race")
	Eq(QL.ZoneOwnerText(12), "Human zone", "Elwynn Forest is the Human zone")
	Eq(QL.ZoneOwnerText(85), "Undead zone", "Tirisfal Glades is the Undead zone")
	-- derived: giver NPCs by their friendlyToFaction
	local npcSide = {}
	QL.N = function(id, field) if field == "friendlyToFaction" then return npcSide[id] end return realN(id, field) end
	QL.QuestStarter = function(qid) return { kind = "npc", id = qid, name = "x" } end
	local function zone(area, sides)
		local ids = {}
		for i, side in ipairs(sides) do
			local id = area * 100 + i
			ids[#ids + 1] = id
			npcSide[id] = side
		end
		QL.index.byZone[area] = ids
	end
	zone(9001, { "H", "H", "H", "H", "H", "A", "AH" }) -- Horde (5 of 6 one-sided)
	zone(9002, { "A", "A", "A", "A", "AH" })           -- Alliance
	zone(9003, { "A", "A", "H", "H" })                 -- shared: split
	zone(9004, { "H", "A" })                           -- too little to go on
	Eq(QL.ZoneOwner(9001).faction, "H", "mostly Horde givers: Horde")
	Eq(QL.ZoneOwner(9002).faction, "A", "Alliance givers: Alliance")
	Eq(QL.ZoneOwner(9003).faction, "both", "a split zone is shared")
	Eq(QL.ZoneOwner(9004).faction, "both", "too few givers: shared, never guessed")
	local t, k = QL.ZoneOwnerText(9001)
	Check(t == "Horde" and k == "H", "Horde zone text")
	Eq(QL.ZoneOwnerText(9003), "Shared", "shared zone text")
	-- the rank for an Orc: own race 0, Horde 1, shared 2, Alliance 3
	Eq(QL.ZoneOwnerRank(14), 0, "an Orc: Durotar is his own")
	Eq(QL.ZoneOwnerRank(215), 1, "an Orc: Mulgore is his side's")
	Eq(QL.ZoneOwnerRank(9001), 1, "an Orc: a Horde zone is his side's")
	Eq(QL.ZoneOwnerRank(9003), 2, "an Orc: a shared zone")
	Eq(QL.ZoneOwnerRank(9002), 3, "an Orc: an Alliance zone is the other side's")
	Eq(QL.ZoneOwnerRank(12), 3, "an Orc: Elwynn is the other side's")
	race, faction = "Human", "Alliance"
	Eq(QL.ZoneOwnerRank(12), 0, "a Human: Elwynn is his own")
	Eq(QL.ZoneOwnerRank(1), 1, "a Human: Dun Morogh is his side's")
	Eq(QL.ZoneOwnerRank(14), 3, "a Human: Durotar is the other side's")
	-- no side known: nothing counts as the other side
	UnitFactionGroup = function() return nil end
	Eq(QL.ZoneOwnerRank(14), 2, "side unknown: nothing is the other side's")
	for _, a in ipairs({ 9001, 9002, 9003, 9004 }) do QL.index.byZone[a] = nil end
	QL.N, QL.QuestStarter = realN, realStarter
	UnitRace, UnitFactionGroup = savedRace, savedFaction
end

print("zone (owners): ok")
