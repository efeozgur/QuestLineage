-- The way back to your corpse: while you are dead the arrow points at the corpse ("Your corpse"),
-- along the walking path to it (QL.CorpseWay, QL.CorpseNext: the walking maps, as the route line),
-- and returns to its quest once you are alive again. Both maps show the tombstone and the same way
-- (violet), and the quest route's line steps aside meanwhile (MapRoute.lua), so the arrow and the
-- maps tell one way (2026-12-05: the line went to the route's next stop while the arrow went to the
-- corpse). QL.corpseDrawPath = false keeps the tombstone alone.
--
-- Where the corpse is: the client's C_DeathInfo.GetCorpseMapPosition (known once you release),
-- else the spot where you died (saved per character, so a /reload as a ghost keeps it).
-- Setting corpseRoute (on by default).
--
--   QL.CorpsePosition() -> map, x, y | nil      QL.IsDead()      QL.RefreshCorpse()

local _, QL = ...
local L = QL.L

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local DOT_GAP = 14  -- pixels between flowing dots
local DOT_SPEED = 22 -- pixels per second

local function color() return QL.Theme.HUD.accent2 end

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or "?"
	return tostring(name) .. "-" .. tostring(realm)
end

local function savedSpots()
	local db = QL.DB()
	if type(db.deathSpots) ~= "table" then db.deathSpots = {} end
	return db.deathSpots
end

function QL.IsDead()
	if not UnitIsDeadOrGhost then return false end
	local ok, dead = pcall(UnitIsDeadOrGhost, "player")
	return ok and dead == true
end

local function plainNumber(v)
	if type(v) ~= "number" then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

-- The corpse's place, held steady: the client's C_DeathInfo.GetCorpseMapPosition asked on your map, on
-- the map you died on and on their parents (the corpse is only known on a map that shows it), else
-- the spot where you died. The answers of different maps are the same place in the world; the first
-- one found is kept while you are dead and only moves when the client puts the corpse more than
-- SAME_SPOT yards away (it used to flip between two maps' answers every second, so the arrow and
-- the line went to different places).
local SAME_SPOT = 40 -- yards
local held -- { map, x, y, c, wx, wy } while dead

local function corpseOn(map)
	if not (map and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return nil end
	local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, map)
	if not (ok and pos and pos.GetXY) then return nil end
	local x, y = pos:GetXY()
	x, y = plainNumber(x), plainNumber(y)
	if not (x and y) or (x == 0 and y == 0) then return nil end
	if x < -0.5 or x > 1.5 or y < -0.5 or y > 1.5 then return nil end -- not this map's
	return x, y
end

local function parentOf(map)
	if not (C_Map and C_Map.GetMapInfo) then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, map)
	local p = ok and type(info) == "table" and info.parentMapID or nil
	return (type(p) == "number" and p > 0) and p or nil
end

local function freshPosition()
	local saved = savedSpots()[charKey()]
	local maps, seen = {}, {}
	local function add(m) if type(m) == "number" and not seen[m] then seen[m] = true; maps[#maps + 1] = m end end
	add(QL.PlayerPosition())
	if type(saved) == "table" then add(saved.map) end
	-- the parents too (a city's or a cave's own map may not show a corpse outside it)
	for i = 1, #maps do
		local p = parentOf(maps[i])
		for _ = 1, 3 do if p then add(p); p = parentOf(p) end end
	end
	for _, m in ipairs(maps) do
		local x, y = corpseOn(m)
		if x then return m, x, y, "client" end
	end
	if type(saved) == "table" and saved.map and saved.x and saved.y then return saved.map, saved.x, saved.y, "saved" end
	return nil
end

function QL.CorpsePosition()
	if not QL.IsDead() then held = nil end
	local map, x, y, src = freshPosition()
	if not map then
		if held then return held.map, held.x, held.y end
		return nil
	end
	local c, wx, wy
	if QL.WorldPoint then c, wx, wy = QL.WorldPoint(map, x, y) end
	-- the client's answer always replaces the spot where you died; between two client answers (two
	-- maps showing the corpse) the held one stays unless the corpse really is somewhere else
	if held and not (held.src == "saved" and src == "client") then
		local same
		if c ~= nil and held.c == c and held.wx and wx then
			same = math.sqrt((held.wx - wx) ^ 2 + (held.wy - wy) ^ 2) <= SAME_SPOT
		elseif held.map == map then
			same = math.abs(held.x - x) < 0.01 and math.abs(held.y - y) < 0.01
		else
			same = src == held.src -- two maps, no world position to compare: keep the one held
		end
		if same then return held.map, held.x, held.y end
	end
	if QL.IsDead() then held = { map = map, x = x, y = y, c = c, wx = wx, wy = wy, src = src } end
	return map, x, y
