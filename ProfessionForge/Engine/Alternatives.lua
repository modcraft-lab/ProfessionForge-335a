local _, PF = ...
local Choice, Forecast = PF.Engine.Choice, PF.Engine.Forecast
-- What else fits a step of the plan, and what each recipe would take from the purse with everything the player already
-- owns: reagents in every bag, bank, mailbox and on every known character, learned recipes and recipe items.
PF.Engine.Alternatives = {}
local Alternatives = PF.Engine.Alternatives

local LIMIT = 6            -- alternatives on one step
local NAMED_FIRST = 4      -- places for other recipes of the guide before the cheaper ones get theirs
local LEAST_CHANCE = 0.25  -- a greener recipe is not worth offering
local DEARER = 3           -- recipes this many times dearer than the chosen one stay hidden ...
local DEARER_GAP = 500000  -- ... unless the difference is under 50g

-- Difference from the chosen recipe, as a share of the dearer one, that moves a recipe to the next mark.
local MUCH, SOME = 0.5, 0.1
local SMALL = 50000 -- under 5g the share is counted from 5g: coppers do not make a recipe "much cheaper"

-- 5 much cheaper than the chosen recipe, 4 cheaper, 3 about the same, 2 dearer, 1 much dearer.
function Alternatives.Level(key, base)
    local share = (base - key) / math.max(math.abs(base), math.abs(key), SMALL)
    if share >= MUCH then return 5 elseif share >= SOME then return 4 elseif share > -SOME then return 3
    elseif share > -MUCH then return 2 end
    return 1
end

-- What a recipe costs on [from, to): crafts, last = skill where it turns grey, buy = reagents the player neither owns
-- nor can make from own goods, learn, tools = missing tools that this profession crafts for itself, sale = worth of the
-- products, net = buy + learn + tools - sale; nil when a missing tool cannot be made yet. key is what recipes are
-- compared by: it also counts the trip and the time, a gain only for one craft per point as the plan does, and for the
-- skills past the grey one the recipe of the plan (its key is `base`).
local function worthOf(ctx, c, step, owned, learned, base)
    local r = { learned = learned, haveTool = learned.tools, carry = {}, skill = step.from }
    local setup = c.id == step.recipe and 0 or Choice.ToolCost(ctx, r, c.tools)
    if not setup then return end
    r.coins = true
    local taken, open, teach = {}, {}, {}
    local function take(item, amount)
        local free = math.min(amount, math.max(0, owned(item, step) - (taken[item] or 0)))
        taken[item] = (taken[item] or 0) + free
        return free
    end
    -- What `amount` of an item costs: own units first, then own raw goods for it, then its maker in this profession when
    -- that, with the price of learning it, is cheaper than buying. Returns copper, own share of the amount (0..1) and whether a price is a guess.
    local function supply(item, amount)
        if amount <= 0 then return 0, 1, false end
        local rest = amount - take(item, amount)
        for _, raw in ipairs(rest > 0 and ctx.how.RawFor and ctx.how.RawFor(item) or {}) do
            if rest > 0 then rest = rest - take(raw[1], rest * raw[2]) / raw[2] end
        end
        if rest <= 0.001 then return 0, 1, false end
        local price, guessed = ctx.book.Buy(item)
        local cost, own = rest * price, 0
        local maker = select(3, ctx.book.Unit(item, step.from)) or ctx.book.Maker(item, step.from)
        if maker and maker ~= c and not open[item] then
            open[item] = true
            local before, taught = {}, {}
            for id, count in pairs(taken) do before[id] = count end
            for id, copper in pairs(teach) do taught[id] = copper end
            local fee = learned[maker.id] and 0 or teach[maker.id] and 0 or maker.price
            if fee > 0 then teach[maker.id] = fee end
            local made, share, parts, unsure = 0, 0, 0, false
            for _, reagent in ipairs(maker.reagents) do
                local copper, mine, guess = supply(reagent[1], reagent[2] * rest / maker.made)
                made, share, parts, unsure = made + copper, share + mine, parts + 1, unsure or guess
            end
            open[item] = nil
            for id, copper in pairs(teach) do if not taught[id] and id ~= maker.id then fee = fee + copper end end
            local surer = guessed and not unsure
            if surer or guessed == unsure and made + fee < cost then
                cost, own, guessed = made, share / parts, unsure
            else
                taken, teach = before, taught
            end
        end
        return cost, (amount - rest + own * rest) / amount, guessed
    end
    local crafts, last = 0, math.min(step.to, c.grey)
    for skill = step.from, last - 1 do crafts = crafts + 1 / Choice.Chance(c, skill) end
    crafts = math.max(1, math.ceil(crafts - 0.001))
    local w = { crafts = crafts, last = last, buy = 0, own = 0, scarce = 0, way = not learned[c.id] and c.way or nil }
    for _, reagent in ipairs(c.reagents) do
        local item, need = reagent[1], reagent[2] * crafts
        local cost, share, guessed = supply(item, need)
        w.buy, w.own, w.guessed = w.buy + cost, w.own + share * need, w.guessed or guessed
        if reagent[3] then w.scarce = w.scarce + (1 - share) * need end
    end
    w.learn = learned[c.id] and 0 or c.price
    for _, price in pairs(teach) do w.learn = w.learn + price end
    local spare = 1 -- share of the crafts that the route would not do later anyway
    if c.product then
        -- What later steps of the plan use saves its full price, the rest goes to a merchant.
        local units = c.made * crafts
        local saved = c.id == step.recipe and math.min(units, step.save or 0) or 0
        spare = 1 - saved / units
        w.sale = (units - saved) * ctx.book.Sell(c.product) + (saved > 0 and saved * ctx.book.Unit(c.product, step.from) or 0)
    else
        w.sale = 0
    end
    w.tools = setup > 0 and Choice.ToolCost(ctx, r, c.tools) or 0
    w.net = w.buy + w.learn + w.tools - w.sale
    if not ctx.how.auction then w.net = math.max(0, w.net) end -- a rough estimate is not a reason to promise a gain
    w.key = Choice.Weigh(ctx, w.buy - w.sale, crafts, last - step.from) + w.learn + setup + (learned[c.id] and 0 or c.travel)
        + Choice.EFFORT * crafts * spare + (base or 0) * (step.to - last) / (step.to - step.from)
    w.later = c.cd ~= nil or w.guessed == true
    return w
