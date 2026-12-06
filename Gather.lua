-- QuestLineage: nearby ore veins and herbs on the world map and the minimap.
-- The spots are QuestieDB's object spawns (QL.GATHER_NODES and index.gather, Services.lua): places
-- where a vein or herb CAN appear, not where one stands now (veins move between spots), so every
-- tooltip says so. Only spots within `gatherRadius` yards of you are marked.
-- Each kind has its own colour; a ring in the game's skill colours says what it does for your skill
-- (red: too high, orange / yellow / green: skill up, grey: none). Skills come from QL.ProfessionRanks.
-- Settings (Options page "Gathering"): gatherMap, gatherMinimap, gatherRadius, gatherMining,
-- gatherHerbs, gatherGrey, gatherAbove, gatherWithout.
--   QL.GatherDifficulty(skill, req), QL.GatherKindsShown(ranks, db), QL.GatherMapSpots(map),
--   QL.GatherNearby(map, px, py, radius, kinds), QL.RefreshGatherMap(); test hooks QL.gatherWorld,
--   QL.gatherMinimapShown.

local ADDON, QL = ...
local L = QL.L
local MEDIA = "Interface\\AddOns\\" .. (ADDON or "QuestLineage") .. "\\Media\\"

-- colour per kind (herbs not listed are green)
local KIND_COLOR = {
	["Copper Vein"] = { 0.90, 0.52, 0.27 }, ["Tin Vein"] = { 0.62, 0.70, 0.74 }, ["Incendicite Mineral Vein"] = { 0.95, 0.35, 0.25 },
	["Silver Vein"] = { 0.85, 0.88, 0.92 }, ["Ooze Covered Silver Vein"] = { 0.85, 0.88, 0.92 }, ["Lesser Bloodstone Deposit"] = { 0.80, 0.20, 0.25 },
	["Iron Deposit"] = { 0.55, 0.55, 0.60 }, ["Indurium Mineral Vein"] = { 0.55, 0.65, 0.85 }, ["Gold Vein"] = { 1.00, 0.82, 0.25 },
	["Ooze Covered Gold Vein"] = { 1.00, 0.82, 0.25 }, ["Mithril Deposit"] = { 0.35, 0.85, 0.80 }, ["Ooze Covered Mithril Deposit"] = { 0.35, 0.85, 0.80 },
	["Truesilver Deposit"] = { 0.75, 0.85, 1.00 }, ["Ooze Covered Truesilver Deposit"] = { 0.75, 0.85, 1.00 }, ["Dark Iron Deposit"] = { 0.65, 0.22, 0.20 },
	["Small Thorium Vein"] = { 0.45, 0.85, 0.40 }, ["Ooze Covered Thorium Vein"] = { 0.45, 0.85, 0.40 }, ["Rich Thorium Vein"] = { 0.30, 0.95, 0.45 },
	["Ooze Covered Rich Thorium Vein"] = { 0.30, 0.95, 0.45 }, ["Hakkari Thorium Vein"] = { 0.30, 0.95, 0.45 },
	["Peacebloom"] = { 0.95, 0.95, 0.75 }, ["Silverleaf"] = { 0.80, 0.90, 0.85 }, ["Earthroot"] = { 0.70, 0.55, 0.35 },
	["Mageroyal"] = { 0.85, 0.45, 0.85 }, ["Briarthorn"] = { 0.60, 0.75, 0.35 }, ["Kingsblood"] = { 0.85, 0.25, 0.35 },
	["Goldthorn"] = { 1.00, 0.80, 0.30 }, ["Firebloom"] = { 1.00, 0.45, 0.20 }, ["Purple Lotus"] = { 0.70, 0.45, 1.00 },
	["Black Lotus"] = { 0.35, 0.30, 0.45 }, ["Ghost Mushroom"] = { 0.70, 0.75, 0.95 }, ["Icecap"] = { 0.70, 0.90, 1.00 },
}
local HERB_COLOR = { 0.45, 0.85, 0.45 }

