local _, PF = ...
local Recipes, Guides, Forecast = PF.Engine.Recipes, PF.Engine.Guides, PF.Engine.Forecast
local Choice, Alternatives = PF.Engine.Choice, PF.Engine.Alternatives
PF.Engine.Levelling = {}
local Levelling = PF.Engine.Levelling

local RANK_SIZE = 75            -- each rank of a profession raises the maximum skill by this much
local MARKET_PASSES = 2         -- a route, and the route that knows what the first one uses
local WASTE_PASSES = 2          -- extra passes of the market mode without a recipe that is learned for a few points only
local WASTE = 50000             -- under 5g such a recipe is left alone
local CHANGED_PASSES = 3        -- a guide with excluded or replaced recipes: a smaller batch also shrinks the batch before it
local BATCH_RESERVE = 1.5       -- a batch cut below the count of the guide still covers bad luck

function Levelling.GuideUrl(line, locale) return Guides.Url(line, locale) end

-- Stage index 1..6 (Apprentice 1-75 .. Grand Master 375-450) for each step of a plan.
function Levelling.AssignStages(plan)
    for i = #plan, 1, -1 do
        local s = plan[i]
        if s.rank then s._stage = math.min(6, math.max(1, math.floor(s.rank.cap / RANK_SIZE + 0.5)))
        elseif s.from then s._stage = math.min(6, math.max(1, math.floor(s.from / RANK_SIZE) + 1))
        else s._stage = plan[i + 1] and plan[i + 1]._stage or 1 end
    end
end

-- Ranks of a profession, Apprentice first: { cap, price in copper, skill, character level, trainers index }.
function Levelling.Ranks(line)
    local out = {}
    for i, rank in ipairs(PF.Data.professions[line][3]) do
        out[i] = { cap = RANK_SIZE * i, price = rank[1], skill = rank[2], level = rank[3], trainers = rank[4] }
    end
    return out
end

-- Friendly trainer NPCs for one profession rank, filtered to the character's side.
function Levelling.RankTrainers(rank, side)
    local out = {}
    for _, npc in ipairs(rank and rank.trainers and PF.Data.trainers[rank.trainers] or {}) do
        local at = PF.Data.npcs[npc]
        if not at or not at[4] or not side or at[4] == side then table.insert(out, npc) end
    end
    return out
end

-- Racial bonuses (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) raise the shown skill and every rank
-- cap. The game rolls skill points on the skill without the bonus, so colours change that many points later.
function Levelling.Bonus(cap) return (cap or 0) % RANK_SIZE end

-- Chance of a skill point from one craft: sure while orange, then falling evenly from yellow to 0 at grey.
function Levelling.Chance(id, skill, bonus)
    local yellow, _, grey = Recipes.Thresholds(id)
    local pure = skill - (bonus or 0)
    if pure < yellow then return 1 end
    return pure >= grey and 0 or (grey - pure) / (grey - yellow)
end

local craftedToolCat
local function toolCatOfItem(item)
    if not craftedToolCat then
        craftedToolCat = {}
        for cat, info in pairs(PF.Data.tools or {}) do
            local prod = info[1] and Recipes.Product(info[1])
            if prod then craftedToolCat[prod] = cat end
        end
    end
    return craftedToolCat[item]
end

