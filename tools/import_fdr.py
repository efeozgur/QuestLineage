"""Copies the game-table data of ForeverDungeonRoutes (MIT, Checkov23) into QuestLineage.

Usage (from the repo root): python tools/import_fdr.py <path to ForeverDungeonRoutes/Data>

Only data its author generated from Blizzard's game tables is taken: the dungeon floors (UiMap,
UiMapAssignment, UiMapArtTile), the boss encounters (DungeonEncounter), the flight masters
(TaxiNodes) and the dungeon list. Not taken: its routes (DefaultRoutes.lua, traced from a third-party
site's walkthrough maps), the picture floors and maps of the new dungeons (Santiago Reyes, not MIT),
its copies of the game's map tiles. The tables are copied unchanged; only the first line that binds
the addon's namespace is replaced so they land in QL.FDR. Notice: LICENSE-ForeverDungeonRoutes.txt.
"""
import io
import os
import sys

FILES = {
    "Floors.lua": "FDRFloors.lua",
    "Encounters.lua": "FDREncounters.lua",
    "TaxiNodes.lua": "FDRTaxiNodes.lua",
    "Dungeons.lua": "FDRDungeons.lua",
}

HEAD = (
    "-- From ForeverDungeonRoutes by Checkov23 (MIT, LICENSE-ForeverDungeonRoutes.txt),\n"
    "-- https://github.com/Checkov23/ForeverDungeonRoutes, Data/{src}. Copied by tools/import_fdr.py;\n"
    "-- do not edit by hand. Its tables land in QL.FDR.\n"
)
BIND = "local _, QL = ...\nQL.FDR = QL.FDR or {}\nlocal DR = QL.FDR\n"


# Its locator (Locator.lua, one level up from Data/): the player's place inside dungeons from the game's
# distances to flight masters. Copied unchanged too; a shim at the top answers the few things it asks of
# its addon (DR.Safe, the data tables, the settings, the instance, the window it serves) from QuestLineage.
LOCATOR_HEAD = (
    "-- From ForeverDungeonRoutes by Checkov23 (MIT, LICENSE-ForeverDungeonRoutes.txt),\n"
    "-- https://github.com/Checkov23/ForeverDungeonRoutes, Locator.lua (its technique after Dungeon Maps\n"
    "-- Navigation by Stiven_RS, written anew there). Copied by tools/import_fdr.py with QuestLineage's\n"
    "-- small changes marked \"QuestLineage\" (PATCHES there: it may also measure while walking); do not edit by hand.\n"
    "-- The shim below answers what it asks of its addon from QuestLineage; the locator lands in QL.Locator.\n"
    "local _, QL = ...\n"
    "local DR = {}\n"
    "local function safeValue(v)\n"
    "\tif issecretvalue and issecretvalue(v) then return nil end\n"
    "\treturn v\n"
    "end\n"
    "DR.Safe = safeValue\n"
    "local function currentInstance()\n"
    "\tif not (IsInInstance and GetInstanceInfo) then return nil end\n"
    "\tif safeValue(IsInInstance()) ~= true then return nil end\n"
    "\treturn safeValue((select(8, GetInstanceInfo())))\n"
    "end\n"
    "local hidden = { IsShown = function() return false end }\n"
    "setmetatable(DR, { __index = function(_, k)\n"
    "\tif k == \"TaxiNodes\" or k == \"Floors\" then return QL.FDR and QL.FDR[k] end\n"
    "\tif k == \"db\" then return { locate = QL.DB().dungeonLocate ~= false, showPlayer = true } end\n"
    "\t-- QuestLineage's own: also measure while walking (setting dungeonLocateMoving; see PATCHES)\n"
    "\tif k == \"measureMoving\" then return QL.DB().dungeonLocateMoving ~= false end\n"
    "\tif k == \"currentInstanceID\" then return currentInstance() end\n"
    "\tif k == \"currentKey\" then return currentInstance() and true or nil end\n"
    "\t-- it measures only while QuestLineage shows a dungeon map (QL.DungeonLocatorWanted, DungeonRoute.lua)\n"
    "\tif k == \"Window\" then return (QL.DungeonLocatorWanted and QL.DungeonLocatorWanted()) and { IsShown = function() return true end } or hidden end\n"
    "end })\n"
    "function DR:GetDungeonsForInstance(id)\n"
    "\tlocal out = {}\n"
    "\tfor _, d in ipairs(QL.FDR and QL.FDR.Dungeons or {}) do if d.instanceID == id then out[#out + 1] = d end end\n"
    "\treturn out\n"
    "end\n"
)


# QuestLineage's changes to the locator, applied on copying (each must match once): it may also measure
# while the player walks (DR.measureMoving, setting dungeonLocateMoving), at most every MOVE_PAUSE
# seconds. Where the game answers within the call a round runs within one frame, so the place is
# consistent while walking; a round whose distances do not fit one place is still dropped. Off, it is
# the original: only standing still.
PATCHES = [
    ("local function due()\n",
     "local MOVE_PAUSE = 1 -- QuestLineage: seconds between rounds while walking\n"
     "local function due()\n"
     "\t-- QuestLineage: also while walking (setting dungeonLocateMoving)\n"
     "\tif moving and DR.measureMoving and not tooltipShown() and not worldMapShown() then return true end\n"),
    ("\t\telseif moving then\n\t\t\tabort(\"moved\")\n",
     "\t\telseif moving and not DR.measureMoving then\n\t\t\tabort(\"moved\")\n"),
    ("\t\tstale = moving or inCombat()\n",
     "\t\tstale = (moving and not DR.measureMoving) or inCombat()\n"),
    ("\twaitUntil = now() + ((good or why) and PAUSE or RETRY)\n",
     "\twaitUntil = now() + ((good or why) and ((moving and DR.measureMoving) and MOVE_PAUSE or PAUSE) or RETRY)\n"),
]


def import_locator(src_dir, root):
    path = os.path.join(os.path.dirname(os.path.normpath(src_dir)), "Locator.lua")
    if not os.path.isfile(path):
        path = os.path.join(src_dir, "Locator.lua")
    text = io.open(path, encoding="utf-8").read().replace("\r\n", "\n")
    if "local _, DR = ...\n" not in text or "local frame = CreateFrame(\"Frame\")\n" not in text:
        sys.exit("Locator.lua: expected lines not found")
    text = text.replace("local _, DR = ...\n", "", 1)
    for old, new in PATCHES:
        if text.count(old) != 1:
            sys.exit("Locator.lua: patch does not match once: %r" % old[:60])
        text = text.replace(old, new, 1)
    # without a client (the tests) there is no frame to run on: the solver is still there
    text = text.replace("local frame = CreateFrame(\"Frame\")\n",
                        "QL.Locator = Locator\nif not CreateFrame then return end\nlocal frame = CreateFrame(\"Frame\")\n", 1)
    io.open(os.path.join(root, "DungeonLocator.lua"), "w", encoding="utf-8", newline="\n").write(LOCATOR_HEAD + text)
    print("wrote DungeonLocator.lua")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    src_dir = sys.argv[1]
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    import_locator(src_dir, root)
    for src, dst in FILES.items():
        text = io.open(os.path.join(src_dir, src), encoding="utf-8").read().replace("\r\n", "\n")
        if "local _, DR = ...\n" not in text:
            sys.exit("%s: namespace line not found" % src)
        text = text.replace("local _, DR = ...\n", BIND, 1)
        io.open(os.path.join(root, dst), "w", encoding="utf-8", newline="\n").write(HEAD.format(src=src) + text)
        print("wrote", dst)


if __name__ == "__main__":
    main()
