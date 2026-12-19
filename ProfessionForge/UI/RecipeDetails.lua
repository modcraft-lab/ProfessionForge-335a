local _, PF = ...
local UI, L, Locales, Recipes = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes
local C = UI.colors

local MAX_REAGENTS = 8

-- The name from the game server wins, so the window says the same as the bags. The own table covers items not seen yet.
function UI.ItemName(item)
    return Locales.MatchesClient() and GetItemInfo(item) or Locales.Name("items", item)
end

local function requirements(id)
    local out = {}
    local categories, items = Recipes.Tools(id)
    for _, category in ipairs(categories) do table.insert(out, (Locales.Name("tools", category))) end
    for _, item in ipairs(items) do table.insert(out, UI.ItemName(item)) end
    return table.concat(out, ", ")
end

local function hideTooltip() GameTooltip:Hide() end

-- Amount, "Max", "To queue" and "Create" at the bottom of the recipe, with the reason when crafting is impossible.
local function CraftBar(view)
    local bar = CreateFrame("Frame", nil, view)
    bar:SetPoint("BOTTOMLEFT", 14, 12)
    bar:SetPoint("BOTTOMRIGHT", -14, 12)
    bar:SetHeight(52)
    local TradeSkill, Bags, Queue = PF.Game.TradeSkill, PF.Game.Bags, PF.Game.Queue
    local recipe, limit, opens = nil, 0, false

    local amount
    local function set(n) amount:SetText(tostring(math.max(1, math.min(n, 999)))) end
    local function get() return tonumber(amount:GetText()) or 1 end

    local less = UI.Button(bar, 24, function() set(get() - 1) end)
    less.label:SetText("-")
    less:SetPoint("TOPLEFT", 0, 0)
    amount = UI.EditBox(bar, 48, function() end)
    amount:SetNumeric(true)
    amount:SetJustifyH("CENTER")
    amount.panel:SetPoint("LEFT", less, "RIGHT", 4, 0)
    local more = UI.Button(bar, 24, function() set(get() + 1) end)
    more.label:SetText("+")
    more:SetPoint("LEFT", amount.panel, "RIGHT", 4, 0)
    -- Without ready reagents it counts what the queue can make, reagents included.
    local max = UI.Button(bar, 56, function() set(limit > 0 and limit or Bags.CraftableDeep(recipe, true)) end)
    max:SetPoint("LEFT", more, "RIGHT", 4, 0)

    local create = UI.Button(bar, 150, function()
        amount:ClearFocus()
        if opens then
            TradeSkill.Open(Recipes.Profession(recipe))
        else
            local count = Recipes.IsEnchant(recipe) and 1 or math.min(get(), limit)
            set(count)
            Queue.CraftByHand(recipe, count)
        end
    end)
    create:SetPoint("BOTTOMRIGHT", 0, 0)
    local toQueue = UI.Button(bar, 150, function()
        amount:ClearFocus()
        set(get())
        Queue.Add(recipe, get())
    end)
    toQueue:SetPoint("BOTTOMLEFT", 0, 0)
    local reason = UI.Text(bar, nil, C.short)
    reason:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 6)

    function bar:SetRecipe(id)
        local line = Recipes.Profession(id)
        local fromBags, withBank = Bags.Craftable(id)
        local learned = TradeSkill.Learned()[line]
        opens = learned and TradeSkill.Current() ~= line or false
        limit = fromBags
        if id ~= recipe then amount:SetText("1") end
        recipe = id

        local why
        if not learned then
            why = L["Profession not learned"]
        elseif not opens and not TradeSkill.Knows(id) then
            why = L["Not learned"]
        elseif not opens and fromBags == 0 then
            why = withBank > 0 and L["Reagents are in the bank"] or L["Not enough reagents"]
        elseif not opens and Queue.IsCrafting() then
            why = L["The queue is crafting"]
        end
        reason:SetText(why or "")
        create.label:SetText(opens and L["Open profession"] or Recipes.IsEnchant(id) and L["Enchant"] or L["Create"])
        create:SetUsable(not why)
        max.label:SetText(L["Max"])
        toQueue.label:SetText(L["To queue"])
        for _, part in ipairs({ less, amount.panel, more, max, toQueue }) do UI.Toggle(part, TradeSkill.Knows(id)) end
    end

    PF.Core.On("REPEAT_CHANGED", function(left) if left > 0 and not Queue.Batch() then amount:SetText(tostring(left)) end end)
    return bar
end

