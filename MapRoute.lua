-- The route on the world map: the way from you through every stop, in the window's look.
--
--   a soft glow under a crisp line, the leg to the next stop in the accent and later legs in
--   violet, fading as they go; lights flowing along the path; numbered stop badges (the next one
--   pulsing; hover for the quest, click to open it in QuestLineage); your position as a dot; a
--   caption at the bottom of the map. Without a route, the arrow's quest alone is drawn.
--
-- Drawn on a frame over the map canvas (WorldMapFrame:GetCanvas(), the same way ForeverTrail's
-- map trail works in game), with Line objects; points go through QL.ProjectToMap, so a stop on
-- another map of the same continent still lands in the right place. Setting: routeShow (QL.RouteDisplay).
--
--   QL.MapRouteStops() -> { {id, spot = {map, x, y}, n}, ... }, routeInfo | nil
--   QL.MapRoutePoints(mapID, w, h) -> { player = {x, y} | nil, stops = { {x, y, id, n}, ... } }
--   QL.RefreshMapRoute()

local _, QL = ...

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local REFRESH = 0.25 -- seconds between re-measures while the map is open

local overlay, caption
local glows, cores, dots, badges = {}, {}, {}, {}
local sdots, sarrows = {}, {}            -- dots and arrowheads of the legs drawn once (dotted, arrows)
local mlines, marrows = {}, {}           -- the moving next leg's pieces, drawn every frame
local mouts, odots = {}, {}              -- the dark edge under the moving line, and under dots
local used = { glow = 0, core = 0, dot = 0, badge = 0, sdot = 0, sarrow = 0, mline = 0, marrow = 0, mout = 0, odot = 0 }
local segments = {} -- { {x1, y1, x2, y2, len, color}, ... } for the flowing lights
local wpoly         -- the one leg's line on the world map (canvas units, y down as negative), animated by animate()
local clock, since = 0, 0

local function L(s) return QL.L(s) end

-- How the way shows (setting routeShow): "line" (the line and the stops), "icons" (the stops only,
-- the next one large) or nil (nothing) on the world map ("world") or the minimap ("minimap").
local DISPLAY = {
	both = { world = "line", minimap = "line" },
	minimap = { world = "icons", minimap = "line" },
	world = { world = "line", minimap = "icons" },
	icons = { world = "icons", minimap = "icons" },
	none = {},
}
function QL.RouteDisplay(where)
	local mode = DISPLAY[QL.DB().routeShow or "both"] or DISPLAY.both
	return mode[where]
end

-- The line's look (settings routeLineStyle, routeLineColorMode + routeLineColor, routeLineWidth) -------

-- (the same order as RouteGeom.STYLES; new styles go at the end, so saved choices keep their meaning)
QL.ROUTE_LINE_STYLES = { "glow", "thin", "dashed", "dotted", "arrows", "solid", "sparkles", "footsteps", "chevrons", "rails", "beads" }
local STYLE_OK = {}
for _, s in ipairs(QL.ROUTE_LINE_STYLES) do STYLE_OK[s] = true end

-- style, thickness factor (0.5-2)
function QL.RouteLineLook()
	local db = QL.DB()
	local style = STYLE_OK[db.routeLineStyle] and db.routeLineStyle or "glow"
	local w = math.max(50, math.min(200, tonumber(db.routeLineWidth) or 100)) / 100
	return style, w
end

-- The rest of the look (Route page): how far apart the pattern is, the dark edge, whether it moves, the
-- opacity on each map and the minimap's size (settings routeLineSpacing, routeLineOutline,
-- routeLineAnimate, routeLineWorldAlpha, routeLineMinimapAlpha, routeLineMinimapSize).
function QL.RouteLineOpts()
	local db = QL.DB()
	local function pct(key, lo, hi, default)
		return math.max(lo, math.min(hi, tonumber(db[key]) or default)) / 100
	end
	return {
		spacing = pct("routeLineSpacing", 50, 200, 100),
		outline = db.routeLineOutline == false and 0 or 1,
		animate = db.routeLineAnimate ~= false,
		worldAlpha = pct("routeLineWorldAlpha", 20, 100, 100),
		minimapAlpha = pct("routeLineMinimapAlpha", 20, 100, 100),
		minimapSize = pct("routeLineMinimapSize", 50, 150, 100),
	}
end

-- Does this style move along the next leg (dashes crawl, dots march, arrows move)?
local MOVES = { dashed = true, dotted = true, arrows = true, sparkles = true, footsteps = true, chevrons = true, beads = true }
function QL.RouteLineMoves(style)
	return MOVES[style] == true
end

-- A pooled texture for a piece that is a picture (an arrowhead or a mark): its file (set only when it
-- changes, so pools can be shared by arrows and marks) and its turn.
function QL.RoutePieceTexture(t, pc)
	local name = (pc.kind == "mark" and pc.tex) or (pc.kind == "dot" and "disc") or "arrow"
	if t.qlTex ~= name then
		t:SetTexture(MEDIA .. name)
		t.qlTex = name
	end
	if t.SetRotation then t:SetRotation(pc.kind == "dot" and 0 or (pc.angle or 0)) end
end

-- Leg k's colour and alpha: the theme (next leg accent, later legs accent2 fading) or your own
-- colour (the next leg full, later legs fading).
function QL.RouteLineColor(k)
	local db = QL.DB()
	local fade = k == 1 and 1 or math.max(0.45, 1 - (k - 2) * 0.12)
	local C = QL.Theme.HUD
	if db.routeLineColorMode == "custom" then
		-- your own colour (the accent until one is picked)
		local c = type(db.routeLineColor) == "table" and db.routeLineColor or C.accent
		return { tonumber(c[1]) or 1, tonumber(c[2]) or 1, tonumber(c[3]) or 1 }, fade
	end
	return k == 1 and C.accent or C.accent2, fade
end

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- Pure: the pieces one straight leg is drawn with, in the caller's coordinates (y up).
-- { kind = "line", x1, y1, x2, y2, thick, alpha, glow } | { kind = "dot", x, y, size, alpha }
-- | { kind = "arrow", x, y, size, angle, alpha } (angle: SetRotation of an upward arrowhead)
-- | { kind = "mark", tex, x, y, size, angle, alpha } (the picture styles: RouteGeom draws them;
-- paint a picture piece with QL.RoutePieceTexture).
-- scale: thickness factor (and 1 / zoom on the world map); phase: how far the pattern has moved.
function QL.RouteStrokePieces(x1, y1, x2, y2, style, scale, phase)
	local out = {}
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 0.5 then return out end
	local ux, uy = dx / len, dy / len
	scale = scale or 1
	phase = phase or 0
	local function at(t) return x1 + ux * t, y1 + uy * t end
	local G = QL.RouteGeom
	if G and G.MARKS and (G.MARKS[style] or style == "rails") then
		-- the picture styles and the rails: one straight piece of RouteGeom's polyline
		return G.Pieces({ { x1, y1 }, { x2, y2 } }, style, scale, phase, 0)
	end
	if style == "thin" or style == "solid" then
		out[1] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = (style == "solid" and 4.5 or 2) * scale, alpha = 0.95 }
	elseif style == "dashed" then
		local dash, gap = 14 * scale, 9 * scale
		local period = dash + gap
		local t = (phase % period) - period
		while t < len do
			local a, b = math.max(0, t), math.min(len, t + dash)
			if b - a > 0.5 then
				local ax, ay = at(a)
				local bx, by = at(b)
				out[#out + 1] = { kind = "line", x1 = ax, y1 = ay, x2 = bx, y2 = by, thick = 3 * scale, alpha = 0.95 }
			end
			t = t + period
		end
	elseif style == "dotted" then
		local step = 13 * scale
		local t = phase % step
		while t <= len do
			local x, y = at(t)
			out[#out + 1] = { kind = "dot", x = x, y = y, size = 6 * scale, alpha = 0.95 }
			t = t + step
		end
	elseif style == "arrows" then
		out[1] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = 1.5 * scale, alpha = 0.5 }
		local step = 34 * scale
		local angle = atan2(dy, dx) - math.pi / 2
		local t = (phase % step) + step / 2
		if t > len then t = len / 2 end
		while t <= len do
			local x, y = at(t)
			out[#out + 1] = { kind = "arrow", x = x, y = y, size = 11 * scale, angle = angle, alpha = 1 }
			t = t + step
		end
	else -- glow
		out[1] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = 12 * scale, alpha = 0.16, glow = true }
		out[2] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = 3 * scale, alpha = 0.95 }
	end
	return out
end

-- Data -----------------------------------------------------------------------------------------------

