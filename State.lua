-- The character's quest state for Chain.lua: what is done, what is in the log (and complete),
-- level, race and class. Read from the client, cached until the quest log changes.
-- A context is a plain table, so tests build their own:
--   { level = n, raceFlag = bit, classFlag = bit,
--     done = { [id] = true }, log = { [id] = true }, complete = { [id] = true } }

local _, QL = ...

local cache

local function call(fn, ...)
	if not fn then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if ok then return a, b, c end
	return nil
end

-- 2^(id-1): the bit QuestieDB's race and class masks use for that id.
local function flag(id)
	if type(id) ~= "number" or id < 1 then return nil end
	return 2 ^ (id - 1)
end

-- The client lists only the quests under open headers: a zone header folded in the game's quest
-- log hides its quests from GetNumQuestLogEntries/GetInfo (so quests taken before QuestLineage, in
-- a log whose headers were folded long ago, were missing). The scan opens the folded headers,
-- reads, and folds them back at once (by title, bottom up, so the indices stay right), keeping the
-- log's selection. The quest-log events those toggles cause are its own: they are ignored for a
-- moment (`quietUntil`), or every scan would set off the next one.
local quietUntil = 0
local function header(i)
	if GetQuestLogTitle then
		local title, _, _, isHeader, isCollapsed = call(GetQuestLogTitle, i)
		return isHeader and true or false, isCollapsed and true or false, title
	end
	local info = C_QuestLog and call(C_QuestLog.GetInfo, i)
	if type(info) ~= "table" then return false, false, nil end
	return info.isHeader and true or false, info.isCollapsed and true or false, info.title
end
local function logCount()
	local Q = C_QuestLog
	local n = (Q and Q.GetNumQuestLogEntries and call(Q.GetNumQuestLogEntries)) or call(GetNumQuestLogEntries)
	return tonumber(n) or 0
end
local function withHeadersOpen(fn)
	local expand, collapse = rawget(_G, "ExpandQuestHeader"), rawget(_G, "CollapseQuestHeader")
	if type(expand) ~= "function" or type(collapse) ~= "function" then return fn() end
	local folded, any = {}, false
	for i = logCount(), 1, -1 do
		local isHeader, isCollapsed, title = header(i)
		if isHeader and isCollapsed then
			folded[title or i] = true
			any = true
			call(expand, i)
		end
	end
	if not any then return fn() end
	local selected = call(rawget(_G, "GetQuestLogSelection"))
	quietUntil = (call(GetTime) or 0) + 0.5
	local ok, err = pcall(fn)
	for i = logCount(), 1, -1 do
		local isHeader, isCollapsed, title = header(i)
		if isHeader and not isCollapsed and folded[title or i] then call(collapse, i) end
	end
	if type(selected) == "number" and selected > 0 then call(rawget(_G, "SelectQuestLogEntry"), selected) end
	QL.logHeadersOpened = (QL.logHeadersOpened or 0) + 1
	if not ok then error(err, 0) end
end

