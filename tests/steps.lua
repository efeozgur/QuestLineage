-- The Steps window's model: the route's steps as stops, the current one, then, no known place, progress.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Steps.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

-- a running route with steps: pick up 10 and 11 at one stop, 10's objective, hand both in, then 12's
-- objective that nobody knows a place for
local routeOn = true
local steps = {
	{ id = 10, stage = "pickup", stop = 1 }, { id = 11, stage = "pickup", stop = 1 },
	{ id = 10, stage = "objective", stop = 2 },
	{ id = 10, stage = "turnin", stop = 3 }, { id = 11, stage = "turnin", stop = 3 },
	{ id = 12, stage = "objective", stop = 4 },
}
local stageNow = { [10] = "objective", [11] = "pickup", [12] = "objective" }
QL.RouteActive = function() return routeOn end
QL.RouteInfo = function() return { index = 1, total = 3, order = { 11, 10, 12 } } end
QL.RouteSteps = function() return steps end
QL.RouteName = function() return "Route 1 · Durotar" end
QL.QuestStage = function(id) return stageNow[id] end
QL.QuestLevel = function(id) return ({ [10] = 10, [11] = 12, [12] = 11 })[id] end
QL.MapName = function(map) return map == 1 and "Durotar" or nil end
QL.WhoNames = function(label) return label end
-- quest 12's work is 80 yd from where you stand (the Locate of a target that carries its quest)
local NEAR = { [12] = 80 }
QL.QuestTarget = function(id)
	if id == 12 then return { kind = "objective", points = { { map = 1, x = 0.4, y = 0.5 } }, questId = 12 } end
end
QL.Locate = function(t)
	if t and t.questId and NEAR[t.questId] then return { dist = NEAR[t.questId] } end
	return nil
end
local offRoute = false
QL.RouteOff = function() return offRoute end
QL.QuestStageTarget = function(id, stage)
	if id == 12 and stage == "objective" then return nil end -- the database knows no place
	local who = ({ [10] = "Bob", [11] = "Alice", [12] = "Boars", [20] = "Carl", [21] = "Dora" })[id]
	return { kind = stage, label = stage .. ": " .. who, who = who, points = { { map = 1, x = 0.4, y = 0.5 } } }
end
QL.QuestsForecast = function() return { xp = 1200, unknown = 1, gain = { levels = 0.4, level = 10, frac = 0.4 } } end
QL.ObjectiveRows = function(id)
	if id == 10 then return { { text = "Bob questioned", done = true }, { text = "Boar Ribs: 2/5", done = false, have = 2, need = 5 } } end
	return {}
end
QL.DB().newUI = true
local ctx = QL.TestContext({ level = 10, log = { [10] = true, [11] = true, [12] = true } })

