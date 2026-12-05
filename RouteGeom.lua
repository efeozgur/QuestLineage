-- Route line geometry (pure: no frames, no client calls; tests/routegeom.lua).
-- QuestLineage's own code. The behaviour follows what the route lines of a guide addon do (one leg to the
-- next point, the walked part dropped, clipped to the minimap's face with a gap round the player's arrow,
-- patterns that run on across bends); no code of any other addon is used.
--
--   G.Project(wx, wy, px, py, radius, cosF, sinF) -> x, y   a world point (UnitPosition's frame: x north,
--        y west, yards) on a minimap centred on (px, py): -1..1 across its face, x right, y up, turned
--        by the facing (cos, sin of it; 1, 0 when the minimap does not turn)
--   G.ClipCircle(ax, ay, bx, by, r) -> t0, t1 | nil         the part of a segment inside a circle (0..1)
--   G.ClipSquare(ax, ay, bx, by, r) -> t0, t1 | nil         inside the square |x|, |y| <= r
--   G.Outside(ax, ay, bx, by, r) -> pieces                  a segment with the disc of radius r round
--        (0, 0) taken out: 0, 1 or 2 pieces { x1, y1, x2, y2 }
--   G.Live(pts, wx, wy, from, reach) -> index, x, y | nil   the nearest point on a path to (wx, wy),
--        searched from `from` on (progress never runs back), within `reach`; index = the first point
--        still ahead
--   G.Merge(pts, least) -> pts                              points nearer than `least` to the last one
--        kept are passed over (the first and the last always stay; a change of `guess` is kept)
--   G.STYLES, G.MARKS                                       the styles in their menu order; the mark
--        picture (Media/<name>) each mark style draws
--   G.Pieces(pts, style, scale, phase, s0, opts) -> pieces  a polyline in the style's look (opts.spacing,
--        opts.outline: a dark edge under it; an edge piece has outline = true and color), the
--        pattern carried across bends (s0: how far along the whole line this piece of it starts, so a
--        line cut in two keeps one pattern); a segment whose end point has guess = true is an estimate:
--        dashed and faint in every style. Pieces: { kind = "line", x1, y1, x2, y2, thick, alpha, glow } |
--        { kind = "dot", x, y, size, alpha } | { kind = "arrow", x, y, size, angle, alpha } |
--        { kind = "mark", tex, x, y, size, angle, alpha } (a picture: sparkle, footprint, chevron, diamond;
--        angle = SetRotation of the upward picture). Coordinates with y up.
--   G.Length(pts), G.At(pts, s) -> x, y, i                  length; the point `s` along a polyline

local _, QL = ...
QL = QL or {}

local G = {}
QL.RouteGeom = G

local sqrt, max, min, abs, floor = math.sqrt, math.max, math.min, math.abs, math.floor
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

G.GUESS_ALPHA = 0.55 -- an estimated stretch (no known path) is this strong
G.JOINT_COS = 0.97   -- a bend sharper than this (cosine, about 14 degrees) gets a round joint
G.PLAYER_GAP = 9     -- minimap pixels kept clear round the player's arrow
G.LINE_MIN = 8       -- screen pixels: shorter pieces are merged

function G.Project(wx, wy, px, py, radius, cosF, sinF)
	-- wx runs north, wy west; the minimap's x runs east, y north
	local east, north = py - wy, wx - px
	cosF, sinF = cosF or 1, sinF or 0
	return (east * cosF + north * sinF) / radius, (north * cosF - east * sinF) / radius
end

function G.ClipCircle(ax, ay, bx, by, r)
	local dx, dy = bx - ax, by - ay
	local a = dx * dx + dy * dy
	local c = ax * ax + ay * ay - r * r
	if a == 0 then
		if c <= 0 then return 0, 1 end
		return nil
	end
	local b = ax * dx + ay * dy
	local disc = b * b - a * c
	if disc <= 0 then return nil end
	local root = sqrt(disc)
	local t0, t1 = max(0, (-b - root) / a), min(1, (-b + root) / a)
	if t0 < t1 then return t0, t1 end
	return nil
end

-- Liang-Barsky on one axis
local function axis(start, delta, t0, t1, low, high)
	if delta == 0 then
		if start < low or start > high then return nil end
		return t0, t1
	end
	local a, b = (low - start) / delta, (high - start) / delta
	if a > b then a, b = b, a end
	t0, t1 = max(t0, a), min(t1, b)
	if t0 >= t1 then return nil end
	return t0, t1
end

function G.ClipSquare(ax, ay, bx, by, r)
	local t0, t1 = axis(ax, bx - ax, 0, 1, -r, r)
	if not t0 then return nil end
	return axis(ay, by - ay, t0, t1, -r, r)
end

