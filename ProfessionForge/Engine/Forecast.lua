local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Forecast = {}
local Forecast = PF.Engine.Forecast

local LOCAL_STATION = 4 -- focus objects above this ID stand in one place of the world (Moonwell, Black Anvil, ...)
local SELL_FIELD = 8    -- field of PF.Data.items: merchant sell price in copper

function Forecast.Made(id)
    local min, max = Recipes.Made(id)
    return (min + max) / 2
end

-- The item a recipe puts into the bags; nil for an enchant or a result that is not fixed.
function Forecast.Product(id) return not Recipes.IsEnchant(id) and Recipes.Product(id) or nil end

function Forecast.IsRemote(id) return (Recipes.Focus(id) or 0) > LOCAL_STATION end

-- Calls each(recipe, crafts) for everything a plan step crafts: the missing intermediates first, then its own recipe.
local function eachCraft(step, each)
    for _, sub in ipairs(step.make or {}) do each(sub.recipe, sub.crafts) end
    each(step.recipe, step.crafts or 1)
end
Forecast.EachCraft = eachCraft

local function getOwn(stockFn, stockTbl, item)
    if not stockFn then return 0 end
    local v = stockTbl[item]
    if v == nil then
        v = math.max(0, math.floor(stockFn(item) or 0))
        stockTbl[item] = v
    end
    return v
end
Forecast.OwnAt = getOwn

-- Read-only available own stock of `item` (direct + whole convertible units via `rawFor(item)`).
function Forecast.AvailStock(stockFn, stockTbl, rawFor, item)
    if not stockFn then return 0 end
    local total = getOwn(stockFn, stockTbl, item)
    if rawFor then
        for _, raw in ipairs(rawFor(item)) do
            local src, ratio = raw[1], raw[2]
            local avail = ratio and ratio > 0 and getOwn(stockFn, stockTbl, src) or 0
            if avail > 0 then
                if ratio < 1 then
                    total = total + math.floor(avail) * math.max(1, math.floor(1 / ratio + 0.5))
                else
                    total = total + math.floor(avail / ratio + 0.0001)
                end
            end
        end
    end
    return total
end

-- Spends up to `want` units of `item` from `stockTbl`, falling back to 1-source conversions from `rawFor(item)`
-- ({ { srcItem, srcPerTarget }, ... }) without double-counting across steps. Any split surplus stays in `stockTbl[item]`.
function Forecast.TakeStock(stockFn, stockTbl, rawFor, item, want)
    if not stockFn or want <= 0 then return 0 end
    local direct = math.min(getOwn(stockFn, stockTbl, item), want)
    if direct > 0 then stockTbl[item] = stockTbl[item] - direct end
    local got, rest = direct, want - direct
    if rest > 0.001 and rawFor then
        for _, raw in ipairs(rawFor(item)) do
            if rest <= 0.001 then break end
            local src, ratio = raw[1], raw[2]
            local avail = ratio and ratio > 0 and getOwn(stockFn, stockTbl, src) or 0
            if avail > 0 then
                if ratio < 1 then
                    local per = math.max(1, math.floor(1 / ratio + 0.5))
                    local units = math.min(math.floor(avail), math.ceil(rest / per - 0.001))
                    if units > 0 then
                        stockTbl[src] = avail - units
                        local made = units * per
                        local take = math.min(rest, made)
                        got, rest = got + take, rest - take
                        if made > take then
                            stockTbl[item] = getOwn(stockFn, stockTbl, item) + (made - take)
                        end
                    end
                else
                    local made = math.min(rest, math.floor(avail / ratio + 0.0001))
                    if made >= 1 then
                        local usedSrc = math.min(avail, made * ratio)
                        stockTbl[src] = avail - usedSrc
                        got, rest = got + made, rest - made
                    elseif rest < 1 and avail >= rest * ratio then
                        stockTbl[src] = avail - rest * ratio
                        got, rest = got + rest, 0
                    end
                end
            end
        end
    end
    return got
end

-- Future use of the intermediates of a finished pass: events[item] = { { from, to, amount }, ... }.
-- The amount of a step is spread evenly over its skill points.
function Forecast.Demand(events)
    local at, memo = nil, {}
    local demand = {}
    -- Units of an item that the route uses after the point `skill`.
    function demand.After(item, skill)
        if skill ~= at then at, memo = skill, {} end
        local sum = memo[item]
        if not sum then
            sum = 0
            for _, e in ipairs(events[item] or {}) do
                if skill < e.from then sum = sum + e.amount
                elseif skill < e.to then sum = sum + e.amount * (e.to - 1 - skill) / (e.to - e.from) end
            end
            memo[item] = sum
        end
        return sum
    end
    return demand
end

