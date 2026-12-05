-- Quests: the new interface's quest list (setting newUI): four tabs, a search, a sort, cards, and the
-- detail panel beside them. It replaces the old list (filter box, XP/Lv/Near, route ticks and the
-- Suggest/Build/Clear/Stop footer): building a route is the Plan page's work.
--   QL.QuestsPageData(ctx, tab, sort, query) -> { counts = { log, available, nearby, all }, rows }   pure
--   QL.BuildQuestsPage(f, left, top) / QL.RenderQuestsPage() / QL.QuestsPageSelect(id)
-- Tabs: In your log (ready first), Available (what your zone offers now), Nearby (the planner's quests
-- close to you), Everything (your zone's quests). The chain tree lives on the Chains page.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local TABS = { "log", "ready", "available", "nearby", "all" }
local TAB_LABEL = { log = "In your log", ready = "Ready to turn in", available = "Available", nearby = "Nearby", all = "Everything" }
local SORTS = { { "xp", "Most XP" }, { "level", "Level" }, { "near", "Near" } }
local ROW_H, ROW_GAP = 74, 10
local NEAR_EVERY, NEAR_MOVE = 8, 40 -- the nearby list is a plan: asked every few seconds, and after a walk

-- the data -----------------------------------------------------------------------------------------

local nearCache = { at = nil, x = nil, y = nil, list = {} }
local function nearbyList()
	if not QL.NearbyList then return {} end
	local map, px, py = QL.PlayerPosition and QL.PlayerPosition()
	local now = GetTime and GetTime() or 0
	local wx, wy
	if map and px and QL.WorldPoint then
		local _, x, y = QL.WorldPoint(map, px, py)
		wx, wy = x, y
	end
	local c = nearCache
	-- how far since the last look: unknown on both sides = not at all; known on one side only = far
	local moved = 0
	if wx and c.x then moved = math.sqrt((wx - c.x) ^ 2 + (wy - c.y) ^ 2)
	elseif (wx ~= nil) ~= (c.x ~= nil) then moved = math.huge end
	if c.at and now - c.at < NEAR_EVERY and moved < NEAR_MOVE then return c.list end
	c.at, c.x, c.y = now, wx, wy
	local ok, list = pcall(QL.NearbyList)
	c.list = ok and type(list) == "table" and list or {}
	return c.list
end

local function entry(ctx, id, status, xp, level)
	return {
		id = id,
		status = status or QL.NodeStatus(id, ctx),
		xp = xp ~= nil and xp or (QL.QuestXPAt and QL.QuestXPAt(id, ctx.level) or nil),
		level = level or (QL.QuestLevel and QL.QuestLevel(id) or nil),
	}
end

-- nil last, then the key; ties by level and id so the order is steady
local function sortRows(rows, mode, ctx)
	if not mode then return rows end
	local keys = {}
	for _, r in ipairs(rows) do
		local k
		if mode == "xp" then k = r.xp and -r.xp
		elseif mode == "level" then k = r.level
		elseif mode == "near" then k = QL.QuestDistance and QL.QuestDistance(r.id, ctx) or nil end
		keys[r.id] = k
	end
	table.sort(rows, function(a, b)
		local ka, kb = keys[a.id], keys[b.id]
		if ka ~= kb then
			if ka == nil then return false end
			if kb == nil then return true end
			return ka < kb
		end
		local la, lb = a.level or 0, b.level or 0
		if la ~= lb then return la < lb end
		return a.id < b.id
	end)
	return rows
end

-- The tab row and the sort buttons: the tabs as wide as their words (Turkish ones are longer), the
-- sort buttons on the same row when there is room, else on a row of their own under the tabs, and the
-- list starts under whatever is last (they overlapped on a narrow window).
function QL.LayoutQuestsBar(page)
	local T = QL.Theme
	-- measured without touching the text's own width (these labels have none: setting one, even to
	-- measure, can leave them drawn at width 0, invisible)
	local function width(fs, pad, least)
		local w
		if fs.GetUnboundedStringWidth then local ok, v = pcall(fs.GetUnboundedStringWidth, fs); if ok then w = v end end
		if (type(w) ~= "number" or w <= 0) and fs.GetStringWidth then local ok, v = pcall(fs.GetStringWidth, fs); if ok then w = v end end
		if type(w) ~= "number" or w <= 0 then
			local text = fs.GetText and fs:GetText() or ""
			w = #tostring(text or "") * 7 -- not drawn yet: a rough guess, laid out again once it is
		end
		return math.max(least, math.floor(w + pad))
	end
	local x = 32
	for _, b in ipairs(page.tabs) do
		local w = width(b.label, 28, 96)
		b:SetWidth(w)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", page, "TOPLEFT", x, -108)
		x = x + w + 6
	end
	local sortsW = 0
	for _, b in ipairs(page.sorts) do
		local w = width(b.label, 24, 70)
		b:SetWidth(w)
		sortsW = sortsW + w + 6
	end
	sortsW = sortsW + width(page.sortLabel, 0, 40) + 10
	local pw = page.GetWidth and page:GetWidth() or 0
	local listRight = (type(pw) == "number" and pw > 0) and (pw - (page.SIDE or 344) - 24) or 99999
	local below = x + 12 + sortsW > listRight
	local y = below and -146 or -109
	local sx = -((page.SIDE or 344) + 24)
	for i = #page.sorts, 1, -1 do
		local b = page.sorts[i]
		b:ClearAllPoints()
		b:SetPoint("TOPRIGHT", page, "TOPRIGHT", sx, y)
		sx = sx - (b:GetWidth() or 80) - 6
	end
	page.list:ClearAllPoints()
	page.list:SetPoint("TOPLEFT", 32, below and -188 or -156)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -((page.SIDE or 344) + 24), 16)
	page.sortsBelow = below
