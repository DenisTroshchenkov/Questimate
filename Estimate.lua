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

-- Late answers -----------------------------------------------------------------------------------
-- The server can answer after ns.Estimate stopped waiting; the rewards it read then lack items.
-- A watch reads the rewards again when quest or item data arrives, for a while.

local WATCH_SECONDS, DEBOUNCE = 15, 0.3
local CHECK_AT = { 2, 5, 10 } -- seconds; also re-read without an event, in case none comes

local watches = {}

local function signature(r)
    local named = 0
    for _, list in ipairs({ r.items, r.choices }) do
        for _, item in ipairs(list) do
            if item.name then named = named + 1 end
        end
    end
    return table.concat({ r.xp or 0, r.money, #r.items, #r.choices, named, r.vendorValue }, ":")
end

---True when some step's rewards may still be on their way: an item without a name or an ID, or
---a quest with no money and no items.
function ns.MayBeIncomplete(rewards)
    for _, r in ipairs(rewards) do
        if r.incomplete or isBare(r) then
            return true
        end
    end
    return false
end

---Reads the chain's rewards again whenever quest or item data arrives, for WATCH_SECONDS, and
---calls onChange(rewards) when they differ from what was shown. Returns a function that stops it.
function ns.WatchLateRewards(chain, rewards, onChange)
    local shown = {}
    for i, r in ipairs(rewards) do
        shown[i] = signature(r)
    end
    local watch = { scheduled = false }

    local function stop()
        watches[watch] = nil
    end

    local function recheck()
        watch.scheduled = false
        if not watches[watch] then return end
        local fresh, changed, itemIds = {}, false, {}
        for i, step in ipairs(chain.steps) do
            fresh[i] = Rewards.ForQuest(step.id)
            Rewards.ItemIds(fresh[i], itemIds)
            local sig = signature(fresh[i])
            if sig ~= shown[i] then
                shown[i], changed = sig, true
            end
        end
        if changed then
            onChange(fresh)
            -- New items still need names and prices; their arrival triggers another pass.
            ns.Load("item", itemIds, function() watch.schedule(0) end, 1.5)
        end
    end

    function watch.schedule(delay)
        if watches[watch] and not watch.scheduled then
            watch.scheduled = true
            C_Timer.After(delay or DEBOUNCE, recheck)
        end
    end

    watches[watch] = true
    for _, seconds in ipairs(CHECK_AT) do
        C_Timer.After(seconds, function() watch.schedule(0) end)
    end
    C_Timer.After(WATCH_SECONDS, stop)
    return stop
end

for _, event in ipairs({ "QUEST_DATA_LOAD_RESULT", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
    ns.On(event, function()
        for watch in pairs(watches) do
            watch.schedule()
        end
    end)
end
