local _, ns = ...
local DB = ns.DB
if not DB then return end
local L, Chain, Panel = ns.L, ns.Chain, ns.Panel

-- /qe diag: what this client offers and what Questimate reads from it, in a copyable window.

local function has(value)
    return value ~= nil and "+" or "-"
end

local function childFrames(frame)
    local keys = {}
    for key, value in pairs(frame) do
        if type(key) == "string" and type(value) == "table" and value.GetObjectType then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return table.concat(keys, " ")
end

local function size(frame)
    if not frame or not frame.GetSize then return "?" end
    local width, height = frame:GetSize()
    return ("%dx%d"):format(width or 0, height or 0)
end

local function itemsText(items)
    local parts = {}
    for _, item in ipairs(items) do
        parts[#parts + 1] = ("%s x%d sell %s"):format(tostring(item.itemId), item.count, tostring(item.sellPrice))
    end
    return table.concat(parts, "; ")
end

-- What the client itself answers about a quest's reward items, before Rewards reads it.
local function rawRewards(questId)
    local parts = { ("cached %s"):format(tostring(HaveQuestData and HaveQuestData(questId))) }
    for _, kind in ipairs({
        { "rewards", GetNumQuestLogRewards, GetQuestLogRewardInfo },
        { "choices", GetNumQuestLogChoices, GetQuestLogChoiceInfo },
    }) do
        local count = kind[2](questId) or 0
        local entries = {}
        for i = 1, count do
            local name, _, amount, _, _, itemId = kind[3](i, questId)
            entries[i] = ("%s:%s x%s"):format(tostring(itemId), tostring(name), tostring(amount))
        end
        parts[#parts + 1] = ("%s %d [%s]"):format(kind[1], count, table.concat(entries, "; "))
    end
    return table.concat(parts, ", ")
end

function ns.Diag()
    local lines = {}
    local function add(text) lines[#lines + 1] = text end

    local version, build, _, interface = GetBuildInfo()
    local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    add(("Questimate %s; client %s.%s, interface %s, %s; Questie %s"):format(
        tostring(getMetadata("Questimate", "Version")), version, build, interface, GetLocale(),
        isLoaded("Questie") and "on" or "off"))

    Chain.EnsureIndexes()
    local status = DB.ModeIndicator and DB.ModeIndicator.GetStatus and DB.ModeIndicator.GetStatus() or {}
    local support = DB.Support and DB.Support.Get("QuestXP")
    add(("QuestieDB %s, contract %s, mode %s, quests %d, XP table %s, index %.0f ms"):format(
        tostring(getMetadata("QuestieDB", "Version")), tostring(DB.contractVersion), tostring(status.mode),
        #DB.Quest.GetAllIds(), has(support and support.db), Chain.indexBuildMs or -1))

    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    add(("QuestMapFrame %s %s, DetailsFrame %s %s, ShowQuestDetails %s, panel hooked %s, shown %s"):format(
        has(QuestMapFrame), size(QuestMapFrame), has(details), size(details), has(QuestMapFrame_ShowQuestDetails),
        tostring(Panel.IsHooked()), tostring(Panel.IsShown())))
    local function layer(f)
        return f and ("%s/%d"):format(f:GetFrameStrata(), f:GetFrameLevel()) or "-"
    end
    add(("strata: WorldMapFrame %s, DetailsFrame %s, panel %s"):format(
        layer(WorldMapFrame), layer(details), layer(Panel.GetFrame())))
    add("chain button: " .. tostring(Panel.toggleLayout))
    if details then
        add("DetailsFrame: " .. childFrames(details))
        if details.BackFrame then
            add(("BackFrame %s: %s"):format(size(details.BackFrame), childFrames(details.BackFrame)))
        end
    end

    local selected = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    add(("selected quest %s"):format(tostring(selected)))
    if not selected or selected == 0 then
        ns.ShowText(L["Questimate diagnostics"], table.concat(lines, "\n"))
        return
    end

    ns.Estimate(selected, function(chain, rewards, failed)
        if not chain then
            add("not in QuestieDB")
        else
            for i, step in ipairs(chain.steps) do
                local r = rewards[i]
                add(("%d %s%s: xp %s%s, money %d, rep %d, items [%s], choices [%s]"):format(
                    step.id, step.status, failed[step.id] and " REFUSED" or "", tostring(r.xp),
                    r.xpEstimated and "~" or "", r.money, #r.rep, itemsText(r.items), itemsText(r.choices)))
                add("    raw: " .. rawRewards(step.id))
            end
        end
        ns.ShowText(L["Questimate diagnostics"], table.concat(lines, "\n"))
    end)
end
