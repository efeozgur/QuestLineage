-- The QuestLineage window: a flat rail on the left (Home, Plan, Quests, Chains, Dungeons, Loot, Search,
-- Settings and the author's mark), a thin top bar (What's new, EN | TR, close) and one page at a time.
-- The pages are their own files (Home.lua, Adventure.lua, Quests.lua, Chains.lua, Region.lua, Dungeons.lua,
-- Dungeon.lua, Loot.lua, Search.lua; Spots.lua over all of them); this file makes the window, switches the
-- pages and keeps what several pages share: a dungeon's plan as a route, its entrance, and the loot
-- helpers the Loot pages draw with. Each page renders under pcall: an error is recorded (/ql errors) and
-- flagged in the top bar instead of stopping the rest of the window.
--
--   QL.Open(idOrText)  a quest id focuses it (the page that shows it picks it up: QL.WindowFocus); text
--                      searches (the Search page)
--   QL.ToggleWindow(), QL.RenderWindow(), QL.ShowPage(page)
--   pages (setting `page`): home | adventure | quests | zone (Chains; "class" = its My class switch) |
--   zones (one region) | dungeons | loot | search

local _, QL = ...

local W, H = 1320, 740
local HEADER_H, RAIL_W = 40, 104
local INSPECTOR_W = 344 -- the loot pages' right-hand pane (buildLootSide)

local win
local focusId
local focusSerial = 0 -- counts QL.Open calls: asking for the same quest again picks it again
local spotView       -- a task's places on the map (Spots.lua): { kind, id, name, questId, map }

local function L(s) return QL.L(s) end

-- Dungeons (Dungeon.lua, Dungeons.lua): a dungeon's plan as a route, its entrance -------------------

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


local FACTIONS = { { "mine", "Mine", 58 }, { "horde", "Horde", 66 }, { "alliance", "Alliance", 74 }, { "all", "All", 46 } }

function QL.DungeonFactionFilter()
	local f = QL.DB().dungeonFaction
	for _, e in ipairs(FACTIONS) do if e[1] == f then return f end end
	return "mine"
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
	local q = nil -- (the Loot pages have no filter box)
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

