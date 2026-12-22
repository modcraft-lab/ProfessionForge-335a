local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C, G = UI.colors, UI.grid
local Levelling = PF.Engine.Levelling

local FLAT = "Interface\\Buttons\\WHITE8X8"
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local RULER_H, TOP_SKILL, RANK_SIZE = 12, 450, 75
local CARD_H, CARD_GAP = 62, 4
local PASSED_EDGE = { 0.24, 0.44, 0.24, 0.95 }
local PASSED_FILL = { 0.075, 0.105, 0.072, 0.96 }

-- Compact stage summary money (as in Concept 3): whole gold from 10g up, gold + silver from 1g to 10g.
local function stageMoney(copper)
    if copper >= 100000 then return UI.Money(math.floor(copper / 10000 + 0.5) * 10000) end
    if copper >= 10000 then return UI.Money(math.floor(copper / 100 + 0.5) * 100) end
    return UI.Money(copper)
end
-- Colors of the steps on the 1-450 ruler: dimmer than text so rank marks stand out.
local SEGMENT = {
    learn = { 0.54, 0.48, 0.11 }, profit = { 0.18, 0.48, 0.20 }, tool = { 0.60, 0.38, 0.12 },
    gather = { 0.18, 0.50, 0.44 }, gap = { 0.55, 0.20, 0.16 }, plain = { 0.42, 0.35, 0.23 },
}