local DIFF_COLOR = {
	red = { 1.00, 0.25, 0.25 }, orange = { 1.00, 0.50, 0.25 }, yellow = { 1.00, 0.95, 0.20 },
	green = { 0.25, 0.80, 0.25 }, grey = { 0.55, 0.55, 0.55 },
}
local DIFF_TEXT = {
	red = "Above your skill", orange = "Raises your skill", yellow = "Usually raises your skill",
	green = "Rarely raises your skill", grey = "No longer raises your skill",
}

function QL.GatherColor(name)
	local c = KIND_COLOR[name]
	if c then return c end
	local v = QL.GATHER_NODES and QL.GATHER_NODES[name]
	return (v and v[1] == "Herbalism") and HERB_COLOR or { 0.8, 0.8, 0.8 }
end

-- The game's gathering colours: red below the skill, orange until +25, yellow until +50, green
-- until +100, then grey. nil when the skill is not known.
function QL.GatherDifficulty(skill, req)
	if type(skill) ~= "number" or type(req) ~= "number" then return nil end
	if skill < req then return "red" end
	if skill < req + 25 then return "orange" end
	if skill < req + 50 then return "yellow" end
	if skill < req + 100 then return "green" end
	return "grey"
end

-- Which kinds to mark: { [name] = { prof, req, skill, diff } }. ranks = QL.ProfessionRanks() (nil when
-- the client lists no skills: then every kind of the switched-on professions shows, unjudged).
function QL.GatherKindsShown(ranks, db)
	db = db or QL.DB()
	local out = {}
	for name, v in pairs(QL.GATHER_NODES or {}) do
		local prof, req = v[1], v[2]
		local on = (prof == "Mining" and db.gatherMining ~= false) or (prof == "Herbalism" and db.gatherHerbs ~= false)
		local skill = ranks and ranks[prof]
		local has = ranks == nil or skill ~= nil or (ranks._spell and ranks._spell[prof]) == true
		if on and (has or db.gatherWithout == true) then
			local diff = QL.GatherDifficulty(skill, req)
			local show = true
			if diff == "red" and db.gatherAbove ~= true then show = false end
			if diff == "grey" and db.gatherGrey == false then show = false end
			if show then out[name] = { prof = prof, req = req, skill = skill, diff = diff } end
		end
	end
	return out
end

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

-- Every node spot that falls on (or just around) a map, in that map's 0-1 coordinates; built once per
-- map and session. Each spawn area's map is placed on `map` by projecting two corners (maps are
-- axis-aligned rectangles in world space), so 14 000 spots cost a few hundred projections.
local mapSpots = {}
QL.On("INDEX_READY", function() mapSpots = {} end)