local m = QL.StepModel(ctx)
Check(m ~= nil, "a model for a running route")
Eq(m.title, "Route 1 · Durotar", "the route's name")
Eq(m.band, "10-12", "the level band of its quests")
Eq(m.total, 4, "four stops")
Eq(m.current, 1, "11 is not picked up yet: the first stop is the current one")
Eq(#m.stop.steps, 2, "two steps at that stop")
Eq(m.stop.steps[1].done, true, "10's pick-up is done (it is past that stage)")
Eq(m.stop.steps[2].done, false, "11's is not")
Eq(m.stop.zone, "Durotar", "its zone")
Check(m.stop.person == "Alice", "the person for the step still to do (11): " .. tostring(m.stop.person))
Check(m.stop.steps[2].text:find("Loop A", 1, true), "a line names the quest: " .. m.stop.steps[2].text)

-- then, and what has no known place
Eq(#m.thenList, 3, "three stops come then")
Eq(m.more, 0, "none beyond")
Eq(#m.todo, 1, "one step has no known place")
Eq(m.todo[1].id, 12, "quest 12's objective")
Eq(m.stops[4].known, false, "said unknown, not guessed")
Eq(m.progress.total, 6, "six steps in all")
Eq(m.progress.done, 1, "one done")
Check(math.abs(m.progress.fraction - 1 / 6) < 1e-9, "a sixth of the way")
Eq(m.pace, "When done: ~Lv 10.4", "the level when the route is done")
Eq(m.paceNote, "(estimate, some XP unknown)", "said to be an estimate, some XP unknown")

-- the next stop, the note when the route leaves the zone, the log's quests the route does not take
Eq(m.next and m.next.index, 2, "the next stop is the second")
Eq(m.note, nil, "the same zone: no note")
local logCtx = QL.TestContext({ level = 10, log = { [10] = true, [11] = true, [12] = true, [2] = true, [3] = true }, complete = { [3] = true } })
local lm = QL.StepModel(logCtx)
Eq(#lm.outside, 1, "quest 2 is in the log but not in the route")
Eq(lm.outside[1].id, 2, "quest 2")
Eq(#lm.elsewhere, 1, "quest 3 is ready to hand in outside the route")
Eq(lm.elsewhere[1].id, 3, "quest 3")
Eq(#m.outside, 0, "every logged quest in the route: none outside")

-- a step ticked by hand counts as done (for this route only); unticked it is open again
local removed
QL.RemoveRouteQuest = function(id) removed = id end
QL.Context = function() return ctx end
QL.StepsTick(11, "pickup", true)
m = QL.StepModel(ctx)
Eq(m.stops[1].steps[2].done, true, "ticked: done")
Eq(m.stops[1].steps[2].ticked, true, "marked as done by hand")
Eq(m.stops[1].doneCount, 2, "both steps of the stop are done")
Eq(m.current, 2, "the next stop is the current one")
Eq(removed, nil, "11 still has its hand-in in the route: the route keeps it")
QL.StepsTick(11, "turnin", true)
Eq(removed, 11, "every step of 11 ticked: the route lets it go")
QL.StepsTick(11, "pickup", false)
QL.StepsTick(11, "turnin", false)
m = QL.StepModel(ctx)
Eq(m.stops[1].steps[2].done, false, "unticked: open again")
QL.RouteName = function() return "Route 2" end
QL.StepsTick(11, "pickup", true)
QL.RouteName = function() return "Route 1 · Durotar" end
Eq(QL.StepTicked(11, "pickup"), false, "ticks belong to the route they were made on")
QL.RemoveRouteQuest = nil

-- close by: another logged quest's work within reach is offered while you are here
Eq(#m.nearby, 1, "one other quest has work close by")
Eq(m.nearby[1].id, 12, "quest 12")
Eq(m.nearby[1].dist, 80, "80 yd away")
Eq(m.off, false, "on the route")
NEAR[12] = 500
m = QL.StepModel(ctx)
Eq(#m.nearby, 0, "too far to offer")
NEAR[12] = 80
offRoute = true
Eq(QL.StepModel(ctx).off, true, "off the route: the window can offer the way back")
offRoute = false

-- the work under an objective step, with its counters
m = QL.StepModel(ctx)
Eq(m.stops[2].steps[1].objectives ~= nil, true, "an objective step lists its work")
Eq(#m.stops[2].steps[1].objectives, 2, "two objectives")
Eq(m.stops[2].person, QL.QuestTitle(10), "a work stop is headed by the quest's name, not a creature")
Eq(m.stops[2].steps[1].objectives[2].text, "Boar Ribs", "the words without the counter")
Eq(m.stops[2].steps[1].objectives[2].have, 2, "its count")
Eq(m.stops[2].steps[1].objectives[2].need, 5, "and what is needed")
Eq(m.stops[2].steps[1].objectives[1].need, nil, "an uncounted one has no counter")
Eq(m.stops[2].steps[1].objectives[1].done, true, "a done one marked")
Eq(m.stops[1].steps[1].objectives, nil, "a pick-up step has none")
Eq(#m.thenAll, 3, "thenAll holds every stop to come")

-- 11 is picked up: the stop is done and the next one is current
stageNow[11] = "objective"
m = QL.StepModel(ctx)
Eq(m.current, 2, "the pick-up stop is done: the objective stop is the current one")
Eq(m.progress.done, 2, "two steps done")
Eq(#m.thenList, 2, "two stops then")

-- everything but the last: the last stop stays current
stageNow = { [10] = nil, [11] = nil, [12] = "objective" }
m = QL.StepModel(ctx)
Eq(m.current, 4, "only quest 12 is left")
Eq(#m.thenList, 0, "nothing then")

-- without steps (plain ticks): one stop per quest at the stage it is in now
stageNow = { [10] = "objective", [11] = "pickup", [12] = "objective" }
QL.RouteSteps = function() return nil end
m = QL.StepModel(ctx)
Eq(m.total, 3, "one stop per quest")
Eq(m.stops[1].steps[1].id, 11, "in the route's order")
Eq(m.stops[1].steps[1].stage, "pickup", "at its current stage")

-- close by also lists quests you can take here (replaced: the real one builds a plan)
local realAvail = QL.StepsAvailableNearby
QL.StepsAvailableNearby = function() return { { id = 20, dist = 120, level = 12 } } end
steps = {
	{ id = 10, stage = "pickup", stop = 1 }, { id = 11, stage = "pickup", stop = 1 },
	{ id = 10, stage = "objective", stop = 2 }, { id = 10, stage = "turnin", stop = 3 }, { id = 11, stage = "turnin", stop = 3 },
	{ id = 12, stage = "objective", stop = 4 },
}
QL.RouteSteps = function() return steps end
stageNow = { [10] = "objective", [11] = "pickup", [12] = "objective" }
m = QL.StepModel(ctx)
local last = m.nearby[#m.nearby]
Eq(last.id, 20, "a quest to take here is offered too")
Eq(last.pickup, true, "marked as one to pick up")
Eq(last.dist, 120, "with its distance")
QL.StepsAvailableNearby = function() return {} end
Eq(QL.StepModel(ctx).nearby[#QL.StepModel(ctx).nearby].pickup, nil, "none to take: only work")
QL.StepsAvailableNearby = realAvail

-- no route: the new interface shows the current quest as one stop, or an empty window
routeOn = false
QL.CurrentQuest = function() return 10 end
m = QL.StepModel(ctx)
Eq(m.idle, true, "no route: the idle window")
Eq(m.title, "No guide running", "it says no guide runs")
Eq(m.total, 1, "the current quest is its one stop")
Eq(m.stops[1].steps[1].id, 10, "quest 10")
Eq(#m.thenList, 0, "nothing comes then")
QL.CurrentQuest = function() return nil end
m = QL.StepModel(ctx)
Eq(m.empty, true, "no quest either: an empty window")
Eq(m.total, 0, "no stops")
Eq(m.stop, nil, "no stop")
Eq(m.progress, nil, "no progress bar")
routeOn = true
Eq(QL.StepsActive(), true, "the window always stands in for the quest window")

-- seen in game: the route re-ordered itself (a hand-in waits while other work is near), so the arrow
-- led to a pick-up while the window still showed the hand-in. The window follows the route's order.
do
	local savedSteps, savedInfo, savedStage = QL.RouteSteps, QL.RouteInfo, {}
	for k, v in pairs(stageNow) do savedStage[k] = v end
	-- quests 20 (ready to hand in) and 21 (to pick up); the plan had 20's hand-in first
	local st = {
		{ id = 20, stage = "turnin", stop = 1 }, { id = 21, stage = "pickup", stop = 2 },
		{ id = 21, stage = "objective", stop = 3 }, { id = 21, stage = "turnin", stop = 4 },
	}
	stageNow[20], stageNow[21] = "turnin", "pickup"
	QL.RouteSteps = function() return st end
	QL.RouteInfo = function() return { index = 1, total = 2, order = { 21, 20 } } end -- the arrow: pick up 21 first
	QL.QuestLevel = function(id) return 10 end
	local m2 = QL.StepModel(ctx)
	Eq(m2.stops[2].steps[1].id, 20, "the hand-in stop is second now")
	Eq(m2.stop.lead.id, 21, "the current stop is the pick-up of quest 21, where the arrow goes")
	Eq(m2.stop.lead.stage, "pickup", "a pick-up, not the hand-in")
	Eq(m2.stop.verb, "pickup", "its words say Pick up")
	Eq(m2.next and m2.thenAll[1].index, 2, "the hand-in comes after it")
	-- the plan's own order (nothing re-ordered): as before
	QL.RouteInfo = function() return { index = 1, total = 2, order = { 20, 21 } } end
	m2 = QL.StepModel(ctx)
	Eq(m2.stop.lead.id, 20, "the plan's order: the hand-in first")
	-- stops with only later steps keep their places (21's hand-in stays last)
	local last = m2.stops[#m2.stops]
	Eq(last.steps[1].id, 21, "quest 21's later stops stay behind")
	Eq(last.steps[1].stage, "turnin", "its hand-in last")
	-- a done stop stays first
	stageNow[20] = nil
	QL.RouteInfo = function() return { index = 1, total = 2, order = { 21 } } end
	m2 = QL.StepModel(ctx)
	Eq(m2.stops[1].done, true, "a finished stop stays first")
	Eq(m2.stop.lead.id, 21, "and the open one is the arrow's quest")
	QL.RouteSteps, QL.RouteInfo = savedSteps, savedInfo
	for k in pairs(stageNow) do stageNow[k] = savedStage[k] end
	stageNow[20], stageNow[21] = nil, nil
end

print("steps: ok")
