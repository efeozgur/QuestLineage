-- The zone map: when a zone is picked on the Zones tab, the middle of the window shows that zone's
-- map (the game's own map art: the base tiles of the uiMap's art layer and the explored overlays,
-- as the world map draws them) in a framed, softly vignetted box, with a pin for every quest you
-- can do there now: where to pick it up, where its objectives are, where to hand it in.
--
--   QL.ZoneMapPins(area, ctx) -> { { x, y, ids = {...}, status }, ... } (pure; quests at one spot share a pin)
--   QL.ZoneMap.New(parent) -> map; map:Show(area, ctx, focusId, animate), map:Hide()
--
-- Pins: ready to hand in (yellow), in your log (blue), available (accent), level too low (small,
-- grey). Hover: the quests; click: open the quest beside the map (the map stays) and point the
-- arrow. The player's dot pulses while you are in the zone. Map art APIs are not verified on every
-- client build, so every call is guarded; without art the box keeps a plain grid and the pins.

local _, QL = ...

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local PIN_ORDER = { ready = 1, active = 2, available = 3, toolow = 4 }
local MERGE = 0.014 -- quests closer than this (map fraction) share a pin

local function L(s) return QL.L(s) end

-- Pins ------------------------------------------------------------------------------------------------

-- The point of a target on this map nearest the middle of its points there (objectives spread
-- over a field get one pin in it, not at its edge).
local function spotOn(target, uiMap)
	if not target or type(target.points) ~= "table" then return nil end
	local on = {}
	for _, p in ipairs(target.points) do
		if p.map == uiMap and p.x >= 0 and p.x <= 1 and p.y >= 0 and p.y <= 1 then on[#on + 1] = p end
	end
	if #on == 0 then return nil end
	local cx, cy = 0, 0
	for _, p in ipairs(on) do cx = cx + p.x; cy = cy + p.y end
	cx, cy = cx / #on, cy / #on
	local best, bd
	for _, p in ipairs(on) do
		local d = (p.x - cx) ^ 2 + (p.y - cy) ^ 2
		if not bd or d < bd then best, bd = p, d end
	end
	return best
end

-- opts.merge: how close (map fraction) two quests must be to share a pin (the map widget passes
-- about 14 pixels' worth); opts.hidden: states left off the map ({ toolow = true }).
-- -> pins, uiMap, counts (quests placed per state, hidden ones too: the legend shows them)
function QL.ZoneMapPins(area, ctx, opts)
	ctx = ctx or QL.Context()
	local merge = opts and opts.merge or MERGE
	local hidden = opts and opts.hidden or {}
	local keep = opts and opts.keep -- function(row) -> false drops a quest from the pins and the counts
	local uiMap = QL.AreaUiMap(area)
	local pins, counts = {}, { ready = 0, active = 0, available = 0, toolow = 0 }
	if not uiMap then return pins, nil, counts end
	for _, row in ipairs(QL.ZoneQuestRows(area, ctx)) do
		if PIN_ORDER[row.status] and (not keep or keep(row)) then
			local ok, target = pcall(QL.QuestTarget, row.id, ctx)
			local p = ok and spotOn(target, uiMap) or nil
			if p then counts[row.status] = counts[row.status] + 1 elseif not hidden[row.status] then counts.unplaced = (counts.unplaced or 0) + 1 end
			if p and not hidden[row.status] then
				local into
				for _, pin in ipairs(pins) do
					if math.abs(pin.x - p.x) < merge and math.abs(pin.y - p.y) < merge then into = pin; break end
				end
				if into then
					into.ids[#into.ids + 1] = row.id
					if PIN_ORDER[row.status] < PIN_ORDER[into.status] then into.status = row.status end
				else
					pins[#pins + 1] = { x = p.x, y = p.y, ids = { row.id }, status = row.status }
				end
			end
		end
	end
	-- the important ones drawn last (on top)
	table.sort(pins, function(a, b)
		local oa, ob = PIN_ORDER[a.status], PIN_ORDER[b.status]
		if oa ~= ob then return oa > ob end
		if a.y ~= b.y then return a.y < b.y end
		return a.x < b.x
	end)
	return pins, uiMap, counts
end

-- The states hidden on the map (setting zoneMapHidden; "level too low" hidden until shown).
function QL.ZoneMapHidden()
	local h = QL.DB().zoneMapHidden
	if type(h) ~= "table" then return { toolow = true } end
	return h
end

function QL.ToggleZoneMapState(status)
	local new = {}
	for k, v in pairs(QL.ZoneMapHidden()) do new[k] = v end
	new[status] = not new[status] or nil
	QL.DB().zoneMapHidden = new -- always a new table
	if QL.RenderWindow then QL.RenderWindow(false) end
end

local function pinColor(status)
	local T = QL.Theme
	if status == "available" then return T.C.accent end
	return T.STATUS[status] or T.STATUS.locked
end

-- The widget ------------------------------------------------------------------------------------------

QL.ZoneMap = {}
local Map = {}
Map.__index = Map

local function call(obj, method, ...)
	local fn = obj and obj[method]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, obj, ...)
	if ok then return a, b end
	return nil
end

-- opts.compact: the map alone (no heading, no state switches), filling its parent (the zone progress
-- window); it does not become QL.zoneMapWidget (that one is the Zones tab's).
function QL.ZoneMap.New(parent, opts)
	local T, C = QL.Theme, QL.Theme.C
	local self = setmetatable({ tiles = {}, pins = {}, legend = {} }, Map)
	self.compact = opts and opts.compact or nil
	local f = CreateFrame("Frame", nil, parent)
	f:SetAllPoints(parent)
	f:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
	f:EnableMouse(true)
	T.Fill(f, C.canvas)
	self.frame = f

	-- heading: a small label, the zone's name, its level band and counts
	local head = CreateFrame("Frame", nil, f)
	head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
	head:SetHeight(76)
	T.Line(head, C.line, "BOTTOM")
	self.kicker = T.Text(head, 11, C.accent)
	self.kicker:SetPoint("TOPLEFT", 26, -14)
	self.title = T.Text(head, 19, C.text, nil, true)
	self.title:SetPoint("TOPLEFT", self.kicker, "BOTTOMLEFT", 0, -5)
	self.title:SetPoint("RIGHT", head, "RIGHT", -190, 0)
	self.sub = T.Text(head, 12, C.muted)
	self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -5)
	self.sub:SetPoint("RIGHT", head, "RIGHT", -190, 0)
	-- open the game's world map at this zone (its pins are drawn there too)
	self.worldBtn = T.Button(head, 156, 24)
	self.worldBtn:SetPoint("TOPRIGHT", -20, -12)
	self.worldBtn:SetScript("OnClick", function()
		if self.area and QL.OpenZoneOnWorldMap then QL.OpenZoneOnWorldMap(self.area) end
	end)
	self.treeBtn = T.Button(head, 156, 24)
	self.treeBtn:SetPoint("TOPRIGHT", self.worldBtn, "BOTTOMRIGHT", 0, -4)
	self.treeBtn:Hide()

	-- the map box: framed, clipped, vignetted
	local box = CreateFrame("Frame", nil, f)
	box:SetSize(400, 266)
	call(box, "SetClipsChildren", true)
	self.box = box
	T.Glow(box, C.accent)
	-- the canvas the art lies on: the box's own size, or larger and moved while a dungeon map is
	-- zoomed (Map:ApplyZoom); the box clips it
	self.canvas = CreateFrame("Frame", nil, box)
	self.canvas:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
	self.canvas:SetSize(400, 266)
	self.art = CreateFrame("Frame", nil, self.canvas)
	self.art:SetAllPoints(self.canvas)
	self.grid = {}
	for i = 1, 14 do
		local g = box:CreateTexture(nil, "BACKGROUND", nil, 2)
		g:SetTexture(T.WHITE)
		T.Color(g, C.lineSoft)
		self.grid[i] = g
	end
	self.noArt = T.Text(box, 12, C.dim)
	self.noArt:SetPoint("CENTER", 0, 0)
	self.noArt:SetJustifyH("CENTER")
	-- a light tint in the theme's colour over the art, and dark edges
	local over = CreateFrame("Frame", nil, box)
	over:SetAllPoints(box)
	over:SetFrameLevel(box:GetFrameLevel() + 3)
	self.over = over
	self.tint = over:CreateTexture(nil, "BACKGROUND")
	self.tint:SetTexture(T.WHITE)
	self.tint:SetAllPoints(over)
	T.Color(self.tint, { C.canvas[1], C.canvas[2], C.canvas[3], 0.16 })
	local edge = { C.canvas[1], C.canvas[2], C.canvas[3], 0.85 }
	local clear = { C.canvas[1], C.canvas[2], C.canvas[3], 0 }
	local function vignette(p1, p2, horizontal, size, from, to)
		local t = over:CreateTexture(nil, "BORDER")
		t:SetTexture(T.WHITE)
		t:SetPoint(p1); t:SetPoint(p2)
		if horizontal then t:SetWidth(size) else t:SetHeight(size) end
		T.Gradient(t, horizontal and "HORIZONTAL" or "VERTICAL", from, to)
		return t
	end
	vignette("TOPLEFT", "BOTTOMLEFT", true, 46, edge, clear)
	vignette("TOPRIGHT", "BOTTOMRIGHT", true, 46, clear, edge)
	vignette("TOPLEFT", "TOPRIGHT", false, 40, clear, edge)      -- VERTICAL runs bottom to top
	vignette("BOTTOMLEFT", "BOTTOMRIGHT", false, 40, edge, clear)
	T.Border(over, C.line)
	-- pins and the player above everything
	local pinLayer = CreateFrame("Frame", nil, box)
	pinLayer:SetAllPoints(box)
	pinLayer:SetFrameLevel(box:GetFrameLevel() + 6)
	self.pinLayer = pinLayer
	local me = CreateFrame("Frame", nil, pinLayer)
	me:SetSize(30, 30)
	me:SetFrameLevel(pinLayer:GetFrameLevel() + 40)
	me.ring = me:CreateTexture(nil, "ARTWORK")
	me.ring:SetTexture(MEDIA .. "ring")
	me.ring:SetPoint("CENTER")
	me.ring:SetSize(30, 30)
	me.dot = me:CreateTexture(nil, "OVERLAY")
	me.dot:SetTexture(MEDIA .. "disc")
	me.dot:SetPoint("CENTER")
	me.dot:SetSize(11, 11)
	me.dot:SetVertexColor(1, 1, 1, 1)
	me.ring:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.9)
	me:Hide()
	self.me = me

	-- legend under the map
	local foot = CreateFrame("Frame", nil, f)
	foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
	foot:SetHeight(34)
	self.footFrame = foot
	T.Fill(foot, C.header)
	T.Line(foot, C.line, "TOP")
	-- one switch per state: a dot, the state and how many; a click shows or hides those pins
	self.switches = {}
	local prev
	for _, key in ipairs({ "ready", "active", "available", "toolow" }) do
		local b = CreateFrame("Button", nil, foot)
		b:SetHeight(24)
		b.dot = b:CreateTexture(nil, "ARTWORK")
		b.dot:SetTexture(MEDIA .. "disc")
		b.dot:SetSize(8, 8)
		b.dot:SetPoint("LEFT", 6, 0)
		b.text = T.Text(b, 11, C.muted)
		b.text:SetPoint("LEFT", b.dot, "RIGHT", 6, 0)
		b.bg = T.Fill(b, { 0, 0, 0, 0 })
		b.key = key
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", 14, 0) end
		b:SetScript("OnClick", function(btn) QL.ToggleZoneMapState(btn.key) end)
		b:SetScript("OnEnter", function(btn)
			T.Color(btn.bg, C.rowHover)
			local tip = QL.Tip()
			tip:SetOwner(btn, "ANCHOR_TOP")
			tip:AddLine(QL.ZoneMapHidden()[btn.key] and L("Click: show these on the map") or L("Click: hide these on the map"), 1, 1, 1)
			tip:Show()
		end)
		b:SetScript("OnLeave", function(btn) T.Color(btn.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
		self.switches[key] = b
		prev = b
	end
	self.foot = T.Text(foot, 11, C.dim)
	self.foot:SetPoint("RIGHT", foot, "RIGHT", -16, 0)
	self.foot:SetJustifyH("RIGHT")
	if self.compact then
		head:Hide()
		foot:Hide()
	else
		QL.zoneMapWidget = self
	end

	local clock = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		clock = clock + (elapsed or 0)
		self:Animate(clock)
	end)
	self.clockReset = function() clock = 0 end
	f:Hide()
	return self
end

-- Map art ---------------------------------------------------------------------------------------------

function Map:Tile(i)
	local t = self.tiles[i]
	if not t then
		t = self.art:CreateTexture(nil, "BACKGROUND", nil, 1)
		self.tiles[i] = t
	end
	t:ClearAllPoints()
	t:SetVertexColor(1, 1, 1, 1)
	call(t, "SetDesaturation", 0.2)
	t:Show()
	return t
end

-- A C_ namespace function (called plainly, not as a method): its first result, or nil when it is
-- missing or fails.
local function api(ns, name, ...)
	local fn = type(ns) == "table" and ns[name]
	if type(fn) ~= "function" then return nil end
	local ok, a = pcall(fn, ...)
	if ok then return a end
	return nil
end

-- The classic world map's files (Interface\WorldMap\<name>\<name>1..12: 4 x 3 tiles of 256 over a
-- 1002 x 668 map), for a client whose C_Map gives no art.
local MAP_FILES = {
	[1411] = "Durotar", [1412] = "Mulgore", [1413] = "Barrens", [1416] = "Alterac", [1417] = "Arathi",
	[1418] = "Badlands", [1419] = "BlastedLands", [1420] = "Tirisfal", [1421] = "Silverpine",
	[1422] = "WesternPlaguelands", [1423] = "EasternPlaguelands", [1424] = "Hilsbrad", [1425] = "Hinterlands",
	[1426] = "DunMorogh", [1427] = "SearingGorge", [1428] = "BurningSteppes", [1429] = "Elwynn",
	[1430] = "DeadwindPass", [1431] = "Duskwood", [1432] = "LochModan", [1433] = "Redridge",
	[1434] = "Stranglethorn", [1435] = "SwampOfSorrows", [1436] = "Westfall", [1437] = "Wetlands",
	[1438] = "Teldrassil", [1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "ThousandNeedles",
	[1442] = "StonetalonMountains", [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow",
	[1446] = "Tanaris", [1447] = "Aszhara", [1448] = "Felwood", [1449] = "UngoroCrater", [1450] = "Moonglade",
	[1451] = "Silithus", [1452] = "Winterspring", [1453] = "Stormwind", [1454] = "Ogrimmar",
	[1455] = "Ironforge", [1456] = "ThunderBluff", [1457] = "Darnassis", [1458] = "Undercity",
	[1459] = "AlteracValley", [1460] = "WarsongGulch", [1461] = "ArathiBasin",
}
local CLASSIC_LAYER = { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 }

local function artLayer(uiMap)
	local layers = api(C_Map, "GetMapArtLayers", uiMap)
	local l = type(layers) == "table" and layers[1]
	if type(l) == "table" and type(l.layerWidth) == "number" and type(l.layerHeight) == "number"
		and type(l.tileWidth) == "number" and type(l.tileHeight) == "number"
		and l.layerWidth > 0 and l.layerHeight > 0 and l.tileWidth > 0 and l.tileHeight > 0 then
		return l
	end
	return nil
end

-- A map's base art: its layer and tile files, from the client (file ids) or else the classic
-- file paths. -> layer, files | nil, source ("client" | "path" | nil)
function QL.ZoneMapArt(uiMap)
	local layer = artLayer(uiMap)
	local files = api(C_Map, "GetMapArtLayerTextures", uiMap, 1)
	if type(files) == "table" and #files > 0 then return layer or CLASSIC_LAYER, files, "client" end
	-- a dungeon floor without client art: its classic picture files (DungeonMap.lua)
	local tiles = QL.DungeonFloorTiles and QL.DungeonFloorTiles(uiMap)
	if type(tiles) == "table" then return CLASSIC_LAYER, tiles, "dungeon" end -- file ids from the game's tables
	if tiles then
		files = {}
		for i = 1, 12 do files[i] = tiles .. i end
		return CLASSIC_LAYER, files, "dungeon"
	end
	local name = MAP_FILES[uiMap]
	if not name then return layer or CLASSIC_LAYER, nil, nil end
	files = {}
	for i = 1, 12 do files[i] = "Interface\\WorldMap\\" .. name .. "\\" .. name .. i end
	return CLASSIC_LAYER, files, "path"
end

-- A zone's map as a picture that covers a box (Home's cards and the detail panel's header): only the
-- base tiles, scaled to cover the box and cut to it from the middle. Everything is guarded: no art
-- (or no client) draws nothing and :Set returns false, so the text on top stays readable on a plain card.
--   local pic = QL.MapPicture(parent); pic.frame:SetPoint(...)
--   pic:Set(area, w, h, uiMap) -> hasArt   (sizes the frame; w and h are the box in pixels; uiMap given = that map, not the area's)
local Pic = {}
Pic.__index = Pic

function QL.MapPicture(parent)
	local self = setmetatable({ tiles = {} }, Pic)
	local f = CreateFrame("Frame", nil, parent)
	if f.SetClipsChildren then pcall(f.SetClipsChildren, f, true) end
	self.frame = f
	return self
end

function Pic:Set(area, w, h, uiMapGiven)
	for _, t in ipairs(self.tiles) do t:Hide() end
	self.area = area
	if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return false end
	self.frame:SetSize(w, h)
	local uiMap = uiMapGiven or (area and QL.AreaUiMap and QL.AreaUiMap(area))
	if not uiMap or not QL.ZoneMapArt then return false end
	local ok, layer, files = pcall(QL.ZoneMapArt, uiMap)
	if not ok or type(files) ~= "table" or type(layer) ~= "table" then return false end
	local lw, lh, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
	if not (lw and lh and tw and th) or lw <= 0 or lh <= 0 or tw <= 0 or th <= 0 then return false end
	local sc = math.max(w / lw, h / lh)
	local ox, oy = (w - lw * sc) / 2, (h - lh * sc) / 2
	local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
	local n = 0
	for r = 1, rows do
		for c = 1, cols do
			local file = files[(r - 1) * cols + c]
			local x, y = ox + (c - 1) * tw * sc, oy + (r - 1) * th * sc
			-- tiles wholly outside the box are not drawn
			if file and x < w and y < h and x + tw * sc > 0 and y + th * sc > 0 then
				n = n + 1
				local t = self.tiles[n]
				if not t then
					t = self.frame:CreateTexture(nil, "ARTWORK")
					self.tiles[n] = t
				end
				t:ClearAllPoints()
				t:SetTexture(file)
				t:SetTexCoord(0, 1, 0, 1)
				t:SetSize(tw * sc, th * sc)
				t:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
				t:Show()
			end
		end
	end
	return n > 0
end

-- Draws the map's art scaled to the box. Returns true when there was any.
function Map:DrawArt(uiMap, w, h)
	for _, t in ipairs(self.tiles) do t:Hide() end
	local n = 0
	local layer, files = QL.ZoneMapArt(uiMap)
	if not files then return false end
	local lw, lh = layer.layerWidth, layer.layerHeight
	local tw, th = layer.tileWidth, layer.tileHeight
	local s = w / lw
	local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
	for r = 1, rows do
		for c = 1, cols do
			local file = files[(r - 1) * cols + c]
			if file then
				n = n + 1
				local t = self:Tile(n)
				t:SetTexture(file)
				t:SetTexCoord(0, 1, 0, 1)
				t:SetSize(tw * s, th * s)
				t:SetPoint("TOPLEFT", self.art, "TOPLEFT", (c - 1) * tw * s, -(r - 1) * th * s)
			end
		end
	end
	-- explored areas, laid out as the world map lays them (tiles of the layer's tile size; the
	-- last row and column are cut from a power-of-two file)
	local explored = api(C_MapExplorationInfo, "GetExploredMapTextures", uiMap)
	if type(explored) == "table" then
		for _, info in ipairs(explored) do
			local ids = type(info) == "table" and info.fileDataIDs
			local wide = type(info) == "table" and info.numTexturesWide or 0
			local tall = type(info) == "table" and info.numTexturesTall or 0
			if type(ids) == "table" and wide > 0 and tall > 0 then
				for j = 1, tall do
					local ph, fh = th, th
					if j == tall then
						ph = (info.textureHeight or th) % th
						if ph == 0 then ph = th end
						fh = 16
						while fh < ph do fh = fh * 2 end
					end
					for k = 1, wide do
						local pw, fw = tw, tw
						if k == wide then
							pw = (info.textureWidth or tw) % tw
							if pw == 0 then pw = tw end
							fw = 16
							while fw < pw do fw = fw * 2 end
						end
						local file = ids[(j - 1) * wide + k]
						if file then
							n = n + 1
							local t = self:Tile(n)
							t:SetTexture(file)
							t:SetTexCoord(0, pw / fw, 0, ph / fh)
							t:SetSize(pw * s, ph * s)
							t:SetPoint("TOPLEFT", self.art, "TOPLEFT", ((info.offsetX or 0) + tw * (k - 1)) * s, -((info.offsetY or 0) + th * (j - 1)) * s)
							call(t, "SetDrawLayer", "BACKGROUND", 3)
						end
					end
				end
			end
		end
	end
	self.aspect = lw / lh
	return n > 0
end

-- The aspect of a map's art (the world map's 1002 x 668 when unknown).
local function artAspect(uiMap)
	local layer = QL.ZoneMapArt(uiMap)
	return layer.layerWidth / layer.layerHeight
end

-- /ql map [area]: what the client gives for a zone's map art (the player's zone without an area).
function QL.ZoneMapDebug(arg)
	local area = tonumber(arg) or QL.PlayerZone()
	local uiMap = area and QL.AreaUiMap(area)
	QL.Chat(("zone map: area %s · uiMap %s"):format(tostring(area), tostring(uiMap)))
	if not uiMap then return end
	local function has(ns, name) return (type(ns) == "table" and type(ns[name]) == "function") and "yes" or "no" end
	QL.Chat("C_Map.GetMapArtLayers: " .. has(C_Map, "GetMapArtLayers")
		.. " · C_Map.GetMapArtLayerTextures: " .. has(C_Map, "GetMapArtLayerTextures")
		.. " · C_MapExplorationInfo.GetExploredMapTextures: " .. has(C_MapExplorationInfo, "GetExploredMapTextures"))
	local layers = api(C_Map, "GetMapArtLayers", uiMap)
	local l = type(layers) == "table" and layers[1]
	QL.Chat("layers: " .. (type(layers) == "table" and #layers or tostring(layers))
		.. (type(l) == "table" and (" · first %sx%s, tiles %sx%s"):format(tostring(l.layerWidth), tostring(l.layerHeight), tostring(l.tileWidth), tostring(l.tileHeight)) or ""))
	local files = api(C_Map, "GetMapArtLayerTextures", uiMap, 1)
	QL.Chat("textures: " .. (type(files) == "table" and (#files .. " · first " .. tostring(files[1])) or tostring(files)))
	local explored = api(C_MapExplorationInfo, "GetExploredMapTextures", uiMap)
	QL.Chat("explored overlays: " .. (type(explored) == "table" and #explored or tostring(explored)))
	local _, used, source = QL.ZoneMapArt(uiMap)
	QL.Chat("drawn from: " .. tostring(source) .. (source == "path" and (" (" .. tostring(used[1]) .. ")") or ""))
	if QL.WorldPinDebug then QL.WorldPinDebug() end
end

function Map:Grid(on, w, h)
	for i, g in ipairs(self.grid) do
		g:ClearAllPoints()
		if not on then
			g:Hide()
		elseif i <= 7 then
			g:SetPoint("TOPLEFT", self.box, "TOPLEFT", w * i / 8, 0)
			g:SetSize(1, h)
			g:Show()
		else
			g:SetPoint("TOPLEFT", self.box, "TOPLEFT", 0, -h * (i - 7) / 8)
			g:SetSize(w, 1)
			g:Show()
		end
	end
end

-- Pins ------------------------------------------------------------------------------------------------

local function pinTip(pin)
	local tip = QL.Tip()
	tip:SetOwner(pin, "ANCHOR_RIGHT")
	if #pin.ids == 1 then
		QL.FillQuestTooltip(tip, pin.ids[1])
	else
		local T = QL.Theme
		local ctx = QL.Context()
		tip:AddLine(L("%d quests here"):format(#pin.ids), 1, 1, 1)
		for _, id in ipairs(pin.ids) do
			local s = QL.NodeStatus(id, ctx)
			local c = pinColor(s)
			local lvl = QL.QuestLevel(id)
			tip:AddLine((lvl and ("[" .. lvl .. "] ") or "") .. QL.QuestTitle(id) .. "  " .. T.Hex(c) .. L((T.STATUS[s] or T.STATUS.locked)[4]) .. "|r", 0.9, 0.9, 0.9)
		end
	end
	tip:AddLine(L("Click: open the quest beside the map"), 0.5, 0.55, 0.6)
	tip:Show()
end

-- A pin: a small dot in the state's colour on a dark edge (readable on any map art); a white
-- ring and a soft halo only while hovered or selected; a tiny count bubble when quests share it.
-- The button is larger than the dot so it is easy to hit.
function Map:Pin(i)
	local p = self.pins[i]
	if p then return p end
	local T, C = QL.Theme, QL.Theme.C
	p = CreateFrame("Button", nil, self.pinLayer)
	p:SetSize(18, 18)
	p.halo = p:CreateTexture(nil, "BACKGROUND")
	p.halo:SetTexture(MEDIA .. "disc")
	p.halo:SetPoint("CENTER")
	p.edge = p:CreateTexture(nil, "BORDER")
	p.edge:SetTexture(MEDIA .. "disc")
	p.edge:SetPoint("CENTER")
	p.edge:SetVertexColor(0.04, 0.05, 0.07, 0.9)
	p.core = p:CreateTexture(nil, "ARTWORK")
	p.core:SetTexture(MEDIA .. "disc")
	p.core:SetPoint("CENTER")
	p.ring = p:CreateTexture(nil, "OVERLAY")
	p.ring:SetTexture(MEDIA .. "ring")
	p.ring:SetPoint("CENTER")
	p.ring:SetVertexColor(1, 1, 1, 0.95)
	local badge = CreateFrame("Frame", nil, p)
	badge:SetSize(13, 13)
	badge:SetPoint("CENTER", p, "CENTER", 7, 6)
	badge.bg = badge:CreateTexture(nil, "ARTWORK")
	badge.bg:SetTexture(MEDIA .. "disc")
	badge.bg:SetAllPoints(badge)
	badge.bg:SetVertexColor(0.04, 0.05, 0.07, 0.92)
	badge.text = T.Text(badge, 9, C.text, nil, true)
	badge.text:SetPoint("CENTER", 0, 0)
	badge.text:SetJustifyH("CENTER")
	p.badge = badge
	p:SetScript("OnEnter", function(btn) btn.owner:Spotlight(btn); pinTip(btn) end)
	p:SetScript("OnLeave", function(btn) btn.owner:Spotlight(nil); QL.Tip():Hide() end)
	p:SetScript("OnClick", function(btn)
		local id = btn.ids and btn.ids[1]
		if not id then return end
		if btn.status ~= "toolow" and QL.SetArrowTarget then
			pcall(QL.SetArrowTarget, id)
		end
		QL.Open(id, { keepMap = true })
	end)
	p.owner = self
	self.pins[i] = p
	return p
end

function Map:SizePin(p)
	local base = (p.status == "toolow") and 5 or 7
	local lit = p.hover or p.selected
	local k = (p.hover and 1.4 or 1) * (p.pop or 1)
	p.core:SetSize(base * k, base * k)
	p.edge:SetSize((base + 3) * k, (base + 3) * k)
	p.ring:SetSize((base + 7) * k, (base + 7) * k)
	p.ring:SetShown(lit and true or false)
	p.halo:SetSize((base + 16) * k, (base + 16) * k)
	p.halo:SetShown(lit and true or false)
	p.badge:SetScale(math.max(0.01, p.pop or 1))
end

-- One pin in front (hovered here, or its quest hovered in the list), the others faded back; nil
-- brings them all back.
function Map:Spotlight(pin)
	for i = 1, self.shownPins or 0 do
		local p = self.pins[i]
		p.hover = (p == pin)
		p:SetAlpha((pin and p ~= pin) and 0.3 or 1)
		if p.hover then p:SetFrameLevel(self.pinLayer:GetFrameLevel() + 80) else p:SetFrameLevel(p.level or p:GetFrameLevel()) end
		self:SizePin(p)
	end
end

function Map:SpotlightQuest(id)
	local hit
	if id then
		for i = 1, self.shownPins or 0 do
			for _, q in ipairs(self.pins[i].ids or {}) do
				if q == id then hit = self.pins[i] end
			end
		end
	end
	self:Spotlight(hit)
end

-- The list beside the map calls this as the cursor moves over a quest row.
function QL.ZoneMapSpotlight(id)
	local m = QL.zoneMapWidget
	if m and m.frame:IsShown() and not m.animating then m:SpotlightQuest(id) end
end

-- Show / animate --------------------------------------------------------------------------------------

-- Fit the box between heading and legend (the art's aspect kept) and draw the map's art.
function Map:Fit(uiMap)
	local f = self.frame
	local aspect = uiMap and artAspect(uiMap) or (1002 / 668)
	local fw, fh = f:GetWidth() or 0, f:GetHeight() or 0
	if fw <= 0 then fw = 620 end
	if fh <= 0 then fh = 680 end
	local top = self.compact and 0 or (76 + 20)
	local availW, availH = fw - (self.compact and 0 or 48), fh - (self.compact and 0 or (76 + (self.footH or 34) + 40))
	local w = math.max(120, availW)
	local h = w / aspect
	if h > availH then h = math.max(80, availH); w = h * aspect end
	self.box:SetSize(w, h)
	self.box:ClearAllPoints()
	self.box:SetPoint("TOP", f, "TOP", 0, -top - math.max(0, (availH - h) / 2))
	self.w, self.h = w, h
	self:ApplyZoom()
	local hasArt = uiMap and self:DrawArt(uiMap, self.cw, self.ch) or false
	self:Grid(not hasArt, w, h)
	self.noArt:SetText(hasArt and "" or L("No map picture for this zone on this client"))
	self.uiMap = uiMap
	return w, h
end

function Map:Show(area, ctx, focusId, animate)
	local T, C = QL.Theme, QL.Theme.C
	ctx = ctx or QL.Context()
	local f = self.frame
	f:Show()
	-- the zone's summary
	local z
	for _, e in ipairs(QL.ZoneOverview(ctx)) do if e.area == area then z = e; break end end
	self.kicker:SetText(L("Zone map"))
	self.area = area
	self.worldBtn:SetLabel(L("Open on the world map"))
	self.title:SetText(z and z.name or (QL.AreaName(area) or ("#" .. tostring(area))))
	if z then
		local parts = {}
		if z.minLevel then
			local c = QL.ZoneBand(z.minLevel, z.maxLevel, ctx.level)
			parts[#parts + 1] = T.Hex(c) .. (z.minLevel == z.maxLevel and L("Lv %d"):format(z.minLevel) or L("Lv %d–%d"):format(z.minLevel, z.maxLevel)) .. "|r"
		end
		parts[#parts + 1] = L("%d/%d done"):format(z.done, z.total)
		if z.active > 0 then parts[#parts + 1] = T.Hex(T.STATUS.active) .. L("%d in your log"):format(z.active) .. "|r" end
		parts[#parts + 1] = L("%d to take"):format(z.available)
		self.sub:SetText(table.concat(parts, "  ·  "))
	else
		self.sub:SetText("")
	end

	self:SpotMode(false)
	self:LeaveDungeon()
	local uiMap = QL.AreaUiMap(area)
	local w, h = self:Fit(uiMap)

	-- pins: quests closer than about 14 pixels on this box share one
	local hidden = QL.ZoneMapHidden()
	local pins, _, counts = QL.ZoneMapPins(area, ctx, { merge = 14 / w, hidden = hidden, keep = self.keep })
	local n = 0
	for i, pin in ipairs(pins) do
		n = i
		local p = self:Pin(i)
		p.ids, p.status = pin.ids, pin.status
		local c = pinColor(pin.status)
		local on = false
		for _, id in ipairs(pin.ids) do if id == focusId then on = true end end
		p.selected = on
		p.core:SetVertexColor(c[1], c[2], c[3], pin.status == "toolow" and 0.8 or 1)
		p.halo:SetVertexColor(c[1], c[2], c[3], 0.3)
		p.halo:SetAlpha(1)
		p.badge:SetShown(#pin.ids > 1)
		p.badge.text:SetText(#pin.ids > 1 and tostring(#pin.ids) or "")
		p:ClearAllPoints()
		p:SetPoint("CENTER", self.box, "TOPLEFT", pin.x * w, -pin.y * h)
		p.level = self.pinLayer:GetFrameLevel() + i + (on and 60 or 0)
		p:SetFrameLevel(p.level)
		p:SetAlpha(1)
		p.delay = animate and (0.2 + math.min(i, 40) * 0.018) or nil
		p.pop = animate and 0 or 1
		p.hover = false
		self:SizePin(p)
		p:SetShown(not animate)
	end
	for i = n + 1, #self.pins do self.pins[i]:Hide() end
	self.shownPins = n

	-- the player, while on this map
	self:PlacePlayer()
	self:DrawQuestie(uiMap)

	-- the state switches under the map
	for _, key in ipairs({ "ready", "active", "available", "toolow" }) do
		local b = self.switches[key]
		local c = pinColor(key)
		local off = hidden[key] and true or false
		b.dot:SetVertexColor(c[1], c[2], c[3], off and 0.25 or 1)
		local tc = off and C.dim or C.muted
		b.text:SetText(L((T.STATUS[key])[4]) .. "  " .. T.Hex(off and C.dim or C.text) .. counts[key] .. "|r")
		b.text:SetTextColor(tc[1], tc[2], tc[3], 1)
		b:SetWidth(6 + 8 + 6 + (b.text:GetStringWidth() or 60) + 10)
	end
	local placed = counts.ready + counts.active + counts.available + counts.toolow
	-- a quest of the zone with no known place on this map is said so, not left out silently
	local unplaced = counts.unplaced or 0
	if placed == 0 then
		self.foot:SetText(L("No quests to place on this map right now.") .. (unplaced > 0 and ("  " .. L("%d have no known place."):format(unplaced)) or ""))
	elseif unplaced > 0 then
		self.foot:SetText(L("%d more have no known place on this map."):format(unplaced))
	else
		self.foot:SetText("")
	end

	if animate then
		self.clockReset()
		self.box:SetAlpha(0)
		self.animating = true
	else
		self.box:SetAlpha(1)
		self.animating = false
	end
end

-- The way to a spot you clicked (a Questie icon): the road path from you where the road data knows
-- one, else a straight line, drawn in the route line's look under the icons. self.way = { map, x, y }
-- (0-1 on the shown map); nil clears it. The arrow points there too (QL.SetArrowPoint).
function Map:SetWay(dest)
	self.way = dest
	self:DrawWay()
end

function Map:DrawWay()
	if not self.wayLayer then
		if not (self.box and CreateFrame) then return end
		local layer = CreateFrame("Frame", nil, self.box)
		layer:SetAllPoints(self.box)
		layer:SetFrameLevel(self.box:GetFrameLevel() + 4)
		self.wayLayer = layer
		self.wayLines, self.wayDots, self.wayArrows = {}, {}, {}
	end
	local layer = self.wayLayer
	for _, l in ipairs(self.wayLines) do l:Hide() end
	for _, t in ipairs(self.wayDots) do t:Hide() end
	for _, t in ipairs(self.wayArrows) do t:Hide() end
	local dest = self.way
	if not (dest and self.uiMap and dest.map == self.uiMap and self.w and not self.dungeonView) then return end
	local pmap, px, py = QL.PlayerPosition()
	if not pmap then return end
	-- the points of the way in map units 0-1: roads when known, else you -> the spot
	local pts
	if QL.MapRoadPath then
		local ok, path = pcall(QL.MapRoadPath, { map = pmap, x = px, y = py }, dest, self.uiMap)
		if ok and type(path) == "table" and #path >= 2 then pts = path end
	end
	if not pts then
		local sx, sy
		if QL.ProjectToMap then sx, sy = QL.ProjectToMap(pmap, px, py, self.uiMap) end
		if not sx then return end
		pts = { { x = sx, y = sy }, { x = dest.x, y = dest.y } }
	end
	local style, width = QL.RouteLineLook()
	local c, fade = QL.RouteLineColor(1)
	local w, h = self.w, self.h
	local nl, nd, na = 0, 0, 0
	for k = 2, #pts do
		local a, b = pts[k - 1], pts[k]
		for _, piece in ipairs(QL.RouteStrokePieces(a.x * w, -a.y * h, b.x * w, -b.y * h, style, width * 0.8, 0)) do
			if piece.kind == "line" then
				if layer.CreateLine then
					nl = nl + 1
					local l = self.wayLines[nl]
					if not l then l = layer:CreateLine(nil, "ARTWORK"); self.wayLines[nl] = l end
					l:Show()
					l:SetThickness(piece.thick)
					l:SetColorTexture(c[1], c[2], c[3], piece.alpha * fade)
					l:SetStartPoint("TOPLEFT", layer, piece.x1, piece.y1)
					l:SetEndPoint("TOPLEFT", layer, piece.x2, piece.y2)
				end
			else
				local pool, kind
				if piece.kind == "dot" then nd = nd + 1; pool, kind = self.wayDots, nd
				else na = na + 1; pool, kind = self.wayArrows, na end
				local t = pool[kind]
				if not t then
					t = layer:CreateTexture(nil, "ARTWORK")
					t:SetTexture(MEDIA .. (piece.kind == "arrow" and "arrow" or "disc"))
					pool[kind] = t
				end
				t:Show()
				if piece.kind == "arrow" and t.SetRotation then t:SetRotation(piece.angle or 0) end
				t:SetSize(piece.size, piece.size)
				t:SetVertexColor(c[1], c[2], c[3], piece.alpha * fade)
				t:ClearAllPoints()
				t:SetPoint("CENTER", layer, "TOPLEFT", piece.x, piece.y)
			end
		end
	end
end

-- the way lets go when the arrow is pointed somewhere else (or cleared)
QL.On("ARROW_CHANGED", function()
	local m = QL.zoneMapWidget
	if not (m and m.way) then return end
	local t = QL.ArrowTarget and QL.ArrowTarget()
	local p = t and t.points and t.points[1]
	if not (p and p.map == m.way.map and math.abs(p.x - m.way.x) < 1e-6 and math.abs(p.y - m.way.y) < 1e-6) then
		m.way = nil
		m:DrawWay()
	end
end)

-- Questie's own icons for the map shown (Details.lua QuestieIcons, read only), under our pins.
-- The footer's "Questie" switch (setting questieIcons) shows or hides them; without Questie
-- (or while it is not ready) there is nothing to draw and the switch stays hidden.
function Map:DrawQuestie(uiMap)
	local T, C = QL.Theme, QL.Theme.C
	self.questieIcons = self.questieIcons or {}
	local list = (uiMap and self.w and not self.dungeonView) and QL.QuestieIcons(uiMap) or nil
	if not self.questieLayer then
		local layer = CreateFrame("Frame", nil, self.box)
		layer:SetAllPoints(self.box)
		layer:SetFrameLevel(self.box:GetFrameLevel() + 5)
		self.questieLayer = layer
	end
	local n = 0
	if list then
		for _, ic in ipairs(list) do
			if ic.x >= 0 and ic.x <= 1 and ic.y >= 0 and ic.y <= 1 then
				n = n + 1
				local b = self.questieIcons[n]
				if not b then
					b = CreateFrame("Button", nil, self.questieLayer)
					b:SetSize(15, 15)
					b.tex = b:CreateTexture(nil, "ARTWORK")
					b.tex:SetAllPoints()
					b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
					local function showTip(btn)
						if not btn.title then return end
						local tip = QL.Tip()
						tip:SetOwner(btn, "ANCHOR_RIGHT")
						local id, kind = btn.questId, btn.kind
						local ctx = id and QL.Context()
						local inLog = ctx and ctx.log and ctx.log[id]
						local accent = QL.Theme.C.accent
						-- the picture: the person who gives or takes the quest, the creature to kill,
						-- or the item to collect
						local npc, itemIcon
						local rows = {}
						if id then
							if kind == "available" or kind == "complete" then
								local by = QL.Q(id, kind == "available" and "startedBy" or "finishedBy")
								npc = type(by) == "table" and QL.Ids(by[1])[1] or nil
							else
								local task
								if inLog then
									for _, row in ipairs(QL.ObjectiveRows(id, ctx)) do
										if not row.done and row.text and row.text ~= "" then rows[#rows + 1] = row end
									end
									task = rows[1] and rows[1].task
								else
									local ok, tasks = pcall(QL.QuestTasks, id)
									task = ok and tasks and tasks[1]
								end
								if task and task.kind == "npc" then npc = task.id
								elseif task and task.kind == "item" and QL.ItemIcon then itemIcon = QL.ItemIcon(task.id) end
							end
						end
						local head = btn.title
						if itemIcon then head = ("|T%s:18:18|t "):format(tostring(itemIcon)) .. head end
						tip:AddLine(head, 1, 1, 1)
						-- what this icon means for you: pick up, hand in, or an objective with its count
						-- the quest's own text on the ! and ? marks only
						if id and (kind == "available" or kind == "complete") then
							local text = QL.QuestDescription(id)
							if type(text) ~= "string" or text == "" then text = QL.QuestObjectives(id) end
							if type(text) == "string" and text ~= "" then
								-- long text: a part first, "more" opens it all (right-click on the icon, or hold Shift)
								local limit = 260
								local open = btn.expanded or (IsShiftKeyDown and IsShiftKeyDown())
								if #text > limit and not open then
									local cut = text:sub(1, limit)
									-- never cut inside a UTF-8 letter, and prefer a word end
									cut = cut:gsub("[\192-\255][\128-\191]*$", "")
									cut = cut:gsub("%s+%S*$", "")
									tip:AddLine(cut .. " …", 0.8, 0.8, 0.8, true)
									tip:AddLine(L("… more (right-click the icon, or hold Shift)"), accent[1], accent[2], accent[3], true)
								else
									tip:AddLine(text, 0.8, 0.8, 0.8, true)
									if #text > limit and btn.expanded then
										tip:AddLine(L("… less (right-click the icon)"), accent[1], accent[2], accent[3], true)
									end
								end
							end
						end
						if id then
							if kind == "available" then
								tip:AddLine(L("Here you pick up this quest."), accent[1], accent[2], accent[3], true)
							elseif kind == "complete" then
								tip:AddLine(L("Here you hand in this quest."), accent[1], accent[2], accent[3], true)
							elseif inLog then
								tip:AddLine(L("This quest asks of you here:"), accent[1], accent[2], accent[3], true)
								for i, row in ipairs(rows) do
									if i > 4 then break end
									tip:AddLine("• " .. row.text, 1, 1, 1, true)
								end
								if #rows == 0 then tip:AddLine(L("All its objectives are done."), 0.6, 0.6, 0.6, true) end
							else
								tip:AddLine(L("Part of this quest, which you have not taken yet."), 0.6, 0.6, 0.6, true)
							end
						end
						if npc and tip.SetPortrait then tip:SetPortrait(npc) end
						tip:Show()
					end
					b:SetScript("OnEnter", showTip)
					b:SetScript("OnLeave", function(btn) btn.expanded = nil; QL.Tip():Hide() end)
					-- right click: the quest's text opens in full / closes again
					-- left click: the arrow points to this icon and the way is drawn to it
					b:SetScript("OnClick", function(btn, button)
						if button == "RightButton" then
							btn.expanded = not btn.expanded
							showTip(btn)
							return
						end
						if not (btn.px and self.uiMap) then return end
						local label = btn.kind == "available" and L("Pick up") or btn.kind == "complete" and L("Turn in") or nil
						if QL.SetArrowPoint then
							QL.SetArrowPoint(self.uiMap, btn.px, btn.py, { title = btn.title, label = label })
						end
						self:SetWay({ map = self.uiMap, x = btn.px, y = btn.py })
					end)
					self.questieIcons[n] = b
				end
				b.tex:SetTexture(ic.texture)
				b.questId, b.kind, b.px, b.py = ic.id, ic.kind, ic.x, ic.y
				b.title = (ic.id and QL.QuestTitle(ic.id)) or ic.name or nil
				b:ClearAllPoints()
				b:SetPoint("CENTER", self.box, "TOPLEFT", ic.x * self.w, -ic.y * self.h)
				b:Show()
			end
		end
	end
	for i = n + 1, #self.questieIcons do self.questieIcons[i]:Hide() end
	self.questieShown = n
	self:DrawWay()
	-- the switch in the footer, only when Questie gave icons for this map
	if not self.compact and self.footFrame then
		if not self.questieBtn then
			local b = CreateFrame("Button", nil, self.footFrame)
			b:SetHeight(24)
			b.text = T.Text(b, 11, C.muted)
			b.text:SetPoint("CENTER")
			b.bg = T.Fill(b, { 0, 0, 0, 0 })
			b:SetScript("OnClick", function()
				QL.Set("questieIcons", QL.DB().questieIcons == false)
				self:DrawQuestie(self.uiMap)
			end)
			b:SetScript("OnEnter", function(btn)
				T.Color(btn.bg, C.rowHover)
				local tip = QL.Tip()
				tip:SetOwner(btn, "ANCHOR_TOP")
				tip:AddLine(QL.DB().questieIcons == false and L("Click: show Questie's icons on this map") or L("Click: hide Questie's icons on this map"), 1, 1, 1)
				tip:Show()
			end)
			b:SetScript("OnLeave", function(btn) T.Color(btn.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
			b:SetPoint("RIGHT", self.footFrame, "RIGHT", -12, 0)
			self.questieBtn = b
			self.foot:ClearAllPoints()
			self.foot:SetPoint("RIGHT", b, "LEFT", -8, 0)
		end
		local off = QL.DB().questieIcons == false
		local available = off and (QL.QuestieLoaded and QL.QuestieLoaded()) or n > 0
		self.questieBtn.text:SetText(L("Questie") .. (off and "" or ("  " .. T.Hex(C.text) .. n .. "|r")))
		self.questieBtn.text:SetTextColor((off and C.dim or C.muted)[1], (off and C.dim or C.muted)[2], (off and C.dim or C.muted)[3], 1)
		self.questieBtn:SetWidth(24 + (self.questieBtn.text:GetStringWidth() or 40))
		self.questieBtn:SetShown(available and true or false)
	end
end

function Map:PlacePlayer()
	local me = self.me
	-- on a dungeon's map: the spot on its floors (the game's position, or the locator's), faint when
	-- it is from before moving or fighting
	if self.dungeonView then
		local view = self.dungeonView
		local floor, x, y, held = nil, nil, nil, nil
		if QL.DungeonPlayerSpot then floor, x, y, held = QL.DungeonPlayerSpot(view.area, view.floor) end
		if floor == view.floor and x and self.w then
			-- a new measured place: the dot glides there (Map:Animate) instead of jumping; a far jump
			-- (another floor, the first fix) is taken at once
			local cur = self.meCur
			if not cur or not me:IsShown() or math.abs(cur[1] - x) + math.abs(cur[2] - y) > 0.15 then
				self.meCur = { x, y }
				me:ClearAllPoints()
				me:SetPoint("CENTER", self.canvas, "TOPLEFT", x * self.cw, -y * self.ch)
			end
			self.meGoal = { x, y }
			me:SetAlpha(held and 0.45 or 1)
			me:Show()
		else
			self.meCur, self.meGoal = nil, nil
			me:Hide()
		end
		self.playerSpot = floor and { floor = floor, x = x, y = y, held = held } or nil
		return
	end
	me:SetAlpha(1)
	local map, px, py = QL.PlayerPosition()
	local x, y
	if map and px and self.uiMap then x, y = QL.ProjectToMap(map, px, py, self.uiMap) end
	if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 and self.w then
		me:ClearAllPoints()
		me:SetPoint("CENTER", self.box, "TOPLEFT", x * self.w, -y * self.h)
		me:Show()
	else
		me:Hide()
	end
end

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

function Map:Animate(clock)
	-- the player's dot on a dungeon map glides to its last measured place
	local dt = math.max(0, math.min(0.1, clock - (self.lastClock or clock)))
	self.lastClock = clock
	local cur, goal = self.meCur, self.meGoal
	if cur and goal and self.w and (cur[1] ~= goal[1] or cur[2] ~= goal[2]) then
		local k = math.min(1, dt * 5)
		cur[1], cur[2] = cur[1] + (goal[1] - cur[1]) * k, cur[2] + (goal[2] - cur[2]) * k
		if math.abs(goal[1] - cur[1]) + math.abs(goal[2] - cur[2]) < 0.0005 then cur[1], cur[2] = goal[1], goal[2] end
		self.me:ClearAllPoints()
		self.me:SetPoint("CENTER", self.canvas, "TOPLEFT", cur[1] * self.cw, -cur[2] * self.ch)
	end
	-- a zoomed dungeon map: dragged by hand, or kept on the player while following
	if self.dungeonView then self:ZoomStep() end
	-- the map fades in, then the pins pop up one after the other with a small overshoot
	if self.animating then
		self.box:SetAlpha(ease(clock / 0.35))
		local all = true
		for i = 1, self.shownPins or 0 do
			local p = self.pins[i]
			if p.delay then
				local t = (clock - p.delay) / 0.28
				if t > 0 then
					p:Show()
					local e = ease(t)
					p.pop = e + math.sin(math.min(1, t) * math.pi) * 0.25
					if t >= 1 then p.pop = 1; p.delay = nil end
					self:SizePin(p)
				end
				if p.delay then all = false end
			end
		end
		if all and clock > 0.35 then self.animating = false; self.box:SetAlpha(1) end
	end
	-- the player's ring breathes; ready and selected pins pulse softly
	local pulse = 0.5 + 0.5 * math.sin(clock * 3)
	if self.me:IsShown() then
		local s = 22 + 12 * pulse
		self.me.ring:SetSize(s, s)
		self.me.ring:SetAlpha(1 - pulse * 0.7)
	end
	for i = 1, self.shownPins or 0 do
		local p = self.pins[i]
		if not p.delay and p.selected and not p.hover then
			p.halo:SetAlpha(0.3 + 0.7 * pulse)
		end
	end
	-- re-measure the player about twice a second
	self.nextMe = self.nextMe or 0
	if clock >= self.nextMe or clock < self.nextMe - 1 then
		self.nextMe = clock + 0.5
		self:PlacePlayer()
	end
end

function Map:Hide()
	self.frame:Hide()
	self.animating = false
end

-- On the world map ---------------------------------------------------------------------------------
-- The game's world map shows quest marks (setting worldMapPins): on a zone or city map its own
-- quests (QL.WorldMapArea: Orgrimmar opened = Orgrimmar's quests); on a continent map the zone
-- picked on the Zones tab (or with "Open on the world map"), projected with QL.ProjectToMap. The
-- marks look like the game's: yellow "!" to take, yellow "?" to hand in, grey "?" in progress, a
-- small grey "!" too high (QL.WorldMarkLook, Media/mark_*.tga); the window's state switches
-- apply. Marks keep their screen size
-- while the map zooms (scaled by 1 / canvas scale) and quests closer than 14 screen pixels share
-- one. An overlay on WorldMapFrame:GetCanvas() just under the route's (MapRoute.lua).
--   QL.WorldPinSpots(mapID, area) -> { { x, y, ids, status }, ... } (0-1 on mapID, before merging)
--   QL.RefreshWorldPins(), QL.OpenZoneOnWorldMap(area)

local world = { pins = {}, spots = nil }
QL.worldPins = world -- for tests

-- the zone whose pins go on the world map: the one "Open on the world map" was used for last (the
-- zone progress window's button too), else the one open on the Zones tab; picking another zone on
-- the Zones tab hands it back (QL.ClearWorldPinZone)
local shownZone
function QL.ClearWorldPinZone() shownZone = nil end
local function pickedZone()
	local db = QL.DB()
	if db.worldMapPins == false then return nil end
	if shownZone then return shownZone end
	if type(db.zonesArea) ~= "number" then return nil end
	return db.zonesArea
end
QL.WorldPinZone = pickedZone

-- The zone a world map shows (a zone or a city such as Orgrimmar, not a continent): its own quest
-- marks go on it, whatever is picked in the window. nil on continent and world maps.
function QL.WorldMapArea(mapID)
	-- Questie marks every zone itself: only the zone picked in the window is ours then
	if QL.DB().worldMapPins == false or type(mapID) ~= "number" or QL.LeaveMapsToQuestie() then return nil end
	local info = C_Map and C_Map.GetMapInfo and select(2, pcall(C_Map.GetMapInfo, mapID))
	local mapType = type(info) == "table" and tonumber(info.mapType) or nil
	if mapType and mapType < 3 then return nil end -- cosmic, world, continent
	return QL.AreaForMap and QL.AreaForMap(mapID) or nil
end

function QL.WorldPinSpots(mapID, area)
	area = area or QL.WorldMapArea(mapID) or pickedZone()
	if not area or not mapID then return {} end
	local pins, uiMap = QL.ZoneMapPins(area, QL.Context(), { merge = 0.002, hidden = QL.ZoneMapHidden() })
	if not uiMap then return {} end
	local out = {}
	for _, p in ipairs(pins) do
		local x, y = p.x, p.y
		if mapID ~= uiMap then x, y = QL.ProjectToMap(uiMap, p.x, p.y, mapID) end
		if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			out[#out + 1] = { x = x, y = y, ids = p.ids, status = p.status }
		end
	end
	return out
end

local function canvasScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

-- The marks: as the game draws its own, a yellow "!" for a quest to take and a yellow "?" for one
-- to hand in, a small grey "!" for one still too high (Media/mark_*.tga over their dark
-- mark_*_edge.tga outline); a quest in progress shows what it asks instead, in blue: swords to
-- slay, a bag to collect, a hand to use, a bubble to talk (Media/obj_*.tga, QL.ObjectiveKind of its
-- first open objective; a dark copy of the same picture, a little larger, is its outline). A soft
-- glow while hovered. A dungeon quest (QL.QuestDungeon) shows the dungeon's gateway (Media/nav_dungeons)
-- in the state's colour with the "!" or "?" small in its corner.
-- QL.WorldMarkLook(status, id, ctx) -> glyph ("excl" | "query" | "obj_<kind>" | "dungeon"), colour, texture,
-- edge texture, corner ("excl" | "query" | nil, dungeon quests)
local MARK_LOOK = {
	available = { "excl", { 1, 0.82, 0 } },
	ready = { "query", { 1, 0.82, 0 } },
	active = { "obj", { 0.35, 0.72, 1 } },
	toolow = { "excl", { 0.55, 0.55, 0.55 } },
}
local function openKind(id, ctx)
	if not id or not QL.ObjectiveRows or not QL.ObjectiveKind then return nil end
	local ok, rows = pcall(QL.ObjectiveRows, id, ctx or QL.Context())
	for _, row in ipairs(ok and rows or {}) do
		if not row.done and row.task then
			local kind = QL.ObjectiveKind(row.task, row.text, row.need)
			if kind then return kind end
		end
	end
	return nil
end
function QL.WorldMarkLook(status, id, ctx)
	local m = MARK_LOOK[status] or MARK_LOOK.available
	-- a dungeon quest: the dungeon's gateway in the state's colour (blue in progress), the "!" or "?"
	-- small in its corner (the fifth return)
	if id and QL.QuestDungeon and QL.QuestDungeon(id) then
		local c = m[2]
		local tex = MEDIA .. "nav_dungeons"
		local corner = (m[1] == "excl" or m[1] == "query") and m[1] or nil
		return "dungeon", c, tex, tex, corner
	end
	if m[1] == "obj" then
		local kind = openKind(id, ctx) or "talk" -- nothing to count: someone to see
		local tex = MEDIA .. "obj_" .. kind
		return "obj_" .. kind, m[2], tex, tex
	end
	return m[1], m[2], MEDIA .. "mark_" .. m[1], MEDIA .. "mark_" .. m[1] .. "_edge"
end

function world.Size(p)
	local base = (p.status == "toolow") and 15 or 20
	local k = p.hover and 1.25 or 1
	local obj = p.glyph and (p.glyph:sub(1, 4) == "obj_" or p.glyph == "dungeon")
	if obj then base = 18 end
	p.core:SetSize(base * k, base * k)
	-- the "!"/"?" outline is its own wider glyph; a picture's outline is its dark copy, larger
	p.edge:SetSize((base + (obj and 5 or 0)) * k, (base + (obj and 5 or 0)) * k)
	p.ring:Hide()
	p.halo:SetSize((base + 14) * k, (base + 14) * k)
	p.halo:SetShown(p.hover and true or false)
end

local function worldPin(i)
	local p = world.pins[i]
	if p then return p end
	local T, C = QL.Theme, QL.Theme.C
	p = CreateFrame("Button", nil, world.overlay)
	p:SetSize(22, 22)
	p.halo = p:CreateTexture(nil, "BACKGROUND")
	p.halo:SetTexture(MEDIA .. "disc")
	p.halo:SetPoint("CENTER")
	p.edge = p:CreateTexture(nil, "BORDER")
	p.edge:SetTexture(MEDIA .. "mark_excl_edge")
	p.edge:SetPoint("CENTER")
	p.edge:SetVertexColor(0, 0, 0, 0.9)
	p.core = p:CreateTexture(nil, "ARTWORK")
	p.core:SetTexture(MEDIA .. "mark_excl")
	p.core:SetPoint("CENTER")
	p.ring = p:CreateTexture(nil, "OVERLAY")
	p.ring:SetTexture(MEDIA .. "ring")
	p.ring:SetPoint("CENTER")
	p.ring:SetVertexColor(1, 1, 1, 0.95)
	local badge = CreateFrame("Frame", nil, p)
	badge:SetSize(13, 13)
	badge:SetPoint("CENTER", p, "CENTER", 7, 6)
	badge.bg = badge:CreateTexture(nil, "ARTWORK")
	badge.bg:SetTexture(MEDIA .. "disc")
	badge.bg:SetAllPoints(badge)
	badge.bg:SetVertexColor(0.04, 0.05, 0.07, 0.92)
	badge.text = T.Text(badge, 9, C.text, nil, true)
	badge.text:SetPoint("CENTER", 0, 0)
	badge.text:SetJustifyH("CENTER")
	p.badge = badge
	-- a dungeon quest's small "!" / "?" at the bottom right of its gateway
	p.corner = p:CreateTexture(nil, "OVERLAY", nil, 2)
	p.corner:SetSize(11, 11)
	p.corner:SetPoint("CENTER", p, "CENTER", 8, -7)
	p.cornerEdge = p:CreateTexture(nil, "OVERLAY", nil, 1)
	p.cornerEdge:SetSize(11, 11)
	p.cornerEdge:SetPoint("CENTER", p.corner, "CENTER")
	p.cornerEdge:SetVertexColor(0, 0, 0, 0.95)
	p.corner:Hide(); p.cornerEdge:Hide()
	p:SetScript("OnEnter", function(btn) btn.hover = true; world.Size(btn); pinTip(btn) end)
	p:SetScript("OnLeave", function(btn) btn.hover = false; world.Size(btn); QL.Tip():Hide() end)
	-- on the game's world map: a click opens the quest information window (the quests of a shared
	-- pin, the first one picked); Shift-click points the arrow, which would take a route off its way
	p:SetScript("OnClick", function(btn)
		local id = btn.ids and btn.ids[1]
		if not id then return end
		if IsShiftKeyDown and IsShiftKeyDown() then
			if btn.status ~= "toolow" and QL.SetArrowTarget then pcall(QL.SetArrowTarget, id) end
			return
		end
		if QL.ShowQuestPreview then pcall(QL.ShowQuestPreview, btn.ids, id) else QL.Open(id, { keepMap = true }) end
	end)
	world.pins[i] = p
	return p
end

local function hideWorldPins(from)
	from = from or 1
	for i = from, #world.pins do world.pins[i]:Hide() end
	world.shown = from - 1
end

-- Lay the spots out at the canvas's current size and zoom (cheap: called as the map zooms).
local function placeWorldPins()
	local o = world.overlay
	local spots = world.spots or {}
	local w, h = o:GetWidth() or 0, o:GetHeight() or 0
	if w <= 0 or h <= 0 or #spots == 0 then hideWorldPins(1); return end
	local s = canvasScale()
	world.scale = s
	local merge = 14 / s -- 14 screen pixels, in canvas units
	local groups = {}
	for _, sp in ipairs(spots) do
		local px, py = sp.x * w, sp.y * h
		local into
		for _, g in ipairs(groups) do
			if math.abs(g.px - px) < merge and math.abs(g.py - py) < merge then into = g; break end
		end
		if into then
			for _, id in ipairs(sp.ids) do into.ids[#into.ids + 1] = id end
			if PIN_ORDER[sp.status] < PIN_ORDER[into.status] then into.status = sp.status end
		else
			local ids = {}
			for _, id in ipairs(sp.ids) do ids[#ids + 1] = id end
			groups[#groups + 1] = { px = px, py = py, ids = ids, status = sp.status }
		end
	end
	-- the important ones on top
	table.sort(groups, function(a, b) return PIN_ORDER[a.status] > PIN_ORDER[b.status] end)
	for i, g in ipairs(groups) do
		local p = worldPin(i)
		p.ids, p.status = g.ids, g.status
		local glyph, c, tex, edge, corner = QL.WorldMarkLook(g.status, g.ids[1])
		p.core:SetTexture(tex)
		p.edge:SetTexture(edge)
		if corner then
			p.corner:SetTexture(MEDIA .. "mark_" .. corner)
			p.cornerEdge:SetTexture(MEDIA .. "mark_" .. corner .. "_edge")
			p.corner:SetVertexColor(c[1], c[2], c[3], 1)
		end
		p.corner:SetShown(corner ~= nil)
		p.cornerEdge:SetShown(corner ~= nil)
		p.cornerGlyph = corner
		p.core:SetVertexColor(c[1], c[2], c[3], 1)
		p.halo:SetVertexColor(c[1], c[2], c[3], 0.3)
		p.glyph = glyph
		p.badge:SetShown(#g.ids > 1)
		p.badge.text:SetText(#g.ids > 1 and tostring(#g.ids) or "")
		-- scaled by 1 / zoom so it keeps its size; offsets are then in the pin's own units
		p:SetScale(1 / s)
		p:ClearAllPoints()
		p:SetPoint("CENTER", o, "TOPLEFT", g.px * s, -g.py * s)
		p:SetFrameLevel(o:GetFrameLevel() + 1 + math.min(i, 8))
		p.hover = false
		world.Size(p)
		p:Show()
	end
	hideWorldPins(#groups + 1)
end

-- Recompute the spots (map changes, quest-log changes, a new zone picked) and lay them out.
-- What the marks mean: a small key in the world map's bottom-left corner while QuestLineage's marks
-- are on it (setting worldMapLegend, on). No mouse: the map still drags and clicks under it. In the
-- Blizzard theme it sits in the game's frame. Rows: ! to take, ? to hand in, what it asks (in
-- progress), the dungeon gateway, and the grey ! only while "level too low" is shown.
local LEGEND_ROWS = {
	{ key = "available", status = "available", title = "To take", text = "A quest giver is waiting" },
	{ key = "repeatable", status = "available", repeatable = true, title = "Repeatable", text = "Can be taken again and again" },
	{ key = "ready", status = "ready", title = "Ready to hand in", text = "Done: take it back" },
	{ key = "active", status = "active", kind = "slay", title = "In progress", text = "Swords, bag, hand, bubble: what to do there" },
	{ key = "dungeon", dungeon = true, title = "Dungeon quest", text = "Inside a dungeon, or at its door" },
	{ key = "patrol", patrol = true, title = "Patrol route", text = "Where a wandering quest NPC walks" },
	{ key = "toolow", status = "toolow", title = "Not yet", text = "A few levels more" },
	-- Waypoint.lua: always listed, also while another addon draws the quest icons (then it is the only row)
	{ key = "way", way = true, title = "Way mark", text = "Ctrl/Alt + click: line and arrow" },
}
local LEGEND_W, LEGEND_ROW = 236, 34
local function wayColor() return QL.WAY_COLOR or { 1, 0.4, 0.78 } end
local function legendIcon(row)
	if row.way then return MEDIA .. "disc", MEDIA .. "disc", wayColor(), false end
	if row.patrol then return QL.Theme.WHITE, QL.Theme.WHITE, { 0.85, 0.12, 0.1 }, false end
	if row.repeatable then return MEDIA .. "mark_excl", MEDIA .. "mark_excl_edge", { 0.32, 0.66, 1 }, false end
	if row.dungeon then return MEDIA .. "nav_dungeons", MEDIA .. "nav_dungeons", { 1, 0.82, 0 }, true end
	if row.kind then return MEDIA .. "obj_" .. row.kind, MEDIA .. "obj_" .. row.kind, { 0.35, 0.72, 1 }, true end
	local _, c, tex, edge = QL.WorldMarkLook(row.status)
	return tex, edge, c, false
end

-- how many quests of each kind the map shows (before marks merge)
local function legendCounts()
	local n = { available = 0, ready = 0, active = 0, toolow = 0, dungeon = 0 }
	for _, sp in ipairs(world.spots or {}) do
		for _, id in ipairs(sp.ids or {}) do
			if n[sp.status] then n[sp.status] = n[sp.status] + 1 end
			if QL.QuestDungeon and QL.QuestDungeon(id) then n.dungeon = n.dungeon + 1 end
		end
	end
	return n
end

local refreshLegend -- below: the tab's scripts call it

-- The tab in the corner (all that shows until asked): three small marks and "Map marks". Hovering
-- opens the card above it, leaving closes it; a click keeps it open (setting worldMapLegendOpen),
-- another click closes it. Only the tab takes the mouse, so the map stays free around it.
local function ensureLegendTab(host)
	if world.legendTab then return world.legendTab end
	local T, C = QL.Theme, QL.Theme.HUD
	local b = CreateFrame("Button", "QuestLineageWorldMapLegendTab", host)
	b:SetHeight(26)
	b:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 12, 12)
	b:SetFrameLevel((world.overlay and world.overlay:GetFrameLevel() or 1) + 41)
	b.fill = T.Fill(b, { T.PanelA(0.9) })
	T.Border(b, C.line)
	T.SkinPanel(b, "panel", { b.fill }, function() return 0.9 end)
	b.marks = {}
	for i, look in ipairs({ "available", "ready", "active" }) do
		local e = b:CreateTexture(nil, "ARTWORK", nil, 1)
		local m = b:CreateTexture(nil, "ARTWORK", nil, 2)
		b.marks[i] = { edge = e, icon = m, status = look }
		m:SetPoint("CENTER", b, "LEFT", 14 + (i - 1) * 14, 0)
		e:SetPoint("CENTER", m, "CENTER")
	end
	b.text = T.Text(b, 11, C.text, nil, true)
	b.text:SetPoint("LEFT", b, "LEFT", 54, 0)
	b.pin = T.Text(b, 11, C.muted, nil, true)
	b.pin:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b:SetScript("OnEnter", function(self) self.hover = true; pcall(refreshLegend) end)
	b:SetScript("OnLeave", function(self) self.hover = nil; pcall(refreshLegend) end)
	b:SetScript("OnClick", function() QL.Set("worldMapLegendOpen", not QL.DB().worldMapLegendOpen) end)
	b:Hide()
	world.legendTab = b
	return b
end

-- ours: QuestLineage's own marks are on the map; else (Questie draws them) the tab shows the way mark's dot alone
local function paintLegendTab(b, ours)
	for i, m in ipairs(b.marks) do
		m.icon:SetShown(ours or i == 1); m.edge:SetShown(ours or i == 1)
		local tex, edge, c, picture
		if not ours then
			tex, edge, c, picture = MEDIA .. "disc", MEDIA .. "disc", wayColor(), false
		elseif m.status == "active" then
			tex, edge, c, picture = MEDIA .. "obj_slay", MEDIA .. "obj_slay", { 0.35, 0.72, 1 }, true
		else
			local _, cc, t, e = QL.WorldMarkLook(m.status)
			tex, edge, c, picture = t, e, cc, false
		end
		m.icon:SetTexture(tex); m.edge:SetTexture(edge)
		local s = ours and 13 or 8
		m.icon:SetSize(s, s); m.edge:SetSize(picture and 16 or (ours and 13 or 11), picture and 16 or (ours and 13 or 11))
		m.icon:SetVertexColor(c[1], c[2], c[3], 1); m.edge:SetVertexColor(0, 0, 0, 0.95)
	end
	local left = ours and 54 or 28
	b.text:ClearAllPoints(); b.text:SetPoint("LEFT", b, "LEFT", left, 0)
	b.text:SetText(L("Map marks"))
	b.pin:SetText(QL.DB().worldMapLegendOpen and "–" or "+")
	b:SetWidth(left + (b.text:GetStringWidth() or 70) + 26)
end

local function ensureLegend()
	if world.legend or not WorldMapFrame then return world.legend end
	local T, C = QL.Theme, QL.Theme.HUD
	local host = WorldMapFrame.ScrollContainer or WorldMapFrame
	local tab = ensureLegendTab(host)
	local f = CreateFrame("Frame", "QuestLineageWorldMapLegend", host)
	f:SetPoint("BOTTOMLEFT", tab, "TOPLEFT", 0, 6)
	f:SetFrameLevel((world.overlay and world.overlay:GetFrameLevel() or 1) + 40)
	if f.EnableMouse then f:EnableMouse(false) end
	f.fill = T.Fill(f, { T.PanelA(0.9) })
	T.Border(f, C.line)
	-- a soft wash of the accent behind the heading, a hairline under it
	f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.wash:SetTexture(T.WHITE)
	f.wash:SetPoint("TOPLEFT", 1, -1); f.wash:SetPoint("TOPRIGHT", -1, -1)
	f.wash:SetHeight(30)
	T.Gradient(f.wash, "VERTICAL", { C.accent[1], C.accent[2], C.accent[3], 0 }, { C.accent[1], C.accent[2], C.accent[3], 0.12 })
	T.SkinPanel(f, "panel", { f.fill, f.wash }, function() return 0.9 end)
	f.head = T.Text(f, 10, C.accent, nil, true)
	f.head:SetPoint("TOPLEFT", 14, -11)
	f.line = f:CreateTexture(nil, "ARTWORK")
	f.line:SetTexture(T.WHITE)
	f.line:SetPoint("TOPLEFT", 14, -27); f.line:SetPoint("TOPRIGHT", -14, -27)
	f.line:SetHeight(1)
	T.Gradient(f.line, "HORIZONTAL", { C.accent[1], C.accent[2], C.accent[3], 0.8 }, { C.accent2[1], C.accent2[2], C.accent2[3], 0 })
	f.rows = {}
	for i, row in ipairs(LEGEND_ROWS) do
		local r = { def = row }
		-- the mark on a dark round badge with a thin ring in its colour, as on the map
		r.disc = f:CreateTexture(nil, "ARTWORK", nil, 0)
		r.disc:SetTexture(MEDIA .. "disc")
		r.disc:SetSize(26, 26)
		r.disc:SetVertexColor(0.03, 0.03, 0.04, 0.85)
		r.ring = f:CreateTexture(nil, "ARTWORK", nil, 1)
		r.ring:SetTexture(MEDIA .. "ring")
		r.ring:SetSize(28, 28)
		r.ring:SetPoint("CENTER", r.disc, "CENTER")
		r.edge = f:CreateTexture(nil, "ARTWORK", nil, 2)
		r.edge:SetPoint("CENTER", r.disc, "CENTER")
		r.icon = f:CreateTexture(nil, "ARTWORK", nil, 3)
		r.icon:SetPoint("CENTER", r.disc, "CENTER")
		r.title = T.Text(f, 12, C.text, nil, true)
		r.title:SetJustifyH("LEFT")
		r.sub = T.Text(f, 10, C.muted)
		r.sub:SetJustifyH("LEFT")
		r.count = T.Text(f, 13, C.text, nil, true)
		r.count:SetJustifyH("RIGHT")
		f.rows[i] = r
	end
	f:Hide()
	world.legend = f
	return f
end

function refreshLegend()
	local f = world.legend
	local ours = (world.shown or 0) > 0 or (QL.questIconsShown or 0) > 0
	-- the key also stands without our marks (Questie draws them): then it only tells about the way mark
	local on = QL.DB().worldMapLegend ~= false and (ours or (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()))
	if not on then
		if f then f:Hide() end
		if world.legendTab then world.legendTab:Hide() end
		return
	end
	f = ensureLegend()
	if not f then return end
	local tab = world.legendTab
	paintLegendTab(tab, ours)
	tab:Show()
	-- the card: while the tab is hovered, or kept open by a click
	if not (tab.hover or QL.DB().worldMapLegendOpen) then f:Hide(); return end
	local skinned = QL.Theme.Skinned and QL.Theme.Skinned()
	f.line:SetShown(not skinned)
	f.head:SetText(L("MAP MARKS"))
	local hidden = QL.ZoneMapHidden()
	-- the quest icons layer (QuestIcons.lua) when it is on, else this file's pins
	local iconsOn = QL.DB().mapQuestIcons ~= false and QL.QuestIconCounts
	local counts = iconsOn and QL.QuestIconCounts() or legendCounts()
	counts.patrol = (QL.patrolsOnWorld or 0) > 0 and 1 or 0
	local y = -36
	for _, r in ipairs(f.rows) do
		local row = r.def
		local show = (row.way or ours) and not (row.status == "toolow" and hidden.toolow)
		for _, part in ipairs({ r.disc, r.ring, r.edge, r.icon, r.title, r.sub, r.count }) do part:SetShown(show) end
		if show then
			local tex, edge, c, picture = legendIcon(row)
			local size = row.status == "toolow" and 13 or 16
			r.icon:SetTexture(tex); r.edge:SetTexture(edge)
			r.icon:SetSize(size, size)
			r.edge:SetSize(size + (picture and 4 or 0), size + (picture and 4 or 0))
			if row.patrol then r.icon:SetSize(18, 3); r.edge:SetSize(20, 5) end -- a short red line
			if row.way then r.icon:SetSize(8, 8); r.edge:SetSize(11, 11) end -- a pink dot
			r.icon:SetVertexColor(c[1], c[2], c[3], 1)
			r.edge:SetVertexColor(0, 0, 0, 0.95)
			r.ring:SetVertexColor(c[1], c[2], c[3], 0.55)
			r.disc:ClearAllPoints(); r.disc:SetPoint("CENTER", f, "TOPLEFT", 28, y - LEGEND_ROW / 2)
			r.title:SetText(L(row.title))
			r.title:ClearAllPoints(); r.title:SetPoint("TOPLEFT", f, "TOPLEFT", 50, y - 4)
			r.sub:SetText(L(row.text))
			r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -2)
			local n = counts[row.key] or 0
			if row.way then n = 1 end -- a tip, not a count: always plain
			r.count:SetText(row.way and ((QL.Waypoint and QL.Waypoint()) and L("on") or "") or (n > 0 and tostring(n) or "–"))
			r.count:SetTextColor(c[1], c[2], c[3], 1)
			r.count:ClearAllPoints(); r.count:SetPoint("RIGHT", f, "TOPRIGHT", -14, y - LEGEND_ROW / 2)
			-- none of that kind on this map: the row stays, faint, so the key still reads
			local a = n > 0 and 1 or 0.45
			for _, part in ipairs({ r.disc, r.ring, r.edge, r.icon, r.title, r.sub, r.count }) do part:SetAlpha(a) end
			y = y - LEGEND_ROW
		end
	end
	f:SetSize(LEGEND_W, -y + 10)
	f:Show()
end
QL.RefreshWorldMapLegend = refreshLegend
QL.On("WAYPOINT_CHANGED", function() if world.legend and world.legend:IsShown() then pcall(refreshLegend) end end)

function QL.RefreshWorldPins()
	local o = world.overlay
	if not o then return end
	local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local shown = WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()
	-- the quest icons layer (QuestIcons.lua) takes the world map while it is on: one pin per quest
	-- would only repeat it
	-- with Questie drawing the quest icons, none of ours at all (not even the zone picked here)
	local yield = QL.LeaveMapsToQuestie() or (QL.DB().mapQuestIcons ~= false and QL.RefreshQuestIcons ~= nil)
	if yield or not shown or type(mapID) ~= "number" or not (QL.WorldMapArea(mapID) or pickedZone()) or not (QL.IndexReady and QL.IndexReady()) then
		world.spots = nil
		hideWorldPins(1)
		pcall(refreshLegend)
		return
	end
	world.spots = QL.WorldPinSpots(mapID)
	placeWorldPins()
	pcall(refreshLegend)
end

local function ensureWorldOverlay()
	if world.overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local o = CreateFrame("Frame", nil, canvas)
	o:SetAllPoints(canvas)
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	-- at the route's level (MapRoute.lua): any lower and the explored-area art of the map, a pin
	-- layer of its own, covered the pins wherever the zone was explored
	o:SetFrameLevel((level and level.startLevel) or (canvas:GetFrameLevel() + 2100))
	world.overlay = o
	local since = 0
	o:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 0.15 then return end
		since = 0
		if world.spots and #world.spots > 0 and canvasScale() ~= world.scale then pcall(placeWorldPins) end
	end)
	o:SetScript("OnSizeChanged", function() pcall(placeWorldPins) end)
	if hooksecurefunc and WorldMapFrame.SetMapID then
		hooksecurefunc(WorldMapFrame, "SetMapID", function() pcall(QL.RefreshWorldPins) end)
	end
end

local function hookWorld()
	if not WorldMapFrame or world.hooked then return end
	world.hooked = true
	WorldMapFrame:HookScript("OnShow", function()
		local ok, err = pcall(ensureWorldOverlay)
		if not ok then QL.Debug("world pins: " .. tostring(err)) end
		pcall(QL.RefreshWorldPins)
	end)
	WorldMapFrame:HookScript("OnHide", function() hideWorldPins(1); pcall(refreshLegend) end)
	if WorldMapFrame:IsShown() then pcall(ensureWorldOverlay); pcall(QL.RefreshWorldPins) end
end

QL.Event("PLAYER_LOGIN", function() pcall(hookWorld) end)
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hookWorld) end end)
for _, m in ipairs({ "STATE_CHANGED", "SETTING_CHANGED", "INDEX_READY" }) do
	QL.On(m, function() if world.overlay then pcall(QL.RefreshWorldPins) end end)
end

-- Open the game's world map at a zone (the window's zone map has a button for it).
function QL.OpenZoneOnWorldMap(area)
	local uiMap = QL.AreaUiMap(area)
	if not uiMap or not WorldMapFrame then return false end
	-- its pins go on the map with it
	shownZone = area
	if InCombatLockdown and InCombatLockdown() and not WorldMapFrame:IsShown() then
		QL.Print(L("The world map cannot be opened in combat."), "warn")
		return false
	end
	if not WorldMapFrame:IsShown() then
		local ok = false
		if OpenWorldMap then ok = pcall(OpenWorldMap, uiMap) end
		if not ok and ShowUIPanel then ok = pcall(ShowUIPanel, WorldMapFrame) end
		if not ok then pcall(WorldMapFrame.Show, WorldMapFrame) end
	end
	if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, uiMap) end
	pcall(hookWorld)
	pcall(ensureWorldOverlay)
	pcall(QL.RefreshWorldPins)
	return true
end

-- /ql map also tells what the world map pins do: the map shown, the zone picked, spots and pins,
-- and the frame levels around them (pins under the explored-area art were the first suspect).
function QL.WorldPinDebug()
	local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local area = pickedZone()
	QL.Chat(("world map pins: setting %s · picked zone %s (uiMap %s) · world map %s, map %s"):format(
		tostring(QL.DB().worldMapPins ~= false), tostring(QL.DB().zonesArea), tostring(area and QL.AreaUiMap(area)),
		(WorldMapFrame and WorldMapFrame:IsShown()) and "open" or "closed", tostring(mapID)))
	local spots = (mapID and area) and QL.WorldPinSpots(mapID) or {}
	local placed = 0
	for i = 1, #world.pins do if world.pins[i]:IsShown() then placed = placed + 1 end end
	QL.Chat(("spots %d · pins shown %d · canvas scale %.2f"):format(#spots, placed, canvasScale()))
	local manager = WorldMapFrame and WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	if type(defs) == "table" then
		local function lv(name) local d = defs[name]; return d and d.startLevel and tostring(d.startLevel) or "-" end
		QL.Chat("levels: overlay " .. tostring(world.overlay and world.overlay:GetFrameLevel()) .. " · exploration " .. lv("PIN_FRAME_LEVEL_MAP_EXPLORATION")
			.. " · dig site " .. lv("PIN_FRAME_LEVEL_DIG_SITE") .. " · area POI " .. lv("PIN_FRAME_LEVEL_AREA_POI"))
	end
end

-- Where a task's target is found ---------------------------------------------------------------------
-- A click on a task in the detail panel (an item to collect, a creature to slay, an object to use)
-- shows on the window's map every place it can be had: for an item, the spawns of the creatures that
-- drop it and the objects it comes from; for a creature or an object, its own spawns. One colour per
-- source, named under the map; the map with the most places first (the player's own map when it has
-- any), the others a click away under the map. A spot's tooltip names its source; a click points
-- the arrow there.
--   QL.TaskSources(kind, id) -> { sources = { {kind, id, name, points = {{map, x, y}, ...}}, ... },
--                                 maps = { {map, count}, ... } (most places first) }
--   map:ShowSpots(view, ctx, animate)  view = { kind, id, name, questId, map }

local SPOT_CAP = 300 -- spawns per source (some creatures stand in hundreds of places)

local function sourceColors()
	local C, S = QL.Theme.C, QL.Theme.STATUS
	return { C.accent, S.toolow, C.accent2, S.ready, S.active, { 0.95, 0.45, 0.70 }, S.done, { 0.85, 0.85, 0.85 } }
end

function QL.TaskSources(kind, id)
	local sources = {}
	local function add(k, sid)
		local get = k == "npc" and QL.N or QL.O
		local name = get(sid, "name")
		local spawns = get(sid, "spawns")
		local pts = {}
		if type(spawns) == "table" then
			for area, list in pairs(spawns) do
				local map = QL.AreaUiMap(area)
				if map and type(list) == "table" then
					for _, p in ipairs(list) do
						if #pts >= SPOT_CAP then break end
						if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 and p[2] >= 0 then
							pts[#pts + 1] = { map = map, x = p[1] / 100, y = p[2] / 100 }
						end
					end
				end
			end
		end
		if #pts > 0 then
			sources[#sources + 1] = { kind = k, id = sid, name = type(name) == "string" and name or ("#" .. sid), points = pts }
		end
	end
	if kind == "item" then
		-- the database's droppers plus the creatures you looted it from yourself (Plates.lua)
		local droppers = QL.ItemDroppers and QL.ItemDroppers(id) or QL.Ids(QL.I(id, "npcDrops"))
		for n, npc in ipairs(droppers) do
			if n > 12 then break end
			add("npc", npc)
		end
		for n, obj in ipairs(QL.Ids(QL.I(id, "objectDrops"))) do
			if n > 8 then break end
			add("object", obj)
		end
		-- nobody listed as dropping it: the reward quest's hand-in, a container it comes out of, a vendor
		if #sources == 0 and QL.ItemOtherSources then
			for _, src in ipairs(QL.ItemOtherSources(id)) do
				local pts = {}
				for _, p in ipairs(src.points) do if #pts < SPOT_CAP then pts[#pts + 1] = { map = p.map, x = p.x, y = p.y } end end
				if #pts > 0 then sources[#sources + 1] = { kind = src.kind, id = src.id, name = src.name, points = pts } end
			end
		end
	elseif kind == "npc" or kind == "object" then
		add(kind, id)
	elseif kind == "area" then
		-- an exploration objective: its spots (id = the quest)
		local pts, text = QL.ExplorePoints(id)
		if #pts > SPOT_CAP then for i = #pts, SPOT_CAP + 1, -1 do pts[i] = nil end end
		if #pts > 0 then
			sources[#sources + 1] = { kind = "area", id = id, name = QL.ExploreTitle(id, text) or L("Explore"), points = pts }
		end
	elseif kind == "name" and QL.SearchNpcs then
		-- every creature matching a name (the creature search): those in your zone first, 8 colours
		for n, row in ipairs(QL.SearchNpcs(id)) do
			if n > 8 then break end
			add("npc", row.id)
		end
	end
	table.sort(sources, function(a, b)
		if #a.points ~= #b.points then return #a.points > #b.points end
		return a.id < b.id
	end)
	local count = {}
	for _, src in ipairs(sources) do
		for _, p in ipairs(src.points) do count[p.map] = (count[p.map] or 0) + 1 end
	end
	local maps = {}
	for m, c in pairs(count) do maps[#maps + 1] = { map = m, count = c } end
	table.sort(maps, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.map < b.map
	end)
	return { sources = sources, maps = maps }
end

local function spotTip(dot)
	local tip = QL.Tip()
	tip:SetOwner(dot, "ANCHOR_RIGHT")
	local c = dot.color
	tip:AddLine(dot.sourceName or "?", c[1], c[2], c[3])
	if dot.what then tip:AddLine(dot.what, 0.8, 0.8, 0.8) end
	tip:AddLine(("%.1f, %.1f"):format(dot.x * 100, dot.y * 100), 0.6, 0.6, 0.6)
	tip:AddLine(L("Click: quest information · Shift-click: point the arrow here"), 0.24, 0.84, 0.78)
	tip:Show()
end

function Map:Spot(i)
	self.spots = self.spots or {}
	local d = self.spots[i]
	if d then return d end
	d = CreateFrame("Button", nil, self.pinLayer)
	d:SetSize(12, 12)
	d.edge = d:CreateTexture(nil, "BORDER")
	d.edge:SetTexture(MEDIA .. "disc")
	d.edge:SetPoint("CENTER")
	d.edge:SetSize(8, 8)
	d.edge:SetVertexColor(0.04, 0.05, 0.07, 0.85)
	d.core = d:CreateTexture(nil, "ARTWORK")
	d.core:SetTexture(MEDIA .. "disc")
	d.core:SetPoint("CENTER")
	d.core:SetSize(5, 5)
	-- a ring round the few places of a short list, so one spot cannot hide next to your own dot
	d.ring = d:CreateTexture(nil, "BACKGROUND")
	d.ring:SetTexture(MEDIA .. "ring")
	d.ring:SetPoint("CENTER")
	d.ring:SetSize(30, 30)
	d.ring:Hide()
	d.baseCore, d.baseEdge = 5, 8
	d:SetScript("OnEnter", function(btn)
		btn.core:SetSize(btn.baseCore + 3, btn.baseCore + 3); btn.edge:SetSize(btn.baseEdge + 3, btn.baseEdge + 3)
		spotTip(btn)
	end)
	d:SetScript("OnLeave", function(btn)
		btn.core:SetSize(btn.baseCore, btn.baseCore); btn.edge:SetSize(btn.baseEdge, btn.baseEdge)
		QL.Tip():Hide()
	end)
	d:SetScript("OnClick", function(btn)
		if QL.SetArrowPoint then
			QL.SetArrowPoint(btn.map, btn.x, btn.y, { title = btn.sourceName, label = btn.label })
		end
	end)
	self.spots[i] = d
	return d
end

-- Under the map in the sources view: one button per other map with places, "Name (12)".
function Map:MapButton(i)
	self.mapButtons = self.mapButtons or {}
	local b = self.mapButtons[i]
	if b then return b end
	local T = QL.Theme
	b = T.Button(self.footFrame, 110, 22)
	b:SetScript("OnClick", function(btn)
		if self.dungeonView then
			self.dungeonView.floor = btn.floor
			if QL.RenderWindow then QL.RenderWindow(false) end
		elseif self.view then
			self.view.map = btn.map
			if QL.RenderWindow then QL.RenderWindow(false) end
		end
	end)
	self.mapButtons[i] = b
	return b
end

-- The zone view's parts (pins, state switches, world map button) off while places are shown.
function Map:SpotMode(on)
	self.spotMode = on
	for _, b in pairs(self.switches or {}) do b:SetShown(not on) end
	if self.worldBtn then self.worldBtn:SetShown(not on) end
	if on then
		for i = 1, #self.pins do self.pins[i]:Hide() end
		self.shownPins = 0
	else
		for _, d in ipairs(self.spots or {}) do d:Hide() end
		for _, b in ipairs(self.mapButtons or {}) do b:Hide() end
		if self.srcLegend then self.srcLegend:SetText("") end
		self.view = nil
		self.dungeonView = nil
	end
end

-- A dungeon's map (the Dungeons tab): one floor at a time, a button per other floor under it.
-- view = { area, floor } (floor nil: the player's floor when inside, else the first).
-- back from a dungeon to a zone or a task's places: the route and its bar go, the foot is one row
-- Zoom (dungeon maps) -------------------------------------------------------------------------------
-- The dungeon view keeps zoom (1-6) and pan (pixels of the zoomed canvas past the box's top left) on its
-- view table. The mouse wheel zooms at the cursor, a drag moves the map (right button always, left when
-- not editing), +/-/reset buttons sit in the box's top right, and "follow" (on by default) keeps your
-- dot in the middle while zoomed, until you drag (then for 6 s it leaves the map where you put it).
local ZOOM_MAX, FOLLOW_PAUSE = 6, 6

function Map:ApplyZoom()
	local v = self.dungeonView
	local z = v and (v.zoom or 1) or 1
	local w, h = self.w or 0, self.h or 0
	local cw, ch = w * z, h * z
	local px, py = v and (v.panX or 0) or 0, v and (v.panY or 0) or 0
	px = math.max(0, math.min(math.max(0, cw - w), px))
	py = math.max(0, math.min(math.max(0, ch - h), py))
	if v then v.panX, v.panY = px, py end
	self.cw, self.ch, self.zoom = cw, ch, z
	self.canvas:SetSize(math.max(1, cw), math.max(1, ch))
	self.canvas:ClearAllPoints()
	self.canvas:SetPoint("TOPLEFT", self.box, "TOPLEFT", -px, py)
end

-- zoom to z, keeping the map spot at box pixel (bx, by) where it is (default: the middle)
function Map:SetZoom(z, bx, by)
	local v = self.dungeonView
	if not (v and self.w and self.w > 0) then return end
	z = math.max(1, math.min(ZOOM_MAX, z))
	bx, by = bx or self.w / 2, by or self.h / 2
	local u = ((v.panX or 0) + bx) / (self.cw or self.w)
	local t = ((v.panY or 0) + by) / (self.ch or self.h)
	v.zoom = z
	v.panX, v.panY = u * self.w * z - bx, t * self.h * z - by
	self:ApplyZoom()
	if self.uiMap then self:DrawArt(self.uiMap, self.cw, self.ch) end
	if QL.DrawDungeonRoute then QL.DrawDungeonRoute(self, v) end
	self.meCur = nil
	self:PlacePlayer()
	self:RefreshZoomBar()
end

-- the cursor on the box, in box pixels from its top left (nil off the box)
function Map:CursorInBox()
	if not (GetCursorPosition and self.box) then return nil end
	local cx, cy = GetCursorPosition()
	local s = self.box:GetEffectiveScale() or 1
	local left, top = self.box:GetLeft(), self.box:GetTop()
	if not (cx and left and top) then return nil end
	return cx / s - left, top - cy / s
end

-- every frame while a dungeon is shown: drag the map, or follow the player while zoomed
function Map:ZoomStep()
	local v = self.dungeonView
	local d = self.drag
	if d then
		local bx, by = self:CursorInBox()
		if bx then
			local dx, dy = bx - d.bx, by - d.by
			if not d.moved and math.abs(dx) + math.abs(dy) > 4 then d.moved = true end
			if d.moved then
				v.panX, v.panY = d.px - dx, d.py - dy
				v.draggedAt = GetTime and GetTime() or 0
				self:ApplyZoom()
			end
		end
		return
	end
	local cur = self.meCur
	if v.follow ~= false and (v.zoom or 1) > 1 and cur and self.me:IsShown() then
		local now = GetTime and GetTime() or 0
		if not v.draggedAt or now - v.draggedAt > FOLLOW_PAUSE then
			v.panX, v.panY = cur[1] * self.cw - self.w / 2, cur[2] * self.ch - self.h / 2
			self:ApplyZoom()
		end
	end
end

-- the wheel, the drag and the click (passed to self.onMapClick when it was not a drag)
function Map:EnableZoom()
	if self.zoomHooked then return end
	self.zoomHooked = true
	local box = self.box
	box:EnableMouse(true)
	if box.EnableMouseWheel then box:EnableMouseWheel(true) end
	box:SetScript("OnMouseWheel", function(_, delta)
		if not self.dungeonView then return end
		local bx, by = self:CursorInBox()
		self:SetZoom((self.dungeonView.zoom or 1) * (delta > 0 and 1.25 or 0.8), bx, by)
	end)
	box:SetScript("OnMouseDown", function(_, button)
		local v = self.dungeonView
		if not v then return end
		if button == "RightButton" or (button == "LeftButton" and not v.edit) then
			local bx, by = self:CursorInBox()
			if bx then self.drag = { button = button, bx = bx, by = by, px = v.panX or 0, py = v.panY or 0 } end
		end
	end)
	box:SetScript("OnMouseUp", function(_, button)
		local d = self.drag
		self.drag = nil
		if d and d.moved then return end
		if self.onMapClick then self.onMapClick(button) end
	end)
end

-- +, -, the whole floor and follow, over the box's top right (dungeon maps only)
function Map:RefreshZoomBar()
	local T = QL.Theme
	local v = self.dungeonView
	if not self.zoomBar then
		local bar = CreateFrame("Frame", nil, self.box)
		bar:SetSize(4 * 30, 24)
		bar:SetPoint("TOPRIGHT", self.box, "TOPRIGHT", -6, -6)
		bar:SetFrameLevel(self.box:GetFrameLevel() + 60)
		local function button(i, w, label, tip, fn)
			local b = T.Button(bar, w, 22)
			b.label:SetText(label)
			b.tipKey = tip
			b:SetScript("OnClick", fn)
			local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
			b:SetScript("OnEnter", function(btn)
				if enter then enter(btn) end
				local tt = QL.Tip()
				tt:SetOwner(btn, "ANCHOR_BOTTOM")
				tt:AddLine(L(btn.tipKey), 1, 1, 1)
				tt:AddLine(L("Mouse wheel: zoom at the cursor. Drag: move the map (the right button always)."), 0.7, 0.7, 0.7, true)
				tt:Show()
			end)
			b:SetScript("OnLeave", function(btn) if leave then leave(btn) end; QL.Tip():Hide() end)
			return b
		end
		bar.zin = button(1, 26, "+", "Zoom in", function() self:SetZoom((self.dungeonView and self.dungeonView.zoom or 1) * 1.5) end)
		bar.zout = button(2, 26, "-", "Zoom out", function() self:SetZoom((self.dungeonView and self.dungeonView.zoom or 1) / 1.5) end)
		bar.reset = button(3, 34, "1:1", "The whole floor", function() self:SetZoom(1) end)
		bar.follow = button(4, 54, "", "Follow me", function()
			local vv = self.dungeonView
			if not vv then return end
			vv.follow = vv.follow == false
			vv.draggedAt = nil
			self:RefreshZoomBar()
		end)
		bar.follow:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
		bar.reset:SetPoint("RIGHT", bar.follow, "LEFT", -4, 0)
		bar.zout:SetPoint("RIGHT", bar.reset, "LEFT", -4, 0)
		bar.zin:SetPoint("RIGHT", bar.zout, "LEFT", -4, 0)
		self.zoomBar = bar
	end
	local bar = self.zoomBar
	bar:SetShown(v ~= nil)
	if not v then return end
	bar.follow.label:SetText(L("Follow"))
	bar.follow:SetActive(v.follow ~= false)
	bar.zout:SetAlpha((v.zoom or 1) > 1 and 1 or 0.4)
	bar.reset:SetAlpha((v.zoom or 1) > 1 and 1 or 0.4)
	bar.zin:SetAlpha((v.zoom or 1) < ZOOM_MAX and 1 or 0.4)
end

function Map:LeaveDungeon()
	if self.droute and QL.HideDungeonRoute then QL.HideDungeonRoute(self) end
	if self.routeBar then self.routeBar:Hide() end
	if self.zoomBar then self.zoomBar:Hide() end
	self.drag, self.meCur, self.meGoal = nil, nil, nil
	if self.playBtn then self.playBtn:Hide() end
	self.footH = nil
	self.footFrame:SetHeight(34)
end

function Map:ShowDungeon(view, animate)
	local T, C = QL.Theme, QL.Theme.C
	self.frame:Show()
	-- two rows under the map (not in a compact map): your route's bar, then the floors
	if not self.compact then
		self.footH = 66
		self.footFrame:SetHeight(66)
	end
	self:SpotMode(true)
	self.view = nil
	self.dungeonView = view
	for _, d in ipairs(self.spots or {}) do d:Hide() end
	if self.srcLegend then self.srcLegend:SetText("") end
	local floors = QL.DungeonFloors and QL.DungeonFloors(view.area) or {}
	if not view.floor then
		view.floor = QL.DungeonFloorOf and QL.DungeonFloorOf(view.area, (QL.PlayerPosition())) or 1
	end
	view.floor = math.max(1, math.min(view.floor, math.max(1, #floors)))
	local floor = floors[view.floor]
	local info = QL.DungeonInfo and QL.DungeonInfo(view.area)
	self.kicker:SetText(L("Dungeon map"))
	self.title:SetText(info and info.name or ("#" .. tostring(view.area)))
	if #floors == 0 then
		self.sub:SetText(L("No map of this dungeon on this client."))
	else
		self.sub:SetText(L("Floor %d of %d"):format(view.floor, #floors) .. (floor and floor.name and ("  ·  " .. floor.name) or ""))
	end
	self:Fit(floor and floor.map or nil)
	if floor and not floor.art then self.noArt:SetText(L("No map picture for this floor on this client")) end
	-- the other floors
	local bi, prev = 0, nil
	if #floors > 1 then
		for n = 1, #floors do
			bi = bi + 1
			local b = self:MapButton(bi)
			b.floor = n
			b:SetLabel(L("Floor %d"):format(n))
			b:SetWidth(70)
			b:SetActive(n == view.floor)
			b:ClearAllPoints()
			if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("BOTTOMLEFT", self.footFrame, "BOTTOMLEFT", 12, 6) end
			b:Show()
			prev = b
		end
	end
	for i = bi + 1, #(self.mapButtons or {}) do self.mapButtons[i]:Hide() end
	self.foot:SetText("")
	-- your route on it, its bar, and the map window for playing
	if QL.DrawDungeonRoute then QL.DrawDungeonRoute(self, view) end
	if not self.compact and QL.RefreshDungeonRouteBar then
		QL.RefreshDungeonRouteBar(self)
		if not self.playBtn then
			self.playBtn = T.Button(self.footFrame, 150, 24)
			self.playBtn:SetPoint("BOTTOMRIGHT", self.footFrame, "BOTTOMRIGHT", -12, 6)
			self.playBtn:SetScript("OnClick", function()
				if self.dungeonView and QL.ShowDungeonMapWindow then QL.ShowDungeonMapWindow(self.dungeonView.area) end
			end)
			if QL.NewDot then QL.NewDot(self.playBtn, "dungeonPlay") end
		end
		self.playBtn:SetLabel(L("Open while playing"))
		self.playBtn:Show()
	end
	-- zoom: the wheel, dragging, the buttons in the corner
	self:EnableZoom()
	self:RefreshZoomBar()
	self:PlacePlayer()
	self:DrawQuestie(nil)
	if animate then
		self.clockReset()
		self.box:SetAlpha(0)
		self.animating = true
	else
		self.box:SetAlpha(1)
	end
end

function Map:ShowSpots(view, ctx, animate)
	local T, C = QL.Theme, QL.Theme.C
	local f = self.frame
	f:Show()
	self:SpotMode(true)
	self:LeaveDungeon()
	self.dungeonView = nil
	self.view = view
	view.data = view.data or QL.TaskSources(view.kind, view.id)
	local data = view.data
	-- the map: the one picked under the map, else the player's own when it has places, else the fullest
	local map = view.map
	if not map then
		local here = QL.PlayerPosition()
		for _, m in ipairs(data.maps) do if m.map == here then map = here end end
		map = map or (data.maps[1] and data.maps[1].map)
		-- no known place at all: still show the map you stand on, not an empty grid
		map = map or here
	end
	view.map = map
	local what = view.kind == "item" and L("Collect") or (view.kind == "npc" or view.kind == "name") and L("Slay") or view.kind == "area" and L("Explore") or L("Use")
	self.kicker:SetText(view.kind == "name" and L("Creatures") or L("Where to find"))
	self.title:SetText(view.name or "?")
	local names = {}
	for i, src in ipairs(data.sources) do
		if i > 3 then names[#names + 1] = L("+%d more"):format(#data.sources - 3); break end
		names[#names + 1] = src.name
	end
	local here = 0
	for _, m in ipairs(data.maps) do if m.map == map then here = m.count end end
	-- the name of the map shown, so it is clear which one this is
	local mapName = map and QL.MapName and QL.MapName(map)
	local mapPart = (mapName and mapName ~= "") and (L("Map") .. " : " .. mapName) or nil
	if #data.sources == 0 then
		self.sub:SetText(L("No known places for this in the database.") .. (mapPart and ("  ·  " .. mapPart) or ""))
	else
		local lead = view.kind == "item" and L("Drops from: ") or ""
		self.sub:SetText(lead .. table.concat(names, ", ") .. (mapPart and ("  ·  " .. mapPart) or "") .. "  ·  " .. L("%d places on this map"):format(here))
	end

	local w, h = self:Fit(map)
	-- the places, one colour per source; the first sources drawn last (on top)
	local colors = sourceColors()
	local n = 0
	local label = view.questId and (what .. ": " .. QL.QuestTitle(view.questId)) or what
	for si = #data.sources, 1, -1 do
		local src = data.sources[si]
		local c = colors[(si - 1) % #colors + 1]
		src.color = c
		for _, p in ipairs(src.points) do
			if p.map == map then
				n = n + 1
				local d = self:Spot(n)
				d.map, d.x, d.y = p.map, p.x, p.y
				d.sourceName, d.color, d.label = src.name, c, label
				-- an item view says which item: "Drops: Deadly Blunderbuss"
				local drops = view.kind == "item" and L("Drops: %s"):format(view.name or "?") or nil
				d.what = (src.kind == "reward" or src.kind == "container" or src.kind == "vendor") and nil
					or (src.kind == "object" and (drops and (L("Object") .. " · " .. drops) or L("Object")) or drops)
				d.core:SetVertexColor(c[1], c[2], c[3], 1)
				d:ClearAllPoints()
				d:SetPoint("CENTER", self.box, "TOPLEFT", p.x * w, -p.y * h)
				d:SetFrameLevel(self.pinLayer:GetFrameLevel() + 1 + math.min(#data.sources - si, 20))
				d:Show()
			end
		end
	end
	for i = n + 1, #(self.spots or {}) do self.spots[i]:Hide() end
	-- a short list: bigger dots with a ring, above your own dot
	local few = n > 0 and n <= 6
	for i = 1, n do
		local d = self.spots[i]
		d.baseCore, d.baseEdge = few and 9 or 5, few and 13 or 8
		d.core:SetSize(d.baseCore, d.baseCore); d.edge:SetSize(d.baseEdge, d.baseEdge)
		d.ring:SetShown(few)
		if few then
			d.ring:SetVertexColor(d.color[1], d.color[2], d.color[3], 0.9)
			d:SetFrameLevel(self.pinLayer:GetFrameLevel() + 55)
		end
	end
	self.shownSpots = n
	self:PlacePlayer()
	self:DrawQuestie(map)

	-- under the map: the sources in their colours, and the other maps with places
	if not self.srcLegend then
		self.srcLegend = T.Text(self.footFrame, 11, C.muted)
		self.srcLegend:SetPoint("LEFT", 18, 0)
	end
	local parts = {}
	for i, src in ipairs(data.sources) do
		if i > 4 then break end
		local c = src.color
		parts[#parts + 1] = ("|T%sdisc:9:9:0:0:64:64:0:64:0:64:%d:%d:%d|t "):format(MEDIA, math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)) .. src.name
	end
	self.srcLegend:SetText(table.concat(parts, "    "))
	local bi = 0
	local prev
	for _, m in ipairs(data.maps) do
		if m.map ~= map and bi < 3 then
			bi = bi + 1
			local b = self:MapButton(bi)
			b.map = m.map
			b:SetActive(false)
			b:SetLabel(((QL.MapName and QL.MapName(m.map)) or ("#" .. m.map)) .. " (" .. m.count .. ")")
			b:SetWidth(math.max(70, (b.label and b.label.GetStringWidth and b.label:GetStringWidth() or 90) + 20))
			b:ClearAllPoints()
			if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("RIGHT", self.footFrame, "RIGHT", -12, 0) end
			b:Show()
			prev = b
		end
	end
	for i = bi + 1, #(self.mapButtons or {}) do self.mapButtons[i]:Hide() end
	self.foot:SetText("")

	if animate then
		self.clockReset()
		self.box:SetAlpha(0)
		self.animating = true
	else
		self.box:SetAlpha(1)
	end
end
