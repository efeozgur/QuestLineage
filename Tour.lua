-- QuestLineage: the tutorial. Eight short steps through the real windows: each lights the element it
-- talks about with a glowing frame and shows a card beside it (Back / Next / Skip). Windows a step
-- needs are opened for it and closed again afterwards (unless they were open before). Started from the
-- setup wizard's last page (Setup.lua, which a first start shows), /ql tour (tur) and the General
-- settings. Its own EN | TR switch (QL.LT, without WoWTR too); it starts in English unless the wizard
-- hands its language on. In combat it waits; Escape skips it.
--   QL.StartTour(stepId, lang)  QL.StopTour(done)  QL.TourNext()  QL.TourBack()  QL.TOUR_STEPS
-- Test hook QL.tourState.

local ADDON, QL = ...
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local tour = { index = 0, active = false, opened = {}, lang = "en" }
-- the tutorial's texts in its own language (EN | TR on the card)
local function L(text) return QL.LT(text, tour.lang) end
QL.tourState = tour

local card, glow

local function frameNamed(name)
	local f = rawget(_G, name)
	return type(f) == "table" and f or nil
end
local function mainWindow() return frameNamed("QuestLineageFrame") end
local function mainPart(field)
	local w = mainWindow()
	local v = w and w[field]
	return type(v) == "table" and v or nil
end
local function visible(f)
	if type(f) ~= "table" or not f.IsVisible then return false end
	local ok, v = pcall(f.IsVisible, f)
	return ok and v and true or false
end
-- is a window of ours open (shown; its parent is UIParent)
local function isShown(f)
	if type(f) ~= "table" or not f.IsShown then return false end
	local ok, v = pcall(f.IsShown, f)
	return ok and v and true or false
end

-- What a step can open, and how to close it again.
local RESOURCES = {
	main = {
		open = function() if not isShown(mainWindow()) and QL.ToggleWindow then QL.ToggleWindow() end end,
		isOpen = function() return isShown(mainWindow()) end,
		close = function() local w = mainWindow(); if w then w:Hide() end end,
	},
	routes = {
		open = function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end,
		isOpen = function() return isShown(frameNamed("QuestLineageRoutes")) end,
		close = function() local w = frameNamed("QuestLineageRoutes"); if w then w:Hide() end end,
	},
	gear = {
		open = function() if QL.ShowGearWindow then QL.ShowGearWindow() end end,
		isOpen = function() return isShown(frameNamed("QuestLineageGear")) end,
		close = function() local w = frameNamed("QuestLineageGear"); if w then w:Hide() end end,
	},
	settings = {
		open = function() if QL.OpenOptions then QL.OpenOptions() end end,
		isOpen = function() return isShown(frameNamed("QuestLineageSettings")) end,
		close = function() local w = frameNamed("QuestLineageSettings"); if w then w:Hide() end end,
	},
	arrow = {
		-- the arrow's preview when it points nowhere
		open = function() if QL.ArrowPreview then QL.ArrowPreview(true) end end,
		isOpen = function() return QL.ArrowQuest and QL.ArrowQuest() ~= nil end,
		close = function() if QL.ArrowPreview then QL.ArrowPreview(false) end end,
	},
}

local function page(name) return function() if QL.ShowPage then pcall(QL.ShowPage, name) end end end

