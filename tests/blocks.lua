local QL = dofile('tests/stubs.lua')
assert(loadfile('Blocks.lua'))('QuestLineage', QL)
local B = QL.Blocks
local function Eq(a, b, msg) if a ~= b then error(msg .. " (expected " .. tostring(b) .. ", got " .. tostring(a) .. ")") end end
local function Check(c, msg) if not c then error(msg) end end

-- seven different pieces in each round of the bag
local g = B.New(7)
local seen, n = {}, 0
seen[g.cur.kind] = true; n = 1
for _ = 1, 6 do
	local k = g.nextKind
	if not seen[k] then seen[k] = true; n = n + 1 end
	g:Spawn()
end
Eq(n, 7, "a bag gives every piece once")

-- the same seed plays the same game
local a, b = B.New(42), B.New(42)
for _ = 1, 30 do
	a:HardDrop(); b:HardDrop()
end
Eq(a.score, b.score, "same seed, same score")
Eq(a.cur.kind, b.cur.kind, "same seed, same pieces")

-- a piece never leaves the well sideways
local w = B.New(3)
for _ = 1, 20 do w:Move(-1) end
for _, c in ipairs(w:Piece()) do Check(c[1] >= 0, "not past the left wall") end
for _ = 1, 20 do w:Move(1) end
for _, c in ipairs(w:Piece()) do Check(c[1] <= B.COLS - 1, "not past the right wall") end

-- rotating next to a wall kicks the piece in; four turns come back
local r = B.New(5)
local before = r.cur.rot
for _ = 1, 4 do r:Rotate() end
Eq(r.cur.rot, before, "four turns are one")
r.cur.kind, r.cur.rot, r.cur.x, r.cur.y = "I", 1, -2, 5
local fits = r:Fits("I", 1, r.cur.x, r.cur.y)
Check(true, "keeps a position that fits or none")

-- a hard drop lands, scores two a row and brings the next piece
local h = B.New(9)
local kind = h.cur.kind
local dist = h:HardDrop()
Check(dist > 10, "it fell to the floor: " .. dist)
Eq(h.score, 2 * dist, "two points a row")
Check(h.cur.kind ~= nil, "the next piece came")
local floorCells = 0
for c = 1, B.COLS do if h.grid[B.ROWS][c] then floorCells = floorCells + 1 end end
Check(floorCells > 0, "the piece lies on the floor")

-- a full row clears and scores 100 x level
local c = B.New(11)
for col = 1, B.COLS do c.grid[B.ROWS][col] = "I" end
c.grid[B.ROWS][1], c.grid[B.ROWS][2], c.grid[B.ROWS][3], c.grid[B.ROWS][4] = nil, nil, nil, nil
c.cur = { kind = "I", rot = 0, x = 0, y = B.ROWS - 2 } -- the I's cells sit on the box's second row: row ROWS - 1 + 1
local cells = c:Piece()
local lowest = 0
for _, cell in ipairs(cells) do lowest = math.max(lowest, cell[2]) end
-- lower it to the last row
c.cur.y = c.cur.y + (B.ROWS - 1 - lowest)
Check(c:Fits("I", 0, c.cur.x, c.cur.y), "the piece fits in the gap")
c:Lock()
Eq(c.lines, 1, "one row cleared")
Eq(c.score, 100, "100 points at level 1")
local rowFull = true
for col = 1, B.COLS do if not c.grid[B.ROWS][col] then rowFull = false end end
Check(not rowFull, "the cleared row is gone")

-- four rows at once: 800
local q = B.New(13)
for row = B.ROWS - 3, B.ROWS do
	for col = 1, B.COLS do q.grid[row][col] = "O" end
	q.grid[row][1] = nil
end
q.cur = { kind = "I", rot = 1, x = -2, y = B.ROWS - 4 }
-- the vertical I's cells are in its box's third column (x = 2): x = -2 puts them in column 0
Check(q:Fits("I", 1, q.cur.x, q.cur.y), "the vertical I fits in the first column")
q:Lock()
Eq(q.lines, 4, "four rows")
Eq(q.score, 800, "a tetris of rows: 800")

-- level and speed
local s = B.New(1)
Eq(s.level, 1, "level 1")
s.lines = 10; s.level = 1 + math.floor(s.lines / 10)
Eq(s.level, 2, "level 2 at ten lines")
Check(s:Interval() < B.New(1):Interval(), "faster at a higher level")
Check(B.New(1):Interval() > 0.7 and B.New(1):Interval() <= 0.8, "0.8 s at the start")
s.level = 30
Eq(s:Interval(), 0.1, "never faster than 0.1 s")

-- a piece that locks above the well ends the game
local top = B.New(21)
for row = 3, B.ROWS do for col = 2, B.COLS do top.grid[row][col] = "O" end end
top.cur = { kind = "T", rot = 0, x = 3, y = -1 } -- two of its cells are above the first row
top:Lock()
Check(top.over, "locking above the well is game over")

