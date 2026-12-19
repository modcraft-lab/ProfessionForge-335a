local _, PF = ...
local UI, L, Locales, Recipes, Core = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes, PF.Core
local C, G = UI.colors, UI.grid
local TradeSkill, Bags = PF.Game.TradeSkill, PF.Game.Bags

-- Shown in place of a profession: favourite recipes of all professions.
UI.FAVOURITES = "favourites"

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

local function rankOf(id)
    local state = TradeSkill.State(Recipes.Profession(id))
    return state and state.rank
end

-- One of these is always chosen...
local SCOPES = {
    Known = TradeSkill.Knows,
    Unknown = function(id) return not TradeSkill.Knows(id) end,
    All = function() return true end,
}
-- ...and any of these narrow it down.
local CONDITIONS = {
    Makeable = function(id)
        if not TradeSkill.Knows(id) then return false end
        local fromBags, withBank = Bags.Craftable(id)
        return (Core.Option("bankCounts") and withBank or fromBags) > 0
    end,
    Skill = function(id)
        local rank = rankOf(id)
        return not rank or Recipes.Color(id, rank) ~= "grey"
    end,
    Favourite = function(id) return Core.char.favourites[id] == true end,
}

local function recipesOf(profession)
    if profession ~= UI.FAVOURITES then return Recipes.List(profession) end
    local out = {}
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(Recipes.List(line)) do
            if Core.char.favourites[id] then table.insert(out, id) end
        end
    end
    return out
end

-- List rows: a group is a table, a recipe is its spell ID. A search opens every group.
local function rowsByGroup(groups, open)
    local rows = {}
    for _, group in ipairs(groups) do
        group.open = open or not Core.char.collapsed[group.id]
        table.insert(rows, group)
        for _, id in ipairs(group.open and group.recipes or {}) do table.insert(rows, id) end
    end
    return rows
end

local function createRow(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(20)
    row.icon:SetHeight(20)
    row.icon:SetPoint("LEFT", 4, 0)
    row.star = row:CreateTexture(nil, "OVERLAY")
    row.star:SetTexture(UI.STAR)
    row.star:SetWidth(11)
    row.star:SetHeight(11)
    row.star:SetPoint("BOTTOMRIGHT", row.icon, 3, -2)
    row.star:SetVertexColor(unpack(C.star))
    row.level = UI.Text(row, nil, C.muted, "RIGHT")
    row.level:SetPoint("RIGHT", -6, 0)
    row.level:SetWidth(26)
    row.can = UI.Text(row, nil, nil, "RIGHT")
    row.can:SetPoint("RIGHT", row.level, "LEFT", -6, 0)
    row.name = UI.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.can, "LEFT", -6, 0)
    row.name:SetHeight(14) -- one line; a longer name is cut with dots
    row.group = UI.Text(row, "GameFontNormalSmall", C.title)
    row.group:SetPoint("LEFT", 6, 0)
end

