-- The Steps window: the running route as one step at a time (the redesign's first piece, setting newUI).
--   QL.StepModel(ctx)  pure: { title, band, index, total, current, stop, thenList, more, todo, progress, pace }
--   QL.StepsActive()   the window stands in for the quest window (newUI on, a route running)
--   window QuestLineageSteps: the step's person and zone, what to do there (with ticks), what comes
--   then, what has no known place, how far the route is and where it leaves your level.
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
local function stepDone(step, ctx)
	local now = QL.QuestStage(step.id, ctx)
	if now == nil then return true end
	return rank(now) > rank(step.stage)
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
		if QL.DB().newUI ~= true then return nil end
		stops = {}
		local cur = QL.CurrentQuest and QL.CurrentQuest(ctx)
		local stage = cur and QL.QuestStage(cur, ctx)
		if cur and stage then stops[1] = { steps = { { id = cur, stage = stage } } } end
	end
	local doneSteps, totalSteps = 0, 0
	for _, stop in ipairs(stops) do
		stop.done = true
		for _, s in ipairs(stop.steps) do
			s.done = stepDone(s, ctx)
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
	-- where the route leaves your level (an estimate from the quests' XP; unknown XP is said so)
	if not idle and QL.QuestsForecast and QL.GainText and #ids > 0 then
		local f = QL.QuestsForecast(ids, ctx)
		if f and f.gain and f.xp > 0 then
			model.pace = QL.GainText(f.gain) .. (f.unknown > 0 and " +?" or "")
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

local W_MIN, W_MAX = 320, 560
local function curW() return math.max(W_MIN, math.min(W_MAX, tonumber(QL.DB().stepsWidth) or 340)) end
QL.StepsWidth = curW -- the width the window has (setting stepsWidth, 320-560)
local W = 340 -- the width at build; the window follows curW() on every draw
local frame, viewIndex, lastModel

function QL.StepsActive()
	return QL.DB().newUI == true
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
	local T = QL.Theme
	return T.Text(parent, size, color, nil, bold)
end

local function toolButton(parent, label, w, onClick, tipText, primary)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = T.ModernButton(parent, w, 24, primary)
	b:SetLabel(label)
	b:SetScript("OnClick", onClick)
	b:HookScript("OnEnter", function(self)
		if not tipText then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(tipText, 1, 1, 1)
		tip:Show()
	end)
	b:HookScript("OnLeave", function() QL.Tip():Hide() end)
	return b
end

local function openSearch()
	if QL.ToggleWindow and not (QuestLineageFrame and QuestLineageFrame.IsShown and QuestLineageFrame:IsShown()) then QL.ToggleWindow() end
	if QL.ShowPage then QL.ShowPage("search") end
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
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint() end)
	frame.face = T.RoundCard(frame, { QL.Theme.PanelA(0.97) }, C.line, 10)
	local top = frame:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 14, -1); top:SetPoint("TOPRIGHT", -14, -1)
	top:SetHeight(2)
	T.Gradient(top, "HORIZONTAL", C.accent, C.accent2)
	-- header: the route and the level band of its quests
	frame.title = textRow(frame, 12, C.text, true)
	frame.title:SetPoint("TOPLEFT", 14, -12)
	-- minimise: the window folds to the header and the progress bar
	frame.mini = toolButton(frame, "-", 22, function() QL.Set("stepsMinimized", not QL.DB().stepsMinimized); QL.RefreshSteps() end, L("Fold or unfold the window"))
	frame.mini:SetPoint("TOPRIGHT", -10, -8)
	frame.band = textRow(frame, 11, C.muted)
	frame.band:SetPoint("TOPRIGHT", -40, -12)
	frame.band:SetJustifyH("RIGHT")
	frame.title:SetPoint("RIGHT", frame.band, "LEFT", -8, 0)
	frame.title:SetJustifyH("LEFT")
	-- the step counter with arrows, and the tools
	frame.prev = toolButton(frame, "<", 22, function() QL.StepsBrowse(-1) end, L("Previous stop"))
	frame.prev:SetPoint("TOPLEFT", 12, -34)
	frame.counter = T.ModernButton(frame, 56, 24)
	frame.counter:SetPoint("LEFT", frame.prev, "RIGHT", 4, 0)
	frame.counter:SetScript("OnClick", function() QL.StepsBrowse(nil) end)
	frame.next = toolButton(frame, ">", 22, function() QL.StepsBrowse(1) end, L("Next stop"))
	frame.next:SetPoint("LEFT", frame.counter, "RIGHT", 4, 0)
	frame.more = toolButton(frame, "...", 28, function() QL.StepsMenu() end, L("More"))
	frame.more:SetPoint("TOPRIGHT", -12, -34)
	frame.search = toolButton(frame, L("Search"), 54, openSearch, L("Search quests, creatures and items"))
	frame.search:SetPoint("RIGHT", frame.more, "LEFT", -4, 0)
	frame.map = toolButton(frame, L("Map"), 40, function()
		local stop = lastModel and lastModel.stops[viewIndex or lastModel.current]
		if stop and stop.point and QL.ShowSpotOnWorldMap then QL.ShowSpotOnWorldMap(stop.point) end
	end, L("Show this stop on the map"))
	frame.map:SetPoint("RIGHT", frame.search, "LEFT", -4, 0)
	frame.skip = toolButton(frame, L("Skip"), 40, function()
		local stop = lastModel and lastModel.stops[lastModel.current]
		local step
		for _, s in ipairs(stop and stop.steps or {}) do if not s.done then step = s; break end end
		if step and QL.PostponeCurrent then QL.PostponeCurrent(step.id) end
	end, L("Do this stop later: it goes to the end of the route"))
	frame.skip:SetPoint("RIGHT", frame.map, "LEFT", -4, 0)
	-- the step card
	frame.person = textRow(frame, 15, C.text, true)
	frame.person:SetJustifyH("LEFT")
	frame.zone = textRow(frame, 11, C.muted)
	frame.zone:SetJustifyH("LEFT")
	frame.lines, frame.thens, frame.todos, frame.nears = {}, {}, {}, {}
	-- off the route (the arrow was turned elsewhere by hand): one click goes back
	-- with no route: the way to start one
	frame.start = toolButton(frame, L("Start a guide"), 130, function() if QL.OpenPlan then QL.OpenPlan() end end, L("Open My adventure to plan a guide and start it"), true)
	frame.back = toolButton(frame, L("Back to route"), 120, function() if QL.ResumeRoute then QL.ResumeRoute() end; QL.RefreshSteps() end, L("The route waits: the arrow goes to its next stop again"), true)
	frame.nearHead = textRow(frame, 10, C.accent, true)
	frame.thenHead = textRow(frame, 10, C.dim, true)
	frame.todoHead = textRow(frame, 10, C.dim, true)
	-- "Show all (n)" / "Show fewer" under the THEN list
	frame.expand = toolButton(frame, "", 130, function() QL.Set("stepsThenOpen", not QL.DB().stepsThenOpen); QL.RefreshSteps() end, nil)
	frame.pace = textRow(frame, 11, C.muted)
	frame.pace:SetJustifyH("LEFT")
	frame.bar = T.Bar(frame, 4)
	frame.percent = textRow(frame, 11, C.text, true)
	frame.percent:SetJustifyH("RIGHT")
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
		if C_Timer and C_Timer.After then C_Timer.After(0, anchorTopLeft) else anchorTopLeft() end
	end)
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
		row.mark:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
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
	local room = count and 52 or 0
	local h = fit(row.text, ROW_W - indent - 16 - room, 14)
	if count then
		row.count:SetText(("%d/%d"):format(count.have, count.need))
		local cc = count.done and QL.Theme.STATUS.done or QL.Theme.HUD.text
		row.count:SetTextColor(cc[1], cc[2], cc[3], 1)
		row.count:Show()
		row.bar:SetValue(count.need > 0 and (count.have / count.need) or 0, count.done and QL.Theme.STATUS.done or nil)
		row.bar:Show()
		h = h + 4
	else
		row.count:Hide()
		row.bar:Hide()
	end
	row:SetHeight(h + 2)
	row.mark:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\" .. markFile)
	row.mark:SetVertexColor(markColor[1], markColor[2], markColor[3], 1)
	row:Show()
	return y - (h + 6)
