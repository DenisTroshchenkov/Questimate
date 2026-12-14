local _, ns = ...
local DB = ns.DB
if not DB then return end
local Player = ns.Player

local Chain = {}
ns.Chain = Chain

local MAX_STEPS = 50
local abs = math.abs

-- Reverse links, built on first use with one pass over every quest:
-- prevByNext[id] lists quests whose nextQuestInChain is id;
-- unlockedBy[id] lists quests that name id among their prerequisites.
local prevByNext, unlockedBy

local function addTo(map, key, value)
    local list = map[key]
    if not list then
        list = {}
        map[key] = list
    end
    list[#list + 1] = value
end

local function buildIndexes()
    local started = debugprofilestop()
    prevByNext, unlockedBy = {}, {}
    local Quest = DB.Quest
    for _, id in ipairs(Quest.GetAllIds()) do
        local nextId = Quest.nextQuestInChain(id)
        if nextId and nextId > 0 then
            addTo(prevByNext, nextId, id)
        end
        for _, pre in ipairs(Quest.preQuestSingle(id) or {}) do
            addTo(unlockedBy, pre, id)
        end
        -- A negative ID in preQuestGroup is still a prerequisite; the sign only changes how
        -- exclusive alternatives count.
        for _, pre in ipairs(Quest.preQuestGroup(id) or {}) do
            addTo(unlockedBy, abs(pre), id)
        end
    end
    Chain.indexBuildMs = debugprofilestop() - started
end

function Chain.EnsureIndexes()
    if not prevByNext then buildIndexes() end
end

---Picks one quest from alternatives: one the player has done or holds, else one they may take.
local function pickOne(ids)
    if not ids then return nil end
    local eligible
    for _, id in ipairs(ids) do
        id = abs(id)
        if Player.IsCompleted(id) or Player.IsInLog(id) then
            return id
        end
        if not eligible and Player.IsEligible(id) then
            eligible = id
        end
    end
    return eligible or (ids[1] and abs(ids[1]))
end

---The step before questId, and any other quests that are required alongside it.
local function previousOf(questId)
    local Quest = DB.Quest
    local single = Quest.preQuestSingle(questId)
    if single then
        return pickOne(single)
    end

    local group = Quest.preQuestGroup(questId)
    if group then
        -- Every quest in the group is required. Follow the one that leads here; list the rest.
        local main
        for _, id in ipairs(group) do
            if Quest.nextQuestInChain(abs(id)) == questId then
                main = abs(id)
                break
            end
        end
        main = main or pickOne(group)
        local others = {}
        for _, id in ipairs(group) do
            if abs(id) ~= main then
                others[#others + 1] = abs(id)
            end
        end
        return main, (#others > 0) and others or nil
    end

    return pickOne(prevByNext[questId])
end

---The step after questId.
local function nextOf(questId)
    local Quest = DB.Quest
    local nextId = Quest.nextQuestInChain(questId)
    if nextId and nextId > 0 then
        if Player.IsEligible(nextId) then
            return nextId
        end
        -- A step can exist in one version per race or class: take the player's version.
        for _, alternative in ipairs(Quest.exclusiveTo(nextId) or {}) do
            if Quest.Exists(alternative) and Player.IsEligible(alternative) then
                return alternative
            end
        end
        return nextId
    end

    -- An optional lead-in quest continues with the quest it leads to.
    local target = Quest.breadcrumbForQuestId(questId)
    if target and target > 0 then
        return target
    end

    -- No explicit next step: follow the quest this one unlocks, but only if there is just one.
    local only
    for _, id in ipairs(unlockedBy[questId] or {}) do
        if Player.IsEligible(id) then
            if only then return nil end
            only = id
        end
    end
    return only
end

---@class ChainStep
---@field id number
---@field status "done"|"active"|"available"|"locked"
---@field alsoRequired number[]? Other quests required together with the previous step.
---@field unlocks number[]? Quests this step opens besides the next step.

---Builds the linear chain through questId. Returns nil when QuestieDB does not know the quest.
---@return { questId: number, current: number, steps: ChainStep[] }?
function Chain.Build(questId)
    if not DB.Quest.Exists(questId) then
        return nil
    end
    Chain.EnsureIndexes()

    local seen = { [questId] = true }
    local steps = { { id = questId } }

    local cursor = questId
    for _ = 1, MAX_STEPS do
        local previous, alsoRequired = previousOf(cursor)
        if not previous or seen[previous] or not DB.Quest.Exists(previous) then
            break
        end
        seen[previous] = true
        steps[1].alsoRequired = alsoRequired -- steps[1] is still `cursor` here
        table.insert(steps, 1, { id = previous })
        cursor = previous
    end
    local current = #steps

    cursor = questId
    for _ = 1, MAX_STEPS do
        local nextId = nextOf(cursor)
        if not nextId or seen[nextId] or not DB.Quest.Exists(nextId) then
            break
        end
        seen[nextId] = true
        steps[#steps + 1] = { id = nextId }
        cursor = nextId
    end

    local blocked = false
    for _, step in ipairs(steps) do
        if Player.IsCompleted(step.id) then
            step.status = "done"
        elseif Player.IsInLog(step.id) then
            step.status = "active"
        elseif blocked then
            step.status = "locked"
        else
            step.status = "available"
        end
        if step.status ~= "done" then
            blocked = true
        end

        local extra = {}
        for _, id in ipairs(unlockedBy[step.id] or {}) do
            if not seen[id] and Player.IsEligible(id) then
                extra[#extra + 1] = id
            end
        end
        step.unlocks = (#extra > 0) and extra or nil
    end

    return { questId = questId, current = current, steps = steps }
end
