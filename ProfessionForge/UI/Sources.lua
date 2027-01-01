local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors

local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local ICON = 12
local CELL -- width of one cell: the widest amount ("999+", "+999", "+99k"), its icon and a gap

-- The places reagents come from, the nearest first. Each has the same color and icon everywhere in the window.
UI.sources = {
    { key = "bags", icon = MEDIA .. "Bags", color = C.enough, name = "Bags",
        hint = "Ready to craft right now from your bags" },
    { key = "bank", icon = MEDIA .. "Bank", color = C.bank, name = "Bank",
        hint = "More crafts using reagents from your bank" },
    { key = "others", icon = MEDIA .. "Others", color = C.others, name = "Others",
        hint = "More crafts using mail and other characters on this account" },
    { key = "remote", icon = MEDIA .. "Account", color = C.remote, name = "Acc.",
        hint = "More crafts using characters synced from other accounts" },
    { key = "vendor", icon = MEDIA .. "Vendor", color = C.vendor, name = "Vendor",
        hint = "More crafts if you buy missing vendor goods (thread, vials, flux)" },
    { key = "craft", icon = MEDIA .. "Craft", color = C.craft, name = "From raw",
        hint = "More crafts if intermediate reagents are crafted first (cloth into bolts, ore into bars)" },
}
local LONG = {
    bags = "From the bags",
    bank = "More with the bank",
    others = "More from the mail and other characters",
    remote = "More from another account",
    vendor = "More if the rest is bought from merchants",
    craft = "More if reagents are crafted first",
}

-- "12" for what is ready now, "+4" for what another place adds.
function UI.SourceAmount(key, amount)
    if amount == math.huge then return "999+" end
    if amount > 999 then amount = math.floor(amount / 1000) .. "k" end
    return (key == "bags" and "" or "+") .. amount
end

local function icon(parent, source)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(source.icon); texture:SetVertexColor(unpack(source.color))
    texture:SetWidth(ICON); texture:SetHeight(ICON)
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

