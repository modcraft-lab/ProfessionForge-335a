local _, PF = ...
local Core, Recipes, Levelling, Sources, Guides = PF.Core, PF.Engine.Recipes, PF.Engine.Levelling, PF.Engine.Sources, PF.Engine.Guides
local Forecast, Alternatives = PF.Engine.Forecast, PF.Engine.Alternatives
local TradeSkill, Character, Prices, Bags = PF.Game.TradeSkill, PF.Game.Character, PF.Game.Prices, PF.Game.Bags
PF.Game.Plan = {}
local Plan = PF.Game.Plan

local TOP = 450
local CITY_VENDOR_TRIP = 50000    -- virtual 5g convenience cost for buying a recipe from a capital-city vendor
local REMOTE_VENDOR_TRIP = 350000 -- virtual 35g convenience cost for travelling to a remote zone vendor
local THISTLE_TEA_RECIPE = 18160  -- sold by Smudge Thunderwood inside Rogue-only Ravenholdt Manor

-- Major faction and neutral sanctuary capitals (Undercity, Stormwind, Ironforge, Orgrimmar, Thunder Bluff,
-- Darnassus, Silvermoon, Exodar, Shattrath, Dalaran).
local CAPITALS = {
    [1497] = true, [1519] = true, [1537] = true, [1637] = true, [1638] = true,
    [1657] = true, [3487] = true, [3557] = true, [3703] = true, [4395] = true,
}

-- What the character has for good; skill and level grow while levelling, so they do not close a source.
local WHO = { rank = math.huge, level = math.huge, Standing = Character.Standing, Knows = Character.Knows }

-- Trainers and merchants of a recipe, without holiday ones; trainers that differ only by place count as one.
local teachers = {}
local function teachersOf(id, side)
    local bySide = teachers[side] or {}
    teachers[side] = bySide
    if not bySide[id] then
        local list, seen = {}, {}
        for _, source in ipairs((Sources.Of(id, side))) do
            local key = source.kind == "trainer" and table.concat({ source.price or 0, source.skill or 0, source.spell or 0, source.npcFaction or 0 }, ":")
            if (key and not seen[key] or source.kind == "vendor" or source.kind == "auto") and not source.event then
                if key then seen[key] = true end
                table.insert(list, source)
            end
        end
        bySide[id] = list
    end
    return bySide[id]
end

-- The recipe item itself in the bags, the bank, the mail or on another character.
local function holdsRecipe(id)
    for _, source in ipairs(PF.Data.sources[id] or {}) do
        if source[1] == "item" then
            local p = Bags.PhysicalAmounts(source[2])
            if p.bags + p.bank + p.others + p.remote > 0 then return PF.Data.patterns[source[2]].skill or 0, source[2] end
        end
    end
end

-- The easiest way to a recipe that no open trainer or merchant teaches: a quest, a drop, a vendor that wants reputation.
local function hardWay(id)
    local best
    for _, source in ipairs((Sources.Of(id, Character.Side()))) do
        local locked = source.event or source.spell and not Character.Knows(source.spell)
        if not locked and (not best or Sources.Rank(source.kind) < Sources.Rank(best.kind)) then best = source end
    end
    if not best or best.kind == "unused" then return end
    local sold = best.kind == "vendor" or best.kind == "trainer"
    local price = sold and best.price or best.item and Prices.Auction(best.item) or 0
    return price, best.skill or 0, false, REMOTE_VENDOR_TRIP, sold and "standing" or best.kind
end

