-- The quest card: QuestLineage's own window for talking to quest NPCs, beside the game's window or
-- in its place. Four modes, one frame:
--   list      the NPC has several quests (GOSSIP_SHOW with quests, QUEST_GREETING): available
--             quests (difficulty colour, level, XP, a violet CHAIN n/m tag), quests in progress
--             (ready ones in green) and the NPC's other options (vendor, inn, ...); a click picks
--   detail    a quest offered (QUEST_DETAIL): warnings, the chain box, objective, what to do,
--             rewards, the story (folded); Decline / Accept
--   progress  a quest brought back (QUEST_PROGRESS): the chain box, the live objectives with their
--             counters, what to hand in (item tiles, money), what the NPC says; Close / Continue
--             (CompleteQuest, only when the quest can be completed)
--   complete  the reward screen (QUEST_COMPLETE): rewards (a click picks one of the choices, which
--             light up), XP and money, what the NPC says; Close / Complete quest (GetQuestReward)
-- The hero shows the NPC in 3D, a kicker for the mode (+ "CHAIN n/m"), the title in its
-- difficulty colour, tags and XP. The footer has "Show the quest in the quest list" (the main
-- window on that quest, with its chain tree) in the quest modes.
--
-- The chain box: one dot per link of the chain (done green, this one lit and ringed, later dim),
-- "link 2 of 5 · 6 quests · XP left", done count and the next quest.
--
-- Turkish voice-over (the WoWTR_Voices addon, through its global WoWTR_Voices; none of its files
-- change): a speaker in the hero plays or stops the recording of the page shown (description,
-- progress or completion): dim when there is none, pulsing while it plays, hidden without the
-- addon. Setting voiceAutoplay (off): while off, WoWTR_Voices' automatic start of the recording the
-- card shows is held back (a check put in front of its PlayRecord); on, the card starts it if
-- nothing else did.
--
-- Settings: questCard (on), hideGameQuestFrame (the game's window, QuestFrame or GossipFrame, moved
-- off screen and made invisible while the card shows: Hide() would end the conversation through
-- its OnHide), acceptShow (on a quest you accept: a card, the main window or nothing), questCardPoint (where
-- the card sits when the game's window is hidden), questCardStory (the story open).
--
--   QL.ShowQuestCard(id)  QL.ShowQuestCardMode(mode, id)  QL.ShowNpcQuestList(host)
--   QL.HideQuestCard()  QL.NpcQuestEntries(host)  QL.OfferWarnings(id, ctx)  QL.questCard

local _, QL = ...
local L = QL.L

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
-- the new look's sizes: a 420 wide rounded window; PAD the margin; the header row, the hero (the NPC,
-- the title, its tags; it grows with the title), the footer; reward cards two to a row
local W, MAX_H, PAD = 420, 700, 18
local HEAD_ROW, HERO_MIN, PIC = 50, 112, 84
local FOOT_H = 68
local SECTION_W = W - 2 * (PAD - 4)
local BOX_W = SECTION_W - 2 * PAD
local TILE_W, TILE_H = math.floor((BOX_W - 8) / 2), 54
local CONTENT_W = SECTION_W
local ROW_H, HEAD_H = 44, 26
local MAX_DOTS = 9
local QUALITY = {
	[0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
	[4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}
local MODES = {
	list = { kicker = "QUESTS" },
	detail = { kicker = "NEW QUEST", voice = "description" },
	progress = { kicker = "QUEST IN PROGRESS", voice = "progress" },
	complete = { kicker = "QUEST COMPLETE", voice = "completion" },
}

local card

local function hex(c) return QL.Theme.Hex(c) end

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d, e, f = pcall(fn, ...)
	if ok then return a, b, c, d, e, f end
	return nil
end

-- Warnings about taking a quest: the quests it closes for good, the quest it is a breadcrumb to.
function QL.OfferWarnings(id, ctx)
	local out = {}
	if not QL.QuestExists(id) then return out end
	ctx = ctx or QL.Context()
	-- above the route's level setting (planLevelAbove): taking it is allowed, but say so
	local db = QL.DB()
	local lv, level = QL.QuestLevel(id), tonumber(ctx.level)
	local above = tonumber(db.planLevelAbove) or 3
	if db.levelWarning ~= false and lv and level and lv > level + above then
		out[#out + 1] = { danger = true, level = true,
			text = string.format(L("Level %d: %d levels above yours (your route setting allows %d)"), lv, lv - level, above) }
	end
	local closes = {}
	for _, e in ipairs(QL.Ids(QL.Q(id, "exclusiveTo"))) do
		if not ctx.done[e] then closes[#closes + 1] = QL.QuestTitle(e) end
	end
	if #closes > 0 then
		out[#out + 1] = { danger = true, text = L("Taking this quest closes for good: ") .. table.concat(closes, ", ") }
	end
	if QL.GearUpgradeLines then
		for _, line in ipairs(QL.GearUpgradeLines(id, ctx, 2)) do out[#out + 1] = { good = true, text = line } end
	end
	local target = QL.Ids(QL.Q(id, "breadcrumbForQuestId"))
	if #target > 0 then
		out[#out + 1] = { text = L("This is a breadcrumb to: ") .. QL.QuestTitle(target[1]) }
	end
	-- while a route runs: is this quest part of it? (the guide asks about a follow-up only after it
	-- is taken; this says so beforehand)
	if QL.RouteActive and QL.RouteActive() then
		local stop = QL.RouteStop and QL.RouteStop(id)
		if stop then
			local info = QL.RouteInfo and QL.RouteInfo()
			out[#out + 1] = { good = true, route = true,
				text = L("In your route: stop %d of %d"):format(stop, info and info.order and #info.order or stop) }
		elseif QL.PendingRouteChain and QL.PendingRouteChain(id) then
			out[#out + 1] = { route = true, text = L("Not in your route yet: after you take it, the guide asks whether to add it") }
		else
			out[#out + 1] = { route = true, text = L("Not in your route") }
		end
	end
	return out
end

-- The game's windows ----------------------------------------------------------------------------------

-- the game's window the card stands in for: QuestFrame, or GossipFrame for an NPC's quest list
local function hostFrame()
	if card and card.host == "gossip" then return rawget(_G, "GossipFrame") end
	return rawget(_G, "QuestFrame")
end

local hidden -- { frame, alpha, mouse, points } while a game window is kept out of sight

local function restoreGameFrame()
	if not hidden then return end
	local s, f = hidden, hidden.frame
	hidden = nil
	f:SetAlpha(s.alpha or 1)
	if f.EnableMouse then f:EnableMouse(s.mouse ~= false) end
	f:ClearAllPoints()
	if #s.points > 0 then
		for _, p in ipairs(s.points) do f:SetPoint(unpack(p)) end
	else
		f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
	end
	QL.gameQuestFrameHidden = false
end

-- The game may show or lay out its window again after we hid it (its own event handler, the panel
-- manager placing windows, another addon). While the card is open, a small watcher checks ten times a
-- second and hides it again; QL.questFrameReHidden counts how often (for /ql kart).
local hideGameFrame
local watch
local function watchHidden()
	if not watch and CreateFrame then
		watch = CreateFrame("Frame")
		watch.t = 0
		watch:SetScript("OnUpdate", function(self, elapsed)
			self.t = self.t + (elapsed or 0)
			if self.t < 0.1 then return end
			self.t = 0
			if not hidden or not (card and card:IsShown()) or not QL.DB().hideGameQuestFrame then self:Hide(); return end
			local f = hidden.frame
			local a = f.GetAlpha and f:GetAlpha() or 0
			-- a window clamped to the screen cannot go off it: then only its alpha tells
			local clamped = f.IsClampedToScreen and f:IsClampedToScreen() == true
			local left = not clamped and f.GetLeft and f:GetLeft()
			if (type(a) == "number" and a > 0.01) or (type(left) == "number" and left > -1000) then
				QL.questFrameReHidden = (QL.questFrameReHidden or 0) + 1
				if QL.Trace then QL.Trace("quest card: the game showed " .. tostring(f.GetName and f:GetName()) .. " again") end
				hideGameFrame()
			end
		end)
		QL.questCardWatch = watch
	end
	if watch then watch.t = 0; watch:Show() end
end

function hideGameFrame()
	local f = hostFrame()
	if not f then return end
	if QL.Trace then QL.Trace("quest card hides " .. tostring(f.GetName and f:GetName())) end
	if hidden and hidden.frame ~= f then restoreGameFrame() end
	if not hidden then
		local points = {}
		for i = 1, (f.GetNumPoints and f:GetNumPoints() or 0) do points[i] = { f:GetPoint(i) } end
		hidden = { frame = f, alpha = f:GetAlpha() or 1, mouse = f.IsMouseEnabled and f:IsMouseEnabled(), points = points }
	end
	-- applied again each time: the game's panel layout may have put it back
	f:SetAlpha(0)
	if f.EnableMouse then f:EnableMouse(false) end
	-- off screen as well, so its buttons cannot be clicked while invisible
	f:ClearAllPoints()
	f:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -4000, 0)
	QL.gameQuestFrameHidden = true
	watchHidden()
end

-- The quest window never opening at all (the way Immersion does it): while the card and
-- hideGameQuestFrame are on, QuestFrame does not get the events that open it, so there is nothing to
-- hide and nothing the game or another addon (WoWTR adds its parts to it) can bring back. The card
-- answers with the game's own functions (AcceptQuest, CompleteQuest, GetQuestReward, CloseQuest).
-- Should the card not show for one of these events, the event goes on to QuestFrame's own handler
-- (QL.ForwardQuestEvent), so a conversation never stays open unseen. GossipFrame keeps its events:
-- an NPC without quests still needs the game's gossip window.
local QUEST_FRAME_EVENTS = { "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }
local tookEvents = false

function QL.QuestFrameEventsTaken() return tookEvents end

function QL.ApplyQuestFrameEvents()
	local qf = rawget(_G, "QuestFrame")
	if not (qf and qf.UnregisterEvent and qf.RegisterEvent) then return end
	local db = QL.DB()
	local want = db.questCard ~= false and db.hideGameQuestFrame and true or false
	if want == tookEvents then return end
	for _, ev in ipairs(QUEST_FRAME_EVENTS) do
		if want then pcall(qf.UnregisterEvent, qf, ev) else pcall(qf.RegisterEvent, qf, ev) end
	end
	tookEvents = want
	if QL.Trace then QL.Trace("quest card: QuestFrame events " .. (want and "taken" or "given back")) end
end

function QL.ForwardQuestEvent(event, ...)
	if not tookEvents then return end
	local qf = rawget(_G, "QuestFrame")
	local fn = qf and qf.GetScript and qf:GetScript("OnEvent")
	if type(fn) == "function" then pcall(fn, qf, event, ...) end
end

QL.On("LOGIN", function() pcall(QL.ApplyQuestFrameEvents) end)

-- ends the conversation the card stands in for
local function closeConversation()
	if card and card.host == "gossip" then
		if C_GossipInfo and C_GossipInfo.CloseGossip then call(C_GossipInfo.CloseGossip) else call(rawget(_G, "CloseGossip")) end
	else
		call(rawget(_G, "CloseQuest"))
	end
end

-- Building --------------------------------------------------------------------------------------------

local function savePoint()
	local p, _, rp, x, y = card:GetPoint(1)
	QL.DB().questCardPoint = { p, rp, x, y }
end

local function choiceCountOf() return tonumber(call(rawget(_G, "GetNumQuestChoices"))) or 0 end

local function section(parent, title)
	local T, C = QL.Theme, QL.Theme.C
	local s = CreateFrame("Frame", nil, parent)
	-- a rounded card behind the section (the new look's panels)
	s.face = T.RoundCard(s, C.card, C.card, 12)
	s.head = T.Text(s, 10, C.accent, nil, true)
	s.head:SetPoint("TOPLEFT", PAD, -14)
	s.head:SetText(title)
	s.body = T.Text(s, 13, C.text)
	s.body:SetPoint("TOPLEFT", PAD, -34)
	s.body:SetPoint("RIGHT", s, "RIGHT", -PAD, 0)
	s.body:SetJustifyH("LEFT")
	s.body:SetJustifyV("TOP")
	if s.body.SetWordWrap then s.body:SetWordWrap(true) end
	return s
end

-- the reward cards: the picked choice (reward screen) gets the gold edge
local function paintChoices()
	local C = QL.Theme.C
	for _, t in ipairs(card.tiles) do
		if t:IsShown() then
			local q = QUALITY[t.quality or 1] or QUALITY[1]
			local picked = t.kind == "choice" and card.mode == "complete" and card.choice == t.index
			t.face:SetLine(picked and C.accent or C.line)
			t.edge:SetLine({ q[1], q[2], q[3], 1 })
			t.glow:SetShown(picked)
		end
	end
end

-- A reward (or an item to hand in) as a small card: the icon in its quality's colour, the name, what it
-- is ("One-hand, Dagger" / "x5"), and "▲" when it beats what you wear.
local function rewardTile(i)
	local T, C = QL.Theme, QL.Theme.C
	local t = card.tiles[i]
	if t then return t end
	t = CreateFrame("Button", nil, card.rewards)
	t:SetSize(TILE_W, TILE_H)
	t.face = T.RoundCard(t, C.cardHover, C.line, 10)
	t.glow = t:CreateTexture(nil, "BACKGROUND", nil, 2)
	t.glow:SetTexture(T.WHITE)
	t.glow:SetPoint("TOPLEFT", 3, -3); t.glow:SetPoint("BOTTOMRIGHT", -3, 3)
	t.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.10)
	t.glow:Hide()
	local box = CreateFrame("Frame", nil, t)
	box:SetSize(38, 38)
	box:SetPoint("LEFT", 8, 0)
	t.edge = T.RoundCard(box, { 0.06, 0.07, 0.1, 1 }, C.line, 7)
	t.icon = box:CreateTexture(nil, "ARTWORK")
	t.icon:SetPoint("TOPLEFT", 3, -3); t.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	t.count = T.Text(box, 11, C.text, "OVERLAY", true)
	t.count:SetPoint("BOTTOMRIGHT", -2, 2)
	t.name = T.Text(t, 12, C.text, nil, true)
	t.name:SetPoint("TOPLEFT", 54, -9)
	t.name:SetPoint("RIGHT", t, "RIGHT", -8, 0)
	t.name:SetJustifyH("LEFT")
	t.sub = T.Text(t, 10, C.muted)
	t.sub:SetPoint("TOPLEFT", t.name, "BOTTOMLEFT", 0, -4)
	t.sub:SetPoint("RIGHT", t, "RIGHT", -8, 0)
	t.sub:SetJustifyH("LEFT")
	t.up = T.Text(t, 10, { 0.29, 0.87, 0.5, 1 }, nil, true)
	t.up:SetPoint("BOTTOMRIGHT", -8, 7)
	t:SetScript("OnClick", function(self)
		-- a modified click: link it / try it on, as on the game's window
		if IsModifiedClick and self.link then
			if IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, self.link); return end
			if IsModifiedClick("DRESSUP") and DressUpItemLink then pcall(DressUpItemLink, self.link); return end
		end
		-- on the reward screen a click picks one of the choices
		if self.kind == "choice" and card.mode == "complete" then
			card.choice = self.index
			paintChoices()
			QL.RefreshCardFooter()
		end
	end)
	t:SetScript("OnEnter", function(self)
		if self.kind ~= "choice" or card.mode ~= "complete" or card.choice ~= self.index then self.face:SetLine(C.muted) end
		if GameTooltip and GameTooltip.SetQuestItem then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetQuestItem, GameTooltip, self.kind, self.index)
			GameTooltip:Show()
			-- what you wear, beside it
			if self.kind ~= "required" and GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
		end
	end)
	t:SetScript("OnLeave", function()
		paintChoices()
		if GameTooltip then GameTooltip:Hide() end
		if ShoppingTooltip1 and ShoppingTooltip1.Hide then pcall(ShoppingTooltip1.Hide, ShoppingTooltip1) end
		if ShoppingTooltip2 and ShoppingTooltip2.Hide then pcall(ShoppingTooltip2.Hide, ShoppingTooltip2) end
	end)
	card.tiles[i] = t
	return t
end

-- Where the work of a quest not taken yet is: the nearest spot of its objectives, else of its hand-in.
-- -> QL.Locate's answer ({ point, dist } or { otherMap }), the stage
local function workSpot(id, only)
	if not (id and QL.QuestStageTarget and QL.Locate) then return nil end
	for _, stage in ipairs(only and { only } or { "objective", "turnin" }) do
		local t = QL.QuestStageTarget(id, stage)
		if t and t.points and #t.points > 0 then
			local loc = QL.Locate(t)
			if loc and (loc.point or loc.otherMap) then return loc, stage end
		end
	end
	return nil
end

-- "640 yd away" (straight line), or "In Mulgore" when it is on another map; nil when unknown
local function workDistance(id)
	local loc = workSpot(id)
	if not loc then return nil end
	if loc.dist and QL.FormatDistance then return L("%s away"):format(QL.FormatDistance(loc.dist)) end
	if loc.otherMap and QL.MapName then
		local name = QL.MapName(loc.otherMap.map)
		if name then return L("In %s"):format(name) end
	end
	return nil
end

-- "Show on map": the world map on that spot, the way mark on it; opts.focus = only a ring with the
-- quest's name there (the Quests page), the arrow left alone
function QL.ShowQuestOnMap(id, stage, opts)
	local loc = workSpot(id, stage)
	local spot = loc and (loc.point or loc.otherMap) -- otherMap is the spot itself
	local how = opts and opts.focus and { focus = true, title = QL.QuestTitle(id) } or nil
	if not spot or not (QL.ShowSpotOnWorldMap and QL.ShowSpotOnWorldMap(spot, how)) then
		QL.Print(L("No location data"), "warn")
	end
end

-- A row of the NPC's quest list (also used for its group headings).
local function listRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = card.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, card.scroll.child)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(20, 20)
	r.icon:SetPoint("LEFT", 12, 0)
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 42, -7)
	r.title:SetPoint("RIGHT", r, "RIGHT", -84, 0)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.tag = T.Text(r, 10, C.accent2, nil, true)
	r.tag:SetPoint("TOPRIGHT", -12, -8)
	r.tag:SetJustifyH("RIGHT")
	r.head = T.Text(r, 10, C.accent, nil, true)
	r.head:SetPoint("BOTTOMLEFT", 16, 6)
	r.line = r:CreateTexture(nil, "BORDER")
	r.line:SetTexture(T.WHITE)
	r.line:SetHeight(1)
	r.line:SetPoint("BOTTOMLEFT", 16, 0); r.line:SetPoint("BOTTOMRIGHT", -16, 0)
	T.Color(r.line, C.lineSoft)
	r:SetScript("OnClick", function(self) if self.pick then self.pick() end end)
	r:SetScript("OnEnter", function(self)
		if self.isHead then return end
		T.Color(self.bg, C.rowHover)
		if self.questId and QL.QuestExists(self.questId) then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			QL.FillQuestTooltip(tip, self.questId)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	card.rows[i] = r
	return r
end

-- a square button with a glyph (the footer's list and map buttons); .label keeps its name for the tip
local function toolButton(parent, icon, tipText, onClick)
	local T, C = QL.Theme, QL.Theme.C
	local b = T.ModernButton(parent, 40, 40)
	b.glyph = b:CreateTexture(nil, "OVERLAY")
	b.glyph:SetTexture(MEDIA .. icon)
	b.glyph:SetSize(18, 18)
	b.glyph:SetPoint("CENTER")
	b.glyph:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
	-- the name only in the tip: hidden (an alpha of 0 came back when the hover repainted its colour)
	b.label:Hide()
	b.tipText = tipText
	b:SetScript("OnClick", onClick)
	b:HookScript("OnEnter", function(self)
		self.glyph:SetVertexColor(C.text[1], C.text[2], C.text[3], 1)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_TOP")
		tip:AddLine(self.label:GetText() or self.tipText or "", 1, 1, 1)
		tip:Show()
	end)
	b:HookScript("OnLeave", function(self)
		self.glyph:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
		QL.Tip():Hide()
	end)
	return b
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	card = CreateFrame("Frame", "QuestLineageQuestCard", UIParent)
	card:SetSize(W, 400)
	card:SetScale(math.max(0.6, math.min(1.6, (tonumber(QL.DB().cardScale) or 100) / 100)))
	card:SetFrameStrata("HIGH")
	card:SetToplevel(true)
	card:SetClampedToScreen(true)
	card:SetMovable(true)
	card:EnableMouse(true)
	card:RegisterForDrag("LeftButton")
	card:SetScript("OnDragStart", function(self) self:StartMoving() end)
	card:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint() end)
	-- the new look: a rounded window, a gold line along the top
	card.face = T.RoundCard(card, C.bg, C.line, 16)
	local top = card:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 18, 0); top:SetPoint("TOPRIGHT", -18, 0)
	top:SetHeight(3)
	T.Color(top, C.accent)
	QL.Theme.Glow(card, C.accent)

	-- the header row: what this is (a tag, with the chain), the speaker, close
	card.kickerTag = CreateFrame("Frame", nil, card)
	card.kickerTag:SetPoint("TOPLEFT", PAD, -16)
	card.kickerTag:SetHeight(24)
	card.kickerTag.face = T.RoundCard(card.kickerTag, { 0.25, 0.20, 0.10, 1 }, { 0.25, 0.20, 0.10, 1 }, 12)
	card.kicker = T.Text(card.kickerTag, 10, C.accent, nil, true)
	card.kicker:SetPoint("LEFT", 12, 0)
	local close = T.CloseButton(card)
	close:SetPoint("TOPRIGHT", -8, -10)
	card.close = close

	-- hero: the NPC (3D, or the quest mark), the title, who, and tags (level, XP, distance)
	local hero = CreateFrame("Frame", nil, card)
	hero:SetPoint("TOPLEFT", PAD - 4, -HEAD_ROW)
	hero:SetPoint("RIGHT", card, "RIGHT", -(PAD - 4), 0)
	hero:SetHeight(HERO_MIN)
	hero.face = T.RoundCard(hero, C.card, C.card, 14)
	card.hero = hero
	local pic = CreateFrame("Frame", nil, hero)
	pic:SetSize(PIC, PIC)
	pic:SetPoint("TOPLEFT", 14, -14)
	pic.face = T.RoundCard(pic, { 0.12, 0.10, 0.07, 1 }, C.accent, 14)
	card.pic = pic
	local ok, model = pcall(CreateFrame, "PlayerModel", nil, pic)
	if ok and model then
		model:SetPoint("TOPLEFT", 3, -3); model:SetPoint("BOTTOMRIGHT", -3, 3)
		card.model = model
	end
	card.mark = pic:CreateTexture(nil, "ARTWORK")
	card.mark:SetTexture(MEDIA .. "quest_mark")
	card.mark:SetSize(44, 44)
	card.mark:SetPoint("CENTER")
	card.mark:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	local textX = 14 + PIC + 14
	card.title = T.Text(hero, 17, C.text, nil, true)
	card.title:SetPoint("TOPLEFT", textX, -14)
	card.title:SetPoint("RIGHT", hero, "RIGHT", -14, 0)
	card.title:SetJustifyH("LEFT")
	if card.title.SetWordWrap then card.title:SetWordWrap(true) end
	card.npc = T.Text(hero, 11, C.muted)
	card.npc:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -5)
	card.npc:SetPoint("RIGHT", hero, "RIGHT", -14, 0)
	card.npc:SetJustifyH("LEFT")
	if card.npc.SetWordWrap then card.npc:SetWordWrap(true) end
	-- the list's line (counts); a quest page shows tags instead
	card.meta = T.Text(hero, 11, C.muted)
	card.meta:SetPoint("TOPLEFT", card.npc, "BOTTOMLEFT", 0, -6)
	card.meta:SetPoint("RIGHT", hero, "RIGHT", -14, 0)
	card.meta:SetJustifyH("LEFT")
	if card.meta.SetWordWrap then card.meta:SetWordWrap(true) end
	card.xp = T.Text(hero, 12, C.accent, nil, true)
	card.xp:SetPoint("TOPLEFT", card.meta, "BOTTOMLEFT", 0, -6)
	card.xp:SetJustifyH("LEFT")
	card.tags = {}
	for i = 1, 3 do card.tags[i] = T.Pill(hero); card.tags[i]:Hide() end

	-- the voice-over speaker, beside the close button
	local sp = CreateFrame("Button", "QuestLineageQuestCardSpeaker", card)
	sp:SetSize(28, 28)
	sp:SetPoint("RIGHT", close, "LEFT", -4, 0)
	sp.bg = sp:CreateTexture(nil, "BACKGROUND")
	sp.bg:SetTexture(MEDIA .. "disc")
	sp.bg:SetAllPoints()
	sp.bg:SetVertexColor(C.card[1], C.card[2], C.card[3], 0.9)
	sp.pulse = sp:CreateTexture(nil, "BORDER")
	sp.pulse:SetTexture(MEDIA .. "ring")
	sp.pulse:SetPoint("CENTER")
	sp.pulse:Hide()
	sp.icon = sp:CreateTexture(nil, "ARTWORK")
	sp.icon:SetTexture(MEDIA .. "speaker")
	sp.icon:SetSize(18, 18)
	sp.icon:SetPoint("CENTER")
	sp:SetScript("OnClick", function() if card.questId then QL.ToggleCardVoice(card.questId) end end)
	sp:SetScript("OnEnter", function(self)
		local state = card.questId and QL.CardVoiceState(card.questId)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Turkish voice-over"), 1, 1, 1)
		if state == "playing" then
			tip:AddLine(L("Playing · click to stop"), C.accent[1], C.accent[2], C.accent[3])
		elseif state == "ready" then
			tip:AddLine(L("Click to listen"), C.muted[1], C.muted[2], C.muted[3])
		else
			tip:AddLine(L("This quest has no voice-over yet"), C.muted[1], C.muted[2], C.muted[3])
		end
		tip:Show()
	end)
	sp:SetScript("OnLeave", function() QL.Tip():Hide() end)
	sp:Hide()
	card.speaker = sp
	-- the speaker's state: looked at a few times a second while the card shows (it pulses while playing)
	local tick, clock = 0, 0
	card:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		tick, clock = tick + elapsed, clock + elapsed
		if tick < (card.speaker.state == "playing" and 0.05 or 0.25) then return end
		tick = 0
		pcall(QL.UpdateCardSpeaker, clock)
	end)

	-- tabs: the quest | its story (a quest on offer) | its chain (a chain quest)
	card.tabs = {}
	for i, key in ipairs({ "quest", "story", "chain" }) do
		local b = T.ModernButton(card, 104, 30)
		b.key = key
		b:SetScript("OnClick", function(self)
			card.tab = self.key
			if card.questId then QL.ShowQuestCardMode(card.mode, card.questId) end
		end)
		b:Hide()
		card.tabs[i] = b
	end

	-- body (scrolls when long)
	local sf = T.Scroll(card)
	card.scroll = sf
	local body = sf.child
	card.sections = {
		warn = section(body, L("WARNING")),
		chain = section(body, L("CHAIN QUEST")),
		objective = section(body, L("OBJECTIVE")),
		tasks = section(body, L("WHAT TO DO")),
		rewards = section(body, L("REWARDS")),
		talk = section(body, ""),
		story = section(body, L("STORY")),
		chainList = section(body, L("THE CHAIN")),
	}
	card.taskRows, card.chainRows = {}, {}
	card.chainTreeBtn = T.ModernButton(card.sections.chainList, 180, 30)
	card.chainTreeBtn:SetScript("OnClick", function()
		if card.questId and QL.Open then QL.Open(card.questId) end
	end)
	card.sections.tasks.body:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	card.sections.talk.body:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	-- "Add to route" on the note that a quest is not in the running route
	card.routeBtn = T.ModernButton(card.sections.warn, 120, 26)
	card.routeBtn:SetPoint("TOPRIGHT", -PAD + 4, -8)
	card.routeBtn:SetScript("OnClick", function(self)
		if card.questId and QL.AddRouteQuest and QL.AddRouteQuest(card.questId, QL.RouteToken and QL.RouteToken()) then
			QL.Print(L("Added to the route."), "success")
			QL.ShowQuestCardMode(card.mode, card.questId)
		end
	end)
	card.routeBtn:Hide()
	card.rewards = CreateFrame("Frame", nil, card.sections.rewards)
	local box = CreateFrame("Frame", nil, card.sections.chain)
	box:SetPoint("TOPLEFT", card.sections.chain.head, "BOTTOMLEFT", 0, -6)
	box:SetWidth(CONTENT_W - 2 * PAD)
	box.dots, box.links = {}, {}
	box.line1 = T.Text(box, 12, C.text, nil, true)
	box.line1:SetPoint("TOPLEFT", 0, -44)
	box.line1:SetPoint("RIGHT", box, "RIGHT", 0, 0)
	box.line2 = T.Text(box, 11, C.muted)
	box.line2:SetPoint("TOPLEFT", box.line1, "BOTTOMLEFT", 0, -5)
	box.line2:SetPoint("RIGHT", box, "RIGHT", 0, 0)
	if box.line2.SetWordWrap then box.line2:SetWordWrap(true) end
	card.chainBox = box
	card.sections.chain.head:SetTextColor(C.accent2[1], C.accent2[2], C.accent2[3], 1)
	-- "Chain ›" on the box opens the Chain tab
	local more = CreateFrame("Button", nil, card.sections.chain)
	more:SetSize(90, 20)
	more:SetPoint("TOPRIGHT", -PAD + 4, -10)
	more.text = T.Text(more, 11, C.accent2, nil, true)
	more.text:SetPoint("RIGHT", 0, 0)
	more:SetScript("OnClick", function()
		card.tab = "chain"
		if card.questId then QL.ShowQuestCardMode(card.mode, card.questId) end
	end)
	more:SetScript("OnEnter", function(self) self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	more:SetScript("OnLeave", function(self) self.text:SetTextColor(C.accent2[1], C.accent2[2], C.accent2[3], 1) end)
	card.chainMore = more
	card.tiles = {}
	card.rows = {}

	-- footer: the quest list and the map as icons on the left, the two answers on the right
	local foot = CreateFrame("Frame", nil, card)
	foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
	foot:SetHeight(FOOT_H)
	local line = foot:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetPoint("TOPLEFT", PAD, 0); line:SetPoint("TOPRIGHT", -PAD, 0)
	line:SetHeight(1)
	T.Color(line, C.line)
	card.foot = foot
	card.accept = T.ModernButton(foot, 160, 40, true)
	card.accept:SetPoint("BOTTOMRIGHT", -PAD, 14)
	card.accept:SetScript("OnClick", function() QL.CardPrimary() end)
	card.decline = T.ModernButton(foot, 120, 40)
	card.decline:SetPoint("RIGHT", card.accept, "LEFT", -10, 0)
	card.decline:SetScript("OnClick", function() QL.CardSecondary() end)
	-- the main window on this quest: its place in the quest list and its chain tree
	card.showList = toolButton(foot, "nav_quests", nil, function() if card.questId then QL.Open(card.questId) end end)
	card.showList:SetPoint("BOTTOMLEFT", PAD, 14)
	card.chainButton = card.showList -- older name
	-- the world map on the quest's work (a quest on offer)
	card.mapBtn = toolButton(foot, "step_pin", nil, function() if card.questId then QL.ShowQuestOnMap(card.questId) end end)
	card.mapBtn:SetPoint("LEFT", card.showList, "RIGHT", 8, 0)

	-- Enter answers (Accept / Continue / Complete quest); 1-9 pick a reward on the reward screen.
	-- Every other key goes on to the game (movement, chat); out of combat only (the game refuses the
	-- key switch in combat: the keys then go on as usual).
	if card.EnableKeyboard then
		card:SetScript("OnKeyDown", function(self, key)
			local take = false
			if key == "ENTER" or key == "NUMPADENTER" then
				take = self.mode ~= "list" and self.accept.ready ~= false
			elseif self.mode == "complete" and tonumber(key) then
				local n = tonumber(key)
				take = n >= 1 and n <= choiceCountOf()
				if take then self.choice = n; paintChoices(); QL.RefreshCardFooter() end
			end
			if take and self.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then
				pcall(self.SetPropagateKeyboardInput, self, false)
				if key == "ENTER" or key == "NUMPADENTER" then QL.CardPrimary() end
			end
		end)
		card:SetScript("OnKeyUp", function(self)
			if self.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then pcall(self.SetPropagateKeyboardInput, self, true) end
		end)
	end

	-- closing the card while the game's window is hidden ends the conversation (nothing else
	-- would be left on screen to answer the NPC)
	card:SetScript("OnHide", function()
		if not card.answered and not card.closing and QL.gameQuestFrameHidden then closeConversation() end
		restoreGameFrame()
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageQuestCard") end
	card:Hide()
	QL.questCard = card
end

-- Footer actions -----------------------------------------------------------------------------------

local function completable()
	local v = call(rawget(_G, "IsQuestCompletable"))
	return v == nil or v == true or v == 1
end

local function choiceCount() return tonumber(call(rawget(_G, "GetNumQuestChoices"))) or 0 end

-- The right-hand button: Accept / Continue / Complete quest.
-- While a route runs: is this offered quest one the route does not take (and not a chain's follow-up the
-- guide asks about itself after it is taken)? Setting acceptAskOffRoute (on).
function QL.AcceptOutsideRoute(id)
	if QL.DB().acceptAskOffRoute == false or not id then return false end
	if not (QL.RouteActive and QL.RouteActive()) then return false end
	if QL.QuestExists and not QL.QuestExists(id) then return false end
	if QL.RouteHasQuest and QL.RouteHasQuest(id) then return false end
	if QL.RouteStop and QL.RouteStop(id) then return false end
	if QL.PendingRouteChain and QL.PendingRouteChain(id) then return false end
	return true
end

function QL.CardPrimary()
	local mode = card.mode
	if mode == "detail" then
		local function take()
			card.answered = true
			if QL.Trace then QL.Trace("quest card AcceptQuest") end
			call(rawget(_G, "AcceptQuest"))
			QL.HideQuestCard()
		end
		local id = card.questId
		if QL.AcceptOutsideRoute(id) and QL.Theme.Confirm then
			-- ask first: the card stays open behind the question (Cancel changes nothing)
			local token = QL.RouteToken and QL.RouteToken()
			QL.Theme.Confirm(L("NOT IN YOUR ROUTE"),
				L("%s is not part of your route. Take it anyway?"):format(QL.QuestTitle(id)),
				L("Take it"), take,
				L("Take it and add to the route"), function()
					if QL.AddRouteQuest then pcall(QL.AddRouteQuest, id, token) end
					take()
				end, "accent")
			return
		end
		take()
	elseif mode == "progress" then
		if not completable() then return end
		card.answered = true
		if QL.Trace then QL.Trace("quest card CompleteQuest") end
		call(rawget(_G, "CompleteQuest")) -- the reward screen follows (QUEST_COMPLETE)
	elseif mode == "complete" then
		local n = choiceCount()
		local pick = card.choice or (n == 1 and 1) or 0
		if n > 1 and not card.choice then
			QL.Print(L("Pick one of the rewards first."), "warn")
			return
		end
		card.answered = true
		if QL.Trace then QL.Trace("quest card GetQuestReward") end
		call(rawget(_G, "GetQuestReward"), pick)
		QL.HideQuestCard()
	end
end

-- The left-hand button: Decline, or Close.
function QL.CardSecondary()
	card.answered = true
	if card.mode == "detail" then
		call(rawget(_G, "DeclineQuest"))
		QL.HideQuestCard()
	else
		closeConversation()
		QL.HideQuestCard()
	end
end

function QL.RefreshCardFooter()
	local mode = card.mode
	local quest = mode ~= "list"
	card.showList:SetShown(quest)
	card.accept:SetShown(quest)
	-- a quest on offer also gets "Show on map"
	card.mapBtn:SetShown(mode == "detail")
	card.foot:SetHeight(FOOT_H)
	local primary = mode == "detail" and L("Accept") or (mode == "progress" and L("Continue") or L("Complete quest"))
	local ready = true
	if mode == "progress" then ready = completable() end
	if mode == "complete" then ready = choiceCount() <= 1 or card.choice ~= nil end
	card.accept:SetLabel(primary)
	card.accept.ready = ready
	card.accept:SetAlpha(ready and 1 or 0.45)
	card.decline:SetLabel(mode == "detail" and L("Decline") or L("Close"))
	-- the list has only Close: it takes the place of the answers
	card.decline:ClearAllPoints()
	if quest then card.decline:SetPoint("RIGHT", card.accept, "LEFT", -10, 0) else card.decline:SetPoint("BOTTOMRIGHT", -PAD, 14) end
	card.showList:SetLabel(L("Show the quest in the quest list"))
	card.mapBtn:SetLabel(L("Show on map"))
end

-- Filling -------------------------------------------------------------------------------------------

local function placeCard()
	card:ClearAllPoints()
	local host = hostFrame()
	if QL.gameQuestFrameHidden or not (host and host:IsShown()) then
		local p = QL.DB().questCardPoint
		if type(p) == "table" and p[1] then
			card:SetPoint(p[1], UIParent, p[2], p[3], p[4])
		else
			card:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 24, -116)
		end
	else
		card:SetPoint("TOPLEFT", host, "TOPRIGHT", 6, 0)
	end
end

local function setModel()
	local m = card.model
	card.mark:Show()
	if not m then return end
	m:Hide()
	local shown = false
	if UnitExists and UnitExists("npc") and m.SetUnit then
		shown = pcall(m.SetUnit, m, "npc") and true or false
	end
	if shown then
		if m.SetPortraitZoom then pcall(m.SetPortraitZoom, m, 1) end
		if m.SetCamDistanceScale then pcall(m.SetCamDistanceScale, m, 1.5) end
		if m.SetPosition then pcall(m.SetPosition, m, 0, 0, 0) end
		m:Show()
		card.mark:Hide()
	end
end

local function money(v)
	if QL.MoneyText then return QL.MoneyText(v) end
	v = math.floor(tonumber(v) or 0)
	local g, s, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 then parts[#parts + 1] = s .. "s" end
	if c > 0 then parts[#parts + 1] = c .. "c" end
	return #parts > 0 and table.concat(parts, " ") or "0c"
end

local function itemIdOf(kind, i)
	local link = call(rawget(_G, "GetQuestItemLink"), kind, i)
	local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
	return id, link
end

-- The item cards of the page: rewards and choices, or (progress) what to hand in (with how many you
-- have). Two to a row. Also the lines under them: money, reputation, how a choice is made.
local function itemTiles(sec, mode)
	local T, C = QL.Theme, QL.Theme.C
	local n = 0
	local ups = {}
	if mode ~= "progress" and card.questId and QL.QuestExists(card.questId) and QL.GearOn and QL.GearOn() and QL.QuestGearUpgrades then
		for _, u in ipairs(QL.QuestGearUpgrades(card.questId, QL.Context()) or {}) do if u.item then ups[u.item] = true end end
	end
	local function add(kind, count)
		for i = 1, count do
			local name, tex, num, quality, usable = call(GetQuestItemInfo, kind, i)
			if name or tex then
				n = n + 1
				local t = rewardTile(n)
				local item, link = itemIdOf(kind, i)
				if type(quality) ~= "number" or quality < 0 then quality = item and QL.ItemQuality and QL.ItemQuality(item) or 1 end
				t.kind, t.index, t.quality, t.link, t.item = kind, i, quality, link, item
				t.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
				t.icon:SetVertexColor(1, usable == false and 0.35 or 1, usable == false and 0.35 or 1, 1)
				t.count:SetText((num and num > 1) and num or "")
				local q = QUALITY[quality] or QUALITY[1]
				t.name:SetText(name or "…")
				t.name:SetTextColor(q[1], q[2], q[3], 1)
				local sub
				if kind == "required" then
					local have = item and GetItemCount and tonumber(call(GetItemCount, item)) or nil
					sub = have and (L("You have %d of %d")):format(have, num or 1) or (num and num > 1 and ("x" .. num) or "")
				else
					local facts = item and QL.ItemFacts and QL.ItemFacts(item)
					sub = facts and QL.LootItemKind and QL.LootItemKind(facts) or ""
					if usable == false then sub = hex(C.danger) .. L("You cannot use it") .. "|r" end
				end
				t.sub:SetText(sub or "")
				t.up:SetText(item and ups[item] and ("▲ " .. L("Upgrade")) or "")
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", ((n - 1) % 2) * (TILE_W + 8), -math.floor((n - 1) / 2) * (TILE_H + 8))
				t:Show()
			end
		end
	end
	local lines = {}
	local choices = 0
	if mode == "progress" then
		add("required", tonumber(call(rawget(_G, "GetNumQuestItems"))) or 0)
		local need = tonumber(call(rawget(_G, "GetQuestMoneyToGet"))) or 0
		if need > 0 then lines[#lines + 1] = L("Money: ") .. money(need) end
	else
		add("reward", tonumber(call(GetNumQuestRewards)) or 0)
		choices = choiceCount()
		add("choice", choices)
		local m = tonumber(call(GetRewardMoney)) or 0
		if m > 0 then lines[#lines + 1] = money(m) end
		if card.questId and QL.QuestExists(card.questId) and QL.QuestReputation then
			for _, r in ipairs(QL.QuestReputation(card.questId)) do
				if r[3] then lines[#lines + 1] = hex(C.muted) .. r[3] .. "|r  " .. (r[2] > 0 and ("+" .. r[2]) or tostring(r[2])) end
			end
		end
		if choices > 1 then
			if mode == "complete" then
				lines[#lines + 1] = hex(C.accent) .. L("Click the reward you want (%d to choose from)"):format(choices) .. "|r"
			else
				lines[#lines + 1] = hex(C.muted) .. L("Choose one of %d when you hand it in"):format(choices) .. "|r"
			end
		end
	end
	for i = n + 1, #card.tiles do card.tiles[i]:Hide() end
	paintChoices()
	local rows = math.ceil(n / 2)
	local h = rows > 0 and (rows * (TILE_H + 8) - 8) or 0
	card.rewards:ClearAllPoints()
	card.rewards:SetPoint("TOPLEFT", sec.head, "BOTTOMLEFT", 0, -10)
	card.rewards:SetSize(2 * TILE_W + 8, math.max(1, h))
	sec.body:ClearAllPoints()
	sec.body:SetPoint("TOPLEFT", card.rewards, "BOTTOMLEFT", 0, rows > 0 and -10 or 0)
	sec.body:SetPoint("RIGHT", sec, "RIGHT", -PAD, 0)
	sec.body:SetText(table.concat(lines, "\n"))
	return n > 0 or #lines > 0, h + (rows > 0 and 14 or 0)
end

-- Voice-over (WoWTR_Voices) ----------------------------------------------------------------------

local function voices()
	local V = rawget(_G, "WoWTR_Voices")
	if type(V) == "table" and type(V.Play) == "function" and type(V.GetRecord) == "function" then return V end
	return nil
end
local function voiceSection() return card and MODES[card.mode or ""] and MODES[card.mode].voice or "description" end
local function voiceKey(id, sectionName) return "quest:" .. tostring(id) .. ":" .. (sectionName or voiceSection()) end

-- nil without the addon (or on the list); "playing", "ready" (a recording exists) or "none".
function QL.CardVoiceState(id)
	local V = voices()
	if not V or not id or (card and card.mode == "list") then return nil end
	if V.playingKey == voiceKey(id) then return "playing" end
	local npc
	if type(V.ResolveSpeakerID) == "function" then
		local ok, n = pcall(V.ResolveSpeakerID, V)
		if ok then npc = n end
	end
	local ok, record = pcall(V.GetRecord, V, id, voiceSection(), npc)
	return (ok and record) and "ready" or "none"
end

function QL.ToggleCardVoice(id)
	local V = voices()
	if not V then return end
	local state = QL.CardVoiceState(id)
	if state == "playing" then
		if type(V.Stop) == "function" then pcall(V.Stop, V) end
	elseif state == "ready" then
		pcall(V.Play, V, id, voiceSection(), false)
	end
	pcall(QL.UpdateCardSpeaker)
end

function QL.UpdateCardSpeaker(clock)
	if not card then return end
	local C = QL.Theme.C
	local sp = card.speaker
	local state = card.questId and QL.CardVoiceState(card.questId)
	sp:SetShown(state ~= nil)
	sp.state = state
	if not state then return end
	if state == "playing" then
		sp.icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		local t = ((clock or 0) * 0.9) % 1
		sp.pulse:SetSize(28 + 14 * t, 28 + 14 * t)
		sp.pulse:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.8 * (1 - t))
		sp.pulse:Show()
	else
		sp.pulse:Hide()
		if state == "ready" then
			sp.icon:SetVertexColor(C.text[1], C.text[2], C.text[3], 1)
		else
			sp.icon:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.7)
		end
	end
end

-- WoWTR_Voices starts a page's recording by itself; hold that back for the page our card shows
-- unless voiceAutoplay is on. Only its automatic starts, only this one recording.
local function guardAutoplay()
	local V = voices()
	if not V or V.qlAutoplayGuard or type(V.PlayRecord) ~= "function" then return end
	local original = V.PlayRecord
	V.qlAutoplayGuard = true
	V.PlayRecord = function(self, key, record, automatic, ...)
		if automatic and card and card:IsShown() and card.questId and card.mode ~= "list"
			and key == voiceKey(card.questId) and not QL.DB().voiceAutoplay then
			return false
		end
		return original(self, key, record, automatic, ...)
	end
end
QL.GuardVoiceAutoplay = guardAutoplay

-- The chain box ---------------------------------------------------------------------------------------

-- One dot per link (layer) of the chain, joined by lines; done links green, this quest's link lit
-- with a ring, links still ahead dim. More than MAX_DOTS links: a window round this one, with
-- faded ends. Returns the box's height.
function QL.DrawCardChain(id, ctx, summary)
	local T, C = QL.Theme, QL.Theme.C
	local box = card.chainBox
	local chain = QL.BuildChain(id, ctx)
	local layers = chain and chain.layers or {}
	local here = summary.index
	local first, last = 1, #layers
	if #layers > MAX_DOTS then
		first = math.max(1, math.min(here - math.floor(MAX_DOTS / 2), #layers - MAX_DOTS + 1))
		last = first + MAX_DOTS - 1
	end
	local n = last - first + 1
	local inner = BOX_W - 40
	local gap = n > 1 and inner / (n - 1) or 0
	local done = T.STATUS.done
	for _, d in ipairs(box.dots) do d.ring:Hide(); d.fill:Hide() end
	for _, l in ipairs(box.links) do l:Hide() end
	local prevX
	box.lit = nil
	for k = 1, n do
		local li = first + k - 1
		local status = "later"
		if li == here then
			status = "here"
		else
			local allDone = #layers[li] > 0
			for _, nid in ipairs(layers[li]) do
				if chain.nodes[nid].status ~= "done" then allDone = false end
			end
			if allDone then status = "done" elseif li < here then status = "before" end
		end
		local d = box.dots[k]
		if not d then
			d = { ring = box:CreateTexture(nil, "OVERLAY"), fill = box:CreateTexture(nil, "OVERLAY", nil, 1) }
			d.ring:SetTexture(MEDIA .. "ring")
			d.fill:SetTexture(MEDIA .. "disc")
			box.dots[k] = d
		end
		local x = 20 + (k - 1) * gap
		if n == 1 then x = BOX_W / 2 end
		local size = status == "here" and 22 or 12
		d.ring:SetSize(size, size)
		d.ring:ClearAllPoints(); d.ring:SetPoint("CENTER", box, "TOPLEFT", x, -24)
		d.fill:SetSize(status == "here" and 12 or 8, status == "here" and 12 or 8)
		d.fill:ClearAllPoints(); d.fill:SetPoint("CENTER", box, "TOPLEFT", x, -24)
		local fade = ((k == 1 and first > 1) or (k == n and last < #layers)) and 0.4 or 1
		if status == "here" then
			d.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
			d.fill:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
			box.lit = k
		elseif status == "done" then
			d.ring:SetVertexColor(done[1], done[2], done[3], 0.9 * fade)
			d.fill:SetVertexColor(done[1], done[2], done[3], 0.9 * fade)
		else
			d.ring:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.7 * fade)
			d.fill:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], (status == "before" and 0.5 or 0) * fade)
		end
		d.ring:Show(); d.fill:Show()
		d.status = status
		if prevX then
			local l = box.links[k - 1]
			if not l then
				l = box:CreateTexture(nil, "ARTWORK")
				l:SetTexture(T.WHITE)
				l:SetHeight(2)
				box.links[k - 1] = l
			end
			l:ClearAllPoints()
			l:SetPoint("LEFT", box, "TOPLEFT", prevX + 7, -24)
			l:SetPoint("RIGHT", box, "TOPLEFT", x - 7, -24)
			local before = li <= here
			local c = before and C.accent2 or C.line
			l:SetVertexColor(c[1], c[2], c[3], before and 0.8 or 0.9)
			l:Show()
		end
		prevX = x
	end
	-- the lines under the dots
	local ids = {}
	for nid in pairs(chain and chain.nodes or {}) do ids[#ids + 1] = nid end
	local cx = QL.ChainXP(ids, ctx)
	local line1 = L("Link %d of %d"):format(summary.index, summary.total) .. "  ·  " .. L("%d quests"):format(summary.size)
	if cx.remaining > 0 then line1 = line1 .. "  ·  " .. hex(C.accent) .. QL.XPText(cx.remaining) .. "|r" end
	T.SetFont(box.line1, 12, true)
	box.line1:SetText(line1)
	local more = {}
	if summary.doneCount and summary.doneCount > 0 then
		more[#more + 1] = hex(done) .. L("%d done"):format(summary.doneCount) .. "|r"
	end
	if summary.nextId then
		more[#more + 1] = L("Next: ") .. hex(C.text) .. QL.QuestTitle(summary.nextId) .. "|r"
	elseif summary.index == summary.total then
		more[#more + 1] = hex(C.accent) .. L("The last link of the chain") .. "|r"
	end
	box.line2:SetWidth(BOX_W)
	box.line2:SetText(table.concat(more, "  ·  "))
	local h = 44 + (box.line1:GetStringHeight() or 14) + 5 + ((#more > 0) and (box.line2:GetStringHeight() or 13) or 0) + 12
	box:SetHeight(h)
	box:Show()
	return h
end

-- What to do --------------------------------------------------------------------------------------

-- What to do, one row per task (2026-12-05, from PoleFoto/onizleme-npc-2.png): the objective's picture
-- in its kind's colour (slay red, loot gold, use green, talk white; a green tick when done), the verb and
-- the name, the counter on the right ("0/10"; a logged quest's own, else the number in the objective
-- text), and under it where: the zone of the nearest spot and how far it is in a straight line ("~600 yd",
-- an estimate) or the map it is on. A click shows its places on the map.
--   QL.CardTaskList(id, mode, ctx) -> { {kind, verb, name, have, need, done, where, task}, ... }
local KIND_COLOR = { slay = { 1, 0.42, 0.36 }, loot = { 1, 0.78, 0.3 }, use = { 0.45, 0.9, 0.5 }, talk = { 0.92, 0.92, 1 } }
local VERB = { slay = "Kill: ", loot = "Collect: ", use = "Use: ", talk = "Talk to: " }
local TASK_ROW, TASK_ROW_PLAIN = 42, 30

-- the number before a task's name in the objective text ("Kill 10 Syndicate Rogues"), else nil
local function needFromText(text, name)
	if type(text) ~= "string" or type(name) ~= "string" or name == "" then return nil end
	local low, nm = text:lower(), name:lower():gsub("(%W)", "%%%1")
	local n = low:match("(%d+)%s+" .. nm)
	n = tonumber(n)
	if n and n > 0 and n < 1000 then return n end
	return nil
end
QL.CardNeedFromText = needFromText

-- where a task is done: the nearest spot's zone and the straight-line distance (targets kept per task,
-- so the map projection is cached)
local taskTargets = {}
QL.On("INDEX_READY", function() taskTargets = {} end)
local function taskWhere(task)
	if type(task) ~= "table" or not (task.kind and task.id and QL.SpawnPoints and QL.Locate) then return nil end
	if task.kind ~= "npc" and task.kind ~= "object" and task.kind ~= "item" then return nil end
	local key = task.kind .. ":" .. task.id
	local target = taskTargets[key]
	if not target then
		local ok, pts = pcall(QL.SpawnPoints, task.kind, task.id)
		target = { points = ok and type(pts) == "table" and pts or {} }
		taskTargets[key] = target
	end
	if #target.points == 0 then return nil end
	local ok, loc = pcall(QL.Locate, target)
	if not ok or not loc then return nil end
	local parts = {}
	local p = loc.point or loc.otherMap
	local zone = p and QL.MapName and QL.MapName(p.map)
	if zone then parts[#parts + 1] = zone end
	if loc.dist and QL.FormatDistance then parts[#parts + 1] = "~" .. QL.FormatDistance(loc.dist) end
	return #parts > 0 and table.concat(parts, "  ·  ") or nil, loc.dist
end

function QL.CardTaskList(id, mode, ctx)
	ctx = ctx or QL.Context()
	local out = {}
	-- text: the objective's own words (they tell talking from slaying); shown: the name to show
	local function add(task, text, have, need, done, shown)
		local kind = QL.ObjectiveKind and QL.ObjectiveKind(task, text, need) or nil
		local name = shown or (task and (task.name or task.text)) or text
		if type(name) ~= "string" or name == "" then return end
		local where, dist = taskWhere(task)
		out[#out + 1] = { kind = kind, verb = kind and L(VERB[kind]) or "", name = name, have = have, need = need,
			done = done and true or false, where = (not done) and where or nil, dist = (not done) and dist or nil, task = task }
	end
	local logged = ctx and ctx.log and ctx.log[id]
	if logged or mode == "progress" then
		for _, o in ipairs(QL.ObjectiveRows and QL.ObjectiveRows(id, ctx) or {}) do
			-- the database's name, else the client's line without its counter
			local line = type(o.text) == "string" and o.text:gsub(":%s*%d+%s*/%s*%d+%s*$", "") or nil
			local name = (o.task and o.task.name) or line
			local before = #out
			add(o.task or { text = line }, o.text, o.have, o.need, o.done, name)
			if not o.task and #out > before then out[#out].task = nil end
		end
		if #out > 0 then return out end
	end
	local objText = (call(rawget(_G, "GetObjectiveText"))) or (QL.QuestObjectives and QL.QuestObjectives(id)) or ""
	for _, t in ipairs(QL.QuestExists(id) and QL.QuestTasks(id) or {}) do
		if t.kind ~= "rep" then
			local need = needFromText(objText, t.name) or needFromText(objText, t.text)
			add(t, t.text, need and 0 or nil, need, false)
		end
	end
	if #out == 0 and C_QuestLog and C_QuestLog.GetQuestObjectives then
		local list = call(C_QuestLog.GetQuestObjectives, id)
		if type(list) == "table" then
			for _, o in ipairs(list) do
				if type(o) == "table" and type(o.text) == "string" and o.text ~= "" then
					out[#out + 1] = { verb = "", name = o.text, done = o.finished and true or false }
				end
			end
		end
	end
	return out
end

local function taskRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local sec = card.sections.tasks
	local r = card.taskRows[i]
	if r then return r end
	r = CreateFrame("Button", nil, sec)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(22, 22)
	r.icon:SetPoint("TOPLEFT", 0, -2)
	r.name = T.Text(r, 13, C.text)
	r.name:SetPoint("TOPLEFT", 32, -2)
	r.name:SetPoint("RIGHT", r, "RIGHT", -56, 0)
	r.name:SetJustifyH("LEFT")
	if r.name.SetWordWrap then r.name:SetWordWrap(false) end
	r.sub = T.Text(r, 10, C.dim)
	r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -56, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r.count = T.Text(r, 13, C.accent, nil, true)
	r.count:SetPoint("TOPRIGHT", 0, -4)
	r.count:SetJustifyH("RIGHT")
	r:SetScript("OnClick", function(self)
		local e = self.entry
		if e and e.task and e.task.kind and e.task.id and QL.ShowTaskSources then
			QL.ShowTaskSources(e.task.kind, e.task.id, e.name, card.questId)
		end
	end)
	r:SetScript("OnEnter", function(self)
		local e = self.entry
		if not e then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(e.name, 1, 1, 1)
		if e.where then tip:AddLine(e.where, 0.8, 0.82, 0.88) end
		if e.dist then tip:AddLine(L("Straight line to the nearest spot: an estimate"), 0.6, 0.64, 0.75, true) end
		if e.task then tip:AddLine(L("Click: show where on the map"), 0.43, 0.63, 1) end
		tip:Show()
	end)
	r:SetScript("OnLeave", function() QL.Tip():Hide() end)
	card.taskRows[i] = r
	return r
end

-- the task rows under the section's head; returns their height
local function drawTaskRows(list)
	local T, C = QL.Theme, QL.Theme.C
	local done = T.STATUS.done
	for _, r in ipairs(card.taskRows) do r:Hide() end
	local y = 34
	local width = SECTION_W - 2 * PAD
	for i, e in ipairs(list) do
		local r = taskRow(i)
		r.entry = e
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", PAD, -y)
		r:SetWidth(width)
		local h = e.where and TASK_ROW or TASK_ROW_PLAIN
		r:SetHeight(h - 6)
		if e.done then
			r.icon:SetTexture(MEDIA .. "step_check")
			r.icon:SetVertexColor(done[1], done[2], done[3], 1)
		else
			r.icon:SetTexture(MEDIA .. "obj_" .. (e.kind or "use"))
			local kc = KIND_COLOR[e.kind or "use"] or KIND_COLOR.use
			r.icon:SetVertexColor(kc[1], kc[2], kc[3], 1)
		end
		local nc = e.done and C.dim or C.text
		r.name:SetText(hex(C.muted) .. (e.verb or "") .. "|r" .. hex(nc) .. e.name .. "|r")
		r.sub:SetText(e.where or "")
		r.sub:SetShown(e.where ~= nil)
		if e.need and e.need > 0 then
			r.count:SetText(("%d/%d"):format(e.have or 0, e.need))
			local cc = e.done and done or C.accent
			r.count:SetTextColor(cc[1], cc[2], cc[3], 1)
		else
			r.count:SetText(e.done and "✓" or "")
			r.count:SetTextColor(done[1], done[2], done[3], 1)
		end
		r:Show()
		y = y + h
	end
	card.taskShown = list
	return y - 34
end

-- The Chain tab: the chain's quests in order (one row per quest, its link number, status dot, title,
-- level, XP and giver), this quest ringed in the accent; a click opens a quest's information; under it
-- a button to the chain tree in QuestLineage's window.
local CHAIN_ROW = 44
local STATUS_WORD = { done = "Done", active = "In your log", ready = "Ready to turn in", available = "Can be taken",
	toolow = "Level too low", locked = "Locked", closed = "Closed for good", other = "Not for you" }

function QL.CardChainList(id, ctx)
	local chain = QL.BuildChain(id, ctx)
	if not chain then return nil end
	local out = {}
	for li, layer in ipairs(chain.layers or {}) do
		for _, qid in ipairs(layer) do
			local n = chain.nodes[qid]
			out[#out + 1] = { id = qid, link = li, status = n and n.status or "other", level = n and n.level, here = qid == id }
		end
	end
	return out, chain
end

local function chainRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local sec = card.sections.chainList
	local r = card.chainRows[i]
	if r then return r end
	r = CreateFrame("Button", nil, sec)
	r.face = T.RoundCard(r, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 8)
	r.ring = r:CreateTexture(nil, "ARTWORK")
	r.ring:SetTexture(MEDIA .. "ring")
	r.ring:SetSize(16, 16)
	r.ring:SetPoint("LEFT", 10, 0)
	r.dot = r:CreateTexture(nil, "OVERLAY")
	r.dot:SetTexture(MEDIA .. "disc")
	r.dot:SetSize(8, 8)
	r.dot:SetPoint("CENTER", r.ring, "CENTER")
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 34, -7)
	r.title:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r:SetScript("OnClick", function(self)
		if self.questId and self.questId ~= card.questId and QL.ShowQuestPreview then QL.ShowQuestPreview({ self.questId }, self.questId) end
	end)
	r:SetScript("OnEnter", function(self)
		if not self.here then self.face:SetFill(QL.Theme.C.cardHover or QL.Theme.C.card) end
		if self.questId and QL.FillQuestTooltip then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(QL.FillQuestTooltip, tip, self.questId)
			if not self.here then tip:AddLine(L("Click: the quest's information"), 0.43, 0.63, 1) end
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		if not self.here then self.face:SetFill({ 0, 0, 0, 0 }) end
		QL.Tip():Hide()
	end)
	card.chainRows[i] = r
	return r
end

-- the chain's rows in the Chain tab's section; returns their height
local function drawChainRows(id, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local done = T.STATUS.done
	for _, r in ipairs(card.chainRows) do r:Hide() end
	local list, chain = QL.CardChainList(id, ctx)
	list = list or {}
	local ids = {}
	for _, e in ipairs(list) do ids[#ids + 1] = e.id end
	local cx = QL.ChainXP and QL.ChainXP(ids, ctx) or { remaining = 0 }
	local head = L("THE CHAIN") .. "  ·  " .. L("%d quests"):format(#list)
	if (cx.remaining or 0) > 0 then head = head .. "  ·  " .. QL.XPText(cx.remaining) .. " " .. L("left") end
	card.sections.chainList.head:SetText(head)
	local y = 34
	local width = SECTION_W - 2 * PAD + 12
	local lastLink
	for i, e in ipairs(list) do
		local r = chainRow(i)
		r.questId, r.here = e.id, e.here
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", PAD - 6, -y)
		r:SetWidth(width)
		r:SetHeight(CHAIN_ROW - 4)
		r.face:SetFill(e.here and (C.cardFocus or C.card) or { 0, 0, 0, 0 })
		r.face:SetLine(e.here and C.accent or { 0, 0, 0, 0 })
		local sc
		if e.here then sc = C.accent
		elseif e.status == "done" then sc = done
		elseif e.status == "ready" then sc = T.STATUS.ready or C.accent
		elseif e.status == "active" or e.status == "available" then sc = C.text
		else sc = C.muted end
		r.ring:SetVertexColor(sc[1], sc[2], sc[3], 1)
		r.dot:SetVertexColor(sc[1], sc[2], sc[3], 1)
		r.dot:SetShown(e.here or e.status == "done" or e.status == "active" or e.status == "ready")
		local num = e.link ~= lastLink and (e.link .. ".  ") or "     "
		lastLink = e.link
		local tc = (e.status == "done" and not e.here) and C.dim or C.text
		r.title:SetText(hex(C.muted) .. num .. "|r" .. hex(tc) .. QL.QuestTitle(e.id) .. "|r")
		local bits = {}
		if e.level then
			local _, dc = QL.QuestDifficulty(e.level, ctx.level)
			bits[#bits + 1] = (dc and hex({ dc[1], dc[2], dc[3] }) or "") .. L("Lv %d"):format(e.level) .. (dc and "|r" or "")
		end
		bits[#bits + 1] = e.here and (hex(C.accent) .. L("This quest") .. "|r") or L(STATUS_WORD[e.status] or "")
		if e.status ~= "done" then
			local xp = QL.QuestXPAt and QL.QuestXPAt(e.id, ctx.level)
			if xp and xp > 0 then bits[#bits + 1] = QL.XPText(xp) end
		end
		local giver = QL.QuestStarter and QL.QuestStarter(e.id)
		if type(giver) == "table" and giver.name and e.status ~= "done" then bits[#bits + 1] = L("From") .. " " .. giver.name end
		r.sub:SetText(table.concat(bits, "  ·  "))
		r:Show()
		y = y + CHAIN_ROW
	end
	-- the chain tree in QuestLineage's window
	local b = card.chainTreeBtn
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", PAD, -(y + 6))
	b:SetLabel(L("Show the chain tree"))
	b:Show()
	card.chainShown = list
	return y - 34 + 44, chain
end

-- The NPC's quest list ---------------------------------------------------------------------------------

-- What the NPC offers: { available = {...}, active = {...}, options = {...} }, each entry
-- { id, title, level, complete, pick = function }. host: "gossip" (C_GossipInfo) or "quest" (the
-- quest greeting).
function QL.NpcQuestEntries(host)
	local out = { available = {}, active = {}, options = {} }
	local function idByTitle(title)
		if not title or not QL.SearchQuests then return nil end
		for _, qid in ipairs(QL.SearchQuests(title) or {}) do
			if QL.QuestTitle(qid) == title or QL.Q(qid, "name") == title then return qid end
		end
		return nil
	end
	if host == "gossip" then
		local G = C_GossipInfo or {}
		for _, q in ipairs(call(G.GetAvailableQuests) or {}) do
			local qid = q.questID
			out.available[#out.available + 1] = { id = qid, title = q.title, level = q.questLevel, trivial = q.isTrivial,
				pick = function() call(G.SelectAvailableQuest, qid) end }
		end
		for _, q in ipairs(call(G.GetActiveQuests) or {}) do
			local qid = q.questID
			out.active[#out.active + 1] = { id = qid, title = q.title, level = q.questLevel, complete = q.isComplete and true or false,
				pick = function() call(G.SelectActiveQuest, qid) end }
		end
		for _, o in ipairs(call(G.GetOptions) or {}) do
			local oid = o.gossipOptionID or o.optionID
			out.options[#out.options + 1] = { title = o.name, icon = o.icon, pick = function() call(G.SelectOption, oid) end }
		end
	else
		for i = 1, tonumber(call(rawget(_G, "GetNumAvailableQuests"))) or 0 do
			local title = call(rawget(_G, "GetAvailableTitle"), i)
			local _, _, _, _, qid = call(rawget(_G, "GetAvailableQuestInfo"), i)
			if type(qid) ~= "number" or qid <= 0 then qid = idByTitle(title) end
			out.available[#out.available + 1] = { id = qid, title = title, level = call(rawget(_G, "GetAvailableLevel"), i),
				pick = function() call(rawget(_G, "SelectAvailableQuest"), i) end }
		end
		for i = 1, tonumber(call(rawget(_G, "GetNumActiveQuests"))) or 0 do
			local title, complete = call(rawget(_G, "GetActiveTitle"), i)
			local qid = call(rawget(_G, "GetActiveQuestID"), i)
			if type(qid) ~= "number" or qid <= 0 then qid = idByTitle(title) end
			out.active[#out.active + 1] = { id = qid, title = title, level = call(rawget(_G, "GetActiveLevel"), i), complete = complete and true or false,
				pick = function() call(rawget(_G, "SelectActiveQuest"), i) end }
		end
	end
	return out
end

local function drawList(entries, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local done = T.STATUS.done
	local y, n = 6, 0
	local function row(isHead)
		n = n + 1
		local r = listRow(n)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		r:SetPoint("RIGHT", card.scroll.child, "RIGHT", 0, 0)
		r.isHead = isHead
		r.questId, r.pick = nil, nil
		r:SetHeight(isHead and HEAD_H or ROW_H)
		r:EnableMouse(not isHead)
		r.head:SetShown(isHead)
		r.line:SetShown(isHead)
		for _, p in ipairs({ r.icon, r.title, r.sub, r.tag }) do p:SetShown(not isHead) end
		T.Color(r.bg, { 0, 0, 0, 0 })
		r:Show()
		y = y + (isHead and HEAD_H or ROW_H)
		return r
	end
	local function heading(text, count)
		local r = row(true)
		r.head:SetText(L(text) .. "  " .. hex(C.muted) .. count .. "|r")
	end
	local function quest(e, active)
		local r = row(false)
		r.questId, r.pick = e.id, e.pick
		local known = e.id and QL.QuestExists(e.id)
		r.title:SetText((known and QL.QuestTitle(e.id)) or e.title or "?")
		local color = (known and QL.TitleColor(e.id, ctx)) or C.text
		local sub = {}
		local level = (known and QL.QuestLevel(e.id)) or e.level
		if active then
			if e.complete then
				color = { done[1], done[2], done[3] }
				sub[#sub + 1] = hex(done) .. L("Ready to hand in") .. "|r"
			else
				sub[#sub + 1] = L("In progress")
			end
			r.icon:SetTexture(MEDIA .. (e.complete and "quest_mark" or "ring"))
			local ic = e.complete and done or C.muted
			r.icon:SetVertexColor(ic[1], ic[2], ic[3], 1)
		else
			if level then sub[#sub + 1] = L("Level %d"):format(level) end
			local xp = known and QL.QuestXPAt(e.id, ctx.level)
			if xp then sub[#sub + 1] = hex(C.accent) .. QL.XPText(xp) .. "|r" end
			local dungeon = known and QL.DungeonMarkup(e.id, true)
			if dungeon then sub[#sub + 1] = dungeon end
			local away = known and workDistance(e.id)
			if away then sub[#sub + 1] = hex(C.muted) .. away .. "|r" end
			r.icon:SetTexture(MEDIA .. "quest_mark")
			local ic = e.trivial and C.dim or C.accent
			r.icon:SetVertexColor(ic[1], ic[2], ic[3], 1)
		end
		r.title:SetTextColor(color[1], color[2], color[3], 1)
		r.sub:SetText(table.concat(sub, "  ·  "))
		local summary = known and QL.ChainSummary(e.id, ctx)
		r.tag:SetText(summary and L("CHAIN %d/%d"):format(summary.index, summary.total) or "")
	end
	if #entries.available > 0 then
		heading("AVAILABLE QUESTS", #entries.available)
		for _, e in ipairs(entries.available) do quest(e, false) end
	end
	if #entries.active > 0 then
		heading("QUESTS IN PROGRESS", #entries.active)
		for _, e in ipairs(entries.active) do quest(e, true) end
	end
	if #entries.options > 0 then
		heading("OTHER", #entries.options)
		for _, o in ipairs(entries.options) do
			local r = row(false)
			r.pick = o.pick
			r.title:SetText(o.title or "?")
			r.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
			r.sub:SetText("")
			r.tag:SetText("")
			r.icon:SetTexture(o.icon or (MEDIA .. "disc"))
			if o.icon then r.icon:SetVertexColor(1, 1, 1, 1) else r.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.8) end
		end
	end
	for i = n + 1, #card.rows do card.rows[i]:Hide() end
	return y + 8
end

-- /ql kart: what the open card holds, to find why something does not show.
function QL.CardDebug()
	-- the game's window: is it kept out of sight, and did the game bring it back
	local db = QL.DB()
	local f = hidden and hidden.frame or hostFrame()
	QL.Chat(("settings: questCard %s · hideGameQuestFrame %s · quest window events taken %s · game window %s · hidden %s · alpha %s · left %s · shown again %d times")
		:format(tostring(db.questCard ~= false), tostring(db.hideGameQuestFrame and true or false), tostring(tookEvents),
		tostring(f and f.GetName and f:GetName()), tostring(QL.gameQuestFrameHidden == true),
		tostring(f and f.GetAlpha and f:GetAlpha()), tostring(f and f.GetLeft and f:GetLeft()), QL.questFrameReHidden or 0))
	if not card or not card:IsShown() then QL.Chat(L("The quest card is not open: talk to an NPC offering a quest first.")); return end
	local id = card.questId
	QL.Chat(("card: %s · quest %s · known %s · host %s · %dx%d"):format(tostring(card.mode), tostring(id), tostring(QL.QuestExists(id or 0)),
		tostring(card.host), card:GetWidth() or 0, card:GetHeight() or 0))
	for _, k in ipairs({ "accept", "decline", "showList" }) do
		local b = card[k]
		local fs = b.label
		QL.Chat(("%s: shown %s · text '%s' · width %.0f · font %s"):format(k, tostring(b:IsVisible()), tostring(fs:GetText()),
			fs:GetStringWidth() or -1, tostring((fs:GetFont()))))
		local r, g, bl, a = fs:GetTextColor()
		QL.Chat(("  colour %.2f %.2f %.2f alpha %s · effective alpha %s · button %dx%d · font size %s · strata %s level %s"):format(
			r or -1, g or -1, bl or -1, tostring(a), tostring(fs.GetEffectiveAlpha and fs:GetEffectiveAlpha()),
			b:GetWidth() or 0, b:GetHeight() or 0, tostring(select(2, fs:GetFont())), tostring(b:GetFrameStrata()), tostring(b:GetFrameLevel())))
	end
	QL.Chat(("font setting %s · card scale %s"):format(tostring(QL.DB().fontFace), tostring(card:GetScale())))
	if id then
		local tasks = QL.QuestTasks(id)
		QL.Chat(("tasks from the database: %d"):format(#tasks))
		for i, t in ipairs(tasks) do
			if i > 6 then break end
			QL.Chat(("  %s %s: %s"):format(t.kind, tostring(t.id), tostring(t.name or t.text)))
		end
	end
	for name, sec in pairs(card.sections) do
		QL.Chat(("section %s: shown %s · height %.0f · text %d chars"):format(name, tostring(sec:IsShown()),
			sec:GetHeight() or 0, #(sec.body:GetText() or "")))
	end
end

-- Showing ------------------------------------------------------------------------------------------

local function ensure()
	if card then return true end
	local ok, err = pcall(build)
	if not ok then QL.Debug("quest card: " .. tostring(err)); card = nil; return false end
	return true
end

-- The header's tag: what the page is (+ the chain), sized to its text.
local function setKicker(text, color)
	card.kicker:SetText(text)
	card.kicker:SetTextColor(color[1], color[2], color[3], 1)
	local w = card.kicker.GetStringWidth and card.kicker:GetStringWidth()
	card.kickerTag:SetWidth(((type(w) == "number" and w > 0) and w or #tostring(text) * 6) + 24)
end

-- What some XP gives of your level: "+4% of a level" below a level, the level gain above it
-- ("+0.0 levels" read as nothing for small quests).
local function levelShare(xp)
	local need = UnitXPMax and tonumber(call(UnitXPMax, "player")) or nil
	if not need or need <= 0 then return "" end
	local share = xp / need
	if share >= 1 and QL.GainText and QL.LevelGain then return QL.GainText(QL.LevelGain(xp)) end
	return L("+%d%% of a level"):format(math.max(1, math.floor(share * 100 + 0.5)))
end

-- The hero's tags: { {text, colour}, ... } in a row under the title (wrapping to a second row).
local function setTags(list)
	local x, row = 0, 0
	local room = W - 2 * (PAD - 4) - (14 + PIC + 14) - 14
	card.tagRows = 0
	for i, t in ipairs(card.tags) do
		local e = list[i]
		if e then
			t:SetText(e[1], e[2])
			local w = t:GetWidth() or 60
			if x > 0 and x + w > room then x, row = 0, row + 1 end
			t.tx, t.ty = x, row
			x = x + w + 6
			t:Show()
			card.tagRows = row + 1
		else
			t:Hide()
		end
	end
end

-- The hero's height follows its texts (a long title, the giver's line, the tags).
local function layoutHero()
	local function h(fs) local v = (fs:GetText() or "") ~= "" and fs.GetStringHeight and fs:GetStringHeight(); return type(v) == "number" and v or 0 end
	local y = 14 + math.max(18, h(card.title)) + 5 + h(card.npc)
	local listMode = card.mode == "list"
	card.meta:SetShown(listMode)
	card.xp:SetShown(listMode)
	if listMode then
		y = y + 6 + h(card.meta) + 6 + h(card.xp)
	else
		for _, t in ipairs(card.tags) do
			if t:IsShown() then
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", card.hero, "TOPLEFT", 14 + PIC + 14 + t.tx, -(y + 10 + t.ty * 26))
			end
		end
		y = y + ((card.tagRows or 0) > 0 and (10 + card.tagRows * 26) or 0)
	end
	card.heroH = math.max(HERO_MIN, math.ceil(y + 14))
	card.hero:SetHeight(card.heroH)
end

-- Enter and 1-9 (the card's keys) are taken only out of combat; in combat every key goes on to the game.
local function armKeys()
	if not card.EnableKeyboard then return end
	local fight = InCombatLockdown and InCombatLockdown()
	pcall(card.EnableKeyboard, card, not fight)
	if not fight and card.SetPropagateKeyboardInput then pcall(card.SetPropagateKeyboardInput, card, true) end
end

local function finishShow(contentH)
	card.scroll.child:SetWidth(W)
	card.scroll:SetContentHeight(contentH)
	if card.scroll.SetVerticalScroll and card.shownFor ~= tostring(card.mode) .. ":" .. tostring(card.questId) then
		pcall(card.scroll.SetVerticalScroll, card.scroll, 0) -- a new page starts at the top
	end
	card.shownFor = tostring(card.mode) .. ":" .. tostring(card.questId)
	card:SetHeight(math.min(MAX_H, (card.bodyTop or (HEAD_ROW + HERO_MIN + 14)) + contentH + FOOT_H + 8))
	if QL.DB().hideGameQuestFrame then hideGameFrame() else restoreGameFrame() end
	placeCard()
	card.closing = false
	card:Show()
	armKeys()
	pcall(guardAutoplay)
	pcall(QL.UpdateCardSpeaker)
end

-- A quest page: detail (offer), progress (brought back) or complete (rewards).
function QL.ShowQuestCardMode(mode, id)
	if not ensure() then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local known = QL.QuestExists(id)
	if card.questId ~= id or card.mode ~= mode or not card:IsShown() then
		card.voiceAsked = nil
		card.choice = nil
		if card.questId ~= id then card.tab = nil end -- a new quest opens on its Quest tab
	end
	if card.host == "gossip" and card.mode == "list" then restoreGameFrame() end
	card.host = "quest"
	card.mode = mode
	card.questId = id
	card.answered = false
	for _, r in ipairs(card.rows) do r:Hide() end

	-- hero
	local summary = known and QL.ChainSummary(id, ctx)
	setKicker(L(MODES[mode].kicker) .. (summary and ("  " .. hex(C.accent2) .. "·  " .. L("CHAIN %d/%d"):format(summary.index, summary.total) .. "|r") or ""),
		mode == "complete" and T.STATUS.done or C.accent)
	local title = known and QL.QuestTitle(id) or (call(GetTitleText) or "?")
	card.title:SetText(title)
	card.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1) -- white: the difficulty is on its tag
	-- who we are talking to: the game's name for the NPC (or the object), else the database's
	-- giver (offer) or the one it is handed in to
	local npc = UnitName and call(UnitName, "npc")
	local p = known and (mode == "detail" and QL.QuestStarter and QL.QuestStarter(id) or (QL.QuestFinisher and QL.QuestFinisher(id))) or nil
	local who = npc or (type(p) == "table" and p.name) or nil
	local whoLine = {}
	if who then
		local what = (type(p) == "table" and p.kind == "object") and (" " .. hex(C.muted) .. "(" .. L("an object") .. ")|r") or ""
		whoLine[1] = hex(C.muted) .. L(mode == "detail" and "From" or "Hand in to:") .. " |r" .. hex(C.text) .. who .. "|r" .. what
	end
	local zoneName = type(p) == "table" and (p.kind == "npc" or p.kind == "object") and QL.QuestPlace and QL.QuestPlace(p.kind, p.id)
	if zoneName then whoLine[#whoLine + 1] = zoneName end
	local dungeon = known and QL.DungeonMarkup(id, true)
	if dungeon then whoLine[#whoLine + 1] = dungeon end
	card.npc:SetText(table.concat(whoLine, "  ·  "))
	-- tags: level (in its difficulty colour), XP and what it gives of your level, the distance
	-- the game's own number first (it knows the reduction for your level), else the database's
	local xp = tonumber(call(rawget(_G, "GetRewardXP")))
	if not xp or xp <= 0 then xp = known and QL.QuestXPAt(id, ctx.level) or nil end
	if xp and xp <= 0 then xp = nil end
	card.xp:SetText(xp and (QL.XPText(xp) .. "  " .. levelShare(xp)) or "")
	local tags = {}
	local level = known and QL.QuestLevel(id)
	if level then
		local key, dc = QL.QuestDifficulty(level, ctx.level)
		local word = dc and dc[4] and L(dc[4]) or nil
		tags[#tags + 1] = { L("Lv %d"):format(level) .. (word and ("  ·  " .. word) or ""), dc and { dc[1], dc[2], dc[3] } or C.muted }
	end
	if xp then tags[#tags + 1] = { QL.XPText(xp) .. "  ·  " .. levelShare(xp), C.accent } end
	local away = mode == "detail" and known and workDistance(id)
	if away then tags[#tags + 1] = { away, C.muted } end
	setTags(tags)
	-- the same words as one line (hidden on a quest page; /ql kart and the tests read it)
	local words = {}
	for _, e in ipairs(tags) do words[#words + 1] = e[1] end
	card.meta:SetText(table.concat(words, "  ·  "))
	setModel()
	layoutHero()

	-- tabs: a quest on offer with a story gets "Quest | Story"
	local story = mode == "detail" and ((known and QL.QuestDescription(id)) or call(GetQuestText)) or nil
	if story == "" then story = nil end
	local has = { quest = true, story = story ~= nil, chain = summary and true or false }
	if not has[card.tab or "quest"] then card.tab = "quest" end
	local tab = card.tab or "quest"
	local showTabs = has.story or has.chain
	local slot = 0
	for _, b in ipairs(card.tabs) do
		local on = showTabs and has[b.key]
		b:SetShown(on)
		if b.key == "chain" then
			b:SetLabel(summary and (L("Chain") .. "  " .. ("%d/%d"):format(summary.index, summary.total)) or L("Chain"))
		else
			b:SetLabel(L(b.key == "quest" and "Quest" or "Story"))
		end
		b:SetActive(b.key == tab)
		b:ClearAllPoints()
		if on then
			b:SetPoint("TOPLEFT", card.hero, "BOTTOMLEFT", 4 + slot * 112, -12)
			slot = slot + 1
		end
	end
	local bodyTop = card.heroH + HEAD_ROW + (showTabs and 54 or 14)
	card.scroll:ClearAllPoints()
	card.scroll:SetPoint("TOPLEFT", 0, -bodyTop)
	card.scroll:SetPoint("BOTTOMRIGHT", 0, FOOT_H + 4)
	card.bodyTop = bodyTop

	-- sections, stacked, each on its rounded card
	local y = 0
	local width = W - 2 * (PAD - 4)
	local s = card.sections
	for _, sec in pairs(s) do sec:Hide() end
	card.routeBtn:Hide()
	card.taskShown, card.chainShown = nil, nil
	card.chainMore.text:SetText(L("Chain") .. " ›")
	local function place(sec, text, extra)
		if not text or text == "" then sec:Hide(); return end
		sec:ClearAllPoints()
		sec:SetPoint("TOPLEFT", PAD - 4, -y)
		sec:SetWidth(width)
		sec.body:SetWidth(width - 2 * PAD)
		if text ~= true then sec.body:SetText(text) end
		local bodyH = (sec.body:GetText() or "") ~= "" and (sec.body:GetStringHeight() or 12) or 0
		local h = 34 + (extra or 0) + bodyH + 14
		sec:SetHeight(h)
		sec:Show()
		y = y + h + 10
	end
	local function items(head)
		s.rewards.head:SetText(L(head))
		local any, extra = itemTiles(s.rewards, mode)
		if any then place(s.rewards, true, extra) end
	end
	-- the task rows in the tasks section (its body text stays empty)
	local function tasks(head)
		s.tasks.head:SetText(L(head))
		s.tasks.body:SetText("")
		local list = QL.CardTaskList(id, mode, ctx)
		if #list == 0 then return end
		place(s.tasks, true, drawTaskRows(list))
	end
	local function talk(text)
		s.talk.head:SetText(npc and L("%s SAYS"):format(npc:upper()) or L("THE NPC SAYS"))
		place(s.talk, text)
	end

	if tab == "chain" and summary then
		place(s.chain, true, QL.DrawCardChain(id, ctx, summary) + 6)
		card.chainMore:Hide()
		s.chainList.body:SetText("")
		place(s.chainList, true, (drawChainRows(id, ctx)))
	elseif mode == "detail" and tab == "story" then
		s.story.head:SetText(L("STORY"))
		s.story.body:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		place(s.story, story)
	elseif mode == "detail" then
		-- notes: only what matters (a danger in red, good news in green); "not in your route" with a
		-- button to add it
		local warns, danger, offerRoute = {}, false, false
		for _, w in ipairs(QL.OfferWarnings(id, ctx)) do
			if w.danger then danger = true end
			if w.route and not w.good and not (QL.PendingRouteChain and QL.PendingRouteChain(id)) and QL.AddRouteQuest and known then offerRoute = true end
			warns[#warns + 1] = (w.danger and hex(C.danger) or w.good and "|cff4ade80" or hex(C.muted)) .. w.text .. "|r"
		end
		s.warn.head:SetText(L(danger and "WARNING" or "NOTE"))
		local hc = danger and C.danger or C.muted
		s.warn.head:SetTextColor(hc[1], hc[2], hc[3], 1)
		place(s.warn, table.concat(warns, "\n"))
		if offerRoute and s.warn:IsShown() then
			card.routeBtn:SetLabel(L("Add to route"))
			card.routeBtn:Show()
		end
		place(s.objective, (known and QL.UseTurkish() and QL.QuestObjectives(id)) or call(GetObjectiveText) or (known and QL.QuestObjectives(id)))
		tasks("WHAT TO DO")
		items("REWARDS")
		if summary then place(s.chain, true, QL.DrawCardChain(id, ctx, summary) + 6); card.chainMore:Show() end
	elseif mode == "progress" then
		if summary then place(s.chain, true, QL.DrawCardChain(id, ctx, summary) + 6); card.chainMore:Show() end
		tasks("OBJECTIVES")
		items("TO HAND IN")
		-- WoWTR's Turkish first (the game's window shows it; the client's function gives English)
		talk((known and QL.QuestText(id, "Progress")) or call(rawget(_G, "GetProgressText")))
	else
		items("REWARDS")
		talk((known and QL.QuestText(id, "Completion")) or call(rawget(_G, "GetRewardText")))
		if summary then place(s.chain, true, QL.DrawCardChain(id, ctx, summary) + 6); card.chainMore:Show() end
	end

	QL.RefreshCardFooter()
	finishShow(y)
	-- reading aloud by itself only when asked to (and only if WoWTR_Voices did not already)
	if QL.DB().voiceAutoplay and not card.voiceAsked and C_Timer and C_Timer.After then
		card.voiceAsked = id
		C_Timer.After(1.2, function()
			if card:IsShown() and card.questId == id and card.mode == mode and QL.CardVoiceState(id) == "ready" then QL.ToggleCardVoice(id) end
		end)
	end
end

function QL.ShowQuestCard(id) return QL.ShowQuestCardMode("detail", id) end

-- The NPC's quest list. false when it has no quests (then the game's window is left alone).
function QL.ShowNpcQuestList(host)
	local entries = QL.NpcQuestEntries(host)
	if #entries.available + #entries.active == 0 then return false end
	-- one quest to take and nothing else to choose from: no list, straight to the quest
	if #entries.available == 1 and #entries.active == 0 and #entries.options == 0 and entries.available[1].pick then
		entries.available[1].pick()
		return true
	end
	if not ensure() then return false end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	if card.host ~= host then restoreGameFrame() end
	card.host = host
	card.mode = "list"
	card.questId = nil
	card.answered = false
	for _, sec in pairs(card.sections) do sec:Hide() end
	local npc = UnitName and call(UnitName, "npc")
	setKicker(L("QUESTS"), C.accent)
	card.npc:SetText("")
	for _, b in ipairs(card.tabs) do b:Hide() end
	card.routeBtn:Hide()
	setTags({})
	card.title:SetText(npc or L("Quests"))
	card.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
	local meta = {}
	if #entries.available > 0 then meta[#meta + 1] = L("%d to take"):format(#entries.available) end
	if #entries.active > 0 then meta[#meta + 1] = L("%d in progress"):format(#entries.active) end
	card.meta:SetText(table.concat(meta, "  ·  "))
	local total = 0
	for _, e in ipairs(entries.available) do
		local xp = e.id and QL.QuestExists(e.id) and QL.QuestXPAt(e.id, ctx.level)
		if xp then total = total + xp end
	end
	card.xp:SetText(total > 0 and (L("Together: ") .. QL.XPText(total)) or "")
	setModel()
	layoutHero()
	card.bodyTop = card.heroH + HEAD_ROW + 14
	card.scroll:ClearAllPoints()
	card.scroll:SetPoint("TOPLEFT", 0, -card.bodyTop)
	card.scroll:SetPoint("BOTTOMRIGHT", 0, FOOT_H + 4)
	local h = drawList(entries, ctx)
	QL.RefreshCardFooter()
	finishShow(h)
	return true
end

function QL.HideQuestCard()
	if not card then return end
	card.closing = true
	card:Hide()
	card.closing = false
	card.questId = nil
	card.mode = nil
	restoreGameFrame()
end

-- Events ---------------------------------------------------------------------------------------------

-- the game shows and lays out its own window on the same event, perhaps after us: once more on
-- the next frame (measured again now that the card is laid out)
local function again(check, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function() if card and card:IsShown() and check() then pcall(fn) end end)
	end
end

local function questPage(mode)
	return function(event, ...)
		if QL.DB().questCard == false then return end
		local id = call(GetQuestID)
		if type(id) ~= "number" or id <= 0 then QL.ForwardQuestEvent(event, ...); return end
		local ok, err = pcall(QL.ShowQuestCardMode, mode, id)
		if not ok then QL.Debug("quest card: " .. tostring(err)); restoreGameFrame(); QL.ForwardQuestEvent(event, ...); return end
		again(function() return card.questId == id and card.mode == mode end, function() QL.ShowQuestCardMode(mode, id) end)
	end
end
QL.Event("QUEST_DETAIL", questPage("detail"))
QL.Event("QUEST_PROGRESS", questPage("progress"))
QL.Event("QUEST_COMPLETE", questPage("complete"))

local function listPage(host)
	return function(event, ...)
		if QL.DB().questCard == false then return end
		local ok, shown = pcall(QL.ShowNpcQuestList, host)
		-- the quest window's greeting goes on to the game's window when the card does not show it
		if not ok then
			QL.Debug("quest card: " .. tostring(shown)); restoreGameFrame()
			if host == "quest" then QL.ForwardQuestEvent(event, ...) end
			return
		end
		if not shown then
			if card and card.mode == "list" then QL.HideQuestCard() end
			if host == "quest" then QL.ForwardQuestEvent(event, ...) end
			return
		end
		again(function() return card.mode == "list" and card.host == host end, function() QL.ShowNpcQuestList(host) end)
	end
end
QL.Event("GOSSIP_SHOW", listPage("gossip"))
QL.Event("QUEST_GREETING", listPage("quest"))

-- the conversation ended: the quest window's pages end with QUEST_FINISHED, the gossip list with
-- GOSSIP_CLOSED (which also comes when a quest is picked from it: the quest page stays)
QL.Event("QUEST_FINISHED", function()
	if card and card:IsShown() and card.host == "gossip" and card.mode == "list" then return end
	pcall(QL.HideQuestCard)
end)
QL.Event("GOSSIP_CLOSED", function()
	if card and card:IsShown() and card.host == "gossip" and card.mode == "list" then pcall(QL.HideQuestCard) end
end)

-- On a quest you accept (setting acceptShow): a card about it (Nearby.lua), the main window, or nothing
QL.Event("QUEST_ACCEPTED", function(_, a, b)
	local id = type(b) == "number" and b or a
	if type(id) ~= "number" or id <= 0 then return end
	local mode = QL.DB().acceptShow or "card"
	if mode == "window" then
		pcall(QL.Open, id)
	elseif mode == "card" and QL.ShowAcceptedCard then
		-- a moment later, so the quest log knows the quest
		local function go() pcall(QL.ShowAcceptedCard, id) end
		if C_Timer and C_Timer.After then C_Timer.After(0.3, go) else go() end
	end
end)

function QL.ApplyCardScale()
	if not card then return end
	local pct = tonumber(QL.DB().cardScale) or 100
	card:SetScale(math.max(0.6, math.min(1.6, pct / 100)))
end

QL.On("SETTING_CHANGED", function(key)
	if key == "cardScale" then pcall(QL.ApplyCardScale) end
	if key == "fontFace" and card and card:IsShown() and card.questId and card.mode ~= "list" then
		pcall(QL.ShowQuestCardMode, card.mode, card.questId)
	end
	-- the language changed while the card is open: drawn again in it, now
	if key == "lang" and card and card:IsShown() then
		if card.mode == "list" and card.host then pcall(QL.ShowNpcQuestList, card.host)
		elseif card.questId and card.mode then pcall(QL.ShowQuestCardMode, card.mode, card.questId) end
	end
	if key == "questCard" and QL.DB().questCard == false then pcall(QL.HideQuestCard) end
	if key == "questCard" or key == "hideGameQuestFrame" then pcall(QL.ApplyQuestFrameEvents) end
	if key == "hideGameQuestFrame" and card and card:IsShown() then
		if QL.DB().hideGameQuestFrame then hideGameFrame() else restoreGameFrame() end
		placeCard()
	end
end)
