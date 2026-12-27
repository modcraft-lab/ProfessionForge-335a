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

-- Spends the reagents of a recipe; missing ones are crafted first by recipes that knows(recipe) accepts,
-- or supplied by optional `convert(item)` -> { { src, need, made, ... }, ... } (bag joins/splits & alt conversions).
-- steps (optional) receives { recipe, count } or { conv, target, count }, in the order to do them.
-- missing (optional) receives [item] = amount; without it the function returns false at the first shortage.
function Craftable.Spend(id, times, stock, knows, steps, missing, convert)
    local making = {} -- stops circles such as transmuting or splitting/joining back and forth

    local function rollback(snapshot, stepLen)
        for k in pairs(stock) do stock[k] = snapshot[k] end
        for k, v in pairs(snapshot) do stock[k] = v end
        if steps then for i = #steps, stepLen + 1, -1 do table.remove(steps, i) end end
    end

    local supply
    local function runMaker(item, amount, maker, strict)
        local made = Recipes.Made(maker)
        local runs = math.ceil(amount / made)
        making[item] = true
        local ok = true
        for reagent, need in Recipes.Reagents(maker) do
            if not supply(reagent, need * runs, strict) then ok = false; break end
        end
        making[item] = nil
        if ok then
            if steps then table.insert(steps, { recipe = maker, count = runs }) end
            stock[item] = stock[item] + runs * made - amount
            return true
        end
        return false
    end

    local function tryMakers(item, amount, strict)
        if making[item] then return false end
        local list, first = Recipes.Makers(item), nil
        for idx = 1, #list do
            local maker = list[idx]
            if knows(maker) and not Recipes.Cooldown(maker) then
                first = first or maker
                local snapshot = {}
                for k, v in pairs(stock) do snapshot[k] = v end
                local stepLen = steps and #steps or 0
                if runMaker(item, amount, maker, true) then return true end
                rollback(snapshot, stepLen)
            end
        end
        if not strict and missing and first then
            return runMaker(item, amount, first, false)
        end
        return false
    end

    supply = function(item, amount, strict)
        local taken = math.min(stock[item], amount)
        stock[item] = stock[item] - taken
        amount = amount - taken
        if amount == 0 then return true end

        -- 1. Prefer recipes the character already knows (matches Queue execution and skill-ups).
        if tryMakers(item, amount, strict) then return true end

        -- 2. Direct stock of 1-reagent bag joins/splits or accessible alt conversions (supports partial + combined stock).
        local convs = not making[item] and convert and convert(item) or nil
        if convs then
            local reduced = false
            for _, c in ipairs(convs) do
                if amount > 0 and not making[c.src] then
                    local availRuns = math.floor(stock[c.src] / c.need)
                    if availRuns > 0 then
                        local runs = math.min(math.ceil(amount / c.made), availRuns)
                        stock[c.src] = stock[c.src] - runs * c.need
                        if steps then table.insert(steps, { conv = c, target = item, count = runs }) end
                        local got = runs * c.made
                        if got >= amount then
                            stock[item] = stock[item] + (got - amount)
                            return true
                        end
                        amount, reduced = amount - got, true
                    end
                end
            end
            if reduced and tryMakers(item, amount, strict) then return true end

            -- 3. Chained conversions (e.g. Ore -> Bar -> Hardened Bar on a Miner alt) when direct stock was not enough.
            making[item] = true
            for _, c in ipairs(convs) do
                if not making[c.src] then
                    local snapshot = {}
                    for k, v in pairs(stock) do snapshot[k] = v end
                    local stepLen = steps and #steps or 0
                    local runs = math.ceil(amount / c.made)
                    if supply(c.src, runs * c.need, true) then
                        making[item] = nil
                        if steps then table.insert(steps, { conv = c, target = item, count = runs }) end
                        stock[item] = stock[item] + runs * c.made - amount
                        return true
                    end
                    rollback(snapshot, stepLen)
                end
            end
            making[item] = nil
        end

        if not strict and missing then
            missing[item] = (missing[item] or 0) + amount
            return true
        end
        return false
    end

    local product = Recipes.Product(id)
    if product then making[product] = true end
    for item, need in Recipes.Reagents(id) do
        if not supply(item, need * times, missing == nil) then return false end
    end
    return true
end

-- Same as Direct, but missing reagents may be crafted or converted first.
-- Every unit of stock is spent once, even when several reagents are made from the same material.
function Craftable.Deep(id, have, knows, convert)
    local function possible(times) return Craftable.Spend(id, times, Craftable.Stock(have), knows, nil, nil, convert) end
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
