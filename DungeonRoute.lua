-- Your own routes on dungeon maps: drawn by hand on the Dungeons tab's map, kept per dungeon (account
-- wide), loaded when you enter the dungeon, shown in a map window while you play.
--
-- The game gives no walls or corridors, and inside instances it may hide your position; a route is
-- the points you put down, in order. With a position the next point moves on by itself; without
-- one, ‹ › move it on. Points are 0-1 on their floor's picture (DungeonMap.lua floors), which is
-- the floor's uiMap frame, so the player's map position lands on the same spot.
--
-- Data (QuestLineageDB.dungeonRoutes[area] = { active = name, routes = { [name] = { points =
-- { {floor, x, y}, ... }, savedAt } } }):
--   QL.DRoutes(area) -> names (sorted)          QL.DRouteActive(area) -> name | nil
--   QL.DRouteSelect(area, name)                  QL.DRouteNew(area, name?) -> name ("Route 1", ...)
--   QL.DRouteDelete(area, name?)                 QL.DRouteRename(area, old, new) -> true | nil
--   QL.DRoutePoints(area, name?) -> points
--   QL.DRouteAdd(area, floor, x, y, at?)          QL.DRouteMove(area, i, floor, x, y)
--   QL.DRouteRemove(area, i)  QL.DRouteUndo(area)  QL.DRouteClear(area)   (the active route)
--   QL.DRouteNearestPiece(points, floor, x, y) -> index to insert at (between a piece's ends)
--   QL.DRouteNext(area, floor, x, y) -> the next point's index (moves on within REACH)
--   QL.DRouteStep(area, d) -> index    QL.DRouteProgress(area) -> index
--   QL.PlayerDungeon() -> area | nil (inside an instance only)
-- Every change fires DUNGEON_ROUTE_CHANGED (area).
-- Drawing: QL.DrawDungeonRoute(map, view) on a ZoneMap (Map:ShowDungeon calls it); view.edit turns
-- editing on (click = add, Shift-click = insert, drag a badge = move, right-click = remove).
-- Window: QL.ShowDungeonMapWindow(area), QL.ToggleDungeonMapWindow(); opens by itself in a dungeon
-- (setting dungeonMapAuto) with a "ROUTE LOADED" card (dungeonRouteToast).

local _, QL = ...
local function L(s) return QL.L(s) end
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local REACH = 0.02     -- map units: a point is reached within this distance
local UNDO_MAX = 20

-- Data ---------------------------------------------------------------------------------------------

local function store(area, create)
	local db = QL.DB()
	if type(db.dungeonRoutes) ~= "table" then
		if not create then return nil end
		db.dungeonRoutes = {}
	end
	local d = db.dungeonRoutes[area]
	if type(d) ~= "table" then
		if not create then return nil end
		d = { routes = {} }
		db.dungeonRoutes[area] = d
	end
	if type(d.routes) ~= "table" then d.routes = {} end
	return d
end

local function changed(area) QL.Fire("DUNGEON_ROUTE_CHANGED", area) end

local undo = {}       -- [area] = { {name, points copy}, ... } this session
local progress = {}   -- [area] = index of the next point, this session

local function copyPoints(points)
	local out = {}
	for i, p in ipairs(points or {}) do out[i] = { p[1], p[2], p[3], p[4] } end
	return out
end

-- The creatures living in a dungeon (Data.lua index.dungeonNpcs: their zone is it), the likely
-- bosses first: rank (boss, rare elite, elite), then level. The database gives no places inside
-- dungeons, so a boss is put on the map by linking it to a route point (QL.DRouteSetBoss).
--   -> { {npc, name, level, rank, elite}, ... }
local creatureCache = {}
QL.On("INDEX_READY", function() creatureCache = {} end)
local RANK_ORDER = { [3] = 4, [2] = 3, [1] = 2, [4] = 1, [0] = 0 }

function QL.DungeonCreatures(area)
	if creatureCache[area] then return creatureCache[area] end
	local ids = QL.index and QL.index.dungeonNpcs and QL.index.dungeonNpcs[area] or {}
	local out, seen = {}, {}
	for _, id in ipairs(ids) do
		local name = QL.N(id, "name")
		if type(name) == "string" and name ~= "" and not seen[name] then
			seen[name] = true
			local rank = tonumber(QL.N(id, "rank")) or 0
			out[#out + 1] = { npc = id, name = name, rank = rank, elite = rank == 1 or rank == 2 or rank == 3,
				level = tonumber(QL.N(id, "maxLevel")) or tonumber(QL.N(id, "minLevel")) }
		end
	end
	table.sort(out, function(a, b)
		local ra, rb = RANK_ORDER[a.rank] or 0, RANK_ORDER[b.rank] or 0
		if ra ~= rb then return ra > rb end
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		return a.name < b.name
	end)
	if QL.index then creatureCache[area] = out end
	return out
end

function QL.DRoutes(area)
	local d = store(area)
	local out = {}
	for name, r in pairs(d and d.routes or {}) do
		if type(r) == "table" then out[#out + 1] = name end
	end
	table.sort(out)
	return out
end

function QL.DRouteActive(area)
	local d = store(area)
	if not d then return nil end
	if d.active and d.routes[d.active] then return d.active end
	local names = QL.DRoutes(area)
	d.active = names[1]
	return d.active
end

function QL.DRouteSelect(area, name)
	local d = store(area)
	if not (d and d.routes[name]) then return false end
	d.active = name
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteNew(area, name)
	local d = store(area, true)
	if not name or name == "" or d.routes[name] then
		local n = 1
		repeat name = L("Route %d"):format(n); n = n + 1 until not d.routes[name]
	end
	d.routes[name] = { points = {}, savedAt = time and time() or 0 }
	d.active = name
	progress[area] = nil
	changed(area)
	return name
end

function QL.DRouteDelete(area, name)
	local d = store(area)
	name = name or (d and d.active)
	if not (d and name and d.routes[name]) then return false end
	d.routes[name] = nil
	if d.active == name then d.active = nil end
	QL.DRouteActive(area)
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteRename(area, old, new)
	local d = store(area)
	if not (d and d.routes[old]) or type(new) ~= "string" or new == "" or d.routes[new] then return nil end
	d.routes[new], d.routes[old] = d.routes[old], nil
	if d.active == old then d.active = new end
	changed(area)
	return true
end

function QL.DRoutePoints(area, name)
	local d = store(area)
	name = name or QL.DRouteActive(area)
	local r = d and name and d.routes[name]
	return r and r.points or {}
end

-- the active route, made when there is none (a first click on the map starts "Route 1")
local function activeRoute(area)
	local d = store(area, true)
	local name = QL.DRouteActive(area) or QL.DRouteNew(area)
	return d.routes[name], name
end

local function remember(area, r, name)
	undo[area] = undo[area] or {}
	local list = undo[area]
	list[#list + 1] = { name = name, points = copyPoints(r.points) }
	if #list > UNDO_MAX then table.remove(list, 1) end
end

local function clamp(v) return math.max(0, math.min(1, v)) end

function QL.DRouteAdd(area, floor, x, y, at)
	if type(floor) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
	local r, name = activeRoute(area)
	remember(area, r, name)
	local p = { floor, clamp(x), clamp(y) }
	if at and at >= 1 and at <= #r.points then table.insert(r.points, at, p) else r.points[#r.points + 1] = p; at = #r.points end
	r.savedAt = time and time() or r.savedAt
	changed(area)
	return at
end

function QL.DRouteMove(area, i, floor, x, y)
	local r, name = activeRoute(area)
	if not r.points[i] then return false end
	remember(area, r, name)
	r.points[i] = { floor or r.points[i][1], clamp(x), clamp(y), r.points[i][4] }
	changed(area)
	return true
end

-- link a boss (a creature id) to a point of the active route, or unlink it (npc nil)
function QL.DRouteSetBoss(area, i, npc)
	local r, name = activeRoute(area)
	local p = r.points[i]
	if not p then return false end
	remember(area, r, name)
	p[4] = tonumber(npc)
	changed(area)
	return true
end

function QL.DRouteRemove(area, i)
	local r, name = activeRoute(area)
	if not r.points[i] then return false end
	remember(area, r, name)
	table.remove(r.points, i)
	if progress[area] and progress[area] > i then progress[area] = progress[area] - 1 end
	changed(area)
	return true
end

function QL.DRouteClear(area)
	local r, name = activeRoute(area)
	if #r.points == 0 then return false end
	remember(area, r, name)
	r.points = {}
	progress[area] = nil
	changed(area)
	return true
end

function QL.DRouteUndo(area)
	local list = undo[area]
	local last = list and table.remove(list)
	if not last then return false end
	local d = store(area, true)
	local r = d.routes[last.name]
	if not r then return false end
	r.points = last.points
	d.active = last.name
	changed(area)
	return true
end

-- the piece (between two points on this floor) nearest a spot: insert there (returns the index
-- of the piece's second point); nil without a piece on the floor
function QL.DRouteNearestPiece(points, floor, x, y)
	local best, bestD
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if a[1] == floor and b[1] == floor then
			local dx, dy = b[2] - a[2], b[3] - a[3]
			local len2 = dx * dx + dy * dy
			local t = len2 > 0 and math.max(0, math.min(1, ((x - a[2]) * dx + (y - a[3]) * dy) / len2)) or 0
			local px, py = a[2] + dx * t, a[3] + dy * t
			local d = (x - px) ^ 2 + (y - py) ^ 2
			if not bestD or d < bestD then best, bestD = i, d end
		end
	end
	return best
end

function QL.DRouteProgress(area)
	local n = #QL.DRoutePoints(area)
	local i = progress[area] or 1
	return math.max(1, math.min(i, math.max(1, n)))
end

function QL.DRouteStep(area, d)
	local n = #QL.DRoutePoints(area)
	if n == 0 then return 1 end
	progress[area] = math.max(1, math.min(n, QL.DRouteProgress(area) + (d or 1)))
	changed(area)
	return progress[area]
end

-- With a position: the next point is reached within REACH (then the one after it is next); a later
-- point already reached on the same floor (a skipped bit) moves it on too.
function QL.DRouteNext(area, floor, x, y)
	local points = QL.DRoutePoints(area)
	local i = QL.DRouteProgress(area)
	if #points == 0 or type(x) ~= "number" then return i end
	local before = i
	for j = #points, i, -1 do
		local p = points[j]
		if p[1] == floor and (p[2] - x) ^ 2 + (p[3] - y) ^ 2 <= REACH * REACH then
			i = math.min(#points, j + 1)
			break
		end
	end
	progress[area] = i
	if i ~= before then changed(area) end
	return i
end

function QL.ResetDungeonRouteSession()
	undo, progress = {}, {}
end

-- The dungeon you are in (inside an instance only): the instance's name, else the map's area.
function QL.PlayerDungeon()
	local okI, inside = pcall(IsInInstance or function() return false end)
	if not (okI and (inside == true or inside == 1)) then return nil end
	local okN, name = pcall(GetInstanceInfo or function() return nil end)
	if okN and type(name) == "string" then
		local low = name:lower()
		for _, d in ipairs(QL.DungeonList and QL.DungeonList() or {}) do
			if d.name:lower() == low then return d.area end
		end
	end
	local map = QL.PlayerPosition and QL.PlayerPosition()
	local area = map and QL.AreaForMap and QL.AreaForMap(map)
	return area and QL.DungeonAreaOf and QL.DungeonAreaOf(area) or nil
end

-- Drawing on a ZoneMap ------------------------------------------------------------------------------

local function parts(map)
	if map.droute then return map.droute end
	local dr = { lines = {}, dots = {}, arrows = {}, badges = {}, marks = {} }
	dr.layer = CreateFrame("Frame", nil, map.pinLayer)
	dr.layer:SetAllPoints(map.pinLayer)
	dr.layer:SetFrameLevel(map.pinLayer:GetFrameLevel() + 2)
	map.droute = dr
	return dr
end

local function lineOf(dr, n)
	local l = dr.lines[n]
	if not l then
		if not dr.layer.CreateLine then return nil end
		l = dr.layer:CreateLine(nil, "ARTWORK")
		dr.lines[n] = l
	end
	l:Show()
	return l
end

local function texOf(dr, kind, n)
	local pool = kind == "arrow" and dr.arrows or dr.dots
	local t = pool[n]
	if not t then
		t = dr.layer:CreateTexture(nil, "ARTWORK")
		t:SetTexture(MEDIA .. (kind == "arrow" and "arrow" or "disc"))
		pool[n] = t
	end
	t:Show()
	return t
end

-- the cursor on the map box, 0-1 (nil off the box)
function QL.DungeonMapCursor(map)
	if not (GetCursorPosition and map.box and map.w and map.w > 0) then return nil end
	local cx, cy = GetCursorPosition()
	local s = map.box:GetEffectiveScale() or 1
	local left, top = map.box:GetLeft(), map.box:GetTop()
	if not (cx and left and top) then return nil end
	local x, y = (cx / s - left) / map.w, (top - cy / s) / map.h
	if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return x, y
end

local function badgeOf(map, dr, n)
	local b = dr.badges[n]
	if b then return b end
	local T, C = QL.Theme, QL.Theme.C
	b = CreateFrame("Button", nil, dr.layer)
	b:SetSize(20, 20)
	b:SetFrameLevel(dr.layer:GetFrameLevel() + 4)
	b.halo = b:CreateTexture(nil, "BACKGROUND")
	b.halo:SetTexture(MEDIA .. "disc")
	b.halo:SetPoint("CENTER")
	b.halo:SetSize(34, 34)
	b.disc = b:CreateTexture(nil, "ARTWORK")
	b.disc:SetTexture(MEDIA .. "disc")
	b.disc:SetAllPoints(b)
	b.ring = b:CreateTexture(nil, "OVERLAY")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetAllPoints(b)
	b.ring:SetVertexColor(1, 1, 1, 0.9)
	b.text = T.Text(b, 10, C.text, "OVERLAY", true)
	b.text:SetPoint("CENTER", 0, 0)
	b.text:SetJustifyH("CENTER")
	-- a boss's look: its frozen 3D face in a framed square, the number in a corner chip, its name
	-- under it (the skull where the client gives no model)
	b.face = CreateFrame("Frame", nil, b)
	b.face:SetAllPoints(b)
	b.face.bg = T.Fill(b.face, C.canvas)
	b.face.skull = b.face:CreateTexture(nil, "ARTWORK")
	b.face.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
	b.face.skull:SetPoint("CENTER")
	b.face.skull:SetSize(26, 26)
	b.face.model = QL.NewCreatureModel and QL.NewCreatureModel(b.face)
	if b.face.model then
		b.face.model:SetPoint("TOPLEFT", 2, -2)
		b.face.model:SetPoint("BOTTOMRIGHT", -2, 2)
	end
	b.face.edge = CreateFrame("Frame", nil, b.face)
	b.face.edge:SetAllPoints(b.face)
	b.face.edge:SetFrameLevel(b.face:GetFrameLevel() + 3)
	b.face.lines = {}
	for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do b.face.lines[i] = T.Line(b.face.edge, C.accent, side, 2) end
	b.chip = CreateFrame("Frame", nil, b)
	b.chip:SetSize(18, 18)
	b.chip:SetPoint("TOPLEFT", b, "TOPLEFT", -7, 7)
	b.chip:SetFrameLevel(b:GetFrameLevel() + 8)
	b.chip.disc = b.chip:CreateTexture(nil, "ARTWORK")
	b.chip.disc:SetTexture(MEDIA .. "disc")
	b.chip.disc:SetAllPoints(b.chip)
	b.chip.text = T.Text(b.chip, 10, C.text, "OVERLAY", true)
	b.chip.text:SetPoint("CENTER", 0, 0)
	b.chip.text:SetJustifyH("CENTER")
	b.name = T.Text(b, 11, C.text, "OVERLAY", true)
	b.name:SetPoint("TOP", b, "BOTTOM", 0, -3)
	b.name:SetJustifyH("CENTER")
	if b.name.SetShadowColor then b.name:SetShadowColor(0, 0, 0, 1); b.name:SetShadowOffset(1, -1) end
	if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnClick", function(self, button)
		local view = map.dungeonView
		if not view then return end
		if button == "RightButton" then
			if view.edit then QL.DRouteRemove(view.area, self.index) end
			return
		end
		if self.justDragged then self.justDragged = nil; return end
		-- while editing: who is here (a boss on this point); else it becomes the next point
		if view.edit then
			QL.ShowBossPicker(self, view.area, self.index)
			return
		end
		local cur = QL.DRouteProgress(view.area)
		QL.DRouteStep(view.area, self.index - cur)
	end)
	b:SetScript("OnDragStart", function(self)
		if map.dungeonView and map.dungeonView.edit then self.dragging = true end
	end)
	b:SetScript("OnDragStop", function(self)
		if not self.dragging then return end
		self.dragging = nil
		self.justDragged = true
		local view = map.dungeonView
		local x, y = QL.DungeonMapCursor(map)
		if view and x then QL.DRouteMove(view.area, self.index, view.floor, x, y) end
	end)
	b:SetScript("OnUpdate", function(self)
		if not self.dragging then return end
		local x, y = QL.DungeonMapCursor(map)
		if x then
			self:ClearAllPoints()
			self:SetPoint("CENTER", dr.layer, "TOPLEFT", x * map.w, -y * map.h)
		end
	end)
	b:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		if self.npc then
			if tip.SetPortrait then pcall(tip.SetPortrait, tip, self.npc) end
			tip:AddLine(self.bossName or "?", 1, 1, 1)
			local lv = tonumber(QL.N(self.npc, "maxLevel"))
			tip:AddLine(L("Point %d"):format(self.index) .. (lv and ("  ·  " .. L("Lv %d"):format(lv)) or ""), 0.8, 0.8, 0.8)
		else
			tip:AddLine(L("Point %d"):format(self.index), 1, 1, 1)
		end
		local view = map.dungeonView
		if view and view.edit then
			tip:AddLine(L("Click: choose who is here. Drag: move it. Right-click: remove it."), 0.7, 0.7, 0.7, true)
		else
			tip:AddLine(L("Click: make it the next point."), 0.7, 0.7, 0.7, true)
		end
		tip:Show()
	end)
	b:SetScript("OnLeave", function() QL.Tip():Hide() end)
	dr.badges[n] = b
	return b
end

-- a click on the map while editing: add a point (Shift: into the nearest piece)
function QL.DungeonMapClick(map, x, y, button, shift)
	local view = map.dungeonView
	if not (view and view.edit and x and y) then return false end
	if button == "RightButton" then return false end
	local at
	if shift then at = QL.DRouteNearestPiece(QL.DRoutePoints(view.area), view.floor, x, y) end
	QL.DRouteAdd(view.area, view.floor, x, y, at)
	return true
end

local function hookClicks(map)
	if map.dungeonClicks or not map.box then return end
	map.dungeonClicks = true
	map.box:EnableMouse(true)
	map.box:SetScript("OnMouseUp", function(_, button)
		local x, y = QL.DungeonMapCursor(map)
		QL.DungeonMapClick(map, x, y, button, IsShiftKeyDown and IsShiftKeyDown())
	end)
end

function QL.HideDungeonRoute(map)
	local dr = map.droute
	if not dr then return end
	for _, l in ipairs(dr.lines) do l:Hide() end
	for _, t in ipairs(dr.dots) do t:Hide() end
	for _, t in ipairs(dr.arrows) do t:Hide() end
	for _, b in ipairs(dr.badges) do b:Hide() end
	for _, m in ipairs(dr.marks) do m:Hide() end
	dr.layer:Hide()
end

local function markOf(dr, n)
	local m = dr.marks[n]
	if not m then
		local T, C = QL.Theme, QL.Theme.C
		m = CreateFrame("Frame", nil, dr.layer)
		m:SetSize(70, 18)
		m.bg = T.Fill(m, { C.card[1], C.card[2], C.card[3], 0.9 })
		T.Border(m, C.accent)
		m.text = T.Text(m, 10, C.text, nil, true)
		m.text:SetPoint("CENTER")
		m.text:SetJustifyH("CENTER")
		dr.marks[n] = m
	end
	m:Show()
	return m
end

function QL.DrawDungeonRoute(map, view)
	if not (map and view and map.w) then return end
	if not map.compact then hookClicks(map) end
	local dr = parts(map)
	dr.layer:Show()
	local points = QL.DRoutePoints(view.area)
	local nextIndex = QL.DRouteProgress(view.area)
	local w, h = map.w, map.h
	local style, width = "glow", 1
	if QL.RouteLineLook then style, width = QL.RouteLineLook() end
	local nl, nd, na, nb, nm = 0, 0, 0, 0, 0
	local T, C = QL.Theme, QL.Theme.C
	for i, p in ipairs(points) do
		local prev = points[i - 1]
		-- the line from the point before (both on this floor); a line already passed is faded
		if prev and prev[1] == view.floor and p[1] == view.floor then
			local c, fade = C.accent, 1
			if QL.RouteLineColor then c, fade = QL.RouteLineColor(i < nextIndex and 3 or (i == nextIndex and 1 or 2)) end
			fade = fade or 1
			if i < nextIndex then fade = fade * 0.45 end
			for _, piece in ipairs(QL.RouteStrokePieces(prev[2] * w, -prev[3] * h, p[2] * w, -p[3] * h, style, width * 0.8, 0)) do
				if piece.kind == "line" then
					nl = nl + 1
					local l = lineOf(dr, nl)
					if l then
						l:SetThickness(piece.thick)
						l:SetColorTexture(c[1], c[2], c[3], piece.alpha * fade)
						l:SetStartPoint("TOPLEFT", dr.layer, piece.x1, piece.y1)
						l:SetEndPoint("TOPLEFT", dr.layer, piece.x2, piece.y2)
					end
				else
					local t
					if piece.kind == "dot" then nd = nd + 1; t = texOf(dr, "dot", nd)
					else na = na + 1; t = texOf(dr, "arrow", na); if t.SetRotation then t:SetRotation(piece.angle or 0) end end
					t:SetSize(piece.size, piece.size)
					t:SetVertexColor(c[1], c[2], c[3], piece.alpha * fade)
					t:ClearAllPoints()
					t:SetPoint("CENTER", dr.layer, "TOPLEFT", piece.x, piece.y)
				end
			end
		end
		if p[1] == view.floor then
			nb = nb + 1
			local b = badgeOf(map, dr, nb)
			b.index = i
			local c = i == nextIndex and C.accent or (i < nextIndex and T.STATUS.done or C.accent2)
			local boss = tonumber(p[4])
			b.npc = boss
			if boss then
				-- a boss: its face, larger, with its name; passed ones dimmed
				local size = map.compact and 40 or 46
				b:SetSize(size, size)
				b.disc:Hide(); b.ring:Hide(); b.text:Hide()
				b.face:Show()
				local face = b.face.model and QL.SetCreatureModel and QL.SetCreatureModel(b.face.model, boss, 1.05, true)
				if not face and b.face.model then b.face.model:Hide(); b.face.model.npcId = nil end
				b.face.skull:SetShown(not face)
				for _, ln in ipairs(b.face.lines) do T.Color(ln, { c[1], c[2], c[3], 1 }) end
				b.face:SetAlpha(i < nextIndex and 0.55 or 1)
				b.chip:Show()
				b.chip.disc:SetVertexColor(c[1], c[2], c[3], 1)
				b.chip.text:SetText(tostring(i))
				local name = QL.N(boss, "name")
				b.bossName = type(name) == "string" and name or ("#" .. boss)
				b.name:SetText(b.bossName)
				b.name:Show()
				b.halo:SetSize(size + 26, size + 26)
			else
				b:SetSize(20, 20)
				b.face:Hide(); b.chip:Hide(); b.name:Hide()
				b.disc:Show(); b.ring:Show(); b.text:Show()
				b.text:SetText(tostring(i))
				b.disc:SetVertexColor(c[1], c[2], c[3], i < nextIndex and 0.6 or 1)
				b.bossName = nil
				b.halo:SetSize(34, 34)
			end
			b.halo:SetVertexColor(c[1], c[2], c[3], 0.35)
			b.halo:SetShown(i == nextIndex)
			b:ClearAllPoints()
			b:SetPoint("CENTER", dr.layer, "TOPLEFT", p[2] * w, -p[3] * h)
			b:Show()
			-- the route goes on (or comes in) on another floor
			local nxt = points[i + 1]
			if nxt and nxt[1] ~= view.floor then
				nm = nm + 1
				local m = markOf(dr, nm)
				m.text:SetText("→ " .. L("Floor %d"):format(nxt[1]))
				m:ClearAllPoints()
				m:SetPoint("TOP", b, "BOTTOM", 0, -2)
			end
			if prev and prev[1] ~= view.floor then
				nm = nm + 1
				local m = markOf(dr, nm)
				m.text:SetText(L("Floor %d"):format(prev[1]) .. " →")
				m:ClearAllPoints()
				m:SetPoint("BOTTOM", b, "TOP", 0, 2)
			end
		end
	end
	for i = nl + 1, #dr.lines do dr.lines[i]:Hide() end
	for i = nd + 1, #dr.dots do dr.dots[i]:Hide() end
	for i = na + 1, #dr.arrows do dr.arrows[i]:Hide() end
	for i = nb + 1, #dr.badges do dr.badges[i]:Hide() end
	for i = nm + 1, #dr.marks do dr.marks[i]:Hide() end
	local bosses = 0
	for k = 1, nb do if dr.badges[k].npc then bosses = bosses + 1 end end
	map.dungeonDrawn = { badges = nb, lines = nl, marks = nm, next = nextIndex, total = #points, bosses = bosses }
end

-- Who is here: a list of the dungeon's creatures (likely bosses first) beside a point; a pick
-- links it to the point (its face then shows on the map), "No boss" unlinks it.
local picker

local function buildPicker()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageBossPicker", UIParent)
	f:SetSize(250, 330)
	f:SetFrameStrata("DIALOG")
	f:EnableMouse(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	T.Fill(f, C.bg)
	T.Border(f, C.accent)
	f.title = T.Text(f, 12, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", 12, -10)
	f.sub = T.Text(f, 10, C.muted)
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
	f.sub:SetPoint("RIGHT", f, "RIGHT", -30, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -4, -4)
	f.list = T.Scroll(f)
	f.list:SetPoint("TOPLEFT", 4, -46)
	f.list:SetPoint("BOTTOMRIGHT", -4, 6)
	f.rows = {}
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageBossPicker") end
	f:Hide()
	return f
end

local function pickerRow(f, i)
	local r = f.rows[i]
	if r then return r end
	local T, C = QL.Theme, QL.Theme.C
	r = CreateFrame("Button", nil, f.list.child)
	r:SetHeight(26)
	r:SetPoint("TOPLEFT", f.list.child, "TOPLEFT", 0, -(i - 1) * 26)
	r:SetPoint("RIGHT", f.list, "RIGHT", 0, 0)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.title = T.Text(r, 11, C.text, nil, true)
	r.title:SetPoint("LEFT", 10, 0)
	r.title:SetPoint("RIGHT", r, "RIGHT", -70, 0)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -10, 0)
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		if self.npc then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			if tip.SetPortrait then pcall(tip.SetPortrait, tip, self.npc) end
			tip:AddLine(self.title:GetText() or "", 1, 1, 1)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	r:SetScript("OnClick", function(self)
		QL.DRouteSetBoss(f.area, f.index, self.npc)
		f:Hide()
	end)
	f.rows[i] = r
	return r
end

function QL.ShowBossPicker(anchor, area, index)
	if not picker then
		local ok, f = pcall(buildPicker)
		if not ok then QL.Debug("boss picker: " .. tostring(f)); return end
		picker = f
		QL.bossPicker = f
	end
	local f = picker
	local T, C = QL.Theme, QL.Theme.C
	f.area, f.index = area, index
	f.title:SetText(L("Who is here? Point %d"):format(index))
	local list = QL.DungeonCreatures(area)
	f.sub:SetText(#list > 0 and L("Likely bosses first (elites, then by level).") or L("The database knows no creatures in this dungeon."))
	local n = 1
	local none = pickerRow(f, 1)
	none.npc = nil
	none.title:SetText(L("No boss"))
	none.title:SetTextColor(unpack(C.muted))
	none.sub:SetText("")
	none:Show()
	for _, c in ipairs(list) do
		n = n + 1
		local r = pickerRow(f, n)
		r.npc = c.npc
		r.title:SetText(c.name)
		r.title:SetTextColor(unpack(c.elite and C.text or C.muted))
		local parts = {}
		if c.level then parts[#parts + 1] = L("Lv %d"):format(c.level) end
		if c.rank == 3 then parts[#parts + 1] = L("Boss") elseif c.elite then parts[#parts + 1] = L("Elite") end
		r.sub:SetText(table.concat(parts, " · "))
		r:Show()
	end
	for i = n + 1, #f.rows do f.rows[i]:Hide() end
	f.list:SetContentHeight(n * 26 + 4)
	f:ClearAllPoints()
	f:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
	f:Show()
end

-- The route bar under the Dungeons tab's map ------------------------------------------------------

local function confirm(title, text, fn)
	if QL.Theme.Confirm then QL.Theme.Confirm(title, text, L("Yes"), fn) else fn() end
end

function QL.DungeonRouteBar(map)
	if map.routeBar then return map.routeBar end
	local T, C = QL.Theme, QL.Theme.C
	local bar = CreateFrame("Frame", nil, map.footFrame)
	bar:SetPoint("TOPLEFT", 12, -5)
	bar:SetPoint("TOPRIGHT", -12, -5)
	bar:SetHeight(26)
	local function area() return map.dungeonView and map.dungeonView.area end
	local function redraw() if QL.RenderWindow then QL.RenderWindow(false) end end
	local x = 0
	local function button(w, key, fn, tipKey)
		local b = T.Button(bar, w, 24)
		b:SetPoint("LEFT", x, 0)
		x = x + w + 4
		b.key, b.tipKey = key, tipKey
		b:SetScript("OnClick", function() if area() then fn(area()) end end)
		if tipKey then
			local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
			b:SetScript("OnEnter", function(self)
				if enter then enter(self) end
				local tip = QL.Tip()
				tip:SetOwner(self, "ANCHOR_TOP")
				tip:AddLine(L(self.key), 1, 1, 1)
				tip:AddLine(L(self.tipKey), 0.7, 0.7, 0.7, true)
				tip:Show()
			end)
			b:SetScript("OnLeave", function(self) if leave then leave(self) end; QL.Tip():Hide() end)
		end
		return b
	end
	local function cycle(a, d)
		local names = QL.DRoutes(a)
		if #names < 2 then return end
		local cur = QL.DRouteActive(a)
		local i = 1
		for n, name in ipairs(names) do if name == cur then i = n end end
		QL.DRouteSelect(a, names[(i - 1 + d) % #names + 1])
	end
	bar.prev = button(20, "‹", function(a) cycle(a, -1) end)
	bar.name = T.Text(bar, 11, C.text, nil, true)
	bar.name:SetPoint("LEFT", x, 0)
	bar.name:SetWidth(92)
	bar.name:SetJustifyH("CENTER")
	x = x + 96
	bar.next = button(20, "›", function(a) cycle(a, 1) end)
	bar.new = button(44, "New", function(a) QL.DRouteNew(a) end, "A new, empty route for this dungeon; the one shown now is kept.")
	bar.edit = button(64, "Edit", function()
		map.dungeonView.edit = not map.dungeonView.edit
		redraw()
	end, "Click on the map to add a point, Shift-click to put one between two, drag a point to move it, right-click to remove it.")
	bar.undo = button(48, "Undo", function(a) QL.DRouteUndo(a) end, "Takes back the last change.")
	bar.clear = button(54, "Clear", function(a)
		confirm(L("CLEAR ROUTE"), L("Remove every point of this route?"), function() QL.DRouteClear(a) end)
	end, "Removes every point (Undo brings them back).")
	bar.delete = button(44, "Delete", function(a)
		local name = QL.DRouteActive(a)
		if not name then return end
		confirm(L("DELETE ROUTE"), L("Delete the route \"%s\"?"):format(name), function() QL.DRouteDelete(a, name) end)
	end, "Deletes this route for good.")
	map.routeBar = bar
	return bar
end

function QL.RefreshDungeonRouteBar(map)
	local bar = QL.DungeonRouteBar(map)
	local view = map.dungeonView
	local a = view and view.area
	bar:Show()
	local names = a and QL.DRoutes(a) or {}
	local name = a and QL.DRouteActive(a)
	local n = a and #QL.DRoutePoints(a) or 0
	bar.name:SetText(name and (name .. " (" .. n .. ")") or L("No route yet"))
	bar.prev:SetAlpha(#names > 1 and 1 or 0.35)
	bar.next:SetAlpha(#names > 1 and 1 or 0.35)
	for _, b in ipairs({ bar.prev, bar.next, bar.new, bar.edit, bar.undo, bar.clear, bar.delete }) do
		b:SetLabel(L(b.key))
	end
	bar.edit:SetActive(view and view.edit or false)
	bar.undo:SetAlpha(undo[a] and #undo[a] > 0 and 1 or 0.35)
	bar.clear:SetAlpha(n > 0 and 1 or 0.35)
	bar.delete:SetAlpha(name and 1 or 0.35)
end

-- The map window while you play ---------------------------------------------------------------------

local win

local function savePoint(f)
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then
		QL.DB().dungeonMapPoint = { left, top, f:GetWidth(), f:GetHeight() }
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
end

local function hasPosition()
	local map, x = QL.PlayerPosition and QL.PlayerPosition()
	return map ~= nil and x ~= nil
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageDungeonMap", UIParent)
	local pt = QL.DB().dungeonMapPoint
	local w = type(pt) == "table" and tonumber(pt[3]) or 520
	local h = type(pt) == "table" and tonumber(pt[4]) or 400
	f:SetSize(math.max(400, math.min(900, w)), math.max(300, math.min(650, h)))
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40)
	end
	f:SetFrameStrata("MEDIUM")
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetResizable then f:SetResizable(true) end
	if f.SetResizeBounds then pcall(f.SetResizeBounds, f, 400, 300, 900, 650)
	elseif f.SetMinResize then pcall(f.SetMinResize, f, 400, 300); pcall(f.SetMaxResize, f, 900, 650) end
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint(self) end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	f.kicker = T.Text(f, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 14, -10)
	f.title = T.Text(f, 15, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", 14, -24)
	f.title:SetPoint("RIGHT", f, "RIGHT", -40, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -6)
	f.mapBox = CreateFrame("Frame", nil, f)
	f.mapBox:SetPoint("TOPLEFT", 10, -48)
	f.mapBox:SetPoint("BOTTOMRIGHT", -10, 46)
	local ok, m = pcall(QL.ZoneMap.New, f.mapBox, { compact = true })
	if ok then f.map = m end
	-- under the map: floors, the next point (‹ ›), what is known
	f.floorButtons = {}
	f.back = T.Button(f, 26, 24)
	f.back:SetPoint("BOTTOMRIGHT", -44, 12)
	f.back:SetScript("OnClick", function() if f.area then QL.DRouteStep(f.area, -1) end end)
	f.fwd = T.Button(f, 26, 24)
	f.fwd:SetPoint("BOTTOMRIGHT", -12, 12)
	f.fwd:SetScript("OnClick", function() if f.area then QL.DRouteStep(f.area, 1) end end)
	f.back:SetLabel("‹"); f.fwd:SetLabel("›")
	f.step = T.Text(f, 11, C.text, nil, true)
	f.step:SetPoint("RIGHT", f.back, "LEFT", -8, 0)
	f.note = T.Text(f, 10, C.dim)
	f.note:SetPoint("BOTTOMLEFT", 14, 6)
	f.note:SetPoint("RIGHT", f.step, "LEFT", -10, 0)
	f.note:SetJustifyH("LEFT")
	-- resize grip
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -1, 1)
	grip.tex = grip:CreateTexture(nil, "OVERLAY")
	grip.tex:SetTexture(T.WHITE)
	grip.tex:SetAllPoints(grip)
	T.Color(grip.tex, { C.accent[1], C.accent[2], C.accent[3], 0.35 })
	grip:SetScript("OnMouseDown", function() if f.StartSizing then f:StartSizing("BOTTOMRIGHT") end end)
	grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); savePoint(f); QL.RefreshDungeonMapWindow() end)
	-- the player's floor and the next point, a few times a second
	f.clock = 0
	f:SetScript("OnUpdate", function(self, elapsed)
		self.clock = self.clock + (elapsed or 0)
		if self.clock < 0.2 then return end
		self.clock = 0
		QL.RefreshDungeonMapWindow(true)
	end)
	if QL.Theme.RewriteOnFirstShow then QL.Theme.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageDungeonMap") end
	f:Hide()
	return f
end

local function floorButton(f, i)
	local b = f.floorButtons[i]
	if b then return b end
	b = QL.Theme.Button(f, 58, 24)
	b:SetScript("OnClick", function(self)
		f.view.floor = self.floor
		f.view.picked = true
		QL.RefreshDungeonMapWindow()
	end)
	f.floorButtons[i] = b
	return b
end

-- live: the floor follows the player's map (unless a floor was picked by hand), the next point
-- moves on with a position; the map is redrawn only when something changed
function QL.RefreshDungeonMapWindow(tick)
	local f = win
	if not (f and f:IsShown() and f.area and f.map) then return end
	local area = f.area
	local pmap, px, py = QL.PlayerPosition and QL.PlayerPosition()
	local here = QL.DungeonFloorOf and QL.DungeonFloorOf(area, pmap)
	if here and (not f.view.picked or f.view.lastHere ~= here) then
		f.view.floor, f.view.picked = here, nil
	end
	f.view.lastHere = here
	if here and px then QL.DRouteNext(area, here, px, py) end
	local key = table.concat({ tostring(f.view.floor), tostring(QL.DRouteProgress(area)), tostring(#QL.DRoutePoints(area)),
		tostring(QL.DRouteActive(area)), tostring(f.mapBox:GetWidth()), tostring(f.mapBox:GetHeight()) }, ":")
	if tick and key == f.drawnKey then
		pcall(f.map.PlacePlayer, f.map)
		return
	end
	f.drawnKey = key
	f.map:ShowDungeon(f.view, false)
	local floors = QL.DungeonFloors(area)
	local info = QL.DungeonInfo(area)
	local name = QL.DRouteActive(area)
	local n = #QL.DRoutePoints(area)
	f.kicker:SetText(L("DUNGEON MAP") .. (#floors > 1 and ("  ·  " .. L("Floor %d of %d"):format(f.view.floor, #floors)) or ""))
	f.title:SetText((info and info.name or "?") .. (name and ("  ·  " .. name) or ""))
	f.step:SetText(n > 0 and L("Point %d/%d"):format(QL.DRouteProgress(area), n) or "")
	f.back:SetShown(n > 0); f.fwd:SetShown(n > 0)
	if n == 0 then
		f.note:SetText(L("No route for this dungeon yet: draw one on the Dungeons tab's map."))
	elseif not here and QL.PlayerDungeon() ~= area then
		f.note:SetText(L("You are not in this dungeon now: move the next point on with ‹ ›."))
	elseif not px then
		f.note:SetText(L("The game does not show your position here: move the next point on with ‹ ›."))
	else
		f.note:SetText(L("The next point moves on as you reach it."))
	end
	-- floor buttons over the map's bottom left
	local bi = 0
	if #floors > 1 then
		for i = 1, #floors do
			bi = bi + 1
			local b = floorButton(f, bi)
			b.floor = i
			b:SetLabel(L("Floor %d"):format(i))
			b:SetActive(i == f.view.floor)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", f.mapBox, "TOPLEFT", 6 + (i - 1) * 62, -6)
			b:SetFrameLevel(f.mapBox:GetFrameLevel() + 60)
			b:Show()
		end
	end
	for i = bi + 1, #f.floorButtons do f.floorButtons[i]:Hide() end
end

function QL.ShowDungeonMapWindow(area)
	area = area or QL.PlayerDungeon() or QL.DB().dungeonsArea
	if type(area) ~= "number" then
		QL.Print(L("Open a dungeon on the Dungeons tab, or go into one."), "info")
		return false
	end
	if not win then
		local ok, f = pcall(build)
		if not ok then QL.Debug("dungeon map window: " .. tostring(f)); return false end
		win = f
		QL.dungeonMapWindow = f
	end
	if win.area ~= area then win.view = { area = area } end
	win.area = area
	win.drawnKey = nil
	win:Show()
	QL.RefreshDungeonMapWindow()
	return true
end

function QL.ToggleDungeonMapWindow(area)
	if win and win:IsShown() and (not area or win.area == area) then win:Hide(); return end
	QL.ShowDungeonMapWindow(area)
end

QL.On("DUNGEON_ROUTE_CHANGED", function(area)
	if win and win:IsShown() and win.area == area then win.drawnKey = nil; QL.RefreshDungeonMapWindow() end
	local zm = QL.zoneMapWidget
	if zm and zm.dungeonView and zm.dungeonView.area == area and QL.RenderWindow then QL.RenderWindow(false) end
end)

-- Entering a dungeon --------------------------------------------------------------------------------
-- The route of the dungeon you walk into is loaded: the map window opens (setting dungeonMapAuto)
-- and a card says which route (dungeonRouteToast). Once per entry.

local lastEntered
function QL.CheckDungeonEntry()
	local area = QL.PlayerDungeon()
	if area == lastEntered then return area end
	lastEntered = area
	if not area then return nil end
	local db = QL.DB()
	local info = QL.DungeonInfo and QL.DungeonInfo(area)
	local name = QL.DRouteActive(area)
	local n = #QL.DRoutePoints(area)
	progress[area] = nil
	if db.dungeonMapAuto ~= false then QL.ShowDungeonMapWindow(area) end
	if db.dungeonRouteToast ~= false and QL.Toast then
		local dname = info and info.name or "?"
		local text = name and n > 0 and L("%s · %s (%d points)"):format(dname, name, n)
			or L("%s: no route yet. Draw one on the Dungeons tab's map."):format(dname)
		pcall(QL.Toast, text, name and n > 0 and "success" or "info", {
			head = name and n > 0 and L("ROUTE LOADED") or L("DUNGEON"),
			onClick = function() QL.ShowDungeonMapWindow(area) end,
		})
	end
	QL.lastDungeonEntry = { area = area, route = name, points = n }
	return area
end

for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
	QL.Event(ev, function()
		if C_Timer and C_Timer.After then C_Timer.After(1, function() pcall(QL.CheckDungeonEntry) end)
		else pcall(QL.CheckDungeonEntry) end
	end)
end
