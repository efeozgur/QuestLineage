-- QuestLineage: the class trainer after a level up.
-- The client has no list of a class's spells by level, so QuestLineage learns it from the class
-- trainer's own window (TRAINER_SHOW): every skill not learned yet with its level and cost, kept per
-- character in QuestLineageDB.trainerSpells[char]. On PLAYER_LEVEL_UP a card names the skills the new
-- level opens (and how many from earlier are still waiting); a click points the arrow at the nearest
-- class trainer (QL.GoToService). Before the first visit, or past the levels the trainer listed, the
-- card only says that trainers usually have new skills at even levels: an estimate, said so.
-- Settings (Options page "Level up"): trainerAlert (on), trainerGuess (on: the even-level estimate
-- before the trainer is known), trainerNames (5), trainerWaiting (on), trainerCost (on), trainerLife
-- (15 s), trainerArrow (off: point the arrow on its own), trainerArrowRoute (off: also during a route).
--   QL.TrainerAlert(data, prevLevel, newLevel) -> nil | { level, new, waiting, cost, known }   (pure)
--   QL.ReadTrainer() -> the stored data or nil; QL.TrainerLevelUp(level); QL.TrainerDebug()

local ADDON, QL = ...
local L = QL.L

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or ""
	return tostring(name) .. "-" .. tostring(realm)
end

local function classFile()
	if not UnitClass then return nil end
	local ok, _, file = pcall(UnitClass, "player")
	return ok and file or nil
end

local function store()
	local db = QuestLineageDB
	if type(db) ~= "table" then return nil end
	db.trainerSpells = type(db.trainerSpells) == "table" and db.trainerSpells or {}
	return db.trainerSpells
end

-- The stored list for this character (nil when never read or read for another class).
function QL.TrainerData()
	local all = store()
	local data = all and all[charKey()]
	if type(data) ~= "table" or type(data.list) ~= "table" then return nil end
	if data.class and classFile() and data.class ~= classFile() then return nil end
	return data
end