-- a region (Home's Browse tab, a suggestion): its page, the suggested quests first
function QL.OpenRecommendedZone(s)
	if not (win and s) then return end
	local zs = win.zonesPage
	zs.recommendContext, zs.recommendedArea, zs.recommendedQuests = QL.Context(), s.area, s.quests
	QL.DB().zonesArea = s.area
	focusId = nil
	QL.ShowPage('zones')
end

-- every page: its rail button (frame field) and the page frame (frame field)
local PAGES = {
	home = { "homeTab", "homePage" },
	adventure = { "adventureTab", "adventurePage" },
	quests = { "questsTab", "questsView" },
	zone = { "zoneTab", "chainsView" },
	zones = { "homeTab", "regionView" },
	dungeons = { "dungeonsTab" },
	loot = { "lootTab" },
	search = { "searchTab", "searchView" },
}
local TAB_LABEL = { homeTab = "Home", adventureTab = "Plan", questsTab = "Quests", zoneTab = "Chains",
	dungeonsTab = "Dungeons", lootTab = "Loot", searchTab = "Search", settingsTab = "Settings" }

function QL.RenderWindow()
	QL.windowRenders = (QL.windowRenders or 0) + 1 -- the half-second repaint skips when one came since
	if not win or not win:IsShown() then return end
	local db = QL.DB()
	local page = db.page or "home"
	-- the list of regions is Home's Browse tab; the class chains are the Chains page's "My class" switch
	if page == "zones" and type(db.zonesArea) ~= "number" then
		db.page, db.homeTab, db.homeCat = "home", "browse", "all"
		page = "home"
	end
	if page == "class" then
		db.page, db.chainsScope = "zone", "class"
		page = "zone"
	end
	if not PAGES[page] then page = "home"; db.page = page end -- an older save's page
	-- a task's places: over every page (Spots.lua)
	if win.spotsView then safe("spots", QL.RenderSpotsPage, spotView) end
	for field, label in pairs(TAB_LABEL) do
		local b = win[field]
		if b then
			b:SetLabel(L(label))
			b:SetActive(PAGES[page][1] == field)
		end
	end
	local dungeonOpen = type(db.dungeonsArea) == "number"
	local lootOpen = type(db.lootArea) == "number"
	for key, meta in pairs(PAGES) do
		local view = meta[2] and win[meta[2]]
		if view then view:SetShown(key == page) end
	end
	win.dungeonsView:SetShown(page == "dungeons" and not dungeonOpen)
	win.dungeonView:SetShown(page == "dungeons" and dungeonOpen)
	win.lootListView:SetShown(page == "loot" and not lootOpen)
	win.lootView:SetShown(page == "loot" and lootOpen)
	if win.brand then win.brand:Refresh() end
	if win.newsBadge then
		win.newsBadge.text:SetText(L("NEW"))
		win.newsBadge:SetShown(QL.WhatsNewUnseen and QL.WhatsNewUnseen() or false)
	end
	local tr = QL.UseTurkish()
	win.langEN:SetActive(not tr)
	win.langTR:SetActive(tr)
	if not QL.HasWoWTR() then win.langTR.label:SetTextColor(0.4, 0.43, 0.49, 1) end
	if page == "home" then safe("home", QL.RenderHome)
	elseif page == "adventure" then safe("adventure", QL.RenderAdventure)
	elseif page == "quests" then safe("quests", QL.RenderQuestsPage)
	elseif page == "zone" then safe("chains", QL.RenderChainsPage)
	elseif page == "zones" then
		safe("region", QL.RenderRegionPage)
		local area = db.zonesArea
		if win.worldArea ~= area then
			win.worldArea = area
			if QL.ClearWorldPinZone then QL.ClearWorldPinZone() end
			if QL.RefreshWorldPins then pcall(QL.RefreshWorldPins) end
		end
	elseif page == "dungeons" then
		if dungeonOpen then safe("dungeon", QL.RenderDungeonPage) else safe("dungeons list", QL.RenderDungeonsPage) end
	elseif page == "loot" then
		if lootOpen then safe("loot", QL.RenderLootPage) else safe("loot list", QL.RenderLootListPage) end
	else
		safe("search", QL.RenderSearchPage)
	end
end

function QL.ShowPage(page)
	QL.DB().page = page
	QL.RenderWindow()
	if page == "search" and win and win.searchPage.input then win.searchPage.input:SetFocus() end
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
local MIN_W, MIN_H = 1120, 640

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
	if not QL.DB().homeStart then QL.DB().page, QL.DB().homeStart = "home", true end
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

	-- the top bar, right of the rail
	local header = CreateFrame("Frame", nil, f)
	header:SetPoint("TOPLEFT", RAIL_W, 0); header:SetPoint("TOPRIGHT")
	header:SetHeight(HEADER_H)
	T.Fill(header, C.header)
	local glowLine = header:CreateTexture(nil, "ARTWORK")
	glowLine:SetTexture(T.WHITE)
	glowLine:SetPoint("BOTTOMLEFT"); glowLine:SetPoint("BOTTOMRIGHT")
	glowLine:SetHeight(2)
	T.Gradient(glowLine, "HORIZONTAL", C.accent, C.accent2)
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	header:SetScript("OnDragStart", function() f:StartMoving() end)
	header:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePoint(f) end)
	-- "NEW": the What's new pages of this version not seen yet (WhatsNew.lua); a click opens them
	f.newsBadge = CreateFrame("Button", nil, header)
	f.newsBadge:SetSize(46, 18)
	f.newsBadge:SetPoint("LEFT", header, "LEFT", 16, 0)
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
	f.close = close
	-- language switch: EN | TR (TR needs WoWTR; dimmed without it)
	local function langButton(code, label)
		local b = T.ModernButton(header, 36, 24)
		b:SetLabel(label)
		b:SetFrameLevel(header:GetFrameLevel() + 5)
		b:SetScript("OnClick", function()
			if code == "tr" and not QL.HasWoWTR() then
				QL.Print(L("Turkish needs WoWTR; showing English until it is loaded."), "warn")
				return
			end
			QL.Set("lang", code)
			QL.RenderWindow()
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

	-- the rail: the name at the top (and a place to drag the window by), one flat button per page,
	-- Settings and the author's mark at the bottom
	local rail = CreateFrame("Frame", nil, f)
	rail:SetPoint("TOPLEFT")
	rail:SetPoint("BOTTOMLEFT")
	rail:SetWidth(RAIL_W)
	f.rail = rail -- (the tour points at it)
	T.Fill(rail, C.header)
	T.Line(rail, C.line, "RIGHT")
	local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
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
		{ "dungeonsTab", "nav_dungeons", "dungeons" },
		{ "lootTab", "svc_armor", "loot" },
		{ "searchTab", "nav_search", "search" },
	}) do
		local b = T.RailButton(rail, MEDIA .. item[2], RAIL_W - 1, 52)
		b:SetPoint("TOPLEFT", 0, ry)
		local key = item[3]
		b:SetScript("OnClick", function()
			-- the Dungeons / Loot button on its own page goes back to its list
			if key == "dungeons" and QL.DB().page == "dungeons" then QL.DB().dungeonsArea = nil end
			if key == "loot" and QL.DB().page == "loot" then QL.DB().lootArea = nil end
			QL.ShowPage(key)
		end)
		if key == "dungeons" and QL.NewDot then QL.NewDot(b, "dungeonsRail", b, "TOPRIGHT", -12, -8) end
		if key == "loot" and QL.NewDot then QL.NewDot(b, "lootRail", b, "TOPRIGHT", -12, -8) end
		f[item[1]] = b
		ry = ry - 52
	end
	f.settingsTab = T.RailButton(rail, MEDIA .. "gear", RAIL_W - 1, 52)
	f.settingsTab:SetPoint("BOTTOMLEFT", 0, 34)
	f.settingsTab:SetScript("OnClick", function() if QL.OpenOptions then QL.OpenOptions() end end)
	if QL.Brand then
		f.brand = QL.Brand.Badge(rail)
		f.brand:SetPoint("BOTTOMLEFT", 10, 10)
	end

	-- what the pages share: a region's suggested quests (QL.OpenRecommendedZone), the search text
	-- (QL.Open(text), /ql find: Search.lua puts its input here)
	f.zonesPage = {}
	f.searchPage = {}

	-- the pages (each fills the window right of the rail and under the top bar)
	QL.BuildAdventure(f, RAIL_W, HEADER_H)
	QL.BuildHome(f, RAIL_W, HEADER_H)
	QL.BuildQuestsPage(f, RAIL_W, HEADER_H)
	QL.BuildRegionPage(f, RAIL_W, HEADER_H)
	QL.BuildDungeonsPage(f, RAIL_W, HEADER_H)
	QL.BuildDungeonPage(f, RAIL_W, HEADER_H)
	QL.BuildSearchPage(f, RAIL_W, HEADER_H)
	-- a task's places on the map, over the others
	QL.BuildSpotsPage(f, RAIL_W, HEADER_H)
	QL.BuildLootListPage(f, RAIL_W, HEADER_H)
	QL.BuildLootPage(f, RAIL_W, HEADER_H)
	QL.BuildChainsPage(f, RAIL_W, HEADER_H)

	f:SetScript("OnShow", function() f.errorFlag:Hide(); QL.RenderWindow() end)
	f:Hide()
