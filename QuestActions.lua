-- Quest actions: a small panel for the current quest with
--   item buttons   the items the quest has you use (the client's own quest item first, then the
--                  database's: the item the quest hands you, items it needs as a source, objective
--                  items with a "Use:" spell), only those in your bags; click or bind a key
--   targets        the creatures its unfinished objectives still need, and for an item the creatures
--                  that drop it (those in your zone first, at most 2 per item), with the counter; a
--                  click targets the nearest one in range (/targetexact) and puts a star over its head
--                  (setting questActionsMark, on). The mark is set by the button's own secure macro
--                  (QL.TargetMacro: /cleartarget, /targetexact, /tm 0 then /tm 1 on a living target):
--                  SetRaidTarget is protected on WoW Forever, so calling it from the addon's own code
--                  (a PostClick) was blocked by the game ("only available to the Blizzard UI").
--                  The game draws that star small beside the nameplate's name; QuestLineage adds a big
--                  one (QL.BigMark, 40 px) right over the creature's head, above its nameplate: the
--                  PostClick only reads which creature got targeted (UnitGUID, nothing protected), and
--                  the big star shows while that creature's plate is on screen and it still wears it.
-- They are secure buttons: the game lets them change only outside combat, so a change asked for in
-- combat waits for PLAYER_REGEN_ENABLED. Counters and cooldowns still update in combat.
--
-- Setting questActions (off by default; questActionsOffV1 turned older saves off once); the "–/+" button in its header folds it down to the header
-- (questActionsCollapsed; the buttons stay bound, so their keys still work); the panel moves by its header or with Shift+drag on a button
-- (questActionsPoint). Key bindings (Bindings.xml): the first item button and the first target.
--   QL.QuestUseItems(id) -> { itemId, ... }      QL.QuestTargetRows(id, ctx) -> { {npc, name, have, need}, ... }
--   QL.RefreshQuestActions()                     test hook QL.questActionsShown = { items, targets }

local _, QL = ...
QL = QL or {}

local MAX_ITEMS, MAX_TARGETS = 3, 4
local MARK = 1 -- the star (the user's pick; was the skull, 8)
local NL = string.char(10) -- a macro's line break

-- The big star over the marked creature's head (see the header). Our own frame on UIParent anchored
-- to the creature's nameplate (never parented to it, never on a forbidden plate). Shown while that
-- plate is on screen and the creature still wears the star; RAID_TARGET_UPDATE and the plate events
-- keep it right. Every client read in pcall: on this client some unit values can be secret.
local BIG = 40
local markedGuid
local bigMark

local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function plateOf(unit)
	if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
	local plate = safe(C_NamePlate.GetNamePlateForUnit, unit)
	if type(plate) ~= "table" then return nil end
	if plate.IsForbidden and safe(plate.IsForbidden, plate) then return nil end
	return plate
end

-- the unit token of the marked creature's nameplate, if it has one on screen
local function markedUnit()
	if not markedGuid then return nil end
	if safe(rawget(_G, "UnitGUID"), "target") == markedGuid and plateOf("target") then return "target" end
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return nil end
	for _, plate in ipairs(safe(C_NamePlate.GetNamePlates) or {}) do
		local uf = plate.UnitFrame
		local unit = plate.namePlateUnitToken or (type(uf) == "table" and uf.unit) or nil
		if unit and safe(rawget(_G, "UnitGUID"), unit) == markedGuid then return unit end
	end
	return nil
end

function QL.UpdateBigMark()
	if not CreateFrame then return end
	local unit = QL.DB().questActionsMark ~= false and markedUnit()
	local plate = unit and plateOf(unit)
	local wears = unit and safe(rawget(_G, "GetRaidTargetIndex"), unit) == MARK
	if not (plate and wears) then
		if bigMark then bigMark:Hide() end
		if unit and not wears then markedGuid = nil end -- the star was taken off (or it died)
		return
	end
	if not bigMark then
		bigMark = CreateFrame("Frame", "QuestLineageBigMark", UIParent)
		bigMark:SetSize(BIG, BIG)
		if bigMark.SetFrameStrata then bigMark:SetFrameStrata("LOW") end
		if bigMark.EnableMouse then bigMark:EnableMouse(false) end
		bigMark.icon = bigMark:CreateTexture(nil, "ARTWORK")
		bigMark.icon:SetAllPoints()
		bigMark.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. MARK)
		QL.bigMark = bigMark
	end
	bigMark:ClearAllPoints()
	bigMark:SetPoint("BOTTOM", plate, "TOP", 0, 16) -- over the head, above the name and our badge
	bigMark.unit = unit
	bigMark:Show()
