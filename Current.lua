-- The current quest: a small window with the quest you are doing now, its stage and its
-- objectives with counters and bars ("Boar slain 3/8"), its XP and how far it is.
--
--   ┌ CURRENT QUEST ──────────── Lv 5 · 450 XP ┐
--   │ The Gathering                             │
--   │ ● In your log  ·  120 yd                  │
--   │ ○ Bob questioned                    0/1   │
--   │ ✓ Boar Ribs                         5/5   │
--   └───────────────────────────────────────────┘
--
-- Which quest: the arrow's (or the quest an arrow place belongs to), else the last quest that
-- made progress or was taken. Under it, "Quests": every other quest in your log, one line each
-- with its first open objective and a thin bar; ready ones first, in green. Click a line: it
-- becomes the current quest (the arrow turns to it); right-click: open it in QuestLineage. The
-- header folds the list (currentLogCollapsed).
--
-- The game's own quest tracker can be hidden (setting hideGameTracker), so this window replaces
-- it: whichever of ObjectiveTrackerFrame / QuestWatchFrame / WatchFrame exists, hidden again when
-- the game shows it, never touched in combat (applied when combat ends). Objective rows flash when their counter goes up. Click the title:
-- open it in QuestLineage; right-click: fold the objectives. Drag to move (currentPoint).
-- Setting currentQuest.
--
--   QL.ObjectiveRows(id, ctx) -> { {text, have, need, done, task}, ... }   (pure-ish, tested)
--   QL.CurrentQuest(ctx) -> questId | nil

local _, QL = ...

local W = 290
local ROW_H = 30

local frame
local lastProgress
local snapshot = {}

local function L(s) return QL.L(s) end
local guideLine, guideItem, drawGuide, hideGuide -- defined with the log list below, used by build()

-- Objectives -------------------------------------------------------------------------------------------

local function lower(s) return type(s) == "string" and s:lower() or "" end

-- The live objectives of a logged quest, each matched to the database task it is about (by name
-- in the objective's text, else by order), or the database tasks of a quest not yet taken.
-- Kept per context table (a new one comes with every quest-log change), so plates, areas, the
-- window and the nearby hints share one reading of the client per quest. Callers never change the
-- rows they get.
local rowCache = setmetatable({}, { __mode = "k" })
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

-- The window -------------------------------------------------------------------------------------------

-- The window hangs from its top-left corner, so it grows and folds downwards (from the top) and
-- never around its middle: after a drag the client anchors it wherever it likes (CENTER, RIGHT...),
-- so the point is re-made as TOPLEFT on UIParent's BOTTOMLEFT (both in the window's own units).
local function pinTopLeft()
	local ok, left, top = pcall(function() return frame:GetLeft(), frame:GetTop() end)
	if not (ok and type(left) == "number" and type(top) == "number") then return nil end
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	return left, top
end

-- Locked (setting currentLocked): no drag moves the window; the lock in its corner switches it.
local function startMove()
	if QL.DB().currentLocked == true then return end
	frame:StartMoving()
	if QL.HideLogItems then QL.HideLogItems() end
end

local function savePoint()
	local left, top = pinTopLeft()
	if left then
		QL.DB().currentPoint = { "TOPLEFT", "BOTTOMLEFT", left, top }
	else
		local point, _, relPoint, x, y = frame:GetPoint(1)
		QL.DB().currentPoint = { point, relPoint, x, y }
	end
	-- the side tabs (Route planner, Zone progress) go to the side with room
	if QL.PlaceSideTabs then pcall(QL.PlaceSideTabs) end
	if QL.SyncLogItems then QL.SyncLogItems() end
end

local function newRow()
	local T, C = QL.Theme, QL.Theme.HUD
	local r = CreateFrame("Frame", nil, frame)
	r:SetHeight(ROW_H)
	r.flash = T.Fill(r, { C.accent[1], C.accent[2], C.accent[3], 0 })
	r.dot = r:CreateTexture(nil, "ARTWORK")
	r.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
	r.dot:SetSize(10, 10)
	r.dot:SetPoint("TOPLEFT", 14, -6)
	r.text = T.Text(r, 12, C.text)
	r.text:SetPoint("TOPLEFT", 32, -4)
	r.text:SetPoint("RIGHT", r, "RIGHT", -56, 0)
	r.count = T.Text(r, 12, C.text, nil, true)
	r.count:SetPoint("TOPRIGHT", -14, -4)
	r.count:SetJustifyH("RIGHT")
	r.bar = T.Bar(r, 3)
	r.bar:SetPoint("BOTTOMLEFT", 32, 6)
	r.bar:SetPoint("BOTTOMRIGHT", -14, 6)
	r.flashT = 0
	return r
end

