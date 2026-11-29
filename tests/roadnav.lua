local QL = {}
assert(loadfile('RoadNavigation.lua'))('QuestLineage', QL)
local roads = { [0] = { { 0, 0, 100, 0, 100, 100 }, { 100, 100, 200, 100 } }, [1] = {} }
local path, reason = QL.FindRoadRoute(roads, 0, 0, 0, 200, 100)
assert(path and #path >= 4, reason or 'connected route missing')
assert(path[2].x == 100 and path[2].y == 0, 'route must follow road bend')
local absent, why = QL.FindRoadRoute(roads, 1, 0, 0, 200, 100)
assert(not absent and why == 'no roads', 'missing road data must fail safely')
local disconnected = { [0] = { { 0, 0, 100, 0 }, { 1000, 0, 1100, 0 } } }
local p, err = QL.FindRoadRoute(disconnected, 0, 0, 0, 1100, 0)
assert(not p and err == 'disconnected', 'disconnected roads must not invent connections')
local longRoad = { [0] = { { 0, 0, 1000, 0 } } }
local along = QL.FindRoadRoute(longRoad, 0, 500, 20, 900, 20)
assert(along and along[2].x == 500 and along[2].y == 0, 'snap to the road segment, not its distant endpoints')
local fromFar = QL.FindRoadRoute(longRoad, 0, 500, 400, 900, 20)
assert(fromFar and fromFar[2].x == 500 and fromFar[2].y == 0, 'connect to roads within 600 yards')
local tooFar, farWhy = QL.FindRoadRoute(longRoad, 0, 500, 601, 900, 20)
assert(not tooFar and farWhy == 'too far from road', 'do not create longer unverified connections')
local outside = { [0] = { { 0, 0, 100, 0 } } }
local streets = { { 100, 5, 100, 100 } }
local merged = QL.MergeCityRoads(outside, 0, streets, function(x, y) return x, y end)
local cityPath = QL.FindRoadRoute(merged, 0, 0, 0, 100, 100)
assert(cityPath and #cityPath >= 3, 'join a city street to the nearby outdoor road')
local gateStreets = { { 100, 26, 100, 100 } }
local gateRoads, gateJoined = QL.MergeCityRoads(outside, 0, gateStreets, function(x, y) return x, y end)
assert(gateJoined and QL.FindRoadRoute(gateRoads, 0, 0, 0, 100, 100), 'join the observed 26-yard city gap')
local farStreets = { { 100, 50, 100, 100 } }
local unjoined, joined, joinDistance = QL.MergeCityRoads(outside, 0, farStreets, function(x, y) return x, y end)
assert(not joined and math.abs(joinDistance - 50) < 1e-6, 'diagnose gap without joining unrelated roads')
assert(not QL.FindRoadRoute(unjoined, 0, 0, 0, 100, 100), 'distant city streets must not create an invented shortcut')
assert(loadfile('MapzerothRoads.lua'))('QuestLineage', QL)
assert(QL.RoadData and QL.RoadData[0] and QL.RoadData[1], 'Forever road data must load')
assert(loadfile('MapzerothCityPaths.lua'))('QuestLineage', QL)
assert(QL.CityPaths and QL.CityPaths[1453], 'Stormwind street data must load')
local line = QL.RoadData[0][1]
local actual, failure = QL.FindRoadRoute(QL.RoadData, 0, line[1], line[2], line[3], line[4])
assert(actual and #actual >= 2, failure or 'real road segment must be routable')
-- The navigation adapter advances through the bends and falls back without world data.
QL.RoadData = roads
local px, py, now = 0, 0, 0
CreateVector2D = function(x, y) return { x = x, y = y } end
C_Map = {
	GetWorldPosFromMapPos = function(map, p) return 0, { x = p.x, y = p.y } end,
	GetMapPosFromWorldPos = function(instance, p, map) return map, { x = p.x, y = p.y } end,
}
GetTime = function() return now end
QL.PlayerPosition = function() return 10, px, py end
QL.Locate = function(t)
	local p = t.points[1]
	local dx, dy = p.x - px, p.y - py
	return { dx = dx, dy = dy, dist = math.sqrt(dx * dx + dy * dy), point = p }
end
-- Close destinations should not force a large loop around the road network.
local uRoad = { [0] = { { 0, 0, 200, 0, 200, 80, 0, 80 } } }
QL.RoadData = uRoad
local closeGoal = { map = 10, x = 0, y = 80 }
local shortMap, shortWhy = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, closeGoal, 10)
assert(not shortMap and shortWhy == 'shorter direct path', 'map should prefer a much shorter nearby direct walk')
assert(not QL.RoadNext(closeGoal), 'arrow should make the same shortcut decision')
QL.RoadNext(nil)
now, px, py = 20, 200, 0
assert(QL.RoadNext(closeGoal), 'a distant destination still follows the road')
px, py = 30, 30
assert(not QL.RoadNext(closeGoal), 'taking a nearby direct shortcut updates the arrow')
local updatedMap, updatedWhy = QL.MapRoadPath({ map = 10, x = px, y = py }, closeGoal, 10)
assert(not updatedMap and updatedWhy == 'shorter direct path', 'map agrees after the player takes the shortcut')
-- a road that runs far away and loops back: the stop 300 yd away is walked straight, not by 1500 yd of road
local loopRoad = { [0] = { { 0, 0, 0, 600, 300, 600, 300, 0 } } }
QL.RoadData = loopRoad
QL.RoadNext(nil)
now, px, py = 40, 0, 0
local loopMap, loopWhy = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, { map = 10, x = 300, y = 0 }, 10)
assert(not loopMap and loopWhy == 'shorter direct path', 'a long loop of road is not drawn: ' .. tostring(loopWhy))
assert(not QL.RoadNext({ map = 10, x = 300, y = 0 }), 'and the arrow goes straight too')
-- the Durotar case: the stop 286 yd east, the road north and round (~790 yd): walk straight
local northRoad = { [0] = { { 0, 0, 0, 250, 286, 250, 286, 0 } } }
QL.RoadData = northRoad
QL.RoadNext(nil)
now = 50
local nMap, nWhy = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, { map = 10, x = 286, y = 0 }, 10)
assert(not nMap and nWhy == 'shorter direct path', 'a road 2.7x the straight line is not followed: ' .. tostring(nWhy))
assert(not QL.RoadNext({ map = 10, x = 286, y = 0 }), 'the arrow points straight at the stop')
-- a road only somewhat longer than the straight line is still followed
local bendRoad = { [0] = { { 0, 0, 150, 150, 300, 0 } } }
QL.RoadData = bendRoad
QL.RoadNext(nil)
now = 60
assert(QL.MapRoadPath({ map = 10, x = 0, y = 0 }, { map = 10, x = 300, y = 0 }, 10), 'a modest bend in the road is kept')
now, px, py = 0, 0, 0
QL.RoadData = roads
QL.RoadNext(nil)
local dest = { map = 10, x = 200, y = 100 }
local drawn = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, dest, 10)
assert(drawn and #drawn >= 4 and drawn[2].x == 100 and drawn[2].y == 0, 'map route follows road bends')
local moved = QL.MapRoadPath({ map = 10, x = 40, y = 0 }, dest, 10)
assert(moved and moved[1].x == 40, 'cached road begins at the current position')
for _, point in ipairs(moved) do assert(point.x ~= 0 or point.y ~= 0, 'cached road must not lead back to the previous position') end
QL.RoadData = { [0] = { { 0, 0, 10, 0, 10, 10, 30, 10 } } }
local bendTarget = { map = 10, x = 30, y = 10 }
assert(QL.MapRoadPath({ map = 10, x = 0, y = 0 }, bendTarget, 10), 'initial bent route')
local pastBend = QL.MapRoadPath({ map = 10, x = 10, y = 5 }, bendTarget, 10)
assert(pastBend and pastBend[1].x == 10 and pastBend[1].y == 5, 'route starts after the bend')
for _, point in ipairs(pastBend) do assert(not (point.x == 0 and point.y == 0) and not (point.x == 10 and point.y == 0), 'passed corner is removed') end
QL.RoadData = roads
local step = QL.RoadNext(dest)
assert(step and step.point.x == 100 and step.point.y == 0, 'first road bend')
px = 100
step = QL.RoadNext(dest)
assert(step and step.point.x == 100 and step.point.y == 100, 'advance after reaching bend')
QL.RoadNext(nil)
now, px, py = 11, 0, 0
assert(QL.RoadNext(dest), 'start a fresh road route')
px, py = 100, 30
step = QL.RoadNext(dest)
assert(step and step.point.x == 100 and step.point.y == 100, 'advance after passing a corner outside the arrival radius')
QL.RoadNext(nil)
now, px, py = 22, 0, 0
assert(QL.RoadNext(dest), 'start route before a bend')
px, py = 65, 0
step = QL.RoadNext(dest)
assert(step and step.point.x == 100 and step.point.y == 0, 'do not skip a bend before reaching it')
C_Map.GetWorldPosFromMapPos = function(map, p) return map == 11 and 1 or 0, { x = p.x, y = p.y } end
local missing, issue = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, { map = 11, x = 1, y = 1 }, 10)
assert(not missing and issue == 'different continents', 'road failure explains continent mismatch')
C_Map.GetWorldPosFromMapPos = function(map, p) return 0, { x = p.x, y = p.y } end
QL.RoadData, QL.CityPaths = outside, { [1453] = streets }
local cityRoute, cityError = QL.MapRoadPath({ map = 10, x = 0, y = 0 }, { map = 1453, x = 100, y = 100 }, 10)
assert(cityRoute and #cityRoute >= 3, cityError or 'map routing must include Stormwind streets')
-- Road pieces that do not share a point are linked over open ground within 400 yd (dead end to the
-- nearest vertex of the other piece); farther apart they stay apart.
local pieces = { [0] = { { 0, 0, 500, 0 }, { 700, 0, 1200, 0 } } }
local linked, linkWhy = QL.FindRoadRoute(pieces, 0, 0, 10, 1200, 10)
assert(linked, linkWhy or 'pieces 200 yd apart must be linked')
local sawGap = false
for i = 2, #linked do if linked[i - 1].x == 500 and linked[i].x == 700 then sawGap = true end end
assert(sawGap, 'the route crosses the gap from dead end to dead end')
local apart = { [0] = { { 0, 0, 500, 0 }, { 1000, 0, 1500, 0 } } }
local none, noneWhy = QL.FindRoadRoute(apart, 0, 0, 10, 1500, 10)
assert(not none and noneWhy == 'disconnected', '500 yd apart: no link is invented')
-- a small piece of road near the goal that does not join the network: the goal snaps onto the
-- start's network instead (within 600 yd) and the route still follows the road most of the way
local island = { [0] = { { 0, 0, 1000, 0 }, { 1400, 250, 1500, 250 } } } -- 471 yd apart: not linked
local viaMain, viaWhy = QL.FindRoadRoute(island, 0, 0, 10, 1420, 240) -- 10 yd from the piece, 484 from the main road
assert(viaMain, viaWhy or 'goal near an isolated piece snaps onto the main road')
assert(viaMain[3].x == 1000 and viaMain[3].y == 0, 'along the main road to its end')
assert(viaMain[#viaMain].x == 1420, 'then across to the goal')
-- the real data: linking joins most of the Eastern Kingdoms' pieces into one network
assert(loadfile('MapzerothRoads.lua'))('QuestLineage', QL)
local g = { segments = {} }
local ids = {}
for _, l in ipairs(QL.RoadData[0]) do
	local prev
	for i = 1, #l - 1, 2 do
		local k = l[i] .. ':' .. l[i + 1]
		if not ids[k] then g[#g + 1] = { x = l[i], y = l[i + 1], edges = {} }; ids[k] = #g end
		local id = ids[k]
		if prev and prev ~= id then
			local d = math.sqrt((g[prev].x - g[id].x) ^ 2 + (g[prev].y - g[id].y) ^ 2)
			table.insert(g[prev].edges, { id, d }); table.insert(g[id].edges, { prev, d })
		end
		prev = id
	end
end
local made = QL.LinkRoadPieces(g)
assert(g.pieces > 1 and made > 0, 'the data comes in pieces and gets links')
-- a map whose world axes are turned (the client: world x north, y west) projects linearly, also past
-- its edges where the client's own call gives nothing
C_Map = {
	GetWorldPosFromMapPos = function(map, p) return 0, { x = 1000 - p.y * 500, y = 2000 - p.x * 400 } end,
	GetMapPosFromWorldPos = function() return nil end,
}
local mx, my = QL.RoadToMap(0, 1000 - 0.25 * 500, 2000 - 0.75 * 400, 20)
assert(math.abs(mx - 0.75) < 1e-9 and math.abs(my - 0.25) < 1e-9, 'turned axes project back')
local ox, oy = QL.RoadToMap(0, 1000 - 1.2 * 500, 2000 + 0.1 * 400, 20)
assert(math.abs(ox + 0.1) < 1e-9 and math.abs(oy - 1.2) < 1e-9, 'a point past the map edge still projects')
assert(QL.RoadToMap(1, 0, 0, 20) == nil, 'another continent: no projection')
-- Inside a capital (Ironforge, 1455) the route keeps to its streets, also when the goal is kept on the
-- zone around it; the terrain's roads (a straight diagonal here) are not used. Undercity's map is
-- underground: a spot on Tirisfal above it is not inside it.
C_Map = {
	GetWorldPosFromMapPos = function(map, p)
		if map == 1426 then return 0, { x = p.x * 4000, y = p.y * 4000 } end -- the zone around: 4x larger
		return 0, { x = p.x * 1000, y = p.y * 1000 }
	end,
	GetMapPosFromWorldPos = function() return nil end,
}
QL.CityPaths = { [1455] = { { 0.1, 0.1, 0.5, 0.1, 0.5, 0.5 } }, [1458] = { { 0.1, 0.1, 0.5, 0.1 } } }
QL.RoadData = { [0] = { { 100, 100, 500, 500 } } }
local function hasCorner(path)
	for _, p in ipairs(path or {}) do if math.abs(p.x - 0.5) < 1e-6 and math.abs(p.y - 0.1) < 1e-6 then return true end end
	return false
end
local inCity, cityWhy = QL.MapRoadPath({ map = 1455, x = 0.1, y = 0.1 }, { map = 1455, x = 0.5, y = 0.5 }, 1455)
assert(inCity and hasCorner(inCity), cityWhy or 'Ironforge: the route turns at the street corner')
local zoneGoal = QL.MapRoadPath({ map = 1455, x = 0.1, y = 0.12 }, { map = 1426, x = 0.125, y = 0.125 }, 1455)
assert(zoneGoal and hasCorner(zoneGoal), 'a goal kept on the zone map inside the city also uses the streets')
-- a goal 60 yd away round a U-shaped street (260 yd by the street): outside a city that would be a
-- straight walk, inside one a wall stands between, so the street is kept
QL.CityPaths[1454] = { { 0.1, 0.1, 0.2, 0.1, 0.2, 0.16, 0.1, 0.16 } }
local around = QL.MapRoadPath({ map = 1454, x = 0.1, y = 0.1 }, { map = 1454, x = 0.1, y = 0.16 }, 1454)
assert(around and #around >= 4, 'a close goal in a city follows the street, not a cut through the wall')
assert(QL.SharedCity(0, 1458, 1420, 100, 100, 300, 300) == nil, 'Undercity: a surface spot above it is not inside')
assert(QL.SharedCity(0, 1455, 1426, 100, 100, 5000, 5000) == nil, 'a spot outside the city rectangle is outside')
C_Map = nil
assert(QL.RoadNext({ map = 11, x = 0, y = 0 }) == nil, 'missing map APIs fall back')


-- one steady road/straight decision per destination (the arrow and the map lines share it)
QL.ResetRoadDecisions()
local goal300 = { x = 300, y = 0 } -- 300 yd away: the threshold for the road is 300 x 1.8 + 60 = 600 yd
assert(QL.RoadDecideDirect(0, 0, goal300, 590) == false, 'a road just within the threshold is followed')
assert(QL.RoadDecideDirect(0, 0, goal300, 650) == false, 'a little over it: still the road (no flipping)')
assert(QL.RoadDecideDirect(0, 0, goal300, 700) == true, 'clearly over it: straight')
assert(QL.RoadDecideDirect(0, 0, goal300, 560) == true, 'a little under it again: still straight')
assert(QL.RoadDecideDirect(0, 0, goal300, 500) == false, 'clearly under it: back to the road')
QL.ResetRoadDecisions()
print('roadnav: ok')

