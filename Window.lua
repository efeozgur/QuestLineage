-- The QuestLineage window.
--
--  ┌ header ─ logo · title ──────────────────────────────────────────────────── × ┐
--  │ rail │ list                │ chain: first quest  +XP ▬▬░ │ detail panel    │
--  │ ≡    │ Durotar             ├─────────────────────────────┤ (Inspector.lua) │
--  │ Görev│ 12 quests · 3 log   │                             │  3D giver       │
--  │ ∞    │ ▌quest row   +450   │  family tree (Tree.lua)     │  objective      │
--  │ Zinc.│  quest row   +300   │                             │  tasks, people  │
--  │ ◆    │  ...                ├─────────────────────────────┤  rewards, chain │
--  │ Sınıf│                     │ legend                      │  actions        │
--  │ ⌕ Ara│                     │                             │                 │
--  └──────┴─────────────────────┴─────────────────────────────┴─────────────────┘
--
-- The rail on the left picks the list: Quests (normal quests, most XP first), Chains (this zone),
-- Class (the character's class quests), Zones (every zone by continent, then one zone's quests)
-- and Search. "Chains" lists the chains that have a quest in the player's zone (Zone.lua), the ones in
-- progress first; it follows the player from zone to zone. "Search" finds quests by name or
-- id as you type. Picking either opens that quest's family tree in the middle and its details
-- on the right. Each part renders under pcall: an error is recorded (/ql errors) and flagged in
-- the header instead of stopping the rest of the window.
--
--   QL.Open(idOrText)  a quest id focuses it; text searches (Search tab) and focuses the best hit
--   QL.ToggleWindow(), QL.RenderWindow(), QL.ShowPage("zone" | "search")

local _, QL = ...

local W, H = 1320, 740
local HEADER_H, RAIL_W, SIDEBAR_W, INFO_H, LEGEND_H, INSPECTOR_W = 52, 64, 292, 76, 34, 344
local STRIP_H = 50 -- the small tabs over the list

-- The rail has three places; the list pages belong to two of them. { frame field, icon } per page.
QL.PAGE_GROUPS = {
	quests = { "quests", "zone", "class", "zones", "search" },
	dungeons = { "dungeons", "loot" },
}
QL.PAGE_TABS = {
	quests = { "questsTab", "nav_quests" }, zone = { "zoneTab", "nav_chains" }, class = { "classTab", "nav_class" },
	zones = { "zonesTab", "nav_zones" }, search = { "searchTab", "nav_search" },
	dungeons = { "dungeonsTab", "nav_dungeons" }, loot = { "lootTab", "svc_armor" },
}
function QL.PageGroup(page)
	for group, pages in pairs(QL.PAGE_GROUPS) do
		for _, p in ipairs(pages) do if p == page then return group end end
	end
	return nil
end
-- the page of a group to open: the one you used last in it (QuestLineageDB.groupPage), else its first
function QL.GroupPage(group)
	local kept = type(QL.DB().groupPage) == "table" and QL.DB().groupPage[group]
	for _, p in ipairs(QL.PAGE_GROUPS[group] or {}) do if p == kept then return p end end
	return (QL.PAGE_GROUPS[group] or {})[1]
end
local ZONE_ROW_H, SEARCH_ROW_H = 66, 50

local win
local focusId
local mapMode = false -- the Zones tab shows the picked zone's map in the middle (ZoneMap.lua)
local dungeonView -- the Dungeons tab's map in the middle: { area, floor } (ZoneMap.lua Map:ShowDungeon)
local spotView       -- a task's places on the map in the middle: { kind, id, name, questId, map }

local function L(s) return QL.L(s) end

local CHAIN_STATE = {
	active    = { "In progress", "active" },
	available = { "Available", "available" },
	toolow    = { "Level too low", "toolow" },
	locked    = { "Locked", "locked" },
	done      = { "Already done", "done" },
}

-- Rows ---------------------------------------------------------------------------------