end

-- The world map over the main window. The window sits in HIGH and raises itself on a click, so the
-- game's world map (HIGH too on this client) opened from "Show on map" stayed under it. While the map
-- shows, the window goes down to MEDIUM; it comes back to HIGH when the map closes. Post-hooks only.
local WINDOW_STRATA, UNDER_MAP_STRATA = "HIGH", "MEDIUM"
function QL.PlaceWindowForMap()
	if not win then return end
	local map = rawget(_G, "WorldMapFrame")
	local mapShown = type(map) == "table" and map.IsShown and map:IsShown() and true or false
	local want = mapShown and UNDER_MAP_STRATA or WINDOW_STRATA
	if win.GetFrameStrata and win:GetFrameStrata() == want then return end
	pcall(win.SetFrameStrata, win, want)
	win.underMap = mapShown
end

local hookedMap -- the map frame hooked (once per frame)
function QL.HookWorldMapOverWindow()
	local map = rawget(_G, "WorldMapFrame")
	if type(map) ~= "table" or not map.HookScript then return false end
	if hookedMap ~= map then
		hookedMap = map
		map:HookScript("OnShow", function() pcall(QL.PlaceWindowForMap) end)
		map:HookScript("OnHide", function() pcall(QL.PlaceWindowForMap) end)
	end
	pcall(QL.PlaceWindowForMap)
	return true
end
-- the world map may load after the window (an addon of its own on some clients)
QL.Event("ADDON_LOADED", function(_, name)
	if name == "Blizzard_WorldMap" and win then pcall(QL.HookWorldMapOverWindow) end
end)

local function ensureWindow()
	if not win and CreateFrame then
		createWindow()
		-- the game's world map (Show on map, or M) opens over it: one strata lower while the map shows
		if win then pcall(QL.HookWorldMapOverWindow) end
	end
	return win
end

-- tests: make the window again
function QL.TestRebuildWindow()
	win = nil
	return ensureWindow()
end

