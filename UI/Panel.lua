local _, ns = ...
if not ns.DB then return end
local L, Format, Rewards = ns.L, ns.Format, ns.Rewards

-- The chain panel beside the quest log's details view, plus the "Chain" button that toggles it.
-- It only adds frames next to Blizzard's: it hooks with hooksecurefunc and HookScript and never
-- writes to Blizzard frames, so it cannot taint them.
local Panel = {}
ns.Panel = Panel

local WIDTH = 310
local PADDING = 10
local SCROLLBAR = 26
local CONTENT_WIDTH = WIDTH - 2 * PADDING - SCROLLBAR
local TEXT_X = 18 -- rows of a step start here, right of its status icon
local INDENT = 12 -- nested rows: factions, items
local ITEM_ICON = 16
local STEP_GAP = 8
local SECTION_GAP = 12
local BUTTON_WIDTH = 96
-- With more factions than this, only the first is listed, then "and N more", the rest on hover.
local MAX_REP_LISTED = 2
local QUESTION_MARK_ICON = 134400
local GREY, LABEL = "|cff808080", "|cffb0b0b0"

local STATUS_ICON = {
    done = "Interface\\RaidFrame\\ReadyCheck-Ready",
    active = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    available = "Interface\\GossipFrame\\AvailableQuestIcon",
    locked = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK",
}

-- A solid background: the tooltip one lets the map show through.
local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

-- Map pins and other addons' overlays on the map sit at high frame levels in the map's strata,
-- so the panel goes one strata above the map to stay on top of them.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG" }

local frame, scroll, content, title, subtitle, toggleButton
local renderedQuestId, pendingQuestId, shownQuestId
local requestToken = 0
-- The shown rewards may still lack items the server had not sent yet; then a watch redraws them
-- when they come, and choosing the same quest again reads them again.
local renderedSuspect, renderedAt = false, 0
local stopWatch = function() end

local function settings()
    QuestimateDB = QuestimateDB or {}
    if QuestimateDB.panelShown == nil then
        QuestimateDB.panelShown = true
    end
    return QuestimateDB
end

local function detailsFrame()
    return QuestMapFrame and QuestMapFrame.DetailsFrame
end

local function currentQuestId()
    local details = detailsFrame()
    local id = details and details.questID
    if not id or id == 0 then
        id = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    end
    return (id and id > 0) and id or nil
end

-- Pools: every render hides what it used and takes regions again in order.

local pools = {}

local function acquire(kind, create)
    local pool = pools[kind]
    if not pool then
        pool = { used = 0 }
        pools[kind] = pool
    end
    pool.used = pool.used + 1
    local object = pool[pool.used]
    if not object then
        object = create()
        pool[pool.used] = object
    end
    object:ClearAllPoints()
    object:Show()
    return object
end

local function releaseAll()
    for _, pool in pairs(pools) do
        for i = 1, #pool do
            pool[i]:Hide()
        end
        pool.used = 0
    end
end

local function newText()
    local text = content:CreateFontString(nil, "OVERLAY")
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    return text
end

local function newStatusIcon()
    local icon = content:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    return icon
end

local function newLine()
    local line = content:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.12)
    line:SetHeight(1)
    return line
end

-- An item reward on its own row: icon, then name and count. Hover for the item's tooltip,
-- Shift-click to link it in chat.
local function newItemRow()
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ITEM_ICON)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ITEM_ICON, ITEM_ICON)
    row.icon:SetPoint("LEFT")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.text:SetPoint("RIGHT")
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:SetScript("OnEnter", function(self)
        if self.itemId then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.itemId)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if self.link then
            HandleModifiedItemClick(self.link)
        end
    end)
    return row
end

-- An invisible area over some rows that shows a tooltip with more lines.
local function newHover()
    local hover = CreateFrame("Frame", nil, content)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.heading)
        for _, line in ipairs(self.lines) do
            GameTooltip:AddLine(line)
        end
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return hover
end

-- Layout: each function places its regions at (x, y) inside `content`, y growing downwards,
-- and returns the y below what it placed.

local function placeText(text, font, x, y)
    local region = acquire("text", newText)
    region:SetFontObject(font)
    region:SetWidth(CONTENT_WIDTH - x)
    region:SetPoint("TOPLEFT", x, -y)
    region:SetText(text)
    return y + region:GetStringHeight() + 3
end

---"Label: value" on one row.
local function placeRow(label, value, x, y)
    return placeText(LABEL .. label .. "|r " .. value, GameFontHighlightSmall, x, y)
end

local function placeLine(y)
    local line = acquire("line", newLine)
    line:SetPoint("TOPLEFT", 0, -y)
    line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
    return y + 1
end

