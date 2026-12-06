-- Services: where to find a trainer, a vendor or a service NPC, nearest first.
--
-- From QuestieDB's NPC rows: npcFlags (Forever: VENDOR 4, FLIGHT_MASTER 8, TRAINER 16,
-- SPIRIT_HEALER 32, INNKEEPER 128, BANKER 256, AUCTIONEER 4096, STABLEMASTER 8192,
-- REPAIR 16384) and subName ("Warrior Trainer", "Blacksmithing Trainer", "Food & Drink", ...),
-- only NPCs friendly to the character's faction (friendlyToFaction "A" / "H" / "AH").
-- Mailboxes are objects named "Mailbox". Data.lua's index pass calls QL.IndexServiceNpc and
-- QL.IndexServiceObject, filling index.services[category] = { {kind, id}, ... }.
--
--   QL.SERVICES                  categories: key, label, icon, group
--   QL.ClassifyNpc(flags, sub, name) -> list of category keys (pure)
--   QL.NearestServices(key, count) -> { {kind, id, name, sub, dist, mapName}, ... }
--   QL.KnownProfessions() -> English profession names the character has
--   QL.ClassTrainerKey() -> "class:Warrior"; QL.ProfessionKey(name) -> "prof:Mining"

local _, QL = ...

local FLAG = {
	VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, SPIRIT_HEALER = 32, INNKEEPER = 128,
	BANKER = 256, AUCTIONEER = 4096, STABLEMASTER = 8192, REPAIR = 16384,
}

local function has(flags, bit)
	if type(flags) ~= "number" or flags <= 0 then return false end
	return math.floor(flags / bit) % 2 == 1
end

-- key, English label (translated by QL.L), icon, group
QL.SERVICES = {
	{ key = "repair", label = "Repair", icon = "repair", group = "vendors" },
	{ key = "inn", label = "Innkeeper", icon = "inn", group = "services" },
	{ key = "flight", label = "Flight master", icon = "flight", group = "services" },
	{ key = "classTrainer", label = "Class trainer", icon = "class", group = "trainers" },
	{ key = "profTrainer", label = "Profession trainer", icon = "book", group = "trainers" },
	{ key = "food", label = "Food & drink", icon = "food", group = "vendors" },
	{ key = "mail", label = "Mailbox", icon = "mail", group = "services" },
	{ key = "weaponmaster", label = "Weapon master", icon = "weaponmaster", group = "trainers" },
	{ key = "riding", label = "Riding trainer", icon = "riding", group = "trainers" },
	{ key = "pet", label = "Pet trainer", icon = "stable", group = "trainers" },
	{ key = "reagent", label = "Reagents", icon = "reagent", group = "vendors" },
	{ key = "trade", label = "Trade supplies", icon = "trade", group = "vendors" },
	{ key = "weapon", label = "Weapons", icon = "weapon", group = "vendors" },
	{ key = "armor", label = "Armour", icon = "armor", group = "vendors" },
	{ key = "ammo", label = "Ammunition", icon = "ammo", group = "vendors" },
	{ key = "general", label = "General goods", icon = "general", group = "vendors" },
	{ key = "bank", label = "Bank", icon = "bank", group = "services" },
	{ key = "auction", label = "Auction house", icon = "auction", group = "services" },
	{ key = "stable", label = "Stable master", icon = "stable", group = "services" },
	{ key = "spirit", label = "Spirit healer", icon = "spirit", group = "services" },
}
QL.SERVICE_BY_KEY = {}
for _, s in ipairs(QL.SERVICES) do QL.SERVICE_BY_KEY[s.key] = s end

local CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local CLASS_BY_FILE = {
	WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
	SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}
QL.PROFESSIONS = {
	"Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
	"Mining", "Skinning", "Tailoring", "Jewelcrafting", "Inscription", "Cooking", "First Aid", "Fishing",
}

local function find(text, word) return text:find(word, 1, true) ~= nil end

