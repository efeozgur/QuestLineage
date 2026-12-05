-- QuestLineage: the setup wizard. Shown once on a first start (in place of the old tour's setup steps),
-- again with /ql setup (kurulum) and from the General settings. Five pages, every choice applied at
-- once (QL.Set): Language, Maps (how the way shows, the walking path, Questie's icons), Route line
-- (the style tiles of the settings), On your screen (a few switches) and Ready (start the tutorial).
-- Layout from PoleFoto/onizleme-kurulum.png (the user's pick): steps on the left, the page on the right,
-- Skip / Back / Next at the bottom, an EN | TR switch at the top right. The wizard's own language
-- starts English and works without WoWTR (QL.LT); the addon's language is chosen on page 1.
--   QL.ShowSetup(page)  QL.HideSetup(done)  QL.SetupGo(page)  QL.CheckSetup()
-- Test hooks QL.setupWindow, QL.setupState = { page, lang, shown }.

local ADDON, QL = ...
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local W, H = 780, 520
local SIDE_W = 230
local FOOT_H = 64

local state = { page = 1, lang = "en", shown = false }
QL.setupState = state
local win

local function T_(text) return QL.LT(text, state.lang) end

local PAGES = {
	{ key = "lang", title = "Language", sub = "English or Türkçe", head = "Language",
		text = "QuestLineage speaks English and Turkish. Turkish needs the WoWTR addon: it brings the translated quest texts." },
	{ key = "maps", title = "Maps", sub = "How the way shows", head = "The way on the maps",
		text = "How QuestLineage shows the way to your next quest." },
	{ key = "line", title = "Route line", sub = "Pick its look", head = "The route line",
		text = "How the line to your next point looks on the world map and the minimap. The tiles move as the line does." },
	{ key = "screen", title = "On your screen", sub = "What stays visible", head = "On your screen",
		text = "What QuestLineage puts on your screen. Each one can be turned on or off again in the settings." },
	{ key = "ready", title = "Ready", sub = "Start the tutorial", head = "You are ready",
		text = "A short tutorial shows where everything is, in eight steps." },
}

local SHOWS = {
	{ "both", "Both maps", "Line on the world map and the minimap" },
	{ "minimap", "Minimap only", "World map: icons" },
	{ "world", "World map only", "Minimap: icons" },
	{ "icons", "Icons only", "No line, the stops alone" },
	{ "none", "Nothing", "The arrow alone" },
}
local SCREEN = {
	{ "questCard", "Quest card at NPCs", "QuestLineage's own window at quest givers: the chain, each task, the rewards" },
	{ "hideGameQuestFrame", "Hide the game's quest window", "Only the card shows while you talk to a quest giver" },
	{ "hideGameTracker", "Hide the game's quest tracker", "The steps window takes its place" },
	{ "quickBar", "The Where? bar", "One click: the nearest repair, inn, flight master or trainer" },
	{ "nameplates", "Nameplate badges", "A counter above the creatures your quests need" },
	{ "nearbyOffers", "New quests nearby", "A card when quests for your level are close and not taken yet" },
	{ "minimapButton", "Minimap button", "Click: QuestLineage · Right-click: the settings" },
}

-- Small parts ---------------------------------------------------------------------------------------------

-- a switch: a pill with a knob, on the right of a row
local function switch(parent)
	local T, C = QL.Theme, QL.Theme.C
	local s = CreateFrame("Button", nil, parent)
	s:SetSize(44, 22)
	s.face = T.RoundCard(s, C.line, C.line, 11)
	s.knob = s:CreateTexture(nil, "OVERLAY")
	s.knob:SetTexture(MEDIA .. "disc")
	s.knob:SetSize(18, 18)
	function s:SetOn(on)
		self.on = on and true or false
		local c = self.on and C.accent or C.line
		self.face:SetFill(c); self.face:SetLine(c)
		self.knob:ClearAllPoints()
		self.knob:SetPoint("CENTER", self, "LEFT", self.on and 33 or 11, 0)
		self.knob:SetVertexColor(1, 1, 1, self.on and 1 or 0.8)
	end
	s:SetOn(false)
	return s
end

-- an option card: a radio, a title and a line under it; chosen = gold edge
local function optionCard(parent, w, h)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.face = T.RoundCard(b, C.canvas, C.line, 10)
	b.ring = b:CreateTexture(nil, "ARTWORK")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetSize(16, 16)
	b.ring:SetPoint("TOPLEFT", 14, -14)
	b.dot = b:CreateTexture(nil, "OVERLAY")
	b.dot:SetTexture(MEDIA .. "disc")
	b.dot:SetSize(8, 8)
	b.dot:SetPoint("CENTER", b.ring, "CENTER")
	b.title = T.Text(b, 13, C.text, nil, true)
	b.title:SetPoint("TOPLEFT", 40, -13)
	b.title:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.title:SetJustifyH("LEFT")
	b.sub = T.Text(b, 11, C.muted)
	b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -5)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.sub:SetJustifyH("LEFT")
	if b.sub.SetWordWrap then b.sub:SetWordWrap(true) end
	function b:SetChosen(on, enabled)
		self.chosen = on and true or false
		local a = C.accent
		self.face:SetFill(on and (C.cardFocus or C.card) or C.canvas)
		self.face:SetLine(on and a or (self.over and C.muted or C.line))
		local r = on and a or C.muted
		self.ring:SetVertexColor(r[1], r[2], r[3], 1)
		self.dot:SetVertexColor(a[1], a[2], a[3], 1)
		self.dot:SetShown(on)
		self:SetAlpha(enabled == false and 0.45 or 1)
	end
	b:SetScript("OnEnter", function(self) self.over = true; self:SetChosen(self.chosen, self.enabledFlag) end)
	b:SetScript("OnLeave", function(self) self.over = nil; self:SetChosen(self.chosen, self.enabledFlag) end)
	return b
end

-- a row with a title, a line under it and a switch on the right
local function switchRow(parent, w)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(w, 46)
	r.title = T.Text(r, 13, C.text)
	r.title:SetPoint("TOPLEFT", 0, -4)
	r.title:SetPoint("RIGHT", r, "RIGHT", -60, 0)
	r.title:SetJustifyH("LEFT")
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -60, 0)
	r.sub:SetJustifyH("LEFT")
	r.switch = switch(r)
	r.switch:SetPoint("RIGHT", r, "RIGHT", -4, 0)
	return r
end

-- The pages ---------------------------------------------------------------------------------------------

local BUILD, FILL = {}, {}

BUILD.lang = function(p)
	p.cards = {}
	for i, lang in ipairs({ "en", "tr" }) do
		local b = optionCard(p, 250, 74)
		b:SetPoint("TOPLEFT", (i - 1) * 266, 0)
		b.lang = lang
		b:SetScript("OnClick", function(self)
			if self.lang == "tr" and not (QL.HasWoWTR and QL.HasWoWTR()) then return end
			QL.Set("lang", self.lang)
			state.lang = self.lang -- the wizard follows the addon's language when it is chosen here
			QL.SetupRedraw()
		end)
		p.cards[i] = b
	end
	p.note = QL.Theme.Text(p, 11, QL.Theme.C.dim)
	p.note:SetPoint("TOPLEFT", 0, -96)
	p.note:SetPoint("RIGHT", p, "RIGHT", 0, 0)
	p.note:SetJustifyH("LEFT")
	if p.note.SetWordWrap then p.note:SetWordWrap(true) end
end
FILL.lang = function(p)
	local cur = QL.DB().lang == "tr" and "tr" or "en"
	local hasTR = QL.HasWoWTR and QL.HasWoWTR()
	p.cards[1].title:SetText("English"); p.cards[1].sub:SetText(T_("The interface in English"))
	p.cards[2].title:SetText("Türkçe")
	p.cards[2].sub:SetText(hasTR and T_("The interface and the quest texts in Turkish") or T_("Needs the WoWTR addon"))
	for _, b in ipairs(p.cards) do
		b.enabledFlag = not (b.lang == "tr" and not hasTR)
		b:SetChosen(cur == b.lang, b.enabledFlag)
	end
	p.note:SetText(T_("This setup and the tutorial can switch language any time with EN | TR above."))
end

BUILD.maps = function(p)
	p.cards = {}
	for i, s in ipairs(SHOWS) do
		local b = optionCard(p, 160, 66)
		local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
		b:SetPoint("TOPLEFT", col * 172, -row * 76)
		b.value = s[1]
		b:SetScript("OnClick", function(self) QL.Set("routeShow", self.value); QL.SetupRedraw() end)
		p.cards[i] = b
	end
	p.walk = switchRow(p, 500)
	p.walk:SetPoint("TOPLEFT", 0, -168)
	p.walk.switch:SetScript("OnClick", function(self) QL.Set("walkPaths", not self.on); QL.SetupRedraw() end)
	p.questie = switchRow(p, 500)
	p.questie:SetPoint("TOPLEFT", 0, -222)
	p.questie.switch:SetScript("OnClick", function(self) QL.Set("yieldToQuestie", not self.on); QL.SetupRedraw() end)
end
FILL.maps = function(p)
	local db = QL.DB()
	local cur = db.routeShow or "both"
	for i, s in ipairs(SHOWS) do
		local b = p.cards[i]
		b.title:SetText(T_(s[2])); b.sub:SetText(T_(s[3]))
		b.enabledFlag = true
		b:SetChosen(cur == s[1], true)
	end
	p.walk.title:SetText(T_("Follow the walking path"))
	p.walk.sub:SetText(T_("Round hills and buildings, else along the roads"))
	p.walk.switch:SetOn(db.walkPaths ~= false)
	local questie = QL.QuestieLoaded and QL.QuestieLoaded()
	p.questie:SetShown(questie and true or false)
	p.questie.title:SetText(T_("Leave quest icons to Questie"))
	p.questie.sub:SetText(T_("Questie is loaded: its icons on the maps, not ours"))
	p.questie.switch:SetOn(db.yieldToQuestie ~= false)
end

BUILD.line = function(p)
	if QL.NewRouteStyleTiles then
		p.tiles = QL.NewRouteStyleTiles(p, 4, T_)
		if p.tiles then
			p.tiles:SetPoint("TOPLEFT", 0, 0)
			p.tiles:SetPoint("RIGHT", p, "RIGHT", 0, 0)
		end
	end
end
FILL.line = function(p)
	if p.tiles then p.tiles.Refresh(); p.tiles.Layout() end
end

BUILD.screen = function(p)
	p.rows = {}
	for i, e in ipairs(SCREEN) do
		local r = switchRow(p, 500)
		r:SetPoint("TOPLEFT", 0, -(i - 1) * 46)
		r.key = e[1]
		r.switch:SetScript("OnClick", function(self)
			QL.Set(r.key, not self.on)
			-- the game's quest window can only be hidden while the card is on
			if r.key == "hideGameQuestFrame" and not self.on then QL.Set("questCard", true) end
			QL.SetupRedraw()
		end)
		p.rows[i] = r
	end
end
FILL.screen = function(p)
	local db = QL.DB()
	for i, e in ipairs(SCREEN) do
		local r = p.rows[i]
		r.title:SetText(T_(e[2])); r.sub:SetText(T_(e[3]))
		r.switch:SetOn(db[e[1]] ~= false)
	end
end

BUILD.ready = function(p)
	local T, C = QL.Theme, QL.Theme.C
	p.summary = T.Text(p, 13, C.text)
	p.summary:SetPoint("TOPLEFT", 0, 0)
	p.summary:SetPoint("RIGHT", p, "RIGHT", 0, 0)
	p.summary:SetJustifyH("LEFT")
	if p.summary.SetWordWrap then p.summary:SetWordWrap(true) end
	p.tour = T.ModernButton(p, 220, 40, true)
	p.tour:SetPoint("TOPLEFT", 0, -100)
	p.tour:SetScript("OnClick", function()
		local lang = state.lang
		QL.HideSetup(true)
		if QL.StartTour then QL.StartTour(nil, lang) end
	end)
	p.note = T.Text(p, 11, C.dim)
	p.note:SetPoint("TOPLEFT", 0, -160)
	p.note:SetPoint("RIGHT", p, "RIGHT", 0, 0)
	p.note:SetJustifyH("LEFT")
	if p.note.SetWordWrap then p.note:SetWordWrap(true) end
end
FILL.ready = function(p)
	local db = QL.DB()
	local show = db.routeShow or "both"
	local showName
	for _, s in ipairs(SHOWS) do if s[1] == show then showName = T_(s[2]) end end
	local styleName = db.routeLineStyle or "glow"
	local hex = QL.Theme.Hex(QL.Theme.C.muted)
	p.summary:SetText(hex .. T_("Language") .. ":|r  " .. (db.lang == "tr" and "Türkçe" or "English") .. "\n"
		.. hex .. T_("The way on the maps") .. ":|r  " .. (showName or show) .. "\n"
		.. hex .. T_("Line style") .. ":|r  " .. styleName)
	p.tour:SetLabel(T_("Start the tutorial"))
	p.note:SetText(T_("Everything can be changed later in the settings; /ql setup opens this setup again."))
end

-- The window ---------------------------------------------------------------------------------------------

local function build()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageSetup", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 20)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f.face = T.RoundCard(f, C.bg, C.line, 14)
	local top = f:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", SIDE_W + 1, -1); top:SetPoint("TOPRIGHT", -14, -1)
	top:SetHeight(3)
	T.Color(top, C.accent)
	-- the left column: the mark, the steps, a note
	local side = CreateFrame("Frame", nil, f)
	side:SetPoint("TOPLEFT", 1, -1); side:SetPoint("BOTTOMLEFT", 1, 1)
	side:SetWidth(SIDE_W)
	side.face = T.RoundCard(side, C.sidebar or C.panel or C.bg, C.sidebar or C.panel or C.bg, 14)
	local edge = f:CreateTexture(nil, "BORDER")
	edge:SetTexture(T.WHITE)
	edge:SetPoint("TOPLEFT", SIDE_W, 0); edge:SetPoint("BOTTOMLEFT", SIDE_W, 0)
	edge:SetWidth(1)
	T.Color(edge, C.line)
	f.mark = side:CreateTexture(nil, "ARTWORK")
	f.mark:SetTexture(MEDIA .. "ozgurx")
	f.mark:SetSize(34, 34)
	f.mark:SetPoint("TOPLEFT", 20, -24)
	f.name = T.Text(side, 16, C.text, nil, true)
	f.name:SetPoint("TOPLEFT", f.mark, "TOPRIGHT", 10, 0)
	f.name:SetText("QuestLineage")
	f.version = T.Text(side, 11, C.muted)
	f.version:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
	f.steps = {}
	for i = 1, #PAGES do
		local b = CreateFrame("Button", nil, side)
		b:SetSize(SIDE_W - 24, 50)
		b:SetPoint("TOPLEFT", 12, -84 - (i - 1) * 56)
		b.bg = T.RoundCard(b, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 10)
		b.bar = b:CreateTexture(nil, "ARTWORK")
		b.bar:SetTexture(T.WHITE)
		b.bar:SetPoint("TOPLEFT", 0, -6); b.bar:SetPoint("BOTTOMLEFT", 0, 6)
		b.bar:SetWidth(3)
		T.Color(b.bar, C.accent)
		b.disc = b:CreateTexture(nil, "ARTWORK")
		b.disc:SetTexture(MEDIA .. "disc")
		b.disc:SetSize(26, 26)
		b.disc:SetPoint("LEFT", 14, 0)
		b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
		b.ring:SetTexture(MEDIA .. "ring")
		b.ring:SetAllPoints(b.disc)
		b.num = T.Text(b, 12, C.text, "OVERLAY", true)
		b.num:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
		b.tick = b:CreateTexture(nil, "OVERLAY", nil, 2)
		b.tick:SetTexture(MEDIA .. "step_check")
		b.tick:SetSize(14, 14)
		b.tick:SetPoint("CENTER", b.disc, "CENTER")
		b.title = T.Text(b, 13, C.text)
		b.title:SetPoint("TOPLEFT", 50, -9)
		b.sub = T.Text(b, 10, C.dim)
		b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3)
		b:SetScript("OnClick", function() QL.SetupGo(i) end)
		f.steps[i] = b
	end
	f.sideNote = T.Text(side, 10, C.dim)
	f.sideNote:SetPoint("BOTTOMLEFT", 20, 18)
	f.sideNote:SetPoint("RIGHT", side, "RIGHT", -14, 0)
	f.sideNote:SetJustifyH("LEFT")
	if f.sideNote.SetWordWrap then f.sideNote:SetWordWrap(true) end
	-- the header: step n of 5, title, a line; EN | TR and close on the right
	local X = SIDE_W + 30
	f.kicker = T.Text(f, 11, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", X, -26)
	f.title = T.Text(f, 22, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -6)
	f.title:SetPoint("RIGHT", f, "RIGHT", -150, 0)
	f.title:SetJustifyH("LEFT")
	f.text = T.Text(f, 13, C.muted)
	f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -8)
	f.text:SetPoint("RIGHT", f, "RIGHT", -30, 0)
	f.text:SetJustifyH("LEFT")
	if f.text.SetWordWrap then f.text:SetWordWrap(true) end
	f.langs = {}
	for i, lang in ipairs({ "en", "tr" }) do
		local b = T.ModernButton(f, 44, 24)
		b:SetPoint("TOPRIGHT", -56 - (2 - i) * 48, -22)
		b:SetLabel(lang:upper())
		b.lang = lang
		b:SetScript("OnClick", function(self) state.lang = self.lang; QL.SetupRedraw() end)
		f.langs[i] = b
	end
	f.close = T.CloseButton and T.CloseButton(f) or T.ModernButton(f, 28, 28)
	f.close:SetPoint("TOPRIGHT", -14, -16)
	f.close:SetScript("OnClick", function() QL.HideSetup(true) end)
	-- the page area
	f.body = CreateFrame("Frame", nil, f)
	f.body:SetPoint("TOPLEFT", X, -124)
	f.body:SetPoint("BOTTOMRIGHT", -30, FOOT_H + 12)
	f.pages = {}
	for i, def in ipairs(PAGES) do
		local p = CreateFrame("Frame", nil, f.body)
		p:SetAllPoints(f.body)
		p:Hide()
		BUILD[def.key](p)
		f.pages[i] = p
	end
	-- the footer: Skip on the left, the dots, Back and Next on the right
	local line = f:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetPoint("BOTTOMLEFT", SIDE_W + 1, FOOT_H); line:SetPoint("BOTTOMRIGHT", -1, FOOT_H)
	line:SetHeight(1)
	T.Color(line, C.line)
	f.skip = CreateFrame("Button", nil, f)
	f.skip:SetSize(120, 24)
	f.skip:SetPoint("BOTTOMLEFT", X, 20)
	f.skip.text = T.Text(f.skip, 13, C.muted)
	f.skip.text:SetPoint("LEFT")
	f.skip:SetScript("OnClick", function() QL.HideSetup(true) end)
	f.skip:SetScript("OnEnter", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	f.skip:SetScript("OnLeave", function(self) self.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1) end)
	f.dots = {}
	for i = 1, #PAGES do
		local d = f:CreateTexture(nil, "ARTWORK")
		d:SetTexture(MEDIA .. "disc")
		d:SetSize(8, 8)
		d:SetPoint("BOTTOMLEFT", X + 140 + (i - 1) * 16, 28)
		f.dots[i] = d
	end
	f.next = T.ModernButton(f, 150, 38, true)
	f.next:SetPoint("BOTTOMRIGHT", -30, 13)
	f.next:SetScript("OnClick", function()
		if state.page >= #PAGES then QL.HideSetup(true) else QL.SetupGo(state.page + 1) end
	end)
	f.back = T.ModernButton(f, 120, 38)
	f.back:SetPoint("RIGHT", f.next, "LEFT", -12, 0)
	f.back:SetScript("OnClick", function() QL.SetupGo(state.page - 1) end)
	-- Escape skips the setup (seen)
	f:SetScript("OnHide", function() if state.shown and not state.closing then QL.HideSetup(true) end end)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageSetup") end
	f:Hide()
	return f
