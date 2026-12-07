# Changelog

## 0.3.5 (2026-12-07)

A card that tells you everything about a quest, and an arrow that warns you when a zone is too hard for you.

### New
- **A quest detail card.** A small "i" after a quest's name in the steps window (or a right click on it) opens a card of its own, made to be read: the giver's face, the name, level, state, and how hard it is for you in words; WHAT TO DO (a sentence, the objectives with where they are); WHERE (who gives it and takes it, the place and the distance); the whole STORY; REWARDS (XP and what it adds to your level, items, reputation); YOUR CHAIN. It scrolls when long, moves by drag and closes with Escape. A dungeon, raid or battleground quest says so, and its place (on the tag and under the first sentence) opens that dungeon's page with its quests, map and route. A left click on a step now turns the arrow to that quest. (A new file: restart the game fully once.)
- **Red, trembling arrow in a zone above your level.** While you stand in a zone whose quests start 3 or more levels above you, the arrow turns red and trembles, over every other arrow colour. Settings > Arrow > Behaviour: on/off and how many levels above. The zone's level comes from its quests (a zone with fewer than 3 quests gives no warning).

### Better
- **More dungeon quests are recognised.** A quest with no creature to find, only a person to meet inside a dungeon ("Deathstalkers in Shadowfang": handed in to Deathstalker Vincent in the keep), now counts as a dungeon quest, so it gets its dungeon tag and shows in the Dungeons page.
- **Steps window: a new look, "Journey".** The route is a bar of its stops (done green, this one gold). The stop is one card: the giver's 3D face with the quest mark, a tag (TAKE THE QUEST / HAND IN THE QUEST / DO THE WORK), who, where and how far ("4 yd · very close"), and two buttons: point the arrow, show on the map. Under AT THIS STOP each task is a card with tags for its level, XP and dungeon, the "i" alone at its top right and the work's counters inside. The "done by hand" box is a small button that shows only while the mouse is on the task (so it cannot be hit next to the "i"). The stops after this one are small cards in two columns under THEN.
- **The Plan page's radius now holds for every stop.** Every stop must be within the radius of you or of a stop before it (the way back to a place you already visited does not count as new distance). A quest you have not taken whose work lies beyond that is no longer planned: it waits under "Can be added" as "too far", with how far it is. Before, only the quest giver's distance was checked, so a quest taken 700 yd away could send you 3000 yd off. A far stop stays in the plan when a flight, the tram or your hearthstone gets you there (only flight points you have learned count), and its row says so; quests already in your log and ones you add with "+" always stay.

## 0.3.4 (2026-12-06)

A small falling-blocks game for the time in the air, and a card that tells you when QuestLineage has been updated.

### New
- **Falling blocks on the flight card.** A new page, "Game", with a small falling-blocks game for the time in the air: A and D move, W turns, S speeds up, Space drops (and starts or resumes), P pauses. Keys are taken only while that page shows; the best score is kept. By default a flight opens this game straight away and none of the information pages (arrival, session, tips), even when the information card is off; "Open only the game when I fly" (Settings > Route > In flight) brings the pages back, and the game page can be turned off too. (A new file: restart the game fully once.)
- **A card after an update.** The first time you log in after QuestLineage has been updated, a card says so ("0.3.3 → 0.3.4") with a What's new button, and the chat gets one line. The What's new pages no longer open by themselves; they open from the card, from `/ql news` and from the main window's NEW badge. Switch the card off in Settings > General.
- The What's new pages now tell about 0.3.3's changes: text size, the resizable steps window, the arrow's work colour, the off-route question and the clearer badge.

## 0.3.3 (2026-12-06)

Text size for every window, a steps window you can resize and scroll, a clearer nameplate badge, an arrow that changes colour while you do a quest, and a question before taking a quest that is not in your route.

### New
- **Text size for every window.** One setting (Settings > Appearance > Text size, and A- / A+ in the steps window's "..." menu) makes the text of all QuestLineage windows 90% to 150%. The arrow, the "Where?" bar, cards and nameplate badges keep their size.
- **The steps window can be resized both ways.** Drag its bottom right corner sideways for the width and down or up for the height (right-click: automatic height). What does not fit scrolls (mouse wheel, a thin bar) instead of growing past the screen. A new "Steps window size" slider (Settings > Appearance) sets its overall size; the old slider is now named "Quest window at NPCs".
- **The arrow changes colour while you do a quest.** While it leads you to a quest's objective it is violet (pick the colour or switch it off in Settings > Arrow); at the pick-up and the hand-in it has its usual colour again.
- **A question before a quest that is not in your route.** While a route runs, taking an offered quest the route does not have asks first ("Take it anyway?"): take it, take it and add it to the route, or cancel. It can be switched off (Settings > At the NPC).
- **Clearer nameplate badge.** The picture sits on a solid dark tile, a little larger, and stays readable on nameplates the game fades. Another quest's badge no longer goes see-through: only its edge and bar lose colour. A new "Badge height" slider moves the whole badge up or down.

## 0.3.2 (2026-12-06)

A clearer steps window, a fit check for the quests your route leaves out, a richer Home page that shows where you are and whose each region is, a settings page you can read, and cards for sharing quests in a group, timed quests and finished chains.

### New
- **Does a quest fit your route?** In the steps window the quests of your log that the route does not take now show a coloured ring (green fits, orange look first, red does not) and one line why ("On your way · ~+80 yd", "Creatures Lv 36 elite", "In another zone: Stonetalon"), best fits first. Hover a row for the quest and a ROUTE FIT list (level, creatures, the way it adds, dungeon) with a verdict. "Add the ones that fit" adds only the green ones. Someone new to QuestLineage starts with a full log: this is where they decide.
- **A route that ends with a card.** When the last stop is done the steps window shows "Route complete": quests, XP (an estimate), time, the levels it took you through, what is left to hand in elsewhere and in your log, and buttons for a new route of those, a new plan and Close.
- **The steps window says more.** The stop's head has a line "Turn in · 3 quests · ~45 yd" (click it to point the arrow there); a quest to hand in elsewhere names who takes it and where (click: the arrow turns there, "+ Add" puts it in the route); the bar says what it counts ("Route · 8/8 stops"), the level forecast has its own line, and the tab shows the zone instead of "Route 29".
- **Home has your log at a glance.** The main window now opens on Home's Home tab, with cards for your level (this session's XP, pace, where your log takes you: estimates), your log (ready to hand in, above your level, creatures too high, grey, in another zone; "Plan from your log"), quests ready to hand in (a hand-in route) and to take close by, and tiles for gear, the class trainer and a dungeon for your level.
- **Creature levels in plans.** Quests whose creatures are far above you (setting, 3 levels by default, elites count more) stay out of a new plan and are listed apart; quests already in your log are kept with a warning.
- **Route order.** A quest well above your level waits while easier work is left (setting), and a quest you add to a running route goes where it lengthens the way least instead of at the end. "+ Add" is on the quests the route does not take.
- **Quest tools mark the target.** Clicking a target in the quest tools panel marks the nearest one in range with a star (a raid target icon above it, a bit bigger) and selects it.
- **The settings page can be read.** Each setting has one short line, its long description is an (i) tooltip; sliders show their value on the right; crowded groups are split.
- **Share a quest with your party.** In a group, the "Quest accepted" card stays until you close it and has two buttons, "Share with party" and "Details" (alone it is the usual card that fades). A logged quest's detail panel has a "Share with party" button too. Only for quests the game lets you push.
- **Timed quests warn you.** A quest with a clock says so when you take it, and again with two minutes and thirty seconds left (a click turns the arrow to it).
- **Chain complete.** Handing in the last quest of a chain of three or more shows a "CHAIN COMPLETE" card.
- **Home: the region you are in, and who each region belongs to.** The detail panel on the right now tops with the region you stand in (teal "Where you are", "Belongs to" row), and the suggested region sits under it as a card of its own with an Open button (hidden when it is the same region or the panel is too short). The Browse list is ordered by your race and side: your race's own zones first, then your side's, then shared ones, the other side's last; every row says whose region it is ("Orc and Troll zone" for a starting zone, otherwise "Alliance", "Horde" or "Shared", worked out from the quest givers), and marks the one you are in.

### Better
- The forecast card on the Plan page sits left of "My routes" and never over the tags.
- Route lines are hidden while you fly.
- The tabs and the sort buttons on the Quests page no longer overlap.

### Fixed
- The steps window's stop counter ("3 / 8" between the arrows) and the level band on its tab were not drawn on some clients (their text came out 1 x 0 pixels); both are sized now.
- Shift-click on a reward tile in the detail panel put no link in the chat on clients where `GetItemInfo` moved into `C_Item`.
- A route could show 100% and never end when a quest had joined it without a step.

## 0.3.1 (2026-12-05)

A setup wizard and a short tutorial, and a cleaner world map.

