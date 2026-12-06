-- What's new: a window of sliding pages telling what changed in this version, shown once after an
-- update (setting whatsNewAuto), again with /ql yenilikler (news), the General settings' button and
-- the "NEW" badge in the main window's header.
--
-- The pages are data (QL.WHATS_NEW): when a version is released, write its pages here together with
-- CHANGELOG.md. Each page: tag new | better | fix, a title, two to four points, a scene (a big icon
-- and up to three chips, drawn with QuestLineage's own icons) and an optional "Try it" action.
-- Length: about four pages, two or three short points each (seven was too long, one line too short).
-- Reading comes first: the pages never move on by themselves.
--
-- A new player sees the first-run tour (Tour.lua) instead: the version is then marked as seen.
-- QuestLineageDB.whatsNewSeen = the version last seen. Event WHATS_NEW_SEEN when it is set.
-- Test hooks: QL.whatsNewWindow, QL.whatsNewShown = { index, total, title }.

local ADDON, QL = ...
local L = QL.L

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

QL.WHATS_NEW = {
	version = "0.3.4",
	teaser = "Text size for every window, a steps window you can resize and scroll, a violet arrow while you do a quest",
	slides = {
		{ tag = "new", title = "Text size and a window you can resize", icon = "nav_plan", chips = { "Appearance", "Steps" },
			points = {
				"One setting makes the text of every window 90% to 150%; A- and A+ are in the steps window's menu.",
				"Drag the steps window's corner sideways for the width and down for the height; what does not fit scrolls.",
			},
			try = function() if QL.OpenOptions then QL.OpenOptions("appearance") end end },
		{ tag = "new", title = "The arrow knows when you work", icon = "arrow", chips = { "Arrow" },
			points = {
				"While the arrow leads you to a quest's objective it is violet; at the pick-up and the hand-in it has its usual colour again.",
				"Pick another colour, or switch it off, in the Arrow settings.",
			},
			try = function() if QL.OpenOptions then QL.OpenOptions("arrow") end end },
		{ tag = "new", title = "Not in your route?", icon = "nav_chains", chips = { "Quest card" },
			points = {
				"While a route runs, taking a quest the route does not have asks first: take it, take it and add it to the route, or cancel.",
				"You can switch the question off in the settings.",
			},
			try = function() if QL.OpenOptions then QL.OpenOptions("npc") end end },
		{ tag = "better", title = "A badge you can read", icon = "nav_zones", chips = { "Nameplates" },
			points = {
				"The picture sits on a solid dark tile and stays clear on nameplates the game fades.",
				"A new slider moves the whole badge up or down.",
			},
			try = function() if QL.OpenOptions then QL.OpenOptions("plates") end end },
	},
}

-- "NEW" dots on the features themselves (QL.NewDot): a key per spot, shown for this version only
QL.NEW_SPOTS = {
	optionsRoutePlan = { version = "0.3.2", tip = "New: creature levels and route order settings" },
}

local TAGS = { new = "NEW", better = "BETTER", fix = "FIX" }
local W, H = 640, 380
local TEXT_X, TEXT_W = 196, 404
local SLIDE_TIME = 0.25

local win

-- Seen -------------------------------------------------------------------------------------------------

function QL.WhatsNewUnseen()
	local db = QuestLineageDB
	return type(db) == "table" and db.whatsNewSeen ~= QL.WHATS_NEW.version
end

function QL.MarkWhatsNewSeen()
	if type(QuestLineageDB) ~= "table" then return end
	if QuestLineageDB.whatsNewSeen == QL.WHATS_NEW.version then return end
	QuestLineageDB.whatsNewSeen = QL.WHATS_NEW.version
	QL.Fire("WHATS_NEW_SEEN")
end

-- "NEW" dots ------------------------------------------------------------------------------------------
-- QL.NewDot(owner, key, rel, relPoint, x, y): a small breathing violet dot on a new feature's button
-- (at rel's relPoint, default the owner's top right). Its own hover area gives a one-line tip; clicks
-- pass through to the button. A click on the button marks it seen (QuestLineageDB.newSeen[key]).
-- Shown only for this version's spots, only to a player who had QuestLineage before (a new player's
-- tour explains everything: QuestLineageDB.newDotsOff = version hides them all).
local dots = {}

