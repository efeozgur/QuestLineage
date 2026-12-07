-- The adventure plan: quests split into their stages (pick up, do the objectives, turn in) and ordered
-- so that every stage comes after the one before it, nearest first from where you stand. Stages that
-- happen at one place (two quests from one giver, turn-ins to one person, objectives in one area)
-- become one stop. Pure logic, no frames: Window.lua draws it, Route.lua follows it.
--
-- Distances are straight-line world yards between known spots (QuestieDB spawns): an estimate, never a
-- walkable path. A stage without a known spot is listed apart (unplaced), never guessed.
local ADDON, QL = ...

local RADIUS = 1500       -- yards from you: quests farther away are not suggested
local LIMIT = 6           -- quests per plan
local MERGE = 40          -- yards: a pickup or turn-in this close to the stop joins it
local MERGE_AREA = 120    -- yards: objectives this close to an objective stop join it
local AVAILABLE_COST = 1.5 -- an unaccepted quest counts as this much farther when choosing quests

QL.PLAN_STAGES = { "pickup", "objective", "turnin" }
local ORDER = { pickup = 1, objective = 2, turnin = 3 }
QL.PLAN_RANK = ORDER

-- The stage a quest is in now: "pickup" (not taken), "objective", "turnin" (ready, or no objective
-- spots in the database), nil when done.
function QL.QuestStage(id, ctx)
	local st = QL.NodeStatus(id, ctx)
	if st == "done" then return nil end
	if st == "ready" or (ctx.complete and ctx.complete[id]) then return "turnin" end
	if st == "active" or (ctx.log and ctx.log[id]) then
		local t = QL.QuestTarget and QL.QuestTarget(id, ctx)
		return (t and t.kind == "objective") and "objective" or "turnin"
	end
	return "pickup"
end

