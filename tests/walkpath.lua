-- The bridge to the walking maps (WalkPath.lua) with a fake engine: asking, waiting, the answer, no
-- walk found, another continent, the setting, a missing engine.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq
local clock = 100
GetTime = function() return clock end
local inst = 1
UnitPosition = function() return 10, 20, 0, inst end
UnitFactionGroup = function() return "Horde" end
QL.WorldPoint = function(map, x, y) return map == 9 and 0 or 1, x * 1000, y * 1000 end
local ready = 0
QL.On("WALK_PATH_READY", function() ready = ready + 1 end)
local jobs, cancelled = {}, 0
local engine = {
	Find = function(map, from, to, cb, opts) local j = { cb = cb, map = map, from = from, to = to, opts = opts }; jobs[#jobs + 1] = j; return j end,
	Cancel = function() cancelled = cancelled + 1 end,
	Available = function(m) return m == 1 end,
}
QuestLineage_NavEngine = engine
assert(loadfile("WalkPath.lua"))("QuestLineage", QL)

local spot = { map = 1, x = 0.5, y = 0.4 }
local pts, state = QL.WalkPathFor(spot)
Eq(pts, nil, "asked: nothing yet")
Eq(state, "pending", "waiting for the answer")
Eq(#jobs, 1, "one search")
Eq(jobs[1].map, 1, "on your continent")
Eq(jobs[1].from.x, 10, "from you (north)"); Eq(jobs[1].from.y, 20, "from you (west)")
Eq(jobs[1].to.x, 500, "to the spot (north)"); Eq(jobs[1].to.y, 400, "to the spot (west)")
Eq(jobs[1].opts.profile, "Horde", "your faction's costs")
QL.WalkPathFor(spot)
Eq(#jobs, 1, "asked once while waiting")
jobs[1].cb({ { x = 10, y = 20 }, { x = 200, y = 100 }, { x = 500, y = 400 } }, 12)
Eq(ready, 1, "the answer is announced")
pts, state = QL.WalkPathFor(spot)
Eq(state, "ok", "a walk")
Eq(#pts, 3, "its points")
Eq(pts[2][1], 200, "as world yards")

-- another spot while one is being searched: it waits its turn (the route and the corpse ask side by
-- side; cancelling each other they would never get an answer)
local other = { map = 1, x = 0.7, y = 0.7 }
clock = clock + 3
QL.WalkPathFor(other)
Eq(#jobs, 2, "a new search")
local third = { map = 1, x = 0.1, y = 0.1 }
clock = clock + 3
Eq(select(2, QL.WalkPathFor(third)), "pending", "the third waits")
Eq(#jobs, 2, "no search started for it yet")
Eq(cancelled, 0, "and the running one is not cancelled")
jobs[2].cb({ { x = 1, y = 1 }, { x = 2, y = 2 } }, 1)
Eq(select(2, QL.WalkPathFor(other)), "ok", "the other spot's answer is kept")
Eq(select(2, QL.WalkPathFor(spot)), "ok", "and the first one's too")
QL.WalkPathFor(third)
Eq(#jobs, 3, "now the third is searched")

-- no walk found: said so, asked again only after a while
jobs[3].cb(nil, "unreachable")
local n = #jobs
local _, s2 = QL.WalkPathFor(third)
Eq(s2, "none", "no walk")
Eq(#jobs, n, "not asked again at once")
clock = clock + 16
QL.WalkPathFor(third)
Eq(#jobs, n + 1, "asked again later")
-- a search that hangs is given up for another spot
clock = clock + 13
QL.WalkPathFor({ map = 1, x = 0.3, y = 0.3 })
Eq(cancelled, 1, "a hanging search is dropped")
Eq(#jobs, n + 2, "the new spot is searched")
jobs[#jobs].cb({ { x = 1, y = 1 }, { x = 3, y = 3 } }, 1)

-- another continent: no search
n = #jobs
local _, s3 = QL.WalkPathFor({ map = 9, x = 0.5, y = 0.5 })
Eq(s3, "other", "the spot is on another continent")
Eq(#jobs, n, "no search for it")

-- a continent without a walking map
inst = 0
QL.WorldPoint = function(map, x, y) return 0, x * 1000, y * 1000 end
clock = clock + 20
local _, s4 = QL.WalkPathFor({ map = 5, x = 0.2, y = 0.2 })
Eq(s4, "none", "no walking map here")
inst = 1
QL.WorldPoint = function(map, x, y) return map == 9 and 0 or 1, x * 1000, y * 1000 end

-- you left the path: asked again
clock = clock + 20
Eq(select(2, QL.WalkPathFor(spot)), "ok", "the walk is there")
n = #jobs
clock = clock + 3
QL.WalkPathReask(spot)
Eq(#jobs, n + 1, "left the path: searched again")

-- the setting off
QL.DB().walkPaths = false
Eq(select(2, QL.WalkPathFor(spot)), "off", "the setting turns it off")
QL.DB().walkPaths = nil

-- no engine: QuestLineage_Nav is loaded on demand
QuestLineage_NavEngine = nil
QL.WalkPathReset()
local loaded
C_AddOns = { LoadAddOn = function(name) loaded = name; QuestLineage_NavEngine = engine; return true end }
local _, s5 = QL.WalkPathFor(spot)
Eq(loaded, "QuestLineage_Nav", "the walking-map addon is loaded when first needed")
Eq(s5, "pending", "and asked")
QuestLineage_NavEngine = nil
QL.WalkPathReset()
C_AddOns = { LoadAddOn = function() return false, "MISSING" end }
local _, s6 = QL.WalkPathFor(spot)
Eq(s6, "off", "missing: the line falls back to the roads")
C_AddOns = nil
QL.WalkDebug()

print("walkpath: ok")
