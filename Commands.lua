local _, ns = ...
if not ns.DB then return end
local L = ns.L

SLASH_QUESTIMATE1 = "/questimate"
SLASH_QUESTIMATE2 = "/qe"

SlashCmdList.QUESTIMATE = function(input)
    local arg = strtrim(input or ""):lower()
    if arg == "diag" then
        ns.Diag()
        return
    end

    local questId = tonumber(arg)
    if arg == "" then
        questId = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
        if not questId or questId == 0 then
            ns.Print(L["Select a quest in the quest log, or type /qe <quest ID>."])
            return
        end
    elseif not questId then
        ns.Print(L["Usage: /qe [quest ID] | /qe diag"])
        return
    end

    ns.Report.Print(questId)
end
