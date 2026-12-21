local _, PF = ...
local UI, L, Locales, Recipes, Core = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes, PF.Core
local C, G = UI.colors, UI.grid
local TradeSkill, Bags, Character, Sources = PF.Game.TradeSkill, PF.Game.Bags, PF.Game.Character, PF.Engine.Sources

-- Shown in place of a profession: favourite recipes of all professions.
UI.FAVOURITES = "favourites"

-- Text to search in: the recipe and its reagents. Built on the first search.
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
    -- Among unknown recipes the same button means "can learn".
    Makeable = function(id, scope)
        if scope == "Unknown" then return Character.CanLearn(id) end
        return TradeSkill.Knows(id) and Bags.Sources(id).total > 0
    end,
    Skill = function(id)
        local rank = rankOf(id)
        return not rank or Recipes.Color(id, rank) ~= "grey"
    end,
    Favourite = function(id) return Core.char.favourites[id] == true end,
}

-- The list is sorted by one of these. Groups are named by nameOf(key).
local ORDERS = { "group", "skill", "source" }
local ORDER_NAMES = { group = "By group", skill = "By skill", source = "By source" }
local function kindOf(id) return Sources.Kind(id, Character.Side()) end
local GROUPING = {
    group = { Recipes.Group, function(key) return Locales.Name("groups", key) end },
    source = { function(id) return Sources.Rank(kindOf(id)) end, function(key) return L[UI.kinds[Sources.KindAt(key)].name] end },
    profession = { Recipes.Profession, function(key) return Locales.Name("professions", key) end },
}

-- Recipes of a profession, highest skill first, then by name as in the standard window. Built once for a language.
local ordered, language = {}, nil
local function listOf(line)
    if language ~= Locales.Language() then
        language = Locales.Language()
        wipe(ordered)
        wipe(searchText)
    end
    if not ordered[line] then
        local names, list = {}, {}
        for i, id in ipairs(Recipes.List(line)) do
            names[id], list[i] = Locales.Lower((Locales.Name("recipes", id))), id
        end
        table.sort(list, function(a, b)
            local x, y = Recipes.Thresholds(a), Recipes.Thresholds(b)
            if x ~= y then return x > y end
            if names[a] ~= names[b] then return names[a] < names[b] end
            return a < b
        end)
        ordered[line] = list
    end
    return ordered[line]
end

local function recipesOf(profession)
    if profession ~= UI.FAVOURITES then return listOf(profession) end
    local out = {}
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(listOf(line)) do
            if Core.char.favourites[id] then table.insert(out, id) end
        end
    end
    return out
end

-- List rows: a group is a table, a recipe is its spell ID. A search opens every group.
local function rowsByGroup(groups, open)
    local rows = {}
    for _, group in ipairs(groups) do
        group.open = open or not Core.char.collapsed[group.key]
        table.insert(rows, group)
        for _, id in ipairs(group.open and group.recipes or {}) do table.insert(rows, id) end
    end
    return rows
end

local NUMBER_WIDTH = 24