### New
- **A setup wizard and a short tutorial.** A first start opens a setup window (steps on the left, the page on the right): the language, how the way shows on the maps (with the walking path and Questie's icons), the route line's look (the style tiles), and which parts stay on your screen; every choice is applied at once. Its last page starts the tutorial: eight steps that light the real windows (the minimap button, the QuestLineage window, Plan, the steps window, the arrow, the quest card, the gear window, the settings). Both have an EN | TR switch that works without WoWTR, and start in English. `/ql setup` and `/ql tour`, and two buttons on the General settings page, open them again. The old 23-step tour is gone.

### Removed
- **Your own routes and detours on the world map** (the "My route" panel, setting "Your own routes"): the route line follows the walking path by itself now. Saved routes and detours are dropped once at login.
- **The "Map marks" key on the world map** (setting "A key on the world map"): the marks explain themselves on hover.

## 0.3.0 (2026-12-05)

A big update: a new interface, the steps window in place of the old quest window, the route line along the way you would walk, the NPC card with its chain, and gear suggestions that weigh your class's stats.

### New
- **The route line goes only to the next point, along the way you would walk.** On the world map and the minimap the line is drawn from you to the next stop alone (no later stops), round hills and buildings: the walking maps of QuestLineage Nav (three folders that come in the same package: `QuestLineage_Nav`, `_EK`, `_Kalimdor`, GPL-3.0-or-later, a modified copy of Polestar's walking maps; QuestLineage itself stays MIT). Without them it follows the roads; a stretch with no known path is dashed and faint, an estimate. The path is found once per stop and kept, so the line no longer jumps from road to road while you walk; what you walked past is cut off. The minimap uses the game's own view radius, works on square minimaps (minimap addons), keeps clear of your arrow and cuts the line a line's width inside the rim; patterns run on across bends. The arrow follows the same way ("Follow the path"). Setting "Follow the walking path" on the Route page; `/ql walk` says what is used.
- **Nameplate badges in the new look, in the right place.** A dark rounded capsule above the creature's name with the objective's picture, the counter ("3/8") and "+1" when another quest counts it too, its edge green for the current quest and amber for others; under the health bar a thin bar shows the objective's progress (Settings > Nameplates, on). The badge no longer floats beside a hidden health bar or far off on the plate: it sits above the name, above the bar when there is no name, else just above the plate's middle, always in front of the plate, and is placed again while the plate changes (target, distance). Positions: above the name (new default; old saves on the old default move once), left or right of the health bar. `/ql plate` says where the target's badge went.
- **The NPC card in the new look.** A rounded window with the page's tag (New quest, Chain 1/2) on top; the NPC in a framed portrait (the quest mark for an object such as a wanted poster, now named as one, with its zone); the title in white with tags under it: the level in its difficulty colour, the XP with what it gives of your level ("+4% of a level" in place of "+0.0 level") and the distance. A quest on offer has two tabs, Quest and Story (the story is no longer cut at the bottom). Notes say only what matters; "Not in your route" comes with an "Add to route" button. Rewards are cards with the item's name in its quality colour, what it is ("One-hand, Dagger"), "▲ Upgrade" when it beats what you wear and red when you cannot use it; the tooltip compares it with your gear, Shift-click links it, Ctrl-click tries it on. Money in one unit ("14s"), reputation rewards listed. On the hand-in page each item says how many you have. The footer: the quest list and the map as icons, Decline and a gold Accept; Enter answers (accept, continue, complete) and 1-9 pick a reward, out of combat (every other key goes on to the game). A new page starts at the top.
- **Go and Show on map on the quest cards.** Every card on the Quests page has two small buttons: Go turns the arrow to the quest and draws the route line there along the walking path (a running route waits; Back to route returns to it, and the line follows the arrow while the route waits), Show on map opens the world map on the quest with a pulsing ring and its name, without touching the arrow.
- **The arrow's card folds.** A small arrow on the card under the direction arrow folds it to a capsule with the distance alone, and opens it again; remembered (also on Settings > Arrow).
- **A stop on the way.** Ctrl+click or Alt+click on the world map puts a way mark; while you go there the route line (in its own look, along the walking path) and the arrow lead to the mark, and the route waits. On reaching the mark, taking it away (a click on it) or pressing Back to route, the route is taken up again where it was.
- **Tabs beside the steps window: the main window and the settings.** A small tab with QuestLineage's mark peeks out of the steps window's side towards the middle of the screen (the right side when the window is on the left half, the left side on the right half); it slides out under the mouse and opens or closes the main window. The "..." menu has it too. A second tab with a gear, right under it, opens or closes the settings.
- **The way back to your corpse.** While you are dead the arrow points at your corpse along the walking path (round hills and buildings), and both maps show the tombstone and the same way; the quest route's line steps aside meanwhile (it used to go on to the route's next stop, so the arrow and the line showed two different places). The corpse's place is held steady: it no longer flips between two maps' answers (the map you stand on and the one you died on), which sent the arrow back and forth.
- **More ways to style the route line (Settings > Route > Route line).** A sixth style, a thick solid line; a dark edge under the line so it reads on light map ground; the pattern can stand still; pattern spacing (dashes, dots, arrows: 50-200%); the line's opacity on the world map and on the minimap separately; its size on the minimap. The preview shows a winding way to the next point with its estimated last stretch, as the maps draw it.
- **The NPC card: a Chain tab and the work spelled out.** A chain quest's card has a third tab, Chain n/m: every quest of the chain in order with its link number, level, state ("Done", "In your log", "Can be taken" ...), XP and giver, this quest ringed in gold; a click opens a quest's information, and "Show the chain tree" opens it in QuestLineage's window. The chain box on the Quest tab has a "Chain ›" link to it. What to do is one row per task: its picture in its colour (slay red, collect gold, use green, talk white; a green tick when done), the name, the counter on the right ("0/10": the quest log's own, or the number in the objective text for a quest on offer) and where: the zone of the nearest spot and how far it is in a straight line ("~600 yd", an estimate). A click on a task shows its places on the map.
- **The auction house opens the gear window.** Talking to an auctioneer now opens the gear window (the one beside the character window) on its Auction house tab, beside the auction house, without the character window. A "Scan for upgrades" button on that tab scans for weapons and armour that beat what you wear, shows how far it is and can be stopped; the results stay in the list with their prices. It closes with the auction house and goes back to the tab it was on; a gear window you opened yourself stays open. Setting "Open the gear window at the auction house" (Gear page).
- **Gear suggestions weigh the stats your class needs.** Upgrades used to be judged by item level and quality alone (stats only threw out items with nothing for your class). Now each stat counts by what it is worth to your class while levelling: agility for a rogue or hunter, strength for a warrior or paladin, intellect and spirit for a mage or priest, and so on (our own rough weights, one per class). Two items of the same level are told apart by their stats, and a slightly lower item with the right stats can beat a higher one with the wrong ones. A worn item whose stats the game does not give is compared by level and quality as before. The gear window's item cards show the "class value". Still an estimate, and said so. The weights were worked out from WoW Forever's own stat rules (14 attack power = 1 DPS, strength and agility per class), and a weapon's damage per second now counts: 1 weapon DPS is worth about 7 strength to a warrior, a bow's DPS matters to a hunter, a wand's to a caster. Spell damage of one school (e.g. frost damage) counts for the classes that cast it. `/ql gear stats [item]` lists what the game gives for an item's stats.
- **Five new route line styles, picked from picture tiles.** Sparkles (scattered either side of the way, twinkling as they drift on), footsteps (left and right, walking to the next point), chevrons on a faint line, rails (two thin lines side by side) and diamond beads on a thin line. Settings > Route > Route line now shows every style as a tile that draws itself moving (the chosen one edged in gold, the new ones marked NEW); a bigger preview at the top of the group with a small minimap beside it, the line drawn at the minimap's size and opacity; the other line settings sit in a compact two-column grid (one column in a narrow window), their descriptions as tooltips. The tour's route step offers the new styles too.
- **A new interface, the only one now.** One look across the addon: deep navy, soft rounded cards, one gold accent, a gold button for the main action and a thin line for the rest. The layout follows the idea of Polestar's guide window (the layout and flow only, nothing copied): a column of categories, cards in the middle and a detail panel on the right. The classic windows and the themes are gone (see Removed).
  - **The main window.** A flat rail (Home, Plan, Quests, Chains, Dungeons, Loot, Search, Settings at the bottom) and a thin top bar replace the three places, the strip of small tabs and the heavy header; the name, version and the author's mark live on the rail.
  - **Home.** A category column with a search box (For your level, All regions, Started, Finished, Favourites, with counts), tabs (Home, Browse, Current, Recent), cards with the region's map faded behind the text (the active route with Continue, the region suggested next with Start, other regions for your level) and a detail panel with a big faded map header, tags, facts, a star for favourites, "Open region" and "Plan a guide". Browse is the list of regions (the Zones button is gone from the rail). Replaces the old My adventure as the first page.
  - **Plan.** One gold "Start guide" button and an Options box that holds the controls (not taken yet, grey quests, filter, levels above, quests, radius, refresh), one row of tags in place of the four boxes ("4 quests · 11 stops · ~10.6k yd straight line · +7,560 XP · Lv 29 → ~Lv 30"), "Can be added (n)" behind a button, and stop cards of two lines (the title, then the zone as a link and who, how far, the XP).
  - **Quests.** Tabs In your log, Ready to turn in, Available, Nearby and Everything with their counts, a search and three sorts (most XP, level, near), cards with the level, zone and distance, a status tag and the XP, and the quest's details beside them.
  - **A region's page** (Home's "Open region"): its map faded behind the title, tabs (To take, Later, Done, Map with its pins), quest cards and the quest's details.
  - **Chains** say what to do next: a card per chain with the next quest (person, zone, distance), one dot per step and a Show button for the arrow; tabs In progress, Available, All, Finished; a switch between "This zone" and "My class" (the Class button is gone from the rail); search and sorting; a detail panel with the steps as a list, "Show the next quest", "Tree view" (the chain tree, for chains that branch) and "Add to a route".
  - **Dungeons.** A list (For your level, Dungeons, Raids, Battlegrounds) with a panel of the entrance map, facts and "Open dungeon" / "Point at the entrance"; a dungeon's own page with the route, entrance and loot buttons at once ("Start a route · 7 quests"), tabs Quests (each line says where it is done; Inside / Outside and faction switches), Plan (before, inside, after) and Map (the floors with your route).
  - **Loot.** A list of dungeons and raids (For your level, Dungeons, Raids, Upgrades for you) with the item count and the upgrades; for one dungeon the bosses in a column, the picked boss's gear as cards and what helps you on the right.
  - **Search.** One big box, tabs for quests, creatures and quest items, cards, and the quest's details on the right.
  - **Places on the map.** The places of a creature, an item or a task in the details panel open as a map over the page with a Back button (the click on a task in the details panel did nothing on the new pages before).
  - **The settings window** has the same look: a rounded window, a menu column with the search box on top, settings in rounded cards with the switch on the right of each row and the description under its name, bigger page titles; the 14 pages and every setting are the same.
  - **The Where? bar** is a rounded bar; its panel is a rounded window under it with three columns: the groups and the search on the left, the categories as cards (or rows) with the nearest place and its distance in the middle, and the picked category's places on the right, nearest first, with "Go to the nearest". A click on a bar icon opens the panel on that category; a place (or the button) points the arrow.
  - **The arrow** sits on a dark round plate with the direction-coloured ring and has a rounded card under it: the quest, the distance with the walking time ("~1:20", from your real speed), what to do there with the objective's counter ("3/10") and, while a route runs, the next stop ("Then: ..."). New settings on the Arrow page (group Behaviour): fade once you are there, opacity in combat, opacity on a mount, and the next-stop line.