-- A recipe the plan may use: known, held as an item, or taught by a trainer or a permanent non-holiday merchant that the
-- character can use now (reputation, specialization, class and NPC faction). Returns price, required skill, special-currency
-- flag, virtual travel cost (used only for scoring, never added to displayed gold) and the way when it is not a plain
-- purchase: "owned", or for a recipe the guide names also "standing" and the other kinds of Sources.
local function learn(id, isNamed)
    if TradeSkill.Knows(id) then return 0, 0, false, 0 end
    local skill = holdsRecipe(id)
    if skill then return 0, skill, false, 0, "owned" end
    local playerClass = select(2, UnitClass("player"))
    local price, at, special, travel
    for _, source in ipairs(teachersOf(id, Character.Side())) do
        local kind = source.kind
        local classOk = source.item ~= THISTLE_TEA_RECIPE or playerClass == "ROGUE"
        if (isNamed or not source.limited) and classOk and not Sources.Missing(source, WHO) then
            local currency = source.cost ~= nil
            local trip = kind == "vendor" and (CAPITALS[source.place] and CITY_VENDOR_TRIP or REMOTE_VENDOR_TRIP) or 0
            local costScore = (source.price or 0) + trip
            local bestScore = price and (price + (travel or 0)) or nil
            local better = not price or special and not currency or special == currency and costScore < bestScore
            if better then price, at, special, travel = source.price or 0, source.skill or 0, currency, trip end
        end
    end
    if not price and isNamed then return hardWay(id) end
    return price, at, special, travel
end

local function learnTool(id)
    local price, at, special, travel = learn(id, true)
    if price then return price, at, special, travel end
    return 0, 0, false, 0
end

local function hasTool(cat)
    local info = PF.Data.tools and PF.Data.tools[cat]
    if not info then return true end
    for _, item in ipairs(info[2]) do
        if Bags.CountWithBank(item) > 0 then return true end
    end
    return false
end

local function hasItem(item) return Bags.CountWithBank(item) > 0 end

local function toolSignature()
    local bits = {}
    for cat, info in pairs(PF.Data.tools or {}) do
        if info[1] then table.insert(bits, cat .. ":" .. (hasTool(cat) and 1 or 0)) end
    end
    table.sort(bits)
    return table.concat(bits, ",")
end

-- Units of an item anywhere the player can get them from.
local function owned(item)
    local p = Bags.PhysicalAmounts(item)
    return p.bags + p.bank + p.others + p.remote
end

local lineReagents = {}
local function uniqueReagents(line)
    if not lineReagents[line] then
        local seen, list = {}, {}
        for _, id in ipairs(Recipes.List(line)) do
            for item in Recipes.Reagents(id) do
                if not seen[item] then
                    seen[item] = true
                    table.insert(list, item)
                end
            end
        end
        table.sort(list)
        lineReagents[line] = list
    end
    return lineReagents[line]
end

local stockStampCache = {}
local bagsEpoch = 0
local function stockStamp(line)
    if not Core.Option("planUseStock") then return "" end
    local cached = stockStampCache[line]
    if cached and cached.epoch == bagsEpoch then return cached.value end
    local parts = {}
    for _, item in ipairs(uniqueReagents(line)) do
        local n = Bags.CountWithBank(item)
        if n > 0 then table.insert(parts, item .. "=" .. n) end
    end
    local value = table.concat(parts, ",")
    stockStampCache[line] = { epoch = bagsEpoch, value = value }
    return value
end

-- Recipe items at hand change which recipes the plan may use.
local recipeStamp = {}
local function recipesHeld(line)
    if recipeStamp.line ~= line or recipeStamp.epoch ~= bagsEpoch then
        local ids = {}
        for _, id in ipairs(Recipes.List(line)) do
            if holdsRecipe(id) then table.insert(ids, id) end
        end
        recipeStamp = { line = line, epoch = bagsEpoch, value = table.concat(ids, ",") }
    end
    return recipeStamp.value
end

local function pruneExpiredChoices(line, rank)
    local list = Core.char and Core.char.chosen and Core.char.chosen[line]
    if not list then return end
    local kept = {}
    for _, pin in ipairs(list) do
        if (pin.to or 0) > rank then table.insert(kept, pin) end
    end
    if #kept ~= #list then
        Core.char.chosen[line] = #kept > 0 and kept or nil
    end
end

