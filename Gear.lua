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

-- Look (setting gearStyle): "blizzard" (default: a gold-edged dialog like the game's own windows,
-- gold headings) or "theme" (QuestLineage's dark theme). Texts stay in QuestLineage's font either way
-- (the game's fonts lack Turkish letters on this client).
function QL.GearBlizzard() return QL.DB().gearStyle ~= "theme" end

local GOLD = { 1, 0.82, 0, 1 }
local function palette()
	local C = QL.Theme.C
	if QL.GearBlizzard() then
		return { blizzard = true, kicker = GOLD, title = { 1, 1, 1, 1 }, sub = { 0.78, 0.78, 0.78, 1 },
			head = GOLD, line = { 0.6, 0.48, 0.18, 0.7 }, tileBg = { 0, 0, 0, 0.45 }, tileEdge = { 0.6, 0.48, 0.18, 0.8 },
			hover = { 1, 0.82, 0, 0.10 }, row = { 0, 0, 0, 0 }, track = { 0, 0, 0, 0.55 }, value = { 1, 1, 1, 1 } }
	end
	return { kicker = C.muted, title = C.text, sub = C.dim, head = C.accent, line = C.lineSoft, tileBg = C.card,
		tileEdge = C.lineSoft, hover = C.rowHover, row = C.row, track = C.track, value = C.text }
end

local function textColor(fs, c) if fs and c then fs:SetTextColor(c[1], c[2], c[3], 1) end end

-- which group a slot is in (the filter over the list): weapon | jewel | armor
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

-- The window's tabs (setting gearTab): upgrades from quests (the default: what the player opens it
-- for), the last auction house scan, and what is worn. Each tab is a tile with its count.
QL.GEAR_TABS = { { "upgrades", "Upgrades from quests" }, { "auction", "Auction house" }, { "equipped", "Equipped" } }
function QL.GearTab()
	local t = QL.DB().gearTab
	for _, e in ipairs(QL.GEAR_TABS) do if e[1] == t then return t end end
	return "upgrades"
end

local function tile(parent)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Button", nil, parent)
	t:SetHeight(48)
	t.bgTex = T.Fill(t, C.card)
	T.Border(t, C.lineSoft)
	t.value = T.Text(t, 16, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", 12, -8)
	t.value:SetPoint("TOPRIGHT", -8, -8)
	t.caption = T.Text(t, 10, C.dim, nil, true)
	t.caption:SetPoint("BOTTOMLEFT", 12, 8)
	t.caption:SetPoint("BOTTOMRIGHT", -8, 8)
	-- the active tab: a bar along its bottom edge
	t.under = t:CreateTexture(nil, "OVERLAY", nil, 7)
	t.under:SetTexture(T.WHITE)
	t.under:SetPoint("BOTTOMLEFT", 1, 1); t.under:SetPoint("BOTTOMRIGHT", -1, 1)
	t.under:SetHeight(3)
	t.under:Hide()
	t:SetScript("OnClick", function(self)
		if not self.key then return end
		QL.Set("gearTab", self.key)
		if win and win.scroll and win.scroll.SetVerticalScroll then pcall(win.scroll.SetVerticalScroll, win.scroll, 0) end
		pcall(QL.RefreshGearWindow)
	end)
	t:SetScript("OnEnter", function(self) self.hover = true; if self.paintTab then self:paintTab() end end)
	t:SetScript("OnLeave", function(self) self.hover = nil; if self.paintTab then self:paintTab() end end)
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
	if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, (win and win.palette or {}).hover or C.rowHover)
		if self.itemId then
			-- item tiles are drawn by the game (the one GameTooltip exception)
			local gt = rawget(_G, "GameTooltip")
			if gt and gt.SetOwner and gt.SetItemByID then
				gt:SetOwner(self, "ANCHOR_RIGHT")
				pcall(gt.SetItemByID, gt, self.itemId)
				local u = self.upgrade
				if u then
					gt:AddLine(" ")
					gt:AddLine(QL.UpgradeText(u), 0.3, 0.85, 0.45)
					if u.from and u.from.name then gt:AddLine(L("Replaces: %s"):format(u.from.name), 0.75, 0.75, 0.75) end
				end
				if self.questId then
					gt:AddLine(L("Click: point the arrow · Right-click: open the quest"), 0.24, 0.84, 0.78)
				end
				gt:Show()
				-- the game's side-by-side comparison with what you wear in that slot
				local cmp = rawget(_G, "GameTooltip_ShowCompareItem")
				if u and type(cmp) == "function" then pcall(cmp, gt) end
			end
		elseif self.tip then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			tip:AddLine(self.tip, 1, 1, 1, true)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		T.Color(self.bg, (win and win.palette or {}).row or C.row)
		local gt = rawget(_G, "GameTooltip")
		if gt and gt.Hide then gt:Hide() end
		for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
			local st = rawget(_G, n)
			if st and st.Hide then st:Hide() end
		end
		QL.Tip():Hide()
	end)
	-- a quest's reward: click points the arrow at the quest, right-click opens it in QuestLineage
	r:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then
			if QL.Open then QL.Open(self.questId) end
		elseif QL.SetArrowTarget then
			QL.SetArrowTarget(self.questId)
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
	T.Color(h.line, C.lineSoft)
	return h
