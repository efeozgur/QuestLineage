-- "Where?" quick bar: a slim strip of service icons under the arrow, for asking the way without
-- opening the window. Click an icon: the arrow turns to the nearest such NPC (and the world map
-- draws it). Click it again within 10 seconds: the next nearest. Hover: the three nearest.
-- "⋯" opens a small panel with every category, grouped: trainers, professions (all of them, so a
-- trainer can be found before the profession is learnt; the known ones first and lit), vendors,
-- services.
--
-- Setting quickBar; the minimap button's Shift-click shows or hides it. The bar stands on its own:
-- drag it by its grip, its edge or any icon to put it anywhere (quickBarPoint). A small turn button at
-- its end (a bar and knob that swing between a row and a column) lays the bar out horizontally or
-- vertically (setting quickBarVertical); tips and the "more" panel open on the side with room.
-- A padlock beside it pins the bar where it stands (setting quickBarLocked): no drag moves it then.
-- Icons: the game's own (setting quickBarGameIcons, on; QL.QuickBarIcon), else QuestLineage's.
-- The Blizzard theme puts the bar and the panel in the game's frame, with the action bars' hover glow.

local _, QL = ...

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local PRIMARY = { "repair", "inn", "flight", "classTrainer", "profTrainer", "food", "mail" }
local GROUPS = {
	{ key = "trainers", label = "Trainers" },
	{ key = "professions", label = "Professions" },
	{ key = "vendors", label = "Vendors" },
	{ key = "services", label = "Services" },
}
local MAX_ICONS = 12
local function cycleTime() return tonumber(QL.DB().quickBarCycle) or 10 end

-- Which categories sit on the bar (setting quickBarIcons = { key = true }; none saved = PRIMARY).
-- The bar keeps the order of QL.SERVICES. QL.QuickBarActive() -> set; QL.QuickBarKeys() -> list.
function QL.QuickBarActive()
	local saved = QL.DB().quickBarIcons
	local set = {}
	if type(saved) == "table" then
		for k, v in pairs(saved) do if v == true then set[k] = true end end
	else
		for _, k in ipairs(PRIMARY) do set[k] = true end
	end
	return set
end

function QL.QuickBarKeys()
	local set, keys = QL.QuickBarActive(), {}
	for _, svc in ipairs(QL.SERVICES) do
		if set[svc.key] and #keys < MAX_ICONS then keys[#keys + 1] = svc.key end
	end
	return keys
end

-- Put a category on the bar or take it off (always saves a new table). false when the bar is full.
function QL.SetQuickBarIcon(key, on)
	local set = QL.QuickBarActive()
	if on and not set[key] and #QL.QuickBarKeys() >= MAX_ICONS then
		QL.Print(QL.L("The bar holds up to 12 icons."), "warn")
		return false
	end
	set[key] = on and true or nil
	QL.Set("quickBarIcons", set)
	return true
end

local bar, panel

local function startMove()
	if bar and not QL.DB().quickBarLocked then bar:StartMoving() end
end
local function stopMove()
	if not bar then return end
	bar:StopMovingOrSizing()
	local point, _, relPoint, x, y = bar:GetPoint(1)
	QL.DB().quickBarPoint = { point, relPoint, x, y }
end

-- Icons capture the mouse: let them pass a drag on to the bar (a click still clicks).
local function draggable(b)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", startMove)
	b:SetScript("OnDragStop", stopMove)
end
local last = { key = nil, at = 0, index = 0 }

local function L(s) return QL.L(s) end

local function iconPath(name)
	if name == "class" then return MEDIA .. "nav_class" end
	return MEDIA .. "svc_" .. name
end

-- The game's own icons (setting quickBarGameIcons, on): Interface\\Icons files, the first of each
-- list the client has (GetFileIDFromPath where it exists, as QL.TripIcon picks its icons); the
-- flight master is the faction's mount (QL.TripIcon "fly"), the innkeeper the Hearthstone's own icon,
-- the class trainer the class's emblem. Nothing is copied into the addon: the client draws its files.
-- QuestLineage's own white icon is the fallback, and stays when the setting is off.
local ICON_DIR = "Interface\\Icons\\"
local GAME_ICONS = {
	repair = { "Trade_BlackSmithing", "INV_Hammer_20" },
	inn = { "INV_Misc_Rune_01" },
	classTrainer = { "INV_Misc_Book_11" }, -- when the class's emblem is not to be had
	profTrainer = { "INV_Misc_Book_09", "INV_Misc_Book_11" },
	food = { "INV_Misc_Food_15", "INV_Drink_05" },
	mail = { "INV_Letter_15", "INV_Letter_01" },
	weaponmaster = { "INV_Sword_04", "Ability_MeleeDamage" },
	riding = { "Ability_Mount_RidingHorse" },
	pet = { "Ability_Hunter_BeastTraining", "Ability_Hunter_BeastTaming" },
	reagent = { "INV_Misc_Dust_02", "INV_Misc_Herb_10" },
	trade = { "INV_Fabric_Linen_01", "INV_Misc_Bag_10" },
	weapon = { "INV_Sword_27", "INV_Sword_04" },
	armor = { "INV_Chest_Plate06", "INV_Chest_Chain_05" },
	ammo = { "INV_Ammo_Arrow_02", "INV_Ammo_Bullet_02" },
	general = { "INV_Misc_Bag_08", "INV_Misc_Bag_10" },
	bank = { "INV_Misc_Coin_02", "INV_Misc_Coin_01" },
	auction = { "INV_Misc_Coin_03", "INV_Misc_Note_02" },
	stable = { "Ability_Hunter_BeastCall", "Ability_Hunter_BeastTaming" },
	spirit = { "Spell_Holy_Resurrection" },
}
local PROF_ICONS = {
	Alchemy = { "Trade_Alchemy" }, Blacksmithing = { "Trade_BlackSmithing" }, Enchanting = { "Trade_Engraving" },
	Engineering = { "Trade_Engineering" }, Herbalism = { "Trade_Herbalism", "Spell_Nature_NatureTouchGrow" },
	Leatherworking = { "Trade_LeatherWorking", "INV_Misc_ArmorKit_17" }, Mining = { "Trade_Mining" },
	Skinning = { "INV_Misc_Pelt_Wolf_01" }, Tailoring = { "Trade_Tailoring" }, Cooking = { "INV_Misc_Food_15" },
	["First Aid"] = { "Spell_Holy_SealOfSacrifice" }, Fishing = { "Trade_Fishing" },
	-- the game's own profession icons (the ones its trade skill window uses)
	Jewelcrafting = { "INV_Misc_Gem_01", "INV_Misc_Gem_Variety_01", "INV_Misc_Gem_Opal_01" },
	Inscription = { "INV_Inscription_Tradeskill01", "INV_Misc_Note_01", "INV_Misc_Book_09" },
}
QL.QUICKBAR_GAME_ICONS, QL.QUICKBAR_PROF_ICONS = GAME_ICONS, PROF_ICONS
local gamePick = {}
local function firstFile(list)
	if not list then return nil end
	local find = rawget(_G, "GetFileIDFromPath")
	if type(find) ~= "function" then return ICON_DIR .. list[1] end
	for _, name in ipairs(list) do
		local ok, fid = pcall(find, ICON_DIR .. name)
		if ok and fid then return ICON_DIR .. name end
	end
	return nil
