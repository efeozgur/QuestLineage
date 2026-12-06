-- Other quests nearby: while you work on one quest, a card tells you when something of another
-- quest in your log is at hand, and a click on it makes that quest the current one.
--   target   the creature you target counts for another quest     "Wolf · for Wolf Hunt · 2/8"
--   plates   a creature whose nameplate comes into view does
--   areas    you walk into one of another quest's objective areas  "You are in Wolf Hunt's area"
-- Never for the current quest, a finished objective or a quest ready to hand in; one card per quest
-- every few minutes (nearbyCooldown, whatever the reason); in combat the latest hint per quest waits for
-- the fight to end. Settings: nearbyTarget, nearbyPlates, nearbyAreas (all on). The cards are
-- toasts of kind "quest" (violet); with toasts off they are chat lines.
--
--   QL.NearbyHint(questId, row, reason, name)  QL.CheckNearbyAreas()  QL.ResetNearby()

local _, QL = ...
local L = QL.L

-- minutes between two cards for the same quest (setting nearbyCooldown, 1-15)
local function cooldown() return math.max(1, math.min(15, tonumber(QL.DB().nearbyCooldown) or 3)) * 60 end
local AREA_EVERY = 2 -- seconds between two looks at where you stand
local AREAS_EVERY = 15 -- seconds between two rebuilds of the other quests' areas

local shown = {}   -- questId -> time of its last card
local waiting = {} -- questId -> hint held back during combat
local inside = {}  -- area key -> true while you stand in it

local function now() return (GetTime and GetTime()) or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

function QL.ResetNearby() shown, waiting, inside = {}, {}, {} end

local function counter(row)
	if row and row.need and row.need > 0 then return ("%d/%d"):format(row.have or 0, row.need) end
	return nil
end

-- A picture for a quest's card: the icon of an item it collects (the objective the hint is about
-- first), else QuestLineage's quest mark.
function QL.QuestPicture(questId, row)
	local function iconOf(task)
		if task and task.kind == "item" and QL.ItemIcon then
			local ok, icon = pcall(QL.ItemIcon, task.id)
			if ok and icon then return icon end
		end
	end
	local icon = row and iconOf(row.task)
	if not icon then
		local ok, tasks = pcall(QL.QuestTasks, questId)
		for _, t in ipairs(ok and tasks or {}) do
			icon = iconOf(t)
			if icon then break end
		end
	end
	if icon then return icon, true end
	return "Interface" .. string.char(92) .. "AddOns" .. string.char(92) .. "QuestLineage" .. string.char(92) .. "Media" .. string.char(92) .. "quest_mark", false
end

local function show(h)
	local T, C = QL.Theme, QL.Theme.HUD
	local title = QL.QuestTitle(h.questId)
	local lines
	if h.current then
		lines = L("Your current quest is here: %s"):format(T.Hex(C.text) .. title .. "|r")
	elseif h.reason == "area" then
		lines = L("You are in the area of %s"):format(T.Hex(C.text) .. title .. "|r")
	else
		lines = (h.name and (T.Hex(C.text) .. h.name .. "|r  ") or "") .. L("counts for %s"):format(T.Hex(C.text) .. title .. "|r")
	end
	local what = h.row and (h.row.text or "") or ""
	local count = counter(h.row)
	if what ~= "" then lines = lines .. "\n" .. T.Hex(C.muted) .. what .. "|r" end
	if count and not what:find(count, 1, true) then lines = lines .. "  " .. T.Hex(C.accent) .. count .. "|r" end
	if not h.current then lines = lines .. "\n" .. T.Hex(C.dim) .. L("Click: make it the current quest") .. "|r" end
	shown[h.questId] = now()
	if QL.DB().toasts ~= false and QL.Toast then
		local id = h.questId
		QL.Toast(lines, "quest", {
			icon = select(1, QL.QuestPicture(h.questId, h.row)),
			crop = select(2, QL.QuestPicture(h.questId, h.row)),
			head = h.current and L("CURRENT QUEST HERE") or L("ANOTHER QUEST HERE"),
			onClick = function() if QL.SetArrowTarget then QL.SetArrowTarget(id) end end,
		})
	else
		QL.Chat(L("Another quest here: ") .. title .. (count and (" " .. count) or ""))
	end
	QL.lastNearbyHint = h
end

-- A hint for questId (row = the objective it is about, reason = "target" | "plate" | "area").
-- Returns true when a card went up (or waits for the end of combat).
function QL.NearbyHint(questId, row, reason, name, current)
	if not questId then return false end
	local ctx = QL.Context()
	if not ctx.log[questId] or (ctx.complete and ctx.complete[questId]) then return false end
	local isCurrent = QL.CurrentQuest and QL.CurrentQuest(ctx) == questId
	if isCurrent and not current then return false end
	if row and (row.done or (row.need and row.need > 0 and (row.have or 0) >= row.need)) then return false end
	local last = shown[questId]
	if last and now() - last < cooldown() then return false end
	local h = { questId = questId, row = row, reason = reason, name = name, current = current and isCurrent or nil }
	if inCombat() then
		waiting[questId] = h
		return true
	end
	show(h)
	return true
end

-- the first of the npc's quests that is not the current one
local function forNpc(npcId)
	local list = npcId and QL.PlateIndex and QL.PlateIndex()[npcId]
	if not list then return nil end
	local current = QL.CurrentQuest and QL.CurrentQuest()
	for _, e in ipairs(list) do
		if e[1] ~= current then return e[1], e[2] end
	end
	return nil
end

local function unitName(unit)
	if not UnitName then return nil end
	local ok, n = pcall(UnitName, unit)
	if ok and type(n) == "string" and not (issecretvalue and issecretvalue(n)) then return n end
	return nil
end

local function fromUnit(unit, reason)
	if not QL.NpcIdOf then return end
	local questId, row = forNpc(QL.NpcIdOf(unit))
	if questId then QL.NearbyHint(questId, row, reason, unitName(unit)) end
end

QL.Event("PLAYER_TARGET_CHANGED", function()
	if QL.DB().nearbyTarget == false then return end
	pcall(fromUnit, "target", "target")
end)

QL.Event("NAME_PLATE_UNIT_ADDED", function(_, unit)
	if QL.DB().nearbyPlates == false or type(unit) ~= "string" then return end
	pcall(fromUnit, unit, "plate")
end)

QL.Event("PLAYER_REGEN_ENABLED", function()
	local list = waiting
	waiting = {}
	for questId, h in pairs(list) do
		shown[questId] = nil -- it was held, not shown
		pcall(QL.NearbyHint, questId, h.row, h.reason, h.name, h.current)
	end
end)

