local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Game.Prices = {}
local Prices = PF.Game.Prices

local GUESS = 4 -- without auction data an item is taken to cost this many times what a merchant pays for it
local SELL = 8  -- field of PF.Data.items: what a merchant pays

-- The auction price that another addon has seen, or nil. TradeSkillMaster (AuctionDB) first, then Auctionator.
-- Their prices come from their own scans of the auction house; the option "auctionPrices" turns this off.
-- Their errors stay with them: a broken price addon must not stop this one.
function Prices.Auction(item)
    if not PF.Core.Option("auctionPrices") then return end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.GetItemValue then
        local ok, value = pcall(tsm.GetItemValue, tsm, "item:" .. item, "DBMarket")
        if ok and type(value) == "number" and value > 0 then return value end
    end
    local auctionator = _G["Atr_GetAuctionBuyout"]
    local _, link = GetItemInfo(item)
    if auctionator and link then
        local ok, value = pcall(auctionator, link)
        if ok and type(value) == "number" and value > 0 then return value end
    end
end

function Prices.HasAuctionData()
    return PF.Core.Option("auctionPrices") and (_G["TSMAPI"] ~= nil or _G["Atr_GetAuctionBuyout"] ~= nil)
end

function Prices.MerchantPays(item)
    local data = PF.Data.items[item]
    return data and data[SELL] or 0
end

local function made(id)
    local min, max = Recipes.Made(id)
    return (min + max) / 2
end

-- What an item costs and how that is known: "merchant", "auction", "craft" (cheaper to make from what it takes) or "guess".
-- depth stops a chain of crafted reagents.
function Prices.Item(item, depth)
    local goods = PF.Game.Bags.Sold(item)
    local price, kind = goods and goods[1] / goods[2], "merchant"
    local auction = Prices.Auction(item)
    if auction and (not price or auction < price) then price, kind = auction, "auction" end
    local maker = (depth or 0) < 2 and Recipes.Maker(item, PF.Game.TradeSkill.Knows)
    if maker then
        local craft = Prices.Reagents(maker, (depth or 0) + 1) / made(maker)
        if not price or craft < price then price, kind = craft, "craft" end
    end
    if price then return price, kind end
    return Prices.MerchantPays(item) * GUESS, "guess"
end

-- Money for the reagents of one craft, and whether any price is a guess.
function Prices.Reagents(id, depth)
    local cost, guessed = 0, false
    for item, count in Recipes.Reagents(id) do
        local price, kind = Prices.Item(item, depth)
        cost, guessed = cost + price * count, guessed or kind == "guess"
    end
    return cost, guessed
end

-- What one craft costs after its products are sold to a merchant: what levelling really spends.
function Prices.Craft(id)
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    return Prices.Reagents(id) - (product and Prices.MerchantPays(product) * made(id) or 0)
end

-- Money one craft earns when its products sell at the auction, negative for a loss; nil without an auction price.
function Prices.Profit(id)
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    local auction = product and Prices.Auction(product)
    if auction then return auction * made(id) - Prices.Reagents(id) end
end