-- The skill from 1 to 450 as one bar: a colored piece for each step, a mark at each rank, the current skill,
-- an optional highlight for the active 75-point rank stage, and a frame around the selected step.
function UI.SkillRuler(parent, kindOf, onPick)
    local ruler = CreateFrame("Frame", nil, parent)
    ruler:SetHeight(RULER_H)
    for i, color in ipairs({ C.buttonEdge, C.button }) do
        local t = ruler:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(FLAT)
        t:SetPoint("TOPLEFT", i - 1, 1 - i)
        t:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
        t:SetVertexColor(unpack(color))
    end
    local pieces, steps, width = {}, {}, 1
    local function flat(layer, color)
        local t = ruler:CreateTexture(nil, layer)
        t:SetTexture(FLAT)
        t:SetVertexColor(unpack(color))
        return t
    end
    local function x(skill) return math.floor((skill - 1) / (TOP_SKILL - 1) * (width - 2) + 0.5) + 1 end
    local stageBand = flat("OVERLAY", C.activeEdge)
    stageBand:SetHeight(2)
    stageBand:Hide()
    local ticks, labels = {}, {}
    for i = 1, #RANKS do
        ticks[i] = flat("OVERLAY", C.title)
        ticks[i]:SetWidth(2)
        labels[i] = UI.Text(ruler, "GameFontHighlightSmall", C.muted)
    end
    local now = flat("OVERLAY", { 1, 1, 1 })
    now:SetWidth(2)
    local frame = {}
    for i = 1, 4 do frame[i] = flat("OVERLAY", C.activeEdge) end

    -- plan: all steps; skill: current rank; selected: framed step; activeStage: optional 1..6 stage filter.
    function ruler:Set(plan, skill, selected, activeStage)
        width = math.max(10, self:GetWidth())
        wipe(steps)
        local n = 0
        for _, step in ipairs(plan) do
            if step.from and step.to and step.to > step.from then
                n = n + 1
                local piece = pieces[n] or flat("ARTWORK", C.button)
                pieces[n] = piece
                local left, right = x(step.from), x(step.to)
                piece:ClearAllPoints()
                piece:SetPoint("TOPLEFT", left, -1)
                piece:SetPoint("BOTTOMLEFT", left, 1)
                piece:SetWidth(math.max(1, right - left - 1))
                piece:SetVertexColor(unpack(SEGMENT[kindOf(step)]))
                piece:SetAlpha((not activeStage or step._stage == activeStage) and 1 or 0.32)
                piece:Show()
                table.insert(steps, step)
            end
        end
        for i = n + 1, #pieces do pieces[i]:Hide() end
        for i, rank in ipairs(RANKS) do
            local from = i == 1 and 1 or (i - 1) * RANK_SIZE
            ticks[i]:ClearAllPoints()
            ticks[i]:SetPoint("TOPLEFT", x(from) - 1, 3)
            ticks[i]:SetPoint("BOTTOMLEFT", x(from) - 1, -3)
            UI.Toggle(ticks[i], i > 1)
            labels[i]:ClearAllPoints()
            labels[i]:SetPoint("TOPLEFT", ruler, "BOTTOMLEFT", x(from) + 3, -2)
            labels[i]:SetText(L[rank] .. " " .. from)
            labels[i]:SetTextColor(unpack(activeStage == i and C.activeText or C.muted))
        end
        UI.Toggle(stageBand, activeStage ~= nil)
        if activeStage then
            local low = activeStage == 1 and 1 or (activeStage - 1) * RANK_SIZE
            local high = activeStage * RANK_SIZE
            local left, right = x(low), x(high)
            stageBand:ClearAllPoints()
            stageBand:SetPoint("TOPLEFT", left, 2)
            stageBand:SetWidth(math.max(2, right - left))
        end
        now:ClearAllPoints()
        now:SetPoint("TOPLEFT", x(math.max(1, skill)) - 1, 4)
        now:SetPoint("BOTTOMLEFT", x(math.max(1, skill)) - 1, -4)
        local framed = selected and selected.from and selected.to and selected.to > selected.from
        for _, t in ipairs(frame) do UI.Toggle(t, framed) end
        if framed then
            local left, right = x(selected.from) - 2, x(selected.to) + 1
            frame[1]:SetPoint("TOPLEFT", left, 3); frame[1]:SetPoint("TOPRIGHT", ruler, "TOPLEFT", right, 3); frame[1]:SetHeight(2)
            frame[2]:SetPoint("BOTTOMLEFT", left, -3); frame[2]:SetPoint("BOTTOMRIGHT", ruler, "BOTTOMLEFT", right, -3); frame[2]:SetHeight(2)
            frame[3]:SetPoint("TOPLEFT", left, 3); frame[3]:SetPoint("BOTTOMLEFT", left, -3); frame[3]:SetWidth(2)
            frame[4]:SetPoint("TOPLEFT", right - 2, 3); frame[4]:SetPoint("BOTTOMLEFT", right - 2, -3); frame[4]:SetWidth(2)
        end
    end

    ruler:EnableMouse(true)
    ruler:SetScript("OnMouseUp", function(self)
        local at = GetCursorPosition() / self:GetEffectiveScale() - (self:GetLeft() or 0)
        local skill = 1 + (at - 1) / math.max(1, width - 2) * (TOP_SKILL - 1)
        for _, step in ipairs(steps) do
            if skill >= step.from and skill < step.to then return onPick(step) end
        end
    end)
    ruler:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Click a piece: its step in the list"])
        GameTooltip:Show()
    end)
    ruler:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return ruler
end

