local _, PF = ...
local Sources = PF.Engine.Sources
local TradeSkill, Character, Prices, Bags = PF.Game.TradeSkill, PF.Game.Character, PF.Game.Prices, PF.Game.Bags
-- How the character can get a recipe: known, held as an item, taught, sold, or only through a quest, a drop or reputation.
PF.Game.Learning = {}
local Learning = PF.Game.Learning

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
function Learning.Held(id)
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
-- purchase: "owned", "limited" (a merchant with one or two of them), "auction", "standing" or another kind of Sources.
-- isNamed: the guide names the recipe, so the way it is usually got comes before the auction house.
local function teach(id, withLimited)
    local playerClass = select(2, UnitClass("player"))
    local price, at, special, travel
    for _, source in ipairs(teachersOf(id, Character.Side())) do
        local kind = source.kind
        local classOk = source.item ~= THISTLE_TEA_RECIPE or playerClass == "ROGUE"
        if (withLimited or not source.limited) and classOk and not Sources.Missing(source, WHO) then
            local currency = source.cost ~= nil
            local trip = kind == "vendor" and (CAPITALS[source.place] and CITY_VENDOR_TRIP or REMOTE_VENDOR_TRIP) or 0
            local costScore = (source.price or 0) + trip
            local bestScore = price and (price + (travel or 0)) or nil
            local better = not price or special and not currency or special == currency and costScore < bestScore
            if better then price, at, special, travel = source.price or 0, source.skill or 0, currency, trip end
        end
    end
    return price, at, special, travel
end

-- The recipe item at the auction house: only one that can be traded and that this character can use.
local function auctioned(id)
    for _, source in ipairs((Sources.Of(id, Character.Side()))) do
        local pattern = source.item and PF.Data.patterns[source.item]
        local price = pattern and not pattern.bound and not Sources.Missing(source, WHO) and Prices.Auction(source.item)
        if price then return price, source.skill or 0, false, 0, "auction" end
    end
end

function Learning.Way(id, isNamed)
    if TradeSkill.Knows(id) then return 0, 0, false, 0 end
    local skill = Learning.Held(id)
    if skill then return 0, skill, false, 0, "owned" end
    local price, at, special, travel = teach(id, isNamed)
    if price then return price, at, special, travel end
    if isNamed then return hardWay(id) end
    price, at, special, travel = teach(id, true)
    if price then return price, at, special, travel, "limited" end
    price, at, special, travel = auctioned(id)
    if price then return price, at, special, travel, "auction" end
    return hardWay(id)
end

function Learning.Tool(id)
    local price, at, special, travel = Learning.Way(id, true)
    if price then return price, at, special, travel end
    return 0, 0, false, 0
end
