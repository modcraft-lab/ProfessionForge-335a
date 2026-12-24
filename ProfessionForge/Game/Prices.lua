local _, PF = ...
local Recipes, Gather = PF.Engine.Recipes, PF.Engine.Gather
PF.Game.Prices = {}
local Prices = PF.Game.Prices

local GUESS = 4      -- without auction data an item with a SellPrice costs this many times what a merchant pays
local SMELT_LEAD = 25 -- a smelting recipe is learned about this many points before it turns yellow
local AH_CUT = 0.95  -- the auction house keeps 5 % of every sale
local MAX_FUTURE = 600 -- reject synced scanTime more than 10 min in the future (broken peer clock)
local EXPORT_SLICE = 300 -- items per frame slice when exporting local auction prices for Sync
local QUALITY, CLASS, ITEM_LEVEL, SELL = 2, 3, 6, 8 -- fields of PF.Data.items
local TSM_SOURCES = { "DBMarket", "DBMinBuyout", "DBHistorical" }

local function syncKey()
    local faction, realm = UnitFactionGroup("player"), GetRealmName()
    return faction and realm and (faction .. "-" .. realm) or nil
end

local function syncBucket()
    local account = PF.Core.account
    local key = account and account.syncPrices and syncKey()
    local b = key and account.syncPrices[key]
    return b and b.items and next(b.items) ~= nil and b or nil
end

local scanCacheAt, scanCacheTs = 0, nil

local function hasLocalPriceAddon()
    return _G["TSM_API"] ~= nil or _G["TSMAPI"] ~= nil or _G["Atr_GetAuctionBuyout"] ~= nil
end

local function tsm4Price(item, source)
    local api = _G["TSM_API"]
    if not (api and api.GetCustomPriceValue) then return nil end
    local ok, value = pcall(api.GetCustomPriceValue, source, "i:" .. item)
    if ok and type(value) == "number" and value > 0 then return value end
    return nil
end

local function tsm4ScanTime()
    local getter = _G["TSM_AuctionDB_GetRealmData"]
    if type(getter) ~= "function" then return nil end
    local now = time()
    if scanCacheTs ~= nil and now - scanCacheAt < 5 then
        return scanCacheTs > 0 and scanCacheTs or nil
    end
    local ok, data = pcall(getter)
    local maxTs = 0
    if ok and type(data) == "table" then
        for _, rec in pairs(data) do
            local ts = type(rec) == "table" and rec.ts
            if type(ts) == "number" and ts > maxTs then maxTs = ts end
        end
    end
    scanCacheAt, scanCacheTs = now, maxTs
    return maxTs > 0 and maxTs or nil
end

local function localScanTime()
    local ts4 = tsm4ScanTime()
    if ts4 then return ts4 end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.ModuleAPI then
        local ok, ts = pcall(tsm.ModuleAPI, tsm, "AuctionDB", "lastCompleteScanTime")
        if ok and type(ts) == "number" and ts > 0 then return ts end
    end
    if _G["Atr_GetAuctionBuyout"] then
        local key = syncKey()
        local map = PF.Core.account and PF.Core.account.auctionatorScan
        local ts = key and map and map[key]
        if type(ts) == "number" and ts > 0 then return ts end
    end
    return nil
end

local function localAuction(item)
    if _G["TSM_API"] then
        for _, source in ipairs(TSM_SOURCES) do
            local value = tsm4Price(item, source)
            if value then return value end
        end
    end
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

local function syncedAuction(item, bucket)
    local entry = bucket and bucket.items[item]
    if not entry then return nil end
    if type(entry) == "table" then
        return (entry[1] and entry[1] > 0 and entry[1]) or (entry[2] and entry[2] > 0 and entry[2]) or nil
    end
    return entry > 0 and entry or nil
end

local function preferSynced(bucket)
    if not bucket or not (bucket.scanTime and bucket.scanTime > 0) then return false end
    if not hasLocalPriceAddon() then return true end
    local localTs = localScanTime()
    return not localTs or bucket.scanTime > localTs
