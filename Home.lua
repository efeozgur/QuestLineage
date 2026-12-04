-- Home: the new interface's first page (setting newUI; the main window's flat rail starts here).
--   QL.HomeData(ctx)    pure: { level, class, zone, active, next, others }
--   QL.BuildHome(f, left, top) / QL.RenderHome()   the page: the active route, the suggested region, others
-- What it says comes from the plan's own functions (QL.StepModel for the route, QL.SuggestRegions for the
-- regions); an estimate says so and an unknown XP is marked "+?", as everywhere else.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local CARD_W = 760
local OTHERS_MAX = 4

-- the data -----------------------------------------------------------------------------------------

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

-- the page ------------------------------------------------------------------------------------------

local page

local function card(parent, y, h)
	local T, C = QL.Theme, QL.Theme.C
	local c = CreateFrame("Frame", nil, parent)
	c:SetPoint("TOPLEFT", 32, y)
	c:SetSize(CARD_W, h)
	c.bg = T.Fill(c, C.card)
	T.Border(c, C.lineSoft)
	c.edge = c:CreateTexture(nil, "ARTWORK")
	c.edge:SetTexture(T.WHITE)
	c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
	c.edge:SetWidth(3)
	T.Gradient(c.edge, "VERTICAL", C.accent2, C.accent)
	c.kicker = T.Text(c, 10, C.accent, nil, true)
	c.kicker:SetPoint("TOPLEFT", 20, -14)
	c.title = T.Text(c, 17, C.text, nil, true)
	c.title:SetPoint("TOPLEFT", 20, -32)
	c.line = T.Text(c, 12, C.muted)
	c.line:SetPoint("TOPLEFT", 20, -58)
	return c
end

function QL.BuildHome(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, C.bg)
	page.title = T.Text(page, 24, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -26)
	page.sub = T.Text(page, 12, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
	-- the running route
	page.active = card(page, -88, 118)
	page.active.bar = T.Bar(page.active, 4)
	page.active.bar:SetPoint("BOTTOMLEFT", 20, 16)
	page.active.bar:SetPoint("BOTTOMRIGHT", -150, 16)
	page.active.percent = T.Text(page.active, 11, C.text, nil, true)
	page.active.percent:SetPoint("BOTTOMRIGHT", -112, 12)
	page.active.go = T.Button(page.active, 90, 28)
	page.active.go:SetPoint("BOTTOMRIGHT", -14, 12)
	page.active.go:SetScript("OnClick", function(self) if self.action then self.action() end end)
	page.active.menu = T.Button(page.active, 28, 28)
	page.active.menu:SetLabel("...")
	page.active.menu:SetPoint("TOPRIGHT", -14, -14)
	page.active.menu:SetScript("OnClick", function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end)
	-- the suggestion
	page.next = card(page, -226, 104)
	page.next.go = T.Button(page.next, 90, 28)
	page.next.go:SetPoint("BOTTOMRIGHT", -14, 12)
	page.next.go:SetScript("OnClick", function(self) if self.action then self.action() end end)
	-- other regions for your level
	page.othersHead = T.Text(page, 11, C.dim, nil, true)
	page.othersHead:SetPoint("TOPLEFT", 32, -350)
	page.others = {}
	for i = 1, OTHERS_MAX do
		local r = CreateFrame("Button", nil, page)
		r:SetPoint("TOPLEFT", 32, -372 - (i - 1) * 40)
		r:SetSize(CARD_W, 36)
		r.bg = T.Fill(r, C.card)
		T.Border(r, C.lineSoft)
		r.name = T.Text(r, 13, C.text, nil, true)
		r.name:SetPoint("LEFT", 16, 0)
		r.info = T.Text(r, 11, C.muted)
		r.info:SetPoint("RIGHT", -16, 0)
		r.info:SetJustifyH("RIGHT")
		r:SetScript("OnEnter", function(self) T.Color(self.bg, C.cardHover) end)
		r:SetScript("OnLeave", function(self) T.Color(self.bg, C.card) end)
		r:SetScript("OnClick", function(self) if self.region and QL.OpenRecommendedZone then QL.OpenRecommendedZone(self.region) end end)
		page.others[i] = r
	end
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

function QL.RenderHome()
	if not page then return end
	local data = QL.HomeData()
	page.title:SetText(L("Home"))
	local who = {}
	if data.level then who[#who + 1] = L("Lv %d"):format(data.level) end
	if data.class then who[#who + 1] = data.class end
	if data.zone then who[#who + 1] = data.zone end
	page.sub:SetText(table.concat(who, "  ·  "))
	-- the running route
	local a = page.active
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
	-- the suggestion
	local n = page.next
	local s = data.next
	n.kicker:SetText(L("SUGGESTED NEXT"))
	if s then
		n.title:SetText((s.here and (L("You are here") .. ": ") or "") .. (QL.AreaName(s.area) or ("#" .. s.area)))
		n.line:SetText(regionLine(s))
		n.go:SetLabel(L("Open"))
		n.go.action = function() if QL.OpenRecommendedZone then QL.OpenRecommendedZone(s) end end
		n.go:Show()
	else
		n.title:SetText(L("Nothing suggested yet"))
		n.line:SetText(L("No suitable regions with known locations."))
		n.go:Hide()
	end
	-- other regions for your level
	page.othersHead:SetText(L("ALSO FOR YOUR LEVEL"))
	page.othersHead:SetShown(#data.others > 0)
	for i, r in ipairs(page.others) do
		local o = data.others[i]
		r.region = o
		if o then
			r.name:SetText(QL.AreaName(o.area) or ("#" .. o.area))
			r.info:SetText(regionLine(o))
			r:Show()
		else
			r:Hide()
		end
	end
end
