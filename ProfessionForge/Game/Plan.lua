local _, PF = ...
local Core, Levelling, Sources = PF.Core, PF.Engine.Levelling, PF.Engine.Sources
local TradeSkill, Character, Prices = PF.Game.TradeSkill, PF.Game.Character, PF.Game.Prices
PF.Game.Plan = {}
local Plan = PF.Game.Plan

local TOP = 450

-- A recipe the plan may use: known, or taught by a trainer or a permanent non-holiday merchant without reputation,
-- specialization mismatch or hostile NPC faction. Returns the price, the skill from which it can be learned and
-- true when it costs a special currency.
local function learn(id)
    if TradeSkill.Knows(id) then return 0, 0 end
    local price, at, special
    for _, source in ipairs((Sources.Of(id, Character.Side()))) do
        local kind = source.kind
        local allowed = not source.event
            and (not source.spell or Character.Knows(source.spell))
            and (not source.npcFaction or Character.Standing(source.npcFaction) >= 3)
        local sure = allowed and (kind == "auto" or kind == "trainer" or kind == "vendor" and not source.limited and not source.faction)
        local currency = source.cost ~= nil
        -- money before a special currency, then the lower price
        local better = not price or special and not currency or special == currency and (source.price or 0) < price
        if sure and better then price, at, special = source.price or 0, source.skill or 0, currency end
    end
    return price, at, special
end

local function costOf(id)
    local cost, guessed = Prices.Craft(id)
    return cost, guessed and Prices.HasAuctionData()
end

-- The plan from the current skill of a profession to 450, kept until the skill, the recipes or the exclusions change.
local cache = {}
function Plan.For(line)
    local state = TradeSkill.State(line)
    local from, cap = state and state.rank or 1, state and state.max or 75
    local excluded = Core.char.excluded[line] or {}
    local known = 0 -- the trade is read again after every craft; only a new recipe changes the plan
    for _ in pairs(state and state.known or {}) do known = known + 1 end
    local key = table.concat({ line, from, cap, known, Character.Side() or "", Plan.stamp or 0 }, ":")
    if cache.key ~= key then
        cache.key = key
        cache.plan = Levelling.Plan(line, math.max(1, from), TOP, { Learn = learn, Cost = costOf, excluded = excluded, cap = math.max(cap, 75) })
    end
    return cache.plan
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
