local _, PF = ...
local Recipes, Gather, Disenchant = PF.Engine.Recipes, PF.Engine.Gather, PF.Engine.Disenchant
local Market, Profit = PF.Engine.Market, PF.Engine.Profit
PF.Engine.Shuffles = {}
local Shuffles = PF.Engine.Shuffles

local AH_CUT, STACK = Market.AH_CUT, 20
local JC_LINE, ENCH_LINE, TAILOR_LINE, LW_LINE, BS_LINE, MINE_LINE, INSC_LINE, ALCH_LINE =
    755, 333, 197, 165, 164, 186, 773, 171

local function findHolder(characters, line, minSkill, wantSpec)
    local best
    for _, ch in ipairs(characters or {}) do
        local pr = ch.professions and ch.professions[line]
        if pr and pr[1] >= (minSkill or 1) then
            local hasSpec = wantSpec and ch.specs and ch.specs[wantSpec] or false
            local better = not best or (hasSpec and not best.hasSpec)
                or (hasSpec == best.hasSpec and ch.own and not best.own)
                or (hasSpec == best.hasSpec and ch.own == best.own and pr[1] > best.skill)
            if better then
                best = { name = ch.name, skill = pr[1], own = ch.own, remote = ch.remote, hasSpec = hasSpec }
            end
        end
    end
    return best
end

local function sameHolder(characters, lineA, skillA, lineB, skillB)
    for _, ch in ipairs(characters or {}) do
        local a, b = ch.professions and ch.professions[lineA], ch.professions and ch.professions[lineB]
        if a and a[1] >= (skillA or 1) and b and b[1] >= (skillB or 1) then
            return { name = ch.name, own = ch.own, remote = ch.remote }
        end
    end
end

local function matSalePrice(ctx, itemId)
    local sale = Market.SellPrice(itemId, ctx.priceInfo(itemId), Market.Tier(itemId), ctx.now)
    if sale and sale.gross > 0 then return sale.gross, false end
    return 0, true
end

local function buyCost(ctx, itemId)
    local info = ctx.priceInfo(itemId)
    local price, src, spiked = Market.BuyPrice(info, ctx.goodsPrice and ctx.goodsPrice(itemId))
    return price, src, spiked, info and info.na or nil
end

local function makeEntry(e)
    local count = math.max(1, e.inputCount or 1)
    local cost, rev = e.costStack or 0, e.revenueStack or 0
    local profit = rev - cost
    e.profitStack = profit
    e.profitUnit = math.floor(profit / count + 0.5)
    e.margin = cost > 0 and (profit / cost) or 0
    e.maxBuyUnit = e.maxBuyUnit or math.max(0, math.floor(rev / count))
    e.maxBuyStack = e.maxBuyUnit * count
    e.risk = (e.guessed or e.spiked or (e.na and e.na <= 2)) and "med" or "low"
    return e
end

-- Single-gem JC green recipes that craft a disenchantable item (used by Prospecting shuffle).
local jcDeIndex
local function getJcDeIndex()
    if jcDeIndex then return jcDeIndex end
    jcDeIndex = {}
    for _, rid in ipairs(Recipes.List(JC_LINE)) do
        local prod = not Recipes.IsEnchant(rid) and Recipes.Product(rid)
        if prod and not Recipes.Cooldown(rid) and Disenchant.Can(prod) and (PF.Data.items[prod][2] or 1) == 2 then
            local gemId, gemCnt, extras, totalRegs = nil, 0, {}, 0
            for item, cnt in Recipes.Reagents(rid) do
                totalRegs = totalRegs + 1
                if (PF.Data.items[item][3] or 0) == 3 and not gemId then
                    gemId, gemCnt = item, cnt
                else
                    table.insert(extras, { item = item, count = cnt })
                end
            end
            if gemId and totalRegs <= 3 then
                jcDeIndex[gemId] = jcDeIndex[gemId] or {}
                table.insert(jcDeIndex[gemId], { recipe = rid, product = prod, gemCount = gemCnt, extras = extras })
            end
        end
    end
    return jcDeIndex
end

