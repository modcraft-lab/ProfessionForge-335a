local _, PF = ...
PF.Engine.Disenchant = {}
local Disenchant = PF.Engine.Disenchant

local AH_CUT = 0.95

-- Returns (disenchantId, reqEnchantingSkill) when `itemId` can be disenchanted, or nil.
function Disenchant.Can(itemId)
    local entry = itemId and PF.Data.disenchantItem and PF.Data.disenchantItem[itemId]
    if not entry then return nil, nil end
    return entry[1], entry[2]
end

-- Exact disenchant loot table for `itemId`: { { item, prob, min, max, avg }, ... }, reqSkill.
function Disenchant.Loot(itemId)
    local deId, reqSkill = Disenchant.Can(itemId)
    if not deId then return nil, nil end
    local raw = PF.Data.disenchantLoot and PF.Data.disenchantLoot[deId]
    if not raw then return nil, nil end
    local out = {}
    for i, r in ipairs(raw) do
        local minC, maxC = r[3], r[4]
        out[i] = {
            item = r[1],
            prob = r[2],
            min = minC,
            max = maxC,
            avg = r[2] * (minC + maxC) / 2,
        }
    end
    return out, reqSkill
end

-- Expected disenchant value of `itemId`.
-- priceFn(matItemId) -> unitPrice, guessed.
-- Returns netCopper, grossCopper, guessed, breakdown, reqSkill (or nil if not disenchantable).
function Disenchant.ExpectedValue(itemId, priceFn, cut)
    local loot, reqSkill = Disenchant.Loot(itemId)
    if not loot then return nil end
    local gross, guessed, breakdown = 0, false, {}
    for _, row in ipairs(loot) do
        local unit, isGuess = priceFn(row.item)
        unit = (unit and unit > 0) and unit or 0
        if unit == 0 or isGuess then guessed = true end
        local part = row.avg * unit
        gross = gross + part
        table.insert(breakdown, {
            item = row.item,
            prob = row.prob,
            min = row.min,
            max = row.max,
            avg = row.avg,
            unit = unit,
            value = part,
            guessed = (unit == 0 or isGuess) and true or false,
        })
    end
    local factor = cut ~= nil and cut or AH_CUT
    local grossInt = math.floor(gross + 0.5)
    local netInt = math.floor(gross * factor + 0.5)
    return netInt, grossInt, guessed, breakdown, reqSkill
end

-- Expected loot table for crafted container items (e.g. Icy Prism, Brilliant Glass, Darkmoon Tarot).
function Disenchant.ContainerLoot(itemId)
    return itemId and PF.Data.containers and PF.Data.containers[itemId] or nil
end

-- Expected net/gross auction value of opening crafted container `itemId`.
function Disenchant.ContainerValue(itemId, priceFn, cut)
    local loot = Disenchant.ContainerLoot(itemId)
    if not loot then return nil end
    local gross, guessed, breakdown = 0, false, {}
    for _, row in ipairs(loot) do
        local matId, avg = row[1], row[2]
        local unit, isGuess = priceFn(matId)
        unit = (unit and unit > 0) and unit or 0
        if unit == 0 or isGuess then guessed = true end
        local part = avg * unit
        gross = gross + part
        table.insert(breakdown, {
            item = matId,
            avg = avg,
            unit = unit,
            value = part,
            guessed = (unit == 0 or isGuess) and true or false,
        })
    end
    local factor = cut ~= nil and cut or AH_CUT
    local grossInt = math.floor(gross + 0.5)
    local netInt = math.floor(gross * factor + 0.5)
    return netInt, grossInt, guessed, breakdown
end
