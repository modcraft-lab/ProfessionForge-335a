local _, PF = ...
local Recipes = PF.Engine.Recipes
-- Which recipe gives the next skill point. ctx holds what stays the same for a whole plan, r is the route so far:
-- { skill, step = the open step, learned, carry = intermediates at hand, stock, haveTool, demand = later use of them }.
PF.Engine.Choice = {}
local Choice = PF.Engine.Choice

local EFFORT = 1500             -- copper (15s) a craft costs in time & AH liquidity, stopping 100-craft green gambles
local MAKE_EFFORT = 500         -- copper (5s) for a craft of an intermediate: a long run of them needs no attention
local GREEN_GUARD = 15000       -- quadratic penalty past 4 crafts/point (<25% chance) so market mode avoids deep green
local GUIDE_CRAFT = 25000       -- copper/craft when bridging an excluded Wowhead step so orange/yellow wins
local GUIDE_GREEN = 150000      -- heavy green penalty when bridging an excluded Wowhead step
local RARE_PENALTY = 120000     -- penalty per scarce reagent when bridging in Wowhead mode
local SWITCH_EFFORT = 500       -- small hysteresis (5s) in Market mode to avoid 1-point hopping
local GUIDE_SWITCH = 35000      -- stronger hysteresis (3.5g) when bridging an excluded Wowhead step
local GUESS_PENALTY = 100000    -- virtual 10g penalty per craft when auction data exists but a reagent is absent from AH
local SPECIAL_PENALTY = 5000000 -- virtual copper penalty (500g) so gold recipes beat token/award ones whenever available
local FOCUS_PENALTY = 5000000   -- virtual 500g penalty on remote crafting stations (Moonwell, Black Anvil, etc.)
local CHEAPER = 2               -- places among the alternatives of a guide step kept for recipes that cost less

Choice.EFFORT, Choice.MAKE_EFFORT, Choice.GUESS_PENALTY = EFFORT, MAKE_EFFORT, GUESS_PENALTY
Choice.SPECIAL_PENALTY, Choice.FOCUS_PENALTY = SPECIAL_PENALTY, FOCUS_PENALTY

-- How many active recipes use each reagent (items used by <= 2 recipes, non-vendor and non-crafted are scarce).
local reagentUses
local function ensureReagentUses()
    if reagentUses then return reagentUses end
    reagentUses = {}
    for id in pairs(PF.Data.recipes) do
        for reagent in Recipes.Reagents(id) do reagentUses[reagent] = (reagentUses[reagent] or 0) + 1 end
    end
    return reagentUses
end
function Choice.IsScarce(item)
    if (PF.Data.goods and PF.Data.goods[item]) or Recipes.Maker(item) then return false end
    local info = PF.Data.items[item]
    if info and info[3] == 12 then return true end -- quest-class drops (Black Diamond, etc.)
    return (ensureReagentUses()[item] or 0) <= 2
end

-- Signature (rarest non-vendor) reagent of a recipe, used to diversify alternatives across distinct materials.
function Choice.PrimaryReagent(id)
    local uses, best, bestUses, fallback = ensureReagentUses()
    for item in Recipes.Reagents(id) do
        fallback = fallback or item
        if not (PF.Data.goods and PF.Data.goods[item]) then
            local u = uses[item] or 0
            if not best or u < bestUses or (u == bestUses and item < best) then best, bestUses = item, u end
        end
    end
    return best or fallback
end

-- Chance of a point from one craft of a candidate, whose colours already include the racial bonus.
function Choice.Chance(c, skill)
    if skill < c.yellow then return 1 end
    return skill >= c.grey and 0 or (c.grey - skill) / (c.grey - c.yellow)
end

-- Price of learning a candidate with the virtual price of the trip; 0 once the route has learned it.
function Choice.LearnCost(r, c)
    if r.learned[c.id] then return 0 end
    return c.price + c.travel + (c.special and SPECIAL_PENALTY or 0)
end

function Choice.OwnStock(ctx, r, item)
    if not ctx.how.Stock then return 0 end
    r.stock[item] = r.stock[item] or math.max(0, math.floor(ctx.how.Stock(item) or 0))
    return r.stock[item]
