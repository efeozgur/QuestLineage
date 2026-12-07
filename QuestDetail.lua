-- The quest detail card: one quest on a floating card, written to be read (the steps window's quest card
-- has an "Open in window" button that opens it). Mock-up: PoleFoto/onizleme-gorev-detay.png.
--   QL.ShowQuestDetail(id)   open (or switch to) the card of a quest
--   QL.HideQuestDetail()     close it
--   QL.QuestDetailShown()    the quest id shown, or nil
--   window QuestLineageQuestDetail (DIALOG, draggable, Escape closes), test hook QL.questDetail
-- Top to bottom: the giver's face (3D) with the name, level, state and how hard it is for you in a line of
-- words; WHAT TO DO (a sentence, then the objectives on a line with their counters and where they are);
-- WHERE (who gives it, who takes it, the place); STORY; REWARDS (XP and what it adds to your level, items,
-- reputation); YOUR CHAIN (the quest before, this one, the one after). The body scrolls when it is long.
-- Everything is read from the same helpers the detail panel uses (Details.lua); nothing is guessed:
-- what the data does not have is left out or said so.

local ADDON, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local W, HERO_H, FOOT_H, PAD = 460, 132, 56, 22
local TEAL, VIOLET = { 0.239, 0.839, 0.776, 1 }, { 0.545, 0.486, 0.965, 1 }

local frame, shownId
local pools, used

-- a palette entry without its label (slot 4 is a name, never an alpha)
local function rgb(c) return { c[1], c[2], c[3], 1 } end

local function hex(c)
	local function b(v) return math.floor(math.max(0, math.min(1, tonumber(v) or 0)) * 255 + 0.5) end
	return ("|cff%02x%02x%02x"):format(b(c[1]), b(c[2]), b(c[3]))
end

-- one line with no stray spaces, cut at a letter (never inside a UTF-8 one)
local function clip(text, max)
	text = tostring(text or ""):gsub("%s+", " ")
	if #text > max then
		text = text:sub(1, max)
		while #text > 0 and text:byte(#text) >= 128 and text:byte(#text) < 192 do text = text:sub(1, #text - 1) end
		if #text > 0 and text:byte(#text) >= 192 then text = text:sub(1, #text - 1) end
		text = text:gsub("[%s%p]+$", "") .. "…"
	end
	return text
end

-- pooled parts: everything under the body is made once and reused on every draw
local function reset()
	used = { fs = {}, tex = {}, card = {}, btn = {} }
	for _, list in pairs(pools) do
		for _, group in pairs(list) do for _, p in ipairs(group) do p:Hide() end end
	end
end

local function take(kind, key, make)
	local group = pools[kind][key]
	if not group then group = {}; pools[kind][key] = group end
	used[kind][key] = (used[kind][key] or 0) + 1
	local i = used[kind][key]
	local p = group[i]
	if not p then p = make(); group[i] = p end
	p:Show()
	return p
end

local function text(parent, size, color, bold)
	local key = size .. (bold and "b" or "")
	local fs = take("fs", key, function() return QL.Theme.Text(parent, size, rgb(color), nil, bold) end)
	if fs.SetParent then fs:SetParent(parent) end
	fs:ClearAllPoints()
	fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
	fs:SetTextColor(color[1], color[2], color[3], 1)
	return fs
end

local function fit(fs, width, minH)
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	fs:SetWidth(width)
	local h = fs.GetStringHeight and fs:GetStringHeight()
	minH = minH or 14
	if type(h) ~= "number" or h < minH then h = minH end
	return h
end

local function plain(parent, color, layer)
	local t = take("tex", "t", function() return parent:CreateTexture(nil, layer or "ARTWORK") end)
	if t.SetParent then t:SetParent(parent) end
	t:ClearAllPoints()
	t:SetTexture(QL.Theme.WHITE or "Interface\\Buttons\\WHITE8X8")
	t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
	return t
end

local function card(parent, fill, line, radius)
	local c = take("card", "c", function()
		local f = CreateFrame("Frame", nil, parent)
		f.face = QL.Theme.RoundCard(f, fill, line, radius or 8)
		return f
	end)
	if c.SetParent then c:SetParent(parent) end
	c:ClearAllPoints()
	c.face:SetFill(fill); c.face:SetLine(line)
	return c
end