-- The plan from the current skill of a profession to 450, kept until skill, recipes, tools, prices, stock or exclusions change.
local cache = {}
function Plan.For(line)
    local state = TradeSkill.State(line)
    local from, cap = state and state.rank or 1, state and state.max or 75
    pruneExpiredChoices(line, from)
    local excluded = Core.char.excluded[line] or {}
    local rawMode = Core.Option("planMode") or "cheap"
    local mode = (rawMode == "fish" and line ~= 185) and "cheap" or rawMode
    local useStock = Core.Option("planUseStock") == true
    local playerClass = select(2, UnitClass("player")) or ""
    local known = 0
    for _ in pairs(state and state.known or {}) do known = known + 1 end
    local key = table.concat({
        line, from, cap, known, Character.Side() or "", playerClass, mode,
        useStock and 1 or 0, stockStamp(line), recipesHeld(line), toolSignature(),
        Prices.HasAuctionData() and Prices.BestScanTime() or 0, Plan.stamp or 0,
    }, ":")
    if cache.key ~= key then
        local auction = Prices.HasAuctionData()
        local isFishMode = mode == "fish" and line == 185
        local function isCaughtFish(item)
            return isFishMode and PF.Data.gather and PF.Data.gather[item] and PF.Data.gather[item].fish ~= nil
        end
        local how = {
            mode = mode,
            auction = auction,
            Learn = function(id)
                return learn(id, mode == "wowhead" and Guides.Named(line)[id])
            end,
            LearnTool = learnTool,
            ItemPrice = function(item)
                if isCaughtFish(item) then return 0, false end
                local price, kind = Prices.Item(item, 0, nil, line, true)
                return price, kind == "guess" and auction
            end,
            Sell = isFishMode and function() return 0 end or Prices.MerchantPays,
            Stock = useStock and Bags.CountWithBank or nil,
            Owned = owned,
            HasTool = hasTool,
            HasItem = hasItem,
            excluded = excluded,
            chosen = Core.char.chosen and Core.char.chosen[line] or nil,
            cap = math.max(cap, 75),
        }
        cache.key = key
        cache.plan, cache.context = Levelling.Plan(line, math.max(1, from), TOP, how)
        cache.epoch = bagsEpoch
    elseif cache.epoch ~= bagsEpoch then
        cache.epoch = bagsEpoch
        Alternatives.Fill(cache.context, cache.plan) -- they count what the player owns now
    end
    return cache.plan
end

-- Filters a plan to one rank stage (1..6) when `stage` is given, otherwise returns the whole plan.
function Plan.StageSteps(plan, stage)
    if not stage then return plan end
    if #plan > 0 and not plan[1]._stage then Levelling.AssignStages(plan) end
    local out = {}
    for _, step in ipairs(plan) do
        if step._stage == stage then table.insert(out, step) end
    end
    return out
end

