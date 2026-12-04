-- Region: one region's page in the new interface (setting newUI; opened by Home's "Open region"/"Start", a
-- zone link in the plan, `QL.OpenZoneMap`). The old Zones page remains for the classic window.
--   QL.RegionPageData(ctx, area, tab, recommended) -> { counts = { open, later, done }, rows }   pure
--   QL.BuildRegionPage(f, left, top) / QL.RenderRegionPage()
-- Layout (the idea is Polestar's guide page: GPL, idea only): the region's map faded behind the title,
-- tabs (To take / Later / Done / Map), quest cards in the Quests page's look, the quest's details on the right.
-- The Map tab shows the zone map with its pins (ZoneMap.lua); a pin click picks that quest here.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local SIDE = 344
local HERO_H = 150
local ROW_H, ROW_GAP = 66, 8
local TABS = { "open", "later", "done", "map" }
local TAB_LABEL = { open = "To take", later = "Later", done = "Done", map = "Map" }
local OPEN = { ready = 1, active = 2, available = 3 }
local LATER = { toolow = true, locked = true }

-- the data -----------------------------------------------------------------------------------------

function QL.RegionPageData(ctx, area, tab, recommended)
	ctx = ctx or QL.Context()
	local lists = { open = {}, later = {}, done = {} }
	for _, row in ipairs(QL.ZoneQuestRows and QL.ZoneQuestRows(area, ctx) or {}) do
		local e = { id = row.id, status = row.status, level = row.level or (QL.QuestLevel and QL.QuestLevel(row.id)),
			xp = (QL.QuestXPAt and QL.QuestXPAt(row.id, ctx.level)) or nil }
		if OPEN[row.status] then lists.open[#lists.open + 1] = e
		elseif LATER[row.status] then lists.later[#lists.later + 1] = e
		else lists.done[#lists.done + 1] = e end
	end
	-- open: ready first, then in the log, then the rest by XP; a suggestion from Home leads
	local rank = {}
	for i, id in ipairs(recommended or {}) do rank[id] = i end
	table.sort(lists.open, function(a, b)
		local ra, rb = rank[a.id], rank[b.id]
		if ra or rb then
			if ra and rb then return ra < rb end
			return ra ~= nil
		end
		if a.status ~= b.status then return OPEN[a.status] < OPEN[b.status] end
		if (a.xp or -1) ~= (b.xp or -1) then return (a.xp or -1) > (b.xp or -1) end
		return a.id < b.id
	end)
	local function byLevel(a, b)
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
		return a.id < b.id
	end
	table.sort(lists.later, byLevel)
	table.sort(lists.done, byLevel)
	local data = { counts = { open = #lists.open, later = #lists.later, done = #lists.done }, rows = {} }
	data.suggested = rank
	for i, r in ipairs(lists[tab] or {}) do data.rows[i] = r end
	return data
end

-- the page ------------------------------------------------------------------------------------------

local page, selected

local function pickQuest(id, point)
	selected = id
	if point and QL.SetArrowTarget and not (QL.RouteActive and QL.RouteActive()) then pcall(QL.SetArrowTarget, id) end
	if page and page:IsShown() then QL.RenderRegionPage() end
end
QL.RegionPageSelect = pickQuest

function QL.BuildRegionPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	page.rows = {}
	-- the map behind the title, fading into the page
	page.hero = QL.MapPicture and QL.MapPicture(page)
	if page.hero then
		page.hero.frame:SetPoint("TOPLEFT", 0, 0)
		page.hero.frame:SetFrameLevel(base + 1)
		page.hero.frame:SetAlpha(0.45)
	end
	page.fade = CreateFrame("Frame", nil, page)
	page.fade:SetPoint("TOPLEFT", 0, 0); page.fade:SetPoint("TOPRIGHT", -SIDE, 0)
	page.fade:SetHeight(HERO_H)
	page.fade:SetFrameLevel(base + 2)
	local ft = page.fade:CreateTexture(nil, "ARTWORK")
	ft:SetAllPoints(page.fade)
	ft:SetTexture(T.WHITE)
	T.Gradient(ft, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, { C.bg[1], C.bg[2], C.bg[3], 0.35 })
	-- texts above the picture
	page.ui = CreateFrame("Frame", nil, page)
	page.ui:SetAllPoints(page)
	page.ui:SetFrameLevel(base + 4)
	page.back = T.ModernButton(page.ui, 110, 28)
	page.back:SetPoint("TOPLEFT", 32, -20)
	page.back:SetScript("OnClick", function()
		QL.DB().zonesArea = nil
		QL.ShowPage("zones") -- with no region the new window goes to Home's Browse tab
	end)
	page.title = T.Text(page.ui, 28, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -62)
	page.sub = T.Text(page.ui, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	-- the detail panel
	page.inspector = QL.Inspector.New(page)
	page.inspector.frame:SetPoint("TOPRIGHT", 0, 0)
	page.inspector.frame:SetPoint("BOTTOMRIGHT")
	page.inspector.frame:SetWidth(SIDE)
	-- tabs
	page.tabs = {}
	local x = 32
	for i, tab in ipairs(TABS) do
		local b = T.ModernButton(page, 130, 32)
		b:SetFrameLevel(base + 6)
		b:SetPoint("TOPLEFT", x, -HERO_H - 8)
		b.tab = tab
		b:SetScript("OnClick", function(self) QL.Set("regionTab", self.tab); selected = selected; QL.RenderRegionPage() end)
		page.tabs[i] = b
		x = x + 136
	end
	-- the cards, or the map
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 32, -(HERO_H + 52))
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 24), 16)
	page.list:SetFrameLevel(base + 6)
	page.empty = T.Text(page.list.child, 13, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -12)
	page.empty:SetWidth(520)
	page.holder = CreateFrame("Frame", nil, page)
	page.holder:SetPoint("TOPLEFT", 32, -(HERO_H + 52))
	page.holder:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 24), 16)
	page.holder:SetFrameLevel(base + 6)
	page.holder:Hide()
	page.map = QL.ZoneMap and QL.ZoneMap.New and QL.ZoneMap.New(page.holder) or nil
	page:SetScript("OnShow", function() QL.RenderRegionPage() end)
	page:Hide()
	f.regionView = page
	return page
end

local function showDetail(id)
	if not (page and page.inspector) then return end
	if not id then
		if page.inspector.Clear then page.inspector:Clear(L("Pick a quest"), L("Its details show here.")) end
		return
	end
	local ok, chain = pcall(QL.BuildChain, id, QL.Context())
	page.inspector:Show(id, ok and chain or nil)
end

function QL.RenderRegionPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local db = QL.DB()
	local area = db.zonesArea
	if type(area) ~= "number" then return end
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local tab = db.regionTab
	if tab ~= "later" and tab ~= "done" and tab ~= "map" then tab = "open" end
	-- a new region: its own pick; a suggestion from Home leads the list
	local zs = QL.WindowZonesPage and QL.WindowZonesPage()
	local recommended = zs and zs.recommendedArea == area and zs.recommendedQuests or nil
	if page.area ~= area then
		page.area = area
		selected = nil
		if page.hero then page.hero.area = nil end
	end
	-- a quest asked for from elsewhere (a pin click, QL.Open): picked
	local focus = QL.WindowFocus and QL.WindowFocus()
	if focus and focus ~= page.lastFocus then page.lastFocus = focus; selected = focus end
	local data = QL.RegionPageData(ctx, area, tab, recommended)
	local z
	for _, e in ipairs(QL.ZoneOverview and QL.ZoneOverview(ctx) or {}) do if e.area == area then z = e; break end end
	local name = z and z.name or (QL.AreaName and QL.AreaName(area)) or ("#" .. area)
	page.back:SetLabel("‹  " .. L("Browse"))
	page.title:SetText(name)
	local bits = {}
	if z and z.minLevel then
		bits[#bits + 1] = z.minLevel == z.maxLevel and L("Lv %d"):format(z.minLevel) or L("Lv %d–%d"):format(z.minLevel, z.maxLevel)
	end
	if z then
		bits[#bits + 1] = L("%d/%d done"):format(z.done, z.total)
		bits[#bits + 1] = L("%d to take"):format(z.available)
	end
	page.sub:SetText(table.concat(bits, "  ·  "))
	-- the picture behind the title
	if page.hero then
		local pw = page:GetWidth()
		if type(pw) ~= "number" or pw <= 0 then pw = 1000 end
		page.hero:Set(area, math.max(300, pw - SIDE), HERO_H)
	end
	for _, b in ipairs(page.tabs) do
		local n = data.counts[b.tab]
		b:SetLabel(L(TAB_LABEL[b.tab]) .. (n and ("  " .. n) or ""))
		b:SetActive(b.tab == tab)
	end
	-- the map tab
	local showMap = tab == "map" and page.map ~= nil
	page.holder:SetShown(showMap)
	page.list:SetShown(not showMap)
	if showMap then
		page.map:Show(area, ctx, selected, false)
	elseif page.map then
		page.map:Hide()
	end
	-- the cards
	local found
	for _, r in ipairs(data.rows) do if r.id == selected then found = true end end
	if not found and not showMap and tab ~= "map" then selected = data.rows[1] and data.rows[1].id or nil end
	for i, q in ipairs(data.rows) do
		local r = page.rows[i]
		if not r then
			r = QL.QuestCardNew(page.list.child, function(id) QL.RegionPageSelect(id, true) end)
			page.rows[i] = r
		end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
		QL.QuestCardFill(r, q, ctx, q.id == selected)
		-- a suggestion from Home says so
		if data.suggested[q.id] then r.pill:SetText(L("Suggested"), C.accent) end
		r:Show()
	end
	for i = #data.rows + 1, #page.rows do page.rows[i]:Hide(); page.rows[i].questId = nil end
	page.empty:SetShown(not showMap and #data.rows == 0)
	if #data.rows == 0 then
		page.empty:SetText(tab == "open" and L("No quests to take here right now.") or L("No quests here right now."))
	end
	page.list:SetContentHeight(#data.rows * (ROW_H + ROW_GAP) + 8)
	showDetail(selected)
end