-- The steps. target: the frame the step is about (nil: the card stands in the middle).
QL.TOUR_STEPS = {
	{ id = "minimap", title = "The minimap button",
		text = "Click: the QuestLineage window. Right-click: the settings. Drag it round the minimap's rim.",
		target = function() return frameNamed("QuestLineageMinimapButton") end },
	{ id = "window", title = "The QuestLineage window", needs = { "main" }, prepare = page("home"),
		text = "Quests, chains, dungeons and loot each have a page on the rail. Every quest click also points the arrow at it.",
		target = function() return mainPart("rail") or mainWindow() end },
	{ id = "plan", title = "Plan", needs = { "main" }, prepare = page("adventure"),
		text = "The quests around you as a route: pick up, do, hand in. Start guide, and the arrow leads stop by stop.",
		target = function() local p = mainPart("adventurePage"); return (p and type(p.start) == "table" and p.start) or p or mainWindow() end },
	{ id = "steps", title = "The steps window",
		text = "Your route one step at a time: who to see, what to do and what comes next. The tabs beside it open QuestLineage and the settings.",
		target = function() return frameNamed("QuestLineageSteps") end },
	{ id = "arrow", title = "The arrow", needs = { "arrow" },
		text = "It points along the way you would walk and counts the distance. Drag it anywhere.",
		target = function() return frameNamed("QuestLineageArrow") end },
	{ id = "card", title = "At a quest giver",
		text = "QuestLineage's card shows the quest: its chain, each task with where it is, and the rewards. Enter accepts." },
	{ id = "gear", title = "Your gear", needs = { "gear" },
		text = "C opens it beside the character window: each slot against its best known replacement, and where to get it.",
		target = function() return frameNamed("QuestLineageGear") end },
	{ id = "settings", title = "The settings", needs = { "settings" },
		text = "Everything can be changed here; /ql setup runs the setup again. Have a good adventure!",
		target = function() return frameNamed("QuestLineageSettings") end },
}
local STEPS = QL.TOUR_STEPS

-- Opening and closing what the steps need ------------------------------------------------------------

local function closeNotNeeded(step)
	local needed = {}
	for _, n in ipairs(step and step.needs or {}) do needed[n] = true end
	for name, opened in pairs(tour.opened) do
		if opened and not needed[name] then
			pcall(RESOURCES[name].close)
			tour.opened[name] = nil
		end
	end
end

local function openNeeded(step)
	for _, n in ipairs(step.needs or {}) do
		local r = RESOURCES[n]
		if r and not tour.opened[n] then
			if not r.isOpen() then
				pcall(r.open)
				tour.opened[n] = true
			end
		end
	end
	if step.prepare then pcall(step.prepare) end
end

-- The highlight: a glowing frame around the step's target --------------------------------------------

local function buildGlow()
	local T, C = QL.Theme, QL.Theme.HUD or QL.Theme.C
	local g = CreateFrame("Frame", "QuestLineageTourGlow", UIParent)
	g:SetFrameStrata("FULLSCREEN_DIALOG")
	if g.EnableMouse then g:EnableMouse(false) end
	g.edges = {}
	for i = 1, 4 do
		local t = g:CreateTexture(nil, "OVERLAY")
		t:SetTexture(T.WHITE)
		g.edges[i] = t
	end
	g.edges[1]:SetPoint("TOPLEFT"); g.edges[1]:SetPoint("TOPRIGHT"); g.edges[1]:SetHeight(2)
	g.edges[2]:SetPoint("BOTTOMLEFT"); g.edges[2]:SetPoint("BOTTOMRIGHT"); g.edges[2]:SetHeight(2)
	g.edges[3]:SetPoint("TOPLEFT"); g.edges[3]:SetPoint("BOTTOMLEFT"); g.edges[3]:SetWidth(2)
	g.edges[4]:SetPoint("TOPRIGHT"); g.edges[4]:SetPoint("BOTTOMRIGHT"); g.edges[4]:SetWidth(2)
	g.wash = g:CreateTexture(nil, "BACKGROUND")
	g.wash:SetTexture(T.WHITE)
	g.wash:SetPoint("TOPLEFT", -6, 6); g.wash:SetPoint("BOTTOMRIGHT", 6, -6)
	g.clock = 0
	g:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		local a = 0.55 + 0.45 * math.sin(self.clock * 3)
		local c = (QL.Theme.HUD or QL.Theme.C).accent
		for _, t in ipairs(self.edges) do t:SetVertexColor(c[1], c[2], c[3], 0.6 + 0.4 * a) end
		self.wash:SetVertexColor(c[1], c[2], c[3], 0.06 + 0.08 * a)
	end)
	g:Hide()
	return g
end

