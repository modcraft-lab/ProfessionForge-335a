local _, PF = ...
local UI, L = PF.UI, PF.L
local C = UI.colors

local FLAT = "Interface\\Buttons\\WHITE8X8"
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local RULER_H, TOP_SKILL = 12, 450
-- Colors of the steps: dimmer than the names, so the marks of the ranks stand out.
local SEGMENT = {
    learn = { 0.54, 0.48, 0.11 }, profit = { 0.18, 0.48, 0.20 }, tool = { 0.60, 0.38, 0.12 },
    gap = { 0.55, 0.20, 0.16 }, plain = { 0.42, 0.35, 0.23 },
}

-- The skill from 1 to 450 as one bar: a colored piece for each step, a mark at each rank, the current skill
-- and a frame around the selected step. kindOf(step) names its color, onPick(step) is called when a piece is clicked.
function UI.SkillRuler(parent, kindOf, onPick)
    local ruler = CreateFrame("Frame", nil, parent)
    ruler:SetHeight(RULER_H)
    for i, color in ipairs({ C.buttonEdge, C.button }) do
        local t = ruler:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(FLAT)
        t:SetPoint("TOPLEFT", i - 1, 1 - i)
        t:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
        t:SetVertexColor(unpack(color))
    end
    local pieces, steps, width = {}, {}, 1
    local function flat(layer, color)
        local t = ruler:CreateTexture(nil, layer)
        t:SetTexture(FLAT)
        t:SetVertexColor(unpack(color))
        return t
    end
    local function x(skill) return math.floor((skill - 1) / (TOP_SKILL - 1) * (width - 2) + 0.5) + 1 end
    local ticks, labels = {}, {}
    for i = 1, #RANKS do
        ticks[i] = flat("OVERLAY", C.title)
        ticks[i]:SetWidth(2)
        labels[i] = UI.Text(ruler, "GameFontHighlightSmall", C.muted)
    end
    local now = flat("OVERLAY", { 1, 1, 1 })
    now:SetWidth(2)
    local frame = {}
    for i = 1, 4 do frame[i] = flat("OVERLAY", C.activeEdge) end

    -- plan: the steps; skill: the current one; selected: the step to frame.
    function ruler:Set(plan, skill, selected)
        width = math.max(10, self:GetWidth())
        wipe(steps)
        local n = 0
        for _, step in ipairs(plan) do
            if step.from and step.to and step.to > step.from then
                n = n + 1
                local piece = pieces[n] or flat("ARTWORK", C.button)
                pieces[n] = piece
                local left, right = x(step.from), x(step.to)
                piece:ClearAllPoints()
                piece:SetPoint("TOPLEFT", left, -1)
                piece:SetPoint("BOTTOMLEFT", left, 1)
                piece:SetWidth(math.max(1, right - left - 1)) -- a dark line between two steps
                piece:SetVertexColor(unpack(SEGMENT[kindOf(step)]))
                piece:Show()
                table.insert(steps, step)
            end
        end
        for i = n + 1, #pieces do pieces[i]:Hide() end
        for i, rank in ipairs(RANKS) do
            local from = i == 1 and 1 or (i - 1) * 75
            ticks[i]:ClearAllPoints()
            ticks[i]:SetPoint("TOPLEFT", x(from) - 1, 3)
            ticks[i]:SetPoint("BOTTOMLEFT", x(from) - 1, -3)
            UI.Toggle(ticks[i], i > 1)
            labels[i]:ClearAllPoints()
            labels[i]:SetPoint("TOPLEFT", ruler, "BOTTOMLEFT", x(from) + 3, -3)
            labels[i]:SetText(L[rank] .. " " .. from)
        end
        now:ClearAllPoints()
        now:SetPoint("TOPLEFT", x(math.max(1, skill)) - 1, 4)
        now:SetPoint("BOTTOMLEFT", x(math.max(1, skill)) - 1, -4)
        local framed = selected and selected.from and selected.to and selected.to > selected.from
        for _, t in ipairs(frame) do UI.Toggle(t, framed) end
        if framed then
            local left, right = x(selected.from) - 2, x(selected.to) + 1
            frame[1]:SetPoint("TOPLEFT", left, 3); frame[1]:SetPoint("TOPRIGHT", ruler, "TOPLEFT", right, 3); frame[1]:SetHeight(2)
            frame[2]:SetPoint("BOTTOMLEFT", left, -3); frame[2]:SetPoint("BOTTOMRIGHT", ruler, "BOTTOMLEFT", right, -3); frame[2]:SetHeight(2)
            frame[3]:SetPoint("TOPLEFT", left, 3); frame[3]:SetPoint("BOTTOMLEFT", left, -3); frame[3]:SetWidth(2)
            frame[4]:SetPoint("TOPLEFT", right - 2, 3); frame[4]:SetPoint("BOTTOMLEFT", right - 2, -3); frame[4]:SetWidth(2)
        end
    end

    ruler:EnableMouse(true)
    ruler:SetScript("OnMouseUp", function(self)
        local at = GetCursorPosition() / self:GetEffectiveScale() - (self:GetLeft() or 0)
        local skill = 1 + (at - 1) / math.max(1, width - 2) * (TOP_SKILL - 1)
        for _, step in ipairs(steps) do
            if skill >= step.from and skill < step.to then return onPick(step) end
        end
    end)
    ruler:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Click a piece: its step in the list"])
        GameTooltip:Show()
    end)
    ruler:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return ruler
end
