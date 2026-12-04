<p align="center"><img src="logo.png" alt="QuestLineage" width="160"></p>

# QuestLineage

*by OzgurX* · Quest chain trees, a quest arrow and travel help for **World of Warcraft: Forever**
(client 1.60.1, Interface 16001).

Pick any quest and QuestLineage draws its whole lineage as a family tree, from the first quests at
the top down to the last: the quests that must come before it, the breadcrumbs that lead to it, the
follow-ups it opens and the quests that taking it closes for good. Each card shows the quest's state
for your character.

## Requirements

- **QuestieDB** (required): all quest data is read through QuestieDB's public API. QuestieDB's
  files are never changed.
- **WoWTR** (optional): when it is loaded, a Turkish option appears; quest titles, objectives and
  the interface are then in Turkish.

The included Forever road, city street and flight data comes from [Mapzeroth](https://github.com/tr0tsky0/Mapzeroth)
by tr0tsky and is distributed under the MIT license; see `LICENSE-Mapzeroth.txt`. Its flight leg times come in part from
[InFlight](https://github.com/LudiusMaximus/InFlight) (MIT; see `LICENSE-InFlight.txt`).
The dungeon floors, boss encounters, flight master places and the locator that finds your place inside
dungeons come from [ForeverDungeonRoutes](https://github.com/Checkov23/ForeverDungeonRoutes) by Checkov23
(MIT; see `LICENSE-ForeverDungeonRoutes.txt`); the locator's technique is that of Dungeon Maps Navigation by
Stiven_RS. Its routes and the maps of the new dungeons are not included.
The walking path of the route line and the arrow comes from the walking-map addons that ship beside QuestLineage
in the same package: `QuestLineage_Nav`, `QuestLineage_Nav_EK` and `QuestLineage_Nav_Kalimdor`, a modified copy of
[Polestar](https://github.com/fitzforge/polestar)'s Polestar_Nav (by way of ForeverTrail_Nav): its router started from
[Shortest Path Forever](https://github.com/cjber/shortest-path-forever) by Cillian Berragan, its maps are Leffe's
navigation maps. Those three folders are **GPL-3.0-or-later** (their own `LICENSE`, `NOTICE.md` and `CREDITS.md`);
QuestLineage itself only calls their public API and stays MIT.

## Features

| Place | What you get |
|---|---|
| First start | A short tour: a few choices (language, colours, the way on the maps, the parts on your screen), then every window lit and explained beside it. `/ql tour` starts it again. |
| Main window (`/ql`) | Lists on the left: **My adventure**, **Quests** (what you can do now, most XP first), **Chains** (chains of your zone), **Class** (your class quests), **Zones** (every zone with quests for you, by level band, with the zone's map and quest pins) and **Search** (quests and creatures). Filters and XP · Level · Near sorting. Picking a quest opens its family tree and a detail panel: the quest giver in 3D, objective, **how to get there**, story, tasks with portraits and item icons, rewards and the quests before and after it. |
| My adventure | A plan for the quests around you in steps: pick up, do, turn in, nearest first, nearby work before going back to hand in (chain turn-ins never wait). Move or remove stops, include quests not taken yet, see the regions that suit your class, and where the plan leaves you (level and XP, an estimate). Start it as a guide and the arrow leads stop by stop. Opens from the Route planner button beside the current quest window. |
| Routes | Tick quests and build a route, or start one from My adventure. Up to ten routes: a new one never drops the running one, it waits under **My routes**. Pointing the arrow elsewhere keeps the route ("Back to route"). Draw your own routes and detours on the world map (Shift+click). |
| On the maps | The way to your quest on the world map and the minimap: line on both maps, on one of them, icons only, or nothing; five line styles (glowing, thin, dashed, dotted, arrows), the theme's colours or your own, any thickness, with a live preview. Objective areas of your quests, a zone's quest pins, the way back to your corpse. Only the way to the next point is drawn, along the walking path (QuestLineage Nav), else the roads from Mapzeroth; a stretch with no known path is dashed and faint. The arrow follows the same way. |
| Getting there | When a quest is in another zone or on another continent, the quickest way as a timeline: ride, flight paths you know, zeppelins, boats, the Deeprun Tram and your hearthstone. Click a step and the arrow points there. |
| Arrow | Turns toward the quest giver, the nearest creature or object you still need, or where to hand the quest in, with the distance; follows roads; on a long trip it leads you to the flight master or dock first. Colour, size and glow are settings. |
| Current quest window | The quest you are doing with live counters and bars, what you can do nearby and what comes next, every other quest in your log as cards with filters (Route, Zone, Class, Chain). A gear tab opens the settings, a lock pins the window. Can replace the game's quest tracker. |
| Quest card | QuestLineage's own window when an NPC offers or takes a quest: chain, warnings (too high for your route's level limit, closes another quest), objectives, rewards that beat your gear, voice-over (with WoWTR). |
| Quest items and targets | A small panel for the current quest: buttons for the items it has you use, and the creatures it still needs with what they drop (pictures, a 3D face in the tooltip); click to target. Both can be bound to keys. Item tooltips name the quests that need an item; bag slots holding quest items get a mark. |
| Gear | `/ql gear`: every slot against your level, quest rewards that beat what you wear (only what your class uses), and at the auction house a **For you** panel that scans for upgrades with their price against your budget (it never buys). |
| Level up | After a level up, a card names the skills your class trainer now has, with the cost; `/ql trainer` lists them all. |
| Zone progress | How much of a zone you have done: a ring with the share, the remaining and the done quests, the XP still to take, the zone's map with your quests. Opens on a first visit (and after progress), or from the Zone progress button beside the current quest window. |
| Gathering | With Mining or Herbalism, the spots around you where ore veins and herbs can appear, on both maps, coloured by what they do for your skill. |
| Nameplates | A quest badge and counter beside every creature an unfinished objective needs (droppers included). |
| "Where?" bar | Repair, inn, flight master, trainers, food, mail and more: one click points the arrow at the nearest and marks it on the world map. |
| Hints | A card when quests for your level are near and not taken yet, when another quest of yours is right here, and the next quest when you hand one in. |
| Settings | QuestLineage's own settings window (`/ql options`, the minimap button's right-click, the gear tab), page by page with a search. |

## Commands

```
/ql                 open or close the window   (also /lineage, /questlineage)
/ql <id|name>       show the chain of a quest
/ql find <name>     where a creature stands, on the map
/ql arrow [id]      arrow status, or point it at a quest
/ql road            why the arrow follows a road, or not
/ql travel [id]     how to get to a quest in another zone
/ql routes          your routes: the running one and those waiting   (/ql rotalar)
/ql gear            your gear against your level                      (/ql ekipman)
/ql ah [scan|test]  gear upgrades at the auction house (open it first)
/ql trainer         the skills your class trainer has for you
/ql maden | ot      ore veins / herbs the database knows
/ql zone            how much of your zone you have done               (/ql bolge)
/ql tour            the first-run tour again                          (/ql tur)
/ql lang en|tr      interface language (tr needs WoWTR)
/ql here            where you stand (map and coordinates)
/ql options         settings                                          (/ql ayarlar)
/ql status          database and language status
/ql errors          errors caught so far
```

## Install

Put the `QuestLineage` folder in `World of Warcraft\_forever_\Interface\AddOns\` next to QuestieDB
and restart the game.

## Türkçe

QuestLineage bir görevin tüm zincirini (ön koşullar, yönlendirme görevleri, takip görevleri ve
alınca kalıcı olarak kapanan görevler) ağaç olarak gösterir. Yön oku, Maceram planı ve rotalar
(en fazla 10, bekleyen rotalarla), başka bölgedeki görevler için yol tarifi (uçuş, zeplin, gemi,
tram, hearthstone), güncel görev penceresi, ekipman ve müzayede önerileri, sınıf eğitmeni kartı,
toplama noktaları ve "Nerede?" çubuğu içerir. İlk açılışta kısa bir tur her şeyi tanıtır
(`/ql tur` ile yeniden başlar). Arayüz İngilizcedir; **WoWTR** kuruluysa ayarlardan
(`/ql ayarlar` veya `/ql lang tr`) Türkçe seçilebilir.

## Development

No build step. Tests run in plain Lua 5.1 without the game: `python tests/run.py` (needs
`pip install lupa`). `python tools/package.py` builds the release zip in `dist/`.

## License

MIT (see `LICENSE`). The Inter font in `Media/Fonts` is by The Inter Project Authors under the SIL
Open Font License 1.1 (`Media/Fonts/Inter-OFL.txt`). Quest data comes from the QuestieDB addon at
run time and is not bundled. The walking-map folders beside it (`QuestLineage_Nav*`) are GPL-3.0-or-later
(see `QuestLineage_Nav/NOTICE.md`).
