local _, PF = ...
local Recipes, Disenchant, Market = PF.Engine.Recipes, PF.Engine.Disenchant, PF.Engine.Market
PF.Engine.Profit = {}
local Profit = PF.Engine.Profit

local TRANSMUTE_GROUP = "transmute"
local MIN_INDIVIDUAL_CD_SKILL = 350 -- TBC/WotLK long cooldowns (Icy Prism, Brilliant Glass, Glacial Bag, Void Sphere, Research)

-- Exact AzerothCore skill_extra_item_template proc multiplier:
--   p >= 1: 1 + maxExtra (Tailoring x2)
--   0 < p < 1: 1 + sum_{k=1..maxExtra} p^k = 1 + p*(1 - p^maxExtra)/(1 - p) (Alchemy ~1.19x / ~1.205x)
-- Returns (multiplier, specId, active).
function Profit.ProcMultiplier(recipeId, activeSpecs)
    local p = recipeId and PF.Data.specProcs and PF.Data.specProcs[recipeId]
    if not p then return 1, nil, false end
    local specId, chancePct, maxExtra = p[1], p[2], p[3]
    if not (activeSpecs and activeSpecs[specId]) then
        return 1, specId, false
    end
    if chancePct >= 100 then
        return 1 + maxExtra, specId, true
    end
    local prob = chancePct / 100
    if prob <= 0 then return 1, specId, false end
    local extra = prob * (1 - (prob ^ maxExtra)) / (1 - prob)
    return 1 + extra, specId, true
end

local function addFlag(flags, flag)
    for _, f in ipairs(flags) do
        if f == flag then return end
    end
    table.insert(flags, flag)
end

local function makeMatPriceFn(ctx)
    return function(matId)
        local info = ctx.priceInfo(matId)
        local tier = Market.Tier(matId)
        local sale = Market.SellPrice(matId, info, tier, ctx.now)
        if sale and sale.gross > 0 then
            return sale.gross, false
        end
        local fb = ctx.fallbackPrice and ctx.fallbackPrice(matId) or 0
        return fb, true
    end
end