-- Areas ------------------------------------------------------------------------------------------------

local areas, areasAt = {}, -999

local function rebuildAreas()
	areas = {}
	local ctx = QL.Context()
	local current = QL.CurrentQuest and QL.CurrentQuest(ctx)
	for id in pairs(ctx.log) do
		if (id ~= current or QL.DB().nearbyCurrent ~= false) and not (ctx.complete and ctx.complete[id]) then
			local ok, list = pcall(QL.QuestAreas, id, ctx)
			if ok then
				local rows = QL.ObjectiveRows(id, ctx)
				for k, a in ipairs(list or {}) do
					a.questId, a.key, a.isCurrent = id, id .. ":" .. k, (id == current)
					-- the objective it belongs to, by its label
					for _, r in ipairs(rows) do
						if r.task and (r.task.name == a.label or r.text == a.label) then a.row = r; break end
					end
					areas[#areas + 1] = a
				end
			end
		end
	end
	areasAt = now()
end

local function mapSize(map)
	if not (C_Map and C_Map.GetMapWorldSize) then return nil end
	local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
	if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then return w, h end
	return nil
end

-- Looks where you stand: walking into another quest's area brings its card (once per entry).
function QL.CheckNearbyAreas(force)
	if QL.DB().nearbyAreas == false then return end
	if force or now() - areasAt > AREAS_EVERY then rebuildAreas() end
	local map, px, py = QL.PlayerPosition()
	if not map or not px then return end
	local w, h = mapSize(map)
	if not w then return end
	local still = {}
	for _, a in ipairs(areas) do
		local x, y = QL.ProjectToMap(a.map, a.x, a.y, map)
		if x then
			local dx, dy = (x - px) * w, (y - py) * h
			if dx * dx + dy * dy <= a.r * a.r then
				still[a.key] = true
				if not inside[a.key] then QL.NearbyHint(a.questId, a.row, "area", nil, a.isCurrent) end
			end
		end
	end
	inside = still
end

QL.Event("PLAYER_LOGIN", function()
	if not CreateFrame then return end
	local f = CreateFrame("Frame")
	local since = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < AREA_EVERY then return end
		since = 0
		pcall(QL.CheckNearbyAreas)
	end)
end)
-- the log or the current quest changed: the areas are rebuilt on the next look
for _, m in ipairs({ "STATE_CHANGED", "ARROW_CHANGED" }) do
	QL.On(m, function() areasAt = -999 end)
end

-- Next quest ---------------------------------------------------------------------------------------------
-- When the current quest is handed in, a small card offers the next quest in the log for five seconds:
-- a click makes it current, otherwise nothing changes. Setting nextQuestOffer (on).

local NEXT_LIFE = 5
local recent = {} -- the last two current quests (the turn-in can come after the log already changed)
local routeFollowUps, routeTurnIns = {}, {}
local ROUTE_CHAIN_LIFE = 600

-- Record all possible follow-ups before the route removes a completed stop.
function QL.NoteRouteChainTurnIn(doneId, routeToken)
	if not QL.Dependents then return end
	local found = false
	local function record(id)
		if type(id) ~= 'number' or id == doneId then return end
		routeFollowUps[id] = { source = doneId, token = routeToken, expires = now() + ROUTE_CHAIN_LIFE }
		found = true
	end
	for _, edge in ipairs(QL.Dependents(doneId) or {}) do
		local id, kind = edge[1], edge[2]
		if kind ~= 'parent' then record(id) end
	end
	if QL.Q and QL.Ids then
		for _, field in ipairs({'nextQuestInChain', 'breadcrumbForQuestId'}) do
			for _, id in ipairs(QL.Ids(QL.Q(doneId, field))) do record(id) end
		end
	end
	if found then routeTurnIns[doneId] = now() + ROUTE_CHAIN_LIFE end
end

function QL.PendingRouteChain(id)
	local pending = routeFollowUps[id]
	return pending ~= nil and now() <= pending.expires
end

