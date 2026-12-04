-- QuestLineage core: the namespace, saved settings, event dispatch and slash commands.
-- Every file starts with `local ADDON, QL = ...` and hangs its functions off QL.
-- Loadable without the WoW client (tests pass a bare table), so every client global is guarded.

local ADDON, QL = ...
QL = QL or {}
QuestLineage = QL

QL.name = ADDON or "QuestLineage"
QL.version = "dev"
do
	local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	if getMeta then
		local ok, v = pcall(getMeta, QL.name, "Version")
		if ok and v then QL.version = v end
	end
end

-- Settings ------------------------------------------------------------------

QL.defaults = {
	lang = "en",          -- "en" or "tr" (tr only takes effect while WoWTR is loaded)
	tooltip = true,       -- chain line on NPC tooltips
	itemTooltip = true,   -- item tooltips name the logged quests that need the item
	bagMarks = true,      -- a quest mark on bag slots holding such an item
	logButton = true,     -- Chain button in the quest log
	detailButton = true,  -- Chain button and warnings on the quest offer window
	hideOther = true,     -- leave out quests this race/class can never take
	minimapButton = true, -- the button on the minimap's rim
	minimapAngle = 215,   -- where on the rim, in degrees
	arrowColorMode = "direction", -- "direction" (by facing), "accent" (the theme's), "custom"
	arrowColor = { 0, 1, 0.149 }, -- the custom colour
	arrowStyle = "classic", -- "theme" (round plate and ring, like the windows) | "classic" (the bare arrow)
	arrowScale = 0.65,       -- the arrow's size
	arrowGlow = true,     -- the soft glow behind it
	arrowShowNext = true,       -- the card says "Then: <next stop>" while a route runs (new interface)
	arrowFadeArrived = true,    -- the arrow fades once you stand at the place
	arrowCombatAlpha = 100,     -- its opacity in combat, percent
	arrowMountAlpha = 100,      -- and on a mount
	dungeonMapAuto = true,    -- the dungeon map window opens when you go into a dungeon (DungeonRoute.lua)
	dungeonRouteToast = true, -- and a card says which route was loaded
	dungeonLocate = true,     -- inside dungeons, work out your place from distances to flight masters (DungeonLocator.lua)
	dungeonLocateMoving = true, -- and also while walking (about once a second)
	mapPaths = false,      -- your own routes: the "My route" panel on the world map
	routeShow = "both",
	routeLineStyle = "arrows", -- the line's look: glow | thin | dashed | dotted | arrows
	routeLineColorMode = "theme", -- theme | custom (routeLineColor, always a new table)
	routeLineOutline = true, -- a dark edge under the route line (reads on light ground)
	routeLineAnimate = true, -- the line's pattern moves towards the next point
	routeLineSpacing = 100, -- per cent: how far apart dashes, dots and arrows are (50-200)
	routeLineWorldAlpha = 100, -- per cent: the line's opacity on the world map (20-100)
	routeLineMinimapAlpha = 100, -- per cent: on the minimap (20-100)
	routeLineMinimapSize = 100, -- per cent: the minimap line's size beside the world map's (50-150)
	arrowCardFolded = false, -- the arrow's card folded to the distance alone (new interface)
	walkPaths = true, -- the route line and the arrow follow the walking path of QuestLineage_Nav (else roads, else straight)
	routeLineWidth = 90, -- per cent: lines, dots and arrows (50-200)   -- the way on the maps: both | minimap | world | icons | none (lines or only icons)
	worldMapPins = true,  -- the Zones tab's picked zone: its quest pins on the world map too
	quickBarLocked = false, -- the "Where?" bar pinned where it stands
	quickBarVertical = false, -- the "Where?" bar laid out as a column
	quickBarScale = 100,  -- the "Where?" bar's size in percent (60-160)
	quickBarGameIcons = true, -- the bar's icons: the game's own (on) or QuestLineage's white ones
	quickBarAlpha = 88,   -- its background opacity in percent (20-100)
	quickBarTips = true,
	quickBarMap = true,
	nearbyOffers = true,
	zoneProgressRange = 13, -- zone progress window: your level +-N on its map and list (30 = every level)
	zoneProgressAuto = true,
	turnInsAuto = true,
	nearbyAbove = 2, -- new quests nearby: up to this many levels above yours (0-10)
	nearbyBelow = 4, -- ... and this many below (0-10)
	nearbyRadius = 250, -- ... and within this many yards (250-3000): the card and the Nearby quests window
	spellsCheck = true, -- after the trainer: list new skills and upgrades, check the action bars (Spells.lua)
	spellsRemind = true, -- at login: what you learned and never put on a bar
	spellsAutoReplace = false, -- put an upgrade in the old rank's slot without asking
	currentPlannerButton = true, -- a "Route planner" button beside the current quest window -- the zone progress window opens on a first visit, and once a quest there is done since -- a card when quests for your level (the route's planning rules) are near and not taken yet   -- a "Where?" click marks the place (and the others nearby) on the world map  -- the tip with the nearest places while hovering an icon
	quickBarTipCount = 3, -- how many places the tip lists (1-5)
	serviceArriveClose = true, -- a "Where?" place reached: say so and take the arrow away (or back to the route)
	quickBarCycle = 10,   -- seconds in which a repeated click moves to the next nearest (3-30)
	quickBarView = "large", -- the "more" panel: large | small | list | table
	quickBarPick = true, -- a click on a category opens a list of its places to choose from (off: the nearest at once, again for the next)
	quickBar = true,      -- the "Where?" quick bar under the arrow
	toasts = true,        -- results and errors as notification cards (off: in the chat)
	theme = "blizzard",   -- the window palette (Theme.lua THEMES); Blizzard (the game's own frames) by default
	fontFace = "inter",   -- the text font: "inter" | "arial" | "friz" | "skurri" (Theme.FONT_FACES)
	distanceUnit = "yd",  -- length unit for distances: "yd" | "m" | "km"
	currentScale = 100,  -- the current quest window's size in percent (60-160)
	cardScale = 100,      -- the quest card's size in percent (60-160)
	currentZoneTab = true, -- the zone and its level band on a tab above the current quest window
	gatherMap = true, -- nearby ore veins and herbs (database spots) on the world map
	gatherMinimap = true, -- ... and on the minimap
	gatherSize = 100, -- the marks' size in percent (50-250)
	gatherRadius = 300, -- "nearby": yards from you (200-2000)
	gatherMining = true, -- ore veins (with Mining)
	gatherHerbs = true, -- herbs (with Herbalism)
	gatherGrey = true, -- also those that no longer raise the skill
	gatherAbove = false, -- also those above the skill
	gatherWithout = false, -- even without the profession
	gearQuests = true, -- quests whose rewards beat your gear get a mark and a line (an estimate)
	ahPanel = true, -- a "For you" panel beside the auction house: scan for gear upgrades
	ahBudget = 50, -- per cent of your money an auction may cost before it is marked over budget
	whatsNewAuto = true,  -- the What's new window opens once after an update (WhatsNew.lua)
	gearWithCharacter = true, -- the gear window opens beside the character window (C) and closes with it
	gearDockX = 55,        -- how far right of the character window it sits, in pixels (-150 to 300)
	gearStyle = "blizzard", -- the gear window's look: "blizzard" (gold-edged dialog) | "theme"
	lootShowAbove = false,  -- the Loot tab: gear above your level shown too (faded)
	lootMinQuality = "2",   -- the Loot tab: lowest quality shown ("0" all, "2" uncommon, "3" rare, "4" epic)
	lootOnlyUpgrades = true, -- the Loot tab: only what beats your gear
	lootOthers = true,      -- the Loot tab: the dungeon's other creatures too
	lootWorld = false,      -- the Loot tab: world drops (items dozens of creatures drop) under their own heading
	flightCard = true,      -- a card under the flight timer while on a taxi (FlightCard.lua)
	flightCardArrival = true, -- its page: quests of the zone you land in
	flightCardSession = true, -- its page: this play session in numbers
	flightCardTips = true,  -- its page: tips about QuestLineage
	flightCardHideUI = true, -- the game's interface fades out while the card is up
	lootLearn = true,       -- remember the gear you loot inside dungeons
	gearTab = "upgrades", -- the gear window's tab: upgrades | auction | equipped
	gearFilter = "all",   -- the gear window's list: all | weapon | armor | jewel
	gearOld = 10, -- the gear window calls an item old this many levels below yours (half: getting old)
	routeForecast = true, -- the level and XP a route / My adventure plan leaves you at (an estimate)
	trainerAlert = true, -- a card after a level up naming the skills the class trainer now has
	trainerArrow = false, -- that level up also points the arrow at the nearest class trainer
	trainerArrowRoute = false, -- ... also while a route runs (the route is kept, off route)
	trainerGuess = true, -- before the trainer was read: a card at even levels (an estimate)
	trainerCost = true, -- the card shows the cost and, when short, your money
	trainerWaiting = true, -- the card counts skills still waiting from earlier levels
	trainerNames = 5, -- skills named on the card (1-10)
	trainerLife = 15, -- seconds the card stays (5-60)
	nextQuestOffer = true, -- a card offering the next quest when the current one is handed in
	travelHints = true,  -- "Getting there": the way to a quest in another zone or on another continent
	travelHearth = true, -- the hearthstone counts as a way when it is ready
	travelArrow = true,  -- the arrow leads through the way's steps (flight master, dock) first
	currentQuest = true,  -- the current quest window
	currentMinimized = false, -- the whole window folded down to its title and progress line
	currentCollapsed = false, -- its objectives folded
	currentLogCollapsed = false, -- the "Quests" list under it folded
	currentLogMax = 8,    -- approximate visible quest rows before scrolling (1-8)
	currentLogFilter = "all", -- which: "all" | "zone" | "class" | "chain" | "route"
	nearbyTarget = true,  -- a card when the creature you target counts for another quest
	nearbyPlates = true,  -- ... when such a creature's nameplate comes into view
	nearbyAreas = true,   -- ... when you walk into another quest's objective area
	nearbyCurrent = true, -- ... and a reminder when you walk into the current quest's own area
	nearbyCooldown = 9,   -- minutes before the same quest's card can come again (1-15)
	logObjectives = true, -- other quests start folded; each row can be expanded
	questsHideChains = true, -- the main window's Quests tab leaves chain quests to the Chains tab
	adventureAvailable = true, -- My adventure also plans quests of your zone not taken yet
	planLevelAbove = 3,  -- route planning: quests at most this many levels above yours (plan and regions)
	planFilter = false, -- My adventure: quests not taken yet only when they are class quests ("class") or part of a chain ("chain"); false = all
	turninWaitArrow = true, -- the arrow alone (no route) also leaves a turn-in for nearer work
	routeTurninWait = 200, -- a turn-in's way counts this many per cent when ordering a route (100 = by distance alone)
	levelWarning = true, -- the quest offer window warns when the quest is above planLevelAbove
	planGrey = false,    -- route planning: also suggest grey (low-level) quests not taken yet
	planQuests = 5,      -- route planning: quests in one My adventure plan
	planRadius = 1250,   -- route planning: look for quests within this many yards
	currentLocked = false, -- the current quest window pinned in place (its lock button)
	creatureSearch = true, -- creatures by name on the Search tab and /ql find (a name list in the index)
	hideGameTracker = true, -- hide the game's own quest tracker (QuestLineage's window replaces it)
	questAreas = false,   -- the current quest's objective areas as circles (off: the quest icons show the spawns)
	yieldToQuestie = true, -- with Questie loaded, its map icons are used and QuestLineage's own stay off (Details.lua)
	mapQuestIcons = false, -- quest icons on the world map: objectives at every spawn, ! and ? (QuestIcons.lua)
	minimapQuestIcons = true, -- the same on the minimap, the nearest
	mapQuestGivers = true, -- the ! of quests to take on the shown map
	mapObjectiveSpawns = true, -- an icon at every spawn of what your quests ask
	questAreasOthers = false, -- the other logged quests' areas too (soft, one colour per quest)
	hideGameAreas = false, -- hide the game's own (blue) quest area on the minimap
	questActions = true, -- the quest tools panel: the current quest's item buttons and creatures to target
	questActionsCollapsed = false, -- that panel folded down to its header
	currentLogZoneSort = "distance", -- order of the zone headings after yours: distance | name
	bagMarksLater = true, -- a soft blue bag mark on items a quest you will take asks for (Items.lua)
	newUI = false,        -- the new Steps window in place of the quest window while a route runs (Steps.lua); off while it is built
	itemSaleWarning = true, -- a card when you sell an item a quest of yours (or a coming one) needs (Items.lua)
	questieIcons = true,   -- the zone map in the window also draws the icons Questie has on that map (Details.lua QuestieIcons)
	followQuestie = true, -- with Questie ready, a quest not on its list of available quests is not offered either (Details.lua QuestieAvailable)
	seasonalQuests = false, -- holiday quests (Midsummer ...) count as available: the database lists them all year
	currentSection = true, -- the "Do now" part of the current quest window; off = the quest list alone
	currentGuide = false, -- the "Do now" block under the objectives: also here, next, Postpone | Plan
	currentLogZones = true, -- the quest list under zone headings (not on the Route filter), each head folds
	currentLogStyle = "cards", -- the quest list's look: cards | simple (titles and objective lines, as the game's tracker)
	panelBorders = true, -- borders on the quest window, its tabs and the quest tools (Theme.lua T.SkinPanel)
	currentAlpha = 100,    -- the current quest window's background opacity in percent (0-100)
	questCard = true,     -- QuestLineage's quest card when an NPC offers a quest
	questCardStory = true, -- its story section open
	hideGameQuestFrame = true, -- the game's quest window kept out of sight while the card shows (QuestLineage's windows by default)
	acceptShow = "card", -- on a quest you accept: "card" (a card about it) | "window" (the main window) | "none"
	acceptedCurrent = true, -- a quest you accept becomes the current quest (the arrow turns to it)
	worldMapLegendOpen = false, -- the key's card kept open (a click on its tab); else it opens on hover
	worldMapLegend = true, -- a key on the world map: what each QuestLineage mark means (ZoneMap.lua)
	patrolPaths = true,   -- the way a wandering quest NPC walks, dashed on both maps (QuestAreas.lua)
	areaIcons = true,    -- an icon in the middle of each objective area (what it asks: slay, loot, use, talk)
	plateIcon = "item",  -- the nameplate badge: item (a dropper shows the item it drops, else what it is for) | kind | mark (!)
	acceptedAsk = true,  -- ask first ("Show the way to this quest?")
	voiceAutoplay = false, -- the quest card starts WoWTR Voices' Turkish reading by itself
	corpseRoute = true,   -- while dead: a path to the corpse on the minimap and world map, and the arrow
	nameplates = true,    -- quest badges and counters on objective creatures' nameplates
	plateSide = "left",   -- where the badge sits: "left" | "right" | "top"
	plateColorMode = "difficulty", -- "status" (current quest green, others amber) | "accent" | "difficulty" | "custom"
	plateColor = { 0.984, 0.749, 0.141 }, -- the custom colour
	plateScale = 1,
	plateOffsetX = -5,     -- the badge nudged left (-) or right (+), in pixels
	plateCount = true,    -- the "3/8" counter beside the badge
	plateDroppers = true, -- also creatures that drop an item an objective collects
}

