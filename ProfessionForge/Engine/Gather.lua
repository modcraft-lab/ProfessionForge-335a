local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Gather = {}
local Gather = PF.Engine.Gather

local RANK_SIZE = 75

-- Pure gathering professions (Herbalism, Skinning, Fishing) shown in the top profession bar.
Gather.PURE_LINES = { 182, 393, 356 }
local PURE_SET = { [182] = true, [393] = true, [356] = true }

function Gather.IsPure(line)
    return line ~= nil and PURE_SET[line] == true
end

function Gather.Info(item)
    return PF.Data.gather and PF.Data.gather[item] or nil
end

function Gather.Prof(line)
    return PF.Data.gatherProfs and PF.Data.gatherProfs[line] or nil
end

function Gather.Paired(line)
    local p = Gather.Prof(line)
    return p and p.paired or {}
end

-- Filters a { { place, side? }, ... } list to the character's faction, returning up to `limit` place IDs.
function Gather.ZonesForSide(zones, side, limit)
    local out, seen, cap = {}, {}, limit or 3
    for _, z in ipairs(zones or {}) do
        local place, zSide = z[1], z[2]
        if place and not seen[place] and (not zSide or not side or zSide == side) then
            seen[place] = true
            table.insert(out, place)
            if #out >= cap then break end
        end
    end
    return out
end

-- Primary gathering profession line and required skill for an item, or nil when not directly gathered.
function Gather.PrimarySkill(item)
    local g = Gather.Info(item)
    if not g then return nil, nil end
    if g.herb then return 182, g.herb.skill or 1 end
    if g.mine then return 186, g.mine.skill or 1 end
    if g.skin then return 393, g.skin.skill or 1 end
    if g.fish then return 356, g.fish.skill or 1 end
    return nil, nil
end

-- Bag-usable right-click trade-good conversions (join & split, no profession or cooldown needed, generated from Spell.dbc):
-- { { srcItem, srcCount, outCount }, ... }.
local EMPTY = {}
function Gather.BagConversions(item)
    return PF.Data.conversions and PF.Data.conversions[item] or EMPTY
end

-- First bag conversion for `item`: returns (sourceItem, sourceUnitsPerOneTarget), covering both N->1 joins and 1->N splits.
function Gather.JoinedFrom(item)
    local c = Gather.BagConversions(item)[1]
    if c then return c[1], c[2] / c[3] end
end

-- Single-reagent, non-cooldown, non-remote profession recipes that produce reagent `item`:
-- { { recipe, line, skill, trainer, src, need, made, minMade, maxMade }, ... }, lowest required skill first.
local recipeConvs
function Gather.RecipeConversions(item)
    if not recipeConvs then
        recipeConvs = {}
        local Sources = PF.Engine.Sources
        local isReagent = {}
        for _, id in ipairs(Recipes.ReagentItems()) do isReagent[id] = true end
        for id in pairs(PF.Data.recipes) do
            local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
            if product and isReagent[product] and not Recipes.Cooldown(id) and (Recipes.Focus(id) or 0) <= 4 then
                local _, toolItems = Recipes.Tools(id)
                if #toolItems == 0 then
                    local nextReag = Recipes.Reagents(id)
                    local src, need = nextReag()
                    if src and src ~= product and not nextReag() then
                        local skill, trainer = Sources.MinSkill(id)
                        if skill then
                            local minMade, maxMade = Recipes.Made(id)
                            recipeConvs[product] = recipeConvs[product] or {}
                            table.insert(recipeConvs[product], {
                                recipe = id, line = Recipes.Profession(id),
                                skill = skill, trainer = trainer,
                                src = src, need = need,
                                made = (minMade + maxMade) / 2, minMade = minMade, maxMade = maxMade,
                            })
                        end
                    end
                end
            end
        end
        for _, list in pairs(recipeConvs) do
            table.sort(list, function(a, b)
                if a.skill ~= b.skill then return a.skill < b.skill end
                return a.recipe < b.recipe
            end)
        end
    end
    return recipeConvs[item] or EMPTY
end

-- Every raw/convertible source item ID referenced in PF.Data.conversions and PF.Data.gather (for cross-character Storage).
local extraTracked
function Gather.ConvertibleItems()
    if not extraTracked then
        local seen = {}
        extraTracked = {}
        local function add(id)
            if id and not seen[id] then
                seen[id] = true
                table.insert(extraTracked, id)
            end
        end
        for target, list in pairs(PF.Data.conversions or {}) do
            add(target)
            for _, c in ipairs(list) do add(c[1]) end
        end
        for target, g in pairs(PF.Data.gather or {}) do
            add(target)
            for _, key in ipairs({ "mill", "prosp", "shatter", "swap" }) do
                for _, entry in ipairs(g[key] or {}) do add(entry[1]) end
            end
        end
        table.sort(extraTracked)
    end
    return extraTracked
end

-- Raw goods that a profession breaks down into this item: { [profession] = { { source, average yield of 5, reqSkill }, ... } }.
function Gather.Sources(item)
    local g = Gather.Info(item)
    return { [773] = g and g.mill, [755] = g and g.prosp }
end