-- Evaluates one recipe for crafting profit, liquidity tier, risk, proc bonus, DE floor and max buy prices.
-- ctx = { now, priceInfo(item), salesInfo(item), goodsPrice(item), fallbackPrice(item),
--         activeSpecs = { [specId] = true }, knows(id), altCrafters(id), includeRisky }
function Profit.EvaluateRecipe(recipeId, ctx)
    if not recipeId or not PF.Data.recipes[recipeId] then return nil end
    local scroll = PF.Data.scrolls and PF.Data.scrolls[recipeId]
    local product, vellum
    if scroll then
        product, vellum = scroll[1], scroll[2]
    elseif not Recipes.IsEnchant(recipeId) then
        product = Recipes.Product(recipeId)
    end
    if not product or not PF.Data.items[product] then return nil end

    local line = Recipes.Profession(recipeId)
    local minM, maxM = Recipes.Made(recipeId)
    local baseMade = (minM + maxM) / 2
    local procMult, procSpec, procActive = Profit.ProcMultiplier(recipeId, ctx.activeSpecs)
    local expectedMade = baseMade * procMult

    -- Reagent cost calculation (includes required Vellum for Enchanting scrolls).
    local cost, guessed, anySpiked, reagents = 0, false, false, {}
    local function addReagent(itemId, count, isVellum)
        local info = ctx.priceInfo(itemId)
        local goods = ctx.goodsPrice and ctx.goodsPrice(itemId) or nil
        local unit, src, spiked = Market.BuyPrice(info, goods)
        local isGuess = false
        if not unit then
            unit = ctx.fallbackPrice and ctx.fallbackPrice(itemId) or 0
            src, isGuess = "guess", true
        end
        local total = unit * count
        cost = cost + total
        if isGuess then guessed = true end
        if spiked then anySpiked = true end
        table.insert(reagents, {
            item = itemId,
            count = count,
            unit = unit,
            total = total,
            source = src,
            spiked = spiked,
            guessed = isGuess,
            isVellum = isVellum or false,
        })
    end
    for itemId, count in Recipes.Reagents(recipeId) do addReagent(itemId, count, false) end
    if vellum then addReagent(vellum, 1, true) end

    -- Product valuation: containers (Icy Prism), DE floor for Tier C, conservative SellPrice for Tier A/B.
    local tier = Market.Tier(product, recipeId)
    local vendorEach = Market.VendorSell(product)
    local matPriceFn = makeMatPriceFn(ctx)
    local deNet, deGross, deGuessed, deBreakdown, deSkill = Disenchant.ExpectedValue(product, matPriceFn, Market.AH_CUT)
    local isContainer = Disenchant.ContainerLoot(product) ~= nil
    local revenueEach, grossEach, deposit, bestExit, risk, flags, sales, na, staleDays, contBreakdown

    if isContainer then
        local cNet, cGross, cGuess, cBreak = Disenchant.ContainerValue(product, matPriceFn, Market.AH_CUT)
        if not cNet or cNet <= 0 then return nil end
        revenueEach, grossEach, deposit = cNet, cGross, 0
        bestExit, risk, flags = "open", cGuess and "med" or "low", {}
        if cGuess then addFlag(flags, "guessed_output") end
        contBreakdown = cBreak
    else
        local info = ctx.priceInfo(product)
        sales = ctx.salesInfo and ctx.salesInfo(product) or nil
        local sale = Market.SellPrice(product, info, tier, ctx.now, sales)
        na = sale and sale.na or (info and info.na or nil)
        staleDays = sale and sale.staleDays or nil
        local floorVal = math.max(vendorEach, deNet or 0)
        local floorExit = (deNet and deNet > vendorEach) and "disenchant" or "vendor"

        if tier == "C" and not ctx.includeRisky then
            if floorVal <= 0 then return nil end
            revenueEach, grossEach, deposit = floorVal, floorExit == "disenchant" and (deGross or floorVal) or vendorEach, 0
            bestExit = floorExit
            flags = { floorExit == "disenchant" and "floor_de" or "floor_vendor" }
            risk = (floorExit == "disenchant" and deGuessed) and "med" or "low"
        elseif tier == "C" then
            -- Risky Tier C mode: show AH sale when higher than floor, but always mark high risk + floor reference.
            if sale and sale.net > floorVal then
                revenueEach, grossEach, deposit = sale.net, sale.gross, sale.deposit
                bestExit, risk, flags = "auction", "high", sale.flags
                addFlag(flags, "illiquid_tier_c")
            elseif floorVal > 0 then
                revenueEach, grossEach, deposit = floorVal, floorExit == "disenchant" and (deGross or floorVal) or vendorEach, 0
                bestExit = floorExit
                flags = { floorExit == "disenchant" and "floor_de" or "floor_vendor" }
                risk = (floorExit == "disenchant" and deGuessed) and "med" or "low"
            else
                return nil
            end
        else
            -- Tier A / Tier B: conservative auction sale, or DE if disenchanting beats selling.
            if deNet and (not sale or deNet > sale.net) then
                revenueEach, grossEach, deposit = deNet, deGross or deNet, 0
                bestExit = "disenchant"
                flags = { "floor_de" }
                risk = deGuessed and "med" or "low"
            elseif sale then
                revenueEach, grossEach, deposit = sale.net, sale.gross, sale.deposit
                bestExit, risk, flags = "auction", sale.risk, sale.flags
            elseif floorVal > 0 then
                revenueEach, grossEach, deposit = floorVal, vendorEach, 0
                bestExit = floorExit
                flags = { floorExit == "disenchant" and "floor_de" or "floor_vendor" }
                risk = "med"
            else
                return nil
            end
        end
    end

    if guessed then
        addFlag(flags, "guessed_reagent")
        if risk == "low" then risk = "med" end
    end
    if anySpiked then addFlag(flags, "reagent_spike") end

    local revenue = math.floor(revenueEach * expectedMade + 0.5)
    local profit = revenue - cost
    local margin = cost > 0 and (profit / cost) or 0

    -- Break-even max buy price for each reagent (holding other reagent prices constant).
    for _, r in ipairs(reagents) do
        local otherCost = cost - r.total
        local maxTotal = revenue - otherCost
        r.maxBuy = (r.count > 0 and maxTotal > 0) and math.floor(maxTotal / r.count) or 0
        r.maxBuyStack = r.maxBuy * 20
    end

    local known = ctx.knows and ctx.knows(recipeId) or false
    local altCrafters = ctx.altCrafters and ctx.altCrafters(recipeId) or nil

    return {
        recipe = recipeId,
        line = line,
        product = product,
        vellum = vellum,
        tier = tier,
        risk = risk,
        flags = flags,
        bestExit = bestExit,
        cost = cost,
        revenue = revenue,
        grossEach = grossEach,
        revenueEach = revenueEach,
        deposit = deposit or 0,
        profit = profit,
        margin = margin,
        expectedMade = expectedMade,
        baseMade = baseMade,
        procMult = procMult,
        procSpec = procSpec,
        procActive = procActive,
        deNet = deNet,
        deSkill = deSkill,
        deBreakdown = deBreakdown,
        contBreakdown = contBreakdown,
        vendorEach = vendorEach,
        floorValue = math.max(vendorEach, deNet or 0),
        reagents = reagents,
        guessed = guessed,
        na = na,
        staleDays = staleDays,
        sales = sales,
        known = known,
        altCrafters = altCrafters,
        cooldown = Recipes.Cooldown(recipeId),
    }