-- SavedVariables can be missing on a cold start: always go through DB().
function QL.DB()
	if type(QuestLineageDB) ~= "table" then QuestLineageDB = {} end
	local db = QuestLineageDB
	for k, v in pairs(QL.defaults) do
		if db[k] == nil then db[k] = v end
	end
	return db
end

function QL.Set(key, value)
	QL.DB()[key] = value
	QL.Fire("SETTING_CHANGED", key, value)
end

-- Internal messages ---------------------------------------------------------

QL.handlers = {}

function QL.On(message, fn)
	local list = QL.handlers[message]
	if not list then list = {}; QL.handlers[message] = list end
	list[#list + 1] = fn
end

function QL.Fire(message, ...)
	local list = QL.handlers[message]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok then QL.Debug(message .. ": " .. tostring(err)) end
	end
end

-- Game events: QL.Event(name, fn) registers on one shared frame.
QL.events = {}
local eventFrame = CreateFrame and CreateFrame("Frame")

function QL.Event(event, fn)
	local list = QL.events[event]
	if not list then
		list = {}
		QL.events[event] = list
		if eventFrame then pcall(eventFrame.RegisterEvent, eventFrame, event) end
	end
	list[#list + 1] = fn
end

if eventFrame then
	eventFrame:SetScript("OnEvent", function(_, event, ...)
		local list = QL.events[event]
		if not list then return end
		for i = 1, #list do
			local ok, err = pcall(list[i], event, ...)
			if not ok then QL.Debug(event .. ": " .. tostring(err)) end
		end
	end)
end

-- Output --------------------------------------------------------------------

local PREFIX = "|cff7fd3ffQuestLineage|r: "

-- Chat: always the chat frame (answers to slash commands, the player typed them there).
function QL.Chat(msg)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
	else
		print("QuestLineage: " .. tostring(msg))
	end
end

-- Print: results and errors. A notification card (Toast.lua) while the setting toasts is on,
-- else the chat. kind: "info" (default) | "success" | "warn" | "error".
function QL.Print(msg, kind)
	if QL.DB().toasts ~= false and QL.Toast then
		local ok = pcall(QL.Toast, tostring(msg), kind)
		if ok then return end
	end
	QL.Chat(msg)
end

QL.errors = {}
function QL.Debug(msg)
	local e = QL.errors
	if #e < 50 then e[#e + 1] = tostring(msg) end
end

-- The game blocked an action QuestLineage may not take ("blocked from an action only available to the
-- Blizzard UI"): ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN name the function. It is kept with what
-- was going on then (combat, a dungeon, the dungeon locator measuring), so /ql errors says which it was.
QL.blocked = {}
-- the last things QuestLineage did to the game's own frames or protected calls, for that report
local traces = {}
function QL.Trace(what)
	traces[#traces + 1] = { t = GetTime and GetTime() or 0, what = what }
	if #traces > 12 then table.remove(traces, 1) end
end
function QL.TraceText(n)
	local now = GetTime and GetTime() or 0
	local out = {}
	for i = #traces, math.max(1, #traces - (n or 6) + 1), -1 do
		out[#out + 1] = ("%s %.1fs ago"):format(traces[i].what, now - traces[i].t)
	end
	return #out > 0 and table.concat(out, "; ") or "nothing traced"
end
for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
	QL.Event(ev, function(event, addon, fn)
		if addon ~= "QuestLineage" then return end
		local when = {}
		if InCombatLockdown and InCombatLockdown() then when[#when + 1] = "in combat" end
		if QL.PlayerDungeon and QL.PlayerDungeon() then when[#when + 1] = "in a dungeon" end
		if QL.Locator and QL.Locator.Busy and QL.Locator:Busy() then when[#when + 1] = "dungeon locator measuring" end
		if QL.DungeonLocatorWanted and QL.DungeonLocatorWanted() then when[#when + 1] = "dungeon map open" end
		-- the quest card standing in for the game's quest window (QuestCard.lua), which it moves out of sight
		local qc = rawget(_G, "QuestLineageQuestCard")
		if qc and qc.IsShown and qc:IsShown() then when[#when + 1] = "quest card " .. tostring(qc.mode) end
		if QL.gameQuestFrameHidden then when[#when + 1] = "game quest window moved out of sight" end
		local msg = ("%s: %s (%s) | last: %s"):format(event, tostring(fn), #when > 0 and table.concat(when, ", ") or "nothing special", QL.TraceText(6))
		QL.blocked[#QL.blocked + 1] = msg
		QL.Debug(msg)
	end)
end

-- Slash commands ------------------------------------------------------------

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function QL.Command(msg)
	local L = QL.L
	msg = trim(msg)
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd and cmd:lower() or ""
	if cmd == "" then
		if QL.ToggleWindow then QL.ToggleWindow() end
	elseif cmd == "status" then
		QL.PrintStatus()
	elseif cmd == "options" or cmd == "config" or cmd == "ayarlar" then
		if QL.ToggleOptions then QL.ToggleOptions() elseif QL.OpenOptions then QL.OpenOptions() end
	elseif cmd == "lang" then
		local lang = rest:lower()
		if lang ~= "en" and lang ~= "tr" then
			QL.Chat(L("Usage: /ql lang en|tr"))
		else
			QL.Set("lang", lang)
			if lang == "tr" and not QL.HasWoWTR() then
				QL.Chat(L("Turkish needs WoWTR; showing English until it is loaded."))
			end
		end
	elseif cmd == "errors" then
		if #QL.errors == 0 then QL.Chat(L("No errors.")) end
		for _, e in ipairs(QL.errors) do QL.Chat(e) end
	elseif cmd == "arrow" then
		if QL.ArrowDebug then
			QL.ArrowDebug(rest)
		else
			QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart)."))
		end
	elseif cmd == "route" or cmd == "rota" then
			if QL.RouteDebug then QL.RouteDebug() end
		elseif cmd == "hedef" or cmd == "objectives" then
		if QL.ObjectiveDebug then QL.ObjectiveDebug(rest) end
	elseif cmd == "skill" or cmd == "meslek" then
		if QL.SkillDebug then QL.SkillDebug(rest) end
	elseif cmd == "kart" or cmd == "card" then
		if QL.CardDebug then QL.CardDebug() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "map" or cmd == "harita" then
		if QL.ZoneMapDebug then QL.ZoneMapDebug(rest) else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "dungeon" or cmd == "zindan" then
		if QL.DungeonDebug then QL.DungeonDebug(rest) end
	elseif cmd == "bul" or cmd == "find" then
		if QL.FindCreatures then QL.FindCreatures(rest) end
	elseif cmd == "plate" or cmd == "plaka" then
		if QL.PlateDebug then QL.PlateDebug() end
	elseif cmd == "travel" or cmd == "yol" then
		if QL.TripDebug then QL.TripDebug(rest) else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "reroute" or cmd == "yenidenhesapla" then
		if QL.RecalculateRoute then QL.RecalculateRoute() end
	elseif cmd == "nearby" or cmd == "yakin" or cmd == "yakın" then
		-- look around now, as if told about nothing yet this session: the card, as when you walk (a
		-- click on it opens the window; with toasts off the card is only a chat line, so the window opens)
		if QL.ResetNearbyOffers then QL.ResetNearbyOffers() end
		local list = QL.CheckNearbyOffers and QL.CheckNearbyOffers(true)
		if list and #list > 0 then
			if QL.DB().toasts == false and QL.ShowQuestPreview then QL.ShowQuestPreview(list) end
		else
			QL.Chat(L("No quests to take around you right now (your level limit and the plan's search radius apply; not in combat or on a taxi)."))
		end
	elseif cmd == "line" or cmd == "cizgi" or cmd == "çizgi" then
		if QL.RouteLineDebug then QL.RouteLineDebug() end
	elseif cmd == "road" then
		if QL.RoadDebug then QL.RoadDebug() end
	elseif cmd == "walk" or cmd == "yuru" or cmd == "yürü" then
		if QL.WalkDebug then QL.WalkDebug() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "actions" or cmd == "eylem" then
		if QL.QuestActionsDebug then QL.QuestActionsDebug() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "maden" or cmd == "ore" or cmd == "mining" then
		if QL.GatherDebug then QL.GatherDebug(rest) end
	elseif cmd == "ot" or cmd == "herb" or cmd == "herbs" then
		if QL.GatherDebug then QL.GatherDebug("herb") end
	elseif cmd == "trainer" or cmd == "egitmen" then
		if QL.TrainerDebug then QL.TrainerDebug() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "ah" or cmd == "auction" or cmd == "mezat" then
		if not QL.AuctionDebug then QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart)."))
		elseif rest == "test" then QL.AuctionDebug()
		elseif rest == "scan" or rest == "tara" then QL.StartAuctionScan()
		else QL.ShowAuctionPanel(); QL.AuctionDebug() end
	elseif cmd == "zone" or cmd == "bolge" or cmd == "bölge" then
		if QL.ToggleZoneProgress then QL.ToggleZoneProgress() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "yenilikler" or cmd == "news" or cmd == "whatsnew" then
		if QL.ShowWhatsNew then QL.ShowWhatsNew() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "serit" or cmd == "şerit" or cmd == "flightstrip" then
		if QL.FlightTimerTest then QL.FlightTimerTest() end
	elseif cmd == "ucus" or cmd == "uçuş" or cmd == "flight" then
		if QL.FlightCardTest then QL.FlightCardTest(rest) else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "tour" or cmd == "tur" then
		if QL.StartTour then QL.StartTour() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "steps" or cmd == "adim" or cmd == "adım" then
		if QL.StepsDebug then QL.StepsDebug() else QL.Chat("QuestLineage: Steps.lua is not loaded: quit the game fully and start it again (a new file needs a restart, /reload is not enough).") end
	elseif cmd == "bag" or cmd == "canta" or cmd == "çanta" then
		if QL.BagDebug then QL.BagDebug() end
	elseif cmd == "item" or cmd == "esya" or cmd == "eşya" then
		if QL.ItemDebug then QL.ItemDebug(rest) end
	elseif cmd == "questie" then
		if QL.QuestieDebug then QL.QuestieDebug(rest) end
	elseif cmd == "isaret" or cmd == "işaret" or cmd == "mark" then
		local id = tonumber(rest)
		if not id then
			local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
			local ok, v = false, nil
			if type(f) == "function" then ok, v = pcall(f, "Questie") end
			QL.Chat(("QuestLineage: Questie table %s · addon list %s · map icons left to Questie: %s"):format(
				type(rawget(_G, "Questie")), tostring(ok and v), tostring(QL.LeaveMapsToQuestie and QL.LeaveMapsToQuestie())))
			QL.Chat("QuestLineage: /ql isaret <quest id>")
		else
			QL.Chat(("QuestLineage: %s (%d) · specialFlags %s · repeatable %s"):format(tostring(QL.QuestTitle(id)), id,
				tostring(QL.Q(id, "specialFlags")), tostring(QL.QuestRepeatable and QL.QuestRepeatable(id))))
		end
	elseif cmd == "devriye" or cmd == "patrol" then
		if QL.PatrolDebug then QL.PatrolDebug(rest) end
	elseif cmd == "quests" or cmd == "gorevler" or cmd == "görevler" then
		if QL.ToggleMyQuests then QL.ToggleMyQuests() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "spells" or cmd == "yetenek" or cmd == "yetenekler" then
		if not QL.ToggleSpells then QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart)."))
		elseif rest == "test" then QL.SpellsTest()
		elseif rest == "demo" then QL.SpellsDemo()
		else QL.ToggleSpells() end
	elseif cmd == "handin" or cmd == "teslim" then
		if QL.ToggleTurnIns then QL.ToggleTurnIns() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "routes" or cmd == "rotalar" then
		if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end
	elseif cmd == "gear" or cmd == "ekipman" then
		if rest == "test" and QL.GearWindowTest then QL.GearWindowTest()
		elseif QL.ShowGearWindow then QL.ShowGearWindow() else QL.Chat(L("The arrow is not loaded: quit the game fully and start it again (new files need a restart).")) end
	elseif cmd == "npc" then
		if QL.NpcDebug then QL.NpcDebug(rest) end
	elseif cmd == "here" or cmd == "burasi" then
		local map, x, y
		if QL.PlayerPosition then map, x, y = QL.PlayerPosition() end
		if map and x then
			QL.Chat(("map = %d (%s), x = %.3f, y = %.3f"):format(map, tostring(QL.MapName and QL.MapName(map) or "?"), x, y))
		else
			QL.Chat(L("Your position is not known here."))
		end
	elseif cmd == "help" then
		QL.Chat("/ql  " .. L("open or close the chain window"))
		QL.Chat("/ql <id|name>  " .. L("show the chain of a quest"))
		QL.Chat("/ql find <name>  " .. L("where a creature stands, on the map (e.g. /ql find boar)"))
		QL.Chat("/ql plate  " .. L("why the target has a quest badge on its nameplate, or not"))
		QL.Chat("/ql status  " .. L("database and language status"))
		QL.Chat("/ql arrow [id]  " .. L("arrow status, or point it at a quest"))
		QL.Chat("/ql lang en|tr  " .. L("interface language"))
		QL.Chat("/ql kart  " .. L("what the open quest card holds"))
		QL.Chat("/ql hedef [id]  " .. L("where a quest's objectives come from"))
		QL.Chat("/ql skill [id]  " .. L("what profession a quest needs, and what you have"))
		QL.Chat("/ql map [area]  " .. L("what the client gives for a zone's map picture"))
		QL.Chat("/ql dungeon [area]  " .. L("what the database gives for a dungeon: entrances and quests"))
		QL.Chat("/ql dungeon test  " .. L("inside a dungeon: position, floors, map art and the database's creatures"))
		QL.Chat("/ql dungeon map  " .. L("the dungeon map window with your route"))
		QL.Chat("/ql dungeon map test  " .. L("what the Dungeons tab's map and the map window each drew"))
		QL.Chat("/ql travel [id]  " .. L("how to get to a quest in another zone or on another continent"))
		QL.Chat("/ql here  " .. L("where you stand: map id and coordinates"))
		QL.Chat("/ql actions  " .. L("why the quest item and target panel shows what it shows"))
		QL.Chat("/ql maden | ot  " .. L("check which ore veins / herbs the database knows, and how many in your zone"))
		QL.Chat("/ql trainer  " .. L("the skills your class trainer has for you, as read at its window"))
		QL.Chat("/ql reroute  " .. L("the running route in its shortest order from here"))
		QL.Chat("/ql nearby  " .. L("quests to take around you, now"))
		QL.Chat("/ql line  " .. L("why the route line shows on the maps, or not"))
		QL.Chat("/ql zone  " .. L("how much of your zone you have done"))
		QL.Chat("/ql tour  " .. L("a short tour of QuestLineage"))
		QL.Chat("/ql ucus [area]  " .. L("the flight card without flying (again: as if you landed)"))
		QL.Chat("/ql news  " .. L("what is new in this version (also /ql yenilikler)"))
		QL.Chat("/ql quests  " .. L("all the quests in your log, in a window of their own"))
		QL.Chat("/ql devriye [npc]  " .. L("what the quest database knows of a creature's patrol (the target's)"))
		QL.Chat("/ql isaret <id>  " .. L("whether the quest database calls a quest repeatable (its ! and ? blue)"))
		QL.Chat("/ql routes  " .. L("your routes: the running one and up to 9 waiting"))
		QL.Chat("/ql gear  " .. L("your gear against your level, and quest rewards that replace it"))
		QL.Chat("/ql ah [scan|test]  " .. L("gear upgrades at the auction house (open it first)"))
		QL.Chat("/ql options  " .. L("settings"))
	else
		if QL.Open then QL.Open(msg) end
	end
end

function QL.PrintStatus()
	local L = QL.L
	local state, reason = QL.DataStatus()
	QL.Chat(L("QuestieDB: ") .. state .. (reason and (" (" .. tostring(reason) .. ")") or ""))
	QL.Chat(L("Chain index: ") .. (QL.IndexReady() and L("ready") or L("building")))
	QL.Chat(L("WoWTR: ") .. (QL.HasWoWTR() and L("loaded") or L("not loaded")) .. " · " .. L("language: ") .. (QL.UseTurkish() and "tr" or "en"))
	QL.Chat(L("Version: ") .. QL.version .. (#QL.errors > 0 and (" · " .. #QL.errors .. L(" errors (/ql errors)")) or ""))
end

if SlashCmdList then
	SLASH_QUESTLINEAGE1 = "/questlineage"
	SLASH_QUESTLINEAGE2 = "/lineage"
	SLASH_QUESTLINEAGE3 = "/ql"
	SlashCmdList.QUESTLINEAGE = function(msg) QL.Command(msg) end
end

-- Saved keys of removed features (the flight timer, removed in 0.1.1), dropped at login.
local RETIRED = { "flightTimer", "flightPoint", "flightTimes", "flightRates", "mapRoute", "minimapRoute", "openOnAccept" }

-- The two old route switches (world map, minimap) become one choice, once.
function QL.MigrateRouteShow(db)
	if db.routeShow ~= nil then return end
	local world, mini = db.mapRoute ~= false, db.minimapRoute ~= false
	if db.mapRoute == nil and db.minimapRoute == nil then return end
	db.routeShow = (world and mini) and "both" or (world and "world") or (mini and "minimap") or "none"
end

-- The old "open the main window on a quest you accept" switch (openOnAccept) became acceptShow:
-- those who had it on wanted to see the quest; they get the card (the window opened on its last
-- page, often My adventure).
function QL.MigrateAcceptShow(db)
	if db.openOnAccept == true and db.acceptShow == nil then db.acceptShow = "card" end
end

QL.Event("PLAYER_LOGIN", function()
	local db = QL.DB()
	QL.MigrateRouteShow(db)
	QL.MigrateAcceptShow(db)
	for _, k in ipairs(RETIRED) do db[k] = nil end
	QL.Fire("LOGIN")
end)
