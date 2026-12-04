-- Walking paths for the route line and the arrow: the way you would walk to the next point, round hills and
-- buildings, from the walking-map addons that ship beside QuestLineage (QuestLineage_Nav, _EK, _Kalimdor:
-- GPL-3.0-or-later, a modified copy of Polestar_Nav by way of ForeverTrail_Nav, see QuestLineage_Nav/NOTICE.md).
-- QuestLineage (MIT) only calls their public API, the global QuestLineage_NavEngine:
--   Find(map, from, to, callback, opts) -> job (searched over several frames), Cancel(job), Available(map)
--   points in UnitPosition's frame: x north, y west, yards; map = the instance (0 Eastern Kingdoms, 1 Kalimdor)
-- The router loads its continent's part (_EK or _Kalimdor) itself the first time it searches there.
--
--   QL.WalkPathFor(spot)  -> points { {x, y}, ... } (world yards, start to goal), "ok" | nil, state
--        state: "pending" (asked, not answered yet), "none" (no walk found / no map here), "off" (setting
--        walkPaths off or the addon missing), "other" (another continent)
--   QL.WalkPathReask(spot) ask again (you left the path); at most every 2 s
-- Answers are kept per spot (a few); one search at a time, the next waits its turn.
--   QL.WalkDebug()        /ql walk: engine, parts, last answer and why
-- Event WALK_PATH_READY when an answer arrives. Never in combat (loading the maps takes a few MB).

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local ENGINE_ADDON = "QuestLineage_Nav"
local PARTS = { "QuestLineage_Nav_EK", "QuestLineage_Nav_Kalimdor" }
local RETRY_LOAD, RETRY_FAIL, RETRY_ASK = 30, 15, 2

local W = { tried = -999, askedAt = -999, failedAt = -999 }

local function now() return GetTime and GetTime() or 0 end

local function plain(v)
	if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function engine()
	if QL.DB and QL.DB().walkPaths == false then return nil, "setting off" end
	if W.engine then return W.engine end
	local P = rawget(_G, "QuestLineage_NavEngine")
	if type(P) ~= "table" then
		if now() - W.tried < RETRY_LOAD then return nil, W.loadReason or "not loaded" end
		if inCombat() then return nil, "in combat" end
		W.tried = now()
		local load = (C_AddOns and C_AddOns.LoadAddOn) or rawget(_G, "LoadAddOn")
		if load then
			local ok, loaded, reason = pcall(load, ENGINE_ADDON)
			if not (ok and loaded) then W.loadReason = tostring(reason or "could not load " .. ENGINE_ADDON) end
		else
			W.loadReason = "no LoadAddOn"
		end
		P = rawget(_G, "QuestLineage_NavEngine")
	end
	if type(P) == "table" and type(P.Find) == "function" and type(P.Cancel) == "function" then
		W.engine, W.loadReason = P, nil
		return P
	end
	return nil, W.loadReason or "engine missing"
end
QL.WalkEngine = engine

-- you, in the router's frame
local function playerWorld()
	if not UnitPosition then return nil end
	local ok, x, y, _, inst = pcall(UnitPosition, "player")
	if not ok then return nil end
	x, y, inst = plain(x), plain(y), plain(inst)
	if type(x) ~= "number" or type(y) ~= "number" or inst == nil then return nil end
	return x, y, inst
end
QL.PlayerWorld = function()
	local x, y, inst = playerWorld()
	if x then return inst, x, y end
	if QL.PlayerPosition and QL.WorldPoint then
		local map, px, py = QL.PlayerPosition()
		if map and px then return QL.WorldPoint(map, px, py) end
	end
	return nil
end

local function keyOf(spot)
	return ("%s:%.4f:%.4f"):format(tostring(spot.map), spot.x or 0, spot.y or 0)
end

-- Answers are kept per spot (the route's next point and, while you are dead, your corpse are asked for
-- side by side): W.answers[key] = { points, at } | W.fails[key] = time. One search runs at a time; a
-- search for another spot waits its turn instead of cancelling it (two askers would cancel each other
-- for ever). A search that hangs is dropped after STUCK seconds.
local STUCK, KEEP = 12, 6
W.answers, W.fails = {}, {}

local function keep(key, points)
	W.answers[key] = { points = points, at = now() }
	-- keep a few: the oldest go
	local n, oldest, oldKey = 0, math.huge, nil
	for k, a in pairs(W.answers) do
		n = n + 1
		if a.at < oldest then oldest, oldKey = a.at, k end
	end
	if n > KEEP and oldKey then W.answers[oldKey] = nil end
end

