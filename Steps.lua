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
	local step
	for _, s in ipairs(stop.steps) do if not s.done then step = s; break end end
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
	local point
	if t and t.points and #t.points > 0 then
		local loc = QL.Locate and QL.Locate(t)
		point = loc and loc.point or t.points[1]
	end
	local zone = point and point.map and QL.MapName and QL.MapName(point.map) or nil
	if person == "" then person = nil end
	return person, zone, point, point ~= nil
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
		stop.person, stop.zone, stop.point, stop.known = placeOf(stop)
	end
	-- the current stop = the first with work left; none left = the last one (0 when there are none)
	local current = #stops
	for i, stop in ipairs(stops) do if not stop.done then current = i; break end end
	local model = { stops = stops, current = current, index = current, total = #stops, stop = stops[current], idle = idle, empty = #stops == 0 }
	model.title = idle and L("No guide running") or (QL.RouteName and QL.RouteName() or L("Route"))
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
	-- what comes after the current stop (thenAll = every one, thenList = the first few), and the steps
	-- with no known place
	model.thenAll, model.thenList, model.more = {}, {}, 0
	for i = current + 1, #stops do
		local stop = stops[i]
		if not stop.done then
			local item = { index = i, person = stop.person, zone = stop.zone, text = stop.steps[1].text, known = stop.known }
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
		model.progress = { done = doneSteps, total = totalSteps, fraction = totalSteps > 0 and (doneSteps / totalSteps) or 0 }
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
				local fmt = (f.unknown or 0) > 0 and L("By stop %d: ~Lv %s (estimate, some XP unknown)") or L("By stop %d: ~Lv %s (estimate)")
				model.pace = fmt:format(#stops, lv)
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
	if not idle then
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

local function textRow(parent, size, color, bold)
	return QL.Theme.Text(parent, size, color, nil, bold)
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
	b.label = textRow(b, size, C.muted, true)
	b.label:SetPoint("CENTER")
	b.color = C.muted
	function b:SetColor(c) self.color = c; self.label:SetTextColor(c[1], c[2], c[3], 1) end
	function b:SetLabel(text)
		self.label:SetText(text)
		local w = QL.Theme.TextWidth(self.label)
		self:SetSize(math.max(18, (w > 0 and w or #text * 7) + 8), size + 10)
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
	addTip(tab, function() return lastModel and not lastModel.idle and L("My routes") or nil end)
	frame.tab = tab
	frame.title = textRow(tab, 12, C.text, true)
	frame.title:SetPoint("LEFT", 10, 1)
	frame.title:SetJustifyH("LEFT")
	if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
	frame.band = textRow(tab, 11, C.muted)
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
		local step
		for _, s in ipairs(stop and stop.steps or {}) do if not s.done then step = s; break end end
		if step and QL.PostponeCurrent then QL.PostponeCurrent(step.id) end
	end, L("Do this stop later: it goes to the end of the route"))
	frame.skip:SetPoint("RIGHT", frame.map, "LEFT", -6, 0)
	frame.sep1 = hline(frame)

	-- the stop: an accent bar, a talk or work sign, the person (a click shows the stop on the map)
	local head = CreateFrame("Button", nil, frame)
	head.bg = T.Fill(head, { C.accent[1], C.accent[2], C.accent[3], 0.07 }, "BACKGROUND")
	head.bar = head:CreateTexture(nil, "ARTWORK")
	head.bar:SetTexture(T.WHITE)
	head.bar:SetPoint("TOPLEFT"); head.bar:SetPoint("BOTTOMLEFT")
	head.bar:SetWidth(3)
	tint(head.bar, C.accent)
	head.icon = head:CreateTexture(nil, "ARTWORK")
	head.icon:SetSize(18, 18)
	head.icon:SetPoint("TOPLEFT", 14, -9)
	head:SetScript("OnClick", function()
		local stop = shownStop()
		if stop and stop.point and QL.ShowSpotOnWorldMap then QL.ShowSpotOnWorldMap(stop.point) end
	end)
	addTip(head, function() local s = shownStop(); return s and s.point and L("Show this stop on the map") or nil end)
	frame.head = head
	local link = T.STATUS.active
	frame.person = textRow(head, 15, { link[1], link[2], link[3], 1 }, true)
	frame.person:SetJustifyH("LEFT")
	frame.person:SetPoint("TOPLEFT", 40, -7)
	frame.zone = textRow(head, 11, C.muted)
	frame.zone:SetJustifyH("LEFT")

	frame.steps, frame.lines, frame.thens, frame.todos, frame.nears, frame.outs = {}, {}, {}, {}, {}, {}
	-- the finished work of the stop, folded on one row
	frame.doneRow = foldRow(frame, "step_check", T.STATUS.done, function()
		QL.Set("stepsDoneOpen", not QL.DB().stepsDoneOpen); QL.RefreshSteps()
	end)
	-- a note when the route leaves the zone
	-- (a row of its own, like every list row: texts made straight on the window did not show in game)
	frame.notes = {}
	-- the quests of your log the route does not take
	frame.outRow = foldRow(frame, "step_cross", C.muted, function()
		QL.Set("stepsOutsideOpen", not QL.DB().stepsOutsideOpen); QL.RefreshSteps()
	end)
	-- off the route (the arrow was turned elsewhere by hand): one click goes back
	-- with no route: the way to start one
	frame.start = toolButton(frame, L("Start a guide"), 130, function() if QL.OpenPlan then QL.OpenPlan() end end, L("Open My adventure to plan a guide and start it"), true)
	frame.back = toolButton(frame, L("Back to route"), 120, function() if QL.ResumeRoute then QL.ResumeRoute() end; QL.RefreshSteps() end, L("The route waits: the arrow goes to its next stop again"), true)
	frame.nearHead = textRow(frame, 10, C.accent, true)
	-- the next stop, then the rest
	frame.nexts = {}
	frame.thenHead = textRow(frame, 10, C.dim, true)
	frame.todoHead = textRow(frame, 10, C.dim, true)
	-- "Show all (n)" / "Show fewer" under the THEN list
	frame.expand = toolButton(frame, "", 130, function() QL.Set("stepsThenOpen", not QL.DB().stepsThenOpen); QL.RefreshSteps() end, nil)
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
	grip:SetScript("OnMouseDown", function(self)
		if GetCursorPosition then self.startX = GetCursorPosition(); self.startW = curW(); self.sizing = true end
	end)
	grip:SetScript("OnMouseUp", function(self) self.sizing = nil end)
	grip:SetScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_TOP")
		tip:AddLine(L("Drag to change the width"), 1, 1, 1)
		tip:Show()
	end)
	grip:SetScript("OnLeave", function() QL.Tip():Hide() end)
	frame.grip = grip
	frame:SetScript("OnUpdate", function(self)
		if not (grip.sizing and GetCursorPosition) then return end
		local x = GetCursorPosition()
		local scale = self.GetEffectiveScale and self:GetEffectiveScale() or 1
		local w = math.max(W_MIN, math.min(W_MAX, (grip.startW or 340) + (x - (grip.startX or x)) / (scale > 0 and scale or 1)))
		if math.abs(w - curW()) >= 1 then
			QL.DB().stepsWidth = w
			QL.RefreshSteps()
		end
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
	minH = minH or 14
	if type(h) ~= "number" or h < minH then h = minH end
	return h
end

local function linePool(pool, i, size, color)
	local row = pool[i]
	if not row then
		row = CreateFrame("Button", nil, frame)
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
		row:SetScript("OnClick", function(self)
			if self.action then self.action() elseif self.questId then QL.Open(self.questId) end
		end)
		pool[i] = row
	end
	return row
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
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 14 + indent, y)
	row:SetWidth(ROW_W - indent)
	row.text:SetText(text)
	row.text:SetTextColor(color[1], color[2], color[3], alpha or 1)
	-- a counted objective keeps room for its number on the right and gets a bar under the text
	local room = count and (count.text and 84 or 52) or 0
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

-- a step of the stop: its sign (! to pick up, ? to hand in, a ring for work, a tick when done), the
-- verb and the quest's name, and on the right the box to tick it by hand (not on work the game has
-- already counted as done)
local function stepRow(i)
	local row = frame.steps[i]
	if row then return row end
	local T, C = QL.Theme, QL.Theme.HUD
	row = CreateFrame("Button", nil, frame)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(14, 14)
	row.icon:SetPoint("TOPLEFT", 0, -1)
	row.text = textRow(row, 13, C.text, true)
	row.text:SetPoint("TOPLEFT", 22, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	local box = CreateFrame("Button", nil, row)
	box:SetSize(15, 15)
	box:SetPoint("TOPRIGHT", -2, -1)
	box.face = T.RoundCard(box, { 0, 0, 0, 0 }, C.muted, 3)
	box.check = box:CreateTexture(nil, "OVERLAY")
	box.check:SetTexture(MEDIA .. "step_check")
	box.check:SetSize(12, 12)
	box.check:SetPoint("CENTER")
	tint(box.check, T.STATUS.done)
	box:SetScript("OnClick", function(self)
		local s = self.step
		if s then QL.StepsTick(s.id, s.stage, not s.ticked) end
	end)
	addTip(box, function(self)
		return self.step and (self.step.ticked and L("Done by hand: click to undo") or L("Mark as done by hand (the route lets it go)")) or nil
	end)
	row.box = box
	row:SetScript("OnClick", function(self) if self.questId then QL.Open(self.questId) end end)
	frame.steps[i] = row
	return row
end

local function putStep(row, y, s)
	local T, C = QL.Theme, QL.Theme.HUD
	row.questId = s.id
	row.box.step = s
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 14, y)
	row:SetWidth(ROW_W)
	local verbC = s.done and C.muted or C.text
	local titleC = s.done and C.muted or T.STATUS.ready
	row.text:SetText(hex(verbC) .. L(VERB[s.stage] or "Do") .. ":|r " .. hex(titleC) .. "\226\128\156" .. QL.QuestTitle(s.id) .. "\226\128\157|r")
	local h = fit(row.text, ROW_W - 22 - 24, 16)
	if s.done and not s.ticked then
		row.icon:SetTexture(MEDIA .. "step_check"); tint(row.icon, T.STATUS.done)
	elseif s.stage == "pickup" then
		row.icon:SetTexture(MEDIA .. "mark_excl"); tint(row.icon, T.STATUS.ready)
	elseif s.stage == "turnin" then
		row.icon:SetTexture(MEDIA .. "mark_query"); tint(row.icon, T.STATUS.ready)
	else
		row.icon:SetTexture(MEDIA .. "ring"); tint(row.icon, C.accent)
	end
	-- the box: open work and work ticked by hand; work the game counted as done has none
	row.box:SetShown(not (s.done and not s.ticked))
	row.box.check:SetShown(s.ticked == true)
	row:SetHeight(h + 2)
	row:Show()
	return y - (h + 8)
end

-- the parts under the header, hidden together while the window is folded
local BODY = { "prev", "counter", "next", "more", "search", "map", "skip", "head", "person", "zone", "grip", "sep1" }
local function showBody(shown)
	for _, key in ipairs(BODY) do frame[key]:SetShown(shown) end
	if not shown then
		frame.back:Hide(); frame.start:Hide(); frame.nearHead:Hide(); frame.doneRow:Hide(); frame.outRow:Hide()
		frame.thenHead:Hide(); frame.expand:Hide(); frame.todoHead:Hide(); frame.pace:Hide(); frame.paceIcon:Hide(); frame.sep2:Hide()
		for _, pool in ipairs({ frame.steps, frame.lines, frame.thens, frame.todos, frame.nears, frame.outs, frame.notes, frame.nexts }) do hidePool(pool, 1) end
	end
end

local function placeLine(t, y)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", 12, y)
	t:SetPoint("TOPRIGHT", -12, y)
	t:Show()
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
	frame.title:SetText(model.title)
	-- its full width (not the width it was given last time: that only ever shrank it)
	local natural = QL.Theme.TextWidth(frame.title)
	local room = math.max(60, tabW - 10 - closeW - (bandW > 0 and bandW + 6 or 0) - 6)
	frame.title:SetWidth(natural > 0 and math.min(natural + 2, room) or room)
	frame.band:ClearAllPoints()
	frame.band:SetPoint("LEFT", frame.title, "RIGHT", 6, 0)
	showBody(not minimized)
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
	frame.prev:SetUsable(shownIndex > 1)
	frame.next:SetUsable(shownIndex < model.total)
	frame.map:SetUsable(stop ~= nil and stop.point ~= nil)
	-- no route: no stops to browse and nothing to skip; the way to start a guide stands there instead
	for _, key in ipairs({ "prev", "counter", "next", "skip" }) do frame[key]:SetShown(not model.idle) end
	frame.start:ClearAllPoints()
	frame.start:SetPoint("TOPLEFT", 12, navY)
	frame.start:SetShown(model.idle == true)
	local y = navY - 34
	placeLine(frame.sep1, y)
	y = y - 8
	-- off the route: the way back, first thing under the tools
	frame.back:SetShown(model.off == true)
	if model.off then
		frame.back:ClearAllPoints()
		frame.back:SetPoint("TOPLEFT", 14, y)
		y = y - 32
	end
	-- the stop: its person and zone, each in full
	local head = frame.head
	head:ClearAllPoints()
	head:SetPoint("TOPLEFT", 1, y)
	head:SetPoint("TOPRIGHT", -1, y)
	local work = stop and stop.steps[1] and stop.steps[1].stage == "objective" and stop.person == QL.QuestTitle(stop.steps[1].id)
	head.icon:SetTexture(MEDIA .. (work and "obj_slay" or "obj_talk"))
	tint(head.icon, C.muted)
	frame.person:SetText(stop and (stop.person or QL.QuestTitle(stop.steps[1].id)) or L("No quest is open right now"))
	local ph = fit(frame.person, ROW_W - 30, 18)
	frame.zone:ClearAllPoints()
	frame.zone:SetPoint("TOPLEFT", frame.person, "BOTTOMLEFT", 0, -2)
	frame.zone:SetText(stop and (stop.zone or L("place not known")) or L("Take a quest, or start a guide from My adventure."))
	frame.zone:SetTextColor(unpack((stop and stop.zone) and C.muted or C.dim))
	local zh = fit(frame.zone, ROW_W - 30, 14)
	local headH = 7 + ph + 2 + zh + 8
	head:SetHeight(headH)
	head:Show()
	y = y - headH - 10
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
		y = y - 26
	end
	local n, nl = 0, 0
	for _, s in ipairs(stop and stop.steps or {}) do
		if s.done and doneOpen then
			n = n + 1
			y = putStep(stepRow(n), y, s)
		elseif not s.done then
			-- the headline already names this quest and its work is listed: no "Do: <same name>" row
			local asHeadline = s.stage == "objective" and s.objectives and #s.objectives > 0 and stop.person == QL.QuestTitle(s.id)
			if not asHeadline then
				n = n + 1
				y = putStep(stepRow(n), y, s)
			end
			for _, o in ipairs(s.objectives or {}) do
				nl = nl + 1
				local oc = o.done and T.STATUS.done or C.muted
				local count = o.need and { have = o.have or 0, need = o.need, done = o.done } or nil
				y = putRow(linePool(frame.lines, nl, 11, C.muted), y, o.text, oc, o.done and 0.8 or 1, o.done and "disc" or "ring", oc, s.id, asHeadline and 0 or 22, count)
			end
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
	frame.outRow:SetShown(#outs > 0 and current)
	if #outs > 0 and current then
		local open = db.stepsOutsideOpen == true
		frame.outRow:ClearAllPoints()
		frame.outRow:SetPoint("TOPLEFT", 14, y)
		frame.outRow:SetWidth(ROW_W)
		frame.outRow.text:SetText(#outs == 1 and L("1 quest isn't part of your route") or L("%d quests aren't part of your route"):format(#outs))
		frame.outRow.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		frame.outRow:SetOpen(open)
		y = y - 26
		if open then
			for _, item in ipairs(outs) do
				o = o + 1
				local label = (item.level and ("[" .. item.level .. "] ") or "") .. item.text
				y = putRow(linePool(frame.outs, o, 11, C.muted), y, label, C.muted, 1, "ring", C.dim, item.id, 22)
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
		y = y - 16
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
	if nx then
		y = y - 6
		local what = nx.person and nx.person ~= nx.text and (nx.person .. ": " .. nx.text) or nx.text
		local parts = { nx.zone or L("place not known") }
		local eta = nx.secs and QL.TravelText and QL.TravelText(nx.secs)
		if eta then parts[#parts + 1] = L("%s, straight line"):format(eta) end
		local text = L("Next: %s"):format(what or "") .. "\n" .. hex(C.muted) .. table.concat(parts, "  \194\183  ") .. "|r"
		y = putRow(linePool(frame.nexts, 1, 12, C.text), y, text, C.text, 1, "step_chev_r", C.accent, nil)
		y = y - 2
	end
	hidePool(frame.nexts, nx and 2 or 1)
	-- then: the stops after the next one, the first few or all of them (Show all / Show fewer)
	local t = 0
	local open = db.stepsThenOpen == true
	local rest = {}
	for i, item in ipairs(open and model.thenAll or model.thenList) do if i > 1 then rest[#rest + 1] = item end end
	local showThen = #rest > 0 and current
	frame.thenHead:SetShown(showThen)
	if showThen then
		y = y - 6
		frame.thenHead:ClearAllPoints()
		frame.thenHead:SetPoint("TOPLEFT", 14, y)
		frame.thenHead:SetText(L("THEN"))
		y = y - 16
		for _, item in ipairs(rest) do
			t = t + 1
			local who = item.person or item.text
			y = putRow(linePool(frame.thens, t, 11, C.muted), y, who .. (item.zone and ("  ·  " .. item.zone) or ""), C.muted, 1, "ring", C.dim, nil)
		end
	end
	if showThen and model.more > 0 then
		frame.expand:ClearAllPoints()
		frame.expand:SetPoint("TOPLEFT", 14, y)
		frame.expand:SetLabel(open and L("Show fewer") or L("Show all %d"):format(#model.thenAll))
		frame.expand:Show()
		y = y - 28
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
		y = y - 18
		for _, item in ipairs(elsewhere) do
			d = d + 1
			local xp = item.xp and { text = QL.XPText(item.xp), color = C.muted } or nil
			y = putRow(linePool(frame.todos, d, 12, C.text), y, L("Hand in elsewhere: %s"):format(item.text), C.text, 1, "mark_query", T.STATUS.ready, item.id, nil, xp)
		end
		for _, item in ipairs(model.todo) do
			d = d + 1
			y = putRow(linePool(frame.todos, d, 12, C.text), y, item.text .. "  " .. hex(C.dim) .. "· " .. L("place not known") .. "|r", C.text, 1, "ring", T.STATUS.toolow, item.id)
		end
	end
	hidePool(frame.todos, d + 1)
	-- the footer: where the route leaves your level, and how far it is
	y = y - 4
	placeLine(frame.sep2, y)
	y = y - 10
	frame.pace:SetShown(model.pace ~= nil)
	frame.paceIcon:SetShown(model.pace ~= nil)
	if model.pace then
		frame.paceIcon:ClearAllPoints()
		frame.paceIcon:SetPoint("TOPLEFT", 14, y - 1)
		frame.pace:ClearAllPoints()
		frame.pace:SetPoint("TOPLEFT", 36, y)
		frame.pace:SetText(model.pace)
		y = y - (fit(frame.pace, ROW_W - 22, 14) + 8)
	end
	frame.bar:SetShown(model.progress ~= nil)
	frame.percent:SetShown(model.progress ~= nil)
	if model.progress then
		frame.bar:ClearAllPoints()
		frame.bar:SetPoint("TOPLEFT", 14, y - 5)
		frame.bar:SetPoint("TOPRIGHT", -58, y - 5)
		frame.bar:SetValue(model.progress.fraction, T.STATUS.ready)
		frame.percent:ClearAllPoints()
		frame.percent:SetPoint("TOPRIGHT", -14, y)
		frame.percent:SetText(("%d%%"):format(math.floor(model.progress.fraction * 100)))
		y = y - 22
	end
	frame:SetHeight(-y + 10)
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
		m:SetHeight(12 + #entries * 26)
		m:Hide()
		frame.menu = m
	end
	local m = frame.menu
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
QL.On("TEXTS_REWRITTEN", function() if frame and frame:IsShown() and QL.RefreshSteps then pcall(QL.RefreshSteps) end end)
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
	else
		chat("  no model: no route is running, or it has no steps left")
	end
end
QL.Event("PLAYER_LOGIN", function()
	local ok, err = pcall(QL.RefreshSteps)
	if not ok then QL.Debug("steps: " .. tostring(err)) end
end)
