local _, ns = ...
if not ns.DB then return end
local Chain, Rewards = ns.Chain, ns.Rewards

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
            onReady(chain, rewards, failed)
        end, 1.5)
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
