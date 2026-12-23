local _, PF = ...
local UI, L, Locales, Recipes, Sources = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes, PF.Engine.Sources
local C = UI.colors
local Character, DungeonLink = PF.Game.Character, PF.Game.DungeonLink

-- How every kind of source is named and colored. short: for the narrow column of the recipe list.
UI.kinds = {
    auto = { name = "With the profession", short = "Automatic", color = C.enough },
    trainer = { name = "Trainer", color = C.enough },
    vendor = { name = "Vendor", color = C.star },
    quest = { name = "Quest", color = C.craft },
    talk = { name = "Conversation", color = C.star },
    read = { name = "Read on the spot", short = "Read", color = C.star },
    crafted = { name = "Made by players", short = "Crafted", color = C.craft },
    discovery = { name = "Discovery", color = C.bank },
    drop = { name = "Drop", color = C.others },
    chest = { name = "Chest", color = C.others },
    container = { name = "Found inside", short = "Inside", color = C.others },
    world = { name = "World drop", short = "World", color = C.others },
    otherside = { name = "Only for the other faction", short = "Other side", color = C.muted },
    unused = { name = "Probably not in the game", short = "Not in game", color = C.muted },
    none = { name = "Source unknown", short = "Unknown source", color = C.muted },
}

local money = UI.Money

-- What a vendor asks: coins, honor, arena points, items.
local function price(source)
    local parts = {}
    local cost = source.cost and PF.Data.costs[source.cost]
    if cost then
        if cost.honor then table.insert(parts, L["%d honor"]:format(cost.honor)) end
        if cost.arena then table.insert(parts, L["%d arena points"]:format(cost.arena)) end
        for _, item in ipairs(cost.items or {}) do table.insert(parts, item[2] .. " x " .. UI.ItemName(item[1])) end
    elseif (source.price or 0) > 0 then
        table.insert(parts, money(source.price))
    end
    return table.concat(parts, ", ")
end

local function placeText(source)
    if source.kind == "crafted" then return Locales.Name("professions", Recipes.Profession(source.recipe)) end
    if source.starter then return L["place unknown"] end
    if not source.place then return (source.npc or source.object) and L["place unknown"] or "" end
    local name = Locales.Name("places", source.place)
    if source.x then return string.format("%s %.0f, %.0f", name, source.x, source.y) end
    return source.more and L["%s and elsewhere"]:format(name) or name
end

local function percent(chance) return (chance < 1 and "%.1f%%" or "%.0f%%"):format(chance) end

-- Name of who or what has the recipe, with the chance of a drop.
local function ownerText(source)
    local name = source.quest and Locales.Name("quests", source.quest) or source.npc and Locales.Name("npcs", source.npc)
        or source.object and Locales.Name("objects", source.object) or source.container and Locales.Name("items", source.container)
    if source.kind == "world" then return L["Creatures of level %d-%d"]:format(source.from, source.to) end
    if source.kind == "auto" then return L["Learned together with the profession"] end
    if source.kind == "unused" then return L["No item and no spell teaches it"] end
    if source.kind == "crafted" then return (Locales.Name("recipes", source.recipe)) end
    if source.kind == "discovery" then
        return source.recipe and L["By chance, while crafting %s"]:format((Locales.Name("recipes", source.recipe))) or L["By chance, while crafting"]
    end
    return source.chance and name .. "  " .. UI.Paint(percent(source.chance), C.muted) or name
end

-- { text, whether the character has it } for everything a source asks for.
local function needsOf(source, who)
    local out = {}
    local function add(text, met) table.insert(out, { text = text, met = met }) end
    if (source.skill or 0) > 1 then add(L["Skill %d"]:format(source.skill), who.rank >= source.skill) end
    local level = math.max(source.level or 0, source.questLevel or 0)
    if level > 1 then add(L["Level %d"]:format(level), who.level >= level) end
    if source.spell then add((GetSpellInfo(source.spell)), who.Knows(source.spell)) end
    if source.faction then
        add(string.format("%s: %s", Locales.Name("factions", source.faction), _G["FACTION_STANDING_LABEL" .. source.standing + 1]),
            who.Standing(source.faction) >= source.standing)
    end
    if source.npcFaction and source.npcFaction ~= source.faction and who.Standing(source.npcFaction) < 3 then
        add(string.format("%s: %s", Locales.Name("factions", source.npcFaction), _G["FACTION_STANDING_LABEL4"]), false)
    end
    if source.achievement then add((select(2, GetAchievementInfo(source.achievement))), who.Achieved(source.achievement)) end
    return out
end

-- Sources in the order to visit them: by kind, the player's zone first, then by place and name.
local function sorted(recipe)
    local list, closed = Sources.Of(recipe, Character.Side())
    local here = GetRealZoneText()
    for _, source in ipairs(list) do
        source.owner, source.where = ownerText(source), placeText(source)
        local near = source.place and Locales.MatchesClient() and Locales.Name("places", source.place) == here
        source.order = string.format("%02d%d%s", Sources.Rank(source.kind), near and 0 or 1,
            source.chance and string.format("%09.4f", 100 - source.chance) or source.where .. source.owner)
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list, closed
end

local COLLAPSE_AT = 3 -- show top 3 nearest trainers/vendors, collapse the rest under "+ Show N more"