-- what the level difference means, in words
local WORDS = {
	impossible = "Far above your level: very hard, and often too dangerous alone.",
	hard = "Above your level: hard, bring patience or friends.",
	normal = "A fair fight for your level.",
	easy = "Below your level: easy, but still worth the XP.",
	trivial = "Grey: little or no XP at your level.",
}

-- the label of a place a quest is done in: "Dungeon", "Raid", "Battleground"
local function dungeonLabel(d)
	return L(d.kind == "raid" and "Raid" or (d.kind == "battleground" and "Battleground" or "Dungeon"))
end

local function dungeonSentence(d)
	return L(d.kind == "raid" and "This quest is done inside a raid."
		or (d.kind == "battleground" and "This quest is done on a battleground."
		or "This quest is done inside a dungeon."))
end

-- the dungeon page of the main window, on that dungeon's quests
local function openDungeon(area)
	if not area then return end
	if frame then frame:Hide() end
	QL.Set("dungeonTab", "quests")
	if QL.OpenDungeons then QL.OpenDungeons(area) end
end

local function nameOf(person)
	return person and tostring(person.name or "?") or nil
end

local function placeOf(person)
	if not (person and QL.QuestPlace) then return nil end
	local zone, x, y = QL.QuestPlace(person.kind, person.id)
	if not zone then return nil end
	if x and y and x >= 0 and y >= 0 then return ("%s  ·  %.0f, %.0f"):format(zone, x, y) end
	return zone
end

-- one sentence on what to do now
local function leadLine(id, status, starter, finisher, summary)
	if status == "done" then return L("You have already finished this quest.") end
	if status == "ready" then
		return finisher and L("Everything is done: hand it in to %s."):format(nameOf(finisher)) or L("Everything is done: hand it in.")
	end
	if status == "active" then
		if summary then return summary end
		return finisher and L("Finish the steps below, then hand it in to %s."):format(nameOf(finisher)) or L("Finish the steps below, then hand it in.")
	end
	if status == "available" then
		return starter and L("Pick it up from %s, then follow the steps below."):format(nameOf(starter)) or L("Pick it up, then follow the steps below.")
	end
	return summary or ""
end

