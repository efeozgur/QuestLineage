-- Quest items: quests that will need an item (not in the log yet), and the card after selling one.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Nav.lua"))("QuestLineage", QL)
assert(loadfile("Items.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq
QL.BuildIndexNow()

-- quest 3 ("The Gathering", level 5, behind quests 2 and 4) asks for item 501
local ctx = QL.TestContext({ level = 5, log = {}, done = {} })
local later = QL.ItemNeededLater(501, ctx)
Eq(#later, 1, "a quest not taken yet needs item 501")
Eq(later[1].quest, 3, "it is quest 3")
Eq(later[1].status, "locked", "waiting for the quests before it")
Eq(#QL.ItemNeededLater(999, ctx), 0, "an item nobody needs")

-- in the log the other line speaks (ItemQuests), not "later"
local logged = QL.TestContext({ level = 5, log = { [3] = true }, done = {} })
Eq(#QL.ItemNeededLater(501, logged), 0, "a logged quest is not 'later'")
-- done: no longer needed
local doneCtx = QL.TestContext({ level = 5, log = {}, done = { [3] = true } })
Eq(#QL.ItemNeededLater(501, doneCtx), 0, "a done quest does not need it")
-- a quest far above or below your level is no warning
local high = QL.TestContext({ level = 40, log = {}, done = {} })
Eq(#QL.ItemNeededLater(501, high), 0, "a quest 35 levels below your level is not 'later'")

-- the tooltip names it
local lines = QL.ItemTooltipLines(501, ctx)
Eq(#lines, 1, "one tooltip line")
Check(lines[1]:find("The Gathering", 1, true), "the line names the quest")


-- finding an item again: the Search tab's items
QL.Context = function() return ctx end
local found = QL.SearchItems("rib")
Eq(#found, 1, "a quest item is found by part of its name")
Eq(found[1].id, 501, "it is item 501")
Eq(found[1].quests[1], 3, "quest 3 asks for it")
Eq(#QL.SearchItems("zzzz"), 0, "no match")
Eq(#QL.SearchItems("r"), 0, "one letter is too little")
local doneCtx2 = QL.TestContext({ level = 5, log = {}, done = { [3] = true } })
QL.Context = function() return doneCtx2 end
Eq(#QL.SearchItems("rib")[1].quests, 0, "a done quest no longer counts")
QL.Context = function() return ctx end


-- an item nobody is listed as dropping: the reward quest's hand-in is a place (Nav.lua)
do
	local realI, realTarget = QL.I, QL.QuestStageTarget
	QL.I = function(id, field)
		if id == 900 then
			if field == "name" then return "Reward Blade" end
			if field == "questRewards" then return { 1 } end
			return nil
		end
		return realI(id, field)
	end
	QL.QuestStageTarget = function(id, stage)
		if id == 1 and stage == "turnin" then return { kind = "turnin", points = { { map = 1411, x = 0.5, y = 0.5 } } } end
		return realTarget and realTarget(id, stage) or nil
	end
	local sources = QL.ItemOtherSources(900)
	Eq(#sources, 1, "the reward quest is a source")
	Eq(sources[1].kind, "reward", "of the kind reward")
	Eq(#sources[1].points, 1, "with its hand-in spot")
	Eq(#QL.SpawnPoints("item", 900), 1, "the arrow gets that spot when nobody drops it")
	Eq(#QL.ItemOtherSources(501), 0, "an item that drops somewhere needs no other source")
	QL.I, QL.QuestStageTarget = realI, realTarget
end


-- Baganator: our mark goes in through its corner widget API
do
	local registered
	Baganator = { API = {
		RegisterCornerWidget = function(label, id, onUpdate, onInit, pos, fast)
			registered = { label = label, id = id, onUpdate = onUpdate, onInit = onInit, pos = pos, fast = fast }
		end,
		RequestItemButtonsRefresh = function() end,
		IsCornerWidgetActive = function() return true end,
	} }
	for _, fn in ipairs(QL.events["PLAYER_LOGIN"] or {}) do pcall(fn, "PLAYER_LOGIN") end
	Check(registered ~= nil, "the widget is registered with Baganator at login")
	Eq(registered.id, "questlineage_quest_items", "its id")
	Eq(registered.pos.corner, "top_left", "in the top left corner at first")
	local made = {}
	local mark = { SetVertexColor = function(_, r, g, b, a) made.color = { r, g, b, a } end }
	QL.Context = function() return ctx end
	Eq(registered.onUpdate(mark, { itemLink = "|cffffffff|Hitem:501::::::::5:|h[Bob's Rib]|h|r", itemCount = 1 }), true, "an item a coming quest needs gets the mark")
	Check(made.color and made.color[3] > made.color[1], "soft blue for a quest you will take")
	Eq(registered.onUpdate(mark, { itemLink = "|cffffffff|Hitem:999::::::::5:|h[Linen]|h|r", itemCount = 1 }), false, "an item nobody needs gets none")
	Eq(registered.onUpdate(mark, { itemCount = 1 }), false, "an empty slot gets none")
	QL.DB().bagMarks = false
	Eq(registered.onUpdate(mark, { itemLink = "|cffffffff|Hitem:501::::::::5:|h[Bob's Rib]|h|r", itemCount = 1 }), false, "the bag marks setting turns it off")
	QL.DB().bagMarks = nil
	Baganator = nil
end

-- selling: the buyback list gains an entry
local sold = {}
GetNumBuybackItems = function() return #sold end
GetBuybackItemLink = function(i) return sold[i] end
GetBuybackItemInfo = function(i) return "name", "icon", 0, 1 end
local cards = {}
QL.Toast = function(text, kind, opts) cards[#cards + 1] = { text = text, kind = kind, opts = opts } end
QL.Context = function() return ctx end

Eq(QL.CheckSale(), false, "nothing sold yet")
sold[1] = "|cffffffff|Hitem:501::::::::5:|h[Bob's Rib]|h|r"
Eq(QL.CheckSale(), true, "selling a needed item warns")
Eq(#cards, 1, "one card")
Check(cards[1].text:find("Bob's Rib", 1, true), "the card names the item")
Check(cards[1].text:find("The Gathering", 1, true), "and the quest")
Eq(cards[1].kind, "warn", "a warning card")
Eq(QL.lastSoldWarning.item, 501, "the item is remembered")
Eq(QL.CheckSale(), false, "the same buyback list is not warned twice")

sold[2] = "|cffffffff|Hitem:999::::::::5:|h[Linen]|h|r"
Eq(QL.CheckSale(), false, "selling something nobody needs is quiet")
Eq(#cards, 1, "no new card")

-- off by the setting
QL.DB().itemSaleWarning = false
sold[3] = "|cffffffff|Hitem:501::::::::5:|h[Bob's Rib]|h|r"
Eq(QL.CheckSale(), false, "the setting turns the warning off")
QL.DB().itemSaleWarning = nil

print("items: ok")
