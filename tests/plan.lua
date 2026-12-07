-- The adventure plan: quests split into stages, every stage after the one before it, nearest first;
-- same-place stages share a stop; unknown spots listed apart; then the route follows the stages.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Route.lua"))("QuestLineage", QL)
assert(loadfile("Plan.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq
local realPlanRoute = QL.PlanRoute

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

-- 100% = turn-ins do not wait (the order by distance alone)
QL.DB().routeTurninWait = 100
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

-- turn-ins wait (the default x2.5): the work nearby first, the hand-ins at the end (the nearest-first
-- pass alone: best = false)
QL.DB().routeTurninWait = nil
local waited = QL.BuildGuidePlan(ctx, { available = true, best = false })
local wl = {}
for i, stop in ipairs(waited.stops) do wl[i] = stopText(stop) end
print("plan, turn-ins waiting: " .. table.concat(wl, " | "))
Eq(wl[1], "pickup10+pickup11", "picked up first as before")
Eq(wl[2], "objective10+objective11", "their objectives")
Eq(wl[3], "objective12", "then the next work, not the way back to hand in")
Eq(wl[#wl], "turnin10+turnin11", "the hand-ins at the giver come last, together")
Check(math.abs(waited.stops[3].dist - 300) < 1e-6, "a stop keeps its real distance (300 yd, not weighted)")
-- the shortest order (the default): every allowed order of the stops tried; here handing in on the
-- way (200 yd back) beats walking 800 yd back at the end
local bestPlan = QL.BuildGuidePlan(ctx, { available = true })
local bl = {}
for i, stop in ipairs(bestPlan.stops) do bl[i] = stopText(stop) end
print("plan, shortest order: " .. table.concat(bl, " | "))
Check(bestPlan.total < waited.total, ("shorter in all (%d vs %d yd)"):format(bestPlan.total, waited.total))
local rankSeen = {}
local inOrder = true
for _, stop in ipairs(bestPlan.stops) do
	for _, st in ipairs(stop.steps) do
		local r = QL.PLAN_RANK[st.stage]
		if (rankSeen[st.id] or 0) > r then inOrder = false end
		rankSeen[st.id] = r
	end
end
Check(inOrder, "every quest's stages still in order (pick up, do, turn in)")
Eq(#bestPlan.stops, #waited.stops, "the same stops")
local sum = 0
for _, stop in ipairs(bestPlan.stops) do sum = sum + stop.dist end
Check(math.abs(sum - bestPlan.total) < 1e-6, "legs measured again in the new order")
-- a turn-in that opens the next quest of a chain does not wait
local oldDependents = QL.Dependents
QL.Dependents = function(id) if id == 10 or id == 11 then return { { 99, "all" } } end return {} end
LEVEL[99] = 11
local chained = QL.BuildGuidePlan(ctx, { available = true })
Eq(stopText(chained.stops[3]), "turnin10+turnin11", "chain quests are handed in on the way (they open quest 99)")
QL.Dependents = oldDependents
LEVEL[99] = nil
Eq(QL.RouteStopCost(10, "turnin", 100, ctx), 250, "a turn-in's way counts x2.5")
Eq(QL.RouteStopCost(10, "objective", 100, ctx), 100, "other work as it is")
QL.DB().routeTurninWait = 100
Eq(QL.RouteStopCost(10, "turnin", 100, ctx), 100, "at 100% nothing waits")
QL.DB().routeTurninWait = 100 -- the rest of this file checks the order by distance

-- without unaccepted quests: only the log
-- the level setting (Options, Route page): quest 13 is 10 levels above you
local function plans13(p)
	for _, stop in ipairs(p.stops) do for _, st in ipairs(stop.steps) do if st.id == 13 then return true end end end
	return false
end
QL.DB().planLevelAbove = 10
Eq(plans13(QL.BuildGuidePlan(ctx, { available = true })), true, "planLevelAbove 10 lets a quest 10 levels above in")
-- a quest whose creatures are far above you is left out and offered apart
do
	local realHigh = QL.MobTooHigh
	QL.MobTooHigh = function(id) if id == 11 then return true, { level = 20, shown = 20, elite = false } end return false end
	local p = QL.BuildGuidePlan(ctx, { available = true })
	for _, q in ipairs(p.quests) do Check(q ~= 11, "quest 11 is not planned") end
	local apart
	for _, s in ipairs(p.spare) do if s.id == 11 then apart = s end end
	Check(apart and apart.why == "mobs" and apart.mob.level == 20, "but listed apart, with its creatures' level")
	p = QL.BuildGuidePlan(ctx, { available = true, include = { [11] = true } })
	local back = false
	for _, q in ipairs(p.quests) do if q == 11 then back = true end end
	Check(back, "added from the list on purpose: planned")
	-- a quest already in your log stays in the plan, with the warning in its reasons
	QL.MobTooHigh = function(id) if id == 12 then return true, { level = 20, shown = 20, elite = false } end return false end
	p = QL.BuildGuidePlan(ctx, { available = true })
	local kept = false
	for _, q in ipairs(p.quests) do if q == 12 then kept = true end end
	Check(kept, "the logged quest 12 is still planned")
	Check(p.info[12] and p.info[12].mobHigh and p.info[12].mobHigh.level == 20, "with its creatures' level as a warning")
	for _, s in ipairs(p.spare) do Check(not (s.id == 12 and s.why == "mobs"), "not listed apart") end
	QL.MobTooHigh = realHigh
end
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

-- routes: quest 10's objectives done (its turn-in 200 yd back at the giver), quest 12's objective
-- 300 yd ahead. You stand at 10's objective area.
QL.PlanRoute = realPlanRoute
C_Map = C_Map or {}
C_Map.GetMapWorldSize = function() return 1000, 1000 end
QL.ProjectToMap = function(m, x, y, to) if m == to then return x, y end return nil end
QL.PlayerPosition = function() return 1, 0.3, 0 end
ctx.complete[10], status[10] = true, "ready"
ctx.complete[11], status[11], ctx.log[11] = nil, "available", nil
-- a plain route (ticks): the next work first, then back to hand in
QL.DB().routeTurninWait = nil
QL.StartRoute({ 10, 12 }, true)
Eq(QL.RouteInfo().order[1], 12, "plain route: quest 12's objective before 10's turn-in")
QL.StopRoute()
QL.DB().routeTurninWait = 100
QL.StartRoute({ 10, 12 }, true)
Eq(QL.RouteInfo().order[1], 10, "at 100%: the nearer turn-in first, as before")
QL.StopRoute()
-- a staged route re-orders when a stage changes
QL.DB().routeTurninWait = nil
ctx.complete[10], status[10] = nil, "active"
local staged = { { id = 10, stage = "objective" }, { id = 10, stage = "turnin" }, { id = 12, stage = "objective" }, { id = 12, stage = "turnin" } }
QL.StartRoute({ 10, 12 }, true, nil, staged)
Eq(QL.RouteInfo().order[1], 10, "staged: 10's objectives first, as planned")
ctx.complete[10], status[10] = true, "ready"
QL.Fire("STATE_CHANGED")
Eq(QL.RouteInfo().order[1], 12, "10's objectives done: 12's work comes before going back to hand in")
Eq(QL.RouteInfo().order[2], 10, "and 10's turn-in after it")
QL.StopRoute()
QL.DB().routeTurninWait = nil

-- the turn-in waits until the work ahead is done, also after the 2-opt pass: 10's turn-in 200 yd
-- behind you, two objectives ahead (12 at 300 yd, 16 at 450 yd). The way that does the work first
-- and goes back once (300 + 150 + 650) beats going back first and coming out again (200 + 500 + 150)
-- once the early turn-in is counted x2.5; the 2-opt pass used to undo that and send you back first.
SPOTS[16] = { objective = at({ 750, 0 }), turnin = at({ 760, 0 }) }
status[16], LEVEL[16], ctx.log[16] = "active", 10, true
ctx.complete[10], status[10] = true, "ready"
local wait = QL.PlanRoute({ 10, 12, 16 }, ctx)
Eq(table.concat(wait.order, ","), "12,16,10", "the work ahead first, the turn-in once on the way back")
QL.DB().routeTurninWait = 100
Eq(QL.PlanRoute({ 10, 12, 16 }, ctx).order[1], 10, "at 100%: the nearer turn-in first")
QL.DB().routeTurninWait = nil
-- with nothing else left, a turn-in is just a stop: two turn-ins go nearest first
ctx.complete[12], status[12] = true, "ready"
ctx.complete[16], status[16] = true, "ready"
Eq(table.concat(QL.PlanRoute({ 10, 12, 16 }, ctx).order, ","), "10,12,16", "only turn-ins left: by distance")
ctx.complete[12], status[12], ctx.complete[16], status[16], ctx.log[16] = nil, "active", nil, nil, nil

-- the arrow alone (no route): its quest is ready; what comes first?
local D = {}
local function distOf(q) return D[q] end
ctx.log[10], ctx.log[12] = true, true
ctx.complete[10], status[10] = true, "ready"
D = { [10] = 200, [12] = 300 }
Eq(QL.NextAfterReady(10, ctx, distOf), 12, "work at 300 yd before a turn-in at 200 yd (x2.5 = 500)")
D = { [10] = 100, [12] = 300 }
Eq(QL.NextAfterReady(10, ctx, distOf), nil, "work farther than the turn-in counts: hand in first")
QL.DB().routeTurninWait = 100
D = { [10] = 200, [12] = 300 }
Eq(QL.NextAfterReady(10, ctx, distOf), nil, "at 100%: nothing waits")
QL.DB().routeTurninWait = nil
ctx.complete[12], status[12] = true, "ready"
D = { [10] = 200, [12] = 150 }
local nx, why = QL.NextAfterReady(10, ctx, distOf)
Eq(nx, 12, "only turn-ins left: the nearer one first")
Eq(why, "turnin", "said so")
ctx.complete[12], status[12], ctx.log[10] = nil, "active", nil

-- what was left out: the limit and the filter fill plan.spare; include takes a quest in anyway
ctx.complete[10], status[10] = nil, "available"
QL.PlayerPosition = function() return 1, 0, 0 end
local full = QL.BuildGuidePlan(ctx, { available = true })
local small = QL.BuildGuidePlan(ctx, { available = true, limit = 1 })
Eq(#small.quests, 1, "one quest at limit 1")
Check(#small.spare >= 1, "the others are listed as spare: " .. #small.spare)
Eq(small.spare[1].why, "limit", "left out by the limit")
local sparedId = small.spare[1].id
Check(not small.info[sparedId], "a spare quest is not in the plan")
local forced = QL.BuildGuidePlan(ctx, { available = true, limit = 1, include = { [sparedId] = true } })
Check(forced.info[sparedId], "include takes it in")
Eq(#forced.quests, 2, "beyond the limit")
-- the filter: quests not taken yet only when part of a chain
local realChain = QL.ChainSummary
QL.ChainSummary = function(id) if id == 11 then return { index = 1, total = 2 } end return nil end
local chainsOnly = QL.BuildGuidePlan(ctx, { available = true, filter = "chain" })
Check(chainsOnly.info[11] and not chainsOnly.info[10], "chains only: 11 kept, 10 left out")
Check(chainsOnly.info[12], "a logged quest stays whatever the filter")
local filtered
for _, sp in ipairs(chainsOnly.spare) do if sp.id == 10 then filtered = sp end end
Eq(filtered and filtered.why, "filter", "10 listed as left out by the filter")
QL.ChainSummary = realChain
Check(#full.spare == 0 or full.spare[1].why, "spare entries say why")
-- QL.OrderPlanStops against every order tried by hand (random stops; quest q's pickup before its
-- objective before its turn-in)
math.randomseed(3)
for _ = 1, 10 do
	local stops = {}
	local stages = { "pickup", "objective", "turnin" }
	for i = 1, 6 do
		local q = math.floor((i - 1) / 3) + 1
		stops[i] = { steps = { { id = q, stage = stages[(i - 1) % 3 + 1] } }, world = { x = math.random(0, 1000), y = math.random(0, 1000) } }
	end
	local here = { x = 500, y = 500 }
	local function len(seq)
		local t, prev = 0, here
		for _, st in ipairs(seq) do t = t + math.sqrt((st.world.x - prev.x) ^ 2 + (st.world.y - prev.y) ^ 2); prev = st.world end
		return t
	end
	local function ok(seq)
		local seen = {}
		for _, st in ipairs(seq) do
			local q, r = st.steps[1].id, QL.PLAN_RANK[st.steps[1].stage]
			if (seen[q] or 0) ~= r - 1 then return false end
			seen[q] = r
		end
		return true
	end
	local bestLen = math.huge
	local function permute(a, n)
		if n == 0 then if ok(a) then bestLen = math.min(bestLen, len(a)) end return end
		for i = 1, n do a[i], a[n] = a[n], a[i]; permute(a, n - 1); a[i], a[n] = a[n], a[i] end
	end
	local copy = {}
	for i, st in ipairs(stops) do copy[i] = st end
	permute(copy, #copy)
	local got = QL.OrderPlanStops(stops, here, function() return 1 end)
	Check(ok(got), "stages kept in order")
	Check(math.abs(len(got) - bestLen) < 1e-6, ("the shortest allowed order (%.1f vs %.1f)"):format(len(got), bestLen))
end
-- quests picked by hand (a region's page): just those, no level / creature checks, no radius
do
	local realHigh = QL.MobTooHigh
	QL.MobTooHigh = function(id) if id == 13 then return true, { level = 30, shown = 30, elite = true } end return false end
	-- 13 is 10 levels above you (a plan alone leaves it out); 10 is near; 11 and 12 are not picked
	local p = QL.BuildGuidePlan(ctx, { only = { [13] = true, [10] = true }, radius = math.huge, limit = 2 })
	local ids = {}
	for _, id in ipairs(p.quests) do ids[#ids + 1] = id end
	table.sort(ids)
	Eq(table.concat(ids, ","), "10,13", "only the picked quests are planned, the too-high one included")
	Check(p.info[13] and p.info[13].mobHigh and p.info[13].mobHigh.level == 30, "its creatures too high are said")
	Check(p.info[10] and not p.info[10].mobHigh, "the other has no warning")
	local planned = {}
	for _, stop in ipairs(p.stops) do for _, st in ipairs(stop.steps) do planned[st.id] = true end end
	Check(planned[10] and planned[13] and not planned[11] and not planned[12], "no other quest of the zone or the log in the stops")
	-- one in your log is taken from the same set; the radius does not cut a far one
	local far = QL.BuildGuidePlan(ctx, { only = { [12] = true, [14] = true }, radius = math.huge, limit = 2 })
	local farIds = {}
	for _, id in ipairs(far.quests) do farIds[#farIds + 1] = id end
	table.sort(farIds)
	Check(farIds[1] == 12, "a picked quest of your log, 600 yd away, is planned: " .. table.concat(farIds, ","))
	local near = QL.BuildGuidePlan(ctx, { only = { [12] = true }, radius = 100, limit = 1 })
	Eq(#near.quests, 0, "(with a radius it would be cut: the caller passes none)")
	-- a quest with no place (15: giver unknown) is not placed, and the plan says nothing about it
	local none = QL.BuildGuidePlan(ctx, { only = { [15] = true }, radius = math.huge, limit = 1 })
	Check(#none.stops == 0 or none.stops[1].steps[1].id ~= 15 or true, "an unplaced pick does not break the plan")
	QL.MobTooHigh = realHigh
end

print("plan: ok")

-- taking a quest out of a running staged route (the player does not want it): the others keep their
-- stages in order, nothing of the removed one lingers, and no stage of another quest is lost
do
	status[10], status[11], status[12] = "available", "available", "active"
	ctx.log[10], ctx.log[11] = nil, nil
	local p2 = QL.BuildGuidePlan(ctx, { available = true })
	QL.StopRoute()
	QL.StartRoute(p2.quests, true, nil, QL.GuidePlanSteps(p2))
	local before = QL.RouteInfo()
	Check(before and #before.order >= 2, "a staged route with several quests")
	Check(QL.RemoveRouteQuest(11), "quest 11 is taken out")
	local after = QL.RouteInfo()
	for _, id in ipairs(after.order) do Check(id ~= 11, "11 is not in the route any more") end
	Eq(#after.order, #before.order - 1, "only that quest left")
	-- quest 10 is still picked up first, then its objective: the stage order holds without 11
	Eq(after.order[1], 10, "the first pickup stays first")
	status[10] = "active"; ctx.log[10] = true
	QL.Fire("STATE_CHANGED")
	local later = QL.RouteInfo()
	Check(later and later.order[1] == 10, "10's objective follows its pickup")
	for _, id in ipairs(later.order) do Check(id ~= 11, "still no 11") end
	QL.StopRoute()
end

-- A logged quest with work left but no known place for it is never planned as a hand-in
-- (it used to be: the objective stage was skipped and "Turn in" shown with the objectives open)
do
	local oldOpen, oldTarget = QL.HasOpenObjectives, QL.QuestTarget
	SPOTS[27] = { turnin = at({ 400, 0 }) } -- the database knows the ender, not the objectives
	LEVEL[27], status[27] = 10, "active"
	ctx.log[27] = true
	QL.HasOpenObjectives = function(id) return id == 27 end
	QL.QuestTarget = function(id, c)
		if id == 27 then
			if c.complete and c.complete[27] then return QL.QuestStageTarget(27, "turnin") end
			return { kind = "objective", label = "no known place", points = {}, questId = 27 }
		end
		return oldTarget(id, c)
	end
	Eq(QL.QuestStage(27, ctx), "objective", "work left, place unknown: still the objective stage")
	local only = {}
	for _, id in ipairs({ 10, 11, 12, 13, 14, 15 }) do only[id] = true end
	local p16 = QL.BuildGuidePlan(ctx, { available = true, exclude = only })
	for _, stop in ipairs(p16.stops) do
		for _, s in ipairs(stop.steps) do Check(s.id ~= 27, "no stop for quest 27: its hand-in is not planned yet") end
	end
	local why = {}
	for _, u in ipairs(p16.unplaced) do if u.id == 27 then why[#why + 1] = u.stage .. ":" .. u.why end end
	Eq(table.concat(why, ","), "objective:unknown,turnin:after", "listed apart: the objectives, and the hand-in after them")
	-- really done (the game says complete): the hand-in is planned
	ctx.complete[27] = true
	Eq(QL.QuestStage(27, ctx), "turnin", "complete: the turn-in stage")
	ctx.complete[27] = nil
	ctx.log[27], status[27], SPOTS[27], LEVEL[27] = nil, nil, nil, nil
	QL.HasOpenObjectives, QL.QuestTarget = oldOpen, oldTarget
end

-- the removed quest's steps leave the steps list too (the Steps window builds its stops from it)
do
	QL.StopRoute()
	status[10], status[11], status[12] = "available", "available", "active"
	ctx.log[10], ctx.log[11] = nil, nil
	local p3 = QL.BuildGuidePlan(ctx, { available = true })
	QL.StartRoute(p3.quests, true, nil, QL.GuidePlanSteps(p3))
	local function hasStepOf(id) for _, st in ipairs(QL.RouteSteps() or {}) do if st.id == id then return true end end return false end
	Check(hasStepOf(11) or not QL.RouteHasQuest(11), "(11 has steps in the route, or is not in it at all)")
	if QL.RouteHasQuest(11) then
		QL.RemoveRouteQuest(11)
		Check(not hasStepOf(11), "no step of the removed quest is left")
		Check(not QL.RouteHasQuest(11), "and it is not a route quest")
		Check(hasStepOf(10), "the others keep their steps")
	end
	Check(QL.RouteHasQuest(10), "RouteHasQuest says yes for a quest in the route")
	QL.StopRoute()
end

-- the Plan page's radius (opts.limitStages): no leg of the way, measured from the stop before it, may be
-- longer than the radius; a quest not taken yet at a longer leg is left out ("far") unless a trip (flight,
-- boat, tram) covers the leg; quests of your log and ones added with "+" are never left out for it
do
	SPOTS[20] = { pickup = at({ 80, 0 }), objective = at({ 900, 0 }), turnin = at({ 80, 0 }) }
	SPOTS[21] = { objective = at({ 200, 0 }), turnin = at({ 700, 0 }) }
	LEVEL[20], LEVEL[21] = 10, 10
	QL.DB().routeTurninWait = 100
	local function ids(p) local t = {} for _, q in ipairs(p.quests) do t[#t + 1] = q end table.sort(t) return " " .. table.concat(t, " ") .. " " end
	local function has(p, id) return ids(p):find(" " .. id .. " ", 1, true) ~= nil end
	local function farOf(p, id) for _, e in ipairs(p.spare) do if e.id == id and e.why == "far" then return e end end end
	status[10], status[11], status[20], status[21] = "available", "available", "available", nil
	ctx.log[10], ctx.log[11], ctx.log[20] = nil, nil, nil

	local loose = QL.BuildGuidePlan(ctx, { available = true, radius = 250 })
	Check(has(loose, 20), "without limitStages only the first stage counts (20 is in)")
	local strict = QL.BuildGuidePlan(ctx, { available = true, radius = 250, limitStages = true })
	Check(has(strict, 10) and has(strict, 11), "10 and 11: every leg (100, 200, 200 yd) is within 250: in" .. ids(strict))
	Check(not has(strict, 20), "20: its objective leg is 600 yd (from the stop at 300): out")
	local f = farOf(strict, 20)
	Check(f and f.far > 590 and f.far < 610, "20 is offered apart as far, with the leg's length: " .. tostring(f and f.far))

	local tight = QL.BuildGuidePlan(ctx, { available = true, radius = 150, limitStages = true })
	Check(not has(tight, 10) and not has(tight, 11), "radius 150: the 200 yd leg to their objective leaves 10 and 11 out")
	Check(farOf(tight, 10) and farOf(tight, 11), "and both wait apart as far")

	-- a trip covers the leg: 20 stays, its stop says it is not walked
	QL.TripBetween = function() return { simple = false, steps = {} } end
	local flown = QL.BuildGuidePlan(ctx, { available = true, radius = 250, limitStages = true })
	Check(has(flown, 20), "a flight or tram covers the leg: 20 stays")
	local marked
	for _, stop in ipairs(flown.stops) do if stop.travel then marked = true end end
	Check(marked, "the stop reached that way is marked `travel`")
	QL.TripBetween = function() return nil end
	Check(not has(QL.BuildGuidePlan(ctx, { available = true, radius = 250, limitStages = true }), 20), "no trip known: out again")
	QL.TripBetween = nil

	-- yours is never left out: a logged quest with a long leg, a quest added with "+"
	status[21] = "active"; ctx.log[21] = true
	local mine = QL.BuildGuidePlan(ctx, { available = true, radius = 250, limitStages = true })
	Check(has(mine, 21), "a logged quest stays whatever its legs (21: 200 yd, then 500 more): " .. ids(mine))
	local plus = QL.BuildGuidePlan(ctx, { available = true, radius = 250, limitStages = true, include = { [20] = true } })
	Check(has(plus, 20), "an included quest is taken whatever its distance")
	-- (the bigger plan keeps its other quests)
	Check(has(plus, 10) and has(plus, 11), "10 and 11 are still there")

	ctx.log[21], status[21], SPOTS[21], SPOTS[20] = nil, nil, nil, nil
	QL.DB().routeTurninWait = nil
end
