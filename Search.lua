-- Search: the new interface's search page (setting newUI; the rail's Search button, `/ql <text>`, `/ql find <name>`).
--   QL.SearchPageData(ctx, text) -> { quests, npcs, items, counts = { quests, npcs, items }, short }   pure
--   QL.BuildSearchPage(f, left, top) / QL.RenderSearchPage()
-- One big search box, tabs by what was found (Quests, Creatures, Quest items) and cards; the quest's details on the
-- right. A creature or an item opens its places on the map (Spots.lua). The page's input takes the place of the
-- classic page's (win.searchPage.input), so QL.Open(text) and /ql find fill it as before.
-- The idea is Polestar's guide page (GPL, idea only). Setting: searchTab.

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local SIDE = 344
local ROW_H, ROW_GAP = 66, 8
local TABS = { "quests", "npcs", "items" }
local TAB_LABEL = { quests = "Quests", npcs = "Creatures", items = "Quest items" }

-- the data -----------------------------------------------------------------------------------------

function QL.SearchPageData(ctx, text)
	ctx = ctx or QL.Context()
	text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local data = { quests = {}, npcs = {}, items = {}, counts = { quests = 0, npcs = 0, items = 0 }, text = text }
	if text == "" or (#text < 2 and not tonumber(text)) then data.short = true; return data end
	data.quests = QL.SearchQuests and QL.SearchQuests(text) or {}
	if not tonumber(text) then
		data.npcs = QL.SearchNpcs and QL.SearchNpcs(text) or {}
		data.items = QL.SearchItems and QL.SearchItems(text) or {}
	end
	data.counts = { quests = #data.quests, npcs = #data.npcs, items = #data.items }
	return data
end

-- the page ------------------------------------------------------------------------------------------

local page, selected

local function pickQuest(id, point)
	selected = id
	if point and QL.SetArrowTarget and not (QL.RouteActive and QL.RouteActive()) then pcall(QL.SetArrowTarget, id) end
	if page and page:IsShown() then QL.RenderSearchPage() end
end

local function simpleRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = page.simple[i]
	if r then return r end
	r = CreateFrame("Button", nil, page.list.child)
	r:SetHeight(ROW_H)
	r.face = T.RoundCard(r, C.card, C.line, 10)
	r.title = T.Text(r, 15, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 18, -15)
	r.title:SetPoint("RIGHT", r, "RIGHT", -110, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", 18, -40)
	r.sub:SetPoint("RIGHT", r, "RIGHT", -110, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r.chip = T.Text(r, 11, C.dim)
	r.chip:SetPoint("RIGHT", -18, 0)
	r.chip:SetJustifyH("RIGHT")
	r:SetScript("OnEnter", function(self)
		self.face:SetFill(C.cardHover)
		if self.tipFn and QL.Tip then
			local tip = QL.Tip()
			tip:SetOwner(self, "ANCHOR_RIGHT")
			self.tipFn(self, tip)
			tip:Show()
		end
	end)
	r:SetScript("OnLeave", function(self)
		self.face:SetFill(C.card)
		if QL.Tip then QL.Tip():Hide() end
	end)
	r:SetScript("OnClick", function(self) if self.onClick then self.onClick() end end)
	page.simple[i] = r
	return r
end

function QL.BuildSearchPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 200)
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	local glow = page:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(T.WHITE)
	glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT")
	glow:SetHeight(170)
	T.Gradient(glow, "VERTICAL", { C.bg[1], C.bg[2], C.bg[3], 1 }, C.heroTop)
	page.rows, page.simple = {}, {}
	page.title = T.Text(page, 28, C.text, nil, true)
	page.title:SetPoint("TOPLEFT", 32, -28)
	page.sub = T.Text(page, 13, C.muted)
	page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -8)
	page.inspector = QL.Inspector.New(page)
	page.inspector.frame:SetPoint("TOPRIGHT", 0, 0)
	page.inspector.frame:SetPoint("BOTTOMRIGHT")
	page.inspector.frame:SetWidth(SIDE)
	-- the box
	page.input = T.Input(page, 560, 42)
	page.input:SetPoint("TOPLEFT", 32, -92)
	page.input:SetPoint("RIGHT", page, "RIGHT", -(SIDE + 32), 0)
	local pending
	page.input:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown((self:GetText() or "") == "")
		if not user or pending then return end
		pending = true
		local run = function() pending = nil; if page:IsShown() then QL.RenderSearchPage() end end
		if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
	end)
	page.input:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		local ids = QL.SearchQuests(self:GetText())
		if ids[1] and QL.Open then QL.Open(ids[1]) end
	end)
	-- tabs
	page.tabs = {}
	local x = 32
	for i, tab in ipairs(TABS) do
		local b = T.ModernButton(page, 150, 32)
		b:SetPoint("TOPLEFT", x, -148)
		b.tab = tab
		b:SetScript("OnClick", function(self) QL.Set("searchTab", self.tab); QL.RenderSearchPage() end)
		page.tabs[i] = b
		x = x + 156
	end
	page.list = T.Scroll(page)
	page.list:SetPoint("TOPLEFT", 32, -196)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(SIDE + 24), 16)
	page.empty = T.Text(page.list.child, 13, C.dim)
	page.empty:SetPoint("TOPLEFT", 4, -12)
	page.empty:SetWidth(520)
	page.empty:SetJustifyH("LEFT")
	page:SetScript("OnShow", function() QL.RenderSearchPage() end)
	page:Hide()
	f.searchView = page
	-- the classic page's input is this one now: QL.Open(text), /ql find and the focus on opening reach it
	if f.searchPage then f.searchPage.input = page.input end
	return page
