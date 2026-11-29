-- QuestLineage: your gear against your level, and the quests whose rewards replace it.
-- The game gives each equipped item's item level, required level, quality and slot; QuestieDB knows
-- which items a quest rewards (index.rewards). Everything that says "old" or "upgrade" is an estimate:
-- it compares levels and quality, never the stats (strength, intellect ...), and says so.
--   QL.ItemFacts(item) -> { name, quality, ilvl, req, loc, cls, sub, icon } or nil (client first, then QuestieDB)
--   QL.GearMadeFor(f) -> the level an item is made for (required level, else item level - 5)
--   QL.GearScore(f) -> item level adjusted by quality (comparisons only)
--   QL.GearAge(f, level, oldAt) -> "ok" | "aging" | "old" | "unknown", levels behind     (pure)
--   QL.CanUseItem(f, classFile, level) -> usable, preferred armour type                  (pure)
--   QL.GearUpgradesFor(items, equipped, classFile, level) -> { {item, slot, from, to, gain, later} }  (pure)
--   QL.EquippedGear() -> slot -> facts;  QL.QuestGearUpgrades(id, ctx);  QL.UpgradeText(u)
--   QL.GearMark(id, ctx) -> a short green mark for quest rows, or ""
--   /ql gear (ekipman) = QL.ShowGearWindow()
-- Settings (Quest tracking page, group "Gear"): gearQuests (on), gearOld (10 levels).

local ADDON, QL = ...
local L = QL.L