-- onOpen(recipe) is called when a reagent with its own recipe is clicked.
function UI.RecipeDetails(parent, onOpen)
    local view = UI.Panel(parent)
    local recipe

    view.icon = UI.IconButton(view, 44)
    view.icon:SetPoint("TOPLEFT", 14, -14)
    view.icon:SetScript("OnEnter", function(self)
        local product = not Recipes.IsEnchant(recipe) and Recipes.Product(recipe)
        if product then
            PF.Core.ShowItemTooltip(self, product, UI.ItemName(product))
        else
            PF.Core.ShowRecipeTooltip(self, recipe)
        end
    end)
    view.icon:SetScript("OnLeave", hideTooltip)
    view.name = UI.Text(view, "GameFontNormalLarge", C.title)
    view.name:SetPoint("TOPLEFT", view.icon, "TOPRIGHT", 10, -2)
    view.name:SetPoint("TOPRIGHT", -14, -16)
    view.status = UI.Text(view, nil, C.muted)
    view.status:SetPoint("TOPLEFT", view.name, "BOTTOMLEFT", 0, -6)

    view.info = UI.Text(view)
    view.info:SetPoint("TOPLEFT", 14, -72)
    view.info:SetPoint("TOPRIGHT", -14, -72)
    view.info:SetSpacing(4)

    view.reagentsTitle = UI.Text(view, "GameFontNormal", C.title)
    view.reagentsTitle:SetPoint("TOPLEFT", view.info, "BOTTOMLEFT", 0, -14)
    view.reagentsTitle:SetPoint("TOPRIGHT", view.info, "BOTTOMRIGHT", 0, -14)

    local rows = {}
    for i = 1, MAX_REAGENTS do
        local row = CreateFrame("Button", nil, view)
        row:SetHeight(26)
        row:SetPoint("TOPLEFT", view.reagentsTitle, "BOTTOMLEFT", 0, -6 - (i - 1) * 28)
        row:SetPoint("TOPRIGHT", view.reagentsTitle, "BOTTOMRIGHT", 0, -6 - (i - 1) * 28)
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(22)
        row.icon:SetHeight(22)
        row.icon:SetPoint("LEFT", 2, 0)
        row.count = UI.Text(row, nil, nil, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row:SetScript("OnEnter", function(self) PF.Core.ShowItemTooltip(self, self.item, UI.ItemName(self.item)) end)
        row:SetScript("OnLeave", hideTooltip)
        row:SetScript("OnClick", function(self)
            local maker = Recipes.Maker(self.item, PF.Game.TradeSkill.Knows)
            if maker then onOpen(maker) end
        end)
        rows[i] = row
    end
    view.hint = UI.Text(view, nil, C.muted)
    view.hint:SetPoint("BOTTOMLEFT", 14, 90)
    local craft = CraftBar(view)

    -- known: true, false, or nil when the profession was never opened.
    function view:SetRecipe(id, known)
        recipe = id
        UI.SetIcon(self.icon.icon, Recipes.Icon(id))
        self.name:SetText((Locales.Name("recipes", id)))
        self.status:SetText(known == false and L["Not learned"] or "")

        local lines = { string.format("%s:  |cffffff00%d|r  |cff40bf40%d|r  |cff8c8c8c%d|r", L["Skill levels"], Recipes.Thresholds(id)) }
        local min, max = Recipes.Made(id)
        if max > 1 then table.insert(lines, L["Makes: %s"]:format(min == max and max or min .. "-" .. max)) end
        local focus, tools, cooldown = Recipes.Focus(id), requirements(id), Recipes.Cooldown(id)
        if tools ~= "" then table.insert(lines, L["Requires: %s"]:format(tools)) end
        if focus then table.insert(lines, L["Requires: %s"]:format((Locales.Name("focuses", focus)))) end
        local product = Recipes.Product(id)
        local level = product and PF.Data.items[product][7] or 0
        if level > 1 and not Recipes.IsEnchant(id) then table.insert(lines, L["Requires level: %d"]:format(level)) end
        if cooldown then table.insert(lines, L["Cooldown: %s"]:format(SecondsToTime(cooldown))) end
        local fromBags, withBank = PF.Game.Bags.Craftable(id)
        local deep = PF.Game.Bags.CraftableDeep(id)
        local can = { UI.Paint(fromBags, fromBags > 0 and C.enough or C.muted) }
        if withBank > fromBags then table.insert(can, UI.Paint(L["with bank: %d"]:format(withBank), C.bank)) end
        if deep > withBank then table.insert(can, L["with crafted reagents: %d"]:format(deep)) end
        table.insert(lines, L["Can make: %s"]:format(table.concat(can, ", ")))
        self.info:SetText(table.concat(lines, "\n"))

        local used, makeable = 0, false
        for item, need in Recipes.Reagents(id) do
            used = used + 1
            local row, have = rows[used], PF.Game.Bags.Count(item)
            local bank = PF.Game.Bags.CountWithBank(item) - have
            row.item = item
            UI.SetIcon(row.icon, PF.Data.items[item][1])
            row.name:SetText(UI.ItemName(item))
            local color = have >= need and C.enough or have + bank >= need and C.bank or C.short
            row.count:SetText((bank > 0 and UI.Paint(L["bank: %d"]:format(bank), C.bank) .. "   " or "") .. UI.Paint(have .. " / " .. need, color))
            makeable = makeable or Recipes.Maker(item) ~= nil
            row:Show()
        end
        for i = used + 1, MAX_REAGENTS do rows[i]:Hide() end
        self.reagentsTitle:SetText(L["Reagents"])
        self.hint:SetText(makeable and L["Click a reagent to see how it is made."] or "")
        craft:SetRecipe(id)
    end
    return view
end
