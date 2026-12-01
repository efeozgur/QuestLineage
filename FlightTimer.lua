-- Flight countdown: Mapzeroth's estimates, replaced by this player's observed times.
local _, QL = ...
local state, pending, nodes, frame

local function key(from, to)
	if type(from) ~= 'number' or type(to) ~= 'number' then return nil end
	return tostring(from) .. ':' .. tostring(to)
end

function QL.FlightEstimate(from, to)
	local k = key(from, to)
	if not k then return nil end
	local db = QL.DB()
	local measured = type(db.observedFlightDurations) == 'table' and db.observedFlightDurations[k]
	if type(measured) == 'number' and measured > 0 then return measured, 'measured' end
	for _, edge in ipairs(QL.FlightEdges or {}) do
		if edge.from == 'TAXI_' .. from and edge.to == 'TAXI_' .. to and type(edge.cost) == 'number' and edge.cost > 0 then
			return edge.cost, 'data'
		end
	end
	return nil
end

function QL.FlightEstimatePath(ids)
	if type(ids) ~= 'table' or #ids < 2 then return nil end
	local total = 0
	for i = 1, #ids - 1 do
		local seconds = QL.FlightEstimate(ids[i], ids[i + 1])
		if not seconds then return nil end
		total = total + seconds
	end
	return total
end

function QL.FlightTimerStart(from, to, destination, now, routeEstimate)
	local estimate, source = QL.FlightEstimate(from, to)
	if source ~= 'measured' and routeEstimate then estimate, source = routeEstimate, 'data' end
	state = { from = from, to = to, destination = destination, start = now, estimate = estimate, source = source, remaining = estimate, progress = 0 }
	return state
end

function QL.FlightTimerTick(now)
	if not state then return nil end
	local elapsed = math.max(0, now - state.start)
	if state.estimate then
		state.remaining = math.max(0, math.ceil(state.estimate - elapsed))
		state.progress = math.min(1, elapsed / state.estimate)
		state.waiting = elapsed >= state.estimate
	end
	return state
end

function QL.FlightTimerFinish(now)
	if not state then return end
	local duration, k = now - state.start, key(state.from, state.to)
	if k and duration >= 5 and duration < 3600 then
		local db = QL.DB()
		if type(db.observedFlightDurations) ~= 'table' then db.observedFlightDurations = {} end
		db.observedFlightDurations[k] = math.floor(duration + 0.5)
	end
	state = nil
end

local function translate(s) return QL.L and QL.L(s) or s end
local function now() return GetTime and GetTime() or 0 end

local function build()
	if frame or not (CreateFrame and UIParent and QL.Theme) then return end
	local T, C = QL.Theme, QL.Theme.C
	frame = CreateFrame('Frame', 'QuestLineageFlightTimer', UIParent)
	-- a slim strip: the flight icon, where you are going, the time left; progress as a thin line under it
	frame:SetSize(230, 30)
	local p = QL.DB().flightTimerPosition
	if type(p) == 'table' and p[1] then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else frame:SetPoint('TOP', UIParent, 'TOP', 0, -150) end
	frame:SetMovable(true); frame:SetClampedToScreen(true); frame:EnableMouse(true)
	frame:RegisterForDrag('LeftButton')
	frame:SetScript('OnDragStart', function(self) self:StartMoving() end)
	frame:SetScript('OnDragStop', function(self)
		self:StopMovingOrSizing()
		local a, _, b, x, y = self:GetPoint(1)
		QL.DB().flightTimerPosition = { a, b, x, y }
	end)
	T.Fill(frame, { C.canvas[1], C.canvas[2], C.canvas[3], 0.92 }); T.Border(frame, C.line)
	frame.icon = frame:CreateTexture(nil, 'ARTWORK')
	if frame.icon then
		frame.icon:SetSize(18, 18)
		frame.icon:SetPoint('LEFT', 7, 1)
		frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		frame.icon:SetTexture(QL.TripIcon and QL.TripIcon('fly') or 'Interface\\Icons\\Ability_Mount_Wyvern_01')
	end
	frame.time = T.Text(frame, 13, C.text, nil, true); frame.time:SetPoint('RIGHT', -9, 1)
	frame.time:SetJustifyH('RIGHT')
	frame.title = T.Text(frame, 12, C.text, nil, true)
	frame.title:SetPoint('LEFT', 32, 1); frame.title:SetPoint('RIGHT', frame.time, 'LEFT', -8, 0)
	frame.title:SetJustifyH('LEFT'); frame.title:SetWordWrap(false)
	frame.bar = T.Bar(frame, 2); frame.bar:SetPoint('BOTTOMLEFT', 1, 1); frame.bar:SetPoint('BOTTOMRIGHT', -1, 1)
	-- what the time rests on, on hover (the strip has no room for it)
	frame:SetScript('OnEnter', function(self)
		if not QL.Tip then return end
		local tip = QL.Tip()
		tip:SetOwner(self, 'ANCHOR_BOTTOM')
		tip:AddLine(self.title:GetText() or translate('Flight'), 1, 1, 1)
		if self.detailText then tip:AddLine(self.detailText, 0.7, 0.7, 0.7, true) end
		tip:AddLine(translate('Drag to move'), 0.5, 0.5, 0.5)
		tip:Show()
	end)
	frame:SetScript('OnLeave', function() if QL.Tip then QL.Tip():Hide() end end)
	frame:Hide()
