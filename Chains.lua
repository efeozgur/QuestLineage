-- Chains: the chain list of the new interface (setting newUI). It replaces the sidebar lists of the Chains and Class
-- pages with one panel: a switch between "This zone" and "My class", a search box, XP / Lv / Near sorting and a card
-- per chain (name, levels, progress, XP, state). The chain tree, its info bar and the quest's details stay where
-- they are in the window (main area and detail panel): a click on a card opens the chain there.
--   QL.ChainsPageData(ctx, scope, sort, query) -> { rows = { { entry, progress, xp, level, key } }, open, quests }   pure
--   QL.BuildChainsPage(f, left, top, width) / QL.RenderChainsPage()
-- Settings: chainsScope (zone | class), sortChains (xp | level | distance | nil).

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local ROW_H, ROW_GAP = 78, 8
local SCOPES = { { "zone", "This zone" }, { "class", "My class" } }
local SORTS = { { "xp", "XP" }, { "level", "Lv" }, { "distance", "Near" } }
local STATE = {
	active    = { "In progress", "active" },
	available = { "Available", "available" },
	toolow    = { "Level too low", "toolow" },
	locked    = { "Locked", "locked" },
	done      = { "Already done", "done" },
}

-- the data -----------------------------------------------------------------------------------------

function QL.ChainsPageData(ctx, scope, sort, query)
	ctx = ctx or QL.Context()
	local entries = {}
	if scope == "class" then
		entries = QL.ClassChains and QL.ClassChains(ctx) or {}
	else
		local area = QL.PlayerZone and QL.PlayerZone()
		entries = area and QL.ZoneChains and QL.ZoneChains(area, ctx) or {}
	end
	local order = QL.CHAIN_STATE_ORDER or {}
	local rows = {}
	for _, e in ipairs(entries) do
		local p = QL.ChainProgress(e, ctx)
		rows[#rows + 1] = { entry = e, progress = p, level = e.minLevel }
	end
	local data = { open = 0, quests = 0 }
	for _, r in ipairs(rows) do
		if r.progress.state ~= "done" then data.open = data.open + 1 end
		data.quests = data.quests + (r.entry.size or 0)
	end
	-- a search: a chain matches when one of its quests does
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if query ~= "" then
		local kept = {}
		for _, r in ipairs(rows) do
			for _, id in ipairs(r.entry.ids or {}) do
				if tostring(QL.QuestTitle(id) or ""):lower():find(query, 1, true) then kept[#kept + 1] = r; break end
			end
		end
		rows = kept
	end
	-- the sort keys, taken once
	for _, r in ipairs(rows) do
		if sort == "xp" then r.key = -(QL.ChainXP(r.entry.ids, ctx).remaining or 0)
		elseif sort == "level" then r.key = r.entry.minLevel
		elseif sort == "distance" then r.key = QL.QuestDistance and QL.QuestDistance(r.progress.focus, ctx) or nil end
	end
	table.sort(rows, function(a, b)
		local sa, sb = order[a.progress.state] or 9, order[b.progress.state] or 9
		-- finished chains stay at the end whatever the sort
		if (a.progress.state == "done") ~= (b.progress.state == "done") then return b.progress.state == "done" end
		if sort and a.key ~= b.key then
			if a.key == nil then return false end
			if b.key == nil then return true end
			return a.key < b.key
		end
		if sa ~= sb then return sa < sb end
		local la, lb = a.entry.minLevel or 0, b.entry.minLevel or 0
		if la ~= lb then return la < lb end
		return a.entry.head < b.entry.head
	end)
	data.rows = rows
	return data
end

-- the panel ------------------------------------------------------------------------------------------

local page
local query = ""

local function rgb(c, a) return c[1], c[2], c[3], a or 1 end

local function newRow()
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.line, 10)
	r.title = T.Text(r, 14, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 14, -12)
	r.title:SetPoint("RIGHT", r, "RIGHT", -92, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.pill = T.Pill(r)
	r.pill:SetPoint("TOPRIGHT", -10, -10)
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 14, -34)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r.bar = T.Bar(r, 3)
	r.bar:SetPoint("BOTTOMLEFT", 14, 12)
	r.bar:SetPoint("BOTTOMRIGHT", -14, 12)
	r:SetScript("OnEnter", function(self) if not self.selected then self.face:SetFill(C.cardHover) end end)
	r:SetScript("OnLeave", function(self) if not self.selected then self.face:SetFill(C.card) end end)
	r:SetScript("OnClick", function(self)
		local p = self.progress
		if not p then return end
		-- the chain opens in the main area; the arrow follows its open quest (not while a route runs)
		if QL.Open then QL.Open(p.focus) end
		if p.state ~= "done" and QL.SetArrowTarget and not (QL.RouteActive and QL.RouteActive()) then pcall(QL.SetArrowTarget, p.focus) end
	end)
	page.rows[#page.rows + 1] = r
	return r
end

function QL.BuildChainsPage(f, left, top, width)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMLEFT", left, 0)
	page:SetWidth(width or 292)
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local edge = page:CreateTexture(nil, "ARTWORK")
	edge:SetTexture(T.WHITE)
	edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT"); edge:SetWidth(1)
	T.Color(edge, C.line)
	page.rows = {}
	page.title = T.Text(page, 22, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 16, -16)
	page.sub = T.Text(page, 12, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
	page.sub:SetPoint("RIGHT", page, "RIGHT", -12, 0)
	page.sub:SetJustifyH("LEFT")
	-- the scope: this zone's chains or the class's
	page.scopes = {}
	local half = math.floor(((width or 292) - 32 - 6) / 2)
	for i, s in ipairs(SCOPES) do
		local b = T.ModernButton(page, half, 28)
		b:SetPoint("TOPLEFT", 16 + (i - 1) * (half + 6), -72)
		b.key = s[1]
		b.text = s[2]
		b:SetScript("OnClick", function(self) QL.Set("chainsScope", self.key); QL.RenderWindow(false) end)
		page.scopes[i] = b
	end
	page.search = T.Input(page, (width or 292) - 32, 32)
	page.search:SetPoint("TOPLEFT", 16, -108)
	local pending
	page.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user then return end
		query = self:GetText() or ""
		if pending then return end
		pending = true
		local run = function() pending = nil; if page:IsShown() then QL.RenderChainsPage() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
	end)
	page.sorts = {}
	local sx = -16
	for i = #SORTS, 1, -1 do
		local b = T.ModernButton(page, 56, 26)
		b:SetPoint("TOPRIGHT", sx, -148)
		sx = sx - 60
		b.mode = SORTS[i][1]
		b.text = SORTS[i][2]
		b:SetScript("OnClick", function(self)
			-- a click on the lit one goes back to the page's own order
			local cur = QL.DB().sortChains
			if cur == self.mode then QL.Set("sortChains", nil) else QL.Set("sortChains", self.mode) end
			QL.RenderChainsPage()
		end)
		page.sorts[i] = b
	end
	page.sortLabel = T.Text(page, 11, C.dim)
	page.sortLabel:SetPoint("TOPLEFT", 18, -154)
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 12, -184)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -6, 12)
	page.empty = T.Text(page.list.child, 12, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -10)
	page.empty:SetWidth((width or 292) - 40)
	page.empty:SetJustifyH("LEFT")
	page:Hide()
	f.chainsView = page
	return page
