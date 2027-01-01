local _, PF = ...
local Recipes, Gather, Disenchant, EngineMarket = PF.Engine.Recipes, PF.Engine.Gather, PF.Engine.Disenchant, PF.Engine.Market
PF.Game.Prices = {}
local Prices = PF.Game.Prices

local GUESS = 4      -- without auction data an item with a SellPrice costs this many times what a merchant pays
local AH_CUT = 0.95  -- the auction house keeps 5 % of every sale
local READ_SLICE = 300 -- items read from a price addon in one frame
local QUALITY, CLASS, ITEM_LEVEL, SELL = 2, 3, 6, 8 -- fields of PF.Data.items
local TSM_SOURCES = { "DBMarket", "DBMinBuyout", "DBHistorical" }

-- Prices are kept apart for each faction of a realm: they have different auction houses.
function Prices.Side()
    local faction, realm = UnitFactionGroup("player"), GetRealmName()
    return faction and realm and (faction .. "-" .. realm) or nil
end

local function syncBucket()
    local account = PF.Core.account
    local key = account and account.syncPrices and Prices.Side()
    local b = key and account.syncPrices[key]
    return b and b.items and next(b.items) ~= nil and b or nil
end

local function hasLocalPriceAddon()
    return _G["TSM_API"] ~= nil or _G["TSMAPI"] ~= nil or _G["TSM_AuctionDB_GetRealmData"] ~= nil or _G["Atr_GetAuctionBuyout"] ~= nil
end

local function tsm4Price(item, source)
    local api = _G["TSM_API"]
    if not (api and api.GetCustomPriceValue) then return nil end
    local ok, value = pcall(api.GetCustomPriceValue, source, "i:" .. item)
    if ok and type(value) == "number" and value > 0 then return value end
    return nil
end

-- The scan database of TradeSkillMaster 4: { ["i:<id>"] = { mb, mv, na, mkt, ts, ... } } and its newest scan.
local scanCacheAt, scanCacheTs, scanData = 0, 0, nil
local function tsm4Data()
    local getter = _G["TSM_AuctionDB_GetRealmData"]
    if type(getter) ~= "function" then return nil end
    local now = time()
    if scanData and now - scanCacheAt < 5 then return scanData, scanCacheTs end
    local ok, data = pcall(getter)
    if not ok or type(data) ~= "table" then return nil end
    local newest = 0
    for _, rec in pairs(data) do
        local ts = type(rec) == "table" and rec.ts
        if type(ts) == "number" and ts > newest then newest = ts end
    end
    scanCacheAt, scanCacheTs, scanData = now, newest, data
    return data, newest
end

-- After a scan or received prices the newest scan is looked up again.
local deCache = {}
function Prices.ForgetScan()
    scanCacheAt, scanData = 0, nil
    wipe(deCache)
end
PF.Core.On("PRICES_CHANGED", function() wipe(deCache) end)

local function localScanTime()
    local _, ts4 = tsm4Data()
    if ts4 and ts4 > 0 then return ts4 end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.ModuleAPI then
        local ok, ts = pcall(tsm.ModuleAPI, tsm, "AuctionDB", "lastCompleteScanTime")
        if ok and type(ts) == "number" and ts > 0 then return ts end
    end
    if _G["Atr_GetAuctionBuyout"] then
        local key = Prices.Side()
        local map = PF.Core.account and PF.Core.account.auctionatorScan
        local ts = key and map and map[key]
        if type(ts) == "number" and ts > 0 then return ts end
    end
    return nil
end

-- When the local price of this item was scanned, 0 if unknown. Only TradeSkillMaster 4 knows it for each item:
-- a scan of a few groups there leaves the other prices as old as they were.
local function itemScanTime(item)
    local data = tsm4Data()
    if not data then return localScanTime() or 0 end
    local rec = data["i:" .. item]
    return type(rec) == "table" and rec.ts or 0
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
    Prices.ForgetScan()
    if _G["Atr_GetAuctionBuyout"] and not (_G["TSM_API"] or _G["TSMAPI"]) and PF.Core.account then
        local key = Prices.Side()
        if key then
            PF.Core.account.auctionatorScan = PF.Core.account.auctionatorScan or {}
            PF.Core.account.auctionatorScan[key] = time()
        end
    end
    PF.Core.Emit("PRICES_CHANGED")
    PF.Core.Emit("PLAN_CHANGED")
