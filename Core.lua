local addonName, ns = ...
local L = ns.L

ns.name = addonName

function ns.Print(...)
    print("|cff33ff99Questimate:|r", ...)
end

if type(GetLibQuestieDB) ~= "function" then
    ns.Print(L["QuestieDB is missing or too old. Install or update QuestieDB."])
    return
end

-- 6 is the QuestieDB contract (API version) this addon is written against.
local DB = GetLibQuestieDB(6, addonName)
if not DB then
    return -- QuestieDB has already told the player what to update.
end
-- Every other file stops early when this is nil.
ns.DB = DB

-- Events ---------------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}

---Calls handler(...) on every `event`. Returns false when the client does not know the event.
function ns.On(event, handler)
    if not handlers[event] then
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
            return false
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], handler)
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(handlers[event]) do
        handler(...)
    end
end)

-- Loading client data --------------------------------------------------------------------------
-- The client answers reward questions for any quest ID, but only after it has loaded that quest
-- from the server. Items need the same for their names, links and sell prices.

local loaders = {
    quest = {
        event = "QUEST_DATA_LOAD_RESULT",
        isCached = function(id) return HaveQuestData and HaveQuestData(id) end,
        request = function(id) C_QuestLog.RequestLoadQuestByID(id) end,
    },
    item = {
        event = "ITEM_DATA_LOAD_RESULT",
        isCached = function(id) return C_Item.IsItemDataCachedByID(id) end,
        request = function(id) C_Item.RequestLoadItemDataByID(id) end,
    },
}

local waiters = {}
for kind, loader in pairs(loaders) do
    local list = {}
    waiters[kind] = list
    ns.On(loader.event, function(id, success)
        for i = #list, 1, -1 do
            if list[i](id, success) then
                table.remove(list, i)
            end
        end
    end)
end

---Loads the quests or items in `ids` that the client has not cached, then calls onDone(failed)
---once all have answered or after `timeout` seconds. `failed` is the set of IDs the server refused.
---`force` asks the server again even for cached IDs.
---@param kind "quest"|"item"
function ns.Load(kind, ids, onDone, timeout, force)
    local loader = loaders[kind]
    local pending, count, failed, finished = {}, 0, {}, false

    for _, id in ipairs(ids) do
        if not pending[id] and (force or not loader.isCached(id)) then
            pending[id] = true
            count = count + 1
        end
    end

    local function finish()
        if finished then return end
        finished = true
        onDone(failed)
    end

    if count == 0 then
        finish()
        return
    end

    table.insert(waiters[kind], function(id, success)
        if finished then return true end
        if pending[id] then
            pending[id] = nil
            count = count - 1
            if not success then failed[id] = true end
            if count == 0 then
                finish()
                return true
            end
        end
        return false
    end)
    for id in pairs(pending) do
        loader.request(id)
    end
    C_Timer.After(timeout or 2, finish)
end
