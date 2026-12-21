local _, PF = ...
local Core, Levelling, Sources = PF.Core, PF.Engine.Levelling, PF.Engine.Sources
local TradeSkill, Character, Prices, Bags = PF.Game.TradeSkill, PF.Game.Character, PF.Game.Prices, PF.Game.Bags
PF.Game.Plan = {}
local Plan = PF.Game.Plan

local TOP = 450

-- A recipe the plan may use: known, or taught by a trainer or a permanent non-holiday merchant without reputation,
-- specialization mismatch or hostile NPC faction. Returns the price, the skill from which it can be learned and
-- true when it costs a special currency.
local function learn(id, allowLimited)
    if TradeSkill.Knows(id) then return 0, 0 end
    local price, at, special
    for _, source in ipairs((Sources.Of(id, Character.Side()))) do
        local kind = source.kind
        local allowed = not source.event
            and (not source.spell or Character.Knows(source.spell))
            and (not source.npcFaction or Character.Standing(source.npcFaction) >= 3)
        local sure = allowed and (kind == "auto" or kind == "trainer"
            or kind == "vendor" and (allowLimited or not source.limited) and not source.faction)
        local currency = source.cost ~= nil
        -- money before a special currency, then the lower price
        local better = not price or special and not currency or special == currency and (source.price or 0) < price
        if sure and better then price, at, special = source.price or 0, source.skill or 0, currency end
    end
    return price, at, special
end

local function learnTool(id)
    local price, at, special = learn(id, true)
    if price then return price, at, special end
    return 0, 0, false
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

local function stockStamp(line)
    if not Core.Option("planUseStock") then return "" end
    local sum = 0
    for _, id in ipairs(PF.Engine.Recipes.List(line)) do
        for item in PF.Engine.Recipes.Reagents(id) do
            local n = Bags.CountWithBank(item)
            if n > 0 then sum = sum + (item % 997) * n end
        end
    end
    return tostring(sum)
end

-- The plan from the current skill of a profession to 450, kept until the skill, the recipes, the tools, mode or exclusions change.
local cache = {}
function Plan.For(line)
    local state = TradeSkill.State(line)
    local from, cap = state and state.rank or 1, state and state.max or 75
    local excluded = Core.char.excluded[line] or {}
    local mode = Core.Option("planMode") or "cheap"
    local useStock = Core.Option("planUseStock") == true
    local known = 0 -- the trade is read again after every craft; only a new recipe changes the plan
    for _ in pairs(state and state.known or {}) do known = known + 1 end
    local key = table.concat({ line, from, cap, known, Character.Side() or "", mode, useStock and 1 or 0, stockStamp(line), toolSignature(), Plan.stamp or 0 }, ":")
    if cache.key ~= key then
        local fast = mode == "fast"
        local auction = not fast and Prices.HasAuctionData()
        local how = {
            mode = mode,
            auction = auction,
            Learn = learn,
            LearnTool = learnTool,
            Cost = function(id)
                if fast then return Prices.BaseCraft(id) end
                local cost, guessed = Prices.Craft(id)
                return cost, guessed and auction
            end,
            ItemPrice = function(item)
                if fast then return Prices.BaseItem(item, 0, nil, line) end
                local price, kind = Prices.Item(item, 0, nil, line)
                return price, kind == "guess" and auction
            end,
            Sell = Prices.MerchantPays,
            Stock = useStock and Bags.CountWithBank or nil,
            HasTool = hasTool,
            HasItem = hasItem,
            excluded = excluded,
            cap = math.max(cap, 75),
        }
        cache.key = key
        cache.plan = Levelling.Plan(line, math.max(1, from), TOP, how)
    end
    return cache.plan
end

-- Full checklist of net materials + missing vendor tools for the plan to 450 (including ready items).
-- Returns items, readyCount, totalCount where each entry has:
--   { item, need, bags, bank, others, have, missing, take, sold, ready, tool }
function Plan.Checklist(line)
    local plan = Plan.For(line)
    local need = Levelling.Materials(plan)
    local toolNeed = Levelling.MissingTools(plan, hasTool, hasItem)
    for item, count in pairs(toolNeed) do
        need[item] = (need[item] or 0) + count
    end
    local items, readyCount = {}, 0
    for item, count in pairs(need) do
        local p = Bags.PhysicalAmounts(item)
        local shortBags = math.max(0, count - p.bags)
        local take = math.min(p.bank, shortBags)
        local missing = math.max(0, shortBags - take)
        local have = p.bags + p.bank + p.others
        local ready = have >= count
        if ready then readyCount = readyCount + 1 end
        table.insert(items, {
            item = item, need = count,
            bags = p.bags, bank = p.bank, others = p.others,
            have = have, missing = missing, take = take,
            sold = Bags.Sold(item) ~= nil,
            ready = ready, tool = toolNeed[item] ~= nil,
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

-- True when the character already owns enough reagents (bags + bank) for one step of the plan.
function Plan.StepReady(step)
    if not step or not step.recipe then return false end
    for item, count in PF.Engine.Recipes.Reagents(step.recipe) do
        if Bags.CountWithBank(item) < count * (step.crafts or 1) then return false end
    end
    return true
end

-- missing = { [item] = to buy/farm }, take = { [item] = to withdraw from the bank } for the whole plan to 450.
-- Includes net raw materials (after deducting plan-crafted intermediates) plus missing vendor tools.
function Plan.Shopping(line)
    local missing, take = {}, {}
    for _, entry in ipairs((Plan.Checklist(line))) do
        if entry.take > 0 then take[entry.item] = entry.take end
        if entry.missing > 0 then missing[entry.item] = entry.missing end
    end
    return missing, take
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
function Plan.Forget() Plan.stamp = (Plan.stamp or 0) + 1 end
Core.On("READY", Plan.Forget)
Core.On("OPTION_CHANGED", Plan.Forget)
Core.On("CHARACTER_CHANGED", Plan.Forget)
