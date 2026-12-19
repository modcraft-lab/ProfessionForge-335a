local _, PF = ...
local Core = PF.Core
PF.Game.Bags = {}

function PF.Game.Bags.CountWithBank(item) return GetItemCount(item, true) end

Core.OnEvent("BAG_UPDATE", function()
    Core.Debounce("bags", 0.2, function() Core.Emit("BAGS_CHANGED") end)
end)