-- List rows: { left, right, color } for a heading, and the same with source for a place to go.
local function rowsFor(recipe, expanded)
    local rows, who = {}, Character.For(recipe)
    local list, closed = sorted(recipe)
    local previous, shownInGroup, hiddenInGroup = nil, 0, 0
    local function flushHidden(groupKey)
        if hiddenInGroup > 0 then
            table.insert(rows, {
                left = L["+ Show %d more..."]:format(hiddenInGroup),
                color = C.title,
                toggleGroup = groupKey,
            })
        elseif expanded[groupKey] and shownInGroup > COLLAPSE_AT then
            table.insert(rows, {
                left = L["Hide extra"],
                color = C.muted,
                toggleGroup = groupKey,
            })
        end
        shownInGroup, hiddenInGroup = 0, 0
    end
    for _, source in ipairs(list) do
        local heading = table.concat({
            source.kind, source.item or "", source.price or "", source.cost or "",
            source.skill or "", source.level or "", source.questLevel or "", source.spell or "",
            source.faction or "", source.standing or "", source.questDone or "", source.achievement or "", source.event or "",
        }, ":")
        if heading ~= previous then
            if previous then flushHidden(previous) end
            previous = heading
            local ask = price(source)
            table.insert(rows, { left = L[UI.kinds[source.kind].name], right = ask, color = UI.kinds[source.kind].color })
            if source.item then
                local r, g, b = GetItemQualityColor(PF.Data.patterns[source.item].quality)
                table.insert(rows, { left = UI.ItemName(source.item), color = { r, g, b }, item = source.item })
            end
            if source.event then
                table.insert(rows, { left = L["Seasonal event: %s"]:format((Locales.Name("events", source.event))), color = C.star })
            end
            local needs = {}
            for _, need in ipairs(needsOf(source, who)) do
                table.insert(needs, UI.Paint(need.text, need.met and C.enough or C.short))
            end
            if #needs > 0 then table.insert(rows, { left = table.concat(needs, "   ") }) end
            if source.questDone then
                local done = who.CompletedQuest(source.questDone)
                table.insert(rows, { left = UI.Paint(L["After the quest: %s"]:format((Locales.Name("quests", source.questDone))), done and C.enough or C.short) })
            end
        end
        local collapsible = source.kind == "trainer" or source.kind == "vendor"
        if collapsible and not expanded[heading] and shownInGroup >= COLLAPSE_AT then
            hiddenInGroup = hiddenInGroup + 1
        else
            shownInGroup = shownInGroup + 1
            local djMatch = DungeonLink.Find(source)
            local rightText = source.where
            if djMatch then
                local tag = UI.Paint("[DJ]", C.others)
                rightText = rightText ~= "" and (rightText .. "  " .. tag) or tag
            end
            table.insert(rows, { left = source.owner, right = rightText, source = source, dj = djMatch })
        end
    end
    if previous then flushHidden(previous) end
    if #rows == 0 then table.insert(rows, { left = L[UI.kinds[closed and "otherside" or "none"].name], color = C.muted }) end
    return rows
end

local function createRow(row)
    row.right = UI.Text(row, nil, C.muted, "RIGHT")
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetHeight(14)
    row.left = UI.Text(row)
    row.left:SetHeight(14)
    row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    row:SetScript("OnEnter", function(self)
        local value = self.value
        if value.item then
            PF.Core.ShowItemTooltip(self, value.item, UI.ItemName(value.item))
        elseif value.source then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(value.source.owner)
            local giver
            if value.source.starter then
                giver = L["Starts from the item: %s"]:format((Locales.Name("items", value.source.starter)))
            elseif value.source.quest then
                giver = value.source.npc and Locales.Name("npcs", value.source.npc) or Locales.Name("objects", value.source.object)
            end
            if giver then GameTooltip:AddLine(giver, unpack(C.text)) end
            if value.source.where ~= "" then GameTooltip:AddLine(value.source.where, unpack(C.text)) end
            if value.source.limited then GameTooltip:AddLine(L["Limited stock"], unpack(C.short)) end
            if value.dj then
                GameTooltip:AddLine(value.dj.bossIndex
                    and L["Click: open boss in DungeonJourney"]
                    or L["Click: open dungeon in DungeonJourney"], unpack(C.enough))
            end
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function fillRow(row, value)
    row.left:SetText(value.left)
    row.left:SetTextColor(unpack(value.color or C.text))
    row.left:SetPoint("LEFT", value.source and 14 or 4, 0)
    row.right:SetText(value.right or "")
end

-- A scrolling list of every place where a recipe can be learned.
function UI.WhereToLearn(parent)
    local view = CreateFrame("Frame", nil, parent)
    local title = UI.Text(view, "GameFontNormalSmall", C.title)
    title:SetPoint("TOPLEFT", 4, 0)
    local recipe, expanded = nil, {}
    local list
    list = UI.List(view, createRow, fillRow, function(value)
        if value.toggleGroup then
            expanded[value.toggleGroup] = not expanded[value.toggleGroup] or nil
            if recipe then list:SetValues(rowsFor(recipe, expanded), true) end
        elseif value.item then
            UI.LinkItem(value.item)
        elseif value.source and value.source.starter and UI.LinkItem(value.source.starter) then
            return
        elseif value.dj and value.source then
            DungeonLink.Open(value.source)
        end
    end)
    list:SetPoint("TOPLEFT", 0, -16)
    list:SetPoint("BOTTOMRIGHT", 0, 0)
    function view:SetRecipe(id)
        if id ~= recipe then wipe(expanded) end
        local owned = Character.OwnedItem(id)
        title:SetText(owned and L["You already have: %s"]:format(UI.ItemName(owned)) or L["Where to learn"])
        title:SetTextColor(unpack(owned and C.enough or C.title))
        list:SetValues(rowsFor(id, expanded), id == recipe)
        recipe = id
    end
    return view
end
