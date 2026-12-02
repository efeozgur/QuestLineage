-- The way mark: set, move, take away, arrive, the points MapRoute draws.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq

local pos = { map = 1411, x = 0.5, y = 0.5 }
QL.PlayerPosition = function() return pos.map, pos.x, pos.y end
QL.ProjectToMap = function(from, x, y, to) if from == to then return x, y end end
-- world yards: 1000 per map width, one instance
QL.WorldPoint = function(map, x, y) return 0, x * 1000, y * 1000 end
assert(loadfile("Waypoint.lua"))("QuestLineage", QL)

local changes = 0
QL.On("WAYPOINT_CHANGED", function() changes = changes + 1 end)

Eq(QL.Waypoint(), nil, "no mark at first")
Eq(QL.WaypointPoints(1411, 100, 100), nil, "nothing to draw without a mark")
Eq(QL.WaypointSet("x", 0.1, 0.1), false, "a bad map is refused")

Check(QL.WaypointClick(1411, 0.8, 0.5), "a click puts the mark")
Eq(QL.Waypoint().x, 0.8, "at the click")
Check(QL.WaypointClick(1411, 0.3, 0.3), "a click elsewhere moves it")
Eq(QL.Waypoint().x, 0.3, "moved")
Eq(QL.WaypointClick(1411, 0.305, 0.3), false, "a click on the mark takes it away")
Eq(QL.Waypoint(), nil, "gone")
Eq(changes, 3, "every change was announced")

-- the picture: you -> the mark, y down
QL.WaypointSet(1411, 0.8, 0.5)
local pts = QL.WaypointPoints(1411, 200, 100)
Eq(pts.pin[1], 160, "the mark's x in pixels")
Eq(pts.pin[2], -50, "the mark's y, negative (down)")
Eq(pts.player[1], 100, "you are drawn too")
Eq(QL.WaypointPoints(1500, 200, 100), nil, "not on a map it cannot be projected to")

-- the road, when the road finder has one
QL.MapRoadPath = function() return { { x = 0.6, y = 0.5 }, { x = 0.7, y = 0.5 } } end
Eq(#QL.WaypointPoints(1411, 200, 100).road, 2, "the road's corners come along")
QL.MapRoadPath = nil

-- the minimap: offsets from its centre (here 1 yd = 1 px of a 100 px half, up is north)
C_Map = { GetMapWorldSize = function() return 1000, 1000 end }
QL.MinimapYards = function() return 100 end
QL.MinimapOffset = function(dx, dy, _, _, radius) return dx / radius, -dy / radius end
local mm = QL.MinimapWaypointPoints(100)
Eq(#mm, 1, "no road: only the mark")
Check(mm[1].pin, "and it is marked as the pin")
Check(math.abs(mm[1].x - 300) < 0.001, "300 yd east of you")
QL.MapRoadPath = function() return { { x = 0.5, y = 0.5 }, { x = 0.6, y = 0.5 }, { x = 0.8, y = 0.5 } } end
mm = QL.MinimapWaypointPoints(100)
Eq(#mm, 2, "the road's inner corner, then the mark")
Check(math.abs(mm[1].x - 100) < 0.001, "the corner 100 yd east")
QL.MapRoadPath = nil
C_Map = nil

-- the arrow follows the mark, and lets go with it (only if it is still on it)
local arrow
QL.SetArrowPoint = function(map, x, y, opts) arrow = { map = map, x = x, y = y, waypoint = opts.waypoint } end
QL.ArrowTarget = function() return arrow end
QL.ClearArrow = function() arrow = nil end
QL.WaypointSet(1411, 0.9, 0.5)
Eq(arrow.x, 0.9, "the arrow turned to the mark")
Check(arrow.waypoint, "and says whose it is")
QL.WaypointClear()
Eq(arrow, nil, "the mark goes, the arrow with it")
QL.WaypointSet(1411, 0.9, 0.5)
arrow = { map = 1, x = 0.1, y = 0.1 } -- pointed elsewhere by hand
QL.WaypointClear()
Check(arrow, "an arrow pointed elsewhere is left alone")
arrow = nil
QL.WaypointSet(1411, 0.8, 0.5)

-- arriving takes it away; a long way off does not
Eq(math.floor(QL.WaypointDistance()), 300, "distance in yards")
QL.WaypointCheck()
Check(QL.Waypoint(), "far away: stays")
pos.x = 0.79
QL.WaypointCheck()
Eq(QL.Waypoint(), nil, "within 25 yd: gone")

-- the click: needs a modifier, the left button, the map under the cursor
WorldMapFrame = {
	IsShown = function() return true end,
	GetMapID = function() return 1411 end,
	ScrollContainer = { GetNormalizedCursorPosition = function() return 0.4, 0.4 end },
}
local ctrl, alt, now = false, false, 10
IsControlKeyDown = function() return ctrl end
IsAltKeyDown = function() return alt end
GetTime = function() return now end
QL.WaypointMouseUp("LeftButton")
Eq(QL.Waypoint(), nil, "no modifier: nothing")
ctrl = true
QL.WaypointMouseUp("RightButton")
Eq(QL.Waypoint(), nil, "the right button: nothing")
QL.WaypointMouseUp("LeftButton")
Eq(QL.Waypoint().x, 0.4, "Ctrl + left click puts it")
QL.WaypointMouseUp("LeftButton")
Check(QL.Waypoint(), "the same click seen twice (event and script) counts once")
now = 11; ctrl = false; alt = true
QL.WaypointMouseUp("LeftButton")
Eq(QL.Waypoint(), nil, "Alt + click on the mark takes it away")

-- the quest card's "Show on map": the world map on the spot's map, the mark on the spot
local mapSet
WorldMapFrame.SetMapID = function(_, id) mapSet = id end
Check(QL.ShowSpotOnWorldMap({ map = 1411, x = 0.2, y = 0.3 }), "a spot can be shown")
Eq(mapSet, 1411, "the map turned to its map")
Eq(QL.Waypoint().y, 0.3, "the mark is on the spot")
Eq(QL.ShowSpotOnWorldMap({ x = 1 }), false, "a spot without a map is refused")

print("waypoint ok")
