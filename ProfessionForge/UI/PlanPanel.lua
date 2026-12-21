local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Recipes, Levelling = PF.Engine.Recipes, PF.Engine.Levelling
local Plan, Prices, Queue, Character, TradeSkill, Shopping =
    PF.Game.Plan, PF.Game.Prices, PF.Game.Queue, PF.Game.Character, PF.Game.TradeSkill, PF.Game.Shopping

local FLAT = "Interface\\Buttons\\WHITE8X8"
local MAX_TRAINERS = 6
local LEFT_W = 592 -- left progression timeline pane; right materials checklist takes the rest (~460 px)
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local TOP_H = 68                      -- the summary in one line, under it the skill ruler across the whole width
local RULER_Y = -36
local AHEAD = { 0.29, 0.235, 0.13 } -- the line of the route past what the bags already cover

local money = UI.Money

-- What a step is about, for its color on the ruler and its mark in the list.
local function kindOf(step)
    if step.gap then return "gap" end
    if step.tool then return "tool" end
    local profit, guessed = Prices.Profit(step.recipe)
    if profit and profit > 0 and not guessed then return "profit" end
    if (step.learn or step.special) and not TradeSkill.Knows(step.recipe) then return "learn" end
    return "plain"
end

-- A rank of a profession by its maximum skill.
local function rankName(rank) return L[RANKS[rank.cap / 75]] end

local function placeOf(at)
    if not at or not at[1] then return L["place unknown"] end
    local name = Locales.Name("places", at[1])
    if at[2] then return string.format("%s %.0f, %.0f", name, at[2], at[3]) end
    return at[5] and L["%s and elsewhere"]:format(name) or name
end

-- One trainer per zone for the character's side, current zone first.
local function trainersForRank(rank)
    local npcs = Levelling.RankTrainers(rank, Character.Side())
    local here, byZone, list = GetRealZoneText(), {}, {}
    for _, npc in ipairs(npcs) do
        local at = PF.Data.npcs[npc]
        local zone = at and at[1] or 0
        if not byZone[zone] then
            local name, where = Locales.Name("npcs", npc), placeOf(at)
            local near = zone ~= 0 and Locales.MatchesClient() and Locales.Name("places", zone) == here
            byZone[zone] = { name = name, where = where, order = (near and "0" or "1") .. where .. name }
            table.insert(list, byZone[zone])
        end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end

