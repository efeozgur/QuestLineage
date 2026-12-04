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
local W, HERO_H, MAX_H = 360, 144, 640
local FOOT_H, FOOT_SHORT = 96, 56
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

local function section(parent, title)
	local T, C = QL.Theme, QL.Theme.C
	local s = CreateFrame("Frame", nil, parent)
	s.head = T.Text(s, 10, C.accent, nil, true)
	s.head:SetPoint("TOPLEFT", 0, 0)
	s.head:SetText(title)
	s.body = T.Text(s, 12, C.text)
	s.body:SetPoint("TOPLEFT", 0, -16)
	s.body:SetPoint("RIGHT", s, "RIGHT", 0, 0)
	s.body:SetJustifyH("LEFT")
	s.body:SetJustifyV("TOP")
	if s.body.SetWordWrap then s.body:SetWordWrap(true) end
	return s
end

local function paintChoices()
	local C = QL.Theme.C
	for _, t in ipairs(card.tiles) do
		if t:IsShown() then
			local q = QUALITY[t.quality or 1] or QUALITY[1]
			if t.kind == "choice" and card.mode == "complete" and card.choice == t.index then
				QL.Theme.Border(t, C.accent, 2)
				t.glow:Show()
			else
				QL.Theme.Border(t, { q[1], q[2], q[3], 0.9 }, 1)
				t.glow:Hide()
			end
		end
	end
end

