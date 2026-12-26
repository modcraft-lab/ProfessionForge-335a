local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors
local VendorHints = PF.Game.VendorHints

-- Autonomous WorldMapDetailFrame pins for trainers and vendors carrying unlearned recipes (I-6).
-- Styled as compact dark-gold framed book medallions so they stay clearly distinct from Questie
-- and DungeonJourney quest pins. Zero idle cost when WorldMapFrame is closed.

local FLAT = "Interface\\Buttons\\WHITE8X8"
local LEARN_ICON = "Interface\\AddOns\\ProfessionForge\\Media\\Learn"
local PIN_SIZE = 18

local pins = {}
local hooked = false
local hovered = false

local function mapTooltip() return WorldMapTooltip or GameTooltip end

-- On maps with quest areas WorldMapBlobFrame_OnUpdate hides WorldMapTooltip every frame unless this flag
-- is off. Blizzard's own quest buttons switch it the same way while the mouse is over them.
local function setHovered(on)
    hovered = on
    local questAreas = WorldMapPOIFrame
    if questAreas then questAreas.allowBlobTooltip = not on end
end

local function closeFullscreenMap()
    if InCombatLockdown() then return end
    if WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetFrameStrata and WorldMapFrame:GetFrameStrata() == "FULLSCREEN" then
        if ToggleFrame then ToggleFrame(WorldMapFrame) else WorldMapFrame:Hide() end
    end
end

local function onPinEnter(self)
    local group = self.group
    if not group or #group.npcs == 0 then return end
    setHovered(true)
    local tip = mapTooltip()
    tip:SetOwner(self, group.x > 55 and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    for idx, entry in ipairs(group.npcs) do
        local npcName = Locales.Name("npcs", entry.npc)
        if idx == 1 then
            tip:SetText(npcName, unpack(C.title))
        else
            tip:AddLine(" ")
            tip:AddLine(npcName, unpack(C.title))
        end
        local shown = math.min(#entry.list, 6)
        for i = 1, shown do
            local r = entry.list[i]
            local rName = Locales.Name("recipes", r.recipe)
            local prof = Locales.Name("professions", r.line)
            local right = r.skill > 0 and (prof .. " (" .. r.skill .. ")") or prof
            if r.limited then right = right .. " · " .. L["Limited stock"] end
            local col = r.canLearn and C.enough or C.vendor
            tip:AddDoubleLine(rName, right, col[1], col[2], col[3], C.muted[1], C.muted[2], C.muted[3])
        end
        if #entry.list > shown then
            tip:AddLine(L["and %d more"]:format(#entry.list - shown), unpack(C.muted))
        end
    end
    tip:AddLine(string.format("%.1f, %.1f", group.x, group.y), unpack(C.muted))
    tip:AddLine(L["Click: open in ProfessionForge"], unpack(C.enough))
    tip:Show()
end

local function onPinLeave()
    setHovered(false)
    mapTooltip():Hide()
end

local function onPinClick(self)
    local group = self.group
    if not group or not group.firstLine then return end
    closeFullscreenMap()
    Core.char.tab = "craft"
    UI.OpenProfession(group.firstLine, group.firstRecipe, true)
end

local function createPin(canvas)
    local f = CreateFrame("Button", nil, canvas)
    f.pfTip = true
    f:SetWidth(PIN_SIZE)
    f:SetHeight(PIN_SIZE)
    f.edge = f:CreateTexture(nil, "BACKGROUND")
    f.edge:SetTexture(FLAT)
    f.edge:SetAllPoints()
    f.fill = f:CreateTexture(nil, "BORDER")
    f.fill:SetTexture(FLAT)
    f.fill:SetPoint("TOPLEFT", 1, -1)
    f.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    f.fill:SetVertexColor(C.panel[1], C.panel[2], C.panel[3], 0.94)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexture(LEARN_ICON)
    f.icon:SetWidth(12)
    f.icon:SetHeight(12)
    f.icon:SetPoint("CENTER", 0, 0)
    f.dot = f:CreateTexture(nil, "OVERLAY")
    f.dot:SetTexture(FLAT)
    f.dot:SetWidth(4)
    f.dot:SetHeight(4)
    f.dot:SetPoint("BOTTOMRIGHT", -1, 1)
    f.dot:SetVertexColor(unpack(C.star))
    f:SetHighlightTexture(FLAT)
    f:GetHighlightTexture():SetVertexColor(1, 0.85, 0.4, 0.25)
    f:SetScript("OnEnter", onPinEnter)
    f:SetScript("OnLeave", onPinLeave)
    f:SetScript("OnClick", onPinClick)
    return f
end

local function acquirePin(canvas)
    for _, pin in ipairs(pins) do
        if not pin.inUse then
            pin.inUse = true
            return pin
        end
    end
    local pin = createPin(canvas)
    pin.inUse = true
    table.insert(pins, pin)
    return pin
end

local function releaseAll()
    if hovered then onPinLeave() end
    for _, pin in ipairs(pins) do
        pin.inUse = false
        pin.group = nil
        pin:Hide()
        pin:ClearAllPoints()
    end
end

local function refresh()
    if not Core.Option or not Core.Option("mapPins") then
        releaseAll()
        return
    end
    local canvas = WorldMapDetailFrame
    if not (WorldMapFrame and WorldMapFrame:IsShown() and canvas and canvas:IsVisible()) then
        releaseAll()
        return
    end
    local mapFile = GetMapInfo and GetMapInfo() or nil
    releaseAll()
    if type(mapFile) ~= "string" or mapFile == "" then return end
    if GetCurrentMapDungeonLevel and (GetCurrentMapDungeonLevel() or 0) > 1 then return end
    local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    if w <= 0 or h <= 0 then return end

    local groups = VendorHints.ZonePins(mapFile)
    if #groups == 0 then return end
    local strata = (canvas.GetFrameStrata and canvas:GetFrameStrata()) or "HIGH"
    local baseLevel = math.max((canvas:GetFrameLevel() or 0) + 12, (WORLDMAP_POI_FRAMELEVEL or 0) + 8)
    for i, group in ipairs(groups) do
        local pin = acquirePin(canvas)
        pin.group = group
        pin:SetParent(canvas)
        pin:SetFrameStrata(strata)
        pin:SetFrameLevel(baseLevel + i)
        local learnable = group.learnable > 0
        pin.edge:SetVertexColor(unpack(learnable and C.activeEdge or C.buttonEdge))
        pin.icon:SetVertexColor(unpack(learnable and C.enough or C.vendor))
        UI.Toggle(pin.dot, group.limited == true)
        pin:SetAlpha(learnable and 1 or 0.80)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", canvas, "TOPLEFT", (group.x / 100) * w, -(group.y / 100) * h)
        pin:Show()
    end
end

local function setup()
    if hooked or not WorldMapFrame then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", refresh)
    WorldMapFrame:HookScript("OnHide", releaseAll)
end

UI.MapPins = { Refresh = refresh, Release = releaseAll, Pins = function() return pins end }

Core.On("READY", setup)
Core.OnEvent("WORLD_MAP_UPDATE", function()
    if WorldMapFrame and WorldMapFrame:IsShown() then refresh() end
end)
for _, msg in ipairs({ "TRADE_CHANGED", "BAGS_CHANGED", "CHARACTER_CHANGED", "OPTION_CHANGED" }) do
    Core.On(msg, function()
        if WorldMapFrame and WorldMapFrame:IsShown() then refresh() end
    end)
end