local function ask(P, spot, key)
	local px, py, inst = playerWorld()
	if not px then W.state, W.reason = "none", "your position is unknown here"; return "none" end
	local c, tx, ty = QL.WorldPoint(spot.map, spot.x, spot.y)
	if c == nil then W.state, W.reason = "none", "the spot has no world position"; return "none" end
	if c ~= inst then W.state, W.reason = "other", "another continent"; return "other" end
	if P.Available and not P.Available(inst) then
		W.state, W.reason, W.fails[key] = "none", "no walking map for this continent", now()
		return "none"
	end
	local faction = UnitFactionGroup and select(1, UnitFactionGroup("player")) or nil
	W.askedKey, W.askedAt, W.state, W.reason = key, now(), "pending", nil
	local ok, job = pcall(P.Find, inst, { x = px, y = py }, { x = tx, y = ty }, function(points, reason)
		if W.job and W.jobKey == key then W.job, W.jobKey = nil, nil end
		if type(points) ~= "table" or #points < 2 then
			W.state, W.reason, W.fails[key] = "none", tostring(reason or "no walk found"), now()
			W.answers[key] = nil
		else
			local out = {}
			for _, p in ipairs(points) do
				local x, y = plain(p.x), plain(p.y)
				if type(x) == "number" and type(y) == "number" then out[#out + 1] = { x, y } end
			end
			if #out >= 2 then
				keep(key, out)
				W.state, W.reason, W.fails[key] = "ok", nil, nil
				W.version = (W.version or 0) + 1
			else
				W.state, W.reason, W.fails[key] = "none", "empty answer", now()
			end
		end
		if QL.Fire then QL.Fire("WALK_PATH_READY") end
	end, { waterWalking = false, profile = faction })
	if ok then
		W.job, W.jobKey = job, key
		return "pending"
	end
	W.state, W.reason, W.fails[key] = "none", tostring(job), now()
	return "none"
end

function QL.WalkPathFor(spot)
	if not (spot and spot.map and QL.WorldPoint) then return nil, "none" end
	local P, why = engine()
	if not P then W.state, W.reason = "off", why; return nil, "off" end
	local key = keyOf(spot)
	local a = W.answers[key]
	if a then return a.points, "ok", W.version end
	if W.job and W.jobKey == key then return nil, "pending" end
	if W.fails[key] and now() - W.fails[key] < RETRY_FAIL then return nil, "none" end
	-- another spot's search runs: wait for it, unless it hangs
	if W.job then
		if now() - (W.askedAt or 0) < STUCK then return nil, "pending" end
		pcall(P.Cancel, W.job)
		W.job, W.jobKey = nil, nil
	end
	if inCombat() then return nil, "pending" end
	local state = ask(P, spot, key)
	return nil, state
end

-- you walked off the path: its answer is dropped and asked for again (at most every 2 s)
function QL.WalkPathReask(spot)
	if not spot then return end
	local key = keyOf(spot)
	local a = W.answers[key]
	if a and now() - a.at >= RETRY_ASK then
		W.answers[key] = nil
		local P = engine()
		if P and not inCombat() and not W.job then ask(P, spot, key) end
	end
end

-- for the tests
function QL.WalkPathReset() W = { tried = -999, askedAt = -999, failedAt = -999, answers = {}, fails = {} } end

local function addonState(name)
	local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name)) or (rawget(_G, "IsAddOnLoaded") and IsAddOnLoaded(name))
	if loaded then return "loaded" end
	if C_AddOns and C_AddOns.GetAddOnInfo then
		local ok, n, _, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, name)
		if ok and n then return loadable and "installed" or ("not loadable: " .. tostring(reason)) end
	end
	return "missing"
end

function QL.WalkDebug()
	local chat = QL.Chat or print
	local P, why = engine()
	chat(("QuestLineage walk paths: setting %s · engine %s"):format(
		QL.DB().walkPaths == false and "off" or "on", P and "ready" or ("not ready (" .. tostring(why) .. ")")))
	for _, name in ipairs({ ENGINE_ADDON, PARTS[1], PARTS[2] }) do chat(("  %s: %s"):format(name, addonState(name))) end
	local x, y, inst = playerWorld()
	if x then
		chat(("  you: continent %s at %.0f, %.0f · walking map here: %s"):format(tostring(inst), x, y,
			P and P.Available and tostring(P.Available(inst)) or "?"))
	end
	local kept = 0
	for _ in pairs(W.answers or {}) do kept = kept + 1 end
	local last = W.askedKey and W.answers[W.askedKey]
	chat(("  last ask: %s · state %s%s · points %d · walks kept %d%s"):format(tostring(W.askedKey or "-"), tostring(W.state or "-"),
		W.reason and (" (" .. W.reason .. ")") or "", last and #last.points or 0, kept, W.job and " · searching" or ""))
end

if QL.On then
	QL.On("SETTING_CHANGED", function(key)
		if key == "walkPaths" then
			if W.job and W.engine then pcall(W.engine.Cancel, W.job) end
			W.job, W.jobKey, W.answers, W.fails = nil, nil, {}, {}
		end
	end)
end
