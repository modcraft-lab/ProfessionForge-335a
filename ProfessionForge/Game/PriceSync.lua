local _, PF = ...
local Core, Prices, Codec = PF.Core, PF.Game.Prices, PF.Game.SyncCodec
local to36, from36 = Codec.To36, Codec.From36
PF.Game.PriceSync = {}
local PriceSync = PF.Game.PriceSync

-- Auction prices between accounts: what goes into a message and where received prices are kept. Every price travels
-- with the time of its own scan, and the newer one wins, so a scan of a few groups never hides newer prices of others.
-- Received prices go into the scan database of TradeSkillMaster 4, so its tooltips and operations see the scan too.
-- Without that addon they stay in ProfessionForgeDB.syncPrices.
local SEGMENT = 100           -- prices in one message, so a long transfer is written in small steps
local MAX_AGE = 14 * 86400    -- older prices are not sent: TradeSkillMaster does not use them for a market value either
local MAX_FUTURE = 600        -- a scan more than 10 min in the future means a broken clock of the peer

-- What came from a peer in this session, { [peer] = { [item] = scan time } }: it is not sent back.
local received = {}
-- Transfers still under way, { [peer] = { [to] = { [number of a message] = true } } }.
local arrived = {}

local function store()
    local side = Prices.Side()
    if not side or not Core.account then return nil end
    local all = Core.account.syncPrices
    all[side] = all[side] or { items = {} }
    local own = all[side]
    if not own.got then
        own.got = {}
        -- Prices saved by 1.1.0 have one common scan time.
        for _, price in pairs(own.items) do price[3] = price[3] or own.scanTime end
    end
    return own
end

-- Everything a peer scanned up to this time has arrived here. The peer gets it in a digest and sends what is newer.
function PriceSync.Got(peer)
    local own = store()
    return own and own.got[peer] or 0
end

local function encode(list, first, last)
    local parts, scan = {}, nil
    for i = first, last do
        local item, price = list[i].item, list[i].price
        local ts, lowest, auctions, value, market = unpack(price)
        if ts ~= scan then
            scan = ts
            table.insert(parts, "@" .. to36(ts))
        end
        local text = to36(item) .. ":" .. to36(lowest) .. ":" .. to36(auctions)
        if value ~= lowest or market ~= value then text = text .. ":" .. to36(value) end
        if market ~= value then text = text .. ":" .. to36(market) end
        table.insert(parts, text)
    end
    return table.concat(parts, ",")
end

local function decode(text)
    local out, scan = {}, 0
    for part in text:gmatch("[^,]+") do
        if part:sub(1, 1) == "@" then
            scan = from36(part:sub(2))
        else
            local id, lowest, auctions, rest = part:match("^([^:]+):([^:]+):([^:]+):?(.*)$")
            local value, market = (rest or ""):match("^([^:]+):?(.*)$")
            local item, price = from36(id), from36(lowest)
            value = value and from36(value) or price
            market = market and market ~= "" and from36(market) or value
            if item > 0 and price > 0 and value > 0 and market > 0 and scan > 0 then
                out[item] = { scan, price, from36(auctions), value, market }
            end
        end
    end
    return out
end