end

local function showState(s)
	build()
	if not frame then return end
	frame.title:SetText(s.destination or translate('Flight'))
	if s.estimate then
		-- "~" while the time comes from the data (an estimate); none once you flew this leg yourself
		local mark = s.source == 'measured' and '' or '~'
		frame.time:SetText(('%s%d:%02d'):format(mark, math.floor(s.remaining / 60), s.remaining % 60))
		frame.detailText = s.waiting and translate('Awaiting arrival')
			or (s.source == 'measured' and translate('Time you flew this leg in before') or translate('Estimated time remaining'))
		frame.bar:SetValue(s.progress)
	else
		frame.time:SetText('--:--')
		frame.detailText = translate('Flight time unavailable')
		frame.bar:SetValue(0)
	end
	frame:Show()
end

-- Remember the taxi map while open; TakeTaxiNode is called with its slot index.
local function scan()
	nodes = nil
	if not (GetTaxiMapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes) then return end
	local ok, map = pcall(GetTaxiMapID)
	if not ok or not map then return end
	local ok2, list = pcall(C_TaxiMap.GetAllTaxiNodes, map)
	if not ok2 or type(list) ~= 'table' then return end
	local current, bySlot
	bySlot = {}
	for _, n in ipairs(list) do
		if type(n) == 'table' then
			if n.state == 0 then current = n.nodeID end
			if n.slotIndex and n.nodeID then
				-- where the node is on the taxi map: the flight card (FlightCard.lua) finds the zone you land in
				local x, y
				if type(n.position) == 'table' then
					x, y = n.position.x, n.position.y
					if n.position.GetXY then pcall(function() x, y = n.position:GetXY() end) end
				end
				bySlot[n.slotIndex] = { id = n.nodeID, name = n.name, map = map, x = x, y = y }
			end
		end
	end
	-- The client reports the actual ordered flight legs as slot pairs while the
	-- flight map is open. A partial sequence is not a reliable estimate.
	if GetNumRoutes and TaxiGetNodeSlot then
		for slot, dest in pairs(bySlot) do
			local good, count = pcall(GetNumRoutes, slot)
			if good and type(count) == 'number' and count > 0 and count < 100 then
				local ids, valid = {}, true
				for i = 1, count do
					local aok, a = pcall(TaxiGetNodeSlot, slot, i, true)
					local bok, b = pcall(TaxiGetNodeSlot, slot, i, false)
					local first, second = aok and bySlot[a], bok and bySlot[b]
					if not first or not second or (#ids > 0 and ids[#ids] ~= first.id) then valid = false; break end
					if #ids == 0 then ids[1] = first.id end
					ids[#ids + 1] = second.id
				end
				if valid and ids[1] == current and ids[#ids] == dest.id then dest.estimate = QL.FlightEstimatePath(ids) end
			end
		end
	end
	nodes = { from = current, bySlot = bySlot }
end

local function chosen(slot)
	local node = nodes and nodes.bySlot[slot]
	if node and nodes.from then pending = { from = nodes.from, to = node.id, name = node.name, estimate = node.estimate, at = now(), map = node.map, x = node.x, y = node.y } end
end

local function poll()
	if not UnitOnTaxi then return end
	local ok, flying = pcall(UnitOnTaxi, 'player')
	if not ok then return end
	if flying and not state then
		local selected = pending and now() - pending.at < 30 and pending or nil
		local s = QL.FlightTimerStart(selected and selected.from, selected and selected.to, selected and selected.name, now(), selected and selected.estimate)
		-- the taxi map spot of where you land (FLIGHT_STARTED: the flight card)
		if selected then s.destMap, s.destX, s.destY = selected.map, selected.x, selected.y end
		pending = nil
		if QL.Fire then QL.Fire('FLIGHT_STARTED', s) end
	elseif not flying and state then
		QL.FlightTimerFinish(now())
		if frame then frame:Hide() end
		if QL.Fire then QL.Fire('FLIGHT_ENDED') end
	end
	if state then showState(QL.FlightTimerTick(now())) end
end

QL.Event('TAXIMAP_OPENED', function() scan() end)
QL.Event('PLAYER_LOGIN', function()
	if hooksecurefunc and type(TakeTaxiNode) == 'function' then pcall(hooksecurefunc, 'TakeTaxiNode', chosen) end
	if not CreateFrame then return end
	local watcher = CreateFrame('Frame')
	local elapsed = 0
	watcher:SetScript('OnUpdate', function(_, dt)
		elapsed = elapsed + (dt or 0)
		if elapsed >= 0.25 then elapsed = 0; poll() end
	end)
end)
