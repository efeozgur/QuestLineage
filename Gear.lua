-- QuestLineage: your gear against your level, and the quests whose rewards replace it.
-- The game gives each equipped item's item level, required level, quality and slot; QuestieDB knows
-- which items a quest rewards (index.rewards). Everything that says "old" or "upgrade" is an estimate:
-- it compares item level and quality plus the item's stats weighed for your class (QL.STAT_WEIGHTS:
-- our own rough levelling weights, not a theorycrafted list), and says so.
--   QL.ItemFacts(item) -> { name, quality, ilvl, req, loc, cls, sub, icon } or nil (client first, then QuestieDB)
--   QL.GearMadeFor(f) -> the level an item is made for (required level, else item level - 5)
--   QL.GearScore(f, stats, classFile) -> item level adjusted by quality, plus the class value of its
--        stats (comparisons only); second return: whether the stats were known
--   QL.StatValue(stats, classFile, f) -> the stats (and a weapon's damage per second) weighed for the
--        class (QL.STAT_WEIGHTS), or nil                                                       (pure)
--   QL.GearAge(f, level, oldAt) -> "ok" | "aging" | "old" | "unknown", levels behind     (pure)
--   QL.CanUseItem(f, classFile, level) -> usable, preferred armour type                  (pure)
--   QL.GearUpgradesFor(items, equipped, classFile, level) -> { {item, slot, from, to, gain, later} }  (pure)
--   QL.EquippedGear() -> slot -> facts;  QL.QuestGearUpgrades(id, ctx);  QL.UpgradeText(u)
--   QL.GearMark(id, ctx) -> a short green mark for quest rows, or ""
--   /ql gear (ekipman) = QL.ShowGearWindow()
-- Settings (Quest tracking page, group "Gear"): gearQuests (on), gearOld (10 levels).
-- The window: one look (the Blizzard look and its setting gearStyle were removed in 0.2.7).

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

-- What one point of each stat is worth to a class while levelling, against its main stat (1). Our own
-- weights (2026-12-05), worked out from WoW Forever's published stat rules (Warcraft Tavern's Forever
-- stats guide): Strength gives 2 attack power to Warriors, Paladins, Shamans and Druids and 1 to the
-- others; Agility 2 ranged attack power to Hunters, 1 attack power to Rogues and Hunters, crit (1% per
-- 20 for Warriors, Paladins, Shamans, Druids, per 29 Rogues, per 53 Hunters); 14 attack power = 1 DPS,
-- so 1 weapon DPS is worth 14 attack power (the main hand; an off-hand weapon half). 1% crit is taken as
-- about 10 attack power at levelling gear. Casters: spell damage is their main stat (Intellect feeds
-- mana and a little crit, Spirit regen; levelling keeps some Stamina); a wand's DPS counts for the
-- wanding between casts. One profile per class, no theorycrafting: an estimate, said so where it shows.
-- Keys: GetItemStats' names without ITEM_MOD_ and _SHORT (as WoW Forever 1.60.1 gives them, checked in
-- game with /ql gear stats), plus DPS (a melee weapon's ITEM_MOD_DAMAGE_PER_SECOND), RANGED_DPS (a bow,
-- gun, crossbow or thrown weapon's) and WAND_DPS (a wand's). Crit, hit, haste and expertise are not
-- weighed until their keys are seen in game.
-- A weighed point counts as one item level (STAT_POINT), so two items of one level differ by their stats.
QL.STAT_WEIGHTS = {
	WARRIOR = { STRENGTH = 1, AGILITY = 0.4, STAMINA = 0.3, SPIRIT = 0.05, ATTACK_POWER = 0.5, DPS = 7, RANGED_DPS = 0.2 },
	ROGUE = { AGILITY = 1, STRENGTH = 0.75, STAMINA = 0.3, ATTACK_POWER = 0.75, DPS = 6.5, RANGED_DPS = 0.2 },
	HUNTER = { AGILITY = 1, INTELLECT = 0.35, STAMINA = 0.35, SPIRIT = 0.1, STRENGTH = 0.05, ATTACK_POWER = 0.05,
		RANGED_ATTACK_POWER = 0.45, DPS = 0.4, RANGED_DPS = 6 },
	PALADIN = { STRENGTH = 1, AGILITY = 0.4, INTELLECT = 0.5, STAMINA = 0.3, SPIRIT = 0.15, ATTACK_POWER = 0.5,
		SPELL_POWER = 0.6, SPELL_DAMAGE_DONE = 0.6, HOLY_DAMAGE_DONE = 0.6, SPELL_HEALING_DONE = 0.3, MANA_REGENERATION = 1, DPS = 7 },
	SHAMAN = { STRENGTH = 1, INTELLECT = 0.9, AGILITY = 0.4, STAMINA = 0.3, SPIRIT = 0.15, ATTACK_POWER = 0.5,
		SPELL_POWER = 0.6, SPELL_DAMAGE_DONE = 0.6, NATURE_DAMAGE_DONE = 0.5, FIRE_DAMAGE_DONE = 0.3, FROST_DAMAGE_DONE = 0.3,
		SPELL_HEALING_DONE = 0.3, MANA_REGENERATION = 1.2, DPS = 7 },
	DRUID = { STRENGTH = 1, AGILITY = 0.8, INTELLECT = 0.6, SPIRIT = 0.4, STAMINA = 0.35, ATTACK_POWER = 0.5,
		SPELL_POWER = 0.5, SPELL_DAMAGE_DONE = 0.5, NATURE_DAMAGE_DONE = 0.4, ARCANE_DAMAGE_DONE = 0.3,
		SPELL_HEALING_DONE = 0.3, MANA_REGENERATION = 1, DPS = 0.3 },
	MAGE = { SPELL_POWER = 1, SPELL_DAMAGE_DONE = 1, FROST_DAMAGE_DONE = 0.8, FIRE_DAMAGE_DONE = 0.6, ARCANE_DAMAGE_DONE = 0.4,
		INTELLECT = 0.45, STAMINA = 0.35, SPIRIT = 0.15, MANA_REGENERATION = 1, WAND_DPS = 1.5 },
	PRIEST = { SPELL_POWER = 1, SPELL_DAMAGE_DONE = 1, SHADOW_DAMAGE_DONE = 0.8, HOLY_DAMAGE_DONE = 0.6, SPELL_HEALING_DONE = 0.6,
		INTELLECT = 0.45, SPIRIT = 0.35, STAMINA = 0.35, MANA_REGENERATION = 1.5, WAND_DPS = 1.5 },
	WARLOCK = { SPELL_POWER = 1, SPELL_DAMAGE_DONE = 1, SHADOW_DAMAGE_DONE = 0.9, FIRE_DAMAGE_DONE = 0.5,
		STAMINA = 0.45, INTELLECT = 0.35, SPIRIT = 0.3, MANA_REGENERATION = 1, WAND_DPS = 1.5 },
}
local STAT_POINT = 1
-- the equip locations whose damage per second is a ranged weapon's (a wand is subclass 19)
local RANGED_LOC = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }

-- Pure: the stats weighed for the class; nil when the stats are not known (or the class is not).
-- f (optional): the item's facts, which tell a weapon's damage per second apart: a melee weapon's (an
-- off-hand one at half), a ranged weapon's, a wand's.
function QL.StatValue(stats, classFile, f)
	local w = QL.STAT_WEIGHTS[classFile or ""]
	if type(stats) ~= "table" or not w then return nil end
	local sum = 0
	for key, v in pairs(stats) do
		local n = tonumber(v)
		if n and n ~= 0 and type(key) == "string" then
			local name = key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "")
			local weight
			if name == "DAMAGE_PER_SECOND" then
				local loc = type(f) == "table" and f.loc or nil
				if loc and RANGED_LOC[loc] then
					weight = (f.sub == 19) and (w.WAND_DPS or 0) or (w.RANGED_DPS or 0)
				elseif loc == "INVTYPE_WEAPONOFFHAND" then
					weight = (w.DPS or 0) * 0.5
				else
					weight = w.DPS or 0
				end
			else
				weight = w[name]
			end
			if weight then sum = sum + n * weight end
		end
	end
	return sum
end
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
		local ok, name, _, q, ilvl, req, _, subName, _, loc, icon, _, cls, sub = pcall(getInfo, item)
		if not ok or type(name) ~= "string" then return id and QL.ItemFacts(id) or nil end
		return { name = name, quality = tonumber(q), ilvl = num(ilvl), req = tonumber(req), icon = icon, subName = subName,
			loc = (type(loc) == "string" and loc ~= "") and loc or nil, cls = tonumber(cls), sub = tonumber(sub), client = true }
	end
	if type(item) ~= "number" then return nil end
	if facts[item] then return facts[item] end
	local f = {}
	local getInfo = rawget(_G, "GetItemInfo")
	if type(getInfo) == "function" then
		local ok, name, _, q, ilvl, req, _, subName, _, loc, icon, _, cls, sub = pcall(getInfo, item)
		if ok and type(name) == "string" then
			f.name, f.quality, f.ilvl, f.req, f.icon = name, tonumber(q), num(ilvl), tonumber(req), icon
			f.subName = type(subName) == "string" and subName ~= "" and subName or nil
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

-- An item's stats (GetItemStats' table, ITEM_MOD_*_SHORT keys), read once per item id: they never change,
-- and the client makes a new table on every call (the Loot tab asks for every item of every dungeon).
-- An item the client has not cached yet gives nothing and is asked again next time.
local statsCache = {}
function QL.ItemStats(item)
	if type(item) ~= "number" then return nil end
	local st = statsCache[item]
	if st ~= nil then return st end
	local getStats = rawget(_G, "GetItemStats")
	if type(getStats) ~= "function" then return nil end
	local ok, res = pcall(getStats, ("item:%d"):format(item))
	if ok and type(res) == "table" then statsCache[item] = res; return res end
	return nil
end

-- Gear: an item you can wear in a slot (a weapon or armour, rings, necks, trinkets, cloaks), not bags,
-- ammo, shirts or tabards. Unknown items (not cached yet) are not gear until the client knows them.
local NOT_GEAR = { INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_NON_EQUIP = true,
	INVTYPE_BODY = true, INVTYPE_TABARD = true }
function QL.IsGearFacts(f)
	if type(f) ~= "table" or not f.loc or NOT_GEAR[f.loc] then return false end
	return f.cls == nil or f.cls == 2 or f.cls == 4
end
function QL.IsGearItem(item) return QL.IsGearFacts(QL.ItemFacts(item)) end