end

PF.Core.OnEvent("AUCTION_HOUSE_CLOSED", function()
    scanCacheAt = 0
    if _G["Atr_GetAuctionBuyout"] and not (_G["TSM_API"] or _G["TSMAPI"]) and PF.Core.account then
        local key = syncKey()
        if key then
            PF.Core.account.auctionatorScan = PF.Core.account.auctionatorScan or {}
            PF.Core.account.auctionatorScan[key] = time()
        end
    end
    PF.Core.Emit("PRICES_CHANGED")
    PF.Core.Emit("PLAN_CHANGED")
end)

-- The auction price from local TradeSkillMaster/Auctionator or cross-account Sync (whichever scan is newer).
-- Errors in foreign addons stay with them: a broken price addon must not stop this one.
function Prices.Auction(item)
    if not PF.Core.Option("auctionPrices") then return end
    local bucket = syncBucket()
    if preferSynced(bucket) then
        return syncedAuction(item, bucket) or localAuction(item)
    end
    return localAuction(item) or syncedAuction(item, bucket)
end

function Prices.HasAuctionData()
    return PF.Core.Option("auctionPrices") and (hasLocalPriceAddon() or syncBucket() ~= nil)
end

local STALE_SCAN = 3 * 86400 -- 3 days: AuctionDB market value degrades quickly when older

-- Returns (ageSeconds, sourceName) for the active auction price source when known.
function Prices.ScanAge()
    if not PF.Core.Option("auctionPrices") then return nil, nil end
    local bucket = syncBucket()
    local localTs = localScanTime()
    if preferSynced(bucket) then
        local label = bucket.from and ("Sync (" .. bucket.from .. ")") or "Sync"
        return math.max(0, time() - bucket.scanTime), label
    end
    if _G["TSM_API"] or _G["TSMAPI"] then
        if localTs then return math.max(0, time() - localTs), "TSM" end
        return nil, "TSM"
    end
    if _G["Atr_GetAuctionBuyout"] then return nil, "Auctionator" end
    return nil, nil
end

-- Timestamp of the newest auction prices this client can offer to trusted peers (local scan or relayed sync).
function Prices.BestScanTime()
    local localTs = localScanTime() or 0
    local bucket = syncBucket()
    local syncTs = bucket and bucket.scanTime or 0
    if localTs >= syncTs and localTs > 0 then return localTs end
    return syncTs
end

local exportIds
local function itemIdList()
    if not exportIds then
        exportIds = {}
        for item in pairs(PF.Data.items) do table.insert(exportIds, item) end
    end
    return exportIds
end

local function readExportPrice(item, tsm4, tsm, auctionator)
    local mkt, minB
    if tsm4 and tsm4.GetCustomPriceValue then
        local v1 = tsm4Price(item, "DBMarket")
        if v1 then mkt = math.floor(v1 + 0.5) end
        local v2 = tsm4Price(item, "DBMinBuyout")
        if v2 then minB = math.floor(v2 + 0.5) end
        if not mkt and not minB then
            local v3 = tsm4Price(item, "DBHistorical")
            if v3 then mkt = math.floor(v3 + 0.5) end
        end
    elseif tsm and tsm.GetItemValue then
        local ok1, v1 = pcall(tsm.GetItemValue, tsm, "item:" .. item, "DBMarket")
        if ok1 and type(v1) == "number" and v1 > 0 then mkt = math.floor(v1 + 0.5) end
        local ok2, v2 = pcall(tsm.GetItemValue, tsm, "item:" .. item, "DBMinBuyout")
        if ok2 and type(v2) == "number" and v2 > 0 then minB = math.floor(v2 + 0.5) end
        if not mkt and not minB then
            local ok3, v3 = pcall(tsm.GetItemValue, tsm, "item:" .. item, "DBHistorical")
            if ok3 and type(v3) == "number" and v3 > 0 then mkt = math.floor(v3 + 0.5) end
        end
    elseif auctionator then
        local _, link = GetItemInfo(item)
        if link then
            local ok, v = pcall(auctionator, link)
            if ok and type(v) == "number" and v > 0 then mkt = math.floor(v + 0.5) end
        end
    end
    if mkt or minB then return { mkt or minB, minB or mkt } end
    return nil
