-- Home: the new interface's first page (setting newUI; the main window's flat rail starts here).
--   QL.HomeData(ctx)         pure: { level, class, zone, active, next, others }
--   QL.HomeCategories(ctx)   pure: { byCat = { level, all, started, finished, fav }, byArea } (region entries)
--   QL.HomeRegions(ctx, cat, query)  one category's entries, filtered by name
--   QL.BuildHome(f, left, top) / QL.RenderHome()   the page
-- The page has three columns: a category column (search + counted categories), the middle (title, tabs
-- Home / Browse / Current / Recent, cards and rows) and a detail panel for the picked region with its
-- map as a faded header. What it says comes from the plan's own functions (QL.StepModel for the route,
-- QL.SuggestRegions and QL.ZoneOverview for the regions); an estimate says so and an unknown XP is
-- marked "+?", as everywhere else. The layout idea is Polestar's Guides tab (GPL: idea only, nothing
-- copied); the look is the new interface's own (Theme.lua "modern": deep navy, rounded cards, gold).
-- Settings: homeTab, homeCat, homeFavorites (area -> true), homeRecent (areas, latest first, 8).

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local PANEL_W = 400    -- the detail panel
local CAT_W = 230      -- the category column
local CAT_MIN_PAGE = 1150 -- below this page width the category column is left out
local OTHERS_MAX = 3
local HERO_H = 190     -- the panel's map header
local RECENT_MAX = 8

local CATS = { "level", "all", "started", "finished", "fav" }
local CAT_LABEL = { level = "For your level", all = "All regions", started = "Started", finished = "Finished", fav = "Favourites" }
local TABS = { "home", "browse", "current", "recent" }
local TAB_LABEL = { home = "Home", browse = "Browse", current = "Current", recent = "Recent" }

-- the data -----------------------------------------------------------------------------------------

local function areaName(area) return QL.AreaName and QL.AreaName(area) or ("#" .. tostring(area)) end

-- a region entry from the zone overview: what the zone holds for this character
local function fromOverview(e)
	return {
		area = e.area, name = e.name or areaName(e.area), lo = e.minLevel, hi = e.maxLevel,
		total = e.total or 0, done = e.done or 0, active = e.active or 0, available = e.available or 0,
		percent = e.percent or 0, xp = e.xp or 0, xpMissing = e.xpMissing or 0,
	}
end

local function favorites()
	local db = QL.DB()
	if type(db.homeFavorites) ~= "table" then db.homeFavorites = {} end
	return db.homeFavorites
end

function QL.HomeIsFavourite(area) return favorites()[area] == true end

function QL.HomeToggleFavourite(area)
	local fav = favorites()
	if fav[area] then fav[area] = nil else fav[area] = true end
	return fav[area] == true
end

-- the regions opened last, latest first
function QL.HomeRemember(area)
	if type(area) ~= "number" then return end
	local db = QL.DB()
	local list = {}
	for _, a in ipairs(type(db.homeRecent) == "table" and db.homeRecent or {}) do
		if a ~= area and #list < RECENT_MAX - 1 then list[#list + 1] = a end
	end
	table.insert(list, 1, area)
	db.homeRecent = list
end

