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

local money = UI.Money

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
    if not step then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if step.rank then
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
--   Top: concise cost + readiness summary and compact shopping helper toggle.
--   Left: hierarchical visual timeline (circles + vertical/branch connector lines) for ranks, tools and recipes.
--   Right: full live Materials Checklist with unified icon badges and readiness progress (no 4th popup needed).
-- onOpen(recipe) opens the recipe in Craft mode.
function UI.PlanPanel(parent, onOpen)
    local view = CreateFrame("Frame", nil, parent)
    local plan, line, selected, stepReagents = {}, nil, nil, {}
    local refresh

    -- Top summary bar across full width.
    local topBar = UI.Panel(view)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(38)
    local summary = UI.Text(topBar, "GameFontHighlight", C.text)
    summary:SetPoint("LEFT", 12, 0)
    local shopBtn = UI.Button(topBar, 148, function()
        if line and line ~= UI.FAVOURITES then UI.OpenPlanShopping(line) end
    end)
    shopBtn:SetPoint("RIGHT", -8, 0)
    local readiness = UI.Text(topBar, "GameFontNormal", C.title, "RIGHT")
    readiness:SetPoint("RIGHT", shopBtn, "LEFT", -12, 0)

    -- Left pane: hierarchical progression timeline (ranks -> connected recipe/tool steps).
    local leftPane = UI.Panel(view)
    leftPane:SetPoint("TOPLEFT", 0, -44)
    leftPane:SetPoint("BOTTOMLEFT", 0, 0)
    leftPane:SetWidth(LEFT_W)

    local routeTitle = UI.Text(leftPane, "GameFontNormal", C.title)
    routeTitle:SetPoint("TOPLEFT", 12, -10)
    local routeKey = UI.Text(leftPane, nil, C.muted, "RIGHT")
    routeKey:SetPoint("TOPRIGHT", -12, -11)

    local list
    list = UI.List(leftPane, function(row)
        row.tl = UI.TimelineNode(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 38, 0)
        row.count = UI.Text(row, nil, C.text, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.tag = UI.Text(row, nil, C.muted, "RIGHT")
        row.tag:SetPoint("RIGHT", row.count, "LEFT", -10, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", showStepTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, step)
        local idx, total = step._index or 1, #list.values
        local hasTop, hasBot = idx > 1, idx < total
        UI.Toggle(row.icon, step.recipe ~= nil)
        row.name:ClearAllPoints()
        if step.rank then
            row.tl:Set({ top = hasTop, bottom = hasBot, branch = false, size = 13, color = C.title, lineColor = C.title })
            row.mark:SetVertexColor(0.85, 0.65, 0.22, 0.12)
            local first = trainersForRank(step.rank)[1]
            row.name:SetPoint("LEFT", 28, 0)
            row.name:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
            row.name:SetText(L["Trainer: %s"]:format(rankName(step.rank)))
            row.name:SetTextColor(unpack(C.title))
            row.tag:SetText(first and first.where or "")
            row.tag:SetTextColor(unpack(C.muted))
            row.count:SetText(L["up to %d"]:format(step.rank.cap))
            row.count:SetTextColor(unpack(C.title))
        elseif step.gap then
            row.tl:Set({ top = hasTop, bottom = hasBot, branch = true, size = 9, color = C.short, hollow = true })
            row.name:SetPoint("LEFT", 38, 0)
            row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            row.name:SetText(L["No recipe gives skill here"])
            row.name:SetTextColor(unpack(C.short))
            row.tag:SetText("")
            row.count:SetText(step.from .. "-" .. step.to)
            row.count:SetTextColor(unpack(C.short))
        else
            UI.SetIcon(row.icon, Recipes.Icon(step.recipe))
            local known = TradeSkill.Knows(step.recipe)
            local ready = known and Plan.StepReady(step)
            local learn = step.learn or step.special
            local profit, guessed = Prices.Profit(step.recipe)
            if step.tool then
                row.tl:Set({ top = hasTop, bottom = hasBot, branch = true, size = 10, color = C.craft })
            elseif ready then
                row.tl:Set({ top = hasTop, bottom = hasBot, branch = true, size = 10, color = C.enough, lineColor = C.enough })
            elseif known then
                row.tl:Set({ top = hasTop, bottom = hasBot, branch = true, size = 10, color = C.title, hollow = true })
            else
                row.tl:Set({ top = hasTop, bottom = hasBot, branch = true, size = 9, color = C.vendor, hollow = true })
            end
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
            row.name:SetText((Locales.Name("recipes", step.recipe)))
            row.name:SetTextColor(unpack(
                step.tool and C.craft
                or profit and profit > 0 and not guessed and C.enough
                or learn and C.vendor
                or C.text))
            if step.tool then
                row.tag:SetText(L["tool"])
                row.tag:SetTextColor(unpack(C.craft))
            elseif step.save and step.save > 0 then
                row.tag:SetText(L["keep x%d"]:format(step.save))
                row.tag:SetTextColor(unpack(C.title))
            elseif learn then
                row.tag:SetText(L["learn"])
                row.tag:SetTextColor(unpack(C.vendor))
            else
                row.tag:SetText("")
            end
            row.count:SetText(step.from and (step.from .. "-" .. step.to .. "  x" .. step.crafts) or "x1")
            row.count:SetTextColor(unpack(C.text))
        end
        if step == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.20) end
    end, function(step)
        if step.recipe and UI.LinkRecipe(step.recipe) then return end
        selected = step
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -32)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 40)
    local empty = UI.Lines(list, LEFT_W - 60, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -60)

    -- Single clean bottom bar under the timeline.
    local excludeBtn = UI.Button(leftPane, 100, function() Plan.Exclude(line, selected.recipe) end)
    local returnBtn = UI.Button(leftPane, 100, function() Plan.Restore(line) end)
    local showBtn = UI.Button(leftPane, 110, function() onOpen(selected.recipe) end)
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
        row.prog = row:CreateTexture(nil, "BORDER")
        row.prog:SetTexture(FLAT)
        row.prog:SetHeight(2)
        row.prog:SetPoint("BOTTOMLEFT", 2, 1)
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
        local ratio = entry.need > 0 and math.min(1, entry.have / entry.need) or 1
        local rowW = math.max(100, rightPane:GetWidth() - 2 * G.margin - 16)
        if ratio > 0 then
            row.prog:SetWidth(math.max(2, math.floor(rowW * ratio)))
            local pc = entry.ready and C.enough or C.title
            row.prog:SetVertexColor(pc[1], pc[2], pc[3], entry.ready and 0.45 or 0.65)
            row.prog:Show()
        else
            row.prog:Hide()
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

        local found, first
        for _, step in ipairs(plan) do
            found = found or step == selected
            first = first or step.recipe and step
        end
        if not found then selected = first end

        wipe(stepReagents)
        if selected and selected.recipe then
            for item in Recipes.Reagents(selected.recipe) do stepReagents[item] = true end
        end

        local state = line ~= UI.FAVOURITES and TradeSkill.State(line)
        local checklist, readyCount, totalCount = {}, 0, 0
        if line ~= UI.FAVOURITES and #plan > 0 then
            checklist, readyCount, totalCount = Plan.Checklist(line)
        end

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
            local from = state and state.rank or 1
            local total = Levelling.Total(plan)
            local auction = Prices.HasAuctionData()
            summary:SetText((total >= 0 and L["Skill %d to 450: about %s"] or L["Skill %d to 450: profit about %s"]):format(from, money(math.abs(total)))
                .. UI.Paint(auction and L[", auction prices"] or L[", rough prices"], C.muted))
            readiness:SetText(L["Ready: %d / %d"]:format(readyCount, totalCount))
            readiness:SetTextColor(unpack(totalCount > 0 and readyCount == totalCount and C.enough or C.title))
            empty:SetText("")
            matEmpty:SetText(#checklist == 0 and L["Everything for the plan is in the bags."] or "")
        end

        shopBtn.label:SetText(L["All materials"])
        shopBtn.hint = L["Open compact shopping window for merchant, bank or auction"]
        shopBtn:SetWidth(math.max(116, shopBtn.label:GetStringWidth() + 18))
        UI.Toggle(shopBtn, #plan > 0 and line ~= UI.FAVOURITES)

        routeTitle:SetText(L["Levelling path"])
        routeKey:SetText(UI.Paint(L["Yellow: learn first"], C.vendor)
            .. (Prices.HasAuctionData() and UI.Paint(L[", green: profit at the auction"], C.enough) or ""))
        matTitle:SetText(L["Plan materials"])
        matHint:SetText(selected and selected.recipe and L["Highlighted: selected step"] or "")
        matLegend(math.max(300, rightPane:GetWidth() - 2 * G.margin - 8))

        list:SetValues(plan, true)
        matList:SetValues(checklist, true)

        local usable = selected ~= nil and selected.recipe ~= nil
        excludeBtn.label:SetText(L["Exclude"])
        excludeBtn.hint = L["Plan without this recipe"]
        excludeBtn:SetUsable(usable and not selected.tool)
        returnBtn.label:SetText(L["Return: %d"]:format(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) or 0))
        returnBtn:SetUsable(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) > 0)
        showBtn.label:SetText(L["Show recipe"])
        showBtn:SetUsable(usable)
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
