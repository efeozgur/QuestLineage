-- Road graph routing over Mapzeroth's world-yard centre-lines.
local _, QL = ...
local cache = setmetatable({}, { __mode = 'k' })

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

-- There is no terrain collision data: only prefer an obvious, short direct
-- walk when following the mapped road would add a substantial detour.
-- How much longer than "worth it" the road is: above 1 the straight walk wins.
--  * a goal within 100 yd: the road may be at most 1.6x + 20 yd;
--  * a road that goes out of the way (a quest spot in open land, the nearest road running away from
--    it): the planner counts a yard off the road as 1.8 yards on it (QL.ROAD_OFFROAD), so a road
--    longer than that times the straight line (+ 60 yd) costs more than walking straight. Kept to
--    1000 yd, where a straight line is least likely to meet a cliff the data does not know.
local function directScore(sx, sy, goal, roadLength)
	local direct = distance({ x = sx, y = sy }, goal)
	local score = 0
	if direct <= 100 then score = math.max(score, roadLength / (direct * 1.6 + 20)) end
	if direct <= 1000 then score = math.max(score, roadLength / (direct * (QL.ROAD_OFFROAD or 1.8) + 60)) end
	return score
end

local function shorterDirect(sx, sy, goal, roadLength)
	return directScore(sx, sy, goal, roadLength) > 1
end

-- One decision per destination, shared by the arrow (QL.RoadNext) and the map lines
-- (QL.MapRoadPath), and kept while it is close: measured afresh every frame it flipped between the
-- road and the straight line near the threshold (the arrow swung, the map and the arrow disagreed).
-- It changes only when the other way is clearly better (15 % past the threshold).
local directMemo, directMemoSize = {}, 0
local function destinationKey(goal)
	return math.floor(goal.x / 5 + 0.5) .. ":" .. math.floor(goal.y / 5 + 0.5)
end
local function decideDirect(sx, sy, goal, roadLength)
	local key = destinationKey(goal)
	local score = directScore(sx, sy, goal, roadLength)
	local was = directMemo[key]
	local now
	if was == nil then now = score > 1
	elseif was then now = score > 0.85     -- going straight: back to the road only when it is clearly worth it
	else now = score > 1.15 end            -- on the road: straight only when clearly shorter
	if was == nil then
		directMemoSize = directMemoSize + 1
		if directMemoSize > 256 then directMemo, directMemoSize = {}, 1 end
	end
	directMemo[key] = now
	return now
end
QL.RoadDecideDirect = decideDirect
function QL.ResetRoadDecisions() directMemo, directMemoSize = {}, 0 end

