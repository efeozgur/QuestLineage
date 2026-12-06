-- FlightCard.lua: a small card under the flight timer while you ride a taxi (FlightTimer.lua fires
-- FLIGHT_STARTED / FLIGHT_ENDED). Three pages: "On arrival" (quests of the zone you land in), "Session"
-- (what this play session brought) and "Tip" (QuestLineage features, turning every few seconds).
-- Settings flightCard, flightCardArrival, flightCardSession, flightCardTips (all on).
local _, QL = ...
local L = function(s) return QL.L and QL.L(s) or s end
local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if ok then return a, b, c end
	return nil
end
local function now() return (GetTime and GetTime()) or 0 end

-- Session ---------------------------------------------------------------------------------------
-- Kept for this play session only (never saved): when it began, the XP and quests since.

-- XP gained between two readings of (level, xp, xp needed for that level); a level up counts the
-- rest of the old level plus the new XP (one level at a time: XP_UPDATE comes after every gain).
function QL.SessionXPDelta(prevLevel, prevXP, prevMax, level, xp)
	if type(prevLevel) ~= "number" or type(level) ~= "number" or type(prevXP) ~= "number" or type(xp) ~= "number" then return 0 end
	if level == prevLevel then return math.max(0, xp - prevXP) end
	if level > prevLevel and type(prevMax) == "number" then return math.max(0, prevMax - prevXP) + xp end
	return 0
end

local session
local function reading()
	return tonumber(call(UnitLevel, "player")) or (QL.PlayerLevel and QL.PlayerLevel()) or 1,
		tonumber(call(UnitXP, "player")) or 0, tonumber(call(UnitXPMax, "player")) or 0
end

function QL.SessionStart(t)
	local level, xp, max = reading()
	session = { start = t or now(), level = level, startLevel = level, xp = xp, max = max, gained = 0, quests = 0 }
	return session
end

QL.Event("PLAYER_LOGIN", function() QL.SessionStart() end)
QL.Event("PLAYER_XP_UPDATE", function()
	if not session then QL.SessionStart() return end
	local level, xp, max = reading()
	session.gained = session.gained + QL.SessionXPDelta(session.level, session.xp, session.max, level, xp)
	session.level, session.xp, session.max = level, xp, max
end)
QL.Event("QUEST_TURNED_IN", function()
	if not session then QL.SessionStart() end
	session.quests = session.quests + 1
end)

-- The session in numbers: { secs, quests, xp, levels, perHour, toLevel (seconds, an estimate; nil
-- before 10 minutes or without XP) }
function QL.SessionSummary(t)
	if not session then QL.SessionStart(t) end
	local secs = math.max(0, (t or now()) - session.start)
	local level, xp, max = reading()
	local r = { secs = secs, quests = session.quests, xp = session.gained, levels = math.max(0, level - session.startLevel) }
	if secs >= 600 and session.gained > 0 then
		r.perHour = session.gained * 3600 / secs
		local left = max - xp
		if max > 0 and left > 0 then r.toLevel = left / (session.gained / secs) end
	end
	return r
end

local function duration(secs)
	secs = math.floor(secs or 0)
	local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
	if h > 0 then return L("%d h %d min"):format(h, m) end
	return L("%d min"):format(math.max(m, secs > 0 and 1 or 0))
end
QL.SessionDuration = duration

