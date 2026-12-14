local _, ns = ...
local DB = ns.DB
if not DB then return end

local Player = {}
ns.Player = Player

local raceFlag, classFlag

function Player.Refresh()
    local _, _, raceId = UnitRace("player")
    raceFlag = raceId and DB.Enum.raceMaskById[raceId]
    local _, _, classId = UnitClass("player")
    classFlag = classId and 2 ^ (classId - 1)
end

ns.On("PLAYER_LOGIN", Player.Refresh)

-- Arithmetic instead of bit operations: race masks go past 32 bits (Skyborne).
local function hasFlag(mask, flag)
    if not mask or mask == 0 or not flag then
        return true
    end
    return mask % (2 * flag) >= flag
end

---Whether the player's race and class may take the quest.
function Player.IsEligible(questId)
    if not classFlag then Player.Refresh() end
    return hasFlag(DB.Quest.requiredRaces(questId), raceFlag)
        and hasFlag(DB.Quest.requiredClasses(questId), classFlag)
end

function Player.IsCompleted(questId)
    return C_QuestLog.IsQuestFlaggedCompleted(questId) == true
end

function Player.IsInLog(questId)
    return C_QuestLog.GetLogIndexForQuestID(questId) ~= nil
end

function Player.IsMaxLevel()
    local maxLevel = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() or GetMaxPlayerLevel()
    return UnitLevel("player") >= maxLevel
end
