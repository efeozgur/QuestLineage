local QL = dofile('tests/stubs.lua')
QuestLineageDB = {}
UnitClass = function() return 'Warrior', 'WARRIOR', 1 end
UnitLevel = function() return 20 end
assert(loadfile('Gear.lua'))('QuestLineage', QL)

local function item(t) t.quality = t.quality or 2; return t end

-- how old an item is
local sword6 = item({ name = 'Old Sword', ilvl = 11, req = 6, loc = 'INVTYPE_WEAPON', cls = 2, sub = 7 })
assert(QL.GearMadeFor(sword6) == 6, 'required level wins')
assert(QL.GearMadeFor({ ilvl = 3, req = 0 }) == 1, 'no requirement: item level - 5, at least 1')
local age, behind = QL.GearAge(sword6, 20, 10)
assert(age == 'old' and behind == 14, 'a level 6 sword at 20 is old')
assert(QL.GearAge(sword6, 12, 10) == 'aging', '6 levels behind: getting old')
assert(QL.GearAge(sword6, 8, 10) == 'ok', '2 levels behind: fine')
assert(QL.GearAge({}, 8, 10) == 'unknown', 'nothing known')

-- what a class can use
assert(QL.CanUseItem(item({ loc = 'INVTYPE_CHEST', cls = 4, sub = 3 }), 'WARRIOR', 20), 'warrior: mail')
local ok, preferred = QL.CanUseItem(item({ loc = 'INVTYPE_CHEST', cls = 4, sub = 2 }), 'WARRIOR', 20)
assert(ok and not preferred, 'warrior: leather is wearable but not its type')
assert(not QL.CanUseItem(item({ loc = 'INVTYPE_CHEST', cls = 4, sub = 4 }), 'WARRIOR', 20), 'no plate before 40')
assert(QL.CanUseItem(item({ loc = 'INVTYPE_CHEST', cls = 4, sub = 4 }), 'WARRIOR', 40), 'plate from 40')
assert(not QL.CanUseItem(item({ loc = 'INVTYPE_CHEST', cls = 4, sub = 2 }), 'MAGE', 20), 'a mage wears no leather')
assert(not QL.CanUseItem(item({ loc = 'INVTYPE_2HWEAPON', cls = 2, sub = 8 }), 'MAGE', 20), 'no two-handed sword for a mage')
assert(QL.CanUseItem(item({ loc = 'INVTYPE_2HWEAPON', cls = 2, sub = 10 }), 'MAGE', 20), 'a staff is fine')
assert(not QL.CanUseItem(item({ loc = 'INVTYPE_SHIELD', cls = 4, sub = 6 }), 'ROGUE', 20), 'no shield for a rogue')
assert(QL.CanUseItem(item({ loc = 'INVTYPE_CLOAK', cls = 4, sub = 1 }), 'WARRIOR', 20), 'everyone wears a cloak')