-- Picks the best raw herb (Milling) or ore (Prospecting) source for `list = { { srcItem, avgYieldPer5, reqSkill }, ... }`.
-- Optional `maxSkill` restricts choices to sources at or below the character's/alt's skill.
-- When `priceFn` returns positive auction prices, chooses the lowest effective cost per resulting pigment/gem.
function Gather.BestProcess(list, priceFn, maxSkill)
    if not list or #list == 0 then return nil end
    local best, bestCost
    for _, entry in ipairs(list) do
        local src, yield, req = entry[1], entry[2], entry[3] or 1
        if not maxSkill or req <= maxSkill then
            local p = priceFn and priceFn(src)
            local unitCost = (p and p > 0 and yield and yield > 0) and (p * 5 / yield) or nil
            if unitCost then
                if not bestCost or unitCost < bestCost then
                    best, bestCost = { src = src, yield = yield, reqSkill = req, unitCost = math.floor(unitCost + 0.5), srcPrice = p }, unitCost
                end
            elseif not best then
                best = { src = src, yield = yield, reqSkill = req }
            end
        end
    end
    return best
end

-- Fishing hint for a Cooking recipe: returns { item, skill, zones } for its fish reagent, or nil.
function Gather.RecipeFishHint(recipeId, side)
    if not recipeId then return nil end
    for item in Recipes.Reagents(recipeId) do
        local g = Gather.Info(item)
        if g and g.fish then
            return {
                item = item,
                skill = g.fish.skill or 1,
                zones = Gather.ZonesForSide(g.fish.zones, side, 3),
            }
        end
    end
    return nil
end

-- Ranks of a gathering profession in the same format as Levelling.Ranks(line).
function Gather.Ranks(line)
    local p = Gather.Prof(line)
    local out = {}
    for i, rank in ipairs(p and p.ranks or {}) do
        out[i] = { cap = RANK_SIZE * i, price = rank[1], skill = rank[2], level = rank[3], trainers = rank[4] }
    end
    return out
end

-- Real mining veins & top zones covering a smelting gap range (e.g. Mining 340-350 or 375-450).
function Gather.MiningGapNodes(from, to, side)
    local p = Gather.Prof(186)
    if not p then return nil end
    local objs, seenObj, zones, seenZone = {}, {}, {}, {}
    for _, st in ipairs(p.stages or {}) do
        if st.to > from and st.from < to then
            for _, o in ipairs(st.objs or {}) do
                if not seenObj[o[1]] then
                    seenObj[o[1]] = true
                    table.insert(objs, { obj = o[1], skill = o[2] })
                end
            end
            for _, place in ipairs(Gather.ZonesForSide(st.zones, side, 4)) do
                if not seenZone[place] and #zones < 4 then
                    seenZone[place] = true
                    table.insert(zones, place)
                end
            end
        end
    end
    if #objs == 0 then return nil end
    return { objs = objs, zones = zones }
end

-- Builds a 1-450 levelling plan (rank trainer steps + gathering range steps) for a gathering profession (182/393/356).
function Gather.Plan(line, from, cap, side)
    local p = Gather.Prof(line)
    if not p then return {} end
    from = math.max(1, from or 1)
    if from >= 450 then return {} end
    cap = math.max(cap or 75, 75)
    local ranks = Gather.Ranks(line)
    local bonus = cap > 0 and cap % RANK_SIZE or 0
    local rankIndex = math.floor((cap - bonus) / RANK_SIZE)
    local nextCap = rankIndex * RANK_SIZE + bonus
    local plan = {}

    local function pushRankUpTo(skill)
        while skill >= nextCap and ranks[rankIndex + 1] do
            rankIndex = rankIndex + 1
            nextCap = rankIndex * RANK_SIZE + bonus
            local stIdx = math.min(6, math.max(1, math.floor(ranks[rankIndex].cap / RANK_SIZE + 0.5)))
            table.insert(plan, { rank = ranks[rankIndex], _stage = stIdx })
        end
    end

    for _, st in ipairs(p.stages or {}) do
        if st.to > from then
            local cur = math.max(from, st.from)
            while cur < st.to do
                pushRankUpTo(cur)
                local stop = st.to
                if nextCap > cur and nextCap < stop and ranks[rankIndex + 1] then stop = nextCap end
                -- Also align stage chunks at 75-point rank boundaries for clean RankCards filtering.
                local stageEnd = (math.floor(cur / RANK_SIZE) + 1) * RANK_SIZE
                if stageEnd > cur and stageEnd < stop then stop = stageEnd end
                local stIdx = math.min(6, math.max(1, math.floor(cur / RANK_SIZE) + 1))
                table.insert(plan, {
                    gather = true,
                    line = line,
                    from = cur,
                    to = stop,
                    objs = st.objs,
                    items = st.items,
                    min = st.min,
                    max = st.max,
                    zones = Gather.ZonesForSide(st.zones, side, 4),
                    _stage = stIdx,
                })
                cur = stop
            end
        end
    end
    return plan
end

-- Computes per-rank-stage summary (step count, trainer flag, training cost) for UI.RankCards.
function Gather.StageStats(plan)
    local stages = {}
    for r = 1, 6 do stages[r] = { steps = 0, readySteps = 0, trainer = false, cost = 0 } end
    for _, step in ipairs(plan or {}) do
        local st = stages[step._stage or 1]
        if step.rank then
            st.trainer = true
            st.cost = st.cost + (step.rank.price or 0)
        elseif step.gather then
            st.steps = st.steps + 1
        end
    end
    return stages
end