end

local function specSetForProf(characters, line)
    local set = {}
    for _, ch in ipairs(characters or {}) do
        if ch.professions and ch.professions[line] and ch.specs then
            for spId in pairs(ch.specs) do set[spId] = true end
        end
    end
    return set
end

local function knowsAny(characters, recipeId)
    local list = {}
    for _, ch in ipairs(characters or {}) do
        if ch.known and ch.known[recipeId] then
            table.insert(list, { name = ch.name, own = ch.own, remote = ch.remote })
        end
    end
    return list
end

-- Scans crafting recipes across the chosen scope and filters.
-- filters = { scope = "current"|"mine"|"all", line, maxTier = "A"|"B"|"C", knownOnly, positiveOnly, query, sortBy, textOf }
function Profit.ScanCrafting(ctx, characters, filters)
    filters = filters or {}
    local scope = filters.scope or "mine"
    local maxTier = filters.maxTier or "B"
    local knownOnly = filters.knownOnly ~= false
    local positiveOnly = filters.positiveOnly == true
    local query = (filters.query or ""):match("^%s*(.-)%s*$")
    local sortBy = filters.sortBy or "profit"

    local lines = {}
    if scope == "current" and filters.line and PF.Data.professions[filters.line] then
        lines[filters.line] = true
    elseif scope == "all" then
        for line in pairs(PF.Data.professions) do lines[line] = true end
    else
        for _, ch in ipairs(characters or {}) do
            for line in pairs(ch.professions or {}) do
                if PF.Data.professions[line] then lines[line] = true end
            end
        end
        if next(lines) == nil and filters.line and PF.Data.professions[filters.line] then
            lines[filters.line] = true
        end
    end

    local words = {}
    for w in query:gmatch("%S+") do table.insert(words, w) end
    local maxRank = Market.TierRank(maxTier)
    local results = {}

    for line in pairs(lines) do
        local lineSpecs = specSetForProf(characters, line)
        local evalCtx = {
            now = ctx.now,
            priceInfo = ctx.priceInfo,
            salesInfo = ctx.salesInfo,
            goodsPrice = ctx.goodsPrice,
            fallbackPrice = ctx.fallbackPrice,
            activeSpecs = lineSpecs,
            knows = ctx.knows,
            altCrafters = function(id) return knowsAny(characters, id) end,
            includeRisky = maxTier == "C",
        }
        for _, id in ipairs(Recipes.List(line)) do
            local ok = true
            if #words > 0 and filters.textOf then
                local hay = filters.textOf(id)
                for _, w in ipairs(words) do
                    if not hay:find(w, 1, true) then ok = false; break end
                end
            end
            if ok then
                local knownHere = ctx.knows and ctx.knows(id) or false
                local crafters = knowsAny(characters, id)
                local anyKnown = knownHere or #crafters > 0
                if not knownOnly or anyKnown then
                    local ev = Profit.EvaluateRecipe(id, evalCtx)
                    if ev then
                        local tRank = Market.TierRank(ev.tier)
                        local passTier = tRank <= maxRank or (ev.bestExit == "disenchant" and ev.profit > 0)
                        if passTier and (not positiveOnly or ev.profit > 0) then
                            ev.anyKnown = anyKnown
                            table.insert(results, ev)
                        end
                    end
                end
            end
        end
    end

    table.sort(results, function(a, b)
        if sortBy == "margin" then
            if a.margin ~= b.margin then return a.margin > b.margin end
            if a.profit ~= b.profit then return a.profit > b.profit end
        else
            if a.profit ~= b.profit then return a.profit > b.profit end
            if a.margin ~= b.margin then return a.margin > b.margin end
        end
        if a.tier ~= b.tier then return a.tier < b.tier end
        return a.recipe < b.recipe
    end)
    return results
