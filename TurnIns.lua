-- Quests to hand in here: walking into a capital city opens a small window of the quests in your log
-- that are ready and whose turn-in person stands in that city, nearest first, each with a "Go" button
-- that points the arrow at them (the way then shows on the maps as for any quest). The list needs no
-- trip to the quest log. By hand: /ql teslim | handin (any zone: the ready quests handed in on your map).
--
-- Auto (setting turnInsAuto, on): after ZONE_CHANGED_NEW_AREA / PLAYER_ENTERING_WORLD (not a /reload),
-- 2.5 s later and still there, in one of the six capitals; once per visit (the city is remembered until
-- you leave it); not on a taxi, dead, in combat (held until it ends), over the tour or What's new;
-- nothing when no ready quest is handed in there. The zone progress window steps aside for that entry
-- (QL.TurnInsWouldShow). The window closes by itself when the last quest is handed in or you leave.
--   QL.IsCityMap(uiMap)  QL.TurnInsHere(ctx, uiMap, anyMap) -> { {id, who, dist}, ... }
--   QL.ShowTurnIns(auto, manual)  QL.ToggleTurnIns()  QL.CheckTurnIns(map)  QL.TurnInsWouldShow()
--   test hooks QL.turnInsWindow, QL.turnInsShown, QL.TurnInsReset()

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

-- Stormwind, Orgrimmar, Ironforge, Thunder Bluff, Darnassus, Undercity
local CITY_MAPS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local W, ROW_H, MAX_ROWS = 460, 60, 7
local win
local lastCity -- the capital the player is in and was told about (or reloaded in)

function QL.IsCityMap(uiMap) return CITY_MAPS[uiMap] == true end

local function playerMap()
	if not QL.PlayerZone then return nil end
	local _, uiMap, name = QL.PlayerZone()
	return uiMap, name
end

