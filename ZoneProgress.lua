-- QuestLineage: the zone progress window. How much of a zone you have done: a large ring with the
-- share, tiles (done, in your log, to take now, later), the quest XP still to take there (at your
-- level, an estimate), the remaining quests (a click points the arrow) and the done ones (folded).
-- On the right: the zone's map with your quests' pins (ZoneMap.lua in its compact mode).
-- Counts come from QL.ZoneProgress (Zone.lua), the same as the Zones tab's.
-- It opens by itself on entering a zone the first time, and again only once you finished one of its
-- quests since it last showed (per character: QuestLineageDB.zoneSeen[char][area] = done then);
-- opened by itself it fades after 12 s (held while the mouse is on it). By hand: the zone button on
-- the current quest window's QUESTS header, its zone tab, /ql zone. Setting zoneProgressAuto.
--   QL.ShowZoneProgress(area, auto)  QL.CheckZoneProgress(area)  QL.ZoneProgressSeen(area, done)
-- Test hooks QL.zoneProgressWindow, QL.zoneProgressShown.

local ADDON, QL = ...
local L = QL.L
local MEDIA = "Interface\\AddOns\\QuestLineage\\Media\\"

local win
local fill -- below: the level slider redraws the window
local W, H = 900, 620
local LEFT_W = 470 -- the progress and the lists; the zone's map on the right
local RANGE_ALL = 30 -- the slider's right end means "no limit"

-- The level range shown (setting zoneProgressRange: your level +-N, RANGE_ALL = every level): quests
-- you are not yet on and that are outside it leave the map and the REMAINING list. What is in your
-- log (or ready) always stays; so does a quest of unknown level.
function QL.ZoneProgressKeep(row, ctx)
	if row.status == "ready" or row.status == "active" or row.status == "done" then return true end
	local lv = row.level or (QL.QuestLevel and QL.QuestLevel(row.id))
	local me = ctx and tonumber(ctx.level)
	if type(lv) ~= "number" or lv <= 0 or not me then return true end
	local range = tonumber(QL.DB().zoneProgressRange) or RANGE_ALL
	return range >= RANGE_ALL or math.abs(lv - me) <= range
end

local RING_R, SEGMENTS = 62, 72
local ROW_H = 30
local AUTO_LIFE, FADE = 12, 1.5
local foldDone = true -- the done list starts folded (for this session)

local function charKey()
	local name = UnitName and UnitName("player") or "?"
	local realm = GetRealmName and GetRealmName() or "?"
	return tostring(name) .. "-" .. tostring(realm)
end

-- what the window showed last for a zone: its done count (nil: never)
function QL.ZoneProgressSeen(area, done)
	local db = QuestLineageDB
	if type(db) ~= "table" or not area then return nil end
	db.zoneSeen = type(db.zoneSeen) == "table" and db.zoneSeen or {}
	local key = charKey()
	db.zoneSeen[key] = type(db.zoneSeen[key]) == "table" and db.zoneSeen[key] or {}
	if done ~= nil then db.zoneSeen[key][area] = done end
	return db.zoneSeen[key][area]
end

-- The ring ---------------------------------------------------------------------------------------------

local function ringColour(t)
	local C = QL.Theme.C
	local a, b = C.accent, C.accent2
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function drawRing(f, share)
	local C = QL.Theme.C
	local complete = share >= 0.999
	local lit = math.floor(share * SEGMENTS + 0.5)
	local step = 2 * math.pi / SEGMENTS
	for i = 1, SEGMENTS do
		local l = f.ring[i]
		-- from the top, clockwise
		local a1 = math.pi / 2 - (i - 1) * step
		local a2 = a1 - step * 0.72
		l:SetStartPoint("CENTER", f.ringBox, math.cos(a1) * RING_R, math.sin(a1) * RING_R)
		l:SetEndPoint("CENTER", f.ringBox, math.cos(a2) * RING_R, math.sin(a2) * RING_R)
		if i <= lit then
			local c = complete and QL.Theme.STATUS.done or ringColour((i - 1) / math.max(1, SEGMENTS - 1))
			l:SetColorTexture(c[1], c[2], c[3], 1)
		else
			l:SetColorTexture(1, 1, 1, 0.08)
		end
		l:Show()
	end
end

-- Rows -------------------------------------------------------------------------------------------------