-- Pure rules ------------------------------------------------------------------------------------------

-- The level an item is made for: its required level, else (no requirement) item level - 5.
function QL.GearMadeFor(f)
	if not f then return nil end
	if f.req and f.req > 1 then return f.req end
	if f.ilvl then return math.max(1, f.ilvl - 5) end
	return nil
end

function QL.GearScore(f, stats, classFile)
	if not f or not f.ilvl then return nil end
	local base = f.ilvl + (QUALITY_BONUS[f.quality or 1] or 0)
	local value = QL.StatValue(stats or f.stats, classFile, f)
	if not value then return base, false end
	return base + value * STAT_POINT, true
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
		-- stats = false: none known, and item is no item id to look them up by
		local stats = entry.stats
		if stats == nil and type(item) == "number" and QL.ItemStats then stats = QL.ItemStats(item) end
		if stats == false then stats = nil end
		local new, newKnown = QL.GearScore(f, stats, classFile)
		local newBase = QL.GearScore(f)
		if usable and not QL.GearWorthFor(f, classFile, stats) then usable = false end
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
			-- a worn item's score, and the new one's to compare with it: by stats only when both are known
			-- (a worn item whose stats the client did not give is compared by level and quality alone)
			local function pair(s)
				local w = equipped[s]
				if not w then return -100, new end
				local ws, wKnown = QL.GearScore(w, w.stats, classFile)
				if wKnown and newKnown then return ws, new end
				return QL.GearScore(w), newBase
			end
			local slot, worst, mine
			for _, s in ipairs(cands) do
				local sc, nw = pair(s)
				if not slot or sc - nw < worst - mine then slot, worst, mine = s, sc, nw end
			end
			-- lighter armour than the class should wear only counts when clearly better
			local margin = preferred and 3 or 8
			-- a one-hander that beats the main hand goes there, not into an empty off hand
			if f.loc == "INVTYPE_WEAPON" and slot == 17 and cands[1] == 16 then
				local main, nw = pair(16)
				if nw >= main + margin then slot, worst, mine = 16, main, nw end
			end
			if slot and mine >= worst + margin then
				seen[item] = true
				out[#out + 1] = { item = item, slot = slot, from = equipped[slot], to = f, gain = mine - worst, score = new,
					value = newKnown and QL.StatValue(stats, classFile, f) or nil,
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

-- What is worn, as one string (each slot's link, else its item id): when it differs from the one the
-- cache was made with, the cache is old (an item changed and the event was missed or came early).
local function wornSignature()
	local getLink, getId = rawget(_G, "GetInventoryItemLink"), rawget(_G, "GetInventoryItemID")
	if type(getLink) ~= "function" and type(getId) ~= "function" then return "" end
	local parts = {}
	for _, s in ipairs(QL.GEAR_SLOTS) do
		local v
		if type(getLink) == "function" then local ok, lk = pcall(getLink, "player", s[1]); if ok and type(lk) == "string" then v = lk end end
		if not v and type(getId) == "function" then local ok, id = pcall(getId, "player", s[1]); if ok and id then v = tostring(id) end end
		parts[#parts + 1] = v or "-"
	end
	return table.concat(parts, "|")
end
QL.GearWornSignature = wornSignature
local equippedSig, sigCheckedAt

function QL.EquippedGear()
	if equippedCache then
		-- checked at most twice a second: a different signature drops every gear cache
		local now = GetTime and GetTime() or 0
		if sigCheckedAt ~= now and (not sigCheckedAt or now - sigCheckedAt >= 0.5 or now < sigCheckedAt) then
			sigCheckedAt = now
			if wornSignature() ~= equippedSig then QL.ClearGearCache() end
		end
	end
	if equippedCache then return equippedCache end
	equippedSig, sigCheckedAt = wornSignature(), GetTime and GetTime() or 0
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
					-- its own stats (a random suffix "of the Monkey" lives in the link, not the id)
					local getLink, getStats = rawget(_G, "GetInventoryItemLink"), rawget(_G, "GetItemStats")
					if type(getLink) == "function" and type(getStats) == "function" then
						local okL, link = pcall(getLink, "player", s[1])
						if okL and type(link) == "string" then
							local okS, st = pcall(getStats, link)
							if okS and type(st) == "table" then copy.stats = st end
						end
					end
					if not copy.stats and QL.ItemStats then copy.stats = QL.ItemStats(item) end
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

local clearWindowCaches -- set by the window section below
function QL.ClearGearCache()
	equippedCache = nil
	upgradeCache = {}
	if clearWindowCaches then clearWindowCaches() end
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
		items[#items + 1] = { item = item, facts = QL.ItemFacts(item), stats = QL.ItemStats(item) }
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
		if QL.Fire then QL.Fire("GEAR_CHANGED") end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
QL.GearChanged = changed

if QL.Event then
	QL.Event("PLAYER_EQUIPMENT_CHANGED", changed)
	QL.Event("UNIT_INVENTORY_CHANGED", function(_, unit) if unit == "player" or unit == nil then changed() end end)
	QL.Event("PLAYER_LEVEL_UP", changed)
	QL.Event("GET_ITEM_INFO_RECEIVED", function(_, item)
		item = tonumber(item)
		if item and requested[item] then requested[item] = nil; facts[item] = nil; changed() end
	end)
end

-- The window (/ql gear) --------------------------------------------------------------------------------
-- The new look (2026-12-05, PoleFoto/onizleme-ekipman-b.png, the user's pick): a rounded window beside
-- the character window. Head: your gear's level on one scale ("Your gear ≈ Lv 23 · you Lv 30, 7 behind")
-- with a bar and one count line, and the upgrade plan (how many quests renew how many slots, what the
-- auction house adds and costs). Tabs at the bottom: Slots (the slots as on the character window, a
-- click shows the slot's item against the best known replacement, stat by stat, and where to get
-- it: quests (Go) and the auction house (Search)), List (the worn items), From quests, Auction house.

local win
local W, H = 760, 680
local SCAN_H = 66 -- the Auction house tab's scan bar
local HEAD_Y, HEAD_H = 52, 96
local BODY_Y = HEAD_Y + HEAD_H + 12
local FOOT_H = 58
local ROW_H = 58
local SLOT_PANEL_W = 232
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function ageColor(C, age)
	if age == "ok" then return QL.Theme.STATUS and QL.Theme.STATUS.done or { 0.3, 0.85, 0.45 } end
	if age == "aging" then return { 0.94, 0.71, 0.27 } end
	if age == "old" then return C.danger end
	return C.dim
end
local GREEN = { 0.35, 0.82, 0.47 }
local BLUE = { 0.43, 0.63, 1 }

-- which group a slot is in (the filter over the lists): weapon | jewel | armor
local SLOT_GROUP = { [16] = "weapon", [17] = "weapon", [18] = "weapon", [2] = "jewel", [11] = "jewel", [12] = "jewel", [13] = "jewel", [14] = "jewel" }
function QL.GearSlotGroup(slot) return SLOT_GROUP[slot] or "armor" end
QL.GEAR_FILTERS = { { "all", "All" }, { "weapon", "Weapons" }, { "armor", "Armour" }, { "jewel", "Jewellery" } }
function QL.GearFilter()
	local f = QL.DB().gearFilter
	for _, e in ipairs(QL.GEAR_FILTERS) do if e[1] == f then return f end end
	return "all"
end
function QL.GearSlotShown(slot, filter)
	filter = filter or QL.GearFilter()
	return filter == "all" or slot == nil or QL.GearSlotGroup(slot) == filter
end

-- Pure: the average item level of what you wear and the average level it was made for. A two-hander
-- counts for the empty off hand too, as the game counts it; empty slots are left out.
--   -> avg item level, avg made-for level (or nil), items counted | nil when nothing is worn
function QL.GearAverage(gear)
	local sum, n, made, mn = 0, 0, 0, 0
	local function add(f)
		if f and f.ilvl then sum = sum + f.ilvl; n = n + 1 end
		local m = f and QL.GearMadeFor(f)
		if m then made = made + m; mn = mn + 1 end
	end
	for _, s in ipairs(QL.GEAR_SLOTS) do add(gear[s[1]]) end
	local main = gear[16]
	if main and main.loc == "INVTYPE_2HWEAPON" and not gear[17] then add(main) end
	if n == 0 then return nil end
	return sum / n, mn > 0 and made / mn or nil, n
end

-- The window's tabs (setting gearTab): the slots (default), the worn list, upgrades from quests, the
-- last auction house scan.
QL.GEAR_TABS = { { "slots", "Slots" }, { "equipped", "List" }, { "upgrades", "From quests" }, { "auction", "Auction house" } }
function QL.GearTab()
	local t = QL.DB().gearTab
	for _, e in ipairs(QL.GEAR_TABS) do if e[1] == t then return t end end
	return "slots"
end

-- the slots as the character window has them: left column, right column, the weapons under them
local SLOT_LEFT = { 1, 2, 3, 15, 5, 9, 10 }
local SLOT_RIGHT = { 6, 7, 8, 11, 12, 13, 14 }
local SLOT_WEAPONS = { 16, 17, 18 }

-- The stats of an item shown in the comparison: armour first (weapons: damage per second), then the
-- class's main stats in its order, then the rest. GetItemStats' keys; the client names them (_G[key]).
local STAT_ORDER = {
	HUNTER = { "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_STRENGTH_SHORT" },
	ROGUE = { "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_STRENGTH_SHORT" },
	WARRIOR = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_AGILITY_SHORT" },
	PALADIN = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" },
	SHAMAN = { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_SPIRIT_SHORT" },
	DRUID = { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_SPIRIT_SHORT" },
	PRIEST = { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_STAMINA_SHORT" },
	MAGE = { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_STAMINA_SHORT" },
	WARLOCK = { "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_SPIRIT_SHORT" },
}
local FIRST_STATS = { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", "RESISTANCE0_NAME" }

local function statsOf(item, link)
	local getStats = rawget(_G, "GetItemStats")
	if link and type(getStats) == "function" then
		local ok, res = pcall(getStats, link)
		if ok and type(res) == "table" then return res end
	end
	return QL.ItemStats and QL.ItemStats(item) or nil
end

local function statName(key)
	local v = rawget(_G, key)
	if type(v) == "string" and v ~= "" then return (v:gsub("%%s", ""):gsub("^%s+", "")) end
	return (key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower())
end

-- Pure: the rows of a comparison: { {key, name, from, to} } in the class's order, the keys either has.
function QL.GearStatRows(a, b, class)
	a, b = a or {}, b or {}
	local order, seen, out = {}, {}, {}
	local function add(k) if not seen[k] then seen[k] = true; order[#order + 1] = k end end
	for _, k in ipairs(FIRST_STATS) do add(k) end
	for _, k in ipairs(STAT_ORDER[class or ""] or {}) do add(k) end
	local rest = {}
	for k in pairs(a) do if not seen[k] then rest[#rest + 1] = k end end
	for k in pairs(b) do if not seen[k] and a[k] == nil then rest[#rest + 1] = k end end
	table.sort(rest)
	for _, k in ipairs(rest) do add(k) end
	for _, k in ipairs(order) do
		local x, y = tonumber(a[k]), tonumber(b[k])
		if (x and x ~= 0) or (y and y ~= 0) then out[#out + 1] = { key = k, name = statName(k), from = x, to = y } end
	end
	return out
end

-- Pure-ish: the quests worth showing in the window: logged ones and your zone's available ones,
-- at most planLevelAbove levels above you, with an upgrade. Cached per context table and gear.
local questUpCache = setmetatable({}, { __mode = "k" })
function QL.GearQuestUpgrades(ctx)
	ctx = ctx or QL.Context()
	local cached = questUpCache[ctx]
	if cached then return cached end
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
	questUpCache[ctx] = out
	return out
end
clearWindowCaches = function() questUpCache = setmetatable({}, { __mode = "k" }) end

-- Pure: the upgrade plan: quests (logged / to take) that renew slots, then the auction house's best
-- per slot the quests leave. -> { logQuests, takeQuests, questSlots, ahSlots, ahCost, bySlot }
-- bySlot[slot] = { {kind = "quest" | "auction", entry, gain}, ... } best first.
function QL.GearPlan(questUps, ahRows)
	local plan = { logQuests = 0, takeQuests = 0, questSlots = 0, ahSlots = 0, ahCost = 0, bySlot = {} }
	local logQ, takeQ, qSlots = {}, {}, {}
	for _, e in ipairs(questUps or {}) do
		local s = e.u.slot
		plan.bySlot[s] = plan.bySlot[s] or {}
		table.insert(plan.bySlot[s], { kind = "quest", entry = e, gain = e.u.gain or 0 })
		if e.inLog then logQ[e.quest] = true else takeQ[e.quest] = true end
		qSlots[s] = true
	end
	for _ in pairs(logQ) do plan.logQuests = plan.logQuests + 1 end
	for _ in pairs(takeQ) do plan.takeQuests = plan.takeQuests + 1 end
	for _ in pairs(qSlots) do plan.questSlots = plan.questSlots + 1 end
	local ahBest = {}
	for _, a in ipairs(ahRows or {}) do
		local s = a.slot
		plan.bySlot[s] = plan.bySlot[s] or {}
		table.insert(plan.bySlot[s], { kind = "auction", entry = a, gain = a.gain or 0 })
		if not qSlots[s] and a.afford ~= false and (not ahBest[s] or (a.gain or 0) > (ahBest[s].gain or 0)) then ahBest[s] = a end
	end
	for _, a in pairs(ahBest) do plan.ahSlots = plan.ahSlots + 1; plan.ahCost = plan.ahCost + (a.price or 0) end
	for _, list in pairs(plan.bySlot) do
		table.sort(list, function(a, b)
			if a.gain ~= b.gain then return a.gain > b.gain end
			return a.kind == "quest" and b.kind ~= "quest"
		end)
	end
	return plan
end

-- Building ---------------------------------------------------------------------------------------------

local function qualityColor(q) return QL.GEAR_QUALITY_COLORS[q or 1] or QL.GEAR_QUALITY_COLORS[1] end

-- an item's icon in a rounded box with a coloured edge (quality, or the slot's state)
local function iconBox(parent, size)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Frame", nil, parent)
	b:SetSize(size, size)
	b.face = T.RoundCard(b, { 0.06, 0.07, 0.1, 1 }, C.line, math.floor(size / 5))
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 3, -3); b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	return b
end

local function itemTooltip(owner, slot, item, link, extra)
	local gt = rawget(_G, "GameTooltip")
	if not (gt and gt.SetOwner) then return end
	gt:SetOwner(owner, "ANCHOR_RIGHT")
	local shown = false
	-- a worn item as the game has it (enchant, random suffix); else its link, else its id
	if slot and not item and gt.SetInventoryItem then shown = pcall(gt.SetInventoryItem, gt, "player", slot)
	elseif link and gt.SetHyperlink then shown = pcall(gt.SetHyperlink, gt, link)
	elseif item and gt.SetItemByID then shown = pcall(gt.SetItemByID, gt, item) end
	for _, line in ipairs(extra or {}) do gt:AddLine(line[1], line[2], line[3], line[4]) end
	gt:Show()
	local cmp = rawget(_G, "GameTooltip_ShowCompareItem")
	if not slot and type(cmp) == "function" then pcall(cmp, gt) end
	return shown
end

local function hideTooltips()
	local gt = rawget(_G, "GameTooltip")
	if gt and gt.Hide then gt:Hide() end
	for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
		local st = rawget(_G, n)
		if st and st.Hide then st:Hide() end
	end
	QL.Tip():Hide()
end

-- Shift: link in chat, Ctrl: try it on (the game's own modified clicks)
local function modifiedClick(link)
	if not (link and IsModifiedClick) then return false end
	if IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, link); return true end
	if IsModifiedClick("DRESSUP") and DressUpItemLink then pcall(DressUpItemLink, link); return true end
	return false
end

-- a slot button of the Slots tab
local function slotButton(parent, slot, side)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(side == "below" and 56 or 104, side == "below" and 54 or 40)
	b.slot = slot
	b.box = iconBox(b, 38)
	if side == "left" then b.box:SetPoint("LEFT", 0, 0)
	elseif side == "right" then b.box:SetPoint("RIGHT", 0, 0)
	else b.box:SetPoint("TOP", 0, 0) end
	b.pick = CreateFrame("Frame", nil, b)
	b.pick:SetPoint("TOPLEFT", b.box, "TOPLEFT", -3, 3); b.pick:SetPoint("BOTTOMRIGHT", b.box, "BOTTOMRIGHT", 3, -3)
	b.pick.face = T.RoundCard(b.pick, { 0, 0, 0, 0 }, C.accent, 10)
	b.pick:Hide()
	b.up = CreateFrame("Frame", nil, b)
	b.up:SetSize(16, 16)
	b.up:SetPoint("CENTER", b.box, "TOPRIGHT", -2, -2)
	b.up.face = T.RoundCard(b.up, { 0.11, 0.35, 0.2, 1 }, GREEN, 8)
	b.up.text = T.Text(b.up, 9, GREEN, nil, true)
	b.up.text:SetPoint("CENTER", 0, 1)
	b.up.text:SetText("▲")
	b.up:Hide()
	b.label = T.Text(b, 9, C.muted)
	if side == "left" then
		b.label:SetPoint("LEFT", b.box, "RIGHT", 6, 0); b.label:SetPoint("RIGHT", b, "RIGHT", 0, 0); b.label:SetJustifyH("LEFT")
	elseif side == "right" then
		b.label:SetPoint("RIGHT", b.box, "LEFT", -6, 0); b.label:SetPoint("LEFT", b, "LEFT", 0, 0); b.label:SetJustifyH("RIGHT")
	else
		b.label:SetPoint("TOP", b.box, "BOTTOM", 0, -3); b.label:SetJustifyH("CENTER")
	end
	b:SetScript("OnClick", function(self)
		if modifiedClick(self.link) then return end
		win.pickSlot = self.slot
		win.pickOption = nil
		pcall(QL.RefreshGearWindow)
	end)
	b:SetScript("OnEnter", function(self)
		if self.hasItem then itemTooltip(self, self.slot)
		else
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:AddLine(QL.GearSlotLabel(self.slot), 1, 1, 1); tip:AddLine(L("Nothing worn here."), 0.7, 0.7, 0.7); tip:Show()
		end
	end)
	b:SetScript("OnLeave", hideTooltips)
	return b
end

-- one item of the comparison: icon, name, what it is, a tag, and its stats
local function itemCard(parent)
	local T, C = QL.Theme, QL.Theme.C
	local c = CreateFrame("Button", nil, parent)
	c:SetHeight(176)
	c.face = T.RoundCard(c, C.cardHover, C.cardHover, 12)
	c.box = iconBox(c, 44)
	c.box:SetPoint("TOPLEFT", 12, -12)
	c.name = T.Text(c, 13, C.text, nil, true)
	c.name:SetPoint("TOPLEFT", 66, -14)
	c.name:SetPoint("RIGHT", c, "RIGHT", -12, 0)
	c.name:SetJustifyH("LEFT")
	c.sub = T.Text(c, 10, C.muted)
	c.sub:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -4)
	c.sub:SetPoint("RIGHT", c, "RIGHT", -12, 0)
	c.sub:SetJustifyH("LEFT")
	c.tag = T.Pill(c)
	c.tag:SetPoint("BOTTOMLEFT", c.box, "BOTTOMRIGHT", 10, -4)
	c.lines = {}
	c:SetScript("OnEnter", function(self)
		if self.slot then itemTooltip(self, self.slot) elseif self.item or self.link then itemTooltip(self, nil, self.item, self.link) end
	end)
	c:SetScript("OnLeave", hideTooltips)
	c:SetScript("OnClick", function(self) modifiedClick(self.link) end)
	return c
end

local function statLine(card, i)
	local T, C = QL.Theme, QL.Theme.C
	local l = card.lines[i]
	if l then return l end
	l = { name = T.Text(card, 11, C.muted), value = T.Text(card, 11, C.text, nil, true) }
	l.name:SetPoint("TOPLEFT", 14, -68 - (i - 1) * 18)
	l.value:SetPoint("TOPRIGHT", -14, -68 - (i - 1) * 18)
	l.value:SetJustifyH("RIGHT")
	card.lines[i] = l
	return l
end

-- a source row of the slot's detail: kind tag, title, where, an action button
local function sourceRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(52)
	r.face = T.RoundCard(r, C.cardHover, C.line, 10)
	r.kind = T.Pill(r)
	r.kind:SetPoint("LEFT", 12, 0)
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 112, -9)
	r.title:SetPoint("RIGHT", r, "RIGHT", -104, 0)
	r.title:SetJustifyH("LEFT")
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -104, 0)
	r.sub:SetJustifyH("LEFT")
	r.act = T.ModernButton(r, 84, 30)
	r.act:SetPoint("RIGHT", -10, 0)
	r:SetScript("OnClick", function(self)
		if modifiedClick(self.link) then return end
		win.pickOption = self.index
		pcall(QL.RefreshGearWindow)
	end)
	r:SetScript("OnEnter", function(self) itemTooltip(self, nil, self.item, self.link) end)
	r:SetScript("OnLeave", hideTooltips)
	return r
end

-- a row of the list tabs: icon (quality edge), name, line, a tag sized to its text, an optional line
local function listRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.card, 10)
	r.box = iconBox(r, 38)
	r.box:SetPoint("LEFT", 10, 0)
	r.name = T.Text(r, 12, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 60, -9)
	r.name:SetPoint("RIGHT", r, "RIGHT", -150, 0)
	r.name:SetJustifyH("LEFT")
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.sub:SetJustifyH("LEFT")
	r.extra = T.Text(r, 10, GREEN, nil, true)
	r.extra:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -4)
	r.extra:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.extra:SetJustifyH("LEFT")
	r.tag = T.Pill(r)
	r.tag:SetPoint("TOPRIGHT", -12, -10)
	if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	r:SetScript("OnEnter", function(self)
		self.face:SetFill(C.cardHover)
		if self.slot and self.worn then
			itemTooltip(self, self.slot)
		elseif self.item or self.link then
			local extra = {}
			if self.upgrade then
				extra[#extra + 1] = { " " }
				extra[#extra + 1] = { QL.UpgradeText(self.upgrade), 0.3, 0.85, 0.45 }
				if self.upgrade.from and self.upgrade.from.name then extra[#extra + 1] = { L("Replaces: %s"):format(self.upgrade.from.name), 0.75, 0.75, 0.75 } end
			end
			if self.questId then extra[#extra + 1] = { L("Click: point the arrow · Right-click: open the quest"), 0.24, 0.84, 0.78 } end
			if self.auction then extra[#extra + 1] = { L("Click: search for it at the auction house"), 0.43, 0.63, 1 } end
			itemTooltip(self, nil, self.item, self.link, extra)
		elseif self.tip then
			local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT"); tip:AddLine(self.tip, 1, 1, 1, true); tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self) self.face:SetFill(C.card); hideTooltips() end)
	-- a quest's reward: click points the arrow at the quest, right-click opens it; an auction: search for it;
	-- a worn item: its slot on the Slots tab
	r:SetScript("OnClick", function(self, button)
		if modifiedClick(self.link) then return end
		if self.questId then
			if button == "RightButton" then
				if QL.Open then QL.Open(self.questId) end
			elseif QL.SetArrowTarget then
				QL.SetArrowTarget(self.questId)
			end
		elseif self.auction then
			QL.GearSearchAuction(self.auction)
		elseif self.slot then
			win.pickSlot, win.pickOption = self.slot, nil
			QL.Set("gearTab", "slots")
			pcall(QL.RefreshGearWindow)
		end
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
	T.Color(h.line, C.line)
	return h
end

-- an auction row's search: only with the auction house open (addons cannot reach it otherwise)
function QL.GearSearchAuction(a)
	if not a then return end
	if QL.AuctionHouseOpen and QL.AuctionHouseOpen() then
		if QL.AuctionFind then QL.AuctionFind(a.name, a.itemKey) end
	else
		QL.Print(L("Open the auction house to search for %s."):format(a.name or "?"), "info")
	end
end

local function buildWindow()
	local T = QL.Theme
	local C = T.C
	local f = CreateFrame("Frame", "QuestLineageGear", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 30)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.docked, self.ahDocked = nil, nil end)
	f.face = T.RoundCard(f, C.bg, C.line, 16)
	local top = f:CreateTexture(nil, "ARTWORK")
	top:SetTexture(T.WHITE)
	top:SetPoint("TOPLEFT", 18, 0); top:SetPoint("TOPRIGHT", -18, 0)
	top:SetHeight(3)
	T.Color(top, C.accent)
	if T.Glow then T.Glow(f, C.accent) end
	f.kicker = T.Pill(f)
	f.kicker:SetPoint("TOPLEFT", 16, -16)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -8, -8)
	-- the head: your gear's level on one scale, the count line, the upgrade plan
	local head = CreateFrame("Frame", nil, f)
	head:SetPoint("TOPLEFT", 14, -HEAD_Y); head:SetPoint("TOPRIGHT", -14, -HEAD_Y)
	head:SetHeight(HEAD_H)
	head.face = T.RoundCard(head, C.card, C.card, 14)
	f.head = head
	f.title = T.Text(head, 20, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", 18, -14)
	f.behind = T.Pill(head)
	f.behind:SetPoint("LEFT", f.title, "RIGHT", 12, 0)
	f.barTrack = head:CreateTexture(nil, "ARTWORK")
	f.barTrack:SetTexture(T.WHITE)
	f.barTrack:SetPoint("TOPLEFT", 18, -50)
	f.barTrack:SetSize(330, 6)
	f.barTrack:SetVertexColor(C.track[1], C.track[2], C.track[3], 1)
	f.barFill = head:CreateTexture(nil, "ARTWORK", nil, 2)
	f.barFill:SetTexture(T.WHITE)
	f.barFill:SetPoint("LEFT", f.barTrack, "LEFT", 0, 0)
	f.barFill:SetHeight(6)
	f.barEnd = head:CreateTexture(nil, "ARTWORK", nil, 3)
	f.barEnd:SetTexture(T.WHITE)
	f.barEnd:SetSize(2, 14)
	f.barEnd:SetPoint("CENTER", f.barTrack, "RIGHT", 0, 0)
	f.barEnd:SetVertexColor(C.text[1], C.text[2], C.text[3], 1)
	f.counts = T.Text(head, 10, C.muted)
	f.counts:SetPoint("TOPLEFT", f.barTrack, "BOTTOMLEFT", 0, -8)
	f.counts:SetWidth(360)
	f.counts:SetJustifyH("LEFT")
	local plan = CreateFrame("Frame", nil, head)
	plan:SetPoint("TOPLEFT", head, "TOPLEFT", 380, -10)
	plan:SetPoint("BOTTOMRIGHT", -10, 10)
	plan.face = T.RoundCard(plan, { 0.16, 0.13, 0.24, 1 }, { 0.16, 0.13, 0.24, 1 }, 10)
	plan.head = T.Text(plan, 9, { 0.71, 0.63, 1, 1 }, nil, true)
	plan.head:SetPoint("TOPLEFT", 12, -10)
	plan.line1 = T.Text(plan, 11, C.text)
	plan.line1:SetPoint("TOPLEFT", plan.head, "BOTTOMLEFT", 0, -6)
	plan.line1:SetPoint("RIGHT", plan, "RIGHT", -10, 0)
	plan.line1:SetJustifyH("LEFT")
	plan.line2 = T.Text(plan, 10, C.muted)
	plan.line2:SetPoint("TOPLEFT", plan.line1, "BOTTOMLEFT", 0, -5)
	plan.line2:SetPoint("RIGHT", plan, "RIGHT", -10, 0)
	plan.line2:SetJustifyH("LEFT")
	if plan.line2.SetWordWrap then plan.line2:SetWordWrap(true) end
	f.plan = plan

	-- the Slots tab: the slots on the left, the picked slot on the right
	local slots = CreateFrame("Frame", nil, f)
	slots:SetPoint("TOPLEFT", 14, -BODY_Y); slots:SetPoint("BOTTOMLEFT", 14, FOOT_H + 8)
	slots:SetWidth(SLOT_PANEL_W)
	slots.face = T.RoundCard(slots, C.card, C.card, 14)
	slots.head = T.Text(slots, 9, C.accent, nil, true)
	slots.head:SetPoint("TOPLEFT", 14, -12)
	f.slotPanel = slots
	f.slotButtons = {}
	f.legend = T.Text(slots, 9, C.dim)
	f.legend:SetPoint("TOPLEFT", 14, -28)
	f.legend:SetPoint("RIGHT", slots, "RIGHT", -10, 0)
	f.legend:SetJustifyH("LEFT")
	for i, s in ipairs(SLOT_LEFT) do
		local b = slotButton(slots, s, "left"); b:SetPoint("TOPLEFT", 14, -46 - (i - 1) * 48); f.slotButtons[s] = b
	end
	for i, s in ipairs(SLOT_RIGHT) do
		local b = slotButton(slots, s, "right"); b:SetPoint("TOPRIGHT", -14, -46 - (i - 1) * 48); f.slotButtons[s] = b
	end
	for i, s in ipairs(SLOT_WEAPONS) do
		local b = slotButton(slots, s, "below"); b:SetPoint("BOTTOMLEFT", 26 + (i - 1) * 62, 8); f.slotButtons[s] = b
	end

	local detail = CreateFrame("Frame", nil, f)
	detail:SetPoint("TOPLEFT", slots, "TOPRIGHT", 10, 0)
	detail:SetPoint("BOTTOMRIGHT", -14, FOOT_H + 8)
	detail.face = T.RoundCard(detail, C.card, C.card, 14)
	detail.head = T.Text(detail, 10, C.accent, nil, true)
	detail.head:SetPoint("TOPLEFT", 16, -14)
	detail.state = T.Pill(detail)
	detail.state:SetPoint("TOPRIGHT", -14, -10)
	local cw = math.floor((W - 14 - SLOT_PANEL_W - 10 - 14 - 32 - 26) / 2)
	detail.from = itemCard(detail)
	detail.from:SetPoint("TOPLEFT", 16, -40); detail.from:SetWidth(cw)
	detail.to = itemCard(detail)
	detail.to:SetPoint("TOPRIGHT", -16, -40); detail.to:SetWidth(cw)
	detail.arrow = T.Text(detail, 16, C.accent, nil, true)
	detail.arrow:SetPoint("CENTER", detail, "TOPLEFT", 16 + cw + 13, -128)
	detail.arrow:SetText("›")
	detail.srcHead = T.Text(detail, 10, C.accent, nil, true)
	detail.srcHead:SetPoint("TOPLEFT", 16, -230)
	detail.sources = {}
	detail.empty = T.Text(detail, 12, C.muted)
	detail.empty:SetPoint("TOPLEFT", 16, -254)
	detail.empty:SetPoint("RIGHT", detail, "RIGHT", -16, 0)
	detail.empty:SetJustifyH("LEFT")
	if detail.empty.SetWordWrap then detail.empty:SetWordWrap(true) end
	f.detail = detail

	-- the list tabs: filters and a scrolling list over the whole width
	local list = CreateFrame("Frame", nil, f)
	list:SetPoint("TOPLEFT", 14, -BODY_Y); list:SetPoint("BOTTOMRIGHT", -14, FOOT_H + 8)
	f.listPanel = list
	f.filters = {}
	local fx = 0
	for i, e in ipairs(QL.GEAR_FILTERS) do
		local b = T.ModernButton(list, 96, 28)
		b:SetPoint("TOPLEFT", fx, 0)
		fx = fx + 102
		b.key = e[1]
		b:SetScript("OnClick", function(self)
			QL.Set("gearFilter", self.key)
			if win.scroll.SetVerticalScroll then pcall(win.scroll.SetVerticalScroll, win.scroll, 0) end
			pcall(QL.RefreshGearWindow)
		end)
		f.filters[i] = b
	end
	-- the Auction house tab's scan bar under the filters: the scan button (only at the auction house),
	-- how far a running scan is, the budget and that QuestLineage never buys
	local sb = CreateFrame("Frame", "QuestLineageGearScanBar", list)
	sb:SetPoint("TOPLEFT", 0, -36); sb:SetPoint("TOPRIGHT", 0, -36)
	sb:SetHeight(SCAN_H)
	sb.button = T.ModernButton(sb, 170, 30, true)
	sb.button:SetPoint("TOPLEFT", 0, -4)
	sb.button:SetScript("OnClick", function()
		local st = QL.AuctionScanState and QL.AuctionScanState()
		if st and st.running then
			if QL.FinishAuctionScan then QL.FinishAuctionScan(L("Scan stopped.")) end
		elseif QL.StartAuctionScan then
			QL.StartAuctionScan()
		end
		pcall(QL.RefreshGearWindow)
	end)
	sb.status = T.Text(sb, 11, C.text)
	sb.status:SetPoint("TOPLEFT", sb.button, "TOPRIGHT", 12, -2)
	sb.status:SetPoint("RIGHT", sb, "RIGHT", 0, 0)
	sb.status:SetJustifyH("LEFT")
	sb.bar = T.Bar(sb, 3)
	sb.bar:SetPoint("TOPLEFT", sb.button, "BOTTOMRIGHT", 12, 12)
	sb.bar:SetPoint("RIGHT", sb, "RIGHT", 0, 0)
	sb.note = T.Text(sb, 10, C.dim)
	sb.note:SetPoint("TOPLEFT", sb.button, "BOTTOMLEFT", 0, -6)
	sb.note:SetPoint("RIGHT", sb, "RIGHT", 0, 0)
	sb.note:SetJustifyH("LEFT")
	if sb.note.SetWordWrap then sb.note:SetWordWrap(true) end
	f.scanBar = sb
	f.scroll = T.Scroll(list)
	f.scroll:SetPoint("TOPLEFT", 0, -38)
	f.scroll:SetPoint("BOTTOMRIGHT", 0, 0)
	f.rows, f.heads = {}, {}

	-- the footer: the tabs, the note, Settings
	local line = f:CreateTexture(nil, "BORDER")
	line:SetTexture(T.WHITE)
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT", 18, FOOT_H); line:SetPoint("BOTTOMRIGHT", -18, FOOT_H)
	T.Color(line, C.line)
	f.tiles = {}
	for i, e in ipairs(QL.GEAR_TABS) do
		local b = T.ModernButton(f, 124, 34)
		b:SetPoint("BOTTOMLEFT", 14 + (i - 1) * 130, 12)
		b.key = e[1]
		b:SetScript("OnClick", function(self)
			QL.Set("gearTab", self.key)
			if win.scroll.SetVerticalScroll then pcall(win.scroll.SetVerticalScroll, win.scroll, 0) end
			pcall(QL.RefreshGearWindow)
		end)
		f.tiles[i] = b
	end
	f.note = T.Text(f, 9, C.dim)
	f.note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14 + 4 * 130 + 8, 12)
	f.note:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -58, FOOT_H - 8)
	f.note:SetJustifyH("LEFT")
	f.note:SetJustifyV("MIDDLE")
	if f.note.SetWordWrap then f.note:SetWordWrap(true) end
	f.settings = T.ModernButton(f, 36, 36)
	f.settings:SetPoint("BOTTOMRIGHT", -14, 12)
	f.settings.glyph = f.settings:CreateTexture(nil, "OVERLAY")
	f.settings.glyph:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\gear")
	f.settings.glyph:SetSize(16, 16)
	f.settings.glyph:SetPoint("CENTER")
	f.settings.glyph:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
	f.settings.label:Hide()
	f.settings:SetScript("OnClick", function()
		f:Hide()
		if QL.OpenOptions then QL.OpenOptions("gear") end
	end)
	f.settings:HookScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_TOP"); tip:AddLine(L("Settings"), 1, 1, 1); tip:Show()
	end)
	f.settings:HookScript("OnLeave", function() QL.Tip():Hide() end)
	-- closed by hand (Escape, the x, Settings): no longer docked, so a later /ql gear opens it on its own
	f:HookScript("OnHide", function(self)
		hideTooltips()
		if (self.docked or self.ahDocked) and not self.closingWithCharacter then
			if self.ahDocked and self.ahPrevTab then QL.DB().gearTab = self.ahPrevTab end
			self.docked, self.ahDocked, self.ahPrevTab = nil, nil, nil
			self:ClearAllPoints()
			self:SetPoint("CENTER", 0, 30)
		end
	end)
	-- while it shows: what is worn is compared with what was drawn every second, so a changed item is
	-- never left on the slots (the game's equipment event alone was missed in game)
	f:HookScript("OnUpdate", function(self, elapsed)
		self.sigTick = (self.sigTick or 0) + (elapsed or 0)
		if self.sigTick < 1 then return end
		self.sigTick = 0
		if self.drawnSig and wornSignature() ~= self.drawnSig then changed() end
	end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageGear") end
	return f
end

-- Drawing ----------------------------------------------------------------------------------------------

local function stateText(age)
	return age == "old" and L("Old") or age == "aging" and L("Getting old") or age == "ok" and L("Fine") or age == "empty" and L("Empty") or L("Waiting for item data")
end

-- the slot's options: quest rewards and auction rows, best first (QL.GearPlan's bySlot)
local function optionText(o)
	if o.kind == "quest" then
		local e = o.entry
		return (e.u.to.name or "?"), (e.inLog and L("In your log") or L("To take nearby")) .. "  ·  " .. QL.QuestTitle(e.quest)
			.. (QL.DistanceText and QL.DistanceText(e.quest) and ("  ·  " .. QL.DistanceText(e.quest)) or "")
	end
	local a = o.entry
	return (a.name or "?") .. "  ·  " .. (QL.MoneyText and QL.MoneyText(a.price) or tostring(a.price)),
		(a.afford == false and L("Not enough money") or L("Auction house")) .. (win.ahAgo and ("  ·  " .. L("scanned %s"):format(win.ahAgo)) or "")
end

local function fillItemCard(c, facts, slot, item, link, tagText, tagCol, compareTo, class)
	local T, C = QL.Theme, QL.Theme.C
	c.slot, c.item, c.link = slot, item, link
	for _, l in ipairs(c.lines) do l.name:Hide(); l.value:Hide() end
	if not facts then
		c.box.icon:SetTexture(QUESTION)
		c.box.face:SetLine(C.line)
		c.name:SetText(T.Hex(C.dim) .. L("Nothing worn here.") .. "|r")
		c.sub:SetText("")
		c.tag:Hide()
		return
	end
	local q = qualityColor(facts.quality)
	c.box.icon:SetTexture(facts.icon or QUESTION)
	c.box.face:SetLine({ q[1], q[2], q[3], 1 })
	c.name:SetText(T.Hex(q) .. (facts.name or "?") .. "|r")
	local made = QL.GearMadeFor(facts)
	local bits = {}
	local kind = QL.LootItemKind and QL.LootItemKind(facts)
	if kind and kind ~= "" then bits[#bits + 1] = kind end
	if facts.ilvl then bits[#bits + 1] = L("iL %d"):format(facts.ilvl) end
	if made then bits[#bits + 1] = L("for Lv %d"):format(made) end
	-- what its stats are worth to your class (QL.STAT_WEIGHTS: an estimate)
	local own = statsOf(item, link)
	local value = own and QL.StatValue(own, class, facts)
	if value and value > 0 then bits[#bits + 1] = L("class value %d"):format(math.floor(value + 0.5)) end
	c.sub:SetText(table.concat(bits, "  ·  "))
	c.classValue = value
	if tagText then c.tag:SetText(tagText, tagCol); c.tag:Show() else c.tag:Hide() end
	-- the stats, against the other card's when there is one
	local mine = own or {}
	local other = compareTo or {}
	local rows = QL.GearStatRows(compareTo and other or mine, mine, class)
	local n = 0
	for _, r in ipairs(rows) do
		if n >= 5 then break end
		local v = r.to
		if v and v ~= 0 then
			n = n + 1
			local l = statLine(c, n)
			l.name:SetText(r.name)
			local text = tostring(math.floor(v + 0.5))
			if compareTo then
				local d = (r.to or 0) - (r.from or 0)
				if r.from == nil then text = T.Hex(GREEN) .. text .. "  " .. L("new") .. "|r"
				elseif d > 0 then text = T.Hex(GREEN) .. text .. "  ▲ +" .. math.floor(d + 0.5) .. "|r"
				elseif d < 0 then text = T.Hex(C.danger) .. text .. "  ▼ " .. math.floor(d + 0.5) .. "|r" end
			end
			l.value:SetText(text)
			l.name:Show(); l.value:Show()
		end
	end
	-- stats the new item lacks (they are lost)
	if compareTo then
		for _, r in ipairs(rows) do
			if n >= 5 then break end
			if (not r.to or r.to == 0) and r.from and r.from ~= 0 then
				n = n + 1
				local l = statLine(c, n)
				l.name:SetText(r.name)
				l.value:SetText(T.Hex(C.danger) .. "—  ▼ -" .. math.floor(r.from + 0.5) .. "|r")
				l.name:Show(); l.value:Show()
			end
		end
	end
	if n == 0 then
		local l = statLine(c, 1)
		l.name:SetText(T.Hex(C.dim) .. L("Stats not known yet") .. "|r")
		l.value:SetText("")
		l.name:Show(); l.value:Show()
	end
end

local function drawSlots(gear, level, oldAt, plan, class)
	local T, C = QL.Theme, QL.Theme.C
	local twoHand = gear[16] and gear[16].loc == "INVTYPE_2HWEAPON"
	win.slotPanel.head:SetText(L("SLOTS"))
	win.legend:SetText(T.Hex(C.danger) .. "● |r" .. L("Old") .. "  " .. T.Hex(ageColor(C, "aging")) .. "● |r" .. L("Getting old") .. "  "
		.. T.Hex(ageColor(C, "ok")) .. "● |r" .. L("Fine") .. "  " .. T.Hex(GREEN) .. "▲|r")
	-- the picked slot: the one asked for, else the oldest with an upgrade, else the oldest
	local pick = win.pickSlot
	if not pick or not win.slotButtons[pick] then
		local best, bestScore
		for _, sl in ipairs(QL.GEAR_SLOTS) do
			local s, f = sl[1], gear[sl[1]]
			if not (s == 17 and twoHand) then
				local _, behind = QL.GearAge(f, level, oldAt)
				local score = (plan.bySlot[s] and 1000 or 0) + (behind or (f and 0 or 50))
				if not bestScore or score > bestScore then best, bestScore = s, score end
			end
		end
		pick = best or 16
		win.pickSlot = pick
	end
	for s, b in pairs(win.slotButtons) do
		local f = gear[s]
		local hidden = s == 17 and twoHand
		local age = f and QL.GearAge(f, level, oldAt) or "empty"
		local col = ageColor(C, age)
		b.box.icon:SetTexture(f and (f.icon or QUESTION) or nil)
		b.box.icon:SetShown(f ~= nil)
		b.box.face:SetLine({ col[1], col[2], col[3], 1 })
		b.hasItem, b.link = f ~= nil, nil
		if f then
			local getLink = rawget(_G, "GetInventoryItemLink")
			if type(getLink) == "function" then local ok, lk = pcall(getLink, "player", s); if ok then b.link = lk end end
		end
		b.up:SetShown(plan.bySlot[s] ~= nil)
		b.pick:SetShown(s == pick)
		b.label:SetText(QL.GearSlotLabel(s))
		b:SetAlpha(hidden and 0.35 or 1)
		b.age = age
	end
	-- the picked slot's detail
	local d = win.detail
	local f = gear[pick]
	local age, behind = QL.GearAge(f, level, oldAt)
	if not f then age = "empty" end
	d.head:SetText(QL.GearSlotLabel(pick):upper())
	local sc = ageColor(C, age)
	d.state:SetText(stateText(age) .. ((behind and behind > 0) and ("  ·  " .. L("%d levels behind"):format(behind)) or ""), sc)
	local options = plan.bySlot[pick] or {}
	local pickIdx = win.pickOption or 1
	if pickIdx > #options then pickIdx = 1 end
	local o = options[pickIdx]
	local oFacts, oItem, oLink
	if o then
		if o.kind == "quest" then oFacts, oItem = o.entry.u.to, o.entry.u.item
		else oFacts, oItem, oLink = o.entry.to, o.entry.itemId, o.entry.link end
	end
	local wornLink
	if f then
		local getLink = rawget(_G, "GetInventoryItemLink")
		if type(getLink) == "function" then local ok, lk = pcall(getLink, "player", pick); if ok then wornLink = lk end end
	end
	local wornStats = f and statsOf(f.item, wornLink) or nil
	fillItemCard(d.from, f, f and pick or nil, f and f.item, wornLink, L("WORN"), C.muted, nil, class)
	d.from.slot = f and pick or nil
	if o then
		fillItemCard(d.to, oFacts, nil, oItem, oLink, pickIdx == 1 and L("BEST OPTION") or L("OPTION %d"):format(pickIdx), GREEN, wornStats or {}, class)
		d.to:Show(); d.arrow:Show()
	else
		d.to:Hide(); d.arrow:Hide()
	end
	d.srcHead:SetText(L("WHERE TO GET IT") .. "  ·  " .. L("for this slot"))
	for _, r in ipairs(d.sources) do r:Hide() end
	d.empty:SetShown(#options == 0)
	if #options == 0 then
		d.empty:SetText(L("No known upgrade for this slot: none of your quests here rewards a better one, and the last auction house scan had none. Scan at the auction house, or look again after new quests."))
	end
	for i, opt in ipairs(options) do
		if i > 3 then break end
		local r = d.sources[i]
		if not r then r = sourceRow(d); d.sources[i] = r end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 16, -250 - (i - 1) * 58)
		r:SetPoint("RIGHT", d, "RIGHT", -16, 0)
		r.index = i
		local title, sub = optionText(opt)
		r.title:SetText(title)
		r.sub:SetText(sub)
		r.face:SetLine(i == pickIdx and C.accent or C.line)
		if opt.kind == "quest" then
			r.kind:SetText(L("QUEST"), GREEN)
			r.item, r.link = opt.entry.u.item, nil
			r.act:SetLabel(L("Go"))
			r.act:SetScript("OnClick", function() if QL.SetArrowTarget then QL.SetArrowTarget(opt.entry.quest) end end)
		else
			r.kind:SetText(L("AUCTION"), BLUE)
			r.item, r.link = opt.entry.itemId, opt.entry.link
			r.act:SetLabel(L("Search"))
			r.act:SetScript("OnClick", function() QL.GearSearchAuction(opt.entry) end)
		end
		r:Show()
	end
	QL.gearWindowPick = { slot = pick, options = #options, age = age }
end

-- The Auction house tab's scan bar: the button (at the auction house only), the progress, the budget.
local function drawScanBar(show)
	local T, C = QL.Theme, QL.Theme.C
	local sb = win.scanBar
	sb:SetShown(show)
	win.scroll:ClearAllPoints()
	win.scroll:SetPoint("TOPLEFT", 0, show and -(38 + SCAN_H) or -38)
	win.scroll:SetPoint("BOTTOMRIGHT", 0, 0)
	if not show then return end
	local open = QL.AuctionHouseOpen and QL.AuctionHouseOpen()
	local st = QL.AuctionScanState and QL.AuctionScanState() or { running = false }
	sb.button:SetLabel(st.running and L("Stop scan") or L("Scan for upgrades"))
	sb.button:SetEnabled(open and true or false)
	sb.button:SetAlpha(open and 1 or 0.45)
	if st.running then
		sb.status:SetText(L("Scanning… page %d of %s · %d items read"):format(st.page, st.pages > 0 and tostring(st.pages) or "?", st.read))
		sb.bar:SetValue(st.pages > 0 and math.min(1, st.page / st.pages) or 0)
		sb.bar:Show()
	else
		sb.status:SetText(open and L("Weapons and armour around your level that beat what you wear.")
			or (T.Hex(C.muted) .. L("Open the auction house to scan.") .. "|r"))
		sb.bar:SetValue(0)
		sb.bar:Hide()
	end
	sb.note:SetText(L("Budget: %d%% of your money"):format(tonumber(QL.DB().ahBudget) or 50) .. "  ·  "
		.. L("QuestLineage never buys: a click finds the item, you buy it."))
	win.scanShown = { running = st.running, open = open and true or false, label = sb.button.label:GetText() }
end

local function drawList(tab, gear, level, oldAt, filter, allUps, ahRows, ahData)
	local T, C = QL.Theme, QL.Theme.C
	drawScanBar(tab == "auction")
	for _, r in ipairs(win.rows) do r:Hide() end
	for _, h in ipairs(win.heads) do h:Hide() end
	local y, ri, hi = 0, 0, 0
	local width = W - 28 - 10
	local function heading(text)
		hi = hi + 1
		local h = win.heads[hi]
		if not h then h = newHeading(win.scroll.child); win.heads[hi] = h end
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetWidth(width)
		h.text:SetText(text)
		h:Show()
		y = y + 28
	end
	local function row(tall)
		ri = ri + 1
		local r = win.rows[ri]
		if not r then r = listRow(win.scroll.child); win.rows[ri] = r end
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetWidth(width)
		r.item, r.link, r.questId, r.auction, r.slot, r.worn, r.tip, r.upgrade = nil, nil, nil, nil, nil, nil, nil, nil
		r:SetHeight(tall and (ROW_H + 16) or ROW_H)
		r.extra:SetText("")
		r:SetAlpha(1)
		r:Show()
		y = y + (tall and (ROW_H + 16) or ROW_H) + 8
		return r
	end
	local function fillItem(r, facts, sub, tagText, tagCol)
		local q = qualityColor(facts and facts.quality)
		r.box.icon:SetTexture(facts and facts.icon or QUESTION)
		r.box.face:SetLine({ q[1], q[2], q[3], 1 })
		r.name:SetText(facts and (T.Hex(q) .. (facts.name or "?") .. "|r") or "")
		r.sub:SetText(sub or "")
		r.tag:SetText(tagText or "", tagCol or C.muted)
		r.tag:SetShown(tagText ~= nil)
	end
	local function nothing(text, sub)
		local r = row()
		fillItem(r, nil, sub)
		r.name:SetText(T.Hex(C.muted) .. text .. "|r")
		r.box.icon:SetTexture(QUESTION)
		r:SetAlpha(0.85)
	end
	local function gainTag(u)
		if not u.from then return "▲ " .. L("Empty slot") end
		local a, b = QL.GearMadeFor(u.from), QL.GearMadeFor(u.to)
		if a and b and b > a then return ("▲ +%d %s"):format(b - a, L("Lv")) end
		return "▲"
	end
	local plan = win.plan.data
	if tab == "upgrades" then
		local inLog, toTake = {}, {}
		for _, e in ipairs(allUps) do
			if QL.GearSlotShown(e.u.slot, filter) then
				if e.inLog then inLog[#inLog + 1] = e else toTake[#toTake + 1] = e end
			end
		end
		local function list(rows)
			for i, e in ipairs(rows) do
				if i > 25 then break end
				local r = row()
				local u = e.u
				r.item, r.questId, r.upgrade = u.item, e.quest, u
				fillItem(r, u.to, QL.UpgradeText(u) .. "  ·  " .. QL.QuestTitle(e.quest), gainTag(u), GREEN)
			end
		end
		if #inLog + #toTake == 0 then
			if #allUps == 0 then
				nothing(L("No better rewards nearby"), L("Quests in your log and your zone's quests were checked."))
			else
				nothing(L("Nothing in this group"), L("Other slots have upgrades: pick All."))
			end
		else
			if #inLog > 0 then heading(L("IN YOUR LOG") .. "  ·  " .. #inLog); list(inLog); y = y + 4 end
			if #toTake > 0 then heading(L("TO TAKE NEARBY") .. "  ·  " .. #toTake); list(toTake) end
		end
	elseif tab == "auction" then
		if not ahData then
			nothing(L("Not scanned yet"), L("At the auction house, \"Scan for upgrades\" above lists what beats your gear."))
		else
			heading(L("LAST SCAN") .. "  ·  " .. L("scanned %s"):format(win.ahAgo or "?"))
			local shown = 0
			for _, a in ipairs(ahRows) do
				if shown >= 30 then break end
				if QL.GearSlotShown(a.slot, filter) then
					shown = shown + 1
					local r = row()
					r.item, r.link, r.upgrade, r.auction = a.itemId, a.link, a, a
					local price = QL.MoneyText and QL.MoneyText(a.price) or tostring(a.price)
					local col = a.afford == false and C.danger or (a.inBudget ~= false and GREEN or C.muted)
					fillItem(r, a.to or { name = a.name, icon = a.icon, quality = a.quality },
						QL.UpgradeText(a) .. "  ·  " .. gainTag(a) .. (a.afford == false and ("  ·  " .. T.Hex(C.danger) .. L("Not enough money") .. "|r") or ""),
						price, col)
					r:SetAlpha((a.afford ~= false and a.inBudget ~= false) and 1 or 0.75)
				end
			end
			if shown == 0 then
				if #ahRows == 0 then
					nothing(L("No upgrades in the last scan"), L("Prices and auctions change: scan again with the button above."))
				else
					nothing(L("Nothing in this group"), L("Other slots have upgrades: pick All."))
				end
			end
		end
	else
		-- the worn items, slot by slot, with the best known replacement under each old one
		local listed = 0
		local twoHand = gear[16] and gear[16].loc == "INVTYPE_2HWEAPON"
		for _, sl in ipairs(QL.GEAR_SLOTS) do
			local slot = sl[1]
			local f = gear[slot]
			if (f or not (slot == 17 and twoHand)) and QL.GearSlotShown(slot, filter) then
				listed = listed + 1
				local age, behind = QL.GearAge(f, level, oldAt)
				if not f then age = "empty" end
				local best = plan and plan.bySlot[slot] and plan.bySlot[slot][1]
				local r = row(best ~= nil and age ~= "ok")
				r.slot = slot
				if f then
					r.worn, r.item = true, f.item
					local made = QL.GearMadeFor(f)
					fillItem(r, f, QL.GearSlotLabel(slot) .. "  ·  " .. (made and (L("Lv") .. " " .. made) or "?")
						.. ((behind and behind > 0) and ("  ·  " .. L("%d levels behind"):format(behind)) or ""), stateText(age), ageColor(C, age))
				else
					fillItem(r, nil, QL.GearSlotLabel(slot), stateText("empty"), C.dim)
					r.name:SetText(T.Hex(C.muted) .. L("Empty") .. "|r")
					r.box.icon:SetTexture(QUESTION)
					r:SetAlpha(0.8)
				end
				if best and age ~= "ok" then
					local title = optionText(best)
					r.extra:SetText("↑ " .. (best.kind == "quest" and L("Quest") or L("Auction house")) .. ": " .. title)
					r.extra:SetTextColor(best.kind == "quest" and GREEN[1] or BLUE[1], best.kind == "quest" and GREEN[2] or BLUE[2], best.kind == "quest" and GREEN[3] or BLUE[3], 1)
				end
			end
		end
		if listed == 0 then nothing(L("Nothing in this group")) end
	end
	win.scroll:SetContentHeight(y + 8)
end

function QL.RefreshGearWindow()
	if not win or not win:IsShown() then return end
	local T = QL.Theme
	local C = T.C
	local ctx = QL.Context()
	local level = playerLevel(ctx) or 0
	local oldAt = tonumber(QL.DB().gearOld) or 10
	local gear = QL.EquippedGear()
	win.drawnSig = wornSignature()
	local class = classFile()
	local tab = QL.GearTab()
	local filter = QL.GearFilter()

	-- what is known: quest rewards and the last auction scan, put together per slot
	local allUps = QL.GearQuestUpgrades(ctx)
	local ahRows, ahData = nil, nil
	if QL.AuctionResults then ahRows, ahData = QL.AuctionResults() end
	ahRows = ahRows or {}
	win.ahAgo = ahData and QL.AgoText and QL.AgoText((time and time() or 0) - (ahData.time or 0)) or nil
	local plan = QL.GearPlan(allUps, ahRows)
	win.plan.data = plan

	-- the worn gear, counted once for everything that shows a number
	local counts = { ok = 0, aging = 0, old = 0, empty = 0, unknown = 0 }
	local twoHand = gear[16] and gear[16].loc == "INVTYPE_2HWEAPON"
	for _, sl in ipairs(QL.GEAR_SLOTS) do
		local f = gear[sl[1]]
		if f then
			local age = QL.GearAge(f, level, oldAt)
			counts[age] = (counts[age] or 0) + 1
		elseif not (sl[1] == 17 and twoHand) then
			counts.empty = counts.empty + 1
		end
	end
	local worn = counts.ok + counts.aging + counts.old + counts.unknown

	-- head: one scale (the level your gear is made for, against yours)
	local className
	if UnitClass then local ok, n = pcall(UnitClass, "player"); if ok and type(n) == "string" then className = n end end
	win.kicker:SetText(L("EQUIPMENT") .. "  ·  " .. L("LEVEL %d"):format(level) .. (className and ("  ·  " .. className:upper()) or ""), C.accent)
	local avg, made = QL.GearAverage(gear)
	win.gearAverage = avg
	if made then
		local m = math.floor(made + 0.5)
		local age = QL.GearAge({ req = m }, level, oldAt)
		local col = ageColor(C, age)
		win.title:SetText(L("Your gear ≈ Lv %d"):format(m))
		local behind = math.max(0, level - m)
		win.behind:SetText(L("you Lv %d"):format(level) .. "  ·  " .. (behind > 0 and L("%d behind"):format(behind) or L("level with you")), col)
		win.behind:Show()
		local frac = level > 0 and math.max(0.02, math.min(1, m / level)) or 0
		win.barFill:SetWidth(math.max(1, 330 * frac))
		win.barFill:SetVertexColor(col[1], col[2], col[3], 1)
		win.barFill:Show()
	else
		win.title:SetText(L("Your gear"))
		win.behind:Hide()
		win.barFill:Hide()
	end
	local bits = { L("%d items"):format(worn) }
	if counts.old > 0 then bits[#bits + 1] = T.Hex(C.danger) .. L("%d old"):format(counts.old) .. "|r" end
	if counts.aging > 0 then bits[#bits + 1] = T.Hex(ageColor(C, "aging")) .. L("%d getting old"):format(counts.aging) .. "|r" end
	if counts.ok > 0 then bits[#bits + 1] = L("%d fine"):format(counts.ok) end
	if counts.unknown > 0 then bits[#bits + 1] = L("%d waiting for data"):format(counts.unknown) end
	if avg then bits[#bits + 1] = L("avg. iL %d"):format(math.floor(avg + 0.5)) end
	win.counts:SetText(table.concat(bits, "  ·  "))
	-- the upgrade plan
	local p = win.plan
	p.head:SetText(L("UPGRADE PLAN"))
	local quests = plan.logQuests + plan.takeQuests
	if quests > 0 then
		p.line1:SetText(L("%d quests in your log + %d nearby → %d slots renewed"):format(plan.logQuests, plan.takeQuests, plan.questSlots))
	else
		p.line1:SetText(L("No quest here rewards an upgrade"))
	end
	if ahData then
		if plan.ahSlots > 0 then
			local money = GetMoney and tonumber(GetMoney()) or nil
			p.line2:SetText(L("Auction house: %d more slots for %s"):format(plan.ahSlots, QL.MoneyText and QL.MoneyText(plan.ahCost) or tostring(plan.ahCost))
				.. (money and ("  ·  " .. L("you have %s"):format(QL.MoneyText and QL.MoneyText(money) or tostring(money))) or ""))
		else
			p.line2:SetText(L("Auction house: nothing more in the last scan (%s)"):format(win.ahAgo or "?"))
		end
	else
		p.line2:SetText(L("Auction house: not scanned yet (open it and press Scan for upgrades)"))
	end

	-- the tabs
	local tabCount = { slots = "", equipped = tostring(worn), upgrades = #allUps > 0 and ("▲ " .. #allUps) or "0", auction = ahData and tostring(#ahRows) or "—" }
	for i, b in ipairs(win.tiles) do
		local key = QL.GEAR_TABS[i][1]
		local n = tabCount[key]
		b:SetLabel(L(QL.GEAR_TABS[i][2]) .. (n ~= "" and ("  " .. n) or ""))
		b:SetActive(key == tab)
		b.active = key == tab
	end
	for i, b in ipairs(win.filters) do
		b:SetLabel(L(QL.GEAR_FILTERS[i][2]))
		b:SetActive(b.key == filter)
	end
	win.note:SetText(L("Estimate: the level an item is made for and its quality. \"Old\" = %d+ levels below you."):format(oldAt))

	-- the body: the slots or a list
	local slots = tab == "slots"
	win.slotPanel:SetShown(slots)
	win.detail:SetShown(slots)
	win.listPanel:SetShown(not slots)
	if slots and win.scanBar then win.scanBar:Hide() end
	if slots then drawSlots(gear, level, oldAt, plan, class) else drawList(tab, gear, level, oldAt, filter, allUps, ahRows, ahData) end
	QL.gearWindowCounts = counts
	QL.gearWindowTab = tab
	QL.gearWindowPlan = plan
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

-- /ql gear stats [item link]: what this client gives for an item's stats, to check the stat weights'
-- keys in game (WoW Forever's keys were not documented anywhere). With a link (Shift-click an item into
-- the chat line after the command): its GetItemStats table (both the old and the C_Item function), each
-- key with the client's own name for it and whether QL.STAT_WEIGHTS knows it, and the item's tooltip
-- lines (where weapon damage, speed and equip effects stand). Without one: every worn item's stats.
local function statsDebugItem(link, slot, withTooltip)
	local chat = QL.Chat
	local name = link:match("%[(.-)%]") or link
	chat(("— %s%s"):format(slot and (QL.GearSlotLabel(slot) .. ": ") or "", name))
	local cls = classFile()
	local weights = QL.STAT_WEIGHTS[cls or ""] or {}
	local facts = QL.ItemFacts and QL.ItemFacts(link) or nil
	-- a weapon's damage per second: the weight its kind gets (melee, off hand at half, ranged, wand)
	local function dpsWeight()
		local v = QL.StatValue({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1 }, cls, facts)
		return v and ("weight " .. v .. " as " .. tostring(facts and facts.loc or "?")) or "no weight"
	end
	local function dump(label, fn)
		if type(fn) ~= "function" then chat(("  %s: not on this client"):format(label)); return end
		local ok, st = pcall(fn, link)
		if not ok then chat(("  %s: error %s"):format(label, tostring(st))); return end
		if type(st) ~= "table" then chat(("  %s: nothing (%s)"):format(label, type(st))); return end
		local keys = {}
		for k in pairs(st) do keys[#keys + 1] = k end
		table.sort(keys)
		if #keys == 0 then chat(("  %s: an empty table"):format(label)); return end
		chat(("  %s: %d keys"):format(label, #keys))
		for _, k in ipairs(keys) do
			local short = tostring(k):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "")
			local shown = rawget(_G, k)
			local known = weights[short] and ("weight " .. weights[short]) or "no weight"
			if short == "DAMAGE_PER_SECOND" then known = dpsWeight() end
			chat(("    %s = %s  (%s; %s)"):format(tostring(k), tostring(st[k]), type(shown) == "string" and shown or "no global name", known))
		end
	end
	dump("GetItemStats", rawget(_G, "GetItemStats"))
	-- what it all comes to for this class (the gear window's "class value")
	local getStats = rawget(_G, "GetItemStats")
	if type(getStats) == "function" then
		local ok, st = pcall(getStats, link)
		local v = ok and QL.StatValue(st, cls, facts) or nil
		if v then chat(("  class value for %s: %.1f%s"):format(tostring(cls), v, facts and facts.ilvl and ("  ·  item level " .. facts.ilvl) or "")) end
	end
	-- the C_Item one only when it says something else (on Forever both give the same table)
	local CI = rawget(_G, "C_Item")
	local ciFn = type(CI) == "table" and CI.GetItemStats or nil
	local same = false
	if type(ciFn) == "function" and type(getStats) == "function" then
		local ok1, a = pcall(getStats, link)
		local ok2, b = pcall(ciFn, link)
		if ok1 and ok2 and type(a) == "table" and type(b) == "table" then
			same = true
			for k, v in pairs(a) do if b[k] ~= v then same = false end end
			for k, v in pairs(b) do if a[k] ~= v then same = false end end
		end
	end
	if same then chat("  C_Item.GetItemStats: the same") else dump("C_Item.GetItemStats", ciFn) end
	if not withTooltip then return end
	-- the tooltip's lines: C_TooltipInfo where the client has it
	local TI = rawget(_G, "C_TooltipInfo")
	if type(TI) == "table" and type(TI.GetHyperlink) == "function" then
		local ok, data = pcall(TI.GetHyperlink, link)
		if ok and type(data) == "table" and type(data.lines) == "table" then
			chat(("  tooltip (C_TooltipInfo): %d lines"):format(#data.lines))
			for i, l in ipairs(data.lines) do
				local left = type(l) == "table" and l.leftText or nil
				local right = type(l) == "table" and l.rightText or nil
				if left or right then chat(("    %d. %s%s"):format(i, tostring(left or ""), right and right ~= "" and ("  |  " .. right) or "")) end
			end
			return
		end
		chat("  tooltip (C_TooltipInfo): nothing")
	else
		chat("  C_TooltipInfo.GetHyperlink: not on this client")
	end
end

function QL.GearStatsDebug(arg)
	local chat = QL.Chat
	local build = rawget(_G, "GetBuildInfo")
	if type(build) == "function" then
		local ok, v, b, d, iface = pcall(build)
		if ok then chat(("QuestLineage gear stats · client %s (%s) · interface %s · class %s"):format(tostring(v), tostring(b), tostring(iface), tostring(classFile()))) end
	end
	arg = type(arg) == "string" and arg or ""
	local link = arg:match("|H(item:[^|]+)|h") and arg:match("(|c%x+|Hitem:.-|h|r)") or arg:match("(|Hitem:.-|h)")
	if not link then
		local id = tonumber(arg:match("^%s*(%d+)%s*$"))
		if id then link = "item:" .. id end
	end
	if link then
		statsDebugItem(link, nil, true)
		return
	end
	local getLink = rawget(_G, "GetInventoryItemLink")
	if type(getLink) ~= "function" then chat("GetInventoryItemLink: not on this client"); return end
	local n = 0
	for _, s in ipairs(QL.GEAR_SLOTS) do
		local ok, lk = pcall(getLink, "player", s[1])
		if ok and type(lk) == "string" then n = n + 1; statsDebugItem(lk, s[1], false) end
	end
	if n == 0 then chat("nothing worn") end
	chat(QL.L("For one item with its tooltip: /ql gear stats, then Shift-click the item into the chat line."))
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
	info("counts", win.counts)
	info("plan", win.plan.line1)
	info("tab1", win.tiles[1].label)
	info("detail head", win.detail.head)
	info("worn card", win.detail.from.name)
	local r = win.rows[1]
	if r then info("row1 name", r.name); info("row1 sub", r.sub); info("row1 tag", r.tag.text) end
end

function QL.ToggleGearWindow()
	if win and win:IsShown() then win:Hide() else QL.ShowGearWindow() end
end

-- Beside the character window (C): the gear window opens on its right and closes with it (setting
-- gearWithCharacter). Opened that way it is "docked"; dragging it or opening it by hand before keeps
-- it on its own, so the character window leaves it alone. Back in the middle after a docked showing.
-- gearDockX: pixels right of the character window's edge (below 0 it goes over the character window)
local function placeDocked(cf)
	-- cf: the window it goes beside (the character window, or the auction house's)
	win:ClearAllPoints()
	local dx = tonumber(QL.DB().gearDockX) or 4
	-- no room on the right of the screen: in the middle instead (never over the bags off screen)
	local right = cf.GetRight and cf:GetRight()
	local screen = UIParent and UIParent.GetWidth and UIParent:GetWidth()
	local scale = (win.GetEffectiveScale and cf.GetEffectiveScale) and (cf:GetEffectiveScale() / math.max(0.01, win:GetEffectiveScale())) or 1
	if type(right) == "number" and type(screen) == "number" and screen > 0 and (right * scale + dx + W) > screen + 1 then
		win:SetPoint("CENTER", 0, 30)
		win.dockedOff = true
		return
	end
	win.dockedOff = nil
	win:SetPoint("TOPLEFT", cf, "TOPRIGHT", dx, 0)
end

local function undock()
	if not (win and win.docked) then return end
	win.docked = nil
	win:ClearAllPoints()
	win:SetPoint("CENTER", 0, 30)
end

function QL.GearCharacterShown()
	if QL.DB().gearWithCharacter == false then return end
	local cf = rawget(_G, "CharacterFrame")
	if not cf then return end
	if win and win:IsShown() and not win.docked then return end -- opened by hand (or at the auction house): left where it is
	-- the character window (C) always opens it on the Slots tab (the user's call, 2026-12-05)
	if not (win and win:IsShown()) then QL.DB().gearTab = "slots" end
	if not QL.ShowGearWindow() then return end
	win.docked = true
	placeDocked(cf)
end

function QL.GearCharacterHidden()
	if win and win.docked then
		win.closingWithCharacter = true
		win:Hide()
		win.closingWithCharacter = nil
		undock()
	end
end

-- At the auction house (Auction.lua's AUCTION_HOUSE_SHOW, setting ahPanel): the gear window on its
-- Auction house tab, beside the auction house window (in the middle when the screen has no room), the
-- character window left closed. Opened that way it closes with the auction house and its tab goes
-- back to the one it had; a window already open is only switched to the tab and stays where it is.
function QL.GearAuctionShown()
	if QL.DB().ahPanel == false or not CreateFrame then return end
	local wasOpen = win and win:IsShown()
	local before = QL.GearTab()
	QL.DB().gearTab = "auction"
	if not QL.ShowGearWindow() then return end
	if wasOpen then return end
	win.ahDocked, win.ahPrevTab = true, before
	local host = QL.AuctionHostFrame and QL.AuctionHostFrame()
	if host then placeDocked(host) else win:ClearAllPoints(); win:SetPoint("CENTER", 0, 30) end
end

function QL.GearAuctionHidden()
	if not (win and win.ahDocked) then
		if win and win:IsShown() then pcall(QL.RefreshGearWindow) end -- the scan button goes pale
		return
	end
	local prev = win.ahPrevTab
	win.closingWithCharacter = true
	win:Hide()
	win.closingWithCharacter = nil
	win.ahDocked, win.ahPrevTab = nil, nil
	if prev then QL.DB().gearTab = prev end
	win:ClearAllPoints()
	win:SetPoint("CENTER", 0, 30)
end

local hookedCharacter -- the frame hooked (once per frame)
function QL.HookCharacterGear()
	local cf = rawget(_G, "CharacterFrame")
	if not (cf and cf.HookScript) then return false end
	if hookedCharacter == cf then return true end
	hookedCharacter = cf
	cf:HookScript("OnShow", function() pcall(QL.GearCharacterShown) end)
	cf:HookScript("OnHide", function() pcall(QL.GearCharacterHidden) end)
	return true
end

QL.On("LOGIN", function()
	pcall(QL.HookCharacterGear)
	-- the new window (0.2.7) opens on its Slots tab once, whatever tab the old one was left on
	local db = QL.DB()
	if not db.gearLayoutB then db.gearLayoutB = true; db.gearTab = "slots" end
end)
-- a drag takes it off the character window; turning the setting off closes a docked one
QL.On("SETTING_CHANGED", function(key)
	if key == "gearWithCharacter" and QL.DB().gearWithCharacter == false then pcall(QL.GearCharacterHidden) end
	-- the shift moves a docked window at once (the slider shows where it lands)
	if key == "gearDockX" and win and win.docked then
		local cf = rawget(_G, "CharacterFrame")
		if cf then placeDocked(cf) end
	end
	if key == "gearFilter" and QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end
end)

-- the language changed: the open gear window in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end end)

-- while it is open: the log, the zone and your money change what it shows (one refresh per burst)
local windowQueued = false
local function windowChanged()
	if not (win and win:IsShown()) or windowQueued then return end
	windowQueued = true
	local function run()
		windowQueued = false
		if clearWindowCaches then clearWindowCaches() end
		if QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
QL.On("STATE_CHANGED", windowChanged)
if QL.Event then
	QL.Event("ZONE_CHANGED_NEW_AREA", windowChanged)
	QL.Event("PLAYER_MONEY", windowChanged)
end
