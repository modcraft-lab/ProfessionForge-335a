local _, PF = ...
local Core, Recipes, Craftable, Queue = PF.Core, PF.Engine.Recipes, PF.Engine.Craftable, PF.Engine.Queue
local Gather = PF.Engine.Gather
local TradeSkill, Storage = PF.Game.TradeSkill, PF.Game.Storage
PF.Game.Bags = {}
local Bags = PF.Game.Bags

local function nobody() return false end

-- Physical amounts, before queue reservations (used by Queue.Plan itself and by Storage).
function Bags.Count(item) return GetItemCount(item) end
function Bags.CountWithBank(item) return GetItemCount(item, true) end

-- The places the player wants to count, each including the ones before it (physical counts).
local function withBank(item) return GetItemCount(item, Core.Option("bankCounts")) end
local function withLocal(item) return withBank(item) + Storage.LocalElsewhere(item) end
local function everywhere(item) return withLocal(item) + Storage.RemoteElsewhere(item) end

-- { price in copper, items for that price } of a reagent that permanent merchants always have, otherwise nil.
function Bags.Sold(item)
    local goods = PF.Data.goods[item]
    if goods and (not goods[3] or goods[3] == UnitFactionGroup("player")) then return goods end
end

-- What reserves reagents: the rest of a series started by hand, which takes them first, then the queue.
local function claims()
    local queue = Core.char and Core.char.queue or {}
    local batch = PF.Game.Queue.IsCrafting() and PF.Game.Queue.Batch()
    if not batch or not batch.byHand then return queue end
    local out = { { recipe = batch.recipe, left = batch.left } }
    for _, entry in ipairs(queue) do table.insert(out, entry) end
    return out
end

-- Cached stock left free after every claim reserves its shared reagents (Skillet-style).
local snap
local function free()
    if not snap then
        local queue = claims()
        local knows = Core.Option("craftReagents") and TradeSkill.Knows or nobody
        local bags = Queue.Reserve(queue, Bags.Count, knows)
        local bank = Queue.Reserve(queue, withBank, knows)
        local localAll = Queue.Reserve(queue, withLocal, knows)
        local all, reserved = Queue.Reserve(queue, everywhere, knows)
        local merchants = function(item)
            return Core.Option("merchantCounts") and Bags.Sold(item) and math.huge or all(item)
        end
        snap = { bags = bags, bank = bank, localAll = localAll, all = all, merchants = merchants, reserved = reserved }
    end
    return snap
end

-- Units of an item currently reserved by entries in the crafting queue and by a series started by hand.
function Bags.Reserved(item) return free().reserved[item] or 0 end

