local _, PF = ...
local Core = PF.Core
PF.Game.Shopping = {}
local Shopping = PF.Game.Shopping

local MAX_PURCHASES = 30 -- per click; the rest stays in the list for the next one
local PAUSE = 1.5        -- the bags need a moment to change; a second click in between would buy everything twice

local place -- "merchant", "bank", "auction", "mail", "guildbank" or nil
local busyUntil = 0

function Shopping.Place() return place end
function Shopping.IsBusy() return GetTime() < busyUntil end

local function pause()
    busyUntil = GetTime() + PAUSE
    Core.Emit("SHOPPING_CHANGED")
    Core.After(PAUSE, function() Core.Emit("SHOPPING_CHANGED") end)
end

-- What this merchant sells of the missing items, for money only:
--   { [item] = { index, bundle = items per purchase, purchases, count, cost } }, total cost
function Shopping.Offers(missing)
    local offers, total = {}, 0
    for i = 1, place == "merchant" and GetMerchantNumItems() or 0 do
        local link = GetMerchantItemLink(i)
        local item = link and tonumber(link:match("item:(%d+)"))
        local _, _, price, bundle, available, usable, otherCurrency = GetMerchantItemInfo(i)
        if item and missing[item] and not offers[item] and usable and not otherCurrency and available ~= 0 then
            local purchases = math.ceil(missing[item] / bundle)
            if available > 0 then purchases = math.min(purchases, available) end
            offers[item] = { index = i, bundle = bundle, purchases = purchases, count = purchases * bundle, cost = purchases * price }
            total = total + offers[item].cost
        end
    end
    return offers, total
end

function Shopping.CanPay(cost) return GetMoney() >= cost end

function Shopping.Buy(missing)
    if Shopping.IsBusy() then return end
    local offers = Shopping.Offers(missing)
    if not next(offers) then return end
    local left, budget, bought = MAX_PURCHASES, GetMoney(), 0
    for _, offer in pairs(offers) do
        local unitCost = offer.purchases > 0 and (offer.cost / offer.purchases) or 0
        local affordable = unitCost > 0 and math.min(offer.purchases, math.floor(budget / unitCost)) or offer.purchases
        local stack = offer.bundle == 1 and math.max(1, GetMerchantItemMaxStack(offer.index)) or 1
        local purchases = affordable
        while purchases > 0 and left > 0 do
            local count = math.min(purchases, stack)
            if offer.bundle == 1 then BuyMerchantItem(offer.index, count) else BuyMerchantItem(offer.index) end
            purchases, left, bought = purchases - count, left - 1, bought + count
            budget = budget - count * unitCost
        end
    end
    if bought > 0 then pause() end
end

-- Finds a place in the bags: first a started stack with enough room, then an empty slot in a matching profession bag,
-- then an empty slot of an ordinary bag.
local function roomFor(item, count, used)
    local itemFamily = GetItemFamily(item) or 0
    local emptySpecial, emptyPlain
    for bag = 0, NUM_BAG_SLOTS do
        local _, family = GetContainerNumFreeSlots(bag)
        local special = family and family ~= 0 and itemFamily > 0 and bit.band(family, itemFamily) ~= 0
        for slot = 1, GetContainerNumSlots(bag) do
            local key = bag * 100 + slot
            local texture, have, locked = GetContainerItemInfo(bag, slot)
            if not used[key] then
                if not texture then
                    if special then
                        emptySpecial = emptySpecial or { bag, slot, key }
                    elseif family == 0 then
                        emptyPlain = emptyPlain or { bag, slot, key }
                    end
                elseif not locked and GetContainerItemID(bag, slot) == item then
                    local stack = select(8, GetItemInfo(item)) or 1
                    if have + count <= stack then return bag, slot, key end
                end
            end
        end
    end
    local empty = emptySpecial or emptyPlain
    if empty then return unpack(empty) end
end

-- take = { [item] = amount }. Takes exact amounts, so no extra items come along.
function Shopping.Take(take)
    if place ~= "bank" or Shopping.IsBusy() or CursorHasItem() then return end
    local left, used = {}, {}
    for item, count in pairs(take) do left[item] = count end
    local banks = { BANK_CONTAINER }
    for bag = NUM_BAG_SLOTS + 1, NUM_BAG_SLOTS + NUM_BANKBAGSLOTS do table.insert(banks, bag) end
    for _, bank in ipairs(banks) do
        for slot = 1, GetContainerNumSlots(bank) do
            if CursorHasItem() then break end
            local item = GetContainerItemID(bank, slot)
            local _, have, locked = GetContainerItemInfo(bank, slot)
            if item and (left[item] or 0) > 0 and not locked then
                local count = math.min(have, left[item])
                local bag, bagSlot, key = roomFor(item, count, used)
                if bag then
                    if count < have then SplitContainerItem(bank, slot, count) else PickupContainerItem(bank, slot) end
                    PickupContainerItem(bag, bagSlot)
                    used[key], left[item] = true, left[item] - count
                end
            end
        end
        if CursorHasItem() then break end
    end
    pause()
end

-- name: as the server knows the item.
-- Puts a name into the search field of the auction house; false when the field is not on the screen.
function Shopping.FillSearch(name)
    if place ~= "auction" or not AuctionFrameBrowse or not AuctionFrameBrowse:IsVisible() then return false end
    BrowseName:SetText(name)
    return true
end

function Shopping.Search(name)
    if Shopping.FillSearch(name) then AuctionFrameBrowse_Search() end
end

local function moved(to, from)
    if from and place ~= from then return end -- a late "closed" of the previous place
    place = to
    Core.Emit("PLACE_CHANGED", place)
end
Core.OnEvent("MERCHANT_SHOW", function() moved("merchant") end)
Core.OnEvent("MERCHANT_CLOSED", function() moved(nil, "merchant") end)
Core.OnEvent("MERCHANT_UPDATE", function() Core.Emit("SHOPPING_CHANGED") end)
Core.OnEvent("BANKFRAME_OPENED", function() moved("bank") end)
Core.OnEvent("BANKFRAME_CLOSED", function() moved(nil, "bank") end)
Core.OnEvent("AUCTION_HOUSE_SHOW", function() moved("auction") end)
Core.OnEvent("AUCTION_HOUSE_CLOSED", function() moved(nil, "auction") end)
Core.OnEvent("MAIL_SHOW", function() moved("mail") end)
Core.OnEvent("MAIL_CLOSED", function() moved(nil, "mail") end)
Core.OnEvent("GUILDBANKFRAME_OPENED", function() moved("guildbank") end)
Core.OnEvent("GUILDBANKFRAME_CLOSED", function() moved(nil, "guildbank") end)

-- Purchases and bank withdrawals without a click, only when the player has switched them on.
Core.On("PLACE_CHANGED", function(now)
    local automatic = now == "merchant" and Core.Option("autoBuy") or now == "bank" and Core.Option("autoTake")
    if not automatic then return end
    Core.After(0.5, function() -- the goods arrive a moment after the window
        if place ~= now then return end
        local _, missing, take = PF.Game.Queue.Plan()
        if now == "merchant" then Shopping.Buy(missing) elseif next(take) then Shopping.Take(take) end
    end)
end)