local function bestGemExit(ctx, gemId, canEnch)
    local directGross, directGuess = matSalePrice(ctx, gemId)
    local best = { mode = "sell", net = math.floor(directGross * AH_CUT + 0.5), guessed = directGuess }
    if not canEnch then return best end
    local dePriceFn = function(m) return matSalePrice(ctx, m) end
    for _, cand in ipairs(getJcDeIndex()[gemId] or {}) do
        local deNet, _, deGuess, _, deSkill = Disenchant.ExpectedValue(cand.product, dePriceFn, AH_CUT)
        if deNet and deNet > 0 then
            local extraCost, extraGuess = 0, false
            for _, ex in ipairs(cand.extras) do
                local p = buyCost(ctx, ex.item)
                if p and p > 0 then extraCost = extraCost + p * ex.count else extraGuess = true end
            end
            local perGem = math.floor((deNet - extraCost) / cand.gemCount + 0.5)
            if not extraGuess and perGem > best.net then
                best = { mode = "de", net = perGem, guessed = deGuess, recipe = cand.recipe, deSkill = deSkill }
            end
        end
    end
    return best
end

-- 1. Prospecting shuffles (Ore -> Gems -> direct AH sale or JC craft -> Disenchant + Titanium Powder).
local function buildOreShuffles(ctx, characters, out)
    local enchHolder = findHolder(characters, ENCH_LINE, 1)
    for oreId, entry in pairs(PF.Data.processes and PF.Data.processes.prosp or {}) do
        local orePrice, _, spiked, na = buyCost(ctx, oreId)
        if orePrice and orePrice > 0 then
            local jcHolder = findHolder(characters, JC_LINE, entry.req)
            local revPer5, guessed, outputs, deRecipes, bestDeSkill = 0, false, {}, {}, 1
            for _, drop in ipairs(entry.out or {}) do
                local gemId, avgPer5 = drop[1], drop[2]
                if (PF.Data.items[gemId][3] or 0) == 3 then
                    local exit = bestGemExit(ctx, gemId, enchHolder ~= nil)
                    if exit.guessed then guessed = true end
                    revPer5 = revPer5 + exit.net * avgPer5
                    if exit.mode == "de" then
                        deRecipes[exit.recipe] = true
                        bestDeSkill = math.max(bestDeSkill, exit.deSkill or 1)
                    end
                    table.insert(outputs, {
                        item = gemId, avgPerStack = avgPer5 * 4, netEach = exit.net,
                        valueStack = math.floor(exit.net * avgPer5 * 4 + 0.5),
                        viaDe = exit.mode == "de", viaRecipe = exit.recipe,
                    })
                else
                    local gross, gu = matSalePrice(ctx, gemId)
                    local net = math.floor(gross * AH_CUT + 0.5)
                    if gu then guessed = true end
                    revPer5 = revPer5 + net * avgPer5
                    table.insert(outputs, {
                        item = gemId, avgPerStack = avgPer5 * 4, netEach = net,
                        valueStack = math.floor(net * avgPer5 * 4 + 0.5),
                    })
                end
            end
            local firstDe = next(deRecipes)
            local steps = { { kind = "prospect", line = JC_LINE, skill = entry.req, holder = jcHolder, item = oreId } }
            if firstDe then
                table.insert(steps, { kind = "craft", line = JC_LINE, skill = entry.req, holder = jcHolder, recipe = firstDe })
                table.insert(steps, { kind = "disenchant", line = ENCH_LINE, skill = bestDeSkill, holder = enchHolder })
            end
            table.sort(outputs, function(a, b) return a.valueStack > b.valueStack end)
            table.insert(out, makeEntry({
                id = "prosp:" .. oreId, category = "ore", kind = "prospect",
                inputItem = oreId, inputCount = STACK, inputUnitPrice = orePrice,
                costStack = orePrice * STACK, revenueStack = math.floor(revPer5 * 4 + 0.5),
                outputs = outputs, steps = steps,
                hasProfs = jcHolder ~= nil and (not firstDe or enchHolder ~= nil),
                sameChar = firstDe and sameHolder(characters, JC_LINE, entry.req, ENCH_LINE, bestDeSkill) or nil,
                spiked = spiked, guessed = guessed, na = na, queueRecipe = firstDe,
            }))
        end
    end
end