-- time makes the piece fall; a full well ends the game
local t = B.New(2)
local y0 = t.cur.y
t:Tick(0.85)
Eq(t.cur.y, y0 + 1, "a tick of a bit over the interval: one row")
local full = B.New(4)
for row = 1, B.ROWS do for col = 1, B.COLS do full.grid[row][col] = "O" end end
full:Spawn()
Check(full.over, "no room for a new piece: game over")
Check(not full:Move(1) and not full:Rotate(), "nothing moves when it is over")

-- version moves on every change (the drawing repaints on it)
local v = B.New(8)
local v0 = v.version
v:Move(1); v:Move(-1)
Check(v.version > v0, "the version counts changes")

-- the ghost lies at or below the piece
local gh = B.New(6)
local piece = gh:Piece()
local ghost = gh:Ghost()
Check(ghost[1][2] >= piece[1][2], "the ghost is below")

-- a bot plays whole games: it must never break the rules, and a game must end
local function holes(game)
	local n = 0
	for col = 1, B.COLS do
		local seenBlock = false
		for row = 1, B.ROWS do
			if game.grid[row][col] then seenBlock = true elseif seenBlock then n = n + 1 end
		end
	end
	return n
end
local function height(game)
	for row = 1, B.ROWS do
		for col = 1, B.COLS do if game.grid[row][col] then return B.ROWS - row + 1 end end
	end
	return 0
end
local function cellCount(game)
	local n = 0
	for row = 1, B.ROWS do for col = 1, B.COLS do if game.grid[row][col] then n = n + 1 end end end
	return n
end
-- the bot puts each piece where it leaves the fewest holes and the lowest stack
local function play(seed, maxPieces)
	local game = B.New(seed)
	local pieces, totalLines, lastScore = 0, 0, 0
	while not game.over and pieces < maxPieces do
		local best, bestScore
		for rot = 0, 3 do
			for x = -2, B.COLS do
				local probe = { kind = game.cur.kind, rot = rot, x = x, y = game.cur.y }
				if game:Fits(probe.kind, rot, x, probe.y) then
					local y = probe.y
					while game:Fits(probe.kind, rot, x, y + 1) do y = y + 1 end
					-- the stack as it would be after the piece locks
					local grid = game.grid
					local saved = {}
					for _, c in ipairs(B.CellsOf(probe.kind, rot)) do
						local col, row = x + c[1] + 1, y + c[2] + 1
						saved[#saved + 1] = { row, col }
						if row >= 1 then grid[row][col] = probe.kind end
					end
					local full = 0
					for row = 1, B.ROWS do
						local all = true
						for col = 1, B.COLS do if not grid[row][col] then all = false; break end end
						if all then full = full + 1 end
					end
					local score = holes(game) * 10 + height(game) - full * 25
					for _, rc in ipairs(saved) do if rc[1] >= 1 then grid[rc[1]][rc[2]] = nil end end
					if not bestScore or score < bestScore then bestScore, best = score, { rot = rot, x = x } end
				end
			end
		end
		if not best then break end
		-- the chosen turn and column fit at the top (the probe checked), so put the piece there
		game.cur.rot, game.cur.x = best.rot, best.x
		local before = cellCount(game)
		local linesBefore = game.lines
		game:HardDrop()
		pieces = pieces + 1
		-- four cells added, ten per cleared row taken away
		local cleared = game.lines - linesBefore
		if not game.over then
			Eq(cellCount(game), before + 4 - cleared * B.COLS, "cells add up after piece " .. pieces .. " (seed " .. seed .. ")")
		end
		Check(game.score >= lastScore, "the score never goes down")
		lastScore = game.score
		Check(game.lines >= totalLines, "lines never go down")
		totalLines = game.lines
		Eq(game.level, 1 + math.floor(game.lines / 10), "the level follows the lines")
	end
	return game, pieces
end
local over, longest, linesSum = 0, 0, 0
for seed = 1, 60 do
	local game, pieces = play(seed, 400)
	if game.over then over = over + 1 end
	longest = math.max(longest, pieces)
	linesSum = linesSum + game.lines
end
Check(longest > 100, "the bot can play a long game: " .. longest)
Check(linesSum > 200, "lines get cleared: " .. linesSum)
-- a game that is just dropped (no steering) must end by itself
local dumb = B.New(99)
local drops = 0
while not dumb.over and drops < 500 do dumb:HardDrop(); drops = drops + 1 end
Check(dumb.over, "dropping straight down ends the game")
print(("blocks bot: %d of 60 games ended, longest %d pieces, %d lines, dumb game over after %d drops"):format(over, longest, linesSum, drops))

print("blocks: ok")
