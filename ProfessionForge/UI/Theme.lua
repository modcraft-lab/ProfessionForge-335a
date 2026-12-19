local _, PF = ...
PF.UI = {}
local UI = PF.UI

local FLAT = "Interface\\Buttons\\WHITE8X8"
local ICONS = "Interface\\Icons\\"

-- Dark bronze and gold, shared with DungeonJourney.
UI.colors = {
    window = { 0.032, 0.028, 0.024, 0.98 }, windowEdge = { 0.72, 0.56, 0.25 },
    panel = { 0.068, 0.058, 0.046, 0.95 }, panelEdge = { 0.40, 0.31, 0.17 },
    button = { 0.085, 0.072, 0.056, 0.96 }, buttonEdge = { 0.46, 0.35, 0.18 }, buttonText = { 0.88, 0.80, 0.64 },
    hover = { 0.22, 0.145, 0.055, 0.98 }, hoverEdge = { 0.88, 0.68, 0.26 }, hoverText = { 1.00, 0.90, 0.48 },
    active = { 0.38, 0.22, 0.065, 0.98 }, activeEdge = { 0.98, 0.78, 0.26 }, activeText = { 1.00, 0.88, 0.32 },
    title = { 1.00, 0.86, 0.45 }, text = { 0.90, 0.86, 0.78 }, muted = { 0.60, 0.57, 0.50 },
    enough = { 0.45, 0.85, 0.45 }, bank = { 0.45, 0.70, 1.00 }, short = { 0.95, 0.40, 0.32 },
    -- Recipe difficulty, as in the standard window.
    orange = { 1.00, 0.50, 0.25 }, yellow = { 1.00, 1.00, 0.00 }, green = { 0.25, 0.75, 0.25 }, grey = { 0.55, 0.55, 0.55 },
}
local C = UI.colors

function UI.Panel(parent, name, isWindow)
    local f = CreateFrame("Frame", name, parent)
    f:SetBackdrop({ bgFile = FLAT, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16,
        edgeSize = isWindow and 16 or 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(unpack(isWindow and C.window or C.panel))
    f:SetBackdropBorderColor(unpack(isWindow and C.windowEdge or C.panelEdge))
    return f
end

function UI.Text(parent, font, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(unpack(color or C.text))
    return fs
end

-- A part of a text in one of the colors above.
function UI.Paint(text, color)
    local function byte(x) return math.floor(x * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x%s|r", byte(color[1]), byte(color[2]), byte(color[3]), text)
end

function UI.Toggle(region, shown)
    if shown then region:Show() else region:Hide() end
end

function UI.SetIcon(texture, icon)
    texture:SetTexture(ICONS .. icon)
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

local function paint(b)
    local state = b.active and "active" or b.hovered and "hover" or "button"
    b.fill:SetVertexColor(unpack(C[state]))
    b.edge:SetVertexColor(unpack(C[state .. "Edge"]))
    if b.label then b.label:SetTextColor(unpack(C[state .. "Text"])) end
end

local function base(parent, width, height, onClick, name)
    local b = CreateFrame("Button", name, parent)
    b:SetWidth(width)
    b:SetHeight(height)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetTexture(FLAT)
    b.edge:SetAllPoints()
    b.fill = b:CreateTexture(nil, "BORDER")
    b.fill:SetTexture(FLAT)
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetScript("OnEnter", function(self)
        self.hovered = true
        paint(self)
        if self.hint then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.hint)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self.hovered = false
        paint(self)
        GameTooltip:Hide()
    end)
    if onClick then b:SetScript("OnClick", onClick) end
    function b:SetActive(active)
        self.active = active
        paint(self)
    end
    function b:SetUsable(usable)
        if usable then self:Enable() else self:Disable() end
        self:SetAlpha(usable and 1 or 0.4)
    end
    return b
end

-- name: only for a button that a key binding presses.
function UI.Button(parent, width, onClick, name)
    local b = base(parent, width, 22, onClick, name)
    b.label = UI.Text(b, "GameFontNormalSmall", nil, "CENTER")
    b.label:SetPoint("LEFT", 4, 0)
    b.label:SetPoint("RIGHT", -4, 0)
    paint(b)
    return b
end

function UI.IconButton(parent, size, onClick)
    local b = base(parent, size, size, onClick)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    paint(b)
    return b
end

-- box.panel is the visible frame to position. onChange receives the text typed or set.
function UI.EditBox(parent, width, onChange)
    local panel = UI.Panel(parent)
    panel:SetWidth(width)
    panel:SetHeight(24)
    local box = CreateFrame("EditBox", nil, panel)
    box.panel = panel
    box:SetPoint("TOPLEFT", 8, -2)
    box:SetPoint("BOTTOMRIGHT", -8, 2)
    box:SetAutoFocus(false)
    box:SetFontObject(GameFontHighlightSmall)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnTextChanged", function(self)
        if self.placeholder then UI.Toggle(self.placeholder, self:GetText() == "") end
        onChange(self:GetText())
    end)
    return box
end