-- On arrival ------------------------------------------------------------------------------------
-- The zone you land in: quests to hand in there and quests to take, MAX of each, and what all of them
-- would bring (QL.QuestsForecast: quest XP only, past this level approximate).
local MAX = 4
function QL.FlightArrival(area, ctx)
	if not area then return nil end
	ctx = ctx or QL.Context()
	local r = { area = area, name = QL.AreaName and QL.AreaName(area) or ("#" .. area), ready = {}, available = {}, readyCount = 0, availableCount = 0 }
	local ids = {}
	for _, row in ipairs(QL.ZoneQuestRows and QL.ZoneQuestRows(area, ctx) or {}) do
		if row.status == "ready" then
			r.readyCount = r.readyCount + 1
			if #r.ready < MAX then r.ready[#r.ready + 1] = row.id end
			ids[#ids + 1] = row.id
		elseif row.status == "available" then
			r.availableCount = r.availableCount + 1
			if #r.available < MAX then r.available[#r.available + 1] = row.id end
			ids[#ids + 1] = row.id
		end
	end
	r.first = r.ready[1] or r.available[1]
	if #ids > 0 and QL.QuestsForecast then r.forecast = QL.QuestsForecast(ids, ctx) end
	return r
end

-- Tips ------------------------------------------------------------------------------------------
-- Short lines about QuestLineage; each may open what it talks about.
-- the main window on a page (shown if hidden, never closed)
local function openPage(page)
	QL.DB().page = page
	local w = rawget(_G, "QuestLineageFrame")
	if w and w:IsShown() then QL.RenderWindow(false) else QL.ToggleWindow(true) end
end
QL.FLIGHT_TIPS = {
	{ icon = "svc_repair", text = "The \"Where?\" bar points the arrow at the nearest repair, inn, flight master or trainer. Shift-click the minimap button to show it.", go = function() QL.OpenOptions("where") end },
	{ icon = "nav_dungeons", text = "Inside a dungeon, the dungeon map can show your place and the bosses, and you can draw your own route on it.", go = function() QL.OpenDungeons() end },
	{ icon = "svc_armor", text = "The Loot tab lists what each dungeon boss drops, upgrades for you marked.", go = function() openPage("loot") end },
	{ icon = "gear", text = "Open the character window (C): the gear window opens beside it, with quest rewards and auction upgrades.", go = function() QL.ToggleGearWindow() end },
	{ icon = "nav_zones", text = "My adventure plans the quests around you into one route, stop by stop.", go = function() openPage("adventure") end },
	{ icon = "nav_chains", text = "Every quest has its chain tree: what came before, what it opens and what it closes for good.", go = function() openPage("quests") end },
	{ icon = "svc_flight", text = "Flight times you fly yourself are remembered: the next time on that leg, the timer shows your own time.", go = nil },
	{ icon = "quest_mark", text = "The quest card at NPCs shows the rewards and which of them beat your gear.", go = function() QL.OpenOptions("npc") end },
	{ icon = "svc_riding", text = "The detail panel's \"Getting there\" lays out the way to a quest in another zone: rides, flights, boats.", go = function() QL.OpenOptions("route") end },
	{ icon = "nav_quests", text = "Nameplates can show a quest badge and a counter beside the creatures your quests need.", go = function() QL.OpenOptions("plates") end },
	{ icon = "svc_book", text = "/ql help lists every command; /ql news shows what is new.", go = function() QL.ShowWhatsNew() end },
	{ icon = "nav_class", text = "After a level up, the level-up card lists your new class skills and their cost.", go = function() QL.OpenOptions("trainer") end },
}
local TIP_SECS = 10
local tipOrder, tipAt

local function nextTip()
	local n = #QL.FLIGHT_TIPS
	if not tipOrder then
		-- a shuffled order kept for the session: no tip comes twice before all came once
		tipOrder = {}
		for i = 1, n do tipOrder[i] = i end
		for i = n, 2, -1 do
			local j = math.random and math.random(i) or i
			tipOrder[i], tipOrder[j] = tipOrder[j], tipOrder[i]
		end
		tipAt = 0
	end
	tipAt = tipAt % n + 1
	return QL.FLIGHT_TIPS[tipOrder[tipAt]]
end

-- The card --------------------------------------------------------------------------------------
-- A large window in the What's new window's look, alone on the screen: while you fly nothing else is
-- used, so the game's interface fades out (setting flightCardHideUI; back on landing, in a fight, when
-- the card closes, or with the button under it). A header (kicker "IN FLIGHT · page", where you fly,
-- the time left, the flight's progress), a big scene on the left (the zone you land in on its map;
-- your level on a glowing disc; the tip's icon), the words on the right laid out top to bottom (never
-- over each other), the dots and ‹ Next › under it. Pages slide in. Draggable (flightCardPoint).
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local W, H = 900, 580
local HEAD = 112
local FOOT = 76
local PAD = 36
local SCENE_W, SCENE_H = 360, H - HEAD - FOOT - 16
local TEXT_X = PAD + SCENE_W + 36
local TEXT_W = W - TEXT_X - PAD
local ROWS = 12
local ROW_H, HEAD_H = 28, 26
local MAX_QUEST_ROWS = 7
local SLIDE_TIME = 0.3
local PAGES = {
	{ id = "arrival", key = "flightCardArrival", title = "On arrival", kicker = "ON ARRIVAL" },
	{ id = "session", key = "flightCardSession", title = "Session", kicker = "THIS SESSION" },
	{ id = "tip", key = "flightCardTips", title = "Tip", kicker = "DID YOU KNOW?" },
	{ id = "game", key = "flightCardGame", title = "Game", kicker = "FALLING BLOCKS" },
}
local card, flight
local gameState = "ready" -- the falling-blocks game: ready | playing | paused | over
local syncGame, pauseGame -- (defined with the game page, used by build)

local function pageOn(p)
	local db = QL.DB()
	if db[p.key] == false then return false end
	if p.id == "arrival" then return flight and flight.area ~= nil end
	return true
end
-- the game alone (setting flightCardGameOnly, on by default): a flight opens the falling-blocks page
-- directly and none of the information pages (arrival, session, tips); it opens even when the
-- information card (flightCard) is off
local function gameOnly()
	local db = QL.DB()
	return db.flightCardGame ~= false and db.flightCardGameOnly ~= false
end
function QL.FlightCardGameOnly() return gameOnly() end

local function pagesOn()
	local out = {}
	if gameOnly() then
		for _, p in ipairs(PAGES) do if p.id == "game" then out[1] = p end end
		return out
	end
	for _, p in ipairs(PAGES) do if pageOn(p) then out[#out + 1] = p end end
	return out
end

local function clock(secs)
	secs = math.max(0, math.floor(secs or 0))
	return ("%d:%02d"):format(math.floor(secs / 60), secs % 60)
end

-- The game's interface out of sight while you fly -----------------------------------------------
-- Its alpha only (UIParent:SetAlpha, as a fade): nothing is hidden or moved, so nothing protected
-- is touched. The card itself sits on WorldFrame, which UIParent's alpha does not reach.
local uiFaded, fade = false, nil
local function uiParent() return rawget(_G, "UIParent") end
local function fadeUI(out)
	local ui = uiParent()
	if not (ui and ui.SetAlpha) then return end
	if out == uiFaded then return end
	uiFaded = out
	fade = { from = (ui.GetAlpha and tonumber(ui:GetAlpha())) or (out and 1 or 0), to = out and 0 or 1, t = 0 }
	if not (C_Timer and C_Timer.After) or not card then pcall(ui.SetAlpha, ui, fade.to); fade = nil end
end
function QL.FlightCardUIFaded() return uiFaded end
function QL.FlightCardRestoreUI()
	if not uiFaded and not fade then return end
	uiFaded, fade = false, nil
	local ui = uiParent()
	if ui and ui.SetAlpha then pcall(ui.SetAlpha, ui, 1) end
end

local function build()
	if card or not (CreateFrame and UIParent and QL.Theme) then return card end
	local T, C = QL.Theme, QL.Theme.C
	local world = rawget(_G, "WorldFrame")
	local f = CreateFrame("Frame", "QuestLineageFlightCard", world or UIParent)
	if QL.Theme.NoScale then QL.Theme.NoScale(f) end
	-- on WorldFrame: the interface's scale by hand
	if world and UIParent.GetEffectiveScale and world.GetEffectiveScale then
		local a, b = tonumber(UIParent:GetEffectiveScale()), tonumber(world:GetEffectiveScale())
		if a and b and a > 0 and b > 0 then f:SetScale(a / b) end
	end
	f:SetSize(W, H)
	local p = QL.DB().flightCardPoint
	if type(p) == "table" and p[1] then f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else f:SetPoint("CENTER", UIParent, "CENTER", 0, 20) end
	f:SetFrameStrata("DIALOG")
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local a, _, b, x, y = self:GetPoint(1)
		QL.DB().flightCardPoint = { a, b, x, y }
	end)
	T.Fill(f, { C.bg[1], C.bg[2], C.bg[3], 0.96 })
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.wash:SetTexture(T.WHITE)
	f.wash:SetPoint("TOPLEFT", 1, -1); f.wash:SetPoint("TOPRIGHT", -1, -1)
	f.wash:SetHeight(140)
	T.Gradient(f.wash, "VERTICAL", { C.accent[1], C.accent[2], C.accent[3], 0 }, { C.accent[1], C.accent[2], C.accent[3], 0.16 })

	-- the header: the page, where you fly, the time left
	f.kicker = T.Text(f, 12, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", PAD, -28)
	f.head = T.Text(f, 26, C.text, nil, true)
	f.head:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -8)
	f.head:SetPoint("RIGHT", f, "RIGHT", -260, 0)
	f.head:SetJustifyH("LEFT")
	if f.head.SetWordWrap then f.head:SetWordWrap(false) end
	f.time = T.Text(f, 30, C.text, nil, true)
	f.time:SetPoint("TOPRIGHT", -PAD - 30, -42)
	f.time:SetJustifyH("RIGHT")
	f.timeNote = T.Text(f, 11, C.dim, nil, true)
	f.timeNote:SetPoint("BOTTOMRIGHT", f.time, "TOPRIGHT", 0, 6)
	f.timeNote:SetJustifyH("RIGHT")
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(20, 20)
	f.icon:SetPoint("RIGHT", f.timeNote, "LEFT", -6, 0)
	f.icon:SetTexture(MEDIA .. "svc_flight")
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -8, -8)
	QL.Theme.Glow(f, C.accent)
	local line = f:CreateTexture(nil, "ARTWORK")
	line:SetTexture(T.WHITE)
	line:SetPoint("TOPLEFT", PAD, -(HEAD - 16)); line:SetPoint("TOPRIGHT", -PAD, -(HEAD - 16))
	line:SetHeight(2)
	T.Gradient(line, "HORIZONTAL", C.accent, C.accent2)
	-- the flight's progress under the line
	f.bar = T.Bar(f, 3)
	f.bar:SetPoint("TOPLEFT", PAD, -(HEAD - 10)); f.bar:SetPoint("TOPRIGHT", -PAD, -(HEAD - 10))

	-- the page: slides in from the side
	local clip = CreateFrame("Frame", nil, f)
	clip:SetPoint("TOPLEFT", 0, -HEAD); clip:SetPoint("BOTTOMRIGHT", 0, FOOT)
	if clip.SetClipsChildren then pcall(clip.SetClipsChildren, clip, true) end
	local page = CreateFrame("Frame", nil, clip)
	page:SetSize(W, H - HEAD - FOOT)
	page:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
	f.page = page

	-- the scene: the zone's map, or a big picture on a glowing disc
	local sc = CreateFrame("Frame", nil, page)
	sc:SetSize(SCENE_W, SCENE_H)
	sc:SetPoint("TOPLEFT", PAD, -8)
	T.Fill(sc, C.card)
	T.Border(sc, C.lineSoft)
	sc.halo = sc:CreateTexture(nil, "ARTWORK")
	sc.halo:SetTexture(MEDIA .. "disc")
	sc.halo:SetSize(210, 210)
	sc.halo:SetPoint("CENTER", sc, "CENTER", 0, 20)
	sc.ring = sc:CreateTexture(nil, "ARTWORK", nil, 2)
	sc.ring:SetTexture(MEDIA .. "ring")
	sc.ring:SetSize(168, 168)
	sc.ring:SetPoint("CENTER", sc.halo, "CENTER")
	sc.disc = sc:CreateTexture(nil, "ARTWORK", nil, 3)
	sc.disc:SetTexture(MEDIA .. "disc")
	sc.disc:SetSize(140, 140)
	sc.disc:SetPoint("CENTER", sc.halo, "CENTER")
	sc.icon = sc:CreateTexture(nil, "OVERLAY")
	sc.icon:SetSize(76, 76)
	sc.icon:SetPoint("CENTER", sc.halo, "CENTER")
	sc.big = T.Text(sc, 46, C.text, "OVERLAY", true)
	sc.big:SetPoint("CENTER", sc.halo, "CENTER", 0, 6)
	sc.bigNote = T.Text(sc, 10, C.dim, "OVERLAY", true)
	sc.bigNote:SetPoint("TOP", sc.big, "BOTTOM", 0, -2)
	-- the zone's map fills the scene (made on the first arrival page)
	sc.mapHolder = CreateFrame("Frame", nil, sc)
	sc.mapHolder:SetPoint("TOPLEFT", 1, -1); sc.mapHolder:SetPoint("BOTTOMRIGHT", -1, 1)
	-- the caption on a dark strip at the bottom
	local capLayer = CreateFrame("Frame", nil, sc)
	capLayer:SetAllPoints(sc)
	capLayer:SetFrameLevel((sc:GetFrameLevel() or 1) + 20)
	sc.shade = capLayer:CreateTexture(nil, "BACKGROUND")
	sc.shade:SetTexture(T.WHITE)
	sc.shade:SetPoint("BOTTOMLEFT", 1, 1); sc.shade:SetPoint("BOTTOMRIGHT", -1, 1)
	sc.shade:SetHeight(72)
	T.Gradient(sc.shade, "VERTICAL", { 0, 0, 0, 0.9 }, { 0, 0, 0, 0 })
	sc.caption = T.Text(capLayer, 16, C.text, "OVERLAY", true)
	sc.caption:SetPoint("BOTTOMLEFT", 16, 34); sc.caption:SetPoint("RIGHT", -16, 0)
	sc.caption:SetJustifyH("LEFT")
	if sc.caption.SetWordWrap then sc.caption:SetWordWrap(false) end
	sc.note = T.Text(capLayer, 11, C.muted, "OVERLAY")
	sc.note:SetPoint("BOTTOMLEFT", 16, 16); sc.note:SetPoint("RIGHT", -16, 0)
	sc.note:SetJustifyH("LEFT")
	sc.levelBar = T.Bar(capLayer, 4)
	sc.levelBar:SetPoint("BOTTOMLEFT", 16, 10); sc.levelBar:SetPoint("BOTTOMRIGHT", -16, 10)
	f.scene = sc

	-- the words, laid out top to bottom by the page's drawing (QL.FlightCardDraw)
	f.title = T.Text(page, 24, C.text, nil, true)
	f.title:SetWidth(TEXT_W)
	f.title:SetJustifyH("LEFT")
	if f.title.SetWordWrap then f.title:SetWordWrap(false) end
	f.sub = T.Text(page, 13, C.muted)
	f.sub:SetWidth(TEXT_W)
	f.sub:SetJustifyH("LEFT")
	f.rows = {}
	for i = 1, ROWS do
		local r = CreateFrame("Button", nil, page)
		r:SetSize(TEXT_W + 12, ROW_H)
		r.hl = T.Fill(r, { C.accent[1], C.accent[2], C.accent[3], 0 })
		r.dot = r:CreateTexture(nil, "ARTWORK")
		r.dot:SetTexture(MEDIA .. "disc")
		r.dot:SetSize(10, 10)
		r.dot:SetPoint("LEFT", 8, 0)
		r.right = T.Text(r, 13, C.muted)
		r.right:SetPoint("RIGHT", -8, 0)
		r.right:SetJustifyH("RIGHT")
		r.text = T.Text(r, 15, C.text)
		r.text:SetPoint("LEFT", r.dot, "RIGHT", 10, 0); r.text:SetPoint("RIGHT", r.right, "LEFT", -12, 0)
		r.text:SetJustifyH("LEFT")
		if r.text.SetWordWrap then r.text:SetWordWrap(false) end
		-- a heading row: small capitals, no dot, no click
		r.headText = T.Text(r, 11, C.dim, nil, true)
		r.headText:SetPoint("BOTTOMLEFT", 6, 4)
		r:SetScript("OnEnter", function(self) if self.onClick then T.Color(self.hl, { C.accent[1], C.accent[2], C.accent[3], 0.12 }) end end)
		r:SetScript("OnLeave", function(self) T.Color(self.hl, { C.accent[1], C.accent[2], C.accent[3], 0 }) end)
		r:SetScript("OnClick", function(self) if self.onClick then pcall(self.onClick) end end)
		f.rows[i] = r
	end
	-- the session's tiles: a big number and its caption, two by two
	f.tiles = {}
	local tw = math.floor((TEXT_W - 16) / 2)
	for i = 1, 4 do
		local t = CreateFrame("Frame", nil, page)
		t:SetSize(tw, 92)
		T.Fill(t, C.card)
		T.Border(t, C.lineSoft)
		t.value = T.Text(t, 32, C.text, nil, true)
		t.value:SetPoint("TOPLEFT", 18, -16)
		t.caption = T.Text(t, 12, C.dim)
		t.caption:SetPoint("BOTTOMLEFT", 18, 14)
		f.tiles[i] = t
	end
	-- the tip's words
	f.body = T.Text(page, 19, C.text)
	f.body:SetWidth(TEXT_W)
	f.body:SetJustifyH("LEFT")
	if f.body.SetWordWrap then f.body:SetWordWrap(true) end
	if f.body.SetSpacing then f.body:SetSpacing(7) end
	f.action = T.Button(page, 240, 34)
	f.action:SetActive(true)
	f.action:SetScript("OnClick", function(self) if self.onClick then pcall(self.onClick) end end)
	f.foot = T.Text(page, 12, C.dim)
	f.foot:SetWidth(TEXT_W)
	f.foot:SetJustifyH("LEFT")
	-- a quest opened in the card (the main window cannot show while the interface is faded)
	f.back = T.Button(page, 90, 26)
	f.back:SetLabel("‹  " .. L("Back"))
	f.back:SetScript("OnClick", function() if flight then flight.detail = nil end; QL.FlightCardGo("arrival", -1) end)
	f.qmeta = T.Text(page, 13, C.muted)
	f.qmeta:SetWidth(TEXT_W)
	f.qmeta:SetJustifyH("LEFT")
	f.objHead = T.Text(page, 11, C.dim, nil, true)
	f.obj = T.Text(page, 14, C.text)
	f.obj:SetWidth(TEXT_W)
	f.obj:SetJustifyH("LEFT")
	if f.obj.SetWordWrap then f.obj:SetWordWrap(true) end
	if f.obj.SetSpacing then f.obj:SetSpacing(3) end
	f.storyHead = T.Text(page, 11, C.dim, nil, true)
	f.story = T.Text(page, 13, C.muted)
	f.story:SetWidth(TEXT_W)
	f.story:SetJustifyH("LEFT")
	if f.story.SetWordWrap then f.story:SetWordWrap(true) end
	if f.story.SetSpacing then f.story:SetSpacing(3) end
	f.people = T.Text(page, 13, C.text)
	f.people:SetWidth(TEXT_W)
	f.people:SetJustifyH("LEFT")
	if f.people.SetSpacing then f.people:SetSpacing(5) end
	f.open = T.Button(page, 220, 34)
	f.open:SetScript("OnClick", function(self) if self.onClick then pcall(self.onClick) end end)
	-- the quest giver in 3D over the scene
	f.scene.model = QL.NewCreatureModel and QL.NewCreatureModel(f.scene) or nil
	if f.scene.model then
		f.scene.model:SetPoint("TOPLEFT", 1, -1); f.scene.model:SetPoint("BOTTOMRIGHT", -1, 1)
		f.scene.model:Hide()
	end

	-- under the page: the brand, the interface switch, the dots, back and next
	if QL.Brand and QL.Brand.Badge then
		f.brand = QL.Brand.Badge(f)
		f.brand:SetPoint("BOTTOMLEFT", PAD, 26)
	end
	f.uiButton = T.Button(f, 170, 32)
	f.uiButton:SetPoint("BOTTOMLEFT", PAD + 150, 22)
	f.uiButton:SetScript("OnClick", function()
		if uiFaded then fadeUI(false) else fadeUI(true) end
		QL.FlightCardDraw()
	end)
	f.dots = {}
	for i = 1, #PAGES do
		local d = CreateFrame("Button", nil, f)
		d:SetSize(22, 22)
		d.tex = d:CreateTexture(nil, "ARTWORK")
		d.tex:SetTexture(MEDIA .. "disc")
		d.tex:SetPoint("CENTER")
		d:SetScript("OnClick", function(self) if self.page then QL.FlightCardGo(self.page) end end)
		f.dots[i] = d
	end
	f.next = T.Button(f, 180, 36)
	f.next:SetPoint("BOTTOMRIGHT", -PAD, 20)
	f.next:SetActive(true)
	f.next:SetScript("OnClick", function() QL.FlightCardStep(1) end)
	f.prev = T.Button(f, 48, 36)
	f.prev:SetPoint("RIGHT", f.next, "LEFT", -10, 0)
	f.prev:SetLabel("‹")
	f.prev:SetScript("OnClick", function() QL.FlightCardStep(-1) end)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta) QL.FlightCardStep(delta > 0 and -1 or 1) end)

	f.clock, f.tick, f.breath = 0, 0, 0
	f:SetScript("OnUpdate", function(self, elapsed)
		elapsed = elapsed or 0
		-- the interface fading out or back
		if fade then
			fade.t = math.min(1, fade.t + elapsed / 0.6)
			local ui = uiParent()
			if ui then pcall(ui.SetAlpha, ui, fade.from + (fade.to - fade.from) * fade.t) end
			if fade.t >= 1 then fade = nil end
		end
		-- the disc breathes
		self.breath = self.breath + elapsed
		local b = 0.5 + 0.5 * math.sin(self.breath * 2)
		self.scene.halo:SetAlpha(0.12 + 0.14 * b)
		-- the page slides in
		if self.anim then
			self.anim = math.min(1, self.anim + elapsed / SLIDE_TIME)
			local k = 1 - (1 - self.anim) ^ 3
			self.page:ClearAllPoints()
			self.page:SetPoint("TOPLEFT", self.page:GetParent(), "TOPLEFT", (self.dir or 1) * 60 * (1 - k), 0)
			self.page:SetAlpha(k)
			if self.anim >= 1 then self.anim = nil end
		end
		-- the time left, four times a second
		self.tick = self.tick + elapsed
		if self.tick >= 0.25 then self.tick = 0; QL.FlightCardTime() end
		-- the game's clock (only while it is being played)
		if self.pageId == "game" and gameState == "playing" and QL.blocksGame then
			QL.blocksGame:Tick(elapsed)
			syncGame(self)
		end
		-- a new tip now and then
		if self.pageId == "tip" then
			self.clock = self.clock + elapsed
			if self.clock >= TIP_SECS then self.clock = 0; self.tip = nextTip(); QL.FlightCardDraw() end
		end
	end)
	-- the game's keys (every other key passes on)
	f:SetScript("OnKeyDown", function(self, key)
		local handled = QL.FlightCardGameKey and QL.FlightCardGameKey(key) or false
		if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not handled) end
	end)
	if f.EnableKeyboard then f:EnableKeyboard(false) end
	-- closed any way: the interface comes back
	f:SetScript("OnHide", function() pauseGame(); QL.FlightCardRestoreUI() end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	f:Hide()
	card = f
	QL.flightCardFrame = f
	return f
end

-- the header's time: the flight timer's state (the same table, ticked by FlightTimer.lua)
function QL.FlightCardTime()
	local f = card
	if not f then return end
	local s = flight and flight.state
	if s and s.estimate and s.remaining then
		f.time:SetText((s.source == "measured" and "" or "~") .. clock(s.remaining))
		f.timeNote:SetText(s.waiting and L("Awaiting arrival") or L("Time left"))
		f.bar:SetValue(s.progress or 0)
	else
		f.time:SetText("")
		f.timeNote:SetText(L("In flight"))
		f.bar:SetValue(0)
	end
end

-- the scene: a picture on the disc (icon), or a big word on it (text), a caption at the bottom
local function scenePicture(f, icon, big, bigNote, color)
	local C = QL.Theme.C
	local sc = f.scene
	local c = color or C.accent
	if sc.map then sc.map.frame:Hide() end
	if sc.model then sc.model:Hide() end
	sc.halo:Show(); sc.ring:Show(); sc.disc:Show()
	sc.halo:SetVertexColor(c[1], c[2], c[3], 1)
	sc.ring:SetVertexColor(c[1], c[2], c[3], 0.9)
	sc.disc:SetVertexColor(C.canvas[1], C.canvas[2], C.canvas[3], 1)
	sc.icon:SetShown(icon ~= nil)
	if icon then sc.icon:SetTexture(MEDIA .. icon); sc.icon:SetVertexColor(1, 1, 1, 1) end
	sc.big:SetText(big or ""); sc.bigNote:SetText(bigNote or "")
	sc.big:SetShown(big ~= nil); sc.bigNote:SetShown(bigNote ~= nil)
end

-- the zone you land in on its map; false when the client has no picture for it
local function sceneMap(f, area)
	local sc = f.scene
	local uiMap = QL.AreaUiMap and QL.AreaUiMap(area)
	if not (uiMap and QL.ZoneMap and QL.ZoneMap.New) then return false end
	if not sc.map then
		local ok, m = pcall(QL.ZoneMap.New, sc.mapHolder, { compact = true })
		if not ok or not m then return false end
		sc.map = m
	end
	sc.map.frame:Show()
	local ok = pcall(sc.map.Fit, sc.map, uiMap)
	if not ok then sc.map.frame:Hide(); return false end
	if sc.model then sc.model:Hide() end
	sc.halo:Hide(); sc.ring:Hide(); sc.disc:Hide(); sc.icon:Hide(); sc.big:Hide(); sc.bigNote:Hide()
	return true
end

-- Laying the words out: each part placed under the one before (y grows downwards)
local function place(f, region, y, gap)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -y)
	region:Show()
	local h = region.GetStringHeight and tonumber(region:GetStringHeight()) or tonumber(region:GetHeight()) or 0
	if h <= 0 then h = 16 end
	return y + h + (gap or 0)
