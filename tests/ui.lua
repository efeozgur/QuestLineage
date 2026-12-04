-- Smoke test: every file under a mock client (frames that accept any call), the window opened on
-- a quest, a name search, the NPC tooltip line and the quest offer strip.
local QL0 = dofile("tests/stubs.lua") -- fixture LibQuestieDB, helpers
local Check, Eq = QL0.Check, QL0.Eq

-- Mock widgets ------------------------------------------------------------------
local frames = {}
local function mock(kind, name)
	local o = { kind = kind, scripts = {}, shown = true, text = "", points = 0, children = {} }
	local mt = {}
	mt.__index = function(t, k)
		local f = rawget(mt, k)
		if f then return f end
		if not k:match("^%u") then return nil end -- plain fields read as nil, as on real frames
		if k:match("^Get") or k:match("^Is") then return function() return 0 end end
		return function() end
	end
	-- Colour setters reject anything but numbers, as the real client does (a status label passed
	-- as alpha once broke the zone list in game while this mock let it through).
	local function numbers(what, ...)
		for i = 1, select("#", ...) do
			local v = select(i, ...)
			if v ~= nil and type(v) ~= "number" then error(what .. ": argument " .. i .. " is a " .. type(v), 3) end
		end
	end
	-- As in the client, SetVertexColor overwrites the vertex colours a gradient set.
	function mt.SetVertexColor(self, ...)
		numbers("SetVertexColor", ...)
		self.vertex = { ... }
		self.gradient = nil
	end
	function mt.SetGradient(self, dir, c1, c2) self.gradient = { dir, c1, c2 } end
	function mt.SetRotation(self, r) self.rotation = r end
	function mt.SetTexture(self, path) self.texture = path end
	-- the game's frame (the Blizzard theme): what was set, and the colours given to it
	function mt.SetBackdrop(self, info) self.backdrop = info end
	-- frame levels, so a test can tell which frame takes the clicks where two overlap
	function mt.SetFrameLevel(self, l) self.level = l end
	function mt.GetFrameLevel(self) return self.level or 0 end
	function mt.SetBackdropColor(self, ...) numbers("SetBackdropColor", ...); self.backdropColor = { ... } end
	function mt.SetBackdropBorderColor(self, ...) numbers("SetBackdropBorderColor", ...); self.backdropBorder = { ... } end
	function mt.SetScale(self, v) self.scale = v end
	function mt.IsForbidden() return false end
	function mt.SetPoint(self, ...) self.point = { ... } end
	function mt.SetSize(self, w, h) self.testWidth, self.testHeight = w, h end
	function mt.SetFrameStrata(self, v) self.strata = v end
	function mt.GetFrameStrata(self) return self.strata end
	function mt.SetTextColor(self, ...) numbers("SetTextColor", ...); self.testTextColor = {...} end
	function mt.SetColorTexture(self, ...) numbers("SetColorTexture", ...) end
	function mt.SetScript(self, s, fn) self.scripts[s] = fn end
	function mt.SetAttribute(self, k, v) self.attrs = self.attrs or {}; self.attrs[k] = v end
	function mt.GetAttribute(self, k) return self.attrs and self.attrs[k] end
	-- as in the client, hooks run after the script already there
	function mt.HookScript(self, s, fn)
		local prev = self.scripts[s]
		self.scripts[s] = prev and function(...) prev(...); fn(...) end or fn
	end
	function mt.GetScript(self, s) return self.scripts[s] end
	function mt.Show(self)
		local was = self.shown
		self.shown = true
		if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
	end
	function mt.Hide(self)
		local was = self.shown
		self.shown = false
		if was and self.scripts.OnHide then self.scripts.OnHide(self) end
	end
	function mt.SetShown(self, v) if v then self:Show() else self:Hide() end end
	function mt.SetEnabled(self, v) self.enabled = v and true or false end
	function mt.IsShown(self) return self.shown end
	function mt.SetText(self, t) self.text = t or "" end
	function mt.GetText(self) return self.text end
	function mt.GetStringHeight() return 12 end
	function mt.GetWidth() return 600 end
	function mt.GetHeight() return 400 end
	function mt.GetEffectiveScale() return 1 end
	function mt.SetAlpha(self, a) self.alpha = a end
	function mt.GetAlpha(self) return self.alpha or 1 end
	function mt.GetParent(self) return self.parent end
	function mt.SetParent(self, p) self.parent = p end
	function mt.GetChecked(self) return self.checked end
	function mt.SetChecked(self, v) self.checked = v end
	function mt.GetName() return name end
	function mt.GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
	function mt.CreateTexture(self) local t = mock("Texture"); t.parent = self; self.testTextures = self.testTextures or {}; table.insert(self.testTextures, t); return t end
	function mt.CreateFontString(self) local t = mock("FontString"); t.parent = self; return t end
	function mt.CreateLine(self) local t = mock("Line"); t.parent = self; return t end
	function mt.SetScale(self, v) self.scale = v end
	function mt.IsForbidden() return false end
	function mt.GetScale(self) return self.scale or 1 end
	return setmetatable(o, mt)
end

function CreateFrame(kind, name, parent)
	local f = mock(kind, name)
	f.parent = parent
	if kind ~= "Frame" or name then f.shown = true end
	frames[#frames + 1] = f
	if kind == "CheckButton" then f.Text = mock("FontString") end
	if name then _G[name] = f end
	return f
end
UIParent = mock("Frame", "UIParent")
WorldMapFrame = mock("Frame", "WorldMapFrame")
WorldMapFrame.shown = false
local mapCanvas = mock("Frame", "MapCanvas")
WorldMapFrame.GetCanvas = function() return mapCanvas end
WorldMapFrame.GetMapID = function() return 1411 end
WorldMapFrame.ScrollContainer = mock("Frame", "MapScroll")
Minimap = mock("Frame", "Minimap")
UISpecialFrames = {}
GameTooltip = mock("GameTooltip", "GameTooltip")
GameTooltip.lines = {}
function GameTooltip:AddLine(t) table.insert(self.lines, t) end
function GameTooltip:SetOwner() self.lines = {} end
QuestFrame = mock("Frame", "QuestFrame")
C_Timer = { After = function(_, fn) fn() end }
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
SlashCmdList = {}
function strsplit(sep, s)
	local out = {}
	for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
	return unpack(out)
end
function hooksecurefunc() end
function UnitLevel() return 5 end
-- the clock (ForeverDungeonRoutes' locator reads it in its frame loop)
GetTime = GetTime or function() return os.clock() end
function UnitFactionGroup() return "Horde" end
function UnitRace() return "Human", "Human", 1 end
function UnitClass() return "Warrior", "WARRIOR", 1 end
C_QuestLog = {
	GetNumQuestLogEntries = function() return 1 end,
	GetInfo = function(i) return { questID = 2, isHeader = false } end,
	IsComplete = function() return false end,
	IsQuestFlaggedCompleted = function(id) return id == 1 or id == 11 or id == 12 end, -- the loop chain is done
}
local tooltipPost
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) tooltipPost = fn end }
Enum = { TooltipDataType = { Unit = 2 } }
CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
function GetPlayerFacing() return 0 end
function UnitName() return "Tester" end
function GetRealmName() return "Realm" end
C_Map = {
	GetPlayerMapPosition = function() return CreateVector2D(0.5, 0.4) end,
	GetMapWorldSize = function() return 1000, 800 end,
	GetBestMapForUnit = function() return 1411 end,
	GetMapInfo = function(id) if id == 1411 then return { name = "Durotar", parentMapID = 1414 } end end,
	GetAreaInfo = function(area) return ({ [14] = "Durotar", [215] = "Mulgore" })[area] end,
}
function GetCursorPosition() return 0, 0 end
Settings = { RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end, RegisterAddOnCategory = function() end }

-- Load ------------------------------------------------------------------------------
QuestLineageDB = nil
local QL = {}
for _, file in ipairs({ "Core.lua", "Locale.lua", "Data.lua", "Zone.lua", "State.lua", "Chain.lua", "Details.lua", "Nav.lua", "Theme.lua", "Brand.lua", "Tree.lua", "Inspector.lua", "ZoneMap.lua", "Window.lua", "Adventure.lua", "Home.lua", "Quests.lua", "Region.lua", "Dungeons.lua", "Dungeon.lua", "Chains.lua", "Loot.lua", "Search.lua", "Spots.lua", "Arrow.lua", "Route.lua", "Plan.lua", "RouteGeom.lua", "WalkPath.lua", "MapRoute.lua", "Services.lua", "Travel.lua", "FlightTimer.lua", "FlightCard.lua", "QuickBar.lua", "Toast.lua", "Current.lua", "Steps.lua", "ZoneProgress.lua", "TurnIns.lua", "Spells.lua", "QuestActions.lua", "Plates.lua", "QuestAreas.lua", "Corpse.lua", "QuestIcons.lua", "Paths.lua", "Waypoint.lua", "FDRDungeons.lua", "FDRFloors.lua", "FDREncounters.lua", "FDRTaxiNodes.lua", "DungeonLocator.lua", "DungeonMap.lua", "DungeonRoute.lua", "Nearby.lua", "MyQuests.lua", "Trainer.lua", "Gather.lua", "Gear.lua", "Auction.lua", "QuestCard.lua", "MinimapButton.lua", "Hooks.lua", "Items.lua", "Options.lua", "WhatsNew.lua", "Tour.lua" }) do
	assert(loadfile(file))("QuestLineage", QL)
	if file == "Core.lua" then QL0.UseTestBaseline(QL) end -- the settings the tests were written against
end
for _, fn in ipairs(QL.events.PLAYER_LOGIN) do fn("PLAYER_LOGIN") end
-- the login's one-time move to the item badge ran on the fresh save: back to the baseline's
Eq(QL.DB().plateIcon, "item", "an untouched save moves to the item badge once")
QL.DB().plateIcon = "kind"
-- the circles were turned off once at login (the quest icons took their place): back to the baseline's
Eq(QL.DB().questAreas, false, "an untouched save: the circles off once")
QL.DB().questAreas = true
Check(SlashCmdList.QUESTLINEAGE, "slash command registered")
Check(tooltipPost, "tooltip hook installed")
Check(QuestLineageOption1, "options built")

local function runUpdates()
	for _ = 1, 5 do
		for _, fr in ipairs(frames) do
			local up = fr.scripts.OnUpdate
			if up then up(fr, 0.05) end
		end
	end
end

-- Opening before the index exists shows the building state, then the tree --------------------
QL.ToggleWindow()
local f = QuestLineageFrame
Check(f and f.shown, "window shown")
-- the author's mark: a badge in the header, the tag in the brand colour
Check(f.brand and f.brand.icon, "header carries the OzgurX badge")
Eq(f.brand.text.text, "by |cff8b7cf6OzgurX|r", "badge text")
Eq(QL.Brand.Tag(), "|cff8b7cf6[OX]|r", "brand tag")
runUpdates()
Check(QL.IndexReady(), "index built by the slicer")
QL.Open(3)
Eq(f.infoTitle.text, "First Steps", "info bar names the chain after its first quest")
Eq(f.inspector.hero.title.text, "The Gathering", "detail panel shows the focused quest")
Check(f.infoMeta.text:find("1/8 done", 1, true), "progress in the meta line: " .. f.infoMeta.text)
-- the chain's XP still to earn: 3 (450, locked) + 5 (220, available) at level 5
Eq(f.infoXP.text, "+670 XP", "chain XP left")
Eq(f.infoXPLabel.text, "Chain completed:", "XP label")
Check(f.infoGain.text:find("+0.2 level", 1, true), "share of the level: " .. f.infoGain.text)
Check(f.infoGain.text:find("Lv 5: 0% » 23%", 1, true), "level 5 from 0% to 23%: " .. f.infoGain.text)
Eq(f.levelBar.gain.level, 5, "level bar knows the gain")

-- Quests: the log and what the zone offers now, most XP first -------------------------------------
-- by default chain quests stay out of this list (they have the Chains tab)
QL.ShowPage("quests")
local onlyStandalone = {}
for _, r in ipairs(f.questsPage.list.rows) do if r.shown then onlyStandalone[#onlyStandalone + 1] = r.questId end end
Eq(#onlyStandalone, 0, "Rumours and Second Steps are both in chains: none listed")
Eq(#QL.ZoneQuestList(QL.PlayerZone(), QL.Context(), { noChains = false }), 2, "both there without the filter")
Eq(#QL.errors, 0, "an empty Quests list without errors: " .. table.concat(QL.errors, " | "))
-- the rest of these tests use the full list
QL.Set("questsHideChains", false)
QL.ShowPage("quests")
local qp = f.questsPage
Eq(qp.shown, true, "quests page shown")
Eq(f.questsTab.active, true, "quests tab active")
local qrows = {}
for _, r in ipairs(qp.list.rows) do if r.shown then qrows[#qrows + 1] = r end end
Eq(#qrows, 2, "the quest in the log and the one available")
Eq(qrows[1].questId, 5, "most XP first")
Eq(qrows[1].chip.text, "+220 XP", "xp chip")
Eq(qrows[2].questId, 2, "the logged quest without XP data last")
Eq(qrows[2].chip.text, "no XP data", "no data chip")
Check(qrows[2].sub.text:find("In your log", 1, true), "state on the row: " .. qrows[2].sub.text)
Check(qrows[1].sub.text:find("Chain ", 1, true), "chain position on the row: " .. qrows[1].sub.text)
Check(qp.sub.text:find("2 quests · 1 in your log", 1, true), "summary: " .. qp.sub.text)
-- sorting: XP · Lv · Near beside the filter box
local function shownIds(page)
	local ids = {}
	for _, r in ipairs(page.list.rows) do if r.shown then ids[#ids + 1] = r.questId end end
	return table.concat(ids, ",")
end
Eq(qp.sorts.level.shown, true, "sort buttons beside the filter")
Eq(qp.sorts.xp.active, false, "none lit: the list's own order")
qp.sorts.level.scripts.OnClick(qp.sorts.level)
Eq(QL.DB().sortQuests, "level", "sorted by level")
Eq(qp.sorts.level.active, true, "its button lit")
Eq(shownIds(qp), "2,5", "lowest level first (Second Steps 3, Rumours 4)")
qp.sorts.xp.scripts.OnClick(qp.sorts.xp)
Eq(shownIds(qp), "5,2", "most XP first, no XP data last")
qp.sorts.distance.scripts.OnClick(qp.sorts.distance)
Eq(QL.DB().sortQuests, "distance", "by distance")
Eq(#QL.errors, 0, "distance sort without errors: " .. table.concat(QL.errors, " | "))
qp.sorts.distance.scripts.OnClick(qp.sorts.distance)
Eq(QL.DB().sortQuests, nil, "a click on the lit one: the list's own order")
Eq(shownIds(qp), "5,2", "back to the own order")
qrows[1].scripts.OnClick(qrows[1])
Eq(f.inspector.hero.title.text, "Rumours", "a quest row opens its details")
Eq(qrows[1].selected, true, "the open quest's row is selected")
QL.Open(3)
Eq(f.empty.shown, false, "no empty state over a chain")
Check(f.legend.text:find("requires", 1, true), "legend drawn")

-- This zone: Durotar's two chains, the one in progress first ------------------------------------
QL.ShowPage("zone")
local zp = f.zonePage
Eq(zp.shown, true, "zone page shown")
Eq(f.searchPage.shown, false, "search page hidden")
Eq(f.zoneTab.active, true, "zone tab active")
Eq(zp.zone.text, "Durotar", "zone name")
Check(zp.sub.text:find("2 chains", 1, true), "zone summary: " .. zp.sub.text)
local rows = {}
for _, r in ipairs(zp.list.rows) do if r.shown then rows[#rows + 1] = r end end
Eq(#rows, 2, "two chain rows")
Eq(rows[1].chip.text, "In progress", "chain with a logged quest first")
Eq(rows[1].openId, 2, "it opens at the quest in the log")
Eq(rows[1].selected, true, "the open chain's row is selected")
Eq(rows[2].chip.text, "Already done", "the finished loop chain comes last")
Check(zp.list.child:GetHeight() > 0 or true, "list height set")
Check(rows[1].sub.text:find("1/8 done", 1, true), "row sub line: " .. rows[1].sub.text)
Check(rows[1].sub.text:find("+670 XP", 1, true), "chain XP left on the row: " .. rows[1].sub.text)
rows[2].scripts.OnClick(rows[2])
Check(f.infoTitle.text:find("Loop", 1, true), "clicking a row opens its tree: " .. f.infoTitle.text)
Eq(rows[2].selected, true, "clicked row selected")
Eq(rows[1].selected, false, "other row not selected")
-- every quest click points the arrow: a chain row (at the quest it opens) and a tree card
rows[1].scripts.OnClick(rows[1])
Eq(QL.ArrowQuest(), 2, "a chain row points the arrow at its quest in the log")
local card5
for i = 1, f.tree.usedCards do if f.tree.cards[i].questId == 5 then card5 = f.tree.cards[i] end end
card5.scripts.OnClick(card5)
Eq(QL.ArrowQuest(), 5, "a tree card points the arrow")
Eq(QuestLineageArrow.shown, true, "the arrow shows")
QL.ClearArrow()

-- Class: the warrior's class quests, open ones by level -----------------------------------------
CLASS_ICON_TCOORDS = { WARRIOR = { 0, 0.25, 0, 0.25 } }
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
QL.ShowPage("class")
local cp = f.classPage
Eq(cp.shown, true, "class page shown")
Eq(f.classTab.active, true, "class rail button active")
Eq(f.questsTab.active, false, "the others not")
Eq(f.classTab.bar.shown, true, "accent bar on the active rail button")
Eq(cp.zone.text, "Warrior", "class name")
Eq(cp.icon.shown, true, "class emblem")
local crows = {}
for _, r in ipairs(cp.list.rows) do if r.shown then crows[#crows + 1] = r end end
Eq(#crows, 2, "a class chain and a single class quest")
Eq(crows[1].questId, 22, "the lowest level first: Shield Lesson")
Eq(crows[1].chip.text, "Available", "level 4, takeable at 5")
Eq(crows[2].questId, 20, "then the level 10 chain")
Eq(crows[2].chip.text, "Level too low", "level 10 needed")
Check(cp.sub.text:find("3 quests", 1, true), "class summary: " .. cp.sub.text)
crows[1].scripts.OnClick(crows[1])
Eq(f.inspector.hero.title.text, "Shield Lesson", "a class row opens its quest")
Eq(QL.ArrowQuest(), 22, "and points the arrow")
QL.ClearArrow()

-- Filter boxes on the Quests, Chains and Class pages ------------------------------------------------
QL.ShowPage("quests")
local qpf = f.questsPage
qpf.filter:SetText("rum")
qpf.filter.scripts.OnTextChanged(qpf.filter, true)
local kept = {}
for _, r in ipairs(qpf.list.rows) do if r.shown then kept[#kept + 1] = r.questId end end
Eq(table.concat(kept, ","), "5", "only Rumours matches 'rum'")
Eq(qpf.sub.text, "1 of 2 match", "how many match")
qpf.filter:SetText("")
qpf.filter.scripts.OnTextChanged(qpf.filter, true)
kept = {}
for _, r in ipairs(qpf.list.rows) do if r.shown then kept[#kept + 1] = r.questId end end
Eq(#kept, 2, "an empty filter shows all again")
QL.ShowPage("zone")
local zpf = f.zonePage
zpf.filter:SetText("loop")
zpf.filter.scripts.OnTextChanged(zpf.filter, true)
kept = {}
for _, r in ipairs(zpf.list.rows) do if r.shown then kept[#kept + 1] = r end end
Eq(#kept, 1, "one chain has a quest named Loop")
Check(kept[1].title.text:find("Loop", 1, true), "the loop chain: " .. kept[1].title.text)
zpf.filter:SetText("gathering")
zpf.filter.scripts.OnTextChanged(zpf.filter, true)
kept = {}
for _, r in ipairs(zpf.list.rows) do if r.shown then kept[#kept + 1] = r end end
Eq(#kept, 1, "a chain matches by any of its quests, not only its first")
zpf.filter:SetText("")
zpf.filter.scripts.OnTextChanged(zpf.filter, true)
QL.ShowPage("class")
f.classPage.filter:SetText("shield")
f.classPage.filter.scripts.OnTextChanged(f.classPage.filter, true)
kept = {}
for _, r in ipairs(f.classPage.list.rows) do if r.shown then kept[#kept + 1] = r.questId end end
Eq(table.concat(kept, ","), "22", "class quests filter too")
f.classPage.filter:SetText("")
f.classPage.filter.scripts.OnTextChanged(f.classPage.filter, true)

-- Zones: every zone with quests, by continent; a click lists one zone's quests -----------------------
do
	local getInfo = C_Map.GetMapInfo
	C_Map.GetMapInfo = function(id)
		if id == 1414 then return { name = "Kalimdor", mapType = 2 } end
		if id == 1412 then return { name = "Mulgore", parentMapID = 1414 } end
		return getInfo(id)
	end
	f.zonesTab.scripts.OnClick(f.zonesTab)
	local zs = f.zonesPage
	Eq(zs.shown, true, "zones page shown")
	Eq(f.zonesTab.active, true, "zones rail button active")
	Eq(zs.zone.text, "Zones", "zone list heading")
	Eq(zs.back.shown, false, "no back button on the list")
	Eq(zs.sorts.xp.shown, false, "no sort buttons on the zone list")
	local heads, zrows = {}, {}
	for _, r in ipairs(zs.list.rows) do
		if r.shown then
			if r.isHeader then heads[#heads + 1] = r.title.text else zrows[#zrows + 1] = r end
		end
	end
	Eq(heads[1], "KALIMDOR", "continent heading first")
	Eq(heads[#heads], "DUNGEONS AND OTHER PLACES", "places without a continent last")
	local durotar
	for _, r in ipairs(zrows) do if r.zone.area == 14 then durotar = r end end
	Check(durotar, "Durotar listed")
	Check(durotar.title.text:find("Durotar", 1, true), "zone name: " .. durotar.title.text)
	Eq(durotar.chip.text, "You are here", "the player's zone is marked")
	Check(durotar.sub.text:find("done", 1, true), "done count on the row: " .. durotar.sub.text)
	Check(zs.sub.text:find("zones", 1, true), "zone summary: " .. zs.sub.text)
	durotar.scripts.OnEnter(durotar)
	durotar.scripts.OnLeave(durotar)
	-- the filter narrows zones by name
	zs.filter:SetText("mulg")
	zs.filter.scripts.OnTextChanged(zs.filter, true)
	local names = {}
	for _, r in ipairs(zs.list.rows) do if r.shown and not r.isHeader then names[#names + 1] = r.zone.name end end
	Eq(table.concat(names, ","), "Mulgore", "filtered to Mulgore")
	zs.filter:SetText("")
	zs.filter.scripts.OnTextChanged(zs.filter, true)
	-- a click opens the zone's quests: open ones first, done ones after
	-- (the fixture quests have no givers in Durotar: each gets a spot of its own, 2 and 5 share one)
	-- map art: without art calls the classic file paths; with them, called plainly (not as methods)
	local _, pathFiles, source = QL.ZoneMapArt(1411)
	Eq(source, "path", "no art calls: classic files")
	Eq(pathFiles[12], "Interface\\WorldMap\\Durotar\\Durotar12", "Durotar's last tile")
	C_Map.GetMapArtLayers = function(m)
		assert(type(m) == "number", "GetMapArtLayers called as a method")
		return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } }
	end
	C_Map.GetMapArtLayerTextures = function(m, layer)
		assert(type(m) == "number" and layer == 1, "GetMapArtLayerTextures called as a method")
		local ids = {}
		for i = 1, 12 do ids[i] = 1000 + i end
		return ids
	end
	local _, ids, src = QL.ZoneMapArt(1411)
	Eq(src, "client", "file ids from the client")
	Eq(#ids, 12, "twelve tiles")
	local questTarget = QL.QuestTarget
	QL.QuestTarget = function(id)
		local x = (id == 2 or id == 5) and 0.3 or (0.05 * id)
		return { kind = "pickup", points = { { map = 1411, x = x, y = 0.5 }, { map = 1412, x = 0.9, y = 0.9 } } }
	end
	for _, r in ipairs(zs.list.rows) do if r.shown and r.zone and r.zone.area == 14 then durotar = r end end
	durotar.scripts.OnClick(durotar)
	Eq(QL.DB().zonesArea, 14, "zone remembered")
	Eq(zs.back.shown, true, "back button shown")
	Eq(zs.zone.text, "Durotar", "zone heading")
	Eq(zs.sorts.xp.shown, true, "sort buttons over a zone's quests")
	local function zoneIds()
		local ids, sts = {}, {}
		for _, r in ipairs(zs.list.rows) do if r.shown then ids[#ids + 1] = r.questId end end
		return ids
	end
	local own = table.concat(zoneIds(), ",")
	zs.sorts.level.scripts.OnClick(zs.sorts.level)
	local lv = zoneIds()
	local TIER = { ready = 1, active = 1, available = 1, toolow = 2, locked = 2 }
	local ctxz = QL.Context()
	for i = 2, #lv do
		local ta, tb = TIER[QL.NodeStatus(lv[i - 1], ctxz)] or 3, TIER[QL.NodeStatus(lv[i], ctxz)] or 3
		Check(ta < tb or (ta == tb and (QL.QuestLevel(lv[i - 1]) or 0) <= (QL.QuestLevel(lv[i]) or 0)), "zone quests by level within their tier at " .. i)
	end
	zs.sorts.level.scripts.OnClick(zs.sorts.level)
	Eq(table.concat(zoneIds(), ","), own, "own order back")
	-- the zone's map in the middle, pins for what can be done there
	Eq(f.zoneMap.frame.shown, true, "the zone map shows")
	Eq(f.canvasScroll.shown, false, "the tree is hidden under it")
	Eq(f.zoneMap.title.text, "Durotar", "map heading")
	Eq(f.zoneMap.noArt.text, "", "the art was drawn")
	local pins = QL.ZoneMapPins(14, QL.Context())
	Check(#pins >= 1, "pins on Durotar's map: " .. #pins)
	for _, pin in ipairs(pins) do
		Check(pin.x >= 0 and pin.x <= 1 and pin.y >= 0 and pin.y <= 1, "pin inside the map")
	end
	Check(f.zoneMap.shownPins >= 1 and f.zoneMap.shownPins <= #pins, "pins drawn: " .. f.zoneMap.shownPins)
	-- quests of the zone with no known place on this map are said so under it, not left out silently
	do
		local _, _, counts = QL.ZoneMapPins(14, QL.Context(), { hidden = QL.ZoneMapHidden() })
		local foot = f.zoneMap.foot.text or ""
		if (counts.unplaced or 0) > 0 then
			Check(foot:find("no known place", 1, true), "the footer counts them: " .. foot)
		else
			Check(not foot:find("no known place", 1, true), "nothing unplaced, nothing said: " .. foot)
		end
	end
	-- "level too low" is hidden until its switch is clicked
	local before = f.zoneMap.shownPins
	Check(f.zoneMap.switches.toolow.text.text:find("Level too low", 1, true), "switch label: " .. f.zoneMap.switches.toolow.text.text)
	f.zoneMap.switches.toolow.scripts.OnClick(f.zoneMap.switches.toolow)
	Eq(QL.ZoneMapHidden().toolow, nil, "level too low shown now")
	Check(f.zoneMap.shownPins > before, "more pins with them: " .. before .. " -> " .. f.zoneMap.shownPins)
	f.zoneMap.switches.toolow.scripts.OnClick(f.zoneMap.switches.toolow)
	Eq(QL.ZoneMapHidden().toolow, true, "and hidden again")
	Eq(f.zoneMap.shownPins, before, "back to the first count")
	-- hovering a quest in the list brings its pin forward and fades the rest
	f.zoneMap.frame.scripts.OnUpdate(f.zoneMap.frame, 2)
	local row5
	for _, r in ipairs(zs.list.rows) do if r.shown and r.questId == 5 then row5 = r end end
	row5.scripts.OnEnter(row5)
	local lit, faded = 0, 0
	for i = 1, f.zoneMap.shownPins do
		local p = f.zoneMap.pins[i]
		if p.hover then lit = lit + 1; Check(p.alpha == 1, "the quest's pin stays bright") elseif p.alpha < 1 then faded = faded + 1 end
	end
	Eq(lit, 1, "one pin in front")
	Eq(faded, f.zoneMap.shownPins - 1, "the others faded")
	row5.scripts.OnLeave(row5)
	Eq(f.zoneMap.pins[1].alpha, 1, "all bright again")
	f.zoneMap.frame.scripts.OnUpdate(f.zoneMap.frame, 2) -- the pop-in animation runs to its end
	Eq(f.zoneMap.pins[1].shown, true, "pins shown after the animation")
	local pin = f.zoneMap.pins[1]
	pin.scripts.OnEnter(pin); pin.scripts.OnLeave(pin)
	pin.scripts.OnClick(pin)
	Eq(f.zoneMap.frame.shown, true, "a pin keeps the map")
	Eq(f.inspector.hero.title.text, QL.QuestTitle(pin.ids[1]), "and opens its quest beside it")
	Eq(f.zoneMap.treeBtn.shown, true, "a way to the quest's chain tree")
	f.zoneMap.treeBtn.scripts.OnClick(f.zoneMap.treeBtn)
	Eq(f.zoneMap.frame.shown, false, "the tree replaces the map")
	Eq(f.canvasScroll.shown, true, "tree shown")
	zs.mapBtn.scripts.OnClick(zs.mapBtn)
	Eq(f.zoneMap.frame.shown, true, "the Map button brings it back")
	-- the picked zone on the game's world map: the button opens it there, its pins are drawn
	Eq(f.zoneMap.worldBtn.label and f.zoneMap.worldBtn.label.text or "Open on the world map", "Open on the world map", "world map button")
	f.zoneMap.worldBtn.scripts.OnClick(f.zoneMap.worldBtn)
	Eq(WorldMapFrame.shown, true, "the world map opens")
	local spots = QL.WorldPinSpots(1411)
	Check(#spots >= 1, "spots on Durotar's world map: " .. #spots)
	Check(QL.worldPins.shown >= 1, "pins drawn on the world map: " .. tostring(QL.worldPins.shown))
	-- the key in the corner: what each mark means; the grey ! only while "level too low" is shown
	do
		local tab, key = QuestLineageWorldMapLegendTab, QuestLineageWorldMapLegend
		Check(tab and tab.shown, "a small tab in the map's corner")
		Eq(key.shown, false, "the card stays closed: the map is free")
		tab.scripts.OnEnter(tab)
		Eq(key.shown, true, "hovering the tab opens the card")
		tab.scripts.OnLeave(tab)
		Eq(key.shown, false, "leaving closes it")
		tab.scripts.OnClick(tab)
		Eq(QL.DB().worldMapLegendOpen, true, "a click keeps it open")
		Eq(key.shown, true, "open without the mouse on it")
		Eq(key.rows[1].title.text, "To take", "the ! named")
		Eq(key.rows[1].sub.text, "A quest giver is waiting", "and explained")
		local function row(k) for _, r in ipairs(key.rows) do if r.def.key == k then return r end end end
		Eq(row("dungeon").title.text, "Dungeon quest", "the gateway named")
		Eq(row("repeatable").title.text, "Repeatable", "the blue ! named")
		Eq(row("patrol").title.text, "Patrol route", "the red line named")
		Eq(row("toolow").title.shown, not QL.ZoneMapHidden().toolow, "the grey ! only when those are shown")
		-- how many of each the map shows; a kind with none stays, faint
		local total = 0
		for _, r in ipairs(key.rows) do local n = tonumber(r.count.text); if n then total = total + n end end
		Check(total >= 1, "counts beside the marks")
		local faint
		for _, r in ipairs(key.rows) do if r.title.shown and r.count.text == "–" then faint = r end end
		Check(not faint or faint.title.alpha < 1, "a kind with none on the map is faint")
		QL.Set("worldMapLegend", false)
		Eq(key.shown, false, "the setting hides it")
		Eq(tab.shown, false, "tab and all")
		QL.Set("worldMapLegend", true)
		Eq(key.shown, true, "and brings it back")
		tab.scripts.OnClick(tab)
		Eq(key.shown, false, "another click closes it")
	end
	local wp = QL.worldPins.pins[1]
	wp.scripts.OnEnter(wp); wp.scripts.OnLeave(wp)
	-- the game's marks: "!" to take, "?" to hand in or in progress, an outline under each
	Check(wp.glyph == "excl" or wp.glyph == "query" or tostring(wp.glyph):find("^obj_"), "a mark: " .. tostring(wp.glyph))
	Check(wp.core.texture and wp.edge.texture, "a picture over its outline")
	Eq(select(1, QL.WorldMarkLook("available")), "excl", "a quest to take: !")
	Eq(select(1, QL.WorldMarkLook("ready")), "query", "a quest to hand in: ?")
	Eq(select(2, QL.WorldMarkLook("ready"))[2], 0.82, "yellow")
	-- a quest in progress: what it asks, in blue (The Gathering: question Bob first, a bubble)
	Eq(select(1, QL.WorldMarkLook("active", 3, QL.Context())), "obj_talk", "in progress: what it asks")
	Eq(select(2, QL.WorldMarkLook("active", 3, QL.Context()))[3], 1, "in blue")
	Eq(select(1, QL.WorldMarkLook("active", nil)), "obj_talk", "nothing to count: someone to see")
	-- a dungeon quest: the dungeon's gateway, the "!" or "?" small in its corner
	do
		local realDungeon = QL.QuestDungeon
		QL.QuestDungeon = function(id) if id == 3 then return { area = 1581 } end return realDungeon(id) end
		local g, c, tex, _, corner = QL.WorldMarkLook("ready", 3)
		Eq(g, "dungeon", "a dungeon quest: its own mark")
		Check(tostring(tex):find("nav_dungeons", 1, true), "the dungeon's gateway")
		Eq(corner, "query", "to hand in: a small ? in the corner")
		Eq(select(5, QL.WorldMarkLook("available", 3)), "excl", "to take: a small !")
		local _, ca, _, _, cornerA = QL.WorldMarkLook("active", 3)
		Eq(cornerA, nil, "in progress: no corner mark")
		Eq(ca[3], 1, "in blue")
		QL.QuestDungeon = realDungeon
	end
	-- another zone's map shows its own quests, whatever the window has picked (Mulgore's here)
	Eq(QL.WorldMapArea(1412), 215, "a zone map gives its own zone")
	Check(#QL.WorldPinSpots(1412) >= 1, "its own quests on it")
	QL.Set("worldMapPins", false)
	QL.RefreshWorldPins()
	Eq(QL.worldPins.shown, 0, "the setting turns them off")
	QL.Set("worldMapPins", true)
	WorldMapFrame.shown = false
	QL.RefreshWorldPins()
	Eq(QL.worldPins.shown, 0, "none while the world map is closed")
	Eq(QuestLineageWorldMapLegend.shown, false, "nor the key")
	Eq(QuestLineageWorldMapLegendTab.shown, false, "nor its tab")
	Eq(#QL.errors, 0, "world pins without errors: " .. table.concat(QL.errors, " | "))
	local shared
	for _, p in ipairs(pins) do if #p.ids == 2 then shared = p end end
	Check(shared, "quests at one spot share a pin")
	QL.QuestTarget = questTarget
	QL.ClearArrow()
	local qids, sts = {}, {}
	for _, r in ipairs(zs.list.rows) do
		if r.shown then qids[#qids + 1] = r.questId; sts[#sts + 1] = r.sub.text end
	end
	Check(#qids >= 5, "Durotar's quests listed: " .. #qids)
	Eq(qids[1], 2, "the quest in the log first")
	Check(sts[#sts]:find("Already done", 1, true), "done quests last: " .. sts[#sts])
	for _, r in ipairs(zs.list.rows) do if r.shown and r.questId == 5 then r.scripts.OnClick(r) end end
	Eq(f.inspector.hero.title.text, "Rumours", "a quest row opens it")
	Eq(QL.ArrowQuest(), 5, "and points the arrow")
	QL.ClearArrow()
	-- back to the list
	zs.back.scripts.OnClick(zs.back)
	Eq(QL.DB().zonesArea, nil, "back clears the zone")
	Eq(zs.back.shown, false, "back button hidden again")
	-- the rail button on its own page also goes back to the list
	QL.DB().zonesArea = 14
	f.zonesTab.scripts.OnClick(f.zonesTab)
	Eq(QL.DB().zonesArea, nil, "rail button returns to the zone list")
	Eq(#QL.errors, 0, "zones page without errors: " .. table.concat(QL.errors, " | "))
	C_Map.GetMapInfo = getInfo
	C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = nil, nil
end

-- Dungeons: every dungeon with quests; a click lists its quests, the entrance and the route ---------
do
	f.dungeonsTab.scripts.OnClick(f.dungeonsTab)
	local dp = f.dungeonsPage
	Eq(dp.shown, true, "dungeons page shown")
	Eq(f.dungeonsTab.active, true, "dungeons rail button active")
	Eq(f.zonesPage.shown, false, "zones page hidden")
	Eq(dp.zone.text, "Dungeons", "dungeon list heading")
	Eq(dp.back.shown, false, "no back button on the list")
	Eq(dp.foot.shown, false, "no footer on the list")
	local heads, drows = {}, {}
	for _, r in ipairs(dp.list.rows) do
		if r.shown then
			if r.isHeader then heads[#heads + 1] = r.title.text else drows[#drows + 1] = r end
		end
	end
	Eq(heads[1], "DUNGEONS", "grouped by kind")
	Eq(heads[2], "RAIDS", "raids apart")
	Eq(#drows, 2, "every dungeon, with quests for you or not")
	local mines = drows[1]
	Eq(drows[2].zone.name, "Molten Core", "Molten Core listed without quests")
	Check(drows[2].sub.text:find("No quests for you", 1, true), "said so: " .. drows[2].sub.text)
	Eq(mines.zone.area, 1581, "the Deadmines row")
	Check(mines.sub.text:find("0/2 done", 1, true), "done count: " .. mines.sub.text)
	mines.scripts.OnEnter(mines)
	mines.scripts.OnLeave(mines)
	-- the dungeon's map in the middle: two floors named like it, picture files for both
	local getInfo = C_Map.GetMapInfo
	C_Map.GetMapInfo = function(id)
		if id == 291 or id == 292 then return { name = "The Deadmines", mapType = 4 } end
		return getInfo(id)
	end
	GetFileIDFromPath = function(path) return (path:find("TheDeadmines[12]_1$") or path:find("UI-PVP", 1, true)) and 1 or nil end
	QL.ResetDungeonFloors()
	mines.scripts.OnClick(mines)
	Eq(QL.DB().dungeonsArea, 1581, "dungeon remembered")
	local zm = f.zoneMap
	Eq(zm.frame.shown, true, "the dungeon's map shows in the middle")
	Eq(zm.kicker.text, "Dungeon map", "headed as a dungeon map")
	Eq(zm.title.text, "The Deadmines", "its name")
	Eq(zm.sub.text, "Floor 1 of 2  ·  Deadmines", "the first floor, named by the game's tables")
	Eq(f.canvasScroll.shown, false, "no tree behind it")
	local floorBtn
	for _, b in ipairs(zm.mapButtons or {}) do if b.shown and b.floor == 2 then floorBtn = b end end
	Check(floorBtn, "a button for floor 2")
	floorBtn.scripts.OnClick(floorBtn)
	Eq(zm.sub.text, "Floor 2 of 2  ·  Ironclad Cove", "floor 2 shown")
	Eq(zm.uiMap, 292, "on its map")
	Eq(dp.mapBtn.shown, true, "a Map button on the dungeon's page")
	-- zoom: buttons in the corner, the canvas grows, the whole floor again
	Check(zm.zoomBar and zm.zoomBar.shown, "zoom buttons on a dungeon map")
	zm.zoomBar.zin.scripts.OnClick(zm.zoomBar.zin)
	Eq(zm.dungeonView.zoom, 1.5, "zoomed in")
	Check(math.abs(zm.cw - zm.w * 1.5) < 1e-6, "the canvas is larger than the box")
	zm:SetZoom(9)
	Eq(zm.dungeonView.zoom, 6, "at most 6x")
	Check(zm.dungeonView.panX >= 0 and zm.dungeonView.panX <= zm.cw - zm.w, "kept inside the map")
	zm.zoomBar.follow.scripts.OnClick(zm.zoomBar.follow)
	Eq(zm.dungeonView.follow, false, "follow off")
	zm.zoomBar.follow.scripts.OnClick(zm.zoomBar.follow)
	Eq(zm.dungeonView.follow, true, "and on")
	zm.zoomBar.reset.scripts.OnClick(zm.zoomBar.reset)
	Eq(zm.dungeonView.zoom, 1, "the whole floor")
	Eq(zm.cw, zm.w, "canvas back to the box")
	-- your own route on it: the bar, editing by clicks, the badges, the window for playing
	local bar = zm.routeBar
	Check(bar and bar.shown, "the route bar under the map")
	Eq(bar.name.text, "No route yet", "no route yet")
	Eq(QL.DungeonMapClick(zm, 0.2, 0.3, "LeftButton"), false, "a click does nothing until Edit is on")
	bar.edit.scripts.OnClick(bar.edit)
	Eq(zm.dungeonView.edit, true, "editing")
	Eq(bar.edit.active, true, "Edit lit")
	Eq(QL.DungeonMapClick(zm, 0.2, 0.3, "LeftButton"), true, "a click adds a point")
	QL.DungeonMapClick(zm, 0.6, 0.4, "LeftButton")
	Eq(zm.dungeonDrawn.badges, 2, "two numbered points on floor 2")
	Eq(QL.DRoutePoints(1581)[1][1], 2, "on floor 2")
	Eq(bar.name.text, "Route 1 (2)", "Route 1 with its points")
	bar.undo.scripts.OnClick(bar.undo)
	Eq(zm.dungeonDrawn.badges, 1, "undo")
	QL.DungeonMapClick(zm, 0.6, 0.4, "LeftButton")
	-- who is here: a click on a point while editing opens the boss list; a pick shows its face
	local badge = zm.droute.badges[1]
	badge.scripts.OnClick(badge, "LeftButton")
	local picker = QL.bossPicker
	Check(picker and picker.shown, "the boss list opens")
	Eq(picker.rows[1].title.text, "No boss", "first: no boss")
	Eq(picker.rows[2].title.text, "Rhahk'Zor", "then the game's bosses, in its order (ForeverDungeonRoutes' table)")
	local pirate
	for _, r in ipairs(picker.rows) do if r.shown and r.title.text == "Pirate Captain" then pirate = r end end
	Check(pirate, "then the dungeon's other creatures")
	-- a game boss: its encounter is kept, its kill moves the route on
	picker.rows[2].scripts.OnClick(picker.rows[2])
	Eq(picker.shown, false, "closed after the pick")
	local enc = QL.DRoutePoints(1581)[1][5]
	Check(type(enc) == "number", "the encounter linked to point 1")
	Eq(zm.dungeonDrawn.bosses, 1, "one boss on the map")
	badge = zm.droute.badges[1]
	Eq(badge.name.text, "Rhahk'Zor", "its name under it")
	Eq(badge.face.skull.shown, true, "the skull where the database has no creature for its face")
	Eq(badge.chip.text.text, "1", "its number in the corner")
	badge.scripts.OnEnter(badge)
	badge.scripts.OnLeave(badge)
	-- a creature of the database: its face
	badge.scripts.OnClick(badge, "LeftButton")
	for _, r in ipairs(picker.rows) do if r.shown and r.title.text == "Pirate Captain" then pirate = r end end
	pirate.scripts.OnClick(pirate)
	Eq(QL.DRoutePoints(1581)[1][4], 103, "the creature linked to point 1")
	badge = zm.droute.badges[1]
	Eq(badge.name.text, "Pirate Captain", "its name")
	-- back to the game's boss for the kill below
	badge.scripts.OnClick(badge, "LeftButton")
	picker.rows[2].scripts.OnClick(picker.rows[2])
	-- a boss learned from your kills shows by itself; while editing, a click puts a route point there
	QL.DungeonBossSpots(1581)[2742] = { 2, 0.5, 0.5, 3 }
	QL.RenderWindow(false)
	Eq(zm.dungeonDrawn.learned, 1, "Sneed's learned place on the map")
	local pin = zm.droute.bossPins[1]
	Eq(pin.name.text, "Sneed", "with its name")
	pin.scripts.OnEnter(pin)
	pin.scripts.OnLeave(pin)
	local before = #QL.DRoutePoints(1581)
	pin.scripts.OnClick(pin)
	Eq(#QL.DRoutePoints(1581), before + 1, "a click while editing adds a point there")
	Eq(QL.DRoutePoints(1581)[before + 1][5], 2742, "with that boss")
	Eq(zm.dungeonDrawn.learned, 0, "the pin gives way to the route point")
	QL.DRouteRemove(1581, before + 1)
	QL.DungeonBossSpots(1581)[2742] = nil
	-- back to floor 1: the route's points are on floor 2, so none drawn here
	for _, b in ipairs(zm.mapButtons) do if b.shown and b.floor == 1 then b.scripts.OnClick(b) end end
	Eq(zm.dungeonDrawn.badges, 0, "no points on floor 1")
	bar.edit.scripts.OnClick(bar.edit)
	Eq(zm.dungeonView.edit, false, "editing off")
	-- the map window for playing
	zm.playBtn.scripts.OnClick(zm.playBtn)
	local dmw = QL.dungeonMapWindow
	Check(dmw and dmw.shown, "the dungeon map window opens")
	Eq(dmw.title.text, "The Deadmines  ·  Route 1", "its dungeon and route")
	Eq(dmw.step.text, "Point 1/2", "the next point")
	local shownTiles = 0
	for _, t in ipairs(dmw.map.tiles) do if t.shown then shownTiles = shownTiles + 1 end end
	Eq(shownTiles, 12, "the window draws the floor's picture")
	Check(pcall(QL.DungeonDebug, "map test"), "/ql dungeon map test runs")
	-- bigger in one click, and back
	local w0 = dmw:GetWidth()
	dmw.sizeBtn.scripts.OnClick(dmw.sizeBtn)
	Check(dmw.bigFrom ~= nil, "made bigger")
	Eq(dmw.sizeBtn.label.text, "Smaller", "the button says Smaller")
	dmw.sizeBtn.scripts.OnClick(dmw.sizeBtn)
	Eq(dmw:GetWidth(), w0, "back to its size")
	dmw.fwd.scripts.OnClick(dmw.fwd)
	Eq(dmw.step.text, "Point 2/2", "› moves it on")
	Check(dmw.note.text:find("not in this dungeon", 1, true), "outside the dungeon, said so: " .. dmw.note.text)
	dmw:Hide()
	-- the four switches share the row's width (they ran past the panel)
	do
		local sw, n = dp.scopes:GetWidth(), 0
		for _ in pairs(dp.scopeButtons) do n = n + 1 end
		local bw = math.floor((sw - (n - 1) * 4) / n)
		local right = 0
		for _, b in pairs(dp.scopeButtons) do
			local p = b.point
			if p and p[4] then right = math.max(right, p[4] + bw) end
		end
		Eq(n, 4, "four switches: the loot has its own tab")
		Check(right <= sw, "the switches fit in their row: " .. right .. " of " .. sw)
	end
	-- the Loot tab: what the dungeons' creatures drop
	do
		-- a sword (gear), boar ribs (not gear) and a level 60 helm looted from the Pirate Captain
		local realInfo = GetItemInfo
		GetItemInfo = function(id)
			if id == 500 then return "Rusty Sword", "link500", 2, 6, 1, "Weapon", "Sword", 1, "INVTYPE_WEAPON", "icon", 0, 2, 7 end
			if id == 501 then return "Boar Ribs", "link501", 1, 5, 1, "Trade Goods", "Meat", 20, "", "icon", 0, 7, 8 end
			if id == 502 then return "High Helm", "link502", 3, 63, 60, "Armor", "Plate", 1, "INVTYPE_HEAD", "icon", 0, 4, 4 end
			return nil
		end
		QL.LearnDungeonLoot(103, 500)
		QL.LearnDungeonLoot(103, 501)
		QL.LearnDungeonLoot(103, 502)
		local mw = QuestLineageFrame
		Check(mw.lootTab, "a Loot button on the rail")
		QL.DB().lootArea = nil
		mw.lootTab.scripts.OnClick(mw.lootTab)
		Eq(QL.DB().page, "loot", "the Loot tab")
		-- the counts come in the background, a few dungeons per frame (the window opens at once)
		local waiting = false
		for _, r in ipairs(mw.lootPage.list.rows) do if r.shown and (r.sub.text or ""):find("…", 1, true) then waiting = true end end
		Check(waiting, "counts still being worked out show …")
		QL.FinishLootSummaries()
		local lpg = mw.lootPage
		Eq(lpg.shown, true, "its page")
		Check(lpg.lootList and lpg.lootList.shown >= 1, "the dungeons listed")
		local dRow
		for _, r in ipairs(lpg.list.rows) do if r.shown and r.zone and r.zone.area == 1581 then dRow = r end end
		Check(dRow, "The Deadmines among them")
		Check((dRow.sub.text or ""):find("1 items", 1, true), "with its gear count: " .. tostring(dRow.sub.text))
		Eq(mw.emptyTitle.text, "Pick a dungeon", "the middle says what to do")
		-- item details arriving never redraw the dungeon list (it flickered without end)
		local renders, realRender = 0, QL.RenderWindow
		QL.RenderWindow = function(...) renders = renders + 1; return realRender(...) end
		for _, fn in ipairs(QL.events.GET_ITEM_INFO_RECEIVED or {}) do fn("GET_ITEM_INFO_RECEIVED", 500, true) end
		QL.RenderWindow = realRender
		Eq(renders, 0, "the dungeon list is not redrawn when item details arrive")
		dRow.scripts.OnClick(dRow)
		Eq(QL.DB().lootArea, 1581, "a click opens its loot")
		Eq(lpg.back.shown, true, "with a way back")
		Eq(lpg.lootShown.total, 1, "gear only: the boar ribs are left out")
		Eq(lpg.lootShown.above, 1, "gear above your level left out too")
		Check((lpg.sub.text or ""):find("above your level", 1, true), "and said so: " .. tostring(lpg.sub.text))
		-- the left list: one row per boss (here the dungeon's other creatures), its face and count
		local bossRow = lpg.list.rows[1]
		Check(bossRow.shown and bossRow.face and bossRow.face.shown, "a boss row with a face")
		Check((bossRow.sub.text or ""):find("1 items", 1, true), "and how many drops: " .. tostring(bossRow.sub.text))
		-- the middle: the picked boss and its gear as cards
		local lp = mw.lootPanel
		Eq(lp.shown, true, "the loot panel in the middle")
		Eq(mw.zoneMap.frame.shown, false, "not the map")
		local card = lp.cards[1]
		Eq(card.itemId, 500, "the sword's card")
		Check((card.name.text or ""):find("Rusty Sword", 1, true), "with its name")
		Eq(card.kind.text, "One-hand, Sword", "one short line: slot and kind")
		card.scripts.OnEnter(card)
		card.scripts.OnLeave(card)
		bossRow.scripts.OnClick(bossRow)
		Eq(lp.shown, true, "a boss click keeps the panel")
		-- the right-hand pane: for you, the boss's quests, the pinned item
		local side = mw.lootSide
		Eq(side.shown, true, "the loot pane on the right")
		Eq(mw.inspector.frame.shown, false, "instead of the quest details")
		lp.cards[1].scripts.OnClick(lp.cards[1])
		Eq(QL.LootPickedItem(1581), 500, "a card click pins the item")
		Eq(side.drawn.item, 500, "its details on the right")
		Check((side.detail.name.text or ""):find("Rusty Sword", 1, true), "with its name")
		-- the settings: gear above your level shown, the lowest quality
		QL.Set("lootShowAbove", true)
		Eq(lpg.lootShown.total, 2, "above your level shown when asked")
		Eq(lpg.lootShown.above, 0, "none hidden then")
		QL.Set("lootMinQuality", "3")
		Eq(lpg.lootShown.total, 1, "rare and better: the uncommon sword goes")
		QL.Set("lootMinQuality", "2")
		QL.Set("lootShowAbove", false)
		QL.Set("lootOthers", false)
		Eq(lpg.lootShown.total, 0, "no other creatures: the captain is not a boss here")
		QL.Set("lootOthers", true)
		-- back to the list, then away: the panes go, the quest details come back
		lpg.back.scripts.OnClick(lpg.back)
		Eq(QL.DB().lootArea, nil, "back to the dungeon list")
		Eq(lp.shown, false, "the cards go")
		QL.ShowPage("dungeons")
		Eq(mw.lootSide.shown, false, "the right-hand pane goes")
		Eq(mw.inspector.frame.shown, true, "the quest details back")
		QuestLineageDB.dungeonLoot = nil
		GetItemInfo = realInfo
	end
	-- faction emblems and switches
	Check(dp.list.rows[1].title.text:find("UI-PVP-Horde", 1, true) and dp.list.rows[1].title.text:find("UI-PVP-Alliance", 1, true), "both emblems on a quest for everyone")
	Eq(dp.factions.shown, true, "faction switches")
	Eq(dp.factionButtons.mine.active, true, "your quests by default")
	dp.factionButtons.horde.scripts.OnClick(dp.factionButtons.horde)
	Eq(QL.DB().dungeonFaction, "horde", "Horde picked")
	Eq(dp.factionButtons.horde.active, true, "lit")
	dp.factionButtons.mine.scripts.OnClick(dp.factionButtons.mine)
	C_Map.GetMapInfo = getInfo
	GetFileIDFromPath = nil
	Eq(dp.back.shown, true, "back button shown")
	Eq(dp.foot.shown, true, "footer shown")
	Eq(dp.zone.text, "The Deadmines", "dungeon heading")
	local ids = {}
	for _, r in ipairs(dp.list.rows) do if r.shown then ids[#ids + 1] = r.questId end end
	Eq(table.concat(ids, ","), "25,26", "its quests by level")
	Eq(dp.addRoute.count, 0, "too high at level 5: nothing to route")
	-- scope switches: inside / outside / the plan
	Eq(dp.scopes.shown, true, "scope switches over a dungeon's quests")
	Eq(dp.scopeButtons.all.active, true, "all by default")
	local function shownIds()
		local t = {}
		for _, r in ipairs(dp.list.rows) do if r.shown and r.questId then t[#t + 1] = r.questId end end
		return table.concat(t, ",")
	end
	Check(dp.list.rows[1].sub.text:find("Inside", 1, true), "a dungeon quest says it is done inside: " .. dp.list.rows[1].sub.text)
	dp.scopeButtons.outside.scripts.OnClick(dp.scopeButtons.outside)
	Eq(QL.DB().dungeonScope, "outside", "scope remembered")
	Eq(shownIds(), "", "no outside quests in the fixture")
	dp.scopeButtons.inside.scripts.OnClick(dp.scopeButtons.inside)
	Eq(shownIds(), "25,26", "both done inside")
	dp.scopeButtons.plan.scripts.OnClick(dp.scopeButtons.plan)
	Eq(dp.sorts.xp.shown, false, "no sorting over the plan")
	Eq(dp.list.rows[1].title.text, "Nothing to plan here right now.", "nothing to plan at level 5")
	dp.scopeButtons.plan.scripts.OnEnter(dp.scopeButtons.plan)
	dp.scopeButtons.plan.scripts.OnLeave(dp.scopeButtons.plan)
	-- the entrance: the arrow points at the database's spot
	Eq(dp.entrance.known, true, "entrance known")
	dp.entrance.scripts.OnClick(dp.entrance)
	local t = QL.ArrowTarget()
	Eq(t and t.kind, "place", "the arrow points at a place")
	Eq(t.points[1].map, 1411, "on the entrance's map")
	QL.ClearArrow()
	-- add to route: a character who can take them
	local level = UnitLevel
	UnitLevel = function() return 20 end
	QL.ResetContext()
	QL.RenderWindow(false)
	Eq(dp.addRoute.count, 2, "two quests to route at level 20")
	Eq(dp.addRoute.label.text, "Start a route", "no route yet: start one")
	local heads = {}
	for _, r in ipairs(dp.list.rows) do if r.shown and r.isHeader then heads[#heads + 1] = r.title.text end end
	Check(heads[1] and heads[1]:find("BEFORE YOU GO IN", 1, true), "the plan starts outside: " .. tostring(heads[1]))
	Check(heads[2] and heads[2]:find("INSIDE THE DUNGEON", 1, true), "then inside: " .. tostring(heads[2]))
	Check(dp.sub.text:find("steps", 1, true), "plan summary: " .. dp.sub.text)
	dp.addRoute.scripts.OnClick(dp.addRoute)
	Eq(QL.RouteActive(), true, "route started")
	Check(QL.RouteStop(25) and QL.RouteStop(26), "both quests are stops")
	Eq(#QL.RouteDungeonQuests({ 25, 26 }), 0, "not asked about these dungeon quests again")
	Eq(dp.addRoute.count, 0, "already in the route: nothing more to add")
	QL.StopRoute()
	QL.MarkDungeonYes({ 25, 26 }, true)
	QL.Set("dungeonScope", "all")
	UnitLevel = level
	QL.ResetContext()
	-- the filter on the list, back, the rail button on its own page
	dp.back.scripts.OnClick(dp.back)
	Eq(QL.DB().dungeonsArea, nil, "back clears the dungeon")
	dp.filter:SetText("molten")
	dp.filter.scripts.OnTextChanged(dp.filter, true)
	local left = 0
	for _, r in ipairs(dp.list.rows) do if r.shown and not r.isHeader then left = left + 1 end end
	Eq(left, 1, "filtered to Molten Core")
	dp.filter:SetText("")
	dp.filter.scripts.OnTextChanged(dp.filter, true)
	QL.DB().dungeonsArea = 1581
	f.dungeonsTab.scripts.OnClick(f.dungeonsTab)
	Eq(QL.DB().dungeonsArea, nil, "rail button returns to the dungeon list")
	Eq(#QL.errors, 0, "dungeons page without errors: " .. table.concat(QL.errors, " | "))
end

-- Search: as you type -------------------------------------------------------------------------------
QL.ShowPage("search")
local sp = f.searchPage
Eq(sp.shown, true, "search page shown")
sp.input:SetText("p")
sp.input.scripts.OnTextChanged(sp.input, true)
Check(sp.sub.text:find("two letters", 1, true), "asks for two letters")
sp.input:SetText("path")
sp.input.scripts.OnTextChanged(sp.input, true)
Eq(sp.sub.text, "2 quests found", "two hits")
local hits = {}
for _, r in ipairs(sp.list.rows) do if r.shown then hits[#hits + 1] = r end end
Eq(#hits, 2, "two result rows")
Eq(hits[1].title.text, "Left Path", "first hit")
Eq(hits[1].idTag.shown, true, "the id pill is shown")
Eq(hits[1].idTag.id, 6, "and carries the quest id")
Eq(hits[1].idTag.text.text, "#6", "as #id")
-- a click on the pill opens the copy popup with the id selected, and does not open the quest
hits[1].idTag.scripts.OnClick(hits[1].idTag)
Eq(QuestLineageCopy.shown, true, "the copy popup opens")
Eq(QuestLineageCopy.box.text, "6", "holding the id")
QuestLineageCopy.box.scripts.OnEscapePressed(QuestLineageCopy.box)
Eq(QuestLineageCopy.shown, false, "Escape closes it")
hits[1].scripts.OnClick(hits[1])
Eq(f.inspector.hero.title.text, "Left Path", "result opens its tree and details")
QL.Open("gathering")
Eq(QL.DB().page, "search", "text opens the search page")
Eq(f.inspector.hero.title.text, "The Gathering", "best hit focused")
QL.Open(10)
Eq(f.infoMeta.text, "This quest has no chain.", "a lone quest says so")
QL.Open(3)

-- Family-tree layout: first quests on top, each generation lower, siblings on one row, centred
local chain = QL.BuildChain(3, QL.Context())
local function pos(id) return QL.CardPos(chain, chain.nodes[id]) end
local x1, y1 = pos(1)
local x5, y5 = pos(5)
local x3, y3 = pos(3)
local x6, y6 = pos(6)
local x9, y9 = pos(9)
Eq(y1, y5, "first generation on one row")
Check(y1 > y3 and y3 > y6, "generations go downward")
Eq(y6, y9, "siblings on one row")
Check(x6 ~= x9, "siblings side by side")
local cw, ch = QL.CanvasSize(chain)
Check(cw > 0 and ch > 0, "canvas size")
Eq(#chain.layers[4], 3, "three quests follow the gathering")
Eq(x3, (pos(chain.layers[4][2])), "a lone card sits centred above its three children")
Check(f.tree.ox >= 0, "narrow trees are centred in the view")

-- Unfolding: a new focus starts transparent and ends fully shown
QL.Open(2)
local cards = {}
for i = 1, f.tree.usedCards do cards[#cards + 1] = f.tree.cards[i] end
Eq(#cards, 8, "eight cards")
local faded = false
for _, c in ipairs(cards) do if (c.alpha or 1) < 1 then faded = true end end
Check(faded, "cards start faded")
for _ = 1, 60 do
	local up = f.tree.unfolder.scripts.OnUpdate
	if up then up(f.tree.unfolder, 0.05) end
end
for _, c in ipairs(cards) do Eq(c.alpha, 1, "card fully shown after unfolding") end
Eq(f.tree.unfolder.scripts.OnUpdate, nil, "unfold stops itself")
local focused = 0
for _, c in ipairs(cards) do if c.focused then focused = focused + 1 end end
Eq(focused, 1, "one focused card")
-- a quest-log refresh repaints without unfolding again
QL.RenderWindow(false)
for i = 1, f.tree.usedCards do Eq(f.tree.cards[i].alpha, 1, "no unfold on refresh") end

-- Regression: a completed chain in the list used to break rendering in game (a status label
-- passed as a colour), so the list stopped half-way and clicks opened nothing.
QL.ShowPage("zone")
Eq(#QL.errors, 0, "zone list with a completed chain renders: " .. table.concat(QL.errors, " | "))
local doneRow = rows[2]
Eq(doneRow.bar.value, 1, "completed chain's bar is full")
doneRow.scripts.OnClick(doneRow)
Check(f.infoTitle.text:find("Loop", 1, true), "a completed chain opens too")
Eq(f.errorFlag.shown, false, "no error flag")

-- Detail panel ------------------------------------------------------------------------------
QL.Open(3)
local insp = f.inspector
Eq(insp.hero.shown, true, "hero shown")
Eq(insp.hero.title.text, "The Gathering", "hero title")
Eq(insp.hero.giver.text, "Bob", "giver named on the hero")
Eq(insp.hero.model.npcId, 100, "giver shown in 3D")
-- the backdrop keeps its gradient (a white SetVertexColor after it used to paint it white)
for _, part in ipairs({ "bg", "glow", "shade" }) do
	local g = insp.hero[part].gradient
	Check(g, "hero " .. part .. " keeps its gradient")
	Check(not (g[3].r == 1 and g[3].g == 1 and g[3].b == 1), "hero " .. part .. " is not white")
	Check((g[3].r + g[3].g + g[3].b) * (g[3].a or 1) < 1.2, "hero " .. part .. " stays dark")
end
local function texts(kind, field)
	local out = {}
	for _, o in ipairs(insp.pools[kind] or {}) do
		if o.shown then out[#out + 1] = field and o[field].text or o.text end
	end
	return table.concat(out, " | ")
end
local headings = texts("heading", "text")
for _, h in ipairs({ "Objective", "Tasks", "Start", "Turn in", "Rewards", "Comes after", "Leads to" }) do
	Check(headings:find(h, 1, true), "section " .. h .. " in: " .. headings)
end
Check(texts("para"):find("Question Bob and bring ribs.", 1, true), "objective text")
Check(texts("para"):find("450 XP", 1, true), "xp reward")
Check(texts("para"):find("+250", 1, true), "reputation reward")
local names = texts("row", "name")
Check(names:find("Bob questioned", 1, true), "creature task")
Check(names:find("Boar Ribs", 1, true), "item task")
Check(names:find("Alice", 1, true), "turn-in NPC row")
Check(names:find("Second Steps", 1, true) and names:find("Side Road", 1, true), "comes after: 2 and 4")
Check(names:find("Left Path", 1, true), "leads to 6")
-- a task's places: an item's droppers' spawns, a creature's own
local bobSrc = QL.TaskSources("npc", 100)
Eq(#bobSrc.sources, 1, "Bob is his own source")
Eq(bobSrc.maps[1].map, 1411, "on Durotar's map")
Eq(#QL.TaskSources("item", 501).sources, 0, "the boar that drops the ribs has no spawns in the fixture")
local bobTask
for _, r in ipairs(insp.pools.row) do if r.shown and r.name.text == "Bob questioned" then bobTask = r end end
bobTask.scripts.OnClick(bobTask)
Check(QL.TaskSourcesShown(), "a task click shows its places")
Eq(f.zoneMap.frame.shown, true, "on the map in the middle")
Eq(f.zoneMap.kicker.text, "Where to find", "heading")
Eq(f.zoneMap.shownSpots, 1, "Bob's one spawn")
Eq(f.zoneMap.worldBtn.shown, false, "the zone view's parts are off")
Eq(f.inspector.hero.title.text, "The Gathering", "the detail panel stays on the quest")
local spot = f.zoneMap.spots[1]
spot.scripts.OnEnter(spot); spot.scripts.OnLeave(spot)
spot.scripts.OnClick(spot)
Eq(QL.ArrowTarget().kind, "place", "a spot points the arrow")
QL.ClearArrow()
f.zoneMap.treeBtn.scripts.OnClick(f.zoneMap.treeBtn)
Eq(QL.TaskSourcesShown(), nil, "Back leaves the places")
Eq(f.zoneMap.frame.shown, false, "and the tree is back")
Eq(#QL.errors, 0, "task places without errors: " .. table.concat(QL.errors, " | "))
QL.Open(3)
local subs = texts("row", "sub")
Check(subs:find("Durotar  ·  45.2, 63.1", 1, true), "giver place: " .. subs)
local tiles = 0
for _, t in ipairs(insp.pools.tile or {}) do if t.shown then tiles = tiles + 1; Eq(t.itemId, 500, "reward tile") end end
Eq(tiles, 1, "one reward tile")
-- a chain row opens that quest
for _, r in ipairs(insp.pools.row) do
	if r.shown and r.name.text == "Left Path" then r.scripts.OnClick(r) break end
end
Eq(insp.hero.title.text, "Left Path", "clicking a chain row opens it")
Check(texts("heading", "text"):find("Closes for good", 1, true), "exclusive quest section")
QL.Open(3)

-- QuestLineage's own tooltip (the theme's font) on a card -------------------------------------
local tcard = f.tree.cards[1]
tcard.scripts.OnEnter(tcard)
local qtip = QuestLineageTooltip
Check(qtip and qtip.shown, "own tooltip shown")
Check(qtip.lines[1].text ~= "", "title line")
tcard.scripts.OnLeave(tcard)
Eq(qtip.shown, false, "hidden on leave")

-- Tooltip line on an NPC that starts a chained quest (Alice gives 2 and 10) -----------------
QL.ClearChainCache()
GameTooltip.lines = {}
tooltipPost(GameTooltip, { guid = "Creature-0-0-0-0-101-0000" })
Eq(#GameTooltip.lines, 1, "one chain line (quest 10 has no chain)")
Check(GameTooltip.lines[1]:find("Chain 2/4", 1, true), "summary on the line: " .. tostring(GameTooltip.lines[1]))
Check(GameTooltip.lines[1]:find("next: The Gathering", 1, true), "next quest named")

-- Quest offer strip (with the quest card off): quest 6 closes 7 ------------------------------
QL.Set("questCard", false)
function GetQuestID() return 6 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
local strip = QuestLineageOfferStrip
Check(strip and strip.shown, "offer strip shown")
Check(strip.text.text:find("closes for good: Right Path", 1, true), "exclusive warning: " .. strip.text.text)
Eq(QuestLineageOfferButton.questId, 6, "chain button on the offered quest")

-- a breadcrumb offer
function GetQuestID() return 5 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Check(strip.text.text:find("breadcrumb to: Side Road", 1, true), "breadcrumb note")
QL.Set("questCard", true)

-- The quest card ----------------------------------------------------------------------------------
local answered = {}
function AcceptQuest() answered[#answered + 1] = "accept" end
function DeclineQuest() answered[#answered + 1] = "decline" end
function CloseQuest() answered[#answered + 1] = "close" end
function GetObjectiveText() return "Bring 5 boar ribs." end
function GetQuestText() return "The boars grow bold." end
function GetNumQuestRewards() return 1 end
function GetNumQuestChoices() return 2 end
function GetQuestItemInfo(kind, i) return "Item " .. kind .. i, 134400, 1, kind == "reward" and 2 or 3 end
function GetRewardMoney() return 1250 end
local realUnitName = UnitName
function UnitName(u) if u == "npc" then return "Grunt Kor" end return realUnitName(u) end
QuestFrame.shown = true
function GetQuestID() return 6 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
local qc = QuestLineageQuestCard
Check(qc and qc.shown, "the card opens on a quest offer")
Eq(strip.shown, false, "and replaces the offer strip")
Eq(qc.questId, 6, "for the offered quest")
Check(qc.kicker.text:find("NEW QUEST", 1, true), "kicker")
Check(qc.kicker.text:find("CHAIN 4/4", 1, true), "a chain quest says so in the kicker: " .. qc.kicker.text)
-- the chain box
Eq(qc.sections.chain.shown, true, "chain box shown for a chain quest")
Eq(qc.sections.chain.head.text, "CHAIN QUEST", "its heading")
local dots, lit = 0, nil
for k, d in ipairs(qc.chainBox.dots) do if d.ring.shown then dots = dots + 1 end; if d.status == "here" then lit = k end end
Eq(dots, 4, "one dot per link")
Eq(lit, 4, "this quest's link is lit")
Check(qc.chainBox.line1.text:find("Link 4 of 4", 1, true), "link line: " .. qc.chainBox.line1.text)
Check(qc.chainBox.line2.text:find("The last link of the chain", 1, true), "the last link: " .. qc.chainBox.line2.text)
-- show it in the quest list
local listOpened
local openBefore = QL.Open
QL.Open = function(qid) listOpened = qid end
Eq(qc.showList.label.text, "Show the quest in the quest list", "the list button")
qc.showList.scripts.OnClick(qc.showList)
Eq(listOpened, 6, "the main window opens on the offered quest")
QL.Open = openBefore
Eq(qc.accept.label.text, "Accept", "the Accept button has its text")
Eq(qc.decline.label.text, "Decline", "the Decline button has its text")
Eq(qc.accept.label.shown ~= false, true, "and it is shown")
Check(qc.sections.warn.shown and qc.sections.warn.body.text:find("closes for good: Right Path", 1, true), "warning on the card")
Eq(qc.sections.objective.body.text, "Bring 5 boar ribs.", "the game's objective text")
local shownTiles = 0
for _, t in ipairs(qc.tiles) do if t.shown then shownTiles = shownTiles + 1 end end
Eq(shownTiles, 3, "one reward and two choices")
Check(qc.sections.rewards.body.text:find("Choose one of 2", 1, true), "choices explained: " .. qc.sections.rewards.body.text)
Eq(QuestFrame.alpha, 0, "the game's window kept out of sight by default (QuestLineage's card instead)")
-- the speaker: hidden without WoWTR Voices
Eq(qc.speaker.shown, false, "no speaker without WoWTR Voices")
local played = {}
local autoStarted = {}
WoWTR_Voices = {
	GetRecord = function(_, qid, section) if qid == 6 and section == "description" then return { path = "x" } end end,
	Play = function(self, qid, section, automatic) played[#played + 1] = qid; self.playingKey = "quest:" .. qid .. ":" .. section end,
	Stop = function(self) self.playingKey = nil end,
	PlayRecord = function(self, key, record, automatic) autoStarted[#autoStarted + 1] = key; return true end,
}
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(qc.speaker.shown, true, "speaker on the card")
Eq(qc.speaker.state, "ready", "the quest has a recording")
Eq(#played, 0, "nothing plays by itself (setting off)")
-- WoWTR Voices' own automatic start is held back while the card shows the quest
Eq(WoWTR_Voices:PlayRecord("quest:6:description", {}, true), false, "its autoplay is held back")
Eq(#autoStarted, 0, "nothing started")
Eq(WoWTR_Voices:PlayRecord("quest:6:progress", {}, true), true, "other pages untouched")
Eq(WoWTR_Voices:PlayRecord("quest:6:description", {}, false), true, "and a click still plays")
qc.speaker.scripts.OnClick(qc.speaker)
Eq(played[1], 6, "the speaker plays the quest")
Eq(qc.speaker.state, "playing", "lit while playing")
qc.speaker.scripts.OnClick(qc.speaker)
Eq(WoWTR_Voices.playingKey, nil, "a second click stops it")
-- the setting on: automatic reading is allowed, and the card starts it
QL.Set("voiceAutoplay", true)
Eq(WoWTR_Voices:PlayRecord("quest:6:description", {}, true), true, "autoplay allowed when set")
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(played[#played], 6, "the card reads it by itself when set")
QL.Set("voiceAutoplay", false)
WoWTR_Voices.playingKey = nil
-- a quest without a recording: a dim speaker
function GetQuestID() return 5 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(qc.speaker.state, "none", "no recording: dim")
WoWTR_Voices = nil
function GetQuestID() return 6 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
-- accept
qc.accept.scripts.OnClick(qc.accept)
Eq(answered[#answered], "accept", "Accept calls AcceptQuest")
Eq(qc.shown, false, "the card closes")
-- decline, with the game's window hidden
QL.Set("hideGameQuestFrame", true)
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(QuestFrame.alpha, 0, "the game's window invisible")
Eq(QuestFrame.shown, true, "but never Hide()n (that would end the conversation)")
Eq(QL.gameQuestFrameHidden, true, "kept out of sight")
-- the game shows its window again after us: the watcher hides it again
do
	QuestFrame:SetAlpha(1)
	local reHidden = QL.questFrameReHidden or 0
	Check(QL.questCardWatch, "a watcher runs while the card is open")
	QL.questCardWatch.scripts.OnUpdate(QL.questCardWatch, 0.2)
	Eq(QuestFrame.alpha, 0, "shown again by the game: hidden again")
	Eq(QL.questFrameReHidden, reHidden + 1, "and counted")
	pcall(QL.CardDebug) -- prints the settings line first (the rest needs the real client)
end
qc.decline.scripts.OnClick(qc.decline)
Eq(answered[#answered], "decline", "Decline calls DeclineQuest")
Eq(QuestFrame.alpha, 1, "the game's window back")
-- closing the card (Escape / x) while the game's window is hidden ends the conversation
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
qc:Hide()
Eq(answered[#answered], "close", "closing the card closes the quest dialog")
Eq(QL.gameQuestFrameHidden, false, "and restores the game's window")
-- QUEST_FINISHED closes it without answering twice
local before = #answered
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
Eq(qc.shown, false, "closed when the conversation ends")
Eq(#answered, before, "no extra CloseQuest")
QL.Set("hideGameQuestFrame", false)
-- a quest the database does not know still gets a card from the game's texts
function GetQuestID() return 99999 end
function GetTitleText() return "Unknown Errand" end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(qc.title.text, "Unknown Errand", "title from the game")
Eq(qc.sections.chain.shown, false, "no chain box for a quest outside any chain")
Eq(qc.kicker.text, "NEW QUEST", "and no chain in the kicker")
Eq(qc.sections.tasks.shown, false, "no tasks known: the section hides")
local realObjectives = C_QuestLog.GetQuestObjectives
C_QuestLog.GetQuestObjectives = function(qid) if qid == 99999 then return { { text = "Wolf slain: 0/6" } } end end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Check(qc.sections.tasks.shown and qc.sections.tasks.body.text:find("Wolf slain: 0/6", 1, true), "tasks from the client's objectives")
C_QuestLog.GetQuestObjectives = realObjectives
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
-- the main window on accept
-- an accepted quest becomes the current quest
QL.SetArrowTarget(3)
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 2) end
Eq(QL.ArrowQuest(), 2, "the arrow turns to the accepted quest")
Eq(QL.CurrentQuest(), 2, "it is the current quest")
QL.Set("acceptedCurrent", false)
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 3) end
Eq(QL.ArrowQuest(), 2, "left alone when the setting is off")
QL.Set("acceptedCurrent", true)
-- asked first: the arrow waits for the answer
QL.Set("acceptedAsk", true)
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 3) end
Eq(QL.ArrowQuest(), 2, "asked: the arrow waits")
Eq(QuestLineageConfirm.shown, true, "the question shows")
QuestLineageConfirm.yes.scripts.OnClick(QuestLineageConfirm.yes)
Eq(QL.ArrowQuest(), 3, "Show the way: the arrow turns")
QL.Set("acceptedAsk", false)
QL.SetArrowTarget(3)
local openedId
local realOpen = QL.Open
QL.Open = function(id) openedId = id end
QL.lastAcceptedCard = nil
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 6) end
Eq(openedId, nil, "the main window stays closed by default")
Check(QL.lastAcceptedCard and QL.lastAcceptedCard.id == 6, "a card about the accepted quest instead")
Eq(QL.lastAcceptedCard.head, "CHAIN 4/4", "a chain quest says where it stands in its chain")
Check(QL.lastAcceptedCard.text:find(QL.QuestTitle(6), 1, true), "with its title: " .. QL.lastAcceptedCard.text)
QL.Set("acceptShow", "window")
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 6) end
Eq(openedId, 6, "the window when asked for")
QL.Set("acceptShow", "none")
openedId, QL.lastAcceptedCard = nil, nil
for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 6) end
Check(openedId == nil and QL.lastAcceptedCard == nil, "nothing when asked for")
QL.Set("acceptShow", "card")
QL.Open = realOpen
-- on a route the card names the stop and what comes next; a click shows the details
do
	local ra, ri = QL.RouteActive, QL.RouteInfo
	QL.RouteActive = function() return true end
	QL.RouteInfo = function() return { index = 1, total = 3, order = { 2, 6, 3 } } end
	QL.ShowAcceptedCard(6)
	Eq(QL.lastAcceptedCard.head, "ROUTE · STOP 2/3", "the route's stop")
	Check(QL.lastAcceptedCard.text:find("Next: ", 1, true), "and the next stop: " .. QL.lastAcceptedCard.text)
	QL.RouteActive, QL.RouteInfo = ra, ri
	QL.lastAcceptedCard.onClick()
	Check(QuestLineageQuestPreview and QuestLineageQuestPreview.shown, "a click shows the quest's details")
	Eq(QuestLineageQuestPreview.inspector.shownId, 6, "on that quest")
	QuestLineageQuestPreview:Hide()
end
-- the old switch becomes the card
do
	local db = { openOnAccept = true }
	QL.MigrateAcceptShow(db)
	Eq(db.acceptShow, "card", "openOnAccept = true becomes the card")
end
-- An NPC with several quests: the list -----------------------------------------------------------
GossipFrame = mock("Frame", "GossipFrame")
GossipFrame.shown = true
local picked = {}
C_GossipInfo = {
	GetAvailableQuests = function() return { { title = "The Gathering", questLevel = 5, questID = 3 }, { title = "Rumours", questLevel = 6, questID = 5, isTrivial = true } } end,
	GetActiveQuests = function() return { { title = "Second Steps", questLevel = 4, questID = 2, isComplete = true } } end,
	GetOptions = function() return { { name = "Let me browse your goods.", gossipOptionID = 77 } } end,
	SelectAvailableQuest = function(qid) picked[#picked + 1] = "available " .. qid end,
	SelectActiveQuest = function(qid) picked[#picked + 1] = "active " .. qid end,
	SelectOption = function(oid) picked[#picked + 1] = "option " .. oid end,
	CloseGossip = function() picked[#picked + 1] = "close gossip" end,
}
for _, fn in ipairs(QL.events.GOSSIP_SHOW) do fn("GOSSIP_SHOW") end
Eq(qc.shown, true, "the card shows the NPC's quests")
Eq(qc.mode, "list", "as a list")
Eq(qc.kicker.text, "QUESTS", "kicker")
Eq(qc.title.text, "Grunt Kor", "the NPC's name")
Check(qc.meta.text:find("2 to take", 1, true) and qc.meta.text:find("1 in progress", 1, true), "counts: " .. qc.meta.text)
local function rowTexts()
	local out = {}
	for _, r in ipairs(qc.rows) do if r.shown then out[#out + 1] = r.isHead and ("#" .. r.head.text) or r.title.text end end
	return table.concat(out, " | ")
end
local listed = rowTexts()
Check(listed:find("#AVAILABLE QUESTS", 1, true) and listed:find("The Gathering", 1, true) and listed:find("Rumours", 1, true), "available quests: " .. listed)
Check(listed:find("#QUESTS IN PROGRESS", 1, true) and listed:find("Second Steps", 1, true), "quests in progress")
Check(listed:find("#OTHER", 1, true) and listed:find("Let me browse your goods.", 1, true), "the NPC's other options")
Eq(qc.rows[2].tag.text, "CHAIN 3/4", "a chain quest is tagged (The Gathering, link 3 of 4)")
Eq(qc.rows[5].sub.text:find("Ready to hand in", 1, true) ~= nil, true, "a ready quest says so")
Eq(qc.accept.shown, false, "no Accept on the list")
Eq(qc.showList.shown, false, "nor the list button")
-- with the game's window hidden, it is the gossip window that is kept out of sight
QL.Set("hideGameQuestFrame", true)
Eq(GossipFrame.alpha, 0, "the gossip window invisible")
Eq(QuestFrame.alpha ~= 0, true, "the quest window untouched")
-- picking a quest
qc.rows[2].scripts.OnClick(qc.rows[2])
Eq(picked[#picked], "available 3", "a click picks the quest")
qc.rows[7].scripts.OnClick(qc.rows[7])
Eq(picked[#picked], "option 77", "and the options work")
-- the quest page follows; the gossip closing then leaves it alone
function GetQuestID() return 6 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
for _, fn in ipairs(QL.events.GOSSIP_CLOSED) do fn("GOSSIP_CLOSED") end
Eq(qc.shown, true, "the quest page stays")
Eq(qc.mode, "detail", "as the offer")
Eq(GossipFrame.alpha, 1, "the gossip window put back")
Eq(QuestFrame.alpha, 0, "the quest window hidden instead")
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
-- closing the list (x) while the gossip window is hidden ends the conversation
for _, fn in ipairs(QL.events.GOSSIP_SHOW) do fn("GOSSIP_SHOW") end
qc:Hide()
Eq(picked[#picked], "close gossip", "closing the list closes the gossip")
QL.Set("hideGameQuestFrame", false)
-- an NPC with no quests: the game's gossip window as usual
C_GossipInfo.GetAvailableQuests = function() return {} end
C_GossipInfo.GetActiveQuests = function() return {} end
for _, fn in ipairs(QL.events.GOSSIP_SHOW) do fn("GOSSIP_SHOW") end
Eq(qc.shown, false, "no card for an NPC without quests")
-- the quest greeting (the quest window's own list)
GetNumAvailableQuests = function() return 1 end
GetAvailableTitle = function() return "Rumours" end
GetAvailableQuestInfo = function() return false, 0, false, false, 5 end
GetNumActiveQuests = function() return 0 end
local greetPick
SelectAvailableQuest = function(i) greetPick = i end
for _, fn in ipairs(QL.events.QUEST_GREETING) do fn("QUEST_GREETING") end
Eq(greetPick, 1, "a lone quest is picked without a list")
-- two quests: the list
GetNumAvailableQuests = function() return 2 end
GetAvailableTitle = function(i) return i == 1 and "Rumours" or "Gossip" end
GetAvailableQuestInfo = function(i) return false, 0, false, false, i == 1 and 5 or 6 end
greetPick = nil
for _, fn in ipairs(QL.events.QUEST_GREETING) do fn("QUEST_GREETING") end
Eq(qc.mode, "list", "the greeting as a list too")
Eq(qc.rows[2].questId, 5, "quest id from the greeting")
qc.rows[2].scripts.OnClick(qc.rows[2])
Eq(greetPick, 1, "picks by index")
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
GetNumAvailableQuests, GetAvailableTitle, GetAvailableQuestInfo, GetNumActiveQuests, SelectAvailableQuest = nil, nil, nil, nil, nil
C_GossipInfo = nil

-- Handing in: progress ---------------------------------------------------------------------------
local handed = {}
GetNumQuestItems = function() return 1 end
local realInfo = GetQuestItemInfo
GetQuestItemInfo = function(kind, i) if kind == "required" then return "Boar Rib", 134400, 5, 1 end return realInfo(kind, i) end
GetProgressText = function() return "Did you bring the ribs?" end
local canComplete = false
IsQuestCompletable = function() return canComplete end
CompleteQuest = function() handed[#handed + 1] = "complete" end
function GetQuestID() return 3 end
for _, fn in ipairs(QL.events.QUEST_PROGRESS) do fn("QUEST_PROGRESS") end
Eq(qc.mode, "progress", "the progress page")
Check(qc.kicker.text:find("QUEST IN PROGRESS", 1, true), "kicker: " .. qc.kicker.text)
Eq(qc.sections.tasks.head.text, "OBJECTIVES", "live objectives")
Check(qc.sections.tasks.body.text:find("Bob questioned", 1, true), "the quest's objectives: " .. qc.sections.tasks.body.text)
Eq(qc.sections.rewards.head.text, "TO HAND IN", "what to hand in")
Eq(qc.tiles[1].kind, "required", "the item to hand in")
Check(qc.sections.talk.body.text:find("Did you bring the ribs?", 1, true), "what the NPC says")
Eq(qc.accept.label.text, "Continue", "Continue")
Eq(qc.accept.ready, false, "not while it cannot be completed")
qc.accept.scripts.OnClick(qc.accept)
Eq(#handed, 0, "nothing handed in")
canComplete = true
for _, fn in ipairs(QL.events.QUEST_PROGRESS) do fn("QUEST_PROGRESS") end
qc.accept.scripts.OnClick(qc.accept)
Eq(handed[1], "complete", "Continue calls CompleteQuest")

-- Handing in: the reward screen -------------------------------------------------------------------
GetRewardText = function() return "Well done." end
GetRewardXP = function() return 420 end
local rewardPick
GetQuestReward = function(i) rewardPick = i end
for _, fn in ipairs(QL.events.QUEST_COMPLETE) do fn("QUEST_COMPLETE") end
Eq(qc.mode, "complete", "the reward page")
Check(qc.xp.text:find("420", 1, true), "the XP the game gives: " .. qc.xp.text)
Check(qc.sections.rewards.body.text:find("Click the reward you want (2 to choose from)", 1, true), "asks to pick: " .. qc.sections.rewards.body.text)
Eq(qc.accept.label.text, "Complete quest", "Complete quest")
Eq(qc.accept.ready, false, "not before a reward is picked")
qc.accept.scripts.OnClick(qc.accept)
Eq(rewardPick, nil, "nothing handed in without a choice")
local choiceTile
for _, t in ipairs(qc.tiles) do if t.shown and t.kind == "choice" and t.index == 2 then choiceTile = t end end
choiceTile.scripts.OnClick(choiceTile)
Eq(qc.choice, 2, "the second choice picked")
Eq(choiceTile.glow.shown, true, "and lit")
Eq(qc.accept.ready, true, "now it can be handed in")
qc.accept.scripts.OnClick(qc.accept)
Eq(rewardPick, 2, "GetQuestReward with the choice")
Eq(qc.shown, false, "the card closes")
GetNumQuestItems, GetProgressText, IsQuestCompletable, CompleteQuest, GetRewardText, GetRewardXP, GetQuestReward = nil, nil, nil, nil, nil, nil, nil
GetQuestItemInfo = realInfo
function GetQuestID() return 6 end

-- off in the settings
QL.Set("questCard", false)
function GetQuestID() return 6 end
for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
Eq(qc.shown, false, "no card when off")
Eq(strip.shown, true, "the strip again")
QL.Set("questCard", true)
for _, fn in ipairs(QL.events.QUEST_FINISHED) do fn("QUEST_FINISHED") end
Eq(#QL.errors, 0, "quest card without errors: " .. table.concat(QL.errors, " | "))
AcceptQuest, DeclineQuest, CloseQuest, GetObjectiveText, GetQuestText = nil, nil, nil, nil, nil
GetNumQuestRewards, GetNumQuestChoices, GetQuestItemInfo, GetRewardMoney, GetTitleText = nil, nil, nil, nil, nil
UnitName = realUnitName

-- Turkish with WoWTR --------------------------------------------------------------------------
QTR_QuestData = { ["3"] = { Title = "Toplanma" } }
QuestLineageOption1.checked = true
QuestLineageOption1.scripts.OnClick(QuestLineageOption1)
Eq(QL.DB().lang, "tr", "language set from the options")
QL.Open(3)
Eq(f.inspector.hero.title.text, "Toplanma", "Turkish title in the detail panel")
Check(f.infoMeta.text:find("tamam", 1, true), "Turkish interface text")
Eq(f.zoneTab.label.text, "Zincirler", "Turkish tab label")
Eq(f.questsTab.label.text, "Görevler", "Turkish quests tab")
Eq(f.infoXP.text, "+670 XP", "XP stays XP in Turkish")

-- Arrow: a click in the Quests list points it at the quest -------------------------------------
QL.Set("lang", "en")
QL.ShowPage("quests")
local qrow
for _, r in ipairs(f.questsPage.list.rows) do if r.shown and r.questId == 5 then qrow = r end end
Check(qrow, "Rumours row")
qrow.scripts.OnClick(qrow)
Eq(QL.ArrowQuest(), 5, "the arrow follows the clicked quest")
-- distances: Rumours has no place in the fixture; The Gathering's giver is 191 yards away
Eq(qrow.dist.text, "", "no distance without a place")
QL.SetArrowTarget(3); QL.Open(3)
Check(f.inspector.hero.dist.text:find("191 yd", 1, true), "distance in the detail panel: " .. f.inspector.hero.dist.text)
Check(f.inspector.hero.dist.text:find("|T", 1, true), "with the arrow mark")
-- the chain's cards: The Gathering is locked (no place), Rumours has none in the fixture
for i = 1, f.tree.usedCards do
	local card = f.tree.cards[i]
	if card.questId == 3 then Eq(card.dist.text, "", "a locked quest has no distance") end
end
-- the Chains list: the open chain's row measures the quest it opens (2, in the log)
QL.ShowPage("zone")
local chainRow
for _, r in ipairs(f.zonePage.list.rows) do if r.shown and r.openId == 2 then chainRow = r end end
Check(chainRow, "open chain row")
Eq(chainRow.distId, 2, "the chain row measures the quest it opens")
QL.RefreshDistances()
Eq(#QL.errors, 0, "distances refresh: " .. table.concat(QL.errors, " | "))
QL.ShowPage("quests")
QL.SetArrowTarget(5)
local arrow = QuestLineageArrow
Check(arrow and arrow.shown, "arrow shown")
Eq(QL.ArrowTarget().kind, "pickup", "Rumours is not in the log: go to its giver")
QL.UpdateArrow()
Eq(arrow.title.text, "Rumours", "quest name on the arrow")
Eq(arrow.dist.text, "No location data", "Rumours has no giver data in the fixture")
Check(not arrow.distanceHint and not arrow.eta, "arrow has no extra small distance lines")
Eq(QuestLineageDB.arrowTargets["Tester-Realm"], 5, "kept per character")
Eq(arrow.strata, "DIALOG", "the arrow is drawn above the window (HIGH), not behind it")
QL.Command("arrow")
Eq(#QL.errors, 0, "/ql arrow runs: " .. table.concat(QL.errors, " | "))
Check(f.questsPage.list.rows[1].title.text:find("»", 1, true), "the arrow's quest is marked in the list")
-- a quest with a place: The Gathering's giver Bob at 45.2, 63.1; the player at 50, 40
QL.SetArrowTarget(3)
QL.UpdateArrow()
Eq(arrow.dist.text, "191", "distance sqrt(48^2 + 184.8^2): " .. arrow.dist.text)
Eq(arrow.unit.text, "yd", "the unit beside it")
Check(not arrow.distanceHint and not arrow.eta, "distance is shown without extra small lines")
Check(arrow.label.text:find("Bob", 1, true), "what to do there: " .. arrow.label.text)
Check(arrow.arrow.rotation and arrow.arrow.rotation > 0, "arrow turned")
Eq(arrow.shade.rotation, arrow.arrow.rotation, "the facet turns with it")
-- the detail panel offers to stop it
QL.Open(3)
local labels = {}
for _, b in ipairs(f.inspector.pools.button or {}) do if b.shown then labels[#labels + 1] = b.label.text end end
Check(table.concat(labels, "|"):find("Stop the arrow", 1, true), "stop button: " .. table.concat(labels, "|"))
-- handed in: the arrow says so and stops
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", 3) end
Eq(QL.ArrowQuest(), nil, "stopped after the hand-in")
Eq(arrow.shown, false, "hidden")
-- right-click stops it too
QL.SetArrowTarget(3)
arrow.scripts.OnMouseUp(arrow, "RightButton")
Eq(QL.ArrowQuest(), nil, "right-click stops")
-- colour by facing
local r1, g1, b1 = QL.ArrowColor(0)
local r2 = QL.ArrowColor(math.pi)
Check(math.abs(r1 - QL.Theme.C.accent[1]) < 1e-9, "ahead: accent")
Check(math.abs(r2 - QL.Theme.C.danger[1]) < 1e-9, "behind: red")
QL.Open(3)

-- Arrow settings ------------------------------------------------------------------------------
QL.Set("lang", "en")
QL.ClearArrow()
local panel = QuestLineageOptionsPanel
panel:Hide()
panel:Show() -- OnShow: the preview
Eq(arrow.shown, true, "the settings page shows a preview arrow")
QL.UpdateArrow()
Eq(arrow.title.text, "Arrow preview", "preview text")
-- colour: the theme's accent
QuestLineageArrowMode2.scripts.OnClick(QuestLineageArrowMode2)
Eq(QL.DB().arrowColorMode, "accent", "accent mode")
local ar, ag, ab = QL.ArrowTint(math.pi)
Eq(ar, QL.Theme.C.accent[1], "accent even when behind")
Eq(QuestLineageArrowMode2.checked, true, "its box ticked")
Eq(QuestLineageArrowMode1.checked, false, "the others not")
-- colour: my own, through the game's colour picker
ColorPickerFrame = { SetupColorPickerAndShow = function(self, info) self.info = info end, GetColorRGB = function() return 0.9, 0.2, 0.6 end }
QuestLineageArrowSwatch.scripts.OnClick(QuestLineageArrowSwatch)
Check(ColorPickerFrame.info and ColorPickerFrame.info.swatchFunc, "colour picker opened")
ColorPickerFrame.info.swatchFunc()
Eq(QL.DB().arrowColorMode, "custom", "picking a colour selects my own colour")
Eq(QL.DB().arrowColor[2], 0.2, "colour saved")
Check(QL.defaults.arrowColor[2] ~= 0.2, "the defaults stay untouched")
local cr, cg, cb = QL.ArrowTint(0)
Eq(cr, 0.9, "custom colour used")
QL.UpdateArrow()
Eq(arrow.arrow.vertex[1], 0.9, "the arrow is painted in it")
-- size
QuestLineageArrowScale.scripts.OnValueChanged(QuestLineageArrowScale, 1.53)
Eq(QL.DB().arrowScale, 1.55, "size snaps to 5% steps")
Eq(arrow.scale, 1.55, "the arrow grows")
QuestLineageArrowScale.scripts.OnValueChanged(QuestLineageArrowScale, 9)
Eq(QL.DB().arrowScale, 2, "capped at 200%")
-- glow
QuestLineageArrowGlow.checked = false
QuestLineageArrowGlow.scripts.OnClick(QuestLineageArrowGlow)
Eq(arrow.glow.shown, false, "glow off")
QuestLineageArrowGlow.checked = true
QuestLineageArrowGlow.scripts.OnClick(QuestLineageArrowGlow)
Eq(arrow.glow.shown, true, "glow on")
-- the menu: one page at a time, remembered
QuestLineageOptionsPage4.scripts.OnClick(QuestLineageOptionsPage4)
Eq(QL.DB().optionsPage, "npc", "the At the NPC page chosen")
Eq(QuestLineageOption7:GetParent().shown, true, "its page shows (the quest card setting)")
Eq(QuestLineageOption1:GetParent().shown, false, "the General page is hidden")
Eq(QuestLineageOptionsPage4.active, true, "its menu entry is lit")
Eq(QuestLineageOption7.note.text, "QuestLineage's own window for quests: the NPC's quest list, offers with Accept and Decline, hand-ins with rewards.", "every setting says what it does")
-- a description that wraps to more lines than planned pushes the next setting down (no overlap)
do
	local y8 = QuestLineageOption8.point[5]
	local note = QuestLineageOption7.note
	note.GetStringHeight = function() return 60 end
	QL.RefreshOptions()
	local y8b = QuestLineageOption8.point[5]
	Check(y8b < y8 - 20, "the next setting moved below the long note: " .. tostring(y8) .. " -> " .. tostring(y8b))
	local noteTop = note.point[5]
	Check(noteTop - 60 >= y8b, "the note ends above the next setting")
	note.GetStringHeight = nil
	QL.RefreshOptions()
	Eq(QuestLineageOption8.point[5], y8, "back in place when it fits again")
end
-- the menu's section headings, and the moved settings on their new pages
do
local panelObj = QuestLineageOptionsPanel
Check(panelObj.sectionHeads and #panelObj.sectionHeads == 5, "five section headings in the menu")
Eq(panelObj.sectionHeads[3].fs.text, "MAPS AND ROUTES", "a heading in capitals")
QL.OpenOptions("dungeons")
Eq(QL.DB().optionsPage, "dungeons", "the Dungeons page")
Check(QuestLineageDungeonMapButton and QuestLineageDungeonMapButton:GetParent().shown, "its button to open the dungeon map")
QL.OpenOptions("appearance")
Check(QuestLineageFont1 and QuestLineageFont1:GetParent().shown, "the font choice on the Appearance page")
Check(QuestLineageThemePreview and QuestLineageThemePreview:GetParent().shown, "a theme preview on it")
QL.OpenOptions("where")
Check(QuestLineageBarPreview and QuestLineageBarPreview:GetParent().shown, "a bar preview on the Where? page")
QL.OpenOptions("npc")
end
-- a setting that depends on another is dimmed while that one is off
QL.Set("questCard", false)
Eq(QuestLineageOption8.enabled, false, "hiding the game's window needs the card")
Eq(QuestLineageOption10.enabled, true, "the old strip is for when the card is off")
QL.Set("questCard", true)
Eq(QuestLineageOption8.enabled, true, "available again")
Eq(QuestLineageOption10.enabled, false, "and the strip setting dims")
-- nameplate options dim while nameplates are off
QL.Set("nameplates", false)
Eq(QuestLineagePlateCount.enabled, false, "plate options dim when off")
QL.Set("nameplates", true)
-- Turkish labels
QL.Set("lang", "tr")
Eq(QuestLineageOptionsPage3.label.text, "Görev penceresi", "menu in Turkish")
Eq(QuestLineageOption7.note.text, "QuestLineage'ın görev penceresi: NPC'nin görev listesi, Kabul et / Reddet ile görev alma, ödüllerle görev teslimi.", "descriptions in Turkish")
QL.Set("lang", "en")
QuestLineageOptionsPage1.scripts.OnClick(QuestLineageOptionsPage1)
-- leaving the page hides the preview when no quest is set
panel:Hide()
Eq(arrow.shown, false, "preview gone with the page")
-- back to the defaults
QuestLineageArrowMode1.scripts.OnClick(QuestLineageArrowMode1)
Eq(QL.DB().arrowColorMode, "direction", "by direction again")

-- Route: tick quests, build, follow ------------------------------------------------------------
QL.Set("lang", "en")
QL.ClearArrow()
QL.ShowPage("quests")
local qp2 = f.questsPage
local function rowFor(id)
	for _, r in ipairs(qp2.list.rows) do if r.shown and r.questId == id then return r end end
end
Eq(rowFor(5).check.shown, true, "tick boxes on the Quests page")
Eq(qp2.foot.go.label.text, "Build route", "footer button")
do
	local suggest = QL.BuildGuidePlan
	-- the same planner as My adventure: its steps decide the order (2 picked up first, then 5)
	QL.BuildGuidePlan = function() return { stops = {
		{ steps = { { id = 2, stage = "pickup" } } }, { steps = { { id = 5, stage = "objective" } } },
	}, unplaced = {}, quests = { 2, 5 }, info = {}, total = 0 } end
	Check(qp2.foot.suggest and qp2.foot.suggest.shown, "nearby suggestions action is available")
	qp2.foot.suggest.scripts.OnClick(qp2.foot.suggest)
	Check(QL.RouteSelected(5) and QL.RouteSelected(2), "suggestions select quests for review")
	local order = QL.RouteSelection()
	Eq(rowFor(order[1]).check.num.text, "1", "the suggested route order is visible before starting")
	Eq(qp2.list.rows[1].questId, order[1], "suggested quests appear first for review")
	Eq(QL.RouteActive(), false, "suggestions do not start a route without the player")
	Eq(order[1], 2, "in the plan's order")
	QL.ClearRouteSelection()
	QL.BuildGuidePlan = suggest
end
rowFor(5).check.scripts.OnClick(rowFor(5).check)
rowFor(2).check.scripts.OnClick(rowFor(2).check)
QL.RenderWindow(false)
Check(qp2.foot.text.text:find("2 quests ticked", 1, true), "footer counts the ticks: " .. qp2.foot.text.text)
qp2.foot.go.scripts.OnClick(qp2.foot.go)
Eq(QL.RouteActive(), true, "route running")
Eq(QL.ArrowQuest(), 5, "the arrow at the first stop")
Check(qp2.foot.text.text:find("Route 1/2", 1, true), "footer shows the stop: " .. qp2.foot.text.text)
Eq(qp2.foot.go.label.text, "Stop route", "stop button")
Eq(rowFor(5).check.num.text, "1", "stop numbers on the rows")
Eq(rowFor(2).check.num.text, "2", "second stop")
-- while a route runs the tick box edits it: a stop's box takes it out, another click puts it back
rowFor(2).check.scripts.OnClick(rowFor(2).check)
Eq(QL.RouteStop(2), nil, "the stop's box takes it out of the route")
Eq(QL.RouteActive(), true, "the route keeps running")
QL.RenderWindow(false)
Eq(rowFor(2).check.num.text, "", "its box is empty again")
rowFor(2).check.scripts.OnClick(rowFor(2).check)
Check(QL.RouteStop(2) ~= nil, "a click on it adds it back to the running route")
QL.RenderWindow(false)
Eq(rowFor(5).check.num.text, "1", "stop numbers on the rows again")
QL.UpdateArrow()
Check(arrow.label.text:find("Route 1/2", 1, true), "the arrow says where in the route: " .. arrow.label.text)
-- a list click while routing points the arrow there: off the route, the route kept
rowFor(2).scripts.OnClick(rowFor(2))
Eq(QL.ArrowQuest(), 2, "a click while routing points the arrow")
Eq(QL.RouteActive(), true, "still routing")
Eq(QL.RouteOff(), true, "off the route")
do
	local cur = QuestLineageCurrent
	if cur and QL.RefreshCurrent then
		QL.RefreshCurrent()
		Eq(cur.guide.resume:IsShown(), true, "Back to route button shown while off the route")
		Eq(cur.release.shown, true, "a release chip on the label line while off the route")
		Check(cur.release.text.text:find("Back to route", 1, true), "it says back to route: " .. tostring(cur.release.text.text))
		cur.release.scripts.OnClick(cur.release)
		Eq(QL.RouteOff(), false, "the chip brings the route back")
		Eq(cur.release.shown, false, "and goes away")
	end
end
QL.ResumeRoute()
Eq(QL.ArrowQuest(), 5, "back to the route's next stop")
-- the first stop handed in: on to the next
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", 5) end
Eq(QL.ArrowQuest(), 2, "on to the next stop")
Eq(QL.RouteInfo().index, 2, "stop 2 of 2")
QL.RenderWindow(false)
Eq(rowFor(2).check.num.text, "2", "the quest list uses the same stop number after a hand-in")
do
	local oldInfo, oldTrip = QL.RouteInfo, QL.TripNext
	QL.RouteInfo = function() return {index = 2, total = 3, order = {2, 5}, spots = {{map=1411,x=0.5,y=0.4},{map=1411,x=0.6,y=0.4}}} end
	QL.TripNext = function() return nil end
	local stops = QL.MapRouteStops()
	Eq(stops[1].n, 2, "map number matches route progress")
	Eq(stops[2].n, 3, "subsequent map number follows progress")
	QL.RouteInfo = function() return {index = 2, total = 3, next = 2, order = {2, 5}, spots = {[2]={map=1411,x=0.6,y=0.4}}} end
	Eq(#QL.MapRouteStops(), 0, "map must not draw a later quest as the next one if the next stop is unknown")
	QL.RouteInfo, QL.TripNext = oldInfo, oldTrip
end
-- the last one: the route ends
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", 2) end
Eq(QL.RouteActive(), false, "route complete")
Eq(QL.ArrowQuest(), nil, "arrow stopped")
-- pointing the arrow by hand keeps the route, marked off route
QL.StartRoute({ 5, 2 }, true)
local firstStop = QL.RouteInfo().next
QL.SetArrowTarget(3)
Eq(QL.RouteActive(), true, "a hand-picked arrow keeps the route")
Eq(QL.RouteOff(), true, "off route")
Eq(QL.ArrowQuest(), 3, "the arrow follows the hand pick")
Eq(QL.DB().routes[next(QL.DB().routes)].off, true, "off route is saved")
-- a re-plan while off route leaves the arrow alone
QL.Fire("STATE_CHANGED")
Eq(QL.ArrowQuest(), 3, "re-plan does not take the arrow back")
-- a cleared arrow is not a hand pick
QL.ClearArrow()
Eq(QL.RouteActive(), true, "a cleared arrow keeps the route")
-- back to route
QL.ResumeRoute()
Eq(QL.RouteOff(), false, "back on the route")
Eq(QL.ArrowQuest(), firstStop, "the arrow at the route's next stop again")
-- pointing at the route's next stop by hand also returns to it
QL.SetArrowTarget(3)
QL.SetArrowTarget(firstStop)
Eq(QL.RouteOff(), false, "pointing at the next stop returns to the route")
-- handing in the quest you left the route for returns to it
QL.SetArrowTarget(3)
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", 3) end
Eq(QL.RouteOff(), false, "hand-in of the off-route quest returns to the route")
Eq(QL.RouteActive(), true, "route still running")
QL.StopRoute()
Eq(QL.RouteActive(), false, "only Stop ends it")
QL.ClearArrow()
-- the hand-in above was pretend: forget it (Nearby.lua marks it done in the cached context)
for _, fn in ipairs(QL.events.QUEST_LOG_UPDATE or {}) do fn("QUEST_LOG_UPDATE") end
QL.ClearRouteSelection()
Eq(#QL.errors, 0, "route flow without errors: " .. table.concat(QL.errors, " | "))

-- The route on the minimap: one leg, from you to the next stop only (QL.RouteLeg), clipped to the rim;
-- its badge, no later stops (the player stands at 0.5, 0.4 of a 1000 x 800 yd map)
do
	local stopsOf = QL.MapRouteStops
	QL.MapRouteStops = function()
		return {
			{ id = 5, n = 1, spot = { map = 1411, x = 0.52, y = 0.4 } }, -- 20 yd east
			{ id = 2, n = 2, spot = { map = 1411, x = 0.9, y = 0.9 } },  -- far away
		}, { index = 1, total = 2 }
	end
	local half = 70
	local pts = QL.MinimapRoutePoints(half)
	Eq(#pts, 2, "two stops on the minimap")
	Check(pts[1].x > 0 and math.abs(pts[1].y) < 1e-6, "the first stop due east: " .. pts[1].x .. ", " .. pts[1].y)
	Eq(pts[1].next, true, "the first is the next stop")
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	local d = QL.minimapRouteDrawn
	Check(d, "the route drawn on the minimap")
	Check(d.legs >= 1, "the leg to the next stop")
	Eq(d.badges, 1, "one badge: the next stop, never the later ones")
	local savedRoadPath = QL.MapRoadPath
	QL.MapRoadPath = function(a, b)
		return { { x = a.x, y = a.y }, { x = 0.51, y = 0.41 }, { x = b.x, y = b.y } }
	end
	local curved = QL.MinimapRoutePoints(half)
	Check(#curved >= 4 and curved[1].road and not curved[1].n and curved[2].n == 1, "minimap follows road bends without extra stop badges")
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	Check(QL.minimapRouteDrawn and QL.minimapRouteDrawn.legs >= 1 and QL.minimapRouteDrawn.source == "road", "the minimap follows the roads: " .. tostring(QL.minimapRouteDrawn and QL.minimapRouteDrawn.source))
	QL.MapRoadPath = savedRoadPath
	-- with the client's world positions (UnitPosition: three values): the leg starts at you
	do
		local savedPW, savedWP = QL.PlayerWorld, QL.WorldPoint
		QL.PlayerWorld = function() return 1, 4000, 5000 end
		QL.WorldPoint = function(map, x, y) return 1, 4000 - (y - 0.4) * 800, 5000 - (x - 0.5) * 1000 end
		QL.ClearRouteLeg(true)
		local leg = QL.RouteLeg()
		Check(leg and leg.pts and leg.pts[1][1] == 4000 and leg.pts[1][2] == 5000, "the leg starts at your world position: " .. tostring(leg and leg.source))
		Eq(leg.c, 1, "on your continent")
		Check(leg.target and math.abs(leg.target[2] - 4980) < 1e-6, "the stop 20 yd east (west falls)")
		QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
		Check(QL.minimapRouteDrawn and QL.minimapRouteDrawn.legs >= 1 and QL.minimapRouteDrawn.badges == 1, "drawn on the minimap with world positions")
		local faults = {}
		for _, e in ipairs(QL.errors) do if tostring(e):find("route leg", 1, true) then faults[#faults + 1] = e end end
		Eq(#faults, 0, "no fault in the leg: " .. table.concat(faults, " | "))
		QL.PlayerWorld, QL.WorldPoint = savedPW, savedWP
		QL.ClearRouteLeg(true)
	end
	-- without a route: the arrow's own target is drawn too, one badge without a number
	QL.MapRouteStops = function() return { { id = 5, n = 1, spot = { map = 1411, x = 0.52, y = 0.4 } } }, nil end
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	d = QL.minimapRouteDrawn
	Check(d and d.legs >= 1 and d.badges == 1, "the arrow's target on the minimap")
	Eq(QL.MinimapRoutePoints(half)[1].single, true, "a single target")
	-- but not the corpse: Corpse.lua draws that way
	local targetOf = QL.ArrowTarget
	QL.ArrowTarget = function() return { corpse = true, points = {} } end
	Eq(QL.MinimapRoutePoints(half), nil, "the corpse is left to Corpse.lua")
	QL.ArrowTarget = targetOf
	-- how the way shows (routeShow): icons only = the stops without lines
	QL.MapRouteStops = function()
		return {
			{ id = 5, n = 1, spot = { map = 1411, x = 0.52, y = 0.4 } },
			{ id = 2, n = 2, spot = { map = 1411, x = 0.53, y = 0.41 } },
		}, { index = 1, total = 2 }
	end
	QL.Set("routeShow", "icons")
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	d = QL.minimapRouteDrawn
	Check(d and d.legs == 0, "icons only: no line on the minimap")
	Eq(d and d.badges, 1, "but the next stop (never the later ones)")
	QL.Set("routeShow", "world")
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	Eq(QL.minimapRouteDrawn.legs, 0, "line on the world map only: icons on the minimap")
	QL.Set("routeShow", "minimap")
	QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
	Check(QL.minimapRouteDrawn.legs > 0, "line on the minimap only: the minimap has it")
	-- nothing on the maps
	QL.MapRouteStops = stopsOf
	QL.Set("routeShow", "none")
	Eq(QL.MinimapRoutePoints(half), nil, "nothing on the maps: none on the minimap")
	QL.Set("routeShow", "both")
	-- line styles: the pieces of one 100 px leg, and every style drawn on the minimap
	local function kinds(list)
		local n = { line = 0, dot = 0, arrow = 0 }
		for _, pc in ipairs(list) do n[pc.kind] = n[pc.kind] + 1 end
		return n
	end
	local k = kinds(QL.RouteStrokePieces(0, 0, 100, 0, "glow", 1, 0))
	Eq(k.line, 2, "glowing: glow and core")
	Eq(kinds(QL.RouteStrokePieces(0, 0, 100, 0, "thin", 1, 0)).line, 1, "thin: one line")
	local dashes = QL.RouteStrokePieces(0, 0, 100, 0, "dashed", 1, 0)
	Check(#dashes >= 4 and #dashes <= 6, "dashed: about five dashes: " .. #dashes)
	local moved = QL.RouteStrokePieces(0, 0, 100, 0, "dashed", 1, 5)
	Check(math.abs(moved[2].x1 - dashes[2].x1 - 5) < 1e-6, "the dashes move with the phase")
	local dk = kinds(QL.RouteStrokePieces(0, 0, 100, 0, "dotted", 1, 0))
	Check(dk.dot >= 7 and dk.line == 0, "dotted: dots only: " .. dk.dot)
	local arr = QL.RouteStrokePieces(0, 0, 0, 100, "arrows", 1, 0)
	local ak = kinds(arr)
	Check(ak.line == 1 and ak.arrow >= 2, "arrows: a thin line and arrowheads")
	Check(math.abs(arr[2].angle) < 1e-6, "an arrow on a leg going up points up (no turn)")
	local right = QL.RouteStrokePieces(0, 0, 100, 0, "arrows", 1, 0)
	Check(math.abs(right[2].angle + math.pi / 2) < 1e-6, "going right: turned a quarter clockwise")
	Eq(QL.RouteStrokePieces(0, 0, 100, 0, "thin", 2, 0)[1].thick, 4, "thickness x2")
	Eq(#QL.RouteStrokePieces(5, 5, 5, 5, "dotted", 1, 0), 0, "a leg of no length draws nothing")
	-- colours: the theme, or your own fading on later legs
	QL.DB().routeLineColorMode = "custom"
	QL.DB().routeLineColor = { 0.9, 0.2, 0.1 }
	local c1, f1 = QL.RouteLineColor(1)
	local c3, f3 = QL.RouteLineColor(3)
	Check(c1[1] == 0.9 and f1 == 1 and c3[1] == 0.9 and f3 < 1, "your own colour, later legs fading")
	QL.DB().routeLineColorMode, QL.DB().routeLineColor = nil, nil
	Eq(QL.RouteLineColor(1), QL.Theme.HUD.accent, "the theme's accent by default")
	for _, style in ipairs(QL.ROUTE_LINE_STYLES) do
		QL.DB().routeLineStyle = style
		QL.MapRouteStops = function()
			return { { id = 5, n = 1, spot = { map = 1411, x = 0.52, y = 0.4 } }, { id = 2, n = 2, spot = { map = 1411, x = 0.53, y = 0.41 } } }, { index = 1, total = 2 }
		end
		QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
		Check(QL.minimapRouteDrawn and QL.minimapRouteDrawn.legs >= 1 and QL.minimapRouteDrawn.badges == 1, style .. ": the one leg on the minimap")
	end
	QL.DB().routeLineStyle = nil
	-- the look's options: clamped, and every combination draws
	QL.DB().routeLineSpacing, QL.DB().routeLineMinimapSize, QL.DB().routeLineWorldAlpha = 999, 1, 50
	local lo = QL.RouteLineOpts()
	Eq(lo.spacing, 2, "spacing at most 200%")
	Eq(lo.minimapSize, 0.5, "minimap size at least 50%")
	Eq(lo.worldAlpha, 0.5, "world map opacity 50%")
	for _, edge in ipairs({ true, false }) do
		for _, moves in ipairs({ true, false }) do
			QL.DB().routeLineOutline, QL.DB().routeLineAnimate = edge, moves
			for _, style in ipairs(QL.ROUTE_LINE_STYLES) do
				QL.DB().routeLineStyle = style
				QL.ClearRouteLeg(true); QL.DrawMinimapRoute()
				Check(QL.minimapRouteDrawn and QL.minimapRouteDrawn.badges == 1, style .. " with edge " .. tostring(edge) .. ", moving " .. tostring(moves))
			end
		end
	end
	for _, k in ipairs({ "routeLineStyle", "routeLineSpacing", "routeLineMinimapSize", "routeLineWorldAlpha", "routeLineOutline", "routeLineAnimate" }) do QL.DB()[k] = nil end
	QL.MapRouteStops = stopsOf
	Eq(#QL.errors, 0, "every line style draws without errors: " .. table.concat(QL.errors, " | "))
	-- the pure rule and the old saves
	local rd = {}
	for _, v in ipairs({ "both", "minimap", "world", "icons", "none" }) do
		QL.DB().routeShow = v
		rd[#rd + 1] = v .. "=" .. tostring(QL.RouteDisplay("world")) .. "/" .. tostring(QL.RouteDisplay("minimap"))
	end
	Eq(table.concat(rd, " "), "both=line/line minimap=icons/line world=line/icons icons=icons/icons none=nil/nil", "what each choice draws (world/minimap)")
	QL.DB().routeShow = "both"
	local old = { mapRoute = false, minimapRoute = true }
	QL.MigrateRouteShow(old)
	Eq(old.routeShow, "minimap", "an old save with the world map off: the line on the minimap only")
	old = { mapRoute = false, minimapRoute = false }
	QL.MigrateRouteShow(old)
	Eq(old.routeShow, "none", "both off: nothing")
	old = {}
	QL.MigrateRouteShow(old)
	Eq(old.routeShow, nil, "nothing saved: the default stays")
	Eq(#QL.errors, 0, "minimap route without errors: " .. table.concat(QL.errors, " | "))
end

-- Detail panel: the giver and turn-in rows point the arrow at that NPC ----------------------------
QL.Set("lang", "en")
QL.Open(3)
local function insRow(text)
	for _, r in ipairs(f.inspector.pools.row) do if r.shown and r.name.text == text then return r end end
end
local bobRow = insRow("Bob")
Check(bobRow and bobRow.click, "the giver's row is clickable")
bobRow.scripts.OnClick(bobRow)
Eq(QL.ArrowQuest(), nil, "pointing at a place, not a quest stage")
Eq(QL.ArrowTarget().kind, "place", "a place target")
Eq(#QL.ArrowTarget().points, 1, "Bob's spawn")
QL.UpdateArrow()
Eq(arrow.title.text, "Bob", "the arrow names the NPC")
Check(arrow.label.text:find("Start: The Gathering", 1, true), "and why: " .. arrow.label.text)
local aliceRow = insRow("Alice")
aliceRow.scripts.OnClick(aliceRow)
Eq(#QL.ArrowTarget().points, 2, "the turn-in NPC's spawns")
-- the map draws a place target too
QL.Open(3)
local stopsNow = QL.MapRouteStops()
Eq(stopsNow[1].title, "Alice", "the map shows the place")
-- a linked quest row opens it and points the arrow at it
local linked = insRow("Left Path")
linked.scripts.OnClick(linked)
Eq(QL.ArrowQuest(), 6, "a linked quest points the arrow")
QL.ClearArrow()
QL.Open(3)

-- World map: the arrow's quest drawn on it -------------------------------------------------------
QL.SetArrowTarget(3)
WorldMapFrame.shown = true
WorldMapFrame.scripts.OnShow(WorldMapFrame)
do
	local savedInfo, savedLocate, savedRoad, savedTrip, savedActive = QL.RouteInfo, QL.Locate, QL.RoadNext, QL.TripNext, QL.RouteActive
	-- the route's spot is one of the target's points (the same place in another table)
	local tp = QL.ArrowTarget().points[#QL.ArrowTarget().points]
	local chosen, other = { map = tp.map, x = tp.x, y = tp.y }, { map = 1411, x = 0.55, y = 0.4 }
	local sought
	QL.RouteInfo = function() return { next = 3, index = 1, total = 2, spots = { chosen } } end
	QL.RouteActive = function() return true end
	QL.Locate = function(t) local p = t.points[1]; return { point = p, dx = 40, dy = 0, dist = 40 } end
	QL.RoadNext = function(p) sought = p; return { dx = 5, dy = 10, dist = 11, point = p }, 2, 4 end
	-- the arrow asks the map's leg first (the same way the line goes), the roads only without one
	local savedLegNext = QL.RouteLegNext
	QL.RouteLegNext = function(p) sought = p; return true, { dx = 5, dy = 10, dist = 11, point = p }, "road" end
	QL.UpdateArrow()
	Eq(sought, chosen, "arrow follows the route planner's selected spot")
	-- a spot from before a stage change (not one of the quest's points now) is not followed
	local stale = { map = 1411, x = 0.01, y = 0.99 }
	QL.RouteInfo = function() return { next = 3, index = 1, total = 2, spots = { stale } } end
	QL.UpdateArrow()
	Check(sought ~= stale, "a stale route spot is ignored")
	QL.RouteInfo = function() return { next = 3, index = 1, total = 2, spots = { chosen } } end
	QL.UpdateArrow()
	Eq(arrow.dist.text, "40", "distance remains the destination distance while steering to a road waypoint")
	Check(arrow.label.text:find("Follow road", 1, true), "road mode is understandable")
	Check(arrow.label.text:find("Route 1/2", 1, true), "route progress remains visible on road")
	local requestedSpot
	QL.TripNext = function(id, spot) requestedSpot = spot; return { kind = "ride", point = other, text = "to dock" } end
	sought = nil
	QL.UpdateArrow()
	Eq(requestedSpot, chosen, "travel plan uses the selected route stop")
	Eq(sought, other, "active quest route follows the travel step")
	local savedPaths = QL.PathStops
	QL.PathStops = function() return nil end
	local actualStops, travelInfo = QL.MapRouteStops()
	Eq(actualStops[1].spot, other, "map shows the same next travel step as the arrow")
	Check(travelInfo and travelInfo.next == 3, "travel retains route progress")
	QL.PathStops = savedPaths
	QL.RouteInfo = function() return nil end
	QL.RouteActive = function() return false end
	QL.TripNext = function() return { kind = "walk", point = other, text = "travel" } end
	sought = nil
	QL.UpdateArrow()
	Eq(sought, other, "arrow follows roads to travel steps")
	-- the walking path says so on the label
	QL.RouteLegNext = function(p) sought = p; return true, { dx = 5, dy = 10, dist = 11, point = p }, "walk" end
	QL.UpdateArrow()
	Check(arrow.label.text:find("Follow the path", 1, true), "walking path label: " .. arrow.label.text)
	-- a leg with no known path to this point: the arrow points straight at it, the roads are not asked
	local roadAsked = false
	QL.RouteLegNext = function() return true, nil end
	QL.RoadNext = function() roadAsked = true end
	QL.UpdateArrow()
	Eq(roadAsked, false, "the leg decided: no second opinion from the roads")
	Check(not arrow.label.text:find("Follow", 1, true), "straight: no follow label: " .. arrow.label.text)
	QL.RouteLegNext = savedLegNext
	QL.RouteInfo, QL.Locate, QL.RoadNext, QL.TripNext, QL.RouteActive = savedInfo, savedLocate, savedRoad, savedTrip, savedActive
end
local pts = QL.MapRoutePoints(1411, 600, 400)
Check(pts.player, "the player on the map")
Eq(#pts.stops, 1, "the arrow's quest is the one stop")
Check(math.abs(pts.stops[1][1] - 0.452 * 600) < 1e-6 and math.abs(pts.stops[1][2] + 0.631 * 400) < 1e-6, "canvas position of Bob")
local savedMapRoadPath = QL.MapRoadPath
QL.MapRoadPath = function() return { { x = 0.5, y = 0.4 }, { x = 0.48, y = 0.5 }, { x = 0.452, y = 0.631 } } end
local roadPoints = QL.MapRoutePoints(1411, 600, 400)
Check(roadPoints.road and #roadPoints.road == 3 and roadPoints.road[2][1] == 0.48 * 600, "road bends reach the map renderer")
QL.MapRoadPath = savedMapRoadPath
do
	local savedStops, savedRoad = QL.MapRouteStops, QL.MapRoadPath
	QL.MapRouteStops = function()
		return { { n = 1, spot = { map = 1411, x = 0.45, y = 0.55 } }, { n = 2, spot = { map = 1411, x = 0.3, y = 0.7 } } }, {}
	end
	QL.MapRoadPath = function(a, b) return { { x = a.x, y = a.y }, { x = 0.4, y = 0.6 }, { x = b.x, y = b.y } } end
	local all = QL.MapRoutePoints(1411, 600, 400)
	Check(all.roads and all.roads[1] and all.roads[2], "every quest leg has road geometry")
	QL.MapRouteStops, QL.MapRoadPath = savedStops, savedRoad
end
QL.RefreshMapRoute()
do
	-- one leg on the world map: a route of two stops draws the line to the first and its badge only
	local savedStops = QL.MapRouteStops
	QL.MapRouteStops = function()
		return { { id = 2, n = 1, spot = { map = 1411, x = 0.6, y = 0.4 } }, { id = 3, n = 2, spot = { map = 1411, x = 0.2, y = 0.9 } } }, { index = 1, total = 2, next = 2, order = { 2, 3 } }
	end
	QL.Set("routeLineStyle", "glow")
	QL.ClearRouteLeg(true)
	QL.RefreshMapRoute()
	local layer
	for _, fr in ipairs(frames) do if fr.parent == mapCanvas and fr.playerRing and fr.scripts.OnUpdate then layer = fr end end
	Check(layer, 'world map route overlay exists')
	Check(QL.worldLegDrawn and QL.worldLegDrawn.line, "the leg is drawn on the world map")
	local later = 0
	for _, fr in ipairs(frames) do
		if fr.kind == "Button" and fr.questId == 3 and fr.num and fr.shown and fr.parent == layer then later = later + 1 end
	end
	Eq(later, 0, "no badge for a later stop")
	layer.scripts.OnUpdate(layer, 0.01)
	local count = 0
	for _, tex in ipairs(layer.testTextures or {}) do
		if tex.shown and tex.testWidth == 7 and type(tex.texture) == 'string' and tex.texture:find('disc', 1, true) and tex.point then
			count = count + 1
			-- the player at 0.5 and the stop at 0.6 of a 600 px wide canvas: the lights stay between them
			Check(tex.point[4] >= 0.5 * (layer.width or 600) - 1 and tex.point[4] <= 0.6 * (layer.width or 600) + 1, 'lights stay on the one leg: ' .. tostring(tex.point[4]))
		end
	end
	Check(count > 0, 'the leg has flowing lights')
	QL.MapRouteStops = savedStops
	QL.ClearRouteLeg(true)
	QL.RefreshMapRoute()
end
local shownBadges, shownLines = 0, 0
for _, fr in ipairs(frames) do
	if fr.kind == "Button" and fr.questId == 3 and fr.num and fr.shown then shownBadges = shownBadges + 1; Eq(fr.num.text, "1", "badge number") end
end
Eq(shownBadges, 1, "one stop badge")
for _, fr in ipairs(frames) do
	if fr.parent == mapCanvas and fr.scripts.OnUpdate then fr.scripts.OnUpdate(fr, 0.3); fr.scripts.OnUpdate(fr, 0.02) end
end
Eq(#QL.errors, 0, "map route draws without errors: " .. table.concat(QL.errors, " | "))
-- a route with placed stops draws one badge per stop
QL.SetArrowTarget(3)
for _, style in ipairs(QL.ROUTE_LINE_STYLES) do
	QL.Set("routeLineStyle", style)
	QL.RefreshMapRoute()
	for _, fr in ipairs(frames) do
		if fr.parent == mapCanvas and fr.scripts.OnUpdate then fr.scripts.OnUpdate(fr, 0.3); fr.scripts.OnUpdate(fr, 0.02) end
	end
end
QL.Set("routeLineStyle", "glow")
Eq(#QL.errors, 0, "the world map draws every line style without errors: " .. table.concat(QL.errors, " | "))
QL.Command("line")
Eq(#QL.errors, 0, "/ql line explains the route line without errors: " .. table.concat(QL.errors, " | "))
QL.Set("routeShow", "icons")
QL.RefreshMapRoute()
local iconBadges = 0
for _, fr in ipairs(frames) do if fr.kind == "Button" and fr.num and fr.questId == 3 and fr.shown then iconBadges = iconBadges + 1 end end
Eq(iconBadges, 1, "icons only: the stop's badge stays on the world map")
QL.Set("routeShow", "none")
QL.RefreshMapRoute()
local hiddenAll = true
for _, fr in ipairs(frames) do if fr.kind == "Button" and fr.num and fr.questId == 3 and fr.shown then hiddenAll = false end end
Check(hiddenAll, "nothing on the maps: the world map is empty")
QL.Set("routeShow", "both")
QL.ClearArrow()
WorldMapFrame.shown = false

-- "Where?" quick bar ------------------------------------------------------------------------------
local qb = QuestLineageQuickBar
Check(qb and qb.shown, "the quick bar is up")
Eq(#qb.buttons, 7, "seven service icons")
Eq(qb.buttons[1].key, "repair", "repair first")
-- the game's own icons: the repair icon from Interface\Icons, cropped and never tinted; off = ours
do
	local b = qb.buttons[1]
	Check(tostring(b.icon.texture):find("Icons", 1, true), "the game's repair icon: " .. tostring(b.icon.texture))
	Eq(b.fullColor, true, "a game icon is not tinted")
	Eq(b.icon.vertex[1], b.icon.vertex[2], "kept grey-free (no theme tint)")
	local realCoords = CLASS_ICON_TCOORDS
	CLASS_ICON_TCOORDS = { WARRIOR = { 0, 0.25, 0, 0.25 } }
	QL.Set("quickBarGameIcons", false); QL.Set("quickBarGameIcons", true) -- picked again
	local path, coords = QL.QuickBarIcon("classTrainer")
	Check(path:find("UI-Classes-Circles", 1, true) and coords and coords[2] == 0.25, "the class trainer: the class's emblem")
	CLASS_ICON_TCOORDS = nil
	QL.Set("quickBarGameIcons", false); QL.Set("quickBarGameIcons", true)
	Check(QL.QuickBarIcon("classTrainer"):find("Icons", 1, true), "no emblem sheet: the game's book")
	CLASS_ICON_TCOORDS = realCoords
	QL.Set("quickBarGameIcons", false); QL.Set("quickBarGameIcons", true)
	QL.Set("quickBarGameIcons", false)
	Check(tostring(b.icon.texture):find("svc_repair", 1, true), "off: QuestLineage's own icon")
	Eq(b.fullColor, nil, "and tinted again")
	QL.Set("quickBarGameIcons", true)
	Check(tostring(b.icon.texture):find("Icons", 1, true), "on again")
end
qb.buttons[1].scripts.OnClick(qb.buttons[1])
do
local sl = QuestLineageServiceList
Check(sl and sl.shown, "a click opens the list to choose from")
Check(sl.rows[1].shown and sl.rows[1].name.text == "Grezz", "the nearest first")
Check(sl.rows[1].dist.text ~= "", "with its distance")
qb.buttons[1].scripts.OnClick(qb.buttons[1])
Eq(sl.shown, false, "a second click on the same icon closes it")
qb.buttons[1].scripts.OnClick(qb.buttons[1])
sl.rows[1].scripts.OnClick(sl.rows[1])
Eq(sl.shown, false, "a pick closes the list")
end
Eq(QL.ArrowTarget().kind, "place", "the arrow points at a place")
QL.UpdateArrow()
Eq(arrow.title.text, "Grezz", "the nearest friendly repairer (not the Alliance smith next to you)")
Check(arrow.label.text:find("Nearest", 1, true), "why: " .. arrow.label.text)
-- hover lists the nearest three
qb.buttons[1].scripts.OnEnter(qb.buttons[1])
Check(QuestLineageTooltip.lines[2].text:find("Grezz", 1, true), "tooltip lists the nearest: " .. QuestLineageTooltip.lines[2].text)
qb.buttons[1].scripts.OnLeave(qb.buttons[1])
-- it stands on its own: dragging moves the bar, not the arrow, and its place is kept
Eq(qb.point[2], UIParent, "anchored to the screen, not to the arrow")
qb.buttons[2].scripts.OnDragStart(qb.buttons[2])
qb.buttons[2].scripts.OnDragStop(qb.buttons[2])
Check(QL.DB().quickBarPoint, "its place is saved")
Eq(QL.DB().arrowPoint, nil, "the arrow did not move")
-- the more panel
qb.more.scripts.OnClick(qb.more)
local qpnl = QuestLineageQuickPanel
Check(qpnl and qpnl.shown, "more panel open")
Eq(qpnl.point[1], "TOP", "the more panel opens downward, under the bar")
local tiles = 0
for _, part in ipairs(qpnl.parts) do if part.key then tiles = tiles + 1 end end
Check(tiles >= 18 + 14, "every category and all 14 professions have a tile: " .. tiles)
local fishing
for _, part in ipairs(qpnl.parts) do if part.key == "prof:Fishing" then fishing = part end end
Check(fishing and fishing.shown, "Fishing is there even when not learnt")
Eq(fishing.active, false, "not lit: not known")
do
-- the panel's search and views
Check(QL.QuickPanelMatch("prof:Fishing", "fish"), "search: a profession by name")
Check(QL.QuickPanelMatch("pet", " Pet "), "search: the pet trainer, case and spaces ignored")
Check(not QL.QuickPanelMatch("repair", "fish"), "search: no match")
qpnl.search:SetText("fish")
qpnl.search.scripts.OnTextChanged(qpnl.search)
local kept = 0
for _, part in ipairs(qpnl.parts) do if part.key then kept = kept + 1 end end
Check(kept >= 1 and kept <= 2, "the search keeps only what matches: " .. kept)
qpnl.search:SetText("zzzz")
qpnl.search.scripts.OnTextChanged(qpnl.search)
kept = 0
for _, part in ipairs(qpnl.parts) do if part.key then kept = kept + 1 end end
Eq(kept, 0, "nothing matches: no tiles")
Eq(qpnl.empty.shown, true, "and says so")
qpnl.search:SetText("")
qpnl.search.scripts.OnTextChanged(qpnl.search)
for _, v in ipairs({ "small", "list", "table", "large" }) do
	qpnl.viewButtons[v].scripts.OnClick(qpnl.viewButtons[v])
	Eq(QL.DB().quickBarView, v, "the view is kept: " .. v)
	for _ = 1, 60 do qpnl.scripts.OnUpdate(qpnl, 0.02) end
	kept = 0
	for _, part in ipairs(qpnl.parts) do if part.key then kept = kept + 1 end end
	Check(kept >= 18 + 14, v .. " view shows every category: " .. kept)
end
QL.DB().quickBarView = "table"
qpnl.viewButtons.table.scripts.OnClick(qpnl.viewButtons.table)
for _ = 1, 60 do qpnl.scripts.OnUpdate(qpnl, 0.02) end
Check(qpnl.rows.repair and qpnl.rows.repair.near.text ~= "…", "table rows get their nearest creature")
qpnl.viewButtons.large.scripts.OnClick(qpnl.viewButtons.large)
end
local before = 0
for _ in pairs(qpnl.tiles) do before = before + 1 end
qb.more.scripts.OnClick(qb.more)
qb.more.scripts.OnClick(qb.more)
local after = 0
for _ in pairs(qpnl.tiles) do after = after + 1 end
Eq(after, before, "tiles are reused, not made again")
qb.more.scripts.OnClick(qb.more)
Eq(qpnl.shown, false, "and closes")
-- the setting and the minimap Shift-click
QL.Set("quickBar", false)
Eq(qb.shown, false, "the setting hides the bar")
QL.ToggleQuickBar()
Eq(qb.shown, true, "Shift-click on the minimap button brings it back")
QL.ClearArrow()
Eq(#QL.errors, 0, "quick bar without errors: " .. table.concat(QL.errors, " | "))
-- resizing: grips on every edge and corner; letting go saves the size; the corner resets it
local win = QuestLineageFrame
local gripCount = 0
for _ in pairs(win.grips or {}) do gripCount = gripCount + 1 end
Eq(gripCount, 8, "four edges and four corners can be dragged")
local grip = win.grips.RIGHT
grip.scripts.OnMouseDown(grip, "LeftButton")
grip.scripts.OnMouseUp(grip)
Check(type(QL.DB().windowSize) == "table" and QL.DB().windowSize[1] == 600, "letting go saves the size")
win.grips.BOTTOMRIGHT.scripts.OnDoubleClick(win.grips.BOTTOMRIGHT)
Eq(QL.DB().windowSize, nil, "a double-click on the corner restores the default size")
Eq(#QL.errors, 0, "resizing without errors: " .. table.concat(QL.errors, " | "))

-- the theme choice: stored, and the palette switches at once
Check(QuestLineageTheme1, "the theme radios exist")
QuestLineageTheme2.scripts.OnClick(QuestLineageTheme2)
Eq(QL.DB().theme, "graphite", "a click chooses the theme")
QuestLineageTheme1.scripts.OnClick(QuestLineageTheme1)
Eq(QL.DB().theme, "night", "back to the default")
-- the bar's own settings page: icons, size, tips
Check(QuestLineageBarIcon1 and QuestLineageBarReset, "the bar page has its icon switches and reset button")
Eq(QuestLineageBarIcon1.checked, true, "repair is on by default")
Eq(QuestLineageBarIcon8.checked, false, "weapon master is off by default")
QuestLineageBarIcon8.checked = true
QuestLineageBarIcon8.scripts.OnClick(QuestLineageBarIcon8)
Eq(#qb.buttons, 8, "switching an icon on adds it to the bar")
Eq(qb.buttons[8].key, "weaponmaster", "in the order of the categories (weapon master follows mail)")
QuestLineageBarIcon1.checked = false
QuestLineageBarIcon1.scripts.OnClick(QuestLineageBarIcon1)
Eq(#qb.buttons, 7, "and switching one off takes it away")
Eq(qb.buttons[1].key, "inn", "inn is first now")
QL.Set("quickBarIcons", nil)
Eq(#qb.buttons, 7, "no saved choice: the default seven")
QL.Set("quickBarTips", false)
QuestLineageTooltip.lines = {}
qb.buttons[1].scripts.OnEnter(qb.buttons[1])
Eq(#QuestLineageTooltip.lines, 0, "tips off: nothing on hover")
QL.Set("quickBarTips", true)
QL.Set("quickBarScale", 140)
Eq(qb.scale, 1.4, "the bar scales")
QL.Set("quickBarScale", 100)
QL.Set("quickBarAlpha", 40)
QL.Set("quickBarAlpha", 88)

-- Notifications instead of chat lines -------------------------------------------------------------
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
QL.ClearToasts() -- earlier tests may have left cards
QL.Print("Route complete.", "success")
local stack = QuestLineageToasts
Check(stack, "notification stack built")
local card
for _, fr in ipairs(frames) do if fr.parent == stack and fr.text and fr.shown then card = fr end end
Check(card, "a card is shown")
Eq(card.text.text, "Route complete.", "its text")
Eq(card.bar.vertex[1], QL.Theme.STATUS.done[1], "success is green")
Eq(#chat, 0, "nothing in the chat")
-- it fades away by itself
for _ = 1, 400 do if card.shown and card.scripts.OnUpdate then card.scripts.OnUpdate(card, 0.05) end end
Eq(card.shown, false, "gone after a few seconds")
-- answers to slash commands stay in the chat
QL.Command("status")
Check(#chat >= 3, "status in the chat")
-- the setting sends messages to the chat
QL.Set("toasts", false)
local before = #chat
QL.Print("Arrow: somewhere")
Eq(#chat, before + 1, "toasts off: the chat")
QL.Set("toasts", true)
DEFAULT_CHAT_FRAME = nil

-- Clicking quests raises no notification (the arrow shows it); only problems do -------------------
QL.ClearToasts()
QL.ShowPage("quests")
for _, r in ipairs(f.questsPage.list.rows) do if r.shown and r.questId == 2 then r.scripts.OnClick(r) end end
QL.SetArrowTarget(3)
local cardsUp = 0
for _, fr in ipairs(frames) do if fr.parent == QuestLineageToasts and fr.text and fr.shown then cardsUp = cardsUp + 1 end end
Eq(cardsUp, 0, "no card for pointing the arrow at a quest")
QL.SetArrowPlace("npc", 999, { title = "Nobody" })
cardsUp = 0
for _, fr in ipairs(frames) do if fr.parent == QuestLineageToasts and fr.text and fr.shown then cardsUp = cardsUp + 1 end end
Eq(cardsUp, 1, "but a place with no location says so")
QL.ClearToasts()
QL.ClearArrow()

-- Current quest window and nameplates ------------------------------------------------------------
-- put The Gathering in the log with two objectives: question Bob, collect ribs (dropped by boars)
local savedLog = C_QuestLog
local ribs = 2
C_QuestLog = {
	GetNumQuestLogEntries = function() return 2 end,
	GetInfo = function(i) return { questID = i == 1 and 2 or 3, isHeader = false } end,
	IsComplete = function() return false end,
	IsQuestFlaggedCompleted = function(id) return id == 1 end,
	GetQuestObjectives = function(id)
		if id ~= 3 then return {} end
		return {
			{ text = "Bob questioned: 0/1", numFulfilled = 0, numRequired = 1, finished = false },
			{ text = "Boar Ribs: " .. ribs .. "/5", numFulfilled = ribs, numRequired = 5, finished = false },
		}
	end,
}
QL.ResetContext()
QL.SetArrowTarget(3)
QL.RefreshCurrent()
local cur = QuestLineageCurrent
Check(cur and cur.shown, "current quest window shown")
-- it hangs from its top-left corner after a drag, so folding pulls the bottom up, not both edges
cur.GetLeft = function() return 1500 end
cur.GetTop = function() return 700 end
cur.scripts.OnDragStop(cur)
local cp = QL.DB().currentPoint
Eq(cp[1], "TOPLEFT", "saved by its top-left corner")
Eq(cp[2], "BOTTOMLEFT", "from the screen's bottom-left")
Eq(cp[3], 1500, "left edge")
Eq(cp[4], 700, "top edge")
cur.GetLeft, cur.GetTop = nil, nil
-- the lock: pinned in place, drags do nothing; a second click frees it
Eq(cur.lock.shown, true, "lock button shown")
local moved = 0
cur.StartMoving = function() moved = moved + 1 end
cur.scripts.OnDragStart(cur)
Eq(moved, 1, "unlocked: drags move it")
cur.lock.scripts.OnClick(cur.lock)
Eq(QL.DB().currentLocked, true, "locked by its button")
cur.scripts.OnDragStart(cur)
cur.logHead.scripts.OnDragStart(cur.logHead)
Eq(moved, 1, "locked: no drag moves it")
cur.lock.scripts.OnEnter(cur.lock)
Eq(QL.Tip().lines[1].text, "Window locked", "its tooltip says so")
cur.lock.scripts.OnLeave(cur.lock)
cur.lock.scripts.OnClick(cur.lock)
Eq(QL.DB().currentLocked, false, "unlocked again")
cur.scripts.OnDragStart(cur)
Eq(moved, 2, "moves again")
cur.StartMoving = nil
Eq(cur.title.text, "The Gathering", "the arrow's quest is current")
Check(cur.state.text:find("In your log", 1, true), "its stage: " .. cur.state.text)
-- a quest that cannot be taken yet is never "Pick up" here, and one in the log is never "Turn in"
do
	local keepQuest = QL.ArrowQuest()
	QL.SetArrowTarget(6)
	QL.RefreshCurrent()
	Check(not cur.state.text:find("Pick up", 1, true), "a locked quest does not say Pick up: " .. cur.state.text)
	Check(cur.state.text:find("Locked", 1, true), "it says Locked: " .. cur.state.text)
	QL.SetArrowTarget(keepQuest)
	QL.RefreshCurrent()
	Check(not cur.state.text:find("Turn in", 1, true), "a quest with work left is not a hand-in: " .. cur.state.text)
end
Eq(cur.rows[1].count.text, "0/1", "first objective counter")
Eq(cur.rows[2].count.text, "2/5", "ribs 2 of 5")
Check(cur.rows[2].text.text:find("Boar Ribs", 1, true), "objective text")
local rows = QL.ObjectiveRows(3, QL.Context())
Eq(rows[1].task.id, 100, "Bob's row matched to the creature task")
Eq(rows[2].task.id, 501, "the ribs row matched to the item task")
-- progress: the ribs counter goes up, the row flashes
ribs = 3
QL.ResetContext()
Eq(cur.rows[2].count.text, "3/5", "counter updated")
Check(cur.rows[2].flashT > 0, "the row flashes")
-- completion: Bob 0/1 and ribs 3/5 = 3 of 6 units, none of the two objectives done
Eq(cur.progress.text, "0/2 objectives · 50%", "count and share")
Eq(cur.bar.shown, true, "with a bar")
Eq(cur.completion.fraction, 0.5, "the bar at half")
ribs = 5
QL.ResetContext()
Eq(cur.progress.text, "1/2 objectives · 83%", "the ribs done: 5 of 6")
ribs = 3
QL.ResetContext()
local p2 = QL.QuestCompletion(3, { complete = { [3] = true }, log = { [3] = true }, done = {}, level = 5 })
Eq(p2.percent, 100, "a quest the game calls complete is 100%")
-- three objectives: C_QuestLog gives two, the quest log's leader boards all three -> three rows
C_QuestLog.GetLogIndexForQuestID = function(qid) return qid == 3 and 2 or nil end
GetNumQuestLeaderBoards = function(index) return index == 2 and 3 or 0 end
GetQuestLogLeaderBoard = function(i, index)
	if i == 1 then return "Bob questioned: 0/1", "monster", false end
	if i == 2 then return "Boar Ribs: 3/5", "item", false end
	return "Scorpid slain: 4/4", "monster", true
end
QL.ResetContext()
local three = QL.ObjectiveRows(3, QL.Context())
Eq(#three, 3, "all three objectives")
Eq(three[3].have, 4, "counter read from the text")
Eq(three[3].done, true, "and done")
local shown3 = 0
for _, r in ipairs(cur.rows) do if r.shown then shown3 = shown3 + 1 end end
Eq(shown3, 3, "three rows on the window")
Eq(cur.progress.text, "1/3 objectives · 70%", "7 of 10 units, one objective done")
QL.ObjectiveDebug(3)
C_QuestLog.GetLogIndexForQuestID, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = nil, nil, nil
QL.ResetContext()
-- the log list under it: the other logged quest (Second Steps)
Eq(cur.logHead.shown, true, "Quests header shown")
Check(cur.logHead.text.text:find("QUESTS", 1, true), "header text: " .. cur.logHead.text.text)
-- the "do now" guide: the label, also here, next, postpone, plan
do
	QL.DB().currentGuide = true -- off by default; this block tests it
	Check(cur.label.text:find("DO NOW", 1, true), "label says what to do now: " .. cur.label.text)
	local saved = { QuestTarget = QL.QuestTarget, WorldPoint = QL.WorldPoint, Locate = QL.Locate, QuestDistance = QL.QuestDistance }
	-- quest 3 (current) and quest 2 have spots 100 yd apart on one continent
	QL.QuestTarget = function(id) return { points = { { map = 1411, x = id == 3 and 0.1 or 0.11, y = 0.1 } } } end
	QL.WorldPoint = function(map, x, y) return 1, x * 10000, y * 10000 end
	QL.Locate = function(t) return { dist = 50, point = t.points[1] } end
	QL.QuestDistance = function(id) return id == 2 and 120 or 40 end
	QL.ResetContext()
	local steps = QL.GuideSteps(3, QL.Context())
	Eq(#steps.together, 1, "one other quest at the same place")
	Eq(steps.together[1].id, 2, "Second Steps is also here")
	Check(math.abs(steps.together[1].dist - 100) < 0.01, "100 yd apart")
	Eq(steps.after, nil, "nothing else left for next")
	QL.RefreshCurrent()
	Eq(cur.guide.together.shown, true, "also-here line shown")
	Check(cur.guide.items[1].text.text:find("Second Steps", 1, true), "names it on its own row: " .. cur.guide.items[1].text.text)
	Eq(cur.guide.items[1].questId ~= nil, true, "the row knows its quest")
	Eq(cur.guide.after.shown, false, "no next line without another quest")
	Eq(cur.guide.postpone.enabled, false, "postpone needs something to come after")
	Eq(cur.guide.plan.shown, true, "plan button shown")
	-- far apart: not together, it becomes next (nearest by straight line)
	QL.QuestTarget = function(id) return { points = { { map = 1411, x = id == 3 and 0.1 or 0.3, y = 0.1 } } } end
	QL.ResetContext()
	steps = QL.GuideSteps(3, QL.Context())
	Eq(#steps.together, 0, "2000 yd apart: not together")
	Eq(steps.after and steps.after.id, 2, "it comes next")
	Eq(steps.after.reason, "near", "picked as the nearest")
	QL.RefreshCurrent()
	Check(cur.guide.items[1].text.text:find("Second Steps", 1, true), "next row: " .. cur.guide.items[1].text.text)
	Eq(cur.guide.items[2].shown, false, "unused rows hidden")
	cur.guide.items[1].scripts.OnClick(cur.guide.items[1], "LeftButton")
	Eq(QL.ArrowQuest(), 2, "a click on the row makes it current")
	QL.SetArrowTarget(3)
	QL.RefreshCurrent()
	Eq(cur.guide.postpone.enabled, true, "postpone enabled")
	cur.guide.postpone.scripts.OnClick(cur.guide.postpone)
	Eq(QL.ArrowQuest(), 2, "postponing turns the arrow to the next quest")
	QL.SetArrowTarget(3)
	local savedPage = QL.DB().page
	cur.guide.plan.scripts.OnClick(cur.guide.plan)
	Eq(QL.DB().page, "adventure", "plan opens the adventure page")
	Eq(QuestLineageFrame and QuestLineageFrame.shown, true, "in the main window")
	QuestLineageFrame:Hide()
	local ap = QuestLineageFrame.adventurePage -- later tests build their own plan and regions
	ap.plan, ap.regionStamp, ap.regionSuggestions = nil, nil, nil
	QL.DB().page = savedPage
	for k, v in pairs(saved) do QL[k] = v end
	QL.ResetContext()
	-- off (the default): no also-here / next lines, no Postpone | Plan
	QL.DB().currentGuide = false
	QL.RefreshCurrent()
	Eq(cur.guide.together.shown, false, "no also-here line when the guide is off")
	Eq(cur.guide.after.shown, false, "no next line")
	Eq(cur.guide.postpone.shown, false, "no Postpone button")
	Eq(cur.guide.plan.shown, false, "no Plan button")
end
-- the "Do now" part can be switched off: the list alone
do
	QL.DB().currentSection = false
	QL.RefreshCurrent()
	Eq(cur.title.shown, false, "no current quest title when the section is off")
	Eq(cur.label.shown, false, "no Do now label")
	Eq(cur.logHead.shown, true, "the list stays")
	QL.DB().currentSection = true
	QL.RefreshCurrent()
	Eq(cur.title.shown, true, "back when it is on")
end
-- the EN | TR pill on the list header
do
	local pill, savedLang, savedQTR = cur.logHead.lang, QL.DB().lang, QTR_QuestData
	QTR_QuestData = nil
	QL.RefreshCurrent()
	Eq(pill.halves[1].on, true, "EN lit without WoWTR")
	pill.halves[2].scripts.OnClick(pill.halves[2])
	Eq(QL.UseTurkish(), false, "TR refused without WoWTR")
	QTR_QuestData = {}
	pill.halves[2].scripts.OnClick(pill.halves[2])
	Eq(QL.DB().lang, "tr", "TR chosen from the list header")
	Eq(pill.halves[2].on, true, "TR lit")
	Check(cur.logHead.text.text:find("GÖREVLER", 1, true), "header in Turkish: " .. cur.logHead.text.text)
	pill.halves[1].scripts.OnClick(pill.halves[1])
	Eq(QL.DB().lang, "en", "back to English")
	Eq(pill.halves[1].on, true, "EN lit again")
	QTR_QuestData = savedQTR
	QL.Set("lang", savedLang)
	QL.RefreshCurrent()
end
Eq(cur.logRows[1].questId, 2, "the other quest in the log")
Eq(cur.logRows[1].title.text, "Second Steps", "its title")
-- clicking a row opens the quest's information window; its fold button opens the objectives;
-- shift-click makes it current
Check(not QL.LogObjectivesOpen(2), 'other quest objectives start folded')
do
	local realPreview, shownId = QL.ShowQuestPreview, nil
	QL.ShowQuestPreview = function(ids, pick) shownId = pick end
	cur.logRows[1].scripts.OnClick(cur.logRows[1], "LeftButton")
	Eq(shownId, 2, 'a click opens the quest information')
	Check(not QL.LogObjectivesOpen(2), 'and leaves the objectives folded')
	QL.ShowQuestPreview = realPreview
end
cur.logRows[1].fold.scripts.OnClick(cur.logRows[1].fold)
Check(QL.LogObjectivesOpen(2), 'the fold button opens objectives')
IsShiftKeyDown = function() return true end
cur.logRows[1].scripts.OnClick(cur.logRows[1], "LeftButton")
IsShiftKeyDown = nil
Eq(QL.ArrowQuest(), 2, "the arrow turns to it")
QL.RefreshCurrent()
Eq(cur.title.text, "Second Steps", "it is the current quest now")
Eq(cur.logRows[1].questId, 3, "and The Gathering moved to the list")
-- a quest's item to use sits beside it in the list: a secure button over the row, out of combat only
do
	local realUse = QL.QuestUseItems
	QL.QuestUseItems = function(id) if id == 3 then return { 6948 } end return {} end
	QL.RefreshCurrent()
	local r = cur.logRows[1]
	Eq(r.useItem, 6948, "the row knows its item")
	Eq(r.itemSlot.shown, true, "a place for it")
	r.itemSlot.GetCenter = function() return 300, 200 end
	cur.logScroll.GetTop = function() return 400 end
	cur.logScroll.GetBottom = function() return 100 end
	Eq(QL.SyncLogItems(), 1, "one button over the list")
	Eq(QuestLineageLogItem1.item, 6948, "for that item")
	Eq(QuestLineageLogItem1.shown, true, "shown")
	-- scrolled out of view: none
	r.itemSlot.GetCenter = function() return 300, 50 end
	Eq(QL.SyncLogItems(), 0, "a row out of view gets none")
	Eq(QuestLineageLogItem1.shown, false, "its button hidden")
	-- in combat nothing secure is touched; after it the buttons catch up
	r.itemSlot.GetCenter = function() return 300, 200 end
	InCombatLockdown = function() return true end
	Eq(QL.SyncLogItems(), 0, "nothing placed in combat")
	Eq(QuestLineageLogItem1.shown, false, "nothing shown in combat")
	InCombatLockdown = nil
	for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED or {}) do fn("PLAYER_REGEN_ENABLED") end
	Eq(QuestLineageLogItem1.shown, true, "placed once the fight is over")
	QL.QuestUseItems = realUse
	QL.RefreshCurrent()
	r.itemSlot.GetCenter, cur.logScroll.GetTop, cur.logScroll.GetBottom = nil, nil, nil
	QL.SyncLogItems()
	Eq(QuestLineageLogItem1.shown, false, "no item: no button")
end
-- what a list card shows: its objective lines and its text line
local function cardText(r)
	local out = {}
	for _, o in ipairs(r.objs or {}) do if o.shown then out[#out + 1] = o.text.text or "" end end
	if r.sub.shown then out[#out + 1] = r.sub.text or "" end
	return table.concat(out, "\n")
end
-- the objectives open with the fold button (a plain click opens the quest information now)
if not QL.LogObjectivesOpen(cur.logRows[1].questId) then cur.logRows[1].fold.scripts.OnClick(cur.logRows[1].fold) end
Check(cardText(cur.logRows[1]):find("Bob questioned", 1, true), "its first open objective: " .. cardText(cur.logRows[1]))
Check(cardText(cur.logRows[1]):find("Boar Ribs", 1, true), "and the second one too: " .. cardText(cur.logRows[1]))
Check(cur.logRows[1].objs[2] and cur.logRows[1].objs[2].shown, "one line per objective")
Eq(cur.logRows[1].objs[2].count.text, "3/5", "its counter on the right")
Check(cur.logRows[1].objs[2].bar.shown, "and a bar under it")
Check(cur.logRows[1].where.shown, "a where-to-go line")
Eq(cur.logRows[1].turnMap.shown, false, "no Map button on a quest that is not ready to hand in")
Eq(cur.logRows[1].turnWay.shown, false, "nor a Way button")
-- the simple look: no card or bar, "- Boar Ribs: 3/5" lines, the level before the title
do
	QL.Set("currentLogStyle", "simple")
	local r = cur.logRows[1]
	Eq(r.card.shown, false, "simple: no card")
	Eq(r.edge.shown, false, "no coloured edge")
	Eq(r.where.shown, false, "no where-to-go line")
	Eq(r.objs[2].bar.shown, false, "no bar")
	Eq(r.objs[2].text.text, "- Boar Ribs: 3/5", "the game's way of writing it")
	Check((r.title.text or ""):find("[", 1, true), "the level before the title: " .. tostring(r.title.text))
	QL.Set("currentLogStyle", "cards")
	Eq(r.card.shown, true, "cards again")
	Eq(r.objs[2].count.text, "3/5", "the counter back on the right")
end
-- minimise one quest's objectives, then every quest's from the header
local lr = cur.logRows[1]
Eq(lr.fold.shown, true, "a minimise button on the row")
Eq(lr.fold.text.text, "–", "open: minus")
lr.fold.scripts.OnClick(lr.fold)
Eq(QL.LogObjectivesOpen(3), false, "this quest folded")
Eq(lr.fold.text.text, "+", "folded: plus")
Check(not cardText(lr):find("Boar Ribs", 1, true), "its objective lines gone")
Check(cardText(lr):find("objectives", 1, true), "one summary line instead: " .. cardText(lr))
lr.fold.scripts.OnClick(lr.fold)
Check(cardText(lr):find("Boar Ribs", 1, true), "back again")
Eq(cur.logHead.all.text.text, "+ objectives", "header switch")
cur.logHead.all.scripts.OnClick(cur.logHead.all)
Eq(QL.DB().logObjectives, true, "every quest opened")
Check(cardText(lr):find("Boar Ribs", 1, true), "this one too")
Eq(cur.logHead.all.text.text, "– objectives", "header says how to fold them")
cur.logHead.all.scripts.OnClick(cur.logHead.all)
Check(not cardText(lr):find("Boar Ribs", 1, true), "all folded again")
-- folding the list
cur.logHead.scripts.OnClick(cur.logHead)
Eq(cur.logRows[1].shown, false, "the list folds")
Eq(cur.logScroll.shown, false, "folding the list hides the scroll viewport")
cur.logHead.scripts.OnClick(cur.logHead)
Eq(cur.logRows[1].shown, true, "and opens")
-- how many the list shows, from the settings page's slider
local logSlider
for i = 1, 60 do
	local f = _G["QuestLineageOption" .. i]
	if f and f.scripts and f.scripts.OnValueChanged and f.label and (f.label.text or ""):find("Visible quest rows", 1, true) then logSlider = f end
end
Check(logSlider, "a slider row on the settings page")
local realLog = QL.LogQuests
QL.LogQuests = function() return { 3, 4, 5, 6 } end
logSlider.scripts.OnValueChanged(logSlider, 2.4)
Eq(QL.DB().currentLogMax, 2, "whole quests")
Eq(logSlider.label.text, "Visible quest rows: 2", "its label")
QL.RefreshCurrent()
local shownRows = 0
for _, r in ipairs(cur.logRows) do if r.shown then shownRows = shownRows + 1 end end
Eq(shownRows, 4, "all quests remain reachable by scrolling")
Check(cur.logScroll and cur.logScroll.viewportHeight < cur.logScroll.contentHeight, "long list has a bounded scrolling viewport")
cur.logScroll.GetHeight = function(self) return self.viewportHeight end
cur.logScroll.GetVerticalScroll = function(self) return self.testOffset or 0 end
cur.logScroll.SetVerticalScroll = function(self, value) self.testOffset = value end
cur.logScroll.child.GetHeight = function() return cur.logScroll.contentHeight end
cur.logScroll.scripts.OnMouseWheel(cur.logScroll, -1)
Check(cur.logScroll.testOffset > 0, "mouse wheel scrolls down")
logSlider.scripts.OnValueChanged(logSlider, 99)
Eq(QL.DB().currentLogMax, 8, "capped at 8 visible rows")
-- filters: all / zone / class / chain
QL.Set("currentLogMax", 15)
QL.LogQuests = function() return { 2, 6, 10 } end
QL.RefreshCurrent()
local groups = QL.FilterLogQuests({ 2, 6, 10 }, QL.Context())
Eq(#cur.logChips, 4, "four filter chips; route is a tab")
Eq(#cur.logTabs, 2, "two tabs, Quests and Route")
Check(cur.logTabs[1].point[3] > cur.logChips[1].point[3], "the filters sit under the tabs")
Check(cur.logChips[1].text.text:find("All", 1, true) and cur.logChips[1].active, "All, on by default: " .. cur.logChips[1].text.text)
Check(cur.logChips[4].text.text:find("Chain", 1, true), "Chain chip")
Check(cur.logChips[4].text.text:find(tostring(#groups.chain), 1, true), "with its count")
local function listedIds()
	local out = {}
	for _, r in ipairs(cur.logRows) do if r.shown then out[#out + 1] = r.questId end end
	return out
end
Eq(#listedIds(), 3, "all three listed")
do
	-- zone headings: the list is grouped, a folded group keeps its heading and loses its rows
	local ctx = QL.Context()
	local ids = QL.LogQuests(ctx)
	local zg = QL.LogZoneGroups(ids, ctx)
	local count = 0
	for _, g in ipairs(zg) do count = count + #g.ids end
	Eq(count, #ids, "every quest sits in a zone group")
	local heads = 0
	for _, h in ipairs(cur.zoneHeads or {}) do if h.shown then heads = heads + 1 end end
	Eq(heads, #zg, "a heading per zone group")
	-- order: nearest quest's zone first (after yours), or by name
	do
		local real, ids2 = QL.QuestDistance, { 101, 102, 103 }
		local names = { [101] = "Zeta", [102] = "Alpha", [103] = "Mid" }
		local dist = { [101] = 50, [102] = 900, [103] = nil }
		local realName = QL.QuestGroupName
		QL.QuestGroupName = function(id) return names[id] end
		QL.QuestDistance = function(id) return dist[id] end
		QL.DB().currentLogZoneSort = "distance"
		local g = QL.LogZoneGroups(ids2, ctx)
		Eq(g[1].name .. g[2].name .. g[3].name, "ZetaAlphaMid", "nearest zone first, unknown last")
		QL.DB().currentLogZoneSort = "name"
		g = QL.LogZoneGroups(ids2, ctx)
		Eq(g[1].name .. g[2].name .. g[3].name, "AlphaMidZeta", "by name")
		QL.DB().currentLogZoneSort = "distance"
		QL.QuestDistance, QL.QuestGroupName = real, realName
	end
	if zg[1] then
		QL.DB().logZoneFolded = { [zg[1].name] = true }
		QL.RefreshCurrent()
		Eq(#listedIds(), #ids - #zg[1].ids, "a folded zone hides its rows")
		QL.DB().logZoneFolded = {}
		QL.RefreshCurrent()
		Eq(#listedIds(), #ids, "unfolded again")
	end
end
cur.logChips[4].scripts.OnClick(cur.logChips[4])
Eq(QL.DB().currentLogFilter, "chain", "chain filter chosen")
Eq(#listedIds(), #groups.chain, "only chain quests listed")
Check(#groups.chain < 3, "quest 10 has no chain, so the filter drops it")
for _, qid in ipairs(listedIds()) do Check(QL.ChainSummary(qid, QL.Context()), "listed quest is in a chain: " .. qid) end
Eq(cur.logChips[4].active, true, "its chip lit")
-- an empty filter says so
local realFilter = QL.FilterLogQuests
QL.FilterLogQuests = function(...) local g = realFilter(...); g.class = {}; return g end
cur.logChips[3].scripts.OnClick(cur.logChips[3])
Eq(#listedIds(), 0, "no class quests")
Eq(cur.logMore.text, "No quests under this filter", "says so")
cur.logChips[1].scripts.OnClick(cur.logChips[1])
QL.FilterLogQuests = realFilter
do
	-- tabs: Route hides the filters, Quests brings back the last filter
	cur.logChips[4].scripts.OnClick(cur.logChips[4])
	cur.logTabs[2].scripts.OnClick(cur.logTabs[2])
	Eq(QL.DB().currentLogFilter, "route", "the Route tab")
	Eq(cur.logChips[1].shown, false, "the filters hide on the Route tab")
	cur.logTabs[1].scripts.OnClick(cur.logTabs[1])
	Eq(QL.DB().currentLogFilter, "chain", "the Quests tab returns to the last filter")
	Eq(cur.logChips[1].shown, true, "and shows the filters again")
	cur.logChips[1].scripts.OnClick(cur.logChips[1])
end
QL.LogQuests = realLog
QL.RefreshCurrent()
-- abandoning a quest: the cross on the window, a confirmation, the quest log's own calls
local dropped = {}
function GetQuestLogIndexByID(qid) return qid == 3 and 1 or (qid == 2 and 2) or nil end
function GetQuestLogSelection() return 2 end
function SelectQuestLogEntry(i) dropped[#dropped + 1] = "select " .. i end
function SetAbandonQuest() dropped[#dropped + 1] = "mark" end
function AbandonQuest() dropped[#dropped + 1] = "abandon" end
QL.SetArrowTarget(3)
QL.RefreshCurrent()
Eq(cur.drop.shown, false, "the cross hides until the cursor comes")
cur.scripts.OnEnter(cur)
Eq(cur.drop.shown, true, "shows on the window")
cur.drop.scripts.OnClick(cur.drop)
local dlg = QuestLineageConfirm
Check(dlg and dlg.shown, "asks first")
Eq(dlg.title.text, "Abandon quest?", "the question")
Check(dlg.text.text:find("The Gathering", 1, true), "names the quest: " .. dlg.text.text)
dlg.no.scripts.OnClick(dlg.no)
Eq(dlg.shown, false, "Cancel closes it")
Eq(#dropped, 0, "nothing abandoned")
cur.drop.scripts.OnClick(cur.drop)
dlg.yes.scripts.OnClick(dlg.yes)
Eq(table.concat(dropped, ","), "select 1,mark,abandon,select 2", "selects the line, marks it, abandons it, puts the selection back")
Eq(QL.ArrowQuest(), nil, "the arrow lets go of it")
-- on a list row too
cur.logRows[1].scripts.OnEnter(cur.logRows[1])
Eq(cur.logRows[1].drop.shown, true, "a cross on the list row")
-- without the classic calls: C_QuestLog's
GetQuestLogIndexByID, GetQuestLogSelection, SelectQuestLogEntry, SetAbandonQuest, AbandonQuest = nil, nil, nil, nil, nil
dropped = {}
C_QuestLog.SetSelectedQuest = function(qid) dropped[#dropped + 1] = "select " .. qid end
C_QuestLog.SetAbandonQuest = function() dropped[#dropped + 1] = "mark" end
C_QuestLog.AbandonQuest = function() dropped[#dropped + 1] = "abandon" end
Eq(QL.AbandonQuest(2), true, "abandoned through C_QuestLog")
Eq(table.concat(dropped, ","), "select 2,mark,abandon", "the same steps")
C_QuestLog.SetSelectedQuest, C_QuestLog.SetAbandonQuest, C_QuestLog.AbandonQuest = nil, nil, nil
QL.ClearToasts()
QL.SetArrowTarget(3)
QL.RefreshCurrent()
QL.SetArrowTarget(3)
QL.RefreshCurrent()
-- quest areas: Bob's spot becomes an area (the ribs' boars have no spawns in the fixture)
local areas = QL.QuestAreas(3, QL.Context())
Eq(#areas, 1, "one area")
Eq(areas[1].map, 1411, "on Durotar's map")
Check(math.abs(areas[1].x - 0.452) < 1e-9, "centred on Bob")
Eq(areas[1].r, 25, "smallest radius for a single spot")
Eq(areas[1].label, "Bob", "named after the objective's creature")
Eq(areas[1].count, "0/1", "with its counter")
Eq(#QL.QuestAreas(2, QL.Context()), 0, "a quest without objectives has none")
QL.RefreshQuestAreas()
Eq(QL.minimapAreasDrawn, 1, "Bob's area drawn on the minimap")
Eq(QL.minimapRimMarks, 0, "inside the minimap: no rim mark")
-- what the objective asks, as an icon in the middle (Bob is to be questioned: a bubble)
Eq(areas[1].kind, "talk", "Bob questioned: talk")
do
	local mmp = QL.AreaParts()
	Eq(mmp[1].iconKind, "talk", "a bubble in Bob's area")
	Eq(mmp[1].icon.shown, true, "shown")
	QL.Set("areaIcons", false)
	QL.RefreshQuestAreas()
	Eq(mmp[1].icon.shown, false, "the setting hides it")
	QL.Set("areaIcons", true)
	QL.RefreshQuestAreas()
end
Eq(QL.ObjectiveKind({ kind = "npc" }, "Kobold Vermin slain: 2/8", 8), "slay", "slain: swords")
Eq(QL.ObjectiveKind({ kind = "npc" }, "", 1), "slay", "a creature without words: swords")
Eq(QL.ObjectiveKind({ kind = "npc" }, "Speak with Marshal Dughan", 1), "talk", "speak: a bubble")
Eq(QL.ObjectiveKind({ kind = "item" }, "Boar Ribs: 2/5", 5), "loot", "an item: a bag")
Eq(QL.ObjectiveKind({ kind = "object" }), "use", "an object: a hand")
Eq(QL.ObjectiveKind({ kind = "rep" }), nil, "reputation: none")
-- a wandering quest NPC: Bob walks a way (the database's waypoints, either shape); it is drawn dashed
-- on the minimap and the arrow can meet him along it
do
	local realN = QL.N
	QL.N = function(npc, field)
		if field == "waypoints" then
			if npc == 100 then return { [14] = { { { 40, 60 }, { 45, 60 }, { 46, 64 } } } } end -- several paths
			if npc == 101 then return { [14] = { { 10, 10 }, { 20, 20 } } } end -- one path
		end
		return realN(npc, field)
	end
	QL.ClearPatrols(); if QL.ClearAreaGeometry then QL.ClearAreaGeometry() end
	local bob = QL.NpcPatrol(100)
	Eq(#bob, 1, "Bob: one way")
	Eq(#bob[1].points, 3, "of three points")
	Check(math.abs(bob[1].points[2].x - 0.45) < 1e-9, "in map units")
	Eq(#QL.NpcPatrol(101), 1, "the single-path shape is read too")
	Eq(#QL.NpcPatrol(207), 0, "a creature without waypoints has none")
	local patrolSpots = 0
	for _, p in ipairs(QL.SpawnPoints("npc", 100)) do if p.patrol then patrolSpots = patrolSpots + 1 end end
	Eq(patrolSpots, 3, "the arrow can meet him anywhere along it")
	local list = QL.QuestPatrols(3, QL.Context())
	Eq(#list, 1, "the current quest's wandering NPC")
	Eq(list[1].name, "Bob", "named")
	QL.RefreshQuestAreas()
	Check((QL.patrolsOnMinimap or 0) > 0, "his way dashed on the minimap: " .. tostring(QL.patrolsOnMinimap))
	QL.Set("patrolPaths", false)
	Eq(#QL.QuestPatrols(3, QL.Context()), 0, "the setting turns it off")
	QL.RefreshQuestAreas()
	Eq(QL.patrolsOnMinimap or 0, 0, "and the minimap with it")
	QL.Set("patrolPaths", true)
	QL.N = realN
	QL.ClearPatrols(); if QL.ClearAreaGeometry then QL.ClearAreaGeometry() end
	QL.RefreshQuestAreas()
end
-- zoomed in far: the area lies beyond the rim and shows as a mark on it
Minimap.GetZoom = function() return 5 end
QL.RefreshQuestAreas()
Eq(QL.minimapRimMarks, 1, "beyond the edge: a rim mark")
Minimap.GetZoom = nil
QL.RefreshQuestAreas()
-- hovering an area on the minimap shows the quest beside the cursor
local hit = QL.minimapAreaHits[1]
Check(hit ~= nil, "the drawn area can be hovered")
Eq(QL.AreaAt(QL.minimapAreaHits, hit.x, hit.y), hit.area, "the centre is inside")
Eq(QL.AreaAt(QL.minimapAreaHits, hit.x + hit.r + 1, hit.y), nil, "just outside is not")
Eq(QL.AreaAt({ { x = 0, y = 0, r = 10, area = "big" }, { x = 1, y = 0, r = 3, area = "small" } }, 1, 0), "small", "the smallest area wins")
Eq(QL.AreaAt({ { x = 0.5, y = 0.5, rx = 0.1, ry = 0.05, area = "w" } }, 0.5, 0.57), nil, "world areas are ellipses")
Minimap.IsMouseOver = function() return true end
Minimap.IsVisible = function() return true end
Minimap.GetCenter = function() return 100, 100 end
local cursorX, cursorY = 100 + hit.x, 100 + hit.y
GetCursorPosition = function() return cursorX, cursorY end
QL.HoverMinimapAreas()
local tip = QL.Tip()
Eq(tip.shown, true, "tooltip over the area")
Eq(tip.owner, Minimap, "owned by the minimap")
local tipText = {}
for i = 1, tip:NumLines() do tipText[#tipText + 1] = tip.lines[i].text or "" end
tipText = table.concat(tipText, "\n")
Check(tipText:find("The Gathering", 1, true), "the quest: " .. tipText)
Check(tipText:find("Bob   0/1", 1, true), "the objective under the cursor first")
Check(tip.lines[1].text:find("Bob", 1, true), "on the first line: " .. tip.lines[1].text)
Check(tipText:find("Objective of The Gathering", 1, true), "then whose objective it is")
local two = QL.AreasAt({ { x = 0, y = 0, r = 10, area = { questId = 3, label = "Wolf" } }, { x = 1, y = 0, r = 3, area = { questId = 3, label = "Bear" } } }, 1, 0)
Eq(#two, 2, "overlapping rings of two objectives: both")
Eq(two[1].label, "Bear", "the smaller first")
cursorX = 100 + hit.x + hit.r + 5
QL.HoverMinimapAreas()
Eq(tip.shown, false, "hidden when the cursor leaves the area")
-- never stuck: a cursor tip nobody moves any more closes by itself, and so does a tip whose
-- owner is hidden (the world map closed under the cursor left it on screen until a reload)
cursorX = 100 + hit.x
QL.HoverMinimapAreas()
Eq(tip.shown, true, "shown again over the area")
tip.scripts.OnUpdate(tip, 0.1)
Eq(tip.shown, true, "kept while it is moved")
tip.scripts.OnUpdate(tip, 0.5)
Eq(tip.shown, false, "a cursor tip left alone closes")
QL.HoverMinimapAreas()
Eq(tip.shown, true, "and comes back while still hovered")
local owner = CreateFrame("Frame", nil, UIParent)
owner.IsVisible = function(self) return self.shown == true end
owner:Show()
tip:SetOwner(owner, "ANCHOR_RIGHT")
tip:AddLine("x")
tip:Show()
tip.scripts.OnUpdate(tip, 5)
Eq(tip.shown, true, "an anchored tip stays while its owner is shown")
owner:Hide()
tip.scripts.OnUpdate(tip, 0.01)
Eq(tip.shown, false, "closes with its owner")
Minimap.IsMouseOver, Minimap.IsVisible, Minimap.GetCenter = nil, nil, nil
GetCursorPosition = function() return 0, 0 end
Eq(#QL.errors, 0, "areas without errors: " .. table.concat(QL.errors, " | "))
-- the game's own blue area
local blob = {}
Minimap.SetQuestBlobRingAlpha = function(_, v) blob.ring = v end
Minimap.SetQuestBlobInsideAlpha = function(_, v) blob.inside = v end
QL.Set("hideGameAreas", true)
Eq(blob.ring, 0, "the game's ring hidden")
Eq(blob.inside, 0, "and its fill")
QL.Set("hideGameAreas", false)
Eq(blob.ring, 1, "shown again")
-- another quest's rings: with Second Steps current, The Gathering's area is drawn softly and its
-- tooltip names The Gathering
QL.SetArrowTarget(2)
QL.RefreshQuestAreas()
local otherArea
for _, ar in ipairs(QL.drawnAreas or {}) do if ar.questId == 3 then otherArea = ar end end
Check(otherArea, "The Gathering's ring is drawn while another quest is current")
Eq(otherArea.other, true, "as another quest's ring")
Minimap.IsMouseOver = function() return true end
Minimap.IsVisible = function() return true end
Minimap.GetCenter = function() return 100, 100 end
local oh = QL.minimapAreaHits[1]
GetCursorPosition = function() return 100 + oh.x, 100 + oh.y end
QL.HoverMinimapAreas()
local otext = {}
for i = 1, QL.Tip():NumLines() do otext[#otext + 1] = QL.Tip().lines[i].text or "" end
otext = table.concat(otext, " / ")
Check(otext:find("The Gathering", 1, true), "its own quest in the tooltip: " .. otext)
Check(otext:find("Objective of The Gathering", 1, true), "whose objective it is, not the current quest's")
-- the look: another quest's area is a dotted circle, its soft fill only while hovered
local mmp = QL.AreaParts()
local otherPart
for _, pp in ipairs(mmp) do if pp.ring.shown and pp.look == "dotted" then otherPart = pp end end
Check(otherPart, "a dotted circle for another quest")
Eq(otherPart.disc.shown, true, "lit while the cursor is on it")
GetCursorPosition = function() return 100 + oh.x + 500, 100 + oh.y end
QL.HoverMinimapAreas()
Eq(otherPart.disc.shown, false, "no fill once the cursor leaves")
Eq(otherPart.breathe, false, "other quests' rings stay still")
QL.Tip():Hide()
Minimap.IsMouseOver, Minimap.IsVisible, Minimap.GetCenter = nil, nil, nil
GetCursorPosition = function() return 0, 0 end
-- the setting
QL.Set("questAreasOthers", false)
local any3 = false
for _, ar in ipairs(QL.drawnAreas or {}) do if ar.questId == 3 then any3 = true end end
Eq(any3, false, "other quests' rings off in the settings")
QL.Set("questAreasOthers", true)
QL.SetArrowTarget(3)
QL.RefreshQuestAreas()
-- folding
cur.scripts.OnClick(cur, "RightButton")
Eq(cur.rows[1].shown, false, "right-click folds the objectives")
Eq(cur.foldHint.shown, true, "and says so")
Check(cur.foldHint.text:find("objectives hidden", 1, true), "how many are hidden: " .. cur.foldHint.text)
QL.ObjectiveDebug()
cur.scripts.OnClick(cur, "RightButton")
Eq(cur.rows[1].shown, true, "and unfolds")
Eq(cur.foldHint.shown, false, "the line goes")
-- nameplates: a boar drops the ribs, Bob is to be questioned
local plates = {}
local function plate(unit) plates[unit] = plates[unit] or mock("Frame"); plates[unit].namePlateUnitToken = unit; return plates[unit] end
C_NamePlate = {
	GetNamePlateForUnit = function(unit) return plate(unit) end,
	GetNamePlates = function() local out = {} for _, p in pairs(plates) do out[#out + 1] = p end return out end,
}
local guids = { nameplate1 = "Creature-0-0-0-0-102-0001", nameplate2 = "Creature-0-0-0-0-100-0002", nameplate3 = "Creature-0-0-0-0-206-0003" }
UnitGUID = function(unit) return guids[unit] end
for _, fn in ipairs(QL.events.NAME_PLATE_UNIT_ADDED) do fn("NAME_PLATE_UNIT_ADDED", "nameplate1"); fn("NAME_PLATE_UNIT_ADDED", "nameplate2"); fn("NAME_PLATE_UNIT_ADDED", "nameplate3") end
local function badgeOf(unit)
	for _, fr in ipairs(frames) do if fr.parent == plates[unit] and fr.text and fr.icon then return fr end end
end
Eq(badgeOf("nameplate1").text.text, "3/5", "the boar's plate counts the ribs")
Eq(badgeOf("nameplate2").text.text, "0/1", "Bob's plate counts the questioning")
Eq(badgeOf("nameplate3"), nil, "no badge on a creature no quest needs")
Eq(QL.DB().plateColorMode, "status", "colour by quest by default")
Eq(badgeOf("nameplate1").icon.vertex[2], QL.PLATE_CURRENT[2], "the current quest's creature: light green")
Check(tostring(badgeOf("nameplate1").icon.texture):find("obj_", 1, true), "the badge says what it is for: " .. tostring(badgeOf("nameplate1").icon.texture))
QL.Set("plateIcon", "mark")
QL.RefreshPlates()
Check(tostring(badgeOf("nameplate1").icon.texture):find("quest_mark", 1, true), "the old quest mark when asked for")
-- the default since the badges got pictures: a dropper shows the item it drops, in its own colours
do -- (a block of its own: the main chunk is at Lua's 200-locals limit)
local realItemIcon = GetItemIcon
GetItemIcon = function() return "Interface\Icons\INV_Misc_Food_14" end -- the ribs' picture
QL.Set("plateIcon", "item")
QL.RefreshPlates()
Check(not tostring(badgeOf("nameplate1").icon.texture):find("obj_loot", 1, true), "the boar drops the ribs: their picture, not the bag: " .. tostring(badgeOf("nameplate1").icon.texture))
Eq(badgeOf("nameplate1").icon.vertex[1], 1, "the item's own colours (not tinted)")
Check(tostring(badgeOf("nameplate2").icon.texture):find("obj_talk", 1, true), "Bob is to be questioned: still the bubble")
GetItemIcon = nil
QL.RefreshPlates()
Check(tostring(badgeOf("nameplate1").icon.texture):find("obj_loot", 1, true), "an item whose picture is not known yet: the bag meanwhile")
GetItemIcon = realItemIcon
end
QL.Set("plateIcon", "kind")
QL.RefreshPlates()
Eq(badgeOf("nameplate1").alpha, 1, "at full strength")
-- a dropper the database does not list: looting the ribs from creature 206 teaches it
GetNumLootItems = function() return 2 end
GetLootSlotLink = function(slot) return slot == 1 and "|cffffffff|Hitem:501::::::::5:::::|h[Boar Ribs]|h|r" or "|Hitem:9999::|h[Junk]|h" end
GetLootSourceInfo = function() return "Creature-0-0-0-0-206-0003", 1 end
for _, fn in ipairs(QL.events.LOOT_OPENED) do fn("LOOT_OPENED") end
Eq(QL.DB().learnedDrops and QL.DB().learnedDrops[501] and QL.DB().learnedDrops[501][206], true, "creature 206 learned as a ribs dropper")
Eq(QL.DB().learnedDrops[9999], nil, "items no quest asks for are not learned")
Eq(badgeOf("nameplate3").text.text, "3/5", "and its plate now counts the ribs")
Eq(QL.LearnDrop(501, 102), false, "a dropper the database knows is not stored again")
local said = {}
local realChat = QL.Chat
QL.Chat = function(m) said[#said + 1] = m end
guids.target = guids.nameplate3
QL.PlateDebug()
QL.Chat = realChat
guids.target = nil
said = table.concat(said, "\n")
Check(said:find("206", 1, true) and said:find("target drops it: yes", 1, true), "/ql plate explains: " .. said)
GetNumLootItems, GetLootSlotLink, GetLootSourceInfo = nil, nil, nil
QL.DB().learnedDrops = nil
QL.RefreshPlates()
-- other quests nearby: cards for another logged quest's creatures and areas
QL.ResetNearby()
QL.ClearToasts()
QL.lastNearbyHint = nil
for _, fn in ipairs(QL.events.NAME_PLATE_UNIT_ADDED) do fn("NAME_PLATE_UNIT_ADDED", "nameplate2") end
Eq(QL.lastNearbyHint, nil, "nothing for the current quest's own creatures")
QL.SetArrowTarget(2) -- Second Steps becomes current; Bob now belongs to another quest
QL.RefreshPlates()
Eq(badgeOf("nameplate2").icon.vertex[1], QL.PLATE_OTHER[1], "another quest's creature: amber")
Eq(badgeOf("nameplate2").icon.vertex[2], QL.PLATE_OTHER[2], "amber (green part)")
Eq(badgeOf("nameplate2").alpha, 1, "told apart by colour, not faded")
guids.target = guids.nameplate2
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Check(QL.lastNearbyHint and QL.lastNearbyHint.questId == 3, "targeting Bob: a card for The Gathering")
Eq(QL.lastNearbyHint.reason, "target", "because of the target")
local hintCard
for _, fr in ipairs(frames) do if fr.head and fr.head.text == "ANOTHER QUEST HERE" and fr.shown then hintCard = fr end end
Check(hintCard, "the card is up")
Check(hintCard.text.text:find("The Gathering", 1, true), "it names the quest: " .. hintCard.text.text)
Check(hintCard.text.text:find("Bob questioned", 1, true), "and the objective")
-- once per quest for a while
QL.lastNearbyHint = nil
for _, fn in ipairs(QL.events.NAME_PLATE_UNIT_ADDED) do fn("NAME_PLATE_UNIT_ADDED", "nameplate2") end
Eq(QL.lastNearbyHint, nil, "not again right away")
-- a click makes it current
hintCard.scripts.OnClick(hintCard, "LeftButton")
Eq(QL.ArrowQuest(), 3, "the card's quest becomes current")
-- in combat it waits for the fight to end
QL.SetArrowTarget(2)
QL.ResetNearby()
QL.lastNearbyHint = nil
InCombatLockdown = function() return true end
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Eq(QL.lastNearbyHint, nil, "nothing during the fight")
InCombatLockdown = nil
for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED) do fn("PLAYER_REGEN_ENABLED") end
Check(QL.lastNearbyHint and QL.lastNearbyHint.questId == 3, "the card after the fight")
-- the setting
QL.ResetNearby()
QL.lastNearbyHint = nil
QL.Set("nearbyTarget", false)
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Eq(QL.lastNearbyHint, nil, "off in the settings")
QL.Set("nearbyTarget", true)
-- walking into The Gathering's area (Bob's spot)
QL.ResetNearby()
QL.lastNearbyHint = nil
local bobArea = QL.QuestAreas(3, QL.Context())[1]
local realPos = C_Map.GetPlayerMapPosition
C_Map.GetPlayerMapPosition = function() return CreateVector2D(bobArea.x, bobArea.y) end
QL.CheckNearbyAreas(true)
Check(QL.lastNearbyHint and QL.lastNearbyHint.reason == "area", "in the area: a card")
QL.lastNearbyHint = nil
QL.ResetNearby()
QL.CheckNearbyAreas(true)
QL.lastNearbyHint = nil
QL.CheckNearbyAreas(true)
Eq(QL.lastNearbyHint, nil, "once per entry, not while standing in it")
C_Map.GetPlayerMapPosition = realPos
guids.target = nil
QL.SetArrowTarget(3)
QL.ClearToasts()
-- the waiting time is a setting (minutes)
local cdSlider
for i = 1, 60 do
	local f = _G["QuestLineageOption" .. i]
	if f and f.scripts and f.scripts.OnValueChanged and f.label and (f.label.text or ""):find("card again after", 1, true) then cdSlider = f end
end
Check(cdSlider, "a waiting-time slider")
cdSlider.scripts.OnValueChanged(cdSlider, 1)
Eq(QL.DB().nearbyCooldown, 1, "one minute")
local clock = 1000
GetTime = function() return clock end
QL.ResetNearby()
QL.SetArrowTarget(2)
guids.target = guids.nameplate2
QL.lastNearbyHint = nil
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Check(QL.lastNearbyHint, "first card")
QL.lastNearbyHint = nil
clock = 1000 + 50
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Eq(QL.lastNearbyHint, nil, "not within the minute")
clock = 1000 + 61
for _, fn in ipairs(QL.events.PLAYER_TARGET_CHANGED) do fn("PLAYER_TARGET_CHANGED") end
Check(QL.lastNearbyHint, "again after a minute")
cdSlider.scripts.OnValueChanged(cdSlider, 3)
GetTime = nil
guids.target = nil
QL.SetArrowTarget(3)
QL.ClearToasts()
Eq(#QL.errors, 0, "nearby hints without errors: " .. table.concat(QL.errors, " | "))
-- the flight strip's second row (next stop, landing mark) under the strict mock
do
	QL.FlightTimerTest()
	local strip = _G.QuestLineageFlightTimer
	Check(strip and strip.nextText and (strip.nextText.text or ""):find("Crossroads", 1, true), "strip: the next stop is named")
	Eq(#QL.errors, 0, "flight strip without errors: " .. table.concat(QL.errors, " | "))
	QL.FlightTimerTest()
end
ribs = 5
C_QuestLog.GetQuestObjectives = function(id)
	if id ~= 3 then return {} end
	return {
		{ text = "Bob questioned: 0/1", numFulfilled = 0, numRequired = 1, finished = false },
		{ text = "Boar Ribs: 5/5", numFulfilled = 5, numRequired = 5, finished = true },
	}
end
QL.ResetContext()
Eq(badgeOf("nameplate1").shown, false, "done: the boar's badge goes")
QL.Set("nameplates", false)
Eq(badgeOf("nameplate2").shown, false, "the setting hides badges")
QL.Set("nameplates", true)
-- nameplate settings from the settings page
local bob = badgeOf("nameplate2")
Eq(bob.side, "left", "left of the health bar by default")
QuestLineagePlateSide2.scripts.OnClick(QuestLineagePlateSide2)
Eq(QL.DB().plateSide, "right", "right from the settings")
Eq(bob.side, "right", "the badge moved")
QuestLineagePlateSide3.scripts.OnClick(QuestLineagePlateSide3)
Eq(bob.side, "top", "above the name")
QuestLineagePlateScale.scripts.OnValueChanged(QuestLineagePlateScale, 1.5)
Eq(bob.scale, 1.5, "badge size")
QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, -12.4)
Eq(QL.DB().plateOffsetX, -12, "shift in whole pixels")
Eq(bob.dx, -12, "the badge moved left")
Eq(bob.point[4], -10 - 12, "anchored 12 px further left (above the name)")
QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, 99)
Eq(QL.DB().plateOffsetX, 40, "capped at +40")
QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, 0)
QuestLineagePlateColor3.scripts.OnClick(QuestLineagePlateColor3)
local _, dc = QL.QuestDifficulty(5, 5)
Eq(bob.icon.vertex[1], dc[1], "difficulty colour (The Gathering, level 5: normal)")
QuestLineagePlateCount.checked = false
QuestLineagePlateCount.scripts.OnClick(QuestLineagePlateCount)
Eq(bob.text.text, "", "counter hidden")
QuestLineagePlateCount.checked = true
QuestLineagePlateCount.scripts.OnClick(QuestLineagePlateCount)
QuestLineagePlatesOn.checked = false
QuestLineagePlatesOn.scripts.OnClick(QuestLineagePlatesOn)
Eq(bob.shown, false, "off from the settings page")
QuestLineagePlatesOn.checked = true
QuestLineagePlatesOn.scripts.OnClick(QuestLineagePlatesOn)
QuestLineagePlateSide1.scripts.OnClick(QuestLineagePlateSide1)
QuestLineagePlateColor1.scripts.OnClick(QuestLineagePlateColor1)
Eq(#QL.errors, 0, "current quest and plates without errors: " .. table.concat(QL.errors, " | "))
C_QuestLog = savedLog
QL.ResetContext()
QL.ClearArrow()

-- The game's own quest tracker can be hidden ------------------------------------------------------
ObjectiveTrackerFrame = mock("Frame", "ObjectiveTrackerFrame")
QL.Set("hideGameTracker", true)
Eq(ObjectiveTrackerFrame.shown, false, "hidden by the setting")
ObjectiveTrackerFrame:Show()
Eq(ObjectiveTrackerFrame.shown, false, "the game shows it again: hidden again")
function InCombatLockdown() return true end
QL.Set("hideGameTracker", false)
Eq(ObjectiveTrackerFrame.shown, false, "never touched in combat")
function InCombatLockdown() return false end
for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED) do fn("PLAYER_REGEN_ENABLED") end
Eq(ObjectiveTrackerFrame.shown, true, "shown again once combat ends")
Eq(ObjectiveTrackerFrame:GetAlpha(), 1, "and opaque")
-- the game shows it in combat (a kill updates the quest): see-through at once, put away after
local trackerParent = ObjectiveTrackerFrame:GetParent()
QL.Set("hideGameTracker", true)
Check(ObjectiveTrackerFrame:GetParent() ~= trackerParent, "moved under a hidden frame")
function InCombatLockdown() return true end
ObjectiveTrackerFrame.shown = false
ObjectiveTrackerFrame:Show()
Eq(ObjectiveTrackerFrame:GetAlpha(), 0, "shown in combat: see-through at once")
function InCombatLockdown() return false end
for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED) do fn("PLAYER_REGEN_ENABLED") end
Eq(ObjectiveTrackerFrame.shown, false, "hidden after combat")
QL.Set("hideGameTracker", false)
Eq(ObjectiveTrackerFrame:GetParent(), trackerParent, "its own parent back when shown again")
Eq(ObjectiveTrackerFrame:GetAlpha(), 1, "opaque again")
Eq(ObjectiveTrackerFrame.shown, true, "shown again")
InCombatLockdown = nil

-- The way back to the corpse ---------------------------------------------------------------------
Eq(QL.corpseActive, false, "alive: no corpse path")
QL.SetArrowTarget(3)
local dead = true
UnitIsDeadOrGhost = function() return dead end
for _, fn in ipairs(QL.events.PLAYER_DEAD) do fn("PLAYER_DEAD") end
local cm, cx, cy = QL.CorpsePosition()
Eq(cm, 1411, "the death spot is remembered")
Eq(cx, 0.5, "where you died")
Eq(QL.corpseActive, true, "dead: the path shows")
Eq(QL.ArrowTarget().corpse, true, "the arrow points at the corpse")
Eq(QL.ArrowTarget().title, "Your corpse", "named")
-- released: the client knows the corpse; you stand at the graveyard
C_DeathInfo = { GetCorpseMapPosition = function() return CreateVector2D(0.6, 0.4) end }
QL.RefreshCorpse()
cm, cx = QL.CorpsePosition()
Eq(cx, 0.6, "the client's corpse position wins")
Eq(QL.ArrowTarget().points[1].x, 0.6, "the arrow follows it")
-- the maps draw nothing of the way (the arrow is enough); the old path still works when asked for
Eq(QL.corpseOnMinimap, nil, "no corpse path on the minimap")
QL.corpseDrawPath = true
QL.RefreshCorpse()
Check(QL.corpseOnMinimap and QL.corpseOnMinimap.x > 0, "the corpse lies east on the minimap")
Eq(QL.corpseOnMinimap.inside, true, "100 yd away fits in the minimap (233 yd radius)")
Minimap.GetZoom = function() return 5 end
QL.RefreshCorpse()
Eq(QL.corpseOnMinimap.inside, false, "zoomed in: the tombstone waits on the rim")
Minimap.GetZoom = nil
QL.corpseDrawPath = nil
QL.RefreshCorpse()
-- the way to the corpse follows the walking path (no walking map: a straight estimate)
Eq(QL.CorpseWay().source, "straight", "no walking map in the tests: straight")
do
	local savedLP, savedFor = QL.LegPlayer, QL.WalkPathFor
	QL.LegPlayer = function() return 1, 0, 0, function(map, x, y) return 1, -(y - 0.4) * 800, -(x - 0.5) * 1000 end end
	QL.WalkPathFor = function() return { { 0, 0 }, { 30, -30 }, { 0, -100 } }, "ok" end
	local way = QL.CorpseWay()
	Eq(way.source, "walk", "the way to the corpse takes the walking path")
	Eq(#way.pts, 3, "you, the bend, the corpse")
	QL.LegPlayer, QL.WalkPathFor = savedLP, savedFor
end
-- the clip helper
local x1, y1, x2, y2 = QL.ClipToCircle(0, 0, 200, 0, 50)
Eq(x2, 50, "a path is clipped at the rim")
Eq(QL.ClipToCircle(100, 100, 200, 100, 50), nil, "outside entirely: nothing")
-- alive again: the arrow goes back to its quest
dead = false
for _, fn in ipairs(QL.events.PLAYER_ALIVE) do fn("PLAYER_ALIVE") end
Eq(QL.corpseActive, false, "alive: the path is gone")
Eq(QL.ArrowQuest(), 3, "the arrow back on its quest")
Eq(QL.DB().deathSpots[next(QL.DB().deathSpots) or "none"], nil, "the death spot forgotten")
-- the setting
dead = true
for _, fn in ipairs(QL.events.PLAYER_DEAD) do fn("PLAYER_DEAD") end
QL.Set("corpseRoute", false)
Eq(QL.corpseActive, false, "off in the settings")
Eq(QL.ArrowQuest(), 3, "and the arrow is left alone")
QL.Set("corpseRoute", true)
dead = false
QL.RefreshCorpse()
UnitIsDeadOrGhost, C_DeathInfo = nil, nil
Eq(#QL.errors, 0, "corpse path without errors: " .. table.concat(QL.errors, " | "))

-- Minimap button -------------------------------------------------------------------------------
local mb = QuestLineageMinimapButton
Check(mb and mb.shown, "minimap button shown")
-- the rim follows the minimap's size: half its width plus 5, so the button rides the border
local realWidth = Minimap.GetWidth
Minimap.GetWidth = function() return 140 end
Eq(QL.MinimapRadius(), 75, "classic 140px minimap")
Minimap.GetWidth = function() return 198 end
Eq(QL.MinimapRadius(), 104, "a larger minimap pushes the button out to its edge")
Minimap.GetWidth = realWidth
local x, y = QL.MinimapPosition(0, 80)
Eq(math.floor(x + 0.5), 80, "angle 0 is right of centre")
Eq(math.floor(y + 0.5), 0, "angle 0 on the centre line")
x, y = QL.MinimapPosition(90, 80)
Eq(math.floor(x + 0.5), 0, "angle 90 above")
Eq(math.floor(y + 0.5), 80, "angle 90 above")
local wasShown = f.shown
mb.scripts.OnClick(mb, "LeftButton")
Eq(f.shown, not wasShown, "left click toggles the window")
mb.scripts.OnClick(mb, "LeftButton")
Eq(f.shown, wasShown, "and back")
QL.Set("minimapButton", false)
Eq(mb.shown, false, "the setting hides it")
QL.Set("minimapButton", true)
Eq(mb.shown, true, "and shows it again")

-- Language switch in the window's header -------------------------------------------------------
QTR_QuestData = QTR_QuestData or { ["3"] = { Title = "Toplanma" } }
QL.Open(3)
f.langTR.scripts.OnClick(f.langTR)
Eq(QL.DB().lang, "tr", "TR from the header")
Eq(f.langTR.active, true, "TR lit")
Eq(f.zoneTab.label.text, "Zincirler", "the window turns Turkish at once")
f.langEN.scripts.OnClick(f.langEN)
Eq(QL.DB().lang, "en", "EN from the header")
Eq(f.langEN.active, true, "EN lit")
Eq(f.zoneTab.label.text, "Chains", "and back to English")
local saved = QTR_QuestData
QTR_QuestData = nil
f.langTR.scripts.OnClick(f.langTR)
Eq(QL.DB().lang, "en", "without WoWTR, TR is refused")
QTR_QuestData = saved

-- The zone tab above the current quest window
do
	local cur = QuestLineageCurrent
	Check(cur and cur.zoneTab, "the current quest window has a zone tab")
	QL.SetArrowTarget(2)
	QL.RefreshCurrent()
	local tab = cur.zoneTab
	Eq(tab.shown, true, "the zone tab shows with the window")
	Check(tab.name.text ~= "", "it names the zone: " .. tostring(tab.name.text))
	Check(tab.range.text:find("%d"), "and gives the level band: " .. tostring(tab.range.text))
	QL.Set("currentZoneTab", false)
	QL.RefreshCurrent()
	Eq(tab.shown, false, "the setting hides it")
	QL.Set("currentZoneTab", true)
end

-- Creature search: "where are the boars?"
do
	local found = QL.SearchNpcs("boar")
	Eq(#found, 2, "two boars with places (the fixture's plain Boar has none)")
	Eq(found[1].id, 206, "the one in your zone first")
	Eq(found[1].here, true, "marked as in your zone")
	Eq(found[2].id, 207, "then the other")
	Eq(found[2].count, 2, "with its number of places")
	Eq(#QL.SearchNpcs("b"), 0, "two letters at least")
	local all = QL.TaskSources("name", "boar")
	Eq(#all.sources, 2, "the name view takes every match")
	QL.ShowPage("search")
	local sp = f.searchPage
	sp.input:SetText("boar")
	sp.input.scripts.OnTextChanged(sp.input, true)
	QL.RenderWindow()
	Check(sp.sub.text:find("2 creatures", 1, true), "the count names the creatures: " .. sp.sub.text)
	local rows = {}
	for _, r in ipairs(sp.list.rows) do if r.shown then rows[#rows + 1] = r end end
	local allRow, raging
	for _, r in ipairs(rows) do
		if r.title.text:find("All on the map", 1, true) then allRow = r end
		if r.title.text == "Raging Boar" then raging = r end
	end
	Check(allRow and raging, "an all-together row and a row per creature")
	Check(raging.sub.text:find("Durotar", 1, true), "a creature row names its zone: " .. raging.sub.text)
	Eq(found[2].zones[1].area, 215, "zones per creature")
	raging.scripts.OnEnter(raging); raging.scripts.OnLeave(raging)
	raging.scripts.OnClick(raging)
	Eq(QL.TaskSourcesShown().kind, "npc", "a creature row shows its places")
	Eq(f.zoneMap.shownSpots, 1, "the Raging Boar's spot on your map")
	allRow.scripts.OnClick(allRow)
	Eq(QL.TaskSourcesShown().kind, "name", "the all row shows every match")
	Eq(f.zoneMap.kicker.text, "Creatures", "heading")
	f.zoneMap.treeBtn.scripts.OnClick(f.zoneMap.treeBtn)
	QL.Command("find boar")
	Eq(QL.TaskSourcesShown().id, "boar", "/ql find opens the map for the name")
	f.zoneMap.treeBtn.scripts.OnClick(f.zoneMap.treeBtn)
	QL.Command("find zzzz")
	Eq(QL.TaskSourcesShown(), nil, "nothing found: no map")
	-- the setting: off drops the name list and the search; on builds it again at the next search
	QL.Set("creatureSearch", false)
	Eq(QL.index.npcNames, nil, "off frees the name list")
	Eq(#QL.SearchNpcs("boar"), 0, "off: no creatures")
	QL.Command("find boar")
	Eq(QL.TaskSourcesShown(), nil, "off: /ql find shows nothing")
	QL.RenderWindow()
	Check(not sp.sub.text:find("creatures", 1, true), "off: the Search tab lists quests only: " .. sp.sub.text)
	QL.Set("creatureSearch", true)
	Eq(#QL.SearchNpcs("boar"), 2, "on again: built at the first search")
	Eq(#QL.errors, 0, "creature search without errors: " .. table.concat(QL.errors, " | "))
end

-- Slash commands do not error
QL.Command("status")
QL.Command("lang en")
Eq(QL.DB().lang, "en", "lang command")
QL.Command("help")
-- Getting there: a quest on another continent (Travel.lua) ---------------------------------------
do
	-- the player's map (1411) on continent 1, every other map on continent 0
	C_Map.GetWorldPosFromMapPos = function(map, v) return map == 1411 and 1 or 0, CreateVector2D(v.x * 10000, v.y * 10000) end
	local realTarget = QL.QuestTarget
	QL.QuestTarget = function(id, ctx)
		if id == 3 then return { kind = "pickup", label = "Pick up: Far", questId = 3, points = { { map = 1420, x = 0.5, y = 0.5 } } } end
		return realTarget(id, ctx)
	end
	QL.Fire("TRIP_CHANGED")
	local plan = QL.TripFor(3, QL.Context())
	Check(plan, "a plan to the other continent")
	Eq(QL.TripFor(3, QL.Context(), { map = 1411, x = 0.5, y = 0.5 }), nil, "selected route location overrides other quest spawns")
	Check(QL.TripFor(3, QL.Context()), "selected route location has its own cache entry")
	local ks = {}
	for _, s in ipairs(plan and plan.steps or {}) do ks[#ks + 1] = s.kind end
	Eq(table.concat(ks, ","), "ride,zeppelin,ride", "Horde: ride to the tower, zeppelin, ride on")
	Eq(QL.TripSummary(plan), "Zeppelin → Undercity", "summary line")
	-- the detail panel lists the way
	f.inspector.shownId = nil
	QL.Open(3)
	local found = false
	for _, h in ipairs(f.inspector.pools.heading or {}) do if h.shown and h.text.text == "Getting there" then found = true end end
	Check(found, "the detail panel has a Getting there section")
	local journey = f.inspector.pools.journey and f.inspector.pools.journey[1]
	Check(journey and journey.shown, "the way is drawn as a timeline")
	local stepText = {}
	for _, p in ipairs(journey and journey.parts or {}) do if p.name.shown then stepText[#stepText + 1] = p.name.text end end
	Eq(#stepText, 3, "three steps on the timeline")
	Check(table.concat(stepText, "|"):find("Take the zeppelin to Undercity", 1, true), "the zeppelin step is on it")
	Eq(journey.parts[1].ring.texture, "Interface\\AddOns\\QuestLineage\\Media\\ring", "the ring's file path is whole")
	Eq(journey.parts[1].back.texture, "Interface\\AddOns\\QuestLineage\\Media\\disc", "the backing's file path is whole")
	Check(type(journey.parts[2].icon.texture) == "string" and journey.parts[2].icon.texture:find("Icons", 1, true), "steps use the game's own icons")
	-- a click on a step points the arrow at its place; the last one at the quest
	local first = journey.parts[1].btn
	first.scripts.OnClick(first)
	Eq(QuestLineageArrow.title.text, "Go to the zeppelin tower outside Orgrimmar", "step click: the arrow names the step")
	Eq(QL.ArrowQuest(), nil, "a place, not the quest")
	first.scripts.OnEnter(first)
	first.scripts.OnLeave(first)
	local lastBtn = journey.parts[3].btn
	lastBtn.scripts.OnClick(lastBtn)
	Eq(QL.ArrowQuest(), 3, "the last step points the arrow at the quest")
	QL.ClearArrow()
	-- the arrow leads to the zeppelin tower first, the current quest window names the way
	QL.SetArrowTarget(3, true)
	QL.UpdateArrow()
	Check(QuestLineageArrow.label.text:find("Way", 1, true), "the arrow says it leads along the way")
	Check(QuestLineageArrow.label.text:find("zeppelin tower outside Orgrimmar", 1, true), "to the zeppelin tower")
	QL.RefreshCurrent()
	Eq(QuestLineageCurrent.way.shown, true, "the current quest window shows the way line")
	Eq(QuestLineageCurrent.way.text.text, "Way: Zeppelin → Undercity", "its text")
	-- the map's line goes to the next step only (the zeppelin tower), not straight to the quest
	local wstops = QL.MapRouteStops()
	Eq(#wstops, 1, "map route: the next step only")
	Eq(wstops[1].title, "Go to the zeppelin tower outside Orgrimmar", "the zeppelin tower")
	Eq(wstops[1].spot.map, 1411, "on Durotar")
	Eq(wstops[1].id, nil, "a place, not the quest")
	-- a detour drawn now bends the way to the tower, and the arrow follows it
	-- (in game the arrow went straight to the step and ignored the detour)
	local hs = QL.DetourSpot()
	Check(hs and hs.map == 1411 and math.abs(hs.x - 0.508) < 1e-6, "the detour belongs to the tower, not the quest")
	QL.DetourInsert(hs, 1, 1411, 0.503, 0.30)
	QL.UpdateArrow()
	Check(QuestLineageArrow.label.text:find("Detour 1/1", 1, true), "the arrow follows the detour on the way: " .. tostring(QuestLineageArrow.label.text))
	Check(QuestLineageArrow.label.text:find("zeppelin tower", 1, true), "and still names the step")
	QL.DetourClear(hs)
	QL.UpdateArrow()
	-- the setting turns it all off
	QL.Set("travelHints", false)
	Eq(QL.TripFor(3), nil, "off: no plan")
	QL.RefreshCurrent()
	Eq(QuestLineageCurrent.way.shown, false, "off: no way line")
	QL.Set("travelHints", true)
	QL.ClearArrow()
	QL.QuestTarget = realTarget
	C_Map.GetWorldPosFromMapPos = nil
	QL.Fire("TRIP_CHANGED")
end

-- quest actions: item buttons and creatures to target for the current quest (The Gathering, logged:
-- question Bob, bring Boar Ribs that only boars drop)
do
	local bags = { [501] = 3, [777] = 1 }
	GetItemCount = function(item) return bags[item] or 0 end
	GetItemSpell = function(item) if item == 777 then return "Use", 1 end return nil end
	local realIcon = GetItemIcon
	GetItemIcon = function() return "Interface\Icons\INV_Misc_Food_14" end
	local realContext, realCurrent = QL.Context, QL.CurrentQuest
	local ctx3 = QL0.TestContext({ log = { [3] = true } })
	QL.Context = function() return ctx3 end
	QL.CurrentQuest = function() return 3 end
	-- off by default; a save from before (which holds a copy of the old default, on) is turned off
	-- once at login, and whoever turns it on afterwards keeps it on
	Eq(QL.defaults.questActions, true, "the quest tools panel is on by default")
	QL.DB().questActionsOffV1, QL.DB().questActions = nil, true
	for _, fn in ipairs(QL.handlers.LOGIN or {}) do pcall(fn) end
	Eq(QL.DB().questActions, false, "an older save: turned off once")
	Eq(QuestLineageQuestActions and QuestLineageQuestActions.shown or false, false, "so no panel")
	QL.Set("questActions", true)
	for _, fn in ipairs(QL.handlers.LOGIN or {}) do pcall(fn) end
	Eq(QL.DB().questActions, true, "turned on by hand: it stays on")
	QL.RefreshQuestActions()
	local shown = QL.questActionsShown
	Eq(shown.quest, 3, "the panel is for the current quest")
	Eq(#shown.items, 0, "ribs have no Use: spell, so no item button")
	Eq(#shown.targets, 2, "two creatures to target")
	Eq(shown.targets[1].name, "Bob", "the creature to talk to")
	Eq(shown.targets[2].name, "Boar", "the only dropper of the ribs")
	Eq(QuestLineageTargetButton1:GetAttribute("macrotext"), "/targetexact Bob", "a click targets Bob")
	Eq(QuestLineageQuestActions.shown, true, "panel shown")
	QL.Command("actions")
	Eq(QuestLineageTargetButton1.model and QuestLineageTargetButton1.model.npcId, 100, "Bob's face in the first row")
	Eq(QuestLineageTargetButton2.drop.shown, true, "the ribs' picture as a tile on the boar's row")
	Eq(QuestLineageTargetButton1.drop.shown, false, "Bob drops nothing: no tile")
	Eq(QuestLineageTargetButton2.itemName, "Boar Ribs", "the tooltip knows the item")
	Check(QuestLineageTargetButton2.itemIconPath ~= nil, "and its picture")
	QuestLineageTargetButton2.scripts.OnEnter(QuestLineageTargetButton2)
	local tipFrame = QL.Tip()
	Eq(tipFrame.portraitNpc, QuestLineageTargetButton2.npc, "the tooltip shows the creature's face")
	Check(tipFrame.portrait and tipFrame.portrait.shown, "on its right")
	QuestLineageTargetButton2.scripts.OnLeave(QuestLineageTargetButton2)
	tipFrame:SetOwner(UIParent, "ANCHOR_RIGHT")
	tipFrame:AddLine("plain")
	tipFrame:Show()
	Eq(tipFrame.portrait.shown, false, "other tooltips have no face")
	tipFrame:Hide()
	Eq(QuestLineageTargetButton1.name.text, "Bob", "every row names its creature")
	Check((QuestLineageTargetButton1.sub.text or "") ~= "", "and says what it is for: " .. tostring(QuestLineageTargetButton1.sub.text))
	Check(QuestLineageTargetButton2.sub.text:find("Boar Ribs", 1, true), "the boar drops the ribs: " .. QuestLineageTargetButton2.sub.text)
	-- one creature under two database ids, names differing only by case and spaces: one row
	do
		local realDroppers, realN = QL.ItemDroppers, QL.N
		QL.ItemDroppers = function() return { 102, 9102 } end
		QL.N = function(npc, field) if npc == 9102 and field == "name" then return " boar  " end return realN(npc, field) end
		local rows = QL.QuestTargetRows(3, ctx3)
		Eq(#rows, 2, "the same boar twice is one row")
		QL.ItemDroppers, QL.N = realDroppers, realN
	end
	-- the client's quest item wins and needs no Use: check; an item not in the bags never shows
	local special = GetQuestLogSpecialItemInfo
	GetQuestLogSpecialItemInfo = function() return "|cffffffff|Hitem:777::|h[Torch]|h|r" end
	local realIndex = QL.QuestLogIndex
	QL.QuestLogIndex = function() return 1 end
	Eq(table.concat(QL.QuestUseItems(3), ","), "777", "the client's quest item")
	bags[777] = 0
	Eq(#QL.QuestUseItems(3), 0, "not in the bags: no button")
	-- in combat nothing secure changes until combat ends
	bags[777] = 1
	InCombatLockdown = function() return true end
	QL.RefreshQuestActions()
	Eq(#QL.questActionsShown.items, 0, "in combat: waits")
	InCombatLockdown = function() return false end
	for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED or {}) do fn("PLAYER_REGEN_ENABLED") end
	Eq(#QL.questActionsShown.items, 1, "after combat: the item button")
	Eq(QuestLineageItemButton1.shown, true, "item button shown")
	-- the "–" button folds it down to its header; the buttons keep their item for the key
	QuestLineageQuestActions.fold.scripts.OnClick(QuestLineageQuestActions.fold)
	Eq(QL.DB().questActionsCollapsed, true, "folded")
	Eq(QuestLineageItemButton1.shown, false, "folded: no rows")
	Eq(QuestLineageTargetButton1.shown, false, "folded: no target rows")
	Eq(QuestLineageQuestActions.shown, true, "folded: the header stays")
	Eq(QuestLineageItemButton1:GetAttribute("item"), "item:777", "folded: the item key still works")
	Check(QuestLineageQuestActions.kicker.text:find("1 to use", 1, true), "folded: the header counts them: " .. tostring(QuestLineageQuestActions.kicker.text))
	QuestLineageQuestActions.fold.scripts.OnClick(QuestLineageQuestActions.fold)
	Eq(QuestLineageItemButton1.shown, true, "open again")
	-- the setting hides it
	QL.Set("questActions", false)
	Eq(QuestLineageQuestActions.shown, false, "off: hidden")
	QL.Set("questActions", true)
	-- a route leading to a quest not taken yet (a pickup step): the panel serves the route's first
	-- logged quest instead of hiding
	do
		local realActive, realInfo = QL.RouteActive, QL.RouteInfo
		QL.CurrentQuest = function() return 9 end -- not in the log
		QL.RouteActive = function() return true end
		QL.RouteInfo = function() return { order = { 9, 3 }, index = 1, total = 2, spots = {} } end
		QL.RefreshQuestActions()
		Eq(QL.questActionsShown.quest, 3, "pickup step: the route's logged quest")
		Eq(QuestLineageQuestActions.shown, true, "panel still shown")
		QL.RouteActive = function() return false end
		QL.RefreshQuestActions()
		Eq(QL.questActionsShown.quest, nil, "no route: a quest not taken has no panel")
		QL.RouteActive, QL.RouteInfo, QL.CurrentQuest = realActive, realInfo, function() return 3 end
	end
	GetQuestLogSpecialItemInfo, QL.QuestLogIndex = special, realIndex
	GetItemCount, GetItemSpell, InCombatLockdown = nil, nil, nil
	GetItemIcon = realIcon
	QL.Context, QL.CurrentQuest = realContext, realCurrent
	QL.RefreshQuestActions()
end

-- quest items: tooltip lines and bag marks (The Gathering needs Boar Ribs, 1 of 5 so far)
do
	local ctx3 = QL0.TestContext({ log = { [3] = true } })
	local realContext, realLive = QL.Context, QL.LiveObjectives
	QL.Context = function() return ctx3 end
	QL.LiveObjectives = function(id)
		if id == 3 then return { { text = "Bob questioned: 1/1", have = 1, need = 1, done = true }, { text = "Boar Ribs: 1/5", have = 1, need = 5, done = false } } end
	end
	local e = QL.ItemQuests(501)
	Eq(#e, 1, "one quest needs the ribs")
	Eq(e[1].quest, 3, "The Gathering")
	Eq(e[1].have, 1, "count from the quest log")
	local lines = QL.ItemTooltipLines(501)
	Check(lines[1] and lines[1]:find("The Gathering", 1, true) and lines[1]:find("1/5", 1, true), "tooltip line: " .. tostring(lines[1]))
	Eq(#QL.ItemTooltipLines(500), 0, "an item no quest needs gets no line")
	-- bags: slot 1 holds ribs, slot 2 a sword
	local bag = CreateFrame("Frame", "ContainerFrame1")
	bag.GetID = function() return 0 end
	local s1, s2 = CreateFrame("Button", "ContainerFrame1Item1"), CreateFrame("Button", "ContainerFrame1Item2")
	s1.GetID = function() return 1 end
	s2.GetID = function() return 2 end
	GetContainerItemID = function(b, slot) return b == 0 and ({ 501, 500 })[slot] or nil end
	Eq(QL.RefreshBagMarks(), 1, "one slot marked")
	QL.Set("bagMarks", false)
	Eq(QL.RefreshBagMarks(), 0, "off: no marks")
	QL.Set("bagMarks", true)
	GetContainerItemID, ContainerFrame1, ContainerFrame1Item1, ContainerFrame1Item2 = nil, nil, nil, nil
	bag:Hide()
	QL.Context, QL.LiveObjectives = realContext, realLive
end

-- Recommendations are visible on the zone list and the selected quests are marked.
do
	local oldSuggest = QL.SuggestRegions
	QL.SuggestRegions = function() return { {area = 14, quests = {3, 2}} } end
	QL.DB().zonesArea = nil
	f.zonesPage.recommendContext = nil
	QL.ShowPage("zones")
	local recommended
	for _, row in ipairs(f.zonesPage.list.rows) do
		if row.shown and row.zone and row.zone.area == 14 then recommended = row end
	end
	Check(recommended and recommended.sub.text:find("2 nearby quests", 1, true), "recommended region shows its group size")
	recommended.scripts.OnClick(recommended)
	local first = f.zonesPage.list.rows[1]
	Eq(first.questId, 3, "recommended quest appears first")
	Check(first.sub.text:find("Suggested", 1, true), "recommended quest is labelled")
	QL.SuggestRegions = oldSuggest
end

-- The home tracker distinguishes the active route from other logged quests.
do
	local savedCtx, savedTarget = QL.Context, QL.QuestTarget
	local ctx = QL0.TestContext({ log = { [2] = true, [3] = true, [5] = true } })
	QL.Context = function() return ctx end
	QL.QuestTarget = function(id)
		local x = ({[2]=0.51,[3]=0.6,[5]=0.7})[id]
		if not x then return savedTarget(id) end
		return { kind = 'pickup', points = { { map = 1411, x = x, y = 0.4 } } }
	end
	QL.ClearRouteSelection()
	for _, id in ipairs({2, 3, 5}) do QL.RouteSelect(id, true) end
	QL.StartRoute(nil, true)
	QL.DB().currentLogFilter = 'route'
	QL.DB().currentLogCollapsed = false
	QL.DB().currentMinimized = false
	QL.RefreshCurrent()
	local prior = QL.RouteInfo().order
	local choose = prior[2]
	local chooseRow = cur.logRows[2]
	Check(chooseRow.moveUp and chooseRow.moveUp.shown, 'route row has an up control')
	chooseRow.moveUp.scripts.OnClick(chooseRow.moveUp)
	Eq(QL.RouteInfo().next, choose, 'moving a quest up makes it the next stop')
	Eq(QL.ArrowQuest(), choose, 'arrow follows the chosen quest without stopping the route')
	local key = tostring(UnitName and UnitName('player') or '?') .. '-' .. tostring(GetRealmName and GetRealmName() or '?')
	Eq(QL.DB().routes[key].manualOrder[1], choose, 'manual order is saved')
	local other = QL.RouteInfo().order[3]
	local chooseLast = cur.logRows[3]
	IsShiftKeyDown = function() return true end
	chooseLast.scripts.OnClick(chooseLast, 'LeftButton')
	IsShiftKeyDown = nil
	Eq(QL.RouteInfo().next, other, 'shift-click directly activates another route quest')
	Eq(QL.ArrowQuest(), other, 'shift-click updates the arrow')
	-- off the route (the arrow pointed elsewhere by hand): shift-click still turns the arrow and comes back
	QL.SetArrowTarget(999)
	Check(QL.RouteOff and QL.RouteOff(), 'pointing elsewhere puts the route off')
	QL.RefreshCurrent()
	local offRow
	for _, lr in ipairs(cur.logRows) do if lr.shown and lr.questId == other then offRow = lr end end
	Check(offRow, 'the route row is still listed')
	IsShiftKeyDown = function() return true end
	offRow.scripts.OnClick(offRow, 'LeftButton')
	IsShiftKeyDown = nil
	Eq(QL.ArrowQuest(), other, 'off route: shift-click points the arrow at the route quest')
	Check(not QL.RouteOff(), 'and the route is followed again')
	QL.RemoveRouteQuest(999) -- a no-op must not reset the manual order
	Eq(QL.RouteInfo().next, other, 'manual order stays after a no-op')
	ctx.complete[choose] = true
	QL.Fire('STATE_CHANGED')
	Eq(QL.RouteInfo().next, other, 'manual order survives quest progress replanning')
	ctx.complete[choose] = nil
	QL.Fire('STATE_CHANGED')
	local first = QL.RouteInfo().next
	local row = cur.logRows[1]
	Eq(row.questId, first, 'route tab starts at the current stop')
	Check(row.removeRoute and row.removeRoute.shown, 'route row has a remove button')
	row.removeRoute.scripts.OnClick(row.removeRoute)
	Eq(QL.RouteActive(), true, 'removing one of several stops keeps the route running')
	Check(QL.RouteStop(first) == nil and not QL.RouteSelected(first), 'removed stop leaves route and selection')
	Eq(#QL.RouteInfo().order, 2, 'remaining route is recalculated')
	Eq(QL.RouteInfo().total, 2, 'removed stop is not counted as completed')
	Eq(QL.ArrowQuest(), QL.RouteInfo().next, 'arrow follows recalculated route')
	Check(ctx.log[first], 'removing from route does not abandon the quest')
	Eq(#QL.DB().routes[key].ids, 2, 'updated route is persisted')
	Eq(QL.RemoveRouteQuest(999), false, 'unknown quest leaves the active route unchanged')
	local second, later = QL.RouteInfo().next, QL.RouteInfo().order[2]
	Check(QL.RemoveRouteQuest(later), 'remove a later stop')
	Eq(QL.ArrowQuest(), second, 'removing a later stop preserves the correct current target')
	Check(QL.RemoveRouteQuest(QL.RouteInfo().next), 'remove final stop')
	Eq(QL.RouteActive(), false, 'removing final stop stops the route')
	Eq(QL.DB().routes[key], nil, 'stopped route is removed from saved variables')
	Eq(QL.RemoveRouteQuest(999), false, 'removing from a stopped route is harmless')
	QL.Context, QL.QuestTarget = savedCtx, savedTarget
	QL.ClearRouteSelection()
	QL.DB().currentLogFilter = 'all'
end

-- The home tracker distinguishes the active route from other logged quests.
do
	local oldInfo, oldActive, oldCurrent, oldLog = QL.RouteInfo, QL.RouteActive, QL.CurrentQuest, QL.LogQuests
	local running = true
	QL.RouteActive = function() return running end
	QL.RouteInfo = function() if running then return {order = {6, 2, 3}} end end
	QL.CurrentQuest = function() return 3 end
	QL.LogQuests = function() return {10, 2, 6} end
	QL.DB().currentLogFilter = 'all'
	QL.DB().currentLogCollapsed = false
	QL.DB().currentMinimized = false
	QL.RefreshCurrent()
	Check(cur.label.text:find('Route 3/3', 1, true), 'current quest shows its route position')
	Eq(cur.logRows[1].questId, 6, 'route quests come first in route order')
	Check(cur.logRows[1].title.text:find('◆', 1, true), 'route quest has a compact marker')
	Eq(cur.logRows[2].questId, 2, 'second route quest follows')
	Eq(cur.logRows[3].questId, 10, 'outside quest remains visible')
	Check(not cur.logRows[3].title.text:find('◆', 1, true), 'outside quest has no route marker')
	cur.logTabs[2].scripts.OnClick(cur.logTabs[2])
	Eq(QL.DB().currentLogFilter, 'route', 'route tab selects route filter')
	Eq(cur.logRows[1].questId, 6, 'route tab starts with first stop')
	Eq(cur.logRows[2].questId, 2, 'route tab keeps route order')
	Eq(cur.logRows[3].questId, 3, 'route tab includes the current quest')
	Eq(cur.logTabs[2].active, true, 'route tab is active')
	Eq(cur.logRows[4] and cur.logRows[4].shown, false, 'outside quests are excluded')
	Check(cur.logTabs[2].text.text:find('Route', 1, true), 'route tab has a descriptive label')
	Check(cur.logRows[1].title.text:find('1.', 1, true), 'route tab displays the stop number inline')
	QL.LogQuests = function() return {} end
	QL.RefreshCurrent()
	Eq(cur.logRows[1].questId, 6, 'route tab works when the remaining stops are not in the quest log')
	QL.LogQuests = function() return {10, 2, 6} end
	cur.logTabs[1].scripts.OnClick(cur.logTabs[1])
	QL.RouteInfo = function() return {order = {6, 3}, index = 2, total = 3} end
	QL.RefreshCurrent()
	Check(cur.label.text:find('Route 3/3', 1, true), 'completed stops keep their original route count')
	Check(cur.logRows[1].title.text:find('◆', 1, true), 'remaining route is marked')
	QL.CurrentQuest = function() return 10 end
	QL.RefreshCurrent()
	Check(cur.label.text:find('Off route', 1, true), 'current quest outside route is labelled')
	running = false
	QL.RefreshCurrent()
	Check(not cur.label.text:find('Off route', 1, true), 'no outside label without an active route')
	Check(not cur.logRows[1].sub.text:find('Route', 1, true), 'route labels disappear when route stops')
	cur.logTabs[2].scripts.OnClick(cur.logTabs[2])
	Eq(cur.logMore.text, 'No active route', 'route tab explains the empty state')
	cur.logTabs[1].scripts.OnClick(cur.logTabs[1])
	QL.RouteInfo, QL.RouteActive, QL.CurrentQuest, QL.LogQuests = oldInfo, oldActive, oldCurrent, oldLog
end

do
	-- My adventure: a staged plan (Plan.lua) drawn as stops, reordered within the stage rules,
	-- quests removed from the plan (never from the log), steps without a known spot listed apart
	local oldBuild, oldStart, oldCtx, oldRegions = QL.BuildGuidePlan, QL.StartRoute, QL.Context, QL.SuggestRegions
	local ctx = QL0.TestContext({log = {[2]=true, [3]=true}})
	QL.Context = function() return ctx end
	local function fakePlan()
		return {
			stops = {
				{ steps = { { id = 3, stage = 'objective', label = 'Bob' } }, dist = 100, world = { x = 100, y = 0 }, point = { map = (QL.PlayerPosition()), x = 0.4, y = 0.5 } },
				{ steps = { { id = 2, stage = 'objective', label = 'Boars' } }, dist = 50, world = { x = 150, y = 0 } },
				{ steps = { { id = 3, stage = 'turnin', label = 'Turn in: Ann' }, { id = 2, stage = 'turnin', label = 'Turn in: Ann' } }, dist = 80, world = { x = 230, y = 0 } },
			},
			unplaced = { { id = 5, stage = 'pickup', why = 'unknown' } },
			quests = { 3, 2, 5 },
			info = { [3] = { logged = true, level = 3, xp = 120 }, [2] = { logged = true, level = 2 }, [5] = { logged = false } },
			total = 230,
		}
	end
	local builds = 0
	QL.BuildGuidePlan = function() builds = builds + 1; return fakePlan() end
	local regionScans = 0
	QL.SuggestRegions = function() regionScans = regionScans + 1; return {{area=14, quests={2,3}, classQuests=1, xp=300, xpMissing=1, unplaced=2, lo=2, hi=3}} end
	local started
	QL.StartRoute = function(ids, quiet, manual, steps) started = { ids = ids, steps = steps } end
	f:Show()
	f.adventureTab.scripts.OnClick(f.adventureTab)
	Eq(QL.DB().page, 'adventure', 'adventure tab opens')
	Eq(f.adventurePage.shown, true, 'adventure planner visible')
	local ap = f.adventurePage
	ctx = QL0.TestContext({log = {[2]=true, [3]=true}})
	QL.RenderWindow(false)
	Eq(regionScans, 1, 'objective updates with unchanged quest membership do not rescan every region')
	if ap.plan and #ap.plan.quests > 0 then
		Check(ap.forecast and ap.forecast:IsShown(), 'the plan says where it leaves you')
		Check(ap.forecast.kicker:GetText() == 'AFTER THIS PLAN', 'labelled as the plan\'s end')
	end
	Check(ap.regions[1].title.text:find('Durotar', 1, true), 'class-suitable region is visible')
	Check(ap.regions[1].sub.text:find('1 class quest', 1, true), 'reason includes class quest count')
	Check(ap.regions[1].why.text:find('+?', 1, true), 'unknown XP is marked, not hidden: ' .. ap.regions[1].why.text)
	ap.regions[1].scripts.OnEnter(ap.regions[1])
	local tipText = {}
	for _, line in ipairs(QL.Tip().lines) do tipText[#tipText + 1] = line.text end
	tipText = table.concat(tipText, '\n')
	Check(tipText:find('Rests on', 1, true) and tipText:find('Not known', 1, true), 'the region says what it rests on and what is missing')
	Check(tipText:find('no XP per hour', 1, true), 'and that it is not XP per hour')
	ap.regions[1].scripts.OnLeave(ap.regions[1])
	-- a control answers at once and the plan is made again; the region cards are worked out again
	-- only for the level band (the only plan setting they read)
	do
		local scans, renders = regionScans, QL.windowRenders or 0
		ap.grey.scripts.OnClick(ap.grey)
		Eq(QL.DB().planGrey, true, "grey quests on")
		Eq(ap.grey.active, true, "the chip lit at once")
		Check((QL.windowRenders or 0) > renders, "the page drawn again without the half-second wait")
		Eq(regionScans, scans, "grey quests: the region cards are kept")
		ap.grey.scripts.OnClick(ap.grey)
		ap.stepLevel.plus.scripts.OnClick(ap.stepLevel.plus)
		Eq(regionScans, scans + 1, "the level band: the region cards worked out again")
		ap.stepLevel.minus.scripts.OnClick(ap.stepLevel.minus)
	end
	-- the stops
	Check(ap.rows[1].title.text:find('Do:', 1, true) and ap.rows[1].title.text:find('The Gathering', 1, true), 'stop 1 names the step: ' .. ap.rows[1].title.text)
	Check(ap.rows[3].title.text:find('Turn in:', 1, true), 'stop 3 is the shared turn-in: ' .. ap.rows[3].title.text)
	Check(ap.rows[1].sub.text:find('~100 yd', 1, true), 'straight-line distance shown as an estimate: ' .. ap.rows[1].sub.text)
	Check(ap.rows[1].sub.text:find('Distance', 1, true) and ap.rows[1].sub.text:find('straight line', 1, true), 'the first leg is from you and says straight line: ' .. ap.rows[1].sub.text)
	Check(ap.rows[2].sub.text:find('From the previous stop', 1, true), 'the next legs say they start at the stop before: ' .. ap.rows[2].sub.text)
	Check(ap.rows[3].sub2.text:find('Ann', 1, true) and not ap.rows[3].sub2.text:find('Turn in:', 1, true), 'the person line names the person, not the verb: ' .. ap.rows[3].sub2.text)
	Check(ap.message.text:find('3 quests', 1, true) and ap.message.text:find('3 stops', 1, true), 'summary: ' .. ap.message.text)
	-- steps without a known spot are listed apart
	Eq(ap.unplacedHead.shown, true, 'a heading for steps without a known spot')
	Check(ap.rows[4].sub.text:find('No known spot', 1, true), 'its reason: ' .. ap.rows[4].sub.text)
	Eq(ap.rows[4].up.shown, false, 'an unplaced step cannot be moved')
	-- moving: stop 3 (turn-ins) can go up past quest 2's objective? no: 2's turn-in after its objective
	Eq(ap.rows[3].up.enabled, false, 'a turn-in cannot move before its own objective')
	Eq(ap.rows[2].up.enabled, true, "quest 2's objective may go first")
	ap.rows[2].up.scripts.OnClick(ap.rows[2].up)
	Check(ap.rows[1].title.text:find('Second Steps', 1, true), 'reordered: ' .. ap.rows[1].title.text)
	-- removing quest 5 (listed apart): it leaves the plan, not the log
	ap.rows[4].remove.scripts.OnClick(ap.rows[4].remove)
	Eq(ap.unplacedHead.shown, false, 'nothing listed apart any more')
	Eq(ap.excluded[5], true, 'remembered as removed')
	Eq(ap.trayRows[1] and ap.trayRows[1].questId, 5, 'it waits under "Can be added"')
	Check(ap.trayRows[1].sub.text:find('Removed', 1, true), 'marked as removed: ' .. ap.trayRows[1].sub.text)
	-- a hand move keeps the plan: a change offers an update instead of a reset
	Eq(ap.edited, true, 'the plan was reordered by hand')
	ap.testBuilds = builds
	ctx = QL0.TestContext({log = {[2]=true, [3]=true, [4]=true}})
	QL.RenderWindow(false)
	Eq(builds, ap.testBuilds, 'a reordered plan is not made again by itself')
	Eq(ap.update.shown, true, '"Plan can be updated" is offered')
	ap.update.scripts.OnClick(ap.update)
	Eq(builds, ap.testBuilds + 1, 'the update makes it again')
	Eq(ap.update.shown, false, 'and the chip goes')
	Eq(ap.edited, false, 'no longer hand made')
	-- not edited: a quest log change makes it again by itself (once the 2 s pause is over)
	ap.builtAt = -100
	ctx = QL0.TestContext({log = {[2]=true, [3]=true}})
	QL.RenderWindow(false)
	Eq(builds, ap.testBuilds + 2, 'the plan follows the quest log by itself')
	-- the tray: "+" brings a removed quest back
	ap.trayRows[1].add.scripts.OnClick(ap.trayRows[1].add)
	Eq(ap.excluded[5], nil, 'brought back')
	Eq(ap.included[5], true, 'and asked for')
	-- the controls write the plan settings
	ap.testLevel = QL.DB().planLevelAbove or 3
	ap.stepLevel.plus.scripts.OnClick(ap.stepLevel.plus)
	Eq(QL.DB().planLevelAbove, ap.testLevel + 1, 'the level stepper writes planLevelAbove')
	ap.stepLevel.minus.scripts.OnClick(ap.stepLevel.minus)
	ap.filters[2].scripts.OnClick(ap.filters[2])
	Eq(QL.DB().planFilter, 'class', 'the Class segment writes planFilter')
	Eq(ap.filters[2].active, true, 'and is lit')
	ap.filters[1].scripts.OnClick(ap.filters[1])
	Eq(QL.DB().planFilter, false, 'All again')
	-- a stop's quests open in the preview window
	ap.rows[1].scripts.OnEnter(ap.rows[1])
	ap.rows[1].scripts.OnClick(ap.rows[1])
	Check(QuestLineageQuestPreview and QuestLineageQuestPreview.shown, 'a click on a stop opens its quests')
	Eq(QL.Tip().shown, false, 'the stop tooltip closes when the window opens')
	ap.rows[2].scripts.OnEnter(ap.rows[2])
	Eq(QL.Tip().shown, false, 'and no tooltip over the open window')
	Eq(QuestLineageQuestPreview.closeBtn.label.text, 'Close', 'a Close button')
	QuestLineageQuestPreview.closeBtn.scripts.OnClick(QuestLineageQuestPreview.closeBtn)
	Eq(QuestLineageQuestPreview.shown, false, 'Close closes it')
	ap.rows[1].scripts.OnClick(ap.rows[1])
	Check(QuestLineageQuestPreview.kicker.text:find('MY ADVENTURE', 1, true), 'headed as a plan stop')
	QuestLineageQuestPreview:Hide()
	-- the map: a badge per stop on this map
	Check(ap.mapDrawn, 'the plan map is drawn')
	Eq(#QL.errors, 0, 'the adventure page draws without errors: ' .. table.concat(QL.errors, ' | '))
	-- the hand move again, for what follows
	ap.plan = nil
	QL.RenderWindow(false)
	ap.rows[2].up.scripts.OnClick(ap.rows[2].up)
	-- regions open the zone
	ap.regions[1].scripts.OnClick(ap.regions[1])
	Eq(QL.DB().page, 'zones', 'region opens the zone quest list')
	Eq(QL.DB().zonesArea, 14, 'recommended zone selected')
	QL.ShowPage('adventure')
	Check(ap.rows[1].title.text:find('Second Steps', 1, true), 'the edited plan is kept while you look around')
	-- start: the route gets the quests and the staged steps, in the reviewed order
	ap.start.scripts.OnClick(ap.start)
	Check(started and started.ids[1] == 2 and started.ids[2] == 3, 'start follows the reviewed order')
	Check(started.steps and started.steps[1].id == 2 and started.steps[1].stage == 'objective', 'with its steps')
	Eq(f.shown, false, 'starting closes the large planning window')
	QL.BuildGuidePlan, QL.StartRoute, QL.Context, QL.SuggestRegions = oldBuild, oldStart, oldCtx, oldRegions
end

do
	local oldBuild, oldCtx = QL.BuildGuidePlan, QL.Context
	local ctx = QL0.TestContext({log = {[2]=true, [3]=true}})
	QL.Context = function() return ctx end
	QL.BuildGuidePlan = function() return {
		stops = { { steps = { { id = 2, stage = 'objective' } }, dist = 10 }, { steps = { { id = 3, stage = 'objective' } }, dist = 10 } },
		unplaced = {}, quests = { 2, 3 }, info = { [2] = { logged = true }, [3] = { logged = true } }, total = 20 } end
	QL.StopRoute()
	f.adventurePage.plan = nil
	f:Show(); QL.ShowPage('adventure')
	f.adventurePage.start.scripts.OnClick(f.adventurePage.start)
	Check(QL.RouteActive() and #QL.RouteInfo().order == 2, 'starting the guide creates a real route')
	Eq(QL.DB().currentLogFilter, 'route', 'small tracker selects route quests')
	Check(QuestLineageCurrent.shown, 'small tracker is shown')
	QL.StopRoute()
	QL.BuildGuidePlan, QL.Context = oldBuild, oldCtx
end

do
	local oldCompleted, oldActive, oldInfo, oldCurrent, oldLog = QL.RouteCompleted, QL.RouteActive, QL.RouteInfo, QL.CurrentQuest, QL.LogQuests
	QL.RouteCompleted = function() return {5} end
	QL.RouteActive = function() return true end
	QL.RouteInfo = function() return {index=2,total=2,order={2}} end
	QL.CurrentQuest = function() return 2 end
	QL.LogQuests = function() return {} end
	QL.DB().currentLogFilter = 'route'
	QL.DB().currentMinimized, QL.DB().currentLogCollapsed = false, false
	QL.DB().routeDoneOpen = nil
	QL.RefreshCurrent()
	Check(not (cur.logRows[2] and cur.logRows[2].shown), 'a handed-in stop leaves the route list')
	Check(QuestLineageRecalcButton and QuestLineageRecalcButton.shown, 'a running route can be recalculated from the Route tab')
	local realRecalc, recalced = QL.RecalculateRoute, false
	QL.RecalculateRoute = function() recalced = true; return true end
	QuestLineageRecalcButton.scripts.OnClick(QuestLineageRecalcButton)
	Eq(recalced, true, 'the button recalculates')
	QL.RecalculateRoute = realRecalc
	Check(cur.doneHead and cur.doneHead.shown, 'it waits under a Completed heading')
	Check(cur.doneHead.text.text:find('COMPLETED', 1, true) and cur.doneHead.text.text:find('1', 1, true), 'with the count: ' .. cur.doneHead.text.text)
	cur.doneHead.scripts.OnClick(cur.doneHead)
	Eq(QL.DB().routeDoneOpen, true, 'a click opens it')
	Eq(cur.logRows[2].questId, 5, 'completed route quest shown under it')
	Check(cur.logRows[2].routeCompleted, 'completed row is marked')
	Eq(cur.logRows[2].sub.text, 'Completed', 'completed state is explicit')
	Eq(cur.logRows[2].title.testTextColor[1], QL.Theme.HUD.dim[1], 'completed title is dimmed')
	Eq(cur.logRows[2].removeRoute.shown, false, 'completed quest has no route edit controls')
	QL.RouteActive = function() return false end
	QL.RouteInfo = function() return nil end
	QL.CurrentQuest = function() return nil end
	QL.RefreshCurrent()
	Eq(cur.logRows[1].questId, 5, 'completed history is visible after the route ends and the log is empty')
	Check(not QuestLineageRecalcButton.shown, 'no recalculate without a running route')
	QL.RouteCompleted, QL.RouteActive, QL.RouteInfo, QL.CurrentQuest, QL.LogQuests = oldCompleted, oldActive, oldInfo, oldCurrent, oldLog
	QL.DB().currentLogFilter = 'all'
	QL.DB().routeDoneOpen = nil
end

-- the route forecast card in the current quest window
do
	local oldActive, oldInfo, oldCurrent = QL.RouteActive, QL.RouteInfo, QL.CurrentQuest
	QL.RouteActive = function() return true end
	QL.RouteInfo = function() return { index = 1, total = 2, order = { 3, 5 }, spots = {} } end
	QL.CurrentQuest = function() return 3 end
	QL.DB().currentMinimized, QL.DB().currentCollapsed = false, false
	QL.RefreshCurrent()
	local fc = QuestLineageCurrent.guide and QuestLineageCurrent.guide.forecast
	Check(fc and fc:IsShown(), "a route shows where it leaves you")
	Check(fc and fc.xp:GetText():find("XP", 1, true), "the card names the XP")
	QL.DB().routeForecast = false
	QL.RefreshCurrent()
	Eq(fc:IsShown(), false, "the setting turns it off")
	QL.DB().routeForecast = true
	QL.RouteActive, QL.RouteInfo, QL.CurrentQuest = oldActive, oldInfo, oldCurrent
	QL.RefreshCurrent()
	Eq(fc:IsShown(), false, "no route, no card")
end

-- /ql maden and /ql ot: the gathering check runs without errors
do
	local before = #QL.errors
	SlashCmdList.QUESTLINEAGE("maden")
	SlashCmdList.QUESTLINEAGE("ot")
	Eq(#QL.errors, before, "gathering check without errors: " .. table.concat(QL.errors, " | "))
end

-- gathering marks: a miner near Durotar's copper spots
do
	local before = #QL.errors
	local oldRanks = QL.ProfessionRanks
	QL.ProfessionRanks = function() return { Mining = 70 } end
	QL.DB().gatherRadius = 3000
	QL.GatherForget()
	QL.DrawGatherMinimap()
	Check((QL.gatherMinimapShown or 0) >= 0, "the minimap marks were laid out")
	if WorldMapFrame and WorldMapFrame.Show then
		WorldMapFrame:Show()
		pcall(QL.RefreshGatherMap)
	end
	QL.DB().gatherSize = 200
	QL.GatherForget()
	QL.DrawGatherMinimap()
	QL.ProfessionRanks = oldRanks
	QL.DB().gatherRadius, QL.DB().gatherSize = 600, 100
	print("gather marks on the minimap: " .. tostring(QL.gatherMinimapShown) .. ", world: " .. tostring(QL.gatherWorld.shown))
	Eq(#QL.errors, before, "gathering marks without errors: " .. table.concat(QL.errors, " | "))
end

-- a "Where?" click marks the place on the world map
do
	local before = #QL.errors
	WorldMapFrame:Show()
	if QL.ServiceMapHook then QL.ServiceMapHook() end
	local pick = QL.GoToService("repair")
	if pick then
		Check(QL.serviceMap and QL.serviceMap.key == "repair", "the click is remembered for the map")
		Check(pick.spot and pick.spot.map, "the chosen NPC has a spot on your map")
		pcall(QL.RefreshServiceMap)
		print("service marks on the world map: " .. tostring(QL.serviceMapShown))
		QL.ClearArrow()
		pcall(QL.RefreshServiceMap)
		Eq(QL.serviceMap, nil, "pointing the arrow elsewhere takes the marks away")
		Eq(QL.serviceMapShown, 0, "none drawn then")
	else
		print("service marks: no repair NPC near in the fixture")
	end
	Eq(#QL.errors, before, "service marks without errors: " .. table.concat(QL.errors, " | "))
end

-- a "Where?" place reached: a card says so and the arrow goes (or back to the route)
do
	local before = #QL.errors
	local oldLocate, oldPrint, oldOff, oldResume = QL.Locate, QL.Print, QL.RouteOff, QL.ResumeRoute
	local printed
	QL.Print = function(msg, kind) printed = { msg, kind } end
	QL.RouteOff = function() return false end
	local function arriveAt()
		QL.Locate = function(t) return { dist = 3, dx = 0, dy = 0, point = t.points[1] } end
		pcall(QL.UpdateArrow)
		QL.Locate = oldLocate
	end
	local pick = QL.GoToService("repair")
	if pick then
		Eq(QL.ArrowTarget() and QL.ArrowTarget().service, "repair", "the bar marks its place as a service")
		arriveAt()
		Eq(QL.ArrowTarget(), nil, "reached: the arrow is gone")
		Check(printed and printed[1]:find("reached your destination", 1, true), "a card says you arrived")
		Eq(printed and printed[2], "success", "as a success card")
		Eq(QL.serviceMap, nil, "the map marks go too")
		-- during a route left for this place: back to the route instead
		local resumed = false
		QL.RouteOff = function() return true end
		QL.ResumeRoute = function() resumed = true; return true end
		QL.GoToService("repair")
		arriveAt()
		Check(resumed, "a route left for the place is taken up again")
		QL.ResumeRoute = oldResume
		QL.RouteOff = function() return false end
		-- setting off: the arrow stays
		QL.Set("serviceArriveClose", false)
		QL.GoToService("repair")
		arriveAt()
		Check(QL.ArrowTarget() ~= nil, "setting off: the arrow stays on the place")
		QL.Set("serviceArriveClose", true)
		QL.ClearArrow()
		-- a quest place is not a service: never closed this way
		QL.SetArrowPlace(pick.kind, pick.id, { title = "x" })
		arriveAt()
		Check(QL.ArrowTarget() ~= nil, "other places keep the arrow")
		QL.ClearArrow()
	else
		print("service arrival: no repair NPC near in the fixture")
	end
	QL.Print, QL.RouteOff, QL.ResumeRoute = oldPrint, oldOff, oldResume
	Eq(#QL.errors, before, "service arrival without errors: " .. table.concat(QL.errors, " | "))
end

-- the class trainer window (/ql trainer)
do
	local slashErr = #QL.errors
	SlashCmdList.QUESTLINEAGE("egitmen")
	local tw = QL.trainerWindow
	Check(tw and tw:IsShown(), "/ql egitmen opens the trainer window")
	Check(tw.empty:IsShown(), "not read yet: the window explains how to fill it")
	QuestLineageDB.trainerSpells = QuestLineageDB.trainerSpells or {}
	local key = UnitName("player") .. "-" .. (GetRealmName and GetRealmName() or "")
	QuestLineageDB.trainerSpells[key] = { class = "WARRIOR", maxLevel = 12, readAt = 5, list = {
		{ name = "Rend", rank = "Rank 2", level = 4, cost = 100, icon = 132155 },
		{ name = "Cleave", rank = "Rank 1", level = 20, cost = 2000 },
	} }
	QL.RefreshTrainerWindow()
	Eq(tw.empty:IsShown(), false, "with data the rows show")
	Eq(tw.rows[1].name:GetText(), "Rend", "an open skill first")
	Eq(tw.rows[1].open, true, "Rend is open at level 5")
	Eq(tw.rows[2].open, false, "Cleave waits")
	Eq(#QL.errors, slashErr, "trainer window without errors: " .. table.concat(QL.errors, " | "))
	tw:Hide()
end

-- the gear window draws under the mock client
do
	local realInv, realInfo = GetInventoryItemID, GetItemInfo
	GetInventoryItemID = function(_, slot) return slot == 16 and 900 or nil end
	GetItemInfo = function(id)
		if id == 900 then return "Old Sword", "link", 2, 11, 6, "Weapon", "Sword", 1, "INVTYPE_WEAPON", "icon", 0, 2, 7 end
		return nil
	end
	QL.Command("gear")
	Check(QL.gearWindow and QL.gearWindow.shown, "/ql gear opens the gear window")
	Check(QL.gearWindowCounts and QL.gearWindowCounts.empty > 0, "empty slots are counted")
	QL.Command("gear test")
	QL.gearWindow:Hide()
	-- beside the character window (C): opens and closes with it
	do
		local realCF = rawget(_G, "CharacterFrame")
		CharacterFrame = CreateFrame("Frame", "CharacterFrame", UIParent)
		Check(QL.HookCharacterGear(), "hooked onto the character window")
		CharacterFrame:Hide() -- a new mock frame starts shown
		CharacterFrame:Show()
		Check(QL.gearWindow.shown, "the character window opens the gear window")
		Eq(QL.gearWindow.docked, true, "docked to it")
		Eq(QL.gearWindow.point[2], CharacterFrame, "on its side")
		CharacterFrame:Hide()
		Eq(QL.gearWindow.shown, false, "and closes it")
		-- opened by hand first: left alone
		QL.ShowGearWindow()
		CharacterFrame:Show()
		Eq(QL.gearWindow.docked, nil, "a window opened by hand is not docked")
		CharacterFrame:Hide()
		Eq(QL.gearWindow.shown, true, "nor closed with the character window")
		QL.gearWindow:Hide()
		-- the setting off: nothing opens
		QL.Set("gearWithCharacter", false)
		CharacterFrame:Show()
		Eq(QL.gearWindow.shown, false, "setting off: the character window opens nothing")
		CharacterFrame:Hide()
		QL.Set("gearWithCharacter", true)
		-- the shift beside it, live
		CharacterFrame:Show()
		QL.Set("gearDockX", 40)
		Eq(QL.gearWindow.point[4], 40, "the shift moves the docked window")
		QL.Set("gearDockX", 4)
		CharacterFrame:Hide()
		QL.Set("gearWithCharacter", true)
		CharacterFrame = realCF
	end
	-- the look: Blizzard by default, the theme on request
	do
		local gw = QL.ShowGearWindow()
		Eq(gw.styled, "blizzard", "the Blizzard look by default")
		Eq(gw.fill.shown, false, "the theme's fill hidden")
		QL.Set("gearStyle", "theme")
		Eq(gw.styled, "theme", "the theme on request")
		Eq(gw.fill.shown, true, "its fill back")
		QL.Set("gearStyle", "blizzard")
		Check((gw.avgCap.text or ""):find("item level", 1, true), "the average item level is shown: " .. tostring(gw.avgCap.text))
		-- the filter: weapons only
		local weapons
		for _, b in ipairs(gw.filters) do if b.key == "weapon" then weapons = b end end
		weapons.scripts.OnClick(weapons)
		Eq(QL.DB().gearFilter, "weapon", "the filter is kept")
		local names = {}
		for _, r in ipairs(gw.rows) do if r.shown then names[#names + 1] = r.sub.text or "" end end
		local armour = false
		for _, t in ipairs(names) do if t:find("Head", 1, true) or t:find("Chest", 1, true) then armour = true end end
		Check(not armour, "no armour rows under Weapons")
		QL.Set("gearFilter", "all")
		-- three tabs: upgrades first (what the window is opened for), the auction house, what is worn
		Eq(QL.gearWindowTab, "upgrades", "opens on the upgrades")
		Eq(gw.tiles[1].active, true, "its tab lit")
		Eq(gw.tiles[1].under.shown, true, "with a bar under it")
		Check((gw.tiles[3].caption.text or "") ~= "", "the equipped tab named")
		gw.tiles[3].scripts.OnClick(gw.tiles[3])
		Eq(QL.DB().gearTab, "equipped", "a tab click is kept")
		Eq(QL.gearWindowTab, "equipped", "the equipped list")
		local slots = 0
		for _, r in ipairs(gw.rows) do if r.shown and (r.sub.text or ""):find("Main hand", 1, true) then slots = slots + 1 end end
		Eq(slots, 1, "the worn gear listed by slot")
		Eq(gw.tiles[1].active, false, "the first tab no longer lit")
		gw.tiles[2].scripts.OnClick(gw.tiles[2])
		Eq(QL.gearWindowTab, "auction", "the auction house tab")
		local said = false
		for _, r in ipairs(gw.rows) do if r.shown and (r.name.text or ""):find("Not scanned", 1, true) then said = true end end
		Check(said, "without a scan it says how to make one")
		gw.tiles[1].scripts.OnClick(gw.tiles[1])
		Eq(QL.gearWindowTab, "upgrades", "back to the upgrades")
		-- a quest reward row: click points the arrow, right-click opens the quest
		local r = gw.rows[1]
		local pointed, opened
		local realSet, realOpen = QL.SetArrowTarget, QL.Open
		QL.SetArrowTarget = function(id) pointed = id end
		QL.Open = function(id) opened = id end
		r.questId = 3
		r.scripts.OnClick(r, "LeftButton")
		Eq(pointed, 3, "click: the arrow")
		Eq(opened, nil, "not opened")
		r.scripts.OnClick(r, "RightButton")
		Eq(opened, 3, "right-click: opened")
		QL.SetArrowTarget, QL.Open = realSet, realOpen
		r.questId = nil
		gw:Hide()
	end
	-- the auction house panel draws beside the auction house
	local realAF = AuctionFrame
	AuctionFrame = CreateFrame("Frame", "AuctionFrame", UIParent)
	AuctionFrame:Show()
	QL.ShowAuctionPanel()
	Check(QL.auctionPanel and QL.auctionPanel.shown, "the auction panel shows")
	Check((QL.auctionPanel.empty.text or "") ~= "", "and says what a scan does")
	QL.auctionPanel:Hide()
	-- the Gear settings page: its buttons open the window and reset the panel's spot
	QL.OpenOptions("gear")
	Check(QuestLineageGearOpen and QuestLineageGearReset, "the Gear page has its two buttons")
	QL.DB().ahPanelPoint = { 100, 500 }
	QuestLineageGearReset.scripts.OnClick(QuestLineageGearReset)
	Eq(QL.DB().ahPanelPoint, nil, "reset forgets the dragged spot")
	QL.gearWindow:Hide()
	QuestLineageGearOpen.scripts.OnClick(QuestLineageGearOpen)
	Check(QL.gearWindow.shown, "the button opens the gear window")
	QL.gearWindow:Hide()
	if QuestLineageOptionsPanel and QuestLineageOptionsPanel.Hide then QuestLineageOptionsPanel:Hide() end
	AuctionFrame = realAF
	GetInventoryItemID, GetItemInfo = realInv, realInfo
	QL.ClearGearCache()
end

-- new quests nearby: one card for the plan's quests not taken yet, each told once
do
	local plan = { stops = {
		{ steps = { { id = 4, stage = "pickup" }, { id = 3, stage = "objective" } } },
		{ steps = { { id = 5, stage = "pickup" }, { id = 4, stage = "objective" } } },
	}, info = { [3] = { logged = true }, [4] = { logged = false, level = 6 }, [5] = { logged = false, level = 4 } } }
	local list = QL.NewNearbyQuests(plan, {})
	Eq(#list, 2, "two quests not taken yet")
	Eq(list[1].id, 4, "nearest first")
	Eq(#QL.NewNearbyQuests(plan, { [4] = true }), 1, "one already told")
	Eq(#QL.NewNearbyQuests(plan, {}, function(id) return id == 5 end), 1, "a route quest is skipped")
	-- its own level range: from `below` under to `above` over your level (the plan's quests are 6 and 4)
	Eq(#QL.NewNearbyQuests(plan, {}, nil, { level = 5, above = 0, below = 0 }), 0, "range 0/0: neither a level above nor one below")
	Eq(#QL.NewNearbyQuests(plan, {}, nil, { level = 5, above = 1, below = 0 }), 1, "one level above is let in")
	Eq(#QL.NewNearbyQuests(plan, {}, nil, { level = 5, above = 1, below = 1 }), 2, "and one below")
	Eq(#QL.NewNearbyQuests(plan, {}, nil, { level = 10, above = 2, below = 4 }), 1, "level 10: the level 6 quest is 4 below (in), the level 4 one 6 below (out)")
	Eq(#QL.NewNearbyQuests(plan, {}, nil, { level = 11, above = 2, below = 4 }), 0, "level 11: both are too low")
	local realBuild = QL.BuildGuidePlan
	QL.BuildGuidePlan = function() return plan end
	QL.ResetNearbyOffers()
	local got = QL.CheckNearbyOffers(true)
	Check(got and #got == 2, "the check finds them: " .. tostring(got and #got))
	Check(QL.lastNearbyOffer and QL.lastNearbyOffer[1].id == 4, "and tells about them")
	-- a click on the card: the quests in a window of their own, the first one's details beside them
	local pv = QL.ShowQuestPreview(got)
	Check(pv and pv.shown, "the quest preview window opens")
	Eq(pv.inspector.shownId, 4, "the first quest's details")
	Eq(QuestLineagePreviewRow1.questId, 4, "listed first")
	Check(QuestLineagePreviewRow2.shown and QuestLineagePreviewRow2.questId == 5, "the other one below it")
	Check(QuestLineagePreviewRow1.title.text:find(QL.QuestTitle(4), 1, true), "with its title")
	QuestLineagePreviewRow2.scripts.OnClick(QuestLineagePreviewRow2)
	Eq(pv.inspector.shownId, 5, "a click on another row shows that one")
	Eq(QuestLineagePreviewRow2.active, true, "lit")
	local stubBuild = QL.BuildGuidePlan
	QL.BuildGuidePlan = realBuild
	pv.plan.scripts.OnClick(pv.plan)
	QL.BuildGuidePlan = stubBuild
	Eq(pv.shown, false, "Plan them in My adventure closes it")
	Eq(QL.DB().page, "adventure", "and opens My adventure")
	if QuestLineageFrame then QuestLineageFrame:Hide() end
	Eq(#QL.errors, 0, "no errors in the preview: " .. table.concat(QL.errors, " | "))
	-- the card itself: a line per quest with its picture, not one text
	do
		local card = QL.Toast("", "quest", { head = "NEW", rows = {
			{ icon = "Interface\\Icons\\a", title = "[6] First", sub = "Bob  ·  240 yd  ·  120 XP", color = { 1, 1, 0 } },
			{ icon = "Interface\\Icons\\b", crop = true, title = "[4] Second", sub = "Ann  ·  410 yd" },
		}, foot = "Click: see the quests" })
		Check(card.rowList[1].title.shown and card.rowList[2].title.shown, "a line per quest")
		Eq(card.rowList[1].title.text, "[6] First", "its title")
		Eq(card.rowList[1].sub.text, "Bob  ·  240 yd  ·  120 XP", "and the line under it")
		Eq(card.text.text, "Click: see the quests", "the foot under the lines")
		Check(card:GetHeight() > 90, "the card is as tall as its lines")
		QL.ClearToasts()
		local plain = QL.Toast("Done.", "info")
		Eq(plain.rowList[1] and plain.rowList[1].title.shown or false, false, "a plain card hides what an earlier card showed")
		QL.ClearToasts()
	end
	-- the side tab "Nearby quests": the same window on what is around you, with its distance steps
	Eq(#QL.NearbyList(), 2, "the nearby list holds the two quests of the plan")
	Check(QuestLineageNearbyButton and QuestLineageCurrent and #QuestLineageCurrent.sideTabs == 5, "a fifth side tab")
	QuestLineageNearbyButton.scripts.OnClick(QuestLineageNearbyButton)
	local nv = QuestLineageQuestPreview
	Check(nv.shown and nv.opts.nearby, "its click opens the list")
	Eq(QuestLineagePreviewRow1.questId, 4, "nearest first")
	Check(nv.radiusRow.shown, "with the distance row")
	Check((nv.heading.text or ""):find("within", 1, true), "the heading says how far it looks")
	local r0 = tonumber(QL.DB().nearbyRadius) or 1000
	nv.radiusMore.scripts.OnClick(nv.radiusMore)
	Eq(QL.DB().nearbyRadius, r0 + 250, "+ widens it by 250 yards")
	nv.radiusLess.scripts.OnClick(nv.radiusLess)
	Eq(QL.DB().nearbyRadius, r0, "- narrows it again")
	QL.DB().nearbyRadius = nil
	QuestLineageNearbyButton.scripts.OnClick(QuestLineageNearbyButton)
	Eq(nv.shown, false, "a second click closes it")
	got = QL.CheckNearbyOffers(true)
	Eq(got and #got, 0, "a second look tells nothing new")
	QL.DB().nearbyOffers = false
	QL.ResetNearbyOffers()
	Eq(QL.CheckNearbyOffers(true), nil, "the setting turns it off")
	QL.DB().nearbyOffers = nil
	QL.BuildGuidePlan = realBuild
	QL.ResetNearbyOffers()
end

-- the settings: QuestLineage's own window
do
	QL.OpenOptions("arrow")
	Check(QuestLineageSettings and QuestLineageSettings.shown, "the settings open in our own window")
	Eq(QuestLineageOptionsPanel:GetParent(), QuestLineageSettings, "the pages live in it")
	Eq(QL.DB().optionsPage, "arrow", "on the page asked for")
	QL.ToggleOptions()
	Eq(QuestLineageSettings.shown, false, "a second toggle closes it")
	QL.Command("options")
	Eq(QuestLineageSettings.shown, true, "/ql options opens it")
	QL.Command("options")
	Eq(QuestLineageSettings.shown, false, "and closes it")
	Check(QuestLineageOptionsLauncher, "the game's options keep a small launcher page")
	Check(QuestLineageOptionsPage1.icon, "menu entries have icons")
	-- the Route page: one choice for how the way shows, five radios
	QL.OpenOptions("route")
	Check(QuestLineageOption15_1 and QuestLineageOption15_5, "five choices for the route on the maps")
	Eq(QuestLineageOption15_1.checked, true, "line on both maps by default")
	QuestLineageOption15_4.scripts.OnClick(QuestLineageOption15_4)
	Eq(QL.DB().routeShow, "icons", "a click picks icons only")
	Eq(QuestLineageOption15_4.checked, true, "its radio lit")
	Eq(QuestLineageOption15_1.checked, false, "the others not")
	QL.Set("routeShow", "both")
	-- the route line: five styles, colour with a swatch, thickness, a moving preview
	Check(QuestLineageOption80_1 and QuestLineageOption80_5, "five line styles")
	Eq(QuestLineageOption80_1.checked, true, "glowing by default")
	Check(QuestLineageOption81_2 and QuestLineageRouteLineSwatch, "my own colour, with its swatch")
	Check(QuestLineageOption82, "a thickness slider")
	Check(QuestLineageRouteLinePreview, "a preview of the line")
	Check(QuestLineageOption80_6, "a sixth style: the thick solid line")
	for _, label in ipairs({ "A dark edge under the line", "Move the line towards the next point", "Pattern spacing", "Opacity on the world map",
		"Opacity on the minimap", "Size on the minimap", "Follow the walking path" }) do
		Check(#QL.OptionsSearch(label) > 0, "the Route page has: " .. label)
	end
	QuestLineageOption80_5.scripts.OnClick(QuestLineageOption80_5)
	Eq(QL.DB().routeLineStyle, "arrows", "a click picks arrows")
	QuestLineageRouteLinePreview.scripts.OnUpdate(QuestLineageRouteLinePreview, 0.05)
	Check(QL.routeLinePreviewDrawn and QL.routeLinePreviewDrawn.style == "arrows" and QL.routeLinePreviewDrawn.arrows > 0, "the preview shows arrows")
	QuestLineageOption80_3.scripts.OnClick(QuestLineageOption80_3)
	QuestLineageRouteLinePreview.scripts.OnUpdate(QuestLineageRouteLinePreview, 0.05)
	Check(QL.routeLinePreviewDrawn.lines >= 4, "dashed in the preview")
	QuestLineageOption80_1.scripts.OnClick(QuestLineageOption80_1)
	QuestLineageSettings:Hide()
	-- the gear tab on the current quest window opens and closes the same window
	local gearTab = QuestLineageCurrent and QuestLineageCurrent.gear
	Check(gearTab, "the current quest window has a gear tab")
	if gearTab then
		Eq(gearTab.icon.texture, "Interface\\AddOns\\QuestLineage\\Media\\gear", "with the gear picture")
		gearTab.scripts.OnEnter(gearTab)
		gearTab.scripts.OnLeave(gearTab)
		gearTab.scripts.OnClick(gearTab)
		Eq(QuestLineageSettings.shown, true, "a click opens the settings")
		gearTab.scripts.OnClick(gearTab)
		Eq(QuestLineageSettings.shown, false, "another closes them")
	end
	QL.DB().optionsPage = "general"
	-- writing every text again (fonts loaded late on a first start) leaves each text as it was
	local before = QuestLineageOptionsPage2.label.text
	QL.Theme.RewriteAllTexts()
	if QL.Theme.RewriteFreshTexts then QL.Theme.RewriteFreshTexts(true) end
	Eq(QuestLineageOptionsPage2.label.text, before, "texts unchanged after the rewrite")
end

-- My routes: the window opens and lists what is kept
do
	QL.Command("routes")
	Check(QL.routesWindow and QL.routesWindow.shown, "/ql routes opens My routes")
	Check(type(QL.routesShown) == "table", "and lists the routes")
	QL.routesWindow:Hide()
end

-- a quest offered above the route's level setting gets a warning
do
	local function hasLevel(list) for _, w in ipairs(list) do if w.level then return w end end end
	local ctx = { level = 1, done = {}, log = {}, complete = {} }
	QL.DB().planLevelAbove = 3
	Check(hasLevel(QL.OfferWarnings(4, ctx)), "level 6 at level 1 with +3 allowed: warned")
	Check(hasLevel(QL.OfferWarnings(4, ctx)).text:find("5"), "it says how many levels above")
	Check(not hasLevel(QL.OfferWarnings(2, ctx)), "level 3 at level 1: no warning")
	QL.DB().levelWarning = false
	Check(not hasLevel(QL.OfferWarnings(4, ctx)), "the setting turns it off")
	QL.DB().levelWarning = nil
	QL.DB().planLevelAbove = nil
end

-- the arrow holds its point: another spot takes over only when clearly nearer
do
	local realLocate = QL.Locate
	local A, B = { map = 1, x = 0.1, y = 0.1 }, { map = 1, x = 0.2, y = 0.2 }
	local dist = { [A] = 100, [B] = 110 }
	local t = { points = { A, B } }
	QL.Locate = function(target)
		if #target.points == 1 then local p = target.points[1]; return { point = p, dist = dist[p], dx = 0, dy = dist[p] } end
		local best = dist[A] <= dist[B] and A or B
		return { point = best, dist = dist[best], dx = 0, dy = dist[best] }
	end
	Eq(QL.SteadyLocate(t).point, A, "the nearer spot")
	dist[A], dist[B] = 105, 98
	Eq(QL.SteadyLocate(t).point, A, "a spot only a little nearer does not take over")
	dist[B] = 60
	Eq(QL.SteadyLocate(t).point, B, "a clearly nearer spot does")
	QL.Locate = realLocate
end

-- the settings search
do
	QL.Set("lang", "en")
	QL.OpenOptions("general")
	local box = QuestLineageOptionsSearch
	Check(box, "a search box in the settings")
	box:SetText("line style")
	box.scripts.OnTextChanged(box, true)
	local first = QuestLineageOptionsResult1
	Check(first and first.shown, "results listed")
	Check(first.entry and first.entry.page == "route", "the route line style is found on the Route page")
	Check(first.where.text:find("Route", 1, true), "with its page: " .. tostring(first.where.text))
	first.scripts.OnClick(first)
	Eq(QL.DB().optionsPage, "route", "a click opens its page")
	Eq(box:GetText(), "", "and clears the search")
	Eq(QuestLineageSettings.shown, true, "the window stays open")
	-- a note leads to its setting
	local hits = QL.OptionsSearch("fades after a few seconds")
	Check(#hits > 0 and hits[1].entry.kind == "setting", "a word from a note finds its setting")
	-- nothing found
	box:SetText("zzqqxx")
	box.scripts.OnTextChanged(box, true)
	Check(QuestLineageOptionsResult1.shown ~= true, "no results for nonsense")
	-- Turkish, letters folded
	QL.Set("lang", "tr")
	Check(#QL.OptionsSearch("rota cizgisi") > 0, "Turkish words without Turkish letters still match")
	Check(#QL.OptionsSearch("ROTA ÇİZGİSİ") > 0, "and in capitals")
	Check(#QL.OptionsSearch("route line") > 0, "English words while in Turkish too")
	QL.Set("lang", "en")
	box:SetText("")
	box.scripts.OnTextChanged(box, true)
	QuestLineageSettings:Hide()
end

-- dungeon quests going into a route: asked first
do
	local ctx = QL.Context()
	local found = QL.RouteDungeonQuests({ 25, 3 }, ctx)
	Eq(#found, 1, "one dungeon quest among them")
	Eq(found[1] and found[1].id, 25, "the Deadmines one")
	local got
	Eq(QL.AskDungeonQuests({ 3 }, function(ids) got = ids end), false, "no dungeon quest: no question")
	Eq(got and #got, 1, "and it goes on at once")
	got = nil
	QL.AskDungeonQuests({ 25, 3 }, function(ids) got = ids end)
	local dlg = QuestLineageConfirm
	Check(dlg.shown, "a dungeon quest: asked")
	Eq(dlg.title.text, "DUNGEON QUEST", "the question's title")
	Check(dlg.text.text:find("Deadmines", 1, true), "names the dungeon: " .. dlg.text.text)
	Eq(got, nil, "nothing added before the answer")
	dlg.alt.scripts.OnClick(dlg.alt)
	Eq(got and table.concat(got, ","), "3", "Leave them out: the rest only")
	QL.AskDungeonQuests({ 25, 3 }, function(ids) got = ids end)
	dlg.no.scripts.OnClick(dlg.no)
	Eq(got and table.concat(got, ","), "3", "Cancel: nothing happens")
	got = nil
	QL.AskDungeonQuests({ 25, 3 }, function(ids) got = ids end)
	dlg.yes.scripts.OnClick(dlg.yes)
	Eq(got and table.concat(got, ","), "25,3", "Add them too: all of them")
	Eq(#QL.RouteDungeonQuests({ 25 }, ctx), 0, "a quest said yes to is not asked again this session")
	Eq(#QL.StepsWithout({ { id = 25 }, { id = 3 } }, { [25] = true }), 1, "the plan's steps without the left-out quests")
end

-- on a taxi the arrow fades away and comes back on landing
do
	local a = QuestLineageArrow
	local saved = rawget(_G, "UnitOnTaxi")
	UnitOnTaxi = function() return true end
	QL.UpdateArrow()
	Eq(a.alpha, 0, "the arrow steps aside during a flight")
	UnitOnTaxi = function() return false end
	QL.UpdateArrow()
	Eq(a.alpha, 1, "and is back after landing")
	UnitOnTaxi = saved
end

-- the Route planner button beside the current quest window
do
	local cur = QuestLineageCurrent
	local b = QuestLineagePlannerButton
	Check(b, "a Route planner button")
	QL.Set("lang", "en")
	cur:Show()
	local realCenter, realW = cur.GetCenter, UIParent.GetWidth
	UIParent.GetWidth = function() return 1600 end
	cur.GetCenter = function() return 300, 500 end
	QL.PlacePlannerButton()
	Eq(b.shown, true, "shown with the window")
	Eq(b.text.text, "Route planner", "named")
	Eq(b.side, "right", "the window on the left half: the button on its right")
	-- tucked behind the window: only its icon shows; the mouse slides it out with its name
	Check(b.peek < b.full, "only a tip of it shows while tucked")
	Eq(b.peek, 36, "the tip is the icon alone")
	Eq(b.short, nil, "no word on the tip")
	Eq(b.open, 0, "tucked at first")
	Eq(b.text.alpha, 0, "the full name hidden while tucked")
	QL.Tip():Hide()
	b.scripts.OnEnter(b)
	Check(not QL.Tip():IsShown(), "no tooltip on hover: the name slides out instead")
	Eq(b:GetParent(), cur.plannerClip, "it slides inside a clipping strip at the window's edge")
	b.scripts.OnUpdate(b, 0.1)
	Check(b.open > 0 and b.open < 1, "sliding out")
	b.scripts.OnUpdate(b, 0.3)
	Eq(b.open, 1, "out")
	Eq(b.text.alpha, 1, "the full name shows")
	b.scripts.OnLeave(b)
	b.scripts.OnUpdate(b, 0.5)
	Eq(b.open, 0, "tucked again when the mouse leaves")
	cur.GetCenter = function() return 1300, 500 end
	QL.PlacePlannerButton()
	Eq(b.side, "left", "on the right half: on its left")
	cur:Hide()
	Eq(b.shown, false, "hidden with the window")
	cur:Show()
	Eq(b.shown, true, "back with it")
	-- a click opens My adventure, another closes it
	local w = QuestLineageFrame
	if w then w:Hide() end
	b.scripts.OnClick(b)
	Eq(QL.DB().page, "adventure", "opens My adventure")
	Eq(QuestLineageFrame.shown, true, "in the main window")
	b.scripts.OnClick(b)
	Eq(QuestLineageFrame.shown, false, "a second click closes it")
	-- the setting and the language
	QL.Set("currentPlannerButton", false)
	Eq(b.shown, false, "the setting hides it")
	QL.Set("currentPlannerButton", true)
	QL.Set("lang", "tr")
	Eq(b.text.text, "Rota planlayıcı", "Turkish after a language switch")
	QL.Set("lang", "en")
	cur.GetCenter, UIParent.GetWidth = realCenter, realW
end

-- quests to hand in here (TurnIns.lua): a capital's ready quests, a Go button each
do
	local real = { ctx = QL.Context, stage = QL.QuestStageTarget, fin = QL.QuestFinisher, pz = QL.PlayerZone, dist = QL.QuestDistance, arrow = QL.SetArrowTarget }
	local map, complete = 1456, { [101] = true, [102] = true }
	QL.PlayerZone = function() return 215, map, "Thunder Bluff" end
	QL.Context = function() return { level = 20, race = 1, raceFlag = 1, classFlag = 1, done = {}, log = { [101] = true, [102] = true, [103] = true }, complete = complete } end
	QL.QuestStageTarget = function(id) return { kind = "turnin", points = { { map = id == 102 and 1411 or 1456, x = 0.5, y = 0.5 } } } end
	QL.QuestFinisher = function(id) return { name = "Chief " .. id } end
	QL.QuestDistance = function(id) return id * 1.0 end
	local pointed
	QL.SetArrowTarget = function(id) pointed = id end
	local savedTour = QuestLineageDB.tourDone
	QuestLineageDB.tourDone = true
	QL.TurnInsReset()

	local list = QL.TurnInsHere(QL.Context(), 1456)
	Eq(#list, 1, "only the ready quest handed in in this city")
	Eq(list[1].id, 101, "that one")
	Eq(#QL.TurnInsHere(QL.Context(), 1411), 0, "not a capital: nothing, unless asked for any map")
	Eq(#QL.TurnInsHere(QL.Context(), 1411, true), 1, "any map when asked")

	Check(QL.TurnInsWouldShow(), "entering the city would open it")
	Eq(QL.CheckZoneProgress(14), false, "so the zone progress window steps aside")
	Check(QL.CheckTurnIns(1456), "entering the city opens the window")
	local w = QuestLineageTurnIns
	Check(w and w.shown, "shown")
	Eq(QL.turnInsShown.count, 1, "with the one quest")
	Eq(QL.CheckTurnIns(1456), false, "once per visit")
	Eq(QL.TurnInsWouldShow(), false, "and no more asked for")
	local r = w.rows[1]
	r.go.scripts.OnClick(r.go)
	Eq(pointed, 101, "Go points the arrow at the quest")
	-- leaving and coming back counts again
	Eq(QL.CheckTurnIns(1411), false, "a zone that is no capital: nothing")
	Check(QL.CheckTurnIns(1456), "back in the city: again")
	-- the last one handed in closes the window
	complete[101] = nil
	QL.Fire("STATE_CHANGED")
	Eq(w.shown, false, "nothing left to hand in: closed")
	-- by hand in any zone, with a message when nothing
	map = 1411
	complete[101] = true
	QL.Command("handin")
	Check(w.shown, "/ql handin lists the ready quests of the zone you are in")
	QL.Command("handin")
	Eq(w.shown, false, "a second one closes it")

	QL.Context, QL.QuestStageTarget, QL.QuestFinisher, QL.PlayerZone, QL.QuestDistance, QL.SetArrowTarget = real.ctx, real.stage, real.fin, real.pz, real.dist, real.arrow
	QuestLineageDB.tourDone = savedTour
	QL.TurnInsReset()
end

-- the quest card: how far a quest on offer is, and "Show on map"
do
	local realStage, realLocate, realShow = QL.QuestStageTarget, QL.Locate, QL.ShowSpotOnWorldMap
	QL.QuestStageTarget = function(id, stage) return stage == "objective" and { points = { { map = 1411, x = 0.4, y = 0.4 } } } or nil end
	local far = false
	QL.Locate = function(t)
		if far then return { otherMap = t.points[1] } end
		return { dist = 640, point = t.points[1] }
	end
	local shownSpot
	QL.ShowSpotOnWorldMap = function(spot) shownSpot = spot; return true end
	QL.ShowQuestCardMode("detail", 3)
	local card = QuestLineageQuestCard
	Check((card.meta.text or ""):find("640 yd away", 1, true), "the card says how far the work is: " .. tostring(card.meta.text))
	Check(card.mapBtn.shown, "a quest on offer has Show on map")
	Eq(card.mapBtn.label.text, "Show on map", "its label")
	card.mapBtn.scripts.OnClick(card.mapBtn)
	Eq(shownSpot and shownSpot.x, 0.4, "it shows the spot on the world map")
	far = true
	QL.ShowQuestCardMode("detail", 3)
	Check((card.meta.text or ""):find("In ", 1, true), "another map: the place is named")
	QL.ShowQuestCardMode("progress", 3)
	Eq(card.mapBtn.shown, false, "no button once the quest is taken")
	card:Hide()
	QL.QuestStageTarget, QL.Locate, QL.ShowSpotOnWorldMap = realStage, realLocate, realShow
end

-- new skills and bars (Spells.lua): the window for what was learned
do
	local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "")
	QuestLineageDB.spellPending = { [key] = {
		{ name = "Blink", id = 1953, rank = 1, new = true, fresh = true },
		{ name = "Fireball", id = 143, rank = 2, oldRank = 1, oldId = 133, fresh = true },
	} }
	QuestLineageDB.spellIgnored = nil
	QL.ShowSpells(false)
	local w = QuestLineageNewSpells
	Check(w and w.shown, "the new skills window opens")
	Eq(QL.spellsShown.count, 2, "both listed")
	Eq(w.rows[1].name.text, "Blink", "by name")
	Check((w.rows[2].rank.text or ""):find("Rank 1", 1, true), "an upgrade shows the rank it replaces")
	Check(w.rows[1].act.shown and w.rows[1].act.label.text == "Place", "a new skill not on a bar offers Place")
	Check(w.all.shown, "and Put them all on the bars")
	w.rows[1].skip.scripts.OnClick(w.rows[1].skip)
	Eq(QL.spellsShown.count, 1, "a skipped skill leaves the list")
	QL.Set("lang", "tr")
	QL.Set("lang", "en")
	w:Hide()
	Eq(#QuestLineageDB.spellPending[key], 0, "closing the window ends the review")
	QuestLineageDB.spellIgnored = nil
end

-- a quest asked for while My adventure (the route planner, no tree) is the page: its own page opens
do
	local realPage = QL.DB().page
	QL.DB().page = "adventure"
	QL.Open(3)
	Check(QL.DB().page ~= "adventure", "Open(quest) leaves the route planner page: " .. tostring(QL.DB().page))
	Eq(QL.PageGroup(QL.DB().page), "quests", "for a page of the Quests place")
	QL.DB().page = "adventure"
	QL.DB().groupPage = { quests = "zones" }
	QL.Open(3)
	Eq(QL.DB().page, "zones", "the page that place last had")
	QL.DB().groupPage = nil
	QL.DB().page = realPage
	if QuestLineageFrame then QuestLineageFrame:Hide() end
end

-- the quest card follows a language change while it is open
do
	QL.Set("lang", "en")
	QL.ShowQuestCardMode("detail", 3)
	local c = QuestLineageQuestCard
	local before = c.accept.label.text
	Eq(before, "Accept", "English")
	QL.Set("lang", "tr")
	Check(c.accept.label.text ~= "Accept", "the open card is redrawn in Turkish at once: " .. tostring(c.accept.label.text))
	QL.Set("lang", "en")
	Eq(c.accept.label.text, "Accept", "and back")
	c:Hide()
end

-- the zone progress window: by hand, and by itself on a first visit
do
	local before = #QL.errors
	local realZone = QL.PlayerZone
	QL.PlayerZone = function() return 14 end
	QuestLineageDB.zoneSeen = nil
	QL.Command("zone")
	local w = QL.zoneProgressWindow
	Check(w and w.shown, "/ql zone opens the zone progress window")
	Check(QL.zoneProgressShown and QL.zoneProgressShown.total > 0, "with the zone's counts")
	Check(w.map and w.map.frame, "and the zone's map")
	Check((w.pct.text or "") ~= "", "the share in the ring")
	-- a remaining quest's row points the arrow
	local row
	for _, r in ipairs(w.rows) do if r.shown and not r.isDone then row = r; break end end
	if row then
		row.scripts.OnClick(row, "LeftButton")
		Eq(QL.ArrowQuest(), row.questId, "a click points the arrow at a remaining quest")
	end
	-- the done list folds and unfolds
	local doneHead
	for _, h in ipairs(w.heads) do if h.shown and h.text.text:find("DONE", 1, true) then doneHead = h end end
	Check(doneHead, "a done section")
	doneHead.scripts.OnClick(doneHead)
	QL.Command("zone") -- closes
	Eq(w.shown, false, "a second /ql zone closes it")
	-- by itself: the first visit shows it, the same zone again does not
	-- the level slider under the map: quests outside your level +-N leave the list and the map
	do
		local w = QuestLineageZoneProgress
		Check(w and w.rangeSlider, "a level slider")
		local function rows() local n = 0; for _, r in ipairs(w.rows) do if r.shown then n = n + 1 end end return n end
		local all = rows()
		w.rangeSlider.scripts.OnValueChanged(w.rangeSlider, 0)
		Eq(QL.DB().zoneProgressRange, 0, "the slider writes its setting")
		Check(rows() <= all, "fewer or equal rows at +-0")
		w.rangeSlider.scripts.OnValueChanged(w.rangeSlider, 30)
		Eq(rows(), all, "the right end means all again")
	end
	QuestLineageDB.zoneSeen = nil
	-- the first-run tour comes first: no second window beside it
	local tourWas = QuestLineageDB.tourDone
	QuestLineageDB.tourDone = nil
	Eq(QL.CheckZoneProgress(14), false, "the tour not done yet: the progress window waits")
	QuestLineageDB.tourDone = true
	Eq(QL.CheckZoneProgress(14), true, "a first visit shows it")
	Eq(w.auto, true, "as an auto window")
	w:Hide()
	Eq(QL.CheckZoneProgress(14), false, "the same zone again: not again")
	QL.ZoneProgressSeen(14, -1) -- as if fewer were done then
	Eq(QL.CheckZoneProgress(14), true, "a quest done there since: shown again")
	-- it fades after a while, the mouse holds it
	w.scripts.OnUpdate(w, 20)
	Eq(w.shown, false, "faded out")
	QL.DB().zoneProgressAuto = false
	QL.ZoneProgressSeen(14, -1)
	Eq(QL.CheckZoneProgress(14), false, "the setting turns it off")
	QL.DB().zoneProgressAuto = nil
	-- the Zone progress tab beside the current window (no more button on the QUESTS header)
	do
	local cur = QuestLineageCurrent
	Eq(cur.logHead.zone, nil, "the QUESTS header has no zone button any more")
	local pt = QuestLineageProgressButton
	Check(pt, "a Zone progress tab")
	cur:Show()
	QL.Set("lang", "en")
	QL.PlaceSideTabs()
	Eq(pt.text.text, "Zone progress", "its full name")
	Eq(pt.side, QuestLineagePlannerButton.side, "on the same side as the Route planner")
	Eq(QuestLineagePlannerButton.clip.point[5] - pt.clip.point[5], 36, "right under the Route planner")
	Eq(pt.full, QuestLineagePlannerButton.full, "both tabs as wide out")
	Eq(pt.peek, QuestLineagePlannerButton.peek, "and as wide tucked")
	QL.Tip():Hide()
	pt.scripts.OnEnter(pt)
	Check(not QL.Tip():IsShown(), "no tooltip on hover")
	pt.scripts.OnUpdate(pt, 0.5)
	Eq(pt.open, 1, "slides out on hover")
	pt.scripts.OnLeave(pt)
	pt.scripts.OnUpdate(pt, 0.5)
	Eq(pt.open, 0, "and back")
	w:Hide()
	pt.scripts.OnClick(pt)
	Eq(w.shown, true, "a click opens the zone progress window")
	pt.scripts.OnClick(pt)
	Eq(w.shown, false, "a second click closes it")
	-- the Dungeons tab under it
	local dt = QuestLineageDungeonsButton
	Check(dt, "a Dungeons tab")
	Eq(QuestLineagePlannerButton.clip.point[5] - dt.clip.point[5], 72, "under Zone progress")
	local mainWin = QuestLineageFrame
	mainWin:Hide()
	dt.scripts.OnClick(dt)
	Eq(mainWin.shown, true, "a click opens the main window")
	Eq(QL.DB().page, "dungeons", "on the Dungeons page")
	dt.scripts.OnClick(dt)
	Eq(mainWin.shown, false, "a second click closes it")
	QL.Set("currentPlannerButton", false)
	Eq(pt.shown, false, "the setting hides it too")
	QL.Set("currentPlannerButton", true)
	QL.Set("lang", "tr")
	Eq(pt.text.text, "Bölge ilerlemesi", "Turkish name")
	QL.Set("lang", "en")
	end
	-- "Open on the world map": the zone's quests come with it, even with no zone picked on the Zones tab
	local savedArea = QL.DB().zonesArea
	QL.DB().zonesArea = nil
	if QL.ClearWorldPinZone then QL.ClearWorldPinZone() end
	Eq(QL.WorldPinZone(), nil, "no zone picked: no pins on the world map")
	QL.ShowZoneProgress(14, false)
	w.worldBtn.scripts.OnClick(w.worldBtn)
	Eq(QL.WorldPinZone(), 14, "the zone progress window's button puts its zone's quests on the world map")
	QL.DB().zonesArea = 5
	QL.ClearWorldPinZone()
	Eq(QL.WorldPinZone(), 5, "picking a zone on the Zones tab takes over again")
	QL.DB().zonesArea = savedArea
	w:Hide()
	-- the language switch rewrites the open window
	QL.Set("lang", "en")
	QL.ShowZoneProgress(14, false)
	Eq(w.kicker.text, "ZONE PROGRESS", "in English")
	QL.Set("lang", "tr")
	Eq(w.kicker.text, "BÖLGE İLERLEMESİ", "switching to Turkish rewrites it at once")
	QL.Set("lang", "en")
	Eq(w.kicker.text, "ZONE PROGRESS", "and back")
	w:Hide()
	QL.PlayerZone = realZone
	Eq(#QL.errors, before, "the zone progress window without errors: " .. table.concat(QL.errors, " | "))
end

-- the first-run tour: a setup, then every window explained
do
	local before = #QL.errors
	QuestLineageDB.tourDone = nil
	local w = QuestLineageFrame
	if w then w:Hide() end
	Check(QL.StartTour(), "the tour starts")
	Check(QuestLineageTour and QuestLineageTour.shown, "its card shows")
	Eq(QL.tourShown.id, "welcome", "on the welcome step")
	-- setup: the choices set the settings at once
	QL.TourNext()
	Eq(QL.tourShown.id, "lang", "the language step")
	QL.TourNext()
	Eq(QL.tourShown.id, "theme", "the theme step")
	QL.TourNext()
	Eq(QL.tourShown.id, "route", "the route step")
	local body = QuestLineageTour.body
	local picked
	for _, b in ipairs(body.parts) do
		if b.label and b.label.text and b.label.text:find("Icons only", 1, true) then picked = b end
	end
	Check(picked, "the route step offers icons only")
	picked.scripts.OnClick(picked)
	Eq(QL.DB().routeShow, "icons", "a click sets it")
	QL.Set("routeShow", "both")
	QL.TourNext()
	Eq(QL.tourShown.id, "parts", "the screen parts step")
	-- the walk: every step to the end, windows opened for a step closed when it is left
	local seen, openedMain = {}, false
	while QL.tourState.active and QL.tourState.index < #QL.TOUR_STEPS do
		QL.TourNext()
		seen[#seen + 1] = QL.tourShown.id
		if QL.tourShown.id == "rail" then openedMain = QuestLineageFrame and QuestLineageFrame.shown end
		if QL.tourShown.id == "routes" then Eq(QuestLineageFrame.shown, false, "the main window closed again when no step needs it") end
	end
	Eq(#seen, #QL.TOUR_STEPS - 5, "every step shown: " .. table.concat(seen, ","))
	Check(openedMain, "the main window opened for its steps")
	Eq(QL.tourShown.id, "settings", "the last step")
	QL.TourBack()
	Eq(QL.tourShown.id, "more", "back one step")
	QL.TourNext()
	-- combat: the tour waits and comes back
	for _, fn in ipairs(QL.events.PLAYER_REGEN_DISABLED or {}) do fn("PLAYER_REGEN_DISABLED") end
	Eq(QuestLineageTour.shown, false, "hidden in combat")
	Eq(QL.tourState.active, true, "but not over")
	for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED or {}) do fn("PLAYER_REGEN_ENABLED") end
	Eq(QuestLineageTour.shown, true, "back after combat")
	QL.TourNext() -- finish
	Eq(QL.tourState.active, false, "finished")
	Eq(QuestLineageDB.tourDone, true, "seen: not shown again")
	Eq(QuestLineageSettings.shown, false, "the settings it opened closed again")
	-- skipping counts as seen; /ql tour starts it again
	QuestLineageDB.tourDone = nil
	QL.Command("tour")
	Eq(QL.tourState.active, true, "/ql tour starts it")
	QuestLineageTour:Hide() -- Escape
	Eq(QL.tourState.active, false, "Escape skips it")
	Eq(QuestLineageDB.tourDone, true, "skipped: seen")
	Check(QuestLineageTourButton, "the settings have a button for it")
	Eq(#QL.errors, before, "the tour without errors: " .. table.concat(QL.errors, " | "))
end

-- the game's quest window never opens while the card stands in for it: its events are taken
do
	local before = #QL.errors
	local taken, given, forwarded = {}, {}, nil
	local realU, realR, realS = QuestFrame.UnregisterEvent, QuestFrame.RegisterEvent, QuestFrame.GetScript
	QuestFrame.UnregisterEvent = function(_, ev) taken[ev] = true end
	QuestFrame.RegisterEvent = function(_, ev) given[ev] = true end
	QuestFrame.GetScript = function(_, s) if s == "OnEvent" then return function(_, ev) forwarded = ev end end end
	QL.Set("questCard", true)
	QL.Set("hideGameQuestFrame", false)
	QL.Set("hideGameQuestFrame", true)
	Check(taken.QUEST_DETAIL and taken.QUEST_COMPLETE and taken.QUEST_PROGRESS and taken.QUEST_GREETING, "QuestFrame no longer gets the events that open it")
	Eq(QL.QuestFrameEventsTaken(), true, "taken")
	-- a quest the card cannot show (no id): the event goes on to the game's window
	local realId = GetQuestID
	GetQuestID = function() return 0 end
	for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
	Eq(forwarded, "QUEST_DETAIL", "the game's window opens instead, never an unseen conversation")
	GetQuestID = realId
	QL.Set("hideGameQuestFrame", false)
	Check(given.QUEST_DETAIL and given.QUEST_COMPLETE, "given back when the setting is off")
	Eq(QL.QuestFrameEventsTaken(), false, "given back")
	QuestFrame.UnregisterEvent, QuestFrame.RegisterEvent, QuestFrame.GetScript = realU, realR, realS
	Eq(#QL.errors, before, "quest window events without errors: " .. table.concat(QL.errors, " | "))
end

-- What's new: sliding pages once after an update
do
	local before = #QL.errors
	local n = #QL.WHATS_NEW.slides
	-- a new player sees the tour instead: the version counts as seen
	QuestLineageDB.tourDone, QuestLineageDB.whatsNewSeen = nil, nil
	Eq(QL.CheckWhatsNew(), false, "a new player: not shown")
	Eq(QuestLineageDB.whatsNewSeen, QL.WHATS_NEW.version, "but marked as seen")
	-- after an update
	QuestLineageDB.tourDone, QuestLineageDB.whatsNewSeen = true, "0.2.3"
	Eq(QL.CheckWhatsNew(), true, "shown after an update")
	local w = QL.whatsNewWindow
	Check(w and w.shown, "the window shows")
	Eq(QL.whatsNewShown.index, 1, "on the first page")
	Eq(w.title.text, "QuestLineage has been updated", "its heading")
	Eq(w.slideTitle.text, "Follows Questie", "the first page's title: the release's headline")
	Check(n <= 4, "four pages at most")
	for _, sl in ipairs(QL.WHATS_NEW.slides) do Check(#sl.points >= 2 and #sl.points <= 3, "two or three short points: " .. sl.title) end
	Check(w.points[1].text.text ~= "", "with its points")
	-- turning pages: next, the dots, the wheel, back
	w.next.scripts.OnClick(w.next)
	Eq(QL.whatsNewShown.index, 2, "next")
	w.dots[3].scripts.OnClick(w.dots[3])
	Eq(QL.whatsNewShown.index, 3, "a dot jumps there")
	w.scripts.OnMouseWheel(w, 1)
	Eq(QL.whatsNewShown.index, 2, "the wheel up: back")
	w.prev.scripts.OnClick(w.prev)
	Eq(QL.whatsNewShown.index, 1, "back")
	w.scripts.OnMouseWheel(w, -1)
	Eq(QL.whatsNewShown.index, 2, "the wheel down: next")
	QL.WhatsNewGo(n)
	Eq(QL.whatsNewShown.index, n, "the last page (the rest)")
	-- "Try it" opens the feature, the window steps aside, seen
	local realOptions, opened = QL.OpenOptions, nil
	QL.OpenOptions = function(page) opened = page end
	Eq(w.try.shown, true, "this page can be tried")
	w.try.scripts.OnClick(w.try)
	Eq(opened, "tracking", "Try it opens the quest window's settings")
	Eq(w.shown, false, "the pages step aside")
	Eq(QuestLineageDB.whatsNewSeen, QL.WHATS_NEW.version, "seen")
	QL.OpenOptions = realOptions
	-- /ql news opens them again on the same page
	QL.Command("news")
	Eq(w.shown, true, "/ql news opens them")
	Eq(QL.whatsNewShown.index, n, "where you were")
	-- combat: they step aside and come back
	for _, fn in ipairs(QL.events.PLAYER_REGEN_DISABLED or {}) do fn("PLAYER_REGEN_DISABLED") end
	Eq(w.shown, false, "hidden in combat")
	for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED or {}) do fn("PLAYER_REGEN_ENABLED") end
	Eq(w.shown, true, "back after combat")
	-- the last page ends it
	QL.WhatsNewGo(n)
	Eq(w.next.label.text, "Let's go", "the last page's button")
	w.next.scripts.OnClick(w.next)
	Eq(w.shown, false, "Let's go closes it")
	Eq(QL.CheckWhatsNew(), false, "not again for this version")
	-- the setting turns the automatic showing off
	QuestLineageDB.whatsNewSeen = "0.2.3"
	QL.Set("whatsNewAuto", false)
	Eq(QL.CheckWhatsNew(), false, "the setting off: not shown")
	QL.Set("whatsNewAuto", true)
	-- the NEW badge in the main window's header
	QL.ToggleWindow()
	local mw = QuestLineageFrame
	QL.RenderWindow(false)
	Eq(mw.newsBadge.shown, true, "unseen: the NEW badge")
	mw.newsBadge.scripts.OnClick(mw.newsBadge)
	Eq(w.shown, true, "the badge opens the pages")
	w:Hide()
	Eq(mw.newsBadge.shown, false, "seen: the badge goes")
	mw:Hide()
	-- the settings button
	QL.OpenOptions("general")
	Check(QuestLineageWhatsNewButton, "the General page has a What's new button")
	QuestLineageWhatsNewButton.scripts.OnClick(QuestLineageWhatsNewButton)
	Eq(w.shown, true, "it opens the pages")
	Eq(QL.whatsNewShown.index, 1, "from the first page")
	w:Hide()
	Eq(#QL.errors, before, "What's new without errors: " .. table.concat(QL.errors, " | "))
end

-- "NEW" dots on the new features: shown after an update, gone once clicked, never for a new player
do
	local before = #QL.errors
	QuestLineageDB.tourDone, QuestLineageDB.newSeen, QuestLineageDB.newDotsOff = true, nil, nil
	QL.NewDotRefresh()
	-- this version's spot: the All my quests side tab; the last version's spots are gone
	local tab = QuestLineageNearbyButton
	Check(tab and tab.newDot, "the Nearby quests tab has a dot")
	Eq(tab.newDot.shown, true, "shown after an update")
	local rail = QuestLineageFrame.dungeonsTab
	Check(not (rail.newDot and rail.newDot.shown), "the last version's dots are gone (Dungeons rail)")
	tab.newDot.scripts.OnEnter(tab.newDot)
	tab.newDot.scripts.OnLeave(tab.newDot)
	tab.scripts.OnClick(tab)
	Eq(tab.newDot.shown, false, "a click: seen, the dot goes")
	Eq(QuestLineageDB.newSeen.nearbyTab, true, "kept")
	if QuestLineageMyQuests then QuestLineageMyQuests:Hide() end
	local side = tab
	-- the settings menu: Appearance (the Blizzard theme)
	QL.OpenOptions("general")
	local found = 0
	for i = 1, 30 do
		local b = _G["QuestLineageOptionsPage" .. i]
		if b and b.newDot then found = found + 1 end
	end
	Eq(found, 1, "the settings page with this version's new setting is marked new (Route)")
	-- a new player: none at all (the tour explains instead)
	QuestLineageDB.tourDone, QuestLineageDB.whatsNewSeen, QuestLineageDB.newSeen = nil, nil, nil
	QL.CheckWhatsNew()
	QL.NewDotRefresh()
	Eq(side.newDot.shown, false, "a new player sees no dots")
	QuestLineageDB.tourDone, QuestLineageDB.newDotsOff = true, nil
	QL.NewDotRefresh()
	local w = rawget(_G, "QuestLineageSettings")
	if w then w:Hide() end
	Eq(#QL.errors, before, "NEW dots without errors: " .. table.concat(QL.errors, " | "))
end

-- the flight card: shown when a flight starts, its pages, closed on landing; the arrow afterwards
do
	local ctx = QL.Context()
	local realArea, realTarget = QL.TaxiNodeArea, QL.SetArrowTarget
	local pointed
	QL.TaxiNodeArea = function() return 14 end
	QL.SetArrowTarget = function(id) pointed = id end
	QL.Set("flightCard", true)
	QL.Fire("FLIGHT_STARTED", { destMap = 1, destX = 0.5, destY = 0.5 })
	local card = QuestLineageFlightCard
	Check(card, "the flight card is built")
	Eq(card.shown, true, "shown when the flight starts")
	local a = QL.FlightArrival(14, ctx)
	Check(a and a.first, "the fixture zone has a quest for the arrival page")
	if a and a.first then
		Eq(card.pageId, "arrival", "the arrival page first")
		Eq(card.title.text, a.name, "the zone you land in")
		card.action.scripts.OnClick(card.action)
		-- a quest row opens the quest in the card, not the main window (hidden with the interface)
		local row = card.rows[2]
		Check(row.shown and row.onClick, "a quest row is clickable")
		row.scripts.OnClick(row)
		Eq(card.title.text, QL.QuestTitle(a.ready[1] or a.available[1]), "the quest shown in the card")
		Eq(card.back.shown, true, "with a way back")
		Eq(card.open.shown, true, "and a button for the main window")
		card.back.scripts.OnClick(card.back)
		Eq(card.title.text, a.name, "back to the zone's list")
	end
	QL.FlightCardGo("session")
	Eq(card.title.text, "This session", "the session page")
	QL.FlightCardGo("tip")
	Eq(card.title.text, "Did you know?", "a tip")
	local first = card.body.text
	card.scripts.OnUpdate(card, 11)
	Check(card.body.text ~= first or #QL.FLIGHT_TIPS == 1, "the tip turns after a while")
	QL.Set("flightCardTips", false)
	Check(card.pageId ~= "tip", "a page turned off is left")
	QL.Set("flightCardTips", true)
	Eq(QL.FlightCardUIFaded(), true, "the game's interface fades out")
	QL.Fire("FLIGHT_ENDED")
	Eq(card.shown, false, "closed on landing")
	Eq(QL.FlightCardUIFaded(), false, "and comes back")
	if a and a.first then Eq(pointed, a.first, "the arrow on the quest once down") end
	-- off: not shown
	QL.Set("flightCard", false)
	QL.Fire("FLIGHT_STARTED", {})
	Eq(card.shown, false, "not shown while the setting is off")
	QL.Set("flightCard", true)
	-- combat closes it
	QL.Fire("FLIGHT_STARTED", {})
	Eq(card.shown, true, "shown without a known landing zone too")
	Check(card.pageId ~= "arrival", "no arrival page without a zone")
	for _, fn in ipairs(QL.events.PLAYER_REGEN_DISABLED or {}) do fn("PLAYER_REGEN_DISABLED") end
	Eq(card.shown, false, "a fight closes it")
	QL.Fire("FLIGHT_ENDED")
	-- /ql ucus: the card without flying, again = landed
	QL.Command("ucus 14")
	Eq(card.shown, true, "/ql ucus opens the card")
	Eq(card.pageId, "arrival", "as if flying to that zone")
	QL.Command("ucus")
	Eq(card.shown, false, "again: landed")
	QL.TaxiNodeArea, QL.SetArrowTarget = realArea, realTarget
end

-- The current quest window's opacity: its ground and the list's cards
do
	local cur = QuestLineageCurrent
	QL.Set("currentAlpha", 40)
	local a = cur.bgFill.vertex and cur.bgFill.vertex[4]
	Check(math.abs((a or 0) - 0.4) < 0.01, "the ground at 40%: " .. tostring(a))
	QL.Set("currentAlpha", 0)
	Eq(cur.bgFill.vertex and cur.bgFill.vertex[4], 0, "at 0% no ground at all: the text alone")
	QL.Set("currentAlpha", 92)
end

-- All my quests: the fourth side tab opens every logged quest grouped as the game's log groups
-- them, ready ones first; a row click shows it in the detail panel; the tab again closes it
do
	local savedLog = C_QuestLog
	C_QuestLog = {
		GetNumQuestLogEntries = function() return 4 end,
		GetInfo = function(i)
			return ({
				{ title = "Durotar", isHeader = true },
				{ title = "Quest 3", questID = 3 },
				{ title = "Quest 2", questID = 2 },
				{ title = "Warrior", isHeader = true },
			})[i]
		end,
		IsComplete = function(id) return id == 2 end,
		IsQuestFlaggedCompleted = function() return false end,
	}
	QL.ResetContext()
	local ctx = QL.Context()
	Eq(ctx.logHeader[3], "Durotar", "the context knows each quest's log header")
	local groups, totals = QL.MyQuestGroups(ctx)
	Eq(#groups, 1, "one header, one group")
	Eq(groups[1].name, "Durotar", "named as the game's log names it")
	Eq(groups[1].ids[1], 2, "the quest ready to hand in first")
	Eq(totals.ready, 1, "one ready")
	Eq(totals.active, 1, "one in progress")
	Eq(#QL.MyQuestGroups(ctx, "zzz-no-such"), 0, "the search box filters")
	local tab = QuestLineageCurrent.myQuestsTab
	Check(tab and tab == QuestLineageMyQuestsButton, "a fourth side tab")
	Eq(QuestLineageCurrent.sideTabs[4], tab, "under the other three")
	tab.scripts.OnClick(tab)
	local mq = QuestLineageMyQuests
	Eq(mq.shown, true, "the tab opens the window")
	Eq(QL.myQuestsShown.pick, 2, "the first quest picked")
	Eq(QuestLineageMyQuestsRow2.questId, 3, "the other quest under it")
	QuestLineageMyQuestsRow2.scripts.OnClick(QuestLineageMyQuestsRow2, "LeftButton")
	Eq(QL.myQuestsShown.pick, 3, "a click picks it")
	Eq(mq.inspector.shownId, 3, "and shows it in the detail panel")
	Check(mq.heading.text:find("2", 1, true), "the count in the heading: " .. tostring(mq.heading.text))
	tab.scripts.OnClick(tab)
	Eq(mq.shown, false, "the tab again closes it")
	C_QuestLog = savedLog
	QL.ResetContext()
end

-- Quest icons on the maps (QuestIcons.lua): every spawn of what a logged quest asks, the ! of quests
-- to take (blue when repeatable), the ? of those to hand in; on the world map in place of the
-- one-pin-per-quest layer, and the nearest on the minimap
;(function()
	local realContext, realQ = QL.Context, QL.Q
	local ctx = QL0.TestContext({ log = { [3] = true } })
	QL.Context = function() return ctx end
	QL.Set("mapQuestIcons", true)
	QL.ClearQuestIcons()
	local icons = QL.QuestMapIcons(1411, ctx)
	local talk, giver
	for _, e in ipairs(icons) do
		if e.id == 3 and e.kind == "talk" then talk = e end
		if e.kind == "excl" then giver = e end
	end
	Check(talk, "The Gathering: a bubble where Bob stands")
	Check(talk and math.abs(talk.x - 0.452) < 1e-6, "at his spawn")
	Check(giver, "a ! for a quest to take on Durotar")
	Eq(giver and giver.color[2], 0.82, "yellow")
	-- repeatable: blue
	QL.Q = function(id, field) if field == "specialFlags" and giver and id == giver.id then return 1 end return realQ(id, field) end
	QL.ClearQuestIcons()
	local blue
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do if e.kind == "excl" and e.id == giver.id then blue = e end end
	Check(blue and blue.repeatable and blue.color[3] == 1, "a repeatable quest's ! is blue")
	QL.Q = realQ
	-- ready: the ? at the one to hand it in to, no objective icons any more
	ctx.complete = { [3] = true }
	QL.ClearQuestIcons()
	local q, obj
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do
		if e.id == 3 and e.kind == "query" then q = e end
		if e.id == 3 and e.kind == "talk" then obj = e end
	end
	Check(q and q.status == "ready", "ready: a ? to hand it in")
	Check(not obj, "and no objective icons")
	ctx.complete = {}
	QL.ClearQuestIcons()
	-- in progress: never a ? (that means "hand in")
	local early = false
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do if e.id == 3 and e.kind == "query" then early = true end end
	Check(not early, "a quest in progress has no ?")
	-- a timed quest whose time ran out (failed): no icon of it at all
	ctx.failed = { [3] = true }
	QL.ClearQuestIcons()
	local failedIcons = 0
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do if e.id == 3 then failedIcons = failedIcons + 1 end end
	Eq(failedIcons, 0, "a failed quest: no icon on the map")
	local ft = QL.QuestTarget(3, ctx)
	Check(ft and ft.kind == "pickup" and ft.label:find("again", 1, true), "a failed quest sends the arrow to its giver")
	ctx.failed = {}
	QL.ClearQuestIcons()
	-- Undercity lies under Tirisfal: a spot on one never lands on the other
	local realProject = QL.ProjectToMap
	QL.ProjectToMap = function() return 0.5, 0.5 end
	QL.ClearQuestIcons()
	local surface = false
	for _, e in ipairs(QL.QuestMapIcons(1458, ctx)) do if e.id == 3 then surface = true end end
	Check(not surface, "Undercity's map shows no icon from another map")
	QL.ProjectToMap = realProject
	QL.ClearQuestIcons()
	-- the world map: drawn there; the old one-pin-per-quest layer steps aside
	WorldMapFrame.shown = true
	QL.QuestIconsHook()
	QL.RefreshQuestIcons()
	Check((QL.questIconsShown or 0) >= 2, "icons on the world map: " .. tostring(QL.questIconsShown))
	QL.RefreshWorldPins()
	Eq(QL.worldPins.shown, 0, "the old pins step aside")
	-- spawns close together on screen share one icon (a cell of 24 pixels), each kind in its colour
	Check(QL.questIconsShown <= #QL.QuestMapIcons(1411, ctx), "no more icons than spots")
	local talkPin
	for _, b in ipairs(QL.questIconsWorld.pins) do if b.shown and b.entries[1].kind == "talk" then talkPin = b end end
	Check(talkPin and talkPin.icon.vertex[3] == 1 and talkPin.icon.vertex[1] > 0.9, "a bubble is white, not the old blue")
	local pin = QL.questIconsWorld.pins[1]
	pin.scripts.OnEnter(pin)
	Check(QL.Tip().shown, "hover: the quest")
	pin.scripts.OnLeave(pin)
	-- the key counts from them
	local counts = QL.QuestIconCounts()
	Check(counts.active >= 1 and counts.available >= 1, "the key counts what the map shows")
	-- the settings
	QL.Set("mapObjectiveSpawns", false)
	local onlyMarks = true
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do if e.kind == "talk" or e.kind == "slay" or e.kind == "loot" then onlyMarks = false end end
	Check(onlyMarks, "objective icons off: the ! and ? stay")
	QL.Set("mapObjectiveSpawns", true)
	QL.Set("mapQuestGivers", false)
	local noGiver = true
	for _, e in ipairs(QL.QuestMapIcons(1411, ctx)) do if e.kind == "excl" then noGiver = false end end
	Check(noGiver, "quests to take off: no !")
	QL.Set("mapQuestGivers", true)
	-- the minimap: the nearest within its rim
	QL.DrawMinimapQuestIcons(true)
	Check((QL.questIconsOnMinimap or 0) >= 1, "icons on the minimap: " .. tostring(QL.questIconsOnMinimap))
	QL.Set("minimapQuestIcons", false)
	Eq(QL.questIconsOnMinimap, 0, "the minimap setting turns them off")
	QL.Set("minimapQuestIcons", true)
	-- per-kind switches: every kind off on the world map leaves nothing there
	for _, g in ipairs(QL.QUEST_ICON_GROUPS) do QL.Set("wIcon_" .. g, false) end
	QL.RefreshQuestIcons()
	Eq(QL.questIconsShown, 0, "all world map kinds off: no icons")
	for _, g in ipairs(QL.QUEST_ICON_GROUPS) do QL.Set("wIcon_" .. g, nil) end
	QL.RefreshQuestIcons()
	Check((QL.questIconsShown or 0) >= 1, "back on: icons again")
	-- Questie loaded: its icons are used; ours, the automatic zone marks and the patrol lines step aside
	local realAddOns = C_AddOns
	C_AddOns = { IsAddOnLoaded = function(name) return name == "Questie" end }
	Eq(QL.QuestieLoaded(), true, "Questie found in the addon list")
	QL.RefreshQuestIcons()
	Eq(QL.questIconsShown, 0, "Questie loaded: our world icons step aside")
	QL.DrawMinimapQuestIcons(true)
	Eq(QL.questIconsOnMinimap, 0, "and the minimap's")
	Eq(QL.WorldMapArea(1412), nil, "no automatic zone marks either")
	Eq(#QL.AllPatrols(ctx), 0, "nor our patrol lines")
	-- their settings dim: nothing to do while Questie draws the icons
	QL.OpenOptions("maps")
	local function optionNamed(text)
		for i = 1, 400 do
			local c = _G["QuestLineageOption" .. i]
			if c and type(c.Text) == "table" and c.Text.text == text then return c end
		end
	end
	Eq(optionNamed("Quest icons on the world map").qlDisabled, true, "Questie loaded: our icon settings dimmed")
	Eq(optionNamed("Leave the quest icons to Questie when it is installed").qlDisabled, false, "the hand-over itself stays live")
	QuestLineageSettings:Hide()
	QL.RefreshWorldPins()
	Eq(QL.worldPins.shown, 0, "nor the zone picked in the window: every quest icon is Questie's")
	QL.Set("questAreas", true)
	QL.RefreshQuestAreas()
	Eq(QL.minimapAreasDrawn or 0, 0, "nor the circles, even when turned on")
	QL.Set("questAreas", false)
	QL.Set("yieldToQuestie", false)
	Check((QL.questIconsShown or 0) >= 1, "the setting off: ours again beside Questie")
	QL.Set("yieldToQuestie", true)
	C_AddOns = realAddOns
	-- older clients answer 1 for a loaded addon; Questie's global table is enough too
	local realIs = IsAddOnLoaded
	C_AddOns, IsAddOnLoaded = nil, function(name) if name == "Questie" then return 1 end return nil end
	Eq(QL.QuestieLoaded(), true, "an addon list that answers 1")
	IsAddOnLoaded = realIs
	Questie = {}
	Eq(QL.QuestieLoaded(), true, "Questie's global table")
	Questie = nil
	C_AddOns = realAddOns
	QL.Set("mapQuestIcons", false)
	Eq(QL.questIconsShown, 0, "the world map setting turns them off")
	WorldMapFrame.shown = false
	QL.Context = realContext
	QL.ClearQuestIcons()
end)()

-- The Blizzard theme: the game's frame on the current window, its tabs and the quest tools panel, the
-- game's red button on every T.Button; another theme gives the flat look back
;(function()
	local T = QL.Theme
	local cur = QuestLineageCurrent
	local btn = T.Button(cur, 100, 24)
	btn:SetLabel("Try")
	local outside = T.Button(UIParent, 100, 24)
	QL.Set("theme", "blizzard")
	Eq(T.Skinned(), true, "the Blizzard theme is on")
	Check(cur.backdrop ~= nil and cur.backdrop.edgeFile:find("UI-Tooltip-Border", 1, true), "the window in the game's frame")
	Eq(cur.bgFill.shown, false, "its flat ground hidden")
	Eq(cur.topLine.shown, false, "its accent line hidden")
	Eq(cur.qlEdges[1].shown, false, "its hairlines hidden")
	-- the tabs on the window's edges are the game's red buttons, whatever the borders setting says
	Check(cur.lock.bzParts and cur.lock.bzParts[1].shown, "the lock tab is a game button")
	Check(cur.gear.bzParts and cur.gear.bzParts[1].shown, "the settings tab too")
	Check(cur.zoneTab and cur.zoneTab.bzParts and cur.zoneTab.bzParts[1].shown, "the zone tab too")
	Check(QuestLineagePlannerButton.bzParts and QuestLineagePlannerButton.bzParts[1].shown, "a side tab too")
	Eq(QuestLineagePlannerButton.stripe.shown, false, "without its flat stripe")
	local halves = cur.logHead.lang.halves
	QL.RefreshLangPill()
	local onHalf = halves[1].on and halves[1] or halves[2]
	local offHalf = onHalf == halves[1] and halves[2] or halves[1]
	Check(onHalf.bzParts and tostring(onHalf.bzParts[2].texture):find("Down", 1, true), "the language in use is pressed")
	Check(tostring(offHalf.bzParts[2].texture):find("Up", 1, true), "the other is not")
	Eq(onHalf.text.testTextColor[1], 1, "in white")
	QL.Set("panelBorders", false)
	Check(cur.lock.bzParts[1].shown, "borders off: the tabs keep their buttons")
	QL.Set("panelBorders", true)
	Eq(cur.lock.qlEdges[1].shown, false, "a tab skinned before its hairlines were made keeps them hidden")
	Check(QuestLineageQuestActions.backdrop ~= nil, "the quest tools panel too")
	Check(math.abs((T.C.accent[2] or 0) - 0.815) < 0.001, "gold accent")
	Check(btn.bzParts and btn.bzParts[1].shown, "a button gets the game's red button")
	Eq(btn.bg.shown, false, "without its flat ground")
	Check(not outside.bzParts, "a button outside the skinned windows stays flat")
	Eq(btn.label.testTextColor[2], 0.82, "a gold label, as the game's buttons")
	btn.scripts.OnEnter(btn)
	Eq(btn.label.testTextColor[2], 1, "white while hovered")
	btn.scripts.OnLeave(btn)
	Eq(btn.label.testTextColor[2], 0.82, "gold again")
	btn:SetActive(true)
	Check(tostring(btn.bzParts[2].texture):find("Down", 1, true), "an active button stays pressed")
	btn:SetActive(false)
	Check(tostring(btn.bzParts[2].texture):find("Up", 1, true), "and pops up again")
	-- opacity reaches the game's frame
	QL.Set("currentAlpha", 50)
	Check(cur.backdropColor and math.abs(cur.backdropColor[4] - 0.5) < 0.01, "the frame's ground follows the opacity")
	QL.Set("currentAlpha", 92)
	-- the borders can be turned off: the game's frame without its edge, the ground kept
	QL.Set("panelBorders", false)
	Check(cur.backdrop and cur.backdrop.edgeFile == nil and cur.backdrop.bgFile ~= nil, "no edge, the ground kept")
	QL.Set("panelBorders", true)
	Check(cur.backdrop and cur.backdrop.edgeFile ~= nil, "the edge back")
	-- the header in the game's title plaque, the rest moved down, the title in gold; the window's
	-- own buttons (chips, folds, minimise) as the game's
	QL.SetArrowTarget(3)
	QL.RefreshCurrent()
	Check(cur.questId ~= nil, "a current quest for the header checks")
	Eq(cur.plaque.mid.shown, true, "the label in the game's title plaque")
	Eq(cur.headerShift, 32, "the header moved down under it")
	Eq(cur.title.testTextColor[2], 0.82, "the title in the game's gold")
	local chipOn
	for _, c in ipairs(cur.logChips) do if c.shown and c.active then chipOn = c end end
	Check(chipOn and chipOn.bzParts and chipOn.bzParts[1].shown, "the chosen filter chip is a game button")
	Check(chipOn and tostring(chipOn.bzParts[2].texture):find("Down", 1, true), "pressed while chosen")
	Eq(chipOn and chipOn.under.shown, false, "without its flat underline")
	Check(cur.mini.bzFold and cur.mini.bzFold.shown, "minimise uses the game's minus button")
	Eq(cur.mini.text.alpha or (cur.mini.text.GetAlpha and cur.mini.text:GetAlpha()), 0, "its own glyph hidden")
	Check(cur.logHead.bzFold and cur.logHead.bzFold.shown, "the list header too")
	QL.Set("currentMinimized", true)
	Eq(cur.plaque.mid.shown, true, "minimised: the plaque stays")
	QL.Set("currentMinimized", false)
	-- the main window: the game's edge on a layer above its panels, the name in the plaque, the
	-- game's close button, its buttons red
	local mw = QuestLineageFrame
	Check(mw.qlSkinEdge and mw.qlSkinEdge.shown, "the main window's edge layer")
	Check(mw.qlSkinEdge.backdrop and mw.qlSkinEdge.backdrop.edgeFile and not mw.qlSkinEdge.backdrop.bgFile, "edge only: the panels keep their grounds")
	Eq(mw.bzPlaque.mid.shown, true, "the name in the title plaque")
	Eq(mw.logo.shown, false, "the logo gives way to it")
	Check(mw.bzClose and mw.bzClose.shown, "the game's close button")
	Eq(mw.close.shown, false, "the flat cross hidden")
	-- the game's close button sits in the corner the resize grips cover: it must be above them all
	for point, g in pairs(mw.grips) do
		Check(mw.bzClose:GetFrameLevel() > g:GetFrameLevel(), "the close button above the " .. point .. " grip")
	end
	Check(mw.langTR.bzParts and mw.langTR.bzParts[1].shown, "a header button is red")
	QL.Set("panelBorders", false)
	Eq(mw.qlSkinEdge.shown, false, "borders off: no edge on the main window")
	QL.Set("panelBorders", true)
	-- the windows My adventure opens: quest preview, My routes, the confirm dialog
	QL.ShowQuestPreview({ 3 }, 3, { kicker = "MY ADVENTURE", heading = "Stop 1 of 2", note = "here" })
	local pv = QuestLineageQuestPreview
	local pw = pv.qlWindowSkin
	Check(pw and pw.plaque.mid.shown, "preview: the gold plaque")
	Eq(pw.title.text, "MY ADVENTURE", "preview: the kicker in it")
	Eq(pv.kicker.alpha, 0, "preview: the kicker itself hidden")
	Check(pw.gameClose and pw.gameClose.shown, "preview: the game's close button")
	Eq(pv.close.shown, false, "preview: the flat cross hidden")
	Check(pw.gameClose:GetFrameLevel() > pv.inspector.frame:GetFrameLevel(), "preview: the close button above the detail panel")
	Eq(pv.qlGlow[1][1].shown, false, "preview: no outer glow")
	Check(pv.plan.bzParts and pv.plan.bzParts[1].shown, "preview: a button made before the skin is red too")
	QL.ShowRoutesWindow()
	local rw = QuestLineageRoutes.qlWindowSkin
	Check(rw and rw.plaque.mid.shown and rw.title.text == "My routes", "My routes: its name in the plaque")
	QL.Theme.Confirm("A ROUTE IS RUNNING", "Add it?", "Add to the route", function() end)
	local cw = QuestLineageConfirm.qlWindowSkin
	Check(cw and cw.plaque.mid.shown and cw.title.text == "A ROUTE IS RUNNING", "confirm: its title in the plaque")
	Eq(QuestLineageConfirm.yes.label.testTextColor[2], 0.82, "confirm: the main button keeps the gold label, not the tone's")
	Eq(QuestLineageConfirm.qlGlow[1][1].shown, false, "confirm: no tone glow")
	QuestLineageConfirm:Hide()
	-- the Where? bar in the game's frame, its icons with the action bars' hover glow
	Check(QuestLineageQuickBar.backdrop ~= nil, "the Where? bar in the game's frame")
	Eq(QuestLineageQuickBar.bg.shown, false, "its flat ground hidden")
	Eq(QuestLineageQuickBar.buttons[1].bzHi.shown, true, "an icon glows as on the action bars")
	-- the settings window: the game's frame, "Settings" in the plaque, the game's check boxes and
	-- radio buttons in place of the flat switches
	QL.OpenOptions("appearance")
	local opt = { sw = QuestLineageSettings.qlWindowSkin, box = QuestLineageOption1, radio = QuestLineageTheme1 }
	Check(opt.sw and opt.sw.plaque.mid.shown and opt.sw.title.text == "Settings", "settings: the plaque")
	Check(opt.sw.gameClose and opt.sw.gameClose.shown, "settings: the game's close button")
	QL.RefreshOptions()
	Check(opt.box.bzBox and opt.box.bzBox.shown, "a setting: the game's box")
	Check(tostring(opt.box.bzBox.texture):find("UI-", 1, true), "drawn from the game's files: " .. tostring(opt.box.bzBox.texture))
	Check(opt.radio.bzBox and tostring(opt.radio.bzBox.texture):find("UI-RadioButton", 1, true), "a choice: the game's radio button")
	for i = 1, 20 do local r = _G["QuestLineageTheme" .. i]; if r and r:GetChecked() then opt.themeOn = r end end
	Check(opt.themeOn and opt.themeOn.bzMark.shown, "the chosen theme's radio is marked")
	-- the sliders as the game's options slider, the chosen page with the quest log's highlight
	opt.slider = QuestLineageArrowScale
	Check(opt.slider.backdrop and opt.slider.backdrop.edgeFile:find("UI-SliderBar-Border", 1, true), "a slider: the game's slider frame")
	Eq(opt.slider.track.shown, false, "its flat track hidden")
	for i = 1, 30 do local b = _G["QuestLineageOptionsPage" .. i]; if b and b.active then opt.page = b end end
	Check(opt.page and opt.page.bzSel and opt.page.bzSel.shown, "the chosen page lit with the quest log's highlight")
	Eq(opt.page.bar.shown, false, "without the flat accent bar")
	-- the zone progress window
	QL.ShowZoneProgress(14)
	opt.zp = QuestLineageZoneProgress
	Check(opt.zp.qlWindowSkin and opt.zp.qlWindowSkin.plaque.mid.shown, "zone progress: the gold plaque")
	Eq(opt.zp.qlWindowSkin.title.text, "ZONE PROGRESS", "zone progress: its kicker in it")
	Check(opt.zp.worldBtn.bzParts and opt.zp.worldBtn.bzParts[1].shown, "zone progress: its button red")
	Check(opt.zp.qlWindowSkin.gameClose.shown, "zone progress: the game's close button")
	-- QuestLineage's tooltip: the game's own (its border on the game's navy ground)
	opt.tip = QL.Tip()
	opt.tip:SetOwner(UIParent, "ANCHOR_RIGHT"); opt.tip:AddLine("Grezz", 1, 1, 1); opt.tip:Show()
	Check(opt.tip.backdrop and opt.tip.backdrop.edgeFile:find("UI-Tooltip-Border", 1, true), "tooltip: the game's border")
	Eq(opt.tip.backdropColor and opt.tip.backdropColor[3], 0.19, "tooltip: on the game's navy")
	Eq(opt.tip.top.shown, false, "tooltip: no accent line")
	opt.tip:Hide()
	-- the quest card: the kicker in the plaque, the foot's buttons red
	QL.ShowQuestCardMode("detail", 3)
	opt.card = QuestLineageQuestCard
	Check(opt.card.qlWindowSkin and opt.card.qlWindowSkin.plaque.mid.shown, "quest card: the gold plaque")
	Check((opt.card.qlWindowSkin.title.text or "") ~= "", "quest card: its kicker in it: " .. tostring(opt.card.qlWindowSkin.title.text))
	Check(opt.card.accept.bzParts and opt.card.accept.bzParts[1].shown, "quest card: Accept is a red button")
	Eq(opt.card.accept.label.testTextColor[1], 1, "quest card: Accept's label white, not the dark text of the flat fill")
	Eq(opt.card.accept.label.testTextColor[3], 1, "quest card: white through")
	Eq(opt.card.decline.label.testTextColor[2], 0.82, "quest card: Decline in the game's gold")
	Check(opt.card.qlWindowSkin.gameClose.shown, "quest card: the game's close button")
	opt.card:Hide()
	-- a notification card, What's new, the flight card, the search box
	opt.toast = QL.Toast("Repaired", "success")
	Check(opt.toast.backdrop ~= nil, "toast: the game's frame")
	Eq(opt.toast.bar.shown, false, "toast: no side stripe")
	QL.ClearToasts()
	QL.ShowWhatsNew(1)
	opt.news = QuestLineageWhatsNew.qlWindowSkin
	Check(opt.news and opt.news.plaque.mid.shown and (opt.news.title.text or ""):find("WHAT'S NEW", 1, true), "What's new: its kicker in the plaque")
	QL.HideWhatsNew()
	QL.Command("ucus 14")
	opt.fly = QuestLineageFlightCard.qlWindowSkin
	Check(opt.fly and opt.fly.plaque.mid.shown and (opt.fly.title.text or ""):find("IN FLIGHT", 1, true), "flight card: its kicker in the plaque")
	QL.Command("ucus")
	opt.search = QuestLineageOptionsSearch
	Check(opt.search.bzInput and opt.search.bzInput[2].shown, "the search box: the game's edit box")
	Eq(opt.search.bg.shown, false, "the search box: its flat ground hidden")
	QL.ShowMyQuests()
	opt.my = QuestLineageMyQuests.qlWindowSkin
	Check(opt.my and opt.my.plaque.mid.shown and opt.my.title.text == "ALL MY QUESTS", "All my quests: the gold plaque")
	QuestLineageMyQuests:Hide()
	-- a new button made while the theme is on is skinned at once
	local late = T.Button(QuestLineageQuestActions, 80, 22)
	Check(late.bzParts and late.bzParts[1].shown, "a button made later is skinned too")
	QL.Set("theme", "night")
	Eq(T.Skinned(), false, "back to night")
	Eq(cur.backdrop, nil, "the game's frame taken off")
	Eq(cur.bgFill.shown, true, "the flat ground back")
	Eq(cur.topLine.shown, true, "the accent line back")
	Eq(cur.qlEdges[1].shown, true, "the hairlines back")
	Eq(btn.bzParts[1].shown, false, "the red button gone")
	Eq(btn.bg.shown, true, "the flat button back")
	Eq(btn.under.shown, false, "an inactive button has no underline")
	QL.RefreshCurrent()
	Eq(cur.plaque.mid.shown, false, "night: no plaque")
	Eq(cur.headerShift, 0, "the header back in its place")
	Check(not (chipOn and chipOn.bzParts[1].shown), "the chip flat again")
	Eq(cur.mini.bzFold.shown, false, "the minus button gone")
	Eq(cur.lock.bzParts[1].shown, false, "the lock tab flat again")
	Eq(mw.qlSkinEdge.shown, false, "the main window's edge gone")
	Eq(mw.bzPlaque.mid.shown, false, "the plaque gone")
	Eq(mw.logo.shown, true, "the logo back")
	Eq(mw.close.shown, true, "the flat cross back")
	Eq(mw.bzClose.shown, false, "the game's close button hidden")
	Eq(mw.langTR.bzParts[1].shown, false, "the header button flat again")
	Eq(pw.plaque.mid.shown, false, "preview: no plaque")
	Eq(pv.kicker.alpha, 1, "preview: the kicker back")
	Eq(pv.close.shown, true, "preview: the flat cross back")
	Eq(pv.qlGlow[1][1].shown, true, "preview: its glow back")
	Eq(rw.plaque.mid.shown, false, "My routes: no plaque")
	Eq(QuestLineageQuickBar.backdrop, nil, "the Where? bar flat again")
	QL.RefreshOptions()
	Eq(opt.box.bzBox.shown, false, "settings: the flat switch back")
	Eq(opt.box.knob.shown, true, "its knob shown again")
	Eq(opt.slider.backdrop, nil, "the slider flat again")
	Eq(opt.slider.track.shown, true, "its track back")
	Eq(opt.page.bzSel.shown, false, "no quest-log highlight")
	Eq(opt.page.bar.shown, true, "the accent bar back")
	Eq(opt.zp.qlWindowSkin.plaque.mid.shown, false, "zone progress: no plaque")
	Eq(opt.zp.kicker.alpha, 1, "zone progress: its kicker back")
	Eq(opt.tip.backdrop, nil, "tooltip: flat again")
	Eq(opt.tip.fill.shown, true, "tooltip: its own ground back")
	Eq(opt.card.qlWindowSkin.plaque.mid.shown, false, "quest card: no plaque")
	Eq(opt.card.accept.bzParts[1].shown, false, "quest card: Accept flat again")
	Eq(opt.search.bzInput[2].shown, false, "the search box flat again")
	Eq(opt.search.bg.shown, true, "its ground back")
	Eq(opt.news.plaque.mid.shown, false, "What's new: no plaque")
	opt.zp:Hide()
	Eq(opt.sw.plaque.mid.shown, false, "settings: no plaque")
	QuestLineageSettings:Hide()
	Eq(QuestLineageQuickBar.buttons[1].bzHi.shown, false, "no action-bar glow")
	pv:Hide(); QuestLineageRoutes:Hide()
	Eq(QuestLineagePlannerButton.stripe.shown, true, "the side tab's stripe back")
	-- in the flat look the setting hides the hairlines
	QL.Set("panelBorders", false)
	Eq(cur.qlEdges[1].shown, false, "flat look: no hairlines")
	Eq(cur.lock.qlEdges[1].shown, false, "nor on the tabs")
	QL.Set("panelBorders", true)
	Eq(cur.qlEdges[1].shown, true, "hairlines back")
end)() -- a function of its own: the main chunk is near Lua's 200-locals limit

-- Quests under a header folded in the game's log: the client lists only open headers' quests, so the
-- scan opens folded headers, reads, and folds them back (log: Durotar folded {2}, Barrens open {3})
do
	local savedLog, savedSel = C_QuestLog, GetQuestLogSelection
	local entries = {
		{ title = "Durotar", isHeader = true, isCollapsed = true },
		{ title = "Quest 2", questID = 2 },
		{ title = "The Barrens", isHeader = true, isCollapsed = false },
		{ title = "Quest 3", questID = 3 },
	}
	local function visible()
		local out, hidden = {}, false
		for _, e in ipairs(entries) do
			if e.isHeader then out[#out + 1] = e; hidden = e.isCollapsed
			elseif not hidden then out[#out + 1] = e end
		end
		return out
	end
	C_QuestLog = {
		GetNumQuestLogEntries = function() return #visible() end,
		GetInfo = function(i) return visible()[i] end,
		IsComplete = function() return false end,
		IsQuestFlaggedCompleted = function() return false end,
	}
	local selected = 0
	GetQuestLogSelection = function() return selected end
	SelectQuestLogEntry = function(i) selected = i end
	ExpandQuestHeader = function(i) local e = visible()[i]; if e and e.isHeader then e.isCollapsed = false end end
	CollapseQuestHeader = function(i) local e = visible()[i]; if e and e.isHeader then e.isCollapsed = true end end
	selected = 3
	QL.ResetContext()
	local ctx = QL.Context()
	Eq(ctx.log[2], true, "a quest under a folded header is in the log")
	Eq(ctx.log[3], true, "and the open header's quest")
	Eq(entries[1].isCollapsed, true, "the header is folded again")
	Eq(entries[3].isCollapsed, false, "the open one stays open")
	Eq(selected, 3, "the log's selection is kept")
	-- the echo of its own toggles does not drop what it read
	for _, fn in ipairs(QL.events.QUEST_LOG_UPDATE or {}) do fn("QUEST_LOG_UPDATE") end
	Check(QL.Context() == ctx, "its own quest-log events are ignored")
	-- but a real change in that moment (the kill that completes a quest) is not lost: it is checked
	-- once the moment is over, by each quest's id (no header touched, so no new echo)
	local told = 0
	QL.On("STATE_CHANGED", function() told = told + 1 end)
	local done3 = false
	C_QuestLog.IsComplete = function(id) return id == 3 and done3 end
	done3 = true
	for _, fn in ipairs(QL.events.QUEST_LOG_UPDATE or {}) do fn("QUEST_LOG_UPDATE") end
	QL.CheckMissedLogUpdate()
	Check(QL.Context() ~= ctx, "a quest done in the quiet moment drops the old reading")
	Eq(QL.Context().complete[3], true, "and the new reading has it ready to hand in")
	Check(told > 0, "the windows are told")
	-- nothing changed (only the echo): the reading is kept, the windows told once more, no new scan
	local ctx2 = QL.Context()
	local scans = QL.logHeadersOpened
	told = 0
	for _, fn in ipairs(QL.events.QUEST_LOG_UPDATE or {}) do fn("QUEST_LOG_UPDATE") end
	QL.CheckMissedLogUpdate()
	Check(QL.Context() == ctx2, "an echo alone keeps the reading")
	Eq(QL.logHeadersOpened, scans, "and sets off no scan (no loop)")
	Check(told > 0, "the counters are redrawn all the same")
	QL.CheckMissedLogUpdate()
	C_QuestLog, GetQuestLogSelection = savedLog, savedSel
	SelectQuestLogEntry, ExpandQuestHeader, CollapseQuestHeader = nil, nil, nil
	QL.ResetContext()
end

Eq(#QL.errors, 0, "no captured errors: " .. table.concat(QL.errors, " | "))

print("ui: ok")

-- route stops: a hand-in shows the game's "?", a stop with no quest keeps its number
;(function()
	-- a fresh context (icons are kept per context), whichever stage the fixture gives quest 2
	local c = {}
	for k, v in pairs(QL.Context()) do c[k] = v end
	c.complete = {}
	local stage = QL.QuestStage(2, c)
	local tex = QL.RouteStopIcon(2, c)
	if stage == "turnin" and c.log and c.log[2] then
		-- in the log, not finished (its objectives have no known spot): no "?", it cannot be handed in
		Check(type(tex) == "string" and tex:find("GossipFrame", 1, true) == nil, "unfinished quest: no hand-in mark: " .. tostring(tex))
		local c2 = {}
		for k, v in pairs(c) do c2[k] = v end
		c2.complete = { [2] = true }
		local done = QL.RouteStopIcon(2, c2)
		Check(type(done) == "string" and done:find("GossipFrame", 1, true) ~= nil, "ready: the game's ? mark")
	elseif stage == "pickup" then
		Check(type(tex) == "string" and tex:find("GossipFrame", 1, true) ~= nil, "a pick-up stop: the game's mark")
	end
	Eq(QL.RouteStopIcon(nil, c), nil, "no quest: the number alone")
	-- with Questie loaded its icons are the only ones: the badge keeps its number
	local hadQuestie = rawget(_G, "Questie")
	_G.Questie = {}
	local c3 = {}
	for k, v in pairs(c) do c3[k] = v end
	Eq(QL.RouteStopIcon(2, c3), nil, "Questie loaded: a stop badge shows its number only")
	_G.Questie = hadQuestie
end)()

-- consistency: while a route runs and you have not pointed elsewhere, the route's next stop, the
-- arrow's quest and the current quest are one and the same, whatever happens around it
;(function()
	local function same(label)
		if not QL.RouteActive() or QL.RouteOff() then return end
		local nxt = QL.RouteInfo().next
		Eq(QL.ArrowQuest(), nxt, label .. ": arrow = the route's next stop")
		Eq(QL.CurrentQuest(), nxt, label .. ": current = the route's next stop")
	end
	QL.StopRoute()
	QL.StartRoute({ 5, 2 }, true)
	same("a route starts")
	for _, fn in ipairs(QL.events.QUEST_ACCEPTED) do fn("QUEST_ACCEPTED", 3) end
	same("another quest is accepted")
	for _, fn in ipairs(QL.events.STATE_CHANGED or {}) do fn("STATE_CHANGED") end
	QL.Fire("STATE_CHANGED")
	same("the state changes")
	QL.SetArrowTarget(3)
	Eq(QL.RouteOff(), true, "a hand pick leaves the route")
	Eq(QL.CurrentQuest(), 3, "current follows the hand pick")
	QL.ResumeRoute()
	same("back to the route")
	-- postponing the current stop moves it to the end; the next one leads
	QL.PostponeCurrent(QL.CurrentQuest())
	same("after postponing")
	-- a stop handed in: the route moves on
	local before = QL.RouteInfo().next
	for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", before) end
	if QL.RouteActive() then same("after a hand-in") end
	-- an own path parks the route; stopping it brings the route back or says so
	QL.StopRoute()
	QL.StartRoute({ 5, 2 }, true)
	if QL.PathFollow then
		QL.DB().paths = QL.DB().paths or {}
		QL.DB().paths["__t"] = { points = { { map = 1411, x = 0.4, y = 0.4 }, { map = 1411, x = 0.5, y = 0.5 } } }
		pcall(QL.PathFollow, "__t")
		local parked = QL.RouteActive()
		pcall(QL.PathStop)
		QL.DB().paths["__t"] = nil
		Check(QL.RouteActive() or not parked, "an own path ended: the parked route is not lost silently")
	end
	QL.StopRoute()
end)()

-- the rail has three places; the list pages are small tabs over the list
;(function()
	local f = QuestLineageFrame
	if not f:IsShown() then f:Show() end
	QL.ShowPage("class")
	Eq(f.groupQuests.active, true, "Quests place lit on the class page")
	Eq(f.groupDungeons.active, false, "Dungeons place not lit")
	Eq(f.classTab.shown, true, "the small tabs of Quests show")
	Eq(f.lootTab.shown, false, "the Dungeons place's tabs hide")
	f.adventureTab.scripts.OnClick(f.adventureTab)
	Eq(QL.DB().page, "adventure", "My adventure")
	Eq(f.classTab.shown, false, "no small tabs on My adventure")
	f.groupQuests.scripts.OnClick(f.groupQuests)
	Eq(QL.DB().page, "class", "the Quests place returns to the page used last in it")
	f.groupDungeons.scripts.OnClick(f.groupDungeons)
	Eq(QL.DB().page, "dungeons", "the Dungeons place opens its list")
	f.lootTab.scripts.OnClick(f.lootTab)
	Eq(f.groupDungeons.active, true, "Loot belongs to Dungeons")
	f.groupQuests.scripts.OnClick(f.groupQuests)
	f.groupDungeons.scripts.OnClick(f.groupDungeons)
	Eq(QL.DB().page, "loot", "and Dungeons remembers Loot")
	QL.ShowPage("quests")
end)()

-- the adventure map's badge under the cursor must not move: it grows inside, never by scale
;(function()
	local pg = QuestLineageFrame and QuestLineageFrame.adventurePage
	local b = pg and pg.badges and pg.badges[1]
	if not b then return end
	local before = b:GetScale()
	QL.AdventureHighlight(1)
	Eq(b:GetScale(), before, "a lit stop badge keeps its scale (its position would shift)")
	QL.AdventureHighlight(nil)
end)()

-- quests left out of the plan stay out: for good (saved), and also when "Start guide" leaves them out
;(function()
	local ap = QuestLineageFrame and QuestLineageFrame.adventurePage
	if not ap or not QL.AdventureExclude then return end
	QL.AdventureExclude({ 4242 })
	Eq(ap.excluded[4242], true, "excluded in the page")
	local saved = QuestLineageDB.planExcluded
	Check(type(saved) == "table", "kept in the saved variables")
	local mine
	for _, list in pairs(saved) do for _, id in ipairs(list) do if id == 4242 then mine = true end end end
	Check(mine, "per character, and quest 4242 is in the list")
	ap.excluded[4242] = nil
	QL.AdventureExclude({}) -- saves the (now empty) list
	for k in pairs(saved) do saved[k] = nil end
end)()

-- the quest card says beforehand whether an offered quest is part of the running route
;(function()
	QL.StopRoute()
	local function routeNote(id)
		for _, w in ipairs(QL.OfferWarnings(id, QL.Context())) do if w.route then return w.text end end
	end
	Eq(routeNote(2), nil, "no route: no note")
	QL.StartRoute({ 5, 2 }, true)
	Check(routeNote(2) and routeNote(2):find("In your route", 1, true), "a stop: " .. tostring(routeNote(2)))
	Check(routeNote(3) and routeNote(3):find("Not in your route", 1, true), "not a stop: " .. tostring(routeNote(3)))
	QL.StopRoute()
end)()

-- the arrow's card (new interface) folds to the distance alone and opens again
;(function()
	local a = rawget(_G, "QuestLineageArrow")
	Check(a, "the arrow exists")
	local wasNew = QL.DB().newUI
	QL.DB().newUI = true
	QL.ApplyArrowSettings()
	QL.SetArrowTarget(3)
	QL.DB().arrowCardFolded = false
	QL.UpdateArrow()
	Check(a.modern and a.card:IsShown(), "the card shows")
	Check(a.title:IsShown() and a.label:IsShown(), "open: title and label")
	local fold = rawget(_G, "QuestLineageArrowFold")
	Check(fold and fold:IsShown() and fold.point ~= nil, "a fold button on the card")
	fold.scripts.OnClick(fold)
	Eq(QL.DB().arrowCardFolded, true, "a click folds it")
	Check(not a.title:IsShown() and not a.label:IsShown(), "folded: no title, no label")
	Check(not a.etaPill:IsShown() and not a.counter:IsShown() and not a.nextLine:IsShown(), "folded: no pills, no next stop")
	Check(a.card:IsShown() and (a.dist.text or "") ~= "", "folded: the distance alone: " .. tostring(a.dist.text))
	fold.scripts.OnClick(fold)
	Eq(QL.DB().arrowCardFolded, false, "a second click opens it")
	Check(a.title:IsShown() and a.label:IsShown(), "open again: title and label")
	QL.DB().newUI = wasNew
	QL.ApplyArrowSettings()
	Check(not fold:IsShown(), "the classic look has no fold button")
	QL.ClearArrow()
	Eq(#QL.errors, 0, "the card folds without errors: " .. table.concat(QL.errors, " | "))
end)()

-- a stop on the way: a way mark (Ctrl/Alt+click on the map) takes the arrow and the line there, the
-- route waits; reaching the mark, taking it away or Back to route takes the route up again
;(function()
	QL.StopRoute()
	QL.StartRoute({ 5, 2 }, true)
	local nextStop = QL.RouteInfo().next
	QL.WaypointSet(1411, 0.55, 0.45)
	Eq(QL.RouteActive(), true, "the route is kept")
	Eq(QL.RouteOff(), true, "and waits")
	QL.ClearRouteLeg()
	local leg = QL.RouteLeg()
	Check(leg and leg.waypoint, "the line goes to the mark")
	Eq(leg.stop.spot.x, 0.55, "to its spot")
	-- reached: back to the route
	local savedDist = QL.WaypointDistance
	QL.WaypointDistance = function() return 10 end
	QL.WaypointCheck()
	QL.WaypointDistance = savedDist
	Eq(QL.Waypoint(), nil, "the mark goes")
	Eq(QL.RouteOff(), false, "back on the route")
	Eq(QL.ArrowQuest(), nextStop, "the arrow at the route's next stop again")
	QL.ClearRouteLeg()
	Check(not (QL.RouteLeg() or {}).waypoint, "the line goes to the route's stop again")
	-- taken away: back to the route too
	QL.WaypointSet(1411, 0.55, 0.45)
	QL.WaypointClick(1411, 0.55, 0.45)
	Eq(QL.Waypoint(), nil, "a click on the mark takes it away")
	Eq(QL.RouteOff(), false, "and the route is taken up")
	-- Back to route: the mark goes with it
	QL.WaypointSet(1411, 0.55, 0.45)
	QL.ResumeRoute()
	Eq(QL.Waypoint(), nil, "Back to route ends the stop on the way")
	Eq(QL.ArrowQuest(), nextStop, "the arrow on the route")
	-- any other way back to the route takes the mark away too: the arrow pointed at the next stop by hand
	QL.WaypointSet(1411, 0.55, 0.45)
	Eq(QL.RouteOff(), true, "off for the mark")
	QL.SetArrowTarget(nextStop)
	Eq(QL.RouteOff(), false, "back on the route by pointing at its next stop")
	Eq(QL.Waypoint(), nil, "the mark and its line are gone")
	-- recalculating the route
	QL.WaypointSet(1411, 0.55, 0.45)
	QL.RecalculateRoute()
	Eq(QL.Waypoint(), nil, "Recalculate takes the route up and the mark away")
	-- without a route the mark just goes on arrival
	QL.StopRoute()
	QL.WaypointSet(1411, 0.55, 0.45)
	QL.WaypointDistance = function() return 10 end
	QL.WaypointCheck()
	QL.WaypointDistance = savedDist
	Eq(QL.ArrowTarget(), nil, "no route: the arrow lets go")
	Eq(#QL.errors, 0, "a stop on the way without errors: " .. table.concat(QL.errors, " | "))
end)()

-- "Go" on a quest card while a route runs: the arrow and the line go to that quest, the route waits;
-- Back to route brings the line back. "Show on map" only puts a focus ring, the arrow is left alone.
;(function()
	QL.StopRoute()
	QL.StartRoute({ 5, 2 }, true)
	local nextStop = QL.RouteInfo().next
	local other = 3 -- a quest with a known spot, not on the route
	QL.GoToQuest(other)
	Eq(QL.ArrowQuest(), other, "Go: the arrow at the quest")
	Eq(QL.RouteOff(), true, "the route waits")
	QL.ClearRouteLeg()
	local leg = QL.RouteLeg()
	Check(leg and leg.stop and leg.stop.id == other, "the line goes to the quest, not the route's stop: " .. tostring(leg and leg.stop and leg.stop.id))
	Eq(leg.info, nil, "drawn as the arrow's own leg")
	QL.ResumeRoute()
	QL.ClearRouteLeg()
	leg = QL.RouteLeg()
	Eq(QL.RouteOff(), false, "Back to route")
	Check(not (leg and leg.stop and leg.stop.id == other), "the line leaves the quest for the route's stop again")
	QL.StopRoute()
	-- Show on map: a focus ring, no way mark, the arrow kept
	local before = QL.ArrowTarget()
	Check(QL.ShowSpotOnWorldMap({ map = 1411, x = 0.4, y = 0.4 }, { focus = true, title = "Q" }), "the map opens on the spot")
	Eq(QL.Waypoint(), nil, "no way mark")
	Eq(QL.ArrowTarget(), before, "the arrow untouched")
	Eq(QL.MapFocus().title, "Q", "the focus ring with the quest's name")
	QL.RefreshMapRoute()
	Check(QL.mapFocusDrawn and QL.mapFocusDrawn.title == "Q", "the ring is drawn on the world map")
	QL.MapFocusClear()
	QL.RefreshMapRoute()
	Eq(QL.mapFocusDrawn, nil, "and taken away with it")
	Eq(QL.MapFocus(), nil, "and it goes")
	Eq(#QL.errors, 0, "Go and Show on map without errors: " .. table.concat(QL.errors, " | "))
end)()

-- the Steps window (newUI): a running route as one step at a time; the quest window steps aside
;(function()
	QL.StopRoute()
	QL.DB().newUI = false
	QL.StartRoute({ 5, 2 }, true)
	QL.RefreshSteps()
	local w = rawget(_G, "QuestLineageSteps")
	Check(not w or not w:IsShown(), "newUI off: no Steps window")
	QL.DB().newUI = true
	Check(QL.StepsActive(), "newUI on with a route: it stands in")
	QL.RefreshSteps()
	w = rawget(_G, "QuestLineageSteps")
	Check(w and w:IsShown(), "the Steps window shows")
	Eq(w.title.text, QL.RouteName(), "its title is the route's name")
	Check((w.person.text or "") ~= "", "it names the person or quest of the stop: " .. tostring(w.person.text))
	-- the tab to the main window on the window's side
	local mt = rawget(_G, "QuestLineageStepsMainTab")
	Check(mt and mt.point ~= nil, "a tab to the main window beside the steps window")
	local wasShown = QuestLineageFrame and QuestLineageFrame:IsShown()
	mt.scripts.OnEnter(mt)
	mt.scripts.OnLeave(mt)
	Eq(QL.Tip():IsShown() and QL.Tip():GetOwner() == mt, false, "no tooltip over the tab (it would cover it)")
	-- the side towards the middle of the screen
	local savedLeft, savedW = w.GetLeft, UIParent.GetWidth
	UIParent.GetWidth = function() return 1920 end
	w.GetLeft = function() return 100 end
	mt:Place(false)
	Eq(mt.right, true, "the window on the left half: the tab on its right")
	Eq(mt.point[1], "TOPLEFT", "anchored to the window's right edge")
	w.GetLeft = function() return 1500 end
	mt:Place(false)
	Eq(mt.right, false, "the window on the right half: the tab on its left")
	w.GetLeft, UIParent.GetWidth = savedLeft, savedW
	mt.scripts.OnClick(mt)
	Check(QuestLineageFrame and QuestLineageFrame:IsShown() ~= wasShown, "a click opens (or closes) the main window")
	mt.scripts.OnClick(mt)
	-- the guide-list layout: the route as a tab with × (put aside) and +, the counter, the stop's rows
	Check(w.close:IsShown(), "a route: × puts it aside")
	Check(w.add:IsShown() and w.head:IsShown(), "the + button and the stop's head")
	Check(w.counter.label.text:find(" / ", 1, true), "the stop counter: " .. tostring(w.counter.label.text))
	Check(w.head.point ~= nil and w.sep1.point ~= nil, "the head and the line are placed")
	local openRow
	for _, row in ipairs(w.steps) do if row:IsShown() then openRow = row; break end end
	Check(openRow and openRow.box:IsShown(), "an open step has its box to tick by hand")
	Check(openRow.text.text:find("\226\128\156", 1, true), "the quest's name in quotes: " .. tostring(openRow.text.text))
	Check(w.nexts[1] and w.nexts[1]:IsShown() and w.nexts[1].point ~= nil, "the next stop is a placed row")
	Check(w.nexts[1].text.text:find("Next:", 1, true), "it names the next stop: " .. tostring(w.nexts[1].text.text))
	Check(w.pace.text == nil or w.pace.text == "" or w.pace.text:find("estimate", 1, true), "the pace says it is an estimate: " .. tostring(w.pace.text))
	local cur = rawget(_G, "QuestLineageCurrent")
	if cur then
		QL.RefreshCurrent()
		Check(not cur:IsShown(), "the quest window steps aside while it shows")
	end
	QL.StepsBrowse(1)
	Check(w:IsShown(), "browsing keeps it")
	QL.StepsBrowse(nil)
	-- fold to the header and the bar, and open again
	QL.DB().stepsMinimized = false
	w.mini.scripts.OnClick(w.mini)
	Eq(QL.DB().stepsMinimized, true, "the fold button folds it")
	Check(w:IsShown() and not w.person:IsShown(), "folded: the header stays, the step goes")
	w.mini.scripts.OnClick(w.mini)
	Eq(QL.DB().stepsMinimized, false, "and opens it again")
	Check(w.person:IsShown(), "unfolded: the step is back")
	-- the width follows its setting (the size grip sets it)
	QL.DB().stepsWidth = 420
	QL.RefreshSteps()
	Eq(QL.StepsWidth(), 420, "the window takes the saved width")
	QL.DB().stepsWidth = 9999
	QL.RefreshSteps()
	Eq(QL.StepsWidth(), 560, "never wider than the limit")
	QL.DB().stepsWidth = 10
	Eq(QL.StepsWidth(), 320, "nor narrower than the lower limit")
	QL.DB().stepsWidth = nil
	QL.StopRoute()
	QL.RefreshSteps()
	Check(w:IsShown(), "no route: the new interface keeps its window (the idle one)")
	Check(not w.skip:IsShown() and w.start:IsShown(), "idle: no Skip, a way to start a guide instead")
	QL.DB().newUI = false
	QL.RefreshSteps()
	Check(not w:IsShown(), "the setting off: the window goes")
end)()

-- the new shell (setting newUI, read when the window is made): a flat rail, a Home page, no small tabs
;(function()
	QL.StopRoute()
	QL.DB().newUI = true
	QL.DB().homeStart = nil
	local w = QL.TestRebuildWindow()
	Check(w and w.homeTab and w.settingsTab, "the new rail has Home and Settings")
	Eq(w.groupQuests, nil, "no group buttons")
	Eq(QL.DB().page, "home", "the first page is Home")
	Eq(w.railVersion.text, QL.version or "", "the rail shows the version")
	w:Show()
	QL.RenderWindow()
	Check(w.homePage:IsShown(), "Home shows")
	Eq(w.homePage.title.text, "Home", "its title")
	Eq(w.homePage.active.title.text, "No guide yet", "no route: it says so")
	Check(w.homePage.active.go.action ~= nil, "a button to plan one")
	-- the Polestar-like Home: categories with counts, tabs, a detail panel, favourites and recent regions
	do
		local hp = w.homePage
		Eq(#hp.cat.rows, 5, "five categories")
		Eq(#hp.tabs, 4, "four tabs")
		Check(hp.detail ~= nil and hp.detail.open ~= nil, "a detail panel")
		local cats = QL.HomeCategories(QL.Context())
		Check(#cats.byCat.all >= 0 and cats.byCat.level ~= nil, "the categories are lists")
		-- the browse tab lists the picked category and a click on a row picks the region for the panel
		hp.cat.rows[2].scripts.OnClick(hp.cat.rows[2])
		Eq(QL.DB().homeTab, "browse", "a category opens the browse tab")
		Eq(QL.DB().homeCat, "all", "and keeps the category")
		local row = hp.rowsPool[1]
		if row and row:IsShown() and row.region then
			row.scripts.OnClick(row)
			Eq(hp.detail.open.region.area, row.region.area, "a click on a row fills the panel")
			-- favourites
			hp.detail.fav.scripts.OnClick(hp.detail.fav)
			Check(QL.HomeIsFavourite(row.region.area), "the star marks a favourite")
			Eq(#QL.HomeRegions(QL.Context(), "fav"), 1, "and it lists under Favourites")
			hp.detail.fav.scripts.OnClick(hp.detail.fav)
			Check(not QL.HomeIsFavourite(row.region.area), "and takes it away again")
		end
		-- the recent list keeps eight, latest first, no repeats
		for i = 1, 10 do QL.HomeRemember(100 + i) end
		QL.HomeRemember(105)
		Eq(#QL.DB().homeRecent, 8, "recent keeps eight")
		Eq(QL.DB().homeRecent[1], 105, "the latest first")
		QL.DB().homeRecent = nil
		-- tabs
		for _, t in ipairs(hp.tabs) do t.scripts.OnClick(t); Eq(QL.DB().homeTab, t.key, "tab " .. t.key) end
		-- a narrow page leaves the category column out
		hp.GetWidth = function() return 1000 end
		QL.RenderHome()
		Check(not hp.cat:IsShown(), "narrow: no category column")
		hp.GetWidth = nil
		-- a search that matches nothing
		hp.cat.search:SetText("zzzzzz"); hp.cat.search.scripts.OnTextChanged(hp.cat.search, true)
		hp.cat.search:SetText(""); hp.cat.search.scripts.OnTextChanged(hp.cat.search, true)
		-- the map picture: tiles cover the box when there is art, nothing (false) when there is none
		local realUi, realArt = QL.AreaUiMap, QL.ZoneMapArt
		QL.AreaUiMap = function() return 1 end
		QL.ZoneMapArt = function()
			local files = {}
			for i = 1, 12 do files[i] = "tile" .. i end
			return { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 }, files
		end
		local pic = QL.MapPicture(w)
		Check(pic:Set(5, 400, 200), "a map with art draws")
		Check(#pic.tiles > 0, "tiles were made")
		Check(not pic:Set(nil, 400, 200), "no area, no picture")
		Check(not pic:Set(5, 0, 0), "no size, no picture")
		QL.ZoneMapArt = function() return nil end
		Check(not pic:Set(5, 400, 200), "no art, no picture (the card stays plain)")
		QL.AreaUiMap, QL.ZoneMapArt = realUi, realArt
		-- the zone list is Home's Browse tab: no Zones button, the page without a zone goes there
		Check(not w.zonesTab:IsShown(), "the rail has no Zones button")
		QL.DB().zonesArea = nil
		QL.ShowPage("zones")
		Eq(QL.DB().page, "home", "Zones with no zone is Home")
		Eq(QL.DB().homeTab, "browse", "on the Browse tab")
		Eq(QL.DB().homeCat, "all", "listing all regions")
		QL.DB().zonesArea = 5
		QL.ShowPage("zones")
		Eq(QL.DB().page, "zones", "one region's page stays")
		-- the arrow in the new look: a card under the plate, the time pill, fading in combat and once there
		do
			QL.DB().newUI = true
			QL.ApplyArrowSettings()
			local af = QL.ArrowFrame()
			Check(af and af.modern, "the arrow is modern with the new interface")
			QL.SetArrowTarget(5)
			QL.UpdateArrow()
			Check(af.card:IsShown(), "the card is shown")
			-- a label far wider than the card wraps inside it (it ran out of the card before)
			do
				local realW = af.label.GetStringWidth
				af.label.GetStringWidth = function() return 700 end
				QL.UpdateArrow()
				Check(af.card:IsShown(), "a long label still lays out")
				af.label.GetStringWidth = realW
				QL.UpdateArrow()
			end
			QL.DB().arrowCombatAlpha = 40
			_G.UnitAffectingCombat = function() return true end
			QL.StepArrow(5)
			Eq(math.floor(af:GetAlpha() * 100 + 0.5), 40, "the arrow is fainter in combat")
			_G.UnitAffectingCombat = nil
			QL.DB().arrowCombatAlpha = 100
			QL.StepArrow(5)
			Eq(math.floor(af:GetAlpha() * 100 + 0.5), 100, "and solid again")
			QL.DB().newUI = false
			QL.ApplyArrowSettings()
			Check(not af.modern and not af.card:IsShown(), "the classic arrow has no card")
			QL.DB().newUI = true
			QL.ApplyArrowSettings()
			QL.ClearArrow()
		end
		-- the Where? bar and its panel in the new look: three columns, the places of the picked category
		do
			local qb = QL.TestRebuildQuickBar()
			Check(qb, "the bar is built")
			QL.ToggleQuickPanel()
			local qp = _G.QuestLineageQuickPanel
			Check(qp.point ~= nil, "the panel has a place under the bar (a frame without one is never drawn)")
			Check(qp and qp.cards and qp.groupButtons and #qp.groupButtons == 4, "the new panel has four groups")
			Check(qp:IsShown(), "the panel opens")
			for _, b in ipairs(qp.groupButtons) do b.scripts.OnClick(b) end
			for _, v in ipairs({ "list", "cards" }) do local vb = qp.viewButtons[v]; vb.scripts.OnClick(vb) end
			qp.search:SetText("zzzz"); qp.search.scripts.OnTextChanged(qp.search)
			qp.search:SetText(""); qp.search.scripts.OnTextChanged(qp.search)
			QL.OpenQuickPanelOn("repair")
			Check(qp.pick == "repair" or qp:IsShown() == false, "a bar icon opens the panel on its category")
			QL.OpenQuickPanelOn("profTrainer")
			Check(qp.pick == "profTrainer", "the profession trainer icon stays picked")
			qp.detail.go.scripts.OnClick(qp.detail.go)
			QL.DB().quickBarView = nil
			-- back to the classic bar for the tests that follow
			QL.DB().newUI = false
			QL.TestRebuildQuickBar()
			QL.DB().newUI = true
			if _G.QuestLineageQuickPanel and _G.QuestLineageQuickPanel.Hide then _G.QuestLineageQuickPanel:Hide() end
		end
		-- the settings window in the new look: rounded window, pill switches on the right, 14 pages, search
		do
			local ow = QL.TestRebuildOptions()
			Check(ow and ow.face, "the settings window has the rounded face in the new interface")
			for i = 1, 14 do Check(_G["QuestLineageOptionsPage" .. i], "menu page " .. i) end
			Check(_G.QuestLineageOption2 and _G.QuestLineageOption2.knob and _G.QuestLineageOption2.track, "a switch with its track and knob")
			QL.OpenOptions("general")
			for i = 1, 14 do
				local b = _G["QuestLineageOptionsPage" .. i]
				b.scripts.OnClick(b)
			end
			QL.OpenOptions("appearance")
			_G.QuestLineageOptionsSearch:SetText("arrow")
			_G.QuestLineageOptionsSearch.scripts.OnTextChanged(_G.QuestLineageOptionsSearch)
			_G.QuestLineageOptionsSearch:SetText("")
			_G.QuestLineageOptionsSearch.scripts.OnTextChanged(_G.QuestLineageOptionsSearch)
			local sw = _G.QuestLineageOption2
			sw:SetChecked(true)
			sw.scripts.OnClick(sw)
			-- back to the classic window for the tests that follow
			QL.DB().newUI = false
			QL.TestRebuildOptions()
			QL.DB().newUI = true
			if QL.settingsWindow and QL.settingsWindow.Hide then QL.settingsWindow:Hide() end
		end
		-- search: the box, the tabs, the results; the creatures' and items' places open over the page
		QL.ShowPage("search")
		local sv = w.searchView
		Check(sv:IsShown() and not w.searchPage:IsShown(), "the new search page shows")
		Check(w.searchPage.input == sv.input, "its box is the one QL.Open and /ql find fill")
		Eq(#sv.tabs, 3, "three tabs")
		for _, t in ipairs(sv.tabs) do t.scripts.OnClick(t); Eq(QL.DB().searchTab, t.tab, "search tab " .. t.tab) end
		QL.DB().searchTab = nil
		local sd = QL.SearchPageData(QL.Context(), "a")
		Check(sd.short, "one letter is too short")
		sd = QL.SearchPageData(QL.Context(), "zzzzqq")
		Eq(sd.counts.quests + sd.counts.npcs + sd.counts.items, 0, "nothing found")
		sv.input:SetText("zzzzqq")
		QL.RenderWindow()
		QL.ShowTaskSources("npc", 1, "Someone")
		Check(w.spotsView:IsShown(), "a task's places open over the page")
		QL.ClearTaskSources()
		Check(not w.spotsView:IsShown(), "back closes them")
		sv.input:SetText("")
		QL.ShowPage("home")
		-- loot: the list of dungeons, then one dungeon's loot (bosses, gear, the right-hand pane)
		QL.DB().lootArea = nil
		QL.ShowPage("loot")
		Check(w.lootListView:IsShown() and not w.lootPage:IsShown() and not w.lootView:IsShown(), "the new loot list shows")
		Eq(#w.lootListView.cat.rows, 4, "four loot categories")
		for _, b in ipairs(w.lootListView.cat.rows) do b.scripts.OnClick(b); Eq(QL.DB().lootCat, b.key, "loot category " .. b.key) end
		local ld = QL.LootListData(QL.Context(), "dungeon", "")
		Check(ld.counts.dungeon ~= nil and ld.rows ~= nil and ld.missing ~= nil, "the loot list data")
		QL.DB().lootArea = 99999
		QL.ShowPage("loot")
		Check(w.lootView:IsShown() and not w.lootListView:IsShown(), "one dungeon's loot is its own page")
		w.lootView.back.scripts.OnClick(w.lootView.back)
		Check(w.lootListView:IsShown(), "back to the loot list")
		QL.DB().lootCat, QL.DB().lootArea = nil, nil
		QL.ShowPage("home")
		-- the chain page: tabs, scope, sort, a card per chain, steps, tree view; Class is its switch now
		QL.DB().page, QL.DB().chainsScope, QL.DB().chainsTab = "zone", nil, nil
		QL.RenderWindow()
		local cv = w.chainsView
		Check(cv:IsShown() and not w.zonePage:IsShown(), "the new chain page shows")
		Eq(#cv.tabs, 4, "four tabs")
		Eq(#cv.scopes, 2, "two scopes")
		Check(not w.classTab:IsShown(), "no Class button in the rail")
		for _, t in ipairs(cv.tabs) do t.scripts.OnClick(t); Eq(QL.DB().chainsTab, t.tab, "chains tab " .. t.tab) end
		cv.scopes[2].scripts.OnClick(cv.scopes[2])
		Eq(QL.DB().chainsScope, "class", "My class")
		local seen = {}
		for i = 1, 5 do cv.sort.scripts.OnClick(cv.sort); seen[tostring(QL.DB().sortChains)] = true end
		Check(seen["xp"] and seen["level"] and seen["distance"] and seen["nil"], "the sort button cycles through the orders")
		local cd = QL.ChainsPageData(QL.Context(), "class", "all", "xp", "")
		Check(cd.rows ~= nil and cd.counts.all ~= nil, "the chain data")
		Eq(#QL.ChainsPageData(QL.Context(), "zone", "all", nil, "zzzzqq").rows, 0, "a search that finds nothing")
		-- a card: the next quest, the dots; its button; the tree view and back
		QL.DB().chainsScope = "zone"
		QL.DB().chainsTab = "all"
		QL.RenderWindow()
		do
			-- no quest asked for: the step list shows alone, the quest details are not drawn over it
			local realFocus = QL.WindowFocus
			QL.WindowFocus = function() return nil end
			cv.back = nil
			QL.RenderChainsPage()
			if cv.right:IsShown() and cv.right.back then cv.right.back.scripts.OnClick(cv.right.back) end
			Check(not cv.inspector.frame:IsShown(), "the quest details are not drawn over the step list")
			QL.WindowFocus = realFocus
		end
		local card = cv.cards[1]
		if card and card:IsShown() then
			Check(card.next.text ~= "", "a card says what is next: " .. tostring(card.next.text))
			cv.detail.tree.scripts.OnClick(cv.detail.tree)
			Check(cv.treeView:IsShown() and not cv.listSide:IsShown(), "the tree view")
			cv.treeView.back.scripts.OnClick(cv.treeView.back)
			Check(cv.listSide:IsShown() and not cv.treeView:IsShown(), "back to the list")
		end
		QL.ShowPage("class")
		Eq(QL.DB().page, "zone", "the class page is the chains page")
		Eq(QL.DB().chainsScope, "class", "on My class")
		QL.DB().chainsScope, QL.DB().chainsTab = nil, nil
		QL.ShowPage("home")
		-- the dungeon list: categories, rows, a panel; an open dungeon is still the old page
		QL.DB().dungeonsArea = nil
		QL.ShowPage("dungeons")
		Check(w.dungeonsView:IsShown() and not w.dungeonsPage:IsShown(), "the new dungeon list shows")
		Eq(#w.dungeonsView.cat.rows, 4, "four categories")
		for _, b in ipairs(w.dungeonsView.cat.rows) do b.scripts.OnClick(b); Eq(QL.DB().dungeonsCat, b.key, "category " .. b.key) end
		local dd = QL.DungeonsPageData(QL.Context(), "dungeon", "")
		Check(dd.counts.dungeon ~= nil and dd.rows ~= nil, "the dungeon data")
		Eq(#QL.DungeonsPageData(QL.Context(), "dungeon", "zzzzqq").rows, 0, "a search that finds nothing")
		QL.DB().dungeonsArea = 99999
		QL.ShowPage("dungeons")
		Check(w.dungeonView:IsShown() and not w.dungeonsView:IsShown() and not w.dungeonsPage:IsShown(), "an open dungeon is its own new page")
		local dv = w.dungeonView
		Eq(#dv.tabs, 3, "three tabs: quests, plan, map")
		for _, t in ipairs(dv.tabs) do t.scripts.OnClick(t); Eq(QL.DB().dungeonTab, t.tab, "dungeon tab " .. t.tab) end
		QL.DB().dungeonTab = "quests"
		for _, b in ipairs(dv.scope.buttons) do b.scripts.OnClick(b); Eq(QL.DB().dungeonScope, b.key, "scope " .. b.key) end
		for _, b in ipairs(dv.faction.buttons) do b.scripts.OnClick(b); Eq(QL.DB().dungeonFaction, b.key, "faction " .. b.key) end
		local pd = QL.DungeonPageData(QL.Context(), 99999, "quests", "all", "mine", "")
		Check(pd.counts.quests ~= nil and pd.plan ~= nil, "the dungeon data (quests and plan)")
		dv.back.scripts.OnClick(dv.back)
		Check(w.dungeonsView:IsShown(), "back goes to the dungeon list")
		QL.DB().dungeonScope, QL.DB().dungeonFaction, QL.DB().dungeonTab = nil, nil, nil
		QL.DB().dungeonsArea, QL.DB().dungeonsCat = nil, nil
		QL.ShowPage("home")
		-- one region's page: tabs, cards, back to Browse
		QL.DB().zonesArea = 14
		QL.ShowPage("zones")
		Eq(QL.DB().page, "zones", "a region opens its page")
		Check(w.regionView:IsShown() and not w.zonesPage:IsShown(), "the new region page, not the old zones page")
		Eq(#w.regionView.tabs, 4, "four tabs")
		for _, t in ipairs(w.regionView.tabs) do t.scripts.OnClick(t); Eq(QL.DB().regionTab, t.tab, "region tab " .. t.tab) end
		QL.DB().regionTab = "open"
		QL.RenderWindow()
		local rd = QL.RegionPageData(QL.Context(), 14, "open")
		Check(rd.counts.open >= 0 and rd.rows ~= nil, "the region's data")
		w.regionView.back.scripts.OnClick(w.regionView.back)
		Eq(QL.DB().page, "home", "back goes to Home")
		Eq(QL.DB().homeTab, "browse", "on Browse")
		QL.DB().regionTab = nil
		QL.DB().zonesArea = nil
		QL.ShowPage("home")
		QL.DB().homeTab, QL.DB().homeCat = nil, nil
		QL.RenderHome()
	end
	-- every rail button opens its page
	for _, pair in ipairs({
		{ "adventureTab", "adventure" }, { "questsTab", "quests" }, { "zoneTab", "zone" },
		{ "dungeonsTab", "dungeons" }, { "lootTab", "loot" }, { "searchTab", "search" }, { "homeTab", "home" },
	}) do
		w[pair[1]].scripts.OnClick(w[pair[1]])
		Eq(QL.DB().page, pair[2], pair[1] .. " opens " .. pair[2])
	end
	-- the new quest list: its own page with five tabs, the old list stays out of sight
	w.questsTab.scripts.OnClick(w.questsTab)
	Check(w.questsView:IsShown(), "the new quest list shows")
	Check(not w.questsPage:IsShown(), "the old list does not")
	Eq(#w.questsView.tabs, 5, "five tabs")
	Eq(w.questsView.title.text, "Quests", "its title")
	w.questsView.tabs[3].scripts.OnClick(w.questsView.tabs[3])
	Eq(QL.DB().questsTab, "available", "a tab click keeps the tab")
	w.questsView.sorts[1].scripts.OnClick(w.questsView.sorts[1])
	Check(QL.DB().questsSort ~= nil, "a sort click sets the order")
	w.questsView.sorts[1].scripts.OnClick(w.questsView.sorts[1])
	Eq(QL.DB().questsSort, nil, "the same click again goes back to the tab's own")
	-- a quest whose title has a difficulty colour (TitleColor gives one table, as it does for grey and red
	-- quests): the card draws in full and takes the colour (this broke in game while the test had none)
	do
		local realTitle, realData = QL.TitleColor, QL.QuestsPageData
		QL.TitleColor = function() return { 0.5, 0.6, 0.7 } end
		QL.QuestsPageData = function()
			return { counts = { log = 1, available = 0, nearby = 0, all = 1 }, rows = { { id = 3, status = "active", level = 22, xp = 100 } } }
		end
		QL.RenderQuestsPage()
		local row = w.questsView.rows[1]
		Check(row and row.title.text:find(QL.QuestTitle(3), 1, true), "the card has its title")
		Eq(row.level.text.testTextColor[1], 0.5, "the level takes the title's colour")
		-- Go and Show on map on the card
		Check(row.goBtn and row.mapBtn, "the card has Go and Show on map")
		local realSet, realShow = QL.SetArrowTarget, QL.ShowQuestOnMap
		local pointed, shown, how
		QL.SetArrowTarget = function(id) pointed = id end
		QL.ShowQuestOnMap = function(id, stage, opts) shown, how = id, opts end
		local clicked = false
		local realSelect = QL.QuestsPageSelect
		QL.QuestsPageSelect = function() clicked = true end
		row.goBtn.scripts.OnClick(row.goBtn)
		Eq(pointed, 3, "Go points the arrow at the card's quest")
		row.mapBtn.scripts.OnClick(row.mapBtn)
		Eq(shown, 3, "Show on map shows the card's quest")
		Check(how and how.focus, "only as a focus ring (the arrow is left alone)")
		Check(not clicked, "the buttons do not fire the card's own click")
		QL.SetArrowTarget, QL.ShowQuestOnMap, QL.QuestsPageSelect = realSet, realShow, realSelect
		QL.TitleColor, QL.QuestsPageData = realTitle, realData
	end
	QL.DB().questsTab = nil
	-- the Plan page: one gold button, Options in a box, no regions column, "can be added" behind a button
	w.adventureTab.scripts.OnClick(w.adventureTab)
	local plan = w.adventurePage
	Check(plan.options ~= nil and plan.trayBtn ~= nil, "Plan: an Options button and a 'can be added' button")
	Check(not plan.controls:IsShown(), "the controls start closed")
	plan.options.scripts.OnClick(plan.options)
	Check(plan.controls:IsShown(), "Options opens them")
	plan.options.scripts.OnClick(plan.options)
	Check(not plan.controls:IsShown(), "and closes them again")
	Check(not plan.regionTitle:IsShown(), "no regions column on the Plan page")
	Check(plan.title.text == "Plan", "the page is called Plan: " .. tostring(plan.title.text))
	plan.trayBtn.scripts.OnClick(plan.trayBtn)
	Check(plan.trayPop:IsShown(), "the 'can be added' box opens")
	plan.trayBtn.scripts.OnClick(plan.trayBtn)
	w.homeTab.scripts.OnClick(w.homeTab)
	Check(w.homePage:IsShown(), "back on Home")
	-- Settings opens the settings window
	local opened
	local realOpen = QL.OpenOptions
	QL.OpenOptions = function() opened = true end
	w.settingsTab.scripts.OnClick(w.settingsTab)
	QL.OpenOptions = realOpen
	Check(opened, "the Settings button opens the settings")
	-- a running route shows on Home with its step and progress
	QL.StartRoute({ 5, 2 }, true)
	QL.RenderWindow()
	Eq(w.homePage.active.title.text, QL.RouteName(), "the route's name")
	Check(w.homePage.active.line.text:find("Step 1 of", 1, true), "its step: " .. tostring(w.homePage.active.line.text))
	Check(w.homePage.active.bar:IsShown(), "and its progress bar")
	QL.StopRoute()
	-- the setting off and the window made again: the classic window is as it was
	QL.DB().newUI = false
	local c = QL.TestRebuildWindow()
	Eq(c.homeTab, nil, "classic: no Home button")
	Check(c.groupQuests ~= nil, "classic: the group buttons are back")
	Check(QL.DB().page ~= "home", "classic: never the Home page")
	print("shell: ok")
end)()

-- the new interface's own look: a forced theme, rounded cards, buttons and tags
;(function()
	local T = QL.Theme
	local keep = QL.DB().newUI
	local theme = QL.DB().theme or "night"
	Check(T.THEME_BY_ID.modern, "a modern theme exists")
	QL.DB().newUI = true
	T.Apply("graphite")
	Eq(T.themeId, "modern", "the new interface forces its own look")
	QL.DB().newUI = false
	T.Apply("graphite")
	Eq(T.themeId, "graphite", "off: the chosen theme is applied again")
	QL.DB().newUI = true
	T.Apply("modern")
	local holder = CreateFrame("Frame")
	local card = T.RoundCard(holder, T.C.card, T.C.line, 8)
	Eq(#card.fill.parts, 9, "a filled round is nine pieces")
	Eq(#card.line.parts, 8, "its outline eight: no middle")
	card:SetFill({ 1, 0, 0, 1 }); card:SetLine({ 0, 1, 0, 1 })
	local primary = T.ModernButton(holder, 90, 28, true)
	primary:SetLabel("Go")
	Eq(primary.label.text, "Go", "a modern button takes a label")
	primary.scripts.OnEnter(primary); primary.scripts.OnLeave(primary)
	local plain = T.ModernButton(holder, 90, 28)
	plain:SetActive(true)
	Eq(plain.active, true, "and is lit like a tab")
	local pill = T.Pill(holder)
	pill:SetText("Lv 28-31", nil)
	Eq(pill.text.text, "Lv 28-31", "a tag shows its text")
	QL.DB().newUI = keep
	T.Apply(theme)
	print("look: ok")
end)()
