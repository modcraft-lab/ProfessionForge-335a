local _, PF = ...
local Core = PF.Core

-- Warmane disconnects clients that query uncached items in bulk. Only one item is queried at a time,
-- with at least 0.35 s between queries (the same limit as DungeonJourney), and each ID is tried once per session.
local INTERVAL = 0.35
local probe
local lastQuery, pending, queued = 0, nil, false
local tried = {}

local function runQuery()
    queued = false
    local item = pending
    pending = nil
    if not item or GetItemInfo(item) or tried[item] then return end
    tried[item], lastQuery = true, GetTime()
    if not probe then probe = CreateFrame("GameTooltip", "ProfessionForgeItemProbe", nil, "GameTooltipTemplate") end
    probe:SetOwner(UIParent, "ANCHOR_NONE")
    probe:SetHyperlink("item:" .. item)
    Core.After(0.5, function()
        if GetItemInfo(item) then Core.Emit("ITEM_CACHED", item) end
    end)
end

function Core.QueryItem(item)
    if not item or GetItemInfo(item) or tried[item] then return end
    pending = item
    if queued then return end
    queued = true
    local wait = math.max(0.05, lastQuery + INTERVAL - GetTime())
    Core.After(wait, runQuery)
end

-- The full item tooltip needs the item in the client cache. An uncached item shows its bundled name
-- immediately and queues one throttled query so the full tooltip arrives on the next hover.
function Core.ShowItemTooltip(owner, item, name)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if GetItemInfo(item) then
        GameTooltip:SetHyperlink("item:" .. item)
    else
        GameTooltip:SetText(name)
        Core.QueryItem(item)
    end
    GameTooltip:Show()
end

-- Recipe tooltips come from the client's own spell table and never reach the server.
function Core.ShowRecipeTooltip(owner, recipe)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("enchant:" .. recipe)
    GameTooltip:Show()
end