local function newRow(parent)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	r.dot = r:CreateTexture(nil, "ARTWORK")
	r.dot:SetTexture(MEDIA .. "disc")
	r.dot:SetSize(8, 8)
	r.dot:SetPoint("LEFT", 8, 0)
	r.title = T.Text(r, 12, C.text, nil, true)
	r.title:SetPoint("LEFT", r, "LEFT", 24, 0)
	r.title:SetPoint("RIGHT", r, "RIGHT", -120, 0)
	r.right = T.Text(r, 10, C.muted)
	r.right:SetPoint("RIGHT", r, "RIGHT", -8, 0)
	r.right:SetJustifyH("RIGHT")
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnEnter", function(self)
		T.Color(self.bg, C.rowHover)
		if self.questId and QL.FillQuestTooltip then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			QL.FillQuestTooltip(tip, self.questId)
			tip:AddLine(L(self.isDone and "Right-click: open" or "Click: point the arrow · Right-click: open"), 0.5, 0.5, 0.5)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self) T.Color(self.bg, { 0, 0, 0, 0 }); QL.Tip():Hide() end)
	r:SetScript("OnClick", function(self, button)
		if not self.questId then return end
		if button == "RightButton" then
			if QL.Open then QL.Open(self.questId) end
		elseif not self.isDone and QL.SetArrowTarget then
			QL.SetArrowTarget(self.questId)
		end
	end)
	return r
end

local function newHeading(parent)
	local T, C = QL.Theme, QL.Theme.C
	local h = CreateFrame("Button", nil, parent)
	h:SetHeight(28)
	h.text = T.Text(h, 10, C.accent, nil, true)
	h.text:SetPoint("BOTTOMLEFT", 2, 7)
	h.line = h:CreateTexture(nil, "BORDER")
	h.line:SetTexture(T.WHITE)
	h.line:SetHeight(1)
	h.line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
	h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
	T.Color(h.line, C.lineSoft)
	return h
end

-- The window -------------------------------------------------------------------------------------------

local function tile(parent)
	local T, C = QL.Theme, QL.Theme.C
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(118, 58)
	T.Fill(t, C.card)
	T.Border(t, C.lineSoft)
	t.bar = t:CreateTexture(nil, "ARTWORK")
	t.bar:SetTexture(T.WHITE)
	t.bar:SetWidth(3)
	t.bar:SetPoint("TOPLEFT"); t.bar:SetPoint("BOTTOMLEFT")
	t.value = T.Text(t, 20, C.text, nil, true)
	t.value:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -8)
	t.caption = T.Text(t, 10, C.dim)
	t.caption:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 12, 8)
	t.caption:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -6, 8)
	return t
end

