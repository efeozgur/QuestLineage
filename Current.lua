-- The current quest and what other parts share about it: the objective rows of a logged quest, which
-- quest is current, the log in order, how far a quest is, the "do now" steps behind Postpone, the
-- game's own quest tracker (hidden on request), the forecast card and the My routes window.
-- (The old quest window that lived here was removed in 0.2.7: the steps window, Steps.lua, stands in.)
--
-- Which quest is current: the arrow's (or the quest an arrow place belongs to), else the last quest
-- that made progress or was taken.
--
-- The game's own quest tracker can be hidden (setting hideGameTracker): whichever of
-- ObjectiveTrackerFrame / QuestWatchFrame / WatchFrame exists, hidden again when the game shows it,
-- never touched in combat (applied when combat ends).
--
--   QL.ObjectiveRows(id, ctx) -> { {text, have, need, done, task}, ... }   (pure-ish, tested)
--   QL.CurrentQuest(ctx) -> questId | nil

local _, QL = ...

local lastProgress
local snapshot = {}

local function L(s) return QL.L(s) end

-- Objectives -------------------------------------------------------------------------------------------

local function lower(s) return type(s) == "string" and s:lower() or "" end

-- The live objectives of a logged quest, each matched to the database task it is about (by name
-- in the objective's text, else by order), or the database tasks of a quest not yet taken.
-- Kept per context table, so plates, areas, the window and the nearby hints share one reading of the
-- client per quest; dropped on every STATE_CHANGED (QL.FireStateChanged): a counter can move without a
-- new context (a kill inside State.lua's quiet moment after a scan). Callers never change the rows.
local rowCache = setmetatable({}, { __mode = "k" })
function QL.ClearObjectiveRows() rowCache = setmetatable({}, { __mode = "k" }) end
local buildRows
function QL.ObjectiveRows(id, ctx)
	ctx = ctx or (QL.Context and QL.Context())
	if type(ctx) ~= "table" or id == nil then return buildRows(id) end
	local byId = rowCache[ctx]
	if not byId then byId = {}; rowCache[ctx] = byId end
	local rows = byId[id]
	if not rows then rows = buildRows(id); byId[id] = rows end
	return rows
end

function buildRows(id)
	local tasks = QL.QuestTasks(id)
	local live = QL.LiveObjectives(id)
	local rows = {}
	if live then
		local used = {}
		for i, o in ipairs(live) do
			local task
			local text = lower(o.text)
			for j, t in ipairs(tasks) do
				if not used[j] and ((t.name and text:find(lower(t.name), 1, true)) or (t.text and text:find(lower(t.text), 1, true))) then
					task = t; used[j] = true; break
				end
			end
			if not task and tasks[i] and not used[i] then task = tasks[i]; used[i] = true end
			-- the client sometimes gives an objective without text: name it from the database task
			local shown = type(o.text) == "string" and o.text:gsub("^%s+", ""):gsub("%s+$", "") or ""
			if shown == "" or shown:match("^[%d%s/:]*$") then
				local named = task and (task.text or task.name)
				shown = named or (QL.L("Objective") .. " " .. i)
			end
			if o.need and o.need > 1 and not shown:find("%d+%s*/%s*%d+") then
				shown = ("%s: %d/%d"):format(shown, o.have or 0, o.need)
			end
			rows[#rows + 1] = { text = shown, have = o.have, need = o.need, done = o.done, task = task }
		end
	else
		for _, t in ipairs(tasks) do
			rows[#rows + 1] = { text = t.text or t.name or "?", task = t }
		end
	end
	return rows
end

-- Which quest is current ----------------------------------------------------------------------------

function QL.CurrentQuest(ctx)
	ctx = ctx or QL.Context()
	local q = QL.ArrowQuest and QL.ArrowQuest()
	if q and QL.NodeStatus(q, ctx) ~= "done" then return q end
	local t = QL.ArrowTarget and QL.ArrowTarget()
	if t and t.questId and QL.NodeStatus(t.questId, ctx) ~= "done" then return t.questId end
	if lastProgress and ctx.log[lastProgress] then return lastProgress end
	return nil
end

-- Remember the last quest whose counters went up (and which rows did, to flash them).
local function watchProgress()
	local ctx = QL.Context()
	local flashes = {}
	for id in pairs(ctx.log) do
		local live = QL.LiveObjectives(id) or {}
		local before = snapshot[id]
		local now = {}
		for i, o in ipairs(live) do
			now[i] = o.have or 0
			if before and before[i] and now[i] > before[i] then
				lastProgress = id
				flashes[#flashes + 1] = { id, i }
			end
		end
		snapshot[id] = now
	end
	return flashes
end

-- The log ---------------------------------------------------------------------------------------------

-- The other quests in the log, ready ones first, then by level.
function QL.LogQuests(ctx, exceptId)
	local out = {}
	for id in pairs(ctx.log) do
		if id ~= exceptId and QL.QuestExists(id) then out[#out + 1] = id end
	end
	table.sort(out, function(a, b)
		local ra, rb = ctx.complete[a] and 1 or 0, ctx.complete[b] and 1 or 0
		if ra ~= rb then return ra > rb end
		local la, lb = QL.QuestLevel(a) or 0, QL.QuestLevel(b) or 0
		if la ~= lb then return la < lb end
		return a < b
	end)
	return out
end


-- "Do now" guide: which other logged quests can be done at the same place as the current one, and
-- what comes after it. Distances are straight-line world yards between known quest spots (pickup,
-- objective or turn-in, as QL.QuestTarget gives them); nothing here claims a walkable path.
local TOGETHER_YD = 150
local guideCache = setmetatable({}, { __mode = "k" })

local function worldPoints(target, limit)
	local out = {}
	if not (target and target.points and QL.WorldPoint) then return out end
	for i = 1, math.min(#target.points, limit or 40) do
		local p = target.points[i]
		local inst, x, y = QL.WorldPoint(p.map, p.x, p.y)
		if inst then out[#out + 1] = { inst, x, y } end
	end
	return out
end

-- QL.GuideSteps(id, ctx) -> { together = { {id, dist}, ... } (max 3), after = {id, reason = "route"|"near", dist}, near = true when after is the nearest by straight line }
function QL.GuideSteps(id, ctx)
	ctx = ctx or QL.Context()
	local now = GetTime and GetTime() or 0
	local byCtx = guideCache[ctx]
	if not byCtx then byCtx = {}; guideCache[ctx] = byCtx end
	local hit = byCtx[id]
	if hit and now - hit.at < 3 then return hit.steps end
	local steps = { together = {} }
	if id and QL.QuestTarget then
		-- the current quest's spot: the one nearest to the player when it can be measured
		local target = QL.QuestTarget(id, ctx)
		local here = {}
		local loc = target and QL.Locate and QL.Locate(target)
		if loc and loc.point then
			here = worldPoints({ points = { loc.point } })
		end
		if #here == 0 then here = worldPoints(target, 10) end
		local taken = {}
		if #here > 0 then
			for _, other in ipairs(QL.LogQuests(ctx, id)) do
				local st = QL.NodeStatus(other, ctx)
				if st ~= "done" then
					local best
					for _, p in ipairs(worldPoints(QL.QuestTarget(other, ctx))) do
						for _, h in ipairs(here) do
							if p[1] == h[1] then
								local d = math.sqrt((p[2] - h[2]) ^ 2 + (p[3] - h[3]) ^ 2)
								if not best or d < best then best = d end
							end
						end
					end
					if best and best <= TOGETHER_YD then steps.together[#steps.together + 1] = { id = other, dist = best } end
				end
			end
			table.sort(steps.together, function(a, b) if a.dist ~= b.dist then return a.dist < b.dist end return a.id < b.id end)
			while #steps.together > 3 do table.remove(steps.together) end
			for _, t in ipairs(steps.together) do taken[t.id] = true end
		end
		-- after: the route's next stop when this quest is on the route, else the nearest other logged quest
		local info = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
		if info and type(info.order) == "table" then
			for i, stop in ipairs(info.order) do
				if stop == id and info.order[i + 1] then steps.after = { id = info.order[i + 1], reason = "route" }; break end
			end
			if not steps.after and info.order[1] and info.order[1] ~= id then steps.after = { id = info.order[1], reason = "route" } end
		end
		if not steps.after and QL.QuestDistance then
			local best, bestD
			for _, other in ipairs(QL.LogQuests(ctx, id)) do
				if not taken[other] and QL.NodeStatus(other, ctx) ~= "done" then
					local d = QL.QuestDistance(other, ctx)
					if type(d) == "number" and (not bestD or d < bestD) then best, bestD = other, d end
				end
			end
			if best then steps.after = { id = best, reason = "near", dist = bestD } end
		end
	end
	byCtx[id] = { at = now, steps = steps }
	return steps
end

-- Put a step aside: on a route the current stop moves to the end of the plan; without one the arrow
-- turns to the quest that comes after. The quest stays in the log either way.
function QL.PostponeCurrent(id)
	id = id or QL.CurrentQuest()
	if not id then return false end
	local info = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	if info and QL.RouteStop and QL.RouteStop(id) and #info.order > 1 then
		local ok = QL.MoveRouteQuest(id, #info.order)
		if ok then QL.Print(L("Moved to the end of the route: %s"):format(QL.QuestTitle(id)), "info") end
		return ok
	end
	local steps = QL.GuideSteps(id, QL.Context())
	local nextId = steps.after and steps.after.id
	if not nextId or not QL.SetArrowTarget then return false end
	pcall(QL.SetArrowTarget, nextId)
	QL.Print(L("Later: %s"):format(QL.QuestTitle(id)), "info")
	return true
end

-- Open the main window on the plan (the Adventure page).
function QL.OpenPlan()
	QL.DB().page = "adventure"
	if QL.ToggleWindow and not (QuestLineageFrame and QuestLineageFrame.IsShown and QuestLineageFrame:IsShown()) then
		QL.ToggleWindow(true)
	elseif QL.RenderWindow then
		QL.RenderWindow(false)
	end
end

-- How far a logged quest is: { done, total (objectives), fraction, percent } from its objective
-- rows; a counter counts by its units (3 of 5 ribs = 3/5), one without a counter as 0 or 1. A
-- quest the game calls complete is 100%. nil for a quest with nothing to count that is not done.
function QL.QuestCompletion(id, ctx)
	ctx = ctx or QL.Context()
	local rows = QL.ObjectiveRows(id, ctx) or {}
	local have, need, done = 0, 0, 0
	for _, o in ipairs(rows) do
		if o.need and o.need > 0 then
			need = need + o.need
			have = have + math.min(o.have or 0, o.need)
		else
			need = need + 1
			have = have + (o.done and 1 or 0)
		end
		-- a full counter counts as done even when the client has not flagged it yet
		if o.done or (o.need and o.need > 0 and (o.have or 0) >= o.need) then done = done + 1 end
	end
	local complete = ctx.complete and ctx.complete[id]
	if #rows == 0 then
		if not complete then return nil end
		return { done = 1, total = 1, fraction = 1, percent = 100 }
	end
	local fraction = complete and 1 or (need > 0 and have / need or 0)
	if complete then done = #rows end
	return { done = done, total = #rows, fraction = fraction, percent = math.floor(fraction * 100 + 0.5) }
end

-- The game's own quest tracker ----------------------------------------------------------------------

local GAME_TRACKERS = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame" }
local hookedTrackers = {}
local pendingTracker = false

local function inCombat() return InCombatLockdown and InCombatLockdown() end

-- Hidden for good: outside combat the tracker moves under a hidden frame (a Show from the game then
-- draws nothing); in combat, where that is not allowed, it only goes see-through (alpha is never
-- protected), and the move waits for PLAYER_REGEN_ENABLED. The game shows its tracker on every
-- quest update, kills in combat included, which made it pop up while hidden.
local hiddenParent
local function getHiddenParent()
	if not hiddenParent and CreateFrame then
		hiddenParent = CreateFrame("Frame", nil, UIParent)
		hiddenParent:Hide()
	end
	return hiddenParent
end

local function silence(f)
	if QL.Trace then QL.Trace("hide game tracker " .. tostring(f.GetName and f:GetName())) end
	pcall(f.SetAlpha, f, 0)
	if inCombat() then pendingTracker = true; return end
	local hp = getHiddenParent()
	if hp and f.SetParent and f.GetParent then
		local ok, p = pcall(f.GetParent, f)
		if ok and p ~= hp then
			f.qlParent, f.qlMoved = p, true
			pcall(f.SetParent, f, hp)
		end
	end
	pcall(f.Hide, f)
end

local function restore(f, name)
	if inCombat() then pendingTracker = true; return end
	if QL.Trace then QL.Trace("restore game tracker " .. tostring(name)) end
	if f.qlMoved and f.SetParent then pcall(f.SetParent, f, f.qlParent or UIParent) end
	f.qlParent, f.qlMoved = nil, nil
	pcall(f.SetAlpha, f, 1)
	pcall(f.Show, f)
	if name == "ObjectiveTrackerFrame" and ObjectiveTracker_Update then pcall(ObjectiveTracker_Update) end
	if name == "QuestWatchFrame" and QuestWatch_Update then pcall(QuestWatch_Update) end
end

function QL.ApplyGameTracker()
	pendingTracker = false
	local hide = QL.DB().hideGameTracker == true
	for _, name in ipairs(GAME_TRACKERS) do
		local f = _G[name]
		if type(f) == "table" and f.Hide then
			if not hookedTrackers[name] and f.HookScript then
				hookedTrackers[name] = true
				-- the game shows it again on quest changes: silence it again at once
				pcall(f.HookScript, f, "OnShow", function(self)
					if QL.DB().hideGameTracker == true then silence(self) end
				end)
			end
			if hide then
				silence(f)
				f.wasHiddenByQL = true
			elseif f.wasHiddenByQL then
				restore(f, name)
				if not pendingTracker then f.wasHiddenByQL = false end
			end
		end
	end
end

-- trackers that load later (load-on-demand) and quest-watch changes get the same treatment
QL.Event("ADDON_LOADED", function() if QL.DB().hideGameTracker == true then pcall(QL.ApplyGameTracker) end end)
QL.Event("QUEST_WATCH_UPDATE", function() if QL.DB().hideGameTracker == true then pcall(QL.ApplyGameTracker) end end)

QL.Event("PLAYER_REGEN_ENABLED", function() if pendingTracker then pcall(QL.ApplyGameTracker) end end)

QL.On("SETTING_CHANGED", function(key)
	if key == "hideGameTracker" then pcall(QL.ApplyGameTracker) end
end)

QL.Event("PLAYER_LOGIN", function()
	-- the game's tracker is now hidden by default; saved settings from before (where the old
	-- default "shown" was written in) switch over once
	local db = QL.DB()
	if not db.trackerDefaultHidden then
		db.trackerDefaultHidden = true
		db.hideGameTracker = true
	end
	pcall(QL.ApplyGameTracker)
	pcall(watchProgress)
end)

-- A quest you accept becomes the current quest (setting acceptedCurrent): the arrow turns to it.
-- Left alone while a route runs or the arrow points at your corpse.
QL.Event("QUEST_ACCEPTED", function(_, a, b)
	local id = type(b) == "number" and b or a
	if type(id) ~= "number" or id <= 0 then return end
	if QL.PendingRouteChain and QL.PendingRouteChain(id) then return end
	lastProgress = id
	if QL.DB().acceptedCurrent == false then return end
	if QL.RouteActive and QL.RouteActive() then return end
	local t = QL.ArrowTarget and QL.ArrowTarget()
	if t and t.corpse then return end
	local function go()
		if QL.SetArrowTarget then pcall(QL.SetArrowTarget, id, true) end
	end
	-- acceptedAsk: a question first (the arrow and the way on the maps follow the answer)
	if QL.DB().acceptedAsk == true and QL.Theme.Confirm then
		local L = QL.L
		QL.Theme.Confirm(L("Show the way to this quest?"),
			L("%s: the arrow and the route on the maps turn to it. Otherwise they stay as they are."):format(QL.Theme.Hex(QL.Theme.C.text) .. QL.QuestTitle(id) .. "|r"),
			L("Show the way"), go, nil, nil, "accent")
		return
	end
	go()
end)

-- the last quest whose counters went up stays current while the arrow has none
QL.On("STATE_CHANGED", function() pcall(watchProgress) end)

-- The forecast card: where a list of quests leaves you (QL.QuestsForecast). Used by My adventure
-- ("AFTER THIS PLAN") and All my quests ("WHEN THEY ARE ALL DONE").
--   local card = QL.ForecastCard(parent, compact); card:Set(forecast, kicker, extra)
function QL.ForecastCard(parent, compact)
	local T = QL.Theme
	local C = compact and T.HUD or T.C
	local c = CreateFrame("Button", nil, parent)
	c:SetHeight(compact and 46 or 92)
	c.bg = T.Fill(c, compact and { 1, 1, 1, 0.035 } or C.card)
	T.Border(c, C.lineSoft)
	c.edge = c:CreateTexture(nil, "ARTWORK")
	c.edge:SetTexture(T.WHITE)
	c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
	c.edge:SetWidth(2)
	T.Gradient(c.edge, "VERTICAL", C.accent2, C.accent)
	local pad = compact and 10 or 14
	c.kicker = T.Text(c, compact and 9 or 10, C.dim, nil, true)
	c.kicker:SetPoint("TOPLEFT", pad, compact and -6 or -12)
	c.levels = T.Text(c, compact and 13 or 20, C.text, nil, true)
	c.levels:SetPoint("TOPLEFT", c.kicker, "BOTTOMLEFT", 0, compact and -2 or -6)
	c.xp = T.Text(c, compact and 12 or 16, C.accent2, nil, true)
	c.xp:SetPoint("RIGHT", c, "RIGHT", -pad, 0)
	c.xp:SetPoint("TOP", c.levels, "TOP", 0, compact and 0 or -2)
	c.xp:SetJustifyH("RIGHT")
	c.bar = T.LevelBar(c, compact and 4 or 6)
	c.bar:SetPoint("BOTTOMLEFT", pad, compact and 6 or 26)
	c.bar:SetPoint("BOTTOMRIGHT", -pad, compact and 6 or 26)
	if not compact then
		c.note = T.Text(c, 10, C.dim)
		c.note:SetPoint("BOTTOMLEFT", pad, 9)
		c.note:SetPoint("RIGHT", c, "RIGHT", -pad, 0)
	end
	function c:Set(f, kicker, extra)
		self.forecast, self.extra = f, extra
		local L = QL.L
		local g = f and f.gain
		self.kicker:SetText(kicker or "")
		if not g then self:Hide(); return end
		local approx = (g.approx or f.unknown > 0) and "~" or ""
		local from = T.Hex(C.muted) .. L("Lv %d"):format(g.startLevel) .. "|r"
		local to
		if g.capped and g.levels <= 0 then
			to = T.Hex(C.accent) .. L("max level") .. "|r"
			self.levels:SetText(to)
		else
			to = T.Hex(C.accent) .. approx .. L("Lv %d"):format(g.level) .. "|r"
			local pct = T.Hex(C.dim) .. "  " .. ("%d%%"):format(math.floor((g.frac or 0) * 100)) .. "|r"
			self.levels:SetText(from .. T.Hex(C.dim) .. "  →  |r" .. to .. pct)
		end
		self.xp:SetText("+" .. QL.FormatNumber(f.xp) .. (f.unknown > 0 and "+?" or "") .. " XP")
		self.bar:Set(g)
		if self.note then
			local bits = { L("%d quests"):format(f.count) }
			if f.unknown > 0 then bits[#bits + 1] = L("%d without XP data"):format(f.unknown) end
			bits[#bits + 1] = L("quest XP only, an estimate")
			self.note:SetText(table.concat(bits, "  ·  "))
		end
		self:Show()
	end
	c:SetScript("OnEnter", function(self)
		local f = self.forecast
		if not f then return end
		local L = QL.L
		T.Color(self.bg, compact and { 1, 1, 1, 0.07 } or C.cardHover)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(self.kicker:GetText() or "", 1, 1, 1)
		tip:AddLine(QL.GainText(f.gain), 0.24, 0.84, 0.78)
		for i, q in ipairs(f.quests) do
			if i > 12 then tip:AddLine(L("and %d more"):format(#f.quests - 12), 0.6, 0.62, 0.68); break end
			local xp = q.xp and ("+" .. QL.FormatNumber(q.xp)) or "?"
			tip:AddLine(("%s  |cff8b7cf6%s|r"):format(QL.QuestTitle(q.id), xp), 0.85, 0.87, 0.92)
		end
		if self.extra then tip:AddLine(self.extra, 0.6, 0.62, 0.68, true) end
		tip:AddLine(L("Each quest's XP at the level you will have by then (less for quests far below you). Kill XP is not counted; levels past your current one use the game's XP table, so they are approximate."), 0.6, 0.62, 0.68, true)
		if f.unknown > 0 then tip:AddLine(L("%d quests have no XP data: the real gain is higher."):format(f.unknown), 0.98, 0.57, 0.24, true) end
		tip:Show()
	end)
	c:SetScript("OnLeave", function(self)
		T.Color(self.bg, compact and { 1, 1, 1, 0.035 } or C.card)
		QL.Tip():Hide()
	end)
	c:Hide()
	return c
end

-- My routes ---------------------------------------------------------------------------------------------
-- The running route and the waiting ones (Route.lua, up to QL.MAX_ROUTES): continue, keep waiting,
-- stop, delete. Opened from the steps window's menu, My adventure and /ql routes.

local routesWin
local RW_W, RW_ROW = 400, 58

local function routesRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Frame", nil, parent)
	r:SetHeight(RW_ROW)
	r.bg = T.Fill(r, C.row)
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetWidth(3)
	r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT")
	r.name = T.Text(r, 12, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -8)
	r.name:SetPoint("TOPRIGHT", r, "TOPRIGHT", -190, -8)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -25)
	r.sub:SetPoint("TOPRIGHT", r, "TOPRIGHT", -190, -25)
	r.sub2 = T.Text(r, 10, C.dim)
	r.sub2:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -39)
	r.sub2:SetPoint("TOPRIGHT", r, "TOPRIGHT", -190, -39)
	r.main = T.Button(r, 96, 24)
	r.main:SetPoint("RIGHT", r, "RIGHT", -92, 0)
	r.second = T.Button(r, 78, 24)
	r.second:SetPoint("RIGHT", r, "RIGHT", -8, 0)
	return r
end

local function buildRoutesWindow()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageRoutes", UIParent)
	f:SetSize(RW_W, 200)
	f:SetPoint("CENTER", 0, 60)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	local stripe = f:CreateTexture(nil, "ARTWORK")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	f.title = T.Text(f, 16, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
	f.sub = T.Text(f, 10, C.dim)
	f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -38)
	f.sub:SetPoint("TOPRIGHT", f, "TOPRIGHT", -40, -38)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	f.stripe = stripe
	f.rows = {}
	f.empty = T.Text(f, 11, C.muted)
	f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -64)
	f.empty:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -64)
	if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
	f.empty:SetJustifyH("LEFT")
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageRoutes") end
	return f
end

function QL.RefreshRoutesWindow()
	local f = routesWin
	if not f or not f:IsShown() then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	f.title:SetText(L("My routes"))
	f.sub:SetText(L("%d of %d kept · a new route never drops the running one: it waits here"):format(QL.RouteCount and QL.RouteCount() or 0, QL.MAX_ROUTES or 10))
	for _, r in ipairs(f.rows) do r:Hide() end
	local entries = {}
	local info = QL.RouteInfo and QL.RouteInfo()
	if info then
		entries[#entries + 1] = { active = true, name = QL.RouteName() or L("Route"), left = #info.order, total = info.total,
			next = info.next, off = QL.RouteOff and QL.RouteOff() }
	end
	for _, s in ipairs(QL.SavedRoutes and QL.SavedRoutes() or {}) do entries[#entries + 1] = s end
	local y = -60
	for i, e in ipairs(entries) do
		local r = f.rows[i]
		if not r then r = routesRow(f); f.rows[i] = r end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", f, "TOPLEFT", 12, y)
		r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
		local c = e.active and C.accent or C.dim
		T.Color(r.edge, c)
		r.name:SetText((e.active and (T.Hex(C.accent) .. L("RUNNING") .. "|r  ") or "") .. e.name)
		r.sub:SetText(L("%d of %d stops left"):format(e.left, math.max(e.total or e.left, e.left))
			.. (e.next and ("  ·  " .. L("next: %s"):format(QL.QuestTitle(e.next))) or ""))
		local when = (not e.active and e.savedAt and QL.AgoText) and L("waiting since %s"):format(QL.AgoText((time and time() or 0) - e.savedAt)) or nil
		r.sub2:SetText(e.active and (e.off and L("Off route: the arrow points elsewhere") or L("The arrow follows it")) or (when or ""))
		if e.active then
			r.main:SetLabel(L("Keep waiting"))
			r.main:SetScript("OnClick", function() QL.ParkRoute(); QL.RefreshRoutesWindow() end)
			r.second:SetLabel(L("Stop"))
			r.second:SetScript("OnClick", function()
				QL.Theme.Confirm(L("STOP THE ROUTE"), L("%s ends; its quests stay in your log."):format(e.name), L("Stop"), function()
					QL.StopRoute(); QL.RefreshRoutesWindow()
				end)
			end)
		else
			r.main:SetLabel(L("Continue"))
			r.main:SetActive(true)
			r.main:SetScript("OnClick", function()
				QL.Set("currentQuest", true)
				QL.Set("currentLogFilter", "route")
				QL.ResumeSavedRoute(e.index)
				QL.RefreshRoutesWindow()
			end)
			r.second:SetLabel(L("Delete"))
			r.second:SetScript("OnClick", function()
				QL.Theme.Confirm(L("DELETE THE ROUTE"), L("%s is deleted; its quests stay in your log."):format(e.name), L("Delete"), function()
					QL.DeleteSavedRoute(e.index); QL.RefreshRoutesWindow()
				end)
			end)
		end
		if e.active then r.main:SetActive(false) end
		r:Show()
		y = y - RW_ROW - 6
	end
	f.empty:SetShown(#entries == 0)
	f.empty:SetText(L("No routes yet. Start one from My adventure or tick quests on the Quests tab."))
	f:SetHeight(math.max(130, -y + 12 + (#entries == 0 and 40 or 0)))
	QL.routesShown = entries
end

function QL.ShowRoutesWindow()
	if not CreateFrame then return nil end
	if not routesWin then routesWin = buildRoutesWindow() end
	routesWin:Show()
	local ok, err = pcall(QL.RefreshRoutesWindow)
	if not ok then QL.Debug("routes window: " .. tostring(err)) end
	QL.routesWindow = routesWin
	return routesWin
end

QL.On("ROUTE_CHANGED", function() if routesWin and routesWin:IsShown() then pcall(QL.RefreshRoutesWindow) end end)

-- the language changed: My routes in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshRoutesWindow then pcall(QL.RefreshRoutesWindow) end end)
