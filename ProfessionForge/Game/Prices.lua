local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Game.Prices = {}
local Prices = PF.Game.Prices

local GUESS = 4      -- without auction data an item with a SellPrice costs this many times what a merchant pays
local AH_CUT = 0.95  -- the auction house keeps 5 % of every sale
local QUALITY, CLASS, ITEM_LEVEL, SELL = 2, 3, 6, 8 -- fields of PF.Data.items
local TSM_SOURCES = { "DBMarket", "DBMinBuyout", "DBHistorical" }

-- The auction price that another addon has seen, or nil. TradeSkillMaster (AuctionDB) first, then Auctionator.
-- Their prices come from their own scans of the auction house; the option "auctionPrices" turns this off.
-- Their errors stay with them: a broken price addon must not stop this one.
function Prices.Auction(item)
    if not PF.Core.Option("auctionPrices") then return end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.GetItemValue then
        for _, source in ipairs(TSM_SOURCES) do
            local ok, value = pcall(tsm.GetItemValue, tsm, "item:" .. item, source)
            if ok and type(value) == "number" and value > 0 then return value end
        end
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

local STALE_SCAN = 3 * 86400 -- 3 days: AuctionDB market value degrades quickly when older

-- Returns (ageSeconds, sourceName) for the active auction price source when known.
function Prices.ScanAge()
    if not PF.Core.Option("auctionPrices") then return nil, nil end
    local tsm = _G["TSMAPI"]
    if tsm then
        if tsm.ModuleAPI then
            local ok, ts = pcall(tsm.ModuleAPI, tsm, "AuctionDB", "lastCompleteScanTime")
            if ok and type(ts) == "number" and ts > 0 then
                return math.max(0, time() - ts), "TSM"
            end
        end
        return nil, "TSM"
    end
    if _G["Atr_GetAuctionBuyout"] then return nil, "Auctionator" end
    return nil, nil
end

function Prices.IsScanStale()
    local age = Prices.ScanAge()
    return age ~= nil and age > STALE_SCAN
end

function Prices.MerchantPays(item)
    local data = PF.Data.items[item]
    return data and data[SELL] or 0
end

-- Fallback estimate when neither merchants nor an auction addon price an item.
-- Items with SellPrice = 0 (all enchanting dusts/essences/shards/crystals, Dragon's Eye, Black Diamond, Northern Spices)
-- are tiered by item level, quality and class instead of costing 0 copper.
local function estimate(item)
    local sell = Prices.MerchantPays(item)
    if sell > 0 then return sell * GUESS end
    local data = PF.Data.items[item]
    if not data then return 0 end
    local quality, class, ilvl = data[QUALITY] or 1, data[CLASS] or 0, data[ITEM_LEVEL] or 0
    local level = math.max(ilvl, class == 12 and 50 or 10)
    local mult = (class == 12 or class == 3) and 10 or 1
    return 2 * level * level * (4 ^ math.max(0, quality - 1)) * mult
end

local function made(id)
    local min, max = Recipes.Made(id)
    return (min + max) / 2
end

local function canCraft(id)
    return PF.Game.TradeSkill.Knows(id) and not Recipes.Cooldown(id)
end

-- What an item costs and how that is known: "merchant", "auction", "craft" (cheaper to make from known recipes,
-- or from a non-cooldown recipe of the same profession when neither merchants nor the auction house price it) or "guess".
-- seen and depth stop cycles across crafted reagents.
function Prices.Item(item, depth, seen, line)
    local goods = PF.Game.Bags.Sold(item)
    local price, kind = goods and goods[1] / goods[2], "merchant"
    local auction = Prices.Auction(item)
    if auction and (not price or auction < price) then price, kind = auction, "auction" end
    seen = seen or {}
    if not seen[item] and (depth or 0) < 2 then
        local maker = Recipes.Maker(item, canCraft, true)
            or (not price and line and Recipes.Maker(item, function(id)
                return Recipes.Profession(id) == line and not Recipes.Cooldown(id)
            end, true))
        if maker then
            seen[item] = true
            local craft, craftGuessed = Prices.Reagents(maker, (depth or 0) + 1, seen, line)
            seen[item] = nil
            craft = craft / made(maker)
            if not price or craft < price then price, kind = craft, craftGuessed and "guess" or "craft" end
        end
    end
    if price then return price, kind end
    return estimate(item), "guess"
end

-- Money for the reagents of one craft, and whether any price is a guess.
function Prices.Reagents(id, depth, seen, line)
    local cost, guessed, prof = 0, false, line or Recipes.Profession(id)
    for item, count in Recipes.Reagents(id) do
        local price, kind = Prices.Item(item, depth, seen, prof)
        cost, guessed = cost + price * count, guessed or kind == "guess"
    end
    return cost, guessed
end

-- What one craft costs after its products are sold to a merchant: what levelling really spends.
-- Second return is true when any reagent had no real price (only a fallback estimate).
function Prices.Craft(id)
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    local cost, guessed = Prices.Reagents(id)
    return cost - (product and Prices.MerchantPays(product) * made(id) or 0), guessed
end

-- Same as Prices.Item, ignoring auction addons (for Fast / offline-guide mode).
function Prices.BaseItem(item, depth, seen, line)
    local goods = PF.Game.Bags.Sold(item)
    local price, kind = goods and goods[1] / goods[2], "merchant"
    seen = seen or {}
    if not seen[item] and (depth or 0) < 2 then
        local maker = Recipes.Maker(item, canCraft, true)
            or (not price and line and Recipes.Maker(item, function(id)
                return Recipes.Profession(id) == line and not Recipes.Cooldown(id)
            end, true))
        if maker then
            seen[item] = true
            local craft, prof = 0, line or Recipes.Profession(maker)
            for reagent, count in Recipes.Reagents(maker) do
                craft = craft + Prices.BaseItem(reagent, (depth or 0) + 1, seen, prof) * count
            end
            seen[item] = nil
            craft = craft / made(maker)
            if not price or craft < price then price, kind = craft, "craft" end
        end
    end
    if price then return price, kind end
    return estimate(item), "guess"
end

function Prices.BaseCraft(id)
    local cost, prof = 0, Recipes.Profession(id)
    for item, count in Recipes.Reagents(id) do
        cost = cost + Prices.BaseItem(item, 0, nil, prof) * count
    end
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    return cost - (product and Prices.MerchantPays(product) * made(id) or 0), false
end

-- Net money one craft earns when its products sell at the auction (after the 5 % auction cut), negative for a loss;
-- returns nil without an auction price. Second return is true when any reagent price was only a guess.
function Prices.Profit(id)
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    local auction = product and Prices.Auction(product)
    if not auction then return end
    local cost, guessed = Prices.Reagents(id)
    return math.floor(auction * made(id) * AH_CUT + 0.5) - cost, guessed, auction * made(id)
end