function QL.GatherMapSpots(map)
	if type(map) ~= "number" then return {} end
	if mapSpots[map] then return mapSpots[map] end
	local out = {}
	local gather = QL.index and QL.index.gather
	if not gather then return out end -- not cached: the index may still come
	local frames = {}
	local function frameOf(area)
		local f = frames[area]
		if f ~= nil then return f end
		f = false
		local ui = QL.AreaUiMap and QL.AreaUiMap(area)
		if ui == map then
			f = { 0, 0, 1, 1 }
		elseif ui and QL.ProjectToMap then
			local x0, y0 = QL.ProjectToMap(ui, 0, 0, map)
			local x1, y1 = QL.ProjectToMap(ui, 1, 1, map)
			if x0 and x1 and y0 and y1 then f = { x0, y0, x1 - x0, y1 - y0 } end
		end
		frames[area] = f
		return f
	end
	for name, ids in pairs(gather) do
		for _, id in ipairs(ids) do
			local spawns = QL.O(id, "spawns")
			if type(spawns) == "table" then
				for area, list in pairs(spawns) do
					local f = type(list) == "table" and frameOf(area)
					if f then
						for _, p in ipairs(list) do
							if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 then
								local x, y = f[1] + p[1] / 100 * f[3], f[2] + p[2] / 100 * f[4]
								if x > -0.5 and x < 1.5 and y > -0.5 and y < 1.5 then
									out[#out + 1] = { x = x, y = y, name = name }
								end
							end
						end
					end
				end
			end
		end
	end
	mapSpots[map] = out
	return out
end

-- Spots of the shown kinds within radius yards of (px, py) on map, nearest first:
-- { { map, x, y, name, dist, info = kinds[name] } }
function QL.GatherNearby(map, px, py, radius, kinds)
	local w, h = mapSize(map)
	if not w or not px or not py then return {} end
	local out = {}
	for _, s in ipairs(QL.GatherMapSpots(map)) do
		local info = kinds[s.name]
		if info then
			local dx, dy = (s.x - px) * w, (s.y - py) * h
			local d = math.sqrt(dx * dx + dy * dy)
			if d <= radius then out[#out + 1] = { map = map, x = s.x, y = s.y, name = s.name, dist = d, info = info } end
		end
	end
	table.sort(out, function(a, b) return a.dist < b.dist end)
	return out
end

local function radiusSetting()
	return math.max(100, math.min(3000, tonumber(QL.DB().gatherRadius) or 600))
end

-- The current list (cached 1 s: the player moves slowly compared with the redraws).
local near = { at = -10 }
local function now() return GetTime and GetTime() or 0 end
local function nearbyNow()
	local t = now()
	if t - near.at < 1 and near.list then return near.list, near.map end
	near.at = t
	local map, px, py = QL.PlayerPosition()
	if not map or not px or not (QL.IndexReady and QL.IndexReady()) then near.list, near.map = {}, nil; return near.list end
	local kinds = QL.GatherKindsShown(QL.ProfessionRanks and QL.ProfessionRanks())
	if not next(kinds) then near.list, near.map = {}, map; return near.list, map end
	near.list, near.map = QL.GatherNearby(map, px, py, radiusSetting(), kinds), map
	return near.list, map
end
function QL.GatherForget() near.at = -10 end
QL.On("SETTING_CHANGED", function(key) if type(key) == "string" and key:sub(1, 6) == "gather" then near.at = -10; pcall(QL.RefreshGatherMap) end end)
QL.Event("SKILL_LINES_CHANGED", function() if not QL.readingSkills then near.at = -10 end end)
QL.On("INDEX_READY", function() near.at = -10 end)

local function tip(owner, s)
	local t = QL.Tip()
	t:SetOwner(owner, "ANCHOR_RIGHT")
	local c = QL.GatherColor(s.name)
	t:AddLine(s.name, c[1], c[2], c[3])
	local info = s.info or {}
	local need = L("Needs %s %d"):format(L(info.prof or "?"), info.req or 0)
	if info.skill then need = need .. "  ·  " .. L("yours: %d"):format(info.skill) end
	t:AddLine(need, 0.85, 0.87, 0.92)
	if info.diff then
		local d = DIFF_COLOR[info.diff]
		t:AddLine(L(DIFF_TEXT[info.diff]), d[1], d[2], d[3])
	end
	if s.dist then t:AddLine(L("About %s from you (straight line)"):format(QL.FormatDistance(s.dist)), 0.6, 0.62, 0.68) end
	t:AddLine(L("A spot from the database where it can appear: it may not be there now (veins and herbs move between spots)."), 0.6, 0.62, 0.68, true)
	t:AddLine(L("Click: point the arrow here"), 0.24, 0.84, 0.78)
	t:Show()
end

local function point(s)
	if QL.SetArrowPoint then QL.SetArrowPoint(s.map, s.x, s.y, { title = s.name, label = L("Possible spot") }) end
end

-- A node mark: an ore chunk or a leaf (Media/gather_ore|herb.tga, white, tinted in the kind's colour)
-- on a soft glow of that colour, inside a ring in the skill colour. size = the icon's size in pixels.
local function sizeMark(b, size)
	local k = b.hover and 1.3 or 1
	size = size * k
	b.size = size
	b:SetSize(size + 4, size + 4)
	b.glow:SetSize(size * 2.3, size * 2.3)
	b.ring:SetSize(size * 1.55, size * 1.55)
	b.back:SetSize(size * 1.3, size * 1.3)
	b.icon:SetSize(size, size)
end

local function newMark(parent)
	local b = CreateFrame("Button", nil, parent)
	b.glow = b:CreateTexture(nil, "BACKGROUND")
	b.glow:SetTexture(MEDIA .. "gather_glow")
	b.glow:SetPoint("CENTER")
	b.back = b:CreateTexture(nil, "BORDER")
	b.back:SetTexture(MEDIA .. "disc")
	b.back:SetPoint("CENTER")
	b.back:SetVertexColor(0.04, 0.05, 0.07, 0.85)
	b.ring = b:CreateTexture(nil, "ARTWORK")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetPoint("CENTER")
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetPoint("CENTER")
	b:SetScript("OnEnter", function(self)
		if not self.spot then return end
		self.hover = true; sizeMark(self, self.base or 14)
		tip(self, self.spot)
	end)
	b:SetScript("OnLeave", function(self) self.hover = false; sizeMark(self, self.base or 14); QL.Tip():Hide() end)
	b:SetScript("OnClick", function(self) if self.spot then point(self.spot) end end)
	return b
end

local function markSize(base)
	local pct = math.max(50, math.min(250, tonumber(QL.DB().gatherSize) or 100))
	return base * pct / 100
end

local function paint(b, s, base)
	b.spot = s
	b.base = base
	local c = QL.GatherColor(s.name)
	local herb = s.info and s.info.prof == "Herbalism"
	b.icon:SetTexture(MEDIA .. (herb and "gather_herb" or "gather_ore"))
	b.icon:SetVertexColor(c[1], c[2], c[3], 1)
	b.glow:SetVertexColor(c[1], c[2], c[3], 0.55)
	local d = s.info and s.info.diff and DIFF_COLOR[s.info.diff]
	if d then b.ring:SetVertexColor(d[1], d[2], d[3], 1) else b.ring:SetVertexColor(1, 1, 1, 0.6) end
	b.hover = false
	sizeMark(b, base)
end

-- World map -------------------------------------------------------------------------------------------

local world = { marks = {} }
QL.gatherWorld = world

local function canvasScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

local function hideWorld(from)
	for i = from or 1, #world.marks do world.marks[i]:Hide() end
	if (from or 1) == 1 and world.circle then world.circle:Hide() end
end

local function placeWorld()
	local o = world.overlay
	if not o then return end
	local list, map = world.list or {}, world.map
	local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local w, h = o:GetWidth() or 0, o:GetHeight() or 0
	if #list == 0 or not map or type(mapID) ~= "number" or w <= 0 then hideWorld(1); world.shown = 0; return end
	local s = canvasScale()
	world.scale = s
	local n = 0
	for _, sp in ipairs(list) do
		local x, y = sp.x, sp.y
		if mapID ~= map then x, y = QL.ProjectToMap(map, sp.x, sp.y, mapID) end
		if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			n = n + 1
			local b = world.marks[n]
			if not b then b = newMark(o); world.marks[n] = b end
			paint(b, sp, markSize(16))
			b:SetScale(1 / s)
			b:ClearAllPoints()
			b:SetPoint("CENTER", o, "TOPLEFT", x * w * s, -y * h * s)
			b:SetFrameLevel(o:GetFrameLevel() + 1)
			b:Show()
		end
	end
	hideWorld(n + 1)
	world.shown = n
	-- a faint circle: "nearby" means inside it
	local pm, px, py = QL.PlayerPosition()
	local mw = mapSize(mapID)
	if pm and px and mw and world.circle then
		local cx, cy = px, py
		if pm ~= mapID then cx, cy = QL.ProjectToMap(pm, px, py, mapID) end
		if cx then
			local d = 2 * radiusSetting() / mw * w
			world.circle:ClearAllPoints()
			world.circle:SetPoint("CENTER", o, "TOPLEFT", cx * w, -cy * h)
			world.circle:SetSize(d, d)
			world.circle:Show()
		else
			world.circle:Hide()
		end
	end
end

function QL.RefreshGatherMap()
	if not world.overlay then return end
	local shown = WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()
	if not shown or QL.DB().gatherMap == false then world.list = nil; hideWorld(1); world.shown = 0; return end
	near.at = -10
	world.list, world.map = nearbyNow()
	placeWorld()
end

local function ensureOverlay()
	if world.overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local o = CreateFrame("Frame", nil, canvas)
	o:SetAllPoints(canvas)
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	-- under the quest pins and the route (ZoneMap.lua, MapRoute.lua sit at this level and above)
	o:SetFrameLevel(math.max(1, ((level and level.startLevel) or ((canvas:GetFrameLevel() or 1) + 2100)) - 60))
	world.circle = o:CreateTexture(nil, "BACKGROUND")
	world.circle:SetTexture(MEDIA .. "ring")
	world.circle:SetVertexColor(0.24, 0.84, 0.78, 0.35)
	world.circle:Hide()
	world.overlay = o
	local since, moved = 0, 0
	o:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		since, moved = since + elapsed, moved + elapsed
		if moved >= 2 then moved = 0; pcall(QL.RefreshGatherMap); return end -- you walk: the nearby set moves
		if since < 0.15 then return end
		since = 0
		if world.list and #world.list > 0 and canvasScale() ~= world.scale then pcall(placeWorld) end
	end)
	o:SetScript("OnSizeChanged", function() pcall(placeWorld) end)
	if hooksecurefunc and WorldMapFrame.SetMapID then
		hooksecurefunc(WorldMapFrame, "SetMapID", function() pcall(placeWorld) end)
	end
end

local function hookWorld()
	if not WorldMapFrame or world.hooked then return end
	world.hooked = true
	WorldMapFrame:HookScript("OnShow", function()
		local ok, err = pcall(ensureOverlay)
		if not ok then QL.Debug("gather map: " .. tostring(err)) end
		pcall(QL.RefreshGatherMap)
	end)
	WorldMapFrame:HookScript("OnHide", function() hideWorld(1) end)
	if WorldMapFrame:IsShown() then pcall(ensureOverlay); pcall(QL.RefreshGatherMap) end
end
QL.Event("PLAYER_LOGIN", function() pcall(hookWorld) end)
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hookWorld) end end)

