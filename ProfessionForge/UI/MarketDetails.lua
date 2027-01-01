local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C, G = UI.colors, UI.grid
local Recipes = PF.Engine.Recipes
local Queue, TradeSkill = PF.Game.Queue, PF.Game.TradeSkill

local TIER_INFO = {
    A = { label = "Tier A (High)", color = C.enough },
    B = { label = "Tier B (Medium)", color = C.vendor },
    C = { label = "Tier C (Risky)", color = C.short },
}
local RISK_INFO = {
    low = { label = "Low risk", color = C.enough },
    med = { label = "Medium risk", color = C.vendor },
    high = { label = "High risk", color = C.short },
}
local FLAG_TEXT = {
    thin_market = "Very few auctions listed — price may swing",
    price_spike = "Min buyout spikes above DBMarket — valued at DBMarket",
    price_crash = "Current buyout is far below DBMarket",
    stale_scan = "Item price scan is older than 3 days",
    single_source = "Only one price source available (no DBMarket / buyout pair)",
    guessed_reagent = "Some reagents lack auction data (estimated cost)",
    guessed_output = "Some outputs lack auction data (estimated value)",
    reagent_spike = "Some reagents are temporarily overpriced vs DBMarket",
    floor_de = "Valued safely by expected Disenchant floor (95%)",
    floor_vendor = "Valued safely by merchant sell floor",
    illiquid_tier_c = "Illiquid crafted gear — AH price is speculative",
}

local function signedMoney(copper)
    copper = math.floor((copper or 0) + 0.5)
    local sign = copper >= 0 and "+" or "-"
    return sign .. UI.ShortMoney(math.abs(copper))
end

local function fmtMargin(m)
    if not m then return "" end
    local pct = math.floor(m * 100 + 0.5)
    return (pct >= 0 and "+" or "") .. pct .. "%"
end

local function fmtAvg(x)
    if not x then return "0" end
    if math.abs(x - math.floor(x + 0.5)) < 0.05 then return tostring(math.floor(x + 0.5)) end
    return string.format("%.2f", x)
end

local function addHeading(rows, text)
    table.insert(rows, { heading = true, left = text, color = C.title })
end

local function addPair(rows, left, right, lCol, rCol, extra)
    local r = { left = left, right = right or "", color = lCol or C.text, rightColor = rCol or C.text, indent = true }
    if extra then for k, v in pairs(extra) do r[k] = v end end
    table.insert(rows, r)
end

local function appendFlags(rows, flags, staleDays)
    if not flags or #flags == 0 then return end
    addHeading(rows, L["Risk & protection notes"])
    for _, flag in ipairs(flags) do
        local text = FLAG_TEXT[flag]
        if text then
            local line = (flag == "stale_scan" and staleDays and staleDays >= 3)
                and L["Item price scan is %dd old (partial TSM scan)"]:format(staleDays) or L[text]
            local col = (flag == "illiquid_tier_c" or flag == "thin_market") and C.short
                or (flag == "floor_de" or flag == "floor_vendor") and C.bank or C.vendor
            addPair(rows, line, "", col)
        end
    end
end

