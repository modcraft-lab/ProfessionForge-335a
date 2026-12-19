-- Scenes for tools/preview.mjs: the state a player would see.
local _, PF = ...
local Queue = PF.Game.Queue
local JEWELCRAFTING = 755

Client.Fire("ADDON_LOADED", "ProfessionForge")
Client.learned["spell25229"], Client.learned["spell" .. PF.Data.professions[202][1]] = "x", "y"
local known = {}
for _, id in ipairs(PF.Engine.Recipes.List(JEWELCRAFTING)) do
    if PF.Engine.Recipes.Thresholds(id) < 260 then table.insert(known, id) end
end
Client.trade = { rank = 255, max = 300, recipes = known }
local n = 0
for item in pairs(PF.Data.items) do
    n = n + 1
    Client.bags[item] = n % 5 * 3
    Client.bank[item] = n % 3 * 4
end
Client.Fire("TRADE_SKILL_SHOW")
for i = 3, 9, 2 do Queue.Add(known[i], i) end
ProfessionForgeCharDB.favourites[known[4]], ProfessionForgeCharDB.favourites[known[6]] = true, true
PF.UI.OpenProfession(JEWELCRAFTING, known[4])

local function press(text) local w = Client.Visible(PF.L[text]).parent; w.scripts.OnClick(w) end
local scenes = {
    recipes = function() end,
    empty = function() Queue.Clear() end,
    favourites = function() PF.UI.OpenProfession(PF.UI.FAVOURITES) end,
    settings = function() press("Settings") end,
    shopping = function() press("Shopping list") end,
}
function Scene(name)
    scenes[name]()
    return Client.Draw()
end
