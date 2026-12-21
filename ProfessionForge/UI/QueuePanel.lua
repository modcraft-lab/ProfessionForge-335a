local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C, G = UI.colors, UI.grid
local Recipes, Queue, TradeSkill = PF.Engine.Recipes, PF.Game.Queue, PF.Game.TradeSkill

local MISSING_LINES = 4

_G.BINDING_HEADER_PROFESSIONFORGE = "ProfessionForge"

-- Items to bring, the largest shortage first.
function UI.ShoppingItems(missing, take)
    local items = {}
    for item in pairs(missing) do table.insert(items, item) end
    for item in pairs(take) do if not missing[item] then table.insert(items, item) end end
    local function amount(item) return (missing[item] or 0) * 1000 + (take[item] or 0) end
    table.sort(items, function(a, b)
        if amount(a) ~= amount(b) then return amount(a) > amount(b) end
        return a < b
    end)
    return items
end

-- "4  in bank: 2  others: 3": red is missing, blue waits in the bank, violet in the mail or with another character.
-- A missing item that merchants always have is yellow.
function UI.ShoppingAmounts(item, missing, take)
    local parts = {}
    local others = math.min(missing or 0, PF.Game.Storage.Elsewhere(item))
    local sold = missing and PF.Game.Bags.Sold(item)
    if missing then table.insert(parts, UI.Paint(sold and L["merchant: %d"]:format(missing) or missing, sold and C.vendor or C.short)) end
    if take then table.insert(parts, UI.Paint(L["bank: %d"]:format(take), C.bank)) end
    if others > 0 then table.insert(parts, UI.Paint(L["others: %d"]:format(others), C.others)) end
    return table.concat(parts, "  ")
end