-- Prices of one plan: what to buy and what to craft. candidates are the recipes the plan may use, each with
-- { id, at = skill to learn it, price, travel, special, cd }. effort is the virtual price of the time it takes to craft
-- one batch of an intermediate: it counts when choices are compared, and never in the money of a step.
function Forecast.Book(candidates, how, effort)
    local book = {}

    -- Recipes that can supply an intermediate in any amount, and the skills at which one more of them appears.
    local makers, gates = {}, {}
    for _, c in ipairs(candidates) do
        local product = Forecast.Product(c.id)
        if product and not c.cd and not c.special and not Forecast.IsRemote(c.id) then
            makers[product] = makers[product] or {}
            table.insert(makers[product], c)
            gates[c.at] = true
        end
    end
    local bands = {}
    -- Prices of crafted reagents are the same within a band of skills.
    function book.Band(skill)
        local band = bands[skill]
        if not band then
            band = 0
            for at in pairs(gates) do if at <= skill then band = band + 1 end end
            bands[skill] = band
        end
        return band
    end

    -- Any recipe that supplies an item at this skill, also when buying the item is cheaper.
    function book.Maker(item, skill)
        for _, c in ipairs(makers[item] or {}) do if c.at <= skill then return c end end
    end

    function book.Sell(item)
        if how.Sell then return how.Sell(item) or 0 end
        local info = PF.Data.items[item]
        return info and info[SELL_FIELD] or 0
    end

    local bought = {}
    function book.Buy(item)
        local known = bought[item]
        if not known then
            local price, guessed = how.ItemPrice(item)
            known = { price or 0, guessed == true }
            bought[item] = known
        end
        return known[1], known[2]
    end

    -- A known price beats a guess; between two equally reliable ways the cheaper one wins.
    local function better(cost, guessed, best, bestGuessed)
        if guessed ~= bestGuessed then return bestGuessed end
        return cost < best
    end

    -- The cheapest way to get one unit at this skill: cost with effort, whether it is a guess, and the recipe when crafting wins.
    local units, open, cut = {}, {}, false
    function book.Unit(item, skill)
        local list = makers[item]
        if not list then return book.Buy(item) end
        local b = book.Band(skill)
        units[b] = units[b] or {}
        local known = units[b][item]
        if known then return known[1], known[2], known[3] end
        local best, guessed = book.Buy(item)
        if open[item] then
            cut = true -- a circle such as splitting and joining essences
            return best, guessed
        end
        open[item] = true
        local maker
        local outerCut = cut
        cut = false
        for _, c in ipairs(list) do
            if c.at <= skill then
                local cost, unsure = effort, false
                for reagent, count in Recipes.Reagents(c.id) do
                    local price, g = book.Unit(reagent, skill)
                    cost, unsure = cost + price * count, unsure or g
                end
                cost = cost / Forecast.Made(c.id)
                if better(cost, unsure, best, guessed) then best, guessed, maker = cost, unsure, c end
            end
        end
        open[item] = nil
        -- Inside a circle the answer depends on where the circle was entered, so only complete answers are kept.
        if not cut or next(open) == nil then units[b][item] = { best, guessed, maker } end
        cut = cut or outerCut
        return best, guessed, maker
    end

    -- Exact accounting of a finished route. Rounds crafts, passes intermediates from step to step (save / used),
    -- spends own stock when how.Stock is given, and supplies what is still missing the cheaper way: bought, or crafted
    -- right before the step (step.make). Sets step.learn, step.special and step.cost.
    -- Returns the use of intermediates for Forecast.Demand, the crafts of the steps, the crafts of missing intermediates,
    -- and the crafts of steps that need a reagent of unknown price.
    function book.Settle(plan, demand)
        local pool, stock, learned, tools, events = {}, {}, {}, {}, {}
        local crafts, extra, unsure, skill = 0, 0, 0, plan[1] and plan[1].from or 1
        if how.HasTool then
            for cat in pairs(PF.Data.tools or {}) do tools[cat] = how.HasTool(cat) end
        end

        local function own(item)
            return Forecast.AvailStock(how.Stock, stock, how.RawFor, item)
        end
        local function pooled(item)
            local sum = 0
            for _, entry in ipairs(pool[item] or {}) do sum = sum + entry.left end
            return sum
        end
        local function takePool(item, want)
            local got = 0
            for _, entry in ipairs(pool[item] or {}) do
                local take = math.min(entry.left, want - got)
                if take > 0 then
                    entry.left, got = entry.left - take, got + take
                    if entry.step then entry.step.save = (entry.step.save or 0) + take end
                end
            end
            return got
        end
        local function put(item, amount, step)
            if amount <= 0 then return end
            pool[item] = pool[item] or {}
            table.insert(pool[item], { step = step, left = amount })
            for cat, info in pairs(PF.Data.tools or {}) do
                for _, sat in ipairs(info[2]) do if sat == item then tools[cat] = true end end
            end
        end
        -- A tool that a merchant sells goes on the shopping list; one that has to be crafted must exist already.
        local function equipped(id)
            for _, cat in ipairs((Recipes.Tools(id))) do
                local info = PF.Data.tools and PF.Data.tools[cat]
                if how.HasTool and info and info[1] and not tools[cat] then return false end
            end
            return true
        end

        -- The recipe that supplies `amount` cheaper than buying it, counting own raw materials and the price of learning.
        local function maker(item, amount)
            local best, chosen
            local price, guessed = book.Buy(item)
            best = price * amount
            -- A rough estimate is no reason to buy what the player can already craft.
            local isRough = not how.auction
            for _, c in ipairs(makers[item] or {}) do
                if c.at <= skill and equipped(c.id) then
                    local runs = math.ceil(amount / Forecast.Made(c.id) - 0.001)
                    local cost, g = effort * runs, false
                    for reagent, count in Recipes.Reagents(c.id) do
                        local need = count * runs
                        local free = math.min(need, pooled(reagent) + own(reagent))
                        cost = cost + free * book.Sell(reagent)
                        if need > free then
                            local unit, unknown = book.Unit(reagent, skill)
                            cost, g = cost + (need - free) * unit, g or unknown
                        end
                    end
                    if not learned[c.id] then
                        local later = demand and demand.After(item, skill) or 0
                        cost = cost + (c.price + c.travel) * amount / math.max(amount, later)
                    end
                    if isRough and learned[c.id] and not chosen or better(cost, g, best, guessed) then
                        best, guessed, chosen = cost, g, c
                    end
                end
            end
            return chosen
        end

        local making = {}
        local function learn(step, id, price, special)
            if learned[id] then return end
            learned[id] = true
            if price > 0 then step.learn = (step.learn or 0) + price end
            if special then step.special = true end
        end
        -- Spends an amount of a reagent and returns what it costs. depth 0 is a reagent of the step's own recipe.
        local function supply(step, item, amount, depth)
            local fromPlan = takePool(item, amount)
            if fromPlan > 0 and depth == 0 then
                step.used = step.used or {}
                table.insert(step.used, { item = item, count = fromPlan })
            end
            local rest = amount - fromPlan
            local fromOwn = Forecast.TakeStock(how.Stock, stock, how.RawFor, item, rest)
            rest = rest - fromOwn
            local cost = fromPlan * book.Sell(item)
            if makers[item] then
                events[item] = events[item] or {}
                table.insert(events[item], { from = step.from or skill, to = step.to or skill + 1, amount = amount })
            end
            if rest <= 0 then return cost end
            local c = not making[item] and maker(item, rest)
            if not c then
                local price, guessed = book.Buy(item)
                if guessed then step._unsure = true end
                return cost + rest * price
            end
            local runs = math.ceil(rest / Forecast.Made(c.id) - 0.001)
            making[item] = true
            for reagent, count in Recipes.Reagents(c.id) do cost = cost + supply(step, reagent, count * runs, depth + 1) end
            making[item] = nil
            learn(step, c.id, c.price, c.special)
            step.make = step.make or {}
            table.insert(step.make, { recipe = c.id, crafts = runs })
            extra = extra + runs
            local surplus = math.floor(Forecast.Made(c.id) * runs) - rest
            put(item, surplus)
            return cost - surplus * book.Sell(item)
        end

        for _, step in ipairs(plan) do
            if step.from then skill = step.from end
            if step.recipe then
                step.crafts = math.ceil(step.crafts - 0.001)
                crafts = crafts + step.crafts
                learn(step, step.recipe, step.fee or 0, step.feeSpecial)
                local cost = 0
                for item, count in Recipes.Reagents(step.recipe) do
                    cost = cost + supply(step, item, count * step.crafts, 0)
                end
                if step._unsure then unsure = unsure + step.crafts end
                local product = Forecast.Product(step.recipe)
                if product then
                    local made = Forecast.Made(step.recipe) * step.crafts
                    cost = cost - made * book.Sell(product)
                    put(product, math.floor(made), step)
                end
                step.cost, step.fee, step.feeSpecial, step._unsure = cost, nil, nil, nil
            end
        end
        return events, crafts, extra, unsure
    end

    return book