local function build()
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageZoneProgress", UIParent)
	f:SetSize(W, H)
	local pt = QL.DB().zoneProgressPoint
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("CENTER", 0, 40)
	end
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then
			QL.DB().zoneProgressPoint = { left, top }
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
	end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	local stripe = f:CreateTexture(nil, "ARTWORK")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	f.kicker = T.Text(f, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -18)
	f.title = T.Text(f, 22, C.text, nil, true)
	f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -34)
	f.title:SetPoint("TOPRIGHT", f, "TOPLEFT", LEFT_W, -34)
	f.band = T.Text(f, 12, C.muted, nil, true)
	f.band:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -64)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	-- the Blizzard theme: the game's frame edge, "ZONE PROGRESS" in the gold plaque, the game's close
	-- button; above the zone map's pins (70 levels up)
	f.stripe = stripe
	T.SkinWindow(f, { hide = { stripe }, close = f.close, titleFs = f.kicker, glow = C.accent, level = 70 })
	-- the ring
	f.ringBox = CreateFrame("Frame", nil, f)
	f.ringBox:SetSize(RING_R * 2 + 16, RING_R * 2 + 16)
	f.ringBox:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -92)
	f.ring = {}
	for i = 1, SEGMENTS do
		local l = f.ringBox:CreateLine(nil, "ARTWORK")
		l:SetThickness(9)
		f.ring[i] = l
	end
	f.pct = T.Text(f.ringBox, 30, C.text, nil, true)
	f.pct:SetPoint("CENTER", f.ringBox, "CENTER", 0, 8)
	f.pct:SetJustifyH("CENTER")
	f.count = T.Text(f.ringBox, 12, C.muted, nil, true)
	f.count:SetPoint("TOP", f.pct, "BOTTOM", 0, -4)
	f.count:SetJustifyH("CENTER")
	-- the tiles, 2 x 2 beside the ring
	f.tiles = {}
	for i = 1, 4 do
		local t = tile(f)
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		t:SetPoint("TOPLEFT", f, "TOPLEFT", 186 + col * 128, -100 - row * 68)
		f.tiles[i] = t
	end
	f.xp = T.Text(f, 11, C.muted)
	f.xp:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -250)
	f.xp:SetPoint("TOPRIGHT", f, "TOPLEFT", LEFT_W, -250)
	f.xp:SetJustifyH("LEFT")
	if f.xp.SetWordWrap then f.xp:SetWordWrap(true) end
	-- the lists
	f.scroll = T.Scroll(f)
	f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -284)
	f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", LEFT_W, 36)
	f.rows, f.heads = {}, {}
	f.note = T.Text(f, 10, C.dim)
	f.note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 13)
	f.note:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", LEFT_W, 13)
	-- the zone's map on the right: the art, your quests' pins, you
	f.mapBox = CreateFrame("Frame", nil, f)
	f.mapBox:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT_W + 20, -92)
	f.mapBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 132)
	if QL.ZoneMap and QL.ZoneMap.New then
		local ok, m = pcall(QL.ZoneMap.New, f.mapBox, { compact = true })
		if ok then
			f.map = m
			m.keep = function(row) return QL.ZoneProgressKeep(row, QL.Context()) end
		end
	end
	-- under the map: how far below and above your level the quests shown reach
	f.sliders = {}
	local function levelSlider(key, x, min, max, label)
		local sl = CreateFrame("Slider", nil, f)
		sl:SetOrientation("HORIZONTAL")
		sl:SetSize(150, 16)
		sl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 96)
		sl:SetMinMaxValues(min, max)
		sl:SetValueStep(1)
		if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
		sl:EnableMouse(true)
		local track = sl:CreateTexture(nil, "BACKGROUND")
		track:SetTexture(T.WHITE)
		track:SetPoint("LEFT"); track:SetPoint("RIGHT")
		track:SetHeight(4)
		track:SetVertexColor(T.Wash(0.18))
		sl.fill = sl:CreateTexture(nil, "ARTWORK")
		sl.fill:SetTexture(T.WHITE)
		sl.fill:SetPoint("LEFT")
		sl.fill:SetSize(1, 4)
		local ac = C.accent
		sl.fill:SetVertexColor(ac[1], ac[2], ac[3], 1)
		sl:SetThumbTexture(MEDIA .. "disc")
		local thumb = sl.GetThumbTexture and sl:GetThumbTexture()
		if type(thumb) == "table" then thumb:SetSize(13, 13); thumb:SetVertexColor(0.95, 0.97, 1, 1) end
		if sl.SetHitRectInsets then sl:SetHitRectInsets(0, 0, -8, -8) end
		sl.text = T.Text(f, 10, C.muted)
		sl.text:SetPoint("BOTTOMLEFT", sl, "TOPLEFT", 0, 6)
		sl.key, sl.min, sl.max, sl.label = key, min, max, label
		sl:SetScript("OnValueChanged", function(self, v)
			v = math.floor((tonumber(v) or max) + 0.5)
			self.fill:SetWidth(math.max(1, (self:GetWidth() or 150) * ((v - min) / (max - min))))
			if self.quiet then return end
			QL.Set(self.key, v)
			if win and win:IsShown() and win.area then
				fill(win.area)
				win.sweep = 1
				drawRing(win, win.share or 0)
			end
		end)
		f.sliders[#f.sliders + 1] = sl
		return sl
	end
	f.rangeSlider = levelSlider("zoneProgressRange", LEFT_W + 20, 0, RANGE_ALL, "Levels around yours")
	f.rangeSlider:SetWidth(230)
	-- under the map: what the pins mean, and the world map
	f.legend = {}
	local legend = { { "ready", "Ready to hand in" }, { "active", "In your log" }, { "available", "To take now" }, { "toolow", "Later" } }
	local lx = LEFT_W + 20
	for i, e in ipairs(legend) do
		local dot = f:CreateTexture(nil, "ARTWORK")
		dot:SetTexture(MEDIA .. "disc")
		dot:SetSize(9, 9)
		local txt = T.Text(f, 10, C.muted)
		f.legend[i] = { key = e[1], label = e[2], dot = dot, text = txt }
	end
	f.worldBtn = T.Button(f, 190, 26)
	f.worldBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 12)
	f.worldBtn:SetScript("OnClick", function()
		if f.area and QL.OpenZoneOnWorldMap then QL.OpenZoneOnWorldMap(f.area) end
	end)
	f.note:SetJustifyH("LEFT")
	-- the ring sweeps in; an auto-opened window fades after a while (held while the mouse is on it)
	f.clock = 0
	f:SetScript("OnUpdate", function(self, elapsed)
		elapsed = elapsed or 0
		if self.sweep and self.sweep < 1 then
			self.sweep = math.min(1, self.sweep + elapsed / 0.6)
			local k = 1 - (1 - self.sweep) ^ 3
			drawRing(self, (self.share or 0) * k)
		end
		if self.auto then
			if self.IsMouseOver and self:IsMouseOver() == true then self.life = 0; self:SetAlpha(1); return end
			self.life = (self.life or 0) + elapsed
			if self.life > AUTO_LIFE then
				local a = 1 - (self.life - AUTO_LIFE) / FADE
				if a <= 0 then self:Hide(); self:SetAlpha(1) else self:SetAlpha(a) end
			end
		end
	end)
	if QL.Theme.RewriteOnFirstShow then QL.Theme.RewriteOnFirstShow(f) end
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageZoneProgress") end
	f:Hide()
	return f
