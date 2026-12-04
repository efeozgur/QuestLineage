-- QuestLineage: My adventure, the route planner page of the main window (after Window.lua).
-- QL.BuildAdventure(win, left, top) builds it over the list and tree; QL.RenderAdventure() draws it.
--
--   hero      title, zone and level; tiles (quests, stops, ~distance, known XP); where the plan leaves
--             you (QL.ForecastCard); Start guide and My routes
--   controls  chips and steppers writing the plan settings (adventureAvailable, planGrey, planFilter,
--             planLevelAbove, planQuests, planRadius); Refresh; "Plan can be updated · Update"
--   timeline  the stops in order on a line, a disc per stop coloured by its first stage; hover shows
--             ↑ ↓ ×; a click opens the stop's quests in the quest preview (Nearby.lua)
--   map       the player's map (QL.ZoneMap, compact, art only) with numbered badges and the way
--             between them in the route line's look; hover lights the timeline card and back
--   right     regions for your class (QL.SuggestRegions) and the quests that can be added
--             (plan.spare and the ones you removed), "+" each
--
-- The plan is live: it is made again while the page is shown when your quests change (accepted,
-- stage, handed in), after about 150 yd walked, on a new zone or level and on a plan setting (at most
-- every 2 s). A plan you reordered by hand is kept: an "update" chip offers the new one instead.
local ADDON, QL = ...
local function L(s) return QL.L(s) end
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local STAGE_VERB = { pickup = "Pick up", objective = "Do", turnin = "Turn in" }
local STAGE_GLYPH = { pickup = "!", objective = "•", turnin = "?" }
local UNPLACED_WHY = {
	unknown = "No known spot in the database",
	elsewhere = "On another continent or map",
	after = "Comes after a step without a known spot",
}
local REBUILD_EVERY, MOVE_YARDS = 2, 150
local TIMELINE_W, SIDE, GAP = 430, 270, 20
local HERO_H, BODY_TOP = 132, 180
local modern = false -- the new interface (setting newUI, read when the page is built): fewer parts, one options box

local function now() return GetTime and GetTime() or 0 end

-- the colour of a stage: pick up amber, do the accent, turn in green
local function stageColor(stage)
	local T = QL.Theme
	if stage == "pickup" then return T.STATUS.ready end
	if stage == "turnin" then return T.STATUS.done end
	return T.C.accent
end

local function hexOf(r, g, b)
	return ("|cff%02x%02x%02x"):format(math.floor((r or 1) * 255 + 0.5), math.floor((g or 1) * 255 + 0.5), math.floor((b or 1) * 255 + 0.5))
end

-- a quest title in its difficulty colour
local function coloredTitle(id)
	local title = QL.QuestTitle(id)
	if QL.TitleColor then
		-- one table {r, g, b}, nil for the plain colour
		local ok, c = pcall(QL.TitleColor, id, QL.Context and QL.Context())
		if ok and type(c) == "table" and type(c[1]) == "number" then return hexOf(c[1], c[2], c[3]) .. title .. "|r" end
	end
	return title
end

