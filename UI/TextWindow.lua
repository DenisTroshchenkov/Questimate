local _, ns = ...
if not ns.DB then return end
local L = ns.L

-- A movable window with selectable text: for /qe diag, so a report fits in one screenshot
-- or can be copied with Ctrl+A, Ctrl+C.

local window, editBox

local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local function create()
    window = CreateFrame("Frame", "QuestimateTextWindow", UIParent, "BackdropTemplate")
    window:SetSize(620, 460)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetBackdrop(BACKDROP)
    window:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    table.insert(UISpecialFrames, "QuestimateTextWindow") -- Esc closes it

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    window.title:SetPoint("TOPLEFT", 12, -10)

    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 12, 10)
    hint:SetText(L["Ctrl+A, Ctrl+C to copy. Esc to close."])

    local scroll = ns.CreateScrollFrame(window)
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 28)

    editBox = CreateFrame("EditBox", nil, scroll)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFontObject(ChatFontNormal)
    editBox:SetWidth(570)
    editBox:SetScript("OnEscapePressed", function() window:Hide() end)
    scroll:SetScrollChild(editBox)
end

function ns.ShowText(title, text)
    if not window then create() end
    window.title:SetText(title)
    editBox:SetText(text)
    editBox:SetCursorPosition(0)
    window:Show()
end
