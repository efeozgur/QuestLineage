-- Themes: every palette complete and readable, applying keeps the tables, the default is unchanged.
local QL = { }
QL.handlers = {}
function QL.On() end
function QL.Event() end
function QL.DB() return {} end
function QL.L(s) return s end
local T
do
	local chunk = assert(loadfile("Theme.lua"))
	chunk("QuestLineage", QL)
	T = QL.Theme
end

local failures = 0
local function Check(cond, msg) if not cond then failures = failures + 1; print("FAIL: " .. msg) end end

local function lum(c)
	local function lin(v) v = v or 0; if v <= 0.03928 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * lin(c[1]) + 0.7152 * lin(c[2]) + 0.0722 * lin(c[3])
end
local function ratio(a, b)
	local la, lb = lum(a), lum(b)
	if la < lb then la, lb = lb, la end
	return (la + 0.05) / (lb + 0.05)
end

local keys = { "bg", "header", "sidebar", "canvas", "card", "cardHover", "cardFocus", "row", "rowHover", "rowActive",
	"line", "lineSoft", "text", "muted", "dim", "accent", "accent2", "heroTop", "danger", "track", "panel", "wash" }

-- the one look: every colour readable, slot 4 a number only
local accentTable, textTable = T.C.accent, T.C.text
T.Apply()
Check(T.C.accent == accentTable and T.C.text == textTable, "applying the look keeps the palette tables (modules hold references)")
Check(T.themeId == "modern", "the look is the modern one")
local colors = T.C
for _, k in ipairs(keys) do
	local v = colors[k]
	Check(type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number", k .. " is a colour")
	Check(v == nil or v[4] == nil or type(v[4]) == "number", k .. ": slot 4 only a number")
end
Check(ratio(colors.text, colors.bg) >= 7, "text on bg contrast " .. ratio(colors.text, colors.bg))
Check(ratio(colors.text, colors.card) >= 7, "text on card contrast")
Check(ratio(colors.muted, colors.bg) >= 3.4, "muted on bg contrast " .. ratio(colors.muted, colors.bg))
Check(ratio(colors.accent, colors.card) >= 3, "accent on card contrast " .. ratio(colors.accent, colors.card))
Check(T.HUD.accent[1] == T.C.accent[1], "the floating palette has the same colours")
Check(T.Skinned() == false, "no game frame skins any more")

-- Texture paths in the source: "Interface\\Buttons\\..." in Lua. A single backslash ("Interface\Buttons")
-- is eaten as an escape and the path is broken: the game then draws nothing (the Blizzard theme's
-- title plaque and +/- buttons once vanished that way, with every test passing).
do
	local toc = io.open("QuestLineage.toc", "r")
	for line in toc:lines() do
		local file = line:match("^([%w_]+%.lua)%s*$")
		if file then
			local f = io.open(file, "r")
			local n = 0
			for src in f:lines() do
				n = n + 1
				local code = src:gsub("^%s*%-%-.*$", "") -- comments may name a path the Windows way
				if code:find("Interface\\%a") then Check(false, file .. ":" .. n .. ": a texture path with a single backslash") end
			end
			f:close()
		end
	end
	toc:close()
end

-- a text's full width: the client's GetStringWidth stops at the width the text was given
do
	local function fakeText(full, hasUnbounded)
		local fs = { w = 0 }
		function fs:SetWidth(v) self.w = v end
		function fs:GetWidth() return self.w end
		function fs:GetStringWidth() if self.w > 0 then return math.min(full, self.w) end return full end
		if hasUnbounded then function fs:GetUnboundedStringWidth() return full end end
		return fs
	end
	local a = fakeText(180, true)
	a:SetWidth(60)
	Check(a:GetStringWidth() == 60, "the fake stops at its width")
	Check(T.TextWidth(a) == 180, "TextWidth: the full width with the unbounded call")
	local b = fakeText(150, false)
	b:SetWidth(40)
	Check(T.TextWidth(b) == 150, "TextWidth: the full width without it")
	Check(b:GetWidth() == 40, "and its width put back")
	Check(T.TextWidth(nil) == 0, "nothing: 0")
end

if failures > 0 then error(failures .. " theme check(s) failed") end
print("theme: ok")
