-- QuestLineage: new skills and upgrades, and whether they are on your action bars.
-- After a class trainer visit (or anything that teaches a spell) QuestLineage compares your spellbook
-- with the one it kept last time: a new skill, or a higher rank of a skill you had. When the trainer
-- window closes a window lists what you learned, shows an upgrade next to the rank it replaces (mana,
-- cooldown, cast time, range and the numbers in the text, old -> new) and checks the action bars: the
-- old rank still on a bar -> "Replace" puts the new one in that slot; a new skill on no bar -> "Place"
-- puts it in the first free slot of the bars you see. Nothing is placed without a click, unless
-- spellsAutoReplace (off) is on, and only a slot that holds nothing or the old rank of the same skill is
-- ever written. Macros and stance bars are not looked into. The client's spellbook / action bar calls are
-- all guarded: /ql spells test says which ones this build has.
-- Settings (Options page "Level up"): spellsCheck (on), spellsRemind (on: at login, what you learned and
-- never put on a bar), spellsAutoReplace (off).
--   QL.ReadSpellbook() -> { {id, name, rank, icon, passive} }     QL.SpellMap(list) -> { [name] = {rank, id, icon} }
--   QL.SpellChanges(prevMap, curMap) -> { {name, id, rank, oldRank, oldId, new} }              (pure)
--   QL.SpellBars() -> { [slot] = {type, id, name} }      QL.SpellFreeSlots(bars) -> { {slot, bar} }
--   QL.SpellBarStatus(change, bars, free) -> { status = onBar | old | none, slots, free }        (pure)
--   QL.SpellFacts(id), QL.SpellDiff(old, new), QL.SpellDescDiff(oldText, newText, mark)         (pure apart from the client)
--   QL.PlaceSpell(id, slot) -> ok, reason     QL.SpellsScan()     QL.ShowSpells(auto)     test hooks QL.spellsWindow, QL.spellsShown

local ADDON, QL = ...
local L = QL.L

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or ""
	return tostring(name) .. "-" .. tostring(realm)
end

-- a table kept per character in the saved variables
local function mine(field)
	local db = QuestLineageDB
	if type(db) ~= "table" then return nil end
	db[field] = type(db[field]) == "table" and db[field] or {}
	local key = charKey()
	db[field][key] = type(db[field][key]) == "table" and db[field][key] or {}
	return db[field][key]
end

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d, e, f = pcall(fn, ...)
	if ok then return a, b, c, d, e, f end
	return nil
end

local function strip(s)
	s = tostring(s or "")
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " ")
	return s
end

-- The client's spell data ------------------------------------------------------------------------------

local function spellInfo(id)
	local CS = C_Spell
	if CS and CS.GetSpellInfo then
		local i = call(CS.GetSpellInfo, id)
		if type(i) == "table" and i.name then
			return { name = i.name, icon = i.iconID or i.originalIconID, castTime = i.castTime, minRange = i.minRange, maxRange = i.maxRange }
		end
	end
	if GetSpellInfo then
		local name, _, icon, castTime, minRange, maxRange = call(GetSpellInfo, id)
		if name then return { name = name, icon = icon, castTime = castTime, minRange = minRange, maxRange = maxRange } end
	end
	return nil
end

local function spellRank(id)
	local sub = call(C_Spell and C_Spell.GetSpellSubtext, id) or call(GetSpellSubtext, id)
	return tonumber(tostring(sub or ""):match("(%d+)"))
end

