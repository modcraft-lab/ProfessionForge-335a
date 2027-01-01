local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors
-- Alternatives of a plan step on screen: the gauge that says how profitable a recipe is next to the recipe of the plan,
-- and the tooltip that explains the gauge in money.

local BARS, BAR_WIDTH, BAR_STEP, BAR_HEIGHT = 5, 3, 4, 2
local LEVEL_COLORS = { C.short, C.craft, C.title, C.enough, C.enough }
local LEVEL_TEXTS = { "Much dearer than the plan's recipe", "Dearer than the plan's recipe", "About the same cost as the plan's recipe",
    "Cheaper than the plan's recipe", "Much cheaper than the plan's recipe" }
local WAY_TEXTS = {
    owned = "You already have the recipe item", standing = "Recipe needs reputation or a special merchant",
    limited = "A merchant has only a few of the recipe", auction = "Recipe is sold at the auction house",
    quest = "Recipe is a quest reward", discovery = "Recipe is found by research", crafted = "Recipe item is crafted",
    talk = "Recipe is learned in a conversation", read = "Recipe is learned from a book",
}

-- Where a recipe comes from when no open trainer or merchant teaches it, nil for the usual ones.
function UI.RecipeWay(way) return way and L[WAY_TEXTS[way] or "Recipe drops from creatures or chests"] or nil end

-- Five rising bars at `x` from the left edge of a row.
function UI.ProfitGauge(row, x)
    local bars, gauge = {}, {}
    for i = 1, BARS do
        local bar = row:CreateTexture(nil, "ARTWORK")
        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
        bar:SetWidth(BAR_WIDTH)
        bar:SetHeight(BAR_HEIGHT * (i + 1))
        bar:SetPoint("BOTTOMLEFT", row, "LEFT", x + (i - 1) * BAR_STEP, -BAR_HEIGHT * (BARS + 1) / 2)
        bars[i] = bar
    end
    gauge.bars = bars
    function gauge:Hide()
        for _, bar in ipairs(bars) do bar:Hide() end
    end
    -- level 1..5; nil draws an empty gauge: the price is unknown.
    function gauge:Set(level)
        for i, bar in ipairs(bars) do
            local isLit = level and i <= level
            local color = isLit and LEVEL_COLORS[level] or C.muted
            bar:SetVertexColor(color[1], color[2], color[3], isLit and 1 or 0.25)
            bar:Show()
        end
    end
    gauge:Hide()
    return gauge
end

-- Money the player still has to pay; a gain has a minus, as in the plan.
function UI.NetMoney(copper)
    return copper >= 0 and UI.CompactMoney(copper) or UI.Paint("-" .. UI.CompactMoney(-copper), C.enough)
end

local function addMoney(text, copper, color)
    if copper < 1 then return end
    GameTooltip:AddDoubleLine(text, UI.CompactMoney(copper), 0.7, 0.7, 0.7, unpack(color or C.text))
end

local function addWorth(worth, base)
    if worth.guessed then
        GameTooltip:AddLine(L["Some reagents have no auction price, so there is no rating"], C.vendor[1], C.vendor[2], C.vendor[3], true)
    elseif worth.level then
        GameTooltip:AddLine(L[LEVEL_TEXTS[worth.level]], unpack(LEVEL_COLORS[worth.level]))
    end
    addMoney(L["Reagents to buy"], worth.buy)
    addMoney(L["Price of the recipe"], worth.learn)
    addMoney(PF.Core.Option("planUseDE") and L["Products (vendor / DE)"] or L["Products to a merchant"], worth.sale, C.enough)
    GameTooltip:AddDoubleLine(worth.net >= 0 and L["Still to pay"] or L["Gain"], UI.CompactMoney(math.abs(worth.net)),
        1, 1, 1, unpack(worth.net >= 0 and C.text or C.enough))
    if base and base ~= worth and not worth.guessed and not base.guessed and worth.last == base.last then
        local saved = base.net - worth.net
        addMoney(saved >= 0 and L["Saves against the plan"] or L["Costs more than the plan"], math.abs(saved), saved >= 0 and C.enough or C.short)
    end
end

-- step: a row of UI.BuildPlanStepDetails with altRecipe.
function UI.ShowAlternativeTooltip(row, step)
    local worth = step.altWorth
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText((Locales.Name("recipes", step.altRecipe)), unpack(C.title))
    if step.altPinned then
        GameTooltip:AddLine(L["Chosen manually — click again to restore automatic selection"], unpack(C.enough))
    else
        GameTooltip:AddLine(L["Click: use this recipe for skill %d-%d"]:format(step.altFrom, step.altTo), unpack(C.enough))
    end
    GameTooltip:AddLine(L["Skill %d-%d, about %d crafts"]:format(step.altFrom, step.altCoversTo or step.altTo, step.altCrafts or 1), 1, 1, 1)
    if step.altCd and step.altCd > 0 then
        GameTooltip:AddLine(L["Cooldown: %d h"]:format(math.floor(step.altCd / 3600 + 0.5)), unpack(C.vendor))
    end
    local way = worth and UI.RecipeWay(worth.way)
    if way then GameTooltip:AddLine(way, unpack(worth.way == "owned" and C.enough or C.vendor)) end
    GameTooltip:AddLine(" ")
    if worth then
        addWorth(worth, step.detail.worth[step.detail.recipe])
        local profit, guessed = PF.Game.Prices.Profit(step.altRecipe)
        if profit and profit > 0 and not guessed then
            GameTooltip:AddLine(L["Sells at the auction with profit: %s"]:format(UI.Money(profit)), unpack(C.enough))
        end
        GameTooltip:AddLine(" ")
    end
    for item, count in PF.Engine.Recipes.Reagents(step.altRecipe) do
        local need = count * (step.altCrafts or 1)
        local p = PF.Game.Bags.PhysicalAmounts(item)
        local near = p.bags + p.bank
        local localAll = near + p.others
        local all = localAll + p.remote
        local conv = all < need and PF.Game.Bags.ConvertibleStock(item, true) or nil
        if conv and conv.total > 0 then
            local add = math.min(conv.total, need - all)
            local r, g, b = unpack(all + conv.total >= need and C.craft or C.short)
            GameTooltip:AddDoubleLine(UI.ItemName(item), all .. " (+" .. add .. ") / " .. need, 1, 1, 1, r, g, b)
        else
            local r, g, b = unpack(near >= need and C.enough or localAll >= need and C.others or all >= need and C.remote or C.short)
            GameTooltip:AddDoubleLine(UI.ItemName(item), math.min(all, need) .. " / " .. need, 1, 1, 1, r, g, b)
        end
    end
    GameTooltip:Show()
end