local function placeHover(heading, lines, x, top, bottom)
    local hover = acquire("hover", newHover)
    hover:SetPoint("TOPLEFT", x, -top)
    hover:SetSize(CONTENT_WIDTH - x, bottom - top)
    hover.heading, hover.lines = heading, lines
end

---"Reputation:" and the factions under it; past MAX_REP_LISTED, the first and a count, with
---every faction in a tooltip.
local function placeRep(rep, x, y)
    if #rep == 0 then
        return placeRow(L["Reputation:"], GREY .. L["none"] .. "|r", x, y)
    end
    local top = y
    y = placeRow(L["Reputation:"], "", x, y)
    local listed = #rep <= MAX_REP_LISTED and #rep or 1
    for i = 1, listed do
        y = placeText(Format.Rep(rep[i]), GameFontHighlightSmall, x + INDENT, y)
    end
    if listed < #rep then
        y = placeText(GREY .. L["and %d more factions (hover)"]:format(#rep - listed) .. "|r",
            GameFontHighlightSmall, x + INDENT, y)
        local lines = {}
        for i, faction in ipairs(rep) do
            lines[i] = Format.Rep(faction)
        end
        placeHover(L["Reputation:"], lines, x, top, y)
    end
    return y
end

local function itemText(item)
    if item.name then
        return item.count > 1 and ("%s x%d"):format(item.name, item.count) or item.name
    end
    return GREY .. (item.itemId and ("#" .. item.itemId) or L["item not loaded"]) .. "|r"
end

---"Label:" and one row per item under it.
local function placeItems(items, label, x, y)
    y = placeRow(label, "", x, y)
    for _, item in ipairs(items) do
        local row = acquire("item", newItemRow)
        row:SetPoint("TOPLEFT", x + INDENT, -y)
        row:SetWidth(CONTENT_WIDTH - x - INDENT)
        row.itemId = item.itemId
        row.link = item.itemId and select(2, Rewards.GetItemInfo(item.itemId))
        row.icon:SetTexture(item.texture or QUESTION_MARK_ICON)
        row.text:SetText(itemText(item))
        local color = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
        if color and item.name then
            row.text:SetTextColor(color.r, color.g, color.b)
        else
            row.text:SetTextColor(1, 1, 1)
        end
        y = y + ITEM_ICON + 2
    end
    return y + 1
end

---One quest's rewards, a row each: XP, reputation, gold, items, vendor value.
local function placeQuestRewards(r, x, y)
    y = placeRow(L["XP:"], Format.Xp(r), x, y)
    y = placeRep(r.rep, x, y)
    y = placeRow(L["Gold:"], Format.Gold(r.money), x, y)
    if #r.items == 0 and #r.choices == 0 then
        y = placeRow(L["Items:"], GREY .. L["none"] .. "|r", x, y)
    end
    if #r.items > 0 then
        y = placeItems(r.items, L["Items:"], x, y)
    end
    if #r.choices > 0 then
        y = placeItems(r.choices, L["Choose one:"], x, y)
    end
    if r.vendorValue > 0 then
        y = placeRow(L["Vendor value:"], Format.Money(r.vendorValue), x, y)
    end
    return y
end

---A Rewards.Sum total, a row each, under its heading.
local function placeTotal(heading, total, y)
    y = placeText(heading, GameFontNormal, 0, y)
    y = placeRow(L["XP:"], Format.Xp(total), TEXT_X, y)
    y = placeRep(total.rep, TEXT_X, y)
    y = placeRow(L["Gold:"], Format.Gold(total.money), TEXT_X, y)
    y = placeRow(L["Items:"], total.items > 0 and tostring(total.items) or (GREY .. L["none"] .. "|r"), TEXT_X, y)
    if total.choices > 0 then
        y = placeRow(L["Choice rewards:"], tostring(total.choices), TEXT_X, y)
    end
    if total.vendorValue > 0 then
        y = placeRow(L["Vendor value:"], Format.Money(total.vendorValue), TEXT_X, y)
    end
    return y + SECTION_GAP
end

local function placeStep(step, r, refused, isCurrent, y)
    local icon = acquire("status", newStatusIcon)
    icon:SetTexture(STATUS_ICON[step.status])
    icon:SetPoint("TOPLEFT", 0, -(y + 1))

    local font = GameFontHighlight
    if isCurrent then
        font = GameFontNormal
    elseif step.status == "done" then
        font = GameFontDisable
    end
    local heading = Format.QuestTitle(step.id) .. Format.QuestId(step.id)
    if refused then
        heading = heading .. " |cffff6060(" .. L["not in game?"] .. ")|r"
    end

    y = placeText(heading, font, TEXT_X, y)
    y = placeQuestRewards(r, TEXT_X, y)
    if step.alsoRequired then
        y = placeText(L["Also requires:"] .. " " .. Format.QuestList(step.alsoRequired), GameFontDisableSmall, TEXT_X, y)
    end
    if step.unlocks then
        y = placeText(L["Also unlocks:"] .. " " .. Format.QuestList(step.unlocks), GameFontDisableSmall, TEXT_X, y)
    end
    return y
end

local function raiseAboveMap()
    local strata = (WorldMapFrame or QuestMapFrame):GetFrameStrata()
    for i, name in ipairs(STRATA) do
        if name == strata and STRATA[i + 1] then
            if frame:GetFrameStrata() ~= STRATA[i + 1] then
                frame:SetFrameStrata(STRATA[i + 1])
            end
            return
        end
    end
end

---Totals first, the decision is made on them; then every step of the chain. `isUpdate` redraws
---with late rewards and keeps the scroll position.
local function render(questId, chain, rewards, failed, isUpdate)
    local offset = isUpdate and scroll:GetVerticalScroll() or 0
    releaseAll()
    renderedQuestId, pendingQuestId = questId, nil
    renderedSuspect, renderedAt = false, GetTime()
    if not chain then
        subtitle:SetText(L["Quest %d is not in QuestieDB."]:format(questId))
        content:SetHeight(1)
        return
    end

    local steps = chain.steps
    local y = 0
    if #steps == 1 then
        subtitle:SetText(L["Single quest, no chain."])
    else
        subtitle:SetText(L["Step %d of %d in the chain."]:format(chain.current, #steps))
        for _, block in ipairs(Format.ChainTotals(chain, rewards)) do
            y = placeTotal(block.label, block.total, y)
        end
        y = placeText(L["Quests in the chain:"], GameFontNormal, 0, y)
        y = y + 4
    end

    for i, step in ipairs(steps) do
        if i > 1 then
            y = placeLine(y + STEP_GAP / 2) + STEP_GAP / 2
        end
        y = placeStep(step, rewards[i], failed[step.id], i == chain.current, y)
    end
    content:SetHeight(math.max(1, y))
    scroll:SetVerticalScroll(offset)

    renderedSuspect = ns.MayBeIncomplete(rewards)
    if renderedSuspect and not isUpdate then
        stopWatch = ns.WatchLateRewards(chain, rewards, function(fresh)
            if renderedQuestId == questId then
                render(questId, chain, fresh, failed, true)
            end
        end)
    end
end

local function create(details)
    frame = CreateFrame("Frame", "QuestimatePanel", details, "BackdropTemplate")
    frame:SetWidth(WIDTH)
    frame:SetPoint("TOPRIGHT", QuestMapFrame, "TOPLEFT", -4, 0)
    frame:SetPoint("BOTTOMRIGHT", QuestMapFrame, "BOTTOMLEFT", -4, 0)
    frame:SetBackdrop(BACKDROP)
    frame:SetBackdropColor(0.06, 0.06, 0.06, 0.97)
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    frame:EnableMouse(true) -- clicks must not fall through to the map
    frame:SetFrameLevel(details:GetFrameLevel() + 20)
    raiseAboveMap()
    -- The map can change strata when it is shown again or resized, and that resets the panel's.
    frame:SetScript("OnShow", raiseAboveMap)
    frame:SetScript("OnSizeChanged", function()
        C_Timer.After(0, raiseAboveMap)
    end)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() Panel.SetShown(false) end)

    title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", PADDING, -PADDING)
    title:SetPoint("RIGHT", -28, 0)
    title:SetJustifyH("LEFT")

    subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetPoint("RIGHT", -PADDING, 0)
    subtitle:SetJustifyH("LEFT")

    scroll = ns.CreateScrollFrame(frame)
    scroll:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -10)
    scroll:SetPoint("BOTTOMRIGHT", -(PADDING + SCROLLBAR), PADDING)

    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_WIDTH, 1)
    scroll:SetScrollChild(content)