-- Everything about a plan that stays the same from pass to pass.
local function prepare(line, from, to, how)
    local ctx = {
        line = line, from = from, to = to, how = how, candidates = {}, offers = {}, rare = {}, byId = {}, tools = {}, serves = {}, intact = {},
        -- offers = recipes somebody sells now and maybe not tomorrow: shown as alternatives; rare = quests, drops and
        -- reputation. The plan uses either only where nothing else gives a point.
        usable = {}, -- [skill] = candidates that can give a point there, without a cooldown and easy to learn
        ranks = Levelling.Ranks(line), bonus = Levelling.Bonus(how.cap),
        wowhead = how.mode == "wowhead" or (how.mode == "fish" and line == 185),
    }
    ctx.guide = ctx.wowhead and Guides.Has(line, how.mode)
    for _, id in ipairs(Recipes.List(line)) do
        local price, at, special, travel
        local way
        if not how.excluded[id] then price, at, special, travel, way = how.Learn(id) end
        if price then
            local yellow, _, grey = Recipes.Thresholds(id)
            local c = {
                id = id, price = price, at = at, special = special, way = way, cd = Recipes.Cooldown(id),
                travel = (travel or 0) + (Forecast.IsRemote(id) and Choice.FOCUS_PENALTY or 0),
                yellow = yellow + ctx.bonus, grey = grey + ctx.bonus,
                product = Forecast.Product(id), made = Forecast.Made(id), reagents = {}, tools = (Recipes.Tools(id)),
            }
            for item, count in Recipes.Reagents(id) do table.insert(c.reagents, { item, count, Choice.IsScarce(item) }) end
            local isNamed = how.mode == "wowhead" and Guides.Named(line)[id]
            local list = (not way or way == "owned" or isNamed) and ctx.candidates
                or (way == "auction" or way == "limited") and ctx.offers or ctx.rare
            table.insert(list, c)
            ctx.byId[id] = c
        end
    end
    ctx.book = Forecast.Book(ctx.candidates, how, Choice.MAKE_EFFORT)
    for skill = from, to - 1 do ctx.usable[skill] = {} end
    for _, c in ipairs(ctx.candidates) do
        local hard = c.way and c.way ~= "owned" -- a quest, a drop or missing reputation: only where the guide says so
        for skill = math.max(from, c.at), (c.cd or hard) and 0 or math.min(to, c.grey) - 1 do table.insert(ctx.usable[skill], c) end
    end

    -- Items that one recipe makes and another one uses: only these can be carried along the route.
    local made, used = {}, {}
    for _, c in ipairs(ctx.candidates) do
        if c.product then made[c.product] = true end
        for _, reagent in ipairs(c.reagents) do used[reagent[1]] = true end
    end
    for _, list in ipairs({ ctx.candidates, ctx.offers, ctx.rare }) do
        for _, c in ipairs(list) do
            c.links = {}
            for _, reagent in ipairs(c.reagents) do if made[reagent[1]] then table.insert(c.links, reagent) end end
            c.reused = used[c.product]
        end
    end

    -- Tools that this profession crafts for itself, and what each item serves as.
    for cat, info in pairs(PF.Data.tools or {}) do
        for _, item in ipairs(info[2]) do
            ctx.serves[item] = ctx.serves[item] or {}
            table.insert(ctx.serves[item], cat)
        end
        local id = how.HasTool and info[1]
        if id and Recipes.Profession(id) == line then
            local price, at, special, travel = how.LearnTool(id)
            local tool = { id = id, price = price, at = at or 0, special = special, travel = travel or 0, needs = {}, parts = {}, cost = 0 }
            for _, sub in ipairs((Recipes.Tools(id))) do table.insert(tool.needs, sub) end
            for item, count in Recipes.Reagents(id) do
                tool.cost = tool.cost + count * ctx.book.Unit(item, tool.at)
                local sub = toolCatOfItem(item)
                if sub then table.insert(tool.parts, { item = item, cat = sub }) end
            end
            ctx.tools[cat] = tool
        end
    end
    return ctx
end

-- Moves reagents and products of some crafts through the intermediates carried along the route.
local function craft(ctx, r, id, reagents, crafts)
    local making = {}
    local function spend(item, amount)
        local fromCarry = math.min(r.carry[item] or 0, amount)
        if fromCarry > 0 then r.carry[item] = r.carry[item] - fromCarry end
        local fromOwn = math.min(Choice.OwnStock(ctx, r, item), amount - fromCarry)
        if fromOwn > 0 then r.stock[item] = r.stock[item] - fromOwn end
        local rest = amount - fromCarry - fromOwn
        local _, _, maker = ctx.book.Unit(item, r.skill)
        if rest <= 0 or not maker or making[item] then return end
        making[item] = true
        r.learned[maker.id] = true
        for _, reagent in ipairs(maker.reagents) do spend(reagent[1], reagent[2] * rest / maker.made) end
        making[item] = nil
    end
    for _, reagent in ipairs(reagents) do spend(reagent[1], reagent[2] * crafts) end
    local product = Forecast.Product(id)
    if not product then return end
    r.carry[product] = (r.carry[product] or 0) + Forecast.Made(id) * crafts
    for _, cat in ipairs(ctx.serves[product] or {}) do r.haveTool[cat] = true end
