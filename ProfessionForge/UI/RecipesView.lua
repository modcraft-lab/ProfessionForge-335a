local _, PF = ...
local UI, L, Locales, Recipes = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes
local C = UI.colors

-- Text to search in: the recipe and its reagents. Built on the first search, dropped on a language change.
local searchText = {}
local function textOf(id)
    if not searchText[id] then
        local parts = { (Locales.Name("recipes", id)) }
        for item in Recipes.Reagents(id) do table.insert(parts, UI.ItemName(item)) end
        searchText[id] = Locales.Lower(table.concat(parts, "\n"))
    end
    return searchText[id]
end

-- What each button above the list shows.
local FILTERS = {
    Known = PF.Game.TradeSkill.Knows,
    Unknown = function(id) return not PF.Game.TradeSkill.Knows(id) end,
    Makeable = function(id)
        if not PF.Game.TradeSkill.Knows(id) then return false end
        local _, withBank = PF.Game.Bags.Craftable(id)
        return withBank > 0
    end,
}

function UI.RecipesView(parent)
    local view = CreateFrame("Frame", nil, parent)
    local profession, state
    local history = {} -- recipes to return to after following a reagent
    local filter       -- nil: known recipes once the profession was opened, all recipes before that
    local query = ""
    local list, details, search, back, empty, reset, count, legend
    local pills = {}

    local left = UI.Panel(view)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(400)

    local function refresh(keep)
        local active = filter or (state and "Known" or "All")
        local values = Recipes.Filter(Recipes.List(profession), Locales.Lower(query), textOf, FILTERS[active])
        list:SetValues(values, keep)
        count:SetText(L["Recipes: %d"]:format(#values))

        pills.All.label:SetText(L["All"])
        pills.Known.label:SetText(L["Known"])
        pills.Unknown.label:SetText(L["Unknown"])
        pills.Makeable.label:SetText(L["Can make"])
        for key, pill in pairs(pills) do pill:SetActive(key == active) end
        legend:SetText(UI.Paint("[n]", C.enough) .. " " .. L["from bags"] .. "   " .. UI.Paint("[n]", C.bank) .. " " .. L["with bank"])
        back.label:SetText(L["Back"])
        UI.Toggle(back, #history > 0)
        search.placeholder:SetText(L["Search by recipe or reagent"])

        local neverOpened = (active == "Known" or active == "Makeable") and not state
        empty:SetText(neverOpened and L["Open this profession once, and known recipes will be marked here."]
            or active == "Makeable" and query == "" and L["Not enough reagents"] or L["No recipes match the search."])
        UI.Toggle(empty, #values == 0)
        reset.label:SetText(L["Reset search"])
        UI.Toggle(reset, #values == 0 and query ~= "")
    end

    local function select(id)
        list.selected = id
        local known
        if state then known = state.known[id] or false end
        details:SetRecipe(id, known)
    end

    -- Keeps the details in step with the list after the list itself was replaced.
    local function selectFirst()
        for _, id in ipairs(list.values) do
            if id == list.selected then return end
        end
        select(list.values[1] or list.selected or Recipes.List(profession)[1])
        list:Draw()
    end

    -- A reagent can belong to another profession, for example smelting for blacksmithing.
    local function follow(id)
        if Recipes.Profession(id) ~= profession then UI.OpenProfession(Recipes.Profession(id), id) end
        select(id)
        refresh(true)
    end

    list = UI.List(left, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(20)
        row.icon:SetHeight(20)
        row.icon:SetPoint("LEFT", 4, 0)
        row.level = UI.Text(row, nil, C.muted, "RIGHT")
        row.level:SetPoint("RIGHT", -4, 0)
        row.level:SetWidth(26)
        row.can = UI.Text(row, nil, nil, "RIGHT")
        row.can:SetPoint("RIGHT", row.level, "LEFT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.can, "LEFT", -6, 0)
        row.name:SetHeight(14) -- one line; a longer name is cut with dots
    end, function(row, id)
        UI.SetIcon(row.icon, Recipes.Icon(id))
        row.name:SetText((Locales.Name("recipes", id)))
        row.name:SetTextColor(unpack(state and C[Recipes.Color(id, state.rank)] or C.text))
        row.level:SetText((Recipes.Thresholds(id)))
        local fromBags, withBank = PF.Game.Bags.Craftable(id)
        row.can:SetText((fromBags > 0 and UI.Paint("[" .. fromBags .. "]", C.enough) or "")
            .. (withBank > fromBags and UI.Paint("[" .. withBank .. "]", C.bank) or ""))
        row:SetAlpha(state and not state.known[id] and 0.55 or 1)
    end, function(id)
        wipe(history)
        select(id)
        refresh(true)
    end)
    list:SetPoint("TOPLEFT", 8, -68)
    list:SetPoint("BOTTOMRIGHT", -6, 28)

    details = UI.RecipeDetails(view, function(id)
        table.insert(history, list.selected)
        follow(id)
    end)
    details:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
    details:SetPoint("BOTTOMRIGHT", 0, 0)

    search = UI.EditBox(left, 384, function(text)
        query = text
        if profession then refresh() end
    end)
    search.placeholder = UI.Text(search, nil, C.muted)
    search.placeholder:SetPoint("LEFT", 0, 0)
    search.panel:SetPoint("TOPLEFT", 8, -8)
    for i, key in ipairs({ "Known", "Makeable", "Unknown", "All" }) do
        pills[key] = UI.Button(left, 93, function()
            filter = key
            refresh()
            selectFirst()
        end)
        pills[key]:SetPoint("TOPLEFT", 8 + (i - 1) * 97, -38)
    end
    back = UI.Button(details, 80, function() follow(table.remove(history)) end)
    back:SetPoint("BOTTOMRIGHT", details.reagentsTitle, "BOTTOMRIGHT", 0, -2)
    count = UI.Text(left, nil, C.muted)
    count:SetPoint("BOTTOMLEFT", 12, 10)
    legend = UI.Text(left, nil, C.muted, "RIGHT")
    legend:SetPoint("BOTTOMRIGHT", -12, 10)
    empty = UI.Text(list, nil, C.muted, "CENTER")
    empty:SetPoint("TOPLEFT", 20, -40)
    empty:SetPoint("TOPRIGHT", -20, -40)
    reset = UI.Button(list, 140, function() search:SetText("") end)
    reset:SetPoint("TOP", empty, "BOTTOM", 0, -12)

    -- recipe: set while following a reagent, so the way back is kept.
    function view:SetProfession(line, recipe)
        profession, state = line, PF.Game.TradeSkill.State(line)
        if not recipe then wipe(history) end
        if recipe then select(recipe) end
        refresh()
        if not recipe then selectFirst() end
    end

    -- New data for what is already on screen.
    function view:Refresh(languageChanged)
        if languageChanged then wipe(searchText) end
        state = PF.Game.TradeSkill.State(profession)
        select(list.selected)
        refresh(true)
    end
    return view
end
