local _, PF = ...
local Core, Craftable, TradeSkill, Storage = PF.Core, PF.Engine.Craftable, PF.Game.TradeSkill, PF.Game.Storage
PF.Game.Bags = {}
local Bags = PF.Game.Bags

function Bags.Count(item) return GetItemCount(item) end
function Bags.CountWithBank(item) return GetItemCount(item, true) end

-- The places the player wants to count, each including the ones before it.
local function withBank(item) return GetItemCount(item, Core.Option("bankCounts")) end
local function everywhere(item) return withBank(item) + Storage.Elsewhere(item) end

-- Where an item is: in the bags, in the bank, in the mail or with other characters.
function Bags.Amounts(item)
    local bags = Bags.Count(item)
    return { bags = bags, bank = withBank(item) - bags, others = Storage.Elsewhere(item) }
end

-- How many times a recipe can be made from the bags now, and how many more every further place adds.
-- craft: more when missing reagents are crafted first by the character's own recipes.
function Bags.Sources(recipe)
    local now, bank, all = Craftable.Direct(recipe, Bags.Count), Craftable.Direct(recipe, withBank), Craftable.Direct(recipe, everywhere)
    local deep = Core.Option("craftReagents") and Craftable.Deep(recipe, everywhere, TradeSkill.Knows) or all
    return { bags = now, bank = bank - now, others = all - bank, craft = deep - all, total = deep }
end

local function changed()
    Core.Debounce("bags", 0.2, function() Core.Emit("BAGS_CHANGED") end)
end
Core.OnEvent("BAG_UPDATE", changed)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", changed)