end

local function cdStatus(char, key, now)
    local entry = char.cooldowns and char.cooldowns[key]
    if not entry then return true, 0, 0, false end
    local readyAt = entry.readyAt or 0
    local rem = math.max(0, readyAt - (now or 0))
    return rem == 0, rem, readyAt, true
end

local function primarySpecForLine(char, line)
    if not (char.specs and PF.Data.specs and PF.Data.specs[line]) then return nil end
    for _, sp in ipairs(PF.Data.specs[line]) do
        if char.specs[sp.id] then return sp.id end
    end
    return nil
end

-- Scans daily/long profession cooldowns across all characters (own + alts + synced accounts).
-- filters = { onlyReady, includeUnlearned, onlyOwn }
function Profit.ScanCooldowns(ctx, characters, filters)
    filters = filters or {}
    local now = ctx.now or 0
    local out = {}

    for _, ch in ipairs(characters or {}) do
        if not filters.onlyOwn or ch.own then
            local profs = ch.professions or {}
            local hasKnownMap = ch.known ~= nil and next(ch.known) ~= nil
            local evalCtx = {
                now = now,
                priceInfo = ctx.priceInfo,
                salesInfo = ctx.salesInfo,
                goodsPrice = ctx.goodsPrice,
                fallbackPrice = ctx.fallbackPrice,
                activeSpecs = ch.specs or {},
                knows = function(id) return ch.known and ch.known[id] or false end,
                includeRisky = false,
            }

            -- 1. Alchemy shared 20h Transmutation cooldown: pick the best profitable transmute for this character.
            local alch = profs[171]
            if alch and alch[1] >= 300 then
                local candidates = {}
                for _, id in ipairs(Recipes.LongCooldowns(171)) do
                    if Recipes.CooldownGroup(id) == TRANSMUTE_GROUP then
                        local known = ch.known and ch.known[id] or false
                        local yellow = Recipes.Thresholds(id)
                        local eligible = known or (not hasKnownMap and (yellow or 999) <= alch[1] + 25) or filters.includeUnlearned
                        if eligible then
                            local ev = Profit.EvaluateRecipe(id, evalCtx)
                            if ev then
                                ev.known = known
                                table.insert(candidates, ev)
                            end
                        end
                    end
                end
                table.sort(candidates, function(a, b)
                    if a.known ~= b.known and not filters.includeUnlearned then return a.known end
                    if a.profit ~= b.profit then return a.profit > b.profit end
                    return a.recipe < b.recipe
                end)
                local best = candidates[1]
                if best then
                    local ready, rem, readyAt, tracked = cdStatus(ch, TRANSMUTE_GROUP, now)
                    if not filters.onlyReady or ready then
                        local topAlts = {}
                        for i = 2, math.min(#candidates, 5) do table.insert(topAlts, candidates[i]) end
                        table.insert(out, {
                            charName = ch.name, own = ch.own, remote = ch.remote,
                            line = 171, skill = alch[1], specId = primarySpecForLine(ch, 171),
                            recipe = best.recipe, group = TRANSMUTE_GROUP,
                            ready = ready, remaining = rem, readyAt = readyAt, tracked = tracked,
                            known = best.known, eval = best, topAlts = topAlts,
                            profit = best.profit, cost = best.cost, revenue = best.revenue,
                        })
                    end
                end
            end

            -- 2. Individual long-CD crafts & research spells across all learned professions (no hardcoded recipe IDs).
            for line, pr in pairs(profs) do
                if pr[1] >= MIN_INDIVIDUAL_CD_SKILL then
                    for _, rid in ipairs(Recipes.LongCooldowns(line)) do
                        if Recipes.CooldownGroup(rid) ~= TRANSMUTE_GROUP then
                            local product = not Recipes.IsEnchant(rid) and Recipes.Product(rid) or nil
                            local known = ch.known and ch.known[rid] or false
                            local ready, rem, readyAt, tracked = cdStatus(ch, rid, now)
                            if not product then
                                -- Research cooldown (Alchemy / Inscription discovery): track readiness without claiming gold profit.
                                if (known or tracked) and (not filters.onlyReady or ready) then
                                    table.insert(out, {
                                        charName = ch.name, own = ch.own, remote = ch.remote,
                                        line = line, skill = pr[1], specId = primarySpecForLine(ch, line),
                                        recipe = rid, group = rid,
                                        ready = ready, remaining = rem, readyAt = readyAt, tracked = tracked,
                                        known = known, research = true,
                                        profit = nil, cost = 0, revenue = 0,
                                    })
                                end
                            else
                                local yellow = Recipes.Thresholds(rid) or 1
                                local isWotlk = yellow >= 425
                                local eligible = known
                                    or (isWotlk and pr[1] >= yellow - 25 and (not hasKnownMap or filters.includeUnlearned))
                                    or (filters.includeUnlearned and yellow >= MIN_INDIVIDUAL_CD_SKILL and pr[1] >= yellow - 25)
                                if eligible then
                                    local ev = Profit.EvaluateRecipe(rid, evalCtx)
                                    -- Always show WotLK long CDs (Icy Prism, Glacial Bag); hide unprofitable old TBC CDs (Brilliant Glass, Void Sphere).
                                    if ev and (isWotlk or ev.profit > 0) and (not filters.onlyReady or ready) then
                                        table.insert(out, {
                                            charName = ch.name, own = ch.own, remote = ch.remote,
                                            line = line, skill = pr[1], specId = primarySpecForLine(ch, line),
                                            recipe = rid, group = rid,
                                            ready = ready, remaining = rem, readyAt = readyAt, tracked = tracked,
                                            known = known, eval = ev,
                                            profit = ev.profit, cost = ev.cost, revenue = ev.revenue,
                                        })
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    table.sort(out, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        local ra, rb = a.research == true, b.research == true
        if ra ~= rb then return not ra end
        if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
        if a.own ~= b.own then return a.own end
        if a.charName ~= b.charName then return a.charName < b.charName end
        return a.recipe < b.recipe
    end)
    return out
end
