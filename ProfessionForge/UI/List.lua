local _, PF = ...
local UI = PF.UI
local C = UI.colors

local ROW = 24
local FLAT = "Interface\\Buttons\\WHITE8X8"

-- A list that creates only the visible rows and reuses them while scrolling.
-- create(row) adds the row's regions once; fill(row, value) shows one value; onClick(value) reacts to a click.
function UI.List(parent, create, fill, onClick)
    local list = CreateFrame("Frame", nil, parent)
    list.rows, list.values, list.offset = {}, {}, 0

    local bar = CreateFrame("Slider", nil, list)
    bar:SetPoint("TOPRIGHT", 0, -2)
    bar:SetPoint("BOTTOMRIGHT", 0, 2)
    bar:SetWidth(8)
    bar:SetOrientation("VERTICAL")
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetValue(0)
    bar:SetThumbTexture(FLAT)
    bar:GetThumbTexture():SetVertexColor(unpack(UI.colors.buttonEdge))
    bar:GetThumbTexture():SetWidth(6)
    bar:GetThumbTexture():SetHeight(40)

    local function visible() return math.max(0, math.floor(list:GetHeight() / ROW)) end

    local function newRow(i)
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row.mark = row:CreateTexture(nil, "BACKGROUND")
        row.mark:SetTexture(FLAT)
        row.mark:SetAllPoints()
        row:SetHighlightTexture(FLAT)
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row:SetScript("OnClick", function(self) onClick(self.value) end)
        create(row)
        return row
    end

    function list:Draw()
        local shown = visible()
        self.lastShown = shown
        for i = 1, shown do
            local row = self.rows[i] or newRow(i)
            self.rows[i] = row
            row.value = self.values[i + self.offset]
            UI.Toggle(row, row.value ~= nil)
            row:SetPoint("TOPRIGHT", bar:IsShown() and -12 or 0, -(i - 1) * ROW) -- full width without the scroll bar
            if row.value ~= nil then
                row.mark:SetVertexColor(1, 0.75, 0.25, row.value == self.selected and 0.18 or ((i + self.offset) % 2) * 0.03)
                fill(row, row.value)
            end
        end
        for i = shown + 1, #self.rows do self.rows[i]:Hide() end
    end

    bar:SetScript("OnValueChanged", function(_, value)
        local offset = math.floor(value + 0.5)
        if offset == list.offset then return end
        list.offset = offset
        list:Draw()
    end)

    -- keep = true leaves the scroll position as it is.
    function list:SetValues(values, keep)
        self.values = values
        local last = math.max(0, #values - visible())
        local offset = keep and math.min(self.offset, last) or 0
        bar:SetMinMaxValues(0, last) -- may move the bar and change self.offset
        bar:SetValue(offset)
        self.offset = offset
        self.scrollable = last > 0
        UI.Toggle(bar, self.scrollable)
        self:Draw()
    end

    -- Scrolls so that the value is in sight.
    function list:Reveal(value)
        for i, v in ipairs(self.values) do
            if v == value then
                local shown = visible()
                if i <= self.offset or i > self.offset + shown then bar:SetValue(math.max(0, i - math.floor(shown / 2))) end
                return
            end
        end
    end

    -- Only rebuild rows when vertical resizing actually changes the number of visible rows (every 24 px);
    -- horizontal width changes stretch anchored rows natively in C++ with zero Lua redraw overhead.
    list:SetScript("OnSizeChanged", function(self)
        if visible() ~= self.lastShown then self:SetValues(self.values, true) end
    end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * 3) end)
    return list
end

-- The route in a list row: a line 2 wide through the row and on it a square or, for a rank, a diamond.
-- Sizes are even and the row is 24 high, so every edge falls on a whole point: at the window's scale the line keeps
-- one width and the nodes stay square. opts:
--   top, bottom: the line goes up or down from the node; topColor, bottomColor: their colors (else lineColor);
--   shape: "square" (default) or "diamond"; rim and core: the colors of the node, without core it is hollow;
--   branch: the node stands right of the line on a short branch; node = false: only the line and the branch;
--   checked: a tick in place of the node. color and hollow give rim and core as before.
UI.DIAMOND = "Interface\\AddOns\\ProfessionForge\\Media\\Diamond"
local LINE_X, BRANCH_X, LINE = 10, 25, 2
local SQUARE, DIAMOND = 10, 16

