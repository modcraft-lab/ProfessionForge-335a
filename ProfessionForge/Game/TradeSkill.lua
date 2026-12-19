local _, PF = ...
PF.Game = { TradeSkill = {} }
local TradeSkill = PF.Game.TradeSkill
local Core, Recipes = PF.Core, PF.Engine.Recipes

-- Returns the skill line of the open window. Recipe links come from the local spell table,
-- so they are complete before any item data arrives.
local function Scan()
    if IsTradeSkillLinked() then return end
    local line, found = nil, {}
    for i = 1, GetNumTradeSkills() do
        local link = GetTradeSkillRecipeLink(i)
        local id = link and tonumber(link:match("enchant:(%d+)"))
        if id then
            table.insert(found, id)
            line = line or Recipes.Profession(id)
        end
    end
    if not line then return end

    local _, rank, max = GetTradeSkillLine()
    local trade = Core.char.trades[line] or { known = {} }
    trade.rank, trade.max = rank, max
    -- Collapsed groups and filters hide recipes, so a scan only adds.
    for _, id in ipairs(found) do trade.known[id] = true end
    Core.char.trades[line] = trade
    Core.Emit("TRADE_CHANGED", line)
    return line
end

-- Saved state of a profession: rank, max, known. nil until its window was opened once.
function TradeSkill.State(profession) return Core.char.trades[profession] end

-- Skill lines the character has. Looking a spell up by name finds only learned spells.
function TradeSkill.Learned()
    local out = {}
    for line, info in pairs(PF.Data.professions) do
        local name = GetSpellInfo(info[1])
        if name and GetSpellInfo(name) then out[line] = true end
    end
    return out
end

Core.OnEvent("TRADE_SKILL_SHOW", function()
    local line = Scan()
    if line then Core.Emit("TRADE_OPENED", line) end
end)
Core.OnEvent("TRADE_SKILL_UPDATE", function() Core.Debounce("scan", 0.1, Scan) end)