end

-- the parts under the header, hidden together while the window is folded
local function showBody(shown)
	for _, key in ipairs({ "prev", "counter", "next", "more", "search", "map", "skip", "person", "zone", "grip" }) do
		frame[key]:SetShown(shown)
	end
	if not shown then
		frame.back:Hide(); frame.start:Hide(); frame.nearHead:Hide()
		frame.thenHead:Hide(); frame.expand:Hide(); frame.todoHead:Hide(); frame.pace:Hide()
		hidePool(frame.lines, 1); hidePool(frame.thens, 1); hidePool(frame.todos, 1); hidePool(frame.nears, 1)
	end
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
		if not ok then QL.Debug("steps build: " .. tostring(err)); return end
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
	local minimized = QL.DB().stepsMinimized == true
	frame.mini:SetLabel(minimized and "+" or "-")
	-- the header: the route's name wraps beside the level band; the counter and tools sit under it
	frame.band:SetText(model.band and (L("Lv %s"):format(model.band)) or "")
	local bandW = (frame.band.GetStringWidth and frame.band:GetStringWidth()) or 40
	frame.title:ClearAllPoints()
	frame.title:SetPoint("TOPLEFT", 14, -12)
	frame.title:SetText(model.title)
	local titleH = fit(frame.title, math.max(80, ROW_W - bandW - 8 - 28), 16)
	local navY = -(12 + titleH + 8)
	showBody(not minimized)
	if minimized then
		-- only the header and how far the route is
		local y = navY - 4
		frame.bar:SetShown(model.progress ~= nil)
		frame.percent:SetShown(model.progress ~= nil)
		if model.progress then
			frame.bar:ClearAllPoints()
			frame.bar:SetPoint("TOPLEFT", 14, y)
			frame.bar:SetPoint("TOPRIGHT", -56, y)
			frame.bar:SetValue(model.progress.fraction)
			frame.percent:ClearAllPoints()
			frame.percent:SetPoint("TOPRIGHT", -14, y + 4)
			frame.percent:SetText(("%d%%"):format(math.floor(model.progress.fraction * 100)))
		else
			y = y + 12
		end
		frame:SetHeight(-y + 16)
		frame:Show()
		return
	end
	frame.prev:ClearAllPoints(); frame.prev:SetPoint("TOPLEFT", 12, navY)
	frame.more:ClearAllPoints(); frame.more:SetPoint("TOPRIGHT", -12, navY)
	frame.counter:SetLabel(("%d / %d"):format(shownIndex, model.total))
	frame.counter:SetActive(shownIndex == model.current)
	frame.prev:SetEnabled(shownIndex > 1)
	frame.next:SetEnabled(shownIndex < model.total)
	frame.map:SetEnabled(stop ~= nil and stop.point ~= nil)
	-- no route: no stops to browse and nothing to skip; the way to start a guide stands there instead
	for _, key in ipairs({ "prev", "counter", "next", "skip" }) do frame[key]:SetShown(not model.idle) end
	frame.start:ClearAllPoints()
	frame.start:SetPoint("TOPLEFT", 12, navY)
	frame.start:SetShown(model.idle == true)

	local y = navY - 22 - 14
	-- off the route: the way back, first thing under the header
	frame.back:SetShown(model.off == true)
	if model.off then
		frame.back:ClearAllPoints()
		frame.back:SetPoint("TOPLEFT", 14, y)
		y = y - 32
	end
	-- the person and zone of the stop, each in full
	frame.person:ClearAllPoints()
	frame.person:SetPoint("TOPLEFT", 14, y)
	frame.person:SetText(stop and (stop.person or QL.QuestTitle(stop.steps[1].id)) or L("No quest is open right now"))
	y = y - (fit(frame.person, ROW_W, 18) + 4)
	frame.zone:ClearAllPoints()
	frame.zone:SetPoint("TOPLEFT", 14, y)
	frame.zone:SetText(stop and (stop.zone or L("place not known")) or L("Take a quest, or start a guide from My adventure."))
	frame.zone:SetTextColor(unpack((stop and stop.zone) and C.muted or C.dim))
	y = y - (fit(frame.zone, ROW_W, 14) + 10)
	-- what to do there, each with its tick, and under an objective step its work with the counters
	local n = 0
	for _, s in ipairs(stop and stop.steps or {}) do
		n = n + 1
		local c = s.done and T.STATUS.done or C.text
		-- the headline already names this quest and its work is listed: no "Do: <same name>" line
		local asHeadline = s.stage == "objective" and s.objectives and #s.objectives > 0 and stop.person == QL.QuestTitle(s.id)
		if asHeadline then n = n - 1 else y = putRow(linePool(frame.lines, n, 12, C.text), y, s.text, c, s.done and 0.8 or 1, s.done and "disc" or "ring", c, s.id) end
		for _, o in ipairs(s.objectives or {}) do
			n = n + 1
			local oc = o.done and T.STATUS.done or C.muted
			local count = o.need and { have = o.have or 0, need = o.need, done = o.done } or nil
			y = putRow(linePool(frame.lines, n, 11, C.muted), y, o.text, oc, o.done and 0.8 or 1, o.done and "disc" or "ring", oc, s.id, asHeadline and 0 or 16, count)
		end
	end
	hidePool(frame.lines, n + 1)
	-- other work close to you: do it while you are here (a click turns the arrow; the route waits)
	local near = 0
	local showNear = #model.nearby > 0 and shownIndex == model.current
	frame.nearHead:SetShown(showNear)
	if showNear then
		y = y - 4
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
	-- then: the first few stops, or all of them (Show all / Show fewer)
	local t = 0
	local showThen = #model.thenList > 0 and shownIndex == model.current
	local open = QL.DB().stepsThenOpen == true
	frame.thenHead:SetShown(showThen)
	if showThen then
		y = y - 6
		frame.thenHead:ClearAllPoints()
		frame.thenHead:SetPoint("TOPLEFT", 14, y)
		frame.thenHead:SetText(L("THEN"))
		y = y - 16
		for _, item in ipairs(open and model.thenAll or model.thenList) do
			t = t + 1
			local who = item.person or item.text
			y = putRow(linePool(frame.thens, t, 11, C.muted), y, who .. (item.zone and ("  ·  " .. item.zone) or ""), C.muted, 1, "ring", C.dim, nil)
		end
		if model.more > 0 then
			frame.expand:ClearAllPoints()
			frame.expand:SetPoint("TOPLEFT", 14, y)
			frame.expand:SetLabel(open and L("Show fewer") or L("Show all %d"):format(#model.thenAll))
			frame.expand:Show()
			y = y - 28
		else
			frame.expand:Hide()
		end
	else
		frame.expand:Hide()
	end
	hidePool(frame.thens, t + 1)
	-- steps with no known place: said so, never guessed
	local d = 0
	frame.todoHead:SetShown(#model.todo > 0)
	if #model.todo > 0 then
		y = y - 8
		frame.todoHead:ClearAllPoints()
		frame.todoHead:SetPoint("TOPLEFT", 14, y)
		frame.todoHead:SetText(L("STILL TO DO, PLACE UNKNOWN"))
		y = y - 16
		for _, item in ipairs(model.todo) do
			d = d + 1
			y = putRow(linePool(frame.todos, d, 11, C.muted), y, item.text, C.muted, 1, "ring", T.STATUS.toolow, item.id)
		end
	end
	hidePool(frame.todos, d + 1)
	-- the footer: where the route leaves you, and how far it is
	y = y - 8
	frame.pace:ClearAllPoints()
	frame.pace:SetPoint("TOPLEFT", 14, y)
	frame.pace:SetText(model.pace or "")
	frame.pace:SetShown(model.pace ~= nil)
	if model.pace then y = y - (fit(frame.pace, ROW_W, 14) + 6) end
	frame.bar:SetShown(model.progress ~= nil)
	frame.percent:SetShown(model.progress ~= nil)
	if model.progress then
		frame.bar:ClearAllPoints()
		frame.bar:SetPoint("TOPLEFT", 14, y - 4)
		frame.bar:SetPoint("TOPRIGHT", -56, y - 4)
		frame.bar:SetValue(model.progress.fraction)
		frame.percent:ClearAllPoints()
		frame.percent:SetPoint("TOPRIGHT", -14, y)
		frame.percent:SetText(("%d%%"):format(math.floor(model.progress.fraction * 100)))
		y = y - 22
	end
	frame:SetHeight(-y + 8)
	frame:Show()
end

-- ‹ ›: browse the stops (nil = back to the current one); a state change sets the view back
function QL.StepsBrowse(delta)
	if not lastModel then return end
	if delta == nil then viewIndex = nil
	else viewIndex = math.max(1, math.min(lastModel.total, (viewIndex or lastModel.current) + delta)) end
	QL.RefreshSteps()
end

-- the ... menu: stop the guide, My routes, Settings, the classic interface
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
			{ L("Stop the guide"), function() if QL.StopRoute then QL.StopRoute() end end },
			{ L("My routes"), function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end },
			{ L("Settings"), function() if QL.OpenOptions then QL.OpenOptions() end end },
			{ L("Classic interface"), function() QL.Set("newUI", false) end },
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
	-- while the Steps window stands in, the quest window steps aside (and comes back with the route's end)
	if QL.RefreshCurrent then pcall(QL.RefreshCurrent) end
end
QL.On("STATE_CHANGED", onChange)
QL.On("ROUTE_CHANGED", onChange)
QL.On("ARROW_CHANGED", function() if QL.RefreshSteps then QL.RefreshSteps() end end)
QL.On("SETTING_CHANGED", function(key, value)
	if key ~= "newUI" then return end
	onChange()
	-- the main window is made once: its new rail and Home page come with the next /reload
	QL.Print(L("The steps window changes at once; the main window changes after /reload."), "info")
end)

-- /ql steps: why the window is or is not there
function QL.StepsDebug()
	local chat = QL.Chat or print
	chat(("QuestLineage: Steps.lua loaded: yes · newUI: %s · route running: %s · window active: %s · window built: %s · shown: %s"):format(
		tostring(QL.DB().newUI == true), tostring(QL.RouteActive and QL.RouteActive() == true), tostring(QL.StepsActive()),
		tostring(frame ~= nil), tostring(frame ~= nil and frame:IsShown() == true)))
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
