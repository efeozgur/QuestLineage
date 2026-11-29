local QL = dofile('tests/stubs.lua')
QuestLineageDB = {}
UnitName = function() return 'Ozgur' end
GetRealmName = function() return '' end
UnitClass = function() return 'Mage', 'MAGE', 8 end
UnitLevel = function() return 10 end
assert(loadfile('Trainer.lua'))('QuestLineage', QL)

-- pure: what a level up opens
local data = { maxLevel = 14, list = {
	{ name = 'Frostbolt', rank = 'Rank 3', level = 8, cost = 200 },
	{ name = 'Arcane Missiles', rank = 'Rank 2', level = 12, cost = 900 },
	{ name = 'Frost Nova', rank = 'Rank 2', level = 12, cost = 800 },
	{ name = 'Fireball', rank = 'Rank 4', level = 14, cost = 1200 },
} }
local a = QL.TrainerAlert(data, 11, 12)
assert(a.known, 'the list reaches level 12')
assert(#a.new == 2 and a.new[1].name == 'Arcane Missiles', 'the two level 12 skills, by name')
assert(#a.waiting == 1 and a.waiting[1].name == 'Frostbolt', 'Frostbolt still waits from level 8')
assert(a.cost == 1700 and a.waitingCost == 200, 'costs add up')
a = QL.TrainerAlert(data, 12, 13)
assert(a.known and #a.new == 0, 'nothing new at an odd level')
a = QL.TrainerAlert(data, 14, 16)
assert(not a.known and a.even, 'past the listed levels only the estimate is said')
a = QL.TrainerAlert(nil, 5, 6)
assert(not a.known and a.even, 'never read: estimate at an even level')
assert(not QL.TrainerAlert(nil, 6, 7).even, 'odd level: no estimate')

-- reading the trainer window: unavailable skills are read even when the window hides them
local filters = { available = 1, unavailable = 0, used = 0 }
GetTrainerServiceTypeFilter = function(k) return filters[k] end
SetTrainerServiceTypeFilter = function(k, v) filters[k] = v end
local services = {
	{ 'Frostbolt', 'Rank 3', 'available', 8, 200 },
	{ 'Arcane Intellect', 'Rank 1', 'used', 1, 10 },
	{ 'Fireball', 'Rank 4', 'unavailable', 12, 1200 },
}
GetNumTrainerServices = function()
	local n = 0
	for _, s in ipairs(services) do if filters[s[3]] == 1 then n = n + 1 end end
	return n
end
local function visible(i)
	local n = 0
	for _, s in ipairs(services) do
		if filters[s[3]] == 1 then n = n + 1; if n == i then return s end end
	end
end
GetTrainerServiceInfo = function(i) local s = visible(i); if s then return s[1], s[2], s[3] end end
GetTrainerServiceLevelReq = function(i) return visible(i)[4] end
GetTrainerServiceCost = function(i) return visible(i)[5] end
IsTradeskillTrainer = function() return false end
local read = QL.ReadTrainer()
assert(read and #read.list == 2, 'available and unavailable skills kept, learned ones dropped')
assert(read.maxLevel == 12 and read.class == 'MAGE', 'reach and class stored')
assert(filters.unavailable == 0 and filters.available == 1, 'the window filters are put back')
assert(QL.TrainerData() == read, 'kept per character')
IsTradeskillTrainer = function() return true end
assert(QL.ReadTrainer() == nil, 'a profession trainer is not read')
IsTradeskillTrainer = function() return false end
UnitClass = function() return 'Warrior', 'WARRIOR', 1 end
assert(QL.TrainerData() == nil, 'another class does not use the list')
UnitClass = function() return 'Mage', 'MAGE', 8 end

-- the level up card
local toast, pointed
QL.Toast = function(text, kind, opts) toast = { text = text, opts = opts } end
QL.ClassTrainerKey = function() return 'class:Mage' end
QL.GoToService = function(key) pointed = key end
local db = QL.DB()
db.toasts, db.trainerNames = true, 1
assert(QL.TrainerLevelUp(12, 11), 'a card at level 12')
assert(toast.text:find('Fireball', 1, true), 'names the new skill')
assert(toast.text:find('Still waiting', 1, true), 'counts what waits')
assert(pointed == nil, 'the arrow waits for a click by default')
toast.opts.onClick()
assert(pointed == 'class:Mage', 'a click points the arrow at the class trainer')
pointed, toast = nil, nil
db.trainerArrow = true
QL.RouteActive = function() return true end
QL.TrainerLevelUp(12, 11)
assert(pointed == nil, 'during a route the arrow is left alone unless allowed')
db.trainerArrowRoute = true
QL.TrainerLevelUp(12, 11)
assert(pointed == 'class:Mage', 'allowed during a route too')
toast = nil
db.trainerGuess = false
assert(QL.TrainerLevelUp(14, 13) == nil and toast == nil, 'no estimate card when turned off')
db.trainerAlert = false
assert(QL.TrainerLevelUp(12, 11) == nil, 'nothing when the alert is off')
print('trainer: ok')
