-- Notifications: QuestLineage's results and errors as small cards instead of chat lines.
--
--   ┃ ● QuestLineage                ×
--   ┃   Route complete.
--
-- A card slides in, stays about five seconds (longer for errors; hovering holds it), then fades.
-- Up to four stack downward from the anchor, newest on top; a click closes one. The colour of the
-- side bar and the dot says the kind: info (accent), success (green), warn (orange), error (red).
-- Drag any card to move the stack (toastPoint). Setting toasts: off sends messages to the chat.
--
--   QL.Toast(text, kind, opts)   opts = { head = "header text", onClick = function, life = seconds,
--                                         icon = texture path or id, crop = true (an item icon) }
--   kind "quest" (violet) is for the other-quest hints (Nearby.lua): a click runs onClick.
--   opts.sticky = true: the card never closes by itself (a click on its x, a right click or a button
--   closes it). opts.buttons = { { label, onClick, primary, keep }, ... } (two at most) puts buttons along
--   the bottom; a card with buttons ignores a left click on its body (the buttons act) and gets a real x.
--   opts.rows = { { icon, crop, title, sub, color = {r,g,b} }, ... } puts one line per entry instead of
--   the text: a picture, the title (in its colour) and a muted line under it; opts.foot = a last small
--   line under the rows.

local _, QL = ...

local W = 300
local ROW_H = 38
local MAX = 4
local LIFE = { info = 5, success = 5, warn = 6, error = 9, quest = 8 }
local FADE, SLIDE = 0.35, 0.22

local anchor
local cards, pool = {}, {}

local function kindColor(kind)
	local T, C = QL.Theme, QL.Theme.HUD
	if kind == "success" then return T.STATUS.done end
	if kind == "warn" then return QL.DIFFICULTY and QL.DIFFICULTY.hard or { 0.98, 0.57, 0.24 } end
	if kind == "error" then return C.danger end
	if kind == "quest" then return C.accent2 end
	return C.accent
end

local function savePoint()
	local point, _, relPoint, x, y = anchor:GetPoint(1)
	QL.DB().toastPoint = { point, relPoint, x, y }
end

local function buildAnchor()
	anchor = CreateFrame("Frame", "QuestLineageToasts", UIParent)
	T.NoScale(anchor)
	anchor:SetSize(W, 10)
	local p = QL.DB().toastPoint
	if type(p) == "table" and p[1] then
		anchor:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		anchor:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -200)
	end
	anchor:SetFrameStrata("DIALOG")
	anchor:SetMovable(true)
	anchor:SetClampedToScreen(true)
end

local function layout()
	local y = 0
	for _, c in ipairs(cards) do
		c.targetY = y
		y = y - c:GetHeight() - 6
	end
end

