-- QuestLineage: gear for you at the auction house.
-- Addons can only read the auction house while its window is open. A scan asks the game for usable
-- weapons and armour around your level (the legacy API: QueryAuctionItems, page by page, as fast as
-- CanSendAuctionQuery allows), compares each buyout with what you wear (Gear.lua's rules: level,
-- quality, armour and weapon types of your class) and a simple stat check (an item whose main stats
-- are all of no use to your class is dropped), and lists the upgrades with their price against your
-- money and budget. QuestLineage never buys: a click searches the auction house for that item and the
-- game's own buttons do the rest. A quest that rewards as good an item for that slot is named, so no
-- money is spent on what a quest gives. The last scan is kept per character (QuestLineageDB.ahScan)
-- and shown in the gear window with its age: prices change, so it is old news, said so.
--   QL.StatFit(stats, classFile) -> "good" | "none" | "wrong"                               (pure)
--   QL.AuctionUpgrades(entries, equipped, classFile, level, money, budget) -> rows           (pure)
--   QL.StartAuctionScan(), QL.AuctionStep() (the scan's driver), QL.AuctionDebug() (/ql ah test)
-- Settings (Quest tracking page, group "Auction house"): ahPanel (on), ahBudget (50 %).

local ADDON, QL = ...
local L = QL.L

local PAGE_SIZE = 50
local MAX_PAGES = 30
local SPREAD = 6 -- levels below yours to look at

-- main stats each class has use for (Classic); others' items are dropped when they have none of these
local USEFUL = {
	WARRIOR = { STRENGTH = true, AGILITY = true, STAMINA = true },
	PALADIN = { STRENGTH = true, STAMINA = true, INTELLECT = true },
	HUNTER = { AGILITY = true, STAMINA = true, INTELLECT = true },
	ROGUE = { AGILITY = true, STAMINA = true, STRENGTH = true },
	SHAMAN = { STRENGTH = true, AGILITY = true, STAMINA = true, INTELLECT = true },
	DRUID = { STRENGTH = true, AGILITY = true, STAMINA = true, INTELLECT = true, SPIRIT = true },
	PRIEST = { INTELLECT = true, SPIRIT = true, STAMINA = true },
	MAGE = { INTELLECT = true, SPIRIT = true, STAMINA = true },
	WARLOCK = { INTELLECT = true, SPIRIT = true, STAMINA = true },
}
local MAIN = { "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" }

-- Pure: do an item's main stats suit the class? stats = GetItemStats' table (ITEM_MOD_*_SHORT keys).
-- "none" = no main stats at all (plain armour, a weapon without bonuses): judged by level alone.
function QL.StatFit(stats, classFile)
	if type(stats) ~= "table" then return "none" end
	local useful = USEFUL[classFile]
	local any, good = false, false
	for _, s in ipairs(MAIN) do
		local v = stats["ITEM_MOD_" .. s .. "_SHORT"] or stats["ITEM_MOD_" .. s]
		if tonumber(v) and tonumber(v) > 0 then
			any = true
			if not useful or useful[s] then good = true end
		end
	end
	if not any then return "none" end
	return good and "good" or "wrong"
end

-- Pure: the upgrades among auctions. entries = { {name, link, itemId, price, facts, stats} }.
-- One row per item name (the cheapest), the stat check applied, sorted by gain then price.
-- budget = share of your money (0-100) an item may cost before it is marked "over budget".
function QL.AuctionUpgrades(entries, equipped, classFile, level, money, budget)
	local cheapest = {}
	for _, e in ipairs(entries) do
		-- poor (grey) items are junk even in an empty slot
		if e.facts and e.price and e.price > 0 and (e.facts.quality or 1) >= 1 then
			local key = e.name or tostring(e.itemId)
			local c = cheapest[key]
			if not c or e.price < c.price then cheapest[key] = e end
		end
	end
	local list, byIndex = {}, {}
	for _, e in pairs(cheapest) do
		local fit = QL.StatFit(e.stats, classFile)
		if fit ~= "wrong" then
			list[#list + 1] = { item = #list + 1, facts = e.facts }
			byIndex[#list] = { entry = e, fit = fit }
		end
	end
	local out = {}
	local limit = (money and budget) and math.floor(money * budget / 100) or nil
	for _, u in ipairs(QL.GearUpgradesFor(list, equipped, classFile, level)) do
		local b = byIndex[u.item]
		local e = b.entry
		out[#out + 1] = {
			name = e.name, link = e.link, itemId = e.itemId, itemKey = e.itemKey, price = e.price, icon = e.facts.icon,
			quality = e.facts.quality, slot = u.slot, from = u.from, to = u.to, gain = u.gain, later = u.later,
			fit = b.fit, afford = money == nil or e.price <= money, inBudget = limit == nil or e.price <= limit,
		}
	end
	table.sort(out, function(a, b)
		if a.later ~= b.later then return not a.later end -- wearable now first
		if a.gain ~= b.gain then return a.gain > b.gain end
		return a.price < b.price
	end)
	return out
end

-- Money ------------------------------------------------------------------------------------------------

local function money(v)
	v = math.floor(tonumber(v) or 0)
	local f = rawget(_G, "GetCoinTextureString")
	if type(f) == "function" then
		local ok, s = pcall(f, v)
		if ok and s then return s end
	end
	-- without the game's coin text: the parts that are not zero ("18s", "1g 5c", "0c" for nothing)
	local g, s, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 then parts[#parts + 1] = s .. "s" end
	if c > 0 then parts[#parts + 1] = c .. "c" end
	return #parts > 0 and table.concat(parts, " ") or "0c"
end
QL.MoneyText = money

local function playerMoney()
	local f = rawget(_G, "GetMoney")
	if type(f) ~= "function" then return nil end
	local ok, v = pcall(f)
	return ok and tonumber(v) or nil
end

local function classFile()
	if not UnitClass then return nil end
	local ok, _, file = pcall(UnitClass, "player")
	return ok and file or nil
end

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or ""
	return tostring(name) .. "-" .. tostring(realm)
end

-- The scan ---------------------------------------------------------------------------------------------

local scan -- { page, total, entries, waiting, level, started }
QL.auctionScan = nil

local function api()
	return rawget(_G, "QueryAuctionItems"), rawget(_G, "CanSendAuctionQuery"), rawget(_G, "GetNumAuctionItems"),
		rawget(_G, "GetAuctionItemInfo"), rawget(_G, "GetAuctionItemLink")
end

local function legacyOK()
	local query, can, num, info = api()
	return type(query) == "function" and type(num) == "function" and type(info) == "function" and type(can) == "function"
end

-- the newer auction house (C_AuctionHouse browse queries), as on WoW Forever
local function modern()
	local CA = rawget(_G, "C_AuctionHouse")
	if type(CA) == "table" and type(CA.SendBrowseQuery) == "function" and type(CA.GetBrowseResults) == "function" then return CA end
	return nil
end

function QL.AuctionSupported()
	return legacyOK() or modern() ~= nil
end

-- the auction house window: AuctionHouseFrame (newer client) or AuctionFrame (legacy)
local function auctionFrame()
	for _, name in ipairs({ "AuctionHouseFrame", "AuctionFrame" }) do
		local f = rawget(_G, name)
		if type(f) == "table" and f.IsShown then return f end
	end
	return nil
end

local function auctionOpen()
	local f = auctionFrame()
	return f ~= nil and f:IsShown() and true or false
end
QL.AuctionHouseOpen = auctionOpen

-- weapons and armour only, when the client takes a filter (Classic Era's filterData)
local function filters()
	return { { classID = 2 }, { classID = 4 } }
end

local function sendQuery()
	local query, can = api()
	if not pcall(can) or not can() then return false end
	local lv = scan.level
	local ok = pcall(query, "", math.max(1, lv - SPREAD), lv + (scan.above or 0), scan.page, true, 1, false, false, scan.noFilter and nil or filters())
	if not ok and not scan.noFilter then
		-- this client does not take the filter: ask for everything usable instead
		scan.noFilter = true
		ok = pcall(query, "", math.max(1, lv - SPREAD), lv + (scan.above or 0), scan.page, true, 1, false, false)
	end
	if not ok then
		QL.FinishAuctionScan(L("The auction house refused the search."))
		return false
	end
	scan.waiting = true
	scan.sentAt = GetTime and GetTime() or 0
	return true
end

local MAX_RESULTS = 600

local function modernQuery()
	local CA = modern()
	if type(CA.IsThrottledMessageSystemReady) == "function" then
		local ok, ready = pcall(CA.IsThrottledMessageSystemReady)
		if ok and ready == false then return false end
	end
	local E = rawget(_G, "Enum") or {}
	local F = E.AuctionHouseFilter or {}
	local filt = {}
	for _, k in ipairs({ "UsableOnly", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality" }) do
		if F[k] then filt[#filt + 1] = F[k] end
	end
	local S = E.AuctionHouseSortOrder or {}
	local lv = scan.level
	local q = { searchString = "", minLevel = math.max(1, lv - SPREAD), maxLevel = lv + (scan.above or 0), filters = filt,
		sorts = { { sortOrder = S.Price or 0, reverseSort = false } },
		itemClassFilters = scan.noFilter and {} or { { classID = 2 }, { classID = 4 } } }
	local ok = pcall(CA.SendBrowseQuery, q)
	if not ok and not scan.noFilter then
		scan.noFilter = true
		q.itemClassFilters = {}
		ok = pcall(CA.SendBrowseQuery, q)
	end
	if not ok then
		QL.FinishAuctionScan(L("The auction house refused the search."))
		return false
	end
	scan.waiting = true
	scan.sentAt = GetTime and GetTime() or 0
	return true
end

-- the browse results so far (they add up as more are asked for): one row per item kind, its lowest buyout
local function readModern()
	local CA = modern()
	local ok, list = pcall(CA.GetBrowseResults)
	if not ok or type(list) ~= "table" then return 0, true end
	local entries = {}
	local getStats = rawget(_G, "GetItemStats")
	for _, r in ipairs(list) do
		local key = type(r) == "table" and r.itemKey
		local id = type(key) == "table" and tonumber(key.itemID)
		local price = tonumber(r.minPrice)
		if id and price and price > 0 then
			local suffix = tonumber(key.itemSuffix) or 0
			local link = suffix ~= 0 and ("item:%d:0:0:0:0:0:%d"):format(id, suffix) or ("item:%d"):format(id)
			local facts = QL.ItemFacts(link) or QL.ItemFacts(id)
			local info
			if type(CA.GetItemKeyInfo) == "function" then
				local okI, i = pcall(CA.GetItemKeyInfo, key)
				if okI and type(i) == "table" then info = i end
			end
			if facts then
				local copy = {}
				for k, v in pairs(facts) do copy[k] = v end
				if info then
					copy.quality = tonumber(info.quality) or copy.quality
					copy.icon = info.iconFileID or copy.icon
				end
				local stats
				if type(getStats) == "function" then
					local okS, st = pcall(getStats, link)
					if okS and type(st) == "table" then stats = st end
				end
				entries[#entries + 1] = { name = facts.name or (info and info.itemName) or ("#" .. id), link = link, itemId = id,
					itemKey = { itemID = key.itemID, itemLevel = key.itemLevel, itemSuffix = key.itemSuffix, battlePetSpeciesID = key.battlePetSpeciesID },
					price = price, facts = copy, stats = stats }
			end
		end
	end
	scan.entries = entries
	local full = true
	if type(CA.HasFullBrowseResults) == "function" then
		local okF, f = pcall(CA.HasFullBrowseResults)
		if okF then full = f ~= false end
	end
	return #list, full
end

local function readPage()
	local _, _, num, info, linkOf = api()
	local ok, count, total = pcall(num, "list")
	if not ok then return 0, 0 end
	count, total = tonumber(count) or 0, tonumber(total) or 0
	local getStats = rawget(_G, "GetItemStats")
	for i = 1, count do
		local r = { pcall(info, "list", i) }
		if r[1] then
			local name, _, stack, quality, _, _, _, _, _, buyout = r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11]
			local itemId = tonumber(r[18])
			stack = tonumber(stack) or 1
			buyout = tonumber(buyout) or 0
			if type(name) == "string" and buyout > 0 and stack <= 1 then
				local link = type(linkOf) == "function" and select(2, pcall(linkOf, "list", i)) or nil
				if type(link) ~= "string" then link = nil end
				local facts = QL.ItemFacts and (link and QL.ItemFacts(link) or itemId and QL.ItemFacts(itemId))
				if facts then
					local stats
					if link and type(getStats) == "function" then
						local okS, s = pcall(getStats, link)
						if okS and type(s) == "table" then stats = s end
					end
					local copy = {}
					for k, v in pairs(facts) do copy[k] = v end
					copy.quality = tonumber(quality) or copy.quality
					scan.entries[#scan.entries + 1] = { name = name, link = link, itemId = itemId, price = buyout, facts = copy, stats = stats }
				end
			end
		end
	end
	return count, total
end

function QL.StartAuctionScan()
	if not QL.AuctionSupported() then
		QL.Print(L("This client's auction house cannot be searched by addons."), "warn")
		return false
	end
	if not auctionOpen() then
		QL.Print(L("Open the auction house first."), "warn")
		return false
	end
	local level = UnitLevel and tonumber(UnitLevel("player")) or 1
	scan = { page = 0, total = 0, entries = {}, level = level, above = 2, started = GetTime and GetTime() or 0,
		mode = legacyOK() and "legacy" or "modern" }
	QL.auctionScan = scan
	if QL.ClearGearCache then QL.ClearGearCache() end
	if scan.mode == "modern" then modernQuery() else sendQuery() end
	if QL.RefreshAuctionPanel then QL.RefreshAuctionPanel() end
	return true
end

-- Called on AUCTION_ITEM_LIST_UPDATE and by the panel's frame loop.
function QL.AuctionStep(fromEvent)
	if not scan then return end
	if scan.mode == "modern" then
		if scan.waiting then
			if not fromEvent then
				-- no answer for a long time: ask again, or keep what came
				if GetTime and scan.sentAt and GetTime() - scan.sentAt > 10 then
					if scan.page > 0 then QL.FinishAuctionScan() else scan.waiting = false end
				end
				return
			end
			scan.waiting = false
			local n, full = readModern()
			scan.total = n
			scan.page = scan.page + 1
			if QL.RefreshAuctionPanel then QL.RefreshAuctionPanel() end
			if full or n >= MAX_RESULTS or scan.page >= MAX_PAGES then
				QL.FinishAuctionScan()
				return
			end
			local CA = modern()
			if type(CA.RequestMoreBrowseResults) ~= "function" or not pcall(CA.RequestMoreBrowseResults) then
				QL.FinishAuctionScan()
				return
			end
			scan.waiting = true
			scan.sentAt = GetTime and GetTime() or 0
			return
		end
		modernQuery()
		return
	end
	if scan.waiting then
		if not fromEvent then
			-- no answer for a long time: ask again
			if GetTime and scan.sentAt and GetTime() - scan.sentAt > 10 then scan.waiting = false end
			return
		end
		scan.waiting = false
		local count, total = readPage()
		scan.total = total
		scan.page = scan.page + 1
		if QL.RefreshAuctionPanel then QL.RefreshAuctionPanel() end
		if count == 0 or scan.page * PAGE_SIZE >= total or scan.page >= MAX_PAGES then
			QL.FinishAuctionScan()
			return
		end
	end
	sendQuery()
end

local saved -- the rows of the last finished scan (this session)

function QL.FinishAuctionScan(err)
	if not scan then return end
	local s = scan
	scan, QL.auctionScan = nil, nil
	if err then
		QL.Print(err, "warn")
	else
		local db = QuestLineageDB
		if type(db) == "table" then
			db.ahScan = db.ahScan or {}
			local keep = {}
			for _, e in ipairs(s.entries) do
				local f = e.facts
				keep[#keep + 1] = { name = e.name, link = e.link, itemId = e.itemId, itemKey = e.itemKey, price = e.price, stats = e.stats,
					facts = { name = f.name, quality = f.quality, ilvl = f.ilvl, req = f.req, loc = f.loc, cls = f.cls, sub = f.sub, icon = f.icon } }
			end
			db.ahScan[charKey()] = { time = time and time() or 0, level = s.level, entries = keep, pages = s.page, total = s.total }
		end
	end
	saved = nil
	if QL.RefreshAuctionPanel then QL.RefreshAuctionPanel() end
	if QL.RefreshGearWindow then pcall(QL.RefreshGearWindow) end
end

function QL.AuctionScanData()
	local db = QuestLineageDB
	return type(db) == "table" and db.ahScan and db.ahScan[charKey()] or nil
end

-- The upgrades of the last scan against the gear you wear now.
function QL.AuctionResults()
	local data = QL.AuctionScanData()
	if not data then return nil end
	local level = UnitLevel and tonumber(UnitLevel("player")) or data.level
	local budget = tonumber(QL.DB().ahBudget) or 50
	for _, e in ipairs(data.entries or {}) do
		if e.facts and not e.facts.loc then
			local f = (e.link and QL.ItemFacts(e.link)) or (e.itemId and QL.ItemFacts(e.itemId))
			if f and f.loc then
				f.quality = e.facts.quality or f.quality
				e.facts = { name = f.name, quality = f.quality, ilvl = f.ilvl, req = f.req, loc = f.loc, cls = f.cls, sub = f.sub, icon = f.icon or e.facts.icon }
			end
		end
	end
	return QL.AuctionUpgrades(data.entries or {}, QL.EquippedGear(), classFile(), level, playerMoney(), budget), data
end

-- The quest that rewards at least as good an item for that slot, if any.
function QL.QuestRivalFor(row, ctx)
	if not QL.GearQuestUpgrades then return nil end
	local best
	for _, e in ipairs(QL.GearQuestUpgrades(ctx or QL.Context())) do
		if e.u.slot == row.slot and (QL.GearScore(e.u.to) or 0) >= (QL.GearScore(row.to) or 0) then
			if not best or e.inLog then best = e end
		end
	end
	return best and best.quest or nil
end

-- Search the auction house for one item, so the game's own list shows it to buy.
function QL.AuctionFind(name, itemKey)
	if not auctionOpen() or type(name) ~= "string" then return end
	if scan then QL.FinishAuctionScan(L("Scan stopped.")) end
	local ah = rawget(_G, "AuctionHouseFrame")
	if type(ah) == "table" and modern() then
		-- the game's own search, on the Buy tab, for the exact name in quotes: the auction house lists
		-- it the way it always does (a saved item key handed to its item page left the list in a muddle)
		local modes = rawget(_G, "AuctionHouseFrameDisplayMode")
		if type(ah.SetDisplayMode) == "function" and type(modes) == "table" and modes.Buy then
			pcall(ah.SetDisplayMode, ah, modes.Buy)
		end
		local text = name:find("^#") and name or ('"' .. name .. '"')
		local bar = ah.SearchBar
		if type(bar) == "table" then
			if type(bar.SetSearchText) == "function" then
				pcall(bar.SetSearchText, bar, text)
			elseif type(bar.SearchBox) == "table" and bar.SearchBox.SetText then
				pcall(bar.SearchBox.SetText, bar.SearchBox, text)
			end
			if type(bar.StartSearch) == "function" and pcall(bar.StartSearch, bar) then
				QL.lastAuctionFind = text
				return
			end
		end
		QL.Print(L("Search the auction house for: %s"):format(name), "info")
		return
	end
	local box = rawget(_G, "BrowseName")
	if type(box) == "table" and box.SetText then pcall(box.SetText, box, name) end
	local query, can = api()
	if type(can) == "function" and can() then
		pcall(query, name, nil, nil, 0, false, nil, false, true)
	else
		QL.Print(L("The auction house is busy: try again in a moment."), "warn")
	end
end

function QL.AgoText(seconds)
	seconds = math.max(0, math.floor(seconds or 0))
	if seconds < 90 then return L("just now") end
	if seconds < 5400 then return L("%d minutes ago"):format(math.floor(seconds / 60 + 0.5)) end
	if seconds < 129600 then return L("%d hours ago"):format(math.floor(seconds / 3600 + 0.5)) end
	return L("%d days ago"):format(math.floor(seconds / 86400 + 0.5))
end

-- The panel beside the auction house -------------------------------------------------------------------

local panel
local W, ROW_H = 330, 44
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function newRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, C.row)
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetWidth(2)
	r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT")
	r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
	r.icon:SetSize(28, 28)
	r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -8)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = T.Text(r, 11, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -5)
	r.name:SetPoint("TOPRIGHT", r, "TOPRIGHT", -84, -5)
	r.sub = T.Text(r, 10, C.muted)
	r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -19)
	r.sub:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -19)
	r.note = T.Text(r, 9, C.dim)
	r.note:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -31)
	r.note:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -31)
	r.price = T.Text(r, 10, C.text, nil, true)
	r.price:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -5)
	r.price:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		local gt = rawget(_G, "GameTooltip")
		if self.link and gt and gt.SetOwner then
			gt:SetOwner(self, "ANCHOR_RIGHT")
			pcall(gt.SetHyperlink, gt, self.link)
			gt:AddLine(" ")
			gt:AddLine(L("Click: find it in the auction house"), 0.24, 0.84, 0.78)
			gt:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		T.Color(self.bg, C.row)
		local gt = rawget(_G, "GameTooltip")
		if gt and gt.Hide then gt:Hide() end
	end)
	r:SetScript("OnClick", function(self) QL.AuctionFind(self.itemName, self.itemKey) end)
	return r
end

local function buildPanel()
	local T = QL.Theme
	local C = T.C
	local f = CreateFrame("Frame", "QuestLineageAuction", UIParent)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	f:SetSize(W, 480)
	f:SetFrameStrata("HIGH")
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:EnableMouse(true)
	-- moved by dragging anywhere on it; the spot is saved; right-click puts it back beside the auction house
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then
			QL.DB().ahPanelPoint = { left, top }
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
	end)
	f:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" then
			QL.DB().ahPanelPoint = nil
			if QL.ShowAuctionPanel then QL.ShowAuctionPanel() end
		end
	end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	f.stripe = f:CreateTexture(nil, "ARTWORK")
	f.stripe:SetTexture(T.WHITE)
	f.stripe:SetPoint("TOPLEFT", 1, -1); f.stripe:SetPoint("TOPRIGHT", -1, -1)
	f.stripe:SetHeight(3)
	T.Gradient(f.stripe, "HORIZONTAL", C.accent, C.accent2)
	f.kicker = T.Text(f, 9, C.muted, nil, true)
	f.kicker:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -12)
	f.kicker:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
	f.title = T.Text(f, 15, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -26)
	f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -26)
	f.sub = T.Text(f, 10, C.dim)
	f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -48)
	f.sub:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -48)
	f.scan = T.Button(f, W - 24, 26)
	f.scan:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -66)
	f.scan:SetActive(true)
	f.scan:SetScript("OnClick", function()
		if scan then QL.FinishAuctionScan(L("Scan stopped.")) else QL.StartAuctionScan() end
	end)
	f.bar = T.Bar and T.Bar(f, 3) or nil
	if f.bar then
		f.bar:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -96)
		f.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -96)
	end
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -104)
	f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 62)
	f.rows = {}
	f.empty = T.Text(f.scroll.child, 11, C.muted)
	f.empty:SetPoint("TOPLEFT", f.scroll.child, "TOPLEFT", 4, -6)
	f.empty:SetWidth(W - 40)
	if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
	f.empty:SetJustifyH("LEFT")
	f.note = T.Text(f, 9, C.dim)
	f.note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
	f.note:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 8)
	if f.note.SetWordWrap then f.note:SetWordWrap(true) end
	f.note:SetJustifyH("LEFT")
	-- drives the scan: the next page as soon as the game allows a query
	f:SetScript("OnUpdate", function(self, elapsed)
		self.tick = (self.tick or 0) + (elapsed or 0)
		if self.tick < 0.2 then return end
		self.tick = 0
		if scan and not scan.waiting then QL.AuctionStep(false) end
	end)
	return f
