local _, PF = ...
local Core, Craftable, TradeSkill = PF.Core, PF.Engine.Craftable, PF.Game.TradeSkill
PF.Game.Bags = {}
local Bags = PF.Game.Bags

function Bags.Count(item) return GetItemCount(item) end
function Bags.CountWithBank(item) return GetItemCount(item, true) end

-- How many times a recipe can be made from the bags, and from the bags and the bank.
function Bags.Craftable(recipe)
    return Craftable.Direct(recipe, Bags.Count), Craftable.Direct(recipe, Bags.CountWithBank)
end

-- The same with the bank, crafting missing reagents by the character's own recipes.
function Bags.CraftableDeep(recipe)
    return Craftable.Deep(recipe, Bags.CountWithBank, TradeSkill.Knows)
end

local function changed()
    Core.Debounce("bags", 0.2, function() Core.Emit("BAGS_CHANGED") end)
end
Core.OnEvent("BAG_UPDATE", changed)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", changed)