-- The spellbook: class tabs only (the first tab is General, with the professions), no passives.
function QL.ReadSpellbook()
	local out = {}
	local function add(id, passive)
		if type(id) ~= "number" then return end
		local info = spellInfo(id)
		if not (info and info.name) then return end
		out[#out + 1] = { id = id, name = info.name, rank = spellRank(id), icon = info.icon, passive = passive and true or false }
	end
	local SB = C_SpellBook
	if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo then
		local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
		local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1
		for line = 2, tonumber(call(SB.GetNumSpellBookSkillLines)) or 0 do
			local li = call(SB.GetSpellBookSkillLineInfo, line)
			if type(li) == "table" and not li.isGuild and not (li.offSpecID and li.offSpecID ~= 0) then
				local first = tonumber(li.itemIndexOffset) or 0
				for i = first + 1, first + (tonumber(li.numSpellBookItems) or 0) do
					local it = call(SB.GetSpellBookItemInfo, i, bank)
					if type(it) == "table" and (it.itemType == nil or it.itemType == spellType) and not it.isOffSpec then
						add(it.spellID or it.actionID, it.isPassive)
					end
				end
			end
		end
	elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemInfo then
		for tab = 2, tonumber(call(GetNumSpellTabs)) or 0 do
			local _, _, offset, count = call(GetSpellTabInfo, tab)
			offset, count = tonumber(offset) or 0, tonumber(count) or 0
			for i = offset + 1, offset + count do
				local kind, id = call(GetSpellBookItemInfo, i, "spell")
				if kind == "SPELL" then add(id, call(IsPassiveSpell, i, "spell")) end
			end
		end
	end
	return out
end

-- name -> the highest rank known (passives left out)
function QL.SpellMap(list)
	local map = {}
	for _, s in ipairs(list or {}) do
		if not s.passive then
			local cur = map[s.name]
			if not cur or (s.rank or 0) > (cur.rank or 0) then map[s.name] = { rank = s.rank, id = s.id, icon = s.icon } end
		end
	end
	return map
end

-- Pure: what is new in cur against prev: a name not there before, or a higher rank of one that was.
function QL.SpellChanges(prev, cur)
	local out = {}
	for name, c in pairs(cur or {}) do
		local p = prev and prev[name]
		if not p then
			out[#out + 1] = { name = name, id = c.id, rank = c.rank, icon = c.icon, new = true }
		elseif (c.rank or 0) > (p.rank or 0) then
			out[#out + 1] = { name = name, id = c.id, rank = c.rank, icon = c.icon, oldRank = p.rank, oldId = p.id }
		end
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

-- The action bars -------------------------------------------------------------------------------------------

-- the bars a free slot may come from (only those on screen), by their slot numbers
local BAR_SLOTS = {
	{ first = 1, last = 12, name = "Main bar" },
	{ first = 61, last = 72, name = "Bottom left bar", frame = "MultiBarBottomLeft" },
	{ first = 49, last = 60, name = "Bottom right bar", frame = "MultiBarBottomRight" },
	{ first = 25, last = 36, name = "Right bar", frame = "MultiBarRight" },
	{ first = 37, last = 48, name = "Right bar 2", frame = "MultiBarLeft" },
}

local function barShown(def)
	if not def.frame then return true end
	local f = rawget(_G, def.frame)
	if type(f) ~= "table" or not f.IsShown then return false end
	return call(f.IsShown, f) and true or false
end

function QL.SpellBarName(slot)
	local visible = QL.SpellVisibleSlots()
	for _, v in ipairs(visible or {}) do
		if v.slot == slot then return L(v.bar), v.n end
	end
	for _, def in ipairs(BAR_SLOTS) do
		if slot >= def.first and slot <= def.last then return L(def.name), slot - def.first + 1 end
	end
	return L("Action bar"), slot
end

-- every slot that holds something: { type, id, name } (a spell's name for "spell" slots)
function QL.SpellBars()
	local bars = {}
	if not GetActionInfo then return bars end
	for slot = 1, 120 do
		local kind, id = call(GetActionInfo, slot)
		if kind then
			local name
			if kind == "spell" and type(id) == "number" then
				local info = spellInfo(id)
				name = info and info.name
			end
			bars[slot] = { type = kind, id = id, name = name }
		end
	end
	return bars
end

-- The slots whose buttons you can actually see: the game's own action buttons that are shown and not
-- faded out, each with the slot it stands for (its `action`, which follows the bar's page and stance).
-- A bar addon that draws its own buttons over these keeps their frames, so a hidden or invisible bar is
-- not offered. nil when no such button is visible (then the bars' slot numbers are all there is).
local BUTTON_BARS = {
	{ prefix = "ActionButton", name = "Main bar", first = 1 },
	{ prefix = "MultiBarBottomLeftButton", name = "Bottom left bar", first = 61 },
	{ prefix = "MultiBarBottomRightButton", name = "Bottom right bar", first = 49 },
	{ prefix = "MultiBarRightButton", name = "Right bar", first = 25 },
	{ prefix = "MultiBarLeftButton", name = "Right bar 2", first = 37 },
}

function QL.SpellVisibleSlots()
	local out, seen = {}, {}
	for _, def in ipairs(BUTTON_BARS) do
		for i = 1, 12 do
			local b = rawget(_G, def.prefix .. i)
			if type(b) == "table" and b.IsVisible and call(b.IsVisible, b) then
				local alpha = b.GetEffectiveAlpha and call(b.GetEffectiveAlpha, b) or 1
				local slot = tonumber(b.action)
				if not slot and b.GetAttribute then slot = tonumber(call(b.GetAttribute, b, "action")) end
				if (alpha or 1) > 0.05 and slot and slot >= 1 and slot <= 120 and not seen[slot] then
					seen[slot] = true
					out[#out + 1] = { slot = slot, bar = def.name, n = i }
				end
			end
		end
	end
	if #out == 0 then return nil end
	return out
end

-- empty slots to put a skill in, in order: { {slot, bar} }. The buttons you can see; when none can be told
-- apart, the slot numbers of the bars that are shown.
function QL.SpellFreeSlots(bars)
	local out = {}
	local visible = QL.SpellVisibleSlots()
	if visible then
		for _, v in ipairs(visible) do
			if not (bars and bars[v.slot]) then out[#out + 1] = { slot = v.slot, bar = v.bar, n = v.n } end
		end
		return out
	end
	for _, def in ipairs(BAR_SLOTS) do
		if barShown(def) then
			for slot = def.first, def.last do
				if not (bars and bars[slot]) then out[#out + 1] = { slot = slot, bar = def.name } end
			end
		end
	end
	return out
end

-- Pure: where a change stands on the bars.
--   onBar: the new rank is on a bar (slots)       old: an older rank sits in slots (put the new one there)
--   none: not on any bar (free = the first free slot, nil when the visible bars are full)
function QL.SpellBarStatus(change, bars, free)
	local same, older = {}, {}
	for slot, a in pairs(bars or {}) do
		if a.type == "spell" and a.name == change.name then
			if a.id == change.id then same[#same + 1] = slot else older[#older + 1] = slot end
		end
	end
	table.sort(same); table.sort(older)
	if #same > 0 then return { status = "onBar", slots = same } end
	if #older > 0 then return { status = "old", slots = older } end
	return { status = "none", slots = {}, free = free and free[1] or nil }
end

-- Put a spell in a slot. Only an empty slot, or one that holds another rank of the same skill. Not in
-- combat. Checked afterwards: true or false, reason (combat | occupied | api | failed).
function QL.PlaceSpell(id, slot)
	if type(id) ~= "number" or type(slot) ~= "number" then return false, "api" end
	if InCombatLockdown and InCombatLockdown() then return false, "combat" end
	local pick = (C_Spell and C_Spell.PickupSpell) or PickupSpell
	if not (pick and PlaceAction and GetActionInfo) then return false, "api" end
	local info = spellInfo(id)
	local kind, cur = call(GetActionInfo, slot)
	if kind then
		local curInfo = kind == "spell" and spellInfo(cur) or nil
		if not (curInfo and info and curInfo.name == info.name) then return false, "occupied" end
	end
	if ClearCursor then call(ClearCursor) end
	call(pick, id)
	call(PlaceAction, slot)
	if ClearCursor then call(ClearCursor) end
	local k2, id2 = call(GetActionInfo, slot)
	if k2 == "spell" and id2 == id then return true end
	return false, "failed"
end

-- Comparing two ranks ---------------------------------------------------------------------------------------

function QL.SpellFacts(id)
	local info = spellInfo(id)
	if not info then return nil end
	local f = { id = id, name = info.name, icon = info.icon, rank = spellRank(id) }
	if type(info.castTime) == "number" then f.cast = info.castTime / 1000 end
	if type(info.maxRange) == "number" and info.maxRange > 0 then f.range = info.maxRange end
	local costs = call(C_Spell and C_Spell.GetSpellPowerCost, id) or call(GetSpellPowerCost, id)
	if type(costs) == "table" and type(costs[1]) == "table" then
		f.cost = costs[1].cost
		f.costType = costs[1].name or costs[1].type
	end
	local cd = call(GetSpellBaseCooldown, id)
	if type(cd) == "number" and cd > 0 then f.cooldown = cd / 1000 end
	local desc = call(C_Spell and C_Spell.GetSpellDescription, id) or call(GetSpellDescription, id)
	if type(desc) == "string" and desc ~= "" then f.desc = strip(desc) end
	f.level = call(C_Spell and C_Spell.GetSpellLevelLearned, id) or call(GetSpellLevelLearned, id)
	if f.level == 0 then f.level = nil end
	return f
end

local function num(v)
	if type(v) ~= "number" then return tostring(v) end
	if v == math.floor(v) then return tostring(v) end
	return ("%.1f"):format(v)
end

local function castText(v) return v == 0 and L("Instant") or (num(v) .. " " .. L("sec")) end

-- the facts as readable pieces: { { label, text } }
local function factList(f)
	local out = {}
	if f.cost and f.cost > 0 then out[#out + 1] = { label = f.costType or L("Cost"), value = f.cost, text = num(f.cost) } end
	if f.cooldown then out[#out + 1] = { label = L("Cooldown"), value = f.cooldown, text = num(f.cooldown) .. " " .. L("sec") } end
	if f.cast then out[#out + 1] = { label = L("Cast"), value = f.cast, text = castText(f.cast) } end
	if f.range then out[#out + 1] = { label = L("Range"), value = f.range, text = num(f.range) .. " " .. L("yd") } end
	if f.level then out[#out + 1] = { label = L("Level"), value = f.level, text = num(f.level) } end
	return out
end

-- Pure: the facts that differ between two ranks: { { label, from, to } } (a fact only one of them has is
-- not compared: it is not known to have changed).
function QL.SpellDiff(old, new)
	local out = {}
	if not (old and new) then return out end
	local ofacts = {}
	for _, x in ipairs(factList(old)) do ofacts[x.label] = x end
	for _, x in ipairs(factList(new)) do
		local o = ofacts[x.label]
		if o and o.value ~= x.value then out[#out + 1] = { label = x.label, from = o.text, to = x.text } end
	end
	return out
end

function QL.SpellFactLines(f)
	local out = {}
	for _, x in ipairs(factList(f or {})) do out[#out + 1] = x.label .. " " .. x.text end
	return out
end

local function numbers(s)
	local t = {}
	for n in tostring(s):gmatch("%d+%.?%d*") do t[#t + 1] = n end
	return t
end

-- Pure: the new rank's text with every number that differs from the old rank's marked (mark(old, new)).
-- When the two texts do not hold the same count of numbers they cannot be lined up: the plain new text.
-- -> text, how many changed
function QL.SpellDescDiff(oldText, newText, mark)
	newText = strip(newText)
	if not oldText or oldText == "" then return newText, 0 end
	oldText = strip(oldText)
	local o, n = numbers(oldText), numbers(newText)
	if #o ~= #n then return newText, 0 end
	mark = mark or function(a, b) return a .. " > " .. b end
	local i, changed = 0, 0
	local out = newText:gsub("%d+%.?%d*", function(x)
		i = i + 1
		if o[i] ~= x then changed = changed + 1; return mark(o[i], x) end
	end)
	return out, changed
end

-- What was learned, and where it stands ------------------------------------------------------------------

local function pendingList() return mine("spellPending") end
local function ignored() return mine("spellIgnored") end

local function addPending(change)
	local list = pendingList()
	if not list then return end
	for i, c in ipairs(list) do
		if c.name == change.name then
			if (change.rank or 0) >= (c.rank or 0) then
				change.oldRank, change.oldId, change.new = c.oldRank, c.oldId, c.new
				table.remove(list, i)
				break
			end
			return
		end
	end
	list[#list + 1] = { name = change.name, id = change.id, rank = change.rank, icon = change.icon, oldRank = change.oldRank, oldId = change.oldId, new = change.new, fresh = true }
end

-- Compare the spellbook with the one kept last time. The first time only keeps it. -> the changes
function QL.SpellsScan()
	local snap = mine("spellSnap")
	if not snap then return {} end
	local book = QL.ReadSpellbook()
	if #book == 0 then return {} end -- not loaded yet
	local cur = QL.SpellMap(book)
	local first = next(snap) == nil
	local changes = first and {} or QL.SpellChanges(snap, cur)
	local db = QuestLineageDB
	db.spellSnap[charKey()] = cur
	for _, c in ipairs(changes) do addPending(c) end
	return changes
end

-- the pending entries with their place on the bars: { { change, status } }
function QL.SpellsReview()
	local list, out = pendingList(), {}
	if not list then return out end
	local skip = ignored() or {}
	local bars = QL.SpellBars()
	local free = QL.SpellFreeSlots(bars)
	for _, c in ipairs(list) do
		if not skip[c.name] then out[#out + 1] = { change = c, status = QL.SpellBarStatus(c, bars, free) } end
	end
	return out
end

local function reason(r)
	if r == "combat" then return L("Not in combat.") end
	if r == "occupied" then return L("That slot holds something else now.") end
	if r == "api" then return L("This client does not let QuestLineage place skills: drag it there yourself.") end
	return L("The game did not take it: drag it there yourself.")
end

-- put one item's spell where its status says; -> ok
local function apply(item, quiet)
	local s, c = item.status, item.change
	local ok, why = true, nil
	if s.status == "old" then
		for _, slot in ipairs(s.slots) do
			local o, w = QL.PlaceSpell(c.id, slot)
			if not o then ok, why = false, w end
		end
	elseif s.status == "none" and s.free then
		ok, why = QL.PlaceSpell(c.id, s.free.slot)
	else
		return false
	end
	if not ok and not quiet then QL.Print(reason(why), "warn") end
	if ok and not quiet then
		local slot = s.status == "old" and s.slots[1] or (s.free and s.free.slot)
		if slot then
			local bar, n = QL.SpellBarName(slot)
			QL.Print(L("%s placed: %s, button %d."):format(c.name, bar, n), "success")
		end
	end
	return ok
end
QL.SpellApplyItem = apply

-- The window --------------------------------------------------------------------------------------------------

local win
local W, H, ROW_H = 560, 560, 112
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function newRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Frame", nil, parent)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, C.row)
	r.iconBg = r:CreateTexture(nil, "ARTWORK")
	r.iconBg:SetTexture(T.WHITE)
	r.iconBg:SetSize(40, 40)
	r.iconBg:SetPoint("TOPLEFT", 10, -10)
	T.Color(r.iconBg, C.line)
	r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
	r.icon:SetSize(38, 38)
	r.icon:SetPoint("CENTER", r.iconBg, "CENTER")
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = T.Text(r, 13, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", r.iconBg, "TOPRIGHT", 10, -1)
	r.name:SetPoint("RIGHT", r, "RIGHT", -130, 0)
	r.name:SetJustifyH("LEFT")
	r.rank = T.Text(r, 11, C.muted)
	r.rank:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
	r.rank:SetPoint("RIGHT", r, "RIGHT", -130, 0)
	r.rank:SetJustifyH("LEFT")
	r.status = T.Text(r, 11, C.muted, nil, true)
	r.status:SetPoint("TOPLEFT", r.rank, "BOTTOMLEFT", 0, -3)
	r.status:SetPoint("RIGHT", r, "RIGHT", -130, 0)
	r.status:SetJustifyH("LEFT")
	r.facts = T.Text(r, 10, C.text)
	r.facts:SetPoint("TOPLEFT", r, "TOPLEFT", 10, -58)
	r.facts:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.facts:SetJustifyH("LEFT")
	r.desc = T.Text(r, 10, C.dim)
	r.desc:SetPoint("TOPLEFT", r.facts, "BOTTOMLEFT", 0, -4)
	r.desc:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.desc:SetJustifyH("LEFT")
	if r.desc.SetWordWrap then r.desc:SetWordWrap(true) end
	r.act = T.Button(r, 112, 26)
	r.act:SetPoint("TOPRIGHT", -10, -10)
	r.act:SetScript("OnClick", function()
		if r.item and apply(r.item) then QL.RefreshSpellsWindow() else QL.RefreshSpellsWindow() end
	end)
	r.skip = T.Button(r, 112, 22)
	r.skip:SetPoint("TOPRIGHT", -10, -42)
	r.skip:SetScript("OnClick", function()
		if not r.item then return end
		local skip = ignored()
		if skip then skip[r.item.change.name] = true end
		QL.RefreshSpellsWindow()
	end)
	r.hit = CreateFrame("Frame", nil, r)
	r.hit:SetAllPoints(r.iconBg)
	r.hit:EnableMouse(true)
	r.hit:SetScript("OnEnter", function()
		local it = r.item
		if not it then return end
		local tip = QL.Tip()
		tip:SetOwner(r.hit, "ANCHOR_RIGHT")
		tip:AddLine(it.change.name .. (it.change.rank and ("  " .. L("Rank %d"):format(it.change.rank)) or ""), 1, 1, 1)
		if it.status.status == "old" then
			local bar, n = QL.SpellBarName(it.status.slots[1])
			tip:AddLine(L("The old rank is on %s, slot %d."):format(bar, n), 0.85, 0.87, 0.92)
		end
		tip:Show()
	end)
	r.hit:SetScript("OnLeave", function() QL.Tip():Hide() end)
	return r
end

local function buildWindow()
	local T = QL.Theme
	local C = T.C
	local f = CreateFrame("Frame", "QuestLineageNewSpells", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 40)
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
	f.stripe = f:CreateTexture(nil, "ARTWORK")
	f.stripe:SetTexture(T.WHITE)
	f.stripe:SetPoint("TOPLEFT", 1, -1); f.stripe:SetPoint("TOPRIGHT", -1, -1)
	f.stripe:SetHeight(3)
	T.Gradient(f.stripe, "HORIZONTAL", C.accent, C.accent2)
	f.ring = f:CreateTexture(nil, "ARTWORK")
	f.ring:SetTexture(T.WHITE)
	f.ring:SetSize(50, 50)
	f.ring:SetPoint("TOPLEFT", 16, -18)
	f.emblem = f:CreateTexture(nil, "ARTWORK", nil, 2)
	f.emblem:SetSize(46, 46)
	f.emblem:SetPoint("CENTER", f.ring, "CENTER")
	f.kicker = T.Text(f, 10, C.muted, nil, true)
	f.kicker:SetPoint("TOPLEFT", f.ring, "TOPRIGHT", 14, -3)
	f.title = T.Text(f, 18, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -4)
	f.sub = T.Text(f, 11, C.dim)
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
	f.sub:SetPoint("RIGHT", f, "RIGHT", -40, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", 16, -84)
	f.scroll:SetPoint("BOTTOMRIGHT", -16, 60)
	f.rows = {}
	f.empty = T.Text(f.scroll.child, 12, C.muted)
	f.empty:SetPoint("TOPLEFT", 4, -8)
	f.empty:SetWidth(W - 48)
	f.empty:SetJustifyH("LEFT")
	if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
	local foot = f:CreateTexture(nil, "BORDER")
	foot:SetTexture(T.WHITE)
	foot:SetHeight(1)
	foot:SetPoint("BOTTOMLEFT", 1, 52); foot:SetPoint("BOTTOMRIGHT", -1, 52)
	T.Color(foot, C.lineSoft)
	f.all = T.Button(f, 230, 30)
	f.all:SetPoint("BOTTOMLEFT", 16, 12)
	f.all:SetActive(true)
	f.all:SetScript("OnClick", function()
		for _, item in ipairs(QL.SpellsReview()) do
			if item.status.status ~= "onBar" then apply(item, true) end
		end
		QL.RefreshSpellsWindow()
	end)
	f.settings = T.Button(f, 120, 30)
	f.settings:SetPoint("BOTTOMRIGHT", -16, 12)
	f.settings:SetScript("OnClick", function()
		f:Hide()
		if QL.OpenOptions then QL.OpenOptions("trainer") end
	end)
	-- closing it ends the review: what was not put on a bar is not asked again
	f:SetScript("OnHide", function()
		local list = pendingList()
		if list then for i = #list, 1, -1 do list[i] = nil end end
	end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageNewSpells") end
	return f
end

function QL.RefreshSpellsWindow()
	if not win or not win:IsShown() then return end
	local T = QL.Theme
	local C = T.C
	local cls = QL.PlayerClass and QL.PlayerClass() or { name = "?", color = { 1, 1, 1 } }
	local cc = cls.color
	local level = UnitLevel and tonumber(UnitLevel("player")) or 0
	T.Gradient(win.wash, "VERTICAL", { cc[1], cc[2], cc[3], 0 }, { cc[1], cc[2], cc[3], 0.16 })
	T.Color(win.ring, { cc[1], cc[2], cc[3], 0.55 })
	if cls.coords then
		win.emblem:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
		win.emblem:SetTexCoord(unpack(cls.coords))
	else
		win.emblem:SetTexture(QUESTION)
		win.emblem:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	T.Glow(win, { cc[1], cc[2], cc[3] })
	win.kicker:SetText(T.Hex(cc) .. tostring(cls.name or "?"):upper() .. "|r  ·  " .. L("LEVEL %d"):format(level))
	win.title:SetText(L("New skills"))
	win.all:SetLabel(L("Put them all on the bars"))
	win.settings:SetLabel(L("Settings"))
	for _, r in ipairs(win.rows) do r:Hide() end
	local items = QL.SpellsReview()
	local up, new, todo = 0, 0, 0
	for _, it in ipairs(items) do
		if it.change.new then new = new + 1 else up = up + 1 end
		if it.status.status ~= "onBar" then todo = todo + 1 end
	end
	if #items == 0 then
		win.sub:SetText("")
		win.empty:SetText(T.Hex(C.text) .. L("Nothing new to check.") .. "|r\n\n" .. L("After you learn a skill or a new rank, this window lists it and checks your action bars."))
		win.empty:Show()
		win.scroll:SetContentHeight(120)
		win.all:SetShown(false)
		QL.spellsShown = { count = 0 }
		return
	end
	win.empty:Hide()
	win.all:SetShown(todo > 0)
	win.sub:SetText(L("%d new · %d upgraded · %d to put on a bar"):format(new, up, todo))
	local y = 0
	local width = W - 32 - 8
	local mark = function(a, b) return T.Hex(C.muted) .. a .. " > |r" .. T.Hex(C.accent) .. b .. "|r" end
	local shown = {}
	for i, it in ipairs(items) do
		local r = win.rows[i]
		if not r then r = newRow(win.scroll.child); win.rows[i] = r end
		r.item = it
		local c, s = it.change, it.status
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		r:SetWidth(width)
		r.icon:SetTexture(c.icon or QUESTION)
		r.name:SetText(c.name)
		r.rank:SetText(c.new and (c.rank and (L("New") .. "  ·  " .. L("Rank %d"):format(c.rank)) or L("New"))
			or ((c.oldRank and L("Rank %d"):format(c.oldRank) or "?") .. "  >  " .. T.Hex(C.accent) .. (c.rank and L("Rank %d"):format(c.rank) or "?") .. "|r"))
		-- where it stands on the bars
		local label, color, button
		if s.status == "onBar" then
			local bar, n = QL.SpellBarName(s.slots[1])
			label, color = L("On your bar: %s, slot %d"):format(bar, n), T.STATUS.done
		elseif s.status == "old" then
			local bar, n = QL.SpellBarName(s.slots[1])
			label, color, button = L("The old rank is still on %s, slot %d"):format(bar, n), C.accent, L("Replace")
		elseif s.free then
			local bar, n = QL.SpellBarName(s.free.slot)
			label, color, button = L("Not on a bar · free: %s, slot %d"):format(bar, n), C.accent, L("Place")
		else
			label, color = L("Not on a bar, and the bars you see are full"), C.danger
		end
		r.status:SetText(label)
		r.status:SetTextColor(color[1], color[2], color[3], 1)
		r.act:SetShown(button ~= nil)
		if button then r.act:SetLabel(button); r.act:SetActive(true) end
		r.skip:SetLabel(L("Skip"))
		r.skip:SetShown(s.status ~= "onBar")
		-- the facts: the change against the old rank, else the skill's own
		local nf = QL.SpellFacts(c.id)
		local of = c.oldId and QL.SpellFacts(c.oldId)
		local lines, descText = {}, nil
		if nf and of then
			for _, d in ipairs(QL.SpellDiff(of, nf)) do
				lines[#lines + 1] = d.label .. "  " .. T.Hex(C.muted) .. d.from .. " > |r" .. T.Hex(C.accent) .. d.to .. "|r"
			end
			if #lines == 0 then lines[1] = T.Hex(C.dim) .. L("Cost, cooldown and range are the same.") .. "|r" end
			descText = nf.desc and QL.SpellDescDiff(of.desc, nf.desc, mark)
		elseif nf then
			lines = QL.SpellFactLines(nf)
			descText = nf.desc
		end
		r.facts:SetText(table.concat(lines, "   ·   "))
		r.desc:SetText(descText or "")
		r:Show()
		y = y + ROW_H + 6
		shown[#shown + 1] = { name = c.name, status = s.status, slots = s.slots, free = s.free and s.free.slot or nil }
	end
	win.scroll:SetContentHeight(y + 4)
	QL.spellsShown = { count = #items, todo = todo, items = shown }
end

function QL.ShowSpells(auto)
	if not CreateFrame then return nil end
	if not win then win = buildWindow() end
	QL.spellsWindow = win
	win.auto = auto and true or false
	win:Show()
	QL.RefreshSpellsWindow()
	return win
end

function QL.ToggleSpells()
	if win and win:IsShown() then win:Hide() else QL.ShowSpells(false) end
end

-- /ql spells demo: the window as if you had just learned something, made from your own spellbook: up to
-- two skills of which the book holds an older rank too (shown as upgrades) and up to two skills on no bar
-- (shown as new). Nothing is changed or kept: closing the window ends it.
function QL.SpellsDemo()
	local list = pendingList()
	if not list then return nil end
	for i = #list, 1, -1 do list[i] = nil end
	local byName = {}
	for _, s in ipairs(QL.ReadSpellbook()) do
		if not s.passive then
			byName[s.name] = byName[s.name] or {}
			table.insert(byName[s.name], s)
		end
	end
	local names = {}
	for name in pairs(byName) do names[#names + 1] = name end
	table.sort(names)
	local bars = QL.SpellBars()
	local ups, news = 0, 0
	for _, name in ipairs(names) do
		local ranks = byName[name]
		table.sort(ranks, function(a, b) return (a.rank or 0) < (b.rank or 0) end)
		local hi, lo = ranks[#ranks], ranks[#ranks - 1]
		if lo and (lo.rank or 0) < (hi.rank or 0) and ups < 2 then
			ups = ups + 1
			list[#list + 1] = { name = name, id = hi.id, rank = hi.rank, icon = hi.icon, oldRank = lo.rank, oldId = lo.id, fresh = true }
		elseif news < 2 and QL.SpellBarStatus({ name = name, id = hi.id }, bars, nil).status == "none" then
			news = news + 1
			list[#list + 1] = { name = name, id = hi.id, rank = hi.rank, icon = hi.icon, new = true, fresh = true }
		end
	end
	QL.ShowSpells(false)
	return #list
end

-- /ql spells test: what this client has
function QL.SpellsTest()
	local function has(v) return v and "yes" or "no" end
	QL.Chat(("spellbook: C_SpellBook %s · tabs API %s · GetSpellInfo %s · C_Spell.GetSpellInfo %s"):format(
		has(C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines), has(GetNumSpellTabs), has(GetSpellInfo), has(C_Spell and C_Spell.GetSpellInfo)))
	QL.Chat(("bars: GetActionInfo %s · PlaceAction %s · PickupSpell %s · description %s · base cooldown %s · power cost %s"):format(
		has(GetActionInfo), has(PlaceAction), has((C_Spell and C_Spell.PickupSpell) or PickupSpell),
		has((C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription), has(GetSpellBaseCooldown),
		has((C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost)))
	local book = QL.ReadSpellbook()
	local bars = QL.SpellBars()
	local n = 0
	for _ in pairs(bars) do n = n + 1 end
	local vis = QL.SpellVisibleSlots()
	QL.Chat(("action buttons you can see: %s"):format(vis and (#vis .. " (" .. vis[1].bar .. " button " .. vis[1].n .. " = slot " .. vis[1].slot .. ")") or "none found: the bars' slot numbers are used"))
	QL.Chat(("spells read: %d · slots in use: %d · free on the bars you see: %d · learned and kept: %d"):format(
		#book, n, #QL.SpellFreeSlots(bars), (function() local c = 0; for _ in pairs(mine("spellSnap") or {}) do c = c + 1 end; return c end)()))
end

-- When ----------------------------------------------------------------------------------------------------------

local trainerOpen, showWait = false, false

local function blocked()
	if type(QuestLineageDB) == "table" and not QuestLineageDB.tourDone then return true end
	if QL.tourShown then return true end
	if QL.whatsNewWindow and QL.whatsNewWindow.IsShown and QL.whatsNewWindow:IsShown() then return true end
	return false
end

-- open the window when there is something to say (fresh news, or an earlier one not on a bar yet)
local function maybeShow()
	if QL.DB().spellsCheck == false then return end
	if trainerOpen or blocked() then return end
	if InCombatLockdown and InCombatLockdown() then showWait = true; return end
	local items = QL.SpellsReview()
	local say = false
	for _, it in ipairs(items) do
		if it.change.fresh or it.status.status ~= "onBar" then say = true end
	end
	if not say then return end
	-- automatic replace (setting): old ranks on a bar are swapped without asking
	if QL.DB().spellsAutoReplace then
		for _, it in ipairs(items) do
			if it.status.status == "old" then apply(it, true) end
		end
	end
	QL.ShowSpells(true)
end

local function scanThenShow()
	if QL.DB().spellsCheck == false then return end
	pcall(QL.SpellsScan)
	pcall(maybeShow)
end

local scanning = false
local function scanSoon(delay)
	if scanning then return end
	scanning = true
	local function run() scanning = false; scanThenShow() end
	if C_Timer and C_Timer.After then C_Timer.After(delay or 1, run) else run() end
end

QL.Event("TRAINER_SHOW", function() trainerOpen = true end)
QL.Event("TRAINER_CLOSED", function()
	trainerOpen = false
	scanSoon(0.6)
end)
QL.Event("LEARNED_SPELL_IN_TAB", function() scanSoon(1) end)
QL.Event("SPELLS_CHANGED", function() scanSoon(1.5) end)
QL.Event("PLAYER_REGEN_ENABLED", function()
	if showWait then showWait = false; pcall(maybeShow) end
end)
-- at login: what was learned while the addon was off, and what is still waiting for a bar
QL.Event("PLAYER_ENTERING_WORLD", function(_, _, isReload)
	if isReload then return end
	local function go()
		-- entries kept from an earlier session are not fresh news
		for _, c in ipairs(pendingList() or {}) do c.fresh = nil end
		pcall(QL.SpellsScan)
		if QL.DB().spellsRemind ~= false then
			-- an earlier session's entries are not "fresh": only those not on a bar are said
			pcall(maybeShow)
		end
	end
	local delayed = function() if C_Timer and C_Timer.After then C_Timer.After(6, go) else go() end end
	if QL.WhenIndexed then QL.WhenIndexed(delayed) else delayed() end
end)
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshSpellsWindow then pcall(QL.RefreshSpellsWindow) end end)
