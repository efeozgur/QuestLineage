-- The settings window's flow layout: a text that needs more room than planned pushes what lies below.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq
assert(loadfile("Theme.lua"))("QuestLineage", QL)
assert(loadfile("Options.lua"))("QuestLineage", QL)

local F = QL.FlowLayout
Check(type(F) == "function", "QL.FlowLayout")

-- a switch at -10, its note at -34 (room 28 to the next row at -62), the next switch, its note
local entries = {
	{ y = -10 },                 -- 1 switch
	{ y = -34, h = 20 },         -- 2 note: fits (room 28)
	{ y = -62 },                 -- 3 next switch
	{ y = -86, h = 13 },         -- 4 its note (last: nothing below)
}
local ys, extra = F(entries, function(e) return e.h end)
Eq(ys[3], -62, "a note that fits pushes nothing")
Eq(extra, 0, "no extra height")

-- the note needs 52 (four lines): the next row moves down by 24, its note too
entries[2].h = 52
ys, extra = F(entries, function(e) return e.h end)
Eq(ys[2], -34, "the note stays where it was")
Eq(ys[3], -62 - 24, "the next switch is pushed below it")
Eq(ys[4], -86 - 24, "and everything after it")
Eq(extra, 24, "the page grows by as much")

-- parts on the same row move together; the tallest text of a row decides
entries = {
	{ y = -10, h = 40 },         -- a text beside a button on one row (room 30)
	{ y = -10 },
	{ y = -40 },                 -- a card's bottom edge
	{ y = -48 },                 -- the next card's top
}
ys, extra = F(entries, function(e) return e.h end)
Eq(ys[2], -10, "the button beside it stays on the row")
Eq(ys[3], -50, "the card's edge moves down too")
Eq(ys[4], -58, "and the next card")
Eq(extra, 10, "by the overflow")

-- the order given does not matter (sorted by planned y, ties kept in order)
ys = F({ { y = -50 }, { y = -10, h = 60 }, { y = -30 } }, function(e) return e.h end)
Eq(ys[3], -70, "the row under the tall text moves by 40 (room 20, needs 60)")
Eq(ys[1], -90, "the one under that too")

print("options: ok")
