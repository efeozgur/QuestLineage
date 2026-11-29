-- Gathering: skill colours, which kinds show, nearby database spots.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Gather.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

-- the game's gathering colours
Eq(QL.GatherDifficulty(50, 65), "red", "below the skill")
Eq(QL.GatherDifficulty(70, 65), "orange", "just opened")
Eq(QL.GatherDifficulty(100, 65), "yellow", "+25")
Eq(QL.GatherDifficulty(120, 65), "green", "+50")
Eq(QL.GatherDifficulty(170, 65), "grey", "+100")
Eq(QL.GatherDifficulty(nil, 65), nil, "skill unknown")

-- which kinds show
local db = { gatherMining = true, gatherHerbs = true, gatherGrey = true, gatherAbove = false, gatherWithout = false }
local kinds = QL.GatherKindsShown({ Mining = 70 }, db)
Check(kinds["Copper Vein"] and kinds["Tin Vein"], "copper and tin for a miner at 70")
Eq(kinds["Copper Vein"].diff, "green", "copper is green at 70")
Check(not kinds["Iron Deposit"], "iron (125) is above the skill: hidden")
Check(not kinds["Peacebloom"], "no herbs without Herbalism")
db.gatherAbove = true
Check(QL.GatherKindsShown({ Mining = 70 }, db)["Iron Deposit"], "shown when asked for")
db.gatherAbove = false
db.gatherGrey = false
Check(not QL.GatherKindsShown({ Mining = 200 }, db)["Copper Vein"], "grey copper hidden when asked")
db.gatherGrey = true
db.gatherWithout = true
Check(QL.GatherKindsShown({}, db)["Peacebloom"], "herbs without the profession when asked")
db.gatherWithout = false
Check(next(QL.GatherKindsShown({}, db)) == nil, "nothing without a gathering profession")
db.gatherMining = false
Check(not QL.GatherKindsShown({ Mining = 70 }, db)["Copper Vein"], "ore veins switched off")

-- nearby spots: the player in Durotar at 50, 40 on a 1000 x 1000 yard map
QL.serviceFaction = "H"
QL.BuildIndexNow()
Check(QL.index.gather and QL.index.gather["Copper Vein"], "the copper vein is indexed")
CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
C_Map = {
	GetBestMapForUnit = function() return 1411 end,
	GetPlayerMapPosition = function() return CreateVector2D(0.5, 0.4) end,
	GetMapWorldSize = function() return 1000, 1000 end,
}
local spots = QL.GatherMapSpots(1411)
Check(#spots >= 2, "Durotar's copper spots are on its map")
local mine = { ["Copper Vein"] = { prof = "Mining", req = 1, skill = 70, diff = "grey" } }
local near = QL.GatherNearby(1411, 0.5, 0.4, 100, mine)
Eq(#near, 1, "one spot within 100 yards")
Check(math.abs(near[1].dist - math.sqrt(5000)) < 0.01, "about 71 yards away")
near = QL.GatherNearby(1411, 0.5, 0.4, 200, mine)
Eq(#near, 2, "two within 200 yards, nearest first")
Check(near[1].dist < near[2].dist, "sorted by distance")
Eq(#QL.GatherNearby(1411, 0.5, 0.4, 200, {}), 0, "nothing when no kind shows")

print("gather: ok")