end

-- Cheapest first; an unknown price and a cooldown go last.
local function before(a, b)
    if a.w.later ~= b.w.later then return b.w.later end
    if a.w.key ~= b.w.key then return a.w.key < b.w.key end
    return a.id < b.id
end

local function listFor(ctx, step, owned, learned)
    local main = ctx.byId[step.recipe]
    local base = worthOf(ctx, main, step, owned, learned)
    local named, all, guide = {}, {}, step._guide
    for id in pairs(guide or {}) do
        local c = ctx.byId[id]
        if c and c ~= main and c.at <= step.from and step.from < c.grey then
            local w = worthOf(ctx, c, step, owned, learned, base.key)
            if w then table.insert(named, { id = id, w = w }) end
        end
    end
    local function consider(c)
        if c ~= main and Choice.Chance(c, step.from) >= LEAST_CHANCE and c.travel < Choice.FOCUS_PENALTY
            and (not c.special or learned[c.id]) then
            local w = worthOf(ctx, c, step, owned, learned, base.key)
            if w and w.scarce == 0 and w.key <= math.max(base.key * DEARER, base.key + DEARER_GAP) then table.insert(all, { id = c.id, w = w }) end
        end
    end
    for _, c in ipairs(ctx.usable[step.from]) do consider(c) end
    for _, c in ipairs(ctx.offers) do if c.at <= step.from and step.from < c.grey and not c.cd then consider(c) end end
    table.sort(named, before)
    table.sort(all, before)

    -- Recipes of the same main reagent are much alike, so one of them is enough, unless more of them are cheaper than the plan.
    local cheaper = {}
    for _, entry in ipairs(all) do if entry.w.key < base.key and not entry.w.later then table.insert(cheaper, entry) end end
    local out, seen, seenReagent = {}, {}, { [Choice.PrimaryReagent(main.id) or 0] = true }
    local function add(list, limit, distinct)
        for _, entry in ipairs(list) do
            if #out >= limit then return end
            local reagent = Choice.PrimaryReagent(entry.id) or 0
            if not seen[entry.id] and not (distinct and seenReagent[reagent]) then
                seen[entry.id], seenReagent[reagent] = true, true
                table.insert(out, entry)
            end
        end
    end
    add(named, NAMED_FIRST, true)
    add(cheaper, LIMIT, true)
    add(cheaper, LIMIT)
    add(all, LIMIT, true)
    add(named, LIMIT)
    table.sort(out, before)
    return out, base
end

-- Fills every step that gives skill, except batches for later:
--   others = alternatives, the most profitable first; worth = { [recipe] = what it costs } for them and the step's own recipe;
--   better = true when one of them is cheaper than the recipe of the plan.
function Alternatives.Fill(ctx, plan)
    local learned, stock = { tools = {} }, {}
    local function acquire(id)
        learned[id] = true
        for _, cat in ipairs(ctx.serves[Forecast.Product(id) or 0] or {}) do learned.tools[cat] = true end
    end
    for cat in pairs(ctx.how.HasTool and PF.Data.tools or {}) do learned.tools[cat] = ctx.how.HasTool(cat) or nil end
    local function owned(item, step)
        stock[item] = stock[item] or ctx.how.Owned and ctx.how.Owned(item) or 0
        local saved = 0
        for _, used in ipairs(step.used or {}) do if used.item == item then saved = saved + used.count end end
        return stock[item] + saved
    end
    for _, step in ipairs(plan) do
        if step.recipe then
            step.others, step.worth, step.better = {}, nil, nil
            if step.from and step.to > step.from and not step.tool and not step.batch then
                local list, base = listFor(ctx, step, owned, learned)
                step.worth = { [step.recipe] = base }
                for i, entry in ipairs(list) do
                    if not entry.w.guessed and not base.guessed then entry.w.level = Alternatives.Level(entry.w.key, base.key) end
                    step.others[i], step.worth[entry.id] = entry.id, entry.w
                    if (entry.w.level or 0) > 3 and not entry.w.later then step.better = true end
                end
            end
            acquire(step.recipe)
            for _, make in ipairs(step.make or {}) do acquire(make.recipe) end
        end
    end
end
