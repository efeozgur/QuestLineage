-- New skills and upgrades: the spellbook diff, the action bars, placing, the rank comparison.
local QL = dofile('tests/stubs.lua')
QuestLineageDB = {}
UnitName = function() return 'Ozgur' end
GetRealmName = function() return '' end
UnitLevel = function() return 20 end
QL.Print = function() end

-- a fake client: tab 1 is General, tab 2 the class
local book = {
	{ id = 133, name = 'Fireball', rank = 'Rank 1' },
	{ id = 143, name = 'Fireball', rank = 'Rank 2' },
	{ id = 168, name = 'Frost Armor', rank = 'Rank 1' },
	{ id = 900, name = 'Parry', rank = nil, passive = true },
}
local general = { { id = 2480, name = 'Shoot' } }
local facts = {
	[133] = { cost = 30, cast = 3000, desc = 'Hurls a fiery ball that causes 20 Fire damage and 2 damage over 4 sec.' },
	[143] = { cost = 45, cast = 3000, desc = 'Hurls a fiery ball that causes 38 Fire damage and 3 damage over 4 sec.' },
	[168] = { cost = 60, cast = 0, desc = 'Increases armor by 30.' },
}
local function find(id) for _, s in ipairs(book) do if s.id == id then return s end end for _, s in ipairs(general) do if s.id == id then return s end end end
GetNumSpellTabs = function() return 2 end
GetSpellTabInfo = function(t) if t == 1 then return 'General', '', 0, #general end return 'Mage', '', #general, #book end
GetSpellBookItemInfo = function(i, kind)
	local s = general[i] or book[i - #general]
	return s and 'SPELL' or nil, s and s.id
end
IsPassiveSpell = function(i) local s = general[i] or book[i - #general]; return s and s.passive or false end
GetSpellInfo = function(id) local s = find(id); if s then return s.name, nil, 'icon' .. id, (facts[id] and facts[id].cast or 0) end end
GetSpellSubtext = function(id) local s = find(id); return s and s.rank end
GetSpellPowerCost = function(id) local f = facts[id]; return f and f.cost and { { cost = f.cost, name = 'Mana' } } or nil end
GetSpellDescription = function(id) return facts[id] and facts[id].desc end

assert(loadfile('Spells.lua'))('QuestLineage', QL)
local Check, Eq = QL.Check, QL.Eq

-- reading: class tabs only, ranks as numbers, the passive kept apart
local list = QL.ReadSpellbook()
Eq(#list, 4, 'four class spells read, the General tab left out')
Eq(list[2].rank, 143 and 2, 'the rank is a number')
local map = QL.SpellMap(list)
Eq(map['Fireball'].rank, 2, 'the highest rank of a name wins')
Eq(map['Fireball'].id, 143, 'with its id')
Eq(map['Parry'], nil, 'a passive is not a skill for the bars')

-- changes
local prev = { Fireball = { rank = 1, id = 133 } }
local cur = { Fireball = { rank = 2, id = 143 }, ['Frost Armor'] = { rank = 1, id = 168 } }
local ch = QL.SpellChanges(prev, cur)
Eq(#ch, 2, 'an upgrade and a new skill')
Eq(ch[1].name, 'Fireball', 'by name')
Eq(ch[1].oldRank, 1, 'the upgrade knows the rank it replaces')
Eq(ch[1].oldId, 133, 'and its id')
Check(ch[2].new, 'a new name is new')
Eq(#QL.SpellChanges(cur, cur), 0, 'nothing changed: nothing said')

-- bars
local bars = { [1] = { type = 'spell', id = 133, name = 'Fireball' }, [2] = { type = 'macro', id = 5 } }
local free = { { slot = 3, bar = 'Main bar' }, { slot = 4, bar = 'Main bar' } }
local st = QL.SpellBarStatus(ch[1], bars, free)
Eq(st.status, 'old', 'the old rank is still on the bar')
Eq(st.slots[1], 1, 'in slot 1')
st = QL.SpellBarStatus(ch[2], bars, free)
Eq(st.status, 'none', 'a new skill on no bar')
Eq(st.free.slot, 3, 'goes to the first free slot')
bars[1].id = 143
Eq(QL.SpellBarStatus(ch[1], bars, free).status, 'onBar', 'the new rank already there: on the bar')
Eq(QL.SpellBarStatus(ch[2], bars, {}).free, nil, 'no free slot: none offered')

-- free slots: only the bars on screen, and only empty slots
MultiBarBottomLeft = { IsShown = function() return false end }
local fs = QL.SpellFreeSlots({ [1] = { type = 'spell' } })
Eq(fs[1].slot, 2, 'the first empty slot of the main bar')
Eq(#fs, 11, 'the hidden bar gives none')
MultiBarBottomLeft = { IsShown = function() return true end }
Eq(#QL.SpellFreeSlots({}), 24, 'a shown bar adds its twelve')

-- the buttons you can see win over the bars' slot numbers (a bar addon, a page, a stance)
local function button(action, visible, alpha) return { action = action, IsVisible = function() return visible end, GetEffectiveAlpha = function() return alpha end } end
ActionButton1 = button(73, true, 1)   -- the page you are on shows slot 73 here
ActionButton2 = button(74, true, 0)   -- faded out by a bar addon
ActionButton3 = button(75, false, 1)  -- hidden
local vis = QL.SpellFreeSlots({ [73] = { type = 'spell' } })
Eq(#vis, 0, 'the only visible button is taken: nothing offered (not the hidden or faded ones)')
vis = QL.SpellFreeSlots({})
Eq(vis[1].slot, 73, 'the visible button gives its own slot')
Eq(vis[1].bar, 'Main bar', 'and its bar')
Eq(select(2, QL.SpellBarName(73)), 1, 'the button number is what is said, not the slot number')
ActionButton1, ActionButton2, ActionButton3 = nil, nil, nil

-- placing
local slots = { [1] = { 'spell', 133 } }
local combat = false
GetActionInfo = function(slot) local a = slots[slot]; if a then return a[1], a[2] end end
InCombatLockdown = function() return combat end
local held
PickupSpell = function(id) held = id end
PlaceAction = function(slot) if held then slots[slot] = { 'spell', held }; held = nil end end
ClearCursor = function() held = nil end
local ok = QL.PlaceSpell(143, 1)
Check(ok, 'the new rank replaces the old one in its slot')
Eq(slots[1][2], 143, 'the slot holds it')
ok = QL.PlaceSpell(168, 5)
Check(ok, 'a new skill goes into an empty slot')
slots[6] = { 'macro', 7 }
local o, why = QL.PlaceSpell(168, 6)
Eq(o, false, 'a slot with something else is never written')
Eq(why, 'occupied', 'and says why')
combat = true
o, why = QL.PlaceSpell(168, 7)
Eq(why, 'combat', 'not in combat')
combat = false
PlaceAction = function() end -- the game does not take it
o, why = QL.PlaceSpell(168, 7)
Eq(why, 'failed', 'a placing that did not happen is told')

-- the comparison
local a, b = QL.SpellFacts(133), QL.SpellFacts(143)
Eq(a.cost, 30, 'mana read')
Eq(a.rank, 1, 'rank read')
local diff = QL.SpellDiff(a, b)
Eq(diff[1].label, 'Mana', 'mana changed')
Eq(diff[1].from, '30', 'from')
Eq(diff[1].to, '45', 'to')
Eq(#diff, 1, 'the same cast time is not listed')
local text, n = QL.SpellDescDiff(a.desc, b.desc, function(x, y) return '[' .. x .. '>' .. y .. ']' end)
Check(text:find('[20>38]', 1, true), 'a changed number is marked old > new')
Check(text:find('[2>3]', 1, true), 'every changed number')
Check(text:find('4 sec', 1, true) and not text:find('[4>4]', 1, true), 'an equal number is left alone')
Eq(n, 2, 'two changed')
text, n = QL.SpellDescDiff('Deals 5 damage.', 'Deals 5 damage and 3 more.', nil)
Eq(n, 0, 'texts with a different count of numbers are shown plain')
Eq(select(2, QL.SpellDescDiff(nil, 'Deals 5.')), 0, 'no old text: plain')

-- scanning: the first look only keeps the book; a later one finds what was learned
QuestLineageDB.spellSnap = nil
slots = {}
Eq(#QL.SpellsScan(), 0, 'the first scan only remembers')
table.insert(book, { id = 1000, name = 'Blink', rank = 'Rank 1' })
local found = QL.SpellsScan()
Eq(#found, 1, 'Blink is new')
Eq(found[1].name, 'Blink', 'by name')
local review = QL.SpellsReview()
Eq(#review, 1, 'it waits to be reviewed')
Eq(review[1].status.status, 'none', 'on no bar')
Check(review[1].status.free, 'with a free slot offered')
table.insert(book, { id = 1001, name = 'Blink', rank = 'Rank 2' })
QL.SpellsScan()
review = QL.SpellsReview()
Eq(#review, 1, 'a higher rank of the same skill replaces its entry')
Eq(review[1].change.rank, 2, 'the new rank')
Check(review[1].change.new, 'it is still new to you')
-- skipped ones are not asked again
QuestLineageDB.spellIgnored = { ['Ozgur-'] = { Blink = true } }
Eq(#QL.SpellsReview(), 0, 'a skipped skill is not listed')

-- the demo: from the spellbook's own ranks and the bars
QuestLineageDB.spellIgnored = nil
slots = {}
Eq(QL.SpellsDemo(), 3, 'the demo: two upgrades (Blink, Fireball have two ranks) and one new skill')
local demo = QL.SpellsReview()
Eq(demo[2].change.name, 'Fireball', 'Fireball has two ranks in the book: an upgrade')
Eq(demo[2].change.oldId, 133, 'against its older rank')
Check(demo[3].change.new, 'Frost Armor (one rank, on no bar) is shown as new')

print('spells ok')
