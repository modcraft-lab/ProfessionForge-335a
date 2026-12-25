local _, PF = ...
local Core, Plan = PF.Core, PF.Engine.Queue
local Recipes, TradeSkill, Bags = PF.Engine.Recipes, PF.Game.TradeSkill, PF.Game.Bags
PF.Game.Queue = {}
local Queue = PF.Game.Queue

-- The batch the client is crafting now, for the queue or by hand:
--   { recipe, name, left, at = time of the last sign of life, byHand,
--     entry = entry of the queue, wanted = it is the entry itself and not a reagent for it,
--     started = the client accepted it, cast = number of the current cast, finish = expected end,
--     total = crafts of the whole batch, from and to = start and end of the current cast in GetTime(),
--     other and otherAt = the last other spell of the player, sent = the client has sent the next craft,
--     announced = and has told its count, broken and rest = see REPEAT_CHANGED below }
-- nil while nothing runs. Other casts of the player, also by other addons, do not match it and change nothing.
local batch
-- Why nothing is crafted: "target", "stopped", "interrupted", "silent", "absent", "broken", "skill", { spell = what broke the series }
-- or { text = the game's own error }.
local reason, reasonByHand, reasonRecipe
local lastError, lastErrorAt = nil, 0
local lastSkillAt = -1 -- time of the last change of a skill

-- How long after a click or a finished craft the client may take to start the next one or to refuse.
local ANSWER = 3

local function changed() Core.Emit("QUEUE_CHANGED") end

local function explain(why)
    reason, reasonByHand, reasonRecipe = why, batch and batch.byHand or false, batch and batch.recipe or nil
end

local function stop(why)
    explain(why)
    batch = nil
    changed()
end

-- The last error text of the game, if it belongs to this batch.
local function gameError() return lastErrorAt >= batch.at and { text = lastError } or nil end

local function nobody() return false end

function Queue.Entries() return Core.char.queue end

-- Rows to craft from the bags, what is missing even with the bank, and what to take from the bank.
function Queue.Plan()
    return Plan.Plan(Core.char.queue, Bags.Count, Core.Option("craftReagents") and TradeSkill.Knows or nobody, Bags.CountWithBank)
end
function Queue.Batch() return batch end
function Queue.IsCrafting() return batch ~= nil and batch.started == true end

-- byHand: for the "Create" button, otherwise for the queue. recipe limits a by-hand error to that recipe.
function Queue.Reason(byHand, recipe)
    return reasonByHand == byHand and (not recipe or reasonRecipe == recipe) and reason or nil
end

function Queue.Add(recipe, count)
    local entry = Plan.Add(Core.char.queue, recipe, count)
    changed()
    return entry
end
function Queue.Remove(entry)
    Plan.Remove(Core.char.queue, entry)
    if batch and batch.wanted and batch.entry == entry then Queue.Stop() end
    changed()
end
function Queue.Move(entry, step)
    Plan.Move(Core.char.queue, entry, step)
    reason = nil
    changed()
end
function Queue.SetCount(entry, count)
    entry.left = math.max(1, math.min(999, math.floor(count)))
    if batch and batch.wanted and batch.entry == entry and batch.left > entry.left then Queue.Stop() end
    changed()
end
function Queue.Change(entry, by) Queue.SetCount(entry, entry.left + by) end
function Queue.Clear()
    wipe(Core.char.queue)
    if batch and not batch.byHand then Queue.Stop() end
    reason = nil
    changed()
end

-- Watches that the batch does not die in silence: full bags, a closed window, moving, no answer at all.
local function watch()
    local mine, at = batch, batch.at
    Core.After(ANSWER, function()
        if batch ~= mine or batch.cast or batch.at ~= at then return end
        if batch.started then
            stop(gameError() or "broken")
        elseif not reason then
            explain("silent") -- a late start still counts
            changed()
        end
    end)
end

local function start(new)
    batch = new
    batch.name, batch.at = GetSpellInfo(batch.recipe), GetTime()
    local enchant = Recipes.IsEnchant(batch.recipe) -- goes to one item the player picks
    if enchant then batch.left = 1 end
    batch.total = batch.left
    explain(enchant and "target" or nil)
    changed()
    if TradeSkill.Craft(batch.recipe, batch.left) then watch() else stop("absent") end
end

-- Works only from a click: crafts the next batch, or opens the profession it needs.
function Queue.Next()
    if Queue.IsCrafting() then return end
    local row = Plan.Next((Queue.Plan()))
    if not row then return end
    local line = Recipes.Profession(row.recipe)
    if TradeSkill.Current() ~= line then
        batch, reason = nil, nil
        TradeSkill.Open(line)
        return
    end
    start({ recipe = row.recipe, left = row.count, entry = row.entry, wanted = row.wanted ~= nil, byHand = false })
end

-- Works only from a click: a craft outside the queue, so it is not counted there.
function Queue.CraftByHand(recipe, count)
    if Queue.IsCrafting() then return end
    start({ recipe = recipe, left = count, byHand = true })
end

-- Cancels remaining repeats and flags the batch as stopping; clicking Stop also triggers secure /stopcasting.
-- If no cast is currently active (gap between repeats), ends the batch immediately instead of waiting for timeout.
local function endAfterThisCraft()
    batch.total = batch.total - batch.left + 1
    batch.left = 1
    if batch.to then batch.finish = batch.to end
    changed()
end
function Queue.Stop()
    if not batch then return end
    batch.stopping = true -- before the call: it may answer with UPDATE_TRADESKILL_RECAST at once
    StopTradeSkillRepeat()
    if batch.cast then endAfterThisCraft() else stop("stopped") end
end

local function matches(unit, name, cast)
    return batch and unit == "player" and name == batch.name and (not batch.cast or not cast or cast == batch.cast)
end

Core.OnEvent("UNIT_SPELLCAST_START", function(unit, name, _, cast)
    if not matches(unit, name) then return end
    local _, _, _, _, from, to = UnitCastingInfo("player")
    local each = from and (to - from) / 1000 or nil
    batch.started, batch.cast, batch.at, reason = true, cast, GetTime(), nil
    batch.sent, batch.announced = nil, nil
    batch.each = each or batch.each
    batch.finish = each and batch.at + each * batch.left
    batch.from, batch.to = each and batch.at, each and batch.at + each
    changed()
end)

Core.OnEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, name, _, cast)
    if batch and unit == "player" and name ~= batch.name then batch.other, batch.otherAt = name, GetTime() end
    if not matches(unit, name, cast) then return end
    batch.started, batch.cast, batch.at, batch.left = true, nil, GetTime(), batch.left - 1
    batch.from, batch.to = nil, nil
    if batch.wanted then
        batch.entry.left = batch.entry.left - 1
        if batch.entry.left <= 0 then Plan.Remove(Core.char.queue, batch.entry) end
    end
    if batch.left > 0 then
        watch()
        changed()
    else
        stop(batch.broken)
    end
