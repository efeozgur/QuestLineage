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
local FACT_ROWS = 7        -- the panel's key/value rows
local SUGGEST_H = 172      -- the suggestion card under the region you are in (kicker + card)

local CATS = { "level", "all", "started", "finished", "fav" }
local CAT_LABEL = { level = "For your level", all = "All regions", started = "Started", finished = "Finished", fav = "Favourites" }
local TABS = { "home", "browse", "current", "recent" }
local TAB_LABEL = { home = "Home", browse = "Browse", current = "Current", recent = "Recent" }

-- the data -----------------------------------------------------------------------------------------

local function areaName(area) return QL.AreaName and QL.AreaName(area) or ("#" .. tostring(area)) end

-- who a region belongs to (Zone.lua): the text ("Orc and Troll zone", "Horde", "Shared"), its kind
-- (race | A | H | both) and the rank for the sort (0 your race's own, 1 your side's, 2 shared, 3 the other side's)
local function ownerFields(area)
	if not (QL.ZoneOwnerText and QL.ZoneOwnerRank) then return nil, nil, 2 end
	local ok, text, kind = pcall(QL.ZoneOwnerText, area)
	local ok2, rank = pcall(QL.ZoneOwnerRank, area)
	local ok3, owner = pcall(QL.ZoneOwner, area)
	return ok and text or nil, ok and kind or nil, ok2 and rank or 2, ok3 and type(owner) == "table" and owner.faction or nil
end

-- a region entry from the zone overview: what the zone holds for this character
local function fromOverview(e, hereArea)
	local text, kind, rank, side = ownerFields(e.area)
	return {
		ownerSide = side,
		area = e.area, name = e.name or areaName(e.area), lo = e.minLevel, hi = e.maxLevel,
		total = e.total or 0, done = e.done or 0, active = e.active or 0, available = e.available or 0,
		percent = e.percent or 0, xp = e.xp or 0, xpMissing = e.xpMissing or 0,
		ownerText = text, ownerKind = kind, ownerRank = rank, here = hereArea ~= nil and e.area == hereArea or nil,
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
	local hereArea = QL.PlayerZone and QL.PlayerZone() or nil
	for _, e in ipairs(QL.ZoneOverview and QL.ZoneOverview(ctx) or {}) do
		local r = fromOverview(e, hereArea)
		byArea[r.area] = r
		all[#all + 1] = r
	end
	-- your race's own zones first, then your side's, then the shared ones, the other side's last; inside
	-- each group by level, then name
	table.sort(all, function(a, b)
		if (a.ownerRank or 2) ~= (b.ownerRank or 2) then return (a.ownerRank or 2) < (b.ownerRank or 2) end
		if (a.lo or 0) ~= (b.lo or 0) then return (a.lo or 0) < (b.lo or 0) end
		return tostring(a.name) < tostring(b.name)
	end)
	-- the regions that fit your level (the planner's suggestion order): their nearby quests lead
	local level = {}
	local suggested = QL.SuggestRegions and ctx.classFlag and QL.SuggestRegions(ctx) or {}
	for _, s in ipairs(suggested) do
		local base = byArea[s.area] or fromOverview({ area = s.area }, hereArea)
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

-- The log at a glance (someone new to QuestLineage starts with a full log): ready to hand in (with
-- their XP at your level), above your route's level setting, creatures too high, grey, in another
-- zone. A quest may be in more than one group, except ready ones, which are only "ready".
--   -> { total, ready, above, mobs, grey, away (lists of ids, lowest level first), readyXP, readyXPMissing }
function QL.HomeLogSummary(ctx)
	ctx = ctx or QL.Context()
	local out = { total = 0, ready = {}, above = {}, mobs = {}, grey = {}, away = {}, readyXP = 0, readyXPMissing = false }
	local level = tonumber(ctx.level)
	local above = tonumber(QL.DB().planLevelAbove) or 3
	local greyAt = level and QL.GreyLevel and QL.GreyLevel(level)
	for id in pairs(ctx.log or {}) do
		if not QL.QuestExists or QL.QuestExists(id) then
			out.total = out.total + 1
			local lv = QL.QuestLevel and QL.QuestLevel(id)
			if ctx.complete and ctx.complete[id] then
				out.ready[#out.ready + 1] = id
				local ok, xp = false, nil
				if QL.QuestXPAt and level then ok, xp = pcall(QL.QuestXPAt, id, level) end
				if ok and type(xp) == "number" and xp > 0 then out.readyXP = out.readyXP + xp else out.readyXPMissing = true end
			else
				if lv and level and lv > level + above then out.above[#out.above + 1] = id
				elseif lv and greyAt and lv <= greyAt then out.grey[#out.grey + 1] = id end
				if QL.MobTooHigh then
					local ok, high = pcall(QL.MobTooHigh, id, ctx)
					if ok and high then out.mobs[#out.mobs + 1] = id end
				end
				if QL.QuestDistance then
					local ok, dist, mapName = pcall(QL.QuestDistance, id, ctx)
					if ok and not dist and mapName then out.away[#out.away + 1] = id end
				end
			end
		end
	end
	local function byLevel(a, b)
		local la, lb = QL.QuestLevel(a) or 0, QL.QuestLevel(b) or 0
		if la ~= lb then return la < lb end
		return a < b
	end
	for _, k in ipairs({ "ready", "above", "mobs", "grey", "away" }) do table.sort(out[k], byLevel) end
	return out
end

-- Your level, this session and where your log takes you (estimates, said so):
--   -> { level, frac, session = QL.SessionSummary(), forecast = { level, frac, unknown } | nil }
function QL.HomeLevelInfo(ctx)
	ctx = ctx or QL.Context()
	local now = QL.LevelNow and QL.LevelNow()
	local level = tonumber(ctx.level) or (now and math.floor(now))
	local out = { level = level, frac = now and (now - math.floor(now)) or nil }
	if QL.SessionSummary then
		local ok, s = pcall(QL.SessionSummary)
		if ok and type(s) == "table" then out.session = s end
	end
	local ids = {}
	for id in pairs(ctx.log or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	if #ids > 0 and QL.QuestsForecast then
		local ok, f = pcall(QL.QuestsForecast, ids, ctx)
		if ok and f and f.gain and (f.xp or 0) > 0 then
			out.forecast = { level = f.gain.level, frac = f.gain.frac or 0, unknown = f.unknown or 0, capped = f.gain.capped }
		end
	end
	return out
end

-- The three tiles: gear (the level it was made for, slots getting old, upgrades from quests), the
-- class trainer (skills open now and their cost, as last read at the trainer), a dungeon for your level.
--   -> { gear = {made, old, ups} | nil, trainer = {read, open, cost}, dungeon = {area, name, lo, hi, more} | nil }
function QL.HomeShortcuts(ctx)
	ctx = ctx or QL.Context()
	local level = tonumber(ctx.level)
	local out = {}
	if QL.EquippedGear and QL.GearAverage then
		local ok, gear = pcall(QL.EquippedGear)
		if ok and type(gear) == "table" then
			local _, made, n = QL.GearAverage(gear)
			if n and n > 0 then
				local old = 0
				local oldAt = tonumber(QL.DB().gearOld) or 10
				for _, f in pairs(gear) do
					if type(f) == "table" and QL.GearAge and level then
						local age = QL.GearAge(f, level, oldAt)
						if age == "old" or age == "aging" then old = old + 1 end
					end
				end
				local ups = 0
				if QL.GearQuestUpgrades then
					local okU, list = pcall(QL.GearQuestUpgrades, ctx)
					if okU and type(list) == "table" then ups = #list end
				end
				out.gear = { made = made, old = old, ups = ups }
			end
		end
	end
	local data = QL.TrainerData and QL.TrainerData()
	if data and level and QL.TrainerSections then
		local sec = QL.TrainerSections(data, level)
		out.trainer = { read = true, open = #sec.open, cost = sec.openCost }
	else
		out.trainer = { read = false }
	end
	if level and QL.DungeonOverview then
		local ok, list = pcall(QL.DungeonOverview, ctx)
		local fits = {}
		for _, dg in ipairs(ok and list or {}) do
			if dg.kind == "dungeon" and dg.minLevel and level >= dg.minLevel - 2 and level <= (dg.maxLevel or dg.minLevel) + 2 then fits[#fits + 1] = dg end
		end
		if fits[1] then
			out.dungeon = { area = fits[1].area, name = fits[1].name, lo = fits[1].minLevel, hi = fits[1].maxLevel, more = #fits - 1 }
		end
	end
	return out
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
local showHomeCards, placeLevelCard, placeHomeCards -- the Home tab's new cards (defined below)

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

	-- Home tab, the new cards (PoleFoto/onizleme-anasayfa.png): your level, your log, ready to hand
	-- in + to take close by, three tiles (gear, trainer, dungeons)
	local function rowButton(parent)
		local b = CreateFrame("Button", nil, parent)
		b:SetHeight(20)
		b.mark = T.Text(b, 12, C.accent, nil, true)
		b.mark:SetPoint("LEFT", 0, 0)
		b.name = T.Text(b, 12, C.text)
		b.name:SetPoint("LEFT", 14, 0)
		b.name:SetJustifyH("LEFT")
		if b.name.SetWordWrap then b.name:SetWordWrap(false) end
		b.right = T.Text(b, 10, C.dim)
		b.right:SetPoint("RIGHT", 0, 0)
		b.right:SetJustifyH("RIGHT")
		b:SetScript("OnClick", function(self) if self.id and QL.SetArrowTarget then QL.SetArrowTarget(self.id) end end)
		b:SetScript("OnEnter", function(self)
			if not self.id then return end
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT")
			if QL.FillQuestTooltip then QL.FillQuestTooltip(tip, self.id, QL.Context()) else tip:AddLine(QL.QuestTitle(self.id), 1, 1, 1) end
			tip:AddLine(L("Click: point the arrow here"), 0.24, 0.84, 0.78)
			tip:Show()
		end)
		b:SetScript("OnLeave", function() QL.Tip():Hide() end)
		return b
	end
	-- your level: the bar, this session, where your log takes you
	page.lvl = card(child, 92, false)
	local lv = page.lvl
	lv.kicker:SetPoint("TOPLEFT", 18, -14)
	lv.title:SetPoint("TOPLEFT", 18, -30)
	lv.pct = T.Text(lv.ui, 12, C.muted)
	lv.pct:SetPoint("BOTTOMLEFT", lv.title, "BOTTOMRIGHT", 10, 2)
	lv.fore = T.Text(lv.ui, 11, { 0.24, 0.84, 0.78, 1 })
	lv.fore:SetPoint("TOPRIGHT", -18, -36)
	lv.fore:SetJustifyH("RIGHT")
	lv.bar = T.Bar(lv.ui, 6)
	lv.bar:SetPoint("TOPLEFT", 18, -60); lv.bar:SetPoint("TOPRIGHT", -18, -60)
	lv.line:SetPoint("TOPLEFT", 18, -72)
	lv.line:SetPoint("RIGHT", -18, 0)
	lv.line:SetJustifyH("LEFT")
	if lv.line.SetWordWrap then lv.line:SetWordWrap(false) end
	-- your log: counted groups as pills (hover lists them, click opens the Quests page), plan from it
	page.log = card(child, 118, false)
	local lg = page.log
	lg.kicker:SetPoint("TOPLEFT", 18, -14)
	lg.title:SetPoint("TOPLEFT", 18, -30)
	lg.plan = T.ModernButton(lg.ui, 150, 32)
	lg.plan:SetPoint("TOPRIGHT", -16, -14)
	lg.plan:SetScript("OnClick", function()
		QL.Set("adventureAvailable", false)
		QL.ShowPage("adventure")
	end)
	lg.plan:HookScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Plan a guide from the quests in your log only (the Plan page's \"Not taken yet\" chip turns this back)"), 1, 1, 1, true)
		tip:Show()
	end)
	lg.plan:HookScript("OnLeave", function() QL.Tip():Hide() end)
	lg.pills = {}
	-- ready to hand in, and quests to take close by (side by side when there is room)
	page.ready = card(child, 168, false)
	local rd = page.ready
	rd.kicker:SetPoint("TOPLEFT", 16, -14)
	rd.xp = T.Text(rd.ui, 14, { 0.24, 0.84, 0.78, 1 }, nil, true)
	rd.xp:SetPoint("TOPLEFT", 16, -32)
	rd.rows = {}
	for i = 1, 3 do
		local b = rowButton(rd.ui)
		b:SetPoint("TOPLEFT", 16, -(56 + (i - 1) * 20)); b:SetPoint("TOPRIGHT", -14, -(56 + (i - 1) * 20))
		b.mark:SetText("?")
		rd.rows[i] = b
	end
	rd.go = T.ModernButton(rd.ui, 130, 32, true)
	rd.go:SetPoint("BOTTOMRIGHT", -14, 12)
	rd.go:SetScript("OnClick", function(self) if self.action then self.action() end end)
	page.near = card(child, 168, false)
	local nr = page.near
	nr.kicker:SetPoint("TOPLEFT", 16, -14)
	nr.rows = {}
	for i = 1, 3 do
		local b = rowButton(nr.ui)
		b:SetPoint("TOPLEFT", 16, -(36 + (i - 1) * 22)); b:SetPoint("TOPRIGHT", -14, -(36 + (i - 1) * 22))
		b.mark:SetText("!")
		nr.rows[i] = b
	end
	nr.line:SetPoint("BOTTOMLEFT", 16, 16)
	-- three tiles
	page.tiles = {}
	for i = 1, 3 do
		local tl = card(child, 112, false)
		tl.edge = tl.ui:CreateTexture(nil, "ARTWORK")
		tl.edge:SetTexture(T.WHITE)
		tl.edge:SetPoint("TOPLEFT", 1, -10); tl.edge:SetPoint("BOTTOMLEFT", 1, 10)
		tl.edge:SetWidth(3)
		tl.kicker:SetPoint("TOPLEFT", 16, -14)
		tl.big = T.Text(tl.ui, 15, C.text, nil, true)
		tl.big:SetPoint("TOPLEFT", 16, -32)
		tl.big:SetPoint("RIGHT", -10, 0)
		tl.big:SetJustifyH("LEFT")
		if tl.big.SetWordWrap then tl.big:SetWordWrap(false) end
		tl.line:SetPoint("TOPLEFT", 16, -58)
		tl.line:SetPoint("RIGHT", -10, 0)
		tl.line:SetJustifyH("LEFT")
		tl.l2 = T.Text(tl.ui, 11, C.accent)
		tl.l2:SetPoint("TOPLEFT", 16, -78)
		tl.l2:SetPoint("RIGHT", -10, 0)
		tl.l2:SetJustifyH("LEFT")
		tl:SetScript("OnClick", function(self) if self.action then self.action() end end)
		page.tiles[i] = tl
	end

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
	for i = 1, FACT_ROWS do
		local y = -(HERO_H + 138 + (i - 1) * 26)
		local k = T.Text(d.ui, 12, C.muted); k:SetPoint("TOPLEFT", 24, y)
		local v = T.Text(d.ui, 12, C.text, nil, true); v:SetPoint("TOPRIGHT", -24, y); v:SetJustifyH("RIGHT")
		d.facts[i] = { k = k, v = v }
	end
	d.about = T.Text(d.ui, 12, C.muted)
	d.about:SetPoint("TOPLEFT", 24, -(HERO_H + 138 + FACT_ROWS * 26 + 12))
	d.about:SetWidth(PANEL_W - 48)
	d.about:SetJustifyH("LEFT")
	d.open = T.ModernButton(d.ui, PANEL_W - 48, 40, true)
	d.open:SetPoint("BOTTOMLEFT", 24, 70)
	d.open:SetScript("OnClick", function(self) openRegion(self.region) end)
	d.plan = T.ModernButton(d.ui, PANEL_W - 48, 36)
	d.plan:SetPoint("BOTTOMLEFT", 24, 22)
	d.plan:SetScript("OnClick", function() QL.ShowPage("adventure") end)

	-- the suggestion under the region you are in: a small card of its own (name, who it belongs to, level,
	-- XP, its own Open button); shown only when there is room above the buttons and it is another region
	local sg = CreateFrame("Frame", nil, d.ui)
	sg:SetSize(PANEL_W - 48, SUGGEST_H)
	sg.kicker = T.Text(sg, 11, C.accent, nil, true)
	sg.kicker:SetPoint("TOPLEFT", 0, 0)
	sg.card = CreateFrame("Frame", nil, sg)
	sg.card:SetPoint("TOPLEFT", 0, -22); sg.card:SetPoint("BOTTOMRIGHT", 0, 0)
	sg.card.face = T.RoundCard(sg.card, C.card, C.line, 10)
	sg.pic = QL.MapPicture and QL.MapPicture(sg.card)
	if sg.pic then sg.pic.frame:SetPoint("TOPLEFT", 10, -10) end
	local tx, tw = 128, PANEL_W - 48 - 128 - 12
	sg.name = T.Text(sg.card, 15, C.text, nil, true)
	sg.name:SetPoint("TOPLEFT", tx, -12); sg.name:SetWidth(tw); sg.name:SetJustifyH("LEFT")
	sg.owner = T.Text(sg.card, 10, C.muted)
	sg.owner:SetPoint("TOPLEFT", tx, -36)
	sg.line1 = T.Text(sg.card, 11, C.muted)
	sg.line1:SetPoint("TOPLEFT", tx, -56); sg.line1:SetWidth(tw); sg.line1:SetJustifyH("LEFT")
	sg.line2 = T.Text(sg.card, 11, C.accent)
	sg.line2:SetPoint("TOPLEFT", tx, -74); sg.line2:SetWidth(tw); sg.line2:SetJustifyH("LEFT")
	sg.open = T.ModernButton(sg.card, tw, 26, true)
	sg.open:SetPoint("BOTTOMLEFT", tx, 10)
	sg.open:SetScript("OnClick", function(self) if self.region then openRegion(self.region) end end)
	sg:Hide()
	d.suggest = sg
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

-- the colour of "who a region belongs to": your race's own zone gold, your side's in its side's colour
-- (Horde red, Alliance blue), shared grey, the other side's dim
local SIDE_COLOR = { H = { 0.92, 0.40, 0.40, 1 }, A = { 0.40, 0.68, 0.96, 1 } }
local function ownerColor(r)
	local C = QL.Theme.C
	local rank = r and r.ownerRank or 2
	if rank == 0 then return C.accent end
	if rank == 3 then return C.dim end
	if rank == 1 then return SIDE_COLOR[r.ownerSide] or C.muted end
	return C.muted
end

-- a row of the list: name and who the region belongs to on the left, level and what it holds right; the
-- picked one has a gold edge
local ROW_H, ROW_PITCH = 52, 58
local function listRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.rowsPool[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.line, 8)
	r.name = T.Text(r, 13, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 18, -10)
	r.owner = T.Text(r, 10, C.muted)
	r.owner:SetPoint("BOTTOMLEFT", 18, 9)
	r.hereTag = T.Text(r, 10, C.accent, nil, true)
	r.hereTag:SetPoint("LEFT", r.owner, "RIGHT", 12, 0)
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
		r.owner:SetText(region.ownerText or "")
		r.owner:SetTextColor(rgb(ownerColor(region)))
		r.hereTag:SetText(region.here and L("You are here") or "")
		local bits = {}
		if region.count then bits[#bits + 1] = L("%d nearby quests"):format(region.count) end
		bits[#bits + 1] = levelText(region)
		bits[#bits + 1] = xpText(region)
		if not region.count and (region.percent or 0) > 0 then bits[#bits + 1] = ("%d%%"):format(region.percent) end
		r.info:SetText(table.concat(bits, "  ·  "))
		r.face:SetLine(region.area == pickedArea and C.accent or C.line)
		r:Show()
		y = y + ROW_PITCH
	end
	return y
end

local function fillPanel(d, r, ctx)
	local C = QL.Theme.C
	for _, p in ipairs(d.pills) do p:Hide() end
	for _, f in ipairs(d.facts) do f.k:SetText(""); f.v:SetText(""); f.v:SetTextColor(rgb(C.text)) end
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
	-- the region you are in says so (teal); a suggestion says that (gold)
	if r.here then
		d.hint:SetText(L("Where you are")); d.hint:SetTextColor(rgb(QL.Theme.STATUS.done))
	else
		d.hint:SetText(r.suggested and L("Suggested for you") or ""); d.hint:SetTextColor(rgb(C.accent))
	end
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
	if r.ownerText then facts[#facts + 1] = { L("Belongs to"), r.ownerText, ownerColor(r) } end
	for i, fct in ipairs(facts) do
		if d.facts[i] then
			d.facts[i].k:SetText(fct[1]); d.facts[i].v:SetText(fct[2])
			if fct[3] then d.facts[i].v:SetTextColor(rgb(fct[3])) end
		end
	end
	d.about:SetText(r.lo and L("Quests for levels %d–%d; %d of them are open to you now."):format(r.lo, r.hi or r.lo, r.available or r.count or 0) or "")
end

-- the suggestion card under the panel's region: another region than the one above, with its own Open
-- button; hidden when the panel is too short to hold it above the buttons
local SUGGEST_TOP = HERO_H + 138 + FACT_ROWS * 26 + 66
local SUGGEST_NEED = SUGGEST_TOP + SUGGEST_H + 110
local function fillSuggest(d, s, ctx, room)
	local sg = d.suggest
	if not sg then return end
	if not (s and room) then sg:Hide(); return end
	sg:ClearAllPoints(); sg:SetPoint("TOPLEFT", d.ui, "TOPLEFT", 24, -SUGGEST_TOP)
	sg.kicker:SetText(L("Suggested for you"))
	if sg.pic then sg.pic:Set(s.area, 108, SUGGEST_H - 22 - 20) end
	sg.name:SetText(s.name or areaName(s.area))
	sg.owner:SetText(s.ownerText or "")
	sg.owner:SetTextColor(rgb(ownerColor(s)))
	local level = tonumber(ctx.level)
	local fit = level and s.lo and level >= (s.lo - 3) and level <= (s.hi or s.lo) + 1 and L("Fits level %d"):format(level) or nil
	local l1, l2 = {}, {}
	if fit then l1[#l1 + 1] = fit end
	if levelText(s) then l1[#l1 + 1] = levelText(s) end
	if xpText(s) then l2[#l2 + 1] = xpText(s) end
	if s.count then l2[#l2 + 1] = L("%d nearby quests"):format(s.count) end
	sg.line1:SetText(table.concat(l1, "  ·  "))
	sg.line2:SetText(table.concat(l2, "  ·  "))
	sg.open:SetLabel(L("Open region"))
	sg.open.region = s
	sg:Show()
end

function pick(r)
	page.pickedArea = r and r.area or nil
	render()
end

-- the Home tab's new cards, shown or hidden together
function showHomeCards(shown)
	for _, c in ipairs({ page.lvl, page.log, page.ready, page.near }) do c:SetShown(shown) end
	for _, c in ipairs(page.tiles) do c:SetShown(shown) end
end

local function decimalLevel(level, frac)
	local s = ("%.1f"):format((tonumber(level) or 0) + (tonumber(frac) or 0))
	if QL.UseTurkish and QL.UseTurkish() then s = s:gsub("%.", ",") end
	return s
end

-- your level: Lv n and how far into it, the bar, this session (XP, per hour, time to the next level:
-- estimates once 10 minutes have passed), where your log takes you (an estimate) -> the next y
function placeLevelCard(child, y, w, ctx)
	local C = QL.Theme.C
	local info = QL.HomeLevelInfo(ctx)
	local lv = page.lvl
	lv:ClearAllPoints(); lv:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y); lv:SetWidth(w); lv:Show()
	lv.kicker:SetText(L("LEVEL"))
	lv.title:SetText(info.level and L("Lv %d"):format(info.level) or "")
	lv.pct:SetText(info.frac and ("%d%%"):format(math.floor(info.frac * 100)) or "")
	lv.bar:SetValue(info.frac or 0, C.accent)
	local f = info.forecast
	if f and not f.capped then
		lv.fore:SetText(L("Your log takes you to ~Lv %s (estimate)"):format(decimalLevel(f.level, f.frac)) .. ((f.unknown or 0) > 0 and " +?" or ""))
	else
		lv.fore:SetText("")
	end
	local s, bits = info.session, {}
	if s and (s.xp or 0) > 0 then
		bits[#bits + 1] = L("This session: +%s XP"):format(QL.FormatNumber(s.xp))
		if s.perHour then bits[#bits + 1] = L("~%s XP/h"):format(QL.FormatNumber(math.floor(s.perHour))) end
		if s.toLevel and info.level and QL.SessionDuration then
			bits[#bits + 1] = L("Lv %d in ~%s (estimate)"):format(info.level + 1, QL.SessionDuration(s.toLevel))
		end
	else
		bits[#bits + 1] = L("This session: no XP yet")
	end
	lv.line:SetText(table.concat(bits, "  ·  "))
	return y + 92 + 12
end

-- a counted group of the log as a pill: the number in its colour and the words
local function logPill(i)
	local T, C = QL.Theme, QL.Theme.C
	local lg = page.log
	local p = lg.pills[i]
	if p then return p end
	p = CreateFrame("Button", nil, lg.ui)
	p:SetHeight(22)
	p.face = T.RoundCard(p, { 0.10, 0.12, 0.22, 1 }, C.line, 11)
	p.n = T.Text(p, 12, C.text, nil, true)
	p.n:SetPoint("LEFT", 10, 0)
	p.label = T.Text(p, 11, C.muted)
	p.label:SetPoint("LEFT", p.n, "RIGHT", 6, 0)
	p:SetScript("OnEnter", function(self)
		if not self.ids then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(self.head or "", 1, 1, 1)
		for k, id in ipairs(self.ids) do
			if k > 12 then tip:AddLine(L("and %d more"):format(#self.ids - 12), 0.6, 0.62, 0.68); break end
			local lvl = QL.QuestLevel(id)
			tip:AddLine((lvl and ("[" .. lvl .. "] ") or "") .. QL.QuestTitle(id), 0.85, 0.87, 0.92)
		end
		tip:AddLine(L("Click: open the Quests page"), 0.24, 0.84, 0.78)
		tip:Show()
	end)
	p:SetScript("OnLeave", function() QL.Tip():Hide() end)
	p:SetScript("OnClick", function() QL.ShowPage("quests") end)
	lg.pills[i] = p
	return p
end

-- the log card, ready + close by, the tiles -> the next y
function placeHomeCards(child, y, w, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local S = T.STATUS
	local sum = QL.HomeLogSummary(ctx)
	-- the log
	local lg = page.log
	lg:ClearAllPoints(); lg:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y); lg:SetWidth(w); lg:Show()
	lg.kicker:SetText(L("YOUR LOG"))
	lg.title:SetText(sum.total == 1 and L("1 quest in your log") or L("%d quests in your log"):format(sum.total))
	lg.plan:SetLabel(L("Plan from your log"))
	lg.plan:SetShown(sum.total > 0)
	local groups = {
		{ sum.ready, "ready to hand in", S.ready }, { sum.above, "above your level", S.toolow },
		{ sum.mobs, "creatures too high", S.closed }, { sum.grey, "grey", S.locked }, { sum.away, "in another zone", S.active },
	}
	local px, py, n = 18, 60, 0
	for _, g in ipairs(groups) do
		if #g[1] > 0 then
			n = n + 1
			local p = logPill(n)
			p.ids, p.head = g[1], L(g[2]):gsub("^%l", string.upper)
			p.n:SetText(tostring(#g[1]))
			p.n:SetTextColor(g[3][1], g[3][2], g[3][3], 1)
			p.label:SetText(L(g[2]))
			p.face:SetLine({ g[3][1], g[3][2], g[3][3], 1 })
			local pw = (T.TextWidth(p.n) or 10) + (T.TextWidth(p.label) or 60) + 26
			if px + pw > w - 18 and px > 18 then px, py = 18, py + 28 end
			p:SetWidth(pw)
			p:ClearAllPoints(); p:SetPoint("TOPLEFT", lg, "TOPLEFT", px, -py)
			p:Show()
			px = px + pw + 8
		end
	end
	for i = n + 1, #lg.pills do lg.pills[i]:Hide() end
	if n == 0 then
		local p = logPill(1)
		p.ids = nil
		p.n:SetText("")
		p.label:SetText(sum.total > 0 and L("Nothing to look at: all of them fit") or L("Take quests: they show up here"))
		p.face:SetLine(C.line)
		p:SetWidth((T.TextWidth(p.label) or 200) + 20)
		p:ClearAllPoints(); p:SetPoint("TOPLEFT", lg, "TOPLEFT", 18, -60)
		p:Show()
	end
	local logH = py + 22 + 16
	lg:SetHeight(logH)
	y = y + logH + 12
	-- ready to hand in / close by: side by side from 500 px, else one under the other
	local side = w >= 500
	local hw = side and (w - 12) / 2 or w
	local rd, nr = page.ready, page.near
	rd:ClearAllPoints(); rd:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y); rd:SetWidth(hw); rd:Show()
	nr:ClearAllPoints()
	if side then nr:SetPoint("TOPLEFT", child, "TOPLEFT", hw + 12, -y) else nr:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(y + 168 + 12)) end
	nr:SetWidth(hw); nr:Show()
	rd.kicker:SetText(L("READY TO HAND IN (%d)"):format(#sum.ready))
	rd.xp:SetText(#sum.ready > 0 and (QL.XPText(sum.readyXP) .. (sum.readyXPMissing and " +?" or "")) or L("Nothing ready yet"))
	for i, b in ipairs(rd.rows) do
		local id = sum.ready[i]
		b.id = id
		if id then
			b.name:SetText(QL.QuestTitle(id))
			local _, mapName = nil, nil
			if QL.QuestDistance then local ok, dd, mn = pcall(QL.QuestDistance, id, ctx); if ok then mapName = mn end end
			b.right:SetText(mapName or "")
			b.name:SetPoint("RIGHT", b.right, "LEFT", -8, 0)
			b:Show()
		else
			b:Hide()
		end
	end
	local readyIds = sum.ready
	rd.go:SetShown(#readyIds > 0)
	if QL.RouteActive and QL.RouteActive() then
		rd.go:SetLabel(L("Add to your route"))
		rd.go.action = function()
			local function go(list)
				if not list or #list == 0 then return end
				if QL.MergeIntoRoute then QL.MergeIntoRoute(list) end
				render()
			end
			if QL.AskDungeonQuests then QL.AskDungeonQuests(readyIds, go) else go(readyIds) end
		end
	else
		rd.go:SetLabel(L("Hand-in route"))
		rd.go.action = function() if QL.StartRoute then QL.StartRoute(readyIds) end; render() end
	end
	local near = QL.StepsAvailableNearby and QL.StepsAvailableNearby(ctx) or {}
	nr.kicker:SetText(L("TO TAKE CLOSE BY (%d)"):format(math.min(#near, 3)))
	for i, b in ipairs(nr.rows) do
		local it = near[i]
		b.id = it and it.id or nil
		if it then
			b.name:SetText((it.level and ("[" .. it.level .. "] ") or "") .. QL.QuestTitle(it.id))
			b.right:SetText(it.dist and QL.FormatDistance(it.dist) or "")
			b.name:SetPoint("RIGHT", b.right, "LEFT", -8, 0)
			b:Show()
		else
			b:Hide()
		end
	end
	nr.line:SetText(#near > 0 and L("Click: point the arrow at it") or L("No quest to take close to you right now"))
	y = y + (side and 168 or (168 * 2 + 12)) + 12
	-- the tiles
	local sc = QL.HomeShortcuts(ctx)
	local tw = (w - 24) / 3
	local tiles = {}
	if sc.gear then
		local g = sc.gear
		tiles[1] = { L("GEAR"), g.made and L("≈ Lv %d"):format(math.floor(g.made + 0.5)) or "?",
			g.old > 0 and L("%d slots getting old"):format(g.old) or L("Nothing getting old"),
			g.ups > 0 and L("%d upgrades from quests"):format(g.ups) or L("Open the gear window"),
			g.old > 0 and S.toolow or S.done, function() if QL.ShowGearWindow then QL.ShowGearWindow() end end }
	else
		tiles[1] = { L("GEAR"), "?", L("Nothing worn read yet"), L("Open the gear window"), S.locked,
			function() if QL.ShowGearWindow then QL.ShowGearWindow() end end }
	end
	local tr = sc.trainer
	if tr.read then
		tiles[2] = { L("TRAINER"), tr.open > 0 and L("%d skills to learn"):format(tr.open) or L("Nothing to learn"),
			tr.open > 0 and (QL.MoneyText and QL.MoneyText(tr.cost) or "") or L("as last read at the trainer"),
			L("Open the trainer window"), tr.open > 0 and S.done or S.locked,
			function() if QL.ShowTrainerWindow then QL.ShowTrainerWindow() end end }
	else
		tiles[2] = { L("TRAINER"), L("Not read yet"), L("Visit your class trainer once"), L("Open the trainer window"), S.locked,
			function() if QL.ShowTrainerWindow then QL.ShowTrainerWindow() end end }
	end
	local dg = sc.dungeon
	if dg then
		tiles[3] = { L("DUNGEONS"), dg.name, L("fits your level") .. (dg.more > 0 and ("  ·  +" .. dg.more) or ""),
			L("Open the dungeons"), S.active, function() if QL.OpenDungeons then QL.OpenDungeons(dg.area) end end }
	else
		tiles[3] = { L("DUNGEONS"), L("None for your level"), L("yet"), L("Open the dungeons"), S.locked,
			function() if QL.OpenDungeons then QL.OpenDungeons() end end }
	end
	for i, tl in ipairs(page.tiles) do
		local d = tiles[i]
		tl:ClearAllPoints(); tl:SetPoint("TOPLEFT", child, "TOPLEFT", (i - 1) * (tw + 12), -y)
		tl:SetWidth(tw); tl:Show()
		tl.kicker:SetText(d[1]); tl.kicker:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
		tl.big:SetText(d[2])
		tl.line:SetText(d[3])
		tl.l2:SetText(d[4]); tl.l2:SetTextColor(d[5][1], d[5][2], d[5][3], 1)
		tl.edge:SetVertexColor(d[5][1], d[5][2], d[5][3], 1)
		tl.action = d[6]
	end
	return y + 112 + 12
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
	-- the panel's top: the region you picked, else the one you are in, else the suggestion; under it the
	-- suggestion again as a card of its own (unless it is the region above)
	local hereArea = QL.PlayerZone and QL.PlayerZone() or nil
	local hereRegion = hereArea and cats.byArea[hereArea]
	local pr = picked or hereRegion or nextRegion or list[1]
	fillPanel(page.detail, pr, ctx)
	local dh = page.detail:GetHeight()
	local sgRegion = nextRegion and pr and nextRegion.area ~= pr.area and nextRegion or nil
	fillSuggest(page.detail, sgRegion, ctx, type(dh) == "number" and dh >= SUGGEST_NEED)
	local pickedArea = pr and pr.area

	-- the middle by tab
	local child = page.list.child
	local y = 0
	page.empty:Hide(); page.othersHead:Hide(); page.next:Hide(); a:Hide()
	for _, r in ipairs(page.rowsPool) do r:Hide() end
	showHomeCards(false)
	if tab == "home" then
		-- your level first, then the route, then the new cards
		y = placeLevelCard(child, y, midW, ctx)
		a:ClearAllPoints(); a:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y); a:Show()
		y = y + 142
		y = placeHomeCards(child, y, midW, ctx)
	elseif tab == "current" then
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