local function fillRow(row, value)
    local group = type(value) == "table" and value
    for _, part in ipairs({ row.icon, row.name, row.can }) do UI.Toggle(part, not group) end
    UI.Toggle(row.group, group)
    UI.Toggle(row.star, not group and Core.char.favourites[value])
    if group then
        local name = group.profession and Locales.Name("professions", group.profession) or Locales.Name("groups", group.id)
        row.group:SetText((group.open and "-  " or "+  ") .. name)
        row.level:SetText(#group.recipes)
        row:SetAlpha(1)
        return
    end
    local rank = rankOf(value)
    UI.SetIcon(row.icon, Recipes.Icon(value))
    row.name:SetText((Locales.Name("recipes", value)))
    row.name:SetTextColor(unpack(rank and C[Recipes.Color(value, rank)] or C.text))
    row.level:SetText((Recipes.Thresholds(value)))
    local fromBags, withBank = Bags.Craftable(value)
    row.can:SetText((fromBags > 0 and UI.Paint("[" .. fromBags .. "]", C.enough) or "")
        .. (withBank > fromBags and Core.Option("bankCounts") and UI.Paint("[" .. withBank .. "]", C.bank) or ""))
    row:SetAlpha(rank and not TradeSkill.Knows(value) and 0.55 or 1)
end

function UI.RecipesView(parent)
    local view = CreateFrame("Frame", nil, parent)
    local profession
    local history = {}    -- recipes to return to after following a reagent
    local scope           -- key of SCOPES; nil: known recipes once the profession was opened, all before that
    local conditions = {} -- [key of CONDITIONS] = true
    local query = ""
    local list, details, search, back, empty, reset, count, legend, order, scopes, narrow
    local shown, groups = {}, {} -- recipes that passed the filters, also those inside collapsed groups

    local left = UI.Panel(view)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(G.column)

    local function emptyText(active)
        if profession == UI.FAVOURITES then
            if not next(Core.char.favourites) then return L["No favourites yet. Open a recipe and press the star."] end
        elseif active == "Known" and not TradeSkill.State(profession) then
            return L["Open this profession once, and known recipes will be marked here."]
        end
        return L["No recipes match the search and the filters."]
    end

    local function refresh(keep)
        local favourites = profession == UI.FAVOURITES
        local flat = Core.char.flat and not favourites
        local active = scope or (not favourites and TradeSkill.State(profession) and "Known" or "All")
        shown = Recipes.Filter(recipesOf(profession), Locales.Lower(query), textOf, function(id)
            if not SCOPES[active](id) then return false end
            for key in pairs(conditions) do
                if not CONDITIONS[key](id) then return false end
            end
            return true
        end)
        groups = Recipes.Groups(shown, favourites)
        list:SetValues(flat and shown or rowsByGroup(groups, query ~= ""), keep)
        count:SetText(L["Recipes: %d"]:format(#shown))
        order.label:SetText(flat and L["By skill"] or L["By group"])
        order.hint = L["Show by group or by skill level"]
        order:SetUsable(not favourites)

        scopes.Known.label:SetText(L["Known"])
        scopes.Unknown.label:SetText(L["Unknown"])
        scopes.All.label:SetText(L["All"])
        for key, button in pairs(scopes) do button:SetActive(key == active) end
        narrow.Makeable.label:SetText(L["Can make"])
        narrow.Skill.label:SetText(L["Gives skill"])
        narrow.Favourite.label:SetText(L["Favourites"])
        for key, button in pairs(narrow) do button:SetActive(conditions[key] or favourites and key == "Favourite") end
        narrow.Favourite:SetUsable(not favourites)

        legend:SetText(UI.Paint("[n]", C.enough) .. " " .. L["from bags"]
            .. (Core.Option("bankCounts") and "   " .. UI.Paint("[n]", C.bank) .. " " .. L["with bank"] or ""))
        back.label:SetText(L["Back"])
        UI.Toggle(back, #history > 0)
        search.placeholder:SetText(L["Search by recipe or reagent"])
        empty:SetText(emptyText(active))
        UI.Toggle(empty, #shown == 0)
        reset.label:SetText(L["Reset search"])
        UI.Toggle(reset, #shown == 0 and (query ~= "" or next(conditions) ~= nil))
    end

    local function select(id)
        list.selected = id
        local state = TradeSkill.State(Recipes.Profession(id))
        local known
        if state then known = state.known[id] or false end
        details:SetRecipe(id, known)
    end

    -- Keeps the details in step with the list after the list itself was replaced.
    local function selectFirst()
        for _, id in ipairs(shown) do
            if id == list.selected then return end
        end
        local line = profession ~= UI.FAVOURITES and profession or next(PF.Data.professions)
        select(groups[1] and groups[1].recipes[1] or list.selected or Recipes.List(line)[1])
        list:Draw()
    end

    -- A reagent can belong to another profession, for example smelting for blacksmithing.
    local function follow(id)
        local line = Recipes.Profession(id)
        if profession ~= UI.FAVOURITES and line ~= profession then UI.OpenProfession(line, id) end
        select(id)
        refresh(true)
    end

    list = UI.List(left, createRow, fillRow, function(value)
        if type(value) == "table" then
            if query ~= "" then return end -- a search keeps every group open
            Core.char.collapsed[value.id] = value.open or nil
        else
            wipe(history)
            select(value)
        end
        refresh(true)
    end)
    list:SetPoint("TOPLEFT", G.margin, -90)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 30)

    details = UI.RecipeDetails(view, function(id) view:Follow(id) end, function(id)
        Core.char.favourites[id] = not Core.char.favourites[id] or nil
        select(id)
        refresh(true)
    end)
    details:SetPoint("TOPLEFT", left, "TOPRIGHT", G.gap, 0)
    details:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Three rows on one grid of thirds.
    search = UI.EditBox(left, 2 * G.third + G.space, function(text)
        query = text
        if profession then refresh() end
    end)
    search.placeholder = UI.Text(search, nil, C.muted)
    search.placeholder:SetPoint("LEFT", 0, 0)
    search.panel:SetPoint("TOPLEFT", G.margin, -G.margin)
    order = UI.Button(left, G.third, function()
        Core.char.flat = not Core.char.flat
        refresh()
    end)
    order:SetPoint("TOPRIGHT", -G.margin, -G.margin)
    local function choose(key)
        return { key, function()
            scope = key
            refresh()
            selectFirst()
        end }
    end
    local function toggle(key)
        return { key, function()
            conditions[key] = not conditions[key] or nil
            if key == "Favourite" and conditions[key] then scope = "All" end -- it may be a recipe still to learn
            refresh()
            selectFirst()
        end }
    end
    scopes = UI.ButtonRow(left, -G.margin - 26, { choose("Known"), choose("Unknown"), choose("All") })
    narrow = UI.ButtonRow(left, -G.margin - 52, { toggle("Makeable"), toggle("Skill"), toggle("Favourite") })

    back = UI.Button(details, 80, function() follow(table.remove(history)) end)
    back:SetPoint("BOTTOMRIGHT", details.reagentsTitle, "BOTTOMRIGHT", 0, -2)
    count = UI.Text(left, nil, C.muted)
    count:SetPoint("BOTTOMLEFT", G.margin + 4, G.lower + 4)
    legend = UI.Text(left, nil, C.muted, "RIGHT")
    legend:SetPoint("BOTTOMRIGHT", -G.margin - 4, G.lower + 4)
    empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -40)
    reset = UI.Button(list, G.half, function()
        wipe(conditions)
        search:SetText("")
        refresh()
        selectFirst()
    end)
    reset:SetPoint("TOP", empty, "BOTTOM", 0, -12)

    -- line: a skill line or UI.FAVOURITES. recipe: set while following a reagent, so the way back is kept.
    function view:SetProfession(line, recipe)
        profession = line
        if not recipe then wipe(history) end
        if recipe then select(recipe) end
        refresh()
        if not recipe then selectFirst() end
    end

    -- Opens a recipe of any profession and remembers the way back.
    function view:Follow(id)
        if id == list.selected then return end
        table.insert(history, list.selected)
        follow(id)
    end

    function view:Selected() return list.selected end

    -- New data for what is already on screen.
    function view:Refresh(languageChanged)
        if languageChanged then wipe(searchText) end
        select(list.selected)
        refresh(true)
    end
    return view
end
