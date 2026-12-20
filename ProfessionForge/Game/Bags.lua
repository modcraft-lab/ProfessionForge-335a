local _, PF = ...
local Core, Craftable, TradeSkill, Storage = PF.Core, PF.Engine.Craftable, PF.Game.TradeSkill, PF.Game.Storage
PF.Game.Bags = {}
local Bags = PF.Game.Bags

function Bags.Count(item) return GetItemCount(item) end
function Bags.CountWithBank(item) return GetItemCount(item, true) end

-- The places the player wants to count, each including the ones before it.
local function withBank(item) return GetItemCount(item, Core.Option("bankCounts")) end
local function everywhere(item) return withBank(item) + Storage.Elsewhere(item) end

-- { price in copper, items for that price } of a reagent that merchants always have, otherwise nil.
function Bags.Sold(item)
    local goods = PF.Data.goods[item]
    if goods and (not goods[3] or goods[3] == UnitFactionGroup("player")) then return goods end
end
local function withMerchants(item)
    return Core.Option("merchantCounts") and Bags.Sold(item) and math.huge or everywhere(item)
end

-- Where an item is: in the bags, in the bank, in the mail or with other characters.
function Bags.Amounts(item)
    local bags = Bags.Count(item)
    return { bags = bags, bank = withBank(item) - bags, others = Storage.Elsewhere(item) }
end

-- How many times a recipe can be made from the bags now, and how many more every further place adds.
-- vendor: more when the rest is bought from merchants, math.huge when they sell everything.
-- craft: more when missing reagents are crafted first by the character's own recipes.
local function more(than, before) return than == before and 0 or than - before end -- endless minus endless is not a number
function Bags.Sources(recipe)
    local now, bank, all = Craftable.Direct(recipe, Bags.Count), Craftable.Direct(recipe, withBank), Craftable.Direct(recipe, everywhere)
    local bought = Craftable.Direct(recipe, withMerchants)
    local deep = Core.Option("craftReagents") and Craftable.Deep(recipe, withMerchants, TradeSkill.Knows) or bought
    return { bags = now, bank = bank - now, others = all - bank, vendor = more(bought, all), craft = more(deep, bought), total = deep }
end

local function changed()
    Core.Debounce("bags", 0.2, function() Core.Emit("BAGS_CHANGED") end)
end
Core.OnEvent("BAG_UPDATE", changed)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", changed)
