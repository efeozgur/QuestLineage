-- Chain complete card, timed quest warnings, sharing a quest with the party.
local QL = dofile('tests/stubs.lua')
assert(loadfile('Route.lua'))('QuestLineage', QL)
assert(loadfile('Nearby.lua'))('QuestLineage', QL)
local onAccept = QL.events.QUEST_ACCEPTED[#QL.events.QUEST_ACCEPTED] -- the timer's handler is the last one Nearby.lua adds

QL.Theme = { Hex = function() return '' end, HUD = { text = {1,1,1}, dim = {1,1,1} } }
QL.QuestTitle = function(id) return 'quest ' .. id end
QL.QuestPicture = function() return nil end
QL.SetArrowTarget = function() end
local toasts = {}
QL.Toast = function(text, kind, opts) toasts[#toasts + 1] = { text = text, kind = kind, head = opts and opts.head } end
QL.Chat = function() end
local ctx = QL.TestContext({ level = 20, log = {} })
QL.Context = function() return ctx end

-- chain complete -----------------------------------------------------------------------------------
QL.ChainSummary = function() return { size = 4, doneCount = 4 } end
assert(QL.OfferChainComplete(10) == true, 'a finished chain of four says so')
assert(QL.lastChainDone == 10 and toasts[#toasts].head == 'CHAIN COMPLETE', 'the card is the chain-complete one')
assert(toasts[#toasts].kind == 'success', 'green card')
local n = #toasts
QL.ChainSummary = function() return { size = 4, doneCount = 3 } end
assert(QL.OfferChainComplete(10) == false and #toasts == n, 'a chain that is not finished stays quiet')
QL.ChainSummary = function() return { size = 2, doneCount = 2 } end
assert(QL.OfferChainComplete(10) == false and #toasts == n, 'two quests are not a chain worth a card')
QL.ChainSummary = function() return nil end
assert(QL.OfferChainComplete(10) == false, 'a quest outside any chain says nothing')

-- timed quests -------------------------------------------------------------------------------------
local clock = { { questID = 7, questTimer = 600 } }
C_QuestLog = { GetQuestTimers = function() return clock end }
local t = QL.TimedQuests()
assert(t and t[7] == 600, 'timers read from the client list')
C_QuestLog = { GetQuestTimers = function() return {} end }
assert(QL.TimedQuests() == nil, 'no timers, nothing')
C_QuestLog = nil
assert(QL.TimedQuests() == nil, 'a client without the call is silent')

QL.ResetQuestTimers()
toasts = {}
C_QuestLog = { GetQuestTimers = function() return clock end }
onAccept('QUEST_ACCEPTED', 3, 7) -- (log index, quest id); no C_Timer in the mock: the check runs by hand
QL.CheckQuestTimers()
assert(#toasts == 1 and toasts[1].head == 'TIMED QUEST' and toasts[1].kind == 'info', 'a new timed quest announces itself once')
QL.CheckQuestTimers()
assert(#toasts == 1, 'and not again on the next poll')
QL.ResetQuestTimers()
toasts = {}
clock[1].questTimer = 100
QL.CheckQuestTimers()
assert(#toasts == 1 and toasts[1].head == 'TIME IS RUNNING OUT' and toasts[1].kind == 'warn', 'two minutes left warns')
QL.CheckQuestTimers()
assert(#toasts == 1, 'the same stage does not repeat')
clock[1].questTimer = 20
QL.CheckQuestTimers()
assert(#toasts == 2 and toasts[2].kind == 'error', 'thirty seconds left is the red one')
clock[1] = nil
clock[1] = { questID = 8, questTimer = 500 }
QL.CheckQuestTimers()
assert(#toasts == 2, 'another quest with plenty of time says nothing')
C_QuestLog = nil

-- sharing -------------------------------------------------------------------------------------------
assert(loadfile('State.lua'))('QuestLineage', QL)
QL.QuestLogIndex = function() return 3 end
local pushed, selected = 0, nil
QuestLogPushQuest = function() pushed = pushed + 1 end
SelectQuestLogEntry = function(i) selected = i end
GetQuestLogSelection = function() return 1 end
C_QuestLog = { IsPushableQuest = function(id) return id ~= 99 end }
local grouped = false
IsInGroup = function() return grouped end
local printed = {}
QL.Print = function(msg, kind) printed[#printed + 1] = { msg, kind } end
assert(QL.CanShareQuest(5) == true and QL.CanShareQuest(99) == false, 'the client decides what can be shared')
assert(QL.ShareQuest(5) == false and pushed == 0 and printed[#printed][2] == 'warn', 'alone: nothing is pushed')
grouped = true
assert(QL.ShareQuest(99) == false and pushed == 0, 'an unshareable quest is not pushed')
assert(QL.ShareQuest(5) == true and pushed == 1 and QL.sharedQuest == 5, 'a shareable quest is pushed to the party')
assert(selected == 1, 'the quest log selection is put back')
QuestLogPushQuest = nil
assert(QL.CanShareQuest(5) == false, 'no push call, no button')
-- the accepted-quest card: in a group it stays open with two buttons, alone it is the plain card -----
QL.Toast = function(text, kind, opts) toasts[#toasts + 1] = { text = text, kind = kind, head = opts and opts.head, opts = opts } end
QL.Context = function() return ctx end
C_QuestLog = { IsPushableQuest = function() return true end }
QuestLogPushQuest = function() pushed = pushed + 1 end
grouped = false
toasts = {}
QL.ShowAcceptedCard(21)
assert(#toasts == 1 and toasts[1].opts.sticky == nil and toasts[1].opts.life and toasts[1].opts.onClick, 'alone: the plain card with its life and click')
assert(toasts[1].text:find('Click: details', 1, true), 'alone: it still says "Click: details"')
grouped = true
toasts = {}
QL.ShowAcceptedCard(21)
local o = toasts[1].opts
assert(o.sticky == true and o.life == nil and o.onClick == nil, 'in a group: kept open, no click on the body')
assert(#o.buttons == 2 and o.buttons[1].primary == true, 'two buttons, the first the main one')
assert(not toasts[1].text:find('Click: details', 1, true), 'in a group the "Click: details" line is gone')
pushed = 0
o.buttons[1].onClick()
assert(pushed == 1 and QL.sharedQuest == 21, 'the first button shares the quest')
local before = #toasts
o.buttons[2].onClick() -- details: opens the preview window when there is one
C_QuestLog = { IsPushableQuest = function() return false end }
toasts = {}
QL.ShowAcceptedCard(21)
assert(toasts[1].opts.sticky == nil, 'a quest the game will not push gets the plain card even in a group')
print('features: ok')
