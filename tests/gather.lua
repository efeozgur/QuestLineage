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

-- the profession as the game gives it: a folded header hides Herbalism, and a spell proves it
do
	local fold = true
	local lines = {
		{ "Professions", true, false, 0 }, { "Herbalism", false, nil, 12 }, { "Skinning", false, nil, 40 },
	}
	local function shown()
		if fold then return { lines[1] } end
		return lines
	end
	GetNumSkillLines = function() return #shown() end
	GetSkillLineInfo = function(i) local l = shown()[i]; local expanded = true; if fold then expanded = false end; return l[1], l[2], expanded, l[4] end
	local opened, closed = 0, 0
	ExpandSkillHeader = function() opened = opened + 1; fold = false end
	CollapseSkillHeader = function() closed = closed + 1; fold = true end
	GetTime = function() return 5000 end
	QL.readingSkills = nil
	local ranks = QL.ProfessionRanks()
	Eq(ranks.Herbalism, 12, "Herbalism found under a folded header")
	Check(opened == 1 and closed == 1 and fold, "the header was opened for the read and folded again")
	Check(not QL.readingSkills, "the guard is off again")
	-- read again within a minute: no second opening
	opened = 0
	GetTime = function() return 5010 end
	QL.ProfessionRanks()
	Eq(opened, 0, "not opened again within a minute")
	-- a spell proves the profession when the list lacks it
	lines = { { "Professions", true, true, 0 } }
	fold = false
	GetTime = function() return 6000 end
	IsPlayerSpell = function(id) return id == 2366 end
	ranks = QL.ProfessionRanks()
	Check(ranks.Herbalism == nil and ranks._spell and ranks._spell.Herbalism, "known by its spell, skill unknown")
	Check(QL.GatherKindsShown(ranks, { gatherMining = true, gatherHerbs = true, gatherGrey = true, gatherAbove = false })["Peacebloom"], "herbs show unjudged when only the spell is known")
	Check(not QL.GatherKindsShown(ranks, { gatherMining = true, gatherHerbs = true })["Copper Vein"], "no ore: no Mining spell")
	IsPlayerSpell = nil
	-- skill 1: Peacebloom shows, Mageroyal (50) is red and hidden until "above my skill" is on
	lines = { { "Herbalism", false, nil, 1 } }
	local k = QL.GatherKindsShown({ Herbalism = 1 }, { gatherHerbs = true, gatherGrey = true, gatherAbove = false })
	Check(k["Peacebloom"] and not k["Mageroyal"], "skill 1: the first herbs only")
	k = QL.GatherKindsShown({ Herbalism = 1 }, { gatherHerbs = true, gatherGrey = true, gatherAbove = true })
	Check(k["Mageroyal"], "above my skill on: the red ones too")
	-- the check prints what it read and what shows
	GetNumSkillLines, GetSkillLineInfo, ExpandSkillHeader, CollapseSkillHeader = nil, nil, nil, nil
	local out = {}
	local realChat = QL.Chat
	QL.Chat = function(m) out[#out + 1] = tostring(m) end
	QL.GatherDebug("ot")
	QL.Chat = realChat
	local text = table.concat(out, " | ")
	Check(text:find("skill list:", 1, true) and text:find("read as:", 1, true) and text:find("shown now:", 1, true), "the check says what it read and what shows: " .. text:sub(1, 200))
end

print("gather: ok")
