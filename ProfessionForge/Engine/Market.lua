local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Market = {}
local Market = PF.Engine.Market

-- Field positions of PF.Data.items (see tools/build_data.mjs).
local QUALITY, CLASS, SUBCLASS, ILVL, REQ_LVL, SELL, BOUND = 2, 3, 4, 6, 7, 8, 9

local AH_CUT = 0.95
local DEPOSIT_24H = 0.30     -- faction AH 24h deposit = 30% of merchant sell price in 3.3.5a
local STALE_AGE = 3 * 86400  -- 3 days: prices older than this raise a stale_scan risk flag
local SPIKE_RATIO = 1.60     -- mb > 1.6x mkt signals a likely reset / buyout manipulation
local CRASH_RATIO = 0.55     -- mb < 0.55x mkt signals heavy undercutting / dumping
local BUY_SPIKE_RATIO = 1.50 -- reagent mb > 1.5x mkt warns of temporarily overpriced raw material

-- High-velocity raw Trade Goods subclasses: Cloth (5), Leather (6), Metal/Stone (7), Herb (9), Elemental (10), Inscription (16).
local RAW_TRADE_SUB = { [5] = true, [6] = true, [7] = true, [9] = true, [10] = true, [16] = true }
local CORE_TRADE_SUB = { [7] = true, [10] = true }
local CONSUMABLE_SUB = { [1] = true, [2] = true, [3] = true, [5] = true }

local enchMatSet
local function isEnchantConsumable(itemId)
    if not enchMatSet then
        enchMatSet = {}
        for _, rows in pairs(PF.Data.disenchantLoot or {}) do
            for _, r in ipairs(rows) do enchMatSet[r[1]] = true end
        end
        for target, convs in pairs(PF.Data.conversions or {}) do
            enchMatSet[target] = true
            for _, c in ipairs(convs) do enchMatSet[c[1]] = true end
        end
        for _, sc in pairs(PF.Data.scrolls or {}) do
            if sc[2] then enchMatSet[sc[2]] = true end
        end
    end
    return enchMatSet[itemId] == true
end

Market.AH_CUT = AH_CUT