-- Sequential readiness simulation across `plan`: tracks shared raw reagents in bags + bank without double-counting
-- AND carries crafted intermediates and crafted profession tools forward to later steps.
-- Returns `covered` (consecutive step index covered from the start) and `stages` (stats for the 6 rank cards).
function Plan.Coverage(plan)
    if #plan > 0 and not plan[1]._stage then Levelling.AssignStages(plan) end
    local pool, ownedTools, stages = {}, {}, {}
    for r = 1, 6 do
        stages[r] = { steps = 0, readySteps = 0, trainer = false, cost = 0 }
    end
    for cat in pairs(PF.Data.tools or {}) do
        if hasTool(cat) then ownedTools[cat] = true end
    end
    local function avail(item)
        local n = pool[item]
        if n == nil then
            n = Bags.CountWithBank(item)
            pool[item] = n
        end
        return n
    end
    local function markCraftedTool(item)
        if not item or not PF.Data.tools then return end
        for cat, info in pairs(PF.Data.tools) do
            for _, sat in ipairs(info[2]) do
                if sat == item then ownedTools[cat] = true; break end
            end
        end
    end
    local function canMake(id)
        if not TradeSkill.Knows(id) then return false end
        local cats, toolItems = Recipes.Tools(id)
        for _, cat in ipairs(cats) do if not ownedTools[cat] then return false end end
        for _, item in ipairs(toolItems) do if avail(item) < 1 then return false end end
        return true
    end
    -- Does a step with what is at hand, together with its missing intermediates when `making`. All or nothing.
    local function run(step, making)
        local ok, before, made = true, {}, {}
        local function change(item, amount)
            if before[item] == nil then before[item] = avail(item) end
            pool[item] = avail(item) + amount
            ok = ok and pool[item] >= 0
        end
        Forecast.EachCraft(making and step or { recipe = step.recipe, crafts = step.crafts }, function(id, crafts)
            ok = ok and canMake(id)
            if not ok then return end
            for item, count in Recipes.Reagents(id) do change(item, -count * crafts) end
            local product = ok and Forecast.Product(id)
            if product then
                change(product, math.floor(Forecast.Made(id) * crafts))
                table.insert(made, product)
            end
        end)
        if ok then
            for _, item in ipairs(made) do markCraftedTool(item) end
        else
            for item, amount in pairs(before) do pool[item] = amount end
        end
        return ok
    end

    local covered = 0
    for i, step in ipairs(plan) do
        local st = stages[step._stage or 1]
        st.cost = st.cost + (step.cost or 0) + (step.learn or 0) + (step.rank and step.rank.price or 0)
        if step.rank then
            st.trainer = true
            if covered == i - 1 then covered = i end
        elseif step.gap then
            st.steps = st.steps + 1
        elseif step.recipe then
            st.steps = st.steps + 1
            if run(step, false) or run(step, true) then
                st.readySteps = st.readySteps + 1
                if covered == i - 1 then covered = i end
            end
        end
    end
    return covered, stages
end

-- Maps primary reagent itemID -> deduplicated list of alternative primary reagent itemIDs across `steps`.
function Plan.Substitutes(steps)
    local out, seen = {}, {}
    for _, step in ipairs(steps or {}) do
        if step.recipe and step.others and #step.others > 0 then
            local mainSig = Levelling.PrimaryReagent(step.recipe)
            if mainSig then
                local ownRegs = {}
                for item in Recipes.Reagents(step.recipe) do ownRegs[item] = true end
                for _, altId in ipairs(step.others) do
                    local sig = Levelling.PrimaryReagent(altId)
                    if sig and not ownRegs[sig] then
                        out[mainSig] = out[mainSig] or {}
                        seen[mainSig] = seen[mainSig] or {}
                        if not seen[mainSig][sig] then
                            seen[mainSig][sig] = true
                            table.insert(out[mainSig], sig)
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Full checklist of net materials + missing vendor tools for the plan (or one `stage` 1..6 when given).
-- Returns items, readyCount, totalCount where each entry has:
--   { item, need, bags, bank, others, have, missing, take, sold, ready, tool, altItems }
function Plan.Checklist(line, stage)
    local steps = Plan.StageSteps(Plan.For(line), stage)
    local subs = Plan.Substitutes(steps)
    local need = Levelling.Materials(steps)
    local toolNeed = Levelling.MissingTools(steps, hasTool, hasItem)
    for item, count in pairs(toolNeed) do
        need[item] = (need[item] or 0) + count
    end
    local items, readyCount = {}, 0
    for item, count in pairs(need) do
        local p = Bags.PhysicalAmounts(item)
        local shortBags = math.max(0, count - p.bags)
        local take = math.min(p.bank, shortBags)
        local missing = math.max(0, shortBags - take)
        local have = p.bags + p.bank + p.others + p.remote
        local ready = have >= count
        if ready then readyCount = readyCount + 1 end
        table.insert(items, {
            item = item, need = count,
            bags = p.bags, bank = p.bank, others = p.others, remote = p.remote,
            have = have, missing = missing, take = take,
            sold = Bags.Sold(item) ~= nil,
            ready = ready, tool = toolNeed[item] ~= nil,
            altItems = subs[item],
        })
    end
    table.sort(items, function(a, b)
        if a.ready ~= b.ready then return not a.ready end
        if a.missing ~= b.missing then return a.missing > b.missing end
        if a.take ~= b.take then return a.take > b.take end
        if a.need ~= b.need then return a.need > b.need end
        return a.item < b.item
    end)
    return items, readyCount, #items
