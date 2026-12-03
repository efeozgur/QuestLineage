-- All my quests: every quest in your log in a window of its own, opened from the fourth side tab
-- of the current quest window ("All my quests", QuestLineageMyQuestsButton) or /ql quests.
--
--   left   kicker and count, three tiles (ready to hand in, in progress, the quest XP still in the
--          log), a search box, the quests grouped as the game's quest log groups them (its own
--          headers: a zone, or a class or profession; ctx.logHeader from State.lua), your zone's
--          group first, ready ones first in each group; each row: level and title in the quest's
--          difficulty colour, how far it is (or who to hand it in to), the distance and a bar.
--          Under the list: where finishing them all leaves you (QL.ForecastCard, an estimate).
--   right  the picked quest in the main window's detail panel (QL.Inspector: giver in 3D,
--          objective, tasks, rewards, its buttons).
--
-- A click picks a quest, a right-click opens it in the main window. Draggable (myQuestsPoint),
-- Escape closes it, redrawn on STATE_CHANGED while open. The Blizzard theme dresses it like the
-- other windows (T.SkinWindow).
--   QL.MyQuestGroups(ctx, query) -> groups { {name, ids, ready, here} }, totals {count, ready, active, xp, unknown}
--   QL.ShowMyQuests(pick), QL.ToggleMyQuests(), test hook QL.myQuestsShown

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local W, H, LIST_W = 880, 600, 360
local ROW_H, HEAD_H = 50, 24
local win

-- The groups -------------------------------------------------------------------------------------------

-- a quest's group when the log gives no header (tests, older clients): its zone, else "Other"
local function zoneName(id)
	local area = QL.Q and QL.Q(id, "zoneOrSort")
	if type(area) == "number" and area > 0 then
		local top = QL.TopArea and QL.TopArea(area) or area
		local name = QL.AreaName and (QL.AreaName(top) or QL.AreaName(area))
		if name then return name end
	end
	return L("Other")
end

local function matches(id, query)
	if not query or query == "" then return true end
	local q = query:lower()
	local shown = (QL.QuestTitle and QL.QuestTitle(id) or ""):lower()
	local english = tostring(QL.Q and QL.Q(id, "name") or ""):lower()
	return shown:find(q, 1, true) ~= nil or english:find(q, 1, true) ~= nil
end

-- the zone/category a logged quest sits under: the game's log header, else its zone
function QL.QuestGroupName(id, ctx)
	return (ctx and ctx.logHeader and ctx.logHeader[id]) or zoneName(id)
end

