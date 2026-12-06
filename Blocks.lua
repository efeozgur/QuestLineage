-- Falling blocks: a small falling-block game for the flight card (FlightCard.lua draws it and reads the
-- keys). This file is pure logic, no frames: a 10 x 20 well, seven pieces from a shuffled bag, rotation
-- with a small kick off walls, line clears, score, level and speed. The name is generic on purpose.
--
--   local game = QL.Blocks.New(seed)      -- seed: a number (the same seed plays the same game)
--   game:Move(dx)  game:Rotate()  game:SoftDrop()  game:HardDrop()  game:Tick(dt)
--   game.score  game.level  game.lines  game.over  game.version (bumped on every change)
--   game:Board() -> [row][col] = kind | nil      game:Piece() -> { {col,row}, ... }, kind
--   game:Ghost() -> { {col,row}, ... }           game:NextCells() -> { {x,y}, ... } (0..3), kind
local ADDON, QL = ...

local B = {}
QL.Blocks = B

B.COLS, B.ROWS = 10, 20
B.KINDS = { "I", "O", "T", "S", "Z", "J", "L" }

-- each piece's cells in its own box (x right, y down) and the box's side
local SHAPES = {
	I = { n = 4, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } },
	O = { n = 2, { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
	T = { n = 3, { 1, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
	S = { n = 3, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 } },
	Z = { n = 3, { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 } },
	J = { n = 3, { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
	L = { n = 3, { 2, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
}

-- the cells of a piece turned `rot` quarter turns clockwise, in its box
local function cellsOf(kind, rot)
	local s = SHAPES[kind]
	local n = s.n
	local out = {}
	for i, c in ipairs(s) do
		local x, y = c[1], c[2]
		for _ = 1, rot % 4 do x, y = n - 1 - y, x end
		out[i] = { x, y }
	end
	return out
end
B.CellsOf = cellsOf

local LINE_POINTS = { 100, 300, 500, 800 }
local KICKS = { 0, -1, 1, -2, 2 }

-- a small deterministic random generator (same seed, same game; no dependency on math.random's state)
local function newRng(seed)
	local state = (tonumber(seed) or 1) % 2147483647
	if state <= 0 then state = state + 2147483646 end
	return function(n)
		state = (state * 48271) % 2147483647
		return (state % n) + 1
	end
end

local Game = {}
Game.__index = Game

function B.New(seed)
	local g = setmetatable({}, Game)
	g.rng = newRng(seed or (os and os.time and os.time()) or 1)
	g:Reset()
	return g
end

function Game:Reset()
	self.grid = {}
	for r = 1, B.ROWS do self.grid[r] = {} end
	self.score, self.lines, self.level = 0, 0, 1
	self.over = false
	self.acc = 0
	self.bag = {}
	self.version = (self.version or 0) + 1
	self.nextKind = self:Draw()
	self:Spawn()
end

-- the next kind from the bag (all seven once per round)
function Game:Draw()
	if #self.bag == 0 then
		local bag = {}
		for i, k in ipairs(B.KINDS) do bag[i] = k end
		for i = #bag, 2, -1 do
			local j = self.rng(i)
			bag[i], bag[j] = bag[j], bag[i]
		end
		self.bag = bag
	end
	return table.remove(self.bag)
end

function Game:Fits(kind, rot, x, y)
	for _, c in ipairs(cellsOf(kind, rot)) do
		local col, row = x + c[1], y + c[2]
		if col < 0 or col >= B.COLS or row >= B.ROWS then return false end
		if row >= 0 and self.grid[row + 1][col + 1] then return false end
	end
	return true
end

function Game:Spawn()
	local kind = self.nextKind
	self.nextKind = self:Draw()
	local n = SHAPES[kind].n
	self.cur = { kind = kind, rot = 0, x = math.floor((B.COLS - n) / 2), y = kind == "I" and -1 or 0 }
	if not self:Fits(kind, 0, self.cur.x, self.cur.y) then self.over = true end
	self.version = self.version + 1
end

function Game:Move(dx)
	if self.over then return false end
	local c = self.cur
	if self:Fits(c.kind, c.rot, c.x + dx, c.y) then
		c.x = c.x + dx
		self.version = self.version + 1
		return true
	end
	return false
end

function Game:Rotate()
	if self.over then return false end
	local c = self.cur
	local rot = (c.rot + 1) % 4
	for _, k in ipairs(KICKS) do
		if self:Fits(c.kind, rot, c.x + k, c.y) then
			c.rot, c.x = rot, c.x + k
			self.version = self.version + 1
			return true
		end
	end
	return false
end

-- fix the piece in the well, clear full rows, bring the next piece
function Game:Lock()
	local c = self.cur
	local aboveTop = false
	for _, cell in ipairs(cellsOf(c.kind, c.rot)) do
		local col, row = c.x + cell[1], c.y + cell[2]
		if row >= 0 then self.grid[row + 1][col + 1] = c.kind else aboveTop = true end
	end
	local cleared = 0
	local r = B.ROWS
	while r >= 1 do
		local full = true
		for col = 1, B.COLS do if not self.grid[r][col] then full = false; break end end
		if full then
			table.remove(self.grid, r)
			table.insert(self.grid, 1, {})
			cleared = cleared + 1
		else
			r = r - 1
		end
	end
	if cleared > 0 then
		self.score = self.score + LINE_POINTS[math.min(cleared, #LINE_POINTS)] * self.level
		self.lines = self.lines + cleared
		self.level = 1 + math.floor(self.lines / 10)
	end
	self.cleared = cleared
	self:Spawn()
	-- a piece that locked partly above the well ends the game (its cells have no room to be kept)
	if aboveTop then self.over = true end
end

-- one row down; at the bottom the piece locks. points: the soft drop's point for the row
function Game:Step(points)
	if self.over then return false end
	local c = self.cur
	if self:Fits(c.kind, c.rot, c.x, c.y + 1) then
		c.y = c.y + 1
		self.score = self.score + (points or 0)
		self.version = self.version + 1
		return true
	end
	self:Lock()
	return false
end

function Game:SoftDrop() return self:Step(1) end

function Game:HardDrop()
	if self.over then return 0 end
	local c = self.cur
	local dist = 0
	while self:Fits(c.kind, c.rot, c.x, c.y + 1) do c.y = c.y + 1; dist = dist + 1 end
	self.score = self.score + 2 * dist
	self:Lock()
	return dist
end

-- seconds a piece takes to fall one row: 0.8 at level 1, down to 0.1
function Game:Interval()
	return math.max(0.1, 0.8 - (self.level - 1) * 0.07)
end

function Game:Tick(dt)
	if self.over then return end
	self.acc = self.acc + (tonumber(dt) or 0)
	local interval = self:Interval()
	while self.acc >= interval and not self.over do
		self.acc = self.acc - interval
		self:Step(0)
	end
end

-- Drawing -----------------------------------------------------------------------------------------

function Game:Board() return self.grid end

function Game:Piece()
	local c = self.cur
	local out = {}
	for _, cell in ipairs(cellsOf(c.kind, c.rot)) do out[#out + 1] = { c.x + cell[1], c.y + cell[2] } end
	return out, c.kind
end

-- where the piece would land
function Game:Ghost()
	local c = self.cur
	local y = c.y
	while self:Fits(c.kind, c.rot, c.x, y + 1) do y = y + 1 end
	local out = {}
	for _, cell in ipairs(cellsOf(c.kind, c.rot)) do out[#out + 1] = { c.x + cell[1], y + cell[2] } end
	return out
end

function Game:NextCells()
	return cellsOf(self.nextKind, 0), self.nextKind
end
