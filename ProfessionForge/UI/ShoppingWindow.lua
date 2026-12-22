local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Queue, Plan, Shopping, Bags, Storage = PF.Game.Queue, PF.Game.Plan, PF.Game.Shopping, PF.Game.Bags, PF.Game.Storage

-- The list opens by itself in these places.
local OPENS = { merchant = "shopAtMerchant", bank = "shopAtBank", auction = "shopAtAuction" }

local window
local openedHere -- the place that opened the window, so it closes together with that place
local mode, planLine, planStage = "queue", nil, nil

local function currentRows()
    if mode == "plan" and planLine then
        local rows, missing, take, mainSet = {}, {}, {}, {}
        for _, e in ipairs((Plan.Checklist(planLine, planStage))) do
            if e.missing > 0 then missing[e.item] = e.missing end
            if e.take > 0 then take[e.item] = e.take end
            if e.missing > 0 or e.take > 0 then
                mainSet[e.item] = true
                table.insert(rows, e)
            end
        end
        local altMats = Plan.PlanAltMaterials(planLine, planStage, mainSet)
        if #altMats > 0 then
            table.insert(rows, { heading = L["Alternative materials (optional)"] })
            for _, ae in ipairs(altMats) do table.insert(rows, ae) end
        end
        return rows, missing, take
    end
    local _, missing, take = Queue.Plan()
    local rows = {}
    for _, item in ipairs(UI.ShoppingItems(missing, take)) do
        local miss, tk = missing[item] or 0, take[item] or 0
        table.insert(rows, {
            item = item, missing = miss, take = tk,
            others = Storage.Elsewhere(item),
            sold = Bags.Sold(item) ~= nil,
        })
    end
    return rows, missing, take
end