end)

-- The auction price from local TradeSkillMaster/Auctionator or cross-account Sync (whichever scan of this item is newer).
-- Errors in foreign addons stay with them: a broken price addon must not stop this one.
function Prices.Auction(item)
    if not PF.Core.Option("auctionPrices") then return end
    local bucket = syncBucket()
    local entry = bucket and bucket.items[item]
    local scanned = entry and (type(entry) == "table" and entry[3] or bucket.scanTime) or 0
    if scanned > 0 and scanned > itemScanTime(item) then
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
    if _G["TSM_API"] or _G["TSMAPI"] or _G["TSM_AuctionDB_GetRealmData"] then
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

local function read(get, ...)
    local ok, value = pcall(get, ...)
    return ok and type(value) == "number" and value > 0 and math.floor(value + 0.5) or nil
end

-- What the price addon of this client knows about an item: { ts, lowest buyout, auctions, value of the last scan,
-- market value }. The two values are the same when the addon has only one.
local function askAddon(item, ts)
    local tsm, auctionator = _G["TSMAPI"], _G["Atr_GetAuctionBuyout"]
    local lowest, market
    if tsm and tsm.GetItemValue then
        local id = "item:" .. item
        lowest = read(tsm.GetItemValue, tsm, id, "DBMinBuyout")
        market = read(tsm.GetItemValue, tsm, id, "DBMarket") or not lowest and read(tsm.GetItemValue, tsm, id, "DBHistorical")
    elseif auctionator then
        local _, link = GetItemInfo(item)
        lowest = link and read(auctionator, link)
    end
    if not lowest and not market then return nil end
    return { ts, lowest or market, 0, market or lowest, market or lowest }
end

-- Every price scanned after `since`, local or received, as { [item] = { ts, lowest, auctions, value, market } }.
-- The addons without a database to read are asked item by item, a few hundred in one frame.
function Prices.ScannedAfter(since, onDone)
    Prices.ForgetScan()
    local out = {}
    local bucket = syncBucket()
    for item, entry in pairs(bucket and bucket.items or {}) do
        local ts = type(entry) == "table" and (entry[3] or bucket.scanTime) or 0
        if ts > since then out[item] = { ts, entry[2] or entry[1], 0, entry[1], entry[1] } end
    end
    local function offer(item, price)
        if price and (not out[item] or out[item][1] <= price[1]) then out[item] = price end
    end
    local data = tsm4Data()
    if data then
        for key, rec in pairs(data) do
            local ts = type(rec) == "table" and rec.ts or 0
            local item = ts > since and (rec.mb or 0) > 0 and tonumber(key:match("^i:(%d+)$"))
            if item then offer(item, { ts, rec.mb, rec.na or 0, rec.mv or rec.mb, rec.mkt or rec.mv or rec.mb }) end
        end
        return onDone(out)
    end
    local ts = localScanTime() or 0
    if ts <= since then return onDone(out) end
    local item
    local function step()
        for _ = 1, READ_SLICE do
            item = next(PF.Data.items, item)
            if not item then return onDone(out) end
            offer(item, askAddon(item, ts))
        end
        PF.Core.After(0.01, step)
    end
    step()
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

-- Highest skill available across this character (and reachable alts when altsCount is on) for `prof`, or 0.
local function bestProfSkill(prof)
    if PF.Core.Option("altsCount") then
        local who = PF.Game.Storage.WhoHasProfession(prof, 1)[1]
        return who and who.skill or 0
    end
    return (PF.Game.Storage.OwnSkill(prof)) or 0
end

-- Is there a character who can do the work: the planned profession itself, this character or an alt.
local function can(line, prof, skill)
    return prof == line or bestProfSkill(prof) >= (skill or 1)
end

local function canConvertRecipe(c, line)
    if c.line == line then return false end
    return canCraft(c.recipe) or (c.trainer and bestProfSkill(c.line) >= c.skill)
end

