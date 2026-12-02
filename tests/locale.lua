-- Language choice: English by default, Turkish only while WoWTR is loaded.
local QL = dofile("tests/stubs.lua")
local Check, Eq = QL.Check, QL.Eq

Eq(QL.DB().lang, "en", "English by default")
Eq(QL.L("Chain"), "Chain", "English string")
Eq(QL.QuestTitle(1), "First Steps", "title from QuestieDB")
Eq(QL.QuestObjectives(1), "Talk to Bob.", "objectives from QuestieDB")
Eq(QL.QuestTitle(999), "Quest #999", "unknown quest")

-- Turkish chosen but WoWTR missing: stays English
QL.Set("lang", "tr")
Check(not QL.HasWoWTR(), "no WoWTR")
Check(not QL.UseTurkish(), "Turkish needs WoWTR")
Eq(QL.L("Chain"), "Chain", "still English")
Eq(QL.FontPath(), "Fonts\\ARIALN.TTF", "without the theme loaded: the game's Arial")

-- WoWTR loaded
QTR_QuestData = { ["1"] = { Title = "İlk Adımlar", Objectives = "Bob ile konuş." } }
Check(QL.UseTurkish(), "Turkish on")
Eq(QL.L("Chain"), "Zincir", "Turkish string")
Eq(QL.L("Some untranslated text"), "Some untranslated text", "missing key falls back")
Eq(QL.QuestTitle(1), "İlk Adımlar", "title from WoWTR")
Eq(QL.QuestObjectives(1), "Bob ile konuş.", "objectives from WoWTR")
Eq(QL.QuestTitle(2), "Second Steps", "untranslated quest keeps its English title")
Eq(QL.L("Quest #%d"):format(5), "Görev #5", "format string")
assert(loadfile("Theme.lua"))("QuestLineage", QL)
Check(QL.FontPath():find("Inter%-Regular"), "the addon's own Inter, which has the Turkish letters")
-- SetFont falls back when the client refuses a font file
local tried = {}
local fs = { SetFont = function(self, path) tried[#tried + 1] = path; return path:find("ARIALN") ~= nil end }
local used = QL.Theme.SetFont(fs, 12, true)
Check(tried[1]:find("Inter%-SemiBold"), "bold asks for Inter SemiBold first")
Check(used:find("ARIALN"), "falls back to Arial when nothing else loads")
Eq(#tried, 3, "Inter, then WoWTR's Inter, then Arial")

-- back to English with WoWTR still loaded
QL.Set("lang", "en")
Eq(QL.QuestTitle(1), "First Steps", "English again")

-- WoWTR's codes filled in as the game does: $B, $N, $R, $C, $Gmale:female;
do
	local realName, realRace, realClass, realSex = UnitName, UnitRace, UnitClass, UnitSex
	UnitName = function() return "Ozgur" end
	UnitRace = function() return "Tauren" end
	UnitClass = function() return "Warrior" end
	UnitSex = function() return 2 end
	Eq(QL.FillQuestText("$N, sana teşekkür ederim.$BBir $C ve $R."), "Ozgur, sana teşekkür ederim.\nBir Warrior ve Tauren.", "name, line break, class, race")
	Eq(QL.FillQuestText("Sen bir $Gerkek:kadın; savaşçısın."), "Sen bir erkek savaşçısın.", "$G for a male character")
	UnitSex = function() return 3 end
	Eq(QL.FillQuestText("Sen bir $Gerkek:kadın; savaşçısın."), "Sen bir kadın savaşçısın.", "$G for a female character")
	QL.Set("lang", "tr")
	QTR_QuestData = { ["1"] = { Title = "İlk Adımlar", Completion = "$N, teşekkürler.", Progress = "Getirdin mi, $N?" } }
	Eq(QL.QuestText(1, "Completion"), "Ozgur, teşekkürler.", "the hand-in text from WoWTR, filled in")
	Eq(QL.QuestText(1, "Progress"), "Getirdin mi, Ozgur?", "the progress text too")
	Eq(QL.QuestText(1, "Description"), nil, "nil when WoWTR has none")
	QL.Set("lang", "en")
	Eq(QL.QuestText(1, "Completion"), nil, "English: nothing from WoWTR")
	UnitName, UnitRace, UnitClass, UnitSex = realName, realRace, realClass, realSex
end

print("locale: ok")