-- Icons with their names spaced with equal visual gaps across `width`. keys: optional subset of UI.sources keys.
-- Returns a function that updates the localized words and recalculates even spacing whenever the width changes.
function UI.PlaceLegend(parent, x, y, width, keys)
    local chosen = {}
    if keys then
        local wanted = {}
        for _, k in ipairs(keys) do wanted[k] = true end
        for _, s in ipairs(UI.sources) do if wanted[s.key] then table.insert(chosen, s) end end
    else
        chosen = UI.sources
    end
    local items, lastWidth = {}, width
    for i, source in ipairs(chosen) do
        local hit = CreateFrame("Frame", nil, parent)
        hit:SetHeight(16); hit:EnableMouse(true)
        local mark = icon(hit, source)
        mark:SetPoint("LEFT", 0, 0)
        local text = UI.Text(hit, nil, C.muted)
        text:SetPoint("LEFT", mark, "RIGHT", 3, 0)
        hit:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L[source.name], unpack(source.color))
            GameTooltip:AddLine(L[source.hint], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        items[i] = { hit = hit, mark = mark, text = text, name = source.name }
    end
    local function place(across)
        lastWidth = across or lastWidth
        local sum = 0
        for _, it in ipairs(items) do
            it.w = ICON + 3 + math.ceil(it.text:GetStringWidth() or 0)
            sum = sum + it.w
        end
        local gap = #items > 1 and math.max(4, (lastWidth - sum) / (#items - 1)) or 0
        local cx = x
        for _, it in ipairs(items) do
            it.hit:ClearAllPoints(); it.hit:SetWidth(it.w)
            it.hit:SetPoint("BOTTOMLEFT", math.floor(cx + 0.5), y - 2)
            cx = cx + it.w + gap
        end
    end
    for _, it in ipairs(items) do it.text:SetText(L[it.name]) end
    place(width)
    return function(across)
        for _, it in ipairs(items) do it.text:SetText(L[it.name]) end
        place(across)
    end
end

function UI.SourceLegend(parent, x, y, width) return UI.PlaceLegend(parent, x, y, width) end

local SOURCE_BY_KEY = {}
for _, s in ipairs(UI.sources) do SOURCE_BY_KEY[s.key] = s end

-- Compact single-unit money for aligned list columns (whole gold from 1g up, whole silver from 1s up).
function UI.CompactMoney(copper)
    copper = math.floor((copper or 0) + 0.5)
    if copper >= 10000 then return UI.Money(math.floor(copper / 10000 + 0.5) * 10000) end
    if copper >= 100 then return UI.Money(math.floor(copper / 100 + 0.5) * 100) end
    return UI.Money(copper)
end

-- Crisp two-unit money without copper noise from 1g up for cards and tooltip columns.
local SHORT_COINS = { { 10000, "Gold" }, { 100, "Silver" }, { 1, "Copper" } }
function UI.ShortMoney(copper)
    copper = math.max(0, math.floor((copper or 0) + 0.5))
    if copper >= 10000 then copper = math.floor(copper / 100 + 0.5) * 100 end
    local parts = {}
    for _, coin in ipairs(SHORT_COINS) do
        local n = math.floor(copper / coin[1])
        copper = copper - n * coin[1]
        if n > 0 or coin[1] == 1 and #parts == 0 then
            table.insert(parts, n .. "|TInterface\\MoneyFrame\\UI-" .. coin[2] .. "Icon:0:0:1:0|t")
        end
    end
    return table.concat(parts, "  ")
end

-- Fixed-column legend stock cells (green Bag, blue Bank, violet Others + ready checkmark) for Levelling alternatives.
-- Keeps every price coin, checkmark and stock icon stacked straight vertically with zero horizontal wobble.
function UI.AltStockCells(row)
    local cells = {}
    local check = row:CreateTexture(nil, "ARTWORK")
    check:SetTexture(UI.CHECK)
    check:SetWidth(12)
    check:SetHeight(12)
    check:SetPoint("RIGHT", row, "RIGHT", -58, 0)
    local slots = {}
    for _, key in ipairs({ "remote", "others", "bank", "bags" }) do
        local src = SOURCE_BY_KEY[key]
        local ic = icon(row, src)
        local tx = UI.Text(row, nil, src.color, "RIGHT")
        tx:SetPoint("RIGHT", ic, "LEFT", -2, 0)
        slots[key] = { icon = ic, text = tx }
    end
    function cells:Hide()
        check:Hide()
        for _, s in pairs(slots) do s.icon:Hide(); s.text:Hide() end
    end
    function cells:Set(stock, crafts)
        UI.Toggle(check, (stock and (stock.near or 0) or 0) >= (crafts or 1))
        local used = 0
        for _, key in ipairs({ "remote", "others", "bank", "bags" }) do
            local s, n = slots[key], stock and stock[key] or 0
            UI.Toggle(s.icon, n > 0)
            UI.Toggle(s.text, n > 0)
            if n > 0 then
                s.icon:ClearAllPoints()
                s.icon:SetPoint("RIGHT", row, "RIGHT", -(78 + used * 42), 0)
                s.text:SetText(n)
                used = used + 1
            end
        end
        return used > 0 and (78 + used * 42) or 74
    end
    cells:Hide()
    return cells
end

local OFFER_W, RATIO_W, SHORT_W, CHECK_W, BADGE_STEP = 62, 54, 34, 16, 40

local function formatBadge(n)
    if n > 999 then return math.floor(n / 1000) .. "k" end
    return tostring(n)
end

-- Unified icon-based material readiness cells on fixed tabular right-side columns (Plan checklist, Shopping, Queue, Specs).
-- Every ratio, ready checkmark, merchant price and source icon aligns vertically across rows without horizontal shifts.
function UI.MaterialCells(row)
    local cells = {}
    local offer = UI.Text(row, nil, C.text, "RIGHT")
    local ratio = UI.Text(row, nil, C.text, "RIGHT")
    local check = row:CreateTexture(nil, "ARTWORK")
    check:SetTexture(UI.CHECK)
    check:SetWidth(13)
    check:SetHeight(13)

    local badges = {}
    for _, key in ipairs({ "craft", "vendor", "remote", "others", "bank", "bags" }) do
        local src = SOURCE_BY_KEY[key]
        local ic = icon(row, src)
        local tx = UI.Text(row, nil, src.color, "RIGHT")
        tx:SetPoint("RIGHT", ic, "LEFT", -2, 0)
        badges[key] = { icon = ic, text = tx }
    end

    local function placeRight(widget, x)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -x, 0)
    end

    function cells:Set(info, rightPad, hasOfferCol)
        local x = rightPad or 6
        if not info then
            offer:Hide(); ratio:Hide(); check:Hide()
            for _, b in pairs(badges) do b.icon:Hide(); b.text:Hide() end
            return x
        end

        -- 1. Optional live merchant offer price (fixed column when any merchant offer is shown).
        if info.offerCost and info.offerCost > 0 then
            offer:SetText(UI.CompactMoney(info.offerCost))
            offer:Show()
            placeRight(offer, x)
            x = x + OFFER_W
        else
            offer:Hide()
            if hasOfferCol then x = x + OFFER_W end
        end

        -- 2. Main readiness / shortage indicator on a fixed column so source icons stay vertically aligned.
        local need, missing, have = info.need, info.missing or 0, info.have or 0
        if need then
            local ready = info.ready or have >= need
            ratio:SetText(have .. " / " .. need)
            ratio:SetTextColor(unpack(ready and C.enough or have > 0 and C.text or C.short))
            ratio:Show()
            placeRight(ratio, x)
            UI.Toggle(check, ready)
            if ready then placeRight(check, x + RATIO_W + 2) end
            x = x + RATIO_W + CHECK_W + 4
        elseif info.isAlt then
            check:Hide()
            ratio:SetText(tostring(have))
            ratio:SetTextColor(unpack(have > 0 and C.text or C.muted))
            ratio:Show()
            placeRight(ratio, x)
            x = x + RATIO_W + CHECK_W + 4
        else
            check:Hide()
            UI.Toggle(ratio, missing > 0 and not info.sold)
            if missing > 0 and not info.sold then
                ratio:SetText("-" .. missing)
                ratio:SetTextColor(unpack(C.short))
                placeRight(ratio, x)
            end
            x = x + SHORT_W + 4
        end

        -- 3. Unified source icons in legend order (left-to-right: Bags, Bank, Others, Acc., Vendor, From raw).
        -- Checklist/spec rows (`need` or `isAlt`) show every owned source including Bags and Bank; shortage rows show what to fetch.
        local allSources = (need ~= nil or info.isAlt)
        local vendorNeed = need and math.max(0, need - have) or missing
        local show = {
            craft = (info.conv or 0) > 0 and info.conv or 0,
            vendor = (not info.isAlt and info.sold and vendorNeed > 0) and vendorNeed or 0,
            remote = allSources and (info.remote or 0)
                or ((missing > 0 and (info.remote or 0) > 0) and math.min(info.remote, missing) or 0),
            others = allSources and (info.others or 0)
                or ((missing > 0 and (info.others or 0) > 0) and math.min(info.others, missing) or 0),
            bank = allSources and (info.bank or info.take or 0) or ((info.take or 0) > 0 and info.take or 0),
            bags = allSources and (info.bags or 0) or 0,
        }
        local usedBadges = 0
        for _, key in ipairs({ "craft", "vendor", "remote", "others", "bank", "bags" }) do
            local b, n = badges[key], show[key] or 0
            UI.Toggle(b.icon, n > 0)
            UI.Toggle(b.text, n > 0)
            if n > 0 then
                placeRight(b.icon, x + usedBadges * BADGE_STEP)
                b.text:SetText(formatBadge(n))
                usedBadges = usedBadges + 1
            end
        end
        return x + usedBadges * BADGE_STEP
    end
    return cells
