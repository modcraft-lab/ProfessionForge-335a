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

function UI.RecipesView(parent)
    local view = CreateFrame("Frame", nil, parent)
    local profession, state
    local history = {} -- recipes to return to after following a reagent
    local filter, query = "All", ""
    local list, details, search, back, empty, reset, count
    local pills = {}

    local left = UI.Panel(view)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(400)

    local function refresh(keep)
        local known
        if filter ~= "All" then known = { wanted = filter == "Known", set = state and state.known or {} } end
        local values = Recipes.Filter(Recipes.List(profession), Locales.Lower(query), textOf, known)
        list:SetValues(values, keep)
        count:SetText(L["Recipes: %d"]:format(#values))

        pills.All.label:SetText(L["All"])
        pills.Known.label:SetText(L["Known"])
        pills.Unknown.label:SetText(L["Unknown"])
        for key, pill in pairs(pills) do pill:SetActive(key == filter) end
        back.label:SetText(L["Back"])
        UI.Toggle(back, #history > 0)
        search.placeholder:SetText(L["Search by recipe or reagent"])

        local neverOpened = filter == "Known" and not state
        empty:SetText(neverOpened and L["Open this profession once, and known recipes will be marked here."] or L["No recipes match the search."])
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
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.level, "LEFT", -8, 0)
        row.name:SetHeight(14) -- one line; a longer name is cut with dots
    end, function(row, id)
        UI.SetIcon(row.icon, Recipes.Icon(id))
        row.name:SetText((Locales.Name("recipes", id)))
        row.name:SetTextColor(unpack(state and C[Recipes.Color(id, state.rank)] or C.text))
        row.level:SetText((Recipes.Thresholds(id)))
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

    search = UI.SearchBox(left, 384, function(text)
        query = text
        if profession then refresh() end
    end)
    search.panel:SetPoint("TOPLEFT", 8, -8)
    for i, key in ipairs({ "All", "Known", "Unknown" }) do
        pills[key] = UI.Button(left, 124, function()
            filter = key
            refresh()
        end)
        pills[key]:SetPoint("TOPLEFT", 8 + (i - 1) * 130, -38)
    end
    back = UI.Button(details, 80, function() follow(table.remove(history)) end)
    back:SetPoint("BOTTOMRIGHT", -12, 10)
    count = UI.Text(left, nil, C.muted)
    count:SetPoint("BOTTOMLEFT", 12, 10)
    empty = UI.Text(list, nil, C.muted, "CENTER")
    empty:SetPoint("TOPLEFT", 20, -40)
    empty:SetPoint("TOPRIGHT", -20, -40)
    reset = UI.Button(list, 140, function() search:SetText("") end)
    reset:SetPoint("TOP", empty, "BOTTOM", 0, -12)

    -- recipe: set while following a reagent, so the way back is kept.
    function view:SetProfession(line, recipe)
        profession, state = line, PF.Game.TradeSkill.State(line)
        if not recipe then wipe(history) end
        select(recipe or Recipes.List(line)[1])
        refresh()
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
