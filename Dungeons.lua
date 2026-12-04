-- Dungeons list: the new interface's Dungeons page while no dungeon is open (setting newUI). The idea is
-- the same as Home's: a category column (For your level, Dungeons, Raids, Battlegrounds, with counts and a
-- search box), the list in the middle, and a detail panel on the right with the dungeon's entrance map as a
-- faded header, tags, facts and the buttons. A dungeon itself ("Open dungeon") is the old Dungeons page for
-- now (map floors, scopes, plan, route buttons).
--   QL.DungeonsPageData(ctx, cat, query) -> { counts = { level, dungeon, raid, battleground }, rows }   pure
--   QL.BuildDungeonsPage(f, left, top) / QL.RenderDungeonsPage()
-- Settings: dungeonsCat.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local PANEL_W = 400
local CAT_W = 230
local CAT_MIN_PAGE = 1150
local HERO_H = 190

local CATS = { "level", "dungeon", "raid", "battleground" }
local CAT_LABEL = { level = "For your level", dungeon = "Dungeons", raid = "Raids", battleground = "Battlegrounds" }
local KIND_LABEL = { dungeon = "Dungeon", raid = "Raid", battleground = "Battleground" }

-- the data -----------------------------------------------------------------------------------------

-- a dungeon is "for your level" when your level is inside its band (never a battleground)
local function forLevel(d, ctx)
	if d.kind == "battleground" or not d.minLevel or not ctx.level then return false end
	local _, where = QL.ZoneBand(d.minLevel, d.maxLevel, ctx.level)
	return where == "inside"
end