end

function QL.RefreshAuctionPanel()
	if not panel or not panel:IsShown() then return end
	local T = QL.Theme
	local C = T.C
	local have = playerMoney()
	local budget = tonumber(QL.DB().ahBudget) or 50
	panel.kicker:SetText(L("AUCTION HOUSE") .. "  ·  " .. L("FOR YOU"))
	panel.title:SetText(L("Upgrades you can buy"))
	panel.scan:SetLabel(scan and L("Stop scan") or L("Scan for upgrades"))
	panel.note:SetText(L("Level and quality against what you wear, stats only checked for your class: an estimate. QuestLineage never buys; a click finds the item, you buy it.") .. "\n" .. L("Drag to move · right-click: back beside the auction house"))
	for _, r in ipairs(panel.rows) do r:Hide() end
	if scan then
		local pages = scan.total > 0 and math.min(MAX_PAGES, math.ceil(scan.total / PAGE_SIZE)) or 0
		panel.sub:SetText(L("Scanning… page %d of %s · %d items read"):format(scan.page + (scan.waiting and 1 or 0), pages > 0 and tostring(pages) or "?", #scan.entries))
		if panel.bar then panel.bar:SetValue(pages > 0 and math.min(1, scan.page / pages) or 0) end
	elseif panel.bar then
		panel.bar:SetValue(0)
	end
	local rows, data = QL.AuctionResults()
	if not scan then
		if data then
			panel.sub:SetText(L("Scanned %s · %d items read · budget %d%% of your money"):format(QL.AgoText((time and time() or 0) - (data.time or 0)), #(data.entries or {}), budget))
		else
			panel.sub:SetText(L("Not scanned yet. Budget: %d%% of your money"):format(budget))
		end
	end
	if not rows or #rows == 0 then
		panel.empty:SetText(data and L("No upgrades found for your level. Try again later: auctions change.")
			or L("Scan the auction house for weapons and armour around your level that beat what you wear."))
		panel.empty:Show()
		panel.scroll:SetContentHeight(60)
		return
	end
	panel.empty:Hide()
	local ctx = QL.Context()
	local y = 0
	local width = W - 24 - 8
	for i, row in ipairs(rows) do
		if i > 25 then break end
		local r = panel.rows[i]
		if not r then r = newRow(panel.scroll.child); panel.rows[i] = r end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", panel.scroll.child, "TOPLEFT", 0, -y)
		r:SetWidth(width)
		r.link, r.itemName, r.itemKey = row.link, row.name, row.itemKey
		r.icon:SetTexture(row.icon or QUESTION)
		local qc = QL.GEAR_QUALITY_COLORS[row.quality or 1] or C.text
		r.name:SetText(T.Hex(qc) .. row.name .. "|r")
		r.sub:SetText(QL.UpgradeText(row) .. ((row.fit == "good") and ("  ·  " .. L("stats for your class")) or ""))
		local priceColor = (not row.afford) and C.danger or ((not row.inBudget) and C.dim or C.text)
		r.price:SetText(T.Hex(priceColor) .. money(row.price) .. "|r")
		local rival = QL.QuestRivalFor(row, ctx)
		local note
		if rival then
			note = T.Hex(C.accent) .. L("A quest gives one: %s"):format(QL.QuestTitle(rival)) .. "|r"
		elseif not row.afford then
			note = T.Hex(C.danger) .. L("Not enough money") .. "|r"
		elseif not row.inBudget then
			note = L("Over your budget")
		end
		r.note:SetText(note or "")
		local edge = rival and C.accent or (not row.afford and C.danger) or (not row.inBudget and C.dim) or (QL.Theme.STATUS and QL.Theme.STATUS.done or C.accent)
		T.Color(r.edge, edge)
		r:SetAlpha((row.afford and row.inBudget) and 1 or 0.7)
		r:Show()
		y = y + ROW_H + 2
	end
	panel.scroll:SetContentHeight(y + 4)
	QL.auctionRowsShown = rows
end

local function showPanel()
	if not CreateFrame or QL.DB().ahPanel == false then return end
	if not panel then panel = buildPanel() end
	-- beside the auction house window (loaded on demand, so found when shown)
	local host = auctionFrame()
	local saved = QL.DB().ahPanelPoint
	panel:ClearAllPoints()
	if host then pcall(panel.SetParent, panel, host) end
	if type(saved) == "table" and tonumber(saved[1]) and tonumber(saved[2]) then
		panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved[1], saved[2])
	elseif host then
		panel:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -12)
	else
		pcall(panel.SetParent, panel, UIParent)
		panel:SetPoint("RIGHT", UIParent, "RIGHT", -20, 0)
	end
	panel:SetFrameStrata("HIGH")
	panel:Show()
	QL.auctionPanel = panel
	pcall(QL.RefreshAuctionPanel)
end

local function hidePanel()
	if scan then QL.FinishAuctionScan(L("Scan stopped.")) end
	if panel then panel:Hide() end
end

if QL.Event then
	QL.Event("AUCTION_HOUSE_SHOW", function() if C_Timer and C_Timer.After then C_Timer.After(0, showPanel) else showPanel() end end)
	QL.Event("AUCTION_HOUSE_CLOSED", hidePanel)
	QL.Event("AUCTION_ITEM_LIST_UPDATE", function() if scan and scan.mode == "legacy" and scan.waiting then QL.AuctionStep(true) end end)
	local function browse() if scan and scan.mode == "modern" and scan.waiting then QL.AuctionStep(true) end end
	QL.Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", browse)
	QL.Event("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browse)
	QL.Event("AUCTION_HOUSE_BROWSE_FAILURE", function() if scan and scan.mode == "modern" then QL.FinishAuctionScan(L("The auction house refused the search.")) end end)
	QL.Event("PLAYER_MONEY", function() if panel and panel:IsShown() and not scan then pcall(QL.RefreshAuctionPanel) end end)
end
QL.ShowAuctionPanel = showPanel

-- /ql ah test: what this client offers addons
function QL.AuctionDebug()
	local query, can, num, info, link = api()
	QL.Chat("QueryAuctionItems: " .. type(query) .. " · CanSendAuctionQuery: " .. type(can) .. " · GetNumAuctionItems: " .. type(num)
		.. " · GetAuctionItemInfo: " .. type(info) .. " · GetAuctionItemLink: " .. type(link) .. " · GetItemStats: " .. type(rawget(_G, "GetItemStats")))
	local CA = rawget(_G, "C_AuctionHouse")
	local function has(n) return type(CA) == "table" and type(CA[n]) == "function" and "yes" or "no" end
	QL.Chat("C_AuctionHouse: " .. type(CA) .. " · SendBrowseQuery " .. has("SendBrowseQuery") .. " · GetBrowseResults " .. has("GetBrowseResults")
		.. " · RequestMoreBrowseResults " .. has("RequestMoreBrowseResults") .. " · GetItemKeyInfo " .. has("GetItemKeyInfo"))
	local host = auctionFrame()
	QL.Chat("window: " .. tostring(host and host.GetName and host:GetName() or "none") .. " · open: " .. tostring(auctionOpen())
		.. " · mode: " .. (legacyOK() and "legacy" or modern() and "C_AuctionHouse" or "none")
		.. " · panel: " .. tostring(panel and panel:IsShown() or false))
	local data = QL.AuctionScanData()
	if data then
		QL.Chat(("last scan: %s, %d pages, %d of %d listed items read"):format(QL.AgoText((time and time() or 0) - (data.time or 0)), data.pages or 0, #(data.entries or {}), data.total or 0))
		local rows = QL.AuctionResults()
		QL.Chat(("upgrades now: %d"):format(rows and #rows or 0))
	else
		QL.Chat("no scan yet for this character")
	end
	if scan then QL.Chat(("scanning (%s): step %d, waiting %s, %d read, no filter %s"):format(scan.mode, scan.page, tostring(scan.waiting), #scan.entries, tostring(scan.noFilter))) end
end

-- the language changed: the open panel in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshAuctionPanel then pcall(QL.RefreshAuctionPanel) end end)