end

-- Adds a step to the plan. Its price of learning is settled by Forecast, which also knows the crafted reagents.
local function addStep(r, c, step)
    step.recipe, step.fee, step.feeSpecial = c.id, c.price or 0, c.special
    step.cost, step.others, step.way = 0, {}, not r.learned[c.id] and c.way or nil
    if not r.learned[c.id] then r.virtual = r.virtual + (c.travel or 0) + (c.special and Choice.SPECIAL_PENALTY or 0) end
    r.learned[c.id], r.followed = true, c.id
    table.insert(r.plan, step)
    return step
end

-- Inserts steps for the missing tools of a recipe, tools for those tools first. Only the first one may give a point:
-- returns true when it did.
local function makeTools(ctx, r, cats)
    local seen, advanced = {}, false
    local function make(cat)
        local tool = ctx.tools[cat]
        if r.haveTool[cat] or seen[cat] or not tool then return end
        seen[cat] = true
        for _, sub in ipairs(tool.needs) do make(sub) end
        for _, part in ipairs(tool.parts) do
            if (r.carry[part.item] or 0) < 1 and not (ctx.how.HasItem and ctx.how.HasItem(part.item)) then make(part.cat) end
        end
        if tool.at > r.skill then return end
        local step = addStep(r, tool, { crafts = 1, tool = cat })
        if not advanced and r.skill < (Recipes.Thresholds(tool.id)) + ctx.bonus then
            step.from, step.to, advanced = r.skill, r.skill + 1, true
        end
        local reagents = {}
        for item, count in Recipes.Reagents(tool.id) do table.insert(reagents, { item, count }) end
        craft(ctx, r, tool.id, reagents, 1)
        r.haveTool[cat], r.step = true, nil
    end
    for _, cat in ipairs(ctx.how.HasTool and cats or {}) do make(cat) end
    return advanced
end

-- The tools of a recipe and of the recipes that supply its missing intermediates.
local function equip(ctx, r, c)
    if makeTools(ctx, r, c.tools) then return true end
    for _, reagent in ipairs(c.reagents) do
        local _, _, maker = ctx.book.Unit(reagent[1], r.skill)
        if maker and maker ~= c and Choice.ToolCost(ctx, r, maker.tools) and makeTools(ctx, r, maker.tools) then return true end
    end
    return false
end

local function expectedCrafts(c, from, to)
    local sum = 0
    for skill = from, math.min(to, c.grey) - 1 do sum = sum + 1 / Choice.Chance(c, skill) end
    return sum
end

-- True while the player follows every step of the guide that uses an item, also through other intermediates.
local function isWanted(ctx, item)
    if ctx.intact[item] == nil then
        local intact = not (ctx.how.chosen and next(ctx.how.chosen))
        ctx.intact[item] = intact
        for id in pairs(Guides.Named(ctx.line)) do
            for reagent in Recipes.Reagents(id) do
                if reagent == item then
                    local product = Forecast.Product(id)
                    intact = intact and ctx.byId[id] ~= nil and (not product or isWanted(ctx, product))
                end
            end
        end
        ctx.intact[item] = intact
    end
    return ctx.intact[item]
end

-- Crafts of a "save for later" batch: the count of the guide. When the player excludes or replaces a consumer, the batch
-- shrinks to what the route still uses, but not below what the skill itself needs here. Units at hand are not crafted again.
local function batchSize(ctx, r, c, count, upper)
    if not c.product then return count end
    local units = count * c.made
    if r.demand and not isWanted(ctx, c.product) then
        local use = r.demand.After(c.product, r.skill - 1) * BATCH_RESERVE
        units = math.min(units, math.max(use, expectedCrafts(c, r.skill, math.min(upper, ctx.to)) * c.made))
    end
    units = units - (r.carry[c.product] or 0) - Choice.OwnStock(ctx, r, c.product)
    return math.max(0, math.ceil(units / c.made - 0.001))
