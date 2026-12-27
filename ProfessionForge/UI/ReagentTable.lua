local _, PF = ...
local UI, L, Recipes, Bags = PF.UI, PF.L, PF.Engine.Recipes, PF.Game.Bags
local C, G = UI.colors, UI.grid

local MAX_REAGENTS = 8
local CELL, ROW = 40, 30
local PLACES = { UI.sources[1], UI.sources[2], UI.sources[3], UI.sources[4] }

-- Even columns: the reagent, how many are needed, and how many are in the bags, in the bank and elsewhere.
-- onOpen(recipe) is called when a reagent with its own recipe is clicked.
function UI.ReagentTable(parent, onOpen)
    local grid = CreateFrame("Frame", nil, parent)
    grid:SetWidth(G.inner)
    local nameWidth = G.inner - CELL * (#PLACES + 1)

    local function cells(owner, font)
        local out = {}
        for i = 0, #PLACES do
            out[i] = UI.Text(owner, font, C.muted, "CENTER")
            out[i]:SetWidth(CELL)
            out[i]:SetPoint("LEFT", nameWidth + i * CELL, 0)
        end
        return out
    end
    local function line(kind, y)
        local frame = CreateFrame(kind, nil, grid)
        frame:SetWidth(G.inner)
        frame:SetHeight(ROW)
        frame:SetPoint("TOPLEFT", 0, y)
        local rule = frame:CreateTexture(nil, "BACKGROUND")
        rule:SetTexture("Interface\\Buttons\\WHITE8X8")
        rule:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.5)
        rule:SetPoint("BOTTOMLEFT", 0, 0)
        rule:SetPoint("BOTTOMRIGHT", 0, 0)
        rule:SetHeight(1)
        return frame
    end

    local head, foot = line("Frame", 0), line("Frame", 0)
    head.name, foot.name = UI.Text(head, "GameFontNormalSmall", C.title), UI.Text(foot, "GameFontNormalSmall", C.title)
    head.name:SetPoint("LEFT", 4, 0)
    foot.name:SetPoint("LEFT", 4, 0)
    head.cells, foot.cells = cells(head), cells(foot)

    local rows = {}
    for i = 1, MAX_REAGENTS do
        local row = line("Button", -i * ROW)
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(22)
        row.icon:SetHeight(22)
        row.icon:SetPoint("LEFT", 2, 0)
        row.name = UI.Lines(row, nameWidth - 34) -- a long name takes two lines; a set height would cut it instead
        row.name:SetSpacing(0)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.cells = cells(row)
        row:SetScript("OnEnter", function(self) UI.ShowReagentTooltip(self, self.item) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            if UI.LinkItem(self.item) then return end
            local maker = Recipes.Maker(self.item, PF.Game.TradeSkill.Knows, true) or Recipes.Maker(self.item)
            if maker then onOpen(maker) end
        end)
        rows[i] = row
    end

    -- amounts: from Bags.Sources(recipe). Returns whether any reagent has a recipe.
    function grid:Set(recipe, times, amounts)
        head.name:SetText(L["Reagents for %d"]:format(times))
        head.cells[0]:SetText(L["Needed"])
        head.cells[0]:SetTextColor(unpack(C.title))
        foot.name:SetText(L["Enough for"])
        for i, place in ipairs(PLACES) do
            local amount = amounts[place.key]
            head.cells[i]:SetText(L[place.name])
            head.cells[i]:SetTextColor(unpack(place.color))
            foot.cells[i]:SetText((i == 1 or amount > 0) and UI.SourceAmount(place.key, amount) or "-")
            foot.cells[i]:SetTextColor(unpack(amount > 0 and place.color or C.muted))
        end

        local used, makeable = 0, false
        for item, need in Recipes.Reagents(recipe) do
            used = used + 1
            local row, have, sum = rows[used], Bags.Amounts(item), 0
            local color -- of the needed amount: the nearest place that completes it
            for i, place in ipairs(PLACES) do
                local amount = have[place.key]
                sum = sum + amount
                if not color and sum >= need * times then color = place.color end
                row.cells[i]:SetText(amount > 0 and amount or "-")
                row.cells[i]:SetTextColor(unpack(amount > 0 and place.color or C.muted))
            end
            local convTotal = 0
            if not color and not Bags.Sold(item) then
                local conv = Bags.ConvertibleStock(item, false)
                convTotal = conv.total
                if sum + convTotal >= need * times then color = C.craft end
            end
            color = color or Bags.Sold(item) and C.vendor or C.short
            row.item = item
            UI.SetIcon(row.icon, PF.Data.items[item][1])
            local name = UI.ItemName(item)
            if convTotal > 0 then name = name .. UI.Paint(" (~" .. convTotal .. ")", C.craft) end
            row.name:SetText(name)
            row.cells[0]:SetText(need * times)
            row.cells[0]:SetTextColor(unpack(color))
            makeable = makeable or Recipes.Maker(item) ~= nil
            row:Show()
        end
        for i = used + 1, MAX_REAGENTS do rows[i]:Hide() end
        foot:SetPoint("TOPLEFT", 0, -(used + 1) * ROW)
        self:SetHeight((used + 2) * ROW)
        return makeable
    end
    return grid
end