local function build()
	local T, C = QL.Theme, QL.Theme.HUD
	local f = CreateFrame("Frame", "QuestLineageQuestDetail", UIParent)
	f:SetSize(W, 600)
	f:SetFrameStrata("DIALOG")
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	f.face = T.RoundCard(f, { T.PanelA(0.99) }, T.C.line, 14)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageQuestDetail") end
	pools = { fs = {}, tex = {}, card = {}, btn = {} }

	-- the top: the giver, the name and how it stands
	local hero = CreateFrame("Frame", nil, f)
	hero:SetPoint("TOPLEFT", 1, -1); hero:SetPoint("TOPRIGHT", -1, -1)
	hero:SetHeight(HERO_H)
	hero.bg = T.Fill(hero, { T.C.heroTop[1], T.C.heroTop[2], T.C.heroTop[3], 1 }, "BACKGROUND")
	hero.rule = hero:CreateTexture(nil, "ARTWORK")
	hero.rule:SetTexture(T.WHITE or "Interface\\Buttons\\WHITE8X8")
	hero.rule:SetVertexColor(T.C.line[1], T.C.line[2], T.C.line[3], 1)
	hero.rule:SetPoint("BOTTOMLEFT"); hero.rule:SetPoint("BOTTOMRIGHT"); hero.rule:SetHeight(1)
	hero.ringFrame = CreateFrame("Frame", nil, hero)
	hero.ringFrame:SetSize(84, 84)
	hero.ringFrame:SetPoint("TOPLEFT", 22, -20)
	hero.ring2 = T.RoundCard(hero.ringFrame, { T.C.card[1], T.C.card[2], T.C.card[3], 1 }, C.accent, 14)
	hero.icon = hero.ringFrame:CreateTexture(nil, "ARTWORK")
	hero.icon:SetTexture(MEDIA .. "obj_talk")
	hero.icon:SetSize(34, 34)
	hero.icon:SetPoint("CENTER")
	hero.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
	if QL.NewCreatureModel then
		hero.model = QL.NewCreatureModel(hero.ringFrame)
		if hero.model then
			hero.model:SetPoint("TOPLEFT", 4, -4); hero.model:SetPoint("BOTTOMRIGHT", -4, 4)
			hero.model:Hide()
		end
	end
	hero.kicker = T.Text(hero, 9, rgb(C.accent), nil, true)
	hero.kicker:SetPoint("TOPLEFT", 122, -18)
	hero.kicker:SetJustifyH("LEFT")
	hero.title = T.Text(hero, 19, rgb(T.STATUS.ready), nil, true)
	hero.title:SetPoint("TOPLEFT", 122, -34)
	hero.title:SetJustifyH("LEFT"); hero.title:SetJustifyV("TOP")
	hero.pills = {}
	for i = 1, 3 do
		local p = T.Pill(hero)
		p:Hide()
		hero.pills[i] = p
	end
	hero.dgHit = CreateFrame("Button", nil, hero)
	hero.dgHit:SetFrameLevel((hero:GetFrameLevel() or 1) + 3)
	hero.dgHit:SetScript("OnClick", function(self) openDungeon(self.area) end)
	hero.dgHit:SetScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(self.name or "", 1, 1, 1)
		tip:AddLine(L("Click: its quests, map and route"), 0.24, 0.84, 0.78)
		tip:Show()
	end)
	hero.dgHit:SetScript("OnLeave", function() QL.Tip():Hide() end)
	hero.dgHit:Hide()
	hero.how = T.Text(hero, 10, rgb(C.muted))
	hero.how:SetJustifyH("LEFT"); hero.how:SetJustifyV("TOP")
	local close = CreateFrame("Button", nil, hero)
	close:SetSize(24, 24)
	close:SetPoint("TOPRIGHT", -10, -8)
	close.label = T.Text(close, 17, rgb(C.muted), nil, true)
	close.label:SetPoint("CENTER")
	close.label:SetText("×")
	close:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1, 1) end)
	close:SetScript("OnLeave", function(self) self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1) end)
	close:SetScript("OnClick", function() f:Hide() end)
	f.hero, f.close = hero, close

	-- the body scrolls
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", hero, "BOTTOMLEFT", 0, -2)
	f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, FOOT_H)
	f.body = f.scroll.child

	-- the foot: two buttons
	f.arrow = T.ModernButton(f, 100, 32, true)
	f.arrow:SetLabel(L("Show the arrow"))
	f.arrow:SetScript("OnClick", function()
		if shownId and QL.SetArrowTarget then QL.SetArrowTarget(shownId) end
		if QL.RefreshSteps then pcall(QL.RefreshSteps) end
	end)
	f.where = T.ModernButton(f, 100, 32)
	f.where:SetLabel(L("Show on the map"))
	f.where:SetScript("OnClick", function()
		local id = shownId
		f:Hide()
		if id and QL.ShowQuestOnMap then
			local ok, stage = pcall(QL.QuestStage, id, QL.Context())
			QL.ShowQuestOnMap(id, ok and stage or nil)
		end
	end)
	f:SetScript("OnHide", function() shownId = nil end)
	f:Hide()
	return f
end