end

-- The icon of a category (or "prof:<Profession>") -> path, coords (the class emblem's part of its
-- sheet), fullColour (a game icon: not tinted). QL.QuickBarIcon(key)
function QL.QuickBarIcon(key)
	local s = QL.SERVICE_BY_KEY and QL.SERVICE_BY_KEY[key]
	local own = iconPath(key:sub(1, 5) == "prof:" and "book" or (s and s.icon or "book"))
	if QL.DB().quickBarGameIcons == false then return own, nil, false end
	if gamePick[key] == nil then
		local pick = false
		if key == "flight" and QL.TripIcon then
			pick = { QL.TripIcon("fly") }
		elseif key == "inn" and QL.ItemIcon then
			local ok, icon = pcall(QL.ItemIcon, 6948) -- the Hearthstone item's own icon
			if ok and icon then pick = { icon } end
		elseif key == "classTrainer" and QL.PlayerClass then
			local ok, pc = pcall(QL.PlayerClass)
			-- the class emblems' sheet that CLASS_ICON_TCOORDS describes
			if ok and pc and type(pc.coords) == "table" then pick = { "Interface\\TargetingFrame\\UI-Classes-Circles", pc.coords } end
		end
		if not pick then
			local path = key:sub(1, 5) == "prof:" and firstFile(PROF_ICONS[key:sub(6)]) or firstFile(GAME_ICONS[key])
			pick = path and { path } or false
		end
		gamePick[key] = pick
	end
	local pick = gamePick[key]
	if pick and pick[1] then return pick[1], pick[2], true end
	return own, nil, false
end

-- Sets a button's (or pin's) icon for a category: the game's, cropped and untinted, or our own.
local function setIcon(b, key)
	local path, coords, full = QL.QuickBarIcon(key)
	b.icon:SetTexture(path)
	if coords then
		b.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	elseif full then
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	else
		b.icon:SetTexCoord(0, 1, 0, 1)
	end
	b.fullColor = full or nil
	if b.paint then b.paint(b, false) end
end
QL.QuickBarSetIcon = setIcon

local function now() return GetTime and GetTime() or os.time() end

-- What a category is called; a profession tile carries its own name.
local function labelOf(key)
	if key:sub(1, 5) == "prof:" then return L(key:sub(6)) .. " " .. L("trainer") end
	local s = QL.SERVICE_BY_KEY[key]
	return s and L(s.label) or key
end

-- Point the arrow at the nearest (or, on a repeated click, the next nearest) of a category.
function QL.GoToService(key)
	local list = QL.NearestServices(key, 10)
	if #list == 0 then
		QL.Print(L("None found near you: ") .. labelOf(key), "warn")
		return nil
	end
	local t = now()
	if last.key == key and t - last.at < cycleTime() then
		last.index = last.index % #list + 1
	else
		last.index = 1
	end
	last.key, last.at = key, t
	local pick = list[last.index]
	local label = (last.index == 1 and L("Nearest: ") or (L("Next nearest (%d): "):format(last.index))) .. labelOf(key)
	if pick.sub then label = label .. "  ·  " .. pick.sub end
	QL.SetArrowPlace(pick.kind, pick.id, { title = pick.name, label = label, service = key })
	-- the world map marks the chosen one and the others nearby (below)
	QL.serviceMap = { key = key, list = list, index = last.index, target = QL.ArrowTarget and QL.ArrowTarget() }
	if QL.RefreshServiceMap then pcall(QL.RefreshServiceMap) end
	return pick
end

function QL.QuickBarVertical() return QL.DB().quickBarVertical == true end

local function showTip(owner, key)
	if QL.DB().quickBarTips == false then return end
	local tip = QL.Tip()
	if QL.QuickBarVertical() then tip:SetOwner(owner, "ANCHOR_SIDE", bar) else tip:SetOwner(owner, "ANCHOR_BOTTOM") end
	tip:AddLine(labelOf(key), 1, 1, 1)
	local list = QL.NearestServices(key, math.max(1, math.min(5, tonumber(QL.DB().quickBarTipCount) or 3)))
	if #list == 0 then
		tip:AddLine(L("None found near you."), 0.6, 0.6, 0.6)
	else
		for i, e in ipairs(list) do
			local where = e.mapName and ("  ·  " .. e.mapName) or ""
			tip:AddLine(("%d. %s%s  ·  %s%s"):format(i, e.name, e.sub and (" <" .. e.sub .. ">") or "", QL.DistanceTextYards(e.dist), where), 0.85, 0.85, 0.85)
		end
	end
	tip:AddLine(QL.DB().quickBarPick == false and L("Click: point the arrow · again: the next one") or L("Click: choose from the list"), 0.24, 0.84, 0.78)
	tip:Show()
end