end

function fill(area)
	local T, C = QL.Theme, QL.Theme.C
	local f = win
	local ctx = QL.Context()
	local z = QL.ZoneProgress(area, ctx)
	f.area = area
	for _, r in ipairs(f.rows) do r:Hide() end
	for _, h in ipairs(f.heads) do h:Hide() end
	f.kicker:SetText(L("ZONE PROGRESS"))
	QL.Theme.RefreshWindowSkin(f)
	if not z then
		f.title:SetText(QL.AreaName and QL.AreaName(area) or L("Unknown zone"))
		f.band:SetText("")
		f.share = 0
		drawRing(f, 0)
		f.pct:SetText("—")
		f.count:SetText("")
		for _, t in ipairs(f.tiles) do t:Hide() end
		f.xp:SetText(L("No quests for your character here."))
		f.note:SetText("")
		f.scroll:SetContentHeight(10)
		QL.zoneProgressShown = { area = area, none = true }
		return
	end
	f.title:SetText(z.name)
	if z.minLevel then
		local band = z.minLevel == z.maxLevel and L("Lv %d"):format(z.minLevel) or L("Lv %d–%d"):format(z.minLevel, z.maxLevel)
		local c = QL.ZoneBand and select(1, QL.ZoneBand(z.minLevel, z.maxLevel, ctx.level)) or C.muted
		f.band:SetText(T.Hex(type(c) == "table" and c or C.muted) .. band .. "|r")
	else
		f.band:SetText("")
	end
	-- the ring
	f.share = z.done / z.total
	f.sweep = 0
	drawRing(f, 0)
	f.pct:SetText((z.percent >= 100 and T.Hex(T.STATUS.done) or "") .. "%" .. z.percent .. (z.percent >= 100 and "|r" or ""))
	if not QL.UseTurkish() then f.pct:SetText((z.percent >= 100 and T.Hex(T.STATUS.done) or "") .. z.percent .. "%" .. (z.percent >= 100 and "|r" or "")) end
	f.count:SetText(L("%d/%d done"):format(z.done, z.total))
	-- the tiles
	local S = T.STATUS
	local tiles = {
		{ z.done, "Done", S.done }, { z.active, "In your log", S.active },
		{ z.available, "To take now", S.available }, { z.later, "Later", S.locked },
	}
	for i, d in ipairs(tiles) do
		local t = f.tiles[i]
		t.value:SetText(tostring(d[1]))
		t.value:SetTextColor(d[3][1], d[3][2], d[3][3], 1)
		t.caption:SetText(L(d[2]))
		t.bar:SetVertexColor(d[3][1], d[3][2], d[3][3], 1)
		t:Show()
	end
	-- the XP still to take here
	if z.percent >= 100 then
		f.xp:SetText(T.Hex(S.done) .. L("Zone complete!") .. "|r  " .. L("Every quest here is done."))
	elseif z.xp > 0 or z.xpMissing > 0 then
		local xp = QL.XPText and QL.XPText(z.xp) or tostring(z.xp)
		f.xp:SetText(T.Hex(C.accent) .. "+" .. xp .. (z.xpMissing > 0 and " +?" or "") .. "|r  " .. L("still to take here (at your level, quest XP only: an estimate)"))
	else
		f.xp:SetText(L("Nothing to take here right now: the rest comes later."))
	end
	-- the lists
	local y, ri, hi = 0, 0, 0
	local width = LEFT_W - 16 - 8
	local function heading(text, onClick)
		hi = hi + 1
		local h = f.heads[hi]
		if not h then h = newHeading(f.scroll.child); f.heads[hi] = h end
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", f.scroll.child, "TOPLEFT", 0, -y); h:SetWidth(width)
		h.text:SetText(text)
		h:SetScript("OnClick", onClick)
		h:Show()
		y = y + 28
	end
	local function row(e, done)
		ri = ri + 1
		local r = f.rows[ri]
		if not r then r = newRow(f.scroll.child); f.rows[ri] = r end
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", f.scroll.child, "TOPLEFT", 0, -y); r:SetWidth(width)
		r.questId, r.isDone = e.id, done
		local s = done and S.done or (S[e.status] or S.locked)
		r.dot:SetVertexColor(s[1], s[2], s[3], 1)
		local lvl = QL.LevelMarkup and QL.LevelMarkup(e.id, ctx) or (e.level and tostring(e.level)) or ""
		r.title:SetText((done and (T.Hex(S.done) .. "✓ |r") or "") .. (lvl ~= "" and (lvl .. "  ") or "") .. QL.QuestTitle(e.id))
		r.title:SetTextColor(unpack(done and C.muted or C.text))
		local right = ""
		if not done then
			right = T.Hex(s) .. (QL.StatusLabel and QL.StatusLabel(e.id, e.status, ctx) or "") .. "|r"
			local d = (e.status == "active" or e.status == "ready" or e.status == "available") and QL.DistanceText and QL.DistanceText(e.id, ctx)
			if d then right = d .. "  ·  " .. right end
		end
		r.right:SetText(right)
		r:SetAlpha(done and 0.7 or 1)
		r:Show()
		y = y + ROW_H
	end
	local shown = {}
	for _, e in ipairs(z.remaining) do if QL.ZoneProgressKeep(e, ctx) then shown[#shown + 1] = e end end
	heading(L("REMAINING") .. "  ·  " .. (#shown == #z.remaining and tostring(#shown) or (#shown .. " / " .. #z.remaining)))
	for _, e in ipairs(shown) do row(e, false) end
	if #shown == 0 then y = y + 4 end
	y = y + 8
	heading((foldDone and "+ " or "– ") .. L("DONE") .. "  ·  " .. #z.finished, function()
		foldDone = not foldDone
		fill(f.area)
		f.sweep = 1
		drawRing(f, f.share)
	end)
	if not foldDone then
		for _, e in ipairs(z.finished) do row(e, true) end
	end
	f.scroll:SetContentHeight(y + 8)
	-- the map and its legend
	if f.map then
		local okM, errM = pcall(f.map.Show, f.map, area, ctx, nil, true)
		if not okM then QL.Debug("zone progress map: " .. tostring(errM)) end
	end
	local lx = LEFT_W + 20
	for _, e in ipairs(f.legend) do
		local c = (T.STATUS[e.key] or S.locked)
		if e.key == "toolow" then c = S.toolow or S.locked end
		e.dot:SetVertexColor(c[1], c[2], c[3], 1)
		e.dot:ClearAllPoints()
		e.dot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", lx, 66)
		e.text:SetText(L(e.label))
		e.text:ClearAllPoints()
		e.text:SetPoint("LEFT", e.dot, "RIGHT", 5, 0)
		lx = lx + 9 + 5 + (e.text:GetStringWidth() or 60) + 16
	end
	for _, sl in ipairs(f.sliders) do
		local v = tonumber(QL.DB()[sl.key]) or sl.max
		sl.quiet = true
		sl:SetValue(v)
		sl.quiet = nil
		local word = v >= sl.max and L("all") or ("±" .. v)
		sl.text:SetText(L(sl.label) .. ": " .. T.Hex(C.text) .. word .. "|r")
	end
	f.worldBtn:SetLabel(L("Open on the world map"))
	f.note:SetText(f.auto and L("It fades in a moment; it stays while the mouse is on it.") or L("Click a quest: the arrow points at it · Right-click: open it"))
	QL.zoneProgressShown = { area = area, done = z.done, total = z.total, percent = z.percent, remaining = #z.remaining, finished = #z.finished }
end

-- Show the window for a zone (default: where you stand). auto: opened by itself (fades).
function QL.ShowZoneProgress(area, auto)
	if not CreateFrame then return nil end
	area = area or (QL.PlayerZone and QL.PlayerZone())
	if not area then
		QL.Print(L("Your zone is not known here."), "info")
		return nil
	end
	if not win then win = build() end
	win.auto = auto and true or false
	win.life = 0
	win:SetAlpha(1)
	local ok, err = pcall(fill, area)
	if not ok then QL.Debug("zone progress: " .. tostring(err)) end
	win:Show()
	QL.zoneProgressWindow = win
	-- what it showed: shown again only once a quest here is done
	local z = QL.ZoneProgress(area, QL.Context())
	if z then QL.ZoneProgressSeen(area, z.done) end
	return win
end

function QL.ToggleZoneProgress()
	if win and win:IsShown() then win:Hide() else QL.ShowZoneProgress(nil, false) end
end

-- Auto: the first visit to a zone, or a quest done there since it last showed.
local pendingArea
function QL.CheckZoneProgress(area)
	if QL.DB().zoneProgressAuto == false then return false end
	area = area or (QL.PlayerZone and QL.PlayerZone())
	if not area or (QL.IndexReady and not QL.IndexReady()) then return false end
	if UnitOnTaxi and UnitOnTaxi("player") then return false end
	-- a new player's first-run tour comes first (it starts 4 s after login): two windows at once is
	-- the confusion; the next zone change shows the progress as usual
	if type(QuestLineageDB) == "table" and not QuestLineageDB.tourDone then return false end
	if QL.tourShown then return false end
	-- the quests-to-hand-in window opens on this city entry (TurnIns.lua): one window at a time
	if QL.TurnInsWouldShow and QL.TurnInsWouldShow() then return false end
	if win and win:IsShown() and not win.auto then return false end -- opened by hand: leave it
	local z = QL.ZoneProgress(area, QL.Context())
	if not z then return false end
	local seen = QL.ZoneProgressSeen(area)
	if seen ~= nil and z.done <= seen then return false end
	if InCombatLockdown and InCombatLockdown() then pendingArea = area; return false end
	QL.ShowZoneProgress(area, true)
	return true
end

local function soon()
	local area = QL.PlayerZone and QL.PlayerZone()
	local function go()
		-- still there (no flicker at a border)
		if area and QL.PlayerZone and QL.PlayerZone() == area then pcall(QL.CheckZoneProgress, area) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(2, go) else go() end
end

local entered = false
QL.Event("ZONE_CHANGED_NEW_AREA", soon)
QL.Event("PLAYER_ENTERING_WORLD", function()
	if entered then return end
	entered = true
	if QL.WhenIndexed then QL.WhenIndexed(function() soon() end) else soon() end
end)
QL.Event("PLAYER_REGEN_ENABLED", function()
	if pendingArea then
		local a = pendingArea
		pendingArea = nil
		if QL.PlayerZone and QL.PlayerZone() == a then pcall(QL.CheckZoneProgress, a) end
	end
end)
-- the quest log changed while it is open: count again
QL.On("STATE_CHANGED", function()
	if win and win:IsShown() and win.area then
		local keepAuto = win.auto
		pcall(fill, win.area)
		win.sweep = 1
		drawRing(win, win.share or 0)
		win.auto = keepAuto
	end
end)

-- the language changed: write the open window again in it
QL.On("SETTING_CHANGED", function(key)
	if key ~= "lang" or not (win and win:IsShown() and win.area) then return end
	local keepAuto = win.auto
	pcall(fill, win.area)
	win.sweep = 1
	drawRing(win, win.share or 0)
	win.auto = keepAuto
end)