function QL.HomeCategories(ctx)
	ctx = ctx or QL.Context()
	local byArea, all = {}, {}
	for _, e in ipairs(QL.ZoneOverview and QL.ZoneOverview(ctx) or {}) do
		local r = fromOverview(e)
		byArea[r.area] = r
		all[#all + 1] = r
	end
	table.sort(all, function(a, b)
		if (a.lo or 0) ~= (b.lo or 0) then return (a.lo or 0) < (b.lo or 0) end
		return tostring(a.name) < tostring(b.name)
	end)
	-- the regions that fit your level (the planner's suggestion order): their nearby quests lead
	local level = {}
	local suggested = QL.SuggestRegions and ctx.classFlag and QL.SuggestRegions(ctx) or {}
	for _, s in ipairs(suggested) do
		local base = byArea[s.area] or fromOverview({ area = s.area })
		local r = {}
		for k, v in pairs(base) do r[k] = v end
		r.suggested, r.here, r.quests = true, s.here, s.quests
		r.lo, r.hi, r.xp, r.xpMissing = s.lo or r.lo, s.hi or r.hi, s.xp or r.xp, s.xpMissing or r.xpMissing
		r.count = #(s.quests or {})
		level[#level + 1] = r
		byArea[s.area] = r
	end
	local started, finished, fav = {}, {}, {}
	local favs = favorites()
	for _, r in ipairs(all) do
		if r.total > 0 and r.done >= r.total then finished[#finished + 1] = r
		elseif r.active > 0 or r.done > 0 then started[#started + 1] = r end
		if favs[r.area] then fav[#fav + 1] = r end
	end
	return { byCat = { level = level, all = all, started = started, finished = finished, fav = fav }, byArea = byArea }
end

function QL.HomeRegions(ctx, cat, query, cats)
	cats = cats or QL.HomeCategories(ctx)
	local list = cats.byCat[cat] or {}
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if query == "" then return list end
	local out = {}
	for _, r in ipairs(list) do
		if tostring(r.name or areaName(r.area)):lower():find(query, 1, true) then out[#out + 1] = r end
	end
	return out
end

function QL.HomeData(ctx)
	ctx = ctx or QL.Context()
	local data = { level = tonumber(ctx.level) }
	local cls = QL.PlayerClass and QL.PlayerClass()
	data.class = cls and cls.name or nil
	local area = QL.PlayerZone and QL.PlayerZone()
	data.zone = area and QL.AreaName and QL.AreaName(area) or nil
	-- the running route: where it stands
	local model = QL.StepModel and QL.StepModel(ctx)
	if model and not model.idle and model.stop then
		data.active = {
			title = model.title, index = model.current, total = model.total,
			person = model.stop.person, zone = model.stop.zone, known = model.stop.known,
			fraction = model.progress and model.progress.fraction or 0,
		}
	end
	-- regions that fit your level: the first is the suggestion, the next ones are listed
	local regions = QL.SuggestRegions and ctx.classFlag and QL.SuggestRegions(ctx) or {}
	data.next = regions[1]
	data.others = {}
	for i = 2, math.min(#regions, OTHERS_MAX + 1) do data.others[#data.others + 1] = regions[i] end
	return data
end

-- "12 nearby quests · Lv 28-31 · 8,850 XP": what a region rests on, in the page's words
local function regionLine(s)
	local bits = { L("%d nearby quests"):format(#s.quests) }
	if s.lo then bits[#bits + 1] = s.lo == s.hi and L("Lv %d"):format(s.lo) or L("Lv %d–%d"):format(s.lo, s.hi) end
	if (s.xp or 0) > 0 then bits[#bits + 1] = QL.XPText(s.xp) .. ((s.xpMissing or 0) > 0 and " +?" or "") end
	return table.concat(bits, "  ·  ")
end
QL.HomeRegionLine = regionLine

local function levelText(r)
	if not r.lo then return nil end
	return r.lo == r.hi and L("Lv %d"):format(r.lo) or L("Lv %d–%d"):format(r.lo, r.hi)
end

local function xpText(r)
	if (r.xp or 0) <= 0 then return nil end
	return QL.XPText(r.xp) .. ((r.xpMissing or 0) > 0 and " +?" or "")
end

-- the page ------------------------------------------------------------------------------------------

local page
local query = ""

local function rgb(c, a) return c[1], c[2], c[3], a or 1 end

-- a card with a faded map behind its text: c.pic (the map), c.ui (the layer for texts and buttons)
local function card(parent, h, withMap)
	local T, C = QL.Theme, QL.Theme.C
	local c = CreateFrame("Button", nil, parent)
	c:SetHeight(h)
	c.face = T.RoundCard(c, C.card, C.line, 10)
	local base = c:GetFrameLevel() or 1
	if withMap and QL.MapPicture then
		c.pic = QL.MapPicture(c)
		c.pic.frame:SetFrameLevel(base + 1)
		c.pic.frame:SetPoint("TOPLEFT", 3, -3)
		c.pic.frame:SetAlpha(0.26)
	end
	c.ui = CreateFrame("Frame", nil, c)
	c.ui:SetAllPoints(c)
	c.ui:SetFrameLevel(base + 3)
	c.kicker = T.Text(c.ui, 10, C.accent, nil, true)
	c.title = T.Text(c.ui, 19, C.text, nil, true)
	c.line = T.Text(c.ui, 12, C.muted)
	return c
end

local pick, openRegion, render

function openRegion(r)
	if not r then return end
	QL.HomeRemember(r.area)
	if QL.OpenRecommendedZone then QL.OpenRecommendedZone({ area = r.area, quests = r.quests or {} }) end
end

local function setTab(tab)
	QL.Set("homeTab", tab)
	render()
end

function QL.BuildHome(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	-- a soft light at the top of the page
	local glow = page:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(T.WHITE)
	glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT")
	glow:SetHeight(190)
	T.Gradient(glow, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, C.heroTop)

	-- the category column
	local cat = CreateFrame("Frame", nil, page)
	cat:SetPoint("TOPLEFT", 0, 0); cat:SetPoint("BOTTOMLEFT", 0, 0)
	cat:SetWidth(CAT_W)
	cat:SetFrameLevel(base + 2)
	T.Fill(cat, { C.bg[1] * 0.8, C.bg[2] * 0.8, C.bg[3] * 0.8, 1 })
	local edge = cat:CreateTexture(nil, "ARTWORK")
	edge:SetTexture(T.WHITE)
	edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT"); edge:SetWidth(1)
	T.Color(edge, C.line)
	page.cat = cat
	cat.search = T.Input(cat, CAT_W - 32, 32)
	cat.search:SetPoint("TOPLEFT", 16, -28)
	cat.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user then return end
		query = self:GetText() or ""
		if #query > 0 and (QL.DB().homeTab or "home") == "home" then QL.Set("homeTab", "browse") end
		render()
	end)
	cat.rows = {}
	for i, key in ipairs(CATS) do
		local b = CreateFrame("Button", nil, cat)
		b:SetPoint("TOPLEFT", 8, -(84 + (i - 1) * 40))
		b:SetPoint("TOPRIGHT", -8, -(84 + (i - 1) * 40))
		b:SetHeight(36)
		b.key = key
		b.face = T.RoundCard(b, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 8)
		b.name = T.Text(b, 13, C.text)
		b.name:SetPoint("LEFT", 16, 0)
		b.count = T.Text(b, 12, C.muted)
		b.count:SetPoint("RIGHT", -16, 0)
		b:SetScript("OnEnter", function(self) if not self.on then self.face:SetFill(C.card) end end)
		b:SetScript("OnLeave", function(self) if not self.on then self.face:SetFill({ 0, 0, 0, 0 }) end end)
		b:SetScript("OnClick", function(self) QL.Set("homeCat", self.key); QL.Set("homeTab", "browse"); render() end)
		cat.rows[i] = b
	end

	-- the middle: title, tabs, the scrolling content
	page.title = T.Text(page, 28, C.text, nil, true)
	page.sub = T.Text(page, 13, C.muted)
	page.tabs = {}
	for i, key in ipairs(TABS) do
		local b = CreateFrame("Button", nil, page)
		b:SetHeight(26)
		b.key = key
		b.text = T.Text(b, 13, C.muted)
		b.text:SetPoint("LEFT", 0, 0)
		b.line = b:CreateTexture(nil, "ARTWORK")
		b.line:SetTexture(T.WHITE)
		b.line:SetPoint("BOTTOMLEFT", 0, 0); b.line:SetPoint("BOTTOMRIGHT", 0, 0); b.line:SetHeight(2)
		T.Color(b.line, C.accent)
		b:SetScript("OnClick", function(self) setTab(self.key) end)
		page.tabs[i] = b
	end
	page.rule = page:CreateTexture(nil, "ARTWORK")
	page.rule:SetTexture(T.WHITE)
	page.rule:SetHeight(1)
	T.Color(page.rule, C.line)
	page.list = T.Scroll(page)
	local child = page.list.child

	-- the running route
	page.active = card(child, 130, true)
	local a = page.active
	a.kicker:SetPoint("TOPLEFT", 22, -18)
	a.title:SetPoint("TOPLEFT", 22, -36)
	a.line:SetPoint("TOPLEFT", 22, -70)
	a.bar = T.Bar(a.ui, 4)
	a.bar:SetPoint("BOTTOMLEFT", 22, 24)
	a.percent = T.Text(a.ui, 11, C.text, nil, true)
	a.go = T.ModernButton(a.ui, 96, 34, true)
	a.go:SetPoint("BOTTOMRIGHT", -52, 14)
	a.go:SetScript("OnClick", function(self) if self.action then self.action() end end)
	a.bar:SetPoint("BOTTOMRIGHT", a.go, "BOTTOMLEFT", -64, 10)
	a.percent:SetPoint("LEFT", a.bar, "RIGHT", 12, 0)
	a.menu = T.ModernButton(a.ui, 32, 34)
	a.menu:SetLabel("...")
	a.menu:SetPoint("BOTTOMRIGHT", -14, 14)
	a.menu:SetScript("OnClick", function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end)

	-- the suggestion: a picture of the region on the left
	page.next = card(child, 132, false)
	local n = page.next
	n.thumb = QL.MapPicture and QL.MapPicture(n)
	if n.thumb then
		n.thumb.frame:SetFrameLevel((n:GetFrameLevel() or 1) + 1)
		n.thumb.frame:SetPoint("TOPLEFT", 3, -3)
	end
	n.kicker:SetPoint("TOPLEFT", 136, -18)
	n.title:SetPoint("TOPLEFT", 136, -38)
	n.line:SetPoint("TOPLEFT", 136, -70)
	n.go = T.ModernButton(n.ui, 96, 34, true)
	n.go:SetPoint("BOTTOMRIGHT", -16, 14)
	n.go:SetScript("OnClick", function(self) if self.action then self.action() end end)
	n:SetScript("OnClick", function(self) if self.region then pick(self.region) end end)

	page.othersHead = T.Text(child, 11, C.dim)
	page.empty = T.Text(child, 13, C.dim)
	page.empty:SetWidth(460)
	page.empty:SetJustifyH("LEFT")
	page.rowsPool = {}

	-- the detail panel
	local d = CreateFrame("Frame", nil, page)
	d:SetPoint("TOPRIGHT", 0, 0); d:SetPoint("BOTTOMRIGHT", 0, 0)
	d:SetWidth(PANEL_W)
	d:SetFrameLevel(base + 2)
	T.Fill(d, { C.card[1] * 0.85, C.card[2] * 0.85, C.card[3] * 0.85, 1 })
	local dedge = d:CreateTexture(nil, "ARTWORK")
	dedge:SetTexture(T.WHITE)
	dedge:SetPoint("TOPLEFT"); dedge:SetPoint("BOTTOMLEFT"); dedge:SetWidth(1)
	T.Color(dedge, C.line)
	d.pic = QL.MapPicture and QL.MapPicture(d)
	if d.pic then
		d.pic.frame:SetPoint("TOPLEFT", 1, 0)
		d.pic.frame:SetFrameLevel(base + 3)
		d.pic.frame:SetAlpha(0.6)
	end
	-- the map fades into the panel
	d.fade = CreateFrame("Frame", nil, d)
	d.fade:SetPoint("TOPLEFT", 1, 0); d.fade:SetPoint("TOPRIGHT", 0, 0)
	d.fade:SetHeight(HERO_H)
	d.fade:SetFrameLevel(base + 4)
	local ft = d.fade:CreateTexture(nil, "ARTWORK")
	ft:SetAllPoints(d.fade)
	ft:SetTexture(T.WHITE)
	local pc = { C.card[1] * 0.85, C.card[2] * 0.85, C.card[3] * 0.85 }
	T.Gradient(ft, "VERTICAL", { pc[1], pc[2], pc[3], 1 }, { pc[1], pc[2], pc[3], 0.05 })
	d.ui = CreateFrame("Frame", nil, d)
	d.ui:SetAllPoints(d)
	d.ui:SetFrameLevel(base + 6)
	d.name = T.Text(d.ui, 22, C.text, nil, true)
	d.name:SetPoint("TOPLEFT", 24, -(HERO_H - 52))
	d.name:SetWidth(PANEL_W - 48)
	d.name:SetJustifyH("LEFT")
	d.fav = T.ModernButton(d.ui, 96, 26)
	d.fav:SetPoint("TOPRIGHT", -16, -14)
	d.fav:SetScript("OnClick", function(self) if self.area then QL.HomeToggleFavourite(self.area); render() end end)
	d.hint = T.Text(d.ui, 12, C.accent, nil, true)
	d.hint:SetPoint("TOPLEFT", 24, -(HERO_H + 16))
	d.fit = T.Text(d.ui, 12, C.text)
	d.fit:SetPoint("TOPLEFT", 24, -(HERO_H + 36))
	d.pills = {}
	for i = 1, 3 do local p = T.Pill(d.ui); p:Hide(); d.pills[i] = p end
	d.status = T.Text(d.ui, 12, C.text)
	d.status:SetPoint("TOPLEFT", 24, -(HERO_H + 96))
	d.rule = d.ui:CreateTexture(nil, "ARTWORK")
	d.rule:SetTexture(T.WHITE)
	d.rule:SetPoint("TOPLEFT", 24, -(HERO_H + 122)); d.rule:SetPoint("TOPRIGHT", -24, -(HERO_H + 122)); d.rule:SetHeight(1)
	T.Color(d.rule, C.line)
	d.facts = {}
	for i = 1, 6 do
		local y = -(HERO_H + 138 + (i - 1) * 26)
		local k = T.Text(d.ui, 12, C.muted); k:SetPoint("TOPLEFT", 24, y)
		local v = T.Text(d.ui, 12, C.text, nil, true); v:SetPoint("TOPRIGHT", -24, y); v:SetJustifyH("RIGHT")
		d.facts[i] = { k = k, v = v }
	end
	d.about = T.Text(d.ui, 12, C.muted)
	d.about:SetPoint("TOPLEFT", 24, -(HERO_H + 138 + 6 * 26 + 12))
	d.about:SetWidth(PANEL_W - 48)
	d.about:SetJustifyH("LEFT")
	d.open = T.ModernButton(d.ui, PANEL_W - 48, 40, true)
	d.open:SetPoint("BOTTOMLEFT", 24, 70)
	d.open:SetScript("OnClick", function(self) openRegion(self.region) end)
	d.plan = T.ModernButton(d.ui, PANEL_W - 48, 36)
	d.plan:SetPoint("BOTTOMLEFT", 24, 22)
	d.plan:SetScript("OnClick", function() QL.ShowPage("adventure") end)
	page.detail = d

	page:SetScript("OnSizeChanged", function(self)
		local w = self:GetWidth()
		if type(w) == "number" and w > 0 and w ~= self.lastWidth and self:IsShown() then self.lastWidth = w; render() end
	end)
	page:Hide()
	f.homePage = page
	return page
end

-- continue the route: the steps window opened out, the main window out of the way
local function continueRoute()
	QL.Set("stepsMinimized", false)
	if QL.RefreshSteps then QL.RefreshSteps() end
	local win = rawget(_G, "QuestLineageFrame")
	if win and win.Hide then win:Hide() end
end

-- a row of the list: name left, level and what it holds right; the picked one has a gold edge
local function listRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.rowsPool[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(40)
	r.face = T.RoundCard(r, C.card, C.line, 8)
	r.name = T.Text(r, 13, C.text, nil, true)
	r.name:SetPoint("LEFT", 18, 0)
	r.info = T.Text(r, 11, C.muted)
	r.info:SetPoint("RIGHT", -18, 0)
	r.info:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self) self.face:SetFill(C.cardHover) end)
	r:SetScript("OnLeave", function(self) self.face:SetFill(C.card) end)
	r:SetScript("OnClick", function(self) if self.region then pick(self.region) end end)
	page.rowsPool[i] = r
	return r
end

local function fillRows(list, y, w, pickedArea)
	local C = QL.Theme.C
	for _, r in ipairs(page.rowsPool) do r:Hide() end
	for i, region in ipairs(list) do
		local r = listRow(i)
		r.region = region
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		r:SetWidth(w)
		r.name:SetText(region.name or areaName(region.area))
		local bits = {}
		if region.count then bits[#bits + 1] = L("%d nearby quests"):format(region.count) end
		bits[#bits + 1] = levelText(region)
		bits[#bits + 1] = xpText(region)
		if not region.count and (region.percent or 0) > 0 then bits[#bits + 1] = ("%d%%"):format(region.percent) end
		r.info:SetText(table.concat(bits, "  ·  "))
		r.face:SetLine(region.area == pickedArea and C.accent or C.line)
		r:Show()
		y = y + 46
	end
	return y
end

local function fillPanel(d, r, ctx)
	local C = QL.Theme.C
	for _, p in ipairs(d.pills) do p:Hide() end
	for _, f in ipairs(d.facts) do f.k:SetText(""); f.v:SetText("") end
	d.region, d.open.region, d.fav.area = r, r, r and r.area or nil
	if not r then
		if d.pic then d.pic:Set(nil) end
		d.name:SetText(L("Nothing suggested yet"))
		d.hint:SetText(""); d.fit:SetText(""); d.status:SetText(""); d.about:SetText("")
		d.fav:Hide(); d.open:Hide()
		d.plan:SetLabel(L("Plan a guide"))
		return
	end
	if d.pic then d.pic:Set(r.area, PANEL_W - 1, HERO_H) end
	d.name:SetText(r.name or areaName(r.area))
	d.fav:Show()
	d.fav:SetLabel(QL.HomeIsFavourite(r.area) and L("Favourited") or L("Favourite"))
	d.fav:SetActive(QL.HomeIsFavourite(r.area))
	d.open:Show()
	d.open:SetLabel(L("Open region"))
	d.plan:SetLabel(L("Plan a guide"))
	local level = tonumber(ctx.level)
	d.hint:SetText(r.suggested and L("Suggested for you") or "")
	d.fit:SetText(level and r.lo and level >= (r.lo - 3) and level <= (r.hi or r.lo) + 1 and L("Fits level %d"):format(level) or "")
	local tags = { { levelText(r), nil }, { xpText(r), C.accent } }
	local x, n = 24, 0
	for _, tag in ipairs(tags) do
		if tag[1] then
			n = n + 1
			local p = d.pills[n]
			p:SetText(tag[1], tag[2])
			p:ClearAllPoints(); p:SetPoint("TOPLEFT", x, -(HERO_H + 64)); p:Show()
			x = x + p:GetWidth() + 8
		end
	end
	local pct = r.percent or 0
	d.status:SetText(pct > 0 and L("%d%% done"):format(pct) or L("Not started"))
	local facts = {}
	if (r.total or 0) > 0 then
		facts[#facts + 1] = { L("Quests"), tostring(r.total) }
		facts[#facts + 1] = { L("Done"), r.done .. "/" .. r.total }
		facts[#facts + 1] = { L("To take"), tostring(r.available or 0) }
		facts[#facts + 1] = { L("In your log"), tostring(r.active or 0) }
	elseif r.count then
		facts[#facts + 1] = { L("Nearby quests"), tostring(r.count) }
	end
	if xpText(r) then facts[#facts + 1] = { L("Known XP"), xpText(r) } end
	facts[#facts + 1] = { L("Where"), r.here and L("You are here") or L("Another region") }
	for i, fct in ipairs(facts) do
		if d.facts[i] then d.facts[i].k:SetText(fct[1]); d.facts[i].v:SetText(fct[2]) end
	end
	d.about:SetText(r.lo and L("Quests for levels %d–%d; %d of them are open to you now."):format(r.lo, r.hi or r.lo, r.available or r.count or 0) or "")
end

function pick(r)
	page.pickedArea = r and r.area or nil
	render()
end

function render()
	if not page then return end
	local C = QL.Theme.C
	local db = QL.DB()
	local ctx = QL.Context()
	local data = QL.HomeData(ctx)
	local cats = QL.HomeCategories(ctx)
	local tab = db.homeTab
	if tab ~= "browse" and tab ~= "current" and tab ~= "recent" then tab = "home" end
	local cat = db.homeCat
	if not cats.byCat[cat] then cat = "level" end

	-- the columns: the category column goes when the page is narrow
	local pw = page:GetWidth()
	if type(pw) ~= "number" or pw <= 0 then pw = 1500 end
	local showCats = pw >= CAT_MIN_PAGE
	page.cat:SetShown(showCats)
	local left = showCats and CAT_W or 0
	local midW = math.max(300, pw - left - PANEL_W - 56)
	page.title:ClearAllPoints(); page.title:SetPoint("TOPLEFT", left + 28, -28)
	page.sub:ClearAllPoints(); page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	local x = left + 28
	for _, b in ipairs(page.tabs) do
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", page, "TOPLEFT", x, -112)
		b.text:SetText(L(TAB_LABEL[b.key]))
		local w = b.text.GetStringWidth and b.text:GetStringWidth()
		if type(w) ~= "number" or w <= 0 then w = 60 end
		b:SetWidth(w)
		local on = b.key == tab
		local tc = on and C.accent or C.muted
		b.text:SetTextColor(rgb(tc))
		b.line:SetShown(on)
		x = x + w + 30
	end
	page.rule:ClearAllPoints()
	page.rule:SetPoint("TOPLEFT", page, "TOPLEFT", left + 28, -139)
	page.rule:SetWidth(midW)
	page.list:ClearAllPoints()
	page.list:SetPoint("TOPLEFT", page, "TOPLEFT", left + 28, -154)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(PANEL_W + 28), 16)
	page.list.child:SetWidth(midW)

	page.title:SetText(L("Home"))
	local who = {}
	if data.level then who[#who + 1] = L("Lv %d"):format(data.level) end
	if data.class then who[#who + 1] = data.class end
	if data.zone then who[#who + 1] = data.zone end
	page.sub:SetText(table.concat(who, "  ·  "))

	-- the category column
	page.cat.search:SetPlaceholder(L("Search regions..."))
	page.cat.search.hint:SetShown((page.cat.search:GetText() or "") == "")
	for _, b in ipairs(page.cat.rows) do
		local on = b.key == cat and tab == "browse"
		b.on = on
		b.name:SetText(L(CAT_LABEL[b.key]))
		b.name:SetTextColor(rgb(on and C.accent or C.text))
		b.count:SetText(tostring(#cats.byCat[b.key]))
		b.face:SetFill(on and { 0.12, 0.15, 0.28, 1 } or { 0, 0, 0, 0 })
	end

	-- the running route card
	local a = page.active
	a:SetWidth(midW)
	if data.active then
		local act = data.active
		a.kicker:SetText(L("ACTIVE ROUTE"))
		a.title:SetText(act.title)
		local line = L("Step %d of %d"):format(act.index, act.total)
		if act.person then line = line .. ": " .. act.person end
		line = line .. "  ·  " .. (act.zone or L("place not known"))
		a.line:SetText(line)
		a.bar:SetValue(act.fraction)
		a.bar:Show()
		a.percent:SetText(("%d%%"):format(math.floor(act.fraction * 100)))
		a.percent:Show()
		a.go:SetLabel(L("Continue"))
		a.go.action = continueRoute
		a.menu:Show()
	else
		a.kicker:SetText(L("NO GUIDE RUNNING"))
		a.title:SetText(L("No guide yet"))
		a.line:SetText(L("Plan one from your quests and start it."))
		a.bar:Hide(); a.percent:Hide(); a.menu:Hide()
		a.go:SetLabel(L("Plan a guide"))
		a.go.action = function() QL.ShowPage("adventure") end
	end
	-- the map behind it: the region of the route's next stop, else yours
	if a.pic then
		local area = QL.PlayerZone and QL.PlayerZone()
		local steps = QL.RouteSteps and QL.RouteSteps()
		local first = steps and steps[1]
		if first and first.point and first.point.map and QL.AreaForMap then area = QL.AreaForMap(first.point.map) or area end
		a.pic:Set(data.active and area or nil, midW - 6, 124)
	end

	-- the detail panel's region: the one picked, else the suggestion, else the first of the category
	local list = QL.HomeRegions(ctx, cat, query, cats)
	local picked = page.pickedArea and cats.byArea[page.pickedArea]
	local nextRegion = cats.byCat.level[1]
	local pr = picked or nextRegion or list[1]
	fillPanel(page.detail, pr, ctx)
	local pickedArea = pr and pr.area

	-- the middle by tab
	local child = page.list.child
	local y = 0
	page.empty:Hide(); page.othersHead:Hide(); page.next:Hide(); a:Hide()
	for _, r in ipairs(page.rowsPool) do r:Hide() end
	if tab == "home" or tab == "current" then
		a:ClearAllPoints(); a:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0); a:Show()
		y = 150
	end
	if tab == "home" then
		local n = page.next
		n:ClearAllPoints(); n:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
		n:SetWidth(midW)
		local s = nextRegion
		n.region = s
		n.kicker:SetText(L("UP NEXT"))
		if s then
			n.title:SetText((s.here and (L("You are here") .. ": ") or "") .. (s.name or areaName(s.area)) .. (levelText(s) and ("  (" .. levelText(s) .. ")") or ""))
			n.line:SetText(L("%d nearby quests"):format(s.count or 0) .. (xpText(s) and ("  ·  " .. xpText(s)) or ""))
			n.go:SetLabel(L("Start"))
			n.go.action = function() openRegion(s) end
			n.go:Show()
		else
			n.title:SetText(L("Nothing suggested yet"))
			n.line:SetText(L("No suitable regions with known locations."))
			n.go:Hide()
		end
		if n.thumb then n.thumb:Set(s and s.area or nil, 124, 126) end
		n:Show()
		y = y + 150
		local others = {}
		for i = 2, math.min(#cats.byCat.level, OTHERS_MAX + 1) do others[#others + 1] = cats.byCat.level[i] end
		if #others > 0 then
			page.othersHead:ClearAllPoints()
			page.othersHead:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
			page.othersHead:SetText(data.level and L("Also for level %d"):format(data.level) or L("ALSO FOR YOUR LEVEL"))
			page.othersHead:Show()
			y = fillRows(others, y + 24, midW, pickedArea)
		end
	elseif tab == "browse" then
		if #list == 0 then
			page.empty:ClearAllPoints(); page.empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -12)
			page.empty:SetText(query ~= "" and L("No region matches your search.") or L("Nothing here yet."))
			page.empty:Show()
			y = 60
		else
			y = fillRows(list, 0, midW, pickedArea)
		end
	elseif tab == "recent" then
		local recent = {}
		for _, area in ipairs(type(db.homeRecent) == "table" and db.homeRecent or {}) do
			if cats.byArea[area] then recent[#recent + 1] = cats.byArea[area] end
		end
		if #recent == 0 then
			page.empty:ClearAllPoints(); page.empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -12)
			page.empty:SetText(L("Regions you open show up here."))
			page.empty:Show()
			y = 60
		else
			y = fillRows(recent, 0, midW, pickedArea)
		end
	elseif tab == "current" and not data.active then
		page.empty:ClearAllPoints(); page.empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -(y + 4))
		page.empty:SetText(L("No guide is running. Plan one and start it."))
		page.empty:Show()
		y = y + 50
	end
	child:SetHeight(math.max(1, y + 8))
end

function QL.RenderHome() render() end
