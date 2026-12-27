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
    { key = "remote", icon = MEDIA .. "Account", color = C.remote, name = "Acc." },
    { key = "vendor", icon = MEDIA .. "Vendor", color = C.vendor, name = "Vendor" },
    { key = "craft", icon = MEDIA .. "Craft", color = C.craft, name = "From raw" },
}
local LONG = {
    bags = "From the bags",
    bank = "More with the bank",
    others = "More from the mail and other characters",
    remote = "More from another account",
    vendor = "More if the rest is bought from merchants",
    craft = "More if reagents are crafted first",
}
local LEGEND_HINT = {
    bags = "Ready to craft right now from your bags",
    bank = "More crafts using reagents from your bank",
    others = "More crafts using mail and other characters on this account",
    remote = "More crafts using characters synced from other accounts",
    vendor = "More crafts if you buy missing vendor goods (thread, vials, flux)",
    craft = "More crafts if intermediate reagents are crafted first (cloth into bolts, ore into bars)",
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
            GameTooltip:AddLine(L[LEGEND_HINT[source.key]], 1, 1, 1, true)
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

-- Crisp two-unit money without copper noise from 1g up, with single-space coin separation for cards and tooltip columns.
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
    return table.concat(parts, " ")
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

local OFFER_W, RATIO_W, SHORT_W, CHECK_W, BADGE_STEP = 62, 54, 34, 16, 44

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
    for _, key in ipairs({ "vendor", "remote", "others", "bank", "bags" }) do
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

        -- 3. Unified source icons in fixed tabular slots: Vendor coin, other Account, same-account Others, Bank (+ Bags on alt rows).
        local show = {
            vendor = (not info.isAlt and missing > 0 and info.sold) and missing or 0,
            remote = ((info.isAlt or missing > 0) and (info.remote or 0) > 0)
                and (not info.isAlt and math.min(info.remote, missing) or info.remote) or 0,
            others = ((info.isAlt or missing > 0) and (info.others or 0) > 0)
                and (not info.isAlt and math.min(info.others, missing) or info.others) or 0,
            bank = (info.take or 0) > 0 and info.take or 0,
            bags = (info.isAlt and (info.bags or 0) > 0) and info.bags or 0,
        }
        local usedBadges = 0
        for _, key in ipairs({ "vendor", "remote", "others", "bank", "bags" }) do
            local b, n = badges[key], show[key] or 0
            UI.Toggle(b.icon, n > 0)
            UI.Toggle(b.text, n > 0)
            if n > 0 then
                placeRight(b.icon, x + usedBadges * BADGE_STEP)
                b.text:SetText(n)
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

-- Tooltip lines for a recipe: what each place adds, plus concrete vendor items, sub-crafts, conversions and storage places.
function UI.ShowSourcesTooltip(owner, recipe)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText((Locales.Name("recipes", recipe)))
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
    GameTooltip:Show()
end

local function zoneListText(zones, side)
    local names = {}
    for _, place in ipairs(PF.Engine.Gather.ZonesForSide(zones, side, 3)) do table.insert(names, (Locales.Name("places", place))) end
    return table.concat(names, ", ")
end

local function formatYield(v) return (string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end

local function addPriceRow(head, left, unitCost, itemPrice)
    head()
    if unitCost and unitCost > 0 then
        if itemPrice and itemPrice > 0 and unitCost < itemPrice then
            local right = UI.Paint(UI.ShortMoney(unitCost), C.enough)
                .. "  " .. UI.Paint("(" .. L["AH %s"]:format(UI.ShortMoney(itemPrice)) .. ")", C.muted)
            GameTooltip:AddDoubleLine(left, right, C.enough[1], C.enough[2], C.enough[3], 1, 1, 1)
            return
        end
        GameTooltip:AddDoubleLine(left, "~" .. UI.ShortMoney(unitCost), C.title[1], C.title[2], C.title[3], C.text[1], C.text[2], C.text[3])
        return
    end
    GameTooltip:AddLine(left, C.title[1], C.title[2], C.title[3], true)
end

local function addWhereLine(src, amounts)
    local where = {}
    if amounts.bags > 0 and amounts.bank > 0 then
        table.insert(where, L["You: %s, %s"]:format(
            UI.Paint(L["%d in bags"]:format(amounts.bags), C.enough),
            UI.Paint(L["%d in bank"]:format(amounts.bank), C.bank)))
    elseif amounts.bags > 0 then
        table.insert(where, UI.Paint(L["Your bags: %d"]:format(amounts.bags), C.enough))
    elseif amounts.bank > 0 then
        table.insert(where, UI.Paint(L["Your bank: %d"]:format(amounts.bank), C.bank))
    end
    for _, h in ipairs(PF.Game.Storage.Holders(src)) do
        if #where >= 4 then break end
        local text = h.own and L["Your mail: %d"]:format(h.amount)
            or ((h.mail and L["%s, mail"]:format(h.name) or h.name) .. ": " .. h.amount)
        table.insert(where, UI.Paint(text, h.remote and C.remote or C.others))
    end
    if #where > 0 then GameTooltip:AddLine("  " .. table.concat(where, "  |cff8c8c8c·|r  "), 0.8, 0.8, 0.8, true) end
end

local function addGatherTooltipLines(item, shownSrc, hasAltConv, head)
    local Gather, Storage, Prices = PF.Engine.Gather, PF.Game.Storage, PF.Game.Prices
    local side, itemPrice = PF.Game.Character.Side(), Prices.Auction(item)
    local g = Gather.Info(item)
    if g then
        local gr, gg, gb = unpack(C.enough)
        if g.herb or g.mine then
            local node, prof = g.herb or g.mine, g.herb and 182 or 186
            head(); GameTooltip:AddLine(L["%s (%d): %s — %s"]:format(Locales.Name("professions", prof), node.skill, Locales.Name("objects", node.obj), zoneListText(node.zones, side)), gr, gg, gb, true)
        elseif g.skin then
            head(); GameTooltip:AddLine(L["%s (lvl %d-%d): %s"]:format(Locales.Name("professions", 393), g.skin.min, g.skin.max, zoneListText(g.skin.zones, side)), gr, gg, gb, true)
        elseif g.fish then
            head(); GameTooltip:AddLine(L["%s (%d): %s"]:format(Locales.Name("professions", 356), g.fish.skill, zoneListText(g.fish.zones, side)), gr, gg, gb, true)
        end
        local best = (g.mill or g.prosp) and Gather.BestProcess(g.mill or g.prosp, Prices.Auction)
        if best then
            local act = g.mill and L["Milling"] or L["Prospecting"]
            addPriceRow(head, L["%s: %s x5 (~%s)"]:format(act, UI.ItemName(best.src), formatYield(best.yield)), best.unitCost, itemPrice)
        end
        for _, sh in ipairs(g.shatter or {}) do
            addPriceRow(head, L["%s: %s (~%s)"]:format(Locales.Name("recipes", sh[3]), UI.ItemName(sh[1]), formatYield(sh[2])), Prices.Auction(sh[1]), nil)
        end
        local bestSwap, bestCost
        for _, sw in ipairs(g.swap or {}) do
            local sp = Prices.Auction(sw[1])
            local cost = sp and sp > 0 and (sp * sw[2]) or nil
            if cost and (not bestCost or cost < bestCost) then bestSwap, bestCost = sw, cost end
        end
        if bestSwap and bestCost and (not itemPrice or bestCost < itemPrice) then
            local placeTag = bestSwap[3] and (" (" .. Locales.Name("places", bestSwap[3]) .. ")") or ""
            addPriceRow(head, L["Exchange%s: %s x%d"]:format(placeTag, UI.ItemName(bestSwap[1]), bestSwap[2]), bestCost, itemPrice)
        end
    end

    for _, c in ipairs(Gather.BagConversions(item)) do
        if not (shownSrc and shownSrc[c[1]]) then
            local sp = Prices.Auction(c[1])
            local unit = sp and sp > 0 and math.floor(sp * c[2] / c[3] + 0.5) or nil
            if unit and itemPrice and unit <= itemPrice * 0.97 and itemPrice - unit >= 1000 then
                local label = c[2] > c[3] and L["Combine: %s x%d"]:format(UI.ItemName(c[1]), c[2])
                    or L["Split: %s (/%d)"]:format(UI.ItemName(c[1]), c[3])
                addPriceRow(head, label, unit, itemPrice)
            end
        end
    end

    -- Level 3 cross-account alt hints: who across all synced accounts can gather or craft this item.
    local gLine, gSkill = Gather.PrimarySkill(item)
    if gLine then
        local can = Storage.WhoHasProfession(gLine, gSkill)
        if #can > 0 then
            local parts = {}
            for i = 1, math.min(#can, 3) do table.insert(parts, can[i].name .. " " .. can[i].skill) end
            head()
            GameTooltip:AddDoubleLine(L["Can gather (%s)"]:format(Locales.Name("professions", gLine)), table.concat(parts, ", "),
                C.others[1], C.others[2], C.others[3], C.others[1], C.others[2], C.others[3])
        end
    elseif not hasAltConv then
        local Recipes = PF.Engine.Recipes
        local ownKnows = Recipes.Maker(item, function(id) return PF.Game.TradeSkill.Knows(id) and not Recipes.Cooldown(id) end, true)
        local maker = not ownKnows and (Recipes.Maker(item, function(id) return not Recipes.Cooldown(id) end, true) or Recipes.Maker(item))
        if maker and not PF.Game.TradeSkill.Knows(maker) then
            local cLine = Recipes.Profession(maker)
            local reqSkill = PF.Engine.Sources.MinSkill(maker) or math.max(1, (Recipes.Thresholds(maker)) - 25)
            local alts = {}
            for _, who in ipairs(Storage.WhoHasProfession(cLine, reqSkill)) do
                if not who.own and #alts < 3 then table.insert(alts, who.name .. " " .. who.skill) end
            end
            if #alts > 0 then
                local cd, profName = Recipes.Cooldown(maker), Locales.Name("professions", cLine)
                local left = (cd and cd >= 3600)
                    and L["Can craft (%s, CD %dh)"]:format(profName, math.floor(cd / 3600 + 0.5))
                    or L["Can craft (%s)"]:format(profName)
                head()
                GameTooltip:AddDoubleLine(left, table.concat(alts, ", "), C.craft[1], C.craft[2], C.craft[3], C.craft[1], C.craft[2], C.craft[3])
            end
        end
    end
end

-- The tooltip of an item, and below it a clean two-column ProfessionForge summary of holders, conversions and hints.
function UI.ShowReagentTooltip(owner, item, extra)
    UI._inReagentTooltip = true
    PF.Core.ShowItemTooltip(owner, item, UI.ItemName(item))
    UI._inReagentTooltip = false
    local headed = false
    local function head()
        if headed then return end
        headed = true
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("ProfessionForge", unpack(C.title))
    end
    local goods = PF.Game.Bags.Sold(item)
    if goods then
        local price = UI.Money(goods[1]) .. (goods[2] > 1 and (" / " .. goods[2]) or "")
        head(); GameTooltip:AddDoubleLine(L["Sold by merchants"], price, C.vendor[1], C.vendor[2], C.vendor[3], 1, 1, 1)
    end
    local reserved = PF.Game.Bags.Reserved(item)
    if reserved > 0 then
        head(); GameTooltip:AddDoubleLine(L["Reserved for crafting"], reserved, C.craft[1], C.craft[2], C.craft[3], C.craft[1], C.craft[2], C.craft[3])
    end
    for _, holder in ipairs(PF.Game.Storage.Holders(item)) do
        local place = holder.own and L["Mail"] or holder.mail and L["%s, mail"]:format(holder.name) or holder.name
        local hr, hg, hb = unpack(holder.remote and C.remote or C.others)
        head(); GameTooltip:AddDoubleLine(place .. " (" .. date("%d.%m", holder.seen) .. ")", holder.amount, hr, hg, hb, hr, hg, hb)
    end
    local conv = PF.Game.Bags.ConvertibleStock(item, extra ~= nil)
    local shownSrc, hasAltConv = {}, false
    for _, e in ipairs(conv.entries) do
        if e.yield > 0 then
            shownSrc[e.src] = true
            local col = (e.kind == "join" or e.kind == "split") and ((e.amounts.bags + e.amounts.bank >= e.need) and C.enough or C.craft) or C.craft
            local left
            if e.kind == "join" then
                left = L["Combine: %s x%d"]:format(UI.ItemName(e.src), e.haveSrc)
            elseif e.kind == "split" then
                left = L["Split: %s x%d"]:format(UI.ItemName(e.src), e.haveSrc)
            elseif e.whoOwn then
                left = L["%s: %s x%d"]:format(Locales.Name("recipes", e.recipe), UI.ItemName(e.src), e.haveSrc)
            else
                hasAltConv = true
                left = L["%s (%s): %s x%d"]:format(Locales.Name("recipes", e.recipe), e.who, UI.ItemName(e.src), e.haveSrc)
            end
            head(); GameTooltip:AddDoubleLine(left, "+" .. e.yield, col[1], col[2], col[3], col[1], col[2], col[3])
            addWhereLine(e.src, e.amounts)
        elseif e.kind == "join" then
            shownSrc[e.src] = true
            head(); GameTooltip:AddDoubleLine(L["In parts: %s"]:format(UI.ItemName(e.src)), e.haveSrc .. " / " .. e.need,
                C.muted[1], C.muted[2], C.muted[3], C.muted[1], C.muted[2], C.muted[3])
            addWhereLine(e.src, e.amounts)
        end
    end
    for _, lk in ipairs(conv.locked) do
        shownSrc[lk.src] = true
        head(); GameTooltip:AddDoubleLine(
            L["%s x%d (needs %s %d)"]:format(UI.ItemName(lk.src), lk.haveSrc, Locales.Name("professions", lk.line), lk.skill),
            "+" .. lk.yield, C.muted[1], C.muted[2], C.muted[3], C.muted[1], C.muted[2], C.muted[3])
        addWhereLine(lk.src, lk.amounts)
    end
    if extra and extra.altItems and #extra.altItems > 0 then
        local parts = {}
        for i = 1, math.min(#extra.altItems, 6) do
            local ai = extra.altItems[i]
            local p = PF.Game.Bags.PhysicalAmounts(ai)
            local have = p.bags + p.bank + p.others + p.remote
            table.insert(parts, have > 0 and (UI.ItemName(ai) .. " (" .. have .. ")") or UI.ItemName(ai))
        end
        head(); GameTooltip:AddLine(L["Substitutes: %s"]:format(table.concat(parts, ", ")), C.title[1], C.title[2], C.title[3], true)
    elseif extra and extra.isAlt and extra.altRecipe then
        head(); GameTooltip:AddLine(L["Click: switch this step to %s"]:format(Locales.Name("recipes", extra.altRecipe)), C.enough[1], C.enough[2], C.enough[3], true)
    end
    addGatherTooltipLines(item, shownSrc, hasAltConv, head)
    GameTooltip:Show()
end