-- Liquidity tier of an item: "A" (high velocity), "B" (moderate), "C" (illiquid / risky — valued by floor only).
function Market.Tier(itemId, recipeId)
    local info = itemId and PF.Data.items and PF.Data.items[itemId]
    if not info then return "C" end

    -- Crafted containers (e.g. Icy Prism, Brilliant Glass, Tarot) inherit liquidity from their loot.
    if PF.Data.containers and PF.Data.containers[itemId] then
        local cls = info[CLASS] or 0
        return cls == 0 and "A" or "B"
    end

    if info[BOUND] then return "C" end

    local quality = info[QUALITY] or 1
    local class = info[CLASS] or 0
    local sub = info[SUBCLASS] or 0
    local ilvl = info[ILVL] or 0
    local req = info[REQ_LVL] or 0

    -- Enchanting scrolls (from PF.Data.scrolls) & Item Enhancements (Eternal Belt Buckle, leg enchants, scopes).
    if recipeId and PF.Data.scrolls and PF.Data.scrolls[recipeId] then
        local yellow = Recipes.Thresholds(recipeId)
        return (yellow and yellow >= 375) and "A" or "B"
    end
    if class == 0 and sub == 6 then
        if ilvl >= 70 then return "A" end
        if ilvl >= 50 then return "B" end
        return "C"
    end

    -- Trade Goods: Tier A strictly for raw consumable materials (disenchant mats, ore/bars, herbs, cloth, leather,
    -- eternals, inks/vellums, WotLK cooking mats). Crafted rods and engineering parts never masquerade as Tier A.
    if class == 7 then
        if sub == 12 then
            return isEnchantConsumable(itemId) and "A" or "C"
        end
        if sub == 4 then -- Uncut Jewelcrafting gems / powders
            if quality >= 3 and ilvl >= 70 then return "A" end
            if quality >= 2 and ilvl >= 60 then return "B" end
            return "C"
        end
        if sub == 8 then -- Cooking meat / fish
            if ilvl >= 70 then return "A" end
            if ilvl >= 55 then return "B" end
            return "C"
        end
        if CORE_TRADE_SUB[sub] then return "A" end
        if RAW_TRADE_SUB[sub] then
            if ilvl >= 55 then return "A" end
            return "B"
        end
        -- Parts (1), Explosives (2), Devices (3), Other (11), Materials (13): Tier B at WotLK ilvl, else Tier C.
        return ilvl >= 70 and "B" or "C"
    end

    -- Cut gems: WotLK rare/epic/meta = Tier A, TBC rare/epic = Tier B, uncommon cut gems = Tier C (use for DE shuffles).
    if class == 3 then
        if quality >= 3 and ilvl >= 70 then return "A" end
        if quality >= 3 and ilvl >= 60 then return "B" end
        return "C"
    end

    -- Raid consumables (Potions, Elixirs, Flasks, Food).
    if class == 0 and CONSUMABLE_SUB[sub] then
        if ilvl >= 70 or req >= 70 then return "A" end
        if ilvl >= 55 or req >= 55 then return "B" end
        return "C"
    end

    -- Level-80 ammunition (arrows & bullets).
    if class == 6 then
        if req >= 75 or ilvl >= 75 then return "A" end
        if req >= 55 or ilvl >= 55 then return "B" end
        return "C"
    end

    -- Inscription glyphs.
    if class == 16 then return "B" end

    -- High-level bags (Frostweave Bag, Glacial Bag, Abyssal Bag, etc.).
    if class == 1 then
        return ilvl >= 65 and "B" or "C"
    end

    -- Darkmoon cards / quest tradeables.
    if class == 12 then return "B" end

    -- Equipment (Weapons & Armor): only level-80 BoE epics reach Tier B; all green/blue gear is strictly Tier C.
    if class == 2 or class == 4 then
        if quality >= 4 and ilvl >= 200 then return "B" end
        return "C"
    end

    return "C"
end

function Market.VendorSell(itemId)
    local info = itemId and PF.Data.items and PF.Data.items[itemId]
    return info and info[SELL] or 0
end

-- 24-hour faction AH deposit in copper (30% of merchant sell value).
function Market.Deposit24h(itemId)
    local sell = Market.VendorSell(itemId)
    return sell > 0 and math.floor(sell * DEPOSIT_24H + 0.5) or 0
end

-- Conservative auction sale valuation with anti-manipulation and thin-market checks.
-- info = { mb, mkt, mv, na, ts, source } (from Prices.MarketInfo), sales = { sold30d, avgSell } or nil.
-- Returns { gross, net, deposit, risk, flags, na, mb, mkt, sold30d } or nil when no auction price exists.
function Market.SellPrice(itemId, info, tier, now, sales)
    if not info then return nil end
    local mb = (info.mb and info.mb > 0) and info.mb or nil
    local mkt = (info.mkt and info.mkt > 0) and info.mkt or nil
    if not mb and not mkt then return nil end

    local flags, score = {}, tier == "A" and 0 or tier == "B" and 1 or 3
    local gross
    if mb and mkt then
        gross = math.min(mb, mkt)
        if mb > mkt * SPIKE_RATIO then
            table.insert(flags, "price_spike")
            score = score + 1
        elseif mb < mkt * CRASH_RATIO then
            table.insert(flags, "price_crash")
        end
    else
        gross = mb or mkt
        table.insert(flags, "single_source")
        score = score + 1
    end

    local na = info.na
    if na ~= nil and info.source == "tsm4" then
        if na <= 1 then
            table.insert(flags, "thin_market")
            score = score + 2
        elseif na <= 2 or (tier == "A" and na <= 3) then
            table.insert(flags, "thin_market")
            score = score + 1
        end
    end

    local staleDays = nil
    if now and info.ts and info.ts > 0 and (now - info.ts) > STALE_AGE then
        staleDays = math.floor((now - info.ts) / 86400)
        table.insert(flags, "stale_scan")
        score = score + 1
    end

    local sold30d = sales and sales.sold30d or nil
    if sold30d and sold30d >= 5 then
        score = math.max(0, score - 1)
    end

    local deposit = Market.Deposit24h(itemId)
    local afterCut = math.floor(gross * AH_CUT + 0.5)
    -- Tier A sells quickly (deposit refunded on sale); Tier B includes a 1-relist deposit buffer against costly BoEs.
    local net = tier == "B" and math.max(0, afterCut - deposit) or afterCut
    local risk = score >= 3 and "high" or score >= 1 and "med" or "low"

    return {
        gross = gross,
        net = net,
        deposit = deposit,
        risk = risk,
        flags = flags,
        na = na,
        mb = mb,
        mkt = mkt,
        staleDays = staleDays,
        sold30d = sold30d,
        avgSell = sales and sales.avgSell or nil,
    }
