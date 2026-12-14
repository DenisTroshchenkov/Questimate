local _, ns = ...

-- English strings are the keys: a string without a translation shows as is.
local L = setmetatable({}, { __index = function(_, key) return key end })
ns.L = L

if GetLocale() == "ruRU" then
    L["QuestieDB is missing or too old. Install or update QuestieDB."] = "QuestieDB не найдена или устарела. Установите или обновите QuestieDB."
    L["Select a quest in the quest log, or type /qe <quest ID>."] = "Выберите задание в журнале или введите /qe <ID задания>."
    L["Usage: /qe [quest ID] | /qe diag"] = "Команды: /qe [ID задания] | /qe diag"
    L["Quest %d is not in QuestieDB."] = "Задания %d нет в QuestieDB."
    L["Single quest, no chain."] = "Одиночное задание, цепочки нет."
    L["Step %d of %d in the chain."] = "Шаг %d из %d в цепочке."
    L["%s XP"] = "%s опыта"
    L["sells for %s"] = "продажа %s"
    L["items: %d"] = "предметов: %d"
    L["choices: %d"] = "наград на выбор: %d"
    L["no rewards"] = "без наград"
    L["Items:"] = "Предметы:"
    L["Choose one:"] = "На выбор:"
    L["Also requires:"] = "Также нужно:"
    L["Also unlocks:"] = "Также открывает:"
    L["not in game?"] = "нет в игре?"
    L["To the end of the chain (quests: %d):"] = "До конца цепочки (заданий: %d):"
    L["Whole chain (quests: %d):"] = "Вся цепочка (заданий: %d):"
    L["XP:"] = "Опыт:"
    L["Reputation:"] = "Репутация:"
    L["Gold:"] = "Золото:"
    L["Vendor value:"] = "Продажа предметов:"
    L["Choice rewards:"] = "Наград на выбор:"
    L["none"] = "нет"
    L["estimate"] = "оценка"
    L["and %d more factions (hover)"] = "и ещё фракций: %d (наведите)"
    L["item not loaded"] = "предмет не загрузился"
    L["Quests in the chain:"] = "Задания цепочки:"
    L["ID %d"] = "ID %d"
    L["~ means XP estimated from QuestieDB."] = "~ — опыт оценён по QuestieDB."
    L["Chain"] = "Цепочка"
    L["Loading..."] = "Загрузка..."
    L["Questimate diagnostics"] = "Questimate: диагностика"
    L["Ctrl+A, Ctrl+C to copy. Esc to close."] = "Ctrl+A, Ctrl+C — скопировать. Esc — закрыть."
end