end

-- Alternative primary materials for one selected step (shown below main materials in PlanPanel).
function Plan.StepAltMaterials(line, step)
    if not step or not step.recipe or not step.others or #step.others == 0 or not step.from or not step.to then
        return {}
    end
    local ownRegs, seen, out = {}, {}, {}
    for item in Recipes.Reagents(step.recipe) do ownRegs[item] = true end
    for _, altId in ipairs(step.others) do
        local sig = Levelling.PrimaryReagent(altId)
        if sig and not ownRegs[sig] and not seen[sig] then
            seen[sig] = true
            local crafts = Plan.AltSummary(line, altId, step.from, step.to)
            local per = 1
            for item, cnt in Recipes.Reagents(altId) do if item == sig then per = cnt; break end end
            local need = crafts * per
            local p = Bags.PhysicalAmounts(sig)
            local shortBags = math.max(0, need - p.bags)
            local take = math.min(p.bank, shortBags)
            local missing = math.max(0, shortBags - take)
            local have = p.bags + p.bank + p.others + p.remote
            table.insert(out, {
                item = sig, need = need,
                bags = p.bags, bank = p.bank, others = p.others, remote = p.remote,
                have = have, missing = missing, take = take,
                sold = Bags.Sold(sig) ~= nil, ready = have >= need,
                isAlt = true, altRecipe = altId, altFrom = step.from, altTo = step.to,
            })
        end
    end
    return out
end

-- Distinct optional substitute materials across a plan/stage not already present in `mainSet` (for ShoppingWindow).
function Plan.PlanAltMaterials(line, stage, mainSet)
    local steps = Plan.StageSteps(Plan.For(line), stage)
    local subs = Plan.Substitutes(steps)
    local seen, out = {}, {}
    for _, list in pairs(subs) do
        for _, sig in ipairs(list) do
            if not (mainSet and mainSet[sig]) and not seen[sig] then
                seen[sig] = true
                local p = Bags.PhysicalAmounts(sig)
                table.insert(out, {
                    item = sig, bags = p.bags, bank = p.bank, others = p.others, remote = p.remote,
                    have = p.bags + p.bank + p.others + p.remote, take = p.bank,
                    sold = Bags.Sold(sig) ~= nil, isAlt = true,
                })
            end
        end
    end
    table.sort(out, function(a, b)
        if a.have ~= b.have then return a.have > b.have end
        return a.item < b.item
    end)
    return out
end

-- missing = { [item] = to buy/farm }, take = { [item] = to withdraw from the bank } for the plan (or `stage` 1..6).
function Plan.Shopping(line, stage)
    local missing, take = {}, {}
    for _, entry in ipairs((Plan.Checklist(line, stage))) do
        if entry.take > 0 then take[entry.item] = entry.take end
        if entry.missing > 0 then missing[entry.item] = entry.missing end
    end
    return missing, take
end

-- Manually pins an alternative recipe for skill range [from, to) on a profession.
-- If removing the pin already selects `recipe` automatically across [from, to), clears the pin
-- instead so clicking back to the default recommendation never leaves a stale manual override.
function Plan.Choose(line, from, to, recipe)
    Core.char.chosen = Core.char.chosen or {}
    local list = Core.char.chosen[line] or {}
    local kept = {}
    for _, pin in ipairs(list) do
        if pin.to <= from or pin.from >= to then table.insert(kept, pin) end
    end
    Core.char.chosen[line] = #kept > 0 and kept or nil
    Plan.stamp = (Plan.stamp or 0) + 1
    local autoMatch = false
    for _, step in ipairs(Plan.For(line)) do
        if step.recipe == recipe and step.from and step.to and step.from <= from and step.to >= to then
            autoMatch = true
            break
        end
    end
    if not autoMatch then
        table.insert(kept, { from = from, to = to, recipe = recipe })
        Core.char.chosen[line] = kept
        Plan.stamp = (Plan.stamp or 0) + 1
    end
    Core.Emit("PLAN_CHANGED")
