-- Several routes: a new route never drops the running one, waiting routes continue where they were.
local QL = dofile('tests/stubs.lua')
local beforeTurn = #(QL.events.QUEST_TURNED_IN or {})
assert(loadfile('Route.lua'))('QuestLineage', QL)
local turnIn = QL.events.QUEST_TURNED_IN[beforeTurn + 1]
local ctx = QL.TestContext({ level = 9, log = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true } })
QL.Context = function() return ctx end
QL.NodeStatus = function(id) return ctx.done[id] and 'done' or (ctx.log[id] and 'active' or 'available') end
QL.LiveObjectives = function() return {} end
QL.QuestTitle = function(id) return 'quest ' .. id end
QL.PlanRoute = function(ids) local out, spots = {}, {}; for i, id in ipairs(ids) do out[i] = id; spots[i] = { map = 1, x = 0, y = 0 } end; return { order = out, spots = spots, total = 0 } end
local arrow
QL.ArrowQuest = function() return arrow end
QL.SetArrowTarget = function(id) arrow = id end
QL.ClearArrow = function() arrow = nil end
local said = {}
QL.Print = function(msg) said[#said + 1] = msg end
QL.PlayerZone = function() return 14 end
QL.AreaName = function() return 'Durotar' end

-- the first route gets a name
QL.StartRoute({ 1, 2 }, true)
assert(QL.RouteName() == 'Route 1 · Durotar', 'named after its number and zone: ' .. tostring(QL.RouteName()))
assert(QL.RouteCount() == 1, 'one route')
-- a second route: the first waits, nothing is dropped
QL.StartRoute({ 3, 4 }, true)
assert(QL.RouteName() == 'Route 2 · Durotar', 'the new route runs')
assert(arrow == 3, 'the arrow follows the new route')
local waiting = QL.SavedRoutes()
assert(#waiting == 1 and waiting[1].name == 'Route 1 · Durotar' and waiting[1].left == 2, 'the first waits with its 2 stops')
assert(QL.RouteCount() == 2, 'two routes kept')

-- a hand-in counts in the waiting route too
ctx.done[2] = true
turnIn('QUEST_TURNED_IN', 2)
waiting = QL.SavedRoutes()
assert(waiting[1].left == 1 and waiting[1].done == 1, 'quest 2 is done in the waiting route')

-- continue the waiting one: the running one takes its place
assert(QL.ResumeSavedRoute(1), 'continue the first route')
assert(QL.RouteName() == 'Route 1 · Durotar' and arrow == 1, 'route 1 runs again, at quest 1')
waiting = QL.SavedRoutes()
assert(#waiting == 1 and waiting[1].name == 'Route 2 · Durotar', 'route 2 waits now')
assert(QL.RouteCompleted()[1] == 2, 'what was done while waiting is kept')

-- merge: a plan's quests go into the running route
local added = QL.MergeIntoRoute({ 5, 1 })
assert(added == 1, 'only the new quest is added')
assert(QL.RouteStop(5), 'quest 5 is a stop now')

-- a waiting route whose last quest is handed in is complete and leaves the list
ctx.done[3], ctx.done[4] = true, true
turnIn('QUEST_TURNED_IN', 3)
turnIn('QUEST_TURNED_IN', 4)
assert(#QL.SavedRoutes() == 0, 'route 2 finished while waiting')
local found
for _, m in ipairs(said) do if m:find('Waiting route complete', 1, true) then found = true end end
assert(found, 'and says so')

-- delete and the limit of 10
QL.StopRoute()
for i = 1, 10 do ctx.log[100 + i] = true; QL.StartRoute({ 100 + i }, true) end
assert(QL.RouteCount() == 10, 'ten routes kept')
assert(not QL.RouteRoom(), 'no room for an eleventh')
ctx.log[200] = true
assert(QL.StartRoute({ 200 }, true) == false, 'an eleventh does not start')
assert(QL.RouteStop(110), 'the running route is untouched')
assert(QL.DeleteSavedRoute(1), 'delete a waiting route')
assert(QL.RouteRoom(), 'room again')
assert(QL.StartRoute({ 200 }, true) ~= false and QL.RouteStop(200), 'now it starts')

-- park: the running one waits, none runs
assert(QL.ParkRoute(true), 'keep waiting')
assert(not QL.RouteActive() and arrow == nil, 'nothing runs, the arrow is free')
assert(QL.SavedRoutes()[1].ids[1] == 200, 'it waits first in the list')

-- saved per character across a reload
local saved = QL.DB().savedRoutes
assert(type(saved) == 'table' and next(saved), 'kept in the saved variables')
-- no ticks left behind: a route built from ticks takes them; stopping, keeping waiting or
-- deleting it leaves nothing ticked on the Quests tab
for i = 1, 10 do QL.DeleteSavedRoute(1) end
QL.StopRoute()
ctx.log[301], ctx.log[302] = true, true
QL.RouteSelect(301, true); QL.RouteSelect(302, true)
QL.StartRoute(nil, true)
assert(QL.RouteStop(301) and QL.RouteStop(302), 'the ticked quests became the route')
assert(#QL.RouteSelection() == 0, 'the ticks are used up')
QL.StopRoute()
assert(not QL.RouteSelected(301) and not QL.RouteSelected(302), 'stopped: nothing ticked comes back')
assert(#QL.RouteCompleted() == 0, 'and no old completed rows stay')
QL.RouteSelect(301, true)
QL.StartRoute(nil, true)
QL.ParkRoute(true)
assert(#QL.RouteSelection() == 0, 'kept waiting: nothing ticked')
assert(QL.DeleteSavedRoute(1) and #QL.SavedRoutes() == 0, 'deleted from My routes')
assert(#QL.RouteSelection() == 0, 'deleted: nothing ticked either')
-- "Recalculate": your own order and an old plan's steps go, the best order from here comes back
ctx.log[61], ctx.log[62], ctx.log[63] = true, true, true
QL.StartRoute({ 62, 61, 63 }, true, nil, { { id = 63, stage = 'objective' }, { id = 62, stage = 'objective' }, { id = 61, stage = 'objective' } })
QL.MoveRouteQuest(63, -2)
local stubPlan, askedBest = QL.PlanRoute, false
QL.PlanRoute = function(ids, c, fixed, opts)
	if opts and opts.best then
		askedBest = true
		local o = {}
		for i, v in ipairs(ids) do o[i] = v end
		table.sort(o)
		return { order = o, spots = {}, total = 120 }
	end
	return stubPlan(ids)
end
arrow = 99
assert(QL.RecalculateRoute(), 'recalculated')
assert(askedBest, 'every order tried')
assert(table.concat(QL.RouteInfo().order, ',') == '61,62,63', 'the best order: ' .. table.concat(QL.RouteInfo().order, ','))
assert(arrow == 61, 'the arrow back at the first stop')
assert(said[#said]:find('Route recalculated', 1, true), 'said so: ' .. tostring(said[#said]))
-- the next re-plan keeps no hand order or old steps
QL.PlanRoute = function(ids, c, fixed) assert(not fixed, 'no hand order any more'); return stubPlan(ids) end
QL.Fire('STATE_CHANGED')
QL.PlanRoute = stubPlan
QL.StopRoute()
assert(QL.RecalculateRoute() == false, 'nothing to recalculate without a route')
print('routes: ok')
