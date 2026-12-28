local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Queue, Plan, Shopping, Bags, Storage = PF.Game.Queue, PF.Game.Plan, PF.Game.Shopping, PF.Game.Bags, PF.Game.Storage

-- The list opens by itself in these places.
local OPENS = { merchant = "shopAtMerchant", bank = "shopAtBank", auction = "shopAtAuction" }
local DEF_W, DEF_H = G.column + 2 * G.margin, 436
local MIN_W, MIN_H, MAX_W, MAX_H = DEF_W, 260, 640, 720
local FLAT = "Interface\\Buttons\\WHITE8X8"

local window
local openedHere -- the place that opened the window, so it closes together with that place
local mode, planLine, planStage = "queue", nil, nil
local lastW, lastH = 0, 0

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, math.floor((v or lo) + 0.5))) end

local function updateTitle()
    if not window then return end
    local w = window:GetWidth() or DEF_W
    local maxW = math.max(120, w - 56)
    if mode == "plan" and planLine then
        local profName = Locales.Name("professions", planLine)
        if planStage then
            local low = planStage == 1 and 1 or (planStage - 1) * 75
            profName = profName .. " (" .. low .. "–" .. (planStage * 75) .. ")"
        end
        window.title:SetText(UI.FitName(window.title, maxW, L["Plan: %s"], profName))
    else
        window.title:SetText(L["Shopping list"])
    end
end

local function syncSize(force)
    if not window or (not force and UI._moving) then return end
    local w = math.floor((window:GetWidth() or DEF_W) + 0.5)
    local h = math.floor((window:GetHeight() or DEF_H) + 0.5)
    if not force and w == lastW and h == lastH then return end
    lastW, lastH = w, h
    -- During live resize, anchored rows stretch natively in C++ and list:OnSizeChanged rebuilds only every 24 px;
    -- defer legend/title font measurements and full SetValues until mouse release (force = true) for 0 stutter.
    if force then
        window.legend(math.max(240, w - 2 * G.margin - 16))
        updateTitle()
        if window.list.values then window.list:SetValues(window.list.values, true) end
    end
end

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
            others = Storage.LocalElsewhere(item),
            remote = Storage.RemoteElsewhere(item),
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
    updateTitle()
    window.list:SetValues(rows, true)
    window.legend(math.max(240, (window:GetWidth() or DEF_W) - 2 * G.margin - 16))
    local emptyText = mode == "plan" and L["Everything for the plan is in the bags."] or L["Everything for the queue is in the bags."]
    window.empty:SetText(#window.list.values == 0 and emptyText or "")

    local hint, action, usable = L["Open a merchant, bank or auction house."], nil, false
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
    local saved = Core.char.shoppingSize
    local initW = saved and clamp(saved[1], MIN_W, MAX_W) or DEF_W
    local initH = saved and clamp(saved[2], MIN_H, MAX_H) or DEF_H
    window:SetWidth(initW)
    window:SetHeight(initH)
    window:SetResizable(true)
    window:SetMinResize(MIN_W, MIN_H)
    window:SetMaxResize(MAX_W, MAX_H)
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
        if entry.conv and entry.conv > 0 then
            label = label .. " " .. UI.Paint(L["(+%d from raw)"]:format(entry.conv), C.craft)
        end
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
    window.empty = UI.Text(window.list, nil, C.muted, "CENTER")
    window.empty:SetPoint("TOPLEFT", 12, -40)
    window.empty:SetPoint("TOPRIGHT", -12, -40)
    window.empty:SetHeight(14)

    window.legend = UI.PlaceLegend(window, G.margin + 8, 74, math.max(260, initW - 2 * G.margin - 16), { "bags", "bank", "others", "remote", "vendor" })
    window.hint = UI.Text(window, nil, C.muted, "CENTER")
    window.hint:SetPoint("BOTTOMLEFT", G.margin + 8, 47)
    window.hint:SetPoint("BOTTOMRIGHT", -(G.margin + 8), 47)
    window.hint:SetHeight(14)
    window.go = UI.Button(window, math.max(180, initW - 44), function()
        local place = Shopping.Place()
        if place == "merchant" then
            Shopping.Buy(window.missing)
        elseif place == "bank" then
            Shopping.Take(window.take)
        else
            window:Hide()
        end
    end)
    window.go:SetPoint("BOTTOMLEFT", 22, 12)
    window.go:SetPoint("BOTTOMRIGHT", -22, 12)

    -- Bottom-right diagonal bronze-gold resize grip: drag to resize width/height, right-click to reset.
    local grip = CreateFrame("Frame", nil, window)
    grip:SetWidth(16)
    grip:SetHeight(16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:EnableMouse(true)
    local lines = {}
    for _, seg in ipairs({ { 10, 2 }, { 6, 2 }, { 2, 2 } }) do
        local n = seg[1]
        for k = 0, n - 1 do
            local px = grip:CreateTexture(nil, "OVERLAY")
            px:SetTexture(FLAT)
            px:SetWidth(1)
            px:SetHeight(1)
            px:SetPoint("BOTTOMRIGHT", -(seg[2] + k), seg[2] + n - 1 - k)
            px:SetVertexColor(unpack(C.buttonEdge))
            table.insert(lines, px)
        end
    end
    local function paintGrip(color)
        for _, px in ipairs(lines) do px:SetVertexColor(unpack(color)) end
    end
    grip:SetScript("OnEnter", function(self)
        paintGrip(C.activeEdge)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Drag: resize the window"], unpack(C.title))
        GameTooltip:AddLine(L["Right click: default size"], 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        paintGrip(C.buttonEdge)
        GameTooltip:Hide()
    end)
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            window:StartSizing("BOTTOMRIGHT")
        elseif button == "RightButton" then
            window:SetWidth(DEF_W)
            window:SetHeight(DEF_H)
            Core.char.shoppingSize = nil
            UI.Pin(window, "shoppingPosition")
            syncSize(true)
        end
    end)
    grip:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        window:StopMovingOrSizing()
        UI.Pin(window, "shoppingPosition")
        Core.char.shoppingSize = { clamp(window:GetWidth(), MIN_W, MAX_W), clamp(window:GetHeight(), MIN_H, MAX_H) }
        syncSize(true)
    end)
    window.grip = grip
    window:SetScript("OnSizeChanged", function() syncSize(false) end)
    window:SetScript("OnHide", function(self) self:StopMovingOrSizing() end)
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

function UI.MerchantBuyShown()
    return buyButton ~= nil and buyButton:IsShown()
end

local function updateBuyButton()
    local offers, cost = {}, 0
    if Shopping.Place() == "merchant" and Core.Option("merchantButton") then
        local _, missing = Queue.Plan()
        offers, cost = Shopping.Offers(missing)
    end
    if next(offers) and not buyButton then createBuyButton() end
    if not buyButton then
        Core.Emit("MERCHANT_BUY_CHANGED")
        return
    end
    local canPay = Shopping.CanPay(cost)
    buyButton.offers = offers
    buyButton.hint = L["For the ProfessionForge queue"]
    buyButton.label:SetText((canPay and L["Buy reagents: %s"] or L["Not enough money: %s"]):format(UI.Money(cost)))
    buyButton:SetUsable(canPay and not Shopping.IsBusy())
    UI.Toggle(buyButton, next(offers) ~= nil)
    Core.Emit("MERCHANT_BUY_CHANGED")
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
