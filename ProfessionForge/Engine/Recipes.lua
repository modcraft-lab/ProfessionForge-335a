local _, PF = ...
PF.Engine = { Recipes = {} }
local Recipes = PF.Engine.Recipes
local data = PF.Data.recipes

-- Field positions of PF.Data.recipes, see tools/build_data.mjs.
local PROFESSION, GROUP, YELLOW, GREY, PRODUCT, MIN, MAX, ICON, ENCHANT, FOCUS, TOOLS, TOOL_ITEMS, COOLDOWN, REAGENT =
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14

function Recipes.Profession(id) return data[id] and data[id][PROFESSION] end
function Recipes.Made(id) return data[id][MIN], data[id][MAX] end
function Recipes.Cooldown(id) return data[id][COOLDOWN] or nil end
function Recipes.Focus(id) return data[id][FOCUS] or nil end
function Recipes.IsEnchant(id) return data[id][ENCHANT] end

-- Cooldown group key for long craft cooldowns (>= 1h): all 39 Alchemy transmutes share one 20h category cooldown
-- (Spell.dbc category 310), while every other long cooldown (Icy Prism, Glacial Bag, Research, etc.) is tracked on its own.
function Recipes.CooldownGroup(id)
    local r = data[id]
    local cd = r and r[COOLDOWN]
    if not cd or cd < 3600 then return nil end
    if r[PROFESSION] == 171 and cd == 72000 then return "transmute" end
    return id
end

local longCooldowns
function Recipes.LongCooldowns(line)
    if not longCooldowns then
        longCooldowns = {}
        for id, r in pairs(data) do
            if r[COOLDOWN] and r[COOLDOWN] >= 3600 then
                local p = r[PROFESSION]
                longCooldowns[p] = longCooldowns[p] or {}
                table.insert(longCooldowns[p], id)
            end
        end
        for _, list in pairs(longCooldowns) do table.sort(list) end
    end
    return longCooldowns[line] or {}
end

-- Tool categories (a kind of tool, such as any blacksmith hammer) and exact tool items.
function Recipes.Tools(id) return data[id][TOOLS] or {}, data[id][TOOL_ITEMS] or {} end

-- nil when the result is not fixed (inscription and alchemy research).
function Recipes.Product(id) return data[id][PRODUCT] or nil end

-- Character level needed to use the product; nil for an enchant or a result that is not fixed.
function Recipes.RequiredLevel(id)
    local item = not data[id][ENCHANT] and PF.Data.items[data[id][PRODUCT]]
    return item and item[7] or nil
end

-- Item quality of the crafted product (1..5), or nil for an enchant or a result that is not fixed.
function Recipes.Quality(id)
    local item = not data[id][ENCHANT] and PF.Data.items[data[id][PRODUCT]]
    return item and item[2] or nil
end

-- A crafted item shows its own icon; an enchant has only the spell icon.
function Recipes.Icon(id)
    local r = data[id]
    local item = not r[ENCHANT] and r[PRODUCT] and PF.Data.items[r[PRODUCT]]
    return item and item[1] or r[ICON]
end

-- Skill at which the recipe turns yellow, green and grey.
function Recipes.Thresholds(id)
    local r = data[id]
    return r[YELLOW], math.floor((r[YELLOW] + r[GREY]) / 2), r[GREY]
end

function Recipes.Color(id, rank)
    local yellow, green, grey = Recipes.Thresholds(id)
    if rank >= grey then return "grey" end
    if rank >= green then return "green" end
    if rank >= yellow then return "yellow" end
    return "orange"
end

-- for item, count in Recipes.Reagents(id) do
function Recipes.Reagents(id)
    local r, i = data[id], REAGENT - 2
    return function()
        i = i + 2
        if r[i] then return r[i], r[i + 1] end
    end
end

-- All recipes of a profession, highest skill first. The list is shared: do not change it.
local lists
function Recipes.List(profession)
    if not lists then
        lists = {}
        for id, r in pairs(data) do
            lists[r[PROFESSION]] = lists[r[PROFESSION]] or {}
            table.insert(lists[r[PROFESSION]], id)
        end
        for _, list in pairs(lists) do
            table.sort(list, function(a, b)
                if data[a][YELLOW] ~= data[b][YELLOW] then return data[a][YELLOW] > data[b][YELLOW] end
                return a < b
            end)
        end
    end
    return lists[profession] or {}
end

function Recipes.Group(id) return data[id][GROUP] end

-- Splits recipes into { { id, recipes = { ... } }, ... } by keyOf(recipe), keeping their order inside a group.
function Recipes.Groups(ids, keyOf)
    local byKey, out = {}, {}
    for _, id in ipairs(ids) do
        local key = keyOf(id)
        if not byKey[key] then
            byKey[key] = { id = key, recipes = {} }
            table.insert(out, byKey[key])
        end
        table.insert(byKey[key].recipes, id)
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- Every item that some recipe needs.
local reagentItems
function Recipes.ReagentItems()
    if not reagentItems then
        local seen = {}
        reagentItems = {}
        for id in pairs(data) do
            for item in Recipes.Reagents(id) do
                if not seen[item] then
                    seen[item] = true
                    table.insert(reagentItems, item)
                end
            end
        end
    end
    return reagentItems
end

-- Every recipe that makes an item, lowest yellow threshold first (shared list: do not mutate).
local makers
local EMPTY_MAKERS = {}
function Recipes.Makers(item)
    if not makers then
        makers = {}
        for id, r in pairs(data) do
            local product = not r[ENCHANT] and r[PRODUCT]
            if product then
                makers[product] = makers[product] or {}
                table.insert(makers[product], id)
            end
        end
        for _, list in pairs(makers) do
            table.sort(list, function(a, b)
                if data[a][YELLOW] ~= data[b][YELLOW] then return data[a][YELLOW] < data[b][YELLOW] end
                return a < b
            end)
        end
    end
    return makers[item] or EMPTY_MAKERS
end

-- The recipe that makes an item: the first one that accept(recipe) likes, otherwise the one learned first
-- (or nil when strict is true and none passes accept).
function Recipes.Maker(item, accept, strict)
    local list = Recipes.Makers(item)
    if #list == 0 then return end
    for _, id in ipairs(accept and list or {}) do
        if accept(id) then return id end
    end
    if not strict then return list[1] end
end

-- textOf(id) -> lower-case text to search in; query must be lower-case too. Every word must be found.
-- accept(id): optional further condition.
function Recipes.Filter(list, query, textOf, accept)
    local words, out = {}, {}
    for word in query:gmatch("%S+") do table.insert(words, word) end
    for _, id in ipairs(list) do
        local ok = not accept or accept(id)
        for i = 1, ok and #words or 0 do
            if not textOf(id):find(words[i], 1, true) then ok = false; break end
        end
        if ok then table.insert(out, id) end
    end
    return out
end