-- What is missing for the whole queue: a few lines, the rest as a number.
local missingList
local MISSING_WIDTH = UI.grid.inner - 8
local function missingText(missing, take)
    local items, lines = UI.ShoppingItems(missing, take), {}
    for i, item in ipairs(items) do
        if i == MISSING_LINES and #items > MISSING_LINES then
            table.insert(lines, L["and %d more"]:format(#items - i + 1))
            break
        end
        local amounts = UI.ShoppingAmounts(item, missing[item], take[item])
        table.insert(lines, UI.FitName(missingList, MISSING_WIDTH, "%s  %s", UI.ItemName(item), amounts))
    end
    return table.concat(lines, "\n")
end

-- onOpen(recipe) is called when a row is clicked.
function UI.QueuePanel(parent, onOpen, onTab)
    local panel = UI.Panel(parent)
    local selected -- entry that the buttons under the list change
    local nextRow
    local refresh

    local tabs = UI.RightTabs(panel, onTab)

    local list = UI.List(panel, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.count = UI.Text(row, nil, nil, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
        row.name:SetHeight(14)
    end, function(row, value)
        row.icon:SetPoint("LEFT", value.wanted and 4 or 20, 0) -- crafted reagents are indented
        UI.SetIcon(row.icon, Recipes.Icon(value.recipe))
        row.name:SetText((Locales.Name("recipes", value.recipe)))
        row.name:SetTextColor(unpack(value.wanted and C.text or C.muted))
        if not value.wanted then
            row.count:SetText(value.count)
        else
            local color = value.count >= value.wanted and C.enough or C.short
            row.count:SetText(UI.Paint(value.count .. " / " .. value.wanted, color))
            if value.entry == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.18) end
        end
    end, function(value)
        if UI.LinkRecipe(value.recipe) then return end
        selected = value.entry
        onOpen(value.recipe)
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -36)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 230)
    local empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -40)

    -- Changes of the selected entry.
    local tools = UI.ButtonRow(panel, 204, {
        { "Up", function() Queue.Move(selected, -1) end },
        { "Down", function() Queue.Move(selected, 1) end },
        { "-", function() Queue.Change(selected, -1) end },
        { "+", function() Queue.Change(selected, 1) end },
        { "Remove", function() Queue.Remove(selected) end },
    })
    local missingTitle = UI.Text(panel, "GameFontNormalSmall", C.title)
    missingTitle:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", G.margin + 4, 196)
    missingList = UI.Lines(panel, MISSING_WIDTH)
    missingList:SetPoint("TOPLEFT", missingTitle, "BOTTOMLEFT", 0, -4)

    local status = UI.Status(panel)
    local progress = UI.CraftBar(panel, false) -- under the status while the queue crafts
    progress:SetPoint("BOTTOMLEFT", G.margin, G.status)
    local secondary = UI.ButtonRow(panel, G.upper, {
        { "Shopping list", function() UI.ToggleShopping() end },
        { "Skip", function() Queue.Move(nextRow.entry, "last") end },
        { "Clear", Queue.Clear },
    })
    local secondaryOrder = { secondary["Shopping list"], secondary.Skip, secondary.Clear }
    -- Named, so a key can press it, see Bindings.xml.
    local go = UI.Button(panel, G.inner, function()
        if Queue.IsCrafting() then Queue.Stop() else Queue.Next() end
    end, "ProfessionForgeNext")
    go:SetPoint("BOTTOMLEFT", G.margin, G.lower)
    local stopOverlay = UI.StopOverlay(go, Queue.Stop)

    function refresh()
        local entries = Queue.Entries()
        local rows, missing, take = Queue.Plan()
        local crafting = Queue.IsCrafting()
        local byHand = crafting and Queue.Batch().byHand
        nextRow = PF.Engine.Queue.Next(rows)
        local found
        for _, entry in ipairs(entries) do found = found or entry == selected end
        if not found then selected = entries[1] end

        _G.BINDING_NAME_PROFESSIONFORGE_NEXT = L["Queue: next or stop"]
        tabs:Refresh("queue")
        list:SetValues(rows, true)
        empty:SetText(#entries == 0 and L["The queue is empty. Choose a recipe and press \"To queue\"."] or "")
        for key, button in pairs(tools) do
            button.label:SetText(key:match("%a") and L[key] or key)
            button:SetUsable(#entries > 0)
        end
        missingTitle:SetText((next(missing) or next(take)) and L["Missing in the bags:"] or "")
        missingList:SetText(missingText(missing, take))

        local text, color = UI.CraftStatus(false)
        local busy = progress:Refresh()
        status:ClearAllPoints()
        status:SetPoint("BOTTOMLEFT", G.margin + 4, G.status + (busy and 24 or 0))
        if not text and nextRow then
            text = L["Next: %s, %d"]:format((Locales.Name("recipes", nextRow.recipe)), nextRow.count)
        elseif not text and #entries > 0 then
            text, color = L["Not enough reagents"], C.short
        end
        status:SetText(text or "")
        status:SetTextColor(unpack(color or C.muted))

        local line = nextRow and Recipes.Profession(nextRow.recipe)
        go.label:SetText(crafting and not byHand and L["Stop"]
            or line and line ~= TradeSkill.Current() and L["Open: %s"]:format((Locales.Name("professions", line)))
            or L["Craft next"])
        go:SetUsable(not byHand and (crafting or nextRow ~= nil))
        stopOverlay:SetShownSafe(crafting and not byHand)
        secondary["Shopping list"].label:SetText(L["Shopping list"])
        secondary.Skip.label:SetText(L["Skip"])
        secondary.Skip.hint = L["Move this craft to the end of the queue"]
        secondary.Skip:SetUsable(not crafting and nextRow ~= nil and #entries > 1)
        secondary.Clear.label:SetText(L["Clear"])
        secondary.Clear:SetUsable(#entries > 0)
        UI.FitRow(secondaryOrder, G.inner)
        local sx = G.margin
        for _, b in ipairs(secondaryOrder) do
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", sx, G.upper)
            sx = sx + b:GetWidth() + G.space
        end
    end
    panel.Refresh = refresh
    return panel
end