end

-- after a target row's click: which creature the macro targeted (read only)
function QL.NoteMarkedTarget(name)
	if QL.DB().questActionsMark == false or type(name) ~= "string" then return end
	if safe(rawget(_G, "UnitName"), "target") ~= name then return end
	if safe(rawget(_G, "UnitIsDead"), "target") then return end
	markedGuid = safe(rawget(_G, "UnitGUID"), "target")
	-- the mark lands a moment after the macro: look again shortly
	QL.UpdateBigMark()
	if C_Timer and C_Timer.After then C_Timer.After(0.2, function() pcall(QL.UpdateBigMark) end) end
end

for _, ev in ipairs({ "RAID_TARGET_UPDATE", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED" }) do
	QL.Event(ev, function() if markedGuid then pcall(QL.UpdateBigMark) end end)
end

-- The target row's macro (pure): target the nearest creature of that name in range, and with the
-- setting on, mark it with a star. /cleartarget first, so a creature that is not near leaves no old
-- target to be marked by mistake; /tm 0 then /tm 1, so a creature already wearing the star keeps it
-- (a second /tm 8 alone takes it off); [exists,nodead]: never a corpse.
function QL.TargetMacro(name, mark)
	if type(name) ~= "string" or name == "" then return nil end
	if mark == nil then mark = QL.DB().questActionsMark ~= false end
	if not mark then return "/targetexact " .. name end
	return ("/cleartarget" .. NL .. "/targetexact %s" .. NL .. "/tm [exists,nodead] 0" .. NL .. "/tm [exists,nodead] %d"):format(name, MARK)
end
local frame, pending -- the panel; a refresh asked for in combat

local function L(s) return QL.L and QL.L(s) or s end

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then return nil end
	return a, b, c
end

local function itemCount(item)
	local n = call(rawget(_G, "GetItemCount"), item)
	if n == nil and C_Item then n = call(C_Item.GetItemCount, item) end
	return tonumber(n) or 0
end

-- does the item have a "Use:" spell
local function usable(item)
	local spell = call(rawget(_G, "GetItemSpell"), item)
	if spell == nil and C_Item then spell = call(C_Item.GetItemSpell, item) end
	return spell ~= nil
end

local function inCombat() return (call(rawget(_G, "InCombatLockdown"))) and true or false end

-- Data -------------------------------------------------------------------------------------------

function QL.QuestUseItems(id)
	local out, seen = {}, {}
	if not id then return out end
	local function add(item, check)
		if type(item) ~= "number" or item <= 0 or seen[item] or #out >= MAX_ITEMS then return end
		seen[item] = true
		if itemCount(item) > 0 and (not check or usable(item)) then out[#out + 1] = item end
	end
	-- the client's own quest item (the one the quest log shows a button for)
	local index = QL.QuestLogIndex and QL.QuestLogIndex(id)
	if index then
		local link = call(rawget(_G, "GetQuestLogSpecialItemInfo"), index)
		if type(link) == "string" then add(tonumber(link:match("item:(%d+)"))) end
	end
	-- the database: what the quest hands you, what it needs as a source, its objective items
	for _, item in ipairs(QL.Ids(QL.Q(id, "sourceItemId"))) do add(item, true) end
	for _, item in ipairs(QL.Ids(QL.Q(id, "requiredSourceItems"))) do add(item, true) end
	local obj = QL.Q(id, "objectives")
	if type(obj) == "table" and type(obj[3]) == "table" then
		for _, e in ipairs(obj[3]) do add(type(e) == "table" and e[1] or e, true) end
	end
	return out
end

local DROPPERS_PER_ITEM = 2

-- the creatures that drop an item, those in the player's zone first (database order otherwise)
local function droppers(item)
	local list = QL.ItemDroppers and QL.ItemDroppers(item) or QL.Ids(QL.I(item, "npcDrops"))
	local here = QL.PlayerZone and QL.PlayerZone()
	if not here then return list end
	local near, far = {}, {}
	for _, npc in ipairs(list) do
		local zone = QL.N(npc, "zoneID")
		if zone == here or (zone and QL.TopArea and QL.TopArea(zone) == here) then near[#near + 1] = npc else far[#far + 1] = npc end
	end
	for _, npc in ipairs(far) do near[#near + 1] = npc end
	return near
end

function QL.QuestTargetRows(id, ctx)
	local out, seen = {}, {}
	if not id or not QL.ObjectiveRows then return out end
	local function add(npc, row, item)
		local name = npc and QL.N(npc, "name")
		if type(name) ~= "string" then return end
		-- the database lists some creatures under several ids whose names differ only by spaces or case;
		-- they look the same in the panel and /targetexact finds either, so one row each
		name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
		local key = name:lower()
		if name ~= "" and #out < MAX_TARGETS and not seen[key] and not seen[npc] then
			seen[key], seen[npc] = true, true
			out[#out + 1] = { npc = npc, name = name, have = row.have, need = row.need, item = item, text = row.text }
			return true
		end
	end
	local rows = QL.ObjectiveRows(id, ctx)
	-- creatures to kill or talk to first, then the droppers of the items
	for _, row in ipairs(rows) do
		local t = row.task
		if t and not row.done and t.kind == "npc" then add(t.id, row) end
	end
	for _, row in ipairs(rows) do
		local t = row.task
		if t and not row.done and t.kind == "item" then
			local n = 0
			for _, npc in ipairs(droppers(t.id)) do
				if n >= DROPPERS_PER_ITEM then break end
				if add(npc, row, t.id) then n = n + 1 end
			end
		end
	end
	return out
end

-- /ql actions: why the panel shows what it shows
function QL.QuestActionsDebug()
	local chat = QL.Chat or print
	local db = QL.DB()
	local ctx = QL.Context and QL.Context()
	local q = QL.CurrentQuest and QL.CurrentQuest(ctx)
	chat("setting questActions: " .. tostring(db.questActions ~= false))
	chat("current quest: " .. tostring(q) .. (q and (" " .. tostring(QL.QuestTitle and QL.QuestTitle(q))) or "") .. " · in log: " .. tostring(q and ctx and ctx.log and ctx.log[q] or false))
	local served = QL.QuestActionsQuest(ctx)
	if served ~= q then chat("panel serves: " .. tostring(served) .. (served and (" " .. tostring(QL.QuestTitle(served)) .. " (the route's first logged quest)") or " nothing (no logged quest on the route)")) end
	q = served or q
	if q then
		for i, row in ipairs(QL.ObjectiveRows(q, ctx)) do
			local t = row.task
			chat(("  objective %d: %s · done %s · task %s %s"):format(i, tostring(row.text), tostring(row.done), tostring(t and t.kind), tostring(t and t.id)))
		end
		chat("  items: " .. table.concat(QL.QuestUseItems(q), ", "))
		for _, t in ipairs(QL.QuestTargetRows(q, ctx)) do chat("  target: " .. t.name .. " npc " .. tostring(t.npc) .. (t.item and (" (drops " .. t.item .. ")") or "")) end
	end
	local f = rawget(_G, "QuestLineageQuestActions")
	chat("panel: " .. (f and (f:IsShown() and "shown" or "hidden") or "not built") .. (pending and " · waiting for combat to end" or ""))
	-- the faces: is there a model, which creature, did a mesh load
	for i, b in ipairs(f and f.targets or {}) do
		if b:IsShown() then
			local m = b.model
			local file = m and (m.GetModelFileID or m.GetModel) and select(2, pcall(m.GetModelFileID or m.GetModel, m))
			chat(("  face %d: %s · model %s · creature %s · visible %s · mesh %s · picture %s"):format(i, tostring(b.label),
				m and "yes" or "NO (client has no PlayerModel)", tostring(m and m.npcId), tostring(m and m:IsVisible()),
				tostring(file), tostring(b.mark:IsShown() and "quest mark" or "face")))
		end
	end
end

-- The panel --------------------------------------------------------------------------------------
-- A card in the theme: a kicker and the quest's title over a teal -> violet hairline, then a "USE"
-- section (one row per item: icon with its count and cooldown, name, what it is for, the key) and a
-- "TARGET" section (one row per creature: frozen face, name, what it is for (kill / drops an item),
-- its level and zone, the counter with a thin bar). Rows are the secure buttons themselves.

local W, PAD, ROW_H, PIC, HEAD_H = 236, 8, 40, 30, 38

local function savePoint()
	local point, _, relPoint, x, y = frame:GetPoint(1)
	QL.DB().questActionsPoint = { point, relPoint, x, y }
end
local function startMove() if not inCombat() then frame:StartMoving() end end
local function stopMove() frame:StopMovingOrSizing(); savePoint() end
-- buttons click: only Shift+drag moves the panel from them
local function shiftMove(b)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function() if IsShiftKeyDown and IsShiftKeyDown() then startMove() end end)
	b:SetScript("OnDragStop", stopMove)
end

local function secureButton(name, w, h)
	local b = CreateFrame("Button", name, frame, "SecureActionButtonTemplate")
	b:SetSize(w, h)
	-- modern clients fire a bound key on the press or the release (ActionButtonUseKeyDown)
	if not pcall(b.RegisterForClicks, b, "AnyUp", "AnyDown") then pcall(b.RegisterForClicks, b, "AnyUp") end
	shiftMove(b)
	return b
end

-- the parts every row shares: hover ground, a left edge, name, a second line, counter, bar
local function rowParts(b, edge)
	local T, C = QL.Theme, QL.Theme.HUD
	b.bg = T.Fill(b, { C.card[1], C.card[2], C.card[3], 0.6 })
	b.hover = T.Fill(b, { 1, 1, 1, 0 }, "BACKGROUND", 2)
	b.edge = b:CreateTexture(nil, "ARTWORK")
	b.edge:SetTexture(T.WHITE)
	b.edge:SetPoint("TOPLEFT"); b.edge:SetPoint("BOTTOMLEFT")
	b.edge:SetWidth(2)
	b.edge:SetVertexColor(edge[1], edge[2], edge[3], 0.9)
	b.name = T.Text(b, 11, C.text, nil, true)
	b.name:SetPoint("TOPLEFT", PIC + 12, -7)
	b.name:SetPoint("RIGHT", b, "RIGHT", -44, 0)
	b.sub = T.Text(b, 10, C.muted)
	b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -8, 0)
	b.counter = T.Text(b, 11, C.accent, nil, true)
	b.counter:SetPoint("TOPRIGHT", -8, -7)
	b.counter:SetJustifyH("RIGHT")
	b.bar = T.Bar(b, 2)
	b.bar:SetPoint("BOTTOMLEFT", 2, 0)
	b.bar:SetPoint("BOTTOMRIGHT", 0, 0)
	b.bar:Hide()
end

local function hoverOn(b) b.hover:SetVertexColor(1, 1, 1, 0.06) end
local function hoverOff(b) b.hover:SetVertexColor(1, 1, 1, 0) end

local function sectionLabel(text)
	local T, C = QL.Theme, QL.Theme.HUD
	local s = T.Text(frame, 9, C.dim, nil, true)
	s.key = text
	return s
end

local function build()
	local T, C = QL.Theme, QL.Theme.HUD
	frame = CreateFrame("Frame", "QuestLineageQuestActions", UIParent)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", startMove)
	frame:SetScript("OnDragStop", stopMove)
	local p = QL.DB().questActionsPoint
	if type(p) == "table" and p[1] then
		frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, -40)
	end
	frame:SetWidth(W)
	frame.bg = T.Fill(frame, { T.PanelA(0.92) })
	T.Border(frame, C.line)
	-- header: a soft accent wash, kicker, the quest's title, a teal -> violet hairline
	frame.wash = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	frame.wash:SetTexture(T.WHITE)
	frame.wash:SetPoint("TOPLEFT", 1, -1); frame.wash:SetPoint("TOPRIGHT", -1, -1)
	frame.wash:SetHeight(HEAD_H)
	T.Gradient(frame.wash, "VERTICAL", { C.accent[1], C.accent[2], C.accent[3], 0 }, { C.accent[1], C.accent[2], C.accent[3], 0.10 })
	frame.kicker = T.Text(frame, 9, C.accent, nil, true)
	frame.kicker:SetPoint("TOPLEFT", PAD + 2, -PAD)
	frame.title = T.Text(frame, 12, C.text, nil, true)
	frame.title:SetPoint("TOPLEFT", frame.kicker, "BOTTOMLEFT", 0, -3)
	frame.title:SetPoint("RIGHT", frame, "RIGHT", -PAD - 20, 0)
	frame.title:SetJustifyH("LEFT")
	-- "–" / "+": fold the panel down to its header, or open it again
	local fold = CreateFrame("Button", nil, frame)
	fold:SetSize(18, 18)
	fold:SetPoint("TOPRIGHT", -6, -6)
	fold:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
	fold.bg = T.Fill(fold, { 0, 0, 0, 0 })
	fold.text = T.Text(fold, 14, C.dim, nil, true)
	fold.text:SetPoint("CENTER", 0, 1)
	fold:SetScript("OnClick", function()
		QL.Set("questActionsCollapsed", not QL.DB().questActionsCollapsed)
		if QL.Tip then QL.Tip():Hide() end
	end)
	fold:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		self.text:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_LEFT")
		tip:AddLine(QL.DB().questActionsCollapsed and L("Show the whole window") or L("Fold the window down to its title"), 1, 1, 1)
		if inCombat() then tip:AddLine(L("After the fight"), 0.6, 0.6, 0.6) end
		tip:Show()
	end)
	fold:SetScript("OnLeave", function(self)
		T.Color(self.bg, { 0, 0, 0, 0 })
		self.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
		QL.Tip():Hide()
	end)
	frame.fold = fold
	frame.rule = frame:CreateTexture(nil, "ARTWORK")
	frame.rule:SetTexture(T.WHITE)
	frame.rule:SetPoint("TOPLEFT", 1, -HEAD_H); frame.rule:SetPoint("TOPRIGHT", -1, -HEAD_H)
	frame.rule:SetHeight(1)
	T.Gradient(frame.rule, "HORIZONTAL", C.accent, C.accent2)
	frame.useLabel = sectionLabel("USE")
	frame.targetLabel = sectionLabel("TARGET")

	frame.items = {}
	for i = 1, MAX_ITEMS do
		local b = secureButton("QuestLineageItemButton" .. i, W - PAD * 2, ROW_H)
		b:SetAttribute("type", "item")
		rowParts(b, C.accent2)
		b.frameIcon = CreateFrame("Frame", nil, b)
		b.frameIcon:SetSize(PIC, PIC)
		b.frameIcon:SetPoint("LEFT", 6, 0)
		b.icon = b.frameIcon:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		T.Border(b.frameIcon, C.line)
		b.count = T.Text(b.frameIcon, 10, C.text, "OVERLAY", true)
		b.count:SetPoint("BOTTOMRIGHT", -1, 1)
		if b.count.SetShadowOffset then b.count:SetShadowOffset(1, -1) end
		b.cd = CreateFrame("Cooldown", nil, b.frameIcon, "CooldownFrameTemplate")
		b.cd:SetAllPoints()
		-- items are the game's: its own tooltip draws them
		b:SetScript("OnEnter", function(self)
			hoverOn(self)
			if not (self.item and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			pcall(GameTooltip.SetItemByID, GameTooltip, self.item)
			GameTooltip:AddLine(L("Click: use it · Shift+drag: move"), 0.24, 0.84, 0.78)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) hoverOff(self); if GameTooltip then GameTooltip:Hide() end end)
		b:Hide()
		frame.items[i] = b
	end

	frame.targets = {}
	for i = 1, MAX_TARGETS do
		local b = secureButton("QuestLineageTargetButton" .. i, W - PAD * 2, ROW_H)
		b:SetAttribute("type", "macro")
		-- after the macro: note which creature it targeted, for the big star (reads only)
		b:HookScript("PostClick", function(self) pcall(QL.NoteMarkedTarget, self.label) end)
		rowParts(b, C.accent)
		-- the creature's face (a frozen 3D portrait), the quest mark when the client has no model
		b.pic = CreateFrame("Frame", nil, b)
		b.pic:SetSize(PIC, PIC)
		b.pic:SetPoint("LEFT", 6, 0)
		T.Fill(b.pic, C.canvas)
		T.Border(b.pic, C.line)
		b.mark = b.pic:CreateTexture(nil, "ARTWORK")
		b.mark:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\quest_mark")
		b.mark:SetSize(16, 16)
		b.mark:SetPoint("CENTER")
		b.model = QL.NewCreatureModel and QL.NewCreatureModel(b.pic)
		if b.model then b.model:SetPoint("TOPLEFT", 1, -1); b.model:SetPoint("BOTTOMRIGHT", -1, 1) end
		-- an item to collect: its picture as a tile on the row's right, framed in its quality colour
		-- (no mouse of its own: a click anywhere on the row still targets the creature)
		b.drop = CreateFrame("Frame", nil, b)
		b.drop:SetSize(24, 24)
		b.drop:SetPoint("RIGHT", b, "RIGHT", -8, 1)
		if b.drop.EnableMouse then b.drop:EnableMouse(false) end
		b.drop.frame = b.drop:CreateTexture(nil, "BORDER")
		b.drop.frame:SetTexture(T.WHITE)
		b.drop.frame:SetAllPoints()
		b.itemIcon = b.drop:CreateTexture(nil, "ARTWORK")
		b.itemIcon:SetPoint("TOPLEFT", 1, -1)
		b.itemIcon:SetPoint("BOTTOMRIGHT", -1, 1)
		b.itemIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.drop:Hide()
		b:SetScript("OnEnter", function(self)
			hoverOn(self)
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_LEFT")
			-- the creature's face on the right of the tip
			if self.npc and tip.SetPortrait then tip:SetPortrait(self.npc) end
			tip:AddLine(self.label or "?", 1, 1, 1)
			if self.what then tip:AddLine(self.what, 0.85, 0.85, 0.85, true) end
			if self.where then tip:AddLine(self.where, 0.6, 0.6, 0.6) end
			if self.itemName then
				-- the item it drops, with its picture, in its quality colour
				local q = self.itemQuality and QL.GEAR_QUALITY_COLORS and QL.GEAR_QUALITY_COLORS[self.itemQuality] or { 1, 1, 1 }
				local pic = self.itemIconPath and ("|T" .. tostring(self.itemIconPath) .. ":26:26:0:0:64:64:5:59:5:59|t  ") or ""
				tip:AddLine(" ")
				tip:AddLine(L("Drops:"), 0.6, 0.62, 0.68)
				tip:AddLine(pic .. self.itemName, q[1], q[2], q[3])
			end
			tip:AddLine(L(QL.DB().questActionsMark == false and "Click: target it (when it is near) · Shift+drag: move"
				or "Click: target the nearest one and mark it with a star · Shift+drag: move"), 0.24, 0.84, 0.78)
			tip:Show()
		end)
		b:SetScript("OnLeave", function(self) hoverOff(self); QL.Tip():Hide() end)
		b:Hide()
		frame.targets[i] = b
	end
	frame:Hide()
end

local function updateCounts()
	if not frame then return end
	for _, b in ipairs(frame.items) do
		if b.item then
			local n = itemCount(b.item)
			b.count:SetText(n > 1 and tostring(n) or "")
			local start, dur, enable = call(rawget(_G, "GetItemCooldown"), b.item)
			if start == nil and C_Container then start, dur, enable = call(C_Container.GetItemCooldown, b.item) end
			if b.cd.SetCooldown and type(start) == "number" and type(dur) == "number" then
				pcall(b.cd.SetCooldown, b.cd, start, dur)
			end
		end
	end
end

-- The quest the panel serves: the current quest when it is in your log. While a route leads to a
-- quest not taken yet (a pickup step of My adventure), the first logged quest of the route, so the
-- items and creatures of what you are doing stay at hand.
function QL.QuestActionsQuest(ctx)
	ctx = ctx or (QL.Context and QL.Context())
	if not ctx or QL.DB().questActions == false then return nil end
	local q = QL.CurrentQuest and QL.CurrentQuest(ctx)
	if q and ctx.log and ctx.log[q] then return q end
	local info = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	for _, id in ipairs(info and info.order or {}) do
		if ctx.log and ctx.log[id] and not (ctx.complete and ctx.complete[id]) then return id end
	end
	return nil
end

-- the key bound to a button ("F", "Shift-2"), nil when none
local function boundKey(button)
	local key = call(rawget(_G, "GetBindingKey"), "CLICK " .. button .. ":LeftButton")
	if type(key) ~= "string" or key == "" then return nil end
	local short = call(rawget(_G, "GetBindingText"), key, 1)
	return type(short) == "string" and short ~= "" and short or key
end

-- a creature's level band and zone: "Lv 5–6 · Durotar"
local function creatureWhere(npc)
	local parts = {}
	local lo, hi = tonumber(QL.N(npc, "minLevel")), tonumber(QL.N(npc, "maxLevel"))
	if lo and lo > 0 then
		parts[#parts + 1] = (hi and hi > lo) and (L("Lv") .. " " .. lo .. "–" .. hi) or (L("Lv") .. " " .. lo)
	end
	local zone = QL.QuestPlace and QL.QuestPlace("npc", npc)
	if zone then parts[#parts + 1] = zone end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

-- what a target row is for: "Drops Boar Ribs", "Kill", "Talk to them", else the objective's text
local function targetWhat(t)
	local itemName = t.item and QL.I(t.item, "name")
	if type(itemName) == "string" then return L("Drops %s"):format(itemName) end
	local text = (t.text or ""):gsub("[:%s]*%d+%s*/%s*%d+%s*$", "")
	local low = text:lower()
	if low:find("slain", 1, true) or low:find("killed", 1, true) or (t.need or 0) > 1 then return L("Kill") end
	if text ~= "" and text ~= t.name then return text end
	return L("Talk to them or use the objective")
end

local function layout()
	if not frame then build() end
	local T, C = QL.Theme, QL.Theme.HUD
	local g = T.STATUS.done
	local ctx = QL.Context and QL.Context()
	local q = QL.QuestActionsQuest(ctx)
	local items = q and QL.QuestUseItems(q) or {}
	local targets = q and QL.QuestTargetRows(q, ctx) or {}
	QL.questActionsShown = { items = items, targets = targets, quest = q }
	if #items == 0 and #targets == 0 then frame:Hide(); return end

	local folded = QL.DB().questActionsCollapsed == true
	QL.Theme.FoldGlyph(frame.fold, frame.fold.text, not folded)
	frame.kicker:SetText(L("QUEST TOOLS") .. (folded and ("  ·  " .. table.concat((function()
		local parts = {}
		if #items > 0 then parts[#parts + 1] = L("%d to use"):format(#items) end
		if #targets > 0 then parts[#parts + 1] = L("%d to target"):format(#targets) end
		return parts
	end)(), " · ")) or ""))
	frame.title:SetText(QL.QuestTitle and QL.QuestTitle(q) or ("#" .. q))
	local y = HEAD_H + 6
	local rowW = W - PAD * 2
	frame.useLabel:SetShown(#items > 0)
	if #items > 0 then
		frame.useLabel:SetText(L(frame.useLabel.key))
		frame.useLabel:ClearAllPoints()
		frame.useLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 2, -y)
		y = y + 14
	end
	for i, b in ipairs(frame.items) do
		local item = items[i]
		b.item = item
		if item then
			b:SetAttribute("item", "item:" .. item)
			b.icon:SetTexture(QL.ItemIcon and QL.ItemIcon(item) or "Interface\\Icons\\INV_Misc_QuestionMark")
			local name = QL.I(item, "name")
			if type(name) ~= "string" then name = call(rawget(_G, "GetItemInfo"), item) end
			b.name:SetText(type(name) == "string" and name or (L("Item") .. " #" .. item))
			local n = itemCount(item)
			local parts = { L("Click to use") }
			if n > 1 then parts[#parts + 1] = L("%d in your bags"):format(n) end
			local key = i == 1 and boundKey("QuestLineageItemButton1")
			b.counter:SetText(key and ("[" .. key .. "]") or "")
			b.sub:SetText(table.concat(parts, " · "))
			b:ClearAllPoints()
			b:SetSize(rowW, ROW_H)
			b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
			b:Show()
			y = y + ROW_H + 3
		else
			b:SetAttribute("item", nil)
			b:Hide()
		end
	end
	if #items > 0 then y = y + 4 end
	frame.targetLabel:SetShown(#targets > 0)
	if #targets > 0 then
		local key = boundKey("QuestLineageTargetButton1")
		frame.targetLabel:SetText(L(frame.targetLabel.key) .. (key and ("  ·  [" .. key .. "]") or ""))
		frame.targetLabel:ClearAllPoints()
		frame.targetLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 2, -y)
		y = y + 14
	end
	for i, b in ipairs(frame.targets) do
		local t = targets[i]
		if t then
			b.label = t.name
			b.itemName = t.item and (QL.I(t.item, "name") or (QL.ItemFacts and QL.ItemFacts(t.item) or {}).name) or nil
			b.what = targetWhat(t)
			b.where = t.npc and creatureWhere(t.npc) or nil
			b:SetAttribute("macrotext", QL.TargetMacro(t.name))
			b.name:SetText(t.name)
			b.sub:SetText(b.what .. (b.where and ("  ·  " .. b.where) or ""))
			b.npc = t.npc
			local icon = t.item and QL.ItemIcon and QL.ItemIcon(t.item)
			b.itemIconPath = icon
			b.itemQuality = t.item and QL.ItemQuality and QL.ItemQuality(t.item) or nil
			b.counter:ClearAllPoints()
			if icon then
				b.itemIcon:SetTexture(icon)
				local q = QL.GEAR_QUALITY_COLORS and QL.GEAR_QUALITY_COLORS[b.itemQuality or 1] or { 1, 1, 1 }
				b.drop.frame:SetVertexColor(q[1], q[2], q[3], 0.9)
				b.drop:Show()
				-- the counter and the texts make room for the tile
				b.counter:SetPoint("TOPRIGHT", b.drop, "TOPLEFT", -6, 0)
				b.name:SetPoint("RIGHT", b, "RIGHT", -76, 0)
				b.sub:SetPoint("RIGHT", b, "RIGHT", -38, 0)
			else
				b.drop:Hide()
				b.counter:SetPoint("TOPRIGHT", -8, -7)
				b.name:SetPoint("RIGHT", b, "RIGHT", -44, 0)
				b.sub:SetPoint("RIGHT", b, "RIGHT", -8, 0)
			end
			local counted = t.need and t.need > 1
			local full = counted and (t.have or 0) >= t.need
			b.counter:SetText(counted and ("%d/%d"):format(math.min(t.have or 0, t.need), t.need) or "")
			local cc = full and g or C.accent
			b.counter:SetTextColor(cc[1], cc[2], cc[3], 1)
			if counted then b.bar:Show(); b.bar:SetValue((t.have or 0) / t.need, full and g or nil) else b.bar:Hide() end
			b:ClearAllPoints()
			b:SetSize(rowW, ROW_H)
			b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
			b:Show()
			y = y + ROW_H + 3
		else
			b:SetAttribute("macrotext", nil)
			b.npc = nil
			b:Hide()
		end
	end
	-- folded: the header alone; the buttons keep their item and macro, so the keys still work
	if folded then
		frame.useLabel:Hide(); frame.targetLabel:Hide()
		for _, b in ipairs(frame.items) do b:Hide() end
		for _, b in ipairs(frame.targets) do b:Hide() end
		y = HEAD_H + PAD - 5
	end
	frame.rule:SetShown(not folded)
	frame:SetSize(W, y + PAD - 3)
	frame:Show()
	updateCounts()
	-- the faces only once their rows are on screen (a model set while hidden stays empty), and once
	-- more a moment later, when the client has drawn the panel
	QL.RefreshActionFaces()
	if C_Timer and C_Timer.After then C_Timer.After(0.1, QL.RefreshActionFaces) end
end

-- each target row's 3D face; the quest mark only where the client gives no model
function QL.RefreshActionFaces()
	if not frame then return end
	for _, b in ipairs(frame.targets) do
		if b:IsShown() and b.npc and b.model then
			local face = QL.SetCreatureModel(b.model, b.npc, 1.05, true)
			if not face then b.model:Hide(); b.model.npcId = nil end
			b.mark:SetShown(not face)
		elseif b.model then
			b.mark:SetShown(true)
		end
	end
end

function QL.RefreshQuestActions()
	if QL.Trace then QL.Trace("quest action buttons refreshed") end
	if inCombat() then pending = true; return end
	pending = false
	local ok, err = pcall(layout)
	if not ok and QL.Debug then QL.Debug(err) end
end

-- the key binding names (Key Bindings > AddOns)
local function bindingNames()
	_G.BINDING_HEADER_QUESTLINEAGE = "QuestLineage"
	_G["BINDING_NAME_CLICK QuestLineageItemButton1:LeftButton"] = L("Use the quest item")
	_G["BINDING_NAME_CLICK QuestLineageTargetButton1:LeftButton"] = L("Target the quest's creature")
end
bindingNames()

local soon = false
local function refreshSoon()
	if soon then return end
	soon = true
	local function go() soon = false; QL.RefreshQuestActions() end
	if C_Timer and C_Timer.After then C_Timer.After(0.3, go) else go() end
end

-- The panel is off by default since 0.2.4. Saved settings keep a copy of every default, so a save
-- from before holds questActions = true without anyone having chosen it: turned off once
-- (questActionsOffV1); whoever turns it on afterwards keeps it on.
QL.On("LOGIN", function()
	local db = QL.DB()
	if not db.questActionsOffV1 then
		db.questActions = false
		db.questActionsOffV1 = true
	end
	bindingNames()
	QL.RefreshQuestActions()
end)
QL.On("STATE_CHANGED", refreshSoon)
QL.On("ARROW_CHANGED", refreshSoon)
QL.On("ROUTE_CHANGED", refreshSoon)
QL.On("SETTING_CHANGED", function(key)
	if key == "lang" then bindingNames() end
	if key == "questActions" or key == "questActionsCollapsed" or key == "questActionsMark" or key == "lang" or key == "theme" then QL.RefreshQuestActions() end
	if key == "questActionsMark" then pcall(QL.UpdateBigMark) end
end)
QL.Event("BAG_UPDATE_DELAYED", refreshSoon)
QL.Event("BAG_UPDATE_COOLDOWN", updateCounts)
QL.Event("PLAYER_REGEN_ENABLED", function() if pending then QL.RefreshQuestActions() end end)