-- slots in the window's order: weapons first (they matter most while levelling)
QL.GEAR_SLOTS = {
	{ 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged" },
	{ 1, "Head" }, { 3, "Shoulders" }, { 15, "Cloak" }, { 5, "Chest" }, { 9, "Wrists" },
	{ 10, "Hands" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" },
	{ 2, "Neck" }, { 11, "Finger" }, { 12, "Finger" }, { 13, "Trinket" }, { 14, "Trinket" },
}
local SLOT_LABEL = {}
for _, s in ipairs(QL.GEAR_SLOTS) do SLOT_LABEL[s[1]] = s[2] end
function QL.GearSlotLabel(slot) return L(SLOT_LABEL[slot] or "?") end

-- where an item of an equip location can go
QL.GEAR_EQUIP = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CLOAK = { 15 },
	INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
	INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_FINGER = { 11, 12 },
	INVTYPE_TRINKET = { 13, 14 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
	INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
	INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
-- Enum.InventoryType numbers (C_Item.GetItemInventoryTypeByID) -> equip locations
local INVTYPE_BY_NUMBER = {
	[1] = "INVTYPE_HEAD", [2] = "INVTYPE_NECK", [3] = "INVTYPE_SHOULDER", [5] = "INVTYPE_CHEST",
	[6] = "INVTYPE_WAIST", [7] = "INVTYPE_LEGS", [8] = "INVTYPE_FEET", [9] = "INVTYPE_WRIST",
	[10] = "INVTYPE_HAND", [11] = "INVTYPE_FINGER", [12] = "INVTYPE_TRINKET", [13] = "INVTYPE_WEAPON",
	[14] = "INVTYPE_SHIELD", [15] = "INVTYPE_RANGED", [16] = "INVTYPE_CLOAK", [17] = "INVTYPE_2HWEAPON",
	[20] = "INVTYPE_ROBE", [21] = "INVTYPE_WEAPONMAINHAND", [22] = "INVTYPE_WEAPONOFFHAND",
	[23] = "INVTYPE_HOLDABLE", [25] = "INVTYPE_THROWN", [26] = "INVTYPE_RANGEDRIGHT",
}

-- What each class can use (Classic). Armour: cloth 1, leather 2, mail 3, plate 4; { best, from level, before }.
local ARMOR = {
	WARRIOR = { 4, 40, 3 }, PALADIN = { 4, 40, 3 }, HUNTER = { 3, 40, 2 }, SHAMAN = { 3, 40, 2 },
	ROGUE = { 2 }, DRUID = { 2 }, PRIEST = { 1 }, MAGE = { 1 }, WARLOCK = { 1 },
}
local function set(list) local t = {} for _, v in ipairs(list) do t[v] = true end return t end
-- weapon subclasses: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword,
-- 8 2H sword, 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand
local WEAPONS = {
	WARRIOR = set({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }),
	PALADIN = set({ 0, 1, 4, 5, 6, 7, 8 }),
	HUNTER = set({ 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }),
	ROGUE = set({ 2, 3, 4, 7, 13, 15, 16, 18 }),
	PRIEST = set({ 4, 10, 15, 19 }),
	SHAMAN = set({ 0, 1, 4, 5, 10, 13, 15 }),
	MAGE = set({ 7, 10, 15, 19 }),
	WARLOCK = set({ 7, 10, 15, 19 }),
	DRUID = set({ 4, 5, 10, 13, 15 }),
}
local SHIELD = set({ "WARRIOR", "PALADIN", "SHAMAN" })
local DUAL = { WARRIOR = 1, ROGUE = 1, HUNTER = 20 } -- dual wield from this level
-- The ranged slot is only worth an upgrade where it is the class's weapon: a hunter's bow, gun or
-- crossbow, a caster's wand. A warrior or rogue can wear a bow, but only to pull with it.
-- (2 bow, 3 gun, 18 crossbow, 16 thrown, 19 wand)
local RANGED_WORTH = {
	HUNTER = set({ 2, 3, 18 }),
	MAGE = set({ 19 }), PRIEST = set({ 19 }), WARLOCK = set({ 19 }),
}

-- Pure: is the item worth suggesting to this class at all (beyond being wearable)?
-- stats = GetItemStats' table or nil. Ranged pieces only for the classes above; an item whose
-- main stats are all of no use to the class (intellect and spirit for a warrior) is not either.
function QL.GearWorthFor(f, classFile, stats)
	if not f then return false end
	if f.loc == "INVTYPE_RANGED" or f.loc == "INVTYPE_RANGEDRIGHT" or f.loc == "INVTYPE_THROWN" then
		local worth = RANGED_WORTH[classFile]
		if classFile and not worth then return false end
		if worth and f.sub ~= nil and not worth[f.sub] then return false end
	end
	if stats and QL.StatFit and QL.StatFit(stats, classFile) == "wrong" then return false end
	return true
end

local QUALITY_BONUS = { [0] = -8, [1] = -4, [2] = 0, [3] = 4, [4] = 8, [5] = 12 }
QL.GEAR_QUALITY_COLORS = {
	[0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
	[4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}

local function num(v) v = tonumber(v); if v and v > 0 then return v end return nil end

-- Item facts ------------------------------------------------------------------------------------------

local facts = {}       -- item -> facts read from the client (complete)
local requested = {}   -- items asked for once

function QL.ItemFacts(item)
	if type(item) == "string" then
		-- an item link (an auction's own suffix and stats): the client only, never cached
		local id = tonumber(item:match("item:(%d+)"))
		local getInfo = rawget(_G, "GetItemInfo")
		if type(getInfo) ~= "function" then return id and QL.ItemFacts(id) or nil end
		local ok, name, _, q, ilvl, req, _, _, _, loc, icon, _, cls, sub = pcall(getInfo, item)
		if not ok or type(name) ~= "string" then return id and QL.ItemFacts(id) or nil end
		return { name = name, quality = tonumber(q), ilvl = num(ilvl), req = tonumber(req), icon = icon,
			loc = (type(loc) == "string" and loc ~= "") and loc or nil, cls = tonumber(cls), sub = tonumber(sub), client = true }
	end
	if type(item) ~= "number" then return nil end
	if facts[item] then return facts[item] end
	local f = {}
	local getInfo = rawget(_G, "GetItemInfo")
	if type(getInfo) == "function" then
		local ok, name, _, q, ilvl, req, _, _, _, loc, icon, _, cls, sub = pcall(getInfo, item)
		if ok and type(name) == "string" then
			f.name, f.quality, f.ilvl, f.req, f.icon = name, tonumber(q), num(ilvl), tonumber(req), icon
			f.loc = (type(loc) == "string" and loc ~= "") and loc or nil
			f.cls, f.sub = tonumber(cls), tonumber(sub)
			f.client = true
		end
	end
	if not f.client then
		-- the database knows levels and classes; the slot only from the client
		f.name = QL.I(item, "name")
		f.ilvl = num(QL.I(item, "itemLevel"))
		f.req = tonumber(QL.I(item, "requiredLevel"))
		f.cls, f.sub = tonumber(QL.I(item, "class")), tonumber(QL.I(item, "subClass"))
		local CI = rawget(_G, "C_Item")
		if CI and type(CI.GetItemInventoryTypeByID) == "function" then
			local ok, t = pcall(CI.GetItemInventoryTypeByID, item)
			if ok then f.loc = INVTYPE_BY_NUMBER[tonumber(t) or -1] end
		end
		f.quality = QL.ItemQuality and QL.ItemQuality(item) or nil
		f.icon = QL.ItemIcon and QL.ItemIcon(item) or nil
		if not requested[item] and CI and type(CI.RequestLoadItemDataByID) == "function" then
			requested[item] = true
			pcall(CI.RequestLoadItemDataByID, item)
		end
	else
		facts[item] = f
	end
	if not f.name and not f.ilvl then return nil end
	return f
end

-- Pure rules ------------------------------------------------------------------------------------------

-- The level an item is made for: its required level, else (no requirement) item level - 5.
function QL.GearMadeFor(f)
	if not f then return nil end
	if f.req and f.req > 1 then return f.req end
	if f.ilvl then return math.max(1, f.ilvl - 5) end
	return nil
end

function QL.GearScore(f)
	if not f or not f.ilvl then return nil end
	return f.ilvl + (QUALITY_BONUS[f.quality or 1] or 0)
end

-- How far behind your level an equipped item is. oldAt (10) = levels behind for "old"; half of it "aging".
function QL.GearAge(f, level, oldAt)
	local made = QL.GearMadeFor(f)
	if not made or not level then return "unknown", nil end
	oldAt = oldAt or 10
	local behind = math.max(0, level - made)
	if behind >= oldAt then return "old", behind end
	if behind >= math.ceil(oldAt / 2) then return "aging", behind end
	return "ok", behind
end

-- Can this class use the item, and is it the armour type it should wear?
function QL.CanUseItem(f, classFile, level)
	if not f or not f.loc or not QL.GEAR_EQUIP[f.loc] then return false end
	if f.loc == "INVTYPE_CLOAK" or f.loc == "INVTYPE_NECK" or f.loc == "INVTYPE_FINGER"
		or f.loc == "INVTYPE_TRINKET" or f.loc == "INVTYPE_HOLDABLE" then
		return true, true
	end
	if f.cls == 4 then
		local s = f.sub
		if s == 6 then return SHIELD[classFile] == true, true end
		if s and s >= 1 and s <= 4 then
			local a = ARMOR[classFile]
			if not a then return true, true end
			local best = (a[2] and (level or 0) >= a[2]) and a[1] or (a[3] or a[1])
			return s <= best, s == best
		end
		return s == 0 or s == nil, true
	elseif f.cls == 2 then
		local w = WEAPONS[classFile]
		if not w or f.sub == nil then return true, true end
		return w[f.sub] == true, true
	end
	return true, true
end

local function canDual(classFile, level)
	local from = DUAL[classFile]
	return from ~= nil and (level or 0) >= from
end

-- Pure: which of these items beat what is worn. equipped = slot -> facts (nil = empty).
-- An item goes against the weaker of its slots; a one-hander against the main hand only for a class
-- that cannot dual wield; nothing goes into the off hand while a two-hander is worn.
function QL.GearUpgradesFor(items, equipped, classFile, level)
	local out, seen = {}, {}
	local main = equipped[16]
	local twoHand = main and main.loc == "INVTYPE_2HWEAPON"
	for _, entry in ipairs(items) do
		local item, f = entry.item, entry.facts
		local slots = f and f.loc and QL.GEAR_EQUIP[f.loc]
		local usable, preferred = QL.CanUseItem(f, classFile, level)
		local new = QL.GearScore(f)
		if usable and not QL.GearWorthFor(f, classFile, entry.stats) then usable = false end
		if slots and usable and new and not seen[item] then
			local cands = {}
			for _, s in ipairs(slots) do
				if s == 17 and twoHand then
					-- a two-hander is worn: off-hand pieces do not count, a one-hander replaces it
					if f.loc == "INVTYPE_WEAPON" then cands[#cands + 1] = 16 end
				elseif not (s == 17 and f.loc == "INVTYPE_WEAPON" and not canDual(classFile, level)) then
					cands[#cands + 1] = s
				end
			end
			local slot, worst
			for _, s in ipairs(cands) do
				local sc = equipped[s] and QL.GearScore(equipped[s]) or -100
				if not slot or sc < worst then slot, worst = s, sc end
			end
			-- lighter armour than the class should wear only counts when clearly better
			local margin = preferred and 3 or 8
			-- a one-hander that beats the main hand goes there, not into an empty off hand
			if f.loc == "INVTYPE_WEAPON" and slot == 17 and cands[1] == 16 then
				local main = equipped[16] and QL.GearScore(equipped[16]) or -100
				if new >= main + margin then slot, worst = 16, main end
			end
			if slot and new >= worst + margin then
				seen[item] = true
				out[#out + 1] = { item = item, slot = slot, from = equipped[slot], to = f, gain = new - worst,
					later = (f.req and level and f.req > level) and f.req or nil, lighter = not preferred }
			end
		end
	end
	table.sort(out, function(a, b) return a.gain > b.gain end)
	return out
end

-- Live --------------------------------------------------------------------------------------------------

local equippedCache, upgradeCache = nil, {}

local function classFile()
	if not UnitClass then return nil end
	local ok, _, file = pcall(UnitClass, "player")
	return ok and file or nil
end

local function playerLevel(ctx)
	if ctx and tonumber(ctx.level) then return tonumber(ctx.level) end
	return UnitLevel and tonumber(UnitLevel("player")) or nil
end

function QL.EquippedGear()
	if equippedCache then return equippedCache end
	local out = {}
	local getId = rawget(_G, "GetInventoryItemID")
	if type(getId) == "function" then
		for _, s in ipairs(QL.GEAR_SLOTS) do
			local ok, item = pcall(getId, "player", s[1])
			if ok and type(item) == "number" then
				local f = QL.ItemFacts(item)
				if f then
					local copy = {}
					for k, v in pairs(f) do copy[k] = v end
					copy.item = item
					local getQ = rawget(_G, "GetInventoryItemQuality")
					if type(getQ) == "function" then
						local okQ, q = pcall(getQ, "player", s[1])
						if okQ and tonumber(q) then copy.quality = tonumber(q) end
					end
					out[s[1]] = copy
				end
			end
		end
	end
	equippedCache = out
	return out
end

function QL.ClearGearCache()
	equippedCache = nil
	upgradeCache = {}
end

-- A quest's rewards that beat what you wear (cached until the gear, level or item data change).
function QL.QuestGearUpgrades(id, ctx)
	if not id then return {} end
	local level = playerLevel(ctx)
	local key = id .. ":" .. tostring(level)
	if upgradeCache[key] then return upgradeCache[key] end
	local items = {}
	for _, item in ipairs(QL.RewardItems and QL.RewardItems(id) or {}) do
		-- the reward's main stats, for the class check (the client knows them once the item is cached)
		local stats
		local getStats = rawget(_G, "GetItemStats")
		if type(getStats) == "function" then
			local ok, st = pcall(getStats, ("item:%d"):format(item))
			if ok and type(st) == "table" then stats = st end
		end
		items[#items + 1] = { item = item, facts = QL.ItemFacts(item), stats = stats }
	end
	local out = #items > 0 and QL.GearUpgradesFor(items, QL.EquippedGear(), classFile(), level) or {}
	upgradeCache[key] = out
	return out
end

local function levelText(f)
	local made = QL.GearMadeFor(f)
	return made and (L("Lv") .. " " .. made) or "?"
end

-- "Main hand: Lv 6 → Lv 14" (empty slot: "Main hand: empty → Lv 14")
function QL.UpgradeText(u)
	local from = u.from and levelText(u.from) or L("empty")
	local text = QL.GearSlotLabel(u.slot) .. ": " .. from .. " → " .. levelText(u.to)
	if u.later then text = text .. " (" .. L("from level %d"):format(u.later) .. ")" end
	return text
end

function QL.GearOn() return QL.DB().gearQuests ~= false end

-- A short mark for quest rows: green "▲" when a reward is an upgrade.
function QL.GearMark(id, ctx)
	if not QL.GearOn() then return "" end
	local ups = QL.QuestGearUpgrades(id, ctx)
	if #ups == 0 then return "" end
	return "|cff4ade80▲|r "
end

-- Lines for a quest's tooltip or offer window: { text } per upgrade, at most n.
function QL.GearUpgradeLines(id, ctx, n)
	local out = {}
	if not QL.GearOn() then return out end
	for i, u in ipairs(QL.QuestGearUpgrades(id, ctx)) do
		if i > (n or 2) then break end
		out[#out + 1] = L("Upgrade: ") .. (u.to.name or "?") .. " · " .. QL.UpgradeText(u)
	end
	return out
end

-- Events: gear, level and item data changes clear the caches; item data come in bursts, so the
-- windows are refreshed once per burst.
local refreshQueued = false
local function changed()
	QL.ClearGearCache()
	if refreshQueued then return end
	refreshQueued = true
	local function run()
		refreshQueued = false
		if QL.RefreshGearWindow then QL.RefreshGearWindow() end
		if QL.RefreshCurrent then pcall(QL.RefreshCurrent) end
		if QL.Fire then QL.Fire("GEAR_CHANGED") end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
QL.GearChanged = changed

if QL.Event then
	QL.Event("PLAYER_EQUIPMENT_CHANGED", changed)
	QL.Event("PLAYER_LEVEL_UP", changed)
	QL.Event("GET_ITEM_INFO_RECEIVED", function(_, item)
		item = tonumber(item)
		if item and requested[item] then requested[item] = nil; facts[item] = nil; changed() end
	end)
end

-- The window (/ql gear) --------------------------------------------------------------------------------

local win
local ROW_H, W, H = 38, 460, 600
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local AGE_COLOR = { ok = "green", aging = "yellow", old = "danger", unknown = "dim", empty = "dim" }

local function ageColor(C, age)
	local key = AGE_COLOR[age] or "dim"
	if key == "green" then return QL.Theme.STATUS and QL.Theme.STATUS.done or { 0.3, 0.85, 0.45 } end
	if key == "yellow" then return { 1, 0.82, 0.25 } end
	return C[key] or C.dim
end

local function tile(parent)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Frame", nil, parent)
	t:SetHeight(48)
	T.Fill(t, C.card)
	T.Border(t, C.lineSoft)
	t.value = T.Text(t, 15, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", 10, -8)
	t.value:SetPoint("TOPRIGHT", -8, -8)
	t.caption = T.Text(t, 10, C.dim)
	t.caption:SetPoint("BOTTOMLEFT", 10, 8)
	t.caption:SetPoint("BOTTOMRIGHT", -8, 8)
	return t
end

local function newRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, C.row)
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetWidth(2)
	r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT")
	r.iconBg = r:CreateTexture(nil, "ARTWORK")
	r.iconBg:SetTexture(T.WHITE)
	r.iconBg:SetSize(28, 28)
	r.iconBg:SetPoint("LEFT", 8, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
	r.icon:SetSize(26, 26)
	r.icon:SetPoint("CENTER", r.iconBg, "CENTER")
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = T.Text(r, 12, C.text, nil, true)
	-- every text has two anchors on the same edge: a left and a right point at one height
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 46, -6)
	r.name:SetPoint("TOPRIGHT", r, "TOPRIGHT", -94, -6)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 46, 6)
	r.sub:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -94, 6)
	r.badge = CreateFrame("Frame", nil, r)
	r.badge:SetSize(80, 18)
	r.badge:SetPoint("RIGHT", -8, 0)
	r.badge.bg = T.Fill(r.badge, C.track)
	r.badge.text = T.Text(r.badge, 10, C.muted, nil, true)
	r.badge.text:SetPoint("CENTER")
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		if self.itemId then
			-- item tiles are drawn by the game (the one GameTooltip exception)
			local gt = rawget(_G, "GameTooltip")
			if gt and gt.SetOwner and gt.SetItemByID then
				gt:SetOwner(self, "ANCHOR_RIGHT")
				pcall(gt.SetItemByID, gt, self.itemId)
				if self.questId then
					gt:AddLine(" ")
					gt:AddLine(L("Click: open the quest and point the arrow"), 0.24, 0.84, 0.78)
				end
				gt:Show()
			end
		elseif self.tip then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:AddLine(self.tip, 1, 1, 1, true)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		T.Color(self.bg, C.row)
		local gt = rawget(_G, "GameTooltip")
		if gt and gt.Hide then gt:Hide() end
		QL.Tip():Hide()
	end)
	r:SetScript("OnClick", function(self)
		if not self.questId then return end
		if QL.SetArrowTarget then QL.SetArrowTarget(self.questId) end
		if QL.Open then QL.Open(self.questId) end
	end)
	return r
end

local function newHeading(parent)
	local T, C = QL.Theme, QL.Theme.C
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(26)
	h.text = T.Text(h, 10, C.accent, nil, true)
	h.text:SetPoint("BOTTOMLEFT", 2, 6)
	h.line = h:CreateTexture(nil, "BORDER")
	h.line:SetTexture(T.WHITE)
	h.line:SetHeight(1)
	h.line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
	h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
	T.Color(h.line, C.lineSoft)
	return h
end

local function buildWindow()
	local T = QL.Theme
	local C = T.C
	local f = CreateFrame("Frame", "QuestLineageGear", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 30)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.wash:SetTexture(T.WHITE)
	f.wash:SetPoint("TOPLEFT", 1, -1); f.wash:SetPoint("TOPRIGHT", -1, -1)
	f.wash:SetHeight(80)
	T.Gradient(f.wash, "VERTICAL", { C.accent[1], C.accent[2], C.accent[3], 0 }, { C.accent[1], C.accent[2], C.accent[3], 0.12 })
	f.stripe = f:CreateTexture(nil, "ARTWORK")
	f.stripe:SetTexture(T.WHITE)
	f.stripe:SetPoint("TOPLEFT", 1, -1); f.stripe:SetPoint("TOPRIGHT", -1, -1)
	f.stripe:SetHeight(3)
	T.Gradient(f.stripe, "HORIZONTAL", C.accent, C.accent2)
	f.kicker = T.Text(f, 10, C.muted, nil, true)
	f.kicker:SetPoint("TOPLEFT", 18, -16)
	f.title = T.Text(f, 18, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -4)
	f.sub = T.Text(f, 11, C.dim)
	f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -62)
	f.sub:SetPoint("TOPRIGHT", f, "TOPRIGHT", -40, -62)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	f.tiles = {}
	local tw = math.floor((W - 32 - 16) / 3)
	for i = 1, 3 do
		local t = tile(f)
		t:SetWidth(tw)
		t:SetPoint("TOPLEFT", 16 + (i - 1) * (tw + 8), -82)
		f.tiles[i] = t
	end
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", 16, -142)
	f.scroll:SetPoint("BOTTOMRIGHT", -16, 62)
	f.rows, f.heads = {}, {}
	local foot = f:CreateTexture(nil, "BORDER")
	foot:SetTexture(T.WHITE)
	foot:SetHeight(1)
	foot:SetPoint("BOTTOMLEFT", 1, 54); foot:SetPoint("BOTTOMRIGHT", -1, 54)
	T.Color(foot, C.lineSoft)
	f.note = T.Text(f, 10, C.dim)
	f.note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 12)
	f.note:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -148, 12)
	f.note:SetJustifyH("LEFT")
	if f.note.SetWordWrap then f.note:SetWordWrap(true) end
	f.settings = T.Button(f, 120, 28)
	f.settings:SetPoint("BOTTOMRIGHT", -16, 12)
	f.settings:SetScript("OnClick", function()
		f:Hide()
		if QL.OpenOptions then QL.OpenOptions("gear") end
	end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageGear") end
	return f
end

-- Pure-ish: the quests worth showing in the window: logged ones and your zone's available ones,
-- at most planLevelAbove levels above you, with an upgrade.
function QL.GearQuestUpgrades(ctx)
	ctx = ctx or QL.Context()
	local out = {}
	local area = QL.PlayerZone and QL.PlayerZone()
	local rows = QL.ZoneQuestList and QL.ZoneQuestList(area, ctx) or {}
	local above = tonumber(QL.DB().planLevelAbove) or 3
	for _, row in ipairs(rows) do
		local lv = QL.QuestLevel(row.id)
		if not lv or not ctx.level or lv <= ctx.level + above then
			for _, u in ipairs(QL.QuestGearUpgrades(row.id, ctx)) do
				out[#out + 1] = { quest = row.id, inLog = row.inLog, u = u }
			end
		end
	end
	table.sort(out, function(a, b)
		if (a.inLog and 1 or 0) ~= (b.inLog and 1 or 0) then return a.inLog == true end
		return a.u.gain > b.u.gain
	end)
	return out
end

function QL.RefreshGearWindow()
	if not win or not win:IsShown() then return end
	local T = QL.Theme
	local C = T.C
	local ctx = QL.Context()
	local level = playerLevel(ctx) or 0
	local oldAt = tonumber(QL.DB().gearOld) or 10
	local gear = QL.EquippedGear()
	win.kicker:SetText(L("EQUIPMENT") .. "  ·  " .. L("LEVEL %d"):format(level))
	win.title:SetText(L("Your gear"))
	win.settings:SetLabel(L("Settings"))
	win.note:SetText(L("An estimate: it compares the level and quality of items, not their stats. \"Old\" = made for %d or more levels below yours."):format(oldAt))
	for _, r in ipairs(win.rows) do r:Hide() end
	for _, h in ipairs(win.heads) do h:Hide() end
	local counts = { ok = 0, aging = 0, old = 0, empty = 0 }
	local y, ri, hi = 0, 0, 0
	local width = W - 32 - 8
	local function heading(text)
		hi = hi + 1
		local h = win.heads[hi]
		if not h then h = newHeading(win.scroll.child); win.heads[hi] = h end
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetWidth(width)
		h.text:SetText(text)
		h:Show()
		y = y + 26
	end
	local function row()
		ri = ri + 1
		local r = win.rows[ri]
		if not r then r = newRow(win.scroll.child); win.rows[ri] = r end
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetWidth(width)
		r.itemId, r.questId, r.tip = nil, nil, nil
		r:Show()
		y = y + ROW_H + 2
		return r
	end
	local function paint(r, col, badge)
		T.Color(r.edge, col)
		T.Color(r.iconBg, { col[1], col[2], col[3], 0.6 })
		T.Color(r.badge.bg, { col[1], col[2], col[3], 0.18 })
		r.badge.text:SetText(badge)
		r.badge.text:SetTextColor(col[1], col[2], col[3], 1)
	end
	heading(L("EQUIPPED"))
	local twoHand = gear[16] and gear[16].loc == "INVTYPE_2HWEAPON"
	for _, s in ipairs(QL.GEAR_SLOTS) do
		local slot = s[1]
		local f = gear[slot]
		if f or not (slot == 17 and twoHand) then
			local r = row()
			if f then
				local age, behind = QL.GearAge(f, level, oldAt)
				counts[age] = (counts[age] or 0) + 1
				r.itemId = f.item
				r.icon:SetTexture(f.icon or QUESTION)
				local qc = QL.GEAR_QUALITY_COLORS[f.quality or 1] or C.text
				r.name:SetText(T.Hex(qc) .. (f.name or "?") .. "|r")
				local made = QL.GearMadeFor(f)
				r.sub:SetText(QL.GearSlotLabel(slot) .. "  ·  " .. (made and (L("Lv") .. " " .. made) or "?")
					.. ((behind and behind > 0) and ("  ·  " .. L("%d levels behind"):format(behind)) or ""))
				local badge = age == "old" and L("Old") or age == "aging" and L("Getting old") or age == "ok" and L("Fine") or "?"
				paint(r, ageColor(C, age), badge)
				r:SetAlpha(1)
			else
				counts.empty = counts.empty + 1
				r.icon:SetTexture(QUESTION)
				r.name:SetText(T.Hex(C.muted) .. L("Empty") .. "|r")
				r.sub:SetText(QL.GearSlotLabel(slot))
				paint(r, C.dim, L("Empty"))
				r.tip = L("Nothing worn here. A quest reward below may fill it.")
				r:SetAlpha(0.7)
			end
		end
	end
	y = y + 8
	local ups = QL.GearQuestUpgrades(ctx)
	heading(L("UPGRADES FROM QUESTS") .. "  ·  " .. #ups)
	if #ups == 0 then
		local r = row()
		r.icon:SetTexture(QUESTION)
		r.name:SetText(T.Hex(C.muted) .. L("None found nearby") .. "|r")
		r.sub:SetText(L("Quests in your log and your zone's quests were checked."))
		paint(r, C.dim, "—")
	else
		for i, e in ipairs(ups) do
			if i > 12 then break end
			local r = row()
			local u = e.u
			r.itemId, r.questId = u.item, e.quest
			r.icon:SetTexture(u.to.icon or QUESTION)
			local qc = QL.GEAR_QUALITY_COLORS[u.to.quality or 1] or C.text
			r.name:SetText(T.Hex(qc) .. (u.to.name or "?") .. "|r")
			r.sub:SetText(QL.UpgradeText(u) .. "  ·  " .. QL.QuestTitle(e.quest))
			paint(r, ageColor(C, "ok"), e.inLog and L("In your log") or L("Not taken"))
			r:SetAlpha(1)
		end
	end
	-- the last auction house scan (Auction.lua), against the gear you wear now
	local ahRows, ahData = nil, nil
	if QL.AuctionResults then ahRows, ahData = QL.AuctionResults() end
	y = y + 8
	if ahData then
		local ago = QL.AgoText((time and time() or 0) - (ahData.time or 0))
		heading(L("AUCTION HOUSE") .. "  ·  " .. #ahRows .. "  ·  " .. L("scanned %s"):format(ago))
		if #ahRows == 0 then
			local r = row()
			r.icon:SetTexture(QUESTION)
			r.name:SetText(T.Hex(C.muted) .. L("No upgrades in the last scan") .. "|r")
			r.sub:SetText(L("Prices and auctions change: scan again at the auction house."))
			paint(r, C.dim, "—")
		end
		for i, a in ipairs(ahRows) do
			if i > 6 then break end
			local r = row()
			r.itemId = a.itemId
			r.icon:SetTexture(a.icon or QUESTION)
			local qc = QL.GEAR_QUALITY_COLORS[a.quality or 1] or C.text
			r.name:SetText(T.Hex(qc) .. (a.name or "?") .. "|r")
			r.sub:SetText(QL.UpgradeText(a) .. "  ·  " .. (a.afford and "" or (T.Hex(C.danger) .. L("Not enough money") .. "|r  ·  ")) .. L("price %s ago"):format(ago))
			paint(r, a.afford and (a.inBudget and ageColor(C, "ok") or C.dim) or C.danger, QL.MoneyText and QL.MoneyText(a.price) or tostring(a.price))
			r:SetAlpha((a.afford and a.inBudget) and 1 or 0.75)
		end
	else
		heading(L("AUCTION HOUSE"))
		local r = row()
		r.icon:SetTexture(QUESTION)
		r.name:SetText(T.Hex(C.muted) .. L("Not scanned yet") .. "|r")
		r.sub:SetText(L("At the auction house, \"Scan for upgrades\" lists what beats your gear."))
		paint(r, C.dim, "—")
	end
	win.scroll:SetContentHeight(y + 8)
	local green, yellow = ageColor(C, "ok"), ageColor(C, "aging")
	win.tiles[1].value:SetText(T.Hex(green) .. counts.ok .. "|r")
	win.tiles[1].caption:SetText(L("Fine"))
	win.tiles[2].value:SetText(T.Hex(yellow) .. counts.aging .. "|r  /  " .. T.Hex(C.danger) .. counts.old .. "|r")
	win.tiles[2].caption:SetText(L("Getting old / old"))
	win.tiles[3].value:SetText(T.Hex(#ups > 0 and green or C.text) .. #ups .. "|r")
	win.tiles[3].caption:SetText(L("Upgrades from quests"))
	local worst = counts.old > 0 and L("%d items are well behind your level"):format(counts.old)
		or counts.aging > 0 and L("%d items are getting old"):format(counts.aging)
		or L("Your gear fits your level")
	win.sub:SetText(worst)
	QL.gearWindowCounts = counts
end

function QL.ShowGearWindow()
	if not CreateFrame then return nil end
	if not win then win = buildWindow() end
	QL.ClearGearCache()
	win:Show()
	local ok, err = pcall(QL.RefreshGearWindow)
	if not ok then QL.Chat("QuestLineage gear window: " .. tostring(err)) end
	QL.gearWindow = win
	return win
end

-- /ql gear test: what the client really holds for the window's texts (when a text does not show)
function QL.GearWindowTest()
	if not win or not win:IsShown() then QL.ShowGearWindow() end
	if not win then return end
	local function info(label, fs)
		if not fs then QL.Chat(label .. ": none"); return end
		local function v(m, ...) local f = fs[m]; if type(f) ~= "function" then return "?" end local ok, a, b, c, d = pcall(f, fs, ...); if not ok then return "ERR " .. tostring(a) end local out = {} for _, x in ipairs({ a, b, c, d }) do out[#out + 1] = type(x) == "number" and ("%.2f"):format(x) or tostring(x) end return #out > 0 and table.concat(out, "/") or "nil" end
		QL.Chat(("%s: text=[%s] shown=%s visible=%s font=%s color=%s alpha=%s strW=%s size=%s,%s at=%s,%s"):format(label,
			tostring((fs.GetText and fs:GetText()) or ""), v("IsShown"), v("IsVisible"), v("GetFont"), v("GetTextColor"),
			v("GetAlpha"), v("GetStringWidth"), v("GetWidth"), v("GetHeight"), v("GetLeft"), v("GetTop")))
	end
	info("title", win.title)
	info("sub", win.sub)
	info("tile1", win.tiles[1].value)
	info("tile1 caption", win.tiles[1].caption)
	local r = win.rows[1]
	if r then info("row1 name", r.name); info("row1 sub", r.sub); info("row1 badge", r.badge.text) end
	for i, row in ipairs(win.rows) do
		if row:IsShown() and row.badge.text:GetText() ~= (win.rows[1] and win.rows[1].badge.text:GetText()) then
			info("row" .. i .. " badge", row.badge.text)
			break
		end
	end
end

function QL.ToggleGearWindow()
	if win and win:IsShown() then win:Hide() else QL.ShowGearWindow() end
end

-- the language changed: the open gear window in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end end)
