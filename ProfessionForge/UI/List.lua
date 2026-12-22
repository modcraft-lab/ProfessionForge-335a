local _, PF = ...
local UI = PF.UI

local ROW = 24
local FLAT = "Interface\\Buttons\\WHITE8X8"

-- A list that creates only the visible rows and reuses them while scrolling.
-- create(row) adds the row's regions once; fill(row, value) shows one value; onClick(value) reacts to a click.
function UI.List(parent, create, fill, onClick)
    local list = CreateFrame("Frame", nil, parent)
    list.rows, list.values, list.offset = {}, {}, 0

    local bar = CreateFrame("Slider", nil, list)
    bar:SetPoint("TOPRIGHT", 0, -2)
    bar:SetPoint("BOTTOMRIGHT", 0, 2)
    bar:SetWidth(8)
    bar:SetOrientation("VERTICAL")
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:SetThumbTexture(FLAT)
    bar:GetThumbTexture():SetVertexColor(unpack(UI.colors.buttonEdge))
    bar:GetThumbTexture():SetWidth(6)
    bar:GetThumbTexture():SetHeight(40)

    local function visible() return math.max(0, math.floor(list:GetHeight() / ROW)) end

    local function newRow(i)
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row.mark = row:CreateTexture(nil, "BACKGROUND")
        row.mark:SetTexture(FLAT)
        row.mark:SetAllPoints()
        row:SetHighlightTexture(FLAT)
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row:SetScript("OnClick", function(self) onClick(self.value) end)
        create(row)
        return row
    end

    function list:Draw()
        local shown = visible()
        for i = 1, shown do
            local row = self.rows[i] or newRow(i)
            self.rows[i] = row
            row.value = self.values[i + self.offset]
            UI.Toggle(row, row.value ~= nil)
            row:SetPoint("TOPRIGHT", bar:IsShown() and -12 or 0, -(i - 1) * ROW) -- full width without the scroll bar
            if row.value ~= nil then
                row.mark:SetVertexColor(1, 0.75, 0.25, row.value == self.selected and 0.18 or ((i + self.offset) % 2) * 0.03)
                fill(row, row.value)
            end
        end
        for i = shown + 1, #self.rows do self.rows[i]:Hide() end
    end

    bar:SetScript("OnValueChanged", function(_, value)
        local offset = math.floor(value + 0.5)
        if offset == list.offset then return end
        list.offset = offset
        list:Draw()
    end)

    -- keep = true leaves the scroll position as it is.
    function list:SetValues(values, keep)
        self.values = values
        local last = math.max(0, #values - visible())
        local offset = keep and math.min(self.offset, last) or 0
        bar:SetMinMaxValues(0, last) -- may move the bar and change self.offset
        bar:SetValue(offset)
        self.offset = offset
        self.scrollable = last > 0
        UI.Toggle(bar, self.scrollable)
        self:Draw()
    end

    -- Scrolls so that the value is in sight.
    function list:Reveal(value)
        for i, v in ipairs(self.values) do
            if v == value then
                local shown = visible()
                if i <= self.offset or i > self.offset + shown then bar:SetValue(math.max(0, i - math.floor(shown / 2))) end
                return
            end
        end
    end

    -- The height is unknown until the client lays the frame out.
    list:SetScript("OnSizeChanged", function() list:SetValues(list.values, true) end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * 3) end)
    return list
end