-- readable on the dark and the Blizzard grounds alike (the palette's muted grey was too dim here)
local BRIGHT, SOFT = { 0.95, 0.95, 0.95, 1 }, { 0.84, 0.86, 0.9, 1 }
-- the panel's icons at full strength (the icon button paints them dimmer at rest)
local function brighten(b)
	if b.panelTile and b.icon then b.icon:SetVertexColor(1, 1, 1, 1) end
end

local function serviceButton(parent, key, size, caption)
	local s = QL.SERVICE_BY_KEY[key]
	local icon = s and s.icon or "book"
	local b = QL.Theme.IconButton(parent, iconPath(icon), size, caption)
	b.key = key
	b.panelTile = parent ~= bar or nil
	setIcon(b, key)
	brighten(b)
	-- the Blizzard theme: the game's square glow on hover, as on the action bars
	b.bzHi = b:CreateTexture(nil, "HIGHLIGHT")
	b.bzHi:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	b.bzHi:SetAllPoints(b.icon)
	if b.bzHi.SetBlendMode then b.bzHi:SetBlendMode("ADD") end
	b.bzHi:SetShown(QL.Theme.Skinned and QL.Theme.Skinned() or false)
	b:SetScript("OnClick", function(self) QL.ClickService(self.key, self) end)
	local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
	b:SetScript("OnEnter", function(self) enter(self); brighten(self); if self.caption then self.caption:SetTextColor(1, 1, 1, 1) end; pcall(showTip, self, self.key) end)
	b:SetScript("OnLeave", function(self) leave(self); brighten(self); if self.caption then self.caption:SetTextColor(BRIGHT[1], BRIGHT[2], BRIGHT[3], 1) end; QL.Tip():Hide() end)
	if parent == bar then draggable(b) end
	return b
end

-- The list to choose from ----------------------------------------------------------------------------------
-- A click on a category opens this list of its places, nearest first (setting quickBarPick, on; off = the
-- arrow takes the nearest at once and a second click the next). A row: its number, the creature, its title
-- and zone, the distance. A click on a row points the arrow there (QL.PickService).

local svcList
local LIST_W, LIST_ROW, LIST_ROWS = 400, 42, 7

function QL.HideServiceList() if svcList then svcList:Hide() end end

-- point the arrow at entries[index] of a category (the same marks and map as QL.GoToService)
function QL.PickService(key, entries, index)
	local pick = entries and entries[index]
	if not pick then return nil end
	local label = (index == 1 and L("Nearest: ") or L("Chosen: ")) .. labelOf(key)
	if pick.sub then label = label .. "  ·  " .. pick.sub end
	QL.SetArrowPlace(pick.kind, pick.id, { title = pick.name, label = label, service = key })
	last.key, last.at, last.index = key, now(), index
	QL.serviceMap = { key = key, list = entries, index = index, target = QL.ArrowTarget and QL.ArrowTarget() }
	if QL.RefreshServiceMap then pcall(QL.RefreshServiceMap) end
	return pick
end

local function buildServiceList()
	local T, C = QL.Theme, QL.Theme.HUD
	local f = CreateFrame("Frame", "QuestLineageServiceList", UIParent)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetWidth(LIST_W)
	local fill = T.Fill(f, { QL.Theme.PanelA(0.97) })
	T.Border(f, C.line)
	local top = f:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1)
	top:SetHeight(2)
	T.Gradient(top, "HORIZONTAL", C.accent, C.accent2)
	T.SkinPanel(f, "panel", { fill, top }, function() return 0.97 end)
	f.head = { icon = f:CreateTexture(nil, "ARTWORK") }
	f.head.icon:SetSize(30, 30)
	f.head.icon:SetPoint("TOPLEFT", 14, -12)
	f.title = T.Text(f, 14, BRIGHT, nil, true)
	f.title:SetPoint("TOPLEFT", 54, -13)
	f.sub = T.Text(f, 10, SOFT)
	f.sub:SetPoint("TOPLEFT", 54, -31)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -4, -4)
	f.foot = T.Text(f, 10, SOFT)
	f.foot:SetPoint("BOTTOMLEFT", 14, 8)
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", 8, -52)
	f.rows = {}
	f:SetScript("OnHide", function() f.key = nil end)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageServiceList") end
	f:Hide()
	return f
end

local function listRow(i)
	local T, C = QL.Theme, QL.Theme.HUD
	local r = svcList.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, svcList.scroll.child)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.bar = r:CreateTexture(nil, "ARTWORK")
	r.bar:SetTexture(T.WHITE)
	r.bar:SetPoint("TOPLEFT", 0, -6); r.bar:SetPoint("BOTTOMLEFT", 0, 6)
	r.bar:SetWidth(3)
	T.Color(r.bar, C.accent)
	r.num = T.Text(r, 12, C.accent, nil, true)
	r.num:SetPoint("LEFT", 12, 0)
	r.num:SetWidth(22)
	r.num:SetJustifyH("CENTER")
	r.name = T.Text(r, 13, BRIGHT, nil, true)
	r.name:SetPoint("TOPLEFT", 42, -6)
	r.name:SetWidth(250)
	r.name:SetJustifyH("LEFT")
	r.info = T.Text(r, 10, SOFT)
	r.info:SetPoint("TOPLEFT", 42, -23)
	r.info:SetWidth(250)
	r.info:SetJustifyH("LEFT")
	r.dist = T.Text(r, 12, C.accent, nil, true)
	r.dist:SetPoint("RIGHT", -14, 0)
	r.dist:SetWidth(80)
	r.dist:SetJustifyH("RIGHT")
	for _, fs in ipairs({ r.name, r.info }) do if fs.SetWordWrap then fs:SetWordWrap(false) end end
	r:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover) end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
	r:SetScript("OnClick", function(self)
		QL.PickService(svcList.key, svcList.entries, self.index)
		svcList:Hide()
		if panel and panel:IsShown() then panel:Hide() end
	end)
	svcList.rows[i] = r
	return r
end

-- beside the panel (or the bar) on the side with room, under a horizontal bar
local function placeList(f, owner)
	f:ClearAllPoints()
	local anchor = (panel and panel:IsShown()) and panel or bar
	local left = false
	local ok, cx = pcall(function() return (anchor:GetCenter() or 0) * anchor:GetEffectiveScale() end)
	local okU, sw = pcall(function() return UIParent:GetWidth() * UIParent:GetEffectiveScale() end)
	if ok and okU and type(cx) == "number" and type(sw) == "number" then left = cx > sw / 2 end
	if anchor ~= panel and not QL.QuickBarVertical() then
		f:SetPoint("TOP", anchor, "BOTTOM", 0, -6)
	elseif left then
		f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -6, 0)
	else
		f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
	end
end

