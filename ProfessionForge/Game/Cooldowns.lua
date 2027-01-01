local _, PF = ...
local Core, Recipes, TradeSkill = PF.Core, PF.Engine.Recipes, PF.Game.TradeSkill
PF.Game.Cooldowns = {}
local Cooldowns = PF.Game.Cooldowns

-- Tracks learned long profession cooldowns (>= 1h, e.g. Alchemy Transmutations, Icy Prism, Glacial Bag,
-- Research) per character via GetTradeSkillCooldown + UNIT_SPELLCAST_SUCCEEDED, with zero idle OnUpdate cost.

local ARM_WINDOW = 1800 -- arm an exact 1-shot Core.After timer only when a cooldown is within 30 minutes
local spellMap          -- [localized spell name] = recipeID (for all 47 long-CD recipes)
local armedAt = 0

local function store()
    if not Core.char then return nil end
    Core.char.cooldowns = Core.char.cooldowns or {}
    return Core.char.cooldowns
end

local function ensureSpellMap()
    if spellMap then return spellMap end
    spellMap = {}
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(Recipes.LongCooldowns(line)) do
            local name = GetSpellInfo(id)
            if name and not spellMap[name] then spellMap[name] = id end
        end
    end
    return spellMap
end

local checkAndArm

local function armNext(soonest)
    local now = time()
    if not soonest or soonest <= now then return end
    local wait = math.min(soonest - now + 1, ARM_WINDOW)
    local targetAt = now + wait
    if armedAt > now and armedAt <= targetAt then return end
    armedAt = targetAt
    Core.After(wait, function()
        armedAt = 0
        checkAndArm()
    end)
end

local function syncStorage()
    local Storage = PF.Game.Storage
    if Storage and Storage.SaveOwnCooldowns then Storage.SaveOwnCooldowns(store()) end
end

checkAndArm = function()
    local db = store()
    if not db then return end
    local now = time()
    local readyList, soonest = {}, nil
    local changed = false
    for key, entry in pairs(db) do
        local readyAt = entry.readyAt or 0
        if readyAt > 0 then
            if readyAt <= now then
                if not entry.notified then
                    entry.notified = true
                    changed = true
                    table.insert(readyList, { key = key, recipe = entry.recipe, line = entry.line, group = entry.group })
                end
            elseif not soonest or readyAt < soonest then
                soonest = readyAt
            end
        end
    end
    if soonest then armNext(soonest) end
    if #readyList > 0 then
        table.sort(readyList, function(a, b)
            if a.line ~= b.line then return a.line < b.line end
            return a.recipe < b.recipe
        end)
        if Core.Option("cooldownAlert") then Core.Emit("COOLDOWNS_READY", readyList) end
    end
    if changed then
        syncStorage()
        Core.Emit("COOLDOWNS_CHANGED")
    end
end

local function record(recipe, line, remaining, group)
    local db = store()
    if not db or not recipe or not line then return false end
    local key = group or Recipes.CooldownGroup(recipe) or recipe
    local now = time()
    local prev = db[key]
    local duration = Recipes.Cooldown(recipe) or (remaining and math.floor(remaining + 0.5)) or 0
    if remaining and remaining > 60 then
        local readyAt = math.floor(now + remaining + 0.5)
        local grp = group or Recipes.CooldownGroup(recipe)
        -- Preserve notified=false for an active cooldown; skip redundant writes across shared-group spells.
        local same = prev and prev.readyAt and math.abs(prev.readyAt - readyAt) <= 3
            and (prev.recipe == recipe or (grp and prev.group == grp))
        if same then return false end
        db[key] = {
            recipe = recipe, line = line, group = grp,
            readyAt = readyAt, duration = duration, notified = false,
        }
        return true
    end
    if prev then
        if (prev.readyAt or 0) > now + 5 then
            -- Cooldown cleared earlier than expected (e.g. server reset): mark ready cleanly.
            prev.readyAt, prev.notified = 0, true
            return true
        end
        return false
    end
    db[key] = {
        recipe = recipe, line = line, group = group or Recipes.CooldownGroup(recipe),
        readyAt = 0, duration = duration, notified = true,
    }
    return true
end

local function scanOpen()
    if IsTradeSkillLinked() or not TradeSkill.Current() then return end
    local changed = false
    for i = 1, GetNumTradeSkills() do
        local link = GetTradeSkillRecipeLink(i)
        local id = link and tonumber(link:match("enchant:(%d+)"))
        if id then
            local line = Recipes.Profession(id)
            local rem = GetTradeSkillCooldown(i)
            local group = Recipes.CooldownGroup(id)
            if rem and rem > 60 then
                if record(id, line, rem, group) then changed = true end
            elseif group then
                if record(id, line, nil, group) then changed = true end
            end
        end
    end
    checkAndArm()
    if changed then
        syncStorage()
        Core.Emit("COOLDOWNS_CHANGED")
    end
end

-- Returns { { key, recipe, line, group, readyAt, remaining, ready }, ... } for one profession (or all when line is nil).
function Cooldowns.List(line)
    local db = store()
    local out, now = {}, time()
    if not db then return out end
    for key, entry in pairs(db) do
        if not line or entry.line == line then
            local rem = math.max(0, (entry.readyAt or 0) - now)
            table.insert(out, {
                key = key, recipe = entry.recipe, line = entry.line, group = entry.group,
                readyAt = entry.readyAt or 0, remaining = rem, ready = rem == 0,
            })
        end
    end
    table.sort(out, function(a, b)
        if a.line ~= b.line then return a.line < b.line end
        if a.ready ~= b.ready then return a.ready end
        return a.recipe < b.recipe
    end)
    return out
end

-- Live state for one specific recipe: returns { remaining, ready, tracked } or nil when not tracked.
function Cooldowns.ForRecipe(id)
    local db = store()
    if not db or not id then return nil end
    local key = Recipes.CooldownGroup(id) or id
    local entry = db[key]
    if not entry then return nil end
    local rem = math.max(0, (entry.readyAt or 0) - time())
    return { remaining = rem, ready = rem == 0, tracked = true, group = entry.group }
end

-- True when this profession has at least one tracked cooldown ready to use right now.
function Cooldowns.HasReady(line)
    local db = store()
    if not db then return false end
    local now = time()
    for _, entry in pairs(db) do
        if entry.line == line and (entry.readyAt or 0) <= now then return true end
    end
    return false
end

function Cooldowns.CheckNow()
    checkAndArm()
end

Core.OnEvent("TRADE_SKILL_SHOW", function() Core.Debounce("cdScan", 0.1, scanOpen) end)
Core.OnEvent("TRADE_SKILL_UPDATE", function() Core.Debounce("cdScan", 0.2, scanOpen) end)
Core.OnEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, spellName)
    if unit ~= "player" or not spellName then return end
    local id = ensureSpellMap()[spellName]
    if not id then return end
    local cd = Recipes.Cooldown(id)
    if cd and cd >= 3600 then
        if record(id, Recipes.Profession(id), cd, Recipes.CooldownGroup(id)) then
            syncStorage()
            checkAndArm()
            Core.Emit("COOLDOWNS_CHANGED")
        end
    end
end)
Core.On("READY", syncStorage)
Core.OnEvent("PLAYER_ENTERING_WORLD", function() Core.Debounce("cdLogin", 3, checkAndArm) end)
Core.OnEvent("ZONE_CHANGED_NEW_AREA", checkAndArm)
Core.OnEvent("PLAYER_REGEN_ENABLED", checkAndArm)
