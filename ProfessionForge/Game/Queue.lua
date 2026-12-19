local _, PF = ...
local Core, Plan = PF.Core, PF.Engine.Queue
local Recipes, TradeSkill, Bags = PF.Engine.Recipes, PF.Game.TradeSkill, PF.Game.Bags
PF.Game.Queue = {}
local Queue = PF.Game.Queue

-- The batch the client is crafting for the queue now:
--   { recipe, name, left, wanted = it is the entry itself, entry, at = time of the last sign of life,
--     started = the client accepted it, cast = number of the current cast, finish = expected end }
-- nil while nothing runs. Other casts of the player, also by other addons, do not match it and change nothing.
local batch
local reason   -- why nothing is crafted: "target", "stopped", "interrupted" or { text = the game's own error }
local lastError, lastErrorAt = nil, 0

-- How long after a click or a finished craft the client may take to start the next one or to refuse.
local ANSWER = 3

local function changed() Core.Emit("QUEUE_CHANGED") end

local function stop(why)
    batch, reason = nil, why
    changed()
end

-- The last error text of the game, if it belongs to this batch.
local function gameError() return lastErrorAt >= batch.at and { text = lastError } or nil end

function Queue.Entries() return Core.char.queue end
function Queue.Plan() return Plan.Plan(Core.char.queue, Bags.Count, TradeSkill.Knows) end
function Queue.Batch() return batch end
function Queue.Reason() return reason end
function Queue.IsCrafting() return batch ~= nil and batch.started == true end

function Queue.Add(recipe, count)
    local entry = Plan.Add(Core.char.queue, recipe, count)
    changed()
    return entry
end
function Queue.Remove(entry)
    Plan.Remove(Core.char.queue, entry)
    changed()
end
function Queue.Move(entry, step)
    Plan.Move(Core.char.queue, entry, step)
    reason = nil
    changed()
end
function Queue.Change(entry, by)
    entry.left = math.max(1, entry.left + by)
    changed()
end
function Queue.Clear()
    wipe(Core.char.queue)
    reason = nil
    changed()
end

-- Works only from a click: crafts the next batch, or opens the profession it needs.
function Queue.Next()
    if Queue.IsCrafting() then return end
    local row = Plan.Next((Queue.Plan()))
    if not row then return end
    batch, reason = nil, nil
    local line = Recipes.Profession(row.recipe)
    if TradeSkill.Current() ~= line then
        TradeSkill.Open(line)
        return
    end
    local enchant = Recipes.IsEnchant(row.recipe) -- goes to one item the player picks
    local count = enchant and 1 or row.count
    batch = { recipe = row.recipe, name = GetSpellInfo(row.recipe), left = count, entry = row.entry, wanted = row.wanted ~= nil,
        at = GetTime() }
    reason = enchant and "target" or nil
    changed()
    TradeSkill.Craft(row.recipe, count)
end

-- Works only from a click: a craft outside the queue, so it is not counted there.
function Queue.CraftByHand(recipe, count)
    if Queue.IsCrafting() then return end
    batch, reason = nil, nil
    changed()
    TradeSkill.Craft(recipe, count)
end

-- Lets the current craft finish and cancels the rest of the batch.
function Queue.Stop()
    if not batch then return end
    StopTradeSkillRepeat()
    batch.left = 1
    changed()
end

-- A batch that gave no sign of life for ANSWER seconds is over: full bags, a closed window, moving.
local function watch()
    local mine, at = batch, batch.at
    Core.After(ANSWER, function()
        if batch == mine and not batch.cast and batch.at == at then stop(gameError() or "stopped") end
    end)
end

local function matches(unit, name, cast)
    return batch and unit == "player" and name == batch.name and (not batch.cast or not cast or cast == batch.cast)
end

Core.OnEvent("UNIT_SPELLCAST_START", function(unit, name, _, cast)
    if not matches(unit, name) then return end
    local _, _, _, _, from, to = UnitCastingInfo("player")
    batch.started, batch.cast, batch.at, reason = true, cast, GetTime(), nil
    batch.finish = from and batch.at + (to - from) / 1000 * batch.left
    changed()
end)

Core.OnEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, name, _, cast)
    if not matches(unit, name, cast) then return end
    batch.cast, batch.at, batch.left = nil, GetTime(), batch.left - 1
    if batch.wanted then
        batch.entry.left = batch.entry.left - 1
        if batch.entry.left <= 0 then Plan.Remove(Core.char.queue, batch.entry) end
    end
    if batch.left > 0 then
        watch()
        changed()
    else
        stop()
    end
end)

local function failed(unit, name, _, cast)
    if matches(unit, name, cast) then stop(gameError() or "interrupted") end
end
Core.OnEvent("UNIT_SPELLCAST_FAILED", failed)
Core.OnEvent("UNIT_SPELLCAST_INTERRUPTED", failed)

Core.OnEvent("UI_ERROR_MESSAGE", function(text)
    lastError, lastErrorAt = text, GetTime()
    -- The client may refuse without any cast event, for example when an anvil is missing.
    if batch and not batch.started and GetTime() - batch.at < ANSWER then
        reason = { text = text }
        changed()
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