end

-- Does the next "save for later" batch of the guide, if one is due. Returns false when the guide has none here.
local function followBatch(ctx, r)
    local index, id, count, upper
    local resumed = r.pending
    if resumed then index, id, count, upper = resumed.index, resumed.id, resumed.left, resumed.upper
    else index, id, count, upper = Guides.BatchAt(ctx.line, r.skill, r.done, r.haveTool, toolCatOfItem, ctx.how.mode) end
    if not index then return false end
    local c = ctx.byId[id]
    local usable = c and c.at <= r.skill and r.skill < c.grey and Choice.ToolCost(ctx, r, c.tools)
    if usable and not resumed then count = batchSize(ctx, r, c, count, upper) end
    if not usable or count <= 0 then
        r.done[index], r.pending = true, nil
    elseif equip(ctx, r, c) then
        r.skill = r.skill + 1
    else
        r.batches = true
        local reached, used, left = Guides.SimulateBatch(c.yellow, c.grey, r.skill, count, math.min(r.cap, ctx.to))
        -- The next step of the guide starts where the guide says; its count is meant to be enough, give or take a point.
        reached = math.min(reached, math.max(upper, r.skill))
        r.done[index] = true
        if left == 0 and reached == upper - 1 and reached > r.skill and upper <= math.min(r.cap, ctx.to) then
            local _, _, _, sameUpper = Guides.BatchAt(ctx.line, reached, r.done, r.haveTool, toolCatOfItem, ctx.how.mode)
            if sameUpper ~= upper then reached = upper end
        end
        addStep(r, c, { from = r.skill, to = reached, crafts = used, batch = true })
        craft(ctx, r, id, c.reagents, used)
        r.step, r.skill = nil, reached
        local split = left > 0 and reached == r.cap and r.cap < ctx.to and ctx.ranks[r.rank + 1]
        r.pending = split and { index = index, id = id, left = left, upper = upper } or nil
        r.done[index] = not split or nil
    end
    return true
end

-- Gains the next point with the best recipe, or leaves a gap where no recipe can.
local function followPoint(ctx, r, pinnedId)
    local guide, wantedTool
    if ctx.guide then
        local set, tool, pool = Guides.StepAt(ctx.line, r.skill, r.haveTool, toolCatOfItem, ctx.how.mode, r.done)
        guide, wantedTool = set and { set = set, pool = pool }, tool
    end
    local c, isNamed = pinnedId and ctx.byId[pinnedId], false
    local pinned = c and Choice.Rate(ctx, r, c, guide) or nil
    if not pinned then c, isNamed = Choice.Pick(ctx, r, guide) end
    local step = r.step
    if not c then
        if not (step and step.gap) then
            step = { gap = true, from = r.skill, to = r.skill }
            table.insert(r.plan, step)
        end
        r.step, step.to, r.skill = step, r.skill + 1, r.skill + 1
        return
    end
    if isNamed and wantedTool then
        local advanced = makeTools(ctx, r, { wantedTool })
        if advanced then r.skill = r.skill + 1 end
        -- The tool may open later than the recipe that leads to it: then the recipe itself goes on.
        if advanced or r.haveTool[wantedTool] then
            r.step = nil
            return
        end
    end
    if equip(ctx, r, c) then
        r.skill = r.skill + 1
        return
    end
    step = r.step
    if not (step and step.recipe == c.id and step.pinned == pinned) then
        step = addStep(r, c, { from = r.skill, crafts = 0, pinned = pinned, _guide = guide and guide.set })
        if guide and not isNamed and not pinned and not guide.pool then
            for id, order in pairs(guide.set) do if order == 1 then step.instead = id end end
        end
        r.step = step
    end
    step.to, step.crafts = r.skill + 1, step.crafts + 1 / c.chance
    craft(ctx, r, c.id, c.reagents, 1 / c.chance)
    r.skill = r.skill + 1
end