local function unwrapRaw(itemId)
    for _, c in ipairs(Gather.RecipeConversions(itemId)) do
        if c.line == TAILOR_LINE or c.line == LW_LINE or c.line == MINE_LINE then
            return c.src, c.need / c.made, c.recipe, c.line, c.skill
        end
    end
end

-- 2. Craft -> Disenchant shuffles for Tailoring, Leatherworking, and Blacksmithing.
local DE_PROFS = {
    { line = TAILOR_LINE, category = "cloth" },
    { line = LW_LINE, category = "leather" },
    { line = BS_LINE, category = "metal" },
}
local function buildCraftDeShuffles(ctx, characters, out)
    local dePriceFn = function(m) return matSalePrice(ctx, m) end
    local enchFallback = findHolder(characters, ENCH_LINE, 1)
    for _, def in ipairs(DE_PROFS) do
        local bestByKey = {}
        for _, rid in ipairs(Recipes.List(def.line)) do
            local prod = not Recipes.IsEnchant(rid) and Recipes.Product(rid)
            local qual = prod and (PF.Data.items[prod][2] or 1) or 0
            if prod and not Recipes.Cooldown(rid) and (qual == 2 or qual == 3) and Disenchant.Can(prod) then
                local deNet, _, deGuess, deBreak, deSkill = Disenchant.ExpectedValue(prod, dePriceFn, AH_CUT)
                if deNet and deNet > 0 and deBreak and #deBreak > 0 then
                    local regs, nonVendor = {}, {}
                    for item, cnt in Recipes.Reagents(rid) do
                        local goods = ctx.goodsPrice and ctx.goodsPrice(item) or nil
                        table.insert(regs, { item = item, count = cnt, goods = goods })
                        if not goods then table.insert(nonVendor, { item = item, count = cnt }) end
                    end
                    if #nonVendor == 1 then
                        local mainItem, mainCnt = nonVendor[1].item, nonVendor[1].count
                        local rawItem, ratio, midRecipe, midLine, midSkill = unwrapRaw(mainItem)
                        local inputItem, inputPerCraft = rawItem or mainItem, rawItem and (mainCnt * ratio) or mainCnt
                        local rawPrice, _, spiked, na = buyCost(ctx, inputItem)
                        local directMid = rawItem and buyCost(ctx, mainItem) or nil
                        if rawItem and directMid and directMid > 0 and (not rawPrice or directMid < rawPrice * ratio) then
                            inputItem, inputPerCraft, rawPrice = mainItem, mainCnt, directMid
                            midRecipe, midLine, midSkill = nil, nil, nil
                        end
                        local extraCost, extraBad = 0, false
                        for _, rg in ipairs(regs) do
                            if rg.item ~= mainItem then
                                local p = rg.goods or buyCost(ctx, rg.item)
                                if p and p > 0 then extraCost = extraCost + p * rg.count else extraBad = true end
                            end
                        end
                        if rawPrice and rawPrice > 0 and not extraBad and inputPerCraft > 0 then
                            local totalCost = math.floor(rawPrice * inputPerCraft + extraCost + 0.5)
                            local perUnit = (deNet - totalCost) / inputPerCraft
                            local primaryOut = deBreak[1].item
                            local key = inputItem .. ":" .. primaryOut
                            local prev = bestByKey[key]
                            if not prev or perUnit > prev.profitPerUnit then
                                local reqSkill = Recipes.Thresholds(rid) or 1
                                local craftH = findHolder(characters, def.line, reqSkill)
                                local midH = midLine and findHolder(characters, midLine, midSkill) or nil
                                local enchH = findHolder(characters, ENCH_LINE, deSkill) or enchFallback
                                local craftsPerStack = STACK / inputPerCraft
                                local steps, outputs = {}, {}
                                if midRecipe then
                                    table.insert(steps, { kind = "craft", line = midLine, skill = midSkill, holder = midH, recipe = midRecipe })
                                end
                                table.insert(steps, { kind = "craft", line = def.line, skill = reqSkill, holder = craftH, recipe = rid })
                                table.insert(steps, { kind = "disenchant", line = ENCH_LINE, skill = deSkill, holder = enchH })
                                for _, b in ipairs(deBreak) do
                                    table.insert(outputs, {
                                        item = b.item, avgPerStack = b.avg * craftsPerStack,
                                        netEach = math.floor(b.unit * AH_CUT + 0.5),
                                        valueStack = math.floor(b.value * AH_CUT * craftsPerStack + 0.5),
                                    })
                                end
                                bestByKey[key] = makeEntry({
                                    id = "de:" .. def.line .. ":" .. key, category = def.category, kind = "disenchant",
                                    inputItem = inputItem, inputCount = STACK, inputUnitPrice = rawPrice,
                                    primaryOut = primaryOut, craftRecipe = rid, craftProduct = prod,
                                    costStack = math.floor(totalCost * craftsPerStack + 0.5),
                                    revenueStack = math.floor(deNet * craftsPerStack + 0.5),
                                    maxBuyUnit = math.max(0, math.floor((deNet - extraCost) / inputPerCraft)),
                                    profitPerUnit = perUnit, outputs = outputs, steps = steps,
                                    hasProfs = craftH ~= nil and (not midLine or midH ~= nil) and enchH ~= nil and enchH.skill >= (deSkill or 1),
                                    sameChar = (not midLine or midLine == def.line) and sameHolder(characters, def.line, reqSkill, ENCH_LINE, deSkill) or nil,
                                    spiked = spiked, guessed = deGuess, na = na, queueRecipe = rid,
                                })
                            end
                        end
                    end
                end
            end
        end
        for _, entry in pairs(bestByKey) do
            if (PF.Data.items[entry.inputItem][6] or 0) >= 55 or entry.profitStack > 0 then table.insert(out, entry) end
        end
    end
