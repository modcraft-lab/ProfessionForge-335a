local _, PF = ...
local Core, Craftable, Queue = PF.Core, PF.Engine.Craftable, PF.Engine.Queue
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

-- Cached stock left free after every entry in the queue reserves its shared reagents (Skillet-style).
local snap
local function free()
    if not snap then
        local queue = Core.char and Core.char.queue or {}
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

-- Units of an item currently reserved by entries in the crafting queue.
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

-- Where an item is available after subtracting reagents reserved by the queue.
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

-- How many times a recipe can be made from the free stock in bags, and how many more every further place adds.
-- vendor: more when the rest is bought from merchants, math.huge when they sell everything.
-- craft: more when missing reagents are crafted first by the character's own recipes.
local function more(than, before) return than == before and 0 or than - before end -- endless minus endless is not a number
function Bags.Sources(recipe)
    local s = free()
    local now = Craftable.Direct(recipe, s.bags)
    local bank = Craftable.Direct(recipe, s.bank)
    local localAll = Craftable.Direct(recipe, s.localAll)
    local all = Craftable.Direct(recipe, s.all)
    local bought = Craftable.Direct(recipe, s.merchants)
    local deep = Core.Option("craftReagents") and Craftable.Deep(recipe, s.merchants, TradeSkill.Knows) or bought
    local physical = now == 0 and next(s.reserved) and Craftable.Direct(recipe, Bags.Count) or now
    return {
        bags = now, bank = bank - now, others = localAll - bank, remote = all - localAll,
        vendor = more(bought, all), craft = more(deep, bought), total = deep,
        reserved = now == 0 and physical > 0 or false,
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