end

-- Compact export of profession item prices ({ [itemID] = { market, minBuyout } }) and their scanTime for Game/Sync.
function Prices.ExportForSync()
    scanCacheAt = 0
    local localTs = localScanTime() or 0
    local bucket = syncBucket()
    local syncTs = bucket and bucket.scanTime or 0
    if syncTs > localTs and bucket then return syncTs, bucket.items end
    local tsm4, tsm, auctionator = _G["TSM_API"], _G["TSMAPI"], _G["Atr_GetAuctionBuyout"]
    if localTs <= 0 and not (tsm4 or tsm or auctionator) then return 0, nil end
    local out, count = {}, 0
    for _, item in ipairs(itemIdList()) do
        local pair = readExportPrice(item, tsm4, tsm, auctionator)
        if pair then out[item], count = pair, count + 1 end
    end
    if count == 0 then return 0, nil end
    return localTs > 0 and localTs or time(), out
end

-- Non-blocking chunked export (EXPORT_SLICE items per frame) so exporting local TSM/Auctionator data never hitches a frame.
function Prices.ExportForSyncAsync(onDone)
    scanCacheAt = 0
    local localTs = localScanTime() or 0
    local bucket = syncBucket()
    local syncTs = bucket and bucket.scanTime or 0
    if syncTs > localTs and bucket then
        onDone(syncTs, bucket.items)
        return
    end
    local tsm4, tsm, auctionator = _G["TSM_API"], _G["TSMAPI"], _G["Atr_GetAuctionBuyout"]
    if localTs <= 0 and not (tsm4 or tsm or auctionator) then
        onDone(0, nil)
        return
    end
    local ids, out, count, idx = itemIdList(), {}, 0, 1
    local total = #ids
    local function step()
        local stop = math.min(total, idx + EXPORT_SLICE - 1)
        for i = idx, stop do
            local item = ids[i]
            local pair = readExportPrice(item, tsm4, tsm, auctionator)
            if pair then out[item], count = pair, count + 1 end
        end
        idx = stop + 1
        if idx <= total then
            PF.Core.After(0.01, step)
        else
            onDone(count > 0 and (localTs > 0 and localTs or time()) or 0, count > 0 and out or nil)
        end
    end
    step()
end

-- Stores newer auction prices received via Game/Sync for the current faction+realm.
function Prices.MergeSynced(scanTime, from, items)
    local key = syncKey()
    if not key or not PF.Core.account or not scanTime or scanTime <= 0 or scanTime > time() + MAX_FUTURE
        or not items or next(items) == nil then
        return false
    end
    PF.Core.account.syncPrices = PF.Core.account.syncPrices or {}
    local cur = PF.Core.account.syncPrices[key]
    if cur and (cur.scanTime or 0) >= scanTime then return false end
    PF.Core.account.syncPrices[key] = { scanTime = scanTime, from = from, items = items }
    PF.Core.Emit("PRICES_CHANGED")
    PF.Core.Emit("PLAN_CHANGED")
    return true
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

-- What an item costs without any work on it.
local function rawPrice(item)
    local goods = PF.Game.Bags.Sold(item)
    local price, auction = goods and goods[1] / goods[2], Prices.Auction(item)
    return price and auction and math.min(price, auction) or price or auction
end

local function smelts(id)
    return Gather.Prof(Recipes.Profession(id)) ~= nil and not Recipes.Cooldown(id)
end

-- Is there a character who can do the work: the planned profession itself, this character or an alt.
local function can(line, prof, skill)
    return prof == line or #PF.Game.Storage.WhoHasProfession(prof, skill) > 0
