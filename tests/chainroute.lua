local QL = dofile('tests/stubs.lua')
local beforeTurn = #(QL.events.QUEST_TURNED_IN or {})
local beforeLogin = #(QL.events.PLAYER_LOGIN or {})
assert(loadfile('Route.lua'))('QuestLineage', QL)
local routeTurn = QL.events.QUEST_TURNED_IN[beforeTurn + 1]
local routeLogin = QL.events.PLAYER_LOGIN[beforeLogin + 1]
local beforeAccept = #(QL.events.QUEST_ACCEPTED or {})
assert(loadfile('Nearby.lua'))('QuestLineage', QL)
local chainAccept = QL.events.QUEST_ACCEPTED[beforeAccept + 1]
local ctx = QL.TestContext({level=9, log={[1]=true,[3]=true}})
QL.Context = function() return ctx end
QL.NodeStatus = function(id) return ctx.log[id] and 'active' or 'available' end
QL.LiveObjectives = function() return {} end
QL.Dependents = function(id) return id == 1 and {{2,'all'}, {5,'parent'}} or {} end
QL.QuestLevel = function() return 9 end
QL.QuestTitle = function(id) return 'quest '..id end
QL.PlanRoute = function(ids) local out,spots={},{}; for i,id in ipairs(ids) do out[i]=id; spots[i]={map=1,x=0,y=0} end; return {order=out,spots=spots,total=0} end
CreateVector2D = function(x,y) return {x=x,y=y} end
C_Map = {GetWorldPosFromMapPos = function(_,p) return 0,p end}
QL.QuestTarget = function() return {points={{map=1,x=100,y=0}}} end
local arrow
QL.ArrowQuest = function() return arrow end
QL.SetArrowTarget = function(id) arrow=id end
QL.ClearArrow = function() arrow=nil end
local prompt
QL.Theme = { Confirm = function(title, text, action, onYes) prompt={title=title,text=text,action=action,yes=onYes}; return {no={SetLabel=function() end}} end }
QL.StartRoute({1,3}, true)
routeTurn('QUEST_TURNED_IN', 1)
assert(QL.RouteInfo().next == 3, 'existing route continues')
assert(QL.RouteCompleted()[1] == 1, 'delivered route quest remains in completed history')
ctx.log[2] = true
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt and prompt.action == 'Add to plan', 'accepted chain quest offers add or later')
assert(prompt.text:find('Near a route stop', 1, true), 'proximity uses the current route and known target')
assert(QL.RouteStop(2) == nil and QL.RouteInfo().next == 3, 'offer does not change route by itself')
prompt.yes()
assert(QL.RouteStop(2) and #QL.RouteInfo().order == 2, 'confirm adds quest to existing route')
assert(QL.RouteInfo().total == 3, 'route progress count includes new quest')
assert(QL.AddRouteQuest(2) == false, 'duplicate add is harmless')
local oldIndexed = QL.WhenIndexed
QL.WhenIndexed = function(fn) fn() end
routeLogin()
assert(QL.RouteCompleted()[1] == 1, 'completed route history survives reload of an active route')
QL.WhenIndexed = oldIndexed
QL.StopRoute()
ctx.log[1], ctx.log[2] = true, nil
QL.StartRoute({1}, true)
routeTurn('QUEST_TURNED_IN', 1)
assert(not QL.RouteActive(), 'last delivered stop finishes the original route')
assert(QL.RouteCompleted()[1] == 1, 'last delivered quest remains visible after route completion')
ctx.log[2] = true
prompt = nil
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt and prompt.action == 'Start guide', 'last-stop continuation offers to start a new guide')
prompt.yes()
assert(QL.RouteActive() and QL.RouteInfo().next == 2, 'explicit start follows accepted continuation')
QL.StopRoute()
QL.StartRoute({1,3}, true)
assert(QL.RemoveRouteQuest(1), 'a quest can be removed from route')
assert(#QL.RouteCompleted() == 0, 'manually removed quests are not shown as completed')
QL.StopRoute()
ctx.log[1], ctx.log[2] = true, nil
QL.StartRoute({1,3}, true)
routeTurn('QUEST_TURNED_IN', 1)
ctx.log[2] = true
prompt = nil
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt, 'a continuation can be postponed')
assert(not QL.RouteStop(2) and QL.RouteInfo().next == 3, 'leaving the offer alone does not change the route')
local stale = prompt.yes
QL.StopRoute()
QL.StartRoute({3}, true)
stale()
assert(not QL.RouteStop(2), 'an old offer cannot modify a different route')
QL.StopRoute()
ctx.log[1], ctx.log[2] = true, nil
local normalStatus = QL.NodeStatus
QL.NodeStatus = function(id, c) if c.done[id] then return 'done' end return normalStatus(id, c) end
QL.StartRoute({1,3}, true)
ctx.done[1] = true
QL.Fire('STATE_CHANGED')
assert(QL.PendingRouteChain(2), 'chain continuation is recorded even if state updates before turn-in event')
ctx.log[2] = true
prompt = nil
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt, 'early state update still leads to a choice')
QL.StopRoute()
ctx.done[1], QL.NodeStatus = nil, normalStatus
local oldDependents, oldQ = QL.Dependents, QL.Q
QL.Dependents = function() return {} end
QL.Q = function(id, field) if id == 1 and field == 'nextQuestInChain' then return 7 end end
QL.NoteRouteChainTurnIn(1, {})
assert(QL.PendingRouteChain(7), 'explicit nextQuestInChain links are recognized without a reverse prerequisite')
QL.Dependents, QL.Q = oldDependents, oldQ
-- a stop whose quest can no longer be taken (closed: an exclusive quest was done) is left out
QL.StopRoute()
ctx.log[1], ctx.log[2], ctx.log[3] = true, nil, nil
local baseStatus = QL.NodeStatus
local closed = {}
QL.NodeStatus = function(id, c) if closed[id] and not c.log[id] then return 'closed' end return baseStatus(id, c) end
QL.StartRoute({1, 3}, true)
assert(QL.RouteStop(3), 'an available quest is a stop')
closed[3] = true
QL.Fire('STATE_CHANGED')
assert(QL.RouteStop(3) == nil and QL.RouteStop(1), 'a closed quest drops out of the route, the rest stays')
assert(QL.RouteInfo().total == 1, 'and the stop count follows')
QL.StopRoute()
QL.NodeStatus = baseStatus
ctx.log[1], ctx.log[3] = true, true
-- a follow-up above the Route page's level limit is not offered for the plan
QL.StopRoute()
ctx.log[1], ctx.log[2] = true, nil
QL.StartRoute({1, 3}, true)
routeTurn('QUEST_TURNED_IN', 1)
ctx.log[2] = true
QL.QuestLevel = function(id) return id == 2 and 15 or 9 end -- level 9, limit +3: 15 is too high
local said
local oldPrint = QL.Print
QL.Print = function(msg) said = msg end
prompt = nil
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt == nil, 'no offer for a quest above the level limit')
assert(said and said:find('15', 1, true), 'a note says why: ' .. tostring(said))
assert(QL.RouteStop(2) == nil, 'and it stays out of the route')
QL.DB().planLevelAbove = 6
ctx.log[2] = nil
QL.StopRoute()
QL.StartRoute({1, 3}, true)
routeTurn('QUEST_TURNED_IN', 1)
ctx.log[2] = true
prompt = nil
chainAccept('QUEST_ACCEPTED', 0, 2)
assert(prompt and prompt.action == 'Add to plan', 'with the limit raised to +6 it is offered')
QL.DB().planLevelAbove = nil
QL.Print, QL.QuestLevel = oldPrint, function() return 9 end
print('chainroute: ok')
