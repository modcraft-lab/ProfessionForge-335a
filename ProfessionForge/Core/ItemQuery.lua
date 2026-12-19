local _, PF = ...
local Core = PF.Core

-- The full item tooltip needs the item in the client cache. Asking the server for uncached items in bulk
-- makes Warmane disconnect the client, so an unknown item gets only its name.
function Core.ShowItemTooltip(owner, item, name)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if GetItemInfo(item) then
        GameTooltip:SetHyperlink("item:" .. item)
    else
        GameTooltip:SetText(name)
    end
    GameTooltip:Show()
end

-- Recipe tooltips come from the client's own spell table and never reach the server.
function Core.ShowRecipeTooltip(owner, recipe)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("enchant:" .. recipe)
    GameTooltip:Show()
end