local function graphFor(roads, continent)
	if not roads or not roads[continent] or #roads[continent] == 0 then return nil end
	local byContinent = cache[roads]
	if not byContinent then byContinent = {}; cache[roads] = byContinent end
	if byContinent[continent] then return byContinent[continent] end
	local graph, ids = { segments = {} }, {}
	local function node(x, y)
		local key = x .. ':' .. y
		if not ids[key] then
			graph[#graph + 1] = { x = x, y = y, edges = {} }
			ids[key] = #graph
		end
		return ids[key]
	end
	local cityFrom = roads[continent].cityFrom -- lines from here on are a capital's streets (MergeCityRoads)
	for li, line in ipairs(roads[continent]) do
		local prev
		local city = cityFrom and li >= cityFrom
		for i = 1, #line - 1, 2 do
			local id = node(line[i], line[i + 1])
			if city then graph[id].city = true end
			if prev and prev ~= id then
				local cost = distance(graph[prev], graph[id])
				graph[prev].edges[#graph[prev].edges + 1] = { id, cost }
				graph[id].edges[#graph[id].edges + 1] = { prev, cost }
				graph.segments[#graph.segments + 1] = { prev, id, cost }
			end
			prev = id
		end
	end
	QL.LinkRoadPieces(graph)
	QL.MarkRoadNetworks(graph)
	byContinent[continent] = graph
	return graph
end

-- The road data comes in pieces that do not share a point (a road whose texture was not picked up, a
-- town's tangle, a bridge that is a model): a search could never get from one piece to the next and the
-- route fell back to a straight line. Join them over open ground: from each dead end, the nearest vertex
-- of every other piece within HOP yards, at most HOPS_PER_PAIR links between two pieces. A link costs
-- OFFROAD times its length, so the search only crosses open ground where the road does not serve.
-- (The same idea as Mapzeroth's RoadNet hops; no terrain or water data here, so a link may cross a slope.)
local HOP, HOPS_PER_PAIR, OFFROAD = 400, 3, 1.8
QL.ROAD_OFFROAD = OFFROAD

function QL.LinkRoadPieces(graph)
	local n = #graph
	if n == 0 then return 0 end
	local piece, count = {}, 0
	for i = 1, n do
		if not piece[i] then
			count = count + 1
			piece[i] = count
			local stack = { i }
			while #stack > 0 do
				local u = table.remove(stack)
				for _, e in ipairs(graph[u].edges) do
					if not piece[e[1]] then piece[e[1]] = count; stack[#stack + 1] = e[1] end
				end
			end
		end
	end
	graph.pieces = count
	if count < 2 then return 0 end
	local cells = {}
	local function cellKey(cx, cy) return cx .. ':' .. cy end
	for i = 1, n do
		local k = cellKey(math.floor(graph[i].x / HOP), math.floor(graph[i].y / HOP))
		cells[k] = cells[k] or {}
		cells[k][#cells[k] + 1] = i
	end
	local candidates = {} -- "pieceA:pieceB" -> { {d, i, j}, ... }
	for i = 1, n do
		if #graph[i].edges == 1 and not graph[i].city then
			local a = graph[i]
			local cx, cy = math.floor(a.x / HOP), math.floor(a.y / HOP)
			local nearestOf = {}
			for dx = -1, 1 do
				for dy = -1, 1 do
					for _, j in ipairs(cells[cellKey(cx + dx, cy + dy)] or {}) do
						if piece[j] ~= piece[i] and not graph[j].city then
							local d = distance(a, graph[j])
							local was = nearestOf[piece[j]]
							if d <= HOP and (not was or d < was[1]) then nearestOf[piece[j]] = { d, i, j } end
						end
					end
				end
			end
			for p, c in pairs(nearestOf) do
				local key = math.min(p, piece[i]) .. ':' .. math.max(p, piece[i])
				candidates[key] = candidates[key] or {}
				table.insert(candidates[key], c)
			end
		end
	end
	local links = 0
	for _, list in pairs(candidates) do
		table.sort(list, function(p, q) if p[1] ~= q[1] then return p[1] < q[1] end return p[2] < q[2] end)
		local taken, made = {}, 0
		for _, c in ipairs(list) do
			if made >= HOPS_PER_PAIR then break end
			local d, i, j = c[1], c[2], c[3]
			local key = math.min(i, j) .. ':' .. math.max(i, j) -- two dead ends facing: one link
			if not taken[key] then
				taken[key], made = true, made + 1
				local cost = d * OFFROAD
				graph[i].edges[#graph[i].edges + 1] = { j, cost, hop = true }
				graph[j].edges[#graph[j].edges + 1] = { i, cost, hop = true }
				links = links + 1
			end
		end
	end
	graph.links = links
	return links
end

-- Which connected network (after linking) each vertex is in: graph[i].net, graph.nets = how many.
function QL.MarkRoadNetworks(graph)
	local count = 0
	for i = 1, #graph do graph[i].net = nil end
	for i = 1, #graph do
		if not graph[i].net then
			count = count + 1
			graph[i].net = count
			local stack = { i }
			while #stack > 0 do
				local u = table.remove(stack)
				for _, e in ipairs(graph[u].edges) do
					if not graph[e[1]].net then graph[e[1]].net = count; stack[#stack + 1] = e[1] end
				end
			end
		end
	end
	graph.nets = count
	return count
end

-- The nearest point of road; with `net`, only road of that network.
local function nearest(graph, point, net)
	local best, bestDist
	for i, segment in ipairs(graph.segments) do
		local a, b = graph[segment[1]], graph[segment[2]]
		if not net or a.net == net then
			local dx, dy = b.x - a.x, b.y - a.y
			local t = math.max(0, math.min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / (segment[3] * segment[3])))
			local projection = { x = a.x + t * dx, y = a.y + t * dy }
			local d = distance(projection, point)
			if not bestDist or d < bestDist then best, bestDist = { segment = i, point = projection, a = segment[1], b = segment[2], length = segment[3], t = t }, d end
		end
	end
	return best, bestDist
end

-- Project city streets to world coordinates and join one genuinely nearby pair
-- of road segments. A spatial grid keeps the one-time build bounded.
function QL.MergeCityRoads(roads, continent, streets, toWorld)
	if not (roads and roads[continent] and streets and toWorld) then return nil end
	local converted = {}
	for _, line in ipairs(streets) do
		local row = {}
		for i = 1, #line - 1, 2 do
			local x, y = toWorld(line[i], line[i + 1])
			if type(x) ~= 'number' or type(y) ~= 'number' then return nil end
			row[#row + 1], row[#row + 2] = x, y
		end
		converted[#converted + 1] = row
	end
	local cell, grid = 100, {}
	local function cellKey(x, y) return x .. ':' .. y end
	for li, line in ipairs(roads[continent]) do
		for i = 1, #line - 3, 2 do
			local x1, y1, x2, y2 = line[i], line[i + 1], line[i + 2], line[i + 3]
			local seg = { li = li, i = i, x = x1, y = y1, dx = x2 - x1, dy = y2 - y1 }
			seg.length2 = seg.dx * seg.dx + seg.dy * seg.dy
			if seg.length2 > 0 then
				for gx = math.floor(math.min(x1, x2) / cell), math.floor(math.max(x1, x2) / cell) do
					for gy = math.floor(math.min(y1, y2) / cell), math.floor(math.max(y1, y2) / cell) do
						local k = cellKey(gx, gy); grid[k] = grid[k] or {}; grid[k][#grid[k] + 1] = seg
					end
				end
			end
		end
	end
	local best, bestD2, closestD2
	for _, line in ipairs(converted) do
		for i = 1, #line - 1, 2 do
			local x, y = line[i], line[i + 1]
			local gx, gy = math.floor(x / cell), math.floor(y / cell)
			for cx = gx - 1, gx + 1 do
				for cy = gy - 1, gy + 1 do
					for _, s in ipairs(grid[cellKey(cx, cy)] or {}) do
						local t = math.max(0, math.min(1, ((x - s.x) * s.dx + (y - s.y) * s.dy) / s.length2))
						local ox, oy = s.x + t * s.dx, s.y + t * s.dy
						local d2 = (x - ox) ^ 2 + (y - oy) ^ 2
						if not closestD2 or d2 < closestD2 then closestD2 = d2 end
						if d2 <= 35 * 35 and (not bestD2 or d2 < bestD2) then
							best, bestD2 = { seg = s, ox = ox, oy = oy, cx = x, cy = y }, d2
						end
					end
				end
			end
		end
	end
	local list = {}
	for li, line in ipairs(roads[continent]) do
		if best and best.seg.li == li then
			local copy = {}
			for i = 1, #line - 1, 2 do
				copy[#copy + 1], copy[#copy + 2] = line[i], line[i + 1]
				if i == best.seg.i then copy[#copy + 1], copy[#copy + 2] = best.ox, best.oy end
			end
			list[#list + 1] = copy
		else list[#list + 1] = line end
	end
	list.cityFrom = #list + 1 -- street pieces are never linked over open ground (a wall may stand between)
	for _, line in ipairs(converted) do list[#list + 1] = line end
	if best then list[#list + 1] = { best.ox, best.oy, best.cx, best.cy } end
	return { [continent] = list }, best ~= nil, closestD2 and math.sqrt(closestD2) or nil
end

-- Returns world-yard points, or nil and a reason. Off-road connectors are limited
-- to 600 yards; their walkability is unknown, so callers must communicate that.
function QL.FindRoadRoute(roads, continent, sx, sy, tx, ty)
	if type(sx) ~= 'number' or type(sy) ~= 'number' or type(tx) ~= 'number' or type(ty) ~= 'number' then return nil, 'invalid position' end
	local graph = graphFor(roads, continent)
	if not graph then return nil, 'no roads' end
	local start, ds = nearest(graph, { x = sx, y = sy })
	local goal, dg = nearest(graph, { x = tx, y = ty })
	-- The nearest roads lie in networks that do not join (a small piece of road near the goal, far
	-- from the rest): snap one end onto the other's network instead, the goal first, when that road is
	-- still within reach; the last stretch is then open ground. Else they really are apart.
	-- (Not for a capital's unjoined streets: that last stretch could go through its wall.)
	if start and goal and graph[start.a].net ~= graph[goal.a].net and not graph[start.a].city and not graph[goal.a].city then
		local g2, d2 = nearest(graph, { x = tx, y = ty }, graph[start.a].net)
		local s2, e2 = nearest(graph, { x = sx, y = sy }, graph[goal.a].net)
		if g2 and d2 <= 600 and (not s2 or e2 > 600 or d2 - dg <= e2 - ds) then
			goal, dg = g2, d2
		elseif s2 and e2 <= 600 then
			start, ds = s2, e2
		end
	end
	if not start or not goal or ds > 600 or dg > 600 then
		QL.roadGraphDebug = { startDistance = ds, endDistance = dg }
		return nil, 'too far from road'
	end
	local heap, costs, previous = {}, {}, {}
	local function push(id, cost)
		local i = #heap + 1
		while i > 1 do
			local parent = math.floor(i / 2)
			if heap[parent].cost <= cost then break end
			heap[i] = heap[parent]; i = parent
		end
		heap[i] = { id = id, cost = cost }
	end
	local function pop()
		local top, last = heap[1], table.remove(heap)
		if #heap > 0 then
			local i = 1
			while i * 2 <= #heap do
				local child = i * 2
				if child < #heap and heap[child + 1].cost < heap[child].cost then child = child + 1 end
				if heap[child].cost >= last.cost then break end
				heap[i] = heap[child]; i = child
			end
			heap[i] = last
		end
		return top
	end
	local function seed(id, cost)
		if not costs[id] or cost < costs[id] then costs[id] = cost; push(id, cost) end
	end
	seed(start.a, start.length * start.t)
	seed(start.b, start.length * (1 - start.t))
	local goalNode, bestCost
	if start.segment == goal.segment then bestCost = math.abs(start.t - goal.t) * start.length end
	while #heap > 0 do
		local current = pop()
		if current.cost == costs[current.id] then
			if bestCost and current.cost > bestCost then break end
			if current.id == goal.a or current.id == goal.b then
				local remaining = current.id == goal.a and goal.length * goal.t or goal.length * (1 - goal.t)
				local candidate = current.cost + remaining
				if not bestCost or candidate < bestCost then goalNode, bestCost = current.id, candidate end
			end
			for _, edge in ipairs(graph[current.id].edges) do
				local candidate = current.cost + edge[2]
				if not costs[edge[1]] or candidate < costs[edge[1]] then
					costs[edge[1]], previous[edge[1]] = candidate, current.id
					push(edge[1], candidate)
				end
			end
		end
	end
	if not bestCost then
		QL.roadGraphDebug = { startDistance = ds, endDistance = dg, startX = start.point.x, startY = start.point.y, endX = goal.point.x, endY = goal.point.y }
		return nil, 'disconnected'
	end
	local reverse, id = {}, goalNode
	while id do reverse[#reverse + 1] = id; id = previous[id] end
	local path = { { x = sx, y = sy } }
	local function append(x, y)
		local last = path[#path]
		if last.x ~= x or last.y ~= y then path[#path + 1] = { x = x, y = y } end
	end
	append(start.point.x, start.point.y)
	for i = #reverse, 1, -1 do
		local n = graph[reverse[i]]
		append(n.x, n.y)
	end
	append(goal.point.x, goal.point.y)
	append(tx, ty)
	return path, nil, { startConnector = ds, endConnector = dg, roadDistance = bestCost }
end

-- Bridge map positions to the road graph. Cache both successful and failed searches;
-- the arrow calls this often, but graph searches must not run every frame.
local active, lastAttempt
local function xy(v)
	if not v then return nil end
	if type(v.GetXY) == 'function' then return v:GetXY() end
	return v.x, v.y
end

local cityCache = {}

local function cityToWorld(city, continent)
	return function(x, y)
		local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, city, CreateVector2D(x, y))
		if not ok or inst ~= continent or not pos then return nil end
		return xy(pos)
	end
end

-- A capital's own streets alone, in world yards: { [continent] = lines } with every line marked as a
-- street (`cityFrom = 1`), so no open-ground links are made between them. nil when the client cannot
-- place the city's map (then the caller keeps the terrain's roads).
function QL.CityStreetRoads(city, continent, toWorld)
	local streets = QL.CityPaths and QL.CityPaths[city]
	if not streets then return nil end
	toWorld = toWorld or cityToWorld(city, continent)
	local list = { cityFrom = 1 }
	for _, line in ipairs(streets) do
		local row = {}
		for i = 1, #line - 1, 2 do
			local x, y = toWorld(line[i], line[i + 1])
			if type(x) ~= 'number' or type(y) ~= 'number' then return nil end
			row[#row + 1], row[#row + 2] = x, y
		end
		list[#list + 1] = row
	end
	return { [continent] = list }
end

-- The capital both ends are in: one end's map is a capital with streets, and the other end is on that
-- map too or (a spot kept on the zone around it) inside that map's rectangle. A point on another map is
-- only counted in when the city lies on the surface: Undercity is under Tirisfal, so a Tirisfal spot
-- above it is not inside.
local UNDERGROUND = { [1458] = true }
function QL.SharedCity(continent, startMap, targetMap, sx, sy, tx, ty)
	if not QL.CityPaths then return nil end
	if startMap and startMap == targetMap then return QL.CityPaths[startMap] and startMap or nil end
	local function inside(city, x, y)
		if UNDERGROUND[city] or not (QL.RoadToMap and x and y) then return false end
		local mx, my = QL.RoadToMap(continent, x, y, city)
		return mx and mx >= 0 and mx <= 1 and my >= 0 and my <= 1
	end
	if startMap and QL.CityPaths[startMap] and inside(startMap, tx, ty) then return startMap end
	if targetMap and QL.CityPaths[targetMap] and inside(targetMap, sx, sy) then return targetMap end
	return nil
end

local function roadsFor(continent, startMap, targetMap, sx, sy, tx, ty)
	-- Both ends in one capital (Ironforge's halls, Orgrimmar's valley, Undercity under Tirisfal): walk
	-- its own streets only, never the terrain's roads around or above it (Mapzeroth does the same).
	local shared = QL.SharedCity(continent, startMap, targetMap, sx, sy, tx, ty)
	if shared then
		local key = tostring(continent) .. ':only:' .. shared
		local hit = cityCache[key]
		if hit == nil then
			hit = QL.CityStreetRoads(shared, continent) or false
			cityCache[key] = hit
			QL.roadCityDebug = { city = shared, converted = hit ~= false, streetsOnly = true }
		end
		if hit then return hit end
	end
	-- Stormwind is on the surface; other capital maps may have stacked floors.
	local city = (startMap == 1453 or targetMap == 1453) and 1453 or nil
	if not city or not (QL.CityPaths and QL.CityPaths[city]) then return QL.RoadData end
	local key = tostring(continent) .. ':' .. city
	if cityCache[key] then return cityCache[key] end
	local merged, joined, gap = QL.MergeCityRoads(QL.RoadData, continent, QL.CityPaths[city], function(x, y)
		local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, city, CreateVector2D(x, y))
		if not ok or inst ~= continent or not pos then return nil end
		return xy(pos)
	end)
	QL.roadCityDebug = { city = city, converted = merged ~= nil, joined = joined, gap = gap }
	if merged then cityCache[key] = merged end
	return merged or QL.RoadData
end

-- World yards -> a map's 0-1 coordinates. A map is a rectangle in the world, so three of its corners
-- give an affine projection that also works past its edges (a road leg crossing into the next zone):
-- the client's GetMapPosFromWorldPos can refuse such a point, and one refused point used to drop the
-- whole road. No axis order is assumed (the client puts world x north; the test mock does not). The
-- client call is only the fallback when the corners cannot be read.
local frames = {}
local function corner(map, x, y)
	local ok, c, v = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	if not ok or not v then return nil end
	local wx, wy = xy(v)
	if type(wx) ~= 'number' or type(wy) ~= 'number' then return nil end
	return c, wx, wy
end

local function frameOf(continent, map)
	local key = tostring(continent) .. ':' .. tostring(map)
	local f = frames[key]
	if f ~= nil then return f or nil end
	f = false
	local c0, ox, oy = corner(map, 0, 0)
	local c1, ux, uy = corner(map, 1, 0)
	local c2, vx, vy = corner(map, 0, 1)
	if c0 == continent and c1 == continent and c2 == continent and ox then
		-- world = o + mx * (u - o) + my * (v - o); invert the 2x2
		local a, b, c, d = ux - ox, vx - ox, uy - oy, vy - oy
		local det = a * d - b * c
		if det ~= 0 then f = { ox = ox, oy = oy, a = d / det, b = -b / det, c = -c / det, d = a / det } end
	end
	frames[key] = f
	return f or nil
end

function QL.RoadToMap(continent, wx, wy, map)
	local f = frameOf(continent, map)
	if f then
		local rx, ry = wx - f.ox, wy - f.oy
		return f.a * rx + f.b * ry, f.c * rx + f.d * ry
	end
	local ok, got, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), map)
	local x, y = xy(pos)
	if not ok or got ~= map or type(x) ~= 'number' or type(y) ~= 'number' then return nil end
	return x, y
end
local toMap = QL.RoadToMap

local mapCache, mapCacheSize = {}, 0
-- A cached route starts at an older position. Trim its passed portion by projecting
-- the current start onto the closest route segment in world yards.
local function currentRoadPoints(entry, sx, sy, continent, displayMap)
	if not entry.points then return nil, entry.reason end
	local world, projected = entry.world, entry.points
	local bestIndex, bestT, bestD2
	for i = 1, #world - 1 do
		local a, b = world[i], world[i + 1]
		local dx, dy = b.x - a.x, b.y - a.y
		local length2 = dx * dx + dy * dy
		if length2 > 0 then
			local t = math.max(0, math.min(1, ((sx - a.x) * dx + (sy - a.y) * dy) / length2))
			local ex, ey = sx - (a.x + t * dx), sy - (a.y + t * dy)
			local d2 = ex * ex + ey * ey
			if not bestD2 or d2 < bestD2 then bestIndex, bestT, bestD2 = i, t, d2 end
		end
	end
	if not bestIndex then return projected end
	local wa, wb = world[bestIndex], world[bestIndex + 1]
	local foot = { x = wa.x + (wb.x - wa.x) * bestT, y = wa.y + (wb.y - wa.y) * bestT }
	local remaining = math.sqrt(bestD2) + distance(foot, wb)
	for i = bestIndex + 1, #world - 1 do remaining = remaining + distance(world[i], world[i + 1]) end
	if not entry.streets and decideDirect(sx, sy, world[#world], remaining) then return nil, 'shorter direct path' end
	local x, y = toMap(continent, sx, sy, displayMap)
	if not x then return nil, 'map projection failed' end
	local out = { { x = x, y = y } }
	local function append(px, py)
		local last = out[#out]
		if math.abs(last.x - px) > 1e-9 or math.abs(last.y - py) > 1e-9 then out[#out + 1] = { x = px, y = py } end
	end
	local a, b = projected[bestIndex], projected[bestIndex + 1]
	append(a.x + (b.x - a.x) * bestT, a.y + (b.y - a.y) * bestT)
	for i = bestIndex + 1, #projected do append(projected[i].x, projected[i].y) end
	return out
end
-- Project a road route onto the visible map, for the first displayed leg.
function QL.MapRoadPath(start, destination, displayMap)
	if not (start and destination and C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil, 'missing map API or position' end
	local ok, continent, a = pcall(C_Map.GetWorldPosFromMapPos, start.map, CreateVector2D(start.x, start.y))
	local ok2, targetContinent, b = pcall(C_Map.GetWorldPosFromMapPos, destination.map, CreateVector2D(destination.x, destination.y))
	if not ok or not ok2 or not a or not b then return nil, 'world position unavailable' end
	if continent ~= targetContinent then return nil, 'different continents' end
	local sx, sy = xy(a)
	local tx, ty = xy(b)
	if type(sx) ~= 'number' or type(sy) ~= 'number' or type(tx) ~= 'number' or type(ty) ~= 'number' then return nil, 'invalid world position' end
	local key = table.concat({ continent, displayMap, math.floor(sx / 50), math.floor(sy / 50), tx, ty }, ':')
	local now = GetTime and GetTime() or 0
	local cached = mapCache[key]
	if cached and now - cached.time < 10 then return currentRoadPoints(cached, sx, sy, continent, displayMap) end
	if mapCacheSize >= 128 then mapCache, mapCacheSize = {}, 0 end
	if not mapCache[key] then mapCacheSize = mapCacheSize + 1 end
	local roads = roadsFor(continent, start.map, destination.map, sx, sy, tx, ty)
	-- a capital's streets: walls stand between them, so no short straight cut is taken there
	mapCache[key] = { time = now, streets = roads and roads[continent] and roads[continent].cityFrom == 1 or nil }
	local path, reason = QL.FindRoadRoute(roads, continent, sx, sy, tx, ty)
	if not path or #path < 3 then
		mapCache[key].reason = reason or 'no road segments'
		return nil, mapCache[key].reason
	end
	local points = {}
	for _, p in ipairs(path) do
		local x, y = toMap(continent, p.x, p.y, displayMap)
		if not x then mapCache[key].reason = 'map projection failed'; return nil, mapCache[key].reason end
		points[#points + 1] = { x = x, y = y }
	end
	mapCache[key].points = points
	mapCache[key].world = path
	return currentRoadPoints(mapCache[key], sx, sy, continent, displayMap)
end

function QL.RoadNext(destination)
	if not destination or not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D and QL.PlayerPosition and QL.Locate) then
		active = nil
		return nil
	end
	local map, px, py = QL.PlayerPosition()
	if not map or not px or not py then active = nil; return nil end
	local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(px, py))
	local ok2, targetContinent, goal = pcall(C_Map.GetWorldPosFromMapPos, destination.map, CreateVector2D(destination.x, destination.y))
	local sx, sy = xy(world)
	local tx, ty = xy(goal)
	if not ok or not ok2 or continent ~= targetContinent or type(sx) ~= 'number' or type(sy) ~= 'number' or type(tx) ~= 'number' or type(ty) ~= 'number' then active = nil; return nil end
	local key = tostring(continent) .. ':' .. tostring(map) .. ':' .. tostring(tx) .. ':' .. tostring(ty)
	local now = GetTime and GetTime() or 0
	if active and active.key == key then
		local prev, nextPoint = active.path[math.max(1, active.index - 1)], active.path[active.index]
		if nextPoint then
			local dx, dy = nextPoint.x - prev.x, nextPoint.y - prev.y
			local length2 = dx * dx + dy * dy
			local t = length2 > 0 and math.max(0, math.min(1, ((sx - prev.x) * dx + (sy - prev.y) * dy) / length2)) or 0
			if distance({ x = sx, y = sy }, { x = prev.x + t * dx, y = prev.y + t * dy }) > 120 then active = nil end
		end
	elseif active then active = nil end
	if not active then
		if lastAttempt and lastAttempt.key == key and now - lastAttempt.time < 10 then return nil end
		lastAttempt = { key = key, time = now }
		local roads = roadsFor(continent, map, destination.map, sx, sy, tx, ty)
		local path = QL.FindRoadRoute(roads, continent, sx, sy, tx, ty)
		if not path or #path < 3 then return nil end
		active = { key = key, path = path, index = 2, streets = roads and roads[continent] and roads[continent].cityFrom == 1 or nil }
	end
	local function segmentDistance(a, b)
		local dx, dy = b.x - a.x, b.y - a.y
		local length2 = dx * dx + dy * dy
		if length2 == 0 then return distance({ x = sx, y = sy }, a), 0 end
		local t = math.max(0, math.min(1, ((sx - a.x) * dx + (sy - a.y) * dy) / length2))
		return distance({ x = sx, y = sy }, { x = a.x + t * dx, y = a.y + t * dy }), t
	end
	while active.index < #active.path do
		local index = active.index
		local waypoint = active.path[index]
		local passed = distance({ x = sx, y = sy }, waypoint) < 20
		if not passed and active.path[index - 1] and active.path[index + 1] then
			local before = segmentDistance(active.path[index - 1], waypoint)
			local after, progress = segmentDistance(waypoint, active.path[index + 1])
			-- Advance only when the player is clearly on the following segment;
			-- this avoids skipping a corner merely because it is nearby.
			passed = progress > 0 and after < 80 and after + 3 < before
		end
		if not passed then break end
		active.index = index + 1
		active.target = nil
	end
	local remaining = distance({ x = sx, y = sy }, active.path[active.index])
	for i = active.index, #active.path - 1 do remaining = remaining + distance(active.path[i], active.path[i + 1]) end
	if not active.streets and decideDirect(sx, sy, active.path[#active.path], remaining) then return nil end
	if active.index >= #active.path then return nil end
	if not active.target then
		local p = active.path[active.index]
		local x, y = toMap(continent, p.x, p.y, map)
		if not x then active = nil; return nil end
		active.target = { points = { { map = map, x = x, y = y } } }
	end
	return QL.Locate(active.target), active.index, #active.path
end