local function buildCraftRows(ev)
    local rows = {}
    addHeading(rows, L["Economics (per craft)"])
    local revLabel = ev.bestExit == "disenchant" and L["Expected DE (95%)"]
        or ev.bestExit == "open" and L["Expected loot (95%)"]
        or ev.bestExit == "vendor" and L["Vendor floor"]
        or L["Conservative sale (95%)"]
    addPair(rows, revLabel, UI.ShortMoney(ev.revenue), C.muted, C.text)
    addPair(rows, L["Reagent cost"], UI.ShortMoney(ev.cost), C.muted, C.text)
    if ev.procSpec then
        local spName = Locales.Name("specs", ev.procSpec)
        if ev.procActive then
            addPair(rows, L["Spec proc (%s)"]:format(spName), string.format("x%.2f", ev.procMult), C.enough, C.enough)
        else
            addPair(rows, L["Without spec (%s)"]:format(spName), "x1.00", C.muted, C.muted)
        end
    end
    if ev.deposit and ev.deposit > 0 then
        addPair(rows, L["AH deposit (24h)"], UI.ShortMoney(ev.deposit), C.muted, C.muted)
    end
    local pCol = ev.profit > 0 and C.enough or ev.profit < 0 and C.short or C.muted
    addPair(rows, L["Net profit"], signedMoney(ev.profit) .. "  (" .. fmtMargin(ev.margin) .. ")", C.title, pCol)
    if ev.na and ev.na > 0 then
        addPair(rows, L["Auctions listed (na)"], tostring(ev.na), C.muted, ev.na <= 2 and C.short or C.text)
    end
    if ev.sales and (ev.sales.sold30d or 0) > 0 then
        local extra = ev.sales.avgSell and (" · " .. UI.ShortMoney(ev.sales.avgSell)) or ""
        addPair(rows, L["TSM sales (30d)"], tostring(ev.sales.sold30d) .. extra, C.enough, C.enough)
    end
    if ev.deNet and ev.deNet > 0 and ev.bestExit ~= "disenchant" then
        addPair(rows, L["Disenchant floor (95%)"], UI.ShortMoney(ev.deNet), C.muted, C.bank)
    end

    if ev.altCrafters and #ev.altCrafters > 0 then
        local names = {}
        for _, c in ipairs(ev.altCrafters) do
            table.insert(names, c.own and L["You"] or c.name)
        end
        addPair(rows, L["Known by"], table.concat(names, ", "), C.muted, C.others)
    end

    addHeading(rows, L["Reagents & max buy price"])
    for _, rg in ipairs(ev.reagents or {}) do
        local name = UI.ItemName(rg.item) .. " x" .. rg.count
        if rg.isVellum then name = name .. " (" .. L["vellum"] .. ")" end
        local right = UI.ShortMoney(rg.unit) .. "    " .. L["max %s"]:format(UI.ShortMoney(rg.maxBuy))
        local col = rg.guessed and C.vendor or rg.spiked and C.craft or C.text
        addPair(rows, name, right, col, rg.maxBuy >= rg.unit and C.enough or C.short, { item = rg.item })
    end

    if ev.deBreakdown and #ev.deBreakdown > 0 then
        addHeading(rows, L["Disenchant breakdown (skill %d)"]:format(ev.deSkill or 1))
        for _, b in ipairs(ev.deBreakdown) do
            local qty = b.min == b.max and tostring(b.min) or (b.min .. "-" .. b.max)
            local left = UI.ItemName(b.item) .. string.format(" (%d%%, %s)", math.floor(b.prob * 100 + 0.5), qty)
            addPair(rows, left, UI.ShortMoney(b.value * 0.95), C.text, C.bank, { item = b.item })
        end
    elseif ev.contBreakdown and #ev.contBreakdown > 0 then
        addHeading(rows, L["Expected container loot"])
        for i = 1, math.min(#ev.contBreakdown, 8) do
            local b = ev.contBreakdown[i]
            local left = UI.ItemName(b.item) .. " (x" .. fmtAvg(b.avg) .. ")"
            addPair(rows, left, UI.ShortMoney(b.value * 0.95), C.text, C.enough, { item = b.item })
        end
    end
    appendFlags(rows, ev.flags, ev.staleDays)
    return rows
end

local function stepLabel(step)
    local prof = step.line and Locales.Name("professions", step.line) or ""
    local who = step.holder and (step.holder.own and L["You"] or step.holder.name) or L["missing profession"]
    local col = step.holder and (step.holder.remote and C.remote or step.holder.own and C.enough or C.others) or C.short
    if step.kind == "prospect" then
        return L["Prospect (%s %d)"]:format(prof, step.skill or 1), who, col
    elseif step.kind == "mill" then
        return L["Mill (%s %d)"]:format(prof, step.skill or 1), who, col
    elseif step.kind == "disenchant" then
        return L["Disenchant (%s %d)"]:format(prof, step.skill or 1), who, col
    elseif step.kind == "bag" then
        return L["In bags: %s x%d -> x%d"]:format(UI.ItemName(step.item), step.srcCount, step.outCount), L["Any character"], C.enough
    elseif step.kind == "swap" then
        local place = step.place and (" · " .. Locales.Name("places", step.place)) or ""
        return L["Vendor swap x%d%s"]:format(step.count, place), L["Any character"], C.enough
    else
        local rName = step.recipe and Locales.Name("recipes", step.recipe) or prof
        return rName, who, col
    end
end

local function buildShuffleRows(sh)
    local rows = {}
    addHeading(rows, L["Shuffle economics (batch x%d)"]:format(sh.inputCount))
    addPair(rows, L["Input cost"], UI.ShortMoney(sh.costStack) .. " (" .. UI.ShortMoney(sh.inputUnitPrice) .. "/1)", C.muted, C.text, { item = sh.inputItem })
    addPair(rows, L["Expected output (95%)"], UI.ShortMoney(sh.revenueStack), C.muted, C.text)
    local pCol = sh.profitStack > 0 and C.enough or sh.profitStack < 0 and C.short or C.muted
    addPair(rows, L["Net profit / batch"], signedMoney(sh.profitStack) .. "  (" .. fmtMargin(sh.margin) .. ")", C.title, pCol)
    addPair(rows, L["Max buy price (unit)"], UI.ShortMoney(sh.maxBuyUnit), C.title, C.enough)
    addPair(rows, L["Max buy price (x%d)"]:format(sh.inputCount), UI.ShortMoney(sh.maxBuyStack), C.title, C.enough)
    if sh.procSpec and sh.procMult and sh.procMult > 1 then
        addPair(rows, L["Spec proc (%s)"]:format(Locales.Name("specs", sh.procSpec)), string.format("x%.2f", sh.procMult), C.enough, C.enough)
    end
    if sh.sameChar then
        addPair(rows, L["Single character — no mail needed"], sh.sameChar.own and L["You"] or sh.sameChar.name, C.enough, C.enough)
    end

    addHeading(rows, L["Chain steps & characters"])
    for i, st in ipairs(sh.steps or {}) do
        local left, right, col = stepLabel(st)
        addPair(rows, i .. ". " .. left, right, C.text, col, { recipe = st.recipe })
    end

    addHeading(rows, L["Expected outputs (batch x%d)"]:format(sh.inputCount))
    for i = 1, math.min(#(sh.outputs or {}), 10) do
        local o = sh.outputs[i]
        local tag = o.viaDe and (" (" .. L["via DE"] .. ")") or ""
        local left = UI.ItemName(o.item) .. " x" .. fmtAvg(o.avgPerStack) .. tag
        addPair(rows, left, UI.ShortMoney(o.valueStack), o.viaDe and C.bank or C.text, C.text, { item = o.item, recipe = o.viaRecipe })
    end

    local flags = {}
    if sh.spiked then table.insert(flags, "reagent_spike") end
    if sh.guessed then table.insert(flags, "guessed_output") end
    appendFlags(rows, flags)
    return rows
end

local function buildCooldownRows(cd)
    local rows = {}
    addHeading(rows, L["Cooldown status"])
    local whoCol = cd.remote and C.remote or cd.own and C.enough or C.others
    addPair(rows, L["Character"], cd.own and (cd.charName .. " (" .. L["You"] .. ")") or cd.charName, C.muted, whoCol)
    local profText = Locales.Name("professions", cd.line) .. " " .. (cd.skill or 0)
    if cd.specId then profText = profText .. " · " .. Locales.Name("specs", cd.specId) end
    addPair(rows, L["Profession"], profText, C.muted, C.text)
    local stText = cd.ready and L["Ready now!"] or SecondsToTime(cd.remaining)
    addPair(rows, L["Status"], stText, C.muted, cd.ready and C.enough or C.vendor)

    if cd.research then
        addHeading(rows, L["Recipe discovery"])
        addPair(rows, L["Discovers new recipes (no direct auction profit)"], "", C.muted)
        return rows
    end
    if cd.eval then
        for _, r in ipairs(buildCraftRows(cd.eval)) do table.insert(rows, r) end
    end
    if cd.topAlts and #cd.topAlts > 0 then
        addHeading(rows, L["Other transmute options today"])
        for _, alt in ipairs(cd.topAlts) do
            local col = alt.profit > 0 and C.enough or C.short
            addPair(rows, Locales.Name("recipes", alt.recipe), signedMoney(alt.profit), C.text, col, { recipe = alt.recipe })
        end
    end
    return rows
end

-- Right-side Market detail card (464 px wide inside 1206 px window).
function UI.MarketDetails(parent, onOpenRecipe)
    local view = UI.Panel(parent)
    local curRecipe, curItem

    local iconBtn = UI.IconButton(view, 36, function()
        if curItem then UI.LinkItem(curItem) elseif curRecipe then UI.LinkRecipe(curRecipe) end
    end)
    iconBtn:SetPoint("TOPLEFT", 10, -10)
    iconBtn:SetScript("OnEnter", function(self)
        if curItem then PF.Core.ShowItemTooltip(self, curItem, UI.ItemName(curItem))
        elseif curRecipe then PF.Core.ShowRecipeTooltip(self, curRecipe) end
    end)
    iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local title = UI.Lines(view, 396, "GameFontNormalLarge", C.title)
    title:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 10, -1)
    title:SetSpacing(0)
    local subtitle = UI.Text(view, nil, C.muted)
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetWidth(396)
    subtitle:SetHeight(14)

    local list = UI.List(view, function(row)
        row.right = UI.Text(row, nil, C.text, "RIGHT")
        row.right:SetPoint("RIGHT", -6, 0)
        row.right:SetHeight(14)
        row.left = UI.Text(row)
        row.left:SetHeight(14)
        row:SetScript("OnEnter", function(self)
            local v = self.value
            if v and v.item then UI.ShowReagentTooltip(self, v.item) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, v)
        row.left:ClearAllPoints()
        row.left:SetPoint("LEFT", v.indent and 12 or 4, 0)
        row.left:SetText(v.left or "")
        row.left:SetTextColor(unpack(v.color or C.text))
        row.right:SetText(v.right or "")
        row.right:SetTextColor(unpack(v.rightColor or C.text))
        if (v.right or "") ~= "" then
            row.left:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
        else
            row.left:SetPoint("RIGHT", -6, 0)
        end
    end, function(v)
        if not v then return end
        if v.item and UI.LinkItem(v.item) then return end
        if v.recipe and onOpenRecipe then onOpenRecipe(v.recipe) end
    end)
    list:SetPoint("TOPLEFT", G.margin, -58)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 38)

    local empty = UI.Lines(view, 400, nil, C.muted, "CENTER")
    empty:SetPoint("CENTER", 0, 10)

    local openBtn = UI.Button(view, 150, function()
        if curRecipe and onOpenRecipe then onOpenRecipe(curRecipe) end
    end)
    local queue1Btn = UI.Button(view, 140, function()
        if curRecipe then Queue.Add(curRecipe, 1) end
    end)
    local queue5Btn = UI.Button(view, 140, function()
        if curRecipe then Queue.Add(curRecipe, 5) end
    end)
    local buttons = { openBtn, queue1Btn, queue5Btn }
    local function layoutButtons()
        local w = math.max(320, (view:GetWidth() or 464) - 2 * G.margin)
        UI.FitRow(buttons, w)
        local bx = G.margin
        for _, b in ipairs(buttons) do
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", bx, G.lower)
            bx = bx + b:GetWidth() + G.space
        end
    end

    function view:SetEntry(kind, data)
        curRecipe, curItem = nil, nil
        openBtn.label:SetText(L["Show recipe"])
        queue1Btn.label:SetText(L["To queue"] .. " (+1)")
        queue5Btn.label:SetText(L["To queue"] .. " (+5)")
        layoutButtons()

        local has = data ~= nil
        UI.Toggle(iconBtn, has)
        UI.Toggle(title, has)
        UI.Toggle(subtitle, has)
        UI.Toggle(list, has)
        UI.Toggle(empty, not has)
        if not has then
            empty:SetText(L["Select a row on the left to inspect economics, risk and max buy prices."])
            for _, b in ipairs(buttons) do b:SetUsable(false) end
            return
        end

        local rows = {}
        if kind == "craft" then
            curRecipe, curItem = data.recipe, data.product
            UI.SetIcon(iconBtn.icon, Recipes.Icon(data.recipe))
            title:SetText((Locales.Name("recipes", data.recipe)))
            local tInfo = TIER_INFO[data.tier] or TIER_INFO.C
            local rInfo = RISK_INFO[data.risk] or RISK_INFO.med
            subtitle:SetText(UI.Paint(L[tInfo.label], tInfo.color) .. "  ·  " .. UI.Paint(L[rInfo.label], rInfo.color))
            rows = buildCraftRows(data)
        elseif kind == "shuffle" then
            curRecipe, curItem = data.queueRecipe, data.inputItem
            local ic = PF.Data.items[data.inputItem] and PF.Data.items[data.inputItem][1]
            if ic then UI.SetIcon(iconBtn.icon, ic) end
            local outName
            if data.kind == "prospect" then
                outName = data.queueRecipe and L["Prospect (gems + DE)"] or L["Prospect (gems)"]
            elseif data.kind == "mill" then
                outName = L["Mill (inks)"]
            else
                outName = data.outputs and data.outputs[1] and UI.ItemName(data.outputs[1].item) or ""
            end
            title:SetText(UI.ItemName(data.inputItem) .. (outName ~= "" and (" -> " .. outName) or ""))
            local rInfo = RISK_INFO[data.risk] or RISK_INFO.low
            local pTag = data.hasProfs and UI.Paint(L["Your professions ready"], C.enough) or UI.Paint(L["Missing profession"], C.short)
            subtitle:SetText(pTag .. "  ·  " .. UI.Paint(L[rInfo.label], rInfo.color))
            rows = buildShuffleRows(data)
        elseif kind == "cd" then
            curRecipe = data.recipe
            curItem = data.eval and data.eval.product or nil
            UI.SetIcon(iconBtn.icon, Recipes.Icon(data.recipe))
            title:SetText((Locales.Name("recipes", data.recipe)))
            local stCol = data.ready and C.enough or C.vendor
            local stText = data.ready and L["Ready now!"] or SecondsToTime(data.remaining)
            subtitle:SetText(data.charName .. "  ·  " .. UI.Paint(stText, stCol))
            rows = buildCooldownRows(data)
        end

        list:SetValues(rows, true)
        openBtn:SetUsable(curRecipe ~= nil)
        local canQ = curRecipe ~= nil and TradeSkill.Knows(curRecipe)
        queue1Btn:SetUsable(canQ)
        queue5Btn:SetUsable(canQ and not Recipes.Cooldown(curRecipe))
    end

    view:SetEntry(nil, nil)
    return view
end