- **A steps window.** While a route runs, a small window shows it one step at a time: who to see and in which zone, what to do there (with ticks), what comes then, the steps with no known place, how far the route is and where it leaves your level. Arrows browse the stops, Skip moves the stop to the end of the route, Map shows it on the world map, and a menu stops the guide, opens the QuestLineage window, My routes and the settings. A work stop is headed by the quest's name and lists its work with the counters on the right ("Boar Ribs  2/5", with a thin bar); the THEN list opens to every stop to come ("Show all"); the "-" button folds the window to its header and the progress bar; a grip at the bottom right sets its width; long texts wrap instead of being cut. "Close by" lists the work of your other logged quests within 200 yd of where you stand (a click turns the arrow there and the route waits), so a hand-in is not walked to while more can be done here; quests you can take within reach are listed too; off the route, the window shows "Back to route". It takes the place of the quest window; with no route it shows your current quest (or an empty card) and a Start a guide button.
  - **The steps window as a guide's step list.** The route sits in a tab with its level band, × puts it aside (it waits in My routes) and + opens My adventure; the counter between ‹ › and the tools as icons (skip, map, search, more). The stop's person has its own band (a click shows it on the map), its finished work folds on one row ("2 done"), each open step shows its verb and the quest's name with a box to tick it by hand (once every step of a quest is ticked or done the route lets it go, without abandoning it). New rows: a note when the route leaves the zone, the quests of your log the route does not take (a row that unfolds), the next stop with its zone and walking time (straight line, an estimate), Still to do with finished quests to hand in elsewhere and their XP. The footer says the level the route leaves you at by its last stop ("By stop 12: ~Lv 30.4 (estimate)") in place of "+0.0 level", which read as zero when the route's quests only just took you over a level.