local function build()
	local T, C = QL.Theme, QL.Theme.HUD
	local db = QL.DB()
	if not db.compactLogV1 then
		db.logObjectives = false
		db.logFolded = {}
		db.currentLogMax = math.max(1, math.min(8, tonumber(db.currentLogMax) or 6))
		db.compactLogV1 = true
	end
	frame = CreateFrame("Button", "QuestLineageCurrent", UIParent)
	frame:SetWidth(W)
	frame:SetHeight(80)
	frame:SetScale(math.max(0.6, math.min(1.6, (tonumber(QL.DB().currentScale) or 100) / 100)))
	local p = QL.DB().currentPoint
	if type(p) == "table" and p[1] then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120) end
	-- a point saved another way (older saves, the default) turns into the top-left one once the
	-- window is laid out, where it stands, so it folds from the top from then on
	frame:HookScript("OnShow", function()
		local sp = QL.DB().currentPoint
		if type(sp) == "table" and sp[1] == "TOPLEFT" and sp[2] == "BOTTOMLEFT" then return end
		local function convert() pcall(savePoint) end
		if C_Timer and C_Timer.After then C_Timer.After(0, convert) else convert() end
	end)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	frame:SetScript("OnDragStart", function() startMove() end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint() end)
	frame:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			QL.Set("currentCollapsed", not QL.DB().currentCollapsed)
		elseif self.questId then
			QL.Open(self.questId)
		end
	end)
	frame.bgFill = T.Fill(frame, { QL.Theme.PanelA(0.92) })
	T.Border(frame, C.line)
	local top = frame:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1)
	top:SetHeight(2)
	T.Gradient(top, "HORIZONTAL", C.accent, C.accent2)
	frame.topLine = top
	-- the Blizzard theme: the game's tooltip frame in place of the fill, hairlines and top line
	T.SkinPanel(frame, "panel", { frame.bgFill, top }, function() return QL.CurrentAlpha and QL.CurrentAlpha() or 0.92 end)
	frame.label = T.Text(frame, 10, C.accent, nil, true)
	frame.label:SetPoint("TOPLEFT", 14, -12)
	frame.meta = T.Text(frame, 11, C.muted)
	frame.meta:SetPoint("TOPRIGHT", -34, -12) -- room for the minimise button
	frame.meta:SetJustifyH("RIGHT")
	frame.label:SetPoint("RIGHT", frame.meta, "LEFT", -6, 0)
	-- the Blizzard theme: the label in the game's dialog title plaque at the top (placeHeader)
	frame.plaque = T.Plaque(frame)
	frame.plaque:Place("TOP", frame, "TOP", 0, -4)
	frame.title = T.Text(frame, 15, C.text, nil, true)
	frame.title:SetPoint("TOPLEFT", 14, -28)
	frame.title:SetPoint("RIGHT", frame, "RIGHT", -30, 0) -- room for the abandon cross
	frame.stateDot = frame:CreateTexture(nil, "ARTWORK")
	frame.stateDot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	frame.stateDot:SetSize(7, 7)
	frame.stateDot:SetPoint("TOPLEFT", 14, -53)
	-- how far the quest is: "2/3 objectives · 72%" on the state line, and a bar under it
	frame.progress = T.Text(frame, 11, C.accent, nil, true)
	frame.progress:SetPoint("TOPRIGHT", -14, -48)
	frame.progress:SetJustifyH("RIGHT")
	frame.state = T.Text(frame, 11, C.muted)
	frame.state:SetPoint("LEFT", frame.stateDot, "RIGHT", 7, 0)
	frame.state:SetPoint("RIGHT", frame.progress, "LEFT", -8, 0)
	frame.foldHint = T.Text(frame, 10, C.dim)
	frame.foldHint:SetPoint("TOPLEFT", 14, -74)
	frame.foldHint:Hide()
	-- getting there (Travel.lua): one line under the bar; its tip lists every step
	frame.way = CreateFrame("Button", nil, frame)
	frame.way:SetHeight(16)
	frame.way:SetPoint("TOPLEFT", 14, -71)
	frame.way:SetPoint("TOPRIGHT", -14, -71)
	frame.way.text = T.Text(frame.way, 10, C.accent)
	frame.way.text:SetPoint("LEFT"); frame.way.text:SetPoint("RIGHT")
	frame.way:SetScript("OnEnter", function(self)
		local trip = self.trip
		if not trip then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Getting there"), 1, 1, 1)
		for i, s in ipairs(trip.steps) do
			local text, sub = QL.TripStepText(s)
			tip:AddLine(("%d. %s"):format(i, text), 0.85, 0.87, 0.92)
			if sub then tip:AddLine("    " .. sub, 0.6, 0.62, 0.68) end
		end
		local total = QL.TravelText and QL.TravelText(trip.total)
		if total then tip:AddLine(L("About %s in all, from where you stand."):format(total), 0.6, 0.62, 0.68) end
		tip:Show()
	end)
	frame.way:SetScript("OnLeave", function() QL.Tip():Hide() end)
	frame.way:Hide()
	frame.bar = T.Bar(frame, 3)
	frame.bar:SetPoint("TOPLEFT", 14, -64)
	frame.bar:SetPoint("TOPRIGHT", -14, -64)
	frame.sep = frame:CreateTexture(nil, "BORDER")
	frame.sep:SetTexture(T.WHITE)
	frame.sep:SetPoint("TOPLEFT", 14, -74); frame.sep:SetPoint("TOPRIGHT", -14, -74)
	frame.sep:SetHeight(1)
	T.Color(frame.sep, C.lineSoft)
	-- the "do now" guide under the objectives: also here, next, postpone, plan
	local guide = {}
	guide.together = guideLine(frame)
	guide.together:SetScript("OnEnter", function(self)
		self.text:SetTextColor(unpack(C.accent))
		local steps = frame.guide.steps
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Also here"), 1, 1, 1)
		for _, t in ipairs(steps and steps.together or {}) do
			tip:AddDoubleLine(QL.QuestTitle(t.id), "~" .. QL.FormatDistance(t.dist), 0.85, 0.87, 0.92, 0.6, 0.62, 0.68)
		end
		tip:AddLine(L("Their quest spots lie within about 150 yards of this one (straight line)."), 0.6, 0.62, 0.68, true)
		tip:Show()
	end)
	-- one row per quest under the headings, so a long title is not cut off by its heading
	guide.items = {}
	for i = 1, 4 do guide.items[i] = guideItem(frame) end
	guide.after = guideLine(frame)
	guide.after:SetScript("OnEnter", function(self)
		self.text:SetTextColor(unpack(C.accent))
		local a = frame.guide.steps and frame.guide.steps.after
		if not a then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		QL.FillQuestTooltip(tip, a.id)
		tip:AddLine(L(a.reason == "route" and "The next stop of your route." or "The nearest of your other quests (straight-line estimate)."), 0.6, 0.62, 0.68, true)
		tip:Show()
	end)
	guide.postpone = T.Button(frame, 92, 22)
	guide.postpone:SetScript("OnClick", function() QL.PostponeCurrent(frame.questId); pcall(QL.RefreshCurrent) end)
	guide.postpone:HookScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Postpone"), 1, 1, 1)
		local onRoute = QL.RouteActive and QL.RouteActive() and QL.RouteStop and QL.RouteStop(frame.questId)
		tip:AddLine(L(onRoute and "Moves this quest to the end of your route." or "Turns the arrow to the next quest."), 0.7, 0.7, 0.7, true)
		tip:AddLine(L("The quest stays in your log."), 0.6, 0.62, 0.68, true)
		tip:Show()
	end)
	guide.postpone:HookScript("OnLeave", function() QL.Tip():Hide() end)
	guide.plan = T.Button(frame, 92, 22)
	guide.plan:SetScript("OnClick", function() QL.OpenPlan() end)
	guide.plan:HookScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Open the plan"), 1, 1, 1)
		tip:AddLine(L("Review, reorder or start a guide in the main window."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	guide.plan:HookScript("OnLeave", function() QL.Tip():Hide() end)
	-- off the route (the arrow was pointed elsewhere): the route is kept; this turns back to it
	guide.resume = T.Button(frame, 110, 22)
	guide.resume:SetScript("OnClick", function() if QL.ResumeRoute then QL.ResumeRoute() end; pcall(QL.RefreshCurrent) end)
	guide.resume:HookScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Back to route"), 1, 1, 1)
		tip:AddLine(L("You pointed the arrow elsewhere; the route was kept. This turns the arrow to its next stop."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	guide.resume:HookScript("OnLeave", function() QL.Tip():Hide() end)
	guide.postpone:Hide(); guide.plan:Hide(); guide.resume:Hide()
	frame.guide = guide
	frame.rows = {}
	frame.logRows = {}
	frame.logScroll = T.Scroll(frame)
	frame.logScroll:Hide()
	-- the item buttons over the rows follow the list (QL.SyncLogItems)
	frame.logScroll:HookScript("OnMouseWheel", function() if QL.SyncLogItems then QL.SyncLogItems() end end)
	frame:HookScript("OnHide", function() if QL.HideLogItems then QL.HideLogItems() end end)
	local head = CreateFrame("Button", nil, frame)
	head:SetHeight(24)
	local line = head:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetPoint("TOPLEFT", 14, 0); line:SetPoint("TOPRIGHT", -14, 0)
	line:SetHeight(1)
	T.Color(line, C.lineSoft)
	head.text = T.Text(head, 10, C.accent, nil, true)
	head.text:SetPoint("LEFT", 14, -2)
	head.fold = T.Text(head, 13, C.muted, nil, true)
	head.fold:SetPoint("RIGHT", -14, -2)
	-- show or hide every quest's objectives at once
	head.all = CreateFrame("Button", nil, head)
	head.all:SetSize(90, 18)
	head.all:SetPoint("RIGHT", head.fold, "LEFT", -10, 0)
	head.all.text = T.Text(head.all, 10, C.muted, nil, true)
	head.all.text:SetPoint("RIGHT", 0, 0)
	head.all.text:SetJustifyH("RIGHT")
	head.all:SetScript("OnClick", function() QL.ToggleLogObjectives() end)
	head.all:SetScript("OnEnter", function(self) if not self.qlSkin then self.text:SetTextColor(unpack(C.text)) end end)
	head.all:SetScript("OnLeave", function(self) if not self.qlSkin then self.text:SetTextColor(unpack(C.muted)) end end)
	-- the interface language: an EN | TR tab on the window's top edge, left of the lock (the zone tab's
	-- and the lock's twin), the chosen half lit (TR needs WoWTR, dimmed without it); placed with the lock below
	local lang = CreateFrame("Frame", nil, frame)
	lang:SetSize(52, 22)
	lang:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	-- the Blizzard theme: each half a red game button (the chosen one pressed), the pill's own ground gone
	local langFill = T.Fill(lang, { QL.Theme.PanelA(0.94) })
	T.Border(lang, C.line)
	lang.lit = lang:CreateTexture(nil, "ARTWORK")
	lang.lit:SetTexture(T.WHITE)
	lang.lit:SetSize(25, 20)
	T.Color(lang.lit, { C.accent[1], C.accent[2], C.accent[3], 0.18 })
	T.SkinPanel(lang, "bare", { langFill, lang.lit })
	lang.halves = {}
	for i, code in ipairs({ "en", "tr" }) do
		local b = CreateFrame("Button", nil, lang)
		b:SetSize(26, 22)
		b:SetPoint("LEFT", (i - 1) * 26, 0)
		b.code = code
		b.text = T.Text(b, 10, C.muted, nil, true)
		b.text:SetPoint("CENTER", 0, 0)
		b.text:SetText(code:upper())
		T.SkinPanel(b, "button")
		b:SetScript("OnClick", function()
			if code == "tr" and not QL.HasWoWTR() then
				QL.Print(L("Turkish needs WoWTR; showing English until it is loaded."), "warn")
				return
			end
			if QL.DB().lang ~= code then QL.Set("lang", code) end
			if QL.RenderWindow then pcall(QL.RenderWindow, false) end
		end)
		b:SetScript("OnEnter", function(self)
			if not self.on then self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_SIDE", frame)
			tip:AddLine(code == "tr" and "Türkçe" or "English", 1, 1, 1)
			if code == "tr" and not QL.HasWoWTR() then tip:AddLine(L("Turkish needs WoWTR"), 0.97, 0.44, 0.44) end
			tip:Show()
		end)
		b:SetScript("OnLeave", function()
			QL.RefreshLangPill()
			QL.Tip():Hide()
		end)
		lang.halves[i] = b
	end
	head.lang = lang
	head:SetScript("OnClick", function() QL.Set("currentLogCollapsed", not QL.DB().currentLogCollapsed) end)
	head:RegisterForDrag("LeftButton")
	head:SetScript("OnDragStart", function() startMove() end)
	head:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); savePoint() end)
	head:Hide()
	frame.logHead = head
	frame.logChips = {}
	frame.logTabs = {}
	frame.logMore = T.Text(frame, 10, C.dim)
	frame.logMore:Hide()
	frame:SetScript("OnEnter", function(self)
		if not self.questId then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		QL.FillQuestTooltip(tip, self.questId)
		tip:AddLine(L("Click: open · Right-click: fold · Drag: move"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	frame:SetScript("OnLeave", function() QL.Tip():Hide() end)
	-- abandon the current quest: a small cross in the corner while the cursor is on the window
	-- (made after the window's own OnEnter/OnLeave, which it hooks)
	frame.drop = QL.AbandonButton(frame, function() return frame.questId end)
	frame.drop:SetPoint("TOPRIGHT", -8, -26)
	-- a chip on the label line while the arrow was pointed here by hand: "× Back to route" (a route
	-- runs, off route) or "× Release arrow" (no route). Worded, so it is never taken for the
	-- abandon cross; the same as a right-click on the arrow or the guide's "Back to route".
	local rel = CreateFrame("Button", nil, frame)
	-- a solid red pill with white text and a soft halo, so it stands out from the label line
	-- (a fixed red in every theme: T.keepColor keeps a theme switch from repainting it)
	local RED = { 0.86, 0.16, 0.16 }
	rel:SetHeight(18)
	rel:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	rel.halo = rel:CreateTexture(nil, "BACKGROUND")
	rel.halo:SetTexture(T.WHITE)
	rel.halo:SetPoint("TOPLEFT", -2, 2); rel.halo:SetPoint("BOTTOMRIGHT", 2, -2)
	T.Color(rel.halo, { RED[1], RED[2], RED[3], 0.3 })
	rel.bg = rel:CreateTexture(nil, "BORDER")
	rel.bg:SetTexture(T.WHITE)
	rel.bg:SetAllPoints()
	T.Color(rel.bg, { RED[1], RED[2], RED[3], 0.95 })
	if T.keepColor then T.keepColor[rel.bg], T.keepColor[rel.halo] = true, true end
	rel.text = T.Text(rel, 10, { 1, 1, 1, 1 }, nil, true)
	rel.text:SetPoint("CENTER", 0, 0)
	rel:SetScript("OnClick", function(self)
		if self.mode == "route" then
			if QL.ResumeRoute then QL.ResumeRoute() end
		elseif QL.ClearArrow then
			QL.ClearArrow()
		end
		pcall(QL.RefreshCurrent)
	end)
	rel:SetScript("OnEnter", function(self)
		T.Color(self.bg, { 1, 0.28, 0.28, 1 })
		T.Color(self.halo, { RED[1], RED[2], RED[3], 0.55 })
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_TOP")
		tip:AddLine(L(self.mode == "route" and "Leave this quest and follow the route again." or "Stop pointing the arrow at this quest."), 1, 1, 1, true)
		tip:AddLine(L("The quest stays in your log."), 0.6, 0.62, 0.68)
		tip:Show()
	end)
	rel:SetScript("OnLeave", function(self)
		T.Color(self.bg, { RED[1], RED[2], RED[3], 0.95 })
		T.Color(self.halo, { RED[1], RED[2], RED[3], 0.3 })
		QL.Tip():Hide()
	end)
	rel:Hide()
	frame.release = rel
	-- the minimise button: folds the whole window down to its title and progress line
	local mini = CreateFrame("Button", nil, frame)
	mini:SetSize(18, 18)
	mini:SetPoint("TOPRIGHT", -8, -8)
	mini:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	mini.bg = T.Fill(mini, { 0, 0, 0, 0 })
	mini.text = T.Text(mini, 14, C.dim, nil, true)
	mini.text:SetPoint("CENTER", 0, 1)
	mini:SetScript("OnClick", function()
		QL.Set("currentMinimized", not QL.DB().currentMinimized)
		pcall(QL.RefreshCurrent)
		if QL.Tip then QL.Tip():Hide() end
	end)
	mini:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(QL.DB().currentMinimized and L("Show the whole window") or L("Fold the window down to its title"), 1, 1, 1)
		tip:Show()
	end)
	mini:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		self.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
		QL.Tip():Hide()
	end)
	mini:Hide()
	frame.mini = mini
	-- the lock: pins the window where it stands (drags do nothing), a click switches it. A small tab
	-- on the window's top edge at the right (the zone tab's twin), clear of every text inside.
	local lock = CreateFrame("Button", nil, frame)
	lock:SetSize(26, 22)
	lock:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, -1)
	lock:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	T.SkinPanel(lock, "button", { T.Fill(lock, { QL.Theme.PanelA(0.94) }) })
	T.Border(lock, C.line)
	lock.bg = T.Fill(lock, { 0, 0, 0, 0 }, "ARTWORK")
	lock.icon = lock:CreateTexture(nil, "OVERLAY")
	lock.icon:SetSize(13, 13)
	lock.icon:SetPoint("CENTER", 0, 0)
	lock:SetScript("OnClick", function()
		QL.Set("currentLocked", not (QL.DB().currentLocked == true))
		QL.RefreshCurrentLock()
		if QL.Tip then QL.Tip():Hide() end
	end)
	lock:SetScript("OnEnter", function(self)
		self.hover = true
		QL.RefreshCurrentLock()
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		local locked = QL.DB().currentLocked == true
		tip:AddLine(locked and L("Window locked") or L("Lock the window"), 1, 1, 1)
		tip:AddLine(locked and L("Click to unlock it, then drag to move it.") or L("Click to pin it where it stands; dragging then does nothing."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	lock:SetScript("OnLeave", function(self)
		self.hover = false
		QL.RefreshCurrentLock()
		QL.Tip():Hide()
	end)
	frame.lock = lock
	-- the settings: a gear tab, the lock's twin, just left of it; lit and slowly turning while hovered
	local gear = CreateFrame("Button", nil, frame)
	gear:SetSize(26, 22)
	gear:SetPoint("BOTTOMRIGHT", lock, "BOTTOMLEFT", 2, 0)
	gear:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	T.SkinPanel(gear, "button", { T.Fill(gear, { QL.Theme.PanelA(0.94) }) })
	T.Border(gear, C.line)
	gear.bg = T.Fill(gear, { 0, 0, 0, 0 }, "ARTWORK")
	gear.icon = gear:CreateTexture(nil, "OVERLAY")
	gear.icon:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\gear")
	gear.icon:SetSize(14, 14)
	gear.icon:SetPoint("CENTER", 0, 0)
	gear.icon:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 1)
	gear:SetScript("OnClick", function()
		if QL.Tip then QL.Tip():Hide() end
		if QL.ToggleOptions then QL.ToggleOptions() elseif QL.OpenOptions then QL.OpenOptions() end
	end)
	gear:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		self.icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		self.turn = 0
		self:SetScript("OnUpdate", function(me, elapsed)
			me.turn = (me.turn or 0) + (elapsed or 0) * 1.6
			if me.icon.SetRotation then me.icon:SetRotation(me.turn) end
		end)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Settings"), 1, 1, 1)
		tip:AddLine(L("QuestLineage's settings window. Also: /ql options, or right-click the minimap button."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	gear:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		self.icon:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 1)
		self:SetScript("OnUpdate", nil)
		if self.icon.SetRotation then self.icon:SetRotation(0) end
		QL.Tip():Hide()
	end)
	frame.gear = gear
	-- Side tabs: named buttons tucked into the window's outer side (the side with room), one under the
	-- other. Only the icon shows; the mouse slides one out with its name (no tooltip). Each slides inside
	-- a clipping strip that starts at the window's edge, so the tucked part is cut off, never drawn over
	-- the window (frame levels alone let its border show on the quest list). QL.PlaceSideTabs picks the
	-- side; the slide runs in each tab's OnUpdate.
	local function sideTab(name, icon, full, onClick)
		local clip = CreateFrame("Frame", nil, frame)
		clip:SetSize(160, 30)
		if clip.SetClipsChildren then pcall(clip.SetClipsChildren, clip, true) end
		local b = CreateFrame("Button", name, clip)
		b:SetSize(160, 30)
		b.clip, b.fullKey = clip, full
		b.bg = T.Fill(b, { C.card[1], C.card[2], C.card[3], 0.97 })
		T.Border(b, { C.accent[1], C.accent[2], C.accent[3], 0.7 })
		b.stripe = b:CreateTexture(nil, "ARTWORK")
		b.stripe:SetTexture(T.WHITE)
		b.stripe:SetWidth(3)
		T.Gradient(b.stripe, "VERTICAL", C.accent2, C.accent)
		T.SkinPanel(b, "button", { b.bg, b.stripe })
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\" .. icon)
		b.icon:SetSize(16, 16)
		b.icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		-- the name, faded in as the tab slides out
		b.text = T.Text(b, 12, C.text, nil, true)
		b.open = 0      -- 0 tucked .. 1 out
		b.goal = 0
		b:SetScript("OnClick", function() QL.Tip():Hide(); onClick() end)
		b:SetScript("OnEnter", function(self)
			self.goal = 1
			T.Color(self.bg, { C.accent[1], C.accent[2], C.accent[3], 0.28 })
		end)
		b:SetScript("OnLeave", function(self)
			self.goal = 0
			T.Color(self.bg, { C.card[1], C.card[2], C.card[3], 0.97 })
			QL.Tip():Hide()
		end)
		b:SetScript("OnUpdate", function(self, elapsed)
			if self.open == self.goal then return end
			local step = (elapsed or 0) / 0.22
			if self.goal > self.open then self.open = math.min(self.goal, self.open + step) else self.open = math.max(self.goal, self.open - step) end
			if QL.SlideSideTab then QL.SlideSideTab(self) end
		end)
		b:RegisterForDrag("LeftButton")
		b:SetScript("OnDragStart", function() startMove() end)
		b:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); savePoint() end)
		return b
	end
	local planner = sideTab("QuestLineagePlannerButton", "nav_chains", "Route planner",
		function()
			local w = rawget(_G, "QuestLineageFrame")
			if w and w:IsShown() and QL.DB().page == "adventure" then w:Hide(); return end
			if QL.OpenPlan then QL.OpenPlan() end
		end)
	local progress = sideTab("QuestLineageProgressButton", "nav_zones", "Zone progress",
		function() if QL.ToggleZoneProgress then QL.ToggleZoneProgress() end end)
	local dungeons = sideTab("QuestLineageDungeonsButton", "nav_dungeons", "Dungeons",
		function()
			local w = rawget(_G, "QuestLineageFrame")
			if w and w:IsShown() and QL.DB().page == "dungeons" then w:Hide(); return end
			local cur = QL.CurrentQuest and QL.CurrentQuest()
			local d = cur and QL.QuestDungeon and QL.QuestDungeon(cur)
			if QL.OpenDungeons then QL.OpenDungeons(d and d.area or nil) end
		end)
	-- every quest in your log in a window of its own (MyQuests.lua); again = close it
	local myQuests = sideTab("QuestLineageMyQuestsButton", "nav_quests", "All my quests",
		function() if QL.ToggleMyQuests then QL.ToggleMyQuests() end end)
	-- the quests around you, with how far to look (Nearby.lua)
	local nearbyTab = sideTab("QuestLineageNearbyButton", "nav_search", "Nearby quests",
		function() if QL.ToggleNearbyList then QL.ToggleNearbyList() end end)
	frame.sideTabs = { planner, progress, dungeons, myQuests, nearbyTab }
	frame.nearbyTab = nearbyTab
	-- they go and come with the window
	frame:HookScript("OnShow", function() if QL.PlaceSideTabs then pcall(QL.PlaceSideTabs) end end)
	-- the window grows and shrinks with its list: the tabs follow (only when their height changes)
	frame:HookScript("OnSizeChanged", function()
		if not (QL.PlaceSideTabs and frame:IsShown()) then return end
		local h = QL.SideTabMetrics(#frame.sideTabs)
		if h ~= frame.sideTabH then pcall(QL.PlaceSideTabs) end
	end)
	frame:HookScript("OnHide", function()
		for _, t in ipairs(frame.sideTabs) do t:Hide(); t.clip:Hide() end
	end)
	frame.plannerClip = planner.clip
	frame.progressTab = progress
	frame.dungeonsTab = dungeons
	frame.myQuestsTab = myQuests
	if QL.NewDot then QL.NewDot(myQuests, "myQuestsTab", myQuests.icon, "TOPRIGHT", 2, 2) end
	if QL.NewDot and nearbyTab then QL.NewDot(nearbyTab, "nearbyTab", nearbyTab.icon, "TOPRIGHT", 2, 2) end
	-- "NEW" on its icon (the part of the tab that always shows; WhatsNew.lua)
	if QL.NewDot then QL.NewDot(dungeons, "dungeonsTab", dungeons.icon, "TOPRIGHT", 2, 2) end
	frame.planner = planner
	-- the EN | TR tab sits just left of the gear on the same edge
	if frame.logHead and frame.logHead.lang then
		frame.logHead.lang:ClearAllPoints()
		frame.logHead.lang:SetPoint("BOTTOMRIGHT", gear, "BOTTOMLEFT", 2, 0)
		QL.RefreshLangPill()
	end
	QL.BuildZoneTab()
	local since = 0
	frame:SetScript("OnUpdate", function(self, elapsed)
		elapsed = elapsed or 0.016
		-- flashing rows fade out
		for _, r in ipairs(self.rows) do
			if r.flashT > 0 then
				r.flashT = math.max(0, r.flashT - elapsed)
				r.flash:SetAlpha(r.flashT / 1.2 * 0.35)
			end
		end
		since = since + elapsed
		if since >= 1 then since = 0; pcall(QL.RefreshCurrent) end
	end)
	frame:Hide()
end

-- A small "abandon" cross for a quest in the log: shown while the cursor is on its owner (and only
-- for quests in the log); asks before dropping it.
function QL.AbandonButton(owner, questOf)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", nil, owner)
	b:SetSize(18, 18)
	b:SetFrameLevel((owner:GetFrameLevel() or 1) + 5)
	b.bg = T.Fill(b, { 0, 0, 0, 0 })
	b.x = T.Text(b, 14, C.dim)
	b.x:SetPoint("CENTER", 0, 1)
	b.x:SetText("×")
	b:SetScript("OnClick", function() local id = questOf(); if id then QL.ConfirmAbandon(id) end end)
	b:SetScript("OnEnter", function(self)
		T.Color(self.bg, { C.danger[1], C.danger[2], C.danger[3], 0.18 })
		self.x:SetTextColor(C.danger[1], C.danger[2], C.danger[3], 1)
		QL.Tip():Hide() -- no tooltip of its own: the click asks anyway
	end)
	b:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		self.x:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
		if not (owner.IsMouseOver and owner:IsMouseOver() == true) then self:Hide() end
	end)
	b:Hide()
	local function show()
		local id = questOf()
		b:SetShown(id ~= nil and QL.Context().log[id] == true)
	end
	if owner.HookScript then
		owner:HookScript("OnEnter", show)
		owner:HookScript("OnLeave", function()
			if not (b.IsMouseOver and b:IsMouseOver() == true) then b:Hide() end
		end)
	end
	b.Refresh = show
	return b
end

-- The log list -----------------------------------------------------------------------------------------

local LOG_ROW_H = 36
-- Approximate the list height in compact rows; all rows remain scrollable.
local function logMax() return math.max(1, math.min(8, math.floor(tonumber(QL.DB().currentLogMax) or 6))) end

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

-- A logged quest's objectives for a list card: { {text, have, need, full}, ... }, the quest's own
-- objective sentence when there is nothing to count (talk to someone, bring a letter, explore;
-- shortened, so a card never stays empty) and the overall share of its counters (nil without any).
local function summary(id, ctx)
	local rows = QL.ObjectiveRows(id, ctx)
	local have, need = 0, 0
	local objs = {}
	for _, o in ipairs(rows) do
		if o.need and o.need > 0 then have = have + math.min(o.have or 0, o.need); need = need + o.need end
		local full = o.done or (o.need and o.need > 0 and (o.have or 0) >= o.need) or false
		-- the counter goes to the right of the line, so it leaves the text
		local text = (o.text or ""):gsub("[:%s]*%d+%s*/%s*%d+%s*$", "")
		if text == "" then text = o.text or "" end
		objs[#objs + 1] = { text = text, have = o.have, need = o.need, full = full }
	end
	local sentence
	if #objs == 0 then
		local say = QL.QuestObjectives(id)
		if say then
			say = say:gsub("%s+", " ")
			if #say > 160 then say = say:sub(1, 157):gsub("[\128-\191]+$", ""):gsub("[\192-\255]$", ""):gsub("%s+%S*$", "") .. "…" end
			sentence = say
		end
	end
	return objs, sentence, need > 0 and (have / need) or nil
end

-- Where a list card's quest goes on: who to see (with the zone) or the open objectives' zone, and
-- the straight-line distance. Plain text, nil when nothing is known.
local function whereLine(id, ctx, ready)
	local parts = {}
	local rows = QL.ObjectiveRows(id, ctx)
	-- "Turn in" only for a quest that is ready: one in the log with objectives the database does not
	-- know is not a hand-in (its objective lines below are the quest's own)
	if ready then
		local who = QL.QuestFinisher(id)
		if who then
			local zone = QL.QuestPlace(who.kind, who.id)
			parts[#parts + 1] = (zone and (zone .. " · ") or "") .. L("Turn in: ") .. who.name -- the zone leads: a long line is cut at its end
		end
	else
		for _, o in ipairs(rows) do
			local t = not o.done and o.task or nil
			local kind = t and ((t.npc and "npc") or (t.kind == "object" and "object")) or nil
			local zone = kind and QL.QuestPlace(kind, t.npc or t.id)
			if zone then parts[#parts + 1] = zone; break end
		end
	end
	local d = QL.DistanceText and QL.DistanceText(id, ctx)
	if d then parts[#parts + 1] = d end
	if #parts == 0 then return nil end
	return table.concat(parts, "  ·  ")
end

-- One objective line on a list card: a ring (open) or a filled disc (done), the text, the counter
-- on the right and a thin bar under a counted objective.
local function objLine(r, i)
	local T, C = QL.Theme, QL.Theme.HUD
	local o = r.objs[i]
	if o then return o end
	o = CreateFrame("Frame", nil, r)
	o.dot = o:CreateTexture(nil, "ARTWORK")
	o.dot:SetSize(7, 7)
	o.dot:SetPoint("TOPLEFT", 0, -3)
	o.text = T.Text(o, 11, C.text)
	if o.text.SetWordWrap then o.text:SetWordWrap(true) end
	o.text:SetJustifyV("TOP")
	o.text:SetPoint("TOPLEFT", 13, 0)
	o.count = T.Text(o, 11, C.text, nil, true)
	o.count:SetPoint("TOPRIGHT", 0, 0)
	o.count:SetJustifyH("RIGHT")
	o.bar = T.Bar(o, 2)
	o.bar:SetPoint("BOTTOMLEFT", 13, 1)
	o.bar:SetPoint("BOTTOMRIGHT", 0, 1)
	r.objs[i] = o
	return o
end

-- Lays out one objective line at y (from the card's top) and returns its height.
local function drawObj(r, i, data, y, width, plain)
	local T, C = QL.Theme, QL.Theme.HUD
	local g = T.STATUS.done
	local o = objLine(r, i)
	o:ClearAllPoints()
	o:SetPoint("TOPLEFT", r, "TOPLEFT", plain and 26 or 34, y)
	o:SetPoint("RIGHT", r, "RIGHT", -18, 0)
	o.text:ClearAllPoints()
	o.text:SetPoint("TOPLEFT", plain and 0 or 13, 0)
	-- the simple look (currentLogStyle "simple"): "- Boar Ribs: 2/5" as the game's tracker writes it,
	-- grey once done; no dot, counter column or bar
	if plain then
		o.dot:Hide(); o.bar:Hide(); o.count:SetText("")
		local counted = data.need and data.need > 1
		local text = "- " .. (data.text or "") .. (counted and (": %d/%d"):format(math.min(data.have or 0, data.need), data.need) or "")
		local c = data.full and C.dim or { 0.86, 0.86, 0.86 }
		o.text:SetTextColor(c[1], c[2], c[3], 1)
		o.text:SetText(text)
		o.text:SetWidth(math.max(40, width + 8))
		local h = math.max(12, o.text:GetStringHeight() or 12) + 2
		o:SetHeight(h)
		o:Show()
		return h
	end
	o.dot:Show()
	if data.full then
		o.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
		o.dot:SetVertexColor(g[1], g[2], g[3], 1)
		o.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	else
		o.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
		o.dot:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		o.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
	end
	o.text:SetText(data.text)
	local counted = data.need and data.need > 0
	if counted and data.need > 1 then
		o.count:SetText(("%d/%d"):format(math.min(data.have or 0, data.need), data.need))
	elseif data.full then
		o.count:SetText("✓")
	else
		o.count:SetText("")
	end
	local cc = data.full and g or C.accent
	o.count:SetTextColor(cc[1], cc[2], cc[3], 1)
	local cw = (o.count:GetText() or "") ~= "" and 40 or 0
	o.text:SetWidth(math.max(40, width - 13 - cw))
	local th = math.max(12, o.text:GetStringHeight() or 12)
	local h = th + 3
	if counted and data.need > 1 and not data.full then
		o.bar:Show()
		o.bar:SetValue((data.have or 0) / data.need)
		h = h + 4
	else
		o.bar:Hide()
	end
	o:SetHeight(h)
	o:Show()
	return h
end

-- Whether a list row shows its objectives: each quest can be folded on its own (logFolded[id]),
-- else the list's default (logObjectives, switched for all from the header).
function QL.LogObjectivesOpen(id)
	local over = type(QL.DB().logFolded) == "table" and QL.DB().logFolded[id]
	if over ~= nil then return not over end
	return QL.DB().logObjectives ~= false
end

function QL.ToggleLogObjectives(id)
	local db = QL.DB()
	if id then
		local map = type(db.logFolded) == "table" and db.logFolded or {}
		map[id] = QL.LogObjectivesOpen(id) -- open -> folded, folded -> open
		db.logFolded = map
	else
		-- every quest: the default flips and single choices are forgotten
		db.logObjectives = not (db.logObjectives ~= false)
		db.logFolded = {}
	end
	pcall(QL.RefreshCurrent)
end

-- A small "–" / "+" button (minimise / show) in the list's look.
local function foldButton(parent, onClick)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(18, 16)
	b:SetFrameLevel((parent:GetFrameLevel() or 1) + 5)
	b.bg = T.Fill(b, { 0, 0, 0, 0 })
	b.text = T.Text(b, 13, C.muted, nil, true)
	b.text:SetPoint("CENTER", 0, 1)
	b.text:SetJustifyH("CENTER")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover); self.text:SetTextColor(unpack(C.text)) end)
	b:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); self.text:SetTextColor(unpack(C.muted)) end)
	return b
end

-- Zone headings of the list: the log's quests under their game header, your zone's group first,
-- then by name; inside a group the order the list already has. -> { {name, ids, here}, ... }
function QL.LogZoneGroups(ids, ctx)
	local here = QL.PlayerZone and select(3, QL.PlayerZone()) or nil
	local byName, groups = {}, {}
	for _, id in ipairs(ids) do
		local name = QL.QuestGroupName and QL.QuestGroupName(id, ctx) or L("Other")
		local g = byName[name]
		if not g then
			g = { name = name, ids = {}, here = here ~= nil and name == here }
			byName[name] = g
			groups[#groups + 1] = g
		end
		g.ids[#g.ids + 1] = id
	end
	-- by distance (setting currentLogZoneSort): a group's distance = its nearest quest on this map;
	-- groups with no known distance follow, by name. Taken when the list is drawn.
	if QL.DB().currentLogZoneSort ~= "name" and QL.QuestDistance then
		for _, g in ipairs(groups) do
			for _, id in ipairs(g.ids) do
				local d = QL.QuestDistance(id, ctx)
				if d and (not g.dist or d < g.dist) then g.dist = d end
			end
		end
	end
	table.sort(groups, function(a, b)
		if a.here ~= b.here then return a.here end
		if a.dist ~= b.dist then
			if not a.dist then return false end
			if not b.dist then return true end
			return a.dist < b.dist
		end
		return a.name < b.name
	end)
	return groups
end

local LOG_ITEM = 22
local function logRow(i)
	local T, C = QL.Theme, QL.Theme.HUD
	local r = frame.logRows[i]
	if r then return r end
	r = CreateFrame("Button", nil, frame.logScroll.child)
	r:SetHeight(LOG_ROW_H)
	-- a card: soft ground, a hairline on top, the quest's colour as an edge on the left
	r.card = T.Fill(r, { C.card[1], C.card[2], C.card[3], 0.55 * (QL.CurrentAlpha and QL.CurrentAlpha() or 1) })
	r.card:ClearAllPoints(); r.card:SetPoint("TOPLEFT", 6, -2); r.card:SetPoint("BOTTOMRIGHT", -6, 2)
	r.shine = r:CreateTexture(nil, "BACKGROUND", nil, 1)
	r.shine:SetTexture(T.WHITE)
	r.shine:SetPoint("TOPLEFT", r.card, "TOPLEFT"); r.shine:SetPoint("TOPRIGHT", r.card, "TOPRIGHT")
	r.shine:SetHeight(18)
	T.Gradient(r.shine, "VERTICAL", { 1, 1, 1, 0 }, { 1, 1, 1, 0.035 })
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetPoint("TOPLEFT", r.card, "TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT", r.card, "BOTTOMLEFT")
	r.edge:SetWidth(2)
	r.bg = T.Fill(r, { 0, 0, 0, 0 }, "BACKGROUND", 2)
	r.bg:ClearAllPoints(); r.bg:SetAllPoints(r.card)
	r.objs = {}
	-- where to go next: a pin and one line
	r.pin = r:CreateTexture(nil, "ARTWORK")
	r.pin:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\nav_zones")
	r.pin:SetSize(11, 11)
	r.where = T.Text(r, 10, C.dim)
	r.where:SetPoint("LEFT", r.pin, "RIGHT", 4, 0)
	r.where:SetPoint("RIGHT", r, "RIGHT", -18, 0)
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 30, -8) -- the abandon cross sits before it
	r.title:SetPoint("RIGHT", r, "RIGHT", -80, 0)
	r.right = T.Text(r, 11, C.muted, nil, true)
	r.right:SetPoint("TOPRIGHT", -30, -9) -- the minimise button sits to its right
	r.right:SetJustifyH("RIGHT")
	r.sub = T.Text(r, 10, C.muted)
	if r.sub.SetWordWrap then r.sub:SetWordWrap(true) end
	r.sub:SetJustifyV("TOP")
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -2)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -18, 0)
	r.bar = T.Bar(r, 2)
	r.bar:SetPoint("BOTTOMLEFT", r.card, "BOTTOMLEFT", 2, 0)
	r.bar:SetPoint("BOTTOMRIGHT", r.card, "BOTTOMRIGHT", 0, 0)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		if button == "RightButton" then QL.Open(self.questId); return end
		local shift = IsShiftKeyDown and IsShiftKeyDown()
		-- a click on any quest of the list opens its information window; the objectives still fold
		-- with the row's "–/+"
		if not shift and QL.ShowQuestPreview and self.questId then
			QL.ShowQuestPreview({ self.questId }, self.questId)
			return
		end
		if self.routeCompleted then return end
		if shift then
			-- on the Route filter: make it the route's next stop, and the arrow follows it either way
			-- (pointing at the next stop also brings an off-route arrow back to the route)
			-- the id first: the move redraws the list and this row may then hold another quest
			local id = self.questId
			if self.routeEditing and QL.MoveRouteQuest then QL.MoveRouteQuest(id, 0, true) end
			if QL.SetArrowTarget then pcall(QL.SetArrowTarget, id) end
		else
			QL.ToggleLogObjectives(self.questId)
		end
	end)
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		QL.FillQuestTooltip(tip, self.questId)
		if self.routeCompleted then
			tip:AddLine(L('Completed'), 0.6, 0.6, 0.6)
			tip:AddLine(L("Click: quest information"), 0.5, 0.5, 0.5)
		elseif QL.RouteActive and QL.RouteActive() then
			local stop = QL.RouteStop and QL.RouteStop(self.questId)
			tip:AddLine(L(stop and "In the route" or "Off route"), 0.7, 0.7, 0.7)
			tip:AddLine(L((self.routeEditing or stop) and "Click: quest information · Shift-click: make next and point the arrow · Right-click: open in the window" or "Click: quest information · Shift-click: point arrow"), 0.5, 0.5, 0.5)
		else
			tip:AddLine(L("Click: quest information · Shift-click: point arrow"), 0.5, 0.5, 0.5)
		end
		tip:Show()
	end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	-- abandon this quest: a cross that shows while the cursor is on the row (after its scripts)
	r.drop = QL.AbandonButton(r, function() return not r.routeEditing and not r.routeCompleted and r.questId or nil end)
	r.drop:SetPoint("TOPLEFT", 10, -5)
	-- This control edits the route only; the quest remains in the quest log.
	r.removeRoute = CreateFrame("Button", nil, r)
	r.removeRoute:SetSize(20, 20)
	r.removeRoute:SetPoint("TOPLEFT", 8, -4)
	r.removeRoute:SetFrameLevel((r:GetFrameLevel() or 1) + 2)
	r.removeRoute.text = T.Text(r.removeRoute, 14, C.accent, nil, true)
	r.removeRoute.text:SetPoint("CENTER")
	r.removeRoute.text:SetText("×")
	r.removeRoute:SetScript("OnClick", function()
		local id = r.questId
		if QL.RemoveRouteQuest and QL.RemoveRouteQuest(id) then
			-- the quest leaves My adventure's plan as well (it stays in the log)
			if QL.AdventureRemoveQuest then QL.AdventureRemoveQuest(id) end
		end
	end)
	r.removeRoute:SetScript("OnEnter", function(self)
		self.text:SetTextColor(unpack(C.text))
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(L("Remove from route"), 1, 1, 1)
		tip:AddLine(L("The quest stays in your log."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	r.removeRoute:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(C.accent)); QL.Tip():Hide() end)
	r.removeRoute:Hide()
	local function moveButton(label, offset, description)
		local b = CreateFrame("Button", nil, r)
		b:SetSize(18, 18)
		b:SetFrameLevel((r:GetFrameLevel() or 1) + 4)
		b.text = T.Text(b, 12, C.accent, nil, true)
		b.text:SetPoint("CENTER")
		b.text:SetText(label)
		b:SetScript("OnClick", function() if QL.MoveRouteQuest then QL.MoveRouteQuest(r.questId, offset) end end)
		b:SetScript("OnEnter", function(self)
			self.text:SetTextColor(unpack(C.text))
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_SIDE", frame); tip:AddLine(L(description), 1, 1, 1); tip:Show()
		end)
		b:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(C.accent)); QL.Tip():Hide() end)
		b:Hide()
		return b
	end
	r.moveUp = moveButton("↑", -1, "Move earlier in route")
	r.moveUp:SetPoint("TOPRIGHT", -53, -6)
	r.moveDown = moveButton("↓", 1, "Move later in route")
	r.moveDown:SetPoint("TOPRIGHT", -33, -6)
	-- minimise: hide or show this quest's objectives
	r.fold = foldButton(r, function() if r.questId then QL.ToggleLogObjectives(r.questId) end end)
	r.fold:SetPoint("TOPRIGHT", -10, -6)
	-- a quest to hand in: its place on the world map, and the way drawn there (set under the where line)
	local function turnButton(label, tip1, tip2, action)
		local b = CreateFrame("Button", nil, r)
		b:SetSize(34, 14)
		b:SetFrameLevel((r:GetFrameLevel() or 1) + 4)
		b.text = T.Text(b, 10, C.accent, nil, true)
		b.text:SetPoint("CENTER")
		b.text:SetText(L(label))
		b:SetScript("OnClick", function() if r.questId then action(r.questId) end end)
		b:SetScript("OnEnter", function(self)
			self.text:SetTextColor(unpack(C.text))
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_SIDE", frame)
			tip:AddLine(L(tip1), 1, 1, 1); tip:AddLine(L(tip2), 0.7, 0.7, 0.7, true); tip:Show()
		end)
		b:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(C.accent)); QL.Tip():Hide() end)
		b:Hide()
		return b
	end
	r.turnMap = turnButton("Map", "Show the turn-in on the world map", "Opens the world map there and sets the way mark.", function(id)
		if QL.ShowQuestOnMap then QL.ShowQuestOnMap(id, "turnin") end
	end)
	r.turnWay = turnButton("Way", "Draw the way to the turn-in on the map and point the arrow", "The line is drawn on the world map and the minimap.", function(id)
		if QL.SetArrowTarget then pcall(QL.SetArrowTarget, id) end
	end)
	-- where the quest's item goes (a secure button over it, QL.SyncLogItems): an empty frame
	r.itemSlot = CreateFrame("Frame", nil, r)
	r.itemSlot:SetSize(LOG_ITEM, LOG_ITEM)
	-- dragging a row moves the window
	r:RegisterForDrag("LeftButton")
	r:SetScript("OnDragStart", function() startMove() end)
	r:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); savePoint() end)
	frame.logRows[i] = r
	return r