-- Left column of 6 rank stage cards (Concept 3): Apprentice 1-75 .. Grand Master 375-450.
-- Each card is 62 px high with 4 px spacing (6 * 62 + 5 * 4 = 392 px, aligning -32 to +40 with the route list).
-- Clicking a non-passed rank filters the route & materials to that 75-point stage; clicking again or pressing
-- the bottom readiness button returns to the full plan.
function UI.RankCards(parent, onPick)
    local box = { cards = {} }
    local title = UI.Text(parent, "GameFontNormal", C.title)
    title:SetPoint("TOPLEFT", 12, -10)
    local rangeHint = UI.Text(parent, nil, C.muted, "RIGHT")
    rangeHint:SetPoint("TOPRIGHT", -12, -11)

    local function paintCard(card)
        if card.active then
            card.edge:SetVertexColor(unpack(C.activeEdge))
            card.fill:SetVertexColor(unpack(C.active))
            card.title:SetTextColor(unpack(C.activeText))
        elseif card.hovered and not card.passed then
            card.edge:SetVertexColor(unpack(C.hoverEdge))
            card.fill:SetVertexColor(unpack(C.hover))
            card.title:SetTextColor(unpack(C.hoverText))
        elseif card.passed then
            card.edge:SetVertexColor(unpack(PASSED_EDGE))
            card.fill:SetVertexColor(unpack(PASSED_FILL))
            card.title:SetTextColor(unpack(C.enough))
        else
            card.edge:SetVertexColor(unpack(C.buttonEdge))
            card.fill:SetVertexColor(unpack(C.button))
            card.title:SetTextColor(unpack(C.title))
        end
    end

    for i, rankKey in ipairs(RANKS) do
        local low = i == 1 and 1 or (i - 1) * RANK_SIZE
        local high = i * RANK_SIZE
        local card = CreateFrame("Button", nil, parent)
        card:SetHeight(CARD_H)
        card:SetPoint("TOPLEFT", G.margin, -32 - (i - 1) * (CARD_H + CARD_GAP))
        card:SetPoint("TOPRIGHT", -G.margin, -32 - (i - 1) * (CARD_H + CARD_GAP))
        card.edge = card:CreateTexture(nil, "BACKGROUND")
        card.edge:SetTexture(FLAT)
        card.edge:SetAllPoints()
        card.fill = card:CreateTexture(nil, "BORDER")
        card.fill:SetTexture(FLAT)
        card.fill:SetPoint("TOPLEFT", 1, -1)
        card.fill:SetPoint("BOTTOMRIGHT", -1, 1)

        card.title = UI.Text(card, "GameFontNormalSmall", C.title)
        card.title:SetPoint("TOPLEFT", 10, -8)
        card.span = UI.Text(card, nil, C.muted, "RIGHT")
        card.span:SetPoint("TOPRIGHT", -10, -9)
        card.span:SetText(low .. "–" .. high)

        card.check = card:CreateTexture(nil, "ARTWORK")
        card.check:SetTexture(UI.CHECK)
        card.check:SetWidth(12)
        card.check:SetHeight(12)
        card.check:SetPoint("BOTTOMLEFT", 10, 13)
        card.meta = UI.Text(card, nil, C.muted)
        card.price = UI.Text(card, nil, C.text, "RIGHT")
        card.price:SetPoint("BOTTOMRIGHT", -10, 13)

        card.track = card:CreateTexture(nil, "ARTWORK")
        card.track:SetTexture(FLAT)
        card.track:SetVertexColor(0.16, 0.13, 0.09, 1)
        card.track:SetHeight(2)
        card.track:SetPoint("BOTTOMLEFT", 10, 5)
        card.track:SetPoint("BOTTOMRIGHT", -10, 5)
        card.bar = card:CreateTexture(nil, "OVERLAY")
        card.bar:SetTexture(FLAT)
        card.bar:SetHeight(2)
        card.bar:SetPoint("BOTTOMLEFT", 10, 5)

        card:SetScript("OnClick", function()
            if card.disabledStage then
                onPick(nil)
            else
                onPick(card.active and nil or i)
            end
        end)
        card:SetScript("OnEnter", function(self)
            self.hovered = true
            paintCard(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L[rankKey] .. " (" .. low .. "–" .. high .. ")", unpack(C.title))
            if self.passed then
                GameTooltip:AddLine(L["This rank stage is already completed."], unpack(C.enough))
            else
                GameTooltip:AddLine(self.active and L["Click again to show the whole plan"]
                    or L["Click to filter route and materials to this rank"], 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function(self)
            self.hovered = false
            paintCard(self)
            GameTooltip:Hide()
        end)
        card.rankKey, card.low, card.high = rankKey, low, high
        box.cards[i] = card
    end

    local allBtn = UI.Button(parent, 180, function() onPick(nil) end)
    allBtn:SetPoint("BOTTOMLEFT", G.margin, G.lower)
    allBtn:SetPoint("BOTTOMRIGHT", -G.margin, G.lower)
    box.allBtn = allBtn

    function box:Set(hasPlan, skill, stages, activeStage, readyCount, totalCount)
        title:SetText(L["Skill stages"])
        rangeHint:SetText("1–450")
        local barMax = math.max(40, (parent:GetWidth() or 224) - 2 * G.margin - 20)
        for i, card in ipairs(self.cards) do
            card.title:SetText(L[card.rankKey])
            local st = stages and stages[i] or { steps = 0, readySteps = 0, trainer = false, cost = 0 }
            local passed = hasPlan and skill >= card.high
            card.passed = passed
            card.disabledStage = not hasPlan or passed
            card.active = hasPlan and not passed and activeStage == i
            card:SetAlpha(hasPlan and (passed and 0.82 or 1) or 0.45)
            UI.Toggle(card.check, passed)
            card.meta:ClearAllPoints()
            if not hasPlan then
                card.meta:SetPoint("BOTTOMLEFT", 10, 13)
                card.meta:SetText("—")
                card.meta:SetTextColor(unpack(C.muted))
                card.price:SetText("")
                card.bar:Hide()
            elseif passed then
                card.meta:SetPoint("LEFT", card.check, "RIGHT", 4, 0)
                card.meta:SetText(L["Completed"])
                card.meta:SetTextColor(unpack(C.enough))
                card.price:SetText("")
                card.bar:SetWidth(barMax)
                card.bar:SetVertexColor(unpack(C.enough))
                card.bar:Show()
            else
                card.meta:SetPoint("BOTTOMLEFT", 10, 13)
                if st.steps == 0 and not st.trainer then
                    card.meta:SetText(L["Gathering"])
                else
                    local stepWord = L["%d steps"]:format(st.steps)
                    card.meta:SetText(st.trainer and (stepWord .. L[", trainer"]) or stepWord)
                end
                card.meta:SetTextColor(unpack(card.active and C.text or C.muted))
                if st.steps > 0 or st.trainer then
                    card.price:SetText(st.cost >= 0 and stageMoney(st.cost) or ("+" .. stageMoney(-st.cost)))
                    card.price:SetTextColor(unpack(st.cost >= 0 and C.text or C.enough))
                else
                    card.price:SetText("")
                end
                local ratio = st.steps > 0 and (st.readySteps / st.steps) or 0
                local w = math.floor(ratio * barMax + 0.5)
                card.bar:SetWidth(math.max(1, w))
                card.bar:SetVertexColor(unpack(ratio >= 1 and C.enough or C.title))
                UI.Toggle(card.bar, w > 0)
            end
            paintCard(card)
        end
        UI.Toggle(allBtn, hasPlan)
        if hasPlan then
            if activeStage then
                allBtn.label:SetText(L["Whole plan (%d / %d)"]:format(readyCount, totalCount))
                allBtn.hint = L["Show all stages from current skill to 450"]
            else
                allBtn.label:SetText(L["Ready: %d / %d"]:format(readyCount, totalCount))
                allBtn.hint = L["Materials ready across bags, bank and other characters"]
            end
            local allReady = totalCount > 0 and readyCount == totalCount
            allBtn.textColor = not activeStage and allReady and C.enough or nil
            allBtn:SetActive(activeStage == nil)
        end
    end
    return box
end

-- Sleek copyable URL popup for the active profession's Wowhead WotLK 1-450 guide.
function UI.WowheadCopyBox(parent)
    local panel = UI.Panel(parent)
    panel:SetWidth(540)
    panel:SetHeight(38)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
    panel:Hide()

    local title = UI.Text(panel, "GameFontNormalSmall", C.title)
    title:SetPoint("LEFT", 10, 0)
    local close = UI.Button(panel, 22, function() panel:Hide() end)
    close.label:SetText("X")
    close:SetPoint("RIGHT", -8, 0)
    local hint = UI.Text(panel, nil, C.muted, "RIGHT")
    hint:SetPoint("RIGHT", close, "LEFT", -8, 0)
    hint:SetText("Ctrl+C")

    local currentUrl = ""
    local box = UI.EditBox(panel, 360, function(text)
        if panel.syncing or text == currentUrl then return end
        panel.syncing = true
        panel.edit:SetText(currentUrl)
        panel.edit:HighlightText()
        panel.syncing = false
    end)
    panel.edit = box
    box.panel:SetPoint("LEFT", title, "RIGHT", 8, 0)
    box.panel:SetPoint("RIGHT", hint, "LEFT", -8, 0)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        panel:Hide()
    end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)

    function panel:Open(line)
        local url = Levelling.GuideUrl(line, Locales.Language())
        if not url then self:Hide(); return end
        currentUrl = url
        title:SetText("Wowhead:")
        self.syncing = true
        box:SetText(url)
        self.syncing = false
        self:Show()
        box:SetFocus()
        box:HighlightText()
    end
    function panel:ToggleFor(line)
        if self:IsShown() then self:Hide() else self:Open(line) end
    end
    return panel
