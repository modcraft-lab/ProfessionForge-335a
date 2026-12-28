local _, PF = ...
PF.UI = {}
local UI = PF.UI

local FLAT = "Interface\\Buttons\\WHITE8X8"
local ICONS = "Interface\\Icons\\"
UI.STAR = "Interface\\AddOns\\ProfessionForge\\Media\\Star"
UI.CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

-- Dark bronze and gold, shared with DungeonJourney.
UI.colors = {
    window = { 0.032, 0.028, 0.024, 0.98 }, windowEdge = { 0.72, 0.56, 0.25 },
    panel = { 0.068, 0.058, 0.046, 0.95 }, panelEdge = { 0.40, 0.31, 0.17 },
    button = { 0.085, 0.072, 0.056, 0.96 }, buttonEdge = { 0.46, 0.35, 0.18 }, buttonText = { 0.88, 0.80, 0.64 },
    hover = { 0.22, 0.145, 0.055, 0.98 }, hoverEdge = { 0.88, 0.68, 0.26 }, hoverText = { 1.00, 0.90, 0.48 },
    active = { 0.38, 0.22, 0.065, 0.98 }, activeEdge = { 0.98, 0.78, 0.26 }, activeText = { 1.00, 0.88, 0.32 },
    chip = { 0.052, 0.044, 0.036, 0.94 }, chipEdge = { 0.28, 0.22, 0.13 }, chipText = { 0.72, 0.67, 0.58 },
    chipHover = { 0.14, 0.10, 0.048, 0.96 }, chipHoverEdge = { 0.56, 0.43, 0.21 }, chipHoverText = { 0.93, 0.88, 0.76 },
    chipActive = { 0.24, 0.15, 0.048, 0.98 }, chipActiveEdge = { 0.86, 0.66, 0.24 }, chipActiveText = { 1.00, 0.88, 0.38 },
    tabActive = { 0.28, 0.17, 0.05, 0.48 }, tabHover = { 0.22, 0.145, 0.055, 0.28 },
    segWell = { 0.042, 0.036, 0.028, 0.98 }, segActive = { 0.30, 0.18, 0.055, 0.98 }, segHover = { 0.22, 0.145, 0.055, 0.42 }, segDiv = { 0.28, 0.22, 0.12, 0.90 },
    title = { 1.00, 0.86, 0.45 }, text = { 0.90, 0.86, 0.78 }, muted = { 0.60, 0.57, 0.50 },
    star = { 1.00, 0.85, 0.20 },
    enough = { 0.45, 0.85, 0.45 }, bank = { 0.45, 0.70, 1.00 }, others = { 0.85, 0.65, 1.00 }, remote = { 0.25, 0.90, 0.88 }, vendor = { 1.00, 0.95, 0.35 }, craft = { 0.98, 0.65, 0.25 }, short = { 0.95, 0.40, 0.32 },
    -- Recipe difficulty, as in the standard window.
    orange = { 1.00, 0.50, 0.25 }, yellow = { 1.00, 1.00, 0.00 }, green = { 0.25, 0.75, 0.25 }, grey = { 0.55, 0.55, 0.55 },
    -- Crafted item qualities for filter buttons, tuned for readability on dark bronze.
    q1 = { 0.95, 0.95, 0.95 }, q2 = { 0.25, 0.92, 0.25 }, q3 = { 0.32, 0.68, 1.00 }, q4 = { 0.78, 0.45, 1.00 },
}
local C = UI.colors

-- One grid for every column, so fields and buttons line up across the window.
local G = { column = 372, detail = 400, gap = 8, margin = 8, space = 4 }
G.inner = G.column - 2 * G.margin           -- width of the left column contents
G.half = (G.inner - G.space) / 2            -- two equal buttons in a row
G.third = (G.inner - 2 * G.space) / 3       -- three equal buttons in a row
G.detailInner = G.detail - 2 * G.margin     -- width of RecipeDetails and symmetric QueuePanel contents
G.detailHalf = (G.detailInner - G.space) / 2
G.detailThird = (G.detailInner - 2 * G.space) / 3
G.lower, G.upper = 8, 34              -- heights of the two button rows at the bottom
G.status = 62                         -- height of the status text above them
G.slider = 62                         -- height of a slider above them; the status then moves up by G.raise
G.raise = 24
UI.grid = G