end

local function draw()
	if not win then return end
	local T, C = QL.Theme, QL.Theme.C
	local page = state.page
	local def = PAGES[page]
	win.version:SetText(T_("Setup") .. "  ·  " .. tostring(QL.version or ""))
	for i, b in ipairs(win.steps) do
		local d = PAGES[i]
		local on, done = i == page, i < page
		b.title:SetText(T_(d.title))
		b.sub:SetText(T_(d.sub))
		b.bg:SetFill(on and (C.cardFocus or C.card) or { 0, 0, 0, 0 })
		b.bar:SetShown(on)
		local dc = done and (T.STATUS and T.STATUS.done or C.accent) or (on and C.accent or C.canvas)
		b.disc:SetVertexColor(dc[1], dc[2], dc[3], 1)
		local rc = (on or done) and dc or C.line
		b.ring:SetVertexColor(rc[1], rc[2], rc[3], 1)
		b.num:SetText(tostring(i))
		b.num:SetShown(not done)
		local nc = on and { 0.1, 0.09, 0.05 } or C.muted
		b.num:SetTextColor(nc[1], nc[2], nc[3], 1)
		b.tick:SetShown(done)
		b.tick:SetVertexColor(C.canvas[1], C.canvas[2], C.canvas[3], 1)
		local tc = (on or done) and C.text or C.muted
		b.title:SetTextColor(tc[1], tc[2], tc[3], 1)
	end
	win.sideNote:SetText(T_("Everything can be changed later in the settings · /ql setup"))
	win.kicker:SetText(T_("STEP %d OF %d"):format(page, #PAGES))
	win.title:SetText(T_(def.head))
	win.text:SetText(T_(def.text))
	for _, b in ipairs(win.langs) do b:SetActive(b.lang == state.lang) end
	for i, p in ipairs(win.pages) do p:SetShown(i == page) end
	FILL[def.key](win.pages[page])
	win.skip.text:SetText(T_("Skip setup"))
	win.skip:SetShown(page < #PAGES)
	for i, d in ipairs(win.dots) do
		local c = i == page and C.accent or (i < page and (T.STATUS and T.STATUS.done or C.accent) or C.line)
		d:SetVertexColor(c[1], c[2], c[3], 1)
	end
	win.back:SetLabel("‹  " .. T_("Go back"))
	win.back:SetShown(page > 1)
	win.next:SetLabel(page >= #PAGES and T_("Finish") or (T_("Next") .. "  ›"))
	state.title = def.head
end

function QL.SetupRedraw() if win and win:IsShown() then pcall(draw) end end

function QL.SetupGo(page)
	if page < 1 or page > #PAGES then return end
	state.page = page
	QL.SetupRedraw()
end

function QL.ShowSetup(page)
	if not CreateFrame then return nil end
	if not win then win = build(); QL.setupWindow = win end
	state.page = page or 1
	state.lang = "en" -- the wizard always starts in English; EN | TR switches it
	state.shown = true
	win:Show()
	pcall(draw)
	return win
end

-- done: seen (a first start does not show it again; the old tour's flag, so What's new and the other
-- first-run waits keep working)
function QL.HideSetup(done)
	if done and type(QuestLineageDB) == "table" then
		QuestLineageDB.tourDone = true
		QuestLineageDB.setupDone = true
	end
	state.closing = true
	if win then win:Hide() end
	state.closing = nil
	state.shown = false
end

-- The first start: once per account, after the data is ready, never in combat
local entered = false
function QL.CheckSetup()
	if type(QuestLineageDB) == "table" and QuestLineageDB.tourDone then return false end
	if InCombatLockdown and InCombatLockdown() then
		QL.Event("PLAYER_REGEN_ENABLED", function()
			if not state.shown and type(QuestLineageDB) == "table" and not QuestLineageDB.tourDone then pcall(QL.ShowSetup) end
		end)
		return false
	end
	QL.ShowSetup()
	return true
end
QL.Event("PLAYER_ENTERING_WORLD", function()
	if entered then return end
	entered = true
	if type(QuestLineageDB) == "table" and QuestLineageDB.tourDone then return end
	local function begin()
		if QL.WhenIndexed then QL.WhenIndexed(function() pcall(QL.CheckSetup) end) else pcall(QL.CheckSetup) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(4, begin) else begin() end
end)