local function rewardTile(i)
	local T, C = QL.Theme, QL.Theme.C
	local t = card.tiles[i]
	if t then return t end
	t = CreateFrame("Button", nil, card.rewards)
	t:SetSize(36, 36)
	t.glow = t:CreateTexture(nil, "BACKGROUND")
	t.glow:SetTexture(MEDIA .. "arrow_glow")
	t.glow:SetPoint("CENTER")
	t.glow:SetSize(64, 64)
	t.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.5)
	t.glow:Hide()
	t.icon = t:CreateTexture(nil, "ARTWORK")
	t.icon:SetPoint("TOPLEFT", 2, -2); t.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	t.count = T.Text(t, 11, C.text, "OVERLAY", true)
	t.count:SetPoint("BOTTOMRIGHT", -2, 2)
	t:SetScript("OnClick", function(self)
		-- on the reward screen a click picks one of the choices
		if self.kind == "choice" and card.mode == "complete" then
			card.choice = self.index
			paintChoices()
			QL.RefreshCardFooter()
		end
	end)
	t:SetScript("OnEnter", function(self)
		if GameTooltip and GameTooltip.SetQuestItem then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			pcall(GameTooltip.SetQuestItem, GameTooltip, self.kind, self.index)
			GameTooltip:Show()
		end
	end)
	t:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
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
	T.Fill(card, C.bg)
	T.Border(card, C.line)
	T.Glow(card, C.accent)

	-- hero
	local hero = CreateFrame("Frame", nil, card)
	hero:SetPoint("TOPLEFT"); hero:SetPoint("TOPRIGHT")
	hero:SetHeight(HERO_H)
	local bg = hero:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture(T.WHITE)
	bg:SetAllPoints()
	T.Gradient(bg, "VERTICAL", C.sidebar, C.heroTop)
	local ok, model = pcall(CreateFrame, "PlayerModel", nil, hero)
	if ok and model then
		model:SetPoint("TOPRIGHT", -6, -6)
		model:SetSize(120, HERO_H - 6)
		card.model = model
	end
	card.mark = hero:CreateTexture(nil, "ARTWORK")
	card.mark:SetTexture(MEDIA .. "quest_mark")
	card.mark:SetSize(54, 54)
	card.mark:SetPoint("CENTER", hero, "RIGHT", -66, 0)
	card.mark:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.85)
	local shade = hero:CreateTexture(nil, "OVERLAY")
	shade:SetTexture(T.WHITE)
	shade:SetPoint("BOTTOMLEFT"); shade:SetPoint("BOTTOMRIGHT")
	shade:SetHeight(1)
	T.Color(shade, C.line)
	card.kicker = T.Text(hero, 10, C.accent, nil, true)
	card.kicker:SetPoint("TOPLEFT", 16, -16)
	card.title = T.Text(hero, 16, C.text, nil, true)
	card.title:SetPoint("TOPLEFT", card.kicker, "BOTTOMLEFT", 0, -6)
	card.title:SetWidth(W - 160)
	card.title:SetJustifyH("LEFT")
	if card.title.SetWordWrap then card.title:SetWordWrap(true) end
	card.npc = T.Text(hero, 11, C.muted)
	card.npc:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
	card.npc:SetWidth(W - 160)
	card.npc:SetJustifyH("LEFT")
	if card.npc.SetWordWrap then card.npc:SetWordWrap(false) end
	card.meta = T.Text(hero, 11, C.muted)
	card.meta:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6)
	card.meta:SetWidth(W - 160)
	card.meta:SetJustifyH("LEFT")
	card.xp = T.Text(hero, 12, C.accent, nil, true)
	card.xp:SetPoint("TOPLEFT", card.meta, "BOTTOMLEFT", 0, -6)
	card.xp:SetWidth(W - 160)
	card.xp:SetJustifyH("LEFT")
	local close = T.CloseButton(card)
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetFrameLevel(hero:GetFrameLevel() + 10)
	card.close = close
	-- the Blizzard theme: the game's frame edge, the kicker (QUEST, PROGRESS, CHAIN n/m...) in the
	-- gold plaque, the game's close button; made before the foot's buttons, so they are red at once
	QL.Theme.SkinWindow(card, { close = close, titleFs = card.kicker, glow = C.accent })

	-- the voice-over speaker
	local sp = CreateFrame("Button", "QuestLineageQuestCardSpeaker", card)
	sp:SetSize(28, 28)
	sp:SetPoint("TOPRIGHT", -36, -4)
	sp:SetFrameLevel(hero:GetFrameLevel() + 10)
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
	local tick, clock = 0, 0
	card:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		tick, clock = tick + elapsed, clock + elapsed
		if tick < 0.05 then return end
		tick = 0
		pcall(QL.UpdateCardSpeaker, clock)
	end)

	-- body (scrolls when long)
	local sf = T.Scroll(card)
	sf:SetPoint("TOPLEFT", 0, -HERO_H - 12)
	sf:SetPoint("BOTTOMRIGHT", 0, FOOT_H)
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
	}
	card.sections.warn.head:SetTextColor(C.danger[1], C.danger[2], C.danger[3], 1)
	card.sections.tasks.body:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	card.sections.story.body:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	card.sections.talk.body:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
	card.rewards = CreateFrame("Frame", nil, card.sections.rewards)
	local box = CreateFrame("Frame", nil, card.sections.chain)
	box:SetPoint("TOPLEFT", card.sections.chain.head, "BOTTOMLEFT", 0, -6)
	box:SetWidth(W - 32)
	box.bg = T.Fill(box, { C.accent2[1], C.accent2[2], C.accent2[3], 0.08 })
	T.Border(box, { C.accent2[1], C.accent2[2], C.accent2[3], 0.45 })
	box.edge = box:CreateTexture(nil, "ARTWORK")
	box.edge:SetTexture(T.WHITE)
	box.edge:SetPoint("TOPLEFT"); box.edge:SetPoint("BOTTOMLEFT")
	box.edge:SetWidth(3)
	T.Gradient(box.edge, "VERTICAL", C.accent2, C.accent)
	box.dots, box.links = {}, {}
	box.line1 = T.Text(box, 12, C.text, nil, true)
	box.line1:SetPoint("TOPLEFT", 14, -48)
	box.line1:SetPoint("RIGHT", box, "RIGHT", -12, 0)
	box.line2 = T.Text(box, 11, C.muted)
	box.line2:SetPoint("TOPLEFT", box.line1, "BOTTOMLEFT", 0, -5)
	box.line2:SetPoint("RIGHT", box, "RIGHT", -12, 0)
	if box.line2.SetWordWrap then box.line2:SetWordWrap(true) end
	card.chainBox = box
	card.sections.chain.head:SetTextColor(C.accent2[1], C.accent2[2], C.accent2[3], 1)
	card.tiles = {}
	card.rows = {}
	-- the story folds: its header toggles it
	local fold = CreateFrame("Button", nil, card.sections.story)
	fold:SetPoint("TOPLEFT", card.sections.story.head, "TOPLEFT", 0, 2)
	fold:SetSize(W - 32, 16)
	fold:SetScript("OnClick", function()
		QL.Set("questCardStory", not QL.DB().questCardStory)
		if card.questId then QL.ShowQuestCardMode(card.mode, card.questId) end
	end)

	-- footer
	local foot = CreateFrame("Frame", nil, card)
	foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
	foot:SetHeight(FOOT_H)
	T.Fill(foot, C.header)
	local line = foot:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
	line:SetHeight(1)
	T.Color(line, C.line)
	card.foot = foot
	card.accept = T.Button(foot, 140, 32)
	card.accept:SetPoint("BOTTOMRIGHT", -14, 12)
	card.accept:SetScript("OnClick", function() QL.CardPrimary() end)
	card.decline = T.Button(foot, 96, 32)
	card.decline:SetPoint("BOTTOMRIGHT", -162, 12)
	card.decline:SetScript("OnClick", function() QL.CardSecondary() end)
	-- the main window on this quest: its place in the quest list and its chain tree
	card.showList = T.Button(foot, W - 28, 30)
	card.showList:SetPoint("TOPLEFT", 14, -10)
	card.showList:SetScript("OnClick", function() if card.questId then QL.Open(card.questId) end end)
	card.chainButton = card.showList -- older name
	-- the world map on the quest's work, the way mark on it (a quest on offer only)
	card.mapBtn = T.Button(foot, 110, 30)
	card.mapBtn:SetPoint("TOPRIGHT", -14, -10)
	card.mapBtn:SetScript("OnClick", function() if card.questId then QL.ShowQuestOnMap(card.questId) end end)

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
function QL.CardPrimary()
	local mode = card.mode
	if mode == "detail" then
		card.answered = true
		if QL.Trace then QL.Trace("quest card AcceptQuest") end
		call(rawget(_G, "AcceptQuest"))
		QL.HideQuestCard()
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
	local T, C = QL.Theme, QL.Theme.C
	local mode = card.mode
	local quest = mode ~= "list"
	card.showList:SetShown(quest)
	card.accept:SetShown(quest)
	-- a quest on offer also gets "Show on map", beside the list button (which then gives it room)
	local onOffer = mode == "detail"
	card.mapBtn:SetShown(onOffer)
	card.showList:SetWidth(onOffer and (W - 28 - 118) or (W - 28))
	card.foot:SetHeight(quest and FOOT_H or FOOT_SHORT)
	card.scroll:ClearAllPoints()
	card.scroll:SetPoint("TOPLEFT", 0, -HERO_H - 12)
	card.scroll:SetPoint("BOTTOMRIGHT", 0, quest and FOOT_H or FOOT_SHORT)
	local primary = mode == "detail" and L("Accept") or (mode == "progress" and L("Continue") or L("Complete quest"))
	local ready = true
	if mode == "progress" then ready = completable() end
	if mode == "complete" then ready = choiceCount() <= 1 or card.choice ~= nil end
	card.accept:SetLabel(primary)
	card.accept:SetActive(ready)
	card.accept.ready = ready
	card.decline:SetLabel(mode == "detail" and L("Decline") or L("Close"))
	card.showList:SetLabel(L("Show the quest in the quest list"))
	card.mapBtn:SetLabel(L("Show on map"))
	for _, b in ipairs({ card.accept, card.decline, card.showList, card.mapBtn }) do
		T.SetFont(b.label, 12, true)
		b.label:SetTextColor(unpack(b == card.accept and (ready and C.text or C.dim) or C.muted))
		b.label:Show()
	end
	-- the main button stands out: a solid accent fill with dark text when it can be pressed
	if ready then
		T.Color(card.accept.bg, C.accent)
		card.accept.label:SetTextColor(0.04, 0.06, 0.08, 1)
	end
	-- the Blizzard theme: red game buttons, whose ground the dark text above was made for is hidden:
	-- the main one in white (dim while it cannot be pressed), the others in the game's gold
	if card.accept.qlSkin then
		local g = T.SKIN_GOLD
		local a = ready and { 1, 1, 1, 1 } or C.dim
		card.accept.label:SetTextColor(a[1], a[2], a[3], 1)
		card.decline.label:SetTextColor(g[1], g[2], g[3], 1)
		card.showList.label:SetTextColor(g[1], g[2], g[3], 1)
		card.mapBtn.label:SetTextColor(g[1], g[2], g[3], 1)
	end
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
	return GetCoinTextureString and GetCoinTextureString(v) or (("%dg %ds %dc"):format(v / 10000, (v / 100) % 100, v % 100))
