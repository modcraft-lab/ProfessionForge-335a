local _, PF = ...
PF.Game = { TradeSkill = {} }
local TradeSkill = PF.Game.TradeSkill
local Core, Recipes = PF.Core, PF.Engine.Recipes

local current        -- skill line open in the client now
local openedAt = 0
local askedFor       -- skill line our own button is opening

local function RecipeAt(i)
    local link = GetTradeSkillRecipeLink(i)
    return link and tonumber(link:match("enchant:(%d+)"))
end

-- Returns the skill line of the open window, nil when its recipes are not in our data.
-- Recipe links come from the local spell table, so they are complete before any item data arrives.
-- full: true right after ShowAll() on TRADE_SKILL_SHOW, so dropped specializations or relearned professions clear stale entries.
local function Scan(full)
    if IsTradeSkillLinked() then return end
    local line, found = nil, {}
    for i = 1, GetNumTradeSkills() do
        local id = RecipeAt(i)
        if id then
            table.insert(found, id)
            line = line or Recipes.Profession(id)
        end
    end
    if not line then return end

    local _, rank, max = GetTradeSkillLine()
    local trade = Core.char.trades[line] or { known = {} }
    trade.rank, trade.max = rank, max
    if full then wipe(trade.known) end
    for _, id in ipairs(found) do trade.known[id] = true end
    Core.char.trades[line] = trade
    Core.Emit("TRADE_CHANGED", line)
    return line
end

-- Collapsed groups and filters left by the standard window hide recipes from the API.
local function ShowAll()
    SetTradeSkillItemNameFilter(nil)
    SetTradeSkillItemLevelFilter(0, 0)
    SetTradeSkillSubClassFilter(0, 1, 1)
    SetTradeSkillInvSlotFilter(0, 1, 1)
    TradeSkillOnlyShowMakeable(nil)
    ExpandTradeSkillSubClass(0)
end

-- Saved state of a profession: rank, max, known. nil until its window was opened once.
function TradeSkill.State(profession) return Core.char.trades[profession] end

function TradeSkill.Current() return current end

-- A link to the open profession of this character, for the chat.
function TradeSkill.Link() return current and GetTradeSkillListLink() or nil end

-- False for Mining: the client has no link to it, so the standard window has no link button there either.
function TradeSkill.Linkable(line) return PF.Data.professions[line][4] end

function TradeSkill.Knows(recipe)
    local trade = Core.char.trades[Recipes.Profession(recipe)]
    return trade and trade.known[recipe] or false
end

-- Looking a spell up by name finds only learned spells.
local function LearnedSpell(line)
    local name = GetSpellInfo(PF.Data.professions[line][1])
    return name and GetSpellInfo(name) and name
end

-- Skill lines the character has.
function TradeSkill.Learned()
    local out = {}
    for line in pairs(PF.Data.professions) do
        if LearnedSpell(line) then out[line] = true end
    end
    return out
end

-- Works only from a click. Casting an open profession again would close it.
function TradeSkill.Open(line)
    local name = line ~= current and LearnedSpell(line)
    if name then
        askedFor = line
        CastSpellByName(name)
    end
end

-- Works only from a click. The list position changes, so it is looked up right before the call.
-- Expands filters once if the standard window hid the recipe; returns false when the game still does not list it.
function TradeSkill.Craft(recipe, count)
    for pass = 1, 2 do
        for i = 1, GetNumTradeSkills() do
            if RecipeAt(i) == recipe then
                DoTradeSkill(i, count)
                return true
            end
        end
        if pass == 1 and not IsTradeSkillLinked() then ShowAll() end
    end
    return false
end

function TradeSkill.ShowStandard() TradeSkillFrame_Show() end

-- Ends the session with the client, unless the standard window has taken it over.
function TradeSkill.Close()
    if current and not TradeSkillFrame:IsShown() then CloseTradeSkill() end
end

-- The standard window opens from this event. We decide instead: ours for the character's own professions,
-- the standard one for everything else (another player's link, runeforging) and when the player prefers it.
UIParent:UnregisterEvent("TRADE_SKILL_SHOW")
Core.OnEvent("TRADE_SKILL_SHOW", function()
    TradeSkillFrame_LoadUI() -- other addons expect the frame to exist by now
    openedAt = GetTime()
    if not IsTradeSkillLinked() then ShowAll() end
    current = Scan(true)
    local ours = Core.Option("replaceWindow") or askedFor == current
    askedFor = nil
    if current and ours and not TradeSkillFrame:IsShown() then
        Core.Emit("TRADE_OPENED", current)
    else
        TradeSkillFrame_Show()
    end
end)
Core.OnEvent("TRADE_SKILL_CLOSE", function()
    if GetTime() - openedAt < 0.1 then return end -- the previous profession closes while the next one opens
    current = nil
    Core.Emit("TRADE_CLOSED")
end)
Core.OnEvent("TRADE_SKILL_UPDATE", function() Core.Debounce("scan", 0.1, Scan) end)
Core.OnEvent("UPDATE_TRADESKILL_RECAST", function() Core.Emit("REPEAT_CHANGED") end)