-- Straight-line distance to known route stops, not a claim of walkability.
local function routeProximity(id, ctx)
	local info = QL.RouteInfo and QL.RouteInfo()
	if not (info and info.order and info.spots and QL.QuestTarget and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	local target = QL.QuestTarget(id, ctx)
	if not target or not target.points then return nil end
	local function world(p)
		local ok, continent, v = pcall(C_Map.GetWorldPosFromMapPos, p.map, CreateVector2D(p.x, p.y))
		if not ok or not v then return nil end
		local x, y
		if type(v.GetXY) == 'function' then x, y = v:GetXY() else x, y = v.x, v.y end
		if type(x) ~= 'number' or type(y) ~= 'number' then return nil end
		return continent, x, y
	end
	local best
	for i = 1, math.min(#target.points, 30) do
		local continent, x, y = world(target.points[i])
		if x then
			for j = 1, #info.order do
				local stop = info.spots[j]
				if stop then
					local c, sx, sy = world(stop)
					if c == continent and sx then
						local d = math.sqrt((sx-x)^2 + (sy-y)^2)
						if not best or d < best then best = d end
					end
				end
			end
		end
	end
	return best
end

function QL.OfferAcceptedRouteChain(id)
	local pending = routeFollowUps[id]
	if not pending then return false end
	routeFollowUps[id] = nil
	if now() > pending.expires then return false end
	local ctx = QL.Context()
	if not ctx.log or not ctx.log[id] or (QL.RouteStop and QL.RouteStop(id)) then return false end
	local existing = QL.RouteToken and QL.RouteToken()
	if existing and existing ~= pending.token then return false end
	local level = QL.QuestLevel and QL.QuestLevel(id)
	local above = tonumber(QL.DB().planLevelAbove) or 3
	-- the Route page's level limit holds here too: a follow-up above it is not offered for the plan
	if type(level) == 'number' and level > 0 and tonumber(ctx.level) and level > ctx.level + above then
		QL.Print(L('%s (level %d) is above your route level limit (+%d): not added to the plan.'):format(QL.QuestTitle(id), level, above), 'info')
		return false
	end
	local text = QL.QuestTitle(id) .. '\n'
	if type(level) ~= 'number' or level <= 0 or not tonumber(ctx.level) then
		text = text .. L('Quest level is unknown.')
	else
		text = text .. L('Quest level %d suits your level.'):format(level)
	end
	local dist = routeProximity(id, ctx)
	text = text .. '\n' .. L(not dist and 'Distance to the route is unknown.' or dist <= 600 and 'Near a route stop (straight-line estimate).' or 'Far from route stops (straight-line estimate).')
	local action = existing and L('Add to plan') or L('Start guide')
	local dialog = QL.Theme.Confirm(L('THE CHAIN CONTINUES'), text, action, function()
		local current = QL.RouteToken and QL.RouteToken()
		local fresh = QL.Context()
		if not fresh.log or not fresh.log[id] then QL.Print(L('Quest is no longer in your log.'), 'info'); return end
		if existing then
			if current ~= existing or not QL.AddRouteQuest(id, existing) then QL.Print(L('Route changed; review the quest before adding it.'), 'info') end
		elseif not current then
			QL.StartRoute({id})
		else
			QL.Print(L('Route changed; review the quest before adding it.'), 'info')
		end
	end)
	if dialog and dialog.no then dialog.no:SetLabel(L('Later')) end
	return true
end

QL.Event('QUEST_ACCEPTED', function(_, a, b)
	local id = tonumber(b) or tonumber(a)
	if not id or not routeFollowUps[id] then return end
	local function offer() pcall(QL.OfferAcceptedRouteChain, id) end
	if C_Timer and C_Timer.After then C_Timer.After(0.1, offer) else offer() end
end)

local function noteCurrent()
	if not QL.CurrentQuest then return end
	local ok, id = pcall(QL.CurrentQuest)
	if not ok or not id or recent[1] == id then return end
	recent = { id, recent[1] }
end
QL.On("STATE_CHANGED", noteCurrent)
QL.On("ARROW_CHANGED", noteCurrent)

-- the quest to offer after `doneId`: ready ones first, then by level (QL.LogQuests)
function QL.NextQuestAfter(doneId, ctx)
	ctx = ctx or QL.Context()
	for _, id in ipairs(QL.LogQuests(ctx, doneId)) do
		if ctx.log[id] and QL.NodeStatus(id, ctx) ~= "done" then return id end
	end
	return nil
end

function QL.OfferNextQuest(doneId)
	if QL.DB().nextQuestOffer == false then return false end
	if QL.RouteActive and QL.RouteActive() then return false end
	local ctx = QL.Context()
	local nextId = QL.NextQuestAfter(doneId, ctx)
	if not nextId then return false end
	local q = QL.ArrowQuest and QL.ArrowQuest()
	if q and q ~= doneId and ctx.log[q] then return false end -- already pointing at another logged quest
	local T, C = QL.Theme, QL.Theme.HUD
	local ready = ctx.complete and ctx.complete[nextId]
	local lines = T.Hex(C.text) .. QL.QuestTitle(nextId) .. "|r"
	if ready then lines = lines .. "  " .. T.Hex(T.STATUS.done) .. L("ready to hand in") .. "|r" end
	lines = lines .. "\n" .. T.Hex(C.dim) .. L("Click: switch to it") .. "|r"
	QL.lastNextOffer = nextId
	if QL.DB().toasts ~= false and QL.Toast then
		QL.Toast(lines, "quest", {
			head = L("NEXT QUEST?"),
			icon = select(1, QL.QuestPicture(nextId)),
			crop = select(2, QL.QuestPicture(nextId)),
			life = NEXT_LIFE,
			onClick = function() if QL.SetArrowTarget then QL.SetArrowTarget(nextId) end end,
		})
	else
		QL.Chat(L("Next quest: ") .. QL.QuestTitle(nextId))
	end
	return true
end

-- The chain goes on: the quest(s) that follow a handed-in one. -> questId, "available" | "toolow", level
function QL.ChainFollowUp(doneId, ctx)
	ctx = ctx or QL.Context()
	local lowId
	for _, e in ipairs(QL.Dependents(doneId)) do
		local id, kind = e[1], e[2]
		if kind ~= "parent" and id and id ~= doneId then
			local st = QL.NodeStatus(id, ctx)
			if st == "available" then return id, "available" end
			if st == "toolow" and not lowId then lowId = id end
		end
	end
	if lowId then return lowId, "toolow", tonumber(QL.Q(lowId, "requiredLevel")) end
	return nil
end

-- A card for the next quest of the chain: a click points the arrow at it; too high a level says so.
function QL.OfferChainQuest(doneId)
	if QL.DB().nextQuestOffer == false then return false end
	if routeTurnIns[doneId] and now() <= routeTurnIns[doneId] then return true end
	local ctx = QL.Context()
	ctx.done = ctx.done or {}
	ctx.done[doneId] = true -- the cached context may not know the hand-in yet
	if ctx.log then ctx.log[doneId] = nil end
	local id, state, need = QL.ChainFollowUp(doneId, ctx)
	if not id then return false end
	local T, C = QL.Theme, QL.Theme.HUD
	local lines = T.Hex(C.text) .. QL.QuestTitle(id) .. "|r"
	local icon, crop = QL.QuestPicture(id)
	if state == "available" then
		lines = lines .. "\n" .. T.Hex(C.dim) .. L("Click: head to it") .. "|r"
		QL.lastChainOffer = id
		if QL.DB().toasts ~= false and QL.Toast then
			QL.Toast(lines, "quest", {
				head = L("THE CHAIN CONTINUES"), icon = icon, crop = crop, life = NEXT_LIFE,
				onClick = function() if QL.SetArrowTarget then QL.SetArrowTarget(id) end end,
			})
		else
			QL.Chat(L("Next in the chain: ") .. QL.QuestTitle(id))
		end
	else
		local msg = need and L("This quest is not suitable for your level yet (needs level %d)"):format(need)
			or L("This quest is not suitable for your level yet")
		lines = lines .. "\n" .. T.Hex(C.muted) .. msg .. "|r"
		QL.lastChainOffer = id
		if QL.DB().toasts ~= false and QL.Toast then
			QL.Toast(lines, "warn", { head = L("THE CHAIN CONTINUES"), icon = icon, crop = crop, life = NEXT_LIFE })
		else
			QL.Chat(QL.QuestTitle(id) .. ": " .. msg)
		end
	end
	return true
end

-- The last quest of a chain is handed in: a card says the chain is complete. Only a chain of three
-- or more quests whose every quest is done now (a chain that goes on has its own card above, and a
-- chain with a closed side branch never counts as complete). -> true when a card was shown.
function QL.OfferChainComplete(doneId)
	if QL.DB().nextQuestOffer == false then return false end
	-- the cached context may not know the hand-in yet: ask on a copy that does, never change the shared one
	local real = QL.Context()
	local ctx = setmetatable({ done = {}, log = {} }, { __index = real })
	for k, v in pairs(real.done or {}) do ctx.done[k] = v end
	for k, v in pairs(real.log or {}) do ctx.log[k] = v end
	ctx.done[doneId] = true
	ctx.log[doneId] = nil
	if QL.ClearChainCache then QL.ClearChainCache() end
	local sum = QL.ChainSummary(doneId, ctx)
	if QL.ClearChainCache then QL.ClearChainCache() end -- the answer came from a copy: keep none of it
	if not sum or (sum.size or 0) < 3 or (sum.doneCount or 0) < sum.size then return false end
	local T, C = QL.Theme, QL.Theme.HUD
	local title = QL.QuestTitle(doneId)
	QL.lastChainDone = doneId -- test hook
	if QL.DB().toasts ~= false and QL.Toast then
		local icon, crop = QL.QuestPicture(doneId)
		local text = T.Hex(C.text) .. title .. "|r\n" .. T.Hex(C.dim) .. L("%d quests done in this chain"):format(sum.size) .. "|r"
		QL.Toast(text, "success", { head = L("CHAIN COMPLETE"), icon = icon, crop = crop, life = NEXT_LIFE })
	else
		QL.Chat(L("Chain complete: ") .. title)
	end
	return true
end

QL.Event("QUEST_TURNED_IN", function(_, questId)
	questId = tonumber(questId)
	if not questId then return end
	local wasCurrent = recent[1] == questId or recent[2] == questId
	if wasCurrent then recent = {} end
	local function go()
		pcall(QL.OfferChainComplete, questId)
		local ok, shownChain = pcall(QL.OfferChainQuest, questId)
		if wasCurrent and not (ok and shownChain) then pcall(QL.OfferNextQuest, questId) end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.8, go) else go() end
end)

-- Timed quests ------------------------------------------------------------------------------------------
-- A quest with a clock (an escort, a race) says so when it is taken, and again with two minutes and
-- thirty seconds left: a card (a chat line with toasts off), a click turns the arrow to the quest.
-- The client's own list is the only source (C_QuestLog.GetQuestTimers: { questID, questTimer } with
-- the seconds left); a client that gives nothing leaves this silent. Polled every 5 s, and the poll
-- touches no quest-log context. Test hooks QL.lastTimerCard, QL.ResetQuestTimers.
local timerTold = {} -- id -> { stage = 0 told at start | 1 two minutes | 2 thirty seconds }
local timerNew -- the quest just taken: its first sight gets the "TIMED QUEST" card

