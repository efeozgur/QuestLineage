-- The Steps window: the running route as one step at a time (no route: the current quest).
--   QL.StepModel(ctx)  pure: { title, band, index, total, current, stop (doneCount), thenList, thenAll, more, todo,
--                      next (person, zone, secs), note, outside, elsewhere, nearby, progress, pace }
--   QL.StepsActive()   always true: the window stands in for the old quest window
--   QL.StepsTick(id, stage, on), QL.StepTicked(id, stage): steps ticked by hand (setting stepsTicked, per
--                      character and route; all of a quest's steps ticked or done = QL.RemoveRouteQuest)
--   window QuestLineageSteps: laid out like a guide's step list (Polestar's layout, ideas only): the route as a
--   tab, counter and icon tools, the stop's head, finished work folded (stepsDoneOpen), open steps with a box,
--   the zone note, quests outside the route (stepsOutsideOpen), close by, next, then, still to do, the pace.
--   Icons Media/step_*.tga (tools/make_icons.py step_icons).
-- It reads the route and the plan's own functions; it changes nothing but through them (postpone, stop).
-- Only post-hooks; its texts go through QL.L; no GameTooltip (QL.Tip).

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end
local addToRoute -- quests into the running route (defined with the row helpers; the build uses it)

local VERB = { pickup = "Pick up", objective = "Do", turnin = "Turn in" }
local THEN_MAX, TODO_MAX = 3, 4
local NEARBY_YD, NEARBY_MAX = 200, 3 -- other work this close to you is offered while you are here

-- the model ---------------------------------------------------------------------------------------

local function rank(stage)
	local r = QL.PLAN_RANK or { pickup = 1, objective = 2, turnin = 3 }
	return r[stage] or 0
end

-- a step is done once its quest is past that stage (or handed in)
local function gameDone(step, ctx)
	local now = QL.QuestStage(step.id, ctx)
	if now == nil then return true end
	return rank(now) > rank(step.stage)
end

