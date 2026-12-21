local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors

local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local ICON = 12
local CELL -- width of one cell: the widest amount ("999+", "+999", "+99k"), its icon and a gap

-- The places reagents come from, the nearest first. Each has the same color and icon everywhere in the window.
UI.sources = {
    { key = "bags", icon = MEDIA .. "Bags", color = C.enough, name = "Bags" },
    { key = "bank", icon = MEDIA .. "Bank", color = C.bank, name = "Bank" },
    { key = "others", icon = MEDIA .. "Others", color = C.others, name = "Others" },
    { key = "vendor", icon = MEDIA .. "Vendor", color = C.vendor, name = "To buy" },
    { key = "craft", icon = MEDIA .. "Craft", color = C.craft, name = "Crafting" },
}
local LONG = { bags = "From the bags", bank = "More with the bank", others = "More from the mail and other characters",
    vendor = "More if the rest is bought from merchants", craft = "More if reagents are crafted first" }

-- "12" for what is ready now, "+4" for what another place adds.
function UI.SourceAmount(key, amount)
    if amount == math.huge then return "999+" end
    if amount > 999 then amount = math.floor(amount / 1000) .. "k" end
    return (key == "bags" and "" or "+") .. amount
end

local function icon(parent, source)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(source.icon)
    texture:SetVertexColor(unpack(source.color))
    texture:SetWidth(ICON)
    texture:SetHeight(ICON)
    return texture
end

-- Equal cells "number, icon" at the right edge of a list row. Places that add nothing take no room.
function UI.SourceCells(row)
    local cells = {}
    for i, source in ipairs(UI.sources) do
        local cell = { icon = icon(row, source), text = UI.Text(row, nil, source.color, "RIGHT") }
        cell.text:SetPoint("RIGHT", cell.icon, "LEFT", -2, 0)
        cells[i] = cell
    end
    -- amounts: from Bags.Sources, or nil to hide all. Returns the width in use.
    function cells:Set(amounts, right)
        if not CELL then
            local widest = 0
            for _, text in ipairs({ "999+", "+999", "+99k" }) do
                self[1].text:SetText(text)
                widest = math.max(widest, self[1].text:GetStringWidth())
            end
            CELL = math.ceil(widest) + 2 + ICON + 6
        end
        local used = 0
        for i = #UI.sources, 1, -1 do
            local source, cell = UI.sources[i], self[i]
            local amount = amounts and amounts[source.key] or 0
            UI.Toggle(cell.icon, amount > 0)
            UI.Toggle(cell.text, amount > 0)
            if amount > 0 then
                cell.icon:SetPoint("RIGHT", row, "RIGHT", -right - used * CELL, 0)
                cell.text:SetText(UI.SourceAmount(source.key, amount))
                used = used + 1
            end
        end
        return used * CELL
    end
    return cells
end

-- Icons with their names in equal parts of the column.
-- Returns a function that sets the words, and with a width also spreads the marks over it again.
function UI.SourceLegend(parent, x, y, width)
    local parts, marks = {}, {}
    local function place(across)
        for i, mark in ipairs(marks) do mark:SetPoint("BOTTOMLEFT", x + (i - 1) * across / #UI.sources, y) end
    end
    for i, source in ipairs(UI.sources) do
        marks[i] = icon(parent, source)
        local text = UI.Text(parent, nil, C.muted)
        text:SetPoint("LEFT", marks[i], "RIGHT", 3, 0)
        parts[text] = source.name
    end
    place(width)
    return function(across)
        for text, name in pairs(parts) do text:SetText(L[name]) end
        if across then place(across) end
    end
end

-- Tooltip lines for a recipe: what each place adds, in words.
function UI.ShowSourcesTooltip(owner, recipe)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText((Locales.Name("recipes", recipe)))
    local amounts = PF.Game.Bags.Sources(recipe)
    for _, source in ipairs(UI.sources) do
        local amount = amounts[source.key]
        if amount > 0 then
            local r, g, b = unpack(source.color)
            GameTooltip:AddDoubleLine(L[LONG[source.key]], UI.SourceAmount(source.key, amount), r, g, b, r, g, b)
        end
    end
    if amounts.total == 0 then
        GameTooltip:AddLine(L[amounts.reserved and "Reagents are reserved by the queue" or "Not enough reagents"], unpack(C.short))
    end
    GameTooltip:Show()
end

-- The tooltip of an item, and below it who has it and when that was seen.
function UI.ShowReagentTooltip(owner, item)
    PF.Core.ShowItemTooltip(owner, item, UI.ItemName(item))
    local r, g, b = unpack(C.others)
    local goods = PF.Game.Bags.Sold(item)
    if goods then
        local price = UI.Money(goods[1])
        if goods[2] > 1 then price = price .. " / " .. goods[2] end
        local red, green, blue = unpack(C.vendor)
        GameTooltip:AddDoubleLine(L["Sold by merchants"], price, red, green, blue, 1, 1, 1)
    end
    local reserved = PF.Game.Bags.Reserved(item)
    if reserved > 0 then
        local cr, cg, cb = unpack(C.craft)
        GameTooltip:AddDoubleLine(L["Reserved by the queue"], reserved, cr, cg, cb, cr, cg, cb)
    end
    for _, holder in ipairs(PF.Game.Storage.Holders(item)) do
        local place = holder.own and L["Mail"] or holder.mail and L["%s, mail"]:format(holder.name) or holder.name
        GameTooltip:AddDoubleLine(place .. " (" .. date("%d.%m", holder.seen) .. ")", holder.amount, r, g, b, r, g, b)
    end
    GameTooltip:Show()
end
