local _, ns = ...
local DB = ns.DB
if not DB then return end
local L, Chain, Rewards = ns.L, ns.Chain, ns.Rewards

-- Prints a quest's chain and rewards to chat. A stand-in until the quest log panel exists.
local Report = {}
ns.Report = Report

local coinText = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
local bigNumber = BreakUpLargeNumbers or tostring
local INDENT, DETAIL = "  ", "        "
local MAX_LISTED = 5

local MARK = {
    done = "|cff20c020[+]|r",
    active = "|cffffd100[>]|r",
    available = "|cffffffff[  ]|r",
    locked = "|cff808080[  ]|r",
}

local function questTitle(id)
    local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    name = name or DB.Quest.name(id) or ("#" .. id)
    local level = DB.Quest.questLevel(id)
    if level and level > 0 then
        return ("[%d] %s"):format(level, name)
    end
    return name
end

local function questList(ids)
    local names = {}
    for i = 1, math.min(#ids, MAX_LISTED) do
        names[i] = questTitle(ids[i])
    end
    if #ids > MAX_LISTED then
        names[#names + 1] = "..."
    end
    return table.concat(names, ", ")
end

local function itemList(items, separator)
    local texts = {}
    for i, item in ipairs(items) do
        local link = item.itemId and select(2, Rewards.GetItemInfo(item.itemId))
        local text = link or item.name or ("item " .. tostring(item.itemId))
        if item.count > 1 then
            text = text .. " x" .. item.count
        end
        texts[i] = text
    end
    return table.concat(texts, separator)
end

---One line of rewards, for a single quest or for a Rewards.Sum total.
local function rewardText(r, isTotal)
    local parts = {}
    if r.xp and r.xp > 0 then
        parts[#parts + 1] = (r.xpEstimated and "~" or "") .. L["%s XP"]:format(bigNumber(r.xp))
    end
    if r.money > 0 then
        parts[#parts + 1] = coinText(r.money)
    end
    for _, rep in ipairs(r.rep) do
        parts[#parts + 1] = ("|cff7fbfff%+d %s|r"):format(rep.value, rep.name)
    end
    if isTotal and r.items > 0 then
        parts[#parts + 1] = L["items: %d"]:format(r.items)
    end
    if isTotal and r.choices > 0 then
        parts[#parts + 1] = L["choices: %d"]:format(r.choices)
    end
    if r.vendorValue > 0 then
        parts[#parts + 1] = L["sells for %s"]:format(coinText(r.vendorValue))
    end
    if #parts == 0 then
        return "|cff808080" .. L["no rewards"] .. "|r"
    end
    return table.concat(parts, ", ")
end

function Report.Render(chain, rewards, failed)
    local steps = chain.steps
    ns.Print(questTitle(chain.questId))
    if #steps == 1 then
        print(INDENT .. L["Single quest, no chain."])
    else
        print(INDENT .. L["Step %d of %d in the chain."]:format(chain.current, #steps))
    end

    local anyEstimate = false
    for i, step in ipairs(steps) do
        local r = rewards[i]
        anyEstimate = anyEstimate or r.xpEstimated
        local title = questTitle(step.id)
        if i == chain.current then
            title = "|cffffff00" .. title .. "|r"
        end
        local line = ("%s%s %s: %s"):format(INDENT, MARK[step.status], title, rewardText(r))
        if failed[step.id] then
            line = line .. " |cffff6060(" .. L["not in game?"] .. ")|r"
        end
        print(line)
        if #r.items > 0 then
            print(DETAIL .. L["Items:"] .. " " .. itemList(r.items, ", "))
        end
        if #r.choices > 0 then
            print(DETAIL .. L["Choose one:"] .. " " .. itemList(r.choices, " / "))
        end
        if step.alsoRequired then
            print(DETAIL .. L["Also requires:"] .. " " .. questList(step.alsoRequired))
        end
        if step.unlocks then
            print(DETAIL .. L["Also unlocks:"] .. " " .. questList(step.unlocks))
        end
    end

    if #steps > 1 then
        local left = {}
        for i, step in ipairs(steps) do
            if step.status ~= "done" then
                left[#left + 1] = rewards[i]
            end
        end
        print(INDENT .. L["To the end of the chain (quests: %d):"]:format(#left) .. " "
            .. rewardText(Rewards.Sum(left), true))
        print(INDENT .. L["Whole chain:"] .. " " .. rewardText(Rewards.Sum(rewards), true))
    end
    if anyEstimate then
        print(INDENT .. "|cff808080" .. L["~ means XP estimated from QuestieDB."] .. "|r")
    end
end

---Loads every step's quest data, then its reward items, then prints.
function Report.Print(questId)
    local chain = Chain.Build(questId)
    if not chain then
        ns.Print(L["Quest %d is not in QuestieDB."]:format(questId))
        return
    end

    local ids = {}
    for i, step in ipairs(chain.steps) do
        ids[i] = step.id
    end

    ns.Load("quest", ids, function(failed)
        local itemIds = {}
        for _, id in ipairs(ids) do
            Rewards.ItemIds(Rewards.ForQuest(id), itemIds)
        end
        ns.Load("item", itemIds, function()
            local rewards = {}
            for i, id in ipairs(ids) do
                rewards[i] = Rewards.ForQuest(id)
            end
            Report.Render(chain, rewards, failed)
        end, 1.5)
    end)
end