-- Steps ticked by hand (the box on a step's row), per character and for the running route only: a
-- new route starts with none. { route = name, keys = { ["id:stage"] = true } }
local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or "?"
	return tostring(name) .. "-" .. tostring(realm)
end

local function tickStore(create)
	local db = QL.DB()
	local key, routeName = charKey(), (QL.RouteName and QL.RouteName()) or ""
	local t = type(db.stepsTicked) == "table" and db.stepsTicked[key] or nil
	if type(t) ~= "table" or t.route ~= routeName or type(t.keys) ~= "table" then
		if not create then return nil end
		if type(db.stepsTicked) ~= "table" then db.stepsTicked = {} end
		t = { route = routeName, keys = {} }
		db.stepsTicked[key] = t
	end
	return t
end

function QL.StepTicked(id, stage)
	local t = tickStore(false)
	return t ~= nil and t.keys[id .. ":" .. tostring(stage)] == true
end

-- Tick (or untick) a step by hand. Once every step of that quest in the route is done or ticked, the
-- route lets the quest go (QL.RemoveRouteQuest: not abandoned, not counted as completed), so the
-- arrow moves on with the window.
function QL.StepsTick(id, stage, on)
	local t = tickStore(true)
	t.keys[id .. ":" .. tostring(stage)] = on and true or nil
	if on and QL.RemoveRouteQuest and QL.RouteActive and QL.RouteActive() then
		local ctx = QL.Context()
		local all = true
		for _, s in ipairs(QL.RouteSteps and QL.RouteSteps() or {}) do
			if s.id == id and not (gameDone(s, ctx) or t.keys[s.id .. ":" .. tostring(s.stage)]) then all = false end
		end
		if all then QL.RemoveRouteQuest(id) end
	end
	if QL.RefreshSteps then QL.RefreshSteps() end
end

local function stepDone(step, ctx)
	if gameDone(step, ctx) then return true, false end
	if QL.StepTicked(step.id, step.stage) then return true, true end
	return false, false
end

-- the route's steps grouped into stops: the plan's own stops when it has steps, else one stop per quest
-- at the stage it is in now
local function stopsOf(info, ctx)
	local steps = QL.RouteSteps and QL.RouteSteps()
	local stops, byKey = {}, {}
	if steps then
		for _, s in ipairs(steps) do
			local key = s.stop or ("q" .. s.id .. s.stage)
			local stop = byKey[key]
			if not stop then stop = { steps = {} }; byKey[key] = stop; stops[#stops + 1] = stop end
			stop.steps[#stop.steps + 1] = { id = s.id, stage = s.stage }
		end
	else
		for _, id in ipairs(info.order or {}) do
			local stage = QL.QuestStage(id, ctx)
			if stage then stops[#stops + 1] = { steps = { { id = id, stage = stage } } } end
		end
	end
	return stops
end

local function lineText(step)
	local title = QL.QuestTitle(step.id)
	return L(VERB[step.stage] or "Do") .. ": " .. title
end

-- who and where for a stop: the first step still to do, its person (pick up, turn in) or the names
-- of its objectives, the zone of its nearest place, and that place; known = a place was found
local function placeOf(stop)
	local step = stop.lead
	if not step then for _, s in ipairs(stop.steps) do if not s.done then step = s; break end end end
	step = step or stop.steps[1]
	if not step then return nil, nil, nil, false end
	local t = QL.QuestStageTarget and QL.QuestStageTarget(step.id, step.stage)
	local person
	if t then
		if step.stage == "objective" then
			person = QL.QuestTitle(step.id)
		else
			person = t.who
		end
	end
	local point, dist
	if t and t.points and #t.points > 0 then
		local loc = QL.Locate and QL.Locate(t)
		point = loc and loc.point or t.points[1]
		if loc and type(loc.dist) == "number" and not loc.otherMap then dist = loc.dist end
	end
	local zone = point and point.map and QL.MapName and QL.MapName(point.map) or nil
	if person == "" then person = nil end
	return person, zone, point, point ~= nil, dist
end

-- the head's second line: what to do at the stop, how many, how far ("Turn in · 3 quests · ~45 yd");
-- nil when nothing is left there
function QL.StepsActionText(stop)
	if not stop or not stop.verb then return nil end
	local parts = { L(VERB[stop.verb] or "Do") }
	if (stop.verbCount or 0) > 1 then parts[#parts + 1] = L("%d quests"):format(stop.verbCount) end
	if type(stop.dist) == "number" and QL.FormatDistance then parts[#parts + 1] = "~" .. QL.FormatDistance(stop.dist) end
	return table.concat(parts, "  ·  ")
end

-- the route's name without its "Route 29 · " (the zone is what tells routes apart on the tab; the
-- full name stays on the tab's tooltip and in My routes)
function QL.StepsTabTitle(name)
	if type(name) ~= "string" then return name end
	local rest = name:match("^.-%d+%s*·%s*(.+)$")
	return rest or name
end

-- Quests you have not taken, whose giver stands within reach of you: offered with the work close by.
-- QL.NearbyList (Nearby.lua) builds a plan, so it is asked at most every few seconds and again only
-- after you moved. Replaceable (the tests do).
local availCache = { at = nil, x = nil, y = nil, list = {} }
function QL.StepsAvailableNearby(ctx)
	if not (QL.NearbyList and QL.QuestTarget and QL.Locate) or QL.DB().nearbyOffers == false then return {} end
	local map, px, py = QL.PlayerPosition()
	local now = GetTime and GetTime() or 0
	local wx, wy
	if map and px and QL.WorldPoint then
		local _, x, y = QL.WorldPoint(map, px, py)
		wx, wy = x, y
	end
	local c = availCache
	-- how far since the last look: unknown on both sides = not at all; known on one side only = far
	local moved = 0
	if wx and c.x then moved = math.sqrt((wx - c.x) ^ 2 + (wy - c.y) ^ 2)
	elseif (wx ~= nil) ~= (c.x ~= nil) then moved = math.huge end
	if c.at and now - c.at < 8 and moved < 40 then return c.list end
	c.at, c.x, c.y = now, wx, wy
	local out = {}
	local ok, list = pcall(QL.NearbyList)
	for _, q in ipairs(ok and list or {}) do
		local t = QL.QuestTarget(q.id, ctx)
		local loc = t and t.kind == "pickup" and t.points and #t.points > 0 and QL.Locate(t)
		if loc and not loc.otherMap and type(loc.dist) == "number" and loc.dist <= NEARBY_YD then
			out[#out + 1] = { id = q.id, dist = loc.dist, level = q.level }
		end
	end
	table.sort(out, function(a, b)
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)
	c.list = out
	return out
end

-- The route re-orders itself nearest first when a quest changes stage (turn-ins wait while other work
-- is near), but route.steps keeps the plan's first order: the arrow then led to a pick-up while the
-- window still showed a hand-in. This puts the stops the quests are at NOW (a stop with an open step
-- of a quest's current stage) in the order of `order` (route.plan, the quests as the arrow visits
-- them); stops with only later steps (a hand-in of a quest still at its work) keep their places, and
-- done stops stay first. Such a stop's `lead` is its step of the quest that comes first in `order`
-- (its person, place and verb follow it). Stable; pure apart from QL.QuestStage.
--   stops: { {steps = { {id, stage, done} }, done} }; -> a new list
function QL.StepsOrderStops(stops, order, ctx)
	local at = {}
	for i, id in ipairs(order or {}) do at[id] = i end
	local out, slots, movable = {}, {}, {}
	for n, stop in ipairs(stops) do
		out[n] = stop
		stop.lead = nil
		if not stop.done then
			local key
			for _, s in ipairs(stop.steps) do
				local pos = at[s.id]
				if not s.done and pos and QL.QuestStage and QL.QuestStage(s.id, ctx) == s.stage and (not key or pos < key) then
					key, stop.lead = pos, s
				end
			end
			if key then slots[#slots + 1] = n; movable[#movable + 1] = { stop = stop, key = key, n = n } end
		end
	end
	table.sort(movable, function(a, b)
		if a.key ~= b.key then return a.key < b.key end
		return a.n < b.n
	end)
	for i, slot in ipairs(slots) do out[slot] = movable[i].stop end
	return out
end

function QL.StepModel(ctx)
	ctx = ctx or QL.Context()
	local info = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	local idle = not info
	local stops
	if info then
		stops = stopsOf(info, ctx)
		if #stops == 0 then return nil end
	else
		-- no route: the current quest as a single stop; nothing to show = an empty window with the way to start one
		stops = {}
		local cur = QL.CurrentQuest and QL.CurrentQuest(ctx)
		local stage = cur and QL.QuestStage(cur, ctx)
		if cur and stage then stops[1] = { steps = { { id = cur, stage = stage } } } end
	end
	local doneSteps, totalSteps = 0, 0
	for _, stop in ipairs(stops) do
		stop.done = true
		stop.doneCount = 0
		for _, s in ipairs(stop.steps) do
			s.done, s.ticked = stepDone(s, ctx)
			if s.done then stop.doneCount = stop.doneCount + 1 end
			s.text = lineText(s)
			-- the work itself, with its counters ("Boar Ribs: 2/5"), for a step of the objective stage
			if s.stage == "objective" and not s.done and QL.ObjectiveRows then
				s.objectives = {}
				for _, row in ipairs(QL.ObjectiveRows(s.id, ctx)) do
					if #s.objectives >= 6 then break end
					if row.text and row.text ~= "" then
						local o = { text = row.text, done = row.done and true or false }
						local need = tonumber(row.need)
						if need and need > 0 then
							o.need, o.have = need, math.min(tonumber(row.have) or 0, need)
							-- the counter has its own place on the right: take it out of the words
							local words = row.text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*", " "):gsub("^%s+", ""):gsub("%s+$", "")
							if words ~= "" then o.text = words end
						end
						s.objectives[#s.objectives + 1] = o
					end
				end
			end
			totalSteps = totalSteps + 1
			if s.done then doneSteps = doneSteps + 1 else stop.done = false end
		end
	end
	-- the stops in the order the route follows now (the arrow's order), not the plan's first order
	if info and info.order then stops = QL.StepsOrderStops(stops, info.order, ctx) end
	for _, stop in ipairs(stops) do
		stop.person, stop.zone, stop.point, stop.known, stop.dist = placeOf(stop)
		-- what to do here: the first open step's kind, and how many open steps of that kind
		if stop.lead then stop.verb, stop.verbCount = stop.lead.stage, 0 end
		for _, s in ipairs(stop.steps) do
			if not s.done then
				if not stop.verb then stop.verb, stop.verbCount = s.stage, 0 end
				if s.stage == stop.verb then stop.verbCount = stop.verbCount + 1 end
			end
		end
	end
	-- the current stop = the first with work left; none left = the last one (0 when there are none)
	local current = #stops
	for i, stop in ipairs(stops) do if not stop.done then current = i; break end end
	local model = { stops = stops, current = current, index = current, total = #stops, stop = stops[current], idle = idle, empty = #stops == 0 }
	model.title = idle and L("No guide running") or (QL.RouteName and QL.RouteName() or L("Route"))
	model.tabTitle = idle and model.title or QL.StepsTabTitle(model.title)
	-- a route just finished: its card (Route.lua QL.NoteFinishedRoute) until closed or another starts
	if idle and QL.FinishedRoute then
		local card = QL.FinishedRoute()
		if type(card) == "table" then
			model.finished = card
			model.title = card.name or L("Route")
			model.tabTitle = QL.StepsTabTitle(model.title)
		end
	end
	local listLog = not idle or model.finished ~= nil
	-- the level band of the quests in it
	local lo, hi
	local ids, seen = {}, {}
	for _, stop in ipairs(stops) do
		for _, s in ipairs(stop.steps) do
			if not seen[s.id] then
				seen[s.id] = true
				if not s.done or QL.QuestStage(s.id, ctx) then ids[#ids + 1] = s.id end
				local lv = QL.QuestLevel and QL.QuestLevel(s.id)
				if type(lv) == "number" then lo = math.min(lo or lv, lv); hi = math.max(hi or lv, lv) end
			end
		end
	end
	if lo then model.band = lo == hi and tostring(lo) or (lo .. "-" .. hi) end
	if model.finished then model.band = nil end -- the band would be the open quest's, not the route's
	-- what comes after the current stop (thenAll = every one, thenList = the first few), and the steps
	-- with no known place
	model.thenAll, model.thenList, model.more = {}, {}, 0
	for i = current + 1, #stops do
		local stop = stops[i]
		if not stop.done then
			local item = { index = i, id = stop.steps[1].id, person = stop.person, zone = stop.zone, text = stop.steps[1].text, known = stop.known }
			model.thenAll[#model.thenAll + 1] = item
			if #model.thenList < THEN_MAX then model.thenList[#model.thenList + 1] = item else model.more = model.more + 1 end
		end
	end
	model.todo = {}
	for _, stop in ipairs(stops) do
		if not stop.done and not stop.known then
			for _, s in ipairs(stop.steps) do
				if not s.done and #model.todo < TODO_MAX then model.todo[#model.todo + 1] = { id = s.id, stage = s.stage, text = s.text } end
			end
		end
	end
	-- how far: the route's steps; with no route, the current quest's own completion
	if idle then
		local cur = stops[1] and stops[1].steps[1] and stops[1].steps[1].id
		local p = cur and QL.QuestCompletion and QL.QuestCompletion(cur, ctx)
		model.progress = p and { done = p.done, total = p.total, fraction = p.fraction } or nil
	else
		local stopsDone = 0
		for _, stop in ipairs(stops) do if stop.done then stopsDone = stopsDone + 1 end end
		model.progress = { done = doneSteps, total = totalSteps, fraction = totalSteps > 0 and (doneSteps / totalSteps) or 0,
			stopsDone = stopsDone, stops = #stops }
	end
	-- where the route leaves your level by its last stop (an estimate from the quests' XP, said so;
	-- unknown XP is said too)
	if not idle and QL.QuestsForecast and #ids > 0 then
		local f = QL.QuestsForecast(ids, ctx)
		if f and f.gain and (f.xp or 0) > 0 then
			local g = f.gain
			if g.capped and (g.levels or 0) <= 0 then
				model.pace = L("max level")
			else
				local lv = ("%.1f"):format((tonumber(g.level) or 0) + (tonumber(g.frac) or 0))
				if QL.UseTurkish and QL.UseTurkish() then lv = (lv:gsub("%.", ",")) end
				model.pace = L("When done: ~Lv %s"):format(lv)
				model.paceNote = (f.unknown or 0) > 0 and L("(estimate, some XP unknown)") or L("(estimate)")
			end
		end
	end
	-- the next stop to go to: who, where, and the time to walk there from this stop (a straight line
	-- at your speed: an estimate); a note when the route leaves this stop's zone
	local nx = model.thenAll[1]
	if nx then
		model.next = { index = nx.index, person = nx.person, zone = nx.zone, text = nx.text, known = nx.known }
		local a, b = model.stop and model.stop.point, stops[nx.index].point
		if a and b and QL.WorldPoint and QL.TravelSeconds then
			local i1, x1, y1 = QL.WorldPoint(a.map, a.x, a.y)
			local i2, x2, y2 = QL.WorldPoint(b.map, b.x, b.y)
			if i1 ~= nil and i1 == i2 and x1 and x2 then
				model.next.secs = QL.TravelSeconds(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2))
			end
		end
		if model.stop and model.stop.zone and nx.zone and nx.zone ~= model.stop.zone then
			model.note = L("After this stop the route leaves %s for %s."):format(model.stop.zone, nx.zone)
		end
	end
	-- the quests in your log the route does not take: those ready to hand in go under Still to do
	-- (with their XP), the rest are counted on a row that unfolds
	model.outside, model.elsewhere = {}, {}
	if listLog then
		local inRoute = {}
		for _, stop in ipairs(stops) do for _, s in ipairs(stop.steps) do inRoute[s.id] = true end end
		for id in pairs(ctx.log or {}) do
			if not inRoute[id] then
				local item = { id = id, text = QL.QuestTitle(id), level = QL.QuestLevel and QL.QuestLevel(id) or nil }
				if ctx.complete and ctx.complete[id] then
					local lvl = ctx.level or (QL.PlayerLevel and QL.PlayerLevel())
					local ok, xp = false, nil
					if QL.QuestXPAt and lvl then ok, xp = pcall(QL.QuestXPAt, id, lvl) end
					item.xp = ok and type(xp) == "number" and xp > 0 and xp or nil
					-- who takes it and where (the arrow turns there on a click)
					local okT, t = false, nil
					if QL.QuestStageTarget then okT, t = pcall(QL.QuestStageTarget, id, "turnin") end
					if okT and type(t) == "table" then
						item.who = t.who ~= "" and t.who or nil
						if t.points and #t.points > 0 then
							local loc = QL.Locate and QL.Locate(t)
							item.point = loc and loc.point or t.points[1]
							item.zone = item.point.map and QL.MapName and QL.MapName(item.point.map) or nil
						end
					end
					model.elsewhere[#model.elsewhere + 1] = item
				else
					model.outside[#model.outside + 1] = item
				end
			end
		end
		local function byLevel(a, b)
			local la, lb = tonumber(a.level) or 0, tonumber(b.level) or 0
			if la ~= lb then return la < lb end
			return a.id < b.id
		end
		table.sort(model.outside, byLevel)
		table.sort(model.elsewhere, byLevel)
		-- while a route runs: does each fit it? (QL.RouteFit) The best fits first, then those to look
		-- at, then the rest; within each, the least way added first
		if not idle and QL.RouteFit then
			for _, item in ipairs(model.outside) do
				local ok, fit = pcall(QL.RouteFit, item.id, ctx)
				item.fit = ok and fit or nil
			end
			local function rankOf(it) return it.fit and QL.RouteFitRank(it.fit.verdict) or 9 end
			table.sort(model.outside, function(a, b)
				local ra, rb = rankOf(a), rankOf(b)
				if ra ~= rb then return ra < rb end
				local ea, eb = a.fit and a.fit.extra or math.huge, b.fit and b.fit.extra or math.huge
				if ea ~= eb then return ea < eb end
				return byLevel(a, b)
			end)
		end
	end
	-- Close by: work of your other logged quests within reach of where you stand, then quests you can
	-- take here: do it while you are here, so the walk is not made twice (the hand-in can wait).
	-- Straight-line yards from you, on this map only.
	model.nearby = {}
	local inStop = {}
	for _, s in ipairs(model.stop and model.stop.steps or {}) do inStop[s.id] = true end
	for id in pairs(ctx.log or {}) do
		if not inStop[id] and not (ctx.complete and ctx.complete[id]) and QL.QuestStage(id, ctx) == "objective" then
			local t = QL.QuestTarget and QL.QuestTarget(id, ctx)
			if t and t.kind == "objective" and t.points and #t.points > 0 then
				local loc = QL.Locate and QL.Locate(t)
				if loc and not loc.otherMap and type(loc.dist) == "number" and loc.dist <= NEARBY_YD then
					model.nearby[#model.nearby + 1] = { id = id, dist = loc.dist, text = QL.QuestTitle(id), level = QL.QuestLevel and QL.QuestLevel(id) }
				end
			end
		end
	end
	table.sort(model.nearby, function(a, b)
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)
	while #model.nearby > NEARBY_MAX do model.nearby[#model.nearby] = nil end
	for _, a in ipairs(QL.StepsAvailableNearby(ctx)) do
		if #model.nearby >= NEARBY_MAX + 1 then break end
		if not inStop[a.id] then
			model.nearby[#model.nearby + 1] = { id = a.id, dist = a.dist, text = QL.QuestTitle(a.id), level = a.level, pickup = true }
		end
	end
	-- the arrow was turned elsewhere by hand: the route waits, and the window says how to go back
	model.off = QL.RouteOff and QL.RouteOff() == true or false
	return model
end

-- the window ----------------------------------------------------------------------------------------
-- Laid out top to bottom like a guide's step list: the route as a tab (name, level band, put aside, a
-- new one, fold), the stop counter with icon tools, the stop's person (a click shows it on the map),
-- its finished work folded on one row, its open work with a box to tick by hand, a note when the route
-- leaves the zone, the quests of your log it does not take, close-by work, the next stop, the rest,
-- what is still to do, and the level pace with the route's progress.

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local W_MIN, W_MAX = 320, 560
local H_MIN = 220 -- the least height a hand-set window has
local function curW() return math.max(W_MIN, math.min(W_MAX, tonumber(QL.DB().stepsWidth) or 340)) end
QL.StepsWidth = curW -- the width the window has (setting stepsWidth, 320-560)
local W = 340 -- the width at build; the window follows curW() on every draw
local frame, viewIndex, lastModel

-- the Steps window always stands in for the old quest window (the classic interface is gone)
function QL.StepsActive()
	return true
end

local function hex(c)
	local function b(v) return math.floor(math.max(0, math.min(1, tonumber(v) or 0)) * 255 + 0.5) end
	return ("|cff%02x%02x%02x"):format(b(c[1]), b(c[2]), b(c[3]))
end

local function tint(region, c, a)
	region:SetVertexColor(c[1], c[2], c[3], a or 1)
end

-- anchored at the top left: a wider window grows to the right, a longer one downward
local function anchorTopLeft()
	if not frame then return end
	local left, top = frame:GetLeft(), frame:GetTop()
	if type(left) == "number" and type(top) == "number" and UIParent then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
end

local function savePoint()
	if not frame then return end
	anchorTopLeft()
	local point, _, relPoint, x, y = frame:GetPoint(1)
	QL.DB().stepsPoint = { point, relPoint, x, y }
end

-- the window's size (setting stepsScale, percent 60-160)
local function stepsScaleValue()
	return math.max(0.6, math.min(1.6, (tonumber(QL.DB().stepsScale) or 100) / 100))
end

-- a new size keeps the window's top left corner where it stands
function QL.ApplyStepsScale()
	if not frame then return end
	local new = stepsScaleValue()
	local old = (frame.GetScale and tonumber(frame:GetScale())) or 1
	if math.abs(new - old) < 0.001 then return end
	local left, top = frame:GetLeft(), frame:GetTop()
	frame:SetScale(new)
	if type(left) == "number" and type(top) == "number" and UIParent then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / new, top * old / new)
		savePoint()
	end
	if frame.PlaceSideTabs then frame:PlaceSideTabs() end
end
QL.On("SETTING_CHANGED", function(key) if key == "stepsScale" then pcall(QL.ApplyStepsScale) end end)

-- The text size is global (setting textSize, Theme.lua): every text made through T.Text takes it.
-- `fixed` texts (the tab, the tool buttons) keep their size: their frames do not grow.
-- G(n): room for a line or gap that grows with the text, never shrinks under its base
local function G(n) return math.floor(n * math.max(1, QL.Theme.TextScale()) + 0.5) end

local function textRow(parent, size, color, bold, fixed)
	local fs = QL.Theme.Text(parent, size, color, nil, bold)
	if fixed then QL.Theme.SetFont(fs, size, bold, nil, true) end
	return fs
end

local function addTip(b, tipText)
	b:HookScript("OnEnter", function(self)
		local text = type(tipText) == "function" and tipText(self) or tipText
		if not text then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(text, 1, 1, 1)
		tip:Show()
	end)
	b:HookScript("OnLeave", function() QL.Tip():Hide() end)
end

-- a small round "i" that unfolds the quest's card (the right click does the same; the button is for
-- those who do not know it): set button.questId, then show it
local function infoButton(parent)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(17, 17)
	b.face = T.RoundCard(b, { 0, 0, 0, 0 }, C.muted, 8)
	b.label = textRow(b, 11, C.muted, true, true)
	b.label:SetPoint("CENTER")
	b.label:SetText("i")
	b:SetFrameLevel((parent:GetFrameLevel() or 1) + 2)
	b:SetScript("OnEnter", function(self)
		self.face:SetLine(C.accent); self.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Quest details"), 1, 1, 1)
		tip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		self.face:SetLine(C.muted); self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
		QL.Tip():Hide()
	end)
	b:SetScript("OnClick", function(self) if self.questId then QL.StepsToggleInfo(self.questId) end end)
	b:Hide()
	return b
end

local function toolButton(parent, label, w, onClick, tipText, primary)
	local b = QL.Theme.ModernButton(parent, w, 24, primary)
	b:SetLabel(label)
	b:SetScript("OnClick", onClick)
	addTip(b, tipText)
	return b
end

-- a glyph button with a thin rounded line (the tools row)
local function iconButton(parent, file, onClick, tipText)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = T.IconButton(parent, MEDIA .. file, 26)
	b.face = T.RoundCard(b, { 0, 0, 0, 0 }, C.line, 6)
	b.icon:ClearAllPoints()
	b.icon:SetPoint("CENTER")
	b.icon:SetSize(14, 14)
	b:SetScript("OnClick", onClick)
	addTip(b, tipText)
	function b:SetUsable(on)
		self:SetEnabled(on)
		self:SetAlpha(on and 1 or 0.4)
	end
	return b
end

-- a word or sign with no frame around it (‹ › and the counter): muted, lit on hover
local function flatButton(parent, label, size, onClick, tipText)
	local C = QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b.label = textRow(b, size, C.muted, true, true)
	b.label:SetPoint("CENTER")
	b.color = C.muted
	function b:SetColor(c) self.color = c; self.label:SetTextColor(c[1], c[2], c[3], 1) end
	function b:SetLabel(text)
		-- `rewrite`: a text set while the font was not ready stays invisible on this client until it is
		-- written again (T.RewriteAllTexts); a label that keeps the same words for many refreshes (the stop
		-- counter) would never be, so it is cleared and written every time
		if self.rewrite then self.label:SetText(" ") end
		self.label:SetText(text)
		local w = QL.Theme.TextWidth(self.label)
		local wide = w > 0 and w or #text * 7
		-- an unsized text that was first set empty comes out 1 x 0 on this client (/ql steps text: "width=1
		-- height=0") and is not drawn: give it the size it measured, every time the words change
		self.label:SetSize(wide + 2, size + 4)
		self:SetSize(math.max(18, wide + 8), size + 10)
	end
	function b:SetUsable(on)
		self:SetEnabled(on)
		self:SetAlpha(on and 1 or 0.35)
	end
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self) self.label:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	b:SetScript("OnLeave", function(self) local c = self.color; self.label:SetTextColor(c[1], c[2], c[3], 1) end)
	addTip(b, tipText)
	b:SetLabel(label)
	return b
end

-- a row that folds a list open and shut: an icon, a text and a chevron on the right
local function foldRow(parent, iconFile, iconColor, onClick)
	local C = QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(20)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture(MEDIA .. iconFile)
	b.icon:SetSize(13, 13)
	b.icon:SetPoint("LEFT", 0, 0)
	tint(b.icon, iconColor)
	b.text = textRow(b, 12, C.text)
	b.text:SetPoint("LEFT", 22, 0)
	b.text:SetPoint("RIGHT", -22, 0)
	b.text:SetJustifyH("LEFT")
	if b.text.SetWordWrap then b.text:SetWordWrap(false) end
	b.chev = b:CreateTexture(nil, "ARTWORK")
	b.chev:SetSize(12, 12)
	b.chev:SetPoint("RIGHT", -4, 0)
	tint(b.chev, C.muted)
	function b:SetOpen(open) self.open = open and true or false; self.chev:SetTexture(MEDIA .. (open and "step_chev" or "step_chev_r")) end
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1); tint(self.chev, C.text) end)
	b:SetScript("OnLeave", function(self) tint(self.chev, C.muted) end)
	b:SetOpen(false)
	return b
end

local function openSearch()
	if QL.ToggleWindow and not (QuestLineageFrame and QuestLineageFrame.IsShown and QuestLineageFrame:IsShown()) then QL.ToggleWindow() end
	if QL.ShowPage then QL.ShowPage("search") end
end

local function shownStop()
	return lastModel and lastModel.stops[viewIndex or lastModel.current]
end

local function hline(parent)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetTexture(QL.Theme.WHITE)
	t:SetHeight(1)
	local c = QL.Theme.HUD.line
	t:SetVertexColor(c[1], c[2], c[3], 1)
	return t
end

local function build()
	local T, C = QL.Theme, QL.Theme.HUD
	frame = CreateFrame("Frame", "QuestLineageSteps", UIParent)
	frame:SetWidth(curW())
	frame:SetHeight(200)
	frame:SetScale(stepsScaleValue())
	local p = QL.DB().stepsPoint
	if type(p) == "table" and p[1] then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80) end
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) if not QL.DB().currentLocked then self:StartMoving() end end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint(); self:PlaceSideTabs() end)
	frame.face = T.RoundCard(frame, { QL.Theme.PanelA(0.97) }, C.line, 10)
	local top = frame:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 14, -1); top:SetPoint("TOPRIGHT", -14, -1)
	top:SetHeight(2)
	T.Gradient(top, "HORIZONTAL", C.accent, C.accent2)

	-- the route as a tab: its name and level band, × puts it aside (it waits in My routes); a click on
	-- the tab opens My routes
	local tab = CreateFrame("Button", nil, frame)
	tab:SetHeight(26)
	tab:SetPoint("TOPLEFT", 10, -10)
	tab.face = T.RoundCard(tab, { C.accent[1], C.accent[2], C.accent[3], 0.07 }, { 0, 0, 0, 0 }, 6)
	tab.under = tab:CreateTexture(nil, "ARTWORK")
	tab.under:SetTexture(T.WHITE)
	tab.under:SetPoint("BOTTOMLEFT", 2, 0); tab.under:SetPoint("BOTTOMRIGHT", -2, 0)
	tab.under:SetHeight(2)
	tint(tab.under, C.accent)
	tab:SetScript("OnClick", function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end)
	addTip(tab, function()
		if not lastModel or (lastModel.idle and not lastModel.finished) then return nil end
		return (lastModel.title or "") .. "  ·  " .. L("My routes")
	end)
	frame.tab = tab
	frame.title = textRow(tab, 12, C.text, true, true)
	frame.title:SetPoint("LEFT", 10, 1)
	frame.title:SetJustifyH("LEFT")
	if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
	frame.band = textRow(tab, 11, C.muted, nil, true)
	frame.band:SetJustifyH("LEFT")
	frame.close = flatButton(tab, "×", 14, function()
		if QL.ParkRoute then QL.ParkRoute() end
	end, L("Put the guide aside: it waits in My routes"))
	frame.close:SetPoint("RIGHT", -2, 1)
	frame.mini = toolButton(frame, "-", 24, function() QL.Set("stepsMinimized", not QL.DB().stepsMinimized); QL.RefreshSteps() end, L("Fold or unfold the window"))
	frame.mini:SetHeight(24)
	frame.mini:SetPoint("TOPRIGHT", -10, -11)
	frame.add = toolButton(frame, "+", 24, function() if QL.OpenPlan then QL.OpenPlan() end end, L("A new guide: open My adventure"))
	frame.add:SetPoint("RIGHT", frame.mini, "LEFT", -4, 0)
	tab:SetPoint("RIGHT", frame.add, "LEFT", -6, 0)

	-- the stop counter between ‹ ›, and the tools as glyphs
	frame.prev = flatButton(frame, "‹", 18, function() QL.StepsBrowse(-1) end, L("Previous stop"))
	frame.counter = flatButton(frame, "", 14, function() QL.StepsBrowse(nil) end, L("Back to the current stop"))
	frame.counter.rewrite = true
	if type(frame.counter.label.SetDrawLayer) == "function" then frame.counter.label:SetDrawLayer("OVERLAY", 7) end
	frame.counter:SetPoint("LEFT", frame.prev, "RIGHT", 0, 0)
	frame.next = flatButton(frame, "›", 18, function() QL.StepsBrowse(1) end, L("Next stop"))
	frame.next:SetPoint("LEFT", frame.counter, "RIGHT", 0, 0)
	frame.more = iconButton(frame, "svc_more", function() QL.StepsMenu() end, L("More"))
	frame.search = iconButton(frame, "nav_search", openSearch, L("Search quests, creatures and items"))
	frame.search:SetPoint("RIGHT", frame.more, "LEFT", -6, 0)
	frame.map = iconButton(frame, "step_pin", function()
		local stop = shownStop()
		if stop and stop.point and QL.ShowSpotOnWorldMap then QL.ShowSpotOnWorldMap(stop.point) end
	end, L("Show this stop on the map"))
	frame.map:SetPoint("RIGHT", frame.search, "LEFT", -6, 0)
	frame.skip = iconButton(frame, "step_skip", function()
		local stop = lastModel and lastModel.stops[lastModel.current]
		local step = stop and stop.lead
		if not step then for _, s in ipairs(stop and stop.steps or {}) do if not s.done then step = s; break end end end
		if step and QL.PostponeCurrent then QL.PostponeCurrent(step.id) end
	end, L("Do this stop later: it goes to the end of the route"))
	frame.skip:SetPoint("RIGHT", frame.map, "LEFT", -6, 0)
	frame.sep1 = hline(frame)

	-- the stop: ONE card (design "Journey", 2026-12-08): the giver's 3D face, what to do, who and where,
	-- two buttons; a click on it points the arrow at the stop
	local head = CreateFrame("Button", nil, frame)
	head.face = T.RoundCard(head, { 0.085, 0.125, 0.235, 1 }, { 0.51, 0.42, 0.2, 1 }, 14)
	-- the face: a frozen 3D portrait (a creature that is not known: the sign of talk or work)
	head.pframe = CreateFrame("Frame", nil, head)
	head.pframe:SetSize(52, 52)
	head.pframe:SetPoint("TOPLEFT", 14, -14)
	head.pframe.face = T.RoundCard(head.pframe, { 0.17, 0.15, 0.3, 1 }, { 0.47, 0.39, 0.78, 1 }, 10)
	head.icon = head.pframe:CreateTexture(nil, "ARTWORK")
	head.icon:SetSize(22, 22)
	head.icon:SetPoint("CENTER")
	head.model = QL.NewCreatureModel and QL.NewCreatureModel(head.pframe) or nil
	if head.model then
		head.model:SetPoint("TOPLEFT", 3, -3)
		head.model:SetPoint("BOTTOMRIGHT", -3, 3)
		head.model:Hide()
	end
	-- the quest mark on the face's corner (! to take, ? to hand in), above the model
	head.badgeFrame = CreateFrame("Frame", nil, head.pframe)
	head.badgeFrame:SetAllPoints()
	head.badgeFrame:SetFrameLevel((head.pframe:GetFrameLevel() or 1) + 6)
	head.badge = head.badgeFrame:CreateTexture(nil, "OVERLAY")
	head.badge:SetSize(16, 16)
	head.badge:SetPoint("BOTTOMRIGHT", 5, -5)
	head.tag = T.Pill(head)
	head.tag:SetPoint("TOPLEFT", 76, -14)
	head.tag:SetHeight(18)
	-- a click points the arrow at the stop (the pin button shows it on the map); the current stop while
	-- off route = back to the route
	head:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	head:SetScript("OnClick", function(self, button)
		local stop = shownStop()
		if not stop then return end
		-- a right click: the card of the stop's quest (it unfolds under its row in the list)
		if button == "RightButton" then
			local step = stop.lead
			if not step then for _, s in ipairs(stop.steps) do if not s.done then step = s; break end end end
			if step and step.id then QL.StepsToggleInfo(step.id) end
			return
		end
		local isCurrent = lastModel and lastModel.stops[lastModel.current] == stop
		if isCurrent and QL.RouteOff and QL.RouteOff() and QL.ResumeRoute then QL.ResumeRoute(); QL.RefreshSteps(); return end
		local step = stop.lead
		if not step then for _, s in ipairs(stop.steps) do if not s.done then step = s; break end end end
		if step and QL.SetArrowTarget then QL.SetArrowTarget(step.id) end
		QL.RefreshSteps()
	end)
	addTip(head, function() local s = shownStop(); return s and s.verb and L("Click: point the arrow here  ·  Right-click: quest info") or nil end)
	frame.head = head
	-- an x at the head's right: take this quest out of the route (it stays in your log)
	do
		local rb = CreateFrame("Button", nil, head)
		rb:SetSize(22, 22)
		rb:SetPoint("TOPRIGHT", -8, -6)
		rb:SetFrameLevel((head:GetFrameLevel() or 1) + 2)
		rb.label = T.Text(rb, 15, C.muted, nil, true)
		rb.label:SetPoint("CENTER")
		rb.label:SetText("×")
		rb:SetScript("OnEnter", function(self)
			self.label:SetTextColor(1, 0.45, 0.45, 1)
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
			tip:AddLine(L("Take this quest out of the route"), 1, 1, 1)
			tip:AddLine(L("It stays in your quest log; plans leave it out. Plan > Can be added brings it back."), 0.7, 0.7, 0.7, true)
			tip:Show()
		end)
		rb:SetScript("OnLeave", function(self) self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1); QL.Tip():Hide() end)
		rb:SetScript("OnClick", function(self) if self.questId then QL.StepsRemoveFromRoute(self.questId) end end)
		head.remove = rb
	end
	head.info = infoButton(head)
	local green = T.STATUS.done
	frame.person = textRow(head, 15, C.text, true)
	frame.person:SetJustifyH("LEFT")
	frame.person:SetPoint("TOPLEFT", 76, -36)
	frame.zone = textRow(head, 11, C.muted)
	frame.zone:SetJustifyH("LEFT")
	head.dungeon = textRow(head, 11, { 0.74, 0.69, 0.94, 1 }, true)
	head.dungeon:SetJustifyH("LEFT")
	head.dist = textRow(head, 11, { green[1], green[2], green[3], 1 }, true)
	head.dist:SetJustifyH("LEFT")
	-- what to do at the stop and how far, as one line of text (the card says it with its tag; the menu
	-- and the tests use this)
	frame.action = textRow(head, 12, C.accent, true)
	frame.action:SetJustifyH("LEFT")
	frame.action:Hide()
	-- the two buttons: point the arrow (the stop itself, or back to the route), and the map
	head.go = toolButton(head, L("Point the arrow here"), 180, function()
		local stop = shownStop()
		if not stop then return end
		local isCurrent = lastModel and lastModel.stops[lastModel.current] == stop
		if isCurrent and QL.RouteOff and QL.RouteOff() and QL.ResumeRoute then QL.ResumeRoute(); QL.RefreshSteps(); return end
		local step = stop.lead
		if not step then for _, s in ipairs(stop.steps) do if not s.done then step = s; break end end end
		if step and QL.SetArrowTarget then QL.SetArrowTarget(step.id) end
		QL.RefreshSteps()
	end, nil, true)
	head.go:SetHeight(26)
	head.where = toolButton(head, L("Show on the map"), 140, function()
		local stop = shownStop()
		if stop and stop.point and QL.ShowSpotOnWorldMap then QL.ShowSpotOnWorldMap(stop.point) end
	end, nil, false)
	head.where:SetHeight(26)

	-- the middle of the window (the stop's work, the lists) scrolls when it does not fit: its rows live in
	-- frame.content, whose y positions start at 0 at its top; the footer hangs under it on frame.foot
	frame.scroll = T.Scroll(frame)
	frame.content = frame.scroll.child
	-- the stop's card lives in the scrolling part, at its top
	frame.head:SetParent(frame.content)
	frame.head:SetFrameLevel((frame.content:GetFrameLevel() or 1) + 4)
	frame.taskHead = textRow(frame.content, 10, C.muted, true)
	frame.segs = {}
	frame.foot = CreateFrame("Frame", nil, frame)
	frame.foot:SetSize(1, 1)

	frame.steps, frame.lines, frame.thens, frame.todos, frame.nears, frame.outs = {}, {}, {}, {}, {}, {}
	-- the finished work of the stop, folded on one row
	frame.doneRow = foldRow(frame.content, "step_check", T.STATUS.done, function()
		QL.Set("stepsDoneOpen", not QL.DB().stepsDoneOpen); QL.RefreshSteps()
	end)
	-- a note when the route leaves the zone
	-- (a row of its own, like every list row: texts made straight on the window did not show in game)
	frame.notes = {}
	-- the quests of your log the route does not take
	frame.outRow = foldRow(frame.content, "step_cross", C.muted, function()
		QL.Set("stepsOutsideOpen", not QL.DB().stepsOutsideOpen); QL.RefreshSteps()
	end)
	-- open, while a route runs: all of them into the route at once
	frame.outAll = CreateFrame("Button", nil, frame.outRow)
	frame.outAll:SetSize(90, 18)
	frame.outAll:SetPoint("RIGHT", frame.outRow, "RIGHT", -22, 0)
	frame.outAll.label = textRow(frame.outAll, 11, C.accent, true)
	frame.outAll.label:SetPoint("RIGHT", 0, 0)
	frame.outAll.label:SetJustifyH("RIGHT")
	frame.outAll:SetScript("OnEnter", function(self) self.label:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	frame.outAll:SetScript("OnLeave", function(self) self.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1) end)
	frame.outAll:SetScript("OnClick", function(self) if self.ids then addToRoute(self.ids) end end)
	frame.outAll:Hide()
	-- under it, open: only those that fit the route (QL.RouteFit good)
	frame.outFit = CreateFrame("Button", nil, frame.content)
	frame.outFit:SetSize(200, 18)
	local green = T.STATUS.done
	frame.outFit.label = textRow(frame.outFit, 11, { green[1], green[2], green[3], 1 }, true)
	frame.outFit.label:SetPoint("LEFT", 0, 0)
	frame.outFit.label:SetJustifyH("LEFT")
	frame.outFit:SetScript("OnEnter", function(self) self.label:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	frame.outFit:SetScript("OnLeave", function(self) local g = T.STATUS.done; self.label:SetTextColor(g[1], g[2], g[3], 1) end)
	frame.outFit:SetScript("OnClick", function(self) if self.ids then addToRoute(self.ids) end end)
	addTip(frame.outFit, L("Only the quests that fit your route (green): on your way, at your level"))
	frame.outFit:Hide()
	-- off the route (the arrow was turned elsewhere by hand): one click goes back
	-- with no route: the way to start one
	frame.start = toolButton(frame, L("Start a guide"), 130, function() if QL.OpenPlan then QL.OpenPlan() end end, L("Open My adventure to plan a guide and start it"), true)
	frame.back = toolButton(frame, L("Back to route"), 120, function() if QL.ResumeRoute then QL.ResumeRoute() end; QL.RefreshSteps() end, L("The route waits: the arrow goes to its next stop again"), true)
	frame.nearHead = textRow(frame.content, 10, C.accent, true)
	-- the next stop, then the rest
	frame.nexts = {}
	frame.thenHead = textRow(frame.content, 10, C.dim, true)
	frame.todoHead = textRow(frame.content, 10, C.dim, true)
	-- "Show all (n)" / "Show fewer" under the THEN list
	frame.expand = toolButton(frame.content, "", 130, function() QL.Set("stepsThenOpen", not QL.DB().stepsThenOpen); QL.RefreshSteps() end, nil)
	-- the footer: the level pace and how far the route is
	frame.sep2 = hline(frame)
	frame.paceIcon = frame:CreateTexture(nil, "ARTWORK")
	frame.paceIcon:SetTexture(MEDIA .. "step_up")
	frame.paceIcon:SetSize(13, 13)
	tint(frame.paceIcon, T.STATUS.done)
	frame.pace = textRow(frame, 12, C.text)
	frame.pace:SetJustifyH("LEFT")
	frame.bar = T.Bar(frame, 5)
	frame.percent = textRow(frame, 12, C.text, true)
	frame.percent:SetJustifyH("RIGHT")
	-- what the bar counts: "Route · 8/8 stops"
	frame.barLabel = textRow(frame, 11, C.muted)
	frame.barLabel:SetJustifyH("LEFT")
	-- the route finished: a card (Route.lua QL.NoteFinishedRoute) with what it gave and what comes next
	local fin = {}
	fin.disc = frame:CreateTexture(nil, "ARTWORK")
	fin.disc:SetTexture(MEDIA .. "disc")
	fin.disc:SetSize(36, 36)
	tint(fin.disc, T.STATUS.done, 0.18)
	fin.ring = frame:CreateTexture(nil, "ARTWORK", nil, 1)
	fin.ring:SetTexture(MEDIA .. "ring")
	fin.ring:SetSize(36, 36)
	fin.ring:SetPoint("CENTER", fin.disc, "CENTER")
	tint(fin.ring, T.STATUS.done)
	fin.tick = frame:CreateTexture(nil, "OVERLAY")
	fin.tick:SetTexture(MEDIA .. "step_check")
	fin.tick:SetSize(18, 18)
	fin.tick:SetPoint("CENTER", fin.disc, "CENTER")
	tint(fin.tick, T.STATUS.done)
	fin.title = textRow(frame, 16, C.text, true)
	fin.title:SetJustifyH("LEFT")
	fin.sub = textRow(frame, 11, C.muted)
	fin.sub:SetJustifyH("LEFT")
	fin.tiles = {}
	for i = 1, 3 do
		local tile = CreateFrame("Frame", nil, frame)
		tile:SetHeight(52)
		tile.face = T.RoundCard(tile, { C.accent[1], C.accent[2], C.accent[3], 0.05 }, C.line, 8)
		tile.value = textRow(tile, 15, i == 2 and C.accent or C.text, true)
		tile.value:SetPoint("TOP", 0, -10)
		tile.key = textRow(tile, 10, C.muted)
		tile.key:SetPoint("TOP", tile.value, "BOTTOM", 0, -4)
		fin.tiles[i] = tile
	end
	fin.level = textRow(frame, 12, C.text)
	fin.level:SetJustifyH("LEFT")
	fin.bar = T.Bar(frame, 6)
	fin.sep = hline(frame)
	fin.head = textRow(frame, 10, C.dim, true)
	fin.newRoute = toolButton(frame, "", 200, function(self)
		if self.ids and #self.ids > 0 and QL.StartRoute then QL.StartRoute(self.ids) end
	end, L("A route of these quests, nearest first from here"), true)
	fin.plan = toolButton(frame, L("New plan"), 140, function() if QL.OpenPlan then QL.OpenPlan() end end, L("Open My adventure to plan a guide"))
	fin.close = toolButton(frame, L("Close"), 140, function()
		if QL.DismissFinishedRoute then QL.DismissFinishedRoute() end
		QL.RefreshSteps()
	end, nil)
	frame.fin = fin
	-- the side tabs: small tabs peeking out of the window's side, on the side towards the middle of the
	-- screen (the window on the left half: its right side; on the right half: its left), one under the
	-- other; they slide out a little under the mouse (no tooltip: it would cover the tab). The first, with
	-- QuestLineage's mark, opens or closes the main window; the second, a gear, the settings.
	local TAB_H, TAB_GAP = 36, 6
	local function sideTab(name, icon, size, row, onClick, tinted)
		local tab = CreateFrame("Button", name, frame)
		tab:SetSize(34, TAB_H)
		tab:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
		tab.face = T.RoundCard(tab, { QL.Theme.PanelA(0.97) }, C.line, 8)
		tab.icon = tab:CreateTexture(nil, "ARTWORK")
		tab.icon:SetTexture(MEDIA .. icon)
		tab.icon:SetSize(size, size)
		if tinted then tint(tab.icon, C.muted) end
		tab.glow = tab:CreateTexture(nil, "BORDER")
		tab.glow:SetTexture(MEDIA .. "disc")
		tab.glow:SetSize(30, 30)
		tab.glow:SetPoint("CENTER", tab.icon, "CENTER")
		tint(tab.glow, C.accent, 0)
		function tab:Place(out)
			local right = false
			local left, width = frame.GetLeft and frame:GetLeft(), frame.GetWidth and frame:GetWidth()
			local screen = UIParent and UIParent.GetWidth and UIParent:GetWidth()
			if type(left) == "number" and type(width) == "number" and type(screen) == "number" and screen > 0 then
				right = left + width / 2 < screen / 2
			end
			self.right = right
			local slide = out and 6 or 0
			local y = -12 - (row - 1) * (TAB_H + TAB_GAP)
			self:ClearAllPoints()
			self.icon:ClearAllPoints()
			if right then
				self:SetPoint("TOPLEFT", frame, "TOPRIGHT", -8 + slide, y)
				self.icon:SetPoint("CENTER", 4, 0)
			else
				self:SetPoint("TOPRIGHT", frame, "TOPLEFT", 8 - slide, y)
				self.icon:SetPoint("CENTER", -4, 0)
			end
		end
		tab:SetScript("OnClick", onClick)
		tab:SetScript("OnEnter", function(self)
			self:Place(true)
			tint(self.glow, C.accent, 0.22)
			if tinted then tint(self.icon, C.accent) end
		end)
		tab:SetScript("OnLeave", function(self)
			self:Place(false)
			tint(self.glow, C.accent, 0)
			if tinted then tint(self.icon, C.muted) end
		end)
		tab:Place(false)
		return tab
	end
	frame.mainTab = sideTab("QuestLineageStepsMainTab", "icon", 22, 1, function()
		if QL.ToggleWindow then QL.ToggleWindow() end
	end)
	frame.settingsTab = sideTab("QuestLineageStepsSettingsTab", "gear", 18, 2, function()
		if QL.ToggleOptions then QL.ToggleOptions() end
	end, true)
	-- both tabs follow the window to its side
	function frame:PlaceSideTabs()
		if self.mainTab then self.mainTab:Place(false) end
		if self.settingsTab then self.settingsTab:Place(false) end
	end

	-- the size grip at the bottom right: drag to set the width (the height follows the text)
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -1, 1)
	for i, len in ipairs({ 10, 6 }) do
		local bar = grip:CreateTexture(nil, "OVERLAY")
		bar:SetTexture(T.WHITE)
		bar:SetSize(len, 2)
		bar:SetPoint("BOTTOMRIGHT", -3, 3 + (i - 1) * 4)
		bar:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.9)
	end
	grip:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonUp")
	grip:SetScript("OnMouseDown", function(self, button)
		if button == "RightButton" then return end
		if GetCursorPosition then
			self.startX, self.startY = GetCursorPosition()
			self.startW = curW()
			self.startH = (frame.GetHeight and frame:GetHeight()) or 300
			self.sizing = true
		end
	end)
	grip:SetScript("OnMouseUp", function(self, button)
		self.sizing = nil
		-- a right click gives the height back to the content (automatic)
		if button == "RightButton" then QL.Set("stepsHeight", 0); QL.RefreshSteps() end
	end)
	grip:SetScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_TOP")
		tip:AddLine(L("Drag to change the size"), 1, 1, 1)
		tip:AddLine(L("Right-click: automatic height"), 0.7, 0.7, 0.7)
		tip:Show()
	end)
	grip:SetScript("OnLeave", function() QL.Tip():Hide() end)
	frame.grip = grip
	frame:SetScript("OnUpdate", function(self)
		if not (grip.sizing and GetCursorPosition) then return end
		local x, y = GetCursorPosition()
		local scale = self.GetEffectiveScale and self:GetEffectiveScale() or 1
		if not (scale > 0) then scale = 1 end
		local w = math.max(W_MIN, math.min(W_MAX, (grip.startW or 340) + (x - (grip.startX or x)) / scale))
		-- dragging down makes it taller (the cursor's y falls)
		local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
		local h = math.max(H_MIN, math.min(screenH * 0.9, (grip.startH or 300) + ((grip.startY or y) - y) / scale))
		local changed = false
		if math.abs(w - curW()) >= 1 then QL.DB().stepsWidth = w; changed = true end
		if y and math.abs(h - (tonumber(QL.DB().stepsHeight) or 0)) >= 2 and math.abs(h - (grip.startH or h)) >= 2 then
			QL.DB().stepsHeight = h; changed = true
		end
		if changed then QL.RefreshSteps() end
	end)
	-- once laid out the window is re-anchored at its top left
	frame:HookScript("OnShow", function()
		if C_Timer and C_Timer.After then C_Timer.After(0, function() anchorTopLeft(); frame:PlaceSideTabs() end) else anchorTopLeft() end
	end)
	-- the first show writes every text again a moment later (a font not loaded yet draws nothing)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(frame) end
	frame:Hide()
end

local ROW_W = W - 28 -- inside the 14 px margins (set on every draw from curW())

-- set a text's width (it wraps) and give back its height, never less than minH
local function fit(fs, width, minH)
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	fs:SetWidth(width)
	local h = fs.GetStringHeight and fs:GetStringHeight()
	minH = G(minH or 14)
	if type(h) ~= "number" or h < minH then h = minH end
	return h
end

local function linePool(pool, i, size, color)
	local row = pool[i]
	if not row then
		row = CreateFrame("Button", nil, frame.content)
		row:SetWidth(ROW_W)
		row.mark = row:CreateTexture(nil, "ARTWORK")
		row.mark:SetTexture(MEDIA .. "ring")
		row.mark:SetSize(10, 10)
		row.mark:SetPoint("TOPLEFT", 0, -3)
		row.text = textRow(row, size, color)
		row.text:SetPoint("TOPLEFT", 16, 0)
		row.text:SetJustifyH("LEFT")
		row.text:SetJustifyV("TOP")
		-- a counted objective: the number on the right and a thin bar under it
		row.count = textRow(row, size, color, true)
		row.count:SetPoint("TOPRIGHT", 0, 0)
		row.count:SetJustifyH("RIGHT")
		row.bar = QL.Theme.Bar(row, 2)
		row.bar:SetPoint("BOTTOMLEFT", 16, 0)
		row.bar:SetPoint("BOTTOMRIGHT", 0, 0)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				if self.questId then QL.StepsToggleInfo(self.questId) end
			elseif self.action then self.action() elseif self.questId then QL.Open(self.questId) end
		end)
		-- a row may carry a tooltip (row.tip = function(tip) ... end; putRow clears it)
		row:SetScript("OnEnter", function(self)
			if not self.tip then return end
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			local ok, err = pcall(self.tip, tip)
			if not ok then QL.Debug("steps tip: " .. tostring(err)) end
			tip:Show()
		end)
		row:SetScript("OnLeave", function(self) if self.tip then QL.Tip():Hide() end end)
		pool[i] = row
	end
	return row
end

-- quests of your log into the running route, each where it lengthens the way least (QL.AddRouteQuest /
-- QL.MergeIntoRoute); a dungeon quest is asked about first, as everywhere else quests join a route
function addToRoute(ids)
	if not (QL.RouteActive and QL.RouteActive()) or #ids == 0 then return end
	local function go(list)
		if not list or #list == 0 then return end
		if #list == 1 and QL.AddRouteQuest then
			QL.AddRouteQuest(list[1], QL.RouteToken and QL.RouteToken())
		elseif QL.MergeIntoRoute then
			QL.MergeIntoRoute(list)
		end
		QL.RefreshSteps()
	end
	if QL.AskDungeonQuests then QL.AskDungeonQuests(ids, go) else go(ids) end
end

-- Take a quest out of the running route: it stays in your log (not abandoned, not counted as done); the
-- plans leave it out from now on (Plan > Can be added brings it back).
function QL.StepsRemoveFromRoute(id)
	if not (id and QL.RemoveRouteQuest) then return false end
	local title = QL.QuestTitle(id)
	-- the quests of the route that need this one done first go with it (they could not be taken)
	local follow = QL.RouteDependents and QL.RouteDependents(id) or {}
	if not QL.RemoveRouteQuest(id) then return false end
	if QL.AdventureRemoveQuest then pcall(QL.AdventureRemoveQuest, id) end
	local names = {}
	for _, q in ipairs(follow) do
		if QL.RemoveRouteQuest(q) then
			names[#names + 1] = tostring(QL.QuestTitle(q))
			if QL.AdventureRemoveQuest then pcall(QL.AdventureRemoveQuest, q) end
		end
	end
	local text = L("Taken out of the route: %s (it stays in your quest log)"):format(tostring(title))
	if #names > 0 then text = text .. " " .. L("Taken out with it, they need it first: %s"):format(table.concat(names, ", ")) end
	QL.Print(text, "info")
	QL.RefreshSteps()
	return true
end

-- a small "x" at the right of a row of work the route could not do (made once per row)
local function removeButton(row)
	if row.rem then return row.rem end
	local C = QL.Theme.HUD
	local b = CreateFrame("Button", nil, row)
	b:SetSize(18, 16)
	b:SetPoint("TOPRIGHT", 0, 0)
	b.label = textRow(b, 13, C.muted, true, true)
	b.label:SetPoint("CENTER")
	b.label:SetText("×")
	b:SetScript("OnEnter", function(self)
		self.label:SetTextColor(1, 0.45, 0.45, 1)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Take this quest out of the route"), 1, 1, 1)
		tip:AddLine(L("It stays in your quest log; plans leave it out. Plan > Can be added brings it back."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	b:SetScript("OnLeave", function(self) self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1); QL.Tip():Hide() end)
	b:SetScript("OnClick", function(self) if self.questId then QL.StepsRemoveFromRoute(self.questId) end end)
	b:Hide()
	row.rem = b
	return b
end

-- a small "+ Add" on the right of a row of the quests the route does not take (made once per row)
local function addButton(row)
	if row.add then return row.add end
	local C = QL.Theme.HUD
	local b = CreateFrame("Button", nil, row)
	b:SetSize(50, 16)
	b:SetPoint("TOPRIGHT", 0, 0)
	b.label = textRow(b, 11, C.accent, true, true)
	b.label:SetPoint("RIGHT", 0, 0)
	b.label:SetJustifyH("RIGHT")
	b:SetScript("OnEnter", function(self)
		self.label:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Add to the route: it goes where the way grows least"), 1, 1, 1)
		tip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		self.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		QL.Tip():Hide()
	end)
	b:SetScript("OnClick", function(self) if self.questId then addToRoute({ self.questId }) end end)
	b:Hide()
	row.add = b
	return b
end

local function hidePool(pool, from)
	for i = from, #pool do pool[i]:Hide() end
end

-- one row of a list: the text wraps in full, the row is as tall as it needs; returns the next y.
-- indent moves a row (an objective under its step) to the right
local function putRow(row, y, text, color, alpha, markFile, markColor, questId, indent, count)
	indent = indent or 0
	row.questId = questId
	row.action = nil
	row.tip = nil
	if row.add then row.add:Hide() end
	if row.rem then row.rem:Hide() end
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 14 + indent, y)
	row:SetWidth(ROW_W - indent)
	row.text:SetText(text)
	row.text:SetTextColor(color[1], color[2], color[3], alpha or 1)
	-- a counted objective keeps room for its number on the right and gets a bar under the text
	local room = count and (count.text and 84 or 52) or (row.wantAdd and 56 or 0)
	local h = fit(row.text, ROW_W - indent - 16 - room, 14)
	if count then
		local cc = count.done and QL.Theme.STATUS.done or (count.color or QL.Theme.HUD.text)
		row.count:SetTextColor(cc[1], cc[2], cc[3], 1)
		row.count:Show()
		if count.text then
			-- a label (the XP of a quest): never wrapped, no bar
			row.count:SetText(count.text)
			row.bar:Hide()
		else
			row.count:SetText(("%d/%d"):format(count.have, count.need))
			row.bar:SetValue(count.need > 0 and (count.have / count.need) or 0, count.done and QL.Theme.STATUS.done or nil)
			row.bar:Show()
			h = h + 4
		end
	else
		row.count:Hide()
		row.bar:Hide()
	end
	row:SetHeight(h + 2)
	row.mark:SetTexture(MEDIA .. markFile)
	row.mark:SetVertexColor(markColor[1], markColor[2], markColor[3], 1)
	row:Show()
	return y - (h + 6)
end

-- the colour of a fit: green fits, orange look first, red does not
local function fitColor(verdict)
	local S = QL.Theme.STATUS
	if verdict == "good" then return S.done end
	if verdict == "warn" then return S.toolow end
	if verdict == "bad" then return S.closed end
	return QL.Theme.HUD.dim
end
local FIT_MARK = { good = "✓", warn = "!", bad = "✗" }
local FIT_VERDICT = { good = "Fits your route", warn = "Look before you add it", bad = "Does not fit your route" }

-- the tooltip of a quest outside the route: the quest itself (QL.FillQuestTooltip), then ROUTE FIT
-- with each reason in its colour and the verdict
function QL.StepsFitTooltip(tip, id, fit)
	local ctx = QL.Context()
	if QL.FillQuestTooltip then QL.FillQuestTooltip(tip, id, ctx) else tip:AddLine(QL.QuestTitle(id), 1, 1, 1) end
	if not fit then return end
	local C = QL.Theme.HUD
	tip:AddLine(" ")
	tip:AddLine(L("ROUTE FIT"), C.dim[1], C.dim[2], C.dim[3])
	for _, r in ipairs(fit.reasons) do
		local c = fitColor(r.kind)
		tip:AddLine((FIT_MARK[r.kind] or "·") .. "  " .. r.text, c[1], c[2], c[3], true)
	end
	local c = fitColor(fit.verdict)
	tip:AddLine(L(FIT_VERDICT[fit.verdict] or ""), c[1], c[2], c[3])
end

-- a quest of your log the route does not take: a ring in the colour of its fit, "[lv] name", under it
-- one line why (QL.RouteFitBrief) in that colour; "+ Add" on the right while a route runs; the
-- tooltip says the quest and how it fits
function QL.StepsOutsideRow(row, y, item, routing)
	local C = QL.Theme.HUD
	local fit = item.fit
	local fc = fitColor(fit and fit.verdict)
	local label = (item.level and ("[" .. item.level .. "] ") or "") .. item.text .. QL.StepsDungeonTag(item.id)
	local brief = QL.RouteFitBrief and QL.RouteFitBrief(fit)
	if brief and brief ~= "" then
		local lc = (fit.verdict == "good") and C.muted or fc
		label = label .. "\n" .. hex(lc) .. brief .. "|r"
	end
	row.wantAdd = routing
	local nextY = putRow(row, y, label, C.text, 1, "ring", fit and fc or C.dim, item.id, 22)
	row.wantAdd = nil
	local id = item.id
	row.tip = function(tip) QL.StepsFitTooltip(tip, id, fit) end
	if routing then
		local add = addButton(row)
		add.questId = id
		add.label:SetText(L("+ Add"))
		add:ClearAllPoints()
		add:SetPoint("TOPRIGHT", 0, 0)
		add:Show()
	end
	return nextY
end

-- a finished quest the route does not hand in: its name and XP, under it who takes it and where; a
-- click turns the arrow there (the route waits); "+ Add" under the XP while a route runs
function QL.StepsElsewhereRow(row, y, item, routing)
	local C, T = QL.Theme.HUD, QL.Theme
	local text = L("Hand in elsewhere: %s"):format(item.text)
	local where = {}
	if item.who then where[#where + 1] = item.who end
	if item.zone then where[#where + 1] = item.zone end
	if #where > 0 then text = text .. "\n" .. hex(C.muted) .. table.concat(where, "  ·  ") .. "|r" end
	local xp = { text = item.xp and QL.XPText(item.xp) or "", color = C.muted }
	local nextY = putRow(row, y, text, C.text, 1, "mark_query", T.STATUS.ready, item.id, nil, xp)
	local id = item.id
	row.action = function() if QL.SetArrowTarget then QL.SetArrowTarget(id) end; QL.RefreshSteps() end
	if routing then
		local add = addButton(row)
		add.questId = id
		add.label:SetText(L("+ Add"))
		add:ClearAllPoints()
		add:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -18)
		add:Show()
		-- the button sits on the second line: a row with one line grows to hold it
		local h = y - nextY
		if h < 40 then row:SetHeight(34); nextY = y - 40 end
	end
	return nextY
end

-- The "Journey" layout (design chosen by the user, 2026-12-08, mock PoleFoto/onizleme-gorev-listesi-yeni.png):
-- a bar of the route's stops, one card for the stop (the giver's 3D face, what to do, who, where, two
-- buttons), each task a card of its own (level, XP and dungeon as tags, the work's counters inside), the next
-- stops as small cards in two columns. The "done by hand" button is a pill that shows only while the mouse
-- is on the task (or while it is ticked, to undo it): never beside the "i", so a slip cannot tick a step.
local CARD_FILL, CARD_LINE = { 0.07, 0.1, 0.2, 1 }, nil

-- a round sign: a dark disc with a ring in the stage's colour and the picture in it
local function signDisc(parent, size)
	local T = QL.Theme
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	f.face = T.RoundCard(f, { 0.08, 0.12, 0.22, 1 }, { 0.4, 0.45, 0.6, 1 }, size / 2)
	f.icon = f:CreateTexture(nil, "OVERLAY")
	f.icon:SetSize(math.floor(size * 0.55), math.floor(size * 0.55))
	f.icon:SetPoint("CENTER")
	function f:SetSign(file, col)
		self.icon:SetTexture(file)
		tint(self.icon, col)
		self.face:SetFill({ col[1] * 0.16 + 0.04, col[2] * 0.16 + 0.05, col[3] * 0.16 + 0.09, 1 })
		self.face:SetLine({ col[1], col[2], col[3], 1 })
	end
	return f
end

-- tags under a task's name: each a small pill; a new line when the next does not fit
local function putChips(row, x, y, maxX, chips)
	row.chips = row.chips or {}
	local T = QL.Theme
	local cx, cy, lines = x, y, 1
	for i, c in ipairs(chips) do
		local p = row.chips[i]
		if not p then p = T.Pill(row); p:SetHeight(18); row.chips[i] = p end
		p:SetText(c.text, c.color)
		local w = (QL.Theme.TextWidth and QL.Theme.TextWidth(p.text) or 0) + 18
		if w < 30 then w = 30 end
		p:SetWidth(w)
		if cx > x and cx + w > maxX then cx = x; cy = cy + 22; lines = lines + 1 end
		p:ClearAllPoints()
		p:SetPoint("TOPLEFT", row, "TOPLEFT", cx, -cy)
		p:Show()
		cx = cx + w + 6
	end
	for i = #chips + 1, #row.chips do row.chips[i]:Hide() end
	return lines
end

local function stepRow(i)
	local row = frame.steps[i]
	if row then return row end
	local T, C = QL.Theme, QL.Theme.HUD
	row = CreateFrame("Button", nil, frame.content)
	row.card = T.RoundCard(row, CARD_FILL, C.line, 12)
	row.disc = signDisc(row, 24)
	row.disc:SetPoint("TOPLEFT", 12, -11)
	row.icon = row.disc.icon
	row.text = textRow(row, 13, C.text, true)
	row.text:SetPoint("TOPLEFT", 46, -13)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	-- the box to tick by hand: a pill
	local box = CreateFrame("Button", nil, row)
	box:SetHeight(20)
	box.face = T.RoundCard(box, { 0.07, 0.24, 0.19, 1 }, { 0.16, 0.47, 0.35, 1 }, 10)
	box.check = box:CreateTexture(nil, "OVERLAY")
	box.check:SetTexture(MEDIA .. "step_check")
	box.check:SetSize(11, 11)
	box.check:SetPoint("LEFT", 8, 0)
	tint(box.check, T.STATUS.done)
	box.label = textRow(box, 10, { T.STATUS.done[1], T.STATUS.done[2], T.STATUS.done[3], 1 }, true)
	box.label:SetPoint("LEFT", 23, 0)
	box:SetScript("OnClick", function(self)
		local s = self.step
		if s then QL.StepsTick(s.id, s.stage, not s.ticked) end
	end)
	addTip(box, function(self)
		return self.step and (self.step.ticked and L("Done by hand: click to undo") or L("Mark as done by hand (the route lets it go)")) or nil
	end)
	row.box = box
	box:Hide()
	row.info = infoButton(row)
	row.info:ClearAllPoints()
	row.info:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -11)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then
			QL.StepsToggleInfo(self.questId)
		else
			if QL.SetArrowTarget then QL.SetArrowTarget(self.questId) end
			QL.RefreshSteps()
		end
	end)
	-- the box shows while the mouse is anywhere on the task (a child under the mouse takes the OnLeave
	-- from the task, so the task asks every 0.1 s)
	local waited = 0
	row:SetScript("OnUpdate", function(self, dt)
		waited = waited + (dt or 0)
		if waited < 0.1 then return end
		waited = 0
		local b = self.box
		if not b.step or not b.canTick then return end
		local over = self.IsMouseOver and self:IsMouseOver()
		local want = (b.step.ticked == true) or over == true
		if b:IsShown() ~= want then b:SetShown(want) end
	end)
	addTip(row, L("Click: point the arrow  ·  Right-click: quest info"))
	frame.steps[i] = row
	return row
end

-- " [Dungeon: Deadmines]" in the muted colour after a quest done inside a dungeon, raid or battleground,
-- else ""
function QL.StepsDungeonTag(id)
	local d = QL.QuestDungeon and id and QL.QuestDungeon(id)
	if not d then return "" end
	local kind = d.kind == "raid" and L("Raid") or (d.kind == "battleground" and L("Battleground") or L("Dungeon"))
	local C = QL.Theme.HUD
	return " " .. hex(C.muted) .. "[" .. kind .. (d.name and (": " .. d.name) or "") .. "]|r"
end

-- "DUNGEON · Gnomeregan" (raid / battleground likewise), or nil
local function dungeonChip(id)
	local d = QL.QuestDungeon and id and QL.QuestDungeon(id)
	if not d then return nil end
	local kind = d.kind == "raid" and L("Raid") or (d.kind == "battleground" and L("Battleground") or L("Dungeon"))
	return kind:upper() .. (d.name and ("  ·  " .. d.name) or "")
end

-- a task: its sign, its name, tags (level, XP, dungeon) and the "i"; the work's counters follow under it
-- (put by the caller) and closeStep draws the card round all of it. Returns the y under the tags.
local VIOLET = { 0.74, 0.69, 0.94, 1 }
local function putStep(row, y, s)
	local T, C = QL.Theme, QL.Theme.HUD
	row.questId = s.id
	row.box.step = s
	row.top = y
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 14, y)
	row:SetWidth(ROW_W)
	local byHand = s.ticked == true
	local gameDone = s.done and not s.ticked -- the game counted it: no box
	local col, file
	if s.done then
		col, file = T.STATUS.done, "step_check"
	elseif s.stage == "pickup" then
		col, file = T.STATUS.ready, "mark_excl"
	elseif s.stage == "turnin" then
		col, file = T.STATUS.ready, "mark_query"
	else
		col, file = C.accent, "ring"
	end
	row.disc:SetSign(MEDIA .. file, col)
	local titleC = s.done and C.muted or C.text
	row.text:SetTextColor(titleC[1], titleC[2], titleC[3], 1)
	row.text:SetText(QL.QuestTitle(s.id))
	local h = fit(row.text, ROW_W - 46 - 10 - 26, 16)
	-- tags: the level, the XP (at your level), the dungeon
	local chips = {}
	local lvl = QL.QuestLevel and QL.QuestLevel(s.id)
	if byHand then
		chips[#chips + 1] = { text = L("Done by hand"), color = T.STATUS.done }
	elseif not s.done then
		if lvl then chips[#chips + 1] = { text = L("Lv %d"):format(lvl), color = C.muted } end
		local xp
		if QL.QuestXPAt and lvl then
			local ok, v = pcall(QL.QuestXPAt, s.id, (QL.Context and QL.Context().level) or lvl)
			xp = ok and type(v) == "number" and v > 0 and v or nil
		end
		if xp and QL.XPText then chips[#chips + 1] = { text = "+" .. QL.XPText(xp), color = T.STATUS.done } end
		local dc = dungeonChip(s.id)
		if dc then chips[#chips + 1] = { text = dc, color = VIOLET } end
	end
	local cy = 13 + h + 6
	local lines = #chips > 0 and putChips(row, 46, cy, ROW_W - 10, chips) or 0
	if #chips == 0 then for _, p in ipairs(row.chips or {}) do p:Hide() end end
	-- the box: only for work still open, or one ticked by hand (to undo); shown while the mouse is on the task
	row.box.canTick = not gameDone
	row.box.label:SetText(byHand and L("Undo") or L("Mark as done"))
	local lw = QL.Theme.TextWidth and QL.Theme.TextWidth(row.box.label) or 0
	row.box:SetWidth(math.max(60, lw + 34))
	row.box:SetHeight(18)
	row.box:ClearAllPoints()
	row.box:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -(cy + (lines - 1) * 22))
	row.box:SetShown(byHand)
	row.info.questId = s.id
	row.info:Show()
	local bottom = cy + (lines > 0 and (lines * 22 - 4) or (gameDone and -6 or 18))
	row:SetHeight(bottom + 12)
	return y - bottom
end

-- the card is as tall as the task and the work listed under it
local function closeStep(row, yEnd)
	local total = row.top - yEnd + 12
	row:SetHeight(total)
	row:Show()
	return row.top - total - 8
end

-- a stop after the current one: a small card (number, who, what to do, where / how far)
local THEN_H = 54
local function thenRow(pool, i)
	local row = pool[i]
	if row then return row end
	local T, C = QL.Theme, QL.Theme.HUD
	row = CreateFrame("Frame", nil, frame.content)
	row.card = T.RoundCard(row, CARD_FILL, C.line, 12)
	row.disc = CreateFrame("Frame", nil, row)
	row.disc:SetSize(22, 22)
	row.disc:SetPoint("TOPLEFT", 10, -10)
	row.disc.face = T.RoundCard(row.disc, { 0, 0, 0, 0 }, C.muted, 11)
	row.num = textRow(row.disc, 11, C.muted, true)
	row.num:SetPoint("CENTER")
	row.num:SetJustifyH("CENTER")
	row.text = textRow(row, 12, C.text, true)
	row.text:SetPoint("TOPLEFT", 38, -9)
	row.text:SetJustifyH("LEFT")
	row.what = textRow(row, 10, C.muted)
	row.what:SetPoint("TOPLEFT", 38, -25)
	row.what:SetJustifyH("LEFT")
	row.where = textRow(row, 10, C.dim)
	row.where:SetPoint("TOPLEFT", 38, -38)
	row.where:SetJustifyH("LEFT")
	pool[i] = row
	return row
end

local function putThen(row, y, col, item, eta)
	local colW = math.floor((ROW_W - 8) / 2)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 14 + col * (colW + 8), y)
	row:SetSize(colW, THEN_H)
	row.num:SetText(tostring(item.index or ""))
	row.text:SetWidth(colW - 38 - 8)
	row.what:SetWidth(colW - 38 - 8)
	row.where:SetWidth(colW - 38 - 8)
	row.text:SetText(item.person or item.text or "")
	-- "Pick up: Quest name" -> what to do is the part before the colon
	local verb = item.text and item.text:match("^(.-):")
	local what = verb or (item.person and item.text) or ""
	if eta then what = what .. "  \194\183  " .. eta end
	row.what:SetText(what)
	-- a dungeon quest says so (in violet) where the zone would be
	local dc = item.id and dungeonChip(item.id)
	if dc then
		row.where:SetText(dc)
		row.where:SetTextColor(VIOLET[1], VIOLET[2], VIOLET[3], 1)
	else
		row.where:SetText(item.zone or L("place not known"))
		local dim = QL.Theme.HUD.dim
		row.where:SetTextColor(dim[1], dim[2], dim[3], 1)
	end
	row:Show()
end

-- A quest's details: the "i" button after a quest's name and a right click on it open the quest detail card
-- (QuestDetail.lua); the same again closes it.
function QL.StepsToggleInfo(id)
	if not id then return end
	if QL.QuestDetailShown and QL.QuestDetailShown() == id then
		QL.HideQuestDetail()
	elseif QL.ShowQuestDetail then
		QL.ShowQuestDetail(id)
	elseif QL.Open then
		QL.Open(id)
	end
end

function QL.StepsInfoShown() return QL.QuestDetailShown and QL.QuestDetailShown() or nil end

-- the parts under the header, hidden together while the window is folded
local BODY = { "prev", "counter", "next", "more", "search", "map", "skip", "head", "person", "zone", "grip", "sep1", "scroll" }
local function showBody(shown)
	for _, key in ipairs(BODY) do frame[key]:SetShown(shown) end
	if not shown then
		frame.taskHead:Hide()
		frame.back:Hide(); frame.start:Hide(); frame.nearHead:Hide(); frame.doneRow:Hide(); frame.outRow:Hide(); frame.outFit:Hide()
		frame.thenHead:Hide(); frame.expand:Hide(); frame.todoHead:Hide(); frame.pace:Hide(); frame.paceIcon:Hide(); frame.sep2:Hide()
		frame.barLabel:Hide(); frame.action:Hide()
		for _, pool in ipairs({ frame.steps, frame.lines, frame.thens, frame.todos, frame.nears, frame.outs, frame.notes, frame.nexts }) do hidePool(pool, 1) end
	end
end

local function placeLine(t, y, rel)
	t:ClearAllPoints()
	if rel then
		t:SetPoint("TOPLEFT", rel, "TOPLEFT", 12, y)
		t:SetPoint("TOPRIGHT", rel, "TOPRIGHT", -12, y)
	else
		t:SetPoint("TOPLEFT", 12, y)
		t:SetPoint("TOPRIGHT", -12, y)
	end
	t:Show()
end

-- the finished route's parts, shown or hidden together
local function showFinished(shown)
	local fin = frame.fin
	for _, key in ipairs({ "disc", "ring", "tick", "title", "sub", "level", "bar", "sep", "head", "newRoute", "plan", "close" }) do
		fin[key]:SetShown(shown)
	end
	for _, tile in ipairs(fin.tiles) do tile:SetShown(shown) end
end

-- "1 h 24 min" / "12 min"; nil when a time is not known (a route started before this was kept)
function QL.StepsDuration(from, to)
	if type(from) ~= "number" or type(to) ~= "number" or to < from then return nil end
	local mins = math.floor((to - from) / 60 + 0.5)
	if mins >= 60 then return L("%d h %d min"):format(math.floor(mins / 60), mins % 60) end
	return L("%d min"):format(mins)
end

-- The route is finished: a tick and its name, tiles (quests, XP of them as an estimate, time), the
-- level it took you to, then what comes next: quests to hand in elsewhere, the rest of your log, and
-- buttons (a new route of those, a new plan, close). -> the bottom y
local function drawFinished(model, y)
	local T, C = QL.Theme, QL.Theme.HUD
	local fin, card = frame.fin, model.finished
	showFinished(true)
	y = y - 6
	fin.disc:ClearAllPoints()
	fin.disc:SetPoint("TOPLEFT", 16, y)
	fin.title:ClearAllPoints()
	fin.title:SetPoint("TOPLEFT", 64, y - 1)
	fin.title:SetPoint("RIGHT", -14, 0)
	fin.title:SetText(L("Route complete"))
	fin.sub:ClearAllPoints()
	fin.sub:SetPoint("TOPLEFT", fin.title, "BOTTOMLEFT", 0, -4)
	fin.sub:SetPoint("RIGHT", -14, 0)
	fin.sub:SetText(model.tabTitle or card.name or "")
	y = y - 50
	-- tiles
	local gap = 8
	local tw = (ROW_W - 2 * gap) / 3
	local values = {
		{ tostring(card.count or 0), L("quests") },
		{ card.xp and ("~" .. QL.FormatNumber(card.xp)) or "?", L("XP (estimate)") },
		{ QL.StepsDuration(card.startedAt, card.endedAt) or "–", L("time") },
	}
	for i, tile in ipairs(fin.tiles) do
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", 14 + (i - 1) * (tw + gap), y)
		tile:SetWidth(tw)
		tile.value:SetText(values[i][1])
		tile.key:SetText(values[i][2])
	end
	y = y - 62
	-- the level it took you to (kept only for routes started since this was added)
	local a, b = tonumber(card.startLevel), tonumber(card.endLevel)
	local showLevel = a ~= nil and b ~= nil
	fin.level:SetShown(showLevel)
	fin.bar:SetShown(showLevel)
	if showLevel then
		local frac = b - math.floor(b)
		fin.level:ClearAllPoints()
		fin.level:SetPoint("TOPLEFT", 14, y)
		fin.level:SetText(L("Lv %d → Lv %d (%d%%)"):format(math.floor(a), math.floor(b), math.floor(frac * 100)))
		y = y - 18
		fin.bar:ClearAllPoints()
		fin.bar:SetPoint("TOPLEFT", 14, y)
		fin.bar:SetPoint("TOPRIGHT", -14, y)
		fin.bar:SetValue(frac, C.accent)
		y = y - 16
	end
	placeLine(fin.sep, y)
	y = y - 12
	-- next: quests to hand in elsewhere, the rest of your log
	local elsewhere, outs = model.elsewhere or {}, model.outside or {}
	local d, o = 0, 0
	fin.head:SetShown(#elsewhere + #outs > 0)
	if #elsewhere + #outs > 0 then
		fin.head:ClearAllPoints()
		fin.head:SetPoint("TOPLEFT", 14, y)
		fin.head:SetText(L("NEXT UP"))
		y = y - 18
	end
	for _, item in ipairs(elsewhere) do
		d = d + 1
		y = QL.StepsElsewhereRow(linePool(frame.todos, d, 12, C.text), y, item, false)
	end
	if #outs > 0 then
		d = d + 1
		y = putRow(linePool(frame.todos, d, 12, C.text), y,
			#outs == 1 and L("1 more quest in your log") or L("%d more quests in your log"):format(#outs), C.text, 1, "step_cross", C.muted, nil)
		for _, item in ipairs(outs) do
			o = o + 1
			local label = (item.level and ("[" .. item.level .. "] ") or "") .. item.text
			y = putRow(linePool(frame.outs, o, 11, C.muted), y, label, C.muted, 1, "ring", C.dim, item.id, 22)
		end
	end
	hidePool(frame.todos, d + 1)
	hidePool(frame.outs, o + 1)
	-- buttons
	local ids = {}
	for _, item in ipairs(elsewhere) do ids[#ids + 1] = item.id end
	for _, item in ipairs(outs) do ids[#ids + 1] = item.id end
	y = y - 6
	fin.newRoute:SetShown(#ids > 0)
	if #ids > 0 then
		fin.newRoute.ids = ids
		fin.newRoute:SetLabel(L("New route with these (%d)"):format(#ids))
		fin.newRoute:ClearAllPoints()
		fin.newRoute:SetPoint("TOPLEFT", 14, y)
		fin.newRoute:SetPoint("TOPRIGHT", -14, y)
		fin.newRoute:SetHeight(30)
		y = y - 38
	end
	local half = (ROW_W - 8) / 2
	fin.plan:ClearAllPoints()
	fin.plan:SetPoint("TOPLEFT", 14, y)
	fin.plan:SetSize(half, 28)
	fin.close:ClearAllPoints()
	fin.close:SetPoint("TOPRIGHT", -14, y)
	fin.close:SetSize(half, 28)
	return y - 28
end

-- draw the model; `index` is the stop shown (the current one unless browsing)
function QL.RefreshSteps()
	if not QL.StepsActive() then
		if frame then frame:Hide() end
		return
	end
	if not frame then
		if not CreateFrame then return end
		local ok, err = pcall(build)
		if not ok then QL.Debug("steps build: " .. tostring(err)); if frame then frame:Hide() end; frame = nil; return end
	end
	local T, C = QL.Theme, QL.Theme.HUD
	local model = QL.StepModel()
	if not model then frame:Hide(); return end
	lastModel = model
	W = curW()
	ROW_W = W - 28
	frame:SetWidth(W)
	if viewIndex and (viewIndex < 1 or viewIndex > model.total) then viewIndex = nil end
	local shownIndex = viewIndex or model.current
	local stop = model.stops[shownIndex]
	model.index = shownIndex
	local current = shownIndex == model.current
	local db = QL.DB()
	local minimized = db.stepsMinimized == true
	frame.mini:SetLabel(minimized and "+" or "–")
	-- the tab: the name cut to its room, the level band after it, × to put the guide aside
	frame.close:SetShown(not model.idle)
	frame.band:SetText(model.band and ("(" .. L("Lv %s"):format(model.band) .. ")") or "")
	local tabW = W - 10 - 6 - 24 - 4 - 24 - 10
	local bandW = QL.Theme.TextWidth(frame.band)
	local closeW = model.idle and 0 or 20
	frame.title:SetText(model.tabTitle or model.title)
	-- its full width (not the width it was given last time: that only ever shrank it)
	local natural = QL.Theme.TextWidth(frame.title)
	-- the level band gives way first: the zone is what tells routes apart
	if bandW > 0 and natural + bandW + 6 > tabW - 10 - closeW - 6 then frame.band:SetText(""); bandW = 0 end
	local room = math.max(60, tabW - 10 - closeW - (bandW > 0 and bandW + 6 or 0) - 6)
	frame.title:SetWidth(natural > 0 and math.min(natural + 2, room) or room)
	frame.band:ClearAllPoints()
	frame.band:SetPoint("LEFT", frame.title, "RIGHT", 6, 0)
	-- as the counter: a text with no size of its own came out 1 x 0 and was not drawn
	frame.band:SetSize(bandW > 0 and bandW + 2 or 1, 14)
	showBody(not minimized)
	for _, t in ipairs(frame.segs) do t:Hide() end
	showFinished(false)
	-- the route just finished: its card instead of the stops
	if model.finished and not minimized then
		showBody(false)
		frame.grip:Show()
		frame.bar:Hide(); frame.percent:Hide(); frame.start:Hide()
		local fy = drawFinished(model, -44)
		frame:SetHeight(-fy + 14)
		frame:Show()
		return
	end
	local navY = -44
	if minimized then
		-- only the tab and how far the route is
		local y = navY - 4
		frame.bar:SetShown(model.progress ~= nil)
		frame.percent:SetShown(model.progress ~= nil)
		if model.progress then
			frame.bar:ClearAllPoints()
			frame.bar:SetPoint("TOPLEFT", 14, y)
			frame.bar:SetPoint("TOPRIGHT", -56, y)
			frame.bar:SetValue(model.progress.fraction, T.STATUS.ready)
			frame.percent:ClearAllPoints()
			frame.percent:SetPoint("TOPRIGHT", -14, y + 5)
			frame.percent:SetText(("%d%%"):format(math.floor(model.progress.fraction * 100)))
		else
			y = y + 12
		end
		frame:SetHeight(-y + 16)
		frame:Show()
		return
	end
	-- the counter and the tools
	frame.prev:ClearAllPoints(); frame.prev:SetPoint("TOPLEFT", 8, navY)
	frame.more:ClearAllPoints(); frame.more:SetPoint("TOPRIGHT", -12, navY)
	frame.counter:SetLabel(("%d / %d"):format(shownIndex, model.total))
	frame.counter:SetColor(current and C.text or C.accent)
	frame.counter.label:SetAlpha(1)
	frame.counter.label:Show()
	frame.prev:SetUsable(shownIndex > 1)
	frame.next:SetUsable(shownIndex < model.total)
	frame.map:SetUsable(stop ~= nil and stop.point ~= nil)
	-- no route: no stops to browse and nothing to skip; the way to start a guide stands there instead
	for _, key in ipairs({ "prev", "counter", "next", "skip" }) do frame[key]:SetShown(not model.idle) end
	frame.start:ClearAllPoints()
	frame.start:SetPoint("TOPLEFT", 12, navY)
	frame.start:SetShown(model.idle == true)
	local y = navY - 34
	-- the route as a bar of its stops: done green, this one gold, the rest dim (one piece for each stop, up to 20)
	if not model.idle and model.total > 0 then
		local n = math.min(model.total, 20)
		local gap = 4
		local segW = math.max(4, (ROW_W - (n - 1) * gap) / n)
		for k = 1, n do
			local seg = frame.segs[k]
			if not seg then
				seg = frame:CreateTexture(nil, "ARTWORK")
				seg:SetTexture(T.WHITE)
				seg:SetHeight(5)
				frame.segs[k] = seg
			end
			local idx = n == model.total and k or math.ceil(k * model.total / n)
			local st = model.stops[idx]
			local c = (idx == shownIndex) and T.STATUS.ready or ((st and st.done) and T.STATUS.done or C.line)
			seg:SetVertexColor(c[1], c[2], c[3], 1)
			seg:ClearAllPoints()
			seg:SetPoint("TOPLEFT", frame, "TOPLEFT", 14 + (k - 1) * (segW + gap), y)
			seg:SetWidth(segW)
			seg:Show()
		end
		y = y - 14
	end
	placeLine(frame.sep1, y)
	y = y - 8
	-- off the route: the way back, first thing under the tools
	frame.back:SetShown(model.off == true)
	if model.off then
		frame.back:ClearAllPoints()
		frame.back:SetPoint("TOPLEFT", 14, y)
		y = y - 32
	end
	-- the stop: ONE card at the top of the scrolling part (the giver's face, what to do, who, where, buttons)
	local head = frame.head
	head:ClearAllPoints()
	head:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 8, 0)
	head:SetWidth(ROW_W + 12)
	local lead = stop and stop.lead
	if stop and not lead then
		for _, s in ipairs(stop.steps) do if not s.done then lead = s; break end end
		lead = lead or stop.steps[1]
	end
	local stage = lead and lead.stage
	-- the face: the creature that gives or takes the quest, a frozen 3D portrait
	local npc
	if lead and (stage == "pickup" or stage == "turnin") then
		local who = (stage == "pickup" and QL.QuestStarter and QL.QuestStarter(lead.id)) or (stage == "turnin" and QL.QuestFinisher and QL.QuestFinisher(lead.id)) or nil
		if who and who.kind == "npc" then npc = who.id end
	end
	local faceShown = false
	if npc and head.model and QL.SetCreatureModel then
		head.model.facing = -0.35
		faceShown = QL.SetCreatureModel(head.model, npc, 1.7, true)
	end
	if head.model and not faceShown then head.model:Hide(); head.model.npcId = nil end
	head.icon:SetShown(not faceShown)
	head.icon:SetTexture(MEDIA .. (stage == "objective" and "obj_slay" or "obj_talk"))
	tint(head.icon, C.muted)
	head.badge:SetShown(stage == "pickup" or stage == "turnin")
	if stage == "pickup" then head.badge:SetTexture(MEDIA .. "mark_excl"); tint(head.badge, T.STATUS.ready)
	elseif stage == "turnin" then head.badge:SetTexture(MEDIA .. "mark_query"); tint(head.badge, T.STATUS.ready) end
	-- what to do here, in a tag
	local tagText = stage == "pickup" and L("TAKE THE QUEST") or (stage == "turnin" and L("HAND IN THE QUEST") or (stage and L("DO THE WORK")) or "")
	local tagCol = stage == "objective" and C.accent or T.STATUS.ready
	head.tag:SetShown(tagText ~= "")
	if tagText ~= "" then
		head.tag:SetText(tagText, tagCol)
		local tw0 = QL.Theme.TextWidth and QL.Theme.TextWidth(head.tag.text) or 0
		if tw0 > 0 then head.tag:SetWidth(tw0 + 20) end
	end
	frame.person:SetText(stop and (stop.person or QL.QuestTitle(stop.steps[1].id)) or L("No quest is open right now"))
	-- the x: only while a route runs and this stop has a quest that is part of it
	local leadId = stop and stop.lead and stop.lead.id or (stop and stop.steps[1] and stop.steps[1].id)
	local canRemove = not model.idle and leadId ~= nil and QL.RouteHasQuest and QL.RouteHasQuest(leadId) or false
	frame.head.remove.questId = canRemove and leadId or nil
	frame.head.remove:SetShown(canRemove)
	frame.head.info.questId = leadId
	frame.head.info:SetShown(false) -- every task has its own "i"
	local textW = ROW_W + 12 - 76 - 36
	local ph = fit(frame.person, textW, 18)
	frame.zone:ClearAllPoints()
	frame.zone:SetPoint("TOPLEFT", frame.person, "BOTTOMLEFT", 0, -3)
	frame.zone:SetText(stop and (stop.zone or L("place not known")) or L("Take a quest, or start a guide from My adventure."))
	frame.zone:SetTextColor(unpack((stop and stop.zone) and C.muted or C.dim))
	local zh = fit(frame.zone, textW, 14)
	local blockH = 36 + ph + 2 + zh
	-- how far (a straight line from you), in words
	local distText
	if stop and type(stop.dist) == "number" and QL.FormatDistance then
		distText = QL.FormatDistance(stop.dist)
		if stop.dist < 40 then distText = distText .. "  ·  " .. L("very close") end
	end
	head.dist:ClearAllPoints()
	head.dist:SetPoint("TOPLEFT", frame.zone, "BOTTOMLEFT", 0, -4)
	head.dist:SetText(distText or "")
	head.dist:SetShown(distText ~= nil)
	if distText then blockH = blockH + 4 + G(14) end
	-- a dungeon quest at this stop says so
	local dgText = lead and dungeonChip(lead.id)
	head.dungeon:ClearAllPoints()
	head.dungeon:SetPoint("TOPLEFT", distText and head.dist or frame.zone, "BOTTOMLEFT", 0, -4)
	head.dungeon:SetText(dgText or "")
	head.dungeon:SetShown(dgText ~= nil)
	if dgText then blockH = blockH + 4 + G(14) end
	-- the text for the tests and the menu
	local actionText = QL.StepsActionText(stop)
	frame.action:SetText(actionText or "")
	-- the buttons
	local hasStop = stop ~= nil
	head.go:SetShown(hasStop)
	head.where:SetShown(hasStop)
	local by = math.max(14 + 52, blockH) + 12
	local inner = ROW_W + 12 - 28
	local goW = math.floor(inner * 0.56)
	head.go:ClearAllPoints(); head.go:SetPoint("TOPLEFT", head, "TOPLEFT", 14, -by); head.go:SetWidth(goW)
	head.where:ClearAllPoints(); head.where:SetPoint("TOPLEFT", head, "TOPLEFT", 14 + goW + 8, -by); head.where:SetWidth(inner - goW - 8)
	local canMap = stop ~= nil and stop.point ~= nil
	head.where:SetAlpha(canMap and 1 or 0.4)
	if head.where.SetEnabled then head.where:SetEnabled(canMap) end
	local headH = hasStop and (by + 26 + 14) or (blockH + 14)
	head:SetHeight(headH)
	head:Show()
	-- what is above stays; the stop's work and the lists below scroll (rows sit in frame.content, y from 0)
	local topY = y
	y = -headH - 14
	-- the tasks: a heading with their count
	local cnt = 0
	local doneOpen0 = db.stepsDoneOpen == true
	for _, s in ipairs(stop and stop.steps or {}) do if (s.done and doneOpen0) or not s.done then cnt = cnt + 1 end end
	frame.taskHead:SetShown(cnt > 0)
	if cnt > 0 then
		frame.taskHead:ClearAllPoints()
		frame.taskHead:SetPoint("TOPLEFT", 14, y)
		frame.taskHead:SetText(L("AT THIS STOP") .. "  " .. hex(C.dim) .. L("%d quests"):format(cnt) .. "|r")
		y = y - G(22)
	end
	-- the stop's work: what is done folds on one row (open: listed with its ticks); what is left, each
	-- with its box, and under a work step its objectives with their counters
	local done = stop and stop.doneCount or 0
	local doneOpen = db.stepsDoneOpen == true
	frame.doneRow:SetShown(done > 0)
	if done > 0 then
		frame.doneRow:ClearAllPoints()
		frame.doneRow:SetPoint("TOPLEFT", 14, y)
		frame.doneRow:SetWidth(ROW_W)
		frame.doneRow.text:SetText(L("%d done"):format(done))
		frame.doneRow.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
		frame.doneRow:SetOpen(doneOpen)
		frame.doneRow:SetHeight(G(20))
		y = y - G(26)
	end
	local n, nl = 0, 0
	for _, s in ipairs(stop and stop.steps or {}) do
		if (s.done and doneOpen) or not s.done then
			n = n + 1
			local row = stepRow(n)
			y = putStep(row, y, s)
			if not s.done then
				for _, o in ipairs(s.objectives or {}) do
					nl = nl + 1
					local oc = o.done and T.STATUS.done or C.muted
					local count = o.need and { have = o.have or 0, need = o.need, done = o.done } or nil
					local lr = linePool(frame.lines, nl, 11, C.muted)
					y = putRow(lr, y, o.text, oc, o.done and 0.8 or 1, o.done and "disc" or "ring", oc, s.id, 46, count)
					lr:SetWidth(ROW_W - 46 - 12)
					y = y - 2
				end
			end
			y = closeStep(row, y)
		end
	end
	hidePool(frame.steps, n + 1)
	hidePool(frame.lines, nl + 1)
	-- the note: the route leaves this zone after the stop
	local showNote = current and model.note ~= nil
	if showNote then
		y = y - 2
		y = putRow(linePool(frame.notes, 1, 12, C.text), y, model.note, C.text, 1, "step_pin", C.muted, nil)
		y = y - 2
	end
	hidePool(frame.notes, showNote and 2 or 1)
	-- the quests of your log the route does not take (a click on one opens it)
	local outs = model.outside or {}
	local o = 0
	frame.outFit:Hide()
	frame.outRow:SetShown(#outs > 0 and current)
	if #outs > 0 and current then
		local open = db.stepsOutsideOpen == true
		frame.outRow:ClearAllPoints()
		frame.outRow:SetPoint("TOPLEFT", 14, y)
		frame.outRow:SetWidth(ROW_W)
		frame.outRow.text:SetText(#outs == 1 and L("1 quest isn't part of your route") or L("%d quests aren't part of your route"):format(#outs))
		frame.outRow.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		frame.outRow:SetOpen(open)
		frame.outRow:SetHeight(G(20))
		y = y - G(26)
		local routing = QL.RouteActive and QL.RouteActive()
		frame.outAll:SetShown(open and routing and true or false)
		-- the count's words stop before "Add all"
		frame.outRow.text:ClearAllPoints()
		frame.outRow.text:SetPoint("LEFT", 22, 0)
		frame.outRow.text:SetPoint("RIGHT", (open and routing) and -116 or -22, 0)
		if open and routing then
			frame.outAll.label:SetText(L("Add all"))
			frame.outAll.ids = {}
			for _, item in ipairs(outs) do frame.outAll.ids[#frame.outAll.ids + 1] = item.id end
		end
		-- "Add the ones that fit (n)": only the green ones, on a line of its own under the count
		local fits = {}
		for _, item in ipairs(outs) do if item.fit and item.fit.verdict == "good" then fits[#fits + 1] = item.id end end
		local showFit = open and routing and #fits > 0 and true or false
		frame.outFit:SetShown(showFit)
		if showFit then
			frame.outFit.ids = fits
			frame.outFit.label:SetText(L("Add the ones that fit (%d)"):format(#fits))
			frame.outFit:ClearAllPoints()
			frame.outFit:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 36, y + 2)
			frame.outFit:SetWidth(math.max(120, ROW_W - 40))
			y = y - G(22)
		end
		if open then
			for _, item in ipairs(outs) do
				o = o + 1
				local row = linePool(frame.outs, o, 11, C.muted)
				y = QL.StepsOutsideRow(row, y, item, routing)
			end
		end
	end
	hidePool(frame.outs, o + 1)
	-- other work close to you: do it while you are here (a click turns the arrow; the route waits)
	local near = 0
	local showNear = #model.nearby > 0 and current
	frame.nearHead:SetShown(showNear)
	if showNear then
		y = y - 6
		frame.nearHead:ClearAllPoints()
		frame.nearHead:SetPoint("TOPLEFT", 14, y)
		frame.nearHead:SetText(L("CLOSE BY: DO IT WHILE YOU ARE HERE"))
		y = y - G(16)
		for _, item in ipairs(model.nearby) do
			near = near + 1
			local row = linePool(frame.nears, near, 12, C.text)
			local label = (item.level and ("[" .. item.level .. "] ") or "") .. item.text .. "  ·  " .. QL.FormatDistance(item.dist)
			if item.pickup then label = L("Pick up") .. ": " .. label end
			y = putRow(row, y, label, C.text, 1, item.pickup and "mark_excl" or "ring", item.pickup and T.STATUS.ready or C.accent, item.id)
			local id = item.id
			row.action = function() if QL.SetArrowTarget then QL.SetArrowTarget(id) end; QL.RefreshSteps() end
		end
	end
	hidePool(frame.nears, near + 1)
	-- the next stop: who, and where with the time to walk there (an estimate)
	local nx = current and model.next or nil
	hidePool(frame.nexts, 1)
	-- then: the stops after this one, numbered (the first few or all of them: Show all / Show fewer); the
	-- next one says how long the walk is
	local t = 0
	local open = db.stepsThenOpen == true
	local rest = {}
	for _, item in ipairs(open and model.thenAll or model.thenList) do rest[#rest + 1] = item end
	local showThen = #rest > 0 and current
	frame.thenHead:SetShown(showThen)
	if showThen then
		y = y - 10
		frame.thenHead:ClearAllPoints()
		frame.thenHead:SetPoint("TOPLEFT", 14, y)
		frame.thenHead:SetText(L("THEN"))
		y = y - G(20)
		local idx = 0
		local rowTop = y
		for _, item in ipairs(rest) do
			t = t + 1
			local col = idx % 2
			if col == 0 then rowTop = y end
			local eta
			if nx and item.index == nx.index and nx.secs and QL.TravelText then
				local tt = QL.TravelText(nx.secs)
				eta = tt and L("%s, straight line"):format(tt)
			end
			putThen(thenRow(frame.thens, t), rowTop, col, item, eta)
			idx = idx + 1
			if col == 1 or idx == #rest then y = rowTop - THEN_H - 8 end
		end
	end
	if showThen and model.more > 0 then
		frame.expand:ClearAllPoints()
		frame.expand:SetPoint("TOPLEFT", 14, y)
		frame.expand:SetLabel(open and L("Show fewer") or L("Show all %d"):format(#model.thenAll))
		frame.expand:Show()
		y = y - G(28)
	else
		frame.expand:Hide()
	end
	hidePool(frame.thens, t + 1)
	-- still to do: finished quests the route does not hand in (with their XP), and steps with no known
	-- place (said so, never guessed)
	local d = 0
	local elsewhere = model.elsewhere or {}
	local hasTodo = #model.todo > 0 or #elsewhere > 0
	frame.todoHead:SetShown(hasTodo)
	if hasTodo then
		y = y - 8
		frame.todoHead:ClearAllPoints()
		frame.todoHead:SetPoint("TOPLEFT", 14, y)
		frame.todoHead:SetText(L("STILL TO DO"))
		y = y - G(18)
		for _, item in ipairs(elsewhere) do
			d = d + 1
			y = QL.StepsElsewhereRow(linePool(frame.todos, d, 12, C.text), y, item, QL.RouteActive and QL.RouteActive())
		end
		for _, item in ipairs(model.todo) do
			d = d + 1
			local row = linePool(frame.todos, d, 12, C.text)
			row.wantAdd = QL.RouteHasQuest and QL.RouteHasQuest(item.id) or false
			y = putRow(row, y, item.text .. "  " .. hex(C.dim) .. "· " .. L("place not known") .. "|r", C.text, 1, "ring", T.STATUS.toolow, item.id)
			row.wantAdd = nil
			if QL.RouteHasQuest and QL.RouteHasQuest(item.id) then
				local rb = removeButton(row)
				rb.questId = item.id
				rb:Show()
			end
		end
	end
	hidePool(frame.todos, d + 1)
	-- the footer: where the route leaves your level, and how far it is; fixed under the scrolling part
	-- (laid out on frame.foot, y from 0 at its top)
	local contentH = -y
	local foot = frame.foot
	y = -4
	placeLine(frame.sep2, y, foot)
	y = y - 10
	frame.pace:SetShown(model.pace ~= nil)
	frame.paceIcon:SetShown(model.pace ~= nil)
	if model.pace then
		frame.paceIcon:ClearAllPoints()
		frame.paceIcon:SetPoint("TOPLEFT", foot, "TOPLEFT", 14, y - 1)
		frame.pace:ClearAllPoints()
		frame.pace:SetPoint("TOPLEFT", foot, "TOPLEFT", 36, y)
		frame.pace:SetText(model.pace .. (model.paceNote and ("  " .. hex(C.dim) .. model.paceNote .. "|r") or ""))
		y = y - (fit(frame.pace, ROW_W - 22, 14) + 8)
	end
	-- the bar says what it counts: the route's stops, or with no route the open quest's work
	frame.bar:SetShown(model.progress ~= nil)
	frame.percent:SetShown(model.progress ~= nil)
	frame.barLabel:SetShown(model.progress ~= nil)
	if model.progress then
		local pr = model.progress
		frame.barLabel:ClearAllPoints()
		frame.barLabel:SetPoint("TOPLEFT", foot, "TOPLEFT", 14, y)
		frame.barLabel:SetPoint("RIGHT", frame.percent, "LEFT", -8, 0)
		if pr.stops then
			frame.barLabel:SetText(L("Route  ·  %d/%d stops"):format(pr.stopsDone or 0, pr.stops))
		else
			frame.barLabel:SetText(L("This quest  ·  %d/%d"):format(pr.done or 0, pr.total or 0))
		end
		frame.percent:ClearAllPoints()
		frame.percent:SetPoint("TOPRIGHT", foot, "TOPRIGHT", -14, y)
		frame.percent:SetText(("%d%%"):format(math.floor(pr.fraction * 100)))
		y = y - G(18)
		frame.bar:ClearAllPoints()
		frame.bar:SetPoint("TOPLEFT", foot, "TOPLEFT", 14, y)
		frame.bar:SetPoint("TOPRIGHT", foot, "TOPRIGHT", -14, y)
		frame.bar:SetValue(pr.fraction, T.STATUS.ready)
		y = y - 14
	end
	local footH = -y + 10
	-- the scrolling part: as tall as its content, up to what the window may take (a height set by hand
	-- with the grip, else 85% of the screen); longer content scrolls (wheel and a thin bar)
	local topH = -topY
	local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
	local fixedH = tonumber(db.stepsHeight) or 0
	local avail
	if fixedH > 0 then avail = fixedH - topH - footH - 4
	else avail = screenH * 0.85 - topH - footH - 4 end
	avail = math.max(40, avail)
	local view = fixedH > 0 and avail or math.min(contentH, avail)
	frame.scroll:ClearAllPoints()
	frame.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, topY)
	frame.scroll:SetSize(W, math.max(1, view))
	frame.scroll:SetContentHeight(contentH)
	frame.content:SetWidth(W)
	foot:ClearAllPoints()
	foot:SetPoint("TOPLEFT", frame.scroll, "BOTTOMLEFT", 0, -4)
	foot:SetPoint("TOPRIGHT", frame.scroll, "BOTTOMRIGHT", 0, -4)
	foot:SetHeight(1)
	frame:SetHeight(topH + view + 4 + footH)
	frame:Show()
end

-- ‹ ›: browse the stops (nil = back to the current one); a state change sets the view back
function QL.StepsBrowse(delta)
	if not lastModel then return end
	if delta == nil then viewIndex = nil
	else viewIndex = math.max(1, math.min(lastModel.total, (viewIndex or lastModel.current) + delta)) end
	QL.RefreshSteps()
end

-- the ... menu: the QuestLineage window, All my quests, Nearby quests, Zone progress, stop the guide,
-- My routes, Settings
function QL.StepsMenu()
	local T, C = QL.Theme, QL.Theme.HUD
	if not frame then return end
	if not frame.menu then
		local m = CreateFrame("Frame", nil, frame)
		m:SetFrameLevel(frame:GetFrameLevel() + 20)
		m:SetWidth(180)
		m.face = T.RoundCard(m, { QL.Theme.PanelA(0.99) }, C.line, 10)
		m.items = {}
		local entries = {
			{ L("QuestLineage window"), function() if QL.ToggleWindow then QL.ToggleWindow() end end },
			{ L("All my quests"), function() if QL.ToggleMyQuests then QL.ToggleMyQuests() end end },
			{ L("Nearby quests"), function() if QL.ToggleNearbyList then QL.ToggleNearbyList() end end },
			{ L("Zone progress"), function() if QL.ToggleZoneProgress then QL.ToggleZoneProgress() end end },
			{ L("Stop the guide"), function() if QL.StopRoute then QL.StopRoute() end end },
			{ L("My routes"), function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end },
			{ L("Settings"), function() if QL.OpenOptions then QL.OpenOptions() end end },
		}
		for i, e in ipairs(entries) do
			local b = T.ModernButton(m, 168, 24)
			b:SetLabel(e[1])
			b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 26)
			b:SetScript("OnClick", function() m:Hide(); e[2]() end)
			m.items[i] = b
		end
		-- the text size: A- , the percent, A+ (the menu stays open while it is changed)
		local sizeY = -6 - #entries * 26
		m.sizeLabel = textRow(m, 12, C.muted, true, true)
		m.sizeLabel:SetPoint("TOP", m, "TOP", 0, sizeY - 6)
		m.sizeLabel:SetSize(80, 14)
		m.sizeLabel:SetJustifyH("CENTER")
		local function sizeText() return ("%d%%"):format(tonumber(QL.DB().textSize) or 100) end
		local function bump(dir) m.sizeLabel:SetText(L("Text") .. " " .. ("%d%%"):format(QL.TextSizeStep(dir))) end
		m.smaller = toolButton(m, "A-", 40, function() bump(-1) end, L("Smaller text in this window"))
		m.smaller:SetPoint("TOPLEFT", 6, sizeY)
		m.larger = toolButton(m, "A+", 40, function() bump(1) end, L("Larger text in this window"))
		m.larger:SetPoint("TOPRIGHT", -6, sizeY)
		m.sizeLabel:SetText(L("Text") .. " " .. sizeText())
		m:SetHeight(12 + #entries * 26 + 28)
		m:Hide()
		frame.menu = m
	end
	local m = frame.menu
	m.sizeLabel:SetText(L("Text") .. " " .. ("%d%%"):format(tonumber(QL.DB().textSize) or 100))
	m:ClearAllPoints()
	m:SetPoint("TOPRIGHT", frame.more, "BOTTOMRIGHT", 0, -4)
	m:SetShown(not m:IsShown())
end

-- events: the model is rebuilt on the quest log and route changes (once per burst, as everything here)
local function onChange()
	viewIndex = nil
	if QL.RefreshSteps then QL.RefreshSteps() end
end
QL.On("STATE_CHANGED", onChange)
QL.On("ROUTE_CHANGED", onChange)
-- the texts were written again with the real font: their heights change, so the rows are laid out again
-- the new font's text widths are right a moment after the change: lay out once more then (the "i" button
-- is placed from a measured width)
QL.On("TEXTS_REWRITTEN", function()
	if frame and frame:IsShown() and QL.RefreshSteps then
		pcall(QL.RefreshSteps)
		if C_Timer and C_Timer.After then
			C_Timer.After(0.3, function() if frame and frame:IsShown() and QL.RefreshSteps then pcall(QL.RefreshSteps) end end)
		end
	end
end)
QL.On("ARROW_CHANGED", function() if QL.RefreshSteps then QL.RefreshSteps() end end)

-- /ql steps text: every text of the window that is meant to show, with what the client holds for it
-- (for a text that went missing: its font, its drawn and full width, its height, whether it is visible)
local function textReport(chat)
	if not frame then chat("  the window is not built"); return end
	local n, bad = 0, 0
	local function one(label, fs)
		if type(fs) ~= "table" or not fs.GetText then return end
		local ok, text = pcall(fs.GetText, fs)
		if not ok or type(text) ~= "string" or text == "" then return end
		local shown = fs.IsShown and fs:IsShown()
		if not shown then return end
		n = n + 1
		local font = fs.GetFont and select(1, fs:GetFont()) or nil
		if type(font) ~= "string" then font = nil end
		local drawn = fs.GetStringWidth and fs:GetStringWidth() or 0
		local full = QL.Theme.TextWidth(fs)
		local width = fs.GetWidth and fs:GetWidth() or 0
		local height = fs.GetStringHeight and fs:GetStringHeight() or 0
		local visible = fs.IsVisible and fs:IsVisible()
		local alpha = fs.GetEffectiveAlpha and fs:GetEffectiveAlpha() or 1
		local problem = (not font) or (type(drawn) == "number" and drawn < 1) or (type(height) == "number" and height < 1)
			or (type(full) == "number" and type(width) == "number" and width > 0 and full > width + 2 and not (fs.CanWordWrap and fs:CanWordWrap()))
			or not visible or (type(alpha) == "number" and alpha < 0.05)
		if problem then bad = bad + 1 end
		chat(("  %s%s [%s] font=%s drawn=%s full=%s width=%s height=%s visible=%s alpha=%s"):format(problem and "!! " or "", label,
			text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 40), tostring(font and font:match("[^\\]+$") or "none"),
			tostring(math.floor((tonumber(drawn) or 0) + 0.5)), tostring(math.floor(full + 0.5)),
			tostring(math.floor((tonumber(width) or 0) + 0.5)), tostring(math.floor((tonumber(height) or 0) + 0.5)), tostring(visible), ("%.2f"):format(tonumber(alpha) or 1)))
	end
	one("title", frame.title); one("band", frame.band); one("person", frame.person); one("zone", frame.zone)
	if frame.counter then one("counter", frame.counter.label) end
	for i, r in ipairs(frame.steps or {}) do one("step" .. i, r.text) end
	for i, r in ipairs(frame.lines or {}) do one("line" .. i, r.text); one("count" .. i, r.count) end
	for _, key in ipairs({ "thens", "todos", "nears", "outs", "notes", "nexts" }) do
		for i, r in ipairs(frame[key] or {}) do one(key .. i, r.text) end
	end
	chat(("  %d texts shown, %d look wrong (marked !!)"):format(n, bad))
end

-- /ql steps: why the window is or is not there
function QL.StepsDebug(arg)
	local chat = QL.Chat or print
	if arg == "text" or arg == "yazi" or arg == "yazı" then textReport(chat); return end
	chat(("QuestLineage: Steps.lua loaded: yes · route running: %s · window built: %s · shown: %s"):format(
		tostring(QL.RouteActive and QL.RouteActive() == true), tostring(frame ~= nil), tostring(frame ~= nil and frame:IsShown() == true)))
	local m = QL.StepModel()
	if m then
		chat(("  stops: %d · current: %d · steps %d/%d done"):format(m.total, m.current, m.progress.done, m.progress.total))
		-- the arrow's quest and the stop the window calls current: they should be the same
		local arrow = QL.ArrowQuest and QL.ArrowQuest()
		local first
		first = m.stop and m.stop.lead
		for _, st in ipairs(not first and m.stop and m.stop.steps or {}) do if not st.done then first = st; break end end
		chat(("  arrow: %s · window's current stop: %s (%s)%s"):format(tostring(arrow and QL.QuestTitle(arrow)),
			tostring(first and QL.QuestTitle(first.id)), tostring(first and first.stage),
			(arrow and first and arrow ~= first.id and not (QL.RouteOff and QL.RouteOff())) and " · DIFFERENT" or ""))
		-- a route quest with no step in the list: the window cannot show it, and the route cannot end
		-- while it is there (it ends when every quest of route.ids is done)
		local info = QL.RouteInfo and QL.RouteInfo()
		local steps = QL.RouteSteps and QL.RouteSteps()
		if info and steps then
			local hasStep = {}
			for _, s in ipairs(steps) do hasStep[s.id] = true end
			local ctx, missing = QL.Context(), 0
			for _, id in ipairs(info.order or {}) do
				if not hasStep[id] then
					missing = missing + 1
					chat(("  in the route without a step: %d %s · status %s · stage %s"):format(id, tostring(QL.QuestTitle(id)),
						tostring(QL.NodeStatus and QL.NodeStatus(id, ctx)), tostring(QL.QuestStage and QL.QuestStage(id, ctx))))
				end
			end
			chat(("  route quests: %d · without a step: %d"):format(#(info.order or {}), missing))
		end
	else
		chat("  no model: no route is running, or it has no steps left")
	end
end
QL.Event("PLAYER_LOGIN", function()
	local ok, err = pcall(QL.RefreshSteps)
	if not ok then QL.Debug("steps: " .. tostring(err)) end
end)