end

-- Clears manual alternative pin(s) overlapping [from, to), or all pins on `line` when `from` is nil.
function Plan.ClearChoice(line, from, to)
    local list = Core.char.chosen and Core.char.chosen[line]
    if not list then return end
    if not from then
        Core.char.chosen[line] = nil
    else
        local kept = {}
        for _, pin in ipairs(list) do
            if pin.to <= from or pin.from >= to then table.insert(kept, pin) end
        end
        Core.char.chosen[line] = #kept > 0 and kept or nil
    end
    Plan.stamp = (Plan.stamp or 0) + 1
    Core.Emit("PLAN_CHANGED")
end

function Plan.ChosenCount(line)
    local state = TradeSkill.State(line)
    pruneExpiredChoices(line, state and state.rank or 1)
    local list = Core.char.chosen and Core.char.chosen[line]
    return list and #list or 0
end

-- Crafts and per-place owned crafts ({ bags, bank, others, near }) for skill range [from, to).
function Plan.AltSummary(line, altId, from, to)
    local state = TradeSkill.State(line)
    local bonus = Levelling.Bonus(state and state.max)
    local crafts, last = 0, from
    for s = from, to - 1 do
        local ch = Levelling.Chance(altId, s, bonus)
        if ch > 0 then
            crafts = crafts + 1 / ch
            last = s + 1
        end
    end
    crafts = math.max(1, math.ceil(crafts - 0.001))
    local bagsCan, nearCan, localCan, allCan
    for item, count in Recipes.Reagents(altId) do
        local p = Bags.PhysicalAmounts(item)
        local b = math.floor(p.bags / count)
        local n = math.floor((p.bags + p.bank) / count)
        local l = math.floor((p.bags + p.bank + p.others) / count)
        local a = math.floor((p.bags + p.bank + p.others + p.remote) / count)
        bagsCan = bagsCan and math.min(bagsCan, b) or b
        nearCan = nearCan and math.min(nearCan, n) or n
        localCan = localCan and math.min(localCan, l) or l
        allCan = allCan and math.min(allCan, a) or a
    end
    local bagsN, nearN, localN, allN = bagsCan or 0, nearCan or 0, localCan or 0, allCan or 0
    local stock = {
        bags = bagsN,
        bank = math.max(0, nearN - bagsN),
        others = math.max(0, localN - nearN),
        remote = math.max(0, allN - localN),
        near = nearN,
    }
    return crafts, stock, last
end

-- Excluded recipes are left out of the plan of their profession.
function Plan.Exclude(line, recipe)
    Core.char.excluded[line] = Core.char.excluded[line] or {}
    Core.char.excluded[line][recipe] = true
    Plan.stamp = (Plan.stamp or 0) + 1
    Core.Emit("PLAN_CHANGED")
end

function Plan.ExcludedCount(line)
    local n = 0
    for _ in pairs(Core.char.excluded[line] or {}) do n = n + 1 end
    return n
end

-- Returns one recipe to the plan, or all of them without a recipe.
function Plan.Restore(line, recipe)
    local excluded = Core.char.excluded[line]
    if recipe and excluded then excluded[recipe] = nil end
    if not recipe or excluded and next(excluded) == nil then Core.char.excluded[line] = nil end
    Plan.stamp = (Plan.stamp or 0) + 1
    Core.Emit("PLAN_CHANGED")
end

-- Prices of another addon or character specializations may arrive later than ours.
function Plan.Forget()
    bagsEpoch = bagsEpoch + 1
    Plan.stamp = (Plan.stamp or 0) + 1
end
Core.On("READY", Plan.Forget)
Core.On("OPTION_CHANGED", Plan.Forget)
Core.On("CHARACTER_CHANGED", Plan.Forget)
Core.On("PRICES_CHANGED", Plan.Forget)
Core.On("BAGS_CHANGED", function() bagsEpoch = bagsEpoch + 1 end)
Core.On("STORAGE_CHANGED", function() bagsEpoch = bagsEpoch + 1 end)