end

-- What a list of steps needs from outside, net of everything the steps craft for each other.
function Forecast.Materials(plan)
    local out, made = {}, {}
    for _, step in ipairs(plan) do
        if step.recipe then
            eachCraft(step, function(id, crafts)
                for item, count in Recipes.Reagents(id) do
                    local need = count * crafts
                    local reused = math.min(made[item] or 0, need)
                    made[item] = (made[item] or 0) - reused
                    if need > reused then out[item] = (out[item] or 0) + need - reused end
                end
                local product = Forecast.Product(id)
                if product then made[product] = (made[product] or 0) + math.floor(Forecast.Made(id) * crafts) end
            end)
        end
    end
    return out
end

-- Tools to buy for a list of steps: { [item] = 1 }. Tools that the profession crafts itself are steps of the plan.
function Forecast.MissingTools(plan, hasTool, hasItem)
    local out, seenCat = {}, {}
    for _, step in ipairs(plan) do
        if step.recipe then
            eachCraft(step, function(id)
                local cats, items = Recipes.Tools(id)
                for _, cat in ipairs(cats) do
                    local info = not seenCat[cat] and PF.Data.tools and PF.Data.tools[cat]
                    seenCat[cat] = true
                    if info and not info[1] and not (hasTool and hasTool(cat)) and info[2][1] then out[info[2][1]] = 1 end
                end
                for _, item in ipairs(items) do if not (hasItem and hasItem(item)) then out[item] = 1 end end
            end)
        end
    end
    return out
end