-- a heading with a rule after it
local function heading(y, label)
	local C = QL.Theme.HUD
	local fs = text(frame.body, 10, C.dim, true)
	fs:SetPoint("TOPLEFT", PAD, -y)
	fs:SetText(label)
	local w = QL.Theme.TextWidth and QL.Theme.TextWidth(fs) or (#label * 7)
	local rule = plain(frame.body, QL.Theme.C.line)
	rule:SetPoint("TOPLEFT", PAD + w + 10, -(y + 7))
	rule:SetSize(math.max(10, W - 4 - PAD * 2 - w - 10), 1)
	return y + 20
end

local function draw(id)
	local T, C = QL.Theme, QL.Theme.HUD
	local ctx = QL.Context()
	local body = frame.body
	local IW = W - 4 - PAD * 2
	reset()
	if frame.dgLink then frame.dgLink:Hide() end

	local starter, finisher = QL.QuestStarter(id), QL.QuestFinisher(id)
	local status = QL.NodeStatus and QL.NodeStatus(id, ctx) or nil
	local sc = (status and T.STATUS[status]) or T.STATUS.locked
	local level = QL.QuestLevel(id)
	local dkey, dc = QL.QuestDifficulty(level, ctx.level)

	-- the top
	local hero = frame.hero
	local modelShown = false
	if starter and starter.kind == "npc" and hero.model and QL.SetCreatureModel then
		hero.model.facing = -0.35
		modelShown = QL.SetCreatureModel(hero.model, starter.id, 1.7, false)
	end
	if hero.model and not modelShown then hero.model:Hide(); hero.model.npcId = nil end
	hero.icon:SetShown(not modelShown)
	hero.kicker:SetText(starter and (L("QUEST GIVER") .. "  ·  " .. tostring(starter.name):upper()) or L("QUEST"))
	local tc = (QL.TitleColor and QL.TitleColor(id, ctx)) or T.STATUS.ready
	hero.title:SetText(tostring(QL.QuestTitle(id)))
	hero.title:SetTextColor(tc[1], tc[2], tc[3], 1)
	hero.title:SetWidth(W - 4 - 122 - 40)
	local th = fit(hero.title, W - 4 - 122 - 40, 24)
	local tags = {}
	if level then tags[#tags + 1] = { L("Level %d"):format(level), dc or C.text } end
	tags[#tags + 1] = { (status and QL.StatusLabel and QL.StatusLabel(id, status, ctx)) or "", sc }
	local dungeon = QL.QuestDungeon and QL.QuestDungeon(id)
	local req = QL.Q(id, "requiredLevel")
	if dungeon then tags[#tags + 1] = { dungeonLabel(dungeon) .. ": " .. clip(dungeon.name, 22), VIOLET, dungeon = true }
	elseif type(req) == "number" and req > 0 and level and req ~= level then tags[#tags + 1] = { L("needs %d"):format(req), C.muted } end
	local left = 122
	local px, py = left, 34 + th + 8
	hero.dgHit:Hide()
	for i, p in ipairs(hero.pills) do
		local tg = tags[i]
		if tg and tg[1] ~= "" then
			p:SetText(tg[1], { tg[2][1], tg[2][2], tg[2][3], 1 })
			local pw = p:GetWidth() or 60
			-- a tag that does not fit goes to the next line
			if px > left and px + pw > W - 4 - 20 then px = left; py = py + 26 end
			p:ClearAllPoints(); p:SetPoint("TOPLEFT", hero, "TOPLEFT", px, -py)
			p:Show()
			if tg.dungeon then
				hero.dgHit:ClearAllPoints()
				hero.dgHit:SetPoint("TOPLEFT", hero, "TOPLEFT", px, -py)
				hero.dgHit:SetSize(pw, p:GetHeight() or 20)
				hero.dgHit.area, hero.dgHit.name = dungeon.area, tostring(dungeon.name)
				hero.dgHit:Show()
			end
			px = px + pw + 6
		else
			p:Hide()
		end
	end
	hero.how:ClearAllPoints(); hero.how:SetPoint("TOPLEFT", hero, "TOPLEFT", left, -(py + 28))
	hero.how:SetText(dkey and L(WORDS[dkey] or "") or "")
	local howH = fit(hero.how, W - 4 - left - 20, 14)
	local heroH = math.max(HERO_H, py + 28 + howH + 14)
	hero:SetHeight(heroH)

	-- WHAT TO DO
	local y = 16
	y = heading(y, L("WHAT TO DO"))
	local summary = QL.QuestObjectives and QL.QuestObjectives(id)
	if type(summary) ~= "string" or summary == "" then summary = nil end
	local dg = QL.QuestDungeon and QL.QuestDungeon(id)
	if dg then
		local df = text(body, 11, VIOLET, true)
		df:SetPoint("TOPLEFT", PAD, -y); df:SetText(dungeonSentence(dg))
		y = y + fit(df, IW, 14) + 2
		-- the dungeon's name opens its page (quests, map, route)
		local link = frame.dgLink
		if not link then
			link = CreateFrame("Button", nil, body)
			link.label = QL.Theme.Text(link, 12, rgb(VIOLET), nil, true)
			link.label:SetPoint("TOPLEFT", 0, 0); link.label:SetJustifyH("LEFT")
			link.hint = QL.Theme.Text(link, 10, rgb(C.muted))
			link.hint:SetPoint("TOPLEFT", 0, -16); link.hint:SetJustifyH("LEFT")
			link:SetScript("OnClick", function(self) openDungeon(self.area) end)
			link:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1, 1) end)
			link:SetScript("OnLeave", function(self) self.label:SetTextColor(VIOLET[1], VIOLET[2], VIOLET[3], 1) end)
			frame.dgLink = link
		end
		link.area = dg.area
		link:SetParent(body)
		link:ClearAllPoints(); link:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		link:SetSize(IW, 32)
		link.label:SetText(tostring(dg.name) .. "  ›")
		link.hint:SetText(L("Click the name: its quests, map and route."))
		link:Show()
		y = y + 38
	end
	local lead = leadLine(id, status, starter, finisher, summary and clip(summary, 200))
	if lead ~= "" then
		local fs = text(body, 11, C.text)
		fs:SetPoint("TOPLEFT", PAD, -y); fs:SetText(lead)
		y = y + fit(fs, IW, 14) + 8
	end
	local rows = QL.ObjectiveRows and QL.ObjectiveRows(id, ctx) or {}
	local firstY, lastY
	for i, ob in ipairs(rows) do
		if i > 8 then break end
		local done = ob.done and true or false
		local dot = plain(body, done and T.STATUS.done or C.accent)
		dot:SetTexture(MEDIA .. (done and "disc" or "ring"))
		dot:SetVertexColor((done and T.STATUS.done or C.accent)[1], (done and T.STATUS.done or C.accent)[2], (done and T.STATUS.done or C.accent)[3], 1)
		dot:SetSize(10, 10)
		dot:SetPoint("TOPLEFT", PAD, -(y + 2))
		local col = done and C.muted or C.text
		local counted = ob.need and ob.need > 0
		local fs = text(body, 11, col, true)
		fs:SetPoint("TOPLEFT", PAD + 24, -y); fs:SetText(tostring(ob.text or ""))
		local h = fit(fs, IW - 24 - (counted and 46 or 0), 14)
		if counted then
			local cc = done and T.STATUS.done or C.accent
			local cf = text(body, 11, cc, true)
			cf:SetJustifyH("RIGHT")
			cf:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + IW - 44, -y)
			cf:SetWidth(44)
			cf:SetText(("%d/%d"):format(ob.have or 0, ob.need))
		end
		firstY = firstY or y + 7
		lastY = y + 7
		y = y + h + 2
		-- where it is (only what the data has)
		local note
		if ob.task and (ob.task.kind == "npc" or ob.task.kind == "object") then
			local place = QL.QuestPlace(ob.task.kind, ob.task.id)
			if place then note = L("Found in %s"):format(place) end
		end
		if note then
			local nf = text(body, 9, C.dim)
			nf:SetPoint("TOPLEFT", PAD + 24, -y); nf:SetText(note)
			y = y + fit(nf, IW - 24, 12) + 2
		end
		y = y + 8
	end
	if #rows > 1 then
		local line = plain(body, T.C.line)
		line:SetPoint("TOPLEFT", PAD + 4, -(firstY + 5))
		line:SetSize(2, math.max(2, lastY - firstY - 5))
	end
	y = y + 8

	-- WHERE
	if starter or finisher then
		y = heading(y, L("WHERE"))
		local box = card(body, { T.C.card[1], T.C.card[2], T.C.card[3], 1 }, T.C.line, 10)
		box:SetPoint("TOPLEFT", PAD, -y)
		box:SetWidth(IW)
		local by = 10
		local function person(label, who, sameAs)
			local lf = text(box, 9, C.dim, true)
			lf:SetPoint("TOPLEFT", 14, -(by + 2)); lf:SetText(label)
			local nf = text(box, 11, C.text, true)
			nf:SetPoint("TOPLEFT", 74, -by)
			nf:SetText(sameAs and (nameOf(who) .. "  " .. hex(C.muted) .. L("(same place)") .. "|r") or nameOf(who))
			by = by + fit(nf, IW - 88, 14) + 2
			local place = (not sameAs) and placeOf(who)
			if place then
				local pf = text(box, 10, C.muted)
				pf:SetPoint("TOPLEFT", 74, -by); pf:SetText(place)
				by = by + fit(pf, IW - 88, 12) + 2
			end
			by = by + 6
		end
		if starter then person(L("TAKE"), starter, false) end
		if finisher then
			local same = starter and finisher.kind == starter.kind and finisher.id == starter.id
			person(L("HAND IN"), finisher, same and true or false)
		end
		local dist = QL.DistanceMarkup and QL.DistanceMarkup(id, ctx, 10)
		if dist and dist ~= "" then
			local df = text(box, 10, C.muted)
			df:SetPoint("TOPLEFT", 74, -by); df:SetText(dist)
			by = by + fit(df, IW - 88, 12) + 4
		end
		box:SetHeight(by + 4)
		y = y + by + 18
	end

	-- STORY
	y = heading(y, L("STORY"))
	local story = QL.QuestDescription and QL.QuestDescription(id)
	if type(story) == "string" and story ~= "" then
		local fs = text(body, 11, C.muted)
		fs:SetPoint("TOPLEFT", PAD, -y); fs:SetText(clip(story, 900))
		y = y + fit(fs, IW, 14) + 16
	else
		local fs = text(body, 10, C.dim)
		fs:SetPoint("TOPLEFT", PAD, -y)
		fs:SetText(L("The story is read from the game once the quest is in your log."))
		y = y + fit(fs, IW, 14) + 16
	end

	-- REWARDS
	local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
	local reps = QL.QuestReputation and QL.QuestReputation(id) or {}
	local items = QL.RewardItems and QL.RewardItems(id) or {}
	if xp or #reps > 0 or #items > 0 then
		y = heading(y, L("REWARDS"))
		local rx = PAD
		if xp then
			local box = card(body, { 0.07, 0.17, 0.18, 1 }, TEAL, 8)
			box:SetPoint("TOPLEFT", rx, -y); box:SetSize(98, 42)
			local xf = text(box, 12, TEAL, true)
			xf:SetJustifyH("CENTER"); xf:SetPoint("TOP", box, "TOP", 0, -6); xf:SetWidth(94); xf:SetText(QL.XPText(xp))
			local gain = QL.LevelGain and QL.GainText and QL.GainText(QL.LevelGain(xp))
			if gain then
				local gf = text(box, 9, C.muted)
				gf:SetJustifyH("CENTER"); gf:SetPoint("TOP", box, "TOP", 0, -23); gf:SetWidth(94)
				gf:SetText(clip(gain, 24))
			end
			rx = rx + 98 + 8
		end
		local perRow = xp and 2 or 3
		local cw = math.floor((IW - (xp and 106 or 0) - (perRow - 1) * 8) / perRow)
		local shown, col = 0, 0
		for _, itemId in ipairs(items) do
			if shown >= 4 then break end
			if col >= perRow then col = 0; y = y + 50; rx = PAD end
			local q = QL.I and QL.I(itemId, "quality")
			local qc = (type(q) == "number" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]) or nil
			local line = qc and { qc.r, qc.g, qc.b, 1 } or T.C.line
			local box = card(body, { T.C.card[1], T.C.card[2], T.C.card[3], 1 }, line, 8)
			box:SetPoint("TOPLEFT", rx, -y); box:SetSize(cw, 42)
			local icon = plain(box, { 1, 1, 1, 1 })
			icon:SetTexture(QL.ItemIcon and QL.ItemIcon(itemId) or (MEDIA .. "obj_talk"))
			icon:SetVertexColor(1, 1, 1, 1)
			icon:SetSize(28, 28); icon:SetPoint("LEFT", box, "LEFT", 7, 0)
			local nf = text(box, 10, qc and { qc.r, qc.g, qc.b } or C.text, true)
			nf:SetPoint("LEFT", box, "LEFT", 42, 0)
			local name = QL.I and QL.I(itemId, "name")
			nf:SetText(type(name) == "string" and name or ("#" .. itemId))
			fit(nf, cw - 48, 12)
			nf:ClearAllPoints(); nf:SetPoint("LEFT", box, "LEFT", 42, 0)
			rx = rx + cw + 8
			col = col + 1
			shown = shown + 1
		end
		y = y + 50
		if #items > shown then
			local mf = text(body, 10, C.dim)
			mf:SetPoint("TOPLEFT", PAD, -y); mf:SetText(L("and %d more"):format(#items - shown))
			y = y + 18
		end
		for _, r in ipairs(reps) do
			local good = r[2] > 0
			local rf = text(body, 11, C.text)
			rf:SetPoint("TOPLEFT", PAD, -y)
			rf:SetText(hex(good and T.STATUS.done or C.danger) .. (good and "+" or "") .. r[2] .. "|r  " .. tostring(r[3] or L("Faction #%d"):format(r[1])))
			y = y + fit(rf, IW, 14) + 4
		end
		y = y + 12
	end

	-- YOUR CHAIN
	local chain = QL.BuildChain and QL.BuildChain(id, ctx)
	local before, after = {}, {}
	if chain and chain.edges then
		for _, e in ipairs(chain.edges) do
			if not e.back then
				if e.to == id then before[#before + 1] = e.from end
				if e.from == id then after[#after + 1] = e.to end
			end
		end
	end
	if #before > 0 or #after > 0 then
		y = heading(y, L("YOUR CHAIN"))
		local nodes = {}
		if before[1] then nodes[#nodes + 1] = { id = before[1], note = #before > 1 and ("+" .. (#before - 1)) or nil } end
		nodes[#nodes + 1] = { id = id, here = true }
		if after[1] then nodes[#nodes + 1] = { id = after[1], note = #after > 1 and ("+" .. (#after - 1)) or nil } end
		local nw = math.floor(IW / 3)
		for i, n in ipairs(nodes) do
			local st = n.here and "active" or (QL.NodeStatus and QL.NodeStatus(n.id, ctx) or "locked")
			local ncol = n.here and C.accent or ((st == "done" and T.STATUS.done) or C.muted)
			local nx = PAD + (i - 1) * nw
			local dot = plain(body, ncol)
			dot:SetTexture(MEDIA .. ((n.here or st == "done") and "disc" or "ring"))
			dot:SetVertexColor(ncol[1], ncol[2], ncol[3], 1)
			dot:SetSize(10, 10); dot:SetPoint("TOPLEFT", nx, -y)
			if i < #nodes then
				local seg = plain(body, T.C.line)
				seg:SetPoint("TOPLEFT", nx + 16, -(y + 4)); seg:SetSize(nw - 22, 2)
			end
			local nf = text(body, 10, n.here and C.text or C.muted, true)
			nf:SetPoint("TOPLEFT", nx, -(y + 16))
			nf:SetText(clip(QL.QuestTitle(n.id), 24))
			fit(nf, nw - 8, 12)
			local sf = text(body, 9, ncol)
			sf:SetPoint("TOPLEFT", nx, -(y + 32))
			sf:SetText(n.here and L("you are here") or ((st == "done" and L("done")) or (i < 2 and L("before") or L("next"))) .. (n.note and ("  " .. n.note) or ""))
			if not n.here then
				local hit = take("btn", "hit", function() return CreateFrame("Button", nil, body) end)
				if hit.SetParent then hit:SetParent(body) end
				hit:ClearAllPoints(); hit:SetPoint("TOPLEFT", nx, -y); hit:SetSize(nw - 6, 46)
				hit.target = n.id
				hit:SetScript("OnClick", function(self) if self.target then QL.ShowQuestDetail(self.target) end end)
			end
		end
		y = y + 54
	end

	-- the size: as high as the content, as the screen allows
	local avail = (UIParent and UIParent.GetHeight and UIParent:GetHeight() or 800) * 0.88
	local total = heroH + 2 + y + FOOT_H
	frame:SetHeight(math.max(260, math.min(total, avail)))
	frame.body:SetWidth(W - 4)
	frame.scroll:SetContentHeight(y)
	local half = math.floor((W - 4 - PAD * 2 - 8) / 2)
	frame.arrow:SetSize(half, 32); frame.arrow:ClearAllPoints(); frame.arrow:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 12)
	frame.where:SetSize(half, 32); frame.where:ClearAllPoints(); frame.where:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 2, 12)
end

function QL.ShowQuestDetail(id)
	if not id or not CreateFrame then return nil end
	if not frame then
		local ok, res = pcall(build)
		if not ok then QL.Debug("quest detail build: " .. tostring(res)); return nil end
		frame = res
		QL.questDetail = frame
	end
	shownId = id
	if QL.Tip then QL.Tip():Hide() end
	frame:Show()
	local ok, err = pcall(draw, id)
	if not ok then QL.Debug("quest detail: " .. tostring(err)) end
	return frame
end

function QL.HideQuestDetail()
	if frame then frame:Hide() end
end

function QL.QuestDetailShown()
	return frame and frame:IsShown() and shownId or nil
end

-- drawn again while it is shown when the quests change
local function again()
	if frame and frame:IsShown() and shownId then pcall(draw, shownId) end
end
QL.On("STATE_CHANGED", again)
QL.On("TEXTS_REWRITTEN", again)