local function newRow(list, height)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, list.child)
	r:SetHeight(height)
	r.bg = T.Fill(r, C.row)
	r.mark = r:CreateTexture(nil, "ARTWORK")
	r.mark:SetTexture(T.WHITE)
	r.mark:SetPoint("TOPLEFT"); r.mark:SetPoint("BOTTOMLEFT")
	r.mark:SetWidth(3)
	T.Color(r.mark, C.accent)
	r.sep = r:CreateTexture(nil, "BORDER")
	r.sep:SetTexture(T.WHITE)
	r.sep:SetPoint("BOTTOMLEFT", 16, 0); r.sep:SetPoint("BOTTOMRIGHT", -16, 0)
	r.sep:SetHeight(1)
	T.Color(r.sep, C.lineSoft)
	r.title = T.Text(r, 13, C.text)
	r.title:SetPoint("TOPLEFT", 18, -11)
	r.title:SetPoint("TOPRIGHT", -92, -11)
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -5)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -16, 0)
	r.chip = T.Text(r, 11, C.muted)
	r.chip:SetPoint("TOPRIGHT", -16, -12)
	r.chip:SetJustifyH("RIGHT")
	r.dist = T.Text(r, 13, C.text)
	r.dist:SetPoint("TOPRIGHT", r.chip, "BOTTOMRIGHT", 0, -5)
	r.dist:SetJustifyH("RIGHT")
	-- route tick box: filled when picked; shows the stop number while a route runs
	local ck = CreateFrame("Button", nil, r)
	ck:SetSize(18, 18)
	ck:SetPoint("TOPLEFT", 12, -10)
	ck.fill = T.Fill(ck, C.canvas)
	T.Border(ck, C.line)
	ck.num = T.Text(ck, 10, C.bg, nil, true)
	ck.num:SetPoint("CENTER", 0, 0)
	ck.num:SetJustifyH("CENTER")
	-- no route: ticks the quest for a route to build. While a route runs the box shows the route
	-- itself: a click takes a stop out of it (the quest stays in the log) or adds the quest to it.
	ck:SetScript("OnClick", function(self)
		local id = r.questId
		if not id then return end
		if QL.RouteActive and QL.RouteActive() then
			QL.Tip():Hide()
			if QL.RouteStop and QL.RouteStop(id) then
				QL.RemoveRouteQuest(id)
			elseif QL.AddRouteQuest then
				-- a dungeon quest: asked first
				local token = QL.RouteToken and QL.RouteToken()
				QL.AskDungeonQuests({ id }, function(ids)
					if ids[1] then QL.AddRouteQuest(id, token) end
					if QL.RenderWindow then QL.RenderWindow(false) end
				end)
				return
			end
			if QL.RenderWindow then QL.RenderWindow(false) end
			return
		end
		if QL.RouteSelected(id) then QL.RouteSelect(id, false); return end
		QL.AskDungeonQuests({ id }, function(ids) if ids[1] then QL.RouteSelect(id, true) end end)
	end)
	ck:SetScript("OnEnter", function(self)
		local id = r.questId
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		if QL.RouteActive and QL.RouteActive() then
			if id and QL.RouteStop and QL.RouteStop(id) then
				tip:AddLine(L("Remove from the route"), 1, 1, 1)
				tip:AddLine(L("The quest stays in your log."), 0.6, 0.62, 0.68)
			else
				tip:AddLine(L("Add to the running route"), 1, 1, 1)
			end
		else
			tip:AddLine(L(id and QL.RouteSelected(id) and "Untick" or "Add to the route"), 1, 1, 1)
		end
		tip:Show()
	end)
	ck:SetScript("OnLeave", function() QL.Tip():Hide() end)
	ck:Hide()
	r.check = ck
	r.idTag = T.IdTag(r)
	r.idTag:Hide()
	r:SetScript("OnEnter", function(self)
		if self.isHeader then return end
		if not self.selected then T.Color(self.bg, C.rowHover) end
		if self.questId and QL.ZoneMapSpotlight then QL.ZoneMapSpotlight(self.questId) end
		local gt = self.itemId and rawget(_G, "GameTooltip")
		if gt and gt.SetOwner and gt.SetItemByID then
			-- an item (the Dungeons tab's loot): the game's own item tooltip, compared with what you wear
			gt:SetOwner(self, "ANCHOR_RIGHT")
			pcall(gt.SetItemByID, gt, self.itemId)
			if self.itemFn then pcall(self.itemFn, self, gt) end
			gt:Show()
			local cmp = rawget(_G, "GameTooltip_ShowCompareItem")
			if self.itemCompare and type(cmp) == "function" then pcall(cmp, gt) end
		elseif self.tipFn then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			self.tipFn(self, tip)
			tip:Show()
		elseif self.questId then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			QL.FillQuestTooltip(tip, self.questId)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		if self.isHeader then return end
		if QL.ZoneMapSpotlight then QL.ZoneMapSpotlight(nil) end
		T.Color(self.bg, self.selected and C.rowActive or C.row)
		QL.Tip():Hide()
		if self.itemId then
			for _, n in ipairs({ "GameTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }) do
				local t = rawget(_G, n)
				if t and t.Hide then t:Hide() end
			end
		end
	end)
	r:SetScript("OnClick", function(self)
		if self.onClick then return self.onClick(self) end
		if not self.openId then return end
		-- the Quests list also points the arrow at the quest
		if self.arrowOnClick then
			if QL.SetArrowTarget then
				local ok, err = pcall(QL.SetArrowTarget, self.openId)
				if not ok then QL.Debug("arrow: " .. tostring(err)); QL.Print(L("The arrow could not be built: /ql errors"), "error") end
			else
				QL.Print(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart)."), "error")
			end
		end
		QL.Open(self.openId)
	end)
	return r
end

local function listRow(list, i, height)
	local r = list.rows[i]
	if not r then
		r = newRow(list, height)
		list.rows[i] = r
	end
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", list.child, "TOPLEFT", 0, -(i - 1) * height)
	r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
	r:Show()
	return r
end

-- A quest row carries its id as a pill in a fixed slot before the right-hand column (a click copies it). Every list ends by
-- calling hideRows, by which time the titles are set, so the pills are placed here.
local function placeIdTag(r)
	local tag = r.idTag
	if not tag then return end
	local id = r.questId
	if not id or r.isHeader then
		tag:Hide()
		r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -92, -11) -- the title has the whole width again
		return
	end
	tag:SetId(id)
	-- a fixed slot just left of the distance and XP column: the title gives way to it, so the two
	-- can never overlap (nothing here depends on how wide a title turns out to be)
	local tw = tag:GetWidth() or 44
	r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(96 + tw + 6), -11)
	tag:ClearAllPoints()
	tag:SetPoint("TOPRIGHT", r, "TOPRIGHT", -96, -10)
	tag:Show()
end

local function hideRows(list, from)
	for i = 1, from - 1 do
		local r = list.rows[i]
		if r then placeIdTag(r) end
	end
	for i = from, #list.rows do list.rows[i]:Hide() end
end

local function selectRow(r, on)
	local T, C = QL.Theme, QL.Theme.C
	r.selected = on
	T.Color(r.bg, on and C.rowActive or C.row)
	r.mark:SetShown(on)
end

-- Filtering a page's list by what is typed in its filter box: a quest matches when its title
-- (as shown, Turkish or English) or its English name contains the text; a chain matches when
-- any of its quests does.
local function pageQuery(page)
	local t = page.filter and page.filter:GetText() or ""
	t = t:gsub("^%s+", ""):gsub("%s+$", "")
	if t == "" then return nil end
	return t:lower()
end

local function questMatches(id, q)
	if not q then return true end
	local shown = QL.QuestTitle(id)
	if type(shown) == "string" and shown:lower():find(q, 1, true) then return true end
	local en = QL.Q(id, "name")
	return type(en) == "string" and en:lower():find(q, 1, true) ~= nil
end

local function filterChainRows(rows, q)
	if not q then return rows end
	local out = {}
	for _, row in ipairs(rows) do
		for _, id in ipairs(row.entry.ids) do
			if questMatches(id, q) then out[#out + 1] = row; break end
		end
	end
	return out
end

-- Sorting a page's list (the buttons beside its filter box; setting per page, nil = the page's own
-- order): "xp" most XP first, "level" lowest level first, "distance" nearest first. Rows keep their
-- tier (open before later before done) and are ordered within it; unknown values go last.
--   sortRows(rows, mode, info) info(row) -> tier, id, xp, level (distance is measured from id)
local function sortRows(rows, mode, ctx, info)
	if mode ~= "xp" and mode ~= "level" and mode ~= "distance" then return rows end
	local keys = {}
	for _, row in ipairs(rows) do
		local tier, id, xp, level = info(row)
		local v
		if mode == "xp" then v = (type(xp) == "number" and xp > 0) and -xp or nil
		elseif mode == "level" then v = level
		else v = id and QL.QuestDistance and (QL.QuestDistance(id, ctx)) or nil end
		keys[row] = { tier = tier or 1, v = v, id = id or 0 }
	end
	table.sort(rows, function(a, b)
		local ka, kb = keys[a], keys[b]
		if ka.tier ~= kb.tier then return ka.tier < kb.tier end
		if ka.v ~= kb.v then
			if ka.v == nil then return false end
			if kb.v == nil then return true end
			return ka.v < kb.v
		end
		return ka.id < kb.id
	end)
	return rows
end

local function chainInfo(ctx)
	return function(row)
		local e, p = row.entry, row.progress
		local done = p.state == "done"
		local focus = (not done) and p.focus or nil
		return done and 2 or 1, focus or e.head, (not done) and QL.ChainXP(e.ids, ctx).remaining or nil,
			(focus and QL.QuestLevel(focus)) or e.minLevel
	end
end

-- Chain rows (the Chains and Class pages): the chain's first quest, levels, done count, XP
-- still to earn, its state, the distance to the quest the row opens, and a progress bar.
-- rows = { { entry = QL.GroupChains entry, progress = QL.ChainProgress }, ... }
local function fillChainRows(list, rows, ctx)
	local T, C = QL.Theme, QL.Theme.C
	for _, r in ipairs(list.rows) do
		r.check:Hide()
		r.title:SetPoint("TOPLEFT", 18, -11)
	end
	for i, row in ipairs(rows) do
		local r = listRow(list, i, ZONE_ROW_H)
		r.arrowOnClick = true -- a chain row points the arrow at the quest it opens
		r.sub:SetPoint("RIGHT", r, "RIGHT", -86, 0)
		local e, p = row.entry, row.progress
		r.questId = e.head
		r.openId = p.focus
		-- the distance to the quest the row opens, unless the chain is done or nothing is open
		r.distId = (p.state ~= "done" and QL.HasPlace and QL.HasPlace(QL.NodeStatus(p.focus, ctx))) and p.focus or nil
		r.dist:SetText(r.distId and QL.DistanceMarkup(r.distId, ctx) or "")
		r.title:SetText(QL.QuestTitle(e.head))
		local levels = ""
		if e.minLevel then
			levels = (e.minLevel == e.maxLevel) and L("Lv %d"):format(e.minLevel) or L("Lv %d–%d"):format(e.minLevel, e.maxLevel)
			local _, dc = QL.QuestDifficulty(e.maxLevel, ctx.level)
			if dc then levels = T.Hex(dc) .. levels .. "|r" end
		end
		local xp = QL.ChainXP(e.ids, ctx)
		local xpText
		if p.state == "done" then
			xpText = xp.done > 0 and (T.Hex(C.muted) .. QL.XPText(xp.done) .. "|r") or nil
		elseif xp.remaining > 0 then
			xpText = T.Hex(C.accent) .. "+" .. QL.XPText(xp.remaining) .. "|r"
		end
		local dungeons = 0
		for _, id in ipairs(e.ids) do if QL.QuestDungeon(id) then dungeons = dungeons + 1 end end
		local dungeonText = dungeons > 0 and (T.Hex(C.accent2) .. L("Dungeon") .. (dungeons > 1 and (" ×" .. dungeons) or "") .. "|r") or nil
		r.sub:SetText(levels .. "  ·  " .. (dungeonText and (dungeonText .. "  ·  ") or "") .. L("%d/%d done"):format(p.done, p.total) .. (xpText and ("  ·  " .. xpText) or ""))
		local st = CHAIN_STATE[p.state] or CHAIN_STATE.locked
		local sc = T.STATUS[st[2]]
		r.chip:SetText(L(st[1]))
		r.chip:SetTextColor(sc[1], sc[2], sc[3], 1)
		r.title:SetTextColor(unpack(p.state == "done" and C.muted or C.text))
		if not r.bar then
			r.bar = T.Bar(r, 3)
			r.bar:SetPoint("BOTTOMLEFT", 18, 12)
			r.bar:SetPoint("BOTTOMRIGHT", -16, 12)
		end
		r.bar:SetValue(p.done / p.total, p.state == "done" and T.STATUS.done or nil)
		r.bar:Show()
		local on = false
		if focusId then
			for _, id in ipairs(e.ids) do if id == focusId then on = true; break end end
		end
		selectRow(r, on)
	end
	hideRows(list, #rows + 1)
	list:SetContentHeight(#rows * ZONE_ROW_H + 8)
end

-- Sidebar: This zone ----------------------------------------------------------------------

local function renderZone()
	local T, C = QL.Theme, QL.Theme.C
	local page = win.zonePage
	local list = page.list
	local area, _, name = QL.PlayerZone()
	page.zone:SetText(name or L("Unknown zone"))
	if QL.DataStatus() ~= "ok" then
		page.sub:SetText(L("QuestieDB is missing."))
		hideRows(list, 1)
		return
	end
	if not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		hideRows(list, 1)
		QL.WhenIndexed(QL.RenderWindow)
		return
	end
	local ctx = QL.Context()
	local chains = area and QL.ZoneChains(area, ctx) or {}
	local rows = {}
	for _, entry in ipairs(chains) do
		rows[#rows + 1] = { entry = entry, progress = QL.ChainProgress(entry, ctx) }
	end
	local order = QL.CHAIN_STATE_ORDER
	table.sort(rows, function(a, b)
		local sa, sb = order[a.progress.state] or 9, order[b.progress.state] or 9
		if sa ~= sb then return sa < sb end
		local la, lb = a.entry.minLevel or 0, b.entry.minLevel or 0
		if la ~= lb then return la < lb end
		return a.entry.head < b.entry.head
	end)
	local open, quests = 0, 0
	for _, row in ipairs(rows) do
		if row.progress.state ~= "done" then open = open + 1 end
		quests = quests + row.entry.size
	end
	page.filter:SetPlaceholder(L("Filter chains by quest name"))
	page:ShowSort(true)
	sortRows(rows, QL.DB()[page.sortKey], ctx, chainInfo(ctx))
	local q = pageQuery(page)
	local all = #rows
	rows = filterChainRows(rows, q)
	if not area then
		page.sub:SetText(L("No quest data for this zone."))
	elseif q then
		page.sub:SetText(L("%d of %d match"):format(#rows, all))
	elseif #rows == 0 then
		page.sub:SetText(L("No quest chains in this zone."))
	else
		page.sub:SetText(L("%d chains · %d open · %d quests"):format(#rows, open, quests))
	end
	fillChainRows(list, rows, ctx)
end

-- Sidebar: Zones (every zone with quests, grouped by continent; a click lists that zone's quests) --

local ZONES_ROW_H, ZONES_HEAD_H = 58, 30

-- a row at a given height and offset (the zone list mixes continent headings and zone rows)
local function placeRow(list, i, y, height)
	local r = list.rows[i]
	if not r then
		r = newRow(list, height)
		list.rows[i] = r
	end
	r:SetHeight(height)
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", list.child, "TOPLEFT", 0, -y)
	r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
	r.check:Hide()
	r.title:SetPoint("TOPLEFT", 18, -11)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -16, 0)
	r.questId, r.openId, r.distId, r.zone = nil, nil, nil, nil
	r.onClick, r.tipFn, r.isHeader, r.arrowOnClick = nil, nil, nil, nil
	r.itemId, r.itemFn, r.itemCompare = nil, nil, nil
	if r.face then r.face:Hide() end
	r.dist:SetText("")
	r.chip:SetText("")
	r.sub:Show(); r.sep:Show()
	if r.bar then r.bar:Hide() end
	r:Show()
	return r
end

local BAND_WORDS = {
	inside = "You are within this band",
	above = "Above your level: quests here are hard for you",
	below = "Below your level: quests here are easy for you",
}

local function zoneLevelText(z, level)
	if not z.minLevel then return nil end
	local c = QL.ZoneBand(z.minLevel, z.maxLevel, level)
	local t = z.minLevel == z.maxLevel and L("Lv %d"):format(z.minLevel) or L("Lv %d–%d"):format(z.minLevel, z.maxLevel)
	return QL.Theme.Hex(c) .. t .. "|r"
end

local function zoneTip(self, tip)
	local z = self.zone
	local S = QL.Theme.STATUS
	tip:AddLine(z.name, 1, 1, 1)
	local level = QL.Context().level
	local lt = zoneLevelText(z, level)
	if lt then
		local _, rel = QL.ZoneBand(z.minLevel, z.maxLevel, level)
		tip:AddLine(lt .. (rel and ("  " .. L(BAND_WORDS[rel])) or ""), 0.8, 0.8, 0.8)
	end
	tip:AddLine(L("%d quests for your character"):format(z.total), 0.8, 0.8, 0.8)
	if z.active > 0 then tip:AddLine(L("%d in your log"):format(z.active), S.active[1], S.active[2], S.active[3]) end
	if z.available > 0 then tip:AddLine(L("%d to take now"):format(z.available), S.available[1], S.available[2], S.available[3]) end
	if z.later > 0 then tip:AddLine(L("%d for later"):format(z.later), S.locked[1], S.locked[2], S.locked[3]) end
	if z.done > 0 then tip:AddLine(L("%d done"):format(z.done), S.done[1], S.done[2], S.done[3]) end
	tip:AddLine(L("Click: list its quests"), 0.5, 0.55, 0.6)
end

local function renderZoneList(page, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list
	page.back:Hide()
	page.zone:SetText(L("Zones"))
	page.filter:SetPlaceholder(L("Filter zones by name"))
	page:ShowSort(false)
	local here = QL.PlayerZone()
	local zones = QL.ZoneOverview(ctx)
	if page.recommendContext ~= ctx then
		page.recommendContext = ctx
		page.recommendations = QL.SuggestRegions and QL.SuggestRegions(ctx) or {}
	end
	local recommended = {}
	for rank, suggestion in ipairs(page.recommendations or {}) do recommended[suggestion.area] = { rank = rank, quests = suggestion.quests } end
	local q = pageQuery(page)
	-- grouped by continent, continents by name; places without one (dungeons) last
	local groups, order = {}, {}
	local shown, open = 0, 0
	for _, z in ipairs(zones) do
		if not q or z.name:lower():find(q, 1, true) then
			local key = recommended[z.area] and "\001" or (z.continent or "")
			if not groups[key] then groups[key] = {}; order[#order + 1] = key end
			table.insert(groups[key], z)
			shown = shown + 1
			if z.available + z.active > 0 then open = open + 1 end
		end
	end
	table.sort(order, function(a, b)
		if a == b then return false end
		if a == "\001" then return true end
		if b == "\001" then return false end
		if (a == "") ~= (b == "") then return b == "" end
		return a < b
	end)
	if groups["\001"] then
		table.sort(groups["\001"], function(a, b) return recommended[a.area].rank < recommended[b.area].rank end)
	end
	if q then
		page.sub:SetText(L("%d of %d match"):format(shown, #zones))
	elseif #zones == 0 then
		page.sub:SetText(L("No zones with quests found."))
	else
		page.sub:SetText(L("%d zones · %d with quests to take"):format(shown, open))
	end
	local i, y = 0, 0
	for _, key in ipairs(order) do
		i = i + 1
		local h = placeRow(list, i, y, ZONES_HEAD_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText((key == "\001" and L("Recommended for your level") or key == "" and L("Dungeons and other places") or key):upper())
		h.title:SetTextColor(unpack(C.dim))
		h.sub:Hide(); h.sep:Hide()
		selectRow(h, false)
		T.Color(h.bg, C.sidebar)
		y = y + ZONES_HEAD_H
		for _, z in ipairs(groups[key]) do
			i = i + 1
			local r = placeRow(list, i, y, ZONES_ROW_H)
			r.zone = z
			r.recommended = recommended[z.area]
			r.tipFn = zoneTip
			r.onClick = function(self)
				QL.DB().zonesArea = self.zone.area
		page.recommendedQuests = self.recommended and self.recommended.quests or nil
		page.recommendedArea = self.zone.area
				mapMode, focusId = true, nil
				if page.filter:GetText() ~= "" then page.filter:SetText("") end
				QL.RenderWindow(false)
			end
			local isHere = z.area == here
			r.title:SetText((isHere and (T.Hex(C.accent) .. "» |r") or "") .. z.name)
			r.title:SetTextColor(unpack((z.available + z.active > 0) and C.text or C.muted))
			local parts = {}
			if recommended[z.area] then parts[#parts + 1] = L("%d nearby quests"):format(#recommended[z.area].quests) end
			local lt = zoneLevelText(z, ctx.level)
			if lt then parts[#parts + 1] = lt end
			parts[#parts + 1] = L("%d/%d done"):format(z.done, z.total)
			if z.active > 0 then parts[#parts + 1] = T.Hex(T.STATUS.active) .. L("%d in your log"):format(z.active) .. "|r" end
			r.sub:SetText(table.concat(parts, "  ·  "))
			if isHere then
				r.chip:SetText(L("You are here"))
				r.chip:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
			elseif z.available > 0 then
				r.chip:SetText(L("%d to take"):format(z.available))
				r.chip:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
			end
			if not r.bar then
				r.bar = T.Bar(r, 3)
				r.bar:SetPoint("BOTTOMLEFT", 18, 12)
				r.bar:SetPoint("BOTTOMRIGHT", -16, 12)
			end
			r.bar:SetValue(z.done / z.total, z.done >= z.total and T.STATUS.done or nil)
			r.bar:Show()
			selectRow(r, false)
			y = y + ZONES_ROW_H
		end
	end
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
end

local function renderZoneQuests(page, ctx, area)
	if page.recommendedArea ~= area or page.recommendContext ~= ctx then page.recommendedQuests = nil end
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list
	page.back:SetLabel("‹  " .. L("Zones"))
	page.back:Show()
	page.mapBtn:SetLabel(L("Map"))
	page.mapBtn:SetActive(mapMode)
	page.mapBtn:Show()
	local z
	for _, e in ipairs(QL.ZoneOverview(ctx)) do if e.area == area then z = e; break end end
	page.zone:SetText(z and z.name or (QL.AreaName(area) or ("#" .. area)))
	page.filter:SetPlaceholder(L("Filter quests by name"))
	page:ShowSort(true)
	local rows = QL.ZoneQuestRows(area, ctx)
	local TIER = { ready = 1, active = 1, available = 1, toolow = 2, locked = 2 }
	sortRows(rows, QL.DB()[page.sortKey], ctx, function(row)
		local tier = TIER[row.status] or 3
		return tier, row.id, tier < 3 and QL.QuestXPAt(row.id, ctx.level) or nil, row.level
	end)
	if page.recommendedQuests then
		local rank = {}
		for i, id in ipairs(page.recommendedQuests) do rank[id] = i end
		local picked, rest = {}, {}
		for _, row in ipairs(rows) do
			if rank[row.id] then picked[rank[row.id]] = row else rest[#rest + 1] = row end
		end
		rows = {}
		for i = 1, #page.recommendedQuests do if picked[i] then rows[#rows + 1] = picked[i] end end
		for _, row in ipairs(rest) do rows[#rows + 1] = row end
	end
	local q = pageQuery(page)
	local all = #rows
	if q then
		local kept = {}
		for _, row in ipairs(rows) do if questMatches(row.id, q) then kept[#kept + 1] = row end end
		rows = kept
	end
	if q then
		page.sub:SetText(L("%d of %d match"):format(#rows, all))
	elseif z then
		local lt = zoneLevelText(z, ctx.level)
		page.sub:SetText((lt and (lt .. "  ·  ") or "") .. L("%d/%d done"):format(z.done, z.total) .. "  ·  " .. L("%d to take"):format(z.available))
	elseif #rows == 0 then
		page.sub:SetText(L("No quests to take here right now."))
	end
	local y = 0
	for i, row in ipairs(rows) do
		local id, st = row.id, row.status
		local r = placeRow(list, i, y, SEARCH_ROW_H)
		r.questId, r.openId = id, id
		local faded = st == "done" or st == "closed" or st == "other"
		r.arrowOnClick = not faded
		r.sub:SetPoint("RIGHT", r, "RIGHT", -86, 0)
		if st == "available" or st == "active" or st == "ready" then
			r.distId = id
			r.dist:SetText(QL.DistanceMarkup and QL.DistanceMarkup(id, ctx) or "")
		end
		local pointed = QL.ArrowQuest and QL.ArrowQuest() == id
		local suggested = false
		for _, suggestedId in ipairs(page.recommendedQuests or {}) do if suggestedId == id then suggested = true; break end end
		r.title:SetText((pointed and (T.Hex(C.accent) .. "» |r") or "") .. ((not faded and QL.GearMark) and QL.GearMark(id, ctx) or "") .. QL.QuestTitle(id))
		r.title:SetTextColor(unpack(faded and C.muted or (QL.TitleColor(id, ctx) or C.text)))
		local s = T.STATUS[st] or T.STATUS.locked
		local chain = QL.ChainSummary(id, ctx)
		local dungeon = QL.DungeonMarkup(id)
		r.sub:SetText((suggested and (T.Hex(C.accent) .. L("Suggested") .. "|r  ·  ") or "") .. (row.level and (QL.LevelMarkup(id, ctx) .. "  ·  ") or "") .. (dungeon and (dungeon .. "  ·  ") or "")
			.. T.Hex(s) .. QL.StatusLabel(id, st, ctx) .. "|r"
			.. (chain and ("  ·  " .. L("Chain %d/%d"):format(chain.index, chain.total)) or ""))
		local xp = (not faded) and QL.QuestXPAt(id, ctx.level) or nil
		if xp then
			r.chip:SetText("+" .. QL.XPText(xp))
			r.chip:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		end
		selectRow(r, id == focusId)
		y = y + SEARCH_ROW_H
	end
	hideRows(list, #rows + 1)
	list:SetContentHeight(y + 8)
end

local function renderZones()
	local page = win.zonesPage
	page.mapBtn:Hide()
	if QL.DataStatus() ~= "ok" or not QL.IndexReady() then
		page.back:Hide()
		page.zone:SetText(L("Zones"))
		hideRows(page.list, 1)
		if QL.DataStatus() ~= "ok" then
			page.sub:SetText(L("QuestieDB is missing."))
		else
			page.sub:SetText(L("Building the chain index..."))
			QL.WhenIndexed(QL.RenderWindow)
		end
		return
	end
	local ctx = QL.Context()
	local area = QL.DB().zonesArea
	if type(area) == "number" then renderZoneQuests(page, ctx, area) else renderZoneList(page, ctx) end
	-- the world map shows the picked zone's pins: redraw them when another zone is picked
	if win.worldArea ~= area then
		win.worldArea = area
		if QL.ClearWorldPinZone then QL.ClearWorldPinZone() end
		if QL.RefreshWorldPins then pcall(QL.RefreshWorldPins) end
	end
end

-- Sidebar: Dungeons (every dungeon, raid and battleground with quests for the character; a click
-- lists that dungeon's quests, with "Point at the entrance" and "Add to route" under them) -------

local DUNGEON_GROUPS = {
	{ key = "level", label = "For your level" },
	{ key = "dungeon", label = "Dungeons" },
	{ key = "raid", label = "Raids" },
	{ key = "battleground", label = "Battlegrounds" },
}

local function dungeonKindLabel(kind)
	return kind == "raid" and L("Raid") or (kind == "battleground" and L("Battleground") or L("Dungeon"))
end

local function dungeonTip(self, tip)
	zoneTip(self, tip)
	local d = self.zone
	tip:AddLine(dungeonKindLabel(d.kind) .. "  ·  " .. (#(d.entrances or {}) > 0 and L("Entrance known") or L("Entrance not in the database")), 0.6, 0.65, 0.7)
end

-- the dungeon's plan (Zone.lua QL.DungeonPlan) without quests that are already route stops
local function dungeonRoutePlan(area, ctx)
	local plan = QL.DungeonPlan(area, ctx)
	local skip = {}
	for _, id in ipairs(plan.ids) do if QL.RouteStop and QL.RouteStop(id) then skip[id] = true end end
	local ids, steps = {}, {}
	for _, id in ipairs(plan.ids) do if not skip[id] then ids[#ids + 1] = id end end
	for _, s in ipairs(plan.steps) do if not skip[s.id] then steps[#steps + 1] = s end end
	return ids, steps, plan
end

-- The dungeon's plan as a route: outside work first, then inside, then the turn-ins outside.
-- With a route running: add to it, or keep it waiting and start the plan as a new route.
function QL.DungeonAddToRoute(area)
	local ids, steps = dungeonRoutePlan(area, QL.Context())
	if #ids == 0 then
		QL.Print(L("No quests of this dungeon to add."), "info")
		return 0
	end
	-- chosen here as dungeon quests: the dungeon question is not asked again
	if QL.MarkDungeonYes then QL.MarkDungeonYes(ids) end
	local function done(n)
		if n > 0 then QL.Print(L("%d dungeon quests added to the route."):format(n), "success") end
		QL.RenderWindow(false)
	end
	local function begin()
		if QL.StartRoute(ids, false, nil, steps) == false then return end
		done(#ids)
	end
	if not QL.RouteActive() then begin(); return #ids end
	local name = QL.RouteName and QL.RouteName() or L("Route")
	local info = QL.RouteInfo and QL.RouteInfo()
	local text = L("%s is running (%d stops left)."):format(name, info and #info.order or 0) .. "\n\n"
		.. L("Add this plan's quests to it, or keep it waiting and start the plan as a new route? A waiting route can be continued later under My routes.")
	local room = QL.RouteRoom and QL.RouteRoom()
	if not room then
		text = text .. "\n\n" .. L("%d routes are kept already: delete one under My routes to start a new one."):format(QL.MAX_ROUTES or 10)
	end
	QL.Theme.Confirm(L("A ROUTE IS RUNNING"), text, L("Add to the route"), function()
		QL.MergeIntoRoute(ids, steps)
		done(#ids)
	end, room and L("Start as a new route") or nil, room and begin or nil)
	return #ids
end

function QL.DungeonPointEntrance(area)
	local info = QL.DungeonInfo and QL.DungeonInfo(area)
	local spots = info and info.entrances or {}
	if #spots == 0 then
		QL.Print(L("The database has no entrance for this dungeon."), "warn")
		return false
	end
	local best = spots[1]
	if #spots > 1 and QL.Locate then
		local loc = QL.Locate({ points = spots })
		if loc and loc.point then best = loc.point end
	end
	QL.SetArrowPoint(best.map, best.x, best.y, { title = info.name, label = L("Entrance (database spot)") })
	return true
end

local function renderDungeonList(page, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list
	page.back:Hide()
	page.mapBtn:Hide()
	page.foot:Hide()
	page.scopes:Hide()
	page.factions:Hide()
	page.list:SetPoint("TOPLEFT", 0, -102)
	page.list:SetPoint("BOTTOMRIGHT", 0, 8)
	page.zone:SetText(L("Dungeons"))
	page.filter:SetPlaceholder(L("Filter dungeons by name"))
	page:ShowSort(false)
	local all = QL.DungeonOverview(ctx)
	local q = pageQuery(page)
	local groups = {}
	local shown, open = 0, 0
	for _, d in ipairs(all) do
		if not q or d.name:lower():find(q, 1, true) then
			local key = d.kind
			if d.kind ~= "battleground" and d.minLevel and ctx.level and select(2, QL.ZoneBand(d.minLevel, d.maxLevel, ctx.level)) == "inside" then key = "level" end
			groups[key] = groups[key] or {}
			table.insert(groups[key], d)
			shown = shown + 1
			if d.available + d.active > 0 then open = open + 1 end
		end
	end
	if q then
		page.sub:SetText(L("%d of %d match"):format(shown, #all))
	elseif #all == 0 then
		page.sub:SetText(L("No dungeon quests for your character found."))
	else
		page.sub:SetText(L("%d places · %d with quests to take"):format(shown, open))
	end
	local i, y = 0, 0
	for _, g in ipairs(DUNGEON_GROUPS) do
		if groups[g.key] then
			i = i + 1
			local h = placeRow(list, i, y, ZONES_HEAD_H)
			h.isHeader = true
			h.title:SetPoint("TOPLEFT", 18, -12)
			h.title:SetText(L(g.label):upper())
			h.title:SetTextColor(unpack(C.dim))
			h.sub:Hide(); h.sep:Hide()
			selectRow(h, false)
			T.Color(h.bg, C.sidebar)
			y = y + ZONES_HEAD_H
			for _, d in ipairs(groups[g.key]) do
				i = i + 1
				local r = placeRow(list, i, y, ZONES_ROW_H)
				r.zone = d
				r.tipFn = dungeonTip
				r.onClick = function(self)
					QL.DB().dungeonsArea = self.zone.area
					mapMode, focusId = true, nil
					if page.filter:GetText() ~= "" then page.filter:SetText("") end
					QL.RenderWindow(false)
				end
				r.title:SetText(d.name)
				r.title:SetTextColor(unpack((d.available + d.active > 0 or d.total == 0) and C.text or C.muted))
				local parts = {}
				if g.key == "level" then parts[#parts + 1] = T.Hex(C.accent2) .. dungeonKindLabel(d.kind) .. "|r" end
				local lt = zoneLevelText(d, ctx.level)
				if lt then parts[#parts + 1] = lt end
				if d.total > 0 then
					parts[#parts + 1] = L("%d/%d done"):format(d.done, d.total)
				else
					parts[#parts + 1] = L("No quests for you")
				end
				if d.active > 0 then parts[#parts + 1] = T.Hex(T.STATUS.active) .. L("%d in your log"):format(d.active) .. "|r" end
				r.sub:SetText(table.concat(parts, "  ·  "))
				if d.available > 0 then
					r.chip:SetText(L("%d to take"):format(d.available))
					r.chip:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
				end
				if not r.bar then
					r.bar = T.Bar(r, 3)
					r.bar:SetPoint("BOTTOMLEFT", 18, 12)
					r.bar:SetPoint("BOTTOMRIGHT", -16, 12)
				end
				if d.total > 0 then
					r.bar:SetValue(d.done / d.total, d.done >= d.total and T.STATUS.done or nil)
					r.bar:Show()
				else
					r.bar:Hide()
				end
				selectRow(r, false)
				y = y + ZONES_ROW_H
			end
		end
	end
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
end

local STAGE_VERB = { pickup = "Pick up", objective = "Do", turnin = "Turn in" }
local REL_LABEL = { before = "Before the dungeon", breadcrumb = "Leads to it", after = "Opens after it" }
local SCOPES = { { "all", "All" }, { "inside", "Inside" }, { "outside", "Outside" }, { "plan", "Plan" } }

local FACTIONS = { { "mine", "Mine", 58 }, { "horde", "Horde", 66 }, { "alliance", "Alliance", 74 }, { "all", "All", 46 } }

function QL.DungeonFactionFilter()
	local f = QL.DB().dungeonFaction
	for _, e in ipairs(FACTIONS) do if e[1] == f then return f end end
	return "mine"
end

local function playerFaction()
	local ok, f = pcall(UnitFactionGroup or function() return nil end, "player")
	return ok and type(f) == "string" and f:lower() or nil
end

local function factionOk(row, filter)
	if filter == "mine" then return row.mine ~= false end
	if filter == "all" then return true end
	return row.faction == filter or row.faction == "both"
end

function QL.DungeonScope()
	local s = QL.DB().dungeonScope
	for _, e in ipairs(SCOPES) do if e[1] == s then return s end end
	return "all"
end

-- a plan's step rows under their headings: before you go in / inside / after
local function renderDungeonPlan(page, ctx, area, list)
	local T, C = QL.Theme, QL.Theme.C
	local _, _, plan = dungeonRoutePlan(area, ctx)
	local i, y = 0, 0
	local parts = {
		{ plan.before, "Before you go in", T.STATUS.ready },
		{ plan.inside, "Inside the dungeon", C.accent2 },
		{ plan.after, "After: turn in outside", T.STATUS.done },
	}
	for _, part in ipairs(parts) do
		if #part[1] > 0 then
			i = i + 1
			local h = placeRow(list, i, y, ZONES_HEAD_H)
			h.isHeader = true
			h.title:SetPoint("TOPLEFT", 18, -12)
			h.title:SetText((L(part[2]) .. "  (" .. #part[1] .. ")"):upper())
			h.title:SetTextColor(part[3][1], part[3][2], part[3][3], 1)
			h.sub:Hide(); h.sep:Hide()
			selectRow(h, false)
			T.Color(h.bg, C.sidebar)
			y = y + ZONES_HEAD_H
			for n, step in ipairs(part[1]) do
				i = i + 1
				local r = placeRow(list, i, y, SEARCH_ROW_H)
				local id = step.id
				r.questId, r.openId, r.planStep = id, id, step
				r.arrowOnClick = true
				r.title:SetText(T.Hex(part[3]) .. L(STAGE_VERB[step.stage] or step.stage) .. "|r  " .. QL.QuestTitle(id))
				r.title:SetTextColor(unpack(QL.TitleColor(id, ctx) or C.text))
				local stop = QL.RouteStop and QL.RouteStop(id)
				r.sub:SetText((QL.QuestLevel(id) and (QL.LevelMarkup(id, ctx) .. "  ·  ") or "")
					.. T.Hex(T.STATUS[QL.NodeStatus(id, ctx)] or T.STATUS.locked) .. QL.StatusLabel(id, QL.NodeStatus(id, ctx), ctx) .. "|r"
					.. (stop and ("  ·  " .. T.Hex(C.accent) .. L("Route stop %d"):format(stop) .. "|r") or ""))
				if step.stage == "turnin" then
					local xp = QL.QuestXPAt(id, ctx.level)
					if xp then
						r.chip:SetText("+" .. QL.XPText(xp))
						r.chip:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
					end
				end
				selectRow(r, id == focusId)
				y = y + SEARCH_ROW_H
			end
		end
	end
	if i == 0 then
		i = 1
		local h = placeRow(list, i, y, ZONES_ROW_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText(L("Nothing to plan here right now."))
		h.title:SetTextColor(unpack(C.muted))
		h.sub:SetText(L("Quests too high for you or still locked are left out."))
		h.sep:Hide()
		selectRow(h, false)
		y = y + ZONES_ROW_H
	end
	local notes = {}
	if plan.tooHigh > 0 then notes[#notes + 1] = L("%d too high"):format(plan.tooHigh) end
	if plan.locked > 0 then notes[#notes + 1] = L("%d locked"):format(plan.locked) end
	page.sub:SetText(L("%d steps: %d before, %d inside, %d after"):format(#plan.steps, #plan.before, #plan.inside, #plan.after)
		.. (#notes > 0 and ("  ·  " .. table.concat(notes, ", ")) or ""))
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
end

-- A dungeon's loot (QL.DungeonLoot, DungeonRoute.lua), shown the way a dungeon journal shows it: the
-- bosses on the left (face, name, level, how many drops), the picked one in the middle with its gear as
-- cards (icon, name in its quality's colour, one line: "Neck", "Wrist, Cloth"). Gear only; a ▲ when it
-- beats what you wear (Gear.lua's rules); the game's tooltip with the comparison; Shift-click links it,
-- Ctrl-click tries it on. No drop rates (no source QuestLineage may ship has them).
local INVTYPE_WORD = {
	INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulders", INVTYPE_CLOAK = "Back",
	INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands",
	INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
	INVTYPE_TRINKET = "Trinket", INVTYPE_WEAPON = "One-hand", INVTYPE_WEAPONMAINHAND = "Main hand",
	INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_2HWEAPON = "Two-hand", INVTYPE_SHIELD = "Shield",
	INVTYPE_HOLDABLE = "Held in off hand", INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged",
	INVTYPE_THROWN = "Thrown", INVTYPE_RELIC = "Relic",
}
local BOSS_ROW_H = 62
local lootPick = {} -- area -> the picked boss's position in the list

-- "Neck", "Wrist, Cloth", "One-hand, Sword": the slot, then the armour type or weapon kind
function QL.LootItemKind(f)
	if not f then return "" end
	local slot = f.loc and INVTYPE_WORD[f.loc] and L(INVTYPE_WORD[f.loc]) or nil
	local kind
	if f.subName and ((f.cls == 4 and f.sub and f.sub >= 1 and f.sub <= 4) or f.cls == 2) then kind = L(f.subName) end
	if slot and kind then return slot .. ", " .. kind end
	return slot or kind or ""
end

-- the loot as shown (page nil: no filter box, for the dungeon list's counts). Settings (Options page
-- Dungeons, group Loot): lootShowAbove (off: gear above your level is left out and counted; on: shown
-- faded), lootMinQuality (2 = uncommon and better), lootOnlyUpgrades, lootOthers (the dungeon's other
-- creatures). Gear only; which items beat your gear.
local function lootData(page, area, ctx)
	local all = QL.DungeonLoot and QL.DungeonLoot(area) or { bosses = {}, others = {}, total = 0 }
	local db = QL.DB()
	local isGear = QL.IsGearItem or function() return true end
	local q = page and pageQuery(page) or nil
	local showAbove = db.lootShowAbove == true
	local minQ = tonumber(db.lootMinQuality) or 2
	local out = { entries = {}, total = 0, ups = {}, upCount = 0, above = 0, high = {} }
	local aboveSeen, items, considered = {}, {}, {}
	local level = tonumber(ctx.level)
	local function keep(list)
		local kept = {}
		for _, item in ipairs(list) do
			local f = QL.ItemFacts and QL.ItemFacts(item)
			local name = (f and f.name) or QL.I(item, "name") or ""
			local ok = isGear(item) and not (f and f.quality and f.quality < minQ)
			local tooHigh = ok and level and f and f.req and f.req > level
			if tooHigh and not showAbove then
				if not aboveSeen[item] then aboveSeen[item] = true; out.above = out.above + 1 end
				ok = false
			end
			if ok and (not q or tostring(name):lower():find(q, 1, true)) then
				kept[#kept + 1] = item
				if tooHigh then out.high[item] = true end
				if not considered[item] then
					considered[item] = true
					-- its main stats too: an item whose stats are all useless to your class is no upgrade
					if f then items[#items + 1] = { item = item, facts = f, stats = QL.ItemStats(item) } end
				end
			end
		end
		return kept
	end
	for _, b in ipairs(all.bosses) do
		local kept = keep(b.items)
		if #kept > 0 then
			-- its level from the database's creatures with its name, else the dungeon's top level (marked ~)
			local lv, approx = QL.BossLevel(area, b)
			out.entries[#out.entries + 1] = { name = b.name, npc = b.npc, level = lv, levelApprox = approx, items = kept }
		end
	end
	if db.lootOthers ~= false then
		local others = keep(all.others)
		if #others > 0 then out.entries[#out.entries + 1] = { name = L("Other creatures"), items = others, other = true } end
	end
	-- world drops (setting lootWorld, off): items dozens of creatures drop, apart from the bosses' own
	if db.lootWorld == true then
		local world = keep(all.world or {})
		if #world > 0 then out.entries[#out.entries + 1] = { name = L("World drops"), items = world, other = true, world = true } end
	end
	if QL.GearUpgradesFor and QL.EquippedGear and #items > 0 then
		local cls = UnitClass and select(2, UnitClass("player")) or nil
		local ok, list = pcall(QL.GearUpgradesFor, items, QL.EquippedGear(), cls, ctx.level)
		if ok and type(list) == "table" then
			for _, u in ipairs(list) do
				if not out.ups[u.item] then out.ups[u.item] = u; out.upCount = out.upCount + 1 end
			end
		end
	end
	local ups = out.ups
	-- upgrades only: the rest of each boss's list goes, bosses left empty go too
	if db.lootOnlyUpgrades == true then
		local kept = {}
		for _, e in ipairs(out.entries) do
			local only = {}
			for _, item in ipairs(e.items) do if ups[item] then only[#only + 1] = item end end
			if #only > 0 then e.items = only; kept[#kept + 1] = e end
		end
		out.entries = kept
	end
	local counted = {}
	for _, e in ipairs(out.entries) do
		for _, item in ipairs(e.items) do
			if not counted[item] then counted[item] = true; out.total = out.total + 1 end
		end
	end
	-- each boss's gear: upgrades for you first, then the best quality, then item level
	local function order(a, b)
		local fa, fb = QL.ItemFacts(a), QL.ItemFacts(b)
		if (ups[a] and 1 or 0) ~= (ups[b] and 1 or 0) then return ups[a] ~= nil end
		local qa, qb = (fa and fa.quality) or 0, (fb and fb.quality) or 0
		if qa ~= qb then return qa > qb end
		local la, lb = (fa and fa.ilvl) or 0, (fb and fb.ilvl) or 0
		if la ~= lb then return la > lb end
		return a < b
	end
	for _, e in ipairs(out.entries) do
		table.sort(e.items, order)
		e.upCount = 0
		for _, item in ipairs(e.items) do if ups[item] then e.upCount = e.upCount + 1 end end
	end
	local pick = lootPick[area]
	if not (pick and out.entries[pick]) then pick = #out.entries > 0 and 1 or nil end
	out.pick = pick
	return out
end

-- a boss's face: a framed 3D portrait (the skull without a creature) and a level badge
local function bossFace(parent, size)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Frame", nil, parent)
	b:SetSize(size, size)
	b.bg = T.Fill(b, C.canvas)
	T.Border(b, { C.accent2[1], C.accent2[2], C.accent2[3], 0.8 })
	b.model = QL.NewCreatureModel and QL.NewCreatureModel(b)
	if b.model then
		b.model:SetPoint("TOPLEFT", 2, -2)
		b.model:SetPoint("BOTTOMRIGHT", -2, 2)
		b.model.facing = 0.4
	end
	b.skull = b:CreateTexture(nil, "ARTWORK")
	b.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	b.skull:SetSize(size * 0.5, size * 0.5)
	b.skull:SetPoint("CENTER")
	b.lvl = CreateFrame("Frame", nil, b)
	b.lvl:SetSize(size >= 60 and 26 or 20, size >= 60 and 26 or 20)
	b.lvl:SetPoint("CENTER", b, "BOTTOMLEFT", 3, 3)
	b.lvl:SetFrameLevel(b:GetFrameLevel() + 6)
	b.lvl.disc = b.lvl:CreateTexture(nil, "ARTWORK")
	b.lvl.disc:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	b.lvl.disc:SetAllPoints()
	b.lvl.disc:SetVertexColor(0.05, 0.06, 0.08, 1)
	b.lvl.ring = b.lvl:CreateTexture(nil, "OVERLAY")
	b.lvl.ring:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
	b.lvl.ring:SetAllPoints()
	b.lvl.ring:SetVertexColor(C.accent2[1], C.accent2[2], C.accent2[3], 1)
	b.lvl.text = T.Text(b.lvl, size >= 60 and 11 or 9, C.text, nil, true)
	b.lvl.text:SetPoint("CENTER", 0, 0)
	b.lvl.text:SetJustifyH("CENTER")
	b.Set = function(self, npc, level, approx)
		local shown = npc and QL.SetCreatureModel and self.model and QL.SetCreatureModel(self.model, npc, 1.1, true)
		if self.model and not shown then self.model:Hide() end
		self.skull:SetShown(not shown)
		self.lvl:SetShown(level ~= nil)
		-- an estimate (the dungeon's top level) is marked "~"
		self.lvl.text:SetText(level and ((approx and "~" or "") .. tostring(level)) or "")
	end
	return b
end

local function renderDungeonLoot(page, ctx, area, list)
	local T, C = QL.Theme, QL.Theme.C
	local data = lootData(page, area, ctx)
	page.lootData = data
	local i, y = 0, 0
	for n, e in ipairs(data.entries) do
		i = i + 1
		local r = placeRow(list, i, y, BOSS_ROW_H)
		if not r.face then
			r.face = bossFace(r, 46)
			r.face:SetPoint("LEFT", 16, 0)
		end
		r.face:Show()
		r.face:Set(e.npc, e.level, e.levelApprox)
		r.title:ClearAllPoints()
		r.title:SetPoint("TOPLEFT", 76, -14)
		r.title:SetPoint("TOPRIGHT", -16, -14)
		r.title:SetText(e.name)
		r.title:SetTextColor(unpack(e.other and C.muted or C.text))
		r.sub:SetText(L("%d items"):format(#e.items)
			.. (e.upCount > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. "▲ " .. e.upCount .. "|r") or ""))
		r.onClick = function()
			lootPick[area] = n
			QL.RenderWindow(false)
		end
		selectRow(r, n == data.pick)
		y = y + BOSS_ROW_H
	end
	if #data.entries == 0 then
		i = i + 1
		local h = placeRow(list, i, y, ZONES_ROW_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText(L(pageQuery(page) and "Nothing matches." or "No gear known for this dungeon yet."))
		h.title:SetTextColor(unpack(C.muted))
		h.sub:SetText(L("The database lists few drops here. What you loot inside is remembered and shows up here."))
		h.sep:Hide()
		selectRow(h, false)
		y = y + ZONES_ROW_H
	end
	local bossCount = 0
	for _, e in ipairs(data.entries) do if not e.other then bossCount = bossCount + 1 end end
	page.sub:SetText(L("%d items from %d bosses"):format(data.total, bossCount)
		.. (data.upCount > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. L("▲ %d upgrades for you"):format(data.upCount) .. "|r") or "")
		.. (data.above > 0 and ("  ·  " .. T.Hex(C.dim) .. L("%d above your level hidden"):format(data.above) .. "|r") or ""))
	page.lootShown = { total = data.total, bosses = #data.entries, upgrades = data.upCount, pick = data.pick, above = data.above }
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
end

-- The middle: the picked boss with its gear as cards
local function buildLootPanel(main)
	local T, C = QL.Theme, QL.Theme.C
	local p = CreateFrame("Frame", nil, main)
	p:SetAllPoints(main)
	p:SetFrameLevel(main:GetFrameLevel() + 62)
	T.Fill(p, C.canvas)
	p.face = bossFace(p, 76)
	p.face:SetPoint("TOPLEFT", 32, -28)
	p.name = T.Text(p, 22, C.text, nil, true)
	p.name:SetPoint("LEFT", p.face, "RIGHT", 22, 10)
	p.name:SetPoint("RIGHT", p, "RIGHT", -24, 0)
	p.sub = T.Text(p, 12, C.muted)
	p.sub:SetPoint("TOPLEFT", p.name, "BOTTOMLEFT", 0, -6)
	p.line = p:CreateTexture(nil, "ARTWORK")
	p.line:SetTexture(T.WHITE)
	p.line:SetPoint("TOPLEFT", 24, -122); p.line:SetPoint("TOPRIGHT", -24, -122)
	p.line:SetHeight(1)
	T.Color(p.line, C.lineSoft)
	p.scroll = T.Scroll(p)
	p.scroll:SetPoint("TOPLEFT", 24, -134)
	p.scroll:SetPoint("BOTTOMRIGHT", -24, 16)
	p.cards = {}
	p:Hide()
	return p
end

local function lootCard(p, i)
	local c = p.cards[i]
	if c then return c end
	local T, C = QL.Theme, QL.Theme.C
	c = CreateFrame("Button", nil, p.scroll.child)
	c:SetHeight(54)
	c.bg = T.Fill(c, C.card)
	T.Border(c, C.lineSoft)
	c.iconFrame = CreateFrame("Frame", nil, c)
	c.iconFrame:SetSize(38, 38)
	c.iconFrame:SetPoint("LEFT", 9, 0)
	c.icon = c.iconFrame:CreateTexture(nil, "ARTWORK")
	c.icon:SetPoint("TOPLEFT", 1, -1); c.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	c.name = T.Text(c, 13, C.text, nil, true)
	c.name:SetPoint("TOPLEFT", c.iconFrame, "TOPRIGHT", 12, -3)
	c.name:SetPoint("RIGHT", c, "RIGHT", -110, 0)
	c.kind = T.Text(c, 11, C.muted)
	c.kind:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -5)
	c.kind:SetPoint("RIGHT", c, "RIGHT", -110, 0)
	-- a status colour carries its label in slot 4: only its r, g, b here
	local ok = T.STATUS.done
	c.up = T.Text(c, 11, { ok[1], ok[2], ok[3], 1 }, nil, true)
	c.up:SetPoint("RIGHT", -14, 0)
	c.up:SetJustifyH("RIGHT")
	if c.RegisterForClicks then c:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	c:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.cardHover)
		local gt = rawget(_G, "GameTooltip")
		if not (self.itemId and gt and gt.SetOwner and gt.SetItemByID) then return end
		gt:SetOwner(self, "ANCHOR_RIGHT")
		pcall(gt.SetItemByID, gt, self.itemId)
		if self.upgrade then gt:AddLine(" "); gt:AddLine("▲ " .. QL.UpgradeText(self.upgrade), 0.3, 0.85, 0.45) end
		gt:AddLine(L("Shift-click: link in the chat · Ctrl-click: try it on"), 0.5, 0.55, 0.6)
		gt:Show()
		local cmp = rawget(_G, "GameTooltip_ShowCompareItem")
		if type(cmp) == "function" then pcall(cmp, gt) end
	end)
	c:SetScript("OnLeave", function(self)
		T.Color(self.bg, C.card)
		for _, n in ipairs({ "GameTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }) do
			local t = rawget(_G, n)
			if t and t.Hide then t:Hide() end
		end
	end)
	c:SetScript("OnClick", function(self)
		local getInfo = rawget(_G, "GetItemInfo")
		local ok, _, link = false, nil, nil
		if type(getInfo) == "function" then ok, _, link = pcall(getInfo, self.itemId) end
		if not ok or type(link) ~= "string" then link = nil end
		local shift = IsShiftKeyDown and IsShiftKeyDown()
		local ctrl = IsControlKeyDown and IsControlKeyDown()
		if (shift or ctrl) and not link then return end
		if shift then
			local insert = rawget(_G, "ChatEdit_InsertLink")
			if type(insert) == "function" then pcall(insert, link) end
		elseif ctrl then
			local dress = rawget(_G, "DressUpItemLink")
			if type(dress) == "function" then pcall(dress, link) end
		elseif self.area then
			-- a plain click: the item's details in the right-hand pane
			QL.LootPickItem(self.area, self.itemId)
		end
	end)
	p.cards[i] = c
	return c
end

local function showLootPanel(p, data, area)
	local T, C = QL.Theme, QL.Theme.C
	p:Show()
	local e = data and data.pick and data.entries[data.pick]
	if not e then
		p.face:Hide()
		p.name:SetText(L("No gear known for this dungeon yet."))
		p.sub:SetText(L("The database lists few drops here. What you loot inside is remembered and shows up here."))
		for _, c in ipairs(p.cards) do c:Hide() end
		p.drawn = nil
		return
	end
	p.face:Show()
	p.face:Set(e.npc, e.level, e.levelApprox)
	p.name:SetText(e.name)
	local lvText = e.level and (e.levelApprox and L("about Lv %d"):format(e.level) or L("Lv %d"):format(e.level))
	p.sub:SetText(L("%d items"):format(#e.items) .. (lvText and ("  ·  " .. lvText) or "")
		.. (e.upCount > 0 and ("  ·  " .. T.Hex(T.STATUS.done) .. L("▲ %d upgrades for you"):format(e.upCount) .. "|r") or ""))
	local y = 0
	for i, item in ipairs(e.items) do
		local c = lootCard(p, i)
		local f = QL.ItemFacts(item)
		c.itemId, c.upgrade, c.area = item, data.ups[item], area
		local pinned = QL.LootPickedItem(area) == item
		T.Border(c, pinned and C.accent or C.lineSoft)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", p.scroll.child, "TOPLEFT", 0, -y)
		c:SetPoint("RIGHT", p.scroll, "RIGHT", -6, 0)
		local qc = QL.GEAR_QUALITY_COLORS and QL.GEAR_QUALITY_COLORS[(f and f.quality) or 1] or C.text
		c.icon:SetTexture((f and f.icon) or (QL.ItemIcon and QL.ItemIcon(item)) or "Interface\\Icons\\INV_Misc_QuestionMark")
		T.Border(c.iconFrame, { qc[1], qc[2], qc[3], 0.9 })
		c.name:SetText(T.Hex(qc) .. ((f and f.name) or QL.I(item, "name") or ("#" .. item)) .. "|r")
		local high = data.high and data.high[item]
		c.kind:SetText(QL.LootItemKind(f) .. (high and f and f.req and ("  ·  " .. T.Hex(C.danger) .. L("Requires Lv %d"):format(f.req) .. "|r") or ""))
		c:SetAlpha(high and 0.6 or 1)
		c.up:SetText(c.upgrade and ("▲ " .. L("Upgrade")) or "")
		c:Show()
		y = y + 54 + 8
	end
	for i = #e.items + 1, #p.cards do p.cards[i]:Hide() end
	p.scroll:SetContentHeight(y + 4)
	p.drawn = { name = e.name, items = #e.items }
end

-- The right-hand pane over the loot (instead of the quest details): what in this dungeon is an upgrade
-- for you, the quests that need the picked boss (its creature or something it drops), and the item
-- pinned by a click on its card. Stats are the game's (GetItemStats); the upgrade mark stays an estimate.
local lootItemPick = {} -- area -> the pinned item
function QL.LootPickedItem(area) return lootItemPick[area] end
function QL.LootPickItem(area, item, bossIndex)
	lootItemPick[area] = item
	if bossIndex then lootPick[area] = bossIndex end
	QL.RenderWindow(false)
end

local SIDE_PAD = 16
local SIDE_W = INSPECTOR_W - 2 * SIDE_PAD

local function buildLootSide(f)
	local T, C = QL.Theme, QL.Theme.C
	local s = CreateFrame("Frame", nil, f)
	s:SetPoint("TOPRIGHT", 0, -HEADER_H)
	s:SetPoint("BOTTOMRIGHT")
	s:SetWidth(INSPECTOR_W)
	s:SetFrameLevel((f.inspector.frame:GetFrameLevel() or 1) + 10)
	T.Fill(s, C.sidebar)
	T.Line(s, C.line, "LEFT")
	s.scroll = T.Scroll(s)
	s.scroll:SetPoint("TOPLEFT", 1, 0)
	s.scroll:SetPoint("BOTTOMRIGHT", 0, 0)
	s.heads, s.rows, s.notes = {}, {}, {}
	-- the pinned item
	local d = CreateFrame("Frame", nil, s.scroll.child)
	d:SetWidth(SIDE_W)
	d.iconFrame = CreateFrame("Frame", nil, d)
	d.iconFrame:SetSize(46, 46)
	d.iconFrame:SetPoint("TOPLEFT", 0, 0)
	d.icon = d.iconFrame:CreateTexture(nil, "ARTWORK")
	d.icon:SetPoint("TOPLEFT", 1, -1); d.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	d.name = T.Text(d, 15, C.text, nil, true)
	d.name:SetPoint("TOPLEFT", d.iconFrame, "TOPRIGHT", 12, -2)
	d.name:SetWidth(SIDE_W - 58)
	if d.name.SetWordWrap then d.name:SetWordWrap(true) end
	d.kind = T.Text(d, 11, C.muted)
	d.kind:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
	d.lines = {}
	d:Hide()
	s.detail = d
	s:Hide()
	return s
end

local function sideHeading(s, i, y, text)
	local T, C = QL.Theme, QL.Theme.C
	local h = s.heads[i]
	if not h then
		h = CreateFrame("Frame", nil, s.scroll.child)
		h:SetHeight(24)
		h.text = T.Text(h, 10, C.accent, nil, true)
		h.text:SetPoint("BOTTOMLEFT", 0, 6)
		h.line = h:CreateTexture(nil, "BORDER")
		h.line:SetTexture(T.WHITE)
		h.line:SetHeight(1)
		h.line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
		h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
		T.Color(h.line, C.lineSoft)
		s.heads[i] = h
	end
	h:ClearAllPoints()
	h:SetPoint("TOPLEFT", s.scroll.child, "TOPLEFT", SIDE_PAD, -y)
	h:SetWidth(SIDE_W)
	h.text:SetText(text)
	h:Show()
	return y + 28
end

local function sideNote(s, i, y, text)
	local T, C = QL.Theme, QL.Theme.C
	local n = s.notes[i]
	if not n then
		n = T.Text(s.scroll.child, 11, C.muted)
		n:SetWidth(SIDE_W)
		n:SetJustifyH("LEFT")
		if n.SetWordWrap then n:SetWordWrap(true) end
		s.notes[i] = n
	end
	n:ClearAllPoints()
	n:SetPoint("TOPLEFT", s.scroll.child, "TOPLEFT", SIDE_PAD, -y)
	n:SetText(text)
	n:Show()
	return y + math.max(14, n:GetStringHeight() or 14) + 10
end

-- a row: an item (icon, name, a line under it) or a quest (title, a line under it)
local function sideRow(s, i, y, height)
	local T, C = QL.Theme, QL.Theme.C
	local r = s.rows[i]
	if not r then
		r = CreateFrame("Button", nil, s.scroll.child)
		r.bg = T.Fill(r, { 0, 0, 0, 0 })
		r.iconFrame = CreateFrame("Frame", nil, r)
		r.iconFrame:SetSize(30, 30)
		r.iconFrame:SetPoint("LEFT", 6, 0)
		r.icon = r.iconFrame:CreateTexture(nil, "ARTWORK")
		r.icon:SetPoint("TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.title = T.Text(r, 12, C.text, nil, true)
		r.sub = T.Text(r, 10, C.muted)
		r:SetScript("OnEnter", function(self)
			T.Color(self.bg, C.rowHover)
			local gt = self.itemId and rawget(_G, "GameTooltip")
			if gt and gt.SetOwner and gt.SetItemByID then
				gt:SetOwner(self, "ANCHOR_LEFT")
				pcall(gt.SetItemByID, gt, self.itemId)
				gt:Show()
			elseif self.questId then
				local tip = QL.Tip()
				tip:SetOwner(self, "ANCHOR_LEFT")
				QL.FillQuestTooltip(tip, self.questId)
				tip:Show()
			end
		end)
		r:SetScript("OnLeave", function(self)
			T.Color(self.bg, { 0, 0, 0, 0 })
			local gt = rawget(_G, "GameTooltip")
			if gt and gt.Hide then gt:Hide() end
			QL.Tip():Hide()
		end)
		r:SetScript("OnClick", function(self) if self.onClick then self.onClick(self) end end)
		s.rows[i] = r
	end
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", s.scroll.child, "TOPLEFT", SIDE_PAD - 6, -y)
	r:SetSize(SIDE_W + 12, height)
	r.itemId, r.questId, r.onClick = nil, nil, nil
	r:Show()
	return r
end

local function sideItemLook(r, item, sub)
	local T, C = QL.Theme, QL.Theme.C
	local f = QL.ItemFacts and QL.ItemFacts(item)
	local qc = QL.GEAR_QUALITY_COLORS and QL.GEAR_QUALITY_COLORS[(f and f.quality) or 1] or C.text
	r.itemId = item
	r.iconFrame:Show()
	r.icon:SetTexture((f and f.icon) or (QL.ItemIcon and QL.ItemIcon(item)) or "Interface\\Icons\\INV_Misc_QuestionMark")
	T.Border(r.iconFrame, { qc[1], qc[2], qc[3], 0.9 })
	r.title:ClearAllPoints()
	r.title:SetPoint("TOPLEFT", r.iconFrame, "TOPRIGHT", 10, -1)
	r.title:SetPoint("RIGHT", r, "RIGHT", -6, 0)
	r.title:SetText(T.Hex(qc) .. ((f and f.name) or QL.I(item, "name") or ("#" .. item)) .. "|r")
	r.sub:ClearAllPoints()
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -6, 0)
	r.sub:SetText(sub or "")
end

-- the game's names for its stat keys ("ITEM_MOD_STRENGTH_SHORT" -> "Strength"), else the key
local function statName(key)
	local v = rawget(_G, key)
	if type(v) == "string" and v ~= "" then return v end
	return (tostring(key):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower())
end

local function showLootSide(s, data, area, ctx)
	local T, C = QL.Theme, QL.Theme.C
	s:Show()
	for _, h in ipairs(s.heads) do h:Hide() end
	for _, r in ipairs(s.rows) do r:Hide() end
	for _, n in ipairs(s.notes) do n:Hide() end
	s.detail:Hide()
	data = data or { entries = {}, ups = {}, upCount = 0 }
	local y, hi, ri, ni = SIDE_PAD, 0, 0, 0
	local drawn = { upgrades = 0, quests = 0 }

	-- 1. what helps you here: every upgrade of the dungeon, boss by boss
	hi = hi + 1
	y = sideHeading(s, hi, y, L("FOR YOU") .. "  ·  " .. (data.upCount or 0))
	for n, e in ipairs(data.entries) do
		for _, item in ipairs(e.items) do
			local u = data.ups[item]
			if u then
				ri = ri + 1
				local r = sideRow(s, ri, y, 44)
				sideItemLook(r, item, e.name .. "  ·  " .. T.Hex(T.STATUS.done) .. QL.UpgradeText(u) .. "|r")
				r.onClick = function() QL.LootPickItem(area, item, n) end
				y = y + 46
				drawn.upgrades = drawn.upgrades + 1
			end
		end
	end
	if drawn.upgrades == 0 then
		ni = ni + 1
		y = sideNote(s, ni, y, L("Nothing here beats your gear."))
	end
	y = y + 6

	-- 2. the picked boss's quests
	local entry = data.pick and data.entries[data.pick]
	if entry and not entry.other then
		local quests = QL.BossQuests(area, entry, ctx)
		hi = hi + 1
		y = sideHeading(s, hi, y, L("QUESTS FOR THIS BOSS") .. "  ·  " .. #quests)
		for k, row in ipairs(quests) do
			if k > 8 then break end
			ri = ri + 1
			local r = sideRow(s, ri, y, 40)
			r.questId = row.id
			r.iconFrame:Hide()
			r.title:ClearAllPoints()
			r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -5)
			r.title:SetPoint("RIGHT", r, "RIGHT", -6, 0)
			r.title:SetText(QL.QuestTitle(row.id))
			local tc = QL.TitleColor and { QL.TitleColor(row.id, ctx) } or {}
			if tc[1] then r.title:SetTextColor(tc[1], tc[2], tc[3], 1) else r.title:SetTextColor(unpack(C.text)) end
			r.sub:ClearAllPoints()
			r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
			r.sub:SetPoint("RIGHT", r, "RIGHT", -6, 0)
			local st = T.STATUS[row.status] or T.STATUS.locked
			local xp = QL.QuestXPAt and QL.QuestXPAt(row.id, ctx.level)
			r.sub:SetText(T.Hex({ st[1], st[2], st[3] }) .. QL.StatusLabel(row.id, row.status, ctx) .. "|r"
				.. (xp and ("  ·  " .. QL.XPText(xp)) or ""))
			r.onClick = function() QL.Open(row.id) end
			y = y + 42
			drawn.quests = drawn.quests + 1
		end
		if #quests == 0 then
			ni = ni + 1
			y = sideNote(s, ni, y, L("No quest asks for this boss."))
		end
		y = y + 6
	end

	-- 3. the pinned item
	hi = hi + 1
	y = sideHeading(s, hi, y, L("PICKED ITEM"))
	local item = lootItemPick[area]
	local f = item and QL.ItemFacts and QL.ItemFacts(item)
	if not item then
		ni = ni + 1
		y = sideNote(s, ni, y, L("Click an item for its details."))
	else
		local d = s.detail
		local qc = QL.GEAR_QUALITY_COLORS and QL.GEAR_QUALITY_COLORS[(f and f.quality) or 1] or C.text
		d:ClearAllPoints()
		d:SetPoint("TOPLEFT", s.scroll.child, "TOPLEFT", SIDE_PAD, -y)
		d.icon:SetTexture((f and f.icon) or (QL.ItemIcon and QL.ItemIcon(item)) or "Interface\\Icons\\INV_Misc_QuestionMark")
		T.Border(d.iconFrame, { qc[1], qc[2], qc[3], 0.9 })
		d.name:SetText(T.Hex(qc) .. ((f and f.name) or QL.I(item, "name") or ("#" .. item)) .. "|r")
		d.kind:SetText(QL.LootItemKind(f))
		-- the lines under it: levels, stats, the upgrade, who drops it, where else
		local lines = {}
		local function add(text, color) lines[#lines + 1] = { text, color } end
		local lv = {}
		if f and f.ilvl then lv[#lv + 1] = L("Item level %d"):format(f.ilvl) end
		if f and f.req and f.req > 1 then
			local col = (ctx.level and f.req > ctx.level) and C.danger or C.muted
			lv[#lv + 1] = T.Hex(col) .. L("Requires Lv %d"):format(f.req) .. "|r"
		end
		if #lv > 0 then add(table.concat(lv, "  ·  "), C.muted) end
		do
			local st = QL.ItemStats(item)
			if st then
				local keys = {}
				for k, v in pairs(st) do if type(v) == "number" and v ~= 0 then keys[#keys + 1] = k end end
				table.sort(keys, function(a, b) return statName(a) < statName(b) end)
				for _, k in ipairs(keys) do add(("+%d %s"):format(st[k], statName(k)), C.text) end
			end
		end
		local u = data.ups[item]
		if u then
			add("▲ " .. QL.UpgradeText(u), { T.STATUS.done[1], T.STATUS.done[2], T.STATUS.done[3] })
			if u.from and u.from.name then add(L("Replaces: %s"):format(u.from.name), C.muted) end
		end
		local by = {}
		for _, e in ipairs(data.entries) do
			for _, it in ipairs(e.items) do if it == item then by[#by + 1] = e.name end end
		end
		if #by > 0 then add(L("Dropped by: %s"):format(table.concat(by, ", ")), C.muted) end
		-- the same item elsewhere: creatures of other dungeons that drop it (at most three)
		local elsewhere, seen = {}, {}
		for _, npc in ipairs(QL.Ids(QL.I(item, "npcDrops"))) do
			local zone = QL.N(npc, "zoneID")
			local other = type(zone) == "number" and QL.DungeonAreaOf and QL.DungeonAreaOf(zone)
			if other and other ~= area and not seen[other] and #elsewhere < 3 then
				seen[other] = true
				local info = QL.DungeonInfo and QL.DungeonInfo(other)
				local who = QL.N(npc, "name")
				elsewhere[#elsewhere + 1] = (info and info.name or ("#" .. other)) .. (type(who) == "string" and (" — " .. who) or "")
			end
		end
		if #elsewhere > 0 then add(L("Also drops in: %s"):format(table.concat(elsewhere, "; ")), C.muted) end
		-- lay them out under the icon and the name
		local top = math.max(46, (d.name:GetStringHeight() or 16) + (d.kind:GetStringHeight() or 12) + 8) + 10
		for k, l in ipairs(lines) do
			local fs = d.lines[k]
			if not fs then
				fs = T.Text(d, 11, C.text)
				fs:SetWidth(SIDE_W)
				fs:SetJustifyH("LEFT")
				if fs.SetWordWrap then fs:SetWordWrap(true) end
				d.lines[k] = fs
			end
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -top)
			fs:SetText(l[1])
			fs:SetTextColor(l[2][1], l[2][2], l[2][3], 1)
			fs:Show()
			top = top + math.max(12, fs:GetStringHeight() or 12) + 5
		end
		for k = #lines + 1, #d.lines do d.lines[k]:Hide() end
		d:SetHeight(top)
		d:Show()
		y = y + top + 8
		drawn.item = item
	end
	s.scroll:SetContentHeight(y + SIDE_PAD)
	s.drawn = drawn
end

-- The Loot tab (page "loot", under Dungeons on the rail): every dungeon and raid with how many pieces of
-- gear it drops for you and how many are upgrades (cached a few seconds per quest-log state), grouped
-- like the Dungeons tab; a click opens that dungeon's bosses, gear cards and the right-hand pane
-- (setting lootArea; "‹ Dungeons" or the rail button on its own page goes back).
-- The counts depend on your level, your gear, the Loot settings and the loot known: kept until one of
-- these changes. Item details the client sends later never reset them (they come by the thousand while
-- the counts are worked out, and resetting on them redrew the list over and over).
local lootSummaryCache
local lootStamp = 0
local function lootChanged() lootStamp = lootStamp + 1 end
for _, ev in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "LOOT_CLOSED" }) do QL.Event(ev, lootChanged) end
QL.On("INDEX_READY", lootChanged)
QL.On("SETTING_CHANGED", function(key) if type(key) == "string" and key:sub(1, 4) == "loot" and key ~= "lootArea" then lootChanged() end end)
local function summaryCache(ctx)
	local c = lootSummaryCache
	local level = ctx and ctx.level
	if not c or c.stamp ~= lootStamp or c.level ~= level then
		c = { stamp = lootStamp, level = level, areas = {} }
		lootSummaryCache = c
	end
	return c
end

-- the waiting dungeons, a few per frame; without a frame loop (tests) all at once
local SUMMARY_PER_FRAME = 3
local summaryJob
local function computeSummaries(ctx, areas)
	local c = summaryCache(ctx)
	local function one(area)
		if not c.areas[area] then
			local d = lootData(nil, area, ctx)
			c.areas[area] = { total = d.total, ups = d.upCount }
		end
	end
	if not CreateFrame or not (C_Timer and C_Timer.After) then
		for _, a in ipairs(areas) do one(a) end
		return true
	end
	summaryJob = summaryJob or CreateFrame("Frame")
	local pos = 1
	local function step(count)
		for _ = 1, count do
			local a = areas[pos]
			if not a then
				summaryJob:SetScript("OnUpdate", nil)
				summaryJob.finish = nil
				if win and win:IsShown() and QL.DB().page == "loot" then QL.RenderWindow(false) end
				return true
			end
			one(a)
			pos = pos + 1
		end
		return false
	end
	summaryJob.finish = function() step(#areas + 1) end
	summaryJob:SetScript("OnUpdate", function() step(SUMMARY_PER_FRAME) end)
	return false
end

-- test hook: the background counts done at once (the mock client has no frame loop)
function QL.FinishLootSummaries()
	if summaryJob and summaryJob.finish then summaryJob.finish() end
end

-- a dungeon's counts when known, else nil (asked for in the background by renderLootList)
local function lootSummary(area, ctx)
	return summaryCache(ctx).areas[area]
end

-- what the new interface's loot pages (Loot.lua) borrow from the classic ones
function QL.LootData(page, area, ctx) return lootData(page, area, ctx) end
QL.LootBossFace = bossFace
QL.LootBuildPanel = buildLootPanel
QL.LootShowPanel = showLootPanel
QL.LootShowSide = showLootSide
QL.LootSummary = lootSummary
QL.LootComputeSummaries = computeSummaries
function QL.LootPick(area, n) lootPick[area] = n end
function QL.LootBuildSide(parent)
	-- built to sit in the window's right column: made to fill a frame of the new page instead
	local had = parent.inspector
	parent.inspector = { frame = parent }
	local side = buildLootSide(parent)
	parent.inspector = had
	return side
end

local function renderLootList(page, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list
	page.back:Hide()
	page.zone:SetText(L("Loot"))
	page.filter:SetPlaceholder(L("Filter dungeons by name"))
	page:ShowSort(false)
	local q = pageQuery(page)
	local groups, shown, withUps = {}, 0, 0
	-- the counts not known yet: worked out in the background (the list shows "…" until then)
	local missing = {}
	for _, d in ipairs(QL.DungeonOverview(ctx)) do
		if d.kind ~= "battleground" and not lootSummary(d.area, ctx) then missing[#missing + 1] = d.area end
	end
	if #missing > 0 then computeSummaries(ctx, missing) end
	for _, d in ipairs(QL.DungeonOverview(ctx)) do
		if d.kind ~= "battleground" and (not q or d.name:lower():find(q, 1, true)) then
			local key = d.kind
			if d.minLevel and ctx.level and select(2, QL.ZoneBand(d.minLevel, d.maxLevel, ctx.level)) == "inside" then key = "level" end
			local sum = lootSummary(d.area, ctx) or { total = 0, ups = 0, waiting = true }
			groups[key] = groups[key] or {}
			table.insert(groups[key], { d = d, sum = sum })
			shown = shown + 1
			if sum.ups > 0 then withUps = withUps + 1 end
		end
	end
	-- within a group: the ones with upgrades for you first, then by level
	for _, g in pairs(groups) do
		table.sort(g, function(a, b)
			if (a.sum.ups > 0) ~= (b.sum.ups > 0) then return a.sum.ups > 0 end
			if a.sum.ups ~= b.sum.ups then return a.sum.ups > b.sum.ups end
			return (a.d.minLevel or 0) < (b.d.minLevel or 0)
		end)
	end
	page.sub:SetText(L("%d places · %d with upgrades for you"):format(shown, withUps))
	local i, y = 0, 0
	for _, g in ipairs(DUNGEON_GROUPS) do
		if groups[g.key] then
			i = i + 1
			local h = placeRow(list, i, y, ZONES_HEAD_H)
			h.isHeader = true
			h.title:SetPoint("TOPLEFT", 18, -12)
			h.title:SetText(L(g.label):upper())
			h.title:SetTextColor(unpack(C.dim))
			h.sub:Hide(); h.sep:Hide()
			selectRow(h, false)
			T.Color(h.bg, C.sidebar)
			y = y + ZONES_HEAD_H
			for _, e in ipairs(groups[g.key]) do
				local d, sum = e.d, e.sum
				i = i + 1
				local r = placeRow(list, i, y, ZONES_ROW_H)
				r.zone = d
				r.onClick = function(self)
					QL.DB().lootArea = self.zone.area
					if page.filter:GetText() ~= "" then page.filter:SetText("") end
					QL.RenderWindow(false)
				end
				r.title:SetText(d.name)
				r.title:SetTextColor(unpack(sum.total > 0 and C.text or C.muted))
				local parts = {}
				if g.key == "level" then parts[#parts + 1] = T.Hex(C.accent2) .. dungeonKindLabel(d.kind) .. "|r" end
				local lt = zoneLevelText(d, ctx.level)
				if lt then parts[#parts + 1] = lt end
				parts[#parts + 1] = sum.waiting and "…" or (sum.total > 0 and L("%d items"):format(sum.total) or L("No gear known yet"))
				r.sub:SetText(table.concat(parts, "  ·  "))
				if sum.ups > 0 then
					local up = T.STATUS.done
					r.chip:SetText("▲ " .. sum.ups)
					r.chip:SetTextColor(up[1], up[2], up[3], 1)
				end
				selectRow(r, false)
				y = y + ZONES_ROW_H
			end
		end
	end
	if shown == 0 then
		i = i + 1
		local h = placeRow(list, i, y, ZONES_ROW_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText(L("Nothing matches."))
		h.title:SetTextColor(unpack(C.muted))
		h.sub:SetText("")
		selectRow(h, false)
		y = y + ZONES_ROW_H
	end
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
	page.lootList = { shown = shown, withUps = withUps }
end

local function renderLootPage()
	local page = win.lootPage
	if QL.DataStatus() ~= "ok" or not QL.IndexReady() then
		page.back:Hide()
		page.zone:SetText(L("Loot"))
		hideRows(page.list, 1)
		if QL.DataStatus() ~= "ok" then
			page.sub:SetText(L("QuestieDB is missing."))
		else
			page.sub:SetText(L("Building the chain index..."))
			QL.WhenIndexed(QL.RenderWindow)
		end
		return
	end
	local ctx = QL.Context()
	local area = QL.DB().lootArea
	if type(area) == "number" then
		local info = QL.DungeonInfo and QL.DungeonInfo(area)
		page.zone:SetText(info and info.name or ("#" .. area))
		page.back:SetLabel("‹  " .. L("Loot"))
		page.back:Show()
		page.filter:SetPlaceholder(L("Filter items by name"))
		page:ShowSort(false)
		renderDungeonLoot(page, ctx, area, page.list)
	else
		renderLootList(page, ctx)
	end
end

local function renderDungeonQuests(page, ctx, area)
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list
	page.back:SetLabel("‹  " .. L("Dungeons"))
	page.back:Show()
	page.mapBtn:SetLabel(L("Map"))
	page.mapBtn:SetActive(mapMode)
	page.mapBtn:Show()
	local d
	for _, e in ipairs(QL.DungeonOverview(ctx)) do if e.area == area then d = e; break end end
	local info = d or (QL.DungeonInfo and QL.DungeonInfo(area))
	page.zone:SetText(info and info.name or (QL.AreaName(area) or ("#" .. area)))
	page.filter:SetPlaceholder(L("Filter quests by name"))
	local scope = QL.DungeonScope()
	page:ShowSort(scope ~= "plan" and scope ~= "loot")
	page.filter:SetPlaceholder(L(scope == "loot" and "Filter items by name" or "Filter quests by name"))
	-- the scope switches: all / inside / outside / plan / loot, sharing the row's width evenly (fixed
	-- widths ran past the panel's edge)
	page.scopes:Show()
	local sw = page.scopes:GetWidth() or 0
	if sw > 0 then
		local gap = 4
		local bw = math.floor((sw - (#SCOPES - 1) * gap) / #SCOPES)
		for k, e in ipairs(SCOPES) do
			local b = page.scopeButtons[e[1]]
			if b then
				b:SetWidth(bw)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", page.scopes, "TOPLEFT", (k - 1) * (bw + gap), 0)
			end
		end
	end
	for key, b in pairs(page.scopeButtons) do
		b:SetLabel(L(b.text))
		b:SetActive(key == scope)
	end
	-- the faction switches (not over the plan: it is always your own quests)
	local faction = QL.DungeonFactionFilter()
	local questScope = scope ~= "plan" and scope ~= "loot"
	page.factions:SetShown(questScope)
	page.list:SetPoint("TOPLEFT", 0, questScope and -164 or -136)
	for key, b in pairs(page.factionButtons) do
		b:SetLabel(L(b.text))
		b:SetActive(key == faction)
	end
	-- the footer: entrance and route
	page.foot:Show()
	page.list:SetPoint("BOTTOMRIGHT", 0, page.foot:GetHeight() + 4)
	local hasEntrance = info and info.entrances and #info.entrances > 0
	page.entrance:SetLabel(L("Point at the entrance"))
	page.entrance:SetAlpha(hasEntrance and 1 or 0.4)
	page.entrance.area, page.entrance.known = area, hasEntrance
	local toRoute = #(dungeonRoutePlan(area, ctx))
	page.addRoute:SetLabel(QL.RouteActive() and L("Add to route") or L("Start a route"))
	page.addRoute:SetAlpha(toRoute > 0 and 1 or 0.4)
	page.addRoute.area, page.addRoute.count = area, toRoute
	if scope == "plan" then
		renderDungeonPlan(page, ctx, area, list)
		return
	end
	local rows = {}
	for _, row in ipairs(QL.DungeonRelated(area, ctx)) do
		if (scope == "all" or row.place == scope) and factionOk(row, faction) then rows[#rows + 1] = row end
	end
	local mySide = playerFaction()
	local TIER = { ready = 1, active = 1, available = 1, toolow = 2, locked = 2 }
	sortRows(rows, QL.DB()[page.sortKey], ctx, function(row)
		local tier = TIER[row.status] or 3
		return tier, row.id, tier < 3 and QL.QuestXPAt(row.id, ctx.level) or nil, row.level
	end)
	local q = pageQuery(page)
	local total = #rows
	if q then
		local kept = {}
		for _, row in ipairs(rows) do if questMatches(row.id, q) then kept[#kept + 1] = row end end
		rows = kept
		page.sub:SetText(L("%d of %d match"):format(#rows, total))
	elseif d then
		local lt = zoneLevelText(d, ctx.level)
		page.sub:SetText(T.Hex(C.accent2) .. dungeonKindLabel(d.kind) .. "|r  ·  " .. (lt and (lt .. "  ·  ") or "")
			.. (d.total > 0 and (L("%d/%d done"):format(d.done, d.total) .. "  ·  " .. L("%d to take"):format(d.available)) or L("No quests for you")))
	else
		page.sub:SetText(L("No quests for your character here."))
	end
	local y = 0
	for i, row in ipairs(rows) do
		local id, st = row.id, row.status
		local r = placeRow(list, i, y, SEARCH_ROW_H)
		r.questId, r.openId = id, id
		local faded = st == "done" or st == "closed" or st == "other"
		r.arrowOnClick = not faded
		r.sub:SetPoint("RIGHT", r, "RIGHT", -86, 0)
		if st == "available" or st == "active" or st == "ready" then
			r.distId = id
			r.dist:SetText(QL.DistanceMarkup and QL.DistanceMarkup(id, ctx) or "")
		end
		local pointed = QL.ArrowQuest and QL.ArrowQuest() == id
		local stop = QL.RouteStop and QL.RouteStop(id)
		r.title:SetText((pointed and (T.Hex(C.accent) .. "» |r") or "") .. (QL.FactionMarkup and (QL.FactionMarkup(row.faction, 13) .. " ") or "")
			.. ((not faded and QL.GearMark) and QL.GearMark(id, ctx) or "") .. QL.QuestTitle(id))
		r.title:SetTextColor(unpack(faded and C.muted or (QL.TitleColor(id, ctx) or C.text)))
		local s = T.STATUS[st] or T.STATUS.locked
		local chain = QL.ChainSummary(id, ctx)
		local statusText = QL.StatusLabel(id, st, ctx)
		if row.mine == false and row.faction ~= "both" and mySide and row.faction ~= mySide then statusText = L("Other faction") end
		-- where it is done: inside (and which ends are outside) or how it hangs on the dungeon
		local where
		if row.rel == "dungeon" then
			local outs = {}
			if row.pickupOut then outs[#outs + 1] = L("pick up outside") end
			if row.turninOut then outs[#outs + 1] = L("turn in outside") end
			where = T.Hex(C.accent2) .. L("Inside") .. "|r" .. (#outs > 0 and (" (" .. table.concat(outs, ", ") .. ")") or "")
		else
			where = T.Hex(T.STATUS.ready) .. L(REL_LABEL[row.rel] or "Outside") .. "|r"
		end
		r.sub:SetText((row.level and (QL.LevelMarkup(id, ctx) .. "  ·  ") or "")
			.. T.Hex(s) .. statusText .. "|r  ·  " .. where
			.. (chain and ("  ·  " .. L("Chain %d/%d"):format(chain.index, chain.total)) or "")
			.. (stop and ("  ·  " .. T.Hex(C.accent) .. L("Route stop %d"):format(stop) .. "|r") or ""))
		local xp = (not faded) and QL.QuestXPAt(id, ctx.level) or nil
		if xp then
			r.chip:SetText("+" .. QL.XPText(xp))
			r.chip:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		end
		selectRow(r, id == focusId)
		y = y + SEARCH_ROW_H
	end
	hideRows(list, #rows + 1)
	list:SetContentHeight(y + 8)
end

local function renderDungeons()
	local page = win.dungeonsPage
	if QL.DataStatus() ~= "ok" or not QL.IndexReady() then
		page.back:Hide()
		page.mapBtn:Hide()
		page.foot:Hide()
		page.scopes:Hide()
		page.factions:Hide()
		page.zone:SetText(L("Dungeons"))
		hideRows(page.list, 1)
		if QL.DataStatus() ~= "ok" then
			page.sub:SetText(L("QuestieDB is missing."))
		else
			page.sub:SetText(L("Building the chain index..."))
			QL.WhenIndexed(QL.RenderWindow)
		end
		return
	end
	local ctx = QL.Context()
	local area = QL.DB().dungeonsArea
	if type(area) == "number" then renderDungeonQuests(page, ctx, area) else renderDungeonList(page, ctx) end
end

-- Sidebar: Search ---------------------------------------------------------------------------

-- Sidebar: Class (the character's class quests: chains and single quests; open ones first, by
-- level; completed ones last) ----------------------------------------------------------------

local function renderClass()
	local T, C = QL.Theme, QL.Theme.C
	local page = win.classPage
	local list = page.list
	local info = QL.PlayerClass()
	page.zone:SetText(info.name)
	page.zone:SetTextColor(info.color[1], info.color[2], info.color[3], 1)
	if info.coords and page.icon then
		page.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
		page.icon:SetTexCoord(info.coords[1], info.coords[2], info.coords[3], info.coords[4])
		page.icon:Show()
	elseif page.icon then
		page.icon:Hide()
	end
	if QL.DataStatus() ~= "ok" then
		page.sub:SetText(L("QuestieDB is missing."))
		hideRows(list, 1)
		return
	end
	if not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		hideRows(list, 1)
		QL.WhenIndexed(QL.RenderWindow)
		return
	end
	local ctx = QL.Context()
	local rows = {}
	for _, entry in ipairs(QL.ClassChains(ctx)) do
		rows[#rows + 1] = { entry = entry, progress = QL.ChainProgress(entry, ctx) }
	end
	table.sort(rows, function(a, b)
		local da, db = a.progress.state == "done", b.progress.state == "done"
		if da ~= db then return db end
		local la, lb = a.entry.minLevel or 0, b.entry.minLevel or 0
		if la ~= lb then return la < lb end
		return a.entry.head < b.entry.head
	end)
	local open, now, quests, xpLeft = 0, 0, 0, 0
	for _, row in ipairs(rows) do
		if row.progress.state ~= "done" then open = open + 1 end
		if row.progress.state == "available" or row.progress.state == "active" then now = now + 1 end
		quests = quests + row.entry.size
		xpLeft = xpLeft + QL.ChainXP(row.entry.ids, ctx).remaining
	end
	page.filter:SetPlaceholder(L("Filter class quests"))
	page:ShowSort(true)
	sortRows(rows, QL.DB()[page.sortKey], ctx, chainInfo(ctx))
	local q = pageQuery(page)
	local all = #rows
	rows = filterChainRows(rows, q)
	if q then
		page.sub:SetText(L("%d of %d match"):format(#rows, all))
	elseif #rows == 0 then
		page.sub:SetText(L("No class quests found for your class."))
	else
		local text = L("%d quests · %d open · %d to do now"):format(quests, open, now)
		if xpLeft > 0 then text = text .. "  ·  " .. T.Hex(C.accent) .. "+" .. QL.XPText(xpLeft) .. "|r" end
		page.sub:SetText(text)
	end
	fillChainRows(list, rows, ctx)
end

-- Sidebar: Quests (normal quests: the log, and what this zone offers now; most XP first) ------

local QUEST_ROW_H = 54

local function renderQuests()
	local T, C = QL.Theme, QL.Theme.C
	local page = win.questsPage
	local list = page.list
	local area, _, name = QL.PlayerZone()
	page.zone:SetText(name or L("Unknown zone"))
	if QL.DataStatus() ~= "ok" then
		page.sub:SetText(L("QuestieDB is missing."))
		hideRows(list, 1)
		return
	end
	if not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		hideRows(list, 1)
		QL.WhenIndexed(QL.RenderWindow)
		return
	end
	local ctx = QL.Context()
	-- chain quests live in the Chains tab; by default this list is the standalone ones
	local quests = QL.ZoneQuestList(area, ctx, { noChains = QL.DB().questsHideChains ~= false })
	-- Keep selected chain quests visible for review even when the list normally hides chains.
	if QL.DB().questsHideChains ~= false and QL.RouteSelection then
		local selected = QL.RouteSelection()
		if #selected > 0 then
			local wanted, present = {}, {}
			for _, id in ipairs(selected) do wanted[id] = true end
			for _, item in ipairs(quests) do present[item.id] = true end
			for _, item in ipairs(QL.ZoneQuestList(area, ctx, { noChains = false })) do
				if wanted[item.id] and not present[item.id] then quests[#quests + 1] = item end
			end
		end
	end
	local inLog, total = 0, 0
	for _, q in ipairs(quests) do
		if q.inLog then inLog = inLog + 1 end
		total = total + (q.xp or 0)
	end
	page.filter:SetPlaceholder(L("Filter quests by name"))
	page:ShowSort(true)
	sortRows(quests, QL.DB()[page.sortKey], ctx, function(item)
		return 1, item.id, item.xp, QL.QuestLevel(item.id)
	end)
	local q = pageQuery(page)
	local all = #quests
	if q then
		local kept = {}
		for _, item in ipairs(quests) do if questMatches(item.id, q) then kept[#kept + 1] = item end end
		quests = kept
	end
	if q then
		page.sub:SetText(L("%d of %d match"):format(#quests, all))
	elseif #quests == 0 then
		page.sub:SetText(L("No quests to take here right now."))
	else
		page.sub:SetText(L("%d quests · %d in your log"):format(#quests, inLog) .. "  ·  " .. T.Hex(C.accent) .. QL.XPText(total) .. "|r")
	end
	local selectedOrder = {}
	local suggestionOrder = page.foot.suggestionOrder
	if suggestionOrder and QL.RouteSelection then
		local selection, same = QL.RouteSelection(), true
		if #selection ~= #suggestionOrder then same = false end
		for i, id in ipairs(selection) do if id ~= suggestionOrder[i] then same = false; break end end
		if same then
			for i, id in ipairs(suggestionOrder) do selectedOrder[id] = i end
		else
			page.foot.suggestionOrder = nil
		end
	end
	if next(selectedOrder) then
		local selected, rest = {}, {}
		for _, item in ipairs(quests) do
			local index = selectedOrder[item.id]
			if index then selected[index] = item else rest[#rest + 1] = item end
		end
		local ordered = {}
		for i = 1, #suggestionOrder do if selected[i] then ordered[#ordered + 1] = selected[i] end end
		for _, item in ipairs(rest) do ordered[#ordered + 1] = item end
		quests = ordered
	end
	for i, q in ipairs(quests) do
		local r = listRow(list, i, QUEST_ROW_H)
		r.questId, r.openId = q.id, q.id
		r.arrowOnClick = true
		r.check:Show()
		r.title:SetPoint("TOPLEFT", 40, -11)
		local stop = QL.RouteStop and QL.RouteStop(q.id)
		-- while a route runs only its stops are filled: a tick from before means nothing then
		local picked = not (QL.RouteActive and QL.RouteActive()) and QL.RouteSelected(q.id)
		T.Color(r.check.fill, (stop or picked) and C.accent or C.canvas)
		T.Border(r.check, (stop or picked) and C.accent or C.line)
		local routeInfo = stop and QL.RouteInfo and QL.RouteInfo()
		local order = stop and ((routeInfo and routeInfo.index or 1) + stop - 1) or selectedOrder[q.id]
		r.check.num:SetText(order and tostring(order) or "")
		r.sub:SetPoint("RIGHT", r, "RIGHT", -86, 0)
		r.distId = q.id
		r.dist:SetText(QL.DistanceMarkup and QL.DistanceMarkup(q.id, ctx) or "")
		r.title:SetText(QL.QuestTitle(q.id))
		r.title:SetTextColor(unpack(QL.TitleColor(q.id, ctx) or C.text))
		local s = T.STATUS[q.status] or T.STATUS.available
		local level = QL.QuestLevel(q.id)
		local chain = QL.ChainSummary(q.id, ctx)
		local dungeon = QL.DungeonMarkup(q.id)
		r.sub:SetText((level and (QL.LevelMarkup(q.id, ctx) .. "  ·  ") or "") .. (dungeon and (dungeon .. "  ·  ") or "")
			.. T.Hex(s) .. L(s[4]) .. "|r"
			.. (chain and ("  ·  " .. L("Chain %d/%d"):format(chain.index, chain.total)) or ""))
		if q.xp then
			r.chip:SetText("+" .. QL.XPText(q.xp))
			r.chip:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		else
			r.chip:SetText(L("no XP data"))
			r.chip:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
		end
		if r.bar then r.bar:Hide() end
		selectRow(r, q.id == focusId)
		if QL.ArrowQuest and QL.ArrowQuest() == q.id then
			r.title:SetText(T.Hex(C.accent) .. "» |r" .. QL.QuestTitle(q.id))
		end
	end
	hideRows(list, #quests + 1)
	list:SetContentHeight(#quests * QUEST_ROW_H + 8)

	-- route footer
	local foot = page.foot
	local info = QL.RouteInfo and QL.RouteInfo()
	if info then
		foot.text:SetText(T.Hex(C.accent) .. L("Route %d/%d"):format(info.index, info.total) .. "|r  ·  " .. QL.QuestTitle(info.next))
		local d = QL.DistanceText and QL.DistanceText(info.next, ctx)
		foot.sub:SetText(L("The arrow leads stop by stop; the order is planned again as quests move on.") .. (d and ("  " .. d) or ""))
		foot.go:SetLabel(L("Stop route"))
		foot.go:SetActive(false)
		foot.clear:Hide()
		foot.suggest:Hide()
	else
		foot.suggest:SetLabel(L("Suggest nearby quests"))
		foot.suggest:Show()
		local n = #QL.RouteSelection()
		if n == 0 then
			foot.text:SetText(L("Route"))
			foot.sub:SetText(L("Suggest nearby quests or tick them on the left."))
		else
			foot.text:SetText(L("%d quests ticked"):format(n))
			foot.sub:SetText(L("Ordered by distance, nearest first, from where you stand."))
		end
		foot.go:SetLabel(L("Build route"))
		foot.go:SetActive(n > 0)
		foot.go:SetEnabled(n > 0)
		foot.clear:SetLabel(L("Clear"))
		foot.clear:SetShown(n > 0)
	end
end

local function renderSearch()
	local T, C = QL.Theme, QL.Theme.C
	local page = win.searchPage
	local list = page.list
	local text = (page.input:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
	page.input.hint:SetShown(text == "")
	page.input:SetPlaceholder(QL.CreatureSearchOn() and L("Quest or creature name, or quest id") or L("Quest name or id"))
	if QL.DataStatus() ~= "ok" then
		page.sub:SetText(L("QuestieDB is missing."))
		hideRows(list, 1)
		return
	end
	if not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		hideRows(list, 1)
		QL.WhenIndexed(QL.RenderWindow)
		return
	end
	if text == "" or (#text < 2 and not tonumber(text)) then
		page.sub:SetText(L("Type at least two letters."))
		hideRows(list, 1)
		list:SetContentHeight(0)
		return
	end
	local ids = QL.SearchQuests(text)
	local npcs = tonumber(text) and {} or QL.SearchNpcs(text)
	local items = tonumber(text) and {} or QL.SearchItems(text)
	if #ids == 0 and #npcs == 0 and #items == 0 then
		page.sub:SetText(L("Nothing found."))
	else
		page.sub:SetText(L("%d quests found"):format(#ids) .. (#npcs > 0 and ("  ·  " .. L("%d creatures"):format(#npcs)) or "") .. (#items > 0 and ("  ·  " .. L("%d items"):format(#items)) or ""))
	end
	local ctx = QL.Context()
	local y = 0
	for i, id in ipairs(ids) do
		local r = placeRow(list, i, y, SEARCH_ROW_H)
		y = y + SEARCH_ROW_H
		r.arrowOnClick = true
		r.questId, r.openId = id, id
		r.title:SetText(QL.QuestTitle(id))
		r.title:SetTextColor(unpack(QL.TitleColor(id, ctx) or C.text))
		local st = QL.NodeStatus(id, ctx)
		local s = T.STATUS[st] or T.STATUS.locked
		local level = QL.QuestLevel(id)
		local xp = QL.QuestXPAt(id, ctx.level)
		local dungeon = QL.DungeonMarkup(id, true)
		r.sub:SetText((level and (QL.LevelMarkup(id, ctx) .. "  ·  ") or "") .. (dungeon and (dungeon .. "  ·  ") or "") .. T.Hex(s) .. QL.StatusLabel(id, st, ctx) .. "|r"
			.. (xp and ("  ·  " .. T.Hex(C.accent) .. QL.XPText(xp) .. "|r") or ""))
		r.chip:SetText("")
		if r.bar then r.bar:Hide() end
		selectRow(r, id == focusId)
	end
	-- creatures by name: where they stand, on the map in the middle (the task places view)
	local i = #ids
	if #npcs > 0 then
		local shownView = QL.TaskSourcesShown and QL.TaskSourcesShown()
		i = i + 1
		local h = placeRow(list, i, y, ZONES_HEAD_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText(L("Creatures"):upper())
		h.title:SetTextColor(unpack(C.dim))
		h.sub:Hide(); h.sep:Hide()
		selectRow(h, false)
		T.Color(h.bg, C.sidebar)
		y = y + ZONES_HEAD_H
		-- one row for all of them together (only when there is more than one)
		if #npcs > 1 then
			i = i + 1
			local r = placeRow(list, i, y, SEARCH_ROW_H)
			y = y + SEARCH_ROW_H
			r.onClick = function() QL.ShowTaskSources("name", text, "\"" .. text .. "\"") end
			r.tipFn = function(_, tip)
				tip:AddLine(L("Every creature named like this"), 1, 1, 1)
				tip:AddLine(L("Click: show where they are on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(T.Hex(C.accent) .. L("All on the map") .. "|r")
			r.title:SetTextColor(unpack(C.text))
			local here = 0
			for _, n in ipairs(npcs) do if n.here then here = here + 1 end end
			r.sub:SetText(L("%d kinds"):format(math.min(#npcs, 8)) .. (here > 0 and ("  ·  " .. L("%d in your zone"):format(here)) or ""))
			selectRow(r, shownView ~= nil and shownView.kind == "name" and shownView.id == text)
		end
		for _, n in ipairs(npcs) do
			i = i + 1
			local r = placeRow(list, i, y, SEARCH_ROW_H)
			y = y + SEARCH_ROW_H
			local npc = n
			r.onClick = function() QL.ShowTaskSources("npc", npc.id, npc.name) end
			r.tipFn = function(_, tip)
				tip:AddLine(npc.name, 1, 1, 1)
				for zi, z in ipairs(npc.zones or {}) do
					if zi > 8 then tip:AddLine(L("+%d more"):format(#npc.zones - 8), 0.6, 0.6, 0.6); break end
					local c = (npc.here and zi == 1) and C.accent or C.text
					tip:AddLine((QL.AreaName(z.area) or L("Unknown zone")) .. "  " .. QL.Theme.Hex(C.dim) .. L("%d places"):format(z.count) .. "|r", c[1], c[2], c[3])
				end
				tip:AddLine(L("Click: show where they are on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(npc.name)
			r.title:SetTextColor(unpack(npc.here and C.text or C.muted))
			-- where: the zone (yours first, else the one with most places), "+n zones" for the rest
			local zones = npc.zones or {}
			local where = zones[1] and (QL.AreaName(zones[1].area) or L("Unknown zone")) or nil
			if where then
				where = (npc.here and T.Hex(C.accent) or T.Hex(C.text)) .. where .. "|r"
				if #zones > 1 then where = where .. "  " .. T.Hex(C.dim) .. L("+%d zones"):format(#zones - 1) .. "|r" end
			end
			r.sub:SetText((where and (where .. "  ·  ") or "") .. L("%d places"):format(npc.count))
			r.chip:SetText("#" .. npc.id)
			r.chip:SetTextColor(unpack(C.dim))
			selectRow(r, shownView ~= nil and shownView.kind == "npc" and shownView.id == npc.id)
		end
	end
	-- quest items by name: which quests ask for them, and where they drop (sold one by mistake? find it again)
	if #items > 0 then
		local shownView = QL.TaskSourcesShown and QL.TaskSourcesShown()
		i = i + 1
		local h = placeRow(list, i, y, ZONES_HEAD_H)
		h.isHeader = true
		h.title:SetPoint("TOPLEFT", 18, -12)
		h.title:SetText(L("Quest items"):upper())
		h.title:SetTextColor(unpack(C.dim))
		h.sub:Hide(); h.sep:Hide()
		selectRow(h, false)
		T.Color(h.bg, C.sidebar)
		y = y + ZONES_HEAD_H
		for _, it in ipairs(items) do
			i = i + 1
			local r = placeRow(list, i, y, SEARCH_ROW_H)
			y = y + SEARCH_ROW_H
			local item = it
			r.onClick = function() QL.ShowTaskSources("item", item.id, item.name, item.quests[1]) end
			r.tipFn = function(_, tip)
				tip:AddLine(item.name, 1, 1, 1)
				for qi, q in ipairs(item.quests) do
					if qi > 6 then tip:AddLine(L("+%d more"):format(#item.quests - 6), 0.6, 0.6, 0.6); break end
					local logged = ctx.log and ctx.log[q]
					tip:AddLine(QL.QuestTitle(q) .. "  " .. T.Hex(C.dim) .. (logged and L("In your log") or L("Not taken yet")) .. "|r", 0.85, 0.85, 0.85, true)
				end
				if item.drops == 0 then tip:AddLine(L("No known places for this in the database."), 0.95, 0.8, 0.35, true) end
				tip:AddLine(L("Click: show where it drops on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(item.name)
			r.title:SetTextColor(unpack(C.text))
			local firstQuest = item.quests[1] and QL.QuestTitle(item.quests[1])
			local needed = firstQuest and (L("Needed by: ") .. firstQuest .. (#item.quests > 1 and ("  " .. T.Hex(C.dim) .. L("+%d more"):format(#item.quests - 1) .. "|r") or "")) or L("No open quest needs it")
			r.sub:SetText(needed .. "  ·  " .. (item.drops > 0 and L("%d sources"):format(item.drops) or (T.Hex(T.STATUS.toolow) .. L("no known place") .. "|r")))
			r.chip:SetText("#" .. item.id)
			r.chip:SetTextColor(unpack(C.dim))
			selectRow(r, shownView ~= nil and shownView.kind == "item" and shownView.id == item.id)
		end
	end
	hideRows(list, i + 1)
	list:SetContentHeight(y + 8)
end

-- Main: the tree ----------------------------------------------------------------------------

local function setEmpty(title, sub)
	win.empty:SetShown(title ~= nil)
	win.emptyTitle:SetText(title or "")
	win.emptySub:SetText(sub or "")
end

local function scrollCanvas(x, y)
	local s = win.canvasScroll
	local maxH = math.max(0, (win.canvas:GetWidth() or 0) - (s:GetWidth() or 0))
	local maxV = math.max(0, (win.canvas:GetHeight() or 0) - (s:GetHeight() or 0))
	s:SetHorizontalScroll(math.max(0, math.min(maxH, x)))
	s:SetVerticalScroll(math.max(0, math.min(maxV, y)))
end

local function renderMain(animate)
	local T, C = QL.Theme, QL.Theme.C
	win.info:SetShown(false)
	-- a dungeon's loot (the Loot switch): the picked boss and its gear in the middle
	local onLoot = QL.DB().page == "loot"
	local lootArea = onLoot and type(QL.DB().lootArea) == "number" and QL.DB().lootArea or nil
	if lootArea and QL.IndexReady() then
		setEmpty(nil)
		win.canvasScroll:Hide()
		win.zoneMap:Hide()
		win.shownDungeon, win.shownMapArea = nil, nil
		showLootPanel(win.lootPanel, win.lootPage.lootData, lootArea)
		-- the right-hand pane: what helps you here, the boss's quests, the pinned item
		win.inspector.frame:Hide()
		showLootSide(win.lootSide, win.lootPage.lootData, lootArea, QL.Context())
		return
	end
	if onLoot then
		-- the dungeon list alone: a word in the middle until one is picked
		win.lootPanel:Hide()
		if win.lootSide:IsShown() then win.lootSide:Hide(); win.inspector.frame:Show() end
		win.zoneMap:Hide()
		win.shownDungeon, win.shownMapArea = nil, nil
		win.tree:Clear()
		setEmpty(L("Pick a dungeon"), L("Its bosses and the gear they drop for you show here."))
		win.inspector:Clear(L("Loot"), L("Dungeons with ▲ drop upgrades for you."))
		return
	end
	win.lootPanel:Hide()
	if win.lootSide:IsShown() then win.lootSide:Hide(); win.inspector.frame:Show() end
	if QL.DataStatus() ~= "ok" then
		win.tree:Clear()
		setEmpty(L("QuestieDB is missing"), L("QuestLineage reads its quest data from the QuestieDB addon."))
		return
	end
	if not QL.IndexReady() then
		win.tree:Clear()
		setEmpty(L("Building the chain index..."), L("This takes a few seconds once per session."))
		return
	end
	-- a task's places (a click on a task in the detail panel) over everything else in the middle
	if spotView then
		local ctx = QL.Context()
		setEmpty(nil)
		win.canvasScroll:Hide()
		local zm = win.zoneMap
		zm:ShowSpots(spotView, ctx, win.shownSpots ~= spotView)
		win.shownSpots = spotView
		zm.treeBtn:SetLabel(L("Back"))
		zm.treeBtn:Show()
		-- the detail panel already on this quest keeps its scroll (the click came from it)
		if focusId and win.inspector.shownId ~= focusId then
			local chain = QL.BuildChain(focusId, ctx)
			if chain then win.inspector:Show(focusId, chain) end
		end
		return
	end
	win.shownSpots = nil
	-- a dungeon open on the Dungeons tab: its map in the middle (a quest click shows its tree)
	local dungeonArea = mapMode and QL.DB().page == "dungeons" and type(QL.DB().dungeonsArea) == "number" and QL.DB().dungeonsArea or nil
	if dungeonArea then
		local ctx = QL.Context()
		if not dungeonView or dungeonView.area ~= dungeonArea then dungeonView = { area = dungeonArea } end
		setEmpty(nil)
		win.canvasScroll:Hide()
		local zm = win.zoneMap
		zm:ShowDungeon(dungeonView, win.shownDungeon ~= dungeonArea)
		win.shownDungeon = dungeonArea
		win.shownMapArea = nil
		zm.treeBtn:SetLabel(L("Show chain tree"))
		zm.treeBtn:SetShown(focusId ~= nil)
		local chain = focusId and QL.BuildChain(focusId, ctx)
		if chain then
			win.inspector:Show(focusId, chain)
		else
			win.inspector:Clear(L("Pick a quest on the left"), L("Its details show here; the map stays."))
		end
		return
	end
	win.shownDungeon = nil
	local mapArea = mapMode and QL.DB().page == "zones" and type(QL.DB().zonesArea) == "number" and QL.DB().zonesArea or nil
	win.canvasScroll:SetShown(not mapArea)
	if mapArea then
		local ctx = QL.Context()
		setEmpty(nil)
		local zm = win.zoneMap
		zm:Show(mapArea, ctx, focusId, win.shownMapArea ~= mapArea)
		win.shownMapArea = mapArea
		zm.treeBtn:SetLabel(L("Show chain tree"))
		zm.treeBtn:SetShown(focusId ~= nil)
		local chain = focusId and QL.BuildChain(focusId, ctx)
		if chain then
			win.inspector:Show(focusId, chain)
		else
			win.inspector:Clear(L("Pick a quest on the map"), L("Click a pin to see the quest here."))
		end
		return
	end
	win.zoneMap:Hide()
	win.shownMapArea = nil
	if not focusId then
		win.tree:Clear()
		setEmpty(L("Pick a quest chain"), L("Choose one from this zone on the left, or search for any quest."))
		win.inspector:Clear(L("No quest selected"), L("Its details show here."))
		return
	end
	local ctx = QL.Context()
	local chain = QL.BuildChain(focusId, ctx)
	if not chain then
		win.tree:Clear()
		setEmpty(L("No quest found."), "#" .. tostring(focusId))
		win.inspector:Clear(L("No quest found."), "#" .. tostring(focusId))
		return
	end
	setEmpty(nil)
	win.info:Show()
	-- the chain is named after its first quest (lowest level of the first generation)
	local head = chain.layers[1][1]
	for _, id in ipairs(chain.layers[1]) do
		if (QL.QuestLevel(id) or 0) < (QL.QuestLevel(head) or 0) then head = id end
	end
	win.infoTitle:SetText(QL.QuestTitle(head))
	win.infoLevel:SetText(L("Quest chain"))
	win.infoLevel:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
	local meta = L("%d quests · %d generations"):format(chain.total, #chain.layers) .. "  ·  " .. L("%d/%d done"):format(chain.doneCount, chain.total)
	if chain.truncated then meta = meta .. "  ·  " .. L("Showing the nearest %d quests of a larger web."):format(chain.total) end
	if chain.total < 2 then meta = L("This quest has no chain.") end
	win.infoMeta:SetText(meta)
	-- the chain's XP: what is left to earn at your level, and where it takes you
	local xp = QL.ChainXP(chain.order, ctx)
	local note = xp.unknown > 0 and ("  " .. T.Hex(C.dim) .. L("(%d without XP data)"):format(xp.unknown) .. "|r") or ""
	if xp.remaining > 0 then
		local gain = QL.LevelGain(xp.remaining)
		win.infoXPLabel:SetText(L("Chain completed:"))
		win.infoXP:SetText("+" .. QL.XPText(xp.remaining))
		win.infoXP:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
		win.infoGain:SetText(QL.GainText(gain) .. note)
		win.levelBar:Set(gain)
		win.levelBar:Show()
	elseif xp.done > 0 then
		win.infoXPLabel:SetText(L("Chain done, earned:"))
		win.infoXP:SetText(QL.XPText(xp.done))
		win.infoXP:SetTextColor(T.STATUS.done[1], T.STATUS.done[2], T.STATUS.done[3], 1)
		win.infoGain:SetText(note)
		win.levelBar:Hide()
	else
		win.infoXPLabel:SetText("")
		win.infoXP:SetText("")
		win.infoGain:SetText(xp.unknown > 0 and L("No XP data for this chain.") or "")
		win.levelBar:Hide()
	end

	local viewW, viewH = win.canvasScroll:GetWidth() or 600, win.canvasScroll:GetHeight() or 400
	local fx, fy = win.tree:Draw(chain, focusId, animate, viewW, viewH)
	local M = QL.TREE_METRICS
	scrollCanvas(fx + M.CARD_W / 2 - viewW / 2, fy - viewH / 3)
	win.inspector:Show(focusId, chain)
end

local function legendText()
	local T = QL.Theme
	local function swatch(c, w, h)
		return ("|T%s:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(T.WHITE, h, w, math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
	end
	local parts = {}
	for _, kind in ipairs({ "all", "any", "parent", "breadcrumb" }) do
		local c = T.EDGE[kind]
		parts[#parts + 1] = swatch(c, 16, 2) .. "  " .. L(c[5])
	end
	return table.concat(parts, "       ") .. "       " .. T.Hex(T.C.dim) .. L("Wheel: scroll · Shift+wheel: sideways · drag: pan") .. "|r"
end

-- Each part of the window renders on its own: one failing part is recorded and flagged, the
-- others still draw.
local function safe(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		QL.Debug(name .. ": " .. tostring(err))
		if win and win.errorFlag then
			win.errorFlag:SetText(L("Something went wrong: /ql errors"))
			win.errorFlag:Show()
		end
	end
	return ok
end

-- a region on My adventure (Adventure.lua): its zone on the Zones tab, the suggested quests first
function QL.OpenRecommendedZone(s)
	if not (win and s) then return end
	local zs = win.zonesPage
	zs.recommendContext, zs.recommendedArea, zs.recommendedQuests = QL.Context(), s.area, s.quests
	QL.DB().zonesArea = s.area
	mapMode, focusId = true, nil
	QL.ShowPage('zones')
end

function QL.RenderWindow(animate)
	QL.windowRenders = (QL.windowRenders or 0) + 1 -- the half-second repaint skips when one came since
	if not win or not win:IsShown() then return end
	local page = QL.DB().page or "quests"
	-- the new interface has no zone list of its own: the list of regions is Home's Browse tab
	if page == "zones" and win.homeTab and type(QL.DB().zonesArea) ~= "number" then
		QL.DB().page, QL.DB().homeTab, QL.DB().homeCat = "home", "browse", "all"
		page = "home"
	end
	-- a task's places: over every page of the new interface (Spots.lua)
	if win.spotsView then safe("spots", QL.RenderSpotsPage, spotView) end
	-- the class chains are the Chains page's "My class" switch in the new interface
	if page == "class" and win.chainsView then
		QL.DB().page, QL.DB().chainsScope = "zone", "class"
		page = "zone"
	end
	-- the new interface: a flat rail with Home and Settings; the classic one has three places and small tabs
	if win.homeTab then
		win.homeTab:SetLabel(L("Home"))
		win.homeTab:SetActive(page == "home" or page == "zones")
		win.settingsTab:SetLabel(L("Settings"))
		win.homePage:SetShown(page == "home")
	end
	win.adventureTab:SetLabel(win.homeTab and L("Plan") or L("Adventure"))
	win.adventureTab:SetActive(page == "adventure")
	win.adventurePage:SetShown(page == "adventure")
	local group = QL.PageGroup(page)
	if win.groupQuests then
		win.groupQuests:SetLabel(L("Quests"))
		win.groupQuests:SetActive(group == "quests")
		win.groupDungeons:SetLabel(L("Dungeons"))
		win.groupDungeons:SetActive(group == "dungeons")
	end
	for key, meta in pairs(QL.PAGE_TABS) do
		local chip = win[meta[1]]
		if chip then chip:SetShown((win.homeTab ~= nil and key ~= "zones" and key ~= "class") or (group ~= nil and chip.group == group)) end
	end
	win.questsTab:SetLabel(L("Quests"))
	win.zoneTab:SetLabel(L("Chains"))
	win.classTab:SetLabel(L("Class"))
	win.zonesTab:SetLabel(L("Zones"))
	win.dungeonsTab:SetLabel(L("Dungeons"))
	win.lootTab:SetLabel(L("Loot"))
	win.searchTab:SetLabel(L("Search"))
	win.questsTab:SetActive(page == "quests")
	win.zoneTab:SetActive(page == "zone")
	win.classTab:SetActive(page == "class")
	win.zonesTab:SetActive(page == "zones")
	win.dungeonsTab:SetActive(page == "dungeons")
	win.lootTab:SetActive(page == "loot")
	win.searchTab:SetActive(page == "search")
	win.questsPage:SetShown(page == "quests" and not win.questsView)
	if win.questsView then win.questsView:SetShown(page == "quests") end
	win.zonePage:SetShown(page == "zone" and not win.chainsView)
	win.classPage:SetShown(page == "class" and not win.chainsView)
	if win.chainsView then win.chainsView:SetShown(page == "zone") end
	win.zonesPage:SetShown(page == "zones" and not win.regionView)
	if win.regionView then win.regionView:SetShown(page == "zones") end
	local dungeonOpen = type(QL.DB().dungeonsArea) == "number"
	win.dungeonsPage:SetShown(page == "dungeons" and ((dungeonOpen and not win.dungeonView) or (not dungeonOpen and not win.dungeonsView)))
	if win.dungeonsView then win.dungeonsView:SetShown(page == "dungeons" and not dungeonOpen) end
	if win.dungeonView then win.dungeonView:SetShown(page == "dungeons" and dungeonOpen) end
	local lootOpen = type(QL.DB().lootArea) == "number"
	win.lootPage:SetShown(page == "loot" and not win.lootListView)
	if win.lootListView then win.lootListView:SetShown(page == "loot" and not lootOpen) end
	if win.lootView then win.lootView:SetShown(page == "loot" and lootOpen) end
	win.searchPage:SetShown(page == "search" and not win.searchView)
	if win.searchView then win.searchView:SetShown(page == "search") end
	win.headerSub:SetText(L("Quest chains"))
	if win.brand then win.brand:Refresh() end
	if win.newsBadge then
		win.newsBadge.text:SetText(L("NEW"))
		win.newsBadge:SetShown(QL.WhatsNewUnseen and QL.WhatsNewUnseen() or false)
	end
	local tr = QL.UseTurkish()
	win.langEN:SetActive(not tr)
	win.langTR:SetActive(tr)
	if not QL.HasWoWTR() then win.langTR.label:SetTextColor(0.4, 0.43, 0.49, 1) end
	win.legend:SetText(legendText())
	if page == "home" and win.homeTab then safe("home", QL.RenderHome); return
	elseif page == "adventure" then safe("adventure", QL.RenderAdventure); return
	elseif page == "quests" then
		if win.questsView then safe("quests", QL.RenderQuestsPage); return end
		safe("quest list", renderQuests)
	elseif page == "zone" then
		if win.chainsView then
			win.zoneMap:Hide()
			safe("chains", QL.RenderChainsPage)
			return
		end
		safe("zone list", renderZone)
	elseif page == "class" then safe("class list", renderClass)
	elseif page == "zones" then
		if win.regionView then
			-- the new interface: one region's page (the old zone list is Home's Browse tab)
			win.zoneMap:Hide()
			win.shownMapArea = nil
			safe("region", QL.RenderRegionPage)
			local area = QL.DB().zonesArea
			if win.worldArea ~= area then
				win.worldArea = area
				if QL.ClearWorldPinZone then QL.ClearWorldPinZone() end
				if QL.RefreshWorldPins then pcall(QL.RefreshWorldPins) end
			end
			return
		end
		safe("zones", renderZones)
	elseif page == "dungeons" then
		if win.dungeonsView and type(QL.DB().dungeonsArea) ~= "number" then
			-- the new interface's list of dungeons
			win.zoneMap:Hide()
			safe("dungeons list", QL.RenderDungeonsPage)
			return
		end
		if win.dungeonView and type(QL.DB().dungeonsArea) == "number" then
			-- the new interface's page of one dungeon
			win.zoneMap:Hide()
			win.shownDungeon = nil
			safe("dungeon", QL.RenderDungeonPage)
			return
		end
		safe("dungeons", renderDungeons)
	elseif page == "loot" then
		if win.lootListView then
			-- the new interface: the list of dungeons with loot, or one dungeon's loot
			win.zoneMap:Hide()
			win.lootPanel:Hide()
			if win.lootSide:IsShown() then win.lootSide:Hide(); win.inspector.frame:Show() end
			if type(QL.DB().lootArea) == "number" then safe("loot", QL.RenderLootPage) else safe("loot list", QL.RenderLootListPage) end
			return
		end
		safe("loot", renderLootPage)
	else
		if win.searchView then safe("search", QL.RenderSearchPage); return end
		safe("search", renderSearch)
	end
	if animate == nil then animate = win.shownFocus ~= focusId end
	win.shownFocus = focusId
	safe("tree", renderMain, animate)
end

function QL.ShowPage(page)
	QL.DB().page = page
	local group = QL.PageGroup(page)
	if group then
		if type(QL.DB().groupPage) ~= "table" then QL.DB().groupPage = {} end
		QL.DB().groupPage[group] = page
	end
	QL.RenderWindow(false)
	if page == "search" and win then win.searchPage.input:SetFocus() end
end

-- Building ------------------------------------------------------------------------------------

local function savePoint(f)
	local point, _, relPoint, x, y = f:GetPoint(1)
	QL.DB().point = { point, relPoint, x, y }
end

-- Resizing: the window's edges and corners are grips (StartSizing); the size is kept (windowSize)
-- and a double-click on the bottom right corner puts the default size back. The layout is
-- anchored (the list, the middle and the detail panel stretch), the lists and the tree draw again
-- for the new size once the dragging pauses.
local MIN_W, MIN_H = 1120, 600

local function sizeBounds()
	local sw = UIParent and UIParent:GetWidth() or W
	local sh = UIParent and UIParent:GetHeight() or H
	return MIN_W, MIN_H, math.max(MIN_W, sw or W), math.max(MIN_H, sh or H)
end

local function clampSize(w, h)
	local minW, minH, maxW, maxH = sizeBounds()
	return math.max(minW, math.min(maxW, w)), math.max(minH, math.min(maxH, h))
end

local function saveSize(f)
	local w, h = f:GetWidth(), f:GetHeight()
	if type(w) == "number" and type(h) == "number" then
		QL.DB().windowSize = { math.floor(w + 0.5), math.floor(h + 0.5) }
	end
	savePoint(f)
end

local function addResizeGrips(f)
	local T, C = QL.Theme, QL.Theme.C
	local minW, minH, maxW, maxH = sizeBounds()
	f:SetResizable(true)
	if f.SetResizeBounds then
		f:SetResizeBounds(minW, minH, maxW, maxH)
	else
		if f.SetMinResize then f:SetMinResize(minW, minH) end
		if f.SetMaxResize then f:SetMaxResize(maxW, maxH) end
	end
	local EDGE, CORNER = 6, 18
	local level = (f:GetFrameLevel() or 1) + 60
	f.grips = {}
	local function grip(point)
		local b = CreateFrame("Button", nil, f)
		b:SetFrameLevel(level)
		b.point = point
		b.glow = b:CreateTexture(nil, "OVERLAY")
		b.glow:SetTexture(T.WHITE)
		b.glow:SetAllPoints()
		b.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0)
		b:SetScript("OnEnter", function(self) self.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.45) end)
		b:SetScript("OnLeave", function(self)
			if not self.sizing then self.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0) end
		end)
		b:SetScript("OnMouseDown", function(self, button)
			if button and button ~= "LeftButton" then return end
			self.sizing = true
			f:StartSizing(self.point)
		end)
		b:SetScript("OnMouseUp", function(self)
			if not self.sizing then return end
			self.sizing = false
			f:StopMovingOrSizing()
			self.glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0)
			saveSize(f)
			QL.RenderWindow(false)
		end)
		f.grips[point] = b
		return b
	end
	local left, right, top, bottom = grip("LEFT"), grip("RIGHT"), grip("TOP"), grip("BOTTOM")
	left:SetPoint("TOPLEFT", 0, -CORNER); left:SetPoint("BOTTOMLEFT", 0, CORNER); left:SetWidth(EDGE)
	right:SetPoint("TOPRIGHT", 0, -CORNER); right:SetPoint("BOTTOMRIGHT", 0, CORNER); right:SetWidth(EDGE)
	top:SetPoint("TOPLEFT", CORNER, 0); top:SetPoint("TOPRIGHT", -CORNER, 0); top:SetHeight(EDGE)
	bottom:SetPoint("BOTTOMLEFT", CORNER, 0); bottom:SetPoint("BOTTOMRIGHT", -CORNER, 0); bottom:SetHeight(EDGE)
	local tl, tr, bl, br = grip("TOPLEFT"), grip("TOPRIGHT"), grip("BOTTOMLEFT"), grip("BOTTOMRIGHT")
	for _, c in ipairs({ tl, tr, bl, br }) do c:SetSize(CORNER, CORNER) end
	tl:SetPoint("TOPLEFT"); tr:SetPoint("TOPRIGHT"); bl:SetPoint("BOTTOMLEFT"); br:SetPoint("BOTTOMRIGHT")
	-- the bottom right corner shows a grabber (three small dots) and takes a double-click for the default size
	br.glow:SetAllPoints()
	br.dots = {}
	for i = 1, 3 do
		local d = br:CreateTexture(nil, "ARTWORK")
		d:SetTexture(T.WHITE)
		d:SetSize(2, 2)
		d:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.9)
		d:SetPoint("BOTTOMRIGHT", -4 - (3 - i) * 4, 4 + (i - 1) * 4)
		br.dots[i] = d
	end
	br:SetScript("OnDoubleClick", function()
		f:SetSize(W, H)
		QL.DB().windowSize = nil
		savePoint(f)
		QL.RenderWindow(false)
	end)
	local enter = br:GetScript("OnEnter")
	br:SetScript("OnEnter", function(self)
		enter(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_TOPLEFT")
		tip:AddLine(L("Drag the edges to resize"), 1, 1, 1)
		tip:AddLine(L("Double-click here: default size"), 0.6, 0.6, 0.6)
		tip:Show()
	end)
	local leave = br:GetScript("OnLeave")
	br:SetScript("OnLeave", function(self) leave(self); QL.Tip():Hide() end)
	-- draw again for the new size, once the dragging pauses
	local waiting
	f:SetScript("OnSizeChanged", function(self)
		if waiting or not self:IsShown() then return end
		if C_Timer and C_Timer.After then
			waiting = true
			C_Timer.After(0.12, function()
				waiting = false
				if win and win:IsShown() then QL.RenderWindow(false) end
			end)
		end
	end)
end

local function createWindow()
	local T, C = QL.Theme, QL.Theme.C
	-- The new interface (setting newUI, read when the window is made): a flat rail with a Home page, a thin
	-- top bar and no strip of small tabs. The metrics are this file's upvalues, set again for either shell.
	local newShell = QL.DB().newUI == true
	HEADER_H, RAIL_W, STRIP_H = newShell and 40 or 52, newShell and 104 or 64, newShell and 0 or 50
	MIN_H = newShell and 640 or 600
	if newShell and not QL.DB().homeStart then QL.DB().page, QL.DB().homeStart = "home", true end
	if not newShell and QL.DB().page == "home" then QL.DB().page = "quests" end -- the new interface was switched off
	local f = CreateFrame("Frame", "QuestLineageFrame", UIParent)
	if QL.Theme.RewriteOnFirstShow then QL.Theme.RewriteOnFirstShow(f) end
	win = f
	local saved = QL.DB().windowSize
	if type(saved) == "table" and tonumber(saved[1]) and tonumber(saved[2]) then
		f:SetSize(clampSize(tonumber(saved[1]), tonumber(saved[2])))
	else
		f:SetSize(W, H)
	end
	local p = QL.DB().point
	if type(p) == "table" and p[1] then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("CENTER") end
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f.fill = T.Fill(f, C.bg)
	T.Border(f, C.line)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageFrame") end
	addResizeGrips(f)

	-- header
	local header = CreateFrame("Frame", nil, f)
	header:SetPoint("TOPLEFT", newShell and RAIL_W or 0, 0); header:SetPoint("TOPRIGHT")
	header:SetHeight(HEADER_H)
	T.Fill(header, C.header)
	local glowLine = header:CreateTexture(nil, "ARTWORK")
	glowLine:SetTexture(T.WHITE)
	glowLine:SetPoint("BOTTOMLEFT"); glowLine:SetPoint("BOTTOMRIGHT")
	glowLine:SetHeight(2)
	T.Gradient(glowLine, "HORIZONTAL", C.accent, C.accent2)
	-- registered before any button is made, so the buttons inside know they are in the game's frame
	T.SkinPanel(f, "overlay", { glowLine })
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	header:SetScript("OnDragStart", function() f:StartMoving() end)
	header:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePoint(f) end)
	local mark = header:CreateTexture(nil, "ARTWORK")
	mark:SetTexture(T.WHITE)
	mark:SetSize(12, 12)
	mark:SetPoint("LEFT", 20, 0)
	T.Gradient(mark, "VERTICAL", C.accent2, C.accent)
	local logo = T.Text(header, 17, C.text, nil, true)
	logo:SetPoint("LEFT", mark, "RIGHT", 10, 0)
	logo:SetText("QuestLineage")
	f.headerSub = T.Text(header, 12, C.dim)
	f.headerSub:SetPoint("LEFT", logo, "RIGHT", 12, -1)
	if QL.Brand and not newShell then
		f.brand = QL.Brand.Badge(header)
		f.brand:SetPoint("LEFT", f.headerSub, "RIGHT", 14, 0)
		f.brand:SetFrameLevel(header:GetFrameLevel() + 5)
	end
	-- "NEW": the What's new pages of this version not seen yet (WhatsNew.lua); a click opens them
	f.newsBadge = CreateFrame("Button", nil, header)
	f.newsBadge:SetSize(46, 18)
	if newShell then f.newsBadge:SetPoint("LEFT", header, "LEFT", 16, 0) else f.newsBadge:SetPoint("LEFT", f.brand or f.headerSub, "RIGHT", 12, 0) end
	f.newsBadge:SetFrameLevel(header:GetFrameLevel() + 6)
	f.newsBadge.bg = T.Fill(f.newsBadge, C.accent2)
	f.newsBadge.text = T.Text(f.newsBadge, 10, { 1, 1, 1, 1 }, nil, true)
	f.newsBadge.text:SetPoint("CENTER")
	f.newsBadge.text:SetJustifyH("CENTER")
	f.newsBadge:SetScript("OnClick", function() if QL.ShowWhatsNew then QL.ShowWhatsNew(1) end end)
	f.newsBadge:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("What's new"), 1, 1, 1)
		tip:AddLine(L("What changed in this version. Click to read it."), 0.75, 0.75, 0.75, true)
		tip:Show()
	end)
	f.newsBadge:SetScript("OnLeave", function() QL.Tip():Hide() end)
	f.newsBadge:Hide()
	local close = T.CloseButton(f)
	close:SetPoint("TOPRIGHT", -10, -10)
	close:SetFrameLevel(header:GetFrameLevel() + 5)
	-- The Blizzard theme (Theme.lua T.Skinned): the game's frame edge over the window (T.SkinPanel
	-- "overlay": nothing inside moves), the name in the game's gold title plaque across the top edge
	-- (in place of the logo and its mark), the game's own close button. Buttons inside turn into the
	-- game's red buttons by themselves.
	f.bzPlaqueHost = CreateFrame("Frame", nil, f)
	f.bzPlaqueHost:SetAllPoints()
	f.bzPlaqueHost:SetFrameLevel((f:GetFrameLevel() or 1) + 62)
	if f.bzPlaqueHost.EnableMouse then f.bzPlaqueHost:EnableMouse(false) end
	f.bzPlaque = T.Plaque(f.bzPlaqueHost)
	f.bzPlaque:Place("TOP", f, "TOP", 0, 12)
	f.bzTitle = T.Text(f.bzPlaqueHost, 13, T.SKIN_GOLD, "OVERLAY", true)
	f.bzTitle:SetText("QuestLineage")
	f.bzTitle:Hide()
	local okClose, gameClose = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
	if okClose and gameClose then
		gameClose:SetPoint("TOPRIGHT", -2, -2)
		-- above the resize grips (addResizeGrips: 60 levels up, the top-right corner and the edges),
		-- which otherwise took the clicks on part of the X
		gameClose:SetFrameLevel((f:GetFrameLevel() or 1) + 66)
		gameClose:SetScript("OnClick", function() f:Hide() end)
		gameClose:Hide()
		f.bzClose = gameClose
	end
	f.close = close
	f.logo, f.logoMark = logo, mark
	local function windowSkin()
		local on = T.Skinned()
		f.bzPlaque:SetShown(on)
		f.bzTitle:SetShown(on)
		if on then f.bzPlaque:Set(f.bzTitle, 110, 220) end
		logo:SetShown(not on and not newShell)
		mark:SetShown(not on and not newShell)
		f.headerSub:SetShown(not newShell)
		-- the line under the logo starts where the logo stood
		f.headerSub:ClearAllPoints()
		if on then f.headerSub:SetPoint("LEFT", header, "LEFT", 20, -1) else f.headerSub:SetPoint("LEFT", logo, "RIGHT", 12, -1) end
		close:SetShown(not (on and f.bzClose))
		if f.bzClose then f.bzClose:SetShown(on) end
	end
	f.windowSkin = windowSkin
	windowSkin()
	QL.On("THEME_CHANGED", function() pcall(windowSkin) end)
	-- language switch: EN | TR (TR needs WoWTR; dimmed without it)
	local function langButton(code, label)
		local b = (newShell and T.ModernButton or T.Button)(header, 36, 24)
		b:SetLabel(label)
		b:SetFrameLevel(header:GetFrameLevel() + 5)
		b:SetScript("OnClick", function()
			if code == "tr" and not QL.HasWoWTR() then
				QL.Print(L("Turkish needs WoWTR; showing English until it is loaded."), "warn")
				return
			end
			QL.Set("lang", code)
			QL.RenderWindow(false)
		end)
		local enter = b:GetScript("OnEnter")
		b:SetScript("OnEnter", function(self)
			if enter then enter(self) end
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_BOTTOM")
			tip:AddLine(code == "tr" and "Türkçe" or "English", 1, 1, 1)
			if code == "tr" and not QL.HasWoWTR() then tip:AddLine(L("Turkish needs WoWTR"), 0.97, 0.44, 0.44) end
			tip:Show()
		end)
		local leave = b:GetScript("OnLeave")
		b:SetScript("OnLeave", function(self)
			if leave then leave(self) end
			QL.Tip():Hide()
		end)
		return b
	end
	f.langTR = langButton("tr", "TR")
	f.langTR:SetPoint("RIGHT", close, "LEFT", -10, 0)
	f.langEN = langButton("en", "EN")
	f.langEN:SetPoint("RIGHT", f.langTR, "LEFT", -4, 0)
	f.errorFlag = T.Text(header, 11, C.danger)
	f.errorFlag:SetPoint("RIGHT", f.langEN, "LEFT", -12, 0)
	f.errorFlag:SetJustifyH("RIGHT")
	f.errorFlag:Hide()

	-- navigation rail: one icon button per list
	local rail = CreateFrame("Frame", nil, f)
	rail:SetPoint("TOPLEFT", 0, newShell and 0 or -HEADER_H)
	rail:SetPoint("BOTTOMLEFT")
	rail:SetWidth(RAIL_W)
	f.rail = rail -- (the tour points at it)
	T.Fill(rail, C.header)
	T.Line(rail, C.line, "RIGHT")
	local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
	local y = -8
	-- three places: My adventure (the plan), Quests (the lists: quests, chains, class, zones, search, as a
	-- strip of small tabs over the list) and Dungeons (the dungeons and their loot). The page ids stay
	-- (setting `page`); a rail button opens the page of its group you used last.
	for _, item in ipairs(newShell and {} or {
		{ "adventureTab", "nav_zones", "adventure" },
		{ "groupQuests", "nav_quests", "quests" },
		{ "groupDungeons", "nav_dungeons", "dungeons" },
	}) do
		local b = T.RailButton(rail, MEDIA .. item[2], RAIL_W - 1, 62)
		b:SetPoint("TOPLEFT", 0, y)
		local key = item[3]
		b:SetScript("OnClick", function()
			local group = QL.PageGroup(key)
			QL.ShowPage(group and QL.GroupPage(group) or key)
		end)
		-- a "NEW" dot on a feature new in this version (WhatsNew.lua)
		if key == "dungeons" and QL.NewDot then QL.NewDot(b, "dungeonsRail", b, "TOPRIGHT", -12, -12) end
		f[item[1]] = b
		y = y - 64
	end

	-- The new rail: the name at the top (and a place to drag the window by), one flat button per page,
	-- Settings and the author's mark at the bottom. Fields keep the old tabs' names (RenderWindow, the tour).
	if newShell then
		local top = CreateFrame("Frame", nil, rail)
		top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
		top:SetHeight(54)
		top:EnableMouse(true)
		top:RegisterForDrag("LeftButton")
		top:SetScript("OnDragStart", function() f:StartMoving() end)
		top:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePoint(f) end)
		local name = T.Text(top, 12, C.text, nil, true)
		name:SetPoint("TOPLEFT", 14, -14)
		name:SetText("QuestLineage")
		f.railVersion = T.Text(top, 10, C.dim)
		f.railVersion:SetPoint("TOPLEFT", 14, -32)
		f.railVersion:SetText(QL.version or "")
		local ry = -56
		for _, item in ipairs({
			{ "homeTab", "nav_home", "home" },
			{ "adventureTab", "nav_plan", "adventure" },
			{ "questsTab", "nav_quests", "quests" },
			{ "zoneTab", "nav_chains", "zone" },
			{ "zonesTab", "nav_zones", "zones" },
			{ "classTab", "nav_class", "class" },
			{ "dungeonsTab", "nav_dungeons", "dungeons" },
			{ "lootTab", "svc_armor", "loot" },
			{ "searchTab", "nav_search", "search" },
		}) do
			local b = T.RailButton(rail, MEDIA .. item[2], RAIL_W - 1, 52)
			b:SetPoint("TOPLEFT", 0, ry)
			local key = item[3]
			b:SetScript("OnClick", function()
				-- the Zones / Dungeons / Loot button on its own page goes back to its list
				if key == "zones" and QL.DB().page == "zones" then QL.DB().zonesArea = nil end
				if key == "dungeons" and QL.DB().page == "dungeons" then QL.DB().dungeonsArea = nil end
				if key == "loot" and QL.DB().page == "loot" then QL.DB().lootArea = nil end
				QL.ShowPage(key)
			end)
			if key == "dungeons" and QL.NewDot then QL.NewDot(b, "dungeonsRail", b, "TOPRIGHT", -12, -8) end
			if key == "loot" and QL.NewDot then QL.NewDot(b, "lootRail", b, "TOPRIGHT", -12, -8) end
			f[item[1]] = b
			-- Zones is Home's Browse tab now: the button stays out of the rail (the page remains as one region's detail)
			if key == "zones" or key == "class" then b:Hide() else ry = ry - 52 end
		end
		f.settingsTab = T.RailButton(rail, MEDIA .. "gear", RAIL_W - 1, 52)
		f.settingsTab:SetPoint("BOTTOMLEFT", 0, 34)
		f.settingsTab:SetScript("OnClick", function() if QL.OpenOptions then QL.OpenOptions() end end)
		if QL.Brand then
			f.brand = QL.Brand.Badge(rail)
			f.brand:SetPoint("BOTTOMLEFT", 10, 10)
		end
	end

	-- the list panel
	local side = CreateFrame("Frame", nil, f)
	side:SetPoint("TOPLEFT", RAIL_W, -HEADER_H)
	side:SetPoint("BOTTOMLEFT", RAIL_W, 0)
	side:SetWidth(SIDEBAR_W)
	f.side = side -- (the tour points at it)
	T.Fill(side, C.sidebar)
	T.Line(side, C.line, "RIGHT")

	-- the small tabs over the list: the pages of the picked place (shown by RenderWindow)
	for _, group in ipairs(newShell and {} or { "quests", "dungeons" }) do
		local pages = QL.PAGE_GROUPS[group]
		for n, key in ipairs(pages) do
			local meta = QL.PAGE_TABS[key]
			local w = SIDEBAR_W / #pages
			local b = T.RailButton(side, MEDIA .. meta[2], w, STRIP_H)
			b:SetPoint("TOPLEFT", w * (n - 1), -2)
			b.icon:ClearAllPoints(); b.icon:SetPoint("TOP", 0, -6); b.icon:SetSize(18, 18)
			b.label:ClearAllPoints(); b.label:SetPoint("BOTTOM", 0, 6)
			b.bar:ClearAllPoints()
			b.bar:SetPoint("BOTTOMLEFT", 8, 0); b.bar:SetPoint("BOTTOMRIGHT", -8, 0)
			b.bar:SetHeight(3)
			b.group = group
			b:SetScript("OnClick", function()
				-- the Zones / Dungeons / Loot chip on its own page goes back to the list
				if key == "zones" and QL.DB().page == "zones" then QL.DB().zonesArea = nil end
				if key == "dungeons" and QL.DB().page == "dungeons" then QL.DB().dungeonsArea = nil end
				if key == "loot" and QL.DB().page == "loot" then QL.DB().lootArea = nil end
				QL.ShowPage(key)
			end)
			if key == "loot" and QL.NewDot then QL.NewDot(b, "lootRail", b, "TOPRIGHT", -12, -6) end
			f[meta[1]] = b
		end
	end

	local function page()
		local pg = CreateFrame("Frame", nil, side)
		pg:SetPoint("TOPLEFT", 0, -10 - STRIP_H)
		pg:SetPoint("BOTTOMRIGHT", -1, 0)
		return pg
	end

	-- a zone page: zone name, a summary line, a scrolling list
	-- sort buttons beside the filter box: XP · Lv · Near (a click on the lit one: the page's own order)
	local SORTS = { { "xp", "XP", 34 }, { "level", "Lv", 34 }, { "distance", "Near", 46 } }
	local SORT_TIPS = {
		xp = "Most XP first",
		level = "Lowest level first",
		distance = "Nearest first",
	}
	local function addSort(zp, key)
		zp.sortKey = key
		zp.sorts = {}
		local x = -16
		for i = #SORTS, 1, -1 do
			local mode, label, w = SORTS[i][1], SORTS[i][2], SORTS[i][3]
			local b = T.Button(zp, w, 28)
			b:SetPoint("TOPRIGHT", x, -66)
			x = x - w - 2
			b.mode = mode
			b.label:SetText(L(label))
			b:SetScript("OnClick", function()
				local cur = QL.DB()[key]
				QL.Set(key, cur ~= mode and mode or nil)
				QL.RenderWindow(false)
			end)
			local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
			b:SetScript("OnEnter", function(self)
				if enter then enter(self) end
				local tip = QL.Tip()
				tip:SetOwner(self, "ANCHOR_BOTTOM")
				tip:AddLine(L("Sort: ") .. L(SORT_TIPS[mode]), 1, 1, 1)
				tip:AddLine(QL.DB()[key] == mode and L("Click again for the list's own order.") or L("Open quests stay above later and finished ones."), 0.7, 0.7, 0.7, true)
				tip:Show()
			end)
			b:SetScript("OnLeave", function(self)
				if leave then leave(self) end
				QL.Tip():Hide()
			end)
			zp.sorts[mode] = b
		end
		zp.sortW = 16 - x - 6 -- room the buttons take, with a gap before the filter box
	end

	local function zonePage(sortKey)
		local zp = page()
		zp.zone = T.Text(zp, 18, C.text, nil, true)
		zp.zone:SetPoint("TOPLEFT", 18, -8)
		zp.zone:SetPoint("RIGHT", zp, "RIGHT", -16, 0)
		zp.sub = T.Text(zp, 12, C.muted)
		zp.sub:SetPoint("TOPLEFT", zp.zone, "BOTTOMLEFT", 0, -6)
		zp.sub:SetPoint("RIGHT", zp, "RIGHT", -16, 0)
		-- the filter box: narrows the list as you type
		zp.filter = T.Input(zp, SIDEBAR_W - 32, 28)
		zp.filter:SetPoint("TOPLEFT", 16, -66)
		local waiting
		zp.filter:SetScript("OnTextChanged", function(self, user)
			self.hint:SetShown((self:GetText() or "") == "")
			if not user or waiting then return end
			waiting = true
			local run = function() waiting = nil; if win:IsShown() then QL.RenderWindow(false) end end
			if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
		end)
		zp.filter:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
		-- sorting: buttons beside the filter box, which narrows to make room while they show
		function zp:ShowSort(on)
			if not self.sorts then return end
			local mode = QL.DB()[self.sortKey]
			for m, b in pairs(self.sorts) do
				b:SetShown(on)
				b:SetActive(on and mode == m)
			end
			self.filter:SetWidth(on and (SIDEBAR_W - 32 - self.sortW) or (SIDEBAR_W - 32))
		end
		if sortKey then addSort(zp, sortKey) end
		zp.list = T.Scroll(zp)
		zp.list:SetPoint("TOPLEFT", 0, -102)
		zp.list:SetPoint("BOTTOMRIGHT", 0, 8)
		zp.list.rows = {}
		local sep = zp:CreateTexture(nil, "BORDER")
		sep:SetTexture(T.WHITE)
		sep:SetPoint("TOPLEFT", 16, -58); sep:SetPoint("TOPRIGHT", -16, -58)
		sep:SetHeight(1)
		T.Color(sep, C.lineSoft)
		return zp
	end
	f.questsPage = zonePage("sortQuests")
	do
		local qp = f.questsPage
		qp.list:SetPoint("BOTTOMRIGHT", 0, 132)
		local foot = CreateFrame("Frame", nil, qp)
		foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
		foot:SetHeight(128)
		T.Fill(foot, C.header)
		T.Line(foot, C.line, "TOP")
		foot.text = T.Text(foot, 12, C.text, nil, true)
		foot.text:SetPoint("TOPLEFT", 16, -12)
		foot.text:SetPoint("RIGHT", foot, "RIGHT", -16, 0)
		foot.sub = T.Text(foot, 11, C.muted)
		foot.sub:SetPoint("TOPLEFT", foot.text, "BOTTOMLEFT", 0, -4)
		foot.sub:SetPoint("RIGHT", foot, "RIGHT", -16, 0)
		foot.go = T.Button(foot, 150, 28)
		foot.go:SetPoint("BOTTOMLEFT", 16, 12)
		foot.clear = T.Button(foot, 100, 28)
		foot.clear:SetPoint("LEFT", foot.go, "RIGHT", 8, 0)
		foot.suggest = T.Button(foot, 258, 26)
		foot.suggest:SetPoint("BOTTOMLEFT", 16, 48)
		foot.suggest:SetScript("OnClick", function()
			-- the same planner as My adventure (Plan.lua): logged and unaccepted quests, in stage order
			local ctx = QL.Context()
			local plan = QL.BuildGuidePlan(ctx, { available = true })
			local steps = QL.GuidePlanSteps(plan)
			local ids, seen = {}, {}
			for _, st in ipairs(steps) do if not seen[st.id] then seen[st.id] = true; ids[#ids + 1] = st.id end end
			if #ids == 0 then
				QL.Print(L("No nearby quests with known locations."), "info")
				return
			end
			-- dungeon quests in it: asked first
			QL.AskDungeonQuests(ids, function(kept, skip)
				if #kept == 0 then return end
				if qp.filter:GetText() ~= "" then qp.filter:SetText("") end
				QL.ClearRouteSelection()
				for _, id in ipairs(kept) do QL.RouteSelect(id, true) end
				foot.suggestionOrder, foot.suggestionSteps = kept, QL.StepsWithout(steps, skip)
				QL.RenderWindow(false)
			end)
		end)
		foot.go:SetScript("OnClick", function()
			-- the suggestion still ticked as it was: follow its steps; otherwise nearest first
			local steps = foot.suggestionOrder and foot.suggestionSteps
			if steps then
				local sel = QL.RouteSelection()
				if #sel ~= #foot.suggestionOrder then steps = nil end
				for i, id in ipairs(sel) do if steps and foot.suggestionOrder[i] ~= id then steps = nil end end
			end
			foot.suggestionOrder, foot.suggestionSteps = nil, nil
			if QL.RouteActive() then QL.StopRoute() else QL.StartRoute(nil, false, nil, steps) end
			QL.RenderWindow(false)
		end)
		foot.clear:SetScript("OnClick", function() QL.ClearRouteSelection() end)
		qp.foot = foot
	end
	f.zonePage = zonePage("sortChains")
	-- the class page: the class's emblem beside its name
	local cp = zonePage("sortClass")
	cp.icon = cp:CreateTexture(nil, "ARTWORK")
	cp.icon:SetSize(30, 30)
	cp.icon:SetPoint("TOPLEFT", 16, -6)
	cp.zone:ClearAllPoints()
	cp.zone:SetPoint("TOPLEFT", 54, -8)
	cp.zone:SetPoint("RIGHT", cp, "RIGHT", -16, 0)
	cp.sub:ClearAllPoints()
	cp.sub:SetPoint("TOPLEFT", 18, -40)
	cp.sub:SetPoint("RIGHT", cp, "RIGHT", -16, 0)
	f.classPage = cp

	-- the zones page: the zone list, or one zone's quests with a way back
	local zs = zonePage("sortZoneQuests")
	zs.back = T.Button(zs, 84, 22)
	zs.back:SetPoint("TOPRIGHT", -16, -6)
	zs.back:SetScript("OnClick", function()
		QL.DB().zonesArea = nil
		if zs.filter:GetText() ~= "" then zs.filter:SetText("") end
		QL.RenderWindow(false)
	end)
	zs.back:Hide()
	-- back to the zone's map after a quest's tree was opened
	zs.mapBtn = T.Button(zs, 58, 22)
	zs.mapBtn:SetPoint("RIGHT", zs.back, "LEFT", -6, 0)
	zs.mapBtn:SetScript("OnClick", function()
		mapMode = true
		QL.RenderWindow(false)
	end)
	zs.mapBtn:Hide()
	zs.zone:SetPoint("RIGHT", zs, "RIGHT", -170, 0)
	f.zonesPage = zs

	-- the dungeons page: the dungeon list, or one dungeon's quests with a way back and a footer
	local dp = zonePage("sortDungeonQuests")
	dp.back = T.Button(dp, 96, 22)
	dp.back:SetPoint("TOPRIGHT", -16, -6)
	dp.back:SetScript("OnClick", function()
		QL.DB().dungeonsArea = nil
		if dp.filter:GetText() ~= "" then dp.filter:SetText("") end
		QL.RenderWindow(false)
	end)
	dp.back:Hide()
	-- back to the dungeon's map after a quest's tree was opened
	dp.mapBtn = T.Button(dp, 58, 22)
	dp.mapBtn:SetPoint("RIGHT", dp.back, "LEFT", -6, 0)
	dp.mapBtn:SetScript("OnClick", function()
		mapMode = true
		QL.RenderWindow(false)
	end)
	dp.mapBtn:Hide()
	dp.zone:SetPoint("RIGHT", dp, "RIGHT", -180, 0)
	-- scope switches over a dungeon's quests: all / inside / outside / its plan (setting dungeonScope)
	dp.scopes = CreateFrame("Frame", nil, dp)
	dp.scopes:SetPoint("TOPLEFT", 16, -100)
	dp.scopes:SetPoint("TOPRIGHT", -16, -100)
	dp.scopes:SetHeight(26)
	dp.scopeButtons = {}
	do
		local x = 0
		for _, e in ipairs({ { "all", "All", 52 }, { "inside", "Inside", 62 }, { "outside", "Outside", 70 }, { "plan", "Plan", 62 } }) do
			local b = T.Button(dp.scopes, e[3], 24)
			b:SetPoint("TOPLEFT", x, 0)
			x = x + e[3] + 4
			b.text, b.scope = e[2], e[1]
			b:SetScript("OnClick", function(self)
				QL.Set("dungeonScope", self.scope)
				QL.RenderWindow(false)
			end)
			local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
			local tips = {
				all = "Every quest of the dungeon and the ones around it.",
				inside = "Quests done inside the dungeon (their pick-up or turn-in may be outside).",
				outside = "Quests done outside: prerequisites, quests that lead to it, and what it opens.",
				plan = "A plan for the dungeon: what to do before you go in, inside, and the turn-ins after.",
				loot = "What the dungeon's bosses drop, upgrades for you marked. From the database and what you looted inside yourself; no drop rates.",
			}
			b:SetScript("OnEnter", function(self)
				if enter then enter(self) end
				local tip = QL.Tip()
				tip:SetOwner(self, "ANCHOR_BOTTOM")
				tip:AddLine(L(self.text), 1, 1, 1)
				tip:AddLine(L(tips[self.scope]), 0.7, 0.7, 0.7, true)
				tip:Show()
			end)
			b:SetScript("OnLeave", function(self)
				if leave then leave(self) end
				QL.Tip():Hide()
			end)
			dp.scopeButtons[e[1]] = b
		end
	end
	dp.scopes:Hide()
	-- faction switches: your quests / Horde / Alliance / all (setting dungeonFaction)
	dp.factions = CreateFrame("Frame", nil, dp)
	dp.factions:SetPoint("TOPLEFT", 16, -130)
	dp.factions:SetPoint("TOPRIGHT", -16, -130)
	dp.factions:SetHeight(26)
	dp.factionButtons = {}
	do
		local x = 0
		for _, e in ipairs(FACTIONS) do
			local b = T.Button(dp.factions, e[3], 24)
			b:SetPoint("TOPLEFT", x, 0)
			x = x + e[3] + 4
			b.text, b.faction = e[2], e[1]
			if e[1] == "horde" or e[1] == "alliance" then
				b.label:ClearAllPoints()
				b.label:SetPoint("CENTER", 7, 0)
				b.emblem = b:CreateTexture(nil, "OVERLAY")
				b.emblem:SetSize(16, 16)
				b.emblem:SetPoint("RIGHT", b.label, "LEFT", -2, 0)
				b.emblem:SetTexture(e[1] == "horde" and "Interface\\TargetingFrame\\UI-PVP-Horde" or "Interface\\TargetingFrame\\UI-PVP-Alliance")
				b.emblem:SetTexCoord(0, 40 / 64, 0, 40 / 64)
			end
			b:SetScript("OnClick", function(self)
				QL.Set("dungeonFaction", self.faction)
				QL.RenderWindow(false)
			end)
			dp.factionButtons[e[1]] = b
		end
	end
	dp.factions:Hide()
	local dfoot = CreateFrame("Frame", nil, dp)
	dfoot:SetPoint("BOTTOMLEFT"); dfoot:SetPoint("BOTTOMRIGHT")
	dfoot:SetHeight(52)
	T.Fill(dfoot, C.header)
	T.Line(dfoot, C.line, "TOP")
	dp.foot = dfoot
	dp.entrance = T.Button(dfoot, 140, 28)
	dp.entrance:SetPoint("BOTTOMLEFT", 16, 12)
	dp.entrance:SetScript("OnClick", function(self)
		if self.area then QL.DungeonPointEntrance(self.area) end
	end)
	dp.addRoute = T.Button(dfoot, 112, 28)
	dp.addRoute:SetPoint("LEFT", dp.entrance, "RIGHT", 8, 0)
	dp.addRoute:SetScript("OnClick", function(self)
		if self.area and (self.count or 0) > 0 then QL.DungeonAddToRoute(self.area) end
	end)
	for _, b in ipairs({ dp.entrance, dp.addRoute }) do
		local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
		b:SetScript("OnEnter", function(self)
			if enter then enter(self) end
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_TOP")
			if self == dp.entrance then
				tip:AddLine(L("Point at the entrance"), 1, 1, 1)
				tip:AddLine(self.known and L("The arrow points at the entrance the database gives (nearest one when there are several).") or L("The database has no entrance for this dungeon."), 0.7, 0.7, 0.7, true)
			else
				tip:AddLine(self.label:GetText() or L("Add to route"), 1, 1, 1)
				tip:AddLine((self.count or 0) > 0 and L("The dungeon's plan goes into the route (%d quests): the work outside first, then inside, then the turn-ins outside. See it under Plan."):format(self.count) or L("No quests of this dungeon to add."), 0.7, 0.7, 0.7, true)
			end
			tip:Show()
		end)
		b:SetScript("OnLeave", function(self)
			if leave then leave(self) end
			QL.Tip():Hide()
		end)
	end
	dfoot:Hide()
	f.dungeonsPage = dp

	-- the loot page: the dungeon list with upgrade counts, or one dungeon's bosses and gear
	local lpg = zonePage(nil)
	lpg.back = T.Button(lpg, 96, 22)
	lpg.back:SetPoint("TOPRIGHT", -16, -6)
	lpg.back:SetScript("OnClick", function()
		QL.DB().lootArea = nil
		if lpg.filter:GetText() ~= "" then lpg.filter:SetText("") end
		QL.RenderWindow(false)
	end)
	lpg.back:Hide()
	lpg.zone:SetPoint("RIGHT", lpg, "RIGHT", -120, 0)
	f.lootPage = lpg

	local sp = page()
	sp.input = T.Input(sp, SIDEBAR_W - 32, 34)
	sp.input:SetPoint("TOPLEFT", 16, -4)
	sp.sub = T.Text(sp, 12, C.muted)
	sp.sub:SetPoint("TOPLEFT", sp.input, "BOTTOMLEFT", 2, -10)
	sp.list = T.Scroll(sp)
	sp.list:SetPoint("TOPLEFT", 0, -72)
	sp.list:SetPoint("BOTTOMRIGHT", 0, 8)
	sp.list.rows = {}
	local pending
	sp.input:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user or pending then return end
		pending = true
		local run = function() pending = nil; if win:IsShown() then renderSearch() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
	end)
	sp.input:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		local ids = QL.SearchQuests(self:GetText())
		if ids[1] then QL.Open(ids[1]) end
	end)
	f.searchPage = sp

	-- main: info bar
	local main = CreateFrame("Frame", nil, f)
	main:SetPoint("TOPLEFT", RAIL_W + SIDEBAR_W, -HEADER_H)
	main:SetPoint("BOTTOMRIGHT", -INSPECTOR_W, 0)
	f.main = main

	-- detail panel
	f.inspector = QL.Inspector.New(f)
	f.inspector.frame:SetPoint("TOPRIGHT", 0, -HEADER_H)
	f.inspector.frame:SetPoint("BOTTOMRIGHT")
	f.inspector.frame:SetWidth(INSPECTOR_W)
	-- over it while a dungeon's loot shows (the Loot switch)
	f.lootSide = buildLootSide(f)
	local info = CreateFrame("Frame", nil, main)
	info:SetPoint("TOPLEFT"); info:SetPoint("TOPRIGHT")
	info:SetHeight(INFO_H)
	T.Line(info, C.line, "BOTTOM")
	f.info = info
	f.infoLevel = T.Text(info, 11, C.accent)
	f.infoLevel:SetPoint("TOPLEFT", 26, -14)
	f.infoTitle = T.Text(info, 19, C.text, nil, true)
	f.infoTitle:SetPoint("TOPLEFT", f.infoLevel, "BOTTOMLEFT", 0, -5)
	f.infoTitle:SetPoint("RIGHT", info, "RIGHT", -270, 0)
	f.infoMeta = T.Text(info, 12, C.muted)
	f.infoMeta:SetPoint("TOPLEFT", f.infoTitle, "BOTTOMLEFT", 0, -5)
	f.infoMeta:SetPoint("RIGHT", info, "RIGHT", -270, 0)
	-- right: the chain's XP and its share of your level
	f.infoXP = T.Text(info, 21, C.accent, nil, true)
	f.infoXP:SetPoint("TOPRIGHT", -26, -12)
	f.infoXP:SetJustifyH("RIGHT")
	f.infoXPLabel = T.Text(info, 11, C.muted)
	f.infoXPLabel:SetPoint("RIGHT", f.infoXP, "LEFT", -8, -2)
	f.infoXPLabel:SetJustifyH("RIGHT")
	f.infoGain = T.Text(info, 11, C.muted)
	f.infoGain:SetPoint("TOPRIGHT", -26, -40)
	f.infoGain:SetJustifyH("RIGHT")
	f.levelBar = T.LevelBar(info, 5)
	f.levelBar:SetWidth(220)
	f.levelBar:SetPoint("TOPRIGHT", -26, -58)

	-- main: legend
	local legend = CreateFrame("Frame", nil, main)
	legend:SetPoint("BOTTOMLEFT"); legend:SetPoint("BOTTOMRIGHT")
	legend:SetHeight(LEGEND_H)
	T.Fill(legend, C.header)
	T.Line(legend, C.line, "TOP")
	f.legend = T.Text(legend, 11, C.muted)
	f.legend:SetPoint("LEFT", 22, 0)
	f.legend:SetPoint("RIGHT", legend, "RIGHT", -16, 0)

	-- main: the tree canvas, both ways scrollable, draggable
	local cs = CreateFrame("ScrollFrame", nil, main)
	cs:SetPoint("TOPLEFT", 0, -INFO_H - 1)
	cs:SetPoint("BOTTOMRIGHT", 0, LEGEND_H)
	T.Fill(cs, C.canvas)
	local canvas = CreateFrame("Frame", nil, cs)
	canvas:SetSize(600, 400)
	cs:SetScrollChild(canvas)
	f.canvasScroll, f.canvas = cs, canvas
	f.tree = QL.Tree.New(canvas)
	cs:EnableMouseWheel(true)
	cs:SetScript("OnMouseWheel", function(self, delta)
		if IsShiftKeyDown and IsShiftKeyDown() then
			scrollCanvas(self:GetHorizontalScroll() - delta * 80, self:GetVerticalScroll())
		else
			scrollCanvas(self:GetHorizontalScroll(), self:GetVerticalScroll() - delta * 60)
		end
	end)
	canvas:EnableMouse(true)
	canvas:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		local cx, cy = GetCursorPosition()
		local sx, sy = cs:GetHorizontalScroll(), cs:GetVerticalScroll()
		local scale = self:GetEffectiveScale()
		self:SetScript("OnUpdate", function()
			local nx, ny = GetCursorPosition()
			scrollCanvas(sx - (nx - cx) / scale, sy + (ny - cy) / scale)
		end)
	end)
	canvas:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
	canvas:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)

	-- main: empty state
	local empty = CreateFrame("Frame", nil, main)
	empty:SetPoint("TOPLEFT", cs, "TOPLEFT")
	empty:SetPoint("BOTTOMRIGHT", cs, "BOTTOMRIGHT")
	empty:SetFrameLevel(cs:GetFrameLevel() + 10)
	f.empty = empty
	local ring = empty:CreateTexture(nil, "ARTWORK")
	ring:SetTexture(T.WHITE)
	ring:SetSize(44, 44)
	ring:SetPoint("CENTER", 0, 46)
	T.Gradient(ring, "VERTICAL", { C.accent2[1], C.accent2[2], C.accent2[3], 0.35 }, { C.accent[1], C.accent[2], C.accent[3], 0.35 })
	f.emptyTitle = T.Text(empty, 18, C.text, nil, true)
	f.emptyTitle:SetPoint("TOP", ring, "BOTTOM", 0, -18)
	f.emptyTitle:SetJustifyH("CENTER")
	f.emptySub = T.Text(empty, 12, C.muted)
	f.emptySub:SetPoint("TOP", f.emptyTitle, "BOTTOM", 0, -8)
	f.emptySub:SetJustifyH("CENTER")

	-- main: the zone map (Zones tab), over the tree area
	f.zoneMap = QL.ZoneMap.New(main)
	f.zoneMap.frame:SetFrameLevel(main:GetFrameLevel() + 60)
	f.zoneMap.treeBtn:SetScript("OnClick", function()
		-- from a task's places back to what was there (the zone map or the tree); else to the tree
		if spotView then spotView = nil else mapMode = false end
		QL.RenderWindow(true)
	end)

	-- main: a dungeon's loot (the Loot switch), over the map
	f.lootPanel = buildLootPanel(main)

	-- My adventure (Adventure.lua): the route planner page over the list and tree
	QL.BuildAdventure(f, RAIL_W, HEADER_H)
	-- Home (Home.lua): the new interface's first page, over the list and tree as well
	if newShell and QL.BuildHome then QL.BuildHome(f, RAIL_W, HEADER_H) end
	-- the quest list of the new interface (Quests.lua): tabs, cards and the detail panel, over the old list
	if newShell and QL.BuildQuestsPage then QL.BuildQuestsPage(f, RAIL_W, HEADER_H) end
	-- one region's page of the new interface (Region.lua)
	if newShell and QL.BuildRegionPage then QL.BuildRegionPage(f, RAIL_W, HEADER_H) end
	if newShell and QL.BuildDungeonsPage then QL.BuildDungeonsPage(f, RAIL_W, HEADER_H) end
	if newShell and QL.BuildDungeonPage then QL.BuildDungeonPage(f, RAIL_W, HEADER_H) end
	-- the chain list of the new interface (Chains.lua): the sidebar's place, the tree and details stay
	if newShell and QL.BuildSearchPage then QL.BuildSearchPage(f, RAIL_W, HEADER_H) end
	-- last, over the others: a task's places on the map
	if newShell and QL.BuildSpotsPage then QL.BuildSpotsPage(f, RAIL_W, HEADER_H) end
	if newShell and QL.BuildLootListPage then QL.BuildLootListPage(f, RAIL_W, HEADER_H) end
	if newShell and QL.BuildLootPage then QL.BuildLootPage(f, RAIL_W, HEADER_H) end
	if newShell and QL.BuildChainsPage then QL.BuildChainsPage(f, RAIL_W, HEADER_H) end

	f:SetScript("OnShow", function() f.errorFlag:Hide(); QL.RenderWindow() end)
	local since = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 1 then return end
		since = 0
		local ok, err = pcall(QL.RefreshDistances)
		if not ok then QL.Debug("distances: " .. tostring(err)) end
	end)
	f:SetScript("OnHide", function() f.shownFocus = nil; f.shownMapArea = nil end)
	f:Hide()
end

local function ensureWindow()
	if not win and CreateFrame then createWindow() end
	return win
end

-- tests: make the window again (the shell is chosen by the setting newUI when it is made)
function QL.TestRebuildWindow()
	win = nil
	return ensureWindow()
end

-- opts.keepMap: a pin on the zone map opens the quest beside the map instead of its tree.
function QL.Open(arg, opts)
	if not ensureWindow() then return end
	local id = tonumber(arg)
	if id then
		focusId = id
		if not (opts and opts.keepMap) then mapMode = false end
		spotView = nil
		-- My adventure is the route planner: it has no tree. A quest asked for from elsewhere (the quest
		-- card's "Show the quest in the quest list", a right-click) opens on the Quests place's own page
		if QL.DB().page == "adventure" or QL.DB().page == "home" then
			local g = QL.DB().groupPage
			local back = type(g) == "table" and g.quests or nil
			QL.DB().page = (back and QL.PageGroup(back) == "quests") and back or "quests"
		end
		if win:IsShown() then QL.RenderWindow() else win:Show() end
		return
	end
	local text = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then
		if not win:IsShown() then win:Show() end
		return
	end
	QL.DB().page = "search"
	win.searchPage.input:SetText(text)
	if not win:IsShown() then win:Show() end
	QL.WhenIndexed(function()
		local ids = QL.SearchQuests(text)
		if ids[1] then focusId = ids[1] end
		QL.RenderWindow()
	end)
end

-- Show where a task's target is found (an item: who drops it; a creature or an object: its spawns)
-- on the map in the middle; the detail panel stays on the quest. "Back" returns to the view before.
function QL.ShowTaskSources(kind, id, name, questId)
	if not ensureWindow() then return end
	spotView = { kind = kind, id = id, name = name, questId = questId }
	if questId then focusId = questId end
	if win:IsShown() then QL.RenderWindow(false) else win:Show() end
end

function QL.TaskSourcesShown() return spotView end
-- back from a task's places (the new interface's overlay)
function QL.ClearTaskSources()
	spotView = nil
	if win and win:IsShown() then QL.RenderWindow(true) end
end

-- the quest the window was last asked to show (QL.Open): the new quest list picks it up
function QL.WindowFocus() return focusId end
function QL.WindowZonesPage() return win and win.zonesPage or nil end

-- A zone's map in the main window: the Zones tab with that zone open (a link on a zone name)
function QL.OpenZoneMap(area)
	if type(area) ~= "number" then return false end
	if not ensureWindow() then return false end
	local zs = win.zonesPage
	if zs then zs.recommendedArea, zs.recommendedQuests = nil, nil end
	QL.DB().zonesArea = area
	mapMode, focusId, spotView = true, nil, nil
	if not win:IsShown() then win:Show() end
	QL.ShowPage("zones")
	return true
end

-- the open dungeon from elsewhere (the current quest window's side tab): the Dungeons page, on the
-- dungeon of the current quest when it is a dungeon quest
function QL.OpenDungeons(area)
	if not ensureWindow() then return end
	if type(area) == "number" then QL.DB().dungeonsArea = area end
	QL.DB().page = "dungeons"
	mapMode, focusId = true, nil
	if win:IsShown() then QL.RenderWindow(false) else win:Show() end
end

-- /ql bul <name>: the Search tab with that name, and every creature so named on the map.
function QL.FindCreatures(text)
	text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #text < 2 then
		QL.Chat(L("Usage: /ql find <creature name>"))
		return
	end
	if not QL.CreatureSearchOn() then
		QL.Print(L("Creature search is off (settings, General)."), "warn")
		return
	end
	if not ensureWindow() then return end
	QL.DB().page = "search"
	win.searchPage.input:SetText(text)
	QL.WhenIndexed(function()
		if #QL.SearchNpcs(text) == 0 then
			QL.Print(L("No creature with places found for: ") .. text, "warn")
			if win:IsShown() then QL.RenderWindow() else win:Show() end
			return
		end
		QL.ShowTaskSources("name", text, "\"" .. text .. "\"")
	end)
end

-- The distances on the Quests list and in the detail panel, re-measured as you move.
function QL.RefreshDistances()
	if not win or not win:IsShown() or not QL.DistanceText then return end
	local ctx = QL.Context()
	for _, page in ipairs({ win.questsPage, win.zonePage, win.zonesPage, win.dungeonsPage }) do
		if page:IsShown() then
			for _, r in ipairs(page.list.rows) do
				if r:IsShown() and r.distId then
					r.dist:SetText(QL.DistanceMarkup(r.distId, ctx) or "")
				end
			end
		end
	end
	if win.tree and win.tree.RefreshDistances then win.tree:RefreshDistances(ctx) end
	if focusId and win.inspector and win.inspector.hero.dist then
		win.inspector.hero.dist:SetText(QL.DistanceMarkup(focusId, ctx, 13) or "")
	end
end

function QL.ToggleWindow()
	if not ensureWindow() then return end
	if win:IsShown() then win:Hide() else win:Show() end
end

-- Repaint after quest-log, zone and setting changes, at most every half second, without unfolding.
local pending
local function schedule()
	if not win or not win:IsShown() or pending then return end
	pending = true
	local asked = QL.windowRenders or 0
	-- a repaint since the change (a control that answered at once) already showed it
	local run = function() pending = nil; if (QL.windowRenders or 0) > asked then return end; QL.RenderWindow(false) end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
QL.On("STATE_CHANGED", schedule)
QL.On("SETTING_CHANGED", schedule)
QL.On("ARROW_CHANGED", schedule)
QL.On("ROUTE_CHANGED", schedule)
QL.Event("ZONE_CHANGED_NEW_AREA", schedule)
QL.Event("PLAYER_ENTERING_WORLD", schedule)

-- the What's new pages were seen: the "NEW" badge goes
QL.On("WHATS_NEW_SEEN", function()
	local w = rawget(_G, "QuestLineageFrame")
	if w and w.newsBadge then w.newsBadge:Hide() end
end)