end

local function buildWindow()
	local T = QL.Theme
	local C = T.C
	-- BackdropTemplate where the client has it: the Blizzard look draws its gold-edged dialog with it
	local template = rawget(_G, "BackdropTemplateMixin") and "BackdropTemplate" or nil
	local f = CreateFrame("Frame", "QuestLineageGear", UIParent, template)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 30)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.docked = nil end)
	f.fill = T.Fill(f, C.bg)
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
	-- the game's own close button for the Blizzard look (guarded: the template may be missing)
	local okC, bz = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
	if okC and bz then
		f.bzClose = bz
		bz:SetPoint("TOPRIGHT", -4, -4)
		bz:SetScript("OnClick", function() f:Hide() end)
		bz:Hide()
	end
	-- the average item level, top right: the number, what it is, a bar of how it sits against your level
	f.avg = T.Text(f, 20, C.text, nil, true)
	f.avg:SetPoint("TOPRIGHT", f, "TOPRIGHT", -44, -14)
	f.avg:SetJustifyH("RIGHT")
	f.avgCap = T.Text(f, 10, C.dim)
	f.avgCap:SetPoint("TOPRIGHT", f.avg, "BOTTOMRIGHT", 0, -2)
	f.avgCap:SetJustifyH("RIGHT")
	f.avgTrack = f:CreateTexture(nil, "ARTWORK")
	f.avgTrack:SetTexture(T.WHITE)
	f.avgTrack:SetSize(120, 4)
	f.avgTrack:SetPoint("TOPRIGHT", f.avgCap, "BOTTOMRIGHT", 0, -4)
	f.avgFill = f:CreateTexture(nil, "ARTWORK", nil, 2)
	f.avgFill:SetTexture(T.WHITE)
	f.avgFill:SetHeight(4)
	f.avgFill:SetPoint("LEFT", f.avgTrack, "LEFT", 0, 0)
	f.avgHit = CreateFrame("Frame", nil, f)
	f.avgHit:SetPoint("TOPRIGHT", f.avg, "TOPRIGHT", 0, 0)
	f.avgHit:SetSize(130, 44)
	f.avgHit:EnableMouse(true)
	f.avgHit:SetScript("OnEnter", function(self)
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_BOTTOM")
		tip:AddLine(L("Average item level"), 1, 1, 1)
		tip:AddLine(L("Of what you wear (empty slots left out; a two-hander counts twice, as the game counts it). The bar: the level your gear was made for against yours. An estimate."), 0.75, 0.75, 0.75, true)
		tip:Show()
	end)
	f.avgHit:SetScript("OnLeave", function() QL.Tip():Hide() end)
	f.tiles = {}
	local tw = math.floor((W - 32 - 16) / 3)
	for i = 1, 3 do
		local t = tile(f)
		t:SetWidth(tw)
		t:SetPoint("TOPLEFT", 16 + (i - 1) * (tw + 8), -82)
		t.key = QL.GEAR_TABS[i][1]
		f.tiles[i] = t
	end
	-- the filter over the list: all, weapons, armour, jewellery (setting gearFilter)
	f.filters = {}
	local fw = math.floor((W - 32 - 18) / #QL.GEAR_FILTERS)
	for i, e in ipairs(QL.GEAR_FILTERS) do
		local b = T.Button(f, fw, 22)
		b:SetPoint("TOPLEFT", 16 + (i - 1) * (fw + 6), -138)
		b.key = e[1]
		b:SetScript("OnClick", function(self)
			QL.Set("gearFilter", self.key)
			pcall(QL.RefreshGearWindow)
		end)
		f.filters[i] = b
	end
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", 16, -168)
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

-- The look (QL.GearBlizzard): the window's frame, close button and colours. Run on every refresh.
local BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local function applyStyle(f)
	local T, C = QL.Theme, QL.Theme.C
	local P = palette()
	f.palette = P
	local bz = P.blizzard == true
	if f.SetBackdrop then pcall(f.SetBackdrop, f, bz and BACKDROP or nil) end
	f.styled = bz and "blizzard" or "theme"
	f.fill:SetShown(not bz)
	for _, e in ipairs(f.qlEdges or {}) do e:SetShown(not bz) end
	f.wash:SetShown(not bz)
	f.stripe:SetShown(not bz)
	f.close:SetShown(not (bz and f.bzClose))
	if f.bzClose then f.bzClose:SetShown(bz) end
	textColor(f.kicker, P.kicker)
	textColor(f.title, P.title)
	textColor(f.sub, P.sub)
	textColor(f.note, P.sub)
	textColor(f.avgCap, P.sub)
	T.Color(f.avgTrack, P.track)
	local tab = QL.GearTab()
	for _, t in ipairs(f.tiles) do
		t.active = t.key == tab
		-- the active tab stands out: brighter, edged in the accent (gold in the Blizzard look), a bar under it
		t.paintTab = function(self)
			local edge = self.active and (P.blizzard and GOLD or C.accent) or P.tileEdge
			local bg = P.tileBg
			if self.active then
				bg = { bg[1] + 0.05, bg[2] + 0.05, bg[3] + 0.06, math.min(1, (bg[4] or 1) + 0.15) }
			elseif self.hover then
				bg = { bg[1] + 0.03, bg[2] + 0.03, bg[3] + 0.04, bg[4] or 1 }
			end
			T.Color(self.bgTex, bg)
			T.Border(self, edge)
			T.Color(self.under, edge)
			self.under:SetShown(self.active)
			textColor(self.caption, self.active and P.title or P.sub)
		end
		t:paintTab()
	end
	for _, h in ipairs(f.heads) do
		textColor(h.text, P.head)
		T.Color(h.line, P.line)
	end
	return P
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
	local P = applyStyle(win)
	local filter = QL.GearFilter()
	for i, b in ipairs(win.filters) do
		b:SetLabel(L(QL.GEAR_FILTERS[i][2]))
		b:SetActive(b.key == filter)
	end
	-- the average item level and how the gear sits against your level
	local avg, made = QL.GearAverage(gear)
	if avg then
		local age = made and QL.GearAge({ req = math.floor(made + 0.5) }, level, oldAt) or "unknown"
		local col = ageColor(C, age)
		win.avg:SetText(T.Hex(col) .. ("%d"):format(math.floor(avg + 0.5)) .. "|r")
		win.avgCap:SetText(made and L("Avg. item level · made for Lv %d"):format(math.floor(made + 0.5)) or L("Avg. item level"))
		local frac = (made and level > 0) and math.max(0.03, math.min(1, made / level)) or 0
		win.avgFill:SetWidth(math.max(1, 120 * frac))
		T.Color(win.avgFill, col)
		win.avgFill:SetShown(frac > 0)
	else
		win.avg:SetText(T.Hex(C.dim) .. "—|r")
		win.avgCap:SetText(L("Avg. item level"))
		win.avgFill:Hide()
	end
	win.gearAverage = avg
	win.kicker:SetText(L("EQUIPMENT") .. "  ·  " .. L("LEVEL %d"):format(level))
	win.title:SetText(L("Your gear"))
	win.settings:SetLabel(L("Settings"))
	win.note:SetText(L("An estimate: it compares the level and quality of items, not their stats. \"Old\" = made for %d or more levels below yours."):format(oldAt))
	for _, r in ipairs(win.rows) do r:Hide() end
	for _, h in ipairs(win.heads) do h:Hide() end
	local tab = QL.GearTab()
	local y, ri, hi = 0, 0, 0
	local width = W - 32 - 8
	local function heading(text)
		hi = hi + 1
		local h = win.heads[hi]
		if not h then h = newHeading(win.scroll.child); win.heads[hi] = h end
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetWidth(width)
		h.text:SetText(text)
		textColor(h.text, P.head)
		T.Color(h.line, P.line)
		h:Show()
		y = y + 26
	end
	local function row()
		ri = ri + 1
		local r = win.rows[ri]
		if not r then r = newRow(win.scroll.child); win.rows[ri] = r end
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetWidth(width)
		r.itemId, r.questId, r.tip, r.upgrade = nil, nil, nil, nil
		T.Color(r.bg, P.row)
		r:SetAlpha(1)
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
	-- an empty list: what it means and what to do
	local function nothing(text, sub)
		local r = row()
		r.icon:SetTexture(QUESTION)
		r.name:SetText(T.Hex(C.muted) .. text .. "|r")
		r.sub:SetText(sub or "")
		paint(r, C.dim, "—")
		r:SetAlpha(0.8)
	end
	-- how many levels an upgrade is ahead of what it replaces ("▲ +8 Lv"), or that it fills an empty slot
	local function gainBadge(u)
		if not u.from then return "▲ " .. L("Empty slot") end
		local a, b = QL.GearMadeFor(u.from), QL.GearMadeFor(u.to)
		if a and b and b > a then return ("▲ +%d %s"):format(b - a, L("Lv")) end
		return "▲"
	end
	local green, yellow = ageColor(C, "ok"), ageColor(C, "aging")

	-- the worn gear, counted for every tab (the third tab and the line under the title)
	local counts = { ok = 0, aging = 0, old = 0, empty = 0 }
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
	local allUps = QL.GearQuestUpgrades(ctx)
	local ahRows, ahData = nil, nil
	if QL.AuctionResults then ahRows, ahData = QL.AuctionResults() end
	ahRows = ahRows or {}

	if tab == "upgrades" then
		-- your log's quests first, then the ones still to take; most gained first within each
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
				r.itemId, r.questId, r.upgrade = u.item, e.quest, u
				r.icon:SetTexture(u.to.icon or QUESTION)
				local qc = QL.GEAR_QUALITY_COLORS[u.to.quality or 1] or C.text
				r.name:SetText(T.Hex(qc) .. (u.to.name or "?") .. "|r")
				r.sub:SetText(QL.UpgradeText(u) .. "  ·  " .. QL.QuestTitle(e.quest))
				paint(r, e.inLog and green or (C.accent2 or C.accent), gainBadge(u))
			end
		end
		if #inLog + #toTake == 0 then
			if #allUps == 0 then
				nothing(L("No better rewards nearby"), L("Quests in your log and your zone's quests were checked."))
			else
				nothing(L("Nothing in this group"), L("Other slots have upgrades: pick All."))
			end
		else
			if #inLog > 0 then heading(L("IN YOUR LOG") .. "  ·  " .. #inLog); list(inLog); y = y + 6 end
			if #toTake > 0 then heading(L("TO TAKE NEARBY") .. "  ·  " .. #toTake); list(toTake) end
		end
	elseif tab == "auction" then
		if not ahData then
			nothing(L("Not scanned yet"), L("At the auction house, \"Scan for upgrades\" lists what beats your gear."))
		else
			local ago = QL.AgoText((time and time() or 0) - (ahData.time or 0))
			heading(L("LAST SCAN") .. "  ·  " .. L("scanned %s"):format(ago))
			local shown = 0
			for _, a in ipairs(ahRows) do
				if shown >= 30 then break end
				if QL.GearSlotShown(a.slot, filter) then
					shown = shown + 1
					local r = row()
					r.itemId, r.upgrade = a.itemId, a
					r.icon:SetTexture(a.icon or QUESTION)
					local qc = QL.GEAR_QUALITY_COLORS[a.quality or 1] or C.text
					r.name:SetText(T.Hex(qc) .. (a.name or "?") .. "|r")
					r.sub:SetText(QL.UpgradeText(a) .. "  ·  " .. (a.afford and "" or (T.Hex(C.danger) .. L("Not enough money") .. "|r  ·  ")) .. gainBadge(a))
					paint(r, a.afford and (a.inBudget and green or C.dim) or C.danger, QL.MoneyText and QL.MoneyText(a.price) or tostring(a.price))
					r:SetAlpha((a.afford and a.inBudget) and 1 or 0.75)
				end
			end
			if shown == 0 then
				if #ahRows == 0 then
					nothing(L("No upgrades in the last scan"), L("Prices and auctions change: scan again at the auction house."))
				else
					nothing(L("Nothing in this group"), L("Other slots have upgrades: pick All."))
				end
			end
		end
	else
		local listed = 0
		for _, sl in ipairs(QL.GEAR_SLOTS) do
			local slot = sl[1]
			local f = gear[slot]
			if (f or not (slot == 17 and twoHand)) and QL.GearSlotShown(slot, filter) then
				listed = listed + 1
				local r = row()
				if f then
					local age, behind = QL.GearAge(f, level, oldAt)
					r.itemId = f.item
					r.icon:SetTexture(f.icon or QUESTION)
					local qc = QL.GEAR_QUALITY_COLORS[f.quality or 1] or C.text
					r.name:SetText(T.Hex(qc) .. (f.name or "?") .. "|r")
					local made = QL.GearMadeFor(f)
					r.sub:SetText(QL.GearSlotLabel(slot) .. "  ·  " .. (made and (L("Lv") .. " " .. made) or "?")
						.. ((behind and behind > 0) and ("  ·  " .. L("%d levels behind"):format(behind)) or ""))
					local badge = age == "old" and L("Old") or age == "aging" and L("Getting old") or age == "ok" and L("Fine") or "?"
					paint(r, ageColor(C, age), badge)
				else
					r.icon:SetTexture(QUESTION)
					r.name:SetText(T.Hex(C.muted) .. L("Empty") .. "|r")
					r.sub:SetText(QL.GearSlotLabel(slot))
					paint(r, C.dim, L("Empty"))
					r.tip = L("Nothing worn here. A quest reward may fill it: see the first tab.")
					r:SetAlpha(0.7)
				end
			end
		end
		if listed == 0 then nothing(L("Nothing in this group")) end
	end
	win.scroll:SetContentHeight(y + 8)

	-- the tabs: their counts
	local worn = counts.ok + counts.aging + counts.old
	win.tiles[1].value:SetText(T.Hex(#allUps > 0 and green or P.value) .. (#allUps > 0 and ("▲ " .. #allUps) or "0") .. "|r")
	win.tiles[1].caption:SetText(L("Upgrades from quests"))
	win.tiles[2].value:SetText(ahData and (T.Hex(#ahRows > 0 and green or P.value) .. #ahRows .. "|r") or (T.Hex(C.dim) .. "—|r"))
	win.tiles[2].caption:SetText(L("Auction house"))
	local replace = counts.old + counts.aging
	local bad = counts.old > 0 and C.danger or yellow
	win.tiles[3].value:SetText(T.Hex(P.value) .. worn .. "|r"
		.. (replace > 0 and ("  " .. T.Hex(bad) .. L("%d to replace"):format(replace) .. "|r") or ""))
	win.tiles[3].caption:SetText(L("Equipped"))
	local worst = counts.old > 0 and L("%d items are well behind your level"):format(counts.old)
		or counts.aging > 0 and L("%d items are getting old"):format(counts.aging)
		or L("Your gear fits your level")
	win.sub:SetText(worst)
	QL.gearWindowCounts = counts
	QL.gearWindowTab = tab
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

-- Beside the character window (C): the gear window opens on its right and closes with it (setting
-- gearWithCharacter). Opened that way it is "docked"; dragging it or opening it by hand before keeps
-- it on its own, so the character window leaves it alone. Back in the middle after a docked showing.
-- gearDockX: pixels right of the character window's edge (below 0 it goes over the character window)
local function placeDocked(cf)
	win:ClearAllPoints()
	win:SetPoint("TOPLEFT", cf, "TOPRIGHT", tonumber(QL.DB().gearDockX) or 4, 0)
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
	if win and win:IsShown() and not win.docked then return end -- opened by hand: left where it is
	if not QL.ShowGearWindow() then return end
	win.docked = true
	placeDocked(cf)
end

function QL.GearCharacterHidden()
	if win and win.docked then
		win:Hide()
		undock()
	end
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

QL.On("LOGIN", function() pcall(QL.HookCharacterGear) end)
-- a drag takes it off the character window; turning the setting off closes a docked one
QL.On("SETTING_CHANGED", function(key)
	if key == "gearWithCharacter" and QL.DB().gearWithCharacter == false then pcall(QL.GearCharacterHidden) end
	-- the shift moves a docked window at once (the slider shows where it lands)
	if key == "gearDockX" and win and win.docked then
		local cf = rawget(_G, "CharacterFrame")
		if cf then placeDocked(cf) end
	end
	if (key == "gearStyle" or key == "gearFilter") and QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end
end)

-- the language changed: the open gear window in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end end)
