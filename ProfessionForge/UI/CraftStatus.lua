local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors
local Queue = PF.Game.Queue
local G = UI.grid

local FLAT = "Interface\\Buttons\\WHITE8X8"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local MAX_TICKS = 24     -- subtle batch segment dividers shown when crafting 2..25 items
local BAR_H = 20         -- total bar height: single 18 px bar when total == 1, or 13 px item + 1 px divider + 4 px batch
local BATCH_H = 4

-- Words for PF.Game.Queue.Reason(); an error of the game comes with its own text.
local function reasonText(reason)
    if type(reason) == "table" then return reason.text or L["The series was ended by: %s. Press again to go on."]:format(reason.spell) end
    if reason == "broken" then return L["The game ended the series. Press again to go on."] end
    if reason == "skill" then return L["Skill up: the game ended the series. Press again."] end
    if reason == "target" then return L["Choose an item to enchant"] end
    if reason == "silent" then return L["The game did not answer. Try again."] end
    if reason == "absent" then return L["The game does not list this recipe. Open the profession again."] end
    return reason == "stopped" and L["Stopped"] or L["Interrupted"]
end

-- Text and color of what is being crafted now or why nothing is; nil when there is nothing to say.
-- byHand: for the "Create" button, otherwise for the queue. While crafting, UI.CraftBar shows the count and the time.
local function crafting(byHand) return Queue.IsCrafting() and Queue.Batch().byHand == byHand end
function UI.CraftStatus(byHand, recipe)
    if crafting(byHand) then return L["Crafting: %s"]:format((Locales.Name("recipes", Queue.Batch().recipe))), C.enough end
    local reason = Queue.Reason(byHand, recipe)
    if reason then return reasonText(reason), reason == "target" and C.title or C.short end
end

