local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Recipes, Levelling, Gather = PF.Engine.Recipes, PF.Engine.Levelling, PF.Engine.Gather
local Plan, Prices, Queue, TradeSkill =
    PF.Game.Plan, PF.Game.Prices, PF.Game.Queue, PF.Game.TradeSkill

local STAGE_W = 236 -- left rank-stages pane (Concept 3)
local ROUTE_W = 460 -- middle metro-route pane (Concept 5); right materials pane takes G.column = 348 (236+8+460+8+348 = 1060)
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local TOP_H = 66    -- summary + mode switches + 1-450 skill ruler across the full width; 66 + G.gap(8) = 74 -> 464 px panes
local RULER_Y = -35
local AHEAD = { 0.29, 0.235, 0.13 } -- route line past what bags + bank already cover
local GATHER_COLOR = { 0.30, 0.78, 0.66 }

local money = UI.Money

-- What a step is about, for its color on the ruler and its mark in the list.
local function kindOf(step)
    if step.gap then return step._line == 186 and "gather" or "gap" end
    if step.tool then return "tool" end
    local profit, guessed = Prices.Profit(step.recipe)
    if profit and profit > 0 and not guessed then return "profit" end
    if (step.learn or step.special) and not TradeSkill.Knows(step.recipe) then return "learn" end
    return "plain"
end

local function rankName(rank) return L[RANKS[rank.cap / 75]] end

