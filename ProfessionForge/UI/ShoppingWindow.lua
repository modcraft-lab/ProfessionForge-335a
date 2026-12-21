local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Queue, Plan, Shopping = PF.Game.Queue, PF.Game.Plan, PF.Game.Shopping

-- The list opens by itself in these places.
local OPENS = { merchant = "shopAtMerchant", bank = "shopAtBank", auction = "shopAtAuction" }

local window
local openedHere -- the place that opened the window, so it closes together with that place
local mode, planLine = "queue", nil

local function currentList()
    if mode == "plan" and planLine then return Plan.Shopping(planLine) end
    local _, missing, take = Queue.Plan()
    return missing, take
end

local function refresh()
    local missing, take = currentList()
    local place = Shopping.Place()
    local offers, cost = Shopping.Offers(missing)
    window.missing, window.take, window.offers = missing, take, offers
    if mode == "plan" and planLine then
        window.title:SetText(UI.FitName(window.title, G.column - 44, L["Plan: %s"], (Locales.Name("professions", planLine))))
    else
        window.title:SetText(L["Shopping list"])
    end
    window.list:SetValues(UI.ShoppingItems(missing, take), true)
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
    window:SetHeight(420)
    window:SetFrameStrata("DIALOG")
    UI.Movable(window, "shoppingPosition", { "RIGHT", "RIGHT", -60, 40 })
    window.title = UI.Text(window, "GameFontNormalLarge", C.title, "CENTER")
    window.title:SetPoint("TOP", 0, -14)
    local close = UI.Button(window, 22, function() window:Hide() end)
    close.label:SetText("X")
    close:SetPoint("TOPRIGHT", -10, -10)

    local panel = UI.Panel(window)
    panel:SetPoint("TOPLEFT", G.margin, -40)
    panel:SetPoint("BOTTOMRIGHT", -G.margin, 78)
    window.list = UI.List(panel, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(20)
        row.icon:SetHeight(20)
        row.icon:SetPoint("LEFT", 4, 0)
        row.count = UI.Text(row, nil, nil, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self) UI.ShowReagentTooltip(self, self.value) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, item)
        local offer = window.offers[item]
        UI.SetIcon(row.icon, PF.Data.items[item][1])
        row.name:SetText(UI.ItemName(item))
        row.count:SetText(UI.ShoppingAmounts(item, window.missing[item], window.take[item])
            .. (offer and "  " .. UI.Money(offer.cost) or ""))
    end, function(item)
        if UI.LinkItem(item) then return end
        Shopping.Search(GetItemInfo(item) or PF.Locales.ClientName("items", item))
    end)
    window.list:SetPoint("TOPLEFT", G.margin, -G.margin)
    window.list:SetPoint("BOTTOMRIGHT", -G.margin, G.margin)
    window.empty = UI.Lines(window.list, G.inner - 40, nil, C.muted, "CENTER")
    window.empty:SetPoint("TOP", 0, -40)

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

local function open(place, newMode, line)
    if not window then create() end
    openedHere = place
    mode, planLine = newMode or "queue", line
    window:Show()
    refresh()
end

function UI.ToggleShopping()
    if window and window:IsShown() and mode == "queue" then window:Hide() else open(nil, "queue", nil) end
end

function UI.OpenPlanShopping(line)
    if window and window:IsShown() and mode == "plan" and planLine == line then
        window:Hide()
    else
        open(nil, "plan", line)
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