function G.Outside(ax, ay, bx, by, r)
	local out = {}
	local t0, t1 = G.ClipCircle(ax, ay, bx, by, r)
	local dx, dy = bx - ax, by - ay
	local function at(t) return ax + dx * t, ay + dy * t end
	if not t0 then
		out[1] = { ax, ay, bx, by }
		return out
	end
	if t0 > 0 then
		local x, y = at(t0)
		out[#out + 1] = { ax, ay, x, y }
	end
	if t1 < 1 then
		local x, y = at(t1)
		out[#out + 1] = { x, y, bx, by }
	end
	return out
end

-- pts: { {x, y}, ... } (world yards)
function G.Live(pts, wx, wy, from, reach)
	if not (pts and #pts >= 2) then return nil end
	local best, bi, bx, by = (reach or math.huge) ^ 2, nil, nil, nil
	for i = max(2, from or 2), #pts do
		local a, b = pts[i - 1], pts[i]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		local l2 = dx * dx + dy * dy
		local t = l2 > 0 and max(0, min(1, ((wx - a[1]) * dx + (wy - a[2]) * dy) / l2)) or 0
		local nx, ny = a[1] + t * dx, a[2] + t * dy
		local d2 = (wx - nx) ^ 2 + (wy - ny) ^ 2
		if d2 < best then best, bi, bx, by = d2, i, nx, ny end
	end
	return bi, bx, by
end

-- pts: { {x, y, guess = bool}, ... } in screen pixels
function G.Merge(pts, least)
	local n = #pts
	if n <= 2 then return pts end
	local out = { pts[1] }
	local l2 = (least or G.LINE_MIN) ^ 2
	for i = 2, n do
		local p, last = pts[i], out[#out]
		local keep = i == n or (p.guess or false) ~= (pts[i + 1] and pts[i + 1].guess or false)
			or (p[1] - last[1]) ^ 2 + (p[2] - last[2]) ^ 2 >= l2
		if keep then out[#out + 1] = p end
	end
	return out
end

-- The styles, in the order the settings show them (new ones go at the end)
G.STYLES = { "glow", "thin", "dashed", "dotted", "arrows", "solid", "sparkles", "footsteps", "chevrons", "rails", "beads" }
-- the picture a mark style puts along the line (footsteps: a left and a right one by turns)
G.MARKS = { sparkles = "route_sparkle", footsteps = "route_foot_l", chevrons = "route_chev", beads = "route_diamond" }

-- The look of each style (sizes before `scale`)
local LOOK = {
	glow = { glow = 12, core = 3 },
	thin = { core = 2 },
	solid = { core = 4.5 },
	dashed = { dash = 14, gap = 9, core = 3 },
	dotted = { step = 13, dot = 6 },
	arrows = { core = 1.5, coreAlpha = 0.5, step = 34, arrow = 11 },
	sparkles = { step = 16, mark = 10, side = 5 },
	footsteps = { step = 14, mark = 9, side = 3.5 },
	chevrons = { core = 1.2, coreAlpha = 0.35, step = 18, mark = 10 },
	rails = { core = 1.5, sep = 3 },
	beads = { core = 1.5, coreAlpha = 0.5, step = 20, mark = 9 },
}
G.LOOK = LOOK
local GUESS = { dash = 8, gap = 7 }

-- One straight segment of the polyline, `s0` = the path length before it (pattern positions are
-- measured along the whole path, so a bend never restarts them).
local function segmentPieces(out, x1, y1, x2, y2, s0, style, scale, phase, guess, spacing)
	local dx, dy = x2 - x1, y2 - y1
	local len = sqrt(dx * dx + dy * dy)
	if len < 0.01 then return len end
	local ux, uy = dx / len, dy / len
	local function at(t) return x1 + ux * t, y1 + uy * t end
	local look = LOOK[style] or LOOK.glow
	local alpha = guess and G.GUESS_ALPHA or 1
	-- an estimate: dashes as thick as the style's line, faint
	if guess or style == "dashed" then
		local d = guess and GUESS or look
		local dash, gap = d.dash * scale * spacing, d.gap * scale * spacing
		local period = dash + gap
		local thick = max(1.5, (guess and (look.core or 3) or look.core) * scale)
		local t = ((phase - s0) % period) - period
		while t < len do
			local a, b = max(0, t), min(len, t + dash)
			if b - a > 0.3 then
				local ax, ay = at(a)
				local bx, by = at(b)
				out[#out + 1] = { kind = "line", x1 = ax, y1 = ay, x2 = bx, y2 = by, thick = thick, alpha = 0.95 * alpha }
			end
			t = t + period
		end
		return len
	end
	if style == "dotted" then
		local step = look.step * scale * spacing
		local t = (phase - s0) % step
		while t <= len do
			local x, y = at(t)
			out[#out + 1] = { kind = "dot", x = x, y = y, size = look.dot * scale, alpha = 0.95 }
			t = t + step
		end
		return len
	end
	-- rails: two thin lines either side of the way
	if look.sep then
		local o = look.sep * scale
		local nx, ny = -uy * o, ux * o
		for _, k in ipairs({ -1, 1 }) do
			out[#out + 1] = { kind = "line", x1 = x1 + nx * k, y1 = y1 + ny * k, x2 = x2 + nx * k, y2 = y2 + ny * k,
				thick = max(1, look.core * scale), alpha = 0.95 }
		end
		return len
	end
	if look.glow then
		out[#out + 1] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = look.glow * scale, alpha = 0.16, glow = true }
	end
	if look.core then
		out[#out + 1] = { kind = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, thick = max(1, look.core * scale), alpha = look.coreAlpha or 0.95 }
	end
	local tex = G.MARKS[style]
	if tex then
		-- pictures along the way; k = which mark this is along the whole line (it moves with the pattern),
		-- so a mark keeps its side, size and twinkle as it travels
		local step = look.step * scale * spacing
		local angle = atan2(dy, dx) - math.pi / 2
		local t = (phase - s0) % step
		while t <= len do
			local x, y = at(t)
			local k = floor((s0 + t - phase) / step + 0.5)
			local pc = { kind = "mark", tex = tex, x = x, y = y, size = look.mark * scale, angle = angle, alpha = 1 }
			if style == "sparkles" then
				-- scattered either side, in different sizes, twinkling as the pattern moves
				local side = ((k * 7) % 3 ~= 0 and 1 or -1) * look.side * scale * (0.4 + 0.6 * abs(math.sin(k * 1.3)))
				pc.x, pc.y = x - uy * side, y + ux * side
				pc.size = look.mark * scale * (0.55 + 0.45 * abs(math.sin(k * 2.3)))
				pc.alpha = 0.45 + 0.55 * abs(math.sin(k * 1.7 + phase * 0.08))
				pc.angle = 0
			elseif style == "footsteps" then
				-- left, right, left: a left foot left of the way
				local left = k % 2 == 0
				local side = (left and 1 or -1) * look.side * scale
				pc.x, pc.y = x - uy * side, y + ux * side
				pc.tex = left and "route_foot_l" or "route_foot_r"
				pc.alpha = 0.95
			end
			out[#out + 1] = pc
			t = t + step
		end
	end
	if style == "arrows" then
		local step = look.step * scale * spacing
		local angle = atan2(dy, dx) - math.pi / 2
		local t = (phase - s0 + step / 2) % step
		while t <= len do
			local x, y = at(t)
			out[#out + 1] = { kind = "arrow", x = x, y = y, size = look.arrow * scale, angle = angle, alpha = 1 }
			t = t + step
		end
	end
	return len
end

-- opts (all optional): spacing = how far apart dashes, dots and arrows are (1 = the style's own),
-- outline = how strong a dark edge under every line and dot is (0 or nil: none)
local OUTLINE = { 0, 0, 0 }
function G.Pieces(pts, style, scale, phase, s0, opts)
	local out = {}
	scale, phase = scale or 1, phase or 0
	local spacing = opts and tonumber(opts.spacing) or 1
	if spacing <= 0 then spacing = 1 end
	local look = LOOK[style] or LOOK.glow
	local s = s0 or 0
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		local guess = b.guess == true
		-- a round joint where a solid line bends sharply (the two pieces' ends meet in it)
		if i > 2 and not guess and not (pts[i - 1].guess) and look.core and not look.sep and style ~= "dashed" then
			local p = pts[i - 2]
			local ax, ay, bx, by = a[1] - p[1], a[2] - p[2], b[1] - a[1], b[2] - a[2]
			local la, lb = sqrt(ax * ax + ay * ay), sqrt(bx * bx + by * by)
			if la > 0 and lb > 0 and (ax * bx + ay * by) / (la * lb) < G.JOINT_COS then
				out[#out + 1] = { kind = "dot", x = a[1], y = a[2], size = max(1, look.core * scale), alpha = look.coreAlpha or 0.95, joint = true }
			end
		end
		s = s + segmentPieces(out, a[1], a[2], b[1], b[2], s, style, scale, phase, guess, spacing)
	end
	-- the dark edge: a slightly wider dark copy under each line and dot (not under a glow or an arrow)
	local edge = opts and tonumber(opts.outline) or 0
	if edge > 0 then
		local with = {}
		for _, pc in ipairs(out) do
			if pc.kind == "line" and not pc.glow then
				with[#with + 1] = { kind = "line", x1 = pc.x1, y1 = pc.y1, x2 = pc.x2, y2 = pc.y2, thick = pc.thick + 2 * scale,
					alpha = math.min(1, 0.6 * edge * pc.alpha), color = OUTLINE, outline = true }
			elseif pc.kind == "dot" then
				with[#with + 1] = { kind = "dot", x = pc.x, y = pc.y, size = pc.size + 2 * scale, alpha = math.min(1, 0.6 * edge * pc.alpha),
					color = OUTLINE, outline = true, joint = pc.joint }
			end
			with[#with + 1] = pc
		end
		out = with
	end
	return out
end

-- The length of a polyline
function G.Length(pts)
	local s = 0
	for i = 2, #pts do s = s + sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2) end
	return s
end

function G.At(pts, s)
	if #pts == 0 then return nil end
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		local len = sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		if s <= len then
			local f = len > 0 and s / len or 0
			return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, i
		end
		s = s - len
	end
	local last = pts[#pts]
	return last[1], last[2], #pts
end

return G
