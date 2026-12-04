-- The new quest list's data: the tabs and their counts, the sort, the search, the nearby cache.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Quests.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

local ctx = QL.TestContext({ level = 10, log = { [3] = true, [4] = true }, complete = { [4] = true } })
-- what the lists are made of (the real ones need the whole data)
QL.PlayerZone = function() return 14 end
QL.LogQuests = function() return { 4, 3 } end -- ready first
QL.ZoneQuestList = function()
	return {
		{ id = 10, status = "available", xp = 300 }, { id = 11, status = "available", xp = 900 },
		{ id = 3, status = "active", xp = 500 },
	}
end
QL.ZoneQuestRows = function() return { { id = 10, status = "available", level = 8 }, { id = 11, status = "available", level = 12 }, { id = 3, status = "active", level = 5 } } end
local nearCalls = 0
QL.NearbyList = function() nearCalls = nearCalls + 1; return { { id = 12, level = 11, xp = 700 } } end
QL.SearchQuests = function(text) if text == "loop" then return { 11, 12 } end return {} end
QL.QuestDistance = function(id) return ({ [10] = 300, [11] = 100 })[id] end
QL.QuestXPAt = function(id) return ({ [3] = 500, [4] = 40, [10] = 300, [11] = 900, [12] = 700 })[id] end
QL.QuestLevel = function(id) return ({ [3] = 5, [4] = 6, [10] = 8, [11] = 12, [12] = 11 })[id] end

local d = QL.QuestsPageData(ctx, "log", nil, "")
Eq(d.counts.log, 2, "two quests in the log")
Eq(d.counts.available, 2, "two to take here")
Eq(d.counts.nearby, 1, "one close by")
Eq(d.counts.all, 3, "three in the zone")
Eq(d.rows[1].id, 4, "the log lists the ready quest first")
Eq(d.rows[2].id, 3, "then the other")

d = QL.QuestsPageData(ctx, "available", "xp", "")
Eq(d.rows[1].id, 11, "most XP first")
d = QL.QuestsPageData(ctx, "available", "level", "")
Eq(d.rows[1].id, 10, "lowest level first")
d = QL.QuestsPageData(ctx, "available", "near", "")
Eq(d.rows[1].id, 11, "nearest first")
d = QL.QuestsPageData(ctx, "nearby", nil, "")
Eq(d.rows[1].id, 12, "the nearby tab lists the planner's quests")
Eq(d.rows[1].xp, 700, "with their XP")

-- the nearby list is asked rarely
nearCalls = 0
for _ = 1, 5 do QL.QuestsPageData(ctx, "log", nil, "") end
Check(nearCalls <= 1, "the nearby plan is not rebuilt on every draw: " .. nearCalls)

-- a search looks everywhere, whatever the tab
d = QL.QuestsPageData(ctx, "log", nil, "loop")
Eq(d.searching, true, "searching")
Eq(#d.rows, 2, "two matches")
d = QL.QuestsPageData(ctx, "log", nil, "x")
Eq(d.searching, nil, "one letter is not a search")
d = QL.QuestsPageData(ctx, "all", nil, "")
Eq(#d.rows, 3, "everything")

print("quests: ok")
