-- Quest items: which of your quests need an item, so it is not sold or thrown away.
--   item tooltips   a line per logged quest that needs the item: the quest's title and your count
--                   (green once that objective is done), or "used for this quest" for an item the
--                   quest hands you or needs as a source (setting itemTooltip)
--   bag marks       a small quest mark on bag slots holding such an item (setting bagMarks); the
--                   game's own bag frames only (ContainerFrame1..13, the combined bag)
--   QL.ItemQuests(item, ctx) -> { {quest, have, need, done, use}, ... }   cached per context table
-- Only post-hooks; a mark is our own texture on the slot, hidden again when the item goes.

local _, QL = ...
QL = QL or {}

local MAX_LINES = 3
local function L(s) return QL.L and QL.L(s) or s end

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then return nil end
	return a, b, c
end

-- Which quests need which item ------------------------------------------------------------------

local cache = setmetatable({}, { __mode = "k" })

local function buildIndex(ctx)
	local byItem = {}
	local function add(item, entry)
		if type(item) ~= "number" then return end
		local list = byItem[item]
		if not list then list = {}; byItem[item] = list end
		for _, e in ipairs(list) do if e.quest == entry.quest then return end end
		list[#list + 1] = entry
	end
	local ids = {}
	for q in pairs(ctx.log or {}) do ids[#ids + 1] = q end
	table.sort(ids)
	for _, q in ipairs(ids) do
		for _, row in ipairs(QL.ObjectiveRows and QL.ObjectiveRows(q, ctx) or {}) do
			local t = row.task
			if t and t.kind == "item" then
				add(t.id, { quest = q, have = row.have, need = row.need, done = row.done and true or false })
			end
		end
		for _, item in ipairs(QL.Ids(QL.Q(q, "sourceItemId"))) do add(item, { quest = q, use = true }) end
		for _, item in ipairs(QL.Ids(QL.Q(q, "requiredSourceItems"))) do add(item, { quest = q, use = true }) end
	end
	return byItem
end

function QL.ItemQuests(item, ctx)
	ctx = ctx or (QL.Context and QL.Context())
	if type(ctx) ~= "table" or type(item) ~= "number" then return {} end
	local index = cache[ctx]
	if not index then index = buildIndex(ctx); cache[ctx] = index end
	return index[item] or {}
end

-- Quests you have not taken yet that will ask for an item (a chain's next quest wants what the
-- one before gave): the quests of the database that name the item, not done, not in your log, still
-- reachable (available, waiting for a quest before it, or a few levels ahead), at a level near yours.
-- An item that very many quests ask for is a common one (cloth, meat): no warning for it.
-- -> { {quest, level, status}, ... } nearest level first, at most 4
local LATER_COMMON = 6
local LATER_BELOW, LATER_ABOVE = 5, 5
function QL.ItemNeededLater(item, ctx)
	ctx = ctx or (QL.Context and QL.Context())
	local index = QL.index
	local needs = type(item) == "number" and index and index.itemNeeds and index.itemNeeds[item]
	if type(needs) ~= "table" or type(ctx) ~= "table" then return {} end
	if #needs > LATER_COMMON then return {} end
	-- trade goods (cloth, ore, leather) are gathered and sold by the stack: never a warning
	local classID = rawget(_G, "GetItemInfoInstant") and select(6, call(rawget(_G, "GetItemInfoInstant"), item))
	if classID == 7 then return {} end
	local level = tonumber(ctx.level) or 1
	local out = {}
	for _, q in ipairs(needs) do
		if not (ctx.log and ctx.log[q]) and not (ctx.done and ctx.done[q]) then
			local st = QL.NodeStatus and QL.NodeStatus(q, ctx, true)
			if st == "available" or st == "locked" or st == "toolow" then
				local lv = QL.QuestLevel and QL.QuestLevel(q)
				if type(lv) == "number" and lv >= level - LATER_BELOW and lv <= level + LATER_ABOVE then
					out[#out + 1] = { quest = q, level = lv, status = st }
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.level ~= b.level then return a.level < b.level end
		return a.quest < b.quest
	end)
	while #out > 4 do out[#out] = nil end
	return out
end

-- Tooltip lines -----------------------------------------------------------------------------------

local function hex(r, g, b) return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255) end

-- the lines for one item (pure enough to test): { text, ... }
function QL.ItemTooltipLines(item, ctx)
	local out = {}
	for _, e in ipairs(QL.ItemQuests(item, ctx)) do
		if #out >= MAX_LINES then break end
		local title = hex(0.5, 0.83, 1) .. (QL.QuestTitle and QL.QuestTitle(e.quest) or ("#" .. e.quest)) .. "|r"
		local tail
		if e.use then
			tail = hex(0.58, 0.62, 0.68) .. L("used for this quest") .. "|r"
		elseif e.done then
			tail = hex(0.4, 0.85, 0.5) .. L("done") .. "|r"
		elseif e.need and e.need > 0 then
			tail = hex(0.95, 0.8, 0.35) .. ("%d/%d"):format(e.have or 0, e.need) .. "|r"
		else
			tail = hex(0.95, 0.8, 0.35) .. L("needed") .. "|r"
		end
		out[#out + 1] = title .. "  " .. tail
	end
	-- quests not taken yet that will need it
	for _, e in ipairs(QL.ItemNeededLater and QL.ItemNeededLater(item, ctx) or {}) do
		if #out >= MAX_LINES then break end
		local title = hex(0.5, 0.83, 1) .. (QL.QuestTitle and QL.QuestTitle(e.quest) or ("#" .. e.quest)) .. "|r"
		out[#out + 1] = title .. "  " .. hex(0.58, 0.62, 0.68) .. L("needed later") .. " · " .. L("Lv %d"):format(e.level) .. "|r"
	end
	return out
end

local function addItemLines(tooltip, item)
	if QL.DB().itemTooltip == false or not item then return 0 end
	local lines = QL.ItemTooltipLines(item)
	for _, text in ipairs(lines) do
		tooltip:AddLine(text, 0.85, 0.85, 0.85, true)
		if QL.StyleTooltipLine then QL.StyleTooltipLine(tooltip) end
	end
	return #lines
end

local function itemFromLink(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function hookItemTooltips()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if tooltip ~= GameTooltip and tooltip ~= rawget(_G, "ItemRefTooltip") then return end
			local item = data and tonumber(data.id)
			if not item and tooltip.GetItem then item = itemFromLink(select(2, tooltip:GetItem())) end
			local ok, err = pcall(addItemLines, tooltip, item)
			if not ok then QL.Debug("item tooltip: " .. tostring(err)) end
		end)
	elseif GameTooltip and GameTooltip.HookScript then
		local function onItem(tooltip)
			local item = tooltip.GetItem and itemFromLink(select(2, tooltip:GetItem()))
			local ok, added = pcall(addItemLines, tooltip, item)
			if ok and added and added > 0 then tooltip:Show() end
		end
		pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", onItem)
		local ref = rawget(_G, "ItemRefTooltip")
		if ref and ref.HookScript then pcall(ref.HookScript, ref, "OnTooltipSetItem", onItem) end
	end
end

-- Bag marks -----------------------------------------------------------------------------------------

local marks = setmetatable({}, { __mode = "k" }) -- slot button -> our texture

local function containerItem(bag, slot)
	if type(bag) ~= "number" or type(slot) ~= "number" then return nil end
	local id = C_Container and call(C_Container.GetContainerItemID, bag, slot)
	if id == nil then id = call(rawget(_G, "GetContainerItemID"), bag, slot) end
	return tonumber(id)
end

-- the colour of a mark: amber while a logged quest still needs the item, green once all are done,
-- soft blue when only a quest you will take asks for it
local function markColor(entries)
	local allDone, onlyLater = true, true
	for _, e in ipairs(entries) do
		if not e.done and not e.use then allDone = false end
		if not e.later then onlyLater = false end
	end
	if onlyLater then return 0.55, 0.75, 1, 0.95 end
	if allDone then return 0.4, 0.85, 0.5, 1 end
	return 0.95, 0.8, 0.35, 1
end

local function setMark(button, entries)
	local m = marks[button]
	if not entries or #entries == 0 then
		if m then m:Hide() end
		return
	end
	if not m then
		m = button:CreateTexture(nil, "OVERLAY", nil, 7)
		m:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\quest_mark")
		m:SetSize(14, 14)
		m:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		marks[button] = m
	end
	m:SetVertexColor(markColor(entries))
	m:Show()
end

-- Every item button of a bag frame: fn(button, bag, slot, item). The game's own frames only.
local function eachButton(frame, fn)
	if type(frame) ~= "table" or not frame.IsShown or not frame:IsShown() then return 0 end
	local n = 0
	local function handle(button, bag)
		if type(button) ~= "table" then return end
		local slot = button.GetID and button:GetID()
		if type(button.GetBagID) == "function" then
			local b = call(button.GetBagID, button)
			if type(b) == "number" then bag = b end
		end
		n = n + 1
		fn(button, bag, slot, containerItem(bag, slot))
	end
	local bag = frame.GetID and frame:GetID()
	local ok, iter, state, init = false, nil, nil, nil
	if type(frame.EnumerateValidItems) == "function" then ok, iter, state, init = pcall(frame.EnumerateValidItems, frame) end
	if ok and type(iter) == "function" then
		for _, button in iter, state, init do handle(button, bag) end
	else
		local name = frame.GetName and frame:GetName()
		for j = 1, 40 do
			local button = name and _G[name .. "Item" .. j]
			if not button then break end
			handle(button, bag)
		end
	end
	return n
end

-- what a bag item means for your quests: the quests of your log that ask for it, else the ones
-- you will take (the same lines the tooltip gives), as entries for setMark
local function markEntries(item, ctx)
	local entries = QL.ItemQuests(item, ctx)
	if #entries > 0 then return entries end
	if QL.DB().bagMarksLater == false then return nil end
	local later = QL.ItemNeededLater(item, ctx)
	if #later == 0 then return nil end
	local out = {}
	for _, e in ipairs(later) do out[#out + 1] = { quest = e.quest, later = true } end
	return out
end

local function markFrame(frame, ctx, on)
	local n = 0
	eachButton(frame, function(button, _, _, item)
		local entries = on and item and markEntries(item, ctx) or nil
		setMark(button, entries)
		if entries and #entries > 0 then n = n + 1 end
	end)
	return n
end

-- /ql bag: why a bag item has no mark (frames found, buttons, items, what the quests say)
function QL.BagDebug()
	local chat = QL.Chat or print
	local ctx = QL.Context and QL.Context()
	chat(("QuestLineage: bag marks setting %s · for coming quests %s"):format(tostring(QL.DB().bagMarks ~= false), tostring(QL.DB().bagMarksLater ~= false)))
	local frames, shown = 0, 0
	local function look(name, frame)
		if type(frame) ~= "table" then return end
		frames = frames + 1
		local visible = frame.IsShown and frame:IsShown() == true
		if not visible then chat(("  %s: exists, hidden"):format(name)); return end
		shown = shown + 1
		local buttons, items, marked = 0, 0, 0
		local list = {}
		eachButton(frame, function(_, _, _, item)
			buttons = buttons + 1
			if item then
				items = items + 1
				local entries = markEntries(item, ctx)
				if entries and #entries > 0 then
					marked = marked + 1
					if #list < 6 then list[#list + 1] = ("%s (%d)"):format(tostring(QL.I(item, "name") or item), #entries) end
				end
			end
		end)
		chat(("  %s: shown · %d buttons · %d items · %d should be marked%s"):format(name, buttons, items, marked, #list > 0 and (": " .. table.concat(list, ", ")) or ""))
	end
	for i = 1, 13 do look("ContainerFrame" .. i, _G["ContainerFrame" .. i]) end
	look("ContainerFrameCombinedBags", rawget(_G, "ContainerFrameCombinedBags"))
	local b = rawget(_G, "Baganator")
	if type(b) == "table" and type(b.API) == "table" then
		local active = type(b.API.IsCornerWidgetActive) == "function" and select(2, pcall(b.API.IsCornerWidgetActive, BAGANATOR_ID))
		chat(("  Baganator found · QuestLineage widget registered: %s · switched on in its corners: %s"):format(tostring(baganatorRegistered), tostring(active)))
		if baganatorRegistered and not active then chat("  Baganator settings > Icon corners: add \"QuestLineage: quest items\" to a corner.") end
	end
	chat(("  frames found: %d · shown: %d · marks drawn: %s"):format(frames, shown, tostring(QL.bagMarksShown)))
	if shown == 0 and not baganatorRegistered then chat("  Open your bags first (B), or a bag addon replaces the game's bag frames: its slots cannot be marked.") end
end

function QL.RefreshBagMarks()
	local on = QL.DB().bagMarks ~= false
	local ctx = QL.Context and QL.Context()
	local n = 0
	for i = 1, 13 do n = n + markFrame(_G["ContainerFrame" .. i], ctx, on) end
	n = n + markFrame(rawget(_G, "ContainerFrameCombinedBags"), ctx, on)
	QL.bagMarksShown = n
	return n
end

-- Baganator (a bag addon that replaces the game's bag frames): its own corner widget API, the way it
-- lets other addons put a mark on an item button. The widget is added to the top left corner the
-- first time; the user can move or remove it in Baganator's settings (Icon corners).
local BAGANATOR_ID = "questlineage_quest_items"
local baganatorRegistered = false
local function registerBaganator()
	if baganatorRegistered then return true end
	local b = rawget(_G, "Baganator")
	local api = type(b) == "table" and b.API
	if type(api) ~= "table" or type(api.RegisterCornerWidget) ~= "function" then return false end
	local ok, err = pcall(api.RegisterCornerWidget, "QuestLineage: " .. L("quest items"), BAGANATOR_ID,
		function(mark, details)
			if QL.DB().bagMarks == false or type(details) ~= "table" then return false end
			local item = tonumber(details.itemID) or itemFromLink(details.itemLink)
			if not item then return false end
			local entries = markEntries(item, QL.Context and QL.Context())
			if not entries or #entries == 0 then return false end
			mark:SetVertexColor(markColor(entries))
			return true
		end,
		function(itemButton)
			local t = itemButton:CreateTexture(nil, "OVERLAY")
			t:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\quest_mark")
			t:SetSize(14, 14)
			t.padding = 0
			return t
		end,
		{ corner = "top_left", priority = 1 }, true)
	if not ok then QL.Debug("Baganator widget: " .. tostring(err)); return false end
	baganatorRegistered = true
	return true
end
-- Baganator draws again on its own events; ours (the quest log, a setting) ask it to
local function refreshBaganator()
	local b = rawget(_G, "Baganator")
	local api = type(b) == "table" and b.API
	if baganatorRegistered and type(api) == "table" and type(api.RequestItemButtonsRefresh) == "function" then
		pcall(api.RequestItemButtonsRefresh)
	end
end

local soon = false
local function refreshSoon()
	if soon then return end
	soon = true
	local function go()
		soon = false
		local ok, err = pcall(QL.RefreshBagMarks)
		if not ok then QL.Debug("bag marks: " .. tostring(err)) end
		refreshBaganator()
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.05, go) else go() end
end

local function hookBags()
	if type(rawget(_G, "ContainerFrame_Update")) == "function" then pcall(hooksecurefunc, "ContainerFrame_Update", refreshSoon) end
	for i = 1, 13 do
		local f = _G["ContainerFrame" .. i]
		if f and f.HookScript then pcall(f.HookScript, f, "OnShow", refreshSoon) end
	end
	local combined = rawget(_G, "ContainerFrameCombinedBags")
	if combined and combined.HookScript then pcall(combined.HookScript, combined, "OnShow", refreshSoon) end
end

-- A sale of an item a quest needs ---------------------------------------------------------------------
-- The game cannot be stopped from selling (a hook runs after the sale), so the sale is noticed the
-- moment it happens: the vendor's buyback list gains an entry (compared before and after, whatever
-- its order), and when a quest of yours, or one you will take, asks for that item a card says so and
-- how to get it back while the buyback list still holds it.
local buybackSeen = {}
local function buybackSnapshot()
	local snap = {}
	local count = call(rawget(_G, "GetNumBuybackItems")) or (C_MerchantFrame and call(C_MerchantFrame.GetNumBuybackItems)) or 0
	for i = 1, tonumber(count) or 0 do
		local link = call(rawget(_G, "GetBuybackItemLink"), i) or (C_MerchantFrame and call(C_MerchantFrame.GetBuybackItemLink, i))
		if type(link) == "string" then
			local qty = select(4, call(rawget(_G, "GetBuybackItemInfo"), i)) or 1
			local key = link .. "#" .. tostring(qty)
			snap[key] = (snap[key] or 0) + 1
		end
	end
	return snap
end

-- the quests a sold item matters to: { {quest, text}, ... } (logged ones first)
function QL.SoldItemQuests(item, ctx)
	local out = {}
	for _, e in ipairs(QL.ItemQuests(item, ctx)) do
		if not e.done then
			local tail = e.use and L("used for this quest") or (e.need and e.need > 0 and ("%d/%d"):format(e.have or 0, e.need)) or L("needed")
			out[#out + 1] = { quest = e.quest, text = tail, logged = true }
		end
	end
	for _, e in ipairs(QL.ItemNeededLater(item, ctx)) do
		out[#out + 1] = { quest = e.quest, text = L("not taken yet") .. " · " .. L("Lv %d"):format(e.level), logged = false }
	end
	return out
end

function QL.WarnSoldItem(link)
	local item = itemFromLink(link)
	if not item or QL.DB().itemSaleWarning == false then return false end
	local ctx = QL.Context and QL.Context()
	local list = QL.SoldItemQuests(item, ctx)
	if #list == 0 then return false end
	local name = type(link) == "string" and link:match("%[(.-)%]") or ("#" .. item)
	local lines = {}
	for i, e in ipairs(list) do
		if i > 3 then break end
		lines[#lines + 1] = hex(0.5, 0.83, 1) .. (QL.QuestTitle and QL.QuestTitle(e.quest) or ("#" .. e.quest)) .. "|r  " .. hex(0.95, 0.8, 0.35) .. e.text .. "|r"
	end
	local text = L("You sold %s, which a quest needs:"):format(hex(1, 1, 1) .. name .. "|r") .. "\n" .. table.concat(lines, "\n")
		.. "\n" .. hex(0.58, 0.62, 0.68) .. L("Right-click it in the vendor's Buyback tab to get it back.") .. "|r"
	QL.lastSoldWarning = { item = item, quests = list }
	if QL.DB().toasts ~= false and QL.Toast then
		local ok = pcall(QL.Toast, text, "warn", { head = L("SOLD: A QUEST NEEDS IT"), life = 20 })
		if ok then return true end
	end
	if QL.Chat then QL.Chat(text) end
	return true
end

-- the entries the buyback list gained since the last look
function QL.CheckSale()
	local now = buybackSnapshot()
	local warned = false
	for key, n in pairs(now) do
		if (buybackSeen[key] or 0) < n then
			local ok, did = pcall(QL.WarnSoldItem, (key:match("^(.*)#[^#]*$")))
			if ok and did then warned = true end
		end
	end
	buybackSeen = now
	return warned
end

QL.Event("MERCHANT_SHOW", function() buybackSeen = buybackSnapshot() end)
QL.Event("MERCHANT_UPDATE", function() local ok, err = pcall(QL.CheckSale); if not ok then QL.Debug("sale check: " .. tostring(err)) end end)

QL.Event("PLAYER_LOGIN", function()
	pcall(registerBaganator)
	local ok, err = pcall(hookItemTooltips)
	if not ok then QL.Debug("item tooltip hook: " .. tostring(err)) end
	ok, err = pcall(hookBags)
	if not ok then QL.Debug("bag hook: " .. tostring(err)) end
end)
QL.Event("BAG_UPDATE_DELAYED", refreshSoon)
QL.On("STATE_CHANGED", refreshSoon)
QL.On("SETTING_CHANGED", function(key) if key == "bagMarks" then refreshSoon() end end)
