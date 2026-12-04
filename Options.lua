-- Settings page: in the game's Settings > AddOns list when the client has the Settings API,
-- else in the old Interface Options. `/ql options` opens it.
--
-- A menu on the left, one page on the right (scrolling when long; the game's settings window does
-- not scroll a canvas by itself). Each page is grouped under small headings; every setting has a
-- grey line saying what it does; a setting that depends on another is indented and dimmed while
-- the other is off. The page last shown is remembered (optionsPage).
--   General          language, notifications, the minimap button, quest lists
--   Quest tracking   the current quest window, the quest card at NPCs, tooltips, the quest log
--   Maps             quest areas, the world map route, the way to your corpse
--   Arrow            colour (by direction / the theme's / my own, from the game's colour picker),
--                    size, glow, the "Where?" bar, position reset; while the settings are open
--                    the arrow shows a turning preview (QL.ArrowPreview)
--   Nameplates       on/off, position, colour, size, shift, the counter, item droppers
-- Frame names stay stable for tests: QuestLineageOption<n> (n in ROWS order, 1 = language),
-- QuestLineageArrow*, QuestLineagePlate*, QuestLineageOptionsPage<n> (menu buttons).

local _, QL = ...

local function L(s) return QL.L(s) end

local NAV_W, CONTENT_W = 176, 670 -- CONTENT_W follows the window's width (resizeContent)
local modern = false -- the new interface (setting newUI, read when the window is built): rounded cards, switches on the right
local function Btn(parent, w, h) return (modern and QL.Theme.ModernButton or QL.Theme.Button)(parent, w, h) end
local SLIDER_W = 320
local MEDIA = "Interface/AddOns/QuestLineage/Media/"