-- a frame's rectangle in UIParent's units: left, right, top, bottom
local function rectOf(f)
	if not visible(f) then return nil end
	local ok, l, b, w, h = pcall(f.GetRect, f)
	if not ok or not l or not w or w <= 0 or h <= 0 then return nil end
	local s = (f.GetEffectiveScale and f:GetEffectiveScale() or 1) / ((UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1)
	return l * s, (l + w) * s, (b + h) * s, b * s
end

-- The card --------------------------------------------------------------------------------------------

local CARD_W = 330

local function button(parent, w, h)
	local b = QL.Theme.Button(parent, w, h)
	return b
end

local function buildCard()
	local T, C = QL.Theme, QL.Theme.C
	local c = CreateFrame("Frame", "QuestLineageTour", UIParent)
	c:SetSize(CARD_W, 200)
	c:SetFrameStrata("FULLSCREEN_DIALOG")
	c:SetToplevel(true)
	c:EnableMouse(true)
	if c.SetClampedToScreen then c:SetClampedToScreen(true) end
	T.Fill(c, C.bg)
	T.Border(c, C.line)
	if T.Glow then T.Glow(c, C.accent) end
	local stripe = c:CreateTexture(nil, "ARTWORK")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	c.kicker = T.Text(c, 9, C.accent, nil, true)
	c.kicker:SetPoint("TOPLEFT", 16, -14)
	c.kicker:SetPoint("TOPRIGHT", -16, -14)
	c.title = T.Text(c, 15, C.text, nil, true)
	c.title:SetPoint("TOPLEFT", c.kicker, "BOTTOMLEFT", 0, -6)
	c.title:SetPoint("RIGHT", c, "RIGHT", -16, 0)
	c.text = T.Text(c, 12, C.muted)
	c.text:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -8)
	c.text:SetWidth(CARD_W - 32)
	if c.text.SetWordWrap then c.text:SetWordWrap(true) end
	c.text:SetJustifyH("LEFT")
	-- the tutorial's own language: EN | TR at the top right
	c.langs = {}
	for i, lang in ipairs({ "en", "tr" }) do
		local b = T.ModernButton(c, 34, 20)
		b:SetPoint("TOPRIGHT", -14 - (2 - i) * 38, -10)
		b:SetLabel(lang:upper())
		b.lang = lang
		b:SetScript("OnClick", function(self) tour.lang = self.lang; QL.TourRedraw() end)
		c.langs[i] = b
	end
	c.kicker:SetPoint("TOPRIGHT", -96, -14)
	-- the author's mark on the welcome card
	if QL.Brand and QL.Brand.Badge then
		c.brand = QL.Brand.Badge(c)
		c.brand:SetPoint("BOTTOMLEFT", 16, 48)
		c.brand:Hide()
	end
	c.back = button(c, 80, 26)
	c.back:SetPoint("BOTTOMLEFT", 16, 14)
	c.back:SetScript("OnClick", function() QL.TourBack() end)
	c.next = button(c, 110, 26)
	c.next:SetPoint("BOTTOMRIGHT", -16, 14)
	c.next:SetActive(true)
	c.next:SetScript("OnClick", function() QL.TourNext() end)
	c.skip = CreateFrame("Button", nil, c)
	c.skip:SetSize(90, 20)
	c.skip:SetPoint("RIGHT", c.next, "LEFT", -10, 0)
	c.skip.text = T.Text(c.skip, 10, C.dim)
	c.skip.text:SetPoint("RIGHT")
	c.skip:SetScript("OnClick", function() QL.StopTour(true) end)
	c.skip:SetScript("OnEnter", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	c.skip:SetScript("OnLeave", function(self) self.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1) end)
	-- Escape skips (a pause for combat hides it too, without ending the tour)
	c:SetScript("OnHide", function() if tour.active and not tour.paused and not tour.redrawing then QL.StopTour(true) end end)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageTour") end
	c:Hide()
	return c
end

-- Drawing a step --------------------------------------------------------------------------------------

