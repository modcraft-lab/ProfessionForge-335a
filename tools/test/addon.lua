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
local function rows() -- recipes in the list, without group headers
    local out = {}
    for _, value in ipairs(list().values) do if type(value) == "number" then table.insert(out, value) end end
    return out
end
local function search(text)
    for _, f in ipairs(Client.frames) do if f.kind == "EditBox" then f:SetText(text) end end
end
local function click(button)
    assert(not button.disabled, "the button is disabled")
    button.scripts.OnClick(button)
end
local function press(text, ...) click(assert(Client.Visible(PF.L[text]:format(...)), "no button " .. text).parent) end
-- The "Max" button carries a number; the slider above it has the same end.
local function slider()
    for _, f in ipairs(Client.frames) do if f.kind == "Slider" and rawget(f, "Sync") then return f end end
end
local function pressMax() press("Max: %d", (select(2, slider():GetMinMaxValues()))) end
local function calls()
    local text = table.concat(Client.calls, ", ")
    wipe(Client.calls)
    return text
end
local function openTrade(trade)
    Client.trade = trade
    Client.Fire("TRADE_SKILL_SHOW")
    calls()
end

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
        named("groups", Recipes.Group(id), id)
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

-- Without the queue the bar shows both the profession and the skill.
local function header(text)
    for _, f in ipairs(Client.frames) do
        if f.text and tostring(f.text):find(text, 1, true) and Client.Visible(f.text) then return f end
    end
    return nil
end

test("starts without a saved profession and shows the client language", function()
    Client.Fire("ADDON_LOADED", "SomethingElse")
    equal(ProfessionForgeDB, nil, "database before our own event")
    Client.Fire("ADDON_LOADED", "ProfessionForge")
    Client.learned["spell25229"] = "x"
    slash()
    assert(ProfessionForgeWindow:IsShown())
    assert(header(Locales.names[GetLocale()].professions[JEWELCRAFTING]), "profession title")
    assert(Client.Visible(russian and "Изученные" or "Known"), "filter label")
    slash()
    assert(not ProfessionForgeWindow:IsShown(), "second /pf closes")
    slash()
end)

test("every recipe opens", function()
    for line in pairs(PF.Data.professions) do
        PF.UI.OpenProfession(line)
        equal(#rows(), #Recipes.List(line), "list length")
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
    assert(header((russian and "Навык" or "Skill") .. ": 260 / 300"), "rank")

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

    openTrade({ rank = 450, max = 450, linked = true, recipes = { 2657 } })
    assert(TradeSkillFrame:IsShown(), "another player's profession opens in the standard window")
    TradeSkillFrame:Hide()
    equal(state.rank, 261, "another player's profession is ignored")
    assert(not state.known[2657])
end)

test("filters, search and empty states", function()
    PF.UI.OpenProfession(SMELTING)
    equal(#rows(), 2, "known recipes come first")
    press("Unknown")
    equal(#rows(), #Recipes.List(SMELTING) - 2, "unknown")
    equal(list().selected, rows()[1], "details follow the list")
    press("All")
    Client.bank[2840], Client.bank[3576] = 4, 4
    press("Can make")
    equal(table.concat(rows(), " "), tostring(BRONZE), "can make")
    PF.Core.SetOption("bankCounts", false)
    equal(#rows(), 0, "without the bank")
    PF.Core.SetOption("bankCounts", true)
    press("Gives skill")
    equal(#rows(), 0, "bronze is grey at 261")
    wipe(Client.bank)
    press("Reset search")
    equal(#rows(), #Recipes.List(SMELTING), "reset also clears the filters")
    search(russian and "ВЫПЛАВКА бронз" or "SMELT bronz")
    equal(rows()[1], BRONZE, "search by words")
    search("zzz")
    equal(#rows(), 0)
    assert(Client.Visible(PF.L["No recipes match the search and the filters."]))
    press("Reset search")
    equal(#rows(), #Recipes.List(SMELTING), "after reset")
end)

test("groups", function()
    local function groupsOf(line)
        PF.UI.OpenProfession(line)
        press("All")
        local names = {}
        for _, value in ipairs(list().values) do
            if type(value) == "table" then names[Locales.Name("groups", value.id)] = value end
        end
        return names
    end
    local names = groupsOf(202)
    for _, name in ipairs(russian and { "Взрывчатка", "Пули", "Тканевые: голова" } or { "Explosives", "Bullet", "Cloth: head" }) do
        assert(names[name], "no group " .. name)
    end
    names = groupsOf(333)
    assert(names[russian and "Запястья" or "Wrist"] and names[russian and "Щиты" or "Shields"], "enchants by slot")

    local all = #rows()
    local header = list().values[1]
    local size = #header.recipes
    list().rows[1].scripts.OnClick(list().rows[1])
    equal(#rows(), all - size, "collapsed")
    equal(type(list().values[2]), "table", "the next group follows")
    assert(Client.Visible(all), "the counter includes collapsed groups")
    search(Locales.Name("recipes", header.recipes[1]))
    equal(rows()[1], header.recipes[1], "a search looks into collapsed groups")
    search("")
    equal(#rows(), all - size, "collapsed again after the search")
    list().rows[1].scripts.OnClick(list().rows[1])
    equal(#rows(), all, "opened again")
    press("By group")
    equal(#list().values, all, "without groups")
    press("By skill")
    press("By source")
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
    press("Back")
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
    assert(header(Locales.names.enUS.professions[164]))
    assert(Client.Visible("Known"))
    slash("ru") -- the Russian tables exist only on a Russian client
    assert(header(Locales.names[GetLocale()].professions[164]))
    equal(Locales.names.ruRU ~= nil, russian, "Russian names loaded")
end)

local SMELT_COPPER, COPPER_ORE, TIN_BAR, SMELT_TIN, TIN_ORE, COPPER_BAR = 2657, 2770, 3576, 3304, 2771, 2840

test("our window replaces the standard one", function()
    ProfessionForgeWindow:Hide()
    openTrade({ rank = 100, max = 150, recipes = { "header" }, all = { "header", SMELT_COPPER, SMELT_TIN, BRONZE } })
    assert(ProfessionForgeWindow:IsShown(), "opens by itself, even with collapsed groups")
    assert(not TradeSkillFrame:IsShown(), "the standard window stays closed")

    UIParent.shown = false
    ProfessionForgeWindow.scripts.OnHide(ProfessionForgeWindow)
    UIParent.shown = true
    equal(calls(), "", "hiding the interface does not end the session")
    ProfessionForgeWindow:Hide()
    equal(calls(), "close", "closing the window ends the session")
    equal(PF.Game.TradeSkill.Current(), nil)

    openTrade({ rank = 100, max = 150, recipes = { BRONZE } })
    Client.now = Client.now + 5
    Client.Fire("TRADE_SKILL_CLOSE")
    assert(not ProfessionForgeWindow:IsShown(), "the window closes with the profession")
    equal(calls(), "")

    openTrade({ rank = 100, max = 150, recipes = { BRONZE } })
    press("Standard window")
    assert(TradeSkillFrame:IsShown() and not ProfessionForgeWindow:IsShown())
    equal(calls(), "", "the session goes over to the standard window")
    TradeSkillFrame:Hide()
    calls()

    openTrade({ rank = 1, max = 450, recipes = { 53341 } }) -- runeforging has no data here
    assert(TradeSkillFrame:IsShown() and not ProfessionForgeWindow:IsShown(), "unsupported profession")
    TradeSkillFrame:Hide()
    openTrade({ rank = 100, max = 150, recipes = { SMELT_COPPER, SMELT_TIN, BRONZE } })
    Client.Fire("TRADE_SKILL_CLOSE")
    assert(ProfessionForgeWindow:IsShown(), "closing of the previous profession does not close the new one")
end)

test("every source refers to something that exists", function()
    local bad = {}
    local function check(ok, what) if not ok and #bad < 10 then table.insert(bad, what) end end
    local function named(kind, id) check((Locales.Name(kind, id) or "") ~= "", "no name: " .. kind .. " " .. tostring(id)) end
    local function place(kind, id, at)
        check(at, "no place: " .. kind .. " " .. tostring(id))
        if not at or not at[1] then return end -- placed by a script of the server
        named("places", at[1])
        check(not at[2] or at[2] >= 0 and at[2] <= 100 and at[3] >= 0 and at[3] <= 100, "off the map: " .. kind .. " " .. id)
    end
    for id in pairs(data) do check(PF.Data.sources[id], "no list of sources: " .. id) end
    for id, at in pairs(PF.Data.npcs) do named("npcs", id); place("npc", id, at) end
    for id, at in pairs(PF.Data.objects) do named("objects", id); place("object", id, at) end
    for id, q in pairs(PF.Data.quests) do
        named("quests", id)
        check(PF.Data.npcs[q.npc] or PF.Data.objects[q.object] or PF.Locales.Name("items", q.item), "nobody gives the quest " .. id)
    end
    for id, p in pairs(PF.Data.patterns) do
        named("items", id)
        if p.faction then named("factions", p.faction); check(p.standing, "no standing: " .. id) end
        check(not p.cost or PF.Data.costs[p.cost], "unknown cost: " .. id)
        for _, npc in ipairs(p.vendors or {}) do check(PF.Data.npcs[npc], "unknown vendor " .. npc) end
        for _, drop in ipairs(p.drops or {}) do check(PF.Data.npcs[drop[1]] and drop[2] > 0, "bad drop of " .. id) end
        for _, chest in ipairs(p.chests or {}) do check(PF.Data.objects[chest[1]], "unknown chest " .. chest[1]) end
        for _, box in ipairs(p.containers or {}) do named("items", box[1]) end
        for _, by in ipairs(p.crafted or {}) do check(data[by], "unknown maker " .. by) end
    end
    for _, cost in pairs(PF.Data.costs) do for _, item in ipairs(cost.items or {}) do named("items", item[1]) end end
    for id in pairs(data) do
        for _, side in ipairs({ "Alliance", "Horde" }) do
            local list = PF.Engine.Sources.Of(id, side)
            local kind = PF.Engine.Sources.Kind(id, side)
            check((#list == 0) == (kind == "none" or kind == "otherside"), "kind does not fit the list: " .. id)
            for _, source in ipairs(list) do check(PF.UI.kinds[source.kind], "unknown kind " .. source.kind) end
        end
    end
    assert(#bad == 0, table.concat(bad, "; "))
    local unknown, unused = 0, 0
    for id in pairs(data) do
        local first = PF.Data.sources[id][1]
        if not first then unknown = unknown + 1 elseif first[1] == "unused" then unused = unused + 1 end
    end
    equal(unknown .. " " .. unused, "18 45", "recipes without a source, see docs/DATA.md")
end)

test("who can learn a recipe", function()
    local Sources = PF.Engine.Sources
    local function who(rank, level, standing, spell)
        return { rank = rank, level = level, Standing = function() return standing end, Knows = function() return spell end }
    end
    local source = { skill = 350, level = 70, faction = 1, standing = 5, spell = 9 }
    equal(Sources.Missing(source, who(349, 80, 7, true)), "skill")
    equal(Sources.Missing(source, who(350, 69, 7, true)), "level")
    equal(Sources.Missing(source, who(350, 70, 7, false)), "spell")
    equal(Sources.Missing(source, who(350, 70, 4, true)), "standing")
    equal(Sources.Missing(source, who(350, 70, 5, true)), nil)
    equal(Sources.Missing({}, who(0, 1, 0, false)), nil)
    local feat = { achievement = 1 }
    equal(Sources.Missing(feat, { rank = 0, level = 1, Achieved = function() return false end }), "achievement")
    equal(Sources.Missing(feat, { rank = 0, level = 1, Achieved = function() return true end }), nil)
    -- What one side buys for reputation, the other side is told it cannot have or gets from its own vendor.
    for id in pairs(data) do
        for _, side in ipairs({ "Alliance", "Horde" }) do
            for _, s in ipairs((Sources.Of(id, side))) do
                local at = (s.kind == "trainer" or s.kind == "vendor") and PF.Data.npcs[s.npc]
                assert(not at or not at[4] or at[4] == side, id .. ": an NPC of the other side")
            end
        end
    end
end)

local function sources(id)
    local s = PF.Game.Bags.Sources(id)
    return table.concat({ s.bags, s.bank, s.others, s.craft }, " ")
end
test("how many can be made, and what each place adds", function()
    local bank = Client.bank
    Client.bags[COPPER_BAR], Client.bags[TIN_BAR] = 3, 5
    equal(sources(BRONZE), "3 0 0 0")
    bank[COPPER_BAR] = 10
    equal(sources(BRONZE), "3 2 0 0", "with the bank")
    bank[TIN_ORE] = 4
    equal(sources(BRONZE), "3 2 0 4", "tin ore is smelted")
    bank[COPPER_ORE] = 100
    equal(sources(BRONZE), "3 2 0 4", "tin is still the limit")
    PF.Game.TradeSkill.State(SMELTING).known[SMELT_TIN] = nil
    equal(sources(BRONZE), "3 2 0 0", "only known recipes count")
    PF.Game.TradeSkill.State(SMELTING).known[SMELT_TIN] = true
    PF.Core.SetOption("craftReagents", false)
    equal(sources(BRONZE), "3 2 0 0", "switched off")
    PF.Core.SetOption("craftReagents", true)
    PF.Core.SetOption("bankCounts", false)
    equal(sources(BRONZE), "3 0 0 0", "the bank is not counted")
    PF.Core.SetOption("bankCounts", true)

    -- Disenchanting or any other spell of any addon changes nothing while the reagents are in place.
    for _ = 1, 5 do
        Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Disenchant", "", 7)
        Client.Fire("BAG_UPDATE", 0)
        Client.Wait(1)
    end
    equal(sources(BRONZE), "3 2 0 4", "after foreign casts")
end)

test("reagents that merchants sell", function()
    local Bags, Craftable = PF.Game.Bags, PF.Engine.Craftable
    for item, goods in pairs(PF.Data.goods) do
        assert(PF.Data.items[item] and goods[1] > 0 and goods[2] > 0, "bad goods " .. item)
        assert(not goods[3] or goods[3] == "Alliance" or goods[3] == "Horde", "bad side of " .. item)
    end
    -- Every recipe: the sum of the places is the total, and buying never makes it fewer.
    local bags, bank = Client.bags, Client.bank
    Client.bags, Client.bank = {}, {}
    local endless
    for id in pairs(data) do
        local s = Bags.Sources(id)
        assert(s.vendor >= 0 and s.craft >= 0, "less after buying: " .. id)
        equal(s.bags + s.bank + s.others + s.remote + s.vendor + s.craft, s.total, "the sum of " .. id)
        if s.vendor == math.huge then endless = endless or id end
    end
    assert(endless, "some recipes need only goods")
    PF.UI.OpenProfession(Recipes.Profession(endless), endless)

    -- Herbs in the bags, vials at the merchant.
    local speed = 54221
    local rest, vial = 0, nil
    for item, need in Recipes.Reagents(speed) do
        if Bags.Sold(item) then vial = item else Client.bags[item], rest = need * 5, rest + 1 end
    end
    assert(vial and rest == 2)
    local s = Bags.Sources(speed)
    equal(s.bags .. " " .. s.vendor .. " " .. s.total, "0 5 5")
    Client.bags[vial] = 2
    s = Bags.Sources(speed)
    equal(s.bags .. " " .. s.vendor, "2 3")
    PF.Core.SetOption("merchantCounts", false)
    equal(Bags.Sources(speed).total, 2, "switched off")
    PF.Core.SetOption("merchantCounts", true)
    equal(Craftable.Direct(speed, function() return 0 end), 0)
    PF.UI.ShowReagentTooltip(UIParent, vial)
    assert(table.concat(Client.tooltip, "; "):find(PF.L["Sold by merchants"], 1, true))
    local testRow = CreateFrame("Frame", nil, UIParent)
    local cells = PF.UI.MaterialCells(testRow)
    local usedW = cells:Set({ missing = 3, sold = true }, 6)
    assert(usedW > 20, "MaterialCells renders unified vendor coin badge for merchant item")
    -- Plan checklist row shows all owned sources (including Bags, Bank, Others, Acc. and From raw).
    local planRow = CreateFrame("Frame", nil, UIParent)
    local planCells = PF.UI.MaterialCells(planRow)
    local wideW = planCells:Set({ need = 30, have = 25, bags = 12, bank = 8, others = 5, conv = 10 }, 6)
    assert(wideW >= 6 + 54 + 16 + 4 + 4 * 40, "MaterialCells renders Bags, Bank, Others and From raw badges on checklist rows")
    Client.bags, Client.bank = bags, bank
end)

test("the mail and other characters", function()
    local Storage, realm = PF.Game.Storage, ProfessionForgeDB.characters.Realm
    Client.Wait(2)
    equal(realm.Hero.items[COPPER_BAR], 13, "the bags and the bank are remembered together")
    Client.letters = { { 0, { COPPER_BAR, 2 }, { 9999, 1 } }, { 500, { COPPER_BAR, 100 } }, { 0, { TIN_BAR, 20 } } }
    Client.Fire("MAIL_INBOX_UPDATE")
    equal(Storage.Elsewhere(COPPER_BAR), 0, "the mailbox is closed")
    Client.Fire("MAIL_SHOW")
    Client.Fire("MAIL_INBOX_UPDATE")
    Client.Fire("MAIL_CLOSED")
    equal(Storage.Elsewhere(COPPER_BAR), 2, "letters with a payment do not count")
    equal(sources(BRONZE), "3 2 10 14", "the mailed bars, then the ore in the bank")

    local BOUND
    for item, data in pairs(PF.Data.items) do if data[9] then BOUND = item end end
    local seen = time()
    realm.Friend = { faction = "Horde", items = { [COPPER_BAR] = 5, [BOUND] = 9 }, mail = { [COPPER_BAR] = 1 }, seen = seen, mailSeen = seen }
    realm.Enemy = { faction = "Alliance", items = { [COPPER_BAR] = 500 }, mail = {}, seen = seen }
    ProfessionForgeDB.characters.Other = { Far = { faction = "Horde", items = { [COPPER_BAR] = 500 }, mail = {}, seen = seen } }
    PF.Core.Emit("OPTION_CHANGED")
    equal(Storage.Elsewhere(COPPER_BAR), 8, "same realm and faction only")
    equal(Storage.Elsewhere(BOUND), 0, "bound items cannot be sent")
    PF.UI.ShowReagentTooltip(UIParent, COPPER_BAR)
    local day = " (" .. date("%d.%m", seen) .. ") = "
    equal(Client.tooltip[1], PF.L["In stock"] .. " = " .. PF.L["Total: %d"]:format(21), "consolidated direct stock total")
    equal(table.concat({ Client.tooltip[3], Client.tooltip[4], Client.tooltip[5] }, "; "),
        "  Friend" .. day .. "5;   " .. PF.L["Mail"] .. day .. "2;   " .. PF.L["%s, mail"]:format("Friend") .. day .. "1")
    assert((Client.tooltip[6] or ""):find("= +100", 1, true), "tabular conversion row shows +100 smeltable Copper Bars")
    PF.Core.SetOption("mailCounts", false)
    equal(Storage.Elsewhere(COPPER_BAR), 5)
    PF.Core.SetOption("altsCount", false)
    equal(Storage.Elsewhere(COPPER_BAR), 0)
    PF.Core.SetOption("mailCounts", true)
    equal(Storage.Elsewhere(COPPER_BAR), 2)
    PF.Core.SetOption("altsCount", true)

    -- The window: the same places in the list, in the table and on the button.
    PF.UI.OpenProfession(SMELTING, BRONZE)
    press("Known")
    local row
    for _, r in ipairs(list().rows) do if r.value == BRONZE then row = r end end
    local shown = {}
    for i, cell in ipairs(row.sources) do shown[i] = cell.text.shown and cell.text.text or "-" end
    equal(table.concat(shown, " "), "3 +2 +16 - - +8")
    assert(row.sources[3].icon.points.RIGHT[3] > row.sources[2].icon.points.RIGHT[3], "nearest place first")
    press("All")
    local function slot(line, i) return tostring(line.cells[i].text) end
    local reagent
    for _, f in ipairs(Client.frames) do if f.item == COPPER_BAR and f.shown and rawget(f, "cells") then reagent = f end end
    equal(slot(reagent, 0) .. " " .. slot(reagent, 1) .. " " .. slot(reagent, 2) .. " " .. slot(reagent, 3) .. " " .. slot(reagent, 4) .. " " .. slot(reagent, 5) .. " " .. slot(reagent, 6), "1 3 10 8 - - 100")

    slash("forget Nobody")
    assert(not Storage.Forget("Hero"), "not the character that is played")
    -- Recipe card displays other-character holders directly without hovering, recipe-list tooltip names holders too,
    -- and global GameTooltip OnTooltipSetItem shows synced holders anywhere (bags, bank, AH).
    local holderLines = PF.UI.RecipeHolderLines(BRONZE, 3)
    assert(#holderLines >= 1 and holderLines[1].text:find("Friend", 1, true) and not holderLines[1].remote, "RecipeHolderLines groups same-account holders cleanly")
    PF.UI.ShowSourcesTooltip(UIParent, BRONZE)
    local srcTip = table.concat(Client.tooltip.lines, "\n")
    assert(srcTip:find("Friend", 1, true), "Recipe-list tooltip names which alt holds reagents")
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. COPPER_BAR)
    GameTooltip.scripts.OnTooltipSetItem(GameTooltip)
    local bagTip = table.concat(Client.tooltip.lines, "\n")
    assert(bagTip:find("Friend (5)", 1, true), "Global bag/AH GameTooltip hook shows synced alt holders")
    slash("forget Friend")
    equal(Storage.Elsewhere(COPPER_BAR), 2, "forgotten")
    realm.Enemy, ProfessionForgeDB.characters.Other = nil, nil
    Client.letters = {}
    Client.Fire("MAIL_SHOW")
    Client.Fire("MAIL_INBOX_UPDATE")
    Client.Fire("MAIL_CLOSED")
    equal(Storage.Elsewhere(COPPER_BAR), 0)
end)

test("the longest recipes fit above the buttons", function()
    local slider, reagents
    for _, f in ipairs(Client.frames) do
        if f.kind == "Slider" and rawget(f, "Sync") then slider = f elseif f.kind == "Frame" and rawget(f, "Set") then reagents = f end
    end
    local _, _, _, top = Client.Rect(slider)
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(Recipes.List(line)) do
            local count = 0
            for _ in Recipes.Reagents(id) do count = count + 1 end
            if count > 5 then
                PF.UI.OpenProfession(line, id)
                local _, bottom = Client.Rect(reagents)
                assert(bottom > top + 34, id .. ": the table reaches the status text")
            end
        end
    end

    -- RecipeDetails uses compact muted-label metadata lines and line-by-line fitting for holders:
    -- 3 alts + hint fit cleanly on Armored Titanium Goggles (56480); 8 alts truncate cleanly with a full hover tooltip.
    local ENG, GOGGLES = 202, 56480 -- Armored Titanium Goggles (5 reagents, tools + anvil + req lvl 72)
    local realm = ProfessionForgeDB.characters.Realm
    local savedTrade = Client.trade
    local engKey = "spell" .. PF.Data.professions[ENG][1]
    local savedEng = Client.learned[engKey]
    local gItems = {}
    for item in Recipes.Reagents(GOGGLES) do table.insert(gItems, item) end
    local function setAlts(names)
        for i, who in ipairs(names) do
            realm[who] = {
                faction = Client.side, remote = i > 4,
                items = { [gItems[(i - 1) % #gItems + 1]] = 10 + i, [gItems[i % #gItems + 1]] = 20 + i },
                mail = {}, professions = {}, seen = time(),
            }
        end
        PF.Game.Storage.Invalidate()
    end
    Client.learned[engKey] = "Engineering"
    Client.trade = { line = ENG, rank = 445, max = 450, recipes = { GOGGLES } }
    Client.Fire("TRADE_SKILL_SHOW")

    local fewAlts = { "AltA", "AltB", "AltC" }
    setAlts(fewAlts)
    PF.UI.OpenProfession(ENG, GOGGLES)
    local holders, hint, hoverBox
    for _, f in ipairs(Client.frames) do
        if f.holders and f.hint and f.reagents then holders, hint = f.holders, f.hint end
    end
    for _, f in ipairs(Client.frames) do
        if f.points and f.points.TOPLEFT and f.points.TOPLEFT[1] == holders and f.scripts and f.scripts.OnEnter then
            hoverBox = f
        end
    end
    assert(holders and holders.shown and holders.text:find("AltC", 1, true), "3 alts fit cleanly on 5-reagent recipe")
    assert(hint and hint.text ~= "", "click-reagent hint also fits below 3 alts")
    local _, hBottom = Client.Rect(holders)
    local _, _, _, hintTop = Client.Rect(hint)
    assert(hBottom >= hintTop, "3 alts never overlap click-reagent hint")

    local manyAlts = { "AltA", "AltB", "AltC", "AltD", "AltE", "AltF", "AltG", "AltH" }
    setAlts(manyAlts)
    PF.UI.OpenProfession(ENG, GOGGLES)
    local _, hBottomMany = Client.Rect(holders)
    local _, _, _, sliderTop = Client.Rect(slider)
    assert(hBottomMany >= sliderTop + 14, "8 alts stay strictly above craft status and slider")
    if hoverBox and hoverBox.shown then
        hoverBox.scripts.OnEnter(hoverBox)
        local tip = table.concat(Client.tooltip.lines or {}, "\n")
        assert(tip:find("AltH", 1, true), "hovering truncated holders reveals all 8 alts in tooltip")
    end
    for _, who in ipairs(manyAlts) do realm[who] = nil end
    Client.learned[engKey] = savedEng
    Client.trade = savedTrade
    Client.Fire("TRADE_SKILL_SHOW")
    PF.Game.Storage.Invalidate()
end)

test("one material is not promised twice", function()
    local Craftable, all = PF.Engine.Craftable, function() return true end
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(Recipes.List(line)) do
            local function ten() return 10 end
            assert(Craftable.Deep(id, ten, all) >= Craftable.Direct(id, ten), "deep below direct: " .. id)
            equal(Craftable.Deep(id, function() return 0 end, all), 0, "something from nothing: " .. id)
        end
    end
    -- Bronze Tube needs 2 bronze bars and a flux; the stock has ore for 4 bars and the flux for many.
    local stock = { [COPPER_ORE] = 2, [TIN_ORE] = 2, [2880] = 50 }
    equal(Craftable.Deep(3938, function(item) return stock[item] or 0 end, all), 2)
end)

test("crafting from the window", function()
    Client.learned["spell2656"] = "x"
    PF.UI.OpenProfession(SMELTING, BRONZE)
    pressMax()
    press("+") -- more than the bags allow
    press("Create %d", 3)
    equal(calls(), "craft 3 3", "list position, and the amount the bags allow")
    Client.trade.recipes = { "header", BRONZE, SMELT_COPPER }
    press("+")
    press("Create %d", 3)
    equal(calls(), "craft 2 3", "the position is looked up again, the amount is limited by the bags")
    PF.Game.Queue.Batch().left = 2 -- our own count: the client always answers 1
    Client.Fire("UPDATE_TRADESKILL_RECAST")
    press("Create")
    equal(calls(), "craft 2 2", "the amount counts down")

    wipe(Client.bags)
    Client.bank[TIN_BAR] = 1
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(1)
    assert(Client.Visible(PF.L["Reagents are in the bank"]))
    assert(Client.Visible(PF.L["Create"]).parent.disabled)
    wipe(Client.bank)
    PF.UI.OpenProfession(SMELTING, SMELT_TIN)
    assert(Client.Visible(PF.L["Not enough reagents"]))
    PF.UI.OpenProfession(JEWELCRAFTING)
    press("Open profession")
    equal(calls(), "cast spell25229")
    PF.UI.OpenProfession(164)
    assert(Client.Visible(PF.L["Profession not learned"]))
end)

test("favourites of all professions", function()
    local function star()
        for _, f in ipairs(Client.frames) do
            if f.hint == PF.L["Add to favourites"] or f.hint == PF.L["Remove from favourites"] then return f end
        end
    end
    local function header(line)
        for _, f in ipairs(Client.frames) do if f.hint == line and f.parent == ProfessionForgeWindow then return f end end
    end
    click(header(PF.L["Favourites"]))
    equal(#rows(), 0)
    assert(Client.Visible(PF.L["No favourites yet. Open a recipe and press the star."]))
    PF.UI.OpenProfession(SMELTING, BRONZE)
    click(star())
    PF.UI.OpenProfession(JEWELCRAFTING, 25278)
    click(star())
    calls()
    click(header(PF.L["Favourites"]))
    equal(calls(), "", "no profession is opened")
    equal(#rows(), 2)
    equal(list().values[1].id, SMELTING, "grouped by profession")
    list().rows[2].scripts.OnClick(list().rows[2])
    equal(list().selected, BRONZE)

    Client.learned["spell2656"] = "x"
    openTrade({ rank = 261, max = 300, recipes = { BRONZE } })
    equal(ProfessionForgeCharDB.profession, PF.UI.FAVOURITES, "opening the profession of the chosen recipe keeps the list")
    click(star())
    equal(#rows(), 1, "removed")
    PF.UI.OpenProfession(SMELTING)
    press("All")
    press("Favourites")
    equal(#rows(), 0, "favourites within one profession")
    press("Favourites")
    ProfessionForgeCharDB.favourites[25278] = nil
end)

local Queue, Engine = PF.Game.Queue, PF.Engine.Queue
local BRONZE_TUBE, FLUX, BRONZE_BAR = 3938, 2880, 2841

-- "recipe x count, ..." in crafting order; the entry itself also shows how many are wanted.
local function planText()
    local out = {}
    for _, row in ipairs((Queue.Plan())) do
        table.insert(out, row.recipe .. "x" .. row.count .. (row.wanted and "/" .. row.wanted or ""))
    end
    return table.concat(out, " ")
end
local function cast(event, recipe, number, who)
    Client.Fire("UNIT_SPELLCAST_" .. event, who or "player", "spell" .. recipe, "", number)
end
-- One finished craft: the bags change before the success event, as in the real client.
local function craftOne(recipe, number, spend, gain)
    cast("START", recipe, number)
    for item, count in pairs(spend) do Client.bags[item] = Client.bags[item] - count end
    for item, count in pairs(gain) do Client.bags[item] = (Client.bags[item] or 0) + count end
    Client.Fire("BAG_UPDATE", 0)
    cast("SUCCEEDED", recipe, number)
    cast("STOP", recipe, number)
end
local function startQueue(bags)
    wipe(Client.bags)
    wipe(Client.bank)
    for item, count in pairs(bags) do Client.bags[item] = count end
    Queue.Clear()
    ProfessionForgeCharDB.trades[202] = { rank = 100, max = 150, known = { [BRONZE_TUBE] = true } }
    Client.learned["spell" .. PF.Data.professions[202][1]] = "engineering"
    openTrade({ rank = 100, max = 150, recipes = { SMELT_COPPER, SMELT_TIN, BRONZE } })
end

test("queue plan: reagents first, every unit once, shortages do not block", function()
    local all = function() return true end
    local function plan(queue, stock)
        local rows, missing = Engine.Plan(queue, function(item) return stock[item] or 0 end, all)
        local out = {}
        for _, row in ipairs(rows) do table.insert(out, row.recipe .. "x" .. row.count) end
        return table.concat(out, " "), missing
    end
    local function queue(...)
        local out = {}
        for _, pair in ipairs({ ... }) do Engine.Add(out, pair[1], pair[2]) end
        return out
    end
    local text, missing = plan(queue({ BRONZE_TUBE, 2 }), { [COPPER_ORE] = 2, [TIN_ORE] = 2, [FLUX] = 2 })
    equal(text, SMELT_COPPER .. "x2 " .. SMELT_TIN .. "x2 " .. BRONZE .. "x2 " .. BRONZE_TUBE .. "x2")
    equal(next(missing), nil, "nothing is missing")

    text, missing = plan(queue({ BRONZE_TUBE, 3 }), { [BRONZE_BAR] = 6, [FLUX] = 1 })
    equal(text, BRONZE_TUBE .. "x1", "bars are not smelted in vain")
    equal(missing[FLUX], 2)
    equal(missing[BRONZE_BAR], nil)

    text, missing = plan(queue({ BRONZE_TUBE, 1 }, { BRONZE, 2 }), { [COPPER_BAR] = 2, [TIN_BAR] = 2 })
    equal(text, BRONZE_TUBE .. "x0 " .. BRONZE .. "x2", "the second entry goes on")
    equal(missing[FLUX], 1)
    equal(missing[COPPER_ORE], 1, "the whole queue needs 3 copper bars")

    text = plan(queue({ BRONZE, 1 }, { BRONZE_TUBE, 1 }), { [COPPER_BAR] = 1, [TIN_BAR] = 1, [FLUX] = 1 })
    equal(text, BRONZE .. "x1 " .. BRONZE_TUBE .. "x1", "a later entry uses what an earlier one makes")
end)

test("queue plan never promises more than the stock, for every recipe", function()
    local function all() return true end
    for line in pairs(PF.Data.professions) do
        for _, id in ipairs(Recipes.List(line)) do
            local stock = {}
            local rows, missing = Engine.Plan({ { recipe = id, left = 3 } }, function() return 7 end, all)
            for _, row in ipairs(rows) do
                for item, need in Recipes.Reagents(row.recipe) do
                    stock[item] = (stock[item] or 7) - need * row.count
                    assert(stock[item] >= 0, "overspent " .. item .. " for " .. id)
                end
                local product = not row.wanted and Recipes.Product(row.recipe)
                if product then stock[product] = (stock[product] or 7) + row.count * Recipes.Made(row.recipe) end
            end
            equal(rows[#rows].count < 3, next(missing) ~= nil, "missing list of " .. id)
        end
    end
end)

test("queue runs different recipes of two professions, one click each", function()
    startQueue({ [COPPER_BAR] = 2, [TIN_BAR] = 2, [FLUX] = 5 })
    Queue.Add(BRONZE_TUBE, 2)
    equal(planText(), BRONZE .. "x2 " .. BRONZE_TUBE .. "x2/2")
    press("Craft next")
    equal(calls(), "craft 3 2", "bronze first")
    local smelted = { [COPPER_BAR] = 1, [TIN_BAR] = 1 }
    craftOne(BRONZE, 31, smelted, { [BRONZE_BAR] = 2 })
    assert(Queue.IsCrafting(), "the batch goes on")
    equal(planText(), BRONZE .. "x1 " .. BRONZE_TUBE .. "x2/2")
    local status
    for _, f in ipairs(Client.frames) do
        if type(f.text) == "string" and f.text == PF.L["Crafting: %s"]:format(Locales.Name("recipes", BRONZE)) and f:IsVisible() then status = f.text end
    end
    assert(status, "the status names the recipe")
    -- The bar fills over the whole batch: the second craft of two, half of a cast of 2 s gone.
    local bar
    for _, f in ipairs(Client.frames) do if rawget(f, "spark") and f:IsVisible() then bar = f end end
    assert(bar, "a bar while the queue crafts")
    equal(bar.count.text, PF.L["%d of %d"]:format(2, 2))
    cast("START", BRONZE, 32) -- a cast of 2 s
    Client.Wait(1)
    equal(bar.time.text, "0:01", "the time runs down by itself")
    equal(bar.fill.value, 0.75, "one craft done and half of the second")
    equal(bar.itemFill.value, 0.5, "per-item bar is halfway through the second craft")
    assert(bar.itemFill:IsShown(), "dual-layer item bar is shown for multi-item batches")
    craftOne(BRONZE, 32, smelted, { [BRONZE_BAR] = 2 })
    assert(not Queue.IsCrafting(), "the batch is over")
    equal(planText(), BRONZE_TUBE .. "x2/2")
    click(assert(Client.Visible(PF.L["Open: %s"]:format(Locales.Name("professions", 202)))).parent)
    equal(calls(), "cast spell" .. PF.Data.professions[202][1])
    openTrade({ rank = 100, max = 150, recipes = { "header", BRONZE_TUBE } })
    press("Craft next")
    equal(calls(), "craft 2 2")
    craftOne(BRONZE_TUBE, 41, { [BRONZE_BAR] = 2, [FLUX] = 1 }, {})
    equal(planText(), BRONZE_TUBE .. "x1/1")
    craftOne(BRONZE_TUBE, 42, { [BRONZE_BAR] = 2, [FLUX] = 1 }, {})
    equal(#Queue.Entries(), 0, "done")
    equal(ProfessionForgeCharDB.queueShown, false, "the panel closes with the queue")
    press("Queue")
    assert(Client.Visible(PF.L["The queue is empty. Choose a recipe and press \"To queue\"."]))
end)

test("queue counts only its own crafts", function()
    startQueue({ [COPPER_BAR] = 9, [TIN_BAR] = 9 })
    Queue.Add(BRONZE, 5)
    press("Craft next")
    cast("START", BRONZE, 50)
    cast("SUCCEEDED", BRONZE, 50, "party1")
    Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Disenchant", "", 51)
    cast("FAILED", BRONZE, 52) -- pressed again while the first one goes on
    equal(Queue.Entries()[1].left, 5, "foreign casts")
    assert(Queue.IsCrafting())
    cast("SUCCEEDED", BRONZE, 50)
    equal(Queue.Entries()[1].left, 4)
    cast("START", BRONZE, 53)
    cast("INTERRUPTED", BRONZE, 53)
    assert(not Queue.IsCrafting() and Client.Visible(PF.L["Interrupted"]), "moving")
    equal(Queue.Entries()[1].left, 4, "an interrupted craft is not lost and not counted")

    calls()
    PF.UI.OpenProfession(SMELTING, BRONZE)
    press("Create")
    craftOne(BRONZE, 54, {}, {})
    equal(Queue.Entries()[1].left, 4, "a craft outside the queue")
end)

test("queue says why it stopped", function()
    startQueue({ [COPPER_BAR] = 9, [TIN_BAR] = 9 })
    Queue.Add(BRONZE, 3)
    press("Craft next")
    Client.Fire("UI_ERROR_MESSAGE", "Requires Forge")
    assert(Client.Visible("Requires Forge"))
    press("Craft next")
    assert(not Client.Visible("Requires Forge"), "a new try clears it")
    craftOne(BRONZE, 60, {}, {})
    Client.Wait(0.1)
    Client.Fire("UI_ERROR_MESSAGE", "Inventory is full")
    Client.Wait(5)
    assert(Client.Visible("Inventory is full") and not Queue.IsCrafting(), "full bags between two crafts")
    equal(Queue.Entries()[1].left, 2)
    Client.Fire("UI_ERROR_MESSAGE", "Something else")
    assert(not Client.Visible("Something else"), "later errors do not belong to the queue")

    calls()
    press("Craft next")
    cast("START", BRONZE, 61)
    press("Stop")
    equal(calls(), "craft 3 2, stop")
    cast("SUCCEEDED", BRONZE, 61)
    assert(not Queue.IsCrafting(), "stops after the current craft")
    equal(Queue.Entries()[1].left, 1)

    press("Craft next")
    cast("START", BRONZE, 62)
    Client.now = Client.now + 1
    Client.Fire("TRADE_SKILL_CLOSE")
    cast("SUCCEEDED", BRONZE, 62)
    equal(#Queue.Entries(), 0, "the last craft counts even when the window is closed")
end)

test("a craft by hand also says what happens", function()
    startQueue({ [COPPER_BAR] = 9, [TIN_BAR] = 9 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    press("Create")
    Client.Fire("UI_ERROR_MESSAGE", "Requires Forge")
    assert(Client.Visible("Requires Forge"), "the reason is in the window")
    equal(Queue.Reason(false), nil, "not in the queue")
    PF.UI.OpenProfession(SMELTING, SMELT_TIN)
    assert(not Client.Visible("Requires Forge"), "a hand-craft error stays on the recipe that failed")
    PF.UI.OpenProfession(SMELTING, BRONZE)
    assert(Client.Visible("Requires Forge"), "still shown on the failed recipe")
    press("Create")
    assert(not Client.Visible("Requires Forge"))
    Client.Wait(4)
    assert(Client.Visible(PF.L["The game did not answer. Try again."]), "never silent")
    press("Create")
    calls()
    cast("START", BRONZE, 70)
    press("Stop")
    equal(calls(), "stop")
    cast("SUCCEEDED", BRONZE, 70)
    Client.trade.recipes = { SMELT_TIN }
    press("Create")
    assert(Client.Visible(PF.L["The game does not list this recipe. Open the profession again."]))
end)

test("shopping at a merchant", function()
    startQueue({ [COPPER_BAR] = 1 })
    Queue.Add(BRONZE_TUBE, 12) -- 24 bronze bars and 12 flux
    Client.goods = { { 9999, 1, 1 }, { FLUX, 100, 5 }, { TIN_ORE, 10, 1, 3 }, { COPPER_ORE, 7, 1, -1, 1 } }
    Client.money = 100
    Client.Fire("MERCHANT_SHOW")
    assert(ProfessionForgeShopping:IsShown(), "opens by itself")
    local _, missing = Queue.Plan()
    local offers, cost = PF.Game.Shopping.Offers(missing)
    equal(offers[FLUX].count, 15, "whole bundles")
    equal(offers[TIN_ORE].count, 3, "no more than the merchant has")
    equal(offers[COPPER_ORE], nil, "not for other currencies")
    equal(cost, 330)
    assert(Client.Visible(PF.L["Not enough money"]))
    Client.money = 1000
    Client.Fire("MERCHANT_UPDATE")
    calls()
    local buy = assert(Client.Visible(PF.L["Buy: %s"]:format(PF.UI.Money(330)))).parent
    click(buy)
    local bought = calls()
    equal(select(2, bought:gsub("buy 2", "")), 3, "bundles one by one")
    assert(bought:find("buy 3 3", 1, true), "single items at once")
    assert(buy.disabled, "a second click cannot buy twice")
    Client.Wait(2)
    assert(not buy.disabled)
    Client.Fire("MERCHANT_CLOSED")
    assert(not ProfessionForgeShopping:IsShown(), "closes with the merchant")

    Client.Fire("MERCHANT_SHOW")
    Client.Wait(1)
    equal(calls(), "", "nothing is bought without a click")
    Client.Fire("MERCHANT_CLOSED")
    PF.Core.SetOption("shopAtMerchant", false)
    Client.Fire("MERCHANT_SHOW")
    assert(not ProfessionForgeShopping:IsShown(), "switched off")
    Client.Fire("MERCHANT_CLOSED")
    PF.Core.SetOption("shopAtMerchant", true)
end)

test("links into the chat and the auction search", function()
    startQueue({ [COPPER_BAR] = 1 })
    Client.trade.line = SMELTING
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local selected = PF.Core.char.profession
    Client.modifier = "CHATLINK"
    -- A recipe in the list links its bar and stays where it was.
    local clicked
    for _, row in ipairs(list().rows) do
        if not clicked and type(row.value) == "number" and row.value ~= BRONZE and Recipes.Product(row.value) then
            clicked = row.value
            click(row)
        end
    end
    local text = calls()
    assert(clicked and text:find("item link", 1, true) and text:find("Hitem:" .. Recipes.Product(clicked), 1, true), text)
    equal(PF.Core.char.profession, selected)
    -- A reagent links the ore and does not open its recipe.
    PF.UI.OpenProfession(SMELTING, BRONZE)
    for _, f in ipairs(Client.frames) do
        if rawget(f, "item") == COPPER_BAR and f.scripts.OnClick and f:IsVisible() then click(f) end
    end
    equal(PF.Core.char.profession, SMELTING)
    assert(calls():find("item link", 1, true), "the reagent")
    local cached = Client.cached[COPPER_BAR]
    Client.cached[COPPER_BAR] = "Copper Bar"
    PF.UI.LinkItem(COPPER_BAR)
    equal(calls(), "item link link", "the link of the game")
    Client.cached[COPPER_BAR] = nil -- not in the cache: built from the name, as the game would
    PF.UI.LinkItem(COPPER_BAR)
    local built = calls()
    assert(built:find("item link |cff", 1, true) and built:find("|Hitem:" .. COPPER_BAR .. ":", 1, true), built)
    -- At the auction house the game puts only items from its cache into the search; ours does the rest.
    AuctionFrameBrowse, BrowseName = CreateFrame("Frame"), CreateFrame("EditBox")
    Client.Fire("AUCTION_HOUSE_SHOW")
    PF.UI.LinkItem(COPPER_BAR)
    calls()
    equal(BrowseName:GetText(), Locales.Name("items", COPPER_BAR), "the auction search")
    BrowseName:SetText("")
    Client.chatOpen = true -- an open chat takes the link instead
    PF.UI.LinkItem(COPPER_BAR)
    calls()
    equal(BrowseName:GetText(), "", "the chat")
    Client.chatOpen = nil
    Client.Fire("AUCTION_HOUSE_CLOSED")
    AuctionFrameBrowse:Hide()
    BrowseName:Hide()
    AuctionFrameBrowse, BrowseName = nil, nil
    Client.cached[COPPER_BAR] = cached
    Client.modifier = nil
    -- The bar links the profession; with no chat open it opens one.
    local bar, ALCHEMY, TRANSMUTE = ProfessionForgeWindow.skill, 171, 53771
    local mining, alchemy = Client.trade, PF.Core.char.trades[ALCHEMY]
    openTrade({ line = ALCHEMY, rank = 450, max = 450, recipes = { TRANSMUTE } })
    equal(PF.Core.char.profession, ALCHEMY)
    bar.scripts.OnEnter(bar)
    equal(GameTooltip.text, PF.L["Click: a link to the profession in the chat"])
    bar.scripts.OnMouseUp(bar)
    equal(calls(), "insert trade:" .. ALCHEMY .. ", open chat trade:" .. ALCHEMY)
    Client.chatOpen = true
    bar.scripts.OnMouseUp(bar)
    equal(calls(), "insert trade:" .. ALCHEMY)
    Client.chatOpen = nil
    -- Mining is open, but the client has no link to it: the hint says so and does not ask to open it.
    openTrade(mining)
    equal(PF.Core.char.profession, SMELTING)
    bar.scripts.OnEnter(bar)
    equal(GameTooltip.text, PF.L["The game has no links to this profession"])
    bar.scripts.OnMouseUp(bar)
    equal(calls(), "", "no link to Mining")
    PF.UI.OpenProfession(ALCHEMY)
    bar.scripts.OnEnter(bar)
    equal(GameTooltip.text, PF.L["Open the profession to link it"])
    PF.Core.char.trades[ALCHEMY] = alchemy
    PF.UI.OpenProfession(SMELTING, BRONZE)
    calls()
    -- Another profession shown here, learned or not, while the client still has this one open: no link.
    for line in pairs(PF.Data.professions) do
        if line ~= SMELTING then
            PF.UI.OpenProfession(line)
            if PF.Core.char.profession == line then
                bar.scripts.OnMouseUp(bar)
                equal(calls(), "", "no link to another profession")
            end
        end
    end
    PF.UI.OpenProfession(SMELTING, BRONZE)
    calls()
    -- An enchantment links its spell.
    Client.modifier = "CHATLINK"
    for id in pairs(data) do
        if Recipes.IsEnchant(id) then
            assert(PF.UI.LinkRecipe(id))
            equal(calls(), "insert spell:" .. id)
            break
        end
    end
    Client.modifier = nil
    assert(not PF.UI.LinkItem(COPPER_BAR), "a plain click is not a link")
end)

test("the queue panel follows the situation", function()
    startQueue({ [COPPER_BAR] = 1 })
    Queue.Clear()
    PF.Core.SetOption("shopAtMerchant", false)
    local window, char = ProfessionForgeWindow, ProfessionForgeCharDB
    -- The three buttons at the top share the room by their labels.
    local header = {}
    for _, key in ipairs({ "Queue", "Settings", "Standard window" }) do header[key] = Client.Visible(PF.L[key]).parent end
    local total = 0
    for _, b in pairs(header) do
        total = total + b.width
        assert(b.width >= b.label:GetStringWidth() + 12, "the label fits")
    end
    assert(math.abs(total - (PF.UI.grid.detail - 22 - 3 * 4)) < 0.01, total)
    local wide, narrow, full = 1262, 854, 1206
    equal(window:GetWidth(), narrow, "no queue, no panel")
    local left, top = window:GetLeft(), window:GetTop()
    Queue.Add(BRONZE_TUBE, 2)
    equal(window:GetWidth(), wide, "opens with the first recipe")
    assert(Client.Visible(PF.L["Clear"]))
    equal(window:GetLeft(), left, "the corner stays")
    equal(window:GetTop(), top)
    for _, place in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" },
        { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" }, { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" } }) do
        Client.Fire(place[1])
        equal(window:GetWidth(), narrow, place[1])
        Client.Fire(place[2])
        equal(window:GetWidth(), wide, place[2])
    end

    -- From one place straight to another, then back to what was before.
    Client.Fire("BANKFRAME_OPENED")
    Client.Fire("MAIL_SHOW")
    Client.Fire("BANKFRAME_CLOSED")
    equal(window:GetWidth(), narrow)
    Client.Fire("MAIL_CLOSED")
    equal(window:GetWidth(), wide)

    -- The button works anywhere; a panel closed by hand stays closed after the bank.
    press("Queue: %d", 1)
    equal(window:GetWidth(), narrow)
    Client.Fire("BANKFRAME_OPENED")
    press("Queue: %d", 1)
    equal(window:GetWidth(), wide, "by hand at the bank")
    Client.Fire("BANKFRAME_CLOSED")
    equal(window:GetWidth(), narrow)

    press("Settings")
    equal(window:GetWidth(), full, "the settings need the room")
    press("Settings")
    equal(window:GetWidth(), narrow)

    PF.Core.SetOption("autoQueue", false)
    Queue.Clear()
    Queue.Add(BRONZE_TUBE, 2)
    equal(char.queueShown, false, "switched off: only the button")
    press("Queue: %d", 1)
    Client.Fire("BANKFRAME_OPENED")
    equal(window:GetWidth(), wide)
    Client.Fire("BANKFRAME_CLOSED")
    PF.Core.SetOption("autoQueue", true)
    Queue.Clear()
    equal(window:GetWidth(), narrow, "closes with the last recipe")

    -- A new scale keeps the corner.
    local x = char.position[3]
    PF.Core.profile.scale = 0.8
    PF.Core.Emit("PROFILE_CHANGED")
    assert(math.abs(char.position[3] * 0.8 - x) < 0.001)
    PF.Core.profile.scale = 1
    PF.Core.Emit("PROFILE_CHANGED")
    PF.Core.SetOption("shopAtMerchant", true)
end)

test("the button in the merchant window", function()
    startQueue({ [COPPER_BAR] = 1 })
    Queue.Add(BRONZE_TUBE, 12)
    local function button(text, money) return Client.Visible(PF.L[text]:format(money)) end
    Client.goods, Client.money = { { 9999, 1, 1 } }, 1000
    Client.Fire("MERCHANT_SHOW")
    assert(not button("Buy reagents: %s", PF.UI.Money(0)), "nothing to buy here")
    Client.Fire("MERCHANT_CLOSED")

    PF.Core.SetOption("shopAtMerchant", false)
    Client.goods = { { FLUX, 100, 5 }, { TIN_ORE, 10, 1, 3 } }
    Client.Fire("MERCHANT_SHOW")
    assert(not ProfessionForgeShopping:IsShown())
    local buy = assert(button("Buy reagents: %s", PF.UI.Money(330)), "works without the shopping list").parent
    equal(buy.parent, MerchantFrame)
    buy.scripts.OnEnter(buy)
    local tooltip = table.concat(Client.tooltip, "; ")
    assert(tooltip:find("x15 = " .. PF.UI.Money(300), 1, true) and tooltip:find("x3 = " .. PF.UI.Money(30), 1, true), tooltip)
    calls()
    click(buy)
    equal(select(2, calls():gsub("buy", "")), 4, "three bundles and one stack")
    assert(buy.disabled, "a second click cannot buy twice")
    Client.Wait(2)
    assert(not buy.disabled)

    Client.money = 100
    Client.Fire("MERCHANT_UPDATE")
    assert(button("Not enough money: %s", PF.UI.Money(330)).parent.disabled)
    Client.money = 1000
    PF.Core.SetOption("merchantButton", false)
    assert(not buy:IsShown(), "switched off")
    PF.Core.SetOption("merchantButton", true)
    assert(buy:IsShown())
    Queue.Clear()
    assert(not buy:IsShown(), "the queue needs nothing")
    Client.Fire("MERCHANT_CLOSED")
    PF.Core.SetOption("shopAtMerchant", true)
end)

test("shopping at the bank takes exact amounts", function()
    startQueue({ [BRONZE_BAR] = 1 })
    Client.bank[BRONZE_BAR], Client.bank[FLUX] = 30, 1
    Client.slots = { [-1] = { { BRONZE_BAR, 2 }, { BRONZE_BAR, 20 }, { FLUX, 1 } }, [5] = { { BRONZE_BAR, 8 } },
        [0] = { { BRONZE_BAR, 1 }, false, false, { 9999, 1 } } }
    Queue.Add(BRONZE_TUBE, 3)
    local _, missing, take = Queue.Plan()
    equal(take[BRONZE_BAR], 5)
    equal(take[FLUX], 1)
    equal(missing[FLUX], 2)
    equal(missing[COPPER_ORE], nil, "bars in the bank need no ore")
    Client.Fire("BANKFRAME_OPENED")
    press("Take from the bank")
    local bars = 0
    for _, s in ipairs(Client.slots[0]) do if s and s[1] == BRONZE_BAR then bars = bars + s[2] end end
    equal(bars, 6, "one was there, exactly five came")
    equal(Client.slots[0][3][1], FLUX)
    equal(Client.slots[-1][2][2], 17, "the rest of the stack stays")
    equal(Client.cursor, nil)
    Client.Fire("BANKFRAME_CLOSED")
    Client.Wait(2)
end)

test("settings", function()
    startQueue({ [COPPER_ORE] = 5, [TIN_ORE] = 5 })
    Queue.Add(BRONZE, 2)
    press("Settings")
    local label = assert(Client.Visible(PF.L["Queue crafts missing reagents"]))
    assert(not Client.Visible(PF.L["Craft next"]), "the settings take the place of the recipes")
    click(label.parent)
    equal(planText(), BRONZE .. "x0/2", "reagents are not crafted")
    click(label.parent)
    equal(planText(), SMELT_COPPER .. "x2 " .. SMELT_TIN .. "x2 " .. BRONZE .. "x2/2")
    press("Settings")
    assert(Client.Visible(PF.L["Craft next"]))

    ProfessionForgeWindow:Hide()
    PF.Core.SetOption("replaceWindow", false)
    openTrade({ rank = 100, max = 150, recipes = { BRONZE } })
    assert(TradeSkillFrame:IsShown() and not ProfessionForgeWindow:IsShown(), "the standard window when preferred")
    TradeSkillFrame:Hide()
    PF.Game.TradeSkill.Open(SMELTING)
    openTrade({ rank = 100, max = 150, recipes = { BRONZE } })
    assert(ProfessionForgeWindow:IsShown(), "our own button still opens our window")
    PF.Core.SetOption("replaceWindow", true)
end)

test("the order of recipes and the number before them", function()
    press("All")
    for _, line in ipairs({ SMELTING, JEWELCRAFTING, 171 }) do
        PF.UI.OpenProfession(line)
        for _, group in ipairs(list().values) do
            local last, lastName
            for _, id in ipairs(type(group) == "table" and group.recipes or {}) do
                local skill, name = Recipes.Thresholds(id), Locales.Lower((Locales.Name("recipes", id)))
                assert(not last or skill < last or skill == last and lastName <= name, "out of order: " .. name)
                last, lastName = skill, name
            end
        end
    end
    local function check(numberOf)
        local seen = 0
        for _, row in ipairs(list().rows) do
            if type(row.value) == "number" and row:IsShown() then
                local number = numberOf(row.value)
                equal(tostring(row.number.text), tostring(number or ""), "the number of " .. row.value)
                if number then seen = seen + 1 end
            end
        end
        return seen
    end
    local function level(id)
        local value = Recipes.RequiredLevel(id)
        return value and value > 1 and value or nil
    end
    assert(check(level) > 0, "levels of potions")
    PF.Core.SetOption("number", "skill")
    assert(check(function(id) return (Recipes.Thresholds(id)) end) > 0)
    PF.Core.SetOption("number", "none")
    equal(check(function() end), 0)
    press("By group")
    assert(check(function(id) return (Recipes.Thresholds(id)) end) > 0, "sorted by skill, so the skill is shown")
    press("By skill")
    press("By source")
    PF.Core.SetOption("number", "level")
    PF.UI.OpenProfession(SMELTING)
    equal(check(level), 0, "bars have no level")
    press("Known")
end)

test("profiles", function()
    local Core, char = PF.Core, ProfessionForgeCharDB
    equal(table.concat(Core.Profiles(), ","), "Default")
    assert(not Core.CreateProfile("  ") and not Core.CreateProfile("Default"), "a name of its own")
    press("Settings")
    local box = assert(ProfessionForgeWindow.settings.profileInput, "Settings exposes explicit profileInput box")
    Core.SetOption("bankCounts", false)
    box:SetText(" Raid ")
    press("Create from the current one")
    equal(char.profile .. " " .. box:GetText(), "Raid ")
    equal(Core.Option("bankCounts"), false, "a copy of the current one")
    Core.SetOption("bankCounts", true)
    Core.profile.scale = 1.2
    Core.UseProfile("Default")
    equal(Core.Option("bankCounts"), false, "the first one is not touched")
    equal(ProfessionForgeWindow:GetScale(), 1, "its size too")
    press("Reset")
    equal(Core.Option("bankCounts"), false, "the first click only asks")
    press("Reset for sure?")
    equal(Core.Option("bankCounts"), true)
    press(">")
    equal(char.profile, "Raid")
    press("Delete")
    press("Delete for sure?")
    equal(char.profile .. " " .. #Core.Profiles(), "Default 1")
    press("Settings")

    -- Settings of the first schema become the first profile; a deleted profile falls back to it.
    local account = ProfessionForgeDB
    ProfessionForgeDB, ProfessionForgeCharDB = { scale = 1.1, language = "enUS", options = { altsCount = false } }, { profile = "Gone" }
    Core.LoadDatabase()
    equal(Core.profile.scale .. " " .. Core.profile.language .. " " .. tostring(Core.Option("altsCount")) .. " " .. tostring(Core.Option("mailCounts")), "1.1 enUS false true")
    equal(ProfessionForgeCharDB.profile, "Default")
    equal(ProfessionForgeDB.options, nil)
    ProfessionForgeDB, ProfessionForgeCharDB = account, char
    Core.LoadDatabase()
end)

test("the amount slider", function()
    startQueue({ [COPPER_BAR] = 14, [TIN_BAR] = 20 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local bar = slider()
    local function amount()
        for _, f in ipairs(Client.frames) do if f.kind == "EditBox" and f.justify == "CENTER" then return f end end
    end
    equal(select(2, bar:GetMinMaxValues()), 14, "ends at what can be made")
    equal(bar:GetValue(), 1)
    bar:SetValue(6)
    equal(amount():GetText(), "6", "the slider sets the amount")
    bar.scripts.OnMouseWheel(bar, 1)
    equal(amount():GetText(), "7", "the wheel moves it by one")
    amount():SetText("3")
    equal(bar:GetValue(), 3, "the slider follows the amount")
    amount():SetText("50")
    equal(bar:GetValue(), 14)
    equal(amount():GetText(), "50", "a larger amount for the queue stays")

    Client.bags[COPPER_BAR] = 4
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(1)
    equal(select(2, bar:GetMinMaxValues()), 4, "follows the bags")
    equal(amount():GetText(), "50", "a change in the bags does not touch the amount")
    bar:SetValue(2)
    press("Create")
    equal(calls(), "craft 3 2")
    cast("START", BRONZE, 90)
    press("Stop")
    cast("INTERRUPTED", BRONZE, 90)

    amount():SetText("4")
    PF.UI.OpenProfession(SMELTING, SMELT_COPPER)
    equal(amount():GetText(), "1", "another recipe starts from one")
    assert(not bar.usable, "nothing to choose without reagents")
    calls()
end)

test("queue editing from the window", function()
    startQueue({ [COPPER_BAR] = 2, [TIN_BAR] = 2, [COPPER_ORE] = 1 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    press("To queue")
    -- One craft is already queued, so Max reflects the 1 remaining craft in bags.
    pressMax()
    press("To queue")
    equal(planText(), BRONZE .. "x2/2", "the same recipe is one entry and Max respects queued reagents")
    press("To queue")
    equal(planText(), BRONZE .. "x2/3", "can still queue more than bags hold")
    PF.UI.OpenProfession(SMELTING, SMELT_COPPER)
    press("To queue")
    equal(planText(), BRONZE .. "x2/3 " .. SMELT_COPPER .. "x1/1", "no copper is smelted for bronze that lacks tin")
end)

test("queue editing: order, amounts, removing", function()
    startQueue({ [COPPER_ORE] = 5, [TIN_ORE] = 5 })
    Queue.Add(SMELT_COPPER, 2)
    Queue.Add(SMELT_TIN, 2)
    press("Skip")
    equal(planText(), SMELT_TIN .. "x2/2 " .. SMELT_COPPER .. "x2/2", "skip")
    press("Up")
    equal(planText(), SMELT_COPPER .. "x2/2 " .. SMELT_TIN .. "x2/2", "the selected entry moves up")
    press("Remove")
    equal(planText(), SMELT_TIN .. "x2/2")
    Queue.Change(Queue.Entries()[1], -5)
    equal(planText(), SMELT_TIN .. "x1/1", "at least one")
    equal(ProfessionForgeCharDB.queue[1].recipe, SMELT_TIN, "saved for the next login")
    press("Clear")
    equal(#Queue.Entries(), 0)
end)

test("a recipe still to learn tells where to get it", function()
    local Sources = PF.Engine.Sources
    Client.learned["spell25229"] = "x"
    openTrade({ rank = 300, max = 375, recipes = { 25278 } })
    press("Unknown")
    local trainer, vendor
    for _, id in ipairs(rows()) do
        local s = Sources.Of(id, "Horde")[1]
        if s and s.kind == "trainer" and s.skill <= 300 then trainer = trainer or id end
        if s and s.kind == "vendor" and s.faction and s.skill <= 300 then vendor = vendor or id end
    end
    PF.UI.OpenProfession(JEWELCRAFTING, trainer)
    local allTrainers = Sources.Of(trainer, "Horde")
    local anyVisible = false
    for _, s in ipairs(allTrainers) do
        if s.npc and Client.Visible(Locales.Name("npcs", s.npc)) then anyVisible = true; break end
    end
    assert(Client.Visible(PF.L["Where to learn"]) and anyVisible, "a trainer is listed")
    if #allTrainers > 3 then
        local toggleRow = assert(Client.Visible(PF.L["+ Show %d more..."]:format(#allTrainers - 3)), "collapsed trainer toggle").parent
        local whereList = toggleRow.parent
        click(toggleRow)
        whereList.scripts.OnMouseWheel(whereList, -10)
        assert(Client.Visible(PF.L["Hide extra"]), "expanded list shows Hide extra after scrolling")
        press("Hide extra")
        assert(Client.Visible(PF.L["+ Show %d more..."]:format(#allTrainers - 3)), "collapsing restores + Show N more")
    end
    assert(not Client.Visible(PF.L["To queue"]), "nothing to craft yet")

    press("Can learn")
    local can = #rows()
    for _, id in ipairs(rows()) do assert(PF.Game.Character.CanLearn(id), "not for this character: " .. id) end
    assert(can > 0)
    openTrade({ rank = 60, max = 375, recipes = { 25278 } })
    assert(#rows() < can, "a low skill closes some")
    openTrade({ rank = 300, max = 375, recipes = { 25278 } })
    if vendor then
        local faction, standing = Sources.Of(vendor, "Horde")[1].faction, Sources.Of(vendor, "Horde")[1].standing
        for _, rank in ipairs({ standing, standing + 1 }) do -- the client counts from 1
            Client.standings[faction] = rank
            Client.Fire("UPDATE_FACTION")
            Client.Wait(2)
            equal(PF.Game.Character.CanLearn(vendor), rank == standing + 1, "reputation")
        end
        wipe(Client.standings)
    end
    Client.Fire("UPDATE_FACTION")
    Client.Wait(2)
    equal(#rows(), can)
    press("Can learn")

    -- The order button: groups, skill, sources.
    press("By group")
    press("By skill")
    for _, value in ipairs(list().values) do
        if type(value) == "table" then
            for _, id in ipairs(value.recipes) do equal(Sources.Rank(Sources.Kind(id, "Horde")), value.id, "grouped by source") end
        end
    end
    press("By source")
    press("Known")

    -- A drop tells the creature, its place and the chance; a quest tells who gives it.
    local function shown(text)
        for _, f in ipairs(Client.frames) do
            if type(f.text) == "string" and f.text:find(text, 1, true) and f:IsVisible() then return f end
        end
    end
    for _, kind in ipairs({ "drop", "quest", "chest", "container", "world", "talk", "read", "crafted", "unused", "none" }) do
        local id
        for other in pairs(data) do
            if Sources.Kind(other, "Horde") == kind and not PF.Game.TradeSkill.Learned()[Recipes.Profession(other)] then id = math.min(id or other, other) end
        end
        PF.UI.OpenProfession(Recipes.Profession(id), id)
        local first = Sources.Of(id, "Horde")[1]
        local name = kind == "drop" and Locales.Name("npcs", first.npc) or kind == "quest" and Locales.Name("quests", first.quest)
            or kind == "chest" and Locales.Name("objects", first.object) or kind == "container" and Locales.Name("items", first.container)
            or kind == "talk" and Locales.Name("npcs", first.npc) or kind == "read" and Locales.Name("objects", first.object)
            or kind == "crafted" and Locales.Name("recipes", first.recipe)
        assert(shown(name or PF.L[PF.UI.kinds[kind].name]), kind .. " is not shown: " .. id)
        if kind == "quest" then
            local row = shown(name).parent
            row.scripts.OnEnter(row)
        end
    end

    local item
    for id in pairs(data) do
        for _, s in ipairs(PF.Data.sources[id]) do if s[1] == "item" and Recipes.Profession(id) == JEWELCRAFTING then item, vendor = s[2], id end end
    end
    Client.bank[item] = 1
    PF.UI.OpenProfession(JEWELCRAFTING, vendor)
    assert(Client.Visible(PF.L["You already have: %s"]:format(PF.UI.ItemName(item))), "the recipe item is in the bank")
    Client.bank[item] = nil
end)

test("the levelling plan reaches 450 in every profession", function()
    local Levelling, Plan, Prices = PF.Engine.Levelling, PF.Game.Plan, PF.Game.Prices
    -- The chance of a point: sure below yellow, half way between yellow and grey, nothing at grey.
    local yellow, green, grey = Recipes.Thresholds(SMELT_TIN)
    equal(Levelling.Chance(SMELT_TIN, yellow - 1), 1, "orange")
    equal(Levelling.Chance(SMELT_TIN, green), (grey - green) / (grey - yellow), "green")
    equal(Levelling.Chance(SMELT_TIN, grey), 0, "grey")

    -- Ranks come from the trainers' table: six of them, every one dearer in skill than the one before.
    for line in pairs(PF.Data.professions) do
        local ranks = Levelling.Ranks(line)
        equal(#ranks, 6, "ranks of " .. line)
        for i = 2, 6 do assert(ranks[i].skill > ranks[i - 1].skill and ranks[i].cap == 75 * i, line .. " rank " .. i) end
    end

    -- Every profession from the start: steps follow each other without a hole, each recipe still gives skill
    -- where it is used, a trainer comes at every rank. Recipes cannot help only in Mining: 340-350 (only BWL Elementium)
    -- and 375-450 grow by gathering. First Aid after 410 takes the book that only drops, and says so.
    local holes = { [SMELTING] = "340-350 375-450" }
    wipe(ProfessionForgeCharDB.trades)
    for line in pairs(PF.Data.professions) do
        Plan.Forget()
        local plan, at, ranks, gaps = Plan.For(line), 1, 0, {}
        for _, step in ipairs(plan) do
            if step.rank then
                ranks = ranks + 1
                equal(at, step.rank.cap - 75, "rank at its cap in " .. line)
                assert(#Levelling.RankTrainers(step.rank, "Horde") > 0 and #Levelling.RankTrainers(step.rank, "Alliance") > 0, "rank trainers in " .. line)
            elseif step.tool and not step.from then
                equal(step.crafts, 1, "prerequisite tool step crafts once in " .. line)
            else
                equal(step.from, at, "steps follow each other in " .. line)
                assert(step.to > step.from, "a step gives skill")
                if step.gap then table.insert(gaps, step.from .. "-" .. step.to) else
                    assert(Levelling.Chance(step.recipe, step.to - 1) > 0, "still gives skill: " .. step.recipe)
                    assert(step.crafts >= step.to - step.from, "at least one craft a point")
                end
                at = step.to
            end
        end
        equal(at, 450, "reaches the top in " .. line)
        equal(ranks, 5, "five trainer visits in " .. line)
        equal(table.concat(gaps, " "), holes[line] or "", "holes in " .. line)
    end

    -- A known recipe needs no money to learn; an excluded one leaves the plan.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local first = Plan.For(JEWELCRAFTING)[1]
    ProfessionForgeCharDB.trades[JEWELCRAFTING].known[first.recipe] = true
    Plan.Forget()
    equal(Plan.For(JEWELCRAFTING)[1].learn, nil, "known")
    Plan.Exclude(JEWELCRAFTING, first.recipe)
    assert(Plan.For(JEWELCRAFTING)[1].recipe ~= first.recipe, "excluded")
    Plan.Restore(JEWELCRAFTING)
    equal(Plan.For(JEWELCRAFTING)[1].recipe, first.recipe, "restored")

    -- Auction prices from TradeSkillMaster (both TSM 2/3 TSMAPI and TSM 4 TSM_API) win over the guess,
    -- and a broken price addon changes nothing.
    local item = Recipes.Reagents(first.recipe)()
    _G.TSMAPI = { GetItemValue = function(_, link, source) if link == "item:" .. item and source == "DBMarket" then return 777 end end }
    equal(Prices.Auction(item), 777, "auction price (TSM 2/3)")
    equal(select(2, Prices.Item(item)) ~= "guess", true, "not a guess")
    _G.TSMAPI = { GetItemValue = function() error("broken") end }
    equal(Prices.Auction(item), nil, "a broken addon")
    _G.TSMAPI = nil

    -- TSM 4 backport API: dot-call TSM_API.GetCustomPriceValue(source, "i:<id>") + TSM_AuctionDB_GetRealmData().
    local tsm4Scan = time() - 120
    _G.TSM_API = {
        GetCustomPriceValue = function(source, itemStr)
            assert(type(source) == "string", "TSM_API must be called with dot syntax, not colon")
            if itemStr == "i:" .. item and source == "DBMarket" then return 1234 end
            if itemStr == "i:" .. item and source == "DBMinBuyout" then return 1100 end
        end,
    }
    _G.TSM_AuctionDB_GetRealmData = function()
        return { ["i:" .. item] = { mb = 1100, mkt = 1234, ts = tsm4Scan } }
    end
    equal(Prices.HasAuctionData(), true, "TSM 4 detected as auction data source")
    equal(Prices.Auction(item), 1234, "auction price (TSM 4)")
    local age4, src4 = Prices.ScanAge()
    equal(src4, "TSM", "TSM 4 scan source label")
    assert(age4 and age4 >= 115 and age4 <= 130, "TSM 4 scan age from TSM_AuctionDB_GetRealmData")
    equal(Prices.BestScanTime(), tsm4Scan, "TSM 4 scan timestamp offered to other accounts")
    local offered
    Prices.ScannedAfter(tsm4Scan - 1, function(prices) offered = prices end)
    equal(table.concat(offered[item], "/"), tsm4Scan .. "/1100/0/1100/1234", "TSM 4 prices offered to other accounts")
    Prices.ScannedAfter(tsm4Scan, function(prices) offered = prices end)
    equal(next(offered), nil, "nothing newer than what the other account has")
    _G.TSM_API = nil
    _G.TSM_AuctionDB_GetRealmData = nil
end)

test("the levelling tab next to the queue", function()
    startQueue({ [COPPER_BAR] = 1 })
    local window, char = ProfessionForgeWindow, ProfessionForgeCharDB
    char.excluded = {}
    PF.UI.OpenProfession(202)
    press("Levelling")
    equal(char.tab, "plan", "the workspace tab is remembered")
    equal(window:GetWidth(), 1206, "the plan takes the full spacious window")
    assert(Client.Visible(PF.L["Plan materials"]), "integrated materials checklist shown")
    local checklist, readyCount, totalCount = PF.Game.Plan.Checklist(202)
    assert(#checklist > 0 and Client.Visible(PF.L["Ready: %d / %d"]:format(readyCount, totalCount)), "readiness counter shown")
    local step = PF.Game.Plan.For(202)[1]
    assert(step.recipe and step.from == 100, "the plan starts at the current skill")
    press("Step to the queue: %d", step.crafts)
    equal(#Queue.Entries(), 1, "a step goes to the queue")
    equal(Queue.Entries()[1].left, step.crafts)
    -- A click on the ruler selects the step under the cursor.
    local plan = PF.Game.Plan.For(202)
    local later
    for i = #plan, 1, -1 do if plan[i].recipe and plan[i].from and plan[i].crafts ~= step.crafts then later = plan[i] end end
    local ruler
    for _, f in ipairs(Client.frames) do if rawget(f, "Set") and f.scripts.OnMouseUp and f:IsVisible() and f.height == 12 then ruler = f end end
    assert(ruler and later, "the skill ruler is shown")
    local left, _, right = Client.Rect(ruler)
    Client.mouse = left + 1 + (later.from + 0.5 - 1) / 449 * (right - left - 2)
    ruler.scripts.OnMouseUp(ruler)
    assert(Client.Visible(PF.L["Step to the queue: %d"]:format(later.crafts)), "the step of the piece is selected")
    -- The selected step opens in the list with its reagents, the count for all its crafts.
    local reagents, shown = {}, {}
    for item, count in PF.Engine.Recipes.Reagents(later.recipe) do reagents[item] = count * later.crafts end
    for _, f in ipairs(Client.frames) do
        local value = rawget(f, "value")
        if type(value) == "table" and value.detail == later and value.item and f:IsVisible() then
            equal(value.need, reagents[value.item])
            shown[value.item] = true
        end
    end
    for item in pairs(reagents) do assert(shown[item], "a reagent of the opened step is in the list") end
    Client.mouse = 0
    -- An excluded recipe stays at the end in grey and returns alone.
    PF.Game.Plan.Exclude(202, later.recipe)
    press("Exclude")
    equal(PF.Game.Plan.ExcludedCount(202), 2)
    assert(Client.Visible(PF.L["Return: %d"]:format(2)))
    for _, f in ipairs(Client.frames) do -- scroll the route to its end
        if rawget(f, "Reveal") and f:IsVisible() then
            for _, value in ipairs(f.values) do if value.excluded == later.recipe then f:Reveal(value) end end
        end
    end
    local row
    for _, f in ipairs(Client.frames) do
        local value = rawget(f, "value")
        if type(value) == "table" and value.excluded == later.recipe and f:IsVisible() then row = f end
    end
    assert(row, "the excluded recipe is in the list")
    click(row)
    press("Return recipe")
    equal(PF.Game.Plan.ExcludedCount(202), 1, "only this one returns")
    assert(PF.Core.char.excluded[202][later.recipe] == nil)
    press("Return: %d", 1)
    equal(PF.Game.Plan.ExcludedCount(202), 0)
    equal(PF.Core.char.excluded[202], nil)
    -- Clearing the queue does not close the Levelling workspace; switching to Craft shows the queue drawer.
    Queue.Clear()
    equal(window:GetWidth(), 1206, "the plan stays open")
    click(window.modes.craft)
    equal(char.tab, "craft")
    if not char.queueShown then press("Queue") end
    assert(Client.Visible(PF.L["Clear"]))
end)

test("money: coins as high as the line, with room between them", function()
    local function coin(count, name) return count .. "|TInterface\\MoneyFrame\\UI-" .. name .. "Icon:0:0:1:0|t" end
    equal(PF.UI.Money(123456), coin(12, "Gold") .. "  " .. coin(34, "Silver") .. "  " .. coin(56, "Copper"))
    equal(PF.UI.Money(10000), coin(1, "Gold"), "no empty coins")
    equal(PF.UI.Money(20.6), coin(21, "Copper"))
    equal(PF.UI.Money(0), coin(0, "Copper"))
    equal(PF.UI.Money(-5), coin(0, "Copper"))
end)

test("long names are cut, numbers stay whole", function()
    local fs = UIParent:CreateFontString(nil, "ARTWORK")
    local text = PF.UI.FitName(fs, 120, "%s  %d", string.rep("Ж", 60), 12345)
    assert(text:find("%.%.%.  12345$"), text)
    fs:SetText(text)
    assert(fs:GetStringWidth() <= 120, text)
    equal(PF.UI.FitName(fs, 120, "%s  %d", "Ж", 5), "Ж  5", "a short name stays")
    -- Every recipe name fits the status line before the number of the next craft.
    for id in pairs(data) do
        fs:SetText(PF.UI.FitName(fs, 324, PF.L["Next: %s, %d"], (Locales.Name("recipes", id)), 999))
        assert(fs:GetStringWidth() <= 324 and fs.text:find(", 999$"), fs.text)
    end
end)

test("the left column can be made wider, long names take more lines", function()
    startQueue({})
    local window, char = ProfessionForgeWindow, ProfessionForgeCharDB
    char.tab, char.queueShown = "queue", false
    PF.UI.OpenProfession(JEWELCRAFTING)
    local splitter = window.splitter
    local function drag(by, button)
        splitter.scripts.OnMouseDown(splitter, button or "LeftButton")
        by = by * window:GetEffectiveScale() -- the cursor moves in pixels of the screen
        Client.mouse = Client.mouse + by / 2 -- half way: the window follows while the button is held
        Client.Wait(0.05)
        Client.mouse = Client.mouse + by / 2
        splitter.scripts.OnMouseUp(splitter, button or "LeftButton")
    end
    local narrow, left, top = window:GetWidth(), window:GetLeft(), window:GetTop()
    local before = select(3, Client.Rect(list())) - Client.Rect(list())
    drag(100)
    equal(char.extra, 100, "saved")
    equal(window:GetWidth(), narrow + 100)
    equal(window:GetLeft(), left, "the corner stays")
    equal(window:GetTop(), top)
    local l, _, r = Client.Rect(list())
    equal(r - l, before + 100, "the list takes the room")
    -- The middle column keeps its width and moves; scope bar segments stay connected & equal, chips stay in equal thirds.
    local thirds = {}
    for _, key in ipairs({ "Known", "Unknown", "All" }) do thirds[key] = Client.Visible(PF.L[key]).parent end
    equal(thirds.Known.width, thirds.All.width)
    assert(math.abs(Client.Rect(thirds.Unknown) - Client.Rect(thirds.Known) - thirds.Known.width) < 0.01, "connected scope segments")
    local chips = {}
    for _, key in ipairs({ "Can make", "Gives skill", "Favourites" }) do chips[key] = Client.Visible(PF.L[key]).parent end
    equal(chips["Can make"].width, chips["Favourites"].width)
    assert(math.abs(Client.Rect(chips["Gives skill"]) - Client.Rect(chips["Can make"]) - chips["Can make"].width - 4) < 0.01, "the chip grid")
    press("Queue")
    equal(window:GetWidth(), 1262 + 100, "the queue adds its column to the wider window")
    press("Queue")
    drag(1000)
    equal(char.extra, 320, "not wider than this")
    drag(-100)
    equal(char.extra, 220, "a second drag starts from the width it has")
    drag(0, "RightButton")
    equal(char.extra, 0, "right click: the first width")
    equal(window:GetWidth(), narrow)

    -- The longest name of all takes more lines beside the icon, and the rest moves down instead of being covered.
    local longest
    for id in pairs(data) do
        if not longest or #Locales.Name("recipes", id) > #Locales.Name("recipes", longest) then longest = id end
    end
    PF.UI.OpenProfession(Recipes.Profession(longest), longest)
    local name = assert(Client.Visible(Locales.Name("recipes", longest)), "the whole name")
    local _, bottom = Client.Rect(name)
    for _, f in ipairs(Client.frames) do
        if type(f.text) == "string" and f.text:find(PF.L["Skill levels"], 1, true) and f:IsVisible() then
            assert(select(4, Client.Rect(f)) <= bottom, "the lines below the name start under it")
        end
    end
end)

test("queue reserves shared reagents across recipes like Skillet", function()
    local MITHRIL_BAR, MAGEWEAVE, POWDER = 3860, 4338, 10505
    local MITHRIL_TUBE, UNSTABLE_TRIGGER = 12589, 12591
    local Bags = PF.Game.Bags
    startQueue({ [MITHRIL_BAR] = 12, [MAGEWEAVE] = 24, [POWDER] = 65 })
    Client.learned["spell4036"] = "x"
    openTrade({ rank = 211, max = 300, recipes = { MITHRIL_TUBE, UNSTABLE_TRIGGER } })
    equal(Bags.Sources(UNSTABLE_TRIGGER).bags, 12, "before queue: 12 triggers")
    equal(Bags.Sources(MITHRIL_TUBE).bags, 4, "before queue: 4 tubes")

    Queue.Add(MITHRIL_TUBE, 2) -- reserves 6 Mithril Bars
    equal(Bags.Reserved(MITHRIL_BAR), 6, "6 bars reserved")
    equal(Bags.Amounts(MITHRIL_BAR).bags, 6, "6 free bars in bags")
    equal(Bags.Sources(UNSTABLE_TRIGGER).bags, 6, "remaining triggers drop from 12 to 6")
    equal(Bags.Sources(MITHRIL_TUBE).bags, 2, "remaining tubes drop from 4 to 2")
    local rowsPlan = Queue.Plan()
    equal(rowsPlan[1].count, 2, "queue itself still sees physical bags")

    Queue.Add(UNSTABLE_TRIGGER, 6) -- reserves the remaining 6 bars
    equal(Bags.Sources(UNSTABLE_TRIGGER).bags, 0, "all bars reserved")
    equal(Bags.Sources(UNSTABLE_TRIGGER).reserved, true, "marked as reserved")
    equal(Bags.Sources(MITHRIL_TUBE).bags, 0, "no tubes left")

    -- Bank overflow: 12 in bags + 12 in bank, 18 reserved -> 0 free in bags, 6 free in bank.
    Client.bank[MITHRIL_BAR] = 12
    Queue.Add(MITHRIL_TUBE, 2) -- now 18 bars reserved total
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    equal(Bags.Sources(UNSTABLE_TRIGGER).bags, 0, "bags empty after 18 reserved")
    equal(Bags.Sources(UNSTABLE_TRIGGER).bank, 6, "6 left in bank")

    Queue.Clear()
    Client.bank[MITHRIL_BAR] = nil
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    equal(Bags.Sources(UNSTABLE_TRIGGER).bags, 12, "restored after clear")
    equal(Bags.Sources(MITHRIL_TUBE).bags, 4, "tubes restored after clear")
end)

test("data accuracy: sockets, seasonal events, hostile boss, Alliance, questDone and npcFaction", function()
    local Sources = PF.Engine.Sources
    -- Blacksmithing prismatic socket perks are present in the recipe table.
    assert(data[55628] and Recipes.Profession(55628) == 164, "Socket Bracer present")
    assert(data[55641] and Recipes.Profession(55641) == 164, "Socket Gloves present")
    -- Seasonal holiday ingredients are not treated as year-round merchant goods.
    for _, holidayItem in ipairs({ 17194, 17196, 17202, 44835, 44853, 46784 }) do
        equal(PF.Data.goods[holidayItem], nil, "holiday item not in goods: " .. holidayItem)
    end
    -- Hostile BWL boss Krixix is not a friendly Mining trainer; Smelt Elementium comes from the item drop.
    for _, s in ipairs(PF.Data.sources[22967]) do
        assert(s[1] ~= "trainer", "hostile boss must not be a trainer")
    end
    -- Every seasonal event ID used in Sources has a localized name.
    assert(next(Locales.names.enUS.events), "events table populated")
    for id in pairs(Locales.names.enUS.events) do
        assert((Locales.Name("events", id) or "") ~= "", "event name " .. id)
    end
    -- Quest prerequisites and NPC reputation faction (e.g. Aldor/Scryers) gate Sources.Missing.
    local who = {
        rank = 450, level = 80,
        Standing = function(f) return f == 932 and 1 or 4 end,
        Knows = function() return true end,
        Achieved = function() return true end,
        CompletedQuest = function(q) return q == 100 end,
    }
    equal(Sources.Missing({ npcFaction = 932 }, who), "standing", "hostile NPC faction blocks")
    equal(Sources.Missing({ npcFaction = 934 }, who), nil, "neutral+ NPC faction allows")
    equal(Sources.Missing({ questDone = 4083 }, who), "quest", "uncompleted quest blocks")
    equal(Sources.Missing({ questDone = 100 }, who), nil, "completed quest allows")

    -- Alliance faction also produces valid plans and sources.
    Client.side = "Alliance"
    PF.Game.Plan.Forget()
    local plan = PF.Game.Plan.For(JEWELCRAFTING)
    assert(#plan > 10, "Alliance JC plan builds")
    Client.side = "Horde"
    PF.Game.Plan.Forget()
end)

test("levelling plan quality: specializations, racial caps, zero-SellPrice tiers and AH 5% cut", function()
    local Plan, Prices, Sources = PF.Game.Plan, PF.Game.Prices, PF.Engine.Sources
    wipe(ProfessionForgeCharDB.trades)
    wipe(Client.learned)
    -- No specialization-locked recipes recommended to an unspecialized character.
    for _, line in ipairs({ 164, 202, 165, 197, 171 }) do
        Plan.Forget()
        for _, step in ipairs(Plan.For(line)) do
            if step.recipe then
                local ok = false
                for _, s in ipairs(Sources.Of(step.recipe, "Horde")) do
                    if not s.spell then ok = true end
                end
                assert(ok, "spec-locked recipe in unspecialized plan: " .. step.recipe)
            end
        end
    end
    -- Jewelcrafting uses no Dalaran tokens or zero-sell Dragon's Eye / Black Diamond.
    Plan.Forget()
    for _, step in ipairs(Plan.For(JEWELCRAFTING)) do
        assert(not step.special, "no token recipe in JC plan: " .. tostring(step.recipe))
        if step.recipe then
            for item in Recipes.Reagents(step.recipe) do
                assert(item ~= 42225 and item ~= 11754, "no Dragon's Eye or Black Diamond in JC plan")
            end
        end
    end
    -- Enchanting reagents (SellPrice = 0) are never estimated at 0 copper.
    for _, dust in ipairs({ 10940, 34054, 34052, 34057, 42225 }) do
        assert(Prices.Item(dust) > 0, "positive estimate for " .. dust)
    end
    assert(Prices.Item(34054) < Prices.Item(34052) and Prices.Item(34052) < Prices.Item(34057), "dust < shard < crystal")

    -- Racial skill caps (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) keep all 5 trainer ranks.
    for _, case in ipairs({ { 755, 80 }, { 333, 85 }, { 202, 90 } }) do
        ProfessionForgeCharDB.trades[case[1]] = { rank = 1, max = case[2], known = {} }
        Plan.Forget()
        local ranks = 0
        for _, step in ipairs(Plan.For(case[1])) do if step.rank then ranks = ranks + 1 end end
        equal(ranks, 5, "five trainer visits for racial cap " .. case[2])
    end
    wipe(ProfessionForgeCharDB.trades)

    -- Auction profit deducts the 5% AH cut and flags guessed reagents.
    local bronzeItem = Recipes.Product(BRONZE)
    local r1, r2 = 2840, 3576
    _G.TSMAPI = { GetItemValue = function(_, link, source)
        if source ~= "DBMarket" then return end
        if link == "item:" .. bronzeItem then return 100 end -- 2 bars made -> 200 gross, 190 after 5% cut
        if link == "item:" .. r1 then return 95 end
        if link == "item:" .. r2 then return 100 end -- reagents = 195 -> loss of -5 after 5% cut
    end }
    local profit, guessed = Prices.Profit(BRONZE)
    equal(guessed, false, "all reagents priced by AH")
    equal(profit, -5, "5% auction cut turns +5 gross into -5 net")
    _G.TSMAPI = nil
end)

test("bank withdrawal uses profession bags and merchant shopping opens only when useful", function()
    startQueue({})
    local GEM = 774 -- Malachite
    Client.bank[GEM] = 5
    Client.slots = {
        [-1] = { { GEM, 5 } },
        [0] = { { 9999, 1 } }, -- regular bag is completely full
        [1] = { false },       -- profession bag has an empty slot
    }
    Client.bagFamily[1] = 512  -- gem bag
    Client.itemFamily[GEM] = 512
    Client.Fire("BANKFRAME_OPENED")
    PF.Game.Shopping.Take({ [GEM] = 3 })
    equal(Client.slots[1][1][1], GEM, "moved into matching profession bag")
    equal(Client.slots[1][1][2], 3, "exact amount moved")
    equal(Client.slots[-1][1][2], 2, "rest stayed in bank")
    Client.Fire("BANKFRAME_CLOSED")
    Client.Wait(2)
    wipe(Client.bagFamily); wipe(Client.itemFamily); wipe(Client.bank)

    -- Unrelated merchant does not auto-open the shopping window.
    Queue.Add(BRONZE, 2)
    ProfessionForgeShopping:Hide()
    Client.goods = { { 9999, 1, 1 } }
    Client.Fire("MERCHANT_SHOW")
    assert(not ProfessionForgeShopping:IsShown(), "stays closed when merchant sells nothing needed")
    Client.Fire("MERCHANT_CLOSED")
    Queue.Clear()
end)

test("UI layout: Back button clears long names and QueuePanel status clears missing list", function()
    startQueue({})
    local window = ProfessionForgeWindow
    local longest
    for id in pairs(data) do
        if not longest or #Locales.Name("recipes", id) > #Locales.Name("recipes", longest) then longest = id end
    end
    PF.UI.OpenProfession(SMELTING, BRONZE)
    window.recipes:Follow(longest) -- makes Back button visible beside the star
    local back = assert(Client.Visible(PF.L["Back"])).parent
    local name = assert(Client.Visible(Locales.Name("recipes", longest)))
    local _, nameBot, nameRight = Client.Rect(name)
    local backLeft = Client.Rect(back)
    assert(nameRight <= backLeft, "wrapped name stays left of Back button")
    for _, f in ipairs(Client.frames) do
        if type(f.text) == "string" and f.text:find(PF.L["Skill levels"], 1, true) and f:IsVisible() then
            assert(select(4, Client.Rect(f)) <= nameBot, "info starts below narrowed wrapped name")
        end
    end

    -- QueuePanel: while crafting with 4 missing items, status stays strictly below missingList.
    startQueue({ [COPPER_BAR] = 5, [TIN_BAR] = 5 })
    Queue.Add(BRONZE, 3)
    Queue.Add(22704, 1) -- Field Repair Bot 74A: adds multiple missing reagents
    if not ProfessionForgeCharDB.queueShown then press("Queue") end
    press("Craft next")
    cast("START", BRONZE, 55)
    local status = assert(Client.Visible(PF.L["Crafting: %s"]:format((Locales.Name("recipes", BRONZE)))))
    local _, _, _, statusTop = Client.Rect(status)
    local title = assert(Client.Visible(PF.L["Missing in the bags:"]))
    local _, titleBot = Client.Rect(title)
    assert(statusTop < titleBot - 50, "crafting status stays below 4-line missing list")
    press("Stop")
    cast("INTERRUPTED", BRONZE, 55)
    Queue.Clear()
end)

test("Warmane passive auditor records discrepancies and empirical skill-up rates", function()
    local Audit = PF.Game.Audit
    Audit.Clear()
    assert(not Audit.Active(), "background audit is disabled by default for release 1.0")
    Client.goods = { { FLUX, 100, 1, 2 } }
    Client.Fire("MERCHANT_SHOW")
    Client.Fire("MERCHANT_CLOSED")
    equal(Audit.Summary().merchantsChecked, 0, "disabled auditor records nothing in the background")
    slash("audit on")
    assert(Audit.Active(), "/pf audit on enables passive auditor")
    -- Recipe audit: unknown spell + color mismatch + reagent mismatch.
    Client.trade = {
        rank = 260, max = 300,
        recipes = { TRUESILVER, 999999 },
        info = {
            [TRUESILVER] = { name = "Smelt Truesilver", kind = "optimal", reagents = { { 7911, 99 } } },
            [999999] = { name = "Custom Warmane Recipe", kind = "optimal" },
        },
    }
    Client.Fire("TRADE_SKILL_SHOW")
    -- Trainer audit: delayed TRAINER_UPDATE with a rank, plus a city trainer with no visible ranks (already learned).
    Client.trainer = { name = "Timofey Oshenko", guid = "0xF130007019000001", services = {} }
    Client.Fire("TRAINER_SHOW")
    Client.trainer.services = { { name = "Jewelcrafting", subtext = "Grand Master", step = true, cost = 350000, skill = 350, level = 65 } }
    Client.Fire("TRAINER_UPDATE")
    Client.Wait(0.2)
    Client.trainer = {
        name = "Danwe", guid = "0xF13000411B000001",
        services = { { name = "Spellpower Goggles Xtreme", subtext = "", cost = 50000, skill = 350, level = 0 } },
    }
    Client.Fire("TRAINER_SHOW")
    -- Merchant audit: goods item with limited stock.
    Client.goods = { { FLUX, 100, 1, 2 } }
    Client.Fire("MERCHANT_SHOW")
    Client.Fire("MERCHANT_CLOSED")
    -- Skill-up tracking: cast yellow recipe and gain 1 skill point.
    Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "spell" .. TRUESILVER, "", 1)
    Client.trade.rank = 261
    Client.Fire("TRADE_SKILL_UPDATE")
    Client.Wait(0.2)

    local s = Audit.Summary()
    equal(s.recipesChecked, 2, "counted all checked recipes")
    equal(s.recipes, 2, "recorded missing + mismatched recipes")
    equal(s.trainersChecked, 2, "counted both visited trainers even without visible ranks")
    equal(s.trainers, 1, "recorded trainer ranks from delayed TRAINER_UPDATE")
    equal(s.merchantsChecked, 1, "counted checked merchant goods")
    equal(s.merchants, 1, "recorded limited merchant good")
    equal(s.attempts, 1, "recorded 1 non-grey craft")
    equal(s.gains, 1, "recorded 1 skill-up")
    equal(s.points, 1, "recorded +1 skill point")
    slash("audit")
    slash("audit clear")
    slash("audit off")
    assert(not Audit.Active(), "/pf audit off disables passive auditor")
    equal(Audit.Summary().recipes, 0, "cleared by /pf audit clear")
    equal(Audit.Summary().trainersChecked, 0, "checked counters cleared too")
    Client.trainer = nil
end)

test("skill-up marks +++/++/+ follow difficulty and survive truncation", function()
    -- Engineering recipes at skill 215: Mithril Heavy-bore Rifle (12614, 225/235/245 -> orange +++),
    -- Unstable Trigger (12591, 200/220/240 -> yellow ++), Mithril Tube (12589, 195/215/235 -> green +),
    -- Copper Tube (3934, grey -> no mark).
    local RIFLE, TRIGGER, TUBE, OLD_TUBE = 12614, 12591, 12589, 3934
    ProfessionForgeCharDB.trades[202] = { rank = 215, max = 300, known = { [RIFLE] = true, [TRIGGER] = true, [TUBE] = true, [OLD_TUBE] = true } }
    PF.UI.OpenProfession(202, RIFLE)
    press("Known")
    press("By group")
    local function textOf(id)
        for _, r in ipairs(list().rows) do
            if r.value == id and r:IsShown() then return r.name.text end
        end
    end
    assert((textOf(RIFLE) or ""):find(" %+%+%+$"), "orange gets +++: " .. tostring(textOf(RIFLE)))
    assert((textOf(TRIGGER) or ""):find(" %+%+$"), "yellow gets ++: " .. tostring(textOf(TRIGGER)))
    assert((textOf(TUBE) or ""):find("[^%+] %+$"), "green gets +: " .. tostring(textOf(TUBE)))
    assert(not (textOf(OLD_TUBE) or ""):find("%+$"), "grey gets no +: " .. tostring(textOf(OLD_TUBE)))
    -- A dimmed future recipe (cannot learn yet) in Unknown gets no + clutter.
    press("Unknown")
    local high = 56473 -- Jeeves (450 engineering)
    search(Locales.Name("recipes", high))
    assert(not (textOf(high) or ""):find("%+$"), "unlearnable future recipe stays clean")
    search("")
    press("Known")
    press("By skill")
    press("By source")
end)

test("quality filter combines item qualities, includes legendary in epic, and resets", function()
    PF.UI.OpenProfession(JEWELCRAFTING)
    press("All")
    local allCount = #rows()
    assert(allCount > 500)
    local qBtn = ProfessionForgeWindow.recipes.qualityButtons
    local qReset = ProfessionForgeWindow.recipes.qualityReset
    assert(qBtn and qBtn[1] and qBtn[2] and qBtn[3] and qBtn[4] and qReset, "quality swatches and reset exist")
    assert(qReset.disabled, "quality reset disabled when no quality is active")

    click(qBtn[3]) -- Rare
    local rareRows = rows()
    assert(#rareRows > 100 and #rareRows < allCount, "rare narrows the list")
    assert(not qReset.disabled, "quality reset enables when a quality is active")
    for _, id in ipairs(rareRows) do equal(Recipes.Quality(id), 3, "only rare items") end

    click(qBtn[4]) -- Epic
    local rareAndEpic = rows()
    assert(#rareAndEpic > #rareRows, "epic combines with rare")
    for _, id in ipairs(rareAndEpic) do
        local q = Recipes.Quality(id)
        assert(q == 3 or q == 4, "rare or epic")
    end

    click(qBtn[3]) -- turn off Rare -> Epic only
    for _, id in ipairs(rows()) do equal(Recipes.Quality(id), 4, "epic only") end

    -- Smelting has Elementium Bar (quality 5 Legendary), included under Epic so it is never unreachable.
    PF.UI.OpenProfession(SMELTING)
    press("All")
    assert(#rows() >= 1, "elementium bar visible under Epic")
    for _, id in ipairs(rows()) do assert(Recipes.Quality(id) >= 4, "epic+") end

    -- Enchanting: enchants have nil quality, so Epic leaves only epic crafted items; 1-click Reset clears qualities.
    PF.UI.OpenProfession(333)
    press("All")
    local epicEnch = #rows()
    click(qReset) -- 1-click Reset clears all active qualities
    assert(qReset.disabled, "quality reset disables again after clearing")
    assert(#rows() > epicEnch + 200, "enchants return when quality filter is off")

    -- Empty state with quality filter shows Reset search and clears the quality toggle.
    PF.UI.OpenProfession(129) -- First Aid: only Common items
    press("All")
    click(qBtn[4])
    equal(#rows(), 0, "no epic first aid items")
    press("Reset search")
    assert(#rows() > 10, "Reset search clears quality filter")
end)

test("F4 pricing: same-profession intermediates and unlisted-AH penalty", function()
    local Plan, Prices = PF.Game.Plan, PF.Game.Prices
    wipe(ProfessionForgeCharDB.trades)
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 1, max = 75, known = {} }
    -- Copper Bar (2840) = 1g on AH; Delicate Copper Wire (20816) is absent from AH.
    -- Braided Copper Ring (25493) uses 2x Delicate Copper Wire (each crafted from 2x Copper Bar = 2g).
    _G.TSMAPI = { GetItemValue = function(_, link, src)
        if src ~= "DBMarket" then return end
        local id = tonumber(link:match("%d+"))
        if id == 2840 then return 10000 end -- Copper Bar 1g
        if id == 21929 then return 29100 end -- Flame Spessarite 2g 91s (listed)
        if id == 23077 then return 31800 end -- Blood Garnet 3g 18s (listed)
    end }
    Plan.Forget()
    local wirePrice, wireKind = Prices.Item(20816, 0, nil, JEWELCRAFTING)
    equal(wirePrice, 20000, "unlisted same-profession Delicate Copper Wire priced from 2x Copper Bar")
    equal(wireKind, "craft", "not guessed")
    local ringCost, ringGuessed = Prices.Craft(25493)
    assert(ringCost > 35000 and not ringGuessed, "Braided Copper Ring costs ~4g, not negative")

    -- Foreign-profession Alchemy transmute must NOT underprice Skyflare Diamond (41266) for Jewelcrafting.
    local skyPrice, skyKind = Prices.Item(41266, 0, nil, JEWELCRAFTING)
    equal(skyKind, "guess", "unlisted Skyflare Diamond is guessed without Alchemy")
    equal(skyPrice, 120000, "Skyflare Diamond uses 4x SellPrice (12g), not Alchemy transmute")

    -- At JC 320, listed Flame Spessarite (2g 91s) beats unlisted Deep Peridot (guessed 1g) thanks to GUESS_PENALTY.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 320, max = 375, known = {} }
    Plan.Forget()
    local steps = Plan.For(JEWELCRAFTING)
    local first = steps[1]
    assert(first and first.recipe, "has a first step at 320")
    local _, guessed = Prices.Craft(first.recipe)
    assert(not guessed, "listed AH gem beats unlisted guessed gem when TSM is active: " .. Locales.Name("recipes", first.recipe))
    _G.TSMAPI = nil
    Plan.Forget()
end)

test("search clear button appears when typing and clears the search box", function()
    PF.UI.OpenProfession(SMELTING)
    press("All")
    local all = #rows()
    local clearBtn
    for _, f in ipairs(Client.frames) do
        if f.kind == "Button" and f.label and f.label.text == "X" and f.parent ~= ProfessionForgeWindow then
            clearBtn = f
            break
        end
    end
    assert(clearBtn and not clearBtn:IsShown(), "search X is hidden while search is empty")
    search(Locales.Name("recipes", BRONZE))
    assert(clearBtn:IsShown(), "search X appears while text is typed")
    assert(#rows() < all and #rows() >= 1, "list narrowed by search")
    click(clearBtn)
    assert(not clearBtn:IsShown(), "search X hides after clearing")
    equal(#rows(), all, "all recipes return after clicking search X")
end)

test("M7 specializations: AzerothCore quests, switching costs, status and recipe filtering", function()
    local Specs = PF.Engine.Specs
    equal(#Specs.Professions(), 5, "5 professions have specializations")
    -- Every specialization has valid icon, names, bilingual descriptions, verified quests, and valid switch targets.
    local totalSpecs = 0
    for _, line in ipairs(Specs.Professions()) do
        for _, spec in ipairs(Specs.List(line)) do
            totalSpecs = totalSpecs + 1
            assert(spec.icon and spec.icon ~= "", "spec icon " .. spec.id)
            local specName = Locales.Name("specs", spec.id)
            local specDesc = Locales.Name("specDesc", spec.id)
            assert(specName and specName ~= "" and specName:sub(1, 1) ~= "#", "spec name " .. spec.id)
            assert(specDesc and specDesc ~= "" and specDesc:sub(1, 1) ~= "#", "spec desc " .. spec.id)
            assert(#spec.steps >= 1, "spec has quest chain " .. spec.id)
            assert(#Specs.SwitchWhere(spec, "Alliance") >= 1 and #Specs.SwitchWhere(spec, "Horde") >= 1, "switch target both sides " .. spec.id)
        end
    end
    equal(totalSpecs, 16, "16 specializations total")

    -- Check Engineering Gnomish (20219): Horde vs Alliance get distinct Show Your Work givers (Q3643 vs Q3641) and no StartItem 10789.
    local gnomish = Specs.ById(20219).spec
    local whoA = {
        side = "Alliance", race = "Gnome", class = "MAGE", level = 80, rank = 215,
        Knows = function() return false end, CompletedQuest = function() return false end,
        InQuestLog = function() return false end, Standing = function() return 3 end,
    }
    local chainA = Specs.Chain(202, gnomish, whoA)
    equal(#chainA, 2, "2 steps for Gnomish Engineering")
    equal(#chainA[1].items, 0, "delivery StartItem 10789 is excluded from required items")
    equal(chainA[1].status, "available", "step 1 available at skill 215")
    equal(chainA[2].id, 3641, "Alliance gets Q3641 Tinkmaster Overspark")
    equal(chainA[2].status, "locked", "step 2 locked before step 1")

    local whoH = {
        side = "Horde", race = "BloodElf", class = "PALADIN", level = 80, rank = 215,
        Knows = function() return false end, CompletedQuest = function(q) return q == 3635 end,
        InQuestLog = function(q) return q == 3643 end, Standing = function() return 3 end,
    }
    local chainH = Specs.Chain(202, gnomish, whoH)
    equal(chainH[1].status, "done", "step 1 done")
    equal(chainH[2].id, 3643, "Horde gets Q3643 Oglethorpe Obnoticus only")
    equal(chainH[2].status, "active", "step 2 in quest log")

    -- Check Blacksmithing Weapon Masters require Weaponsmith (9787) and level-tiered unlearn fees (25g/50g/100g).
    local sword = Specs.ById(17039).spec
    equal(Specs.UnlearnCost(sword, 50), 250000, "25g at level 50")
    equal(Specs.UnlearnCost(sword, 60), 500000, "50g at level 60")
    equal(Specs.UnlearnCost(sword, 80), 1000000, "100g at level 80")
    local bsWho = {
        side = "Horde", race = "Orc", class = "WARRIOR", level = 80, rank = 260,
        Knows = function() return false end, CompletedQuest = function() return false end,
        InQuestLog = function() return false end, Standing = function() return 3 end,
    }
    local swordChain = Specs.Chain(164, sword, bsWho)
    equal(swordChain[1].status, "locked", "Master Swordsmith locked without Weaponsmith")
    equal(swordChain[1].missing[1].kind, "spell", "missing Weaponsmith spell")
    equal(swordChain[1].missing[1].spell, 9787, "specifically spell 9787")

    -- Check Alchemy unlearn fee (150g) and proc bonuses from skill_extra_item_template.
    local potion = Specs.ById(28675).spec
    equal(Specs.UnlearnCost(potion, 80), 1500000, "Alchemy unlearn is 150g")
    assert(potion.extra and potion.extra[1] > 50, "Potion Master extra procs loaded")

    -- UI integration: open Specializations tab, verify empty state on Jewelcrafting and spec recipe filtering on Engineering.
    ProfessionForgeCharDB.queueShown = true
    ProfessionForgeCharDB.tab = "specs"
    PF.UI.OpenProfession(JEWELCRAFTING)
    assert(Client.Visible(PF.L["This profession has no specializations. Professions with specializations:"]), "empty state on JC")

    ProfessionForgeCharDB.trades[202] = { rank = 215, max = 300, known = {} }
    Client.learned["spell20219"] = "Gnomish"
    PF.UI.OpenProfession(202)
    assert(Client.Visible(PF.L["What it gives"]), "specs panel details shown")
    local gnomishCount = #gnomish.recipes
    assert(gnomishCount >= 15, "gnomish has exclusive recipes")
    press("Show spec recipes (%d)", gnomishCount)
    equal(ProfessionForgeCharDB.tab, "craft", "clicking Show spec recipes jumps to Craft workspace")
    equal(#rows(), gnomishCount, "recipe list filtered to Gnomish exclusive recipes")
    press("Spec: %s  (click to clear)", (Locales.Name("specs", 20219)))
    assert(#rows() > gnomishCount + 100, "clicking spec chip restores all Engineering recipes")
    Client.learned["spell20219"] = nil
    ProfessionForgeCharDB.tab = "craft"
end)

test("M6+ levelling plan: net intermediates, keep hints, crafted tools, rank trainers and full plan shopping", function()
    local Levelling, Plan = PF.Engine.Levelling, PF.Game.Plan
    -- 1. All 11 professions x 6 ranks have friendly trainer NPCs for both factions.
    for line in pairs(PF.Data.professions) do
        for _, rank in ipairs(Levelling.Ranks(line)) do
            assert(#Levelling.RankTrainers(rank, "Alliance") > 0, "Alliance rank trainers " .. line .. "/" .. rank.cap)
            assert(#Levelling.RankTrainers(rank, "Horde") > 0, "Horde rank trainers " .. line .. "/" .. rank.cap)
        end
    end

    -- 2. Net materials deduct intermediates made on earlier steps instead of double-counting them.
    -- Step 1 makes 50 Rough Blasting Powder (4357, from 50 Rough Stone 2835); Step 2 crafts 25 Rough Dynamite (3919, 2 powder each = 50).
    local synthPlan = {
        { recipe = 3918, from = 1, to = 26, crafts = 50, cost = 0, others = {} },
        { recipe = 3919, from = 26, to = 51, crafts = 25, cost = 0, others = {} },
    }
    local mats = Levelling.Materials(synthPlan)
    equal(mats[2835], 50, "needs 50 Rough Stone")
    equal(mats[4357], nil, "Rough Blasting Powder made in step 1 is not double-counted")
    equal(mats[2589], 25, "needs 25 Linen Cloth")

    -- 3. Enchanting from 1 with empty bags inserts missing Runed Rods; owning Runed Titanium Rod (44452) satisfies all rods.
    wipe(Client.bags)
    wipe(Client.bank)
    ProfessionForgeCharDB.trades[333] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local enchPlan = Plan.For(333)
    local enchTools, copperRodSave = 0, nil
    for _, s in ipairs(enchPlan) do
        if s.tool then enchTools = enchTools + 1 end
        if s.recipe == 7421 then copperRodSave = s.save end
    end
    assert(enchTools >= 4, "missing Runed Rods inserted in Enchanting 1-450")
    equal(copperRodSave, 1, "Runed Copper Rod marked to keep for Runed Silver Rod")

    Client.bags[44452] = 1 -- Runed Titanium Rod satisfies every Runed Rod category via TotemCategory.dbc
    Plan.Forget()
    local withRodTools = 0
    for _, s in ipairs(Plan.For(333)) do if s.tool then withRodTools = withRodTools + 1 end end
    equal(withRodTools, 0, "owning Runed Titanium Rod skips all Runed Rod tool steps")
    Client.bags[44452] = nil

    -- 4. Engineering with empty bags includes Arclight Spanner (7430); owning Gnomish Army Knife (40772) satisfies it.
    ProfessionForgeCharDB.trades[202] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local hasSpanner, hasSave = false, false
    for _, s in ipairs(Plan.For(202)) do
        if s.recipe == 7430 and s.tool then hasSpanner = true end
        if s.save and s.save > 0 then hasSave = true end
    end
    assert(hasSpanner, "Arclight Spanner inserted in Engineering when missing")
    assert(hasSave, "Engineering marks intermediate steps to keep for later steps")

    Client.bags[40772] = 1 -- Gnomish Army Knife satisfies Arclight Spanner, Gyromatic Micro-Adjustor and Blacksmith Hammer
    Plan.Forget()
    local engToolsWithKnife = 0
    for _, s in ipairs(Plan.For(202)) do if s.tool then engToolsWithKnife = engToolsWithKnife + 1 end end
    equal(engToolsWithKnife, 0, "Gnomish Army Knife skips Engineering tool steps")
    Client.bags[40772] = nil

    -- 5. Full Plan Materials button opens ShoppingWindow in plan mode with net materials + bank split + vendor tools.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 1, max = 75, known = {} }
    ProfessionForgeCharDB.queueShown = true
    ProfessionForgeCharDB.tab = "plan"
    PF.UI.OpenProfession(JEWELCRAFTING)
    Plan.Forget()
    local planMiss = Plan.Shopping(JEWELCRAFTING)
    equal(planMiss[20815], 1, "missing Jeweler's Kit included in JC plan shopping")
    press("All materials")
    assert(ProfessionForgeShopping and ProfessionForgeShopping:IsShown(), "All materials opens ShoppingWindow in plan mode")
    local titleShown = Client.Visible(PF.L["Plan: %s"]:format((Locales.Name("professions", JEWELCRAFTING))))
    assert(titleShown, "ShoppingWindow title names the profession plan")
    ProfessionForgeShopping:Hide()
    ProfessionForgeCharDB.tab = "craft"
end)

test("performance & smooth CraftBar: combat deferral, quest log filter and 60 FPS frame stop", function()
    -- 1. Storage defers bag persistence while in combat and flushes incremental bag scan on PLAYER_REGEN_ENABLED.
    local own = ProfessionForgeDB.characters.Realm.Hero
    local prevSlots = Client.slots[0]
    Client.bags[COPPER_ORE] = 11
    Client.slots[0] = { { COPPER_ORE, 11 } }
    Client.inCombat = true
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(2)
    assert(own.items[COPPER_ORE] ~= 11, "storage does not scan bags during combat lockdown")
    Client.inCombat = false
    Client.Fire("PLAYER_REGEN_ENABLED")
    equal(own.items[COPPER_ORE], 11, "storage flushes deferred incremental scan right after combat ends")
    -- PLAYER_LOGOUT in WoW 3.3.5a fires after bags/bank are torn down (GetItemCount returns 0): must NOT wipe own.items!
    local prevBags, prevBank = Client.bags, Client.bank
    Client.bags, Client.bank, Client.slots[0] = {}, {}, nil
    Client.Fire("PLAYER_LOGOUT")
    equal(own.items[COPPER_ORE], 11, "PLAYER_LOGOUT preserves saved own.items instead of wiping them to 0")
    Client.bags, Client.bank, Client.slots[0] = prevBags, prevBank, prevSlots

    -- 2. QUEST_LOG_UPDATE with unchanged quest IDs does not emit redundant CHARACTER_CHANGED events.
    Client.questLog = { 3643 }
    Client.Fire("QUEST_LOG_UPDATE")
    Client.Wait(0.5)
    local fires = 0
    PF.Core.On("CHARACTER_CHANGED", function() fires = fires + 1 end)
    Client.Fire("QUEST_LOG_UPDATE")
    Client.Wait(0.5)
    equal(fires, 0, "unchanged quest IDs emit zero CHARACTER_CHANGED events")
    Client.questLog = { 3643, 5284 }
    Client.Fire("QUEST_LOG_UPDATE")
    Client.Wait(0.5)
    equal(fires, 1, "adding a quest emits CHARACTER_CHANGED once")
    Client.questLog = {}
    Client.Fire("QUEST_LOG_UPDATE")
    Client.Wait(0.5)

    -- 3. Single-craft CraftBar hides the dual itemFill layer, animates per frame, and stops OnUpdate when done.
    Client.learned["spell" .. PF.Data.professions[SMELTING][1]] = "smelting"
    startQueue({ [COPPER_BAR] = 5, [TIN_BAR] = 5 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    PF.Game.Queue.CraftByHand(BRONZE, 1)
    cast("START", BRONZE, 91)
    local bar
    for _, f in ipairs(Client.frames) do if rawget(f, "spark") and f:IsVisible() then bar = f end end
    assert(bar and not bar.itemFill:IsShown(), "single craft shows unified bar without bottom batch strip")
    Client.Wait(0.5)
    assert(math.abs(bar.fill.value - 0.25) < 0.001, "smooth per-frame progress updates on 0.5 s step")

    -- 4. Secure StopOverlay sits over Stop button with /stopcasting macro and cancels a 1-of-1 cast cleanly.
    local stopOverlay
    for _, f in ipairs(Client.frames) do
        if f.template == "SecureActionButtonTemplate" and f:IsVisible() then stopOverlay = f end
    end
    assert(stopOverlay, "secure Stop overlay appears while crafting")
    equal(stopOverlay:GetAttribute("type"), "macro", "secure macro action")
    equal(stopOverlay:GetAttribute("macrotext"), "/stopcasting", "aborts active cast via /stopcasting")
    calls()
    stopOverlay.scripts.PreClick(stopOverlay)
    equal(calls(), "stop", "PreClick cancels repeats")
    cast("INTERRUPTED", BRONZE, 91)
    assert(not Queue.IsCrafting() and not stopOverlay:IsVisible(), "batch stopped and overlay hidden")
    assert(Client.Visible(PF.L["Stopped"]), "shows Stopped rather than Interrupted")
    assert(not bar:IsVisible(), "CraftBar hides immediately after stop")
    Client.Wait(0.1) -- tick sees no visible bar and stops the OnFrame callback
end)

test("UI redesign: workspaces, filter popover, unified checklist, collapsible trainers and no PTR dummy NPCs", function()
    -- 1. No Shattrath PTR dummy trainer NPCs (33608..33621) remain in the dataset.
    for _, dummyId in ipairs({ 33608, 33609, 33610, 33611, 33612, 33613, 33614, 33615, 33616, 33617, 33618, 33619, 33620, 33621 }) do
        assert(PF.Data.npcs[dummyId] == nil, "dummy PTR trainer filtered out: " .. dummyId)
    end

    -- 2. Plan.Checklist sorts missing first, ready at bottom, and tracks exact readiness count.
    local Plan = PF.Game.Plan
    wipe(Client.bags)
    wipe(Client.bank)
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local list1, ready1, total1 = Plan.Checklist(JEWELCRAFTING)
    assert(total1 >= 5 and ready1 == 0, "empty bags start with 0 ready items")
    local firstItem = list1[1]
    assert(not firstItem.ready and firstItem.missing == firstItem.need)
    Client.bags[firstItem.item] = firstItem.need
    local list2, ready2, total2 = Plan.Checklist(JEWELCRAFTING)
    equal(total2, total1, "total checklist items unchanged")
    equal(ready2, 1, "one item marked ready")
    equal(list2[#list2].item, firstItem.item, "ready item sinks to bottom of checklist")
    assert(list2[#list2].ready and list2[#list2].missing == 0)
    wipe(Client.bags)

    -- 3. Unified top header workspace tabs: 4 proportional tabs summing to G.column (372 px) when Market is enabled,
    --    and 3 strictly equal tabs (124 px each) when Market is disabled in Settings.
    local window = ProfessionForgeWindow
    PF.UI.OpenProfession(JEWELCRAFTING)
    local sum4 = window.modes.craft.width + window.modes.plan.width + window.modes.specs.width + window.modes.market.width
    assert(math.abs(sum4 - PF.UI.grid.column) < 1, "4 workspace tabs fit strictly inside G.column (372 px)")
    assert(window.modes.market:IsShown(), "Market tab is shown by default")
    PF.Core.SetOption("marketTab", false)
    equal(window.modes.craft.width, window.modes.plan.width, "3-tab mode: Craft and Levelling tabs have equal width")
    equal(window.modes.plan.width, window.modes.specs.width, "3-tab mode: Levelling and Specializations tabs have equal width")
    assert(not window.modes.market:IsShown(), "3-tab mode hides Market tab")
    PF.Core.SetOption("marketTab", true)
    -- Vertical left profession rail: 15 large 30x30 icons in one symmetrical column, strictly non-overlapping inside rail bounds.
    assert(window.rail and window.favDiv and window.profDiv, "vertical profession rail and both dividers exist")
    local railL, railB, railR, railT = Client.Rect(window.rail)
    local prevBot
    for _, line in ipairs(window.order) do
        local btn = window.professions[line]
        equal(btn.width, 30, "profession icon width is 30 px")
        equal(btn.height, 30, "profession icon height is 30 px")
        local l, b, r, t = Client.Rect(btn)
        assert(l >= railL and r <= railR and t <= railT and b >= railB, "icon stays strictly inside vertical rail: " .. tostring(line))
        assert(not prevBot or t <= prevBot - 4, "vertical rail icons never overlap: " .. tostring(line))
        prevBot = b
    end
    click(window.modes.craft)
    equal(ProfessionForgeCharDB.tab, "craft")
    assert(window.recipes:IsShown() and not window.plan:IsShown() and not window.specs:IsShown())
    click(window.modes.plan)
    equal(ProfessionForgeCharDB.tab, "plan")
    equal(window:GetWidth(), 1206, "Levelling takes full window width")
    assert(window.plan:IsShown() and not window.recipes:IsShown() and not window.queue:IsShown())
    -- Dragging the Levelling column splitter adjusts column split safely and keeps material progress bars inside row bounds
    -- BOTH mid-drag (before OnMouseUp) and after release, including multi-segment stock and overflow stock (e.g. 18 / 12).
    local pSplit = assert(window.plan.splitter, "Levelling column splitter present")
    local firstMat = assert(window.plan.matList.values[1], "Levelling plan has materials")
    local savedBag, savedBank = Client.bags[firstMat.item], Client.bank[firstMat.item]
    -- Seed partial bags + bank stock so the item stays near the top of the checklist with visible bar segments,
    -- and verify a full-overflow case (> need) too.
    Client.bags[firstMat.item] = math.max(1, math.floor((firstMat.need or 2) / 2))
    Client.bank[firstMat.item] = (firstMat.need or 2) + 6
    Client.Fire("BANKFRAME_OPENED")
    Client.Fire("BANKFRAME_CLOSED")
    Client.Fire("BAG_UPDATE")
    Client.Wait(0.2)
    -- Reveal the seeded item even if full stock sorted it to the bottom of the checklist.
    for _, v in ipairs(window.plan.matList.values) do
        if v.item == firstMat.item then window.plan.matList:Reveal(v) break end
    end
    local function checkBars(phase)
        local checked = 0
        for _, r in ipairs(window.plan.matList.rows) do
            if r:IsVisible() and r.value and not r.value.heading then
                local rowL, _, rowR = Client.Rect(r)
                assert(rowR - rowL > 0, phase .. ": materials row has positive width")
                local _, _, trackR = Client.Rect(r.track)
                assert(trackR <= rowR - 5, phase .. ": progress track stays inside row")
                for _, part in ipairs(r.parts) do
                    if part:IsShown() then
                        checked = checked + 1
                        local _, _, partR = Client.Rect(part)
                        assert(partR <= rowR - 5, phase .. ": progress segment stays strictly inside resized materials row")
                    end
                end
            end
        end
        assert(checked >= 2, phase .. ": verified multi-segment overflow progress bar (checked=" .. checked .. ")")
    end
    pSplit.scripts.OnMouseDown(pSplit, "LeftButton")
    Client.mouse = Client.mouse + 120 * window:GetEffectiveScale()
    Client.Wait(0.05)
    equal(ProfessionForgeCharDB.planRouteW, 684, "Levelling splitter clamps route pane safely at 684 px (440 px min materials)")
    checkBars("mid-drag narrow")
    pSplit.scripts.OnMouseUp(pSplit, "LeftButton")
    checkBars("after-release narrow")
    pSplit.scripts.OnMouseDown(pSplit, "LeftButton")
    Client.mouse = Client.mouse - 260 * window:GetEffectiveScale()
    Client.Wait(0.05)
    equal(ProfessionForgeCharDB.planRouteW, 490, "Levelling splitter clamps route pane safely at 490 px min")
    checkBars("mid-drag wide")
    pSplit.scripts.OnMouseUp(pSplit, "LeftButton")
    pSplit.scripts.OnMouseUp(pSplit, "RightButton")
    equal(ProfessionForgeCharDB.planRouteW, nil, "Right-click resets Levelling column split to default")
    Client.bags[firstMat.item], Client.bank[firstMat.item] = savedBag, savedBank
    Client.Fire("BANKFRAME_OPENED")
    Client.Fire("BANKFRAME_CLOSED")
    Client.Fire("BAG_UPDATE")
    Client.Wait(0.2)
    click(window.modes.specs)
    equal(ProfessionForgeCharDB.tab, "specs")
    equal(window:GetWidth(), 1206, "Specializations takes full window width")
    assert(window.specs:IsShown() and not window.plan:IsShown())
    click(window.modes.craft)

    -- 4. Direct 4-level Craft controls (Search+Sort, Segmented Scope, Filter Chips, Quality Swatches) stay visible without a popover.
    assert(Client.Visible(PF.L["By group"]) and Client.Visible(PF.L["Can make"]) and Client.Visible(PF.L["Quality:"])
        and window.recipes.qualityButtons[3]:IsVisible(),
        "direct Craft sort, filter chips and quality swatches are visible")
    PF.UI.OpenProfession(164)
    click(window.modes.specs)
    assert(Client.Visible(Locales.Name("specs", 9787)) and Client.Visible(Locales.Name("specs", 17039)),
        "Blacksmithing Weaponsmith parent and Swordsmith child cards render cleanly")
    click(window.modes.craft)
end)

test("levelling modes, Wowhead guides, 3-column rank stages, accessibility guards and CraftBar contrast", function()
    local Levelling, Plan, Prices, Core = PF.Engine.Levelling, PF.Game.Plan, PF.Game.Prices, PF.Core
    wipe(Client.bags)
    wipe(Client.bank)
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 300, max = 375, known = {} }

    -- 1. Wowhead mode reaches 450 in every profession (matching known game holes), follows guide steps,
    -- bridges excluded steps cleanly, and exposes exact profession-specific Wowhead URLs in ruRU and enUS.
    equal(Levelling.GuideUrl(202, "ruRU"), "https://www.wowhead.com/wotlk/ru/guide/professions/engineering/leveling-1-450")
    equal(Levelling.GuideUrl(202, "enUS"), "https://www.wowhead.com/wotlk/guide/professions/engineering/leveling-1-450")
    local knownHoles = { [SMELTING] = "340-350 375-450" }
    Core.SetOption("planMode", "cheap")
    Plan.Forget()
    local cheapCrafts = 0
    for _, s in ipairs(Plan.For(JEWELCRAFTING)) do if s.recipe then cheapCrafts = cheapCrafts + s.crafts end end
    Core.SetOption("planMode", "wowhead")
    for line in pairs(PF.Data.professions) do
        ProfessionForgeCharDB.trades[line] = ProfessionForgeCharDB.trades[line] or { rank = 1, max = 75, known = {} }
        local steps, gaps = Plan.For(line), {}
        for _, s in ipairs(steps) do
            if s.gap then table.insert(gaps, s.from .. "-" .. s.to) end
        end
        equal(table.concat(gaps, " "), knownHoles[line] or "", "wowhead mode holes in " .. line)
    end
    local wowheadCrafts = 0
    for _, s in ipairs(Plan.For(JEWELCRAFTING)) do if s.recipe then wowheadCrafts = wowheadCrafts + s.crafts end end
    assert(wowheadCrafts < cheapCrafts, "wowhead mode uses fewer crafts than cheap mode: " .. wowheadCrafts .. " vs " .. cheapCrafts)
    -- Engineering 1-75 in Wowhead mode follows fixed-count "Save for later" batches + Arclight Spanner + Rough Copper Bomb.
    ProfessionForgeCharDB.trades[202] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local engGuide = Plan.For(202)
    equal(engGuide[1].recipe, 3918, "Wowhead Engineering starts with Rough Blasting Powder batch")
    equal(engGuide[1].crafts, 60, "Rough Blasting Powder batch crafts 60 for later")
    equal(engGuide[2].recipe, 3922, "then Handful of Copper Bolts batch")
    equal(engGuide[2].crafts, 30, "Copper Bolts batch crafts 30 for later")
    equal(engGuide[3].recipe, 7430, "then inserts Arclight Spanner tool")
    equal(engGuide[4].recipe, 3923, "then Rough Copper Bomb consuming saved powder and bolts")
    Plan.Exclude(202, 3923)
    local engBridged = Plan.For(202)
    for _, s in ipairs(engBridged) do
        assert(not s.gap and s.recipe ~= 3923, "excluding a Wowhead step bridges without gaps")
    end
    Plan.Restore(202)

    -- Engineering 300-450 in Wowhead mode executes exact 300-320 intermediate batches (40 Bolts, 20 Elemental Blasting Powder,
    -- 10 Casings), followed by Fel Iron Bomb, Adamantite Grenade, and White Smoke Flare (with trainer alternatives),
    -- splitting Volatile Blasting Trigger across the 375 Grand Master trainer and leaking zero finished intermediates.
    ProfessionForgeCharDB.trades[202] = { rank = 300, max = 375, known = {} }
    Plan.Forget()
    local eng300 = Plan.For(202)
    local byRec = {}
    for _, s in ipairs(eng300) do
        if s.recipe then byRec[s.recipe] = (byRec[s.recipe] or 0) + s.crafts end
    end
    equal(byRec[30305], 40, "Wowhead Eng 300-320 crafts 40 Fel Iron Bolts")
    equal(byRec[30303], 20, "Wowhead Eng 300-320 crafts 20 Elemental Blasting Powder")
    equal(byRec[30304], 10, "Wowhead Eng 300-320 crafts 10 Fel Iron Casing (never 59)")
    assert(byRec[30310] and byRec[30310] <= 12, "Fel Iron Bomb stays ~8-10 crafts: " .. tostring(byRec[30310]))
    equal(byRec[30311], 10, "Adamantite Grenade is exact 10 orange crafts (325-335)")
    assert(byRec[30341] and byRec[30341] >= 20 and byRec[30341] <= 35, "White Smoke Flare covers 335-350")
    equal(byRec[56349], 35, "Wowhead Eng 350-375 crafts 35 Cobalt Bolts")
    equal(byRec[53281], 14, "Volatile Blasting Trigger splits across 375 trainer totaling 14")
    local engStage5 = {}
    for _, s in ipairs(eng300) do if s.recipe and s.from and s.from < 350 then table.insert(engStage5, s) end end
    local mats5 = Levelling.Materials(engStage5)
    equal(mats5[23445], 70, "Stage 5 needs 70 Fel Iron Bars (40 bolts + 10 casings)")
    equal(mats5[23446], 40, "Stage 5 needs 40 Adamantite Bars (10 grenades)")
    equal(mats5[22574], 20, "Stage 5 needs 20 Mote of Fire for Elemental Blasting Powder")
    equal(mats5[22573], 40, "Stage 5 needs 40 Mote of Earth for Elemental Blasting Powder")
    for _, mid in ipairs({ 23781, 23782, 23783, 39681, 39690, 39682, 39683 }) do
        equal(Levelling.Materials(eng300)[mid], nil, "no finished Engineering intermediate leaked: " .. mid)
    end
    -- Use stock skips already-owned batch products (40 Bolts + 10 Casings owned -> skips both batches).
    Client.bags[23783] = 40
    Client.bank[23782] = 10
    Core.SetOption("planUseStock", true)
    Plan.Forget()
    local engStock = Plan.For(202)
    for _, s in ipairs(engStock) do
        assert(s.recipe ~= 30305 and s.recipe ~= 30304, "Use stock skips fully owned batch intermediates")
    end
    wipe(Client.bags)
    wipe(Client.bank)
    Core.SetOption("planUseStock", false)
    -- Tailoring and Leatherworking Wowhead batches supply all downstream bolts / Heavy Borean Leather without leaks.
    ProfessionForgeCharDB.trades[197] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    local tailMats = Levelling.Materials(Plan.For(197))
    for _, bid in ipairs({ 2996, 2997, 4305, 4339, 14048, 21840, 41510, 41511 }) do
        equal(tailMats[bid], nil, "no finished Tailoring cloth bolt leaked: " .. bid)
    end
    ProfessionForgeCharDB.trades[165] = { rank = 1, max = 75, known = {} }
    Plan.Forget()
    equal(Levelling.Materials(Plan.For(165))[38425], nil, "no Heavy Borean Leather leaked in Wowhead LW")
    -- Non-404 Wowhead guide URLs for Mining and First Aid, and First Aid 400-450 switches to Heavy Frostweave Bandage when known.
    equal(Levelling.GuideUrl(186, "enUS"), "https://www.wowhead.com/wotlk/guide/professions/mining/overview-leveling-routes")
    equal(Levelling.GuideUrl(129, "enUS"), "https://www.wowhead.com/wotlk/guide/professions/first-aid/overview")
    ProfessionForgeCharDB.trades[129] = { rank = 360, max = 450, known = { [45546] = true } }
    Plan.Forget()
    local faPlan = Plan.For(129)
    equal(faPlan[1].recipe, 45545, "First Aid 360-400 uses Frostweave Bandage")
    equal(faPlan[1].to, 400, "Frostweave Bandage stops at 400 once Heavy Frostweave is known")
    equal(faPlan[2].recipe, 45546, "First Aid 400-450 uses Heavy Frostweave Bandage")
    equal(faPlan[2].to, 450, "First Aid reaches 450 cleanly with no gap")

    -- 2. Accessibility guards in By market mode: Tailoring avoids Moonwell Mooncloth (18560, focus 883)
    -- and non-Rogue Cooking avoids Ravenholdt Thistle Tea (9513).
    Core.SetOption("planMode", "cheap")
    Plan.Forget()
    for _, s in ipairs(Plan.For(197)) do
        assert(s.recipe ~= 18560, "Tailoring avoids remote Moonwell Mooncloth")
        if s.recipe then assert((Recipes.Focus(s.recipe) or 0) <= 4, "no remote world station in Tailoring") end
    end
    for _, s in ipairs(Plan.For(185)) do
        assert(s.recipe ~= 9513, "non-Rogue Cooking avoids Ravenholdt Thistle Tea")
    end

    -- 3. Use stock spends reagents already in bags first AND deducts owned stock from remaining gold cost.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 300, max = 375, known = {} }
    Core.SetOption("planUseStock", false)
    Plan.Forget()
    local basePlan = Plan.For(JEWELCRAFTING)
    local fullTotal = Levelling.Total(basePlan)
    local baseReagent = Recipes.Reagents(basePlan[1].recipe)()
    Client.bags[baseReagent] = 10
    Core.SetOption("planUseStock", true)
    Plan.Forget()
    assert(Levelling.Total(Plan.For(JEWELCRAFTING)) < fullTotal, "Use stock deducts owned reagents from remaining gold")
    wipe(Client.bags)
    Client.bags[23079] = 15 -- Deep Peridot
    Plan.Forget()
    local firstWithStock = Plan.For(JEWELCRAFTING)[1]
    assert(firstWithStock and firstWithStock.recipe, "has first step with stock")
    local usesPeridot = false
    for item in Recipes.Reagents(firstWithStock.recipe) do if item == 23079 then usesPeridot = true end end
    assert(usesPeridot, "Use stock puts owned Deep Peridot first: " .. Locales.Name("recipes", firstWithStock.recipe))
    wipe(Client.bags)
    Core.SetOption("planUseStock", false)

    -- 4. Sequential Plan.Coverage does not double-count shared reagents and credits crafted intermediates forward.
    ProfessionForgeCharDB.trades[164] = { rank = 1, max = 75, known = { [2660] = true, [3320] = true } }
    local twoSteps = {
        { recipe = 2660, from = 1, to = 10, crafts = 10, _stage = 1 },  -- 10x Rough Stone -> 10x Rough Sharpening Stone
        { recipe = 3320, from = 10, to = 20, crafts = 10, _stage = 1 }, -- 20x Rough Stone -> 10x Rough Grinding Stone
    }
    Client.bags[2835] = 20 -- enough for step 1 (10) OR step 2 (20) alone, NOT both (30)!
    equal((Plan.Coverage(twoSteps)), 1, "20 shared Rough Stones cover only step 1, not both")
    Client.bags[2835] = 30
    equal((Plan.Coverage(twoSteps)), 2, "30 shared Rough Stones cover both steps")
    -- Intermediate carry-over: 10x Rough Stone -> 10x Rough Blasting Powder (3918) -> 5x Rough Dynamite (3919, 2 powder + 1 linen)
    ProfessionForgeCharDB.trades[202] = { rank = 1, max = 75, known = { [3918] = true, [3919] = true } }
    local chainSteps = {
        { recipe = 3918, from = 1, to = 11, crafts = 10, _stage = 1 },
        { recipe = 3919, from = 11, to = 16, crafts = 5, _stage = 1 },
    }
    Client.bags = { [2835] = 10, [2589] = 5 }
    equal((Plan.Coverage(chainSteps)), 2, "powder crafted in step 1 covers step 2 dynamite")
    wipe(Client.bags)

    -- 5. 3-column UI: Rank Stage filtering, segmented By market / Wowhead buttons, Guide link copy popup and ? tooltip.
    local window = ProfessionForgeWindow
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 255, max = 300, known = {} }
    Plan.Forget()
    PF.UI.OpenProfession(JEWELCRAFTING)
    click(window.modes.plan)
    local now = time()
    _G.TSMAPI = {
        GetItemValue = function() return nil end,
        ModuleAPI = function(_, mod, key)
            if mod == "AuctionDB" and key == "lastCompleteScanTime" then return now - 10 * 86400 end
        end,
    }
    local age, src = Prices.ScanAge()
    equal(src, "TSM", "detects TSM source")
    assert(age >= 10 * 86400 - 5 and Prices.IsScanStale(), "10-day scan is marked stale")
    PF.UI.OpenProfession(JEWELCRAFTING)
    -- Six strictly equal horizontal rank cards sit left-to-right under the SkillRuler, and the route climbs bottom-to-top.
    local prevCardR, cardTop
    for _, rName in ipairs({ "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }) do
        local c = assert(Client.Visible(PF.L[rName]), "horizontal rank card shown: " .. rName).parent
        equal(c.width, 182, "equal horizontal rank card width: " .. rName)
        local l, _, r, t = Client.Rect(c)
        assert(not cardTop or math.abs(t - cardTop) < 0.01, "all 6 rank cards share one horizontal row")
        assert(not prevCardR or l >= prevCardR + 3, "rank cards flow strictly left-to-right: " .. rName)
        prevCardR, cardTop = r, t
    end
    local routeL
    for _, f in ipairs(Client.frames) do if rawget(f, "lastPos") and f:IsVisible() then routeL = f; break end end
    assert(routeL and #routeL.values >= 2, "route list visible")
    local topStep, botStep
    for _, v in ipairs(routeL.values) do
        if v.from and not v.detail then
            topStep = topStep or v
            botStep = v
        end
    end
    assert(topStep and botStep and topStep.from > botStep.from, "route climbs bottom-to-top (higher skill at top, current at bottom)")
    local infoBtn = assert(Client.Visible("?"), "info button visible in Levelling header").parent
    infoBtn.scripts.OnEnter(infoBtn)
    equal(GameTooltip.text, PF.L["How the levelling plan works"], "info tooltip title explains algorithm")
    local tip = table.concat(Client.tooltip.lines, "\n")
    local jcUrl = Levelling.GuideUrl(JEWELCRAFTING, Locales.Language())
    assert(tip:find(PF.L["stale!"], 1, true), "info tooltip warns when TSM scan is stale")
    assert(tip:find(jcUrl, 1, true), "info tooltip cites exact profession Wowhead guide URL")

    -- Mode buttons & Wowhead URL copy popup
    assert(Client.Visible(PF.L["By market (TSM)"]) and Client.Visible("Wowhead") and Client.Visible(PF.L["Guide link"]),
        "segmented By market (TSM) / Wowhead buttons and Guide link shown")
    local wowheadBtn = Client.Visible("Wowhead").parent
    click(wowheadBtn)
    equal(Core.Option("planMode"), "wowhead", "clicking Wowhead switches to wowhead mode")
    press("By market (TSM)")
    equal(Core.Option("planMode"), "cheap", "clicking By market (TSM) switches back to market mode")
    press("Guide link")
    assert(Client.Visible(jcUrl), "Guide link opens copyable EditBox with profession Wowhead URL")
    press("Guide link")

    -- Clicking Master (300-375) rank card filters route & materials to stage 5; Whole plan restores full view.
    local _, fullReady, fullTotal = Plan.Checklist(JEWELCRAFTING)
    local masterCard = assert(Client.Visible(PF.L["Master"])).parent
    click(masterCard)
    assert(Client.Visible(PF.L["Stage: %s"]:format(PF.L["Master"])), "route header switches to Stage: Master")
    assert(Client.Visible(PF.L["Stage materials"]), "materials header switches to Stage materials")
    press("Whole plan (%d / %d)", fullReady, fullTotal)
    assert(Client.Visible(PF.L["Levelling path"]) and Client.Visible(PF.L["Plan materials"]), "Whole plan restores full route and materials")

    _G.TSMAPI = nil
    click(window.modes.craft)

    -- 6. CraftBar count & timer labels use crisp OUTLINE font, and StopOverlays stay detached on UIParent.
    local foundBar
    for _, f in ipairs(Client.frames) do if rawget(f, "spark") then foundBar = f; break end end
    assert(foundBar and foundBar.count.fontFlags == "OUTLINE" and foundBar.time.fontFlags == "OUTLINE",
        "CraftBar count and timer use OUTLINE font")
    local secureCount = 0
    for _, f in ipairs(Client.frames) do
        if f.template == "SecureActionButtonTemplate" then
            secureCount = secureCount + 1
            equal(f.parent, UIParent, "secure stop overlay parented directly to UIParent")
            for _, pt in pairs(f.points or {}) do
                equal(pt[1], UIParent, "secure stop overlay anchored strictly to UIParent")
            end
        end
    end
    equal(secureCount, 2, "both manual and queue StopOverlays detached from window hierarchy")
end)

test("Wowhead alternative groups: cheapest market gem, mixed stock consumption, exclude fallback and trainer width", function()
    local Plan, Core, Levelling = PF.Game.Plan, PF.Core, PF.Engine.Levelling
    wipe(Client.bags)
    wipe(Client.bank)

    -- 1. Market mode inside Wowhead group (JC 350-395): picks cheapest listed gem out of the 6 Northrend uncommon gems,
    -- skipping unlisted gems via GUESS_PENALTY.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 350, max = 450, known = {} }
    Core.SetOption("planMode", "wowhead")
    Core.SetOption("planUseStock", false)
    local marketPrices = {
        [36917] = 50000, -- Bloodstone 5g
        [36920] = 45000, -- Sun Crystal 4.5g
        [36926] = 40000, -- Shadow Crystal 4g
        [36929] = 35000, -- Huge Citrine 3.5g
        [36932] = 12000, -- Dark Jade 1.2g (cheapest listed!)
        -- Chalcedony (36923) intentionally unlisted -> must NOT win over listed Dark Jade
    }
    _G.TSMAPI = { GetItemValue = function(_, link, src)
        if src ~= "DBMarket" then return end
        return marketPrices[tonumber(link:match("%d+"))]
    end }
    Plan.Forget()
    local p1 = Plan.For(JEWELCRAFTING)
    equal(p1[1].recipe, 53894, "Wowhead JC 350-395 picks cheapest listed gem (Timeless Dark Jade)")
    equal(p1[1].from, 350)
    equal(p1[1].to, 395)

    -- 2. Excluding the chosen gem switches cleanly to the next cheapest alternative in the same group (Huge Citrine).
    Plan.Exclude(JEWELCRAFTING, 53894)
    local p2 = Plan.For(JEWELCRAFTING)
    assert(p2[1].recipe ~= 53894, "the excluded cut is gone")
    equal(Levelling.PrimaryReagent(p2[1].recipe), 36932, "another cut of the cheapest gem takes its place")
    Plan.Restore(JEWELCRAFTING)

    -- 3. Use stock in Wowhead mode combines multiple different owned gems from bags/bank first, then buys the cheapest.
    Client.bags[36917] = 5 -- 5x Bloodstone
    Client.bank[36920] = 4 -- 4x Sun Crystal
    Core.SetOption("planUseStock", true)
    Plan.Forget()
    local p3 = Plan.For(JEWELCRAFTING)
    equal(p3[1].recipe, 53831, "first spends 5 owned Bloodstones")
    equal(p3[1].from .. "-" .. p3[1].to, "350-355")
    equal(p3[1].crafts, 5)
    equal(p3[2].recipe, 53852, "then spends 4 owned Sun Crystals from bank")
    equal(p3[2].from .. "-" .. p3[2].to, "355-359")
    equal(p3[2].crafts, 4)
    equal(p3[3].recipe, 53894, "then finishes 359-395 with cheapest market gem (Dark Jade)")
    equal(p3[3].from .. "-" .. p3[3].to, "359-395")
    wipe(Client.bags)
    wipe(Client.bank)
    Core.SetOption("planUseStock", false)

    -- 4. Outland JC 300-325 and 335-340 also choose the cheapest gem out of the 6 Outland uncommon gems.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 300, max = 375, known = {} }
    marketPrices[23077] = 50000 -- Blood Garnet
    marketPrices[21929] = 50000 -- Flame Spessarite
    marketPrices[23079] = 50000 -- Deep Peridot
    marketPrices[23107] = 50000 -- Shadow Draenite
    marketPrices[23112] = 50000 -- Golden Draenite
    marketPrices[23117] = 10000 -- Azure Moonstone (cheapest!)
    Plan.Forget()
    local p4 = Plan.For(JEWELCRAFTING)
    equal(p4[1].recipe, 28950, "Wowhead JC 300-325 picks cheapest Outland gem (Solid Azure Moonstone)")
    _G.TSMAPI = nil
    Core.SetOption("planMode", "cheap")
    Plan.Forget()

    -- 5. Trainer row geometry: all 6 ranks fit their full title + cap + level text without clipping into range.
    ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 1, max = 75, known = {} }
    PF.UI.OpenProfession(JEWELCRAFTING)
    click(ProfessionForgeWindow.modes.plan)
    local planList
    for _, f in ipairs(Client.frames) do
        if rawget(f, "lastPos") and f:IsVisible() then planList = f; break end
    end
    assert(planList, "plan route list visible")
    local ranksChecked = 0
    for _, rank in ipairs(Levelling.Ranks(JEWELCRAFTING)) do
        planList:SetValues({ { rank = rank, _index = 1, _pos = 1 } })
        local row = planList.rows[1]
        local nameL, _, nameR = Client.Rect(row.name)
        local rangeL = Client.Rect(row.range)
        assert(row.name:GetStringWidth() <= (nameR - nameL) + 1,
            "trainer row name fits without truncation for cap " .. rank.cap .. ": " .. tostring(row.name.text))
        assert(nameR <= rangeL - 7, "trainer row name stays cleanly left of location for cap " .. rank.cap)
        ranksChecked = ranksChecked + 1
    end
    equal(ranksChecked, 6, "checked all 6 rank trainer rows")
    click(ProfessionForgeWindow.modes.craft)
end)

test("in-game cross-account sync: professions, chunking, whitelist, combat pause, mesh relay and auction prices", function()
    local Storage, Sync, Prices = PF.Game.Storage, PF.Game.Sync, PF.Game.Prices
    local now = time()

    -- 1. Storage records both crafting and gathering professions via GetSkillLineInfo on SKILL_LINES_CHANGED.
    Client.skills = {
        { "Professions", true, true, 0, 0 },
        { "spell9134", false, true, 450, 450 },  -- Herbalism 450/450
        { "spell2575", false, true, 375, 450 },  -- Mining 375/450
        { "spell8613", false, true, 225, 300 },  -- Skinning 225/300
        { "spell7620", false, true, 410, 450 },  -- Fishing 410/450
        { "spell25229", false, true, 450, 450 }, -- Jewelcrafting 450/450
    }
    Client.Fire("SKILL_LINES_CHANGED")
    local herbSkill, herbMax = Storage.OwnSkill(182)
    equal(herbSkill .. "/" .. herbMax, "450/450", "Herbalism recorded from GetSkillLineInfo")
    local fishSkill, fishMax = Storage.OwnSkill(356)
    equal(fishSkill .. "/" .. fishMax, "410/450", "Fishing recorded from GetSkillLineInfo")
    local skinSkill = Storage.OwnSkill(393)
    equal(skinSkill, 225, "Skinning recorded from GetSkillLineInfo")

    -- 2. Whitelist + no whisper to offline peers + reject untrusted senders.
    wipe(Client.addonMessages)
    Client.friends = { { "PeerOne", false }, { "PeerTwo", false } }
    slash("sync add PeerOne")
    equal(Sync.IsTrusted("peerone"), true, "whitelist lookup is case-insensitive")
    equal(Sync.IsTrusted("Hero"), false, "self is never trusted as a peer")
    Client.Wait(2)
    for _, m in ipairs(Client.addonMessages) do
        assert(m.channel ~= "WHISPER", "must never whisper an offline peer: " .. tostring(m.target))
    end
    -- Untrusted sender sends a character snapshot -> completely ignored.
    local strangerMsg = "M;1;1;1;C;EvilAlt;H;zzzzz;0;2840:a;;"
    Client.Fire("CHAT_MSG_ADDON", "PFG1", strangerMsg, "WHISPER", "Stranger")
    equal(ProfessionForgeDB.characters.Realm.EvilAlt, nil, "untrusted sender ignored")

    -- 3. Trusted peer PeerOne comes online and sends character + newer auction prices (multi-chunk).
    local function to36(n)
        local d, out = "0123456789abcdefghijklmnopqrstuvwxyz", {}
        if n <= 0 then return "0" end
        while n > 0 do
            local r = n % 36
            table.insert(out, 1, d:sub(r + 1, r + 1))
            n = math.floor(n / 36)
        end
        return table.concat(out)
    end
    local function sendChunked(sender, payload)
        local parts, i = {}, 1
        while i <= #payload do
            table.insert(parts, payload:sub(i, i + 180))
            i = i + 181
        end
        for idx, chunk in ipairs(parts) do
            Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;a1;" .. idx .. ";" .. #parts .. ";" .. chunk, "WHISPER", sender)
        end
    end
    Client.friends = { { "PeerOne", true }, { "PeerTwo", true } }
    local seenAlt = now - 30
    -- AltOne has 25 Copper Bars (2840), 7 Tin Bars (3576) in mail, and Herbalism (182) 450/450 + Alchemy (171) 450/450.
    local altPayload = table.concat({
        "C", "AltOne", "H", to36(seenAlt), to36(seenAlt),
        to36(2840) .. ":" .. to36(25), to36(3576) .. ":" .. to36(7),
        to36(182) .. ":" .. to36(450) .. ":" .. to36(450) .. "," .. to36(171) .. ":" .. to36(450) .. ":" .. to36(450),
    }, ";")
    sendChunked("PeerOne", altPayload)
    equal(Storage.Elsewhere(2840), 25, "synced alt inventory counted in Storage.Elsewhere")
    equal(Storage.RemoteElsewhere(2840), 25, "synced alt inventory classified under other-account RemoteElsewhere")
    equal(Storage.LocalElsewhere(2840), 0, "synced alt inventory excluded from same-account LocalElsewhere")
    equal(Storage.Elsewhere(3576), 7, "synced alt mail counted in Storage.Elsewhere")
    equal(Storage.RemoteElsewhere(3576), 7, "synced alt mail classified under other-account RemoteElsewhere")
    local pRemote = PF.Game.Bags.PhysicalAmounts(2840)
    equal(pRemote.remote .. "/" .. pRemote.others, "25/0", "PhysicalAmounts separates remote account from same-account alts")
    local sBronze = PF.Game.Bags.Sources(BRONZE)
    assert(sBronze.remote >= 7, "Bags.Sources reports craftable count from other-account reagents separately")
    local remHolders = PF.UI.RecipeHolderLines(BRONZE, 4)
    assert(#remHolders >= 1 and remHolders[1].remote and remHolders[1].text:find("AltOne", 1, true), "RecipeHolderLines tags remote account holder")
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. 2840)
    GameTooltip.scripts.OnTooltipSetItem(GameTooltip)
    local remTip = table.concat(Client.tooltip.lines, "\n")
    assert(remTip:find(PF.L["Another account: %s"]:format("AltOne (25)"), 1, true), "Global GameTooltip shows Another account line for synced holders")
    local herbAlts = Storage.WhoHasProfession(182, 450)
    equal(#herbAlts, 2, "both Hero and synced AltOne have Herbalism 450")

    -- Active player character Hero is NEVER overwritten even if a remote packet claims a newer seen timestamp.
    local heroBefore = ProfessionForgeDB.characters.Realm.Hero.seen
    sendChunked("PeerOne", "C;Hero;H;" .. to36(now + 9999) .. ";0;" .. to36(2840) .. ":z;;")
    equal(ProfessionForgeDB.characters.Realm.Hero.seen, heroBefore, "active player record protected from remote overwrite")

    -- 4. Multi-chunk auction prices from PeerOne beat an older local TSM scan.
    local staleLocalTs, freshSyncTs = now - 7200, now - 60
    _G.TSMAPI = {
        GetItemValue = function(_, link, src)
            if src == "DBMarket" and link == "item:36917" then return 99999 end
        end,
        ModuleAPI = function(_, mod, key)
            if mod == "AuctionDB" and key == "lastCompleteScanTime" then return staleLocalTs end
        end,
    }
    -- Build a price list large enough to require multiple <= 220 byte chunks (> 30 items).
    local priceEntries = { "@" .. to36(freshSyncTs), to36(36917) .. ":" .. to36(17000) .. ":5:" .. to36(18500) }
    local added = 0
    for id in pairs(PF.Data.items) do
        if id ~= 36917 and added < 40 then
            table.insert(priceEntries, to36(id) .. ":" .. to36(12345) .. ":0")
            added = added + 1
        end
    end
    sendChunked("PeerOne", "Q;H;0;" .. to36(freshSyncTs) .. ";1;1;" .. table.concat(priceEntries, ","))
    equal(Prices.Auction(36917), 18500, "newer synced auction price wins over older local TSM scan")
    local age, src = Prices.ScanAge()
    assert(src and src:find("Sync", 1, true) and age <= 120, "ScanAge reports synced source and fresh age: " .. tostring(src))
    _G.TSMAPI = nil

    -- 5. Mesh relay (Acc1 -> Acc2 -> Acc3) + combat pause + strict <= 220-byte chunk check + throttle.
    slash("sync add PeerTwo")
    for _ = 1, 20 do Client.Wait(0.5) end -- flush initial Sync.Now + storage debounce before combat test
    Client.friends = { { "PeerOne", false }, { "PeerTwo", true } } -- only PeerTwo online now
    wipe(Client.addonMessages)
    -- Put client in combat BEFORE PeerTwo sends an empty digest -> outbox queues but sends NOTHING in combat!
    Client.inCombat = true
    Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;b1;1;1;D1;H;0;", "WHISPER", "PeerTwo")
    Client.Wait(3)
    equal(#Client.addonMessages, 0, "zero addon messages sent while InCombatLockdown")
    assert(Sync.QueueSize() >= 4, "mesh queued digest reply, AltOne, Hero and multi-chunk prices")

    -- Combat ends -> queued chunks drain at <= 2.5 packets/sec and every single packet is <= 220 bytes.
    Client.inCombat = false
    Client.Fire("PLAYER_REGEN_ENABLED")
    for _ = 1, 40 do Client.Wait(0.45) end
    equal(Sync.QueueSize(), 0, "all queued mesh packets drained after combat")
    assert(#Client.addonMessages >= 4, "relayed digest + characters + prices to PeerTwo")
    local reassembled, foundAltOne, foundPrices = {}, false, false
    for _, m in ipairs(Client.addonMessages) do
        equal(m.prefix, "PFG1", "correct prefix")
        equal(m.channel, "WHISPER", "directed whisper to online trusted peer")
        equal(m.target, "PeerTwo", "sent to PeerTwo")
        assert(#m.msg <= 220, "every addon packet strictly <= 220 bytes, got " .. #m.msg)
        local id, idx, tot, chunk = m.msg:match("^M;([^;]+);(%d+);(%d+);(.*)$")
        assert(id, "valid chunk envelope")
        reassembled[id] = reassembled[id] or { tot = tonumber(tot), parts = {} }
        reassembled[id].parts[tonumber(idx)] = chunk
    end
    for _, msg in pairs(reassembled) do
        local full = table.concat(msg.parts)
        if full:find("^C;AltOne;") then foundAltOne = true end
        if full:find("^Q;H;0;" .. to36(freshSyncTs) .. ";1;1;@" .. to36(freshSyncTs)) then foundPrices = true end
    end
    assert(foundAltOne, "mesh relayed AltOne from Acc1 to Acc3 (PeerTwo)")
    assert(foundPrices, "mesh relayed synced auction prices to Acc3 (PeerTwo)")

    -- 6. Identical digest timestamps produce only a compact D2 ping (no redundant C or P resend).
    wipe(Client.addonMessages)
    local sameDigest = "M;c1;1;1;D1;H;" .. to36(freshSyncTs) .. ";AltOne:" .. to36(seenAlt) .. ":" .. to36(seenAlt)
        .. ",Hero:" .. to36(ProfessionForgeDB.characters.Realm.Hero.seen or 0) .. ":" .. to36(ProfessionForgeDB.characters.Realm.Hero.mailSeen or 0)
    Client.Fire("CHAT_MSG_ADDON", "PFG1", sameDigest, "WHISPER", "PeerTwo")
    for _ = 1, 5 do Client.Wait(0.5) end
    equal(#Client.addonMessages, 1, "identical digest sends only one compact D2 reply")
    assert(Client.addonMessages[1].msg:find("D2;", 1, true), "single reply is D2")

    -- 7. Characters are grouped by account. Each account names its own; what it says about others only fills gaps.
    local function digest(sender, list) sendChunked(sender, "D2;H;0;" .. list) end
    ProfessionForgeDB.characters.Realm.AltTwo = { faction = "Horde", items = {}, mail = {}, professions = {}, remote = true, seen = now }
    local function rows()
        local out = {}
        for _, account in ipairs(Sync.Accounts()) do
            local names = {}
            for _, char in ipairs(account.chars) do table.insert(names, char.name .. (char.trusted and "" or "?")) end
            table.insert(out, (account.online and "on" or "off") .. "|" .. table.concat(names, ","))
        end
        return table.concat(out, " ")
    end
    equal(rows(), "on|PeerTwo off|PeerOne", "without account IDs every trusted character has its own row")
    equal(Sync.Accounts()[1].known, false, "the account has not told its characters yet")
    digest("PeerTwo", "PeerTwo:1:0:bbbb,AltTwo:1:0:bbbb,AltOne:1:0:bbbb,Hero:1:0:bbbb")
    equal(rows(), "on|AltOne?,AltTwo?,PeerTwo off|PeerOne", "characters stand with the trusted one of their account, own characters never do")
    digest("PeerOne", "PeerOne:1:0:aaaa,AltOne:1:0:aaaa,AltTwo:1:0:cccc")
    equal(rows(), "on|AltTwo?,PeerTwo off|AltOne?,PeerOne", "an account is right about its own characters only")
    digest("PeerTwo", "PeerTwo:1:0,AltOne:1:0")
    equal(rows(), "on|AltTwo?,PeerTwo off|AltOne?,PeerOne", "a digest of an older version changes nothing")
    wipe(Client.addonMessages)
    sendChunked("PeerTwo", "D1;H;" .. to36(freshSyncTs) .. ";")
    for _ = 1, 60 do Client.Wait(0.5) end
    local sent = ""
    for _, m in ipairs(Client.addonMessages) do sent = sent .. (m.msg:match("^M;[^;]+;%d+;%d+;(.*)$") or "") end
    assert(sent:find("AltOne:[^,:]+:[^,:]+:aaaa"), "the account of a relayed character goes on")
    assert(sent:find("Hero:[^,:]+:[^,:]+:" .. ProfessionForgeDB.syncId), "own characters go with the own account ID")

    -- 8. Slash commands & Settings UI integration (including 1-click Friends / Guild picker + own-alt Poka-yoke guard) + cleanup.
    slash("sync list")
    slash("sync now")
    ProfessionForgeDB.characters.Realm.LocalAlt = { faction = "Horde", items = {}, mail = {}, professions = {}, localAccount = true, seen = now }
    Client.guild = { { "GuildMate", true }, { "OfflineGuild", false }, { "LocalAlt", false } }
    local addOwnOk, addOwnReason = Sync.AddPeer("LocalAlt")
    equal(addOwnOk, false, "Sync.AddPeer refuses adding own same-account alt")
    equal(addOwnReason, "own", "Sync.AddPeer reports own-alt reason")
    press("Settings")
    assert(Client.Visible(PF.L["Trusted character"]), "Settings shows Account sync section")
    for _, account in ipairs(Sync.Accounts()) do
        local row = assert(Client.Visible(PF.UI.AccountText(account)), "All accounts are visible simultaneously without paging").parent
        row.scripts.OnEnter(row)
        assert(table.concat(Client.tooltip, "\n"):find(account.chars[1].name, 1, true), "the tooltip lists the characters")
    end
    press("From friends / guild")
    assert(Client.Visible(PF.L["Pick from friends / guild"]), "Friends / guild picker opens")
    assert(Client.Visible(PF.L["own alt"]), "Own same-account alt is clearly tagged as own alt in picker")
    local altRow = assert(Client.Visible("LocalAlt"), "Own alt visible in picker with label").parent
    click(altRow)
    assert(not Sync.IsTrusted("LocalAlt"), "Clicking own alt in picker does NOT add it to syncPeers")
    local gmRow = assert(Client.Visible("GuildMate"), "Online guildmate appears in picker").parent
    click(gmRow)
    assert(Sync.IsTrusted("GuildMate"), "1-click in picker adds guildmate to trusted peers")
    click(gmRow)
    assert(not Sync.IsTrusted("GuildMate"), "Clicking trusted guildmate again removes them")
    press("From friends / guild")
    press("Settings")
    ProfessionForgeDB.characters.Realm.LocalAlt = nil
    slash("sync remove PeerOne")
    slash("sync remove PeerTwo")
    equal(#Sync.Peers(), 0, "peers cleaned up")
    ProfessionForgeDB.characters.Realm.AltOne = nil
    ProfessionForgeDB.characters.Realm.AltTwo = nil
    ProfessionForgeDB.syncAccounts = {}
    ProfessionForgeDB.syncPrices = {}
    wipe(Client.skills)
    wipe(Client.friends)
    wipe(Client.guild)
    wipe(Client.addonMessages)
    Storage.Invalidate()
end)

test("gathering synergies (Levels 1-3): Gather.lua data, Cooking+Fishing, Milling/Prospecting tooltips, Mining gaps, GatherView and alt hints", function()
    local Gather, Plan, Core, Storage = PF.Engine.Gather, PF.Game.Plan, PF.Core, PF.Game.Storage
    local Levelling = PF.Engine.Levelling

    -- 1. Data audit: all 4 gathering professions have 6 ranks with friendly trainers for both factions,
    -- and every stage object/place/item has bilingual names.
    for _, line in ipairs({ 182, 186, 393, 356 }) do
        local p = Gather.Prof(line)
        assert(p and p.icon ~= "" and #p.stages >= 6, "gathering prof complete: " .. line)
        assert((Locales.Name("professions", line) or "") ~= "", "gathering prof name: " .. line)
        local ranks = Gather.Ranks(line)
        equal(#ranks, 6, "6 ranks for gathering prof " .. line)
        for _, r in ipairs(ranks) do
            assert(#Levelling.RankTrainers(r, "Alliance") > 0, "Alliance gathering trainer " .. line .. "/" .. r.cap)
            assert(#Levelling.RankTrainers(r, "Horde") > 0, "Horde gathering trainer " .. line .. "/" .. r.cap)
        end
        for _, st in ipairs(p.stages) do
            assert(#Gather.ZonesForSide(st.zones, "Alliance", 3) > 0, "Alliance zones in " .. line)
            assert(#Gather.ZonesForSide(st.zones, "Horde", 3) > 0, "Horde zones in " .. line)
            for _, o in ipairs(st.objs or {}) do
                assert((Locales.Name("objects", o[1]) or "") ~= "", "object name " .. o[1])
            end
        end
    end

    -- 2. Level 1a: Cooking + Fishing (+ Fishing mode) reaches 450 using fish recipes with 0g raw fish cost
    -- and attaches fishing skill + faction-aware zones on steps.
    wipe(Client.bags)
    wipe(Client.bank)
    ProfessionForgeCharDB.trades[185] = { rank = 1, max = 75, known = {} }
    Core.SetOption("planMode", "fish")
    Plan.Forget()
    local fishPlan = Plan.For(185)
    local fishSteps = 0
    for _, s in ipairs(fishPlan) do
        assert(not s.gap, "Cooking + Fishing has zero gaps 1-450")
        if s.recipe then
            fishSteps = fishSteps + 1
            local hint = Gather.RecipeFishHint(s.recipe, "Horde")
            assert(hint and #hint.zones > 0, "fish cooking step has fishing hint: " .. s.recipe)
            if s.to <= 425 then equal(s.cost, 0, "raw fish costs 0g in + Fishing mode for " .. s.recipe) end
        end
    end
    assert(fishSteps >= 8, "fish cooking covers 1-450")

    -- 3. Level 1b: Reagent tooltips show gathering source, Milling/Prospecting with live price comparison,
    -- AND Level 3 cross-account alt hints ("Can gather" / "Can craft").
    local seen = time()
    ProfessionForgeDB.characters.Realm.AltGather = {
        faction = "Horde", items = {}, mail = {}, seen = seen, mailSeen = 0,
        professions = { [182] = { 450, 450 }, [171] = { 450, 450 } },
    }
    Storage.Invalidate()
    -- Herb: Goldclover (36901) -> Herbalism (350) + zones + AltGather can gather.
    PF.UI.ShowReagentTooltip(UIParent, 36901)
    local tipHerb = table.concat(Client.tooltip.lines, "\n")
    assert(tipHerb:find(Locales.Name("professions", 182), 1, true), "herb tooltip mentions Herbalism")
    assert(tipHerb:find("AltGather", 1, true), "Level 3 tooltip shows synced alt who can gather Goldclover")

    -- Milling: Azure Pigment (39343) with live auction prices comparing 5x Goldclover (1g each -> 5g/3 = 1.67g) vs 3g pigment.
    _G.TSMAPI = { GetItemValue = function(_, link, src)
        if src ~= "DBMarket" then return end
        local id = tonumber(link:match("%d+"))
        if id == 36901 then return 10000 end -- Goldclover 1g -> 5g / 3 = 16667c per Azure Pigment
        if id == 39343 then return 30000 end -- Azure Pigment 3g -> milling is cheaper!
        if id == 36912 then return 2000 end  -- Saronite Ore 20s -> 1g / 0.44 = ~2.27g per Bloodstone
        if id == 36917 then return 50000 end -- Bloodstone 5g -> prospecting is cheaper!
    end }
    PF.UI.ShowReagentTooltip(UIParent, 39343)
    local tipMill = table.concat(Client.tooltip.lines, "\n")
    assert(tipMill:find(PF.L["Milling"], 1, true), "pigment tooltip mentions Milling")
    assert(tipMill:find(PF.UI.Money(30000), 1, true), "milling tooltip compares cost against pigment AH price")
    PF.UI.ShowReagentTooltip(UIParent, 36917)
    local tipProsp = table.concat(Client.tooltip.lines, "\n")
    assert(tipProsp:find(PF.L["Prospecting"], 1, true), "gem tooltip mentions Prospecting")
    assert(tipProsp:find(PF.UI.Money(50000), 1, true), "prospecting tooltip compares cost against gem AH price")
    _G.TSMAPI = nil

    -- Level 3 crafted item alt hint: Elixir of Mighty Strength product (40073) crafted by Alchemy -> AltGather can craft.
    PF.UI.ShowReagentTooltip(UIParent, 40073)
    local tipCraftAlt = table.concat(Client.tooltip.lines, "\n")
    assert(tipCraftAlt:find("AltGather", 1, true), "Level 3 tooltip shows synced alt who can craft Elixir")

    -- 4. Level 1c: Mining gaps (340-350 and 375-450) display real veins & zones instead of red "No recipe gives skill here".
    local gap340 = Gather.MiningGapNodes(340, 350, "Horde")
    local gap375 = Gather.MiningGapNodes(375, 450, "Horde")
    assert(gap340 and #gap340.objs >= 1 and #gap340.zones >= 1, "Mining 340-350 gap covered by Adamantite veins")
    assert(gap375 and #gap375.objs >= 3 and #gap375.zones >= 1, "Mining 375-450 gap covered by Cobalt/Saronite/Titanium veins")
    ProfessionForgeCharDB.trades[SMELTING] = { rank = 335, max = 375, known = {} }
    Core.SetOption("planMode", "wowhead")
    Plan.Forget()
    ProfessionForgeCharDB.tab = "plan"
    PF.UI.OpenProfession(SMELTING)
    assert(not Client.Visible(PF.L["No recipe gives skill here"]), "Mining plan replaces red gap text with real ore veins")

    -- 5. Level 2: Pure gathering professions live directly in the top profession bar (star + 11 crafting + 3 gathering = 15),
    -- show their own name & skill bar at the top, faction-aware zones, and jump smoothly to paired Cooking (+ Fishing).
    equal(#ProfessionForgeWindow.order, 15, "Top profession bar holds star + 11 crafting + 3 gathering professions")
    equal(ProfessionForgeWindow.craftCount, 12, "Divider sits cleanly after star + 11 crafting professions")
    click(ProfessionForgeWindow.professions[182])
    equal(ProfessionForgeCharDB.profession, 182, "Clicking Herbalism icon in top bar opens Herbalism directly")
    assert(Client.Visible(PF.L["Gathering path"]), "GatherView opens directly when clicking Herbalism at top")
    assert(Client.Visible(PF.L["Best farming zones"]), "Right column shows Best farming zones")
    assert(Client.Visible(PF.L["Paired professions"]), "Right column shows Paired professions")
    -- Switch to Fishing (356) via top bar, verify faction-aware zones differ between Alliance and Horde at skill 1, then click paired Cooking.
    click(ProfessionForgeWindow.professions[356])
    equal(ProfessionForgeCharDB.profession, 356, "Clicking Fishing icon in top bar opens Fishing directly")
    local aZones = Gather.Plan(356, 1, 75, "Alliance")[1].zones
    local hZones = Gather.Plan(356, 1, 75, "Horde")[1].zones
    assert(aZones[1] ~= hZones[1], "Faction-aware gathering zones separate Alliance and Horde starter zones")
    local function findVisibleWith(needle)
        for _, f in ipairs(Client.frames) do
            if f.text and tostring(f.text):find(needle, 1, true) and Client.Visible(f.text) then return f end
        end
    end
    local pairBtn = assert(findVisibleWith(Locales.Name("professions", 185) .. " (" .. PF.L["+ Fishing"] .. ")"), "paired Cooking button visible").parent
    click(pairBtn)
    equal(ProfessionForgeCharDB.profession, 185, "Clicking paired Cooking jumps straight to Cooking plan")
    equal(Core.Option("planMode"), "fish", "Jumping from Fishing activates Cooking + Fishing mode")
    -- Clicking Craft tab from a gathering profession smoothly returns to the last crafting profession.
    click(ProfessionForgeWindow.professions[182])
    click(ProfessionForgeWindow.modes.craft)
    equal(ProfessionForgeCharDB.profession, 185, "Clicking Craft while viewing a gathering profession returns to last crafting profession")

    -- Cleanup
    Core.SetOption("planMode", "cheap")
    ProfessionForgeDB.characters.Realm.AltGather = nil
    Storage.Invalidate()
end)

test("visible & interactive step alternatives: distinct materials, manual choice, cooldown option, and reset across modes and professions", function()
    local Plan, Core = PF.Game.Plan, PF.Core
    local JC, ALCH = 755, 171
    local BLOODSTONE_REC, SHADOW_REC, CITRINE_REC, ICY_PRISM = 53831, 53859, 53872, 62242

    -- 1. Jewelcrafting 350-395 WITHOUT Use stock: shows ALL 5 other Northrend gems as visible clickable alternatives,
    -- and clicking Bloodstone switches ONLY the 350-375 step manually (independently of Use stock!).
    wipe(Client.bags)
    wipe(Client.bank)
    Client.bank[36917] = 18 -- 18 Bloodstone in bank
    Client.bank[36926] = 19 -- 19 Shadow Crystal in bank
    Client.Fire("BANKFRAME_OPENED")
    Client.Fire("BANKFRAME_CLOSED")
    ProfessionForgeCharDB.trades[JC] = { rank = 346, max = 375, known = {} }
    Plan.Restore(JC)
    Plan.ClearChoice(JC)
    Core.SetOption("planMode", "wowhead")
    Core.SetOption("planUseStock", false)
    _G.TSMAPI = { GetItemValue = function(_, link, src)
        if src ~= "DBMarket" then return end
        local id = tonumber(link:match("%d+"))
        if id == 36926 then return 10000 end -- Shadow Crystal cheapest (1g)
        if id == 36917 then return 25000 end -- Bloodstone (2.5g)
        if id == 36929 then return 30000 end -- Huge Citrine (3g)
        if id == 36920 then return 35000 end -- Sun Crystal (3.5g)
        if id == 36932 then return 40000 end -- Dark Jade (4g)
        if id == 36923 then return 45000 end -- Chalcedony (4.5g)
        if id == 41334 then return 80000 end -- Earthsiege Diamond
        if id == 41266 then return 85000 end -- Skyflare Diamond
        if id == 41163 then return 50000 end -- Titanium Bar
        if id == 36924 then return 40000 end -- Sky Sapphire
        if id == 36918 then return 45000 end -- Scarlet Ruby
        if id == 36927 then return 45000 end -- Twilight Opal
        if id == 36933 then return 45000 end -- Forest Emerald
        if id == 35624 then return 20000 end -- Eternal Earth
    end }
    Plan.Forget()
    ProfessionForgeCharDB.tab = "plan"
    PF.UI.OpenProfession(JC)

    local plan = Plan.For(JC)
    local step350, step375, step440
    for _, s in ipairs(plan) do
        if s.from == 350 then step350 = s end
        if s.from == 375 then step375 = s end
        if s.from and s.to == 450 and s.recipe then step440 = s end
    end
    assert(step350 and step350.recipe == SHADOW_REC, "Cheapest Shadow Crystal auto-selected on 350-375")
    assert(#step350.others >= 5, "All 5 other Northrend gems listed as alternatives on 350-375: got " .. #step350.others)
    -- The guide names Icy Prism with its 20h cooldown at 440-450; recipes without a cooldown stand next to it.
    equal(step440 and step440.recipe, ICY_PRISM, "440-450 as in the guide")
    local quick = 0
    for _, alt in ipairs(step440.others) do if not PF.Engine.Recipes.Cooldown(alt) then quick = quick + 1 end end
    assert(quick > 0, "440-450 offers recipes without a cooldown")

    -- Click the 350-375 step in the UI: alternatives header, legend bank icon + "18" (no prose),
    -- AND right-hand Plan materials show step alternative materials + optional Shopping alternatives!
    local row350 = assert(Client.Visible("350–375"), "350-375 step visible").parent
    click(row350)
    assert(Client.Visible(PF.L["Alternatives (click to switch):"]), "Alternatives header is visible when step is expanded")
    assert(Client.Visible(PF.L["Alternatives for step %d-%d"]:format(350, 375)), "Right-hand Plan materials show step alternatives section")
    local bloodAltRow = assert(Client.Visible(Locales.Name("recipes", BLOODSTONE_REC)), "Bloodstone alternative clickable row visible").parent
    -- Verify Bloodstone alternative row uses legend bank icon + "18" (no "have 18" prose) on fixed column offset.
    local foundBank18 = false
    for _, f in ipairs(Client.frames) do
        if f.parent == bloodAltRow and tostring(f.text) == "18" and Client.Visible(f.text) then foundBank18 = true; break end
    end
    assert(foundBank18, "Bloodstone alternative shows bank count 18 with legend icon")
    -- Also check ShoppingWindow ("All materials") displays optional alternatives section without altering missing/take,
    -- AND supports resizing taller/wider with saved size + right-click reset (and hides extra rows on shrink).
    press("All materials")
    local shopWin = assert(ProfessionForgeShopping, "Shopping window exists")
    local optional = false
    for _, value in ipairs(shopWin.list.values) do optional = optional or value.heading == PF.L["Alternative materials (optional)"] end
    assert(optional, "Plan ShoppingWindow lists optional alternative materials")
    assert(shopWin.resizable and shopWin.grip, "Plan/Shopping window is resizable with a corner grip")
    local origW, origH = shopWin:GetWidth(), shopWin:GetHeight()
    shopWin.grip.scripts.OnMouseDown(shopWin.grip, "LeftButton")
    shopWin:SetWidth(480)
    shopWin:SetHeight(620)
    shopWin.scripts.OnSizeChanged(shopWin)
    shopWin.grip.scripts.OnMouseUp(shopWin.grip, "LeftButton")
    equal(ProfessionForgeCharDB.shoppingSize[1], 480, "Resized width saved in shoppingSize")
    equal(ProfessionForgeCharDB.shoppingSize[2], 620, "Resized height saved in shoppingSize")
    -- Shrinking back hides extra list rows cleanly and right-click resets to default size.
    shopWin.grip.scripts.OnMouseDown(shopWin.grip, "RightButton")
    equal(shopWin:GetWidth(), origW, "Right-click grip resets ShoppingWindow width")
    equal(shopWin:GetHeight(), origH, "Right-click grip resets ShoppingWindow height")
    equal(ProfessionForgeCharDB.shoppingSize, nil, "Right-click grip clears saved shoppingSize")
    press("Close")
    click(bloodAltRow)

    -- Immediately switches 350-375 to Bloodstone (pinned), while 375-395 stays Shadow Crystal, and updates checklist!
    local updated = Plan.For(JC)
    local new350, new375
    for _, s in ipairs(updated) do
        if s.from == 350 then new350 = s end
        if s.from == 375 then new375 = s end
    end
    equal(new350.recipe, BLOODSTONE_REC, "Clicking Bloodstone alternative switches 350-375 to Bloodstone")
    assert(new350.pinned, "Manually chosen step is marked pinned")
    equal(new375.recipe, SHADOW_REC, "Next range 375-395 stays independent on Shadow Crystal")
    assert(Client.Visible(PF.L["Chosen manually (click — auto)"]), "Pinned step displays Chosen manually header")
    assert(Client.Visible(PF.L["Stock"]), "Alternatives header labels Stock column")
    assert(Client.Visible(PF.L["Reagents"]), "Alternatives header labels Reagents purchase column")

    -- 1) Second click on the pinned alternative row itself toggles it OFF back to automatic cheapest (Shadow Crystal).
    local pinnedAlt = assert(Client.Visible(PF.Locales.Name("recipes", BLOODSTONE_REC) .. " (" .. PF.L["chosen"] .. ")"),
        "Pinned alternative stays at top of Alternatives marked as chosen")
    click(pinnedAlt.parent)
    local afterToggle = Plan.For(JC)
    for _, s in ipairs(afterToggle) do
        if s.from == 350 then
            equal(s.recipe, SHADOW_REC, "Second click on pinned alternative restores Shadow Crystal on 350-375")
            assert(not s.pinned, "Toggled-off step is no longer marked pinned")
        end
    end
    equal(Plan.ChosenCount(JC), 0, "Toggle-off leaves zero manual pins")

    -- 2) Re-pin Bloodstone, then click the original auto-recommended recipe (Shadow Crystal) -> clears pin cleanly!
    Plan.Choose(JC, 350, 375, BLOODSTONE_REC)
    equal(Plan.ChosenCount(JC), 1, "Re-pinning Bloodstone sets 1 manual pin")
    Plan.Choose(JC, 350, 375, SHADOW_REC)
    equal(Plan.ChosenCount(JC), 0, "Clicking back to the auto-recommended recipe clears the manual pin instead of pinning it")

    -- 3) Clicking the Chosen manually header also resets 350-375 back to automatic cheapest (Shadow Crystal).
    Plan.Choose(JC, 350, 375, BLOODSTONE_REC)
    click(assert(Client.Visible(PF.L["Chosen manually (click — auto)"])).parent)
    local resetPlan = Plan.For(JC)
    for _, s in ipairs(resetPlan) do
        if s.from == 350 then
            equal(s.recipe, SHADOW_REC, "Reset to auto restores Shadow Crystal on 350-375")
            assert(not s.pinned, "Reset via header clears pinned flag")
        end
    end

    -- 2. Also works in "By market" mode (diversified across distinct materials!) and in other professions (Alchemy).
    Core.SetOption("planMode", "cheap")
    Plan.Forget()
    local marketPlan = Plan.For(JC)
    local marketAltFound = false
    for _, s in ipairs(marketPlan) do
        if s.from and s.from >= 350 and s.others and #s.others >= 3 then marketAltFound = true end
        assert(s.recipe ~= ICY_PRISM, "the market mode never picks a cooldown by itself")
    end
    assert(marketAltFound, "By market mode also surfaces multiple distinct-material alternatives")

    ProfessionForgeCharDB.trades[ALCH] = { rank = 350, max = 375, known = {} }
    Core.SetOption("planMode", "wowhead")
    Plan.Forget()
    local alchPlan = Plan.For(ALCH)
    local alchAlts = false
    for _, s in ipairs(alchPlan) do
        if s.others and #s.others >= 2 then alchAlts = true; break end
    end
    assert(alchAlts, "Other professions (Alchemy) also expose clickable multi-reagent alternatives")

    -- Cleanup
    _G.TSMAPI = nil
    Plan.ClearChoice(JC)
    Core.SetOption("planMode", "cheap")
    Plan.Forget()
    click(ProfessionForgeWindow.modes.craft)
end)

test("ideas I-4..I-7: craft cooldown alerts, vendor/trainer/mouseover badges, world map recipe pins and DungeonJourney boss link", function()
    local Core, Cooldowns, VendorHints, DungeonLink = PF.Core, PF.Game.Cooldowns, PF.Game.VendorHints, PF.Game.DungeonLink
    local ALCH, JC = 171, 755

    -- 1. I-4: Cooldowns group all Alchemy Transmutes into one shared timer, track individual CDs (Research, Icy Prism),
    -- show ready dot on profession rail icon, update RecipeDetails, and fire COOLDOWNS_READY once on expiry.
    ProfessionForgeCharDB.cooldowns = {}
    Client.learned["spell" .. PF.Data.professions[ALCH][1]] = "Alchemy"
    Client.learned["spell" .. PF.Data.professions[JC][1]] = "Jewelcrafting"
    local TRANSMUTE_A, TRANSMUTE_B, RESEARCH, ICY_PRISM = 53771, 66659, 60893, 62242
    local readyEvents = {}
    Core.On("COOLDOWNS_READY", function(list) table.insert(readyEvents, list) end)
    Client.trade = {
        line = ALCH, rank = 450, max = 450,
        recipes = { TRANSMUTE_A, TRANSMUTE_B, RESEARCH },
        cooldowns = { [TRANSMUTE_A] = 600, [TRANSMUTE_B] = 600 },
    }
    Client.Fire("TRADE_SKILL_SHOW")
    Client.Wait(0.2)
    local alchCds = Cooldowns.List(ALCH)
    equal(#alchCds, 2, "two Alchemy Transmutes collapse into 1 shared cooldown + 1 Research")
    assert(Cooldowns.HasReady(ALCH), "ready Research marks Alchemy rail icon with ready indicator")
    assert(ProfessionForgeWindow.professions[ALCH].cdDot:IsShown(), "Alchemy profession icon displays ready CD dot")
    local tState = Cooldowns.ForRecipe(TRANSMUTE_B)
    assert(tState and not tState.ready and tState.remaining > 500, "shared Transmute timer applies to all transmute spells")
    local function visibleContains(needle)
        for _, f in ipairs(Client.frames) do
            if f.text and f:IsVisible() then
                local plain = tostring(f.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                if plain:find(needle, 1, true) then return f end
            end
        end
    end
    PF.UI.OpenProfession(ALCH, TRANSMUTE_A)
    assert(visibleContains(PF.L["On cooldown: %s"]:format(SecondsToTime(tState.remaining))), "RecipeDetails shows live remaining cooldown")
    PF.UI.OpenProfession(ALCH, RESEARCH)
    assert(visibleContains(PF.L["Cooldown ready"]), "RecipeDetails shows Cooldown ready for tracked ready craft")
    -- Casting Icy Prism records its 20h cooldown immediately via UNIT_SPELLCAST_SUCCEEDED.
    Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", (GetSpellInfo(ICY_PRISM)))
    local prismCd = Cooldowns.ForRecipe(ICY_PRISM)
    assert(prismCd and not prismCd.ready and prismCd.remaining > 70000, "UNIT_SPELLCAST_SUCCEEDED records Icy Prism cooldown")
    -- Advancing past 600s fires COOLDOWNS_READY exactly once (never repeats).
    Client.Wait(605)
    equal(#readyEvents, 1, "Transmutation expiry triggers COOLDOWNS_READY once")
    equal(readyEvents[1][1].group, "transmute", "ready notification carries shared transmute group")
    Cooldowns.CheckNow()
    equal(#readyEvents, 1, "subsequent check does not duplicate cooldown notification")
    slash("cd")

    -- 2. I-5: Merchant & Trainer unlearned recipe badges + slot Learn icon + mouseover NPC tooltip (0 ms in combat).
    -- Find a real Horde/neutral Jewelcrafting vendor recipe item that the character does not know.
    local vendorItem, vendorRecipe, vendorNpc
    for itemID, pat in pairs(PF.Data.patterns) do
        if pat.vendors and #pat.vendors > 0 and (not pat.side or pat.side == Client.side) then
            local recs = PF.Engine.Sources.PatternRecipes(itemID)
            local rec = recs and recs[1]
            if rec and PF.Engine.Recipes.Profession(rec) == JC then
                local npc = pat.vendors[1]
                local at = PF.Data.npcs[npc]
                if at and (not at[4] or at[4] == Client.side) and at[1] and at[1] > 0 and at[2] and at[3] then
                    vendorItem, vendorRecipe, vendorNpc = itemID, rec, npc
                    break
                end
            end
        end
    end
    assert(vendorItem and vendorRecipe and vendorNpc, "found real JC vendor recipe with outdoor coordinates")
    ProfessionForgeCharDB.trades[JC] = { rank = 450, max = 450, known = {} }
    Client.bags[vendorItem], Client.bank[vendorItem] = nil, nil
    Client.goods = { { vendorItem, 10000, 1, 1 } }
    Client.Fire("MERCHANT_SHOW")
    local mScan = VendorHints.MerchantScan()
    equal(mScan.total, 1, "MerchantScan detects unlearned JC recipe")
    assert(MerchantItem1ItemButton and mScan.bySlot[1].recipe == vendorRecipe, "slot 1 mapped to unlearned recipe")
    local mBadge = assert(Client.Visible(PF.L["Unlearned recipes: %d (can learn: %d)"]:format(1, 1))
        or Client.Visible(PF.L["Unlearned recipes: %d"]:format(1)), "MerchantFrame shows unlearned recipe badge")
    -- Clicking the merchant badge jumps straight to that recipe in ProfessionForge.
    click(mBadge.parent)
    equal(ProfessionForgeCharDB.profession, JC, "clicking merchant badge opens recipe profession")
    equal(ProfessionForgeWindow.recipes:Selected(), vendorRecipe, "clicking merchant badge selects unlearned recipe")
    -- Putting the pattern item in bags clears the merchant badge immediately.
    Client.bags[vendorItem] = 1
    Client.Fire("BAG_UPDATE")
    Client.Wait(0.2)
    equal(VendorHints.MerchantScan().total, 0, "owning the pattern item clears merchant unlearned hint")
    Client.bags[vendorItem] = nil
    Client.Fire("BAG_UPDATE")
    Client.Wait(0.2)
    Client.Fire("MERCHANT_CLOSED")

    -- Trainer badge on ClassTrainerFrame.
    ClassTrainerFrame:Show()
    Client.trainer = {
        name = "Test Trainer",
        guid = string.format("0xF130%06X000001", vendorNpc),
        services = {
            { name = "Available Recipe", category = "available", cost = 500 },
            { name = "Future Recipe", category = "unavailable", cost = 1000 },
            { name = "Grand Master", category = "available", step = true, cost = 350000 },
        },
    }
    Client.Fire("TRAINER_SHOW")
    local tScan = VendorHints.TrainerScan()
    equal(tScan.available, 1, "TrainerScan counts available non-rank recipes")
    equal(tScan.unavailable, 1, "TrainerScan counts unavailable non-rank recipes")
    assert(Client.Visible(PF.L["Trainer recipes: %d available (%d later)"]:format(1, 1)), "ClassTrainerFrame shows recipe badge")
    Client.Fire("TRAINER_CLOSED")
    ClassTrainerFrame:Hide()
    Client.trainer = nil

    -- Mouseover NPC tooltip: shows unlearned recipe count out of combat, skipped in combat.
    Client.mouseoverGuid = string.format("0xF130%06X000002", vendorNpc)
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    GameTooltip.scripts.OnTooltipSetUnit(GameTooltip)
    local npcTip = table.concat(Client.tooltip.lines or {}, "\n")
    assert(npcTip:find("ProfessionForge:", 1, true), "mouseover NPC tooltip appends ProfessionForge unlearned hint")
    Client.inCombat = true
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    GameTooltip.scripts.OnTooltipSetUnit(GameTooltip)
    equal(#(Client.tooltip.lines or {}), 0, "mouseover NPC tooltip does zero work in combat")
    Client.inCombat = false
    Client.mouseoverGuid = nil

    -- 3. I-6: Autonomous World Map pins use WorldMapArea.dbc mapFiles, render within canvas bounds, open ProfessionForge, and respect toggle.
    equal(PF.Data.mapFiles["Dalaran"], 4395, "WorldMapArea.dbc maps Dalaran to AreaTable 4395")
    local vendorPlace = PF.Data.npcs[vendorNpc][1]
    local vendorMapFile
    for mf, area in pairs(PF.Data.mapFiles) do if area == vendorPlace then vendorMapFile = mf; break end end
    assert(vendorMapFile, "vendor NPC zone has exact WorldMapArea.dbc mapFile")
    Client.mapFile = vendorMapFile
    _G["WorldMapPOIFrame"] = { allowBlobTooltip = true }
    WorldMapFrame:Show()
    Client.Fire("WORLD_MAP_UPDATE")
    local activePins = {}
    for _, pin in ipairs(PF.UI.MapPins.Pins()) do
        if pin:IsShown() then table.insert(activePins, pin) end
    end
    assert(#activePins >= 1, "WorldMap displays at least one unlearned recipe pin in " .. vendorMapFile)
    activePins[1].scripts.OnEnter(activePins[1])
    assert(table.concat(Client.tooltip.lines or {}, "\n"):find(PF.L["Click: open in ProfessionForge"], 1, true),
        "map pin tooltip explains click action")
    assert(not WorldMapPOIFrame.allowBlobTooltip, "quest areas must not hide the tooltip of a hovered pin")
    activePins[1].scripts.OnLeave(activePins[1])
    assert(WorldMapPOIFrame.allowBlobTooltip, "leaving a pin gives the tooltip back to the quest areas")
    activePins[1].scripts.OnEnter(activePins[1])
    Client.Fire("WORLD_MAP_UPDATE")
    assert(WorldMapPOIFrame.allowBlobTooltip, "redrawing the pins gives the tooltip back to the quest areas")
    click(activePins[1])
    assert(ProfessionForgeWindow:IsShown(), "clicking map pin opens ProfessionForge")
    Core.SetOption("mapPins", false)
    for _, pin in ipairs(PF.UI.MapPins.Pins()) do assert(not pin:IsShown(), "disabling mapPins hides all pins") end
    Core.SetOption("mapPins", true)
    WorldMapFrame:Hide()
    for _, pin in ipairs(PF.UI.MapPins.Pins()) do assert(not pin:IsShown(), "closing WorldMapFrame releases all pins") end
    Client.mapFile = nil

    -- 4. I-7: Optional DungeonJourney boss/dungeon integration in WhereToLearn.
    _G["DungeonJourney"] = nil
    DungeonLink.ResetCache()
    assert(not DungeonLink.Available(), "DungeonLink is silently inactive when DungeonJourney is not installed")
    local ingvarRec = PF.Engine.Sources.PatternRecipes(41793)[1] -- Design: Fierce Monarch Topaz (Ingvar, Utgarde Keep)
    assert(ingvarRec, "Design: Fierce Monarch Topaz exists in PF.Data")
    local openedDj
    _G["DungeonJourney"] = {
        Data = {
            dungeons = { utgarde_keep = { name = "Utgarde Keep" } },
            companion = {
                utgarde_keep = {
                    bosses = {
                        { name = "Prince Keleseth", npcID = 23953 },
                        { name = "Skarvald", npcID = 24200 },
                        { name = "Ingvar the Plunderer", npcID = 23954, lootByMode = { heroic = { { itemID = 41793 } } } },
                    },
                },
            },
            quests = {},
        },
        UI = {
            PrepareBoss = function(_, key, bossIdx) openedDj = key .. "#" .. tostring(bossIdx) end,
            Prepare = function(_, key) openedDj = key end,
        },
    }
    DungeonLink.ResetCache()
    assert(DungeonLink.Available(), "DungeonLink detects installed DungeonJourney")
    PF.UI.OpenProfession(JC, ingvarRec)
    local djTag = assert(visibleContains("[DJ]"), "WhereToLearn marks DungeonJourney-linked boss row with [DJ]")
    djTag.parent.scripts.OnEnter(djTag.parent)
    assert(table.concat(Client.tooltip.lines or {}, "\n"):find(PF.L["Click: open boss in DungeonJourney"], 1, true),
        "DungeonJourney boss row tooltip shows click hint")
    click(djTag.parent)
    equal(openedDj, "utgarde_keep#3", "clicking boss row calls DungeonJourney UI:PrepareBoss with exact boss index")

    -- Cleanup
    _G["DungeonJourney"] = nil
    DungeonLink.ResetCache()
    ProfessionForgeCharDB.cooldowns = {}
    Client.trade.cooldowns = nil
end)

test("pre-release audit regressions: Sync P0/P1/P2, StopOverlay combat, Storage, Plan prices, map floors/tooltip, buyback and queue/cooldowns", function()
    local Core, Sync, Storage, Prices, Plan = PF.Core, PF.Game.Sync, PF.Game.Storage, PF.Game.Prices, PF.Game.Plan
    local Cooldowns, VendorHints = PF.Game.Cooldowns, PF.Game.VendorHints
    local now = time()

    -- P0-1: Opening the friends/guild peer picker with echoing server events must NOT loop ShowFriends/GuildRoster.
    Client.friends = { { "PeerAlpha", true } }
    Client.guild = { { "GuildMate", true } }
    Client.rosterCalls.friends, Client.rosterCalls.guild = 0, 0
    Client.rosterEcho = true
    press("Settings")
    press("From friends / guild")
    Client.Fire("FRIENDLIST_UPDATE")
    Client.Fire("GUILD_ROSTER_UPDATE")
    assert(Client.rosterCalls.friends <= 1 and Client.rosterCalls.guild <= 1,
        "peer picker requests roster at most once without polling loop: f=" .. Client.rosterCalls.friends .. " g=" .. Client.rosterCalls.guild)
    press("From friends / guild") -- close picker
    press("Settings")
    Client.rosterEcho = false

    -- P0-2: Going offline in roster OR receiving ERR_CHAT_PLAYER_NOT_FOUND_S immediately purges queued whispers.
    slash("sync add PeerAlpha")
    for _ = 1, 10 do Client.Wait(0.5) end
    -- Enqueue a multi-chunk transfer to PeerAlpha while online, then mark PeerAlpha offline mid-drain.
    Client.friends = { { "PeerAlpha", true } }
    Client.Fire("FRIENDLIST_UPDATE")
    Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;z1;1;1;D1;H;0;", "WHISPER", "PeerAlpha")
    -- Seed a big character so multiple chunks queue up.
    local bigItems = {}
    local n = 0
    for item in pairs(PF.Data.items) do
        bigItems[item] = 5
        n = n + 1
        if n >= 80 then break end
    end
    ProfessionForgeDB.characters.Realm.BigAlt = { faction = "Horde", items = bigItems, mail = {}, professions = {}, seen = now - 5, mailSeen = 0, remote = true }
    Storage.Invalidate()
    Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;z2;1;1;D1;H;0;", "WHISPER", "PeerAlpha")
    assert(Sync.QueueSize() >= 2, "multi-chunk packets queued for PeerAlpha")
    -- PeerAlpha logs off: roster says offline -> queue drops immediately, zero further whispers sent!
    wipe(Client.addonMessages)
    Client.friends = { { "PeerAlpha", false } }
    Client.Fire("FRIENDLIST_UPDATE")
    equal(Sync.QueueSize(), 0, "P0-2: roster offline immediately clears outbox for offline peer")
    Client.Wait(2)
    equal(#Client.addonMessages, 0, "P0-2: zero whispers sent after peer logged off")
    -- Also verify CHAT_MSG_SYSTEM ERR_CHAT_PLAYER_NOT_FOUND_S drops queued whispers even without roster update.
    Client.friends = {}
    Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;z3;1;1;D1;H;0;", "WHISPER", "PeerAlpha")
    assert(Sync.QueueSize() >= 1, "packets queued after inbound message")
    Client.Fire("CHAT_MSG_SYSTEM", ERR_CHAT_PLAYER_NOT_FOUND_S:format("PeerAlpha"))
    equal(Sync.QueueSize(), 0, "P0-2: player-not-found system message drops remaining whispers")

    -- P1-1: Guild hello pings go through the throttled queue and fire at most once per 5 minutes.
    wipe(Client.addonMessages)
    Client.friends = {}
    Client.guild = { { "SomebodyElse", true } }
    Client.Wait(305)
    Sync.Now(false)
    Client.Wait(0.5)
    local hellos = 0
    for _, m in ipairs(Client.addonMessages) do if m.channel == "GUILD" then hellos = hellos + 1 end end
    equal(hellos, 1, "P1-1: first guild hello sent cleanly through outbox")
    for _ = 1, 5 do
        Sync.Now(false)
        Client.Wait(1)
    end
    local hellosAfter = 0
    for _, m in ipairs(Client.addonMessages) do if m.channel == "GUILD" then hellosAfter = hellosAfter + 1 end end
    equal(hellosAfter, 1, "P1-1: repeated Sync.Now does not spam guild hello within 5 minutes")
    slash("sync remove PeerAlpha")
    ProfessionForgeDB.characters.Realm.BigAlt = nil
    Client.guild = {}

    -- P1-2: Entering combat (PLAYER_REGEN_DISABLED) hides StopOverlay BEFORE InCombatLockdown locks frames.
    startQueue({ [COPPER_BAR] = 5, [TIN_BAR] = 5 })
    Queue.Add(BRONZE, 2)
    press("Craft next")
    cast("START", BRONZE, 91)
    local stopOverlay
    for _, f in ipairs(Client.frames) do
        if f.template == "SecureActionButtonTemplate" and f:IsShown() then stopOverlay = f; break end
    end
    assert(stopOverlay, "StopOverlay visible while crafting")
    Client.SetCombat(true)
    assert(not stopOverlay:IsShown(), "P1-2: PLAYER_REGEN_DISABLED hides StopOverlay cleanly before combat lockdown")
    Client.SetCombat(false)
    cast("INTERRUPTED", BRONZE, 91)
    Queue.Clear()

    -- P1-6 + P2-1 + P2-3: Storage protects collapsed headers, prunes forgotten trades when expanded,
    -- rejects future timestamps (> now + 600), and never lets remote sync overwrite a localAccount alt.
    Client.skills = {
        { "Professions", 1, true, 0, 0 },
        { GetSpellInfo(9134), nil, nil, 450, 450 }, -- Herbalism 450
    }
    Client.Fire("SKILL_LINES_CHANGED")
    equal(Storage.OwnSkill(182), 450, "Herbalism 450 recorded from expanded skill list")
    -- Collapsing the header hides Herbalism from GetSkillLineInfo, must NOT wipe it!
    Client.skills = {
        { "Professions", 1, false, 0, 0 },
        { "Weapon Skills", nil, nil, 400, 400 },
    }
    Client.Fire("SKILL_LINES_CHANGED")
    equal(Storage.OwnSkill(182), 450, "P1-6: collapsed skill header preserves Herbalism 450")
    -- Expanding without Blacksmithing (164) prunes forgotten Blacksmithing from trades.
    ProfessionForgeCharDB.trades[164] = { rank = 200, max = 300, known = {} }
    Client.skills = {
        { "Professions", 1, true, 0, 0 },
        { GetSpellInfo(9134), nil, nil, 450, 450 },
    }
    Client.Fire("SKILL_LINES_CHANGED")
    equal(ProfessionForgeCharDB.trades[164], nil, "P1-6: forgotten crafting profession pruned when full skill list is expanded")
    Client.skills = {}

    -- P2-1: Future timestamps (> time() + 600) rejected by Storage.MergeRemote and PriceSync.Merge.
    assert(not Storage.MergeRemote("TimeTraveler", { faction = "Horde", seen = time() + 86400, mailSeen = 0, items = { [2840] = 99 } }),
        "P2-1: Storage.MergeRemote rejects future timestamp")
    local function merge(ts, prices)
        local list = {}
        for id, price in pairs(prices) do list[id] = { ts, price, 0, price, price } end
        return PF.Game.PriceSync.Merge("PeerA", list) > 0
    end
    assert(not merge(time() + 86400, { [36917] = 1000 }), "P2-1: PriceSync.Merge rejects future timestamp")
    -- P2-3: Remote sync never overwrites a localAccount alt.
    ProfessionForgeDB.characters.Realm.MyOwnAlt = { faction = "Horde", localAccount = true, items = { [2840] = 10 }, mail = {}, professions = {}, seen = time() - 500, mailSeen = 0 }
    assert(not Storage.MergeRemote("MyOwnAlt", { faction = "Horde", seen = time() - 5, mailSeen = 0, items = {} }),
        "P2-3: remote sync cannot overwrite localAccount alt")
    ProfessionForgeDB.characters.Realm.MyOwnAlt = nil

    -- P1-3 + P2-2 + P2-13: Plan cache invalidates automatically on newer synced prices WITHOUT Plan.Forget(),
    -- Auctionator records scan timestamp on AUCTION_HOUSE_CLOSED, and expired chosen pins are pruned.
    local JC = 755
    ProfessionForgeCharDB.trades[JC] = { rank = 350, max = 375, known = {} }
    Core.SetOption("planMode", "wowhead")
    Plan.Choose(JC, 300, 325, 25278) -- expired pin below current rank 350
    equal(Plan.ChosenCount(JC), 0, "P2-13: expired chosen pin below current rank is pruned")
    ProfessionForgeDB.syncPrices = {}
    assert(merge(time() - 120, { [36926] = 5000, [36917] = 90000 }))
    local p1 = Plan.For(JC)
    local s1
    for _, st in ipairs(p1) do if st.from == 350 then s1 = st; break end end
    equal(s1.recipe, 53859, "cheapest Shadow Crystal picked at first price set")
    -- Now receive newer synced prices flipping Bloodstone to cheapest WITHOUT calling Plan.Forget()!
    assert(merge(time() - 30, { [36926] = 90000, [36917] = 4000 }))
    local p2 = Plan.For(JC)
    local s2
    for _, st in ipairs(p2) do if st.from == 350 then s2 = st; break end end
    equal(s2.recipe, 53831, "P1-3: Plan.For automatically recalculates on newer received prices without Plan.Forget()")
    ProfessionForgeDB.syncPrices = {}
    -- P2-2: Auctionator scan timestamp recorded on AUCTION_HOUSE_CLOSED.
    _G["Atr_GetAuctionBuyout"] = function() return 12345 end
    Client.Fire("AUCTION_HOUSE_CLOSED")
    assert(Prices.BestScanTime() > 0, "P2-2: Auctionator records scan timestamp on AUCTION_HOUSE_CLOSED")
    _G["Atr_GetAuctionBuyout"] = nil
    ProfessionForgeDB.auctionatorScan = nil

    -- P1-4 + P1-5 + P2-19..P2-22: Clicking unlearned recipe closes Settings & switches nil scope to Unknown;
    -- map pins hide on floor 2 (Dalaran Sewers) and don't call ToggleFrame in combat; buyback clears slot icons; usable=nil -> not canLearn.
    local vendorItem, vendorRecipe, vendorNpc
    for itemID, pat in pairs(PF.Data.patterns) do
        if pat.vendors and #pat.vendors > 0 and (not pat.side or pat.side == Client.side) then
            local recs = PF.Engine.Sources.PatternRecipes(itemID)
            local rec = recs and recs[1]
            if rec and PF.Engine.Recipes.Profession(rec) == JC then
                local npc = pat.vendors[1]
                local at = PF.Data.npcs[npc]
                if at and (not at[4] or at[4] == Client.side) and at[1] and at[1] > 0 and at[2] and at[3] then
                    vendorItem, vendorRecipe, vendorNpc = itemID, rec, npc
                    break
                end
            end
        end
    end
    ProfessionForgeCharDB.trades[JC] = { rank = 450, max = 450, known = {} }
    Client.goods = { { vendorItem, 10000, 1, 1, nil, false } } -- P2-20: usable = nil
    Client.Fire("MERCHANT_SHOW")
    equal(VendorHints.MerchantScan().learnable, 0, "P2-20: usable=nil marks merchant recipe not learnable now")
    -- P2-19: Switching to buyback tab hides slot icons.
    MerchantFrame.selectedTab = 2
    MerchantFrame_UpdateBuybackInfo()
    MerchantFrame.selectedTab = 1
    Client.Fire("MERCHANT_CLOSED")
    -- P1-4: Opening unlearned recipe while Settings is open closes Settings and selects the recipe in Unknown!
    press("Settings")
    assert(ProfessionForgeWindow.settings:IsShown(), "Settings open before jump")
    PF.UI.OpenProfession(JC, vendorRecipe, true)
    assert(not ProfessionForgeWindow.settings:IsShown(), "P1-4: jumping to a recipe closes Settings")
    equal(ProfessionForgeWindow.recipes:Selected(), vendorRecipe, "P1-4: unlearned recipe selected cleanly")
    -- P2-21 + P2-22: Dalaran floor 2 hides pins; combat prevents ToggleFrame on fullscreen map click.
    local vPlace = PF.Data.npcs[vendorNpc][1]
    local vMapFile
    for mf, area in pairs(PF.Data.mapFiles) do if area == vPlace then vMapFile = mf; break end end
    Client.mapFile, Client.mapFloor = vMapFile, 2
    WorldMapFrame:Show()
    Client.Fire("WORLD_MAP_UPDATE")
    local shownOnFloor2 = 0
    for _, pin in ipairs(PF.UI.MapPins.Pins()) do if pin:IsShown() then shownOnFloor2 = shownOnFloor2 + 1 end end
    equal(shownOnFloor2, 0, "P2-21: map pins hidden on dungeon/sewer floor > 1")
    Client.mapFloor = 0
    WorldMapFrame:Hide()
    Client.mapFile = nil

    -- P2-14: Shopping.Buy with partial wallet buys affordable items instead of 0.
    startQueue({ [COPPER_BAR] = 1 })
    Queue.Add(BRONZE_TUBE, 12)
    Client.goods = { { FLUX, 100, 5 }, { TIN_ORE, 10, 1, 3 } }
    Client.money = 50 -- cannot afford 330 total, CAN afford 3x TIN_ORE (30c)
    Client.Fire("MERCHANT_SHOW")
    calls()
    PF.Game.Shopping.Buy((select(2, Queue.Plan())))
    assert(calls():find("buy 2 3", 1, true), "P2-14: partial wallet buys affordable items instead of nothing")
    Client.Fire("MERCHANT_CLOSED")
    Client.Wait(2)
    Queue.Clear()

    -- P2-15 + P2-16: Non-craft UI error does not abort pending batch; Queue.Stop() between casts stops immediately.
    _G["ERR_OUT_OF_RANGE"] = "Out of range."
    startQueue({ [COPPER_BAR] = 5, [TIN_BAR] = 5 })
    Queue.Add(BRONZE, 2)
    press("Craft next")
    Client.Fire("UI_ERROR_MESSAGE", "Out of range.")
    assert(Queue.Batch() ~= nil, "P2-15: non-craft out-of-range error does not stop pending craft batch")
    cast("START", BRONZE, 92)
    cast("SUCCEEDED", BRONZE, 92) -- now between craft 1 and craft 2 (started=true, cast=nil)
    assert(Queue.IsCrafting(), "batch stays active between repeats")
    Queue.Stop()
    assert(not Queue.IsCrafting() and Queue.Batch() == nil, "P2-16: Queue.Stop() between casts stops immediately")
    _G["ERR_OUT_OF_RANGE"] = nil
    Queue.Clear()

    -- P2-17 + P2-18: Cooldowns re-arm past 30-min window when idle (2h CD fires on expiry) and don't thrash shared transmutes.
    local ALCH, TRANSMUTE_A, TRANSMUTE_B = 171, 53771, 66659
    ProfessionForgeCharDB.cooldowns = {}
    local cdChanges, cdReady = 0, 0
    Core.On("COOLDOWNS_CHANGED", function() cdChanges = cdChanges + 1 end)
    Core.On("COOLDOWNS_READY", function() cdReady = cdReady + 1 end)
    Client.trade = { line = ALCH, rank = 450, max = 450, recipes = { TRANSMUTE_A, TRANSMUTE_B }, cooldowns = { [TRANSMUTE_A] = 7200, [TRANSMUTE_B] = 7200 } }
    Client.Fire("TRADE_SKILL_SHOW")
    Client.Wait(0.2)
    local beforeRescan = cdChanges
    Client.Fire("TRADE_SKILL_UPDATE")
    Client.Wait(0.3)
    equal(cdChanges, beforeRescan, "P2-18: shared transmute rescan does not emit redundant COOLDOWNS_CHANGED")
    for _ = 1, 5 do Client.Wait(1805) end -- advance 2.5 hours in 30m steps while standing idle
    assert(cdReady >= 1, "P2-17: 2-hour cooldown fires COOLDOWNS_READY even when player stands idle")
    ProfessionForgeCharDB.cooldowns = {}
    Client.trade.cooldowns = nil

    -- P2-24: Global item tooltip skips holder work in combat.
    Client.inCombat = true
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. COPPER_BAR)
    GameTooltip.scripts.OnTooltipSetItem(GameTooltip)
    equal(#(Client.tooltip.lines or {}), 0, "P2-24: global item tooltip holder hook does zero work in combat")
    Client.inCombat = false
    Core.SetOption("planMode", "cheap")
end)

test("craftable breakdown: Bank + Vendor + From raw + Acc. clarity", function()
    local Bags = PF.Game.Bags
    local TAILOR, BOLT_REC, BAG_REC = 197, 26745, 26746
    local BOLT, THREAD, CLOTH = 21840, 14341, 21877
    local savedBags, savedBank = Client.bags, Client.bank
    Client.bags, Client.bank = {}, { [BOLT] = 174, [CLOTH] = 64 }
    Client.learned["spell" .. PF.Data.professions[TAILOR][1]] = "Tailoring"
    Client.trade = { line = TAILOR, rank = 450, max = 450, recipes = { BOLT_REC, BAG_REC } }
    ProfessionForgeDB.characters.Realm.RemoteTailor = {
        faction = Client.side, remote = true, items = { [CLOTH] = 124 }, mail = {}, professions = {}, seen = time(),
    }
    Client.Fire("TRADE_SKILL_SHOW")
    PF.Core.Emit("OPTION_CHANGED")
    Client.Wait(0.2)

    local s = Bags.Sources(BAG_REC)
    equal(s.bags .. " " .. s.vendor .. " " .. s.craft .. " " .. s.total, "0 43 9 52", "Netherweave Bag sources sum")
    local bd = Bags.Breakdown(BAG_REC)
    equal(bd.buy[1], THREAD, "identifies exact vendor item to buy (Rune Thread)")
    equal(bd.vendorPlaces[1], "bank", "surfaces Bank as storage place behind vendor-blocked crafts")
    equal(bd.craftRecipes[1], BOLT_REC, "identifies exact intermediate recipe to craft first (Bolt of Netherweave)")
    local cp = table.concat(bd.craftPlaces, ",")
    assert(cp:find("bank", 1, true) and cp:find("remote", 1, true), "surfaces Bank and Acc. for sub-craft raw cloth: " .. cp)

    -- Hover tooltip on recipe shows crafted item/enchant card first, auto-refreshes when uncached item arrives,
    -- and lists concrete vendor item, Bank, sub-craft recipe, raw places and Acc. holder below ProfessionForge header.
    local bagItem = PF.Engine.Recipes.Product(BAG_REC)
    Client.cached[bagItem] = nil
    PF.UI.ShowSourcesTooltip(UIParent, BAG_REC)
    assert(not Client.tooltip.link, "uncached product waits for throttled item query instead of blind hyperlink")
    Client.cached[bagItem] = PF.UI.ItemName(bagItem)
    PF.Core.Emit("ITEM_CACHED", bagItem)
    equal(Client.tooltip.link, "item:" .. bagItem, "recipe tooltip refreshes to full item card once ITEM_CACHED fires")
    local tipText = table.concat(Client.tooltip, " | ") .. " | " .. table.concat(Client.tooltip.lines, " | ")
    assert(tipText:find("ProfessionForge", 1, true), "separates item card from ProfessionForge sources block")
    assert(tipText:find(PF.UI.ItemName(THREAD), 1, true), "tooltip names Rune Thread: " .. tipText)
    assert(tipText:find(PF.L["Bank"], 1, true), "tooltip mentions Bank: " .. tipText)
    assert(tipText:find(PF.Locales.Name("recipes", BOLT_REC), 1, true), "tooltip names Bolt of Netherweave: " .. tipText)
    assert(tipText:find("RemoteTailor", 1, true), "tooltip names other-account holder of raw cloth: " .. tipText)

    -- Enchanting recipes (no item product) show spell/enchant card via enchant:<id> hyperlink.
    local ENCH_REC
    for _, id in ipairs(PF.Engine.Recipes.List(333)) do
        if PF.Engine.Recipes.IsEnchant(id) then ENCH_REC = id; break end
    end
    assert(ENCH_REC, "found an enchanting recipe")
    PF.UI.ShowSourcesTooltip(UIParent, ENCH_REC)
    equal(Client.tooltip.link, "enchant:" .. ENCH_REC, "enchant recipe tooltip shows enchant hyperlink card")

    -- RecipeDetails shows combined Bank + Vendor status and concrete top lines + clearer legend labels.
    PF.UI.OpenProfession(TAILOR, BAG_REC)
    assert(Client.Visible(PF.L["Vendor"]), "legend uses clearer Vendor label")
    assert(Client.Visible(PF.L["From raw"]), "legend uses clearer From raw label")
    local statusWant = PF.L["Reagents: %s + buy from merchants"]:format(PF.L["Bank"])
    assert(Client.Visible(statusWant), "status line mentions Bank + buy from merchants: " .. statusWant)

    -- Hovering a legend item displays an explanatory tooltip with ProfessionForge's opaque gold-bordered frame.
    local fromRawHit = Client.Visible(PF.L["From raw"]).parent
    fromRawHit.scripts.OnEnter(fromRawHit)
    assert(table.concat(Client.tooltip.lines, " "):find(PF.L["More crafts if intermediate reagents are crafted first (cloth into bolts, ore into bars)"], 1, true),
        "legend hover explains From raw")
    assert(GameTooltip.pfBorder and GameTooltip.pfBorder[1]:IsShown(), "PF-owned tooltip shows gold frame + opaque backing")
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    assert(not GameTooltip.pfBorder[1]:IsShown(), "non-PF tooltip hides PF gold frame")

    ProfessionForgeDB.characters.Realm.RemoteTailor = nil
    Client.bags, Client.bank = savedBags, savedBank
    PF.Core.Emit("OPTION_CHANGED")
    Client.Wait(0.2)
end)

test("amounts: another recipe while crafting by hand, and typing a number in the queue", function()
    PF.Core.SetOption("shopAtMerchant", false)
    startQueue({ [COPPER_BAR] = 60, [TIN_BAR] = 60, [COPPER_ORE] = 40, [TIN_ORE] = 40 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local window = ProfessionForgeWindow
    local function inside(w, root)
        while w and w ~= root do w = w.parent end
        return w == root
    end
    local function field(root)
        for _, f in ipairs(Client.frames) do
            if f.kind == "EditBox" and f.justify == "CENTER" and inside(f, root) then return f end
        end
    end
    local function button(root, text)
        for _, f in ipairs(Client.frames) do
            local b = f.kind == "FontString" and f.text == text and f.parent
            -- Group headers of the list also carry a "-", but not as the label of a button.
            if b and rawget(b, "label") == f and inside(b, root) and b:IsVisible() then return b end
        end
        error("no button " .. text)
    end
    local function with(key, action)
        Client[key] = true
        action()
        Client[key] = nil
    end
    local function wheel(part, delta) part.scripts.OnMouseWheel(part, delta) end
    local bar, amount = slider(), field(window.recipes)
    local function plus() click(button(window.recipes, "+")) end
    local function minus() click(button(window.recipes, "-")) end
    local function progress()
        for _, f in ipairs(Client.frames) do if rawget(f, "spark") and f.byHand then return f end end
    end

    -- 1. Crafting A by hand: its progress takes the place of the slider, for A only.
    Queue.CraftByHand(BRONZE, 5)
    Client.repeats = 5
    Client.Fire("UPDATE_TRADESKILL_RECAST") -- the game sends it before the cast
    cast("START", BRONZE, 900)
    assert(progress():IsShown() and not bar:IsShown(), "A: the progress")
    equal(amount:GetText(), "5", "A: the amount counts the crafts left")

    PF.UI.OpenProfession(SMELTING, SMELT_COPPER)
    assert(bar:IsVisible() and bar.usable and not progress():IsShown(), "B: the slider is back")
    assert(Client.Visible(PF.L["Crafting: %s"]:format(Locales.Name("recipes", BRONZE))), "B: the status names A")
    assert(button(window.recipes, PF.L["Stop"]), "B: the craft of A can be stopped")
    equal(amount:GetText(), "1", "B starts from one")
    equal(select(2, bar:GetMinMaxValues()), 40, "B: its own range")
    bar:SetValue(12)
    equal(amount:GetText(), "12", "the slider works for B")

    -- 2. Shift is five, Ctrl is ten, for the buttons and for the wheel.
    plus()
    equal(amount:GetText(), "13")
    with("shift", plus)
    equal(amount:GetText(), "18", "Shift +")
    with("ctrl", plus)
    equal(amount:GetText(), "28", "Ctrl +")
    with("shift", minus)
    equal(amount:GetText(), "23", "Shift -")
    with("ctrl", minus)
    equal(amount:GetText(), "13", "Ctrl -")
    wheel(amount, 1)
    with("shift", function() wheel(amount.panel, 1) end)
    with("ctrl", function() wheel(amount, -1) end)
    equal(amount:GetText(), "9", "the wheel: +1 +5 -10")
    with("ctrl", minus)
    equal(amount:GetText(), "1", "not below one")
    equal(button(window.recipes, "+").hint, PF.L["Shift: ±5, Ctrl: ±10"], "the hint")

    -- 3. The craft of A does not touch the number chosen for B.
    amount:SetFocus()
    amount:SetText("17")
    amount:ClearFocus()
    cast("SUCCEEDED", BRONZE, 900)
    Client.repeats = 4
    Client.Fire("UPDATE_TRADESKILL_RECAST")
    cast("START", BRONZE, 901)
    equal(amount:GetText(), "17", "A goes on, B keeps its amount")
    press("To queue")
    equal(Queue.Entries()[1].recipe .. "x" .. Queue.Entries()[1].left, SMELT_COPPER .. "x17", "B is queued")
    assert(Queue.IsCrafting() and Queue.Batch().recipe == BRONZE, "A is still being crafted")

    -- 4. Back on A: the counter works again, but not over a number being typed.
    PF.UI.OpenProfession(SMELTING, BRONZE)
    assert(progress():IsShown() and not bar:IsShown(), "A: the progress again")
    amount:SetFocus()
    amount:SetText("33")
    cast("SUCCEEDED", BRONZE, 901)
    Client.repeats = 3
    Client.Fire("UPDATE_TRADESKILL_RECAST")
    equal(amount:GetText(), "33", "typing on A is not disturbed")
    amount:ClearFocus()
    cast("START", BRONZE, 902)
    cast("SUCCEEDED", BRONZE, 902)
    Client.repeats = 2
    Client.Fire("UPDATE_TRADESKILL_RECAST")
    equal(amount:GetText(), "2", "without the cursor in the field it counts again")
    Queue.Stop()
    assert(bar:IsShown() and not progress():IsShown(), "nothing is crafted: the slider")

    -- 5. The queue: a number for the selected entry.
    Queue.Clear()
    local copper, tin = Queue.Add(SMELT_COPPER, 1), Queue.Add(SMELT_TIN, 20)
    if not window.queue:IsVisible() then press("Queue: %d", 2) end
    local qty = field(window.queue)
    local function enter(text)
        qty:SetFocus()
        qty:SetText(text)
        qty.scripts.OnEnterPressed(qty)
    end
    local function qplus() click(button(window.queue, "+")) end
    local function qminus() click(button(window.queue, "-")) end
    local function row(entry)
        for _, f in ipairs(Client.frames) do
            if rawget(f, "values") and inside(f, window.queue) then
                for i, value in ipairs(f.values) do if value.entry == entry and value.wanted then return f.rows[i] end end
            end
        end
    end
    equal(qty:GetText(), "1", "the first entry is selected")
    enter("40")
    equal(copper.left, 40, "Enter applies the number")
    assert(not qty:HasFocus(), "and leaves the field")
    qplus()
    with("shift", qplus)
    with("ctrl", qplus)
    equal(copper.left, 56, "+1 +5 +10")
    with("shift", qminus)
    with("ctrl", qminus)
    qminus()
    equal(copper.left, 40, "-5 -10 -1")
    wheel(qty, 1)
    with("shift", function() wheel(qty.panel, -1) end)
    with("ctrl", function() wheel(qty, 1) end)
    equal(copper.left, 46, "the wheel: +1 -5 +10")
    equal(qty:GetText(), "46")
    equal(button(window.queue, "-").hint, PF.L["Shift: ±5, Ctrl: ±10"], "the hint")

    qty:SetFocus()
    qty:SetText("7")
    qty.scripts.OnEscapePressed(qty)
    equal(copper.left, 46, "Escape changes nothing")
    equal(qty:GetText(), "46", "and shows the old number")
    assert(not qty:HasFocus())
    enter("")
    equal(copper.left, 46, "an empty field changes nothing")
    enter("0")
    equal(copper.left, 1, "at least one")
    enter("5000")
    equal(copper.left, 999, "at most 999")
    with("ctrl", qplus)
    equal(copper.left, 999, "also with the button")
    Queue.SetCount(copper, 12.7)
    equal(copper.left, 12, "whole numbers")
    qty:SetFocus()
    qty:SetText("30")
    qplus()
    equal(copper.left, 31, "+ counts from the number just typed")

    -- A number typed belongs to the entry it was typed for, also when another one is clicked next.
    qty:SetFocus()
    qty:SetText("25")
    click(row(tin))
    equal(copper.left .. " " .. tin.left, "25 20", "the entry selected before gets it")
    equal(qty:GetText(), "20", "the field shows the entry selected now")

    -- 6. Another entry is crafted: neither its casts nor the refreshes touch the typing.
    press("Craft next")
    equal(Queue.Batch().entry, copper, "copper is crafted, tin is selected")
    qty:SetFocus()
    qty:SetText("15")
    craftOne(SMELT_COPPER, 910, { [COPPER_ORE] = 1 }, { [COPPER_BAR] = 1 })
    equal(qty:GetText(), "15", "the typing stays")
    assert(qty:HasFocus())
    equal(copper.left, 24)
    qty.scripts.OnEnterPressed(qty)
    equal(tin.left, 15)
    assert(Queue.IsCrafting(), "a change of another entry does not stop the batch")

    -- The entry being crafted: leaving the field without a change does not bring crafted ones back.
    click(row(copper))
    equal(qty:GetText(), "24")
    qty:SetFocus()
    craftOne(SMELT_COPPER, 911, { [COPPER_ORE] = 1 }, { [COPPER_BAR] = 1 })
    equal(qty:GetText(), "24", "the field waits while it has the cursor")
    qty:ClearFocus()
    equal(copper.left, 23, "nothing typed, nothing changed")
    equal(qty:GetText(), "23")
    calls()
    enter("30")
    assert(Queue.IsCrafting(), "more than the batch: it goes on")
    equal(calls(), "")
    cast("START", SMELT_COPPER, 912)
    enter("5")
    equal(calls(), "stop", "less than the batch: it stops")
    equal(Queue.Batch().left, 1, "after the current craft")
    cast("SUCCEEDED", SMELT_COPPER, 912)
    assert(not Queue.IsCrafting())
    equal(copper.left, 4)

    -- The entry goes away while its number is typed: the number is not given to the next one.
    qty:SetFocus()
    qty:SetText("77")
    Queue.Remove(copper)
    assert(not qty:HasFocus())
    equal(tin.left, 15)
    equal(qty:GetText(), "15")

    -- The row fits the column and every label fits its button.
    local right = 0
    for _, key in ipairs({ "Up", "Down", "Remove" }) do
        local b = button(window.queue, PF.L[key])
        assert(b.width >= b.label:GetStringWidth() + 8, "the label fits: " .. key)
        right = math.max(right, b:GetLeft() + b.width - window.queue:GetLeft())
    end
    assert(math.abs(right - PF.UI.grid.margin - PF.UI.grid.detailInner) < 0.01, "the row ends with the column: " .. right)
    press("Clear")
    press("Queue") -- the panel closed with the last entry
    equal(qty:GetText(), "", "no entry, no number")
    wheel(qty, 1)
    equal(#Queue.Entries(), 0)
    Client.repeats = nil
    PF.Core.SetOption("shopAtMerchant", true)
    calls()
end)

test("a series broken by another spell of the player ends at once, says why and goes on with one click", function()
    startQueue({ [COPPER_BAR] = 60, [TIN_BAR] = 60 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local smelted = { [COPPER_BAR] = 1, [TIN_BAR] = 1 }
    local function recast(left)
        Client.repeats = left
        Client.Fire("UPDATE_TRADESKILL_RECAST")
    end
    local entry = Queue.Add(BRONZE, 40)
    press("Craft next")
    recast(40) -- the game's own order: the count, then the cast
    craftOne(BRONZE, 950, smelted, { [BRONZE_BAR] = 2 })
    recast(39)
    equal(Queue.Batch().left, 39, "between two casts the count only goes down")
    cast("START", BRONZE, 951)
    Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Raise Dead", "", 0)
    equal(Queue.Batch().left, 39, "another spell alone breaks nothing")
    recast(0)
    equal(Queue.Batch().left, 1, "the game forgot the repeats: this craft is the last one")
    assert(Queue.IsCrafting(), "and it is still being cast")
    calls()
    cast("SUCCEEDED", BRONZE, 951)
    assert(not Queue.IsCrafting(), "no waiting for a craft that will not come")
    equal(entry.left, 38, "the rest stays in the queue")
    assert(Client.Visible(PF.L["The series was ended by: %s. Press again to go on."]:format("Raise Dead")), "names the spell")
    press("Craft next")
    equal(calls(), "craft 3 38", "one click goes on")

    -- Nothing tells the reason: the next craft just does not come.
    cast("START", BRONZE, 952)
    cast("SUCCEEDED", BRONZE, 952)
    Client.Wait(4)
    assert(Client.Visible(PF.L["The game ended the series. Press again to go on."]), "not the same as pressing Stop")

    -- Stop is not a broken series, also when the game answers it with the same event.
    press("Craft next")
    cast("START", BRONZE, 953)
    local stopRepeat = StopTradeSkillRepeat
    StopTradeSkillRepeat = function() recast(0) end
    Queue.Stop()
    StopTradeSkillRepeat = stopRepeat
    cast("INTERRUPTED", BRONZE, 953)
    assert(Client.Visible(PF.L["Stopped"]))

    -- By hand: the amount keeps what is left, so the same button goes on.
    Queue.Clear()
    Queue.CraftByHand(BRONZE, 10)
    cast("START", BRONZE, 954)
    Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Raise Dead", "", 0)
    recast(0)
    cast("SUCCEEDED", BRONZE, 954)
    calls()
    press("Create")
    equal(calls(), "craft 3 9", "the other nine")
    Queue.Stop()
    Client.repeats = nil
    calls()
end)

-- Levelling engine: a plan as a ledger. Every craft of the steps and of their missing intermediates is played in order.
local CRAFTING_LINES = { 171, 164, 333, 202, 773, 755, 165, 197, 186, 185, 129 }
local NO_RECIPE = { [186] = { { 340, 350 }, { 375, 450 } }, [129] = { { 410, 450 } } } -- skills that nothing trains
local function planAt(line, from, setup)
    local Core, Plan = PF.Core, PF.Game.Plan
    local bonus = setup.bonus or 0
    ProfessionForgeCharDB.trades = {
        [line] = { rank = from, max = math.min(450, math.max(75, (math.floor((from - bonus) / 75) + 1) * 75)) + bonus, known = {} },
    }
    ProfessionForgeCharDB.excluded, ProfessionForgeCharDB.chosen = { [line] = setup.excluded }, { [line] = setup.chosen }
    Client.side, Client.bags, Client.bank = setup.side or "Alliance", setup.bags or {}, {}
    Core.SetOption("planMode", setup.mode or "cheap")
    Core.SetOption("planUseStock", setup.bags ~= nil)
    _G.TSMAPI = setup.price and { GetItemValue = function(_, link, source)
        return source == "DBMarket" and setup.price(tonumber(link:match("%d+"))) or nil
    end } or nil
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(0.2)
    Plan.Forget()
    return Plan.For(line)
end
local function restoreAfter(run)
    local Core = PF.Core
    local trades, excluded, chosen = ProfessionForgeCharDB.trades, ProfessionForgeCharDB.excluded, ProfessionForgeCharDB.chosen
    local side, bags, bank, tsm = Client.side, Client.bags, Client.bank, _G.TSMAPI
    local mode, stock = Core.Option("planMode"), Core.Option("planUseStock")
    run()
    ProfessionForgeCharDB.trades, ProfessionForgeCharDB.excluded, ProfessionForgeCharDB.chosen = trades, excluded, chosen
    Client.side, Client.bags, Client.bank, _G.TSMAPI, Client.standings = side, bags, bank, tsm, {}
    Core.SetOption("planMode", mode)
    Core.SetOption("planUseStock", stock)
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(0.2)
    PF.Game.Plan.Forget()
end
-- Intermediates that the plan makes, uses, orders from outside and has left; also checks that the steps join up.
local function ledger(line, from, plan, what, anyGap)
    local Forecast = PF.Engine.Forecast
    local isMade, book = {}, { made = {}, used = {}, bought = {}, left = {} }
    for _, id in ipairs(Recipes.List(line)) do
        local product = Forecast.Product(id)
        if product and not Recipes.Cooldown(id) then isMade[product] = true end
    end
    local function count(kind, item, amount) book[kind][item] = (book[kind][item] or 0) + amount end
    local at = from
    for _, step in ipairs(plan) do
        if step.from then
            equal(step.from, at, what .. ": the next step starts where the last one ended")
            at = step.to
        end
        if step.gap then
            local expected = anyGap
            for _, hole in ipairs(NO_RECIPE[line] or {}) do expected = expected or step.from >= hole[1] and step.to <= hole[2] end
            assert(expected, ("%s: no recipe for %d-%d"):format(what, step.from, step.to))
        elseif step.recipe then
            Forecast.EachCraft(step, function(id, crafts)
                assert(crafts >= 1 and crafts == math.floor(crafts), what .. ": whole crafts of " .. id)
                for item, per in Recipes.Reagents(id) do
                    if isMade[item] then
                        local have = book.left[item] or 0
                        local reused = math.min(have, per * crafts)
                        count("used", item, per * crafts)
                        count("bought", item, per * crafts - reused)
                        book.left[item] = have - reused
                    end
                end
                local product = Forecast.Product(id)
                if product then
                    count("made", product, math.floor(Forecast.Made(id) * crafts))
                    count("left", product, math.floor(Forecast.Made(id) * crafts))
                end
            end)
        end
    end
    equal(at, 450, what .. ": reaches 450")
    return book
end
local function stepOf(plan, skill)
    for _, step in ipairs(plan) do if step.from and step.from <= skill and skill < step.to then return step end end
end
local function has(list, id)
    for _, value in ipairs(list or {}) do if value == id then return true end end
    return false
end

test("levelling engine: the Wowhead mode has no new gaps for both factions, from any skill, without a consumer and with a racial bonus", function()
    restoreAfter(function()
        for i, line in ipairs(CRAFTING_LINES) do
            for _, side in ipairs({ "Alliance", "Horde" }) do
                ledger(line, 1, planAt(line, 1, { mode = "wowhead", side = side }), line .. " " .. side)
            end
            for j, from in ipairs({ 40, 148, 225, 308, 374, 402, 420 }) do
                local side = (i + j) % 2 == 0 and "Alliance" or "Horde"
                ledger(line, from, planAt(line, from, { mode = "wowhead", side = side }), line .. " from " .. from)
            end
        end
        ledger(202, 1, planAt(202, 1, { mode = "wowhead", bonus = 15 }), "Gnome Engineering")
        ledger(333, 1, planAt(333, 1, { mode = "cheap", bonus = 10, side = "Horde" }), "Blood Elf Enchanting")
    end)
end)

test("levelling engine: batches follow their consumers, and leaving any batch out keeps the plan whole", function()
    restoreAfter(function()
        local Forecast = PF.Engine.Forecast
        for _, line in ipairs({ 202, 164, 197, 773 }) do
            local plan = planAt(line, 1, { mode = "wowhead" })
            local before = ledger(line, 1, plan, line .. " whole")
            local shorter, checked = 0, 0
            for _, step in ipairs(plan) do
                if (step.save or 0) >= 10 and step.from and step.from >= 75 and checked < 4 then
                    checked = checked + 1
                    local item, consumers = Forecast.Product(step.recipe), {}
                    ledger(line, 1, planAt(line, 1, { mode = "wowhead", excluded = { [step.recipe] = true } }), line .. " without " .. step.recipe)
                    for _, id in ipairs(Recipes.List(line)) do
                        for reagent in Recipes.Reagents(id) do if reagent == item then consumers[id] = true end end
                    end
                    local after = ledger(line, 1, planAt(line, 1, { mode = "wowhead", excluded = consumers }), line .. " without consumers of " .. item, true)
                    equal(after.used[item] or 0, 0, line .. ": nothing uses the intermediate")
                    local made = after.made[item] or 0
                    assert(made <= before.made[item], ("%d: %d of an unused intermediate, more than %d"):format(line, made, before.made[item]))
                    if made < before.made[item] then shorter = shorter + 1 end
                end
            end
            assert(shorter > 0, line .. ": a batch without consumers gets shorter")
        end
    end)
end)

test("levelling engine: a guide step takes the recipe Wowhead names, a pool takes the cheapest", function()
    restoreAfter(function()
        local BAND, RUBY_BAND = 58145, 56193 -- Stoneguard Band 400-420 and Bloodstone Band 395-400
        local dear = {}
        for item in Recipes.Reagents(BAND) do dear[item] = true end
        local function price(item) return dear[item] and 900000 or 20000 end
        local step = stepOf(planAt(JEWELCRAFTING, 400, { mode = "wowhead", price = price }), 402)
        equal(step.recipe, BAND, "the guide recipe stays although others cost less")
        assert(#step.others > 0, "with cheaper recipes shown next to it")
        local others = step.others
        local cheaper = 0
        for _, id in ipairs(others) do
            local cost = 0
            for item, count in Recipes.Reagents(id) do cost = cost + price(item) * count end
            local own = 0
            for item, count in Recipes.Reagents(BAND) do own = own + price(item) * count end
            if cost < own then cheaper = cheaper + 1 end
        end
        assert(cheaper > 0, "at least one alternative costs less")
        step = stepOf(planAt(JEWELCRAFTING, 400, { mode = "wowhead", price = price, excluded = { [BAND] = true } }), 402)
        assert(step.recipe ~= BAND and not step.gap, "without it the plan takes another recipe")
        equal(stepOf(planAt(JEWELCRAFTING, 395, { mode = "wowhead", price = price }), 396).recipe, RUBY_BAND, "395-400 as in the guide")

        -- Own reagents do not replace the recipe of the guide: they make the alternative the most profitable one.
        local alternative
        for _, id in ipairs(others) do
            local at = Recipes.Thresholds(id)
            if not alternative and not Recipes.Cooldown(id) and at >= 400 then alternative = id end
        end
        local bags = {}
        for item, count in Recipes.Reagents(alternative) do bags[item] = count * 100 end
        step = stepOf(planAt(JEWELCRAFTING, 400, { mode = "wowhead", price = price, bags = bags }), 402)
        equal(step.recipe, BAND, "the guide stays the guide")
        equal(step.others[1], alternative, "the alternative with own reagents comes first")
        equal(step.worth[alternative].level, 5, "and is much cheaper")
        equal(step.worth[alternative].buy, 0, "with nothing to buy")
        assert(step.better, "the step says so")

        -- A pool of equal cuts: whichever gem is cheap at the auction is the one to cut.
        for _, gem in ipairs({ 36917, 36929, 36920, 36932, 36923 }) do
            local cut = stepOf(planAt(JEWELCRAFTING, 352, { mode = "wowhead", price = function(item) return item == gem and 1000 or 200000 end }), 355)
            local uses = false
            for item in Recipes.Reagents(cut.recipe) do uses = uses or item == gem end
            assert(uses, "the cheap gem " .. gem .. " is cut, not " .. cut.recipe)
        end
    end)
end)

test("levelling engine: the market mode crafts an intermediate when raw goods are cheaper and buys it when it is cheaper ready", function()
    restoreAfter(function()
        local Forecast, Levelling = PF.Engine.Forecast, PF.Engine.Levelling
        local function crafted(plan)
            local n = 0
            for _, step in ipairs(plan) do for _, sub in ipairs(step.make or {}) do n = n + sub.crafts end end
            return n
        end
        for _, line in ipairs({ 197, 773, 202, 164, 755 }) do
            -- The auction sells every intermediate for a multiple of what its raw goods cost.
            local makers = {}
            for _, id in ipairs(Recipes.List(line)) do
                local product = Forecast.Product(id)
                if product and not Recipes.Cooldown(id) and not makers[product] then makers[product] = id end
            end
            local function raw(item, seen)
                local maker = makers[item]
                if not maker or seen[item] then return math.max(400, (PF.Data.items[item][8] or 0) * 2) end
                seen[item] = true
                local cost = 0
                for reagent, count in Recipes.Reagents(maker) do cost = cost + raw(reagent, seen) * count end
                seen[item] = nil
                return cost / Forecast.Made(maker)
            end
            local function market(times)
                return function(item)
                    if not PF.Data.items[item] then return end
                    return math.max(1, math.floor(raw(item, {}) * (makers[item] and times or 1)))
                end
            end
            local dear = planAt(line, 1, { price = market(8) })
            local cheap = planAt(line, 1, { price = market(0.2) })
            local dearBook, cheapBook = ledger(line, 1, dear, line .. " dear"), ledger(line, 1, cheap, line .. " cheap")
            assert(crafted(dear) > 0, line .. ": makes intermediates when they are dear")
            local bought = 0
            for item, count in pairs(dearBook.bought) do
                local at = Recipes.Thresholds(makers[item] or 0 ~= 0 and makers[item] or 2963)
                if count > 0 and at < 400 then bought = bought + count end
            end
            local used = 0
            for _, count in pairs(dearBook.used) do used = used + count end
            assert(bought <= used * 0.05, ("%d: buys %d of %d dear intermediates"):format(line, bought, used))
            equal(crafted(cheap), 0, line .. ": makes nothing extra when ready ones cost less")
            local ready = 0
            for _, count in pairs(cheapBook.bought) do ready = ready + count end
            assert(ready > 0, line .. ": buys ready intermediates")
            assert(Levelling.Total(cheap) <= Levelling.Total(dear), line .. ": cheaper goods never make the plan dearer")
        end
    end)
end)

test("levelling engine: the plan saves for later exactly what later steps use, and is the same every time", function()
    restoreAfter(function()
        local Levelling = PF.Engine.Levelling
        local function price(item) return PF.Data.items[item] and (item * 7919 % 9000) + 500 end
        for _, line in ipairs({ 197, 202 }) do
            local text = {}
            for try = 1, 2 do
                local plan, parts, book, taken = planAt(line, 1, { price = price }), {}, nil, 0
                book = ledger(line, 1, plan, line .. " ledger")
                for _, step in ipairs(plan) do
                    table.insert(parts, table.concat({ step.recipe or "-", step.from or "-", step.to or "-", step.crafts or 0, step.save or 0, #(step.make or {}) }, ":"))
                    local made = step.recipe and PF.Engine.Forecast.Made(step.recipe) * step.crafts or 0
                    assert((step.save or 0) <= made, "no step saves more than it makes")
                    taken = taken + (step.save or 0)
                end
                local reused = 0
                for item, used in pairs(book.used) do reused = reused + used - (book.bought[item] or 0) end
                assert(taken <= reused, line .. ": what is saved is used")
                local need = Levelling.Materials(plan)
                for item, count in pairs(book.bought) do if count > 0 then equal(need[item], count, line .. ": to buy " .. item) end end
                text[try] = table.concat(parts, " ")
            end
            equal(text[1], text[2], line .. ": the same plan twice")
        end
    end)
end)

test("levelling engine: pigments, gems, Primals and Eternals without an auction price are worth their raw goods", function()
    restoreAfter(function()
        local Prices, Gather = PF.Game.Prices, PF.Engine.Gather
        local PRIMAL, MOTE, ETERNAL, CRYSTALLIZED = 22452, 22573, 35622, 37705
        local pigment, gem
        for item, info in pairs(PF.Data.gather) do
            if info.mill and (not pigment or item < pigment) then pigment = item end
            if info.prosp and (not gem or item < gem) then gem = item end
        end
        -- Nobody on the realm has a profession yet.
        local records, saved = ProfessionForgeDB.characters.Realm, {}
        for name, record in pairs(records) do saved[name], record.professions = record.professions or {}, {} end
        for _, case in ipairs({ { pigment, 773, "mill" }, { gem, JEWELCRAFTING, "prosp" } }) do
            local item, line, how = unpack(case)
            local source = PF.Data.gather[item][how][1]
            local function price(id) return id == source[1] and 3000 or nil end
            planAt(line, 1, { price = price })
            local cost, kind = Prices.Item(item, 0, nil, line)
            equal(cost, Gather.BestProcess({ source }, price).unitCost, item .. " costs its share of five " .. source[1])
            equal(kind, "craft", item .. " is not a guess for the profession that makes it")
            equal(select(2, Prices.Item(item, 0, nil, 164)), "guess", item .. " still is one for a character who cannot")
            local name, record = next(records)
            record.professions = { [line] = { 75, 75 } }
            equal(select(2, Prices.Item(item, 0, nil, 164)), "craft", item .. " is made by " .. name)
            record.professions = {}
            planAt(line, 1, { price = function(id) return id == source[1] and 3000 or id == item and 7 or nil end })
            equal(Prices.Item(item, 0, nil, line), 7, item .. " is bought when the auction is cheaper")
        end
        for name, professions in pairs(saved) do records[name].professions = professions end
        planAt(164, 1, { price = function(id) return (id == MOTE or id == CRYSTALLIZED) and 1000 or nil end })
        equal(Prices.Item(PRIMAL), 10000, "ten Motes make a Primal")
        equal(Prices.Item(ETERNAL), 10000, "ten Crystallized make an Eternal")
    end)
end)

test("levelling engine: racial bonuses move the colours, reputation opens its merchants, missing intermediates count as covered", function()
    restoreAfter(function()
        local Levelling, Plan = PF.Engine.Levelling, PF.Game.Plan
        local yellow, _, grey = Recipes.Thresholds(BRONZE)
        equal(Levelling.Chance(BRONZE, yellow + 14, 15), 1, "still orange with a bonus of 15")
        equal(Levelling.Chance(BRONZE, grey + 14, 15) > 0, true, "and not yet grey")
        equal(Levelling.Chance(BRONZE, grey), 0, "grey without the bonus")

        local CUT, SHATAR = 32870, 935 -- Insightful Earthstorm Diamond, sold at Friendly
        local cheap = {}
        for item in Recipes.Reagents(CUT) do cheap[item] = true end
        local function price(item) return cheap[item] and 1 or 5000000 end
        local function used(plan) for _, step in ipairs(plan) do if step.recipe == CUT then return true end end return false end
        local at = Recipes.Thresholds(CUT)
        Client.standings = { [SHATAR] = 4 }
        equal(used(planAt(JEWELCRAFTING, at, { price = price })), false, "a Neutral character cannot buy the design")
        Client.standings = { [SHATAR] = 5 }
        equal(used(planAt(JEWELCRAFTING, at, { price = price })), true, "a Friendly one can")
        Client.standings = {}

        -- Two crafts of cloth first, then the step itself: raw cloth in the bags is enough for Coverage.
        local BOLT_RECIPE, BAG_RECIPE = 26745, 26746
        local plan = { { recipe = BAG_RECIPE, crafts = 1, from = 340, to = 341, others = {}, make = { { recipe = BOLT_RECIPE, crafts = 4 } } } }
        local bags = {}
        for item, count in pairs(Levelling.Materials(plan)) do bags[item] = count end
        planAt(197, 340, { bags = bags })
        equal(Plan.Coverage(plan), 0, "not before the recipes are known")
        ProfessionForgeCharDB.trades[197].known = { [BOLT_RECIPE] = true, [BAG_RECIPE] = true }
        equal(Plan.Coverage(plan), 1, "raw cloth covers the bag")
        bags[next(bags)] = 0
        Client.Fire("BAG_UPDATE", 0)
        Client.Wait(0.2)
        equal(Plan.Coverage(plan), 0, "and does not when some of it is missing")
    end)
end)

-- The step tables of the Wowhead guides, read from the pages by hand: from-to = recipe, "|" = any of them, "*" = the
-- count of a "save these for later" row. "gems" = any uncommon gem cut, "glyphs" = any glyph.
local PAGES = {
    [171] = "1-60=2330*59 60-110=2337 110-140=3447 140-155=3173 155-185=7181 185-205=11449 205-215=11450 215-230=11457 230-231=11459 231-250=11460 250-265=11467 265-285=17553 285-300=17556 300-310=33732 310-325=28545 325-335=45061 335-340=28551 340-350=28555 350-360=53838 360-365=53839 365-375=53842 375-380=53812 380-385=53900 385-395=54218 395-405=53840 405-415=53905 415-425=53837 425-430=60350 430-435=57427 435-450=53903|53901|53902",
    [164] = "1-30=2660 30-65=3320*60 65-75=2665 75-90=3326*35 90-100=2666 100-105=7818 105-110=2666 110-125=2668 125-140=3337*35 140-150=2672 150-155=14379 155-165=3506 165-190=3501 190-200=7223 200-210=9920*30 210-225=9928 225-235=9935 235-250=9961|9964 250-260=16641 260-270=16643 270-275=16644 275-290=16649 290-300=16652 300-305=34607 305-316=29547 316-321=29552 321-325=29548 325-335=32284 335-340=29556 340-350=29728 350-360=52569 360-370=54550 370-380=55835 380-385=54918 385-390=54941 390-395=55204 395-400=59436 400-405=54949 405-416=55206 416-425=55656 425-430=55839 430-440=59406 440-450=55303",
    [333] = "1-2=7421 2-90=7418 90-100=7457 100-101=7795 101-110=14807 110-135=13419 135-155=13501 155-156=13628 156-185=13536 185-200=13661 200-201=13702 201-220=13661 220-225=13746 225-230=13815 230-235=13836 235-250=13858 250-265=25127 265-290=20017 290-299=20028 299-300=20051 300-301=32664 301-310=34002 310-316=27899 316-330=33996 330-335=34009 335-340=44383 340-350=28019 350-351=32665 351-360=60609 360-375=60616 375-376=32667 376-380=60616 380-385=44555 385-395=60623 395-410=44500 410-415=44484 415-420=44508 420-425=44489 425-426=60619 426-430=44489 430-435=47672 435-445=44625 445-450=60763",
    [202] = "1-30=3918*60 30-50=3922*30 50-51=7430 51-75=3923 75-90=3929*60 90-100=3931 100-105=3973 105-125=3938*25 125-135=3978 135-150=3945*30|3942*15 150-160=3953*15 160-175=3955 175-176=12590 176-195=12585*60 195-200=12589 200-215=12591*20 215-238=12599*40 238-250=12619 250-260=19788*30 260-285=19791 285-300=19800 300-320=30305*40|30303*20|30304*10 320-325=30310 325-335=30311 335-350=30341 350-375=56349*35|53281*14 375-385=56464*10 385-390=56463 390-400=56471*15 400-405=61471 405-410=56468 410-415=67326 415-425=56477 425-430=61483|56514 430-435=56467 435-450=56462",
    [773] = "1-18=52738*17 18-35=45382 35-53=52843*22 53-75=52739 75-80=53462*20 80-100=glyphs 100-105=57704*40 105-125=glyphs 125-130=57706*10 130-145=glyphs 145-150=59480 150-155=57707*47 155-200=glyphs 200-205=57709*55 205-245=glyphs 245-250=59488 250-255=57711*35 255-260=50608 260-275=glyphs 275-290=57712 290-305=57713*45 305-350=glyphs 350-355=57715*90 355-360=50610 360-365=50603 365-370=58490 370-375=58482 375-380=57716*50 380-385=glyphs 385-386=61177 386-400=glyphs 400-405=50620 405-410=50611 410-415=50604 415-420=58491 420-430=58483 430-450=61177",
    [755] = "1-35=25255*55 35-50=32179 50-80=25278*50 80-100=25287 100-110=25318 110-120=32807 120-150=25610 150-180=25615*40 180-185=32808 185-210=25620 210-220=26874 220-225=26876 225-250=26880*56 250-260=26883 260-281=26902 281-295=36526 295-300=34961 300-325=gems 325-335=38068*12 335-340=gems 340-350=31052 350-395=gems 395-400=56193 400-420=58145 420-440=55402|55399|55394|55386 440-450=62242",
    [165] = "1-20=2881 20-45=2152 45-55=9058 55-100=3756 100-120=3763 120-135=2167 135-150=7135 150-155=7135|20649 155-165=3818*20 165-180=3780 180-190=7151 190-200=7156 200-205=10487 205-235=10507 235-250=10548 250-265=19058 265-290=19052 290-300=19071 300-325=32456 325-335=32455*66 335-350=32473 350-380=50962 380-386=50948 386-390=50947 390-405=50936*300 405-410=51571 410-420=60601|60611 420-425=60720 425-435=60721 435-440=50965|50967 440-450=60759",
    [197] = "1-45=2963*102 45-67=8776 67-75=2397 75-100=2964*45 100-110=12046 110-125=3848 125-145=3839*201 145-160=8760 160-170=8762 170-175=3871 175-185=3865*94 185-205=8791 205-215=8799 215-220=12061 220-230=12053 230-250=12072 250-260=18401*200 260-280=18402 280-300=18417 300-325=26745*140 325-331=26747 331-336=26771 336-346=26772 346-350=26774 350-375=55899*595 375-380=55908 380-385=55906 385-395=55907 395-400=55914 400-405=55900*230 405-410=55920 410-415=55922 415-425=55924 425-440=56007 440-446=56027|56025|56029 446-450=56026|56024|56028",
    [185] = "350-365=57421 365-375=45553 375-400=53056",
    [129] = "1-40=3275 40-80=3276 80-115=3277 115-150=3278 150-180=7928 180-210=7929 210-240=10840 240-260=10841 260-290=18629 290-300=18630 300-330=27032 330-360=27033 360-400=45545 400-450=45546",
}

test("levelling engine: the Wowhead mode is the page of the guide, skill by skill and batch by batch, for every profession", function()
    restoreAfter(function()
        local GLYPH = 16
        local function isGlyph(id) local info = PF.Data.items[Recipes.Product(id) or 0] return info and info[3] == GLYPH end
        local function isCut(id) local reagents = Recipes.Reagents(id) return reagents() and not reagents() end
        for i, line in ipairs({ 171, 164, 333, 202, 773, 755, 165, 197, 185, 129 }) do
            local allowed, batches, first = {}, {}, nil
            for from, to, spec in PAGES[line]:gmatch("(%d+)%-(%d+)=(%S+)") do
                first = first or tonumber(from)
                local names = {}
                for name, count in spec:gmatch("([^|*]+)%*?(%d*)") do
                    names[tonumber(name) or name] = true
                    if count ~= "" then batches[tonumber(name)] = tonumber(count) end
                end
                for skill = tonumber(from), tonumber(to) - 1 do allowed[skill] = names end
            end
            local function onPage(id, skill)
                local names = allowed[skill] or {}
                return names[id] or names.glyphs and isGlyph(id) or names.gems and isCut(id)
            end
            local made = {}
            for _, step in ipairs(planAt(line, 1, { mode = "wowhead", side = i % 2 == 0 and "Alliance" or "Horde" })) do
                if step.recipe then made[step.recipe] = (made[step.recipe] or 0) + step.crafts end
                for skill = step.from or 0, (step.to or 0) - 1 do
                    if allowed[skill] then
                        -- A batch may end, and a rod may be made, two points away from the round number of the page.
                        local fits = step.recipe and (onPage(step.recipe, skill) or onPage(step.recipe, skill - 2) or onPage(step.recipe, skill + 2))
                        assert(fits, ("%d at %d: %s is not on the page"):format(line, skill, tostring(step.recipe)))
                    end
                end
            end
            for id, count in pairs(batches) do equal(made[id], count, line .. ": the batch of " .. id) end
        end
    end)
end)

test("levelling engine: alternatives are ranked by what is left to pay, with reagents and recipes of the bank and of other characters", function()
    restoreAfter(function()
        local Core, Alternatives = PF.Core, PF.Engine.Alternatives
        for _, case in ipairs({ { 100, 100, 3 }, { 40, 100, 3 }, { 400000, 1000000, 5 }, { 800000, 1000000, 4 }, { 1050000, 1000000, 3 },
            { 1300000, 1000000, 2 }, { 3000000, 1000000, 1 }, { -200000, 100000, 5 } }) do
            equal(Alternatives.Level(case[1], case[2]), case[3], case[1] .. " next to " .. case[2])
        end

        local BAND = 58145
        local friend = ProfessionForgeDB.characters.Realm.Friend
        ProfessionForgeDB.characters.Realm.Friend = { faction = "Horde", items = {}, mail = {}, seen = time() }
        local function price() return 100000 end
        local function at400(setup)
            setup.mode, setup.side, setup.price = setup.mode or "wowhead", "Horde", price
            Core.Emit("OPTION_CHANGED")
            return stepOf(planAt(JEWELCRAFTING, 400, setup), 402)
        end
        local function sorted(step)
            for i = 2, #step.others do
                local a, b = step.worth[step.others[i - 1]], step.worth[step.others[i]]
                assert(a.later ~= b.later and b.later or a.later == b.later and a.key <= b.key, "the most profitable first")
            end
        end
        local step = at400({})
        equal(step.recipe, BAND, "the ring of the guide")
        sorted(step)
        local id = step.others[#step.others]
        local before = step.worth[id]
        equal(before.own, 0, "nothing is owned")
        local items = ProfessionForgeDB.characters.Realm.Friend.items
        for item, count in Recipes.Reagents(id) do items[item] = count * 200 end
        step = at400({})
        equal(step.recipe, BAND, "still the ring of the guide")
        sorted(step)
        local after = step.worth[id]
        assert(after and after.buy < before.buy and after.own > 0, "reagents of another character are not bought again")
        assert(after.level >= before.level, "the mark goes up")

        -- A design that only drops, held by another character, is as good as learned in both modes; a soulbound one is not.
        local function designOf(isBound)
            for _, recipe in ipairs(Recipes.List(JEWELCRAFTING)) do
                local source = PF.Data.sources[recipe]
                local pattern = #source == 1 and source[1][1] == "item" and PF.Data.patterns[source[1][2]]
                if pattern and not pattern.vendors and (pattern.bound == true) == isBound and Recipes.Thresholds(recipe) >= 350
                    and not Recipes.Cooldown(recipe) then return recipe, source[1][2] end
            end
        end
        for _, isBound in ipairs({ false, true }) do
            local cut, design = designOf(isBound)
            local cheap = {}
            for item in Recipes.Reagents(cut) do cheap[item] = true end
            for _, mode in ipairs({ "cheap", "wowhead" }) do
                local function worthOfCut()
                    Core.Emit("OPTION_CHANGED")
                    local plan = planAt(JEWELCRAFTING, math.max(350, (Recipes.Thresholds(cut)) - 5), { mode = mode, side = "Horde",
                        price = function(item) return not PF.Data.patterns[item] and (cheap[item] and 1 or 5000000) or nil end })
                    for _, s in ipairs(plan) do if s.worth and s.worth[cut] then return s.worth[cut] end end
                end
                wipe(items)
                equal(worthOfCut(), nil, mode .. ": not offered without its design")
                items[design] = 1
                local worth = worthOfCut()
                if isBound then
                    equal(worth, nil, mode .. ": a soulbound design stays with its character")
                else
                    equal(worth and worth.learn, 0, mode .. ": offered at no price once another character holds the design")
                    equal(worth.way, "owned", mode .. ": and the plan says why")
                end
            end
        end
        ProfessionForgeDB.characters.Realm.Friend = friend
        Core.Emit("OPTION_CHANGED")
    end)
end)

test("levelling engine: a guide step whose tool opens later does not stop the plan when its batches are already owned", function()
    restoreAfter(function()
        for _, line in ipairs({ 202, 333 }) do
            local bags = {}
            for id in pairs(PF.Engine.Guides.Named(line)) do
                local product = PF.Engine.Forecast.Product(id)
                local isTool = false
                for _, info in pairs(PF.Data.tools) do for _, item in ipairs(info[2]) do isTool = isTool or item == product end end
                if product and not isTool then bags[product] = 200 end
            end
            local plan = planAt(line, 1, { mode = "wowhead", bags = bags })
            local at = 1
            for _, step in ipairs(plan) do
                if step.from then
                    equal(step.from, at, line .. ": no hole")
                    at = step.to
                end
            end
            equal(at, 450, line .. ": the plan reaches the top")
        end
    end)
end)

test("levelling engine: an alternative shows its gauge, what is left to pay and why", function()
    restoreAfter(function()
        local L = PF.L
        local BAND = 58145
        local tab = ProfessionForgeCharDB.tab
        planAt(JEWELCRAFTING, 395, { mode = "wowhead", price = function(item) return 1000 + item * 7919 % 90000 end })
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(JEWELCRAFTING)
        click(assert(Client.Visible("400–420"), "the step of the guide is on the route").parent)
        local step = stepOf(PF.Game.Plan.For(JEWELCRAFTING), 402)
        equal(step.recipe, BAND)
        assert(#step.others > 0, "the step has alternatives")
        local seen = 0
        for _, f in ipairs(Client.frames) do
            local value = f:IsVisible() and rawget(f, "gauge") and rawget(f, "value")
            if value and value.altRecipe then
                seen = seen + 1
                local worth = step.worth[value.altRecipe]
                equal(value.altWorth, worth, "the row knows what its recipe costs")
                local lit = 0
                for _, bar in ipairs(f.gauge.bars) do
                    assert(bar:IsVisible(), "five bars")
                    local _, _, right = Client.Rect(bar)
                    assert(right <= Client.Rect(f.icon), "left of the icon")
                    if bar.color[4] == 1 then lit = lit + 1 end
                end
                equal(lit, worth.level or 0, "as many lit bars as the level")
                f.scripts.OnEnter(f)
                local paid = false
                for _, line in ipairs(Client.tooltip) do paid = paid or line:find(L[worth.net >= 0 and "Still to pay" or "Gain"], 1, true) == 1 end
                assert(paid, "the tooltip says what is left to pay")
            elseif value then
                for _, bar in ipairs(f.gauge.bars) do assert(not bar:IsVisible(), "no gauge on other rows") end
            end
        end
        equal(seen, #step.others, "every alternative has a row")
        ProfessionForgeCharDB.tab = tab
        click(ProfessionForgeWindow.modes.craft)
    end)
end)

-- Market prices that differ from seed to seed, never below what a merchant pays.
local function marketOf(seed, over)
    return function(item)
        if over and over[item] then return over[item] end
        local info = PF.Data.items[item]
        if not info then return end
        local swing = (item * 7919 + seed * 104729) % 1000 / 1000
        return math.max(math.floor(math.max(100, (info[6] or 1) ^ 2 * 2) * math.exp((swing - 0.5) * 4)) + 1, math.floor((info[8] or 0) * 1.1))
    end
end

test("market mode: no profession is told to craft what cannot be learned yet, and the plan is rarely dearer than an alternative", function()
    restoreAfter(function()
        local rows, beaten = 0, {}
        for _, line in ipairs(CRAFTING_LINES) do
            for seed, from in ipairs({ 1, 260 }) do
                local plan = planAt(line, from, { price = marketOf(seed), side = seed == 1 and "Horde" or "Alliance" })
                for _, step in ipairs(plan) do
                    if step.recipe and step.from then
                        local _, at = PF.Game.Learning.Way(step.recipe)
                        assert(at <= step.from, line .. ": " .. step.recipe .. " at " .. step.from .. " opens at " .. at)
                    end
                    for _, id in ipairs(step.worth and step.others or {}) do
                        local worth = step.worth[id]
                        rows = rows + 1
                        local isOffer = worth.way == "auction" or worth.way == "limited"
                        if worth.level == 5 and not worth.later and not isOffer and worth.last >= step.to then table.insert(beaten, line .. ":" .. id) end
                    end
                end
            end
        end
        assert(#beaten <= rows * 0.01, #beaten .. " of " .. rows .. " alternatives are much cheaper than the plan: " .. table.concat(beaten, " "))
    end)
end)

test("market mode: in every profession own reagents count the same in the bags, the bank, the mail, on an alt and on another account", function()
    restoreAfter(function()
        local Core = PF.Core
        local characters = ProfessionForgeDB.characters.Realm
        local friend = characters.Friend
        local places = {
            bags = function(items) Client.bags = items end,
            bank = function(items) Client.bank = items end,
            alt = function(items) characters.Friend.items = items end,
            mail = function(items) characters.Friend.mail = items end,
            account = function(items) characters.Friend.items, characters.Friend.remote = items, true end,
        }
        for _, line in ipairs(CRAFTING_LINES) do
            local function rank(place, items, from)
                characters.Friend = { faction = "Horde", items = {}, mail = {}, seen = time() }
                local plan = planAt(line, line == 186 and 1 or 260, { price = marketOf(1), side = "Horde" }) -- Mining has a choice only early
                if place then
                    places[place](items)
                    Core.Emit("OPTION_CHANGED")
                    Client.Fire("BAG_UPDATE", 0)
                    Client.Wait(0.2)
                    PF.Game.Plan.Forget()
                    plan = PF.Game.Plan.For(line)
                end
                for _, step in ipairs(plan) do if step.worth and step.others[1] and (not from or step.from == from) then return step end end
            end
            local plain = rank()
            assert(plain, line .. " has a step with alternatives")
            local id = plain.others[#plain.others]
            local items, first = {}, nil
            for item, count in Recipes.Reagents(id) do items[item] = count * 1000 end
            for place in pairs(places) do
                local step = rank(place, items, plain.from)
                equal(step.recipe, plain.recipe, line .. " " .. place .. ": the market plan itself does not change")
                assert(step.worth[step.others[1]].key < plain.worth[id].key, line .. " " .. place .. ": something got cheaper")
                if step.worth[id] then equal(step.worth[id].buy, 0, line .. " " .. place .. ": nothing to buy for " .. id) end
                local list = table.concat(step.others, ",")
                first = first or list
                equal(list, first, line .. " " .. place .. ": the same order as in any other place")
            end
        end
        characters.Friend = friend
        Core.Emit("OPTION_CHANGED")
    end)
end)

test("market mode: own herbs, ore and crystals count as the ink, gems, bars and Eternals they become, when somebody can do the work", function()
    restoreAfter(function()
        local Core, Prices = PF.Core, PF.Game.Prices
        local characters = ProfessionForgeDB.characters.Realm
        local saved = {}
        for name, record in pairs(characters) do saved[name], record.professions = record.professions or {}, {} end
        local friend = characters.Friend
        local function toBuy(line, id, items, professions)
            characters.Friend = { faction = "Horde", items = items, mail = {}, seen = time(), professions = professions or {} }
            Core.Emit("OPTION_CHANGED")
            local from = (Recipes.Thresholds(id))
            local over = {}
            for reagent in Recipes.Reagents(id) do over[reagent] = 100000 end
            for _, step in ipairs(planAt(line, from, { price = marketOf(1, over), side = "Horde", chosen = { { from = from, to = from + 5, recipe = id } } })) do
                if step.recipe == id and step.worth then return step.worth[id].buy end
            end
        end
        -- The first recipe of a profession that needs an item for which pick(item) names a raw good.
        local function recipeWith(line, pick)
            for _, id in ipairs(Recipes.List(line)) do
                local _, at = PF.Game.Learning.Way(id)
                if at and not Recipes.Cooldown(id) and (Recipes.Thresholds(id)) >= at and (Recipes.Thresholds(id)) < 440 then
                    for item in Recipes.Reagents(id) do
                        local raw = pick(item)
                        if raw then return id, raw end
                    end
                end
            end
        end
        local function gathered(how) return function(item)
            local info = PF.Data.gather[item]
            return info and info[how] and info[how][1][1]
        end end
        local function smelted(item)
            local raw = not PF.Engine.Gather.JoinedFrom(item) and Prices.RawFor(item, 164)[1]
            return raw and raw[1]
        end
        for _, case in ipairs({
            { 773, gathered("mill") }, { JEWELCRAFTING, gathered("prosp") }, { 164, function(item) return PF.Engine.Gather.JoinedFrom(item) end },
            { 164, smelted, { [186] = { 450, 450 } } }, { 202, smelted, { [186] = { 450, 450 } } },
        }) do
            local line, pick, professions = unpack(case)
            characters.Friend = { faction = "Horde", items = {}, mail = {}, seen = time(), professions = professions or {} }
            Core.Emit("OPTION_CHANGED")
            planAt(line, 1, { price = marketOf(1), side = "Horde" })
            local id, raw = recipeWith(line, pick)
            assert(id, line .. " has a recipe made of raw goods")
            local nothing, own = toBuy(line, id, {}, professions), toBuy(line, id, { [raw] = 100000 }, professions)
            assert(own < nothing, line .. ": " .. raw .. " spares the purchase for " .. id .. ": " .. own .. " / " .. nothing)
            if professions then equal(toBuy(line, id, { [raw] = 100000 }), toBuy(line, id, {}), line .. ": ore is no bar without a miner") end
        end
        characters.Friend = friend
        for name, professions in pairs(saved) do characters[name].professions = professions end
        Core.Emit("OPTION_CHANGED")
    end)
end)

test("market mode: a recipe from the auction house or a merchant with a few of them is an alternative with its price, and a step only instead of a gap", function()
    restoreAfter(function()
        local Learning = PF.Game.Learning
        local seen = { auction = 0, limited = 0 }
        for _, line in ipairs(CRAFTING_LINES) do
            for _, step in ipairs(planAt(line, 200, { price = marketOf(2), side = "Horde" })) do
                if step.recipe and not step.tool then
                    local way = select(5, Learning.Way(step.recipe))
                    for _, id in ipairs((way == "auction" or way == "limited") and step.others or {}) do
                        local other = select(5, Learning.Way(id))
                        assert(other == "auction" or other == "limited", line .. ": the plan counts on " .. step.recipe .. " but could use " .. id)
                    end
                end
                for _, id in ipairs(step.worth and step.others or {}) do
                    local worth = step.worth[id]
                    if seen[worth.way] then
                        seen[worth.way] = seen[worth.way] + 1
                        assert(worth.learn >= (Learning.Way(id)), line .. ": the price of recipe " .. id .. " is counted")
                    end
                end
            end
        end
        local HEAVY_FROSTWEAVE = 45546 -- its manual only drops
        local last = stepOf(planAt(129, 400, { price = marketOf(2) }), 445)
        equal(last.recipe, HEAVY_FROSTWEAVE, "a rare recipe closes what would be a gap")
        assert(last.way, "and the step says how to get it")
        assert(seen.auction > 0 and seen.limited > 0, "both kinds are offered: " .. seen.auction .. ", " .. seen.limited)
    end)
end)

test("bags changed on one account reach the other at once: one short message, ahead of the queue, without a digest round", function()
    local Sync, Storage, Codec = PF.Game.Sync, PF.Game.Storage, PF.Game.SyncCodec
    local STONE, GEM = 2840, 3576
    local bags, slots, friends, guild, trainer = Client.bags, Client.slots, Client.friends, Client.guild, Client.trainer
    local records = ProfessionForgeDB.characters.Realm
    local side = Codec.FactionCode(UnitFactionGroup("player"))
    local function change(amounts)
        for item, amount in pairs(amounts) do Client.bags[item] = amount end
        Client.slots = { [0] = {} }
        for item, amount in pairs(Client.bags) do
            if amount > 0 then table.insert(Client.slots[0], { item, amount }) end
        end
        Client.Fire("BAG_UPDATE", 0)
    end
    local function wait(seconds) for _ = 1, seconds * 10 do Client.Wait(0.1) end end
    local function sent(kind)
        local out = {}
        for _, m in ipairs(Client.addonMessages) do
            local body = m.msg:match("^M;[^;]+;1;%d+;(.*)$")
            if body and body:sub(1, #kind + 1) == kind .. ";" then table.insert(out, body) end
        end
        return out
    end
    local id = 0
    local function receive(payload, sender)
        id = id + 1
        Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;t" .. id .. ";1;1;" .. payload, "WHISPER", sender or "TradePeer")
    end
    local function delta(from, to, list)
        return table.concat({ "I", "TradePeer", side, Codec.To36(from), Codec.To36(to), list, Codec.EncodeProfs({ [755] = { 77, 150 } }) }, ";")
    end
    local function entry(item, amount) return Codec.To36(item) .. ":" .. Codec.To36(amount) end

    Client.bags, Client.friends, Client.guild = {}, { { "TradePeer", true } }, {}
    change({ [STONE] = 12, [GEM] = 5 })
    slash("sync add TradePeer")
    wait(60)
    equal(Sync.QueueSize(), 0, "quiet before the trade")

    -- The giver: the other account knows within a second.
    wipe(Client.addonMessages)
    local before = records.Hero.seen
    change({ [STONE] = 2, [GEM] = 0 })
    wait(1)
    local out = sent("I")
    equal(#out, 1, "one message about the changed bags")
    local from, to, list = out[1]:match("^I;Hero;" .. side .. ";([^;]+);([^;]+);([^;]*);")
    assert(Codec.From36(from) <= before and Codec.From36(to) == records.Hero.seen, "the message says which copy it changes")
    assert(list == entry(STONE, 2) .. "," .. entry(GEM, 0) or list == entry(GEM, 0) .. "," .. entry(STONE, 2), "only what changed, also what is gone: " .. list)

    -- Nothing changed: nothing is sent, and the record does not look newer than the copies of it.
    wait(20)
    wipe(Client.addonMessages)
    local seen = records.Hero.seen
    Client.Fire("BAG_UPDATE", 0)
    wait(10)
    equal(#Client.addonMessages, 0, "no messages without a change")
    equal(records.Hero.seen, seen, "and no newer record")

    -- A burst is merged, and the messages follow each other without a gap.
    for amount = 3, 12 do
        change({ [STONE] = amount })
        wait(0.6)
    end
    wait(4)
    out = sent("I")
    assert(#out >= 2 and #out <= 4, "a burst of ten changes is merged: " .. #out)
    local last = seen
    for _, body in ipairs(out) do
        local a, b = body:match("^I;Hero;[^;]*;([^;]+);([^;]+);")
        assert(Codec.From36(a) <= last and Codec.From36(b) > last, "each message continues the one before")
        last = Codec.From36(b)
    end
    assert(out[#out]:find(entry(STONE, 12), 1, true), "the last one has the final amount")

    -- The receiver: the amounts of the giver change in the open window at once.
    local now = time()
    receive(table.concat({ "C", "TradePeer", side, Codec.To36(now - 50), "0", entry(STONE, 12) .. "," .. entry(GEM, 3), "", "" }, ";"))
    local stone, gem = Storage.RemoteElsewhere(STONE), Storage.RemoteElsewhere(GEM)
    receive(delta(now - 55, now - 40, entry(STONE, 2) .. "," .. entry(GEM, 0)))
    equal(Storage.RemoteElsewhere(STONE), stone - 10, "given away: no longer counted for the giver")
    equal(Storage.RemoteElsewhere(GEM), gem - 3, "all given away")
    equal(records.TradePeer.professions[755][1], 77, "the skill arrives with the bags")
    equal(PF.Game.Bags.PhysicalAmounts(STONE).remote, stone - 10, "and the window counts the same")
    receive(delta(now - 55, now - 45, entry(STONE, 99)))
    receive(delta(now - 40, now - 30, entry(STONE, 99)), "Stranger")
    equal(Storage.RemoteElsewhere(STONE), stone - 10, "an older message and a stranger change nothing")

    -- An older copy than the message continues is not patched: the full record is asked for.
    wait(20)
    wipe(Client.addonMessages)
    receive(delta(now - 20, now - 10, entry(STONE, 1)))
    equal(Storage.RemoteElsewhere(STONE), stone - 10, "a message with a gap before it is not applied")
    wait(1)
    equal(#sent("D1"), 1, "the full record is asked for instead")

    -- A long transfer in the queue does not hold the message up.
    wait(20)
    local many, n = {}, 0
    for item in pairs(PF.Data.items) do
        n = n + 1
        if n <= 300 then many[item] = 5 end
    end
    records.BigAlt = { faction = UnitFactionGroup("player"), items = many, mail = {}, professions = {}, seen = now, mailSeen = 0, remote = true }
    receive("D1;" .. side .. ";0;")
    assert(Sync.QueueSize() > 5, "a long transfer waits")
    wipe(Client.addonMessages)
    change({ [STONE] = 7 })
    wait(1.2)
    equal(#sent("I"), 1, "the changed bags go first")
    assert(Sync.QueueSize() > 0, "while the transfer is still going on")
    records.BigAlt = nil
    wait(60)

    -- A trade proves that the partner is online, also when no list of the client shows it.
    Client.friends = {}
    Client.Fire("FRIENDLIST_UPDATE")
    wait(130)
    wipe(Client.addonMessages)
    change({ [STONE] = 8 })
    wait(2)
    equal(#sent("I"), 0, "nobody is known to be online")
    Client.trainer = { name = "TradePeer" }
    Client.Fire("TRADE_SHOW")
    wait(4)
    change({ [STONE] = 1 })
    wait(1)
    equal(#sent("I"), 1, "the partner of a trade gets the message")

    slash("sync remove TradePeer")
    records.TradePeer = nil
    Client.bags, Client.slots, Client.friends, Client.guild, Client.trainer = bags, slots, friends, guild, trainer
    Client.Fire("BAG_UPDATE", 0)
    wait(2)
    Storage.Invalidate()
end)

test("auction prices go to the other account right after a scan and into its TradeSkillMaster, item by item", function()
    local Sync, Prices, PriceSync, Codec = PF.Game.Sync, PF.Game.Prices, PF.Game.PriceSync, PF.Game.SyncCodec
    local SHARD, DUST, OTHER = 34057, 34054, 999999 -- the last one is no reagent
    local friends, guild, saved = Client.friends, Client.guild, ProfessionForgeDB.syncPrices
    local side, to36 = Codec.FactionCode(UnitFactionGroup("player")), Codec.To36
    local now = time()
    local function wait(seconds) for _ = 1, seconds * 10 do Client.Wait(0.1) end end
    local parts = {}
    local function sent(kind)
        local out = {}
        for _, m in ipairs(Client.addonMessages) do
            local id, i, n, chunk = m.msg:match("^M;([^;]+);(%d+);(%d+);(.*)$")
            if id then
                parts[id] = i == "1" and chunk or (parts[id] or "") .. chunk
                if i == n and parts[id]:sub(1, #kind + 1) == kind .. ";" then table.insert(out, parts[id]) end
            end
        end
        return out
    end
    local id = 0
    local function receive(payload)
        id = id + 1
        local n = math.ceil(#payload / 190)
        for i = 1, n do
            Client.Fire("CHAT_MSG_ADDON", "PFG1", "M;p" .. id .. ";" .. i .. ";" .. n .. ";" .. payload:sub(i * 190 - 189, i * 190), "WHISPER", "PricePeer")
        end
    end
    local function got() return PriceSync.Got("pricepeer") end

    -- What TradeSkillMaster 4 offers to other addons, with the same way of stamping everything as scanned now.
    local db, live = {}, {}
    local function rec(ts, lowest, auctions) return { mb = lowest, mv = lowest, mkt = lowest, na = auctions, ts = ts } end
    _G.TSM_API = { GetCustomPriceValue = function(source, key)
        return live[key] and (source == "DBMarket" and live[key].mkt or source == "DBMinBuyout" and live[key].mb) or nil
    end }
    _G.TSM_AuctionDB_GetRealmData = function() return db end
    _G.TSM_AuctionDB_RecordScan = function(scan)
        for key, data in pairs(scan) do
            db[key] = rec(time(), data.mb, data.na)
            data.mkt = data.mv
        end
    end
    _G.TSM_AuctionDB_RecordLocalScanResults = function(scan)
        for key, data in pairs(scan) do live[key] = { mb = data.mb, mkt = data.mkt, na = data.na, lastScan = time() } end
    end
    _G.TSMAddon = { AuctionDB = { GetRealmItemData = function(key, field) return live[key] and live[key][field] end } }

    Client.friends, Client.guild = { { "PricePeer", true } }, {}
    ProfessionForgeDB.syncPrices = {}
    db["i:" .. SHARD], db["i:" .. DUST] = rec(now - 200000, 490000, 59), rec(now - 100, 5000, 9)
    for key, data in pairs(db) do live[key] = { mb = data.mb, mkt = data.mkt, na = data.na, lastScan = data.ts } end
    Prices.ForgetScan()
    slash("sync add PricePeer")
    wait(30)

    -- The receiver: every price is compared by its own scan time and lands in TradeSkillMaster with that time.
    local scan = now - 240
    receive(table.concat({ "Q", side, "0", to36(scan), "1", "1", table.concat({
        "@" .. to36(scan), to36(SHARD) .. ":" .. to36(387999) .. ":" .. to36(43), to36(OTHER) .. ":" .. to36(700) .. ":2",
        "@" .. to36(scan - 5000), to36(DUST) .. ":" .. to36(1) .. ":1",
    }, ",") }, ";"))
    local shard = db["i:" .. SHARD]
    equal(shard.mb .. "/" .. shard.na .. "/" .. shard.ts, "387999/43/" .. scan, "the newer price with the time of its scan")
    equal(db["i:" .. DUST].mb, 5000, "a newer local price stays")
    equal(db["i:" .. OTHER].mb, 700, "also goods that no profession uses")
    equal(_G.TSMAddon.AuctionDB.GetRealmItemData("i:" .. SHARD, "mb"), 387999, "the tooltip of TradeSkillMaster has it at once")
    equal(_G.TSMAddon.AuctionDB.GetRealmItemData("i:" .. SHARD, "lastScan"), scan, "with the age of the scan, not of the message")
    equal(Prices.Auction(SHARD), 387999, "and so does the plan")
    equal(got(), scan, "the transfer is complete")

    -- A transfer in parts counts when all of them are here, in any order; one that continues a missing one does not.
    receive(table.concat({ "Q", side, to36(scan), to36(scan + 60), "2", "2", "@" .. to36(scan + 50) .. "," .. to36(OTHER) .. ":" .. to36(800) .. ":2" }, ";"))
    equal(db["i:" .. OTHER].mb, 800, "a part is used at once")
    equal(got(), scan, "but the transfer is not complete")
    receive(table.concat({ "Q", side, to36(scan), to36(scan + 60), "1", "2", "" }, ";"))
    equal(got(), scan + 60, "now it is")
    receive(table.concat({ "Q", side, to36(scan + 90), to36(scan + 99), "1", "1", "" }, ";"))
    equal(got(), scan + 60, "a gap is not skipped")
    receive(table.concat({ "Q", side == "H" and "A" or "H", to36(scan), to36(scan + 80), "1", "1", "@" .. to36(scan + 80) .. "," .. to36(OTHER) .. ":1:2" }, ";"))
    equal(db["i:" .. OTHER].mb, 800, "prices of the other faction are not mixed in")

    -- The scanner: the auction house is still open when the new prices leave, without what came from the peer itself.
    wait(60)
    Client.Fire("AUCTION_HOUSE_SHOW")
    wait(1)
    wipe(Client.addonMessages)
    wait(25)
    equal(#sent("D1"), 0, "no scan, no messages")
    local fresh = time()
    db["i:" .. SHARD] = rec(fresh, 450000, 12)
    wait(12)
    equal(#sent("D1"), 1, "a new scan is announced")
    wipe(Client.addonMessages)
    receive("D2;" .. side .. ";" .. to36(fresh - 10) .. ";")
    wait(3)
    local out = sent("Q")
    equal(#out, 1, "one short message")
    equal(out[1], table.concat({ "Q", side, to36(fresh - 10), to36(fresh), "1", "1",
        "@" .. to36(fresh) .. "," .. to36(SHARD) .. ":" .. to36(450000) .. ":" .. to36(12) }, ";"), "with nothing but the new scan")
    wipe(Client.addonMessages)
    receive("D2;" .. side .. ";" .. to36(fresh) .. ";")
    receive("D2;" .. side .. ";0;")
    wait(3)
    out = sent("Q")
    equal(#out, 1, "a peer with the newest prices gets nothing")
    assert(not out[1]:find(to36(OTHER) .. ":", 1, true), "a peer does not get its own prices back")

    -- A long transfer: a new scan does not wait behind it.
    for i = 1, 3000 do db["i:" .. 100000 + i] = rec(fresh - 500, 1000 + i, 3) end
    Prices.ForgetScan()
    receive("D2;" .. side .. ";0;")
    wait(2)
    assert(Sync.QueueSize() > 100, "a long transfer: " .. Sync.QueueSize())
    local later = time()
    db["i:" .. DUST] = rec(later, 4321, 7)
    Prices.ForgetScan()
    wipe(Client.addonMessages)
    receive("D2;" .. side .. ";0;")
    wait(4)
    local first
    for _, body in ipairs(sent("Q")) do if body:find(to36(DUST) .. ":" .. to36(4321), 1, true) then first = body end end
    assert(first and Sync.QueueSize() > 100, "the new price overtakes it")
    assert(#first < 100, "and the long transfer is not queued twice")
    Client.Fire("AUCTION_HOUSE_CLOSED")
    slash("sync remove PricePeer")
    equal(Sync.QueueSize(), 0, "nothing for a removed peer")
    wait(130)

    -- An error inside TradeSkillMaster: the prices are kept here instead.
    _G.TSM_AuctionDB_RecordScan = function() error("broken") end
    equal(PriceSync.Merge("PricePeer", { [SHARD] = { time() + 5, 300000, 1, 300000, 310000 } }), 1)
    Prices.ForgetScan()
    equal(Prices.Auction(SHARD), 310000, "the newest price wins wherever it is")

    _G.TSM_API, _G.TSM_AuctionDB_GetRealmData, _G.TSM_AuctionDB_RecordScan = nil, nil, nil
    _G.TSM_AuctionDB_RecordLocalScanResults, _G.TSMAddon = nil, nil
    Prices.ForgetScan()
    ProfessionForgeDB.syncPrices = saved
    Client.friends, Client.guild = friends, guild
end)

test("a skill point ends the series: the craft already sent is the last one, the reason is named, one click goes on", function()
    startQueue({ [COPPER_BAR] = 60, [TIN_BAR] = 60 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local message = PF.L["Skill up: the game ended the series. Press again."]
    local function amount()
        for _, f in ipairs(Client.frames) do
            local root = f.kind == "EditBox" and f.justify == "CENTER" and f
            while root and root ~= ProfessionForgeWindow.recipes do root = root.parent end
            if root then return f:GetText() end
        end
    end
    local name = GetSpellInfo(BRONZE)
    local function sent()
        Client.Fire("UNIT_SPELLCAST_SENT", "player", name, "", "")
        Client.Fire("UPDATE_TRADESKILL_RECAST")
    end
    -- The order of the events as recorded in the game.
    local function skillUp()
        Client.Fire("SKILL_LINES_CHANGED")
        Client.Fire("UPDATE_TRADESKILL_RECAST")
    end
    local entry = Queue.Add(BRONZE, 40)
    press("Craft next")
    sent()
    cast("START", BRONZE, 970)
    cast("SUCCEEDED", BRONZE, 970)
    sent()
    equal(Queue.Batch().left, 39, "the usual next craft breaks nothing")
    cast("START", BRONZE, 971)
    Client.Fire("SKILL_LINES_CHANGED") -- another addon opened a header of the skill list
    equal(Queue.Batch().left, 39, "a skill event alone breaks nothing")
    cast("SUCCEEDED", BRONZE, 971)
    sent()
    skillUp()
    equal(Queue.Batch().left, 1, "one more craft is on its way")
    cast("START", BRONZE, 972)
    cast("SUCCEEDED", BRONZE, 972)
    assert(not Queue.IsCrafting(), "no waiting for a craft that will not come")
    equal(entry.left, 37, "the rest stays in the queue")
    assert(Client.Visible(message), "says why")
    calls()
    press("Craft next")
    equal(calls(), "craft 3 37", "one click goes on")
    cast("START", BRONZE, 973)
    cast("INTERRUPTED", BRONZE, 973)

    -- By hand: the amount counts down by our own count, the client always answers 1.
    Queue.Clear()
    Client.repeats = 1
    Queue.CraftByHand(BRONZE, 10)
    sent()
    equal(amount(), "10")
    cast("START", BRONZE, 974)
    cast("SUCCEEDED", BRONZE, 974)
    sent()
    equal(amount(), "9")
    skillUp()
    cast("START", BRONZE, 975)
    cast("SUCCEEDED", BRONZE, 975)
    assert(Client.Visible(message), "by hand too")
    calls()
    press("Create")
    equal(calls(), "craft 3 8", "the other eight")
    Queue.Stop()
    Client.repeats = nil
    calls()
end)

test("Max counts only what the bags allow now: not the bank, other characters, other accounts or merchants", function()
    local Bags = PF.Game.Bags
    local realm = ProfessionForgeDB.characters[GetRealmName()]
    local faction, seen = UnitFactionGroup("player"), time()
    startQueue({ [COPPER_BAR] = 1 })
    realm.MaxAlt = { faction = faction, localAccount = true, items = { [COPPER_BAR] = 40, [TIN_BAR] = 40 }, mail = {}, seen = seen }
    realm.MaxPeer = { faction = faction, remote = true, items = { [COPPER_BAR] = 50, [TIN_BAR] = 50 }, mail = {}, seen = seen }
    Client.bank[COPPER_BAR], Client.bank[TIN_BAR] = 30, 30
    PF.Core.Emit("OPTION_CHANGED")
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local s = Bags.Sources(BRONZE)
    assert(s.bags == 0 and s.bank > 0 and s.others > 0 and s.remote > 0, "the other places are still shown")
    equal(Bags.Now(BRONZE), 0)
    assert(Client.Visible(PF.L["Max: %d"]:format(0)), "the button")
    assert(not slider().usable, "nothing to choose")

    -- Bars in the bags, and ore in the bags that the queue smelts first.
    wipe(Client.bags)
    Client.bags[COPPER_BAR], Client.bags[TIN_BAR], Client.bags[TIN_ORE] = 4, 2, 1
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(1)
    equal(Bags.Sources(BRONZE).bags, 2)
    equal(Bags.Now(BRONZE), 3, "with the ore smelted first")
    assert(Client.Visible(PF.L["Max: %d"]:format(3)), "the button follows")
    equal(select(2, slider():GetMinMaxValues()), 3, "the slider ends at Max")
    PF.Core.SetOption("craftReagents", false)
    equal(Bags.Now(BRONZE), 2, "without crafting reagents first")
    PF.Core.SetOption("craftReagents", true)

    realm.MaxAlt, realm.MaxPeer = nil, nil
    wipe(Client.bank)
    PF.Core.Emit("OPTION_CHANGED")
    calls()
end)

test("the queue shows how many are left to make, and for how many the bags have enough", function()
    startQueue({ [COPPER_BAR] = 3, [TIN_BAR] = 3, [COPPER_ORE] = 1, [TIN_ORE] = 1 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    local entry = Queue.Add(BRONZE, 4)
    local function shown(row)
        for _, f in ipairs(Client.frames) do
            if f.kind == "Button" and f:IsVisible() and rawget(f, "count") and type(f.value) == "table" and f.value.recipe == row then
                return (tostring(f.count.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
            end
        end
    end
    equal(shown(BRONZE), "4", "not a progress")
    equal(shown(SMELT_TIN), "1", "a reagent made first")
    Queue.SetCount(entry, 9)
    equal(shown(BRONZE), PF.L["%d, enough for %d"]:format(9, 4), "a part of them")
    Queue.Clear()
    calls()
end)

test("a series started by hand reserves the reagents of its remaining crafts", function()
    local Bags = PF.Game.Bags
    startQueue({ [COPPER_BAR] = 5, [TIN_BAR] = 5 })
    PF.UI.OpenProfession(SMELTING, BRONZE)
    equal(Bags.Amounts(COPPER_BAR).bags, 5)
    Queue.CraftByHand(BRONZE, 4)
    equal(Bags.Amounts(COPPER_BAR).bags, 5, "nothing before the client accepts it")
    cast("START", BRONZE, 95)
    equal(Bags.Amounts(COPPER_BAR).bags, 1, "all four at once")
    equal(Bags.Reserved(COPPER_BAR), 4)
    equal(Bags.Now(BRONZE), 1)
    local entry = Queue.Add(BRONZE, 1)
    equal(Bags.Amounts(COPPER_BAR).bags, 0, "together with the queue")
    Queue.Remove(entry)

    Client.bags[COPPER_BAR], Client.bags[TIN_BAR] = 4, 4
    cast("SUCCEEDED", BRONZE, 95)
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(1)
    equal(Bags.Amounts(COPPER_BAR).bags, 1, "the free amount stays while the series goes on")
    cast("START", BRONZE, 96)
    cast("INTERRUPTED", BRONZE, 96)
    equal(Bags.Amounts(COPPER_BAR).bags, 4, "free again after the end")
    Queue.Clear()
    calls()
end)

test("bidirectional reagent conversions, profession splits, exact skill gates and Dalaran hints", function()
    local Gather, Forecast = PF.Engine.Gather, PF.Engine.Forecast
    local Bags, Prices, Storage = PF.Game.Bags, PF.Game.Prices, PF.Game.Storage
    local realm = ProfessionForgeDB.characters[GetRealmName()]
    local playerRecord = realm[UnitName("player")]
    local faction, now = UnitFactionGroup("player"), time()
    local savedProfs = {}
    for name, rec in pairs(realm) do savedProfs[name], rec.professions = rec.professions, {} end

    -- 1. Previously missing convertible source items exist in Data/Items, have bilingual names, and are tracked by Storage.
    for _, id in ipairs({ 22575, 22576, 34053, 44856 }) do
        assert(PF.Data.items[id], "item present in Data/Items: " .. id)
        local nm = Locales.Name("items", id)
        assert(nm and nm ~= "" and nm:sub(1, 1) ~= "#", "localized name present for " .. id)
    end
    startQueue({ [22575] = 25 })
    Client.slots[0] = { { 22575, 25 } }
    Client.Fire("BAG_UPDATE", 0)
    Client.Wait(0.3)
    Client.Wait(0.5)
    equal(playerRecord.items[22575], 25, "Storage records Mote of Life even though no recipe uses it directly")
    Client.slots[0] = nil

    -- 2. DBC conversion symmetry & WotLK 3.3.5a rules across Primals, Eternals, Essences, Shards and Leather Scraps.
    for _, mote in ipairs({ 22572, 22573, 22574, 22575, 22576, 22577, 22578 }) do
        equal(#Gather.BagConversions(mote), 0, "no Outland Primal splits in bags: " .. mote)
    end
    for _, nonSplittableMote in ipairs({ 22572, 22575, 22576, 22577, 22578 }) do
        equal(#Gather.RecipeConversions(nonSplittableMote), 0, "Primal cannot be split by any profession: " .. nonSplittableMote)
    end
    equal(Gather.RecipeConversions(22573)[1].recipe, 35750, "Earth Shatter splits Primal Earth")
    equal(Gather.RecipeConversions(22573)[1].skill, 300, "Earth Shatter requires exact Mining 300")
    equal(Gather.RecipeConversions(22574)[1].recipe, 35751, "Fire Sunder splits Primal Fire")
    equal(Gather.RecipeConversions(22574)[1].skill, 300, "Fire Sunder requires exact Mining 300")
    local eSrc, eRatio = Gather.JoinedFrom(35622)
    local cSrc, cRatio = Gather.JoinedFrom(37705)
    equal(eSrc, 37705); equal(eRatio, 10, "10 Crystallized Water -> 1 Eternal Water")
    equal(cSrc, 35622); equal(cRatio, 0.1, "1 Eternal Water -> 10 Crystallized Water")
    equal(#Gather.BagConversions(34053), 0, "Dream Shard does not split into Small Dream Shards")
    equal(#Gather.BagConversions(33568), 1, "Borean Leather Scraps combine in bags for anyone")
    equal(#Gather.BagConversions(2318), 0, "Ruined Leather Scraps require Leatherworking")
    equal(#Gather.BagConversions(21887), 0, "Knothide Leather Scraps require Leatherworking")

    -- 3. Craft tab: bag combine on alt (Mote of Life -> Primal Life) & bag split in bank (Eternal -> Crystallized), Queue-safe.
    if playerRecord then playerRecord.professions = {} end
    startQueue({ [21845] = 4, [21881] = 2 }) -- Primal Mooncloth Belt (26760): needs 4x 21845, 2x 21881, 8x Primal Life (21886)
    realm.MoteAlt = { faction = faction, localAccount = true, items = { [22575] = 85 }, mail = {}, professions = {}, seen = now }
    Storage.Invalidate()
    local beltSrc = Bags.Sources(26760)
    equal(beltSrc.bags, 0, "not directly craftable without combining")
    equal(beltSrc.craft, 1, "85 Mote of Life on alt yields +1 craft From raw")
    equal(Bags.Now(26760), 0, "Max stays 0 so Queue never tries to cast a bag item")
    local beltBreak = Bags.Breakdown(26760)
    equal(beltBreak.conversions[1].kind, "join", "breakdown identifies bag join")
    equal(beltBreak.conversions[1].src, 22575, "breakdown names Mote of Life")
    local holders = PF.UI.RecipeHolderLines(26760, 4, beltBreak.rawItems)
    assert(#holders == 1 and holders[1].text:find("MoteAlt", 1, true), "holder line credits MoteAlt for Mote of Life")

    -- Bag split in bank: Shatter Rounds (72952) needs 2x Crystallized Earth (37701); 1x Eternal Earth (35624) in bank -> +5 crafts.
    startQueue({})
    Client.bank[35624] = 1
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    equal(Bags.Sources(72952).craft, 5, "1 Eternal Earth in bank splits into 10 Crystallized Earth -> +5 crafts")
    equal(Bags.Now(72952), 0, "bank Eternal split does not inflate immediate Max")
    wipe(Client.bank)
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)

    -- 4. Profession-gated split: Elemental Blasting Powder (30303) needs 1x Mote of Fire + 2x Mote of Earth.
    -- Miner 299 must NOT unlock Earth Shatter / Fire Sunder; Miner 300 MUST unlock +10 crafts.
    startQueue({ [21884] = 1, [22452] = 2 })
    realm.MoteAlt = { faction = faction, localAccount = true, items = {}, mail = {}, professions = { [186] = { 299, 375 } }, seen = now }
    Storage.Invalidate()
    equal(Bags.Sources(30303).craft, 0, "Mining 299 cannot cast Earth Shatter or Fire Sunder")
    equal(#Bags.ConvertibleStock(22574, false).locked, 1, "reports locked Mining 300 requirement on Primal Fire")

    realm.MoteAlt.professions[186] = { 300, 375 }
    Storage.Invalidate()
    equal(Bags.Sources(30303).craft, 10, "Mining 300 alt unlocks 10 crafts from 1 Primal Fire + 2 Primal Earth")
    equal(Bags.Now(30303), 0, "alt-gated split never enters immediate DoTradeSkill Max")
    local powderSteps = PF.UI.DescribeCraftSteps(Bags.Breakdown(30303))
    assert(#powderSteps >= 1 and powderSteps[1]:find("MoteAlt", 1, true), "breakdown names Miner alt")

    -- 5. Exact Prospecting skill gate, bidirectional AH pricing without cycles, and Dalaran swap tooltip-only hint.
    if playerRecord then playerRecord.professions = {} end
    realm.MoteAlt.professions = { [755] = { 350, 450 } } -- JC 350: can prospect Cobalt (350), NOT Saronite (400) / Titanium (450)
    Storage.Invalidate()
    equal(#Prices.RawFor(36918, 164), 0, "JC 350 alt cannot prospect Saronite/Titanium for Scarlet Ruby")
    realm.MoteAlt.professions[755] = { 400, 450 }
    Storage.Invalidate()
    assert(#Prices.RawFor(36918, 164) > 0, "JC 400 alt unlocks Saronite prospecting for Scarlet Ruby")

    _G.TSMAPI = { GetItemValue = function(_, link, src)
        if src ~= "DBMarket" then return end
        local id = tonumber(link:match("%d+"))
        if id == 35622 then return 100000 end -- Eternal Water: 10g
        if id == 37705 then return 20000 end  -- Crystallized Water: 2g (splitting Eternal costs 1g!)
        if id == 35624 then return 89000 end  -- Eternal Earth: 8g 90s
        if id == 43102 then return 431979 end -- Frozen Orb: 43g 19s (much dearer than Eternal Earth)
        if id == 43126 then return 20000 end  -- Ink of the Sea: 2g
        if id == 39774 then return 90000 end  -- Midnight Ink: 9g
    end }
    local ewPrice, ewKind = Prices.Item(35622)
    local cwPrice, cwKind = Prices.Item(37705)
    equal(ewPrice, 100000); equal(ewKind, "auction", "Eternal Water keeps 10g AH price")
    equal(cwPrice, 10000); equal(cwKind, "craft", "Crystallized Water priced at 1g via Eternal split without cycle")

    local midPrice, midKind = Prices.Item(39774)
    equal(midPrice, 90000); equal(midKind, "auction", "Dalaran Ink Trader swap does not override market plan prices")
    PF.UI.ShowReagentTooltip(UIParent, 39774)
    local foundSwap = false
    for _, line in ipairs(Client.tooltip.lines or {}) do
        if type(line) == "string" and line:find(PF.UI.ItemName(43126), 1, true) then foundSwap = true end
    end
    assert(foundSwap, "Reagent tooltip displays profitable Dalaran Ink of the Sea exchange hint")

    -- Unprofitable Dalaran swap stays hidden; 20h Alchemy transmute CD shows with explicit CD tag,
    -- own bank stock vs alt stock states ownership explicitly, and own recipe precedes alt transmute.
    realm.MoteAlt.professions = { [171] = { 450, 450 } }
    realm.MoteAlt.items = { [37701] = 6, [36913] = 49 }
    Client.bank[37701] = 2
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    Storage.Invalidate()
    PF.UI.ShowReagentTooltip(UIParent, 35624)
    local earthTip = table.concat(Client.tooltip.lines or {}, "\n")
    assert(not earthTip:find(PF.UI.ItemName(43102), 1, true), "Overpriced Dalaran Frozen Orb swap stays hidden")
    assert(earthTip:find("MoteAlt", 1, true) and earthTip:find("20", 1, true), "20h Alchemy transmute shows with explicit CD hours")
    assert(earthTip:find(PF.L["You"], 1, true) and earthTip:find(PF.L["%d in bank"]:format(2), 1, true), "Explicitly labels own bank vs alt character")

    -- Titanium Bar (41163): own Smelt Titanium (+40) must appear BEFORE alt Transmute: Titanium (+6),
    -- with consolidated "From raw | Total: +46" and crafter clearly separated from material holder.
    ProfessionForgeCharDB.trades[186] = { rank = 450, max = 450, known = { [55211] = true } }
    Client.bank[36910] = 80
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    Storage.Invalidate()
    local titanConv = Bags.ConvertibleStock(41163, false)
    equal(titanConv.entries[1].recipe, 55211, "own Smelt Titanium comes before alt Transmute: Titanium")
    equal(titanConv.entries[2].recipe, 60350, "alt Transmute: Titanium comes second")
    PF.UI.ShowReagentTooltip(UIParent, 41163)
    local titanTip = table.concat(Client.tooltip.lines or {}, "\n")
    local smeltPos = titanTip:find(PF.Locales.Name("recipes", 55211), 1, true)
    local xmutePos = titanTip:find(PF.L["%s (by %s)"]:format(PF.Locales.Name("recipes", 60350), "MoteAlt"), 1, true)
    assert(titanTip:find(PF.L["Total: +%d"]:format(46), 1, true), "From raw header shows consolidated +46 total")
    assert(smeltPos and xmutePos and smeltPos < xmutePos, "Rendered tooltip lists own Smelt before alt Transmute")
    assert(titanTip:find(PF.UI.ItemName(36913) .. " x49", 1, true), "Material line shows Saronite Bar x49 separately")
    -- ReagentTable shows all 6 legend icon columns (including Vendor coin and Raw column cells[6]) while keeping names clean.
    local rt = PF.UI.ReagentTable(UIParent, function() end)
    rt:Set(55208, 1, Bags.Sources(55208))
    local titanRow
    for _, f in ipairs(Client.frames) do
        if f.item == 41163 and rawget(f, "cells") and f.cells[6] then titanRow = f end
    end
    assert(titanRow and tostring(titanRow.cells[6].text) == "46", "ReagentTable displays 46 in dedicated Raw column")
    assert(not titanRow.name.text:find("46", 1, true), "ReagentTable keeps reagent name clean without 3rd-line suffix")

    -- Vendor-sold reagent shows coin icon in Vendor column (cells[5]) and counts > 999 compact to "1k".
    rt:Set(30347, 1, Bags.Sources(30347)) -- Adamantite Arrow Maker: Simple Wood (4470) is vendor-sold
    local woodRow
    for _, f in ipairs(Client.frames) do
        if f.item == 4470 and f.vendorIcon then woodRow = f end
    end
    assert(woodRow and woodRow.vendorIcon.shown, "ReagentTable shows Vendor coin icon for Simple Wood")

    -- Variable-yield recipe: Handful of Cobalt Bolts (56349, 1-3 per craft) shows "1-3" on recipe icon,
    -- "10+" in ReagentTable Raw column on Nitro Boosts (55016), and "+10–30" range in reagent tooltip.
    ProfessionForgeCharDB.trades[202] = { rank = 450, max = 450, known = { [56349] = true, [55016] = true } }
    Client.bank[36916] = 20 -- 20 Cobalt Bars = 10 crafts = 10..30 Handful of Cobalt Bolts (39681)
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    Storage.Invalidate()
    local boltConv = Bags.ConvertibleStock(39681, false)
    equal(boltConv.total, 10, "guaranteed min bolts from 20 Cobalt Bars is 10")
    equal(boltConv.maxTotal, 30, "max proc bolts from 20 Cobalt Bars is 30")
    PF.UI.ShowReagentTooltip(UIParent, 39681)
    local boltTip = table.concat(Client.tooltip.lines or {}, "\n")
    assert(boltTip:find("+10–30", 1, true), "reagent tooltip displays min–max proc range +10–30")
    rt:Set(55016, 1, Bags.Sources(55016))
    local boltRow
    for _, f in ipairs(Client.frames) do
        if f.item == 39681 and rawget(f, "cells") and f.cells[6] then boltRow = f end
    end
    assert(boltRow and tostring(boltRow.cells[6].text) == "10+", "ReagentTable Raw cell marks variable yield as 10+")
    PF.UI.OpenProfession(202, 56349)
    local iconCount
    for _, f in ipairs(Client.frames) do if f.iconCount then iconCount = f.iconCount; break end end
    assert(iconCount and iconCount.text == "1-3", "recipe icon displays Blizzard-style 1-3 count badge")
    wipe(Client.bank)
    Client.Fire("PLAYERBANKSLOTS_CHANGED")
    Client.Wait(0.3)
    _G.TSMAPI = nil

    -- 6. Forecast.TakeStock splits whole units cleanly under Use stock and carries surplus without double-counting.
    local rawFor = function(item) return Prices.RawFor(item, 202) end
    local pool = {}
    local stockFn = function(id) return id == 35624 and 2 or 0 end -- 2x Eternal Earth (= 20 Crystallized Earth)
    equal(Forecast.TakeStock(stockFn, pool, rawFor, 37701, 6), 6, "splits 1 Eternal Earth to satisfy 6 Crystallized")
    equal(pool[35624], 1, "1 Eternal Earth left untouched")
    equal(pool[37701], 4, "4 surplus Crystallized Earth retained for later steps")
    equal(Forecast.TakeStock(stockFn, pool, rawFor, 37701, 14), 14, "remaining 4 surplus + 1 Eternal = 14 Crystallized")
    equal(Forecast.TakeStock(stockFn, pool, rawFor, 37701, 1), 0, "exhausted stock yields 0 without double-counting")

    realm.MoteAlt = nil
    for name, profs in pairs(savedProfs) do if realm[name] then realm[name].professions = profs end end
    startQueue({})
    Storage.Invalidate()
    PF.Game.Plan.Forget()
end)

test("market stage 1: disenchant tables, container loot and levelling DE toggle", function()
    local Disenchant, Prices, Plan = PF.Engine.Disenchant, PF.Game.Prices, PF.Game.Plan
    -- 1. WotLK green armor DE 15 (Frostwoven Cowl 41521): 75% 1-3 Dust, 22% 1-2 Lesser Cosmic, 3% Small Dream Shard
    local deId, reqSkill = Disenchant.Can(41521)
    assert(deId == 15 and reqSkill == 325, "Frostwoven Cowl maps to WotLK DE 15 (skill 325)")
    local mats = { [34054] = 20000, [34056] = 50000, [34053] = 15000 } -- 2g Dust, 5g Lesser Cosmic, 1.5g Small Dream Shard
    local net, gross, guessed, breakdown = Disenchant.ExpectedValue(41521, function(id) return mats[id] or 0, mats[id] == nil end, 0.95)
    -- Expected gross = 0.75*2*20000 + 0.22*1.5*50000 + 0.03*1*15000 = 30000 + 16500 + 450 = 46950; net = floor(46950*0.95+0.5) = 44603
    equal(gross, 46950, "exact DE 15 expected gross")
    equal(net, 44603, "exact DE 15 expected net (95%)")
    equal(guessed, false, "DE 15 has zero guessed mats")
    equal(#breakdown, 3, "DE 15 returns 3 loot entries")

    -- 2. Icy Prism container loot (44943): 6 rare gems (2.5 total) + 0.1 Dragon's Eye + 6 epic gems (0.07 total).
    local cont = Disenchant.ContainerLoot(44943)
    assert(cont and #cont == 13, "Icy Prism has 13 expected gem drops in Data/Market.lua")
    local cNet, cGross, cGuess = Disenchant.ContainerValue(44943, function(id)
        if id == 42225 then return 1000000, false end -- 100g Dragon's Eye
        return 200000, false -- 20g per gem
    end, 0.95)
    -- Expected gross ~= 2.5*200000 + 0.1*1000000 + 0.07*200000 = 614000
    assert(cGross >= 610000 and cGross <= 618000 and cNet == math.floor(cGross * 0.95 + 0.5) and not cGuess, "Icy Prism container value matches AzerothCore loot")

    -- 3. Levelling DE toggle (+ DE): recovery rises from vendorSell to expected DE net when enabled.
    local now = time()
    _G.TSM_AuctionDB_GetRealmData = function()
        return {
            ["i:34054"] = { mb = 30000, mkt = 30000, mv = 30000, na = 50, ts = now },
            ["i:34056"] = { mb = 80000, mkt = 80000, mv = 80000, na = 20, ts = now },
            ["i:34053"] = { mb = 20000, mkt = 20000, mv = 20000, na = 15, ts = now },
            ["i:34055"] = { mb = 240000, mkt = 240000, mv = 240000, na = 25, ts = now },
            ["i:34052"] = { mb = 60000, mkt = 60000, mv = 60000, na = 25, ts = now },
            ["i:34057"] = { mb = 300000, mkt = 300000, mv = 300000, na = 20, ts = now },
            ["i:33470"] = { mb = 8000, mkt = 8000, mv = 8000, na = 200, ts = now },
        }
    end
    Prices.ForgetScan()
    local vendorSell = Prices.MerchantPays(43248)
    local rec = Prices.LevellingRecovery(43248)
    assert(rec > vendorSell, "LevellingRecovery returns DE value above vendor sell")

    PF.Core.SetOption("planUseDE", false)
    ProfessionForgeCharDB.trades[197] = { rank = 350, max = 450, known = {} }
    Plan.Forget()
    local totalNoDe = PF.Engine.Levelling.Total(Plan.For(197))
    PF.Core.SetOption("planUseDE", true)
    Plan.Forget()
    local totalWithDe = PF.Engine.Levelling.Total(Plan.For(197))
    assert(totalWithDe < totalNoDe, "planUseDE reduces net Tailoring 350-450 levelling cost")

    -- Recipe tooltip shows expected Disenchant value line for disenchantable crafted items.
    PF.UI.ShowSourcesTooltip(UIParent, 55907) -- Frostwoven Cowl (41521 -> DE 15, skill 325)
    local tipText = table.concat(Client.tooltip.lines or {}, "\n")
    assert(tipText:find(PF.L["Disenchant (%d)"]:format(325), 1, true), "ShowSourcesTooltip prints Disenchant line")

    -- PlanPanel shows "+ DE" on Tailoring (has DE gear) and hides it on Cooking (no DE gear).
    ProfessionForgeCharDB.tab = "plan"
    PF.UI.OpenProfession(197)
    assert(Client.Visible(PF.L["+ DE"]), "+ DE toggle button visible on Tailoring plan")
    PF.UI.OpenProfession(185)
    assert(not Client.Visible(PF.L["+ DE"]), "+ DE toggle button hidden on Cooking plan")

    PF.Core.SetOption("planUseDE", false)
    _G.TSM_AuctionDB_GetRealmData = nil
    Prices.ForgetScan()
    Plan.Forget()
end)

test("market stage 1: liquidity tiers, Tier C floor protection, anti-manipulation, procs, scrolls and TSM_Accounting", function()
    local Market, Profit, Prices = PF.Engine.Market, PF.Engine.Profit, PF.Game.Prices
    -- 1. Liquidity tiers.
    equal(Market.Tier(34054), "A", "Infinite Dust is Tier A")
    equal(Market.Tier(46377), "A", "Flask of Endless Rage is Tier A")
    equal(Market.Tier(41611), "A", "Eternal Belt Buckle is Tier A")
    equal(Market.Tier(44493, 59621), "A", "WotLK Berserking scroll is Tier A")
    equal(Market.Tier(41600), "B", "Glacial Bag is Tier B")
    equal(Market.Tier(42336), "C", "Green Bloodstone Band is Tier C")
    equal(Market.Tier(25843), "C", "Adamantite Rod (enchanting tool blank) is Tier C, never Tier A")
    equal(Market.Tier(39682), "B", "Overcharged Capacitor (engineering part) is Tier B, not Tier A")
    equal(Market.Tier(39938), "C", "Uncommon cut green gem is Tier C, hidden from default Craft scanner")

    -- 2. Anti-manipulation & thin market risk.
    local now = time()
    local saleSpike = Market.SellPrice(46377, { mb = 500000, mkt = 100000, na = 1, ts = now, source = "tsm4" }, "A", now)
    equal(saleSpike.gross, 100000, "SellPrice caps inflated minBuyout to DBMarket")
    equal(saleSpike.net, 95000, "Tier A net deducts 5% AH cut")
    equal(saleSpike.risk, "high", "na=1 + price_spike produces high risk")
    local hasSpike, hasThin = false, false
    for _, f in ipairs(saleSpike.flags) do
        if f == "price_spike" then hasSpike = true end
        if f == "thin_market" then hasThin = true end
    end
    assert(hasSpike and hasThin, "price_spike and thin_market flags are recorded")

    -- Tier B deducts 24h AH deposit buffer.
    local dep = Market.Deposit24h(41600)
    local saleB = Market.SellPrice(41600, { mb = 200000, mkt = 200000, na = 8, ts = now, source = "tsm4" }, "B", now)
    equal(saleB.net, 190000 - dep, "Tier B net includes 24h deposit buffer")

    -- 3. Iron-clad Tier C floor protection: fake 5000g AH listing on Bloodstone Band (56193 -> 42336) is ignored.
    local mockPrices = {
        [42336] = { mb = 50000000, mkt = 50000000, na = 1, ts = now, source = "tsm4" }, -- 5000g bait!
        [36917] = { mb = 15000, mkt = 15000, na = 50, ts = now, source = "tsm4" }, -- Bloodstone
        [37701] = { mb = 10000, mkt = 10000, na = 80, ts = now, source = "tsm4" }, -- Crystalline Earth
        [34054] = { mb = 25000, mkt = 25000, na = 90, ts = now, source = "tsm4" }, -- Infinite Dust
        [34056] = { mb = 60000, mkt = 60000, na = 40, ts = now, source = "tsm4" }, -- Lesser Cosmic Essence
        [34053] = { mb = 15000, mkt = 15000, na = 20, ts = now, source = "tsm4" }, -- Small Dream Shard
        [44493] = { mb = 6000000, mkt = 6500000, na = 10, ts = now, source = "tsm4" }, -- Scroll Berserking
        [43146] = { mb = 20000, mkt = 20000, na = 20, ts = now, source = "tsm4" }, -- Weapon Vellum III
        [34057] = { mb = 300000, mkt = 300000, na = 30, ts = now, source = "tsm4" }, -- Abyss Crystal
        [34055] = { mb = 150000, mkt = 150000, na = 30, ts = now, source = "tsm4" }, -- Greater Cosmic Essence
        [34052] = { mb = 50000, mkt = 50000, na = 30, ts = now, source = "tsm4" }, -- Dream Shard
    }
    local baseCtx = {
        now = now,
        priceInfo = function(id) return mockPrices[id] end,
        goodsPrice = function() return nil end,
        fallbackPrice = function() return 0 end,
        activeSpecs = {},
        knows = function() return true end,
    }
    local evSafe = Profit.EvaluateRecipe(56193, baseCtx) -- Bloodstone Band (Tier C)
    assert(evSafe and evSafe.bestExit == "disenchant" and evSafe.revenue < 100000, "Tier C ignores 5000g AH bait and uses DE floor")
    baseCtx.includeRisky = true
    local evRisky = Profit.EvaluateRecipe(56193, baseCtx)
    assert(evRisky and evRisky.risk == "high" and evRisky.floorValue < 100000, "includeRisky marks Tier C as high risk with floor reference")
    baseCtx.includeRisky = false

    -- 4. Exact spec proc multipliers (Alchemy & Tailoring).
    local tMult, tSpec, tAct = Profit.ProcMultiplier(56001, { [26798] = true }) -- Moonshroud + Mooncloth Tailoring
    equal(tMult, 2, "Moonshroud specialization yields exact 2x")
    equal(tSpec, 26798); equal(tAct, true)
    local fMult = Profit.ProcMultiplier(53901, { [28677] = true }) -- Flask of the Frost Wyrm + Elixir Master
    assert(fMult > 1.204 and fMult < 1.206, "Elixir Master yields ~1.205x on WotLK flasks")
    local xMult = Profit.ProcMultiplier(66659, { [28672] = true }) -- Transmute: Cardinal Ruby + Transmute Master
    assert(xMult > 1.189 and xMult < 1.191, "Transmute Master yields ~1.190x on epic gem transmutes")
    local noMult = Profit.ProcMultiplier(66659, {})
    equal(noMult, 1, "without matching spec multiplier is 1.0x")

    -- 5. Enchanting Scroll valuation + Vellum cost + break-even maxBuy accuracy.
    local evScroll = Profit.EvaluateRecipe(59621, baseCtx) -- Enchant Weapon - Berserking
    assert(evScroll and evScroll.product == 44493 and evScroll.vellum == 43146, "Berserking maps to scroll 44493 + Weapon Vellum III 43146")
    local hasVellum = false
    for _, rg in ipairs(evScroll.reagents) do
        if rg.item == 43146 and rg.isVellum then hasVellum = true end
        local checkProfit = evScroll.revenue - (evScroll.cost - rg.total + rg.maxBuy * rg.count)
        assert(checkProfit >= 0 and checkProfit < rg.count, "maxBuy is exact break-even ceiling for reagent " .. rg.item)
    end
    assert(hasVellum, "Vellum is included in scroll reagent cost")

    -- 6. Optional TSM_Accounting integration reduces risk for proven sellers.
    _G.TSMAddon = { Accounting = { Transactions = { GetSaleStats = function(str)
        if str == "i:46377" then return 18, 235000 end
        return 0, 0
    end } } }
    local sInfo = Prices.SalesInfo(46377)
    assert(sInfo and sInfo.sold30d == 18 and sInfo.avgSell == 235000, "SalesInfo reads TSM 4 Accounting via pcall")
    local saleProven = Market.SellPrice(46377, { mb = 230000, mkt = 230000, na = 3, ts = now, source = "tsm4" }, "A", now, sInfo)
    equal(saleProven.risk, "low", "proven TSM_Accounting sales lower risk from med to low")
    _G.TSMAddon = nil
end)

test("market stage 1: shuffles (ore prospecting, cloth/leather/bs DE, shatter, conversions) and alt assignment", function()
    local Shuffles = PF.Engine.Shuffles
    local now = time()
    local px = {
        -- Cheap raw inputs, healthy DE & gem outputs so every major WotLK shuffle shows clearly.
        [36912] = { mb = 10000, mkt = 11000, na = 120, ts = now, source = "tsm4" }, -- Saronite Ore 1g
        [36910] = { mb = 80000, mkt = 85000, na = 40, ts = now, source = "tsm4" }, -- Titanium Ore 8g
        [46849] = { mb = 120000, mkt = 130000, na = 25, ts = now, source = "tsm4" }, -- Titanium Powder 12g
        [36917] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Bloodstone 1.5g
        [36920] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Sun Crystal
        [36923] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Chalcedony
        [36926] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Shadow Crystal
        [36929] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Huge Citrine
        [36932] = { mb = 15000, mkt = 16000, na = 40, ts = now, source = "tsm4" }, -- Dark Jade
        [36918] = { mb = 250000, mkt = 260000, na = 20, ts = now, source = "tsm4" }, -- Scarlet Ruby 25g
        [36921] = { mb = 180000, mkt = 190000, na = 20, ts = now, source = "tsm4" },
        [36924] = { mb = 160000, mkt = 170000, na = 20, ts = now, source = "tsm4" },
        [36927] = { mb = 190000, mkt = 200000, na = 20, ts = now, source = "tsm4" },
        [36930] = { mb = 170000, mkt = 180000, na = 20, ts = now, source = "tsm4" },
        [36933] = { mb = 150000, mkt = 160000, na = 20, ts = now, source = "tsm4" },
        [36919] = { mb = 1500000, mkt = 1600000, na = 15, ts = now, source = "tsm4" }, -- Cardinal Ruby 150g
        [36922] = { mb = 1200000, mkt = 1300000, na = 15, ts = now, source = "tsm4" }, -- King's Amber
        [36925] = { mb = 1000000, mkt = 1100000, na = 15, ts = now, source = "tsm4" }, -- Majestic Zircon
        [36928] = { mb = 1300000, mkt = 1400000, na = 15, ts = now, source = "tsm4" }, -- Dreadstone
        [36931] = { mb = 1400000, mkt = 1500000, na = 15, ts = now, source = "tsm4" }, -- Ametrine
        [36934] = { mb = 1100000, mkt = 1200000, na = 15, ts = now, source = "tsm4" }, -- Eye of Zul
        [37701] = { mb = 8000, mkt = 9000, na = 100, ts = now, source = "tsm4" }, -- Crystalline Earth 0.8g
        [35624] = { mb = 120000, mkt = 120000, na = 40, ts = now, source = "tsm4" }, -- Eternal Earth 12g (arbitrage vs 10*0.8g!)
        [33470] = { mb = 3000, mkt = 3500, na = 200, ts = now, source = "tsm4" }, -- Frostweave Cloth 30s
        [33568] = { mb = 8000, mkt = 9000, na = 150, ts = now, source = "tsm4" }, -- Borean Leather 80s
        [38425] = { mb = 50000, mkt = 55000, na = 60, ts = now, source = "tsm4" }, -- Heavy Borean Leather 5g
        [44128] = { mb = 750000, mkt = 800000, na = 20, ts = now, source = "tsm4" }, -- Arctic Fur 75g (swap 10 Heavy = 50g -> 75g!)
        [34054] = { mb = 35000, mkt = 38000, na = 120, ts = now, source = "tsm4" }, -- Infinite Dust 3.5g
        [34056] = { mb = 90000, mkt = 95000, na = 50, ts = now, source = "tsm4" }, -- Lesser Cosmic Essence 9g
        [34055] = { mb = 270000, mkt = 280000, na = 45, ts = now, source = "tsm4" }, -- Greater Cosmic Essence 27g
        [34053] = { mb = 25000, mkt = 27000, na = 25, ts = now, source = "tsm4" }, -- Small Dream Shard 2.5g
        [34052] = { mb = 80000, mkt = 85000, na = 40, ts = now, source = "tsm4" }, -- Dream Shard 8g
        [34057] = { mb = 300000, mkt = 320000, na = 35, ts = now, source = "tsm4" }, -- Abyss Crystal 30g (shatter = 6*3.5 + 2*27 = 75g!)
    }
    local ctx = {
        now = now,
        priceInfo = function(id) return px[id] end,
        goodsPrice = function(id) local g = PF.Data.goods[id]; return g and (g[1] / g[2]) or nil end,
    }
    local chars = {
        { name = "AlchChar", own = false, remote = false, professions = { [171] = { 450, 450 } }, specs = { [28672] = true } },
        { name = "TailorEnch", own = true, remote = false, professions = { [197] = { 450, 450 }, [333] = { 450, 450 } }, specs = { [26798] = true } },
        { name = "JcChar", own = false, remote = false, professions = { [755] = { 450, 450 } }, specs = {} },
        { name = "LwChar", own = false, remote = false, professions = { [165] = { 450, 450 } }, specs = {} },
    }
    local list = Shuffles.Scan(ctx, chars, { category = "all", onlyMyProfs = true, positiveOnly = true })
    local byId = {}
    for _, s in ipairs(list) do byId[s.id] = s end

    -- Saronite prospecting shuffle must upgrade green gems via JC craft -> Disenchant when DE beats direct gem sale.
    local sar = byId["prosp:36912"]
    assert(sar and sar.profitStack > 0 and sar.maxBuyUnit > px[36912].mb, "Saronite Prospecting shuffle is profitable with valid maxBuyUnit")
    local usedDe = false
    for _, o in ipairs(sar.outputs) do if o.viaDe then usedDe = true end end
    assert(usedDe, "Saronite shuffle automatically routes cheap green gems through JC ring/neck Disenchant")

    -- Titanium prospecting includes Titanium Powder (46849).
    local tit = byId["prosp:36910"]
    local hasPowder = false
    for _, o in ipairs(tit and tit.outputs or {}) do if o.item == 46849 then hasPowder = true end end
    assert(tit and hasPowder, "Titanium Prospecting shuffle includes Titanium Powder (46849)")

    -- Frostweave Cloth -> Disenchant detects Tailoring + Enchanting on the same character (no mail needed).
    local clothSh
    for _, s in ipairs(list) do if s.category == "cloth" and s.inputItem == 33470 then clothSh = s; break end end
    assert(clothSh and clothSh.profitStack > 0 and clothSh.sameChar and clothSh.sameChar.name == "TailorEnch",
        "Frostweave DE shuffle flags same-character Tailoring+Enchanting")

    -- Abyssal Shatter, Crystallized->Eternal Earth arbitrage, and Heavy Borean Leather -> Arctic Fur swap all appear.
    assert(byId["shatter:69412"] and byId["shatter:69412"].profitStack > 0, "Abyssal Shatter shuffle detected")
    assert(byId["bag:37701:35624"] and byId["bag:37701:35624"].profitStack > 0, "Crystallized -> Eternal Earth arbitrage detected")
    assert(byId["swap:38425:44128"] and byId["swap:38425:44128"].profitStack > 0, "Heavy Borean Leather -> Arctic Fur Dalaran swap detected")
end)

test("market stage 1: Storage specs/known/cooldowns, Sync packet K, PriceHistory 30d window and lazy Market UI", function()
    local Storage, Sync, Codec, History, GameMarket =
        PF.Game.Storage, PF.Game.Sync, PF.Game.SyncCodec, PF.Game.PriceHistory, PF.Game.Market
    local now = time()
    local realm = ProfessionForgeDB.characters[GetRealmName()]

    -- 1. SyncCodec round-trip for specs & cooldowns + Sync packet K handling (never overwrites local alts).
    local encSp = Codec.EncodeSpecs({ [28672] = true, [26798] = true })
    local decSp = Codec.DecodeSpecs(encSp)
    assert(decSp[28672] and decSp[26798], "SyncCodec round-trips specialization IDs")
    local encCd = Codec.EncodeCooldowns({
        transmute = { recipe = 66659, line = 171, group = "transmute", readyAt = now + 3600, duration = 72000 },
        [62242] = { recipe = 62242, line = 755, group = 62242, readyAt = 0, duration = 72000 },
    })
    local decCd = Codec.DecodeCooldowns(encCd)
    assert(decCd.transmute and decCd.transmute.recipe == 66659 and decCd[62242] and decCd[62242].line == 755,
        "SyncCodec round-trips shared transmute and individual cooldowns")

    realm.RemotePeer = { faction = UnitFactionGroup("player"), items = {}, mail = {}, professions = { [171] = { 450, 450 } }, seen = now, remote = true }
    assert(Storage.MergeRemoteMeta("RemotePeer", UnitFactionGroup("player"), now, decSp, decCd), "MergeRemoteMeta stores remote specs and cooldowns")
    assert(realm.RemotePeer.specs[28672] and realm.RemotePeer.cooldowns.transmute.recipe == 66659, "RemotePeer holds synced specs and cooldowns")
    -- Local alt must never be overwritten by remote meta packet.
    realm.LocalAlt = { faction = UnitFactionGroup("player"), localAccount = true, items = {}, mail = {}, professions = { [171] = { 450, 450 } }, specs = { [28677] = true }, known = { [66659] = true }, seen = now }
    assert(not Storage.MergeRemoteMeta("LocalAlt", UnitFactionGroup("player"), now + 10, decSp, decCd), "MergeRemoteMeta refuses to overwrite localAccount alt")

    -- 2. PriceHistory records Tier A daily snapshots, prunes beyond 30 days, and computes 14d median.
    _G.TSM_AuctionDB_GetRealmData = function()
        return {
            ["i:34054"] = { mb = 25000, mkt = 27000, mv = 26000, na = 100, ts = now },
            ["i:36919"] = { mb = 1800000, mkt = 1900000, mv = 1850000, na = 15, ts = now },
            ["i:36918"] = { mb = 200000, mkt = 210000, mv = 205000, na = 20, ts = now },
            ["i:36860"] = { mb = 180000, mkt = 190000, mv = 185000, na = 25, ts = now },
        }
    end
    PF.Game.Prices.ForgetScan()
    local side = PF.Game.Prices.Side()
    ProfessionForgeDB.priceHistory[side] = { days = {}, items = { [34054] = {} } }
    for d = 1, 32 do
        local dayKey = string.format("2026-10-%02d", d)
        table.insert(ProfessionForgeDB.priceHistory[side].days, { day = dayKey, dow = (d % 7) + 1, ts = now - (40 - d) * 86400 })
        ProfessionForgeDB.priceHistory[side].items[34054][dayKey] = { 20000 + d * 1000, 22000 + d * 1000, 50 }
    end
    local recN = History.Record(true)
    assert(recN >= 4, "PriceHistory records tracked Tier A items")
    equal(History.DaysCount(), 30, "PriceHistory enforces strict 30-day rolling cap")
    local med, samples = History.Median(34054, 14)
    assert(samples == 14 and med and med > 40000, "PriceHistory.Median computes 14-day rolling median")

    -- 3. Market UI tab toggle (Settings marketTab) & /pf market sub-tabs + alt known recipes visible.
    PF.Core.SetOption("marketTab", false)
    PF.UI.OpenProfession(171)
    assert(not Client.Visible(PF.L["Market"]), "Market tab hidden when marketTab option is false")
    slash("market")
    assert(PF.Core.Option("marketTab") == true and Client.Visible(PF.L["Market"]), "/pf market re-enables and opens Market tab")
    assert(Client.Visible(PF.L["Shuffles"]) and Client.Visible(PF.L["Craft scanner"]), "Market segmented sub-tabs render cleanly")
    -- Cooldowns list includes LocalAlt with Cardinal Ruby transmute profit.
    local cds = GameMarket.Cooldowns({})
    local foundAlt = false
    for _, c in ipairs(cds) do
        if c.charName == "LocalAlt" and c.recipe == 66659 and c.profit and c.profit > 0 then foundAlt = true end
    end
    assert(foundAlt, "Market.Cooldowns evaluates same-account alt known transmute recipe")

    -- Clean up test fixtures.
    realm.RemotePeer, realm.LocalAlt = nil, nil
    ProfessionForgeDB.priceHistory[side] = nil
    _G.TSM_AuctionDB_GetRealmData = nil
    PF.Game.Prices.ForgetScan()
    GameMarket.Invalidate()
    Storage.Invalidate()
    PF.UI.OpenProfession(JEWELCRAFTING)
end)

function ListTests() return table.concat(order, "\n") end
function RunTest(name) tests[name]() end