function QL.NewDotShown(key)
	local db = QuestLineageDB
	local spot = QL.NEW_SPOTS[key]
	if type(db) ~= "table" or not spot or spot.version ~= QL.WHATS_NEW.version then return false end
	if not db.tourDone or db.newDotsOff == QL.WHATS_NEW.version then return false end
	return not (type(db.newSeen) == "table" and db.newSeen[key])
end

function QL.MarkNewSeen(key)
	local db = QuestLineageDB
	if type(db) ~= "table" then return end
	db.newSeen = type(db.newSeen) == "table" and db.newSeen or {}
	if db.newSeen[key] then return end
	db.newSeen[key] = true
	QL.NewDotRefresh()
end

function QL.NewDotRefresh()
	for _, d in ipairs(dots) do d:SetShown(QL.NewDotShown(d.key)) end
end

function QL.NewDot(owner, key, rel, relPoint, x, y)
	if not (owner and CreateFrame and QL.NEW_SPOTS[key]) then return nil end
	if owner.newDot then return owner.newDot end
	local T, C = QL.Theme, QL.Theme.C
	local d = CreateFrame("Frame", nil, owner)
	d:SetSize(16, 16)
	d:SetPoint("CENTER", rel or owner, relPoint or "TOPRIGHT", x or -6, y or -6)
	d:SetFrameLevel((owner:GetFrameLevel() or 1) + 8)
	d.halo = d:CreateTexture(nil, "ARTWORK")
	d.halo:SetTexture(MEDIA .. "disc")
	d.halo:SetSize(16, 16)
	d.halo:SetPoint("CENTER")
	d.halo:SetVertexColor(C.accent2[1], C.accent2[2], C.accent2[3], 0.35)
	d.dot = d:CreateTexture(nil, "OVERLAY")
	d.dot:SetTexture(MEDIA .. "disc")
	d.dot:SetSize(9, 9)
	d.dot:SetPoint("CENTER")
	d.dot:SetVertexColor(C.accent2[1], C.accent2[2], C.accent2[3], 1)
	d.key = key
	d:EnableMouse(true)
	-- the tip on hover; clicks go on to the button under it
	if d.SetMouseClickEnabled then pcall(d.SetMouseClickEnabled, d, false) end
	d:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_TOP")
		tip:AddLine(L("New") .. ": " .. L(QL.NEW_SPOTS[self.key].tip), 1, 1, 1, true)
		tip:Show()
	end)
	d:SetScript("OnLeave", function() QL.Tip():Hide() end)
	d.clock = 0
	d:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		self.halo:SetAlpha(0.45 + 0.4 * math.sin(self.clock * 3))
	end)
	if owner.HookScript then
		owner:HookScript("OnClick", function() QL.MarkNewSeen(key) end)
	end
	owner.newDot = d
	dots[#dots + 1] = d
	d:SetShown(QL.NewDotShown(key))
	return d
end

QL.On("SETTING_CHANGED", function(key) if key == "lang" then QL.NewDotRefresh() end end)

-- Building ---------------------------------------------------------------------------------------------

local function tagColor(tag)
	local T, C = QL.Theme, QL.Theme.C
	if tag == "fix" then return C.orange or { 1, 0.6, 0.25, 1 } end
	if tag == "better" then return C.accent2 or C.accent end
	return (T.STATUS and T.STATUS.done) or C.accent
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageWhatsNew", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 20)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	if f.SetToplevel then f:SetToplevel(true) end
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	T.Glow(f, C.accent)
	-- a soft wash of the accent behind the header
	f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.wash:SetTexture(T.WHITE)
	f.wash:SetPoint("TOPLEFT", 1, -1); f.wash:SetPoint("TOPRIGHT", -1, -1)
	f.wash:SetHeight(110)
	T.Gradient(f.wash, "VERTICAL", { C.accent[1], C.accent[2], C.accent[3], 0 }, { C.accent[1], C.accent[2], C.accent[3], 0.14 })
	f.kicker = T.Text(f, 11, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 28, -22)
	f.title = T.Text(f, 22, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -6)
	f.count = T.Text(f, 11, C.dim)
	f.count:SetPoint("TOPRIGHT", f, "TOPRIGHT", -48, -24)
	f.count:SetJustifyH("RIGHT")
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -8, -8)
	QL.Theme.Glow(f, C.accent)
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetTexture(T.WHITE)
	line:SetPoint("TOPLEFT", 28, -84); line:SetPoint("TOPRIGHT", -28, -84)
	line:SetHeight(2)
	T.Gradient(line, "HORIZONTAL", C.accent, C.accent2)

	-- the page: slides sideways and fades on a change
	local clip = CreateFrame("Frame", nil, f)
	clip:SetPoint("TOPLEFT", 0, -96); clip:SetPoint("BOTTOMRIGHT", 0, 70)
	if clip.SetClipsChildren then pcall(clip.SetClipsChildren, clip, true) end
	local page = CreateFrame("Frame", nil, clip)
	page:SetSize(W, H - 96 - 70)
	page:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
	f.page = page

	-- the scene: a big icon on a glowing disc, chips under it
	local scene = CreateFrame("Frame", nil, page)
	scene:SetSize(148, 160)
	scene:SetPoint("TOPLEFT", 28, -4)
	T.Fill(scene, C.card)
	T.Border(scene, C.lineSoft)
	scene.halo = scene:CreateTexture(nil, "ARTWORK")
	scene.halo:SetTexture(MEDIA .. "disc")
	scene.halo:SetSize(118, 118)
	scene.halo:SetPoint("CENTER", scene, "CENTER", 0, 0)
	scene.ring = scene:CreateTexture(nil, "ARTWORK", nil, 2)
	scene.ring:SetTexture(MEDIA .. "ring")
	scene.ring:SetSize(96, 96)
	scene.ring:SetPoint("CENTER", scene.halo, "CENTER")
	scene.disc = scene:CreateTexture(nil, "ARTWORK", nil, 3)
	scene.disc:SetTexture(MEDIA .. "disc")
	scene.disc:SetSize(80, 80)
	scene.disc:SetPoint("CENTER", scene.halo, "CENTER")
	scene.icon = scene:CreateTexture(nil, "OVERLAY")
	scene.icon:SetSize(44, 44)
	scene.icon:SetPoint("CENTER", scene.halo, "CENTER")
	scene.chips = {}
	for i = 1, 3 do
		local c = CreateFrame("Frame", nil, scene)
		c:SetSize(200, 24)
		c:SetPoint("TOP", scene, "TOP", 0, -186 - (i - 1) * 30)
		c.bg = T.Fill(c, C.track or C.lineSoft)
		c.dot = c:CreateTexture(nil, "ARTWORK")
		c.dot:SetTexture(MEDIA .. "disc")
		c.dot:SetSize(8, 8)
		c.dot:SetPoint("LEFT", 10, 0)
		c.text = T.Text(c, 11, C.text, nil, true)
		c.text:SetPoint("LEFT", c.dot, "RIGHT", 8, 0)
		scene.chips[i] = c
	end
	f.scene = scene

	-- the words: tag, title, points, "Try it"
	f.tagBg = page:CreateTexture(nil, "ARTWORK")
	f.tagBg:SetTexture(T.WHITE)
	f.tagBg:SetPoint("TOPLEFT", page, "TOPLEFT", TEXT_X, -6)
	f.tagBg:SetSize(90, 20)
	f.tag = T.Text(page, 10, C.text, nil, true)
	f.tag:SetPoint("LEFT", f.tagBg, "LEFT", 10, 0)
	f.slideTitle = T.Text(page, 20, C.text, nil, true)
	f.slideTitle:SetPoint("TOPLEFT", page, "TOPLEFT", TEXT_X, -36)
	f.slideTitle:SetWidth(TEXT_W)
	if f.slideTitle.SetWordWrap then f.slideTitle:SetWordWrap(true) end
	f.points = {}
	f.try = T.Button(page, 150, 28)
	f.try:SetActive(true)
	f.try:SetScript("OnClick", function()
		local s = QL.WHATS_NEW.slides[f.index]
		if not (s and s.try) then return end
		-- the feature opens; this window steps aside (it comes back on the same page)
		QL.MarkWhatsNewSeen()
		f:Hide()
		pcall(s.try)
	end)

	-- under the page: the brand, the dots, back and next
	if QL.Brand and QL.Brand.Badge then
		f.brand = QL.Brand.Badge(f)
		f.brand:SetPoint("BOTTOMLEFT", 26, 24)
	end
	f.dots = {}
	for i = 1, #QL.WHATS_NEW.slides do
		local d = CreateFrame("Button", nil, f)
		d:SetSize(18, 18)
		d.tex = d:CreateTexture(nil, "ARTWORK")
		d.tex:SetTexture(MEDIA .. "disc")
		d.tex:SetPoint("CENTER")
		d.index = i
		d:SetScript("OnClick", function(self) QL.WhatsNewGo(self.index) end)
		f.dots[i] = d
	end
	local span = #f.dots * 18
	for i, d in ipairs(f.dots) do d:SetPoint("BOTTOM", f, "BOTTOM", -span / 2 + (i - 0.5) * 18, 30) end
	f.next = T.Button(f, 150, 30)
	f.next:SetPoint("BOTTOMRIGHT", -26, 22)
	f.next:SetActive(true)
	f.next:SetScript("OnClick", function()
		if f.index >= #QL.WHATS_NEW.slides then QL.HideWhatsNew() else QL.WhatsNewGo(f.index + 1) end
	end)
	f.prev = T.Button(f, 40, 30)
	f.prev:SetPoint("RIGHT", f.next, "LEFT", -8, 0)
	f.prev:SetLabel("‹")
	f.prev:SetScript("OnClick", function() QL.WhatsNewGo(f.index - 1) end)

	-- the mouse wheel and the arrow keys turn the pages; every other key goes on to the game
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta) QL.WhatsNewGo(f.index + (delta > 0 and -1 or 1)) end)
	if f.EnableKeyboard then
		f:EnableKeyboard(true)
		f:SetScript("OnKeyDown", function(self, key)
			local handled = key == "LEFT" or key == "RIGHT" or key == "ESCAPE"
			if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not handled) end
			if key == "LEFT" then QL.WhatsNewGo(self.index - 1)
			elseif key == "RIGHT" then QL.WhatsNewGo(self.index + 1)
			elseif key == "ESCAPE" then QL.HideWhatsNew() end
		end)
	end

	-- the slide: eased in from the side it comes from; the disc breathes
	f.clock = 0
	f:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		local b = 0.5 + 0.5 * math.sin(self.clock * 2)
		self.scene.halo:SetAlpha(0.10 + 0.10 * b)
		if not self.anim then return end
		self.anim = math.min(1, self.anim + (elapsed or 0) / SLIDE_TIME)
		local k = 1 - (1 - self.anim) ^ 3
		self.page:ClearAllPoints()
		self.page:SetPoint("TOPLEFT", self.page:GetParent(), "TOPLEFT", (self.dir or 1) * 48 * (1 - k), 0)
		self.page:SetAlpha(k)
		if self.anim >= 1 then self.anim = nil end
	end)
	-- closed any way (x, Escape, the last button): seen
	f:SetScript("OnHide", function() QL.MarkWhatsNewSeen(); QL.whatsNewShown = nil end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	f.index = 1
	f:Hide()
	return f
end

-- Drawing a page --------------------------------------------------------------------------------------

local function point(f, i)
	local p = f.points[i]
	if p then return p end
	local T, C = QL.Theme, QL.Theme.C
	p = {}
	p.dot = f.page:CreateTexture(nil, "ARTWORK")
	p.dot:SetTexture(MEDIA .. "disc")
	p.dot:SetSize(7, 7)
	p.text = T.Text(f.page, 13, C.text)
	p.text:SetWidth(TEXT_W - 18)
	p.text:SetJustifyH("LEFT")
	if p.text.SetWordWrap then p.text:SetWordWrap(true) end
	if p.text.SetSpacing then p.text:SetSpacing(3) end
	f.points[i] = p
	return p
end

local function draw()
	local f = win
	if not f then return end
	local T, C = QL.Theme, QL.Theme.C
	local slides = QL.WHATS_NEW.slides
	local s = slides[f.index]
	if not s then return end
	f.kicker:SetText(L("WHAT'S NEW · %s"):format(QL.WHATS_NEW.version))
	f.title:SetText(L("QuestLineage has been updated"))
	f.count:SetText(L("%d / %d"):format(f.index, #slides))
	-- the scene
	local tc = tagColor(s.tag)
	local sc = f.scene
	sc.icon:SetTexture(MEDIA .. (s.icon or "icon"))
	sc.icon:SetVertexColor(1, 1, 1, 1)
	sc.halo:SetVertexColor(tc[1], tc[2], tc[3], 1)
	sc.ring:SetVertexColor(tc[1], tc[2], tc[3], 0.9)
	sc.disc:SetVertexColor(C.canvas[1], C.canvas[2], C.canvas[3], 1)
	for i, c in ipairs(sc.chips) do
		local word = s.chips and s.chips[i]
		if word then
			c.text:SetText(L(word))
			c.dot:SetVertexColor(tc[1], tc[2], tc[3], 1)
			c:SetWidth(math.max(80, (c.text:GetStringWidth() or 60) + 40))
			c:Show()
		else
			c:Hide()
		end
	end
	-- the words
	T.Color(f.tagBg, { tc[1], tc[2], tc[3], 0.18 })
	f.tag:SetText(L(TAGS[s.tag] or "NEW"))
	f.tag:SetTextColor(tc[1], tc[2], tc[3], 1)
	f.tagBg:SetWidth(math.max(60, (f.tag:GetStringWidth() or 40) + 20))
	f.slideTitle:SetText(L(s.title))
	local y = 36 + math.max(26, f.slideTitle:GetStringHeight() or 24) + 16
	for i, text in ipairs(s.points or {}) do
		local p = point(f, i)
		p.dot:ClearAllPoints()
		p.dot:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X + 2, -y - 6)
		p.dot:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		p.text:ClearAllPoints()
		p.text:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X + 18, -y)
		p.text:SetText(L(text))
		p.dot:Show(); p.text:Show()
		y = y + math.max(16, p.text:GetStringHeight() or 16) + 12
	end
	for i = #(s.points or {}) + 1, #f.points do f.points[i].dot:Hide(); f.points[i].text:Hide() end
	f.try:ClearAllPoints()
	f.try:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -y - 6)
	f.try:SetLabel(L("Try it"))
	f.try:SetShown(s.try ~= nil)
	-- the dots and the buttons
	for i, d in ipairs(f.dots) do
		local on = i == f.index
		d.tex:SetSize(on and 10 or 7, on and 10 or 7)
		if on then d.tex:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		else d.tex:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.8) end
	end
	f.prev:SetEnabled(f.index > 1)
	f.prev:SetAlpha(f.index > 1 and 1 or 0.4)
	f.next:SetLabel(f.index >= #slides and L("Let's go") or (L("Next") .. "  ›"))
	if f.brand and f.brand.Refresh then f.brand:Refresh() end
	QL.whatsNewShown = { index = f.index, total = #slides, title = s.title }
end

-- Showing ---------------------------------------------------------------------------------------------

function QL.WhatsNewGo(i)
	local f = win
	if not f then return end
	local n = #QL.WHATS_NEW.slides
	i = math.max(1, math.min(n, i or 1))
	if i == f.index and f:IsShown() and QL.whatsNewShown then return end
	f.dir = (i >= (f.index or 1)) and 1 or -1
	f.index = i
	f.anim = 0
	f.page:SetAlpha(0)
	draw()
	-- without a frame loop (tests) the page lands at once
	if not (C_Timer and C_Timer.After) then
		f.anim = nil
		f.page:SetAlpha(1)
	end
end

function QL.ShowWhatsNew(index)
	if not CreateFrame then return nil end
	if not win then
		local ok, f = pcall(build)
		if not ok then QL.Debug("what's new: " .. tostring(f)); return nil end
		win = f
		QL.whatsNewWindow = f
	end
	win:Show()
	QL.whatsNewShown = nil
	QL.WhatsNewGo(index or win.index or 1)
	return win
end

function QL.HideWhatsNew()
	if win then win:Hide() end
end

function QL.ToggleWhatsNew()
	if win and win:IsShown() then win:Hide() else QL.ShowWhatsNew() end
end

-- After an update: once, out of combat, never over the tour -----------------------------------------

local waitingForCombat = false

-- After an update: a card once (not a window): "QuestLineage updated: 0.3.3 -> 0.3.4" with a What's new
-- button, plus one line in the chat. The version it was last seen at is QuestLineageDB.lastVersion; a new
-- player (no tutorial done yet) and the very first run only get it written down. Test hook:
-- QL.lastUpdateNotice = { from, to }.
local function updateText(from, to)
	local text = L("%s → %s"):format(from, to)
	local teaser = QL.WHATS_NEW and QL.WHATS_NEW.teaser
	if teaser and teaser ~= "" then text = text .. "\n" .. L(teaser) end
	return text
end

function QL.CheckUpdateNotice()
	local db = QuestLineageDB
	if type(db) ~= "table" then return false end
	local now = QL.version
	if not now or now == "dev" then return false end
	if db.lastVersion == now then return false end
	-- a new player: written down, nothing said. A player from before this was remembered has the last
	-- What's new version they saw as the version they come from
	local from = db.lastVersion or db.whatsNewSeen
	if not db.tourDone or not from then db.lastVersion = now; return false end
	if QL.DB().whatsNewAuto == false then db.lastVersion = now; return false end
	if QL.tourState and QL.tourState.active then return false end
	if InCombatLockdown and InCombatLockdown() then waitingForCombat = true; return false end
	db.lastVersion = now
	QL.lastUpdateNotice = { from = from, to = now }
	QL.Chat(L("QuestLineage %s: updated from %s. /ql news for what is new."):format(now, from))
	if QL.DB().toasts ~= false and QL.Toast then
		pcall(QL.Toast, updateText(from, now), "success", {
			head = L("QUESTLINEAGE UPDATED"), sticky = true,
			buttons = {
				{ label = L("What's new"), primary = true, onClick = function() QL.ShowWhatsNew(1) end },
				{ label = L("Close"), onClick = function() end },
			},
		})
	end
	return true
end

function QL.CheckWhatsNew()
	if type(QuestLineageDB) ~= "table" then return false end
	-- a new player: the tour explains everything; this version counts as seen
	if not QuestLineageDB.tourDone then
		QL.MarkWhatsNewSeen()
		QuestLineageDB.newDotsOff = QL.WHATS_NEW.version
		QuestLineageDB.lastVersion = QL.version
		QL.NewDotRefresh()
		return false
	end
	return QL.CheckUpdateNotice()
end

local entered = false
QL.Event("PLAYER_ENTERING_WORLD", function()
	if entered then return end
	entered = true
	local function go()
		if QL.WhenIndexed then QL.WhenIndexed(function() pcall(QL.CheckWhatsNew) end) else pcall(QL.CheckWhatsNew) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(6, go) else go() end
end)

QL.Event("PLAYER_REGEN_DISABLED", function()
	-- the fight comes first: the window steps aside and comes back after it
	if win and win:IsShown() then
		win.inCombat = true
		win:SetScript("OnHide", nil)
		win:Hide()
		win:SetScript("OnHide", function() QL.MarkWhatsNewSeen(); QL.whatsNewShown = nil end)
		waitingForCombat = true
	end
end)
QL.Event("PLAYER_REGEN_ENABLED", function()
	if not waitingForCombat then return end
	waitingForCombat = false
	if win and win.inCombat then
		win.inCombat = nil
		QL.ShowWhatsNew(win.index)
	else
		pcall(QL.CheckWhatsNew)
	end
end)

QL.On("SETTING_CHANGED", function(key)
	if (key == "lang" or key == "theme") and win and win:IsShown() then draw() end
end)