-- The ready quests of the log handed in on uiMap, nearest first. A capital only, unless anyMap.
function QL.TurnInsHere(ctx, uiMap, anyMap)
	local out = {}
	if type(uiMap) ~= "number" or not (anyMap or CITY_MAPS[uiMap]) then return out end
	ctx = ctx or QL.Context()
	local area = QL.AreaForMap and QL.AreaForMap(uiMap)
	for id in pairs(ctx.complete or {}) do
		if (not ctx.log or ctx.log[id]) and QL.QuestStageTarget then
			local t = QL.QuestStageTarget(id, "turnin")
			local here = false
			for _, p in ipairs(t and t.points or {}) do
				if p.map == uiMap or (area and QL.AreaForMap and QL.AreaForMap(p.map) == area) then here = true; break end
			end
			if here then
				out[#out + 1] = { id = id, who = QL.QuestFinisher and QL.QuestFinisher(id) or nil, dist = QL.QuestDistance and QL.QuestDistance(id, ctx) or nil }
			end
		end
	end
	table.sort(out, function(a, b)
		if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
		if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)
	return out
end

-- The window -------------------------------------------------------------------------------------------

local function savePoint(f)
	local left, top = f:GetLeft(), f:GetTop()
	if left and top then QL.DB().turnInsPoint = { left, top } end
end

local function go(id)
	if QL.SetArrowTarget then QL.SetArrowTarget(id) end
end

local function row(f, i)
	local T, C = QL.Theme, QL.Theme.C
	local r = f.rows[i]
	if r then return r end
	r = CreateFrame("Button", "QuestLineageTurnInsRow" .. i, f.list.child)
	r:SetHeight(ROW_H - 4)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.edge = r:CreateTexture(nil, "ARTWORK")
	r.edge:SetTexture(T.WHITE)
	r.edge:SetPoint("TOPLEFT"); r.edge:SetPoint("BOTTOMLEFT")
	r.edge:SetWidth(3)
	local g = T.STATUS.done
	r.edge:SetVertexColor(g[1], g[2], g[3], 0.9)
	r.go = T.Button(r, 86, 28)
	r.go:SetPoint("RIGHT", -10, 0)
	r.title = T.Text(r, 13, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 14, -11); r.title:SetPoint("RIGHT", r.go, "LEFT", -10, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -6); r.sub:SetPoint("RIGHT", r.go, "LEFT", -10, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then
			if QL.Open then QL.Open(self.questId) end
		else
			go(self.questId)
		end
	end)
	r.go:SetScript("OnClick", function() if r.questId then go(r.questId) end end)
	r:SetScript("OnEnter", function(self)
		if not self.active then T.Color(self.bg, C.rowHover) end
		local tip = QL.Tip()
		tip:SetOwner(self, "ANCHOR_SIDE", f)
		if QL.FillQuestTooltip then QL.FillQuestTooltip(tip, self.questId) end
		tip:AddLine(L("Click: point the arrow · Right-click: open in QuestLineage"), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		T.Color(self.bg, self.active and C.rowActive or { 0, 0, 0, 0 })
		QL.Tip():Hide()
	end)
	f.rows[i] = r
	return r
end

local function build()
	if win or not (CreateFrame and UIParent) then return win end
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageTurnIns", UIParent)
	win = f
	f:SetSize(W, 200)
	local pt = QL.DB().turnInsPoint
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("CENTER", 0, 60)
	end
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint(self) end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	local stripe = f:CreateTexture(nil, "OVERLAY")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	f.stripe = stripe
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	f.kicker = T.Text(f, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 18, -18)
	f.heading = T.Text(f, 17, C.text, nil, true)
	f.heading:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -6)
	f.heading:SetPoint("RIGHT", f, "RIGHT", -40, 0)
	f.heading:SetJustifyH("LEFT")
	f.note = T.Text(f, 11, C.muted)
	f.note:SetPoint("TOPLEFT", f.heading, "BOTTOMLEFT", 0, -6)
	f.note:SetPoint("RIGHT", f, "RIGHT", -20, 0)
	f.note:SetJustifyH("LEFT")
	if f.note.SetWordWrap then f.note:SetWordWrap(false) end
	f.list = T.Scroll(f)
	f.list:SetPoint("TOPLEFT", 12, -92)
	f.list:SetPoint("BOTTOMRIGHT", -12, 14)
	f.rows = {}
	T.SkinWindow(f, { hide = { stripe }, close = f.close, titleFs = f.kicker, glow = C.accent, level = 20 })
	f:Hide()
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageTurnIns") end
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	QL.turnInsWindow = f
	return f
end

-- Draw the list for f.map; true when there is something to show.
local function fill()
	local f = win
	if not f then return false end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local list = QL.TurnInsHere(ctx, f.map, true)
	local _, name = playerMap()
	f.kicker:SetText(L("HAND-IN TIME") .. (f.place and ("  ·  " .. f.place) or ""):upper())
	T.RefreshWindowSkin(f)
	f.heading:SetText(#list == 1 and L("1 quest to hand in here") or L("%d quests to hand in here"):format(#list))
	f.note:SetText(L("Go points the arrow at who takes the quest · Right-click a row to open it"))
	local pointed = QL.ArrowQuest and QL.ArrowQuest()
	local y = 0
	for i, e in ipairs(list) do
		local r = row(f, i)
		r.questId = e.id
		r.active = e.id == pointed
		T.Color(r.bg, r.active and C.rowActive or { 0, 0, 0, 0 })
		local level = QL.QuestLevel and QL.QuestLevel(e.id)
		r.title:SetText((level and (T.Hex(C.dim) .. "[" .. level .. "]|r ") or "") .. QL.QuestTitle(e.id))
		local tc = QL.TitleColor and QL.TitleColor(e.id, ctx)
		if tc then r.title:SetTextColor(tc[1], tc[2], tc[3], 1) else r.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end
		local parts = {}
		parts[#parts + 1] = e.who and e.who.name or L("Hand in")
		if e.dist and QL.FormatDistance then parts[#parts + 1] = QL.FormatDistance(e.dist) end
		r.sub:SetText(table.concat(parts, "  ·  "))
		r.go:SetLabel(r.active and L("Pointing") or L("Go"))
		r.go:SetActive(r.active and true or false)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", f.list.child, "TOPLEFT", 0, y)
		r:SetWidth(W - 24 - 14)
		r:Show()
		y = y - ROW_H
	end
	for i = #list + 1, #f.rows do f.rows[i]:Hide(); f.rows[i].questId = nil end
	f.list:SetContentHeight(math.max(1, -y))
	local rows = math.min(#list, MAX_ROWS)
	f:SetHeight(92 + math.max(1, rows) * ROW_H + 14)
	QL.turnInsShown = { map = f.map, name = f.place or name, count = #list, ids = (function() local t = {}; for _, e in ipairs(list) do t[#t + 1] = e.id end; return t end)() }
	return #list > 0
end

-- Open the window for where you stand. auto: opened by itself; manual: any zone, and a message when nothing.
function QL.ShowTurnIns(auto, manual)
	if not CreateFrame then return nil end
	local uiMap, name = playerMap()
	if not uiMap then
		if manual then QL.Print(L("Your zone is not known here."), "info") end
		return nil
	end
	local list = QL.TurnInsHere(QL.Context(), uiMap, manual)
	if #list == 0 then
		if manual then QL.Print(L("Nothing to hand in here."), "info") end
		return nil
	end
	local f = build()
	if not f then return nil end
	f.map, f.place, f.auto = uiMap, name, auto and true or false
	fill()
	f:Show()
	return f
end

function QL.ToggleTurnIns()
	if win and win:IsShown() then win:Hide() else QL.ShowTurnIns(false, true) end
end

-- Auto ----------------------------------------------------------------------------------------------------

local pending

local function blocked()
	if QL.IndexReady and not QL.IndexReady() then return true end
	if UnitOnTaxi and UnitOnTaxi("player") then return true end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return true end
	if type(QuestLineageDB) == "table" and not QuestLineageDB.tourDone then return true end
	if QL.tourShown then return true end
	if QL.whatsNewWindow and QL.whatsNewWindow.IsShown and QL.whatsNewWindow:IsShown() then return true end
	return false
end

-- Would the entry into this city open the window? (the zone progress window steps aside then)
function QL.TurnInsWouldShow()
	if QL.DB().turnInsAuto == false then return false end
	local uiMap = playerMap()
	if not uiMap or not CITY_MAPS[uiMap] or uiMap == lastCity then return false end
	return #QL.TurnInsHere(QL.Context(), uiMap) > 0
end

function QL.CheckTurnIns(uiMap)
	uiMap = uiMap or playerMap()
	if not uiMap then return false end
	if not CITY_MAPS[uiMap] then lastCity = nil; return false end
	if lastCity == uiMap or QL.DB().turnInsAuto == false then return false end
	if blocked() then return false end
	if InCombatLockdown and InCombatLockdown() then pending = uiMap; return false end
	lastCity = uiMap
	return QL.ShowTurnIns(true, false) ~= nil
end

function QL.TurnInsReset() lastCity, pending = nil, nil end

local function soon(reload)
	local uiMap = playerMap()
	-- a /reload inside a city is no arrival: remembered, not shown
	if reload then lastCity = uiMap and CITY_MAPS[uiMap] and uiMap or nil; return end
	local function check()
		local now = playerMap()
		if now ~= uiMap then return end -- still there (no flicker at a border)
		pcall(QL.CheckTurnIns, now)
	end
	if C_Timer and C_Timer.After then C_Timer.After(2.5, check) else check() end
end

QL.Event("ZONE_CHANGED_NEW_AREA", function()
	-- leaving the city: the window goes, the next arrival counts again
	local uiMap = playerMap()
	if win and win:IsShown() and win.map ~= uiMap then win:Hide() end
	if uiMap and not CITY_MAPS[uiMap] then lastCity = nil end
	soon(false)
end)
QL.Event("PLAYER_ENTERING_WORLD", function(_, isInitial, isReload)
	local function go() soon(isReload and true or false) end
	if isReload then go() elseif QL.WhenIndexed then QL.WhenIndexed(go) else go() end
end)
QL.Event("PLAYER_REGEN_ENABLED", function()
	if pending then
		local m = pending
		pending = nil
		if playerMap() == m then pcall(QL.CheckTurnIns, m) end
	end
end)

-- a quest handed in (or taken, or dropped): count again; the last one handed in closes the window
QL.On("STATE_CHANGED", function()
	if win and win:IsShown() then
		local ok, any = pcall(fill)
		if ok and not any then win:Hide() end
	end
end)
QL.On("ARROW_CHANGED", function() if win and win:IsShown() then pcall(fill) end end)
QL.On("SETTING_CHANGED", function(key) if key == "lang" and win and win:IsShown() then pcall(fill) end end)