-- The messages with every price scanned after `since`, newest first, for one peer: "from;to;number;count;prices".
-- from and to are the scan times all the messages together cover.
function PriceSync.Messages(peer, since, onDone)
    Prices.ForgetScan()
    local newest = Prices.BestScanTime()
    Prices.ScannedAfter(math.max(since, time() - MAX_AGE), function(prices)
        local known, list = received[peer] or {}, {}
        for item, price in pairs(prices) do
            if price[1] <= newest and known[item] ~= price[1] then table.insert(list, { item = item, price = price }) end
        end
        table.sort(list, function(a, b)
            if a.price[1] ~= b.price[1] then return a.price[1] > b.price[1] end
            return a.item < b.item
        end)
        -- With nothing to tell one empty message still says that the peer has everything.
        local out, count = {}, math.max(1, math.ceil(#list / SEGMENT))
        for number = 1, count do
            local prices36 = encode(list, (number - 1) * SEGMENT + 1, math.min(number * SEGMENT, #list))
            table.insert(out, table.concat({ to36(since), to36(newest), number, count, prices36 }, ";"))
        end
        onDone(out, newest)
    end)
end

-- The tooltip of TradeSkillMaster shows the age of a scan, but its live copy marks everything it is given as scanned
-- now. Its own database has the real time.
local corrected
local function keepScanTimes(database)
    local tsm = _G["TSMAddon"]
    local live = type(tsm) == "table" and tsm.AuctionDB
    if type(live) ~= "table" or type(live.GetRealmItemData) ~= "function" or corrected == live then return end
    corrected = live
    local original = live.GetRealmItemData
    live.GetRealmItemData = function(item, key)
        local value = original(item, key)
        if value and key == "lastScan" then
            local rec = database()[item]
            return type(rec) == "table" and rec.ts or value
        end
        return value
    end
end

-- Hands the newer prices to TradeSkillMaster 4 the way its own scanner does. Returns nil when there is none, else how
-- many prices were newer. Its files stay as they are; an error there must not stop the exchange.
local function toTradeSkillMaster(prices)
    local record, database = _G["TSM_AuctionDB_RecordScan"], _G["TSM_AuctionDB_GetRealmData"]
    if type(record) ~= "function" or type(database) ~= "function" then return nil end
    local ok, data = pcall(database)
    if not ok or type(data) ~= "table" then return nil end
    local batch, count = {}, 0
    for item, price in pairs(prices) do
        local key = "i:" .. item
        local rec = data[key]
        if (type(rec) == "table" and rec.ts or 0) < price[1] then
            -- An unknown number of auctions must not look like a doubtful price to it.
            local auctions = price[3] > 0 and price[3] or nil
            batch[key] = { mb = price[2], mv = price[4], na = auctions, nsamples = auctions or 3 }
            count = count + 1
        end
    end
    if count == 0 then return 0 end
    if not pcall(record, batch) then return nil end
    data = database()
    for key in pairs(batch) do
        local rec = data[key]
        if type(rec) == "table" then rec.ts = prices[tonumber(key:sub(3))][1] end
    end
    local refresh = _G["TSM_AuctionDB_RecordLocalScanResults"]
    if type(refresh) == "function" then
        pcall(keepScanTimes, database)
        pcall(refresh, batch)
    end
    Prices.ForgetScan()
    return count
end

local function toStore(own, name, prices)
    local count = 0
    for item, price in pairs(prices) do
        local cur = own.items[item]
        if PF.Data.items[item] and price[1] > (cur and (cur[3] or own.scanTime) or 0) then
            own.items[item] = { price[5], price[2], price[1] }
            count = count + 1
            if price[1] > (own.scanTime or 0) then own.scanTime, own.from = price[1], name end
        end
    end
    return count
end

-- Takes over the newer of the received prices. Returns how many there were.
function PriceSync.Merge(name, prices)
    local own = store()
    if not own then return 0 end
    local valid = {}
    for item, price in pairs(prices) do
        if price[1] <= time() + MAX_FUTURE then valid[item] = price end
    end
    return toTradeSkillMaster(valid) or toStore(own, name, valid)
end

-- Handles one message of a trusted peer. Returns true when the transfer is complete.
function PriceSync.Receive(peer, name, text)
    local fromStr, toStr, number, count, list = text:match("^([^;]+);([^;]+);(%d+);(%d+);(.*)$")
    local own = fromStr and store()
    local from, to = from36(fromStr), from36(toStr)
    if not own or to > time() + MAX_FUTURE then return false end
    local prices = decode(list)
    received[peer] = received[peer] or {}
    for item, price in pairs(prices) do received[peer][item] = price[1] end
    PriceSync.Merge(name, prices)

    arrived[peer] = arrived[peer] or {}
    local parts = arrived[peer][to] or {}
    arrived[peer][to] = parts
    parts[tonumber(number)] = true
    for i = 1, tonumber(count) do if not parts[i] then return false end end
    arrived[peer][to] = nil
    -- With a message lost or an earlier transfer still under way, the next digest asks for all of it again.
    if from <= PriceSync.Got(peer) then own.got[peer] = math.max(PriceSync.Got(peer), to) end
    return true
end
