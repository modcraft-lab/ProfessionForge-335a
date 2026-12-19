local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors
local Recipes, Queue, TradeSkill, Bags = PF.Engine.Recipes, PF.Game.Queue, PF.Game.TradeSkill, PF.Game.Bags

local MISSING_LINES = 5

_G.BINDING_HEADER_PROFESSIONFORGE = "ProfessionForge"

-- Words for PF.Game.Queue.Reason(); an error of the game comes with its own text.
local function reasonText(reason)
    if type(reason) == "table" then return reason.text end
    if reason == "target" then return L["Choose an item to enchant"] end
    return reason == "stopped" and L["Stopped"] or L["Interrupted"]
end

-- What is missing for the whole queue: a few lines, the rest as a number.
local function missingText(missing)
    local items, lines = {}, {}
    for item in pairs(missing) do table.insert(items, item) end
    table.sort(items, function(a, b)
        if missing[a] ~= missing[b] then return missing[a] > missing[b] end
        return a < b
    end)
    for i, item in ipairs(items) do
        if i == MISSING_LINES and #items > MISSING_LINES then
            table.insert(lines, L["and %d more"]:format(#items - i + 1))
            break
        end
        local bank = Bags.CountWithBank(item) - Bags.Count(item)
        table.insert(lines, UI.ItemName(item) .. "  " .. UI.Paint(missing[item], C.short)
            .. (bank > 0 and "  " .. UI.Paint(L["bank: %d"]:format(bank), C.bank) or ""))
    end
    return table.concat(lines, "\n")
end

-- onOpen(recipe) is called when a row is clicked.
function UI.QueuePanel(parent, onOpen)
    local panel = UI.Panel(parent)
    local selected -- entry that the buttons under the list change
    local refresh

    local title = UI.Text(panel, "GameFontNormal", C.title)
    title:SetPoint("TOPLEFT", 12, -12)
    local clear = UI.Button(panel, 76, Queue.Clear)
    clear:SetPoint("TOPRIGHT", -8, -8)

    local list = UI.List(panel, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.count = UI.Text(row, nil, nil, "RIGHT")
        row.count:SetPoint("RIGHT", -4, 0)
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
        selected = value.entry
        onOpen(value.recipe)
        refresh()
    end)
    list:SetPoint("TOPLEFT", 6, -38)
    list:SetPoint("BOTTOMRIGHT", -6, 218)

    local empty = UI.Text(list, nil, C.muted, "CENTER")
    empty:SetPoint("TOPLEFT", 14, -30)
    empty:SetPoint("TOPRIGHT", -14, -30)

    -- Changes of the selected entry.
    local tools, previous = {}, nil
    for _, tool in ipairs({
        { "Up", 50, function() Queue.Move(selected, -1) end },
        { "Down", 50, function() Queue.Move(selected, 1) end },
        { "-", 24, function() Queue.Change(selected, -1) end },
        { "+", 24, function() Queue.Change(selected, 1) end },
        { "Remove", 70, function() Queue.Remove(selected) end },
    }) do
        local button = UI.Button(panel, tool[2], tool[3])
        if previous then button:SetPoint("LEFT", previous, "RIGHT", 4, 0) else button:SetPoint("BOTTOMLEFT", 8, 188) end
        button.key, previous = tool[1], button
        table.insert(tools, button)
    end

    local missingTitle = UI.Text(panel, "GameFontNormalSmall", C.title)
    missingTitle:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 12, 178)
    local missingList = UI.Text(panel)
    missingList:SetPoint("TOPLEFT", missingTitle, "BOTTOMLEFT", 0, -4)
    missingList:SetPoint("RIGHT", -10, 0)
    missingList:SetSpacing(2)

    local status = UI.Text(panel, nil, C.muted)
    status:SetPoint("BOTTOMLEFT", 12, 42)
    status:SetPoint("BOTTOMRIGHT", -12, 42)
    status:SetHeight(28)
    status:SetJustifyV("BOTTOM")

    -- Named, so a key can press it, see Bindings.xml.
    local go = UI.Button(panel, 160, function()
        if Queue.IsCrafting() then Queue.Stop() else Queue.Next() end
    end, "ProfessionForgeNext")
    go:SetPoint("BOTTOMLEFT", 8, 10)
    local skip = UI.Button(panel, 70)
    skip:SetPoint("LEFT", go, "RIGHT", 4, 0)

    function refresh()
        local entries = Queue.Entries()
        local rows, missing = Queue.Plan()
        local batch, crafting = Queue.Batch(), Queue.IsCrafting()
        local nextRow = PF.Engine.Queue.Next(rows)
        local found
        for _, entry in ipairs(entries) do found = found or entry == selected end
        if not found then selected = entries[1] end

        _G.BINDING_NAME_PROFESSIONFORGE_NEXT = L["Queue: next or stop"]
        title:SetText(#entries > 0 and L["Queue: %d"]:format(#entries) or L["Queue"])
        clear.label:SetText(L["Clear"])
        UI.Toggle(clear, #entries > 0)
        list:SetValues(rows, true)
        empty:SetText(#entries == 0 and L["The queue is empty. Choose a recipe and press \"To queue\"."] or "")
        for _, button in ipairs(tools) do
            button.label:SetText(button.key:match("%a") and L[button.key] or button.key)
            UI.Toggle(button, #entries > 0)
        end
        missingTitle:SetText(next(missing) and L["Missing for the queue:"] or "")
        missingList:SetText(missingText(missing))

        local text, color = "", C.muted
        if crafting then
            text = L["Crafting: %s, %d left"]:format((Locales.Name("recipes", batch.recipe)), batch.left)
            local seconds = batch.finish and math.ceil(batch.finish - GetTime()) or 0
            if seconds > 0 then text = text .. " (" .. SecondsToTime(seconds) .. ")" end
        elseif Queue.Reason() then
            text, color = reasonText(Queue.Reason()), C.short
        elseif nextRow then
            text = L["Next: %s, %d"]:format((Locales.Name("recipes", nextRow.recipe)), nextRow.count)
        elseif #entries > 0 then
            text, color = L["Not enough reagents"], C.short
        end
        status:SetText(text)
        status:SetTextColor(unpack(color))

        local line = nextRow and Recipes.Profession(nextRow.recipe)
        go.label:SetText(crafting and L["Stop"]
            or line and line ~= TradeSkill.Current() and L["Open: %s"]:format((Locales.Name("professions", line)))
            or L["Craft next"])
        go:SetUsable(crafting or nextRow ~= nil)
        skip.label:SetText(L["Skip"])
        skip.hint = L["Move this craft to the end of the queue"]
        skip:SetScript("OnClick", function() Queue.Move(nextRow.entry, "last") end)
        UI.Toggle(skip, not crafting and nextRow ~= nil and #entries > 1)
    end
    panel.Refresh = refresh
    PF.Core.On("QUEUE_CHANGED", function() if panel:IsVisible() then refresh() end end)
    return panel
end
