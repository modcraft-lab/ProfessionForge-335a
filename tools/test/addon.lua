-- Tests of the addon itself. Each runs on an English and on a Russian client, in this order, in one game session.
local _, PF = ...
local Recipes, Locales, data = PF.Engine.Recipes, PF.Locales, PF.Data.recipes
local TRUESILVER, BRONZE, SMELTING, JEWELCRAFTING = 10098, 2659, 186, 755
local russian = GetLocale() == "ruRU"

local tests, order = {}, {}
local function test(name, run)
    tests[name] = run
    table.insert(order, name)
end
local function equal(got, want, what)
    if got ~= want then error(string.format("%s: got %s, want %s", what or "value", tostring(got), tostring(want)), 2) end
end
local function slash(command) SlashCmdList.PROFESSIONFORGE(command or "") end
local function list()
    for _, f in ipairs(Client.frames) do if rawget(f, "values") then return f end end
end
local function search(text)
    for _, f in ipairs(Client.frames) do if f.kind == "EditBox" then f:SetText(text) end end
end
local function click(button) button.scripts.OnClick(button) end

test("audit: every recipe follows the same rules", function()
    local bad, count = {}, 0
    local function check(ok, id, what) if not ok then table.insert(bad, id .. " " .. what) end end
    local function named(kind, id, owner)
        check((Locales.names.enUS[kind][id] or "") ~= "", owner, "no English name: " .. kind .. " " .. id)
        check(not russian or (Locales.names.ruRU[kind][id] or "") ~= "", owner, "no Russian name: " .. kind .. " " .. id)
    end
    local function item(id, owner)
        named("items", id, owner)
        check(PF.Data.items[id] and PF.Data.items[id][1] ~= "", owner, "no item data or icon: " .. id)
    end
    for id in pairs(data) do
        count = count + 1
        named("recipes", id, id)
        check(PF.Data.professions[Recipes.Profession(id)], id, "unknown profession")
        check(Recipes.Icon(id) ~= "", id, "no icon")
        local yellow, green, grey = Recipes.Thresholds(id)
        check(yellow >= 1 and yellow <= green and green <= grey, id, "thresholds do not ascend")
        local min, max = Recipes.Made(id)
        check(min >= 1 and min <= max, id, "wrong amount made")
        if Recipes.Product(id) then item(Recipes.Product(id), id) end
        if Recipes.Focus(id) then named("focuses", Recipes.Focus(id), id) end
        local categories, items = Recipes.Tools(id)
        for _, tool in ipairs(categories) do named("tools", tool, id) end
        for _, tool in ipairs(items) do item(tool, id) end
        local used = 0
        for reagent, need in Recipes.Reagents(id) do
            used = used + 1
            item(reagent, id)
            check(need >= 1, id, "reagent without a count")
        end
        check(used >= 1 and used <= 8, id, "wrong number of reagents")
    end
    for line in pairs(PF.Data.professions) do named("professions", line, line) end
    assert(count > 3500, "too few recipes: " .. count)
    equal(#bad, 0, "broken recipes, first " .. tostring(bad[1]))
end)

test("known facts", function()
    equal(table.concat({ Recipes.Thresholds(TRUESILVER) }, " "), "250 270 290", "Smelt Truesilver")
    equal(Recipes.Color(TRUESILVER, 249) .. Recipes.Color(TRUESILVER, 250) .. Recipes.Color(TRUESILVER, 270) .. Recipes.Color(TRUESILVER, 290),
        "orangeyellowgreengrey", "colors")
    equal(Recipes.Made(BRONZE), 2, "Smelt Bronze makes")
    equal(Recipes.Maker(2841), BRONZE, "maker of Bronze Bar")
end)

test("recipe lists are complete and sorted", function()
    local total = 0
    for line in pairs(PF.Data.professions) do
        local previous
        for _, id in ipairs(Recipes.List(line)) do
            total = total + 1
            local level = Recipes.Thresholds(id)
            assert(not previous or level <= previous, "order")
            previous = level
        end
    end
    local all = 0
    for _ in pairs(data) do all = all + 1 end
    equal(total, all, "recipes in lists")
end)

test("lower case for Cyrillic", function()
    equal(Locales.Lower("ЁЖ Яблоко ПРИВЕТ Abc"), "еж яблоко привет abc")
end)

test("starts without a saved profession and shows the client language", function()
    Client.Fire("ADDON_LOADED", "SomethingElse")
    equal(ProfessionForgeDB, nil, "database before our own event")
    Client.Fire("ADDON_LOADED", "ProfessionForge")
    Client.learned["spell25229"] = "x"
    slash()
    assert(ProfessionForgeWindow:IsShown())
    assert(Client.Visible(Locales.names[GetLocale()].professions[JEWELCRAFTING]), "profession title")
    assert(Client.Visible(russian and "Изученные" or "Known"), "filter label")
    slash()
    assert(not ProfessionForgeWindow:IsShown(), "second /pf closes")
    slash()
end)

test("every recipe opens", function()
    for line in pairs(PF.Data.professions) do
        PF.UI.OpenProfession(line)
        equal(#list().values, #Recipes.List(line), "list length")
        for _, id in ipairs(Recipes.List(line)) do PF.UI.OpenProfession(line, id) end
    end
end)

test("opening a profession records known recipes and the rank", function()
    local opened, changed = 0, 0
    PF.Core.On("TRADE_OPENED", function() opened = opened + 1 end)
    PF.Core.On("TRADE_CHANGED", function() changed = changed + 1 end)
    Client.trade = { rank = 260, max = 300, recipes = { "header", TRUESILVER, BRONZE } }
    Client.Fire("TRADE_SKILL_SHOW")
    local state = PF.Game.TradeSkill.State(SMELTING)
    equal(state.rank, 260)
    assert(state.known[TRUESILVER] and state.known[BRONZE])
    equal(ProfessionForgeCharDB.profession, SMELTING, "the window follows the game")
    assert(Client.Visible((russian and "Навык" or "Skill") .. ": 260 / 300"), "rank")

    Client.trade.recipes = { "header" }
    for _ = 1, 20 do Client.Fire("TRADE_SKILL_UPDATE") end
    Client.Wait(0.2)
    equal(changed, 1, "a collapsed list says nothing new")
    Client.trade.recipes, Client.trade.rank = { BRONZE }, 261
    for _ = 1, 20 do Client.Fire("TRADE_SKILL_UPDATE") end
    Client.Wait(0.2)
    equal(changed, 2, "a burst of events gives one scan")
    assert(state.known[TRUESILVER], "a hidden recipe stays known")
    equal(opened, 1)

    Client.trade = { rank = 450, max = 450, linked = true, recipes = { 2657 } }
    Client.Fire("TRADE_SKILL_SHOW")
    equal(state.rank, 261, "another player's profession is ignored")
    assert(not state.known[2657])
end)

test("filters, search and empty states", function()
    click(Client.Visible(PF.L["Known"]).parent)
    equal(#list().values, 2, "known")
    click(Client.Visible(PF.L["Unknown"]).parent)
    equal(#list().values, #Recipes.List(SMELTING) - 2, "unknown")
    click(Client.Visible(PF.L["All"]).parent)
    search(russian and "ВЫПЛАВКА бронз" or "SMELT bronz")
    equal(list().values[1], BRONZE, "search by words")
    search("zzz")
    equal(#list().values, 0)
    assert(Client.Visible(PF.L["No recipes match the search."]))
    click(Client.Visible(PF.L["Reset search"]).parent)
    equal(#list().values, #Recipes.List(SMELTING), "after reset")
end)

test("scrolling starts over with a new list", function()
    PF.UI.OpenProfession(JEWELCRAFTING)
    local l = list()
    l.scripts.OnMouseWheel(l, -30)
    equal(l.offset, 90, "scrolled")
    PF.UI.OpenProfession(SMELTING) -- short enough that the bar is pushed back by its new limit
    equal(l.offset, 0, "new profession")
end)

test("a reagent opens its recipe, even of another profession, and Back returns", function()
    local recipe, reagent
    for _, id in ipairs(Recipes.List(164)) do
        for item in Recipes.Reagents(id) do
            if Recipes.Maker(item) == BRONZE then recipe, reagent = id, item end
        end
    end
    PF.UI.OpenProfession(164, recipe)
    for _, f in ipairs(Client.frames) do
        if f.item == reagent and f.shown then click(f); break end
    end
    equal(list().selected, BRONZE)
    equal(ProfessionForgeCharDB.profession, SMELTING)
    click(Client.Visible(PF.L["Back"]).parent)
    equal(list().selected, recipe)
    equal(ProfessionForgeCharDB.profession, 164)
    assert(not Client.Visible(PF.L["Back"]), "nothing left to return to")
end)

test("an uncached item is never requested from the server", function()
    PF.Core.ShowItemTooltip(UIParent, 2841, "Bronze Bar")
    equal(Client.tooltip.link, nil)
    Client.cached[2841] = "Bronze Bar"
    PF.Core.ShowItemTooltip(UIParent, 2841, "Bronze Bar")
    equal(Client.tooltip.link, "item:2841")
end)

test("the game's own item name wins", function()
    Client.cached[2840] = "Server Name"
    equal(PF.UI.ItemName(2840), "Server Name")
    equal(PF.UI.ItemName(2842), russian and "Серебряный слиток" or "Silver Bar", "item not seen yet")
end)

test("language switches without a reload", function()
    slash("en")
    assert(Client.Visible(Locales.names.enUS.professions[164]))
    assert(Client.Visible("Known"))
    slash("ru") -- the Russian tables exist only on a Russian client
    assert(Client.Visible(Locales.names[GetLocale()].professions[164]))
    equal(Locales.names.ruRU ~= nil, russian, "Russian names loaded")
end)

function ListTests() return table.concat(order, "\n") end
function RunTest(name) tests[name]() end