-- Pure: what a level up from prevLevel to newLevel opens at the trainer.
-- data = { list = { {name, rank, level, cost} }, maxLevel }. known = false when the list does not reach
-- newLevel (never read, or the trainer did not list that far): then only the estimate can be said.
function QL.TrainerAlert(data, prevLevel, newLevel)
	newLevel = tonumber(newLevel)
	if not newLevel then return nil end
	prevLevel = tonumber(prevLevel) or (newLevel - 1)
	local out = { level = newLevel, new = {}, waiting = {}, cost = 0, waitingCost = 0 }
	if type(data) ~= "table" or type(data.list) ~= "table" or (tonumber(data.maxLevel) or 0) < newLevel then
		out.known = false
		out.even = newLevel % 2 == 0
		return out
	end
	out.known = true
	for _, s in ipairs(data.list) do
		local lv = tonumber(s.level) or 0
		if lv > prevLevel and lv <= newLevel then
			out.new[#out.new + 1] = s
			out.cost = out.cost + (tonumber(s.cost) or 0)
		elseif lv <= prevLevel then
			out.waiting[#out.waiting + 1] = s
			out.waitingCost = out.waitingCost + (tonumber(s.cost) or 0)
		end
	end
	table.sort(out.new, function(a, b)
		if a.level ~= b.level then return (a.level or 0) < (b.level or 0) end
		return tostring(a.name) < tostring(b.name)
	end)
	return out
end

local function money(v)
	v = math.floor(tonumber(v) or 0)
	if GetCoinTextureString then
		local ok, s = pcall(GetCoinTextureString, v)
		if ok and s then return s end
	end
	return ("%dg %ds %dc"):format(math.floor(v / 10000), math.floor(v / 100) % 100, v % 100)
end
QL.MoneyText = money -- the Home page's trainer tile too

local function spellName(s)
	if s.rank and s.rank ~= "" then return s.name .. " (" .. s.rank .. ")" end
	return s.name
end

-- The card's text (pure apart from the money format and colours).
function QL.TrainerAlertText(a)
	local db = QL.DB()
	local most = math.max(1, math.min(10, math.floor(tonumber(db.trainerNames) or 5)))
	local T = QL.Theme
	local hex = function(c, s) return (T and T.Hex and c) and (T.Hex(c) .. s .. "|r") or s end
	local C = T and T.HUD or {}
	if not a.known then
		return L("Class trainers usually have new skills at every even level. Visit yours once: QuestLineage then names them at each level up.")
			.. "\n" .. hex(C.dim, L("Click: point the arrow at the nearest class trainer"))
	end
	local lines = {}
	if #a.new > 0 then
		local names = {}
		for i, s in ipairs(a.new) do
			if i > most then break end
			names[#names + 1] = hex(C.text, spellName(s))
		end
		local text = L("Now at your class trainer: %s"):format(table.concat(names, ", "))
		if #a.new > most then text = text .. " " .. L("and %d more"):format(#a.new - most) end
		lines[#lines + 1] = text
	end
	if #a.waiting > 0 and db.trainerWaiting ~= false then
		lines[#lines + 1] = hex(C.muted, L("Still waiting from earlier levels: %d"):format(#a.waiting))
	end
	local cost = a.cost + (db.trainerWaiting ~= false and a.waitingCost or 0)
	if cost > 0 and db.trainerCost ~= false then
		local line = L("Cost: %s"):format(money(cost))
		local have
		if GetMoney then
			local ok, v = pcall(GetMoney)
			have = ok and tonumber(v) or nil
		end
		if have and have < cost then line = line .. "  ·  " .. L("you have %s"):format(money(have)) end
		lines[#lines + 1] = hex(C.muted, line)
	end
	lines[#lines + 1] = hex(C.dim, L("Click: point the arrow at the nearest class trainer"))
	return table.concat(lines, "\n")
end

-- Reading the trainer's window ------------------------------------------------------------------------

local reading = false

-- Is the open trainer this character's class trainer? Profession and pet trainers are not.
local function isClassTrainer()
	if IsTradeskillTrainer then
		local ok, yes = pcall(IsTradeskillTrainer)
		if ok and yes then return false end
	end
	local id = QL.NpcIdOf and QL.NpcIdOf("npc")
	local sub = id and QL.N and QL.N(id, "subName")
	if type(sub) == "string" and sub ~= "" and QL.ClassifyNpc then
		local key = QL.ClassTrainerKey and QL.ClassTrainerKey()
		for _, k in ipairs(QL.ClassifyNpc(nil, sub, nil)) do
			if k == key then return true end
		end
		return false
	end
	return true -- not known: the trainer is taken as one (not a profession trainer)
end

function QL.ReadTrainer()
	if reading or not GetNumTrainerServices or not GetTrainerServiceInfo then return nil end
	if not isClassTrainer() then return nil end
	reading = true
	-- show every kind while reading (the window may hide unavailable skills), then put the filters back
	local saved = {}
	if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
		for _, kind in ipairs({ "available", "unavailable", "used" }) do
			local ok, on = pcall(GetTrainerServiceTypeFilter, kind)
			saved[kind] = ok and on or nil
			pcall(SetTrainerServiceTypeFilter, kind, 1)
		end
	end
	local list, maxLevel, seen = {}, 0, 0
	local ok, n = pcall(GetNumTrainerServices)
	for i = 1, (ok and tonumber(n) or 0) do
		local ok2, name, rank, category = pcall(GetTrainerServiceInfo, i)
		if ok2 and type(name) == "string" and category ~= "header" then
			seen = seen + 1
			local lv = 0
			if GetTrainerServiceLevelReq then
				local ok3, v = pcall(GetTrainerServiceLevelReq, i)
				lv = ok3 and tonumber(v) or 0
			end
			if lv > maxLevel then maxLevel = lv end
			if category == "available" or category == "unavailable" then
				local cost = 0
				if GetTrainerServiceCost then
					local ok4, v = pcall(GetTrainerServiceCost, i)
					cost = ok4 and tonumber(v) or 0
				end
				local icon
				if GetTrainerServiceIcon then
					local ok5, v = pcall(GetTrainerServiceIcon, i)
					if ok5 then icon = v end
				end
				list[#list + 1] = { name = name, rank = type(rank) == "string" and rank or nil, level = lv, cost = cost, icon = icon }
			end
		end
	end
	if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
		for kind, on in pairs(saved) do pcall(SetTrainerServiceTypeFilter, kind, (on and on ~= 0) and 1 or 0) end
	end
	reading = false
	if seen == 0 then return nil end
	local level = UnitLevel and tonumber(UnitLevel("player")) or 0
	local data = { class = classFile(), list = list, maxLevel = math.max(maxLevel, level), readAt = level }
	local all = store()
	if all then all[charKey()] = data end
	return data
end

-- The level up ----------------------------------------------------------------------------------------

function QL.TrainerLevelUp(level, prevLevel)
	local db = QL.DB()
	if db.trainerAlert == false then return nil end
	local a = QL.TrainerAlert(QL.TrainerData(), prevLevel, level)
	if not a then return nil end
	if a.known and #a.new == 0 then return nil end -- nothing new at this level
	if not a.known and (not a.even or db.trainerGuess == false) then return nil end
	QL.lastTrainerAlert = a
	local key = QL.ClassTrainerKey and QL.ClassTrainerKey()
	local function go() if key and QL.GoToService then QL.GoToService(key) end end
	local head = L("LEVEL %d · CLASS TRAINER"):format(a.level)
	local text = QL.TrainerAlertText(a)
	if db.toasts ~= false and QL.Toast then
		local ok = pcall(QL.Toast, text, "quest", { head = head, onClick = go, life = math.max(5, math.min(60, tonumber(db.trainerLife) or 15)) })
		if not ok then QL.Chat(head .. ": " .. text) end
	else
		QL.Chat(head .. ": " .. text)
	end
	if db.trainerArrow == true then
		local routing = QL.RouteActive and QL.RouteActive()
		if not routing or db.trainerArrowRoute == true then go() end
	end
	return a
end

local lastLevel
QL.Event("PLAYER_LOGIN", function()
	lastLevel = UnitLevel and tonumber(UnitLevel("player")) or nil
end)

QL.Event("PLAYER_LEVEL_UP", function(_, level)
	level = tonumber(level) or (UnitLevel and tonumber(UnitLevel("player")))
	if not level then return end
	local prev = lastLevel and lastLevel < level and lastLevel or (level - 1)
	lastLevel = level
	local function run() pcall(QL.TrainerLevelUp, level, prev) end
	if C_Timer and C_Timer.After then C_Timer.After(1.5, run) else run() end
end)

local pending = false
local function readSoon()
	if pending or reading then return end
	pending = true
	local function run() pending = false; pcall(QL.ReadTrainer); pcall(QL.RefreshTrainerWindow) end
	if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end
QL.Event("TRAINER_SHOW", readSoon)
QL.Event("TRAINER_UPDATE", readSoon)

-- The window (/ql trainer): what is stored, what is open now, what comes next ----------------------

-- Pure: the window's sections for a level. { open = {...}, next = {...}, openCost, nextCost }
function QL.TrainerSections(data, level)
	local out = { open = {}, later = {}, openCost = 0 }
	if type(data) ~= "table" or type(data.list) ~= "table" then return out end
	for _, s in ipairs(data.list) do
		if (tonumber(s.level) or 0) <= level then
			out.open[#out.open + 1] = s
			out.openCost = out.openCost + (tonumber(s.cost) or 0)
		else
			out.later[#out.later + 1] = s
		end
	end
	local function byLevel(a, b)
		if a.level ~= b.level then return (a.level or 0) < (b.level or 0) end
		return tostring(a.name) < tostring(b.name)
	end
	table.sort(out.open, byLevel)
	table.sort(out.later, byLevel)
	return out
end

local win
local ROW_H, W, H = 34, 440, 560
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function playerMoney()
	if not GetMoney then return nil end
	local ok, v = pcall(GetMoney)
	return ok and tonumber(v) or nil
end

-- A summary tile: a big value over a small caption.
local function tile(parent)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Frame", nil, parent)
	t:SetHeight(48)
	T.Fill(t, C.card)
	T.Border(t, C.lineSoft)
	t.value = T.Text(t, 14, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", 10, -9)
	t.value:SetPoint("RIGHT", -8, 0)
	t.caption = T.Text(t, 10, C.dim)
	t.caption:SetPoint("BOTTOMLEFT", 10, 8)
	t.caption:SetPoint("RIGHT", -8, 0)
	return t
end

-- A skill row: icon, name over rank, a level badge and the cost on the right.
local function newRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, C.row)
	r.iconBg = r:CreateTexture(nil, "ARTWORK")
	r.iconBg:SetTexture(T.WHITE)
	r.iconBg:SetSize(26, 26)
	r.iconBg:SetPoint("LEFT", 6, 0)
	T.Color(r.iconBg, C.line)
	r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
	r.icon:SetSize(24, 24)
	r.icon:SetPoint("CENTER", r.iconBg, "CENTER")
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = T.Text(r, 12, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", r.iconBg, "TOPRIGHT", 10, -1)
	r.name:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.rank = T.Text(r, 10, C.muted)
	r.rank:SetPoint("BOTTOMLEFT", r.iconBg, "BOTTOMRIGHT", 10, 1)
	r.rank:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.badge = CreateFrame("Frame", nil, r)
	r.badge:SetSize(44, 16)
	r.badge:SetPoint("TOPRIGHT", -6, -3)
	r.badge.bg = T.Fill(r.badge, C.track)
	r.badge.text = T.Text(r.badge, 10, C.muted, nil, true)
	r.badge.text:SetPoint("CENTER")
	r.cost = T.Text(r, 10, C.muted)
	r.cost:SetPoint("BOTTOMRIGHT", -8, 3)
	r.cost:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		local s = self.skill
		if not s then return end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(s.name or "?", 1, 1, 1)
		if s.rank and s.rank ~= "" then tip:AddLine(s.rank, 0.6, 0.62, 0.68) end
		tip:AddLine(L("Level %d"):format(s.level or 0), 0.85, 0.87, 0.92)
		if s.cost and s.cost > 0 then tip:AddLine(L("Cost: %s"):format(money(s.cost)), 0.85, 0.87, 0.92) end
		tip:AddLine(self.open and L("Open to learn at your class trainer now.") or L("Not yet: it comes at that level."), 0.24, 0.84, 0.78)
		tip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		T.Color(self.bg, C.row)
		QL.Tip():Hide()
	end)
	return r
end

local function newHeading(parent)
	local T, C = QL.Theme, QL.Theme.C
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(26)
	h.text = T.Text(h, 10, C.accent, nil, true)
	h.text:SetPoint("BOTTOMLEFT", 2, 6)
	h.line = h:CreateTexture(nil, "BORDER")
	h.line:SetTexture(T.WHITE)
	h.line:SetHeight(1)
	h.line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
	h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
	T.Color(h.line, C.lineSoft)
	return h
end

local function buildWindow()
	local T = QL.Theme
	local C = T.C
	local f = CreateFrame("Frame", "QuestLineageTrainer", UIParent)
	f:SetSize(W, H)
	f:SetPoint("CENTER", 0, 40)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	-- header: a wash in the class colour, the teal -> violet stripe on top, the class emblem in a ring
	f.wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.wash:SetTexture(T.WHITE)
	f.wash:SetPoint("TOPLEFT", 1, -1); f.wash:SetPoint("TOPRIGHT", -1, -1)
	f.wash:SetHeight(96)
	f.stripe = f:CreateTexture(nil, "ARTWORK")
	f.stripe:SetTexture(T.WHITE)
	f.stripe:SetPoint("TOPLEFT", 1, -1); f.stripe:SetPoint("TOPRIGHT", -1, -1)
	f.stripe:SetHeight(3)
	T.Gradient(f.stripe, "HORIZONTAL", C.accent, C.accent2)
	f.ring = f:CreateTexture(nil, "ARTWORK")
	f.ring:SetTexture(T.WHITE)
	f.ring:SetSize(50, 50)
	f.ring:SetPoint("TOPLEFT", 16, -18)
	f.emblem = f:CreateTexture(nil, "ARTWORK", nil, 2)
	f.emblem:SetSize(46, 46)
	f.emblem:SetPoint("CENTER", f.ring, "CENTER")
	f.kicker = T.Text(f, 10, C.muted, nil, true)
	f.kicker:SetPoint("TOPLEFT", f.ring, "TOPRIGHT", 14, -3)
	f.title = T.Text(f, 18, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -4)
	f.sub = T.Text(f, 11, C.dim)
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
	f.sub:SetPoint("RIGHT", f, "RIGHT", -40, 0)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	-- summary tiles
	f.tiles = {}
	local tw = math.floor((W - 32 - 16) / 3)
	for i = 1, 3 do
		local t = tile(f)
		t:SetWidth(tw)
		t:SetPoint("TOPLEFT", 16 + (i - 1) * (tw + 8), -86)
		f.tiles[i] = t
	end
	-- the list
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", 16, -146)
	f.scroll:SetPoint("BOTTOMRIGHT", -16, 60)
	f.rows, f.heads = {}, {}
	f.empty = T.Text(f.scroll.child, 12, C.muted)
	f.empty:SetPoint("TOPLEFT", 4, -8)
	f.empty:SetWidth(W - 48)
	f.empty:SetJustifyH("LEFT")
	if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
	-- footer
	local foot = f:CreateTexture(nil, "BORDER")
	foot:SetTexture(T.WHITE)
	foot:SetHeight(1)
	foot:SetPoint("BOTTOMLEFT", 1, 52); foot:SetPoint("BOTTOMRIGHT", -1, 52)
	T.Color(foot, C.lineSoft)
	f.go = T.Button(f, 230, 30)
	f.go:SetPoint("BOTTOMLEFT", 16, 12)
	f.go:SetActive(true)
	f.go:SetScript("OnClick", function()
		local key = QL.ClassTrainerKey and QL.ClassTrainerKey()
		if key and QL.GoToService then QL.GoToService(key) end
	end)
	f.settings = T.Button(f, 120, 30)
	f.settings:SetPoint("BOTTOMRIGHT", -16, 12)
	f.settings:SetScript("OnClick", function()
		f:Hide()
		if QL.OpenOptions then QL.OpenOptions("trainer") end
	end)
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageTrainer") end
	return f
end

function QL.RefreshTrainerWindow()
	if not win or not win:IsShown() then return end
	local T = QL.Theme
	local C = T.C
	local cls = QL.PlayerClass and QL.PlayerClass() or { name = "?", color = { 1, 1, 1 } }
	local cc = cls.color
	local data = QL.TrainerData()
	local level = UnitLevel and tonumber(UnitLevel("player")) or 0
	-- header
	T.Gradient(win.wash, "VERTICAL", { cc[1], cc[2], cc[3], 0 }, { cc[1], cc[2], cc[3], 0.16 })
	T.Color(win.ring, { cc[1], cc[2], cc[3], 0.55 })
	if cls.coords then
		win.emblem:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
		win.emblem:SetTexCoord(unpack(cls.coords))
	else
		win.emblem:SetTexture(QUESTION)
		win.emblem:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	T.Glow(win, { cc[1], cc[2], cc[3] })
	win.kicker:SetText(T.Hex(cc) .. tostring(cls.name or "?"):upper() .. "|r  ·  " .. L("LEVEL %d"):format(level))
	win.title:SetText(L("Class trainer"))
	win.go:SetLabel(L("Point the arrow at the trainer"))
	win.settings:SetLabel(L("Settings"))
	for _, r in ipairs(win.rows) do r:Hide() end
	for _, h in ipairs(win.heads) do h:Hide() end
	local have = playerMoney()
	if not data then
		win.sub:SetText(L("Not read yet for this character."))
		win.tiles[1].value:SetText("—"); win.tiles[1].caption:SetText(L("Open to learn now"))
		win.tiles[2].value:SetText("—"); win.tiles[2].caption:SetText(L("Cost"))
		win.tiles[3].value:SetText(have and money(have) or "—"); win.tiles[3].caption:SetText(L("Your money"))
		win.empty:SetText(T.Hex(C.text) .. L("Talk to your class trainer once.") .. "|r\n\n"
			.. L("The game does not tell an addon which skills a class gets at which level. QuestLineage reads them from your trainer's list when you open it; from then on this window and the level-up card name your skills.")
			.. "\n\n" .. T.Hex(C.dim) .. L("Until then a card at even levels only says that trainers usually have new skills then (an estimate).") .. "|r")
		win.empty:Show()
		win.scroll:SetContentHeight((win.empty:GetStringHeight() or 120) + 16)
		return
	end
	win.empty:Hide()
	local note = L("Read at level %d · listed up to level %d"):format(data.readAt or 0, data.maxLevel or 0)
	if (data.readAt or 0) < level then note = note .. "  ·  " .. L("visit again to update") end
	win.sub:SetText(note)
	local sec = QL.TrainerSections(data, level)
	win.tiles[1].value:SetText(T.Hex(#sec.open > 0 and C.accent or C.text) .. #sec.open .. "|r")
	win.tiles[1].caption:SetText(L("Open to learn now"))
	win.tiles[2].value:SetText(sec.openCost > 0 and money(sec.openCost) or "—")
	win.tiles[2].caption:SetText(L("Cost"))
	local short = have and have < sec.openCost
	win.tiles[3].value:SetText(have and ((short and T.Hex(C.danger) or "") .. money(have) .. (short and "|r" or "")) or "—")
	win.tiles[3].caption:SetText(short and L("Not enough for all") or L("Your money"))
	-- rows
	local y, ri, hi = 0, 0, 0
	local width = W - 32 - 8
	local function heading(text)
		hi = hi + 1
		local h = win.heads[hi]
		if not h then h = newHeading(win.scroll.child); win.heads[hi] = h end
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", 0, -y)
		h:SetWidth(width)
		h.text:SetText(text)
		h:Show()
		y = y + 26
	end
	local function row(s, open)
		ri = ri + 1
		local r = win.rows[ri]
		if not r then r = newRow(win.scroll.child); win.rows[ri] = r end
		r.skill, r.open = s, open
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		r:SetWidth(width)
		r.icon:SetTexture(s.icon or QUESTION)
		if r.icon.SetDesaturated then r.icon:SetDesaturated(not open) end
		r.name:SetText(s.name or "?")
		local nc = open and C.text or C.muted
		r.name:SetTextColor(nc[1], nc[2], nc[3], 1)
		r.rank:SetText(s.rank or "")
		r.badge.text:SetText(L("Lv") .. " " .. (s.level or 0))
		local bc = open and C.accent or ((((s.level or 0) - level) <= 2) and C.accent2 or C.dim)
		T.Color(r.badge.bg, { bc[1], bc[2], bc[3], 0.18 })
		r.badge.text:SetTextColor(bc[1], bc[2], bc[3], 1)
		r.cost:SetText((s.cost and s.cost > 0) and money(s.cost) or "")
		r:SetAlpha(open and 1 or 0.75)
		r:Show()
		y = y + ROW_H + 2
	end
	heading(L("OPEN TO LEARN NOW") .. "  ·  " .. #sec.open)
	if #sec.open == 0 then
		heading(T.Hex(C.dim) .. L("Nothing open: you have learned everything for your level.") .. "|r")
	else
		for _, s in ipairs(sec.open) do row(s, true) end
	end
	y = y + 6
	heading(L("AT LATER LEVELS") .. "  ·  " .. #sec.later)
	if #sec.later == 0 then
		heading(T.Hex(C.dim) .. L("None listed yet: visit the trainer again later.") .. "|r")
	else
		for _, s in ipairs(sec.later) do row(s, false) end
	end
	win.scroll:SetContentHeight(y + 8)
end

function QL.ShowTrainerWindow()
	if not CreateFrame then return nil end
	if not win then win = buildWindow() end
	win:Show()
	QL.RefreshTrainerWindow()
	QL.trainerWindow = win
	return win
end

function QL.ToggleTrainerWindow()
	if win and win:IsShown() then win:Hide() else QL.ShowTrainerWindow() end
end

-- /ql trainer: the window (the chat only when it cannot be drawn).
function QL.TrainerDebug()
	local ok, err = pcall(QL.ShowTrainerWindow)
	if ok then return end
	if QL.Debug then QL.Debug("trainer window: " .. tostring(err)) end
	local data = QL.TrainerData()
	if not data then
		QL.Chat(L("No class trainer read yet for this character: open your class trainer once."))
	else
		QL.Chat(L("Class trainer read at level %d; it listed skills up to level %d; %d not learned."):format(data.readAt or 0, data.maxLevel or 0, #data.list))
	end
end

-- the language changed: the open trainer window in it
QL.On("SETTING_CHANGED", function(key) if key == "lang" and QL.RefreshTrainerWindow then pcall(QL.RefreshTrainerWindow) end end)