local function refresh()
    local rows, missing, take = currentRows()
    local place = Shopping.Place()
    local offers, cost = Shopping.Offers(missing)
    window.missing, window.take, window.offers = missing, take, offers
    if mode == "plan" and planLine then
        local profName = Locales.Name("professions", planLine)
        if planStage then
            local low = planStage == 1 and 1 or (planStage - 1) * 75
            profName = profName .. " (" .. low .. "–" .. (planStage * 75) .. ")"
        end
        window.title:SetText(UI.FitName(window.title, G.column - 44, L["Plan: %s"], profName))
    else
        window.title:SetText(L["Shopping list"])
    end
    window.list:SetValues(rows, true)
    window.legend()
    local emptyText = mode == "plan" and L["Everything for the plan is in the bags."] or L["Everything for the queue is in the bags."]
    window.empty:SetText(#window.list.values == 0 and emptyText or "")

    local hint, action, usable = L["Open a merchant, the bank or the auction house, and the list will help there."], nil, false
    if place == "merchant" then
        hint = next(offers) and L["The merchant sells what is priced in the list."] or L["This merchant sells nothing from the list."]
        action = next(offers) and L["Buy: %s"]:format(UI.Money(cost)) or L["Buy"]
        usable = next(offers) ~= nil and Shopping.CanPay(cost)
        if next(offers) and not usable then hint = L["Not enough money"] end
    elseif place == "bank" then
        hint = next(take) and L["Exact amounts will move to your bags."] or L["The bank has nothing from the list."]
        action, usable = L["Take from the bank"], next(take) ~= nil
    elseif place == "auction" then
        hint = L["Click an item to search for it at the auction."]
    end
    window.hint:SetText(hint)
    window.go.label:SetText(action or L["Close"])
    window.go:SetUsable(action == nil or usable and not Shopping.IsBusy())
end

local function create()
    window = UI.Panel(UIParent, "ProfessionForgeShopping", true)
    window:SetWidth(G.column + 2 * G.margin)
    window:SetHeight(436)
    window:SetFrameStrata("DIALOG")
    UI.Movable(window, "shoppingPosition", { "RIGHT", "RIGHT", -60, 40 })
    window.title = UI.Text(window, "GameFontNormalLarge", C.title, "CENTER")
    window.title:SetPoint("TOP", 0, -14)
    local close = UI.Button(window, 22, function() window:Hide() end)
    close.label:SetText("X")
    close:SetPoint("TOPRIGHT", -10, -10)

    local panel = UI.Panel(window)
    panel:SetPoint("TOPLEFT", G.margin, -40)
    panel:SetPoint("BOTTOMRIGHT", -G.margin, 94)
    window.list = UI.List(panel, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(20)
        row.icon:SetHeight(20)
        row.icon:SetPoint("LEFT", 4, 0)
        row.cells = UI.MaterialCells(row)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self)
            if self.value and self.value.item then UI.ShowReagentTooltip(self, self.value.item, self.value) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        row.name:ClearAllPoints()
        if entry.heading then
            UI.Toggle(row.icon, false)
            row.cells:Set(nil)
            row.name:SetPoint("LEFT", 8, 0)
            row.name:SetPoint("RIGHT", -8, 0)
            row.name:SetText(entry.heading)
            row.name:SetTextColor(unpack(C.title))
            row:SetAlpha(1)
            return
        end
        UI.Toggle(row.icon, true)
        local offer = window.offers[entry.item]
        UI.SetIcon(row.icon, PF.Data.items[entry.item][1])
        local label = UI.ItemName(entry.item)
        if entry.altItems and #entry.altItems > 0 then
            label = label .. UI.Paint(" (+" .. #entry.altItems .. ")", C.title)
        end
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetText(label)
        row.name:SetTextColor(unpack(C.text))
        entry.offerCost = offer and offer.cost or nil
        local used = row.cells:Set(entry, 6, next(window.offers) ~= nil)
        row.name:SetPoint("RIGHT", -used - 4, 0)
        row:SetAlpha(entry.isAlt and 0.85 or 1)
    end, function(entry)
        if not entry or entry.heading then return end
        if UI.LinkItem(entry.item) then return end
        Shopping.Search(GetItemInfo(entry.item) or PF.Locales.ClientName("items", entry.item))
    end)
    window.list:SetPoint("TOPLEFT", G.margin, -G.margin)
    window.list:SetPoint("BOTTOMRIGHT", -G.margin, G.margin)
    window.empty = UI.Lines(window.list, G.inner - 40, nil, C.muted, "CENTER")
    window.empty:SetPoint("TOP", 0, -40)

    window.legend = UI.PlaceLegend(window, G.margin + 8, 76, G.inner, { "bags", "bank", "others", "vendor" })
    window.hint = UI.Lines(window, G.inner, nil, C.muted, "CENTER")
    window.hint:SetPoint("BOTTOM", 0, 42)
    window.go = UI.Button(window, G.column, function()
        local place = Shopping.Place()
        if place == "merchant" then
            Shopping.Buy(window.missing)
        elseif place == "bank" then
            Shopping.Take(window.take)
        else
            window:Hide()
        end
    end)
    window.go:SetPoint("BOTTOM", 0, 12)
end

local function open(place, newMode, line, stage)
    if not window then create() end
    openedHere = place
    mode, planLine, planStage = newMode or "queue", line, stage
    window:Show()
    refresh()
end

function UI.ToggleShopping()
    if window and window:IsShown() and mode == "queue" then window:Hide() else open(nil, "queue", nil, nil) end
end

function UI.OpenPlanShopping(line, stage)
    if window and window:IsShown() and mode == "plan" and planLine == line and planStage == stage then
        window:Hide()
    else
        open(nil, "plan", line, stage)
    end
end

-- A button above the merchant window, shown while the merchant sells something the queue needs.
local buyButton
local function createBuyButton()
    buyButton = UI.Button(MerchantFrame, 341, function()
        local _, missing = Queue.Plan()
        Shopping.Buy(missing)
    end)
    -- Outside, as wide as the visible part: ElvUI moves the goods up and leaves no room inside.
    buyButton:SetPoint("BOTTOMLEFT", MerchantFrame, "TOPLEFT", 11, -6)
    buyButton:SetClampedToScreen(true)
    buyButton:HookScript("OnEnter", function(self)
        for item, offer in pairs(self.offers) do
            GameTooltip:AddDoubleLine(UI.ItemName(item) .. " x" .. offer.count, UI.Money(offer.cost), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
end

local function updateBuyButton()
    local offers, cost = {}, 0
    if Shopping.Place() == "merchant" and Core.Option("merchantButton") then
        local _, missing = Queue.Plan()
        offers, cost = Shopping.Offers(missing)
    end
    if next(offers) and not buyButton then createBuyButton() end
    if not buyButton then return end
    local canPay = Shopping.CanPay(cost)
    buyButton.offers = offers
    buyButton.hint = L["For the ProfessionForge queue"]
    buyButton.label:SetText((canPay and L["Buy reagents: %s"] or L["Not enough money: %s"]):format(UI.Money(cost)))
    buyButton:SetUsable(canPay and not Shopping.IsBusy())
    UI.Toggle(buyButton, next(offers) ~= nil)
end

local function update()
    if window and window:IsShown() then refresh() end
    updateBuyButton()
end
for _, message in ipairs({ "QUEUE_CHANGED", "PLAN_CHANGED", "BAGS_CHANGED", "SHOPPING_CHANGED", "STORAGE_CHANGED", "OPTION_CHANGED" }) do Core.On(message, update) end

Core.On("PLACE_CHANGED", function(place)
    local _, missing, take = Queue.Plan()
    local useful
    if place == "bank" then
        useful = next(take) ~= nil
    elseif place == "merchant" then
        useful = next((Shopping.Offers(missing))) ~= nil
    elseif place then
        useful = next(missing) ~= nil
    end
    updateBuyButton()
    if useful and Core.Option(OPENS[place]) and not (window and window:IsShown()) then
        open(place, "queue", nil)
    elseif not place and openedHere then
        openedHere = nil
        window:Hide()
    elseif window and window:IsShown() then
        refresh()
    end
end)