end

function QL.RenderChainsPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local db = QL.DB()
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local ctx = QL.Context()
	local scope = db.chainsScope == "class" and "class" or "zone"
	local sort = db.sortChains
	if sort ~= "xp" and sort ~= "level" and sort ~= "distance" then sort = nil end
	local data = QL.ChainsPageData(ctx, scope, sort, query)
	page.title:SetText(L("Chains"))
	if scope == "class" then
		local info = QL.PlayerClass and QL.PlayerClass()
		page.sub:SetText((info and info.name or L("My class")) .. "  ·  " .. L("%d chains · %d open · %d quests"):format(#data.rows, data.open, data.quests))
	else
		local _, _, name = QL.PlayerZone()
		page.sub:SetText((name or L("Unknown zone")) .. "  ·  " .. L("%d chains · %d open · %d quests"):format(#data.rows, data.open, data.quests))
	end
	for _, b in ipairs(page.scopes) do b:SetLabel(L(b.text)); b:SetActive(b.key == scope) end
	page.search:SetPlaceholder(L("Filter chains by quest name"))
	page.search.hint:SetShown((page.search:GetText() or "") == "")
	page.sortLabel:SetText(L("Sort:"))
	for _, b in ipairs(page.sorts) do b:SetLabel(L(b.text)); b:SetActive(sort == b.mode) end
	-- the chain on show in the main area is marked
	local focus = QL.WindowFocus and QL.WindowFocus()
	for i, row in ipairs(data.rows) do
		local r = page.rows[i] or newRow()
		local e, p = row.entry, row.progress
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetPoint("RIGHT", page.list, "RIGHT", -8, 0)
		r.progress = p
		local on = false
		if focus then for _, id in ipairs(e.ids or {}) do if id == focus then on = true; break end end end
		r.selected = on
		r.face:SetFill(on and C.cardHover or C.card)
		r.face:SetLine(on and C.accent or C.line)
		r.title:SetText(QL.QuestTitle(e.head))
		r.title:SetTextColor(rgb(p.state == "done" and C.muted or C.text))
		local bits = {}
		if e.minLevel then
			bits[#bits + 1] = (e.minLevel == e.maxLevel) and L("Lv %d"):format(e.minLevel) or L("Lv %d–%d"):format(e.minLevel, e.maxLevel)
		end
		local dungeons = 0
		for _, id in ipairs(e.ids or {}) do if QL.QuestDungeon and QL.QuestDungeon(id) then dungeons = dungeons + 1 end end
		if dungeons > 0 then bits[#bits + 1] = L("Dungeon") .. (dungeons > 1 and (" ×" .. dungeons) or "") end
		bits[#bits + 1] = L("%d/%d done"):format(p.done, p.total)
		local xp = QL.ChainXP(e.ids, ctx)
		if p.state ~= "done" and xp.remaining > 0 then bits[#bits + 1] = "+" .. QL.XPText(xp.remaining) end
		r.sub:SetText(table.concat(bits, "  ·  "))
		local st = STATE[p.state] or STATE.locked
		r.pill:SetText(L(st[1]), T.STATUS[st[2]])
		r.bar:SetValue(p.total > 0 and p.done / p.total or 0, p.state == "done" and T.STATUS.done or nil)
		r:Show()
	end
	for i = #data.rows + 1, #page.rows do page.rows[i]:Hide(); page.rows[i].progress = nil end
	page.empty:SetShown(#data.rows == 0)
	if #data.rows == 0 then
		page.empty:SetText(query ~= "" and L("Nothing found.") or (scope == "class" and L("No class quests found for your class.") or L("No quest chains in this zone.")))
	end
	page.list:SetContentHeight(#data.rows * (ROW_H + ROW_GAP) + 8)
end