end

-- The item tiles of the page: rewards and choices, or (progress) what to hand in.
local function itemTiles(sec, mode)
	local T, C = QL.Theme, QL.Theme.C
	local n = 0
	local function add(kind, count)
		for i = 1, count do
			local name, tex, num, quality = call(GetQuestItemInfo, kind, i)
			if name or tex then
				n = n + 1
				local t = rewardTile(n)
				t.kind, t.index, t.quality = kind, i, quality
				t.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
				t.count:SetText((num and num > 1) and num or "")
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", ((n - 1) % 7) * 42, -math.floor((n - 1) / 7) * 42)
				t:Show()
			end
		end
	end
	local lines = {}
	local choices, firstChoice = 0, 0
	if mode == "progress" then
		add("required", tonumber(call(rawget(_G, "GetNumQuestItems"))) or 0)
		local need = tonumber(call(rawget(_G, "GetQuestMoneyToGet"))) or 0
		if need > 0 then lines[#lines + 1] = L("Money: ") .. money(need) end
	else
		add("reward", tonumber(call(GetNumQuestRewards)) or 0)
		choices = choiceCount()
		firstChoice = n + 1
		add("choice", choices)
		local m = tonumber(call(GetRewardMoney)) or 0
		if m > 0 then lines[#lines + 1] = money(m) end
		if choices > 1 then
			if mode == "complete" then
				lines[#lines + 1] = hex(C.accent) .. L("Click the reward you want (%d to choose from)"):format(choices) .. "|r"
			else
				lines[#lines + 1] = hex(C.muted) .. L("Choose one of %d when you hand it in (from tile %d)"):format(choices, firstChoice) .. "|r"
			end
		end
	end
	for i = n + 1, #card.tiles do card.tiles[i]:Hide() end
	paintChoices()
	local rows = math.ceil(n / 7)
	card.rewards:ClearAllPoints()
	card.rewards:SetPoint("TOPLEFT", sec.head, "BOTTOMLEFT", 0, -6)
	card.rewards:SetSize(W - 32, rows * 42)
	sec.body:ClearAllPoints()
	sec.body:SetPoint("TOPLEFT", card.rewards, "BOTTOMLEFT", 0, rows > 0 and -4 or 0)
	sec.body:SetPoint("RIGHT", sec, "RIGHT", 0, 0)
	sec.body:SetText(table.concat(lines, "\n"))
	return n > 0 or #lines > 0, rows * 42 + (rows > 0 and 4 or 0)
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
	local inner = W - 32 - 40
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
		if n == 1 then x = (W - 32) / 2 end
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
	box.line2:SetWidth(W - 32 - 26)
	box.line2:SetText(table.concat(more, "  ·  "))
	local h = 48 + (box.line1:GetStringHeight() or 14) + 5 + ((#more > 0) and (box.line2:GetStringHeight() or 13) or 0) + 12
	box:SetHeight(h)
	box:Show()
	return h
end

-- What to do --------------------------------------------------------------------------------------

-- The "what to do" lines: the database's tasks, else the client's objectives for the quest.
function QL.CardTasks(id, known)
	local C = QL.Theme.C
	local out = {}
	if known then
		for _, t in ipairs(QL.QuestTasks(id)) do
			if t.kind ~= "rep" then
				local verb = t.kind == "npc" and L("Kill: ") or (t.kind == "item" and L("Collect: ") or L("Use: "))
				local name = t.name or t.text
				if name then out[#out + 1] = hex(C.accent) .. "•|r  " .. verb .. hex(C.text) .. name .. "|r" end
			end
		end
	end
	if #out == 0 and C_QuestLog and C_QuestLog.GetQuestObjectives then
		local list = call(C_QuestLog.GetQuestObjectives, id)
		if type(list) == "table" then
			for _, o in ipairs(list) do
				if type(o) == "table" and type(o.text) == "string" and o.text ~= "" then
					out[#out + 1] = hex(C.accent) .. "•|r  " .. hex(C.text) .. o.text .. "|r"
				end
			end
		end
	end
	return table.concat(out, "\n")
end

-- A logged quest's objectives with their counters (the progress page).
local function liveTasks(id, ctx)
	local C, done = QL.Theme.C, QL.Theme.STATUS.done
	local out = {}
	local rows = QL.ObjectiveRows and QL.ObjectiveRows(id, ctx) or {}
	for _, o in ipairs(rows) do
		local count = (o.need and o.need > 0) and ("  " .. ("%d/%d"):format(o.have or 0, o.need)) or ""
		if o.done then
			out[#out + 1] = hex(done) .. "✓  " .. (o.text or "") .. count .. "|r"
		else
			out[#out + 1] = hex(C.accent) .. "•|r  " .. hex(C.text) .. (o.text or "") .. "|r" .. hex(C.accent) .. count .. "|r"
		end
	end
	return table.concat(out, "\n")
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

local function finishShow(contentH)
	card.scroll.child:SetWidth(W)
	card.scroll:SetContentHeight(contentH)
	local foot = card.mode == "list" and FOOT_SHORT or FOOT_H
	card:SetHeight(math.min(MAX_H, HERO_H + 12 + contentH + foot))
	if QL.DB().hideGameQuestFrame then hideGameFrame() else restoreGameFrame() end
	placeCard()
	card.closing = false
	card:Show()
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
	end
	if card.host == "gossip" and card.mode == "list" then restoreGameFrame() end
	card.host = "quest"
	card.mode = mode
	card.questId = id
	card.answered = false
	for _, r in ipairs(card.rows) do r:Hide() end

	-- hero
	local summary = known and QL.ChainSummary(id, ctx)
	card.kicker:SetText(L(MODES[mode].kicker) .. (summary and ("  " .. hex(C.accent2) .. "·  " .. L("CHAIN %d/%d"):format(summary.index, summary.total) .. "|r") or ""))
	local kc = mode == "complete" and T.STATUS.done or C.accent
	card.kicker:SetTextColor(kc[1], kc[2], kc[3], 1)
	T.RefreshWindowSkin(card)
	local title = known and QL.QuestTitle(id) or (call(GetTitleText) or "?")
	card.title:SetText(title)
	card.title:SetTextColor(unpack(known and (QL.TitleColor(id, ctx) or C.text) or C.text))
	local meta = {}
	if known then
		meta[#meta + 1] = QL.LevelMarkup(id, ctx)
		local dungeon = QL.DungeonMarkup(id, true)
		if dungeon then meta[#meta + 1] = dungeon end
	end
	local npc = UnitName and call(UnitName, "npc")
	-- who we are talking to: the game's name for the NPC, else the database's giver/receiver
	local who = npc
	if not who and known then
		local p = mode == "detail" and QL.QuestStarter and QL.QuestStarter(id) or QL.QuestEnder and QL.QuestEnder(id)
		who = type(p) == "table" and p.name or (type(p) == "string" and p) or nil
	end
	-- its own line under the title (a long name does not fit the meta line)
	card.npc:SetText(who and (hex(C.muted) .. L("From") .. " |r" .. hex(C.text) .. who .. "|r") or "")
	card.meta:ClearAllPoints()
	card.meta:SetPoint("TOPLEFT", who and card.npc or card.title, "BOTTOMLEFT", 0, who and -3 or -6)
	-- a quest on offer: how far its work is from you (straight line)
	local away = mode == "detail" and known and workDistance(id)
	if away then meta[#meta + 1] = hex(C.accent) .. away .. "|r" end
	card.meta:SetText(table.concat(meta, "  ·  "))
	local xp = (mode == "complete" and tonumber(call(rawget(_G, "GetRewardXP")))) or (known and QL.QuestXPAt(id, ctx.level))
	if xp and xp <= 0 then xp = nil end
	card.xp:SetText(xp and (QL.XPText(xp) .. "  " .. hex(C.muted) .. QL.GainText(QL.LevelGain(xp)) .. "|r") or "")
	setModel()

	-- sections, stacked
	local y = 0
	local width = W - 32
	local s = card.sections
	for _, sec in pairs(s) do sec:Hide() end
	local function place(sec, text, extra)
		if not text or text == "" then sec:Hide(); return end
		sec:ClearAllPoints()
		sec:SetPoint("TOPLEFT", 16, -y)
		sec:SetWidth(width)
		if sec ~= s.rewards then sec.body:SetWidth(width) end
		if text ~= true then sec.body:SetText(text) end
		local h = 16 + (extra or 0) + ((sec.body:GetText() or "") ~= "" and (sec.body:GetStringHeight() or 12) or 0)
		sec:SetHeight(h)
		sec:Show()
		y = y + h + 14
	end
	local function items(head)
		s.rewards.head:SetText(L(head))
		local any, extra = itemTiles(s.rewards, mode)
		if any then
			s.rewards.body:SetWidth(width)
			place(s.rewards, true, extra)
		end
	end
	local function talk(text)
		s.talk.head:SetText(npc and L("%s SAYS"):format(npc:upper()) or L("THE NPC SAYS"))
		place(s.talk, text)
	end

	if mode == "detail" then
		local warns = {}
		for _, w in ipairs(QL.OfferWarnings(id, ctx)) do
			warns[#warns + 1] = (w.danger and hex(C.danger) or w.good and "|cff4ade80" or hex(C.text)) .. w.text .. "|r"
		end
		place(s.warn, table.concat(warns, "\n"))
	end
	if summary then place(s.chain, true, QL.DrawCardChain(id, ctx, summary) + 6) end
	if mode == "detail" then
		place(s.objective, (known and QL.UseTurkish() and QL.QuestObjectives(id)) or call(GetObjectiveText) or (known and QL.QuestObjectives(id)))
		s.tasks.head:SetText(L("WHAT TO DO"))
		place(s.tasks, QL.CardTasks(id, known))
		items("REWARDS")
		local story = (known and QL.QuestDescription(id)) or call(GetQuestText)
		if story and story ~= "" then
			local open = QL.DB().questCardStory
			s.story.head:SetText(L("STORY") .. "  " .. hex(C.muted) .. (open and "–" or "+") .. "|r")
			s.story.body:SetText(open and story or "")
			place(s.story, true)
		end
	elseif mode == "progress" then
		s.tasks.head:SetText(L("OBJECTIVES"))
		place(s.tasks, liveTasks(id, ctx))
		items("TO HAND IN")
		-- WoWTR's Turkish first (the game's window shows it; the client's function gives English)
		talk((known and QL.QuestText(id, "Progress")) or call(rawget(_G, "GetProgressText")))
	else
		items("REWARDS")
		talk((known and QL.QuestText(id, "Completion")) or call(rawget(_G, "GetRewardText")))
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
	card.kicker:SetText(L("QUESTS"))
	card.kicker:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
	QL.Theme.RefreshWindowSkin(card)
	card.npc:SetText("")
	card.meta:ClearAllPoints()
	card.meta:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6)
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
