-- A quest added to a running route goes where it lengthens the way least (cheapest insertion), and a
-- quest well above your level waits while easier work is left (QL.LevelWait).
local QL = dofile("tests/stubs.lua")
assert(loadfile("Route.lua"))("QuestLineage", QL)
assert(loadfile("Plan.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

-- one map, 1000 x 1000 yards; the player at the west edge, in the middle
CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
C_Map = {
	GetBestMapForUnit = function() return 1 end,
	GetPlayerMapPosition = function() return CreateVector2D(0, 0.5) end,
	GetMapWorldSize = function() return 1000, 1000 end,
}
QL.PlayerPosition = function() return 1, 0, 0.5 end
QL.ProjectToMap = function(map, x, y, to) if map == to then return x, y end end
-- quest -> stage -> spot (map fraction); the current stage per quest
local SPOT = {
	[1] = { pickup = { 0.1, 0.5 }, objective = { 0.2, 0.5 }, turnin = { 0.1, 0.5 } },
	[2] = { pickup = { 0.5, 0.5 }, objective = { 0.6, 0.5 }, turnin = { 0.5, 0.5 } },
	[3] = { pickup = { 0.9, 0.5 }, objective = { 0.95, 0.5 }, turnin = { 0.9, 0.5 } },
	[4] = { pickup = { 0.3, 0.5 }, objective = { 0.35, 0.5 }, turnin = { 0.3, 0.5 } }, -- the one added
}
local STAGE = { [1] = "objective", [2] = "objective", [3] = "objective", [4] = "pickup" }
local LEVEL = { [1] = 10, [2] = 10, [3] = 10, [4] = 10 }
local ctx = QL.TestContext({ level = 10, log = { [1] = true, [2] = true, [3] = true } })
QL.Context = function() return ctx end
QL.QuestLevel = function(id) return LEVEL[id] end
QL.NodeStatus = function(id) return ctx.log[id] and "active" or "available" end
QL.QuestStage = function(id) return STAGE[id] end
local function target(id, stage)
	local s = SPOT[id] and SPOT[id][stage]
	if not s then return nil end
	return { kind = stage, points = { { map = 1, x = s[1], y = s[2] } }, questId = id }
end
QL.QuestTarget = function(id) return target(id, STAGE[id]) end
QL.QuestStageTarget = function(id, stage) return target(id, stage) end
QL.QuestTitle = function(id) return "quest " .. id end
local said = {}
QL.Print = function(msg) said[#said + 1] = msg end
QL.SetArrowTarget = function() end
QL.ArrowQuest = function() end
QL.ClearArrow = function() end
QL.TurninWait = function() return 1 end

-- the pure slot finder: a stop between two others goes between them
local seq = { { { 100, 500 } }, { { 500, 500 } }, { { 900, 500 } } }
Eq(QL.CheapestSlot(seq, { 0, 500 }, { { 300, 500 } }), 2, "between the first and the second")
Eq(QL.CheapestSlot(seq, { 0, 500 }, { { 950, 500 } }), 4, "past the last: at the end")
Eq(QL.CheapestSlot(seq, { 0, 500 }, { { 50, 500 } }), 1, "on the way to the first: first")
Eq(QL.CheapestSlot(seq, { 0, 500 }, { { 300, 500 } }, 3), 3, "never before `from`")
Eq(QL.CheapestSlot({ false, { { 500, 500 } } }, { 0, 500 }, { { 300, 500 } }), 1, "an unmeasured stop is skipped over")

-- your own order: quest 4 lands between 1 and 2, the order kept
QL.StartRoute({ 1, 2, 3 }, true, true)
Check(QL.AddRouteQuest(4), "added")
Eq(table.concat(QL.RouteInfo().order, ","), "1,4,2,3", "own order: 4 between 1 and 2, not at the end")
Check(said[#said]:find("stop 2 of 4", 1, true), "and says where: " .. tostring(said[#said]))
QL.StopRoute()

-- a staged route: quest 4's stages go into the steps, pickup before objective before turn-in
local steps = {
	{ id = 1, stage = "objective" }, { id = 1, stage = "turnin" },
	{ id = 2, stage = "objective" }, { id = 2, stage = "turnin" },
	{ id = 3, stage = "objective" }, { id = 3, stage = "turnin" },
}
QL.StartRoute({ 1, 2, 3 }, true, false, steps)
Check(QL.AddRouteQuest(4), "added to the staged route")
local list, pos = {}, {}
for i, s in ipairs(QL.RouteSteps()) do list[i] = s.id .. s.stage:sub(1, 1); pos[list[i]] = i end
Check(pos["4p"] and pos["4o"] and pos["4t"], "all three stages in the steps: " .. table.concat(list, " "))
Check(pos["4p"] < pos["4o"] and pos["4o"] < pos["4t"], "in their order")
Check(pos["4p"] < pos["2o"], "picked up on the way, before quest 2's work: " .. table.concat(list, " "))
Check(pos["4t"] < #list, "not all at the end")
Eq(QL.RouteInfo().order[2], 4, "the next stop after quest 1 is quest 4")
QL.StopRoute()

-- level waiting: +1 none, +2 x1.5, +3 x2, +4 and up x2.5; turn-ins and unknown levels never
Eq(QL.LevelWait(4, "pickup", { level = 9 }), 1, "+1: a plain stop")
Eq(QL.LevelWait(4, "pickup", { level = 8 }), 1.5, "+2: x1.5")
Eq(QL.LevelWait(4, "objective", { level = 7 }), 2, "+3: x2")
Eq(QL.LevelWait(4, "pickup", { level = 2 }), 2.5, "+8: at most x2.5")
Eq(QL.LevelWait(4, "turnin", { level = 2 }), 1, "a turn-in never")
Eq(QL.LevelWait(99, "pickup", { level = 2 }), 1, "unknown level: never")
QL.DB().routeLevelWait = false
Eq(QL.LevelWait(4, "pickup", { level = 2 }), 1, "the setting off: never")
QL.DB().routeLevelWait = nil

-- in a plan: quest 2 is 3 levels above you and a bit nearer than quest 3: the easy one comes first
SPOT[2].objective, SPOT[3].objective = { 0.4, 0.5 }, { 0.45, 0.5 }
LEVEL[2] = 13
STAGE[1] = nil
local plan = QL.PlanRoute({ 2, 3 }, ctx)
Eq(table.concat(plan.order, ","), "3,2", "the quest 3 levels up waits")
LEVEL[2] = 10
plan = QL.PlanRoute({ 2, 3 }, ctx)
Eq(table.concat(plan.order, ","), "2,3", "at your level: nearest first again")
LEVEL[2] = 13
QL.DB().routeLevelWait = false
plan = QL.PlanRoute({ 2, 3 }, ctx)
Eq(table.concat(plan.order, ","), "2,3", "the setting off: by distance")
QL.DB().routeLevelWait = nil
LEVEL[3] = 13
plan = QL.PlanRoute({ 2, 3 }, ctx)
Eq(table.concat(plan.order, ","), "2,3", "nothing easier left: by distance")

-- added by hand although its creatures are far above you: added, and said so
STAGE[1], LEVEL[2], LEVEL[3] = "objective", 10, 10
QL.MobTooHigh = function(id) if id == 4 then return true, { level = 23, shown = 20, elite = true } end return false end
QL.MobText = function(m) return "Lv " .. m.shown .. (m.elite and " elite" or "") end
QL.StartRoute({ 1, 2, 3 }, true, true)
said = {}
Check(QL.AddRouteQuest(4), "still added")
local warned
for _, m in ipairs(said) do if m:find("Careful", 1, true) and m:find("Lv 20 elite", 1, true) then warned = true end end
Check(warned, "with a warning: " .. table.concat(said, " | "))
QL.StopRoute()

-- seen in game: a quest joined a staged route while your place could not be read; it had no step, so
-- the Steps window said 100% and the route never ended. Now its stages go to the end of the steps.
QL.MobTooHigh = nil
STAGE[4] = "pickup"
QL.StartRoute({ 1, 2, 3 }, true, false, {
	{ id = 1, stage = "objective" }, { id = 1, stage = "turnin" },
	{ id = 2, stage = "objective" }, { id = 2, stage = "turnin" },
	{ id = 3, stage = "objective" }, { id = 3, stage = "turnin" },
})
local oldPos = QL.PlayerPosition
QL.PlayerPosition = function() return nil end
Check(QL.AddRouteQuest(4), "added without a place")
QL.PlayerPosition = oldPos
local four = {}
for _, s in ipairs(QL.RouteSteps()) do if s.id == 4 then four[#four + 1] = s.stage end end
Eq(table.concat(four, ","), "pickup,objective,turnin", "its stages are in the steps all the same")
Eq(QL.HealRouteSteps(), 0, "nothing left to heal")
QL.StopRoute()
-- a route saved in that state (no step for quest 4) is healed
local r = { ids = { 1, 4 }, steps = { { id = 1, stage = "objective" } } }
Eq(QL.HealRouteSteps(r, ctx), 1, "one quest healed")
Eq(#r.steps, 4, "its three stages appended")
Eq(r.steps[2].stage, "pickup", "from the stage it is in now")

-- the slot finder also says how much longer the way gets
local k, extra = QL.CheapestSlot({ { { 100, 500 } }, { { 500, 500 } } }, { 0, 500 }, { { 300, 600 } })
Eq(k, 2, "between the two")
Check(math.abs(extra - (math.sqrt(200^2 + 100^2) * 2 - 400)) < 1e-6, "the way grows by the detour: " .. tostring(extra))

-- does a quest of your log fit the running route? (the Steps window's quests outside the route)
Eq(QL.RouteFit(4, ctx), nil, "no route: nothing to fit")
QL.MapName = function(map) return map == 2 and "Stonetalon" or "Here" end
SPOT[5] = { pickup = { 0.0, 0.0 }, objective = { 0.0, 0.0 }, turnin = { 0.0, 0.0 } } -- 500 yd off the line, behind you
SPOT[6] = { pickup = { 0.3, 0.5 } }
STAGE[5], STAGE[6], LEVEL[5], LEVEL[6] = "pickup", "pickup", 10, 10
local realTarget = QL.QuestTarget
QL.StartRoute({ 1, 2, 3 }, true, false, {
	{ id = 1, stage = "objective" }, { id = 1, stage = "turnin" },
	{ id = 2, stage = "objective" }, { id = 2, stage = "turnin" },
	{ id = 3, stage = "objective" }, { id = 3, stage = "turnin" },
})
local fit = QL.RouteFit(4, ctx)
Eq(fit.verdict, "good", "quest 4 lies on the way")
Check(fit.extra and fit.extra < 50, "it adds almost nothing: " .. tostring(fit.extra))
Check(QL.RouteFitBrief(fit):find("On your way", 1, true), "its line: " .. QL.RouteFitBrief(fit))
fit = QL.RouteFit(5, ctx)
Eq(fit.verdict, "bad", "quest 5 is far off the way")
Check(fit.extra > 800, "about 900 yd more: " .. tostring(fit.extra))
-- level: 4 above with the setting at +3 = bad, 2 above = warn
LEVEL[6] = 14
fit = QL.RouteFit(6, ctx)
Eq(fit.verdict, "bad", "4 levels above with the route setting +3")
Check(QL.RouteFitBrief(fit):find("Lv 14", 1, true), "the line says the level: " .. QL.RouteFitBrief(fit))
LEVEL[6] = 12
QL.Fire("STATE_CHANGED") -- (the cache is dropped with the log)
fit = QL.RouteFit(6, ctx)
Eq(fit.verdict, "warn", "2 above: look first")
LEVEL[6] = 10
-- creatures far above
QL.MobTooHigh = function(id) if id == 6 then return true, { level = 16, shown = 16, elite = true } end return false end
QL.MobText = function(m) return "Lv " .. m.shown .. (m.elite and " elite" or "") end
QL.Fire("STATE_CHANGED")
fit = QL.RouteFit(6, ctx)
Eq(fit.verdict, "bad", "its creatures are too high")
local mobs
for _, r in ipairs(fit.reasons) do if r.key == "mobs" then mobs = r end end
Check(mobs and mobs.text:find("Lv 16 elite", 1, true), "said so: " .. tostring(mobs and mobs.text))
QL.MobTooHigh = nil
-- another map
SPOT[6] = nil
QL.QuestTarget = function(id) if id == 6 then return { kind = "pickup", points = { { map = 2, x = 0.5, y = 0.5 } } } end return realTarget(id) end
QL.Fire("STATE_CHANGED")
fit = QL.RouteFit(6, ctx)
Eq(fit.verdict, "warn", "another zone: look first")
Eq(fit.otherZone, "Stonetalon", "it names the zone")
-- no place at all
QL.QuestTarget = function(id) if id == 6 then return nil end return realTarget(id) end
QL.Fire("STATE_CHANGED")
Eq(QL.RouteFit(6, ctx).verdict, "warn", "no known place: look first")
QL.QuestTarget = realTarget
QL.StopRoute()

-- quests of the route that need a removed quest go with it (they could not be taken): "all" and "parent"
-- links, through others in turn, not those already in your log, not "any" (one of several)
do
	local EDGES = { [1] = { { 2, "all" }, { 3, "any" } }, [2] = { { 4, "parent" } }, [4] = { { 5, "all" } } }
	QL.Dependents = function(id) return EDGES[id] or {} end
	QL.StopRoute()
	local c2 = QL.TestContext({ level = 10, log = { [5] = true } }) -- 5 is held already
	QL.Context = function() return c2 end
	QL.StartRoute({ 1, 2, 3, 4, 5 }, true, true)
	local dep = QL.RouteDependents(1, c2)
	table.sort(dep)
	Eq(table.concat(dep, ","), "2,4", "2 needs 1, 4 needs 2 (a parent link): both; 3 (any) and the held 5 stay")
	Eq(#QL.RouteDependents(3, c2), 0, "nothing needs 3")
	QL.StopRoute()
	Eq(#QL.RouteDependents(1, c2), 0, "no route: nothing")
	QL.Context = function() return ctx end
end

print("routeinsert: ok")