local function remove(card)
	for i, c in ipairs(cards) do
		if c == card then table.remove(cards, i); break end
	end
	card:Hide()
	card:SetScript("OnUpdate", nil)
	pool[#pool + 1] = card
	layout()
end

local function newCard()
	local T, C = QL.Theme, QL.Theme.HUD
	local card = table.remove(pool)
	if card then return card end
	card = CreateFrame("Button", nil, anchor)
	card:SetWidth(W)
	card.fill = T.Fill(card, { QL.Theme.PanelA(0.95) })
	T.Border(card, C.line)
	card.bar = card:CreateTexture(nil, "ARTWORK")
	card.bar:SetTexture(T.WHITE)
	card.bar:SetPoint("TOPLEFT", 1, -1); card.bar:SetPoint("BOTTOMLEFT", 1, 1)
	card.bar:SetWidth(3)
	card.dot = card:CreateTexture(nil, "ARTWORK")
	card.dot:SetTexture("Interface\\AddOns\\QuestLineage\\Media\\disc")
	card.dot:SetSize(8, 8)
	card.dot:SetPoint("TOPLEFT", 14, -12)
	card.head = T.Text(card, 10, C.muted, nil, true)
	card.head:SetPoint("LEFT", card.dot, "RIGHT", 6, 0)
	card.head:SetText("QuestLineage")
	card.close = T.Text(card, 13, C.dim)
	card.close:SetPoint("TOPRIGHT", -10, -7)
	card.close:SetText("×")
	card.text = T.Text(card, 12, C.text)
	card.text:SetPoint("TOPLEFT", 14, -28)
	card.text:SetWidth(W - 28)
	card.icon = card:CreateTexture(nil, "ARTWORK")
	card.icon:SetSize(34, 34)
	card.icon:SetPoint("TOPLEFT", 14, -28)
	card.icon:Hide()
	card.rowList = {}
	if card.text.SetWordWrap then card.text:SetWordWrap(true) end
	card.btns = {}
	-- a card with buttons closes by its own x (a real button) or a right click, not by a left click on its body
	card.closeBtn = CreateFrame("Button", nil, card)
	card.closeBtn:SetSize(26, 22)
	card.closeBtn:SetPoint("TOPRIGHT", 0, 0)
	card.closeBtn:SetScript("OnClick", function() remove(card) end)
	card.closeBtn:Hide()
	card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	card:SetScript("OnClick", function(self, button)
		if self.hasButtons and button ~= "RightButton" then return end
		local fn = self.onClick
		remove(self)
		if fn and button ~= "RightButton" then pcall(fn) end -- right-click only closes
	end)
	card:SetScript("OnEnter", function(self) self.hold = true; self.close:SetTextColor(C.text[1], C.text[2], C.text[3], 1) end)
	card:SetScript("OnLeave", function(self) self.hold = false; self.close:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1) end)
	-- dragging a card moves the whole stack
	card:RegisterForDrag("LeftButton")
	card:SetScript("OnDragStart", function() anchor:StartMoving() end)
	card:SetScript("OnDragStop", function() anchor:StopMovingOrSizing(); savePoint() end)
	return card
end

-- one row of a card with rows: a picture, a title and a line under it
local function cardRow(card, i)
	local r = card.rowList[i]
	if r then return r end
	local T, C = QL.Theme, QL.Theme.HUD
	r = {}
	r.icon = card:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(28, 28)
	r.title = T.Text(card, 12, C.text, nil, true)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(card, 10, C.muted)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	card.rowList[i] = r
	return r
end

