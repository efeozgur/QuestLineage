-- Chains: the chain page of the new interface (setting newUI; page "zone", the rail's Chains button; the Class
-- page is its "My class" switch). A chain is a series of quests that open one another: the page says what is next.
--   QL.ChainsPageData(ctx, scope, tab, sort, query) -> { counts = { active, available, all, done }, rows, open, quests }   pure
--   QL.ChainSteps(entry, ctx) -> { { ids, status, title, now, level }, ... }   one step per generation, cached per context
--   QL.ChainNext(entry, progress, ctx) -> { text, id }   "Next: quest · person · zone · distance", or why there is none
--   QL.BuildChainsPage(f, left, top) / QL.RenderChainsPage()
-- Layout (the idea is Polestar's guide page: GPL, idea only): a card per chain (name, levels, XP, the next quest,
-- one dot per step, "Show"), a detail panel on the right with the steps as a vertical list, and buttons: show the
-- next quest (the arrow), the tree view (the chain's tree with the quest's details, for chains that branch), add
-- the open quests to a route. A click on a step shows that quest's details in place of the list.
-- Settings: chainsScope (zone | class), chainsTab (active | available | all | done), sortChains (xp | level | distance | nil).

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local PANEL_W = 400
local ROW_H, ROW_GAP = 118, 10
local DOTS_MAX = 12
local TABS = { "active", "available", "all", "done" }
local TAB_LABEL = { active = "In progress", available = "Available", all = "All", done = "Finished" }
local SCOPES = { { "zone", "This zone" }, { "class", "My class" } }
local SORT_ORDER = { false, "xp", "level", "distance" }
local SORT_LABEL = { ["false"] = "Order", xp = "Most XP", level = "Lowest level", distance = "Nearest" }
local OPEN = { available = true, active = true, ready = true }

-- the data -----------------------------------------------------------------------------------------

local stepCache = setmetatable({}, { __mode = "k" })