end

-- Conservative cost to acquire 1 unit of a reagent right now (merchant if cheaper, else minBuyout, else DBMarket).
-- Returns unitPrice, source ("merchant" | "auction" | "missing"), spiked.
function Market.BuyPrice(info, goodsPrice)
    local mb = info and info.mb and info.mb > 0 and info.mb or nil
    local mkt = info and info.mkt and info.mkt > 0 and info.mkt or nil
    local ah = mb or mkt
    if goodsPrice and goodsPrice > 0 and (not ah or goodsPrice <= ah) then
        return goodsPrice, "merchant", false
    end
    if ah then
        local spiked = mb ~= nil and mkt ~= nil and mb > mkt * BUY_SPIKE_RATIO
        return ah, "auction", spiked
    end
    return nil, "missing", false
end

-- Compact set of ~400-500 high-liquidity Tier A items recorded daily by Game/PriceHistory for Stage 2 analytics.
local trackedCache
function Market.TrackedItems()
    if trackedCache then return trackedCache end
    local set, list = {}, {}
    local function consider(id, recipeId)
        if not id or set[id] or not PF.Data.items[id] then return end
        if Market.Tier(id, recipeId) == "A" then
            set[id] = true
            table.insert(list, id)
        end
    end
    -- All disenchant outputs.
    for _, rows in pairs(PF.Data.disenchantLoot or {}) do
        for _, r in ipairs(rows) do consider(r[1]) end
    end
    -- All prospecting / milling / shatter inputs and outputs.
    local proc = PF.Data.processes or {}
    for _, group in ipairs({ proc.prosp, proc.mill }) do
        for src, entry in pairs(group or {}) do
            consider(src)
            for _, r in ipairs(entry.out or {}) do consider(r[1]) end
        end
    end
    for _, entry in pairs(proc.shatter or {}) do
        consider(entry.src)
        for _, r in ipairs(entry.out or {}) do consider(r[1]) end
    end
    -- Bag conversions (eternals, crystallized, essences, shards, scraps).
    for target, convs in pairs(PF.Data.conversions or {}) do
        consider(target)
        for _, c in ipairs(convs) do consider(c[1]) end
    end
    -- High-liquidity crafted products, reagents, and WotLK enchant scrolls.
    for id in pairs(PF.Data.recipes or {}) do
        local sc = PF.Data.scrolls and PF.Data.scrolls[id]
        if sc then
            consider(sc[1], id)
            consider(sc[2])
        else
            local prod = not Recipes.IsEnchant(id) and Recipes.Product(id)
            if prod then consider(prod, id) end
        end
        for reag in Recipes.Reagents(id) do consider(reag) end
    end
    table.sort(list)
    trackedCache = list
    return trackedCache
end

-- Risk rank helper for sorting/filtering: "low" = 1, "med" = 2, "high" = 3.
function Market.RiskRank(risk)
    return risk == "low" and 1 or risk == "med" and 2 or 3
end

-- Tier rank helper: "A" = 1, "B" = 2, "C" = 3.
function Market.TierRank(tier)
    return tier == "A" and 1 or tier == "B" and 2 or 3
end
