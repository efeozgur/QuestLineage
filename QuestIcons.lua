-- Quest icons on the maps, as a quest helper draws them: for every quest in your log an icon at every
-- spawn of what its open objectives ask (swords to slay, a bag to collect, a hand to use, a bubble to
-- talk: Media/obj_*), the one to hand it in to with a "?", and the quests to take on the shown map
-- with a "!" (yellow; blue for a repeatable quest, as the game draws them; a small grey "!" for one
-- still too high while "level too low" is shown on the window's map; a dungeon quest shows the
-- dungeon's gateway with the "!" or "?" small in its corner). On the world map (every icon of the
-- shown map; a continent map gives every zone of the continent its quests to take) and on the
-- minimap (the nearest, within its radius). The idea is Questie's (GPL): nothing of its code or files
-- is used; the data comes through QuestieDB's public API like everything else.
--
-- Settings: mapQuestIcons (the world map), minimapQuestIcons, mapQuestGivers (the "!"),
-- mapObjectiveSpawns (the objective icons). While mapQuestIcons is on, ZoneMap.lua's one-pin-per-quest
-- layer stays off the world map (the window's zone map keeps it).
--   QL.QuestMapIcons(mapID, ctx) -> { {x, y, kind, status, id, label, count, repeatable, corner} } (0-1 on mapID)
--   QL.QuestIconCounts() -> what the world map shows (for the key)
--   QL.RefreshQuestIcons(), test hooks QL.questIconsShown (world), QL.questIconsOnMinimap

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local PER_TASK = 80      -- spawns per objective (evenly picked when a creature stands in more places)
local PER_PERSON = 6     -- spawns of one giver or ender
local WORLD_MAX = 500    -- icons drawn on the world map
local MM_MAX = 60        -- icons on the minimap
local CELL = 0.004       -- map units: spawns of one objective this close count once
local YELLOW = { 1, 0.82, 0 }
local BLUE = { 0.32, 0.66, 1 }     -- a repeatable quest's "!" and "?"
-- objective icons, one colour per kind so a glance tells them apart
local KIND_COLOR = {
	slay = { 1, 0.42, 0.36 },   -- red: to slay
	loot = { 1, 0.78, 0.3 },    -- gold: to collect
	use = { 0.45, 0.9, 0.5 },   -- green: to use
	talk = { 0.92, 0.92, 1 },   -- white: to talk to
}
local OBJ_CELL, MARK_CELL = 24, 14 -- screen pixels: what falls in one cell shares one icon
local GREY = { 0.55, 0.55, 0.55 }  -- too high for now

-- Points --------------------------------------------------------------------------------------------

local function sample(points, max)
	if #points <= max then return points end
	local out, step = {}, #points / max
	for i = 0, max - 1 do out[#out + 1] = points[math.floor(i * step) + 1] end
	return out
end

-- Spawns never change: points are kept for the session (cleared with the index), so a kill that
-- redraws the icons only asks the quest log again, not the database.
local pointCache = {}
QL.On("INDEX_READY", function() pointCache = {} end)

-- spawns of a task's creature/object (or an item's droppers), its patrol points left to the line
local function taskPoints(task)
	local kind = task.kind == "npc" and "npc" or task.kind == "object" and "object" or task.kind == "item" and "item" or nil
	if not kind or not QL.SpawnPoints then return {} end
	local key = "t:" .. kind .. ":" .. tostring(task.id)
	if pointCache[key] then return pointCache[key] end
	local out = {}
	for _, p in ipairs(QL.SpawnPoints(kind, task.id) or {}) do
		if not p.patrol then out[#out + 1] = p end
	end
	out = sample(out, PER_TASK)
	pointCache[key] = out
	return out
end

-- spawns of the quest's giver or ender (startedBy / finishedBy: creatures, then objects)
local function peoplePoints(id, field)
	local key = "p:" .. field .. ":" .. tostring(id)
	if pointCache[key] then return pointCache[key] end
	local by = QL.Q(id, field)
	local out = {}
	pointCache[key] = out
	if type(by) ~= "table" then return out end
	for _, npc in ipairs(QL.Ids(by[1])) do
		for _, p in ipairs(QL.SpawnPoints("npc", npc) or {}) do if not p.patrol then out[#out + 1] = p end end
	end
	for _, obj in ipairs(QL.Ids(by[2])) do
		for _, p in ipairs(QL.SpawnPoints("object", obj) or {}) do out[#out + 1] = p end
	end
	out = sample(out, PER_PERSON)
	pointCache[key] = out
	return out
end

-- an exploration objective's spots (triggerEnd: {text, {[area] = {{x, y}, ...}}})
local function explorePoints(id)
	local out = {}
	local trigger = QL.Q(id, "triggerEnd")
	if type(trigger) == "table" and type(trigger[2]) == "table" then
		for area, list in pairs(trigger[2]) do
			local map = QL.AreaUiMap(area)
			if map and type(list) == "table" then
				for _, p in ipairs(list) do
					if type(p) == "table" and type(p[1]) == "number" and p[1] >= 0 then
						out[#out + 1] = { map = map, x = p[1] / 100, y = p[2] / 100 }
					end
				end
			end
		end
	end
	return out, type(trigger) == "table" and type(trigger[1]) == "string" and trigger[1] or nil
end

-- the "!" / "?" of a quest: its colour (yellow; blue when repeatable; grey when too high) and, for a
-- dungeon quest, the gateway with the glyph in its corner
local function markLook(id, glyph, status)
	local rep = QL.QuestRepeatable and QL.QuestRepeatable(id) or false
	local c = status == "toolow" and GREY or (rep and BLUE or YELLOW)
	local dungeon = QL.QuestDungeon and QL.QuestDungeon(id)
	if dungeon then return "dungeon", c, glyph, rep end
	return glyph, c, nil, rep
end

-- The icons of everything, on their own maps (built once per context and settings change).
local raw = { ctx = nil, stamp = nil, list = {} }
local function settingsStamp()
	local db = QL.DB()
	local hidden = QL.ZoneMapHidden and QL.ZoneMapHidden() or {}
	return tostring(db.mapObjectiveSpawns ~= false) .. (hidden.toolow and "h" or "s")
end

local function loggedIcons(ctx)
	local out = {}
	local spawns = QL.DB().mapObjectiveSpawns ~= false
	for id in pairs(ctx.log or {}) do
		-- a failed (timed out) quest has nothing to do or to hand in: no icon until it is taken again
		if not (ctx.failed and ctx.failed[id]) and (not QL.QuestExists or QL.QuestExists(id)) then
			local ready = ctx.complete and ctx.complete[id]
			local rows = (not ready) and QL.ObjectiveRows(id, ctx) or {}
			local placed = false
			if not ready and spawns then
				for _, row in ipairs(rows) do
					if not row.done and row.task then
						local kind = QL.ObjectiveKind(row.task, row.text, row.need) or "use"
						local count = (row.need and row.need > 0) and ("%d/%d"):format(math.min(row.have or 0, row.need), row.need) or nil
						for _, p in ipairs(taskPoints(row.task)) do
							out[#out + 1] = { map = p.map, x = p.x, y = p.y, kind = kind, status = "active", id = id,
								label = row.task.name or row.text, count = count }
							placed = true
						end
					end
				end
				if #rows == 0 then
					local pts, label = explorePoints(id)
					for _, p in ipairs(pts) do
						out[#out + 1] = { map = p.map, x = p.x, y = p.y, kind = "use", status = "active", id = id, label = label }
						placed = true
					end
				end
			end
			if ready then
				-- the "?": it can be handed in
				for _, p in ipairs(peoplePoints(id, "finishedBy")) do
					local kind, c, corner, rep = markLook(id, "query", "ready")
					out[#out + 1] = { map = p.map, x = p.x, y = p.y, kind = kind, status = "ready",
						id = id, color = c, corner = corner, repeatable = rep }
				end
			elseif #rows == 0 and not placed then
				-- nothing to count: someone to see. A speech bubble, never a "?" (that means "hand in")
				for _, p in ipairs(peoplePoints(id, "finishedBy")) do
					out[#out + 1] = { map = p.map, x = p.x, y = p.y, kind = "talk", status = "active", id = id,
						label = QL.QuestEnder and QL.QuestEnder(id) or nil }
				end
			end
		end
	end
	return out
end

local function allIcons(ctx)
	local st = settingsStamp()
	if raw.ctx == ctx and raw.stamp == st then return raw.list end
	raw.ctx, raw.stamp, raw.list = ctx, st, loggedIcons(ctx)
	return raw.list
end

-- the zones whose quests to take go on a map: its own zone; on a continent, every zone of it
local function zonesOf(mapID, ctx)
	local own = QL.WorldMapArea and QL.WorldMapArea(mapID)
	if own then return { own } end
	local info = C_Map and C_Map.GetMapInfo and select(2, pcall(C_Map.GetMapInfo, mapID))
	if type(info) ~= "table" or tonumber(info.mapType) ~= 2 or not QL.ZoneOverview then return {} end
	local out = {}
	for _, z in ipairs(QL.ZoneOverview(ctx)) do
		if z.continent == info.name and (z.available or 0) > 0 then out[#out + 1] = z.area end
	end
	return out
end

local giverCache = {}
local function logStamp(ctx)
	local ids = {}
	for id in pairs(ctx.log or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	local done = 0
	for _, id in ipairs(ids) do if ctx.complete and ctx.complete[id] then done = done + id end end
	return tostring(ctx.level) .. "|" .. table.concat(ids, ",") .. "|" .. done
end

local function giverIcons(mapID, ctx)
	local out = {}
	if QL.DB().mapQuestGivers == false then return out end
	local hidden0 = QL.ZoneMapHidden and QL.ZoneMapHidden() or {}
	local stamp = logStamp(ctx) .. (hidden0.toolow and "h" or "s")
	local hit = giverCache[mapID]
	if hit and hit.stamp == stamp then return hit.list end
	giverCache[mapID] = { stamp = stamp, list = out }
	local hidden = QL.ZoneMapHidden and QL.ZoneMapHidden() or {}
	for _, area in ipairs(zonesOf(mapID, ctx)) do
		for _, row in ipairs(QL.ZoneQuestRows(area, ctx)) do
			if row.status == "available" or (row.status == "toolow" and not hidden.toolow) then
				for _, p in ipairs(peoplePoints(row.id, "startedBy")) do
					local kind, c, corner, rep = markLook(row.id, "excl", row.status)
					out[#out + 1] = { map = p.map, x = p.x, y = p.y, kind = kind, status = row.status, id = row.id,
						color = c, corner = corner, repeatable = rep }
				end
			end
		end
	end
	return out
end

-- Everything on one map, in its 0-1 coordinates; spawns of one quest and kind this close count once.
local onMap = {}
local UNDERCITY = 1458
function QL.QuestMapIcons(mapID, ctx)
	ctx = ctx or QL.Context()
	if type(mapID) ~= "number" then return {} end
	local st = settingsStamp() .. tostring(QL.DB().mapQuestGivers ~= false)
	local hit = onMap[mapID]
	if hit and hit.ctx == ctx and hit.stamp == st then return hit.list end
	local out, seen = {}, {}
	local function add(e)
		local x, y = e.x, e.y
		if e.map ~= mapID then
			-- Undercity lies under Tirisfal on the same world coordinates: a spot on one is never
			-- on the other (a surface NPC's "?" landed on the player's spot below it)
			if e.map == UNDERCITY or mapID == UNDERCITY then return end
			x, y = QL.ProjectToMap(e.map, e.x, e.y, mapID)
		end
		if not x or x < 0 or x > 1 or y < 0 or y > 1 then return end
		local key = e.id .. ":" .. e.kind .. ":" .. math.floor(x / CELL) .. ":" .. math.floor(y / CELL)
		if seen[key] then return end
		seen[key] = true
		out[#out + 1] = { x = x, y = y, kind = e.kind, status = e.status, id = e.id, label = e.label, count = e.count,
			color = e.color, corner = e.corner, repeatable = e.repeatable }
	end
	for _, e in ipairs(allIcons(ctx)) do add(e) end
	for _, e in ipairs(giverIcons(mapID, ctx)) do add(e) end
	onMap[mapID] = { ctx = ctx, stamp = st, list = out }
	return out
end
QL.ClearQuestIcons = function() onMap = {}; giverCache = {}; pointCache = {}; raw = { ctx = nil, stamp = nil, list = {} } end

-- The look -----------------------------------------------------------------------------------------------

local MARKS = { excl = true, query = true, dungeon = true }
local function isMark(e) return MARKS[e.kind] == true end

-- Which kinds each map shows (Maps page, "World map icons" / "Minimap icons"): settings
-- wIcon_<group> and mIcon_<group>, on unless turned off. Groups: slay, loot, use, talk (objectives),
-- give (!), hand (?), dungeon (a dungeon quest's gateway).
QL.QUEST_ICON_GROUPS = { "slay", "loot", "use", "talk", "give", "hand", "dungeon" }
local function iconGroup(e)
	if e.kind == "excl" then return "give" end
	if e.kind == "query" then return "hand" end
	return e.kind
end
local function wanted(e, where)
	return QL.DB()[where .. "Icon_" .. iconGroup(e)] ~= false
end

-- texture, outline texture, colour, outline grows (pictures: a dark copy a little larger)
local function lookOf(e)
	if e.kind == "dungeon" then
		return MEDIA .. "nav_dungeons", MEDIA .. "nav_dungeons", e.color or YELLOW, true
	elseif e.kind == "excl" or e.kind == "query" then
		return MEDIA .. "mark_" .. e.kind, MEDIA .. "mark_" .. e.kind .. "_edge", e.color or YELLOW, false
	end
	return MEDIA .. "obj_" .. e.kind, MEDIA .. "obj_" .. e.kind, KIND_COLOR[e.kind] or KIND_COLOR.use, true
end

local function sizeOf(e)
	if e.status == "toolow" then return 14 end
	return isMark(e) and 18 or 14
end

local function newIcon(parent)
	local b = CreateFrame("Button", nil, parent)
	b.halo = b:CreateTexture(nil, "BACKGROUND")
	b.halo:SetTexture(MEDIA .. "disc")
	b.halo:SetPoint("CENTER")
	b.halo:Hide()
	b.edge = b:CreateTexture(nil, "BORDER")
	b.edge:SetPoint("CENTER")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("CENTER")
	b.corner = b:CreateTexture(nil, "OVERLAY", nil, 2)
	b.corner:SetSize(10, 10)
	b.corner:SetPoint("CENTER", b, "CENTER", 7, -6)
	b.cornerEdge = b:CreateTexture(nil, "OVERLAY", nil, 1)
	b.cornerEdge:SetSize(10, 10)
	b.cornerEdge:SetPoint("CENTER", b.corner, "CENTER")
	b.cornerEdge:SetVertexColor(0, 0, 0, 0.95)
	return b
end

local function paintIcon(b, e, hover)
	local tex, edge, c, grow = lookOf(e)
	local size = sizeOf(e) * (hover and 1.25 or 1)
	b:SetSize(size + 4, size + 4)
	b.icon:SetTexture(tex)
	b.icon:SetSize(size, size)
	b.icon:SetVertexColor(c[1], c[2], c[3], 1)
	b.edge:SetTexture(edge)
	b.edge:SetSize(size + (grow and 3 or 0), size + (grow and 3 or 0))
	b.edge:SetVertexColor(0, 0, 0, 0.9)
	b.halo:SetSize(size + 14, size + 14)
	b.halo:SetVertexColor(c[1], c[2], c[3], 0.3)
	b.halo:SetShown(hover and true or false)
	if e.corner then
		b.corner:SetTexture(MEDIA .. "mark_" .. e.corner)
		b.cornerEdge:SetTexture(MEDIA .. "mark_" .. e.corner .. "_edge")
		b.corner:SetVertexColor(c[1], c[2], c[3], 1)
	end
	b.corner:SetShown(e.corner ~= nil)
	b.cornerEdge:SetShown(e.corner ~= nil)
end

-- what an icon stands for: one line per quest (title in its difficulty colour, then what is asked)
local function showTip(b)
	local list = b.entries
	if not list or #list == 0 then return end
	local tip = QL.Tip()
	tip:SetOwner(b, "ANCHOR_RIGHT")
	local ctx = QL.Context()
	local seen, n = {}, 0
	for _, e in ipairs(list) do
		local key = e.id .. ":" .. tostring(e.label)
		if not seen[key] and n < 8 then
			seen[key] = true
			n = n + 1
			local tc = QL.TitleColor and QL.TitleColor(e.id, ctx) or { 1, 1, 1 }
			if n == 1 or not seen[e.id] then tip:AddLine(QL.QuestTitle(e.id), tc[1], tc[2], tc[3]) end
			seen[e.id] = true
			local what
			if e.kind == "excl" or (e.kind == "dungeon" and e.corner == "excl") then
				what = e.status == "toolow" and L("Not yet: your level is too low") or (e.repeatable and L("A repeatable quest to take") or L("A quest to take"))
			elseif e.kind == "query" or (e.kind == "dungeon" and e.corner == "query") then
				what = e.status == "ready" and L("Ready to hand in") or L("Talk to them")
			else
				what = (e.label or "") .. (e.count and ("  " .. e.count) or "")
			end
			tip:AddLine("  " .. what, 0.82, 0.82, 0.82)
		end
	end
	if #list > n then tip:AddLine(L("%d more here"):format(#list - n), 0.6, 0.6, 0.6) end
	tip:AddLine(L("Click: quest information · Shift-click: point the arrow"), 0.24, 0.84, 0.78)
	tip:Show()
end

-- a click opens the quest information window (all the quests under the icon, the lead one picked);
-- Shift-click points the arrow at the lead quest
local function clickIcon(b)
	local e = b.entries and b.entries[1]
	if not e then return end
	if IsShiftKeyDown and IsShiftKeyDown() then
		if e.status ~= "toolow" and QL.SetArrowTarget then pcall(QL.SetArrowTarget, e.id) end
		return
	end
	local ids, seen = {}, {}
	for _, x in ipairs(b.entries) do
		if type(x.id) == "number" and not seen[x.id] then seen[x.id] = true; ids[#ids + 1] = x.id end
	end
	if #ids > 0 and QL.ShowQuestPreview then pcall(QL.ShowQuestPreview, ids, e.id) end
end

-- The world map ------------------------------------------------------------------------------------------

local world = { pins = {}, shown = 0 }
QL.questIconsWorld = world

local function canvasScale()
	if WorldMapFrame and WorldMapFrame.GetCanvasScale then
		local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
		if ok and type(s) == "number" and s > 0 then return s end
	end
	return 1
end

local function worldIcon(i)
	local b = world.pins[i]
	if b then return b end
	b = newIcon(world.overlay)
	b:SetScript("OnEnter", function(self) self.hover = true; paintIcon(self, self.entries[1], true); showTip(self) end)
	b:SetScript("OnLeave", function(self) self.hover = false; paintIcon(self, self.entries[1], false); QL.Tip():Hide() end)
	b:SetScript("OnClick", clickIcon)
	world.pins[i] = b
	return b
end

local function hideWorld(from)
	for i = from or 1, #world.pins do world.pins[i]:Hide() end
	world.shown = (from or 1) - 1
	QL.questIconsShown = world.shown
	-- the key's tab goes with the last icon
	if world.shown == 0 and QL.RefreshWorldMapLegend then pcall(QL.RefreshWorldMapLegend) end
end

-- Grouping (shared by both maps): what falls in one screen cell shares one icon at the middle of its
-- points. Objectives of any kind share a 24-pixel cell (the kind most of them ask leads; the tooltip
-- lists them all), marks a 14-pixel one (a "?" before a "!"). Zooming in makes the cells smaller on
-- the map, so the icons come apart by themselves.
-- items = { {e, px, py} } in pixels -> groups { {px, py, entries, mark} }
local RANK = { ready = 1, active = 2, available = 3, toolow = 4 }
local function group(items)
	local cells, groups = {}, {}
	for _, it in ipairs(items) do
		local mark = isMark(it.e)
		local size = mark and MARK_CELL or OBJ_CELL
		local key = (mark and "m" or "o") .. ":" .. math.floor(it.px / size) .. ":" .. math.floor(it.py / size)
		local g = cells[key]
		if not g then
			g = { sx = 0, sy = 0, entries = {}, mark = mark, kinds = {} }
			cells[key] = g
			groups[#groups + 1] = g
		end
		g.sx, g.sy = g.sx + it.px, g.sy + it.py
		g.entries[#g.entries + 1] = it.e
		g.kinds[it.e.kind] = (g.kinds[it.e.kind] or 0) + 1
	end
	for _, g in ipairs(groups) do
		g.px, g.py = g.sx / #g.entries, g.sy / #g.entries
		local lead, most = nil, -1
		for k, c in pairs(g.kinds) do if c > most or (c == most and tostring(k) < tostring(lead)) then lead, most = k, c end end
		table.sort(g.entries, function(a, b)
			if not g.mark then
				local la, lb = a.kind == lead and 0 or 1, b.kind == lead and 0 or 1
				if la ~= lb then return la < lb end
			end
			return (RANK[a.status] or 9) < (RANK[b.status] or 9)
		end)
	end
	return groups
end

local function placeWorld()
	local o = world.overlay
	local icons = world.icons or {}
	local w, h = o:GetWidth() or 0, o:GetHeight() or 0
	if w <= 0 or h <= 0 or #icons == 0 then hideWorld(1); return end
	local s = canvasScale()
	world.scale = s
	-- in screen pixels (canvas units x zoom), so a cell keeps its size on screen
	local items = {}
	for _, e in ipairs(icons) do
		if wanted(e, "w") then items[#items + 1] = { e = e, px = e.x * w * s, py = e.y * h * s } end
	end
	local groups = group(items)
	-- marks over objectives
	table.sort(groups, function(a, b) return (a.mark and 1 or 0) < (b.mark and 1 or 0) end)
	local n = 0
	for _, g in ipairs(groups) do
		if n >= WORLD_MAX then break end
		n = n + 1
		local b = worldIcon(n)
		b.entries = g.entries
		paintIcon(b, g.entries[1], false)
		b:SetScale(1 / s)
		b:ClearAllPoints()
		b:SetPoint("CENTER", o, "TOPLEFT", g.px, -g.py)
		b:SetFrameLevel(o:GetFrameLevel() + (g.mark and 6 or 1))
		b:Show()
	end
	hideWorld(n + 1)
	world.shown = n
	QL.questIconsShown = n
	-- the key (ZoneMap.lua) counts from these
	world.counts = nil
	if QL.RefreshWorldMapLegend then pcall(QL.RefreshWorldMapLegend) end
end

function QL.RefreshQuestIcons()
	local o = world.overlay
	if not o then return end
	local mapID = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local shown = WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()
	if not shown or type(mapID) ~= "number" or QL.DB().mapQuestIcons == false or QL.LeaveMapsToQuestie() or not (QL.IndexReady and QL.IndexReady()) then
		world.icons = nil
		hideWorld(1)
		return
	end
	world.icons = QL.QuestMapIcons(mapID)
	placeWorld()
end

-- what the world map shows, for the key: quests per kind (a quest counts once per kind)
function QL.QuestIconCounts()
	if world.counts then return world.counts end
	local n = { available = 0, repeatable = 0, ready = 0, active = 0, dungeon = 0, toolow = 0 }
	local seen = {}
	for _, e in ipairs(world.icons or {}) do
		local k
		if e.kind == "dungeon" then k = "dungeon"
		elseif e.status == "toolow" then k = "toolow"
		elseif e.kind == "excl" then k = e.repeatable and "repeatable" or "available"
		elseif e.kind == "query" then k = e.status == "ready" and "ready" or "active"
		else k = "active" end
		local key = k .. ":" .. e.id
		if not seen[key] then seen[key] = true; n[k] = n[k] + 1 end
	end
	world.counts = n
	return n
end

local function ensureWorld()
	if world.overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local o = CreateFrame("Frame", nil, canvas)
	o:SetAllPoints(canvas)
	local manager = WorldMapFrame.pinFrameLevelsManager
	local defs = manager and manager.definitions
	local level = defs and defs.PIN_FRAME_LEVEL_DIG_SITE
	if level and level.overrideType then level = defs[level.overrideType] end
	-- at the route's level (the explored-area art would cover anything lower)
	o:SetFrameLevel((level and level.startLevel) or ((canvas:GetFrameLevel() or 1) + 2100))
	world.overlay = o
	local since = 0
	o:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 0.15 then return end
		since = 0
		if world.icons and #world.icons > 0 and canvasScale() ~= world.scale then pcall(placeWorld) end
	end)
	o:SetScript("OnSizeChanged", function() pcall(placeWorld) end)
	if hooksecurefunc and WorldMapFrame.SetMapID then
		hooksecurefunc(WorldMapFrame, "SetMapID", function() pcall(QL.RefreshQuestIcons) end)
	end
end

local function hookWorld()
	if not WorldMapFrame or world.hooked then return end
	world.hooked = true
	WorldMapFrame:HookScript("OnShow", function()
		pcall(ensureWorld)
		pcall(QL.RefreshQuestIcons)
	end)
	WorldMapFrame:HookScript("OnHide", function() hideWorld(1) end)
	if WorldMapFrame:IsShown() then pcall(ensureWorld); pcall(QL.RefreshQuestIcons) end
end

-- The minimap ---------------------------------------------------------------------------------------------

local mm = { icons = {}, shown = 0 }
local MM_FRAME

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

local function mmIcon(i)
	local b = mm.icons[i]
	if b then return b end
	b = newIcon(MM_FRAME)
	b:SetScript("OnEnter", function(self) showTip(self) end)
	b:SetScript("OnLeave", function() QL.Tip():Hide() end)
	b:SetScript("OnClick", clickIcon)
	mm.icons[i] = b
	return b
end

local function hideMinimap(from)
	for i = from or 1, #mm.icons do mm.icons[i]:Hide() end
	mm.shown = (from or 1) - 1
	QL.questIconsOnMinimap = mm.shown
end

local mmLast = {}
function QL.DrawMinimapQuestIcons(force)
	if not MM_FRAME then return end
	local db = QL.DB()
	if db.mapQuestIcons == false or db.minimapQuestIcons == false or QL.LeaveMapsToQuestie() or not (QL.IndexReady and QL.IndexReady()) then
		if mm.shown > 0 then hideMinimap(1) end
		mmLast = {}
		return
	end
	local map, px, py = QL.PlayerPosition()
	local w, h
	if map then w, h = mapSize(map) end
	if not (map and px and w) or not (Minimap and Minimap:IsVisible()) then
		if mm.shown > 0 then hideMinimap(1) end
		mmLast = {}
		return
	end
	local icons = QL.QuestMapIcons(map)
	local radius = QL.MinimapYards and QL.MinimapYards() or 150
	local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
	local facing = GetPlayerFacing and GetPlayerFacing()
	if facing ~= nil and issecretvalue and issecretvalue(facing) then facing = nil end
	local half = (Minimap:GetWidth() or 140) / 2
	local L0 = mmLast
	if not force and L0.icons == icons and L0.map == map and L0.px == px and L0.py == py and L0.facing == facing
		and L0.radius == radius and L0.rotate == rotate and L0.half == half then
		return
	end
	mmLast = { icons = icons, map = map, px = px, py = py, facing = facing, radius = radius, rotate = rotate, half = half }
	-- the nearest within the rim (0.9 of it), marks first when as near
	local near = {}
	local r2 = (radius * 0.9) ^ 2
	for _, e in ipairs(icons) do
		local dx, dy = (e.x - px) * w, (e.y - py) * h
		local d2 = dx * dx + dy * dy
		if d2 <= r2 then near[#near + 1] = { e = e, d2 = d2, dx = dx, dy = dy } end
	end
	table.sort(near, function(a, b) return a.d2 < b.d2 end)
	-- the same cells as the world map, in minimap pixels (y down for the grid), nearest first
	local items = {}
	for _, it in ipairs(near) do
		if wanted(it.e, "m") then
		local nx, ny = QL.MinimapOffset(it.dx, it.dy, facing, rotate, radius)
		items[#items + 1] = { e = it.e, px = nx * half, py = -ny * half }
		end
	end
	local n = 0
	for _, g in ipairs(group(items)) do
		if n >= MM_MAX then break end
		n = n + 1
		local b = mmIcon(n)
		b.entries = g.entries
		paintIcon(b, g.entries[1], false)
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", g.px, -g.py)
		b:SetFrameLevel(MM_FRAME:GetFrameLevel() + (g.mark and 3 or 1))
		b:Show()
	end
	hideMinimap(n + 1)
	mm.shown = n
	QL.questIconsOnMinimap = n
end

local function buildMinimap()
	if MM_FRAME or not Minimap then return end
	MM_FRAME = CreateFrame("Frame", "QuestLineageMinimapQuestIcons", Minimap)
	MM_FRAME:SetAllPoints()
	MM_FRAME:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 4)
	local since = 0
	MM_FRAME:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 0.1 then return end
		since = 0
		pcall(QL.DrawMinimapQuestIcons)
	end)
end

-- Events ---------------------------------------------------------------------------------------------------

QL.Event("PLAYER_LOGIN", function() pcall(hookWorld); pcall(buildMinimap) end)
QL.Event("ADDON_LOADED", function(_, name) if name == "Blizzard_WorldMap" then pcall(hookWorld) end end)
for _, m in ipairs({ "STATE_CHANGED", "INDEX_READY" }) do
	QL.On(m, function()
		onMap = {}
		if world.overlay then pcall(QL.RefreshQuestIcons) end
		pcall(QL.DrawMinimapQuestIcons, true)
	end)
end
QL.On("SETTING_CHANGED", function()
	onMap = {}
	if world.overlay then pcall(QL.RefreshQuestIcons) end
	pcall(QL.DrawMinimapQuestIcons, true)
end)
QL.QuestIconsHook = function() pcall(hookWorld); pcall(buildMinimap) end