function UI.Panel(parent, name, isWindow)
    local f = CreateFrame("Frame", name, parent)
    -- tile = false: WHITE8X8 is a solid flat color, so a single quad avoids tessellating thousands of 16x16 tiles on move/resize.
    f:SetBackdrop({ bgFile = FLAT, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = false,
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

-- A text that wraps. The 3.3.5a client wraps only with a set width; between two anchors it cuts the line.
function UI.Lines(parent, width, font, color, justify)
    local fs = UI.Text(parent, font, color, justify)
    fs:SetWidth(width)
    fs:SetSpacing(2)
    return fs
end

-- The status text above the bottom buttons. raise: distance for a control between them.
-- No height: a long text takes more lines upwards instead of being cut.
function UI.Status(parent, raise, width)
    local fs = UI.Lines(parent, width or (G.inner - 8))
    fs:SetPoint("BOTTOMLEFT", G.margin + 4, G.status + (raise or 0))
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
    if b.paint then return b:paint() end
    local state = b.active and "active" or b.hovered and "hover" or "button"
    b.fill:SetVertexColor(unpack(C[state]))
    b.edge:SetVertexColor(unpack(C[state .. "Edge"]))
    if b.label then b.label:SetTextColor(unpack(b.textColor or C[state .. "Text"])) end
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

-- Shared borderless button with a 2 px bottom indicator (used by header tabs and the segmented scope bar).
local function underlined(parent, width, height, pad, activeFill, hoverFill, hoverBar, activeText, onClick)
    local b = base(parent, width, height, onClick)
    b.edge:Hide()
    b.fill:ClearAllPoints()
    b.fill:SetAllPoints()
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetTexture(FLAT)
    b.bar:SetHeight(2)
    b.bar:SetPoint("BOTTOMLEFT", 0, 0)
    b.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    b.label = UI.Text(b, "GameFontNormalSmall", nil, "CENTER")
    b.label:SetPoint("LEFT", pad, 1)
    b.label:SetPoint("RIGHT", -pad, 1)
    function b:paint()
        if self.active then
            self.fill:SetVertexColor(unpack(activeFill))
            self.bar:SetVertexColor(C.activeEdge[1], C.activeEdge[2], C.activeEdge[3], 1)
            self.label:SetTextColor(unpack(activeText))
        elseif self.hovered then
            self.fill:SetVertexColor(unpack(hoverFill))
            self.bar:SetVertexColor(unpack(hoverBar))
            self.label:SetTextColor(unpack(C.text))
        else
            self.fill:SetVertexColor(0, 0, 0, 0)
            self.bar:SetVertexColor(0, 0, 0, 0)
            self.label:SetTextColor(unpack(C.muted))
        end
    end
    paint(b)
    return b
end

-- Level 1 workspace navigation tab: open borderless look with a crisp 2 px gold bottom indicator.
local NO_BAR = { 0, 0, 0, 0 }
local HOVER_TAB_BAR = { C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.65 }
function UI.TabButton(parent, width, height, onClick)
    return underlined(parent, width, height, 4, C.tabActive, C.tabHover, HOVER_TAB_BAR, C.title, onClick)
end

-- Level 2 connected segmented control: strictly equal segments inside one shared frame (mutually exclusive scope).
function UI.SegmentedBar(parent, width, items)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(22)
    for i, col in ipairs({ C.panelEdge, C.segWell }) do
        local t = bar:CreateTexture(nil, i == 1 and "BACKGROUND" or "BORDER")
        t:SetTexture(FLAT)
        t:SetPoint("TOPLEFT", i - 1, 1 - i)
        t:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
        t:SetVertexColor(unpack(col))
    end
    bar.buttons, bar.order, bar.divs = {}, {}, {}
    for i, item in ipairs(items) do
        local b = underlined(bar, 10, 20, 3, C.segActive, C.segHover, NO_BAR, C.activeText, item[2])
        bar.buttons[item[1]], bar.order[i] = b, b
        if i > 1 then
            local div = bar:CreateTexture(nil, "OVERLAY")
            div:SetTexture(FLAT)
            div:SetWidth(1)
            div:SetVertexColor(unpack(C.segDiv))
            bar.divs[i - 1] = div
        end
    end
    function bar:Resize(w)
        self:SetWidth(w)
        local segW = (w - 2) / #self.order
        for i, b in ipairs(self.order) do
            b:SetWidth(segW)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 1 + (i - 1) * segW, -1)
            if i > 1 then
                local div = self.divs[i - 1]
                div:ClearAllPoints()
                div:SetPoint("TOPLEFT", 1 + (i - 1) * segW, -2)
                div:SetPoint("BOTTOMLEFT", 1 + (i - 1) * segW, 2)
            end
        end
    end
    bar:Resize(width)
    return bar
end

-- Level 3 calm filter chip: visually lighter than primary buttons and the scope bar.
function UI.FilterChip(parent, width, onClick)
    local b = base(parent, width, 21, onClick)
    b.label = UI.Text(b, "GameFontNormalSmall", nil, "CENTER")
    b.label:SetPoint("LEFT", 4, 0)
    b.label:SetPoint("RIGHT", -4, 0)
    function b:paint()
        local p = self.active and "chipActive" or self.hovered and "chipHover" or "chip"
        self.fill:SetVertexColor(unpack(C[p]))
        self.edge:SetVertexColor(unpack(C[p .. "Edge"]))
        self.label:SetTextColor(unpack(self.textColor or C[p .. "Text"]))
    end
    paint(b)
    return b
end

-- Secure overlay placed over a Stop button while crafting: PreClick cancels remaining repeats (StopTradeSkillRepeat)
-- and the secure "/stopcasting" macro aborts the active cast immediately without ADDON_ACTION_BLOCKED.
-- Parented and anchored strictly to UIParent (never to window/recipes/queue) so ProfessionForgeWindow has zero
-- protected descendants or anchor dependencies and can open, close and switch tabs freely during raid combat.
local stopOverlays = {}
function UI.SyncStopOverlays(hideAll)
    if InCombatLockdown() then return end
    for stop, sync in pairs(stopOverlays) do
        if hideAll then stop:Hide() else sync() end
    end
end

function UI.StopOverlay(button, onStop)
    local stop = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    stop:SetFrameStrata("DIALOG")
    stop:SetFrameLevel(100)
    stop:RegisterForClicks("LeftButtonUp")
    stop:SetAttribute("type", "macro")
    stop:SetAttribute("macrotext", "/stopcasting")
    stop:SetScript("PreClick", function() onStop() end)
    stop:SetScript("OnEnter", function()
        button.hovered = true
        paint(button)
        if button.hint then
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            GameTooltip:SetText(button.hint)
            GameTooltip:Show()
        end
    end)
    stop:SetScript("OnLeave", function()
        button.hovered = false
        paint(button)
        GameTooltip:Hide()
    end)
    stop:Hide()
    local wanted = false
    local function sync()
        if InCombatLockdown() then return end
        if not (wanted and button:IsVisible()) then
            stop:Hide()
            return
        end
        local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local left, bottom, w, h = button:GetLeft(), button:GetBottom(), button:GetWidth(), button:GetHeight()
        if not (left and bottom and w and h and w > 0 and h > 0) then
            stop:Hide()
            return
        end
        stop:ClearAllPoints()
        stop:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
        stop:SetWidth(w * scale)
        stop:SetHeight(h * scale)
        stop:Show()
    end
    button:HookScript("OnHide", function()
        if not InCombatLockdown() then stop:Hide() end
    end)
    button:HookScript("OnShow", sync)
    function stop:SetShownSafe(shown)
        wanted = shown and true or false
        sync()
    end
    stopOverlays[stop] = sync
    return stop
end
PF.Core.OnEvent("PLAYER_REGEN_DISABLED", function() UI.SyncStopOverlays(true) end)
PF.Core.OnEvent("PLAYER_REGEN_ENABLED", function() UI.SyncStopOverlays() end)

-- Shift-click: a link into the chat or the auction search, Ctrl-click: the dressing room, as in the game's own windows.
-- Returns true when the click was such a click and nothing else should happen.
function UI.LinkItem(item)
    if not (IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")) then return false end
    local _, link = GetItemInfo(item)
    local name = not link and PF.Locales.MatchesClient() and PF.Locales.Name("items", item)
    if name then -- not in the cache yet: the same link the game would give
        local quality = PF.Data.items[item] and PF.Data.items[item][2] or 1
        link = ITEM_QUALITY_COLORS[quality].hex .. "|Hitem:" .. item .. ":0:0:0:0:0:0:0:0|h[" .. name .. "]|h|r"
    end
    if link then HandleModifiedItemClick(link) end
    -- The game fills the auction search only for an item from its cache, so a reagent never seen stayed out.
    -- Our own name does the same for it.
    if name and IsModifiedClick("CHATLINK") and not ChatEdit_GetActiveWindow() then PF.Game.Shopping.FillSearch(name) end
    return true
end

-- A recipe links what it makes; an enchantment links itself.
function UI.LinkRecipe(recipe)
    local product = not PF.Engine.Recipes.IsEnchant(recipe) and PF.Engine.Recipes.Product(recipe)
    if product then return UI.LinkItem(product) end
    if not IsModifiedClick("CHATLINK") then return false end
    ChatEdit_InsertLink(GetSpellLink(recipe))
    return true
end

-- Buttons in a row of the given width, set after their labels: equal while every label fits,
-- otherwise each as wide as its label and the rest of the room shared out. Fonts differ with the interface.
function UI.FitRow(buttons, width)
    local free, widest, sum = width - (#buttons - 1) * G.space, 0, 0
    for _, b in ipairs(buttons) do
        b.need = b.label:GetStringWidth() + 12
        widest, sum = math.max(widest, b.need), sum + b.need
    end
    for _, b in ipairs(buttons) do
        b:SetWidth(widest * #buttons <= free and free / #buttons or b.need * free / sum)
    end
end

-- Equal buttons across a column. buttons = { { key, onClick }, ... }; returns them by key.
-- y: from the bottom, or from the top when negative.
-- pattern:format(name, ...) on one line of the given width in the font of fs. A long name is cut with "..."
-- so that the numbers after it stay whole: a cut name is still recognisable, a cut number is wrong.
local measure
function UI.FitName(fs, width, pattern, name, ...)
    measure = measure or UIParent:CreateFontString(nil, "ARTWORK")
    measure:SetFontObject(fs:GetFontObject())
    local rest = { ... }
    local function fits(text)
        measure:SetText(pattern:format(text, unpack(rest)))
        return measure:GetStringWidth() <= width
    end
    if fits(name) then return pattern:format(name, ...) end
    local chars = {}
    for char in name:gmatch("[^\128-\191][\128-\191]*") do table.insert(chars, char) end -- UTF-8 characters
    local low, high = 0, #chars - 1
    while low < high do
        local middle = math.ceil((low + high) / 2)
        if fits(table.concat(chars, "", 1, middle) .. "...") then low = middle else high = middle - 1 end
    end
    return pattern:format(table.concat(chars, "", 1, low) .. "...", ...)
end

-- Copper as gold, silver and copper with their coins; nothing below zero.
-- Money with coin icons as high as the line. GetCoinTextureString of the client draws 14 px icons shifted
-- to the right, so in smaller text they run into the next number.
local COINS = { { 10000, "Gold" }, { 100, "Silver" }, { 1, "Copper" } }
function UI.Money(copper)
    copper = math.max(0, math.floor(copper + 0.5))
    local parts = {}
    for _, coin in ipairs(COINS) do
        local count = math.floor(copper / coin[1])
        copper = copper - count * coin[1]
        if count > 0 or coin[1] == 1 and #parts == 0 then
            table.insert(parts, count .. "|TInterface\\MoneyFrame\\UI-" .. coin[2] .. "Icon:0:0:1:0|t")
        end
    end
    return table.concat(parts, "  ")
end

function UI.ButtonRow(parent, y, buttons, innerWidth)
    local out, width = {}, ((innerWidth or G.inner) - (#buttons - 1) * G.space) / #buttons
    for i, button in ipairs(buttons) do
        local b = UI.Button(parent, width, button[2])
        b:SetPoint(y < 0 and "TOPLEFT" or "BOTTOMLEFT", G.margin + (i - 1) * (width + G.space), y)
        out[button[1]] = b
    end
    return out
end

-- A check box with its label; SetActive shows the mark. The whole width reacts to a click.
function UI.Check(parent, width, onClick)
    local b = base(parent, 18, 18, onClick)
    b:SetHitRectInsets(0, 18 - width, -4, -4)
    b.label = UI.Text(b, "GameFontHighlight")
    b.label:SetPoint("LEFT", b, "RIGHT", 10, 0)
    local mark = b:CreateTexture(nil, "ARTWORK")
    mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    mark:SetPoint("CENTER", 0, 0)
    mark:SetWidth(24)
    mark:SetHeight(24)
    local setActive = b.SetActive
    function b:SetActive(active)
        setActive(self, active)
        UI.Toggle(mark, active)
    end
    return b
end

-- A progress bar with a text in the middle.
function UI.Bar(parent, width, height)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetWidth(width)
    frame:SetHeight(height)
    for i, color in ipairs({ C.buttonEdge, C.button }) do
        local texture = frame:CreateTexture(nil, i == 1 and "BACKGROUND" or "BORDER")
        texture:SetTexture(FLAT)
        texture:SetPoint("TOPLEFT", i - 1, 1 - i)
        texture:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
        texture:SetVertexColor(unpack(color))
    end
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture(FLAT)
    bar:SetStatusBarColor(unpack(C.active))
    frame.fill = bar
    frame.text = UI.Text(bar, nil, nil, "CENTER")
    frame.text:SetPoint("CENTER", 0, 0)
    function frame:SetMinMaxValues(low, high) bar:SetMinMaxValues(low, high) end
    function frame:SetValue(value) bar:SetValue(value) end
    return frame
end

-- A horizontal slider over whole numbers from 1. onMove(value) is called only when the player moves it, not by Sync.
function UI.Slider(parent, width, onMove)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetWidth(width)
    slider:SetHeight(16)
    slider:SetOrientation("HORIZONTAL")
    for i, color in ipairs({ C.buttonEdge, C.button }) do
        local texture = slider:CreateTexture(nil, i == 1 and "BACKGROUND" or "BORDER")
        texture:SetTexture(FLAT)
        texture:SetPoint("TOPLEFT", i - 1, 1 - i)
        texture:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
        texture:SetVertexColor(unpack(color))
    end
    slider:SetThumbTexture(FLAT)
    local thumb = slider:GetThumbTexture()
    thumb:SetVertexColor(unpack(C.activeEdge))
    thumb:SetWidth(14)
    thumb:SetHeight(12)
    slider:SetValueStep(1)

    local syncing = false
    -- Shows this value and range. SetMinMaxValues and SetValue both fire OnValueChanged.
    function slider:Sync(value, top)
        syncing = true
        self:SetMinMaxValues(1, top)
        self:SetValue(math.max(1, math.min(value, top)))
        syncing = false
    end
    slider:SetScript("OnValueChanged", function(_, value)
        if not syncing then onMove(math.floor(value + 0.5)) end
    end)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(self, delta)
        if self.usable then self:SetValue(self:GetValue() + delta) end
    end)
    function slider:SetUsable(usable)
        self.usable = usable
        self:EnableMouse(usable)
        self:SetAlpha(usable and 1 or 0.4)
    end
    return slider
end

-- Lets the player drag a window and keeps its place under this key of the character's database.
-- Holds a window by its top left corner, so it grows and shrinks to the right, and remembers the place.
local function pin(window, key)
    local left, top = window:GetLeft(), window:GetTop()
    if not left then return end
    local x, y = left, top - UIParent:GetHeight() / window:GetScale()
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
    PF.Core.char[key] = { "TOPLEFT", "TOPLEFT", x, y }
end

-- After the window was moved or sized by the client: held by its top left corner again.
function UI.Pin(window, key) pin(window, key) end

-- Offsets count in the scaled units of the window; the corner stays where it is.
function UI.Rescale(window, key, scale)
    local p, ratio = PF.Core.char[key], window:GetScale() / scale
    if ratio == 1 or not p then return end
    window:SetScale(scale)
    p[3], p[4] = p[3] * ratio, p[4] * ratio
    window:ClearAllPoints()
    window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    UI.SyncStopOverlays()
end

-- The size and the scale of the window must be set before.
function UI.Movable(window, key, default)
    window:SetToplevel(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self)
        UI._moving = true; GameTooltip:Hide(); UI.SyncStopOverlays(true); self:StartMoving()
    end)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); UI._moving = false; pin(self, key); UI.SyncStopOverlays()
    end)
    window:HookScript("OnHide", function() UI._moving = false end)
    local p = PF.Core.char[key] or default
    window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    pin(window, key)
    table.insert(UISpecialFrames, window:GetName()) -- closes on Escape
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
    panel:SetHeight(22)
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

-- Opaque dark backing + 1 px gold frame on tooltips owned by ProfessionForge (leaves ElvUI/Blizzard tooltips untouched).
local function isOwnOwner(owner)
    while owner do
        if owner.pfTip then return true end
        local name = owner.GetName and owner:GetName()
        if type(name) == "string" and name:sub(1, 15) == "ProfessionForge" then return true end
        owner = owner.GetParent and owner:GetParent()
    end
    return false
end
local TIP_EDGES = { { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 }, { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }
local function styleTooltip(tip)
    if not tip then return end
    local bg = tip:CreateTexture(nil, "BORDER")
    bg:SetTexture(FLAT); bg:SetVertexColor(C.window[1], C.window[2], C.window[3], 0.98)
    bg:SetPoint("TOPLEFT", 1, -1); bg:SetPoint("BOTTOMRIGHT", -1, 1)
    local parts = { bg }
    for _, e in ipairs(TIP_EDGES) do
        local t = tip:CreateTexture(nil, "OVERLAY")
        t:SetTexture(FLAT); t:SetVertexColor(C.windowEdge[1], C.windowEdge[2], C.windowEdge[3], 0.95)
        t:SetPoint(e[1]); t:SetPoint(e[2])
        if e[3] then t:SetWidth(e[3]) else t:SetHeight(e[4]) end
        table.insert(parts, t)
    end
    local function toggle(show) for _, t in ipairs(parts) do UI.Toggle(t, show) end end
    toggle(false)
    tip.pfBorder = parts
    hooksecurefunc(tip, "SetOwner", function(_, owner) toggle(isOwnOwner(owner)) end)
    tip:HookScript("OnShow", function(self) toggle(isOwnOwner(self.GetOwner and self:GetOwner())) end)
    tip:HookScript("OnHide", function() toggle(false) end)
end
styleTooltip(GameTooltip)
styleTooltip(WorldMapTooltip)
