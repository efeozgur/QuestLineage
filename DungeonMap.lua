-- Dungeon maps: a dungeon's floors and the picture of each, for the Dungeons tab's map (ZoneMap.lua
-- Map:ShowDungeon) and later its routes.
--
-- The client may give no map art for a dungeon's uiMap (C_Map.GetMapArtLayers is empty for The
-- Deadmines' 291 on WoW Forever), but it still ships the classic floor pictures as files:
-- Interface\WorldMap\<Dir>\<Dir><floor>_<tile>, twelve 256 px tiles of a 1002 x 668 picture, as the
-- old world map drew them. <Dir> is the dungeon's English name without spaces and signs
-- ("TheDeadmines"); a few drop "The" or keep only the first word, so those are tried too.
--
--   QL.DungeonFloors(area) -> { { index, map, tiles, art = "client" | "files" | nil }, ... }
--     map: the floor's uiMap when one is named like the dungeon (else a stand-in key, negative);
--     tiles: the floor's file base ("...\TheDeadmines1_") when the files are there. Cached.
--   QL.DungeonFloorTiles(map) -> file base | nil   (ZoneMap.lua's QL.ZoneMapArt asks it)
--   QL.DungeonFloorOf(area, map) -> floor index | nil

local _, QL = ...

local floorCache = {}
local tilesByMap = {}

local nameScan

function QL.ResetDungeonFloors()
	floorCache, tilesByMap, nameScan = {}, {}, nil
end

local function call(ns, name, ...)
	local fn = type(ns) == "table" and ns[name]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if ok then return a, b end
	return nil
end

-- true / false when the client can tell whether a file is there, nil when it cannot
local function fileThere(path)
	local fn = rawget(_G, "GetFileIDFromPath")
	if type(fn) ~= "function" then return nil end
	local ok, id = pcall(fn, path)
	return ok and type(id) == "number" and id > 0
end

-- the folder names a dungeon's pictures may use, most likely first
function QL.DungeonDirNames(name)
	local out, seen = {}, {}
	local function add(s)
		if type(s) == "string" and s ~= "" and not seen[s] then seen[s] = true; out[#out + 1] = s end
	end
	if type(name) ~= "string" then return out end
	add((name:gsub("[^%w]", "")))
	add((name:gsub("^The%s+", ""):gsub("[^%w]", "")))
	add(name:match("^(%w+)"))
	return out
end

-- uiMaps named like the dungeon, lowest id first (asked once per session; ids 1-2500)
local function mapsNamed(name)
	if not (C_Map and C_Map.GetMapInfo) then return {} end
	if not nameScan then
		nameScan = {}
		for id = 1, 2500 do
			local info = call(C_Map, "GetMapInfo", id)
			if type(info) == "table" and type(info.name) == "string" then
				local list = nameScan[info.name]
				if not list then list = {}; nameScan[info.name] = list end
				list[#list + 1] = id
			end
		end
	end
	return nameScan[name] or {}
end

local function clientArt(map)
	local files = map and map > 0 and call(C_Map, "GetMapArtLayerTextures", map, 1)
	return type(files) == "table" and #files > 0
end

function QL.DungeonFloors(area)
	if floorCache[area] then return floorCache[area] end
	local info = QL.DungeonInfo and QL.DungeonInfo(area)
	if not info then return {} end
	-- the maps: named like the dungeon, and the database's map for the area
	local maps, have = {}, {}
	for _, id in ipairs(mapsNamed(info.name)) do
		if not have[id] then have[id] = true; maps[#maps + 1] = id end
	end
	local base = QL.AreaUiMap and QL.AreaUiMap(area)
	if base and not have[base] then have[base] = true; maps[#maps + 1] = base end
	table.sort(maps)
	-- the picture files: the first folder whose floor 1 is there; floors counted while files are
	local dir, count = nil, 0
	for _, d in ipairs(QL.DungeonDirNames(info.name)) do
		local there = fileThere("Interface\\WorldMap\\" .. d .. "\\" .. d .. "1_1")
		if there == true then
			dir = d
			for n = 1, 12 do
				if fileThere("Interface\\WorldMap\\" .. d .. "\\" .. d .. n .. "_1") then count = n else break end
			end
			break
		elseif there == nil then
			-- the client cannot tell: take the usual name, one floor per map
			dir, count = d, #maps
			break
		end
	end
	-- more floors in files than maps named like the dungeon: the next ids are tried, kept only when
	-- they sit under the same parent map with the same map type (floor maps are numbered in a row:
	-- The Deadmines 291, 292; the second one is not named like the dungeon on this client)
	if #maps > 0 and count > #maps then
		local first = call(C_Map, "GetMapInfo", maps[1])
		local id = maps[#maps]
		while #maps < count and type(first) == "table" do
			id = id + 1
			local info = call(C_Map, "GetMapInfo", id)
			if type(info) == "table" and info.parentMapID == first.parentMapID and info.mapType == first.mapType then
				maps[#maps + 1] = id
			else
				break
			end
		end
	end
	local floors = {}
	for i = 1, math.max(#maps, count) do
		local map = maps[i] or -(area * 10 + i)
		local tiles = (dir and i <= count) and ("Interface\\WorldMap\\" .. dir .. "\\" .. dir .. i .. "_") or nil
		local art = clientArt(map) and "client" or (tiles and "files") or nil
		floors[i] = { index = i, map = map, tiles = tiles, art = art }
		if tiles then tilesByMap[map] = tiles end
	end
	floorCache[area] = floors
	return floors
end

function QL.DungeonFloorTiles(map)
	return tilesByMap[map]
end

function QL.DungeonFloorOf(area, map)
	if not map then return nil end
	for _, f in ipairs(QL.DungeonFloors(area)) do
		if f.map == map then return f.index end
	end
	return nil
end
