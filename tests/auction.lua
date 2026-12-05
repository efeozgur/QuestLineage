local QL = dofile('tests/stubs.lua')
QuestLineageDB = {}
UnitName = function() return 'Ozgur' end
GetRealmName = function() return '' end
UnitClass = function() return 'Warrior', 'WARRIOR', 1 end
UnitLevel = function() return 20 end
time = time or os.time
assert(loadfile('Gear.lua'))('QuestLineage', QL)
assert(loadfile('Auction.lua'))('QuestLineage', QL)

-- stats
assert(QL.StatFit({ ITEM_MOD_STRENGTH_SHORT = 3 }, 'WARRIOR') == 'good', 'strength suits a warrior')
assert(QL.StatFit({ ITEM_MOD_INTELLECT_SHORT = 3, ITEM_MOD_SPIRIT_SHORT = 2 }, 'WARRIOR') == 'wrong', 'intellect/spirit does not')
assert(QL.StatFit({ ITEM_MOD_INTELLECT_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 2 }, 'WARRIOR') == 'good', 'one useful stat is enough')
assert(QL.StatFit({}, 'MAGE') == 'none' and QL.StatFit(nil, 'MAGE') == 'none', 'no main stats: judged by level')

-- picking upgrades among auctions
local sword6 = { name = 'Old Sword', ilvl = 11, req = 6, loc = 'INVTYPE_WEAPON', cls = 2, sub = 7, quality = 2 }
local equipped = { [16] = sword6, [5] = { ilvl = 22, req = 17, loc = 'INVTYPE_CHEST', cls = 4, sub = 3, quality = 2 } }
local function axe(name, price, stats, ilvl) return { name = name, price = price, stats = stats,
	facts = { name = name, ilvl = ilvl or 24, req = (ilvl or 24) - 5, loc = 'INVTYPE_WEAPON', cls = 2, sub = 0, quality = 2 } } end
