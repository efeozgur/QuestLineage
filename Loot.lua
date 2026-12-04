-- Loot: the new interface's two loot pages (setting newUI; the rail's Loot button, the dungeon page's "Bosses and loot").
--   List:   the dungeons and raids with the gear they drop for you: categories (For your level, Dungeons, Raids,
--           Upgrades for you), cards with the item count and the upgrades, a panel with the entrance map and the buttons.
--   Dungeon: the bosses in a column, the picked boss's gear as cards in the middle, and on the right what helps you here,
--           the boss's quests and the pinned item. The loot itself (what drops, what is an upgrade, the item cards and
--           the right-hand pane) is Window.lua's (QL.LootData, QL.LootShowPanel, QL.LootShowSide): only the page is new.
--   QL.LootListData(ctx, cat, query) -> { counts = { level, dungeon, raid, ups }, rows = { { d, sum } } }   pure (given QL.LootSummary)
--   QL.BuildLootListPage / QL.RenderLootListPage, QL.BuildLootPage / QL.RenderLootPage
-- The idea is Polestar's guide page (GPL, idea only). Settings: lootCat; the dungeon is lootArea.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local PANEL_W = 400
local CAT_W = 230
local CAT_MIN_PAGE = 1150
local HERO_H = 190
local SIDE = 344
local TOP_H = 120

local CATS = { "level", "dungeon", "raid", "ups" }
local CAT_LABEL = { level = "For your level", dungeon = "Dungeons", raid = "Raids", ups = "Upgrades for you" }
local KIND_LABEL = { dungeon = "Dungeon", raid = "Raid" }

local function rgb(c, a) return c[1], c[2], c[3], a or 1 end

local function levelText(d)
	if not d.minLevel then return nil end
	return d.minLevel == d.maxLevel and L("Lv %d"):format(d.minLevel) or L("Lv %d–%d"):format(d.minLevel, d.maxLevel)
end

-- the data -----------------------------------------------------------------------------------------