-- id -> seconds left, for the quests that have a clock; nil when none
function QL.TimedQuests()
	local Q = C_QuestLog
	if not (Q and Q.GetQuestTimers) then return nil end
	local ok, list = pcall(Q.GetQuestTimers)
	if not ok or type(list) ~= "table" then return nil end
	local out
	for _, t in ipairs(list) do
		if type(t) == "table" and tonumber(t.questID) and tonumber(t.questTimer) then
			out = out or {}
			out[tonumber(t.questID)] = tonumber(t.questTimer)
		end
	end
	return out
end

local function clockText(sec)
	sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
	return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

local function timerCard(id, left, kind, head)
	QL.lastTimerCard = { id = id, kind = kind, left = left }
	local T, C = QL.Theme, QL.Theme.HUD
	local title = QL.QuestTitle(id)
	local line = L("Time left: %s"):format(clockText(left))
	if QL.DB().toasts ~= false and QL.Toast then
		local icon, crop = QL.QuestPicture(id)
		QL.Toast(T.Hex(C.text) .. title .. "|r\n" .. T.Hex(C.dim) .. line .. "|r", kind, {
			head = head, icon = icon, crop = crop, life = kind == "info" and 6 or 8,
			onClick = function() if QL.SetArrowTarget then QL.SetArrowTarget(id) end end,
		})
	else
		QL.Chat(title .. ": " .. line)
	end
end

function QL.CheckQuestTimers()
	local timed = QL.TimedQuests()
	if not timed then timerTold = {}; return end
	for id in pairs(timerTold) do
		if not timed[id] then timerTold[id] = nil end -- handed in, abandoned or failed
	end
	for id, left in pairs(timed) do
		local t = timerTold[id]
		if not t then
			t = { stage = 0 }
			timerTold[id] = t
			if id == timerNew then
				timerNew = nil
				timerCard(id, left, "info", L("TIMED QUEST"))
			end
		end
		if left <= 30 and t.stage < 2 then
			t.stage = 2
			timerCard(id, left, "error", L("TIME IS RUNNING OUT"))
		elseif left <= 120 and t.stage < 1 then
			t.stage = 1
			timerCard(id, left, "warn", L("TIME IS RUNNING OUT"))
		end
	end
end

function QL.ResetQuestTimers() timerTold = {}; timerNew = nil; QL.lastTimerCard = nil end

QL.Event("QUEST_ACCEPTED", function(_, a, b)
	-- this client sends (log index, quest id); a plain id comes alone elsewhere (as Current.lua reads it)
	timerNew = tonumber(type(b) == "number" and b or a)
	if C_Timer and C_Timer.After then C_Timer.After(0.6, function() pcall(QL.CheckQuestTimers) end) end
end)

QL.On("LOGIN", function()
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, function() pcall(QL.CheckQuestTimers) end) end
end)

