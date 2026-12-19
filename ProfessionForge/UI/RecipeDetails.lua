local _, PF = ...
local UI, L, Locales, Recipes = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes
local C = UI.colors

local MAX_REAGENTS = 8

-- Item name in the addon language: own table, then the client cache, then English.
function UI.ItemName(item)
    local name, translated = Locales.Name("items", item)
    if translated then return name end
    return Locales.MatchesClient() and GetItemInfo(item) or name
end

local function requirements(id)
    local out = {}
    local categories, items = Recipes.Tools(id)
    for _, category in ipairs(categories) do table.insert(out, (Locales.Name("tools", category))) end
    for _, item in ipairs(items) do table.insert(out, UI.ItemName(item)) end
    return table.concat(out, ", ")
end

local function hideTooltip() GameTooltip:Hide() end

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
            local maker = Recipes.Maker(self.item)
            if maker then onOpen(maker) end
        end)
        rows[i] = row
    end
    view.hint = UI.Text(view, nil, C.muted)
    view.hint:SetPoint("BOTTOMLEFT", 14, 14)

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
        if cooldown then table.insert(lines, L["Cooldown: %s"]:format(SecondsToTime(cooldown))) end
        self.info:SetText(table.concat(lines, "\n"))

        local used, makeable = 0, false
        for item, need in Recipes.Reagents(id) do
            used = used + 1
            local row, have = rows[used], PF.Game.Bags.CountWithBank(item)
            row.item = item
            UI.SetIcon(row.icon, PF.Data.items[item][1])
            row.name:SetText(UI.ItemName(item))
            row.count:SetText(have .. " / " .. need)
            row.count:SetTextColor(unpack(have >= need and C.enough or C.short))
            makeable = makeable or Recipes.Maker(item) ~= nil
            row:Show()
        end
        for i = used + 1, MAX_REAGENTS do rows[i]:Hide() end
        self.reagentsTitle:SetText(L["Reagents"])
        self.hint:SetText(makeable and L["Click a reagent to see how it is made."] or "")
    end
    return view
end