function UI.TimelineNode(row)
    local tl = {}
    local function texture(layer, file)
        local t = row:CreateTexture(nil, layer)
        t:SetTexture(file or FLAT)
        return t
    end
    local up, down, branch = texture("BORDER"), texture("BORDER"), texture("BORDER")
    up:SetPoint("TOPLEFT", row, "TOPLEFT", LINE_X, 0)
    up:SetPoint("BOTTOMRIGHT", row, "LEFT", LINE_X + LINE, 0)
    down:SetPoint("TOPLEFT", row, "LEFT", LINE_X, 0)
    down:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", LINE_X + LINE, 0)
    branch:SetHeight(LINE)
    local rim, core = texture("ARTWORK"), texture("OVERLAY")
    local check = texture("OVERLAY", UI.CHECK)
    check:SetWidth(14)
    check:SetHeight(14)
    local parts = { up, down, branch, rim, core, check }

    local function tint(t, color, shown)
        UI.Toggle(t, shown)
        if shown then t:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
    end

    function tl:Set(opts)
        for _, t in ipairs(parts) do t:Hide() end
        if not opts then return end
        local line = opts.lineColor or C.buttonEdge
        tint(up, opts.topColor or line, opts.top == true)
        tint(down, opts.bottomColor or line, opts.bottom == true)
        local x = opts.branch and BRANCH_X or LINE_X + LINE / 2
        if opts.branch then
            branch:ClearAllPoints()
            branch:SetPoint("LEFT", row, "LEFT", LINE_X + LINE, 0)
            branch:SetWidth((opts.node == false and BRANCH_X + 2 or BRANCH_X - SQUARE / 2) - LINE_X - LINE)
            tint(branch, line, true)
        end
        if opts.node == false then return end
        if opts.checked then
            check:SetPoint("CENTER", row, "LEFT", x, 0)
            check:Show()
            return
        end
        local diamond = opts.shape == "diamond"
        local outer = diamond and DIAMOND or SQUARE
        local rimColor = opts.rim or opts.color or C.title
        local coreColor = opts.core
        if not coreColor and opts.color and not opts.hollow then
            coreColor = { opts.color[1] * 0.78, opts.color[2] * 0.78, opts.color[3] * 0.78 }
        end
        for _, t in ipairs({ rim, core }) do
            t:SetTexture(diamond and UI.DIAMOND or FLAT)
            t:ClearAllPoints()
            t:SetPoint("CENTER", row, "LEFT", x, 0)
        end
        rim:SetWidth(outer)
        rim:SetHeight(outer)
        tint(rim, rimColor, true)
        -- the rim is 2 wide; a diamond needs more to look as thick along its sides
        local inner = outer - (diamond and 6 or 4)
        core:SetWidth(inner)
        core:SetHeight(inner)
        tint(core, coreColor or C.panel, true)
    end
    tl:Set(nil)
    return tl
end

-- Reusable vertical column splitter: gold highlight on hover, throttled Core.OnFrame drag, right-click reset.
function UI.Splitter(parent, width, frameKey, tipTitle, tipReset, onStart, onMove, onDone, onReset)
    local Core, L = PF.Core, PF.L
    local s = CreateFrame("Frame", nil, parent)
    s:SetWidth(width)
    s:EnableMouse(true)
    local mark = s:CreateTexture(nil, "OVERLAY")
    mark:SetTexture(FLAT)
    mark:SetVertexColor(unpack(C.title))
    mark:SetWidth(2)
    mark:SetPoint("TOP")
    mark:SetPoint("BOTTOM")
    mark:SetAlpha(0)
    local drag
    local function cursorX() return GetCursorPosition() / parent:GetEffectiveScale() end
    s:SetScript("OnEnter", function(self)
        mark:SetAlpha(0.6)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L[tipTitle])
        GameTooltip:AddLine(L[tipReset], 1, 1, 1)
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function()
        mark:SetAlpha(0)
        GameTooltip:Hide()
    end)
    local function step()
        if drag then onMove(cursorX() - drag.x, drag.state) end
    end
    s:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        drag = { x = cursorX(), state = onStart() }
        Core.OnFrame(frameKey, step)
    end)
    s:SetScript("OnMouseUp", function(_, button)
        Core.StopFrame(frameKey)
        if drag then
            step()
            drag = nil
            if onDone then onDone() end
        elseif button == "RightButton" and onReset then
            onReset()
        end
    end)
    s:HookScript("OnHide", function()
        drag = nil
        Core.StopFrame(frameKey)
    end)
    return s
end

-- Reusable bottom-right corner resize grip: crisp 3-bar icon, throttled Core.OnFrame drag, right-click reset.
function UI.ResizeGrip(parent, frameKey, tipTitle, onStart, onDrag, onDone, onReset)
    local Core, L = PF.Core, PF.L
    local grip = CreateFrame("Button", nil, parent)
    grip:SetWidth(16)
    grip:SetHeight(16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel((parent:GetFrameLevel() or 1) + 12)
    grip:EnableMouse(true)
    local bars = {}
    for i = 1, 3 do
        local t = grip:CreateTexture(nil, "OVERLAY")
        t:SetTexture(FLAT)
        t:SetVertexColor(C.buttonEdge[1], C.buttonEdge[2], C.buttonEdge[3], 0.85)
        t:SetWidth(3 + i * 3)
        t:SetHeight(1)
        t:SetPoint("BOTTOMRIGHT", -2, 2 + (3 - i) * 3)
        bars[i] = t
    end
    local drag
    local function cursor()
        local x, y = GetCursorPosition()
        local sc = parent:GetEffectiveScale()
        return x / sc, y / sc
    end
    grip:SetScript("OnEnter", function(self)
        for _, t in ipairs(bars) do t:SetVertexColor(unpack(C.title)) end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(L[tipTitle])
        GameTooltip:AddLine(L["Right click: default size"], 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        for _, t in ipairs(bars) do t:SetVertexColor(C.buttonEdge[1], C.buttonEdge[2], C.buttonEdge[3], 0.85) end
        GameTooltip:Hide()
    end)
    local function step()
        if not drag then return end
        local cx, cy = cursor()
        onDrag(cx - drag.x, drag.y - cy, drag.state)
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            if onReset then onReset() end
            return
        end
        if button ~= "LeftButton" then return end
        local cx, cy = cursor()
        drag = { x = cx, y = cy, state = onStart() }
        Core.OnFrame(frameKey, step)
    end)
    grip:SetScript("OnMouseUp", function()
        if not drag then return end
        Core.StopFrame(frameKey)
        step()
        drag = nil
        if onDone then onDone() end
    end)
    grip:HookScript("OnHide", function()
        drag = nil
        Core.StopFrame(frameKey)
    end)
    return grip
end
