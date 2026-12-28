local _, PF = ...
local UI, L, Locales, Recipes, Bags = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes, PF.Game.Bags
local C, G = UI.colors, UI.grid

local MAX_REAGENTS = 8
local ROW = 30
local PLACES = UI.sources -- all 6 legend sources: bags, bank, others, remote, vendor, craft
local COL_W = { [0] = 40, 32, 32, 32, 32, 26, 34 }
local COL_TOTAL = 228 -- Needed (40) + 6 source columns (188) inside G.detailInner (384), keeping 156 px for names

local function formatCell(n)
    if n > 999 then return math.floor(n / 1000) .. "k" end
    return tostring(n)
end

-- Even columns: the reagent, how many are needed, and all 6 legend sources (bags, bank, others, acc., vendor, raw).
-- onOpen(recipe) is called when a reagent with its own recipe is clicked.
function UI.ReagentTable(parent, onOpen)
    local grid = CreateFrame("Frame", nil, parent)
    grid:SetWidth(G.detailInner)
    local nameWidth = G.detailInner - COL_TOTAL

    local function cells(owner, font)
        local out, x = {}, nameWidth
        for i = 0, #PLACES do
            local w = COL_W[i]
            out[i] = UI.Text(owner, font, C.muted, "CENTER")
            out[i]:SetWidth(w)
            out[i]:SetPoint("LEFT", x, 0)
            x = x + w
        end
        return out
    end
    local function line(kind, y)
        local frame = CreateFrame(kind, nil, grid)
        frame:SetWidth(G.detailInner)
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
    -- Source column headers use the same colored legend icons (with hover tooltips) instead of truncated text.
    local hx = nameWidth + COL_W[0]
    for i, place in ipairs(PLACES) do
        local w = COL_W[i]
        local hit = CreateFrame("Frame", nil, head)
        hit:SetWidth(w)
        hit:SetHeight(ROW)
        hit:SetPoint("LEFT", hx, 0)
        hit:EnableMouse(true)
        local mark = hit:CreateTexture(nil, "ARTWORK")
        mark:SetTexture(place.icon)
        mark:SetVertexColor(unpack(place.color))
        mark:SetWidth(13)
        mark:SetHeight(13)
        mark:SetPoint("CENTER", 0, 0)
        hit:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L[place.name], unpack(place.color))
            if place.hint then GameTooltip:AddLine(L[place.hint], 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        hx = hx + w
    end

    local rows = {}
    for i = 1, MAX_REAGENTS do
        local row = line("Button", -i * ROW)
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(20)
        row.icon:SetHeight(20)
        row.icon:SetPoint("LEFT", 2, 0)
        row.name = UI.Lines(row, nameWidth - 29) -- a long name takes two lines; a set height would cut it instead
        row.name:SetSpacing(0)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
        row.cells = cells(row)
        local vendorX = nameWidth + COL_W[0] + COL_W[1] + COL_W[2] + COL_W[3] + COL_W[4] + math.floor((COL_W[5] - 12) / 2)
        row.vendorIcon = row:CreateTexture(nil, "ARTWORK")
        row.vendorIcon:SetTexture(UI.sources[5].icon)
        row.vendorIcon:SetVertexColor(unpack(C.vendor))
        row.vendorIcon:SetWidth(12)
        row.vendorIcon:SetHeight(12)
        row.vendorIcon:SetPoint("LEFT", vendorX, 0)
        row.vendorIcon:Hide()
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
            foot.cells[i]:SetText((i == 1 or amount > 0) and UI.SourceAmount(place.key, amount) or "-")
            foot.cells[i]:SetTextColor(unpack(amount > 0 and place.color or C.muted))
        end

        local used, makeable = 0, false
        for item, need in Recipes.Reagents(recipe) do
            used = used + 1
            local row, have, sum = rows[used], Bags.Amounts(item), 0
            local color -- of the needed amount: the nearest place that completes it
            for i = 1, 4 do
                local place = PLACES[i]
                local amount = have[place.key]
                sum = sum + amount
                if not color and sum >= need * times then color = place.color end
                row.cells[i]:SetText(amount > 0 and formatCell(amount) or "-")
                row.cells[i]:SetTextColor(unpack(amount > 0 and place.color or C.muted))
            end
            local sold = Bags.Sold(item) ~= nil
            UI.Toggle(row.vendorIcon, sold)
            row.cells[5]:SetText(sold and "" or "-")
            row.cells[5]:SetTextColor(unpack(C.muted))
            local rawAmt, rawRange = 0, false
            if not sold then
                local conv = Bags.ConvertibleStock(item, false)
                rawAmt = conv.total
                rawRange = (conv.maxTotal or conv.total) > conv.total
                if rawAmt == 0 then
                    local maker = Recipes.Maker(item, PF.Game.TradeSkill.Knows, true)
                    if maker then
                        local ms = Bags.Sources(maker)
                        local ownMake = ms.bags + ms.bank + ms.others + ms.remote + ms.craft
                        if ownMake > 0 then
                            local minM, maxM = Recipes.Made(maker)
                            rawAmt = ownMake * (minM or 1)
                            rawRange = (maxM or minM or 1) > (minM or 1)
                        end
                    end
                end
            end
            if not color and rawAmt > 0 and sum + rawAmt >= need * times then color = C.craft end
            local rawText = "-"
            if rawAmt > 0 then
                rawText = formatCell(rawAmt) .. (rawRange and "+" or "")
            end
            row.cells[6]:SetText(rawText)
            row.cells[6]:SetTextColor(unpack(rawAmt > 0 and C.craft or C.muted))
            color = color or sold and C.vendor or C.short
            row.item = item
            UI.SetIcon(row.icon, PF.Data.items[item][1])
            row.name:SetText(UI.ItemName(item))
            row.cells[0]:SetText(formatCell(need * times))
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
                .. "   " .. UI.Paint("(" .. L["AH %s"]:format(UI.ShortMoney(itemPrice)) .. " )", C.muted)
            GameTooltip:AddDoubleLine(left, right, C.enough[1], C.enough[2], C.enough[3], 1, 1, 1)
            return
        end
        GameTooltip:AddDoubleLine(left, "~" .. UI.ShortMoney(unitCost), C.title[1], C.title[2], C.title[3], C.text[1], C.text[2], C.text[3])
        return
    end
    GameTooltip:AddLine(left, C.title[1], C.title[2], C.title[3], true)
end

local function ownSummary(bags, bank)
    if bags > 0 and bank > 0 then
        return UI.Paint(L["You"], C.text) .. " (" .. UI.Paint(L["%d in bags"]:format(bags), C.enough) .. ", " .. UI.Paint(L["%d in bank"]:format(bank), C.bank) .. ")"
    elseif bags > 0 then
        return UI.Paint(L["You"], C.text) .. " (" .. UI.Paint(L["%d in bags"]:format(bags), C.enough) .. ")"
    elseif bank > 0 then
        return UI.Paint(L["You"], C.text) .. " (" .. UI.Paint(L["%d in bank"]:format(bank), C.bank) .. ")"
    end
end

local function addMaterialLine(src, haveSrc, amounts)
    local owners = {}
    local mine = ownSummary(amounts.bags, amounts.bank)
    if mine then table.insert(owners, mine) end
    for _, h in ipairs(PF.Game.Storage.Holders(src)) do
        if #owners >= 4 then break end
        local who = h.own and L["Your mail"] or (h.mail and L["%s, mail"]:format(h.name) or h.name)
        table.insert(owners, UI.Paint(who .. " (" .. h.amount .. ")", h.remote and C.remote or C.others))
    end
    local mat = UI.Paint(UI.ItemName(src) .. " x" .. haveSrc, C.text)
    local line = #owners > 0 and ("    " .. mat .. "  |cff8c8c8c·|r  " .. table.concat(owners, ", ")) or ("    " .. mat)
    GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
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

local activeReagentTip
local function sameItemOwner(owner, item)
    if owner.item then return owner.item == item end
    if type(owner.value) == "table" and owner.value.item then return owner.value.item == item end
    return true
end
PF.Core.On("ITEM_CACHED", function(id)
    if activeReagentTip and activeReagentTip.item == id and GameTooltip:IsShown()
        and GameTooltip:GetOwner() == activeReagentTip.owner and sameItemOwner(activeReagentTip.owner, activeReagentTip.item) then
        UI.ShowReagentTooltip(activeReagentTip.owner, activeReagentTip.item, activeReagentTip.extra)
    end
end)

-- The tooltip of an item, and below it a structured ProfessionForge summary: In stock, From raw, and gathering/alt hints.
function UI.ShowReagentTooltip(owner, item, extra)
    activeReagentTip = { owner = owner, item = item, extra = extra }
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
    local goods = Bags.Sold(item)
    if goods then
        local price = UI.Money(goods[1]) .. (goods[2] > 1 and (" / " .. goods[2]) or "")
        head(); GameTooltip:AddDoubleLine(L["Sold by merchants"], price, C.vendor[1], C.vendor[2], C.vendor[3], 1, 1, 1)
    end
    local reserved = Bags.Reserved(item)
    if reserved > 0 then
        head(); GameTooltip:AddDoubleLine(L["Reserved for crafting"], reserved, C.craft[1], C.craft[2], C.craft[3], C.craft[1], C.craft[2], C.craft[3])
    end

    -- 1. Consolidated direct stock of this item (own bags/bank + alts/mail/other accounts).
    local am = Bags.PhysicalAmounts(item)
    local ownTotal = am.bags + am.bank
    local holders = PF.Game.Storage.Holders(item)
    local directTotal = ownTotal
    for _, h in ipairs(holders) do directTotal = directTotal + h.amount end
    if directTotal > 0 then
        head()
        GameTooltip:AddDoubleLine(L["In stock"], L["Total: %d"]:format(directTotal), C.title[1], C.title[2], C.title[3], C.text[1], C.text[2], C.text[3])
        if ownTotal > 0 then
            local detail
            if am.bags > 0 and am.bank > 0 then
                detail = ownTotal .. "  (" .. UI.Paint(L["%d in bags"]:format(am.bags), C.enough) .. ", " .. UI.Paint(L["%d in bank"]:format(am.bank), C.bank) .. ")"
            elseif am.bags > 0 then
                detail = UI.Paint(am.bags, C.enough) .. "  " .. UI.Paint("(" .. L["in bags"] .. ")", C.muted)
            else
                detail = UI.Paint(am.bank, C.bank) .. "  " .. UI.Paint("(" .. L["in bank"] .. ")", C.muted)
            end
            GameTooltip:AddDoubleLine("  " .. L["You"], detail, C.text[1], C.text[2], C.text[3], C.text[1], C.text[2], C.text[3])
        end
        for _, h in ipairs(holders) do
            local place = h.own and L["Mail"] or h.mail and L["%s, mail"]:format(h.name) or h.name
            local hr, hg, hb = unpack(h.remote and C.remote or C.others)
            GameTooltip:AddDoubleLine("  " .. place .. " (" .. date("%d.%m", h.seen) .. ")", h.amount, hr, hg, hb, hr, hg, hb)
        end
    end

    -- 2. Consolidated convertible raw/part stock: bag actions -> own recipes -> alt recipes -> partial/locked.
    local conv = Bags.ConvertibleStock(item, extra ~= nil)
    local shownSrc, hasAltConv, rows, readyCount = {}, false, {}, 0
    for _, e in ipairs(conv.entries) do
        if e.yield > 0 then
            readyCount = readyCount + 1
            table.insert(rows, e)
        elseif e.kind == "join" then
            table.insert(rows, e)
        end
    end
    for _, lk in ipairs(conv.locked) do table.insert(rows, lk) end
    if #rows > 0 then
        head()
        if readyCount > 1 then
            local totalText = L["Total: +%d"]:format(conv.total) .. ((conv.maxTotal or conv.total) > conv.total and "+" or "")
            GameTooltip:AddDoubleLine(L["From raw"], totalText, C.title[1], C.title[2], C.title[3], C.craft[1], C.craft[2], C.craft[3])
        else
            GameTooltip:AddLine(L["From raw"], unpack(C.title))
        end
        for _, e in ipairs(rows) do
            shownSrc[e.src] = true
            local action, right, col
            local yieldText = (e.maxYield and e.maxYield > e.yield) and (e.yield .. "–" .. e.maxYield) or tostring(e.yield)
            if e.kind == "locked" then
                action = L["%s (needs %s %d)"]:format(Locales.Name("recipes", e.recipe), Locales.Name("professions", e.line), e.skill)
                right, col = "(+" .. yieldText .. ")", C.muted
            elseif e.yield == 0 then
                action, right, col = L["Combine in bags"], e.haveSrc .. " / " .. e.need, C.muted
            else
                col = (e.kind == "join" or e.kind == "split") and ((e.amounts.bags + e.amounts.bank >= e.need) and C.enough or C.craft) or C.craft
                right = "+" .. yieldText
                if e.kind == "join" then action = L["Combine in bags"]
                elseif e.kind == "split" then action = L["Split in bags"]
                elseif e.whoOwn then action = Locales.Name("recipes", e.recipe)
                else
                    hasAltConv = true
                    action = L["%s (by %s)"]:format(Locales.Name("recipes", e.recipe), e.who)
                end
            end
            GameTooltip:AddDoubleLine("  " .. action, right, col[1], col[2], col[3], col[1], col[2], col[3])
            addMaterialLine(e.src, e.haveSrc, e.amounts)
        end
    end

    if extra and extra.altItems and #extra.altItems > 0 then
        local parts = {}
        for i = 1, math.min(#extra.altItems, 6) do
            local ai = extra.altItems[i]
            local p = Bags.PhysicalAmounts(ai)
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
