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

-- The plan from the current skill of a profession to 450, kept until the skill, the recipes, the tools or the exclusions change.
local cache = {}
function Plan.For(line)
    local state = TradeSkill.State(line)
    local from, cap = state and state.rank or 1, state and state.max or 75
    local excluded = Core.char.excluded[line] or {}
    local known = 0 -- the trade is read again after every craft; only a new recipe changes the plan
    for _ in pairs(state and state.known or {}) do known = known + 1 end
    local key = table.concat({ line, from, cap, known, Character.Side() or "", toolSignature(), Plan.stamp or 0 }, ":")
    if cache.key ~= key then
        local auction = Prices.HasAuctionData()
        local how = {
            Learn = learn,
            LearnTool = learnTool,
            Cost = function(id)
                local cost, guessed = Prices.Craft(id)
                return cost, guessed and auction
            end,
            ItemPrice = function(item)
                local price, kind = Prices.Item(item, 0, nil, line)
                return price, kind == "guess" and auction
            end,
            Sell = Prices.MerchantPays,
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

-- missing = { [item] = to buy/farm }, take = { [item] = to withdraw from the bank } for the whole plan to 450.
-- Includes net raw materials (after deducting plan-crafted intermediates) plus missing vendor tools.
function Plan.Shopping(line)
    local plan = Plan.For(line)
    local need = Levelling.Materials(plan)
    for item, count in pairs(Levelling.MissingTools(plan, hasTool, hasItem)) do
        need[item] = (need[item] or 0) + count
    end
    local missing, take = {}, {}
    for item, count in pairs(need) do
        local have = Bags.PhysicalAmounts(item)
        local short = count - have.bags
        if short > 0 then
            local fromBank = math.min(have.bank, short)
            if fromBank > 0 then take[item] = fromBank end
            local buy = short - fromBank
            if buy > 0 then missing[item] = buy end
        end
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

function Plan.Restore(line)
    Core.char.excluded[line] = nil
    Plan.stamp = (Plan.stamp or 0) + 1
    Core.Emit("PLAN_CHANGED")
end

-- Prices of another addon or character specializations may arrive later than ours.
function Plan.Forget() Plan.stamp = (Plan.stamp or 0) + 1 end
Core.On("READY", Plan.Forget)
Core.On("OPTION_CHANGED", Plan.Forget)
Core.On("CHARACTER_CHANGED", Plan.Forget)