end

-- rows: { head = "TEXT" } or { text, right, color, dot, onClick }
local function placeRows(f, lines, y)
	local C = QL.Theme.C
	for i, r in ipairs(f.rows) do
		local l = lines[i]
		if not l then
			r:Hide(); r.onClick = nil
		else
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X - 6, -y)
			if l.head then
				r:SetHeight(HEAD_H)
				r.headText:SetText(l.head); r.headText:Show()
				r.text:SetText(""); r.right:SetText(""); r.dot:Hide()
				r.onClick = nil
				y = y + HEAD_H
			else
				r:SetHeight(ROW_H)
				r.headText:Hide()
				r.text:SetText(l[1])
				r.right:SetText(l[2] or "")
				local c = l[3] or C.text
				r.text:SetTextColor(c[1], c[2], c[3])
				local d = l[4] or C.accent
				r.dot:SetVertexColor(d[1], d[2], d[3], 1); r.dot:Show()
				r.onClick = l[5]
				y = y + ROW_H
			end
			r:Show()
		end
	end
	return y
end

-- The story cut to a few lines (the card has no scroll)
local STORY_MAX = 360
local function shortStory(text)
	if type(text) ~= "string" then return nil end
	text = text:gsub("%s+", " ")
	if #text <= STORY_MAX then return text end
	local cut = text:sub(1, STORY_MAX):match("^(.*)[%s%.,;]") or text:sub(1, STORY_MAX)
	return cut .. "…"