end

local function joinNames(list, resolve, limit)
    local out = {}
    for i = 1, math.min(#list, limit or 2) do table.insert(out, resolve(list[i])) end
    if #list > (limit or 2) then table.insert(out, L["and %d more"]:format(#list - (limit or 2))) end
    return table.concat(out, ", ")
end

function UI.FormatPlaces(places, colored)
    local out = {}
    for _, key in ipairs(places or {}) do
        local src = SOURCE_BY_KEY[key]
        if src then
            local name = L[src.name]
            table.insert(out, colored and UI.Paint(name, src.color) or name)
        end
    end
    return table.concat(out, ", ")
end

local function hasAnyPlace(places, a, b)
    for _, key in ipairs(places or {}) do
        if key == a or key == b then return true end
    end
    return false
end

-- Human-readable summary lines for `Bags.Breakdown(recipe)` sub-crafts and bag/alt conversions.
function UI.DescribeCraftSteps(detail)
    if not detail then return {} end
    local lines, joins, splits = {}, {}, {}
    local itemName = function(id) return UI.ItemName(id) end
    if #detail.craftRecipes > 0 then
        table.insert(lines, L["Craft first: %s"]:format(joinNames(detail.craftRecipes, function(id) return Locales.Name("recipes", id) end, 2)))
    end
    for _, c in ipairs(detail.conversions or {}) do
        if c.kind == "join" then table.insert(joins, c.src)
        elseif c.kind == "split" then table.insert(splits, c.src)
        elseif c.kind == "prof" then
            local profName = Locales.Name("professions", c.line)
            table.insert(lines, L["Convert (%s): %s"]:format(c.whoOwn and profName or (c.who .. ", " .. profName), Locales.Name("recipes", c.recipe)))
        end
    end
    if #joins > 0 then table.insert(lines, L["Combine in bags: %s"]:format(joinNames(joins, itemName, 2))) end
    if #splits > 0 then table.insert(lines, L["Split in bags: %s"]:format(joinNames(splits, itemName, 2))) end
    return lines
end

local activeRecipeTip
local function sameRecipeOwner(owner, recipe)
    local v = owner.value
    if type(v) == "number" then return v == recipe end
    if type(v) == "table" and v.recipe then return v.recipe == recipe end
    return true
end
PF.Core.On("ITEM_CACHED", function(id)
    if activeRecipeTip and activeRecipeTip.product == id and GameTooltip:IsShown()
        and GameTooltip:GetOwner() == activeRecipeTip.owner and sameRecipeOwner(activeRecipeTip.owner, activeRecipeTip.recipe) then
        UI.ShowSourcesTooltip(activeRecipeTip.owner, activeRecipeTip.recipe)
    end
end)

-- Tooltip for a recipe row: full crafted item/enchant card first, then ProfessionForge craft sources below.
function UI.ShowSourcesTooltip(owner, recipe)
    local Recipes = PF.Engine.Recipes
    local product = not Recipes.IsEnchant(recipe) and Recipes.Product(recipe) or nil
    activeRecipeTip = { owner = owner, recipe = recipe, product = product }
    if product then
        UI._inReagentTooltip = true
        PF.Core.ShowItemTooltip(owner, product, UI.ItemName(product))
        UI._inReagentTooltip = false
    else
        PF.Core.ShowRecipeTooltip(owner, recipe)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("ProfessionForge", unpack(C.title))
    local amounts = PF.Game.Bags.Sources(recipe)
    local detail = (amounts.vendor > 0 or amounts.craft > 0) and PF.Game.Bags.Breakdown(recipe) or nil
    for _, source in ipairs(UI.sources) do
        local amount = amounts[source.key]
        if amount > 0 then
            local r, g, b = unpack(source.color)
            if source.key == "vendor" and detail and #detail.buy > 0 then
                local buyText = joinNames(detail.buy, function(id) return UI.ItemName(id) end, 2)
                GameTooltip:AddDoubleLine(L["Buy at vendor: %s"]:format(buyText), UI.SourceAmount("vendor", amount), r, g, b, r, g, b)
                if #detail.vendorPlaces > 0 then
                    GameTooltip:AddLine("  " .. L["Other reagents in: %s"]:format(UI.FormatPlaces(detail.vendorPlaces, true)), 0.8, 0.8, 0.8, true)
                end
            elseif source.key == "craft" and detail then
                local steps = UI.DescribeCraftSteps(detail)
                if #steps > 0 then
                    GameTooltip:AddDoubleLine(steps[1], UI.SourceAmount("craft", amount), r, g, b, r, g, b)
                    for i = 2, math.min(#steps, 3) do GameTooltip:AddLine(steps[i], r, g, b, true) end
                else
                    GameTooltip:AddDoubleLine(L[LONG.craft], UI.SourceAmount("craft", amount), r, g, b, r, g, b)
                end
                if #detail.craftPlaces > 0 then
                    GameTooltip:AddLine("  " .. L["Raw materials in: %s"]:format(UI.FormatPlaces(detail.craftPlaces, true)), 0.8, 0.8, 0.8, true)
                end
            else
                GameTooltip:AddDoubleLine(L[LONG[source.key]], UI.SourceAmount(source.key, amount), r, g, b, r, g, b)
            end
        end
    end
    local showHolders = amounts.others > 0 or amounts.remote > 0
        or (detail and (hasAnyPlace(detail.vendorPlaces, "others", "remote") or hasAnyPlace(detail.craftPlaces, "others", "remote")))
    if showHolders and UI.RecipeHolderLines then
        for _, entry in ipairs(UI.RecipeHolderLines(recipe, 4, detail and detail.rawItems)) do
            local r, g, b = unpack(entry.remote and C.remote or C.others)
            GameTooltip:AddLine(entry.text, r, g, b, true)
        end
    end
    if amounts.total == 0 then
        GameTooltip:AddLine(L[amounts.reserved and "Reagents are reserved for crafting" or "Not enough reagents"], unpack(C.short))
    end
    if product and PF.Game.Prices and PF.Game.Prices.DisenchantValue then
        local deNet, _, deGuessed, deBreak, deSkill = PF.Game.Prices.DisenchantValue(product)
        if deNet and deNet > 0 then
            local mats = {}
            for i = 1, math.min(#(deBreak or {}), 2) do table.insert(mats, UI.ItemName(deBreak[i].item)) end
            local mark = deGuessed and "~" or ""
            local left = L["Disenchant (%d)"]:format(deSkill or 1)
                .. (#mats > 0 and (": " .. table.concat(mats, ", ")) or "")
            local r, g, b = unpack(deGuessed and C.muted or C.bank)
            GameTooltip:AddDoubleLine(left, mark .. UI.ShortMoney(deNet), r, g, b, r, g, b)
        end
    end
    GameTooltip:Show()
end
