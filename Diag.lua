local _, ns = ...
local DB = ns.DB
if not DB then return end
local Chain, Rewards = ns.Chain, ns.Rewards

-- /qe diag: what this client offers, for building the quest log panel and for bug reports.
-- Kept short so one screenshot of the chat holds all of it.

local function has(value)
    return value ~= nil and "+" or "-"
end

local function framesUnder(frame)
    local keys = {}
    for key, value in pairs(frame) do
        if type(key) == "string" and type(value) == "table" and value.GetObjectType then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return table.concat(keys, " ")
end

function ns.Diag()
    local P = ns.Print
    local version, build, _, interface = GetBuildInfo()
    local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    P(("client %s.%s, interface %s, %s, Questie %s"):format(
        version, build, interface, GetLocale(), isLoaded("Questie") and "on" or "off"))

    Chain.EnsureIndexes()
    local status = DB.ModeIndicator and DB.ModeIndicator.GetStatus and DB.ModeIndicator.GetStatus() or {}
    local support = DB.Support and DB.Support.Get("QuestXP")
    P(("QuestieDB %s, contract %s, mode %s, quests %d, XP table %s, index %.0f ms"):format(
        tostring(getMetadata("QuestieDB", "Version")), tostring(DB.contractVersion), tostring(status.mode),
        #DB.Quest.GetAllIds(), has(support and support.db), Chain.indexBuildMs or -1))

    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    P(("QuestMapFrame %s DetailsFrame %s ShowQuestDetails %s QuestInfo_Display %s QuestInfoRewardsFrame %s QuestMapDetailsScrollFrame %s"):format(
        has(QuestMapFrame), has(details), has(QuestMapFrame_ShowQuestDetails), has(QuestInfo_Display),
        has(QuestInfoRewardsFrame), has(QuestMapDetailsScrollFrame)))
    if details then
        P("DetailsFrame: " .. framesUnder(details))
    end

    local selected = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    P(("selected quest %s"):format(tostring(selected)))

    -- 176 is outside the log with item choices; 739 was in the log with one fixed item.
    local probe = { 176, 739 }
    if selected and selected > 0 then
        table.insert(probe, 1, selected)
    end
    ns.Load("quest", probe, function()
        for _, id in ipairs(probe) do
            local r = Rewards.ForQuest(id)
            P(("%d: xp %s%s money %d items %d choices %d rep %d"):format(
                id, tostring(r.xp), r.xpEstimated and "~" or "", r.money, #r.items, #r.choices, #r.rep))
        end
    end)
end