end

-- who: "Name · Zone" (the first spawn, as the detail panel does)
local function who(p)
	if not p then return nil end
	local zone = QL.QuestPlace and QL.QuestPlace(p.kind, p.id)
	return p.name .. (zone and ("  ·  " .. zone) or "")
end

local function drawQuest(f, id)
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local sc = f.scene
	local status = QL.NodeStatus and QL.NodeStatus(id, ctx)
	local giver, ender = QL.QuestStarter and QL.QuestStarter(id), QL.QuestFinisher and QL.QuestFinisher(id)
	-- the scene: the one you go to (the ender for a quest to hand in), in 3D; else the zone's map
	local face = (status == "ready" and ender) or giver or ender
	local shown = false
	if face and face.kind == "npc" and sc.model and QL.SetCreatureModel then
		if sc.map then sc.map.frame:Hide() end
		sc.halo:Hide(); sc.ring:Hide(); sc.disc:Hide(); sc.icon:Hide(); sc.big:Hide(); sc.bigNote:Hide()
		shown = QL.SetCreatureModel(sc.model, face.id, 1.6, false)
	end
	if not shown and not sceneMap(f, flight.arrival.area) then scenePicture(f, "quest_mark") end
	sc.caption:SetText(face and face.name or flight.arrival.name)
	sc.note:SetText(face and (status == "ready" and L("Hand in to") or L("Quest giver")) or L("Where you land"))
	-- the words
	f.back:ClearAllPoints()
	f.back:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -6)
	f.back:Show()
	local y = 44
	f.title:SetText(QL.QuestTitle(id) or ("#" .. id))
	local tc = QL.TitleColor and QL.TitleColor(id, ctx)
	if tc then f.title:SetTextColor(tc[1], tc[2], tc[3]) else f.title:SetTextColor(unpack(C.text)) end
	y = place(f, f.title, y, 6)
	local meta = {}
	local lv = QL.QuestLevel and QL.QuestLevel(id)
	if lv then meta[#meta + 1] = L("Lv %d"):format(lv) end
	if status and QL.StatusLabel then
		local st = T.STATUS[status]
		meta[#meta + 1] = (st and T.Hex({ st[1], st[2], st[3] }) or "") .. QL.StatusLabel(id, status, ctx) .. "|r"
	end
	local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
	if xp then meta[#meta + 1] = QL.XPText(xp) end
	f.qmeta:SetText(table.concat(meta, "  ·  "))
	y = place(f, f.qmeta, y, 16)
	local obj = QL.QuestObjectives and QL.QuestObjectives(id)
	if obj then
		f.objHead:SetText(L("OBJECTIVE"))
		y = place(f, f.objHead, y, 6)
		f.obj:SetText(obj)
		y = place(f, f.obj, y, 14)
	end
	local story = shortStory(QL.QuestDescription and QL.QuestDescription(id))
	if story then
		f.storyHead:SetText(L("STORY"))
		y = place(f, f.storyHead, y, 6)
		f.story:SetText(story)
		y = place(f, f.story, y, 14)
	end
	local lines = {}
	local g, e = who(giver), who(ender)
	if g then lines[#lines + 1] = T.Hex(C.dim) .. L("Start") .. ":|r  " .. g end
	if e then lines[#lines + 1] = T.Hex(C.dim) .. L("Turn in") .. ":|r  " .. e end
	if #lines > 0 then
		f.people:SetText(table.concat(lines, "\n"))
		y = place(f, f.people, y, 18)
	end
	-- the buttons: the arrow there once down; the quest in QuestLineage (the card closes)
	local guided = flight.guide == id
	f.action:SetLabel(guided and L("Pointing on landing") or L("Point the way on landing"))
	f.action:SetActive(not guided)
	f.action.onClick = function() flight.guide = id; QL.FlightCardDraw() end
	f.action:ClearAllPoints()
	f.action:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -y)
	f.action:Show()
	f.open:SetLabel(L("Open in QuestLineage"))
	f.open.onClick = function() f:Hide(); QL.Open(id) end
	f.open:ClearAllPoints()
	f.open:SetPoint("LEFT", f.action, "RIGHT", 12, 0)
	f.open:Show()
end

local function drawArrival(f)
	if flight.detail then return drawQuest(f, flight.detail) end
	local a = flight.arrival
	local T, C = QL.Theme, QL.Theme.C
	local sc = f.scene
	if not sceneMap(f, a.area) then scenePicture(f, "svc_flight") end
	sc.caption:SetText(a.name)
	sc.note:SetText(L("Where you land"))
	f.title:SetText(a.name)
	local y = place(f, f.title, 8, 8)
	if a.readyCount + a.availableCount == 0 then
		f.sub:SetText(L("No quests for you show in this zone."))
		place(f, f.sub, y, 0)
		return
	end
	local fc = a.forecast
	local gain = fc and fc.xp > 0 and (QL.XPText(fc.xp) .. ((fc.unknown or 0) > 0 and " +?" or "")) or nil
	f.sub:SetText(L("%d to hand in · %d to take"):format(a.readyCount, a.availableCount) .. (gain and ("  ·  " .. gain) or ""))
	y = place(f, f.sub, y, 14)
	local ctx = QL.Context()
	local lines = {}
	local function quest(id, status)
		local s = T.STATUS[status]
		local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
		lines[#lines + 1] = { QL.QuestTitle(id) or ("#" .. id), xp and QL.XPText(xp) or "",
			QL.TitleColor and QL.TitleColor(id, ctx), s and { s[1], s[2], s[3] }, function() flight.detail = id; QL.FlightCardGo("arrival", 1) end }
	end
	if #a.ready > 0 then
		lines[#lines + 1] = { head = L("TO HAND IN") }
		for _, id in ipairs(a.ready) do quest(id, "ready") end
	end
	if #a.available > 0 then
		lines[#lines + 1] = { head = L("TO TAKE") }
		local shown = #a.ready
		for _, id in ipairs(a.available) do
			if shown >= MAX_QUEST_ROWS then break end
			shown = shown + 1
			quest(id, "available")
		end
	end
	y = placeRows(f, lines, y) + 18
	if a.first then
		f.action:SetLabel(flight.guide and L("Pointing on landing") or L("Point the way on landing"))
		f.action:SetActive(not flight.guide)
		f.action.onClick = function() flight.guide = a.first; QL.FlightCardDraw() end
		f.action:ClearAllPoints()
		f.action:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -y)
		f.action:Show()
		f.foot:SetText(flight.guide and (QL.QuestTitle(flight.guide) or "") or L("Click a quest for its details."))
		f.foot:ClearAllPoints()
		f.foot:SetPoint("LEFT", f.action, "RIGHT", 14, 0)
		f.foot:SetWidth(TEXT_W - 254)
		f.foot:Show()
	end
end

local function drawSession(f)
	local C = QL.Theme.C
	local s = QL.SessionSummary()
	local level = tonumber(call(UnitLevel, "player")) or (QL.PlayerLevel and QL.PlayerLevel()) or 1
	local xp, max = tonumber(call(UnitXP, "player")) or 0, tonumber(call(UnitXPMax, "player")) or 0
	local frac = max > 0 and math.min(1, xp / max) or 0
	scenePicture(f, nil, tostring(level), L("LEVEL"), C.accent)
	f.scene.caption:SetText(L("%d%% of this level"):format(math.floor(frac * 100)))
	f.scene.note:SetText("")
	f.scene.levelBar:SetValue(frac)
	f.scene.levelBar:Show()
	f.title:SetText(L("This session"))
	local y = place(f, f.title, 8, 8)
	f.sub:SetText(L("Playing for %s"):format(duration(s.secs)) .. (s.levels > 0 and ("  ·  " .. L("+%d levels"):format(s.levels)) or ""))
	y = place(f, f.sub, y, 20)
	local tiles = {
		{ tostring(s.quests), L("Quests handed in") },
		{ QL.FormatNumber(s.xp), L("XP gained") },
		{ s.perHour and QL.FormatNumber(s.perHour) or "—", L("XP per hour") },
		{ s.toLevel and ("~" .. duration(s.toLevel)) or "—", L("Next level at this pace") },
	}
	local tw = f.tiles[1]:GetWidth() or 200
	for i, t in ipairs(f.tiles) do
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X + ((i - 1) % 2) * (tw + 16), -(y + math.floor((i - 1) / 2) * 108))
		t.value:SetText(tiles[i][1])
		t.value:SetTextColor(unpack((i == 4 and s.toLevel) and C.accent or C.text))
		t.caption:SetText(tiles[i][2])
		t:Show()
	end
	y = y + 2 * 108 + 6
	f.foot:SetText(s.perHour and L("Kill and quest XP alike; times are estimates.") or L("XP per hour comes after 10 minutes of play."))
	f.foot:SetWidth(TEXT_W)
	place(f, f.foot, y, 0)
end

-- Falling blocks (Blocks.lua): a page of the card on a look of its own (a dark violet well with pink
-- edges and bright blocks, mock PoleFoto/onizleme-oyun-2.png). The well replaces the scene on the left;
-- the numbers, the next piece and the keys sit on the right. WASD move/turn/fall, Space drops (and
-- starts or resumes), P pauses. The keyboard is taken only while this page shows and only for these
-- keys: every other key passes on. A game that is playing pauses when the page or the card goes away;
-- only the best score is kept (QuestLineageDB.blocksBest).
local NEON = {
	field = { 0.039, 0.020, 0.102, 1 }, pink = { 1, 0.314, 0.784, 1 }, grid = { 0.133, 0.078, 0.275, 1 },
	panel = { 0.086, 0.047, 0.196, 1 }, edge = { 0.337, 0.204, 0.588, 1 }, teal = { 0.235, 0.941, 0.863, 1 },
	gold = { 1, 0.839, 0.353, 1 }, text = { 0.941, 0.925, 1, 1 }, muted = { 0.667, 0.588, 0.843, 1 },
}
local KIND_COLOR = {
	I = { 0.157, 0.941, 1 }, O = { 1, 0.882, 0.235 }, T = { 0.784, 0.353, 1 }, S = { 0.275, 1, 0.549 },
	Z = { 1, 0.275, 0.431 }, J = { 0.353, 0.471, 1 }, L = { 1, 0.588, 0.157 },
}
local CELL = 18
local KEY_ACTION = { A = "left", D = "right", W = "rotate", S = "down", SPACE = "drop", P = "pause" }

function QL.FlightCardGameState() return gameState end

local function number(n) return QL.FormatNumber and QL.FormatNumber(n) or tostring(n) end

local function paintGame(f)
	local g, game = f.game, QL.blocksGame
	if not (g and game) then return end
	local cols, rows = QL.Blocks.COLS, QL.Blocks.ROWS
	local board = game:Board()
	for r = 1, rows do
		for c = 1, cols do
			local t, kind = g.cells[r][c], board[r][c]
			if kind then
				local k = KIND_COLOR[kind]
				t:SetVertexColor(k[1], k[2], k[3], 1)
				t:Show()
			else
				t:Hide()
			end
		end
	end
	local piece, kind = game:Piece()
	local k = KIND_COLOR[kind]
	for _, cell in ipairs(piece) do
		if cell[2] >= 0 and cell[2] < rows and cell[1] >= 0 and cell[1] < cols then
			local t = g.cells[cell[2] + 1][cell[1] + 1]
			t:SetVertexColor(k[1], k[2], k[3], 1)
			t:Show()
		end
	end
	-- the ghost: where it would land
	local ghost = game:Ghost()
	for i, t in ipairs(g.ghost) do
		local cell = ghost[i]
		if cell and cell[2] >= 0 and not game.over then
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", g, "TOPLEFT", g.ox + cell[1] * CELL + 1, -(g.oy + cell[2] * CELL + 1))
			t:SetVertexColor(k[1], k[2], k[3], 0.28)
			t:Show()
		else
			t:Hide()
		end
	end
	-- the next piece
	local cells, nkind = game:NextCells()
	local nk = KIND_COLOR[nkind]
	local minx, maxx, miny, maxy = 9, 0, 9, 0
	for _, c in ipairs(cells) do minx, maxx, miny, maxy = math.min(minx, c[1]), math.max(maxx, c[1]), math.min(miny, c[2]), math.max(maxy, c[2]) end
	local side = f.gameSide
	local px = (110 - (maxx - minx + 1) * 18) / 2
	local py = 54 + (60 - (maxy - miny + 1) * 18) / 2
	for i, t in ipairs(side.nextCells) do
		local c = cells[i]
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", side.nextBox, "TOPLEFT", px + (c[1] - minx) * 18 + 1, -(py + (c[2] - miny) * 18 + 1))
		t:SetVertexColor(nk[1], nk[2], nk[3], 1)
		t:Show()
	end
	-- the numbers
	local best = tonumber(QuestLineageDB and QuestLineageDB.blocksBest) or 0
	side.values.score:SetText(number(game.score))
	side.values.level:SetText(tostring(game.level))
	side.values.lines:SetText(tostring(game.lines))
	side.values.best:SetText(number(math.max(best, game.score)))
	-- the message over the well
	local msg
	if gameState == "ready" then msg = L("Press SPACE to start")
	elseif gameState == "paused" then msg = L("Paused") .. "\n" .. L("P or SPACE: go on")
	elseif gameState == "over" then msg = L("Game over") .. "\n" .. L("SPACE: a new game") end
	g.msg:SetText(msg or "")
	g.msg:SetShown(msg ~= nil)
	g.msgBack:SetShown(msg ~= nil)
	g.painted = game.version
end

-- the best score is kept; a finished game ends the play
function syncGame(f)
	local game = QL.blocksGame
	if not game then return end
	if type(QuestLineageDB) == "table" and game.score > (tonumber(QuestLineageDB.blocksBest) or 0) then
		QuestLineageDB.blocksBest = game.score
	end
	if game.over and gameState == "playing" then gameState = "over" end
	if f.game and (f.game.painted ~= game.version or f.game.paintedState ~= gameState) then
		f.game.paintedState = gameState
		paintGame(f)
	end
end

local function startGame(f)
	if not QL.Blocks then return end
	local game = QL.blocksGame
	if not game then game = QL.Blocks.New(); QL.blocksGame = game
	elseif game.over or gameState == "over" then game:Reset() end
	gameState = "playing"
	syncGame(f)
end

-- a key for the game: true when it was one of ours (the card then does not pass it on)
function QL.FlightCardGameKey(key)
	local f = card
	local act = KEY_ACTION[key]
	if not (f and act and f.pageId == "game" and QL.blocksGame) then return false end
	local game = QL.blocksGame
	if gameState ~= "playing" then
		if act == "drop" then
			if gameState == "paused" then gameState = "playing"; syncGame(f) else startGame(f) end
		elseif act == "pause" and gameState == "paused" then
			gameState = "playing"; syncGame(f)
		end
		return true
	end
	if act == "left" then game:Move(-1)
	elseif act == "right" then game:Move(1)
	elseif act == "rotate" then game:Rotate()
	elseif act == "down" then game:SoftDrop()
	elseif act == "drop" then game:HardDrop()
	elseif act == "pause" then gameState = "paused" end
	syncGame(f)
	return true
end

-- pause what is playing (the page changed, the card closed)
function pauseGame()
	if gameState == "playing" then gameState = "paused" end
end

local function buildGame(f)
	if f.game then return end
	local T = QL.Theme
	local cols, rows = QL.Blocks.COLS, QL.Blocks.ROWS
	-- the well, over the scene
	local g = CreateFrame("Frame", nil, f.page)
	g:SetAllPoints(f.scene)
	g:SetFrameLevel((f.scene:GetFrameLevel() or 1) + 30)
	T.Fill(g, NEON.field)
	T.Border(g, NEON.pink)
	g.ox, g.oy = math.floor((SCENE_W - cols * CELL) / 2), math.floor((SCENE_H - rows * CELL) / 2)
	g.lines = {}
	for c = 0, cols do
		local t = g:CreateTexture(nil, "BACKGROUND")
		t:SetTexture(T.WHITE)
		t:SetVertexColor(NEON.grid[1], NEON.grid[2], NEON.grid[3], 1)
		t:SetSize(1, rows * CELL)
		t:SetPoint("TOPLEFT", g, "TOPLEFT", g.ox + c * CELL, -g.oy)
		g.lines[#g.lines + 1] = t
	end
	for r = 0, rows do
		local t = g:CreateTexture(nil, "BACKGROUND")
		t:SetTexture(T.WHITE)
		t:SetVertexColor(NEON.grid[1], NEON.grid[2], NEON.grid[3], 1)
		t:SetSize(cols * CELL, 1)
		t:SetPoint("TOPLEFT", g, "TOPLEFT", g.ox, -(g.oy + r * CELL))
		g.lines[#g.lines + 1] = t
	end
	g.cells = {}
	for r = 1, rows do
		g.cells[r] = {}
		for c = 1, cols do
			local t = g:CreateTexture(nil, "ARTWORK")
			t:SetTexture(T.WHITE)
			t:SetSize(CELL - 2, CELL - 2)
			t:SetPoint("TOPLEFT", g, "TOPLEFT", g.ox + (c - 1) * CELL + 1, -(g.oy + (r - 1) * CELL + 1))
			t:Hide()
			g.cells[r][c] = t
		end
	end
	g.ghost = {}
	for i = 1, 4 do
		local t = g:CreateTexture(nil, "ARTWORK")
		t:SetTexture(T.WHITE)
		t:SetSize(CELL - 2, CELL - 2)
		t:Hide()
		g.ghost[i] = t
	end
	g.msgBack = g:CreateTexture(nil, "OVERLAY")
	g.msgBack:SetTexture(T.WHITE)
	g.msgBack:SetVertexColor(0, 0, 0, 0.82)
	g.msgBack:SetSize(cols * CELL, 64)
	g.msgBack:SetPoint("CENTER", g, "CENTER", 0, 20)
	g.msg = T.Text(g, 16, NEON.gold, "OVERLAY", true)
	g.msg:SetSize(cols * CELL - 12, 52)
	g.msg:SetPoint("CENTER", g.msgBack, "CENTER", 0, 0)
	g.msg:SetJustifyH("CENTER")
	if g.msg.SetWordWrap then g.msg:SetWordWrap(true) end
	f.game = g

	-- the right side: Next, the numbers, the keys, a button
	local s = CreateFrame("Frame", nil, f.page)
	s:SetAllPoints(f.page)
	s:SetFrameLevel((f.page:GetFrameLevel() or 1) + 5)
	local function panel(x, y, w, h, edge)
		local p = CreateFrame("Frame", nil, s)
		p:SetSize(w, h)
		p:SetPoint("TOPLEFT", s, "TOPLEFT", x, -y)
		T.Fill(p, NEON.panel)
		T.Border(p, edge or NEON.edge)
		return p
	end
	-- Next: the first column
	local nb = panel(TEXT_X, 84, 110, 154, NEON.teal)
	local nt = T.Text(nb, 11, NEON.teal, "OVERLAY", true)
	nt:SetPoint("TOP", nb, "TOP", 0, -12)
	nt:SetText(L("NEXT"))
	s.nextBox, s.nextTitle = nb, nt
	s.nextCells = {}
	for i = 1, 4 do
		local t = nb:CreateTexture(nil, "ARTWORK")
		t:SetTexture(T.WHITE)
		t:SetSize(16, 16)
		s.nextCells[i] = t
	end
	-- the numbers, two by two to its right
	s.values, s.captions = {}, {}
	local tw = math.floor((TEXT_W - 110 - 14 - 12) / 2)
	local stats = { { "score", "Score", NEON.text }, { "level", "Level", NEON.gold }, { "lines", "Lines", NEON.text }, { "best", "Best", NEON.teal } }
	for i, st in ipairs(stats) do
		local x = TEXT_X + 110 + 14 + ((i - 1) % 2) * (tw + 12)
		local y = 84 + math.floor((i - 1) / 2) * 84
		local p = panel(x, y, tw, 70)
		local v = T.Text(p, 20, st[3], "OVERLAY", true)
		v:SetPoint("TOP", p, "TOP", 0, -14)
		v:SetSize(tw - 8, 24)
		v:SetJustifyH("CENTER")
		local c = T.Text(p, 11, NEON.muted, "OVERLAY")
		c:SetPoint("BOTTOM", p, "BOTTOM", 0, 10)
		c:SetSize(tw - 8, 14)
		c:SetJustifyH("CENTER")
		s.values[st[1]], s.captions[st[1]] = v, c
		c.key = st[2]
	end
	-- the keys
	s.keysHead = T.Text(s, 11, NEON.muted, "OVERLAY", true)
	s.keysHead:SetPoint("TOPLEFT", s, "TOPLEFT", TEXT_X, -262)
	s.keys = {}
	local x = TEXT_X
	for i, k in ipairs({ { "A  D", "move" }, { "W", "rotate" }, { "S", "faster" }, { "Space", "drop" }, { "P", "pause" } }) do
		local kw = 16 + #k[1] * 7
		local cap = CreateFrame("Frame", nil, s)
		cap:SetSize(kw, 26)
		cap:SetPoint("TOPLEFT", s, "TOPLEFT", x, -284)
		T.Fill(cap, NEON.edge)
		T.Border(cap, NEON.edge)
		cap.text = T.Text(cap, 12, NEON.text, "OVERLAY", true)
		cap.text:SetPoint("CENTER", cap, "CENTER", 0, 0)
		cap.text:SetText(k[1])
		cap.label = T.Text(s, 11, NEON.muted, "OVERLAY")
		cap.label:SetPoint("TOP", cap, "BOTTOM", 0, -6)
		cap.words = k[2]
		s.keys[i] = cap
		x = x + math.max(kw, 56) + 14
	end
	s.newGame = T.Button(s, 130, 32)
	s.newGame:SetPoint("TOPLEFT", s, "TOPLEFT", TEXT_X, -344)
	s.newGame:SetActive(true)
	s.newGame:SetScript("OnClick", function()
		if QL.blocksGame then QL.blocksGame:Reset() end
		gameState = "ready"
		startGame(f)
	end)
	s.hint = T.Text(s, 11, NEON.muted, "OVERLAY")
	s.hint:SetPoint("LEFT", s.newGame, "RIGHT", 14, 0)
	f.gameSide = s
end

local function drawGame(f)
	if not QL.Blocks then
		f.title:SetText(L("Falling blocks"))
		place(f, f.title, 8, 0)
		return
	end
	buildGame(f)
	QL.blocksGame = QL.blocksGame or QL.Blocks.New()
	f.game:Show(); f.gameSide:Show()
	f.title:SetText(L("Falling blocks"))
	local y = place(f, f.title, 8, 6)
	f.sub:SetText(L("Pass the time in the air. The flight ends, the game waits."))
	place(f, f.sub, y, 0)
	-- the words (each draw: the language may have changed)
	local s = f.gameSide
	s.keysHead:SetText(L("CONTROLS"))
	for _, k in ipairs(s.keys) do k.label:SetText(L(k.words)) end
	for _, c in pairs(s.captions) do c:SetText(L(c.key)) end
	s.newGame:SetLabel(L("New game"))
	s.hint:SetText(L("Keys work only while this page is open."))
	paintGame(f)
end

local function drawTip(f)
	local C = QL.Theme.C
	f.tip = f.tip or nextTip()
	scenePicture(f, f.tip.icon or "icon", nil, nil, C.accent2 or C.accent)
	f.scene.caption:SetText(L("QuestLineage"))
	f.scene.note:SetText(L("A new tip every %d s"):format(TIP_SECS))
	f.title:SetText(L("Did you know?"))
	local y = place(f, f.title, 8, 22)
	f.body:SetText(L(f.tip.text))
	y = place(f, f.body, y, 28)
	if f.tip.go then
		f.action:SetLabel(L("Show me"))
		f.action:SetActive(true)
		f.action.onClick = function() local go = f.tip.go; f:Hide(); go() end
		f.action:ClearAllPoints()
		f.action:SetPoint("TOPLEFT", f.page, "TOPLEFT", TEXT_X, -y)
		f.action:Show()
	end
end

function QL.FlightCardDraw()
	local f = card
	if not (f and flight) then return end
	local C = QL.Theme.C
	local on = pagesOn()
	local index = 1
	for i, p in ipairs(on) do if p.id == f.pageId then index = i end end
	local def = on[index]
	if not def then return end
	f.pageId = def.id
	f.kicker:SetText(L("IN FLIGHT") .. "  ·  " .. L(def.kicker))
	f.head:SetText(flight.name or (flight.arrival and flight.arrival.name) or L("Flight"))
	-- every part hidden; each page shows and places what it uses
	f.sub:Hide(); f.body:Hide(); f.foot:Hide(); f.foot:SetText("")
	for _, t in ipairs(f.tiles) do t:Hide() end
	for _, r in ipairs(f.rows) do r:Hide(); r.onClick = nil end
	f.scene.levelBar:Hide()
	f.action:Hide(); f.action.onClick = nil
	f.back:Hide(); f.qmeta:Hide(); f.objHead:Hide(); f.obj:Hide(); f.storyHead:Hide(); f.story:Hide(); f.people:Hide(); f.open:Hide()
	f.title:SetTextColor(unpack(C.text))
	if f.game then f.game:Hide(); f.gameSide:Hide() end
	-- the keyboard is the game's only while its page shows; what plays pauses when it goes
	if def.id ~= "game" then pauseGame() end
	if f.EnableKeyboard then f:EnableKeyboard(def.id == "game") end
	if def.id == "arrival" then drawArrival(f)
	elseif def.id == "session" then drawSession(f)
	elseif def.id == "game" then drawGame(f)
	else drawTip(f) end
	-- the dots (one per page that is on), back and next
	local span = #on * 22
	for i, d in ipairs(f.dots) do
		local p = on[i]
		if p then
			d.page = p.id
			d:ClearAllPoints()
			d:SetPoint("BOTTOM", f, "BOTTOM", -span / 2 + (i - 0.5) * 22, 28)
			local cur = i == index
			d.tex:SetSize(cur and 12 or 8, cur and 12 or 8)
			if cur then d.tex:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
			else d.tex:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.8) end
			d:Show()
		else
			d:Hide()
		end
	end
	f.prev:SetEnabled(index > 1)
	f.prev:SetAlpha(index > 1 and 1 or 0.4)
	f.prev:SetShown(#on > 1)
	local nextDef = on[index + 1]
	f.next:SetLabel(nextDef and (L(nextDef.title) .. "  ›") or L("Close"))
	f.uiButton:SetLabel(uiFaded and L("Show the interface") or L("Hide the interface"))
	if f.brand and f.brand.Refresh then f.brand:Refresh() end
	QL.FlightCardTime()
end

function QL.FlightCardGo(page, dir)
	local f = card
	if not f then return end
	local on, from, to = pagesOn(), 1, 1
	for i, p in ipairs(on) do
		if p.id == f.pageId then from = i end
		if p.id == page then to = i end
	end
	f.dir = dir or (to >= from and 1 or -1)
	if page ~= "arrival" and flight then flight.detail = nil end
	f.pageId = page
	f.clock = 0
	f.anim = 0
	f.page:SetAlpha(0)
	QL.FlightCardDraw()
	-- without a frame loop (tests) the page lands at once
	if not (C_Timer and C_Timer.After) then f.anim = nil; f.page:SetAlpha(1) end
end

-- one page on (1) or back (-1); past the last: closed
function QL.FlightCardStep(delta)
	local f = card
	if not f then return end
	local on, index = pagesOn(), 1
	for i, p in ipairs(on) do if p.id == f.pageId then index = i end end
	local to = index + delta
	if to > #on then f:Hide(); return end
	if to < 1 then return end
	QL.FlightCardGo(on[to].id)
end

-- Shown when a flight starts (any page on); the first page on: arrival, else session, else tip.
function QL.ShowFlightCard(s)
	local db = QL.DB()
	if db.flightCard == false and not gameOnly() then return end
	flight = { area = nil, state = s, name = s and s.destination }
	if gameOnly() then
		-- no arrival information: the game alone
	elseif s and s.area then flight.area = s.area
	elseif s and s.destMap and QL.TaxiNodeArea then flight.area = QL.TaxiNodeArea(s.destMap, s.destX, s.destY) end
	if not gameOnly() and flight.area and db.flightCardArrival ~= false then flight.arrival = QL.FlightArrival(flight.area, QL.Context()) end
	if not flight.arrival then flight.area = nil end
	local on = pagesOn()
	if not on[1] then flight = nil; return end
	if InCombatLockdown and call(InCombatLockdown) then return end
	local ok, f = pcall(build)
	if not ok then QL.Debug("flight card: " .. tostring(f)); return end
	if not f then return end
	f.tip = nil
	f.pageId = nil
	f:Show()
	if db.flightCardHideUI ~= false then fadeUI(true) end
	QL.FlightCardGo(on[1].id)
end

function QL.HideFlightCard()
	if card then card:Hide() end
	QL.FlightCardRestoreUI()
end

QL.On("FLIGHT_STARTED", function(s) QL.ShowFlightCard(s) end)
QL.On("FLIGHT_ENDED", function()
	QL.HideFlightCard()
	-- "Point the way on landing": the arrow on that quest once you are down
	local id = flight and flight.guide
	flight = nil
	if id and QL.SetArrowTarget then QL.SetArrowTarget(id) end
end)
QL.Event("PLAYER_REGEN_DISABLED", function() QL.HideFlightCard() end)
-- never leave the interface faded (a reload mid-flight starts it at full alpha anyway)
QL.Event("PLAYER_LEAVING_WORLD", function() QL.FlightCardRestoreUI() end)
QL.On("SETTING_CHANGED", function(key)
	if type(key) == "string" and key:sub(1, 10) == "flightCard" and key ~= "flightCardPoint" and card and card:IsShown() then
		if QL.DB().flightCard == false and not gameOnly() then QL.HideFlightCard(); return end
		local on = pagesOn()
		if not on[1] then QL.HideFlightCard(); return end
		local still = false
		for _, p in ipairs(on) do if p.id == card.pageId then still = true end end
		if not still then card.pageId = on[1].id end
		QL.FlightCardDraw()
	end
end)

-- /ql ucus [area]: the card without flying, as if you flew to that zone (your own zone by default).
-- Again: as if you landed (the card closes; "Point the way on landing" turns the arrow).
function QL.FlightCardTest(rest)
	if card and card:IsShown() then
		QL.Fire("FLIGHT_ENDED")
		QL.Chat(L("Flight card test: landed."))
		return
	end
	if QL.DB().flightCard == false and not gameOnly() then QL.Chat(L("The flight card is off (settings: Route, \"In flight\").")); return end
	local area = tonumber(rest) or (QL.PlayerZone and QL.PlayerZone())
	QL.ShowFlightCard({ area = area })
	if card and card:IsShown() then
		QL.Chat(L("Flight card test: as if flying to %s. /ql ucus again to land."):format(area and QL.AreaName and QL.AreaName(area) or "?"))
	else
		QL.Chat(L("The flight card could not open (in combat?)."))
	end
end