end

function QL.QuestsPageData(ctx, tab, sort, query)
	ctx = ctx or QL.Context()
	local area = QL.PlayerZone and QL.PlayerZone()
	local lists = { log = {}, ready = {}, available = {}, nearby = {}, all = {} }
	for _, id in ipairs(QL.LogQuests and QL.LogQuests(ctx) or {}) do lists.log[#lists.log + 1] = entry(ctx, id) end
	for _, e in ipairs(lists.log) do if e.status == "ready" then lists.ready[#lists.ready + 1] = e end end
	for _, row in ipairs(QL.ZoneQuestList and QL.ZoneQuestList(area, ctx, { noChains = false }) or {}) do
		if row.status == "available" then lists.available[#lists.available + 1] = entry(ctx, row.id, row.status, row.xp) end
	end
	for _, q in ipairs(nearbyList()) do lists.nearby[#lists.nearby + 1] = entry(ctx, q.id, "available", q.xp, q.level) end
	for _, row in ipairs(QL.ZoneQuestRows and QL.ZoneQuestRows(area, ctx) or {}) do
		lists.all[#lists.all + 1] = entry(ctx, row.id, row.status, nil, row.level)
	end
	local data = { counts = {}, rows = {} }
	for _, t in ipairs(TABS) do data.counts[t] = #lists[t] end
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #query >= 2 and QL.SearchQuests then
		-- a search looks everywhere, whatever the tab
		for n, id in ipairs(QL.SearchQuests(query)) do
			if n > 60 then break end
			data.rows[#data.rows + 1] = entry(ctx, id)
		end
		data.searching = true
	else
		for i, r in ipairs(lists[tab] or lists.log) do data.rows[i] = r end
	end
	sortRows(data.rows, sort, ctx)
	return data
end

-- the page ------------------------------------------------------------------------------------------

local page, selected

local function zoneOf(id)
	local z = tonumber(QL.Q(id, "zoneOrSort"))
	if z and z > 0 then
		local top = QL.TopArea and QL.TopArea(z) or z
		return QL.AreaName and QL.AreaName(top) or nil
	end
end

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

-- a small glyph button on a card: thin rounded line, lit on hover, a short tip above it
local function cardButton(parent, file, tip, onClick)
	local T, C = QL.Theme, QL.Theme.C
	local b = T.IconButton(parent, MEDIA .. file, 28)
	b.face = T.RoundCard(b, { 0, 0, 0, 0 }, C.line, 7)
	b.icon:ClearAllPoints()
	b.icon:SetPoint("CENTER")
	b.icon:SetSize(15, 15)
	b.tipText = tip
	b:SetScript("OnClick", onClick)
	b:HookScript("OnEnter", function(self)
		if self.face.SetLine then self.face:SetLine(C.accent) end
		local t = QL.Tip and QL.Tip()
		if t then t:SetOwner(self, "ANCHOR_TOP"); t:AddLine(self.tipText); t:Show() end
	end)
	b:HookScript("OnLeave", function(self)
		if self.face.SetLine then self.face:SetLine(self.active and C.accent or C.line) end
		local t = QL.Tip and QL.Tip()
		if t then t:Hide() end
	end)
	return b
end

-- "Go" on a quest: the arrow turns to it and the route line goes there (MapRoute.lua draws the line to
-- the arrow's target; a running route waits, off, until Back to route or the quest is handed in)
function QL.GoToQuest(id)
	id = tonumber(id)
	if not (id and QL.SetArrowTarget) then return end
	pcall(QL.SetArrowTarget, id)
	if page and page:IsShown() then QL.RenderQuestsPage() end
end

-- a quest card (also used by the region page): QL.QuestCardNew(parent, onClick(questId)), QL.QuestCardFill(r, q, ctx, selected)
function QL.QuestCardNew(parent, onClick)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.line, 10)
	r.level = CreateFrame("Frame", nil, r)
	r.level:SetSize(40, 34)
	r.level:SetPoint("LEFT", 18, 0)
	r.level.face = T.Round(r.level, { 0.17, 0.21, 0.36, 1 }, 8, "BACKGROUND", 1, 0)
	r.level.text = T.Text(r.level, 13, C.text, nil, true)
	r.level.text:SetPoint("CENTER")
	r.level.text:SetJustifyH("CENTER")
	r.title = T.Text(r, 15, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 72, -16)
	r.title:SetPoint("RIGHT", r, "RIGHT", -214, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 72, -42)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -214, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r.pill = T.Pill(r)
	r.pill:SetPoint("TOPRIGHT", -16, -14)
	r.xp = T.Text(r, 12, C.accent, nil, true)
	r.xp:SetPoint("BOTTOMRIGHT", -16, 14)
	r.xp:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self) if not self.selected then self.face:SetFill(C.cardHover) end end)
	r:SetScript("OnLeave", function(self) if not self.selected then self.face:SetFill(C.card) end end)
	r:SetScript("OnClick", function(self)
		if not self.questId then return end
		onClick(self.questId)
	end)
	-- Go (the arrow and the route line to the quest) and Show on map (only shown there), left of the
	-- status/XP column; their own clicks, the card's click is not fired
	r.goBtn = cardButton(r, "arrow", L("Go"), function() if r.questId then QL.GoToQuest(r.questId) end end)
	r.goBtn:SetPoint("RIGHT", r, "RIGHT", -150, 0)
	r.goBtn.icon:SetRotation(-math.pi / 2) -- the arrow picture points up: turned to the right
	r.mapBtn = cardButton(r, "step_pin", L("Show on map"), function()
		if r.questId and QL.ShowQuestOnMap then QL.ShowQuestOnMap(r.questId, nil, { focus = true }) end
	end)
	r.mapBtn:SetPoint("RIGHT", r.goBtn, "LEFT", -6, 0)
	return r
end

local function newRow(i)
	local r = QL.QuestCardNew(page.list.child, function(id) QL.QuestsPageSelect(id, true) end)
	page.rows[i] = r
	return r
end

function QL.QuestCardFill(r, q, ctx, selected)
	local T, C = QL.Theme, QL.Theme.C
	r.questId = q.id
	r.selected = selected
	r.face:SetFill(r.selected and C.cardHover or C.card)
	r.face:SetLine(r.selected and C.accent or C.line)
	r.level.text:SetText(q.level and tostring(q.level) or "?")
	-- TitleColor gives one table {r, g, b} (nil for the plain colour), not three numbers
	local tc = QL.TitleColor(q.id, ctx) or C.text
	r.level.text:SetTextColor(tc[1], tc[2], tc[3], 1)
	local arrow = QL.ArrowQuest and QL.ArrowQuest() == q.id
	if r.goBtn then
		r.goBtn:SetActive(arrow)
		r.goBtn.face:SetLine(arrow and C.accent or C.line)
	end
	r.title:SetText((arrow and (T.Hex(C.accent) .. "» |r") or "") .. (q.prefix or "") .. QL.QuestTitle(q.id))
	local bits = {}
	local zone = zoneOf(q.id)
	if zone then bits[#bits + 1] = zone end
	local dist = QL.DistanceText and QL.DistanceText(q.id, ctx)
	if dist then bits[#bits + 1] = dist end
	r.sub:SetText(q.sub or table.concat(bits, "  ·  ")) -- q.sub: a page's own line (the dungeon page says where)
	local st = T.STATUS[q.status] or T.STATUS.available
	r.pill:SetText(QL.StatusLabel and QL.StatusLabel(q.id, q.status, ctx) or L(st[4]), st)
	if q.xp then
		r.xp:SetText(QL.XPText(q.xp))
		r.xp:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
	else
		r.xp:SetText(L("no XP data"))
		r.xp:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
	end
end

local function showDetail(id)
	if not (page and page.inspector and id) then return end
	local ok, chain = pcall(QL.BuildChain, id, QL.Context())
	page.inspector:Show(id, ok and chain or nil)
end

-- pick a quest: its detail on the right; a click on a card also points the arrow (not while a route runs)
function QL.QuestsPageSelect(id, point)
	selected = id
	if page then page.focusPick = nil end
	if point and QL.SetArrowTarget and not (QL.RouteActive and QL.RouteActive()) then pcall(QL.SetArrowTarget, id) end
	if page and page:IsShown() then QL.RenderQuestsPage() end
end

function QL.BuildQuestsPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local glow = page:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(T.WHITE)
	glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT")
	glow:SetHeight(170)
	T.Gradient(glow, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, C.heroTop)
	page.rows = {}
	local SIDE = 344
	page.title = T.Text(page, 28, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -28)
	page.sub = T.Text(page, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	-- the detail panel, as it is on the other pages
	page.inspector = QL.Inspector.New(page)
	page.inspector.frame:SetPoint("TOPRIGHT", 0, 0)
	page.inspector.frame:SetPoint("BOTTOMRIGHT")
	page.inspector.frame:SetWidth(SIDE)
	-- search
	page.search = T.Input(page, 340, 36)
	page.search:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(SIDE + 24), -30)
	local pending
	page.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user or pending then return end
		pending = true
		local run = function() pending = nil; if page:IsShown() then QL.RenderQuestsPage() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
	end)
	-- tabs and sort
	page.tabs = {}
	local x = 32
	for i, tab in ipairs(TABS) do
		local b = T.ModernButton(page, 138, 32)
		b:SetPoint("TOPLEFT", x, -108)
		b.tab = tab
		b:SetScript("OnClick", function(self) QL.Set("questsTab", self.tab); selected = nil; QL.RenderQuestsPage() end)
		page.tabs[i] = b
		x = x + 144
	end
	page.sorts = {}
	local sx = -(SIDE + 24)
	for i = #SORTS, 1, -1 do
		local b = T.ModernButton(page, i == 1 and 96 or 78, 30)
		b:SetPoint("TOPRIGHT", page, "TOPRIGHT", sx, -109)
		sx = sx - ((i == 1 and 96 or 78) + 6)
		b.mode = SORTS[i][1]
		b:SetScript("OnClick", function(self)
			-- the lit one again goes back to the tab's own order
			-- (not "x and nil or y": nil is false, so that always gave y)
			if QL.DB().questsSort == self.mode then QL.Set("questsSort", nil) else QL.Set("questsSort", self.mode) end
			QL.RenderQuestsPage()
		end)
		page.sorts[i] = b
	end
	page.sortLabel = T.Text(page, 11, C.dim)
	page.sortLabel:SetPoint("RIGHT", page.sorts[1], "LEFT", -10, 0)
	page.SIDE = SIDE
	-- the cards
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 32, -156)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 24), 16)
	page.empty = T.Text(page.list.child, 13, C.dim)
	-- the bar is laid out again when the window is resized
	if page.HookScript then page:HookScript("OnSizeChanged", function() pcall(QL.LayoutQuestsBar, page) end) end
	page.empty:SetPoint("TOPLEFT", 4, -12)
	page.empty:SetWidth(520)
	page:SetScript("OnShow", function() QL.RenderQuestsPage() end)
	page:Hide()
	f.questsView = page
	return page
end

function QL.RenderQuestsPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local db = QL.DB()
	local tab = db.questsTab or "log"
	-- a quest asked for from elsewhere (QL.Open): shown, on the tab that holds it
	local focus, serial
	if QL.WindowFocus then focus, serial = QL.WindowFocus() end -- (not `a and f()`: that keeps one value)
	if focus and (focus ~= page.lastFocus or serial ~= page.lastSerial) then
		page.lastFocus, page.lastSerial = focus, serial
		selected = focus
		page.focusPick = focus
		page.search:SetText("")
		tab = (ctx.log and ctx.log[focus]) and "log" or "all"
		db.questsTab = tab
	end
	local data = QL.QuestsPageData(ctx, tab, db.questsSort, page.search:GetText())
	page.title:SetText(L("Quests"))
	local area = QL.PlayerZone and QL.PlayerZone()
	local who = {}
	local zoneName = area and QL.AreaName and QL.AreaName(area)
	if zoneName then who[#who + 1] = zoneName end
	if ctx.level then who[#who + 1] = L("Lv %d"):format(ctx.level) end
	page.sub:SetText(table.concat(who, "  ·  "))
	page.search:SetPlaceholder(L("Search quests..."))
	page.search.hint:SetShown((page.search:GetText() or "") == "")
	for _, b in ipairs(page.tabs) do
		b:SetLabel(L(TAB_LABEL[b.tab]) .. "  " .. (data.counts[b.tab] or 0))
		b:SetActive(not data.searching and b.tab == tab)
	end
	page.sortLabel:SetText(L("Sort:"))
	for _, b in ipairs(page.sorts) do
		for _, s in ipairs(SORTS) do if s[1] == b.mode then b:SetLabel(L(s[2])) end end
		b:SetActive(db.questsSort == b.mode)
	end
	pcall(QL.LayoutQuestsBar, page)
	-- keep the pick if it is in the list, else the first
	local found
	for _, r in ipairs(data.rows) do if r.id == selected then found = true end end
	-- (a quest asked for from elsewhere keeps its detail even when no tab lists it)
	if not found and not (selected and selected == page.focusPick) then selected = data.rows[1] and data.rows[1].id or nil end
	for i, q in ipairs(data.rows) do
		local r = page.rows[i] or newRow(i)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
		QL.QuestCardFill(r, q, ctx, q.id == selected)
		r:Show()
	end
	for i = #data.rows + 1, #page.rows do page.rows[i]:Hide(); page.rows[i].questId = nil end
	page.empty:SetShown(#data.rows == 0)
	if #data.rows == 0 then
		page.empty:SetText(data.searching and L("Nothing found.") or L("No quests here right now."))
	end
	page.list:SetContentHeight(#data.rows * (ROW_H + ROW_GAP) + 8)
	if selected then showDetail(selected) elseif page.inspector.Clear then page.inspector:Clear(L("Pick a quest"), L("Its details show here.")) end
end
