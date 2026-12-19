local _, PF = ...
PF.Engine.Queue = {}
local Queue = PF.Engine.Queue
local Craftable, Recipes = PF.Engine.Craftable, PF.Engine.Recipes

-- A queue is a list of entries { recipe, left }. Only wanted results are stored. Crafts of missing reagents are
-- worked out from the stock every time, so the queue cannot disagree with the bags.

function Queue.Add(queue, recipe, count)
    for _, entry in ipairs(queue) do
        if entry.recipe == recipe then
            entry.left = entry.left + count
            return entry
        end
    end
    local entry = { recipe = recipe, left = count }
    table.insert(queue, entry)
    return entry
end

local function position(queue, entry)
    for i, other in ipairs(queue) do if other == entry then return i end end
end

function Queue.Remove(queue, entry)
    local i = position(queue, entry)
    if i then table.remove(queue, i) end
end

-- step: -1 is one place earlier, 1 is one place later; "last" moves to the end.
function Queue.Move(queue, entry, step)
    local i = position(queue, entry)
    if not i then return end
    local to = step == "last" and #queue or math.max(1, math.min(#queue, i + step))
    table.insert(queue, to, table.remove(queue, i))
end

-- have(item): amount in the bags, where crafting takes it from. haveAll(item): with the bank.
-- Returns rows in crafting order, what is missing for the whole queue, and what lies in the bank.
--   row = { recipe, count, entry }          a reagent to craft first, for that entry
--   row = { recipe, entry, count, wanted }  the entry itself; count of the wanted crafts are possible now
--   missing = { [item] = amount } to buy or gather, take = { [item] = amount } to bring from the bank
-- An entry without reagents keeps its place, does not hold the others, and nothing is crafted in vain for it.
function Queue.Plan(queue, have, knows, haveAll)
    local rows, missing, take = {}, {}, {}
    haveAll = haveAll or have
    local stock, whole = Craftable.Stock(have), Craftable.Stock(haveAll)
    for _, entry in ipairs(queue) do
        local id = entry.recipe
        local product, made = not Recipes.IsEnchant(id) and Recipes.Product(id), Recipes.Made(id)
        local count = math.min(entry.left, Craftable.Deep(id, function(item) return stock[item] end, knows))
        local steps = {}
        if count > 0 then Craftable.Spend(id, count, stock, knows, steps) end
        for _, step in ipairs(steps) do
            step.entry = entry
            table.insert(rows, step)
        end
        table.insert(rows, { recipe = id, entry = entry, count = count, wanted = entry.left })

        Craftable.Spend(id, entry.left, whole, knows, nil, missing)
        if product then -- later entries may use it
            stock[product] = stock[product] + count * made
            whole[product] = whole[product] + entry.left * made
        end
    end
    for item, rest in pairs(whole) do -- what is left over stays in the bank
        local needed = haveAll(item) - have(item) - rest
        if needed > 0 then take[item] = needed end
    end
    return rows, missing, take
end

-- The first row that can be crafted now. Everything it needs is already in the stock.
function Queue.Next(rows)
    for _, row in ipairs(rows) do if row.count > 0 then return row end end
end
