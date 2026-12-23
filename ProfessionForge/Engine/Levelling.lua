local _, PF = ...
local Recipes, Guides = PF.Engine.Recipes, PF.Engine.Guides
PF.Engine.Levelling = {}
local Levelling = PF.Engine.Levelling

local RANK_SIZE = 75            -- each rank of a profession raises the maximum skill by this much
local EFFORT = 1500             -- copper (15s) a craft costs in time & AH liquidity, stopping 100-craft green gambles
local GREEN_GUARD = 15000       -- quadratic penalty past 4 crafts/point (<25% chance) so market mode avoids deep green
local GUIDE_CRAFT = 25000       -- copper/craft when bridging an excluded Wowhead step so orange/yellow wins
local GUIDE_GREEN = 150000      -- heavy green penalty when bridging an excluded Wowhead step
local RARE_PENALTY = 120000     -- penalty per scarce reagent when bridging in Wowhead mode
local SWITCH_EFFORT = 500       -- small hysteresis (5s) in Market mode to avoid 1-point hopping
local GUIDE_SWITCH = 35000      -- stronger hysteresis (3.5g) when bridging an excluded Wowhead step
local GUESS_PENALTY = 100000    -- virtual 10g penalty per craft when auction data exists but a reagent is absent from AH
local SPECIAL_PENALTY = 5000000 -- virtual copper penalty (500g) so gold recipes beat token/award ones whenever available
local FOCUS_PENALTY = 5000000   -- virtual 500g penalty on remote crafting stations (focus > 4: Moonwell, Black Anvil, etc.)
local SELL_FIELD = 8            -- field of PF.Data.items: merchant sell price in copper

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
local function isScarce(item)
    if (PF.Data.goods and PF.Data.goods[item]) or Recipes.Maker(item) then return false end
    local info = PF.Data.items[item]
    if info and info[3] == 12 then return true end -- quest-class drops (Black Diamond, etc.)
    return (ensureReagentUses()[item] or 0) <= 2
end

-- Signature (rarest non-vendor) reagent of a recipe, used to diversify alternatives across distinct materials.
function Levelling.PrimaryReagent(id)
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

local function avgMade(id)
    local min, max = Recipes.Made(id)
    return (min + max) / 2
end

local function sellPrice(item, sellFn)
    if sellFn then return sellFn(item) or 0 end
    local info = PF.Data.items[item]
    return info and info[SELL_FIELD] or 0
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

-- Chance of a skill point from one craft: sure while orange, then falling evenly from yellow to 0 at grey.
function Levelling.Chance(id, skill)
    local yellow, _, grey = Recipes.Thresholds(id)
    if skill < yellow then return 1 end
    return skill >= grey and 0 or (grey - skill) / (grey - yellow)
end

local function markToolItem(item, haveTool)
    if not item or not PF.Data.tools then return end
    for cat, info in pairs(PF.Data.tools) do
        for _, sat in ipairs(info[2]) do if sat == item then haveTool[cat] = true; break end end
    end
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

-- Exact forward accounting over the rounded plan: tracks intermediates (step.save / step.used),
-- deducts owned bags/bank stock when how.Stock is active, and computes exact net step costs.
local function finalizePlan(plan, how, itemPrice)
    local pool, remStock, useStock = {}, {}, how.Stock ~= nil
    local function takeOwn(item, want)
        if not useStock or want <= 0 then return 0 end
        local avail = remStock[item]
        if avail == nil then avail = math.max(0, math.floor(how.Stock(item) or 0)); remStock[item] = avail end
        local got = math.min(avail, want)
        remStock[item] = avail - got
        return got
    end
    for _, s in ipairs(plan) do
        if s.recipe then
            if not s.tool then s.crafts = math.ceil(s.crafts - 0.001) end
            local reagentCost, used = 0, {}
            for item, count in Recipes.Reagents(s.recipe) do
                local need, fromPlan, queue = count * s.crafts, 0, pool[item]
                if queue then
                    local left = need
                    for _, entry in ipairs(queue) do
                        if left <= 0 then break end
                        local take = math.min(entry.left, left)
                        if take > 0 then
                            entry.left, left, fromPlan = entry.left - take, left - take, fromPlan + take
                            entry.step.save = (entry.step.save or 0) + take
                        end
                    end
                end
                if fromPlan > 0 then table.insert(used, { item = item, count = fromPlan }) end
                local fromOwn = takeOwn(item, need - fromPlan)
                if itemPrice then
                    local buy = need - fromPlan - fromOwn
                    if buy > 0 then reagentCost = reagentCost + buy * itemPrice(item) end
                    if fromPlan > 0 then reagentCost = reagentCost + fromPlan * sellPrice(item, how.Sell) end
                end
            end
            if #used > 0 then s.used = used end
            local prod = not Recipes.IsEnchant(s.recipe) and Recipes.Product(s.recipe)
            if itemPrice then
                s.cost = reagentCost - (prod and sellPrice(prod, how.Sell) * avgMade(s.recipe) * s.crafts or 0)
            else
                s.cost = s.crafts * (s.unitCost or 0)
            end
            s.unitCost = nil
            if prod then
                local made = math.floor(avgMade(s.recipe) * s.crafts)
                if made > 0 then
                    pool[prod] = pool[prod] or {}
                    table.insert(pool[prod], { step = s, left = made })
                end
            end
        end
    end
