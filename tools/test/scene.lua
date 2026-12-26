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
local friend = { faction = "Horde", items = {}, mail = {}, seen = time() }
for i, item in ipairs(PF.Engine.Recipes.ReagentItems()) do friend.items[item] = i % 4 > 0 and i % 4 * 3 or nil end
ProfessionForgeDB.characters.Realm.Friend = friend
Client.Fire("TRADE_SKILL_SHOW")
for i = 3, 9, 2 do Queue.Add(known[i], i) end
ProfessionForgeCharDB.favourites[known[4]], ProfessionForgeCharDB.favourites[known[6]] = true, true
PF.UI.OpenProfession(JEWELCRAFTING, known[4])

local function press(text) local w = Client.Visible(PF.L[text]).parent; w.scripts.OnClick(w) end
local scenes = {
    recipes = function() end,
    amount = function() -- reagents for 14 crafts, the slider at 6
        for item, need in PF.Engine.Recipes.Reagents(known[4]) do Client.bags[item] = need * 14 end
        PF.UI.OpenProfession(JEWELCRAFTING, known[4])
        for _, f in ipairs(Client.frames) do if f.kind == "Slider" and rawget(f, "Sync") then f:SetValue(6) end end
    end,
    empty = function() Queue.Clear() end,
    learn = function() -- recipes still to learn, by source; the chosen one is sold for reputation
        press("Unknown")
        press("By group")
        press("By skill")
        Client.standings = { [932] = 8, [934] = 5 }
        for _, id in ipairs(PF.Engine.Recipes.List(JEWELCRAFTING)) do
            local best = PF.Engine.Sources.Kind(id, "Horde") == "vendor" and PF.Engine.Sources.Of(id, "Horde")[1]
            if best and best.faction then return PF.UI.OpenProfession(JEWELCRAFTING, id) end
        end
    end,
    drop = function()
        press("Unknown")
        press("By group")
        press("By skill")
        for _, id in ipairs(PF.Engine.Recipes.List(JEWELCRAFTING)) do
            if PF.Engine.Sources.Kind(id, "Horde") == "drop" and #PF.Engine.Sources.Of(id, "Horde") > 2 and PF.Engine.Sources.Of(id, "Horde")[1].place then return PF.UI.OpenProfession(JEWELCRAFTING, id) end
        end
    end,
    talk = function()
        press("Unknown")
        press("By group")
        press("By skill")
        PF.UI.OpenProfession(197, 56017)
    end,
    trainer = function()
        press("Unknown")
        for _, id in ipairs(PF.Engine.Recipes.List(JEWELCRAFTING)) do
            if PF.Engine.Sources.Kind(id, "Horde") == "trainer" and PF.Engine.Recipes.Thresholds(id) < 340 then return PF.UI.OpenProfession(JEWELCRAFTING, id) end
        end
    end,
    favourites = function() PF.UI.OpenProfession(PF.UI.FAVOURITES) end,
    settings = function() -- three other accounts: two trusted characters and an alt, one with an alt, one not met yet
        local Storage, Sync = PF.Game.Storage, PF.Game.Sync
        for name, id in pairs({ Bankalt = "a", Crafter = "a", Miner = "a", Seller = "b", Herbalt = "b" }) do
            ProfessionForgeDB.characters.Realm[name] = { faction = "Horde", items = {}, mail = {}, seen = 1, remote = true }
            Storage.LearnAccounts(name, { [name] = { account = id } })
        end
        Client.friends = { { "Seller", true } }
        for _, name in ipairs({ "Bankalt", "Crafter", "Seller", "Newfriend" }) do Sync.AddPeer(name) end
        press("Settings")
    end,
    vials = function() -- alchemy with herbs and no vials
        Client.bags, Client.bank = {}, {}
        ProfessionForgeDB.characters.Realm.Friend = nil
        PF.Core.Emit("OPTION_CHANGED")
        Client.learned["spell" .. PF.Data.professions[171][1]] = "x"
        PF.Game.Queue.Clear()
        local list = PF.Engine.Recipes.List(171)
        for i, id in ipairs(list) do
            for item, need in PF.Engine.Recipes.Reagents(id) do
                if not PF.Game.Bags.Sold(item) then Client.bags[item] = need * (i % 7 + 2) end
            end
        end
        Client.trade = { rank = 450, max = 450, recipes = list, line = 171 }
        Client.Fire("TRADE_SKILL_SHOW")
        PF.UI.OpenProfession(171, 54221)
        PF.Game.Queue.Add(54221, 5)
    end,
    plan = function() -- jewelcrafting at 255: the plan to 450 with auction prices for some products
        _G.TSMAPI = { GetItemValue = function(_, link)
            local item = tonumber(link:match("%d+"))
            return item % 3 == 0 and (PF.Data.items[item] and PF.Data.items[item][8] or 0) * 9 or nil
        end }
        PF.Game.Plan.Forget()
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(JEWELCRAFTING, known[4])
        local recipes = 0 -- one recipe excluded: it stays at the end in grey
        for _, step in ipairs(PF.Game.Plan.For(JEWELCRAFTING)) do
            recipes = recipes + (step.recipe and 1 or 0)
            if recipes == 3 and step.recipe then PF.Game.Plan.Exclude(JEWELCRAFTING, step.recipe) break end
        end
    end,
    wide = function() -- the left column dragged wider, the recipe with the longest name of the list selected
        ProfessionForgeCharDB.extra = 160
        local longest = known[1]
        for _, id in ipairs(known) do
            if #PF.Locales.Name("recipes", id) > #PF.Locales.Name("recipes", longest) then longest = id end
        end
        ProfessionForgeCharDB.tab = "craft"
        ProfessionForgeCharDB.queueShown = true
        PF.UI.OpenProfession(JEWELCRAFTING, longest)
        ProfessionForgeWindow:ClearAllPoints() -- the whole window on the screen of the picture
        ProfessionForgeWindow:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -60)
    end,
    crafting = function() -- five crafts by hand, two done, the third half way
        for item, need in PF.Engine.Recipes.Reagents(known[4]) do Client.bags[item] = need * 5 end
        PF.UI.OpenProfession(JEWELCRAFTING, known[4])
        PF.Game.Queue.CraftByHand(known[4], 5)
        for i = 1, 3 do
            Client.Fire("UNIT_SPELLCAST_START", "player", "spell" .. known[4], "", i)
            if i < 3 then Client.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "spell" .. known[4], "", i) end
        end
        Client.Wait(1)
    end,
    compact = function() -- at the bank the queue makes room
        Client.Fire("BANKFRAME_OPENED")
    end,
    merchant = function() -- the merchant sells two of the missing reagents
        press("X")
        local _, missing = Queue.Plan()
        Client.money, Client.goods = 1e6, {}
        for item in pairs(missing) do if #Client.goods < 2 then table.insert(Client.goods, { item, 40, 1 }) end end
        local visible = CreateFrame("Frame", nil, MerchantFrame) -- the part of the standard window that is not transparent
        visible:SetPoint("TOPLEFT", 11, -12)
        visible:SetPoint("BOTTOMRIGHT", -32, 76)
        visible:SetBackdropColor(0.2, 0.17, 0.12, 1)
        visible:SetBackdropBorderColor(0.5, 0.4, 0.2)
        MerchantFrame.name = "MerchantFrame" -- drawn only with a name
        for i = 0, 9 do -- the places of the goods in the standard window
            local goods = CreateFrame("Frame", nil, MerchantFrame)
            goods:SetWidth(153)
            goods:SetHeight(44)
            goods:SetPoint("TOPLEFT", 24 + i % 2 * 165, -82 - math.floor(i / 2) * 52)
            goods:SetBackdropColor(0.1, 0.09, 0.07, 1)
            goods:SetBackdropBorderColor(0.3, 0.25, 0.15)
        end
        Client.Fire("MERCHANT_SHOW")
    end,
    alchemy = function()
        press("All")
        PF.UI.OpenProfession(171)
    end,
    specs = function()
        ProfessionForgeCharDB.trades[164] = { rank = 260, max = 300, known = {} }
        Client.learned["spell9787"] = "Weaponsmith"
        ProfessionForgeCharDB.queueShown = true
        ProfessionForgeCharDB.tab = "specs"
        PF.UI.OpenProfession(164)
    end,
    plan_cook = function()
        ProfessionForgeCharDB.trades[185] = { rank = 1, max = 75, known = {} }
        PF.Core.SetOption("planMode", "fish")
        PF.Game.Plan.Forget()
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(185)
    end,
    plan_mining = function()
        ProfessionForgeCharDB.trades[186] = { rank = 330, max = 375, known = {} }
        PF.Core.SetOption("planMode", "wowhead")
        PF.Game.Plan.Forget()
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(186)
    end,
    gather = function()
        PF.UI.OpenProfession(182)
    end,
    plan_jc_alts = function()
        ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 346, max = 375, known = {} }
        Client.bank[36917] = 18 -- Bloodstone
        Client.bank[36926] = 19 -- Shadow Crystal
        Client.Fire("BANKFRAME_OPENED")
        Client.Fire("BANKFRAME_CLOSED")
        PF.Core.SetOption("planMode", "wowhead")
        PF.Core.SetOption("planUseStock", false)
        PF.Game.Plan.Forget()
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(JEWELCRAFTING)
        -- Click the 350-375 gem step so its 5 gem alternatives expand in the preview.
        local target = Client.Visible("350–375")
        if target and target.parent and target.parent.scripts and target.parent.scripts.OnClick then
            target.parent.scripts.OnClick(target.parent, "LeftButton")
        end
    end,
    plan_profit = function() -- the guide's ring at 400-420 and its alternatives, with reagents for 20 of 24 rings in the bank
        _G.TSMAPI = { GetItemValue = function(_, link)
            local item = PF.Data.items[tonumber(link:match("%d+"))]
            local id = tonumber(link:match("%d+"))
            return item and math.max(3000, (item[8] or 0) * (4 + id * 7919 % 12))
        end }
        ProfessionForgeCharDB.trades[JEWELCRAFTING] = { rank = 395, max = 450, known = {} }
        for item, count in PF.Engine.Recipes.Reagents(58145) do Client.bank[item] = count * 20 end
        Client.Fire("BANKFRAME_OPENED")
        Client.Fire("BANKFRAME_CLOSED")
        PF.Core.SetOption("planMode", "wowhead")
        PF.Core.SetOption("planUseStock", false)
        PF.Game.Plan.Forget()
        ProfessionForgeCharDB.tab = "plan"
        PF.UI.OpenProfession(JEWELCRAFTING)
        local target = Client.Visible("400–420")
        target.parent.scripts.OnClick(target.parent, "LeftButton")
    end,
    shopping = function() press("Shopping list") end,
}
function Scene(name)
    scenes[name]()
    return Client.Draw()
end
