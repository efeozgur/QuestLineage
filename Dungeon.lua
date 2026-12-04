-- Dungeon: one dungeon's page in the new interface (setting newUI; opened by the Dungeons list's "Open dungeon",
-- the current quest window's Dungeons tab, `QL.OpenDungeons`). The classic window keeps the old Dungeons page.
--   QL.DungeonPageData(ctx, area, tab, scope, faction, query) -> { counts = { quests, plan }, rows }   pure
--   QL.BuildDungeonPage(f, left, top) / QL.RenderDungeonPage()
-- Layout (the idea is Polestar's guide page: GPL, idea only): the dungeon's entrance map faded behind the title,
-- the things you do with a dungeon as buttons at once (start or add its route, point at the entrance, bosses and
-- loot), tabs Quests / Plan / Map, the quest cards in the Quests page's look, the quest's details on the right.
--   Quests: every quest of the dungeon and those that lead to it, each line says where it is done
--           (before you go in, inside, after), filters Inside / Outside and the faction.
--   Plan:   the dungeon's steps in the order of the route: before, inside, after (QL.DungeonPlan).
--   Map:    the dungeon's floors with your route (ZoneMap.lua ShowDungeon).
-- Settings: dungeonTab (quests | plan | map), dungeonScope (all | inside | outside), dungeonFaction.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local SIDE = 344
local HERO_H = 150
local ROW_H, ROW_GAP = 66, 8
local TABS = { "quests", "plan", "map" }
local TAB_LABEL = { quests = "Quests", plan = "Plan", map = "Map" }
local SCOPES = { { "all", "All" }, { "inside", "Inside" }, { "outside", "Outside" } }
local FACTIONS = { { "mine", "Mine" }, { "horde", "Horde" }, { "alliance", "Alliance" }, { "all", "All" } }
local STAGE_VERB = { pickup = "Pick up", objective = "Do", turnin = "Turn in" }
local REL_LABEL = { before = "Before the dungeon", breadcrumb = "Leads to it", after = "Opens after it" }

-- the data -----------------------------------------------------------------------------------------

local function factionOk(row, filter)
	if filter == "mine" then return row.mine ~= false end
	if filter == "all" then return true end
	return row.faction == filter or row.faction == "both"
end

function QL.DungeonPageData(ctx, area, tab, scope, faction, query)
	ctx = ctx or QL.Context()
	local data = { counts = { quests = 0, plan = 0 }, rows = {} }
	local related = QL.DungeonRelated and QL.DungeonRelated(area, ctx) or {}
	local plan = QL.DungeonPlan and QL.DungeonPlan(area, ctx) or { before = {}, inside = {}, after = {}, steps = {}, ids = {}, tooHigh = 0, locked = 0 }
	data.plan = plan
	data.counts.plan = #plan.steps
	local kept = {}
	for _, row in ipairs(related) do
		if (scope == "all" or row.place == scope) and factionOk(row, faction or "mine") then kept[#kept + 1] = row end
	end
	data.counts.quests = #kept
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	local function matches(id)
		if query == "" then return true end
		local title = QL.QuestTitle and QL.QuestTitle(id) or ""
		return tostring(title):lower():find(query, 1, true) ~= nil
	end
	if tab == "plan" then
		for _, part in ipairs({ { plan.before, "before" }, { plan.inside, "inside" }, { plan.after, "after" } }) do
			for _, step in ipairs(part[1]) do
				if matches(step.id) then
					data.rows[#data.rows + 1] = { id = step.id, stage = step.stage, part = part[2],
						status = QL.NodeStatus and QL.NodeStatus(step.id, ctx) or "available",
						level = QL.QuestLevel and QL.QuestLevel(step.id) }
				end
			end
		end
	elseif tab == "quests" then
		for _, row in ipairs(kept) do
			if matches(row.id) then
				local e = {}
				for k, v in pairs(row) do e[k] = v end
				e.xp = QL.QuestXPAt and QL.QuestXPAt(row.id, ctx.level) or nil
				data.rows[#data.rows + 1] = e
			end
		end
	end
	return data
end

-- the page ------------------------------------------------------------------------------------------

local page, selected

local function pickQuest(id, point)
	selected = id
	if point and QL.SetArrowTarget and not (QL.RouteActive and QL.RouteActive()) then pcall(QL.SetArrowTarget, id) end
	if page and page:IsShown() then QL.RenderDungeonPage() end
end
QL.DungeonPageSelect = pickQuest

-- a small row of switches: items = { { key, label } }, current key, setting name; re-draws on a click
local function switches(parent, items, width, setting, level)
	local T = QL.Theme
	local bar = { buttons = {} }
	for i, it in ipairs(items) do
		local b = T.ModernButton(parent, width, 28)
		b:SetFrameLevel(level)
		b.key = it[1]
		b.text = it[2]
		b:SetScript("OnClick", function(self) QL.Set(setting, self.key); QL.RenderDungeonPage() end)
		bar.buttons[i] = b
	end
	return bar
end

function QL.BuildDungeonPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	page.rows = {}
	-- the entrance map behind the title, fading into the page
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
	page.ui = CreateFrame("Frame", nil, page)
	page.ui:SetAllPoints(page)
	page.ui:SetFrameLevel(base + 4)
	page.back = T.ModernButton(page.ui, 110, 28)
	page.back:SetPoint("TOPLEFT", 32, -20)
	page.back:SetScript("OnClick", function()
		QL.DB().dungeonsArea = nil
		QL.ShowPage("dungeons") -- no dungeon open: the list
	end)
	page.title = T.Text(page.ui, 28, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -62)
	page.sub = T.Text(page.ui, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	-- what you do with a dungeon, at once: its route, its entrance, its bosses and loot
	page.route = T.ModernButton(page.ui, 190, 36, true)
	page.route:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(SIDE + 24), -20)
	page.route:SetFrameLevel(base + 6)
	page.route:SetScript("OnClick", function(self) if self.area and (self.count or 0) > 0 then QL.DungeonAddToRoute(self.area) end end)
	page.entrance = T.ModernButton(page.ui, 150, 36)
	page.entrance:SetPoint("RIGHT", page.route, "LEFT", -8, 0)
	page.entrance:SetFrameLevel(base + 6)
	page.entrance:SetScript("OnClick", function(self) if self.area then QL.DungeonPointEntrance(self.area) end end)
	page.loot = T.ModernButton(page.ui, 190, 30)
	page.loot:SetPoint("TOPRIGHT", page.route, "BOTTOMRIGHT", 0, -8)
	page.loot:SetFrameLevel(base + 6)
	page.loot:SetScript("OnClick", function(self)
		if not self.area then return end
		QL.DB().lootArea = self.area
		QL.ShowPage("loot")
	end)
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
		b:SetScript("OnClick", function(self) QL.Set("dungeonTab", self.tab); QL.RenderDungeonPage() end)
		page.tabs[i] = b
		x = x + 136
	end
	-- filters: where it is done, and whose quests
	page.filters = CreateFrame("Frame", nil, page)
	page.filters:SetPoint("TOPLEFT", 32, -(HERO_H + 50))
	page.filters:SetPoint("RIGHT", page, "RIGHT", -(SIDE + 24), 0)
	page.filters:SetHeight(30)
	page.filters:SetFrameLevel(base + 6)
	page.scope = switches(page.filters, SCOPES, 84, "dungeonScope", base + 7)
	local sx = 0
	for _, b in ipairs(page.scope.buttons) do b:SetPoint("TOPLEFT", page.filters, "TOPLEFT", sx, 0); sx = sx + 88 end
	page.faction = switches(page.filters, FACTIONS, 78, "dungeonFaction", base + 7)
	local fx = 0
	for i = #page.faction.buttons, 1, -1 do
		local b = page.faction.buttons[i]
		b:SetPoint("TOPRIGHT", page.filters, "TOPRIGHT", -fx, 0)
		fx = fx + 82
	end
	page.factionLabel = T.Text(page.filters, 11, C.dim)
	page.factionLabel:SetPoint("RIGHT", page.faction.buttons[1], "LEFT", -10, 0)
	-- the cards, or the map
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 32, -(HERO_H + 90))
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
	page:SetScript("OnShow", function() QL.RenderDungeonPage() end)
	page:Hide()
	f.dungeonView = page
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

-- the line under a quest's title: where it is done and how it hangs on the dungeon
local function whereText(row, T, C)
	local bits = {}
	if row.rel == "dungeon" then
		local outs = {}
		if row.pickupOut then outs[#outs + 1] = L("pick up outside") end
		if row.turninOut then outs[#outs + 1] = L("turn in outside") end
		bits[#bits + 1] = T.Hex(C.accent2) .. L("Inside") .. "|r" .. (#outs > 0 and (" (" .. table.concat(outs, ", ") .. ")") or "")
	elseif row.rel then
		bits[#bits + 1] = T.Hex(T.STATUS.ready) .. L(REL_LABEL[row.rel] or "Outside") .. "|r"
	end
	return bits
end

function QL.RenderDungeonPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local db = QL.DB()
	local area = db.dungeonsArea
	if type(area) ~= "number" then return end
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local tab = db.dungeonTab
	if tab ~= "plan" and tab ~= "map" then tab = "quests" end
	local scope = db.dungeonScope
	if scope ~= "inside" and scope ~= "outside" then scope = "all" end
	local faction = QL.DungeonFactionFilter and QL.DungeonFactionFilter() or "mine"
	if page.area ~= area then
		page.area = area
		selected = nil
		page.mapView = nil
	end
	local focus = QL.WindowFocus and QL.WindowFocus()
	if focus and focus ~= page.lastFocus then page.lastFocus = focus; selected = focus end
	local data = QL.DungeonPageData(ctx, area, tab, scope, faction, "")
	local d
	for _, e in ipairs(QL.DungeonOverview and QL.DungeonOverview(ctx) or {}) do if e.area == area then d = e; break end end
	local info = d or (QL.DungeonInfo and QL.DungeonInfo(area))
	page.back:SetLabel("‹  " .. L("Dungeons"))
	page.title:SetText(info and info.name or (QL.AreaName and QL.AreaName(area)) or ("#" .. area))
	-- the line under the title: kind, level, progress
	local bits = {}
	if d then
		bits[#bits + 1] = T.Hex(C.accent2) .. L(d.kind == "raid" and "Raid" or (d.kind == "battleground" and "Battleground" or "Dungeon")) .. "|r"
		if d.minLevel then bits[#bits + 1] = d.minLevel == d.maxLevel and L("Lv %d"):format(d.minLevel) or L("Lv %d–%d"):format(d.minLevel, d.maxLevel) end
		bits[#bits + 1] = d.total > 0 and (L("%d/%d done"):format(d.done, d.total) .. "  ·  " .. L("%d to take"):format(d.available)) or L("No quests for you")
	end
	page.sub:SetText(table.concat(bits, "  ·  "))
	-- the picture: the map the entrance stands on
	if page.hero then
		local pw = page:GetWidth()
		if type(pw) ~= "number" or pw <= 0 then pw = 1000 end
		local ent = info and info.entrances and info.entrances[1]
		page.hero:Set(nil, math.max(300, pw - SIDE), HERO_H, ent and ent.map or nil)
	end
	-- the buttons
	local hasEntrance = info and info.entrances and #info.entrances > 0
	page.entrance:SetLabel(L("Point at the entrance"))
	page.entrance:SetAlpha(hasEntrance and 1 or 0.4)
	page.entrance.area = area
	local toRoute = #(data.plan and data.plan.ids or {})
	local routeLabel = QL.RouteActive and QL.RouteActive() and L("Add to route") or L("Start a route")
	page.route:SetLabel(toRoute > 0 and (routeLabel .. "  ·  " .. L("%d quests"):format(toRoute)) or routeLabel)
	page.route:SetAlpha(toRoute > 0 and 1 or 0.4)
	page.route.area, page.route.count = area, toRoute
	page.loot:SetLabel(L("Bosses and loot"))
	page.loot.area = area
	-- tabs and filters
	for _, b in ipairs(page.tabs) do
		local n = b.tab == "quests" and data.counts.quests or (b.tab == "plan" and data.counts.plan or nil)
		b:SetLabel(L(TAB_LABEL[b.tab]) .. (n and ("  " .. n) or ""))
		b:SetActive(b.tab == tab)
	end
	local showFilters = tab == "quests"
	page.filters:SetShown(showFilters)
	for _, b in ipairs(page.scope.buttons) do b:SetLabel(L(b.text)); b:SetActive(b.key == scope) end
	for _, b in ipairs(page.faction.buttons) do b:SetLabel(L(b.text)); b:SetActive(b.key == faction) end
	page.factionLabel:SetText(L("Quests of:"))
	page.list:ClearAllPoints()
	page.list:SetPoint("TOPLEFT", 32, -(HERO_H + (showFilters and 90 or 52)))
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 24), 16)
	-- the map tab
	local showMap = tab == "map" and page.map ~= nil
	page.holder:SetShown(showMap)
	page.list:SetShown(not showMap)
	if showMap then
		if not page.mapView or page.mapView.area ~= area then page.mapView = { area = area } end
		page.map:ShowDungeon(page.mapView, page.mapShown ~= area)
		page.mapShown = area
	elseif page.map then
		page.map:Hide()
		page.mapShown = nil
	end
	-- the cards
	local found
	for _, r in ipairs(data.rows) do if r.id == selected then found = true end end
	if not found and not showMap then selected = data.rows[1] and data.rows[1].id or nil end
	local mySide
	if UnitFactionGroup then
		local ok, fct = pcall(UnitFactionGroup, "player")
		mySide = ok and type(fct) == "string" and fct:lower() or nil
	end
	for i, q in ipairs(data.rows) do
		local r = page.rows[i]
		if not r then
			r = QL.QuestCardNew(page.list.child, function(id) QL.DungeonPageSelect(id, true) end)
			page.rows[i] = r
		end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
		-- the line under the title: where it is done, its chain and its route stop
		local sub = {}
		if q.stage then
			sub[#sub + 1] = T.Hex(C.accent2) .. L(STAGE_VERB[q.stage] or q.stage) .. "|r"
			sub[#sub + 1] = L(q.part == "before" and "Before you go in" or (q.part == "inside" and "Inside the dungeon" or "After: turn in outside"))
		else
			for _, w in ipairs(whereText(q, T, C)) do sub[#sub + 1] = w end
		end
		local chain = QL.ChainSummary and QL.ChainSummary(q.id, ctx)
		if chain then sub[#sub + 1] = L("Chain %d/%d"):format(chain.index, chain.total) end
		local stop = QL.RouteStop and QL.RouteStop(q.id)
		if stop then sub[#sub + 1] = T.Hex(C.accent) .. L("Route stop %d"):format(stop) .. "|r" end
		q.sub = table.concat(sub, "  ·  ")
		q.prefix = QL.FactionMarkup and q.faction and (QL.FactionMarkup(q.faction, 13) .. " ") or nil
		QL.QuestCardFill(r, q, ctx, q.id == selected)
		if q.mine == false and q.faction ~= "both" and mySide and q.faction ~= mySide then r.pill:SetText(L("Other faction"), C.muted) end
		r:Show()
	end
	for i = #data.rows + 1, #page.rows do page.rows[i]:Hide(); page.rows[i].questId = nil end
	page.empty:SetShown(not showMap and #data.rows == 0)
	if #data.rows == 0 then
		page.empty:SetText(tab == "plan" and L("Nothing to plan here right now.") or L("No quests for your character here."))
	end
	page.list:SetContentHeight(#data.rows * (ROW_H + ROW_GAP) + 8)
	showDetail(selected)
end