-- Physical amounts, ignoring queue reservations (used for the levelling plan's missing materials).
function Bags.PhysicalAmounts(item)
    local bags = Bags.Count(item)
    return {
        bags = bags,
        bank = withBank(item) - bags,
        others = Storage.LocalElsewhere(item),
        remote = Storage.RemoteElsewhere(item),
    }
end

-- Where an item is available after subtracting the reserved reagents.
function Bags.Amounts(item)
    local s = free()
    local bags, bank, localAll, all = s.bags(item), s.bank(item), s.localAll(item), s.all(item)
    return {
        bags = bags,
        bank = bank - bags,
        others = localAll - bank,
        remote = all - localAll,
        reserved = s.reserved[item] or 0,
    }
end

-- Best character (own first, then highest-skill alt when altsCount is enabled) who has `line` at >= `minSkill`.
-- When `skipOwn` is true (the current character's recipes for `line` are already scanned), skips `own` so an
-- explicitly unlearned recipe on this character is never assumed available.
local function bestProfHolder(line, minSkill, skipOwn)
    local alts = Core.Option("altsCount")
    for _, who in ipairs(Storage.WhoHasProfession(line, minSkill)) do
        if who.own then
            if not skipOwn then return who end
        elseif alts then
            return who
        end
    end
    return nil
end

-- Executable 1-source conversions into `item` outside own learned TradeSkill recipes:
-- bag joins/splits (anyone) + auto/trainer single-reagent conversions an alt (or unopened own profession) can perform.
function Bags.ConversionsFor(item)
    local out, seenSrc = {}, {}
    for _, c in ipairs(Gather.BagConversions(item)) do
        seenSrc[c[1]] = true
        table.insert(out, {
            kind = c[2] > c[3] and "join" or "split",
            src = c[1], need = c[2], made = c[3],
        })
    end
    for _, c in ipairs(Gather.RecipeConversions(item)) do
        if not seenSrc[c.src] and not TradeSkill.Knows(c.recipe) and c.trainer then
            local who = bestProfHolder(c.line, c.skill, TradeSkill.State(c.line) ~= nil)
            if who then
                seenSrc[c.src] = true
                table.insert(out, {
                    kind = "prof", src = c.src, need = c.need, made = c.minMade,
                    recipe = c.recipe, line = c.line, skill = c.skill,
                    who = who.name, whoOwn = who.own,
                })
            end
        end
    end
    return out
end

-- Stock of raw/whole items currently owned across bags, bank, alts and synced accounts that can be converted into `item`.
-- When `physical` is true, ignores queue reservations (for Levelling); otherwise uses free stock (for Craft).
-- Also reports `locked` entries when the player holds convertible items whose required profession/skill nobody has yet.
function Bags.ConvertibleStock(item, physical)
    local entries, locked, seenSrc = {}, {}, {}
    local bagsY, nearY, localY, allY, allMaxY = 0, 0, 0, 0, 0
    local function inspect(entry, isLocked)
        if seenSrc[entry.src] then return end
        local am = physical and Bags.PhysicalAmounts(entry.src) or Bags.Amounts(entry.src)
        local near = am.bags + am.bank
        local loc = near + am.others
        local total = loc + am.remote
        if total <= 0 then return end
        seenSrc[entry.src] = true
        local runs = math.floor(total / entry.need)
        local yield = runs * entry.made
        local maxYield = runs * (entry.maxMade or entry.made)
        entry.haveSrc, entry.yield, entry.maxYield, entry.amounts = total, yield, maxYield, am
        if isLocked then
            if yield > 0 then table.insert(locked, entry) end
            return
        end
        table.insert(entries, entry)
        bagsY = bagsY + math.floor(am.bags / entry.need) * entry.made
        nearY = nearY + math.floor(near / entry.need) * entry.made
        localY = localY + math.floor(loc / entry.need) * entry.made
        allY = allY + yield
        allMaxY = allMaxY + maxYield
    end
    for _, c in ipairs(Gather.BagConversions(item)) do
        inspect({ kind = c[2] > c[3] and "join" or "split", src = c[1], need = c[2], made = c[3], maxMade = c[3] }, false)
    end
    for _, c in ipairs(Gather.RecipeConversions(item)) do
        if TradeSkill.Knows(c.recipe) then
            inspect({
                kind = "own", src = c.src, need = c.need, made = c.minMade, maxMade = c.maxMade,
                recipe = c.recipe, line = c.line, skill = c.skill, whoOwn = true,
            }, false)
        else
            local who = c.trainer and bestProfHolder(c.line, c.skill, TradeSkill.State(c.line) ~= nil) or nil
            if who then
                inspect({
                    kind = "prof", src = c.src, need = c.need, made = c.minMade, maxMade = c.maxMade,
                    recipe = c.recipe, line = c.line, skill = c.skill,
                    who = who.name, whoOwn = who.own,
                }, false)
            elseif c.trainer then
                inspect({
                    kind = "locked", src = c.src, need = c.need, made = c.minMade, maxMade = c.maxMade,
                    recipe = c.recipe, line = c.line, skill = c.skill,
                }, true)
            end
        end
    end
    local KIND_RANK = { join = 1, split = 1, own = 2, prof = 3 }
    table.sort(entries, function(a, b)
        local ar = a.yield > 0 and (KIND_RANK[a.kind] or 4) or 5
        local br = b.yield > 0 and (KIND_RANK[b.kind] or 4) or 5
        if ar ~= br then return ar < br end
        if a.yield ~= b.yield then return a.yield > b.yield end
        return a.src < b.src
    end)
    table.sort(locked, function(a, b)
        if a.yield ~= b.yield then return a.yield > b.yield end
        return a.src < b.src
    end)
    return {
        total = allY, maxTotal = allMaxY, bags = bagsY, near = nearY, localAll = localY,
        entries = entries, locked = locked,
    }
end

-- How many times a recipe can be made from the free stock in bags, and how many more every further place adds.
-- vendor: more when the rest is bought from merchants, math.huge when they sell everything.
-- craft: more when missing reagents are crafted, joined/split in bags, or converted by an accessible profession first.
local function more(than, before) return than == before and 0 or than - before end -- endless minus endless is not a number
function Bags.Sources(recipe)
    local s = free()
    local now = Craftable.Direct(recipe, s.bags)
    local bank = Craftable.Direct(recipe, s.bank)
    local localAll = Craftable.Direct(recipe, s.localAll)
    local all = Craftable.Direct(recipe, s.all)
    local bought = Craftable.Direct(recipe, s.merchants)
    local deep = Core.Option("craftReagents") and Craftable.Deep(recipe, s.merchants, TradeSkill.Knows, Bags.ConversionsFor) or bought
    local physical = now == 0 and next(s.reserved) and Craftable.Direct(recipe, Bags.Count) or now
    return {
        bags = now, bank = bank - now, others = localAll - bank, remote = all - localAll,
        vendor = more(bought, all), craft = more(deep, bought), total = deep,
        reserved = now == 0 and physical > 0 or false,
    }
end

-- How many times a recipe can be made here and now: only the free stock in the bags, with missing reagents crafted first
-- from the same bags, as the queue does. Nothing to fetch from the bank or other characters, nothing to buy.
function Bags.Now(recipe)
    local bags = free().bags
    if Core.Option("craftReagents") then return Craftable.Deep(recipe, bags, TradeSkill.Knows) end
    return Craftable.Direct(recipe, bags)
end

local function orderedPlaces(flags, includeBags, includeVendor)
    local out = {}
    if includeBags and flags.bags then table.insert(out, "bags") end
    if flags.bank then table.insert(out, "bank") end
    if flags.others then table.insert(out, "others") end
    if flags.remote then table.insert(out, "remote") end
    if includeVendor and flags.vendor then table.insert(out, "vendor") end
    return out
end

-- Detailed explanation of what vendor items must be bought, what intermediates or conversions must be done first,
-- and which storage places (Bank / Others / Acc.) hold the remaining or raw materials.
-- Called only for the hovered tooltip and selected recipe card (zero cost in list rendering).
function Bags.Breakdown(recipe)
    local s, sources = free(), Bags.Sources(recipe)
    local buy, vendorFlags, craftRecipes, conversions, craftFlags, rawItems = {}, {}, {}, {}, {}, {}
    local buySeen, craftSeen, convSeen, rawSeen = {}, {}, {}, {}

    if sources.vendor > 0 then
        local bought = Craftable.Direct(recipe, s.merchants)
        for item, need in Recipes.Reagents(recipe) do
            local want = bought == math.huge and need or need * bought
            if Core.Option("merchantCounts") and Bags.Sold(item) then
                if s.all(item) < want and not buySeen[item] then
                    buySeen[item] = true
                    table.insert(buy, item)
                end
            elseif s.bags(item) < want then
                if s.bank(item) > s.bags(item) then vendorFlags.bank = true end
                if s.bank(item) < want and s.localAll(item) > s.bank(item) then vendorFlags.others = true end
                if s.localAll(item) < want and s.all(item) > s.localAll(item) then vendorFlags.remote = true end
            end
        end
        table.sort(buy)
    end

    if sources.craft > 0 then
        local steps = {}
        local target = math.min(sources.total, 999)
        Craftable.Spend(recipe, target, Craftable.Stock(s.merchants), TradeSkill.Knows, steps, nil, Bags.ConversionsFor)
        local produced, rawNeed = {}, {}
        for _, step in ipairs(steps) do
            if step.recipe then
                if not craftSeen[step.recipe] then
                    craftSeen[step.recipe] = true
                    table.insert(craftRecipes, step.recipe)
                end
                local prod = Recipes.Product(step.recipe)
                if prod then produced[prod] = true end
            elseif step.conv then
                local c = step.conv
                local key = c.kind .. ":" .. c.src .. ":" .. step.target
                if not convSeen[key] then
                    convSeen[key] = true
                    table.insert(conversions, {
                        kind = c.kind, src = c.src, target = step.target,
                        need = c.need, made = c.made,
                        recipe = c.recipe, line = c.line, skill = c.skill,
                        who = c.who, whoOwn = c.whoOwn,
                    })
                end
                produced[step.target] = true
            end
        end
        local function addNeed(reag, amount)
            if not produced[reag] then rawNeed[reag] = (rawNeed[reag] or 0) + amount end
        end
        for _, step in ipairs(steps) do
            if step.recipe then
                for reag, need in Recipes.Reagents(step.recipe) do addNeed(reag, need * step.count) end
            elseif step.conv then
                addNeed(step.conv.src, step.conv.need * step.count)
            end
        end
        local extra = math.min(sources.craft, 999)
        for reag, need in Recipes.Reagents(recipe) do addNeed(reag, need * extra) end
        for reag, want in pairs(rawNeed) do
            if not rawSeen[reag] then
                rawSeen[reag] = true
                table.insert(rawItems, reag)
            end
            if s.bags(reag) > 0 then craftFlags.bags = true end
            if s.bags(reag) < want and s.bank(reag) > s.bags(reag) then craftFlags.bank = true end
            if s.bank(reag) < want and s.localAll(reag) > s.bank(reag) then craftFlags.others = true end
            if s.localAll(reag) < want and s.all(reag) > s.localAll(reag) then craftFlags.remote = true end
            if s.all(reag) < want and Core.Option("merchantCounts") and Bags.Sold(reag) then
                craftFlags.vendor = true
                if not buySeen[reag] then
                    buySeen[reag] = true
                    table.insert(buy, reag)
                end
            end
        end
        table.sort(rawItems)
    end

    return {
        buy = buy,
        vendorPlaces = orderedPlaces(vendorFlags, false, false),
        craftRecipes = craftRecipes,
        conversions = conversions,
        craftPlaces = orderedPlaces(craftFlags, false, true),
        rawItems = rawItems,
    }
end

local function invalidate() snap = nil end
local function changed()
    invalidate()
    Core.Debounce("bags", 0.2, function()
        invalidate()
        Core.Emit("BAGS_CHANGED")
    end)
end
Core.OnEvent("BAG_UPDATE", changed)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", changed)
for _, message in ipairs({ "READY", "QUEUE_CHANGED", "STORAGE_CHANGED", "SYNC_CHANGED", "OPTION_CHANGED", "TRADE_CHANGED", "PROFILE_CHANGED" }) do
    Core.On(message, invalidate)
end
