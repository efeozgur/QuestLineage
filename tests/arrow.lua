-- What the arrow's card adds to the distance, and the arrow's opacity.
local QL = dofile("tests/stubs.lua")
assert(loadfile("Arrow.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq

-- the walking time ("~1:20"), only with a time to show
QL.TravelSeconds = function(y) return y / 10 end
local ex = QL.ArrowExtras({ secs = 80, row = nil, nextTitle = nil })
Eq(ex.eta, "~1:20", "the walking time")
Eq(QL.ArrowExtras({ secs = 1 }).eta, nil, "under three seconds: no time")
Eq(QL.ArrowExtras({}).eta, nil, "no speed, no time")
-- the objective's counter, only for a count of more than one
Eq(QL.ArrowExtras({ row = { have = 3, need = 10 } }).counter, "3/10", "the counter")
Eq(QL.ArrowExtras({ row = { have = 0, need = 5 } }).counter, "0/5", "nothing done yet")
Eq(QL.ArrowExtras({ row = { have = 0, need = 1 } }).counter, nil, "a single objective has no counter")
Eq(QL.ArrowExtras({ row = { text = "x" } }).counter, nil, "no numbers, no counter")
-- the route's next stop, unless switched off
Eq(QL.ArrowExtras({ nextTitle = "Bravo" }).nextText, "Then: Bravo", "the next stop")
Eq(QL.ArrowExtras({ nextTitle = "Bravo", showNext = false }).nextText, nil, "switched off")
Eq(QL.ArrowExtras({ nextTitle = "" }).nextText, nil, "no title, no line")

-- the opacity: full, then the settings
local db = QL.DB()
db.arrowCombatAlpha, db.arrowMountAlpha, db.arrowFadeArrived = 100, 100, true
Eq(QL.ArrowOpacity(), 1, "full opacity by default")
db.arrowCombatAlpha = 40
_G.UnitAffectingCombat = function() return true end
Eq(QL.ArrowOpacity(), 0.4, "combat opacity")
_G.UnitAffectingCombat = function() return false end
db.arrowMountAlpha = 60
_G.IsMounted = function() return true end
Eq(QL.ArrowOpacity(), 0.6, "mount opacity")
_G.IsMounted = function() return false end
Eq(QL.ArrowOpacity(), 1, "back to full")
print("arrow: ok")
