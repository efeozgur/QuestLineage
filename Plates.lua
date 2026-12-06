-- Nameplates: a quest badge on the nameplate of every creature an unfinished objective of a quest in
-- your log needs (to slay, or that drops an item you still collect): a dark rounded capsule above the
-- name with the objective's picture, the counter ("3/8") and "+n" when more quests count it, and the
-- objective's progress as a thin bar under the health bar. Settings: nameplates (on/off), plateSide
-- (top (default) | left | right), plateColorMode (status | accent | difficulty | custom) with plateColor,
-- plateScale, plateOffsetX, plateCount (the counter), plateBar (the progress bar), plateDroppers (item
-- droppers too), plateIcon (item (default) | kind | mark: the badge's picture, QL.PlateIcon).
--
-- Index (rebuilt when the quest log changes): npc id -> the objective rows it counts for
-- (QL.ObjectiveRows; an item objective's droppers from the item's npcDrops). Badges are our own
-- frames on the nameplate, never on a forbidden one, and hidden again when the plate goes.
--
--   QL.PlateIndex() -> { [npcId] = { {questId, row}, ... } }
--   QL.PlateText(npcId) -> "3/8" | "" | nil (nil: no badge)

local _, QL = ...
local L = QL.L

local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"
local MAX_DROPPERS = 40 -- per item (the database lists them in no particular order, so not too few)

local index
local badges = setmetatable({}, { __mode = "k" }) -- plate -> badge

-- An item's droppers: the database's npcDrops (up to MAX_DROPPERS) and the creatures you looted
-- it from yourself (QuestLineageDB.learnedDrops[item][npc], filled on LOOT_OPENED), which covers
-- creatures the database does not list.
function QL.ItemDroppers(itemId)
	local out, seen = {}, {}
	for n, npc in ipairs(QL.Ids(QL.I(itemId, "npcDrops"))) do
		if n > MAX_DROPPERS then break end
		if not seen[npc] then seen[npc] = true; out[#out + 1] = npc end
	end
	local learned = type(QuestLineageDB) == "table" and type(QuestLineageDB.learnedDrops) == "table" and QuestLineageDB.learnedDrops[itemId]
	if type(learned) == "table" then
		for npc in pairs(learned) do
			if type(npc) == "number" and not seen[npc] then seen[npc] = true; out[#out + 1] = npc end
		end
	end
	return out
end

local function rebuild()
	index = {}
	local ctx = QL.Context()
	for id in pairs(ctx.log) do
		if not (ctx.complete and ctx.complete[id]) then
			for _, row in ipairs(QL.ObjectiveRows(id, ctx)) do
				if not row.done and row.task then
					local npcs = {}
					if row.task.kind == "npc" then
						npcs[1] = row.task.id
					elseif row.task.kind == "item" and QL.DB().plateDroppers ~= false then
						for _, npc in ipairs(QL.ItemDroppers(row.task.id)) do npcs[#npcs + 1] = npc end
					end
					for _, npc in ipairs(npcs) do
						local list = index[npc]
						if not list then list = {}; index[npc] = list end
						list[#list + 1] = { id, row }
					end
				end
			end
		end
	end
	return index
end

function QL.PlateIndex()
	return index or rebuild()
end

function QL.PlateText(npcId)
	local list = QL.PlateIndex()[npcId]
	if not list then return nil end
	local row = list[1][2]
	if QL.DB().plateCount == false then return "" end
	if row.need and row.need > 0 then return ("%d/%d"):format(row.have or 0, row.need) end
	return ""
end

-- The badge's picture (setting plateIcon): "kind" = what the objective asks (swords to slay, a bag
-- for a creature that drops what you collect, a bubble to talk), "item" = for a dropper the item's
-- own picture (in its own colours), else as "kind"; "mark" = the old quest mark.
-- -> texture, tinted (false: the item's picture, never tinted)
function QL.PlateIcon(npcId)
	local mode = QL.DB().plateIcon or "item"
	local list = QL.PlateIndex()[npcId]
	local row = list and list[1] and list[1][2]
	if mode == "mark" or not row then return MEDIA .. "quest_mark", true end
	local task = row.task
	if mode == "item" and task and task.kind == "item" then
		local icon = QL.ItemIcon and QL.ItemIcon(task.id)
		if icon then return icon, false end
	end
	local kind = QL.ObjectiveKind and QL.ObjectiveKind(task, row.text, row.need) or "slay"
	return MEDIA .. "obj_" .. (kind or "slay"), true
end

-- Does the creature count for the current quest? nil when there is no current quest.
local function forCurrent(npcId)
	local list = QL.PlateIndex()[npcId]
	if not list or not QL.CurrentQuest then return nil end
	local ok, current = pcall(QL.CurrentQuest)
	if not ok or not current then return nil end
	for _, entry in ipairs(list) do
		if entry[1] == current then return true end
	end
	return false
end

-- "status" mode: light green for the current quest's creatures, amber for other logged quests'.
QL.PLATE_CURRENT = { 0.42, 0.95, 0.52 }
QL.PLATE_OTHER = { 1.00, 0.74, 0.26 }

-- The badge's colour for an npc: by status (current quest or another; the default), the theme's
-- accent, the difficulty of the quest it counts for, or the player's own.
function QL.PlateColor(npcId)
	local db, C = QL.DB(), QL.Theme.HUD
	if (db.plateColorMode or "status") == "status" then
		local c = forCurrent(npcId) == false and QL.PLATE_OTHER or QL.PLATE_CURRENT
		return c[1], c[2], c[3]
	end
	if db.plateColorMode == "custom" and type(db.plateColor) == "table" then
		return db.plateColor[1] or 1, db.plateColor[2] or 1, db.plateColor[3] or 1
	end
	if db.plateColorMode == "difficulty" then
		local list = QL.PlateIndex()[npcId]
		local c
		if list then
			local _, dc = QL.QuestDifficulty(QL.QuestLevel(list[1][1]), QL.Context().level)
			c = dc
		end
		if c then return c[1], c[2], c[3] end
	end
	return C.accent[1], C.accent[2], C.accent[3]
end

-- Full strength when the creature counts for the current quest; when only another logged quest
-- needs it, faded in the single-colour modes, while "status" mode tells them apart by colour.
local FADED = 0.4
function QL.PlateAlpha(npcId)
	if (QL.DB().plateColorMode or "status") == "status" then return 1 end
	return forCurrent(npcId) == false and FADED or 1
end

local function npcIdOf(unit)
	if not UnitGUID then return nil end
	local ok, guid = pcall(UnitGUID, unit)
	if not ok or type(guid) ~= "string" then return nil end
	if issecretvalue and issecretvalue(guid) then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
	return tonumber(id)
end

QL.NpcIdOf = npcIdOf

local function plateFor(unit)
	if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if not ok or not plate then return nil end
	if plate.IsForbidden and plate:IsForbidden() then return nil end
	return plate
end

-- The badge (the new look): a dark rounded capsule with the objective's picture, the counter and "+n"
-- when more quests count the creature; its edge in the badge's colour. Shared with the settings page's
-- sample: QL.NewPlateBadge(parent) -> badge, QL.FillPlateBadge(b, tex, tinted, r, g, b, text, more).
local NAVY = { 0.059, 0.078, 0.149, 0.97 }
local ICON = 18 -- the badge picture's side in pixels

-- a colour mixed toward the badge's dark face by (1 - keep): a "faded" badge keeps its picture and
-- counter at full strength and only its edge and bar lose colour (keep 1 = unchanged)
function QL.FadeToward(r, g, b, keep)
	keep = math.max(0, math.min(1, tonumber(keep) or 1))
	return r * keep + NAVY[1] * (1 - keep), g * keep + NAVY[2] * (1 - keep), b * keep + NAVY[3] * (1 - keep)
end

function QL.NewPlateBadge(parent)
	local T = QL.Theme
	local b = CreateFrame("Frame", nil, parent)
	T.NoScale(b) -- a badge in the world: its size is the nameplate setting, not the window text size
	b:SetSize(56, 26)
	-- a plate the game fades (not your target) fades its children too: the badge keeps its own light so
	-- the picture stays readable (placeBadge hides it again when the plate itself is gone)
	if b.SetIgnoreParentAlpha then pcall(b.SetIgnoreParentAlpha, b, true) end
	b.face = T.RoundCard(b, NAVY, { 1, 1, 1, 1 }, 13)
	-- the picture sits on a solid dark tile, so a bright or pale item picture is never lost on the world
	b.iconBack = b:CreateTexture(nil, "ARTWORK")
	b.iconBack:SetTexture(T.WHITE)
	b.iconBack:SetVertexColor(0.02, 0.03, 0.06, 1)
	b.iconBack:SetSize(ICON + 4, ICON + 4)
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetSize(ICON, ICON)
	b.icon:SetPoint("LEFT", 5, 0) -- the height is the player's setting plateIconY (set in FillPlateBadge)
	b.iconBack:SetPoint("CENTER", b.icon, "CENTER", 0, 0)
	b.text = b:CreateFontString(nil, "OVERLAY")
	T.SetFont(b.text, 12, true, "OUTLINE")
	b.text:SetTextColor(1, 1, 1, 1)
	b.text:SetPoint("LEFT", b, "LEFT", 5 + ICON + 6, 0) -- on the badge, not the icon, so the icon's nudge does not move it
	b.more = b:CreateFontString(nil, "OVERLAY")
	T.SetFont(b.more, 9, true)
	b.more:SetTextColor(0.75, 0.79, 0.9, 1)
	b.more:SetPoint("LEFT", b.text, "RIGHT", 4, 0)
	return b
end

function QL.FillPlateBadge(b, tex, tinted, r, g, bl, text, more)
	b.icon:SetTexture(tex)
	-- the picture's height against the counter (setting plateIconY; the text sits on the badge, not on it)
	local iy = tonumber(QL.DB().plateIconY) or 0
	b.icon:ClearAllPoints()
	b.icon:SetPoint("LEFT", 5, math.max(-8, math.min(8, iy)))
	if tinted then
		b.icon:SetTexCoord(0, 1, 0, 1)
		b.icon:SetVertexColor(r, g, bl, 1)
	else
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.icon:SetVertexColor(1, 1, 1, 1)
	end
	b.face:SetLine({ r, g, bl, 1 })
	b.text:SetText(text or "")
	b.more:SetText(more or "")
	local function w(fs) local v = fs.GetStringWidth and fs:GetStringWidth(); return type(v) == "number" and v or 0 end
	local tw, mw = (text or "") ~= "" and w(b.text) or 0, (more or "") ~= "" and w(b.more) or 0
	b:SetWidth(math.floor(5 + ICON + (tw > 0 and (6 + tw) or 0) + (mw > 0 and (4 + mw) or 0) + 9 + 0.5))
end

local function badgeFor(plate)
	local b = badges[plate]
	if b then return b end
	b = QL.NewPlateBadge(plate)
	-- the objective's progress under the health bar
	local bar = CreateFrame("Frame", nil, plate)
	bar:SetHeight(4)
	bar.face = QL.Theme.RoundCard(bar, NAVY, NAVY, 2)
	bar.fill = bar:CreateTexture(nil, "OVERLAY")
	bar.fill:SetTexture(QL.Theme.WHITE)
	bar.fill:SetPoint("TOPLEFT"); bar.fill:SetPoint("BOTTOMLEFT")
	bar:Hide()
	b.bar = bar
	b.plate = plate
	badges[plate] = b
	return b
end

-- a part of the game's plate that is really on screen (shown, not faded out)
local function onScreen(r)
	if type(r) ~= "table" or not r.IsShown then return false end
	local ok, shown = pcall(r.IsShown, r)
	if not (ok and shown) then return false end
	if r.GetAlpha then
		local okA, a = pcall(r.GetAlpha, r)
		if okA and type(a) == "number" and a < 0.05 then return false end
	end
	return true
end

local function partsOf(plate)
	local uf = plate.UnitFrame
	if type(uf) ~= "table" then return nil, nil, nil end
	local bar = type(uf.healthBar) == "table" and uf.healthBar or nil
	local name = type(uf.name) == "table" and uf.name or nil
	return uf, bar, name
end

-- Where the badge sits (setting plateSide): "top" = above the name when it shows, else above the
-- health bar, else a little above the plate's middle (never against the whole plate, which is the
-- large click area); "left"/"right" = beside the health bar (above the name while there is none).
-- Always over the game's plate (its frame level), scaled by plateScale. b.anchorKind says what it
-- went to (name | bar | plate | left | right), for /ql plate and the tests.
local function placeBadge(b)
	local plate = b.plate
	local uf, bar, name = partsOf(plate)
	local db = QL.DB()
	local side = db.plateSide or "top"
	local dx = tonumber(db.plateOffsetX) or 0 -- the player's own nudge, left (-) or right (+)
	local dy = math.max(-30, math.min(30, tonumber(db.plateOffsetY) or 0)) -- and up (+) or down (-), the whole badge
	local level = ((uf and uf.GetFrameLevel and uf:GetFrameLevel()) or (plate.GetFrameLevel and plate:GetFrameLevel()) or 1) + 15
	b:SetFrameLevel(level)
	b.bar:SetFrameLevel(level)
	b:ClearAllPoints()
	local kind
	if (side == "left" or side == "right") and onScreen(bar) then
		if side == "right" then b:SetPoint("LEFT", bar, "RIGHT", 4 + dx, dy) else b:SetPoint("RIGHT", bar, "LEFT", -4 + dx, dy) end
		kind = side
	elseif onScreen(name) and (name.GetText and (name:GetText() or "") ~= "") then
		b:SetPoint("BOTTOM", name, "TOP", dx, 3 + dy)
		kind = "name"
	elseif onScreen(bar) then
		b:SetPoint("BOTTOM", bar, "TOP", dx, 4 + dy)
		kind = "bar"
	else
		b:SetPoint("BOTTOM", plate, "CENTER", dx, 14 + dy)
		kind = "plate"
	end
	b.side, b.dx, b.dy, b.anchorKind = side, dx, dy, kind
	-- the badge ignores its plate's fade (so it stays readable): when the game has faded the plate itself
	-- out, the badge goes with it
	local ufAlpha = uf and uf.GetAlpha and uf:GetAlpha()
	b.plateGone = type(ufAlpha) == "number" and ufAlpha < 0.05 or false
	b:SetAlpha(b.plateGone and 0 or (b.baseAlpha or 1))
	b:SetScale(tonumber(db.plateScale) or 1)
	return bar
end

-- The objective's progress under the health bar (setting plateBar): only for a counter above 1 and
-- while the bar shows; the fill in the badge's colour.
local function placeBar(b, bar, row, r, g, bl)
	local pb = b.bar
	local need = row and tonumber(row.need) or 0
	if QL.DB().plateBar == false or need <= 1 or not onScreen(bar) then pb:Hide(); return end
	pb:ClearAllPoints()
	pb:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2)
	pb:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -2)
	local share = math.max(0, math.min(1, (tonumber(row.have) or 0) / need))
	local w = bar.GetWidth and bar:GetWidth()
	if type(w) ~= "number" or w <= 0 then w = 100 end
	pb.share = share
	pb.fill:SetWidth(math.max(0.01, w * share))
	pb.fill:SetShown(share > 0)
	pb.fill:SetVertexColor(r, g, bl, 1)
	pb:Show()
end

-- the first objective row an npc counts for, and how many other quests also count it
local function rowOf(npcId)
	local list = QL.PlateIndex()[npcId]
	if not list then return nil, 0 end
	local quests, seen = 0, {}
	for _, e in ipairs(list) do if not seen[e[1]] then seen[e[1]] = true; quests = quests + 1 end end
	return list[1][2], quests - 1
end

local function hideBadge(b)
	if not b then return end
	b:Hide()
	b.bar:Hide()
end

function QL.UpdatePlate(unit)
	local plate = plateFor(unit)
	if not plate then return end
	local npc = npcIdOf(unit)
	local text = QL.DB().nameplates ~= false and npc and QL.PlateText(npc) or nil
	if not text then hideBadge(badges[plate]); return end
	local b = badgeFor(plate)
	b.unit = unit
	local bar = placeBadge(b)
	local tex, tinted = QL.PlateIcon(npc)
	local r, g, bl = QL.PlateColor(npc)
	local row, others = rowOf(npc)
	-- another quest's badge is "faded" (colour modes other than status): only its edge colour and bar go
	-- toward the badge's dark face; the picture and the counter stay fully readable
	local fade = QL.PlateAlpha(npc)
	local er, eg, eb = QL.FadeToward(r, g, bl, fade)
	QL.FillPlateBadge(b, tex, tinted, er, eg, eb, text, others > 0 and ("+" .. others) or nil)
	if tinted then b.icon:SetVertexColor(r, g, bl, 1) end
	b.baseAlpha = 1
	b:SetAlpha(b.plateGone and 0 or 1)
	b.bar:SetAlpha(1)
	placeBar(b, bar, row, er, eg, eb)
	b:Show()
	QL.WatchPlates()
end

-- The game's plate changes under the badge (the target grows, the name or the bar shows or goes):
-- the shown badges are placed again a few times a second, only while there is one.
local watcher
function QL.WatchPlates()
	if watcher or not CreateFrame then if watcher then watcher:Show() end; return end
	watcher = CreateFrame("Frame")
	watcher.t = 0
	watcher:SetScript("OnUpdate", function(self, elapsed)
		self.t = self.t + (elapsed or 0)
		if self.t < 0.3 then return end
		self.t = 0
		local any = false
		for _, b in pairs(badges) do
			if b:IsShown() then
				any = true
				local ok, bar = pcall(placeBadge, b)
				if ok and b.bar:IsShown() and b.unit then
					local npc = npcIdOf(b.unit)
					local row = npc and rowOf(npc)
					if row then pcall(placeBar, b, bar, row, QL.PlateColor(npc)) end
				end
			end
		end
		if not any then self:Hide() end
	end)
	QL.plateWatcher = watcher
end

function QL.RefreshPlates()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	local ok, plates = pcall(C_NamePlate.GetNamePlates)
	if not ok or type(plates) ~= "table" then return end
	for _, plate in ipairs(plates) do
		local uf = plate.UnitFrame
		local unit = plate.namePlateUnitToken or (type(uf) == "table" and uf.unit) or nil
		if unit then pcall(QL.UpdatePlate, unit) end
	end
end

QL.Event("NAME_PLATE_UNIT_ADDED", function(_, unit)
	local ok, err = pcall(QL.UpdatePlate, unit)
	if not ok then QL.Debug("plate: " .. tostring(err)) end
end)
QL.Event("NAME_PLATE_UNIT_REMOVED", function(_, unit)
	local plate = plateFor(unit)
	if plate then hideBadge(badges[plate]) end
end)
QL.On("STATE_CHANGED", function() index = nil; pcall(QL.RefreshPlates) end)

-- Learning droppers from loot: an item an unfinished objective of a logged quest asks for, looted
-- from a creature, makes that creature one of its droppers for good (and badges it at once).
function QL.LearnDrop(itemId, npcId)
	if type(itemId) ~= "number" or type(npcId) ~= "number" then return false end
	local ctx = QL.Context()
	local wanted = false
	for id in pairs(ctx.log or {}) do
		for _, row in ipairs(QL.ObjectiveRows(id, ctx)) do
			if row.task and row.task.kind == "item" and row.task.id == itemId then wanted = true end
		end
	end
	if not wanted then return false end
	local db = QL.DB()
	db.learnedDrops = type(db.learnedDrops) == "table" and db.learnedDrops or {}
	local list = db.learnedDrops[itemId]
	if type(list) ~= "table" then list = {}; db.learnedDrops[itemId] = list end
	if list[npcId] then return false end
	for _, npc in ipairs(QL.Ids(QL.I(itemId, "npcDrops"))) do
		if npc == npcId then return false end -- the database knows it already
	end
	list[npcId] = true
	index = nil
	pcall(QL.RefreshPlates)
	return true
end

local function itemIdOf(link)
	if type(link) ~= "string" then return nil end
	return tonumber(link:match("item:(%d+)"))
end

QL.Event("LOOT_OPENED", function()
	if not (GetNumLootItems and GetLootSlotLink and GetLootSourceInfo) then return end
	local ok, n = pcall(GetNumLootItems)
	if not ok or type(n) ~= "number" then return end
	for slot = 1, n do
		local okL, link = pcall(GetLootSlotLink, slot)
		local item = okL and itemIdOf(link)
		if item then
			local okS, guid = pcall(GetLootSourceInfo, slot)
			if okS and type(guid) == "string" and not (issecretvalue and issecretvalue(guid)) then
				local kind, _, _, _, _, npc = strsplit("-", guid)
				if kind == "Creature" then pcall(QL.LearnDrop, item, tonumber(npc)) end
			end
		end
	end
end)

-- The shown pictures under a plate (its frames and regions, a few levels deep, QuestLineage's own badge
-- left out), one chat line each: where it hangs, its file or atlas and size. Read only, all in pcall.
function QL.PlatePictures(plate)
	local seen, n = 0, 0
	local function name(o)
		local ok, nm = pcall(function() return o.GetName and o:GetName() end)
		if ok and nm then return nm end
		local ok2, pk = pcall(function() return o.GetParent and o:GetParent() end)
		if ok2 and type(pk) == "table" then
			for k, v in pairs(pk) do if v == o and type(k) == "string" then return "." .. k end end
		end
		return "?"
	end
	local function walk(f, path, depth)
		if seen > 200 or depth > 4 then return end
		seen = seen + 1
		local ok, regions = pcall(function() return { f:GetRegions() } end)
		for _, r in ipairs(ok and regions or {}) do
			local good, line = pcall(function()
				if not (r.GetObjectType and r:GetObjectType() == "Texture" and r:IsShown()) then return nil end
				local tex = r.GetTexture and r:GetTexture()
				local atlas = r.GetAtlas and r:GetAtlas()
				if tex == nil and atlas == nil then return nil end
				local w, h = r:GetSize()
				local p, rel, rp, x, y = r:GetPoint(1)
				return ("  picture %s/%s: %s  %dx%d  %s %s %s %+d %+d"):format(path, name(r), tostring(atlas or tex), w or 0, h or 0,
					tostring(p), (rel and rel.GetName and rel:GetName()) or "-", tostring(rp), x or 0, y or 0)
			end)
			if good and line then QL.Chat(line); n = n + 1 end
		end
		local ok2, kids = pcall(function() return { f:GetChildren() } end)
		for _, c in ipairs(ok2 and kids or {}) do
			if type(c) == "table" and c ~= badges[plate] then
				local fok, forbidden = pcall(function() return c.IsForbidden and c:IsForbidden() end)
				if fok and not forbidden then walk(c, path .. "/" .. name(c), depth + 1) end
			end
		end
	end
	QL.Chat("  pictures on the plate:")
	walk(plate, "plate", 0)
	if n == 0 then QL.Chat("  (none found)") end
end

-- /ql plate: why the target has (or has not) a badge: its npc id, what it counts for, and every
-- item objective of the log with whether the target drops it.
function QL.PlateDebug()
	local npc = npcIdOf("target")
	QL.Chat(L("Target npc id: ") .. tostring(npc))
	-- where the target's badge went (the name, the health bar, the plate's middle, beside the bar)
	local tp = plateFor("target")
	local tb = tp and badges[tp]
	if tb then
		local uf, bar, name = partsOf(tp)
		QL.Chat(("  badge: shown %s · placed on %s · side %s · name shown %s · bar shown %s · progress bar %s · scale %s"):format(
			tostring(tb:IsShown()), tostring(tb.anchorKind), tostring(tb.side), tostring(onScreen(name)), tostring(onScreen(bar)),
			tostring(tb.bar:IsShown()), tostring(tb:GetScale())))
	elseif tp then
		QL.Chat("  " .. L("No badge on the target's nameplate."))
	end
	-- every picture the game (or another addon) shows on the target's plate: who draws that stray bag
	if tp then QL.PlatePictures(tp) end
	local list = npc and QL.PlateIndex()[npc]
	if list then
		for _, e in ipairs(list) do QL.Chat("  + " .. QL.QuestTitle(e[1]) .. ": " .. tostring(e[2].text)) end
	else
		QL.Chat("  " .. L("No objective of your log counts this creature."))
	end
	local ctx = QL.Context()
	for id in pairs(ctx.log or {}) do
		for _, row in ipairs(QL.ObjectiveRows(id, ctx)) do
			local t = row.task
			local what = t and (t.kind .. " " .. tostring(t.id)) or L("no database task matched")
			local drops = ""
			if t and t.kind == "item" and npc then
				drops = "  ·  " .. L("target drops it: ")
				local yes = false
				for _, d in ipairs(QL.ItemDroppers(t.id)) do if d == npc then yes = true end end
				drops = drops .. (yes and L("yes") or L("no"))
			end
			QL.Chat(("  %s · %s%s · %s%s"):format(QL.QuestTitle(id), tostring(row.text), row.done and " (done)" or "", what, drops))
		end
	end
end
QL.On("INDEX_READY", function() index = nil; pcall(QL.RefreshPlates) end)
QL.On("ARROW_CHANGED", function() pcall(QL.RefreshPlates) end) -- the current quest may have changed
QL.On("SETTING_CHANGED", function(key)
	if key == "nameplates" or (type(key) == "string" and key:sub(1, 5) == "plate") then
		index = nil -- plateDroppers changes what is indexed
		pcall(QL.RefreshPlates)
	end
end)

-- "status" became the default colour mode; saves from before (where the old default "accent" was
-- written in) switch over once.
-- the new look sits above the name: saves still on the old defaults (left, nudged 5 px) move once
function QL.MigratePlateLayout(db)
	if db.plateLayoutV2 then return end
	db.plateLayoutV2 = true
	if db.plateSide == "left" then db.plateSide = "top" end
	if tonumber(db.plateOffsetX) == -5 then db.plateOffsetX = 0 end
end

QL.Event("PLAYER_LOGIN", function()
	local db = QL.DB()
	-- a dropper's badge shows the item it drops by default since the badges got pictures: saves
	-- still on the first default ("kind", the bag) move to it once; a choice made later stays
	if not db.plateIconItemV1 then
		db.plateIconItemV1 = true
		if db.plateIcon == "kind" then db.plateIcon = "item" end
	end
	QL.MigratePlateLayout(db)
	if not db.plateStatusDefault then
		db.plateStatusDefault = true
		if db.plateColorMode == "accent" then db.plateColorMode = "status" end
	end
end)