local panel, root, category
local checks = {}
local arrowUI, plateUI, fontUI, unitUI, barUI, themeUI = {}, {}, {}, {}, {}, {}
local buildThemeBlock -- forward: the General page's theme group
local buildSearch
local gearUI = {} -- the Gear page's buttons (built by buildGearExtras, labelled by refresh)
local dungeonUI = {} -- the Dungeons page's note and button
local lineUI = {} -- the route line preview and its colour swatch (Route page)
local buildLinePreview -- forward: the route line preview row
local tourUI = {} -- the General page's "Start the tour" button
local newsUI = {} -- and its "What's new" button (WhatsNew.lua)
local buildUnitBlock -- forward: defined with the page builders, used by build()
local pages, navButtons = {}, {}
-- the search index: every text, heading and switch drawn on a page, with its page and group
-- (filled while the pages are built; entryOf[frame] finds a frame's entry)
local searchIndex, entryOf = {}, {}
local buildingPage, buildingGroup
local function indexEntry(e)
	if not buildingPage then return nil end
	e.page, e.group = buildingPage, buildingGroup
	searchIndex[#searchIndex + 1] = e
	if e.frame then entryOf[e.frame] = e end
	return e
end
local texts = {} -- { fontString, englishText, size, bold } re-labelled on refresh

-- Flow layout. Pages are built top to bottom at planned heights (y), but a wrapped description may
-- need more room than planned (long Turkish notes did, and ran over the next setting). Every placed
-- part is kept with its planned y (place / track); relayout() measures the texts and pushes what
-- lies below them down by what they overflow. It runs on every refresh (language changes rewrite the
-- texts), when a page shows and when the window is resized.
--   QL.FlowLayout(entries, measure) -> new y per entry (in the entries' order), extra height
--     entries = { {y = planned y (negative, down)}, ... }; measure(entry) -> the height it needs, or
--     nil for a part that only moves. Parts at the same y form a row and move together; a text's
--     room is the gap to the next lower row.
function QL.FlowLayout(entries, measure)
	local idx = {}
	for i = 1, #entries do idx[i] = i end
	table.sort(idx, function(a, b)
		local ya, yb = entries[a].y, entries[b].y
		if ya ~= yb then return ya > yb end
		return a < b
	end)
	local out, shift, i = {}, 0, 1
	while i <= #idx do
		local y = entries[idx[i]].y
		local j = i
		while j <= #idx and entries[idx[j]].y == y do j = j + 1 end
		local nextY = idx[j] and entries[idx[j]].y
		local over = 0
		for k = i, j - 1 do
			local e = entries[idx[k]]
			out[idx[k]] = y - shift
			local h = measure and measure(e)
			if type(h) == "number" and nextY then
				local room = y - nextY
				if h > room then over = math.max(over, h - room) end
			end
		end
		shift = shift + over
		i = j
	end
	return out, shift
end

local flows = {} -- [page] = { entry, ..., byFrame = { [frame] = entry } }
local function flowOf(page)
	local list = flows[page]
	if not list then list = { byFrame = {} }; flows[page] = list end
	return list
end

-- a part that moves with the flow: set(y) puts it at the y it gets
local function track(y, set, measure)
	if not root then return end
	local list = flowOf(root)
	list[#list + 1] = { y = y, set = set, measure = measure }
end

-- a frame placed at (x, y) on the page (its TOPLEFT; other anchors it has stay); placing it again
-- moves its planned place
local function place(frame, x, y, measure)
	local page = root
	frame:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
	local list = flowOf(page)
	local e = list.byFrame[frame]
	if e then e.x, e.y = x, y; if measure then e.measure = measure end; return end
	e = { x = x, y = y, measure = measure }
	e.set = function(ny) frame:SetPoint("TOPLEFT", page, "TOPLEFT", e.x, ny) end
	list[#list + 1] = e
	list.byFrame[frame] = e
end

local function relayout(page)
	local list = page and flows[page]
	if not list then return end
	local ys, extra = QL.FlowLayout(list, function(e) return e.measure and e.measure() end)
	for i, e in ipairs(list) do e.set(ys[i]) end
	page.contentHeight = (page.baseHeight or 400) + extra
	page:SetHeight(page.contentHeight)
	if panel and panel.scroll and page:IsShown() then panel.scroll:SetContentHeight(page.contentHeight) end
end

-- Plain settings: one check with its description. parent = the setting it depends on.
local ROWS = {
	{ key = "lang", lang = true, page = "general", group = "Language",
		label = "Use Turkish (needs WoWTR)", note = "Quest titles, objectives and the interface in Turkish, from WoWTR." },
	{ key = "toasts", page = "general", group = "Notifications and buttons",
		label = "Messages in a notification window", note = "Off: results and errors go to the chat instead." },
	{ key = "minimapButton", page = "general", group = "Notifications and buttons",
		label = "Button on the minimap", note = "Click: open QuestLineage. Shift-click: show or hide the \"Where?\" bar." },
	{ key = "hideOther", page = "general", group = "Quest lists",
		label = "Hide quests your race or class can never take", note = "Keeps chains and lists to what this character can do." },

	{ key = "currentQuest", page = "tracking", group = "Current quest window",
		label = "Current quest window", note = "The quest you are on with its objectives, and every other quest in your log under it." },
	{ key = "hideGameTracker", page = "tracking", group = "Current quest window",
		label = "Hide the game's own quest tracker", note = "Use QuestLineage's window instead of the game's list (applied after combat)." },
	{ key = "questCard", page = "npc", group = "At the NPC",
		label = "Quest card at NPCs", note = "QuestLineage's own window for quests: the NPC's quest list, offers with Accept and Decline, hand-ins with rewards." },
	{ key = "hideGameQuestFrame", parent = "questCard", page = "npc", group = "At the NPC",
		label = "Hide the game's quest window while the card is open", note = "Only the card shows (also for the NPC's quest list and hand-ins); closing it ends the conversation." },
	{ key = "acceptShow", page = "npc", group = "At the NPC",
		label = "When I accept a quest", choice = {
			{ value = "card", label = "A card about the quest" },
			{ value = "window", label = "The QuestLineage window" },
			{ value = "none", label = "Nothing" },
		}, note = "The card names the quest, its objective, XP and where it stands on your route; a click shows its details. The window opens on the page it was last on." },
	{ key = "detailButton", page = "npc", group = "At the NPC", parentOff = "questCard",
		label = "Chain button and warnings under the game's quest window", note = "Used when the quest card is off." },
	{ key = "tooltip", page = "npc", group = "Tooltips and the quest log",
		label = "Chain line on NPC tooltips", note = "Hovering a quest giver shows where its quest stands in a chain." },
	{ key = "logButton", page = "npc", group = "Tooltips and the quest log",
		label = "Chain button in the quest log", note = "Opens the selected quest's chain." },

	{ key = "questAreas", questieOff = true, page = "maps", group = "Quests",
		label = "The current quest's areas as circles too", note = "Soft rings round where the objectives are, on the minimap and world map, besides the quest icons. Hover one for the quest." },
	{ key = "hideGameAreas", page = "maps", group = "Quests",
		label = "Hide the game's blue quest area on the minimap", note = "Leaves only QuestLineage's rings." },
	{ key = "routeShow", page = "route", group = "On the maps",
		label = "How the way shows on the maps", choice = {
			{ value = "both", label = "Line on both maps" },
			{ value = "minimap", label = "Line on the minimap only (world map: icons)" },
			{ value = "world", label = "Line on the world map only (minimap: icons)" },
			{ value = "icons", label = "Icons only: the next stop large, the others small" },
			{ value = "none", label = "Nothing on the maps" },
		}, note = "For a route and for the arrow's target. Icons: the stop you go to, numbered, without a line. The way to your corpse has its own setting (Maps page); editing your own route or a detour always shows its line." },
	{ key = "corpseRoute", page = "maps", group = "When you die",
		label = "The way to my corpse", note = "While you are dead the arrow points at your corpse, along the walking path to it." },

	{ key = "voiceAutoplay", parent = "questCard", page = "npc", group = "Turkish voice-over",
		label = "Read the quest aloud as soon as the card opens", note = "Off: nothing plays until you click the speaker on the card. Needs WoWTR Voices." },
	{ key = "acceptedCurrent", page = "tracking", group = "Current quest window",
		label = "A quest I accept becomes the current quest", note = "The arrow turns to it (not while a route runs)." },
	{ key = "currentLogMax", page = "tracking", group = "Current quest window", parent = "currentQuest",
		slider = { min = 1, max = 8, text = "Visible quest rows: %d" }, note = "Sets the list height; scroll to see the remaining quests." },
	{ key = "questsHideChains", page = "general", group = "Quest lists",
		label = "Leave chain quests out of the Quests tab", note = "The Quests tab lists standalone quests; chains have their own tab." },
	{ key = "nearbyTarget", page = "nearby", group = "Cards about other quests",
		label = "When I target a creature of another quest", note = "A card names the quest; a click on it makes that quest current." },
	{ key = "nearbyPlates", page = "nearby", group = "Cards about other quests",
		label = "When such a creature comes into view", note = "From its nameplate (the game's nameplates have to be on)." },
	{ key = "nearbyAreas", page = "nearby", group = "Cards about other quests",
		label = "When I walk into another quest's area", note = "The areas the map rings show, for every quest in your log." },
	{ key = "nearbyCooldown", page = "nearby", group = "Cards about other quests",
		slider = { min = 1, max = 15, text = "The same quest's card again after %d min" }, note = "However it came up: target, nameplate or area." },
	{ key = "questAreasOthers", page = "maps", group = "Quests", parent = "questAreas",
		label = "Other quests' areas too", note = "Softer rings, one colour per quest; the current quest's stay bright on top." },
	{ key = "currentScale", page = "appearance", group = "Window size", parent = "currentQuest",
		slider = { min = 60, max = 160, step = 5, text = "Current quest window size: %d%%" }, note = "Makes the whole window, its text included, smaller or larger." },
	{ key = "cardScale", page = "appearance", group = "Window size", parent = "questCard",
		slider = { min = 60, max = 160, step = 5, text = "Quest card size: %d%%" }, note = "The window that opens at quest givers." },
	{ key = "currentZoneTab", page = "tracking", group = "Current quest window", parent = "currentQuest",
		label = "Zone and its level range above the window", note = "A small tab with the zone you are in and the levels of its quests, coloured by how they suit your level." },
	{ key = "quickBar", page = "where", group = "The bar",
		label = "\"Where?\" bar", note = "Icons that point the arrow at the nearest trainer, vendor or service." },
	{ key = "nearbyCurrent", page = "nearby", group = "Cards about other quests", parent = "nearbyAreas",
		label = "Remind me when I reach the current quest's area", note = "A card when you walk into the area where the current quest's objectives are." },
	{ key = "quickBarVertical", page = "where", group = "The bar", parent = "quickBar",
		label = "Vertical bar", note = "Lay the icons out in a column instead of a row. The bar's turn button does the same." },
	{ key = "mapPaths", page = "route", group = "Your own routes",
		label = "\"My route\" panel on the world map", note = "Put stops on the world map yourself (Shift+click while editing), save the route by name and let the arrow follow it." },
	{ key = "nextQuestOffer", page = "nearby", group = "After a hand-in",
		label = "Offer the next quest when the current one is handed in", note = "A small card for five seconds; a click switches to that quest, otherwise nothing changes." },
	{ key = "worldMapPins", questieOff = true, page = "maps", group = "Quests",
		label = "Quest marks on the world map", note = "A zone or city's quests when you open its map (Orgrimmar: Orgrimmar's): a yellow ! to take, a yellow ? to hand in, what it asks in blue while in progress. On a continent map, the zone open on the Zones tab." },
	{ key = "currentLocked", parent = "currentQuest", page = "tracking", group = "Current quest window",
		label = "Lock the current quest window", note = "It stays where it stands; the lock in its corner does the same." },
	{ key = "creatureSearch", page = "general", group = "Search",
		label = "Creature search", note = "Creatures by name on the Search tab and /ql find, with their places on the map. Off saves the memory of the name list." },
	{ key = "quickBarLocked", parent = "quickBar", page = "where", group = "The bar",
		label = "Lock the bar in place", note = "It cannot be moved; the padlock on the bar does the same." },
	{ key = "quickBarScale", page = "where", group = "Size and look", parent = "quickBar",
		slider = { min = 60, max = 160, step = 5, text = "Bar size: %d%%" }, note = "Makes the whole bar, its icons included, smaller or larger." },
	{ key = "quickBarAlpha", page = "where", group = "Size and look", parent = "quickBar",
		slider = { min = 20, max = 100, step = 5, text = "Background opacity: %d%%" }, note = "Lower is more see-through; the icons stay clear." },
	{ key = "quickBarTips", page = "where", group = "Tips and clicks", parent = "quickBar",
		label = "List the nearest places when I hover an icon", note = "The tip names them with their distance. Off: icons show no tip." },
	{ key = "quickBarTipCount", page = "where", group = "Tips and clicks", parent = "quickBarTips",
		slider = { min = 1, max = 5, text = "Places listed in the tip: %d" }, note = "How many of the nearest ones the tip shows." },
	{ key = "quickBarCycle", page = "where", group = "Tips and clicks", parent = "quickBar",
		slider = { min = 3, max = 30, text = "Click again within %d s for the next nearest" }, note = "A second click on the same icon in this time points the arrow at the next nearest place." },
	{ key = "travelHints", page = "route", group = "Getting there",
		label = "Show the way to quests in other zones", note = "Flight paths, zeppelins, boats, the Deeprun Tram and riding: the quickest way, in the quest's details and the current quest window." },
	{ key = "travelArrow", parent = "travelHints", page = "route", group = "Getting there",
		label = "The arrow leads through the way", note = "It points at the flight master or the dock first and says what to take there." },
	{ key = "travelHearth", parent = "travelHints", page = "route", group = "Getting there",
		label = "Count the hearthstone", note = "When it is ready and the inn it is bound to is nearer to the quest. Bind it again once so the spot is known." },
	{ key = "questActions", page = "tracking", group = "Current quest window",
		label = "Quest tools panel", note = "A small panel for the current quest: click to use its item or to target a creature it still needs. Both can be bound to keys (Key Bindings > AddOns). Shift+drag moves it. Off by default." },
	{ key = "itemTooltip", page = "npc", group = "Quest items",
		label = "Name the quests that need an item in its tooltip", note = "Each logged quest that needs it, with your count, so it is not sold by mistake." },
	{ key = "bagMarks", page = "npc", group = "Quest items",
		label = "Mark quest items in the bags", note = "A small quest mark on the slot: amber while the quest still needs it, green when that objective is done." },
	-- route planning (My adventure, "Suggest nearby quests" and the region suggestions)
	{ key = "adventureAvailable", page = "route", group = "Planning",
		label = "Include quests not taken yet", note = "My adventure also plans your zone's quests you have not picked up: the giver becomes a stop. The same switch is on the My adventure page." },
	{ key = "planLevelAbove", page = "route", group = "Planning",
		slider = { min = 0, max = 10, text = "Quests up to %d levels above yours" }, note = "Higher quests are left out of the plan and the region suggestions. Classic gives full XP up to 5 levels above, but such quests are harder." },
	{ key = "planGrey", page = "route", group = "Planning", parent = "adventureAvailable",
		label = "Also suggest grey quests not taken yet", note = "Quests far below your level give little XP; quests already in your log are always planned." },
	{ key = "planQuests", page = "route", group = "Planning",
		slider = { min = 3, max = 12, text = "Quests in one plan: %d" }, note = "The nearest ones are taken; more quests make a longer route." },
	{ key = "planRadius", page = "route", group = "Planning",
		slider = { min = 500, max = 3000, step = 100, text = "Look for quests within %d yards" }, note = "Straight-line distance from where you stand, on your continent." },
	{ key = "routeForecast", page = "route", group = "Forecast",
		label = "Show where the route leaves me", note = "The level and XP you reach when the route's (or the My adventure plan's) quests are done: each quest's XP at the level you will have by then. Quest XP only, kills not counted: an estimate." },
	-- gathering: nearby ore veins and herbs (page "gather")
	{ key = "gatherMap", page = "gather", group = "On the maps",
		label = "Mark nearby ore veins and herbs on the world map", note = "Spots from the database where they can appear, around you only (a faint circle shows how far). They may not be there now: veins and herbs move between spots. Click one to point the arrow there." },
	{ key = "gatherMinimap", page = "gather", group = "On the maps",
		label = "On the minimap too", note = "The nearest ones inside the minimap, up to 40." },
	{ key = "gatherSize", page = "gather", group = "On the maps",
		slider = { min = 50, max = 250, step = 10, text = "Mark size: %d%%" }, note = "An ore chunk or a leaf in the kind's colour, on a glow, ringed in the skill colour." },
	{ key = "gatherRadius", page = "gather", group = "On the maps",
		slider = { min = 200, max = 2000, step = 100, text = "Nearby: within %d yards" }, note = "Straight-line distance from where you stand." },
	{ key = "gatherMining", page = "gather", group = "What to mark",
		label = "Ore veins (Mining)", note = "Each ore in its own colour; the ring around it is the game's skill colour: orange, yellow, green raise your skill, grey no longer does." },
	{ key = "gatherHerbs", page = "gather", group = "What to mark",
		label = "Herbs (Herbalism)" , note = "The same for herbs." },
	{ key = "gatherGrey", page = "gather", group = "What to mark",
		label = "Also those that no longer raise my skill", note = "Grey ones: still worth gathering for the materials." },
	{ key = "gatherAbove", page = "gather", group = "What to mark",
		label = "Also those above my skill", note = "Red ones: you cannot gather them yet." },
	{ key = "gatherWithout", page = "gather", group = "What to mark",
		label = "Even without the profession", note = "To look before you learn it. Off: only the professions this character has." },
	-- level up: the class trainer (page "trainer")
	{ key = "trainerAlert", page = "trainer", group = "The card",
		label = "Tell me what my class trainer has after a level up", note = "A card naming the new skills, their cost and what is still waiting; a click points the arrow at the nearest class trainer. Open your class trainer once so QuestLineage knows the skills." },
	{ key = "trainerGuess", page = "trainer", group = "The card", parent = "trainerAlert",
		label = "Before the trainer is known: remind me at even levels", note = "An estimate: Classic trainers usually have new skills at every even level. Off: no card until you have opened your class trainer once." },
	{ key = "trainerNames", page = "trainer", group = "The card", parent = "trainerAlert",
		slider = { min = 1, max = 10, text = "Skills named on the card: %d" }, note = "The others are counted (\"and 3 more\"). /ql trainer lists them all." },
	{ key = "trainerWaiting", page = "trainer", group = "The card", parent = "trainerAlert",
		label = "Count the skills still waiting from earlier levels", note = "Skills you could already learn but have not, added to a card about new skills (a level that opens nothing new brings no card)." },
	{ key = "trainerCost", page = "trainer", group = "The card", parent = "trainerAlert",
		label = "Show the cost", note = "What the trainer asks for everything open to learn, and your money when it is not enough." },
	{ key = "trainerLife", page = "trainer", group = "The card", parent = "trainerAlert",
		slider = { min = 5, max = 60, text = "The card stays %d s" }, note = "Hovering it holds it; a click points the arrow and closes it. With cards off (General) the text goes to the chat." },
	{ key = "trainerArrow", page = "trainer", group = "Going to the trainer", parent = "trainerAlert",
		label = "Point the arrow at the class trainer on its own", note = "Right after the card, without a click: the nearest class trainer on your continent." },
	{ key = "trainerArrowRoute", page = "trainer", group = "Going to the trainer", parent = "trainerArrow",
		label = "Also while a route runs", note = "The route is kept (off route); \"Back to route\" in the current quest window returns to it. Off: during a route only the card’s click turns the arrow." },
	{ key = "levelWarning", page = "route", group = "Planning",
		label = "Warn when a quest offered is above that level", note = "While a quest's offer window is open: a warning when the quest is more levels above yours than the slider above allows. Nothing is refused, you can still take it." },
	{ key = "gearQuests", page = "gear", group = "Quests",
		label = "Mark quests whose reward beats your gear", note = "A green ▲ on the quest's row and a line in its tooltip and offer window, e.g. \"Main hand: Lv 6 → Lv 14\". It compares item level and quality, not stats: an estimate. /ql gear shows all of your gear." },
	{ key = "gearOld", page = "gear", group = "Gear window",
		slider = { min = 4, max = 20, text = "Gear counts as old %d levels below yours" }, note = "In the gear window (/ql gear): half of it is \"getting old\"." },
	{ key = "ahPanel", page = "gear", group = "Auction house",
		label = "Show gear upgrades beside the auction house", note = "A \"For you\" panel: one click scans usable weapons and armour around your level and lists those that beat what you wear, with their price. It never buys: a click finds the item in the auction house." },
	{ key = "ahBudget", page = "gear", group = "Auction house", parent = "ahPanel",
		slider = { min = 10, max = 100, step = 10, text = "Budget: %d%% of your money" }, note = "Dearer upgrades are greyed and marked \"over budget\"; those you cannot pay are red." },
	{ key = "nearbyOffers", page = "nearby", group = "New quests nearby",
		label = "Tell me about new quests nearby", note = "While you travel: quests you have not taken that My adventure would plan (your level limit, grey quests and the search radius on the Route page) come as a card, each once per session. A click shows them in a window with their details." },
	{ key = "quickBarMap", page = "where", group = "Tips and clicks",
		label = "Mark the place on the world map", note = "After a click on an icon: the chosen one large with its icon, the others of that kind nearby small (click one to point the arrow there). The marks go when the arrow points elsewhere." },
	{ key = "routeTurninWait", page = "route", group = "Planning",
		slider = { min = 100, max = 500, step = 50, text = "Turn-ins wait while other work is within %d%% of their way" }, note = "100% = no waiting: the nearest stop first. Higher: objectives and pickups nearby come before going back to hand in (250%: work up to 2.5 times as far as the turn-in comes first). A turn-in that opens the next quest of a chain is never held back." },
	{ key = "routeLineStyle", page = "route", group = "Route line",
		label = "Line style", choice = {
			{ value = "glow", label = "Glowing: a soft glow, lights flow to the next stop" },
			{ value = "thin", label = "Thin solid line" },
			{ value = "dashed", label = "Dashed: the dashes crawl towards the next stop" },
			{ value = "dotted", label = "Dotted, like breadcrumbs: the dots march on" },
			{ value = "arrows", label = "Arrows pointing the way" },
			{ value = "solid", label = "Thick solid line" },
		}, note = "On the world map and the minimap, wherever the line shows (see above): only the way from you to the next point, and its pattern moves." },
	{ key = "routeLineColorMode", page = "route", group = "Route line",
		label = "Line colour", choice = {
			{ value = "theme", label = "The theme's colours" },
			{ value = "custom", label = "My own colour" },
		}, note = "The theme: the line in the accent. Your own: the swatch beside it picks the colour." },
	{ key = "routeLineWidth", page = "route", group = "Route line",
		slider = { min = 50, max = 200, step = 10, text = "Line thickness: %d%%" }, note = "Lines, dots and arrows grow or shrink together." },
	{ key = "zoneProgressAuto", page = "tracking", group = "Current quest window",
		label = "Show a zone's progress on entering it", note = "The first time you enter a zone, and again once you have done one of its quests since: how much of it is done, what is left, its map. It fades after a few seconds. The Zone progress button beside the window and the zone tab open it any time." },
	{ key = "currentPlannerButton", page = "tracking", group = "Current quest window", parent = "currentQuest",
		label = "Buttons beside the window (Route planner, Zone progress)", note = "Route planner opens My adventure, the plan for the quests around you; Zone progress shows how much of your zone is done. They sit tucked on the side of the window with room and slide out under the mouse." },
	{ key = "turninWaitArrow", page = "route", group = "Planning",
		label = "The arrow waits with turn-ins too", note = "Without a route: when the arrow's quest is ready to hand in but another quest's work is nearer (by the turn-in setting above), the arrow goes to that work first; with only turn-ins left, to the nearest one." },
	{ key = "dungeonMapAuto", page = "dungeons", group = "The map window",
		label = "Open the dungeon map when I go into a dungeon", note = "A small map window with the dungeon's floor and your route for it (drawn on the Dungeons tab's map)." },
	{ key = "dungeonLocate", page = "dungeons", group = "Your place inside",
		label = "Find my place inside dungeons", note = "The game hides your position in dungeons. While the dungeon map window is open and you stand still, QuestLineage has the game track a few flight masters in turn and works out your place from their distances (ForeverDungeonRoutes' locator); your tracked quest or pin comes back right after. A game patch may stop this." },
	{ key = "dungeonLocateMoving", page = "dungeons", group = "Your place inside", parent = "dungeonLocate",
		label = "Also while I walk", note = "Measures about once a second while you move, so your dot follows you. Off: only when you stand still (turn it off if the game stutters or the minimap arrows flicker)." },
	{ key = "dungeonRouteToast", page = "dungeons", group = "The map window",
		label = "Say which route was loaded", note = "A card when you go into a dungeon: its route and how many points, or that it has none yet." },
	{ key = "serviceArriveClose", page = "where", group = "On arrival", parent = "quickBar",
		label = "Close the arrow when I reach the place", note = "A card says you have arrived and the arrow goes away; during a route it turns back to the route's next stop. Off: the arrow stays on the place." },
	{ key = "gearWithCharacter", page = "gear", group = "Gear window",
		label = "Show the gear window beside the character window (C)", note = "It opens on the character window's right and closes with it. Dragged away or opened by hand, it stays on its own." },
	{ key = "gearDockX", page = "gear", group = "Gear window", parent = "gearWithCharacter",
		slider = { min = -150, max = 300, step = 5, text = "Shift beside the character window: %d px" }, note = "Moves the docked gear window to the right (higher) or to the left (lower; below 0 it lies over the character window)." },
	{ key = "gearStyle", page = "gear", group = "Gear window",
		label = "Look of the gear window", choice = {
			{ value = "blizzard", label = "Blizzard (gold-edged, like the character window)" },
			{ value = "theme", label = "QuestLineage theme" },
		}, note = "The texts keep QuestLineage's font (the game's fonts lack Turkish letters here)." },
	{ key = "lootShowAbove", page = "dungeons", group = "Loot",
		label = "Show gear above my level too", note = "On the Loot tab, faded, its required level in red. Off: left out, and the page says how many." },
	{ key = "lootMinQuality", page = "dungeons", group = "Loot",
		label = "Lowest quality shown", choice = {
			{ value = "0", label = "All" },
			{ value = "2", label = "Uncommon and better" },
			{ value = "3", label = "Rare and better" },
			{ value = "4", label = "Epic only" },
		}, note = "Gear of a lower quality is left out of the Loot tab." },
	{ key = "lootOnlyUpgrades", page = "dungeons", group = "Loot",
		label = "Only upgrades for me", note = "The Loot tab lists only what beats your gear (an estimate: item level and quality, and whether its stats suit your class)." },
	{ key = "lootOthers", page = "dungeons", group = "Loot",
		label = "The dungeon's other creatures too", note = "Gear that is not a boss's drop, under \"Other creatures\"." },
	{ key = "lootWorld", page = "dungeons", group = "Loot",
		label = "Show world drops too", note = "Items dozens of creatures can drop (the random greens \"...of the Bear\" and the like), under their own heading. Off: only each boss's own loot." },
	{ key = "lootLearn", page = "dungeons", group = "Loot",
		label = "Remember the gear I loot inside dungeons", note = "The database lists few drops; what you loot from a dungeon's creatures fills the Loot tab in over time." },
	{ key = "whatsNewAuto", page = "general", group = "What's new",
		label = "Show what is new after an update", note = "Once per version, a few pages on what changed, each with a button to try it. The button below opens them any time; so does /ql news." },
	{ key = "flightCard", page = "route", group = "In flight",
		label = "A card while I fly", note = "Under the flight timer while you ride a taxi: a few pages to read on the way. It closes when you land or a fight starts." },
	{ key = "flightCardArrival", parent = "flightCard", page = "route", group = "In flight",
		label = "On arrival: quests where I land", note = "Quests to hand in and to take in the zone you fly to, with \"Point the way on landing\"." },
	{ key = "flightCardSession", parent = "flightCard", page = "route", group = "In flight",
		label = "This session in numbers", note = "Quests handed in, XP gained, XP per hour and about when your next level comes (an estimate)." },
	{ key = "flightCardTips", parent = "flightCard", page = "route", group = "In flight",
		label = "Tips about QuestLineage", note = "A short tip every few seconds, with a button to try it." },
	{ key = "flightCardHideUI", parent = "flightCard", page = "route", group = "In flight",
		label = "Hide the game's interface while I fly", note = "Only the world and the card stay on the screen; it all comes back when you land, a fight starts or the card closes. The button under the card shows it again." },
	{ key = "questActionsCollapsed", parent = "questActions", page = "tracking", group = "Current quest window",
		label = "Fold the quest tools panel", note = "Only its header shows, with how many items and creatures it holds; the \"+\" in its corner opens it again. Its keys keep working." },
	{ key = "currentAlpha", page = "appearance", group = "Window size", parent = "currentQuest",
		slider = { min = 0, max = 100, step = 5, text = "Current quest window opacity: %d%%" }, note = "Lower is more see-through; the text stays clear. At 0% only the text is left." },
	{ key = "acceptedAsk", parent = "acceptedCurrent", page = "tracking", group = "Current quest window",
		label = "Ask before showing the way to a quest I accept", note = "A short question each time: Show the way, or leave the arrow and the route as they are." },
	{ key = "areaIcons", parent = "questAreas", page = "maps", group = "Quests",
		label = "What each objective asks, as an icon", note = "In the middle of the current quest's areas: swords to slay, a bag to collect, a hand to use, a bubble to talk." },
	{ key = "currentLogStyle", parent = "currentQuest", page = "tracking", group = "Current quest window",
		label = "Quest list look", choice = {
			{ value = "cards", label = "Cards: bars, where to go next, the level on the right" },
			{ value = "simple", label = "Simple: titles and objective lines, as the game's tracker" },
		} },
	{ key = "panelBorders", page = "appearance", group = "Window size",
		label = "Borders on the quest windows", note = "The edge round the current quest window, its tabs and the quest tools: the game's frame in the Blizzard theme, a thin line in the others. Off: the ground alone." },
	{ key = "quickBarGameIcons", page = "where", group = "Size and look", parent = "quickBar",
		label = "The game's own icons", note = "Hammer and anvil for repair, the Hearthstone for the inn, your faction's mount for flights, your class's emblem... Off: QuestLineage's plain icons." },
	{ key = "patrolPaths", questieOff = true, page = "maps", group = "Quests",
		label = "The way a wandering quest NPC walks", note = "Dashed on both maps, with its name where the way starts; the arrow leads to the nearest part of it. From the quest database, for the current quest's giver, the one to hand it in to and creatures it asks for." },
	{ key = "worldMapLegend", page = "maps", group = "Quests",
		label = "What the marks mean, on the world map", note = "A small tab in the world map's bottom-left corner: hover it for what each mark means (and how to put a way mark: Ctrl/Alt + click), click it to keep that open. With Questie drawing the quest icons it only tells about the way mark." },
	{ key = "mapQuestIcons", questieOff = true, page = "maps", group = "Quest icons",
		label = "Quest icons on the world map", note = "As a quest helper shows them: an icon at every spawn of what your quests ask, a ! where a quest is given (blue: repeatable), a ? where one is handed in. Hover one for the quest, click it to point the arrow." },
	{ key = "minimapQuestIcons", questieOff = true, parent = "mapQuestIcons", page = "maps", group = "Quest icons",
		label = "On the minimap too", note = "The nearest ones, inside the minimap's rim." },
	{ key = "mapObjectiveSpawns", questieOff = true, parent = "mapQuestIcons", page = "maps", group = "Quest icons",
		label = "Where your quests' creatures and objects are", note = "Swords, a bag, a hand or a bubble at every spawn of what your quests still ask." },
	{ key = "mapQuestGivers", questieOff = true, parent = "mapQuestIcons", page = "maps", group = "Quest icons",
		label = "Quests to take", note = "A ! at the giver of every quest you can take on the shown map; on a continent map, those of every zone on it." },
	{ key = "yieldToQuestie", page = "maps", group = "Quest icons", questieOnly = true,
		label = "Leave the quest icons to Questie when it is installed", note = "Questie draws objectives, quest givers and patrols itself: every quest icon on the maps is then Questie's, QuestLineage's own (icons, zone marks, objective circles, patrol lines) stay off. The route, the arrow and gathering stay." },
	{ key = "spellsCheck", page = "trainer", group = "New skills and bars",
		label = "After the trainer, list what I learned and check my action bars", note = "When you close the class trainer, a window lists the new skills and ranks, shows an upgrade next to the rank it replaces (mana, cooldown, the numbers in the text) and says whether it is on a bar: Replace puts the new rank in the old one's slot, Place in the first free slot you can see. Nothing is placed without a click. /ql spells opens it any time; /ql spells test says what this client allows." },
	{ key = "spellsRemind", page = "trainer", group = "New skills and bars", parent = "spellsCheck",
		label = "Remind me at login of skills I never put on a bar", note = "What you learned (even while the addon was off) and have not put on a bar or dismissed." },
	{ key = "spellsAutoReplace", page = "trainer", group = "New skills and bars", parent = "spellsCheck",
		label = "Replace an old rank on my bars by itself", note = "An upgrade takes the slot of the old rank without asking (only that slot, and not in combat). A brand-new skill is never placed on its own." },
	{ key = "nearbyAbove", page = "nearby", group = "New quests nearby", parent = "nearbyOffers",
		slider = { min = 0, max = 10, text = "Quests up to %d levels above mine" }, note = "The \"new quests nearby\" card and its window only offer quests this far above your level. Its own setting: the Route page's limit is for the plan." },
	{ key = "nearbyBelow", page = "nearby", group = "New quests nearby", parent = "nearbyOffers",
		slider = { min = 0, max = 10, text = "Quests up to %d levels below mine" }, note = "... and this far below it. Quests further below give little XP." },
	{ key = "nearbyRadius", page = "nearby", group = "New quests nearby",
		slider = { min = 250, max = 3000, step = 250, text = "Look for nearby quests within %d yards" }, note = "Straight-line distance from where you stand. For the \"new quests nearby\" card and the Nearby quests window (the tab beside the quest window); the window has its own - and + for it." },
	{ key = "turnInsAuto", page = "tracking", group = "Current quest window",
		label = "List the quests to hand in when I enter a city", note = "Walking into a capital opens a small window of the quests in your log that are ready and are handed in there, nearest first; Go points the arrow at who takes the quest. /ql handin opens it any time, in any zone." },
	{ key = "currentLogZones", page = "tracking", group = "Current quest window", parent = "currentQuest",
		label = "Group the quest list by zone", note = "Zone headings in the list (your zone first), each one folds with a click. The Route filter keeps the route's order." },
	{ key = "currentLogZoneSort", page = "tracking", group = "Current quest window", parent = "currentLogZones",
		label = "Order of the zones in the list", choice = {
			{ value = "distance", label = "Nearest first (the zone of your nearest quest)" },
			{ value = "name", label = "By name" },
		} },
	{ key = "currentSection", page = "tracking", group = "Current quest window", parent = "currentQuest",
		label = "Show the \"Do now\" part (the current quest and its objectives)", note = "The top of the window: the quest you are on, its objectives and what comes next. Off: the window shows the quest list alone. The arrow and the route keep working." },
	{ key = "currentGuide", page = "tracking", group = "Current quest window", parent = "currentSection",
		label = "Show the \"also here\" and \"next\" lines with Postpone and Plan", note = "Under the objectives: other quests whose spots lie close to this one, the next stop or nearest quest, and the Postpone and Plan buttons. Off: the objectives alone (Back to route and the route's end card stay)." },
	{ key = "seasonalQuests", page = "route", group = "Planning",
		label = "Count holiday quests as available", note = "Midsummer, Brewfest, Hallow's End and the like are listed in the quest database all year, but the game gives them only while the event runs, and QuestLineage cannot tell when that is. Off: they stay out of plans, zone lists and suggestions until you have them in your log." },
	{ key = "followQuestie", page = "route", group = "Planning", questieOnly = true,
		label = "Offer only the quests Questie shows", note = "While Questie is loaded and ready, a quest it does not draw a ! for (a holiday out of season, a hidden or unavailable quest) is left out of plans, zone lists and suggestions. Quests already in your log are never left out. Off: QuestLineage's own rules decide." },
	{ key = "bagMarksLater", page = "npc", group = "Quest items", parent = "bagMarks",
		label = "Mark items a coming quest needs", note = "A soft blue mark on bag items that a quest you have not taken yet asks for (a chain's next quest), so they are not sold by mistake. Items many quests ask for (cloth, meat) get none." },
	{ key = "newUI", page = "general", group = "Interface",
		label = "New interface (steps window)", note = "A small window shows your route one step at a time: who to see and where, what to do there, what comes next and how far the route is. With no route it shows your current quest and the way to start a guide. It takes the place of the quest window; off gives the classic window back. The main window gets a flat rail and a Home page after /reload." },
	{ key = "itemSaleWarning", page = "npc", group = "Quest items",
		label = "Warn when I sell a quest item", note = "A card says so when you sell an item one of your quests asks for, or a quest you will take soon (a chain's next quest). Selling cannot be stopped, but the item is still in the vendor's Buyback tab then." },
	{ key = "questieIcons", page = "maps", group = "Quests", questieOnly = true,
		label = "Show Questie's icons on the zone map", note = "The zone map in the window also draws the icons Questie has on that map (read only, nothing of Questie is changed). Off: only QuestLineage's own pins." },
	{ key = "quickBarPick", page = "where", group = "Tips and clicks", parent = "quickBar",
		label = "A click opens a list to choose from", note = "The places of that kind, nearest first, with their zone and distance. Off: a click points at the nearest and a second click at the next." },
	{ key = "arrowShowNext", page = "arrow", group = "Behaviour",
		label = "Show the route's next stop on the card", note = "A small line under the card: \"Then: <quest>\", while a route runs. (New interface.)" },
	{ key = "arrowFadeArrived", page = "arrow", group = "Behaviour",
		label = "Fade the arrow once you are there", note = "It goes faint three seconds after you arrive and comes back when you move on." },
	{ key = "arrowCombatAlpha", page = "arrow", group = "Behaviour",
		slider = { min = 20, max = 100, step = 5, text = "Opacity in combat: %d%%" }, note = "How solid the arrow is while you fight." },
	{ key = "arrowMountAlpha", page = "arrow", group = "Behaviour",
		slider = { min = 20, max = 100, step = 5, text = "Opacity on a mount: %d%%" }, note = "How solid the arrow is while you ride." },
	{ key = "walkPaths", page = "route", group = "Route line",
		label = "Follow the walking path", note = "The line and the arrow go the way you would walk, round hills and buildings (the walking maps of QuestLineage Nav, which ships with QuestLineage). Without them: along the roads. A stretch with no known path is drawn dashed and faint: an estimate. /ql walk says what it uses." },
	{ key = "routeLineOutline", page = "route", group = "Route line",
		label = "A dark edge under the line", note = "A thin shadow along both sides, so the line reads on the light parchment of the world map and on busy minimap ground." },
	{ key = "routeLineAnimate", page = "route", group = "Route line",
		label = "Move the line towards the next point", note = "Dashes crawl, dots and arrows march on, the glowing line's lights flow. Off: the line stands still." },
	{ key = "routeLineSpacing", page = "route", group = "Route line",
		slider = { min = 50, max = 200, step = 10, text = "Pattern spacing: %d%%" }, note = "How far apart the dashes, dots and arrows are. Lower: denser." },
	{ key = "routeLineWorldAlpha", page = "route", group = "Route line",
		slider = { min = 20, max = 100, step = 5, text = "Opacity on the world map: %d%%" }, note = "Fainter lets the map show through the line." },
	{ key = "routeLineMinimapAlpha", page = "route", group = "Route line",
		slider = { min = 20, max = 100, step = 5, text = "Opacity on the minimap: %d%%" }, note = "Fainter keeps herbs, ore and the game's marks easy to see under it." },
	{ key = "routeLineMinimapSize", page = "route", group = "Route line",
		slider = { min = 50, max = 150, step = 10, text = "Size on the minimap: %d%%" }, note = "The minimap's line beside the world map's (100%: half its thickness, as the minimap is small)." },
	{ key = "routeLinePreview", page = "route", group = "Route line",
		build = function(y, x, i) return buildLinePreview(y, x, i) end },
	{ key = "arrowCardFolded", page = "arrow", group = "Behaviour",
		label = "Fold the card under the arrow", note = "Only the distance shows. The small arrow on the card folds and opens it too. (New interface.)" },
}

-- which kinds each map shows (QuestIcons.lua: wIcon_<group> world map, mIcon_<group> minimap)
do
	local kinds = {
		{ "slay", "To slay (swords)" }, { "loot", "To collect (bag)" }, { "use", "To use (hand)" },
		{ "talk", "To talk to (bubble)" }, { "give", "Quests to take (!)" }, { "hand", "Quests to hand in (?)" },
		{ "dungeon", "Dungeon quests (gateway)" },
	}
	for _, where in ipairs({ { "w", "World map icons", "mapQuestIcons" }, { "m", "Minimap icons", "minimapQuestIcons" } }) do
		for _, k in ipairs(kinds) do
			ROWS[#ROWS + 1] = { key = where[1] .. "Icon_" .. k[1], questieOff = true, page = "maps", group = where[2], label = k[2] }
		end
	end
end

-- The menu: pages under section headings (section = the heading a page starts). Ids stay stable
-- (QL.OpenOptions("gear") and the saved optionsPage use them); `info` is a longer note under the
-- page's one-line hint.
local PAGES = {
	{ id = "general", section = "General", title = "General", hint = "Language, notifications, the addon's buttons and quest lists." },
	{ id = "appearance", title = "Appearance", hint = "Colours, text font, window sizes and the length unit." },
	{ id = "tracking", section = "Quests", title = "Quest window", hint = "The current quest window and the quest list under it." },
	{ id = "npc", title = "At the NPC", hint = "The quest card at quest givers, tooltips, the quest log and quest items.",
		groups = { "At the NPC", "Turkish voice-over", "Tooltips and the quest log", "Quest items" } },
	{ id = "nearby", title = "Nearby quests", hint = "Cards about other quests around you.",
		groups = { "Cards about other quests", "New quests nearby", "After a hand-in" } },
	{ id = "maps", section = "Maps and routes", title = "Maps", hint = "What QuestLineage draws on the minimap and the world map." },
	{ id = "route", title = "Route", hint = "How routes are planned and shown.",
		groups = { "Planning", "Forecast", "On the maps", "Route line", "Getting there", "In flight", "Your own routes" } },
	{ id = "arrow", title = "Arrow", hint = "The arrow's look, size and position." },
	{ id = "where", title = "\"Where?\" bar", hint = "Icons that point the arrow at the nearest trainer, vendor or service." },
	{ id = "dungeons", section = "Dungeons", title = "Dungeons", hint = "Dungeon maps, your routes on them and your place inside.",
		groups = { "The map window", "Your place inside" } },
	{ id = "gather", section = "Tools", title = "Gathering", hint = "Ore veins and herbs around you on the maps.",
		info = "Coloured by what they do for your skill. /ql maden and /ql ot show what the database knows.",
		groups = { "On the maps", "What to mark" } },
	{ id = "trainer", title = "Level up", hint = "Your class trainer's new skills after a level up.",
		info = "Their cost and the way there. Known after you open your class trainer once (/ql trainer lists them).",
		groups = { "The card", "Going to the trainer" } },
	{ id = "gear", title = "Gear", hint = "Your gear against your level, and upgrades.",
		info = "Quest rewards that beat it, and upgrades to buy at the auction house. Level and quality are compared, not stats: an estimate.",
		groups = { "Quests", "Gear window", "Auction house" } },
	{ id = "plates", title = "Nameplates", hint = "A quest badge and counter beside the creatures your quests need." },
}

local UNITS = {
	{ mode = "yd", label = "Yards (yd)" },
	{ mode = "m", label = "Metres (m)" },
	{ mode = "km", label = "Kilometres (km)" },
}
local ARROW_STYLES = {
	{ mode = "theme", label = "Theme: on a round plate, like the windows" },
	{ mode = "classic", label = "Classic: the bare arrow" },
}
local ARROW_COLORS = {
	{ mode = "direction", label = "By direction (ahead, to the side, behind)" },
	{ mode = "accent", label = "The theme's colour" },
	{ mode = "custom", label = "My own colour" },
}
local PLATE_SIDES = {
	{ mode = "left", label = "Left of the health bar" },
	{ mode = "right", label = "Right of the health bar" },
	{ mode = "top", label = "Above the name" },
}
local PLATE_ICONS = {
	{ mode = "item", label = "The item it drops (else what it is for)" },
	{ mode = "kind", label = "What it is for: swords, a bag, a bubble" },
	{ mode = "mark", label = "A quest mark" },
}
local PLATE_COLORS = {
	{ mode = "status", label = "By quest: current one green, others amber" },
	{ mode = "accent", label = "The theme's colour" },
	{ mode = "difficulty", label = "The quest's difficulty colour" },
	{ mode = "custom", label = "My own colour" },
}

local function labelOf(check)
	return check.Text or check.text or (check.GetName and check:GetName() and _G[check:GetName() .. "Text"])
end

local function setLabel(check, text, size)
	local fs = labelOf(check)
	if fs then
		QL.SetFont(fs, size or 12)
		fs:SetText(text)
	end
	return fs
end

-- The game's colour picker: the newer SetupColorPickerAndShow, else the older fields.
local function pickColor(r, g, b, onChange)
	local CPF = ColorPickerFrame
	if not CPF then return end
	local function current()
		local nr, ng, nb = CPF:GetColorRGB()
		onChange(nr, ng, nb)
	end
	local function cancel() onChange(r, g, b) end
	if CPF.SetupColorPickerAndShow then
		CPF:SetupColorPickerAndShow({ r = r, g = g, b = b, hasOpacity = false, swatchFunc = current, cancelFunc = cancel })
	else
		CPF.hasOpacity = false
		CPF.previousValues = { r, g, b }
		CPF.func = current
		CPF.cancelFunc = cancel
		CPF:SetColorRGB(r, g, b)
		CPF:Hide()
		CPF:Show()
	end
end
QL.PickColor = pickColor

-- Building blocks (they draw on `root`, the page being built) ------------------------------------

-- A text kept in the chosen language: re-labelled on every refresh.
local function text(y, english, size, color, x, bold)
	local T = QL.Theme
	local fs = T.Text(root, size, color or T.C.text, nil, bold)
	place(fs, x or 16, y, function() return (fs:GetStringHeight() or 0) + 3 end)
	fs:SetPoint("RIGHT", root, "RIGHT", -16, 0)
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	texts[#texts + 1] = { fs = fs, en = english, size = size, bold = bold }
	indexEntry({ frame = fs, en = english, y = y, kind = (size or 12) >= 16 and "page" or "note" })
	return fs
end

-- Groups sit on soft cards: a group heading closes the card before it and opens its own; a page
-- builder calls endCard(y) after its last group. Textures on the page (below its widgets).
local card
local function endCard(y)
	if not card then return end
	local T, C = QL.Theme, QL.Theme.C
	local bottom = y + 2
	if card.rounded then
		-- the new look: a rounded card (a frame under the page's own parts); its bottom follows the flow
		local f, page = card.frame, root
		f:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -8, bottom)
		track(bottom, function(ny) f:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -8, ny) end)
		card = nil
		return
	end
	local bg, page = card.bg, root
	bg:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -8, bottom)
	track(bottom, function(ny) bg:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -8, ny) end)
	for _, e in ipairs(card.edges) do T.Color(e, C.lineSoft) end
	card.edges[1]:SetPoint("TOPLEFT", card.bg, "TOPLEFT"); card.edges[1]:SetPoint("TOPRIGHT", card.bg, "TOPRIGHT"); card.edges[1]:SetHeight(1)
	card.edges[2]:SetPoint("BOTTOMLEFT", card.bg, "BOTTOMLEFT"); card.edges[2]:SetPoint("BOTTOMRIGHT", card.bg, "BOTTOMRIGHT"); card.edges[2]:SetHeight(1)
	card.edges[3]:SetPoint("TOPLEFT", card.bg, "TOPLEFT"); card.edges[3]:SetPoint("BOTTOMLEFT", card.bg, "BOTTOMLEFT"); card.edges[3]:SetWidth(1)
	card.edges[4]:SetPoint("TOPRIGHT", card.bg, "TOPRIGHT"); card.edges[4]:SetPoint("BOTTOMRIGHT", card.bg, "BOTTOMRIGHT"); card.edges[4]:SetWidth(1)
	card = nil
end

-- A group heading: small accent capitals with a thin line beside them, on a new card.
local function groupHeading(y, english)
	local T, C = QL.Theme, QL.Theme.C
	endCard(y)
	local top = y - 6
	if modern then
		-- a rounded card behind the group: a frame one level under the page, so the page's texts stay over it
		local f = CreateFrame("Frame", nil, root)
		f:SetFrameLevel(math.max(0, (root:GetFrameLevel() or 1) - 1))
		f.face = T.RoundCard(f, C.card, C.line, 12)
		place(f, 8, top)
		card = { rounded = true, frame = f }
		y = y - 18
		buildingGroup = english
		local fs = text(y, english, 13, C.text, 22, true)
		fs:SetPoint("RIGHT", root, "LEFT", 420, 0)
		if entryOf[fs] then entryOf[fs].kind = "group" end
		return y - 28
	end
	card = { bg = root:CreateTexture(nil, "BACKGROUND"), edges = {} }
	card.bg:SetTexture(T.WHITE)
	card.bg:SetVertexColor(QL.Theme.Wash(0.03))
	place(card.bg, 8, top)
	for i = 1, 4 do
		card.edges[i] = root:CreateTexture(nil, "BORDER")
		card.edges[i]:SetTexture(T.WHITE)
	end
	y = y - 18
	buildingGroup = english
	local fs = text(y, english, 10, C.accent, 20, true)
	fs:SetPoint("RIGHT", root, "LEFT", 300, 0)
	if entryOf[fs] then entryOf[fs].kind = "group" end
	local line = root:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetHeight(1)
	place(line, 20, y - 16)
	line:SetPoint("RIGHT", root, "RIGHT", -20, 0)
	T.Color(line, C.lineSoft)
	return y - 26
end

-- the old helpers the Arrow and Nameplates pages use
local function label(y)
	local fs = QL.Theme.Text(root, 12, QL.Theme.C.text)
	place(fs, 20, y)
	return fs
end

-- A switch (kind nil) or a radio ("radio"): a CheckButton the whole row wide, with its own look.
-- SetChecked / SetEnabled repaint it; the label is c.Text (setLabel finds it).
-- The Blizzard theme (QL.Theme.Skinned): the game's own check box (UI-CheckBox-Up / -Check, its
-- highlight) and radio button (UI-RadioButton: a strip of four, unchecked | checked | highlight),
-- made on first need; the flat switch and ring are hidden meanwhile, the label moved in.
local BZ_BUTTONS = "Interface\\Buttons\\"
local function paintBlizzardCheck(c, on, alpha)
	if not c.bzBox then
		c.bzBox = c:CreateTexture(nil, "ARTWORK")
		c.bzBox:SetPoint("LEFT", 0, 0)
		c.bzMark = c:CreateTexture(nil, "OVERLAY")
		c.bzMark:SetAllPoints(c.bzBox)
		c.bzHi = c:CreateTexture(nil, "HIGHLIGHT")
		c.bzHi:SetAllPoints(c.bzBox)
		if c.bzHi.SetBlendMode then c.bzHi:SetBlendMode("ADD") end
		if c.qlKind == "radio" then
			c.bzBox:SetSize(16, 16)
			c.bzBox:ClearAllPoints(); c.bzBox:SetPoint("LEFT", 4, 0)
			c.bzBox:SetTexture(BZ_BUTTONS .. "UI-RadioButton")
			c.bzBox:SetTexCoord(0, 0.25, 0, 1)
			c.bzMark:SetTexture(BZ_BUTTONS .. "UI-RadioButton")
			c.bzMark:SetTexCoord(0.25, 0.5, 0, 1)
			c.bzHi:SetTexture(BZ_BUTTONS .. "UI-RadioButton")
			c.bzHi:SetTexCoord(0.5, 0.75, 0, 1)
		else
			c.bzBox:SetSize(26, 26)
			c.bzBox:SetTexture(BZ_BUTTONS .. "UI-CheckBox-Up")
			c.bzMark:SetTexture(BZ_BUTTONS .. "UI-CheckBox-Check")
			c.bzHi:SetTexture(BZ_BUTTONS .. "UI-CheckBox-Highlight")
		end
	end
	c.bzBox:Show(); c.bzHi:Show()
	c.bzBox:SetAlpha(alpha)
	c.bzMark:SetShown(on)
	c.bzMark:SetAlpha(alpha)
	if c.qlKind == "radio" then
		c.ring:Hide(); c.dot:Hide()
	else
		for _, tex in ipairs(c.track) do tex:Hide() end
		c.knob:Hide()
		-- the label closer, past the box
		c.Text:ClearAllPoints()
		c.Text:SetPoint("LEFT", 30, 0)
		c.Text:SetPoint("RIGHT", c, "RIGHT", -4, 0)
	end
end

local function paintCheck(c)
	local C = QL.Theme.C
	local on = c:GetChecked() and true or false
	local alpha = c.qlDisabled and 0.4 or 1
	local a = C.accent
	if QL.Theme.Skinned and QL.Theme.Skinned() then
		c.qlSkin = true
		return paintBlizzardCheck(c, on, alpha)
	end
	-- the flat look (again: a theme switch away from Blizzard)
	if c.qlSkin then
		c.qlSkin = nil
		c.bzBox:Hide(); c.bzMark:Hide(); c.bzHi:Hide()
		if c.qlKind == "radio" then
			c.ring:Show()
		else
			for _, tex in ipairs(c.track) do tex:Show() end
			c.knob:Show()
			c.Text:ClearAllPoints()
			c.Text:SetPoint("LEFT", 42, 0)
			c.Text:SetPoint("RIGHT", c, "RIGHT", -4, 0)
		end
	end
	if c.qlKind == "radio" then
		local r = on and a or C.muted
		c.ring:SetVertexColor(r[1], r[2], r[3], alpha)
		c.dot:SetVertexColor(a[1], a[2], a[3], alpha)
		c.dot:SetShown(on)
	else
		local t = on and a or { QL.Theme.Wash(0.16) }
		for _, tex in ipairs(c.track) do tex:SetVertexColor(t[1], t[2], t[3], (t[4] or 1) * alpha) end
		c.knob:ClearAllPoints()
		if modern then c.knob:SetPoint("RIGHT", c, "RIGHT", on and -9 or -31, 0)
		else c.knob:SetPoint("LEFT", c, "LEFT", on and 17 or 3, 0) end
		local k = on and 1 or 0.72
		c.knob:SetVertexColor(k, k, k, alpha)
	end
end

local function check(name, x, y, onClick, kind)
	local T, C = QL.Theme, QL.Theme.C
	local c = CreateFrame("CheckButton", name, root)
	place(c, x, y)
	c:SetPoint("RIGHT", root, "RIGHT", -20, 0)
	indexEntry({ frame = c, y = y, kind = "setting" })
	c:SetHeight(24)
	c:SetScript("OnClick", function(self, ...)
		onClick(self, ...)
		paintCheck(self)
	end)
	c.qlKind = kind
	c.hover = c:CreateTexture(nil, "BACKGROUND")
	c.hover:SetTexture(T.WHITE)
	c.hover:SetAllPoints()
	c.hover:SetVertexColor(QL.Theme.Wash(0))
	if kind == "radio" then
		c.ring = c:CreateTexture(nil, "ARTWORK")
		c.ring:SetTexture(MEDIA .. "ring")
		c.ring:SetSize(16, 16)
		c.ring:SetPoint("LEFT", 4, 0)
		c.dot = c:CreateTexture(nil, "OVERLAY")
		c.dot:SetTexture(MEDIA .. "disc")
		c.dot:SetSize(8, 8)
		c.dot:SetPoint("CENTER", c.ring, "CENTER")
		c.Text = T.Text(c, 12, C.text)
		c.Text:SetPoint("LEFT", 28, 0)
	else
		local capL = c:CreateTexture(nil, "ARTWORK")
		local capR = c:CreateTexture(nil, "ARTWORK")
		local mid = c:CreateTexture(nil, "ARTWORK")
		capL:SetTexture(MEDIA .. "disc")
		capR:SetTexture(MEDIA .. "disc")
		mid:SetTexture(T.WHITE)
		if modern then
			-- the new look: a pill switch at the row's right end, the label on the left
			capL:SetSize(22, 22); capR:SetSize(22, 22); mid:SetSize(22, 22)
			capR:SetPoint("RIGHT", c, "RIGHT", -6, 0)
			capL:SetPoint("RIGHT", c, "RIGHT", -28, 0)
			mid:SetPoint("RIGHT", c, "RIGHT", -17, 0)
		else
			capL:SetSize(16, 16); capR:SetSize(16, 16); mid:SetSize(14, 16)
			capL:SetPoint("LEFT", 0, 0)
			capR:SetPoint("LEFT", 16, 0)
			mid:SetPoint("LEFT", 8, 0)
		end
		c.track = { capL, capR, mid }
		c.knob = c:CreateTexture(nil, "OVERLAY")
		c.knob:SetTexture(MEDIA .. "disc")
		c.knob:SetSize(modern and 16 or 12, modern and 16 or 12)
		c.Text = T.Text(c, modern and 13 or 12, C.text)
		c.Text:SetPoint("LEFT", modern and 2 or 42, 0)
	end
	c.Text:SetPoint("RIGHT", c, "RIGHT", (modern and kind ~= "radio") and -64 or -4, 0)
	local setChecked, setEnabled = c.SetChecked, c.SetEnabled
	c.SetChecked = function(self, v) setChecked(self, v); paintCheck(self) end
	c.SetEnabled = function(self, v)
		setEnabled(self, v)
		self.qlDisabled = not v
		paintCheck(self)
	end
	c:SetScript("OnEnter", function(self) if not self.qlDisabled then self.hover:SetVertexColor(QL.Theme.Wash(0.05)) end end)
	c:SetScript("OnLeave", function(self) self.hover:SetVertexColor(QL.Theme.Wash(0)) end)
	paintCheck(c)
	return c
end

-- Radio-like checks for one setting: { {mode, label}, ... }
local function radios(prefix, list, key, y)
	local out = {}
	for i, m in ipairs(list) do
		out[i] = check(prefix .. i, 26, y, function() QL.Set(key, m.mode); QL.RefreshOptions() end, "radio")
		y = y - 26
	end
	return out, y
end

-- A colour swatch beside a check: picking a colour also selects "custom" for modeKey.
local function swatch(name, beside, colorKey, modeKey)
	local T = QL.Theme
	local sw = CreateFrame("Button", name, root)
	sw:SetSize(22, 22)
	sw:SetPoint("LEFT", beside, "LEFT", 170, 0)
	T.Fill(sw, { 0.8, 0.8, 0.8, 1 }, "BACKGROUND")
	sw.fill = sw:CreateTexture(nil, "ARTWORK")
	sw.fill:SetTexture(T.WHITE)
	sw.fill:SetPoint("TOPLEFT", 2, -2); sw.fill:SetPoint("BOTTOMRIGHT", -2, 2)
	sw:SetScript("OnClick", function()
		local cur = type(QL.DB()[colorKey]) == "table" and QL.DB()[colorKey] or { 1, 1, 1 }
		pickColor(cur[1] or 1, cur[2] or 1, cur[3] or 1, function(r, g, b)
			QL.DB()[modeKey] = "custom"
			QL.Set(colorKey, { r, g, b }) -- a new table: never write into the defaults
			QL.RefreshOptions()
		end)
	end)
	sw:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(L("Pick a colour"), 1, 1, 1)
		tip:Show()
	end)
	sw:SetScript("OnLeave", function() QL.Tip():Hide() end)
	return sw
end

-- A slider for a numeric setting, showing its value in the label above it. Sizes by default
-- (5% steps, "Size: 120%"); opts = { step, text = function(v) -> label, ends = function(v) -> "" }.
local function sizeText(v) return L("Size: %d%%"):format(math.floor(v * 100 + 0.5)) end
local function percent(v) return ("%d%%"):format(v * 100) end

local function slider(name, key, min, max, y, sizeLabel, opts)
	local T = QL.Theme
	opts = opts or {}
	local step = opts.step or 0.05
	local textOf = opts.text or sizeText
	local ends = opts.ends or percent
	local s = CreateFrame("Slider", name, root)
	s:SetOrientation("HORIZONTAL")
	s:SetSize(SLIDER_W, 16)
	place(s, 26, y)
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
	s:EnableMouse(true)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetTexture(T.WHITE)
	track:SetPoint("LEFT"); track:SetPoint("RIGHT")
	track:SetHeight(4)
	track:SetVertexColor(QL.Theme.Wash(0.18))
	s.track = track
	s.fill = s:CreateTexture(nil, "ARTWORK")
	s.fill:SetTexture(T.WHITE)
	s.fill:SetPoint("LEFT")
	s.fill:SetSize(1, 4)
	local ac = T.C.accent
	s.fill:SetVertexColor(ac[1], ac[2], ac[3], 1)
	s:SetThumbTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	local thumb = s.GetThumbTexture and s:GetThumbTexture()
	if type(thumb) == "table" then
		thumb:SetSize(14, 14)
		thumb:SetVertexColor(0.95, 0.97, 1, 1)
	end
	if s.SetHitRectInsets then s:SetHitRectInsets(0, 0, -8, -8) end
	local function paintFill(v)
		local frac = (max > min) and math.max(0, math.min(1, (v - min) / (max - min))) or 0
		s.fill:SetWidth(math.max(1, SLIDER_W * frac))
	end
	s.paintFill = paintFill
	s.low = T.Text(root, 10, T.C.dim)
	s.low:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
	s.low:SetText(ends(min))
	s.high = T.Text(root, 10, T.C.dim)
	s.high:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
	s.high:SetText(ends(max))
	s:SetScript("OnValueChanged", function(self, v)
		if self.updating then return end
		v = math.floor(math.max(min, math.min(max, v or 1)) / step + 0.5) * step
		paintFill(v)
		if v ~= QL.DB()[key] then
			QL.Set(key, v)
			sizeLabel:SetText(textOf(v))
		end
	end)
	s.text = textOf
	return s
end

local function offsetText(v)
	v = math.floor(v + 0.5)
	if v == 0 then return L("Horizontal shift: none") end
	return L("Horizontal shift: %+d px"):format(v)
end
local function pixels(v) return ("%+d"):format(v) end

-- The Blizzard theme: the game's options slider (its UI-SliderBar backdrop and thumb, as
-- OptionsSliderTemplate draws them); the flat track, fill and round thumb otherwise.
local SLIDER_BACKDROP = {
	bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
	edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
	tile = true, tileSize = 8, edgeSize = 8,
	insets = { left = 3, right = 3, top = 6, bottom = 6 },
}
local function paintSlider(s)
	local T = QL.Theme
	local on = T.Skinned and T.Skinned() and T.BackdropReady and T.BackdropReady(s) or false
	if not on and not s.qlSkin then return end
	if s.SetBackdrop then pcall(s.SetBackdrop, s, on and SLIDER_BACKDROP or nil) end
	if s.track then s.track:SetShown(not on) end
	if s.fill then s.fill:SetShown(not on) end
	local thumb = s.GetThumbTexture and s:GetThumbTexture()
	if on then
		s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
		thumb = s.GetThumbTexture and s:GetThumbTexture()
		if type(thumb) == "table" then thumb:SetSize(32, 32); thumb:SetVertexColor(1, 1, 1, 1) end
	else
		s:SetThumbTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
		thumb = s.GetThumbTexture and s:GetThumbTexture()
		if type(thumb) == "table" then thumb:SetSize(14, 14); thumb:SetVertexColor(0.95, 0.97, 1, 1) end
	end
	s:SetHeight(on and 17 or 16)
	s.qlSkin = on or nil
end

local function setSlider(s, value)
	s.updating = true
	s:SetValue(value)
	s.updating = nil
	if s.paintFill then s.paintFill(tonumber(value) or 0) end
	paintSlider(s)
end

-- Refresh ------------------------------------------------------------------------------------------

local function enabled(row, db)
	-- a map-icon setting with nothing to do while Questie draws the quest icons (Details.lua)
	if row.questieOff and QL.LeaveMapsToQuestie and QL.LeaveMapsToQuestie() then return false end
	-- and the one that hands them to Questie, while Questie is not there
	if row.questieOnly and not (QL.QuestieLoaded and QL.QuestieLoaded()) then return false end
	if row.parent then return db[row.parent] ~= false end
	if row.parentOff then return db[row.parentOff] == false end
	return true
end

local function showPage(id)
	local C = QL.Theme.C
	for pid, page in pairs(pages) do page:SetShown(pid == id) end
	for _, b in ipairs(navButtons) do
		local on = b.pageId == id
		b.active = on
		QL.Theme.Color(b.bg, on and C.rowActive or { 0, 0, 0, 0 })
		b.bar:SetShown(on)
		b.label:SetTextColor(unpack(on and C.text or C.muted))
		if b.icon then
			local ic = on and C.accent or C.muted
			b.icon:SetVertexColor(ic[1], ic[2], ic[3], on and 1 or 0.9)
		end
		-- the Blizzard theme: the game's quest-log highlight behind the chosen page (and, fainter,
		-- under the mouse) in place of the flat ground and accent bar
		local skinned = QL.Theme.Skinned and QL.Theme.Skinned() or false
		if skinned and not b.bzSel then
			b.bzSel = b:CreateTexture(nil, "BACKGROUND", nil, 2)
			b.bzSel:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
			b.bzSel:SetAllPoints()
			if b.bzSel.SetBlendMode then b.bzSel:SetBlendMode("ADD") end
			b.bzHover = b:CreateTexture(nil, "HIGHLIGHT")
			b.bzHover:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
			b.bzHover:SetAllPoints()
			if b.bzHover.SetBlendMode then b.bzHover:SetBlendMode("ADD") end
		end
		if b.bzSel then
			b.bzSel:SetShown(skinned and on)
			b.bzSel:SetVertexColor(1, 0.82, 0, 0.55)
			b.bzHover:SetShown(skinned)
			b.bzHover:SetVertexColor(1, 0.82, 0, 0.25)
		end
		if skinned then
			b.bar:Hide()
			QL.Theme.Color(b.bg, { 0, 0, 0, 0 })
		end
	end
	local page = pages[id]
	if page and panel and panel.scroll then
		-- back to the top only when the page changes: a refresh (a slider moving) keeps the place
		if panel.shownPage ~= id then panel.scroll:SetVerticalScroll(0) end
		panel.shownPage = id
		relayout(page)
		panel.scroll:SetContentHeight(page.contentHeight or 400)
		-- the client sizes wrapped texts once they are drawn: measure again a moment later
		if C_Timer and C_Timer.After then
			C_Timer.After(0.05, function()
				if panel.shownPage == id and page:IsShown() then
					relayout(page)
					panel.scroll:SetContentHeight(page.contentHeight or 400)
				end
			end)
		end
	end