-- The stages still ahead of a quest, from the one it is in now.
local function stagesAhead(id, ctx)
	local now = QL.QuestStage(id, ctx)
	if not now then return {} end
	local out = {}
	for _, s in ipairs(QL.PLAN_STAGES) do
		if ORDER[s] >= ORDER[now] then out[#out + 1] = s end
	end
	return out
end

local function worldOf(points, inst)
	local out = {}
	for i = 1, math.min(#points, 60) do
		local p = points[i]
		local ci, x, y = QL.WorldPoint(p.map, p.x, p.y)
		if ci ~= nil and ci == inst then out[#out + 1] = { x = x, y = y, src = p } end
	end
	return out
end

local function nearestOf(pts, from)
	local best, bd
	for _, p in ipairs(pts) do
		local d = math.sqrt((p.x - from.x) ^ 2 + (p.y - from.y) ^ 2)
		if not bd or d < bd then best, bd = p, d end
	end
	return best, bd
end

-- Turn-ins wait ------------------------------------------------------------------------------------
-- Handing in can wait while other work (objectives, pickups) is near: a turn-in's distance counts as
-- `QL.TurninWait()` times longer when choosing what comes next (setting routeTurninWait, 250 = x2.5,
-- 100 = no waiting). A turn-in that opens the next quest of a chain is never held back: handing it in
-- on the way opens more work. Used by the plan here and by Route.lua's route order.

-- Does handing this quest in open a quest you could take next (not done, not in the log, not above
-- the Route page's level limit)?
function QL.TurninOpensChain(id, ctx)
	ctx = ctx or QL.Context()
	local level = tonumber(ctx.level)
	local above = tonumber(QL.DB().planLevelAbove) or 3
	local function suits(nextId)
		nextId = tonumber(nextId)
		if not nextId or (ctx.done and ctx.done[nextId]) or (ctx.log and ctx.log[nextId]) then return false end
		local lv = QL.QuestLevel and QL.QuestLevel(nextId)
		if level and type(lv) == "number" and lv > level + above then return false end
		return true
	end
	if QL.Dependents then
		for _, e in ipairs(QL.Dependents(id) or {}) do
			if type(e) == "table" and e[2] ~= "parent" and suits(e[1]) then return true end
		end
	end
	if QL.Ids and QL.Q then
		for _, nextId in ipairs(QL.Ids(QL.Q(id, "nextQuestInChain"))) do
			if suits(nextId) then return true end
		end
	end
	return false
end

-- How many times longer a turn-in's way counts (1 = not at all).
function QL.TurninWait()
	return math.max(1, (tonumber(QL.DB().routeTurninWait) or 250) / 100)
end

-- What going `d` yards to this stage costs when choosing the next stop (pure apart from the setting).
-- A quest well above your level waits too (setting routeLevelWait, on; the user's call 2026-12-05):
-- its pickup and objective stages count farther the more levels it is above you (+2 = x1.5, +3 = x2,
-- +4 and up = x2.5) while easier work is left, so that work comes first and you have gained levels by
-- the time you get there; at most +1 it is a plain stop. Never a turn-in (that work is done) and never
-- a quest of unknown level. -> the factor (1 = no waiting)
function QL.LevelWait(id, stage, ctx)
	if stage == "turnin" or QL.DB().routeLevelWait == false then return 1 end
	local lv = QL.QuestLevel and QL.QuestLevel(id)
	local me = ctx and ctx.level
	if type(lv) ~= "number" or type(me) ~= "number" then return 1 end
	local over = lv - me
	if over < 2 then return 1 end
	return math.min(2.5, 1 + 0.5 * (over - 1))
end

function QL.RouteStopCost(id, stage, d, ctx)
	if type(d) ~= "number" or stage ~= "turnin" then return d end
	local w = QL.TurninWait()
	if w <= 1 or QL.TurninOpensChain(id, ctx) then return d end
	return d * w
end

-- The arrow without a route: the arrow's quest `id` just became ready to hand in. Where should it go
-- now? Other logged quests' work counts at its distance, a turn-in that waits (QL.RouteStopCost) at
-- x the setting while some work is left; with no work left the nearest turn-in. Returns the quest to
-- go to when it is not `id` (and why: "work" | "turnin", its distance, the turn-in's distance), else
-- nil. `distOf(qid, ctx)` -> yards or nil (default: straight line from here to the quest's target).
function QL.NextAfterReady(id, ctx, distOf)
	ctx = ctx or QL.Context()
	distOf = distOf or function(q, c)
		local t = QL.QuestTarget(q, c)
		local loc = t and QL.Locate and QL.Locate(t)
		if not loc or loc.otherMap then return nil end
		return loc.dist
	end
	if QL.TurninWait() <= 1 then return nil end
	local own = distOf(id, ctx)
	if not own then return nil end
	local work, workD, turnin, turninD
	for q in pairs(ctx.log or {}) do
		if q ~= id then
			local stage = QL.QuestStage and QL.QuestStage(q, ctx)
			local d = (stage == "objective" or stage == "turnin") and distOf(q, ctx)
			if d then
				if stage == "objective" then
					if not workD or d < workD then work, workD = q, d end
				elseif not turninD or d < turninD then
					turnin, turninD = q, d
				end
			end
		end
	end
	-- some work is left: it comes first when it is nearer than this turn-in counts
	if work then
		if workD < QL.RouteStopCost(id, "turnin", own, ctx) then return work, "work", workD, own end
		return nil
	end
	-- only turn-ins left: the nearest first
	if turnin and turninD < own then return turnin, "turnin", turninD, own end
	return nil
end

-- The plan's stops in their shortest order, each quest's stages still in order (pick up, do, turn in).
-- Stops keep their spots; a leg into a stop of waiting turn-ins (every step a turn-in that waits,
-- QL.RouteStopCost) counts x its weight while a stop with other work comes after it. Up to 7 stops
-- every allowed order is tried (the real length so far bounds a branch); more: stop-by-stop moves
-- (or-opt) while the order stays allowed. Pure apart from the setting.
local BEST_EXACT = 7
local function legLength(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

function QL.OrderPlanStops(stops, here, weightOf)
	local n = #stops
	if n < 2 then return stops end
	local weight = {}
	for i, stop in ipairs(stops) do weight[stop] = weightOf and weightOf(stop) or 1 end
	-- which stops hold an earlier stage of the same quest: they must come first
	local needs = {}
	for i, a in ipairs(stops) do
		needs[a] = {}
		for _, sa in ipairs(a.steps) do
			for j, b in ipairs(stops) do
				if j ~= i then
					for _, sb in ipairs(b.steps) do
						if sb.id == sa.id and (ORDER[sb.stage] or 0) < (ORDER[sa.stage] or 0) then needs[a][b] = true end
					end
				end
			end
		end
	end
	local function cost(seq)
		local work, after = false, {}
		for i = #seq, 1, -1 do after[i] = work; if weight[seq[i]] == 1 then work = true end end
		local total, prev = 0, here
		for i, stop in ipairs(seq) do
			total = total + legLength(prev, stop.world) * (after[i] and weight[stop] or 1)
			prev = stop.world
		end
		return total
	end
	local function allowed(seq)
		local placed = {}
		for _, stop in ipairs(seq) do
			for b in pairs(needs[stop]) do if not placed[b] then return false end end
			placed[stop] = true
		end
		return true
	end
	if not allowed(stops) then return stops end
	local best, bestSeq = cost(stops), nil
	if n <= BEST_EXACT then
		local used, seq = {}, {}
		local function walk(depth, cur, real)
			if real >= best then return end
			if depth > n then
				local c = cost(seq)
				if c < best - 1e-6 then
					best, bestSeq = c, {}
					for i = 1, n do bestSeq[i] = seq[i] end
				end
				return
			end
			for _, stop in ipairs(stops) do
				if not used[stop] then
					local ok = true
					for b in pairs(needs[stop]) do if not used[b] then ok = false; break end end
					if ok then
						used[stop] = true
						seq[depth] = stop
						walk(depth + 1, stop.world, real + legLength(cur, stop.world))
						used[stop] = nil
						seq[depth] = nil
					end
				end
			end
		end
		walk(1, here, 0)
		return bestSeq or stops
	end
	local seq = {}
	for i, stop in ipairs(stops) do seq[i] = stop end
	local improved, passes = true, 0
	while improved and passes < 20 do
		improved, passes = false, passes + 1
		for i = 1, n do
			local stop = table.remove(seq, i)
			local bestJ, bestC = i, nil
			for j = 1, n do
				table.insert(seq, j, stop)
				if allowed(seq) then
					local c = cost(seq)
					if not bestC or c < bestC then bestJ, bestC = j, c end
				end
				table.remove(seq, j)
			end
			table.insert(seq, bestJ, stop)
			if bestC and bestC + 1e-6 < best then best, improved = bestC, true end
		end
	end
	return seq
end

-- Why a quest is in the plan, and what is not known about it: { logged, level, levelKnown, xp, class, chain }.
local function reasonsFor(id, ctx, classSet)
	local lv = QL.QuestLevel and QL.QuestLevel(id)
	local known = type(lv) == "number" and lv > 0
	local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
	local chain = QL.ChainSummary and QL.ChainSummary(id, ctx)
	return {
		logged = ctx.log and ctx.log[id] and true or false,
		level = known and lv or nil,
		xp = (type(xp) == "number" and xp > 0) and xp or nil,
		class = classSet[id] or false,
		chain = chain and { index = chain.index, total = chain.total } or nil,
	}
end

-- QL.BuildGuidePlan(ctx, opts) -> plan
--   opts.limit (quests, 6), opts.radius (yards, 1500), opts.available (take unaccepted quests of your
--   zone too; default: setting adventureAvailable), opts.exclude = { [id] = true }, opts.area (zone),
--   opts.only = { [id] = true }: plan these quests and no others (chosen by hand on a region's page:
--   no level, grey, creature or filter checks; creatures too high are said in info[id].mobHigh),
--   opts.filter (nil | "class" | "chain": quests not in your log must be class quests / part of a
--   chain; default: setting planFilter), opts.include = { [id] = true } (taken in beyond the limit).
--   plan.spare = { {id, d (yards), logged, why = "limit" | "filter"} }: candidates within the radius
--   left out by the limit or the filter, nearest first (at most 8): what could be added.
--   plan = { stops = { { steps = { {id, stage, label} }, point = {map,x,y}, dist } }, unplaced = {
--   {id, stage, why} }, quests = { ids, first stop first }, info = { [id] = reasons }, total = yards,
--   reason = nil | "no position" | "no level" | "no quests" }
function QL.BuildGuidePlan(ctx, opts)
	ctx = ctx or QL.Context()
	opts = opts or {}
	local plan = { stops = {}, unplaced = {}, quests = {}, info = {}, total = 0, spare = {} }
	local level = tonumber(ctx.level)
	if not level or level <= 0 then plan.reason = "no level"; return plan end
	local map, px, py = QL.PlayerPosition()
	local inst, wx, wy
	if map and px then inst, wx, wy = QL.WorldPoint(map, px, py) end
	if inst == nil then plan.reason = "no position"; return plan end
	local here = { x = wx, y = wy }
	local db = QL.DB()
	local radius = opts.radius or tonumber(db.planRadius) or RADIUS
	local limit = opts.limit or tonumber(db.planQuests) or LIMIT
	local above = opts.above or tonumber(db.planLevelAbove) or 3
	local withGrey = opts.grey
	if withGrey == nil then withGrey = db.planGrey == true end
	local exclude = opts.exclude or {}
	local takeAvailable = opts.available
	if takeAvailable == nil then takeAvailable = QL.DB().adventureAvailable ~= false end
	local only = type(opts.only) == "table" and opts.only or nil
	local filter = opts.filter
	if filter == nil and not only then filter = db.planFilter end
	if filter ~= "class" and filter ~= "chain" then filter = nil end
	local include = opts.include or {}
	local classSet = {}
	if ctx.classFlag and QL.ClassQuests then
		for _, id in ipairs(QL.ClassQuests(ctx.classFlag) or {}) do classSet[id] = true end
	end
	local grey = QL.GreyLevel and QL.GreyLevel(level) or (level - 6)

	-- candidates: logged quests, then (when asked) what your zone offers now
	local seen, candidates = {}, {}
	local tooHard = {} -- creatures far above you (setting mobLevelAbove): left out, offered apart
	local function consider(id, logged)
		if seen[id] or exclude[id] then return end
		if only and not only[id] then return end
		seen[id] = true
		local lv = QL.QuestLevel and QL.QuestLevel(id)
		local known = type(lv) == "number" and lv > 0
		if not only then
			if known and lv > level + above then return end -- setting planLevelAbove (3)
			-- an unaccepted quest needs a known level, and a useful one unless grey quests are asked for
			if not logged and (not known or (lv < grey and not withGrey)) then return end
		end
		local ahead = stagesAhead(id, ctx)
		if #ahead == 0 then return end
		-- how far its first stage is: the nearest known spot
		local first, d
		for _, s in ipairs(ahead) do
			local t = QL.QuestStageTarget(id, s)
			if t and t.points and #t.points > 0 then
				local pts = worldOf(t.points, inst)
				if #pts > 0 then first, d = s, select(2, nearestOf(pts, here)) end
				break
			end
			-- a quest not taken yet starts at its giver: without a known giver it is not suggested
			if not logged then break end
		end
		if d and d <= radius then
			-- (only quests not taken yet: one in your log stays in the plan, with a warning; the user's
			-- call, 2026-12-05)
			if not logged and not include[id] and not only and QL.MobTooHigh then
				local high, mob = QL.MobTooHigh(id, ctx)
				if high then
					tooHard[#tooHard + 1] = { id = id, d = d, logged = logged, why = "mobs", mob = mob }
					return
				end
			end
			-- opts._far (the pass below asking again): this quest's walk from the stop before was longer
			-- than the radius, so it is left out and offered apart
			if opts._far and opts._far[id] then
				tooHard[#tooHard + 1] = { id = id, d = d, logged = logged, why = "far", far = opts._far[id] }
				return
			end
			candidates[#candidates + 1] = { id = id, d = d * (logged and 1 or AVAILABLE_COST), real = d, logged = logged, ahead = ahead }
		end
	end
	for id in pairs(ctx.log or {}) do
		local st = QL.NodeStatus(id, ctx)
		if (st == "active" or st == "ready") and (not QL.QuestExists or QL.QuestExists(id)) then consider(id, true) end
	end
	if only then
		-- chosen by hand: just these (the ones not taken yet start at their giver)
		for id in pairs(only) do
			if not (ctx.log and ctx.log[id]) then consider(id, false) end
		end
	elseif takeAvailable and QL.ZoneQuestList then
		local area = opts.area or QL.PlayerZone()
		if area then
			for _, q in ipairs(QL.ZoneQuestList(area, ctx, { noChains = false })) do
				if q.status == "available" then consider(q.id, false) end
			end
		end
	end
	table.sort(candidates, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
	-- the filter (quests not in your log only), the ones asked for, then the nearest up to the limit
	local function passes(c)
		if c.logged or not filter then return true end
		if filter == "class" then return classSet[c.id] == true end
		return (QL.ChainSummary and QL.ChainSummary(c.id, ctx)) ~= nil
	end
	local chosen, spare = {}, {}
	for _, c in ipairs(candidates) do if include[c.id] then chosen[#chosen + 1] = c end end
	local free = 0
	for _, c in ipairs(candidates) do
		if not include[c.id] then
			if not passes(c) then
				spare[#spare + 1] = { id = c.id, d = c.real, logged = c.logged, why = "filter" }
			elseif free < limit then
				free = free + 1
				chosen[#chosen + 1] = c
			else
				spare[#spare + 1] = { id = c.id, d = c.real, logged = c.logged, why = "limit" }
			end
		end
	end
	for _, s in ipairs(tooHard) do spare[#spare + 1] = s end
	table.sort(spare, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
	plan.spare = {}
	for i = 1, math.min(8, #spare) do plan.spare[i] = spare[i] end
	if #chosen == 0 then plan.reason = "no quests"; return plan end

	-- the stages to visit, with their spots
	local pending = {} -- { id, stage, pts, label, prev = stage that must come first }
	for i = 1, #chosen do
		local c = chosen[i]
		plan.info[c.id] = reasonsFor(c.id, ctx, classSet)
		-- a quest in your log whose creatures are far above you: planned all the same, said so
		if (c.logged or only) and QL.MobTooHigh then
			local ok, high, mob = pcall(QL.MobTooHigh, c.id, ctx)
			if ok and high then plan.info[c.id].mobHigh = mob end
		end
		local prev, blocked
		for _, s in ipairs(c.ahead) do
			local t = QL.QuestStageTarget(c.id, s)
			local pts = (t and t.points) and worldOf(t.points, inst) or {}
			if blocked then
				-- comes after a stage we cannot place: not ordered either
				plan.unplaced[#plan.unplaced + 1] = { id = c.id, stage = s, why = "after" }
			elseif t and #pts > 0 then
				pending[#pending + 1] = { id = c.id, stage = s, pts = pts, label = t.label, prev = prev }
				prev = s
			elseif s ~= "objective" or t or QL.HasOpenObjectives(c.id) then
				-- no spot we can measure here: listed apart, never guessed. An objective stage whose
				-- work has no known place counts too: the hand-in after it must not be planned as if
				-- the quest were done
				plan.unplaced[#plan.unplaced + 1] = { id = c.id, stage = s,
					why = (t and t.points and #t.points > 0) and "elsewhere" or "unknown" }
				blocked = true
			end
			-- (an objective stage of a quest with no tasks at all is skipped: nothing to do before the hand-in)
		end
	end

	-- nearest first, a stage only once the one before it is planned; same-place stages join the stop
	local done = {} -- "id:stage" planned
	local function ready(p) return not p.prev or done[p.id .. ":" .. p.prev] end
	local cur = here
	-- (a turn-in's way counts longer while other work is near: QL.RouteStopCost; the stop keeps its real
	-- distance)
	local chainCache = {}
	local levelCache = {}
	local function levelW(p)
		if levelCache[p.id] == nil then levelCache[p.id] = QL.LevelWait(p.id, p.stage, ctx) end
		return levelCache[p.id]
	end
	local function cost(p, d)
		if p.stage ~= "turnin" then
			-- a quest well above you waits while a stage of an easier quest (not a turn-in) is left
			local w = levelW(p)
			if w <= 1 then return d end
			for _, q in ipairs(pending) do
				if not q.taken and q.id ~= p.id and q.stage ~= "turnin" and levelW(q) <= 1 then return d * w end
			end
			return d
		end
		-- a turn-in waits only while other work (a stage that is not a turn-in) is left in the plan
		local work = false
		for _, q in ipairs(pending) do if not q.taken and q.stage ~= "turnin" then work = true; break end end
		if not work then return d end
		local key = p.id
		if chainCache[key] == nil then chainCache[key] = QL.RouteStopCost(p.id, "turnin", 1, ctx) end
		return d * chainCache[key]
	end
	while true do
		local best, bestPt, bestD, bestI, bestC
		for i, p in ipairs(pending) do
			if not p.taken and ready(p) then
				local pt, d = nearestOf(p.pts, cur)
				local c = pt and cost(p, d)
				if pt and (not bestC or c < bestC) then best, bestPt, bestD, bestI, bestC = p, pt, d, i, c end
			end
		end
		if not best then break end
		local stop = { steps = {}, point = bestPt.src, dist = bestD, world = { x = bestPt.x, y = bestPt.y } }
		local function take(p)
			p.taken = true
			done[p.id .. ":" .. p.stage] = true
			stop.steps[#stop.steps + 1] = { id = p.id, stage = p.stage, label = p.label }
		end
		take(best)
		-- everything else that happens here (repeat: a pickup here can make its objective ready here too)
		local grew = true
		while grew do
			grew = false
			for _, p in ipairs(pending) do
				if not p.taken and ready(p) then
					local _, d = nearestOf(p.pts, bestPt)
					local r = (p.stage == "objective" and best.stage == "objective") and MERGE_AREA or MERGE
					if d and d <= r then take(p); grew = true end
				end
			end
		end
		plan.stops[#plan.stops + 1] = stop
		plan.total = plan.total + bestD
		cur = bestPt
	end
	-- the shortest order of the stops, stages still in order (opts.best == false keeps nearest first)
	if opts.best ~= false and #plan.stops > 1 then
		local function weightOf(stop)
			local w
			for _, st in ipairs(stop.steps) do
				local c
				if st.stage ~= "turnin" then
					c = levelW({ id = st.id, stage = st.stage })
					if c <= 1 then return 1 end
				else
					c = cost({ id = st.id, stage = "turnin" }, 1)
				end
				w = w and math.min(w, c) or c
			end
			return w or 1
		end
		local ordered = QL.OrderPlanStops(plan.stops, here, weightOf)
		if ordered ~= plan.stops then
			plan.stops = ordered
			plan.total = 0
			local prev = here
			for _, stop in ipairs(plan.stops) do
				stop.dist = math.sqrt((stop.world.x - prev.x) ^ 2 + (stop.world.y - prev.y) ^ 2)
				plan.total = plan.total + stop.dist
				prev = stop.world
			end
		end
	end
	-- opts.limitStages (the Plan page): every stop must lie within the radius of you or of a stop before it
	-- (the way back to a place already visited is no new distance), so a quest cannot drag the plan
	-- thousands of yards off. A stop beyond that stays when a flight, boat, zeppelin, the tram or the
	-- hearthstone covers the way from the stop before it (QL.TripBetween: only what this character really
	-- has; the stop is marked `travel`) or when it holds nothing but quests of your log or ones you added
	-- with "+" (yours already). Otherwise the quests not taken yet at that stop are left out (offered apart
	-- as "too far") and the plan is made again without them.
	if opts.limitStages and not only and #plan.stops > 0 then
		local visited = { here }
		local prev, prevPoint = here, nil
		for _, stop in ipairs(plan.stops) do
			local reach
			for _, v in ipairs(visited) do
				local d = legLength(v, stop.world)
				if not reach or d < reach then reach = d end
			end
			if reach > radius then
				local drop, any = {}, false
				for _, st in ipairs(stop.steps) do
					if not (ctx.log and ctx.log[st.id]) and not include[st.id] then drop[st.id] = reach; any = true end
				end
				local by = QL.TripBetween and QL.TripBetween(
					{ inst = inst, x = prev.x, y = prev.y, point = prevPoint },
					{ inst = inst, x = stop.world.x, y = stop.world.y, point = stop.point }, ctx)
				if by then
					stop.travel = true
				elseif any and (opts._passes or 0) < 12 then
					local again = {}
					for k, v in pairs(opts) do again[k] = v end
					again._far = {}
					for k, v in pairs(opts._far or {}) do again._far[k] = v end
					for k, v in pairs(drop) do again._far[k] = v end
					again._passes = (opts._passes or 0) + 1
					return QL.BuildGuidePlan(ctx, again)
				end
			end
			visited[#visited + 1] = stop.world
			prev, prevPoint = stop.world, stop.point
		end
	end
	-- quests in the order they first appear
	local listed = {}
	for _, stop in ipairs(plan.stops) do
		for _, s in ipairs(stop.steps) do
			if not listed[s.id] then listed[s.id] = true; plan.quests[#plan.quests + 1] = s.id end
		end
	end
	for _, u in ipairs(plan.unplaced) do
		if not listed[u.id] then listed[u.id] = true; plan.quests[#plan.quests + 1] = u.id end
	end
	return plan
end

-- The steps of a plan in order, as Route.lua follows them: { {id, stage, stop = n}, ... }.
function QL.GuidePlanSteps(plan)
	local out = {}
	for n, stop in ipairs(plan.stops or {}) do
		for _, s in ipairs(stop.steps) do out[#out + 1] = { id = s.id, stage = s.stage, stop = n } end
	end
	return out
end

-- Straight-line legs again after the stops were reordered or removed.
function QL.GuidePlanDistances(plan)
	local map, px, py = QL.PlayerPosition()
	local cur
	if map and px then
		local _, x, y = QL.WorldPoint(map, px, py)
		if x then cur = { x = x, y = y } end
	end
	plan.total = 0
	for _, stop in ipairs(plan.stops) do
		if cur and stop.world then
			stop.dist = math.sqrt((stop.world.x - cur.x) ^ 2 + (stop.world.y - cur.y) ^ 2)
			plan.total = plan.total + stop.dist
		else
			stop.dist = nil
		end
		cur = stop.world or cur
	end
	return plan
end

-- May stop i move to position j? Not before a stop holding an earlier stage of one of its quests,
-- not after one holding a later stage.
function QL.GuidePlanCanMove(plan, i, j)
	local stops = plan.stops
	if not stops[i] or not stops[j] or i == j then return false end
	local lo, hi = math.min(i, j), math.max(i, j)
	for _, s in ipairs(stops[i].steps) do
		for k = lo, hi do
			if k ~= i then
				for _, o in ipairs(stops[k].steps) do
					if o.id == s.id then
						if j < i and ORDER[o.stage] < ORDER[s.stage] then return false end
						if j > i and ORDER[o.stage] > ORDER[s.stage] then return false end
					end
				end
			end
		end
	end
	return true
end

function QL.GuidePlanMove(plan, i, j)
	if not QL.GuidePlanCanMove(plan, i, j) then return false end
	local stop = table.remove(plan.stops, i)
	table.insert(plan.stops, j, stop)
	QL.GuidePlanDistances(plan)
	return true
end

-- Take a quest out of the plan (every stage of it). The quest stays in your log.
function QL.GuidePlanRemove(plan, id)
	local kept = {}
	for _, stop in ipairs(plan.stops) do
		local steps = {}
		for _, s in ipairs(stop.steps) do if s.id ~= id then steps[#steps + 1] = s end end
		if #steps > 0 then stop.steps = steps; kept[#kept + 1] = stop end
	end
	plan.stops = kept
	local un = {}
	for _, u in ipairs(plan.unplaced) do if u.id ~= id then un[#un + 1] = u end end
	plan.unplaced = un
	local qs = {}
	for _, q in ipairs(plan.quests) do if q ~= id then qs[#qs + 1] = q end end
	plan.quests = qs
	plan.info[id] = nil
	QL.GuidePlanDistances(plan)
	return true
end