-- One pass from the first to the last skill. demand is what the previous pass used later on.
-- banned = recipes this pass must not choose by itself.
local function route(ctx, demand, banned)
    local how = ctx.how
    local r = {
        plan = {}, learned = {}, carry = {}, stock = {}, haveTool = {}, done = {}, virtual = 0,
        skill = ctx.from, demand = demand, banned = banned or {}, rank = math.floor((how.cap - ctx.bonus) / RANK_SIZE),
    }
    r.cap = r.rank * RANK_SIZE + ctx.bonus
    for cat in pairs(how.HasTool and PF.Data.tools or {}) do r.haveTool[cat] = how.HasTool(cat) or nil end
    while r.skill < ctx.to do
        if r.skill >= r.cap and ctx.ranks[r.rank + 1] then
            r.rank = r.rank + 1
            r.cap, r.step = r.rank * RANK_SIZE + ctx.bonus, nil
            table.insert(r.plan, { rank = ctx.ranks[r.rank] })
        end
        local pinnedId
        for _, pin in ipairs(how.chosen or {}) do
            if r.skill >= pin.from and r.skill < pin.to then pinnedId = pin.recipe; break end
        end
        if pinnedId or not ctx.guide or not followBatch(ctx, r) then followPoint(ctx, r, pinnedId) end
    end
    return r
end

-- A route spreads the price of learning over all skills up to the grey one, but may leave the recipe much earlier.
-- Returns the recipe that wastes the most this way, if that is worth another pass.
local function wasteful(ctx, plan, tried)
    local first, points = {}, {}
    for _, step in ipairs(plan) do
        if step.recipe and step.from and not step.pinned and not step.tool then
            first[step.recipe] = first[step.recipe] or step.from
            points[step.recipe] = (points[step.recipe] or 0) + step.to - step.from
        end
    end
    local worst, most = nil, WASTE
    for id, from in pairs(first) do
        local c = ctx.byId[id]
        local waste = (c.price + c.travel) * (1 - points[id] / math.max(1, c.grey - from))
        if not tried[id] and (waste > most or waste == most and worst and id < worst) then worst, most = id, waste end
    end
    return worst
end

-- Plans from skill `from` to `to`:
--   mode == "cheap" (default): the least net market cost, weighted by reagent availability and trainer/city access.
--   mode == "wowhead": follows the verified Wowhead WotLK 1-450 guide recipes, bridging excluded steps automatically.
-- The first pass finds which intermediates the route uses, the next ones know it: making them early saves their price
-- later. The market keeps the cheapest pass, the guide the last one, whose batches fit the consumers left in the route.
function Levelling.Plan(line, from, to, how)
    local ctx = prepare(line, from, to, how)
    local best, bestWorth, demand
    local changed = next(how.excluded) or how.chosen and next(how.chosen)
    local passes = ctx.wowhead and changed and CHANGED_PASSES or MARKET_PASSES
    local function try(banned)
        local r = route(ctx, demand, banned)
        local events, crafts, extra, unsure = ctx.book.Settle(r.plan, demand)
        return r, Levelling.Total(r.plan) + r.virtual
            + Choice.EFFORT * crafts + Choice.MAKE_EFFORT * extra + Choice.GUESS_PENALTY * unsure, events
    end
    for pass = 1, passes do
        local r, worth, events = try()
        if ctx.wowhead or pass == 1 or worth < bestWorth then best, bestWorth = r, worth end
        if ctx.wowhead and not r.batches or next(events) == nil then break end
        demand = Forecast.Demand(events)
    end
    local banned, tried = {}, {}
    for _ = 1, ctx.wowhead and 0 or WASTE_PASSES do
        local id = wasteful(ctx, best.plan, tried)
        if not id then break end
        banned[id], tried[id] = true, true
        local r, worth = try(banned)
        if worth < bestWorth then best, bestWorth = r, worth else banned[id] = nil end
    end
    Levelling.AssignStages(best.plan)
    Alternatives.Fill(ctx, best.plan)
    return best.plan, ctx
end

function Levelling.Total(plan)
    local total = 0
    for _, s in ipairs(plan) do total = total + (s.cost or 0) + (s.learn or 0) + (s.rank and s.rank.price or 0) end
    return total
end

Levelling.PrimaryReagent = Choice.PrimaryReagent
Levelling.Materials = Forecast.Materials
Levelling.MissingTools = Forecast.MissingTools