end

-- 3. Milling shuffles (Herbs -> Pigments -> Inks).
local pigmentToInk
local function getPigmentToInk()
    if pigmentToInk then return pigmentToInk end
    pigmentToInk = {}
    for _, rid in ipairs(Recipes.List(INSC_LINE)) do
        local prod = not Recipes.IsEnchant(rid) and Recipes.Product(rid)
        if prod and not Recipes.Cooldown(rid) then
            local nextR = Recipes.Reagents(rid)
            local pig, need = nextR()
            if pig and not nextR() and PF.Data.gather and PF.Data.gather[pig] and PF.Data.gather[pig].mill then
                local minM, maxM = Recipes.Made(rid)
                pigmentToInk[pig] = { recipe = rid, ink = prod, need = need, made = (minM + maxM) / 2 }
            end
        end
    end
    return pigmentToInk
end

local function buildHerbShuffles(ctx, characters, out)
    local p2i, bestByPigment = getPigmentToInk(), {}
    for herbId, entry in pairs(PF.Data.processes and PF.Data.processes.mill or {}) do
        local herbPrice, _, spiked, na = buyCost(ctx, herbId)
        if herbPrice and herbPrice > 0 and entry.out and #entry.out > 0 then
            local inscH = findHolder(characters, INSC_LINE, entry.req)
            local revPer5, guessed, outputs, inkRecipe = 0, false, {}, nil
            for _, drop in ipairs(entry.out) do
                local pigId, avgPer5 = drop[1], drop[2]
                local pigGross, pigGu = matSalePrice(ctx, pigId)
                local bestNet, outItem, viaInk = math.floor(pigGross * AH_CUT + 0.5), pigId, false
                local conv = p2i[pigId]
                if conv then
                    local inkGross, inkGu = matSalePrice(ctx, conv.ink)
                    local inkPerPig = math.floor(inkGross * AH_CUT * conv.made / conv.need + 0.5)
                    if inkPerPig > bestNet and not inkGu then
                        bestNet, outItem, viaInk, pigGu = inkPerPig, conv.ink, true, false
                        inkRecipe = inkRecipe or conv.recipe
                    end
                end
                if pigGu then guessed = true end
                revPer5 = revPer5 + bestNet * avgPer5
                table.insert(outputs, {
                    item = outItem,
                    avgPerStack = viaInk and (avgPer5 * 4 * conv.made / conv.need) or (avgPer5 * 4),
                    netEach = viaInk and math.floor(bestNet * conv.need / conv.made + 0.5) or bestNet,
                    valueStack = math.floor(bestNet * avgPer5 * 4 + 0.5),
                })
            end
            local ilvl = PF.Data.items[herbId][6] or 0
            local key = ilvl >= 70 and ("wotlk:" .. herbId) or ("pig:" .. entry.out[1][1])
            local revStack = math.floor(revPer5 * 4 + 0.5)
            local prev = bestByPigment[key]
            if not prev or (revStack - herbPrice * STACK) > prev.profitStack then
                local steps = { { kind = "mill", line = INSC_LINE, skill = entry.req, holder = inscH, item = herbId } }
                if inkRecipe then table.insert(steps, { kind = "craft", line = INSC_LINE, skill = entry.req, holder = inscH, recipe = inkRecipe }) end
                table.sort(outputs, function(a, b) return a.valueStack > b.valueStack end)
                bestByPigment[key] = makeEntry({
                    id = "mill:" .. herbId, category = "herb", kind = "mill",
                    inputItem = herbId, inputCount = STACK, inputUnitPrice = herbPrice,
                    costStack = herbPrice * STACK, revenueStack = revStack,
                    outputs = outputs, steps = steps, hasProfs = inscH ~= nil,
                    spiked = spiked, guessed = guessed, na = na, queueRecipe = inkRecipe,
                })
            end
        end
    end
    for _, e in pairs(bestByPigment) do table.insert(out, e) end