end

-- Units of an intermediate that the rest of the route needs and the player does not have yet.
local function wanted(ctx, r, item)
    if not r.demand then return 0 end
    return math.max(0, r.demand.After(item, r.skill) - (r.carry[item] or 0) - Choice.OwnStock(ctx, r, item))
end

-- What one craft costs when nothing is at hand and nothing is saved for later. The same until a new maker appears.
local function plainCost(ctx, c, skill)
    local band = ctx.book.Band(skill)
    local plain = c.plain
    if not plain or plain.band ~= band then
        plain = { band = band, net = 0, guessed = false, bought = 0, scarce = 0, makers = {}, unit = {} }
        for _, reagent in ipairs(c.reagents) do
            local price, guessed, maker = ctx.book.Unit(reagent[1], skill)
            plain.bought = plain.bought + reagent[2] * price
            plain.unit[reagent[1]] = price
            plain.guessed = plain.guessed or guessed
            if maker then table.insert(plain.makers, maker)
            elseif reagent[3] then plain.scarce = plain.scarce + reagent[2] end
        end
        plain.net = plain.bought - (c.product and c.made * ctx.book.Sell(c.product) or 0)
        c.plain = plain
    end
    return plain
end

local function isPlain(ctx, r, c)
    for _, reagent in ipairs(c.links) do
        if (r.carry[reagent[1]] or 0) > 0 then return false end
    end
    if c.reused and wanted(ctx, r, c.product) > 0 then return false end
    if ctx.how.Stock then
        for _, reagent in ipairs(c.reagents) do if Choice.OwnStock(ctx, r, reagent[1]) > 0 then return false end end
    end
    return true
end

-- What `crafts` crafts of a candidate cost at the current skill. Fills its fields: net, guessed, bought, scarce, own
-- (units from stock), spare (share of the crafts the route would not do anyway) and learnMakers.
-- Products the route needs later save their full price, the rest goes to a merchant.
-- holdItem is what the current step makes: it is kept, not spent at once.
local function appraise(ctx, r, c, crafts, holdItem)
    local book, skill = ctx.book, r.skill
    c.own, c.spare, c.learnMakers = 0, 1, 0
    if isPlain(ctx, r, c) then
        local plain = plainCost(ctx, c, skill)
        c.net, c.bought, c.scarce, c.guessed = plain.net * crafts, plain.bought * crafts, plain.scarce * crafts, plain.guessed
        for _, maker in ipairs(plain.makers) do c.learnMakers = c.learnMakers + Choice.LearnCost(r, maker) end
        return
    end
    c.net, c.bought, c.scarce, c.guessed = 0, 0, 0, false
    for _, reagent in ipairs(c.reagents) do
        local item, need = reagent[1], reagent[2] * crafts
        local carried = item ~= holdItem and r.carry[item] or 0
        local fromCarry = math.min(carried, need)
        if fromCarry > 0 then
            -- Units saved for a later step are not free: that step would have to get new ones.
            local free = math.min(fromCarry, r.demand and math.max(0, carried - r.demand.After(item, skill)) or fromCarry)
            c.net = c.net + free * book.Sell(item)
            if fromCarry > free then c.net = c.net + (fromCarry - free) * book.Unit(item, skill) end
        end
        local fromOwn = math.min(Choice.OwnStock(ctx, r, item), need - fromCarry)
        c.net, c.own = c.net + fromOwn * book.Sell(item), c.own + fromOwn
        local rest = need - fromCarry - fromOwn
        if rest > 0 then
            local price, guessed, maker = book.Unit(item, skill)
            c.net, c.bought = c.net + rest * price, c.bought + rest * price
            c.guessed = c.guessed or guessed
            if maker then c.learnMakers = c.learnMakers + Choice.LearnCost(r, maker)
            elseif reagent[3] then c.scarce = c.scarce + rest end
        end
    end
    if c.product then
        local units = c.made * crafts
        local saved = math.min(units, wanted(ctx, r, c.product))
        if saved > 0 then
            c.net, c.spare = c.net - saved * book.Unit(c.product, skill), 1 - saved / units
        end
        c.net = c.net - (units - saved) * book.Sell(c.product)
    end
