local QL = dofile('tests/stubs.lua')
assert(loadfile('MapzerothFlights.lua'))('QuestLineage', QL)
assert(QL.FlightEdges and #QL.FlightEdges > 100, 'licensed flight data loads')
assert(loadfile('FlightTimer.lua'))('QuestLineage', QL)
QL.FlightEdges = { { from = 'TAXI_1', to = 'TAXI_2', cost = 80 }, { from = 'TAXI_2', to = 'TAXI_1', cost = 95 } }
local estimate, source = QL.FlightEstimate(1, 2)
assert(estimate == 80 and source == 'data', 'direct flight uses published data')
assert(QL.FlightEstimate(1, 3) == nil, 'missing route must not invent time')
QL.FlightEdges[#QL.FlightEdges + 1] = { from = 'TAXI_2', to = 'TAXI_3', cost = 40 }
assert(QL.FlightEstimatePath({ 1, 2, 3 }) == 120, 'multi-leg estimate follows actual flight segments')
assert(QL.FlightEstimatePath({ 1, 2, 4 }) == nil, 'missing segment must not invent multi-leg time')
local state = QL.FlightTimerStart(1, 2, 'Ironforge', 100)
assert(state.remaining == 80 and state.destination == 'Ironforge', 'timer starts at selected destination')
state = QL.FlightTimerTick(150)
assert(state.remaining == 30 and math.abs(state.progress - 0.625) < 0.001, 'timer counts down and progresses')
state = QL.FlightTimerTick(185)
assert(state.remaining == 0 and state.waiting, 'overdue flight waits for landing')
QL.FlightTimerFinish(190)
estimate, source = QL.FlightEstimate(1, 2)
assert(estimate == 90 and source == 'measured', 'next trip uses observed duration')
assert(QL.FlightEstimate(2, 1) == 95, 'flight direction remains distinct')
-- next stop on a flight with several legs
do
	local s = { stops = { 'A', 'B, Zone', 'C' }, legs = { 40, 60 }, estimate = 100, remaining = 100 }
	local i = QL.FlightNextStop(s, 10)
	assert(i.name == 'B, Zone' and not i.last and i.left == 30 and i.index == 1, 'first leg: B is next')
	i = QL.FlightNextStop(s, 50)
	assert(i.name == 'C' and i.last and i.left == 50, 'last leg: landing at C')
	i = QL.FlightNextStop(s, 120)
	assert(i.last and i.left == 0, 'overdue: still landing')
	s.estimate = 200
	assert(QL.FlightNextStop(s, 10).left == 70, 'legs scale to the measured whole')
	assert(QL.FlightNextStop({ stops = { 'A', 'B', 'C' } }, 5) == nil, 'unknown leg times: no guess')
	i = QL.FlightNextStop({ stops = { 'A', 'B' }, remaining = 33 }, 5)
	assert(i.last and i.left == 33 and i.name == 'B', 'one leg: the destination')
	assert(QL.FlightNextStop(nil, 0) == nil, 'no state')
end
-- Simulate the taxi map, secure selection hook, flight start and landing.
local time, flying, selectionHook, watcher, panel = 200, false
GetTime = function() return time end
UnitOnTaxi = function() return flying end
GetTaxiMapID = function() return 99 end
C_TaxiMap = { GetAllTaxiNodes = function() return {
	{ nodeID = 1, state = 0, slotIndex = 1, name = 'Lakeshire' },
	{ nodeID = 2, state = 1, slotIndex = 2, name = 'Ironforge' },
} end }
TakeTaxiNode = function() end
hooksecurefunc = function(name, cb) if name == 'TakeTaxiNode' then selectionHook = cb end end
local function widget()
	local w = { scripts = {} }
	return setmetatable(w, { __index = function(t, k)
		if k == 'SetScript' then return function(self, event, cb) self.scripts[event] = cb end end
		if k == 'SetText' then return function(self, value) self.text = value end end
		if k == 'Show' then return function(self) self.shown = true end end
		if k == 'Hide' then return function(self) self.shown = false end end
		if k == 'SetValue' then return function(self, value) self.value = value end end
		if k == 'CreateTexture' then return function() return widget() end end
		return function() end
	end })
end
UIParent = {}
CreateFrame = function(_, name)
	local w = widget()
	if name == 'QuestLineageFlightTimer' then panel = w else watcher = w end
	return w
end
QL.Theme = { C = { canvas = {}, line = {}, text = {}, muted = {} }, Fill = function() end, Border = function() end,
	Text = function() return widget() end, Bar = function() return widget() end }
for _, callback in ipairs(QL.events.PLAYER_LOGIN) do callback('PLAYER_LOGIN') end
for _, callback in ipairs(QL.events.TAXIMAP_OPENED) do callback('TAXIMAP_OPENED') end
assert(selectionHook and watcher, 'flight selection and watcher installed')
selectionHook(2)
flying = true
watcher.scripts.OnUpdate(watcher, 0.3)
assert(panel and panel.shown and panel.title.text == 'Ironforge' and panel.time.text:find('1:30', 1, true), 'selected flight is displayed')
time = 230
watcher.scripts.OnUpdate(watcher, 0.3)
assert(panel.time.text:find('1:00', 1, true), 'window counts down')
time, flying = 290, false
watcher.scripts.OnUpdate(watcher, 0.3)
assert(not panel.shown and QL.FlightEstimate(1, 2) == 90, 'landing closes window and records flight')
print('flighttimer: ok')
