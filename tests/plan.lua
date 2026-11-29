-- The adventure plan: quests split into stages, every stage after the one before it, nearest first;
-- same-place stages share a stop; unknown spots listed apart; then the route follows the stages.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Route.lua"))("QuestLineage", QL)
assert(loadfile("Plan.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

-- one map, world yards = map coordinates x 1000; the player at the origin
CreateVector2D = function(x, y) return { x = x, y = y } end
QL.PlayerPosition = function() return 1, 0, 0 end
QL.WorldPoint = function(map, x, y) if map == 1 then return 1, x * 1000, y * 1000 end return 2, x, y end
local function at(...)
	local pts = {}
	for _, p in ipairs({ ... }) do pts[#pts + 1] = { map = p[3] or 1, x = p[1] / 1000, y = p[2] / 1000 } end
	return pts
end
-- quest -> stage -> spots (yards); nil = the database has none
local SPOTS = {
	[10] = { pickup = at({ 100, 0 }), objective = at({ 300, 0 }), turnin = at({ 100, 0 }) },
	[11] = { pickup = at({ 105, 0 }), objective = at({ 320, 0 }), turnin = at({ 102, 0 }) },
	[12] = { objective = at({ 600, 0 }), turnin = at({ 650, 0 }) },        -- in the log
	[13] = { pickup = at({ 120, 0 }), objective = at({ 130, 0 }), turnin = at({ 120, 0 }) }, -- too high
	[14] = { objective = at({ 900, 0 }), turnin = {} },                     -- in the log, finisher unknown
	[15] = { pickup = {}, objective = at({ 50, 0 }), turnin = at({ 50, 0 }) }, -- giver unknown: not suggested
}
local LEVEL = { [10] = 10, [11] = 11, [12] = 10, [13] = 20, [14] = 9, [15] = 10 }
local status = { [10] = "available", [11] = "available", [12] = "active", [13] = "available", [14] = "active", [15] = "available" }
QL.NodeStatus = function(id) return status[id] or "locked" end
QL.QuestLevel = function(id) return LEVEL[id] end
QL.QuestStageTarget = function(id, stage)
	local pts = SPOTS[id] and SPOTS[id][stage]
	if not pts then return nil end
	return { kind = stage, label = stage .. " " .. id, points = pts }
end
QL.QuestTarget = function(id, ctx)
	local s = (ctx.complete and ctx.complete[id]) and "turnin" or (status[id] == "available" and "pickup" or "objective")
	return QL.QuestStageTarget(id, s) or QL.QuestStageTarget(id, "turnin")
end
QL.PlayerZone = function() return 5 end
QL.ZoneQuestList = function()
	local out = {}
	for id, s in pairs(status) do out[#out + 1] = { id = id, status = s } end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end
local ctx = QL.TestContext({ level = 10, log = { [12] = true, [14] = true }, complete = {} })

local plan = QL.BuildGuidePlan(ctx, { available = true })
local function stopText(stop)
	local parts = {}
	for _, s in ipairs(stop.steps) do parts[#parts + 1] = s.stage .. s.id end
	table.sort(parts)
	return table.concat(parts, "+")
end
local lines = {}
for i, stop in ipairs(plan.stops) do lines[i] = stopText(stop) end
print("plan: " .. table.concat(lines, " | "))
Eq(lines[1], "pickup10+pickup11", "both quests are picked up at one giver")
Eq(lines[2], "objective10+objective11", "their objectives share an area")
Eq(lines[3], "turnin10+turnin11", "and are handed in together on the way back")
Eq(lines[4], "objective12", "then the logged quest's objective")
Eq(lines[5], "turnin12", "its turn-in after it")
Eq(lines[6], "objective14", "the far one last")
Eq(#plan.stops, 6, "six stops")
local unplaced = {}
for _, u in ipairs(plan.unplaced) do unplaced[#unplaced + 1] = u.stage .. u.id .. ":" .. u.why end
Eq(table.concat(unplaced, ","), "turnin14:unknown", "an unknown finisher is listed apart, not guessed")
for _, stop in ipairs(plan.stops) do
	for _, s in ipairs(stop.steps) do
		Check(s.id ~= 13, "a quest 10 levels above you is not suggested")
		Check(s.id ~= 15, "a quest whose giver is unknown is not suggested")
	end
end
Eq(plan.info[10].logged, false, "reasons: 10 is not taken yet")
Eq(plan.info[12].logged, true, "reasons: 12 is in your log")
Eq(plan.info[10].level, 10, "reasons: its level")
Check(math.abs(plan.stops[1].dist - 100) < 1e-6, "first leg 100 yd (straight line)")

-- without unaccepted quests: only the log
-- the level setting (Options, Route page): quest 13 is 10 levels above you
local function plans13(p)
	for _, stop in ipairs(p.stops) do for _, st in ipairs(stop.steps) do if st.id == 13 then return true end end end
	return false
end
QL.DB().planLevelAbove = 10
Eq(plans13(QL.BuildGuidePlan(ctx, { available = true })), true, "planLevelAbove 10 lets a quest 10 levels above in")
QL.DB().planLevelAbove = 3
Eq(plans13(QL.BuildGuidePlan(ctx, { available = true })), false, "back to 3 leaves it out")
QL.DB().planQuests = 1
Eq(#QL.BuildGuidePlan(ctx, { available = true }).quests, 1, "planQuests limits the plan")
QL.DB().planQuests = nil
QL.DB().planLevelAbove = nil
local logOnly = QL.BuildGuidePlan(ctx, { available = false })
Eq(stopText(logOnly.stops[1]), "objective12", "log only: starts at the logged quest")

-- moving: a turn-in cannot go before its pickup; a stop of another quest can move
Eq(QL.GuidePlanCanMove(plan, 3, 1), false, "turn-ins cannot go before their pickup")
Eq(QL.GuidePlanCanMove(plan, 4, 1), true, "quest 12's objective may go first")
Check(QL.GuidePlanMove(plan, 4, 1), "moved")
Eq(stopText(plan.stops[1]), "objective12", "now first")
Check(math.abs(plan.stops[1].dist - 600) < 1e-6, "legs measured again: 600 yd")
Eq(QL.GuidePlanCanMove(plan, 1, 6), false, "its objective cannot go after its own turn-in")

-- removing a quest takes every stage of it; the quest stays in the log
QL.GuidePlanRemove(plan, 11)
for _, stop in ipairs(plan.stops) do for _, s in ipairs(stop.steps) do Check(s.id ~= 11, "11 gone from every stop") end end
Eq(#plan.stops, 6, "its shared stops stay for quest 10")
Check(ctx.log[12], "removing from the plan never touches the log")

-- the route follows the stages: pick up both, then 12's objective once both are taken...
local fresh = QL.BuildGuidePlan(ctx, { available = true })
local steps = QL.GuidePlanSteps(fresh)
QL.PlanRoute = function(ids) return { order = ids, legs = {}, spots = {}, total = 0, unplaced = {} } end
QL.Context = function() return ctx end
QL.Print = function() end
QL.StartRoute(fresh.quests, true, nil, steps)
local info = QL.RouteInfo()
Eq(info.order[1], 10, "route starts with the first pickup")
-- quests 10 and 11 taken: their objectives are next, before 12's
status[10], status[11] = "active", "active"
ctx.log[10], ctx.log[11] = true, true
QL.Fire("STATE_CHANGED")
info = QL.RouteInfo()
Eq(info.order[1], 10, "objective 10 next")
Eq(info.order[2], 11, "objective 11 with it")
-- both objectives done: the turn-ins come before quest 12 (as planned)
ctx.complete[10], ctx.complete[11] = true, true
status[10], status[11] = "ready", "ready"
QL.Fire("STATE_CHANGED")
info = QL.RouteInfo()
Eq(info.order[3], 12, "quest 12 after both turn-ins")
-- reordering by hand drops the staged order
QL.MoveRouteQuest(12, -2)
Eq(QL.RouteInfo().order[1], 12, "your own order wins")
QL.StopRoute()
print("plan: ok")
