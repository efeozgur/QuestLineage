-- QuestLineage: the first-run tour. A short setup (language, theme, the route line, the parts on the
-- screen) and then a walk through the real windows: each step lights the element it talks about with
-- a glowing frame and shows a card beside it (Back / Next / Skip tour). Windows a step needs are
-- opened for it and closed again afterwards (unless they were open before). Shown once per account
-- (QuestLineageDB.tourDone); /ql tour (tur) and the settings' General page start it again. In combat
-- it waits; Escape skips it.
--   QL.StartTour(stepId)  QL.StopTour(done)  QL.TourNext()  QL.TourBack()  QL.TOUR_STEPS
-- Test hook QL.tourState.

local ADDON, QL = ...
local L = QL.L
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local tour = { index = 0, active = false, opened = {} }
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
	{ id = "welcome", section = "WELCOME", title = "Welcome to Quest Lineage",
		text = "A short tour: first a few choices, then a walk through what QuestLineage puts on your screen. It takes about two minutes; you can skip it now and start it again any time with /ql tour or from the settings." },
	{ id = "lang", section = "SETUP", setup = "lang", title = "Language",
		text = "QuestLineage speaks English and Turkish. Turkish needs the WoWTR addon (it brings the translated quest texts)." },
	{ id = "theme", section = "SETUP", setup = "theme", title = "Colours",
		text = "Pick the colours of every QuestLineage window. They change as you click." },
	{ id = "route", section = "SETUP", setup = "route", title = "The way on the maps",
		text = "How the way to your quest shows on the world map and the minimap, and how its line looks." },
	{ id = "parts", section = "SETUP", setup = "parts", title = "On your screen",
		text = "Which parts stay on your screen. Each one can be turned on or off again in the settings." },

	{ id = "minimap", section = "BASICS", title = "The minimap button",
		text = "Click: the QuestLineage window. Right-click: the settings. Shift-click: the \"Where?\" bar. Drag it round the minimap's rim.",
		target = function() return frameNamed("QuestLineageMinimapButton") end },
	{ id = "window", section = "BASICS", title = "The QuestLineage window", needs = { "main" }, prepare = page("quests"),
		text = "Your quests, their chains and where they lead. Every quest click also points the arrow at it.",
		target = mainWindow },
	{ id = "rail", section = "BASICS", title = "The lists", needs = { "main" },
		text = "My adventure, Quests (most XP first), Chains of your zone, your Class quests, Zones by level band, and Search (quests and creatures).",
		target = function() return mainPart("rail") end },
	{ id = "quests", section = "BASICS", title = "Quests", needs = { "main" }, prepare = page("quests"),
		text = "The quests you can do now. Filter by name; sort by XP, level or distance. The tick boxes build a route.",
		target = function() return mainPart("side") end },
	{ id = "tree", section = "BASICS", title = "The chain tree", needs = { "main" }, prepare = page("chains"),
		text = "A quest's whole chain as a family tree: what comes before it, what it opens, what it closes for good. Drag to move, wheel to scroll.",
		target = function() return mainPart("main") end },
	{ id = "detail", section = "BASICS", title = "The detail panel", needs = { "main" },
		text = "The quest giver in 3D, the objectives, the story, the rewards and how to get there (flight paths, boats, the hearthstone).",
		target = function() local i = mainPart("inspector"); return i and i.frame end },
	{ id = "zones", section = "BASICS", title = "Zones", needs = { "main" }, prepare = page("zones"),
		text = "Every zone with quests for you, by level band; open one to see its quests on its map.",
		target = function() return mainPart("side") end },
	{ id = "dungeons", section = "BASICS", title = "Dungeons", needs = { "main" }, prepare = page("dungeons"),
		text = "Every dungeon, raid and battleground with quests for you. Open one: its quests, an arrow to its entrance and one click to put them into your route.",
		target = function() return mainPart("side") end },
	{ id = "card", section = "BASICS", title = "At a quest giver",
		text = "When you talk to an NPC, QuestLineage's own card shows the offer: the chain it belongs to, warnings (too high, closes another quest), the objectives and the rewards." },

	{ id = "arrow", section = "TRAVELLING", title = "The arrow", needs = { "arrow" },
		text = "It points at the quest you picked, along the roads, and counts the yards. Right-click it to stop it; drag it anywhere.",
		target = function() return frameNamed("QuestLineageArrow") end },
	{ id = "current", section = "TRAVELLING", title = "The current quest window",
		text = "The quest you are on: its objectives, what you can do nearby and what comes next; below it your other quests. The gear tab opens the settings, the lock pins the window; beside it, Route planner opens My adventure and Zone progress shows how much of your zone is done.",
		target = function() return frameNamed("QuestLineageCurrent") end },
	{ id = "adventure", section = "TRAVELLING", title = "My adventure", needs = { "main" }, prepare = page("adventure"),
		text = "A plan for the quests around you: pick up, do, turn in, nearest first, with nearby work before going back to hand in. Start it as a guide and the arrow leads stop by stop.",
		target = function() return mainPart("adventurePage") or mainWindow() end },
	{ id = "routes", section = "TRAVELLING", title = "My routes", needs = { "routes" },
		text = "Up to ten routes: a new route never drops the running one, it waits here. Continue, keep waiting, stop or delete.",
		target = function() return frameNamed("QuestLineageRoutes") end },
	{ id = "where", section = "TRAVELLING", title = "The \"Where?\" bar",
		text = "One click: the arrow turns to the nearest repair, inn, flight master, trainer or mailbox, and the world map marks it. Click again for the next one.",
		target = function() return frameNamed("QuestLineageQuickBar") end },
	{ id = "maps", section = "TRAVELLING", title = "On the maps",
		text = "The way to your quest shows on the world map and the minimap, with your quest's objective areas. The Route page of the settings chooses how." },
	{ id = "nearby", section = "TRAVELLING", title = "New quests nearby",
		text = "While you travel, a card tells you about quests for your level around you that you have not taken yet. A click shows them in a window: what each asks, where it starts, what it gives." },

	{ id = "actions", section = "EXTRAS", title = "Quest items and targets",
		text = "A small panel for the current quest: its usable items as buttons, and the creatures it needs (with what they drop); a click targets one. Both can be bound to keys.",
		target = function() return frameNamed("QuestLineageQuestActions") end },
	{ id = "gear", section = "EXTRAS", title = "Your gear", needs = { "gear" },
		text = "Every slot against your level, the quest rewards that beat what you wear, and the last auction house scan. At the auction house, a \"For you\" panel finds upgrades to buy.",
		target = function() return frameNamed("QuestLineageGear") end },
	{ id = "more", section = "EXTRAS", title = "And more",
		text = "Ore veins and herbs around you on the maps (with Mining or Herbalism), a card at each level up naming your new class skills, quest badges on nameplates, quest items marked in your bags." },
	{ id = "settings", section = "EXTRAS", title = "The settings", needs = { "settings" },
		text = "Everything can be changed here, page by page. That is the end of the tour: have a good adventure!",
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
	c.body = CreateFrame("Frame", nil, c)
	c.body:SetPoint("TOPLEFT", c.text, "BOTTOMLEFT", 0, -10)
	c.body:SetSize(CARD_W - 32, 1)
	c.body.parts = {}
	c.dots = {}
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

-- Setup controls -----------------------------------------------------------------------------------

local function clearBody()
	for _, p in ipairs(card.body.parts) do p:Hide() end
	card.body.parts = {}
	card.body.used = card.body.used or {}
	card.body.n = 0
end

-- a choice button (lit while chosen); x/y inside the body
local function choice(label, on, x, y, w, onClick, enabled)
	local body = card.body
	body.n = body.n + 1
	local b = body.used[body.n]
	if not b then b = button(body, w, 22); body.used[body.n] = b end
	b:SetSize(w, 22)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", body, "TOPLEFT", x, -y)
	b:SetLabel((on and "✓ " or "") .. label)
	b:SetActive(on and true or false)
	b:SetEnabled(enabled ~= false)
	b:SetAlpha(enabled == false and 0.45 or 1)
	b:SetScript("OnClick", function() onClick(); QL.TourRedraw() end)
	b:Show()
	body.parts[#body.parts + 1] = b
	return b
end

local SETUP = {}
SETUP.lang = function()
	local db = QL.DB()
	local h = 0
	choice("English", db.lang ~= "tr", 0, h, 145, function() QL.Set("lang", "en") end)
	choice("Türkçe", db.lang == "tr", 153, h, 145, function() QL.Set("lang", "tr") end, QL.HasWoWTR and QL.HasWoWTR())
	return 26
end
SETUP.theme = function()
	local db = QL.DB()
	local y = 0
	for i, th in ipairs(QL.Theme.THEMES or {}) do
		local col = (i - 1) % 2
		choice(L(th.label), (db.theme or "night") == th.id, col * 153, y, 145, function() QL.Set("theme", th.id) end)
		if col == 1 then y = y + 26 end
	end
	if #(QL.Theme.THEMES or {}) % 2 == 1 then y = y + 26 end
	return y
end
SETUP.route = function()
	local db = QL.DB()
	local y = 0
	local shows = {
		{ "both", "Line on both maps" }, { "icons", "Icons only" }, { "minimap", "Line: minimap only" },
		{ "world", "Line: world map only" }, { "none", "Nothing on the maps" },
	}
	for i, s in ipairs(shows) do
		local col = (i - 1) % 2
		choice(L(s[2]), (db.routeShow or "both") == s[1], col * 153, y, 145, function() QL.Set("routeShow", s[1]) end)
		if col == 1 then y = y + 26 end
	end
	y = y + 26 + 6
	local styles = { { "glow", "Glowing" }, { "thin", "Thin solid" }, { "dashed", "Dashed" }, { "dotted", "Dotted" }, { "arrows", "Arrows" } }
	for i, s in ipairs(styles) do
		local col = (i - 1) % 2
		choice(L(s[2]), (db.routeLineStyle or "glow") == s[1], col * 153, y, 145, function() QL.Set("routeLineStyle", s[1]) end)
		if col == 1 then y = y + 26 end
	end
	return y + 26
end
SETUP.parts = function()
	local db = QL.DB()
	local parts = {
		{ "currentQuest", "The current quest window" }, { "quickBar", "The \"Where?\" bar" },
		{ "questActions", "Quest items and targets" }, { "hideGameTracker", "Hide the game's quest tracker" },
		{ "hideGameQuestFrame", "QuestLineage's window at quest givers (the game's hidden)" },
	}
	local y = 0
	for _, p in ipairs(parts) do
		local on = db[p[1]] ~= false
		choice(L(p[2]), on, 0, y, CARD_W - 32, function()
			QL.Set(p[1], not on)
			-- QuestLineage's window at quest givers needs its quest card on
			if p[1] == "hideGameQuestFrame" and not on then QL.Set("questCard", true) end
		end)
		y = y + 26
	end
	return y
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

local SECTION = { WELCOME = "WELCOME", SETUP = "SETUP", BASICS = "BASICS", TRAVELLING = "TRAVELLING", EXTRAS = "EXTRAS" }

local function draw()
	local step = STEPS[tour.index]
	if not step or not card then return end
	tour.redrawing = true
	local C = QL.Theme.C
	card.kicker:SetText(L(SECTION[step.section] or step.section) .. "  ·  " .. tour.index .. "/" .. #STEPS)
	card.title:SetText(L(step.title))
	card.text:SetText(L(step.text))
	clearBody()
	local bodyH = step.setup and SETUP[step.setup] and SETUP[step.setup]() or 0
	card.body:SetHeight(math.max(1, bodyH))
	local last = tour.index == #STEPS
	card.back:SetLabel(L("Back"))
	card.back:SetShown(tour.index > 1)
	card.next:SetLabel(L(tour.index == 1 and "Let's go" or (last and "Finish" or "Next")))
	card.skip.text:SetText(L(tour.index == 1 and "Not now" or "Skip tour"))
	card.skip:SetShown(not last)
	if card.brand then card.brand:SetShown(tour.index == 1) end
	local textH = card.text:GetStringHeight() or 40
	local titleH = card.title:GetStringHeight() or 18
	card:SetHeight(14 + 12 + 6 + titleH + 8 + textH + (bodyH > 0 and (10 + bodyH) or 0) + 18 + 26 + 14 + (tour.index == 1 and 30 or 0))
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

function QL.StartTour(stepId)
	if not CreateFrame then return false end
	if not card then card = buildCard(); glow = buildGlow() end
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

-- The first start: once per account ---------------------------------------------------------------

local entered = false
QL.Event("PLAYER_ENTERING_WORLD", function()
	if entered then return end
	entered = true
	if type(QuestLineageDB) == "table" and QuestLineageDB.tourDone then return end
	local function begin()
		if tour.active or (type(QuestLineageDB) == "table" and QuestLineageDB.tourDone) then return end
		if QL.WhenIndexed then QL.WhenIndexed(function() pcall(QL.StartTour) end) else pcall(QL.StartTour) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(4, begin) else begin() end
end)

-- languages and themes change the card's text and colours: draw it again
QL.On("SETTING_CHANGED", function(key)
	if key == "lang" or key == "theme" then QL.TourRedraw() end
end)