-- Minimap ---------------------------------------------------------------------------------------------

local mm = { marks = {} }
local MM_MAX = 40

local function drawMinimap()
	local f = mm.frame
	if not f then return end
	local db = QL.DB()
	local n = 0
	if db.gatherMinimap ~= false then
		local list, map = nearbyNow()
		local pm, px, py = QL.PlayerPosition()
		local w, h
		if pm then w, h = mapSize(pm) end
		if list and #list > 0 and pm == map and px and w then
			local half = (Minimap:GetWidth() or 140) / 2
			local radius = QL.MinimapYards and QL.MinimapYards() or 150
			local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
			local facing = GetPlayerFacing and GetPlayerFacing()
			if facing ~= nil and issecretvalue and issecretvalue(facing) then facing = nil end
			for _, s in ipairs(list) do
				if n >= MM_MAX then break end
				local nx, ny = QL.MinimapOffset((s.x - px) * w, (s.y - py) * h, facing, rotate, radius)
				if nx * nx + ny * ny <= 0.88 then
					n = n + 1
					local b = mm.marks[n]
					if not b then b = newMark(f); mm.marks[n] = b end
					if b.spot ~= s or b.base ~= markSize(12) then paint(b, s, markSize(12)) end
					b:ClearAllPoints()
					b:SetPoint("CENTER", f, "CENTER", nx * half, ny * half)
					b:Show()
				end
			end
		end
	end
	for i = n + 1, #mm.marks do mm.marks[i]:Hide() end
	QL.gatherMinimapShown = n
end
QL.DrawGatherMinimap = function() local ok, err = pcall(drawMinimap); if not ok then QL.Debug("gather minimap: " .. tostring(err)) end end

QL.Event("PLAYER_LOGIN", function()
	if not (Minimap and CreateFrame) then return end
	local f = CreateFrame("Frame", nil, Minimap)
	f:SetAllPoints(Minimap)
	f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 4) -- under the route (MapRoute.lua: +5)
	mm.frame = f
	local since = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 0.1 then return end
		since = 0
		QL.DrawGatherMinimap()
	end)
end)
