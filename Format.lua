local _, ns = ...
local DB = ns.DB
if not DB then return end
local L = ns.L

-- Text shared by the chat report and the panel.
local Format = {}
ns.Format = Format

local coinText = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
local bigNumber = BreakUpLargeNumbers or tostring
local MAX_LISTED = 5

function Format.Money(copper)
    return coinText(copper)
end

---"[level] Title", preferring the client's localized title over QuestieDB's.
function Format.QuestTitle(id)
    local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    name = name or DB.Quest.name(id) or ("#" .. id)
    local level = DB.Quest.questLevel(id)
    if level and level > 0 then
        return ("[%d] %s"):format(level, name)
    end
    return name
end

---" ID 1234" in grey, to follow a quest title.
function Format.QuestId(id)
    return " |cff808080" .. L["ID %d"]:format(id) .. "|r"
end

---"+100 Faction": gains in blue, losses in red.
function Format.Rep(rep)
    return ("%s%+d %s|r"):format(rep.value < 0 and "|cffff7070" or "|cff7fbfff", rep.value, rep.name)
end

---XP as a number; "~" and "(estimate)" when it comes from QuestieDB instead of the client.
function Format.Xp(r)
    if not r.xp then
        return "0"
    end
    if r.xpEstimated then
        return ("~%s |cff808080(%s)|r"):format(bigNumber(r.xp), L["estimate"])
    end
    return bigNumber(r.xp)
end

---Money with coin icons, or "0".
function Format.Gold(copper)
    return copper > 0 and coinText(copper) or "0"
end

function Format.QuestList(ids)
    local names = {}
    for i = 1, math.min(#ids, MAX_LISTED) do
        names[i] = Format.QuestTitle(ids[i])
    end
    if #ids > MAX_LISTED then
        names[#names + 1] = "..."
    end
    return table.concat(names, ", ")
end

---Rewards of a quest, or of a Rewards.Sum total when isTotal, as one line joined by `separator`.
function Format.Rewards(r, isTotal, separator)
    local parts = {}
    if r.xp and r.xp > 0 then
        parts[#parts + 1] = (r.xpEstimated and "~" or "") .. L["%s XP"]:format(bigNumber(r.xp))
    end
    if r.money > 0 then
        parts[#parts + 1] = coinText(r.money)
    end
    for _, rep in ipairs(r.rep) do
        parts[#parts + 1] = Format.Rep(rep)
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
    return table.concat(parts, separator or ", ")
end

---The chain's totals as blocks of {label, text, total}: what is left to the end, shown only when
---part of the chain is done, then the whole chain. `total` is the Rewards.Sum, `text` one line.
function Format.ChainTotals(chain, rewards)
    local left, leftCount, whole = ns.ChainTotals(chain, rewards)
    local blocks = {}
    if leftCount > 0 and leftCount < #chain.steps then
        blocks[1] = {
            label = L["To the end of the chain (quests: %d):"]:format(leftCount),
            text = Format.Rewards(left, true),
            total = left,
        }
    end
    blocks[#blocks + 1] = {
        label = L["Whole chain (quests: %d):"]:format(#chain.steps),
        text = Format.Rewards(whole, true),
        total = whole,
    }
    return blocks
end
