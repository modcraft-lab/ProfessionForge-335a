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

-- The list is sorted by one of these in turn. Groups are named by nameOf(key).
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
    local list, details, search, clearSearch, back, empty, reset, count, legend, order, scopeBar, scopes, narrow, qStrip, qLabel, qReset, qualityButtons, specChip
    local specFilter -- optional specialization spell ID filter set from SpecsPanel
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

        UI.Toggle(specChip, specFilter ~= nil)
        if specFilter then
            specChip.label:SetText(L["Spec: %s  (click to clear)"]:format((Locales.Name("specs", specFilter))))
            specChip:SetActive(true)
        end
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", G.margin, specFilter and -136 or -112)
        list:SetPoint("BOTTOMRIGHT", -G.margin, 30)
        list:SetValues(grouping and rowsByGroup(groups, query ~= "") or shown, keep)

        count:SetText(#shown)
        order.label:SetText(L[ORDER_NAMES[favourites and "group" or orderBy]])
        order.hint = L["Show by group, by skill level or by source"]
        order:SetUsable(not favourites)

        scopes.Known.label:SetText(L["Known"])
        scopes.Unknown.label:SetText(L["Unknown"])
        scopes.All.label:SetText(L["All"])
        for key, button in pairs(scopes) do button:SetActive(key == active) end
        narrow.Makeable.label:SetText(active == "Unknown" and L["Can learn"] or L["Can make"])
        narrow.Skill.label:SetText(L["Gives skill"])
        narrow.Favourite.label:SetText(L["Favourites"])
        for key, button in pairs(narrow) do button:SetActive(conditions[key] or favourites and key == "Favourite") end
        narrow.Favourite:SetUsable(not favourites)
        local anyQuality = next(qualities) ~= nil
        qLabel:SetText(L["Quality:"])
        for _, q in ipairs(QUALITIES) do
            qualityButtons[q[1]]:Update(qualities[q[1]] == true, anyQuality)
        end
        qReset.label:SetText(anyQuality and L["Reset"] or L["All"])
        if anyQuality then
            qReset:Enable()
            qReset.label:SetTextColor(unpack(C.title))
        else
            qReset:Disable()
            qReset.label:SetTextColor(unpack(C.muted))
        end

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
        UI.Toggle(reset, #shown == 0 and (query ~= "" or next(conditions) ~= nil or next(qualities) ~= nil or specFilter ~= nil))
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
    list:SetPoint("TOPLEFT", G.margin, -112)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 30)

    details = UI.RecipeDetails(view, function(id) view:Follow(id) end, function(id)
        Core.char.favourites[id] = not Core.char.favourites[id] or nil
        select(id)
        refresh(true)
    end)
    details:SetPoint("TOPLEFT", left, "TOPRIGHT", G.gap, 0)
    details:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Four direct rows on one shared grid: Search + Sort, Scope, Narrow filters, Quality toggles.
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

    order = UI.Button(left, G.third, function()
        for i, key in ipairs(ORDERS) do
            if key == Core.char.order then
                Core.char.order = ORDERS[i % #ORDERS + 1]
                break
            end
        end
        refresh()
    end)
    order:SetPoint("TOPRIGHT", -G.margin, -G.margin)

    -- Four visually distinct levels (5S / Kanso): Search+Sort, Segmented Scope Bar, Calm Filter Chips, Quality Swatch Strip.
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
    scopeBar = UI.SegmentedBar(left, G.inner, { choose("Known"), choose("Unknown"), choose("All") })
    scopeBar:SetPoint("TOPLEFT", G.margin, -G.margin - 28)
    scopes = scopeBar.buttons

    narrow = {}
    for i, spec in ipairs({ toggle("Makeable"), toggle("Skill"), toggle("Favourite") }) do
        local chip = UI.FilterChip(left, G.third, spec[2])
        chip:SetPoint("TOPLEFT", G.margin + (i - 1) * (G.third + G.space), -G.margin - 55)
        narrow[spec[1]] = chip
    end

    -- Level 4: Whisper-quiet Quality Swatch micro-strip (4 equal tactile color bars + 1-click Reset).
    qStrip = CreateFrame("Frame", nil, left)
    qStrip:SetWidth(G.inner)
    qStrip:SetHeight(20)
    qStrip:SetPoint("TOPLEFT", G.margin, -G.margin - 80)
    local qRule = qStrip:CreateTexture(nil, "ARTWORK")
    qRule:SetTexture("Interface\\Buttons\\WHITE8X8")
    qRule:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.55)
    qRule:SetHeight(1)
    qRule:SetPoint("BOTTOMLEFT", 0, 0)
    qRule:SetPoint("BOTTOMRIGHT", 0, 0)
    qLabel = UI.Text(qStrip, "GameFontNormalSmall", C.muted)
    qLabel:SetPoint("LEFT", 4, 1)

    local SWATCH_W, SWATCH_H, SWATCH_GAP = 28, 12, 8
    local qGroup = CreateFrame("Frame", nil, qStrip)
    qGroup:SetWidth(#QUALITIES * SWATCH_W + (#QUALITIES - 1) * SWATCH_GAP)
    qGroup:SetHeight(16)
    qGroup:SetPoint("CENTER", qStrip, "CENTER", 0, 1)
    qualityButtons = {}
    for i, q in ipairs(QUALITIES) do
        local level, qKey, col = q[1], q[2], q[3]
        local b = CreateFrame("Button", nil, qGroup)
        b:SetWidth(SWATCH_W)
        b:SetHeight(SWATCH_H)
        b:SetHitRectInsets(-3, -3, -4, -4)
        b:SetPoint("LEFT", (i - 1) * (SWATCH_W + SWATCH_GAP), 0)
        b.rim = b:CreateTexture(nil, "BACKGROUND")
        b.rim:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.rim:SetAllPoints()
        b.pad = b:CreateTexture(nil, "BORDER")
        b.pad:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.pad:SetPoint("TOPLEFT", 1, -1)
        b.pad:SetPoint("BOTTOMRIGHT", -1, 1)
        b.pad:SetVertexColor(0.04, 0.035, 0.028, 1)
        b.swatch = b:CreateTexture(nil, "ARTWORK")
        b.swatch:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.swatch:SetVertexColor(unpack(col))
        b.qualityLevel, b.qualityKey = level, qKey
        function b:Update(active, anyActive)
            self.active, self.anyActive = active, anyActive
            local inset = active and 2 or 1
            self.swatch:ClearAllPoints()
            self.swatch:SetPoint("TOPLEFT", inset, -inset)
            self.swatch:SetPoint("BOTTOMRIGHT", -inset, inset)
            if active then
                self.rim:SetVertexColor(unpack(C.activeEdge))
                self:SetAlpha(1)
            elseif self.hovered then
                self.rim:SetVertexColor(unpack(C.hoverEdge))
                self:SetAlpha(1)
            else
                self.rim:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.85)
                self:SetAlpha(anyActive and 0.24 or 0.80)
            end
        end
        b:SetScript("OnClick", function()
            qualities[level] = not qualities[level] or nil
            refresh()
            selectFirst()
        end)
        b:SetScript("OnEnter", function(self)
            self.hovered = true
            self:Update(self.active, self.anyActive)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L[qKey], unpack(col))
            GameTooltip:AddLine(L["Filter by item quality"], 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self)
            self.hovered = false
            self:Update(self.active, self.anyActive)
            GameTooltip:Hide()
        end)
        qualityButtons[level] = b
    end
    view.qualityButtons = qualityButtons

    qReset = CreateFrame("Button", nil, qStrip)
    qReset:SetWidth(60)
    qReset:SetHeight(18)
    qReset:SetPoint("RIGHT", -2, 1)
    qReset.label = UI.Text(qReset, "GameFontNormalSmall", C.muted, "RIGHT")
    qReset.label:SetAllPoints()
    qReset:SetScript("OnClick", function()
        if not next(qualities) then return end
        wipe(qualities)
        refresh()
        selectFirst()
    end)
    qReset:SetScript("OnEnter", function(self)
        if next(qualities) then self.label:SetTextColor(unpack(C.hoverText)) end
    end)
    qReset:SetScript("OnLeave", function(self)
        self.label:SetTextColor(unpack(next(qualities) and C.title or C.muted))
    end)
    view.qualityReset = qReset

    specChip = UI.Button(left, G.inner, function()
        specFilter = nil
        refresh()
        selectFirst()
    end)
    specChip:SetHeight(20)
    specChip:SetPoint("TOPLEFT", G.margin, -112)
    specChip:Hide()

    back = UI.Button(details, 68, function() follow(table.remove(history)) end)
    back:SetHeight(24)
    back:SetPoint("RIGHT", details.star, "LEFT", -G.space, 0)
    legend = UI.SourceLegend(left, G.margin + 4, G.lower + 4, G.inner - 8)
    empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")

    -- extra: pixels the left column is wider than the others. The buttons stay on the grid, the list takes the rest.
    -- dragging: skip heavy per-row list:Draw() while dragging the splitter; rows stretch natively and re-fit on release.
    function view:SetExtra(extra, dragging)
        extraWidth = extra
        left:SetWidth(G.column + extra)
        local third = (G.inner + extra - 2 * G.space) / 3
        search.panel:SetWidth(2 * third + G.space)
        order:SetWidth(third)
        scopeBar:Resize(G.inner + extra)
        for i, button in ipairs({ narrow.Makeable, narrow.Skill, narrow.Favourite }) do
            button:SetWidth(third)
            button:SetPoint("TOPLEFT", G.margin + (i - 1) * (third + G.space), -G.margin - 55)
        end
        qStrip:SetWidth(G.inner + extra)
        specChip:SetWidth(G.inner + extra)
        legend(G.inner + extra - 8)
        empty:SetWidth(G.inner + extra - 40)
        if not dragging then list:Draw() end
    end
    empty:SetPoint("TOP", 0, -40)
    reset = UI.Button(list, G.half, resetAll)
    reset:SetPoint("TOP", empty, "BOTTOM", 0, -12)

    -- line: a skill line or UI.FAVOURITES. recipe: set while following a reagent, so the way back is kept.
    function view:SetProfession(line, recipe, showUnknown)
        if line ~= profession then specFilter = nil end
        profession = line
        if showUnknown and (scope or (TradeSkill.State(profession) and "Known" or "All")) == "Known" then scope = "Unknown" end
        if not recipe then wipe(history) end
        if recipe then select(recipe) end
        refresh()
        if recipe then list:Reveal(recipe) else selectFirst() end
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