-- A quest from elsewhere (a right-click, the quest card's "Show the quest in the quest list"): the page
-- that shows it picks it up (QL.WindowFocus); Home, Plan and Loot have none, so the Quests page opens.
-- Text: the Search page with it.
function QL.Open(arg)
	if not ensureWindow() then return end
	local id = tonumber(arg)
	if id then
		focusId = id
		focusSerial = focusSerial + 1
		spotView = nil
		local page = QL.DB().page
		if page == "adventure" or page == "home" or page == "loot" then QL.DB().page = "quests" end
		if win:IsShown() then QL.RenderWindow() else win:Show() end
		return
	end
	local text = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then
		if not win:IsShown() then win:Show() end
		return
	end
	QL.DB().page = "search"
	if win.searchPage.input then win.searchPage.input:SetText(text) end
	if not win:IsShown() then win:Show() end
	QL.WhenIndexed(function()
		local ids = QL.SearchQuests(text)
		if ids[1] then focusId = ids[1] end
		QL.RenderWindow()
	end)
end

-- Show where a task's target is found (an item: who drops it; a creature or an object: its spawns)
-- on the map over the page (Spots.lua); "Back" returns to the page.
function QL.ShowTaskSources(kind, id, name, questId)
	if not ensureWindow() then return end
	spotView = { kind = kind, id = id, name = name, questId = questId }
	if questId then focusId = questId end
	if win:IsShown() then QL.RenderWindow() else win:Show() end
end

function QL.TaskSourcesShown() return spotView end
function QL.ClearTaskSources()
	spotView = nil
	if win and win:IsShown() then QL.RenderWindow() end
end

-- the quest the window was last asked to show (QL.Open): the pages pick it up
function QL.WindowFocus() return focusId, focusSerial end
function QL.WindowZonesPage() return win and win.zonesPage or nil end

-- A zone's page in the main window (a link on a zone name)
function QL.OpenZoneMap(area)
	if type(area) ~= "number" then return false end
	if not ensureWindow() then return false end
	local zs = win.zonesPage
	zs.recommendedArea, zs.recommendedQuests = nil, nil
	QL.DB().zonesArea = area
	focusId, spotView = nil, nil
	if not win:IsShown() then win:Show() end
	QL.ShowPage("zones")
	return true
end

-- the Dungeons page from elsewhere (the steps window, a side tab): on the dungeon of the current quest
-- when it is a dungeon quest
function QL.OpenDungeons(area)
	if not ensureWindow() then return end
	if type(area) == "number" then QL.DB().dungeonsArea = area end
	QL.DB().page = "dungeons"
	focusId = nil
	if win:IsShown() then QL.RenderWindow() else win:Show() end
end

-- /ql bul <name>: the Search page with that name, and every creature so named on the map.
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
	if win.searchPage.input then win.searchPage.input:SetText(text) end
	QL.WhenIndexed(function()
		if #QL.SearchNpcs(text) == 0 then
			QL.Print(L("No creature with places found for: ") .. text, "warn")
			if win:IsShown() then QL.RenderWindow() else win:Show() end
			return
		end
		QL.ShowTaskSources("name", text, "\"" .. text .. "\"")
	end)
end

-- Opening it shows Home (the user's call, 2026-12-05); keepPage = the caller set the page first
-- (QL.OpenPlan, the flight card's tips).
function QL.ToggleWindow(keepPage)
	if not ensureWindow() then return end
	if win:IsShown() then win:Hide(); return end
	-- Home on its Home tab (not the Browse / Current / Recent tab left last time)
	if not keepPage then QL.DB().page = "home"; QL.DB().homeTab = "home" end
	win:Show()
end

-- Repaint after quest-log, zone and setting changes, at most every half second.
local pending
local function schedule()
	if not win or not win:IsShown() or pending then return end
	pending = true
	local asked = QL.windowRenders or 0
	-- a repaint since the change (a control that answered at once) already showed it
	local run = function() pending = nil; if (QL.windowRenders or 0) > asked then return end; QL.RenderWindow() end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
QL.On("STATE_CHANGED", schedule)
QL.On("SETTING_CHANGED", schedule)
QL.On("ARROW_CHANGED", schedule)
QL.On("ROUTE_CHANGED", schedule)
QL.On("TEXTS_REWRITTEN", schedule) -- the real font is there: lay the page out again
QL.Event("ZONE_CHANGED_NEW_AREA", schedule)
QL.Event("PLAYER_ENTERING_WORLD", schedule)

-- the What's new pages were seen: the "NEW" badge goes
QL.On("WHATS_NEW_SEEN", function()
	local w = rawget(_G, "QuestLineageFrame")
	if w and w.newsBadge then w.newsBadge:Hide() end
end)