end

-- Plans from skill `from` to `to`:
--   mode == "cheap" (default): minimizes net Warmane market cost weighted by reagent availability and trainer/city access.
--   mode == "wowhead": follows the verified Wowhead WotLK 1-450 guide recipes, bridging excluded steps automatically.
function Levelling.Plan(line, from, to, how)
    local candidates, candById = {}, {}
    for _, id in ipairs(Recipes.List(line)) do
        if not how.excluded[id] then
            local price, at, special, travel = how.Learn(id)
            if price then
                local yellow, _, grey = Recipes.Thresholds(id)
                local cost, guessed = how.Cost(id)
                local stationPen = (Recipes.Focus(id) or 0) > 4 and FOCUS_PENALTY or 0
                local c = {
                    id = id, price = price, at = at, special = special, cd = Recipes.Cooldown(id),
                    travel = (travel or 0) + stationPen, reqCats = (Recipes.Tools(id)),
                    cost = cost, guessed = guessed, yellow = yellow, grey = grey,
                }
                table.insert(candidates, c)
                candById[id] = c
            end
        end
    end

    local ranks, plan, learned, carry, stock, haveTool = Levelling.Ranks(line), {}, {}, {}, {}, {}
    local wowhead = how.mode == "wowhead" or (how.mode == "fish" and line == 185)
    local hasGuide = wowhead and Guides.Has(line, how.mode)
    local useStock = how.Stock ~= nil
    local priceCache, guessCache = {}, {}
    local itemPrice = how.ItemPrice and function(item)
        local p = priceCache[item]
        if p == nil then
            local price, g = how.ItemPrice(item)
            p = price or 0
            priceCache[item], guessCache[item] = p, g == true
        end
        return p, guessCache[item]
    end or nil
    local function ownStock(item)
        if not useStock then return 0 end
        local s = stock[item]
        if s == nil then
            s = math.max(0, math.floor(how.Stock(item) or 0))
            stock[item] = s
        end
        return s
    end
    if how.HasTool then
        for cat in pairs(PF.Data.tools or {}) do
            if how.HasTool(cat) then haveTool[cat] = true end
        end
    end

    local function consumeAndProduce(id, crafts)
        for item, count in Recipes.Reagents(id) do
            local left = count * crafts
            local fromCarry = math.min(carry[item] or 0, left)
            if fromCarry > 0 then
                carry[item] = carry[item] - fromCarry
                if carry[item] <= 0 then carry[item] = nil end
                left = left - fromCarry
            end
            if left > 0 and useStock then
                local fromOwn = math.min(ownStock(item), left)
                if fromOwn > 0 then stock[item] = stock[item] - fromOwn end
            end
        end
        local prod = not Recipes.IsEnchant(id) and Recipes.Product(id)
        if prod then
            carry[prod] = (carry[prod] or 0) + avgMade(id) * crafts
            markToolItem(prod, haveTool)
        end
    end

    local function effectiveCost(c, craftsNeeded, holdItem)
        if not itemPrice then return c.cost * craftsNeeded, c.guessed, 0, 0, 0 end
        local total, grossBuy, scarceBuy, ownUsed, guessed = 0, 0, 0, 0, false
        for item, count in Recipes.Reagents(c.id) do
            local need = count * craftsNeeded
            local availCarry = item == holdItem and 0 or (carry[item] or 0)
            local fromCarry = math.min(availCarry, need)
            local rem = need - fromCarry
            local fromOwn = rem > 0 and math.min(ownStock(item), rem) or 0
            local reused = fromCarry + fromOwn
            local buy = need - reused
            ownUsed = ownUsed + fromOwn
            if reused > 0 then total = total + reused * sellPrice(item, how.Sell) end
            if buy > 0 then
                local price, g = itemPrice(item)
                total = total + buy * price
                grossBuy = grossBuy + buy * price
                if g then guessed = true end
                if isScarce(item) then scarceBuy = scarceBuy + buy end
            end
        end
        local prod = not Recipes.IsEnchant(c.id) and Recipes.Product(c.id)
        if prod then total = total - sellPrice(prod, how.Sell) * avgMade(c.id) * craftsNeeded end
        return total, guessed, grossBuy, scarceBuy, ownUsed
    end

    -- Precompute craftable tool metadata once per Plan call so inner skill-point scoring does zero extra lookups.
    local toolMeta = {}
    if how.HasTool then
        for cat, info in pairs(PF.Data.tools or {}) do
            local rec = info[1]
            if rec and Recipes.Profession(rec) == line then
                local price, at, special, travel
                if how.LearnTool then price, at, special, travel = how.LearnTool(rec) else price, at, special, travel = how.Learn(rec) end
                local subItems = {}
                for item in Recipes.Reagents(rec) do
                    local subCat = toolCatOfItem(item)
                    if subCat then table.insert(subItems, { item = item, cat = subCat }) end
                end
                toolMeta[cat] = {
                    rec = rec, price = price, at = at or 0, special = special,
                    travel = travel or 0, craftCost = math.max(0, (how.Cost(rec)) or 0),
                    reqCats = (Recipes.Tools(rec)), subItems = subItems,
                }
            end
        end
    end

    -- Checks whether all missing craftable tools of `line` required by candidate `c` can be learned and crafted at `skill`,
    -- returning their combined virtual setup cost (or nil when a required tool is excluded or above `skill`).
    local function checkToolCat(cat, skill, seen)
        if haveTool[cat] or seen[cat] then return 0 end
        local meta = toolMeta[cat]
        if not meta then return 0 end
        if how.excluded[meta.rec] or not meta.price or meta.at > skill then return nil end
        seen[cat] = true
        local sum = 0
        for _, sub in ipairs(meta.reqCats) do
            local subCost = checkToolCat(sub, skill, seen)
            if not subCost then return nil end
            sum = sum + subCost
        end
        for _, sub in ipairs(meta.subItems) do
            if (carry[sub.item] or 0) < 1 and not (how.HasItem and how.HasItem(sub.item)) then
                local subCost = checkToolCat(sub.cat, skill, seen)
                if not subCost then return nil end
                sum = sum + subCost
            end
        end
        local learnCost = learned[meta.rec] and 0 or (meta.price + meta.travel + (meta.special and SPECIAL_PENALTY or 0))
        return sum + meta.craftCost + learnCost
    end

    local function missingToolCost(c, skill)
        if not how.HasTool or #c.reqCats == 0 then return 0 end
        local sum, seen = 0, {}
        for _, cat in ipairs(c.reqCats) do
            local cost = checkToolCat(cat, skill, seen)
            if not cost then return nil end
            sum = sum + cost
        end
        return sum
    end

    -- Recursively inserts any missing craftable tool required by a recipe. Returns true if a tool step advanced skill by 1.
    local step
    local function ensureToolCat(cat, skill, seen)
        if haveTool[cat] or seen[cat] then return false end
        local info = PF.Data.tools and PF.Data.tools[cat]
        local rec = info and info[1]
        if not rec or Recipes.Profession(rec) ~= line then return false end
        seen[cat] = true
        for _, sub in ipairs((Recipes.Tools(rec))) do ensureToolCat(sub, skill, seen) end
        for item in Recipes.Reagents(rec) do
            local subCat = toolCatOfItem(item)
            if subCat and (carry[item] or 0) < 1 and not (how.HasItem and how.HasItem(item)) then
                ensureToolCat(subCat, skill, seen)
            end
        end
        local price, at, special
        if how.LearnTool then price, at, special = how.LearnTool(rec) else price, at, special = how.Learn(rec) end
        if at and at > skill then return false end
        local yellow = Recipes.Thresholds(rec)
        local givesPoint = skill < yellow and not seen.advanced
        local toolStep = { recipe = rec, crafts = 1, tool = cat, cost = 0, unitCost = (how.Cost(rec)), others = {} }
        if givesPoint then
            toolStep.from, toolStep.to = skill, skill + 1
            seen.advanced = true
        end
        if not learned[rec] and price and price > 0 then toolStep.learn = price end
        if not learned[rec] and special then toolStep.special = true end
        learned[rec] = true
        table.insert(plan, toolStep)
        consumeAndProduce(rec, 1)
        haveTool[cat] = true
        step = nil
        return givesPoint
    end

    local function ensureRecipeTools(id, skill)
        if not how.HasTool then return false end
        local reqCats = Recipes.Tools(id)
        if #reqCats == 0 then return false end
        local seen = {}
        for _, cat in ipairs(reqCats) do ensureToolCat(cat, skill, seen) end
        return seen.advanced == true
    end

    -- Racial bonuses (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) shift every rank cap evenly.
    local bonus = how.cap > 0 and how.cap % RANK_SIZE or 0
    local rankIndex = math.floor((how.cap - bonus) / RANK_SIZE)
    local cap = rankIndex * RANK_SIZE + bonus
    local skill, doneBatch, pending = from, {}, nil
    while skill < to do
        if skill >= cap and ranks[rankIndex + 1] then
            rankIndex = rankIndex + 1
            cap = rankIndex * RANK_SIZE + bonus
            table.insert(plan, { rank = ranks[rankIndex] })
            step = nil
        end
        local pinnedId
        for _, pin in ipairs(how.chosen or {}) do
            if skill >= pin.from and skill < pin.to then pinnedId = pin.recipe; break end
        end
        local handled = false
        if hasGuide and not pinnedId then
            local bIdx, bId, bCount, resumed
            if pending then bIdx, bId, bCount, resumed = pending.idx, pending.id, pending.rem, true
            else bIdx, bId, bCount = Guides.BatchAt(line, skill, doneBatch, haveTool, toolCatOfItem, how.mode) end
            if bIdx then
                handled = true
                local c = candById[bId]
                if not c or c.at > skill or skill >= c.grey or missingToolCost(c, skill) == nil then
                    doneBatch[bIdx], pending = true, nil
                else
                    if not resumed and useStock then
                        local prod = not Recipes.IsEnchant(bId) and Recipes.Product(bId)
                        local have = prod and (ownStock(prod) + (carry[prod] or 0)) or 0
                        local needU = bCount * avgMade(bId)
                        bCount = have >= needU and 0 or math.ceil((needU - have) / avgMade(bId))
                    end
                    if bCount <= 0 then
                        doneBatch[bIdx], pending = true, nil
                    elseif ensureRecipeTools(bId, skill) then
                        skill = skill + 1
                    else
                        local endSk, used, rem = Guides.SimulateBatch(bId, skill, bCount, math.min(cap, to))
                        local bs = { recipe = bId, from = skill, to = endSk, crafts = used, cost = 0, unitCost = c.cost, others = {} }
                        if not learned[bId] and c.price > 0 then bs.learn = c.price end
                        if not learned[bId] and c.special then bs.special = true end
                        learned[bId] = true
                        table.insert(plan, bs)
                        consumeAndProduce(bId, used)
                        step, skill = nil, endSk
                        if rem > 0 and endSk == cap and cap < to and ranks[rankIndex + 1] then
                            pending = { idx = bIdx, id = bId, rem = rem }
                        else doneBatch[bIdx], pending = true, nil end
                    end
                end
            end
        end
        if not handled then
            local activeProd = step and step.recipe and Levelling.Chance(step.recipe, skill) > 0
                and not Recipes.IsEnchant(step.recipe) and Recipes.Product(step.recipe) or nil
            local scored, guideScored, guideCds = {}, {}, {}
            local wantedSet, wantedToolCat
            if hasGuide then wantedSet, wantedToolCat = Guides.StepAt(line, skill, haveTool, toolCatOfItem, how.mode, doneBatch) end
            local pinnedEntry
            for _, c in ipairs(candidates) do
                if c.at <= skill and skill < c.grey then
                    local toolSetup = missingToolCost(c, skill)
                    if toolSetup ~= nil then
                        local chance = skill < c.yellow and 1 or (c.grey - skill) / (c.grey - c.yellow)
                        if pinnedId and c.id == pinnedId then pinnedEntry = { c = c, chance = chance, pinned = true } end
                        if c.cd then
                            if wantedSet and wantedSet[c.id] then table.insert(guideCds, { c = c, chance = chance, order = wantedSet[c.id] }) end
                        else
                            local craftsNeeded = 1 / chance
                            local hold = activeProd and c.id ~= step.recipe and activeProd or nil
                            local netCost, guessed, grossBuy, scarceBuy, ownUsed = effectiveCost(c, craftsNeeded, hold)
                            local learnCost = (learned[c.id] and 0 or (c.price + c.travel + (c.special and SPECIAL_PENALTY or 0))) + toolSetup
                            local learn = learnCost / (c.grey - skill)
                            local ownedCraft = useStock and ownUsed > 0 and grossBuy == 0
                            local ownedBonus = ownedCraft and -30000 or (useStock and ownUsed > 0 and -10000 or 0)
                            local extra = guessed and GUESS_PENALTY * craftsNeeded or 0
                            local greenGuard = craftsNeeded > 4 and GREEN_GUARD * (craftsNeeded - 4) * (craftsNeeded - 4) or 0
                            local score
                            if wowhead then
                                local greenPen = chance < 0.5 and GUIDE_GREEN * (craftsNeeded - 2) or 0
                                local switchCost = (step and step.recipe and c.id ~= step.recipe) and (ownedCraft and SWITCH_EFFORT or GUIDE_SWITCH) or 0
                                score = GUIDE_CRAFT * craftsNeeded + greenPen + scarceBuy * RARE_PENALTY
                                    + math.max(netCost, 0) * 0.5 + ownedBonus + switchCost + learn
                            else
                                local scarceTie = (not how.auction or guessed) and scarceBuy * 15000 or 0
                                local switchCost = (step and step.recipe and c.id ~= step.recipe) and SWITCH_EFFORT or 0
                                score = math.max(netCost, 0) + extra + greenGuard + scarceTie + ownedBonus + EFFORT * craftsNeeded + switchCost + learn
                            end
                            local entry = { c = c, chance = chance, score = score, scarce = scarceBuy, own = ownUsed }
                            if wantedSet and wantedSet[c.id] then
                                local gSwitch = (step and step.recipe and c.id ~= step.recipe) and SWITCH_EFFORT or 0
                                local gScore = math.max(netCost, 0) + extra + greenGuard + EFFORT * craftsNeeded + gSwitch + learn
                                table.insert(guideScored, { c = c, chance = chance, score = gScore, tier = ownedCraft and 0 or 1, order = wantedSet[c.id] })
                            end
                            table.insert(scored, entry)
                        end
                    end
                end
            end
            table.sort(scored, function(a, b)
                if a.score ~= b.score then return a.score < b.score end
                if a.chance ~= b.chance then return a.chance > b.chance end
                return a.c.id < b.c.id
            end)
            if #guideScored > 1 then
                table.sort(guideScored, function(a, b)
                    if a.tier ~= b.tier then return a.tier < b.tier end
                    if a.score ~= b.score then return a.score < b.score end
                    if a.chance ~= b.chance then return a.chance > b.chance end
                    return a.order < b.order
                end)
            end
            local guideChoice = guideScored[1]
            local best = pinnedEntry or guideChoice or scored[1]
            if not best then
                if not (step and step.gap) then step = { gap = true, from = skill, to = skill }; table.insert(plan, step) end
                step.to, skill = skill + 1, skill + 1
            elseif not pinnedEntry and guideChoice and wantedToolCat then
                if ensureToolCat(wantedToolCat, skill, {}) then skill = skill + 1 end
                step = nil
            elseif ensureRecipeTools(best.c.id, skill) then
                skill = skill + 1
            else
                local c = best.c
                if not (step and step.recipe == c.id and (step.pinned == true) == (best.pinned == true)) then
                    step = { recipe = c.id, from = skill, crafts = 0, cost = 0, unitCost = c.cost, others = {}, pinned = best.pinned or nil }
                    if not learned[c.id] and c.price > 0 then step.learn = c.price end
                    if not learned[c.id] and c.special then step.special = true end
                    local seenAlt, seenSig = { [c.id] = true }, {}
                    local ownSig = Levelling.PrimaryReagent(c.id)
                    if ownSig then seenSig[ownSig] = true end
                    local function pushAlt(id, requireUniqueSig, limit)
                        if seenAlt[id] or #step.others >= limit then return end
                        local sig = Levelling.PrimaryReagent(id)
                        if requireUniqueSig and sig and seenSig[sig] then return end
                        seenAlt[id] = true
                        if sig then seenSig[sig] = true end
                        table.insert(step.others, id)
                    end
                    if #guideScored > 0 then
                        for _, alt in ipairs(guideScored) do pushAlt(alt.c.id, true, 6) end
                        for _, alt in ipairs(guideCds) do pushAlt(alt.c.id, false, 7) end
                        for _, alt in ipairs(guideScored) do pushAlt(alt.c.id, false, 6) end
                        if #step.others == 0 and c.travel > 0 then
                            for _, alt in ipairs(scored) do
                                if alt.chance >= 0.25 and alt.c.travel == 0 and alt.scarce == 0 and not alt.c.special then pushAlt(alt.c.id, false, 2) end
                            end
                        end
                    else
                        local bestScore = scored[1] and scored[1].score or 0
                        local maxScore = math.max(bestScore * 3, bestScore + 500000)
                        for _, alt in ipairs(scored) do
                            if alt.chance >= 0.25 and alt.c.travel < FOCUS_PENALTY and alt.scarce == 0
                                and (not alt.c.special or learned[alt.c.id]) and ((alt.own or 0) > 0 or alt.score <= maxScore) then
                                pushAlt(alt.c.id, true, 5)
                            end
                        end
                    end
                    learned[c.id] = true
                    table.insert(plan, step)
                else
                    for _, alt in ipairs(guideCds) do
                        if alt.c.id ~= step.recipe then
                            local exists = false
                            for _, id in ipairs(step.others) do if id == alt.c.id then exists = true; break end end
                            if not exists then step.others[math.min(#step.others + 1, 7)] = alt.c.id end
                        end
                    end
                end
                step.to, skill = skill + 1, skill + 1
                local craftsNeeded = 1 / best.chance
                step.crafts = step.crafts + craftsNeeded
                consumeAndProduce(c.id, craftsNeeded)
            end
        end
    end
    finalizePlan(plan, how, itemPrice)
    Levelling.AssignStages(plan)
    return plan
end

function Levelling.Total(plan)
    local total = 0
    for _, s in ipairs(plan) do total = total + (s.cost or 0) + (s.learn or 0) + (s.rank and s.rank.price or 0) end
    return total
end

function Levelling.Materials(plan)
    local out, made = {}, {}
    for _, s in ipairs(plan) do
        if s.recipe then
            for item, count in Recipes.Reagents(s.recipe) do
                local need = count * s.crafts
                local reused = math.min(made[item] or 0, need)
                made[item] = (made[item] or 0) - reused
                if need > reused then out[item] = (out[item] or 0) + need - reused end
            end
            local prod = not Recipes.IsEnchant(s.recipe) and Recipes.Product(s.recipe)
            local created = prod and math.floor(avgMade(s.recipe) * s.crafts) or 0
            if created > 0 then made[prod] = (made[prod] or 0) + created end
        end
    end
    return out
end

function Levelling.MissingTools(plan, hasTool, hasItem)
    local out, seenCat = {}, {}
    for _, s in ipairs(plan) do
        if s.recipe then
            local cats, items = Recipes.Tools(s.recipe)
            for _, cat in ipairs(cats) do
                if not seenCat[cat] then
                    seenCat[cat] = true
                    local info = PF.Data.tools and PF.Data.tools[cat]
                    if info and not info[1] and not (hasTool and hasTool(cat)) and info[2][1] then out[info[2][1]] = 1 end
                end
            end
            for _, item in ipairs(items) do if not (hasItem and hasItem(item)) then out[item] = 1 end end
        end
    end
    return out
end