end

-- The "Chain" button goes midway between the buttons on its left and right in the details
-- frame's top bar. They are found by position, since their names differ between clients and
-- addons add their own; the layout is only known a frame after the details are shown.
local function layoutToggleButton()
    local details = detailsFrame()
    local bar = details and details.BackFrame
    if not toggleButton or not bar then return end
    local barLeft, barBottom, barWidth, barHeight = bar:GetRect()
    if not barLeft then return end
    local barRight, barTop = barLeft + barWidth, barBottom + barHeight
    local middle = barLeft + barWidth / 2
    local leftEdge, rightEdge = barLeft, barRight
    local found = {}
    for _, parent in ipairs({ bar, details }) do
        for _, child in ipairs({ parent:GetChildren() }) do
            if child ~= toggleButton and child:IsShown() and child:IsObjectType("Button") then
                local left, bottom, width, height = child:GetRect()
                local centerY = bottom and bottom + height / 2
                if centerY and centerY >= barBottom and centerY <= barTop then
                    if left + width / 2 < middle then
                        leftEdge = math.max(leftEdge, left + width)
                    else
                        rightEdge = math.min(rightEdge, left)
                    end
                    found[#found + 1] = ("%s %.0f-%.0f"):format(child:GetName() or "?", left - barLeft, left + width - barLeft)
                end
            end
        end
    end
    toggleButton:SetWidth(math.max(60, math.min(BUTTON_WIDTH, rightEdge - leftEdge - 8)))
    toggleButton:ClearAllPoints()
    toggleButton:SetPoint("CENTER", bar, "LEFT", (leftEdge + rightEdge) / 2 - barLeft, 0)
    Panel.toggleLayout = ("bar %.0f wide; neighbours %s; chain button centred at %.0f"):format(
        barWidth, #found > 0 and table.concat(found, ", ") or "none", (leftEdge + rightEdge) / 2 - barLeft)
end

-- Measuring someone else's frames must never break the quest log: failures keep the old spot.
local function relayoutToggleButton()
    C_Timer.After(0, function()
        pcall(layoutToggleButton)
    end)
end

---Shows questId in the panel, loading its chain unless it is already shown. `force` reloads.
function Panel.ShowQuest(questId, force)
    shownQuestId = questId
    relayoutToggleButton()
    local details = detailsFrame()
    if not questId or not details or not settings().panelShown then
        if frame then frame:Hide() end
        return
    end
    if not frame then create(details) end
    frame:Show()
    raiseAboveMap()
    if not force and questId == pendingQuestId then
        return
    end
    -- Rewards that may be incomplete are read again when the quest is chosen again, though not
    -- right after they were drawn: both hooks fire for one click.
    if not force and questId == renderedQuestId and (not renderedSuspect or GetTime() - renderedAt < 1) then
        return
    end

    stopWatch()
    requestToken = requestToken + 1
    local token = requestToken
    releaseAll()
    renderedQuestId, pendingQuestId = nil, questId
    title:SetText(Format.QuestTitle(questId) .. Format.QuestId(questId))
    subtitle:SetText(L["Loading..."])
    content:SetHeight(1)
    ns.Estimate(questId, function(chain, rewards, failed)
        if token == requestToken then
            render(questId, chain, rewards, failed)
        end
    end)
end

function Panel.SetShown(show)
    settings().panelShown = show
    if show then
        Panel.ShowQuest(currentQuestId() or shownQuestId)
    elseif frame then
        frame:Hide()
    end
end

function Panel.IsShown()
    return frame ~= nil and frame:IsVisible()
end

local function createToggleButton(details)
    toggleButton = CreateFrame("Button", "QuestimateToggleButton", details, "UIPanelButtonTemplate")
    toggleButton:SetSize(BUTTON_WIDTH, 22)
    toggleButton:SetText(L["Chain"])
    local bar = details.BackFrame
    if bar then
        toggleButton:SetPoint("CENTER", bar, "CENTER", 0, 0)
        toggleButton:SetFrameLevel(bar:GetFrameLevel() + 5)
    else
        toggleButton:SetPoint("TOP", details, "TOP", 0, -4)
    end
    toggleButton:SetScript("OnClick", function()
        Panel.SetShown(not Panel.IsShown())
    end)
end

-- Hooks ---------------------------------------------------------------------------------------

local hooked = false

local function tryHook()
    local details = detailsFrame()
    if hooked or not details then
        return
    end
    hooked = true
    createToggleButton(details)
    if QuestMapFrame_ShowQuestDetails then
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function(questId)
            Panel.ShowQuest(questId)
        end)
    end
    -- Also covers details opened by paths that skip that function. Deferred one frame so the
    -- details frame has its quest ID by then.
    details:HookScript("OnShow", function()
        C_Timer.After(0, function()
            Panel.ShowQuest(currentQuestId())
        end)
    end)
end

Panel.TryHook = tryHook
Panel.GetFrame = function() return frame end
Panel.IsHooked = function() return hooked end

ns.On("PLAYER_LOGIN", tryHook)
ns.On("ADDON_LOADED", tryHook)

-- Turning in or taking a chain step changes the statuses shown.
local refreshPending = false
local function refreshSoon()
    if not Panel.IsShown() then
        renderedQuestId = nil
        return
    end
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.5, function()
        refreshPending = false
        if Panel.IsShown() then
            Panel.ShowQuest(shownQuestId, true)
        end
    end)
end
for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
    ns.On(event, refreshSoon)
end