function QL.MapRouteStops()
	-- your own route (Paths.lua) while it is edited, followed or looked at
	if QL.PathStops then
		local ps, pinfo = QL.PathStops()
		if ps then return ps, pinfo end
	end
	local stops = {}
	-- while the arrow leads to your corpse the route's line steps aside: the corpse's own way and
	-- tombstone are on the maps (Corpse.lua), and two lines to two places told two ways
	local at = QL.ArrowTarget and QL.ArrowTarget()
	if at and at.corpse then return stops, nil end
	local info = QL.RouteInfo and QL.RouteInfo()
	-- a route that waits (the arrow pointed elsewhere by hand: "Go" on a quest card, a list click): the
	-- line goes where the arrow goes, as for a stop on the way; Back to route brings it back
	if info and QL.RouteOff and QL.RouteOff() then
		local t = QL.ArrowTarget and QL.ArrowTarget()
		if t and not t.corpse then info = nil end
	end
	if info then
		if info.next and QL.TripNext then
			local ok, hop = pcall(QL.TripNext, info.next, info.spots and info.spots[1])
			if ok and hop and hop.point and hop.kind ~= "hearth" then
				return { { id = info.next, spot = hop.point, n = info.index, title = hop.text, way = true } }, info
			end
		end
		for i, id in ipairs(info.order or {}) do
			local spot = info.spots and info.spots[i]
			-- An unknown stop breaks the drawable route; skipping it would make a
			-- later quest appear to be the next stop on the map and minimap.
			if not spot then break end
			stops[#stops + 1] = { id = id, spot = spot, n = (info.index or 1) + i - 1 }
		end
		return stops, info
	end
	local q = QL.ArrowQuest and QL.ArrowQuest()
	local target = QL.ArrowTarget and QL.ArrowTarget()
	-- getting there (Travel.lua): a quest far away goes through the flight master, the dock or the
	-- tram first; the line shows only the next step (where it lands). The plan is made again from
	-- where you stand, so once you get there the line moves on to the step after it.
	if target and q and not target.corpse and QL.TripNext then
		local ok, hop = pcall(QL.TripNext, q)
		if ok and hop and hop.point and hop.kind ~= "hearth" then
			stops[1] = { id = nil, title = hop.text, spot = hop.point, n = 1, way = true }
			return stops, nil
		end
	end
	-- the way mark's arrow has its own pink line (Waypoint.lua)
	if target and not target.waypoint then
		local loc = QL.Locate(target)
		if loc and loc.point then stops[1] = { id = q or target.questId, title = target.title, spot = loc.point, n = 1 } end
	end
	return stops, nil
end

function QL.MapRoutePoints(mapID, w, h)
	local out = { stops = {} }
	local stops, info = QL.MapRouteStops()
	out.info = info
	if #stops == 0 then return out end
	local map, px, py = QL.PlayerPosition()
	-- a route only looked at or edited starts at its first stop, not at you
	if map and px and not (info and info.custom and not info.following) then
		local x, y = QL.ProjectToMap(map, px, py, mapID)
		if x then out.player = { x * w, -y * h } end
	end
	for _, s in ipairs(stops) do
		local x, y = QL.ProjectToMap(s.spot.map, s.spot.x, s.spot.y, mapID)
		if x then out.stops[#out.stops + 1] = { x * w, -y * h, id = s.id, n = s.n, title = s.title, custom = s.custom, spot = s.spot } end
	end
	-- Each leg has its own path and cache entry. Manual detours still control leg one.
	if QL.MapRoadPath and not (info and info.custom) and not (QL.DetourEditing and QL.DetourEditing()) then
		out.roads = {}
		local start = out.player and { map = map, x = px, y = py } or nil
		for i, stop in ipairs(out.stops) do
			if start then
				local ok, road = pcall(QL.MapRoadPath, start, stop.spot, mapID)
				if ok and road then
					local points = {}
					for _, p in ipairs(road) do points[#points + 1] = { p.x * w, -p.y * h } end
					out.roads[i] = points
				end
			end
			start = stop.spot
		end
		out.road = out.roads[1]
	end
	-- the stop-over points of a detour drawn to the arrow's spot (Paths.lua), for the first leg
	if QL.DetourVias and not (info and info.custom) then
		local spot = QL.DetourSpot and QL.DetourSpot()
		if spot then
			out.vias = {}
			for _, v in ipairs(QL.DetourVias(spot, QL.DetourEditing and QL.DetourEditing())) do
				local x, y = QL.ProjectToMap(v.map, v.x, v.y, mapID)
				if x then out.vias[#out.vias + 1] = { x * w, -y * h, i = v.i } end
			end
		end
	end
	return out
end

-- The leg: you -> the next point only ----------------------------------------------------------------
-- One leg is drawn, from where you stand to the next point (the route's next stop, the next travel step's
-- landing, or the arrow's own target), along the way you would walk: a hand-drawn detour first, then the
-- walking path of the walking maps (WalkPath.lua), then the roads (QL.MapRoadPath), else a straight line.
-- Every stretch nobody knows a path for (the straight line, the ends joining a road) is an estimate and is
-- drawn dashed and faint (`guess`). The path is found once per point and kept: what you walked past is cut
-- off (QL.RouteGeom.Live, never running back), and only when you leave it by more than LEAVE yards is it
-- found again, so the line never jumps from one road to another while you walk.
--   QL.RouteLeg() -> { stop, info, c, pts = { {x, y, guess}, ... } (world yards, pts[1] = you), target =
--        {x, y} | nil (another continent), source = detour | walk | road | straight | none } | nil
--        (nil: no point, or your own route while you edit it: every stop is drawn as before)
--   QL.RouteLegNext(spot) -> handled, loc | nil   where the arrow turns on the way (a point ~25 yd ahead
--        on the path), when the leg goes to `spot`
--   QL.WorldToMap(c, x, y, mapID) -> x, y on that map (0..1, may run outside)

local G = QL.RouteGeom
local LEAVE, JOIN_GUESS = 60, 20
local legState = {}
local legCache, legAt = nil, nil

local function now() return GetTime and GetTime() or nil end

local function spotKey(s) return ("%s:%.4f:%.4f"):format(tostring(s.map), s.x or 0, s.y or 0) end

local function dist(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end

-- Where the client gives no world position (or in tests), the leg is measured on your map instead: map
-- fractions times the map's size in yards, in the same frame (x north, y west); its continent is then
-- "map<id>" and only that map (and maps it projects onto) can show it.
local function mapYards(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end
local function mapWorld(pmap)
	return function(map, x, y)
		local px, py = QL.ProjectToMap(map, x, y, pmap)
		local w, h = mapYards(pmap)
		if not (px and w) then return nil end
		return "map" .. pmap, -py * h, -px * w
	end
end
-- you, and how map spots are measured on this leg: c, x, y, toWorld(map, x, y) -> c, x, y
function QL.LegPlayer()
	local inst, wx, wy
	if QL.PlayerWorld then inst, wx, wy = QL.PlayerWorld() end
	if inst ~= nil and type(wx) == "number" and type(wy) == "number" then return inst, wx, wy, QL.WorldPoint end
	local map, px, py = QL.PlayerPosition()
	if not (map and px) then return nil end
	local toWorld = mapWorld(map)
	local c, x, y = toWorld(map, px, py)
	if c == nil then return nil end
	return c, x, y, toWorld
end

function QL.WorldToMap(c, x, y, mapID)
	if type(c) == "string" then
		local pmap = tonumber(c:match("^map(%d+)$"))
		if not pmap then return nil end
		local w, h = mapYards(pmap)
		if not w then return nil end
		local mx, my = -y / w, -x / h
		if pmap == mapID then return mx, my end
		return QL.ProjectToMap(pmap, mx, my, mapID)
	end
	if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local ok, m, pos = pcall(C_Map.GetMapPosFromWorldPos, c, CreateVector2D(x, y), mapID)
	if not ok or m ~= mapID or not pos then return nil end
	local px, py
	if pos.GetXY then px, py = pos:GetXY() else px, py = pos.x, pos.y end
	if type(px) ~= "number" or type(py) ~= "number" then return nil end
	return px, py
end

-- the roads from you to the spot, on your map, as world points; the ends that join a road are estimates
local function roadWorld(spot, map, mx, my, toWorld)
	local ok, road = pcall(QL.MapRoadPath, { map = map, x = mx, y = my }, spot, map)
	if not ok or type(road) ~= "table" then return nil end
	local out = {}
	for _, p in ipairs(road) do
		local c, x, y = toWorld(map, p.x, p.y)
		if c ~= nil then out[#out + 1] = { x, y } end
	end
	if #out < 3 then return nil end
	if dist(out[#out - 1], out[#out]) > JOIN_GUESS then out[#out].guess = true end
	return out
end

-- the part of a kept path still ahead of you, starting at you (the stretch from you onto it is an
-- estimate when it is long); nil when you are more than LEAVE yards off it
local function follow(path, wx, wy, field)
	local idx, nx, ny = G.Live(path, wx, wy, legState[field], LEAVE)
	if not idx then return nil end
	legState[field] = idx
	local out = { { wx, wy } }
	if dist({ wx, wy }, { nx, ny }) > 1 then out[2] = { nx, ny, guess = dist({ wx, wy }, { nx, ny }) > JOIN_GUESS or nil } end
	for i = idx, #path do out[#out + 1] = path[i] end
	return out
end

local function buildLeg()
	local stops, info = QL.MapRouteStops()
	-- a way mark (Waypoint.lua) the arrow is on: the line goes there, a stop on the way; the route
	-- waits (off) and comes back when you reach the mark, take it away or press Back to route
	local wp = QL.Waypoint and QL.Waypoint()
	local at = QL.ArrowTarget and QL.ArrowTarget()
	if wp and at and at.waypoint then
		stops, info = { { spot = { map = wp.map, x = wp.x, y = wp.y }, title = L("Way mark"), waypoint = true } }, nil
	end
	if #stops == 0 then return nil end
	-- your own route while you edit it: every stop (you are placing them); otherwise one leg
	if info and info.custom and info.editing then return nil end
	if not info then
		local t = QL.ArrowTarget and QL.ArrowTarget()
		if t and t.corpse then return nil end -- the way to your corpse is Corpse.lua's
	end
	local stop = stops[1]
	local leg = { stop = stop, info = info, source = "none", waypoint = stop.waypoint }
	if not G then return leg end
	local inst, wx, wy, toWorld = QL.LegPlayer()
	if inst == nil then return leg end
	leg.c = inst
	local tc, tx, ty = toWorld(stop.spot.map, stop.spot.x, stop.spot.y)
	if tc ~= inst then return leg end
	leg.target = { tx, ty }
	local key = spotKey(stop.spot)
	if legState.key ~= key then legState = { key = key, from = 2, walkFrom = 2 } end
	local pts
	-- a detour drawn by hand bends the way
	if QL.DetourVias then
		local vias = QL.DetourVias(stop.spot)
		if vias and #vias > 0 then
			pts = { { wx, wy } }
			for _, v in ipairs(vias) do
				local c, x, y = toWorld(v.map, v.x, v.y)
				if c == inst then pts[#pts + 1] = { x, y } end
			end
			pts[#pts + 1] = { tx, ty }
			leg.source = "detour"
		end
	end
	-- the walking path
	if not pts and QL.WalkPathFor and type(inst) == "number" then
		local walk, state = QL.WalkPathFor(stop.spot)
		leg.walkState = state
		if walk then
			local p = follow(walk, wx, wy, "walkFrom")
			if p then
				-- the walk may end short of the spot (the nearest ground it reaches)
				if dist(p[#p], { tx, ty }) > 5 then p[#p + 1] = { tx, ty, guess = true } end
				pts, leg.source = p, "walk"
			elseif QL.WalkPathReask then
				legState.walkFrom = 2
				QL.WalkPathReask(stop.spot)
			end
		end
	end
	-- the roads
	if not pts and QL.MapRoadPath then
		local t = now()
		-- found once for this point; again after you left it, or 10 s after none was found
		local due = legState.road == nil or (legState.road == false and t ~= nil and t - (legState.roadAt or 0) >= 10)
		if due then
			local map, mx, my = QL.PlayerPosition()
			legState.roadAt = t or 0
			legState.road = map and roadWorld(stop.spot, map, mx, my, toWorld) or false
			legState.from = 2
		end
		if legState.road then
			local p = follow(legState.road, wx, wy, "from")
			if p then pts, leg.source = p, "road" else legState.road = nil end
		end
	end
	-- nothing known: a straight line, an estimate
	if not pts then pts, leg.source = { { wx, wy }, { tx, ty, guess = true } }, "straight" end
	leg.pts = pts
	return leg
end

function QL.RouteLeg()
	local t = now()
	if t and legAt and t - legAt < 0.15 and legCache ~= nil then return legCache or nil end
	legAt = t
	local ok, leg = pcall(buildLeg)
	if not ok then
		-- a fault in the leg must not bring back every stop: the next point's badge alone
		QL.Debug("route leg: " .. tostring(leg))
		leg = nil
		local okStops, stops, info = pcall(QL.MapRouteStops)
		if okStops and stops and stops[1] and not (info and info.custom and info.editing) then
			leg = { stop = stops[1], info = info, source = "none" }
		end
	end
	legCache = leg or false
	return leg
end
-- all: forget the kept paths too (tests; a fresh start)
function QL.ClearRouteLeg(all) legCache, legAt = nil, nil; if all then legState = {} end end
for _, m in ipairs({ "ROUTE_CHANGED", "ARROW_CHANGED", "SETTING_CHANGED", "PATH_CHANGED", "WALK_PATH_READY", "WAYPOINT_CHANGED" }) do
	QL.On(m, function() legCache, legAt = nil, nil end)
end

-- The arrow on the way: a point about 25 yd ahead of you on the path, until the last 15 yd of it.
local AHEAD, NEAR_END = 25, 15
function QL.RouteLegNext(spot)
	local leg = QL.RouteLeg()
	if not (leg and spot and leg.pts and leg.stop and leg.stop.spot) then return false end
	local s = leg.stop.spot
	if not (s.map == spot.map and math.abs((s.x or 0) - (spot.x or 0)) < 1e-4 and math.abs((s.y or 0) - (spot.y or 0)) < 1e-4) then return false end
	return true, QL.LegAhead(leg), leg.source
end

-- Any leg ({c, pts, source}): the measure of the point AHEAD yd along it, nil when it is straight or
-- nearly walked (the arrow then points at the goal itself). Shared with the corpse path (Corpse.lua).
function QL.LegAhead(leg)
	if not (leg and leg.pts) or leg.source == "straight" or #leg.pts <= 2 then return nil end
	local total = G.Length(leg.pts)
	if total - AHEAD < NEAR_END then return nil end
	local x, y = G.At(leg.pts, AHEAD)
	local map = QL.PlayerPosition()
	if not (x and map) then return nil end
	local mx, my = QL.WorldToMap(leg.c, x, y, map)
	if not mx then return nil end
	return QL.Locate({ points = { { map = map, x = mx, y = my } } })
end

-- /ql road: report the currently displayed first leg and why it fell back.
function QL.RoadDebug()
	local map, x, y = QL.PlayerPosition()
	local stops, info = QL.MapRouteStops()
	local shown = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() or map
	QL.Chat(('road: player map=%s x=%s y=%s displayed=%s custom=%s'):format(tostring(map), tostring(x), tostring(y), tostring(shown), tostring(info and info.custom or false)))
	local spot = stops and stops[1] and stops[1].spot
	if not map or not x or not y or not spot then QL.Chat('road: player position or route stop unavailable'); return end
	QL.Chat(('road: target map=%s x=%s y=%s'):format(tostring(spot.map), tostring(spot.x), tostring(spot.y)))
	if info and info.custom then QL.Chat('road: custom path uses straight segments'); return end
	if QL.DetourEditing and QL.DetourEditing() then QL.Chat('road: manual detour editing'); return end
	local ok, path, why = pcall(QL.MapRoadPath, { map = map, x = x, y = y }, spot, shown)
	if not ok then QL.Chat('road: error ' .. tostring(path)); return end
	QL.Chat(path and ('road: ' .. #path .. ' points') or ('road: ' .. tostring(why or 'unavailable')))
	local city, graph = QL.roadCityDebug, QL.roadGraphDebug
	if city then QL.Chat(('road city: map=%s converted=%s joined=%s gap=%s'):format(tostring(city.city), tostring(city.converted), tostring(city.joined), city.gap and ('%.1f'):format(city.gap) or 'unknown')) end
	if not path and graph then QL.Chat(('road snap: start=%s end=%s startXY=%s,%s endXY=%s,%s'):format(
		graph.startDistance and ('%.1f'):format(graph.startDistance) or '?', graph.endDistance and ('%.1f'):format(graph.endDistance) or '?',
		tostring(graph.startX), tostring(graph.startY), tostring(graph.endX), tostring(graph.endY))) end
end

-- Drawing ------------------------------------------------------------------------------------------

local function canvasScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

-- Badges and dots keep their screen size while the map zooms: scaled by 1 / canvas scale,
-- their offsets divided by the same.
local function place(frame, x, y)
	local s = frame:GetScale() or 1
	if s <= 0 then s = 1 end
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", overlay, "TOPLEFT", x / s, y / s)
end

-- a pooled line or texture: kind = glow | core | mline (lines), sdot | sarrow | marrow (textures)
local POOLS = { glow = glows, core = cores, mline = mlines, sdot = sdots, sarrow = sarrows, marrow = marrows, mout = mouts, odot = odots }
local function pooled(kind)
	local pool = POOLS[kind]
	used[kind] = used[kind] + 1
	local o = pool[used[kind]]
	if not o then
		if kind == "glow" or kind == "core" or kind == "mline" or kind == "mout" then
			o = overlay:CreateLine(nil, (kind == "glow" or kind == "mout") and "BORDER" or "ARTWORK")
		elseif kind == "odot" then
			o = overlay:CreateTexture(nil, "ARTWORK", nil, 7)
			o:SetTexture(MEDIA .. "disc")
		else
			o = overlay:CreateTexture(nil, "OVERLAY")
			o:SetTexture(MEDIA .. ((kind == "sdot") and "disc" or "arrow"))
		end
		pool[used[kind]] = o
	end
	o:Show()
	return o
end

-- Draw a leg's pieces (QL.RouteStrokePieces) on the world map; moving = this frame's pieces.
local function drawPieces(pieces, c0, alpha, moving)
	for _, p in ipairs(pieces) do
		local c = p.color or c0
		if p.kind == "line" then
			local kind
			if p.outline then kind = moving and "mout" or "glow"
			elseif moving then kind = "mline"
			else kind = p.glow and "glow" or "core" end
			local l = pooled(kind)
			l:SetThickness(p.thick)
			l:SetColorTexture(c[1], c[2], c[3], p.alpha * alpha)
			l:SetStartPoint("TOPLEFT", overlay, p.x1, p.y1)
			l:SetEndPoint("TOPLEFT", overlay, p.x2, p.y2)
		else
			local t
			if p.kind == "dot" and p.outline then
				t = pooled("odot")
			elseif p.kind == "dot" then
				t = moving and (function()
					used.dot = used.dot + 1
					local d = dots[used.dot]
					if not d then d = overlay:CreateTexture(nil, "OVERLAY"); d:SetTexture(MEDIA .. "disc"); dots[used.dot] = d end
					d:Show()
					return d
				end)() or pooled("sdot")
			else
				t = pooled(moving and "marrow" or "sarrow")
				QL.RoutePieceTexture(t, p)
			end
			t:SetSize(p.size, p.size)
			t:SetVertexColor(c[1], c[2], c[3], p.alpha * alpha)
			t:ClearAllPoints()
			t:SetPoint("CENTER", overlay, "TOPLEFT", p.x, p.y)
		end
	end
end

local function segment(x1, y1, x2, y2, c, alpha, zoom, animateFlow)
	local style, w = QL.RouteLineLook()
	local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
	-- the next leg of a moving style is drawn every frame by animate()
	if animateFlow and QL.RouteLineMoves(style) then
		segments[#segments + 1] = { x1, y1, x2, y2, len, c, alpha, moving = true }
		return
	end
	drawPieces(QL.RouteStrokePieces(x1, y1, x2, y2, style, w / zoom, 0), c, alpha, false)
	-- glowing: lights flow along the next leg (animate)
	if animateFlow and style == "glow" then segments[#segments + 1] = { x1, y1, x2, y2, len, c, alpha } end
end

local function dot()
	used.dot = used.dot + 1
	local d = dots[used.dot]
	if not d then
		d = overlay:CreateTexture(nil, "OVERLAY")
		d:SetTexture(MEDIA .. "disc")
		d:SetSize(7, 7)
		dots[used.dot] = d
	end
	d:Show()
	return d
end

-- A quest stop's picture: the game's own quest marks for a pick-up ("!") and a hand-in ("?"; the blue
-- ones of a repeatable quest), drawn from the game's files (GossipFrame icons; QuestLineage's own
-- mark_*.tga when the client lacks them), and for an objective what it asks (swords, a bag, a hand, a
-- bubble: Media/obj_*, in that kind's colour). The stop's number then sits small in a corner chip.
-- QL.RouteStopIcon(id, ctx) -> texture, colour, game (true: the game's art, never tinted) | nil
local GAME_MARKS = {
	excl = "Interface\\GossipFrame\\AvailableQuestIcon",
	query = "Interface\\GossipFrame\\ActiveQuestIcon",
	exclRep = "Interface\\GossipFrame\\DailyQuestIcon",
	queryRep = "Interface\\GossipFrame\\DailyActiveQuestIcon",
}
local STOP_KIND_COLOR = { slay = { 1, 0.42, 0.36 }, loot = { 1, 0.78, 0.3 }, use = { 0.45, 0.9, 0.5 }, talk = { 0.92, 0.92, 1 } }
local fileKnown = {}
local function gameFile(path)
	if fileKnown[path] == nil then
		local find = rawget(_G, "GetFileIDFromPath")
		if type(find) ~= "function" then
			fileKnown[path] = true -- no way to ask: trust the classic file
		else
			local ok, id = pcall(find, path)
			fileKnown[path] = (ok and id) and true or false
		end
	end
	return fileKnown[path]
end
-- kept per context: the minimap's route is drawn 25 times a second, a quest's stage only changes
-- with the quest log (a new context)
local stopIcons = setmetatable({}, { __mode = "k" })
QL.ResetRouteIconFiles = function() fileKnown = {} end -- tests
local stopIconRaw
function QL.RouteStopIcon(id, ctx)
	if type(id) ~= "number" or not QL.QuestStage then return nil end
	-- Questie draws the quest icons (setting yieldToQuestie): the route's badges keep only their number
	if QL.LeaveMapsToQuestie and QL.LeaveMapsToQuestie() then return nil end
	ctx = ctx or QL.Context()
	local per = stopIcons[ctx]
	if not per then per = {}; stopIcons[ctx] = per end
	local hit = per[id]
	if hit == nil then
		local tex, c, game = stopIconRaw(id, ctx)
		hit = tex and { tex, c, game } or false
		per[id] = hit
	end
	if not hit then return nil end
	return hit[1], hit[2], hit[3]
end
function stopIconRaw(id, ctx)
	local stage = QL.QuestStage(id, ctx)
	-- a quest still in progress whose objectives have no known spot: the plan leads to its finisher
	-- (stage "turnin"), but it cannot be handed in yet, so no "?": what it asks, else a bubble
	if stage == "turnin" and ctx.log and ctx.log[id] and not (ctx.complete and ctx.complete[id]) then
		local glyph, _, tex = QL.WorldMarkLook and QL.WorldMarkLook("active", id, ctx)
		local kind = type(glyph) == "string" and glyph:match("^obj_(.+)$")
		if kind and tex then return tex, STOP_KIND_COLOR[kind] or STOP_KIND_COLOR.use, false end
		return MEDIA .. "obj_talk", STOP_KIND_COLOR.talk, false
	end
	if stage == "pickup" or stage == "turnin" then
		local glyph = stage == "pickup" and "excl" or "query"
		local repeatable = QL.QuestRepeatable and QL.QuestRepeatable(id)
		local path = GAME_MARKS[glyph .. (repeatable and "Rep" or "")]
		if path and gameFile(path) then return path, { 1, 1, 1 }, true end
		path = GAME_MARKS[glyph]
		if not repeatable and gameFile(path) then return path, { 1, 1, 1 }, true end
		return MEDIA .. "mark_" .. glyph, repeatable and { 0.32, 0.66, 1 } or { 1, 0.82, 0 }, false
	elseif stage == "objective" and QL.WorldMarkLook then
		local glyph, _, tex = QL.WorldMarkLook("active", id, ctx)
		local kind = type(glyph) == "string" and glyph:match("^obj_(.+)$")
		if kind then return tex, STOP_KIND_COLOR[kind] or STOP_KIND_COLOR.use, false end
	end
	return nil
end

-- puts a stop's picture on its badge (the number to a corner chip), or the number alone
local function stopFace(b, id, n, size)
	local tex, c, game = QL.RouteStopIcon(id)
	if not tex then
		b.icon:Hide(); b.chip:Hide(); b.chipNum:Hide()
		b.num:Show()
		return false
	end
	b.icon:SetTexture(tex)
	b.icon:SetSize(size, size)
	b.icon:SetVertexColor(c[1], c[2], c[3], 1)
	b.icon:Show()
	b.num:Hide()
	local hasNum = n ~= nil and n ~= ""
	b.chip:SetShown(hasNum); b.chipNum:SetShown(hasNum)
	b.chipNum:SetText(hasNum and tostring(n) or "")
	b.stopIcon = tex
	return true
end
QL.RouteStopFace = stopFace -- for tests

local function badge()
	local T, C = QL.Theme, QL.Theme.HUD
	used.badge = used.badge + 1
	local b = badges[used.badge]
	if not b then
		b = CreateFrame("Button", nil, overlay)
		b:SetSize(26, 26)
		b.halo = b:CreateTexture(nil, "BACKGROUND")
		b.halo:SetTexture(MEDIA .. "arrow_glow")
		b.halo:SetPoint("CENTER")
		b.halo:SetSize(60, 60)
		b.disc = b:CreateTexture(nil, "ARTWORK")
		b.disc:SetTexture(MEDIA .. "disc")
		b.disc:SetAllPoints()
		b.disc:SetVertexColor(QL.Theme.PanelA(0.95))
		b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
		b.ring:SetTexture(MEDIA .. "ring")
		b.ring:SetAllPoints()
		b.num = T.Text(b, 12, C.text, nil, true)
		b.num:SetPoint("CENTER", 0, 0)
		b.num:SetJustifyH("CENTER")
		-- what the stop asks, in the middle; then its number in a chip at the bottom right
		b.icon = b:CreateTexture(nil, "OVERLAY", nil, 1)
		b.icon:SetPoint("CENTER", 0, 0)
		b.icon:Hide()
		b.chip = b:CreateTexture(nil, "OVERLAY", nil, 2)
		b.chip:SetTexture(MEDIA .. "disc")
		b.chip:SetSize(13, 13)
		b.chip:SetPoint("CENTER", b, "BOTTOMRIGHT", -2, 2)
		b.chip:SetVertexColor(0.05, 0.05, 0.06, 0.95)
		b.chip:Hide()
		b.chipNum = T.Text(b, 8, C.text, "OVERLAY", true)
		b.chipNum:SetPoint("CENTER", b.chip, "CENTER", 0, 0)
		b.chipNum:Hide()
		b:SetScript("OnEnter", function(self)
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			if self.title then tip:AddLine(self.pathIndex and (self.title .. "  ·  " .. L("stop %d"):format(self.pathIndex)) or self.title, 1, 1, 1) end
			if self.questId then QL.FillQuestTooltip(tip, self.questId) end
			if self.pathIndex then
				if QL.PathEditing and QL.PathEditing() then tip:AddLine(L("Drag: move · Right-click: remove"), 0.5, 0.5, 0.5) end
			elseif self.questId then
				tip:AddLine(L("Click: open in QuestLineage"), 0.5, 0.5, 0.5)
			end
			tip:Show()
		end)
		b:SetScript("OnLeave", function() QL.Tip():Hide() end)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		b:SetScript("OnClick", function(self, button)
			if self.pathIndex then
				if button == "RightButton" and QL.PathBadgeRemove then QL.PathBadgeRemove(self.pathIndex) end
			elseif self.questId then
				QL.Open(self.questId)
			end
		end)
		b:SetScript("OnMouseDown", function(self, button)
			if self.pathIndex and button == "LeftButton" and QL.PathBadgeDown then QL.PathBadgeDown(self.pathIndex) end
		end)
		badges[used.badge] = b
	end
	b:Show()
	return b
end

local viaBadges, handles = {}, {}

-- a small round badge for a stop-over point (draggable while a detour is edited)
local function viaBadge(n)
	local T, C = QL.Theme, QL.Theme.HUD
	local b = viaBadges[n]
	if not b then
		b = CreateFrame("Button", nil, overlay)
		b:SetSize(18, 18)
		b.disc = b:CreateTexture(nil, "ARTWORK")
		b.disc:SetTexture(MEDIA .. "disc")
		b.disc:SetAllPoints()
		b.disc:SetVertexColor(QL.Theme.PanelA(0.95))
		b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
		b.ring:SetTexture(MEDIA .. "ring")
		b.ring:SetAllPoints()
		b.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		b:SetScript("OnEnter", function(self)
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:AddLine(L("Detour point %d"):format(self.viaIndex or 0), 1, 1, 1)
			if QL.DetourEditing and QL.DetourEditing() then tip:AddLine(L("Drag: move · Right-click: remove"), 0.5, 0.5, 0.5) end
			tip:Show()
		end)
		b:SetScript("OnLeave", function() QL.Tip():Hide() end)
		b:SetScript("OnMouseDown", function(self, button)
			if button == "LeftButton" and QL.DetourViaDown then QL.DetourViaDown(self.viaIndex) end
		end)
		b:SetScript("OnClick", function(self, button)
			if button == "RightButton" and QL.DetourViaRemove then QL.DetourViaRemove(self.viaIndex) end
		end)
		viaBadges[n] = b
	end
	b:Show()
	return b
end

-- a faint handle in the middle of a line piece: drag it to bend the line there
local function handle(n)
	local C = QL.Theme.HUD
	local h = handles[n]
	if not h then
		h = CreateFrame("Button", nil, overlay)
		h:SetSize(16, 16)
		h.ring = h:CreateTexture(nil, "ARTWORK")
		h.ring:SetTexture(MEDIA .. "ring")
		h.ring:SetAllPoints()
		h.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		h.ring:SetAlpha(0.55)
		h:SetScript("OnEnter", function(self) self.ring:SetAlpha(1) end)
		h:SetScript("OnLeave", function(self) self.ring:SetAlpha(0.55) end)
		h:SetScript("OnMouseDown", function(self, button)
			if button == "LeftButton" and QL.DetourHandleDown then QL.DetourHandleDown(self.at) end
		end)
		handles[n] = h
	end
	h:Show()
	return h
end

local function hideAll()
	for _, b in ipairs(viaBadges) do b:Hide() end
	for _, h in ipairs(handles) do h:Hide() end
	for _, pool in ipairs({ glows, cores, dots, badges, sdots, sarrows, mlines, marrows, mouts, odots }) do
		for _, o in ipairs(pool) do o:Hide() end
	end
	for k in pairs(used) do used[k] = 0 end
	segments = {}
	wpoly = nil
	if overlay and overlay.player then overlay.player:Hide(); overlay.playerRing:Hide() end
	if overlay and overlay.pinDisc then overlay.pinDisc:Hide(); overlay.pinRing:Hide() end
	if overlay and overlay.focus then overlay.focus:Hide() end
	if caption then caption:Hide(); caption.bg:Hide() end
end

-- The next leg in the accent, the legs after it in violet fading (or your own colour).
local function legColor(k) return QL.RouteLineColor(k) end

-- The way mark (Waypoint.lua): a pink line from you to the spot that was Ctrl/Alt-clicked, drawn whatever
-- the route setting says and beside any route (it is not part of one).
local WAY_COLOR = { 1, 0.4, 0.78 } -- hot pink: apart from the route's teal/violet and the quest marks' gold
QL.WAY_COLOR = WAY_COLOR -- the map key (ZoneMap.lua) shows the same colour
local function drawWaypoint(mapID, w, h, zoom, pinOnly)
	local wpts = QL.WaypointPoints and QL.WaypointPoints(mapID, w, h)
	if not wpts then return end
	if wpts.player and not pinOnly then
		local prev = wpts.player
		for _, p in ipairs(wpts.road or { wpts.pin }) do
			segment(prev[1], prev[2], p[1], p[2], WAY_COLOR, 1, zoom, true)
			prev = p
		end
		if wpts.road then segment(prev[1], prev[2], wpts.pin[1], wpts.pin[2], WAY_COLOR, 1, zoom, true) end
		local p = overlay.player
		p:SetSize(12 / zoom, 12 / zoom)
		p:ClearAllPoints()
		p:SetPoint("CENTER", overlay, "TOPLEFT", wpts.player[1], wpts.player[2])
		p:SetVertexColor(QL.Theme.HUD.accent[1], QL.Theme.HUD.accent[2], QL.Theme.HUD.accent[3], 1)
		p:Show()
	end
	if not overlay.pinDisc then
		overlay.pinDisc = overlay:CreateTexture(nil, "OVERLAY", nil, 2)
		overlay.pinDisc:SetTexture(MEDIA .. "disc")
		overlay.pinRing = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
		overlay.pinRing:SetTexture(MEDIA .. "ring")
	end
	for _, t in ipairs({ overlay.pinDisc, overlay.pinRing }) do
		t:ClearAllPoints()
		t:SetPoint("CENTER", overlay, "TOPLEFT", wpts.pin[1], wpts.pin[2])
	end
	overlay.pinDisc:SetSize(9 / zoom, 9 / zoom)
	overlay.pinDisc:SetVertexColor(WAY_COLOR[1], WAY_COLOR[2], WAY_COLOR[3], 1)
	overlay.pinRing:SetSize(20 / zoom, 20 / zoom)
	overlay.pinRing:SetVertexColor(WAY_COLOR[1], WAY_COLOR[2], WAY_COLOR[3], 1)
	overlay.pinDisc:Show(); overlay.pinRing:Show()
end

-- "Show on map" from the Quests page (Waypoint.lua QL.MapFocus): a disc, a ring that pulses outwards and
-- the quest's name; no line, the arrow is not involved. Test hook QL.mapFocusDrawn.
local function drawFocus(mapID, w, h, zoom)
	QL.mapFocusDrawn = nil
	local fc = QL.MapFocus and QL.MapFocus()
	if not fc then return end
	local x, y = QL.ProjectToMap(fc.map, fc.x, fc.y, mapID)
	if not x then return end
	local C = QL.Theme.HUD
	local f = overlay.focus
	if not f then
		f = CreateFrame("Frame", nil, overlay)
		f:SetSize(1, 1)
		f.disc = f:CreateTexture(nil, "OVERLAY", nil, 4)
		f.disc:SetTexture(MEDIA .. "disc")
		f.disc:SetPoint("CENTER")
		f.ring = f:CreateTexture(nil, "OVERLAY", nil, 5)
		f.ring:SetTexture(MEDIA .. "ring")
		f.ring:SetPoint("CENTER")
		f.wave = f:CreateTexture(nil, "OVERLAY", nil, 3)
		f.wave:SetTexture(MEDIA .. "ring")
		f.wave:SetPoint("CENTER")
		f.label = QL.Theme.Text(f, 13, C.text, nil, true)
		f.label:SetPoint("BOTTOM", f, "CENTER", 0, 18)
		f.t = 0
		f:SetScript("OnUpdate", function(self, el)
			if not (QL.MapFocus and QL.MapFocus()) then self:Hide(); return end
			self.t = (self.t + (el or 0)) % 1.4
			local k = self.t / 1.4
			local s = 22 + 40 * k
			self.wave:SetSize(s, s)
			self.wave:SetAlpha(0.9 * (1 - k))
		end)
		overlay.focus = f
	end
	-- the frame is scaled 1/zoom (as the badges), so its sizes stay the same on screen while zooming
	f:SetScale(1 / zoom)
	place(f, x * w, -y * h)
	f:SetFrameLevel(overlay:GetFrameLevel() + 30)
	f.disc:SetSize(11, 11)
	f.ring:SetSize(24, 24)
	for _, t in ipairs({ f.disc, f.ring, f.wave }) do t:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1) end
	f.label:SetText(fc.title or "")
	f:Show()
	QL.mapFocusDrawn = { x = x, y = y, title = fc.title }
end

-- The caption at the bottom of the map
local function setCaption(info, first, editingDetour, vias)
	local C = QL.Theme.HUD
	local text
	if info and info.custom then
		text = QL.Theme.Hex(C.accent) .. "QuestLineage|r  ·  " .. info.name
		if info.following then text = text .. "  ·  " .. L("Stop %d/%d"):format(info.index, info.total) end
		if info.length and info.length > 0 and QL.DistanceTextYards then text = text .. "  ·  " .. L("about %s in all"):format(QL.DistanceTextYards(info.length)) end
		if info.editing then text = text .. "  ·  " .. L("Shift+click: add a stop") end
	elseif info then
		text = QL.Theme.Hex(C.accent) .. "QuestLineage|r  ·  " .. L("Route %d/%d"):format(info.index, info.total) .. "  ·  " .. QL.QuestTitle(info.next)
		if info.length and info.length > 0 then text = text .. "  ·  " .. L("about %s in all"):format(QL.DistanceTextYards(info.length)) end
	elseif first then
		text = QL.Theme.Hex(C.accent) .. "QuestLineage|r  ·  " .. (first.title or QL.QuestTitle(first.id))
	end
	local d = first and not first.title and first.id and QL.DistanceText and QL.DistanceText(first.id)
	if d and text then text = text .. "  ·  " .. d end
	if editingDetour then
		text = QL.Theme.Hex(C.accent) .. "QuestLineage|r  ·  " .. L("Detour") .. "  ·  " .. L("%d points"):format(vias and #vias or 0) .. "  ·  " .. L("Shift+click: add a point · drag the line: bend it")
	end
	if caption and text then
		caption:SetText(text)
		caption.bg:SetWidth((caption:GetStringWidth() or 200) + 28)
		caption:Show(); caption.bg:Show()
	end
end

-- One leg on the world map: the line from you to the next point (QL.RouteLeg), its one badge, you.
local function drawLegWorld(leg, mapID, w, h, mode)
	local zoom = canvasScale()
	local C = QL.Theme.HUD
	local style, lw = QL.RouteLineLook()
	-- the line, in canvas units (y down as negative offsets from the top left)
	local poly = {}
	if leg.pts then
		for _, p in ipairs(leg.pts) do
			local x, y = QL.WorldToMap(leg.c, p[1], p[2], mapID)
			if x then poly[#poly + 1] = { x * w, -y * h, guess = p.guess } end
		end
	end
	local drawnLine = false
	if mode == "line" and #poly >= 2 then
		poly = G.Merge(poly, G.LINE_MIN / zoom)
		local c, alpha = legColor(1)
		local o = QL.RouteLineOpts()
		alpha = alpha * o.worldAlpha
		local moving = o.animate and QL.RouteLineMoves(style)
		if moving or (o.animate and style == "glow") then
			wpoly = { pts = poly, c = c, alpha = alpha, len = G.Length(poly), opts = o }
		end
		if not moving then drawPieces(G.Pieces(poly, style, lw / zoom, 0, 0, o), c, alpha, false) end
		drawnLine = true
	end
	QL.worldLegDrawn = { source = leg.source, points = #poly, line = drawnLine }
	-- the point's badge, where this map shows it (the way mark has its own pin)
	local s = leg.stop
	local bx, by = QL.ProjectToMap(s.spot.map, s.spot.x, s.spot.y, mapID)
	if bx and not leg.waypoint then
		local b = badge()
		b:SetScale(1 / zoom)
		b:SetFrameLevel(overlay:GetFrameLevel() + 20)
		place(b, bx * w, -by * h)
		b.questId = s.id
		b.title = s.title
		b.pathIndex = s.custom and s.n or nil
		b.num:SetText(tostring(s.n or ""))
		if s.custom or not s.id then b.icon:Hide(); b.chip:Hide(); b.chipNum:Hide(); b.num:Show()
		else stopFace(b, s.id, leg.info and s.n or nil, 18) end
		b.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		b.halo:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		b.halo:Show()
		b.pulse = true
		b:SetAlpha(1)
	end
	-- you
	local pc, pwx, pwy = leg.c, leg.pts and leg.pts[1] and leg.pts[1][1], leg.pts and leg.pts[1] and leg.pts[1][2]
	local px, py
	if pc and pwx then px, py = QL.WorldToMap(pc, pwx, pwy, mapID) end
	if px then
		local p = overlay.player
		p:SetSize(12 / zoom, 12 / zoom)
		p:ClearAllPoints()
		p:SetPoint("CENTER", overlay, "TOPLEFT", px * w, -py * h)
		p:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		p:Show()
		local r = overlay.playerRing
		r:SetSize(18 / zoom, 18 / zoom)
		r:ClearAllPoints()
		r:SetPoint("CENTER", overlay, "TOPLEFT", px * w, -py * h)
		r:Show()
	end
	setCaption(leg.info, s, false, nil)
end

function QL.RefreshMapRoute()
	if not overlay then return end
	hideAll()
	local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local w, h = overlay:GetWidth() or 0, overlay:GetHeight() or 0
	if not mapID or w <= 0 or h <= 0 then return end
	local mode = QL.RouteDisplay("world")
	-- the way mark: drawn as the leg (in the route line's look, along the walking path) while the line
	-- shows; on its own pink line otherwise
	local wayLeg = mode and QL.RouteLeg and QL.RouteLeg()
	drawWaypoint(mapID, w, h, canvasScale(), wayLeg and wayLeg.waypoint)
	drawFocus(mapID, w, h, canvasScale())
	-- editing your own route or a detour needs its line, whatever the setting
	local editingRoute = (QL.DetourEditing and QL.DetourEditing()) or (QL.PathStops and select(2, QL.PathStops()) and select(2, QL.PathStops()).editing)
	if editingRoute then mode = "line" end
	if not mode then return end
	-- one leg, from you to the next point (your own route looked at or edited, and a detour being
	-- edited, still draw every stop below)
	if not editingRoute then
		local leg = QL.RouteLeg()
		if leg then drawLegWorld(leg, mapID, w, h, mode); return end
	end
	local pts = QL.MapRoutePoints(mapID, w, h)
	if #pts.stops == 0 then return end
	local zoom = canvasScale()
	local C = QL.Theme.HUD

	-- the path: you -> stop 1 -> stop 2 ... (not drawn with icons only)
	local prev = pts.player
	local editingDetour = QL.DetourEditing and QL.DetourEditing()
	local piece = 0
	local iconsOnly = mode == "icons"
	for k, s in ipairs(iconsOnly and {} or pts.stops) do
		if pts.roads and pts.roads[k] and not (k == 1 and pts.vias and #pts.vias > 0) then
			for _, p in ipairs(pts.roads[k]) do
				if prev then
					local c, alpha = legColor(k)
					segment(prev[1], prev[2], p[1], p[2], c, alpha, zoom, k == 1)
				end
				prev = p
			end
		end
		if k == 1 and pts.vias then
			-- the first leg bends through the detour's points
			for vn, v in ipairs(pts.vias) do
				if prev then
					local c, alpha = legColor(1)
					segment(prev[1], prev[2], v[1], v[2], c, alpha, zoom, true)
					piece = piece + 1
					if editingDetour then
						local hd = handle(piece)
						hd:SetScale(1 / zoom)
						hd:SetFrameLevel(overlay:GetFrameLevel() + 12)
						hd.at = (pts.vias[vn - 1] and pts.vias[vn - 1].i or (v.i - 1)) + 1
						place(hd, (prev[1] + v[1]) / 2, (prev[2] + v[2]) / 2)
					end
				end
				local b = viaBadge(vn)
				b:SetScale(1 / zoom)
				b:SetFrameLevel(overlay:GetFrameLevel() + 14)
				b.viaIndex = v.i
				b:EnableMouse(editingDetour and true or false)
				place(b, v[1], v[2])
				prev = v
			end
		end
		if prev then
			local c, alpha = legColor(k)
			segment(prev[1], prev[2], s[1], s[2], c, alpha, zoom, k == 1)
			if k == 1 and editingDetour then
				piece = piece + 1
				local hd = handle(piece)
				hd:SetScale(1 / zoom)
				hd:SetFrameLevel(overlay:GetFrameLevel() + 12)
				local last = pts.vias and pts.vias[#pts.vias]
				hd.at = (last and last.i or 0) + 1
				place(hd, (prev[1] + s[1]) / 2, (prev[2] + s[2]) / 2)
			end
		end
		prev = s
	end

	-- stop badges, the next one first and pulsing
	for k, s in ipairs(pts.stops) do
		local b = badge()
		b:SetScale(1 / zoom)
		b:SetFrameLevel(overlay:GetFrameLevel() + 20 - math.min(k, 19))
		place(b, s[1], s[2])
		b.questId = s.id
		b.title = s.title
		b.pathIndex = s.custom and s.n or nil
		b.num:SetText(tostring(s.n))
		-- a quest stop shows what it asks (! pick up, ? hand in, swords/bag/hand/bubble), its number small
		if s.custom then b.icon:Hide(); b.chip:Hide(); b.chipNum:Hide(); b.num:Show()
		else stopFace(b, s.id, s.n, 18) end
		-- the next stop leads (accent, pulsing); a route only looked at or edited has no "next"
		local lead = k == 1 and not (pts.info and pts.info.custom and not pts.info.following)
		local c = lead and C.accent or C.accent2
		b.ring:SetVertexColor(c[1], c[2], c[3], 1)
		b.halo:SetVertexColor(c[1], c[2], c[3], 1)
		b.halo:SetShown(lead)
		b.pulse = lead
		-- icons only: the stop you go to stands out, the later ones small and faint
		if iconsOnly and not lead then
			b:SetScale(0.75 / zoom)
			b:SetAlpha(0.65)
		else
			b:SetAlpha(1)
		end
	end

	-- you
	if pts.player then
		local p = overlay.player
		p:SetSize(12 / zoom, 12 / zoom)
		p:ClearAllPoints()
		p:SetPoint("CENTER", overlay, "TOPLEFT", pts.player[1], pts.player[2])
		p:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		p:Show()
		local r = overlay.playerRing
		r:SetSize(18 / zoom, 18 / zoom)
		r:ClearAllPoints()
		r:SetPoint("CENTER", overlay, "TOPLEFT", pts.player[1], pts.player[2])
		r:Show()
	end

	-- caption
	setCaption(pts.info, pts.stops[1], editingDetour, pts.vias)
end

-- Flowing lights and the pulse: every frame, from the segments drawn last.
local function animate(elapsed)
	clock = clock + (elapsed or 0)
	used.dot, used.mline, used.marrow, used.mout = 0, 0, 0, 0
	for _, pool in ipairs({ dots, mlines, marrows, mouts }) do for _, o in ipairs(pool) do o:Hide() end end
	local zoom = canvasScale()
	local style, w = QL.RouteLineLook()
	-- the one leg: its pattern moves along it, or lights flow along it (glow)
	if wpoly and wpoly.len and wpoly.len > 1 then
		if QL.RouteLineMoves(style) then
			drawPieces(G.Pieces(wpoly.pts, style, w / zoom, clock * 22 * w / zoom, 0, wpoly.opts), wpoly.c, wpoly.alpha, true)
		elseif style == "glow" then
			local count = math.max(1, math.min(12, math.floor(wpoly.len / 70)))
			for j = 0, count - 1 do
				local f = ((clock * 55 / wpoly.len) + j / count) % 1
				local x, y = G.At(wpoly.pts, f * wpoly.len)
				local d = dot()
				d:SetSize(7 / zoom, 7 / zoom)
				d:SetVertexColor(wpoly.c[1], wpoly.c[2], wpoly.c[3], wpoly.alpha * (0.35 + 0.65 * math.sin(f * math.pi)))
				d:ClearAllPoints()
				d:SetPoint("CENTER", overlay, "TOPLEFT", x, y)
			end
		end
	end
	for _, s in ipairs(segments) do
		local x1, y1, x2, y2, len, c, alpha = s[1], s[2], s[3], s[4], s[5], s[6], s[7]
		if s.moving then
			-- dashes crawl, dots march, arrows move: the pattern shifts along the leg
			drawPieces(QL.RouteStrokePieces(x1, y1, x2, y2, style, w / zoom, clock * 22 * w / zoom), c, alpha, true)
		elseif len > 1 then
			local count = math.max(1, math.min(6, math.floor(len / 70)))
			for j = 0, count - 1 do
				local f = ((clock * 55 / len) + j / count) % 1
				local d = dot()
				d:SetSize(7 / zoom, 7 / zoom)
				d:SetVertexColor(c[1], c[2], c[3], alpha * (0.35 + 0.65 * math.sin(f * math.pi)))
				d:ClearAllPoints()
				d:SetPoint("CENTER", overlay, "TOPLEFT", x1 + (x2 - x1) * f, y1 + (y2 - y1) * f)
			end
		end
	end
	local wave = 0.5 + 0.5 * math.sin(clock * 4)
	for i = 1, used.badge do
		local b = badges[i]
		if b.pulse then
			b.halo:SetSize(52 + 16 * wave, 52 + 16 * wave)
			b.halo:SetAlpha(0.35 + 0.35 * wave)
		end
	end
end

local function ensureOverlay()
	if overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local T, C = QL.Theme, QL.Theme.HUD
	overlay = CreateFrame("Frame", nil, canvas)
	overlay:SetAllPoints(canvas)
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	overlay:SetFrameLevel((level and level.startLevel) or (canvas:GetFrameLevel() + 2100))
	if not overlay.CreateLine then QL.Debug("map route: no Line objects on this client"); overlay = nil; return end

	overlay.playerRing = overlay:CreateTexture(nil, "OVERLAY")
	overlay.playerRing:SetTexture(MEDIA .. "ring")
	overlay.playerRing:SetVertexColor(1, 1, 1, 0.9)
	overlay.player = overlay:CreateTexture(nil, "OVERLAY", nil, 1)
	overlay.player:SetTexture(MEDIA .. "disc")

	-- caption: on the map frame itself, so it keeps its size and place while you zoom
	local holder = WorldMapFrame.ScrollContainer or WorldMapFrame
	caption = T.Text(holder, 13, C.text, "OVERLAY", false)
	caption:SetPoint("BOTTOM", holder, "BOTTOM", 0, 14)
	caption:SetJustifyH("CENTER")
	caption:SetShadowOffset(1, -1)
	caption.bg = holder:CreateTexture(nil, "ARTWORK")
	caption.bg:SetTexture(T.WHITE)
	caption.bg:SetVertexColor(QL.Theme.PanelA(0.82))
	caption.bg:SetHeight(26)
	caption.bg:SetPoint("CENTER", caption, "CENTER")

	overlay:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since >= REFRESH then
			since = 0
			local ok, err = pcall(QL.RefreshMapRoute)
			if not ok then QL.Debug("map route: " .. tostring(err)) end
		end
		local ok, err = pcall(animate, elapsed)
		if not ok then QL.Debug("map route animate: " .. tostring(err)) end
	end)
	overlay:SetScript("OnSizeChanged", function() pcall(QL.RefreshMapRoute) end)
	if WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnHide", function() if caption then caption:Hide(); caption.bg:Hide() end end)
	end
	if hooksecurefunc and WorldMapFrame.SetMapID then
		hooksecurefunc(WorldMapFrame, "SetMapID", function() pcall(QL.RefreshMapRoute) end)
	end
	pcall(QL.RefreshMapRoute)
end
QL.EnsureMapRoute = ensureOverlay

local function hook()
	if not WorldMapFrame or QL.mapRouteHooked then return end
	QL.mapRouteHooked = true
	WorldMapFrame:HookScript("OnShow", function()
		local ok, err = pcall(ensureOverlay)
		if not ok then QL.Debug("map route: " .. tostring(err)) end
		pcall(QL.RefreshMapRoute)
	end)
	if WorldMapFrame:IsShown() then pcall(ensureOverlay) end
end

QL.Event("PLAYER_LOGIN", function() pcall(hook) end)
-- the world map may load later on some clients
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hook) end end)
for _, m in ipairs({ "ROUTE_CHANGED", "ARROW_CHANGED", "SETTING_CHANGED", "PATH_CHANGED", "WAYPOINT_CHANGED", "WALK_PATH_READY" }) do
	QL.On(m, function() if overlay then pcall(QL.RefreshMapRoute) end end)
end

-- On the minimap --------------------------------------------------------------------------------------
-- The same route on the minimap (QL.RouteDisplay("minimap"): the line, icons only, or nothing): while a quest route runs or your own route is
-- followed, edited or looked at (QL.MapRouteStops with route info; the arrow's quest alone is left
-- to the arrow). From you through the detour's stop-over points and every stop: the next leg in the
-- accent with lights flowing along it, later legs violet and fading; each leg clipped to the rim
-- (QL.ClipToCircle); small numbered badges on the stops inside the rim, the next stop waiting on the
-- rim when it is further away. Positions as the corpse path does it: yards from you through
-- QL.MinimapOffset (rotating minimap included), the rim = QL.MinimapYards().
--   QL.MinimapRoutePoints(half) -> { { x, y, n, id, title, next, via }, ... } (offsets from the
--   minimap's centre in pixels, y up) or nil;  test hook QL.minimapRouteDrawn

local mmr = { glows = {}, cores = {}, dots = {}, badges = {}, pdots = {}, arrows = {}, odots = {} }
local MM_DOT_GAP, MM_DOT_SPEED = 12, 20

local function worldSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

function QL.MinimapRoutePoints(half)
	local mode = QL.RouteDisplay("minimap")
	if not mode then return nil end
	local stops, info = QL.MapRouteStops()
	if #stops == 0 then return nil end
	-- no route: the arrow's own target (its quest, or the next step on the way there); the way to
	-- your corpse has its own line (Corpse.lua)
	local single = not info
	if single then
		local t = QL.ArrowTarget and QL.ArrowTarget()
		if t and t.corpse then return nil end
	end
	local map, px, py = QL.PlayerPosition()
	if not map or not px then return nil end
	local w, h = worldSize(map)
	if not w then return nil end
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
	local out = {}
	local hasDetour = false
	-- a detour bends the first leg (only a quest route's first stop or the followed stop has one)
	if mode == "line" and QL.DetourVias and not (info and info.editing) then
		for _, v in ipairs(QL.DetourVias(stops[1].spot)) do
			local x, y = offset(v)
			if x then out[#out + 1] = { x = x, y = y, via = true }; hasDetour = true end
		end
	end
	local previous = { map = map, x = px, y = py }
	for i, s in ipairs(stops) do
		local x, y = offset(s.spot)
		if x then
			if mode == "line" and previous and QL.MapRoadPath and not (info and info.custom) and not (i == 1 and (hasDetour or (QL.DetourEditing and QL.DetourEditing()))) then
				local ok, road = pcall(QL.MapRoadPath, previous, s.spot, map)
				if ok and road then
					-- Endpoints are already represented by the player and the numbered stop.
					for j = 2, #road - 1 do
						local rx, ry = offset({ map = map, x = road[j].x, y = road[j].y })
						if rx then out[#out + 1] = { x = rx, y = ry, road = true } end
					end
				end
			end
			out[#out + 1] = { x = x, y = y, n = s.n, id = s.id, title = s.title, next = (i == 1), single = single }
			previous = s.spot
		else
			previous = nil
		end
	end
	return out
end

local function mmLine(list, i, layer, sub)
	local l = list[i]
	if not l then
		l = mmr.frame:CreateLine(nil, layer, nil, sub)
		list[i] = l
	end
	return l
end

local function mmBadge(i)
	local b = mmr.badges[i]
	if b then return b end
	local T, C = QL.Theme, QL.Theme.HUD
	b = CreateFrame("Frame", nil, mmr.frame)
	b:SetSize(14, 14)
	b.disc = b:CreateTexture(nil, "ARTWORK")
	b.disc:SetTexture(MEDIA .. "disc")
	b.disc:SetAllPoints()
	b.disc:SetVertexColor(QL.Theme.PanelA(0.95))
	b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetAllPoints()
	b.pulse = b:CreateTexture(nil, "BACKGROUND")
	b.pulse:SetTexture(MEDIA .. "ring")
	b.pulse:SetPoint("CENTER")
	b.num = T.Text(b, 9, C.text, nil, true)
	b.num:SetPoint("CENTER", 0, 0)
	b.num:SetJustifyH("CENTER")
	b.icon = b:CreateTexture(nil, "OVERLAY", nil, 1)
	b.icon:SetPoint("CENTER", 0, 0)
	b.icon:Hide()
	b.chip = b:CreateTexture(nil, "OVERLAY", nil, 2)
	b.chip:SetTexture(MEDIA .. "disc")
	b.chip:SetSize(9, 9)
	b.chip:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
	b.chip:SetVertexColor(0.05, 0.05, 0.06, 0.95)
	b.chip:Hide()
	b.chipNum = T.Text(b, 7, C.text, "OVERLAY", true)
	b.chipNum:SetPoint("CENTER", b.chip, "CENTER", 0, 0)
	b.chipNum:Hide()
	mmr.badges[i] = b
	return b
end

local function mmHide()
	for _, l in ipairs(mmr.glows) do l:Hide() end
	for _, l in ipairs(mmr.cores) do l:Hide() end
	for _, d in ipairs(mmr.dots) do d:Hide() end
	for _, b in ipairs(mmr.badges) do b:Hide() end
	for _, d in ipairs(mmr.pdots) do d:Hide() end
	for _, d in ipairs(mmr.odots) do d:Hide() end
	for _, a in ipairs(mmr.arrows) do a:Hide() end
	QL.minimapRouteDrawn = nil
end

local function drawMinimapRoute()
	if not mmr.frame then return end
	mmHide()
	if not Minimap:IsVisible() then return end
	local half = (Minimap:GetWidth() or 140) / 2
	local pts = QL.MinimapRoutePoints(half)
	if not pts or #pts == 0 then return end
	local C = QL.Theme.HUD
	local edge = half * 0.94
	local drawn = { legs = 0, badges = 0, onRim = false }
	local ax, ay = 0, 0
	local legNo, dotN = 0, 0
	local passed = false -- the next stop has been reached in the list
	local clock = mmr.clock or 0
	local iconsOnly = QL.RouteDisplay("minimap") == "icons" -- the stops without the line
	local style, width = QL.RouteLineLook()
	local mmScale = width * 0.5 -- the minimap is small: half the world map's sizes
	local nGlow, nCore, nDot, nArrow = 0, 0, 0, 0
	local function mmTexture(list, i, file)
		local t = list[i]
		if not t then
			t = mmr.frame:CreateTexture(nil, "ARTWORK", nil, 2)
			t:SetTexture(MEDIA .. file)
			list[i] = t
		end
		return t
	end
	for i, p in ipairs(pts) do
		-- the leg from the previous point; stop at the first point after a stop beyond the rim
		legNo = legNo + 1
		local sx, sy, ex, ey = QL.ClipToCircle(ax, ay, p.x, p.y, edge)
		if sx and not iconsOnly then
			-- the way to the next stop (with its stop-over points) is the first leg
			local first = not passed
			local c, fade = QL.RouteLineColor(first and 1 or (legNo + 1))
			if not first then fade = math.max(0.3, 1 - (legNo - 1) * 0.15) end
			-- the leg in the chosen style; the next leg's pattern moves (dashes, dots, arrows)
			local phase = (first and QL.RouteLineMoves(style)) and (clock * 14 * mmScale) or 0
			for _, pc in ipairs(QL.RouteStrokePieces(sx, sy, ex, ey, style, mmScale, phase)) do
				if pc.kind == "line" then
					local l
					if pc.glow then nGlow = nGlow + 1; l = mmLine(mmr.glows, nGlow, "BORDER")
					else nCore = nCore + 1; l = mmLine(mmr.cores, nCore, "ARTWORK") end
					l:SetThickness(math.max(1, pc.thick))
					l:SetColorTexture(c[1], c[2], c[3], pc.alpha * fade)
					l:SetStartPoint("CENTER", Minimap, pc.x1, pc.y1); l:SetEndPoint("CENTER", Minimap, pc.x2, pc.y2)
					l:Show()
				else
					local t
					if pc.kind == "dot" then nDot = nDot + 1; t = mmTexture(mmr.pdots, nDot, "disc")
					else
						nArrow = nArrow + 1; t = mmTexture(mmr.arrows, nArrow, "arrow")
						QL.RoutePieceTexture(t, pc)
					end
					local size = math.max(3, pc.size)
					t:SetSize(size, size)
					t:SetVertexColor(c[1], c[2], c[3], pc.alpha * fade)
					t:ClearAllPoints()
					t:SetPoint("CENTER", Minimap, "CENTER", pc.x, pc.y)
					t:Show()
				end
			end
			drawn.legs = drawn.legs + 1
			-- glowing: lights flowing along the legs to the next stop
			if first and style == "glow" then
				local len = math.sqrt((ex - sx) ^ 2 + (ey - sy) ^ 2)
				if len > MM_DOT_GAP then
					local ux, uy = (ex - sx) / len, (ey - sy) / len
					local t = (clock * MM_DOT_SPEED) % MM_DOT_GAP
					while t < len - 3 do
						dotN = dotN + 1
						local d = mmr.dots[dotN]
						if not d then
							d = mmr.frame:CreateTexture(nil, "ARTWORK", nil, 3)
							d:SetTexture(MEDIA .. "disc")
							d:SetSize(3, 3)
							mmr.dots[dotN] = d
						end
						d:ClearAllPoints()
						d:SetPoint("CENTER", Minimap, "CENTER", sx + ux * t, sy + uy * t)
						d:SetVertexColor(1, 1, 1, 0.4 + 0.5 * (t / len))
						d:Show()
						t = t + MM_DOT_GAP
					end
				end
			end
		end
		-- the stop's badge: inside the rim, or the next stop waiting on it
		if p.n then
			local dist = math.sqrt(p.x * p.x + p.y * p.y)
			local inside = dist <= edge
			if inside or p.next then
				local bx, by = p.x, p.y
				if not inside then bx, by = p.x / dist * edge, p.y / dist * edge; drawn.onRim = true end
				drawn.badges = drawn.badges + 1
				local b = mmBadge(drawn.badges)
				local c = p.next and C.accent or C.accent2
				b.ring:SetVertexColor(c[1], c[2], c[3], 1)
				b.num:SetText(p.single and "" or tostring(p.n)) -- one target: no number
				stopFace(b, p.id, not p.single and p.n or nil, 11)
				b:SetAlpha(inside and 1 or 0.8)
				-- icons only: the next stop as always, the later ones small and faint
				local small = iconsOnly and not p.next
				b:SetSize(small and 10 or 14, small and 10 or 14)
				if small then b:SetAlpha(0.6) end
				b:ClearAllPoints()
				b:SetPoint("CENTER", Minimap, "CENTER", bx, by)
				if p.next then
					local f = (clock * 0.8) % 1
					b.pulse:SetSize(14 + 14 * f, 14 + 14 * f)
					b.pulse:SetVertexColor(c[1], c[2], c[3], 0.8 * (1 - f))
					b.pulse:Show()
				else
					b.pulse:Hide()
				end
				b:SetFrameLevel(mmr.frame:GetFrameLevel() + (p.next and 5 or 2))
				b:Show()
			end
		end
		ax, ay = p.x, p.y
		if p.n then passed = true end
	end
	for k = dotN + 1, #mmr.dots do mmr.dots[k]:Hide() end
	QL.minimapRouteDrawn = drawn
end
-- The minimap's view: its radius in yards (the client's own, else the zoom tables), whether it turns with
-- you and how far, and whether it is square (a minimap addon's shape).
function QL.MinimapView()
	local radius
	if C_Minimap and C_Minimap.GetViewRadius then
		local ok, r = pcall(C_Minimap.GetViewRadius)
		if ok and type(r) == "number" and r > 0 and not (issecretvalue and issecretvalue(r)) then radius = r end
	end
	radius = radius or (QL.MinimapYards and QL.MinimapYards()) or 150
	local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
	if rotate and C_Minimap and C_Minimap.IsRotateMinimapIgnored then
		local ok, ignored = pcall(C_Minimap.IsRotateMinimapIgnored)
		if ok and ignored then rotate = false end
	end
	local facing = rotate and GetPlayerFacing and GetPlayerFacing() or nil
	if facing ~= nil and issecretvalue and issecretvalue(facing) then facing = nil end
	local square = GetMinimapShape and GetMinimapShape() == "SQUARE" or false
	return radius, facing, square
end

-- One leg on the minimap: the line from you to the next point (QL.RouteLeg) projected on the minimap's
-- face, cut at its rim (round or square) a line's width inside, kept clear of the player's arrow in the
-- middle, the pattern running on across bends and cuts; the point's badge inside the rim, or waiting on it.
local function drawMinimapLeg(leg)
	mmHide()
	if not Minimap:IsVisible() then return end
	local mode = QL.RouteDisplay("minimap")
	if not mode then return end
	local half = (Minimap:GetWidth() or 140) / 2
	local radius, facing, square = QL.MinimapView()
	local cosF, sinF = 1, 0
	if facing then cosF, sinF = math.cos(facing), math.sin(facing) end
	-- you, as of now (the leg is kept for a moment; the minimap moves every frame)
	local inst, wx, wy = QL.LegPlayer()
	if inst == nil or inst ~= leg.c then QL.minimapRouteDrawn = { legs = 0, badges = 0, onRim = false, source = leg.source }; return end
	local style, width = QL.RouteLineLook()
	local o = QL.RouteLineOpts()
	local mmScale = width * 0.5 * o.minimapSize
	local C = QL.Theme.HUD
	local clock = mmr.clock or 0
	local drawn = { legs = 0, badges = 0, onRim = false, source = leg.source, runs = 0 }
	local function face(x, y) return G.Project(x, y, wx, wy, radius, cosF, sinF) end
	if mode == "line" and leg.pts and #leg.pts >= 2 then
		local inset = 1 - (6 * mmScale + 2) / half
		local runs, run = {}, nil
		local along = 0 -- pixels along the whole line, so every cut keeps one pattern
		local ax, ay = 0, 0 -- you are the middle
		for i = 2, #leg.pts do
			local p = leg.pts[i]
			local bx, by = face(p[1], p[2])
			local t0, t1
			if square then t0, t1 = G.ClipSquare(ax, ay, bx, by, inset) else t0, t1 = G.ClipCircle(ax, ay, bx, by, inset) end
			local segLen = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) * half
			if t0 then
				local x1, y1 = (ax + (bx - ax) * t0) * half, (ay + (by - ay) * t0) * half
				local x2, y2 = (ax + (bx - ax) * t1) * half, (ay + (by - ay) * t1) * half
				for _, piece in ipairs(G.Outside(x1, y1, x2, y2, G.PLAYER_GAP)) do
					local sx, sy, ex, ey = piece[1], piece[2], piece[3], piece[4]
					local startAt = along + math.sqrt((sx - ax * half) ^ 2 + (sy - ay * half) ^ 2)
					if not run or math.abs(run[#run][1] - sx) > 0.01 or math.abs(run[#run][2] - sy) > 0.01 then
						run = { { sx, sy }, s0 = startAt }
						runs[#runs + 1] = run
					end
					run[#run + 1] = { ex, ey, guess = p.guess }
				end
				if t1 < 1 then run = nil end
			else
				run = nil
			end
			along = along + segLen
			ax, ay = bx, by
		end
		local c0, alpha = legColor(1)
		alpha = alpha * o.minimapAlpha
		local phase = (o.animate and QL.RouteLineMoves(style)) and (clock * 14 * mmScale) or 0
		local nGlow, nCore, nDot, nArrow, nODot = 0, 0, 0, 0, 0
		local function mmTexture(list, i, file, sub)
			local t = list[i]
			if not t then
				t = mmr.frame:CreateTexture(nil, "ARTWORK", nil, sub or 2)
				t:SetTexture(MEDIA .. file)
				list[i] = t
			end
			return t
		end
		for _, r in ipairs(runs) do
			local pts = G.Merge(r, 4)
			for _, pc in ipairs(G.Pieces(pts, style, mmScale, phase, r.s0, o)) do
				local c = pc.color or c0
				if pc.kind == "line" then
					local l
					if pc.glow or pc.outline then nGlow = nGlow + 1; l = mmLine(mmr.glows, nGlow, "BORDER")
					else nCore = nCore + 1; l = mmLine(mmr.cores, nCore, "ARTWORK") end
					l:SetThickness(math.max(1, pc.thick))
					l:SetColorTexture(c[1], c[2], c[3], pc.alpha * alpha)
					l:SetStartPoint("CENTER", Minimap, pc.x1, pc.y1); l:SetEndPoint("CENTER", Minimap, pc.x2, pc.y2)
					l:Show()
				else
					local t
					if pc.kind == "dot" and pc.outline then nODot = nODot + 1; t = mmTexture(mmr.odots, nODot, "disc", 1)
					elseif pc.kind == "dot" then nDot = nDot + 1; t = mmTexture(mmr.pdots, nDot, "disc")
					else
						nArrow = nArrow + 1; t = mmTexture(mmr.arrows, nArrow, "arrow")
						QL.RoutePieceTexture(t, pc)
					end
					local size = math.max(pc.joint and 1 or 3, pc.size)
					t:SetSize(size, size)
					t:SetVertexColor(c[1], c[2], c[3], pc.alpha * alpha)
					t:ClearAllPoints()
					t:SetPoint("CENTER", Minimap, "CENTER", pc.x, pc.y)
					t:Show()
				end
			end
			drawn.legs = drawn.legs + 1
		end
		drawn.runs = #runs
		-- glowing: lights flow along the line (not while the line stands still)
		if style == "glow" and o.animate then
			local dotN = 0
			for _, r in ipairs(runs) do
				local len = G.Length(r)
				if len > MM_DOT_GAP then
					local t = (clock * MM_DOT_SPEED) % MM_DOT_GAP
					while t < len - 3 do
						local x, y = G.At(r, t)
						dotN = dotN + 1
						local d = mmr.dots[dotN]
						if not d then
							d = mmr.frame:CreateTexture(nil, "ARTWORK", nil, 3)
							d:SetTexture(MEDIA .. "disc")
							d:SetSize(3, 3)
							mmr.dots[dotN] = d
						end
						d:ClearAllPoints()
						d:SetPoint("CENTER", Minimap, "CENTER", x, y)
						d:SetVertexColor(1, 1, 1, 0.4 + 0.5 * (t / len))
						d:Show()
						t = t + MM_DOT_GAP
					end
				end
			end
		end
	end
	-- the point's badge: inside the rim, or waiting on it (the way mark has its own pin, drawMinimapWay)
	if leg.target and not leg.waypoint then
		local fx, fy = face(leg.target[1], leg.target[2])
		local edge = 1 - 8 / half
		local reach = square and math.max(math.abs(fx), math.abs(fy)) or math.sqrt(fx * fx + fy * fy)
		local inside = reach <= edge
		if not inside and reach > 0 then fx, fy = fx / reach * edge, fy / reach * edge; drawn.onRim = true end
		drawn.badges = 1
		local b = mmBadge(1)
		local s = leg.stop
		b.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		b.num:SetText(leg.info and s.n and tostring(s.n) or "")
		if s.id and not s.custom then stopFace(b, s.id, leg.info and s.n or nil, 11) else b.icon:Hide(); b.chip:Hide(); b.chipNum:Hide(); b.num:Show() end
		b:SetSize(14, 14)
		b:SetAlpha(inside and 1 or 0.8)
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", fx * half, fy * half)
		local f = (clock * 0.8) % 1
		b.pulse:SetSize(14 + 14 * f, 14 + 14 * f)
		b.pulse:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.8 * (1 - f))
		b.pulse:Show()
		b:SetFrameLevel(mmr.frame:GetFrameLevel() + 5)
		b:Show()
	end
	QL.minimapRouteDrawn = drawn
end

QL.DrawMinimapRoute = function()
	local ok, err = pcall(function()
		local leg = mmr.frame and QL.RouteLeg()
		if leg then drawMinimapLeg(leg) else drawMinimapRoute() end
	end)
	if not ok then QL.Debug("minimap route: " .. tostring(err)) end
end

-- The way mark on the minimap (Waypoint.lua): a pink line from you along the road to the mark, clipped
-- to the rim; the mark itself inside the rim, or waiting on it when beyond. Always a plain line.
local way = { lines = {} }
local function drawMinimapWay()
	if not mmr.frame then return end
	for _, l in ipairs(way.lines) do l:Hide() end
	-- while the route line goes to the mark, only the pin is drawn here
	local leg = QL.RouteDisplay("minimap") and QL.RouteLeg and QL.RouteLeg()
	local pinOnly = leg and leg.waypoint
	if way.disc then way.disc:Hide(); way.ring:Hide() end
	QL.minimapWayDrawn = nil
	if not (QL.MinimapWaypointPoints and Minimap:IsVisible()) then return end
	local half = (Minimap:GetWidth() or 140) / 2
	local pts = QL.MinimapWaypointPoints(half)
	if not pts or #pts == 0 then return end
	local edge = half * 0.94
	local ax, ay, n = 0, 0, 0
	for _, p in ipairs(pts) do
		local sx, sy, ex, ey = QL.ClipToCircle(ax, ay, p.x, p.y, edge)
		if sx and not pinOnly then
			n = n + 1
			local l = way.lines[n]
			if not l then l = mmr.frame:CreateLine(nil, "ARTWORK", nil, 1); way.lines[n] = l end
			l:SetThickness(2)
			l:SetColorTexture(WAY_COLOR[1], WAY_COLOR[2], WAY_COLOR[3], 0.9)
			l:SetStartPoint("CENTER", Minimap, sx, sy); l:SetEndPoint("CENTER", Minimap, ex, ey)
			l:Show()
		end
		ax, ay = p.x, p.y
	end
	local pin = pts[#pts]
	local dist = math.sqrt(pin.x * pin.x + pin.y * pin.y)
	local bx, by = pin.x, pin.y
	local inside = dist <= edge
	if not inside then bx, by = pin.x / dist * edge, pin.y / dist * edge end
	if not way.disc then
		way.disc = mmr.frame:CreateTexture(nil, "ARTWORK", nil, 3)
		way.disc:SetTexture(MEDIA .. "disc")
		way.ring = mmr.frame:CreateTexture(nil, "ARTWORK", nil, 4)
		way.ring:SetTexture(MEDIA .. "ring")
	end
	for _, t in ipairs({ way.disc, way.ring }) do t:ClearAllPoints(); t:SetPoint("CENTER", Minimap, "CENTER", bx, by) end
	way.disc:SetSize(6, 6); way.ring:SetSize(13, 13)
	local a = inside and 1 or 0.8
	way.disc:SetVertexColor(WAY_COLOR[1], WAY_COLOR[2], WAY_COLOR[3], a)
	way.ring:SetVertexColor(WAY_COLOR[1], WAY_COLOR[2], WAY_COLOR[3], a)
	way.disc:Show(); way.ring:Show()
	QL.minimapWayDrawn = { lines = n, onRim = not inside }
end
QL.DrawMinimapWay = function() local ok, err = pcall(drawMinimapWay); if not ok then QL.Debug("minimap way: " .. tostring(err)) end end

QL.Event("PLAYER_LOGIN", function()
	if not (Minimap and CreateFrame) then return end
	local f = CreateFrame("Frame", nil, Minimap)
	f:SetAllPoints(Minimap)
	f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
	if not f.CreateLine then QL.Debug("minimap route: no Line objects on this client"); return end
	mmr.frame = f
	local since = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		mmr.clock = (mmr.clock or 0) + elapsed
		since = since + elapsed
		if since < 0.033 then return end
		since = 0
		QL.DrawMinimapRoute()
		QL.DrawMinimapWay()
	end)
end)

-- /ql line: why the way is (not) drawn: the setting, what each map draws, what there is to draw,
-- what the minimap drew last and the last error the drawing caught.
function QL.RouteLineDebug()
	local chat = QL.Chat or print
	local db = QL.DB()
	local style, w = QL.RouteLineLook()
	chat(("setting routeShow = %s · world map: %s · minimap: %s · style %s at %d%% · colour %s"):format(
		tostring(db.routeShow), tostring(QL.RouteDisplay("world")), tostring(QL.RouteDisplay("minimap")),
		style, math.floor(w * 100 + 0.5), tostring(db.routeLineColorMode or "theme")))
	local stops, info = QL.MapRouteStops()
	chat(("route running: %s · arrow target: %s · stops to draw: %d"):format(
		tostring(QL.RouteActive and QL.RouteActive() or false), tostring(QL.ArrowTarget and QL.ArrowTarget() ~= nil), #stops))
	local s1 = stops[1]
	local map, px, py = QL.PlayerPosition()
	if s1 and s1.spot then
		local x, y
		if map then x, y = QL.ProjectToMap(s1.spot.map, s1.spot.x, s1.spot.y, map) end
		chat(("first stop: map %s at %.3f, %.3f · on your map (%s): %s"):format(tostring(s1.spot.map), s1.spot.x or 0, s1.spot.y or 0,
			tostring(map), x and ("%.3f, %.3f"):format(x, y) or "not projected"))
	end
	chat(("files: RouteGeom %s · WalkPath %s (missing = the game was not restarted after the update)"):format(
		tostring(QL.RouteGeom ~= nil), tostring(QL.WalkPathFor ~= nil)))
	if QL.ClearRouteLeg then QL.ClearRouteLeg() end
	local leg = QL.RouteLeg and QL.RouteLeg()
	if leg then
		chat(("drawing: ONE leg to the next point · source %s · %d points · walk state %s"):format(
			tostring(leg.source), leg.pts and #leg.pts or 0, tostring(leg.walkState)))
	else
		chat("drawing: every stop (your own route is being edited, or nothing to draw)")
	end
	if info and info.custom then
		chat(("your own route '%s' wins over the quest route (looked at / followed / edited); close the world map or the My route panel to leave it"):format(tostring(info.name)))
	end
	local half = Minimap and Minimap.GetWidth and ((Minimap:GetWidth() or 140) / 2) or 70
	local mm = QL.MinimapRoutePoints(half)
	local d = QL.minimapRouteDrawn
	chat(("minimap: layer %s · points %s · last drawn: %s legs, %s badges"):format(
		tostring(mmr.frame ~= nil), mm and tostring(#mm) or "none",
		d and tostring(d.legs) or "-", d and tostring(d.badges) or "-"))
	chat(("world map: layer %s · open %s"):format(tostring(overlay ~= nil),
		tostring(WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() or false)))
	local last
	for _, e in ipairs(QL.errors or {}) do
		if type(e) == "string" and (e:find("route", 1, true) or e:find("MapRoute", 1, true)) then last = e end
	end
	chat("last route error: " .. (last or "none"))
end