function QL.LootListData(ctx, cat, query)
	ctx = ctx or QL.Context()
	local lists = { level = {}, dungeon = {}, raid = {}, ups = {} }
	local missing = {}
	for _, d in ipairs(QL.DungeonOverview and QL.DungeonOverview(ctx) or {}) do
		if d.kind ~= "battleground" then
			local sum = QL.LootSummary and QL.LootSummary(d.area, ctx)
			if not sum then missing[#missing + 1] = d.area end
			local e = { d = d, sum = sum or { total = 0, ups = 0, waiting = true } }
			if lists[d.kind] then lists[d.kind][#lists[d.kind] + 1] = e end
			if d.minLevel and ctx.level then
				local _, where = QL.ZoneBand(d.minLevel, d.maxLevel, ctx.level)
				if where == "inside" then lists.level[#lists.level + 1] = e end
			end
			if e.sum.ups > 0 then lists.ups[#lists.ups + 1] = e end
		end
	end
	-- the ones with upgrades for you first, then by level
	for _, list in pairs(lists) do
		table.sort(list, function(a, b)
			if a.sum.ups ~= b.sum.ups then return a.sum.ups > b.sum.ups end
			if (a.d.minLevel or 0) ~= (b.d.minLevel or 0) then return (a.d.minLevel or 0) < (b.d.minLevel or 0) end
			return tostring(a.d.name) < tostring(b.d.name)
		end)
	end
	local data = { counts = {}, rows = {}, missing = missing }
	for _, c in ipairs(CATS) do data.counts[c] = #lists[c] end
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	for _, e in ipairs(lists[cat] or lists.level) do
		if query == "" or tostring(e.d.name):lower():find(query, 1, true) then data.rows[#data.rows + 1] = e end
	end
	return data
end

-- the list ------------------------------------------------------------------------------------------

local list, query = nil, ""

local function openLoot(d)
	if not d then return end
	QL.DB().lootArea = d.area
	QL.ShowPage("loot")
end

function QL.BuildLootListPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	local page = CreateFrame("Frame", nil, f)
	list = page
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
	-- categories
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
		QL.RenderLootListPage()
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
		b:SetScript("OnClick", function(self) QL.Set("lootCat", self.key); QL.RenderLootListPage() end)
		cat.rows[i] = b
	end
	page.title = T.Text(page, 28, C.text, nil, true)
	page.sub = T.Text(page, 13, C.muted)
	page.scroll = T.Scroll(page)
	page.empty = T.Text(page.scroll.child, 13, C.dim)
	page.empty:SetWidth(460)
	page.empty:SetJustifyH("LEFT")
	page.rowsPool = {}
	-- the panel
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
	for i = 1, 4 do
		local y = -(HERO_H + 98 + (i - 1) * 26)
		local k = T.Text(d.ui, 12, C.muted); k:SetPoint("TOPLEFT", 24, y)
		local v = T.Text(d.ui, 12, C.text, nil, true); v:SetPoint("TOPRIGHT", -24, y); v:SetJustifyH("RIGHT")
		d.facts[i] = { k = k, v = v }
	end
	d.open = T.ModernButton(d.ui, PANEL_W - 48, 40, true)
	d.open:SetPoint("BOTTOMLEFT", 24, 70)
	d.open:SetScript("OnClick", function(self) openLoot(self.dungeon) end)
	d.quests = T.ModernButton(d.ui, PANEL_W - 48, 36)
	d.quests:SetPoint("BOTTOMLEFT", 24, 22)
	d.quests:SetScript("OnClick", function(self)
		if not self.dungeon then return end
		QL.DB().dungeonsArea = self.dungeon.area
		QL.ShowPage("dungeons")
	end)
	page.detail = d
	page:SetScript("OnSizeChanged", function(self)
		local w = self:GetWidth()
		if type(w) == "number" and w > 0 and w ~= self.lastWidth and self:IsShown() then self.lastWidth = w; QL.RenderLootListPage() end
	end)
	page:SetScript("OnShow", function() QL.RenderLootListPage() end)
	page:Hide()
	f.lootListView = page
	return page
end

local function listRow(page, i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.rowsPool[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.scroll.child)
	r:SetHeight(60)
	r.face = T.RoundCard(r, C.card, C.line, 8)
	r.name = T.Text(r, 14, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 18, -12)
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 18, -34)
	r.chip = T.Text(r, 13, C.text, nil, true)
	r.chip:SetPoint("RIGHT", -18, 0)
	r.chip:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self) self.face:SetFill(C.cardHover) end)
	r:SetScript("OnLeave", function(self) self.face:SetFill(C.card) end)
	r:SetScript("OnClick", function(self)
		if not self.dungeon then return end
		if page.pickedArea == self.dungeon.area then openLoot(self.dungeon)
		else page.pickedArea = self.dungeon.area; QL.RenderLootListPage() end
	end)
	page.rowsPool[i] = r
	return r
end

local function fillPanel(d, e)
	for _, p in ipairs(d.pills) do p:Hide() end
	for _, f in ipairs(d.facts) do f.k:SetText(""); f.v:SetText("") end
	local dg = e and e.d
	d.dungeon, d.open.dungeon, d.quests.dungeon = dg, dg, dg
	if not dg then
		if d.pic then d.pic:Set(nil) end
		d.name:SetText(L("Nothing matches."))
		d.kind:SetText("")
		d.open:Hide(); d.quests:Hide()
		return
	end
	local ent = dg.entrances and dg.entrances[1]
	if d.pic then d.pic:Set(nil, PANEL_W - 1, HERO_H, ent and ent.map or nil) end
	d.name:SetText(dg.name)
	d.kind:SetText(L(KIND_LABEL[dg.kind] or "Dungeon"))
	if levelText(dg) then
		d.pills[1]:SetText(levelText(dg), nil)
		d.pills[1]:ClearAllPoints(); d.pills[1]:SetPoint("TOPLEFT", 24, -(HERO_H + 44)); d.pills[1]:Show()
	end
	local sum = e.sum
	local facts = {}
	facts[#facts + 1] = { L("Items"), sum.waiting and "…" or (sum.total > 0 and tostring(sum.total) or L("No gear known yet")) }
	facts[#facts + 1] = { L("Upgrades for you"), sum.waiting and "…" or tostring(sum.ups) }
	local where = ent and ent.map and QL.MapName and QL.MapName(ent.map)
	facts[#facts + 1] = { L("Entrance"), where or L("not known") }
	for i, fct in ipairs(facts) do d.facts[i].k:SetText(fct[1]); d.facts[i].v:SetText(fct[2]) end
	d.open:Show(); d.open:SetLabel(L("Open loot"))
	d.quests:Show(); d.quests:SetLabel(L("Dungeon quests"))
end

function QL.RenderLootListPage()
	local page = list
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local db = QL.DB()
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local cat = db.lootCat
	local known = false
	for _, c in ipairs(CATS) do if c == cat then known = true end end
	if not known then cat = "level" end
	local data = QL.LootListData(ctx, cat, query)
	-- the counts not known yet: worked out in the background, the list shows "…" until then
	if #data.missing > 0 and QL.LootComputeSummaries then QL.LootComputeSummaries(ctx, data.missing) end
	local pw = page:GetWidth()
	if type(pw) ~= "number" or pw <= 0 then pw = 1500 end
	local showCats = pw >= CAT_MIN_PAGE
	page.cat:SetShown(showCats)
	local left = showCats and CAT_W or 0
	local midW = math.max(300, pw - left - PANEL_W - 56)
	page.title:ClearAllPoints(); page.title:SetPoint("TOPLEFT", left + 28, -28)
	page.sub:ClearAllPoints(); page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.scroll:ClearAllPoints()
	page.scroll:SetPoint("TOPLEFT", page, "TOPLEFT", left + 28, -112)
	page.scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(PANEL_W + 28), 16)
	page.scroll.child:SetWidth(midW)
	page.title:SetText(L("Loot"))
	local ups = 0
	for _, e in ipairs(data.rows) do if e.sum.ups > 0 then ups = ups + 1 end end
	page.sub:SetText(L("%d places · %d with upgrades for you"):format(#data.rows, ups))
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
	local pr
	for _, e in ipairs(data.rows) do if e.d.area == page.pickedArea then pr = e end end
	pr = pr or data.rows[1]
	page.pickedArea = pr and pr.d.area or nil
	fillPanel(page.detail, pr)
	for _, r in ipairs(page.rowsPool) do r:Hide() end
	for i, e in ipairs(data.rows) do
		local r = listRow(page, i)
		local dg, sum = e.d, e.sum
		r.dungeon = dg
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.scroll.child, "TOPLEFT", 0, -(i - 1) * 66)
		r:SetWidth(midW)
		r.name:SetText(dg.name)
		r.name:SetTextColor(rgb((sum.total > 0 or sum.waiting) and C.text or C.muted))
		local bits = { levelText(dg) }
		bits[#bits + 1] = sum.waiting and "…" or (sum.total > 0 and L("%d items"):format(sum.total) or L("No gear known yet"))
		r.sub:SetText(table.concat(bits, "  ·  "))
		local up = T.STATUS.done
		r.chip:SetText(sum.ups > 0 and ("▲ " .. sum.ups) or "")
		r.chip:SetTextColor(up[1], up[2], up[3], 1)
		r.face:SetLine(dg.area == page.pickedArea and C.accent or C.line)
		r:Show()
	end
	page.empty:ClearAllPoints(); page.empty:SetPoint("TOPLEFT", page.scroll.child, "TOPLEFT", 4, -12)
	page.empty:SetShown(#data.rows == 0)
	if #data.rows == 0 then page.empty:SetText(L("Nothing matches.")) end
	page.scroll:SetContentHeight(#data.rows * 66 + 8)
end

-- one dungeon's loot ----------------------------------------------------------------------------------

local lootPage

function QL.BuildLootPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	local page = CreateFrame("Frame", nil, f)
	lootPage = page
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	page.hero = QL.MapPicture and QL.MapPicture(page)
	if page.hero then
		page.hero.frame:SetPoint("TOPLEFT", 0, 0)
		page.hero.frame:SetFrameLevel(base + 1)
		page.hero.frame:SetAlpha(0.45)
	end
	page.fade = CreateFrame("Frame", nil, page)
	page.fade:SetPoint("TOPLEFT", 0, 0); page.fade:SetPoint("TOPRIGHT", -SIDE, 0)
	page.fade:SetHeight(TOP_H)
	page.fade:SetFrameLevel(base + 2)
	local ft = page.fade:CreateTexture(nil, "ARTWORK")
	ft:SetAllPoints(page.fade)
	ft:SetTexture(T.WHITE)
	T.Gradient(ft, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, { C.bg[1], C.bg[2], C.bg[3], 0.35 })
	page.ui = CreateFrame("Frame", nil, page)
	page.ui:SetAllPoints(page)
	page.ui:SetFrameLevel(base + 4)
	page.back = T.ModernButton(page.ui, 110, 28)
	page.back:SetPoint("TOPLEFT", 32, -14)
	page.back:SetScript("OnClick", function()
		QL.DB().lootArea = nil
		QL.ShowPage("loot")
	end)
	page.quests = T.ModernButton(page.ui, 170, 28)
	page.quests:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(SIDE + 24), -14)
	page.quests:SetFrameLevel(base + 6)
	page.quests:SetScript("OnClick", function(self)
		if not self.area then return end
		QL.DB().dungeonsArea = self.area
		QL.ShowPage("dungeons")
	end)
	page.title = T.Text(page.ui, 26, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -50)
	page.sub = T.Text(page.ui, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
	-- the bosses
	page.bossScroll = T.Scroll(page)
	page.bossScroll:SetPoint("TOPLEFT", 24, -(TOP_H + 8))
	page.bossScroll:SetPoint("BOTTOMLEFT", 24, 16)
	page.bossScroll:SetWidth(284)
	page.bossScroll:SetFrameLevel(base + 6)
	page.bossRows = {}
	page.empty = T.Text(page.bossScroll.child, 12, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -10)
	page.empty:SetWidth(270)
	page.empty:SetJustifyH("LEFT")
	-- the picked boss's gear, in the middle
	page.holder = CreateFrame("Frame", nil, page)
	page.holder:SetPoint("TOPLEFT", 320, -(TOP_H + 8))
	page.holder:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 8), 16)
	page.holder:SetFrameLevel(base + 5)
	page.panel = QL.LootBuildPanel and QL.LootBuildPanel(page.holder) or nil
	-- what helps you here, the boss's quests, the pinned item: on the right
	page.sideHolder = CreateFrame("Frame", nil, page)
	page.sideHolder:SetPoint("TOPRIGHT", 0, 0); page.sideHolder:SetPoint("BOTTOMRIGHT", 0, 0)
	page.sideHolder:SetWidth(SIDE)
	page.sideHolder:SetFrameLevel(base + 5)
	page.side = QL.LootBuildSide and QL.LootBuildSide(page.sideHolder) or nil
	if page.side then
		page.side:ClearAllPoints()
		page.side:SetAllPoints(page.sideHolder)
	end
	page:SetScript("OnShow", function() QL.RenderLootPage() end)
	page:SetScript("OnSizeChanged", function(self)
		local w = self:GetWidth()
		if type(w) == "number" and w > 0 and w ~= self.lastWidth and self:IsShown() then self.lastWidth = w; QL.RenderLootPage() end
	end)
	page:Hide()
	f.lootView = page
	return page
end

local function bossRow(page, i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.bossRows[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.bossScroll.child)
	r:SetHeight(66)
	r.face = T.RoundCard(r, C.card, C.line, 10)
	r.pic = QL.LootBossFace and QL.LootBossFace(r, 46)
	if r.pic then r.pic:SetPoint("LEFT", 12, 0) end
	r.name = T.Text(r, 13, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 70, -14)
	r.name:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r.name:SetJustifyH("LEFT")
	if r.name.SetWordWrap then r.name:SetWordWrap(false) end
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 70, -36)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r.sub:SetJustifyH("LEFT")
	r:SetScript("OnEnter", function(self) if not self.picked then self.face:SetFill(C.cardHover) end end)
	r:SetScript("OnLeave", function(self) if not self.picked then self.face:SetFill(C.card) end end)
	r:SetScript("OnClick", function(self)
		if not self.index then return end
		QL.LootPick(QL.DB().lootArea, self.index)
		QL.RenderLootPage()
	end)
	page.bossRows[i] = r
	return r
end

function QL.RenderLootPage()
	local page = lootPage
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local area = QL.DB().lootArea
	if type(area) ~= "number" then return end
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local ctx = QL.Context()
	local info = QL.DungeonInfo and QL.DungeonInfo(area)
	local data = QL.LootData(nil, area, ctx)
	page.lootData = data -- (DungeonRoute.lua redraws when an item it shows arrives)
	page.back:SetLabel("‹  " .. L("Loot"))
	page.title:SetText(info and info.name or ("#" .. area))
	local bosses = 0
	for _, e in ipairs(data.entries) do if not e.other then bosses = bosses + 1 end end
	page.sub:SetText(L("%d items from %d bosses"):format(data.total, bosses)
		.. (data.upCount > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. L("▲ %d upgrades for you"):format(data.upCount) .. "|r") or "")
		.. (data.above > 0 and ("  ·  " .. T.Hex(C.dim) .. L("%d above your level hidden"):format(data.above) .. "|r") or ""))
	page.quests:SetLabel(L("Dungeon quests"))
	page.quests.area = area
	if page.hero then
		local pw = page:GetWidth()
		if type(pw) ~= "number" or pw <= 0 then pw = 1000 end
		local ent = info and info.entrances and info.entrances[1]
		page.hero:Set(nil, math.max(300, pw - SIDE), TOP_H, ent and ent.map or nil)
	end
	-- the bosses
	for _, r in ipairs(page.bossRows) do r:Hide() end
	for n, e in ipairs(data.entries) do
		local r = bossRow(page, n)
		r.index = n
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.bossScroll.child, "TOPLEFT", 0, -(n - 1) * 72)
		r:SetPoint("RIGHT", page.bossScroll, "RIGHT", -8, 0)
		r.picked = n == data.pick
		r.face:SetFill(r.picked and C.cardHover or C.card)
		r.face:SetLine(r.picked and C.accent or C.line)
		if r.pic then r.pic:Set(e.npc, e.level, e.levelApprox) end
		r.name:SetText(e.name)
		r.name:SetTextColor(rgb(e.other and C.muted or C.text))
		r.sub:SetText(L("%d items"):format(#e.items)
			.. (e.upCount > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. "▲ " .. e.upCount .. "|r") or ""))
		r:Show()
	end
	page.empty:SetShown(#data.entries == 0)
	if #data.entries == 0 then page.empty:SetText(L("No gear known for this dungeon yet.")) end
	page.bossScroll:SetContentHeight(#data.entries * 72 + 8)
	page.lootShown = { total = data.total, bosses = #data.entries, upgrades = data.upCount, pick = data.pick }
	-- the gear and the right-hand pane
	if page.panel and QL.LootShowPanel then QL.LootShowPanel(page.panel, data, area) end
	if page.side and QL.LootShowSide then QL.LootShowSide(page.side, data, area, ctx) end
end
