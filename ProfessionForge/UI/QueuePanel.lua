local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C, G = UI.colors, UI.grid
local Recipes, Queue, TradeSkill, Bags, Storage = PF.Engine.Recipes, PF.Game.Queue, PF.Game.TradeSkill, PF.Game.Bags, PF.Game.Storage

local MISSING_ROWS = 3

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

-- Pure Queue drawer (shown on the right of Craft mode only; no duplicate tabs).
-- onOpen(recipe) shows a recipe in the middle column.
function UI.QueuePanel(parent, onOpen)
    local panel = UI.Panel(parent)
    local selected -- entry that the buttons under the list change
    local nextRow
    local refresh

    -- Clean header: title on the left, Clear button on the right (no duplicate "Queue" tab!).
    local title = UI.Text(panel, "GameFontNormal", C.title)
    title:SetPoint("TOPLEFT", G.margin + 4, -G.margin - 4)
    local clearBtn = UI.Button(panel, G.third, Queue.Clear)
    clearBtn:SetPoint("TOPRIGHT", -G.margin, -G.margin)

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
    list:SetPoint("BOTTOMRIGHT", -G.margin, 232)
    local empty = UI.Lines(list, G.inner - 40, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -40)

    -- Changes of the selected entry.
    local tools = UI.ButtonRow(panel, 206, {
        { "Up", function() Queue.Move(selected, -1) end },
        { "Down", function() Queue.Move(selected, 1) end },
        { "-", function() Queue.Change(selected, -1) end },
        { "+", function() Queue.Change(selected, 1) end },
        { "Remove", function() Queue.Remove(selected) end },
    })

    -- Compact missing-materials preview using the SAME unified icon cells (zero prose!).
    local missingTitle = UI.Text(panel, "GameFontNormalSmall", C.title)
    missingTitle:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", G.margin + 4, 198)
    local missingRows = {}
    for i = 1, MISSING_ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", G.margin + 2, 182 - (i - 1) * 18)
        row:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", -G.margin, 182 - (i - 1) * 18)
        row.cells = UI.MaterialCells(row)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", 2, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self) if self.item then UI.ShowReagentTooltip(self, self.item) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self) if self.item then UI.LinkItem(self.item) end end)
        row:Hide()
        missingRows[i] = row
    end
    local missingMore = UI.Text(panel, nil, C.muted)
    missingMore:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", G.margin + 4, 182 - MISSING_ROWS * 18)

    local status = UI.Status(panel)
    local progress = UI.CraftBar(panel, false) -- under the status while the queue crafts
    progress:SetPoint("BOTTOMLEFT", G.margin, G.status)
    local secondary = UI.ButtonRow(panel, G.upper, {
        { "Shopping list", function() UI.ToggleShopping() end },
        { "Skip", function() Queue.Move(nextRow.entry, "last") end },
    })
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
        title:SetText(#entries > 0 and L["Queue: %d"]:format(#entries) or L["Queue"])
        clearBtn.label:SetText(L["Clear"])
        clearBtn:SetWidth(math.max(76, clearBtn.label:GetStringWidth() + 14))
        clearBtn:SetUsable(#entries > 0)

        list:SetValues(rows, true)
        empty:SetText(#entries == 0 and L["The queue is empty. Choose a recipe and press \"To queue\"."] or "")
        for key, button in pairs(tools) do
            button.label:SetText(key:match("%a") and L[key] or key)
            button:SetUsable(#entries > 0)
        end

        local items = UI.ShoppingItems(missing, take)
        missingTitle:SetText(#items > 0 and L["Missing in the bags:"] or "")
        for i = 1, MISSING_ROWS do
            local item, row = items[i], missingRows[i]
            if item then
                row.item = item
                local miss, tk = missing[item] or 0, take[item] or 0
                local used = row.cells:Set({
                    missing = miss, take = tk,
                    others = Storage.LocalElsewhere(item),
                    remote = Storage.RemoteElsewhere(item),
                    sold = Bags.Sold(item) ~= nil,
                }, 4)
                row.name:SetText(UI.ItemName(item))
                row.name:SetPoint("RIGHT", -used - 4, 0)
                row:Show()
            else
                row.item = nil
                row:Hide()
            end
        end
        missingMore:SetText(#items > MISSING_ROWS and L["and %d more"]:format(#items - MISSING_ROWS) or "")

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
    end
    local TOOL_KEYS = { "Up", "Down", "-", "+", "Remove" }
    local SEC_KEYS = { "Shopping list", "Skip" }
    local function fitRow(row, keys, y, inner)
        local w = (inner - (#keys - 1) * G.space) / #keys
        for i, k in ipairs(keys) do
            local b = row[k]
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", G.margin + (i - 1) * (w + G.space), y)
        end
    end
    function panel:SetColumnWidth(w)
        local inner = math.max(240, w - 2 * G.margin)
        self:SetWidth(w)
        empty:SetWidth(inner - 32)
        status:SetWidth(inner - 8)
        go:SetWidth(inner)
        progress:SetWidth(inner)
        fitRow(tools, TOOL_KEYS, 206, inner)
        fitRow(secondary, SEC_KEYS, G.upper, inner)
    end
    panel.Refresh = refresh
    return panel
end
