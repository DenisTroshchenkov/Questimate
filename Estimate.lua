local _, ns = ...
if not ns.DB then return end
local Chain, Rewards = ns.Chain, ns.Rewards

local RETRIES, RETRY_DELAY = 3, 0.5

-- Quests asked about again this session because they came back with no money and no items.
local askedAgain = {}

local function isBare(r)
    return r.money == 0 and #r.items == 0 and #r.choices == 0
end

---Builds the chain through questId, loads every step and its reward items from the client, then
---calls onReady(chain, rewards, failed): rewards[i] belongs to chain.steps[i], and `failed` is
---the set of quest IDs the server refused. Calls onReady(nil) when QuestieDB lacks the quest.
function ns.Estimate(questId, onReady)
    local chain = Chain.Build(questId)
    if not chain then
        onReady(nil)
        return
    end

    local ids = {}
    for i, step in ipairs(chain.steps) do
        ids[i] = step.id
    end

    local failed, attempts = {}, 0
    local function readAll()
        local rewards, again = {}, {}
        for i, id in ipairs(ids) do
            local r = Rewards.ForQuest(id)
            rewards[i] = r
            if r.incomplete or (isBare(r) and not askedAgain[id] and not failed[id]) then
                askedAgain[id] = true
                again[#again + 1] = id
            end
        end
        return rewards, again
    end

    -- Reads the rewards and loads their items. Items that came back without a name or an ID, and
    -- quests with no money and no items the first time, may only be half-loaded: their quests are
    -- asked for again and everything is read again, a few times at most.
    local function collect()
        local itemIds = {}
        for _, id in ipairs(ids) do
            Rewards.ItemIds(Rewards.ForQuest(id), itemIds)
        end
        ns.Load("item", itemIds, function()
            local rewards, again = readAll()
            if #again == 0 or attempts >= RETRIES then
                onReady(chain, rewards, failed)
                return
            end
            attempts = attempts + 1
            ns.Load("quest", again, function()
                C_Timer.After(RETRY_DELAY, collect)
            end, 1, true)
        end, 1.5)
    end

    ns.Load("quest", ids, function(refused)
        failed = refused
        collect()
    end)
end

---Totals for the steps not done yet and for the whole chain.
---@return table left, number leftCount, table whole
function ns.ChainTotals(chain, rewards)
    local left = {}
    for i, step in ipairs(chain.steps) do
        if step.status ~= "done" then
            left[#left + 1] = rewards[i]
        end
    end
    return Rewards.Sum(left), #left, Rewards.Sum(rewards)
end
