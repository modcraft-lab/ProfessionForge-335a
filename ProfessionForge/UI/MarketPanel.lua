local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Recipes = PF.Engine.Recipes
local GameMarket = PF.Game.Market

local TOP_H, FILTER_H, LIST_W = 42, 30, 660
local TIER_COLORS = { A = C.enough, B = C.vendor, C = C.short }
local RISK_MARK = { low = "", med = " [!]", high = " [!!]" }

local SHUFFLE_CATS = {
    { "all", "All" },
    { "ore", "Ore" },
    { "cloth", "Cloth" },
    { "leather", "Leather" },
    { "metal", "Smithing" },
    { "herb", "Herbs" },
    { "convert", "Converts" },
}
local CRAFT_SCOPES = { { "mine", "My profs" }, { "current", "Current" }, { "all", "All" } }
local CRAFT_TIERS = { { "A", "Tier A" }, { "B", "Tier A+B" }, { "C", "+Risky C" } }

local function signedMoney(copper)
    copper = math.floor((copper or 0) + 0.5)
    local sign = copper >= 0 and "+" or "-"
    return sign .. UI.CompactMoney(math.abs(copper))
end

local function fmtPct(m)
    local p = math.floor((m or 0) * 100 + 0.5)
    return (p >= 0 and "+" or "") .. p .. "%"
end

local function scanAgeText(age)
    if not age then return L["unknown"] end
    if age < 3600 then return L["%dm ago"]:format(math.max(1, math.floor(age / 60))) end
    if age < 86400 then return L["%dh ago"]:format(math.floor(age / 3600)) end
    return L["%dd ago"]:format(math.floor(age / 86400))
end