end
function QL.ResetCorpseHold() held = nil end

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

-- Clips the segment a-b to a circle of radius r round the origin; nil when it lies outside.
function QL.ClipToCircle(ax, ay, bx, by, r)
	local function inside(x, y) return x * x + y * y <= r * r end
	if inside(ax, ay) and inside(bx, by) then return ax, ay, bx, by end
	local dx, dy = bx - ax, by - ay
	local A = dx * dx + dy * dy
	if A == 0 then return nil end
	local B = 2 * (ax * dx + ay * dy)
	local C = ax * ax + ay * ay - r * r
	local disc = B * B - 4 * A * C
	if disc < 0 then return nil end
	local sq = math.sqrt(disc)
	local s, e = math.max(0, (-B - sq) / (2 * A)), math.min(1, (-B + sq) / (2 * A))
	if s > e then return nil end
	return ax + dx * s, ay + dy * s, ax + dx * e, ay + dy * e
end

local active = false -- the path is shown
local clock = 0      -- drives the flowing dots and the pulse

-- The way to the corpse, as the route line goes (MapRoute.lua, WalkPath.lua): the walking path of the
-- walking maps when one is known, kept and cut where you walked past it, else a straight line, an
-- estimate (drawn dashed). World yards in the leg's frame (QL.LegPlayer): pts[1] = you.
--   QL.CorpseWay() -> { c, pts = { {x, y, guess}, ... }, source = walk | straight, target = {x, y} } | nil
local way = { key = nil, from = 2 }
function QL.CorpseWay()
	local G = QL.RouteGeom
	local cmap, cx, cy = QL.CorpsePosition()
	if not (cmap and G and QL.LegPlayer) then return nil end
	local c, wx, wy, toWorld = QL.LegPlayer()
	if c == nil then return nil end
	local tc, tx, ty = toWorld(cmap, cx, cy)
	if tc ~= c then return nil end
	local key = ("%s:%.4f:%.4f"):format(tostring(cmap), cx, cy)
	if way.key ~= key then way = { key = key, from = 2 } end
	local leg = { c = c, target = { tx, ty }, source = "straight" }
	if QL.WalkPathFor and type(c) == "number" then
		local spot = { map = cmap, x = cx, y = cy }
		local walk = QL.WalkPathFor(spot)
		if walk then
			local idx, nx, ny = G.Live(walk, wx, wy, way.from, 60)
			if idx then
				way.from = idx
				local pts = { { wx, wy } }
				local off = math.sqrt((nx - wx) ^ 2 + (ny - wy) ^ 2)
				if off > 1 then pts[2] = { nx, ny, guess = off > 20 or nil } end
				for i = idx, #walk do pts[#pts + 1] = walk[i] end
				local last = pts[#pts]
				if math.sqrt((last[1] - tx) ^ 2 + (last[2] - ty) ^ 2) > 5 then pts[#pts + 1] = { tx, ty, guess = true } end
				leg.pts, leg.source = pts, "walk"
			elseif QL.WalkPathReask then
				way.from = 2
				QL.WalkPathReask(spot)
			end
		end
	end
	if not leg.pts then leg.pts = { { wx, wy }, { tx, ty, guess = true } } end
	return leg
end

-- The arrow's point on the way (Arrow.lua): about 25 yd ahead on the walking path, nil when straight
function QL.CorpseNext()
	local leg = QL.CorpseWay()
	return leg and QL.LegAhead and QL.LegAhead(leg) or nil
end

-- A path's parts on one frame: soft glow lines and core lines (one pair per piece), flowing dots, the marker.
local function newPath(parent, level)
	local f = CreateFrame("Frame", nil, parent)
	f:SetAllPoints(parent)
	if level then f:SetFrameLevel(level) end
	if not f.CreateLine then return f end
	f.glow = true
	f.glows, f.cores, f.dots = {}, {}, {}
	f.pulse = f:CreateTexture(nil, "ARTWORK", nil, 2)
	f.pulse:SetTexture(MEDIA .. "ring")
	f.halo = f:CreateTexture(nil, "ARTWORK", nil, 1)
	f.halo:SetTexture(MEDIA .. "arrow_glow")
	f.mark = f:CreateTexture(nil, "OVERLAY", nil, 2)
	f.mark:SetTexture(MEDIA .. "corpse")
	return f
end

local function hidePath(f)
	if not (f and f.glows) then return end
	for _, l in ipairs(f.glows) do l:Hide() end
	for _, l in ipairs(f.cores) do l:Hide() end
	f.pulse:Hide(); f.halo:Hide(); f.mark:Hide()
	for _, d in ipairs(f.dots) do d:Hide() end
	if f.label then f.label:Hide() end
	f.drawn = false
end

-- Draws runs of a path on f, relative to anchor's point: runs = { { {x, y, guess}, ... }, ... } (the
-- path cut by the minimap's rim); a stretch whose end point is a guess is dashed and faint (an
-- estimate); the marker at (bx, by) when showMark. zoom scales the sizes back on a zoomed map canvas.
local function drawPath(f, anchor, point, runs, bx, by, showMark, zoom)
	zoom = zoom or 1
	local c = color()
	local ng, nc = 0, 0
	local function line(list, i, layer)
		local l = list[i]
		if not l then l = f:CreateLine(nil, layer); list[i] = l end
		return l
	end
	local function piece(x1, y1, x2, y2, guess)
		if not guess then
			ng = ng + 1
			local g = line(f.glows, ng, "BORDER")
			g:SetThickness(7 / zoom)
			g:SetColorTexture(c[1], c[2], c[3], 0.22)
			g:SetStartPoint(point, anchor, x1, y1); g:SetEndPoint(point, anchor, x2, y2)
			g:Show()
		end
		nc = nc + 1
		local k = line(f.cores, nc, "ARTWORK")
		k:SetThickness(2.2 / zoom)
		k:SetColorTexture(c[1], c[2], c[3], guess and 0.5 or 0.9)
		k:SetStartPoint(point, anchor, x1, y1); k:SetEndPoint(point, anchor, x2, y2)
		k:Show()
	end
	local DASH, GAP = 7 / zoom, 6 / zoom
	local n = 0
	local gap = DOT_GAP / zoom
	for _, run in ipairs(runs) do
		for i = 2, #run do
			local a, b = run[i - 1], run[i]
			local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
			if len > 0.5 then
				if b.guess then
					-- an estimate: dashes, no glow
					local ux, uy = (b[1] - a[1]) / len, (b[2] - a[2]) / len
					local t = 0
					while t < len do
						local e = math.min(len, t + DASH)
						piece(a[1] + ux * t, a[2] + uy * t, a[1] + ux * e, a[2] + uy * e, true)
						t = e + GAP
					end
				else
					piece(a[1], a[2], b[1], b[2], false)
				end
			end
		end
		-- dots flowing along the run towards the corpse
		local G = QL.RouteGeom
		local len = G and G.Length(run) or 0
		if len > gap then
			local t = (clock * DOT_SPEED / zoom) % gap
			while t < len - 4 / zoom do
				local x, y = G.At(run, t)
				n = n + 1
				local d = f.dots[n]
				if not d then
					d = f:CreateTexture(nil, "ARTWORK", nil, 3)
					d:SetTexture(MEDIA .. "disc")
					f.dots[n] = d
				end
				d:SetSize(4 / zoom, 4 / zoom)
				d:ClearAllPoints(); d:SetPoint("CENTER", anchor, point, x, y)
				-- brighter towards the corpse
				d:SetVertexColor(1, 1, 1, 0.45 + 0.5 * (t / len))
				d:Show()
				t = t + gap
			end
		end
	end
	for i = ng + 1, #f.glows do f.glows[i]:Hide() end
	for i = nc + 1, #f.cores do f.cores[i]:Hide() end
	for i = n + 1, #f.dots do f.dots[i]:Hide() end
	if showMark then
		local wave = (math.sin(clock * 3) + 1) / 2
		local ps = (18 + 14 * ((clock * 0.8) % 1)) / zoom
		f.pulse:SetSize(ps, ps)
		f.pulse:ClearAllPoints(); f.pulse:SetPoint("CENTER", anchor, point, bx, by)
		f.pulse:SetVertexColor(c[1], c[2], c[3], 0.8 * (1 - (clock * 0.8) % 1))
		f.halo:SetSize(34 / zoom, 34 / zoom)
		f.halo:ClearAllPoints(); f.halo:SetPoint("CENTER", anchor, point, bx, by)
		f.halo:SetVertexColor(c[1], c[2], c[3], 0.25 + 0.2 * wave)
		f.mark:SetSize(16 / zoom, 16 / zoom)
		f.mark:ClearAllPoints(); f.mark:SetPoint("CENTER", anchor, point, bx, by)
		f.mark:SetVertexColor(0.92 + 0.08 * wave, 0.9 + 0.1 * wave, 1, 1)
		f.pulse:Show(); f.halo:Show(); f.mark:Show()
	else
		f.pulse:Hide(); f.halo:Hide(); f.mark:Hide()
	end
	f.drawn = true
	f.pieces = nc
end

-- Minimap -------------------------------------------------------------------------------------------

local mmPath

-- The tombstone on the minimap (inside the rim, or waiting on it) and the way to it.
local function drawMinimap()
	if not mmPath then return end
	hidePath(mmPath)
	QL.corpseOnMinimap = nil
	if not active or not Minimap:IsVisible() then return end
	local G = QL.RouteGeom
	local leg = QL.CorpseWay()
	if not (leg and G and QL.MinimapView) then return end
	local c, wx, wy = QL.LegPlayer()
	if c ~= leg.c then return end
	local radius, facing, square = QL.MinimapView()
	local cosF, sinF = 1, 0
	if facing then cosF, sinF = math.cos(facing), math.sin(facing) end
	local half = (Minimap:GetWidth() or 140) / 2
	local inset = 1 - 6 / half
	-- the path on the minimap's face, cut at the rim and round your arrow
	local runs, run = {}, nil
	local ax, ay = 0, 0
	for i = 2, #leg.pts do
		local p = leg.pts[i]
		local bxf, byf = G.Project(p[1], p[2], wx, wy, radius, cosF, sinF)
		local t0, t1
		if square then t0, t1 = G.ClipSquare(ax, ay, bxf, byf, inset) else t0, t1 = G.ClipCircle(ax, ay, bxf, byf, inset) end
		if t0 then
			local x1, y1 = (ax + (bxf - ax) * t0) * half, (ay + (byf - ay) * t0) * half
			local x2, y2 = (ax + (bxf - ax) * t1) * half, (ay + (byf - ay) * t1) * half
			for _, pc in ipairs(G.Outside(x1, y1, x2, y2, G.PLAYER_GAP)) do
				if not run or math.abs(run[#run][1] - pc[1]) > 0.01 or math.abs(run[#run][2] - pc[2]) > 0.01 then
					run = { { pc[1], pc[2] } }
					runs[#runs + 1] = run
				end
				run[#run + 1] = { pc[3], pc[4], guess = p.guess }
			end
			if t1 < 1 then run = nil end
		else
			run = nil
		end
		ax, ay = bxf, byf
	end
	if QL.corpseDrawPath == false then runs = {} end
	-- the tombstone inside the rim, or waiting on it
	local fx, fy = G.Project(leg.target[1], leg.target[2], wx, wy, radius, cosF, sinF)
	local edge = 1 - 8 / half
	local reach = square and math.max(math.abs(fx), math.abs(fy)) or math.sqrt(fx * fx + fy * fy)
	local inside = reach <= edge
	if not inside and reach > 0 then fx, fy = fx / reach * edge, fy / reach * edge end
	drawPath(mmPath, Minimap, "CENTER", runs, fx * half, fy * half, true, 1)
	mmPath.mark:SetAlpha(inside and 1 or 0.75)
	QL.corpseOnMinimap = { x = fx * half, y = fy * half, inside = inside, source = leg.source, runs = #runs }
end

-- World map ---------------------------------------------------------------------------------------------

local wmPath

local function canvasScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

local function drawWorld()
	if not wmPath then return end
	hidePath(wmPath)
	QL.corpseOnWorld = nil
	if not active then return end
	local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local cw, ch = wmPath:GetWidth() or 0, wmPath:GetHeight() or 0
	if not mapID or cw <= 0 then return end
	local cmap, cx, cy = QL.CorpsePosition()
	if not cmap then return end
	local x, y = QL.ProjectToMap(cmap, cx, cy, mapID)
	if not x or x < 0 or x > 1 or y < 0 or y > 1 then return end
	local zoom = canvasScale()
	local bx, by = x * cw, -y * ch
	-- the way on this map (the walking path when known), from you to the corpse
	local runs = {}
	local leg = QL.CorpseWay()
	if leg and QL.WorldToMap then
		local run = {}
		for _, p in ipairs(leg.pts) do
			local mx, my = QL.WorldToMap(leg.c, p[1], p[2], mapID)
			if mx then run[#run + 1] = { mx * cw, -my * ch, guess = p.guess } end
		end
		if #run >= 2 and QL.corpseDrawPath ~= false then runs[1] = run end
	end
	drawPath(wmPath, wmPath, "TOPLEFT", runs, bx, by, true, zoom)
	-- "Your corpse · 230 yd" above the tombstone
	local lbl = wmPath.label
	local text = L("Your corpse")
	local map, px, py = QL.PlayerPosition()
	local w, h = mapSize(mapID)
	if w and map and px then
		local qx, qy = QL.ProjectToMap(map, px, py, mapID)
		if qx then
			local d = math.sqrt(((x - qx) * w) ^ 2 + ((y - qy) * h) ^ 2)
			text = text .. "  ·  " .. QL.FormatDistance(d)
		end
	end
	lbl:SetText(text)
	lbl:SetScale(1 / zoom)
	lbl:ClearAllPoints()
	lbl:SetPoint("BOTTOM", wmPath, "TOPLEFT", bx * zoom, by * zoom + 14)
	lbl:Show()
	QL.corpseOnWorld = { source = leg and leg.source, pieces = wmPath.pieces }
end

local function ensureWorld()
	if wmPath or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	-- above the quest route and areas: while dead the corpse matters most
	wmPath = newPath(canvas, ((level and level.startLevel) or (canvas:GetFrameLevel() + 2100)) + 40)
	if not wmPath.glows then wmPath = nil; return end
	local T = QL.Theme
	wmPath.label = T.Text(wmPath, 12, T.HUD.text, "OVERLAY", true)
	T.SetFont(wmPath.label, 12, true, nil, true)
	wmPath.label:SetShadowOffset(1, -1)
	local since = 0
	wmPath:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since >= 0.03 then since = 0; pcall(drawWorld) end
	end)
end

-- Arrow ---------------------------------------------------------------------------------------------

local arrowBefore -- the quest the arrow showed before you died (restored on coming back)

local function pointArrow()
	if not QL.SetArrowPoint then return end
	local cmap, cx, cy = QL.CorpsePosition()
	if not cmap then return end
	local t = QL.ArrowTarget and QL.ArrowTarget()
	if t and t.corpse and t.points[1] and t.points[1].map == cmap and t.points[1].x == cx and t.points[1].y == cy then return end
	if not (t and t.corpse) then arrowBefore = QL.ArrowQuest and QL.ArrowQuest() end
	QL.SetArrowPoint(cmap, cx, cy, { title = L("Your corpse"), label = L("Back to your body"), corpse = true })
end

local function releaseArrow()
	local t = QL.ArrowTarget and QL.ArrowTarget()
	if not (t and t.corpse) then arrowBefore = nil; return end
	local back = arrowBefore
	arrowBefore = nil
	if back and QL.SetArrowTarget then QL.SetArrowTarget(back, true) else QL.ClearArrow() end
end

-- Wiring --------------------------------------------------------------------------------------------

function QL.RefreshCorpse()
	local was = active
	active = QL.DB().corpseRoute ~= false and QL.IsDead() and QL.CorpsePosition() ~= nil
	if active then
		pcall(pointArrow)
	elseif was or (QL.ArrowTarget and QL.ArrowTarget() and QL.ArrowTarget().corpse) then
		pcall(releaseArrow)
	end
	if not QL.IsDead() then savedSpots()[charKey()] = nil; QL.ResetCorpseHold() end
	pcall(drawMinimap)
	pcall(drawWorld)
	if not active then hidePath(mmPath); hidePath(wmPath) end
	QL.corpseActive = active
end

QL.Event("PLAYER_DEAD", function()
	QL.ResetCorpseHold()
	local map, x, y = QL.PlayerPosition()
	if map and x then savedSpots()[charKey()] = { map = map, x = x, y = y } end
	pcall(QL.RefreshCorpse)
end)
for _, e in ipairs({ "PLAYER_ALIVE", "PLAYER_UNGHOST", "ZONE_CHANGED_NEW_AREA", "CORPSE_POSITION_UPDATE" }) do
	QL.Event(e, function() pcall(QL.RefreshCorpse) end)
end
QL.On("SETTING_CHANGED", function(key) if key == "corpseRoute" then pcall(QL.RefreshCorpse) end end)

QL.Event("PLAYER_LOGIN", function()
	if Minimap and CreateFrame then
		mmPath = newPath(Minimap, Minimap:GetFrameLevel() + 6)
		local since, check = 0, 0
		mmPath:SetScript("OnUpdate", function(_, elapsed)
			elapsed = elapsed or 0
			clock = clock + elapsed
			since, check = since + elapsed, check + elapsed
			if check >= 1 then check = 0; pcall(QL.RefreshCorpse) end -- released, revived, the corpse known
			if active and since >= 0.03 then since = 0; pcall(drawMinimap) end
		end)
	end
	if WorldMapFrame and WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnShow", function() pcall(ensureWorld); pcall(drawWorld) end)
	end
	pcall(QL.RefreshCorpse)
end)
