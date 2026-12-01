-- The flight card's logic: session XP, the arrival page's quests, "point the way on landing".
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq
assert(loadfile("FlightCard.lua"))("QuestLineage", QL)

-- XP between two readings, with a level up
Eq(QL.SessionXPDelta(5, 100, 1000, 5, 250), 150, "same level: the difference")
Eq(QL.SessionXPDelta(5, 900, 1000, 6, 50), 150, "level up: the rest of the old level plus the new")
Eq(QL.SessionXPDelta(5, 100, 1000, 5, 50), 0, "never negative")
Eq(QL.SessionXPDelta(nil, 1, 1, 5, 2), 0, "no reading: nothing")

-- the session: XP per hour and the next level only after 10 minutes
local level, xp, max = 5, 100, 1000
UnitLevel = function() return level end
UnitXP = function() return xp end
UnitXPMax = function() return max end
QL.SessionStart(0)
xp = 400
for _, fn in ipairs(QL.events.PLAYER_XP_UPDATE) do fn("PLAYER_XP_UPDATE") end
for _, fn in ipairs(QL.events.QUEST_TURNED_IN) do fn("QUEST_TURNED_IN", 1) end
local s = QL.SessionSummary(300)
Eq(s.xp, 300, "XP gained counted")
Eq(s.quests, 1, "a hand-in counted")
Eq(s.perHour, nil, "no pace before 10 minutes")
s = QL.SessionSummary(1200)
Eq(s.perHour, 900, "300 XP in 20 minutes = 900 an hour")
Eq(s.toLevel, 2400, "600 XP left at 0.25 XP/s = 40 minutes")
level, xp = 6, 50
for _, fn in ipairs(QL.events.PLAYER_XP_UPDATE) do fn("PLAYER_XP_UPDATE") end
s = QL.SessionSummary(1200)
Eq(s.xp, 950, "a level up adds the rest of the old level")
Eq(s.levels, 1, "one level gained")
Eq(QL.SessionDuration(3900), "1 h 5 min", "hours and minutes")
UnitLevel, UnitXP, UnitXPMax = nil, nil, nil

-- on arrival: the zone's quests, ready and available apart, at most four each
QL.BuildIndexNow()
local ctx = QL.TestContext({ level = 10, done = { [1] = true, [2] = true, [4] = true, [5] = true }, log = { [3] = true }, complete = { [3] = true } })
local a = QL.FlightArrival(14, ctx)
Check(a ~= nil, "arrival worked out")
Eq(a.ready[1], 3, "the quest ready to hand in")
Eq(a.readyCount, 1, "one ready")
Check(a.availableCount >= 1 and #a.available <= 4, "available quests, four at most")
Eq(a.first, 3, "the way points to the hand-in first")
Eq(QL.FlightArrival(nil, ctx), nil, "no zone: no page")

-- "Point the way on landing": the arrow on the quest once down
local pointed
QL.SetArrowTarget = function(id) pointed = id end
QL.TaxiNodeArea = function() return 14 end
QL.Context = function() return ctx end
QL.ShowFlightCard({ destMap = 1, destX = 0.5, destY = 0.5 })   -- no client: nothing drawn, the flight kept
for _, fn in ipairs(QL.handlers.FLIGHT_ENDED or {}) do fn() end
Eq(pointed, nil, "not asked: the arrow is left alone")

print("flightcard: ok")