-- Full-window Market & Profit workspace (1132 x 568 inside 1206 x 636 window).
-- Computed strictly lazily when opened; zero cost while closed.
function UI.MarketPanel(parent, onOpenRecipe)
    local view = CreateFrame("Frame", nil, parent)
    local subTab = "cd" -- "cd" | "shuffle" | "craft"
    local selected
    local cdState = { onlyReady = false, includeUnlearned = false, onlyOwn = false }
    local shState = { category = "all", onlyMyProfs = true, positiveOnly = true }
    local crState = { scope = "mine", maxTier = "B", knownOnly = true, positiveOnly = true, sortBy = "profit", query = "" }
    local refresh

    -- Top bar: segmented sub-tabs + scan status + info tooltip button.
    local topBar = UI.Panel(view)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(TOP_H)

    local seg = UI.SegmentedBar(topBar, 460, {
        { "cd", function() subTab = "cd"; selected = nil; refresh() end },
        { "shuffle", function() subTab = "shuffle"; selected = nil; refresh() end },
        { "craft", function() subTab = "craft"; selected = nil; refresh() end },
    })
    seg:SetPoint("LEFT", 10, 0)

    local helpBtn = UI.Button(topBar, 24, function() end)
    helpBtn.label:SetText("?")
    helpBtn:SetPoint("RIGHT", -10, 0)
    helpBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(L["Market & Shuffle Engine"], unpack(C.title))
        GameTooltip:AddLine(L["Sale prices use conservative min(DBMinBuyout, DBMarket) after the 5% AH cut."], 1, 1, 1, true)
        GameTooltip:AddLine(L["Illiquid crafted gear (Tier C) is valued only by Disenchant / vendor floor to prevent fake profit."], C.enough[1], C.enough[2], C.enough[3], true)
        GameTooltip:AddLine(L["Daily snapshots of liquid Tier A items are saved automatically for Stage 2 median & weekly cycle alerts."], C.muted[1], C.muted[2], C.muted[3], true)
        GameTooltip:Show()
    end)
    helpBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local scanLabel = UI.Text(topBar, nil, C.muted, "RIGHT")
    scanLabel:SetPoint("RIGHT", helpBtn, "LEFT", -10, 0)

    -- Filter bar (contextual controls for the active sub-tab).
    local filterBar = UI.Panel(view)
    filterBar:SetPoint("TOPLEFT", 0, -(TOP_H + 6))
    filterBar:SetPoint("TOPRIGHT", 0, -(TOP_H + 6))
    filterBar:SetHeight(FILTER_H)

    -- Filter group 1: Cooldowns.
    local cdBar = CreateFrame("Frame", nil, filterBar)
    cdBar:SetAllPoints()
    local cdReadyChip = UI.FilterChip(cdBar, 128, function() cdState.onlyReady = not cdState.onlyReady; refresh() end)
    cdReadyChip:SetPoint("LEFT", 8, 0)
    local cdOwnChip = UI.FilterChip(cdBar, 140, function() cdState.onlyOwn = not cdState.onlyOwn; refresh() end)
    cdOwnChip:SetPoint("LEFT", cdReadyChip, "RIGHT", 6, 0)
    local cdUnlChip = UI.FilterChip(cdBar, 160, function() cdState.includeUnlearned = not cdState.includeUnlearned; refresh() end)
    cdUnlChip:SetPoint("LEFT", cdOwnChip, "RIGHT", 6, 0)
    local cdSummary = UI.Text(cdBar, nil, C.title, "RIGHT")
    cdSummary:SetPoint("RIGHT", -12, 0)

    -- Filter group 2: Shuffles.
    local shBar = CreateFrame("Frame", nil, filterBar)
    shBar:SetAllPoints()
    local shCatChips = {}
    for i, c in ipairs(SHUFFLE_CATS) do
        local key = c[1]
        local chip = UI.FilterChip(shBar, 72, function() shState.category = key; selected = nil; refresh() end)
        shCatChips[i] = { key = key, label = c[2], btn = chip }
    end
    local shPosChip = UI.FilterChip(shBar, 122, function() shState.positiveOnly = not shState.positiveOnly; refresh() end)
    shPosChip:SetPoint("RIGHT", -8, 0)
    local shProfChip = UI.FilterChip(shBar, 148, function() shState.onlyMyProfs = not shState.onlyMyProfs; refresh() end)
    shProfChip:SetPoint("RIGHT", shPosChip, "LEFT", -6, 0)

    -- Filter group 3: Craft scanner.
    local crBar = CreateFrame("Frame", nil, filterBar)
    crBar:SetAllPoints()
    local searchBox = UI.EditBox(crBar, 190, function(text)
        crState.query = Locales.Lower(text or "")
        refresh()
    end)
    searchBox.panel:SetPoint("LEFT", 8, 0)
    searchBox.placeholder = UI.Text(searchBox, nil, C.muted)
    searchBox.placeholder:SetPoint("LEFT", 0, 0)

    local crScopeBtn = UI.FilterChip(crBar, 112, function()
        local nxt = crState.scope == "mine" and "current" or crState.scope == "current" and "all" or "mine"
        crState.scope = nxt; selected = nil; refresh()
    end)
    crScopeBtn:SetPoint("LEFT", searchBox.panel, "RIGHT", 6, 0)
    local crTierBtn = UI.FilterChip(crBar, 108, function()
        local nxt = crState.maxTier == "A" and "B" or crState.maxTier == "B" and "C" or "A"
        crState.maxTier = nxt; selected = nil; refresh()
    end)
    crTierBtn:SetPoint("LEFT", crScopeBtn, "RIGHT", 6, 0)
    local crKnownChip = UI.FilterChip(crBar, 120, function() crState.knownOnly = not crState.knownOnly; refresh() end)
    crKnownChip:SetPoint("LEFT", crTierBtn, "RIGHT", 6, 0)
    local crPosChip = UI.FilterChip(crBar, 120, function() crState.positiveOnly = not crState.positiveOnly; refresh() end)
    crPosChip:SetPoint("LEFT", crKnownChip, "RIGHT", 6, 0)
    local crSortBtn = UI.FilterChip(crBar, 130, function()
        crState.sortBy = crState.sortBy == "profit" and "margin" or "profit"; refresh()
    end)
    crSortBtn:SetPoint("RIGHT", -8, 0)

    -- Body: Left table (660 px) + Right detail card (464 px).
    local bodyTop = -(TOP_H + 6 + FILTER_H + 8)
    local listPane = UI.Panel(view)
    listPane:SetPoint("TOPLEFT", 0, bodyTop)
    listPane:SetPoint("BOTTOMLEFT", 0, 0)
    listPane:SetWidth(LIST_W)

    local colLeft = UI.Text(listPane, "GameFontNormalSmall", C.muted)
    colLeft:SetPoint("TOPLEFT", 12, -9)
    local col3 = UI.Text(listPane, "GameFontNormalSmall", C.muted, "RIGHT")
    col3:SetPoint("TOPRIGHT", -20, -9)
    local col2 = UI.Text(listPane, "GameFontNormalSmall", C.muted, "RIGHT")
    col2:SetPoint("RIGHT", col3, "LEFT", -12, 0)
    local col1 = UI.Text(listPane, "GameFontNormalSmall", C.muted, "RIGHT")
    col1:SetPoint("RIGHT", col2, "LEFT", -12, 0)

    local hdrRule = listPane:CreateTexture(nil, "ARTWORK")
    hdrRule:SetTexture("Interface\\Buttons\\WHITE8X8")
    hdrRule:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.5)
    hdrRule:SetHeight(1)
    hdrRule:SetPoint("TOPLEFT", 8, -26)
    hdrRule:SetPoint("TOPRIGHT", -8, -26)

    local details = UI.MarketDetails(view, onOpenRecipe)
    details:SetPoint("TOPLEFT", listPane, "TOPRIGHT", G.gap, 0)
    details:SetPoint("BOTTOMRIGHT", 0, 0)

    local list = UI.List(listPane, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 6, 0)
        row.c3 = UI.Text(row, nil, C.text, "RIGHT")
        row.c3:SetWidth(86)
        row.c3:SetPoint("RIGHT", -6, 0)
        row.c2 = UI.Text(row, nil, C.muted, "RIGHT")
        row.c2:SetWidth(68)
        row.c2:SetPoint("RIGHT", row.c3, "LEFT", -8, 0)
        row.c1 = UI.Text(row, nil, C.text, "RIGHT")
        row.c1:SetWidth(92)
        row.c1:SetPoint("RIGHT", row.c2, "LEFT", -8, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.c1, "LEFT", -8, 0)
        row:SetScript("OnEnter", function(self)
            local v = self.value
            if not v then return end
            if subTab == "craft" and v.product then
                PF.Core.ShowItemTooltip(self, v.product, UI.ItemName(v.product))
            elseif subTab == "shuffle" and v.inputItem then
                PF.Core.ShowItemTooltip(self, v.inputItem, UI.ItemName(v.inputItem))
            elseif subTab == "cd" and v.recipe then
                UI.ShowSourcesTooltip(self, v.recipe)
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, v)
        if subTab == "cd" then
            UI.SetIcon(row.icon, Recipes.Icon(v.recipe))
            local whoCol = v.remote and C.remote or v.own and C.enough or C.others
            local specTag = v.specId and (" · " .. Locales.Name("specs", v.specId)) or ""
            local title = UI.Paint(v.charName, whoCol) .. "  —  " .. Locales.Name("recipes", v.recipe) .. UI.Paint(specTag, C.muted)
            row.name:SetText(title)
            row.name:SetTextColor(unpack(C.text))
            row.c1:SetText(v.ready and L["Ready"] or SecondsToTime(v.remaining))
            row.c1:SetTextColor(unpack(v.ready and C.enough or C.vendor))
            row.c2:SetText(v.research and L["Research"] or (v.known and "" or L["unlearned"]))
            row.c2:SetTextColor(unpack(C.muted))
            if v.profit ~= nil then
                row.c3:SetText(signedMoney(v.profit))
                row.c3:SetTextColor(unpack(v.profit > 0 and C.enough or v.profit < 0 and C.short or C.muted))
            else
                row.c3:SetText("—")
                row.c3:SetTextColor(unpack(C.muted))
            end
        elseif subTab == "shuffle" then
            local ic = PF.Data.items[v.inputItem] and PF.Data.items[v.inputItem][1]
            if ic then UI.SetIcon(row.icon, ic) end
            local outName
            if v.kind == "prospect" then
                outName = v.queueRecipe and L["Prospect (gems + DE)"] or L["Prospect (gems)"]
            elseif v.kind == "mill" then
                outName = L["Mill (inks)"]
            else
                outName = v.outputs and v.outputs[1] and UI.ItemName(v.outputs[1].item) or ""
            end
            local batchTag = v.inputCount and v.inputCount > 1 and UI.Paint(" x" .. v.inputCount, C.muted) or ""
            local tag = v.sameChar and UI.Paint(" [1]", C.enough) or (not v.hasProfs and UI.Paint(" [-]", C.short) or "")
            local label = UI.ItemName(v.inputItem) .. batchTag .. " -> " .. outName .. tag
            row.name:SetText(label)
            row.name:SetTextColor(unpack(v.hasProfs and C.text or C.muted))
            row.c1:SetText(signedMoney(v.profitStack))
            row.c1:SetTextColor(unpack(v.profitStack > 0 and C.enough or v.profitStack < 0 and C.short or C.muted))
            row.c2:SetText(fmtPct(v.margin))
            row.c2:SetTextColor(unpack(v.margin > 0 and C.enough or C.muted))
            row.c3:SetText(UI.CompactMoney(v.maxBuyUnit))
            row.c3:SetTextColor(unpack(C.title))
        else
            UI.SetIcon(row.icon, Recipes.Icon(v.recipe))
            local tierCol = TIER_COLORS[v.tier] or C.muted
            local badge = UI.Paint("[" .. v.tier .. "]", tierCol)
            local rMark = RISK_MARK[v.risk] or ""
            local rCol = v.risk == "high" and C.short or C.vendor
            local exitTag = v.bestExit == "disenchant" and UI.Paint(" (DE)", C.bank) or ""
            row.name:SetText(badge .. " " .. Locales.Name("recipes", v.recipe) .. exitTag .. (rMark ~= "" and UI.Paint(rMark, rCol) or ""))
            row.name:SetTextColor(unpack(v.anyKnown and C.text or C.muted))
            row.c1:SetText(signedMoney(v.profit))
            row.c1:SetTextColor(unpack(v.profit > 0 and C.enough or v.profit < 0 and C.short or C.muted))
            row.c2:SetText(fmtPct(v.margin))
            row.c2:SetTextColor(unpack(v.margin > 0 and C.enough or C.muted))
            row.c3:SetText(UI.CompactMoney(v.cost))
            row.c3:SetTextColor(unpack(C.muted))
        end
        if v == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.22) end
    end, function(v)
        selected = v
        details:SetEntry(subTab, v)
        refresh(true)
    end)
    list:SetPoint("TOPLEFT", G.margin, -30)
    list:SetPoint("BOTTOMRIGHT", -G.margin, G.margin)

    local empty = UI.Lines(list, LIST_W - 60, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -90)

    local function sizeChip(btn, text, minW)
        btn.label:SetText(text)
        btn:SetWidth(math.max(minW or 60, math.ceil(btn.label:GetStringWidth()) + 16))
    end

    local function findLabel(tbl, key)
        for _, pair in ipairs(tbl) do if pair[1] == key then return L[pair[2]] end end
        return key
    end

    refresh = function(selectionOnly)
        local summary = GameMarket.ScanSummary()
        local readyN = GameMarket.ReadyCooldownCount()
        seg.buttons.cd.label:SetText(readyN > 0 and L["Cooldowns (%d)"]:format(readyN) or L["Cooldowns"])
        seg.buttons.shuffle.label:SetText(L["Shuffles"])
        seg.buttons.craft.label:SetText(L["Craft scanner"])
        for k, b in pairs(seg.buttons) do b:SetActive(k == subTab) end

        if summary.hasData then
            local src = summary.source or "TSM"
            local agePart = summary.age and (src .. ": " .. scanAgeText(summary.age)) or src
            local histPart = L["History: %dd"]:format(summary.historyDays or 0)
            local ageCol = summary.stale and C.vendor or C.muted
            scanLabel:SetText(UI.Paint(agePart, ageCol) .. "  ·  " .. UI.Paint(histPart, C.muted))
        else
            scanLabel:SetText(UI.Paint(L["No auction scan (run TSM scan)"], C.vendor))
        end

        UI.Toggle(cdBar, subTab == "cd")
        UI.Toggle(shBar, subTab == "shuffle")
        UI.Toggle(crBar, subTab == "craft")

        local rows
        if subTab == "cd" then
            sizeChip(cdReadyChip, L["Only ready"], 90)
            cdReadyChip:SetActive(cdState.onlyReady)
            sizeChip(cdOwnChip, L["Only this character"], 120)
            cdOwnChip:SetActive(cdState.onlyOwn)
            sizeChip(cdUnlChip, L["Include unlearned"], 120)
            cdUnlChip:SetActive(cdState.includeUnlearned)
            colLeft:SetText(L["Character / Cooldown"])
            col1:SetText(L["Status"]); col1:SetWidth(92)
            col2:SetText(L["Note"]); col2:SetWidth(68)
            col3:SetText(L["Profit"]); col3:SetWidth(86)
            rows = GameMarket.Cooldowns(cdState)
            local readyProfit = 0
            for _, r in ipairs(rows) do
                if r.ready and r.profit and r.profit > 0 then readyProfit = readyProfit + r.profit end
            end
            cdSummary:SetText(readyProfit > 0 and (L["Ready today: "] .. UI.Paint(signedMoney(readyProfit), C.enough)) or "")
        elseif subTab == "shuffle" then
            local cx = 8
            for _, c in ipairs(shCatChips) do
                sizeChip(c.btn, L[c.label], 52)
                c.btn:ClearAllPoints()
                c.btn:SetPoint("LEFT", cx, 0)
                c.btn:SetActive(shState.category == c.key)
                cx = cx + c.btn:GetWidth() + 4
            end
            sizeChip(shPosChip, L["Profitable only"], 96)
            shPosChip:SetActive(shState.positiveOnly)
            sizeChip(shProfChip, L["My professions"], 108)
            shProfChip:SetActive(shState.onlyMyProfs)
            colLeft:SetText(L["Shuffle chain"])
            col1:SetText(L["Profit/batch"]); col1:SetWidth(92)
            col2:SetText(L["Margin"]); col2:SetWidth(68)
            col3:SetText(L["Max buy/1"]); col3:SetWidth(86)
            rows = GameMarket.Shuffles(shState)
        else
            searchBox.placeholder:SetText(L["Search recipes..."])
            sizeChip(crScopeBtn, L["Scope: %s"]:format(findLabel(CRAFT_SCOPES, crState.scope)), 104)
            crScopeBtn:SetActive(crState.scope ~= "mine")
            sizeChip(crTierBtn, findLabel(CRAFT_TIERS, crState.maxTier), 82)
            crTierBtn:SetActive(crState.maxTier ~= "B")
            sizeChip(crKnownChip, L["Known only"], 92)
            crKnownChip:SetActive(crState.knownOnly)
            sizeChip(crPosChip, L["Profitable only"], 96)
            crPosChip:SetActive(crState.positiveOnly)
            sizeChip(crSortBtn, crState.sortBy == "margin" and L["Sort: Margin %"] or L["Sort: Profit"], 108)
            colLeft:SetText(L["Recipe (Tier)"])
            col1:SetText(L["Profit"]); col1:SetWidth(92)
            col2:SetText(L["Margin"]); col2:SetWidth(68)
            col3:SetText(L["Cost"]); col3:SetWidth(86)
            rows = GameMarket.Crafts({
                scope = crState.scope,
                line = Core.char and Core.char.profession,
                maxTier = crState.maxTier,
                knownOnly = crState.knownOnly,
                positiveOnly = crState.positiveOnly,
                sortBy = crState.sortBy,
                query = crState.query,
                textOf = function(id) return Locales.Lower(Locales.Name("recipes", id)) end,
            })
        end

        local keep = false
        for _, r in ipairs(rows) do
            if r == selected then keep = true; break end
        end
        if not keep then selected = rows[1] end

        list:SetValues(rows, not selectionOnly)
        details:SetEntry(subTab, selected)
        if #rows == 0 then
            empty:SetText(summary.hasData
                and L["No matching opportunities for the current filters."]
                or L["No auction prices yet. Run a TSM scan at the Auction House to calculate profits and shuffles."])
        else
            empty:SetText("")
        end
    end

    view.Refresh = refresh
    view.SetSubTab = function(_, tab)
        if tab == "cd" or tab == "shuffle" or tab == "craft" then
            subTab = tab
            selected = nil
            refresh()
        end
    end
    return view
end
