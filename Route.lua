-- Routes: a set of quests the player ticks, visited nearest-first.
--
-- Each quest is one stop at a time: where it needs you now (QL.QuestTarget: its giver, the
-- nearest spot of its unfinished objectives, its hand-in). The plan orders the stops from the
-- player's position: nearest neighbour first, then 2-opt swaps that shorten the path. Whenever a
-- quest's stop changes (taken, objectives done, handed in) the rest is planned again from where
-- the player stands, so nearby pick-ups, kills and hand-ins of different quests interleave.
-- The arrow is pointed at the first stop; a handed-in quest leaves the route; an empty route ends.
--
--   QL.PlanRoute(ids, ctx) -> { order = {ids}, legs = {yards}, total, unplaced = {ids},
--                                spots = { [i] = {map, x, y} the spot chosen for order[i] } }
--   QL.StartRoute(ids)  QL.StopRoute()  QL.RouteActive()  QL.RouteInfo() -> { index, total, next }
--   QL.RouteSelect(id, on)  QL.RouteSelected(id)  QL.RouteSelection() -> ids  QL.ClearRouteSelection()

local _, QL = ...

local MAX_POINTS = 30 -- per stop, when measuring

local function L(s) return QL.L(s) end

-- Geometry: every stop's points on the player's map, in yards ------------------------------------

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

