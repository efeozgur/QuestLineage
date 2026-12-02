-- Nameplates: a small quest badge and the counter ("3/8") beside the nameplate of every creature
-- an unfinished objective of a quest in your log needs: to slay, or that drops an item you still
-- collect. Settings: nameplates (on/off), plateSide (left | right | top), plateColorMode (accent |
-- difficulty | custom) with plateColor, plateScale, plateCount (the counter), plateDroppers (item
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

local function badgeFor(plate)
	local b = badges[plate]
	if b then return b end
	local T, C = QL.Theme, QL.Theme.HUD
	b = CreateFrame("Frame", nil, plate)
	b:SetSize(16, 16)
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetTexture(MEDIA .. "quest_mark")
	b.icon:SetAllPoints()
	b.text = b:CreateFontString(nil, "OVERLAY")
	T.SetFont(b.text, 11, true, "OUTLINE")
	b.text:SetTextColor(1, 1, 1, 1)
	b.plate = plate
	badges[plate] = b
	return b
end

-- Where the badge sits, by plateSide: left or right of the health bar (the counter on the outer
-- side), or above the name (the counter after the badge).
local function placeBadge(b)
	local plate = b.plate
	local uf = plate.UnitFrame
	local bar = (type(uf) == "table" and type(uf.healthBar) == "table") and uf.healthBar or plate
	local name = (type(uf) == "table" and type(uf.name) == "table") and uf.name or bar
	local side = QL.DB().plateSide or "left"
	local dx = tonumber(QL.DB().plateOffsetX) or 0 -- the player's own nudge, left (-) or right (+)
	b:ClearAllPoints()
	b.text:ClearAllPoints()
	if side == "right" then
		b:SetPoint("LEFT", bar, "RIGHT", 3 + dx, 0)
		b.text:SetPoint("LEFT", b, "RIGHT", 2, 0)
	elseif side == "top" then
		b:SetPoint("BOTTOM", name, "TOP", -10 + dx, 2)
		b.text:SetPoint("LEFT", b, "RIGHT", 2, 0)
	else
		b:SetPoint("RIGHT", bar, "LEFT", -3 + dx, 0)
		b.text:SetPoint("RIGHT", b, "LEFT", -2, 0)
	end
	b.side, b.dx = side, dx
	b:SetScale(tonumber(QL.DB().plateScale) or 1)
end

function QL.UpdatePlate(unit)
	local plate = plateFor(unit)
	if not plate then return end
	local text = QL.DB().nameplates ~= false and npcIdOf(unit) and QL.PlateText(npcIdOf(unit)) or nil
	if not text then
		if badges[plate] then badges[plate]:Hide() end
		return
	end
	local b = badgeFor(plate)
	placeBadge(b)
	local tex, tinted = QL.PlateIcon(npcIdOf(unit))
	b.icon:SetTexture(tex)
	if tinted then
		b.icon:SetTexCoord(0, 1, 0, 1)
		b.icon:SetVertexColor(QL.PlateColor(npcIdOf(unit)))
	else
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.icon:SetVertexColor(1, 1, 1, 1)
	end
	b.text:SetText(text)
	b:SetAlpha(QL.PlateAlpha(npcIdOf(unit)))
	b:Show()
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
	if plate and badges[plate] then badges[plate]:Hide() end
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

-- /ql plate: why the target has (or has not) a badge: its npc id, what it counts for, and every
-- item objective of the log with whether the target drops it.
function QL.PlateDebug()
	local npc = npcIdOf("target")
	QL.Chat(L("Target npc id: ") .. tostring(npc))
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
QL.Event("PLAYER_LOGIN", function()
	local db = QL.DB()
	-- a dropper's badge shows the item it drops by default since the badges got pictures: saves
	-- still on the first default ("kind", the bag) move to it once; a choice made later stays
	if not db.plateIconItemV1 then
		db.plateIconItemV1 = true
		if db.plateIcon == "kind" then db.plateIcon = "item" end
	end
	if not db.plateStatusDefault then
		db.plateStatusDefault = true
		if db.plateColorMode == "accent" then db.plateColorMode = "status" end
	end
end)
