local _, PF = ...
local Core = PF.Core
local Profit, Shuffles = PF.Engine.Profit, PF.Engine.Shuffles
local Prices, Storage, TradeSkill, Bags, PriceHistory =
    PF.Game.Prices, PF.Game.Storage, PF.Game.TradeSkill, PF.Game.Bags, PF.Game.PriceHistory
PF.Game.Market = {}
local Market = PF.Game.Market

-- Lazy-evaluated facade over Engine/Profit and Engine/Shuffles:
-- 0 ms CPU while the Market tab is closed; events only bump `version` so recalculation runs strictly on demand.
local version = 1
local cache = {}

local function invalidate()
    version = version + 1
    wipe(cache)
    Core.Emit("MARKET_CHANGED")
end

function Market.Invalidate() invalidate() end

-- Builds a memoized evaluation context for one scan pass (avoids redundant pcall/TSM lookups across 3,556 recipes).
local function buildContext()
    local priceMemo, salesMemo, goodsMemo, fallbackMemo = {}, {}, {}, {}
    local now = time()
    return {
        now = now,
        priceInfo = function(item)
            local v = priceMemo[item]
            if v == nil then
                v = Prices.MarketInfo(item) or false
                priceMemo[item] = v
            end
            return v or nil
        end,
        salesInfo = function(item)
            local v = salesMemo[item]
            if v == nil then
                v = Prices.SalesInfo(item) or false
                salesMemo[item] = v
            end
            return v or nil
        end,
        goodsPrice = function(item)
            local v = goodsMemo[item]
            if v == nil then
                local g = Bags.Sold(item)
                v = g and (g[1] / g[2]) or false
                goodsMemo[item] = v
            end
            return v or nil
        end,
        fallbackPrice = function(item)
            local v = fallbackMemo[item]
            if v == nil then
                local p = Prices.Item(item)
                v = p or 0
                fallbackMemo[item] = v
            end
            return v
        end,
        knows = TradeSkill.Knows,
    }
end

local function filterKey(prefix, f)
    if not f then return prefix .. ":" .. version end
    return table.concat({
        prefix, version,
        tostring(f.scope or ""), tostring(f.line or ""), tostring(f.maxTier or ""),
        tostring(f.category or ""), tostring(f.sortBy or ""),
        f.knownOnly == false and "0" or "1",
        f.positiveOnly and "1" or "0",
        f.onlyReady and "1" or "0",
        f.includeUnlearned and "1" or "0",
        f.onlyOwn and "1" or "0",
        f.onlyMyProfs and "1" or "0",
        tostring(f.query or ""),
    }, "|")
end

function Market.Cooldowns(filters)
    local key = filterKey("cd", filters)
    if not cache[key] then
        cache[key] = Profit.ScanCooldowns(buildContext(), Storage.MarketCharacters(), filters)
    end
    return cache[key]
end

function Market.Shuffles(filters)
    local key = filterKey("sh", filters)
    if not cache[key] then
        cache[key] = Shuffles.Scan(buildContext(), Storage.MarketCharacters(), filters)
    end
    return cache[key]
end

function Market.Crafts(filters)
    local key = filterKey("cr", filters)
    if not cache[key] then
        cache[key] = Profit.ScanCrafting(buildContext(), Storage.MarketCharacters(), filters)
    end
    return cache[key]
end

function Market.ReadyCooldownCount()
    local list = Market.Cooldowns({ onlyReady = true })
    return #list
end

function Market.ScanSummary()
    local age, source = Prices.ScanAge()
    return {
        hasData = Prices.HasAuctionData(),
        age = age,
        source = source,
        stale = Prices.IsScanStale(),
        historyDays = PriceHistory.DaysCount(),
    }
end

for _, msg in ipairs({ "PRICES_CHANGED", "STORAGE_CHANGED", "TRADE_CHANGED", "COOLDOWNS_CHANGED", "OPTION_CHANGED", "SYNC_CHANGED" }) do
    Core.On(msg, invalidate)
end