local function stopPoints(target, map, w, h)
	local pts = {}
	for i, p in ipairs(target.points) do
		if i > MAX_POINTS * 4 or #pts >= MAX_POINTS then break end
		local x, y = QL.ProjectToMap(p.map, p.x, p.y, map)
		if x then pts[#pts + 1] = { x * w, y * h, src = p } end
	end
	return pts
end

local function d2(a, b)
	local dx, dy = a[1] - b[1], a[2] - b[2]
	return dx * dx + dy * dy
end

local function nearestOf(pts, from)
	local best, bd
	for _, p in ipairs(pts) do
		local d = d2(p, from)
		if not bd or d < bd then best, bd = p, d end
	end
	return best, bd
end

-- Recommend compact groups of currently actionable, level-appropriate stops.
-- Only positions that can be measured on the zone map are used; pickup stops
-- represent the quest giver, not necessarily the later objectives.
function QL.SuggestRegions(ctx)
	ctx = ctx or QL.Context()
	local level = tonumber(ctx.level)
	if not level or level <= 0 or not (QL.ZoneOverview and QL.ZoneQuests and QL.AreaUiMap and QL.QuestTarget and QL.QuestLevel and QL.ProjectToMap) then return {} end
	local result = {}
	local classQuests = {}
	if ctx.classFlag and QL.ClassQuests then
		for _, id in ipairs(QL.ClassQuests(ctx.classFlag) or {}) do classQuests[id] = true end
	end
	for _, zone in ipairs(QL.ZoneOverview(ctx)) do
		local map = QL.AreaUiMap(zone.area)
		local w, h
		if map then w, h = mapSize(map) end
		local candidates, eligible, unplaced = {}, 0, 0
		if w then
			for _, id in ipairs(QL.ZoneQuests(zone.area)) do
				local st, lv = QL.NodeStatus(id, ctx), QL.QuestLevel(id)
				if (st == 'available' or st == 'active' or st == 'ready') and type(lv) == 'number' and lv >= math.max(1, level - 4) and lv <= level + (tonumber(QL.DB().planLevelAbove) or 3) then
					eligible = eligible + 1
					local target = QL.QuestTarget(id, ctx)
					local pts = target and target.points and stopPoints(target, map, w, h) or {}
					if #pts > 0 then candidates[#candidates + 1] = { id = id, pts = pts } else unplaced = unplaced + 1 end
				end
			end
		end
		local best, bestSpan, bestClass = {}, math.huge, 0
		for _, anchor in ipairs(candidates) do
			local group = {}
			for _, other in ipairs(candidates) do
				local _, dist = nearestOf(other.pts, anchor.pts[1])
				if dist and dist <= 600 * 600 then group[#group + 1] = { id = other.id, d = dist } end
			end
			table.sort(group, function(a,b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
			local ids, span, classCount = {}, 0, 0
			for i = 1, math.min(5, #group) do
				ids[i] = group[i].id; span = span + group[i].d
				if classQuests[group[i].id] then classCount = classCount + 1 end
			end
			if #ids > #best or (#ids == #best and (classCount > bestClass or (classCount == bestClass and span < bestSpan))) then best, bestSpan, bestClass = ids, span, classCount end
		end
		if #best > 0 then
			-- what the suggestion rests on, and what it does not know
			local xp, xpMissing, lo, hi = 0, 0, nil, nil
			for _, id in ipairs(best) do
				local q = QL.QuestXPAt and QL.QuestXPAt(id, level)
				if type(q) == 'number' and q > 0 then xp = xp + q else xpMissing = xpMissing + 1 end
				local lv = QL.QuestLevel(id)
				if type(lv) == 'number' then lo, hi = math.min(lo or lv, lv), math.max(hi or lv, lv) end
			end
			local dist, elsewhere
			if QL.QuestDistance then dist, elsewhere = QL.QuestDistance(best[1], ctx) end
			result[#result + 1] = { area = zone.area, quests = best, span = bestSpan, classQuests = bestClass,
				xp = xp, xpMissing = xpMissing, eligible = eligible, unplaced = unplaced, lo = lo, hi = hi,
				here = QL.PlayerZone and QL.PlayerZone() == zone.area or false,
				dist = type(dist) == 'number' and dist or nil, elsewhere = elsewhere }
		end
	end
	table.sort(result, function(a,b)
		if #a.quests ~= #b.quests then return #a.quests > #b.quests end
		if a.classQuests ~= b.classQuests then return a.classQuests > b.classQuests end
		if a.span ~= b.span then return a.span < b.span end
		return a.area < b.area
	end)
	while #result > 5 do table.remove(result) end
	return result
end

-- 2-opt on an open path that starts at `start`: reverse any segment that makes it shorter.
local function twoOpt(seq, start)
	local n = #seq
	if n < 3 then return seq end
	local function at(i) return i == 0 and start or seq[i].at end
	local improved, passes = true, 0
	while improved and passes < 50 do
		improved, passes = false, passes + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				-- edges (i-1, i) and (j, j+1) become (i-1, j) and (i, j+1)
				local a, b, c = at(i - 1), at(i), at(j)
				local dBefore = math.sqrt(d2(a, b))
				local dAfter = math.sqrt(d2(a, c))
				if j < n then
					local e = at(j + 1)
					dBefore = dBefore + math.sqrt(d2(c, e))
					dAfter = dAfter + math.sqrt(d2(b, e))
				end
				if dAfter + 1e-6 < dBefore then
					local lo, hi = i, j
					while lo < hi do seq[lo], seq[hi] = seq[hi], seq[lo]; lo, hi = lo + 1, hi - 1 end
					improved = true
				end
			end
		end
	end
	return seq
end

-- 2-opt when some stops weigh more (turn-ins waiting, QL.RouteStopCost): the leg into a waiting
-- turn-in costs its length times its weight only while other work (a stop that does not wait) still
-- comes after it; once nothing else is left it is a plain leg. So handing in last is worth it, and
-- going back early is not. (Weighting every turn-in leg the same wherever it stood let this pass undo
-- the nearest-first choice and send you back to hand in first.) The whole path's cost is compared
-- (routes are short: a dozen stops).
local function weightedCost(seq, start)
	local workAfter = {}
	local work = false
	for i = #seq, 1, -1 do
		workAfter[i] = work
		if (seq[i].weight or 1) == 1 then work = true end
	end
	local total, prev = 0, start
	for i, s in ipairs(seq) do
		local w = workAfter[i] and (s.weight or 1) or 1
		total = total + math.sqrt(d2(prev, s.at)) * w
		prev = s.at
	end
	return total
end

local function twoOptWeighted(seq, start)
	local n = #seq
	if n < 3 then return seq end
	local best = weightedCost(seq, start)
	local improved, passes = true, 0
	while improved and passes < 30 do
		improved, passes = false, passes + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local lo, hi = i, j
				while lo < hi do seq[lo], seq[hi] = seq[hi], seq[lo]; lo, hi = lo + 1, hi - 1 end
				local c = weightedCost(seq, start)
				if c + 1e-6 < best then
					best, improved = c, true
				else
					lo, hi = i, j
					while lo < hi do seq[lo], seq[hi] = seq[hi], seq[lo]; lo, hi = lo + 1, hi - 1 end
				end
			end
		end
	end
	return seq
end

-- The best order by trying them all (opts.best, a handful of stops): each stop at its point nearest
-- the one before; the cost is weightedCost's (a waiting turn-in counts more while work comes after
-- it). The real length so far is a lower bound of that cost, so a branch longer than the best whole
-- way is cut.
local EXACT_MAX = 7
local function exactOrder(stops, start)
	local n = #stops
	local best, bestSeq = math.huge, nil
	local used, seq, ats = {}, {}, {}
	local function evaluate()
		local work, workAfter = false, {}
		for i = n, 1, -1 do
			workAfter[i] = work
			if (seq[i].weight or 1) == 1 then work = true end
		end
		local total, prev = 0, start
		for i = 1, n do
			total = total + math.sqrt(d2(prev, ats[i])) * (workAfter[i] and (seq[i].weight or 1) or 1)
			prev = ats[i]
		end
		return total
	end
	local function walk(depth, cur, real)
		if real >= best then return end
		if depth > n then
			local c = evaluate()
			if c < best then
				best = c
				bestSeq = {}
				for i = 1, n do bestSeq[i] = { stop = seq[i], at = ats[i] } end
			end
			return
		end
		for i = 1, n do
			if not used[i] then
				used[i] = true
				local p, d = nearestOf(stops[i].pts, cur)
				seq[depth], ats[depth] = stops[i], p
				walk(depth + 1, p, real + math.sqrt(d))
				used[i] = false
			end
		end
	end
	walk(1, start, 0)
	return bestSeq
end

-- Or-opt: take one stop out and put it back where the whole way costs least, until nothing gains.
local function orOpt(seq, start)
	local n = #seq
	if n < 3 then return seq end
	local best = weightedCost(seq, start)
	local improved, passes = true, 0
	while improved and passes < 20 do
		improved, passes = false, passes + 1
		for i = 1, n do
			local s = table.remove(seq, i)
			local bestJ, bestC = i, nil
			for j = 1, n do
				table.insert(seq, j, s)
				local c = weightedCost(seq, start)
				if not bestC or c < bestC then bestJ, bestC = j, c end
				table.remove(seq, j)
			end
			table.insert(seq, bestJ, s)
			if bestC + 1e-6 < best then best, improved = bestC, true end
		end
	end
	return seq
end

-- opts.best (the "Recalculate" button): the best order of all for up to 7 stops, else nearest first +
-- 2-opt + or-opt. Normal re-plans (a stage change, a hand-in) keep the quicker way.
function QL.PlanRoute(ids, ctx, fixedOrder, opts)
	ctx = ctx or QL.Context()
	local result = { order = {}, legs = {}, total = 0, unplaced = {}, spots = {} }
	local map, px, py = QL.PlayerPosition()
	local w, h
	if map then w, h = mapSize(map) end -- (`map and mapSize(map)` would keep only the width)
	local stops = {}
	for _, id in ipairs(ids) do
		local t = QL.QuestTarget(id, ctx)
		local pts = (t and map and px and w) and stopPoints(t, map, w, h) or {}
		if #pts > 0 then
			-- a turn-in waits while other work is near (setting routeTurninWait; chains never wait)
			local weight = 1
			if not fixedOrder and QL.RouteStopCost and QL.QuestStage and QL.QuestStage(id, ctx) == "turnin" then
				weight = QL.RouteStopCost(id, "turnin", 1, ctx) or 1
			end
			stops[#stops + 1] = { id = id, pts = pts, weight = weight }
		else
			result.unplaced[#result.unplaced + 1] = id
		end
	end
	if fixedOrder then
		local byId = {}
		for _, stop in ipairs(stops) do byId[stop.id] = stop end
		local cur = (px and py and w and h) and { px * w, py * h } or nil
		result.unplaced = {}
		for _, id in ipairs(ids) do
			local stop = byId[id]
			local point, dist
			if stop and cur then point, dist = nearestOf(stop.pts, cur) end
			result.order[#result.order + 1] = id
			if point then
				result.spots[#result.order] = point.src
				local leg = math.sqrt(dist)
				result.legs[#result.order] = leg
				result.total = result.total + leg
				cur = point
			else
				result.unplaced[#result.unplaced + 1] = id
			end
		end
		return result
	end
	if #stops > 0 then
		-- nearest neighbour from the player, each stop at its point nearest to the stop before
		local cur = { px * w, py * h }
		local start = cur
		local left, seq = {}, {}
		local weighted = false
		for _, s in ipairs(stops) do
			left[#left + 1] = s
			if (s.weight or 1) ~= 1 then weighted = true end
		end
		while #left > 0 do
			local bi, bp, bc
			-- a turn-in waits only while other work is left
			local work = false
			for _, s in ipairs(left) do if (s.weight or 1) == 1 then work = true; break end end
			for i, s in ipairs(left) do
				local p, d = nearestOf(s.pts, cur)
				local c = math.sqrt(d) * (work and (s.weight or 1) or 1)
				if not bc or c < bc then bi, bp, bc = i, p, c end
			end
			local s = table.remove(left, bi)
			s.at = bp
			seq[#seq + 1] = s
			cur = bp
		end
		if weighted then twoOptWeighted(seq, start) else twoOpt(seq, start) end
		if opts and opts.best then
			if #seq <= EXACT_MAX then
				local exact = exactOrder(seq, start)
				if exact then
					for i, e in ipairs(exact) do e.stop.at = e.at; seq[i] = e.stop end
				end
			else
				orOpt(seq, start)
				-- each stop again at its point nearest the one before, in the new order
				local cur = start
				for _, s in ipairs(seq) do s.at = nearestOf(s.pts, cur); cur = s.at end
			end
		end
		local prev = start
		for _, s in ipairs(seq) do
			result.order[#result.order + 1] = s.id
			result.spots[#result.order] = s.at.src
			local leg = math.sqrt(d2(prev, s.at))
			result.legs[#result.legs + 1] = leg
			result.total = result.total + leg
			prev = s.at
		end
	end
	-- stops that cannot be measured from here (another continent, no data) go last
	for _, id in ipairs(result.unplaced) do result.order[#result.order + 1] = id end
	return result
end

-- Selection ------------------------------------------------------------------------------------------

local selected, selOrder = {}, {}

function QL.RouteSelect(id, on)
	if on and not selected[id] then
		selected[id] = true
		selOrder[#selOrder + 1] = id
	elseif not on and selected[id] then
		selected[id] = nil
		for i, v in ipairs(selOrder) do if v == id then table.remove(selOrder, i); break end end
	end
	QL.Fire("ROUTE_CHANGED")
end

function QL.RouteSelected(id) return selected[id] and true or false end
function QL.RouteSelection()
	local out = {}
	for _, id in ipairs(selOrder) do out[#out + 1] = id end
	return out
end
-- Take quests off the ticks (a route that took them ended, was put aside or deleted), quietly.
local function untick(ids)
	local any = false
	for _, id in ipairs(ids or {}) do
		if selected[id] then
			selected[id] = nil
			for i, v in ipairs(selOrder) do if v == id then table.remove(selOrder, i); break end end
			any = true
		end
	end
	return any
end

function QL.ClearRouteSelection()
	selected, selOrder = {}, {}
	QL.Fire("ROUTE_CHANGED")
end

-- Following ------------------------------------------------------------------------------------------

local route -- { ids = {..}, plan = {..}, startCount, signature }

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or "?"
	return tostring(name) .. "-" .. tostring(realm)
end

local function store()
	local db = QL.DB()
	if type(db.routes) ~= "table" then db.routes = {} end
	if route then
		db.routes[charKey()] = { ids = route.ids, startCount = route.startCount, manualOrder = route.manualOrder, completed = route.completed, steps = route.steps, off = route.off, offId = route.offId, name = route.name, reordered = route.reordered }
	else
		db.routes[charKey()] = nil
	end
end

-- Waiting routes ----------------------------------------------------------------------------------
-- Up to QL.MAX_ROUTES routes per character (the active one included). Starting a route while one
-- runs never drops it: it waits in QuestLineageDB.savedRoutes[char] (newest first) and can be
-- continued later where it was left; a quest handed in meanwhile counts as done there too.

QL.MAX_ROUTES = 10

local function savedList(create)
	local db = QL.DB()
	if type(db.savedRoutes) ~= "table" then
		if not create then return {} end
		db.savedRoutes = {}
	end
	local key = charKey()
	if type(db.savedRoutes[key]) ~= "table" then
		if not create then return {} end
		db.savedRoutes[key] = {}
	end
	return db.savedRoutes[key]
end

local function copyList(t)
	if type(t) ~= "table" then return nil end
	local out = {}
	for i, v in ipairs(t) do out[i] = v end
	return out
end

local function newRouteName()
	local db = QL.DB()
	if type(db.routeCounter) ~= "table" then db.routeCounter = {} end
	local key = charKey()
	local n = (tonumber(db.routeCounter[key]) or 0) + 1
	db.routeCounter[key] = n
	local area = QL.PlayerZone and QL.PlayerZone()
	local zone = area and QL.AreaName and QL.AreaName(area)
	return L("Route") .. " " .. n .. (zone and (" · " .. zone) or "")
end

-- routes kept now: the waiting ones and the active one
function QL.RouteCount() return #savedList() + (route and 1 or 0) end

-- room for one more route (a new one beside those kept)
function QL.RouteRoom() return QL.RouteCount() < QL.MAX_ROUTES end

function QL.RouteName() return route and route.name or nil end

-- The waiting routes: { {index, name, left, total, done, savedAt, next} }, newest first.
function QL.SavedRoutes()
	local out = {}
	for i, r in ipairs(savedList()) do
		local left = #(r.ids or {})
		out[#out + 1] = { index = i, name = r.name or (L("Route") .. " " .. i), left = left, total = math.max(tonumber(r.startCount) or left, left),
			done = #(r.completed or {}), savedAt = r.savedAt, next = r.ids and r.ids[1], ids = copyList(r.ids) }
	end
	return out
end

local function snapshot(r)
	return { name = r.name, ids = copyList(r.ids) or {}, startCount = r.startCount, manualOrder = copyList(r.plan or r.manualOrder),
		completed = copyList(r.completed) or {}, steps = r.steps, savedAt = time and time() or 0 }
end

-- What each route quest needs right now; a change means: plan again.
local function signature(ids, ctx)
	local parts = {}
	for _, id in ipairs(ids) do
		local s = QL.NodeStatus(id, ctx)
		local live = QL.LiveObjectives(id)
		local done = 0
		for _, o in ipairs(live or {}) do if o.done then done = done + 1 end end
		parts[#parts + 1] = id .. ":" .. s .. ":" .. done
	end
	return table.concat(parts, ",")
end

-- reorder: a quest's stage changed (or one was handed in): a staged route orders what is left again
-- from where you stand, the turn-ins waiting while other work is near (QL.TurninWait > 1)
local bestOnce -- the next re-plan tries every order (QL.RecalculateRoute)
local function replan(quiet, reorder)
	if not route then return end
	local ctx = QL.Context()
	local keep = {}
	for _, id in ipairs(route.ids) do
		local st = QL.NodeStatus(id, ctx)
		if (st == "closed" or st == "other") and not (ctx.log and ctx.log[id]) then
			-- can no longer be taken (an exclusive quest was done, or not for this character): nobody waits there
			if not route.dropped then route.dropped = {} end
			if not route.dropped[id] then
				route.dropped[id] = true
				route.startCount = math.max(0, (route.startCount or 0) - 1)
				QL.Print(L("Left out of the route, it can no longer be taken: ") .. tostring(QL.QuestTitle(id)), "warn")
			end
		elseif st ~= "done" and not route.gone[id] then
			keep[#keep + 1] = id
		else
			route.completed = route.completed or {}
			local seen = false
			for _, completedId in ipairs(route.completed) do if completedId == id then seen = true; break end end
			if not seen then route.completed[#route.completed + 1] = id end
			if QL.NoteRouteChainTurnIn then pcall(QL.NoteRouteChainTurnIn, id, route) end
		end
	end
	route.ids = keep
	if #keep == 0 then
		QL.Print(L("Route complete."), "success")
		local db = QL.DB()
		db.finishedRoutes = type(db.finishedRoutes) == 'table' and db.finishedRoutes or {}
		db.finishedRoutes[charKey()] = route.completed
		route = nil
		store()
		if QL.ClearArrow then QL.ClearArrow() end
		QL.Fire("ROUTE_CHANGED")
		return
	end
	local waits = QL.TurninWait and QL.TurninWait() > 1
	if route.steps and QL.QuestStage and reorder and waits then
		-- staged route, a stage changed: nearest first from here again, turn-ins weighted (each quest
		-- stands at its current stage, so its stages stay in order); kept until the next change
		local planned = QL.PlanRoute(keep, ctx, false)
		keep = {}
		for _, id in ipairs(planned.order) do keep[#keep + 1] = id end
		route.ids, route.manualOrder, route.reordered = keep, keep, true
	elseif route.steps and route.reordered and route.manualOrder then
		-- the order of the last re-ordering holds until the next stage change
		local wanted, ordered = {}, {}
		for _, id in ipairs(keep) do wanted[id] = true end
		for _, id in ipairs(route.manualOrder) do if wanted[id] then ordered[#ordered + 1] = id; wanted[id] = nil end end
		for _, id in ipairs(keep) do if wanted[id] then ordered[#ordered + 1] = id; wanted[id] = nil end end
		keep, route.ids, route.manualOrder = ordered, ordered, ordered
	elseif route.steps and QL.QuestStage then
		-- a staged plan (Plan.lua): each quest goes where its current stage stands in the plan, so the
		-- stages of several quests interleave (pick up A, pick up B, do A, ...); a quest whose stage is
		-- not in the plan (one added later) comes last
		local at = {}
		for _, id in ipairs(keep) do
			local stage = QL.QuestStage(id, ctx)
			local pos
			for n, st in ipairs(route.steps) do
				if st.id == id and st.stage == stage then pos = n; break end
			end
			if not pos then
				for n, st in ipairs(route.steps) do
					if st.id == id and (QL.PLAN_RANK or {})[st.stage] and QL.PLAN_RANK[st.stage] > (QL.PLAN_RANK[stage] or 0) then pos = n; break end
				end
			end
			at[id] = pos or math.huge
		end
		local index = {}
		for i, id in ipairs(keep) do index[id] = i end
		table.sort(keep, function(a, b)
			if at[a] ~= at[b] then return at[a] < at[b] end
			return index[a] < index[b]
		end)
		route.ids, route.manualOrder = keep, keep
	elseif route.manualOrder then
		local wanted, ordered = {}, {}
		for _, id in ipairs(keep) do wanted[id] = true end
		for _, id in ipairs(route.manualOrder) do if wanted[id] then ordered[#ordered + 1] = id; wanted[id] = nil end end
		for _, id in ipairs(keep) do if wanted[id] then ordered[#ordered + 1] = id; wanted[id] = nil end end
		keep, route.ids, route.manualOrder = ordered, ordered, ordered
	end
	local plan = QL.PlanRoute(keep, ctx, route.manualOrder ~= nil, bestOnce and { best = true } or nil)
	bestOnce = nil
	route.plan = plan.order
	route.spots = plan.spots
	route.total = plan.total
	route.signature = signature(keep, ctx)
	local first = plan.order[1]
	local was = QL.ArrowQuest and QL.ArrowQuest()
	-- off the route (the arrow was pointed elsewhere by hand): the plan follows along, the arrow stays
	if QL.SetArrowTarget and first ~= was and not route.off then
		route.steering = true
		QL.SetArrowTarget(first, true)
		route.steering = nil
		if not quiet then QL.Print(L("Route, next: ") .. QL.QuestTitle(first)) end
	end
	store()
	QL.Fire("ROUTE_CHANGED")
end

function QL.StartRoute(ids, quiet, manual, steps)
	local list = {}
	for _, id in ipairs(ids or QL.RouteSelection()) do list[#list + 1] = id end
	if #list == 0 then return end
	-- a running route is never dropped: it waits (and with no room left, nothing starts)
	if route then
		if not QL.RouteRoom() then
			QL.Print(L("%d routes are kept already: continue or delete one under My routes first."):format(QL.MAX_ROUTES), "warn")
			return false
		end
		QL.ParkRoute(true)
	end
	local db = QL.DB()
	if type(db.finishedRoutes) == 'table' then db.finishedRoutes[charKey()] = nil end
	route = { ids = list, startCount = #list, gone = {}, completed = {}, manualOrder = (manual or steps) and list or nil,
		steps = type(steps) == "table" and #steps > 0 and steps or nil, name = newRouteName() }
	-- the ticks became this route: clear them, or they would come back as ticks when it ends
	selected, selOrder = {}, {}
	-- a new route of your own picks (no hand order, no plan's steps): its shortest order from here
	if not route.manualOrder and not route.steps then bestOnce = true end
	replan(true)
	if route and not quiet then
		QL.Print(L("Route: %d stops · about %s"):format(#route.plan, QL.DistanceTextYards(route.total)))
	end
end

function QL.StopRoute()
	if not route then return end
	untick(route.ids)
	route = nil
	-- an old finished route's "Completed" rows would stay on the Route filter: gone with it
	local db = QL.DB()
	if type(db.finishedRoutes) == 'table' then db.finishedRoutes[charKey()] = nil end
	store()
	if QL.ClearArrow then QL.ClearArrow() end
	QL.Fire("ROUTE_CHANGED")
end

-- The running route goes on the waiting list (where it was left: order, steps, what is done).
function QL.ParkRoute(quiet)
	if not route then return false end
	local list = savedList(true)
	table.insert(list, 1, snapshot(route))
	local name = route.name
	untick(route.ids)
	route = nil
	store()
	if QL.ClearArrow then QL.ClearArrow() end
	if not quiet then QL.Print(L("Waiting: %s"):format(name or L("Route")), "info") end
	QL.Fire("ROUTE_CHANGED")
	return true
end

-- Continue a waiting route; the running one (if any) takes its place on the list.
function QL.ResumeSavedRoute(index)
	local list = savedList()
	local r = list[index]
	if not r then return false end
	table.remove(list, index)
	if route then table.insert(list, 1, snapshot(route)) end
	route = { ids = copyList(r.ids) or {}, startCount = tonumber(r.startCount) or #(r.ids or {}), manualOrder = copyList(r.manualOrder),
		steps = type(r.steps) == "table" and #r.steps > 0 and r.steps or nil, completed = copyList(r.completed) or {}, gone = {},
		name = r.name }
	if #route.ids == 0 then route = nil; store(); QL.Fire("ROUTE_CHANGED"); return false end
	replan(true)
	if route then QL.Print(L("Route: %s · %d stops left"):format(route.name or L("Route"), #route.ids), "info") end
	return true
end

function QL.DeleteSavedRoute(index)
	local list = savedList()
	if not list[index] then return false end
	untick(list[index].ids)
	table.remove(list, index)
	QL.Fire("ROUTE_CHANGED")
	return true
end

-- Put quests (and a plan's steps) into the running route instead of starting another.
function QL.MergeIntoRoute(ids, steps)
	if not route then return false end
	local have, added = {}, 0
	for _, id in ipairs(route.ids) do have[id] = true end
	for _, id in ipairs(ids or {}) do
		if not have[id] then
			have[id] = true
			route.ids[#route.ids + 1] = id
			if route.manualOrder and route.manualOrder ~= route.ids then route.manualOrder[#route.manualOrder + 1] = id end
			added = added + 1
		end
	end
	if route.steps and type(steps) == "table" then
		for _, st in ipairs(steps) do route.steps[#route.steps + 1] = st end
	end
	route.startCount = route.startCount + added
	replan(true)
	if route then QL.Print(L("%d quests added to %s."):format(added, route.name or L("the route")), "success") end
	return added
end

-- Remove a stop without abandoning the quest or treating it as completed.
function QL.RemoveRouteQuest(id)
	if not route then return false end
	local found
	for i, questId in ipairs(route.ids) do
		if questId == id then found = i; break end
	end
	if not found then return false end
	table.remove(route.ids, found)
	route.startCount = math.max(#route.ids, route.startCount - 1)
	selected[id] = nil
	for i, questId in ipairs(selOrder) do
		if questId == id then table.remove(selOrder, i); break end
	end
	if #route.ids == 0 then QL.StopRoute() else replan(true) end
	return true
end

function QL.MoveRouteQuest(id, offset, makeFirst)
	if not route or not route.plan then return false end
	local order, index = {}, nil
	for i, questId in ipairs(route.plan) do order[i] = questId; if questId == id then index = i end end
	if not index then return false end
	local dest = makeFirst and 1 or math.max(1, math.min(#order, index + (tonumber(offset) or 0)))
	if dest == index then return false end
	table.remove(order, index)
	table.insert(order, dest, id)
	route.manualOrder = order
	route.steps = nil -- your own order from now on
	replan(true)
	return true
end

-- Back to the route after pointing the arrow elsewhere: the arrow turns to the route's next stop.
function QL.ResumeRoute()
	if not route then return false end
	route.off, route.offId = nil, nil
	-- a way mark you went to on the way is done with (Waypoint.lua)
	if QL.WaypointDrop then QL.WaypointDrop() end
	local first = route.plan and route.plan[1]
	if first and QL.SetArrowTarget then
		route.steering = true
		pcall(QL.SetArrowTarget, first, true)
		route.steering = nil
	end
	store()
	QL.Fire("ROUTE_CHANGED")
	return true
end

-- "Recalculate": the running route in its best order from where you stand, whatever happened to it:
-- your own order, an old plan's steps, a kept re-order, being off the route and the road choices are
-- dropped (the quests and what is done stay). Returns false without a route; the card says the old
-- and the new straight-line length.
function QL.RecalculateRoute()
	if not route then
		QL.Print(L("No route is running."), "warn")
		return false
	end
	local before, oldOrder = route.total, table.concat(route.plan or route.ids or {}, ",")
	local seen, ids = {}, {}
	for _, id in ipairs(route.ids or {}) do
		if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
	end
	route.ids = ids
	route.manualOrder, route.reordered, route.steps, route.signature = nil, nil, nil, nil
	route.off, route.offId = nil, nil
	route.gone = route.gone or {}
	if QL.ResetRoadDecisions then QL.ResetRoadDecisions() end
	bestOnce = true
	replan(true)
	if not route then return true end -- every stop was already done
	local fmt = QL.FormatDistance or function(y) return math.floor(y) .. " yd" end
	if table.concat(route.plan or {}, ",") == oldOrder then
		QL.Print(L("The route is already in its shortest order (%d stops)."):format(#route.ids), "info")
	else
		local text = L("Route recalculated · %d stops · ~%s"):format(#route.ids, fmt(route.total or 0))
		if type(before) == "number" and before > 0 then text = text .. "  " .. L("(before ~%s)"):format(fmt(before)) end
		QL.Print(text, "success")
	end
	-- the arrow back to the route's first stop
	local first = route.plan and route.plan[1]
	if first and QL.SetArrowTarget then
		route.steering = true
		QL.SetArrowTarget(first, true)
		route.steering = nil
	end
	return true
end

function QL.RouteActive() return route ~= nil end
function QL.RouteOff() return route ~= nil and route.off == true end
function QL.RouteSteering() return route and route.steering or false end
function QL.RouteToken() return route end
function QL.RouteCompleted()
	local db = QL.DB()
	local completed = route and route.completed or (type(db.finishedRoutes) == 'table' and db.finishedRoutes[charKey()])
	local out = {}
	for _, id in ipairs(completed or {}) do out[#out + 1] = id end
	return out
end

-- Insert an accepted quest into the existing plan. An explicitly ordered plan
-- keeps its order and appends the new quest; automatic plans are optimized again.
function QL.AddRouteQuest(id, expected)
	if not route or (expected and expected ~= route) then return false end
	for _, questId in ipairs(route.ids) do if questId == id then return false end end
	if not id then return false end
	route.ids[#route.ids + 1] = id
	if route.manualOrder and route.manualOrder ~= route.ids then route.manualOrder[#route.manualOrder + 1] = id end
	route.startCount = route.startCount + 1
	replan(true)
	return true
end

-- The staged route's steps { {id, stage, stop} } as a copy, nil for a route without steps (plain ticks):
-- what the Steps window (Steps.lua) lists. Each step stays in the list; whether it is done follows
-- the quest's stage (QL.QuestStage).
function QL.RouteSteps()
	if not route or type(route.steps) ~= "table" or #route.steps == 0 then return nil end
	local out = {}
	for i, s in ipairs(route.steps) do out[i] = { id = s.id, stage = s.stage, stop = s.stop } end
	return out
end

-- { index = stop number now, total = stops at the start, next = quest id, order = planned ids }
function QL.RouteInfo()
	if not route or not route.plan then return nil end
	local done = route.startCount - #route.ids
	return { index = done + 1, total = route.startCount, next = route.plan[1], order = route.plan, spots = route.spots or {}, length = route.total }
end

-- /ql route: every stop of the running route with what it points at, so a stop with nobody there can be traced
function QL.RouteDebug()
	local info = QL.RouteInfo()
	if not info then QL.Chat("No route is running."); return end
	local ctx = QL.Context()
	for i, id in ipairs(info.order) do
		local t = QL.QuestTarget(id, ctx)
		local spot = info.spots[i]
		local by = QL.Q(id, t and t.kind == "turnin" and "finishedBy" or "startedBy")
		local npcs = {}
		if type(by) == "table" then
			for _, n in ipairs(QL.Ids(by[1])) do npcs[#npcs + 1] = ("npc %d %s"):format(n, tostring(QL.N(n, "name"))) end
			for _, o in ipairs(QL.Ids(by[2])) do npcs[#npcs + 1] = ("object %d %s"):format(o, tostring(QL.O(o, "name"))) end
		end
		local qa = QL.QuestieAvailable and QL.QuestieAvailable(id)
		QL.Chat(("%d. quest %d %s · status %s · %s · Questie lists: %s"):format(i, id, tostring(QL.QuestTitle(id)),
			tostring(QL.NodeStatus(id, ctx)), t and (t.kind .. " (" .. tostring(t.label) .. ")") or "no target", tostring(qa)))
		if spot then QL.Chat(("   spot: map %s at %.3f, %.3f · %d points · %s"):format(tostring(spot.map), spot.x or 0, spot.y or 0, t and #t.points or 0, spot.patrol and "PATROL point" or "spawn")) end
		QL.Chat("   " .. (#npcs > 0 and table.concat(npcs, ", ") or "no giver/ender in the database"))
	end
end

-- The position of a quest in the current plan (1 = next), or nil.
function QL.RouteStop(id)
	if not route or not route.plan then return nil end
	for i, v in ipairs(route.plan) do if v == id then return i end end
	return nil
end

function QL.DistanceTextYards(y)
	return QL.FormatDistance((y and y > 0) and y or 0)
end

-- A quest's stage changed (taken, objectives done): plan the rest again from here.
QL.On("STATE_CHANGED", function()
	if not route then return end
	local ok, err = pcall(function()
		local sig = signature(route.ids, QL.Context())
		if sig ~= route.signature then replan(false, true) end
	end)
	if not ok then QL.Debug("route: " .. tostring(err)) end
end)

-- Handed in: it leaves the route at once (the log may not say "completed" yet).
QL.Event("QUEST_TURNED_IN", function(_, id)
	if id then
		local list = savedList()
		for i = #list, 1, -1 do
			local r = list[i]
			for j, q in ipairs(r.ids or {}) do
				if q == id then
					table.remove(r.ids, j)
					r.completed = r.completed or {}
					r.completed[#r.completed + 1] = id
					break
				end
			end
			if #(r.ids or {}) == 0 then
				table.remove(list, i)
				QL.Print(L("Waiting route complete: %s"):format(r.name or L("Route")), "success")
			end
		end
	end
	if route and id then
		route.gone[id] = true
		-- the quest you left the route for is handed in: back to the route
		if route.off and route.offId == id then route.off, route.offId = nil, nil end
		local ok, err = pcall(replan, false, true)
		if not ok then QL.Debug("route: " .. tostring(err)) end
	end
end)

-- Pointing the arrow elsewhere by hand never ends the route: it is kept, marked "off route", and
-- the arrow follows the player's choice. "Back to route" (QL.ResumeRoute), pointing at the route's
-- next stop again, or handing in the quest you left for returns to it. Only Stop ends a route.
QL.On("ARROW_CHANGED", function(id)
	-- a cleared arrow (quest handed in or abandoned, right-click) is not a choice: the next re-plan
	-- points it at the route again
	if not route or route.steering or id == nil then return end
	local first = route.plan and route.plan[1]
	if id == first then
		if route.off then
			route.off, route.offId = nil, nil
			store()
			QL.Fire("ROUTE_CHANGED")
		end
		return
	end
	local was = route.off
	route.off = true
	route.offId = type(id) == "number" and id or nil
	store()
	if not was then QL.Print(L("Off route: the route is kept. \"Back to route\" returns to it."), "info") end
	QL.Fire("ROUTE_CHANGED")
end)

QL.Event("PLAYER_LOGIN", function()
	local db = QL.DB()
	local saved = type(db.routes) == "table" and db.routes[charKey()]
	if saved and type(saved.ids) == "table" and #saved.ids > 0 then
		QL.WhenIndexed(function()
			route = { ids = saved.ids, startCount = saved.startCount or #saved.ids, manualOrder = type(saved.manualOrder) == "table" and saved.manualOrder or nil, steps = type(saved.steps) == "table" and saved.steps or nil, completed = type(saved.completed) == 'table' and saved.completed or {}, gone = {}, off = saved.off == true or nil, offId = tonumber(saved.offId), name = saved.name, reordered = saved.reordered == true or nil }
			local ok, err = pcall(replan, true)
			if not ok then QL.Debug("route restore: " .. tostring(err)) end
		end)
	end
end)

-- the turn-in waiting setting changed: the running route orders itself again from here
QL.On("SETTING_CHANGED", function(key)
	if key ~= "routeTurninWait" or not route then return end
	local ok, err = pcall(replan, true, true)
	if not ok then QL.Debug("route: " .. tostring(err)) end
end)

-- Dungeon quests going into a route: ask first. QL.RouteDungeonQuests(ids, ctx) lists the ones that
-- need the dungeon itself (QL.QuestDungeon; a quest ready to hand in is turned in outside, already in
-- the running route or said yes to this session: not asked again). QL.AskDungeonQuests(ids, onDone)
-- calls onDone(ids) at once when there are none; else it asks "Add them too" (onDone(ids)) / "Leave
-- them out" (onDone(ids without them)) / Cancel (nothing).
local dungeonYes = {}
-- quests the player already chose as dungeon quests (the Dungeons tab's "Add to route"): not asked
-- again this session; off = forget them (asked again)
function QL.MarkDungeonYes(ids, off)
	for _, id in ipairs(ids or {}) do dungeonYes[id] = (not off) or nil end
end

function QL.RouteDungeonQuests(ids, ctx)
	ctx = ctx or QL.Context()
	local out = {}
	for _, id in ipairs(ids or {}) do
		local d = QL.QuestDungeon and QL.QuestDungeon(id)
		local stage = QL.QuestStage and QL.QuestStage(id, ctx)
		local inRoute = QL.RouteStop and QL.RouteStop(id)
		if d and stage and stage ~= "turnin" and not inRoute and not dungeonYes[id] then
			out[#out + 1] = { id = id, dungeon = d }
		end
	end
	return out
end

function QL.AskDungeonQuests(ids, onDone)
	local found = QL.RouteDungeonQuests(ids)
	if #found == 0 or not (QL.Theme and QL.Theme.Confirm) then onDone(ids); return false end
	local L = QL.L
	local lines = {}
	for i, f in ipairs(found) do
		if i > 5 then lines[#lines + 1] = L("... and %d more"):format(#found - 5); break end
		local kind = f.dungeon.kind == "raid" and L("Raid") or (f.dungeon.kind == "battleground" and L("Battleground") or L("Dungeon"))
		lines[#lines + 1] = "• " .. (QL.QuestTitle(f.id) or ("#" .. f.id)) .. "  |cff9aa3b5(" .. kind .. ": " .. (f.dungeon.name or "?") .. ")|r"
	end
	local text = (#found == 1 and L("This quest is done inside a dungeon:") or L("These quests are done inside a dungeon:"))
		.. "\n" .. table.concat(lines, "\n") .. "\n\n"
		.. L("A dungeon usually needs a group, and the arrow cannot lead you inside. Add it to the route too?")
	QL.Theme.Confirm(L("DUNGEON QUEST"), text, L("Add them too"), function()
		for _, f in ipairs(found) do dungeonYes[f.id] = true end
		onDone(ids)
	end, L("Leave them out"), function()
		local skip, kept = {}, {}
		for _, f in ipairs(found) do skip[f.id] = true end
		for _, id in ipairs(ids) do if not skip[id] then kept[#kept + 1] = id end end
		onDone(kept, skip)
	end)
	return true
end

-- the plan's steps without the quests left out
function QL.StepsWithout(steps, skip)
	if not steps or not skip then return steps end
	local out = {}
	for _, st in ipairs(steps) do if not skip[st.id] then out[#out + 1] = st end end
	return out
end