local function showStepTooltip(row)
    local step = row.value
    if not step or step.heading then return end
    if step.detail then
        if step.item then UI.ShowReagentTooltip(row, step.item) end
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if step.excluded then
        GameTooltip:SetText((Locales.Name("recipes", step.excluded)), unpack(C.muted))
        GameTooltip:AddLine(L["Excluded from the plan"], 1, 1, 1)
    elseif step.rank then
        GameTooltip:SetText(L["Trainer: %s"]:format(rankName(step.rank)), unpack(C.title))
        GameTooltip:AddLine(L["Skill up to %d"]:format(step.rank.cap), 1, 1, 1)
        local req = step.rank.level > 0
            and L["Needs skill %d and character level %d"]:format(step.rank.skill, step.rank.level)
            or L["Needs skill %d"]:format(step.rank.skill)
        GameTooltip:AddLine(req, 1, 1, 1)
        GameTooltip:AddLine(L["Price: %s"]:format(money(step.rank.price)), 1, 1, 1)
        local trainers = trainersForRank(step.rank)
        if #trainers > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Trainers:"], unpack(C.title))
            for i = 1, math.min(#trainers, MAX_TRAINERS) do
                GameTooltip:AddDoubleLine(trainers[i].name, trainers[i].where, 1, 1, 1, 0.7, 0.7, 0.7)
            end
            if #trainers > MAX_TRAINERS then
                GameTooltip:AddLine(L["and %d more"]:format(#trainers - MAX_TRAINERS), 0.7, 0.7, 0.7)
            end
        end
    elseif step.gap then
        GameTooltip:SetText(L["No recipe gives skill here"], unpack(C.short))
        GameTooltip:AddLine(L["Recipes from drops, quests and reputation are not in the plan."], 1, 1, 1, true)
    else
        GameTooltip:SetText((Locales.Name("recipes", step.recipe)), unpack(C.title))
        if step.tool then
            GameTooltip:AddLine(L["Required tool for the following steps"], unpack(C.craft))
        end
        if step.from then
            GameTooltip:AddLine(L["Skill %d-%d, about %d crafts"]:format(step.from, step.to, step.crafts), 1, 1, 1)
        else
            GameTooltip:AddLine(L["1 craft"], 1, 1, 1)
        end
        GameTooltip:AddLine(L["Costs: %s"]:format(money(step.cost)), 1, 1, 1)
        if step.learn then GameTooltip:AddLine(L["Learn first: %s"]:format(money(step.learn)), unpack(C.vendor)) end
        if step.special then GameTooltip:AddLine(L["Learn first, for a special currency"], unpack(C.vendor)) end
        if step.save and step.save > 0 then
            GameTooltip:AddLine(L["Keep %d for later steps"]:format(step.save), unpack(C.title))
        end
        if step.used and #step.used > 0 then
            local parts = {}
            for _, u in ipairs(step.used) do table.insert(parts, UI.ItemName(u.item) .. " x" .. u.count) end
            GameTooltip:AddLine(L["Uses from earlier steps: %s"]:format(table.concat(parts, ", ")), unpack(C.enough))
        end
        local profit, guessed = Prices.Profit(step.recipe)
        if profit and profit > 0 and not guessed then
            GameTooltip:AddLine(L["Sells at the auction with profit: %s"]:format(money(profit)), unpack(C.enough))
        end
        if #step.others > 0 then
            local names = {}
            for _, id in ipairs(step.others) do table.insert(names, (Locales.Name("recipes", id))) end
            GameTooltip:AddLine(L["Also fit: %s"]:format(table.concat(names, ", ")), 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end

-- Full-window Levelling workspace:
--   Top: the cost, the skill ruler and the readiness of the materials.
--   Left: the route as a line with a square for each step and a diamond for each rank. The line is gold as far as
--   the bags already hold everything; excluded recipes stay at the end in grey and can be returned one by one.
--   Right: the materials of the whole plan.
-- onOpen(recipe) opens the recipe in Craft mode.
function UI.PlanPanel(parent, onOpen)
    local view = CreateFrame("Frame", nil, parent)
    local plan, line, selected, stepReagents = {}, nil, nil, {}
    local refresh, list

    local topBar = UI.Panel(view)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(TOP_H)
    local summary = UI.Text(topBar, "GameFontNormal", C.title)
    summary:SetPoint("TOPLEFT", 12, -11)
    local cost = UI.Text(topBar, "GameFontHighlight", C.text)
    cost:SetPoint("LEFT", summary, "RIGHT", 12, 0)
    local shopBtn = UI.Button(topBar, 148, function()
        if line and line ~= UI.FAVOURITES then UI.OpenPlanShopping(line) end
    end)
    shopBtn:SetPoint("TOPRIGHT", -8, -5)
    local readiness = UI.Text(topBar, "GameFontNormal", C.title, "RIGHT")
    readiness:SetPoint("RIGHT", shopBtn, "LEFT", -10, 0)
    local infoBtn = UI.PlanInfoButton(topBar)
    infoBtn:SetPoint("RIGHT", readiness, "LEFT", -10, 0)
    local stockBtn = UI.Button(topBar, 88, function()
        Core.SetOption("planUseStock", not Core.Option("planUseStock"))
    end)
    stockBtn:SetPoint("RIGHT", infoBtn, "LEFT", -G.space, 0)
    local modeBtn = UI.Button(topBar, 92, function()
        Core.SetOption("planMode", Core.Option("planMode") == "fast" and "cheap" or "fast")
    end)
    modeBtn:SetPoint("RIGHT", stockBtn, "LEFT", -G.space, 0)
    local ruler = UI.SkillRuler(topBar, kindOf, function(step)
        selected = step
        refresh()
        list:Reveal(step)
    end)
    ruler:SetPoint("TOPLEFT", 12, RULER_Y)
    ruler:SetPoint("TOPRIGHT", -12, RULER_Y)

    local leftPane = UI.Panel(view)
    leftPane:SetPoint("TOPLEFT", 0, -(TOP_H + 6))
    leftPane:SetPoint("BOTTOMLEFT", 0, 0)
    leftPane:SetWidth(LEFT_W)

    local routeTitle = UI.Text(leftPane, "GameFontNormal", C.title)
    routeTitle:SetPoint("TOPLEFT", 12, -10)
    -- The key of the marks, laid out from the right in refresh.
    local keys = {}
    for i, mark in ipairs({ { "Learn", C.vendor, "learn" }, { "Keep", C.text, "keep for later" }, { "Craft", C.craft, "tool" } }) do
        local icon = leftPane:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(MEDIA .. mark[1])
        icon:SetVertexColor(unpack(mark[2]))
        icon:SetWidth(12)
        icon:SetHeight(12)
        keys[i] = { icon = icon, text = UI.Text(leftPane, nil, C.muted), word = mark[3] }
    end
    local profitKey = UI.Text(leftPane, nil, C.enough)

    -- The mark of a step: an icon and, for "keep", how many.
    local function badge(row, file, color, number)
        UI.Toggle(row.badge, file ~= nil)
        if file then
            row.badge:SetTexture(MEDIA .. file)
            row.badge:SetVertexColor(unpack(color))
        end
        row.badgeText:SetText(number and tostring(number) or "")
    end

    list = UI.List(leftPane, function(row)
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
        row.badge:SetPoint("CENTER", row, "RIGHT", -158, 0)
        row.badgeText = UI.Text(row, nil, C.muted)
        row.badgeText:SetPoint("LEFT", row, "RIGHT", -148, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", showStepTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, step)
        local idx, last = step._index, list.last or 0
        UI.Toggle(row.icon, step.recipe ~= nil or step.excluded ~= nil or step.item ~= nil)
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", step.detail and 52 or 32, 0)
        row.icon:SetDesaturated(false)
        row.name:ClearAllPoints()
        row.range:SetWidth(70)
        row.count:SetText("")
        row.range:SetText("")
        badge(row)
        if step.detail then
            -- The opened step: its line goes on through these rows to the next step.
            local opened, covered = step.detail._index, list.covered or 0
            local down = opened < last and (opened < covered and C.title or AHEAD) or nil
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
        if idx then
            -- Gold up to the first step whose materials are not all there yet.
            local covered = list.covered or 0
            local up = idx > 1 and (idx <= covered and C.title or AHEAD) or nil
            local down = idx < last and (idx < covered and C.title or AHEAD) or nil
            local node = { top = up ~= nil, bottom = down ~= nil, topColor = up, bottomColor = down }
            if step.rank then
                node.shape, node.rim = "diamond", C.title
                node.core = idx <= covered and C.title or nil
            elseif step.gap then
                node.rim = C.short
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
            row.name:SetPoint("RIGHT", -170, 0)
            row.name:SetText((Locales.Name("recipes", step.excluded)))
            row.name:SetTextColor(unpack(C.muted))
            row.count:SetText(L["excluded"])
        elseif step.rank then
            local first = trainersForRank(step.rank)[1]
            local level = step.rank.level > 0 and ", " .. L["level %d"]:format(step.rank.level) or ""
            row.name:SetPoint("LEFT", 32, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            row.name:SetText(rankName(step.rank) .. UI.Paint("  " .. L["up to %d"]:format(step.rank.cap) .. level, C.muted))
            row.name:SetTextColor(unpack(C.title))
            row.range:SetWidth(230)
            row.range:SetText(first and first.where or "")
            row.range:SetTextColor(unpack(C.muted))
            row.count:SetText(money(step.rank.price))
            row.count:SetTextColor(unpack(C.text))
        elseif step.gap then
            row.name:SetPoint("LEFT", 32, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            row.name:SetText(L["No recipe gives skill here"])
            row.name:SetTextColor(unpack(C.short))
            row.range:SetText(step.from .. "–" .. step.to)
            row.range:SetTextColor(unpack(C.short))
        else
            UI.SetIcon(row.icon, Recipes.Icon(step.recipe))
            row.icon:SetDesaturated(false)
            local kind = kindOf(step)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", -170, 0)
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
        if step.detail then -- a reagent of the opened step: a link, or its own recipe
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
    local empty = UI.Lines(list, LEFT_W - 60, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -60)

    -- Single clean bottom bar under the timeline. On an excluded recipe the first button returns it.
    local excludeBtn = UI.Button(leftPane, 100, function()
        if selected.excluded then Plan.Restore(line, selected.excluded) else Plan.Exclude(line, selected.recipe) end
    end)
    local returnBtn = UI.Button(leftPane, 100, function() Plan.Restore(line) end)
    local showBtn = UI.Button(leftPane, 110, function() onOpen(selected.recipe or selected.excluded) end)
    local addBtn = UI.Button(leftPane, 160, function() Queue.Add(selected.recipe, selected.crafts) end)
    local actionRow = { excludeBtn, returnBtn, showBtn, addBtn }

    -- Right pane: full live Materials Checklist (replaces cramped 3-line preview and 4th popup!).
    local rightPane = UI.Panel(view)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", G.gap, 0)
    rightPane:SetPoint("BOTTOMRIGHT", 0, 0)

    local matTitle = UI.Text(rightPane, "GameFontNormal", C.title)
    matTitle:SetPoint("TOPLEFT", 12, -10)
    local matHint = UI.Text(rightPane, nil, C.muted, "RIGHT")
    matHint:SetPoint("TOPRIGHT", -12, -11)

    local matList = UI.List(rightPane, function(row)
        -- A thin bar under the name: what the bags, the bank and the other characters hold of what the plan needs.
        row.track = row:CreateTexture(nil, "BORDER")
        row.track:SetTexture(FLAT)
        row.track:SetVertexColor(0.16, 0.13, 0.09, 1)
        row.track:SetHeight(2)
        row.track:SetPoint("BOTTOMLEFT", 28, 2)
        row.parts = {}
        for i, key in ipairs({ "enough", "bank", "others" }) do
            local part = row:CreateTexture(nil, "ARTWORK")
            part:SetTexture(FLAT)
            part:SetVertexColor(unpack(C[key]))
            part:SetHeight(2)
            row.parts[i] = part
        end
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.cells = UI.MaterialCells(row)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self) if self.value then UI.ShowReagentTooltip(self, self.value.item) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        UI.SetIcon(row.icon, PF.Data.items[entry.item][1])
        row.name:SetText(UI.ItemName(entry.item))
        row.name:SetTextColor(unpack(entry.ready and C.muted or C.text))
        local used = row.cells:Set(entry, 6)
        row.name:SetPoint("RIGHT", -used - 6, 0)
        local width = math.max(40, row:GetWidth() - 28 - 6)
        row.track:SetWidth(width)
        local x, left = 28, entry.need
        for i, count in ipairs({ entry.bags, entry.bank, entry.others }) do
            local part = math.min(count, left)
            left = left - part
            local w = entry.need > 0 and math.floor(part / entry.need * width + 0.5) or 0
            row.parts[i]:ClearAllPoints()
            row.parts[i]:SetPoint("BOTTOMLEFT", x, 2)
            row.parts[i]:SetWidth(math.max(1, w))
            UI.Toggle(row.parts[i], w > 0)
            x = x + w
        end
        if stepReagents[entry.item] then
            row.mark:SetVertexColor(1, 0.78, 0.28, 0.15)
        end
        row:SetAlpha(entry.ready and 0.72 or 1)
    end, function(entry)
        if UI.LinkItem(entry.item) then return end
        if Shopping.FillSearch(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item)) then
            Shopping.Search(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item))
            return
        end
        local maker = Recipes.Maker(entry.item)
        if maker then onOpen(maker) end
    end)
    matList:SetPoint("TOPLEFT", G.margin, -32)
    matList:SetPoint("BOTTOMRIGHT", -G.margin, 32)
    local matEmpty = UI.Lines(matList, 360, nil, C.muted, "CENTER")
    matEmpty:SetPoint("TOP", 0, -60)
    local matLegend = UI.PlaceLegend(rightPane, G.margin + 8, 10, 420, { "bags", "bank", "others", "vendor" })

    function refresh()
        line = Core.char.profession
        plan = line ~= UI.FAVOURITES and Plan.For(line) or {}
        for i, s in ipairs(plan) do s._index = i end

        -- The route, then the excluded recipes of this profession by name.
        local values, covered = {}, 0
        for i, step in ipairs(plan) do
            values[i] = step
            local ok = step.rank or step.recipe and TradeSkill.Knows(step.recipe) and Plan.StepReady(step)
            if ok and covered == i - 1 then covered = i end
        end
        list.last, list.covered = #plan, covered
        local excluded = {}
        for recipe in pairs(line ~= UI.FAVOURITES and Core.char.excluded[line] or {}) do
            table.insert(excluded, { excluded = recipe, name = (Locales.Name("recipes", recipe)) })
        end
        table.sort(excluded, function(a, b) return a.name < b.name end)
        if #excluded > 0 then table.insert(values, { heading = true }) end
        for _, entry in ipairs(excluded) do table.insert(values, entry) end

        local found, first
        for _, step in ipairs(values) do
            -- the rows of excluded recipes are made anew each time
            if selected and selected.excluded and step.excluded == selected.excluded then selected = step end
            found = found or step == selected
            first = first or step.recipe and step
        end
        if not found then selected = first end

        -- The selected step opens in the list: what it costs and asks for, then its reagents with what there is.
        if selected and selected.recipe then
            local at
            for i, step in ipairs(values) do if step == selected then at = i end end
            local parts = {}
            if selected.learn then table.insert(parts, UI.Paint(L["Learn first: %s"]:format(money(selected.learn)), C.vendor)) end
            if selected.special then table.insert(parts, UI.Paint(L["Learn first, for a special currency"], C.vendor)) end
            table.insert(parts, L["Costs: %s"]:format(money(selected.cost or 0)))
            if selected.save and selected.save > 0 then table.insert(parts, L["Keep %d for later steps"]:format(selected.save)) end
            local rows = { { detail = selected, text = table.concat(parts, "   ") } }
            for item, count in Recipes.Reagents(selected.recipe) do
                table.insert(rows, { detail = selected, item = item, need = count * (selected.crafts or 1) })
            end
            for i, entry in ipairs(rows) do table.insert(values, at + i, entry) end
        end

        wipe(stepReagents)
        if selected and selected.recipe then
            for item in Recipes.Reagents(selected.recipe) do stepReagents[item] = true end
        end

        local state = line ~= UI.FAVOURITES and TradeSkill.State(line)
        local checklist, readyCount, totalCount = {}, 0, 0
        if line ~= UI.FAVOURITES and #plan > 0 then
            checklist, readyCount, totalCount = Plan.Checklist(line)
        end

        local from = state and state.rank or 1
        cost:SetText("")
        if line == UI.FAVOURITES then
            summary:SetText(L["Choose a profession to see its plan."])
            readiness:SetText("")
            empty:SetText(L["Choose a profession to see its plan."])
            matEmpty:SetText("")
        elseif #plan == 0 then
            summary:SetText(L["The profession is at its top."])
            readiness:SetText("")
            empty:SetText(L["The profession is at its top."])
            matEmpty:SetText(L["Everything for the plan is in the bags."])
        else
            local total = Levelling.Total(plan)
            local fast = Core.Option("planMode") == "fast"
            local auction = not fast and Prices.HasAuctionData()
            local stale = auction and Prices.IsScanStale()
            summary:SetText(L["Skill %d to 450"]:format(from))
            local tag = fast and UI.Paint(L[", fast route"], C.muted)
                or auction and (UI.Paint(L[", auction prices"], C.muted) .. (stale and UI.Paint(L[" (old scan)"], C.vendor) or ""))
                or UI.Paint(L[", rough prices"], C.muted)
            cost:SetText((total >= 0 and L["about %s"] or L["profit about %s"]):format(money(math.abs(total))) .. tag)
            readiness:SetText(L["Ready: %d / %d"]:format(readyCount, totalCount))
            readiness:SetTextColor(unpack(totalCount > 0 and readyCount == totalCount and C.enough or C.title))
            empty:SetText("")
            matEmpty:SetText(#checklist == 0 and L["Everything for the plan is in the bags."] or "")
        end

        local hasPlan = #plan > 0 and line ~= UI.FAVOURITES
        local fast = Core.Option("planMode") == "fast"
        modeBtn.label:SetText(fast and L["Fast"] or L["By market"])
        modeBtn.hint = L["Switch between cheapest market plan and fast guide-style plan"]
        modeBtn:SetWidth(math.max(82, modeBtn.label:GetStringWidth() + 16))
        modeBtn:SetActive(fast)
        stockBtn.label:SetText(L["Use stock"])
        stockBtn.hint = L["Use reagents already in bags and bank first"]
        stockBtn:SetWidth(math.max(82, stockBtn.label:GetStringWidth() + 16))
        stockBtn:SetActive(Core.Option("planUseStock") == true)
        infoBtn:Refresh()
        shopBtn.label:SetText(L["All materials"])
        shopBtn.hint = L["Open compact shopping window for merchant, bank or auction"]
        shopBtn:SetWidth(math.max(116, shopBtn.label:GetStringWidth() + 18))
        UI.Toggle(modeBtn, hasPlan)
        UI.Toggle(stockBtn, hasPlan)
        UI.Toggle(infoBtn, hasPlan)
        UI.Toggle(shopBtn, hasPlan)

        routeTitle:SetText(L["Levelling path"])
        -- The key from the right: green names when there are prices, then the marks.
        local right = -12
        profitKey:SetText(Prices.HasAuctionData() and L["sells with profit"] or "")
        profitKey:ClearAllPoints()
        profitKey:SetPoint("TOPRIGHT", right, -11)
        if profitKey:GetText() ~= "" then right = right - profitKey:GetStringWidth() - 12 end
        for i = #keys, 1, -1 do
            local key = keys[i]
            key.text:SetText(L[key.word])
            key.text:ClearAllPoints()
            key.text:SetPoint("TOPRIGHT", right, -11)
            key.icon:ClearAllPoints()
            key.icon:SetPoint("RIGHT", key.text, "LEFT", -3, 0)
            right = right - key.text:GetStringWidth() - 3 - 12 - 12
        end
        UI.Toggle(ruler, #plan > 0)
        ruler:Set(plan, from, selected)
        matTitle:SetText(L["Plan materials"])
        matHint:SetText(selected and selected.recipe and L["Highlighted: selected step"] or "")
        matLegend(math.max(300, rightPane:GetWidth() - 2 * G.margin - 8))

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
        UI.FitRow(actionRow, LEFT_W - 2 * G.margin)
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
