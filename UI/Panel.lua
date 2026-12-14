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
local TEXT_X = 18
local ICON = 22
local STEP_GAP = 10
local QUESTION_MARK_ICON = 134400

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

local frame, scroll, content, title, subtitle, separator, toggleButton
local footers = {} -- footers[1] sits at the bottom, footers[2] above it
local renderedQuestId, pendingQuestId, shownQuestId
local requestToken = 0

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

local function newItemButton()
    local button = CreateFrame("Button", nil, content)
    button:SetSize(ICON, ICON)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    button.count:SetPoint("BOTTOMRIGHT", 2, -1)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemId then
            GameTooltip:SetItemByID(self.itemId)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", function(self)
        if self.link then
            HandleModifiedItemClick(self.link) -- Shift-click links it in chat
        end
    end)
    return button
end

-- Layout: each function places its regions at (x, y) inside `content`, y growing downwards,
-- and returns the y below what it placed.

local function placeText(text, font, x, y)
    if not text or text == "" then
        return y
    end
    local region = acquire("text", newText)
    region:SetFontObject(font)
    region:SetWidth(CONTENT_WIDTH - x)
    region:SetPoint("TOPLEFT", x, -y)
    region:SetText(text)
    return y + region:GetStringHeight() + 3
end

local function placeItems(items, label, x, y)
    if #items == 0 then
        return y
    end
    local left = x
    if label then
        local region = acquire("text", newText)
        region:SetFontObject(GameFontDisableSmall)
        region:SetWidth(0)
        region:SetPoint("TOPLEFT", x, -(y + 6))
        region:SetText(label)
        left = x + region:GetStringWidth() + 4
    end
    local cursor = left
    for _, item in ipairs(items) do
        if cursor + ICON > CONTENT_WIDTH then
            cursor = left
            y = y + ICON + 3
        end
        local button = acquire("item", newItemButton)
        button:SetPoint("TOPLEFT", cursor, -y)
        button.itemId = item.itemId
        button.link = item.itemId and select(2, Rewards.GetItemInfo(item.itemId))
        button.icon:SetTexture(item.texture or QUESTION_MARK_ICON)
        button.count:SetText(item.count > 1 and item.count or "")
        cursor = cursor + ICON + 3
    end
    return y + ICON + 4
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
    local heading = Format.QuestTitle(step.id)
    if refused then
        heading = heading .. " |cffff6060(" .. L["not in game?"] .. ")|r"
    end

    y = placeText(heading, font, TEXT_X, y)
    y = placeText(Format.Rewards(r), GameFontHighlightSmall, TEXT_X, y)
    y = placeItems(r.items, nil, TEXT_X, y)
    y = placeItems(r.choices, L["Choose one:"], TEXT_X, y)
    if step.alsoRequired then
        y = placeText(L["Also requires:"] .. " " .. Format.QuestList(step.alsoRequired), GameFontDisableSmall, TEXT_X, y)
    end
    if step.unlocks then
        y = placeText(L["Also unlocks:"] .. " " .. Format.QuestList(step.unlocks), GameFontDisableSmall, TEXT_X, y)
    end
    return y + STEP_GAP
end

---Shows the totals blocks under the steps, the last block at the bottom. Each block gets its own
---font string: in one string, the coin icons of the second block did not show in game.
local function setFooter(blocks)
    blocks = blocks or {}
    local top
    for i, region in ipairs(footers) do
        local block = blocks[#blocks + 1 - i]
        region:SetText(block and ("|cffffd100%s|r\n%s"):format(block.label, block.text) or "")
        region:SetShown(block ~= nil)
        top = block and region or top
    end
    separator:ClearAllPoints()
    if top then
        separator:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 6)
        separator:SetPoint("BOTTOMRIGHT", top, "TOPRIGHT", 0, 6)
    else
        separator:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PADDING, PADDING)
        separator:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PADDING, PADDING)
    end
    separator:SetShown(top ~= nil)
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

local function render(questId, chain, rewards, failed)
    releaseAll()
    renderedQuestId, pendingQuestId = questId, nil
    if not chain then
        subtitle:SetText(L["Quest %d is not in QuestieDB."]:format(questId))
        setFooter(nil)
        content:SetHeight(1)
        return
    end

    local steps = chain.steps
    if #steps == 1 then
        subtitle:SetText(L["Single quest, no chain."])
    else
        subtitle:SetText(L["Step %d of %d in the chain."]:format(chain.current, #steps))
    end

    local y = 0
    for i, step in ipairs(steps) do
        y = placeStep(step, rewards[i], failed[step.id], i == chain.current, y)
    end
    content:SetHeight(math.max(1, y))
    scroll:SetVerticalScroll(0)

    setFooter(#steps > 1 and Format.ChainTotals(chain, rewards) or nil)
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

    for i = 1, 2 do
        local region = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if i == 1 then
            region:SetPoint("BOTTOMLEFT", PADDING, PADDING)
            region:SetPoint("BOTTOMRIGHT", -PADDING, PADDING)
        else
            region:SetPoint("BOTTOMLEFT", footers[1], "TOPLEFT", 0, 8)
            region:SetPoint("BOTTOMRIGHT", footers[1], "TOPRIGHT", 0, 8)
        end
        region:SetJustifyH("LEFT")
        region:SetJustifyV("BOTTOM")
        footers[i] = region
    end

    separator = frame:CreateTexture(nil, "ARTWORK")
    separator:SetColorTexture(1, 1, 1, 0.15)
    separator:SetHeight(1)
    setFooter(nil)

    scroll = ns.CreateScrollFrame(frame)
    scroll:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -10)
    scroll:SetPoint("BOTTOMRIGHT", separator, "TOPRIGHT", -SCROLLBAR, 6)

    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_WIDTH, 1)
    scroll:SetScrollChild(content)
end

---Shows questId in the panel, loading its chain unless it is already shown. `force` reloads.
function Panel.ShowQuest(questId, force)
    shownQuestId = questId
    local details = detailsFrame()
    if not questId or not details or not settings().panelShown then
        if frame then frame:Hide() end
        return
    end
    if not frame then create(details) end
    frame:Show()
    raiseAboveMap()
    if not force and (questId == renderedQuestId or questId == pendingQuestId) then
        return
    end

    requestToken = requestToken + 1
    local token = requestToken
    releaseAll()
    renderedQuestId, pendingQuestId = nil, questId
    title:SetText(Format.QuestTitle(questId))
    subtitle:SetText(L["Loading..."])
    setFooter(nil)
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
    toggleButton:SetSize(96, 22)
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