end

-- 4. Shatters, Bag Conversions, Single-Reagent Profession Conversions (incl. Transmute: Titanium) & Dalaran Swaps.
local function buildConvertShuffles(ctx, characters, out)
    for rid, entry in pairs(PF.Data.processes and PF.Data.processes.shatter or {}) do
        local srcPrice, _, spiked, na = buyCost(ctx, entry.src)
        if srcPrice and srcPrice > 0 then
            local line, reqSkill = Recipes.Profession(rid), Recipes.Thresholds(rid) or 1
            local holder, rev1, guessed, outputs = findHolder(characters, line, reqSkill), 0, false, {}
            for _, d in ipairs(entry.out) do
                local gross, gu = matSalePrice(ctx, d[1])
                local net = math.floor(gross * AH_CUT + 0.5)
                if gu then guessed = true end
                rev1 = rev1 + net * d[2]
                table.insert(outputs, { item = d[1], avgPerStack = d[2] * 10, netEach = net, valueStack = math.floor(net * d[2] * 10 + 0.5) })
            end
            table.insert(out, makeEntry({
                id = "shatter:" .. rid, category = "convert", kind = "shatter",
                inputItem = entry.src, inputCount = entry.count * 10, inputUnitPrice = srcPrice,
                costStack = srcPrice * entry.count * 10, revenueStack = math.floor(rev1 * 10 + 0.5),
                outputs = outputs, steps = { { kind = "craft", line = line, skill = reqSkill, holder = holder, recipe = rid } },
                hasProfs = holder ~= nil, spiked = spiked, guessed = guessed, na = na, queueRecipe = rid,
            }))
        end
    end

    for target, convs in pairs(PF.Data.conversions or {}) do
        local outGross, outGu = matSalePrice(ctx, target)
        if outGross > 0 and not outGu then
            local outNet = math.floor(outGross * AH_CUT + 0.5)
            for _, c in ipairs(convs) do
                local src, srcCnt, outCnt = c[1], c[2], c[3]
                local srcPrice, _, spiked = buyCost(ctx, src)
                if srcPrice and srcPrice > 0 then
                    local costBatch, revBatch = srcPrice * srcCnt, outNet * outCnt
                    if revBatch > costBatch or (PF.Data.items[target][6] or 0) >= 70 then
                        table.insert(out, makeEntry({
                            id = "bag:" .. src .. ":" .. target, category = "convert", kind = srcCnt > outCnt and "join" or "split",
                            inputItem = src, inputCount = srcCnt, inputUnitPrice = srcPrice,
                            costStack = costBatch, revenueStack = revBatch,
                            outputs = { { item = target, avgPerStack = outCnt, netEach = outNet, valueStack = revBatch } },
                            steps = { { kind = "bag", item = src, target = target, srcCount = srcCnt, outCount = outCnt } },
                            hasProfs = true, spiked = spiked,
                        }))
                    end
                end
            end
        end
    end

    local seenRec = {}
    for _, target in ipairs(Market.TrackedItems()) do
        if Market.Tier(target) == "A" then
            for _, c in ipairs(Gather.RecipeConversions(target)) do
                if not seenRec[c.recipe] then
                    seenRec[c.recipe] = true
                    local srcPrice, _, spiked = buyCost(ctx, c.src)
                    local outGross, outGu = matSalePrice(ctx, target)
                    if srcPrice and srcPrice > 0 and outGross > 0 and not outGu then
                        local p = PF.Data.specProcs and PF.Data.specProcs[c.recipe]
                        local wantSpec = p and p[1] or nil
                        local holder = findHolder(characters, c.line, c.skill, wantSpec)
                        local procMult = Profit.ProcMultiplier(c.recipe, holder and holder.hasSpec and { [wantSpec] = true } or nil)
                        local expectedOut = c.made * procMult
                        local outNet = math.floor(outGross * AH_CUT + 0.5)
                        local costBatch, revBatch = srcPrice * c.need, math.floor(outNet * expectedOut + 0.5)
                        local ilvl = PF.Data.items[target][6] or 0
                        if revBatch > costBatch or (ilvl >= 70 and (c.line == ALCH_LINE or c.line == MINE_LINE)) then
                            table.insert(out, makeEntry({
                                id = "rconv:" .. c.recipe, category = "convert", kind = "convert",
                                inputItem = c.src, inputCount = c.need, inputUnitPrice = srcPrice,
                                costStack = costBatch, revenueStack = revBatch,
                                procMult = procMult, procSpec = (holder and holder.hasSpec) and wantSpec or nil,
                                outputs = { { item = target, avgPerStack = expectedOut, netEach = outNet, valueStack = revBatch } },
                                steps = { { kind = "craft", line = c.line, skill = c.skill, holder = holder, recipe = c.recipe } },
                                hasProfs = holder ~= nil, spiked = spiked, queueRecipe = c.recipe,
                            }))
                        end
                    end
                end
            end
        end
    end

    for target, g in pairs(PF.Data.gather or {}) do
        if g.swap and #g.swap > 0 then
            local outGross, outGu = matSalePrice(ctx, target)
            if outGross > 0 and not outGu then
                local outNet, quality = math.floor(outGross * AH_CUT + 0.5), PF.Data.items[target][2] or 1
                for _, sw in ipairs(g.swap) do
                    local src, srcCnt, place = sw[1], sw[2], sw[3]
                    local srcPrice, _, spiked = buyCost(ctx, src)
                    if srcPrice and srcPrice > 0 then
                        local costBatch = srcPrice * srcCnt
                        if outNet > costBatch or quality >= 3 then
                            table.insert(out, makeEntry({
                                id = "swap:" .. src .. ":" .. target, category = "convert", kind = "swap",
                                inputItem = src, inputCount = srcCnt, inputUnitPrice = srcPrice,
                                costStack = costBatch, revenueStack = outNet,
                                outputs = { { item = target, avgPerStack = 1, netEach = outNet, valueStack = outNet } },
                                steps = { { kind = "swap", item = src, target = target, count = srcCnt, place = place } },
                                hasProfs = true, spiked = spiked,
                            }))
                        end
                    end
                end
            end
        end
    end
end

-- Scans all shuffles and conversions, filtering by category, owned professions, and positive profit.
function Shuffles.Scan(ctx, characters, filters)
    filters = filters or {}
    local cat, all, out = filters.category or "all", {}, {}
    if cat == "all" or cat == "ore" then buildOreShuffles(ctx, characters, all) end
    if cat == "all" or cat == "cloth" or cat == "leather" or cat == "metal" then buildCraftDeShuffles(ctx, characters, all) end
    if cat == "all" or cat == "herb" then buildHerbShuffles(ctx, characters, all) end
    if cat == "all" or cat == "convert" then buildConvertShuffles(ctx, characters, all) end
    for _, s in ipairs(all) do
        if (cat == "all" or s.category == cat)
            and (not filters.onlyMyProfs or s.hasProfs)
            and (not filters.positiveOnly or s.profitStack > 0) then
            table.insert(out, s)
        end
    end
    table.sort(out, function(a, b)
        if a.profitStack ~= b.profitStack then return a.profitStack > b.profitStack end
        if a.margin ~= b.margin then return a.margin > b.margin end
        return a.id < b.id
    end)
    return out
end
