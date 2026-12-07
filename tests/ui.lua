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
for _, file in ipairs({ "Core.lua", "Locale.lua", "Data.lua", "Zone.lua", "State.lua", "Chain.lua", "Details.lua", "Nav.lua", "Theme.lua", "Brand.lua", "Tree.lua", "Inspector.lua", "ZoneMap.lua", "Window.lua", "Adventure.lua", "Home.lua", "Quests.lua", "Region.lua", "Dungeons.lua", "Dungeon.lua", "Chains.lua", "Loot.lua", "Search.lua", "Spots.lua", "Arrow.lua", "Route.lua", "Plan.lua", "RouteGeom.lua", "WalkPath.lua", "MapRoute.lua", "Services.lua", "Travel.lua", "FlightTimer.lua", "Blocks.lua", "FlightCard.lua", "QuickBar.lua", "Toast.lua", "Current.lua", "Steps.lua", "QuestDetail.lua", "ZoneProgress.lua", "TurnIns.lua", "Spells.lua", "QuestActions.lua", "Plates.lua", "QuestAreas.lua", "Corpse.lua", "QuestIcons.lua", "Waypoint.lua", "FDRDungeons.lua", "FDRFloors.lua", "FDREncounters.lua", "FDRTaxiNodes.lua", "DungeonLocator.lua", "DungeonMap.lua", "DungeonRoute.lua", "Nearby.lua", "MyQuests.lua", "Trainer.lua", "Gather.lua", "Gear.lua", "Auction.lua", "QuestCard.lua", "MinimapButton.lua", "Hooks.lua", "Items.lua", "Options.lua", "Setup.lua", "WhatsNew.lua", "Tour.lua" }) do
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

-- Opening before the index exists, then the pages ---------------------------------------------------
QL.DB().page = "quests" -- a page saved last session
QL.ToggleWindow()
local f = QuestLineageFrame
Check(f and f.shown, "window shown")
Eq(QL.DB().page, "home", "the window opens on Home")
QL.ToggleWindow(); QL.DB().page = "quests"; QL.ToggleWindow(true)
Eq(QL.DB().page, "quests", "keepPage: a caller that picked the page keeps it")
QL.ToggleWindow(); QL.DB().homeTab = "browse"; QL.ToggleWindow()
Eq(QL.DB().page, "home", "closed and opened again: Home")
Eq(QL.DB().homeTab, "home", "on Home's own Home tab, not the one left last time")
QL.ToggleWindow(); QL.DB().page, QL.DB().homeTab = "home", "recent"; QL.ToggleWindow(true)
Eq(QL.DB().homeTab, "recent", "keepPage leaves the tab alone")
QL.DB().homeTab = "home"
QL.ToggleWindow(); QL.ToggleWindow()
QL.ToggleWindow(); QL.OpenPlan()
Eq(QL.DB().page, "adventure", "Open plan still opens the Plan page")
Check(f.shown, "and shows the window")
QL.ToggleWindow(); QL.ToggleWindow()
-- the author's mark: a badge on the rail, the tag in the brand colour
Check(f.brand and f.brand.icon, "the rail carries the OzgurX badge")
Eq(f.brand.text.text, "by |cff8b7cf6OzgurX|r", "badge text")
Eq(QL.Brand.Tag(), "|cff8b7cf6[OX]|r", "brand tag")
runUpdates()
Check(QL.IndexReady(), "index built by the slicer")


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


