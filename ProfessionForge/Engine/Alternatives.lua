local _, PF = ...
local Choice = PF.Engine.Choice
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

-- What a recipe costs on [from, to): crafts, last = skill where it turns grey, buy = reagents the player does not own,
-- learn, sale = worth of the products, net = buy + learn - sale. key also counts the trip and the time.
local function worthOf(ctx, c, step, owned, learned)
    local crafts, last = 0, math.min(step.to, c.grey)
    for skill = step.from, last - 1 do crafts = crafts + 1 / Choice.Chance(c, skill) end
    crafts = math.max(1, math.ceil(crafts - 0.001))
    local w = { crafts = crafts, last = last, buy = 0, own = 0, scarce = 0, way = not learned[c.id] and c.way or nil }
    for _, reagent in ipairs(c.reagents) do
        local item, need = reagent[1], reagent[2] * crafts
        local free = math.min(need, owned(item, step))
        w.own = w.own + free
        if need > free then
            local price, guessed = ctx.book.Unit(item, step.from)
            w.buy, w.guessed = w.buy + (need - free) * price, w.guessed or guessed
            if reagent[3] then w.scarce = w.scarce + need - free end
        end
    end
    w.learn = learned[c.id] and 0 or c.price
    if c.product then
        -- What later steps of the plan use saves its full price, the rest goes to a merchant.
        local units = c.made * crafts
        local saved = c.id == step.recipe and math.min(units, step.save or 0) or 0
        w.sale = (units - saved) * ctx.book.Sell(c.product) + (saved > 0 and saved * ctx.book.Unit(c.product, step.from) or 0)
    else
        w.sale = 0
    end
    w.net = w.buy + w.learn - w.sale
    if not ctx.how.auction then w.net = math.max(0, w.net) end -- a rough estimate is not a reason to promise a gain
    w.key = (w.net + (learned[c.id] and 0 or c.travel) + Choice.EFFORT * crafts) * (step.to - step.from) / (last - step.from)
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
            table.insert(named, { id = id, w = worthOf(ctx, c, step, owned, learned) })
        end
    end
    for _, c in ipairs(ctx.usable[step.from]) do
        if c ~= main and Choice.Chance(c, step.from) >= LEAST_CHANCE and c.travel < Choice.FOCUS_PENALTY
            and (not c.special or learned[c.id]) then
            local w = worthOf(ctx, c, step, owned, learned)
            if w.scarce == 0 and w.key <= math.max(base.key * DEARER, base.key + DEARER_GAP) then table.insert(all, { id = c.id, w = w }) end
        end
    end
    table.sort(named, before)
    table.sort(all, before)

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
    add(all, LIMIT, true)
    add(named, LIMIT)
    table.sort(out, before)
    return out, base
end

-- Fills every step that gives skill, except batches for later:
--   others = alternatives, the most profitable first; worth = { [recipe] = what it costs } for them and the step's own recipe;
--   better = true when one of them is cheaper than the recipe of the plan.
function Alternatives.Fill(ctx, plan)
    local learned, stock = {}, {}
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
            learned[step.recipe] = true
            for _, make in ipairs(step.make or {}) do learned[make.recipe] = true end
        end
    end
end
