local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C, G = UI.colors, UI.grid
local Recipes, Queue, TradeSkill, Bags, Storage = PF.Engine.Recipes, PF.Game.Queue, PF.Game.TradeSkill, PF.Game.Bags, PF.Game.Storage

local MISSING_ROWS = 3
local TOOLS = 206          -- height of the row that changes the selected entry
local SIDE, QTY = 30, 48   -- widths of the - and + buttons and of the amount between them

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
    local refresh, qty

    -- Clean header: title on the left, Clear button on the right (no duplicate "Queue" tab!).
    local title = UI.Text(panel, "GameFontNormal", C.title)
    title:SetPoint("TOPLEFT", G.margin + 4, -G.margin - 4)
    local clearBtn = UI.Button(panel, G.detailThird, Queue.Clear)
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
        row:SetScript("OnEnter", function(self)
            if self.value and self.value.recipe then UI.ShowSourcesTooltip(self, self.value.recipe) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, value)
        row.icon:SetPoint("LEFT", value.wanted and 4 or 20, 0) -- crafted reagents are indented
        UI.SetIcon(row.icon, Recipes.Icon(value.recipe))
        row.name:SetText((Locales.Name("recipes", value.recipe)))
        row.name:SetTextColor(unpack(value.wanted and C.text or C.muted))
        if not value.wanted then
            row.count:SetText(value.count)
        else
            -- How many are left to make, as for the reagents. Two numbers with a slash read as progress: "4 / 4 are done".
            local short = value.count < value.wanted
            row.count:SetText(UI.Paint(short and L["%d, enough for %d"]:format(value.wanted, value.count) or value.wanted,
                short and C.short or C.enough))
            if value.entry == selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.18) end
        end
    end, function(value)
        if UI.LinkRecipe(value.recipe) then return end
        qty:ClearFocus() -- a number typed so far belongs to the entry selected before
        selected = value.entry
        onOpen(value.recipe)
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -36)
    list:SetPoint("BOTTOMRIGHT", -G.margin, 232)
    local empty = UI.Lines(list, G.detailInner - 40, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -40)

    -- Changes of the selected entry: Up, Down, -, the amount, +, Remove.
    local tools, x = {}, G.margin
    local function place(part, width)
        part:SetPoint("BOTTOMLEFT", x, TOOLS)
        x = x + width + G.space
    end
    local function tool(key, width, onClick)
        tools[key] = UI.Button(panel, width, onClick)
        place(tools[key], width)
    end
    local function step(by)
        qty:ClearFocus() -- counts from the number typed so far
        if selected then Queue.Change(selected, by) end
    end
    local wide = (G.detailInner - 2 * SIDE - QTY - 5 * G.space) / 3
    tool("Up", wide, function() Queue.Move(selected, -1) end)
    tool("Down", wide, function() Queue.Move(selected, 1) end)
    tool("-", SIDE, function() step(UI.Step(-1)) end)
    qty = UI.EditBox(panel, QTY, function() end)
    place(qty.panel, QTY)
    tool("+", SIDE, function() step(UI.Step(1)) end)
    tool("Remove", wide, function() Queue.Remove(selected) end)
    qty:SetNumeric(true)
    qty:SetJustifyH("CENTER")
    UI.StepByWheel(qty, step)

    -- The entry a number is being typed for, and what the field said at the start. Without a change nothing is
    -- applied: the queue may have crafted some meanwhile, and the old number would bring them back.
    local edited, before
    local function showCount() qty:SetText(selected and tostring(selected.left) or "") end
    local function apply(always)
        local entry, text = edited, qty:GetText()
        edited = nil
        if entry and (always or text ~= before) then Queue.SetCount(entry, tonumber(text) or entry.left) end
    end
    qty:SetScript("OnEditFocusGained", function() edited, before = selected, qty:GetText() end)
    qty:SetScript("OnEditFocusLost", function()
        apply(false)
        showCount()
    end)
    qty:SetScript("OnEnterPressed", function()
        apply(true)
        qty:ClearFocus()
    end)
    qty:SetScript("OnEscapePressed", function()
        edited = nil
        qty:ClearFocus()
    end)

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

    local status = UI.Status(panel, nil, G.detailInner - 8)
    local progress = UI.CraftBar(panel, false, G.detailInner) -- under the status while the queue crafts
    progress:SetPoint("BOTTOMLEFT", G.margin, G.status)
    local secondary = UI.ButtonRow(panel, G.upper, {
        { "Shopping list", function() UI.ToggleShopping() end },
        { "Skip", function() Queue.Move(nextRow.entry, "last") end },
    }, G.detailInner)
    -- Named, so a key can press it, see Bindings.xml.
    local go = UI.Button(panel, G.detailInner, function()
        local crafting = Queue.IsCrafting()
        qty:ClearFocus() -- a number typed so far counts; a smaller one may already stop the batch
        if crafting then Queue.Stop() else Queue.Next() end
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
        tools["-"].hint = L["Shift: ±5, Ctrl: ±10"]
        tools["+"].hint = tools["-"].hint
        if edited and edited ~= selected then -- its entry is finished or removed
            edited = nil
            qty:ClearFocus()
        end
        if not qty:HasFocus() then showCount() end
        qty:EnableMouse(#entries > 0)
        qty.panel:SetAlpha(#entries > 0 and 1 or 0.4)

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
    panel.Refresh = refresh
    return panel
end
