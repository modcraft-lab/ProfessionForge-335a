local _, PF = ...
PF.Engine.Craftable = {}
local Craftable, Recipes = PF.Engine.Craftable, PF.Engine.Recipes

-- More than this is no limit at all: every reagent is sold by merchants.
local ENDLESS = 10000

-- have(item) -> amount on hand, math.huge for what can always be bought. Only amounts matter: casts and counters of other addons cannot change the result.
function Craftable.Direct(id, have)
    local times
    for item, need in Recipes.Reagents(id) do
        local can = math.floor(have(item) / need)
        times = times and math.min(times, can) or can
    end
    return times
end

-- A stock to spend from. It asks have(item) once per item and never changes the source.
function Craftable.Stock(have)
    return setmetatable({}, { __index = function(stock, item)
        stock[item] = have(item)
        return stock[item]
    end })
end

-- Spends the reagents of a recipe; missing ones are crafted first by recipes that knows(recipe) accepts.
-- steps (optional) receives { recipe, count } of those crafts, in the order to do them.
-- missing (optional) receives [item] = amount; without it the function returns false at the first shortage.
function Craftable.Spend(id, times, stock, knows, steps, missing)
    local making = {} -- stops circles such as transmuting back and forth

    local function supply(item, amount)
        local taken = math.min(stock[item], amount)
        stock[item] = stock[item] - taken
        amount = amount - taken
        if amount == 0 then return true end

        -- A recipe with a cooldown cannot supply a batch; try every maker that the character knows.
        local maker = not making[item] and Recipes.Maker(item, function(recipe)
            return knows(recipe) and not Recipes.Cooldown(recipe)
        end, true)
        if not maker then
            if missing then missing[item] = (missing[item] or 0) + amount end
            return missing ~= nil
        end
        local made = Recipes.Made(maker)
        local runs = math.ceil(amount / made)
        making[item] = true
        for reagent, need in Recipes.Reagents(maker) do
            if not supply(reagent, need * runs) then return false end
        end
        making[item] = nil
        if steps then table.insert(steps, { recipe = maker, count = runs }) end
        stock[item] = stock[item] + runs * made - amount
        return true
    end

    local product = Recipes.Product(id)
    if product then making[product] = true end
    for item, need in Recipes.Reagents(id) do
        if not supply(item, need * times) then return false end
    end
    return true
end

-- Same as Direct, but missing reagents may be crafted first.
-- Every unit of stock is spent once, even when several reagents are made from the same material.
function Craftable.Deep(id, have, knows)
    local function possible(times) return Craftable.Spend(id, times, Craftable.Stock(have), knows) end
    local low, high = 0, 1
    while possible(high) do
        if high > ENDLESS then return math.huge end
        low, high = high, high * 2
    end
    while high - low > 1 do
        local middle = math.floor((low + high) / 2)
        if possible(middle) then low = middle else high = middle end
    end
    return low
end