function QL.MyQuestGroups(ctx, query)
	ctx = ctx or QL.Context()
	local here = QL.PlayerZone and select(3, QL.PlayerZone()) or nil
	local byName, groups = {}, {}
	local totals = { count = 0, ready = 0, active = 0, xp = 0, unknown = 0, ids = {} }
	for id in pairs(ctx.log or {}) do
		if (not QL.QuestExists or QL.QuestExists(id)) and matches(id, query) then
			local name = (ctx.logHeader and ctx.logHeader[id]) or zoneName(id)
			local g = byName[name]
			if not g then
				g = { name = name, ids = {}, ready = 0, here = here ~= nil and name == here }
				byName[name] = g
				groups[#groups + 1] = g
			end
			g.ids[#g.ids + 1] = id
			totals.count = totals.count + 1
			totals.ids[#totals.ids + 1] = id
			if ctx.complete and ctx.complete[id] then
				g.ready = g.ready + 1
				totals.ready = totals.ready + 1
			else
				totals.active = totals.active + 1
			end
			local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
			if type(xp) == "number" then totals.xp = totals.xp + xp else totals.unknown = totals.unknown + 1 end
		end
	end
	for _, g in ipairs(groups) do
		table.sort(g.ids, function(a, b)
			local ra, rb = ctx.complete[a] and 1 or 0, ctx.complete[b] and 1 or 0
			if ra ~= rb then return ra > rb end
			local la, lb = QL.QuestLevel(a) or 0, QL.QuestLevel(b) or 0
			if la ~= lb then return la < lb end
			return a < b
		end)
	end
	table.sort(groups, function(a, b)
		if a.here ~= b.here then return a.here end
		return a.name < b.name
	end)
	table.sort(totals.ids)
	return groups, totals
end

-- The window -------------------------------------------------------------------------------------------

local function savePoint(f)
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then QL.DB().myQuestsPoint = { left, top } end
end

local function row(f, i)
	local T, C = QL.Theme, QL.Theme.C
	local r = f.rows[i]
	if r then return r end
	r = CreateFrame("Button", "QuestLineageMyQuestsRow" .. i, f.list.child)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT")
	r.edge:SetWidth(3)
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 12, -8); r.title:SetPoint("RIGHT", -64, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.right = T.Text(r, 10, C.muted, nil, true)
	r.right:SetPoint("TOPRIGHT", -10, -9)
	r.right:SetJustifyH("RIGHT")
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -5); r.sub:SetPoint("RIGHT", -10, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r.bar = T.Bar(r, 2)
	r.bar:SetPoint("BOTTOMLEFT", 12, 5); r.bar:SetPoint("BOTTOMRIGHT", -10, 5)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then
			if QL.Open then QL.Open(self.questId) end
			return
		end
		QL.ShowMyQuests(self.questId)
	end)
	r:SetScript("OnEnter", function(self)
		if not self.active then T.Color(self.bg, C.rowHover) end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", f)
		if QL.FillQuestTooltip then QL.FillQuestTooltip(tip, self.questId) end
		tip:AddLine(L("Click: details · Right-click: open in QuestLineage"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		if not self.active then T.Color(self.bg, { 0, 0, 0, 0 }) end
		QL.Tip():Hide()
	end)
	f.rows[i] = r
	return r
end

local function head(f, i)
	local T, C = QL.Theme, QL.Theme.C
	local h = f.heads[i]
	if h then return h end
	h = CreateFrame("Frame", nil, f.list.child)
	h:SetHeight(HEAD_H)
	h.text = T.Text(h, 10, C.accent, nil, true)
	h.text:SetPoint("BOTTOMLEFT", 4, 5)
	h.count = T.Text(h, 10, C.dim, nil, true)
	h.count:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
	h.line = h:CreateTexture(nil, "ARTWORK")
	h.line:SetTexture(T.WHITE)
	h.line:SetPoint("BOTTOMLEFT", 0, 1); h.line:SetPoint("BOTTOMRIGHT", 0, 1)
	h.line:SetHeight(1)
	T.Color(h.line, C.lineSoft)
	f.heads[i] = h
	return h
end

local function tile(f, i, x)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Frame", nil, f.side)
	t:SetSize(104, 50)
	t:SetPoint("TOPLEFT", f.side, "TOPLEFT", x, -84)
	T.Fill(t, { C.card[1], C.card[2], C.card[3], 0.8 })
	T.Border(t, C.lineSoft)
	t.value = T.Text(t, 17, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", 10, -7)
	t.caption = T.Text(t, 9, C.dim, nil, true)
	t.caption:SetPoint("BOTTOMLEFT", 10, 7)
	f.tiles[i] = t
	return t
end

local function build()
	if win or not (CreateFrame and UIParent and QL.Inspector) then return win end
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageMyQuests", UIParent)
	win = f
	f:SetSize(W, H)
	local pt = QL.DB().myQuestsPoint
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("CENTER", 0, 30)
	end
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint(self) end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	local stripe = f:CreateTexture(nil, "OVERLAY")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	f.stripe = stripe
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)

	-- the left column
	local side = CreateFrame("Frame", nil, f)
	side:SetPoint("TOPLEFT", 1, -4); side:SetPoint("BOTTOMLEFT", 1, 1)
	side:SetWidth(LIST_W)
	T.Fill(side, C.sidebar)
	T.Line(side, C.line, "RIGHT")
	f.side = side
	f.kicker = T.Text(side, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 16, -18)
	f.heading = T.Text(side, 18, C.text, nil, true)
	f.heading:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -6)
	f.heading:SetPoint("RIGHT", side, "RIGHT", -14, 0)
	f.heading:SetJustifyH("LEFT")
	f.tiles = {}
	for i = 1, 3 do tile(f, i, 16 + (i - 1) * 112) end
	f.search = T.Input(side, LIST_W - 32, 28)
	f.search:SetPoint("TOPLEFT", 16, -146)
	local pending
	f.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user or pending then return end
		pending = true
		local run = function() pending = nil; if f:IsShown() then QL.ShowMyQuests() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
	end)
	f.list = T.Scroll(side)
	f.list:SetPoint("TOPLEFT", 12, -184)
	f.list:SetPoint("BOTTOMRIGHT", -12, 70)
	f.rows, f.heads = {}, {}
	f.empty = T.Text(side, 12, C.dim)
	f.empty:SetPoint("TOPLEFT", 18, -194)
	f.empty:SetPoint("RIGHT", side, "RIGHT", -18, 0)
	f.empty:SetJustifyH("LEFT")
	if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
	-- where finishing them all leaves you
	if QL.ForecastCard then
		f.forecast = QL.ForecastCard(side, true)
		f.forecast:SetPoint("BOTTOMLEFT", 14, 14)
		f.forecast:SetPoint("BOTTOMRIGHT", -14, 14)
		f.forecast:Hide()
	end
	-- the right: the picked quest, as in the main window
	f.inspector = QL.Inspector.New(f)
	f.inspector.frame:SetPoint("TOPLEFT", LIST_W + 1, -4)
	f.inspector.frame:SetPoint("BOTTOMRIGHT", -1, 1)
	f.close:SetFrameLevel((f.inspector.frame:GetFrameLevel() or 1) + 50)
	-- the Blizzard theme: the game's frame edge, the kicker in the gold plaque, the game's close
	-- button, above the detail panel's hero
	T.SkinWindow(f, { hide = { stripe }, close = f.close, titleFs = f.kicker, glow = C.accent,
		level = (f.inspector.frame:GetFrameLevel() or 1) - (f:GetFrameLevel() or 1) + 48 })
	f:Hide()
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageMyQuests") end
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	return f
end

-- one row's words: level and title, what is left (or who takes it), the distance, the share done
local function fillRow(r, id, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local ready = ctx.complete and ctx.complete[id]
	local level = QL.QuestLevel and QL.QuestLevel(id)
	r.title:SetText((level and (T.Hex(C.dim) .. "[" .. level .. "]|r ") or "") .. (QL.QuestTitle and QL.QuestTitle(id) or ("#" .. id)))
	local tc = QL.TitleColor and QL.TitleColor(id, ctx)
	if tc then r.title:SetTextColor(tc[1], tc[2], tc[3], 1) else r.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end
	local g = T.STATUS.done
	local p = QL.QuestCompletion and QL.QuestCompletion(id, ctx)
	if ready then
		local who = QL.QuestFinisher and QL.QuestFinisher(id)
		r.sub:SetText(T.Hex(g) .. L("Ready to turn in") .. "|r" .. (who and who.name and ("  ·  " .. who.name) or ""))
		r.edge:SetVertexColor(g[1], g[2], g[3], 0.9)
		r.bar:Hide()
	else
		r.sub:SetText(p and L("%d/%d objectives · %d%%"):format(p.done, p.total, p.percent) or L("In your log"))
		local _, dc = QL.QuestDifficulty and QL.QuestDifficulty(level, ctx.level)
		local e = type(dc) == "table" and dc or C.muted
		r.edge:SetVertexColor(e[1], e[2], e[3], 0.9)
		if p then r.bar:Show(); r.bar:SetValue(p.fraction, p.fraction >= 1 and g or nil) else r.bar:Hide() end
	end
	local d = QL.DistanceText and QL.DistanceText(id, ctx)
	r.right:SetText(d or "")
end

-- Draws the list (ids nil: as it is) and shows `pick` in the detail panel.
function QL.ShowMyQuests(pick)
	local f = build()
	if not f then return nil end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	if pick then f.pick = pick end
	f.search:SetPlaceholder(L("Find a quest in your log"))
	local groups, totals = QL.MyQuestGroups(ctx, f.search:GetText())
	f.kicker:SetText(L("ALL MY QUESTS"))
	T.RefreshWindowSkin(f)
	local all = 0
	for _ in pairs(ctx.log or {}) do all = all + 1 end
	f.heading:SetText(L("%d quests in your log"):format(all))
	local tiles = {
		{ tostring(totals.ready), L("READY TO HAND IN"), T.STATUS.done },
		{ tostring(totals.active), L("IN PROGRESS"), C.text },
		{ totals.xp > 0 and (QL.FormatNumber and QL.FormatNumber(totals.xp) or tostring(totals.xp)) .. (totals.unknown > 0 and " +?" or "") or "—", L("QUEST XP"), C.accent },
	}
	for i, t in ipairs(tiles) do
		f.tiles[i].value:SetText(t[1])
		f.tiles[i].value:SetTextColor(t[3][1], t[3][2], t[3][3], 1)
		f.tiles[i].caption:SetText(t[2])
	end
	-- the picked quest stays while it is in the log; else the first shown
	local valid = f.pick and ctx.log and ctx.log[f.pick]
	if not valid then f.pick = groups[1] and groups[1].ids[1] or nil end
	-- the list
	local y, nr, nh = 0, 0, 0
	local width = (f.list:GetWidth() or (LIST_W - 24))
	for _, g in ipairs(groups) do
		nh = nh + 1
		local h = head(f, nh)
		h.text:SetText((g.here and (T.Hex(C.accent) .. "» |r") or "") .. g.name)
		h.count:SetText(tostring(#g.ids) .. (g.ready > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. L("%d ready"):format(g.ready) .. "|r") or ""))
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", f.list.child, "TOPLEFT", 0, y)
		h:SetWidth(width)
		h:Show()
		y = y - HEAD_H - 2
		for _, id in ipairs(g.ids) do
			nr = nr + 1
			local r = row(f, nr)
			r.questId = id
			r.active = id == f.pick
			T.Color(r.bg, r.active and C.rowActive or { 0, 0, 0, 0 })
			fillRow(r, id, ctx)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", f.list.child, "TOPLEFT", 0, y)
			r:SetWidth(width)
			r:Show()
			y = y - ROW_H - 2
		end
		y = y - 6
	end
	for i = nr + 1, #f.rows do f.rows[i]:Hide(); f.rows[i].questId = nil end
	for i = nh + 1, #f.heads do f.heads[i]:Hide() end
	f.list:SetContentHeight(math.max(1, -y))
	f.empty:SetShown(nr == 0)
	f.empty:SetText(L(all == 0 and "Your quest log is empty." or "No quest in your log matches."))
	-- where finishing them all leaves you (an estimate: quest XP only)
	if f.forecast then
		local fc = #totals.ids > 0 and QL.QuestsForecast and QL.QuestsForecast(totals.ids, ctx) or nil
		if fc then
			f.forecast:Set(fc, L("WHEN THEY ARE ALL DONE"))
		else
			f.forecast:Hide()
		end
	end
	-- the detail panel
	if f.pick then
		local ok, chain = pcall(QL.BuildChain, f.pick, ctx)
		f.inspector:Show(f.pick, ok and chain or nil)
	else
		f.inspector:Clear()
	end
	if QL.Tip then QL.Tip():Hide() end
	f:Show()
	QL.myQuestsShown = { groups = groups, totals = totals, pick = f.pick }
	return f
end

function QL.ToggleMyQuests()
	if win and win:IsShown() then win:Hide(); return end
	QL.ShowMyQuests()
end

QL.On("STATE_CHANGED", function() if win and win:IsShown() then pcall(QL.ShowMyQuests) end end)
QL.On("SETTING_CHANGED", function(key) if key == "lang" and win and win:IsShown() then pcall(QL.ShowMyQuests) end end)