end

-- The quests' items in the list: secure item buttons (as QuestActions.lua's) over each row's
-- itemSlot. They sit on UIParent, placed by screen position, never anchored to the rows: a secure
-- frame anchored to the list would make the list protected, and the list is redrawn in combat. So
-- they are placed, filled and shown only out of combat (QL.SyncLogItems after every refresh, scroll,
-- drag and on PLAYER_REGEN_ENABLED); in combat they keep their place until the fight ends.
do
	local pool, pending = {}, false
	local MAX = 8
	local function fighting() return InCombatLockdown and InCombatLockdown() end
	local function button(i)
		if pool[i] then return pool[i] end
		local T, C = QL.Theme, QL.Theme.HUD
		local ok, b = pcall(CreateFrame, "Button", "QuestLineageLogItem" .. i, UIParent, "SecureActionButtonTemplate")
		if not ok or not b then return nil end
		b:SetSize(LOG_ITEM, LOG_ITEM)
		if not pcall(b.RegisterForClicks, b, "AnyUp", "AnyDown") then pcall(b.RegisterForClicks, b, "AnyUp") end
		b:SetAttribute("type", "item")
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		T.Border(b, C.line)
		b.count = T.Text(b, 9, C.text, "OVERLAY", true)
		b.count:SetPoint("BOTTOMRIGHT", 1, -1)
		if b.count.SetShadowOffset then b.count:SetShadowOffset(1, -1) end
		b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
		if b.cd then b.cd:SetAllPoints() end
		-- items are the game's: its own tooltip draws them
		b:SetScript("OnEnter", function(self)
			if not (self.item and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			pcall(GameTooltip.SetItemByID, GameTooltip, self.item)
			GameTooltip:AddLine(L("Click: use it"), 0.24, 0.84, 0.78)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		b:Hide()
		pool[i] = b
		return b
	end
	local function counts(b)
		local n = (GetItemCount and tonumber((GetItemCount(b.item)))) or 0
		b.count:SetText(n > 1 and tostring(n) or "")
		local ok, start, dur = pcall(function()
			if GetItemCooldown then return GetItemCooldown(b.item) end
			if C_Container and C_Container.GetItemCooldown then return C_Container.GetItemCooldown(b.item) end
		end)
		if ok and b.cd and b.cd.SetCooldown and type(start) == "number" and type(dur) == "number" then pcall(b.cd.SetCooldown, b.cd, start, dur) end
	end

	function QL.HideLogItems()
		if fighting() then pending = true; return end
		for _, b in ipairs(pool) do b.item = nil; b:SetAttribute("item", nil); b:Hide() end
	end

	-- -> how many buttons show
	function QL.SyncLogItems()
		if not frame then return 0 end
		if fighting() then pending = true; return 0 end
		pending = false
		local used = 0
		local sf = frame.logScroll
		local ui = UIParent
		local uiScale = ui and ui.GetEffectiveScale and tonumber(ui:GetEffectiveScale()) or 1
		if uiScale <= 0 then uiScale = 1 end
		local top, bottom = sf and sf:GetTop(), sf and sf:GetBottom()
		if frame:IsVisible() and sf and sf:IsVisible() and type(top) == "number" and type(bottom) == "number" then
			for _, r in ipairs(frame.logRows) do
				if used >= MAX then break end
				if r.useItem and r:IsVisible() then
					local x, y = r.itemSlot:GetCenter()
					local half = LOG_ITEM / 2
					-- only what the list shows: a row scrolled out of view gets none
					if type(x) == "number" and type(y) == "number" and y + half <= top + 0.5 and y - half >= bottom - 0.5 then
						local b = button(used + 1)
						if b then
							used = used + 1
							local k = (tonumber(r.itemSlot:GetEffectiveScale()) or uiScale) / uiScale
							b:SetScale(k)
							b:ClearAllPoints()
							b:SetPoint("CENTER", ui, "BOTTOMLEFT", x, y)
							b:SetFrameStrata(frame:GetFrameStrata() or "MEDIUM")
							b:SetFrameLevel((tonumber(frame:GetFrameLevel()) or 1) + 40)
							b.item, b.questId = r.useItem, r.questId
							b:SetAttribute("item", "item:" .. r.useItem)
							b.icon:SetTexture(QL.ItemIcon and QL.ItemIcon(r.useItem) or "Interface\\Icons\\INV_Misc_QuestionMark")
							counts(b)
							b:Show()
						end
					end
				end
			end
		end
		for i = used + 1, #pool do pool[i].item = nil; pool[i]:SetAttribute("item", nil); pool[i]:Hide() end
		QL.logItemsShown = used
		return used
	end
	QL.Event("PLAYER_REGEN_ENABLED", function() if pending then QL.SyncLogItems() end end)
	QL.Event("BAG_UPDATE_COOLDOWN", function() for _, b in ipairs(pool) do if b.item then counts(b) end end end)
	QL.Event("BAG_UPDATE_DELAYED", function() if frame and frame:IsShown() then QL.RefreshCurrent() end end)
end

-- Filters for the list (setting currentLogFilter): every quest, the quests of the zone you are
-- in (their own zone or their givers'), your class's quests, chain quests.
local LOG_FILTERS = {
	{ id = "all", label = "All" },
	{ id = "zone", label = "Zone" },
	{ id = "class", label = "Class" },
	{ id = "chain", label = "Chain" },
}

local function asSet(list)
	local set = {}
	for _, id in ipairs(list or {}) do set[id] = true end
	return set
end

-- ids split by filter: { all = ids, zone = {...}, class = {...}, chain = {...} }
function QL.FilterLogQuests(ids, ctx)
	local out = { all = ids, zone = {}, class = {}, chain = {} }
	local area = QL.PlayerZone and QL.PlayerZone()
	local zone = asSet(area and QL.ZoneQuests(area))
	local class = asSet(ctx.classFlag and QL.ClassQuests(ctx.classFlag))
	for _, id in ipairs(ids) do
		if zone[id] then out.zone[#out.zone + 1] = id end
		if class[id] then out.class[#out.class + 1] = id end
		if QL.ChainSummary(id, ctx) then out.chain[#out.chain + 1] = id end
	end
	return out
end

local function chip(i, pool)
	local T, C = QL.Theme, QL.Theme.HUD
	pool = pool or frame.logChips
	local b = pool[i]
	if b then return b end
	b = CreateFrame("Button", nil, frame)
	b:SetHeight(20)
	b.bg = T.Fill(b, { 0, 0, 0, 0 })
	b.text = T.Text(b, 10, C.muted, nil, true)
	b.text:SetPoint("CENTER", 0, 1)
	b.text:SetJustifyH("CENTER")
	b.under = b:CreateTexture(nil, "OVERLAY")
	b.under:SetTexture(T.WHITE)
	b.under:SetPoint("BOTTOMLEFT", 4, 0); b.under:SetPoint("BOTTOMRIGHT", -4, 0)
	b.under:SetHeight(2)
	T.Color(b.under, C.accent)
	b:SetScript("OnClick", function(self) frame.logScroll:SetVerticalScroll(0); QL.Set("currentLogFilter", self.filter) end)
	b:SetScript("OnEnter", function(self) if not self.active then T.Color(self.bg, C.rowHover) end end)
	b:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function() startMove() end)
	b:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); savePoint() end)
	pool[i] = b
	return b
end

-- Two tabs, Quests | Route (setting currentLogFilter is "route" on the second, else one of the
-- quest filters; the last quest filter is kept in currentLogLast), and under Quests the small
-- filters All / Zone / Class / Chain.
local function drawChips(y, groups, filter)
	local T, C = QL.Theme, QL.Theme.HUD
	local db = QL.DB()
	local onRoute = filter == "route"
	if not onRoute then db.currentLogLast = filter end
	local last = (db.currentLogLast and groups[db.currentLogLast] and db.currentLogLast ~= "route") and db.currentLogLast or "all"
	local half = math.max(60, math.floor(((frame:GetWidth() or W) - 20 - 4) / 2))
	local tabs = { { id = last, label = "Quests", n = #groups.all, active = not onRoute },
		{ id = "route", label = "Route", n = #groups.route, active = onRoute } }
	for i, t in ipairs(tabs) do
		local b = chip(i, frame.logTabs)
		b.filter = t.id
		b.active = t.active
		b:SetHeight(22)
		b.text:SetText(L(t.label) .. " " .. (b.active and T.Hex(C.text) or T.Hex(C.dim)) .. t.n .. "|r")
		b.text:SetTextColor(unpack(b.active and C.accent or C.muted))
		local skinned = T.PaintTextButton(b, b.text, { b.bg })
		b.under:SetShown(b.active and not skinned)
		b:SetWidth(half)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 10 + (i - 1) * (half + 4), y)
		b:Show()
	end
	y = y - 28
	if onRoute then return y end
	local x = 10
	for i, f in ipairs(LOG_FILTERS) do
		local b = chip(i)
		b.filter = f.id
		b.active = f.id == filter
		local n = #groups[f.id]
		b.text:SetText(L(f.label) .. " " .. (b.active and T.Hex(C.text) or T.Hex(C.dim)) .. n .. "|r")
		b.text:SetTextColor(unpack(b.active and C.accent or (n > 0 and C.muted or C.dim)))
		-- the Blizzard theme: a red game button, pressed while chosen
		local skinned = T.PaintTextButton(b, b.text, { b.bg })
		b.under:SetShown(b.active and not skinned)
		b:SetWidth(math.max(44, (b.text:GetStringWidth() or 40) + (skinned and 24 or 16)))
		if x > 10 and x + b:GetWidth() > (frame:GetWidth() or W) - 10 then
			x, y = 10, y - 24
		end
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", x, y)
		b:Show()
		x = x + (b:GetWidth() or 50) + 2
	end
	return y - 24
end

-- The list header's EN | TR pill: the language in use lit, TR dimmed while WoWTR is missing.
function QL.RefreshLangPill()
	local lang = frame and frame.logHead and frame.logHead.lang
	if not lang then return end
	local C = QL.Theme.HUD
	local tr = QL.UseTurkish()
	for i, b in ipairs(lang.halves) do
		b.on = (b.code == "tr") == tr
		local c = b.on and C.accent or (b.code == "tr" and not QL.HasWoWTR() and C.dim or C.muted)
		-- the Blizzard theme: the language in use is the pressed button, in white; the other in gold
		b.active = b.on
		QL.Theme.RefreshSkin(b)
		if b.qlSkin then
			local g = QL.Theme.SKIN_GOLD
			c = b.on and { 1, 1, 1 } or ((b.code == "tr" and not QL.HasWoWTR()) and C.dim or g)
		end
		b.text:SetTextColor(c[1], c[2], c[3], 1)
		if b.on then
			lang.lit:ClearAllPoints()
			lang.lit:SetPoint("LEFT", (i - 1) * 26 + 1, 0)
		end
	end
end

local function routeLabels()
	local info = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	if not info or type(info.order) ~= "table" or #info.order == 0 then return nil end
	local positions = {}
	local start = tonumber(info.index) or 1
	for i, id in ipairs(info.order) do positions[id] = start + i - 1 end
	return positions, tonumber(info.total) or #info.order, info.order
end

local function routeText(positions, total, id)
	if not positions then return nil end
	local pos = positions[id]
	return pos and L("Route %d/%d"):format(pos, total) or L("Off route")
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
	id = id or (frame and frame.questId)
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
		QL.ToggleWindow()
	elseif QL.RenderWindow then
		QL.RenderWindow(false)
	end
end

function guideLine(parent)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(17)
	b.head = T.Text(b, 10, C.accent, nil, true)
	b.head:SetPoint("LEFT", 0, 0)
	b.text = T.Text(b, 11, C.text)
	b.text:SetPoint("LEFT", b.head, "RIGHT", 6, 0)
	b.text:SetPoint("RIGHT", b, "RIGHT", 0, 0)
	b:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(C.text)); QL.Tip():Hide() end)
	b:Hide()
	return b
end

-- a quest under a guide heading: its full title (cut only at the window's edge), a distance or route
-- stop on the right; click = make it current (the arrow), right-click = open it
function guideItem(parent)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(16)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.side = T.Text(b, 10, C.dim)
	b.side:SetPoint("RIGHT", 0, 0)
	b.side:SetJustifyH("RIGHT")
	b.text = T.Text(b, 11, C.text)
	b.text:SetPoint("LEFT", 10, 0)
	b.text:SetPoint("RIGHT", b.side, "LEFT", -6, 0)
	b.text:SetJustifyH("LEFT")
	if b.text.SetWordWrap then b.text:SetWordWrap(false) end
	b:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then QL.Open(self.questId); return end
		if QL.SetArrowTarget then pcall(QL.SetArrowTarget, self.questId) end
	end)
	b:SetScript("OnEnter", function(self)
		self.text:SetTextColor(unpack(C.accent))
		if not self.questId then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		QL.FillQuestTooltip(tip, self.questId)
		if self.note then tip:AddLine(self.note, 0.6, 0.62, 0.68, true) end
		tip:AddLine(L("Click: make current · Right-click: open"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	b:SetScript("OnLeave", function(self) self.text:SetTextColor(unpack(C.text)); QL.Tip():Hide() end)
	b:Hide()
	return b
end

function drawGuide(y, ctx, id)
	local T, C = QL.Theme, QL.Theme.HUD
	local g = frame.guide
	-- setting currentGuide (off by default): ALSO HERE / NEXT and the Postpone | Plan buttons;
	-- Back to route (while off the route) and the ROUTE END card stay either way
	local show = QL.DB().currentGuide == true
	local steps = show and QL.GuideSteps(id, ctx) or { together = {}, after = nil }
	g.steps = steps
	local x0 = 14
	local used = 0
	local function item(qid, side, note)
		used = used + 1
		local r = g.items[used]
		if not r then return end
		r.questId, r.note = qid, note
		r.text:SetText(QL.QuestTitle(qid))
		r.side:SetText(side or "")
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", x0, y); r:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
		r:Show()
		y = y - 16
	end
	g.together:ClearAllPoints()
	if #steps.together > 0 then
		g.together.head:SetText(L("ALSO HERE"))
		g.together.text:SetText("")
		g.together:SetPoint("TOPLEFT", x0, y); g.together:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
		g.together:Show()
		y = y - 16
		for _, t in ipairs(steps.together) do
			item(t.id, "~" .. QL.FormatDistance(t.dist), L("Their quest spots lie within about 150 yards of this one (straight line)."))
		end
		y = y - 2
	else
		g.together:Hide()
	end
	g.after:ClearAllPoints()
	if steps.after then
		local a = steps.after
		local side
		if a.reason == "route" then
			local stop = QL.RouteStop and QL.RouteStop(a.id)
			local info = QL.RouteInfo and QL.RouteInfo()
			if stop and info then side = L("Route %d/%d"):format((info.index or 1) + stop - 1, info.total or 0) end
		elseif a.dist then
			side = "~" .. QL.FormatDistance(a.dist)
		end
		g.after.head:SetText(L("NEXT"))
		g.after.text:SetText("")
		g.after:SetPoint("TOPLEFT", x0, y); g.after:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
		g.after:Show()
		y = y - 16
		item(a.id, side, L(a.reason == "route" and "The next stop of your route." or "The nearest of your other quests (straight-line estimate)."))
		y = y - 2
	else
		g.after:Hide()
	end
	for i = used + 1, #g.items do g.items[i]:Hide(); g.items[i].questId = nil end
	-- actions: put this step aside, open the plan
	g.postpone:SetLabel(L("Postpone"))
	g.plan:SetLabel(L("Plan"))
	if not show then
		g.postpone:Hide(); g.plan:Hide()
		g.resume:ClearAllPoints()
		if QL.RouteOff and QL.RouteOff() then
			g.resume:SetLabel(L("Back to route"))
			if g.resume.SetActive then g.resume:SetActive(true) end
			g.resume:SetWidth(W - 28)
			g.resume:SetPoint("TOPLEFT", x0, y - 3)
			g.resume:Show()
			y = y - 3 - 22 - 6
		else
			g.resume:Hide()
		end
	end
	local canPostpone = steps.after ~= nil
	if show then
	g.postpone:SetEnabled(canPostpone)
	g.postpone:SetAlpha(canPostpone and 1 or 0.45)
	g.postpone:ClearAllPoints()
	g.postpone:SetPoint("TOPLEFT", x0, y - 3)
	g.plan:ClearAllPoints()
	g.plan:SetPoint("LEFT", g.postpone, "RIGHT", 6, 0)
	g.postpone:Show(); g.plan:Show()
	g.resume:ClearAllPoints()
	if QL.RouteOff and QL.RouteOff() then
		-- three buttons share the row inside the window (W - 2 x 14 margin - 2 x 6 gap)
		local bw = math.floor((W - 28 - 12) / 3)
		g.postpone:SetWidth(bw); g.plan:SetWidth(bw); g.resume:SetWidth(bw)
		g.resume:SetLabel(L("Back to route"))
		if g.resume.SetActive then g.resume:SetActive(true) end -- lit, so it is seen
		g.resume:SetPoint("LEFT", g.plan, "RIGHT", 6, 0)
		g.resume:Show()
	else
		g.postpone:SetWidth(92); g.plan:SetWidth(92)
		g.resume:Hide()
	end
	y = y - 3 - 22 - 6
	end
	-- where the route leaves you: level and XP when its quests are done (an estimate)
	local info = QL.DB().routeForecast ~= false and QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	if info and info.order and #info.order > 0 then
		g.forecast = g.forecast or QL.ForecastCard(frame, true)
		local f = QL.QuestsForecast(info.order, ctx)
		local earned, extra = 0, nil
		for _, done in ipairs(QL.RouteCompleted and QL.RouteCompleted() or {}) do earned = earned + (QL.QuestXP(done) or 0) end
		if earned > 0 then extra = L("Earned on this route so far: about %s XP."):format(QL.FormatNumber(earned)) end
		g.forecast:ClearAllPoints()
		g.forecast:SetPoint("TOPLEFT", x0, y); g.forecast:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
		g.forecast:Set(f, L("ROUTE END") .. "  ·  " .. L("%d quests"):format(f.count), extra)
		if g.forecast:IsShown() then y = y - 46 - 6 end
	elseif g.forecast then
		g.forecast:Hide()
	end
	return y
end

function hideGuide()
	local g = frame and frame.guide
	if not g then return end
	for _, r in ipairs(g.items or {}) do r:Hide() end
	g.together:Hide(); g.after:Hide(); g.postpone:Hide(); g.plan:Hide(); g.resume:Hide()
	if g.forecast then g.forecast:Hide() end
end

local function drawLog(y, ctx, currentId)
	local T, C = QL.Theme, QL.Theme.HUD
	local ids = QL.LogQuests(ctx, currentId)
	local positions, total, routeOrder = routeLabels()
	local completed = QL.RouteCompleted and QL.RouteCompleted() or {}
	local completedSet = {}
	for _, id in ipairs(completed) do completedSet[id] = true end
	if positions then
		local original = {}
		for i, id in ipairs(ids) do original[id] = i end
		table.sort(ids, function(a, b)
			local pa, pb = positions[a], positions[b]
			if pa and pb then return pa < pb end
			if pa or pb then return pa ~= nil end
			return original[a] < original[b]
		end)
	end
	local head = frame.logHead
	for _, r in ipairs(frame.logRows) do r:Hide() end
	for _, b in ipairs(frame.logChips) do b:Hide() end
	for _, b in ipairs(frame.logTabs) do b:Hide() end
	frame.logMore:Hide()
	frame.logScroll:Hide()
	if frame.routesBtn then frame.routesBtn:Hide() end
	if frame.recalcBtn then frame.recalcBtn:Hide() end
	if #ids == 0 and not routeOrder and #completed == 0 then head:Hide(); return y end
	head:ClearAllPoints()
	head:SetPoint("TOPLEFT", 0, y)
	head:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	local folded = QL.DB().currentLogCollapsed
	head.text:SetText(L("QUESTS") .. "  " .. T.Hex(C.muted) .. #ids .. "|r")
	T.FoldGlyph(head, head.fold, not folded)
	head.all:SetShown(not folded)
	head.all.text:SetText((QL.DB().logObjectives ~= false) and L("– objectives") or L("+ objectives"))
	local allSkin = T.PaintTextButton(head.all, head.all.text, nil)
	if not allSkin then head.all.text:SetTextColor(unpack(C.muted)) end
	head.all.text:ClearAllPoints()
	if allSkin then
		head.all:SetSize((head.all.text:GetStringWidth() or 70) + 24, 18)
		head.all.text:SetPoint("CENTER", 0, 0)
	else
		head.all:SetSize(90, 18)
		head.all.text:SetPoint("RIGHT", 0, 0)
	end
	QL.RefreshLangPill()
	head:Show()
	y = y - 26
	if folded then return y end
	local filter = QL.DB().currentLogFilter or "all"
	local groups = QL.FilterLogQuests(ids, ctx)
	groups.route = {}
	for _, id in ipairs(routeOrder or {}) do groups.route[#groups.route + 1] = id end
	for _, id in ipairs(completed) do if not (positions and positions[id]) then groups.route[#groups.route + 1] = id end end
	local activeRouteCount = #(routeOrder or {})
	if not groups[filter] then filter = "all" end
	y = drawChips(y, groups, filter)
	-- on the Route filter: "My routes (n)", the running and the waiting routes
	local rb = frame.routesBtn
	if not rb then
		rb = CreateFrame("Button", nil, frame)
		rb:SetHeight(18)
		rb.text = T.Text(rb, 10, C.accent, nil, true)
		rb.text:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
		rb.text:SetJustifyH("RIGHT")
		rb:SetScript("OnClick", function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end)
		rb:SetScript("OnEnter", function(self)
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_TOP")
			tip:AddLine(L("Your routes: the running one and those waiting. Continue, keep waiting, stop or delete."), 1, 1, 1, true)
			tip:Show()
		end)
		rb:SetScript("OnLeave", function() QL.Tip():Hide() end)
		frame.routesBtn = rb
	end
	-- "Recalculate": the running route in its best order from here (QL.RecalculateRoute)
	local rc = frame.recalcBtn
	if not rc then
		rc = CreateFrame("Button", "QuestLineageRecalcButton", frame)
		rc:SetHeight(18)
		rc.text = T.Text(rc, 10, C.muted, nil, true)
		rc.text:SetPoint("RIGHT", rc, "RIGHT", 0, 0)
		rc.text:SetJustifyH("RIGHT")
		rc:SetScript("OnClick", function()
			QL.Tip():Hide()
			if QL.RecalculateRoute then QL.RecalculateRoute() end
		end)
		rc:SetScript("OnEnter", function(self)
			if not self.qlSkin then self.text:SetTextColor(unpack(C.accent)) end
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_TOP")
			tip:AddLine(L("Recalculate the route"), 1, 1, 1)
			tip:AddLine(L("Puts the stops in the shortest order from where you stand, by their distance to each other. Your own order and an old plan's steps are dropped; the quests stay."), 0.7, 0.7, 0.7, true)
			tip:Show()
		end)
		rc:SetScript("OnLeave", function(self) if not self.qlSkin then self.text:SetTextColor(unpack(C.muted)) end; QL.Tip():Hide() end)
		frame.recalcBtn = rc
	end
	if filter == "route" then
		rb.text:SetText(L("My routes (%d)"):format(QL.RouteCount and QL.RouteCount() or 0) .. " ›")
		local rbSkin = T.PaintTextButton(rb, rb.text, nil)
		if not rbSkin then rb.text:SetTextColor(unpack(C.accent)) end
		rb.text:ClearAllPoints()
		rb.text:SetPoint(rbSkin and "CENTER" or "RIGHT", 0, 0)
		rb:SetWidth((rb.text:GetStringWidth() or 80) + (rbSkin and 24 or 4))
		rb:ClearAllPoints()
		rb:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, y + 2)
		rb:Show()
		if QL.RouteActive and QL.RouteActive() then
			rc.text:SetText(L("Recalculate"))
			local rcSkin = T.PaintTextButton(rc, rc.text, nil)
			if not rcSkin then rc.text:SetTextColor(unpack(C.muted)) end
			rc.text:ClearAllPoints()
			rc.text:SetPoint(rcSkin and "CENTER" or "RIGHT", 0, 0)
			rc:SetWidth((rc.text:GetStringWidth() or 70) + (rcSkin and 24 or 4))
			rc:ClearAllPoints()
			rc:SetPoint("RIGHT", rb, "LEFT", -14, 0)
			rc:Show()
		else
			rc:Hide()
		end
		y = y - 18
	else
		rb:Hide()
		rc:Hide()
	end
	ids = groups[filter]
	if #ids == 0 then
		frame.logMore:ClearAllPoints()
		frame.logMore:SetPoint("TOPLEFT", 14, y - 2)
		frame.logMore:SetText(L(filter == "route" and not positions and "No active route" or "No quests under this filter"))
		frame.logMore:Show()
		return y - 20
	end
	local ready = T.STATUS.done
	local rowY = 0
	frame.logScroll:ClearAllPoints()
	frame.logScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
	frame.logScroll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, y)
	-- on the Route filter the handed-in stops leave the list: they wait folded under "Completed (n)"
	-- at its end (setting routeDoneOpen opens it)
	local doneIds, headAt = {}, nil
	if filter == "route" then
		local active = {}
		for _, id in ipairs(ids) do
			if completedSet[id] and not (positions and positions[id]) then doneIds[#doneIds + 1] = id else active[#active + 1] = id end
		end
		headAt = #doneIds > 0 and #active or nil
		if QL.DB().routeDoneOpen then for _, id in ipairs(doneIds) do active[#active + 1] = id end end
		ids = active
	end
	local dh = frame.doneHead
	if dh then dh:Hide() end
	local function doneHead(at)
		if not dh then
			dh = CreateFrame("Button", nil, frame.logScroll.child)
			dh:SetHeight(24)
			dh.bg = T.Fill(dh, { 0, 0, 0, 0 })
			dh.text = T.Text(dh, 10, C.muted, nil, true)
			dh.text:SetPoint("LEFT", 14, 0)
			dh.fold = T.Text(dh, 12, C.muted, nil, true)
			dh.fold:SetPoint("RIGHT", -14, 0)
			dh:SetScript("OnClick", function()
				QL.DB().routeDoneOpen = not QL.DB().routeDoneOpen
				QL.RefreshCurrent()
			end)
			dh:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover) end)
			dh:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
			frame.doneHead = dh
		end
		dh.text:SetText(T.Hex(ready) .. "✓|r  " .. L("COMPLETED") .. "  " .. T.Hex(C.dim) .. #doneIds .. "|r")
		T.FoldGlyph(dh, dh.fold, QL.DB().routeDoneOpen and true or false)
		dh:ClearAllPoints()
		dh:SetPoint("TOPLEFT", frame.logScroll.child, "TOPLEFT", 0, at)
		dh:SetPoint("RIGHT", frame.logScroll.child, "RIGHT", 0, 0)
		dh:Show()
		return at - 26
	end
	if headAt == 0 then rowY = doneHead(rowY) end
	-- zone headings: the ids come grouped; headsBefore[i] = the groups whose heading goes before row i
	-- (a folded group has a heading and no rows, so one position can carry several)
	local headsBefore, zoneHeads = {}, frame.zoneHeads
	if zoneHeads then for _, h in ipairs(zoneHeads) do h:Hide() end end
	if filter ~= "route" and QL.DB().currentLogZones ~= false then
		local folded = type(QL.DB().logZoneFolded) == "table" and QL.DB().logZoneFolded or {}
		local flat = {}
		for _, g in ipairs(QL.LogZoneGroups(ids, ctx)) do
			g.folded = folded[g.name] and true or false
			local at = #flat + 1
			headsBefore[at] = headsBefore[at] or {}
			table.insert(headsBefore[at], g)
			if not g.folded then for _, id in ipairs(g.ids) do flat[#flat + 1] = id end end
		end
		ids = flat
	end
	local zoneUsed = 0
	local function zoneHead(g, at)
		zoneUsed = zoneUsed + 1
		frame.zoneHeads = frame.zoneHeads or {}
		local h = frame.zoneHeads[zoneUsed]
		if not h then
			h = CreateFrame("Button", nil, frame.logScroll.child)
			h:SetHeight(22)
			h.bg = T.Fill(h, { 0, 0, 0, 0 })
			h.text = T.Text(h, 10, C.accent, nil, true)
			h.text:SetPoint("LEFT", 12, 0)
			h.fold = T.Text(h, 12, C.muted, nil, true)
			h.fold:SetPoint("RIGHT", -14, 0)
			h:SetScript("OnClick", function(self)
				local db = QL.DB()
				if type(db.logZoneFolded) ~= "table" then db.logZoneFolded = {} end
				db.logZoneFolded[self.zone] = (not db.logZoneFolded[self.zone]) or nil
				QL.RefreshCurrent()
			end)
			h:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover) end)
			h:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
			frame.zoneHeads[zoneUsed] = h
		end
		h.zone = g.name
		h.text:SetText(g.name:upper() .. "  " .. T.Hex(C.dim) .. #g.ids .. "|r")
		T.FoldGlyph(h, h.fold, not g.folded)
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", frame.logScroll.child, "TOPLEFT", 0, at)
		h:SetPoint("RIGHT", frame.logScroll.child, "RIGHT", 0, 0)
		h:Show()
		return at - 24
	end
	local plain = QL.DB().currentLogStyle == "simple"
	for i, id in ipairs(ids) do
		if headAt and headAt > 0 and i == headAt + 1 then rowY = doneHead(rowY) end
		if headsBefore[i] then for _, g in ipairs(headsBefore[i]) do rowY = zoneHead(g, rowY) end end
		local r = logRow(i)
		r.questId = id
		r.routeCompleted = filter == 'route' and completedSet[id] and not (positions and positions[id]) or false
		r.routeEditing = filter == "route" and positions and positions[id] ~= nil
		r.removeRoute:SetShown(r.routeEditing and true or false)
		r.moveUp:SetShown(r.routeEditing and i > 1)
		r.moveDown:SetShown(r.routeEditing and i < activeRouteCount)
		-- the quest's item to use (as the quest tools panel shows it), before the level
		r.useItem = (not r.routeCompleted and QL.QuestUseItems) and QL.QuestUseItems(id)[1] or nil
		local rightX = r.routeEditing and -78 or -32
		r.itemSlot:ClearAllPoints()
		r.itemSlot:SetPoint("TOPRIGHT", r, "TOPRIGHT", rightX - 40, -4)
		r.itemSlot:SetShown(r.useItem ~= nil)
		r.title:ClearAllPoints(); r.title:SetPoint("TOPLEFT", 32, -8); r.title:SetPoint("RIGHT", r, "RIGHT", (r.routeEditing and -125 or -80) - (r.useItem and (LOG_ITEM + 6) or 0), 0)
		r.right:ClearAllPoints(); r.right:SetPoint("TOPRIGHT", rightX, -9)
		if r.routeEditing or r.routeCompleted then r.drop:Hide() end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, rowY)
		r:SetPoint("RIGHT", frame.logScroll.child, "RIGHT", 0, 0)
		local marker = r.routeCompleted and '✓ ' or (positions and positions[id] and (filter == "route" and (positions[id] .. ". ") or "◆ ") or "")
		r.title:SetText((marker ~= "" and (T.Hex(r.routeCompleted and C.dim or C.accent) .. marker .. "|r") or "") .. ((not r.routeCompleted and QL.GearMark) and QL.GearMark(id, ctx) or "") .. QL.QuestTitle(id))
		local isReady = ctx.complete[id]
		r.title:SetTextColor(unpack(r.routeCompleted and C.dim or isReady and { ready[1], ready[2], ready[3] } or (QL.TitleColor(id, ctx) or C.text)))
		-- the card's edge: green when ready, the accent for a route stop, else the quest's difficulty
		local edge
		if r.routeCompleted then edge = C.dim
		elseif isReady then edge = ready
		elseif positions and positions[id] then edge = C.accent
		else
			local _, dc = QL.QuestDifficulty(QL.QuestLevel(id), ctx.level)
			edge = type(dc) == "table" and dc or C.muted
		end
		r.edge:SetVertexColor(edge[1], edge[2], edge[3], r.routeCompleted and 0.5 or 0.9)
		r.card:SetVertexColor(C.card[1], C.card[2], C.card[3], (r.routeCompleted and 0.3 or 0.55) * QL.CurrentAlpha())
		-- the simple look: no card, edge, bar or where-to line; the level before the title
		r.card:SetShown(not plain); r.shine:SetShown(not plain); r.edge:SetShown(not plain)
		if plain and not r.routeCompleted then
			local level = QL.QuestLevel(id)
			if level then r.title:SetText(T.Hex(C.dim) .. "[" .. level .. "]|r " .. (r.title:GetText() or "")) end
		end
		local objs, sentence, frac = summary(id, ctx)
		local width = math.max(80, (frame:GetWidth() or 300) - 34 - 18)
		local open = QL.LogObjectivesOpen(id)
		local y = -8 - 16
		local shown = 0
		r.sub:SetText("")
		r.sub:Hide()
		local where
		if r.routeCompleted then
			r.right:SetText('')
			r.sub:SetText(L('Completed'))
		elseif isReady then
			r.right:SetText(L("Ready"))
			r.right:SetTextColor(ready[1], ready[2], ready[3], 1)
			where = whereLine(id, ctx, true)
		else
			local level = QL.QuestLevel(id)
			r.right:SetText((level and not plain) and QL.LevelMarkup(id, ctx) or "")
			r.right:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
			where = whereLine(id, ctx, false)
			if #objs > 0 and open then
				for k, data in ipairs(objs) do
					shown = k
					y = y - drawObj(r, k, data, y, width, plain) - (plain and 0 or 1)
				end
			elseif #objs > 0 then
				-- minimised: one line with how far it is
				local p = QL.QuestCompletion(id, ctx)
				r.sub:SetText(p and L("%d/%d objectives · %d%%"):format(p.done, p.total, p.percent) or objs[1].text)
				r.sub:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
			elseif sentence then
				r.sub:SetText(sentence)
				r.sub:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
			end
		end
		for k = shown + 1, #r.objs do r.objs[k]:Hide() end
		if (r.sub:GetText() or "") ~= "" then
			r.sub:ClearAllPoints()
			r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", plain and 26 or 34, y)
			r.sub:SetWidth(width)
			r.sub:Show()
			y = y - (r.sub:GetStringHeight() or 12) - 3
		end
		local waitNote = not isReady and not r.routeCompleted and QL.QuestWaitNote and QL.QuestWaitNote(id, ctx)
		if where and (not plain or isReady) then
			y = y - 2
			local pc = isReady and ready or C.dim
			local x = plain and 26 or 33
			r.pin:ClearAllPoints()
			r.pin:SetPoint("TOPLEFT", r, "TOPLEFT", x, y)
			r.pin:SetVertexColor(pc[1], pc[2], pc[3], 1)
			r.where:SetText(where)
			r.where:SetTextColor(unpack(isReady and { ready[1], ready[2], ready[3] } or C.dim))
			r.where:ClearAllPoints()
			r.where:SetPoint("LEFT", r.pin, "RIGHT", 4, 0)
			-- a quest to hand in: the Map and Way buttons take the right end of the line
			local buttons = isReady and not r.routeCompleted
			r.where:SetPoint("RIGHT", r, "RIGHT", buttons and -82 or -18, 0)
			if buttons then
				r.turnWay:ClearAllPoints(); r.turnWay:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, y + 1)
				r.turnMap:ClearAllPoints(); r.turnMap:SetPoint("TOPRIGHT", r, "TOPRIGHT", -46, y + 1)
			end
			r.turnMap:SetShown(buttons); r.turnWay:SetShown(buttons)
			r.pin:Show(); r.where:Show()
			y = y - 13
		else
			r.pin:Hide(); r.where:Hide(); r.turnMap:Hide(); r.turnWay:Hide()
		end
		if waitNote and not plain then
			-- rescue and escort quests: the person may not be there yet
			r.sub:SetText(waitNote)
			r.sub:SetTextColor(0.96, 0.62, 0.04, 1)
			r.sub:ClearAllPoints()
			r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 34, y - 2)
			r.sub:SetWidth(width)
			r.sub:Show()
			y = y - (r.sub:GetStringHeight() or 12) - 5
		end
		r.fold:SetShown(not plain and not r.routeCompleted and not isReady and #objs > 0)
		T.FoldGlyph(r.fold, r.fold.text, open)
		if frac and not isReady and not r.routeCompleted and not plain then
			r.bar:Show()
			r.bar:SetValue(frac, frac >= 1 and ready or nil)
		else
			r.bar:Hide()
		end
		-- the card grows with what it holds, with a small gap under it
		local h = plain and math.max(26, -y + 6) or math.max(LOG_ROW_H, -y + 10)
		r:SetHeight(h)
		r:Show()
		rowY = rowY - h
	end
	if headsBefore[#ids + 1] then for _, g in ipairs(headsBefore[#ids + 1]) do rowY = zoneHead(g, rowY) end end
	if headAt and headAt > 0 and headAt == #ids then rowY = doneHead(rowY) end
	local content = -rowY
	local viewport = math.min(content, 320, logMax() * LOG_ROW_H)
	frame.logScroll.viewportHeight, frame.logScroll.contentHeight = viewport, content
	frame.logScroll:SetHeight(math.max(1, viewport))
	frame.logScroll:SetContentHeight(content)
	frame.logScroll:Show()
	return y - viewport
end

local STAGE = {
	available = "Pick up",
	toolow = "Pick up",
	locked = "Pick up",
	active = "In your log",
	ready = "Ready to turn in",
}

-- The lock tab's look: closed and in the accent while locked, open and dim otherwise.
function QL.RefreshCurrentLock()
	local lock = frame and frame.lock
	if not lock then return end
	local C = QL.Theme.HUD
	local locked = QL.DB().currentLocked == true
	lock.icon:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\" .. (locked and "lock" or "lock_open"))
	local c = locked and C.accent or (lock.hover and C.text or C.dim)
	lock.icon:SetVertexColor(c[1], c[2], c[3], 1)
	QL.Theme.Color(lock.bg, lock.hover and C.rowHover or { 0, 0, 0, 0 })
	lock:Show()
end

-- The header's place. In the Blizzard theme the label sits in the game's title plaque at the top
-- and everything under it moves down by the plaque's height (-> that shift, 0 in the flat look);
-- the title is in the game's gold there.
local PLAQUE_SHIFT = 32
local function placeHeader()
	local plaque = QL.Theme.Skinned() and frame.qlSkin ~= nil
	local hd = plaque and PLAQUE_SHIFT or 0
	frame.plaque:SetShown(plaque)
	frame.label:ClearAllPoints()
	if plaque then
		frame.plaque:Set(frame.label, 70, 170)
	else
		frame.label:SetPoint("TOPLEFT", 14, -12)
		frame.label:SetPoint("RIGHT", frame.meta, "LEFT", -6, 0)
	end
	frame.meta:ClearAllPoints(); frame.meta:SetPoint("TOPRIGHT", -34, -12 - hd)
	frame.title:ClearAllPoints()
	frame.title:SetPoint("TOPLEFT", 14, -28 - hd)
	frame.title:SetPoint("RIGHT", frame, "RIGHT", -30, 0)
	frame.stateDot:ClearAllPoints(); frame.stateDot:SetPoint("TOPLEFT", 14, -53 - hd)
	frame.progress:ClearAllPoints(); frame.progress:SetPoint("TOPRIGHT", -14, -48 - hd)
	frame.way:ClearAllPoints()
	frame.way:SetPoint("TOPLEFT", 14, -71 - hd); frame.way:SetPoint("TOPRIGHT", -14, -71 - hd)
	frame.drop:ClearAllPoints(); frame.drop:SetPoint("TOPRIGHT", -8, -26 - hd)
	frame.headerShift = hd
	return hd, plaque
end

function QL.RefreshCurrent(flashes)
	if not frame then return end
	if QL.DB().currentQuest == false then frame:Hide(); return end
	-- the new Steps window stands in for this one while a route runs (setting newUI, Steps.lua)
	if QL.StepsActive and QL.StepsActive() then frame:Hide(); return end
	local ctx = QL.Context()
	-- setting currentSection (on): the "Do now" part (label, title, objectives, guide); off = the list alone
	local id = QL.DB().currentSection ~= false and QL.CurrentQuest(ctx) or nil
	local T, C = QL.Theme, QL.Theme.HUD
	local currentParts = { frame.label, frame.meta, frame.title, frame.stateDot, frame.state, frame.progress, frame.bar }
	frame.foldHint:Hide()
	frame.mini:SetShown(id ~= nil)
	QL.RefreshCurrentLock()
	if not id then
		-- no current quest: the window shows the log alone (or nothing when the log is empty)
		frame.questId = nil
		for _, p in ipairs(currentParts) do p:Hide() end
		frame.plaque:SetShown(false)
		frame.release:Hide()
		frame.way:Hide(); frame.way.trip = nil
		frame.sep:Hide()
		hideGuide()
		for _, r in ipairs(frame.rows) do r:Hide() end
		local y = drawLog(-10, ctx, nil)
		if y == -10 then frame:Hide(); return end
		frame:SetHeight(QL.FitHeight(-y + 6))
		frame:Show()
		return
	end
	for _, p in ipairs(currentParts) do p:Show() end
	frame.questId = id
	local positions, total = routeLabels()
	local route = routeText(positions, total, id)
	frame.label:SetText(L("DO NOW") .. (route and ("  ·  " .. route) or ""))
	local hd, plaque = placeHeader()
	-- the release chip: the arrow was pointed here by hand
	local rel = frame.release
	rel.mode = nil
	if QL.RouteActive and QL.RouteActive() then
		if QL.RouteOff and QL.RouteOff() then rel.mode = "route" end
	elseif QL.ArrowQuest and QL.ArrowQuest() == id then
		rel.mode = "arrow"
	end
	if rel.mode and not QL.DB().currentMinimized then
		rel.text:SetText("× " .. L(rel.mode == "route" and "Back to route" or "Release arrow"))
		rel:SetWidth((rel.text:GetStringWidth() or 60) + 16)
		rel:ClearAllPoints()
		-- the Blizzard theme: a red game button with white text, on the line under the plaque
		local relSkin = T.PaintTextButton(rel, rel.text, { rel.bg, rel.halo }, true)
		rel:SetWidth((rel.text:GetStringWidth() or 60) + (relSkin and 24 or 16))
		if plaque then
			rel:SetPoint("LEFT", frame, "TOPLEFT", 14, -18 - hd)
		else
			rel:SetPoint("LEFT", frame, "TOPLEFT", 14 + (frame.label:GetStringWidth() or 60) + 8, -16)
		end
		rel:Show()
	else
		rel:Hide()
	end
	local xp = QL.QuestXPAt(id, ctx.level)
	local meta = QL.LevelMarkup(id, ctx)
	if xp then meta = meta .. "  ·  " .. T.Hex(C.accent) .. QL.XPText(xp) .. "|r" end
	local dungeon = QL.DungeonMarkup(id, true)
	if dungeon then meta = dungeon .. "  ·  " .. meta end
	frame.meta:SetText(meta)
	frame.title:SetText(QL.QuestTitle(id))
	if plaque then
		local g = T.SKIN_GOLD
		frame.title:SetTextColor(g[1], g[2], g[3], 1)
	else
		frame.title:SetTextColor(unpack(QL.TitleColor(id, ctx) or C.text))
	end
	local status = QL.NodeStatus(id, ctx)
	local s = T.STATUS[status] or T.STATUS.available
	frame.stateDot:SetVertexColor(s[1], s[2], s[3], 1)
	-- what the state is, said as it is: "Locked", "Level too low", "Needs Mining 150", "In your log" ...
	local stage = QL.StatusLabel(id, status, ctx)
	-- who to see, only where the quest really is at that stage: the hand-in once it is complete,
	-- the giver while it can be taken now. A quest in the log with work left is never "Turn in",
	-- and one that cannot be taken yet is never "Pick up".
	if status == "ready" then
		local who = QL.QuestFinisher(id)
		if who then stage = L("Turn in: ") .. who.name end
	elseif status == "available" then
		local who = QL.QuestStarter(id)
		if who then stage = L("Pick up: ") .. who.name end
	end
	local d = QL.DistanceText and QL.DistanceText(id, ctx)
	frame.state:SetText(T.Hex(s) .. stage .. "|r" .. (d and ("  ·  " .. d) or ""))

	-- completion: objectives done and the share of all counters
	local p = QL.QuestCompletion(id, ctx)
	if p then
		local g = T.STATUS.done
		local full = p.fraction >= 1
		frame.progress:SetText(L("%d/%d objectives · %d%%"):format(p.done, p.total, p.percent))
		frame.progress:SetTextColor(unpack(full and { g[1], g[2], g[3], 1 } or C.accent))
		frame.bar:SetValue(p.fraction, full and g or nil)
	else
		frame.progress:SetText("")
	end
	frame.progress:SetShown(p ~= nil)
	frame.bar:SetShown(p ~= nil)
	frame.completion = p

	-- minimised: only the label, the title, the share done and the bar
	local mini = QL.DB().currentMinimized and true or false
	T.FoldGlyph(frame.mini, frame.mini.text, not mini)
	frame.bar:ClearAllPoints()
	frame.bar:SetPoint("TOPLEFT", 14, (mini and -50 or -64) - hd)
	frame.bar:SetPoint("TOPRIGHT", -14, (mini and -50 or -64) - hd)
	if mini then
		for _, q in ipairs({ frame.stateDot, frame.state, frame.progress, frame.sep, frame.foldHint, frame.logHead, frame.logMore, frame.way }) do q:Hide() end
		for _, r in ipairs(frame.rows) do r:Hide() end
		hideGuide()
		for _, r in ipairs(frame.logRows) do r:Hide() end
		frame.logScroll:Hide()
		for _, b in ipairs(frame.logChips) do b:Hide() end
		for _, b in ipairs(frame.logTabs) do b:Hide() end
		if p then
			frame.meta:SetText(T.Hex(p.fraction >= 1 and T.STATUS.done or C.accent) .. ("%d%%"):format(p.percent) .. "|r")
		else
			frame.meta:SetText("")
		end
		frame:SetHeight(QL.FitHeight((p and 62 or 50) + hd))
		frame:Show()
		return
	end

	-- objectives (right-click folds them; then a line says how many are hidden)
	local all = QL.ObjectiveRows(id, ctx)
	local folded = QL.DB().currentCollapsed and #all > 0
	local rows = folded and {} or all
	-- getting there: a line when the quest is in another zone or on another continent
	local trip = QL.TripFor and QL.TripFor(id, ctx)
	local wayOff = 0
	if trip then
		frame.way.text:SetText(L("Way: ") .. (QL.TripSummary(trip) or ""))
		frame.way.trip = trip
		frame.way:Show()
		wayOff = 18
	else
		frame.way:Hide(); frame.way.trip = nil
	end
	frame.sep:ClearAllPoints()
	frame.sep:SetPoint("TOPLEFT", 14, -74 - wayOff - hd); frame.sep:SetPoint("TOPRIGHT", -14, -74 - wayOff - hd)
	frame.foldHint:ClearAllPoints()
	frame.foldHint:SetPoint("TOPLEFT", 14, -74 - wayOff - hd)
	frame.foldHint:SetShown(folded)
	if folded then frame.foldHint:SetText(L("%d objectives hidden · right-click: show"):format(#all)) end
	local y = -82 - wayOff - hd
	for i, o in ipairs(rows) do
		local r = frame.rows[i]
		if not r then r = newRow(); frame.rows[i] = r end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, y)
		r:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
		r:Show()
		local done = o.done
		r.text:SetText(o.text or "")
		r.text:SetTextColor(unpack(done and C.muted or C.text))
		local g = T.STATUS.done
		if done then
			r.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
			r.dot:SetVertexColor(g[1], g[2], g[3], 1)
		else
			r.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
			r.dot:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		end
		if o.need and o.need > 0 then
			r.count:SetText(("%d/%d"):format(o.have or 0, o.need))
			r.count:SetTextColor(unpack(done and { g[1], g[2], g[3] } or C.text))
			r.bar:Show()
			r.bar:SetValue((o.have or 0) / o.need, done and g or nil)
		else
			r.count:SetText("")
			r.bar:Hide()
		end
		y = y - ROW_H
	end
	for i = #rows + 1, #frame.rows do frame.rows[i]:Hide() end
	for _, f in ipairs(flashes or {}) do
		if f[1] == id and frame.rows[f[2]] then frame.rows[f[2]].flashT = 1.2 end
	end
	frame.sep:SetShown(#rows > 0)
	y = y + (#rows > 0 and -4 or (folded and -6 or 10))
	if #rows == 0 and not folded then y = y - 14 end
	y = drawGuide(y, ctx, id)
	y = drawLog(y, ctx, id)
	frame:SetHeight(QL.FitHeight(-y + 8))
	frame:Show()
end

-- The zone tab: a small tab on the window's top edge naming the zone you are in and its level band
-- (from the zone's quests, QL.ZoneLevels). The band's colour says how it sits against your level:
-- teal when you are inside it, the quests' difficulty colour when you are below (orange/red) or above
-- (green/grey); a thin line along the bottom shows where you stand in it.

function QL.BuildZoneTab()
	local T, C = QL.Theme, QL.Theme.HUD
	local tab = CreateFrame("Frame", nil, frame)
	tab:SetHeight(22)
	tab:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, -1)
	tab:EnableMouse(true)
	tab:RegisterForDrag("LeftButton")
	tab:SetScript("OnDragStart", function(self) self.dragged = true; startMove() end)
	tab:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); savePoint() end)
	-- a click (not a drag) opens this zone's progress
	tab:SetScript("OnMouseUp", function(self, button)
		if self.dragged then self.dragged = nil; return end
		if button == "LeftButton" and QL.ToggleZoneProgress then QL.ToggleZoneProgress() end
	end)
	T.SkinPanel(tab, "button", { T.Fill(tab, { QL.Theme.PanelA(0.94) }) })
	T.Border(tab, C.line)
	tab.pin = tab:CreateTexture(nil, "ARTWORK")
	tab.pin:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	tab.pin:SetSize(7, 7)
	tab.pin:SetPoint("LEFT", 10, 0)
	tab.name = T.Text(tab, 11, C.text, nil, true)
	tab.name:SetPoint("LEFT", tab.pin, "RIGHT", 6, 0)
	tab.range = T.Text(tab, 11, C.accent, nil, true)
	tab.range:SetPoint("LEFT", tab.name, "RIGHT", 9, 0)
	tab.line = tab:CreateTexture(nil, "OVERLAY", nil, 5)
	tab.line:SetTexture(T.WHITE)
	tab.line:SetPoint("BOTTOMLEFT", 1, 1)
	tab.line:SetHeight(2)
	tab:SetScript("OnEnter", function(self)
		if not self.zoneName then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", frame)
		tip:AddLine(self.zoneName, 1, 1, 1)
		if self.lo then
			tip:AddLine(L("Quest levels here: %d–%d"):format(self.lo, self.hi), 0.75, 0.8, 0.85)
			tip:AddLine(L("from %d quests of this zone"):format(self.count or 0), 0.5, 0.55, 0.6)
			tip:AddLine(L(self.relation or ""), self.rr or 1, self.rg or 1, self.rb or 1)
		else
			tip:AddLine(L("No level data for this zone"), 0.5, 0.55, 0.6)
		end
		tip:Show()
	end)
	tab:SetScript("OnLeave", function() QL.Tip():Hide() end)
	tab:Hide()
	frame.zoneTab = tab
end

function QL.RefreshZoneTab(ctx)
	local tab = frame and frame.zoneTab
	if not tab then return end
	if QL.DB().currentZoneTab == false or not frame:IsShown() then tab:Hide(); return end
	local area, _, name = QL.PlayerZone()
	if type(name) ~= "string" or name == "" then tab:Hide(); return end
	ctx = ctx or QL.Context()
	local T, C = QL.Theme, QL.Theme.HUD
	local lo, hi, count
	if area then lo, hi, count = QL.ZoneLevels(area, ctx) end
	tab.zoneName, tab.lo, tab.hi, tab.count = name, lo, hi, count
	tab.name:SetText(name)
	local c, relation = C.accent, "You are within this band"
	local level = ctx.level
	if lo and level then
		if level < lo then
			local _, dc = QL.QuestDifficulty(lo, level)
			c, relation = dc or C.accent, "Above your level: quests here are hard for you"
		elseif level > hi then
			local _, dc = QL.QuestDifficulty(hi, level)
			c, relation = dc or C.muted, "Below your level: quests here are easy for you"
		end
	end
	tab.relation, tab.rr, tab.rg, tab.rb = relation, c[1], c[2], c[3]
	tab.pin:SetVertexColor(c[1], c[2], c[3], 1)
	-- the language tab and the lock take the right end of the edge: the zone tab stays clear of them
	local room = W - 82 - 4
	local rangeW = 0
	if lo then
		tab.range:SetText(lo == hi and L("Lv %d"):format(lo) or L("Lv %d–%d"):format(lo, hi))
		rangeW = 9 + (tab.range:GetStringWidth() or 0)
	end
	local nameW = tab.name:GetStringWidth() or 0
	local nameMax = math.max(40, room - (10 + 7 + 6 + 14) - rangeW)
	if nameW > nameMax then nameW = nameMax end
	tab.name:SetWidth(nameW)
	local width = 10 + 7 + 6 + nameW + 14
	if lo then
		tab.range:SetTextColor(c[1], c[2], c[3], 1)
		tab.range:Show()
		width = width + rangeW
		local f = (level and hi > lo) and math.max(0, math.min(1, (level - lo) / (hi - lo))) or (level and level >= lo and 1 or 0)
		tab.line:SetVertexColor(c[1], c[2], c[3], 0.9)
		tab.line:SetWidth(math.max(0.01, (width - 2) * f))
		tab.line:SetShown(f > 0)
	else
		tab.range:Hide()
		tab.line:Hide()
	end
	tab:SetWidth(width)
	tab:Show()
end

local refreshCurrentInner = QL.RefreshCurrent
function QL.RefreshCurrent(flashes)
	refreshCurrentInner(flashes)
	if frame then pcall(QL.RefreshZoneTab); pcall(QL.PlaceSideTabs); pcall(QL.SyncLogItems) end
end

-- The side tabs (Route planner, Zone progress): tucked behind the window's right edge while the window
-- stands on the left half of the screen, behind its left edge otherwise, one under the other from the
-- window's top (folding keeps them put). Tucked, only the icon shows; out, the whole tab with its name.
local PEEK_PAD = 10
local TAB_STEP = 36
local function easeOut(t) return 1 - (1 - t) ^ 3 end

function QL.SlideSideTab(b)
	if not b or not b.full then return end
	local k = easeOut(b.open or 0)
	-- the part out of the window: from the tip's width to the whole tab
	local out = b.peek + (b.full - b.peek) * k
	b:ClearAllPoints()
	-- the strip starts at the window's edge: what slides past it (into the window) is cut off
	if b.side == "left" then
		b:SetPoint("TOPRIGHT", b.clip, "TOPRIGHT", b.full - out, 0)
	else
		b:SetPoint("TOPLEFT", b.clip, "TOPLEFT", out - b.full, 0)
	end
	b.text:SetAlpha(k)
end

function QL.SlidePlannerButton() if frame and frame.planner then QL.SlideSideTab(frame.planner) end end

-- full and peek are shared by every tab (the widest one's), so the tabs line up
-- the tabs' height and step: 30 / 36 px, tighter when the window is short (an empty Route list)
-- so the stack never hangs below the window's bottom edge
-- the window is never shorter than the side tabs' stack (they hang on its edge): an empty list
-- leaves some blank room below instead of tabs sticking out
function QL.FitHeight(h)
	if QL.DB().currentPlannerButton == false then return h end
	local n = frame and frame.sideTabs and #frame.sideTabs or 0
	if n < 1 then return h end
	return math.max(h, 8 + (n - 1) * TAB_STEP + 30 + 8)
end

function QL.SideTabMetrics(count)
	local h, step = 30, TAB_STEP
	local wh = frame and frame.GetHeight and frame:GetHeight()
	if type(wh) == "number" and wh > 0 and count > 1 then
		local gap = TAB_STEP - 30
		if 8 + (count - 1) * step + h > wh - 4 then
			h = math.max(20, math.min(30, math.floor((wh - 12 + gap) / count) - gap))
			step = h + gap
		end
	end
	return h, step
end

local function placeTab(b, i, left, full, peek, h, step)
	b.side = left and "left" or "right"
	b.full, b.peek = full, peek
	b:SetWidth(b.full)
	b:SetHeight(h or 30)
	local clip = b.clip
	local y = -8 - (i - 1) * (step or TAB_STEP)
	clip:SetSize(b.full, h or 30)
	clip:ClearAllPoints()
	if left then clip:SetPoint("TOPRIGHT", frame, "TOPLEFT", 0, y) else clip:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, y) end
	clip:Show()
	-- everything sits at the tab's outer edge, so the tucked tab shows its icon
	b.icon:ClearAllPoints(); b.text:ClearAllPoints(); b.stripe:ClearAllPoints()
	if left then
		b.stripe:SetPoint("TOPLEFT"); b.stripe:SetPoint("BOTTOMLEFT")
		b.icon:SetPoint("LEFT", b, "LEFT", PEEK_PAD, 0)
		b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
	else
		b.stripe:SetPoint("TOPRIGHT"); b.stripe:SetPoint("BOTTOMRIGHT")
		b.icon:SetPoint("RIGHT", b, "RIGHT", -PEEK_PAD, 0)
		b.text:SetPoint("RIGHT", b.icon, "LEFT", -8, 0)
	end
	QL.SlideSideTab(b)
	b:Show()
end

function QL.PlaceSideTabs()
	local tabs = frame and frame.sideTabs
	if not tabs then return end
	if QL.DB().currentPlannerButton == false or not frame:IsShown() then
		for _, b in ipairs(tabs) do b:Hide(); b.clip:Hide() end
		return
	end
	local cx = frame.GetCenter and frame:GetCenter()
	local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth()
	local left = type(cx) == "number" and type(sw) == "number" and (cx * (frame:GetEffectiveScale() or 1)) > (sw * (UIParent:GetEffectiveScale() or 1)) / 2
	-- sizes: the whole tab (the widest name) and the part that shows tucked (the icon)
	local fullText = 0
	for _, b in ipairs(tabs) do
		b.text:SetText(L(b.fullKey))
		fullText = math.max(fullText, b.text:GetStringWidth() or 90)
	end
	local full = PEEK_PAD + 16 + 8 + fullText + PEEK_PAD + 4
	local peek = PEEK_PAD + 16 + PEEK_PAD
	local h, step = QL.SideTabMetrics(#tabs)
	frame.sideTabH = h
	for i, b in ipairs(tabs) do placeTab(b, i, left, full, peek, h, step) end
end
QL.PlacePlannerButton = QL.PlaceSideTabs

for _, ev in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
	QL.Event(ev, function() if QL.PlaceSideTabs then pcall(QL.PlaceSideTabs) end end)
end
QL.On("SETTING_CHANGED", function(key)
	if key == "currentPlannerButton" or key == "lang" then pcall(QL.PlaceSideTabs) end
end)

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
function QL.ApplyCurrentScale()
	if not frame then return end
	local pct = tonumber(QL.DB().currentScale) or 100
	frame:SetScale(math.max(0.6, math.min(1.6, pct / 100)))
end

-- The window's background opacity (setting currentAlpha, 0-100 %): its ground and the list's
-- row cards; text, bars and borders stay as they are.
function QL.CurrentAlpha()
	local pct = tonumber(QL.DB().currentAlpha) or 92
	return math.max(0, math.min(1, pct / 100)) -- 0: no ground at all, the text alone
end
function QL.ApplyCurrentAlpha()
	if not frame then return end
	local T, C = QL.Theme, QL.Theme.HUD
	local a = QL.CurrentAlpha()
	if frame.bgFill then T.Color(frame.bgFill, { T.PanelA(a) }) end
	if T.RefreshSkin then T.RefreshSkin(frame) end -- the Blizzard frame's ground follows too
	for _, r in ipairs(frame.logRows or {}) do
		if r.card then T.Color(r.card, { C.card[1], C.card[2], C.card[3], 0.55 * a }) end
	end
end

QL.On("SETTING_CHANGED", function(key)
	if key == "hideGameTracker" then pcall(QL.ApplyGameTracker) end
	if key == "currentScale" then pcall(QL.ApplyCurrentScale) end
	if key == "currentAlpha" then pcall(QL.ApplyCurrentAlpha) end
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
	local ok, err = pcall(build)
	if not ok then QL.Debug("current quest: " .. tostring(err)); return end
	pcall(watchProgress)
	if C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(QL.RefreshCurrent) end) end
end)

-- A quest you accept becomes the current quest (setting acceptedCurrent): the arrow turns to it,
-- since the window follows the arrow's quest. Left alone while a route runs or the arrow points at
-- your corpse.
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
		pcall(QL.RefreshCurrent)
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

QL.On("STATE_CHANGED", function()
	local ok, flashes = pcall(watchProgress)
	local ok2, err = pcall(QL.RefreshCurrent, ok and flashes or nil)
	if not ok2 then QL.Debug("current quest: " .. tostring(err)) end
end)
for _, m in ipairs({ "ARROW_CHANGED", "SETTING_CHANGED", "ROUTE_CHANGED", "INDEX_READY" }) do
	QL.On(m, function() pcall(QL.RefreshCurrent) end)
end

-- The forecast card: where a list of quests leaves you (QL.QuestsForecast). Used by the current quest
-- window while a route runs ("ROUTE END") and by the My adventure page ("AFTER THIS PLAN").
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
-- stop, delete. Opened from the current window's Route filter, My adventure and /ql routes.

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
	-- the Blizzard theme: the game's frame edge, "My routes" in the gold plaque, the game's close button
	T.SkinWindow(f, { hide = { stripe }, close = f.close, titleFs = f.title })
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
	T.RefreshWindowSkin(f)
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