-- Detail panel (the Quests page's) ---------------------------------------------------------------
QL.Open(3)
local insp = f.questsView.inspector
Eq(QL.DB().page, "quests", "a quest from elsewhere opens on the Quests page")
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
Eq(insp.hero.title.text, "The Gathering", "the detail panel stays on the quest")
QL.ClearTaskSources()
Eq(QL.TaskSourcesShown(), nil, "Back leaves the places")
Eq(#QL.errors, 0, "task places without errors: " .. table.concat(QL.errors, " | "))
QL.Open(3)
local subs = texts("row", "sub")
Check(subs:find("Durotar  ·  45.2, 63.1", 1, true), "giver place: " .. subs)
local tiles = 0
for _, t in ipairs(insp.pools.tile or {}) do if t.shown then tiles = tiles + 1; Eq(t.itemId, 500, "reward tile") end end
Eq(tiles, 1, "one reward tile")
QL.Open(3)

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
qc.showList.scripts.OnEnter(qc.showList)
Eq(qc.showList.label.shown, false, "its name stays off the icon on hover (only in the tip)")
qc.showList.scripts.OnLeave(qc.showList)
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
-- the new look: reward cards with their names, money in one line, tags, tabs, no "+0.0 level"
Eq(qc.tiles[1].name.text, "Item reward1", "a reward card names the item")
Check(qc.sections.rewards.body.text:find("12s 50c", 1, true), "money without empty parts: " .. qc.sections.rewards.body.text)
Eq(QL.MoneyText(1800), "18s", "no zero copper")
Eq(QL.MoneyText(10005), "1g 5c", "no zero silver")
Eq(QL.MoneyText(0), "0c", "nothing")
Check(not (qc.xp.text or ""):find("+0", 1, true), "no '+0.0 level' for a small quest: " .. tostring(qc.xp.text))
Check(qc.tags[1].shown, "the hero has tags")
Check(qc.heroH and qc.heroH >= 112, "the hero grows with its texts")
Eq(qc.tabs[1].shown, true, "a quest with a story has tabs")
Eq(qc.tabs[1].label.text, "Quest", "Quest tab")
qc.tabs[2].scripts.OnClick(qc.tabs[2])
Eq(qc.tab, "story", "the Story tab")
Eq(qc.sections.story.shown, true, "the story shows")
Eq(qc.sections.objective.shown, false, "alone")
Check(qc.sections.story.body.text:find("The boars grow bold.", 1, true), "the whole story: " .. tostring(qc.sections.story.body.text))
qc.tabs[1].scripts.OnClick(qc.tabs[1])
Eq(qc.sections.objective.shown, true, "back on the quest")
-- the Chain tab: the chain's quests in order, this one ringed; "Chain ›" on the box opens it too
Eq(qc.tabs[3].shown, true, "a chain quest has a Chain tab")
Eq(qc.tabs[3].label.text, "Chain  4/4", "named with its link")
Eq(qc.chainMore.shown, true, "the chain box has its Chain link")
qc.chainMore.scripts.OnClick(qc.chainMore)
Eq(qc.tab, "chain", "the link opens the Chain tab")
Eq(qc.sections.chainList.shown, true, "the chain's list shows")
Eq(qc.sections.objective.shown, false, "alone with the chain box")
Check(qc.chainShown and #qc.chainShown >= 4, "every quest of the chain listed: " .. tostring(qc.chainShown and #qc.chainShown))
local hereRow
for i, e in ipairs(qc.chainShown) do if e.here then hereRow = i end end
Check(hereRow and qc.chainShown[hereRow].id == 6, "this quest marked")
Check(qc.chainRows[hereRow].sub.text:find("This quest", 1, true), "and says so: " .. tostring(qc.chainRows[hereRow].sub.text))
Eq(qc.chainShown[1].status, "done", "the first link done")
local openedTree
local realOpen = QL.Open
QL.Open = function(qid) openedTree = qid end
qc.chainTreeBtn.scripts.OnClick(qc.chainTreeBtn)
Eq(openedTree, 6, "the chain tree button opens the quest in QuestLineage")
QL.Open = realOpen
qc.tabs[1].scripts.OnClick(qc.tabs[1])
Eq(qc.sections.chainList.shown, false, "back on the quest: no chain list")
-- the offered quest's tasks: the counter from the objective text ("Bring 5 boar ribs.")
Eq(QL.CardNeedFromText("Bring 5 boar ribs.", "Boar Ribs"), 5, "the number before the name")
Eq(QL.CardNeedFromText("Talk to Bob.", "Bob"), nil, "none when there is none")
-- Enter accepts (out of combat); other keys go on to the game
do
	local before = #answered
	qc.scripts.OnKeyDown(qc, "W")
	Eq(#answered, before, "a movement key does nothing on the card")
	qc.scripts.OnKeyDown(qc, "ENTER")
	Eq(answered[#answered], "accept", "Enter accepts")
	for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
end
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
-- a quest that is not in the running route: asked first (quest 6 is on offer here)
do
	local realActive, realHas, realStop, realAdd = QL.RouteActive, QL.RouteHasQuest, QL.RouteStop, QL.AddRouteQuest
	local added
	QL.RouteActive = function() return true end
	QL.RouteHasQuest = function() return false end
	QL.RouteStop = function() return nil end
	QL.AddRouteQuest = function(id) added = id; return true end
	local function offer()
		for _, fn in ipairs(QL.events.QUEST_DETAIL) do fn("QUEST_DETAIL") end
		return #answered
	end
	local n0 = offer()
	qc.accept.scripts.OnClick(qc.accept)
	Eq(#answered, n0, "off the route: Accept asks first, the quest is not taken yet")
	local dlg = QL.Theme.confirm
	Check(dlg and dlg:IsShown(), "the question is open")
	Check(qc.shown, "and the card stays open behind it")
	dlg.no.scripts.OnClick(dlg.no)
	Eq(#answered, n0, "Cancel takes nothing")
	-- yes: taken
	qc.accept.scripts.OnClick(qc.accept)
	dlg = QL.Theme.confirm
	dlg.yes.scripts.OnClick(dlg.yes)
	Eq(#answered, n0 + 1, "Yes takes the quest")
	Eq(added, nil, "and does not add it to the route")
	-- the other button: taken and added
	offer()
	qc.accept.scripts.OnClick(qc.accept)
	dlg = QL.Theme.confirm
	dlg.alt.scripts.OnClick(dlg.alt)
	Eq(#answered, n0 + 2, "the other button takes it too")
	Eq(added, 6, "and adds it to the route")
	-- a quest of the route, or the question switched off: no question
	QL.RouteHasQuest = function() return true end
	offer()
	local n1 = #answered
	qc.accept.scripts.OnClick(qc.accept)
	Eq(#answered, n1 + 1, "a quest in the route is taken at once")
	QL.RouteHasQuest = function() return false end
	QL.DB().acceptAskOffRoute = false
	offer()
	n1 = #answered
	qc.accept.scripts.OnClick(qc.accept)
	Eq(#answered, n1 + 1, "with the question off it is taken at once")
	QL.DB().acceptAskOffRoute = nil
	QL.RouteActive, QL.RouteHasQuest, QL.RouteStop, QL.AddRouteQuest = realActive, realHas, realStop, realAdd
end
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
Check(qc.sections.tasks.shown and qc.taskShown and qc.taskShown[1].name == "Wolf slain: 0/6", "tasks from the client's objectives")
Check(qc.taskRows[1].shown and qc.taskRows[1].name.text:find("Wolf slain", 1, true), "as a row")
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
-- one row per objective: its picture, the name, the counter on the right
local bobRow
for i, e in ipairs(qc.taskShown or {}) do if e.name == "Bob" then bobRow = i end end
Check(bobRow, "the quest's objectives: Bob's row")
Eq(qc.taskShown[bobRow].kind, "talk", "questioning Bob is talking to him")
-- a counter from the quest log goes on the right
do
	local realRows = QL.ObjectiveRows
	QL.ObjectiveRows = function() return { { text = "Wolf slain: 2/6", have = 2, need = 6, task = { kind = "npc", id = 100, name = "Wolf" } } } end
	local l = QL.CardTaskList(3, "progress", QL.Context())
	Eq(l[1].need, 6, "the counter's need")
	Eq(l[1].have, 2, "and what is done")
	Eq(l[1].kind, "slay", "slain: to slay")
	QL.ObjectiveRows = realRows
end
Check(qc.taskRows[bobRow].icon.texture:find("obj_talk", 1, true), "and the talk picture")
local ribRow
for i, e in ipairs(qc.taskShown) do if e.task and e.task.id == 501 then ribRow = i end end
Check(ribRow and qc.taskShown[ribRow].kind == "loot", "the ribs are to collect")
-- a click shows where on the map
local shownSources
local realSources = QL.ShowTaskSources
QL.ShowTaskSources = function(kind, tid) shownSources = kind .. ":" .. tid end
qc.taskRows[ribRow].scripts.OnClick(qc.taskRows[ribRow])
Eq(shownSources, "item:501", "a task row shows its places")
QL.ShowTaskSources = realSources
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
Eq(f.questsView.inspector.hero.title.text, "Toplanma", "Turkish title in the detail panel")
Eq(f.zoneTab.label.text, "Zincirler", "Turkish tab label")
Eq(f.questsTab.label.text, "Görevler", "Turkish quests tab")

-- Arrow: a pick on the Quests page points it at the quest -------------------------------------------
QL.Set("lang", "en")
QL.ShowPage("quests")
QL.QuestsPageSelect(5, true)
Eq(QL.ArrowQuest(), 5, "the arrow follows the picked quest")
QL.SetArrowTarget(3); QL.Open(3)
local qinsp = f.questsView.inspector
local dm = QL.DistanceMarkup(3, QL.Context(), 13) or ""
Check(dm:find("191 yd", 1, true), "distance for the detail panel: " .. dm)
Check(dm:find("|T", 1, true), "with the arrow mark")
Eq(#QL.errors, 0, "distances: " .. table.concat(QL.errors, " | "))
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
for _, b in ipairs(f.questsView.inspector.pools.button or {}) do if b.shown then labels[#labels + 1] = b.label.text end end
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
-- a colour of its own while the quest's work is being done
Eq(QuestLineageArrowWork.checked, true, "the work colour is on by default")
Check(not QL.ArrowWorking(), "no work colour on the settings preview")
ColorPickerFrame.info = nil
ColorPickerFrame.GetColorRGB = function() return 0.1, 0.8, 0.3 end
QuestLineageArrowWorkSwatch.scripts.OnClick(QuestLineageArrowWorkSwatch)
ColorPickerFrame.info.swatchFunc()
Eq(QL.DB().arrowWorkColorValue[2], 0.8, "the work colour is saved")
Eq(QL.DB().arrowColorMode, "custom", "and the colour mode is left as it was")
Check(QL.defaults.arrowWorkColorValue[2] ~= 0.8, "the defaults stay untouched")
QuestLineageArrowWorkColor2.scripts.OnClick(QuestLineageArrowWorkColor2)
Eq(QL.DB().arrowWorkColorValue[3], 1, "a ready colour button sets the work colour")
Check(QL.DB().arrowWorkColorValue ~= QuestLineageArrowWorkColor2.color, "as a new table")
QL.DB().arrowWorkColorValue = { 0.1, 0.8, 0.3 }
panel:Hide()
-- a zone above my level: the arrow is red and trembles, over every colour
do
	local realZone, realLevels, realPlayerLevel, realTime = QL.PlayerZone, QL.ZoneLevels, QL.PlayerLevel, GetTime
	local now = 1000
	GetTime = function() return now end
	QL.PlayerLevel = function() return 10 end
	QL.PlayerZone = function() return 4242 end
	local lo = 13
	QL.ZoneLevels = function() return lo, 20, 9 end
	QL.DB().arrowDanger = true
	QL.DB().arrowDangerAbove = 3
	Check(QL.ArrowDanger(), "a zone starting 3 levels above is dangerous")
	local dr, dg = QL.ArrowTint(0)
	Eq(dr, QL.Theme.HUD.danger[1], "the arrow is red there")
	lo = 12; now = now + 2
	Check(not QL.ArrowDanger(), "2 levels above is not")
	lo = nil; now = now + 2
	QL.ZoneLevels = function() return nil end
	Check(not QL.ArrowDanger(), "an unknown zone level gives no warning")
	QL.ZoneLevels = function() return 20, 25, 9 end; now = now + 2
	QL.DB().arrowDanger = false
	Check(not QL.ArrowDanger(), "off by the setting")
	QL.DB().arrowDanger = true
	QL.DB().arrowDangerAbove = 3
	Check(QL.ArrowDanger(), "on again")
	QL.StepArrow(0.016); QL.StepArrow(0.016)
	QL.ZoneLevels = function() return 1, 5, 9 end; now = now + 2
	QL.StepArrow(0.016)
	Check(not QL.ArrowDanger(), "back to a safe zone")
	QL.PlayerZone, QL.ZoneLevels, QL.PlayerLevel, GetTime = realZone, realLevels, realPlayerLevel, realTime
end
do
	local realCtx = QL.Context
	local wctx = QL0.TestContext({ log = { [2] = true, [3] = true, [5] = true } })
	QL.Context = function() return wctx end
	local objectiveId
	for _, id in ipairs({ 2, 3, 5 }) do
		local t = QL.QuestTarget(id, wctx)
		if t and t.kind == "objective" then objectiveId = id; break end
	end
	Check(objectiveId ~= nil, "the fixtures have a quest at its objective stage")
	if objectiveId then
		QL.SetArrowTarget(objectiveId, true)
		Check(QL.ArrowWorking(), "the arrow leads to an objective: working")
		local wr, wg = QL.ArrowTint(math.pi)
		Eq(wg, 0.8, "the arrow takes the work colour, whichever way it faces")
		QL.DB().arrowWorkColor = false
		Check(not QL.ArrowWorking(), "switched off: the normal colour")
		QL.DB().arrowWorkColor = true
		QL.ClearArrow()
	end
	QL.Context = realCtx
end
panel:Show()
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
Eq(QuestLineageOption6:GetParent().shown, true, "its page shows (the quest card setting)")
Eq(QuestLineageOption1:GetParent().shown, false, "the General page is hidden")
Eq(QuestLineageOptionsPage4.active, true, "its menu entry is lit")
Eq(QuestLineageOption6.note.text, "Offers, hand-ins and the NPC's quest list", "every setting says what it does, in one short line")
Eq(QuestLineageOption6.note.qlBrief, true, "one short line (no wrapping)")
-- the long note is the tooltip of the (i) beside the name
do
	local info = QuestLineageOption6.info
	Check(info and info.shown ~= false, "an (i) beside the quest card setting")
	info.scripts.OnEnter(info)
	local tipText = {}
	local tip = QL.Tip()
	for n = 1, tip:NumLines() do tipText[#tipText + 1] = tip.lines[n].text or "" end
	Check(table.concat(tipText, " "):find("own window for quests", 1, true), "its tooltip has the whole note: " .. table.concat(tipText, " | "))
	info.scripts.OnLeave(info)
end
-- a description that wraps to more lines than planned pushes the next setting down (no overlap)
do
	local y8 = QuestLineageOption7.point[5]
	local note = QuestLineageOption6.note
	note.GetStringHeight = function() return 60 end
	QL.RefreshOptions()
	local y8b = QuestLineageOption7.point[5]
	Check(y8b < y8 - 20, "the next setting moved below the long note: " .. tostring(y8) .. " -> " .. tostring(y8b))
	local noteTop = note.point[5]
	Check(noteTop - 60 >= y8b, "the note ends above the next setting")
	note.GetStringHeight = nil
	QL.RefreshOptions()
	Eq(QuestLineageOption7.point[5], y8, "back in place when it fits again")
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
Eq(QuestLineageOption7.enabled, false, "hiding the game's window needs the card")
Eq(QuestLineageOption9.enabled, true, "the old strip is for when the card is off")
QL.Set("questCard", true)
Eq(QuestLineageOption7.enabled, true, "available again")
Eq(QuestLineageOption9.enabled, false, "and the strip setting dims")
-- nameplate options dim while nameplates are off
QL.Set("nameplates", false)
Eq(QuestLineagePlateCount.enabled, false, "plate options dim when off")
QL.Set("nameplates", true)
-- a slider row: a short name, its value apart on the right, a short line under it
do
	local s = QuestLineageOption48 -- planRadius
	QL.RefreshOptions()
	Eq(s.label.text, "Search radius", "a short name")
	Check(s.value and s.value.text:find("yd", 1, true), "the value on the right: " .. tostring(s.value and s.value.text))
	Eq(s.note.text, "Straight line, on your continent", "a short line under it")
	Eq(s.low.text, "", "no end numbers")
	-- the Route page's planning is split in two groups
	local groups = {}
	for _, r in ipairs(QL.OptionRows) do if r.page == "route" then groups[r.group] = true end end
	Check(groups["Which quests"] and groups["Order of the stops"] and not groups["Planning"], "Planning split into two groups")
	-- every plain row has a short line of at most 60 characters, and its Turkish
	for _, r in ipairs(QL.OptionRows) do
		if r.note and not r.grid and not r.build then
			local b = QL.OptionBrief(r)
			Check(b and #b <= 60, "a short line for " .. tostring(r.key) .. ": " .. tostring(b))
			if r.brief then Check(QL.LT(r.brief, "tr") ~= r.brief, "its Turkish: " .. r.brief) end
			if r.slider and r.slider.name then Check(QL.LT(r.slider.name, "tr") ~= r.slider.name, "the slider name in Turkish: " .. r.slider.name) end
		end
	end
end
-- Turkish labels
QL.Set("lang", "tr")
Eq(QuestLineageOptionsPage3.label.text, "Görev penceresi", "menu in Turkish")
Eq(QuestLineageOption6.note.text, "Teklifler, teslimler ve NPC'nin görev listesi", "descriptions in Turkish")
QL.Set("lang", "en")
QuestLineageOptionsPage1.scripts.OnClick(QuestLineageOptionsPage1)
-- leaving the page hides the preview when no quest is set
panel:Hide()
Eq(arrow.shown, false, "preview gone with the page")
-- back to the defaults
QuestLineageArrowMode1.scripts.OnClick(QuestLineageArrowMode1)
Eq(QL.DB().arrowColorMode, "direction", "by direction again")

-- Route: start, follow ----------------------------------------------------------------------------
QL.Set("lang", "en")
QL.ClearArrow()
QL.ShowPage("quests")
QL.StartRoute({ 5, 2 }, true)
Eq(QL.RouteActive(), true, "route running")
local first = QL.RouteInfo().next
local second = first == 5 and 2 or 5
Eq(QL.ArrowQuest(), first, "the arrow at the first stop")
QL.UpdateArrow()
Check(arrow.label.text:find("Route 1/2", 1, true), "the arrow says where in the route: " .. arrow.label.text)
-- a list click while routing points the arrow there: off the route, the route kept
QL.GoToQuest(second)
Eq(QL.ArrowQuest(), second, "Go while routing points the arrow")
Eq(QL.RouteActive(), true, "still routing")
Eq(QL.RouteOff(), true, "off the route")
QL.ResumeRoute()
Eq(QL.ArrowQuest(), first, "back to the route's next stop")
-- the first stop handed in: on to the next
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", first) end
Eq(QL.ArrowQuest(), second, "on to the next stop")
Eq(QL.RouteInfo().index, 2, "stop 2 of 2")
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
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", second) end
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
	for _, r in ipairs(f.questsView.inspector.pools.row) do if r.shown and r.name.text == text then return r end end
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
	local actualStops, travelInfo = QL.MapRouteStops()
	Eq(actualStops[1].spot, other, "map shows the same next travel step as the arrow")
	Check(travelInfo and travelInfo.next == 3, "travel retains route progress")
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
local qpn = QuestLineageQuickPanel
Check(qpn and qpn.shown, "a click opens the panel on that category")
Eq(qpn.pick, qb.buttons[1].key, "its category is picked")
qpn.detail.go.scripts.OnClick(qpn.detail.go)
Eq(qpn.shown, false, "Go to the nearest closes it")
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
Check(QL.QuickPanelMatch("prof:Fishing", "fish"), "search: a profession by name")
Check(QL.QuickPanelMatch("pet", " Pet "), "search: the pet trainer, case and spaces ignored")
Check(not QL.QuickPanelMatch("repair", "fish"), "search: no match")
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

-- one look: no theme to choose
Check(not rawget(_G, "QuestLineageTheme1"), "no theme radios")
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
-- a card kept open with two buttons (the accepted-quest card of a group): stays until it is closed
do
	QL.ClearToasts()
	local clicked = {}
	local kept = QL.Toast("Body", "quest", { head = "T", sticky = true, buttons = {
		{ label = "Share", primary = true, onClick = function() clicked[#clicked + 1] = "share" end },
		{ label = "Details", onClick = function() clicked[#clicked + 1] = "details" end },
	} })
	for _ = 1, 800 do if kept.shown and kept.scripts.OnUpdate then kept.scripts.OnUpdate(kept, 0.05) end end
	Eq(kept.shown, true, "a sticky card is still there after 40 s")
	Eq(kept.hasButtons, true, "it has buttons")
	kept.scripts.OnClick(kept, "LeftButton")
	Eq(kept.shown, true, "a left click on its body does not close it (the buttons act)")
	-- more cards than the stack holds: the sticky one is not the one pushed out
	for i = 1, 5 do QL.Toast("Plain " .. i, "info") end
	Eq(kept.shown, true, "the stack's limit takes plain cards first")
	kept.btns[2].scripts.OnClick(kept.btns[2])
	Eq(clicked[1], "details", "the second button runs its action")
	Eq(kept.shown, false, "and closes the card")
	QL.ClearToasts()
	local again = QL.Toast("Body", "quest", { sticky = true, buttons = { { label = "Share", onClick = function() clicked[#clicked + 1] = "share" end } } })
	again.btns[1].scripts.OnClick(again.btns[1])
	Eq(clicked[2], "share", "the first button runs its action")
	local third = QL.Toast("Body", "quest", { sticky = true, buttons = { { label = "Share" } } })
	third.scripts.OnClick(third, "RightButton")
	Eq(third.shown, false, "a right click closes a card that has buttons")
	local fourth = QL.Toast("Body", "quest", { sticky = true, buttons = { { label = "Share" } } })
	fourth.closeBtn.scripts.OnClick(fourth.closeBtn)
	Eq(fourth.shown, false, "so does its x")
	-- a plain card is as it was: it has no buttons and fades by itself
	local plainCard = QL.Toast("Plain", "info")
	Eq(plainCard.hasButtons, false, "a plain card has no buttons")
	for _ = 1, 400 do if plainCard.shown and plainCard.scripts.OnUpdate then plainCard.scripts.OnUpdate(plainCard, 0.05) end end
	Eq(plainCard.shown, false, "and still fades")
	QL.ClearToasts()
end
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
QL.QuestsPageSelect(2, true)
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
-- (the old current quest window was removed in 0.2.7; what it shared is tested here)
Eq(QL.CurrentQuest(), 3, "the arrow's quest is current")
local rows = QL.ObjectiveRows(3, QL.Context())
Eq(rows[1].task.id, 100, "Bob's row matched to the creature task")
Eq(rows[2].task.id, 501, "the ribs row matched to the item task")
Eq(rows[2].have, 2, "ribs 2 of 5")
Check(rows[2].text:find("Boar Ribs", 1, true), "objective text")
-- progress: the ribs counter goes up
ribs = 3
QL.ResetContext()
Eq(QL.ObjectiveRows(3, QL.Context())[2].have, 3, "counter updated")
-- completion: Bob 0/1 and ribs 3/5 = 3 of 6 units, none of the two objectives done
local p1 = QL.QuestCompletion(3, QL.Context())
Eq(p1.done .. "/" .. p1.total .. " " .. p1.percent, "0/2 50", "count and share")
ribs = 5
QL.ResetContext()
Eq(QL.QuestCompletion(3, QL.Context()).percent, 83, "the ribs done: 5 of 6")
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
-- a counter that moves without a new context (a kill inside the quiet moment after a scan): the next
-- STATE_CHANGED reads it again (the rows used to be kept for the context: the counter stayed at 3/5)
do
	local ctxBefore = QL.Context()
	local realBoard = GetQuestLogLeaderBoard
	GetQuestLogLeaderBoard = function(i, index)
		if i == 2 then return "Boar Ribs: 4/5", "item", false end
		return realBoard(i, index)
	end
	ribs = 4
	QL.FireStateChanged()
	Eq(QL.Context(), ctxBefore, "the same context")
	Eq(QL.ObjectiveRows(3, ctxBefore)[2].have, 4, "but the counter read again: 4/5")
	-- the client's progress events fire it too
	ribs = 3
	GetQuestLogLeaderBoard = realBoard
	for _, fn in ipairs(QL.events["UNIT_QUEST_LOG_CHANGED"] or {}) do fn("UNIT_QUEST_LOG_CHANGED", "player") end
	Eq(QL.ObjectiveRows(3, QL.Context())[2].have, 3, "UNIT_QUEST_LOG_CHANGED reads the counters again")
	QL.Command("steps text") -- the text report runs (no window built here: says so)
end
-- C_QuestLog gives the lines without counts (numRequired 0): the quest log's "3/5" fills them in
do
	local realObj = C_QuestLog.GetQuestObjectives
	C_QuestLog.GetQuestObjectives = function(id)
		if id ~= 3 then return {} end
		return { { text = "Bob questioned", numFulfilled = 0, numRequired = 0 }, { text = "Boar Ribs", numFulfilled = 0, numRequired = 0 },
			{ text = "Scorpid slain", numFulfilled = 0, numRequired = 0, finished = true } }
	end
	QL.ResetContext()
	local r = QL.ObjectiveRows(3, QL.Context())
	Eq(r[2].have, 3, "the count from the quest log")
	Eq(r[2].need, 5, "of 5")
	C_QuestLog.GetQuestObjectives = realObj
	QL.ResetContext()
end
-- pure: the two sources line by line
do
	local m = QL.MergeObjectives({ { text = "Wolf slain", have = 0, need = 0 } }, { { text = "Wolf slain: 2/6", have = 2, need = 6 } })
	Eq(m[1].need, 6, "the other source's count")
	Eq(m[1].text, "Wolf slain", "the first source's words")
	m = QL.MergeObjectives({ { text = "Wolf slain: 1/6", have = 0, need = 0 } }, nil)
	Eq(m[1].have, 1, "else the count in its own words")
	Eq(QL.MergeObjectives({}, nil), nil, "nothing from either: nil")
end
QL.ObjectiveDebug(3)
C_QuestLog.GetLogIndexForQuestID, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = nil, nil, nil
QL.ResetContext()
-- the "do now" steps behind Postpone: also here, next
do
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
	-- far apart: not together, it becomes next (nearest by straight line)
	QL.QuestTarget = function(id) return { points = { { map = 1411, x = id == 3 and 0.1 or 0.3, y = 0.1 } } } end
	QL.ResetContext()
	steps = QL.GuideSteps(3, QL.Context())
	Eq(#steps.together, 0, "2000 yd apart: not together")
	Eq(steps.after and steps.after.id, 2, "it comes next")
	Eq(steps.after.reason, "near", "picked as the nearest")
	Eq(QL.PostponeCurrent(3), true, "postpone")
	Eq(QL.ArrowQuest(), 2, "postponing turns the arrow to the next quest")
	QL.SetArrowTarget(3)
	local savedPage = QL.DB().page
	QL.OpenPlan()
	Eq(QL.DB().page, "adventure", "plan opens the adventure page")
	Eq(QuestLineageFrame and QuestLineageFrame.shown, true, "in the main window")
	QuestLineageFrame:Hide()
	local ap = QuestLineageFrame.adventurePage -- later tests build their own plan and regions
	ap.plan, ap.regionStamp, ap.regionSuggestions = nil, nil, nil
	QL.DB().page = savedPage
	for k, v in pairs(saved) do QL[k] = v end
	QL.ResetContext()
end
-- the log in order: ready ones first, then by level
Eq(QL.LogQuests(QL.Context(), 3)[1], 2, "the other quest in the log")
-- abandoning a quest: the quest log's own calls, the selection put back
local dropped = {}
function GetQuestLogIndexByID(qid) return qid == 3 and 1 or (qid == 2 and 2) or nil end
function GetQuestLogSelection() return 2 end
function SelectQuestLogEntry(i) dropped[#dropped + 1] = "select " .. i end
function SetAbandonQuest() dropped[#dropped + 1] = "mark" end
function AbandonQuest() dropped[#dropped + 1] = "abandon" end
Eq(QL.AbandonQuest(3), true, "abandoned")
Eq(table.concat(dropped, ","), "select 1,mark,abandon,select 2", "selects the line, marks it, abandons it, puts the selection back")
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
QL.SetArrowTarget(3)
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
QL.ObjectiveDebug()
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
-- the new look: a capsule above the name, a progress bar under the health bar
do
	local bobPlate = plates.nameplate2
	local uf = mock("Frame")
	uf.healthBar = mock("StatusBar")
	uf.healthBar:SetWidth(120)
	uf.name = mock("FontString")
	uf.name:SetText("Bob")
	bobPlate.UnitFrame = uf
	for _, fn in ipairs(QL.events.NAME_PLATE_UNIT_ADDED) do fn("NAME_PLATE_UNIT_ADDED", "nameplate2") end
	local bob = badgeOf("nameplate2")
	Eq(bob.side, "top", "above the name by default")
	Eq(bob.anchorKind, "name", "on the name")
	Eq(bob.point[1], "BOTTOM", "centred over it")
	Eq(bob.point[2], uf.name, "the name's top")
	Check(bob:GetFrameLevel() > uf:GetFrameLevel(), "over the game's plate")
	Eq(bob.bar.shown, false, "a one-off objective (0/1): no progress bar")
	uf.name:Hide()
	QL.UpdatePlate("nameplate2")
	Eq(bob.anchorKind, "bar", "no name shown: above the health bar")
	uf.healthBar:Hide()
	QL.UpdatePlate("nameplate2")
	Eq(bob.anchorKind, "plate", "neither: a little above the plate's middle")
	uf.name:Show(); uf.healthBar:Show()
	-- a counted objective (Bob's row made 1/4 for the test): the bar, a quarter full
	local brow = QL.PlateIndex()[100][1][2]
	local oldHave, oldNeed = brow.have, brow.need
	brow.have, brow.need = 1, 4
	QL.UpdatePlate("nameplate2")
	Eq(bob.bar.shown, true, "a counted objective: the progress bar")
	Eq(bob.bar.share, 0.25, "a quarter")
	Eq(bob.text.text, "1/4", "and the counter")
	QL.Set("plateBar", false)
	Eq(bob.bar.shown, false, "the setting hides the bar")
	QL.Set("plateBar", true)
	brow.have, brow.need = oldHave, oldNeed
	QL.UpdatePlate("nameplate2")
	Check(QL.plateWatcher, "shown badges are placed again while the plate changes")
	-- settings
	QuestLineagePlateSide3.scripts.OnClick(QuestLineagePlateSide3)
	Eq(QL.DB().plateSide, "right", "right from the settings")
	Eq(bob.anchorKind, "right", "beside the health bar")
	QuestLineagePlateSide2.scripts.OnClick(QuestLineagePlateSide2)
	Eq(bob.anchorKind, "left", "left of it")
	QuestLineagePlateSide1.scripts.OnClick(QuestLineagePlateSide1)
	Eq(bob.anchorKind, "name", "back above the name")
	QuestLineagePlateScale.scripts.OnValueChanged(QuestLineagePlateScale, 1.5)
	Eq(bob.scale, 1.5, "badge size")
	QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, -12.4)
	Eq(QL.DB().plateOffsetX, -12, "shift in whole pixels")
	Eq(bob.dx, -12, "the badge moved left")
	Eq(bob.point[4], -12, "anchored 12 px further left")
	QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, 99)
	Eq(QL.DB().plateOffsetX, 40, "capped at +40")
	QuestLineagePlateOffset.scripts.OnValueChanged(QuestLineagePlateOffset, 0)
	local y0 = bob.point and bob.point[5]
	QuestLineagePlateOffsetY.scripts.OnValueChanged(QuestLineagePlateOffsetY, 9.4)
	Eq(QL.DB().plateOffsetY, 9, "badge height in whole pixels")
	Eq(bob.dy, 9, "the whole badge moved up")
	Eq(bob.point[5], (y0 or 0) + 9, "anchored 9 px higher")
	QuestLineagePlateOffsetY.scripts.OnValueChanged(QuestLineagePlateOffsetY, -99)
	Eq(QL.DB().plateOffsetY, -30, "capped at -30")
	QuestLineagePlateOffsetY.scripts.OnValueChanged(QuestLineagePlateOffsetY, 0)
	QuestLineagePlateIconY.scripts.OnValueChanged(QuestLineagePlateIconY, -3.4)
	Eq(QL.DB().plateIconY, -3, "picture height in whole pixels")
	Eq(bob.icon.point and bob.icon.point[3], -3, "the picture sits 3 px lower")
	QuestLineagePlateIconY.scripts.OnValueChanged(QuestLineagePlateIconY, 99)
	Eq(QL.DB().plateIconY, 8, "capped at +8")
	QuestLineagePlateIconY.scripts.OnValueChanged(QuestLineagePlateIconY, -2)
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
	QuestLineagePlateColor1.scripts.OnClick(QuestLineagePlateColor1)
	-- an old save on the old defaults moves to the new place once
	local db = QL.DB()
	db.plateLayoutV2, db.plateSide, db.plateOffsetX = nil, "left", -5
	QL.MigratePlateLayout(db)
	Eq(db.plateSide, "top", "an old save moves above the name")
	Eq(db.plateOffsetX, 0, "without the old nudge")
	db.plateSide = "left"
	QL.MigratePlateLayout(db)
	Eq(db.plateSide, "left", "a later choice stays")
	db.plateSide = "top"
	QL.RefreshPlates()
end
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
-- the maps show the tombstone and the way; the quest route's line steps aside (it went to the
-- route's next stop while the arrow went to the corpse)
Check(QL.corpseOnMinimap and QL.corpseOnMinimap.x > 0, "the tombstone on the minimap, east of you")
do
	local realActive, realInfo = QL.RouteActive, QL.RouteInfo
	QL.RouteActive = function() return true end
	QL.RouteInfo = function() return { index = 1, total = 2, next = 5, order = { 5, 2 }, spots = { { map = 1411, x = 0.3, y = 0.3 } } } end
	Eq(#QL.MapRouteStops(), 0, "while the arrow leads to the corpse the route draws no line")
	QL.ClearRouteLeg(true)
	Eq(QL.RouteLeg(), nil, "and no leg")
	QL.RouteActive, QL.RouteInfo = realActive, realInfo
end
-- another map's answer for the same corpse does not move it (it flipped between two maps' answers)
do
	local realDI = C_DeathInfo
	local calls = 0
	C_DeathInfo = { GetCorpseMapPosition = function(map) calls = calls + 1; return CreateVector2D(0.6, 0.4) end }
	local m1, x1 = QL.CorpsePosition()
	Eq(x1, 0.6, "held")
	QL.CorpseWay()
	C_DeathInfo = realDI
end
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
	local sdata = QL.SearchPageData(QL.Context(), "boar")
	Eq(sdata.counts.npcs, 2, "the Search page counts the creatures")
	Eq(found[2].zones[1].area, 215, "zones per creature")
	QL.Command("find boar")
	Eq(QL.TaskSourcesShown().id, "boar", "/ql find opens the map for the name")
	Eq(QL.TaskSourcesShown().kind, "name", "every match")
	QL.ClearTaskSources()
	QL.Command("find zzzz")
	Eq(QL.TaskSourcesShown(), nil, "nothing found: no map")
	-- the setting: off drops the name list and the search; on builds it again at the next search
	QL.Set("creatureSearch", false)
	Eq(QL.index.npcNames, nil, "off frees the name list")
	Eq(#QL.SearchNpcs("boar"), 0, "off: no creatures")
	QL.Command("find boar")
	Eq(QL.TaskSourcesShown(), nil, "off: /ql find shows nothing")
	Eq(QL.SearchPageData(QL.Context(), "boar").counts.npcs, 0, "off: the Search page lists no creatures")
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
	f.questsView.inspector.shownId = nil
	QL.ShowPage("quests")
	QL.Open(3)
	local found = false
	for _, h in ipairs(f.questsView.inspector.pools.heading or {}) do if h.shown and h.text.text == "Getting there" then found = true end end
	Check(found, "the detail panel has a Getting there section")
	local journey = f.questsView.inspector.pools.journey and f.questsView.inspector.pools.journey[1]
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
	-- the arrow leads to the zeppelin tower first
	QL.SetArrowTarget(3, true)
	QL.UpdateArrow()
	Check(QuestLineageArrow.label.text:find("Way", 1, true), "the arrow says it leads along the way")
	Check(QuestLineageArrow.label.text:find("zeppelin tower outside Orgrimmar", 1, true), "to the zeppelin tower")
	-- the map's line goes to the next step only (the zeppelin tower), not straight to the quest
	local wstops = QL.MapRouteStops()
	Eq(#wstops, 1, "map route: the next step only")
	Eq(wstops[1].title, "Go to the zeppelin tower outside Orgrimmar", "the zeppelin tower")
	Eq(wstops[1].spot.map, 1411, "on Durotar")
	Eq(wstops[1].id, nil, "a place, not the quest")
	-- the setting turns it all off
	QL.Set("travelHints", false)
	Eq(QL.TripFor(3), nil, "off: no plan")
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
	-- a click targets the nearest Bob and marks him with a star, all inside the button's secure macro
	-- (SetRaidTarget from the addon's own code was blocked by the game: protected on Forever)
	local mtext = QuestLineageTargetButton1:GetAttribute("macrotext")
	Check(mtext:find("/targetexact Bob", 1, true), "a click targets Bob: " .. tostring(mtext))
	Check(mtext:find("/tm [exists,nodead] 1", 1, true), "and puts the star over him in the macro")
	Check(mtext:find("/cleartarget", 1, true) and mtext:find("/tm [exists,nodead] 0", 1, true), "never on an old target, never taking a star off")
	-- after the click only reads happen: which creature got the star, for the big one over its head
	do
		local set = 0
		local savedSet, savedG, savedI, savedN = SetRaidTarget, UnitGUID, GetRaidTargetIndex, UnitName
		SetRaidTarget = function() set = set + 1 end
		local realName = UnitName
		UnitName = function(u) if u == "target" then return "Bob" end return realName(u) end
		UnitGUID = function(u) if u == "target" then return "Creature-0-0-0-0-100-1" end end
		local wears = 1
		GetRaidTargetIndex = function() return wears end
		QuestLineageTargetButton1.scripts.PostClick(QuestLineageTargetButton1, "LeftButton")
		Eq(set, 0, "the addon never marks by itself (protected)")
		Check(QL.bigMark and QL.bigMark.shown, "the big star over Bob's head")
		Eq(QL.bigMark and QL.bigMark.unit, "target", "on Bob's nameplate")
		wears = nil
		QL.UpdateBigMark()
		Eq(QL.bigMark.shown, false, "the star taken off: the big one goes")
		SetRaidTarget, UnitGUID, GetRaidTargetIndex, UnitName = savedSet, savedG, savedI, savedN
	end
	Eq(QL.TargetMacro("Bob", false), "/targetexact Bob", "the setting off: only the target")
	QL.Set("questActionsMark", false)
	Eq(QuestLineageTargetButton1:GetAttribute("macrotext"), "/targetexact Bob", "turning it off rewrites the macro")
	QL.Set("questActionsMark", true)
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

-- A suggested region opens on its own page with its quests first.
do
	QL.OpenRecommendedZone({ area = 14, quests = { 3, 2 } })
	Eq(QL.DB().page, "zones", "the region page")
	Eq(QL.DB().zonesArea, 14, "of that region")
	local zs = QL.WindowZonesPage()
	Eq(zs.recommendedArea, 14, "its suggestion kept for the page")
	Eq(zs.recommendedQuests[1], 3, "the suggested quests first")
	Eq(#QL.errors, 0, "a suggested region without errors: " .. table.concat(QL.errors, " | "))
end

-- Route editing: move a stop up, make one next, leave and come back, remove stops.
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
	local prior = QL.RouteInfo().order
	local choose = prior[2]
	QL.MoveRouteQuest(choose, -1)
	Eq(QL.RouteInfo().next, choose, 'moving a quest up makes it the next stop')
	Eq(QL.ArrowQuest(), choose, 'arrow follows the chosen quest without stopping the route')
	local key = tostring(UnitName and UnitName('player') or '?') .. '-' .. tostring(GetRealmName and GetRealmName() or '?')
	Eq(QL.DB().routes[key].manualOrder[1], choose, 'manual order is saved')
	local other = QL.RouteInfo().order[3]
	QL.MoveRouteQuest(other, 0, true)
	Eq(QL.RouteInfo().next, other, 'made the next stop directly')
	Eq(QL.ArrowQuest(), other, 'and the arrow follows')
	-- off the route (the arrow pointed elsewhere by hand): pointing at a route quest comes back
	QL.SetArrowTarget(999)
	Check(QL.RouteOff and QL.RouteOff(), 'pointing elsewhere puts the route off')
	QL.SetArrowTarget(other)
	Eq(QL.ArrowQuest(), other, 'off route: the arrow at the route quest')
	Check(not QL.RouteOff(), 'and the route is followed again')
	QL.RemoveRouteQuest(999) -- a no-op must not reset the manual order
	Eq(QL.RouteInfo().next, other, 'manual order stays after a no-op')
	ctx.complete[choose] = true
	QL.Fire('STATE_CHANGED')
	Eq(QL.RouteInfo().next, other, 'manual order survives quest progress replanning')
	ctx.complete[choose] = nil
	QL.Fire('STATE_CHANGED')
	local first = QL.RouteInfo().next
	QL.RemoveRouteQuest(first)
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
	-- a control answers at once and the plan is made again
	do
		local renders = QL.windowRenders or 0
		ap.grey.scripts.OnClick(ap.grey)
		Eq(QL.DB().planGrey, true, "grey quests on")
		Eq(ap.grey.active, true, "the chip lit at once")
		Check((QL.windowRenders or 0) > renders, "the page drawn again without the half-second wait")
		ap.grey.scripts.OnClick(ap.grey)
	end
	-- where the plan leaves you: the level bar card in the header
	do
		local fc = ap.forecast
		Check(fc ~= nil, "a forecast card on the Plan page")
		if fc.shown then
			Check(fc.kicker.text == "AFTER THIS PLAN", "headed AFTER THIS PLAN: " .. tostring(fc.kicker.text))
			Check(fc.xp.text:find("XP", 1, true), "with the XP: " .. tostring(fc.xp.text))
			Check(fc.bar.gain ~= nil, "and the level bar filled")
		end
		-- never over My routes: anchored to its left side
		local pt = fc.point
		Check(pt and pt[2] == ap.routes and pt[1] == "TOPRIGHT" and pt[3] == "TOPLEFT", "the card sits left of My routes")
		-- never over the tags: its left edge stays right of them, or it gives way
		for _, case in ipairs({ { 1100, 500 }, { 1300, 420 }, { 900, 520 }, { 760, 600 } }) do
			local heroW, tagsRight = case[1], case[2]
			local w = QL.AdventureForecastBox(heroW, tagsRight)
			if w then
				local right = heroW - 24 - 140 - 12
				Check(right - w >= tagsRight + 16, ("hero %d, tags to %d: the card (%d wide) clears them"):format(heroW, tagsRight, w))
				Check(right <= heroW - 24 - 140 - 12, "and ends before My routes")
			end
		end
		Eq(QL.AdventureForecastBox(760, 600), nil, "no room: no card (the tags keep the XP)")
		QL.Set("routeForecast", false)
		QL.RenderWindow(false)
		Eq(ap.forecast.shown, false, "the setting off: no card")
		QL.Set("routeForecast", true)
		QL.RenderWindow(false)
	end
	-- the stops
	Check(ap.rows[1].title.text:find('Do:', 1, true) and ap.rows[1].title.text:find('The Gathering', 1, true), 'stop 1 names the step: ' .. ap.rows[1].title.text)
	Check(ap.rows[3].title.text:find('Turn in:', 1, true), 'stop 3 is the shared turn-in: ' .. ap.rows[3].title.text)
	Check(ap.rows[1].sub.text:find('~100 yd', 1, true), 'straight-line distance shown as an estimate: ' .. ap.rows[1].sub.text)
	Check(ap.rows[1].sub.text:find('Bob', 1, true), 'who to see, on the line under the title: ' .. ap.rows[1].sub.text)
	Check(ap.rows[3].sub.text:find('Ann', 1, true) and not ap.rows[3].sub.text:find('Turn in:', 1, true), 'the person, not the verb: ' .. ap.rows[3].sub.text)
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
	QL.ShowPage('home')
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
	-- the plan that started the route stays while it runs; a stop done fades in place (PoleFoto/onizleme-plan-soluk.png)
	do
		local ap = f.adventurePage
		local planNow = ap.plan
		Check(planNow ~= nil and ap.runPlan == planNow, "the plan that started the route is kept")
		local realStage = QL.QuestStage
		-- quest 2 is done (handed in), quest 3 still to do
		QL.QuestStage = function(id) if id == 2 then return nil end return realStage(id, ctx) end
		f:Show(); QL.ShowPage('adventure')
		Check(ap.plan == planNow, "the plan is not made again while the route runs")
		Check(ap.running == true, "the page knows a route runs")
		Check(ap.rows[1].stopDone == true and ap.rows[1].number.text == "1", "stop 1 stays, numbered 1, marked done")
		Check(ap.rows[1].tick:IsShown(), "with a tick")
		Eq(ap.rows[1].alpha, 0.45, "and faded")
		Check(ap.rows[2].stopDone ~= true and ap.rows[2].alpha ~= 0.45, "stop 2 is not faded")
		Eq(ap.nextStop, 2, "the next stop is the first one left")
		ap.rows[1].controls(true)
		Check(not ap.rows[1].up:IsShown() and not ap.rows[1].remove:IsShown(), "no edit buttons while the route runs")
		ap.rows[2].controls(false)
		Check(ap.rows[2].next:IsShown(), "NEXT on stop 2")
		Check(not ap.rows[1].next:IsShown(), "not on the done stop")
		Eq(ap.start.label.text, "Guide running", "the start button says so")
		Eq(ap.start.enabled, false, "and is off")
		Check(QL.AdventureStopDone({ steps = { { id = 2, stage = "objective" }, { id = 2, stage = "turnin" } } }, ctx), "a quest that is finished: its stop is done")
		-- Refresh: a new plan again
		ap.generate.scripts.OnClick(ap.generate)
		Check(ap.runPlan == nil, "Refresh lets the plan go")
		QL.QuestStage = realStage
	end
	QL.StopRoute()
	f.adventurePage.plan = nil
	f:Show(); QL.ShowPage('adventure')
	Eq(f.adventurePage.running, false, "no route: the preview page")
	-- a plan made on a region's page: shown here, kept, headed by the region's name
	do
		local ap = f.adventurePage
		local mine = { stops = { { steps = { { id = 2, stage = 'objective' } }, dist = 10 } }, unplaced = {}, quests = { 2 }, info = { [2] = { logged = true } }, total = 10 }
		Check(QL.AdventureShowPlan(mine, "Elwynn Forest"), "the Plan page takes a plan from elsewhere")
		Eq(QL.DB().page, "adventure", "and opens")
		Check(ap.plan == mine and ap.edited == true, "that plan is the one shown, not made again by itself")
		local tagText = type(ap.tags[1].text) == "table" and ap.tags[1].text.text or ap.tags[1].text
		Check(tostring(tagText):find("Elwynn Forest", 1, true), "headed by the region: " .. tostring(tagText))
		ap.generate.scripts.OnClick(ap.generate)
		Check(ap.plan ~= mine, "Refresh makes the usual plan again")
		Eq(ap.customLabel, nil, "and the region's name goes")
	end
	QL.BuildGuidePlan, QL.Context = oldBuild, oldCtx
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
	Check((QL.gatherMinimapShown or 0) > 0, "a miner: copper spots on the minimap")
	if WorldMapFrame and WorldMapFrame.Show then
		WorldMapFrame:Show()
		pcall(QL.RefreshGatherMap)
		Check((QL.gatherWorld.shown or 0) > 0, "a miner: copper spots on the world map")
	end
	-- by profession: no Mining = no ore (unless "even without the profession")
	QL.ProfessionRanks = function() return { Herbalism = 40 } end
	QL.GatherForget(); QL.DrawGatherMinimap()
	Eq(QL.gatherMinimapShown, 0, "no Mining: no ore marks")
	QL.DB().gatherWithout = true
	QL.GatherForget(); QL.DrawGatherMinimap()
	Check(QL.gatherMinimapShown > 0, "even without the profession: the ore shows")
	QL.DB().gatherWithout = false
	-- the Mining switch off hides ore for a miner
	QL.ProfessionRanks = function() return { Mining = 70 } end
	QL.DB().gatherMining = false
	QL.GatherForget(); QL.DrawGatherMinimap()
	Eq(QL.gatherMinimapShown, 0, "Mining switched off: no ore marks")
	QL.DB().gatherMining = true
	-- skill far above copper (grey) and grey switched off: hidden
	QL.ProfessionRanks = function() return { Mining = 300 } end
	QL.DB().gatherGrey = false
	QL.GatherForget(); QL.DrawGatherMinimap()
	Eq(QL.gatherMinimapShown, 0, "grey copper hidden when grey ones are off")
	QL.DB().gatherGrey = true
	QL.ProfessionRanks = function() return { Mining = 70 } end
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
	-- /ql gear stats: the client's stat keys for an item (and every worn one), with our weights' match
	do
		local said = {}
		local realChat = QL.Chat
		QL.Chat = function(s) said[#said + 1] = s end
		local realStats, realLink = rawget(_G, "GetItemStats"), rawget(_G, "GetInventoryItemLink")
		GetItemStats = function() return { ITEM_MOD_STRENGTH_SHORT = 3, ITEM_MOD_CRIT_RATING_SHORT = 1 } end
		GetInventoryItemLink = function(_, slot) if slot == 16 then return "|cff1eff00|Hitem:900::::|h[Old Sword]|h|r" end end
		QL.Command("gear stats |cff1eff00|Hitem:900::::|h[Old Sword]|h|r")
		local all = table.concat(said, " / ")
		Check(all:find("ITEM_MOD_STRENGTH_SHORT = 3", 1, true), "the key and its value: " .. all)
		Check(all:find("weight 1", 1, true), "with our weight for it (a warrior's strength)")
		Check(all:find("ITEM_MOD_CRIT_RATING_SHORT = 1", 1, true) and all:find("no weight", 1, true), "and a key we do not weigh yet")
		said = {}
		QL.Command("gear stats")
		Check(table.concat(said, " / "):find("Old Sword", 1, true), "without a link: every worn item")
		GetItemStats, GetInventoryItemLink = realStats, realLink
		QL.Chat = realChat
	end
	-- a changed item is never left on the slots: the worn signature is checked while the window shows,
	-- even when the game's equipment event is missed
	do
		Eq(QL.EquippedGear()[16].item, 900, "the old sword worn")
		local realGetInfo = GetItemInfo
		GetItemInfo = function(id)
			if id == 901 then return "New Axe", "link", 2, 20, 15, "Weapon", "Axe", 1, "INVTYPE_WEAPON", "icon2", 0, 2, 0 end
			return realGetInfo(id)
		end
		GetInventoryItemID = function(_, slot) return slot == 16 and 901 or nil end
		local w = QL.gearWindow
		w.scripts.OnUpdate(w, 1.1) -- the window's second-by-second check (no event came)
		Eq(QL.EquippedGear()[16].item, 901, "the new axe is read without the equipment event")
		Eq(w.slotButtons[16].box.icon.texture, "icon2", "and the slot shows it")
		GetInventoryItemID = function(_, slot) return slot == 16 and 900 or nil end
		GetItemInfo = realGetInfo
		QL.ClearGearCache()
		QL.RefreshGearWindow()
	end
	QL.gearWindow:Hide()
	-- beside the character window (C): opens and closes with it
	do
		local realCF = rawget(_G, "CharacterFrame")
		CharacterFrame = CreateFrame("Frame", "CharacterFrame", UIParent)
		-- a wide screen with room on the character window's right
		local realUW = UIParent.GetWidth
		UIParent.GetWidth = function() return 2000 end
		CharacterFrame.GetRight = function() return 400 end
		Check(QL.HookCharacterGear(), "hooked onto the character window")
		CharacterFrame:Hide() -- a new mock frame starts shown
		QL.DB().gearTab = "upgrades" -- left on another tab last time
		CharacterFrame:Show()
		Check(QL.gearWindow.shown, "the character window opens the gear window")
		Eq(QL.gearWindowTab, "slots", "always on the Slots tab")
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
		-- no room on the right: the middle of the screen, not over the bags
		CharacterFrame:Hide()
		CharacterFrame.GetRight = function() return 1700 end
		CharacterFrame:Show()
		Eq(QL.gearWindow.point[1], "CENTER", "no room on the right: in the middle")
		CharacterFrame.GetRight = function() return 400 end
		CharacterFrame:Hide()
		QL.Set("gearWithCharacter", true)
		UIParent.GetWidth = realUW
		CharacterFrame = realCF
	end
	-- the new look: one scale in the head, the slots, the slot's detail, the lists
	do
		local gw = QL.ShowGearWindow()
		Eq(gw.styled, nil, "one look (no Blizzard style)")
		Eq(QL.DB().gearStyle, nil, "gearStyle is gone from the settings")
		Check((gw.counts.text or ""):find("1 items", 1, true), "the count line: " .. tostring(gw.counts.text))
		local c = QL.gearWindowCounts
		Eq(c.ok + c.aging + c.old + c.unknown + c.empty, 17, "every slot counted once (a one-hander: the off hand counts)")
		Check((gw.title.text or ""):find("Lv", 1, true), "the head names your gear's level: " .. tostring(gw.title.text))
		Check((gw.plan.line1.text or "") ~= "", "the upgrade plan says something")
		-- the Slots tab first: the old sword's slot is picked, its card shows it
		Eq(QL.gearWindowTab, "slots", "opens on the slots")
		Eq(gw.slotPanel.shown, true, "the slots shown")
		Eq(gw.listPanel.shown, false, "the list hidden")
		Eq(gw.tiles[1].active, true, "its tab lit")
		Check(QL.gearWindowPick and QL.gearWindowPick.slot, "a slot is picked")
		gw.slotButtons[16].scripts.OnClick(gw.slotButtons[16])
		Eq(QL.gearWindowPick.slot, 16, "a slot click picks it")
		Eq(gw.slotButtons[16].pick.shown, true, "and marks it")
		Check((gw.detail.from.name.text or ""):find("Old Sword", 1, true), "the worn item's card")
		Check((gw.detail.head.text or ""):find("MAIN HAND", 1, true), "the slot named: " .. tostring(gw.detail.head.text))
		Eq(gw.detail.to.shown, false, "no option: no second card")
		Eq(gw.detail.empty.shown, true, "and it says why")
		-- the worn item's tooltip is the game's own for the slot (enchants, suffixes)
		local realGT = GameTooltip
		local asked
		GameTooltip = { SetOwner = function() end, SetInventoryItem = function(_, unit, slot) asked = slot end, AddLine = function() end, Show = function() end, Hide = function() end }
		gw.slotButtons[16].scripts.OnEnter(gw.slotButtons[16])
		Eq(asked, 16, "SetInventoryItem for a worn item")
		GameTooltip = realGT
		-- the plan per slot: quests before an equal auction, best first
		local plan = QL.GearPlan({ { quest = 3, inLog = true, u = { slot = 16, gain = 5, item = 1, to = {} } } },
			{ { slot = 16, gain = 5, price = 100, afford = true }, { slot = 1, gain = 4, price = 250, afford = true }, { slot = 9, gain = 9, price = 999, afford = false } })
		Eq(plan.logQuests, 1, "one logged quest")
		Eq(plan.questSlots, 1, "renews one slot")
		Eq(plan.ahSlots, 1, "the auction adds the head (the main hand has a quest, the wrists cost too much)")
		Eq(plan.ahCost, 250, "for its price")
		Eq(plan.bySlot[16][1].kind, "quest", "a quest first when equal")
		-- stat rows: armour first, then the class's main stats, new and lost stats kept
		local rows = QL.GearStatRows({ RESISTANCE0_NAME = 50, ITEM_MOD_STAMINA_SHORT = 3, ITEM_MOD_SPIRIT_SHORT = 2 },
			{ RESISTANCE0_NAME = 70, ITEM_MOD_AGILITY_SHORT = 5 }, "HUNTER")
		Eq(rows[1].key, "RESISTANCE0_NAME", "armour first")
		Eq(rows[2].key, "ITEM_MOD_AGILITY_SHORT", "then agility for a hunter")
		Eq(rows[2].from, nil, "agility is new")
		local lost = false
		for _, r in ipairs(rows) do if r.key == "ITEM_MOD_SPIRIT_SHORT" and r.to == nil then lost = true end end
		Check(lost, "spirit is lost")
		-- the List tab: the filter, back to the top
		gw.tiles[2].scripts.OnClick(gw.tiles[2])
		Eq(QL.DB().gearTab, "equipped", "a tab click is kept")
		Eq(gw.listPanel.shown, true, "the list shown")
		Eq(gw.slotPanel.shown, false, "the slots hidden")
		local weapons
		for _, b in ipairs(gw.filters) do if b.key == "weapon" then weapons = b end end
		weapons.scripts.OnClick(weapons)
		Eq(QL.DB().gearFilter, "weapon", "the filter is kept")
		local armour, slots = false, 0
		for _, r in ipairs(gw.rows) do
			if r.shown then
				local s = r.sub.text or ""
				if s:find("Head", 1, true) or s:find("Chest", 1, true) then armour = true end
				if s:find("Main hand", 1, true) then slots = slots + 1 end
			end
		end
		Check(not armour, "no armour rows under Weapons")
		Eq(slots, 1, "the worn sword listed")
		QL.Set("gearFilter", "all")
		-- a worn row's click: its slot on the Slots tab
		local wornRow
		for _, r in ipairs(gw.rows) do if r.shown and r.slot == 16 then wornRow = r end end
		wornRow.scripts.OnClick(wornRow, "LeftButton")
		Eq(QL.gearWindowTab, "slots", "a worn row opens its slot")
		Eq(QL.gearWindowPick.slot, 16, "that slot")
		-- the auction tab without a scan
		gw.tiles[4].scripts.OnClick(gw.tiles[4])
		Eq(QL.gearWindowTab, "auction", "the auction house tab")
		local said = false
		for _, r in ipairs(gw.rows) do if r.shown and (r.name.text or ""):find("Not scanned", 1, true) then said = true end end
		Check(said, "without a scan it says how to make one")
		gw.tiles[3].scripts.OnClick(gw.tiles[3])
		Eq(QL.gearWindowTab, "upgrades", "the quest upgrades")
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
		QL.Set("gearTab", "slots")
		gw:Hide()
	end
	-- docked, then closed by hand (Escape): no longer docked, so /ql gear opens it on its own
	do
		local realCF = rawget(_G, "CharacterFrame")
		CharacterFrame = CreateFrame("Frame", "CharacterFrame", UIParent)
		QL.HookCharacterGear()
		CharacterFrame:Hide()
		CharacterFrame:Show()
		Eq(QL.gearWindow.docked, true, "docked")
		QL.gearWindow:Hide()
		Eq(QL.gearWindow.docked, nil, "closed by hand: undocked")
		Eq(QL.gearWindow.point[1], "CENTER", "back in the middle")
		CharacterFrame:Hide()
		CharacterFrame = realCF
	end
	-- the auction house: the gear window on its Auction house tab beside it (the old "For you" panel is gone)
	local realAF, realAHF = AuctionFrame, rawget(_G, "AuctionHouseFrame")
	AuctionFrame = nil
	AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
	AuctionHouseFrame.GetRight = function() return 500 end
	local realUW2 = UIParent.GetWidth
	UIParent.GetWidth = function() return 2000 end
	QL.gearWindow:Hide()
	QL.DB().gearTab = "upgrades"
	local cfShown = CharacterFrame and CharacterFrame.shown
	for _, fn in ipairs(QL.events.AUCTION_HOUSE_SHOW or {}) do fn("AUCTION_HOUSE_SHOW") end
	Check(QL.gearWindow.shown, "the auction house opens the gear window")
	Eq(QL.gearWindowTab, "auction", "on its Auction house tab")
	Eq(QL.gearWindow.ahDocked, true, "docked to the auction house")
	Eq(QL.gearWindow.point[2], AuctionHouseFrame, "on its side")
	Eq(CharacterFrame and CharacterFrame.shown, cfShown, "the character window is left as it was")
	Check(rawget(_G, "QuestLineageAuction") == nil, "no old For you panel")
	-- the scan bar: the button starts a scan, which shows its progress and can be stopped
	local sb = QuestLineageGearScanBar
	Check(sb and sb.shown and sb.button.shown, "a scan bar with its button on the Auction house tab")
	Eq(QL.gearWindow.scanShown.open, true, "the button is live at the auction house")
	local realStart, started = QL.StartAuctionScan, false
	QL.StartAuctionScan = function() started = true; return true end
	sb.button.scripts.OnClick(sb.button)
	Check(started, "the button starts a scan")
	QL.StartAuctionScan = realStart
	-- closing the auction house closes the window and gives back the tab it had
	for _, fn in ipairs(QL.events.AUCTION_HOUSE_CLOSED or {}) do fn("AUCTION_HOUSE_CLOSED") end
	Eq(QL.gearWindow.shown, false, "closed with the auction house")
	Eq(QL.DB().gearTab, "upgrades", "its tab back as it was")
	Eq(QL.gearWindow.ahDocked, nil, "no longer docked")
	-- opened by hand first: only the tab changes, and it stays open after
	QL.ShowGearWindow()
	for _, fn in ipairs(QL.events.AUCTION_HOUSE_SHOW or {}) do fn("AUCTION_HOUSE_SHOW") end
	Eq(QL.gearWindowTab, "auction", "an open window turns to the Auction house tab")
	Eq(QL.gearWindow.ahDocked, nil, "and is not docked")
	AuctionHouseFrame:Hide()
	for _, fn in ipairs(QL.events.AUCTION_HOUSE_CLOSED or {}) do fn("AUCTION_HOUSE_CLOSED") end
	Eq(QL.gearWindow.shown, true, "nor closed with the auction house")
	Eq(QL.gearWindow.scanShown.open, false, "the scan button goes pale")
	QL.gearWindow:Hide()
	-- the setting off: nothing opens
	QL.DB().ahPanel = false
	AuctionHouseFrame:Show()
	for _, fn in ipairs(QL.events.AUCTION_HOUSE_SHOW or {}) do fn("AUCTION_HOUSE_SHOW") end
	Eq(QL.gearWindow.shown, false, "ahPanel off: no window at the auction house")
	QL.DB().ahPanel = nil
	QL.DB().gearTab = "slots"
	UIParent.GetWidth = realUW2
	AuctionHouseFrame = realAHF
	-- the Gear settings page: its button opens the window
	QL.OpenOptions("gear")
	Check(QuestLineageGearOpen and not rawget(_G, "QuestLineageGearReset"), "the Gear page has its button (no panel reset any more)")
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
	-- "Nearby quests" (the steps window's menu): the same window on what is around you, with its distance steps
	Eq(#QL.NearbyList(), 2, "the nearby list holds the two quests of the plan")
	QL.ToggleNearbyList()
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
	QL.ToggleNearbyList()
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
	Check(QuestLineageOption14_1 and QuestLineageOption14_5, "five choices for the route on the maps")
	Eq(QuestLineageOption14_1.checked, true, "line on both maps by default")
	QuestLineageOption14_4.scripts.OnClick(QuestLineageOption14_4)
	Eq(QL.DB().routeShow, "icons", "a click picks icons only")
	Eq(QuestLineageOption14_4.checked, true, "its radio lit")
	Eq(QuestLineageOption14_1.checked, false, "the others not")
	QL.Set("routeShow", "both")
	-- the route line: five styles, colour with a swatch, thickness, a moving preview
	Check(QuestLineageOption75_1 and QuestLineageOption75_5, "five line styles")
	Eq(QuestLineageOption75_1.checked, true, "glowing by default")
	Check(QuestLineageOption76_2 and QuestLineageRouteLineSwatch, "my own colour, with its swatch")
	Check(QuestLineageOption77, "a thickness slider")
	Check(QuestLineageRouteLinePreview, "a preview of the line")
	Check(QuestLineageOption75_6, "a sixth style: the thick solid line")
	for _, label in ipairs({ "A dark edge under the line", "Move the line towards the next point", "Pattern spacing", "Opacity on the world map",
		"Opacity on the minimap", "Size on the minimap", "Follow the walking path" }) do
		Check(#QL.OptionsSearch(label) > 0, "the Route page has: " .. label)
	end
	QuestLineageOption75_5.scripts.OnClick(QuestLineageOption75_5)
	Eq(QL.DB().routeLineStyle, "arrows", "a click picks arrows")
	QuestLineageRouteLinePreview.scripts.OnUpdate(QuestLineageRouteLinePreview, 0.05)
	Check(QL.routeLinePreviewDrawn and QL.routeLinePreviewDrawn.style == "arrows" and QL.routeLinePreviewDrawn.arrows > 0, "the preview shows arrows")
	QuestLineageOption75_3.scripts.OnClick(QuestLineageOption75_3)
	QuestLineageRouteLinePreview.scripts.OnUpdate(QuestLineageRouteLinePreview, 0.05)
	Check(QL.routeLinePreviewDrawn.lines >= 4, "dashed in the preview")
	-- the styles are picture tiles (Polestar's idea, our look): the chosen one edged in the accent
	Check(QuestLineageRouteStyles and QuestLineageOption75_11, "eleven style tiles")
	QuestLineageOption75_1.scripts.OnClick(QuestLineageOption75_1)
	local acc = QL.Theme.C.accent
	local function edge(tile) return tile.face.line.parts[1].vertex end
	Eq(edge(QuestLineageOption75_1)[1], acc[1], "the chosen tile is edged in the accent")
	Check(edge(QuestLineageOption75_2)[1] ~= acc[1], "the others are not")
	Check(QuestLineageOption75_8.newPill and not QuestLineageOption75_1.newPill, "the new styles carry a NEW pill")
	Eq(QuestLineageOption75_8.Text.text, "Footsteps", "a tile is named")
	QuestLineageOption75_8.scripts.OnClick(QuestLineageOption75_8)
	Eq(QL.DB().routeLineStyle, "footsteps", "a tile click picks footsteps")
	Eq(edge(QuestLineageOption75_8)[1], acc[1], "and the accent moves to it")
	QuestLineageRouteLinePreview.scripts.OnUpdate(QuestLineageRouteLinePreview, 0.05)
	Check(QL.routeLinePreviewDrawn.style == "footsteps" and QL.routeLinePreviewDrawn.marks > 0, "the preview walks in footsteps")
	Check(QL.routeLinePreviewDrawn.minimap > 0, "and the small minimap beside it too")
	QuestLineageRouteStyles.scripts.OnUpdate(QuestLineageRouteStyles, 0.1)
	Check(QuestLineageOption75_7.drawn and QuestLineageOption75_7.drawn.marks > 0, "the sparkles tile draws its sparkles")
	local feet
	for _, tx in ipairs(QuestLineageOption75_8.pool.arrows) do if tx.shown and tostring(tx.texture):find("route_foot") then feet = true end end
	Check(feet, "the footsteps tile shows footprints")
	-- the compact settings sit in a two-column grid with short names; their notes are tooltips
	Eq(QuestLineageOption77.label.text, "Thickness", "the thickness slider has a short name")
	Eq(QuestLineageOption77.value.text, math.floor(QL.DB().routeLineWidth or QL.defaults.routeLineWidth) .. "%", "and its value in a box")
	Eq(QuestLineageOption76_2.Text.text, "My own", "colour: short radios")
	Check(#QL.OptionsSearch("Fainter lets the map show through") > 0, "a grid cell's note is found by the search")
	QL.Set("routeLineWidth", 120)
	QL.RefreshOptions()
	Eq(QuestLineageOption77.value.text, "120%", "the value box follows the setting")
	QL.Set("routeLineWidth", nil)
	QuestLineageOption75_1.scripts.OnClick(QuestLineageOption75_1)
	QuestLineageSettings:Hide()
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
	Eq(QL.DB().page, "quests", "the Quests page")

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
	-- by hand (the steps window's menu): a toggle
	w:Hide()
	QL.ToggleZoneProgress()
	Eq(w.shown, true, "Zone progress opens the zone progress window")
	QL.ToggleZoneProgress()
	Eq(w.shown, false, "a second time closes it")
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

-- the setup wizard (a first start): five pages, every choice at once, its own EN | TR switch
do
	local before = #QL.errors
	QuestLineageDB.tourDone = nil
	Check(QL.CheckSetup(), "a first start opens the setup")
	local sw = QuestLineageSetup
	Check(sw and sw.shown, "the setup window shows")
	Eq(QL.setupState.page, 1, "on its first page")
	Eq(QL.setupState.lang, "en", "in English to start with")
	Eq(sw.title.text, "Language", "the language page")
	-- its own language: TR without WoWTR too
	local savedQTR = QTR_QuestData
	QTR_QuestData = nil
	sw.langs[2].scripts.OnClick(sw.langs[2])
	Eq(QL.setupState.lang, "tr", "TR switches the setup")
	Eq(sw.title.text, "Dil", "the page in Turkish without WoWTR")
	Eq(sw.next.label.text, "İleri  ›", "and its buttons")
	sw.langs[1].scripts.OnClick(sw.langs[1])
	Eq(sw.title.text, "Language", "EN back")
	-- the addon's language: Türkçe needs WoWTR
	local lp = sw.pages[1]
	lp.cards[2].scripts.OnClick(lp.cards[2])
	Eq(QL.DB().lang ~= "tr", true, "Türkçe refused without WoWTR")
	QTR_QuestData = savedQTR
	-- maps: the way on the maps and the walking path
	sw.next.scripts.OnClick(sw.next)
	Eq(QL.setupState.page, 2, "next: the maps page")
	local mp = sw.pages[2]
	mp.cards[4].scripts.OnClick(mp.cards[4])
	Eq(QL.DB().routeShow, "icons", "an option card sets the way on the maps")
	Eq(mp.cards[4].chosen, true, "and lights up")
	QL.Set("routeShow", "both")
	local walk = QL.DB().walkPaths ~= false
	mp.walk.switch.scripts.OnClick(mp.walk.switch)
	Eq(QL.DB().walkPaths ~= false, not walk, "the walking path switch")
	QL.Set("walkPaths", walk)
	-- the route line: the settings' tiles
	sw.next.scripts.OnClick(sw.next)
	local tiles = sw.pages[3].tiles
	Check(tiles and #tiles.tiles == #QL.ROUTE_LINE_STYLES, "every line style as a tile")
	tiles.tiles[8].scripts.OnClick(tiles.tiles[8])
	Eq(QL.DB().routeLineStyle, "footsteps", "a tile picks the style")
	Eq(tiles.tiles[8].checked, true, "and is ticked")
	QL.Set("routeLineStyle", "glow")
	-- on your screen: switches
	sw.next.scripts.OnClick(sw.next)
	local rows = sw.pages[4].rows
	local card
	for _, r in ipairs(rows) do if r.key == "questCard" then card = r end end
	local was = QL.DB().questCard ~= false
	card.switch.scripts.OnClick(card.switch)
	Eq(QL.DB().questCard ~= false, not was, "a switch turns a part on or off")
	QL.Set("questCard", was)
	-- back, the step list
	sw.back.scripts.OnClick(sw.back)
	Eq(QL.setupState.page, 3, "back one page")
	sw.steps[5].scripts.OnClick(sw.steps[5])
	Eq(QL.setupState.page, 5, "a step in the list jumps there")
	Eq(sw.next.label.text, "Finish", "the last page finishes")
	-- start the tutorial from the last page: the setup is done, the tutorial in the setup's language
	sw.langs[2].scripts.OnClick(sw.langs[2])
	local rp = sw.pages[5]
	rp.tour.scripts.OnClick(rp.tour)
	Eq(sw.shown, false, "the setup closes")
	Eq(QuestLineageDB.tourDone, true, "seen: a first start does not show it again")
	Eq(QL.tourState.active, true, "the tutorial starts")
	Eq(QL.tourState.lang, "tr", "in the setup's language")
	QL.StopTour(true)
	Eq(QL.CheckSetup(), false, "done: not shown again")
	-- /ql setup opens it again, in English; Escape closes it (seen)
	QL.Command("setup")
	Eq(sw.shown, true, "/ql setup opens it")
	Eq(QL.setupState.lang, "en", "in English again")
	sw:Hide()
	Eq(QL.setupState.shown, false, "Escape closes it")
	Eq(#QL.errors, before, "the setup without errors: " .. table.concat(QL.errors, " | "))
end

-- the tutorial: eight steps through the real windows, its own EN | TR switch
do
	local before = #QL.errors
	local w = QuestLineageFrame
	if w then w:Hide() end
	Eq(#QL.TOUR_STEPS, 8, "eight steps")
	Check(QL.StartTour(), "the tutorial starts")
	Check(QuestLineageTour and QuestLineageTour.shown, "its card shows")
	Eq(QL.tourState.lang, "en", "in English to start with")
	Eq(QL.tourShown.id, "minimap", "on the minimap button")
	local tc = QuestLineageTour
	tc.langs[2].scripts.OnClick(tc.langs[2])
	Eq(tc.title.text, "Minimap düğmesi", "TR switches the card")
	tc.langs[1].scripts.OnClick(tc.langs[1])
	Eq(tc.title.text, "The minimap button", "EN back")
	-- the walk: every step to the end, windows opened for a step closed when it is left
	local seen, openedMain = {}, false
	while QL.tourState.active and QL.tourState.index < #QL.TOUR_STEPS do
		QL.TourNext()
		seen[#seen + 1] = QL.tourShown.id
		if QL.tourShown.id == "plan" then openedMain = QuestLineageFrame and QuestLineageFrame.shown end
		if QL.tourShown.id == "steps" then Eq(QuestLineageFrame.shown, false, "the main window closed again when no step needs it") end
	end
	Eq(#seen, #QL.TOUR_STEPS - 1, "every step shown: " .. table.concat(seen, ","))
	Check(openedMain, "the main window opened for its steps")
	Eq(QL.tourShown.id, "settings", "the last step")
	QL.TourBack()
	Eq(QL.tourShown.id, "gear", "back one step")
	QL.TourNext()
	-- combat: the tutorial waits and comes back
	for _, fn in ipairs(QL.events.PLAYER_REGEN_DISABLED or {}) do fn("PLAYER_REGEN_DISABLED") end
	Eq(QuestLineageTour.shown, false, "hidden in combat")
	Eq(QL.tourState.active, true, "but not over")
	for _, fn in ipairs(QL.events.PLAYER_REGEN_ENABLED or {}) do fn("PLAYER_REGEN_ENABLED") end
	Eq(QuestLineageTour.shown, true, "back after combat")
	QL.TourNext() -- finish
	Eq(QL.tourState.active, false, "finished")
	Eq(QuestLineageSettings.shown, false, "the settings it opened closed again")
	-- /ql tour starts it again; Escape skips it
	QL.Command("tour")
	Eq(QL.tourState.active, true, "/ql tour starts it")
	QuestLineageTour:Hide() -- Escape
	Eq(QL.tourState.active, false, "Escape skips it")
	Check(QuestLineageTourButton and QuestLineageSetupButton, "the settings have buttons for both")
	Eq(#QL.errors, before, "the tutorial without errors: " .. table.concat(QL.errors, " | "))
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
	-- after an update: a card with a What's new button and one chat line, not the window itself
	local realVersion = QL.version
	QL.version = "0.3.4" -- the tests run as "dev", which never says anything
	local toasts, chat = {}, {}
	local realToast, realChat = QL.Toast, QL.Chat
	QL.Toast = function(text, kind, opts) toasts[#toasts + 1] = { text = text, kind = kind, opts = opts } end
	QL.Chat = function(msg) chat[#chat + 1] = msg end
	QuestLineageDB.tourDone, QuestLineageDB.whatsNewSeen, QuestLineageDB.lastVersion = true, "0.2.3", "0.3.0"
	Eq(QL.CheckWhatsNew(), true, "the notice is shown after an update")
	Eq(QuestLineageDB.lastVersion, QL.version, "the new version is written down")
	Eq(QL.lastUpdateNotice.from, "0.3.0", "from the old version")
	Check(#toasts == 1 and toasts[1].opts.sticky and #toasts[1].opts.buttons == 2, "one card that stays, two buttons")
	Check(toasts[1].text:find("0.3.0", 1, true), "it names the old version: " .. toasts[1].text)
	Check(#chat == 1 and chat[1]:find(QL.version, 1, true), "and one chat line")
	Check(not (QL.whatsNewWindow and QL.whatsNewWindow.shown), "the big window does not open by itself")
	Eq(QL.CheckWhatsNew(), false, "not again for the same version")
	-- the card's button opens the pages
	toasts[1].opts.buttons[1].onClick()
	QL.Toast, QL.Chat = realToast, realChat
	QL.version = realVersion
	local w = QL.whatsNewWindow
	Check(w and w.shown, "the window shows")
	Eq(QL.whatsNewShown.index, 1, "on the first page")
	Eq(w.title.text, "QuestLineage has been updated", "its heading")
	Eq(w.slideTitle.text, "A card for every quest", "the first page's title: the release's headline")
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
	local realShowPage, opened = QL.OpenOptions, nil
	QL.OpenOptions = function(page) opened = page end
	Eq(w.try.shown, true, "this page can be tried")
	w.try.scripts.OnClick(w.try)
	Eq(opened, "general", "Try it opens the general settings")
	Eq(w.shown, false, "the pages step aside")
	Eq(QuestLineageDB.whatsNewSeen, QL.WHATS_NEW.version, "seen")
	QL.OpenOptions = realShowPage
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
	QuestLineageDB.whatsNewSeen, QuestLineageDB.lastVersion = "0.2.3", "0.3.0"
	-- a player from before the version was remembered: the last What's new version they saw is the one they come from
	QL.version = "0.3.4"
	QuestLineageDB.lastVersion, QuestLineageDB.whatsNewSeen = nil, "0.3.2"
	local realToast2, realChat2 = QL.Toast, QL.Chat
	QL.Toast, QL.Chat = function() end, function() end
	Eq(QL.CheckWhatsNew(), true, "no remembered version: still told, from the last one seen")
	Eq(QL.lastUpdateNotice.from, "0.3.2", "from 0.3.2")
	QL.Toast, QL.Chat = realToast2, realChat2
	QuestLineageDB.whatsNewSeen = "0.2.3"
	QuestLineageDB.lastVersion = "0.3.0"
	QL.Set("whatsNewAuto", false)
	Eq(QL.CheckWhatsNew(), false, "the setting off: not shown")
	Eq(QuestLineageDB.lastVersion, "0.3.4", "but the version is written down")
	QL.Set("whatsNewAuto", true)
	QL.version = realVersion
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
	-- the last version's spots are gone
	local rail = QuestLineageFrame.dungeonsTab
	Check(not (rail.newDot and rail.newDot.shown), "the last version's dots are gone (Dungeons rail)")
	-- the settings menu: the page with a new setting is marked
	QL.OpenOptions("general")
	local found, side = 0, nil
	for i = 1, 30 do
		local b = _G["QuestLineageOptionsPage" .. i]
		if b and b.newDot and b.newDot.shown then found = found + 1; side = b end
	end
	Eq(found, 0, "no settings page is marked new: this version lists no spots")
	-- a new player: none at all (the tour explains instead)
	QuestLineageDB.tourDone, QuestLineageDB.whatsNewSeen, QuestLineageDB.newSeen = nil, nil, nil
	QL.CheckWhatsNew()
	QL.NewDotRefresh()
	Eq(QuestLineageDB.lastVersion, QL.version, "a new player only gets the version written down")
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
	-- by default a flight opens the game alone: no information pages, even with the card setting off
	QL.Set("flightCard", false)
	QL.Fire("FLIGHT_STARTED", { destMap = 1, destX = 0.5, destY = 0.5 })
	local gcard = QuestLineageFlightCard
	Check(gcard and gcard.shown, "the game opens on a flight even with the information card off")
	Eq(gcard.pageId, "game", "straight on the game page")
	Eq(#gcard.dots, 4, "(the page list is unchanged)")
	local shownDots = 0
	for _, d in ipairs(gcard.dots) do if d.shown then shownDots = shownDots + 1 end end
	Eq(shownDots, 1, "one page only: no arrival, session or tips")
	QL.Fire("FLIGHT_ENDED")
	Eq(gcard.shown, false, "closed on landing")
	-- the information pages come back with the setting off
	QL.Set("flightCardGameOnly", false)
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
	-- the falling-blocks page
	QL.FlightCardGo("game")
	Eq(card.pageId, "game", "the game page")
	Eq(card.title.text, "Falling blocks", "named generically")
	Check(card.game and card.game.shown and card.gameSide.shown, "the well and its side are shown")
	Eq(#card.game.cells * #card.game.cells[1], 200, "a well of 10 x 20 cells")
	Eq(QL.FlightCardGameState(), "ready", "it waits for the player")
	Check(QL.FlightCardGameKey("W") == true and QL.FlightCardGameState() == "ready", "a game key before the start does not play")
	Eq(QL.FlightCardGameKey("X"), false, "any other key passes on")
	card.scripts.OnKeyDown(card, "SPACE")
	Eq(QL.FlightCardGameState(), "playing", "Space starts")
	local game = QL.blocksGame
	local x0 = game.cur.x
	card.scripts.OnKeyDown(card, "A")
	Eq(game.cur.x, x0 - 1, "A moves left")
	card.scripts.OnKeyDown(card, "D")
	Eq(game.cur.x, x0, "D moves right")
	local rot0 = game.cur.rot
	card.scripts.OnKeyDown(card, "W")
	Check(game.cur.rot ~= rot0 or game.cur.kind == "O", "W turns the piece")
	local y0 = game.cur.y
	card.scripts.OnKeyDown(card, "S")
	Eq(game.cur.y, y0 + 1, "S falls one row")
	local score0 = game.score
	card.scripts.OnKeyDown(card, "SPACE")
	Check(game.score > score0, "Space drops: points for the rows")
	local lit = 0
	for r = 1, 20 do for c = 1, 10 do if card.game.cells[r][c].shown then lit = lit + 1 end end end
	Check(lit >= 4, "the blocks are drawn")
	local ticked = game.cur.y
	card.scripts.OnUpdate(card, 0.9)
	Check(game.cur.y > ticked or game.cur.y == ticked, "time passes while playing")
	card.scripts.OnKeyDown(card, "P")
	Eq(QL.FlightCardGameState(), "paused", "P pauses")
	local yp = game.cur.y
	card.scripts.OnUpdate(card, 5)
	Eq(game.cur.y, yp, "a paused game does not fall")
	card.scripts.OnKeyDown(card, "P")
	Eq(QL.FlightCardGameState(), "playing", "P goes on")
	-- a long session of keys and time: the game plays to its end without an error
	do
		local errs = #QL.errors
		local keys = { "A", "D", "W", "S", "SPACE", "A", "W", "D", "S", "S", "W", "SPACE" }
		for i = 1, 3000 do
			card.scripts.OnKeyDown(card, keys[(i % #keys) + 1])
			card.scripts.OnUpdate(card, 0.3)
			if QL.FlightCardGameState() == "over" then card.scripts.OnKeyDown(card, "SPACE") end
		end
		Eq(#QL.errors, errs, "the game plays through without errors: " .. table.concat(QL.errors, " | "))
		Check(tonumber(QuestLineageDB.blocksBest) and QuestLineageDB.blocksBest > 0, "the best score is kept")
		if QL.FlightCardGameState() == "paused" then card.scripts.OnKeyDown(card, "P") end
	end
	-- another page pauses it and gives the keyboard back
	QL.FlightCardGo("tip")
	Eq(QL.FlightCardGameState(), "paused", "leaving the page pauses")
	Eq(QL.FlightCardGameKey("A"), false, "its keys are not the game's elsewhere")
	QL.FlightCardGo("game")
	-- the setting turns the page off
	QL.Set("flightCardGame", false)
	Check(card.pageId ~= "game", "a page turned off is left")
	QL.Set("flightCardGame", true)
	QL.FlightCardGo("tip")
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

-- All my quests (the steps window's menu) opens every logged quest grouped as the game's log groups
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
	QL.ToggleMyQuests()
	local mq = QuestLineageMyQuests
	Eq(mq.shown, true, "it opens the window")
	Eq(QL.myQuestsShown.pick, 2, "the first quest picked")
	Eq(QuestLineageMyQuestsRow2.questId, 3, "the other quest under it")
	QuestLineageMyQuestsRow2.scripts.OnClick(QuestLineageMyQuestsRow2, "LeftButton")
	Eq(QL.myQuestsShown.pick, 3, "a click picks it")
	Eq(mq.inspector.shownId, 3, "and shows it in the detail panel")
	Check(mq.heading.text:find("2", 1, true), "the count in the heading: " .. tostring(mq.heading.text))
	QL.ToggleMyQuests()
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

-- the game's world map opens over the main window ("Show on map" left it under it): the window goes
-- one strata down while the map shows, and back when it closes
do
	local mainWin = QL.TestRebuildWindow()
	WorldMapFrame:Hide()
	QL.PlaceWindowForMap()
	Eq(mainWin.strata, "HIGH", "the main window in HIGH")
	WorldMapFrame:Show()
	Eq(mainWin.strata, "MEDIUM", "the world map shown: the window under it")
	WorldMapFrame:Hide()
	Eq(mainWin.strata, "HIGH", "the map closed: back on top")
end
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
	QL.StopRoute()
end)()

-- the rail: one button per page, the lit one is the page shown
;(function()
	local f = QuestLineageFrame
	if not f:IsShown() then f:Show() end
	QL.ShowPage("class")
	Eq(QL.DB().page, "zone", "the class chains are the Chains page's My class switch")
	Eq(f.zoneTab.active, true, "Chains lit")
	f.adventureTab.scripts.OnClick(f.adventureTab)
	Eq(QL.DB().page, "adventure", "Plan")
	Eq(f.adventureTab.active, true, "Plan lit")
	Eq(f.zoneTab.active, false, "Chains no longer lit")
	f.dungeonsTab.scripts.OnClick(f.dungeonsTab)
	Eq(QL.DB().page, "dungeons", "Dungeons")
	f.lootTab.scripts.OnClick(f.lootTab)
	Eq(QL.DB().page, "loot", "Loot")
	Eq(f.lootTab.active, true, "Loot lit")
	QL.DB().page = "no-such-page"
	QL.RenderWindow()
	Eq(QL.DB().page, "home", "an unknown page from an older save opens Home")
	QL.ShowPage("quests")
	Eq(#QL.errors, 0, "the rail without errors: " .. table.concat(QL.errors, " | "))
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

-- on a taxi: no route line on either map, the stop's badge only; back on landing
;(function()
	local saved = rawget(_G, "UnitOnTaxi")
	local db = QL.DB()
	local was = db.routeShow
	db.routeShow = "both"
	UnitOnTaxi = function() return true end
	Eq(QL.RouteDisplay("world"), "icons", "flying: the world map shows the stop, no line")
	Eq(QL.RouteDisplay("minimap"), "icons", "and the minimap too")
	UnitOnTaxi = function() return false end
	Eq(QL.RouteDisplay("world"), "line", "landed: the line is back")
	db.routeShow = "none"
	UnitOnTaxi = function() return true end
	Eq(QL.RouteDisplay("world"), nil, "nothing stays nothing")
	UnitOnTaxi = saved
	db.routeShow = was
end)()

-- the Steps window: a running route as one step at a time; the old quest window steps aside
;(function()
	QL.StopRoute()
	QL.StartRoute({ 5, 2 }, true)
	Check(QL.StepsActive(), "the Steps window stands in")
	QL.RefreshSteps()
	local w = rawget(_G, "QuestLineageSteps")
	Check(w and w:IsShown(), "the Steps window shows")
	Eq(w.title.text, QL.StepsTabTitle(QL.RouteName()), "its title is the route's zone (the name without its number)")
	Check(not w.title.text:find("Route", 1, true), "no 'Route 9 ·' on the tab: " .. tostring(w.title.text))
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
	-- the settings tab under it, on the same side, a tab lower
	local st = rawget(_G, "QuestLineageStepsSettingsTab")
	Check(st and st.icon.texture and st.icon.texture:find("gear"), "a settings tab with the gear under the main tab")
	st:Place(false)
	Eq(st.right, false, "on the same side as the main tab")
	Check(st.point[5] < mt.point[5], "below the main tab: " .. tostring(st.point[5]) .. " < " .. tostring(mt.point[5]))
	w.GetLeft, UIParent.GetWidth = savedLeft, savedW
	local optShown = QuestLineageSettings and QuestLineageSettings:IsShown()
	st.scripts.OnClick(st)
	Check(QuestLineageSettings and QuestLineageSettings:IsShown() ~= optShown, "a click opens or closes the settings")
	st.scripts.OnClick(st)
	mt.scripts.OnClick(mt)
	Check(QuestLineageFrame and QuestLineageFrame:IsShown() ~= wasShown, "a click opens (or closes) the main window")
	mt.scripts.OnClick(mt)
	-- the ... menu opens All my quests (its only way in besides /ql quests since the old quest window went)
	QL.StepsMenu()
	local mine
	for _, b in ipairs(w.menu.items) do if b.label.text == "All my quests" then mine = b end end
	Check(mine ~= nil, "the menu has All my quests")
	local realToggle, opened = QL.ToggleMyQuests, false
	QL.ToggleMyQuests = function() opened = true end
	mine.scripts.OnClick(mine)
	Check(opened, "it opens the window")
	QL.ToggleMyQuests = realToggle
	-- the text size: A+ / A- in the menu step the setting by 10 within 90..150 and keep the menu open
	Check(w.menu.larger ~= nil and w.menu.smaller ~= nil, "the menu has A- and A+")
	QL.DB().textSize = 100
	w.menu.larger.scripts.OnClick(w.menu.larger)
	Eq(QL.DB().textSize, 110, "A+ makes the text 110%")
	Check(w.menu.sizeLabel.text:find("110"), "the menu says the size")
	for _ = 1, 8 do w.menu.larger.scripts.OnClick(w.menu.larger) end
	Eq(QL.DB().textSize, 150, "capped at 150%")
	for _ = 1, 9 do w.menu.smaller.scripts.OnClick(w.menu.smaller) end
	Eq(QL.DB().textSize, 90, "capped at 90%")
	QL.DB().textSize = 100
	QL.RefreshSteps()
	-- and the two windows the old side tabs opened
	local menuHas = {}
	for _, b in ipairs(w.menu.items) do menuHas[b.label.text] = b end
	Check(menuHas["Nearby quests"] and menuHas["Zone progress"], "the menu has Nearby quests and Zone progress")
	local realZp, zp = QL.ToggleZoneProgress, false
	QL.ToggleZoneProgress = function() zp = true end
	menuHas["Zone progress"].scripts.OnClick(menuHas["Zone progress"])
	Check(zp, "Zone progress opens its window")
	QL.ToggleZoneProgress = realZp
	-- the guide-list layout: the route as a tab with × (put aside) and +, the counter, the stop's rows
	Check(w.close:IsShown(), "a route: × puts it aside")
	Check(w.add:IsShown() and w.head:IsShown(), "the + button and the stop's head")
	Check(w.counter.label.text:find(" / ", 1, true), "the stop counter: " .. tostring(w.counter.label.text))
	Check(w.counter:IsShown() and w.counter.label:IsShown(), "the counter and its text are shown")
	Check(w.counter.rewrite == true, "the counter is written afresh on every refresh")
	Check((w.counter.label.testWidth or 0) > 2 and (w.counter.label.testHeight or 0) > 2,
		"the counter's text has a real size, not 1 x 0: " .. tostring(w.counter.label.testWidth) .. " x " .. tostring(w.counter.label.testHeight))
	Check(w.counter.label.vertex == nil or (w.counter.label.vertex[4] or 1) == 1, "its colour has full alpha")
	Check(w.head.point ~= nil and w.sep1.point ~= nil, "the head and the line are placed")
	local openRow
	for _, row in ipairs(w.steps) do if row:IsShown() then openRow = row; break end end
	Check(openRow and openRow.box.canTick and openRow.box.step == openRow.box.step and not openRow.box:IsShown(), "an open step can be ticked by hand, its box shows only with the mouse on the card")
	Check(openRow.text.text:find(QL.QuestTitle(openRow.questId), 1, true), "the step shows the quest's name: " .. tostring(openRow.text.text))
	do
		local realD = QL.QuestDungeon
		QL.QuestDungeon = function(id) if id == 1 then return { area = 1, name = "Deadmines", kind = "dungeon" } end end
		Check(QL.StepsDungeonTag(1):find("[Dungeon: Deadmines]", 1, true), "a dungeon quest says so: " .. QL.StepsDungeonTag(1))
		Eq(QL.StepsDungeonTag(2), "", "a quest outside has no tag")
		QL.QuestDungeon = realD
	end
	-- a dungeon quest in the list: a violet tag on its task card
	do
		local realD = QL.QuestDungeon
		local qid = openRow.questId
		QL.QuestDungeon = function(id) if id == qid then return { area = 1, name = "Deadmines", kind = "dungeon" } end end
		QL.RefreshSteps()
		local found
		for _, row in ipairs(w.steps) do
			if row:IsShown() and row.questId == qid then
				for _, p in ipairs(row.chips or {}) do
					if p:IsShown() and tostring(p.text.text):find("Deadmines", 1, true) then found = p.text.text end
				end
			end
		end
		Check(found, "a dungeon quest's card has its dungeon tag")
		QL.QuestDungeon = realD
		QL.RefreshSteps()
	end
	Check(w.thens[1] and w.thens[1]:IsShown() and w.thens[1].point ~= nil, "the next stop is a placed row")
	-- a quest's details: the small "i" button and a right click open the quest detail card (again: closes);
	-- a left click turns the arrow
	do
		local errs = #QL.errors
		local id = openRow.questId
		Check(openRow.info:IsShown(), "the step has a details button")
		openRow.info.scripts.OnClick(openRow.info)
		local dw = QL.questDetail
		Check(dw and dw:IsShown(), "the details button opens the detail card: " .. tostring(QL.errors[#QL.errors]))
		Eq(QL.QuestDetailShown(), id, "for that quest")
		Eq(QL.StepsInfoShown(), id, "and the steps window knows it")
		Eq(dw.hero.title.text, QL.QuestTitle(id), "with its name")
		Eq(#QL.errors, errs, "drawn without an error: " .. tostring(QL.errors[#QL.errors]))
		openRow.info.scripts.OnClick(openRow.info)
		Eq(QL.QuestDetailShown(), nil, "the same button again closes it")
		openRow.scripts.OnClick(openRow, "RightButton")
		Eq(QL.QuestDetailShown(), id, "a right click on the quest opens it too")
		-- a right click on the stop's head: the card of its quest
		w.head.scripts.OnClick(w.head, "RightButton")
		Check(QL.QuestDetailShown() ~= nil or w.head.info.questId == id, "a right click on the head opens its quest's card")
		QL.HideQuestDetail()
		-- a left click on a step turns the arrow to it
		local pointed
		local realSet = QL.SetArrowTarget
		QL.SetArrowTarget = function(q) pointed = q end
		openRow.scripts.OnClick(openRow, "LeftButton")
		Eq(pointed, id, "a left click on the quest turns the arrow")
		-- the card's own button does the same
		pointed = nil
		QL.ShowQuestDetail(id)
		dw.arrow.scripts.OnClick(dw.arrow)
		Eq(pointed, id, "Show the arrow on the card turns the arrow")
		QL.SetArrowTarget = realSet
		-- a dungeon quest says so, on the pill
		local realDg = QL.QuestDungeon
		QL.QuestDungeon = function() return { area = 1, name = "Deadmines", kind = "dungeon" } end
		QL.ShowQuestDetail(id)
		local said = false
		for _, pill in ipairs(dw.hero.pills) do
			if pill:IsShown() and tostring(pill.text.text):find("Deadmines", 1, true) and tostring(pill.text.text):find("Dungeon", 1, true) then said = true end
		end
		Check(said, "a dungeon quest says so on its pill")
		-- the pill and the name under the first sentence open that dungeon's page
		local opened, realOpen, realSetting = nil, QL.OpenDungeons, QL.Set
		QL.OpenDungeons = function(area) opened = area end
		Check(dw.hero.dgHit:IsShown() and dw.dgLink and dw.dgLink:IsShown(), "the pill and the name are clickable")
		dw.dgLink.scripts.OnClick(dw.dgLink)
		Eq(opened, 1, "the dungeon's name opens the dungeons page on that dungeon")
		Check(not dw:IsShown(), "and the card steps aside")
		QL.ShowQuestDetail(id)
		opened = nil
		dw.hero.dgHit.scripts.OnClick(dw.hero.dgHit)
		Eq(opened, 1, "the pill opens it too")
		QL.OpenDungeons = realOpen
		QL.ShowQuestDetail(id)
		QL.QuestDungeon = realDg
		Eq(#QL.errors, errs, "drawn with a dungeon without an error: " .. tostring(QL.errors[#QL.errors]))
		QL.HideQuestDetail()
		Eq(QL.QuestDetailShown(), nil, "closed")
	end
	Check(w.thens[1].text.text ~= "" and w.thens[1].text.text ~= nil, "it names the next stop: " .. tostring(w.thens[1].text.text))
	Check(w.pace.text == nil or w.pace.text == "" or w.pace.text:find("estimate", 1, true), "the pace says it is an estimate: " .. tostring(w.pace.text))
	-- the quests of your log the route does not take: "+ Add" on each, "Add all" on the header
	do
		-- a log with quests 2 and 5 (the route) and 3 (not in it)
		local realCtx = QL.Context
		local octx = QL0.TestContext({ log = { [2] = true, [3] = true, [5] = true } })
		QL.Context = function() return octx end
		local outside = {}
		for id in pairs(QL.Context().log or {}) do
			if not QL.RouteStop(id) and not (QL.Context().complete and QL.Context().complete[id]) then outside[#outside + 1] = id end
		end
		Check(#outside > 0, "the test needs a logged quest outside the route")
		QL.DB().stepsOutsideOpen = true
		QL.RefreshSteps()
		Check(w.outRow:IsShown(), "the row of quests outside the route")
		Check(w.outAll:IsShown(), "Add all on it while a route runs")
		local first = w.outs[1]
		Check(first and first:IsShown() and first.add and first.add:IsShown(), "+ Add on the first quest's row")
		Eq(first.add.label.text, "+ Add", "its words")
		local id = first.add.questId
		first.add.scripts.OnClick(first.add)
		Check(QL.RouteStop(id) ~= nil, "a click puts quest " .. tostring(id) .. " into the route")
		for _, row in ipairs(w.nexts) do Check(not (row.add and row.add:IsShown()), "no + Add on other rows") end
		if w.outAll:IsShown() then
			local ids = w.outAll.ids
			w.outAll.scripts.OnClick(w.outAll)
			for _, q in ipairs(ids) do Check(QL.RouteStop(q) ~= nil, "Add all puts quest " .. q .. " in too") end
		end
		QL.RefreshSteps()
		Check(not w.outRow:IsShown(), "nothing left outside: the row goes")
		QL.DB().stepsOutsideOpen = nil
		QL.Context = realCtx
		QL.StopRoute()
		QL.StartRoute({ 5, 2 }, true)
		QL.RefreshSteps()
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
	-- the middle scrolls: rows live in the scroll child, a height set by hand fixes the window's height
	Check(w.scroll ~= nil and w.content ~= nil and w.foot ~= nil, "the window has a scrolling middle and a footer")
	local setH
	local realSetHeight = rawget(w, "SetHeight")
	local inherited = w.SetHeight
	w.SetHeight = function(self, h) setH = h; if inherited then return inherited(self, h) end end
	QL.DB().stepsHeight = 0
	QL.RefreshSteps()
	local autoH = setH
	Check(autoH and autoH > 100, "automatic height follows the content: " .. tostring(autoH))
	QL.DB().stepsHeight = 360
	QL.RefreshSteps()
	Eq(setH, 360, "a height set by hand is the window's height")
	-- the grip's right click gives the height back to the content
	QL.DB().stepsHeight = 340
	w.grip.scripts.OnMouseUp(w.grip, "RightButton")
	Eq(QL.DB().stepsHeight, 0, "right click on the grip: automatic height")
	Eq(setH, autoH, "and the window is as tall as its content again")
	w.SetHeight = realSetHeight
	-- the window's size keeps its top left corner and the side tabs follow
	QL.DB().stepsScale = 100
	QL.ApplyStepsScale()
	QL.DB().stepsScale = 150
	QL.ApplyStepsScale()
	Eq(w.scale, 1.5, "the steps window takes its size setting")
	QL.DB().stepsScale = 100
	QL.ApplyStepsScale()
	Eq(w.scale, 1, "and gives it back")
	QL.StopRoute()
	QL.RefreshSteps()
	Check(w:IsShown(), "no route: the new interface keeps its window (the idle one)")
	Check(not w.skip:IsShown() and w.start:IsShown(), "idle: no Skip, a way to start a guide instead")
end)()

-- quests of your log the route does not take: does each fit the route? (PoleFoto/onizleme-uygunluk.png;
-- someone new to QuestLineage starts with a full log, so this list is where they decide)
;(function()
	local w = rawget(_G, "QuestLineageSteps")
	local realCtx, realFit = QL.Context, QL.RouteFit
	local octx = QL0.TestContext({ log = { [2] = true, [3] = true, [4] = true, [5] = true } })
	QL.Context = function() return octx end
	QL.StopRoute()
	QL.DismissFinishedRoute()
	QL.StartRoute({ 5, 2 }, true)
	-- the fit of each, as the route would judge it (the judging itself: tests/routeinsert.lua)
	local FIT = {
		[3] = { verdict = "bad", extra = 900, reasons = { { kind = "bad", key = "mobs", text = "Creatures: Lv 16 elite (your setting +3)", short = "Creatures Lv 16 elite" },
			{ kind = "warn", key = "way", text = "Way: about +900 yd if added (straight line)", short = "Far off your way" } } },
		[4] = { verdict = "good", extra = 40, reasons = { { kind = "good", key = "level", text = "Level: Lv 1, the same as you", short = "x" },
			{ kind = "good", key = "way", text = "Way: about +40 yd if added (straight line)", short = "On your way" } } },
	}
	QL.RouteFit = function(id) return FIT[id] end
	QL.DB().stepsOutsideOpen = true
	QL.RefreshSteps()
	local rows = {}
	for _, r in ipairs(w.outs) do if r:IsShown() then rows[#rows + 1] = r end end
	Check(#rows >= 2, "both quests outside the route are listed")
	Eq(rows[1].questId, 4, "the one that fits comes first")
	Eq(rows[#rows].questId, 3, "the one that does not, last")
	-- each row: a ring in its colour, the reason under the name
	local g, r = QL.Theme.STATUS.done, QL.Theme.STATUS.closed
	Eq(rows[1].mark.vertex and rows[1].mark.vertex[1], g[1], "green ring for the fit")
	Eq(rows[#rows].mark.vertex and rows[#rows].mark.vertex[1], r[1], "red ring for the misfit")
	Check(rows[1].text.text:find("On your way", 1, true), "its reason: " .. tostring(rows[1].text.text))
	Check(rows[#rows].text.text:find("Creatures Lv 16 elite", 1, true), "the worst reason: " .. tostring(rows[#rows].text.text))
	Check(rows[1].add and rows[1].add:IsShown(), "+ Add on the row")
	-- hovering: the quest and ROUTE FIT
	rows[#rows].scripts.OnEnter(rows[#rows])
	local tip = QL.Tip()
	Check(tip:IsShown(), "a tooltip over the row")
	local all = {}
	for i = 1, tip:NumLines() do all[#all + 1] = tip.lines[i].text or "" end
	local text = table.concat(all, " | ")
	Check(text:find(QL.QuestTitle(3), 1, true), "it names the quest: " .. text)
	Check(text:find("ROUTE FIT", 1, true), "and how it fits: " .. text)
	Check(text:find("Lv 16 elite", 1, true), "with the reasons: " .. text)
	Check(text:find("Does not fit your route", 1, true), "and the verdict: " .. text)
	rows[#rows].scripts.OnLeave(rows[#rows])
	-- Add the ones that fit: only the green one
	Check(w.outFit:IsShown(), "Add the ones that fit")
	Eq(w.outFit.label.text, "Add the ones that fit (1)", "counting the green ones")
	Eq(#w.outFit.ids, 1, "one quest")
	Eq(w.outFit.ids[1], 4, "the green one")
	w.outFit.scripts.OnClick(w.outFit)
	Check(QL.RouteStop(4) ~= nil, "it joined the route")
	Eq(QL.RouteStop(3), nil, "the red one did not")
	-- a row of the pool used again elsewhere carries no tooltip
	QL.DB().stepsOutsideOpen = false
	QL.RefreshSteps()
	Check(not w.outFit:IsShown(), "folded: no Add the ones that fit")
	QL.DB().stepsOutsideOpen = nil
	QL.StopRoute()
	-- the finished card lists the log with the same rows: they carry no route-fit tooltip
	QL.NoteFinishedRoute({ name = "Route 9 · Durotar", completed = { 2 } }, octx)
	QL.RefreshSteps()
	local reused = 0
	for _, row in ipairs(w.outs) do
		if row:IsShown() then reused = reused + 1; Eq(row.tip, nil, "a reused row has no old tooltip") end
	end
	Check(reused > 0, "the card used the rows again")
	QL.DismissFinishedRoute()
	QL.RouteFit, QL.Context = realFit, realCtx
	QL.RefreshSteps()
end)()

-- taking a quest out of the running route (a quest that cannot be done, e.g. "raise your skill to 20")
;(function()
	local w = rawget(_G, "QuestLineageSteps")
	QL.StopRoute()
	QL.DismissFinishedRoute()
	QL.StartRoute({ 5, 2 }, true)
	QL.RefreshSteps()
	Check(w.head.remove:IsShown(), "an x on the stop's head while a route runs")
	local id = w.head.remove.questId
	Check(id ~= nil and QL.RouteHasQuest(id), "it is for a quest of the route: " .. tostring(id))
	local said = {}
	local realPrint = QL.Print
	QL.Print = function(m) said[#said + 1] = tostring(m) end
	w.head.remove.scripts.OnClick(w.head.remove)
	QL.Print = realPrint
	Check(not QL.RouteHasQuest(id), "the quest left the route")
	Check(QL.RouteActive(), "the route goes on with the others")
	Check(table.concat(said, " | "):find("Taken out of the route", 1, true), "it says so: " .. table.concat(said, " | "))
	-- a plan page running this route: the removed quest's stop is done (it no longer waits)
	Check(QL.AdventureStopDone({ steps = { { id = id, stage = "objective" } } }, QL.Context(), true), "its stop on the Plan page counts as done")
	Check(not QL.AdventureStopDone({ steps = { { id = id, stage = "objective" } } }, QL.Context(), false), "(only while the plan runs a route)")
	-- the last one: the route ends
	local left = QL.RouteInfo().order[1]
	Check(QL.StepsRemoveFromRoute(left), "the last quest too")
	Check(not QL.RouteActive(), "no quests left: the route stops")
	Eq(QL.StepsRemoveFromRoute(12345), false, "a quest that is not in a route: nothing to do")
	-- the quests that need it go too, and the message names them
	do
		local realDep, realCtx3 = QL.Dependents, QL.Context
		QL.Dependents = function(q) if q == 5 then return { { 2, "all" } } end return {} end
		local c3 = QL0.TestContext({ level = 10, log = { [5] = true } }) -- 2 is not in the log: it cannot be taken without 5
		QL.Context = function() return c3 end
		QL.StartRoute({ 5, 2 }, true)
		local said2 = {}
		local rp = QL.Print
		QL.Print = function(m) said2[#said2 + 1] = tostring(m) end
		QL.StepsRemoveFromRoute(5)
		QL.Print = rp
		Check(not QL.RouteHasQuest(5) and not QL.RouteHasQuest(2), "the quest that needs it went with it")
		Check(table.concat(said2, " "):find("they need it first", 1, true), "and it says so: " .. table.concat(said2, " | "))
		QL.Dependents, QL.Context = realDep, realCtx3
		QL.StopRoute()
	end
	-- a stop with its steps: they go with the quest
	QL.StartRoute({ 5, 2 }, true, nil, { { id = 5, stage = "objective", stop = 1 }, { id = 2, stage = "objective", stop = 2 } })
	QL.RemoveRouteQuest(5)
	local steps = QL.RouteSteps() or {}
	for _, st in ipairs(steps) do Check(st.id ~= 5, "the removed quest's step is gone from the window's list") end
	QL.StopRoute()
	QL.RefreshSteps()
end)()

-- the Steps window, clearer (PoleFoto/onizleme-adimlar.png): what to do at the stop and how far, a
-- quest to hand in elsewhere with who and where, the bar labelled, the tab without "Route 9 ·", and
-- a card once the route is finished
;(function()
	local w = rawget(_G, "QuestLineageSteps")
	local realCtx = QL.Context
	-- quests 2 and 5 in the route, 3 finished and not in it
	local octx = QL0.TestContext({ log = { [2] = true, [3] = true, [5] = true }, complete = { [3] = true } })
	QL.Context = function() return octx end
	QL.StopRoute()
	QL.DismissFinishedRoute()
	QL.StartRoute({ 5, 2 }, true)
	QL.RefreshSteps()
	-- the tab: the zone, the full name on its tooltip
	Eq(QL.StepsTabTitle("Route 29 · Thousand Needles"), "Thousand Needles", "the number goes from the tab")
	Eq(QL.StepsTabTitle("Rota 3 · Durotar"), "Durotar", "in Turkish too")
	Eq(QL.StepsTabTitle("My own route"), "My own route", "a name without a number stays")
	-- the head's action line
	Eq(QL.StepsActionText({ verb = "turnin", verbCount = 3, dist = 45 }), "Turn in  ·  3 quests  ·  ~" .. QL.FormatDistance(45), "turn in, three quests, the distance")
	Eq(QL.StepsActionText({ verb = "pickup", verbCount = 1 }), "Pick up", "one quest, no place: the verb alone")
	Eq(QL.StepsActionText({}), nil, "nothing left: no line")
	local m = QL.StepModel()
	local stop = m.stops[m.current]
	Check(stop.verb ~= nil, "the current stop knows what to do there")
	Check(w.head.tag:IsShown() and w.head.go:IsShown(), "the stop's tag and its button show")
	Eq(w.action.text, QL.StepsActionText(stop), "with the stop's words")
	-- a click on the head points the arrow at the stop's quest
	local firstOpen
	for _, s in ipairs(stop.steps) do if not s.done then firstOpen = s.id; break end end
	w.head.scripts.OnClick(w.head)
	Eq(QL.ArrowQuest(), firstOpen, "the head's click turns the arrow to the stop")
	-- the footer: the bar says it counts the route's stops
	Check(w.barLabel:IsShown(), "the bar's label")
	Check((w.barLabel.text or ""):find(("%d/%d"):format(m.progress.stopsDone, m.progress.stops), 1, true), "stops done of all: " .. tostring(w.barLabel.text))
	-- the quest to hand in elsewhere: its row, a click turns the arrow there, + Add under the XP
	local row
	for _, r in ipairs(w.todos) do if r:IsShown() and r.questId == 3 then row = r end end
	Check(row ~= nil, "a row for quest 3, to hand in elsewhere")
	Check(row.text.text:find("Hand in elsewhere", 1, true) ~= nil, "its words: " .. tostring(row.text.text))
	local it
	for _, e in ipairs(m.elsewhere) do if e.id == 3 then it = e end end
	if it and (it.who or it.zone) then
		Check(row.text.text:find(it.who or it.zone, 1, true) ~= nil, "who or where on its second line: " .. tostring(row.text.text))
	end
	Check(row.add and row.add:IsShown(), "+ Add on it while a route runs")
	local ap = row.add.point or {}
	Check((ap[#ap] or 0) < 0, "under the first line (not over the XP)")
	row.action()
	Eq(QL.ArrowQuest(), 3, "a click turns the arrow to where it is handed in")
	row.add.scripts.OnClick(row.add)
	Check(QL.RouteStop(3) ~= nil, "+ Add puts it into the route")
	-- the footer: the label above the bar, the bar the full width under it
	local function lastY(f) local p = f.point or {}; return p[#p] or 0 end
	Check(lastY(w.barLabel) > lastY(w.bar), "the bar's label above the bar")
	Check(w.head.dist.point and w.head.dist.point[2] == w.zone, "the distance sits under the zone")
	-- a narrow window: the level band gives way, the zone is not cut
	QL.DB().stepsWidth = 320
	QL.RefreshSteps()
	local natural = QL.Theme.TextWidth(w.title)
	Check((w.title:GetWidth() or 0) >= math.min(natural, 200), "the zone keeps its room on a narrow tab: " .. tostring(w.title:GetWidth()) .. " of " .. natural)
	QL.DB().stepsWidth = nil
	QL.RefreshSteps()
	-- the route finished: the card, its tiles and buttons
	QL.NoteFinishedRoute({ name = "Route 9 · Durotar", completed = { 2, 5 }, startedAt = 1000, startLevel = 9.5 }, octx)
	QL.StopRoute() -- (stopping drops the card: put it back, as a finished route leaves it)
	QL.NoteFinishedRoute({ name = "Route 9 · Durotar", completed = { 2, 5 }, startedAt = 1000, startLevel = 9.5 }, octx)
	local card = QL.FinishedRoute()
	Check(card and card.count == 2, "the card counts the route's quests")
	card.endedAt = 1000 + 84 * 60
	card.endLevel = 11.4
	QL.RefreshSteps()
	local fin = w.fin
	Check(fin.title:IsShown(), "the finished card shows")
	Eq(fin.title.text, "Route complete", "its title")
	Eq(fin.sub.text, "Durotar", "the route's zone under it")
	Eq(fin.tiles[1].value.text, "2", "two quests")
	Eq(fin.tiles[3].value.text, "1 h 24 min", "the time it took")
	Eq(fin.level.text, "Lv 9 → Lv 11 (40%)", "the levels it took you through")
	Check(not w.person:IsShown() and not w.bar:IsShown(), "no stop and no route bar under the card")
	Check(fin.plan:IsShown() and fin.close:IsShown(), "New plan and Close")
	Check(fin.newRoute:IsShown(), "a new route of what is left")
	local ids = fin.newRoute.ids
	Check(#ids > 0, "with the quests left in your log")
	-- the parts are stacked: nothing overlaps
	local function top(f) local p = f.point or {}; return p[#p] or 0 end
	Check(top(fin.tiles[1]) > top(fin.level), "the tiles above the level line")
	Check(top(fin.level) > top(fin.newRoute), "the level line above the buttons")
	Check(top(fin.newRoute) > top(fin.plan), "the new route above New plan / Close")
	Eq(top(fin.plan), top(fin.close), "New plan and Close side by side")
	-- a new route drops the card
	fin.newRoute.scripts.OnClick(fin.newRoute)
	Check(QL.RouteActive(), "the new route runs")
	Eq(QL.FinishedRoute(), nil, "and the card is gone")
	QL.RefreshSteps()
	Check(not fin.title:IsShown(), "the stops come back")
	QL.StopRoute()
	-- Close drops it too
	QL.NoteFinishedRoute({ name = "Route 9 · Durotar", completed = { 2 } }, octx)
	QL.RefreshSteps()
	Check(fin.close:IsShown(), "the card again")
	Eq(fin.tiles[3].value.text, "–", "no start time kept: no duration")
	Check(not fin.level:IsShown(), "no start level kept: no level line")
	fin.close.scripts.OnClick(fin.close)
	Eq(QL.FinishedRoute(), nil, "Close drops the card")
	Check(not fin.title:IsShown(), "and the window is the idle one again")
	-- a route that ends by itself leaves the card
	QL.StartRoute({ 5 }, true)
	octx.done = octx.done or {}
	local realStatus = QL.NodeStatus
	QL.NodeStatus = function(id, c) if id == 5 then return "done" end return realStatus(id, c) end
	QL.Fire("STATE_CHANGED")
	QL.NodeStatus = realStatus
	Check(not QL.RouteActive(), "the route ended")
	Check(QL.FinishedRoute() ~= nil, "it left its card")
	QL.DismissFinishedRoute()
	QL.Context = realCtx
	QL.RefreshSteps()
end)()

-- the window: a flat rail, a Home page
;(function()
	QL.StopRoute()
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
	-- the Home tab's new cards (PoleFoto/onizleme-anasayfa.png): level, log, ready + close by, tiles
	do
		local hp = w.homePage
		local realCtx = QL.Context
		-- a log: 2 and 5 at your level, 3 ready, 4 far above you (level 1 character in the fixture)
		local hctx = QL0.TestContext({ level = 10, log = { [2] = true, [3] = true, [4] = true, [5] = true }, complete = { [3] = true } })
		QL.Context = function() return hctx end
		local realLevel = QL.QuestLevel
		QL.QuestLevel = function(id) if id == 4 then return 20 end if id == 5 then return 2 end if id == 2 or id == 3 then return 10 end return realLevel(id) end
		local sum = QL.HomeLogSummary(hctx)
		Eq(sum.total, 4, "four quests in the log")
		Eq(#sum.ready, 1, "one ready"); Eq(sum.ready[1], 3, "quest 3")
		Eq(#sum.above, 1, "one above your level setting"); Eq(sum.above[1], 4, "quest 4, level 20")
		Eq(#sum.grey, 1, "one grey"); Eq(sum.grey[1], 5, "quest 5, level 2")
		local before = #QL.errors
		QL.DB().homeTab = "home"
		QL.RenderHome()
		Eq(#QL.errors, before, "Home drew without errors: " .. table.concat(QL.errors, " | "))
		Check(hp.lvl:IsShown() and hp.log:IsShown() and hp.ready:IsShown() and hp.near:IsShown(), "the new cards show on the Home tab")
		Eq(hp.lvl.title.text, "Lv 10", "your level")
		Eq(hp.log.title.text, "4 quests in your log", "the log counted")
		local pills = {}
		for _, p in ipairs(hp.log.pills) do if p:IsShown() then pills[#pills + 1] = p.label.text end end
		Eq(table.concat(pills, ","), "ready to hand in,above your level,grey", "a pill per group with quests")
		Eq(hp.ready.kicker.text, "READY TO HAND IN (1)", "ready counted")
		Check(hp.ready.rows[1]:IsShown() and hp.ready.rows[1].id == 3, "quest 3 listed to hand in")
		Check(not hp.ready.rows[2]:IsShown(), "and nothing more")
		Eq(hp.ready.go.label.text, "Hand-in route", "no route: a hand-in route")
		-- the cards are stacked: level, route, log, ready / close by, tiles, each under the last
		local function top(f) local p = f.point or {}; return -(p[#p] or 0) end
		Check(top(hp.lvl) < top(hp.active), "level above the route")
		Check(top(hp.active) + 130 <= top(hp.log), "the route card ends before the log card")
		local lowest = 0
		for _, pl in ipairs(hp.log.pills) do
			if pl:IsShown() then local pp = pl.point or {}; lowest = math.max(lowest, -(pp[#pp] or 0) + 22) end
		end
		Check(top(hp.log) + lowest + 12 <= top(hp.ready), "the log's pills end before the ready card: " .. (top(hp.log) + lowest) .. " / " .. top(hp.ready))
		Check(top(hp.ready) + 168 <= top(hp.tiles[1]), "ready ends before the tiles")
		Check(top(hp.tiles[1]) + 112 <= top(hp.next), "the tiles end before Up next")
		-- side by side on a wide middle, one under the other on a narrow one
		hp.GetWidth = function() return 1500 end
		QL.RenderHome()
		Eq(top(hp.ready), top(hp.near), "a wide page: ready and close by side by side")
		Check(top(hp.tiles[1]) >= top(hp.ready) + 168, "the tiles under them")
		hp.GetWidth = function() return 900 end
		QL.RenderHome()
		Check(top(hp.near) >= top(hp.ready) + 168, "narrow: close by under ready")
		Check(top(hp.tiles[1]) >= top(hp.near) + 168, "and the tiles under both")
		hp.GetWidth = nil
		-- buttons
		hp.ready.go.scripts.OnClick(hp.ready.go)
		Check(QL.RouteActive() and QL.RouteStop(3) ~= nil, "Hand-in route starts a route with the ready quest")
		QL.RenderHome()
		Eq(hp.ready.go.label.text, "Add to your route", "a route runs: add to it instead")
		QL.StopRoute()
		QL.DB().adventureAvailable = true
		hp.log.plan.scripts.OnClick(hp.log.plan)
		Eq(QL.DB().adventureAvailable, false, "Plan from your log: only logged quests")
		Eq(QL.DB().page, "adventure", "on the Plan page")
		QL.DB().adventureAvailable = nil
		QL.ShowPage("home")
		-- a pill's tooltip lists its quests; a click opens the Quests page
		local p = hp.log.pills[1]
		p.scripts.OnEnter(p)
		local tip = QL.Tip()
		local lines = {}
		for i = 1, tip:NumLines() do lines[#lines + 1] = tip.lines[i].text or "" end
		Check(table.concat(lines, " | "):find(QL.QuestTitle(3), 1, true), "the pill's tooltip names quest 3: " .. table.concat(lines, " | "))
		p.scripts.OnLeave(p)
		p.scripts.OnClick(p)
		Eq(QL.DB().page, "quests", "a pill opens the Quests page")
		QL.ShowPage("home")
		-- tiles open their windows
		local opened = {}
		local realGear, realTrainer, realDungeons = QL.ShowGearWindow, QL.ShowTrainerWindow, QL.OpenDungeons
		QL.ShowGearWindow = function() opened.gear = true end
		QL.ShowTrainerWindow = function() opened.trainer = true end
		QL.OpenDungeons = function() opened.dungeons = true end
		for _, tl in ipairs(hp.tiles) do tl.scripts.OnClick(tl) end
		Check(opened.gear and opened.trainer and opened.dungeons, "the three tiles open gear, trainer and dungeons")
		QL.ShowGearWindow, QL.ShowTrainerWindow, QL.OpenDungeons = realGear, realTrainer, realDungeons
		-- other tabs hide the new cards
		QL.DB().homeTab = "browse"
		QL.RenderHome()
		Check(not hp.lvl:IsShown() and not hp.log:IsShown() and not hp.tiles[1]:IsShown(), "Browse: no Home cards")
		QL.DB().homeTab = "home"
		QL.QuestLevel, QL.Context = realLevel, realCtx
		QL.RenderHome()
	end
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
		-- the region you are in tops the panel, the suggestion sits under it; the list says who owns each region
		do
			local realZone, realRace, realSide = QL.PlayerZone, UnitRace, UnitFactionGroup
			QL.PlayerZone = function() return 14, 1411, "Durotar" end
			UnitRace = function() return "Orc", "Orc", 2 end
			UnitFactionGroup = function() return "Horde" end
			hp.pickedArea = nil
			hp.detail.GetHeight = function() return 1000 end
			QL.DB().homeTab, QL.DB().homeCat = "browse", "all"
			QL.RenderHome()
			local cats2 = QL.HomeCategories(QL.Context())
			Check(cats2.byArea[14] ~= nil, "the fixture has quests in Durotar")
			Eq(hp.detail.region.area, 14, "nothing picked: the panel shows the region you are in")
			Eq(hp.detail.hint.text, "Where you are", "and says so")
			Eq(cats2.byArea[14].here, true, "that region knows it is yours")
			local nxt = cats2.byCat.level[1]
			if nxt and nxt.area ~= 14 then
				Check(hp.detail.suggest:IsShown() and hp.detail.suggest.open.region.area == nxt.area, "the suggestion sits under it")
			else
				Check(not hp.detail.suggest:IsShown(), "the suggestion is the region above: no second card")
			end
			-- a short panel has no room for the card
			hp.detail.GetHeight = function() return 400 end
			QL.RenderHome()
			Check(not hp.detail.suggest:IsShown(), "a short panel: no suggestion card")
			hp.detail.GetHeight = function() return 1000 end
			-- the list: each row says who owns the region, your race's own and your side's first
			QL.RenderHome()
			local last, shown = -1, 0
			for _, rw in ipairs(hp.rowsPool) do
				if rw:IsShown() and rw.region then
					shown = shown + 1
					Eq(rw.owner.text, rw.region.ownerText or "", "a row names who the region belongs to")
					Check((rw.region.ownerRank or 2) >= last, "rows run from your own to the other side's")
					last = rw.region.ownerRank or 2
				end
			end
			Check(shown > 0, "the list shows regions")
			Eq(cats2.byCat.all[1].ownerRank, 0, "an Orc: Durotar leads the list")
			-- a pick overrides the region you are in
			hp.pickedArea = 215
			QL.RenderHome()
			if cats2.byArea[215] then Eq(hp.detail.region.area, 215, "a picked region replaces it") end
			hp.pickedArea = nil
			hp.detail.GetHeight = nil
			QL.PlayerZone, UnitRace, UnitFactionGroup = realZone, realRace, realSide
			QL.DB().homeTab, QL.DB().homeCat = "home", "level"
			QL.RenderHome()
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
		Eq(w.zonesTab, nil, "the rail has no Zones button")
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
			QL.ApplyArrowSettings()
			local af = QL.ArrowFrame()
			Check(af and af.modern, "the arrow has its card look")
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
			if QL.settingsWindow and QL.settingsWindow.Hide then QL.settingsWindow:Hide() end
		end
		-- search: the box, the tabs, the results; the creatures' and items' places open over the page
		QL.ShowPage("search")
		local sv = w.searchView
		Check(sv:IsShown(), "the search page shows")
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
		Check(w.lootListView:IsShown() and not w.lootView:IsShown(), "the loot list shows")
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
		Check(cv:IsShown(), "the chain page shows")
		Eq(#cv.tabs, 4, "four tabs")
		Eq(#cv.scopes, 2, "two scopes")
		Eq(w.classTab, nil, "no Class button in the rail")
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
		Check(w.dungeonsView:IsShown(), "the dungeon list shows")
		Eq(#w.dungeonsView.cat.rows, 4, "four categories")
		for _, b in ipairs(w.dungeonsView.cat.rows) do b.scripts.OnClick(b); Eq(QL.DB().dungeonsCat, b.key, "category " .. b.key) end
		local dd = QL.DungeonsPageData(QL.Context(), "dungeon", "")
		Check(dd.counts.dungeon ~= nil and dd.rows ~= nil, "the dungeon data")
		Eq(#QL.DungeonsPageData(QL.Context(), "dungeon", "zzzzqq").rows, 0, "a search that finds nothing")
		QL.DB().dungeonsArea = 99999
		QL.ShowPage("dungeons")
		Check(w.dungeonView:IsShown() and not w.dungeonsView:IsShown(), "an open dungeon is its own page")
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
		Check(w.regionView:IsShown(), "the region page")
		Eq(#w.regionView.tabs, 4, "four tabs")
		for _, t in ipairs(w.regionView.tabs) do t.scripts.OnClick(t); Eq(QL.DB().regionTab, t.tab, "region tab " .. t.tab) end
		QL.DB().regionTab = "open"
		QL.RenderWindow()
		local rd = QL.RegionPageData(QL.Context(), 14, "open")
		Check(rd.counts.open >= 0 and rd.rows ~= nil, "the region's data")
		-- the boxes and the action bar of the "To take" tab (PoleFoto/onizleme-bolge-rota.png)
		do
			local rv = w.regionView
			print("region 14, quests to take: " .. tostring(#rd.rows))
			Check(rv.bar:IsShown(), "the action bar shows on the To take tab")
			Eq(rv.planBtn.enabled, false, "nothing picked: Add to the plan is off")
			if #rd.rows > 0 then
				local first = rv.rows[1]
				Check(first.pick and first.pick:IsShown(), "a box on the card")
				first.pick.scripts.OnClick(first.pick)
				Check(rv.picked[rd.rows[1].id] == true, "a click picks the quest")
				Check(first.pick.tick:IsShown(), "and ticks the box")
				Eq(rv.planBtn.enabled, true, "something picked: Add to the plan is on")
				Check(rv.planBtn.label.text:find("(1)", 1, true), "it counts them: " .. tostring(rv.planBtn.label.text))
				rv.clearBtn.scripts.OnClick(rv.clearBtn)
				Eq(next(rv.picked), nil, "Clear empties the pick")
				rv.fitBtn.scripts.OnClick(rv.fitBtn)
				local fits = QL.RegionFittingIds(rd.rows, QL.Context())
				local n = 0
				for _ in pairs(rv.picked) do n = n + 1 end
				Eq(n, #fits, "Select the fitting ones picks those that fit")
				-- Add to the plan: the Plan page opens with the picked quests' plan
				local realShow, shown = QL.AdventureShowPlan, nil
				QL.AdventureShowPlan = function(plan, label) shown = { plan = plan, label = label }; return true end
				local realBuild, built = QL.BuildGuidePlan, nil
				QL.BuildGuidePlan = function(c, o) built = o; return { stops = { { steps = { { id = rd.rows[1].id, stage = "pickup" } } } }, unplaced = {}, quests = { rd.rows[1].id }, info = {}, total = 0 } end
				rv.picked = { [rd.rows[1].id] = true }
				QL.RenderRegionPage()
				rv.planBtn.scripts.OnClick(rv.planBtn)
				Check(built and built.only[rd.rows[1].id], "the plan is built from the picked quests only")
				Eq(built.area, 14, "of this region")
				Check(shown and shown.label ~= nil, "and shown on the Plan page with the region's name")
				QL.AdventureShowPlan, QL.BuildGuidePlan = realShow, realBuild
				rv.picked = {}
			end
			-- the boxes are for the To take tab only
			QL.DB().regionTab = "later"
			QL.RenderWindow()
			Check(not rv.bar:IsShown(), "no action bar on the other tabs")
			QL.DB().regionTab = "open"
			QL.RenderWindow()
		end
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
	Check(w.questsView:IsShown(), "the quest list shows")
	Eq(#w.questsView.tabs, 5, "five tabs")
	-- a narrow page: the sort buttons go under the tabs instead of over them
	do
		local qv = w.questsView
		-- the labels are measured, never given a width (a width of 0 left them invisible in game)
		local touched = {}
		for _, b in ipairs(qv.tabs) do b.label.SetWidth = function(_, v) touched[#touched + 1] = v end end
		for _, b in ipairs(qv.sorts) do b.label.SetWidth = function(_, v) touched[#touched + 1] = v end end
		QL.LayoutQuestsBar(qv)
		Eq(#touched, 0, "no label got a width")
		for _, b in ipairs(qv.tabs) do b.label.SetWidth = nil end
		for _, b in ipairs(qv.sorts) do b.label.SetWidth = nil end
		Check((qv.tabs[1].label.text or "") ~= "", "the tabs keep their words: " .. tostring(qv.tabs[1].label.text))
		-- T.TextWidth leaves a text that never had a width without one
		local fs = QL.Theme.Text(UIParent, 12)
		fs.GetUnboundedStringWidth = nil
		fs.GetWidth = function() return 0 end
		local set = {}
		fs.SetWidth = function(_, v) set[#set + 1] = v end
		QL.Theme.TextWidth(fs)
		Eq(#set, 0, "TextWidth gives no width to a text that had none")
		local realW = qv.GetWidth
		qv.GetWidth = function() return 900 end
		QL.LayoutQuestsBar(qv)
		Eq(qv.sortsBelow, true, "no room beside the tabs: the sorts on their own row")
		qv.GetWidth = function() return 2400 end
		QL.LayoutQuestsBar(qv)
		Eq(qv.sortsBelow, false, "room enough: beside the tabs")
		qv.GetWidth = realW
	end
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
	Eq(plan.regionTitle, nil, "no regions column on the Plan page")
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
	print("shell: ok")
end)()

-- the look: rounded cards, buttons and tags
;(function()
	local T = QL.Theme
	T.Apply()
	Eq(T.themeId, "modern", "the one look")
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
	print("look: ok")
end)()