-- Full-window 3-column Levelling workspace (Concepts 1 + 3 + 5):
--   Top: summary, By market / Wowhead mode buttons, Wowhead URL copy trigger, Use stock, ?, All materials, and 1-450 SkillRuler.
--   Left (224 px): 6 symmetrical Rank Stage cards (Apprentice 1-75 .. Grand Master 375-450) + overall readiness button.
--   Middle (472 px): Metro route with gold Sequential-Pool readiness line, inline opened step with reagents, and grey excluded recipes.
--   Right (348 px = G.column): Live materials checklist (for the active rank stage or the whole plan) with 3-color bars.
function UI.PlanPanel(parent, onOpen, onSelectProf)
    local view = CreateFrame("Frame", nil, parent)
    local craftView = CreateFrame("Frame", nil, view)
    craftView:SetAllPoints()
    local plan, line, lastLine, selected, selectedStage, stepReagents = {}, nil, nil, nil, nil, {}
    local gatherMode = false
    local refresh, list

    local gatherView = UI.GatherView(view, function()
        gatherMode = false
        refresh()
    end, function(craftLine)
        gatherMode = false
        if onSelectProf then onSelectProf(craftLine) else refresh() end
    end)
    gatherView:SetAllPoints()
    gatherView:Hide()

    local topBar = UI.Panel(craftView)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(TOP_H)
    local summary = UI.Text(topBar, "GameFontNormal", C.title)
    summary:SetPoint("TOPLEFT", 12, -11)
    local cost = UI.Text(topBar, "GameFontHighlight", C.text)
    cost:SetPoint("LEFT", summary, "RIGHT", 10, 0)

    local wowheadPopup = UI.WowheadCopyBox(craftView)
    wowheadPopup:SetPoint("TOP", topBar, "BOTTOM", 0, -4)
    view:HookScript("OnHide", function() wowheadPopup:Hide() end)

    local shopBtn = UI.Button(topBar, 124, function()
        if line and line ~= UI.FAVOURITES then UI.OpenPlanShopping(line, selectedStage) end
    end)
    shopBtn:SetPoint("TOPRIGHT", -8, -6)
    local infoBtn = UI.PlanInfoButton(topBar)
    infoBtn:SetPoint("RIGHT", shopBtn, "LEFT", -G.space, 0)
    local stockBtn = UI.Button(topBar, 88, function()
        Core.SetOption("planUseStock", not Core.Option("planUseStock"))
    end)
    stockBtn:SetPoint("RIGHT", infoBtn, "LEFT", -G.space, 0)
    local gatherBtn = UI.Button(topBar, 58, function()
        gatherMode = true
        wowheadPopup:Hide()
        refresh()
    end)
    gatherBtn:SetPoint("RIGHT", stockBtn, "LEFT", -G.space, 0)
    local urlBtn = UI.Button(topBar, 70, function()
        if line and line ~= UI.FAVOURITES then
            wowheadPopup:ToggleFor(line)
            refresh()
        end
    end)
    urlBtn:SetPoint("RIGHT", gatherBtn, "LEFT", -G.space, 0)
    urlBtn:HookScript("OnEnter", function(self)
        local url = line and Levelling.GuideUrl(line, Locales.Language())
        if url then
            GameTooltip:AddLine(url, unpack(C.title))
            GameTooltip:Show()
        end
    end)
    local fishBtn = UI.Button(topBar, 82, function() Core.SetOption("planMode", "fish") end)
    fishBtn:SetPoint("RIGHT", urlBtn, "LEFT", -G.space, 0)
    local wowheadBtn = UI.Button(topBar, 74, function() Core.SetOption("planMode", "wowhead") end)
    local marketBtn = UI.Button(topBar, 82, function() Core.SetOption("planMode", "cheap") end)
    marketBtn:SetPoint("RIGHT", wowheadBtn, "LEFT", -G.space, 0)

    local ruler = UI.SkillRuler(topBar, kindOf, function(step)
        if selectedStage and step._stage ~= selectedStage then selectedStage = step._stage end
        selected = step
        refresh()
        list:Reveal(step)
    end)
    ruler:SetPoint("TOPLEFT", 12, RULER_Y)
    ruler:SetPoint("TOPRIGHT", -12, RULER_Y)

    -- Column 1 (Left): 6 Rank Stage cards + overall readiness / Whole plan button.
    local stagePane = UI.Panel(craftView)
    stagePane:SetPoint("TOPLEFT", 0, -(TOP_H + G.gap))
    stagePane:SetPoint("BOTTOMLEFT", 0, 0)
    stagePane:SetWidth(STAGE_W)
    local rankCards = UI.RankCards(stagePane, function(stage)
        selectedStage = stage
        refresh()
    end)

    -- Column 2 (Middle): Metro route timeline with opened step & excluded recipes.
    local routePane = UI.Panel(craftView)
    routePane:SetPoint("TOPLEFT", stagePane, "TOPRIGHT", G.gap, 0)
    routePane:SetPoint("BOTTOMLEFT", stagePane, "BOTTOMRIGHT", G.gap, 0)
    routePane:SetWidth(ROUTE_W)

    local routeTitle = UI.Text(routePane, "GameFontNormal", C.title)
    routeTitle:SetPoint("TOPLEFT", 12, -10)
    local keys = {}
    for i, mark in ipairs({ { "Learn", C.vendor, "learn" }, { "Keep", C.text, "for later" }, { "Craft", C.craft, "tool" } }) do
        local icon = routePane:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(MEDIA .. mark[1])
        icon:SetVertexColor(unpack(mark[2]))
        icon:SetWidth(12)
        icon:SetHeight(12)
        keys[i] = { icon = icon, text = UI.Text(routePane, nil, C.muted), word = mark[3] }
    end
    local profitKey = UI.Text(routePane, nil, C.enough)

    local function badge(row, file, color, number)
        UI.Toggle(row.badge, file ~= nil)
        if file then
            row.badge:SetTexture(MEDIA .. file)
            row.badge:SetVertexColor(unpack(color))
        end
        row.badgeText:SetText(number and tostring(number) or "")
    end

    list = UI.List(routePane, function(row)
        row.tl = UI.TimelineNode(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 32, 0)
        row.count = UI.Text(row, nil, C.muted, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.range = UI.Text(row, nil, C.text, "RIGHT")
        row.range:SetPoint("RIGHT", -50, 0)
        row.badge = row:CreateTexture(nil, "ARTWORK")
        row.badge:SetWidth(14)
        row.badge:SetHeight(14)
        row.badge:SetPoint("CENTER", row, "RIGHT", -142, 0)
        row.badgeText = UI.Text(row, nil, C.muted)
        row.badgeText:SetPoint("LEFT", row, "RIGHT", -133, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", UI.ShowPlanStepTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, step)
        local idx, pos, lastPos = step._index, step._pos, list.lastPos or 0
        UI.Toggle(row.icon, step.recipe ~= nil or step.excluded ~= nil or step.item ~= nil)
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", step.detail and 52 or 32, 0)
        row.icon:SetDesaturated(false)
        row.name:ClearAllPoints()
        row.range:ClearAllPoints()
        row.range:SetPoint("RIGHT", -50, 0)
        row.range:SetWidth(66)
        row.count:SetText("")
        row.range:SetText("")
        badge(row)
        if step.detail then
            local openedIdx, openedPos, covered = step.detail._index, step.detail._pos or 0, list.covered or 0
            local down = openedPos < lastPos and (openedIdx < covered and C.title or AHEAD) or nil
            row.tl:Set(down and { top = true, bottom = true, topColor = down, bottomColor = down, node = false } or nil)
            row.mark:SetVertexColor(1, 0.75, 0.25, 0.10)
            row.name:SetPoint("RIGHT", -60, 0)
            if step.item then
                UI.SetIcon(row.icon, PF.Data.items[step.item][1])
                row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
                row.name:SetText(UI.ItemName(step.item))
                row.name:SetTextColor(unpack(C.text))
                local p = PF.Game.Bags.PhysicalAmounts(step.item)
                local near, all = p.bags + p.bank, p.bags + p.bank + p.others
                row.count:SetText(math.min(all, step.need) .. " / " .. step.need)
                row.count:SetTextColor(unpack(near >= step.need and C.enough or all >= step.need and C.others or C.short))
            else
                row.name:SetPoint("LEFT", 52, 0)
                row.name:SetPoint("RIGHT", -6, 0)
                row.name:SetText(step.text)
                row.name:SetTextColor(unpack(C.muted))
            end
            return
        end
        if idx and pos then
            local covered = list.covered or 0
            local up = pos > 1 and (idx <= covered and C.title or AHEAD) or nil
            local down = pos < lastPos and (idx < covered and C.title or AHEAD) or nil
            local node = { top = up ~= nil, bottom = down ~= nil, topColor = up, bottomColor = down }
            if step.rank then
                node.shape, node.rim = "diamond", C.title
                node.core = idx <= covered and C.title or nil
            elseif step.gap then
                node.rim = step._line == 186 and GATHER_COLOR or C.short
            else
                local kind = kindOf(step)
                node.rim = step == selected and C.activeEdge or kind == "tool" and C.craft or idx <= covered and C.title or C.buttonText
                node.core = idx <= covered and C.title or nil
            end
            row.tl:Set(node)
        elseif step.excluded then
            row.tl:Set({ rim = C.muted, core = { 0.30, 0.28, 0.25 } })
        else
            row.tl:Set(nil)
        end
        if step.heading then
            row.name:SetPoint("LEFT", 10, 0)
            row.name:SetPoint("RIGHT", -6, 0)
            row.name:SetText(L["Excluded recipes"])
            row.name:SetTextColor(unpack(C.muted))
        elseif step.excluded then
            UI.SetIcon(row.icon, Recipes.Icon(step.excluded))
            row.icon:SetDesaturated(true)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", -154, 0)
            row.name:SetText((Locales.Name("recipes", step.excluded)))
            row.name:SetTextColor(unpack(C.muted))
            row.count:SetText(L["excluded"])
        elseif step.rank then
            local first = UI.TrainersForRank(step.rank)[1]
            local level = step.rank.level > 0 and ", " .. L["lvl %d"]:format(step.rank.level) or ""
            row.count:SetText(money(step.rank.price))
            row.count:SetTextColor(unpack(C.text))
            row.range:ClearAllPoints()
            row.range:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            row.name:SetPoint("LEFT", 32, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            row.name:SetText(rankName(step.rank) .. UI.Paint("  " .. L["up to %d"]:format(step.rank.cap) .. level, C.muted))
            row.name:SetTextColor(unpack(C.title))
            row.range:SetWidth(0)
            row.range:SetText(first and first.where or "")
            local countW = math.ceil(row.count:GetStringWidth()) + 14
            local avail = math.max(120, (row:GetWidth() or (ROUTE_W - 2 * G.margin - 12)) - 32 - countW - 8)
            local nameW = math.ceil(row.name:GetStringWidth()) + 4
            local whereW = math.ceil(row.range:GetStringWidth()) + 4
            row.range:SetWidth(math.min(whereW, math.max(66, avail - nameW)))
            row.range:SetTextColor(unpack(C.muted))
        elseif step.gap then
            row.name:SetPoint("LEFT", 32, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            local miningNodes = step._line == 186 and Gather.MiningGapNodes(step.from, step.to, PF.Game.Character.Side()) or nil
            if miningNodes then
                local names = {}
                for i = 1, math.min(#miningNodes.objs, 3) do table.insert(names, (Locales.Name("objects", miningNodes.objs[i].obj))) end
                row.name:SetText(L["Mine: %s"]:format(table.concat(names, ", ")))
                row.name:SetTextColor(unpack(C.enough))
                row.range:SetText(step.from .. "–" .. step.to)
                row.range:SetTextColor(unpack(GATHER_COLOR))
            else
                row.name:SetText(L["No recipe gives skill here"])
                row.name:SetTextColor(unpack(C.short))
                row.range:SetText(step.from .. "–" .. step.to)
                row.range:SetTextColor(unpack(C.short))
            end
        else
            UI.SetIcon(row.icon, Recipes.Icon(step.recipe))
            row.icon:SetDesaturated(false)
            local kind = kindOf(step)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", -154, 0)
            row.name:SetText((Locales.Name("recipes", step.recipe)))
            row.name:SetTextColor(unpack(kind == "tool" and C.craft or kind == "profit" and C.enough
                or kind == "learn" and C.vendor or C.text))
            if step.tool then
                badge(row, "Craft", C.craft)
            elseif step.save and step.save > 0 then
                badge(row, "Keep", C.text, step.save)
            elseif kind == "learn" then
                badge(row, "Learn", C.vendor)
            end
            row.range:SetText(step.from and (step.from .. "–" .. step.to) or "")
            row.range:SetTextColor(unpack(C.text))
            row.count:SetText("x" .. (step.crafts or 1))
            row.count:SetTextColor(unpack(C.muted))
        end
        if step == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.20) end
    end, function(step)
        if step.heading then return end
        if step.detail then
            if step.item and not UI.LinkItem(step.item) then
                local maker = Recipes.Maker(step.item)
                if maker then onOpen(maker) end
            end
            return
        end
        if step.recipe and UI.LinkRecipe(step.recipe) then return end
        selected = step
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -32)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 40)
    local empty = UI.Lines(list, ROUTE_W - 60, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -60)

    local excludeBtn = UI.Button(routePane, 96, function()
        if selected.excluded then Plan.Restore(line, selected.excluded) else Plan.Exclude(line, selected.recipe) end
    end)
    local returnBtn = UI.Button(routePane, 92, function() Plan.Restore(line) end)
    local showBtn = UI.Button(routePane, 108, function() onOpen(selected.recipe or selected.excluded) end)
    local addBtn = UI.Button(routePane, 148, function() Queue.Add(selected.recipe, selected.crafts) end)
    local actionRow = { excludeBtn, returnBtn, showBtn, addBtn }

    -- Column 3 (Right, G.column = 348 px): Live Materials Checklist (for the active rank stage or full plan).
    local rightPane = UI.Panel(craftView)
    rightPane:SetPoint("TOPLEFT", routePane, "TOPRIGHT", G.gap, 0)
    rightPane:SetPoint("BOTTOMRIGHT", 0, 0)

    local matTitle = UI.Text(rightPane, "GameFontNormal", C.title)
    matTitle:SetPoint("TOPLEFT", 12, -10)
    local matHint = UI.Text(rightPane, nil, C.muted, "RIGHT")
    matHint:SetPoint("TOPRIGHT", -12, -11)

    local matList = UI.MaterialsChecklist(rightPane, function(item) return stepReagents[item] == true end, onOpen)
    matList:SetPoint("TOPLEFT", G.margin, -32)
    matList:SetPoint("BOTTOMRIGHT", -G.margin, 32)
    local matEmpty = UI.Lines(matList, G.inner - 24, nil, C.muted, "CENTER")
    matEmpty:SetPoint("TOP", 0, -60)
    local matLegend = UI.PlaceLegend(rightPane, G.margin + 8, 10, G.inner - 8, { "bags", "bank", "others", "vendor" })

    function refresh()
        line = Core.char.profession
        if line ~= lastLine then
            lastLine, selectedStage, gatherMode = line, nil, false
            if wowheadPopup:IsShown() then wowheadPopup:Open(line) end
        end
        UI.Toggle(craftView, not gatherMode)
        UI.Toggle(gatherView, gatherMode)
        if gatherMode then
            gatherView:Refresh()
            return
        end
        local state = line ~= UI.FAVOURITES and TradeSkill.State(line)
        local from = state and state.rank or 1
        plan = line ~= UI.FAVOURITES and Plan.For(line) or {}
        for i, s in ipairs(plan) do s._index, s._pos, s._line = i, nil, line end

        if selectedStage and (#plan == 0 or from >= selectedStage * 75) then
            selectedStage = nil
        end

        local covered, stages = Plan.Coverage(plan)
        local stageSteps = Plan.StageSteps(plan, selectedStage)
        local values = {}
        for pos, step in ipairs(stageSteps) do
            step._pos = pos
            values[pos] = step
        end
        list.lastPos, list.covered = #stageSteps, covered

        local excluded = {}
        for recipe in pairs(line ~= UI.FAVOURITES and Core.char.excluded[line] or {}) do
            table.insert(excluded, { excluded = recipe, name = (Locales.Name("recipes", recipe)) })
        end
        table.sort(excluded, function(a, b) return a.name < b.name end)
        if #excluded > 0 then table.insert(values, { heading = true }) end
        for _, entry in ipairs(excluded) do table.insert(values, entry) end

        local found, first
        for _, step in ipairs(values) do
            if selected and selected.excluded and step.excluded == selected.excluded then selected = step end
            found = found or step == selected
            first = first or (step.recipe or step.gap or step.rank) and step
        end
        if not found then selected = first end

        if selected and selected.recipe then
            local at
            for i, step in ipairs(values) do if step == selected then at = i; break end end
            if at then
                local parts = {}
                if selected.learn then table.insert(parts, UI.Paint(L["Learn first: %s"]:format(money(selected.learn)), C.vendor)) end
                if selected.special then table.insert(parts, UI.Paint(L["Learn first, for a special currency"], C.vendor)) end
                table.insert(parts, L["Costs: %s"]:format(money(selected.cost or 0)))
                if selected.save and selected.save > 0 then table.insert(parts, L["Keep %d for later steps"]:format(selected.save)) end
                local rows = { { detail = selected, text = table.concat(parts, "   ") } }
                local fishHint = Gather.RecipeFishHint(selected.recipe, PF.Game.Character.Side())
                if fishHint and #fishHint.zones > 0 then
                    local zn = {}
                    for _, z in ipairs(fishHint.zones) do table.insert(zn, (Locales.Name("places", z))) end
                    table.insert(rows, { detail = selected, text = UI.Paint(L["%s (%d): %s"]:format(Locales.Name("professions", 356), fishHint.skill, table.concat(zn, ", ")), C.enough) })
                end
                for item, count in Recipes.Reagents(selected.recipe) do
                    table.insert(rows, { detail = selected, item = item, need = count * (selected.crafts or 1) })
                end
                for i, entry in ipairs(rows) do table.insert(values, at + i, entry) end
            end
        elseif selected and selected.gap and line == 186 then
            local at, miningNodes = nil, Gather.MiningGapNodes(selected.from, selected.to, PF.Game.Character.Side())
            for i, step in ipairs(values) do if step == selected then at = i; break end end
            if at and miningNodes and #miningNodes.zones > 0 then
                local zn = {}
                for _, z in ipairs(miningNodes.zones) do table.insert(zn, (Locales.Name("places", z))) end
                table.insert(values, at + 1, { detail = selected, text = UI.Paint(L["Best farming zones"] .. ": " .. table.concat(zn, ", "), C.enough) })
            end
        end

        wipe(stepReagents)
        if selected and selected.recipe then
            for item in Recipes.Reagents(selected.recipe) do stepReagents[item] = true end
        end

        local hasPlan = #plan > 0 and line ~= UI.FAVOURITES
        local fullReady, fullTotal = 0, 0
        local checklist = {}
        if hasPlan then
            local fullItems
            fullItems, fullReady, fullTotal = Plan.Checklist(line)
            checklist = selectedStage and (Plan.Checklist(line, selectedStage)) or fullItems
        end
        rankCards:Set(hasPlan, from, stages, selectedStage, fullReady, fullTotal)

        local rawMode = Core.Option("planMode") or "cheap"
        local isFish = rawMode == "fish" and line == 185
        local wowhead = not isFish and (rawMode == "wowhead" or rawMode == "fast")
        cost:SetText("")
        if line == UI.FAVOURITES then
            summary:SetText(L["Choose a profession to see its plan."])
            empty:SetText(L["Choose a profession to see its plan."])
            matEmpty:SetText("")
        elseif #plan == 0 then
            summary:SetText(L["The profession is at its top."])
            empty:SetText(L["The profession is at its top."])
            matEmpty:SetText(L["Everything for the plan is in the bags."])
        else
            local total = Levelling.Total(plan)
            local auction = Prices.HasAuctionData()
            local stale = auction and Prices.IsScanStale()
            summary:SetText(L["Skill %d to 450"]:format(from))
            local priceTag = isFish and "" or (auction and (UI.Paint(L[", auction prices"], C.muted) .. (stale and UI.Paint(L[" (old scan)"], C.vendor) or ""))
                or UI.Paint(L[", rough prices"], C.muted))
            local modeTag = isFish and UI.Paint(L[", + Fishing"], C.enough) or wowhead and UI.Paint(L[", Wowhead guide"], C.title) or ""
            cost:SetText((total >= 0 and L["about %s"] or L["profit about %s"]):format(money(math.abs(total))) .. modeTag .. priceTag)
            empty:SetText("")
            matEmpty:SetText(#checklist == 0 and L["Everything for the plan is in the bags."] or "")
        end

        marketBtn.label:SetText(L["By market"])
        marketBtn.hint = L["Cheapest route for Warmane market prices and reagent availability"]
        marketBtn:SetWidth(math.max(74, marketBtn.label:GetStringWidth() + 16))
        marketBtn:SetActive(not wowhead and not isFish)

        wowheadBtn.label:SetText("Wowhead")
        wowheadBtn.hint = L["Follow the classic WotLK 1-450 Wowhead guide recipes"]
        wowheadBtn:SetWidth(math.max(72, wowheadBtn.label:GetStringWidth() + 16))
        wowheadBtn:SetActive(wowhead)

        local showFish = hasPlan and line == 185
        fishBtn.label:SetText(L["+ Fishing"])
        fishBtn.hint = L["Fish-only Cooking 1-450 route paired with Fishing (0g raw fish)"]
        fishBtn:SetWidth(math.max(76, fishBtn.label:GetStringWidth() + 16))
        fishBtn:SetActive(isFish)
        wowheadBtn:ClearAllPoints()
        wowheadBtn:SetPoint("RIGHT", showFish and fishBtn or urlBtn, "LEFT", -G.space, 0)

        local hasGuideUrl = line ~= UI.FAVOURITES and Levelling.GuideUrl(line, Locales.Language()) ~= nil
        urlBtn.label:SetText(L["Guide link"])
        urlBtn.hint = L["Copy the Wowhead 1-450 guide link for this profession"]
        urlBtn:SetWidth(math.max(62, urlBtn.label:GetStringWidth() + 16))
        urlBtn:SetActive(wowheadPopup:IsShown())

        gatherBtn.label:SetText(L["Gather"])
        gatherBtn.hint = L["Levelling 1-450 for Herbalism, Skinning and Fishing"]
        gatherBtn:SetWidth(math.max(54, gatherBtn.label:GetStringWidth() + 16))
        gatherBtn:SetActive(false)
        gatherBtn:ClearAllPoints()
        gatherBtn:SetPoint("RIGHT", hasPlan and stockBtn or shopBtn, hasPlan and "LEFT" or "RIGHT", hasPlan and -G.space or 0, 0)

        stockBtn.label:SetText(L["Use stock"])
        stockBtn.hint = L["Use reagents already in bags and bank first"]
        stockBtn:SetWidth(math.max(82, stockBtn.label:GetStringWidth() + 16))
        stockBtn:SetActive(Core.Option("planUseStock") == true)
        infoBtn:Refresh()
        shopBtn.label:SetText(L["All materials"])
        shopBtn.hint = L["Open compact shopping window for merchant, bank or auction"]
        shopBtn:SetWidth(math.max(114, shopBtn.label:GetStringWidth() + 18))

        UI.Toggle(marketBtn, hasPlan)
        UI.Toggle(wowheadBtn, hasPlan)
        UI.Toggle(fishBtn, showFish)
        UI.Toggle(urlBtn, hasGuideUrl)
        UI.Toggle(gatherBtn, true)
        UI.Toggle(stockBtn, hasPlan)
        UI.Toggle(infoBtn, hasPlan)
        UI.Toggle(shopBtn, hasPlan)

        if selectedStage then
            routeTitle:SetText(L["Stage: %s"]:format(L[RANKS[selectedStage]]))
        else
            routeTitle:SetText(L["Levelling path"])
        end
        local right = -12
        for i = #keys, 1, -1 do
            local key = keys[i]
            key.text:SetText(L[key.word])
            key.text:ClearAllPoints()
            key.text:SetPoint("TOPRIGHT", right, -11)
            key.icon:ClearAllPoints()
            key.icon:SetPoint("RIGHT", key.text, "LEFT", -3, 0)
            right = right - key.text:GetStringWidth() - 3 - 12 - 10
        end
        profitKey:SetText(Prices.HasAuctionData() and L["sells with profit"] or "")
        local roomLeft = ROUTE_W + right - (12 + routeTitle:GetStringWidth() + 16)
        if profitKey:GetText() ~= "" and profitKey:GetStringWidth() <= roomLeft then
            profitKey:ClearAllPoints()
            profitKey:SetPoint("TOPRIGHT", right, -11)
            profitKey:Show()
        else
            profitKey:Hide()
        end

        UI.Toggle(ruler, #plan > 0)
        ruler:Set(plan, from, selected, selectedStage)
        matTitle:SetText(selectedStage and L["Stage materials"] or L["Plan materials"])
        matHint:SetText(selected and selected.recipe and L["Highlighted: step"] or "")
        matLegend(math.max(280, rightPane:GetWidth() - 2 * G.margin - 8))

        list:SetValues(values, true)
        matList:SetValues(checklist, true)

        local usable = selected ~= nil and selected.recipe ~= nil
        local back = selected ~= nil and selected.excluded ~= nil
        excludeBtn.label:SetText(back and L["Return recipe"] or L["Exclude"])
        excludeBtn.hint = back and L["Plan with this recipe again"] or L["Plan without this recipe"]
        excludeBtn:SetUsable(back or usable and not selected.tool)
        returnBtn.label:SetText(L["Return: %d"]:format(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) or 0))
        returnBtn:SetUsable(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) > 0)
        showBtn.label:SetText(L["Show recipe"])
        showBtn:SetUsable(usable or back)
        addBtn.label:SetText(usable and L["Step to the queue: %d"]:format(selected.crafts) or L["Step to the queue"])
        addBtn:SetUsable(usable)
        UI.FitRow(actionRow, ROUTE_W - 2 * G.margin)
        local bx = G.margin
        for _, b in ipairs(actionRow) do
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", bx, G.lower)
            bx = bx + b:GetWidth() + G.space
        end
    end
    view.Refresh = refresh
    return view
end
