local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Levelling = {}
local Levelling = PF.Engine.Levelling

local RANK_SIZE = 75         -- each rank of a profession raises the maximum skill by this much
local EFFORT = 100           -- copper a craft costs in time, so a sure point wins over a cheaper gamble
local GUESS_PENALTY = 100000 -- virtual 10g penalty per craft when auction data exists but a reagent is absent from the AH
local SPECIAL_PENALTY = 5000000 -- virtual copper penalty (500g) so trainer/gold recipes beat token/shard ones whenever available

-- Ranks of a profession, Apprentice first: { cap = highest skill with it, price in copper, skill and character level to learn it }.
function Levelling.Ranks(line)
    local out = {}
    for i, rank in ipairs(PF.Data.professions[line][3]) do
        out[i] = { cap = RANK_SIZE * i, price = rank[1], skill = rank[2], level = rank[3] }
    end
    return out
end

-- Chance of a skill point from one craft, as the game counts it: sure while the recipe is orange,
-- then falling evenly from yellow to nothing at grey.
function Levelling.Chance(id, skill)
    local yellow, _, grey = Recipes.Thresholds(id)
    if skill < yellow then return 1 end
    if skill >= grey then return 0 end
    return (grey - skill) / (grey - yellow)
end

-- The cheapest way to each skill point, with every recipe the character has or can learn for money.
-- how = {
--   Learn(id) -> price to learn it (0 when known), skill from which it can be learned, true when it costs a special currency;
--                nil when there is no sure way;
--   Cost(id) -> money one craft takes, after what its products sell for;
--   excluded = { [recipe] = true }, cap = the highest skill of the current rank }
-- Returns a list of
--   { recipe, from, to, crafts, cost, learn = price to learn first or nil, special = true for a special currency, others = { the next best recipes } }
--   { rank = ranks[i] } where the trainer has to teach the next rank, and { gap = true, from, to } where nothing gives skill.
-- A point costs what the crafts for it cost on average, a profit counts as nothing; the price to learn a recipe is spread
-- over the points it can still give.
function Levelling.Plan(line, from, to, how)
    local candidates = {}
    for _, id in ipairs(Recipes.List(line)) do
        if not how.excluded[id] and not Recipes.Cooldown(id) then
            local price, at, special = how.Learn(id)
            if price then
                local yellow, _, grey = Recipes.Thresholds(id)
                local cost, guessed = how.Cost(id)
                table.insert(candidates, { id = id, price = price, at = at, special = special, cost = cost, guessed = guessed, yellow = yellow, grey = grey })
            end
        end
    end
    local ranks, plan, learned = Levelling.Ranks(line), {}, {}
    -- Racial bonuses (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) shift every rank cap evenly.
    local bonus = how.cap > 0 and how.cap % RANK_SIZE or 0
    local rankIndex = math.floor((how.cap - bonus) / RANK_SIZE)
    local cap = rankIndex * RANK_SIZE + bonus
    local step
    for skill = from, to - 1 do
        if skill >= cap and ranks[rankIndex + 1] then
            rankIndex = rankIndex + 1
            cap = rankIndex * RANK_SIZE + bonus
            table.insert(plan, { rank = ranks[rankIndex] })
            step = nil
        end
        local scored = {}
        for _, c in ipairs(candidates) do
            if c.at <= skill and skill < c.grey then
                local chance = skill < c.yellow and 1 or (c.grey - skill) / (c.grey - c.yellow)
                local learnCost = c.price + (c.special and SPECIAL_PENALTY or 0)
                local learn = learned[c.id] and 0 or learnCost / (c.grey - skill)
                local extra = c.guessed and GUESS_PENALTY or 0
                table.insert(scored, { c = c, chance = chance, score = (math.max(c.cost, 0) + extra + EFFORT) / chance + learn })
            end
        end
        table.sort(scored, function(a, b)
            if a.score ~= b.score then return a.score < b.score end
            if a.chance ~= b.chance then return a.chance > b.chance end
            return a.c.id < b.c.id
        end)
        local best = scored[1]
        if not best then
            if not (step and step.gap) then
                step = { gap = true, from = skill, to = skill }
                table.insert(plan, step)
            end
            step.to = skill + 1
        else
            local c = best.c
            if not (step and step.recipe == c.id) then
                step = { recipe = c.id, from = skill, crafts = 0, cost = 0, unitCost = c.cost, others = {} }
                if not learned[c.id] and c.price > 0 then step.learn = c.price end
                if not learned[c.id] and c.special then step.special = true end
                for i = 2, math.min(3, #scored) do table.insert(step.others, scored[i].c.id) end
                learned[c.id] = true
                table.insert(plan, step)
            end
            step.to = skill + 1
            step.crafts = step.crafts + 1 / best.chance
        end
    end
    for _, s in ipairs(plan) do
        if s.recipe then
            s.crafts = math.ceil(s.crafts - 0.001)
            s.cost = s.crafts * s.unitCost
            s.unitCost = nil
        end
    end
    return plan
end

-- Money for the whole plan: crafts, recipes to learn and ranks.
function Levelling.Total(plan)
    local total = 0
    for _, s in ipairs(plan) do total = total + (s.cost or 0) + (s.learn or 0) + (s.rank and s.rank.price or 0) end
    return total
end

-- { [item] = amount } for the crafts of the plan.
function Levelling.Materials(plan)
    local out = {}
    for _, s in ipairs(plan) do
        if s.recipe then
            for item, count in Recipes.Reagents(s.recipe) do out[item] = (out[item] or 0) + count * s.crafts end
        end
    end
    return out
end