-- Raw goods that become an item by bag joining/splitting, milling, prospecting or single-reagent profession conversion,
-- when somebody can do it: { { source, how many for one unit }, ... }. Only for goods that need nothing else.
function Prices.RawFor(item, line)
    local out, seen = {}, {}
    local function add(src, ratio)
        if src and ratio and ratio > 0 and not seen[src] then
            seen[src] = true
            table.insert(out, { src, ratio })
        end
    end
    for _, c in ipairs(Gather.BagConversions(item)) do
        add(c[1], c[2] / c[3])
    end
    for prof, list in pairs(Gather.Sources(item)) do
        for _, source in ipairs(list) do
            if can(line, prof, source[3] or 1) then add(source[1], 5 / source[2]) end
        end
    end
    for _, c in ipairs(Gather.RecipeConversions(item)) do
        if canConvertRecipe(c, line) then add(c.src, c.need / c.made) end
    end
    return out
end

-- The cheapest way to get an item out of raw goods with a known price: bag joining/splitting, milling herbs,
-- prospecting ore or single-reagent non-cooldown conversion. Second return is true when this character, an alt
-- or the planned profession can actually perform the conversion at the required skill.
local function processed(item, line)
    local best, bestSure
    local function offer(cost, sure)
        if not cost or cost <= 0 or bestSure and not sure then return end
        if not best or sure and not bestSure or cost < best then best, bestSure = cost, sure end
    end
    for _, c in ipairs(Gather.BagConversions(item)) do
        local price = rawPrice(c[1])
        offer(price and price * c[2] / c[3], true)
    end
    for prof, list in pairs(Gather.Sources(item)) do
        if prof == line then
            local source = Gather.BestProcess(list, rawPrice)
            if source and source.unitCost then offer(source.unitCost, true) end
        else
            local skill = bestProfSkill(prof)
            if skill > 0 then
                local source = Gather.BestProcess(list, rawPrice, skill)
                if source and source.unitCost then offer(source.unitCost, true) end
            end
            local fallback = Gather.BestProcess(list, rawPrice)
            if fallback and fallback.unitCost then offer(fallback.unitCost, false) end
        end
    end
    for _, c in ipairs(Gather.RecipeConversions(item)) do
        if c.line ~= line then
            local price = rawPrice(c.src)
            local unit = price and price * c.need / c.made
            if canConvertRecipe(c, line) then
                offer(unit, true)
            elseif c.trainer then
                offer(unit, false)
            end
        end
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

-- Structured auction market snapshot for one item: { mb, mkt, mv, na, ts, source } or nil.
function Prices.MarketInfo(item)
    if not item or not PF.Core.Option("auctionPrices") then return nil end
    local bucket = syncBucket()
    local entry = bucket and bucket.items[item]
    local syncTs = entry and (type(entry) == "table" and entry[3] or bucket.scanTime) or 0
    local data = tsm4Data()
    local rec = data and data["i:" .. item]
    local localTs = type(rec) == "table" and (rec.ts or 0) or (localScanTime() or 0)

    -- Prefer whichever scan of this item is newer: synced cross-account or local TSM/Auctionator.
    if syncTs > 0 and syncTs > localTs and entry then
        local mkt = type(entry) == "table" and entry[1] or entry
        local mb = type(entry) == "table" and entry[2] or mkt
        if (mb and mb > 0) or (mkt and mkt > 0) then
            return { mb = mb, mkt = mkt, mv = mkt, na = nil, ts = syncTs, source = "sync" }
        end
    end
    if type(rec) == "table" and ((rec.mb and rec.mb > 0) or (rec.mkt and rec.mkt > 0) or (rec.mv and rec.mv > 0)) then
        local mkt = (rec.mkt and rec.mkt > 0) and rec.mkt or tsm4Price(item, "DBMarket") or rec.mv
        return {
            mb = (rec.mb and rec.mb > 0) and rec.mb or nil,
            mkt = (mkt and mkt > 0) and mkt or nil,
            mv = (rec.mv and rec.mv > 0) and rec.mv or nil,
            na = rec.na,
            ts = rec.ts or localTs,
            source = "tsm4",
        }
    end
    if _G["TSM_API"] then
        local mb = tsm4Price(item, "DBMinBuyout")
        local mkt = tsm4Price(item, "DBMarket") or tsm4Price(item, "DBHistorical")
        if mb or mkt then
            return { mb = mb, mkt = mkt, mv = mkt, na = nil, ts = localTs, source = "tsm4" }
        end
    end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.GetItemValue then
        local id = "item:" .. item
        local mb = read(tsm.GetItemValue, tsm, id, "DBMinBuyout")
        local mkt = read(tsm.GetItemValue, tsm, id, "DBMarket") or read(tsm.GetItemValue, tsm, id, "DBHistorical")
        if mb or mkt then
            return { mb = mb, mkt = mkt, mv = mkt, na = nil, ts = localTs, source = "tsm2" }
        end
    end
    local auctionator = _G["Atr_GetAuctionBuyout"]
    local _, link = GetItemInfo(item)
    if auctionator and link then
        local mb = read(auctionator, link)
        if mb then return { mb = mb, mkt = nil, mv = mb, na = nil, ts = localTs, source = "auctionator" } end
    end
    if entry then
        local mkt = type(entry) == "table" and entry[1] or entry
        local mb = type(entry) == "table" and entry[2] or mkt
        if (mb and mb > 0) or (mkt and mkt > 0) then
            return { mb = mb, mkt = mkt, mv = mkt, na = nil, ts = syncTs, source = "sync" }
        end
    end
    return nil