-- Quest accepted ---------------------------------------------------------------------------------------
-- A card about the quest you just took (setting acceptShow = "card", QuestCard.lua's QUEST_ACCEPTED):
-- its title, objective, XP, distance, where it stands on a running route (or in its chain) and the
-- route's next stop; a click shows its details (QL.ShowQuestPreview). Not when the chain-continuation
-- question covers it; held in combat. Test hook QL.lastAcceptedCard.
local ACCEPT_LIFE = 9
local acceptWaiting
local STAGE_WORD = { pickup = "Pick up", objective = "Do", turnin = "Turn in" }

local function firstSentence(text, max)
	if type(text) ~= "string" or text == "" then return nil end
	text = text:gsub("%s+", " ")
	local first = text:match("^(.-[%.!?])%s") or text
	if #first > max then first = first:sub(1, max - 3):gsub("%s+%S*$", "") .. "..." end
	return first
end

function QL.ShowAcceptedCard(id)
	id = tonumber(id)
	if not id then return nil end
	if QL.PendingRouteChain and QL.PendingRouteChain(id) then return nil end
	if inCombat() then acceptWaiting = id; return nil end
	local T, C = QL.Theme, QL.Theme.HUD
	local ctx = QL.Context()
	local title = QL.QuestTitle(id)
	-- the head: the route's stop, else the chain's place, else plain
	local head = L("QUEST ACCEPTED")
	local ri = QL.RouteActive and QL.RouteActive() and QL.RouteInfo and QL.RouteInfo()
	local pos
	if ri and type(ri.order) == "table" then
		for i, q in ipairs(ri.order) do if q == id then pos = i; break end end
	end
	if pos then
		head = L("ROUTE · STOP %d/%d"):format(pos, #ri.order)
	else
		local ch = QL.ChainSummary and QL.ChainSummary(id, ctx)
		if ch and ch.index and ch.total then head = L("CHAIN %d/%d"):format(ch.index, ch.total) end
	end
	local lines = {}
	lines[#lines + 1] = (QL.LevelMarkup and (QL.LevelMarkup(id, ctx) .. "  ") or "") .. T.Hex(C.text) .. title .. "|r"
	local obj = firstSentence(QL.QuestObjectives and QL.QuestObjectives(id), 90)
	if obj then lines[#lines + 1] = T.Hex(C.muted) .. obj .. "|r" end
	local bits = {}
	local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
	if type(xp) == "number" and xp > 0 then bits[#bits + 1] = T.Hex(T.STATUS.done) .. "+" .. QL.XPText(xp) .. "|r" end
	local where = QL.DistanceText and QL.DistanceText(id, ctx)
	if where then bits[#bits + 1] = where end
	if #bits > 0 then lines[#lines + 1] = table.concat(bits, T.Hex(C.dim) .. "  ·  |r") end
	-- on a route: what comes after it
	local nextId = pos and ri.order[pos + 1]
	if nextId then
		local stage = QL.QuestStage and QL.QuestStage(nextId, ctx)
		lines[#lines + 1] = T.Hex(C.dim) .. L("Next: ") .. "|r" .. (stage and (L(STAGE_WORD[stage]) .. ": ") or "") .. QL.QuestTitle(nextId)
	end
	-- in a group, and the game lets this quest be pushed: the card stays until you close it and carries
	-- the two buttons (Share with party | Details); alone it is the plain 9 s card, a click = details
	local inGroup = type(rawget(_G, "IsInGroup")) == "function" and select(2, pcall(IsInGroup)) == true
	local canShare = inGroup and QL.ShareQuest and QL.CanShareQuest and QL.CanShareQuest(id) or false
	if not canShare then lines[#lines + 1] = T.Hex(C.dim) .. L("Click: details") .. "|r" end
	local text = table.concat(lines, "\n")
	local function details()
		if QL.ShowQuestPreview then
			QL.ShowQuestPreview({ id }, id, { kicker = L("QUEST ACCEPTED"), heading = QL.QuestTitle(id),
				note = L("In your log now: what it asks, where it is done and what it gives.") })
		end
	end
	QL.lastAcceptedCard = { id = id, head = head, text = text, onClick = details, sticky = canShare or nil }
	if QL.DB().toasts ~= false and QL.Toast then
		local icon, crop = QL.QuestPicture(id)
		if canShare then
			QL.Toast(text, "quest", { head = head, icon = icon, crop = crop, sticky = true, buttons = {
				{ label = L("Share with party"), primary = true, onClick = function() QL.ShareQuest(id) end },
				{ label = L("Details"), onClick = details },
			} })
		else
			QL.Toast(text, "quest", { head = head, icon = icon, crop = crop, life = ACCEPT_LIFE, onClick = details })
		end
	else
		QL.Chat(L("Quest accepted: ") .. title)
	end
	return QL.lastAcceptedCard
end

QL.Event("PLAYER_REGEN_ENABLED", function()
	local id = acceptWaiting
	acceptWaiting = nil
	if id then pcall(QL.ShowAcceptedCard, id) end
end)

-- New quests nearby -------------------------------------------------------------------------------------
-- While you travel, the same planner as My adventure (Plan.lua: your level limit, grey quests, the
-- search radius, quests not taken yet) looks around you now and then: after about 150 yd walked (at
-- most every 20 s), on a new zone, a level up and a hand-in. Quests it finds that you have not taken
-- and were not told about this session come as one card, "NEW QUESTS NEARBY"; a click opens My
-- adventure. Not in combat (held until it ends), not on a taxi, never a quest already on your route.
-- Setting nearbyOffers (on). Test hooks QL.lastNearbyOffer, QL.ResetNearbyOffers.

local OFFER_MOVE, OFFER_EVERY, OFFER_SHOW = 150, 20, 3
local offered = {}      -- questId -> true once told (this session)
local offerState = { at = -1000 }

-- Pure: the plan's quests not taken yet and not told about, in the plan's order (nearest first).
-- range = { level, above, below }: only quests from `below` levels under yours to `above` over it.
function QL.NewNearbyQuests(plan, told, skip, range)
	local out, seen = {}, {}
	if not plan or type(plan.stops) ~= "table" then return out end
	for _, stop in ipairs(plan.stops) do
		for _, st in ipairs(stop.steps or {}) do
			local id = st.id
			local info = plan.info and plan.info[id]
			if id and not seen[id] and st.stage == "pickup" and not (info and info.logged)
				and not (told and told[id]) and not (skip and skip(id)) then
				local lv = info and info.level
				local inRange = true
				if range and range.level then
					inRange = type(lv) == "number" and lv <= range.level + (range.above or 0) and lv >= range.level - (range.below or 0)
				end
				if inRange then
					seen[id] = true
					out[#out + 1] = { id = id, level = lv, xp = info and info.xp }
				end
			end
		end
	end
	return out
end

-- the card's lines, one per quest: its picture, level and title, then who gives it, how far, the XP
local function offerRows(list)
	local C = QL.Theme.HUD
	local ctx = QL.Context()
	local rows = {}
	for i, q in ipairs(list) do
		if i > OFFER_SHOW then break end
		local giver = QL.QuestStarter and QL.QuestStarter(q.id)
		local where = QL.DistanceText and QL.DistanceText(q.id, ctx) or nil
		local xp = QL.QuestXPAt and QL.QuestXPAt(q.id, ctx.level)
		local sub = {}
		if giver and giver.name then sub[#sub + 1] = giver.name end
		if where then sub[#sub + 1] = where end
		if type(xp) == "number" and xp > 0 then sub[#sub + 1] = (QL.FormatNumber and QL.FormatNumber(xp) or xp) .. " XP" end
		local pic, crop = QL.QuestPicture(q.id)
		rows[#rows + 1] = {
			icon = pic, crop = crop,
			title = (QL.LevelMarkup and (QL.LevelMarkup(q.id, ctx) .. "  ") or "") .. QL.QuestTitle(q.id),
			color = QL.TitleColor and QL.TitleColor(q.id, ctx) or C.text,
			sub = table.concat(sub, "  ·  "),
		}
	end
	local foot = #list > OFFER_SHOW and (L("and %d more"):format(#list - OFFER_SHOW) .. "  ·  ") or ""
	return rows, foot .. L("Click: see the quests")
end

local function offerCard(list)
	local T, C = QL.Theme, QL.Theme.HUD
	local ctx = QL.Context()
	local lines = {}
	for i, q in ipairs(list) do
		if i > OFFER_SHOW then break end
		local giver = QL.QuestStarter and QL.QuestStarter(q.id)
		-- straight line from where you stand to the giver
		local where = QL.DistanceText and QL.DistanceText(q.id, ctx) or nil
		lines[#lines + 1] = (QL.LevelMarkup and (QL.LevelMarkup(q.id, ctx) .. "  ") or "") .. T.Hex(C.text) .. QL.QuestTitle(q.id) .. "|r"
			.. T.Hex(C.muted) .. ((giver and giver.name) and ("  ·  " .. giver.name) or "") .. (where and ("  ·  " .. where) or "") .. "|r"
	end
	if #list > OFFER_SHOW then lines[#lines + 1] = T.Hex(C.muted) .. L("and %d more"):format(#list - OFFER_SHOW) .. "|r" end
	lines[#lines + 1] = T.Hex(C.dim) .. L("Click: see the quests") .. "|r"
	return table.concat(lines, "\n")
end

-- The quests a "new quests nearby" card offered, in a window of their own: the list on the left
-- (level, title, giver, distance), the main window's detail panel (QL.Inspector: the giver in 3D,
-- objective, tasks, rewards, buttons) on the right for the one picked. QuestLineageQuestPreview,
-- draggable (questPreviewPoint), Escape closes. QL.ShowQuestPreview(ids, pick); test hook
-- QL.questPreview.
local preview
local PV_W, PV_H, PV_LIST = 800, 560, 290

local function previewRow(i)
	local T, C = QL.Theme, QL.Theme.C
	local r = CreateFrame("Button", "QuestLineagePreviewRow" .. i, preview.list)
	r:SetSize(PV_LIST - 24, 50)
	r.bg = T.Fill(r, { 0, 0, 0, 0 })
	-- what the quest is about: the item it collects, else the quest mark
	r.pic = r:CreateTexture(nil, "ARTWORK")
	r.pic:SetSize(30, 30)
	r.pic:SetPoint("LEFT", 12, 0)
	r.bar = r:CreateTexture(nil, "OVERLAY")
	r.bar:SetTexture(T.WHITE)
	r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
	r.bar:SetWidth(3)
	T.Gradient(r.bar, "VERTICAL", C.accent2, C.accent)
	r.title = T.Text(r, 13, C.text, nil, true)
	r.title:SetPoint("TOPLEFT", 52, -9); r.title:SetPoint("RIGHT", -10, 0)
	r.title:SetJustifyH("LEFT")
	if r.title.SetWordWrap then r.title:SetWordWrap(false) end
	r.sub = T.Text(r, 11, C.muted)
	r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -5); r.sub:SetPoint("RIGHT", -10, 0)
	r.sub:SetJustifyH("LEFT")
	if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
	r:SetScript("OnClick", function(self) if self.questId then QL.ShowQuestPreview(nil, self.questId) end end)
	r:SetScript("OnEnter", function(self) if not self.active then T.Color(self.bg, C.rowHover) end end)
	r:SetScript("OnLeave", function(self) if not self.active then T.Color(self.bg, { 0, 0, 0, 0 }) end end)
	return r
end

local function buildPreview()
	if preview or not (CreateFrame and UIParent and QL.Inspector) then return preview end
	local T, C = QL.Theme, QL.Theme.C
	local f = CreateFrame("Frame", "QuestLineageQuestPreview", UIParent)
	preview = f
	f:SetSize(PV_W, PV_H)
	local pt = QL.DB().questPreviewPoint
	if type(pt) == "table" and tonumber(pt[1]) and tonumber(pt[2]) then
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pt[1], pt[2])
	else
		f:SetPoint("CENTER", 0, 40)
	end
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	if f.SetClampedToScreen then f:SetClampedToScreen(true) end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then QL.DB().questPreviewPoint = { left, top } end
	end)
	T.Fill(f, C.bg)
	T.Border(f, C.line)
	if T.Glow then T.Glow(f, C.accent) end
	local stripe = f:CreateTexture(nil, "OVERLAY")
	stripe:SetTexture(T.WHITE)
	stripe:SetPoint("TOPLEFT", 1, -1); stripe:SetPoint("TOPRIGHT", -1, -1)
	stripe:SetHeight(3)
	T.Gradient(stripe, "HORIZONTAL", C.accent, C.accent2)
	f.close = T.CloseButton(f)
	f.close:SetPoint("TOPRIGHT", -6, -8)
	-- the left column: heading, the quests, a button to the plan
	local side = CreateFrame("Frame", nil, f)
	side:SetPoint("TOPLEFT", 1, -4); side:SetPoint("BOTTOMLEFT", 1, 1)
	side:SetWidth(PV_LIST)
	T.Fill(side, C.sidebar)
	T.Line(side, C.line, "RIGHT")
	f.kicker = T.Text(side, 10, C.accent, nil, true)
	f.kicker:SetPoint("TOPLEFT", 16, -18)
	f.heading = T.Text(side, 16, C.text, nil, true)
	f.heading:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -6)
	f.heading:SetPoint("RIGHT", side, "RIGHT", -14, 0)
	f.heading:SetJustifyH("LEFT")
	f.note = T.Text(side, 11, C.muted)
	f.note:SetPoint("TOPLEFT", f.heading, "BOTTOMLEFT", 0, -6)
	f.note:SetPoint("RIGHT", side, "RIGHT", -14, 0)
	f.note:SetJustifyH("LEFT")
	if f.note.SetWordWrap then f.note:SetWordWrap(true) end
	-- "Quests nearby" mode: how far to look, - and + (also a slider on the Nearby quests settings page)
	f.radiusRow = CreateFrame("Frame", nil, side)
	f.radiusRow:SetPoint("TOPLEFT", 16, -92)
	f.radiusRow:SetSize(PV_LIST - 32, 26)
	f.radiusLess = T.Button(f.radiusRow, 30, 24)
	f.radiusLess:SetPoint("LEFT", 0, 0)
	f.radiusLess:SetLabel("-")
	f.radiusMore = T.Button(f.radiusRow, 30, 24)
	f.radiusMore:SetPoint("RIGHT", 0, 0)
	f.radiusMore:SetLabel("+")
	f.radiusText = T.Text(f.radiusRow, 11, C.text, nil, true)
	f.radiusText:SetPoint("CENTER", 0, 0)
	f.radiusLess:SetScript("OnClick", function() QL.NearbyRadiusStep(-1) end)
	f.radiusMore:SetScript("OnClick", function() QL.NearbyRadiusStep(1) end)
	f.radiusRow:Hide()
	f.list = CreateFrame("Frame", nil, side)
	f.list:SetPoint("TOPLEFT", 12, -92); f.list:SetPoint("BOTTOMRIGHT", -12, 64)
	f.rows = {}
	f.plan = T.Button(side, PV_LIST - 32 - 96, 32)
	f.plan:SetPoint("BOTTOMLEFT", 16, 18)
	-- a plain Close beside it (not everyone knows Escape closes it)
	f.closeBtn = T.Button(side, 88, 32)
	f.closeBtn:SetPoint("LEFT", f.plan, "RIGHT", 8, 0)
	f.closeBtn:SetScript("OnClick", function() f:Hide() end)
	f.plan:SetActive(true)
	f.plan:SetScript("OnClick", function()
		f:Hide()
		if QL.OpenPlan then QL.OpenPlan() end
	end)
	-- the right: the quest's details, as in the main window
	f.inspector = QL.Inspector.New(f)
	f.inspector.frame:SetPoint("TOPLEFT", PV_LIST + 1, -4)
	f.inspector.frame:SetPoint("BOTTOMRIGHT", -1, 1)
	-- the corner cross above the detail panel (it would hide under its hero)
	f.close:SetFrameLevel((f.inspector.frame:GetFrameLevel() or 1) + 50)
	f.stripe = stripe
	QL.Theme.Glow(f, C.accent)
	f:Hide()
	f:SetScript("OnUpdate", function(self, elapsed)
		if not (self.opts and self.opts.nearby) then return end
		self.since = (self.since or 0) + (elapsed or 0)
		if self.since >= 5 then self.since = 0; pcall(QL.RefreshNearbyList) end
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, "QuestLineageQuestPreview") end
	if T.RewriteOnFirstShow then T.RewriteOnFirstShow(f) end
	QL.questPreview = f
	return f
end

local function drawPreview()
	local f = preview
	if not f then return end
	local T, C = QL.Theme, QL.Theme.C
	local ctx = QL.Context()
	local ids = f.ids or {}
	local o = f.opts or {}
	local db = QL.DB()
	local nearby = o.nearby and true or false
	local radius = math.max(250, math.min(3000, tonumber(db.nearbyRadius) or 1000))
	f.kicker:SetText(nearby and L("QUESTS NEARBY") or o.kicker or (#ids == 1 and L("A NEW QUEST NEARBY") or L("NEW QUESTS NEARBY")))
	if nearby then
		local far = QL.FormatDistance and QL.FormatDistance(radius) or tostring(radius)
		f.heading:SetText(#ids == 0 and L("Nothing to take within %s"):format(far)
			or (#ids == 1 and L("1 quest within %s"):format(far) or L("%d quests within %s"):format(#ids, far)))
		f.radiusText:SetText(L("Within %s"):format(far))
	else
		f.heading:SetText(o.heading or (#ids == 1 and L("1 quest around you") or L("%d quests around you"):format(#ids)))
	end
	f.note:SetText(o.note or L("Your level %d  ·  quests from %d below to %d above"):format(
		tonumber(ctx.level) or 0, tonumber(db.nearbyBelow) or 4, tonumber(db.nearbyAbove) or 2))
	f.radiusRow:SetShown(nearby)
	f.list:ClearAllPoints()
	f.list:SetPoint("TOPLEFT", 12, nearby and -126 or -92); f.list:SetPoint("BOTTOMRIGHT", -12, 64)
	f.plan:SetLabel(L("Plan them in My adventure"))
	f.closeBtn:SetLabel(L("Close"))
	local y = 0
	for i, id in ipairs(ids) do
		local r = f.rows[i] or previewRow(i)
		f.rows[i] = r
		r.questId = id
		r.active = id == f.pick
		T.Color(r.bg, r.active and C.rowActive or { 0, 0, 0, 0 })
		r.bar:SetShown(r.active)
		r.title:SetText((QL.LevelMarkup and (QL.LevelMarkup(id, ctx) .. "  ") or "") .. QL.QuestTitle(id))
		local pic, crop = QL.QuestPicture(id)
		r.pic:SetTexture(pic)
		if crop then r.pic:SetTexCoord(0.08, 0.92, 0.08, 0.92) else r.pic:SetTexCoord(0, 1, 0, 1) end
		local giver = QL.QuestStarter and QL.QuestStarter(id)
		local where = QL.DistanceText and QL.DistanceText(id, ctx) or nil
		local parts = {}
		if giver and giver.name then parts[#parts + 1] = giver.name end
		if where then parts[#parts + 1] = where end
		local xp = QL.QuestXPAt and QL.QuestXPAt(id, ctx.level)
		if type(xp) == "number" and xp > 0 then parts[#parts + 1] = (QL.FormatNumber and QL.FormatNumber(xp) or xp) .. " XP" end
		r.sub:SetText(table.concat(parts, "  ·  "))
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, y)
		r:Show()
		y = y - 54
	end
	for i = #ids + 1, #f.rows do f.rows[i]:Hide(); f.rows[i].questId = nil end
	if f.pick then
		local ok, chain = pcall(QL.BuildChain, f.pick, ctx)
		f.inspector:Show(f.pick, ok and chain or nil)
	elseif f.inspector.Clear then
		f.inspector:Clear()
	end
end

-- Open the window on these quests (ids nil: the ones shown), the picked one in the detail panel.
-- opts = { kicker, heading, note } replace the "new quests nearby" texts (My adventure's stops).
function QL.ShowQuestPreview(ids, pick, opts)
	local f = buildPreview()
	if not f then return end
	if ids then f.opts = opts end
	if ids then
		local list = {}
		for _, q in ipairs(ids) do list[#list + 1] = type(q) == "table" and q.id or q end
		f.ids = list
	end
	f.pick = pick or f.pick
	-- the window says it all: a tooltip left open by the click (a stop, a card) goes
	if QL.Tip then QL.Tip():Hide() end
	local valid = false
	for _, id in ipairs(f.ids or {}) do if id == f.pick then valid = true end end
	if not valid then f.pick = f.ids and f.ids[1] end
	f:Show()
	drawPreview()
	-- the arrow points at the picked quest's giver, as a quest click does elsewhere
	if f.pick and QL.SetArrowTarget and not (f.opts and f.opts.nearby) and not (QL.RouteActive and QL.RouteActive()) then QL.SetArrowTarget(f.pick, true) end
	return f
end

QL.On("SETTING_CHANGED", function(key)
	if key == "lang" and preview and preview:IsShown() then pcall(drawPreview) end
	if (key == "nearbyRadius" or key == "nearbyAbove" or key == "nearbyBelow") and QL.RefreshNearbyList then pcall(QL.RefreshNearbyList) end
end)

-- The quests near you right now: not taken yet, from `nearbyBelow` levels under yours to `nearbyAbove`
-- over it, within `nearbyRadius` yards (straight line), nearest first. Same planner as the card.
function QL.NearbyList()
	local ctx = QL.Context()
	local db = QL.DB()
	local above = math.max(0, math.min(10, tonumber(db.nearbyAbove) or 2))
	local below = math.max(0, math.min(10, tonumber(db.nearbyBelow) or 4))
	local radius = math.max(250, math.min(3000, tonumber(db.nearbyRadius) or 1000))
	if not QL.BuildGuidePlan then return {} end
	local ok, plan = pcall(QL.BuildGuidePlan, ctx, { available = true, above = above, grey = true, limit = 60, radius = radius })
	if not ok or not plan then return {} end
	return QL.NewNearbyQuests(plan, nil, nil, { level = tonumber(ctx.level), above = above, below = below })
end

function QL.NearbyRadiusStep(dir)
	local v = tonumber(QL.DB().nearbyRadius) or 1000
	QL.Set("nearbyRadius", math.max(250, math.min(3000, v + (dir < 0 and -250 or 250))))
end

-- count again while the window shows "quests nearby" (a step, a setting, a quest taken, the clock)
function QL.RefreshNearbyList()
	local f = preview
	if not (f and f:IsShown() and f.opts and f.opts.nearby) then return end
	local ids, valid = {}, false
	for _, q in ipairs(QL.NearbyList()) do ids[#ids + 1] = q.id end
	for _, id in ipairs(ids) do if id == f.pick then valid = true end end
	f.ids = ids
	if not valid then f.pick = ids[1] end
	drawPreview()
end

-- The side tab "Nearby quests": the quest preview window on what is around you, with the distance steps.
function QL.ShowNearbyList()
	local f = buildPreview()
	if not f then return nil end
	f.opts = { nearby = true }
	f.ids, f.pick, f.since = {}, nil, 0
	if QL.Tip then QL.Tip():Hide() end
	f:Show()
	QL.RefreshNearbyList()
	return f
end

function QL.ToggleNearbyList()
	if preview and preview:IsShown() and preview.opts and preview.opts.nearby then preview:Hide() else QL.ShowNearbyList() end
end

-- Look around now (force: whatever the distance and the time since the last look).
function QL.CheckNearbyOffers(force)
	if QL.DB().nearbyOffers == false or not QL.BuildGuidePlan then return nil end
	if QL.DataStatus and QL.DataStatus() ~= "ok" then return nil end
	if QL.IndexReady and not QL.IndexReady() then return nil end
	if UnitOnTaxi and UnitOnTaxi("player") then return nil end
	if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return nil end
	local map, px, py = QL.PlayerPosition()
	if not map or not px then return nil end
	local inst, wx, wy
	if QL.WorldPoint then inst, wx, wy = QL.WorldPoint(map, px, py) end
	local t = now()
	if not force then
		if t - offerState.at < OFFER_EVERY then return nil end
		if offerState.inst == inst and wx and offerState.wx then
			local d = math.sqrt((wx - offerState.wx) ^ 2 + (wy - offerState.wy) ^ 2)
			if d < OFFER_MOVE then return nil end
		end
	end
	if inCombat() then offerState.pending = true; return nil end
	offerState.at, offerState.inst, offerState.wx, offerState.wy = t, inst, wx, wy
	offerState.pending = nil
	local ctx = QL.Context()
	-- its own level range (settings nearbyAbove / nearbyBelow), not the plan's: the planner is asked
	-- for the widest (grey ones too, a long list) and the range is applied to what it found
	local db = QL.DB()
	local above = math.max(0, math.min(10, tonumber(db.nearbyAbove) or 2))
	local below = math.max(0, math.min(10, tonumber(db.nearbyBelow) or 4))
	local radius = math.max(250, math.min(3000, tonumber(db.nearbyRadius) or 1000))
	local ok, plan = pcall(QL.BuildGuidePlan, ctx, { available = true, above = above, grey = true, limit = 24, radius = radius })
	if not ok or not plan then return nil end
	local list = QL.NewNearbyQuests(plan, offered, function(id) return QL.RouteStop and QL.RouteStop(id) ~= nil end,
		{ level = tonumber(ctx.level), above = above, below = below })
	if #list == 0 then return list end
	for _, q in ipairs(list) do offered[q.id] = true end
	QL.lastNearbyOffer = list
	local text = offerCard(list)
	if QL.DB().toasts ~= false and QL.Toast then
		local rows, foot = offerRows(list)
		QL.Toast(text, "quest", {
			rows = rows, foot = foot,
			head = #list == 1 and L("A NEW QUEST NEARBY") or L("NEW QUESTS NEARBY") .. "  ·  " .. #list,
			onClick = function() if QL.ShowQuestPreview then QL.ShowQuestPreview(list) elseif QL.OpenPlan then QL.OpenPlan() end end,
			life = 10,
		})
	else
		QL.Chat(L("New quests nearby: ") .. #list .. " (" .. QL.QuestTitle(list[1].id) .. (#list > 1 and ", ..." or "") .. ")")
	end
	return list
end

function QL.ResetNearbyOffers()
	offered = {}
	offerState = { at = -1000 }
	QL.lastNearbyOffer = nil
end

local function offersSoon(delay)
	local function go() pcall(QL.CheckNearbyOffers, true) end
	if C_Timer and C_Timer.After then C_Timer.After(delay or 3, go) else go() end
end

if CreateFrame then
	local ticker = CreateFrame("Frame")
	local since = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		since = since + (elapsed or 0)
		if since < 5 then return end
		since = 0
		pcall(QL.CheckNearbyOffers)
	end)
end
QL.Event("PLAYER_LOGIN", function() offersSoon(20) end)
QL.Event("ZONE_CHANGED_NEW_AREA", function() offersSoon(4) end)
QL.Event("PLAYER_LEVEL_UP", function() offersSoon(4) end)
QL.Event("QUEST_TURNED_IN", function() offersSoon(4) end)
QL.Event("PLAYER_REGEN_ENABLED", function() if offerState.pending then offersSoon(1) end end)
-- a quest taken is no news: it leaves the plan by itself; a quest dropped may be told again
QL.Event("QUEST_REMOVED", function(_, id) id = tonumber(id); if id then offered[id] = nil end end)