function QL.Toast(text, kind, opts)
	if not CreateFrame then error("no frames") end
	kind = LIFE[kind] and kind or "info"
	opts = opts or {}
	if not anchor then buildAnchor() end
	local card = newCard()
	card.onClick = opts.onClick
	card.head:SetText(opts.head or "QuestLineage")
	local c = kindColor(kind)
	card.bar:SetVertexColor(c[1], c[2], c[3], 1)
	card.dot:SetVertexColor(c[1], c[2], c[3], 1)
	local hasIcon = opts.icon ~= nil
	card.text:ClearAllPoints()
	for _, r in ipairs(card.rowList) do r.icon:Hide(); r.title:Hide(); r.sub:Hide() end
	if opts.rows and #opts.rows > 0 then
		-- one line per entry, then the foot
		card.icon:Hide()
		for i, row in ipairs(opts.rows) do
			local r = cardRow(card, i)
			local y = -30 - (i - 1) * ROW_H
			r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", 14, y)
			r.icon:SetTexture(row.icon)
			if row.crop then r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else r.icon:SetTexCoord(0, 1, 0, 1) end
			r.title:ClearAllPoints(); r.title:SetPoint("TOPLEFT", 50, y - 1); r.title:SetPoint("RIGHT", card, "RIGHT", -14, 0)
			r.title:SetText(row.title or "")
			local tc = row.color or QL.Theme.HUD.text
			r.title:SetTextColor(tc[1], tc[2], tc[3], 1)
			r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", 50, y - 16); r.sub:SetPoint("RIGHT", card, "RIGHT", -14, 0)
			r.sub:SetText(row.sub or "")
			r.icon:Show(); r.title:Show(); r.sub:Show()
		end
		local below = -30 - #opts.rows * ROW_H
		card.text:SetPoint("TOPLEFT", 14, below)
		card.text:SetWidth(W - 28)
		card.text:SetText(opts.foot or "")
		local dim = QL.Theme.HUD.dim
		card.text:SetTextColor(dim[1], dim[2], dim[3], 1)
		local foot = (opts.foot and opts.foot ~= "") and 18 or 0
		card:SetHeight(-below + foot + 8)
	elseif hasIcon then
		card.icon:SetTexture(opts.icon)
		if opts.crop then card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else card.icon:SetTexCoord(0, 1, 0, 1) end
		card.icon:Show()
		card.text:SetPoint("TOPLEFT", 56, -28)
		card.text:SetWidth(W - 70)
	else
		card.icon:Hide()
		card.text:SetPoint("TOPLEFT", 14, -28)
		card.text:SetWidth(W - 28)
	end
	if not (opts.rows and #opts.rows > 0) then
		local tx = QL.Theme.HUD.text
		card.text:SetTextColor(tx[1], tx[2], tx[3], 1)
		card.text:SetText(text)
		card:SetHeight(math.max(hasIcon and 74 or 48, (card.text:GetStringHeight() or 14) + 40))
	end
	-- buttons along the bottom (up to two); a click runs onClick and, unless keep, closes the card
	local nb = 0
	for i, b in ipairs(opts.buttons or {}) do
		if i > 2 then break end
		nb = i
		local btn = card.btns[i]
		if not btn then
			btn = QL.Theme.ModernButton(card, 100, 28, false)
			card.btns[i] = btn
		end
		btn.primary = b.primary and true or false
		btn.qlAction = b
		btn:SetLabel(b.label or "")
		btn:SetScript("OnClick", function(self)
			local a = self.qlAction
			if not (a and a.keep) then remove(card) end
			if a and a.onClick then pcall(a.onClick) end
		end)
		local half = (W - 36) / 2
		btn:SetSize(half, 28)
		btn:ClearAllPoints()
		btn:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14 + (i - 1) * (half + 8), 10)
		btn:SetActive(false)
		btn:Show()
	end
	for i = nb + 1, #card.btns do card.btns[i]:Hide() end
	card.hasButtons = nb > 0
	if nb > 0 then
		card:SetHeight(card:GetHeight() + 38)
		card.closeBtn:Show()
	else
		card.closeBtn:Hide()
	end
	card.sticky = opts.sticky == true
	card.life, card.age, card.hold = opts.life or LIFE[kind], 0, false
	table.insert(cards, 1, card)
	while #cards > MAX do
		-- the oldest card that closes by itself goes first; a card kept open goes only when nothing else can
		local victim = cards[#cards]
		for i = #cards, 2, -1 do
			if not cards[i].sticky then victim = cards[i]; break end
		end
		remove(victim)
	end
	layout()
	card.y = card.targetY
	card:SetAlpha(0)
	card:ClearAllPoints()
	card:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, card.y)
	card:Show()
	card:SetScript("OnUpdate", function(self, elapsed)
		elapsed = elapsed or 0.016
		self.age = self.age + (self.hold and 0 or elapsed)
		-- slide in from the right, ease to the stack slot
		local inT = math.min(1, (self.age + (self.hold and SLIDE or 0)) / SLIDE)
		local x = (1 - inT) * 40
		self.y = self.y + (self.targetY - self.y) * math.min(1, elapsed * 12)
		self:ClearAllPoints()
		self:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", x, self.y)
		local alpha = inT
		local left = self.sticky and math.huge or (self.life - self.age)
		if left < FADE then alpha = math.max(0, left / FADE) end
		self:SetAlpha(alpha)
		if left <= 0 then remove(self) end
	end)
	return card
end

function QL.ClearToasts()
	while #cards > 0 do remove(cards[1]) end
end