function QL.ShowServiceList(key, owner)
	if not bar then return end
	if svcList and svcList:IsShown() and svcList.key == key then svcList:Hide(); return end
	local entries = QL.NearestServices(key, 40)
	if #entries == 0 then
		QL.Print(L("None found near you: ") .. labelOf(key), "warn")
		return
	end
	svcList = svcList or buildServiceList()
	local f = svcList
	f.key, f.entries = key, entries
	setIcon(f.head, key)
	f.title:SetText(labelOf(key))
	f.sub:SetText(L("%d places, nearest first"):format(#entries))
	f.foot:SetText(L("Click one: the arrow turns to it."))
	for i, r in ipairs(f.rows) do r:Hide() end
	for i, e in ipairs(entries) do
		local r = listRow(i)
		r.index = i
		r:SetSize(LIST_W - 24, LIST_ROW)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
		r.num:SetText(tostring(i))
		r.name:SetText(e.name or "?")
		local where = e.mapName or ""
		if e.sub then where = "<" .. e.sub .. ">" .. (where ~= "" and ("  ·  " .. where) or "") end
		r.info:SetText(where)
		r.dist:SetText(QL.DistanceTextYards and QL.DistanceTextYards(e.dist or 0) or "")
		r.bar:SetShown(i == 1)
		r:Show()
	end
	local viewH = math.min(#entries, LIST_ROWS) * LIST_ROW
	f.scroll:SetSize(LIST_W - 16, viewH)
	if f.scroll.SetVerticalScroll then f.scroll:SetVerticalScroll(0) end
	f.scroll:SetContentHeight(#entries * LIST_ROW)
	f:SetHeight(52 + viewH + 30)
	placeList(f, owner)
	f:Show()
end

-- a click on a category: the list, or (setting off) the nearest at once
function QL.ClickService(key, owner)
	if QL.DB().quickBarPick == false then
		QL.GoToService(key)
		if panel and panel:IsShown() then panel:Hide() end
	else
		QL.ShowServiceList(key, owner)
	end
end

-- The "more" panel ---------------------------------------------------------------------------------
-- A strip on top (a search field and four views: Large, Small, List, Table; setting quickBarView), the
-- categories under it in a scroll area. The views with details (large, list, table) ask
-- QL.ServiceBrief for each category's nearest creature a few per frame, so opening is never slow.

local VIEWS = { "large", "small", "list", "table" }
local VIEW_LABEL = { large = "Large", small = "Small", list = "List", table = "Table" }
local PANEL_W, PANEL_MAX_H, STRIP_H = 472, 470, 40
local fillPanel

function QL.QuickPanelView()
	local v = QL.DB().quickBarView
	for _, x in ipairs(VIEWS) do if x == v then return v end end
	return "large"
end

-- Does a category match the search text? By its name (shown and English) and, for a profession, its name.
function QL.QuickPanelMatch(key, text)
	text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then return true end
	local names = labelOf(key):lower()
	local s = QL.SERVICE_BY_KEY[key]
	if s then names = names .. " " .. s.label:lower() end
	if key:sub(1, 5) == "prof:" then names = names .. " " .. key:sub(6):lower() .. " trainer" end
	return names:find(text, 1, true) ~= nil
end

local function buildPanel()
	local T, C = QL.Theme, QL.Theme.HUD
	panel = CreateFrame("Frame", "QuestLineageQuickPanel", bar)
	panel:SetFrameStrata("DIALOG")
	panel:SetFrameLevel(bar:GetFrameLevel() + 10)
	panel:SetWidth(PANEL_W)
	local fill = T.Fill(panel, { QL.Theme.PanelA(0.96) })
	T.Border(panel, C.line)
	local top = panel:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1)
	top:SetHeight(2)
	T.Gradient(top, "HORIZONTAL", C.accent, C.accent2)
	-- the Blizzard theme: the game's tooltip frame
	T.SkinPanel(panel, "panel", { fill, top }, function() return 0.96 end)
	panel.parts, panel.briefs, panel.queue, panel.query = {}, {}, {}, ""
	-- the strip: search and views
	panel.search = T.Input(panel, PANEL_W - 16 - #VIEWS * 56 - 4, 24)
	panel.search:SetPoint("TOPLEFT", 8, -10)
	panel.search:SetScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		self.hint:SetShown(text == "")
		if text ~= panel.query then
			panel.query = text
			if panel:IsShown() then fillPanel() end
		end
	end)
	panel.viewButtons = {}
	for i, v in ipairs(VIEWS) do
		local b = T.Button(panel, 54, 24)
		b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(8 + (#VIEWS - i) * 56), -10)
		b.view = v
		b:SetScript("OnClick", function() QL.Set("quickBarView", v); fillPanel() end)
		panel.viewButtons[v] = b
	end
	panel.scroll = T.Scroll(panel)
	panel.scroll:SetPoint("TOPLEFT", 8, -STRIP_H)
	panel.content = panel.scroll.child
	-- the details come a few categories per frame
	panel:SetScript("OnUpdate", function(self)
		local q = self.queue
		if not q or #q == 0 then return end
		for _ = 1, 3 do
			local key = table.remove(q, 1)
			if not key then break end
			local ok, br = pcall(QL.ServiceBrief, key)
			self.briefs[key] = ok and type(br) == "table" and br or { count = 0 }
			if self.applyBrief then self.applyBrief(key) end
		end
	end)
	panel:HookScript("OnHide", function() QL.HideServiceList() end)
	panel:Hide()
end

-- The professions, the character's known ones first. -> keys, known set
local function professionKeys()
	local known, keys = {}, {}
	for _, p in ipairs(QL.KnownProfessions()) do known[p] = true; keys[#keys + 1] = QL.ProfessionKey(p) end
	for _, p in ipairs(QL.PROFESSIONS) do
		if not known[p] then keys[#keys + 1] = QL.ProfessionKey(p) end
	end
	return keys, known
end

-- a row of the list and table views
local function makeRow(parent, key)
	local T, C = QL.Theme, QL.Theme.HUD
	local r = CreateFrame("Button", nil, parent)
	r.key = key
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(20, 20)
	r.icon:SetPoint("LEFT", 6, 0)
	r.name = T.Text(r, 12, BRIGHT)
	r.near = T.Text(r, 11, SOFT)
	r.zone = T.Text(r, 11, SOFT)
	r.dist = T.Text(r, 11, SOFT)
	r.count = T.Text(r, 11, SOFT)
	for _, fs in ipairs({ r.name, r.near, r.zone }) do fs:SetJustifyH("LEFT"); if fs.SetWordWrap then fs:SetWordWrap(false) end end
	r.dist:SetJustifyH("RIGHT"); r.count:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover); pcall(showTip, self, self.key) end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	r:SetScript("OnClick", function(self) QL.ClickService(self.key, self) end)
	setIcon(r, key)
	return r
end

-- columns of the list (name, nearest, distance) and the table (name, nearest, zone, distance, count)
local COLS_LIST = { name = { 32, 150 }, near = { 186, 190 }, dist = { 384, 56 } }
local COLS_TABLE = { name = { 32, 112 }, near = { 148, 138 }, zone = { 290, 80 }, dist = { 372, 52 }, count = { 426, 22 } }

local function placeCol(fs, cols, name, parent)
	local c = cols[name]
	fs:ClearAllPoints()
	if not c then fs:Hide(); return end
	fs:SetPoint("LEFT", parent, "LEFT", c[1], 0)
	fs:SetWidth(c[2])
	fs:Show()
end

-- what is known of a category's nearest creature, into its tile or row
local function applyBrief(key)
	if not panel then return end
	local br = panel.briefs[key]
	local none = br and not br.name
	local distText = br and (br.name and QL.DistanceTextYards(br.dist or 0) or "–") or "…"
	local b = panel.tiles and panel.tiles[key]
	if b and b.dist then
		b.dist:SetText(distText)
		b:SetAlpha(none and 0.7 or 1)
	end
	local r = panel.rows and panel.rows[key]
	if r then
		r.near:SetText(br and (br.name and (br.name .. (br.sub and ("  <" .. br.sub .. ">") or "")) or L("None found near you.")) or "…")
		r.zone:SetText(br and br.mapName or "")
		r.dist:SetText(distText)
		r.count:SetText(br and tostring(br.count or 0) or "")
		r:SetAlpha(none and 0.75 or 1)
	end
end

function fillPanel()
	local T, C = QL.Theme, QL.Theme.HUD
	local view = QL.QuickPanelView()
	local child = panel.content
	panel.tiles, panel.heads, panel.rows = panel.tiles or {}, panel.heads or {}, panel.rows or {}
	panel.applyBrief = applyBrief
	for _, p in ipairs(panel.parts) do p:Hide() end
	panel.parts = {}
	panel.queue = {}
	panel.search:SetPlaceholder(L("Search..."))
	for v, b in pairs(panel.viewButtons) do b:SetLabel(L(VIEW_LABEL[v])); b:SetActive(v == view) end
	local grid = view == "large" or view == "small"
	local COLS, TILE_W, TILE_H = 6, 72, 66
	if view == "small" then COLS, TILE_W, TILE_H = 11, 40, 38 end
	local ROW_H = 26
	local cols = view == "table" and COLS_TABLE or COLS_LIST
	local y = -4
	local function part(p) panel.parts[#panel.parts + 1] = p end
	-- the table's column heads
	if view == "table" then
		panel.cols = panel.cols or {}
		for _, name in ipairs({ "name", "near", "zone", "dist", "count" }) do
			local fs = panel.cols[name]
			if not fs then
				fs = T.Text(child, 10, C.accent, nil, true)
				panel.cols[name] = fs
			end
			placeCol(fs, cols, name, child)
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", child, "TOPLEFT", cols[name][1], y)
			fs:SetJustifyH(name == "dist" and "RIGHT" or (name == "count" and "RIGHT" or "LEFT"))
			fs:SetText(L(({ name = "Category", near = "Nearest", zone = "Zone", dist = "Distance", count = "Count" })[name]))
			part(fs)
		end
		y = y - 18
	end
	local shown = 0
	for gi, g in ipairs(GROUPS) do
		local keys, known = {}, {}
		if g.key == "professions" then
			keys, known = professionKeys()
		else
			for _, s in ipairs(QL.SERVICES) do
				if s.group == g.key and s.key ~= "profTrainer" then keys[#keys + 1] = s.key end
			end
		end
		local kept = {}
		for _, key in ipairs(keys) do
			if QL.QuickPanelMatch(key, panel.query) then kept[#kept + 1] = key end
		end
		if #kept > 0 then
			local head = panel.heads[gi]
			if not head then
				head = T.Text(child, 11, C.accent, nil, true)
				panel.heads[gi] = head
			end
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", 8, y)
			head:SetText(L(g.label))
			head:Show()
			part(head)
			y = y - 18
			for i, key in ipairs(kept) do
				shown = shown + 1
				local isProf = key:sub(1, 5) == "prof:"
				local short = isProf and L(key:sub(6)) or (QL.SERVICE_BY_KEY[key] and L(QL.SERVICE_BY_KEY[key].label) or key)
				local lit = isProf and known[key:sub(6)] and true or false
				if grid then
					local b = panel.tiles[key]
					if not b then
						b = serviceButton(child, key, 30, short)
						panel.tiles[key] = b
					end
					b:SetSize(TILE_W, TILE_H)
					b.icon:ClearAllPoints()
					b.icon:SetSize(view == "large" and 30 or 26, view == "large" and 30 or 26)
					if view == "large" then
						b.icon:SetPoint("TOP", 0, -5)
						b.caption:ClearAllPoints()
						b.caption:SetPoint("BOTTOM", 0, 16)
						b.caption:SetWidth(TILE_W - 4)
						if b.caption.SetWordWrap then b.caption:SetWordWrap(false) end
						b.caption:SetText(short)
						b.caption:SetTextColor(BRIGHT[1], BRIGHT[2], BRIGHT[3], 1)
						b.caption:Show()
						if not b.dist then
							b.dist = T.Text(b, 10, SOFT)
							b.dist:SetPoint("BOTTOM", 0, 4)
							b.dist:SetJustifyH("CENTER")
						end
						b.dist:Show()
					else
						b.icon:SetPoint("CENTER", 0, 0)
						if b.caption then b.caption:Hide() end
						if b.dist then b.dist:Hide() end
					end
					b:SetActive(lit)
					brighten(b)
					local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", 4 + col * TILE_W, y - row * TILE_H)
					b:SetAlpha(1)
					b:Show()
					part(b)
				else
					local r = panel.rows[key]
					if not r then
						r = makeRow(child, key)
						panel.rows[key] = r
					end
					r:SetSize(PANEL_W - 24, ROW_H)
					r:ClearAllPoints()
					r:SetPoint("TOPLEFT", 0, y - (i - 1) * ROW_H)
					r.name:SetText(short)
					local nc = lit and C.accent or BRIGHT
					r.name:SetTextColor(nc[1], nc[2], nc[3], 1)
					placeCol(r.name, cols, "name", r); placeCol(r.near, cols, "near", r)
					placeCol(r.zone, cols, "zone", r); placeCol(r.dist, cols, "dist", r); placeCol(r.count, cols, "count", r)
					r:SetAlpha(1)
					r:Show()
					part(r)
				end
				if view ~= "small" and not panel.briefs[key] then panel.queue[#panel.queue + 1] = key end
				applyBrief(key)
			end
			if grid then
				y = y - math.ceil(#kept / COLS) * TILE_H - 8
			else
				y = y - #kept * ROW_H - 8
			end
		end
	end
	panel.empty = panel.empty or T.Text(child, 12, SOFT)
	panel.empty:ClearAllPoints()
	panel.empty:SetPoint("TOPLEFT", 12, y - 6)
	panel.empty:SetText(L("Nothing matches."))
	panel.empty:SetShown(shown == 0)
	if shown == 0 then part(panel.empty); y = y - 30 end
	local content = -y + 4
	local viewH = math.min(PANEL_MAX_H - STRIP_H - 8, content)
	panel.scroll:SetSize(PANEL_W - 16, viewH)
	if panel.scroll.SetVerticalScroll then panel.scroll:SetVerticalScroll(0) end
	panel.scroll:SetContentHeight(content)
	panel:SetSize(PANEL_W, STRIP_H + viewH + 8)
	QL.PlaceQuickPanel()
end

-- Under a horizontal bar; beside a vertical one, on the side with more room.
function QL.PlaceQuickPanel()
	if not (panel and bar) then return end
	panel:ClearAllPoints()
	if not QL.QuickBarVertical() then
		panel:SetPoint("TOP", bar, "BOTTOM", 0, -6)
		return
	end
	local left = false
	local ok, cx = pcall(function() return (bar:GetCenter() or 0) * bar:GetEffectiveScale() end)
	local okU, sw = pcall(function() return UIParent:GetWidth() * UIParent:GetEffectiveScale() end)
	if ok and okU and type(cx) == "number" and type(sw) == "number" then left = cx > sw / 2 end
	if left then panel:SetPoint("TOPRIGHT", bar, "TOPLEFT", -6, 0) else panel:SetPoint("TOPLEFT", bar, "TOPRIGHT", 6, 0) end
end

function QL.ToggleQuickPanel()
	if not bar then return end
	if not panel then buildPanel() end
	if panel:IsShown() then panel:Hide() else panel.briefs = {}; panel.query = ""; panel.search:SetText(""); fillPanel(); panel:Show() end
end

-- The bar ---------------------------------------------------------------------------------------------

local function build()
	local T, C = QL.Theme, QL.Theme.HUD
	bar = CreateFrame("Frame", "QuestLineageQuickBar", UIParent)
	bar:SetFrameStrata("DIALOG")
	bar:SetClampedToScreen(true)
	bar:SetMovable(true)
	local SIZE, GAP, GRIP = 30, 2, 12
	bar:SetScale((tonumber(QL.DB().quickBarScale) or 100) / 100)
	local p = QL.DB().quickBarPoint
	if type(p) == "table" and p[1] then
		bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		bar:SetPoint("TOP", UIParent, "TOP", 0, -330)
	end
	bar.bg = T.Fill(bar, { QL.Theme.PanelA(0.88) })
	QL.ApplyQuickBarLook()
	T.Border(bar, C.line)
	-- the Blizzard theme: the game's tooltip frame, at the bar's own opacity
	T.SkinPanel(bar, "panel", { bar.bg }, function() return math.max(0.2, math.min(1, (tonumber(QL.DB().quickBarAlpha) or 88) / 100)) end)
	-- the grip: small dots at the start (two columns of three; turned with the bar)
	bar.dots = {}
	for row = 0, 2 do
		for col = 0, 1 do
			local d = bar:CreateTexture(nil, "ARTWORK")
			d:SetTexture(T.WHITE)
			d:SetSize(2, 2)
			d:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.8)
			bar.dots[#bar.dots + 1] = { tex = d, row = row, col = col }
		end
	end
	bar.pool, bar.buttons = {}, {}
	local more = QL.Theme.IconButton(bar, iconPath("more"), SIZE)
	draggable(more)
	more:SetScript("OnClick", function() QL.ToggleQuickPanel() end)
	local enter, leave = more:GetScript("OnEnter"), more:GetScript("OnLeave")
	more:SetScript("OnEnter", function(self)
		enter(self)
		local tip = QL.Tip()
		if QL.QuickBarVertical() then tip:SetOwner(self, "ANCHOR_SIDE", bar) else tip:SetOwner(self, "ANCHOR_BOTTOM") end
		tip:AddLine(L("More: every trainer, vendor and service"), 1, 1, 1)
		if not QL.DB().quickBarLocked then tip:AddLine(L("Drag: move the bar"), 0.6, 0.6, 0.6) end
		tip:Show()
	end)
	more:SetScript("OnLeave", function(self) leave(self); QL.Tip():Hide() end)
	bar.more = more
	-- the turn button: three squares that glide between a row and a column
	local turn = CreateFrame("Button", nil, bar)
	turn:SetSize(18, 18)
	turn.bg = T.Fill(turn, { 0, 0, 0, 0 })
	turn.sq = {}
	-- a bar with a knob at one end that swings between lying and standing: reads as "turn", and
	-- cannot be mistaken for the three dots of the "more" button
	for i = 1, 2 do
		local s = turn:CreateTexture(nil, "OVERLAY")
		s:SetTexture(T.WHITE)
		if i == 1 then s:SetSize(14, 3) else s:SetSize(5, 5) end
		s:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
		turn.sq[i] = s
	end
	turn.t = QL.QuickBarVertical() and 1 or 0
	turn.goal = turn.t
	turn:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		for _, s in ipairs(self.sq) do s:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1) end
		local tip = QL.Tip()
		if QL.QuickBarVertical() then tip:SetOwner(self, "ANCHOR_SIDE", bar) else tip:SetOwner(self, "ANCHOR_BOTTOM") end
		tip:AddLine(QL.QuickBarVertical() and L("Lay the bar out horizontally") or L("Lay the bar out vertically"), 1, 1, 1)
		tip:Show()
	end)
	turn:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		for _, s in ipairs(self.sq) do s:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1) end
		QL.Tip():Hide()
	end)
	turn:SetScript("OnClick", function() QL.Set("quickBarVertical", not QL.QuickBarVertical()) end)
	turn:SetScript("OnUpdate", function(self, dt)
		if self.t == self.goal then return end
		local d = self.goal - self.t
		if math.abs(d) < 0.02 then self.t = self.goal else self.t = self.t + d * math.min(1, (dt or 0.016) * 14) end
		QL.PlaceTurnSquares()
	end)
	bar.turn = turn
	-- the padlock: a body and a shackle drawn from small squares; the accent while locked
	local lock = CreateFrame("Button", nil, bar)
	lock:SetSize(18, 18)
	lock.bg = T.Fill(lock, { 0, 0, 0, 0 })
	local function part(w, h)
		local s = lock:CreateTexture(nil, "OVERLAY")
		s:SetTexture(T.WHITE)
		s:SetSize(w, h)
		return s
	end
	lock.body = part(10, 7)
	lock.body:SetPoint("CENTER", lock, "CENTER", 0, -3)
	lock.left, lock.right, lock.top = part(2, 5), part(2, 5), part(6, 2)
	lock.parts = { lock.body, lock.left, lock.right, lock.top }
	lock:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		self.hover = true
		QL.PaintQuickLock()
		local tip = QL.Tip()
		if QL.QuickBarVertical() then tip:SetOwner(self, "ANCHOR_SIDE", bar) else tip:SetOwner(self, "ANCHOR_BOTTOM") end
		if QL.DB().quickBarLocked then
			tip:AddLine(L("Unlock the bar"), 1, 1, 1)
			tip:AddLine(L("Locked: it cannot be moved."), 0.6, 0.6, 0.6)
		else
			tip:AddLine(L("Lock the bar in place"), 1, 1, 1)
		end
		tip:Show()
	end)
	lock:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		self.hover = false
		QL.PaintQuickLock()
		QL.Tip():Hide()
	end)
	lock:SetScript("OnClick", function() QL.Set("quickBarLocked", not QL.DB().quickBarLocked) end)
	bar.lock = lock
	QL.PaintQuickLock()
	QL.LayoutQuickBar()
	-- its own place: drag it anywhere
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", startMove)
	bar:SetScript("OnDragStop", stopMove)
	bar:SetShown(QL.DB().quickBar ~= false)
end

-- The padlock: shut and accent-coloured while locked, open (the shackle lifted off one side) while not.
function QL.PaintQuickLock()
	local lock = bar and bar.lock
	if not lock then return end
	local C = QL.Theme.HUD
	local locked = QL.DB().quickBarLocked and true or false
	local c = (locked or lock.hover) and C.accent or C.muted
	for _, p in ipairs(lock.parts) do p:SetVertexColor(c[1], c[2], c[3], 1) end
	local lift = locked and 0 or 2
	lock.left:ClearAllPoints()
	lock.left:SetPoint("BOTTOM", lock.body, "TOP", -2, 0 + lift)
	lock.right:ClearAllPoints()
	lock.right:SetPoint("BOTTOM", lock.body, "TOP", 2, 0 + lift)
	lock.right:SetShown(locked)
	lock.top:ClearAllPoints()
	lock.top:SetPoint("BOTTOM", lock.body, "TOP", 0, 3 + lift)
end

-- The squares of the turn button at the turn's progress t (0 = a row, 1 = a column).
function QL.PlaceTurnSquares()
	local turn = bar and bar.turn
	if not turn then return end
	local a = turn.t * math.pi / 2
	local bar1, knob = turn.sq[1], turn.sq[2]
	bar1:ClearAllPoints()
	bar1:SetPoint("CENTER", turn, "CENTER", 0, 0)
	if bar1.SetRotation then bar1:SetRotation(-a) end
	knob:ClearAllPoints()
	knob:SetPoint("CENTER", turn, "CENTER", 7 * math.cos(a), -7 * math.sin(a))
end

-- The icons the setting asks for, made once per category and shown in order.
local function rebuildIcons()
	for _, b in pairs(bar.pool) do b:Hide() end
	bar.buttons = {}
	for _, key in ipairs(QL.QuickBarKeys()) do
		local b = bar.pool[key]
		if not b then
			b = serviceButton(bar, key, 30)
			bar.pool[key] = b
		end
		b:Show()
		bar.buttons[#bar.buttons + 1] = b
	end
end

-- Size and background opacity (settings quickBarScale, quickBarAlpha).
function QL.ApplyQuickBarLook()
	if not bar then return end
	local a = math.max(0.2, math.min(1, (tonumber(QL.DB().quickBarAlpha) or 88) / 100))
	if bar.bg then bar.bg:SetVertexColor(QL.Theme.PanelA(a)) end
	if QL.Theme.RefreshSkin then QL.Theme.RefreshSkin(bar) end
end

-- Places the grip, icons and turn button in a row or a column (setting quickBarVertical).
function QL.LayoutQuickBar()
	if not bar then return end
	rebuildIcons()
	local SIZE, GAP, GRIP, TURN = 30, 2, 12, 44
	local vertical = QL.QuickBarVertical()
	local count = #bar.buttons + 1
	local run = GRIP + 4 + count * (SIZE + GAP) -- along the bar, up to the turn button
	if vertical then bar:SetSize(SIZE + 8, run + TURN + 4) else bar:SetSize(run + TURN + 4, SIZE + 8) end
	for _, d in ipairs(bar.dots) do
		d.tex:ClearAllPoints()
		if vertical then
			d.tex:SetPoint("TOP", bar, "TOP", (1 - d.row) * 5, -(5 + d.col * 4))
		else
			d.tex:SetPoint("LEFT", bar, "LEFT", 5 + d.col * 4, (1 - d.row) * 5)
		end
	end
	local function put(frame, i)
		frame:ClearAllPoints()
		local off = GRIP + 4 + i * (SIZE + GAP)
		if vertical then frame:SetPoint("TOP", bar, "TOP", 0, -off) else frame:SetPoint("LEFT", bar, "LEFT", off, 0) end
	end
	for i, b in ipairs(bar.buttons) do put(b, i - 1) end
	put(bar.more, #bar.buttons)
	bar.turn:ClearAllPoints()
	bar.lock:ClearAllPoints()
	-- a hairline between the icons (with "more") and the bar's own buttons
	if not bar.sep then
		bar.sep = bar:CreateTexture(nil, "ARTWORK")
		bar.sep:SetTexture(QL.Theme.WHITE)
		bar.sep:SetVertexColor(1, 1, 1, 0.14)
	end
	bar.sep:ClearAllPoints()
	if vertical then
		bar.sep:SetSize(18, 1)
		bar.sep:SetPoint("TOP", bar, "TOP", 0, -run)
	else
		bar.sep:SetSize(1, 18)
		bar.sep:SetPoint("LEFT", bar, "LEFT", run, 0)
	end
	if vertical then
		bar.turn:SetPoint("TOP", bar, "TOP", 0, -(run + 2))
		bar.lock:SetPoint("TOP", bar, "TOP", 0, -(run + 22))
	else
		bar.turn:SetPoint("LEFT", bar, "LEFT", run + 2, 0)
		bar.lock:SetPoint("LEFT", bar, "LEFT", run + 22, 0)
	end
	bar.turn.goal = vertical and 1 or 0
	if not bar.turn.shown then bar.turn.t = bar.turn.goal; bar.turn.shown = true end
	QL.PlaceTurnSquares()
	QL.PlaceQuickPanel()
end

-- Every icon of the bar and the panel again (icon set or theme changed).
function QL.RefreshQuickBarIcons()
	if not bar then return end
	local skinned = QL.Theme.Skinned and QL.Theme.Skinned() or false
	local function each(b, key)
		setIcon(b, key)
		if b.bzHi then b.bzHi:SetShown(skinned) end
	end
	for key, b in pairs(bar.pool) do each(b, key) end
	for key, b in pairs(panel and panel.tiles or {}) do each(b, key); brighten(b) end
	for key, b in pairs(panel and panel.rows or {}) do setIcon(b, key) end
	pcall(QL.RefreshServiceMap)
end
QL.On("THEME_CHANGED", function() if bar then QL.RefreshQuickBarIcons() end end)
-- the language changed: the open "more" panel in it (the bar's own icons say their names in tips)
QL.On("SETTING_CHANGED", function(key)
	if key == "lang" and panel and panel:IsShown() then pcall(fillPanel) end
end)

function QL.ResetQuickBarPosition()
	QL.DB().quickBarPoint = nil
	if bar then
		bar:ClearAllPoints()
		bar:SetPoint("TOP", UIParent, "TOP", 0, -330)
	end
end

function QL.ToggleQuickBar()
	QL.Set("quickBar", QL.DB().quickBar == false)
end

QL.Event("PLAYER_LOGIN", function()
	local ok, err = pcall(build)
	if not ok then QL.Debug("quick bar: " .. tostring(err)) end
end)
QL.On("SETTING_CHANGED", function(key)
	if key == "quickBarLocked" and bar then QL.PaintQuickLock() end
	if key == "quickBarVertical" and bar then
		-- keep the corner where it was while the bar turns
		local left, top = bar:GetLeft(), bar:GetTop()
		QL.LayoutQuickBar()
		if left and top then
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
			local point, _, relPoint, x, y = bar:GetPoint(1)
			QL.DB().quickBarPoint = { point, relPoint, x, y }
		end
	end
	if key == "quickBarIcons" and bar then
		QL.LayoutQuickBar()
		if panel and panel:IsShown() then panel:Hide() end
	end
	if key == "quickBarAlpha" and bar then QL.ApplyQuickBarLook() end
	if key == "quickBarGameIcons" then
		gamePick = {} -- picked again (a client's files can differ between sessions)
		if bar then QL.RefreshQuickBarIcons() end
	end
	if key == "quickBarScale" and bar then
		-- keep the top left corner where it was while the bar grows or shrinks
		local old = bar:GetScale() or 1
		local new = (tonumber(QL.DB().quickBarScale) or 100) / 100
		local left, top = bar:GetLeft(), bar:GetTop()
		bar:SetScale(new)
		if left and top then
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / new, top * old / new)
			local point, _, relPoint, x, y = bar:GetPoint(1)
			QL.DB().quickBarPoint = { point, relPoint, x, y }
		end
	end
	if key == "quickBar" and bar then
		bar:SetShown(QL.DB().quickBar ~= false)
		if panel and QL.DB().quickBar == false then panel:Hide() end
	end
end)

-- The world map: where a "Where?" click points --------------------------------------------------------
-- The chosen NPC gets its category's icon, large, in a pulsing ring with its name; the others of that
-- kind nearby (from the same search, up to 9) small and faint; a click on one points the arrow there.
-- The marks stay while the arrow points at that place and go when it points elsewhere (setting
-- quickBarMap). Test hook QL.serviceMapShown.

local smap = { pins = {} }

local function serviceIcon(key)
	return QL.QuickBarIcon(key)
end

local function mapScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

local function newPin(parent)
	local T = QL.Theme
	local b = CreateFrame("Button", nil, parent)
	b.pulse = b:CreateTexture(nil, "BACKGROUND")
	b.pulse:SetTexture(MEDIA .. "ring")
	b.pulse:SetPoint("CENTER")
	b.back = b:CreateTexture(nil, "BORDER")
	b.back:SetTexture(MEDIA .. "disc")
	b.back:SetPoint("CENTER")
	b.back:SetVertexColor(0.04, 0.05, 0.07, 0.92)
	b.ring = b:CreateTexture(nil, "ARTWORK")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetPoint("CENTER")
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetPoint("CENTER")
	b.name = T.Text(b, 11, T.HUD and T.HUD.text or { 1, 1, 1 }, nil, true)
	b.name:SetPoint("TOP", b, "BOTTOM", 0, -2)
	b.name:SetShadowOffset(1, -1)
	b:SetScript("OnEnter", function(self)
		local e = self.entry
		if not e then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(e.name .. (e.sub and ("  <" .. e.sub .. ">") or ""), 1, 1, 1)
		tip:AddLine(labelOf(smap.key or ""), 0.24, 0.84, 0.78)
		tip:AddLine(QL.DistanceTextYards(e.dist) .. " " .. L("straight line") .. (e.mapName and ("  ·  " .. e.mapName) or ""), 0.75, 0.75, 0.75)
		tip:AddLine(L(self.chosen and "The arrow points here." or "Click: point the arrow here"), 0.6, 0.62, 0.68)
		tip:Show()
	end)
	b:SetScript("OnLeave", function() QL.Tip():Hide() end)
	b:SetScript("OnClick", function(self)
		local e, s = self.entry, QL.serviceMap
		if not e or not s or self.chosen then return end
		local label = labelOf(s.key) .. (e.sub and ("  ·  " .. e.sub) or "")
		QL.SetArrowPlace(e.kind, e.id, { title = e.name, label = label })
		s.index = self.index
		s.target = QL.ArrowTarget and QL.ArrowTarget()
		pcall(QL.RefreshServiceMap)
	end)
	return b
end

local function hidePins(from)
	for i = from or 1, #smap.pins do smap.pins[i]:Hide() end
end

function QL.RefreshServiceMap()
	local o = smap.overlay
	QL.serviceMapShown = 0
	if not o then return end
	local s = QL.serviceMap
	-- only while the arrow still points at the place that was asked for
	if not s or QL.DB().quickBarMap == false or (QL.ArrowTarget and QL.ArrowTarget() ~= s.target) then
		if s and QL.ArrowTarget and QL.ArrowTarget() ~= s.target then QL.serviceMap = nil end
		hidePins(1)
		return
	end
	if not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then hidePins(1); return end
	local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local w, h = o:GetWidth() or 0, o:GetHeight() or 0
	if type(mapID) ~= "number" or w <= 0 then hidePins(1); return end
	local scale = mapScale()
	smap.scale = scale
	smap.key = s.key
	local icon = serviceIcon(s.key)
	local accent = QL.Theme.HUD and QL.Theme.HUD.accent or { 0.24, 0.84, 0.78 }
	local n = 0
	-- the others first, so the chosen one is drawn on top
	local order = {}
	for i = 1, #s.list do if i ~= s.index then order[#order + 1] = i end end
	order[#order + 1] = s.index
	for _, i in ipairs(order) do
		local e = s.list[i]
		local spot = e and e.spot
		if spot then
			local x, y = spot.x, spot.y
			if spot.map ~= mapID then x, y = QL.ProjectToMap(spot.map, spot.x, spot.y, mapID) end
			if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
				n = n + 1
				local b = smap.pins[n]
				if not b then b = newPin(o); smap.pins[n] = b end
				local chosen = i == s.index
				b.entry, b.index, b.chosen = e, i, chosen
				local size = chosen and 22 or 14
				b:SetSize(size + 6, size + 6)
				b.back:SetSize(size * 1.45, size * 1.45)
				b.ring:SetSize(size * 1.6, size * 1.6)
				b.icon:SetSize(size, size)
				setIcon(b, s.key)
				if chosen then
					b.ring:SetVertexColor(accent[1], accent[2], accent[3], 1)
					b.name:SetText(e.name)
					b.name:Show()
				else
					b.ring:SetVertexColor(1, 1, 1, 0.45)
					b.name:Hide()
					b.pulse:Hide()
				end
				b:SetAlpha(chosen and 1 or 0.7)
				b:SetScale(1 / scale)
				b:ClearAllPoints()
				b:SetPoint("CENTER", o, "TOPLEFT", x * w * scale, -y * h * scale)
				b:SetFrameLevel(o:GetFrameLevel() + (chosen and 10 or 1))
				b:Show()
			end
		end
	end
	hidePins(n + 1)
	QL.serviceMapShown = n
end

local function ensureServiceOverlay()
	if smap.overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local o = CreateFrame("Frame", nil, canvas)
	o:SetAllPoints(canvas)
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	-- above the gathering spots, under the route and the quest pins
	o:SetFrameLevel(math.max(1, ((level and level.startLevel) or ((canvas:GetFrameLevel() or 1) + 2100)) - 30))
	smap.overlay = o
	local since, clock = 0, 0
	o:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		since, clock = since + elapsed, clock + elapsed
		-- the chosen pin's ring pulses
		local b = smap.pins[QL.serviceMapShown or 0]
		if b and b:IsShown() and b.chosen then
			local f = (clock * 0.7) % 1
			local size = 22 * (1.6 + 1.4 * f)
			local a = QL.Theme.HUD and QL.Theme.HUD.accent or { 0.24, 0.84, 0.78 }
			b.pulse:SetSize(size, size)
			b.pulse:SetVertexColor(a[1], a[2], a[3], 0.7 * (1 - f))
			b.pulse:Show()
		end
		if since < 0.15 then return end
		since = 0
		if QL.serviceMap and mapScale() ~= smap.scale then pcall(QL.RefreshServiceMap) end
	end)
	o:SetScript("OnSizeChanged", function() pcall(QL.RefreshServiceMap) end)
	if hooksecurefunc and WorldMapFrame.SetMapID then
		hooksecurefunc(WorldMapFrame, "SetMapID", function() pcall(QL.RefreshServiceMap) end)
	end
end

local function hookServiceMap()
	if not WorldMapFrame or smap.hooked then return end
	smap.hooked = true
	WorldMapFrame:HookScript("OnShow", function()
		local ok, err = pcall(ensureServiceOverlay)
		if not ok and QL.Debug then QL.Debug("service map: " .. tostring(err)) end
		pcall(QL.RefreshServiceMap)
	end)
	if WorldMapFrame:IsShown() then pcall(ensureServiceOverlay); pcall(QL.RefreshServiceMap) end
end
QL.Event("PLAYER_LOGIN", function() pcall(hookServiceMap) end)
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hookServiceMap) end end)
QL.On("ARROW_CHANGED", function() if smap.overlay then pcall(QL.RefreshServiceMap) end end)
QL.On("SETTING_CHANGED", function(key) if key == "quickBarMap" then pcall(QL.RefreshServiceMap) end end)
QL.ServiceMapHook = hookServiceMap
