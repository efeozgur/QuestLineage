-- Route line geometry (RouteGeom.lua): the minimap projection, clipping to the rim and round the
-- player's arrow, the live start that never runs back, merging, and patterns carried across bends.
local QL = dofile("tests/stubs.lua")
assert(loadfile("RouteGeom.lua"))("QuestLineage", QL)
local Check, Eq = QL.Check, QL.Eq
local G = QL.RouteGeom
local function near(a, b, msg) Check(math.abs(a - b) < 1e-6, msg .. ": " .. tostring(a) .. " vs " .. tostring(b)) end

-- projection: world x runs north, y west; the minimap's x east, y up (north-up when it does not turn)
local x, y = G.Project(50, 0, 0, 0, 100)
near(x, 0, "north: centre line"); near(y, 0.5, "north: half way up")
x, y = G.Project(0, -50, 0, 0, 100)
near(x, 0.5, "east: half way right"); near(y, 0, "east: on the middle line")
-- facing west (a quarter turn to the left): what lies west is up
x, y = G.Project(0, 50, 0, 0, 100, math.cos(math.pi / 2), math.sin(math.pi / 2))
near(x, 0, "turned: west is straight ahead"); near(y, 0.5, "turned: up")
-- facing east: what lies north is to the left
x, y = G.Project(50, 0, 0, 0, 100, math.cos(-math.pi / 2), math.sin(-math.pi / 2))
near(x, -0.5, "facing east: north on the left"); near(y, 0, "facing east: level")

