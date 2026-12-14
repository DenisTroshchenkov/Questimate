local _, ns = ...
local DB = ns.DB
if not DB then return end
local Player = ns.Player

local Rewards = {}
ns.Rewards = Rewards

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
Rewards.GetItemInfo = GetItemInfo

-- QuestieDB's XP table: [questId] = { questLevel, baseXp }. Only a fallback for when the client
-- returns no XP; the client's own number already accounts for the player's level.
local xpTable

local function estimateXp(questId)
    if xpTable == nil then
        local support = DB.Support and DB.Support.Get("QuestXP")
        xpTable = support and support.db or false
    end
    local row = xpTable and xpTable[questId]
    if not row or row[1] <= 0 or row[2] <= 0 then
        return nil
    end
    if Player.IsMaxLevel() then
        return 0
    end
    -- Forever scales quest XP by the level gap (100/80/60/50%), then rounds like the server.
    local factor = math.min(10, math.max(5, 2 * (row[1] - UnitLevel("player")) + 20))
    local xp = row[2] * factor / 10
    if xp <= 100 then return 5 * math.floor((xp + 2) / 5) end
    if xp <= 500 then return 10 * math.floor((xp + 5) / 10) end
    if xp <= 1000 then return 25 * math.floor((xp + 12) / 25) end
    return 50 * math.floor((xp + 25) / 50)
end

local function sellPrice(itemId)
    if not itemId then return nil end
    return (select(11, GetItemInfo(itemId)))
end

-- An item the client has not loaded yet comes back without a name, sometimes without an ID too.
-- It is kept, so the count stays right, and marks the rewards incomplete so they are read again.
local function readItems(r, count, getInfo)
    local items = {}
    for i = 1, count or 0 do
        local name, texture, amount, quality, _, itemId = getInfo(i, r.questId)
        if not (name and itemId) then
            r.incomplete = true
        end
        items[#items + 1] = {
            itemId = itemId,
            name = name,
            texture = texture,
            count = (amount and amount > 0) and amount or 1,
            quality = quality,
            sellPrice = sellPrice(itemId),
        }
    end
    return items
end

-- Gains first, largest first; then losses, largest first.
local function sortRep(list)
    table.sort(list, function(a, b)
        if (a.value > 0) ~= (b.value > 0) then
            return a.value > 0
        end
        if math.abs(a.value) ~= math.abs(b.value) then
            return math.abs(a.value) > math.abs(b.value)
        end
        return a.name < b.name
    end)
    return list
end

local function factionName(factionId)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionId)
        if data and data.name then return data.name end
    end
    if GetFactionInfoByID then
        local name = GetFactionInfoByID(factionId)
        if name then return name end
    end
    return "#" .. factionId
end

---@class QuestRewards
---@field questId number
---@field xp number?
---@field xpEstimated boolean?
---@field money number Copper.
---@field items table[] Always received.
---@field choices table[] One of these is received.
---@field rep { factionId: number, name: string, value: number }[] Gains first, largest first.
---@field incomplete boolean? Some reward item had not loaded yet.
---@field vendorValue number Copper for selling every fixed item and the best-selling choice.

---Rewards of one quest, in or out of the quest log. Load the quest first (ns.Load "quest"):
---the client answers by quest ID once it has the quest. Reputation is not in the client API
---for these factions and comes from QuestieDB.
---@return QuestRewards
function Rewards.ForQuest(questId)
    local r = { questId = questId }

    local xp = GetQuestLogRewardXP and GetQuestLogRewardXP(questId)
    if xp and xp > 0 then
        r.xp = xp
    else
        r.xp = estimateXp(questId)
        r.xpEstimated = (r.xp or 0) > 0
    end

    r.money = GetQuestLogRewardMoney and GetQuestLogRewardMoney(questId) or 0
    r.items = readItems(r, GetNumQuestLogRewards(questId), GetQuestLogRewardInfo)
    r.choices = readItems(r, GetNumQuestLogChoices(questId), GetQuestLogChoiceInfo)

    r.rep = {}
    for _, pair in ipairs(DB.Quest.reputationReward(questId) or {}) do
        r.rep[#r.rep + 1] = { factionId = pair[1], value = pair[2], name = factionName(pair[1]) }
    end
    sortRep(r.rep)

    local fixed, bestChoice = 0, 0
    for _, item in ipairs(r.items) do
        fixed = fixed + (item.sellPrice or 0) * item.count
    end
    for _, item in ipairs(r.choices) do
        bestChoice = math.max(bestChoice, (item.sellPrice or 0) * item.count)
    end
    r.vendorValue = fixed + bestChoice

    return r
end

---Appends the item IDs of r's rewards to `out`.
function Rewards.ItemIds(r, out)
    for _, list in ipairs({ r.items, r.choices }) do
        for _, item in ipairs(list) do
            if item.itemId then
                out[#out + 1] = item.itemId
            end
        end
    end
    return out
end

---Adds up several quests' rewards. `items` and `choices` become counts.
function Rewards.Sum(list)
    local total = { xp = 0, money = 0, vendorValue = 0, items = 0, choices = 0, rep = {}, xpEstimated = false }
    local repByFaction = {}
    for _, r in ipairs(list) do
        total.xp = total.xp + (r.xp or 0)
        total.xpEstimated = total.xpEstimated or r.xpEstimated or false
        total.money = total.money + r.money
        total.vendorValue = total.vendorValue + r.vendorValue
        total.items = total.items + #r.items
        if #r.choices > 0 then
            total.choices = total.choices + 1
        end
        for _, rep in ipairs(r.rep) do
            local sum = repByFaction[rep.factionId]
            if not sum then
                sum = { factionId = rep.factionId, name = rep.name, value = 0 }
                repByFaction[rep.factionId] = sum
                total.rep[#total.rep + 1] = sum
            end
            sum.value = sum.value + rep.value
        end
    end
    sortRep(total.rep)
    return total
end