end

local function refresh()
	if not panel then return end
	local db = QL.DB()
	local T, C = QL.Theme, QL.Theme.C
	QL.SetFont(panel.title, 15)
	panel.title:SetText(L("Quest Lineage"))
	if panel.search then panel.search:SetPlaceholder(L("Search settings")) end
	panel.version:SetText(QL.version or "")
	if panel.brand then panel.brand:Refresh() end
	for _, t in ipairs(texts) do
		T.SetFont(t.fs, t.size, t.bold)
		t.fs:SetText(L(t.en))
	end
	for _, b in ipairs(navButtons) do b.label:SetText(L(b.title)) end
	for _, h in ipairs(panel.sectionHeads or {}) do h.fs:SetText(L(h.en):upper()) end
	if themeUI.previewButton then themeUI.previewButton:SetLabel(L("Point")) end
	if dungeonUI.open then dungeonUI.open:SetLabel(L("Open the dungeon map")) end
	if barUI.previewUpdate then barUI.previewUpdate() end
	for i, row in ipairs(ROWS) do
		local c = checks[i]
		if row.build then
			-- drawn by itself (the route line preview redraws every frame while shown)
		elseif row.choice then
			c.label:SetText(L(row.label))
			local cur = db[row.key]
			if cur == nil then cur = QL.defaults[row.key] end
			for n, ch in ipairs(row.choice) do
				setLabel(c[n], L(ch.label))
				c[n]:SetChecked(cur == ch.value)
			end
		elseif row.slider then
			local v = math.floor(tonumber(db[row.key]) or QL.defaults[row.key] or row.slider.min)
			setSlider(c, v)
			c.label:SetText(L(row.slider.text):format(v))
			local on = enabled(row, db)
			c:SetEnabled(on)
			c.label:SetTextColor(unpack(on and C.text or C.dim))
			c.note:SetTextColor(unpack(on and C.muted or C.dim))
		else
		local fs = setLabel(c, L(row.label), 13)
		if row.lang then
			c:SetChecked(db.lang == "tr")
			c:SetEnabled(QL.HasWoWTR())
			local v = QL.HasWoWTR() and 1 or 0.5
			if fs then fs:SetTextColor(v, v, v) end
		else
			c:SetChecked(db[row.key] and true or false)
			local on = enabled(row, db)
			c:SetEnabled(on)
			if fs then fs:SetTextColor(unpack(on and C.text or C.dim)) end
			if c.note then c.note:SetTextColor(unpack(on and C.muted or C.dim)) end
		end
		end
	end

	if tourUI.button then tourUI.button:SetLabel(L("Start the tour")) end
	if newsUI.button then newsUI.button:SetLabel(L("What's new")) end
	-- the route line's own colour
	if lineUI.swatch then
		local lc = type(db.routeLineColor) == "table" and db.routeLineColor or QL.Theme.C.accent
		lineUI.swatch.fill:SetVertexColor(lc[1] or 1, lc[2] or 1, lc[3] or 1, 1)
	end
	if lineUI.box and lineUI.box.caption then lineUI.box.caption:SetText(L("Preview")) end

	-- theme
	if themeUI.radios then
		for i, th in ipairs(QL.Theme.THEMES) do
			setLabel(themeUI.radios[i], L(th.label))
			-- the new interface has its own look: a theme chosen here waits until it is switched off
			local own = db.newUI == true
			themeUI.radios[i]:SetChecked(own and th.id == "modern" or (not own and (db.theme or "night") == th.id))
			themeUI.radios[i]:SetAlpha(own and th.id ~= "modern" and 0.4 or 1)
		end
		themeUI.note:SetText(db.newUI == true and L("The new interface has its own look. The theme you chose comes back when you switch it off (Settings > General > Interface).") or L("The colours of every QuestLineage window; they change as you click. Blizzard also dresses the windows, tooltips, buttons, boxes and sliders in the game's own frames."))
	end

	-- the "Where?" bar's icons
	if barUI.icons then
		local active = QL.QuickBarActive()
		local on = db.quickBar ~= false
		for i, svc in ipairs(QL.SERVICES) do
			local c = barUI.icons[i]
			local fs = setLabel(c, L(svc.label))
			c:SetChecked(active[svc.key] and true or false)
			c:SetEnabled(on)
			if fs then fs:SetTextColor(unpack(on and C.text or C.dim)) end
		end
		barUI.reset:SetLabel(L("Reset position"))
	end

	-- length unit
	if unitUI.radios then
		for i, m in ipairs(UNITS) do
			setLabel(unitUI.radios[i], L(m.label))
			unitUI.radios[i]:SetChecked(QL.DistanceUnit() == m.mode)
		end
	end

	-- font
	if fontUI.radios then
		for i, m in ipairs(fontUI.list) do
			setLabel(fontUI.radios[i], L(m.label))
			fontUI.radios[i]:SetChecked((db.fontFace or "inter") == m.mode)
		end
	end

	-- arrow
	local a = arrowUI
	if a.colorLabel then
		for i, m in ipairs(ARROW_STYLES) do
			if a.styles[i] then
				setLabel(a.styles[i], L(m.label))
				a.styles[i]:SetChecked((db.arrowStyle or "theme") == m.mode)
			end
		end
		for i, m in ipairs(ARROW_COLORS) do
			setLabel(a.modes[i], L(m.label))
			a.modes[i]:SetChecked((db.arrowColorMode or "direction") == m.mode)
		end
		local c = type(db.arrowColor) == "table" and db.arrowColor or { 1, 1, 1 }
		a.swatch.fill:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
		local scale = tonumber(db.arrowScale) or 1
		setSlider(a.slider, scale)
		a.sizeLabel:SetText(L("Size: %d%%"):format(math.floor(scale * 100 + 0.5)))
		setLabel(a.glow, L("Glow behind the arrow"))
		a.glow:SetChecked(db.arrowGlow ~= false)
		a.reset:SetLabel(L("Reset positions"))
	end
	if gearUI.open then
		gearUI.open:SetLabel(L("Open the gear window"))
		gearUI.reset:SetLabel(L("Reset the panel's position"))
	end

	-- nameplates
	local p = plateUI
	if p.on then
		local on = db.nameplates ~= false
		setLabel(p.on, L("Quest counters on nameplates"))
		p.on:SetChecked(on)
		for i, m in ipairs(PLATE_ICONS) do
			setLabel(p.icons[i], L(m.label))
			p.icons[i]:SetChecked((db.plateIcon or "item") == m.mode)
			p.icons[i]:SetEnabled(on)
		end
		for i, m in ipairs(PLATE_SIDES) do
			setLabel(p.sides[i], L(m.label))
			p.sides[i]:SetChecked((db.plateSide or "left") == m.mode)
			p.sides[i]:SetEnabled(on)
		end
		for i, m in ipairs(PLATE_COLORS) do
			setLabel(p.colors[i], L(m.label))
			p.colors[i]:SetChecked((db.plateColorMode or "status") == m.mode)
			p.colors[i]:SetEnabled(on)
		end
		local c = type(db.plateColor) == "table" and db.plateColor or { 1, 1, 1 }
		p.swatch.fill:SetVertexColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
		local scale = tonumber(db.plateScale) or 1
		setSlider(p.slider, scale)
		p.sizeLabel:SetText(L("Size: %d%%"):format(math.floor(scale * 100 + 0.5)))
		local dx = tonumber(db.plateOffsetX) or 0
		setSlider(p.offset, dx)
		p.offsetLabel:SetText(offsetText(dx))
		setLabel(p.count, L("Show the counter (3/8)"))
		p.count:SetChecked(db.plateCount ~= false)
		p.count:SetEnabled(on)
		setLabel(p.droppers, L("Also on creatures that drop an item you collect"))
		p.droppers:SetChecked(db.plateDroppers ~= false)
		p.droppers:SetEnabled(on)
		if p.previewUpdate then p.previewUpdate() end
	end
	if panel.searchText and panel.searchText ~= "" and QL.RenderOptionsSearch then
		QL.RenderOptionsSearch(panel.searchText)
	else
		local id = db.optionsPage
		if not pages[id] then id = "general" end
		showPage(id)
	end