end

-- Virtual price to set up the missing tools of a recipe, nil when one of them cannot be made at the current skill.
function Choice.ToolCost(ctx, r, cats)
    local ready = true
    for _, cat in ipairs(ctx.how.HasTool and cats or {}) do ready = ready and (r.haveTool[cat] or not ctx.tools[cat]) end
    if ready then return 0 end
    local how, seen = ctx.how, {}
    local function setup(cat)
        local tool = ctx.tools[cat]
        if r.haveTool[cat] or seen[cat] or not tool then return 0 end
        if how.excluded[tool.id] or not tool.price or tool.at > r.skill then return nil end
        seen[cat] = true
        local sum = math.max(0, tool.cost) + Choice.LearnCost(r, tool)
        for _, sub in ipairs(tool.needs) do
            local cost = setup(sub)
            if not cost then return nil end
            sum = sum + cost
        end
        for _, part in ipairs(tool.parts) do
            if (r.carry[part.item] or 0) < 1 and not (how.HasItem and how.HasItem(part.item)) then
                local cost = setup(part.cat)
                if not cost then return nil end
                sum = sum + cost
            end
        end
        return sum
    end
    local total = 0
    for _, cat in ipairs(cats) do
        local cost = setup(cat)
        if not cost then return nil end
        total = total + cost
    end
    return total
end

local function better(a, b)
    if a.score ~= b.score then return a.score < b.score end
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.id < b.id
end