-- a chain's steps: one per generation (quests of the same generation share a step), each with where you stand
function QL.ChainSteps(e, ctx)
	ctx = ctx or QL.Context()
	local byCtx = stepCache[ctx]
	if not byCtx then byCtx = {}; stepCache[ctx] = byCtx end
	if byCtx[e.head] then return byCtx[e.head] end
	local layers
	local ok, chain = pcall(QL.BuildChain, e.head, ctx)
	if ok and chain and chain.layers and #chain.layers > 0 then layers = chain.layers end
	if not layers then
		-- no tree: the quests by level, one each
		local ids = {}
		for _, id in ipairs(e.ids or {}) do ids[#ids + 1] = id end
		table.sort(ids, function(a, b)
			local la, lb = QL.QuestLevel(a) or 0, QL.QuestLevel(b) or 0
			if la ~= lb then return la < lb end
			return a < b
		end)
		layers = {}
		for i, id in ipairs(ids) do layers[i] = { id } end
	end
	local steps = {}
	for _, ids in ipairs(layers) do
		local step = { ids = ids, count = 0, done = 0 }
		local best, level
		for _, id in ipairs(ids) do
			local s = QL.NodeStatus(id, ctx)
			if s ~= "other" then
				step.count = step.count + 1
				if s == "done" then step.done = step.done + 1 end
				if s == "active" or s == "ready" then best = best or "active"
				elseif s == "available" then if best ~= "active" then best = "available" end
				elseif s == "toolow" then if not best then best = "toolow" end
				elseif s == "locked" then if not best then best = "locked" end end
				step.title = step.title or ((s ~= "done") and QL.QuestTitle(id)) or nil
			end
			level = level or QL.QuestLevel(id)
		end
		step.level = level
		step.title = step.title or QL.QuestTitle(ids[1])
		step.status = (step.count > 0 and step.done >= step.count) and "done" or (best or "locked")
		steps[#steps + 1] = step
	end
	byCtx[e.head] = steps
	return steps
end

-- "Next: Ateşin Bekçisi · Rau Cliffrunner · Thousand Needles · ~3.2k yd", or why there is nothing to do now
function QL.ChainNext(e, p, ctx)
	ctx = ctx or QL.Context()
	if p.state == "done" then return { text = L("Chain complete") } end
	local id = p.focus
	local title = QL.QuestTitle(id)
	if p.state == "toolow" then return { text = L("Level too low for the next quest: %s"):format(title), id = id } end
	if p.state == "locked" then return { text = L("Locked: finish other quests first (%s)"):format(title), id = id } end
	local bits = { title }
	local target = QL.QuestTarget and QL.QuestTarget(id, ctx)
	if target and target.label and target.label ~= "" then
		bits[#bits + 1] = (tostring(target.label):gsub("^[^:]+:%s*", ""))
	end
	local pt = target and target.points and target.points[1]
	local zone = pt and pt.map and QL.MapName and QL.MapName(pt.map)
	if zone then bits[#bits + 1] = zone end
	local dist = QL.DistanceText and QL.DistanceText(id, ctx)
	if dist then bits[#bits + 1] = "~" .. dist end
	return { text = L("Next: %s"):format(table.concat(bits, "  ·  ")), id = id }
end

function QL.ChainsPageData(ctx, scope, tab, sort, query)
	ctx = ctx or QL.Context()
	local entries = {}
	if scope == "class" then
		entries = QL.ClassChains and QL.ClassChains(ctx) or {}
	else
		local area = QL.PlayerZone and QL.PlayerZone()
		entries = area and QL.ZoneChains and QL.ZoneChains(area, ctx) or {}
	end
	local order = QL.CHAIN_STATE_ORDER or {}
	local all = {}
	local data = { counts = { active = 0, available = 0, all = 0, done = 0 }, open = 0, quests = 0 }
	for _, e in ipairs(entries) do
		local p = QL.ChainProgress(e, ctx)
		all[#all + 1] = { entry = e, progress = p }
		data.counts.all = data.counts.all + 1
		data.quests = data.quests + (e.size or 0)
		if p.state == "done" then data.counts.done = data.counts.done + 1
		else data.open = data.open + 1 end
		if p.state == "active" then data.counts.active = data.counts.active + 1 end
		if p.state == "available" then data.counts.available = data.counts.available + 1 end
	end
	-- the tab
	local rows = {}
	for _, r in ipairs(all) do
		local s = r.progress.state
		if tab == "all" or (tab == "done" and s == "done") or (tab == s and (s == "active" or s == "available")) then rows[#rows + 1] = r end
	end
	-- a search: a chain matches when one of its quests does
	query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if query ~= "" then
		local kept = {}
		for _, r in ipairs(rows) do
			for _, id in ipairs(r.entry.ids or {}) do
				if tostring(QL.QuestTitle(id) or ""):lower():find(query, 1, true) then kept[#kept + 1] = r; break end
			end
		end
		rows = kept
	end
	for _, r in ipairs(rows) do
		if sort == "xp" then r.key = -(QL.ChainXP(r.entry.ids, ctx).remaining or 0)
		elseif sort == "level" then r.key = r.entry.minLevel
		elseif sort == "distance" then r.key = QL.QuestDistance and QL.QuestDistance(r.progress.focus, ctx) or nil
		else r.key = nil end
	end
	table.sort(rows, function(a, b)
		-- finished chains stay at the end whatever the sort
		if (a.progress.state == "done") ~= (b.progress.state == "done") then return b.progress.state == "done" end
		if sort and a.key ~= b.key then
			if a.key == nil then return false end
			if b.key == nil then return true end
			return a.key < b.key
		end
		local sa, sb = order[a.progress.state] or 9, order[b.progress.state] or 9
		if sa ~= sb then return sa < sb end
		local la, lb = a.entry.minLevel or 0, b.entry.minLevel or 0
		if la ~= lb then return la < lb end
		return a.entry.head < b.entry.head
	end)
	data.rows = rows
	return data
end

-- the page ------------------------------------------------------------------------------------------

local page
local query = ""
local picked        -- the chain on show: its head quest
local detailId      -- the quest whose details replace the step list
local treeHead      -- the chain whose tree is on show (tree mode)

local function rgb(c, a) return c[1], c[2], c[3], a or 1 end

local function levelText(e)
	if not e.minLevel then return nil end
	return e.minLevel == e.maxLevel and L("Lv %d"):format(e.minLevel) or L("Lv %d–%d"):format(e.minLevel, e.maxLevel)
end

local function dotColor(T, C, status, now)
	-- r, g, b, 1: the label in slot 4 of a status colour must never reach a colour call as alpha
	local c = status == "done" and T.STATUS.done or (now and C.accent) or { 0.27, 0.31, 0.44 }
	return { c[1], c[2], c[3], 1 }
end

-- a chain's card ------------------------------------------------------------------------------------
local function newCard()
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.line, 10)
	r.title = T.Text(r, 16, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 20, -16)
	r.title:SetPoint("RIGHT", r, "RIGHT", -190, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.meta = T.Text(r, 12, C.accent, nil, true)
	r.meta:SetPoint("TOPRIGHT", -20, -18)
	r.meta:SetJustifyH("RIGHT")
	r.next = T.Text(r, 12, C.muted)
	r.next:SetPoint("TOPLEFT", 20, -44)
	r.next:SetPoint("RIGHT", r, "RIGHT", -20, 0)
	r.next:SetJustifyH("LEFT")
	if r.next.SetWordWrap then r.next:SetWordWrap(false) end
	r.dots = {}
	r.count = T.Text(r, 11, C.muted)
	r.go = T.ModernButton(r, 92, 30, true)
	r.go:SetPoint("BOTTOMRIGHT", -18, 14)
	r.go:SetScript("OnClick", function(self) if self.questId and QL.SetArrowTarget then pcall(QL.SetArrowTarget, self.questId) end end)
	r:SetScript("OnEnter", function(self) if picked ~= self.head then self.face:SetFill(C.cardHover) end end)
	r:SetScript("OnLeave", function(self) if picked ~= self.head then self.face:SetFill(C.card) end end)
	r:SetScript("OnClick", function(self)
		picked, detailId = self.head, nil
		QL.RenderChainsPage()
	end)
	page.cards[#page.cards + 1] = r
	return r
end

local function dot(r, i)
	local T, C = QL.Theme, QL.Theme.C
	local d = r.dots[i]
	if d then return d end
	d = CreateFrame("Frame", nil, r)
	d:SetSize(14, 14)
	d.face = T.RoundCard(d, C.card, C.card, 7)
	d.bar = d:CreateTexture(nil, "BACKGROUND")
	d.bar:SetTexture(T.WHITE)
	d.bar:SetHeight(2)
	d.bar:SetPoint("LEFT", d, "RIGHT", 0, 0)
	d.bar:SetWidth(10)
	T.Color(d.bar, { 0.2, 0.24, 0.38, 1 })
	r.dots[i] = d
	return d
end

local function fillDots(r, steps, now)
	local T, C = QL.Theme, QL.Theme.C
	local n = #steps
	local shown = math.min(n, DOTS_MAX)
	local more = n - shown
	for i = 1, shown do
		local step = steps[i]
		local d = dot(r, i)
		d:ClearAllPoints()
		d:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 20 + (i - 1) * 24, 24)
		local c = dotColor(T, C, step.status, step.now)
		d.face:SetFill(c); d.face:SetLine(c)
		d.bar:SetShown(i < shown or more > 0)
		d:Show()
	end
	for i = shown + 1, #r.dots do r.dots[i]:Hide() end
	r.count:ClearAllPoints()
	r.count:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 20 + shown * 24 + 6, 24)
	return more
end

-- the build -------------------------------------------------------------------------------------------

function QL.BuildChainsPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local base = page:GetFrameLevel() or 1
	local glow = page:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(T.WHITE)
	glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT")
	glow:SetHeight(170)
	T.Gradient(glow, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, C.heroTop)
	page.cards = {}
	page.steps = {}

	-- the list side
	page.listSide = CreateFrame("Frame", nil, page)
	page.listSide:SetAllPoints(page)
	page.listSide:SetFrameLevel(base + 1)
	local ls = page.listSide
	page.title = T.Text(ls, 28, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 28, -28)
	page.sub = T.Text(ls, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.search = T.Input(ls, 230, 32)
	page.search:SetPoint("TOPRIGHT", ls, "TOPRIGHT", -(PANEL_W + 28), -30)
	local pending
	page.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user then return end
		query = self:GetText() or ""
		if pending then return end
		pending = true
		local run = function() pending = nil; if page:IsShown() then QL.RenderChainsPage() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
	end)
	-- tabs (by state), then the scope and the sort
	page.tabs = {}
	local x = 28
	for i, tab in ipairs(TABS) do
		local b = CreateFrame("Button", nil, ls)
		b:SetHeight(26)
		b.tab = tab
		b.text = T.Text(b, 13, C.muted)
		b.text:SetPoint("LEFT", 0, 0)
		b.line = b:CreateTexture(nil, "ARTWORK")
		b.line:SetTexture(T.WHITE)
		b.line:SetPoint("BOTTOMLEFT", 0, 0); b.line:SetPoint("BOTTOMRIGHT", 0, 0); b.line:SetHeight(2)
		T.Color(b.line, C.accent)
		b:SetScript("OnClick", function(self) QL.Set("chainsTab", self.tab); QL.RenderChainsPage() end)
		page.tabs[i] = b
	end
	page.rule = ls:CreateTexture(nil, "ARTWORK")
	page.rule:SetTexture(T.WHITE)
	page.rule:SetHeight(1)
	page.rule:SetPoint("TOPLEFT", 28, -139)
	page.rule:SetPoint("TOPRIGHT", ls, "TOPRIGHT", -(PANEL_W + 28), -139)
	T.Color(page.rule, C.line)
	page.scopes = {}
	for i, s in ipairs(SCOPES) do
		local b = T.ModernButton(ls, 104, 28)
		b:SetPoint("TOPLEFT", 28 + (i - 1) * 108, -152)
		b.key, b.text = s[1], s[2]
		b:SetScript("OnClick", function(self) QL.Set("chainsScope", self.key); picked, detailId = nil, nil; QL.RenderChainsPage() end)
		page.scopes[i] = b
	end
	page.sort = T.ModernButton(ls, 190, 28)
	page.sort:SetPoint("TOPRIGHT", ls, "TOPRIGHT", -(PANEL_W + 28), -152)
	page.sort:SetScript("OnClick", function()
		-- Order -> Most XP -> Lowest level -> Nearest -> Order
		local cur = QL.DB().sortChains or false
		local nxt = SORT_ORDER[1]
		for i, v in ipairs(SORT_ORDER) do if v == cur then nxt = SORT_ORDER[i % #SORT_ORDER + 1] end end
		QL.Set("sortChains", nxt or nil)
		QL.RenderChainsPage()
	end)
	page.list = T.Scroll(ls)
	page.list:SetPoint("TOPLEFT", 28, -192)
	page.list:SetPoint("BOTTOMRIGHT", ls, "BOTTOMRIGHT", -(PANEL_W + 28), 16)
	page.empty = T.Text(page.list.child, 13, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -12)
	page.empty:SetWidth(480)
	page.empty:SetJustifyH("LEFT")

	-- the detail panel: the chain's steps and buttons
	local d = CreateFrame("Frame", nil, page)
	d:SetPoint("TOPRIGHT", 0, 0); d:SetPoint("BOTTOMRIGHT", 0, 0)
	d:SetWidth(PANEL_W)
	d:SetFrameLevel(base + 3)
	local pc = { C.card[1] * 0.85, C.card[2] * 0.85, C.card[3] * 0.85, 1 }
	T.Fill(d, pc)
	local dedge = d:CreateTexture(nil, "ARTWORK")
	dedge:SetTexture(T.WHITE)
	dedge:SetPoint("TOPLEFT"); dedge:SetPoint("BOTTOMLEFT"); dedge:SetWidth(1)
	T.Color(dedge, C.line)
	page.detail = d
	d.name = T.Text(d, 22, C.text, nil, true)
	d.name:SetPoint("TOPLEFT", 24, -28)
	d.name:SetWidth(PANEL_W - 48)
	d.name:SetJustifyH("LEFT")
	d.pills = {}
	for i = 1, 3 do local p = T.Pill(d); p:Hide(); d.pills[i] = p end
	d.bar = T.Bar(d, 4)
	d.bar:SetPoint("TOPLEFT", 24, -102)
	d.bar:SetPoint("TOPRIGHT", -70, -102)
	d.progress = T.Text(d, 11, C.text, nil, true)
	d.progress:SetPoint("LEFT", d.bar, "RIGHT", 12, 0)
	d.list = T.Scroll(d)
	d.list:SetPoint("TOPLEFT", 14, -124)
	d.list:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -8, 168)
	d.show = T.ModernButton(d, PANEL_W - 48, 38, true)
	d.show:SetPoint("BOTTOMLEFT", 24, 114)
	d.show:SetScript("OnClick", function(self) if self.questId and QL.SetArrowTarget then pcall(QL.SetArrowTarget, self.questId) end end)
	d.tree = T.ModernButton(d, (PANEL_W - 60) / 2, 34)
	d.tree:SetPoint("BOTTOMLEFT", 24, 68)
	d.tree:SetScript("OnClick", function() if picked then treeHead = picked; detailId = nil; QL.RenderChainsPage() end end)
	d.route = T.ModernButton(d, (PANEL_W - 60) / 2, 34)
	d.route:SetPoint("BOTTOMRIGHT", -24, 68)
	d.route:SetScript("OnClick", function() QL.ChainsAddToRoute(picked) end)
	d.note = T.Text(d, 11, C.dim)
	d.note:SetPoint("BOTTOMLEFT", 24, 28)
	d.note:SetWidth(PANEL_W - 48)
	d.note:SetJustifyH("LEFT")

	-- a quest's details, in place of the steps (and beside the tree)
	local right = CreateFrame("Frame", nil, page)
	right:SetPoint("TOPRIGHT", 0, 0); right:SetPoint("BOTTOMRIGHT", 0, 0)
	right:SetWidth(PANEL_W)
	right:SetFrameLevel(base + 3)
	page.right = right
	right.bar = CreateFrame("Frame", nil, right)
	right.bar:SetPoint("TOPLEFT"); right.bar:SetPoint("TOPRIGHT")
	right.bar:SetHeight(46)
	right.bar:SetFrameLevel(base + 5)
	T.Fill(right.bar, pc)
	right.back = T.ModernButton(right.bar, 110, 28)
	right.back:SetPoint("LEFT", 14, 0)
	right.back:SetScript("OnClick", function() detailId = nil; QL.RenderChainsPage() end)
	page.inspector = QL.Inspector.New(page)
	page.inspector.frame:SetPoint("TOPRIGHT", 0, -46)
	page.inspector.frame:SetPoint("BOTTOMRIGHT")
	page.inspector.frame:SetWidth(PANEL_W)
	page.inspector.frame:SetFrameLevel(base + 4)
	right:Hide()

	-- the tree view: the chain's tree, in the page, beside the quest's details
	local tv = CreateFrame("Frame", nil, page)
	tv:SetAllPoints(page)
	tv:SetFrameLevel(base + 2)
	T.Fill(tv, { C.bg[1], C.bg[2], C.bg[3], 1 })
	page.treeView = tv
	tv.back = T.ModernButton(tv, 130, 28)
	tv.back:SetPoint("TOPLEFT", 28, -20)
	tv.back:SetScript("OnClick", function() treeHead = nil; QL.RenderChainsPage() end)
	tv.title = T.Text(tv, 22, C.text, nil, true)
	tv.title:SetPoint("TOPLEFT", 28, -60)
	tv.meta = T.Text(tv, 12, C.muted)
	tv.meta:SetPoint("TOPLEFT", tv.title, "BOTTOMLEFT", 0, -6)
	tv.scroll = CreateFrame("ScrollFrame", nil, tv)
	tv.scroll:SetPoint("TOPLEFT", 28, -118)
	tv.scroll:SetPoint("BOTTOMRIGHT", tv, "BOTTOMRIGHT", -(PANEL_W + 16), 24)
	T.Fill(tv.scroll, C.canvas)
	tv.canvas = CreateFrame("Frame", nil, tv.scroll)
	tv.canvas:SetSize(600, 400)
	tv.scroll:SetScrollChild(tv.canvas)
	tv.tree = QL.Tree.New(tv.canvas)
	local function scrollTo(x, y)
		local s = tv.scroll
		local maxH = math.max(0, (tv.canvas:GetWidth() or 0) - (s:GetWidth() or 0))
		local maxV = math.max(0, (tv.canvas:GetHeight() or 0) - (s:GetHeight() or 0))
		s:SetHorizontalScroll(math.max(0, math.min(maxH, x)))
		s:SetVerticalScroll(math.max(0, math.min(maxV, y)))
	end
	tv.scrollTo = scrollTo
	tv.scroll:EnableMouseWheel(true)
	tv.scroll:SetScript("OnMouseWheel", function(self, delta)
		if IsShiftKeyDown and IsShiftKeyDown() then scrollTo(self:GetHorizontalScroll() - delta * 80, self:GetVerticalScroll())
		else scrollTo(self:GetHorizontalScroll(), self:GetVerticalScroll() - delta * 60) end
	end)
	tv.canvas:EnableMouse(true)
	tv.canvas:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		local cx, cy = GetCursorPosition()
		local sx, sy = tv.scroll:GetHorizontalScroll(), tv.scroll:GetVerticalScroll()
		local scale = self:GetEffectiveScale()
		self:SetScript("OnUpdate", function()
			local nx, ny = GetCursorPosition()
			scrollTo(sx - (nx - cx) / scale, sy + (ny - cy) / scale)
		end)
	end)
	tv.canvas:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
	tv.canvas:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	tv:Hide()

	page:SetScript("OnShow", function() QL.RenderChainsPage() end)
	page:SetScript("OnSizeChanged", function(self)
		local w = self:GetWidth()
		if type(w) == "number" and w > 0 and w ~= self.lastWidth and self:IsShown() then self.lastWidth = w; QL.RenderChainsPage() end
	end)
	page:Hide()
	f.chainsView = page
	return page
end

-- the open quests of a chain on a route: started now, or added to the one that runs
function QL.ChainsAddToRoute(head)
	if not head then return end
	local ctx = QL.Context()
	local entry
	local scope = QL.DB().chainsScope == "class" and "class" or "zone"
	for _, r in ipairs(QL.ChainsPageData(ctx, scope, "all", nil, "").rows) do if r.entry.head == head then entry = r.entry end end
	local ids = {}
	for _, id in ipairs(entry and entry.ids or {}) do
		if OPEN[QL.NodeStatus(id, ctx)] then ids[#ids + 1] = id end
	end
	if #ids == 0 then
		QL.Print(L("No open quests in this chain right now."), "info")
		return 0
	end
	local function begin()
		if QL.StartRoute(ids) == false then return end
		QL.Print(L("%d quests of the chain added to a route."):format(#ids), "success")
		QL.RenderWindow(false)
	end
	if not QL.RouteActive() then begin(); return #ids end
	local text = L("%s is running (%d stops left)."):format(QL.RouteName and QL.RouteName() or L("Route"), (QL.RouteInfo() and #QL.RouteInfo().order) or 0) .. "\n\n"
		.. L("Add this plan's quests to it, or keep it waiting and start the plan as a new route? A waiting route can be continued later under My routes.")
	local room = QL.RouteRoom and QL.RouteRoom()
	QL.Theme.Confirm(L("A ROUTE IS RUNNING"), text, L("Add to the route"), function()
		QL.MergeIntoRoute(ids)
		QL.Print(L("%d quests of the chain added to a route."):format(#ids), "success")
		QL.RenderWindow(false)
	end, room and L("Start as a new route") or nil, room and begin or nil)
	return #ids
end

-- the render ------------------------------------------------------------------------------------------

local function zoneOf(id)
	local z = tonumber(QL.Q(id, "zoneOrSort"))
	if z and z > 0 then
		local top = QL.TopArea and QL.TopArea(z) or z
		return QL.AreaName and QL.AreaName(top) or nil
	end
end

local function stepRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.steps[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.detail.list.child)
	r:SetHeight(54)
	r.face = T.RoundCard(r, C.card, C.line, 8)
	r.dot = CreateFrame("Frame", nil, page.detail.list.child)
	r.dot:SetSize(20, 20)
	r.dot.face = T.RoundCard(r.dot, C.card, C.card, 10)
	r.dot.text = T.Text(r.dot, 11, { 0.04, 0.06, 0.12 }, nil, true)
	r.dot.text:SetPoint("CENTER")
	r.dot.text:SetJustifyH("CENTER")
	r.name = T.Text(r, 13, C.text, nil, true)
	r.name:SetPoint("TOPLEFT", 14, -10)
	r.name:SetPoint("RIGHT", r, "RIGHT", -86, 0)
	r.name:SetJustifyH("LEFT")
	if r.name.SetWordWrap then r.name:SetWordWrap(false) end
	r.tag = T.Text(r, 9, C.accent, nil, true)
	r.tag:SetPoint("TOPRIGHT", -12, -12)
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 14, -32)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -12, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r:SetScript("OnClick", function(self) if self.questId then detailId = self.questId; QL.RenderChainsPage() end end)
	page.steps[i] = r
	return r
end

local function showDetailQuest(id)
	local ok, chain = pcall(QL.BuildChain, id, QL.Context())
	page.inspector:Show(id, ok and chain or nil)
end

local function renderTree(ctx)
	local T, C = QL.Theme, QL.Theme.C
	local tv = page.treeView
	local focus = detailId or treeHead
	local ok, chain = pcall(QL.BuildChain, focus, ctx)
	tv.back:SetLabel("‹  " .. L("Chain"))
	if not (ok and chain) then tv.title:SetText(L("No quest found.")); tv.meta:SetText(""); return end
	local head = chain.layers[1][1]
	for _, id in ipairs(chain.layers[1]) do
		if (QL.QuestLevel(id) or 0) < (QL.QuestLevel(head) or 0) then head = id end
	end
	tv.title:SetText(QL.QuestTitle(head))
	tv.meta:SetText(L("%d quests · %d generations"):format(chain.total, #chain.layers) .. "  ·  " .. L("%d/%d done"):format(chain.doneCount, chain.total)
		.. "  ·  " .. L("Wheel: scroll · Shift+wheel: sideways · drag: pan"))
	local viewW, viewH = tv.scroll:GetWidth(), tv.scroll:GetHeight()
	if type(viewW) ~= "number" or viewW <= 0 then viewW = 600 end
	if type(viewH) ~= "number" or viewH <= 0 then viewH = 400 end
	local fx, fy = tv.tree:Draw(chain, focus, false, viewW, viewH)
	local M = QL.TREE_METRICS
	if fx and fy and M then tv.scrollTo(fx + M.CARD_W / 2 - viewW / 2, fy - viewH / 3) end
	-- the quest's details beside it
	page.right.bar:Hide()
	page.inspector.frame:ClearAllPoints()
	page.inspector.frame:SetPoint("TOPRIGHT", 0, 0); page.inspector.frame:SetPoint("BOTTOMRIGHT")
	page.right:Show()
	showDetailQuest(focus)
end

function QL.RenderChainsPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local db = QL.DB()
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local ctx = QL.Context()
	-- a quest asked for from elsewhere (a tree card, QL.Open): its details
	local focus = QL.WindowFocus and QL.WindowFocus()
	if focus and focus ~= page.lastFocus then
		page.lastFocus = focus
		detailId = focus
	end
	-- the tree view
	page.treeView:SetShown(treeHead ~= nil)
	page.listSide:SetShown(treeHead == nil)
	page.detail:SetShown(treeHead == nil and detailId == nil)
	if treeHead then
		page.right:Show()
		renderTree(ctx)
		return
	end
	local scope = db.chainsScope == "class" and "class" or "zone"
	local tab = db.chainsTab
	if tab ~= "active" and tab ~= "available" and tab ~= "done" and tab ~= "all" then tab = "active" end
	local sort = db.sortChains
	if sort ~= "xp" and sort ~= "level" and sort ~= "distance" then sort = nil end
	local data = QL.ChainsPageData(ctx, scope, tab, sort, query)
	-- nothing in progress: the tab with something in it
	if db.chainsTab == nil and data.counts.active == 0 and tab == "active" then
		tab = data.counts.available > 0 and "available" or "all"
		data = QL.ChainsPageData(ctx, scope, tab, sort, query)
	end
	page.title:SetText(L("Quest chains"))
	page.sub:SetText(L("Quests that lead to one another: finish one and the next opens."))
	page.search:SetPlaceholder(L("Search chains..."))
	page.search.hint:SetShown((page.search:GetText() or "") == "")
	-- the tabs, laid out by their texts
	local pw = page:GetWidth()
	if type(pw) ~= "number" or pw <= 0 then pw = 1400 end
	local midW = math.max(300, pw - PANEL_W - 56)
	local x = 28
	for _, b in ipairs(page.tabs) do
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", page.listSide, "TOPLEFT", x, -112)
		b.text:SetText(L(TAB_LABEL[b.tab]) .. "  " .. (data.counts[b.tab] or 0))
		local w = b.text.GetStringWidth and b.text:GetStringWidth()
		if type(w) ~= "number" or w <= 0 then w = 90 end
		b:SetWidth(w)
		local on = b.tab == tab
		b.text:SetTextColor(rgb(on and C.accent or C.muted))
		b.line:SetShown(on)
		x = x + w + 28
	end
	for _, b in ipairs(page.scopes) do b:SetLabel(L(b.text)); b:SetActive(b.key == scope) end
	page.sort:SetLabel(L("Sort:") .. " " .. L(SORT_LABEL[tostring(sort or false)]))
	page.sort:SetActive(sort ~= nil)
	-- the chain on show: the picked one if it is listed, else the first
	local current
	for _, r in ipairs(data.rows) do if r.entry.head == picked then current = r end end
	if not current then current = data.rows[1]; picked = current and current.entry.head or nil end
	-- the cards
	for i, row in ipairs(data.rows) do
		local r = page.cards[i] or newCard()
		local e, p = row.entry, row.progress
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
		r.head = e.head
		local on = e.head == picked
		r.face:SetFill(on and C.cardHover or C.card)
		r.face:SetLine(on and C.accent or C.line)
		r.title:SetText(QL.QuestTitle(e.head))
		r.title:SetTextColor(rgb(p.state == "done" and C.muted or C.text))
		local xp = QL.ChainXP(e.ids, ctx)
		local meta = {}
		if levelText(e) then meta[#meta + 1] = levelText(e) end
		if p.state ~= "done" and xp.remaining > 0 then meta[#meta + 1] = "+" .. QL.XPText(xp.remaining) end
		r.meta:SetText(table.concat(meta, "   "))
		local nxt = QL.ChainNext(e, p, ctx)
		r.next:SetText(nxt.text)
		local steps = QL.ChainSteps(e, ctx)
		-- the step you are at: the one that holds the open quest
		for _, st in ipairs(steps) do
			st.now = false
			for _, id in ipairs(st.ids) do if id == p.focus then st.now = p.state ~= "done" end end
		end
		local more = fillDots(r, steps)
		r.count:SetText(("%d / %d"):format(p.done, p.total) .. (more > 0 and ("  +" .. more) or ""))
		local goes = p.state ~= "done" and QL.HasPlace and QL.HasPlace(QL.NodeStatus(p.focus, ctx))
		r.go.questId = p.focus
		r.go:SetShown(goes and true or false)
		r.go:SetLabel(L("Show"))
		r.go:SetAlpha((QL.RouteActive and QL.RouteActive()) and 0.4 or 1)
		r:Show()
	end
	for i = #data.rows + 1, #page.cards do page.cards[i]:Hide(); page.cards[i].head = nil end
	page.empty:SetShown(#data.rows == 0)
	if #data.rows == 0 then
		page.empty:SetText(query ~= "" and L("Nothing found.") or (tab == "done" and L("No finished chains yet.")
			or (scope == "class" and L("No class quests found for your class.") or L("No quest chains in this zone."))))
	end
	page.list:SetContentHeight(#data.rows * (ROW_H + ROW_GAP) + 8)

	-- the detail panel
	local d = page.detail
	for _, pill in ipairs(d.pills) do pill:Hide() end
	for _, s in ipairs(page.steps) do s:Hide(); s.dot:Hide() end
	if current then
		local e, p = current.entry, current.progress
		d.name:SetText(QL.QuestTitle(e.head))
		local tags = {}
		if levelText(e) then tags[#tags + 1] = { levelText(e), nil } end
		local xp = QL.ChainXP(e.ids, ctx)
		if p.state ~= "done" and xp.remaining > 0 then tags[#tags + 1] = { "+" .. QL.XPText(xp.remaining), C.accent } end
		local dungeons = 0
		for _, id in ipairs(e.ids or {}) do if QL.QuestDungeon and QL.QuestDungeon(id) then dungeons = dungeons + 1 end end
		if dungeons > 0 then tags[#tags + 1] = { L("Dungeon") .. (dungeons > 1 and (" ×" .. dungeons) or ""), nil } end
		local px = 24
		for i, tag in ipairs(tags) do
			local pill = d.pills[i]
			pill:SetText(tag[1], tag[2])
			pill:ClearAllPoints(); pill:SetPoint("TOPLEFT", px, -66); pill:Show()
			px = px + pill:GetWidth() + 8
		end
		d.bar:SetValue(p.total > 0 and p.done / p.total or 0, p.state == "done" and T.STATUS.done or nil)
		d.progress:SetText(("%d / %d"):format(p.done, p.total))
		local steps = QL.ChainSteps(e, ctx)
		local y = 0
		d.list.child:SetWidth((PANEL_W - 22))
		for i, st in ipairs(steps) do
			local r = stepRow(i)
			local now = false
			for _, id in ipairs(st.ids) do if id == p.focus and p.state ~= "done" then now = true end end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", d.list.child, "TOPLEFT", 36, -y)
			r:SetPoint("RIGHT", d.list.child, "RIGHT", -6, 0)
			-- the quest this step opens at: the open one, else the first
			local qid = st.ids[1]
			for _, id in ipairs(st.ids) do if id == p.focus then qid = id end end
			r.questId = qid
			r.face:SetFill(now and C.cardHover or C.card)
			r.face:SetLine(now and C.accent or C.line)
			local name = QL.QuestTitle(qid)
			if #st.ids > 1 then name = name .. "  " .. T.Hex(C.dim) .. "+" .. (#st.ids - 1) .. "|r" end
			r.name:SetText(name)
			r.name:SetTextColor(rgb((st.status ~= "done" or now) and C.text or C.muted))
			local sub = {}
			local lv = QL.QuestLevel(qid)
			if lv then sub[#sub + 1] = L("Lv %d"):format(lv) end
			local zone = zoneOf(qid)
			if zone then sub[#sub + 1] = zone end
			r.sub:SetText(table.concat(sub, "  ·  "))
			r.tag:SetText(now and L("NEXT") or "")
			local c = dotColor(T, C, st.status, now)
			r.dot.face:SetFill(c); r.dot.face:SetLine(c)
			r.dot.text:SetText(st.status == "done" and "✓" or tostring(i))
			r.dot:ClearAllPoints()
			r.dot:SetPoint("TOPLEFT", d.list.child, "TOPLEFT", 8, -(y + 17))
			r:Show(); r.dot:Show()
			y = y + 62
		end
		d.list:SetContentHeight(y + 8)
		d.show.questId = p.focus
		local goes = p.state ~= "done" and QL.HasPlace and QL.HasPlace(QL.NodeStatus(p.focus, ctx))
		d.show:SetLabel(L("Show the next quest"))
		d.show:SetAlpha(goes and not (QL.RouteActive and QL.RouteActive()) and 1 or 0.4)
		d.tree:SetLabel(L("Tree view"))
		d.route:SetLabel(L("Add to a route"))
		d.note:SetText((QL.RouteActive and QL.RouteActive()) and L("A route is running: the arrow follows it.") or "")
	else
		d.name:SetText("")
		d.progress:SetText("")
		d.list:SetContentHeight(1)
		d.show.questId = nil
	end
	-- a quest's details instead of the steps
	page.right:SetShown(detailId ~= nil)
	if detailId then
		page.right.bar:Show()
		page.inspector.frame:ClearAllPoints()
		page.inspector.frame:SetPoint("TOPRIGHT", 0, -46); page.inspector.frame:SetPoint("BOTTOMRIGHT")
		page.right.back:SetLabel("‹  " .. L("Chain"))
		showDetailQuest(detailId)
	end
end