-- upgrades
local equipped = { [16] = sword6, [5] = item({ name = 'Vest', ilvl = 22, req = 17, loc = 'INVTYPE_CHEST', cls = 4, sub = 3 }) }
local function ups(list, eq, cls, lv) return QL.GearUpgradesFor(list, eq or equipped, cls or 'WARRIOR', lv or 20) end
local axe = item({ name = 'Axe', ilvl = 24, req = 19, loc = 'INVTYPE_WEAPON', cls = 2, sub = 0 })
local u = ups({ { item = 1, facts = axe } })
assert(#u == 1 and u[1].slot == 16, 'a level 19 axe beats the level 6 sword: main hand')
assert(QL.UpgradeText(u[1]):find('6', 1, true) and QL.UpgradeText(u[1]):find('19', 1, true), 'text says from and to: ' .. QL.UpgradeText(u[1]))
assert(#ups({ { item = 2, facts = item({ ilvl = 21, req = 16, loc = 'INVTYPE_CHEST', cls = 4, sub = 3 }) } }) == 0, 'a weaker vest is no upgrade')
local boots = ups({ { item = 3, facts = item({ ilvl = 8, req = 3, loc = 'INVTYPE_FEET', cls = 4, sub = 3 }) } })
assert(#boots == 1 and boots[1].from == nil, 'an empty slot: anything fills it')
assert(QL.UpgradeText(boots[1]):find('empty', 1, true), 'and says empty')
assert(#ups({ { item = 4, facts = axe } }, nil, 'MAGE') == 0, 'a mage cannot use the axe')
-- a two-hander worn: off-hand pieces never count, a one-hander replaces the main hand
local great = item({ name = 'Greatsword', ilvl = 25, req = 20, loc = 'INVTYPE_2HWEAPON', cls = 2, sub = 8 })
local shield = item({ ilvl = 25, req = 20, loc = 'INVTYPE_SHIELD', cls = 4, sub = 6 })
assert(#ups({ { item = 5, facts = shield } }, { [16] = great }) == 0, 'no shield under a two-hander')
-- a class that cannot dual wield compares a one-hander with the main hand only
local mace = item({ ilvl = 14, req = 9, loc = 'INVTYPE_WEAPON', cls = 2, sub = 4 })
local pu = ups({ { item = 6, facts = mace } }, { [16] = sword6 }, 'PALADIN')
assert(#pu == 1 and pu[1].slot == 16, 'paladin: the mace goes against the main hand, not the empty off hand')
local wu = ups({ { item = 7, facts = item({ ilvl = 8, req = 3, loc = 'INVTYPE_WEAPON', cls = 2, sub = 4 }) } }, { [16] = sword6 }, 'WARRIOR')
assert(#wu == 1 and wu[1].slot == 17, 'warrior at 20: a weak one-hander still fills the empty off hand')
-- quality counts
local white = item({ ilvl = 12, req = 7, loc = 'INVTYPE_WEAPON', cls = 2, sub = 7, quality = 1 })
assert(#ups({ { item = 8, facts = white } }, { [16] = sword6 }, 'PALADIN') == 0, 'a white sword one level up is no upgrade over a green')
-- later: a reward above your level says from when
local later = ups({ { item = 9, facts = item({ ilvl = 28, req = 23, loc = 'INVTYPE_WEAPON', cls = 2, sub = 0 }) } })
assert(later[1].later == 23 and QL.UpgradeText(later[1]):find('23'), 'from level 23')

-- ranged pieces only for the classes they serve: a bow is no upgrade for a warrior
local bow = { { item = 20, facts = item({ name = 'Bow', ilvl = 20, req = 15, loc = 'INVTYPE_RANGED', cls = 2, sub = 2 }) } }
assert(#ups(bow, {}, 'WARRIOR') == 0, 'warrior: no bow, even into an empty ranged slot')
assert(#ups(bow, {}, 'ROGUE') == 0, 'rogue: no bow either')
assert(#ups(bow, {}, 'HUNTER') == 1, 'hunter: the bow is an upgrade')
local wand = { { item = 21, facts = item({ name = 'Wand', ilvl = 20, req = 15, loc = 'INVTYPE_RANGEDRIGHT', cls = 2, sub = 19 }) } }
assert(#ups(wand, {}, 'MAGE') == 1, 'mage: the wand is')
assert(#ups(wand, {}, 'HUNTER') == 0, 'hunter: a wand is not')
-- main stats of no use to the class: not suggested (the stat check lives in Auction.lua)
assert(loadfile('Auction.lua'))('QuestLineage', QL)
local owl = { { item = 22, stats = { ITEM_MOD_INTELLECT_SHORT = 4, ITEM_MOD_SPIRIT_SHORT = 3 },
	facts = item({ name = 'Mail of the Owl', ilvl = 24, req = 19, loc = 'INVTYPE_FEET', cls = 4, sub = 3 }) } }
assert(#ups(owl, {}, 'WARRIOR') == 0, 'warrior: intellect and spirit boots are not suggested')
owl[1].stats = { ITEM_MOD_STRENGTH_SHORT = 4 }
assert(#ups(owl, {}, 'WARRIOR') == 1, 'with strength they are')

-- live: the equipped gear and a quest's reward
local inv = { [16] = 900 }
local items = { [900] = { 'Old Sword', 2, 11, 6, 'INVTYPE_WEAPON', 2, 7 }, [500] = { 'Rusty Sword', 2, 24, 19, 'INVTYPE_WEAPON', 2, 7 } }
GetInventoryItemID = function(_, slot) return inv[slot] end
GetItemInfo = function(id)
	local t = items[id]
	if not t then return nil end
	return t[1], 'link', t[2], t[3], t[4], 'Weapon', 'Sword', 1, t[5], 'icon', 0, t[6], t[7]
end
QL.RewardItems = function(id) return id == 3 and { 500 } or {} end
QL.ClearGearCache()
local qu = QL.QuestGearUpgrades(3, { level = 20 })
assert(#qu == 1 and qu[1].item == 500 and qu[1].slot == 16, 'quest 3 rewards a better sword')
assert(QL.GearMark(3, { level = 20 }) ~= '', 'its row gets the mark')
assert(QL.GearMark(1, { level = 20 }) == '', 'a quest without such a reward does not')
assert(#QL.GearUpgradeLines(3, { level = 20 }) == 1, 'one tooltip line')
QL.DB().gearQuests = false
assert(QL.GearMark(3, { level = 20 }) == '' and #QL.GearUpgradeLines(3, { level = 20 }) == 0, 'the setting turns it off')
QL.DB().gearQuests = nil

-- the average item level: worn items only, a two-hander counts for the empty off hand too
do
	assert(QL.GearAverage({}) == nil, 'nothing worn: no average')
	local avg, made, n = QL.GearAverage({ [1] = { ilvl = 20, req = 15 }, [5] = { ilvl = 30, req = 25 } })
	assert(avg == 25 and made == 20 and n == 2, 'two items: ' .. tostring(avg) .. ' ' .. tostring(made))
	avg, made, n = QL.GearAverage({ [16] = { ilvl = 30, req = 25, loc = 'INVTYPE_2HWEAPON' }, [1] = { ilvl = 15 } })
	assert(n == 3 and math.abs(avg - 25) < 0.01, 'a two-hander counts twice: ' .. tostring(avg))
	assert(math.abs(made - (25 + 25 + 10) / 3) < 0.01, 'made-for averaged too (ilvl - 5 without a required level)')
end
-- the slot groups behind the window's filter
assert(QL.GearSlotGroup(16) == 'weapon' and QL.GearSlotGroup(18) == 'weapon', 'weapons')
assert(QL.GearSlotGroup(11) == 'jewel' and QL.GearSlotGroup(2) == 'jewel', 'rings and neck are jewellery')
assert(QL.GearSlotGroup(5) == 'armor', 'the chest is armour')
assert(QL.GearSlotShown(5, 'all') and QL.GearSlotShown(5, 'armor') and not QL.GearSlotShown(5, 'weapon'), 'the filter')
QL.DB().gearFilter = 'bogus'
assert(QL.GearFilter() == 'all', 'an unknown filter falls back to all')
QL.DB().gearFilter = nil

-- the stats a class needs: weighed (QL.STAT_WEIGHTS), so two items of one level differ by their stats
do
	assert(QL.StatValue({ ITEM_MOD_AGILITY_SHORT = 6 }, 'ROGUE') == 6, 'agility is the main stat of a rogue')
	assert(QL.StatValue({ ITEM_MOD_SPIRIT_SHORT = 6 }, 'ROGUE') == 0, 'spirit is nothing to a rogue')
	assert(math.abs(QL.StatValue({ ITEM_MOD_INTELLECT = 4, ITEM_MOD_SPIRIT_SHORT = 5 }, 'MAGE') - (4 * 0.45 + 5 * 0.15)) < 1e-9, 'intellect and spirit weighed for a mage')
	assert(QL.StatValue({ ITEM_MOD_FROST_DAMAGE_DONE_SHORT = 10 }, 'MAGE') == 8, 'frost damage (the key Forever gives) counts for a mage')
	assert(QL.StatValue({ ITEM_MOD_FROST_DAMAGE_DONE_SHORT = 10 }, 'WARRIOR') == 0, 'and nothing for a warrior')
	-- a weapon's damage per second (the key Forever gives), by what kind of weapon it is
	local dps = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }
	assert(QL.StatValue(dps, 'WARRIOR', { loc = 'INVTYPE_2HWEAPON' }) == 70, 'a warrior: 1 weapon DPS = 14 attack power = 7 strength')
	assert(QL.StatValue(dps, 'WARRIOR', { loc = 'INVTYPE_WEAPONOFFHAND' }) == 35, 'an off-hand weapon at half')
	assert(QL.StatValue(dps, 'HUNTER', { loc = 'INVTYPE_RANGED', sub = 2 }) == 60, 'a hunter values the bow')
	assert(QL.StatValue(dps, 'HUNTER', { loc = 'INVTYPE_2HWEAPON' }) == 4, 'and a melee weapon little')
	assert(QL.StatValue(dps, 'MAGE', { loc = 'INVTYPE_RANGEDRIGHT', sub = 19 }) == 15, 'a mage values the wand')
	assert(QL.StatValue(dps, 'MAGE', { loc = 'INVTYPE_RANGEDRIGHT', sub = 3 }) == 0, 'but not a gun')
	-- a slow two-hander with more damage beats a same-level one with less for a warrior
	local axeA = item({ ilvl = 20, req = 15, loc = 'INVTYPE_2HWEAPON', cls = 2, sub = 1 })
	local better = QL.GearUpgradesFor({ { item = 31, facts = axeA, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14, ITEM_MOD_STRENGTH_SHORT = 2 } } },
		{ [16] = item({ ilvl = 20, req = 15, loc = 'INVTYPE_2HWEAPON', cls = 2, sub = 1, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 12, ITEM_MOD_STRENGTH_SHORT = 5 } }) }, 'WARRIOR', 20)
	assert(#better == 1 and better[1].slot == 16, 'two more DPS beat three strength for a warrior')
	assert(QL.StatValue(nil, 'MAGE') == nil and QL.StatValue({}, 'NOBODY') == nil, 'unknown stats or class: nil')
	local cloak = function(st) return item({ ilvl = 20, req = 15, loc = 'INVTYPE_CLOAK', cls = 4, sub = 1 }) end
	local worn = { [15] = item({ ilvl = 20, req = 15, loc = 'INVTYPE_CLOAK', cls = 4, sub = 1, stats = { ITEM_MOD_STAMINA_SHORT = 3 } }) }
	-- the same level: the agility cloak beats the worn stamina one for a rogue, the spirit one does not
	local agi = QL.GearUpgradesFor({ { item = 11, facts = cloak(), stats = { ITEM_MOD_AGILITY_SHORT = 6 } } }, worn, 'ROGUE', 20)
	assert(#agi == 1 and agi[1].slot == 15, 'an agility cloak of the same level is an upgrade for a rogue')
	assert(math.abs(agi[1].gain - (6 - 3 * 0.3)) < 1e-6, 'gain = 6 agility - 3 stamina x 0.3: ' .. tostring(agi[1].gain))
	assert(agi[1].value == 6, 'its class value')
	local spi = QL.GearUpgradesFor({ { item = 12, facts = cloak(), stats = { ITEM_MOD_SPIRIT_SHORT = 6 } } }, worn, 'ROGUE', 20)
	assert(#spi == 0, 'a spirit cloak is no upgrade for a rogue')
	local mspi = QL.GearUpgradesFor({ { item = 13, facts = cloak(), stats = { ITEM_MOD_SPIRIT_SHORT = 6, ITEM_MOD_INTELLECT_SHORT = 8 } } }, worn, 'MAGE', 20)
	assert(#mspi == 1, 'but an intellect and spirit one is for a mage')
	-- a higher level with useless stats loses to the right stats a little lower
	local list = {
		{ item = 14, facts = item({ ilvl = 24, req = 19, loc = 'INVTYPE_CLOAK', cls = 4, sub = 1 }), stats = { ITEM_MOD_STAMINA_SHORT = 2, ITEM_MOD_SPIRIT_SHORT = 7 } },
		{ item = 15, facts = cloak(), stats = { ITEM_MOD_AGILITY_SHORT = 8 } },
	}
	local both = QL.GearUpgradesFor(list, {}, 'ROGUE', 20)
	assert(both[1].item == 15, 'the agility cloak ranks first for a rogue')
	-- the worn item's stats unknown: compared by level and quality alone (no stats bonus for the new one)
	local blind = { [15] = item({ ilvl = 20, req = 15, loc = 'INVTYPE_CLOAK', cls = 4, sub = 1 }) }
	assert(#QL.GearUpgradesFor({ { item = 16, facts = cloak(), stats = { ITEM_MOD_AGILITY_SHORT = 6 } } }, blind, 'ROGUE', 20) == 0,
		'unknown worn stats: the same level is no upgrade')
	-- stats = false: none known and never looked up by the entry's number (auction rows)
	local realStats = QL.ItemStats
	QL.ItemStats = function() error('looked up') end
	QL.GearUpgradesFor({ { item = 1, facts = cloak(), stats = false } }, {}, 'ROGUE', 20)
	QL.ItemStats = realStats
end

print('gear: ok')
