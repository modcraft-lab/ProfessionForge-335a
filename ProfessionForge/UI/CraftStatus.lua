local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors
local Queue = PF.Game.Queue
local G = UI.grid

local TICK = 0.1                               -- seconds between two updates of a running bar
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"

-- Words for PF.Game.Queue.Reason(); an error of the game comes with its own text.
local function reasonText(reason)
    if type(reason) == "table" then return reason.text end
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

-- A bar for the running batch: it fills smoothly over all its crafts, tells which craft of how many runs
-- and how long the rest takes. Hidden while nothing of its kind (by hand or the queue) is crafted.
local bars, ticking = {}, false
local function clock(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
local function tick()
    ticking = false
    local running
    for bar in pairs(bars) do
        if bar:IsVisible() and crafting(bar.byHand) then
            bar:Update()
            running = true
        end
    end
    if running then
        ticking = true
        Core.After(TICK, tick)
    end
end

function UI.CraftBar(parent, byHand)
    local bar = UI.Bar(parent, G.inner, 18)
    bar.byHand = byHand
    bar:SetMinMaxValues(0, 1)
    bar.fill:SetStatusBarColor(C.title[1] * 0.75, C.title[2] * 0.75, C.title[3] * 0.75) -- brighter than the skill bar: something happens
    bar.count = UI.Text(bar.fill, "GameFontHighlightSmall")
    bar.count:SetPoint("LEFT", 6, 0)
    bar.time = UI.Text(bar.fill, "GameFontHighlightSmall", nil, "RIGHT")
    bar.time:SetPoint("RIGHT", -6, 0)
    bar.spark = bar.fill:CreateTexture(nil, "OVERLAY")
    bar.spark:SetTexture(SPARK)
    bar.spark:SetBlendMode("ADD")
    bar.spark:SetWidth(16)
    bar.spark:SetHeight(32)
    bars[bar] = true

    function bar:Update()
        local batch = Queue.Batch()
        local now, total = GetTime(), math.max(batch.total or 1, 1)
        local done = total - batch.left
        local each = batch.from and batch.to and batch.to > batch.from and (batch.to - batch.from) or batch.each or 0
        local part = batch.from and each > 0 and math.max(0, math.min(1, (now - batch.from) / each)) or 0
        local share = math.min(1, (done + part) / total)
        self:SetValue(share)
        self.spark:SetPoint("CENTER", self.fill, "LEFT", share * (G.inner - 2), 0)
        UI.Toggle(self.spark, share > 0 and share < 1)
        self.count:SetText(L["%d of %d"]:format(math.min(done + 1, total), total))
        local rest = batch.to and (batch.to - now + (batch.left - 1) * each) or (batch.left * each)
        self.time:SetText(each > 0 and clock(rest) or "")
    end

    -- Shows or hides the bar; true while it is shown.
    function bar:Refresh()
        local shown = crafting(byHand)
        UI.Toggle(self, shown)
        if shown then
            self:Update()
            if not ticking then tick() end
        end
        return shown
    end
    bar:Hide()
    return bar
end