- **Flight strip: next stop and a landing mark.** The strip gets a second row with a down arrow. On a flight with several legs it names the next stop and the time until it; on the last (or only) leg it says "Landing" with the destination, in the accent colour. Leg times are never guessed: when they are unknown the row names the landing without a countdown.
- **Where? bar: a click opens the places to choose from.** Instead of clicking again and again for the next nearest place, a click on any category opens the panel on it with its places, nearest first, each with its title, zone and distance; a click on one points the arrow there. Switch it off in the Where? settings to get the old behaviour (nearest first, a second click for the next).
- **Places in other cities now count.** The nearest-place search only took places the map you stand on could show, so standing in Thunder Bluff the pet trainer in Orgrimmar never turned up. Places on the same continent are now found by their position in the world.
- **The Where? bar's panel: search and two views.** A search field filters the categories as you type ("pet", "fish", "tamir"), and two buttons switch between cards and a list. Your pick is kept (`quickBarView`). The details fill in a few at a time, so opening stays quick; a long list scrolls.
- **Pet trainer in the Where? bar.** Hunters' pet trainers ("Pet Trainer", "Beast Training") were not in any category, so the bar never found them. They are now under Trainers in the "more" panel.
- **Questie's icons on the window's zone map.** While Questie is loaded and ready, the zone map (and the "Where to find" map) also draws the icons Questie has on that map, under QuestLineage's own pins, with the quest's name on hover. A "Questie" switch in the map's footer (and a setting on the Maps page) shows or hides them. Read only: QuestLineage looks at the frames Questie already drew and changes nothing of Questie's. Without Questie, nothing changes.
- **A warning when you sell a quest item.** The moment a sale puts an item in the vendor's Buyback list, a card says so when one of your quests asks for it or a quest you will take soon does (a chain's next quest wants what the one before gave: the quests of the database near your level that are not done and not in your log, for items that few quests ask for, so cloth and meat stay quiet), and tells you to right-click it in the Buyback tab. Selling itself cannot be stopped by an addon. Item tooltips list those coming quests too ("needed later · Lv 30"). Setting `itemSaleWarning`, on the At the NPC page.
- **Find a quest item again: "Quest items" in the Search tab.** Type part of an item's name (two letters or more) and the items some quest asks for are listed under the quests and creatures: who asks for it (your log first), how many creatures and objects drop it, and a click shows where on the map and points the arrow. For an item sold by mistake after the Buyback list is gone.
- **More places for an item nobody is listed as dropping.** When the database lists no creature or object for a quest item, the map and the arrow now use what else it knows: the quest that rewards the item (its hand-in), an item it comes out of (a crate, a bag) and a vendor that sells it, each named in the tooltip ("Reward: ...", "Inside: ...", "Sold by: ..."). `/ql item <id or name>` prints what the database holds about an item, field by field, to see why a place is missing.
- **Bag marks in Baganator.** The marks were only drawn on the game's own bag frames, which Baganator replaces, so its slots never got one. QuestLineage now registers a corner widget with Baganator's own API ("QuestLineage: quest items", top left corner the first time; move or remove it under Baganator's settings, Icon corners): amber for a quest in your log, green once its objective is done, soft blue for a quest you will take. `/ql bag` says whether Baganator was found and the widget is switched on.
- **Bag marks for items a coming quest needs.** Next to the amber mark of your log's quest items, bag slots holding an item that a quest you have not taken yet asks for (a chain's next quest) get a soft blue mark, so it is seen before the vendor (setting `bagMarksLater`, on). `/ql bag` says, bag frame by frame, how many items it found and which should be marked, to trace a bag with no marks (a bag addon in place of the game's frames cannot be marked).
- **The gear window in the new look, with what to do about each slot.** Beside the character window (C) a rounded window says your gear's level on one scale ("Your gear ≈ Lv 23 · you Lv 30, 7 behind", with a bar and one count line: items, old, getting old, fine, still waiting for data, the average item level) and an upgrade plan: how many quests in your log and nearby renew how many slots, and what the last auction house scan adds and costs against your money. Four tabs at the bottom. Slots: your slots laid out as on the character window, edged in their state (old red, getting old amber, fine green), a green ▲ where an upgrade is known; a click shows the slot's item beside the best known replacement, stat by stat (armour and your class's main stats first, gains green, losses red), and where to get it: a quest (Go turns the arrow there) or the auction house (Search, while it is open), up to three options. List: the worn items with the best replacement under an old one (a click opens its slot). From quests and Auction house: the lists as before. Item icons are edged in their quality colour; tooltips show the worn item as the game has it (enchants, suffixes) and compare a replacement with it; Shift-click links an item, Ctrl-click tries it on.

### Fixed
- **A quest done in a fight could stay "in progress" for minutes.** Right after QuestLineage read the quest log (it opens folded headers for a moment and ignores the log's own echo of that), a real update arriving in the same half second (the kill that completes a quest) was ignored too, so the steps window, the arrow and the maps kept counting until the next quest event or a /reload. Such an update is now checked once that moment is over.
- **The zone map says how many quests it could not place.** A quest of the zone whose place on this map is not known (an item nobody is listed as dropping) is no longer left off the map in silence: the line under the map says "n more have no known place on this map". Such a quest used to get a pin at its hand-in.
- **My adventure says what its distances are.** The distance on a stop is as the crow flies, from you for the first stop and from the stop before for the others; the rows now say "straight line" and "From the previous stop" instead of a bare "Distance". The person/objective line shows names without the verbs (no English "Collect:" among Turkish), and the XP tile caption no longer gets cut off.
- **The arrow no longer says "Pick up" for a quest you cannot take.** A quest that is locked (a quest before it is not done), too high for your level, closed or not for your character still points at its giver, but the label now says so ("Not available yet: ...", "Level 30 needed: ...", "No longer available: ...", "Not for your character: ..."). A giver or ender missing from the database is called unknown instead of "?".
- **A quest with work left is no longer shown as a hand-in.** When the database knew no place for a quest's objectives (an item whose droppers are not listed, like Warsong Saw Blades and Warsong Axe Shipment), the arrow and the plan skipped the objectives and pointed at the turn-in ("Turn in: ...") although the quest was at 2/4. Now such a quest stays at its objective stage: the arrow says there is no known place, My adventure lists the objectives and the hand-in after them under "Steps without a known spot", and the hand-in is planned only once the game says the quest is complete. Creatures you have looted an item from yourself now count as places for it too.
- **Every line under "Tasks" can be clicked, exploration ones too.** "Scout the gazebo on Mystral Lake" had no click because it is neither a creature, an object nor an item; it now points the arrow at its spots and shows them on the map. Finished objectives (12/12) can be looked up as well, and each live objective is matched to its database task by name, not by its place in the list.
- **"Where to find" for an item with no database droppers.** It now also uses the creatures you have looted the item from yourself, and with no known place at all it shows the map you stand on instead of an empty grid.
- **Kill and loot counters keep up in the steps window.** A counter ("Boar Ribs 3/8") could stay where it was for minutes: a kill that landed just after QuestLineage read the quest log was noticed, but the objectives kept from that reading were shown again. Every quest-log change now reads the counters again, and the client's own progress events (a kill, a loot) count too. Where the client gives an objective without its numbers, the quest log's "3/8" fills them in. The same counters feed the arrow card, the nameplate badges and the quest windows.
- **Texts no longer go missing or get cut short.** A text measured after it had been given a width could never grow past it again: the steps window's route name, the Plan page's zone names and the zone tab came out cut short or as almost nothing after a longer name. They are measured at their full width now. The steps window also writes its texts again once the font has loaded, and the windows lay themselves out again then. `/ql steps text` lists every text of the steps window with its font, width and height, and marks the ones that look wrong.
- **The world map opens over the QuestLineage window.** "Show on map" (and the M key) opened the game's world map under the main window, so it had to be closed to see the map. While the world map shows, the window steps one layer down; it comes back on top when the map closes.
- **All my quests can be opened again.** Its button sat on the old quest window, which no longer shows: the steps window's "..." menu now has "All my quests" (`/ql quests` still works).
- **Gear window counts agree.** The line under the title counted only old items and the tile old and ageing ones together; one count line now says both, and items the client has not loaded yet are counted too. The average item level is no longer shown as if it were a level. The note at the bottom no longer runs over the line above it, price and slot tags fit their text, and the window refreshes while open when your quests, zone or money change.
- **Gear window docking.** Closed with Escape, its × or Settings, it no longer stays stuck to the character window (a later `/ql gear` opened it there and the character window closed it). Docked, it no longer runs off the right of the screen (it goes to the middle when there is no room), and it sits under dialogs (strata High).

### Removed
- **The classic interface and the themes.** The new interface is the only one: the "New interface" setting, the classic main window (three places, small tabs, the list beside the chain tree), the classic Plan, Where? bar and settings window, the bare classic arrow and the theme picker with its themes (Night, Blizzard and the others, the game's frame skins, "Borders on the quest windows") are gone. Saved choices for them are dropped once at login.
- **The gear window's Blizzard look** (setting "Look of the gear window"): the window has one look now.
- **The "For you" panel beside the auction house**, with its "Reset the panel's position" button: the gear window's Auction house tab does its work.
- **The old current quest window.** The steps window has stood in for it since the redesign, so it is gone with its zone tab, lock, quest list, filters and side tabs, and with its settings on the Quest window page (the window itself, its size and opacity, visible rows, the zone tab, the side buttons, the list's look and zone headings, the "Do now" part). What it opened is still a click away: All my quests, Nearby quests and Zone progress are in the steps window's "..." menu, Route planner is its + button, Dungeons is on the main window's rail; Recalculate a route with `/ql reroute`. Saved choices for it are dropped once at login. "Lock the steps window" stays on the Quest window page.

## 0.2.6 (2026-12-03)

### New
- **Quests to hand in show their zone, with Map and Way buttons.** In the current window's list the
  turn-in line now starts with the zone ("Zone · Turn in: Name · 640 yd", so a long name is cut, not the
  zone) and also shows in the simple look. Two small buttons on it: Map opens the world map on the
  turn-in with the way mark, Way draws the route there on the world map and minimap and points the arrow.
- **Rescue and escort quests say you may have to wait.** The person to free or to walk with often is not
  there yet when you arrive and shows up after a while. Such quests (the game's escort tag, else
  "Rescue / Free / Escort / Accompany" in the English name or objective) get an orange note in the
  quest tooltip and on their list card.
- **The whole "Do now" part can be hidden.** A switch on the Quest window page; off, the window is the quest list alone (with its Quests | Route tabs). The arrow and routes keep working.
- **The "Do now" lines can be hidden.** "Also here", "Next" and the Postpone | Plan buttons under the objectives are off by default now; a switch on the Quest window page brings them back. Back to route and the route's end card stay.
- **The quest list in two tabs: Quests | Route.** The route's stops leave the quest filters and get a tab of their own (with My routes and Recalculate); Quests keeps All, Zone, Class and Chain as small filters.
- **The quest list under zone headings.** Your zone first, then the others by name; a click on a heading folds that zone. Off with "Group the quest list by zone" (Quest window page); the Route filter keeps the route's order.
- **Nearby quests, a fifth tab beside the quest window.** Under Route planner, Zone progress, Dungeons
  and All my quests: the quests you have not taken, around you right now, nearest first, in the quest
  preview window (list on the left, the picked quest's details on the right). Its - and + change how far
  it looks (250 yd steps, 250-3000; also a slider on the Nearby quests settings page, which the "new
  quests nearby" card uses too). It follows you every few seconds and does not move the arrow by itself.
- **New quests nearby: your own level range, and a lighter window.** The card and window only offer
  quests from N levels below to N above your level: two sliders of their own on the Nearby quests page
  (default 4 below, 2 above) instead of the Route page's plan limit. The window keeps its list and detail
  panel but is plainer: a short heading with the range, each quest with a picture of what it is about
  (the item it collects, else the quest mark), its title, giver, distance and XP.
- **New skills and upgrades, and your action bars.** When you close the class trainer, a window lists
  the skills and ranks you learned, shows an upgrade next to the rank it replaces (mana, cooldown, cast
  time, range, and the numbers in the text: old > new) and checks your bars: an old rank still on a bar
  gets "Replace" (the new rank goes in its slot), a skill on no bar gets "Place" (the first free slot you
  can see). Nothing is placed without a click, unless you switch on "Replace an old rank on my bars by
  itself". `/ql spells` opens it any time (`/ql spells test` says what the client allows); at login it
  reminds you of skills you learned and never put on a bar. Options page "Level up".
- **Quests to hand in, as you enter a city.** Walking into a capital opens a small window of the quests
  in your log that are ready and handed in there, nearest first; "Go" points the arrow at who takes the
  quest. Once per visit, not on a flight or in combat; it closes by itself when the last one is handed
  in. `/ql handin` opens it any time in any zone; setting "List the quests to hand in when I enter a
  city" (Quest window page).
- **Quest card: how far, and Show on map.** A quest on offer says how far its work is from you (straight
  line; the nearest spot of its objectives, else of its hand-in), in the NPC's list and on the quest
  page; "Show on map" opens the world map on that spot and puts the way mark there.
- **Way mark on the world map.** Ctrl+click or Alt+click anywhere on the map (also on a quest icon,
  Questie's included) draws a pink line from you to that spot, to find the way. Click the mark again
  to take it away, click elsewhere to move it; it goes when you get within 25 yd. The arrow turns to
  it too, and the minimap shows the same line. Not part of any route or plan. The map key (bottom
  left) lists it, also while Questie draws the quest icons.
- **Quest icons on the maps, as a quest helper shows them.** Every quest in your log has an icon
  at every spawn of what it still asks (swords, a bag, a hand, a bubble), a ? where it is handed in
  and a ! where quests are given on the shown map (on a continent map, those of every zone on it);
  a repeatable quest's ! and ? are blue. On the world map and the nearest on the minimap; hover for
  the quests, click to point the arrow. Wandering quest NPCs of every quest walk a red line. The
  objective circles are off by default now (Maps page: "The current quest's areas as circles too").
  `/ql isaret <id>` shows whether the database calls a quest repeatable.
  Route stops show what you do there: the game's own ! and ? at a pick-up or hand-in, swords, a
  bag, a hand or a bubble at an objective; the stop's number sits in a small corner chip. With Questie installed every
  quest icon on the maps is Questie's: QuestLineage's own (these, the zone marks, the objective
  circles, the patrol lines) stay off, so nothing is drawn twice (Maps page: "Leave the
  quest icons to Questie when it is installed").
- **Quest marks on the world map, as the game's.** Open a zone's or a city's map (Orgrimmar, say)
  and its quests are on it: a yellow ! for a quest to take, a yellow ? for one to hand in, and for
  one in progress what it asks, in blue (swords, a bag, a hand, a bubble; a small grey ! for one
  still too high, when shown). A dungeon quest shows the dungeon's gateway instead, with its ! or ?
  small in the corner. A small tab in the map's corner says what each mark means and how many are
  on the map: hover it, or click it to keep that open (setting on the Maps page). Hover for the quests,
  click to point the arrow. On a continent map, the zone open on the Zones tab as before.

### Changed
- **New defaults: the author's own settings.** Fresh installs start with the quest list as cards at full opacity with panel borders, the quest tools panel on, QuestLineage's map icons off (Questie draws them), the Where? bar as a row, the flight card on, the plan looking 1250 yd out and 3 levels above you, nearby quests within 250 yd, zone progress at your level ±13 and the gear window 55 px from the character window. Nobody's saved settings change.
- **Zone progress: which levels to show.** A slider under the map, "Levels around yours" (±N, the
  right end means all): quests you have not taken and that fall outside the range leave the map and
  the REMAINING list; what is in your log always stays.
- **A click on a map mark opens the quest.** On the world map, a click on QuestLineage's ! and ?
  (and the objective icons) opens the quest information window, with every quest under the icon
  listed; Shift-click points the arrow, as a click did before.
- **A click on a quest opens its information.** In the current window's quest list, a click on any
  quest (a route stop, a handed-in one or another) opens the quest information window; the
  objectives still fold with the row's "–/+". Shift-click and right-click work as before.
- **The quest card says whether a quest is in your route.** While a route runs, an offered quest
  shows "In your route: stop 3 of 5", "Not in your route yet: after you take it, the guide asks
  whether to add it" (a follow-up of a quest you handed in), or "Not in your route".
- **A simpler main window.** The rail on the left has three places instead of eight: My adventure,
  Quests and Dungeons. Quests holds the quest list, Chains, Class, Zones and Search as small tabs
  over the list; Dungeons holds the dungeon list and its Loot. Each place opens the page you used
  last in it.
- **Pick which icons each map shows.** Maps page, "World map icons" and "Minimap icons": swords,
  bags, hands and bubbles, the ! and ?, and dungeon quests can each be turned off on either map.
- **Questie's icons first.** With Questie installed, every quest icon on the maps is Questie's and
  QuestLineage's own stay off (Maps page: "Leave the quest icons to Questie when it is installed",
  on; those settings dim while Questie draws). The route, the arrow, the corpse path and the
  gathering spots stay.
- **Icons that no longer pile up.** Objective spawns close together on screen share one icon
  (24-pixel cells; zooming in pulls them apart), each kind in its own colour: red to slay, gold to
  collect, green to use, white to talk to. The minimap groups the same way.

### Fixed
- **A route stop with nobody there.** A quest that could no longer be taken (an exclusive quest was
  done, or it is not for your character) stayed a stop of a running route and sent you to its empty
  giver. A re-plan now leaves such quests out and says so. `/ql route` lists every stop with its
  status, spot and giver for tracing a stop that looks wrong. While Questie is loaded the route stop
  badges show plain numbers (Questie draws the icons).
- **A "?" that led nowhere.** In Undercity the map showed the "?" of a quest handed in on the
  surface right on your spot (Undercity lies under Tirisfal, on the same coordinates); the two
  maps no longer share icons. A quest in progress with nothing to count got a grey "?" too, which
  looks like "hand in": it is a speech bubble now. The same "?" sat on the route's stop badge
  (both maps) of a quest still in progress whose objectives have no known spot (a dungeon's, for
  one): the route leads to its finisher, but the badge now shows what the quest asks, not a "?".
- **Plans offered quests Questie does not show.** While Questie is loaded and ready, QuestLineage now
  follows its list of available quests: one it draws no "!" for (a holiday out of season, a hidden or
  unavailable quest) is "Questie does not show it" and stays out of plans, zone lists and
  suggestions. Quests already in your log are never left out. Settings > Route > Planning has the
  switch; `/ql questie` shows what QuestLineage finds in Questie.
- **Holiday quests planned all year.** The quest database lists Midsummer, Brewfest, Hallow's End
  and similar quests (and their givers' spawns) all year, so My adventure planned a route to a
  festival NPC who was not there. They are now "Seasonal event" (locked) and stay out of plans,
  zone lists and suggestions until they are in your log; Settings > Route > Planning has a switch
  to count them as available when the event runs.
- **Timed quests that ran out.** The game lists them in red (failed) but QuestLineage kept a "?" on
  the map. A failed quest has no icon now, and the arrow leads to its giver ("Time ran out, take
  it again").
- **Settings window blank on first open.** Fonts and frame textures can arrive late right after
  login; the window draws itself again 0.5, 1.5, 3.5 and 7 seconds in.
- **"Start guide" said nothing once its window closed.** A card now tells how many quests are in
  the route (or were added to the running one) and which comes first.
- **Quests taken out of the plan came back on My adventure.** Leaving a dungeon or battleground
  quest out when starting the guide only changed the route; the plan was made again with it. And
  the quests you took out with the x were forgotten when the game restarted. Both stay out now,
  per character, and wait under "Can be added".
- **Flickering stop tooltips on My adventure.** Hovering a stop on the map enlarged its badge by
  scale, which also moved it off the cursor; it left, shrank and came back, again and again. The
  badge now grows inside its own frame and stays put.
- **Two windows at login.** A new player's first-run tour and the zone progress window opened
  within seconds of each other; the progress window now waits until the tour is done.

## 0.2.5 (2026-12-01)

### New
- **Blizzard theme.** A new theme (Appearance > Theme) in the game's own look, kept in
  QuestLineage's font (the game's fonts lack Turkish letters on this client): black grounds, the
  game's gold and white text, and the game's own frames on every QuestLineage window (the current
  quest window and its tabs, the main window and what it opens, zone progress, the quest card, the
  settings, What's new, the flight card, the Where? bar, notification cards and tooltips): a gold
  title plaque on each window, the game's close buttons, red buttons, the quest log's +/- buttons,
  check boxes, radio buttons, sliders and edit boxes. Another theme gives the usual look back at
  once. "Borders on the quest windows" (Appearance > Window size, off by default) adds their edges.
- **All my quests.** A fourth tab beside the current quest window (and `/ql quests`) opens every
  quest in your log in a window of its own, grouped as the game's quest log groups them (your zone
  first, quests ready to hand in first): level, how far each is, the distance, a search box, how
  many are ready and how much quest XP they hold, where finishing them all leaves you (an
  estimate), and the picked quest's details on the right. A right-click opens it in the main window.
- **A simple look for the quest list.** "Quest list look" on the Quest window page: Simple drops
  the cards, bars and where-to lines and writes each quest as the game's tracker does: "[12] Title"
  and "- Boar Ribs: 3/5" lines. Clicks, filters, routes and item buttons work as before.
- **Icons for what an objective asks.** The current quest's areas on the minimap and the world
  map carry an icon in the middle: swords to slay, a bag to collect, a hand to use, a bubble to talk
  (setting on the Maps page). Nameplate badges show the same instead of the quest mark, and a
  creature that drops what you collect shows that item's own picture (the Nameplates page can
  show the bag instead, or the old mark).
- **Where a wandering quest NPC walks.** When the current quest's giver, the one to hand it in to or
  a creature it asks for walks a route (the quest database's patrol), the route shows dashed on the
  minimap and the world map, with its name where it starts, and the arrow leads to the nearest part
  of it. Setting on the Maps page; `/ql devriye` tells what the database knows of the target's patrol.
- **The game's own icons on the Where? bar.** Hammer and anvil for repair, the Hearthstone for the
  inn, your faction's mount for flights, your class's emblem, each profession's own icon in the
  "..." panel, the same on the world map's marks. "The game's own icons" on the Where? page turns
  them off. In the Blizzard theme the bar and its panel sit in the game's frame.
- **Current quest window opacity.** A slider under Appearance > Window size (0-100 %; at 0 only
  the text is left).
- **Ask before showing the way.** With "Ask before showing the way to a quest I accept" (Quest
  window page), a quest you accept asks first: Show the way, or leave the arrow and the route.
- **Fold the quest tools panel.** A "–" button in its header folds it down to the header, which
  still says how many items and creatures it holds; "+" opens it again. Its key bindings keep working.
  Also a setting on the Quest window page.

### Changed
- **New installs start from the author's own settings:** the Blizzard theme, the simple quest list,
  a see-through current quest window (20 %) without borders, the classic arrow, the route line with
  arrows, smaller route plans around you (5 quests within 500 yd, up to 2 levels above you), "ask
  before showing the way", only the current quest's areas on the maps, the Where? bar standing
  upright, no flight card. Existing settings are kept as they are.
- **The quest tools panel is off by default.** Turn it on with "Quest tools panel" on the Quest
  window page (it was turned off once for everyone; quest items still sit beside their quests in the
  current window's list).
- **Nameplates show the item a creature drops** instead of the bag (also for existing settings that
  still had the first default).

### Fixed
- **My adventure: the plan buttons answered late.** "Not taken yet", "Grey quests", the filters and
  the steppers waited half a second before anything changed; now they light at once and the plan
  follows on the next frame, and the region cards are only worked out again for the level band.
- **Quests taken before QuestLineage were missing.** The game lists only the quests under open
  headers of its quest log; a zone folded there hid its quests from every list. QuestLineage now
  opens folded headers while it reads the log and folds them back at once.

## 0.2.4 (2026-12-01)

### Fixed
- **Quest card: the game's quest window showed beside it.** The game's window no longer opens at
  all while the card stands in for it (it showed beside the card, WoWTR's parts on it). Should the
  card not show for a quest, the game's window opens instead. `/ql kart` reports the state.
- **Quest card: hand-in and progress texts in Turkish.** They came in English although WoWTR has
  them; now WoWTR's text is used, with your name, race, class and $G forms filled in.

### New
- **Dungeon loot.** A "Loot" tab under Dungeons lists every dungeon with how many upgrades for you it
  drops; open one for the gear every boss drops (weapons and
  armour only, none above your level), in the game's boss order, then the dungeon's other creatures: each item with its slot, item level and required level,
  the game's tooltip with a comparison, and a ▲ when it beats what you wear. From the database and
  from what you loot inside yourself (remembered, so the list fills in over time). No drop rates: no
  source QuestLineage may include has them. Shift-click links an item, Ctrl-click tries it on.
  `/ql dungeon loot` shows what the list is made of. The right-hand pane lists what in the dungeon is
  an upgrade for you, the quests that need the picked boss, and the item you click: its stats, what
  it replaces, who drops it and which other dungeons drop it too.
  Settings (Dungeons page, Loot): gear above your level, lowest quality, only upgrades, the dungeon's
  other creatures, remembering what you loot.
- **Quest items in the quest list.** A quest in the current window's list that has an item to use
  shows it beside its name, as the quest tools panel does: click to use it. Placed out of combat
  (the game allows no more); in a fight they stay where they were.
- **A window while you fly.** On a taxi a large window opens and the game's interface fades out
  (it comes back when you land, a fight starts or the window closes; also a button for it). Three
  pages: where you land (the zone on its map, the quests to hand in and to take there; click one for
  its giver in 3D, objective and story, and "Point the way on landing"), this session (quests, XP,
  XP per hour, about when your next level comes: an estimate) and tips about QuestLineage. The time
  left is in its header. Settings: Route page, "In flight". `/ql ucus` shows it without flying.
- **What's new.** After an update, four short pages on what changed (dungeon quests, your own route
  through a dungeon, your place inside), each with a "Try it" button. Once per version; again with
  `/ql news`, the General settings or the "NEW" badge in the header. New features also carry a small
  "NEW" dot on their own buttons until you click them.
- **"Where?" bar: arrival.** Reaching the place you picked on the bar (flight master, repair, inn...)
  shows a "You have reached your destination" card and the arrow goes away; if you left a route for
  it, the arrow turns back to the route's next stop. Off with "Close the arrow when I reach the place"
  ("Where?" bar settings, On arrival).
- **Gear window beside the character window.** Opening the character window (C) opens the gear
  window on its right; closing it closes both. Dragged away or opened by hand, the gear window stays
  on its own. Off with "Show the gear window beside the character window (C)" (Gear settings).
- **Gear window reworked.** A Blizzard look (gold-edged dialog like the character window; the old
  theme stays a choice in Gear settings), the average item level of what you wear with a bar against
  your level, filter buttons (All / Weapons / Armour / Jewellery), the game's item comparison on
  upgrade rows ("Replaces: ..."), and on a quest reward: click points the arrow, right-click opens the
  quest. Beside the character window it can be shifted left or right (Gear settings). Three tabs
  instead of one long list: upgrades from quests (first, your log's then the ones nearby, each with
  how many levels it gains), the auction house scan, and what you wear.
- **Side tabs: icons only.** The Route planner, Zone progress and Dungeons tabs beside the current
  quest window show just their icon; hovering slides the tab out with its name. Their tooltips are gone.
- **Dungeons tab.** A new button on the navigation rail lists every dungeon, raid and battleground
  (those without quests for your character too, so their maps can be opened): those in your level band first ("For your level"), then
  dungeons, raids and battlegrounds, each with its level band, done count and quests to take. Open
  one to see its quests (a quest belongs to a dungeon when it is set there or needs a creature that
  lives there), sorted and filtered like a zone's. Under them, "Point at the entrance" turns the
  arrow to the entrance the database gives (when it has one; never guessed) and "Add to route" /
  "Start a route" puts the quests you have or can take now into your route without asking the
  dungeon question again. `/ql dungeon [area]` shows what the database gives for a dungeon.
  `/ql dungeon test` (inside a dungeon) shows what the client and the database give there: your
  position, the floors, the map pictures and the creatures with spots.
- **Inside, outside and a plan for a dungeon.** Over a dungeon's quests: All · Inside · Outside ·
  Plan. Inside are the quests done in the dungeon (marked when they are picked up or handed in
  outside); outside are their prerequisites (a few steps back), the quests that lead to it and what
  it opens. Plan lays it out in three parts: before you go in (prerequisites, pick-ups outside),
  inside the dungeon, and the turn-ins outside after; quests still too high or locked are counted,
  not planned. "Start a route" / "Add to route" now follows that plan (with a route running you can
  add to it or start the plan as a new route).
- **Dungeon maps.** Open a dungeon on the Dungeons tab and its map shows in the middle of the
  window, one floor at a time with a button per floor. Where the client gives no map art for a
  dungeon, its classic floor pictures are drawn from the game's own files. Every dungeon is listed,
  also those without quests for your character.
- **Your own routes on dungeon maps.** Under a dungeon's map: Edit, then click to put points down
  (Shift-click puts one between two, drag moves, right-click removes), Undo, Clear, New for another
  route, ‹ › to switch routes. Routes are saved per dungeon for all your characters. When you go into
  a dungeon its route is loaded: a small dungeon map window opens with the route and a "ROUTE LOADED"
  card says which (both can be turned off: Settings > Route > Dungeons). Where the game shows your
  position inside, your dot is on the map and the next point moves on as you reach it; where it
  does not, ‹ › move it on. `/ql dungeon map` opens the window.
- **Bosses on your dungeon route.** While editing, click a point and pick who is there from the
  dungeon's creatures (elites first). The point then shows the boss's face, larger, with its name
  and number, on the Dungeons tab's map and in the dungeon map window. (The database has no places
  inside dungeons, so bosses go where you put them.)
- **Your place inside dungeons, and bosses from the game.** The game hides your position in
  dungeons; while the dungeon map window is open and you stand still, QuestLineage works out your
  place from the game's distances to flight masters (ForeverDungeonRoutes' locator, MIT) and shows
  it on the map; the next point then moves on as you reach it. Your tracked quest or pin is put back
  right after each measurement; a game patch may stop this (Settings > Route > Dungeons, "Find my
  place inside dungeons"). The dungeon floors now come from the game's map tables, with their names,
  and the boss list from the game's encounters, in its order; a killed boss moves your route past its
  point even without a position. Your dot also follows you while you walk (measured about once a
  second, gliding between measurements); "Also while I walk" turns that off if the game stutters.
- **A tidier settings window.** Descriptions never run over the next setting any more: every page is
  laid out by measuring its texts (also in Turkish and after a language switch). The window is wider
  and can be sized from its corner; the menu is grouped under headings (General, Quests, Maps and
  routes, Dungeons, Tools) with new pages: Appearance (theme with a live sample, font, window sizes,
  length unit), At the NPC, Nearby quests and Dungeons. The "Where?" bar page shows a sample of the
  bar; dependent settings have a guide line.
- **Zoom on dungeon maps.** Mouse wheel zooms at the cursor (up to 6x), dragging moves the map,
  buttons in the corner zoom in, out and back to the whole floor, and "Follow" keeps your dot in the
  middle while zoomed (a drag leaves the map where you put it for a few seconds). The dungeon map
  window also has a Bigger / Smaller button and can be sized up to 1600 x 1100.
- **Bosses appear on the dungeon map by themselves.** No database has boss places inside dungeons,
  so QuestLineage learns them: when a boss dies, the place you stand at its corpse (measured by the
  locator) becomes its spot, saved for all your characters and averaged over later kills. Next time
  the boss shows on the map with its face and name, ticked once killed on this run; while editing, a
  click on it puts a route point there with that boss.
- **Horde and Alliance emblems** before every dungeon quest, and switches to list your own quests,
  the Horde's, the Alliance's or all of them.
- **A Dungeons side tab** on the current quest window, under Route planner and Zone progress: it
  opens the Dungeons page, on the current quest's dungeon when it is a dungeon quest.

## 0.2.3 (2026-11-30)

### New
- **"Recalculate" for a running route.** On the current quest window's Route tab (and `/ql reroute`):
  the stops are put in their shortest order from where you stand, by their distance to each other.
  Up to 7 stops every order is tried; longer routes get nearest first, 2-opt and a stop-by-stop
  pass. Your own order, an old plan's steps and being off the route are dropped; the quests and what
  is done stay. A card says the new length and the old one (straight-line estimates).
- **New routes start in their shortest order too.** "Build route" from your ticks uses the same
  search as "Recalculate", and My adventure's plan puts its stops in the shortest order that keeps
  every quest's pick up, do and turn in in turn (up to 7 stops every order is tried, more: stop by
  stop moves). A turn-in may now come on the way when waiting for it would mean a long walk back at
  the end. Re-plans while you play (a stage changes, a hand-in) keep the quick way, so the arrow
  does not swing.
- **A "quest accepted" card instead of the main window.** Accepting a quest no longer opens the big
  window (it came up on its last page, often My adventure). A card names the quest, its objective,
  XP, distance and where it stands: on a route "ROUTE · STOP 3/7" and the next stop, in a chain
  "CHAIN 2/5". A click shows its details. (Setting: Quest tracking > At the NPC > When I accept a
  quest: a card, the QuestLineage window, or nothing; the old "open the window" switch becomes the
  card.)
- **My adventure, rebuilt.** The route planner page now keeps itself up to date: taking or handing
  in a quest, walking about 150 yd, a new zone or level and every plan setting make the plan again
  (no more "Refresh suggestions" needed). A plan you reordered by hand is kept; a "Plan can be
  updated" chip offers the new one instead. New look:
  - **On top:** tiles (quests, stops, ~distance, quest XP at your level), where the plan leaves you
    (level bar) and a large "Start guide".
  - **Controls on the page:** not taken yet, grey quests, All / Class / Chains, levels above, number
    of quests and radius, each changing the plan at once (the Options page has them too).
  - **The way, stop by stop:** a timeline with a coloured disc per stop (pick up, do, turn in), quest
    titles in their difficulty colour, place, distance and the XP a stop's turn-ins give; ↑ ↓ ×
    appear on hover; a click shows the stop's quests in the quest preview window.
  - **The plan's map:** your zone's map with numbered badges and the way between them in your route
    line's style; hovering a stop lights it on the map and back.
  - **Can be added:** quests near you left out by the limit or a filter, and the ones you removed,
    each with a "+".
- **Completed route stops fold away.** In the current quest window's Route tab, handed-in stops no
  longer sit among the open ones: they wait under a folded "COMPLETED (n)" heading at the end.
- **The quests a "new quests nearby" card offers, in a window of their own.** A click on the card no
  longer jumps to My adventure: a window opens with the quests on the left (level, title, giver,
  distance, XP) and, beside them, the picked one's details as in the main window (the giver in 3D,
  objective, tasks, where it starts, rewards). The arrow points at its giver; "Plan them in My
  adventure" takes you to the plan. It can be dragged; Escape closes it. `/ql nearby` (`/ql yakin`) looks around at once
  and opens it.

### Fixes
- **Following your own map route no longer deletes your quest route.** "Follow" on a route you drew
  stopped the running quest route for good. It now waits under My routes and comes back by itself
  when you reach the last stop of your own route or press Stop; if you point the arrow elsewhere by
  hand, it keeps waiting there.

## 0.2.2 (2026-11-29)

### New
- **Search in the settings.** A box at the top of the settings menu: as you type, every setting,
  heading and note with your words is listed with its page and group (English or Turkish, capitals
  and Turkish letters do not matter). A click opens the page, scrolls to the setting and lights it
  for a moment; Enter goes to the first result, Escape clears the box.
- **"While you are here": the arrow leaves a turn-in for nearer work too.** Without a route, when the
  arrow's quest is ready to hand in but another quest's work is nearer (by the turn-in setting), the
  arrow goes to that work first and a card says so ("Do X too while you are here"); a click on it goes
  to the turn-in instead. With only turn-ins left it goes to the nearest one. Quests that open the
  next quest of a chain are handed in on the way, as in routes. (Setting: Route > Planning > The arrow
  waits with turn-ins too.)
- **Dungeon quests are asked about before they go into a route.** Ticking one on the Quests tab,
  adding one to a running route, "Suggest" and My adventure's "Start guide" now say which quests are
  done inside a dungeon (and which one) and ask: "Add them too", "Leave them out" (the rest goes on)
  or Cancel. A quest ready to hand in is not asked about (it is turned in outside), nor one you said
  yes to already this session.

### Fixes
- **Turn-ins wait again.** With work ahead and a turn-in behind you, a route could still send you
  back to hand in first and then out again: the step that shortens the route afterwards counted the
  way to a turn-in as longer wherever it stood, so leaving it for last never paid off, and it undid
  the "nearby work first" choice. A turn-in now counts as longer only while other work is left after
  it; handed in last, it is a plain stop (the same in My adventure's plan).

## 0.2.1 (2026-11-29)

### New
- **Zone progress.** How much of a zone you have done, in a window of its own: a large ring with the
  share and the count, tiles (done, in your log, to take now, later), the quest XP still to take there
  (at your level, an estimate), the remaining quests (a click points the arrow) and the done ones
  (folded), and on the right the zone's map with your quests' pins. It opens by itself the first time
  you enter a zone, and again once you have done one of its quests since (it fades after a few
  seconds; the mouse holds it). The Zone progress button beside the current quest window, a click on
  its zone tab and `/ql zone` (`/ql bolge`) open it any time. (Setting: Quest tracking > Show a zone's
  progress on entering it.)
- **Two buttons beside the current quest window: Route planner and Zone progress.** My adventure was
  only a click away through the minimap button, which many never notice. Two named tabs now wait
  tucked into the window's side (the side with room: right while the window stands on the left of the
  screen, left otherwise), one under the other and the same width, only their tips showing ("Route",
  "Progress"). The mouse slides one out in full ("Route planner", "Zone progress") with its tooltip
  under it; a click opens My adventure or the zone progress window, a second click closes it. They
  replace the small zone icon on the QUESTS header. (Setting: Quest tracking > Buttons beside the
  window.)

### Changes
- **The arrow steps aside during a flight** (the flight timer shows the way) and comes back on landing.
- **A slimmer flight timer.** One thin strip: the flight icon, where you are going and the time left
  ("~0:12"; the "~" means an estimate from the data and goes once you have flown that leg yourself),
  with the progress as a thin line along its bottom. What the time rests on is in its tooltip.
- **QuestLineage's windows by default.** On a new install the game's own quest tracker is hidden
  (as before) and so is the game's quest window at quest givers: QuestLineage's current quest window
  and quest card take their place. Both can be turned back on in the settings (Quest tracking), and
  the tour's "On your screen" step asks about them. Settings you changed yourself are kept.

### Fixes
- **`/ql here` shows where you stand again.** It always answered that your position was not known
  (a Lua expression kept only the map of the three values it needs).
- **`/ql line`** tells why the route line shows on the maps, or not: the setting, what each map
  draws, the line style, whether there is a route or an arrow target and its first stop, what the
  minimap drew last and the last drawing error.
- **"Open on the world map" brings the quests along.** From the zone progress window the world map
  opened at the zone but without its quests' pins (they only followed the zone picked on the Zones
  tab). The zone the button was used for now gets its pins; picking a zone on the Zones tab takes
  over again.
- **Open windows follow a language switch.** The zone progress, gear, My routes and class trainer
  windows and the auction house panel stayed in the old language until they were opened again; they
  now change at once.

## 0.2.0 (2026-11-29)

### New
- **Nearby ore veins and herbs on the maps.** With Mining or Herbalism, the spots around you where veins
  and herbs can appear (from the database) show on the world map and the minimap: each kind in its own
  colour, ringed in the game's skill colour (orange, yellow, green, grey). A click points the arrow there.
  The spots are possible places, not live nodes, and say so. A new "Gathering" settings page (radius,
  kinds, grey and too-high ones); `/ql maden` and `/ql ot` show what the database knows.
- **Where a route leaves you.** While a route runs, the current quest window shows a "Route end" card:
  the level you reach and the XP its quests bring (each at the level you will have by then), with a level
  bar; My adventure shows the same for the plan. Quest XP only, an estimate (said so); a setting on the
  Route page turns it off.
- **Class trainer after a level up.** Open your class trainer once and QuestLineage remembers the skills
  you have not learned; at each level up a card names the new ones, what still waits and the cost, and a
  click points the arrow at the nearest class trainer. Before the first visit it only reminds you at even
  levels (an estimate). A new "Level up" settings page; `/ql trainer` opens a window with every skill:
  open now, at later levels, cost and your money.
- **Route settings page.** Settings > Route gathers every route setting: how many levels above yours a
  suggested quest may be (0-10, was fixed at 3), grey quests not taken yet, quests per plan, how far to look,
  quests not taken yet, the route on the world map and minimap, getting there, and your own routes.
- **Pointing the arrow elsewhere no longer ends your route.** The route is kept and marked "off route";
  "Back to route" in the current quest window returns to it (so does handing in the quest you left for,
  or pointing at the route's next stop). Only Stop ends a route.
- **My adventure plans in steps.** Quests are split into pick up, do and turn in, nearest first, each step
  after the one before it; steps at one place share a stop (two quests from one giver, turn-ins to one
  person). Quests of your zone not taken yet can be included (a switch). Move stops within those rules,
  remove quests from the plan (they stay in your log), see the steps without a known spot apart. The route
  then follows the steps. Region suggestions say what they rest on and what is not known (XP of some
  quests, quests without a spot, travel time; no XP per hour). The Quests tab's "Suggest nearby quests"
  uses the same planner.
- **"Do now" in the current quest window.** Under the objectives: the other quests you can do at the same
  place ("Also here", within about 150 yards, straight line), what comes next (your route's next stop, or
  the nearest other quest), a **Postpone** button (moves the quest to the end of your route, or turns the
  arrow to the next quest; the quest stays in your log) and **Plan** (opens My adventure).
- **Roads and a flight timer from Mapzeroth.** The arrow and the map lines follow roads (Mapzeroth's road
  data, MIT); a countdown while you fly, from recorded leg times (Mapzeroth and InFlight, both MIT), replaced
  by your own time once you have flown a leg. Times are estimates until then.
- **Quest item buttons and creatures to target.** A small panel for the current quest: a button for
  each item the quest has you use (click, or bind a key), and the creatures it still needs with
  your count (for an item to collect, the creatures that drop it); a click targets one when it is near. Both can be bound to keys (Key Bindings >
  AddOns). Shift+drag moves the panel. (Setting: Quest tracking > Quest item buttons.)
- **Quest items in tooltips and bags.** An item's tooltip names the quests in your log that need
  it, with your count, and bag slots holding a quest item get a small quest mark (amber while
  needed, green when that objective is done), so nothing gets sold by mistake.
- **Your gear against your level.** `/ql gear` opens a window with every slot: the item, the level it is
  made for, how many levels behind yours it is (fine / getting old / old; "old" from 10 levels, a slider)
  and empty slots, weapons first. Below it, the quests in your log and your zone whose reward beats what
  you wear ("Main hand: Lv 6 → Lv 14"); a click opens the quest and points the arrow. Those quests also
  get a green ▲ in the Quests list and the current quest window, and a line in their tooltip and offer
  window. It compares item level and quality, not stats, and knows which armour and weapons your class
  uses: an estimate, said so. (Settings: the new "Gear" page, with a button that opens the gear window.)
- **Several routes.** Up to 10 routes per character. Starting a route while one runs no longer
  refuses: My adventure asks whether to add the plan's quests to the running route or to keep it
  waiting and start the plan as a new route. Nothing is dropped: a waiting route continues later
  where it was left, and quests handed in meanwhile count as done in it too. "My routes" (the
  current quest window's Route filter, My adventure, `/ql routes`) lists them: continue, keep
  waiting, stop, delete. Each route is named by its number and zone ("Route 3 · Durotar").
- **Gear for you at the auction house.** With the auction house open, a "For you" panel beside it
  scans usable weapons and armour around your level (a few seconds, page by page) and lists those
  that beat what you wear: the item, "Main hand: Lv 6 → Lv 14", the price, red when you cannot pay it
  and grey over your budget (50% of your money, a slider). Items whose main stats are all of no use to
  your class (intellect for a warrior ...) are left out, and a quest that rewards as good an item for
  that slot is named. QuestLineage never buys: a click finds the item in the auction house and you buy
  it. The last scan shows in the gear window with its age. The panel can be dragged (right-click or the "Gear" settings page puts it back). `/ql ah test` says what the client offers.
- **A warning for quests above your route level.** While a quest's offer window is open (QuestLineage's
  card or the game's window), a red line warns when the quest is more levels above yours than the
  Route page's "Quests up to n levels above yours" allows, e.g. "Level 14: 5 levels above yours (your
  route setting allows 3)". You can still take it; a switch on the Route page turns it off.
- `/ql here` prints where you stand (map and coordinates); `/ql actions` explains the quest item and target panel.

### Fixes
- **No more empty rows in the quest list.** An objective the game sends without text is named from
  the database, with its counter. A quest with nothing to count shows its objective sentence. Every
  row also gets a line with where to go next (who to turn in to, or the objectives' zone) and the
  straight-line distance.
- **A clearer quest item and target panel.** A "QUEST TOOLS" header holds the quest's title.
  - Item rows show the icon with its count and cooldown, the item's name, "Click to use", how many
    are in your bags, and the bound key.
  - Creature rows show the face, the name, what it is for ("Kill", "Drops Boar Ribs" …), its level
    and zone, and the counter with a thin bar. No row is left without text any more.
  - A creature the database lists under two ids (names differing only by spaces or case) gets one
    row, not two identical ones.
  - A creature that drops the item you collect shows the item's picture as a tile on its row
    (framed in the item's quality colour), and its tooltip shows the picture beside the item's name.
  - The creature row's tooltip shows the creature's face (a 3D portrait) on its right.
- **The quest list as cards.** Each quest is a soft card with an edge in its colour: green when
  ready, the accent for a route stop, otherwise its difficulty. Each objective is its own line with a
  ring or a filled disc, its counter on the right and a thin bar. A pin marks the where-to-go line,
  and the quest's overall progress runs along the card's bottom edge.
- **The arrow steadier, and in step with the route on the map.** Three causes of an arrow that
  swung or disagreed with the map's line:
  - The road-or-straight choice was made again every frame from where you stood: near its threshold
    it flipped back and forth, and the map's line and the arrow decided apart (one on the road, the
    other straight). Now one decision per destination is shared by both and changes only when the
    other way is clearly better.
  - With creatures spread over two places about as far away, the nearest flipped between them as you
    walked. Another place now takes over only when it is clearly nearer.
  - A route's chosen spot from before a stage change (objectives done, not re-planned yet) could send
    the arrow back; such a spot is no longer followed.
- **A tour on the first start.** The first time QuestLineage starts on an account, a short tour
  opens: a few choices first (language, colours, how the way shows on the maps and its line, which
  parts stay on the screen), then a walk through the real windows, each lit with a glowing frame
  and explained on a card beside it (the minimap button, the window and its lists, the chain tree,
  the detail panel, the arrow, the current quest window, My adventure, My routes, the "Where?" bar,
  the quest item panel, the gear window, the settings). Back / Next / Skip; it waits during combat;
  `/ql tour` (`/ql tur`) and a button on the settings' General page start it again.
- **Route line styles.** The Route page has a "Route line" group: five styles for the line on the
  world map and the minimap (glowing, the default; thin solid; dashed, the dashes crawling towards
  the next stop; dotted like breadcrumbs, the dots marching on; arrows pointing the way), the
  theme's colours or your own (a colour picker; later legs fade), a thickness slider (50-200%) and a
  live preview that shows the choice moving.
- **How the way shows on the maps: one choice.** The Route page's two switches (world map, minimap)
  became one choice with five options: the line on both maps (default), the line on the minimap only,
  on the world map only (the other map then shows the stops as icons), icons only (the stop you go to
  large and numbered, the later ones small and faint, no line), or nothing. It covers a route and the
  arrow's target alike; the way to your corpse keeps its own setting, and editing your own route or a
  detour always shows its line. Saved switches carry over.
- **Nearby work before handing in.** A route sent you back to hand in a quest as soon as its
  objectives were done, even with other work right there. Now a turn-in waits while other work
  (objectives, pickups) is near: its way counts 2.5 times longer when the route chooses what comes
  next, so the work around you comes first and the hand-ins follow, often together at one giver. A
  turn-in that opens the next quest of a chain is never held back. My adventure plans this way, and a
  route from it orders what is left again from where you stand whenever a quest's stage changes (an
  order you set by hand is kept). A slider on the Route page: 100% = by distance alone, up to 500%.
- **Texts no longer missing on the first start.** On the first start of the game (not after a
  /reload) some windows showed their frames but no text, because the font was still loading when
  the text was set. QuestLineage now writes those texts again once the font is there: shortly after
  a font size is first used, after entering the world, and when a window first opens.
- **Our own settings window.** The settings no longer sit inside the game's options: they open in
  QuestLineage's own window (the theme's colours, the menu with an icon per page, the OzgurX badge),
  dragged anywhere (the spot is kept), closed with Escape. The minimap button's right-click and
  `/ql options` (`/ql ayarlar`) open and close it; so does a gear tab on the current quest window's
  top edge (beside the lock; it lights up and turns while hovered). The game's options keep a small
  page that opens it.
- **New quests nearby, as a card.** While you travel, QuestLineage looks around now and then (after
  about 150 yards walked, at most every 20 seconds; on a new zone, a level up, a hand-in) with My
  adventure's planner and its rules (your level limit, grey quests, the search radius), and tells
  you about quests you have not taken yet: their level, giver and straight-line distance; each once
  per session, never in combat or on a taxi, never a quest already on your route. A click opens My
  adventure. (Setting: Quest tracking > Other quests nearby > Tell me about new quests nearby.)
- **"Where?" places on the world map.** A click on a bar icon (a trainer, a profession, a vendor, a
  service) now also marks the place on the world map: the chosen NPC large with the category's icon,
  its name and a pulsing ring, the others of that kind nearby small and faint (a click points the
  arrow there instead). The marks go when the arrow points elsewhere. (Setting: "Where?" bar > Mark
  the place on the world map.)
- **Deleting a route leaves nothing behind.** The ticks a route was built from stayed after it
  was stopped, kept waiting or deleted, so its quests came back ticked on the Quests tab, one by one
  to undo. A route now takes its ticks when it starts, and a stopped route also clears the old
  "Completed" rows from the Route filter.
- **Upgrades only for your class.** A bow was suggested to a warrior: wearable, but a warrior only
  pulls with it. Ranged pieces now count only where they are the class's weapon (a hunter's bow, gun
  or crossbow, a caster's wand), and quest rewards whose main stats are all of no use to your class
  (intellect and spirit for a warrior ...) are no longer marked, as at the auction house.
- **A way back when you clicked a quest by mistake.** A click on a quest points the arrow at it;
  the current quest window now shows a chip on its top line for that: "× Back to route" while a route
  runs (you are off route), "× Release arrow" without one. It does what a right-click on the arrow
  does, and is worded so it is never taken for the abandon cross.
- **The Quests tab's tick boxes while a route runs.** A box ticked during a route looked like a route
  stop but did nothing, and could not be undone there. Now the boxes show the route itself: a click
  takes a stop out of the route (the quest stays in your log) or adds a quest to it, and the tooltip
  says which.
- **The route's level limit holds for chain follow-ups too.** "The chain continues" judged a
  follow-up quest with a fixed +3 and offered it for the plan at any level; it now uses the Route
  page's "Quests up to n levels above yours" and does not offer a quest above it (a note says so).
- **No more road loops to a nearby stop.** When the nearest road ran away from a stop close by and
  looped back (open land like the Barrens), the minimap line and the arrow went the long way round.
  A road more than 1.8 times longer than the straight line (the planner's own cost of walking off the
  road; stops within 1000 yards) is now skipped and the way goes straight. Without terrain data a
  straight line is an estimate.
- **Shift-click on a route quest points the arrow again.** On the current quest window's Route
  filter, Shift-click made the quest the next stop but left the arrow alone while you were off
  route; now it also points the arrow at it and returns you to the route.
- **Boats as they run on WoW Forever.** The Menethil boat runs a one-way loop: Menethil Harbor ->
  Southshore -> Auberdine -> Menethil Harbor. Directions no longer send you back the wrong way.
- **The arrow points at nearby quests again.** Travel directions took over even for quests down
  the road: the arrow could say "use your hearthstone" or send you to a flight master instead of
  pointing at the quest giver. Now a quest closer than about 1500 yards always gets a straight
  arrow; a flight, boat or zeppelin is only suggested when it saves at least a minute, and the
  hearthstone only when it saves several minutes. A suggested hearthstone is a hint on the label;
  the arrow keeps pointing at the quest.
- **Detours work on the way to a travel step.** A detour drawn on the map now belongs to the place
  the arrow is leading to (flight master, dock, tram), and the arrow follows it there.

### Changes
- **The flight timer is removed.** The game does not tell addons how long a flight takes, and
  its estimates for routes not flown yet were too far off to be useful.
- **The map shows the way one step at a time.** On a trip with a flight, boat, zeppelin or the
  tram, the world map line goes to the next step only (e.g. the Deeprun Tram in Ironforge), then
  to the step after it once you get there, and finally to the quest.
- **Route on the minimap for the arrow's target.** The minimap now also draws the way to whatever
  the arrow points at (a quest or the next travel step), not only planned routes: a glowing line
  with flowing lights and a pulsing marker that waits on the rim when the target is further away.
  (Setting: Maps > Route on the minimap.)

### Tip after updating
- Detours drawn before the update toward a far quest belong to the quest's own spot; draw them
  again on the way to the travel step.

## 0.1.0 (2026-11-27)

First release on CurseForge.
- Quest chain trees with a detail panel (giver in 3D, objectives, story, tasks, rewards).
- Quests, Chains, Class, Zones (with zone map) and Search tabs.
- Getting there: the quickest way to a quest in another zone or continent (ride, flight paths,
  zeppelins, boats, Deeprun Tram, hearthstone), as a clickable timeline.
- Quest arrow, routes over ticked quests, own routes and detours on the world map.
- Current quest window, quest card, nameplate badges, "Where?" bar, flight timer, hints.
- OzgurX brand.