-- Smooth 60+ FPS frame-synced dual progress bar for the running batch:
--   total == 1: single warm-gold bar for the craft (ElvUI castbar style).
--   total >  1: top 13 px warm-gold bar glides 0->100% per item with a spark; bottom 4 px emerald strip
--               tracks overall batch progress (with subtle per-item segment dividers for 2..25 items).
local bars, animating = {}, false
local function clock(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
local function tick()
    local running = false
    for bar in pairs(bars) do
        if bar:IsVisible() and crafting(bar.byHand) then
            bar:Update()
            running = true
        end
    end
    if not running then
        animating = false
        Core.StopFrame("craftbar")
    end
end

function UI.CraftBar(parent, byHand, width)
    local barW = width or G.inner
    local bar = UI.Bar(parent, barW, BAR_H)
    bar.byHand = byHand
    bar:SetMinMaxValues(0, 1)
    bar.fill:SetStatusBarColor(0.66, 0.48, 0.16)

    -- Upper per-item castbar (shown when total > 1).
    local itemFill = CreateFrame("StatusBar", nil, bar)
    itemFill:SetStatusBarTexture(FLAT)
    itemFill:SetMinMaxValues(0, 1)
    itemFill:SetStatusBarColor(0.68, 0.50, 0.16)
    itemFill:SetPoint("TOPLEFT", 1, -1)
    itemFill:SetPoint("BOTTOMRIGHT", -1, BATCH_H + 2)
    itemFill:Hide()
    bar.itemFill = itemFill

    -- 1 px dark divider between per-item bar and bottom batch strip.
    local divider = bar:CreateTexture(nil, "ARTWORK")
    divider:SetTexture(FLAT)
    divider:SetVertexColor(0.03, 0.025, 0.02, 0.95)
    divider:SetHeight(1)
    divider:SetPoint("BOTTOMLEFT", 1, BATCH_H + 1)
    divider:SetPoint("BOTTOMRIGHT", -1, BATCH_H + 1)
    divider:Hide()

    -- Dedicated overlay frame so count/time labels and spark sit cleanly above both StatusBars.
    local overlay = CreateFrame("Frame", nil, bar)
    overlay:SetPoint("TOPLEFT", 1, -1)
    overlay:SetPoint("BOTTOMRIGHT", -1, 1)
    overlay:SetFrameLevel(bar.fill:GetFrameLevel() + 2)
    bar.count = UI.Text(overlay, "GameFontHighlightSmall")
    bar.count:SetPoint("LEFT", 6, 0)
    bar.time = UI.Text(overlay, "GameFontHighlightSmall", nil, "RIGHT")
    bar.time:SetPoint("RIGHT", -6, 0)
    for _, fs in ipairs({ bar.count, bar.time }) do
        local font, size = fs:GetFont()
        if font then fs:SetFont(font, math.max(size or 11, 12), "OUTLINE") end
        fs:SetTextColor(1, 1, 1)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    bar.spark = overlay:CreateTexture(nil, "OVERLAY")
    bar.spark:SetTexture(SPARK)
    bar.spark:SetBlendMode("ADD")
    bar.spark:SetWidth(16)
    bar.spark:SetHeight(24)

    -- Subtle segment ticks inside the bottom batch strip (reused, zero GC allocations).
    local ticksFrame = CreateFrame("Frame", nil, bar)
    ticksFrame:SetPoint("BOTTOMLEFT", 1, 1)
    ticksFrame:SetPoint("BOTTOMRIGHT", -1, 1)
    ticksFrame:SetHeight(BATCH_H)
    ticksFrame:SetFrameLevel(bar.fill:GetFrameLevel() + 2)
    local ticks, lastMode, lastTotal, lastTimeText, lastCountText = {}, nil, nil, nil, nil
    local function layoutMode(total)
        local multi = total > 1
        if multi ~= lastMode then
            lastMode = multi
            bar.fill:ClearAllPoints()
            overlay:ClearAllPoints()
            if multi then
                bar.fill:SetPoint("BOTTOMLEFT", 1, 1)
                bar.fill:SetPoint("BOTTOMRIGHT", -1, 1)
                bar.fill:SetHeight(BATCH_H)
                bar.fill:SetStatusBarColor(C.enough[1] * 0.85, C.enough[2] * 0.85, C.enough[3] * 0.85)
                overlay:SetPoint("TOPLEFT", 1, -1)
                overlay:SetPoint("BOTTOMRIGHT", -1, BATCH_H + 2)
                bar.spark:SetHeight(24)
            else
                bar.fill:SetPoint("TOPLEFT", 1, -1)
                bar.fill:SetPoint("BOTTOMRIGHT", -1, 1)
                bar.fill:SetStatusBarColor(0.66, 0.48, 0.16)
                overlay:SetPoint("TOPLEFT", 1, -1)
                overlay:SetPoint("BOTTOMRIGHT", -1, 1)
                bar.spark:SetHeight(32)
            end
            UI.Toggle(itemFill, multi)
            UI.Toggle(divider, multi)
            UI.Toggle(ticksFrame, multi)
        end
        if total ~= lastTotal then
            lastTotal = total
            local count = multi and total <= MAX_TICKS + 1 and total - 1 or 0
            local innerW = barW - 2
            for i = 1, MAX_TICKS do
                if i <= count then
                    local t = ticks[i]
                    if not t then
                        t = ticksFrame:CreateTexture(nil, "OVERLAY")
                        t:SetTexture(FLAT)
                        t:SetVertexColor(0.03, 0.025, 0.02, 0.85)
                        t:SetWidth(1)
                        t:SetPoint("TOP")
                        t:SetPoint("BOTTOM")
                        ticks[i] = t
                    end
                    t:SetPoint("LEFT", math.floor(innerW * i / total + 0.5), 0)
                    t:Show()
                elseif ticks[i] then
                    ticks[i]:Hide()
                end
            end
        end
    end

    bars[bar] = true

    function bar:Update()
        local batch = Queue.Batch()
        local now, total = GetTime(), math.max(batch.total or 1, 1)
        local done = total - batch.left
        local each = batch.from and batch.to and batch.to > batch.from and (batch.to - batch.from) or batch.each or 0
        local part = batch.from and each > 0 and math.max(0, math.min(1, (now - batch.from) / each)) or 0
        local share = math.min(1, (done + part) / total)
        layoutMode(total)
        self:SetValue(share)
        itemFill:SetValue(part)
        local sparkPos = total > 1 and part or share
        self.spark:SetPoint("CENTER", overlay, "LEFT", sparkPos * (barW - 2), 0)
        UI.Toggle(self.spark, sparkPos > 0 and sparkPos < 1)
        local countText = L["%d of %d"]:format(math.min(done + 1, total), total)
        if countText ~= lastCountText then
            lastCountText = countText
            self.count:SetText(countText)
        end
        local rest = batch.to and (batch.to - now + (batch.left - 1) * each) or (batch.left * each)
        local timeText = each > 0 and clock(rest) or ""
        if timeText ~= lastTimeText then
            lastTimeText = timeText
            self.time:SetText(timeText)
        end
    end

    -- Shows or hides the bar; true while it is shown. recipe: optional, only while this recipe is being crafted.
    function bar:Refresh(recipe)
        local shown = crafting(byHand) and (not recipe or Queue.Batch().recipe == recipe)
        UI.Toggle(self, shown)
        if shown then
            self:Update()
            if not animating then
                animating = true
                Core.OnFrame("craftbar", tick)
            end
        end
        return shown
    end
    bar:Hide()
    return bar
end