end

local function showDetail(id)
	if not id then
		if page.inspector.Clear then page.inspector:Clear(L("Pick a quest"), L("Its details show here.")) end
		return
	end
	local ok, chain = pcall(QL.BuildChain, id, QL.Context())
	page.inspector:Show(id, ok and chain or nil)
end

function QL.RenderSearchPage()
	if not page then return end
	local T, C = QL.Theme, QL.Theme.C
	local db = QL.DB()
	page.title:SetText(L("Search"))
	local text = (page.input:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
	page.input.hint:SetShown(text == "")
	page.input:SetPlaceholder(QL.CreatureSearchOn and QL.CreatureSearchOn() and L("Quest or creature name, or quest id") or L("Quest name or id"))
	if QL.DataStatus and QL.DataStatus() ~= "ok" then page.sub:SetText(L("QuestieDB is missing.")); return end
	if QL.IndexReady and not QL.IndexReady() then
		page.sub:SetText(L("Building the chain index..."))
		if QL.WhenIndexed then QL.WhenIndexed(QL.RenderWindow) end
		return
	end
	local ctx = QL.Context()
	-- a quest asked for from elsewhere (QL.Open): picked
	local focus = QL.WindowFocus and QL.WindowFocus()
	if focus and focus ~= page.lastFocus then page.lastFocus = focus; selected = focus end
	local data = QL.SearchPageData(ctx, text)
	-- the tab: the chosen one if it has results, else the first that has
	local tab = db.searchTab
	local valid = false
	for _, t in ipairs(TABS) do if t == tab then valid = true end end
	if not valid or data.counts[tab] == 0 then
		tab = "quests"
		for _, t in ipairs(TABS) do if data.counts[t] > 0 then tab = t; break end end
	end
	if data.short then
		page.sub:SetText(text == "" and L("Find a quest, a creature or a quest item.") or L("Type at least two letters."))
	elseif data.counts.quests + data.counts.npcs + data.counts.items == 0 then
		page.sub:SetText(L("Nothing found."))
	else
		page.sub:SetText(L("%d quests found"):format(data.counts.quests)
			.. (data.counts.npcs > 0 and ("  ·  " .. L("%d creatures"):format(data.counts.npcs)) or "")
			.. (data.counts.items > 0 and ("  ·  " .. L("%d items"):format(data.counts.items)) or ""))
	end
	for _, b in ipairs(page.tabs) do
		b:SetLabel(L(TAB_LABEL[b.tab]) .. "  " .. data.counts[b.tab])
		b:SetActive(b.tab == tab and not data.short)
	end
	for _, r in ipairs(page.rows) do r:Hide(); r.questId = nil end
	for _, r in ipairs(page.simple) do r:Hide() end
	local y = 0
	if tab == "quests" then
		local found
		for _, id in ipairs(data.quests) do if id == selected then found = true end end
		if not found then selected = data.quests[1] end
		for i, id in ipairs(data.quests) do
			local r = page.rows[i]
			if not r then
				r = QL.QuestCardNew(page.list.child, function(qid) pickQuest(qid, true) end)
				page.rows[i] = r
			end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
			r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
			QL.QuestCardFill(r, { id = id, status = QL.NodeStatus(id, ctx), level = QL.QuestLevel(id), xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level) or nil }, ctx, id == selected)
			r:Show()
		end
		y = #data.quests * (ROW_H + ROW_GAP)
	elseif tab == "npcs" then
		local i = 0
		local shown = QL.TaskSourcesShown and QL.TaskSourcesShown()
		if #data.npcs > 1 then
			i = i + 1
			local r = simpleRow(i)
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP)); r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
			r.onClick = function() QL.ShowTaskSources("name", text, "\"" .. text .. "\"") end
			r.tipFn = function(_, tip)
				tip:AddLine(L("Every creature named like this"), 1, 1, 1)
				tip:AddLine(L("Click: show where they are on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(T.Hex(C.accent) .. L("All on the map") .. "|r")
			local here = 0
			for _, n in ipairs(data.npcs) do if n.here then here = here + 1 end end
			r.sub:SetText(L("%d kinds"):format(math.min(#data.npcs, 8)) .. (here > 0 and ("  ·  " .. L("%d in your zone"):format(here)) or ""))
			r.chip:SetText("")
			r.face:SetLine(C.line)
			r:Show()
		end
		for _, n in ipairs(data.npcs) do
			i = i + 1
			local r = simpleRow(i)
			local npc = n
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP)); r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
			r.onClick = function() QL.ShowTaskSources("npc", npc.id, npc.name) end
			r.tipFn = function(_, tip)
				tip:AddLine(npc.name, 1, 1, 1)
				for zi, z in ipairs(npc.zones or {}) do
					if zi > 8 then tip:AddLine(L("+%d more"):format(#npc.zones - 8), 0.6, 0.6, 0.6); break end
					local c = (npc.here and zi == 1) and C.accent or C.text
					tip:AddLine((QL.AreaName(z.area) or L("Unknown zone")) .. "  " .. T.Hex(C.dim) .. L("%d places"):format(z.count) .. "|r", c[1], c[2], c[3])
				end
				tip:AddLine(L("Click: show where they are on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(npc.name)
			r.title:SetTextColor(npc.here and C.text[1] or C.muted[1], npc.here and C.text[2] or C.muted[2], npc.here and C.text[3] or C.muted[3], 1)
			local zones = npc.zones or {}
			local where = zones[1] and (QL.AreaName(zones[1].area) or L("Unknown zone")) or nil
			if where and #zones > 1 then where = where .. "  " .. L("+%d zones"):format(#zones - 1) end
			r.sub:SetText((where and (where .. "  ·  ") or "") .. L("%d places"):format(npc.count))
			r.chip:SetText("#" .. npc.id)
			r.face:SetLine((shown and shown.kind == "npc" and shown.id == npc.id) and C.accent or C.line)
			r:Show()
		end
		y = i * (ROW_H + ROW_GAP)
	else
		local shown = QL.TaskSourcesShown and QL.TaskSourcesShown()
		for i, it in ipairs(data.items) do
			local r = simpleRow(i)
			local item = it
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", page.list.child, "TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP)); r:SetPoint("RIGHT", page.list, "RIGHT", -10, 0)
			r.onClick = function() QL.ShowTaskSources("item", item.id, item.name, item.quests[1]) end
			r.tipFn = function(_, tip)
				tip:AddLine(item.name, 1, 1, 1)
				for qi, q in ipairs(item.quests) do
					if qi > 6 then tip:AddLine(L("+%d more"):format(#item.quests - 6), 0.6, 0.6, 0.6); break end
					local logged = ctx.log and ctx.log[q]
					tip:AddLine(QL.QuestTitle(q) .. "  " .. T.Hex(C.dim) .. (logged and L("In your log") or L("Not taken yet")) .. "|r", 0.85, 0.85, 0.85, true)
				end
				if item.drops == 0 then tip:AddLine(L("No known places for this in the database."), 0.95, 0.8, 0.35, true) end
				tip:AddLine(L("Click: show where it drops on the map"), 0.5, 0.55, 0.6)
			end
			r.title:SetText(item.name)
			r.title:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
			local firstQuest = item.quests[1] and QL.QuestTitle(item.quests[1])
			local needed = firstQuest and (L("Needed by: ") .. firstQuest .. (#item.quests > 1 and ("  " .. L("+%d more"):format(#item.quests - 1)) or "")) or L("No open quest needs it")
			r.sub:SetText(needed .. "  ·  " .. (item.drops > 0 and L("%d sources"):format(item.drops) or L("no known place")))
			r.chip:SetText("#" .. item.id)
			r.face:SetLine((shown and shown.kind == "item" and shown.id == item.id) and C.accent or C.line)
			r:Show()
		end
		y = #data.items * (ROW_H + ROW_GAP)
	end
	page.empty:SetShown(y == 0)
	if y == 0 then
		page.empty:SetText(data.short and L("Type a name or an id above. Quests, creatures (setting: General) and quest items are found.") or L("Nothing found."))
	end
	page.list:SetContentHeight(y + 8)
	-- the quest's details on the right: the picked quest of the Quests tab; the other tabs open the map
	if tab == "quests" and selected and data.counts.quests > 0 then showDetail(selected)
	elseif page.inspector.Clear then page.inspector:Clear(L("Search"), L("Pick a result: a quest shows its details here, a creature or an item its places on the map.")) end
end