local rows = QL.AuctionUpgrades({
	axe('Axe of the Bear', 5000, { ITEM_MOD_STRENGTH_SHORT = 2 }),
	axe('Axe of the Bear', 3000, { ITEM_MOD_STRENGTH_SHORT = 2 }),
	axe('Axe of the Owl', 1000, { ITEM_MOD_INTELLECT_SHORT = 2, ITEM_MOD_SPIRIT_SHORT = 2 }),
	axe('Plain Axe', 90000, nil, 22),
	{ name = 'Cloth Robe', price = 100, facts = { ilvl = 24, req = 19, loc = 'INVTYPE_ROBE', cls = 4, sub = 1, quality = 2 } },
}, equipped, 'WARRIOR', 20, 50000, 50)
local names = {}
for _, r in ipairs(rows) do names[#names + 1] = r.name end
assert(#rows == 2, 'two upgrades: ' .. table.concat(names, ', '))
assert(rows[1].name == 'Axe of the Bear' and rows[1].price == 3000, 'the cheapest of the same item, biggest gain first')
assert(rows[1].fit == 'good' and rows[1].slot == 16, 'strength, main hand')
assert(rows[2].name == 'Plain Axe' and not rows[2].afford and not rows[2].inBudget, 'too dear: not affordable')
local mid = QL.AuctionUpgrades({ axe('Axe', 30000) }, equipped, 'WARRIOR', 20, 50000, 50)
assert(mid[1].afford and not mid[1].inBudget, 'affordable but over half the money')

-- a whole scan against a fake auction house (legacy API)
local pages = {
	[0] = { { 'Axe of the Bear', 1, 2, 2500, 9001 }, { 'Junk Ring', 1, 0, 10, 9002 } },
	[1] = { { 'Fine Shield', 1, 2, 1500, 9003 } },
}
local items = {
	[9001] = { 'Axe of the Bear', 2, 24, 19, 'INVTYPE_WEAPON', 2, 0 },
	[9002] = { 'Junk Ring', 0, 3, 0, 'INVTYPE_FINGER', 4, 0 },
	[9003] = { 'Fine Shield', 2, 25, 20, 'INVTYPE_SHIELD', 4, 6 },
	[900] = { 'Old Sword', 2, 11, 6, 'INVTYPE_WEAPON', 2, 7 },
}
GetItemInfo = function(x)
	local id = type(x) == 'string' and tonumber(x:match('item:(%d+)')) or x
	local t = items[id]
	if not t then return nil end
	return t[1], 'link', t[2], t[3], t[4], '', '', 1, t[5], 'icon' .. id, 0, t[6], t[7]
end
GetItemStats = function(link) if link:find('9001') then return { ITEM_MOD_STRENGTH_SHORT = 3 } end return {} end
GetInventoryItemID = function(_, slot) return slot == 16 and 900 or nil end
GetMoney = function() return 10000 end
AuctionFrame = { IsShown = function() return true end }
local queries, current = {}, nil
CanSendAuctionQuery = function() return true end
QueryAuctionItems = function(text, lo, hi, page, usable)
	queries[#queries + 1] = { text = text, lo = lo, hi = hi, page = page, usable = usable }
	current = page
end
GetNumAuctionItems = function() local p = pages[current] or {} return #p, 60 end
GetAuctionItemInfo = function(_, i)
	local a = pages[current][i]
	return a[1], 'tex', a[2], a[3], true, 0, '', 0, 0, a[4], 0, false, nil, 'Seller', nil, 0, a[5]
end
GetAuctionItemLink = function(_, i) return '|Hitem:' .. pages[current][i][5] .. '::|h[x]|h' end
QL.GearQuestUpgrades = function() return {} end
QL.ClearGearCache()

-- a tiny frame for the scan's driver (it moves the scan on without any window open)
local realCF, realUI = CreateFrame, UIParent
UIParent = {}
CreateFrame = function()
	local f = { shown = true, scripts = {} }
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:SetShown(v) self.shown = v and true or false end
	function f:Hide() self.shown = false end
	return f
end
assert(QL.AuctionScanState().running == false, 'no scan yet')
assert(QL.StartAuctionScan(), 'the scan starts')
assert(QL.auctionDriver and QL.auctionDriver.shown, 'its driver runs while it scans')
local st = QL.AuctionScanState()
assert(st.running and st.read == 0, 'the state says it runs')
assert(queries[1].page == 0 and queries[1].usable == true and queries[1].lo == 14, 'page 0, usable only, from 6 levels below')
QL.AuctionStep(true) -- page 0 answered
assert(queries[2] and queries[2].page == 1, 'then page 1')
QL.AuctionStep(true) -- page 1 answered: 100 >= 60, done
assert(QL.auctionScan == nil, 'the scan finished')
assert(QL.auctionDriver.shown == false, 'the driver stops with it')
assert(QL.AuctionScanState().running == false, 'the state says it ended')
CreateFrame, UIParent = realCF, realUI
local data = QL.AuctionScanData()
assert(data and #data.entries == 3, 'three auctions kept for this character')
local res = QL.AuctionResults()
local got = {}
for _, r in ipairs(res) do got[#got + 1] = r.name end
assert(#res == 2, 'the axe and the shield beat the gear: ' .. table.concat(got, ', '))
assert(res[1].name == 'Axe of the Bear' or res[1].name == 'Fine Shield', 'sorted')

-- the quest rival: a quest giving as good an item for the slot is named
QL.GearQuestUpgrades = function() return { { quest = 3, inLog = true, u = { slot = 16, to = { ilvl = 30, quality = 2 } } } } end
local axeRow
for _, r in ipairs(res) do if r.slot == 16 then axeRow = r end end
assert(QL.QuestRivalFor(axeRow, {}) == 3, 'quest 3 gives a better main hand')

assert(QL.AgoText(30) ~= QL.AgoText(7200), 'ago text')
-- the newer auction house (C_AuctionHouse), as on WoW Forever
QueryAuctionItems, CanSendAuctionQuery, GetNumAuctionItems, GetAuctionItemInfo, GetAuctionItemLink = nil, nil, nil, nil, nil
AuctionFrame = nil
AuctionHouseFrame = { IsShown = function() return true end, GetName = function() return 'AuctionHouseFrame' end }
QuestLineageDB.ahScan = nil
local sent, more, results = {}, 0, {}
local batches = {
	{ { itemKey = { itemID = 9001, itemLevel = 24, itemSuffix = 0 }, minPrice = 2500 } },
	{ { itemKey = { itemID = 9003, itemLevel = 25, itemSuffix = 0 }, minPrice = 1500 } },
}
C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	SendBrowseQuery = function(q) sent[#sent + 1] = q; results = { batches[1][1] } end,
	GetBrowseResults = function() return results end,
	HasFullBrowseResults = function() return #results >= 2 end,
	RequestMoreBrowseResults = function() more = more + 1; results = { batches[1][1], batches[2][1] } end,
	GetItemKeyInfo = function(key) return { itemName = 'x', quality = 2, iconFileID = 1 } end,
}
assert(QL.AuctionSupported(), 'the newer API counts as supported')
QL.GearQuestUpgrades = function() return {} end
assert(QL.StartAuctionScan(), 'a scan starts with C_AuctionHouse')
assert(QL.auctionScan.mode == 'modern', 'modern mode')
assert(sent[1] and sent[1].minLevel == 14 and sent[1].maxLevel == 22, 'levels 14-22')
assert(#sent[1].itemClassFilters == 2, 'weapons and armour')
QL.AuctionStep(true) -- the first results: not all yet, ask for more
assert(more == 1 and QL.auctionScan, 'more results asked for')
QL.AuctionStep(true) -- the rest: full
assert(QL.auctionScan == nil, 'scan done')
local mres = QL.AuctionResults()
assert(#mres == 2 and mres[1].itemKey and mres[1].itemKey.itemID, 'two upgrades, each with its item key')
-- a click: the Buy tab, the exact name in the game's own search
local mode, searched, started
AuctionHouseFrameDisplayMode = { Buy = 1, Sell = 2 }
AuctionHouseFrame.SetDisplayMode = function(self, m) mode = m end
AuctionHouseFrame.SearchBar = { SetSearchText = function(self, t) searched = t end, StartSearch = function() started = true end }
QL.AuctionFind('Axe of the Bear', mres[1].itemKey)
assert(mode == 1, 'the Buy tab')
assert(searched == '"Axe of the Bear"' and started, 'the exact name searched with the own search of the game')

print('auction: ok')
