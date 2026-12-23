local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors
local VendorHints = PF.Game.VendorHints

-- Unlearned recipe indicators (I-5):
--   1) Compact header badge above MerchantFrame + per-slot Learn corner icons on MerchantItem1..10ItemButton.
--   2) Compact header badge above ClassTrainerFrame when visiting a tradeskill trainer.
--   3) Single summary line on world NPC mouseover GameTooltip (0 ms in combat).

local LEARN_ICON = "Interface\\AddOns\\ProfessionForge\\Media\\Learn"
local merchantBadge, trainerBadge
local slotMarks = {}
local merchantHooked = false

local function openRecipe(line, recipe)
    if not line then return end
    Core.char.tab = "craft"
    UI.OpenProfession(line, recipe, true)
end

local function addRecipeTooltipLines(list, maxLines)
    local shown = math.min(#list, maxLines or 10)
    for i = 1, shown do
        local e = list[i]
        local name = Locales.Name("recipes", e.recipe)
        local prof = Locales.Name("professions", e.line)
        local right = e.skill > 0 and (prof .. " (" .. e.skill .. ")") or prof
        if e.limited then right = right .. " · " .. L["Limited stock"] end
        local color = e.canLearn and C.enough or C.vendor
        GameTooltip:AddDoubleLine(name, right, color[1], color[2], color[3], C.muted[1], C.muted[2], C.muted[3])
    end
    if #list > shown then
        GameTooltip:AddLine(L["and %d more"]:format(#list - shown), unpack(C.muted))
    end
end

local function clearSlotMarks()
    for _, mark in pairs(slotMarks) do mark:Hide() end
end

local function updateMerchantSlots(scan)
    clearSlotMarks()
    if not scan or scan.total == 0 or not Core.Option("vendorHints") then return end
    if MerchantFrame and MerchantFrame.selectedTab == 2 then return end
    local perPage = MERCHANT_ITEMS_PER_PAGE or 10
    local page = (MerchantFrame and MerchantFrame.page) or 1
    local offset = (page - 1) * perPage
    for i = 1, perPage do
        local btn = _G["MerchantItem" .. i .. "ItemButton"]
        local entry = scan.bySlot[offset + i]
        if btn and entry then
            local mark = slotMarks[i]
            if not mark then
                mark = btn:CreateTexture(nil, "OVERLAY")
                mark:SetTexture(LEARN_ICON)
                mark:SetWidth(14)
                mark:SetHeight(14)
                mark:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
                slotMarks[i] = mark
            end
            mark:SetVertexColor(unpack(entry.canLearn and C.enough or C.vendor))
            mark:Show()
        end
    end
end

local function createMerchantBadge()
    merchantBadge = UI.Button(MerchantFrame, 341, function(self)
        local first = self.scan and self.scan.list and self.scan.list[1]
        if first then openRecipe(first.line, first.recipe) end
    end)
    merchantBadge.pfTip = true
    merchantBadge:SetClampedToScreen(true)
    merchantBadge:HookScript("OnEnter", function(self)
        if not (self.scan and #self.scan.list > 0) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Unlearned recipes at this merchant"], unpack(C.title))
        addRecipeTooltipLines(self.scan.list, 10)
        GameTooltip:AddLine(L["Click: open in ProfessionForge"], unpack(C.enough))
        GameTooltip:Show()
    end)
end

local function updateMerchant()
    local show = VendorHints.MerchantOpen() and Core.Option("vendorHints") and MerchantFrame ~= nil
    local scan = show and VendorHints.MerchantScan() or { bySlot = {}, list = {}, learnable = 0, total = 0 }
    updateMerchantSlots(scan)
    if scan.total > 0 and not merchantBadge then createMerchantBadge() end
    if not merchantBadge then return end
    merchantBadge.scan = scan
    if scan.total > 0 then
        local y = (UI.MerchantBuyShown and UI.MerchantBuyShown()) and 20 or -6
        merchantBadge:ClearAllPoints()
        merchantBadge:SetPoint("BOTTOMLEFT", MerchantFrame, "TOPLEFT", 11, y)
        merchantBadge.textColor = scan.learnable > 0 and C.enough or C.vendor
        merchantBadge.label:SetText(scan.learnable > 0
            and L["Unlearned recipes: %d (can learn: %d)"]:format(scan.total, scan.learnable)
            or L["Unlearned recipes: %d"]:format(scan.total))
        merchantBadge:SetActive(false)
        merchantBadge:Show()
    else
        merchantBadge:Hide()
    end
    if not merchantHooked and type(MerchantFrame_UpdateMerchantInfo) == "function" then
        merchantHooked = true
        hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function()
            if VendorHints.MerchantOpen() then updateMerchantSlots(VendorHints.MerchantScan()) end
        end)
        if type(MerchantFrame_UpdateBuybackInfo) == "function" then
            hooksecurefunc("MerchantFrame_UpdateBuybackInfo", clearSlotMarks)
        end
    end
end

local function createTrainerBadge()
    trainerBadge = UI.Button(ClassTrainerFrame, 341, function(self)
        if self.scan and self.scan.line then openRecipe(self.scan.line, self.scan.firstRecipe) end
    end)
    trainerBadge.pfTip = true
    trainerBadge:SetPoint("BOTTOMLEFT", ClassTrainerFrame, "TOPLEFT", 11, -6)
    trainerBadge:SetClampedToScreen(true)
    trainerBadge:HookScript("OnEnter", function(self)
        if not self.scan or self.scan.total == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Unlearned recipes at this trainer"], unpack(C.title))
        if #self.scan.list > 0 then
            addRecipeTooltipLines(self.scan.list, 10)
        end
        if self.scan.line then
            GameTooltip:AddLine(L["Click: open in ProfessionForge"], unpack(C.enough))
        end
        GameTooltip:Show()
    end)
end

local function updateTrainer()
    local show = VendorHints.TrainerOpen() and Core.Option("vendorHints") and ClassTrainerFrame ~= nil
    local scan = show and VendorHints.TrainerScan() or { available = 0, unavailable = 0, total = 0, list = {} }
    if scan.total > 0 and not trainerBadge then createTrainerBadge() end
    if not trainerBadge then return end
    trainerBadge.scan = scan
    if scan.total > 0 then
        trainerBadge.textColor = scan.available > 0 and C.enough or C.vendor
        if scan.available > 0 and scan.unavailable > 0 then
            trainerBadge.label:SetText(L["Trainer recipes: %d available (%d later)"]:format(scan.available, scan.unavailable))
        elseif scan.available > 0 then
            trainerBadge.label:SetText(L["Trainer recipes: %d available"]:format(scan.available))
        else
            trainerBadge.label:SetText(L["Trainer recipes: %d later"]:format(scan.unavailable))
        end
        trainerBadge:SetUsable(scan.line ~= nil)
        trainerBadge:SetActive(false)
        trainerBadge:Show()
    else
        trainerBadge:Hide()
    end
end

function UI.RefreshVendorBadges()
    updateMerchant()
    updateTrainer()
end

-- World NPC mouseover tooltip hint (0 ms in combat; only for scanned professions).
GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
    if InCombatLockdown() or not Core.Option or not Core.Option("vendorHints") then return end
    local npcID = VendorHints.NpcId("mouseover")
    if not npcID then return end
    local info = VendorHints.ForNpc(npcID, true)
    if not info or info.total == 0 then return end
    local text = info.learnable > 0
        and L["ProfessionForge: %d unlearned (%d can learn)"]:format(info.total, info.learnable)
        or L["ProfessionForge: %d unlearned recipes"]:format(info.total)
    if info.limited then text = text .. " · " .. L["Limited stock"] end
    local color = info.learnable > 0 and C.enough or C.vendor
    tip:AddLine(text, color[1], color[2], color[3], true)
end)

Core.On("VENDOR_HINTS_CHANGED", UI.RefreshVendorBadges)
Core.On("MERCHANT_BUY_CHANGED", updateMerchant)