local function createRow(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(20)
    row.icon:SetHeight(20)
    row.star = row:CreateTexture(nil, "OVERLAY")
    row.star:SetTexture(UI.STAR)
    row.star:SetWidth(11)
    row.star:SetHeight(11)
    row.star:SetPoint("BOTTOMRIGHT", row.icon, 3, -2)
    row.star:SetVertexColor(unpack(C.star))
    row.number = UI.Text(row, nil, nil, "RIGHT")
    row.number:SetPoint("LEFT", 2, 0)
    row.number:SetWidth(NUMBER_WIDTH)
    row.count = UI.Text(row, nil, C.muted, "RIGHT") -- recipes in a group
    row.count:SetPoint("RIGHT", -6, 0)
    row.sources = UI.SourceCells(row)
    row.origin = UI.Text(row, nil, nil, "RIGHT") -- where an unknown recipe is learned
    row.origin:SetWidth(88)
    row.origin:SetHeight(14)
    row.name = UI.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetHeight(14) -- one line; a longer name is cut with dots
    row.group = UI.Text(row, "GameFontNormalSmall", C.title)
    row.group:SetPoint("LEFT", 6, 0)
    row:SetScript("OnEnter", function(self)
        if type(self.value) == "number" then UI.ShowSourcesTooltip(self, self.value) end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local KIND_WIDTH, MARGIN = 88, 6
local MARKS = { orange = "+++", yellow = "++", green = "+" }
local QUALITIES = {
    { 1, "Common", C.q1 }, { 2, "Uncommon", C.q2 }, { 3, "Rare", C.q3 }, { 4, "Epic", C.q4 },
}

-- The number before a recipe. A list sorted by skill always shows the skill.
local function numberOf(id)
    local kind = Core.char.order == "skill" and Core.char.profession ~= UI.FAVOURITES and "skill" or Core.Option("number")
    if kind == "skill" then return (Recipes.Thresholds(id)) end
    local level = kind == "level" and Recipes.RequiredLevel(id)
    return level and level > 1 and level or nil
end
local numbered -- whether any recipe of the list has a number: without them the room belongs to the names
local extraWidth, activeList = 0, nil

local function fillRow(row, value)
    local group = type(value) == "table" and value
    for _, part in ipairs({ row.icon, row.name, row.number }) do UI.Toggle(part, not group) end
    UI.Toggle(row.group, group)
    UI.Toggle(row.count, group)
    UI.Toggle(row.star, not group and Core.char.favourites[value])
    if group then
        row.group:SetText((group.open and "-  " or "+  ") .. group.name)
        row.count:SetText(#group.recipes)
        row.sources:Set(nil)
        row.origin:SetText("")
        row:SetAlpha(1)
        return
    end
    local rank = rankOf(value)
    local known = TradeSkill.Knows(value)
    local color = rank and Recipes.Color(value, rank)
    local canLearn = rank and not known and Character.CanLearn(value)
    local used = row.sources:Set(known and Bags.Sources(value) or nil, MARGIN)
    local leftEdge = (numbered and NUMBER_WIDTH + 8 or 4) + 20 + 8
    local rightEdge = MARGIN + (known and used or KIND_WIDTH) + 4
    local name = Locales.Name("recipes", value)
    local mark = color and (known or canLearn) and MARKS[color]
    local rowWidth = G.inner + extraWidth - (activeList and activeList.scrollable and 12 or 0)
    UI.SetIcon(row.icon, Recipes.Icon(value))
    row.icon:SetPoint("LEFT", numbered and NUMBER_WIDTH + 8 or 4, 0)
    row.number:SetText(numberOf(value) or "")
    row.name:SetText(mark and UI.FitName(row.name, math.max(40, rowWidth - leftEdge - rightEdge), "%s %s", name, mark) or name)
    row.name:SetTextColor(unpack(color and C[color] or C.text))
    local kind = UI.kinds[kindOf(value)]
    row.origin:SetText(known and "" or L[kind.short or kind.name])
    row.origin:SetTextColor(unpack(kind.color))
    row.origin:SetPoint("RIGHT", -MARGIN, 0)
    row.name:SetPoint("RIGHT", -rightEdge, 0)
    -- Dim: cannot be learned yet.
    row:SetAlpha(rank and not known and not canLearn and 0.55 or 1)
end

function UI.RecipesView(parent)
    local view = CreateFrame("Frame", nil, parent)
    local profession
    local history = {}    -- recipes to return to after following a reagent
    local scope           -- key of SCOPES; nil: known recipes once the profession was opened, all before that
    local conditions = {} -- [key of CONDITIONS] = true
    local qualities = {}  -- [1..4] = true; empty shows every quality including enchants
    local query = ""
    local list, details, search, clearSearch, back, empty, reset, count, legend
    local filterBtn, filterMenu, specChip, scopes, sortButtons, narrowChecks, qualityButtons, menuReset
    local sortTitle, showTitle, qualityTitle
    local specFilter -- optional specialization spell ID filter set from SpecsPanel
    local shown, groups = {}, {} -- recipes that passed the filters, also those inside collapsed groups

    local left = UI.Panel(view)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(G.column)

    local function activeFilterCount(favourites)
        local n = 0
        for key in pairs(conditions) do
            if not (favourites and key == "Favourite") then n = n + 1 end
        end
        for _ in pairs(qualities) do n = n + 1 end
        if not favourites and Core.char.order ~= "group" then n = n + 1 end
        if specFilter then n = n + 1 end
        return n
    end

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
        local orderBy = favourites and "profession" or Core.char.order
        local active = favourites and "All" or scope or (TradeSkill.State(profession) and "Known" or "All")
        shown = Recipes.Filter(recipesOf(profession), Locales.Lower(query), textOf, function(id)
            if not SCOPES[active](id) then return false end
            for key in pairs(conditions) do
                if not CONDITIONS[key](id, active) then return false end
            end
            if next(qualities) then
                local q = Recipes.Quality(id)
                if not q or not qualities[math.min(q, 4)] then return false end
            end
            if specFilter and not PF.Engine.Specs.HasRecipe(specFilter, id) then return false end
            return true
        end)
        numbered = false
        for _, id in ipairs(shown) do
            if numberOf(id) then
                numbered = true
                break
            end
        end
        local grouping = GROUPING[orderBy]
        groups = Recipes.Groups(shown, (grouping or GROUPING.group)[1])
        for _, group in ipairs(groups) do
            group.name, group.key = (grouping or GROUPING.group)[2](group.id), orderBy .. group.id
        end

        -- Clean 2-row header (or slim chip below row 2 only when filtered to one specialization).
        UI.Toggle(specChip, specFilter ~= nil)
        if specFilter then
            specChip.label:SetText(L["Spec: %s  (click to clear)"]:format((Locales.Name("specs", specFilter))))
            specChip:SetActive(true)
        end
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", G.margin, specFilter and -88 or -62)
        list:SetPoint("BOTTOMRIGHT", -G.margin, 30)
        list:SetValues(grouping and rowsByGroup(groups, query ~= "") or shown, keep)

        count:SetText(#shown)
        local fCount = activeFilterCount(favourites)
        filterBtn.label:SetText(fCount > 0 and L["Filters (%d)"]:format(fCount) or L["Filters"])
        filterBtn.hint = L["Sort, filters and item quality"]
        filterBtn:SetActive(filterMenu:IsShown() or fCount > 0)

        scopes.Known.label:SetText(L["Known"])
        scopes.Unknown.label:SetText(L["Unknown"])
        scopes.All.label:SetText(L["All"])
        for key, button in pairs(scopes) do button:SetActive(key == active) end

        -- Update controls inside the Filter popover.
        sortTitle:SetText(L["Sort"])
        showTitle:SetText(L["Show"])
        qualityTitle:SetText(L["Quality"])
        for _, key in ipairs(ORDERS) do
            sortButtons[key].label:SetText(L[ORDER_NAMES[key]])
            sortButtons[key]:SetActive(orderBy == key)
            sortButtons[key]:SetUsable(not favourites)
        end
        narrowChecks.Makeable.label:SetText(active == "Unknown" and L["Can learn"] or L["Can make"])
        narrowChecks.Skill.label:SetText(L["Gives skill"])
        narrowChecks.Favourite.label:SetText(L["Favourites"])
        for key, check in pairs(narrowChecks) do check:SetActive(conditions[key] or favourites and key == "Favourite") end
        narrowChecks.Favourite:SetUsable(not favourites)
        for _, q in ipairs(QUALITIES) do
            local button = qualityButtons[q[1]]
            button.label:SetText(L[q[2]])
            button.hint = L["Filter by item quality"]
            button:SetActive(qualities[q[1]] == true)
        end
        menuReset.label:SetText(L["Reset filters"])
        menuReset:SetUsable(fCount > 0 or query ~= "")

        legend()
        back.label:SetText(L["Back"])
        UI.Toggle(back, #history > 0)
        details:SetBack(#history > 0)
        search.placeholder:SetText(L["Search by recipe or reagent"])
        local hasQuery = query ~= ""
        UI.Toggle(clearSearch, hasQuery)
        clearSearch.hint = L["Clear search"]
        count:ClearAllPoints()
        count:SetPoint("RIGHT", hasQuery and -24 or -8, 0)
        search:SetPoint("BOTTOMRIGHT", hasQuery and -52 or -34, 2)
        empty:SetText(emptyText(active))
        UI.Toggle(empty, #shown == 0)
        reset.label:SetText(L["Reset search"])
        UI.Toggle(reset, #shown == 0 and (query ~= "" or fCount > 0))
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

    local function resetAll()
        wipe(conditions)
        wipe(qualities)
        specFilter = nil
        Core.char.order = "group"
        search:SetText("")
        refresh()
        selectFirst()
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
            Core.char.collapsed[value.key] = value.open or nil
        elseif UI.LinkRecipe(value) then
            return
        else
            wipe(history)
            select(value)
        end
        refresh(true)
    end)
    activeList = list
    list:SetPoint("TOPLEFT", G.margin, -62)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 30)

    details = UI.RecipeDetails(view, function(id) view:Follow(id) end, function(id)
        Core.char.favourites[id] = not Core.char.favourites[id] or nil
        select(id)
        refresh(true)
    end)
    details:SetPoint("TOPLEFT", left, "TOPRIGHT", G.gap, 0)
    details:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Clean 2-row control bar: Row 1 = Search (with X) + Filters popover; Row 2 = Known / Unknown / All.
    search = UI.EditBox(left, 2 * G.third + G.space, function(text)
        query = text
        if profession then refresh() end
    end)
    search.placeholder = UI.Text(search, nil, C.muted)
    search.placeholder:SetPoint("LEFT", 0, 0)
    search.panel:SetPoint("TOPLEFT", G.margin, -G.margin)
    count = UI.Text(search.panel, nil, C.muted, "RIGHT") -- recipes in the list
    count:SetPoint("RIGHT", -8, 0)
    clearSearch = CreateFrame("Button", nil, search.panel)
    clearSearch:SetWidth(18)
    clearSearch:SetHeight(18)
    clearSearch:SetPoint("RIGHT", -3, 0)
    clearSearch.label = UI.Text(clearSearch, "GameFontNormalSmall", C.muted, "CENTER")
    clearSearch.label:SetAllPoints()
    clearSearch.label:SetText("X")
    clearSearch:SetScript("OnEnter", function(self)
        self.label:SetTextColor(unpack(C.hoverText))
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.hint or "")
        GameTooltip:Show()
    end)
    clearSearch:SetScript("OnLeave", function(self)
        self.label:SetTextColor(unpack(C.muted))
        GameTooltip:Hide()
    end)
    clearSearch:SetScript("OnClick", function()
        search:SetText("")
        search:ClearFocus()
    end)
    clearSearch:Hide()
    search:SetPoint("BOTTOMRIGHT", -34, 2)

    filterBtn = UI.Button(left, G.third, function()
        UI.Toggle(filterMenu, not filterMenu:IsShown())
        refresh(true)
    end)
    filterBtn:SetPoint("TOPRIGHT", -G.margin, -G.margin)
    local arrow = filterBtn:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(UI.SORT_ARROW)
    arrow:SetTexCoord(0, 0.5625, 0, 1)
    arrow:SetWidth(9)
    arrow:SetHeight(8)
    arrow:SetPoint("RIGHT", -6, 0)
    arrow:SetVertexColor(unpack(C.title))
    filterBtn.label:SetPoint("RIGHT", -16, 0)

    local function choose(key)
        return { key, function()
            scope = key
            refresh()
            selectFirst()
        end }
    end
    scopes = UI.ButtonRow(left, -G.margin - 26, { choose("Known"), choose("Unknown"), choose("All") })

    specChip = UI.Button(left, G.inner, function()
        specFilter = nil
        refresh()
        selectFirst()
    end)
    specChip:SetHeight(20)
    specChip:SetPoint("TOPLEFT", G.margin, -G.margin - 52)
    specChip:Hide()

    -- Sleek floating Filter popover aligned pixel-for-pixel with the column controls (Sort + Show + Quality + Reset).
    local POP_W = G.inner
    filterMenu = UI.Panel(view, nil, true)
    filterMenu:SetWidth(POP_W)
    filterMenu:SetHeight(262)
    filterMenu:SetFrameStrata("DIALOG")
    filterMenu:SetPoint("TOPRIGHT", filterBtn, "BOTTOMRIGHT", 0, -4)
    filterMenu:EnableMouse(true)
    filterMenu:Hide()

    sortTitle = UI.Text(filterMenu, "GameFontNormalSmall", C.title)
    sortTitle:SetPoint("TOPLEFT", 12, -12)
    sortButtons = {}
    local sw = (POP_W - 24 - 2 * G.space) / 3
    for i, key in ipairs(ORDERS) do
        local b = UI.Button(filterMenu, sw, function()
            Core.char.order = key
            refresh()
        end)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * (sw + G.space), -28)
        sortButtons[key] = b
    end

    showTitle = UI.Text(filterMenu, "GameFontNormalSmall", C.title)
    showTitle:SetPoint("TOPLEFT", 12, -62)
    narrowChecks = {}
    for i, key in ipairs({ "Makeable", "Skill", "Favourite" }) do
        local c = UI.Check(filterMenu, POP_W - 28, function()
            conditions[key] = not conditions[key] or nil
            if key == "Favourite" and conditions[key] then scope = "All" end
            refresh()
            selectFirst()
        end)
        c:SetPoint("TOPLEFT", 12, -80 - (i - 1) * 24)
        narrowChecks[key] = c
    end

    qualityTitle = UI.Text(filterMenu, "GameFontNormalSmall", C.title)
    qualityTitle:SetPoint("TOPLEFT", 12, -158)
    qualityButtons = {}
    local qw = (POP_W - 24 - G.space) / 2
    for i, q in ipairs(QUALITIES) do
        local level = q[1]
        local b = UI.Button(filterMenu, qw, function()
            qualities[level] = not qualities[level] or nil
            refresh()
            selectFirst()
        end)
        b.textColor = q[3]
        local col, rowIdx = (i - 1) % 2, math.floor((i - 1) / 2)
        b:SetPoint("TOPLEFT", 12 + col * (qw + G.space), -174 - rowIdx * 26)
        qualityButtons[level] = b
    end

    menuReset = UI.Button(filterMenu, POP_W - 24, resetAll)
    menuReset:SetPoint("BOTTOMLEFT", 12, 10)

    back = UI.Button(details, 68, function() follow(table.remove(history)) end)
    back:SetHeight(24)
    back:SetPoint("RIGHT", details.star, "LEFT", -G.space, 0)
    legend = UI.SourceLegend(left, G.margin + 4, G.lower + 4, G.inner)
    empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")

    -- extra: pixels the left column is wider than the others. The buttons stay on the grid, the list takes the rest.
    function view:SetExtra(extra)
        extraWidth = extra
        left:SetWidth(G.column + extra)
        local third = (G.inner + extra - 2 * G.space) / 3
        search.panel:SetWidth(2 * third + G.space)
        filterBtn:SetWidth(third)
        for i, button in ipairs({ scopes.Known, scopes.Unknown, scopes.All }) do
            button:SetWidth(third)
            button:SetPoint("TOPLEFT", G.margin + (i - 1) * (third + G.space), -G.margin - 26)
        end
        specChip:SetWidth(G.inner + extra)
        legend(G.inner + extra)
        empty:SetWidth(G.inner + extra - 40)
        list:Draw()
    end
    empty:SetPoint("TOP", 0, -40)
    reset = UI.Button(list, G.half, resetAll)
    reset:SetPoint("TOP", empty, "BOTTOM", 0, -12)

    view:SetScript("OnHide", function() filterMenu:Hide() end)

    -- line: a skill line or UI.FAVOURITES. recipe: set while following a reagent, so the way back is kept.
    function view:SetProfession(line, recipe)
        if line ~= profession then
            specFilter = nil
            filterMenu:Hide()
        end
        profession = line
        if not recipe then wipe(history) end
        if recipe then select(recipe) end
        refresh()
        if not recipe then selectFirst() end
    end

    -- Filters the list to the exclusive recipes of one specialization (or clears when nil / repeated).
    function view:SetSpecFilter(specId)
        specFilter = specFilter ~= specId and specId or nil
        if specFilter then scope = "All" end
        refresh()
        selectFirst()
    end
    function view:SpecFilter() return specFilter end

    -- Opens a recipe of any profession and remembers the way back.
    function view:Follow(id)
        if id == list.selected then return end
        table.insert(history, list.selected)
        follow(id)
    end

    function view:Selected() return list.selected end

    -- New data for what is already on screen.
    function view:Refresh()
        select(list.selected)
        refresh(true)
    end
    return view
end
