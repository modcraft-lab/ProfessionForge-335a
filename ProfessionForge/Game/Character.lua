local _, PF = ...
local Core, Recipes, Sources, TradeSkill = PF.Core, PF.Engine.Recipes, PF.Engine.Sources, PF.Game.TradeSkill
PF.Game.Character = {}
local Character = PF.Game.Character

local completedQuests
local activeQuests = {}
local lastQuestQuery = 0

local function scanQuestLog()
    local fresh, changed, removed = {}, false, false
    local n = GetNumQuestLogEntries()
    for i = 1, n or 0 do
        local _, _, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
        if not isHeader and questID then
            fresh[questID] = true
            if not activeQuests[questID] then changed = true end
        end
    end
    for id in pairs(activeQuests) do
        if not fresh[id] then changed, removed = true, true; break end
    end
    activeQuests = fresh
    return changed, removed
end

function Character.Side() return (UnitFactionGroup("player")) end
function Character.Knows(spell) return IsSpellKnown(spell) end

-- Reputation as the game data counts it: 0 hated ... 3 neutral ... 7 exalted. A faction never met counts as neutral.
function Character.Standing(faction)
    local _, _, standing = GetFactionInfoByID(faction)
    return standing and standing - 1 or 3
end

function Character.CompletedQuest(quest)
    return completedQuests ~= nil and completedQuests[quest] ~= nil
end

function Character.InQuestLog(quest)
    return activeQuests[quest] == true
end

-- What Sources.Missing and Specs.Chain compare with, for a profession or recipe.
local who = {
    Standing = Character.Standing,
    Knows = Character.Knows,
    Achieved = function(achievement) return (select(4, GetAchievementInfo(achievement))) end,
    CompletedQuest = Character.CompletedQuest,
    InQuestLog = Character.InQuestLog,
    HasItem = function(item) return GetItemCount(item, true) > 0 end,
}
function Character.ForProfession(line)
    local trade = TradeSkill.State(line)
    who.rank, who.level = trade and trade.rank or 0, UnitLevel("player")
    who.side = Character.Side()
    who.race = select(2, UnitRace("player"))
    who.class = select(2, UnitClass("player"))
    return who
end

function Character.For(recipe)
    return Character.ForProfession(Recipes.Profession(recipe))
end

-- Kept until something that matters changes: the list asks for every recipe on each refresh.
local learnable = {}
function Character.CanLearn(recipe)
    if learnable[recipe] == nil then
        learnable[recipe] = not TradeSkill.Knows(recipe) and Sources.CanLearn(recipe, Character.Side(), Character.For(recipe))
    end
    return learnable[recipe]
end

-- A recipe item the character already has, in the bags or in the bank.
function Character.OwnedItem(recipe)
    for _, source in ipairs(PF.Data.sources[recipe]) do
        if source[1] == "item" and GetItemCount(source[2], true) > 0 then return source[2] end
    end
end

Core.On("READY", function()
    scanQuestLog()
    QueryQuestsCompleted()
end)
Core.On("TRADE_CHANGED", function() wipe(learnable) end)
Core.OnEvent("QUEST_QUERY_COMPLETE", function()
    completedQuests = GetQuestsCompleted()
    wipe(learnable)
    Core.Emit("CHARACTER_CHANGED")
end)
Core.OnEvent("QUEST_LOG_UPDATE", function()
    Core.Debounce("questlog", 0.2, function()
        local changed, removed = scanQuestLog()
        if removed and (GetTime() - lastQuestQuery) >= 30 then
            lastQuestQuery = GetTime()
            QueryQuestsCompleted()
        end
        if changed then Core.Emit("CHARACTER_CHANGED") end
    end)
end)
-- The client changes the level and the reputation a moment after these events.
local function changed()
    Core.Debounce("character", 1, function()
        wipe(learnable)
        Core.Emit("CHARACTER_CHANGED")
    end)
end
for _, event in ipairs({ "PLAYER_LEVEL_UP", "UPDATE_FACTION", "SPELLS_CHANGED", "ACHIEVEMENT_EARNED" }) do Core.OnEvent(event, changed) end