end

-- Optional personal sales data from TradeSkillMaster_Accounting (30-day window), wrapped in pcall.
-- Returns { sold30d, avgSell } or nil when TSM_Accounting is absent or has no records for `item`.
function Prices.SalesInfo(item)
    if not item or not PF.Core.Option("auctionPrices") then return nil end
    local minTime = time() - 30 * 86400
    local tsm4 = _G["TSMAddon"]
    local tx = type(tsm4) == "table" and tsm4.Accounting and tsm4.Accounting.Transactions
    if type(tx) == "table" and type(tx.GetSaleStats) == "function" then
        local ok, qty, avg = pcall(tx.GetSaleStats, "i:" .. item, minTime)
        if ok and type(qty) == "number" and qty > 0 then
            return { sold30d = qty, avgSell = type(avg) == "number" and avg > 0 and math.floor(avg + 0.5) or nil }
        end
    end
    if _G["TSM_API"] then
        local avg = tsm4Price(item, "avgSell")
        local qty = tsm4Price(item, "numSold")
        if (qty and qty > 0) or (avg and avg > 0) then
            return { sold30d = qty or 0, avgSell = avg and math.floor(avg + 0.5) or nil }
        end
    end
    local tsm = _G["TSMAPI"]
    if tsm and tsm.GetItemValue then
        local id = "item:" .. item
        local avg = read(tsm.GetItemValue, tsm, id, "AvgSell")
        local qty = read(tsm.GetItemValue, tsm, id, "NumSold")
        if (qty and qty > 0) or (avg and avg > 0) then
            return { sold30d = qty or 0, avgSell = avg }
        end
    end
    return nil
end

-- Expected net disenchant value (after 5% AH cut) of `item`, cached until PRICES_CHANGED.
-- Returns netCopper, grossCopper, guessed, breakdown, reqSkill (or nil when not disenchantable).
function Prices.DisenchantValue(item)
    if not item or not Disenchant.Can(item) then return nil end
    local cached = deCache[item]
    if cached == false then return nil end
    if cached then return cached.net, cached.gross, cached.guessed, cached.breakdown, cached.reqSkill end
    local now = time()
    local net, gross, guessed, breakdown, reqSkill = Disenchant.ExpectedValue(item, function(matId)
        local info = Prices.MarketInfo(matId)
        local sale = EngineMarket.SellPrice(matId, info, EngineMarket.Tier(matId), now)
        if sale and sale.gross > 0 then return sale.gross, false end
        local p, kind = Prices.Item(matId)
        return p or 0, kind == "guess"
    end, AH_CUT)
    if not net then
        deCache[item] = false
        return nil
    end
    deCache[item] = { net = net, gross = gross, guessed = guessed, breakdown = breakdown, reqSkill = reqSkill }
    return net, gross, guessed, breakdown, reqSkill
end

-- Levelling recovery value when planUseDE is active: max(vendorSell, real net disenchant value).
function Prices.LevellingRecovery(item)
    local vendor = Prices.MerchantPays(item)
    if not Prices.HasAuctionData() then return vendor end
    local deNet, _, deGuessed = Prices.DisenchantValue(item)
    if deNet and not deGuessed and deNet > vendor then return deNet end
    return vendor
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