-- headers (optional): questID -> the log header it sits under (the game's own grouping: a zone, or
-- a category such as a class or a profession), for "All my quests"
local function scanLog(log, complete, headers, failed)
	headers = headers or {}
	failed = failed or {}
	withHeadersOpen(function()
		local Q = C_QuestLog
		if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
			local n = call(Q.GetNumQuestLogEntries) or 0
			local head
			for i = 1, n do
				local info = call(Q.GetInfo, i)
				if type(info) == "table" and info.isHeader then
					head = info.title
				elseif type(info) == "table" and info.questID and info.questID > 0 then
					log[info.questID] = true
					headers[info.questID] = head
					local isComplete = call(Q.IsComplete, info.questID)
					-- a timed quest whose time ran out: failed (red in the game's log), never ready
					if (Q.IsFailed and call(Q.IsFailed, info.questID)) or info.isFailed then
						failed[info.questID] = true
					elseif isComplete then
						complete[info.questID] = true
					end
				end
			end
			return
		end
		if GetNumQuestLogEntries and GetQuestLogTitle then
			local n = call(GetNumQuestLogEntries) or 0
			local head
			for i = 1, n do
				local title, _, _, isHeader, _, isComplete, _, questId = call(GetQuestLogTitle, i)
				if isHeader then
					head = title
				elseif type(questId) == "number" and questId > 0 then
					log[questId] = true
					headers[questId] = head
					if isComplete == 1 or isComplete == true then complete[questId] = true end
				end
			end
		end
	end)
end

-- done is asked per quest and remembered (the client has no "all completed" list here).
local function doneTable()
	return setmetatable({}, {
		__index = function(t, id)
			local v = false
			if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
				v = call(C_QuestLog.IsQuestFlaggedCompleted, id) and true or false
			elseif IsQuestFlaggedCompleted then
				v = call(IsQuestFlaggedCompleted, id) and true or false
			end
			rawset(t, id, v)
			return v
		end,
	})
end

function QL.Context()
	if cache then return cache end
	local _, _, raceId = call(UnitRace, "player")
	local _, _, classId = call(UnitClass, "player")
	local ctx = {
		level = call(UnitLevel, "player") or 1,
		raceFlag = flag(raceId),
		classFlag = flag(classId),
		done = doneTable(),
		log = {},
		complete = {},
		failed = {},    -- questID -> true: a timed quest whose time ran out
		logHeader = {}, -- questID -> its quest log header (the game's zone or category)
	}
	scanLog(ctx.log, ctx.complete, ctx.logHeader, ctx.failed)
	cache = ctx
	return ctx
end

-- STATE_CHANGED, after dropping the objective rows kept for the context (Current.lua): a kill or a
-- loot can change a counter ("3/8" -> "4/8") without a new context, and every window reads the rows
QL.FireStateChanged = function()
	if QL.ClearObjectiveRows then QL.ClearObjectiveRows() end
	QL.Fire("STATE_CHANGED")
end

function QL.ResetContext()
	cache = nil
	QL.FireStateChanged()
end

-- Abandoning a quest ----------------------------------------------------------------------------------

-- The quest's line in the quest log, or nil.
function QL.QuestLogIndex(id)
	local Q = C_QuestLog
	local i = Q and call(Q.GetLogIndexForQuestID, id)
	if type(i) == "number" and i > 0 then return i end
	i = call(GetQuestLogIndexByID, id)
	if type(i) == "number" and i > 0 then return i end
	if GetNumQuestLogEntries and GetQuestLogTitle then
		for n = 1, call(GetNumQuestLogEntries) or 0 do
			local _, _, _, isHeader, _, _, _, questId = call(GetQuestLogTitle, n)
			if not isHeader and questId == id then return n end
		end
	end
	return nil
end

-- Drops a quest from the log (the quest log's own Abandon, without its confirmation: callers ask
-- with QL.ConfirmAbandon). The classic calls first (select the line, mark it, abandon), as
-- Questie does on this client; else C_QuestLog's. true when the client took it.
function QL.AbandonQuest(id)
	id = tonumber(id)
	if not id then return false end
	local index = QL.QuestLogIndex(id)
	if index and SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
		local before = call(GetQuestLogSelection)
		call(SelectQuestLogEntry, index)
		call(SetAbandonQuest)
		call(AbandonQuest)
		if type(before) == "number" and before > 0 and before ~= index then call(SelectQuestLogEntry, before) end
	else
		local Q = C_QuestLog
		if not (Q and Q.SetSelectedQuest and Q.SetAbandonQuest and Q.AbandonQuest) then return false end
		call(Q.SetSelectedQuest, id)
		call(Q.SetAbandonQuest)
		call(Q.AbandonQuest)
	end
	-- the arrow and the window let go of it at once
	if QL.ArrowQuest and QL.ArrowQuest() == id and QL.ClearArrow then QL.ClearArrow() end
	QL.Print(QL.L("Quest abandoned: ") .. QL.QuestTitle(id), "info")
	QL.Fire("QUEST_ABANDONED", id)
	return true
end

-- Asks first (the theme's own dialog; it reads Turkish where the game's popups may not).
function QL.ConfirmAbandon(id)
	id = tonumber(id)
	if not id then return end
	local L = QL.L
	QL.Theme.Confirm(L("Abandon quest?"),
		L("%s leaves your quest log; what you collected for it may be lost. You can take it again from its giver."):format(QL.Theme.Hex(QL.Theme.C.text) .. QL.QuestTitle(id) .. "|r"),
		L("Abandon"), function() QL.AbandonQuest(id) end)
end

-- Sharing a quest with the party ------------------------------------------------------------------------

-- true when the client lets this quest be pushed to the party (the game decides: some quests are not
-- shareable). Where the client cannot tell, a logged quest is offered and the push itself answers.
function QL.CanShareQuest(id)
	id = tonumber(id)
	if not id or not rawget(_G, "QuestLogPushQuest") then return false end
	local Q = C_QuestLog
	if Q and Q.IsPushableQuest then
		local r = call(Q.IsPushableQuest, id)
		if r ~= nil then return r == true end
	end
	return true
end

-- Pushes a logged quest to the party, as the quest log's own Share button does: select the line, push,
-- put the selection back (the same dance as QL.AbandonQuest). true when it was sent.
function QL.ShareQuest(id)
	id = tonumber(id)
	if not id then return false end
	local L = QL.L
	if not call(IsInGroup) then
		QL.Print(L("You are not in a group."), "warn")
		return false
	end
	if not QL.CanShareQuest(id) then
		QL.Print(L("This quest cannot be shared."), "warn")
		return false
	end
	local index = QL.QuestLogIndex(id)
	if index and SelectQuestLogEntry then
		local before = call(GetQuestLogSelection)
		call(SelectQuestLogEntry, index)
		call(QuestLogPushQuest)
		if type(before) == "number" and before > 0 and before ~= index then call(SelectQuestLogEntry, before) end
	else
		local Q = C_QuestLog
		if not (Q and Q.SetSelectedQuest) then return false end
		local before = call(Q.GetSelectedQuest)
		call(Q.SetSelectedQuest, id)
		call(QuestLogPushQuest)
		if type(before) == "number" and before > 0 and before ~= id then call(Q.SetSelectedQuest, before) end
	end
	QL.sharedQuest = id -- test hook
	QL.Print(L("Shared with your party: ") .. QL.QuestTitle(id), "success")
	return true
end

-- The context is dropped at once on every quest-log event, but STATE_CHANGED (which makes plates,
-- the current quest window, quest areas, routes and the window recompute) fires once per burst:
-- QUEST_LOG_UPDATE comes several times a second in combat (every kill and loot), and each one
-- used to redo all of it. Rare events (accepted, turned in, removed, level up) fire at once.
local pending = false
local function fireState()
	pending = false
	QL.FireStateChanged()
end
-- An update inside the quiet moment may be a real one (a kill, a loot) arriving just after a scan, not
-- only the scan's echo: it used to be dropped, and the log stayed as it was (a quest done but still
-- counted) until the next quest event, minutes later. Now it is noted and checked once the moment is
-- over: each logged quest's completion by its id (no header is touched, so no new echo), the cache
-- dropped only when one changed, and STATE_CHANGED fired either way (the counters are read live, the
-- windows only redraw on it). The check sets off no scan of its own, so it cannot loop.
local missed, checking = false, false
local function questComplete(id)
	local Q = C_QuestLog
	if Q and Q.IsComplete then
		local c = call(Q.IsComplete, id)
		if c ~= nil then return c == true or c == 1 end
	end
	if rawget(_G, "IsQuestComplete") then
		local c = call(IsQuestComplete, id)
		if c ~= nil then return c == true or c == 1 end
	end
	return nil
end
function QL.CheckMissedLogUpdate()
	checking = false
	if not missed then return end
	missed = false
	if cache then
		for id in pairs(cache.log or {}) do
			local now = questComplete(id)
			if now ~= nil and now ~= (cache.complete[id] == true) and not cache.failed[id] then
				cache = nil
				break
			end
		end
	end
	QL.FireStateChanged()
end

QL.Event("QUEST_LOG_UPDATE", function()
	-- inside the quiet moment after a scan: maybe its own echo, maybe a real change; checked once it ends
	local t = call(GetTime) or 0
	if cache and t < quietUntil then
		missed = true
		if not checking and C_Timer and C_Timer.After then
			checking = true
			C_Timer.After(quietUntil - t + 0.05, QL.CheckMissedLogUpdate)
		end
		return
	end
	cache = nil
	if pending then return end
	if C_Timer and C_Timer.After then
		pending = true
		C_Timer.After(0.15, fireState)
	else
		fireState()
	end
end)
for _, e in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do
	QL.Event(e, function() cache = nil; QL.FireStateChanged() end)
end

-- the client's own word that a quest's progress moved (a kill, a loot): the counters are read again,
-- the context is kept (completion is checked by QUEST_LOG_UPDATE); once per burst
local progressPending = false
local function progressMoved(unit)
	if unit ~= nil and unit ~= "player" then return end
	if progressPending then return end
	progressPending = true
	local run = function() progressPending = false; QL.FireStateChanged() end
	if C_Timer and C_Timer.After then C_Timer.After(0.15, run) else run() end
end
QL.Event("UNIT_QUEST_LOG_CHANGED", function(_, unit) progressMoved(unit) end)
QL.Event("QUEST_WATCH_UPDATE", function() progressMoved(nil) end)
