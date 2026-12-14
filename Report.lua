local _, ns = ...
if not ns.DB then return end
local L, Rewards, Format = ns.L, ns.Rewards, ns.Format

-- /qe: a quest's chain and rewards, printed to chat.
local Report = {}
ns.Report = Report

local INDENT, DETAIL = "  ", "        "

local MARK = {
    done = "|cff20c020[+]|r",
    active = "|cffffd100[>]|r",
    available = "|cffffffff[  ]|r",
    locked = "|cff808080[  ]|r",
}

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

function Report.Render(chain, rewards, failed)
    local steps = chain.steps
    ns.Print(Format.QuestTitle(chain.questId))
    if #steps == 1 then
        print(INDENT .. L["Single quest, no chain."])
    else
        print(INDENT .. L["Step %d of %d in the chain."]:format(chain.current, #steps))
    end

    local anyEstimate = false
    for i, step in ipairs(steps) do
        local r = rewards[i]
        anyEstimate = anyEstimate or r.xpEstimated
        local title = Format.QuestTitle(step.id)
        if i == chain.current then
            title = "|cffffff00" .. title .. "|r"
        end
        local line = ("%s%s %s: %s"):format(INDENT, MARK[step.status], title, Format.Rewards(r))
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
            print(DETAIL .. L["Also requires:"] .. " " .. Format.QuestList(step.alsoRequired))
        end
        if step.unlocks then
            print(DETAIL .. L["Also unlocks:"] .. " " .. Format.QuestList(step.unlocks))
        end
    end

    if #steps > 1 then
        local left, leftCount, whole = ns.ChainTotals(chain, rewards)
        print(INDENT .. L["To the end of the chain (quests: %d):"]:format(leftCount) .. " " .. Format.Rewards(left, true))
        print(INDENT .. L["Whole chain:"] .. " " .. Format.Rewards(whole, true))
    end
    if anyEstimate then
        print(INDENT .. "|cff808080" .. L["~ means XP estimated from QuestieDB."] .. "|r")
    end
end

function Report.Print(questId)
    ns.Estimate(questId, function(chain, rewards, failed)
        if not chain then
            ns.Print(L["Quest %d is not in QuestieDB."]:format(questId))
            return
        end
        Report.Render(chain, rewards, failed)
    end)
end