-- The order among the recipes a guide names.
local function betterNamed(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.market ~= b.market then return a.market < b.market end
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.order < b.order
end

-- Rates a recipe for the next point: sets its chance, score, market, order and tier. False when it cannot give one.
function Choice.Rate(ctx, r, c, guide)
    local skill = r.skill
    if c.at > skill or skill >= c.grey then return false end
    local setup = Choice.ToolCost(ctx, r, c.tools)
    if not setup then return false end
    local current = r.step and r.step.recipe
    local active = current and ctx.byId[current]
    local switch = current and c.id ~= current
    c.chance, c.order = Choice.Chance(c, skill), guide and guide.set[c.id]
    local crafts = 1 / c.chance
    appraise(ctx, r, c, crafts, switch and active and skill < active.grey and active.product or nil)

    local learn = (Choice.LearnCost(r, c) + setup + c.learnMakers) / (c.grey - skill)
    local owned = c.own > 0 and c.bought == 0
    local ownBonus = owned and -30000 or (c.own > 0 and -10000 or 0)
    local net = math.max(c.net, 0)
    c.market = net + learn + (switch and SWITCH_EFFORT or 0)
        + c.spare * ((c.guessed and GUESS_PENALTY * crafts or 0) + EFFORT * crafts
            + (crafts > 4 and GREEN_GUARD * (crafts - 4) * (crafts - 4) or 0))
    if ctx.wowhead then
        c.score = GUIDE_CRAFT * crafts + (c.chance < 0.5 and GUIDE_GREEN * (crafts - 2) or 0) + c.scarce * RARE_PENALTY
            + net * 0.5 + ownBonus + learn + (switch and (owned and SWITCH_EFFORT or GUIDE_SWITCH) or 0)
    else
        c.score = c.market + ownBonus + ((not ctx.how.auction or c.guessed) and c.scarce * 15000 or 0)
    end
    -- Own reagents first, then the recipe the guide names, then the market; a pool has no named recipe.
    c.tier = (owned and 0 or 2) + (guide and (guide.pool or c.order == 1) and 0 or 1)
    return true
end

-- False when a recipe cannot score below `limit` even if the intermediates at hand were free. Rules out most recipes
-- without the full count.
local function canBeat(ctx, r, c, limit)
    if ctx.how.Stock then return true end
    local skill = r.skill
    local crafts, spare = 1 / Choice.Chance(c, skill), 1
    local least = Choice.LearnCost(r, c) / (c.grey - skill)
    if not c.reused and least + (ctx.wowhead and GUIDE_CRAFT or EFFORT) * crafts > limit then return false end
    local plain = plainCost(ctx, c, skill)
    local net = plain.net * crafts
    for _, reagent in ipairs(c.links) do
        local item, held = reagent[1], r.carry[reagent[1]] or 0
        if held > 0 then net = net - math.min(held, reagent[2] * crafts) * math.max(0, plain.unit[item]) end
    end
    local later = c.reused and wanted(ctx, r, c.product) or 0
    if later > 0 then
        local units = c.made * crafts
        local saved = math.min(units, later)
        net, spare = net - saved * ctx.book.Unit(c.product, skill), 1 - saved / units
    end
    net = math.max(0, net)
    return least + (ctx.wowhead and GUIDE_CRAFT * crafts + net * 0.5 or EFFORT * crafts * spare + net) <= limit
end

-- The best recipe for the next point among those the guide names, or among all when none of them can be used.
function Choice.Pick(ctx, r, guide)
    local best
    for id in pairs(guide and guide.set or {}) do
        local c = ctx.byId[id]
        if c and not c.cd and Choice.Rate(ctx, r, c, guide) and (not best or betterNamed(c, best)) then best = c end
    end
    if best then return best, true end
    local current = r.step and ctx.byId[r.step.recipe]
    if current and not current.cd and Choice.Rate(ctx, r, current) then best = current end
    for _, c in ipairs(ctx.usable[r.skill]) do
        if c ~= current and (not best or canBeat(ctx, r, c, best.score))
            and Choice.Rate(ctx, r, c) and (not best or better(c, best)) then best = c end
    end
    return best, false
end

-- Recipes with a cooldown that the guide names: shown as alternatives, never chosen by the plan itself.
function Choice.GuideCooldowns(ctx, r, guide)
    local out = {}
    for id in pairs(guide and guide.set or {}) do
        local c = ctx.byId[id]
        if c and c.cd and Choice.Rate(ctx, r, c, guide) then table.insert(out, c) end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- Alternatives shown on a step, first those with different main reagents: the other recipes the guide names here and
-- recipes that cost less at the market, or, without a guide, those not much dearer than the chosen one.
function Choice.Alternatives(ctx, r, c, guide)
    local all, named, cooldowns = {}, {}, Choice.GuideCooldowns(ctx, r, guide)
    for _, alt in ipairs(ctx.usable[r.skill]) do
        if Choice.Rate(ctx, r, alt, guide) then
            if alt.order then table.insert(named, alt) end
            if alt.chance >= 0.25 and alt.travel < FOCUS_PENALTY and alt.scarce == 0 and (not alt.special or r.learned[alt.id]) then
                table.insert(all, alt)
            end
        end
    end
    local others, seen, seenReagent = {}, { [c.id] = true }, {}
    local function add(alt, limit, distinct)
        local reagent = Choice.PrimaryReagent(alt.id) or 0
        if seen[alt.id] or #others >= limit or distinct and seenReagent[reagent] then return end
        seen[alt.id], seenReagent[reagent] = true, true
        table.insert(others, alt.id)
    end
    seenReagent[Choice.PrimaryReagent(c.id) or 0] = true
    if #named > 0 then
        table.sort(named, betterNamed)
        table.sort(all, function(a, b) return a.market < b.market or a.market == b.market and a.id < b.id end)
        for _, alt in ipairs(named) do add(alt, 6 - CHEAPER, true) end
        for _, distinct in ipairs({ true, false }) do
            for _, alt in ipairs(all) do
                if alt.market < c.market then add(alt, 6, distinct) end
            end
        end
        for _, alt in ipairs(cooldowns) do add(alt, 7) end
        for _, alt in ipairs(named) do add(alt, 6) end
    else
        table.sort(all, better)
        local bestScore = all[1] and all[1].score or 0
        local maxScore = math.max(bestScore * 3, bestScore + 500000)
        for _, alt in ipairs(all) do
            if alt.own > 0 or alt.score <= maxScore then add(alt, 5, true) end
        end
    end
    return others
end
