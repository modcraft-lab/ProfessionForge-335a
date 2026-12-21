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

-- Icons with their names in equal parts of a container. keys: optional subset of UI.sources keys.
-- Returns a function that sets the words, and with a width also spreads the marks over it again.
function UI.PlaceLegend(parent, x, y, width, keys)
    local chosen = {}
    if keys then
        local wanted = {}
        for _, k in ipairs(keys) do wanted[k] = true end
        for _, s in ipairs(UI.sources) do if wanted[s.key] then table.insert(chosen, s) end end
    else
        chosen = UI.sources
    end
    local parts, marks = {}, {}
    local function place(across)
        for i, mark in ipairs(marks) do mark:SetPoint("BOTTOMLEFT", x + (i - 1) * across / #chosen, y) end
    end
    for i, source in ipairs(chosen) do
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

function UI.SourceLegend(parent, x, y, width)
    return UI.PlaceLegend(parent, x, y, width)
end

local SOURCE_BY_KEY = {}
for _, s in ipairs(UI.sources) do SOURCE_BY_KEY[s.key] = s end

-- Unified icon-based material readiness cells on the right side of a row (Plan checklist, Shopping, Queue, Specs).
-- Replaces prose like "in bank: 2  others: 4  merchant: 44" with the same colored icons used in the recipe list.
-- info = { need, have, bags, bank, others, take, missing, sold, ready, offerCost }
-- Returns total width used on the right so the caller can anchor row.name without ever colliding.
function UI.MaterialCells(row)
    local cells = {}
    local offer = UI.Text(row, nil, C.text, "RIGHT")
    local ratio = UI.Text(row, nil, C.text, "RIGHT")
    local check = row:CreateTexture(nil, "ARTWORK")
    check:SetTexture(UI.CHECK)
    check:SetWidth(13)
    check:SetHeight(13)

    local badges = {}
    for _, key in ipairs({ "vendor", "others", "bank" }) do
        local src = SOURCE_BY_KEY[key]
        badges[key] = {
            icon = icon(row, src),
            text = UI.Text(row, nil, src.color, "RIGHT"),
        }
    end

    local function placeRight(widget, x)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -x, 0)
    end

    function cells:Set(info, rightPad)
        local x = rightPad or 6
        if not info then
            offer:Hide(); ratio:Hide(); check:Hide()
            for _, b in pairs(badges) do b.icon:Hide(); b.text:Hide() end
            return x
        end

        -- 1. Optional live merchant offer price (at an open merchant).
        if info.offerCost and info.offerCost > 0 then
            offer:SetText(UI.Money(info.offerCost))
            offer:Show()
            placeRight(offer, x)
            x = x + math.ceil(offer:GetStringWidth()) + 8
        else
            offer:Hide()
        end

        -- 2. Main readiness / shortage indicator: "have / need" when need is known, else "-missing" or vendor badge.
        local need = info.need
        local missing = info.missing or 0
        if need then
            local have = info.have or 0
            local ready = info.ready or have >= need
            ratio:SetText(have .. " / " .. need)
            ratio:SetTextColor(unpack(ready and C.enough or have > 0 and C.text or C.short))
            ratio:Show()
            placeRight(ratio, x)
            x = x + math.ceil(ratio:GetStringWidth()) + 4
            if ready then
                check:Show()
                placeRight(check, x)
                x = x + 15
            else
                check:Hide()
            end
            x = x + 4
        else
            check:Hide()
            if missing > 0 and not info.sold then
                ratio:SetText("-" .. missing)
                ratio:SetTextColor(unpack(C.short))
                ratio:Show()
                placeRight(ratio, x)
                x = x + math.ceil(ratio:GetStringWidth()) + 8
            else
                ratio:Hide()
            end
        end

        -- 3. Unified source icons (only when relevant): yellow Vendor coin, violet Others, blue Bank.
        local show = {
            vendor = (missing > 0 and info.sold) and missing or 0,
            others = (not info.ready and (info.others or 0) > 0) and (missing > 0 and math.min(info.others, missing) or info.others) or 0,
            bank = (info.take or 0) > 0 and info.take or 0,
        }
        for _, key in ipairs({ "vendor", "others", "bank" }) do
            local b, n = badges[key], show[key]
            if n and n > 0 then
                b.icon:Show()
                b.text:Show()
                placeRight(b.icon, x)
                x = x + ICON + 2
                b.text:SetText(n)
                placeRight(b.text, x)
                x = x + math.ceil(b.text:GetStringWidth()) + 8
            else
                b.icon:Hide()
                b.text:Hide()
            end
        end
        return x
    end
    return cells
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
