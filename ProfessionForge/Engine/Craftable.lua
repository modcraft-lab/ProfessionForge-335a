local _, PF = ...
PF.Engine.Craftable = {}
local Craftable, Recipes = PF.Engine.Craftable, PF.Engine.Recipes

-- have(item) -> amount on hand. Only amounts matter: casts and counters of other addons cannot change the result.
function Craftable.Direct(id, have)
    local times
    for item, need in Recipes.Reagents(id) do
        local can = math.floor(have(item) / need)
        times = times and math.min(times, can) or can
    end
    return times
end

-- Same, but missing reagents may be crafted first. knows(recipe) -> true when the character can craft it.
-- Every unit of stock is spent once, even when several reagents are made from the same material.
function Craftable.Deep(id, have, knows)
    local left, making

    local function spend(item, amount)
        left[item] = left[item] or have(item)
        local taken = math.min(left[item], amount)
        left[item] = left[item] - taken
        amount = amount - taken
        if amount == 0 then return true end

        -- A recipe with a cooldown cannot supply a batch. "making" stops circles such as transmuting back and forth.
        local maker = not making[item] and Recipes.Maker(item, knows)
        if not maker or not knows(maker) or Recipes.Cooldown(maker) then return false end
        local made = Recipes.Made(maker)
        local runs = math.ceil(amount / made)
        making[item] = true
        for reagent, need in Recipes.Reagents(maker) do
            if not spend(reagent, need * runs) then return false end
        end
        making[item] = nil
        left[item] = left[item] + runs * made - amount
        return true
    end

    local function possible(times)
        left, making = {}, {}
        local product = Recipes.Product(id)
        if product then making[product] = true end
        for item, need in Recipes.Reagents(id) do
            if not spend(item, need * times) then return false end
        end
        return true
    end

    local low, high = 0, 1
    while possible(high) do low, high = high, high * 2 end
    while high - low > 1 do
        local middle = math.floor((low + high) / 2)
        if possible(middle) then low = middle else high = middle end
    end
    return low
end