-- "Pick up: A, B  ·  Do: C" for a stop's steps
local function stopHeadline(stop)
	local T, C = QL.Theme, QL.Theme.C
	local byStage, order = {}, {}
	for _, s in ipairs(stop.steps) do
		if not byStage[s.stage] then byStage[s.stage] = {}; order[#order + 1] = s.stage end
		table.insert(byStage[s.stage], coloredTitle(s.id))
	end
	local parts = {}
	for _, st in ipairs(order) do
		local c = stageColor(st)
		parts[#parts + 1] = T.Hex(c) .. L(STAGE_VERB[st]) .. ":|r " .. table.concat(byStage[st], ", ")
	end
	return table.concat(parts, "  ·  ")
end

-- The names in a step label, without the verbs: "Slay: Boar · Collect: Tusk" -> "Boar, Tusk" (the
-- title above already says what is done; the verbs of the other segments were English only)
local SEP = " \194\183 "
local function whoNames(label)
	local names = {}
	local pos = 1
	while pos <= #label do
		local from, to = label:find(SEP, pos, true)
		local part = label:sub(pos, (from or #label + 1) - 1)
		local name = part:match("^[^:]+:%s*(.+)$") or part
		if name ~= "" then names[#names + 1] = name end
		if not from then break end
		pos = to + 1
	end
	return table.concat(names, ", ")
end

QL.WhoNames = whoNames -- shared with the Steps window (Steps.lua)

-- where it happens: the step labels (giver, objective, finisher), each once
local function stopPlace(stop)
	local seen, out = {}, {}
	for _, s in ipairs(stop.steps) do
		local label = s.label
		if label and not seen[label] then seen[label] = true; out[#out + 1] = label end
	end
	return table.concat(out, "  ·  ")
end

-- the XP a stop's turn-ins give at your level
local function stopXP(stop, ctx)
	local xp, missing = 0, false
	for _, s in ipairs(stop.steps) do
		if s.stage == "turnin" then
			local v = QL.QuestXPAt and QL.QuestXPAt(s.id, ctx.level)
			if type(v) == "number" and v > 0 then xp = xp + v else missing = true end
		end
	end
	return xp, missing
end

local function questReasonLines(tip, id, info)
	if not info then return end
	local parts = {}
	parts[#parts + 1] = L(info.logged and "In your log" or "Not taken yet")
	parts[#parts + 1] = info.level and L("Level %d"):format(info.level) or L("Level unknown")
	parts[#parts + 1] = info.xp and QL.XPText(info.xp) or L("XP unknown")
	if info.class then parts[#parts + 1] = L("Class quest") end
	if info.chain then parts[#parts + 1] = L("Chain %d/%d"):format(info.chain.index, info.chain.total) end
	tip:AddLine(QL.QuestTitle(id), 1, 1, 1)
	tip:AddLine(table.concat(parts, "  ·  "), 0.7, 0.72, 0.78, true)
end

local function planQuestCount(plan)
	local n = 0
	for _ in pairs(plan.info or {}) do n = n + 1 end
	return n
end

-- the plan is stale when a quest in it was handed in (or dropped) since it was made
local function planStale(plan, ctx)
	for id in pairs(plan.info or {}) do
		local stage = QL.QuestStage(id, ctx)
		if not stage then return true end
		if plan.info[id].logged and not (ctx.log and ctx.log[id]) then return true end
	end
	return false
end
QL.AdventurePlanStale = planStale

-- what the plan rests on: level, class, zone, the log with each quest's stage
local function stamp(ctx)
	local ids = {}
	for id in pairs(ctx.log or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	local parts = { tostring(ctx.level), tostring(ctx.classFlag), tostring(ctx.raceFlag), tostring(QL.PlayerZone and QL.PlayerZone()) }
	for _, id in ipairs(ids) do parts[#parts + 1] = tostring(id) .. ((ctx.complete and ctx.complete[id]) and ":ready" or ":active") end
	return table.concat(parts, "|")
end

local function worldHere()
	local map, px, py = QL.PlayerPosition()
	if not (map and px and QL.WorldPoint) then return nil end
	local inst, x, y = QL.WorldPoint(map, px, py)
	if inst == nil then return nil end
	return { inst = inst, x = x, y = y }
end

local page   -- the page frame (win.adventurePage)

-- Quests the player took out of the plan (the x on a stop, or "leave them out" when the guide starts)
-- stay out: kept per character (QuestLineageDB.planExcluded[char] = { id, ... }), so closing the window,
-- starting the guide or a /reload does not bring them back. They wait under "Can be added".
local function excludedKey()
	return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "")
end
local function saveExcluded()
	local db = QL.DB()
	if type(db.planExcluded) ~= "table" then db.planExcluded = {} end
	local list = {}
	for id in pairs(page and page.excluded or {}) do list[#list + 1] = id end
	table.sort(list)
	db.planExcluded[excludedKey()] = list
end
local function loadExcluded()
	local set = {}
	local db = QL.DB()
	local list = type(db.planExcluded) == "table" and db.planExcluded[excludedKey()]
	for _, id in ipairs(type(list) == "table" and list or {}) do if type(id) == "number" then set[id] = true end end
	return set
end
-- take quests out of the plan for good (page.excluded); used by the x button and by Start guide
function QL.AdventureExclude(ids)
	if not page then return end
	for _, id in ipairs(ids or {}) do page.excluded[id] = true; page.included[id] = nil end
	saveExcluded()
end

-- A quest taken out of the route in the quest list (the x on the Route tab) leaves My adventure's
-- plan too: kept in page.excluded (saved), taken out of the plan on show, the page redrawn. The
-- "Can be added" tray brings it back. Works before the page was ever opened (the saved list only).
function QL.AdventureRemoveQuest(id)
	if type(id) ~= "number" then return end
	if page then
		page.excluded[id] = true; page.included[id] = nil
		saveExcluded()
		if page.plan and QL.GuidePlanRemove then pcall(QL.GuidePlanRemove, page.plan, id) end
	else
		local set = loadExcluded()
		set[id] = true
		local db = QL.DB()
		if type(db.planExcluded) ~= "table" then db.planExcluded = {} end
		local list = {}
		for q in pairs(set) do list[#list + 1] = q end
		table.sort(list)
		db.planExcluded[excludedKey()] = list
	end
	if QL.RenderWindow then QL.RenderWindow(false) end
end

-- while the quest preview window is open it already shows the quests: no tooltips over it
local function previewOpen()
	local pv = rawget(_G, "QuestLineageQuestPreview")
	return pv and pv:IsShown() == true
end

-- Building ----------------------------------------------------------------------------------------

local function tile(parent)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(118, 50)
	T.Fill(t, C.card)
	T.Border(t, C.lineSoft)
	t.bar = t:CreateTexture(nil, "ARTWORK")
	t.bar:SetTexture(T.WHITE)
	t.bar:SetWidth(3)
	t.bar:SetPoint("TOPLEFT"); t.bar:SetPoint("BOTTOMLEFT")
	T.Gradient(t.bar, "VERTICAL", C.accent2, C.accent)
	t.value = T.Text(t, 18, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", 12, -7)
	t.caption = T.Text(t, 10, C.dim)
	t.caption:SetPoint("BOTTOMLEFT", 12, 7)
	t.caption:SetPoint("BOTTOMRIGHT", -6, 7)
	return t
end

-- a chip: a small button that is lit while on
local function chip(parent, w, onClick)
	local T = QL.Theme
	local b = (modern and T.ModernButton or T.Button)(parent, w, 26)
	b:SetScript("OnClick", function(...)
		onClick(...)
		if QL.AdventureControlsChanged then QL.AdventureControlsChanged() end
	end)
	return b
end

-- − value + for a whole-number setting
local function stepper(parent, key, min, max, step, show)
	local T, C = QL.Theme, QL.Theme.C
	local s = CreateFrame("Frame", nil, parent)
	s:SetSize(150, 26)
	s.label = T.Text(s, 11, C.muted)
	s.label:SetPoint("LEFT", 0, 0)
	s.minus = (modern and T.ModernButton or T.Button)(s, 24, 24)
	s.minus:SetLabel("−")
	s.value = T.Text(s, 12, C.text, nil, true)
	s.value:SetJustifyH("CENTER")
	s.plus = (modern and T.ModernButton or T.Button)(s, 24, 24)
	s.plus:SetLabel("+")
	s.key, s.min, s.max, s.step, s.show = key, min, max, step, show
	local function set(d)
		local v = tonumber(QL.DB()[key]) or QL.defaults[key] or min
		v = math.max(min, math.min(max, v + d))
		QL.Set(key, v)
		if QL.AdventureControlsChanged then QL.AdventureControlsChanged() end
	end
	s.minus:SetScript("OnClick", function() set(-step) end)
	s.plus:SetScript("OnClick", function() set(step) end)
	function s:Layout(text)
		self.label:SetText(text)
		local lw = self.label:GetStringWidth() or 40
		self.minus:ClearAllPoints(); self.minus:SetPoint("LEFT", lw + 8, 0)
		self.value:ClearAllPoints(); self.value:SetPoint("LEFT", self.minus, "RIGHT", 2, 0); self.value:SetWidth(self.vw or 34)
		self.plus:ClearAllPoints(); self.plus:SetPoint("LEFT", self.value, "RIGHT", 2, 0)
		local v = tonumber(QL.DB()[key]) or QL.defaults[key] or min
		self.value:SetText(show and show(v) or tostring(v))
		self.minus:SetEnabled(v > min); self.minus:SetAlpha(v > min and 1 or 0.4)
		self.plus:SetEnabled(v < max); self.plus:SetAlpha(v < max and 1 or 0.4)
		self:SetWidth(lw + 8 + 24 + 2 + (self.vw or 34) + 2 + 24)
	end
	return s
end

local function newRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local list = page.list.child
	local row = CreateFrame("Button", nil, list)
	row:SetHeight(58)
	-- the line through the nodes, from this node down to the next
	row.rail = list:CreateTexture(nil, "BACKGROUND")
	row.rail:SetTexture(T.WHITE)
	row.rail:SetWidth(2)
	T.Gradient(row.rail, "VERTICAL", C.accent2, C.accent)
	-- the node: a disc in the stage colour with the stop number
	row.node = row:CreateTexture(nil, "ARTWORK")
	row.node:SetTexture(MEDIA .. "disc")
	row.node:SetSize(26, 26)
	row.node:SetPoint("TOPLEFT", 2, -8)
	row.ring = row:CreateTexture(nil, "OVERLAY")
	row.ring:SetTexture(MEDIA .. "ring")
	row.ring:SetSize(34, 34)
	row.ring:SetPoint("CENTER", row.node, "CENTER")
	row.ring:Hide()
	row.number = T.Text(row, 12, C.bg, nil, true)
	row.number:SetPoint("CENTER", row.node, "CENTER", 0, 0)
	row.number:SetJustifyH("CENTER")
	-- the card
	row.card = CreateFrame("Frame", nil, row)
	row.card:SetPoint("TOPLEFT", 38, 0); row.card:SetPoint("BOTTOMRIGHT", 0, 0)
	row.bg = T.Fill(row.card, C.card)
	T.Border(row.card, C.lineSoft)
	-- the quest's picture: the face of who gives or takes it, or of the creature to deal with (a
	-- frozen 3D portrait); the mark / item picture stays under it where the client has no model
	row.pic = CreateFrame("Frame", nil, row.card)
	row.pic:SetSize(42, 42)
	row.pic:SetPoint("TOPRIGHT", -8, -8)
	T.Fill(row.pic, C.canvas)
	T.Border(row.pic, C.line)
	row.icon = row.pic:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(24, 24)
	row.icon:SetPoint("CENTER")
	row.model = QL.NewCreatureModel and QL.NewCreatureModel(row.pic)
	if row.model then row.model:SetPoint("TOPLEFT", 1, -1); row.model:SetPoint("BOTTOMRIGHT", -1, 1) end
	row.next = T.Text(row.card, 9, C.accent, nil, true)
	row.next:SetPoint("BOTTOMRIGHT", -10, 8)
	row.title = T.Text(row.card, 12, C.text, nil, true)
	row.title:SetPoint("TOPLEFT", 12, -9)
	row.title:SetJustifyH("LEFT")
	if row.title.SetWordWrap then row.title:SetWordWrap(true) end
	row.sub = T.Text(row.card, 11, C.muted)
	row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -6)
	row.sub:SetJustifyH("LEFT")
	if row.sub.SetSpacing then row.sub:SetSpacing(2) end
	if row.sub.SetWordWrap then row.sub:SetWordWrap(true) end
	-- the zone is a link: a click opens that zone's map in the main window
	row.zone = CreateFrame("Button", nil, row.card)
	row.zone:SetHeight(14)
	row.zone.text = T.Text(row.zone, 11, C.accent)
	row.zone.text:SetPoint("LEFT")
	row.zone.text:SetJustifyH("LEFT")
	row.zone:SetScript("OnEnter", function(b)
		b.text:SetText(b.hoverText or "")
		local tip = QL.Tip(); tip:SetOwner(b, "ANCHOR_RIGHT")
		tip:AddLine(b.zoneName or "?", 1, 1, 1)
		tip:AddLine(L("Click: open this zone's map"), 0.24, 0.84, 0.78)
		tip:Show()
	end)
	row.zone:SetScript("OnLeave", function(b) b.text:SetText(b.normalText or ""); QL.Tip():Hide() end)
	row.zone:SetScript("OnClick", function(b) if b.area and QL.OpenZoneMap then QL.OpenZoneMap(b.area) end end)
	row.zone:Hide()
	row.sub2 = T.Text(row.card, 11, C.muted)
	row.sub2:SetJustifyH("LEFT")
	if row.sub2.SetSpacing then row.sub2:SetSpacing(2) end
	if row.sub2.SetWordWrap then row.sub2:SetWordWrap(true) end
	-- ↑ ↓ × on hover
	row.remove = T.Button(row.card, 24, 22)
	row.remove:SetPoint("BOTTOMRIGHT", -8, 8)
	row.remove:SetLabel("×")
	row.down = T.Button(row.card, 24, 22)
	row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
	row.down:SetLabel("↓")
	row.up = T.Button(row.card, 24, 22)
	row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
	row.up:SetLabel("↑")
	local function move(offset)
		local plan, i = page.plan, row.stopIndex
		if plan and i and QL.GuidePlanMove(plan, i, i + offset) then
			page.edited = true
			QL.RenderWindow(false)
		end
	end
	row.up:SetScript("OnClick", function() move(-1) end)
	row.down:SetScript("OnClick", function() move(1) end)
	row.remove:SetScript("OnClick", function()
		local plan = page.plan
		if not plan then return end
		local ids = {}
		if row.stop then for _, s in ipairs(row.stop.steps) do ids[s.id] = true end else ids[row.questId] = true end
		for id in pairs(ids) do page.excluded[id] = true; page.included[id] = nil; QL.GuidePlanRemove(plan, id) end
		saveExcluded()
		QL.RenderWindow(false)
	end)
	row.remove:HookScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(L("Remove from the plan"), 1, 1, 1)
		tip:AddLine(L("Every step of these quests leaves the plan. They stay in your quest log; \"Can be added\" brings them back."), 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	row.remove:HookScript("OnLeave", function() QL.Tip():Hide() end)
	local function controls(on)
		local edit = on and row.kind == "stop"
		row.up:SetShown(edit); row.down:SetShown(edit)
		row.remove:SetShown(on)
		row.next:SetShown(not on and row.stopIndex == 1)
	end
	row.controls = controls
	row:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.cardHover)
		controls(true)
		if self.stopIndex then QL.AdventureHighlight(self.stopIndex) end
		if previewOpen() then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT")
		local plan, seen = page.plan, {}
		local steps = self.stop and self.stop.steps or { { id = self.questId } }
		for _, s in ipairs(steps) do
			if not seen[s.id] then seen[s.id] = true; questReasonLines(tip, s.id, plan and plan.info[s.id]) end
		end
		tip:AddLine(L("Click: see the quests of this stop"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	row:SetScript("OnLeave", function(self)
		if self:IsMouseOver() == true then return end
		T.Color(self.bg, C.card)
		controls(false)
		QL.AdventureHighlight(nil)
		QL.Tip():Hide()
	end)
	-- the buttons inside keep the controls up while the mouse is on them
	for _, b in ipairs({ row.up, row.down, row.remove }) do
		b:HookScript("OnLeave", function() if row:IsMouseOver() ~= true then row.scripts_leave(row) end end)
	end
	row.scripts_leave = function(self) T.Color(self.bg, C.card); controls(false); QL.AdventureHighlight(nil) end
	row:SetScript("OnClick", function(self) QL.AdventureOpenStop(self) end)
	controls(false)
	page.rows[i] = row
	return row
end

-- a numbered badge on the map
local function newBadge(i)
	local T, C = QL.Theme, QL.Theme.C
	local b = CreateFrame("Button", nil, page.mapLayer)
	b:SetSize(24, 24)
	b:SetFrameLevel((page.mapLayer:GetFrameLevel() or 1) + 10)
	b.halo = b:CreateTexture(nil, "BACKGROUND")
	b.halo:SetTexture(MEDIA .. "disc")
	b.halo:SetSize(40, 40)
	b.halo:SetPoint("CENTER")
	b.disc = b:CreateTexture(nil, "ARTWORK")
	b.disc:SetTexture(MEDIA .. "disc")
	b.disc:SetSize(22, 22)
	b.disc:SetPoint("CENTER")
	b.ring = b:CreateTexture(nil, "OVERLAY")
	b.ring:SetTexture(MEDIA .. "ring")
	b.ring:SetSize(26, 26)
	b.ring:SetPoint("CENTER")
	b.ring:SetVertexColor(0.05, 0.06, 0.08, 0.9)
	b.text = T.Text(b, 11, C.bg, nil, true)
	b.text:SetPoint("CENTER", 0, 0)
	b.text:SetJustifyH("CENTER")
	b:SetScript("OnEnter", function(self)
		QL.AdventureHighlight(self.stopIndex)
		local row = page.rows[self.stopIndex]
		if row then T.Color(row.bg, C.cardHover) end
		if previewOpen() then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:AddLine(L("Stop %d"):format(self.stopIndex), 1, 1, 1)
		local stop = page.plan and page.plan.stops[self.stopIndex]
		if stop then
			tip:AddLine(stopHeadline(stop), 0.85, 0.87, 0.9, true)
			local place = stopPlace(stop)
			if place ~= "" then tip:AddLine(place, 0.6, 0.62, 0.68, true) end
		end
		tip:AddLine(L("Click: see the quests of this stop"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		local row = page.rows[self.stopIndex]
		if row then T.Color(row.bg, C.card) end
		QL.AdventureHighlight(nil)
		QL.Tip():Hide()
	end)
	b:SetScript("OnClick", function(self)
		local row = page.rows[self.stopIndex]
		if row then QL.AdventureOpenStop(row) end
	end)
	page.badges[i] = b
	return b
end

local function regionRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local row = CreateFrame("Button", nil, page)
	row:SetSize(SIDE, 64)
	row.bg = T.Fill(row, C.card); T.Border(row, C.lineSoft)
	row.bar = row:CreateTexture(nil, "ARTWORK")
	row.bar:SetTexture(T.WHITE); row.bar:SetWidth(3)
	row.bar:SetPoint("TOPLEFT"); row.bar:SetPoint("BOTTOMLEFT")
	T.Gradient(row.bar, "VERTICAL", C.accent2, C.accent)
	row.title = T.Text(row, 12, C.text, nil, true)
	row.title:SetPoint("TOPLEFT", 12, -8); row.title:SetPoint("RIGHT", row, "RIGHT", -10, 0)
	row.sub = T.Text(row, 10, C.muted)
	row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4); row.sub:SetPoint("RIGHT", row, "RIGHT", -10, 0)
	row.why = T.Text(row, 10, C.dim)
	row.why:SetPoint("TOPLEFT", row.sub, "BOTTOMLEFT", 0, -4); row.why:SetPoint("RIGHT", row, "RIGHT", -10, 0)
	row:SetScript("OnClick", function(self)
		if self.suggestion and QL.OpenRecommendedZone then QL.OpenRecommendedZone(self.suggestion) end
	end)
	row:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.cardHover)
		local s = self.suggestion
		if not s then return end
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_LEFT")
		tip:AddLine(QL.AreaName(s.area) or ("#" .. s.area), 1, 1, 1)
		tip:AddLine(L("Rests on"), 0.45, 0.85, 0.8)
		tip:AddLine("• " .. L("%d quests from %d levels below yours to %d above, whose spots lie within 600 yards of each other"):format(#s.quests, 4, 3), 0.8, 0.82, 0.86, true)
		if (s.classQuests or 0) > 0 then tip:AddLine("• " .. L("%d of them are your class quests"):format(s.classQuests), 0.8, 0.82, 0.86, true) end
		if (s.xp or 0) > 0 then tip:AddLine("• " .. L("Known XP at your level: %s"):format(QL.XPText(s.xp)), 0.8, 0.82, 0.86, true) end
		tip:AddLine(L("Not known"), 0.95, 0.65, 0.35)
		if (s.xpMissing or 0) > 0 then tip:AddLine("• " .. L("XP of %d quests"):format(s.xpMissing), 0.8, 0.82, 0.86, true) end
		if (s.unplaced or 0) > 0 then tip:AddLine("• " .. L("Where %d more quests for your level are"):format(s.unplaced), 0.8, 0.82, 0.86, true) end
		tip:AddLine("• " .. L("Travel time to the zone and how long the quests take (no XP per hour)"), 0.8, 0.82, 0.86, true)
		tip:AddLine(L("Click: open the zone with these quests first"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	row:SetScript("OnLeave", function(self) T.Color(self.bg, C.card); QL.Tip():Hide() end)
	row:Hide()
	page.regions[i] = row
	return row
end

local function trayRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, page.tray.child)
	r:SetSize(SIDE - 6, 40)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	T.Line(r, C.lineSoft, "BOTTOM")
	r.title = T.Text(r, 11, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 8, -6); r.title:SetPoint("RIGHT", r, "RIGHT", -40, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 10, C.dim)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4); r.sub:SetPoint("RIGHT", r, "RIGHT", -40, 0)
	r.sub:SetJustifyH("LEFT")
	r.add = T.Button(r, 28, 24)
	r.add:SetPoint("RIGHT", -4, 0)
	r.add:SetLabel("+")
	r.add:SetActive(true)
	r.add:SetScript("OnClick", function()
		local id = r.questId
		if not id then return end
		page.excluded[id] = nil
		page.included[id] = true
		saveExcluded()
		page.plan, page.edited = nil, false
		QL.RenderWindow(false)
	end)
	r.add:HookScript("OnEnter", function(self)
		local tip = QL.Tip(); tip:SetOwner(self, "ANCHOR_LEFT")
		tip:AddLine(L("Add to the plan"), 1, 1, 1)
		tip:Show()
	end)
	r.add:HookScript("OnLeave", function() QL.Tip():Hide() end)
	r:SetScript("OnEnter", function(self) T.Color(self.bg, C.rowHover) end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }) end)
	r:SetScript("OnClick", function(self)
		if self.questId and QL.ShowQuestPreview then
			QL.ShowQuestPreview({ self.questId }, self.questId, { kicker = L("CAN BE ADDED"), heading = QL.QuestTitle(self.questId), note = L("Near you and for your level, but not in the plan. \"+\" on the My adventure page adds it.") })
		end
	end)
	page.trayRows[i] = r
	return r
end

function QL.BuildAdventure(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	modern = QL.DB().newUI == true
	if modern then HERO_H, BODY_TOP = 124, 156 else HERO_H, BODY_TOP = 132, 180 end
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, C.bg)
	page.excluded, page.included = loadExcluded(), {}
	page.rows, page.badges, page.regions, page.trayRows, page.lines = {}, {}, {}, {}, {}
	page.side, page.gap = SIDE, GAP

	-- hero
	local hero = CreateFrame("Frame", nil, page)
	hero:SetPoint("TOPLEFT"); hero:SetPoint("TOPRIGHT")
	hero:SetHeight(HERO_H)
	local hbg = hero:CreateTexture(nil, "BACKGROUND")
	hbg:SetTexture(T.WHITE); hbg:SetAllPoints()
	T.Gradient(hbg, "VERTICAL", C.bg, C.heroTop or C.sidebar)
	T.Line(hero, C.line, "BOTTOM")
	page.hero = hero
	page.title = T.Text(hero, 22, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -18)
	page.zone = T.Text(hero, 12, C.accent, nil, true)
	page.zone:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
	page.message = T.Text(hero, 11, C.muted)
	page.message:SetPoint("LEFT", page.zone, "RIGHT", 14, 0)
	page.tiles = {}
	for i = 1, 4 do
		local t = tile(hero)
		t:SetPoint("TOPLEFT", 32 + (i - 1) * 126, -70)
		page.tiles[i] = t
	end
	if QL.ForecastCard then
		page.forecast = QL.ForecastCard(hero, true)
		page.forecast:SetPoint("TOPLEFT", 32 + 4 * 126 + 10, -68)
		page.forecast:SetWidth(280)
		page.forecast:Hide()
	end
	if modern then
		-- one gold button; Options opens the box with the controls; My routes under them
		page.start = T.ModernButton(hero, 200, 38, true)
		page.start:SetPoint("TOPRIGHT", -24, -22)
		page.start:SetScript("OnClick", function() QL.AdventureStart() end)
		page.options = T.ModernButton(hero, 110, 38)
		page.options:SetPoint("RIGHT", page.start, "LEFT", -10, 0)
		page.routes = T.ModernButton(hero, 140, 28)
		page.routes:SetPoint("TOPRIGHT", page.start, "BOTTOMRIGHT", 0, -10)
	else
		page.start = T.Button(hero, 190, 40)
		page.start:SetPoint("TOPRIGHT", -24, -22)
		page.start:SetActive(true)
		page.start:SetScript("OnClick", function() QL.AdventureStart() end)
		page.routes = T.Button(hero, 190, 28)
		page.routes:SetPoint("TOPRIGHT", page.start, "BOTTOMRIGHT", 0, -10)
	end
	page.routes:SetScript("OnClick", function() if QL.ShowRoutesWindow then QL.ShowRoutesWindow() end end)
	if modern then for _, t in ipairs(page.tiles) do t:Hide() end if page.forecast then page.forecast:Hide() end end

	-- controls
	local bar = CreateFrame("Frame", nil, page)
	if modern then
		bar:SetFrameLevel((page:GetFrameLevel() or 1) + 40)
		bar:SetSize(300, 250)
		bar:SetPoint("TOPRIGHT", page.options, "BOTTOMRIGHT", 0, -8)
		bar.face = T.RoundCard(bar, { C.card[1], C.card[2], C.card[3], 1 }, C.line, 10)
		bar:Hide()
		page.options:SetScript("OnClick", function() bar:SetShown(not bar:IsShown()) end)
	else
		bar:SetPoint("TOPLEFT", 32, -(HERO_H + 10)); bar:SetPoint("RIGHT", page, "RIGHT", -24, 0)
		bar:SetHeight(28)
	end
	page.controls = bar
	page.available = chip(bar, 150, function()
		QL.Set("adventureAvailable", QL.DB().adventureAvailable == false)
	end)
	page.available:SetPoint("LEFT", 0, 0)
	page.grey = chip(bar, 110, function() QL.Set("planGrey", QL.DB().planGrey ~= true) end)
	page.grey:SetPoint("LEFT", page.available, "RIGHT", 6, 0)
	page.filters = {}
	local prev = page.grey
	for i, v in ipairs({ false, "class", "chain" }) do
		local b = chip(bar, 72, function() QL.Set("planFilter", v) end)
		b.value = v
		b:SetPoint("LEFT", prev, "RIGHT", i == 1 and 14 or 2, 0)
		page.filters[i] = b
		prev = b
	end
	page.stepLevel = stepper(bar, "planLevelAbove", 0, 10, 1, function(v) return "+" .. v end)
	page.stepLevel:SetPoint("LEFT", prev, "RIGHT", 18, 0)
	page.stepCount = stepper(bar, "planQuests", 3, 12, 1)
	page.stepCount:SetPoint("LEFT", page.stepLevel, "RIGHT", 14, 0)
	page.stepRadius = stepper(bar, "planRadius", 500, 3000, 250, function(v) return QL.FormatDistance and QL.FormatDistance(v) or (v .. " yd") end)
	page.stepRadius.vw = 64
	page.stepRadius:SetPoint("LEFT", page.stepCount, "RIGHT", 14, 0)
	page.generate = (modern and T.ModernButton or T.Button)(bar, 84, 26)
	page.generate:SetPoint("LEFT", page.stepRadius, "RIGHT", 14, 0)
	page.generate:SetScript("OnClick", function()
		page.plan, page.regionStamp, page.edited = nil, nil, false
		if QL.AdventureControlsChanged then QL.AdventureControlsChanged() else QL.RenderWindow(false) end
	end)
	if modern then
		-- the box is laid out under the Options button, one control to a row
		local y = -14
		local function put(w, width, h) w:ClearAllPoints(); w:SetPoint("TOPLEFT", 16, y); if width then w:SetWidth(width) end; y = y - (h or 34) end
		put(page.available, 268)
		put(page.grey, 268)
		local fx = 16
		for _, b in ipairs(page.filters) do b:ClearAllPoints(); b:SetPoint("TOPLEFT", fx, y); b:SetWidth(86); fx = fx + 91 end
		y = y - 36
		put(page.stepLevel, nil, 34)
		put(page.stepCount, nil, 34)
		put(page.stepRadius, nil, 38)
		put(page.generate, 268)
	end
	page.update = (modern and T.ModernButton or T.Button)(hero, 240, 30)
	page.update:SetPoint("RIGHT", modern and page.options or page.start, "LEFT", -12, 0)
	page.update:SetActive(true)
	page.update:SetScript("OnClick", function()
		page.plan, page.edited = nil, false
		QL.RenderWindow(false)
	end)
	page.update:Hide()

	-- timeline (left)
	page.listHead = T.Text(page, 10, C.dim, nil, true)
	page.listHead:SetPoint("TOPLEFT", 32, -(BODY_TOP - 4))
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 32, -(BODY_TOP + 14))
	page.list:SetPoint("BOTTOMLEFT", 32, modern and 64 or 16)
	page.list:SetWidth(TIMELINE_W)
	page.unplacedHead = T.Text(page.list.child, 10, C.dim, nil, true)
	page.unplacedHead:Hide()
	page.empty = T.Text(page.list.child, 12, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -8)
	page.empty:SetWidth(TIMELINE_W - 20)
	if page.empty.SetWordWrap then page.empty:SetWordWrap(true) end
	page.empty:Hide()

	-- the map (middle)
	local holder = CreateFrame("Frame", nil, page)
	holder:SetPoint("TOPLEFT", 32 + TIMELINE_W + GAP, -(BODY_TOP + 14))
	holder:SetPoint("BOTTOMRIGHT", modern and -24 or -(24 + SIDE + GAP), 40)
	page.mapHolder = holder
	page.mapHead = T.Text(page, 10, C.dim, nil, true)
	page.mapHead:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 18)
	if QL.ZoneMap then
		page.map = QL.ZoneMap.New(holder, { compact = true })
		page.mapLayer = CreateFrame("Frame", nil, page.map.pinLayer)
		page.mapLayer:SetAllPoints(page.map.box)
		page.mapLayer:SetFrameLevel((page.map.pinLayer:GetFrameLevel() or 1) + 2)
	end
	page.mapNote = T.Text(page, 10, C.dim)
	page.mapNote:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -8)
	page.mapNote:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	page.mapNote:SetJustifyH("LEFT")

	-- right: regions, then what can be added
	page.regionTitle = T.Text(page, 10, C.dim, nil, true)
	page.regionTitle:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, -(BODY_TOP - 4))
	page.regionTitle:SetWidth(SIDE)
	page.regionNote = T.Text(page, 10, C.muted)
	page.regionNote:SetPoint("TOPLEFT", page.regionTitle, "BOTTOMLEFT", 0, -6)
	page.regionNote:SetWidth(SIDE)
	if page.regionNote.SetWordWrap then page.regionNote:SetWordWrap(true) end
	page.regionEmpty = T.Text(page, 11, C.dim)
	page.regionEmpty:SetPoint("TOPLEFT", page.regionTitle, "BOTTOMLEFT", 0, -46)
	page.regionEmpty:SetWidth(SIDE)
	if page.regionEmpty.SetWordWrap then page.regionEmpty:SetWordWrap(true) end
	for i = 1, 3 do
		local r = regionRow(i)
		r:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, -(BODY_TOP + 46) - (i - 1) * 70)
	end
	page.trayTitle = T.Text(page, 10, C.dim, nil, true)
	page.trayTitle:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, -(BODY_TOP + 46 + 3 * 70 + 10))
	page.trayTitle:SetWidth(SIDE)
	page.tray = T.Scroll(page)
	page.tray:SetPoint("TOPRIGHT", page, "TOPRIGHT", -24, -(BODY_TOP + 46 + 3 * 70 + 28))
	page.tray:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -24, 16)
	page.tray:SetWidth(SIDE)
	if modern then
		-- regions are on Home; what can be added opens from a button under the stops
		page.regionTitle:Hide(); page.regionNote:Hide(); page.regionEmpty:Hide(); page.trayTitle:Hide()
		for _, r in ipairs(page.regions) do r:Hide() end
		local pop = CreateFrame("Frame", nil, page)
		pop:SetFrameLevel((page:GetFrameLevel() or 1) + 40)
		pop:SetSize(372, 340)
		pop.face = T.RoundCard(pop, { C.card[1], C.card[2], C.card[3], 1 }, C.line, 10)
		pop:Hide()
		page.trayPop = pop
		page.tray:SetParent(pop)
		page.tray:ClearAllPoints()
		page.tray:SetPoint("TOPLEFT", 14, -14)
		page.tray:SetSize(344, 312)
		page.trayBtn = T.ModernButton(page, TIMELINE_W, 36)
		page.trayBtn:SetPoint("BOTTOMLEFT", 32, 16)
		page.trayBtn:SetScript("OnClick", function() pop:SetShown(not pop:IsShown()) end)
		pop:SetPoint("BOTTOMLEFT", page.trayBtn, "TOPLEFT", 0, 8)
	end
	page.trayEmpty = T.Text(page.tray.child, 11, C.dim)
	page.trayEmpty:SetPoint("TOPLEFT", 4, -6)
	page.trayEmpty:SetWidth(SIDE - 10)
	if page.trayEmpty.SetWordWrap then page.trayEmpty:SetWordWrap(true) end

	-- live: a short look at the position every 2 s while shown; the next badge breathes
	local since, clock = 0, 0
	page:SetScript("OnUpdate", function(_, elapsed)
		clock = clock + (elapsed or 0)
		local nb = page.badges[1]
		if nb and nb:IsShown() and nb.halo then nb.halo:SetAlpha(0.18 + 0.22 * (0.5 + 0.5 * math.sin(clock * 3))) end
		since = since + (elapsed or 0)
		if since < REBUILD_EVERY then return end
		since = 0
		pcall(QL.AdventureCheckMove)
	end)
	page:SetScript("OnShow", function() page.dirty = true end)
	page:Hide()
	f.adventurePage = page
	return page
end

-- Live -------------------------------------------------------------------------------------------

-- walked far enough from where the plan was made: make it again (or offer to)
function QL.AdventureCheckMove()
	if not page or not page:IsShown() or not page.plan or not page.builtAt then return end
	local here = worldHere()
	local from = page.builtPos
	if not here or not from or here.inst ~= from.inst then return end
	local d = math.sqrt((here.x - from.x) ^ 2 + (here.y - from.y) ^ 2)
	if d < MOVE_YARDS then return end
	page.moved = true
	QL.RenderWindow(false)
end

local function buildPlan(ctx)
	page.plan = QL.BuildGuidePlan(ctx, { exclude = page.excluded, include = page.included })
	page.planStamp = stamp(ctx)
	page.builtAt = now()
	page.builtPos = worldHere()
	page.edited, page.moved, page.updateAvailable, page.dirty = false, false, false, false
	page.hot = nil
end

-- the plan to show now: kept, made again, or kept with an update offered
local function currentPlan(ctx)
	if not page.plan then buildPlan(ctx); return page.plan end
	local changed = page.dirty or page.moved or page.planStamp ~= stamp(ctx) or planStale(page.plan, ctx)
	if not changed then return page.plan end
	if page.edited then
		page.updateAvailable = true
		page.moved, page.dirty = false, false
		page.planStamp = stamp(ctx)
		page.builtPos = worldHere()
		return page.plan
	end
	-- at most every 2 s: a change sooner waits for its turn (the timer's render builds without waiting
	-- again, so a timer that fires at once cannot loop)
	local wait = REBUILD_EVERY - (now() - (page.builtAt or -100))
	if wait > 0 and not page.due then
		if not page.pending and C_Timer and C_Timer.After then
			page.pending = true
			C_Timer.After(wait + 0.05, function()
				page.pending, page.due = nil, true
				QL.RenderWindow(false)
				page.due = nil
			end)
		end
		return page.plan
	end
	page.due = nil
	buildPlan(ctx)
	return page.plan
end

-- Actions ----------------------------------------------------------------------------------------

-- a stop's quests in the quest preview window
function QL.AdventureOpenStop(row)
	if not row then return end
	QL.Tip():Hide()
	local ids, seen = {}, {}
	local steps = row.stop and row.stop.steps or { { id = row.questId } }
	for _, s in ipairs(steps) do if s.id and not seen[s.id] then seen[s.id] = true; ids[#ids + 1] = s.id end end
	if #ids == 0 then return end
	if QL.ShowQuestPreview then
		local total = page.plan and #page.plan.stops or 0
		QL.ShowQuestPreview(ids, ids[1], {
			kicker = L("MY ADVENTURE"),
			heading = row.stopIndex and L("Stop %d of %d"):format(row.stopIndex, total) or L("Steps without a known spot"),
			note = row.stop and stopPlace(row.stop) or L(UNPLACED_WHY[row.unplaced and row.unplaced.why] or "Unknown"),
		})
	else
		QL.Open(ids[1])
	end
end

-- light a stop on the map and in the timeline (nil: none)
function QL.AdventureHighlight(i)
	if not page then return end
	page.hot = i
	for n, b in ipairs(page.badges) do
		if b:IsShown() then
			local on = n == i
			-- the parts grow, not the badge: a scaled frame's anchor offset scales too, so the badge
			-- slid from under the cursor, left, shrank, came back and flickered
			local k = on and 1.25 or 1
			b.disc:SetSize(22 * k, 22 * k)
			b.ring:SetSize(26 * k, 26 * k)
			b.halo:SetSize(40 * k, 40 * k)
			b.halo:SetShown(on or n == 1)
			if on then b.halo:SetAlpha(0.45) end
		end
	end
	for n, r in ipairs(page.rows) do
		if r.kind == "stop" and r:IsShown() then r.ring:SetShown(n == i) end
	end
end

function QL.AdventureStart()
	local plan = page.plan
	if not plan or #plan.stops == 0 then return end
	local ctx = QL.Context()
	if planStale(plan, ctx) then
		page.plan = nil
		QL.Print(L("Quest log changed; review the refreshed plan."), "info")
		QL.RenderWindow(false)
		return
	end
	local steps = QL.GuidePlanSteps(plan)
	local ids, seen = {}, {}
	for _, s in ipairs(steps) do if not seen[s.id] then seen[s.id] = true; ids[#ids + 1] = s.id end end
	-- dungeon quests in the plan: asked first, then the plan goes on with what was kept
	local go = function(kept, skip)
		-- what was left out stays out of the plan too, not only of the route
		if type(skip) == "table" then QL.AdventureExclude(type(skip[1]) == "number" and skip or (function() local l = {} for id in pairs(skip) do l[#l + 1] = id end return l end)()) end
		if #kept == 0 then return end
		QL.AdventureStartWith(kept, QL.StepsWithout and QL.StepsWithout(steps, skip) or steps)
	end
	if QL.AskDungeonQuests then QL.AskDungeonQuests(ids, go) else go(ids) end
end

-- the window closes when the guide starts: a card says what happened and what comes first
local function announce(head)
	local info = QL.RouteInfo and QL.RouteInfo()
	local first = info and info.next and QL.QuestTitle and QL.QuestTitle(info.next)
	local text = head
	if first and first ~= "" then text = text .. "\n" .. L("First: %s"):format(first) end
	QL.Print(text, "success")
end

function QL.AdventureStartWith(ids, steps)
	local win = rawget(_G, "QuestLineageFrame")
	local function begin()
		QL.Set("currentQuest", true)
		QL.Set("currentLogFilter", "route")
		if QL.StartRoute(ids, false, nil, steps) == false then return end
		page.plan = nil
		if win then win:Hide() end
		announce(L("Guide started: %d quests are in your route."):format(#ids))
	end
	if not (QL.RouteActive and QL.RouteActive()) then begin(); return end
	-- a route runs: add the plan to it, or keep it waiting and start the plan as a new route
	local name = QL.RouteName and QL.RouteName() or L("Route")
	local info = QL.RouteInfo and QL.RouteInfo()
	local text = L("%s is running (%d stops left)."):format(name, info and #info.order or 0) .. "\n\n"
		.. L("Add this plan's quests to it, or keep it waiting and start the plan as a new route? A waiting route can be continued later under My routes.")
	local room = QL.RouteRoom and QL.RouteRoom()
	if not room then
		text = text .. "\n\n" .. L("%d routes are kept already: delete one under My routes to start a new one."):format(QL.MAX_ROUTES or 10)
	end
	QL.Theme.Confirm(L("A ROUTE IS RUNNING"), text, L("Add to the route"), function()
		QL.Set("currentQuest", true)
		QL.Set("currentLogFilter", "route")
		QL.MergeIntoRoute(ids, steps)
		page.plan = nil
		if win then win:Hide() end
		announce(L("%d quests were added to your route."):format(#ids))
	end, room and L("Start as a new route") or nil, room and begin or nil)
end

-- Drawing ----------------------------------------------------------------------------------------

local function lineOf(n)
	local l = page.lines[n]
	if not l then
		if not page.mapLayer.CreateLine then return nil end
		l = page.mapLayer:CreateLine(nil, "ARTWORK")
		page.lines[n] = l
	end
	l:Show()
	return l
end

local dotPool = {}
local function mapTexture(kind, n)
	dotPool[kind] = dotPool[kind] or {}
	local t = dotPool[kind][n]
	if not t then
		t = page.mapLayer:CreateTexture(nil, "ARTWORK")
		t:SetTexture(MEDIA .. (kind == "arrow" and "arrow" or "disc"))
		dotPool[kind][n] = t
	end
	t:Show()
	return t
end

local function drawMap(plan)
	local map = page.map
	if not map then return end
	for _, l in ipairs(page.lines) do l:Hide() end
	for _, list in pairs(dotPool) do for _, t in ipairs(list) do t:Hide() end end
	for _, b in ipairs(page.badges) do b:Hide() end
	local pmap, px, py = QL.PlayerPosition()
	if not pmap then
		map.frame:Hide()
		page.mapNote:SetText(L("Your position is not known here (an instance?)."))
		return
	end
	map.frame:Show()
	local w, h = page.mapHolder:GetWidth() or 0, page.mapHolder:GetHeight() or 0
	if pmap ~= page.mapShown or w ~= page.mapW or h ~= page.mapH then
		map:Fit(pmap)
		page.mapShown, page.mapW, page.mapH = pmap, w, h
	end
	pcall(map.PlacePlayer, map)
	local bw, bh = map.w or 0, map.h or 0
	-- the way: you, then every stop on this map
	local style, width = QL.RouteLineLook()
	local pts = { { x = px * bw, y = -py * bh } }
	local off, nl, nd, na = 0, 0, 0, 0
	for i, stop in ipairs(plan.stops) do
		local p = stop.point
		local x, y
		if p and QL.ProjectToMap then x, y = QL.ProjectToMap(p.map, p.x, p.y, pmap) end
		if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			local b = page.badges[i] or newBadge(i)
			b.stopIndex = i
			local c = stageColor(stop.steps[1] and stop.steps[1].stage)
			b.disc:SetVertexColor(c[1], c[2], c[3], 1)
			b.halo:SetVertexColor(c[1], c[2], c[3], 1)
			b.halo:SetShown(i == 1)
			b.text:SetText(tostring(i))
			b.disc:SetSize(22, 22); b.ring:SetSize(26, 26); b.halo:SetSize(40, 40)
			b:ClearAllPoints()
			b:SetPoint("CENTER", page.mapLayer, "TOPLEFT", x * bw, -y * bh)
			b:Show()
			pts[#pts + 1] = { x = x * bw, y = -y * bh, leg = #pts }
		else
			off = off + 1
		end
	end
	for k = 2, #pts do
		local a, b = pts[k - 1], pts[k]
		local c, fade = QL.RouteLineColor(k - 1)
		for _, piece in ipairs(QL.RouteStrokePieces(a.x, a.y, b.x, b.y, style, width * 0.8, 0)) do
			if piece.kind == "line" then
				nl = nl + 1
				local l = lineOf(nl)
				if l then
					l:SetThickness(piece.thick)
					l:SetColorTexture(c[1], c[2], c[3], piece.alpha * fade)
					l:SetStartPoint("TOPLEFT", page.mapLayer, piece.x1, piece.y1)
					l:SetEndPoint("TOPLEFT", page.mapLayer, piece.x2, piece.y2)
				end
			else
				local t
				if piece.kind == "dot" then nd = nd + 1; t = mapTexture("dot", nd)
				else na = na + 1; t = mapTexture("arrow", na); if t.SetRotation then t:SetRotation(piece.angle or 0) end end
				t:SetSize(piece.size, piece.size)
				t:SetVertexColor(c[1], c[2], c[3], piece.alpha * fade)
				t:ClearAllPoints()
				t:SetPoint("CENTER", page.mapLayer, "TOPLEFT", piece.x, piece.y)
			end
		end
	end
	page.mapDrawn = { badges = #pts - 1, off = off }
	local zone = QL.MapName and QL.MapName(pmap) or ""
	local note = L("Straight lines between the stops; the arrow follows roads where it knows them.")
	if off > 0 then note = L("%d stops on other maps.  "):format(off) .. note end
	page.mapNote:SetText(note)
	page.mapHead:SetText((zone ~= "" and zone:upper() or L("THE MAP")))
end

-- Size a timeline row to its texts: the title and the lines under it wrap inside the card, the
-- hover buttons sit in the bottom right corner below the text, never over it. Returns the row's
-- pitch (its height plus the gap to the next one).
local ROW_GAP = 6
local function setRowIcon(r, step)
	local T = QL.Theme
	local c = stageColor(step.stage)
	local path, tint
	if step.stage == "pickup" then path, tint = MEDIA .. "mark_excl", true
	elseif step.stage == "turnin" then path, tint = MEDIA .. "mark_query", true
	else
		local pic, isItem
		if QL.QuestPicture then pic, isItem = QL.QuestPicture(step.id) end
		if isItem then
			path = pic
		else
			local ok, tasks = pcall(QL.QuestTasks, step.id)
			local kind = ok and tasks and tasks[1] and QL.ObjectiveKind and QL.ObjectiveKind(tasks[1])
			if kind then path, tint = MEDIA .. "obj_" .. kind, true else path = pic or (MEDIA .. "quest_mark") end
		end
	end
	r.icon:SetTexture(path)
	if tint then r.icon:SetVertexColor(c[1], c[2], c[3], 1) else r.icon:SetVertexColor(1, 1, 1, 1) end
	-- the face: the giver (pick up), the ender (turn in), else the first creature of the work
	local npc
	if step.stage == "pickup" or step.stage == "turnin" then
		local by = QL.Q(step.id, step.stage == "pickup" and "startedBy" or "finishedBy")
		npc = type(by) == "table" and QL.Ids(by[1])[1] or nil
	else
		local ok, tasks = pcall(QL.QuestTasks, step.id)
		for _, t in ipairs(ok and tasks or {}) do
			if t.npc then npc = t.npc; break end
		end
	end
	local face = npc and r.model and QL.SetCreatureModel and QL.SetCreatureModel(r.model, npc, 1.05, true)
	if r.model and not face then r.model:Hide(); r.model.npcId = nil end
	r.icon:SetShown(not face)
end

local function fitRow(r, width, reserveRight)
	local cardW = width - 38
	-- the portrait takes the right edge (42 + 8 + 8); text fills the rest, so no space is left empty
	r.title:SetWidth(math.max(60, cardW - 24 - 58))
	local tw = math.max(60, cardW - 24 - 58)
	r.sub:SetWidth(tw); r.sub2:SetWidth(tw); r.zone:SetWidth(tw); r.zone.text:SetWidth(tw)
	local th = math.max(14, r.title:GetStringHeight() or 14)
	local sh = r.sub:GetText() and r.sub:GetText() ~= "" and math.max(13, r.sub:GetStringHeight() or 13) or 0
	-- the new look: the zone link at the start of the line under the title, the rest after it
	if modern and (r.kind == "stop") then
		r.sub2:ClearAllPoints(); r.sub2:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -2)
		r.zone:ClearAllPoints(); r.sub:ClearAllPoints()
		r.zone:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -6)
		if r.zone:IsShown() then
			local zw = r.zone.text.GetStringWidth and r.zone.text:GetStringWidth()
			if type(zw) ~= "number" or zw <= 0 then zw = 120 end
			r.zone:SetWidth(zw + 6); r.zone.text:SetWidth(zw + 6)
			r.sub:SetPoint("LEFT", r.zone, "RIGHT", 8, 0)
			r.sub:SetWidth(math.max(60, tw - zw - 14))
		else
			r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -6)
		end
		-- how many lines each text takes: its unwrapped width against the room it has
		local function lines(fs, room)
			local w = fs.GetStringWidth and fs:GetStringWidth()
			if type(w) ~= "number" or w <= 0 or room <= 0 then return 1 end
			return math.max(1, math.min(3, math.ceil(w / room)))
		end
		local titleLines = lines(r.title, tw)
		local subRoom = r.zone:IsShown() and (tw - (r.zone:GetWidth() or 120) - 14) or tw
		local subLines = r.sub:GetText() and r.sub:GetText() ~= "" and lines(r.sub, subRoom) or 1
		local h = math.max(66, math.ceil(10 + titleLines * 15 + 6 + math.max(16, subLines * 14) + 10 + 24))
		r:SetHeight(h)
		return h + ROW_GAP
	end
	-- the lines under the first: the zone link, then the rest
	r.sub2:ClearAllPoints()
	if r.zone:IsShown() then
		r.zone:ClearAllPoints()
		r.zone:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -2)
		r.sub2:SetPoint("TOPLEFT", r.zone, "BOTTOMLEFT", 0, -2)
		sh = sh + 16
	else
		r.sub2:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -2)
	end
	if r.sub2:GetText() and r.sub2:GetText() ~= "" then sh = sh + 2 + math.max(13, r.sub2:GetStringHeight() or 13) end
	-- the buttons need their own strip under the text while the row has controls
	local controls = r.kind == "stop" or r.kind == "unplaced"
	local h = 9 + th + (sh > 0 and (6 + sh) or 0) + 10 + (controls and 26 or 0)
	h = math.max(58, math.ceil(h))
	r:SetHeight(h)
	return h + ROW_GAP
end

local function drawTimeline(plan, ctx)
	local T, C = QL.Theme, QL.Theme.C
	for _, row in ipairs(page.rows) do row:Hide(); row.rail:Hide() end
	page.unplacedHead:Hide()
	local list = page.list.child
	local width = TIMELINE_W - 8
	local y, n = 0, 0
	local function row(kind)
		n = n + 1
		local r = page.rows[n] or newRow(n)
		r.kind = kind
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, y)
		r:SetWidth(width)
		r:Show()
		return r
	end
	local stops = plan.stops
	for i, stop in ipairs(stops) do
		local r = row("stop")
		r.stopIndex, r.stop, r.questId, r.unplaced = i, stop, stop.steps[1].id, nil
		local stage = stop.steps[1].stage
		local c = stageColor(stage)
		r.node:SetVertexColor(c[1], c[2], c[3], 1)
		r.ring:SetVertexColor(c[1], c[2], c[3], 0.9)
		r.number:SetText(tostring(i))
		r.title:SetText(stopHeadline(stop))
		-- "Label : value" lines under the title: distance, zone, where exactly, XP
		local lines = {}
		local function line(label, value, valueColor)
			lines[#lines + 1] = T.Hex(C.dim) .. L(label) .. " : |r" .. T.Hex(valueColor or C.text) .. value .. "|r"
		end
		-- the leg's length as the crow flies: from you for the first stop, from the stop before for the
		-- others, and said so (an estimate, never presented as the walk)
		line(i == 1 and "Distance" or "From the previous stop",
			stop.dist and ("~" .. QL.FormatDistance(stop.dist) .. " " .. L("straight line")) or L("distance unknown"))
		local firstLine = lines[1]
		lines = {}
		-- who or what: the name alone, under a word for the stage ("Person" to pick up or hand in
		-- at, "Objective" for the work); the step labels start with the verb, which the title has
		local seenWho = {}
		for _, st in ipairs(stop.steps) do
			local label = st.label
			if label and label ~= "" then
				local name = whoNames(label)
				local word = st.stage == "objective" and "Objective" or "Person"
				local key = word .. "|" .. name
				if not seenWho[key] then seenWho[key] = true; line(word, name) end
			end
		end
		local xp, missing = stopXP(stop, ctx)
		if xp > 0 then line("XP", QL.XPText(xp) .. (missing and " +?" or ""), T.STATUS.done) end
		if modern then
			-- the new look, two lines: the title, then the zone (a link) and who, how far, the XP
			local parts, seenName = {}, {}
			for _, st in ipairs(stop.steps) do
				local name = st.label and st.label ~= "" and whoNames(st.label) or ""
				if name ~= "" and not seenName[name] then seenName[name] = true; parts[#parts + 1] = name end
			end
			if stop.dist then parts[#parts + 1] = "~" .. QL.FormatDistance(stop.dist) end
			if xp > 0 then parts[#parts + 1] = T.Hex(T.STATUS.done) .. "+" .. QL.XPText(xp) .. (missing and " +?" or "") .. "|r" .. T.Hex(C.muted) end
			r.sub:SetText(T.Hex(C.muted) .. table.concat(parts, "  ·  ") .. "|r")
			r.sub2:SetText("")
		else
			r.sub:SetText(firstLine)
			r.sub2:SetText(table.concat(lines, "\n"))
		end
		-- the zone of the stop (a quest can be taken, done and handed in in different zones) is a link
		local zone = stop.point and stop.point.map and QL.MapName and QL.MapName(stop.point.map)
		local area = stop.point and stop.point.map and QL.AreaForMap and QL.AreaForMap(stop.point.map)
		if zone and zone ~= "" then
			local label = modern and "" or (T.Hex(C.dim) .. L("Zone") .. " : |r")
			r.zone.normalText = label .. T.Hex(C.accent) .. zone .. "|r"
			r.zone.hoverText = label .. "|cffffffff" .. zone .. "|r"
			r.zone.zoneName, r.zone.area = zone, area
			r.zone.text:SetText(r.zone.normalText)
			r.zone:EnableMouse(area ~= nil)
			r.zone:Show()
		else
			r.zone.area = nil
			r.zone:Hide()
		end
		setRowIcon(r, stop.steps[1])
		r.next:SetText(L("NEXT"))
		r.up:SetEnabled(i > 1 and QL.GuidePlanCanMove(plan, i, i - 1))
		r.down:SetEnabled(i < #stops and QL.GuidePlanCanMove(plan, i, i + 1))
		r.up:SetAlpha(r.up:IsEnabled() and 1 or 0.35)
		r.down:SetAlpha(r.down:IsEnabled() and 1 or 0.35)
		r.controls(false)
		r.ring:SetShown(page.hot == i)
		local pitch = fitRow(r, width, i == 1 and 44 or 0)
		-- the line down to the next stop
		if i < #stops then
			r.rail:ClearAllPoints()
			r.rail:SetPoint("TOP", r.node, "CENTER", 0, -12)
			r.rail:SetHeight(math.max(8, pitch - 24))
			r.rail:Show()
		end
		y = y - pitch
	end
	if #plan.unplaced > 0 then
		page.unplacedHead:ClearAllPoints()
		page.unplacedHead:SetPoint("TOPLEFT", list, "TOPLEFT", 40, y - 6)
		page.unplacedHead:SetText(L("STEPS WITHOUT A KNOWN SPOT"))
		page.unplacedHead:Show()
		y = y - 26
		for _, u in ipairs(plan.unplaced) do
			local r = row("unplaced")
			r.stopIndex, r.stop, r.questId, r.unplaced = nil, nil, u.id, u
			r.node:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.6)
			r.number:SetText("?")
			r.title:SetText(T.Hex(C.dim) .. L(STAGE_VERB[u.stage]) .. ":|r " .. QL.QuestTitle(u.id))
			r.sub:SetText(T.Hex(C.dim) .. L(UNPLACED_WHY[u.why] or "Unknown") .. "|r")
			r.sub2:SetText("")
			r.zone.area = nil
			r.zone:Hide()
			r.controls(false)
			r.ring:Hide()
			setRowIcon(r, { id = u.id, stage = u.stage })
			y = y - fitRow(r, width, 0)
		end
	end
	page.empty:SetShown(#stops == 0 and #plan.unplaced == 0)
	page.list:SetContentHeight(-y + 8)
end

local function drawRegions(ctx)
	if modern then return end -- the regions are on Home
	local T, C = QL.Theme, QL.Theme.C
	local st = stamp(ctx)
	if page.regionStamp ~= st then
		page.regionStamp = st
		page.regionSuggestions = ctx.classFlag and QL.SuggestRegions and QL.SuggestRegions(ctx) or {}
	end
	local suggestions = page.regionSuggestions or {}
	page.regionEmpty:SetText(L(not ctx.classFlag and "Character class is not known yet." or "No suitable regions with known locations."))
	page.regionEmpty:SetShown(#suggestions == 0)
	for i, row in ipairs(page.regions) do
		local s = suggestions[i]
		row.suggestion = s
		if s then
			row.title:SetText((s.here and (T.Hex(C.accent) .. "» |r") or "") .. (QL.AreaName(s.area) or ("#" .. s.area)))
			local bits = { L("%d nearby quests"):format(#s.quests) }
			if (s.classQuests or 0) > 0 then bits[#bits + 1] = L("%d class quests"):format(s.classQuests) end
			if s.lo then bits[#bits + 1] = s.lo == s.hi and L("Lv %d"):format(s.lo) or L("Lv %d–%d"):format(s.lo, s.hi) end
			row.sub:SetText(table.concat(bits, "  ·  "))
			local where = s.here and L("You are here") or (s.dist and ("~" .. QL.FormatDistance(s.dist) .. " " .. L("straight line")) or (s.elsewhere and L("Elsewhere: %s"):format(s.elsewhere) or L("Distance unknown")))
			local xp = (s.xp or 0) > 0 and (QL.XPText(s.xp) .. ((s.xpMissing or 0) > 0 and " +?" or "")) or L("XP unknown")
			row.why:SetText(T.Hex(C.dim) .. where .. "  ·  " .. xp .. "|r")
			row:Show()
		else
			row:Hide()
		end
	end
end

local function drawTray(plan, ctx)
	local T, C = QL.Theme, QL.Theme.C
	local items, seen = {}, {}
	for id in pairs(page.excluded) do
		if QL.QuestStage and QL.QuestStage(id, ctx) then items[#items + 1] = { id = id, removed = true }; seen[id] = true end
	end
	table.sort(items, function(a, b) return a.id < b.id end)
	for _, s in ipairs(plan.spare or {}) do
		if not seen[s.id] then seen[s.id] = true; items[#items + 1] = s end
	end
	for _, r in ipairs(page.trayRows) do r:Hide(); r.questId = nil end
	local y = 0
	for i, it in ipairs(items) do
		local r = page.trayRows[i] or trayRow(i)
		r.questId = it.id
		r.title:SetText((QL.LevelMarkup and (QL.LevelMarkup(it.id, ctx) .. "  ") or "") .. QL.QuestTitle(it.id))
		local bits = {}
		if it.removed then bits[#bits + 1] = T.Hex(T.STATUS.toolow) .. L("Removed") .. "|r" end
		if it.d then bits[#bits + 1] = "~" .. QL.FormatDistance(it.d) end
		if not it.removed then
			bits[#bits + 1] = L(it.logged and "In your log" or "Not taken yet")
			if it.why == "filter" then bits[#bits + 1] = L("left out by the filter") end
		end
		r.sub:SetText(table.concat(bits, "  ·  "))
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.tray.child, "TOPLEFT", 0, y)
		r:Show()
		y = y - 42
	end
	page.trayEmpty:SetText(L("Nothing more around you within the plan's radius."))
	page.trayEmpty:SetShown(#items == 0)
	page.tray:SetContentHeight(math.max(30, -y))
	page.trayItems = items
end

local function drawControls()
	local db = QL.DB()
	local function lit(b, on, text)
		b:SetLabel((on and "✓ " or "") .. text)
		b:SetActive(on)
	end
	lit(page.available, db.adventureAvailable ~= false, L("Not taken yet"))
	lit(page.grey, db.planGrey == true, L("Grey quests"))
	local names = { L("All"), L("Class"), L("Chains") }
	local cur = db.planFilter
	if cur ~= "class" and cur ~= "chain" then cur = false end
	for i, b in ipairs(page.filters) do
		b:SetLabel(names[i])
		b:SetActive(b.value == cur)
	end
	page.stepLevel:Layout(L("Levels above"))
	page.stepCount:Layout(L("Quests"))
	page.stepRadius:Layout(L("Radius"))
	page.generate:SetLabel(L("Refresh"))
	page.update:SetLabel(L("Plan can be updated · Update"))
	page.update:SetShown(page.updateAvailable == true)
end

-- A control of this page was used: its chips and steppers show the new state at once, with
-- "Planning…", and the plan is made on the next frame. (The window's own repaint after a setting
-- change waits half a second, Window.lua schedule, and making the plan takes a moment: the buttons
-- seemed not to answer.)
function QL.AdventureControlsChanged()
	if not page or not page:IsShown() then return end
	local T, C = QL.Theme, QL.Theme.C
	drawControls()
	page.message:SetText(T.Hex(C.dim) .. "·  " .. L("Planning…") .. "|r")
	local function run() if page:IsShown() then QL.RenderWindow(false) end end
	if C_Timer and C_Timer.After then C_Timer.After(0, run) else run() end
end

function QL.RenderAdventure()
	if not page then return end
	local ctx = QL.Context()
	local T, C = QL.Theme, QL.Theme.C
	local _, _, zone = QL.PlayerZone()
	page.title:SetText(modern and L("Plan") or L("My adventure"))
	page.zone:SetText((zone or L("Unknown zone")) .. "  ·  " .. L("Level %d"):format(ctx.level or 0))
	page.start:SetLabel(L("Start guide"))
	page.routes:SetLabel(L("My routes (%d)"):format(QL.RouteCount and QL.RouteCount() or 0))
	page.listHead:SetText(modern and "" or L("THE WAY, STOP BY STOP"))
	if page.options then page.options:SetLabel(L("Options")) end
	page.regionTitle:SetText(L("REGIONS FOR YOUR CLASS"))
	page.regionNote:SetText(L("Quests for your level whose spots lie close together. Hover for what each rests on."))
	page.trayTitle:SetText(L("CAN BE ADDED"))
	page.empty:SetText(modern and L("No quests with known spots within the plan's radius. Widen the radius or the level range under Options.") or L("No quests with known spots within the plan's radius. Widen the radius or the level range above, or open a region on the right."))
	drawControls()
	if QL.DataStatus() ~= "ok" or not QL.IndexReady() then
		page.message:SetText(L("Quest data is not ready yet."))
		page.start:SetEnabled(false)
		for _, r in ipairs(page.rows) do r:Hide(); r.rail:Hide() end
		if page.forecast then page.forecast:Hide() end
		if QL.DataStatus() == "ok" and QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	drawRegions(ctx)
	local plan = currentPlan(ctx)
	drawControls()
	local stale = planStale(plan, ctx)
	local nq = planQuestCount(plan)
	local active = QL.RouteActive and QL.RouteActive()
	local msg
	if plan.reason == "no position" then msg = L("Your position is not known here (an instance?).")
	elseif plan.reason == "no level" then msg = L("Character level is not known yet.")
	elseif #plan.stops == 0 then msg = L("Nothing to plan around you right now.")
	else
		msg = L("%d quests · %d stops"):format(nq, #plan.stops)
		if active then msg = msg .. "  ·  " .. L("a route runs: starting asks to add to it or keep it waiting") end
	end
	page.message:SetText(T.Hex(C.dim) .. "·  " .. msg .. "|r")
	if modern then
		local problem = plan.reason ~= nil or #plan.stops == 0
		page.message:SetShown(problem)
		if problem then
			page.message:ClearAllPoints()
			page.message:SetPoint("TOPLEFT", page.zone, "BOTTOMLEFT", 0, -10)
		end
	end
	-- tiles
	local fc = QL.QuestsForecast and #plan.quests > 0 and QL.QuestsForecast(plan.quests, ctx) or nil
	local xpText = fc and fc.xp > 0 and (QL.FormatNumber(fc.xp) .. (fc.unknown > 0 and " +?" or "")) or "—"
	local tiles = {
		{ tostring(nq), L("quests") },
		{ tostring(#plan.stops), L("stops") },
		{ #plan.stops > 0 and ("~" .. QL.FormatDistance(plan.total or 0)) or "—", L("in all, straight line") },
		{ xpText, L("XP at your level") },
	}
	for i, t in ipairs(page.tiles) do
		t.value:SetText(tiles[i][1])
		t.caption:SetText(tiles[i][2])
	end
	-- the new look: one row of small tags in place of the four boxes and the forecast card
	if modern then
		page.tags = page.tags or {}
		local words = {
			L("%d quests"):format(nq), L("%d stops"):format(#plan.stops),
			(#plan.stops > 0) and ("~" .. QL.FormatDistance(plan.total or 0) .. " " .. L("straight line")) or nil,
			(fc and fc.xp > 0) and (QL.XPText(fc.xp) .. (fc.unknown > 0 and " +?" or "")) or nil,
		}
		if fc and fc.gain and fc.gain.level and fc.gain.startLevel then
			words[5] = L("Lv %d"):format(fc.gain.startLevel) .. " → " .. (fc.gain.approx and "~" or "") .. L("Lv %d"):format(fc.gain.level)
		end
		local x = 0
		for i = 1, 5 do
			local p = page.tags[i]
			if not p then
				p = QL.Theme.Pill(page.hero)
				page.tags[i] = p
			end
			if words[i] then
				p:SetText(words[i], (i == 4 or i == 5) and C.accent or nil)
				p:ClearAllPoints()
				p:SetPoint("TOPLEFT", 32 + x, -86)
				p:Show()
				x = x + p:GetWidth() + 8
			else
				p:Hide()
			end
		end
	end
	if page.forecast and not modern then
		if fc and QL.DB().routeForecast ~= false then
			page.forecast:Set(fc, L("AFTER THIS PLAN"))
			page.forecast:Show()
		else
			page.forecast:Hide()
		end
	end
	local can = #plan.stops > 0 and not stale
	page.start:SetEnabled(can)
	page.start:SetAlpha(can and 1 or 0.5)
	drawTimeline(plan, ctx)
	local ok, err = pcall(drawMap, plan)
	if not ok then QL.Debug("adventure map: " .. tostring(err)) end
	drawTray(plan, ctx)
	if modern and page.trayBtn then
		page.trayBtn:SetLabel(L("Can be added (%d)"):format(#(page.trayItems or {})))
	end
end

-- a plan setting changed (here or on the Options page): made again
local PLAN_SETTINGS = { routeForecast = true, adventureAvailable = true, planLevelAbove = true, routeTurninWait = true,
	planGrey = true, planQuests = true, planRadius = true, planFilter = true }
QL.On("SETTING_CHANGED", function(key)
	if page and PLAN_SETTINGS[key] then
		page.plan, page.edited = nil, false
		-- the region cards only follow the level band (QL.SuggestRegions reads planLevelAbove alone)
		if key == "planLevelAbove" then page.regionStamp = nil end
	end
	if page and (key == "routeLineStyle" or key == "routeLineWidth" or key == "routeLineColorMode" or key == "routeLineColor") then page.mapShown = nil end
end)
QL.Event("PLAYER_LEVEL_UP", function() if page then page.dirty = true end end)
QL.Event("ZONE_CHANGED_NEW_AREA", function() if page then page.dirty = true; page.mapShown = nil end end)