end

-- Raw goods that become an item by joining, milling, prospecting or smelting, when somebody can do it:
-- { { source, how many for one unit }, ... }. Only for goods that need nothing else.
function Prices.RawFor(item, line)
    local out = {}
    local small, count = Gather.JoinedFrom(item)
    if small then table.insert(out, { small, count }) end
    for prof, list in pairs(Gather.Sources(item)) do
        if can(line, prof, 1) then
            for _, source in ipairs(list) do table.insert(out, { source[1], 5 / source[2] }) end
        end
    end
    local smelt = Recipes.Maker(item, smelts, true)
    if smelt and Recipes.Profession(smelt) ~= line and can(line, Recipes.Profession(smelt), (Recipes.Thresholds(smelt)) - SMELT_LEAD) then
        local reagents = Recipes.Reagents(smelt)
        local ore, need = reagents()
        if not reagents() then table.insert(out, { ore, need / made(smelt) }) end
    end
    return out
end

-- The cheapest way to get an item out of raw goods with a known price: joining smaller units, milling herbs,
-- prospecting ore or smelting. The second return is true when the character, an alt or the planned profession can do it.
local function processed(item, line)
    local best, bestSure
    local function offer(cost, sure)
        if not cost or cost <= 0 or bestSure and not sure then return end
        if not best or sure and not bestSure or cost < best then best, bestSure = cost, sure end
    end
    local small, count = Gather.JoinedFrom(item)
    if small then
        local price = rawPrice(small)
        offer(price and price * count, true)
    end
    for prof, list in pairs(Gather.Sources(item)) do
        local source = Gather.BestProcess(list, rawPrice)
        if source and source.unitCost then offer(source.unitCost, can(line, prof, 1)) end
    end
    local smelt = Recipes.Maker(item, smelts, true)
    if smelt and Recipes.Profession(smelt) ~= line then
        local cost = 0
        for ore, need in Recipes.Reagents(smelt) do
            local price = rawPrice(ore)
            cost = cost and price and cost + price * need
        end
        offer(cost and cost / made(smelt), can(line, Recipes.Profession(smelt), (Recipes.Thresholds(smelt)) - SMELT_LEAD))
    end
    return best, bestSure
end

-- What an item costs and how that is known: "merchant", "auction", "craft" (cheaper to make from known recipes,
-- or from raw goods, or from a non-cooldown recipe of the same profession when nothing else prices it) or "guess".
-- seen and depth stop cycles across crafted reagents.
-- outside = true leaves out the recipes of the planned profession: the plan itself decides when to use those.
function Prices.Item(item, depth, seen, line, outside)
    local goods = PF.Game.Bags.Sold(item)
    local price, kind = goods and goods[1] / goods[2], "merchant"
    local auction = Prices.Auction(item)
    if auction and (not price or auction < price) then price, kind = auction, "auction" end
    local raw, sure = processed(item, line)
    if raw and sure and (not price or raw < price) then price, kind = raw, "craft" end
    seen = seen or {}
    if not seen[item] and (depth or 0) < 2 then
        local maker = Recipes.Maker(item, function(id)
            return canCraft(id) and not (outside and Recipes.Profession(id) == line)
        end, true) or (not price and line and not outside and Recipes.Maker(item, function(id)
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
    return raw or estimate(item), "guess"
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

-- Net money one craft earns when its products sell at the auction (after the 5 % auction cut), negative for a loss;
-- returns nil without an auction price. Second return is true when any reagent price was only a guess.
function Prices.Profit(id)
    local product = not Recipes.IsEnchant(id) and Recipes.Product(id)
    local auction = product and Prices.Auction(product)
    if not auction then return end
    local cost, guessed = Prices.Reagents(id)
    return math.floor(auction * made(id) * AH_CUT + 0.5) - cost, guessed, auction * made(id)
end