-- clipping
local t0, t1 = G.ClipCircle(0, 0, 2, 0, 1)
near(t0, 0, "circle: from the middle"); near(t1, 0.5, "circle: to the rim")
Eq(G.ClipCircle(2, 2, 3, 3, 1), nil, "circle: outside entirely")
t0, t1 = G.ClipSquare(0, 0, 2, 2, 1)
near(t1, 0.5, "square: the corner reaches further than a circle would")
t0, t1 = G.ClipCircle(0, 0, 2, 2, 1)
Check(t1 < 0.5, "a circle cuts the diagonal earlier")
Eq(G.ClipSquare(2, 0, 3, 0, 1), nil, "square: outside entirely")
local pieces = G.Outside(-2, 0, 2, 0, 0.5)
Eq(#pieces, 2, "a line through the player's arrow is cut in two")
near(pieces[1][3], -0.5, "the first piece stops at the gap"); near(pieces[2][1], 0.5, "the second starts after it")
pieces = G.Outside(0, 0, 2, 0, 0.5)
Eq(#pieces, 1, "a line from the player starts at the gap's edge")
near(pieces[1][1], 0.5, "at the edge")
Eq(#G.Outside(0, 2, 2, 2, 0.5), 1, "a line clear of the gap stays whole")

-- the live start: the nearest point on the path, never running back
local path = { { 0, 0 }, { 100, 0 }, { 100, 100 } }
local i, nx, ny = G.Live(path, 50, 5, nil, 60)
Eq(i, 2, "on the first stretch"); near(nx, 50, "the nearest point"); near(ny, 0, "on the path")
i = G.Live(path, 95, 50, 3, 60)
Eq(i, 3, "on the second stretch")
Eq(G.Live(path, 50, 5, 3, 30), nil, "searching from the second stretch on: it does not run back")
Eq(G.Live(path, 50, 200, nil, 60), nil, "too far off the path: nil (found again)")

-- merging close points (the first, the last and a change to an estimate stay)
local m = G.Merge({ { 0, 0 }, { 3, 0 }, { 6, 0 }, { 20, 0 }, { 22, 0, guess = true }, { 40, 0, guess = true } }, 8)
Eq(m[1][1], 0, "the first stays")
Eq(m[#m][1], 40, "the last stays")
local xs = {}
for _, p in ipairs(m) do xs[#xs + 1] = p[1] end
Eq(table.concat(xs, ","), "0,20,40", "close points passed over; the last solid point before the estimate kept")
Eq(m[3].guess, true, "the stretch after it stays an estimate")

-- patterns run on across a bend: dots 13 px apart on an L of 10 + 10 px
local dots = {}
for _, pc in ipairs(G.Pieces({ { 0, 0 }, { 10, 0 }, { 10, 10 } }, "dotted", 1, 0)) do if pc.kind == "dot" then dots[#dots + 1] = pc end end
Eq(#dots, 2, "two dots on 20 px")
near(dots[2].x, 10, "the second dot after the bend"); near(dots[2].y, 3, "13 px along the whole line, not restarted")
-- a later piece of the same line keeps the pattern (s0)
local cut = G.Pieces({ { 10, 0 }, { 30, 0 } }, "dotted", 1, 0, 10)
near(cut[1].x, 13, "a line cut in two keeps one pattern")
-- a sharp bend of a solid line gets a round joint
local joints = 0
for _, pc in ipairs(G.Pieces({ { 0, 0 }, { 10, 0 }, { 10, 10 } }, "thin", 1, 0)) do if pc.joint then joints = joints + 1 end end
Eq(joints, 1, "one joint at the bend")
joints = 0
for _, pc in ipairs(G.Pieces({ { 0, 0 }, { 10, 0 }, { 20, 0.01 } }, "thin", 1, 0)) do if pc.joint then joints = joints + 1 end end
Eq(joints, 0, "no joint on a straight line")
-- an estimate is dashed and faint in every style
for _, style in ipairs(G.STYLES) do
	local list = G.Pieces({ { 0, 0 }, { 100, 0, guess = true } }, style, 1, 0)
	local faint, solid = 0, 0
	for _, pc in ipairs(list) do
		if pc.kind == "line" and pc.alpha < 0.6 then faint = faint + 1 elseif pc.kind ~= "line" or pc.alpha >= 0.6 then solid = solid + 1 end
	end
	Check(faint >= 4 and solid == 0, style .. ": an estimate is only faint dashes (" .. faint .. " faint, " .. solid .. " other)")
end
-- the phase moves the pattern along
local a = G.Pieces({ { 0, 0 }, { 100, 0 } }, "dashed", 1, 0)
local b = G.Pieces({ { 0, 0 }, { 100, 0 } }, "dashed", 1, 5)
near(b[2].x1 - a[2].x1, 5, "the dashes move with the phase")

-- length and a point along the line
near(G.Length({ { 0, 0 }, { 10, 0 }, { 10, 10 } }), 20, "length")
local px, py = G.At({ { 0, 0 }, { 10, 0 }, { 10, 10 } }, 15)
near(px, 10, "15 along: after the bend"); near(py, 5, "half way up")

-- the look's options: spacing, the dark edge, the thick solid style
local function count(list, kind) local n = 0; for _, pc in ipairs(list) do if pc.kind == kind then n = n + 1 end end; return n end
local sparse = G.Pieces({ { 0, 0 }, { 200, 0 } }, "dotted", 1, 0, 0, { spacing = 2 })
local dense = G.Pieces({ { 0, 0 }, { 200, 0 } }, "dotted", 1, 0, 0, { spacing = 0.5 })
Check(count(dense, "dot") > 2 * count(sparse, "dot"), "spacing: denser and sparser dots (" .. count(dense, "dot") .. " / " .. count(sparse, "dot") .. ")")
local edged = G.Pieces({ { 0, 0 }, { 100, 0 } }, "thin", 1, 0, 0, { outline = 1 })
Eq(#edged, 2, "the edge adds a dark line")
Check(edged[1].outline and edged[1].color[1] == 0 and edged[1].thick > edged[2].thick, "the edge is dark, wider and under the line")
Eq(#G.Pieces({ { 0, 0 }, { 100, 0 } }, "thin", 1, 0, 0, { outline = 0 }), 1, "no edge when off")
local solid = G.Pieces({ { 0, 0 }, { 100, 0 } }, "solid", 1, 0)
local thin = G.Pieces({ { 0, 0 }, { 100, 0 } }, "thin", 1, 0)
Check(solid[1].thick > 2 * thin[1].thick, "the thick solid line is more than twice the thin one")

-- the picture styles: marks along the way, about one per step
local function marks(list, tex)
	local out = {}
	for _, pc in ipairs(list) do if pc.kind == "mark" and (not tex or pc.tex:find(tex, 1, true)) then out[#out + 1] = pc end end
	return out
end
for style, look in pairs({ sparkles = 16, footsteps = 14, chevrons = 18, beads = 20 }) do
	local list = G.Pieces({ { 0, 0 }, { 100, 0 } }, style, 1, 0)
	local n = #marks(list)
	Check(n >= math.floor(100 / look) and n <= math.ceil(100 / look) + 1, style .. ": a mark every step (" .. n .. ")")
	Check(G.MARKS[style], style .. ": names its picture")
end
Eq(count(G.Pieces({ { 0, 0 }, { 100, 0 } }, "sparkles", 1, 0), "line"), 0, "sparkles: no line under them")
Eq(count(G.Pieces({ { 0, 0 }, { 100, 0 } }, "chevrons", 1, 0), "line"), 1, "chevrons: on a faint line")
-- footsteps: left, right, left, each on its own side of the way, pointing along it
local steps = marks(G.Pieces({ { 0, 0 }, { 100, 0 } }, "footsteps", 1, 0))
for k = 2, #steps do
	Check(steps[k].tex ~= steps[k - 1].tex, "footsteps take turns: " .. k)
	Check((steps[k].y > 0) ~= (steps[k - 1].y > 0), "and change sides: " .. k)
end
for _, s in ipairs(steps) do
	Check((s.tex == "route_foot_l") == (s.y > 0), "a left foot left of the way (east-going: left is up)")
	near(s.angle, -math.pi / 2, "a footprint points along the way")
end
-- a footprint keeps its foot as the pattern moves
local moved = marks(G.Pieces({ { 0, 0 }, { 100, 0 } }, "footsteps", 1, 3))
near(moved[2].x - steps[2].x, 3, "the steps walk on with the phase")
Eq(moved[2].tex, steps[2].tex, "the same foot after moving")
-- sparkles twinkle as the pattern moves, scattered either side
local s0 = marks(G.Pieces({ { 0, 0 }, { 100, 0 } }, "sparkles", 1, 0))
local s1 = marks(G.Pieces({ { 0, 0 }, { 100, 0 } }, "sparkles", 1, 8))
Check(math.abs(s0[2].alpha - s1[2].alpha) > 1e-3, "a sparkle's light changes as it drifts")
local above, below = 0, 0
for _, s in ipairs(s0) do if s.y > 0 then above = above + 1 elseif s.y < 0 then below = below + 1 end end
Check(above > 0 and below > 0, "sparkles on both sides (" .. above .. " / " .. below .. ")")
-- rails: two parallel lines, no joint dot at a bend
local rails = G.Pieces({ { 0, 0 }, { 100, 0 } }, "rails", 1, 0)
Eq(count(rails, "line"), 2, "rails: two lines")
near(rails[1].y1 + rails[2].y1, 0, "either side of the way")
Check(math.abs(rails[1].y1 - rails[2].y1) > 4, "apart")
Eq(count(G.Pieces({ { 0, 0 }, { 10, 0 }, { 10, 10 } }, "rails", 1, 0), "dot"), 0, "rails: no round joint")
-- every style draws something on a plain line
for _, style in ipairs(G.STYLES) do
	Check(#G.Pieces({ { 0, 0 }, { 100, 0 } }, style, 1, 0) > 0, style .. ": draws")
end

print("routegeom: ok")
