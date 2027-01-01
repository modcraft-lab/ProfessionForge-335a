local _, PF = ...
local Core, Prices, EngineMarket = PF.Core, PF.Game.Prices, PF.Engine.Market
PF.Game.PriceHistory = {}
local History = PF.Game.PriceHistory

-- Compact rolling 30-day daily price snapshots ({ mb, mkt, na }) for ~400-500 high-liquidity Tier A items.
-- Recorded passively after auction scans and PriceSync updates so Stage 2 median & weekly cycle analytics
-- have real Warmane history from day 1 with minimal SavedVariables footprint.
local MAX_DAYS = 30
local MIN_GAP = 1800 -- avoid rewriting the same day more than once every 30 min unless scan timestamp jumped

local lastRecordedScan = 0

local function bucket()
    local side = Prices.Side()
    if not side or not Core.account then return nil end
    Core.account.priceHistory = Core.account.priceHistory or {}
    local b = Core.account.priceHistory[side]
    if not b then
        b = { days = {}, items = {} }
        Core.account.priceHistory[side] = b
    end
    b.days = b.days or {}
    b.items = b.items or {}
    return b
end

local function dayStamp(ts)
    local t = date("*t", ts)
    if not t then return nil, nil end
    local key = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
    return key, t.wday -- 1 = Sunday .. 7 = Saturday
end

local function pruneOld(b)
    if #b.days <= MAX_DAYS then return end
    local keep = {}
    while #b.days > MAX_DAYS do table.remove(b.days, 1) end
    for _, d in ipairs(b.days) do keep[d.day] = true end
    for itemId, map in pairs(b.items) do
        for dayKey in pairs(map) do
            if not keep[dayKey] then map[dayKey] = nil end
        end
        if next(map) == nil then b.items[itemId] = nil end
    end
end

-- Records today's snapshot for tracked Tier A items when fresh auction data is present.
-- Returns number of recorded items (0 when skipped or no auction data).
function History.Record(force)
    if not Prices.HasAuctionData() then return 0 end
    local b = bucket()
    if not b then return 0 end
    local now = time()
    local scanTs = Prices.BestScanTime()
    local effectiveTs = (scanTs and scanTs > 0) and scanTs or now
    local dayKey, dow = dayStamp(effectiveTs)
    if not dayKey then return 0 end

    local existing
    for _, d in ipairs(b.days) do
        if d.day == dayKey then existing = d; break end
    end
    if not force and existing and scanTs and scanTs > 0 and scanTs <= lastRecordedScan and (now - (existing.ts or 0)) < MIN_GAP then
        return 0
    end

    local recorded = 0
    for _, itemId in ipairs(EngineMarket.TrackedItems()) do
        local info = Prices.MarketInfo(itemId)
        if info and ((info.mb and info.mb > 0) or (info.mkt and info.mkt > 0)) then
            b.items[itemId] = b.items[itemId] or {}
            b.items[itemId][dayKey] = { info.mb or 0, info.mkt or 0, info.na or 0 }
            recorded = recorded + 1
        end
    end

    if recorded > 0 then
        if existing then
            existing.ts, existing.dow = effectiveTs, dow
        else
            table.insert(b.days, { day = dayKey, dow = dow, ts = effectiveTs })
            table.sort(b.days, function(a, c) return a.day < c.day end)
        end
        pruneOld(b)
        lastRecordedScan = scanTs or now
        Core.Emit("HISTORY_CHANGED")
    end
    return recorded
end

function History.DaysCount()
    local b = bucket()
    return b and #b.days or 0
end

function History.LatestDay()
    local b = bucket()
    return b and #b.days > 0 and b.days[#b.days] or nil
end

-- Median minBuyout (fallback DBMarket) over the last `window` recorded days (default 14).
-- Returns medianCopper, sampleCount (or nil, 0 when insufficient data).
function History.Median(itemId, window)
    local b = bucket()
    local map = b and b.items[itemId]
    if not map then return nil, 0 end
    local vals, limit = {}, window or 14
    for i = #b.days, math.max(1, #b.days - limit + 1), -1 do
        local rec = map[b.days[i].day]
        if rec then
            local p = (rec[1] and rec[1] > 0) and rec[1] or (rec[2] and rec[2] > 0) and rec[2] or nil
            if p then table.insert(vals, p) end
        end
    end
    local n = #vals
    if n == 0 then return nil, 0 end
    table.sort(vals)
    if n % 2 == 1 then return vals[(n + 1) / 2], n end
    return math.floor((vals[n / 2] + vals[n / 2 + 1]) / 2 + 0.5), n
end

local function scheduleRecord()
    Core.Debounce("priceHistory", 2, function() History.Record(false) end)
end

Core.OnEvent("AUCTION_HOUSE_CLOSED", scheduleRecord)
Core.On("PRICES_CHANGED", scheduleRecord)
Core.On("READY", function()
    if Prices.HasAuctionData() then Core.After(5, function() History.Record(false) end) end
end)