end

local function formatAge(seconds)
    if seconds < 3600 then return L["%d min ago"]:format(math.max(1, math.floor(seconds / 60))) end
    if seconds < 86400 then return L["%d h ago"]:format(math.floor(seconds / 3600)) end
    return L["%d d ago"]:format(math.floor(seconds / 86400))
end

-- Compact "?" info button in the Levelling header explaining both modes, stock priority,
-- TSM AuctionDB scan freshness, and attributing the exact Wowhead 1-450 guide URL.
function UI.PlanInfoButton(parent)
    local Core, Prices = PF.Core, PF.Game.Prices
    local btn = UI.Button(parent, 22, nil)
    btn.label:SetText("?")
    local function addLine(text, color)
        GameTooltip:AddLine(text, color[1], color[2], color[3], true)
    end
    btn:SetScript("OnEnter", function(self)
        local rawMode = Core.Option("planMode") or "cheap"
        local wowhead = rawMode == "wowhead" or rawMode == "fast"
        local useStock = Core.Option("planUseStock") == true
        local age, source = Prices.ScanAge()
        local stale = Prices.IsScanStale()
        local url = Levelling.GuideUrl(Core.char.profession, Locales.Language())
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(L["How the levelling plan works"], unpack(C.title))
        addLine(L["By market: minimizes net gold (reagents minus vendor sellback, weighted by skill-up chance, reused intermediates, tools and city recipe access) without deep green tails."],
            not wowhead and C.text or C.muted)
        addLine(L["Wowhead: follows the classic WotLK 1-450 Wowhead guide recipes with live price estimates and automatic bridging if you exclude a step."],
            wowhead and C.text or C.muted)
        addLine(L["Use stock: spends reagents already in your bags and bank first without double-counting."],
            useStock and C.enough or C.muted)
        if url then
            addLine(L["Guide source: %s"]:format(url), C.title)
        end
        GameTooltip:AddLine(" ")
        if source and age then
            local status = L["Price source: %s (scan %s)"]:format(source, formatAge(age))
            addLine(stale and (status .. " — " .. L["stale!"]) or status, stale and C.short or C.enough)
        elseif source then
            addLine(L["Price source: %s"]:format(source), C.enough)
        else
            addLine(L["Price source: rough estimate (no auction addon)"], C.muted)
        end
        GameTooltip:AddLine(L["TSM scan tip: every 1-3 days run AuctionDB -> Run GetAll Scan (+ /reload) or Scan Selected Groups for reagent groups."], 0.78, 0.76, 0.70, true)
        GameTooltip:AddLine(L["Click any step with +N alt. to compare and pick alternative reagents or recipes manually."], 0.78, 0.76, 0.70, true)
        GameTooltip:AddLine(L["Use Exclude on any inconvenient recipe to recalculate immediately."], 0.78, 0.76, 0.70, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function btn:Refresh()
        local stale = Prices.IsScanStale()
        self.textColor = stale and C.vendor or C.title
        self:SetActive(stale)
    end
    return btn
end

local MAX_TRAINERS = 6

local function placeOf(at)
    if not at or not at[1] then return L["place unknown"] end
    local name = Locales.Name("places", at[1])
    if at[2] then return string.format("%s %.0f, %.0f", name, at[2], at[3]) end
    return at[5] and L["%s and elsewhere"]:format(name) or name
end

-- One trainer per zone for the character's side, current zone first.
function UI.TrainersForRank(rank)
    local npcs = Levelling.RankTrainers(rank, PF.Game.Character.Side())
    local here, byZone, list = GetRealZoneText(), {}, {}
    for _, npc in ipairs(npcs) do
        local at = PF.Data.npcs[npc]
        local zone = at and at[1] or 0
        if not byZone[zone] then
            local name, where = Locales.Name("npcs", npc), placeOf(at)
            local near = zone ~= 0 and Locales.MatchesClient() and Locales.Name("places", zone) == here
            byZone[zone] = { name = name, where = where, order = (near and "0" or "1") .. where .. name }
            table.insert(list, byZone[zone])
        end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end

function UI.ShowPlanStepTooltip(row)
    local step = row.value
    if not step or step.heading then return end
    if step.detail then
        if step.item then
            UI.ShowReagentTooltip(row, step.item)
        elseif step.altRecipe then
            local money = UI.Money
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText((Locales.Name("recipes", step.altRecipe)), unpack(C.title))
            GameTooltip:AddLine(L["Click: use this recipe for skill %d-%d"]:format(step.altFrom, step.altTo), unpack(C.enough))
            GameTooltip:AddLine(L["Skill %d-%d, about %d crafts"]:format(step.altFrom, step.altCoversTo or step.altTo, step.altCrafts or 1), 1, 1, 1)
            GameTooltip:AddLine(L["Costs: %s"]:format(money(step.altCost or 0)), 1, 1, 1)
            if step.altCd and step.altCd > 0 then
                GameTooltip:AddLine(L["Cooldown: %d h"]:format(math.floor(step.altCd / 3600 + 0.5)), unpack(C.vendor))
            end
            GameTooltip:AddLine(" ")
            for item, cnt in PF.Engine.Recipes.Reagents(step.altRecipe) do
                local need = cnt * (step.altCrafts or 1)
                local p = PF.Game.Bags.PhysicalAmounts(item)
                local near, all = p.bags + p.bank, p.bags + p.bank + p.others
                local cr, cg, cb = unpack(near >= need and C.enough or all >= need and C.others or C.short)
                GameTooltip:AddDoubleLine(UI.ItemName(item), math.min(all, need) .. " / " .. need, 1, 1, 1, cr, cg, cb)
            end
            GameTooltip:Show()
        elseif step.altHeader and step.pinned then
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Click to restore automatic selection for this step"], unpack(C.title))
            GameTooltip:Show()
        end
        return
    end
    local Prices, money = PF.Game.Prices, UI.Money
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if step.excluded then
        GameTooltip:SetText((Locales.Name("recipes", step.excluded)), unpack(C.muted))
        GameTooltip:AddLine(L["Excluded from the plan"], 1, 1, 1)
    elseif step.rank then
        GameTooltip:SetText(L["Trainer: %s"]:format(L[RANKS[step.rank.cap / RANK_SIZE]]), unpack(C.title))
        GameTooltip:AddLine(L["Skill up to %d"]:format(step.rank.cap), 1, 1, 1)
        local req = step.rank.level > 0
            and L["Needs skill %d and character level %d"]:format(step.rank.skill, step.rank.level)
            or L["Needs skill %d"]:format(step.rank.skill)
        GameTooltip:AddLine(req, 1, 1, 1)
        GameTooltip:AddLine(L["Price: %s"]:format(money(step.rank.price)), 1, 1, 1)
        local trainers = UI.TrainersForRank(step.rank)
        if #trainers > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Trainers:"], unpack(C.title))
            for i = 1, math.min(#trainers, MAX_TRAINERS) do
                GameTooltip:AddDoubleLine(trainers[i].name, trainers[i].where, 1, 1, 1, 0.7, 0.7, 0.7)
            end
            if #trainers > MAX_TRAINERS then
                GameTooltip:AddLine(L["and %d more"]:format(#trainers - MAX_TRAINERS), 0.7, 0.7, 0.7)
            end
        end
    elseif step.gather then
        GameTooltip:SetText(L["Gathering"] .. " (" .. step.from .. "–" .. step.to .. ")", unpack(C.enough))
        if step.objs then
            for _, o in ipairs(step.objs) do
                GameTooltip:AddDoubleLine(Locales.Name("objects", o[1]), L["Skill %d"]:format(o[2]), 1, 1, 1, 0.7, 0.7, 0.7)
            end
        elseif step.items then
            if step.min and step.max then
                GameTooltip:AddLine(L["Creatures of level %d-%d"]:format(step.min, step.max), 1, 1, 1)
            end
            for _, it in ipairs(step.items) do
                GameTooltip:AddLine(UI.ItemName(it), 1, 1, 1)
            end
        end
        if step.zones and #step.zones > 0 then
            local zNames = {}
            for _, z in ipairs(step.zones) do table.insert(zNames, (Locales.Name("places", z))) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Best farming zones"] .. ": " .. table.concat(zNames, ", "), 0.75, 0.92, 0.75, true)
        end
    elseif step.gap then
        local miningNodes = step._line == 186 and PF.Engine.Gather.MiningGapNodes(step.from, step.to, PF.Game.Character.Side()) or nil
        if miningNodes then
            GameTooltip:SetText(L["Mine ore veins (%d-%d)"]:format(step.from, step.to), unpack(C.enough))
            for _, o in ipairs(miningNodes.objs) do
                GameTooltip:AddDoubleLine(Locales.Name("objects", o.obj), L["Skill %d"]:format(o.skill), 1, 1, 1, 0.7, 0.7, 0.7)
            end
            if #miningNodes.zones > 0 then
                local zNames = {}
                for _, z in ipairs(miningNodes.zones) do table.insert(zNames, (Locales.Name("places", z))) end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["Best farming zones"] .. ": " .. table.concat(zNames, ", "), 0.75, 0.92, 0.75, true)
            end
        else
            GameTooltip:SetText(L["No recipe gives skill here"], unpack(C.short))
            GameTooltip:AddLine(L["Recipes from drops, quests and reputation are not in the plan."], 1, 1, 1, true)
        end
    else
        GameTooltip:SetText((Locales.Name("recipes", step.recipe)), unpack(C.title))
        if step.tool then
            GameTooltip:AddLine(L["Required tool for the following steps"], unpack(C.craft))
        end
        if step.from then
            GameTooltip:AddLine(L["Skill %d-%d, about %d crafts"]:format(step.from, step.to, step.crafts), 1, 1, 1)
        else
            GameTooltip:AddLine(L["1 craft"], 1, 1, 1)
        end
        GameTooltip:AddLine(L["Costs: %s"]:format(money(step.cost)), 1, 1, 1)
        local fishHint = PF.Engine.Gather.RecipeFishHint(step.recipe, PF.Game.Character.Side())
        if fishHint and #fishHint.zones > 0 then
            local zNames = {}
            for _, z in ipairs(fishHint.zones) do table.insert(zNames, (Locales.Name("places", z))) end
            GameTooltip:AddLine(L["%s (%d): %s"]:format(Locales.Name("professions", 356), fishHint.skill, table.concat(zNames, ", ")), 0.45, 0.85, 0.95, true)
        end
        if step.learn then GameTooltip:AddLine(L["Learn first: %s"]:format(money(step.learn)), unpack(C.vendor)) end
        if step.special then GameTooltip:AddLine(L["Learn first, for a special currency"], unpack(C.vendor)) end
        if step.save and step.save > 0 then
            GameTooltip:AddLine(L["Keep %d for later steps"]:format(step.save), unpack(C.title))
        end
        if step.used and #step.used > 0 then
            local parts = {}
            for _, u in ipairs(step.used) do table.insert(parts, UI.ItemName(u.item) .. " x" .. u.count) end
            GameTooltip:AddLine(L["Uses from earlier steps: %s"]:format(table.concat(parts, ", ")), unpack(C.enough))
        end
        local profit, guessed = Prices.Profit(step.recipe)
        if profit and profit > 0 and not guessed then
            GameTooltip:AddLine(L["Sells at the auction with profit: %s"]:format(money(profit)), unpack(C.enough))
        end
        if #step.others > 0 then
            local names = {}
            for _, id in ipairs(step.others) do table.insert(names, (Locales.Name("recipes", id))) end
            GameTooltip:AddLine(L["Also fit: %s"]:format(table.concat(names, ", ")), 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end