-- Which categories an NPC belongs to: the flags first, then the words of its subtitle.
function QL.ClassifyNpc(flags, sub, name)
	local out = {}
	local function add(k) out[#out + 1] = k end
	sub = type(sub) == "string" and sub or ""
	local s = sub:lower()
	if has(flags, FLAG.REPAIR) then add("repair") end
	if has(flags, FLAG.INNKEEPER) then add("inn") end
	if has(flags, FLAG.FLIGHT_MASTER) then add("flight") end
	if has(flags, FLAG.BANKER) then add("bank") end
	if has(flags, FLAG.AUCTIONEER) then add("auction") end
	if has(flags, FLAG.STABLEMASTER) then add("stable") end
	if has(flags, FLAG.SPIRIT_HEALER) or name == "Spirit Healer" then add("spirit") end
	if has(flags, FLAG.TRAINER) or find(s, "trainer") or find(s, "instructor") then
		local matched = false
		for _, c in ipairs(CLASSES) do
			if find(sub, c .. " Trainer") then add("class:" .. c); matched = true end
		end
		for _, p in ipairs(QL.PROFESSIONS) do
			if find(sub, p) and (find(s, "trainer") or find(s, "master") or find(s, "instructor")) then
				add("prof:" .. p); matched = true
			end
		end
		if find(s, "weapon master") or find(s, "weapon trainer") then add("weaponmaster"); matched = true end
		if find(s, "riding") then add("riding"); matched = true end
		if find(s, "pet trainer") or find(s, "beast training") then add("pet"); matched = true end
	end
	if has(flags, FLAG.VENDOR) then
		if find(s, "food") or find(s, "drink") or find(s, "baker") or find(s, "butcher") or find(s, "innkeeper") or has(flags, FLAG.INNKEEPER) then add("food") end
		if find(s, "reagent") then add("reagent") end
		if find(s, "trade supplies") or find(s, "trade goods") then add("trade") end
		if find(s, "weapon") and not find(s, "master") and not find(s, "trainer") then add("weapon") end
		if find(s, "armor") or find(s, "armour") then add("armor") end
		if find(s, "bowyer") or find(s, "gunsmith") or find(s, "arrow") or find(s, "ammunition") or find(s, "bullet") then add("ammo") end
		if find(s, "general goods") or find(s, "general supplies") then add("general") end
	end
	return out
end

-- Indexing (called from Data.lua's sliced pass) ------------------------------------------------------

local function playerFaction()
	if not UnitFactionGroup then return nil end
	local ok, f = pcall(UnitFactionGroup, "player")
	if not ok then return nil end
	return f == "Alliance" and "A" or (f == "Horde" and "H" or nil)
end

local function friendly(npcId)
	local f = QL.N(npcId, "friendlyToFaction")
	if type(f) ~= "string" or f == "" then return false end
	local mine = QL.serviceFaction or playerFaction()
	if not mine then return true end
	return f:find(mine, 1, true) ~= nil
end

function QL.IndexServiceNpc(index, id)
	local flags = QL.N(id, "npcFlags")
	local sub = QL.N(id, "subName")
	if (type(flags) ~= "number" or flags <= 4) and type(sub) ~= "string" then return end
	local cats = QL.ClassifyNpc(flags, sub, QL.N(id, "name"))
	if #cats == 0 or not friendly(id) then return end
	index.services = index.services or {}
	for _, k in ipairs(cats) do
		local list = index.services[k]
		if not list then list = {}; index.services[k] = list end
		list[#list + 1] = { "npc", id }
	end
end

-- Gathering nodes by their English object name: profession and the skill that opens them (the game's
-- known values). Filled into index.gather[name] = { object ids } by the same object pass as mailboxes.
QL.GATHER_NODES = {
	-- Mining
	["Copper Vein"] = { "Mining", 1 }, ["Tin Vein"] = { "Mining", 65 }, ["Incendicite Mineral Vein"] = { "Mining", 65 },
	["Silver Vein"] = { "Mining", 75 }, ["Ooze Covered Silver Vein"] = { "Mining", 75 }, ["Lesser Bloodstone Deposit"] = { "Mining", 75 },
	["Iron Deposit"] = { "Mining", 125 }, ["Indurium Mineral Vein"] = { "Mining", 150 }, ["Gold Vein"] = { "Mining", 155 },
	["Ooze Covered Gold Vein"] = { "Mining", 155 }, ["Mithril Deposit"] = { "Mining", 175 }, ["Ooze Covered Mithril Deposit"] = { "Mining", 175 },
	["Truesilver Deposit"] = { "Mining", 230 }, ["Ooze Covered Truesilver Deposit"] = { "Mining", 230 }, ["Dark Iron Deposit"] = { "Mining", 230 },
	["Small Thorium Vein"] = { "Mining", 245 }, ["Ooze Covered Thorium Vein"] = { "Mining", 245 }, ["Rich Thorium Vein"] = { "Mining", 275 },
	["Ooze Covered Rich Thorium Vein"] = { "Mining", 275 }, ["Hakkari Thorium Vein"] = { "Mining", 275 },
	-- Herbalism
	["Peacebloom"] = { "Herbalism", 1 }, ["Silverleaf"] = { "Herbalism", 1 }, ["Earthroot"] = { "Herbalism", 15 },
	["Mageroyal"] = { "Herbalism", 50 }, ["Briarthorn"] = { "Herbalism", 70 }, ["Stranglekelp"] = { "Herbalism", 85 },
	["Bruiseweed"] = { "Herbalism", 100 }, ["Wild Steelbloom"] = { "Herbalism", 115 }, ["Grave Moss"] = { "Herbalism", 120 },
	["Kingsblood"] = { "Herbalism", 125 }, ["Liferoot"] = { "Herbalism", 150 }, ["Fadeleaf"] = { "Herbalism", 160 },
	["Goldthorn"] = { "Herbalism", 170 }, ["Khadgar's Whisker"] = { "Herbalism", 185 }, ["Wintersbite"] = { "Herbalism", 195 },
	["Firebloom"] = { "Herbalism", 205 }, ["Purple Lotus"] = { "Herbalism", 210 }, ["Arthas' Tears"] = { "Herbalism", 220 },
	["Sungrass"] = { "Herbalism", 230 }, ["Blindweed"] = { "Herbalism", 235 }, ["Ghost Mushroom"] = { "Herbalism", 245 },
	["Gromsblood"] = { "Herbalism", 250 }, ["Golden Sansam"] = { "Herbalism", 260 }, ["Dreamfoil"] = { "Herbalism", 270 },
	["Mountain Silversage"] = { "Herbalism", 280 }, ["Plaguebloom"] = { "Herbalism", 285 }, ["Icecap"] = { "Herbalism", 290 },
	["Black Lotus"] = { "Herbalism", 300 },
}

function QL.IndexServiceObject(index, id)
	local name = QL.O(id, "name")
	if name == "Mailbox" then
		index.services = index.services or {}
		local list = index.services.mail
		if not list then list = {}; index.services.mail = list end
		list[#list + 1] = { "object", id }
	elseif type(name) == "string" and QL.GATHER_NODES[name] then
		index.gather = index.gather or {}
		local list = index.gather[name]
		if not list then list = {}; index.gather[name] = list end
		list[#list + 1] = id
	end
end

-- /ql maden [herb]: does the database know where gathering nodes are? Per node: object ids, spawn
-- spots in all and in your zone. A check before the gathering map is built.
function QL.GatherCount(name, area)
	local ids = QL.index and QL.index.gather and QL.index.gather[name] or {}
	local all, here = 0, 0
	for _, id in ipairs(ids) do
		local spawns = QL.O(id, "spawns")
		if type(spawns) == "table" then
			for a, list in pairs(spawns) do
				local n = type(list) == "table" and #list or 0
				all = all + n
				if area and (a == area or (QL.TopArea and QL.TopArea(a) == area)) then here = here + n end
			end
		end
	end
	return #ids, all, here
end

function QL.GatherDebug(arg)
	local L = QL.L
	if not (QL.IndexReady and QL.IndexReady()) then
		QL.Chat(L("The quest index is still being built; try again in a few seconds."))
		if QL.WhenIndexed then QL.WhenIndexed(function() QL.GatherDebug(arg) end) end
		return
	end
	local prof = (arg == "herb" or arg == "ot" or arg == "bitki") and "Herbalism" or "Mining"
	local area, _, zoneName = QL.PlayerZone()
	local names = {}
	for name, v in pairs(QL.GATHER_NODES) do if v[1] == prof then names[#names + 1] = name end end
	table.sort(names, function(a, b)
		local sa, sb = QL.GATHER_NODES[a][2], QL.GATHER_NODES[b][2]
		if sa ~= sb then return sa < sb end
		return a < b
	end)
	-- what the game gives of your skills, and what we make of it (the first lines to look at when nothing shows)
	do
		local rows = QL.SkillLinesList()
		if rows then
			local names = {}
			for _, r in ipairs(rows) do
				names[#names + 1] = (r.header and ("[" .. tostring(r.name) .. (r.expanded == false and " (folded)" or "") .. "]") or (tostring(r.name) .. " " .. tostring(r.rank)))
			end
			QL.Chat("  skill list: " .. table.concat(names, ", "))
		else
			QL.Chat("  skill list: the client gives none (GetNumSkillLines missing)")
		end
		QL.Chat("  GetProfessions: " .. tostring(rawget(_G, "GetProfessions") ~= nil))
		local ranks = QL.ProfessionRanks()
		local parts = {}
		for _, p in ipairs({ "Herbalism", "Mining" }) do
			parts[#parts + 1] = p .. " " .. (ranks and ranks[p] and tostring(ranks[p]) or ((ranks and ranks._spell and ranks._spell[p]) and "by spell (skill unknown)" or "not found"))
			parts[#parts] = parts[#parts] .. " · spell " .. tostring(QL.ProfessionBySpell(p))
		end
		QL.Chat("  read as: " .. table.concat(parts, "  |  "))
		local db = QL.DB()
		QL.Chat(("  settings: herbs %s · mining %s · above my skill %s · grey %s · without the profession %s · radius %s yd · map %s · minimap %s"):format(
			tostring(db.gatherHerbs ~= false), tostring(db.gatherMining ~= false), tostring(db.gatherAbove == true), tostring(db.gatherGrey ~= false),
			tostring(db.gatherWithout == true), tostring(db.gatherRadius or 300), tostring(db.gatherMap ~= false), tostring(db.gatherMinimap ~= false)))
		-- what shows now: kinds, spots within the radius, the nearest
		if QL.GatherKindsShown and QL.GatherNearby and QL.PlayerPosition then
			local kinds = QL.GatherKindsShown(ranks)
			local kn = 0
			for _ in pairs(kinds) do kn = kn + 1 end
			local map, px, py = QL.PlayerPosition()
			if map and px then
				local list = QL.GatherNearby(map, px, py, tonumber(db.gatherRadius) or 300, kinds)
				local first = list[1]
				QL.Chat(("  shown now: %d kinds · %d spots within %s yd%s"):format(kn, #list, tostring(db.gatherRadius or 300),
					first and (" · nearest: " .. first.name .. ", " .. QL.FormatDistance(first.dist)) or ""))
			else
				QL.Chat(("  shown now: %d kinds · your position is not known here"):format(kn))
			end
		end
	end
	QL.Chat(L("Gathering nodes in the database (%s) · your zone: %s"):format(L(prof), tostring(zoneName or "?")))
	local found, spots, spotsHere = 0, 0, 0
	for _, name in ipairs(names) do
		local ids, all, here = QL.GatherCount(name, area)
		if ids > 0 then
			found = found + 1
			spots, spotsHere = spots + all, spotsHere + here
			QL.Chat(("  [%d] %s: %d %s, %d %s, %d %s"):format(QL.GATHER_NODES[name][2], name, ids, L("objects"), all, L("spots"), here, L("in your zone")))
		end
	end
	if found == 0 then
		QL.Chat(L("None found: the database has no gathering nodes, so the map could only learn the spots you gather yourself."))
	else
		QL.Chat(L("%d of %d node kinds found · %d spots in all · %d in your zone."):format(found, #names, spots, spotsHere))
	end
	if QL.DB().toasts ~= false and QL.Toast then
		pcall(QL.Toast, found == 0 and L("No gathering nodes in the database (details in the chat).")
			or L("%d node kinds, %d spots, %d in your zone (details in the chat)."):format(found, spots, spotsHere), found == 0 and "warn" or "success",
			{ head = L("GATHERING CHECK") })
	end
end

-- The character -------------------------------------------------------------------------------------

function QL.ClassTrainerKey()
	local file
	if UnitClass then
		local ok, _, f = pcall(UnitClass, "player")
		if ok then file = f end
	end
	local name = file and CLASS_BY_FILE[file]
	return name and ("class:" .. name) or nil
end

function QL.ProfessionKey(name) return "prof:" .. name end

function QL.KnownProfessions()
	local out, seen = {}, {}
	local function add(name)
		if type(name) ~= "string" or seen[name] then return end
		for _, p in ipairs(QL.PROFESSIONS) do
			if p == name then seen[name] = true; out[#out + 1] = name end
		end
	end
	if GetProfessions and GetProfessionInfo then
		local ok, a, b, c, d, e = pcall(GetProfessions)
		if ok then
			for _, i in ipairs({ a, b, c, d, e }) do
				if i then
					local good, name = pcall(GetProfessionInfo, i)
					if good then add(name) end
				end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		local ok, n = pcall(GetNumSkillLines)
		for i = 1, (ok and n or 0) do
			local good, name, isHeader = pcall(GetSkillLineInfo, i)
			if good and not isHeader then add(name) end
		end
	end
	return out
end

-- The skill list as the client gives it (a plain read): { {name, header, expanded, rank} }; nil without
-- the API. A folded header hides the lines under it.
function QL.SkillLinesList()
	if not (GetNumSkillLines and GetSkillLineInfo) then return nil end
	local ok, n = pcall(GetNumSkillLines)
	if not (ok and type(n) == "number") then return nil end
	local out = {}
	for i = 1, n do
		local good, name, isHeader, isExpanded, rank = pcall(GetSkillLineInfo, i)
		if good then out[#out + 1] = { name = name, header = isHeader and true or false, expanded = isExpanded, rank = rank } end
	end
	return out
end

-- Spells that only a gatherer knows (any rank): the profession is there although the skill list may not
-- show it (a folded header, a name in another language)
local PROFESSION_SPELLS = {
	Herbalism = { 2366, 2368, 3570, 11993 },
	Mining = { 2575, 2576, 3564, 10248 },
}
local function spellKnown(id)
	local fn = rawget(_G, "IsPlayerSpell") or rawget(_G, "IsSpellKnown")
	if not fn then return false end
	local ok, v = pcall(fn, id)
	return ok and v == true
end
function QL.ProfessionBySpell(prof)
	for _, id in ipairs(PROFESSION_SPELLS[prof] or {}) do if spellKnown(id) then return true end end
	return false
end

-- Folded headers of the skill list are opened for a moment (and folded again) when a gathering
-- profession is not found otherwise: the lines under a folded header are not listed. At most once a
-- minute, never in combat; the events this causes are ours (QL.readingSkills).
local lastOpened = -1000
local function readOpened(put)
	if not (ExpandSkillHeader and CollapseSkillHeader and GetNumSkillLines and GetSkillLineInfo) then return end
	if InCombatLockdown and InCombatLockdown() then return end
	local t = GetTime and GetTime() or 0
	if t - lastOpened < 60 then return end
	lastOpened = t
	QL.readingSkills = true
	local folded = {}
	local ok, n = pcall(GetNumSkillLines)
	for i = (ok and n or 0), 1, -1 do
		local good, name, isHeader, isExpanded = pcall(GetSkillLineInfo, i)
		if good and isHeader and not isExpanded then
			folded[#folded + 1] = name
			pcall(ExpandSkillHeader, i)
		end
	end
	if #folded > 0 then
		local ok2, n2 = pcall(GetNumSkillLines)
		for i = 1, (ok2 and n2 or 0) do
			local good, name, isHeader, _, rank = pcall(GetSkillLineInfo, i)
			if good and not isHeader then put(name, rank) end
		end
		-- fold them again, bottom up
		local ok3, n3 = pcall(GetNumSkillLines)
		for i = (ok3 and n3 or 0), 1, -1 do
			local good, name, isHeader = pcall(GetSkillLineInfo, i)
			if good and isHeader then
				for _, f in ipairs(folded) do if f == name then pcall(CollapseSkillHeader, i); break end end
			end
		end
	end
	QL.readingSkills = nil
end

-- Skill of every profession the character has: { Mining = 75, ... } (English names); nil when the
-- client gives no skill list at all (then nothing is judged by skill). A gathering profession the
-- list does not show but a spell proves is in ranks._spell[name] (its skill unknown: shown unjudged).
function QL.ProfessionRanks()
	local ranks, listed = {}, false
	local function put(name, rank)
		if type(name) ~= "string" or type(rank) ~= "number" then return end
		for _, p in ipairs(QL.PROFESSIONS) do
			if p == name and rank > (ranks[name] or -1) then ranks[name] = rank end
		end
	end
	if GetProfessions and GetProfessionInfo then
		local ok, a, b, c, d, e, f = pcall(GetProfessions)
		if ok then
			listed = true
			for _, i in ipairs({ a, b, c, d, e, f }) do
				if i then
					local good, name, _, rank = pcall(GetProfessionInfo, i)
					if good then put(name, rank) end
				end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		local ok, n = pcall(GetNumSkillLines)
		if ok and type(n) == "number" then
			listed = true
			for i = 1, n do
				local good, name, isHeader, _, rank = pcall(GetSkillLineInfo, i)
				if good and not isHeader then put(name, rank) end
			end
		end
	end
	if not listed then return nil end
	-- a gathering profession the list lacks: the folded headers first, then the spell it teaches
	if not ranks.Herbalism or not ranks.Mining then readOpened(put) end
	for _, prof in ipairs({ "Herbalism", "Mining" }) do
		if not ranks[prof] and QL.ProfessionBySpell(prof) then
			ranks._spell = ranks._spell or {}
			ranks._spell[prof] = true
		end
	end
	return ranks
end

-- Nearest ------------------------------------------------------------------------------------------

-- Projected positions per category, kept for the player's map until it changes.
local projected = {}
QL.On("INDEX_READY", function() projected = {} end)
QL.Event("ZONE_CHANGED_NEW_AREA", function() projected = {} end)

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

local function entriesFor(key)
	local index = QL.index
	if not index or not index.services then return {} end
	if key == "classTrainer" then
		local k = QL.ClassTrainerKey()
		return k and index.services[k] or {}
	end
	if key == "profTrainer" then
		-- the trainers of the professions you know; none known yet: any profession trainer
		local profs = QL.KnownProfessions()
		if #profs == 0 then profs = QL.PROFESSIONS end
		local out = {}
		for _, p in ipairs(profs) do
			for _, e in ipairs(index.services[QL.ProfessionKey(p)] or {}) do out[#out + 1] = e end
		end
		return out
	end
	return index.services[key] or {}
end

function QL.NearestServices(key, count)
	count = count or 5
	local map, px, py = QL.PlayerPosition()
	if not map or not px then return {} end
	local w, h
	w, h = mapSize(map)
	if not w then return {} end
	local cacheKey = key .. "@" .. map
	if key == "profTrainer" then cacheKey = cacheKey .. "@" .. table.concat(QL.KnownProfessions(), ",") end
	local list = projected[cacheKey]
	if not list then
		list = {}
		for _, e in ipairs(entriesFor(key)) do
			local best
			for _, p in ipairs(QL.SpawnPoints(e[1], e[2])) do
				local x, y = QL.ProjectToMap(p.map, p.x, p.y, map)
				if x then
					list[#list + 1] = { kind = e[1], id = e[2], x = x * w, y = y * h, srcMap = p.map }
				else
					-- not on this map (another city, a map that does not hold it): by world position, when
					-- both are on one continent; the spot stays on its own map
					local inst, wx, wy = QL.WorldPoint(p.map, p.x, p.y)
					if inst then
						list[#list + 1] = { kind = e[1], id = e[2], inst = inst, wx = wx, wy = wy, srcMap = p.map,
							own = { map = p.map, x = p.x, y = p.y } }
					end
				end
			end
		end
		projected[cacheKey] = list
	end
	-- nearest spot per NPC, then the nearest NPCs
	local me = { px * w, py * h }
	local pinst, pwx, pwy = QL.WorldPoint(map, px, py)
	local best = {}
	for _, p in ipairs(list) do
		local d, spot
		if p.inst then
			if p.inst == pinst and pwx then
				d = math.sqrt((p.wx - pwx) ^ 2 + (p.wy - pwy) ^ 2)
				spot = p.own
			end
		else
			d = math.sqrt((p.x - me[1]) ^ 2 + (p.y - me[2]) ^ 2)
			spot = { map = map, x = p.x / w, y = p.y / h }
		end
		local k = p.kind .. p.id
		if d and (not best[k] or d < best[k].dist) then best[k] = { kind = p.kind, id = p.id, dist = d, srcMap = p.srcMap, spot = spot } end
	end
	local out = {}
	for _, b in pairs(best) do out[#out + 1] = b end
	table.sort(out, function(a, b)
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)
	for i = #out, count + 1, -1 do out[i] = nil end
	for _, b in ipairs(out) do
		local get = b.kind == "npc" and QL.N or QL.O
		b.name = get(b.id, "name") or "?"
		b.sub = b.kind == "npc" and QL.N(b.id, "subName") or nil
		b.mapName = QL.MapName(b.srcMap)
	end
	return out
end

-- /ql npc [id]: what the quest database holds on a creature (the target's by default) and which service
-- categories it lands in, so a trainer or vendor the Where? bar misses can be traced.
function QL.NpcDebug(arg)
	local id = tonumber(arg)
	if not id and type(arg) == "string" and arg ~= "" and QL.SearchNpcs then
		local ok, rows = pcall(QL.SearchNpcs, arg)
		if ok and type(rows) == "table" and rows[1] then id = rows[1].id end
	end
	if not id and UnitGUID then
		local ok, guid = pcall(UnitGUID, "target")
		if ok and type(guid) == "string" then id = tonumber(select(6, strsplit("-", guid))) end
	end
	if not id then QL.Chat("/ql npc [id]: target a creature or give its number."); return end
	local name, sub, flags, fr = QL.N(id, "name"), QL.N(id, "subName"), QL.N(id, "npcFlags"), QL.N(id, "friendlyToFaction")
	QL.Chat(("npc %d %s · subName [%s] · npcFlags %s · friendlyToFaction [%s]"):format(
		id, tostring(name), tostring(sub), tostring(flags), tostring(fr)))
	local cats = QL.ClassifyNpc(flags, sub, name)
	QL.Chat("categories: " .. (#cats > 0 and table.concat(cats, ", ") or "none")
		.. " · friendly to you: " .. tostring(friendly(id)))
	local spawns = QL.N(id, "spawns")
	local n = 0
	if type(spawns) == "table" then for _ in pairs(spawns) do n = n + 1 end end
	QL.Chat("spawn zones: " .. n)
	-- where the database puts it: the raw spawn lists (area id, how many, the first spot 0-100) and the map
	-- spots they turn into (uiMap id, 0-1), so a creature that is not where the arrow says can be traced
	if type(spawns) == "table" then
		for area, list in pairs(spawns) do
			local first = type(list) == "table" and list[1]
			local zoneName = QL.AreaName and QL.AreaName(area) or nil
			QL.Chat(("  area %s%s: %d spots, first %s, %s"):format(tostring(area), zoneName and (" (" .. tostring(zoneName) .. ")") or "",
				type(list) == "table" and #list or 0, type(first) == "table" and tostring(first[1]) or "?",
				type(first) == "table" and tostring(first[2]) or "?"))
		end
	end
	for i, p in ipairs(QL.SpawnPoints("npc", id)) do
		if i > 3 then break end
		QL.Chat(("  map %s at %.3f, %.3f"):format(tostring(p.map), tonumber(p.x) or 0, tonumber(p.y) or 0))
	end
	for _, k in ipairs(cats) do
		local list = QL.index and QL.index.services and QL.index.services[k]
		local near = QL.NearestServices and QL.NearestServices(k, 3) or {}
		local first = near[1]
		QL.Chat(("%s: %d in the index · %d found near you%s"):format(k, list and #list or 0, #near,
			first and (" · nearest " .. tostring(first.name) .. " " .. math.floor(first.dist or 0) .. " yd") or ""))
	end
	local map = QL.PlayerPosition and QL.PlayerPosition()
	QL.Chat("your map: " .. tostring(map))
end

-- What the "more" panel's details say of a category: its nearest creature (name, subtitle, distance, zone
-- name) and how many creatures the index holds for it. Cheap after the first call per map.
function QL.ServiceBrief(key)
	local count = #entriesFor(key)
	local first = QL.NearestServices(key, 1)[1]
	if not first then return { count = count } end
	return { name = first.name, sub = first.sub, dist = first.dist, mapName = first.mapName, count = count }
end