end)

Core.OnEvent("UNIT_SPELLCAST_SENT", function(unit, name)
    if matches(unit, name) then batch.sent, batch.announced = true, nil end
end)
Core.OnEvent("SKILL_LINES_CHANGED", function() lastSkillAt = GetTime() end)

-- The client forgets the repeats when the craft gives a skill point and when another spell of the player goes off, also
-- a passive one such as the ghoul check of a death knight: the craft being cast or already sent is finished and no other
-- follows, without any error. It tells so only by an extra UPDATE_TRADESKILL_RECAST. For the next craft of a series that
-- event comes once, right after UNIT_SPELLCAST_SENT; a second one or one in the middle of a cast means a broken series.
-- The next craft needs a click, so the batch ends with this one and rest keeps how many were still to come.
local TOGETHER = 0.1 -- GetTime() moves on between the events of one frame
Core.On("REPEAT_CHANGED", function()
    if not batch or batch.stopping or batch.left <= 1 then return end
    if not batch.cast and not batch.announced then
        batch.announced = batch.started and batch.sent
        return
    end
    local now = GetTime()
    batch.broken = now - lastSkillAt < TOGETHER and "skill"
        or batch.otherAt and now - batch.otherAt < TOGETHER and { spell = batch.other } or "broken"
    batch.rest = batch.left - 1
    endAfterThisCraft()
end)

local function failed(unit, name, _, cast)
    if matches(unit, name, cast) then stop(batch.stopping and "stopped" or gameError() or "interrupted") end
end
Core.OnEvent("UNIT_SPELLCAST_FAILED", failed)
Core.OnEvent("UNIT_SPELLCAST_INTERRUPTED", failed)

local NON_CRAFT_ERROR_KEYS = {
    "ERR_OUT_OF_RANGE", "ERR_BADATTACKPOS", "ERR_BADATTACKFACING", "ERR_ATTACK_FACING",
    "SPELL_FAILED_OUT_OF_RANGE", "ERR_UNIT_NOT_FOUND", "ERR_INVALID_ATTACK_TARGET", "ERR_GENERIC_NO_TARGET",
}
local function isNonCraftError(text)
    for _, key in ipairs(NON_CRAFT_ERROR_KEYS) do
        local msg = _G[key]
        if msg and msg == text then return true end
    end
    return false
end

Core.OnEvent("UI_ERROR_MESSAGE", function(text)
    if isNonCraftError(text) then return end
    lastError, lastErrorAt = text, GetTime()
    -- The client may refuse without any cast event, for example when an anvil is missing.
    if batch and not batch.started and GetTime() - batch.at < ANSWER then
        stop({ text = text })
    end
end)

Core.On("TRADE_CLOSED", function()
    if not batch then return end
    if batch.cast then batch.left = 1 else stop() end -- a craft already begun still counts
end)

-- A recipe can disappear from the data between versions.
Core.On("READY", function()
    local queue = Core.char.queue
    for i = #queue, 1, -1 do
        if not Recipes.Profession(queue[i].recipe) then table.remove(queue, i) end
    end
end)