end
QL.RefreshOptions = refresh

-- Pages -------------------------------------------------------------------------------------------

-- The plain rows of one page, under their group headings.
local function buildRows(pageId, y)
	-- rows grouped by group, the groups in the order they first appear (rows can be added at the
	-- end of ROWS without renumbering the frames)
	local groups, byGroup = {}, {}
	for i, row in ipairs(ROWS) do
		if row.page == pageId then
			if not byGroup[row.group] then byGroup[row.group] = {}; groups[#groups + 1] = row.group end
			table.insert(byGroup[row.group], i)
		end
	end
	-- a page may name its groups' order (PAGES[n].groups); groups it does not name follow
	for _, def in ipairs(PAGES) do
		if def.id == pageId and def.groups then
			local named, rest = {}, {}
			for _, g in ipairs(def.groups) do if byGroup[g] then named[#named + 1] = g end end
			local inNamed = {}
			for _, g in ipairs(named) do inNamed[g] = true end
			for _, g in ipairs(groups) do if not inNamed[g] then rest[#rest + 1] = g end end
			groups = named
			for _, g in ipairs(rest) do groups[#groups + 1] = g end
		end
	end
	local order = {}
	for _, g in ipairs(groups) do for _, i in ipairs(byGroup[g]) do order[#order + 1] = i end end
	local group, prevToggle
	for _, i in ipairs(order) do
		local row = ROWS[i]
		do
			if row.group ~= group then
				if group then y = y - 8 end
				group = row.group
				prevToggle = nil
				y = groupHeading(y, group)
			end
			local x = (row.parent or row.parentOff) and 40 or 16
			if row.build then
				-- a row that draws itself (a preview): it returns where the next row starts
				y = row.build(y, x, i)
			elseif row.choice then
				-- one radio per value under a label, then the note
				local lbl = label(y)
				place(lbl, x + 4, y)
				y = y - 24
				local list = { label = lbl }
				for n, ch in ipairs(row.choice) do
					list[n] = check("QuestLineageOption" .. i .. "_" .. n, x + 6, y, function()
						QL.Set(row.key, ch.value)
						refresh()
					end, "radio")
					y = y - 26
				end
				list.note = text(y - 2, row.note, 11, QL.Theme.C.muted, x + 4)
				checks[i] = list
				local owner = indexEntry({ frame = lbl, en = row.label, y = y, kind = "setting" })
				for n = 1, #row.choice do if entryOf[list[n]] then entryOf[list[n]].owner = owner end end
				if entryOf[list.note] then entryOf[list.note].owner = owner end
				y = y - 48
			elseif row.slider then
				local sl = row.slider
				local lbl = label(y)
				place(lbl, x + 4, y)
				local s = slider("QuestLineageOption" .. i, row.key, sl.min, sl.max, y - 22, lbl,
					{ step = sl.step or 1, text = function(v) return L(sl.text):format(math.floor(v + 0.5)) end, ends = function(v) return tostring(v) end })
				place(s, x + 10, y - 22)
				s.label = lbl
				s.note = text(y - 56, row.note, 11, QL.Theme.C.muted, x + 4)
				checks[i] = s
				local owner = indexEntry({ frame = lbl, en = row.label, y = y, kind = "setting" })
				if entryOf[s.note] then entryOf[s.note].owner = owner end
				y = y - 84
			else
			-- the new look: a hairline between the rows of a group
			if modern and not row.build and prevToggle and prevToggle.group == row.group then
				local sep = root:CreateTexture(nil, "BORDER")
				sep:SetTexture(QL.Theme.WHITE)
				sep:SetHeight(1)
				place(sep, 24, y + 6)
				sep:SetPoint("RIGHT", root, "RIGHT", -24, 0)
				QL.Theme.Color(sep, QL.Theme.C.line)
			end
			prevToggle = { group = row.group }
			local c = check("QuestLineageOption" .. i, x, y, function(self)
				if row.lang then
					QL.Set("lang", self:GetChecked() and "tr" or "en")
				else
					QL.Set(row.key, self:GetChecked() and true or false)
				end
				refresh()
			end)
			c.note = text(y - 24, row.note, 11, QL.Theme.C.muted, x + (modern and 2 or 42))
			-- a setting that depends on another: a thin line on its left, from its switch to its note
			if row.parent or row.parentOff then
				local guide = root:CreateTexture(nil, "BORDER")
				guide:SetTexture(QL.Theme.WHITE)
				guide:SetWidth(2)
				guide:SetPoint("TOPLEFT", c, "TOPLEFT", -12, -2)
				guide:SetPoint("BOTTOMLEFT", c.note, "BOTTOMLEFT", modern and -14 or -54, 0)
				QL.Theme.Color(guide, QL.Theme.C.lineSoft)
			end
			checks[i] = c
			if entryOf[c] then entryOf[c].en = row.label end
			if entryOf[c.note] then entryOf[c.note].owner = entryOf[c] end
			y = y - 52
			end
		end
	end
	return y
end

-- The theme: one radio per theme with a three-colour chip beside it; a click repaints every
-- QuestLineage window at once (QL.Theme.Switch, from the SETTING_CHANGED handler in Theme.lua).
buildThemeBlock = function(y)
	local T, C = QL.Theme, QL.Theme.C
	y = groupHeading(y - 8, "Theme")
	themeUI.note = text(y, "The colours of every QuestLineage window; they change as you click. Blizzard also dresses the windows, tooltips, buttons, boxes and sliders in the game's own frames.", 11, C.muted, 20)
	y = y - 24
	local list = {}
	for i, th in ipairs(T.THEMES) do list[i] = { mode = th.id, label = th.label } end
	themeUI.radios, y = radios("QuestLineageTheme", list, "theme", y)
	-- a chip of three colours beside each radio
	for i, th in ipairs(T.THEMES) do
		local colors = T.ThemeColors(th.id)
		local r = themeUI.radios[i]
		local x = 210
		for _, k in ipairs({ "card", "accent", "accent2" }) do
			local chip = r:CreateTexture(nil, "ARTWORK")
			chip:SetTexture(T.WHITE)
			T.keepColor[chip] = true
			chip:SetSize(14, 14)
			chip:SetPoint("LEFT", r, "LEFT", x, 0)
			local v = colors[k]
			chip:SetVertexColor(v[1], v[2], v[3], 1)
			x = x + 18
		end
	end
	return y - 44
end

-- The length unit: yards, metres or kilometres (General page, last group).
buildUnitBlock = function(y)
	y = groupHeading(y - 8, "Length unit")
	text(y, "Distances on the arrow, in lists and on the map; 1 yd is 0.91 m.", 11, QL.Theme.C.muted, 20)
	y = y - 24
	unitUI.radios, y = radios("QuestLineageUnit", UNITS, "distanceUnit", y)
	return y - 8
end

-- The text font: one radio per face (the theme's list), under the "Text and size" group.
local function buildFontBlock(y)
	y = groupHeading(y - 4, "Text font")
	local list = {}
	for i, f in ipairs(QL.Theme.FONT_FACES) do list[i] = { mode = f.id, label = f.label } end
	fontUI.list = list
	fontUI.radios, y = radios("QuestLineageFont", list, "fontFace", y)
	fontUI.note = text(y - 2, "Inter has every Turkish letter; the game's own fonts may show broken letters in Turkish.", 11, QL.Theme.C.muted, 20)
	return y - 40
end

local function buildArrowPage(y)
	local a = arrowUI
	y = groupHeading(y, "Look")
	text(y, "The arrow turns here as a preview while the settings are open. Drag it to move it.", 11, QL.Theme.C.muted, 20)
	y = y - 30
	if modern then
		-- the new interface: the round plate and a card, always (no style to choose)
		a.styleLabel = text(y, "The arrow sits on a round plate with a card under it: the quest, the distance, the time and what to do there.", 11, QL.Theme.C.muted, 20)
		a.styles = {}
		y = y - 40
	else
		a.styleLabel = text(y, "Style", 12, QL.Theme.C.text, 20)
		y = y - 20
		a.styles, y = radios("QuestLineageArrowStyle", ARROW_STYLES, "arrowStyle", y)
		y = y - 8
	end
	a.colorLabel = text(y, "Colour", 12, QL.Theme.C.text, 20)
	y = y - 20
	a.modes, y = radios("QuestLineageArrowMode", ARROW_COLORS, "arrowColorMode", y)
	a.swatch = swatch("QuestLineageArrowSwatch", a.modes[3], "arrowColor", "arrowColorMode")
	y = y - 8
	a.sizeLabel = label(y); y = y - 22
	a.slider = slider("QuestLineageArrowScale", "arrowScale", 0.5, 2, y, a.sizeLabel); y = y - 40
	a.glow = check("QuestLineageArrowGlow", 16, y, function(self) QL.Set("arrowGlow", self:GetChecked() and true or false); refresh() end)
	y = y - 44
	y = buildRows("arrow", y)
	y = groupHeading(y - 4, "Position")
	text(y, "Puts the arrow and the \"Where?\" bar back at the top of the screen.", 11, QL.Theme.C.muted, 20)
	y = y - 24
	local r = Btn(root, 170, 26)
	place(r, 20, y)
	r:SetScript("OnClick", function()
		if QL.ResetArrowPosition then QL.ResetArrowPosition() end
		if QL.ResetQuickBarPosition then QL.ResetQuickBarPosition() end
	end)
	a.reset = r
	_G.QuestLineageArrowReset = r
	return y - 44
end

-- The route line preview: a small dark card with a sample way from you to the next point, bending as a
-- walking path does, its last stretch an estimate (dashed and faint, as on the maps), drawn with the
-- chosen style, colour, thickness, spacing, edge and opacity (QL.RouteGeom.Pieces, QL.RouteLineOpts),
-- moving like on the maps. The colour swatch sits beside "My own colour".
local function drawLinePreview(box)
	local style, w = QL.RouteLineLook()
	local o = QL.RouteLineOpts and QL.RouteLineOpts() or { spacing = 1, outline = 0, animate = true, worldAlpha = 1 }
	local G = QL.RouteGeom
	for _, pool in ipairs({ box.lines, box.dots, box.arrows }) do for _, x in ipairs(pool) do x:Hide() end end
	local nl, nd, na = 0, 0, 0
	local W = box:GetWidth() or 300
	if W < 120 then W = 300 end
	-- a winding way: you on the left, the next point on the right; the last stretch has no known path
	local pts = {}
	local n = 9
	for k = 0, n do
		local f = k / n
		pts[#pts + 1] = { 18 + (W - 40) * f * 0.86, -34 - 12 * math.sin(f * math.pi * 1.6) }
	end
	local stop = { W - 22, -30, guess = true }
	pts[#pts + 1] = stop
	local c, fade = QL.RouteLineColor(1)
	local alpha = fade * (o.worldAlpha or 1)
	local moving = o.animate and QL.RouteLineMoves(style)
	local phase = moving and (box.clock * 22 * w) or 0
	local pieces = G and G.Pieces(pts, style, w, phase, 0, o) or {}
	for _, pc in ipairs(pieces) do
		local col = pc.color or c
		if pc.kind == "line" then
			nl = nl + 1
			local l = box.lines[nl]
			if not l then l = box:CreateLine(nil, "ARTWORK"); box.lines[nl] = l end
			if l.SetDrawLayer then l:SetDrawLayer((pc.glow or pc.outline) and "BORDER" or "ARTWORK") end
			l:SetThickness(pc.thick)
			l:SetColorTexture(col[1], col[2], col[3], pc.alpha * alpha)
			l:SetStartPoint("TOPLEFT", box, pc.x1, pc.y1)
			l:SetEndPoint("TOPLEFT", box, pc.x2, pc.y2)
			l:Show()
		else
			local t
			if pc.kind == "dot" then
				nd = nd + 1
				t = box.dots[nd]
				if not t then t = box:CreateTexture(nil, "OVERLAY"); t:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc"); box.dots[nd] = t end
				if t.SetDrawLayer then t:SetDrawLayer(pc.outline and "ARTWORK" or "OVERLAY") end
			else
				na = na + 1
				t = box.arrows[na]
				if not t then t = box:CreateTexture(nil, "OVERLAY"); t:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\arrow"); box.arrows[na] = t end
				if t.SetRotation then t:SetRotation(pc.angle or 0) end
			end
			t:SetSize(pc.size, pc.size)
			t:SetVertexColor(col[1], col[2], col[3], pc.alpha * alpha)
			t:ClearAllPoints()
			t:SetPoint("CENTER", box, "TOPLEFT", pc.x, pc.y)
			t:Show()
		end
	end
	-- glowing: a light flowing along the way
	if style == "glow" and o.animate and G then
		local len = G.Length(pts)
		local f = (box.clock * 0.6) % 1
		local x, y = G.At(pts, f * len)
		nd = nd + 1
		local t = box.dots[nd]
		if not t then t = box:CreateTexture(nil, "OVERLAY"); t:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc"); box.dots[nd] = t end
		t:SetSize(7 * w, 7 * w)
		t:SetVertexColor(c[1], c[2], c[3], alpha * (0.4 + 0.6 * math.sin(f * math.pi)))
		t:ClearAllPoints()
		t:SetPoint("CENTER", box, "TOPLEFT", x, y)
		t:Show()
	end
	-- the next point (only it: the maps draw no later stops)
	local C = QL.Theme.HUD or QL.Theme.C
	box.stop1.ring:SetVertexColor(c[1], c[2], c[3], 1)
	box.stop1:ClearAllPoints()
	box.stop1:SetPoint("CENTER", box, "TOPLEFT", stop[1], stop[2])
	box.stop2:Hide()
	box.you:ClearAllPoints()
	box.you:SetPoint("CENTER", box, "TOPLEFT", pts[1][1], pts[1][2])
	box.you:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	QL.routeLinePreviewDrawn = { lines = nl, dots = nd, arrows = na, style = style }
end

buildLinePreview = function(y, x, i)
	local T, C = QL.Theme, QL.Theme.C
	local box = CreateFrame("Frame", "QuestLineageRouteLinePreview", root)
	place(box, x + 4, y - 4)
	box:SetPoint("RIGHT", root, "RIGHT", -24, 0)
	box:SetHeight(60)
	T.Fill(box, C.canvas)
	T.Border(box, C.line)
	box.caption = T.Text(box, 9, C.dim, nil, true)
	box.caption:SetPoint("TOPLEFT", 6, -4)
	box.lines, box.dots, box.arrows = {}, {}, {}
	box.clock = 0
	local function stop(n)
		local b = CreateFrame("Frame", nil, box)
		b:SetSize(16, 16)
		b:SetFrameLevel(box:GetFrameLevel() + 3)
		b.disc = b:CreateTexture(nil, "ARTWORK")
		b.disc:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
		b.disc:SetAllPoints()
		b.disc:SetVertexColor(QL.Theme.PanelA(0.95))
		b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
		b.ring:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\ring")
		b.ring:SetAllPoints()
		b.num = T.Text(b, 9, C.text, nil, true)
		b.num:SetPoint("CENTER", 0, 0)
		b.num:SetText(tostring(n))
		return b
	end
	box.stop1, box.stop2 = stop(1), stop(2)
	box.you = box:CreateTexture(nil, "OVERLAY")
	box.you:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	box.you:SetSize(9, 9)
	box:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		self.since = (self.since or 0) + (elapsed or 0)
		if self.since < 0.033 then return end
		self.since = 0
		pcall(drawLinePreview, self)
	end)
	box:SetScript("OnShow", function(self) pcall(drawLinePreview, self) end)
	lineUI.box = box
	pcall(drawLinePreview, box)
	-- the swatch beside "My own colour"
	for j, row in ipairs(ROWS) do
		if row.key == "routeLineColorMode" and checks[j] and checks[j][2] then
			lineUI.swatch = swatch("QuestLineageRouteLineSwatch", checks[j][2], "routeLineColor", "routeLineColorMode")
		end
	end
	return y - 76
end
QL.DrawRouteLinePreview = function() if lineUI.box then pcall(drawLinePreview, lineUI.box) end end

-- Appearance: a small QuestLineage card drawn with the theme, the font and the window size you pick
-- (it changes as you click: the theme repaints every QuestLineage frame, this one too).
local function buildThemePreview(y)
	local T, C = QL.Theme, QL.Theme.C
	local box = CreateFrame("Frame", "QuestLineageThemePreview", root)
	place(box, 28, y - 2)
	box:SetPoint("RIGHT", root, "RIGHT", -28, 0)
	box:SetHeight(86)
	T.Fill(box, C.bg)
	T.Border(box, C.line)
	local stripe = box:CreateTexture(nil, "ARTWORK")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	local kicker = T.Text(box, 10, C.accent, nil, true)
	kicker:SetPoint("TOPLEFT", 14, -14)
	local title = T.Text(box, 15, C.text, nil, true)
	title:SetPoint("TOPLEFT", kicker, "BOTTOMLEFT", 0, -3)
	local sub = T.Text(box, 11, C.muted)
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	texts[#texts + 1] = { fs = kicker, en = "DO NOW", size = 10, bold = true }
	texts[#texts + 1] = { fs = title, en = "The Gathering", size = 15, bold = true }
	texts[#texts + 1] = { fs = sub, en = "Lv 5  ·  2/3 objectives  ·  450 XP", size = 11 }
	local bar = T.Bar(box, 4)
	bar:SetPoint("BOTTOMLEFT", 14, 12)
	bar:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -124, 12)
	bar:SetValue(0.66)
	local b = Btn(box, 96, 24)
	b:SetPoint("BOTTOMRIGHT", -12, 8)
	b:SetActive(true)
	themeUI.preview, themeUI.previewButton = box, b
	return y - 100
end

-- Dungeons: what finding your place does, and the dungeon map window.
local function buildDungeonExtras(y)
	local T, C = QL.Theme, QL.Theme.C
	y = groupHeading(y - 4, "The dungeon map")
	dungeonUI.note = text(y, "To find your place, QuestLineage has the game track a few flight masters for a moment and works it out from their distances; your tracked quest or pin comes back right after. Draw your routes on the Dungeons tab's map.", 11, C.muted, 20)
	y = y - 42
	local b = Btn(root, 190, 26)
	place(b, 20, y)
	b:SetActive(true)
	b:SetScript("OnClick", function()
		if QL.ShowDungeonMapWindow then QL.ShowDungeonMapWindow() end
	end)
	dungeonUI.open = b
	_G.QuestLineageDungeonMapButton = b
	return y - 44
end

-- The gear page's buttons: open the gear window, put the auction panel back beside the auction house.

local function buildGearExtras(y)
	y = groupHeading(y - 4, "Windows")
	gearUI.note = text(y, "The gear window lists every slot, the quest rewards and the last auction scan (also /ql gear). The \"For you\" panel can be dragged; this puts it back beside the auction house.", 11, QL.Theme.C.muted, 20)
	y = y - 40
	local open = Btn(root, 170, 26)
	place(open, 20, y)
	open:SetScript("OnClick", function()
		if QL.ShowGearWindow then QL.ShowGearWindow() end
	end)
	local reset = Btn(root, 210, 26)
	reset:SetPoint("LEFT", open, "RIGHT", 10, 0)
	reset:SetScript("OnClick", function()
		QL.DB().ahPanelPoint = nil
		if QL.auctionPanel and QL.auctionPanel:IsShown() and QL.ShowAuctionPanel then QL.ShowAuctionPanel() end
		QL.Print(L("The \"For you\" panel is back beside the auction house."), "success")
	end)
	gearUI.open, gearUI.reset = open, reset
	_G.QuestLineageGearOpen, _G.QuestLineageGearReset = open, reset
	return y - 44
end

-- A sample nameplate pair (the current quest's creature and another quest's) that follows the
-- settings below it: side, shift, colour, size, counter. Positions as Plates.lua's placeBadge.
local function buildBarExtras(y)
	local T = QL.Theme
	-- a sample of the bar: the icons picked below, at the size, opacity and direction set above
	y = groupHeading(y, "Preview")
	local box = CreateFrame("Frame", "QuestLineageBarPreview", root)
	place(box, 20, y)
	box:SetPoint("RIGHT", root, "RIGHT", -20, 0)
	box:SetHeight(110)
	T.Fill(box, T.C.canvas)
	T.Border(box, T.C.line)
	local barF = CreateFrame("Frame", nil, box)
	barF.bg = T.Fill(barF, T.C.card)
	T.Border(barF, T.C.line)
	barF.icons = {}
	barUI.preview = barF
	barUI.previewUpdate = function()
		local db = QL.DB()
		local active = QL.QuickBarActive and QL.QuickBarActive() or {}
		local list = {}
		for _, svc in ipairs(QL.SERVICES or {}) do if active[svc.key] then list[#list + 1] = svc end end
		local vertical = db.quickBarVertical == true
		local scale = (tonumber(db.quickBarScale) or 100) / 100
		local alpha = (tonumber(db.quickBarAlpha) or 100) / 100
		local size, gap = 24, 4
		local n = math.min(#list, vertical and 3 or 12)
		for i, svc in ipairs(list) do
			local ic = barF.icons[i]
			if not ic then
				ic = barF:CreateTexture(nil, "ARTWORK")
				ic:SetSize(size, size)
				barF.icons[i] = ic
			end
			-- the bar's own icon for it (the game's or QuestLineage's, setting quickBarGameIcons)
			local path, coords, full = "Interface\\AddOns\\QuestLineage\\Media\\svc_" .. (svc.icon or "more"), nil, false
			if QL.QuickBarIcon then path, coords, full = QL.QuickBarIcon(svc.key) end
			ic:SetTexture(path)
			if coords then ic:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
			elseif full then ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			else ic:SetTexCoord(0, 1, 0, 1) end
			ic:ClearAllPoints()
			if vertical then ic:SetPoint("TOP", barF, "TOP", 0, -6 - (i - 1) * (size + gap))
			else ic:SetPoint("LEFT", barF, "LEFT", 6 + (i - 1) * (size + gap), 0) end
			ic:SetShown(i <= n)
		end
		for i = #list + 1, #barF.icons do barF.icons[i]:Hide() end
		local len = 12 + math.max(1, n) * (size + gap) - gap
		if vertical then barF:SetSize(size + 12, len) else barF:SetSize(len, size + 12) end
		barF:SetScale(scale)
		barF.bg:SetAlpha(alpha)
		barF:ClearAllPoints()
		barF:SetPoint("CENTER", box, "CENTER", 0, 0)
		box:SetAlpha(db.quickBar ~= false and 1 or 0.4)
	end
	barUI.previewUpdate()
	y = y - 122
	y = groupHeading(y, "Icons on the bar")
	text(y, "Pick up to 12 icons. They keep this order; the \"...\" button always shows every category.", 11, T.C.muted, 20)
	y = y - 34
	barUI.icons = {}
	for i, svc in ipairs(QL.SERVICES) do
		barUI.icons[i] = check("QuestLineageBarIcon" .. i, 26, y, function(self)
			QL.SetQuickBarIcon(svc.key, self:GetChecked() and true or false)
			refresh()
		end)
		y = y - 26
	end
	y = groupHeading(y - 4, "Position")
	text(y, "Puts the bar back at the top of the screen.", 11, T.C.muted, 20)
	y = y - 24
	local r = Btn(root, 170, 26)
	place(r, 20, y)
	r:SetScript("OnClick", function() if QL.ResetQuickBarPosition then QL.ResetQuickBarPosition() end end)
	barUI.reset = r
	_G.QuestLineageBarReset = r
	return y - 44
end

local function buildPlatePreview(y)
	local T, C = QL.Theme, QL.Theme.C
	y = groupHeading(y, "Preview")
	local box = CreateFrame("Frame", nil, root)
	place(box, 20, y)
	box:SetPoint("RIGHT", root, "RIGHT", -20, 0)
	box:SetHeight(100)
	T.Fill(box, C.canvas)
	T.Border(box, C.line)
	local samples = {}
	local function sample(cx, name, counter, caption, current, kind, item)
		local sm = { current = current, counter = counter, kind = kind, item = item }
		sm.name = box:CreateFontString(nil, "OVERLAY")
		T.SetFont(sm.name, 11, false, "OUTLINE")
		sm.name:SetTextColor(1, 0.35, 0.3, 1)
		sm.name:SetPoint("CENTER", box, "TOPLEFT", cx, -30)
		sm.name:SetText(name)
		sm.bar = CreateFrame("Frame", nil, box)
		sm.bar:SetSize(100, 10)
		sm.bar:SetPoint("TOP", sm.name, "BOTTOM", 0, -3)
		T.Fill(sm.bar, { 0.04, 0.04, 0.04, 1 })
		local hp = sm.bar:CreateTexture(nil, "ARTWORK")
		hp:SetTexture(T.WHITE)
		hp:SetVertexColor(0.78, 0.16, 0.14, 1)
		hp:SetPoint("TOPLEFT", 1, -1)
		hp:SetSize(72, 8)
		sm.badge = CreateFrame("Frame", nil, box)
		sm.badge:SetSize(16, 16)
		sm.badge.icon = sm.badge:CreateTexture(nil, "OVERLAY")
		sm.badge.icon:SetTexture(MEDIA .. "quest_mark")
		sm.badge.icon:SetAllPoints()
		sm.badge.text = sm.badge:CreateFontString(nil, "OVERLAY")
		T.SetFont(sm.badge.text, 11, true, "OUTLINE")
		sm.badge.text:SetTextColor(1, 1, 1, 1)
		local cap = T.Text(box, 10, C.dim)
		cap:SetPoint("CENTER", box, "TOPLEFT", cx, -82)
		cap:SetJustifyH("CENTER")
		texts[#texts + 1] = { fs = cap, en = caption, size = 10 }
		samples[#samples + 1] = sm
	end
	sample(110, "Murloc Tidehunter", "3/8", "Current quest", true, "slay")
	-- the second sample drops what a quest collects: Murloc Fin (item 1468), its picture read from the
	-- game by its id, so the sample shows what a nameplate will (a fish while it is not known)
	sample(320, "Murloc Warrior", "1/4", "Another quest", false, "loot", 1468)
	plateUI.previewUpdate = function()
		local db = QL.DB()
		local mode = db.plateColorMode or "status"
		local side = db.plateSide or "left"
		local dx = tonumber(db.plateOffsetX) or 0
		local scale = tonumber(db.plateScale) or 1
		box:SetAlpha(db.nameplates ~= false and 1 or 0.4)
		for _, sm in ipairs(samples) do
			local r, g, b, alpha = C.accent[1], C.accent[2], C.accent[3], 1
			if mode == "status" then
				local c = sm.current and QL.PLATE_CURRENT or QL.PLATE_OTHER
				r, g, b = c[1], c[2], c[3]
			else
				if mode == "custom" and type(db.plateColor) == "table" then
					r, g, b = db.plateColor[1] or 1, db.plateColor[2] or 1, db.plateColor[3] or 1
				elseif mode == "difficulty" then
					local lvl = (QL.Context() or {}).level or 10
					local ok, _, dc = pcall(QL.QuestDifficulty, lvl + (sm.current and 0 or 4), lvl)
					if ok and type(dc) == "table" then r, g, b = dc[1], dc[2], dc[3] end
				end
				if not sm.current then alpha = 0.4 end
			end
			local bd = sm.badge
			local look = db.plateIcon or "item"
			local itemIcon = sm.item and ((QL.ItemIcon and QL.ItemIcon(sm.item)) or "Interface\\Icons\\INV_Misc_Fish_02") or nil
			if look == "item" and itemIcon then
				bd.icon:SetTexture(itemIcon); bd.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92); r, g, b = 1, 1, 1
			else
				bd.icon:SetTexture(MEDIA .. (look == "mark" and "quest_mark" or ("obj_" .. sm.kind))); bd.icon:SetTexCoord(0, 1, 0, 1)
			end
			bd.icon:SetVertexColor(r, g, b, 1)
			bd:SetAlpha(alpha)
			bd:SetScale(scale)
			bd:ClearAllPoints()
			bd.text:ClearAllPoints()
			if side == "right" then
				bd:SetPoint("LEFT", sm.bar, "RIGHT", 3 + dx, 0)
				bd.text:SetPoint("LEFT", bd, "RIGHT", 2, 0)
			elseif side == "top" then
				bd:SetPoint("BOTTOM", sm.name, "TOP", -10 + dx, 2)
				bd.text:SetPoint("LEFT", bd, "RIGHT", 2, 0)
			else
				bd:SetPoint("RIGHT", sm.bar, "LEFT", -3 + dx, 0)
				bd.text:SetPoint("RIGHT", bd, "LEFT", -2, 0)
			end
			bd.text:SetText(db.plateCount ~= false and sm.counter or "")
		end
	end
	plateUI.previewUpdate()
	return y - 112
end

local function buildPlatePage(y)
	local p = plateUI
	local C = QL.Theme.C
	p.on = check("QuestLineagePlatesOn", 16, y, function(self) QL.Set("nameplates", self:GetChecked() and true or false); refresh() end)
	y = y - 40
	y = buildPlatePreview(y)
	y = groupHeading(y, "Badge")
	p.icons, y = radios("QuestLineagePlateIcon", PLATE_ICONS, "plateIcon", y)
	y = y - 6
	y = groupHeading(y, "Position")
	p.sides, y = radios("QuestLineagePlateSide", PLATE_SIDES, "plateSide", y)
	y = y - 6
	p.offsetLabel = label(y); y = y - 22
	p.offset = slider("QuestLineagePlateOffset", "plateOffsetX", -40, 40, y, p.offsetLabel, { step = 1, text = offsetText, ends = pixels })
	y = y - 44
	y = groupHeading(y, "Look")
	p.colorLabel = text(y, "Colour", 12, C.text, 20)
	y = y - 20
	p.colors, y = radios("QuestLineagePlateColor", PLATE_COLORS, "plateColorMode", y)
	p.swatch = swatch("QuestLineagePlateSwatch", p.colors[4], "plateColor", "plateColorMode")
	y = y - 8
	p.sizeLabel = label(y); y = y - 22
	p.slider = slider("QuestLineagePlateScale", "plateScale", 0.5, 2, y, p.sizeLabel); y = y - 44
	y = groupHeading(y, "What shows")
	p.count = check("QuestLineagePlateCount", 16, y, function(self) QL.Set("plateCount", self:GetChecked() and true or false); refresh() end)
	y = y - 30
	p.droppers = check("QuestLineagePlateDroppers", 16, y, function(self) QL.Set("plateDroppers", self:GetChecked() and true or false); refresh() end)
	return y - 44
end

-- each page's icon in the menu (white textures, tinted like the label)
local PAGE_ICONS = {
	general = "svc_general", appearance = "gear", tracking = "nav_quests", npc = "quest_mark", nearby = "nav_search",
	maps = "nav_zones", route = "nav_chains", arrow = "arrow", where = "svc_more", dungeons = "nav_dungeons",
	gather = "gather_ore", trainer = "nav_class", gear = "svc_armor", plates = "quest_mark",
}

local function navButton(i, def, y)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Button", "QuestLineageOptionsPage" .. i, panel)
	b:SetSize(NAV_W - 16, modern and 28 or 26)
	b:SetPoint("TOPLEFT", 8, y)
	if modern then
		-- a rounded highlight: b.bg answers T.Color like the flat ground does
		local card = T.RoundCard(b, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 8)
		b.bg = { SetVertexColor = function(_, r, g, bl, a) card:SetFill({ r, g, bl, a or 1 }) end }
	else
		b.bg = T.Fill(b, { 0, 0, 0, 0 })
	end
	b.bar = b:CreateTexture(nil, "OVERLAY")
	b.bar:SetTexture(T.WHITE)
	b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT")
	b.bar:SetWidth(3)
	T.Gradient(b.bar, "VERTICAL", C.accent2, C.accent)
	if modern then b.bar:SetWidth(1); b.bar:SetAlpha(0) end
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\" .. (PAGE_ICONS[def.id] or "svc_general"))
	b.icon:SetSize(16, 16)
	b.icon:SetPoint("LEFT", 12, 0)
	b.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.9)
	b.label = T.Text(b, 12, C.muted, nil, true)
	b.label:SetPoint("LEFT", 36, 0)
	b.label:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.pageId, b.title = def.id, def.title
	b:SetScript("OnClick", function(self)
		QL.DB().optionsPage = self.pageId
		showPage(self.pageId)
	end)
	b:SetScript("OnEnter", function(self) if not self.active then T.Color(self.bg, C.rowHover); self.label:SetTextColor(unpack(C.text)); self.icon:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end end)
	b:SetScript("OnLeave", function(self) if not self.active then T.Color(self.bg, { 0, 0, 0, 0 }); self.label:SetTextColor(unpack(C.muted)); self.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 0.9) end end)
	navButtons[i] = b
	return b
end

-- QuestLineage's own settings window (QuestLineageSettings): the menu and the pages in one frame of
-- our own, dragged anywhere (optionsPoint), Escape closes it. The game's options only keep a small
-- page with a button that opens it (and opening that page opens the window by itself).
local win
local WIN_W, WIN_H = NAV_W + CONTENT_W + 34, 660
local MIN_W, MIN_H = 760, 640

-- the pages follow the window's width: wider pages wrap their texts less; then the shown page is
-- laid out again
local function resizeContent()
	if not (win and panel and panel.scroll) then return end
	CONTENT_W = math.max(400, (win:GetWidth() or WIN_W) - NAV_W - 34)
	panel.scroll.child:SetWidth(CONTENT_W)
	for _, page in pairs(pages) do page:SetWidth(CONTENT_W) end
	local id = panel.shownPage
	if id and pages[id] and pages[id]:IsShown() then
		relayout(pages[id])
		panel.scroll:SetContentHeight(pages[id].contentHeight or 400)
	end
end

local function buildWindow()
	local T, C = QL.Theme, QL.Theme.C
	win = CreateFrame("Frame", "QuestLineageSettings", UIParent)
	local size = QL.DB().optionsSize
	local w = type(size) == "table" and tonumber(size[1]) or WIN_W
	local h = type(size) == "table" and tonumber(size[2]) or WIN_H
	win:SetSize(math.max(MIN_W, w), math.max(MIN_H, h))
	local pt = QL.DB().optionsPoint
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		win:SetPoint("CENTER", 0, 20)
	end
	win:SetFrameStrata("DIALOG")
	win:SetToplevel(true)
	win:EnableMouse(true)
	win:SetMovable(true)
	if win.SetClampedToScreen then win:SetClampedToScreen(true) end
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", function(self) self:StartMoving() end)
	win:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then
			QL.DB().optionsPoint = { left, top }
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
	end)
	if modern then
		-- the new look: a rounded window, no frame lines and no glow
		win.face = T.RoundCard(win, C.bg, C.line, 14)
	else
		T.Fill(win, C.bg)
		T.Border(win, C.line)
		if T.Glow then T.Glow(win, C.accent) end
	end
	local stripe = win:CreateTexture(nil, "OVERLAY")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	win.stripe = stripe
	if modern then stripe:Hide() end
	-- sized from the corner (optionsSize); the pages follow
	if win.SetResizable then win:SetResizable(true) end
	local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 1600
	local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 1000
	if win.SetResizeBounds then pcall(win.SetResizeBounds, win, MIN_W, MIN_H, math.max(MIN_W, sw), math.max(MIN_H, sh))
	elseif win.SetMinResize then pcall(win.SetMinResize, win, MIN_W, MIN_H) end
	local grip = CreateFrame("Button", "QuestLineageSettingsGrip", win)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel((win:GetFrameLevel() or 1) + 40)
	for k = 1, 3 do
		local l = grip:CreateTexture(nil, "OVERLAY")
		l:SetTexture(T.WHITE)
		l:SetSize(2 + k * 4, 2)
		l:SetPoint("BOTTOMRIGHT", -2, 2 + (k - 1) * 4)
		T.Color(l, { C.accent[1], C.accent[2], C.accent[3], 0.5 })
	end
	grip:SetScript("OnMouseDown", function() if win.StartSizing then win:StartSizing("BOTTOMRIGHT") end end)
	grip:SetScript("OnMouseUp", function()
		win:StopMovingOrSizing()
		QL.DB().optionsSize = { win:GetWidth(), win:GetHeight() }
		local left, top = win:GetLeft(), win:GetTop()
		if left and top then
			QL.DB().optionsPoint = { left, top }
			win:ClearAllPoints()
			win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
		resizeContent()
	end)
	win:SetScript("OnSizeChanged", function() resizeContent() end)
	win:Hide()
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(win) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageSettings") end
	return win
end

-- the small page left in the game's own options: a word and a button
local function buildLauncher()
	local T, C = QL.Theme, QL.Theme.C
	local l = CreateFrame("Frame", "QuestLineageOptionsLauncher")
	l.name = "QuestLineage"
	local logo = l:CreateTexture(nil, "ARTWORK")
	logo:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\icon")
	logo:SetSize(40, 40)
	logo:SetPoint("TOPLEFT", 20, -20)
	l.title = T.Text(l, 18, C.text, nil, true)
	l.title:SetPoint("LEFT", logo, "RIGHT", 12, 6)
	l.text = T.Text(l, 12, C.muted)
	l.text:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -16)
	l.text:SetWidth(420)
	if l.text.SetWordWrap then l.text:SetWordWrap(true) end
	l.text:SetJustifyH("LEFT")
	l.open = T.Button(l, 240, 32)
	l.open:SetPoint("TOPLEFT", l.text, "BOTTOMLEFT", 0, -16)
	l.open:SetActive(true)
	l.open:SetScript("OnClick", function() QL.OpenOptions() end)
	l:SetScript("OnShow", function(self)
		self.title:SetText(L("Quest Lineage"))
		self.text:SetText(L("QuestLineage has its own settings window. It opens by itself; this button opens it again. Also: /ql options, or right-click the minimap button."))
		self.open:SetLabel(L("Open the QuestLineage settings"))
		-- opening this page opens our window and puts the game's options away
		local function go()
			QL.OpenOptions()
			local sp = rawget(_G, "SettingsPanel") or rawget(_G, "InterfaceOptionsFrame")
			if sp and sp.IsShown and sp:IsShown() then
				if HideUIPanel then pcall(HideUIPanel, sp) elseif sp.Hide then sp:Hide() end
			end
		end
		if C_Timer and C_Timer.After then C_Timer.After(0, go) else go() end
	end)
	return l
end

-- Search ------------------------------------------------------------------------------------------
-- A box over the menu: as you type, the right side lists every setting, heading and note that has
-- all the words (English or the chosen language; case and Turkish letters folded), with its page and
-- group. A click opens that page, scrolls to the setting and lights it for a moment.
local FOLD = { ["İ"] = "i", ["I"] = "i", ["ı"] = "i", ["Ş"] = "s", ["ş"] = "s", ["Ğ"] = "g", ["ğ"] = "g",
	["Ü"] = "u", ["ü"] = "u", ["Ö"] = "o", ["ö"] = "o", ["Ç"] = "c", ["ç"] = "c" }
local function fold(t)
	t = tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	for k, v in pairs(FOLD) do t = t:gsub(k, v) end
	return t:lower()
end
QL.OptionsFold = fold

local function entryText(e)
	local shown
	if e.frame then
		-- a switch's label is its own font string; anything else is the text itself
		local fs = e.frame
		local lf = e.kind == "setting" and labelOf(e.frame)
		if type(lf) == "table" then fs = lf end
		if type(fs) == "table" and type(fs.GetText) == "function" then
			local ok, v = pcall(fs.GetText, fs)
			if ok and type(v) == "string" and v ~= "" then shown = v end
		end
	end
	return shown or (e.en and L(e.en)) or ""
end

local RANK = { setting = 1, group = 2, note = 3, page = 4 }
local function pageTitle(id)
	for _, def in ipairs(PAGES) do if def.id == id then return L(def.title) end end
	return id
end

-- the matching entries: one per setting (a note or a radio counts for its setting), best first
function QL.OptionsSearch(query)
	local words = {}
	for w in fold(query):gmatch("%S+") do words[#words + 1] = w end
	if #words == 0 then return {} end
	local hits, seen = {}, {}
	for _, e in ipairs(searchIndex) do
		local hay = fold(entryText(e) .. " " .. (e.en or ""))
		local ok = true
		for _, w in ipairs(words) do if not hay:find(w, 1, true) then ok = false; break end end
		if ok then
			local target = e.owner or e
			if not seen[target] then
				seen[target] = true
				hits[#hits + 1] = { entry = target, via = e ~= target and e or nil, order = #hits }
			end
		end
	end
	table.sort(hits, function(a, b)
		local ra, rb = RANK[a.entry.kind] or 5, RANK[b.entry.kind] or 5
		if ra ~= rb then return ra < rb end
		return a.order < b.order
	end)
	return hits
end

local highlight
-- open the entry's page, scroll to it and light it for a moment
local function goTo(e)
	local db = QL.DB()
	panel.searchText = ""
	if panel.search then panel.search:SetText(""); panel.search:ClearFocus() end
	db.optionsPage = e.page
	showPage(e.page)
	local page, scroll = pages[e.page], panel.scroll
	local off
	local ok, pt, ft = pcall(function() return page:GetTop(), e.frame:GetTop() end)
	if ok and type(pt) == "number" and type(ft) == "number" then off = pt - ft - 30 end
	off = off or (-(e.y or 0) - 30)
	pcall(scroll.SetVerticalScroll, scroll, math.max(0, off))
	if highlight and e.frame then
		highlight:ClearAllPoints()
		highlight:SetPoint("TOPLEFT", e.frame, "TOPLEFT", -6, 4)
		highlight:SetPoint("RIGHT", page, "RIGHT", -12, 0)
		highlight:SetHeight(e.kind == "note" and 40 or 30)
		highlight.life = 1.6
		highlight:SetAlpha(1)
		highlight:Show()
	end
	panel.lastJump = e
end

function QL.RenderOptionsSearch(query)
	local sp = pages.search
	if not sp then return end
	local T, C = QL.Theme, QL.Theme.C
	local hits = QL.OptionsSearch(query)
	for pid, page in pairs(pages) do page:SetShown(pid == "search") end
	for _, b in ipairs(navButtons) do
		b.active = false
		T.Color(b.bg, { 0, 0, 0, 0 }); b.bar:SetShown(false); b.label:SetTextColor(unpack(C.muted))
	end
	panel.shownPage = "search"
	sp.title:SetText(L("Search"))
	sp.sub:SetText(#hits == 0 and L("Nothing found for \"%s\"."):format(query) or L("%d found · click one to go there"):format(#hits))
	local y = -66
	sp.rows = sp.rows or {}
	for i = 1, math.max(#hits, #sp.rows) do
		local r = sp.rows[i]
		local h = hits[i]
		if h and i <= 40 then
			if not r then
				r = CreateFrame("Button", "QuestLineageOptionsResult" .. i, sp)
				r:SetSize(CONTENT_W - 32, 44)
				r.bg = T.Fill(r, { 0, 0, 0, 0 })
				r.name = T.Text(r, 12, C.text, nil, true)
				r.name:SetPoint("TOPLEFT", 12, -7); r.name:SetPoint("RIGHT", -12, 0)
				r.name:SetJustifyH("LEFT")
				if r.name.SetWordWrap then r.name:SetWordWrap(false) end
				r.where = T.Text(r, 10, C.muted)
				r.where:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4); r.where:SetPoint("RIGHT", -12, 0)
				r.where:SetJustifyH("LEFT")
				if r.where.SetWordWrap then r.where:SetWordWrap(false) end
				r:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover) end)
				r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
				r:SetScript("OnClick", function(self) if self.entry then goTo(self.entry) end end)
				sp.rows[i] = r
			end
			local e = h.entry
			local name = entryText(e)
			if e.kind == "note" or e.kind == "page" then
				name = e.group and L(e.group) or pageTitle(e.page)
			end
			local where = pageTitle(e.page) .. (e.group and e.kind ~= "group" and ("  ›  " .. L(e.group)) or "")
			local via = h.via and h.via.kind == "note" and entryText(h.via) or (e.kind == "note" and entryText(e))
			if via and via ~= "" then where = where .. "  ·  " .. via end
			r.name:SetText(name)
			r.where:SetText(where)
			r.entry = e
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 16, y)
			r:Show()
			y = y - 48
		elseif r then
			r:Hide(); r.entry = nil
		end
	end
	sp.hits = hits
	sp.contentHeight = -y + 20
	sp:SetHeight(sp.contentHeight)
	panel.scroll:SetVerticalScroll(0)
	panel.scroll:SetContentHeight(sp.contentHeight)
end

buildSearch = function(nav, scroll)
	local T, C = QL.Theme, QL.Theme.C
	-- the results page
	local sp = CreateFrame("Frame", nil, scroll.child)
	sp:SetPoint("TOPLEFT")
	sp:SetWidth(CONTENT_W)
	sp:SetHeight(1)
	sp.title = T.Text(sp, 16, C.text, nil, true)
	sp.title:SetPoint("TOPLEFT", 16, -14)
	sp.sub = T.Text(sp, 11, C.muted)
	sp.sub:SetPoint("TOPLEFT", 16, -36)
	sp:Hide()
	pages.search = sp
	-- the light over the setting a result leads to
	highlight = CreateFrame("Frame", nil, scroll.child)
	highlight:SetFrameLevel((scroll.child:GetFrameLevel() or 1) + 30)
	highlight.fill = T.Fill(highlight, { C.accent[1], C.accent[2], C.accent[3], 0.16 })
	T.Border(highlight, { C.accent[1], C.accent[2], C.accent[3], 0.8 })
	highlight:SetScript("OnUpdate", function(self, elapsed)
		self.life = (self.life or 0) - (elapsed or 0)
		if self.life <= 0 then self:Hide(); return end
		self:SetAlpha(math.min(1, self.life / 0.6))
	end)
	highlight:Hide()
	panel.highlight = highlight
	-- the box
	local box = T.Input(nav, modern and (NAV_W - 32) or (NAV_W - 20), modern and 30 or 26)
	box:SetPoint("TOPLEFT", modern and 16 or 10, modern and -60 or -62)
	if box.SetMaxLetters then box:SetMaxLetters(40) end
	box:SetScript("OnTextChanged", function(self)
		local t = self:GetText() or ""
		self.hint:SetShown(t == "")
		panel.searchText = t
		if t == "" then showPage(QL.DB().optionsPage or "general") else QL.RenderOptionsSearch(t) end
	end)
	box:SetScript("OnEscapePressed", function(self)
		if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
	end)
	box:SetScript("OnEnterPressed", function(self)
		local first = pages.search.hits and pages.search.hits[1]
		if first then goTo(first.entry) end
		self:ClearFocus()
	end)
	panel.search = box
	_G.QuestLineageOptionsSearch = box
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	modern = QL.DB().newUI == true
	if modern then
		NAV_W = 230
		WIN_W = NAV_W + CONTENT_W + 34
		WIN_H = 700
		MIN_H = 700
	end
	buildWindow()
	panel = CreateFrame("Frame", "QuestLineageOptionsPanel", win)
	panel.name = "QuestLineage"
	panel:SetPoint("TOPLEFT", win, "TOPLEFT", 1, -4)
	panel:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -1, 1)
	panel.close = T.CloseButton(win)
	panel.close:SetPoint("TOPRIGHT", -6, -8)
	panel.close:SetFrameLevel((panel:GetFrameLevel() or 1) + 20)
	-- the Blizzard theme: the game's frame edge, "Settings" in the gold plaque, the game's close
	-- button; made before the pages, so their buttons are red from the start
	win.plaqueText = T.Text(win, 13, C.text, nil, true)
	win.plaqueText:SetText(L("Settings"))
	win.plaqueText:Hide()
	T.SkinWindow(win, { hide = { win.stripe }, close = panel.close, titleFs = win.plaqueText, glow = C.accent })

	-- the menu
	local nav = CreateFrame("Frame", nil, panel)
	nav:SetPoint("TOPLEFT"); nav:SetPoint("BOTTOMLEFT")
	nav:SetWidth(NAV_W)
	if modern then
		-- a rounded column; a square strip on its right edge so only the window's corners are round
		nav.face = T.RoundCard(nav, C.sidebar, C.sidebar, 14)
		local strip = nav:CreateTexture(nil, "BACKGROUND", nil, 2)
		strip:SetTexture(T.WHITE)
		strip:SetPoint("TOPRIGHT"); strip:SetPoint("BOTTOMRIGHT"); strip:SetWidth(20)
		T.Color(strip, C.sidebar)
		T.Line(nav, C.line, "RIGHT")
	else
		T.Fill(nav, C.sidebar)
		T.Line(nav, C.line, "RIGHT")
	end
	local logo = nav:CreateTexture(nil, "ARTWORK")
	logo:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\icon")
	logo:SetSize(26, 26)
	logo:SetPoint("TOPLEFT", 12, -14)
	panel.title = T.Text(nav, 15, C.text, nil, true)
	panel.title:SetPoint("LEFT", logo, "RIGHT", 8, 5)
	panel.version = T.Text(nav, 10, C.dim)
	panel.version:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -2)
	-- the menu: section headings, a button per page under them
	panel.sectionHeads = {}
	local ny = modern and -108 or -98
	for i, def in ipairs(PAGES) do
		if def.section then
			if i > 1 then ny = ny - 6 end
			local h = T.Text(nav, 9, C.dim, nil, true)
			h:SetPoint("TOPLEFT", 14, ny - 4)
			panel.sectionHeads[#panel.sectionHeads + 1] = { fs = h, en = def.section }
			ny = ny - 18
		end
		local nb = navButton(i, def, ny)
		-- "NEW" on pages with new settings (WhatsNew.lua)
		local spot = def.id == "dungeons" and "optionsDungeons" or def.id == "gear" and "optionsGear" or def.id == "route" and "optionsQuestie" or def.id == "appearance" and "optionsAppearance" or nil
		if spot and nb and QL.NewDot then QL.NewDot(nb, spot, nb, "RIGHT", -12, 0) end
		ny = ny - (modern and 30 or 28)
	end
	if QL.Brand then
		panel.brand = QL.Brand.Badge(nav)
		panel.brand:SetPoint("BOTTOMLEFT", 12, 12)
	end

	-- the page area
	local scroll = T.Scroll(panel)
	scroll:SetPoint("TOPLEFT", NAV_W, -4)
	scroll:SetPoint("BOTTOMRIGHT", -4, 4)
	panel.scroll = scroll
	for _, def in ipairs(PAGES) do
		local page = CreateFrame("Frame", nil, scroll.child)
		page:SetPoint("TOPLEFT")
		page:SetWidth(CONTENT_W)
		page:SetHeight(1)
		root = page
		buildingPage, buildingGroup = def.id, nil
		page.id = def.id
		if modern then
			text(-14, def.title, 24, C.text, 16, true)
			text(-50, def.hint, 12, C.muted, 16)
		else
			text(-14, def.title, 17, C.text, 16, true)
			text(-38, def.hint, 11, C.muted, 16)
		end
		local y = modern and -82 or -62
		if def.info then
			text(y, def.info, 11, C.dim, 16)
			y = y - 22
		end
		if def.id == "arrow" then
			y = buildArrowPage(y)
		elseif def.id == "plates" then
			y = buildPlatePage(y)
		else
			if def.id == "appearance" then
				y = buildThemeBlock(y)
				y = buildThemePreview(y)
				y = buildFontBlock(y)
			end
			y = buildRows(def.id, y)
			if def.id == "appearance" then y = buildUnitBlock(y) end
			if def.id == "dungeons" then y = buildDungeonExtras(y) end
			if def.id == "general" then
				-- What's new (WhatsNew.lua): under its own group's switch, the last group of the rows
				local nb = Btn(root, 170, 26)
				place(nb, 20, y - 4)
				nb:SetActive(true)
				nb:SetScript("OnClick", function()
					local w = rawget(_G, "QuestLineageSettings")
					if w then w:Hide() end
					if QL.ShowWhatsNew then QL.ShowWhatsNew(1) end
				end)
				newsUI.button = nb
				_G.QuestLineageWhatsNewButton = nb
				y = y - 48
				-- the tour (Tour.lua): start it again
				y = groupHeading(y - 4, "Tour")
				tourUI.note = text(y, "A short walk through QuestLineage: a few choices, then every window explained beside it.", 11, QL.Theme.C.muted, 20)
				y = y - 36
				local tb = Btn(root, 170, 26)
				place(tb, 20, y)
				tb:SetActive(true)
				tb:SetScript("OnClick", function()
					local w = rawget(_G, "QuestLineageSettings")
					if w then w:Hide() end
					if QL.StartTour then QL.StartTour() end
				end)
				tourUI.button = tb
				_G.QuestLineageTourButton = tb
				y = y - 44
			end
			if def.id == "where" then y = buildBarExtras(y) end
			if def.id == "gear" then y = buildGearExtras(y) end
		end
		endCard(y)
		page.baseHeight = -y + 20
		page.contentHeight = page.baseHeight
		page:SetHeight(page.contentHeight)
		page:Hide()
		pages[def.id] = page
	end
	buildingPage, buildingGroup = nil, nil
	scroll.child:SetWidth(CONTENT_W)
	buildSearch(nav, scroll)

	panel:SetScript("OnShow", function()
		refresh()
		if QL.ArrowPreview then QL.ArrowPreview(true) end
	end)
	panel:SetScript("OnHide", function()
		if QL.ArrowPreview then QL.ArrowPreview(false) end
		if panel.search and (panel.search:GetText() or "") ~= "" then panel.search:SetText("") end
		panel.searchText = ""
	end)

	-- the game's options keep only a launcher page
	local launcher = buildLauncher()
	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		category = Settings.RegisterCanvasLayoutCategory(launcher, "QuestLineage")
		Settings.RegisterAddOnCategory(category)
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(launcher)
	end
end

-- Open our settings window (on a page, when given); a second call on the same page closes it only
-- when asked (toggle).
function QL.OpenOptions(pageId, toggle)
	if not panel or not win then return end
	if pageId then QL.DB().optionsPage = pageId end
	if toggle and win:IsShown() and not pageId then win:Hide(); return end
	if win:IsShown() then
		refresh()
	else
		win:Show()
		if not panel:IsShown() then panel:Show() end
		refresh()
		-- right after the game starts its fonts and frame textures can arrive late: draw the texts
		-- and the skin again a little later, up to a few seconds in (the window showed blank
		-- headings and no ground until the next click)
		if C_Timer and C_Timer.After then
			for _, secs in ipairs({ 0.5, 1.5, 3.5, 7 }) do
				C_Timer.After(secs, function()
					if panel and win and win:IsShown() then
						pcall(refresh)
						if QL.Theme.RewriteAllTexts then pcall(QL.Theme.RewriteAllTexts) end
						if QL.Theme.RefreshSkins then pcall(QL.Theme.RefreshSkins) end
					end
				end)
			end
		end
	end
	QL.settingsWindow = win
end

function QL.ToggleOptions() QL.OpenOptions(nil, true) end

-- test hook: the window built again (a changed newUI setting needs it; the real client does it on /reload)
function QL.TestRebuildOptions()
	pages, navButtons, checks, texts, searchIndex, entryOf, flows = {}, {}, {}, {}, {}, {}, {}
	panel, win = nil, nil
	build()
	return win
end

QL.Event("PLAYER_LOGIN", function()
	local ok, err = pcall(build)
	if not ok then QL.Debug("options: " .. tostring(err)) end
end)
QL.On("SETTING_CHANGED", function() if panel and panel:IsShown() then refresh() end end)
