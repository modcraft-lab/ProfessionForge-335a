local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Recipes, Levelling = PF.Engine.Recipes, PF.Engine.Levelling
local Plan, Prices, Queue, Character = PF.Game.Plan, PF.Game.Prices, PF.Game.Queue, PF.Game.Character

local MATERIAL_LINES = 4
local MAX_TRAINERS = 6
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

-- What the plan needs that the bags and the bank do not have (net raw materials + missing vendor tools), largest first.
local function materialsText(line, fs)
    if not line or line == UI.FAVOURITES then return "" end
    local missing, lines, short = Plan.Shopping(line), {}, {}
    for item, count in pairs(missing) do
        table.insert(short, { item = item, missing = count })
    end
    table.sort(short, function(a, b)
        if a.missing ~= b.missing then return a.missing > b.missing end
        return a.item < b.item
    end)
    for i, entry in ipairs(short) do
        if i == MATERIAL_LINES and #short > MATERIAL_LINES then
            table.insert(lines, L["and %d more"]:format(#short - i + 1))
            break
        end
        table.insert(lines, UI.FitName(fs, G.inner - 8, "%s  %s", UI.ItemName(entry.item), UI.Paint(entry.missing, C.short)))
    end
    return table.concat(lines, "\n")
end

local function showTooltip(row)
    local step = row.value
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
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
            GameTooltip:AddLine(L["Required tool for the following steps"], unpack(C.title))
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
        if profit and profit > 0 and not guessed then GameTooltip:AddLine(L["Sells at the auction with profit: %s"]:format(money(profit)), unpack(C.enough)) end
        if #step.others > 0 then
            local names = {}
            for _, id in ipairs(step.others) do table.insert(names, (Locales.Name("recipes", id))) end
            GameTooltip:AddLine(L["Also fit: %s"]:format(table.concat(names, ", ")), 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end

-- Three tabs over the right column: queue, levelling plan and specializations.
function UI.RightTabs(panel, onTab)
    local tabs, buttons = {}, {}
    for i, key in ipairs({ "queue", "plan", "specs" }) do
        tabs[key] = UI.Button(panel, G.third, function() onTab(key) end)
        buttons[i] = tabs[key]
    end
    function tabs:Refresh(active)
        local count = #Queue.Entries()
        tabs.queue.label:SetText(count > 0 and L["Queue: %d"]:format(count) or L["Queue"])
        tabs.plan.label:SetText(L["Levelling"])
        tabs.specs.label:SetText(L["Specializations"])
        UI.FitRow(buttons, G.inner)
        local x = G.margin
        for _, button in ipairs(buttons) do
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", x, -G.margin)
            x = x + button:GetWidth() + G.space
        end
        for key, tab in pairs(tabs) do if type(tab) == "table" then tab:SetActive(key == active) end end
    end
    return tabs
end

-- onOpen(recipe) shows a recipe in the middle column, onTab(key) switches the tabs.
function UI.PlanPanel(parent, onOpen, onTab)
    local panel = UI.Panel(parent)
    local plan, line, selected
    local refresh

    panel.tabs = UI.RightTabs(panel, onTab)
    local summary = UI.Lines(panel, G.inner - 8)
    summary:SetPoint("TOPLEFT", G.margin + 4, -38)

    local list = UI.List(panel, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.count = UI.Text(row, nil, nil, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", showTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, step)
        UI.Toggle(row.icon, step.recipe ~= nil)
        if step.rank then
            row.name:SetText(L["Trainer: %s"]:format(rankName(step.rank)))
            row.name:SetTextColor(unpack(C.title))
            row.count:SetText(L["up to %d"]:format(step.rank.cap))
        elseif step.gap then
            row.name:SetText(L["No recipe gives skill here"])
            row.name:SetTextColor(unpack(C.short))
            row.count:SetText(step.from .. "-" .. step.to)
        else
            UI.SetIcon(row.icon, Recipes.Icon(step.recipe))
            local profit, guessed = Prices.Profit(step.recipe)
            local learn = step.learn or step.special
            row.name:SetText((Locales.Name("recipes", step.recipe)))
            row.name:SetTextColor(unpack(step.tool and not learn and C.title
                or profit and profit > 0 and not guessed and C.enough or learn and C.vendor or C.text))
            row.count:SetText(step.from and (step.from .. "-" .. step.to .. "  x" .. step.crafts) or L["tool"])
        end
        if step == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.18) end
    end, function(step)
        if step.recipe and UI.LinkRecipe(step.recipe) then return end
        selected = step
        if step.recipe then onOpen(step.recipe) end
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -72)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 150)
    local empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -40)

    local materialsTitle = UI.Text(panel, "GameFontNormalSmall", C.title)
    materialsTitle:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", G.margin + 4, 142)
    local allMaterials = UI.Button(panel, 100, function()
        if line and line ~= UI.FAVOURITES then UI.OpenPlanShopping(line) end
    end)
    allMaterials:SetHeight(18)
    allMaterials:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", -G.margin, 146)
    local materials = UI.Lines(panel, G.inner - 8)
    materials:SetPoint("TOPLEFT", materialsTitle, "BOTTOMLEFT", 0, -4)

    local buttons = UI.ButtonRow(panel, G.upper, {
        { "Exclude", function() Plan.Exclude(line, selected.recipe) end },
        { "Return", function() Plan.Restore(line) end },
        { "Show recipe", function() onOpen(selected.recipe) end },
    })
    local buttonOrder = { buttons.Exclude, buttons.Return, buttons["Show recipe"] }
    local add = UI.Button(panel, G.inner, function() Queue.Add(selected.recipe, selected.crafts) end)
    add:SetPoint("BOTTOMLEFT", G.margin, G.lower)

    function refresh()
        line = Core.char.profession
        panel.tabs:Refresh("plan")
        buttons.Exclude.label:SetText(L["Exclude"])
        buttons.Exclude.hint = L["Plan without this recipe"]
        buttons.Return.label:SetText(L["Return: %d"]:format(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) or 0))
        buttons["Show recipe"].label:SetText(L["Show recipe"])
        UI.FitRow(buttonOrder, G.inner)
        local bx = G.margin
        for _, b in ipairs(buttonOrder) do
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", bx, G.upper)
            bx = bx + b:GetWidth() + G.space
        end

        plan = line ~= UI.FAVOURITES and Plan.For(line) or {}
        local found, first
        for _, step in ipairs(plan) do
            found = found or step == selected
            first = first or step.recipe and step
        end
        if not found then selected = first end
        list:SetValues(plan, true)
        local state = line ~= UI.FAVOURITES and PF.Game.TradeSkill.State(line)
        if line == UI.FAVOURITES then
            summary:SetText("")
            empty:SetText(L["Choose a profession to see its plan."])
        elseif #plan == 0 then
            summary:SetText("")
            empty:SetText(L["The profession is at its top."])
        else
            local from = state and state.rank or 1
            local total = Levelling.Total(plan)
            local auction = Prices.HasAuctionData()
            summary:SetText((total >= 0 and L["Skill %d to 450: about %s"] or L["Skill %d to 450: profit about %s"]):format(from, money(math.abs(total)))
                .. UI.Paint(auction and L[", auction prices"] or L[", rough prices"], C.muted) .. "\n"
                .. UI.Paint(L["Yellow: learn first"], C.vendor) .. (auction and UI.Paint(L[", green: profit at the auction"], C.enough) or ""))
            empty:SetText("")
        end
        local needText = materialsText(line, materials)
        materialsTitle:SetText(needText ~= "" and L["Missing for the plan:"] or "")
        materials:SetText(needText)
        allMaterials.label:SetText(L["All materials"])
        allMaterials:SetWidth(allMaterials.label:GetStringWidth() + 14)
        UI.Toggle(allMaterials, #plan > 0 and line ~= UI.FAVOURITES)
        local usable = selected ~= nil and selected.recipe ~= nil
        buttons.Exclude:SetUsable(usable and not selected.tool)
        buttons.Return:SetUsable(line ~= UI.FAVOURITES and Plan.ExcludedCount(line) > 0)
        buttons["Show recipe"]:SetUsable(usable)
        add.label:SetText(usable and L["Step to the queue: %d"]:format(selected.crafts) or L["Step to the queue"])
        add:SetUsable(usable)
    end
    panel.Refresh = refresh
    return panel
end
