-- Waypoint.lua: a way mark on the world map. Ctrl+click or Alt+click on the map puts a line from you
-- to that spot (a second click on the mark takes it away, a click elsewhere moves it). A stop on the
-- way: the arrow and the route line (MapRoute.lua's leg, along the walking path) go there; a running
-- route waits (off) and is taken up again when you reach the mark, take it away, or press Back to route. The click is read
-- from the cursor's place on the map, never from the frame under it, so it works over any quest icon
-- (Questie's included) without touching them. MapRoute.lua draws it (QL.WaypointPoints).
-- QL.WaypointSet(map, x, y), QL.WaypointClear(), QL.Waypoint() -> {map, x, y} | nil,
-- QL.WaypointClick(map, x, y), QL.WaypointCheck(), QL.WaypointPoints(mapID, w, h)
local ADDON, QL = ...

local REACHED = 25     -- yards: you are there, the mark goes
local SAME_SPOT = 0.02 -- of the map's width: a click this near the mark takes it away

local wp

function QL.Waypoint() return wp end

function QL.WaypointSet(map, x, y)
	if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return false end
	wp = { map = map, x = x, y = y }
	-- the arrow turns to it too (a route running is kept: a hand-picked arrow never ends it)
	if QL.SetArrowPoint then pcall(QL.SetArrowPoint, map, x, y, { title = QL.L("Way mark"), waypoint = true }) end
	QL.Fire("WAYPOINT_CHANGED")
	return true
end

-- The mark goes (reached, or taken away). The arrow lets go only if it is still on the mark (not
-- pointed elsewhere since); a route that waited for it (the mark was a stop on the way) is taken up
-- again: the arrow and the line go back to the route's next stop.
function QL.WaypointClear(reached)
	if not wp then return end
	wp = nil
	local t = QL.ArrowTarget and QL.ArrowTarget()
	if t and t.waypoint then
		if QL.RouteOff and QL.RouteOff() and QL.ResumeRoute then
			pcall(QL.ResumeRoute)
			if QL.Print then QL.Print(reached and QL.L("Way mark reached. Back to the route.") or QL.L("Way mark removed. Back to the route."), "success") end
		elseif QL.ClearArrow then
			pcall(QL.ClearArrow)
			if reached and QL.Print then QL.Print(QL.L("Way mark reached."), "success") end
		end
	end
	QL.Fire("WAYPOINT_CHANGED")
end

-- Back to the route (QL.ResumeRoute, the steps window's button): the stop on the way is over, the mark goes
-- without touching the arrow (the route has just turned it to its next stop)
function QL.WaypointDrop()
	if not wp then return end
	wp = nil
	QL.Fire("WAYPOINT_CHANGED")
end

-- However the route is taken up again (Back to route, the arrow pointed at its next stop by hand, the
-- quest you left it for handed in, Recalculate): the mark that took you off it goes with its line. A
-- mark put without a route, or while the route already waited for something else, is left alone.
local wasOff = false
QL.On("ROUTE_CHANGED", function()
	local off = QL.RouteActive and QL.RouteActive() and QL.RouteOff and QL.RouteOff() or false
	if wasOff and not off and wp and QL.RouteActive and QL.RouteActive() then
		local t = QL.ArrowTarget and QL.ArrowTarget()
		if not (t and t.waypoint) then QL.WaypointDrop() end
	end
	wasOff = off
end)

-- a click on the map at (map, x, y): the mark there goes, else it is put there (moved if it was elsewhere)
function QL.WaypointClick(map, x, y)
	if wp and wp.map == map and math.abs(wp.x - x) <= SAME_SPOT and math.abs(wp.y - y) <= SAME_SPOT then
		QL.WaypointClear()
		return false
	end
	return QL.WaypointSet(map, x, y)
end

-- straight-line yards from you to the mark (nil when not measurable: another continent, no client)
function QL.WaypointDistance()
	if not wp or not (QL.PlayerPosition and QL.WorldPoint) then return nil end
	local map, x, y = QL.PlayerPosition()
	if not (map and x) then return nil end
	local i1, ax, ay = QL.WorldPoint(map, x, y)
	local i2, bx, by = QL.WorldPoint(wp.map, wp.x, wp.y)
	if i1 == nil or i1 ~= i2 then return nil end
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- arrived: the mark goes
function QL.WaypointCheck()
	local d = QL.WaypointDistance()
	if d and d <= REACHED then QL.WaypointClear(true) end
end

-- What MapRoute.lua draws on the map mapID of w x h pixels (y down, so negative): your spot, the mark,
-- and the road between them when there is one. nil without a mark or when it is not on this map.
function QL.WaypointPoints(mapID, w, h)
	if not wp then return nil end
	local px, py = QL.ProjectToMap(wp.map, wp.x, wp.y, mapID)
	if not px then return nil end
	local out = { pin = { px * w, -py * h } }
	local map, x, y = QL.PlayerPosition()
	if map and x then
		local qx, qy = QL.ProjectToMap(map, x, y, mapID)
		if qx then
			out.player = { qx * w, -qy * h }
			if QL.MapRoadPath then
				local ok, road = pcall(QL.MapRoadPath, { map = map, x = x, y = y }, wp, mapID)
				if ok and road and #road > 0 then
					out.road = {}
					for _, p in ipairs(road) do out.road[#out.road + 1] = { p.x * w, -p.y * h } end
				end
			end
		end
	end
	return out
end

-- The same for the minimap: pixel offsets from its centre (y up) of the road's inner corners and the
-- mark (last, `pin = true`), as the route's minimap points are worked out (MapRoute.lua). nil without a
-- mark, your place, the map's size or a spot on your map.
function QL.MinimapWaypointPoints(half)
	if not wp or not (QL.MinimapOffset and QL.PlayerPosition) then return nil end
	local map, px, py = QL.PlayerPosition()
	if not (map and px and C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if not (ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0) then return nil end
	local radius = QL.MinimapYards and QL.MinimapYards() or 150
	local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
	local facing = GetPlayerFacing and GetPlayerFacing()
	if facing ~= nil and issecretvalue and issecretvalue(facing) then facing = nil end
	local function offset(spot)
		local x, y = QL.ProjectToMap(spot.map, spot.x, spot.y, map)
		if not x then return nil end
		local nx, ny = QL.MinimapOffset((x - px) * w, (y - py) * h, facing, rotate, radius)
		return nx * half, ny * half
	end
	local fx, fy = offset(wp)
	if not fx then return nil end
	local out = {}
	if QL.MapRoadPath then
		local rok, road = pcall(QL.MapRoadPath, { map = map, x = px, y = py }, wp, map)
		if rok and road then
			for j = 2, #road - 1 do
				local rx, ry = offset({ map = map, x = road[j].x, y = road[j].y })
				if rx then out[#out + 1] = { x = rx, y = ry } end
			end
		end
	end
	out[#out + 1] = { x = fx, y = fy, pin = true }
	return out
end

-- A spot only shown (the Quests page's "Show on map"): a pulsing ring with a name on the world map,
-- nothing else (no arrow, no line). It goes when the map closes or after FOCUS_LIFE seconds.
local FOCUS_LIFE = 30
local focus

function QL.MapFocus()
	if focus and GetTime and GetTime() - focus.at > FOCUS_LIFE then focus = nil end
	return focus
end

function QL.MapFocusSet(spot, title)
	if type(spot) ~= "table" or type(spot.map) ~= "number" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then return false end
	local mine = { map = spot.map, x = spot.x, y = spot.y, title = title, at = GetTime and GetTime() or 0 }
	focus = mine -- (it runs out in QL.MapFocus; the drawn ring checks it every frame)

	QL.Fire("WAYPOINT_CHANGED")
	return true
end

function QL.MapFocusClear()
	if not focus then return end
	focus = nil
	QL.Fire("WAYPOINT_CHANGED")
end

-- Open the game's world map on a spot's map and put the way mark there (the quest card's "Show on map");
-- with opts.focus only the focus ring (opts.title its name): the arrow is left alone.
function QL.ShowSpotOnWorldMap(spot, opts)
	if type(spot) ~= "table" or type(spot.map) ~= "number" or not WorldMapFrame then return false end
	if InCombatLockdown and InCombatLockdown() and not WorldMapFrame:IsShown() then
		QL.Print(QL.L("The world map cannot be opened in combat."), "warn")
		return false
	end
	if not WorldMapFrame:IsShown() then
		local ok = false
		if OpenWorldMap then ok = pcall(OpenWorldMap, spot.map) end
		if not ok and ShowUIPanel then ok = pcall(ShowUIPanel, WorldMapFrame) end
		if not ok then pcall(WorldMapFrame.Show, WorldMapFrame) end
	end
	if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, spot.map) end
	if opts and opts.focus then return QL.MapFocusSet(spot, opts.title) end
	return QL.WaypointSet(spot.map, spot.x, spot.y)
end

-- The click --------------------------------------------------------------------------------------------

local lastClick = -1

local function cursorOnMap()
	local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
	if not (sc and sc.GetNormalizedCursorPosition) then return nil end
	if WorldMapFrame.IsShown and not WorldMapFrame:IsShown() then return nil end
	local ok, x, y = pcall(sc.GetNormalizedCursorPosition, sc)
	if not (ok and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return nil end
	local mok, map = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
	if not (mok and type(map) == "number") then return nil end
	return map, x, y
end

-- the game's mouse event and the map's own script both land here; one click counts once
function QL.WaypointMouseUp(button)
	if button ~= "LeftButton" then return end
	if not ((IsControlKeyDown and IsControlKeyDown()) or (IsAltKeyDown and IsAltKeyDown())) then return end
	local map, x, y = cursorOnMap()
	if not map then return end
	local now = GetTime and GetTime() or 0
	if now - lastClick < 0.2 then return end
	lastClick = now
	QL.WaypointClick(map, x, y)
end

local function hook()
	if QL.waypointHooked or not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return end
	QL.waypointHooked = true
	-- over empty ground the map's own script gets the click ...
	WorldMapFrame.ScrollContainer:HookScript("OnMouseUp", function(_, button) pcall(QL.WaypointMouseUp, button) end)
	-- the focus ring of "Show on map" goes with the map
	if WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnHide", function() pcall(QL.MapFocusClear) end) end
end

-- ... over an icon the icon does, so the game's global mouse event is listened to as well
QL.Event("GLOBAL_MOUSE_UP", function(_, button) pcall(QL.WaypointMouseUp, button) end)
QL.Event("PLAYER_LOGIN", function() pcall(hook) end)
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hook) end end)

-- walking up to the mark ends it
if C_Timer and C_Timer.NewTicker then
	C_Timer.NewTicker(1, function() if wp then pcall(QL.WaypointCheck) end end)
end