local function place(step)
	local target = step.target and select(2, pcall(step.target)) or nil
	local l, r, t, b = rectOf(target)
	card:ClearAllPoints()
	if not l then
		glow:Hide()
		card:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
		tour.highlighted = nil
		return
	end
	glow:ClearAllPoints()
	glow:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l - 6, t + 6)
	glow:SetSize(r - l + 12, t - b + 12)
	glow:Show()
	tour.highlighted = target
	local sw = UIParent:GetWidth() or 1920
	local sh = UIParent:GetHeight() or 1080
	local cw, ch = CARD_W, card:GetHeight() or 200
	local gap = 18
	local cy = math.max(ch / 2 + 10, math.min(sh - ch / 2 - 10, (t + b) / 2))
	local cx = (l + r) / 2
	if sw - r > cw + gap + 10 then
		card:SetPoint("LEFT", UIParent, "BOTTOMLEFT", r + gap, cy)
	elseif l > cw + gap + 10 then
		card:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", l - gap, cy)
	elseif b > ch + gap + 10 then
		card:SetPoint("TOP", UIParent, "BOTTOMLEFT", math.max(cw / 2 + 10, math.min(sw - cw / 2 - 10, cx)), b - gap)
	else
		card:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", math.max(cw / 2 + 10, math.min(sw - cw / 2 - 10, cx)), t + gap)
	end
end

local function draw()
	local step = STEPS[tour.index]
	if not step or not card then return end
	tour.redrawing = true
	local C = QL.Theme.C
	card.kicker:SetText(L("TUTORIAL") .. "  ·  " .. tour.index .. "/" .. #STEPS)
	card.title:SetText(L(step.title))
	card.text:SetText(L(step.text))
	for _, b in ipairs(card.langs) do b:SetActive(b.lang == tour.lang) end
	local last = tour.index == #STEPS
	card.back:SetLabel(L("Go back"))
	card.back:SetShown(tour.index > 1)
	card.next:SetLabel(L(last and "Finish" or "Next"))
	card.skip.text:SetText(L("Skip"))
	card.skip:SetShown(not last)
	if card.brand then card.brand:SetShown(tour.index == 1) end
	local textH = card.text:GetStringHeight() or 40
	local titleH = card.title:GetStringHeight() or 18
	card:SetHeight(14 + 12 + 6 + titleH + 8 + textH + 18 + 26 + 14 + (tour.index == 1 and 30 or 0))
	card:Show()
	place(step)
	tour.redrawing = false
	QL.tourShown = { id = step.id, highlighted = tour.highlighted ~= nil }
end

function QL.TourRedraw() if tour.active and not tour.paused then pcall(draw) end end

local function go(index)
	if index < 1 or index > #STEPS then return end
	local step = STEPS[index]
	tour.index = index
	closeNotNeeded(step)
	openNeeded(step)
	-- windows open a moment later (their own refresh): place the card when they stand
	draw()
	if C_Timer and C_Timer.After then
		C_Timer.After(0.15, function() if tour.active and tour.index == index then pcall(draw) end end)
	end
end

function QL.TourNext()
	if not tour.active then return end
	if tour.index >= #STEPS then QL.StopTour(true); return end
	go(tour.index + 1)
end

function QL.TourBack()
	if not tour.active or tour.index <= 1 then return end
	go(tour.index - 1)
end

function QL.StartTour(stepId, lang)
	if not CreateFrame then return false end
	if not card then card = buildCard(); glow = buildGlow() end
	tour.lang = (lang == "tr") and "tr" or "en" -- English unless the setup hands its language on
	tour.active, tour.paused = true, false
	tour.page = QL.DB().page
	local start = 1
	for i, s in ipairs(STEPS) do if s.id == stepId then start = i end end
	if InCombatLockdown and InCombatLockdown() then
		tour.paused = true
		tour.index = start
		return true
	end
	go(start)
	return true
end

function QL.StopTour(done)
	if not tour.active then return end
	tour.active = false
	tour.paused = false
	closeNotNeeded(nil)
	if card then card:Hide() end
	if glow then glow:Hide() end
	if tour.page and QL.DB().page ~= tour.page then QL.DB().page = tour.page end
	if done and type(QuestLineageDB) == "table" then QuestLineageDB.tourDone = true end
	QL.tourShown = nil
end

-- Combat: the tour waits ------------------------------------------------------------------------------

QL.Event("PLAYER_REGEN_DISABLED", function()
	if not tour.active then return end
	tour.paused = true
	if card then card:Hide() end
	if glow then glow:Hide() end
end)
QL.Event("PLAYER_REGEN_ENABLED", function()
	if not tour.active or not tour.paused then return end
	tour.paused = false
	go(math.max(1, tour.index))
end)

-- the language changes the card's text: draw it again
QL.On("SETTING_CHANGED", function(key)
	if key == "lang" then QL.TourRedraw() end
end)
