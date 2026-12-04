-- The chain page's data: tabs and counts, search, sort, the steps and the "next" line.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Chains.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

local ctx = QL.TestContext({ level = 20 })
QL.PlayerZone = function() return 14 end
local names = { [1] = "Alpha", [2] = "Bravo", [3] = "Charlie", [10] = "Delta", [11] = "Echo", [20] = "Foxtrot" }
QL.QuestTitle = function(id) return names[id] or ("Quest " .. id) end
QL.QuestLevel = function(id) return ({ [1] = 5, [2] = 6, [3] = 7, [10] = 20, [11] = 21, [20] = 30 })[id] end
local status = { [1] = "done", [2] = "active", [3] = "locked", [10] = "available", [11] = "locked", [20] = "toolow" }
QL.NodeStatus = function(id) return status[id] or "locked" end
QL.QuestExists = function() return true end
QL.ChainXP = function(ids)
	local rem = 0
	for _, id in ipairs(ids) do if status[id] ~= "done" then rem = rem + 100 * #ids end end
	return { remaining = rem, done = 0, unknown = 0 }
end
QL.ZoneChains = function()
	return {
		{ head = 1, ids = { 1, 2, 3 }, size = 3, minLevel = 5, maxLevel = 7 },
		{ head = 10, ids = { 10, 11 }, size = 2, minLevel = 20, maxLevel = 21 },
		{ head = 20, ids = { 20 }, size = 1, minLevel = 30, maxLevel = 30 },
	}
end
QL.ChainProgress = function(e)
	if e.head == 1 then return { done = 1, inLog = 1, total = 3, state = "active", focus = 2 } end
	if e.head == 10 then return { done = 0, inLog = 0, total = 2, state = "available", focus = 10 } end
	return { done = 0, inLog = 0, total = 1, state = "toolow", focus = 20 }
end
QL.BuildChain = function(head)
	if head == 1 then return { layers = { { 1 }, { 2 }, { 3 } }, order = { 1, 2, 3 }, total = 3, doneCount = 1 } end
	if head == 10 then return { layers = { { 10 }, { 11 } }, order = { 10, 11 }, total = 2, doneCount = 0 } end
	return nil -- no tree: the steps fall back to the quests by level
end

local d = QL.ChainsPageData(ctx, "zone", "all", nil, "")
Eq(d.counts.all, 3, "three chains")
Eq(d.counts.active, 1, "one in progress")
Eq(d.counts.available, 1, "one available")
Eq(d.counts.done, 0, "none finished")
Eq(d.rows[1].entry.head, 1, "in progress comes first")
Eq(d.rows[3].entry.head, 20, "too low last")
Eq(#QL.ChainsPageData(ctx, "zone", "active", nil, "").rows, 1, "the In progress tab")
Eq(QL.ChainsPageData(ctx, "zone", "available", nil, "").rows[1].entry.head, 10, "the Available tab")
Eq(#QL.ChainsPageData(ctx, "zone", "done", nil, "").rows, 0, "the Finished tab is empty")

-- sort by XP: the chain with more left first; level: the lowest first
d = QL.ChainsPageData(ctx, "zone", "all", "level", "")
Eq(d.rows[1].entry.head, 1, "lowest level first")
-- a search through the quests' titles
d = QL.ChainsPageData(ctx, "zone", "all", nil, "echo")
Eq(#d.rows, 1, "a search finds the chain by a later quest")
Eq(d.rows[1].entry.head, 10, "it is the right chain")

-- the steps
local steps = QL.ChainSteps({ head = 1, ids = { 1, 2, 3 } }, ctx)
Eq(#steps, 3, "one step per generation")
Eq(steps[1].status, "done", "the first is done")
Eq(steps[2].status, "active", "the second is in the log")
Eq(steps[3].status, "locked", "the third is locked")
local solo = QL.ChainSteps({ head = 20, ids = { 20 } }, ctx)
Eq(#solo, 1, "no tree: one step per quest")
Check(QL.ChainSteps({ head = 1, ids = { 1, 2, 3 } }, ctx) == steps, "cached per context")

-- the next line
local p = { state = "available", focus = 10 }
QL.QuestTarget = function() return { label = "Pick up: Old Ben", points = { { map = 1, x = 0.5, y = 0.5 } } } end
QL.MapName = function() return "Mulgore" end
QL.DistanceText = function() return "300 yd" end
local nxt = QL.ChainNext({ head = 10, ids = { 10, 11 } }, p, ctx)
Check(nxt.text:find("Delta", 1, true) and nxt.text:find("Old Ben", 1, true) and nxt.text:find("Mulgore", 1, true) and nxt.text:find("300 yd", 1, true),
	"the next line names the quest, person, zone and distance: " .. nxt.text)
Check(not nxt.text:find("Pick up", 1, true), "the verb in front of the person is dropped")
Eq(QL.ChainNext({ head = 1 }, { state = "done" }, ctx).text, "Chain complete", "a finished chain says so")
Check(QL.ChainNext({ head = 20 }, { state = "toolow", focus = 20 }, ctx).text:find("Level too low", 1, true), "too low says so")
print("chains: ok")
