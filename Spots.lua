-- Spots: a task's places on the map, in the new interface (setting newUI). A click on a task in the detail panel
-- (an item to collect, a creature to slay, an object to use), a creature or item found by the search: the map of
-- where they are, over the whole page, with a Back button. The map itself is ZoneMap.lua's ShowSpots; Window.lua keeps
-- the view (QL.ShowTaskSources / QL.TaskSourcesShown / QL.ClearTaskSources).
--   QL.BuildSpotsPage(f, left, top) / QL.RenderSpotsPage(view)

local _, QL = ...
QL = QL or {}

local function L(s) return QL.L and QL.L(s) or s end

local page

function QL.BuildSpotsPage(f, left, top)
	local T, C = QL.Theme, QL.Theme.C
	page = CreateFrame("Frame", nil, f)
	page:SetPoint("TOPLEFT", left, -top)
	page:SetPoint("BOTTOMRIGHT")
	page:SetFrameLevel((f:GetFrameLevel() or 1) + 260) -- over every page
	T.Fill(page, { C.bg[1], C.bg[2], C.bg[3], 1 })
	page.holder = CreateFrame("Frame", nil, page)
	page.holder:SetAllPoints(page)
	page.map = QL.ZoneMap and QL.ZoneMap.New and QL.ZoneMap.New(page.holder) or nil
	if page.map then
		page.map.treeBtn:SetScript("OnClick", function()
			if QL.ClearTaskSources then QL.ClearTaskSources() end
		end)
	end
	page:Hide()
	f.spotsView = page
	return page
end

function QL.RenderSpotsPage(view)
	if not page then return end
	page:SetShown(view ~= nil)
	if not view then
		if page.map then page.map:Hide() end
		page.shown = nil
		return
	end
	if not page.map then return end
	page.map:ShowSpots(view, QL.Context(), page.shown ~= view)
	page.shown = view
	page.map.treeBtn:SetLabel(L("Back"))
	page.map.treeBtn:Show()
end