function QL.DungeonsPageData(ctx, cat, query)
	ctx = ctx or QL.Context()
	local lists = { level = {}, dungeon = {}, raid = {}, battleground = {} }
	for _, d in ipairs(QL.DungeonOverview and QL.DungeonOverview(ctx) or {}) do
		if lists[d.kind] then lists[d.kind][#lists[d.kind] + 1] = d end
		if forLevel(d, ctx) then lists.level[#lists.level + 1] = d end
	end
	local data = { counts = {}, rows = {} }
	for _, c in ipairs(CATS) do data.counts[c] = #lists[c] end
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	for _, d in ipairs(lists[cat] or lists.level) do
		if query == "" or tostring(d.name):lower():find(query, 1, true) then data.rows[#data.rows + 1] = d end
	end
	return data
end

local function levelText(d)
	if not d.minLevel then return nil end
	return d.minLevel == d.maxLevel and L("Lv %d"):format(d.minLevel) or L("Lv %d–%d"):format(d.minLevel, d.maxLevel)
end

-- the page ------------------------------------------------------------------------------------------

local page
local query = ""

local function rgb(c, a) return c[1], c[2], c[3], a or 1 end

local render

local function openDungeon(d)
	if not d then return end
	QL.DB().dungeonsArea = d.area
	QL.ShowPage("dungeons")
end

function QL.BuildDungeonsPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	local glow = page:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(T.WHITE)
	glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT")
	glow:SetHeight(170)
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
		b:SetScript("OnClick", function(self) QL.Set("dungeonsCat", self.key); render() end)
		cat.rows[i] = b
	end

	-- the middle
	page.title = T.Text(page, 28, C.text, nil, true)
	page.sub = T.Text(page, 13, C.muted)
	page.list = T.Scroll(page)
	page.empty = T.Text(page.list.child, 13, C.dim)
	page.empty:SetWidth(460)
	page.empty:SetJustifyH("LEFT")
	page.rowsPool = {}

	-- the detail panel
	local d = CreateFrame("Frame", nil, page)
	d:SetPoint("TOPRIGHT", 0, 0); d:SetPoint("BOTTOMRIGHT", 0, 0)
	d:SetWidth(PANEL_W)
	d:SetFrameLevel(base + 2)
	local pc = { C.card[1] * 0.85, C.card[2] * 0.85, C.card[3] * 0.85 }
	T.Fill(d, { pc[1], pc[2], pc[3], 1 })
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
	d.fade = CreateFrame("Frame", nil, d)
	d.fade:SetPoint("TOPLEFT", 1, 0); d.fade:SetPoint("TOPRIGHT", 0, 0)
	d.fade:SetHeight(HERO_H)
	d.fade:SetFrameLevel(base + 4)
	local ft = d.fade:CreateTexture(nil, "ARTWORK")
	ft:SetAllPoints(d.fade)
	ft:SetTexture(T.WHITE)
	T.Gradient(ft, "VERTICAL", { pc[1], pc[2], pc[3], 1 }, { pc[1], pc[2], pc[3], 0.05 })
	d.ui = CreateFrame("Frame", nil, d)
	d.ui:SetAllPoints(d)
	d.ui:SetFrameLevel(base + 6)
	d.name = T.Text(d.ui, 22, C.text, nil, true)
	d.name:SetPoint("TOPLEFT", 24, -(HERO_H - 52))
	d.name:SetWidth(PANEL_W - 48)
	d.name:SetJustifyH("LEFT")
	d.kind = T.Text(d.ui, 12, C.accent, nil, true)
	d.kind:SetPoint("TOPLEFT", 24, -(HERO_H + 16))
	d.pills = {}
	for i = 1, 3 do local p = T.Pill(d.ui); p:Hide(); d.pills[i] = p end
	d.rule = d.ui:CreateTexture(nil, "ARTWORK")
	d.rule:SetTexture(T.WHITE)
	d.rule:SetPoint("TOPLEFT", 24, -(HERO_H + 82)); d.rule:SetPoint("TOPRIGHT", -24, -(HERO_H + 82)); d.rule:SetHeight(1)
	T.Color(d.rule, C.line)
	d.facts = {}
	for i = 1, 6 do
		local y = -(HERO_H + 98 + (i - 1) * 26)
		local k = T.Text(d.ui, 12, C.muted); k:SetPoint("TOPLEFT", 24, y)
		local v = T.Text(d.ui, 12, C.text, nil, true); v:SetPoint("TOPRIGHT", -24, y); v:SetJustifyH("RIGHT")
		d.facts[i] = { k = k, v = v }
	end
	d.open = T.ModernButton(d.ui, PANEL_W - 48, 40, true)
	d.open:SetPoint("BOTTOMLEFT", 24, 70)
	d.open:SetScript("OnClick", function(self) openDungeon(self.dungeon) end)
	d.entrance = T.ModernButton(d.ui, PANEL_W - 48, 36)
	d.entrance:SetPoint("BOTTOMLEFT", 24, 22)
	d.entrance:SetScript("OnClick", function(self) if self.dungeon and QL.DungeonPointEntrance then QL.DungeonPointEntrance(self.dungeon.area) end end)
	page.detail = d

	page:SetScript("OnSizeChanged", function(self)
		local w = self:GetWidth()
		if type(w) == "number" and w > 0 and w ~= self.lastWidth and self:IsShown() then self.lastWidth = w; render() end
	end)
	page:SetScript("OnShow", function() render() end)
	page:Hide()
	f.dungeonsView = page
	return page
end

local function listRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.rowsPool[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(56)
	r.face = T.RoundCard(r, C.card, C.line, 8)
	r.name = T.Text(r, 14, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 18, -11)
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 18, -32)
	r.chip = T.Text(r, 12, C.accent, nil, true)
	r.chip:SetPoint("RIGHT", -18, 0)
	r.chip:SetJustifyH("RIGHT")
	r.bar = T.Bar(r, 3)
	r.bar:SetPoint("BOTTOMLEFT", 18, 6)
	r.bar:SetPoint("BOTTOMRIGHT", -18, 6)
	r:SetScript("OnEnter", function(self) self.face:SetFill(C.cardHover) end)
	r:SetScript("OnLeave", function(self) self.face:SetFill(C.card) end)
	r:SetScript("OnClick", function(self)
		if not self.dungeon then return end
		if page.pickedArea == self.dungeon.area then openDungeon(self.dungeon)
		else page.pickedArea = self.dungeon.area; render() end
	end)
	page.rowsPool[i] = r
	return r
end

local function fillPanel(d, r, ctx)
	local C = QL.Theme.C
	for _, p in ipairs(d.pills) do p:Hide() end
	for _, f in ipairs(d.facts) do f.k:SetText(""); f.v:SetText("") end
	d.dungeon, d.open.dungeon, d.entrance.dungeon = r, r, r
	if not r then
		if d.pic then d.pic:Set(nil) end
		d.name:SetText(L("No dungeon quests for your character found."))
		d.kind:SetText("")
		d.open:Hide(); d.entrance:Hide()
		return
	end
	-- the picture: the map the entrance stands on
	local ent = r.entrances and r.entrances[1]
	if d.pic then d.pic:Set(nil, PANEL_W - 1, HERO_H, ent and ent.map or nil) end
	d.name:SetText(r.name)
	d.kind:SetText(L(KIND_LABEL[r.kind] or "Dungeon"))
	local tags = { levelText(r) }
	for i, text in ipairs(tags) do
		local p = d.pills[i]
		p:SetText(text, nil)
		p:ClearAllPoints(); p:SetPoint("TOPLEFT", 24, -(HERO_H + 44)); p:Show()
	end
	local facts = {}
	if r.total > 0 then
		facts[#facts + 1] = { L("Quests"), tostring(r.total) }
		facts[#facts + 1] = { L("Done"), r.done .. "/" .. r.total }
		facts[#facts + 1] = { L("To take"), tostring(r.available) }
		facts[#facts + 1] = { L("In your log"), tostring(r.active) }
	else
		facts[#facts + 1] = { L("Quests"), L("No quests for you") }
	end
	local where = ent and ent.map and QL.MapName and QL.MapName(ent.map)
	facts[#facts + 1] = { L("Entrance"), where or L("not known") }
	for i, fct in ipairs(facts) do d.facts[i].k:SetText(fct[1]); d.facts[i].v:SetText(fct[2]) end
	d.open:Show(); d.open:SetLabel(L("Open dungeon"))
	d.entrance:Show(); d.entrance:SetLabel(L("Point at the entrance"))
end

function render()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local db = QL.DB()
	local cat = db.dungeonsCat
	local known = false
	for _, c in ipairs(CATS) do if c == cat then known = true end end
	if not known then cat = "level" end
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local data = QL.DungeonsPageData(ctx, cat, query)
	local pw = page:GetWidth()
	if type(pw) ~= "number" or pw <= 0 then pw = 1500 end
	local showCats = pw >= CAT_MIN_PAGE
	page.cat:SetShown(showCats)
	local left = showCats and CAT_W or 0
	local midW = math.max(300, pw - left - PANEL_W - 56)
	page.title:ClearAllPoints(); page.title:SetPoint("TOPLEFT", left + 28, -28)
	page.sub:ClearAllPoints(); page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.list:ClearAllPoints()
	page.list:SetPoint("TOPLEFT", page, "TOPLEFT", left + 28, -112)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(PANEL_W + 28), 16)
	page.list.child:SetWidth(midW)
	page.title:SetText(L("Dungeons"))
	local open = 0
	for _, d in ipairs(data.rows) do if d.available + d.active > 0 then open = open + 1 end end
	page.sub:SetText(L("%d places · %d with quests to take"):format(#data.rows, open))
	page.cat.search:SetPlaceholder(L("Search dungeons..."))
	page.cat.search.hint:SetShown((page.cat.search:GetText() or "") == "")
	for _, b in ipairs(page.cat.rows) do
		local on = b.key == cat
		b.on = on
		b.name:SetText(L(CAT_LABEL[b.key]))
		b.name:SetTextColor(rgb(on and C.accent or C.text))
		b.count:SetText(tostring(data.counts[b.key] or 0))
		b.face:SetFill(on and { 0.12, 0.15, 0.28, 1 } or { 0, 0, 0, 0 })
	end
	-- the panel's dungeon: the picked one if it is listed, else the first
	local pr
	for _, d in ipairs(data.rows) do if d.area == page.pickedArea then pr = d end end
	pr = pr or data.rows[1]
	page.pickedArea = pr and pr.area or nil
	fillPanel(page.detail, pr, ctx)
	-- the rows
	for _, r in ipairs(page.rowsPool) do r:Hide() end
	for i, d in ipairs(data.rows) do
		local r = listRow(i)
		r.dungeon = d
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * 62)
		r:SetWidth(midW)
		r.name:SetText(d.name)
		r.name:SetTextColor(rgb((d.available + d.active > 0 or d.total == 0) and C.text or C.muted))
		local parts = { levelText(d) }
		parts[#parts + 1] = d.total > 0 and L("%d/%d done"):format(d.done, d.total) or L("No quests for you")
		if d.active > 0 then parts[#parts + 1] = L("%d in your log"):format(d.active) end
		r.sub:SetText(table.concat(parts, "  ·  "))
		r.chip:SetText(d.available > 0 and L("%d to take"):format(d.available) or "")
		if d.total > 0 then r.bar:SetValue(d.done / d.total, d.done >= d.total and T.STATUS.done or nil); r.bar:Show() else r.bar:Hide() end
		r.face:SetLine(d.area == page.pickedArea and C.accent or C.line)
		r:Show()
	end
	page.empty:ClearAllPoints(); page.empty:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 4, -12)
	page.empty:SetShown(#data.rows == 0)
	if #data.rows == 0 then page.empty:SetText(query ~= "" and L("No region matches your search.") or L("No dungeon quests for your character found.")) end
	page.list:SetContentHeight(#data.rows * 62 + 8)
end

function QL.RenderDungeonsPage() render() end
