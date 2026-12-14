local _, ns = ...
if not ns.DB then return end

local WHEEL_STEP = 40

---A scroll frame with a scroll bar from whichever Blizzard template this client has, or with
---only mouse-wheel scrolling when it has neither.
function ns.CreateScrollFrame(parent)
    for _, template in ipairs({ "UIPanelScrollFrameTemplate", "ScrollFrameTemplate" }) do
        local ok, frame = pcall(CreateFrame, "ScrollFrame", nil, parent, template)
        if ok and frame and frame.ScrollBar then
            return frame
        end
    end
    local frame = CreateFrame("ScrollFrame", nil, parent)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(self, delta)
        local offset = self:GetVerticalScroll() - delta * WHEEL_STEP
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), offset)))
    end)
    return frame
end
