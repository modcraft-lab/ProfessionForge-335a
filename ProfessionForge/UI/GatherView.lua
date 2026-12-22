local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Gather = PF.Engine.Gather
local Storage, Character, TradeSkill = PF.Game.Storage, PF.Game.Character, PF.Game.TradeSkill

local STAGE_W = 236
local ROUTE_W = 460
local TOP_H = 66
local RULER_Y = -35
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local GATHER_COLOR = { 0.30, 0.78, 0.66 }
local AHEAD = { 0.29, 0.235, 0.13 }

local function rankName(rank) return L[RANKS[rank.cap / 75]] end

local function stepTitle(step)
    if step.objs and #step.objs > 0 then
        local names = {}
        for i = 1, math.min(#step.objs, 3) do
            table.insert(names, (Locales.Name("objects", step.objs[i][1])))
        end
        return table.concat(names, ", ")
    end
    if step.items and #step.items > 0 then
        local names = {}
        for i = 1, math.min(#step.items, 3) do
            table.insert(names, UI.ItemName(step.items[i]))
        end
        local text = table.concat(names, ", ")
        if step.min and step.max then
            return text .. UI.Paint("  (" .. L["lvl %d-%d"]:format(step.min, step.max) .. ")", C.muted)
        end
        return text
    end
    return ""
end

-- Full 3-column Levelling 1-450 view for the 3 pure gathering professions (Herbalism, Skinning, Fishing),
-- sharing the exact 1 + 3 + 5 geometry (236 + 8 + 460 + 8 + 348 = 1060 px) without adding icons to the Craft header.
function UI.GatherView(parent, onExitGather, onJumpCraft)
    local view = CreateFrame("Frame", nil, parent)
    local activeLine = Gather.PURE_LINES[1]
    local selectedStage, selectedStep, plan = nil, nil, {}
    local refresh, list

    local topBar = UI.Panel(view)
    topBar:SetPoint("TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", 0, 0)
    topBar:SetHeight(TOP_H)

    local summary = UI.Text(topBar, "GameFontNormal", C.title)
    summary:SetPoint("TOPLEFT", 12, -11)
    local subInfo = UI.Text(topBar, "GameFontHighlight", C.muted)
    subInfo:SetPoint("LEFT", summary, "RIGHT", 10, 0)

    local backBtn = UI.Button(topBar, 110, function() onExitGather() end)
    backBtn:SetPoint("TOPRIGHT", -8, -6)

    local profBtns = {}
    local rightAnchor = backBtn
    for i = #Gather.PURE_LINES, 1, -1 do
        local gLine = Gather.PURE_LINES[i]
        local b = UI.Button(topBar, 108, function()
            activeLine, selectedStage, selectedStep = gLine, nil, nil
            refresh()
        end)
        b:SetPoint("RIGHT", rightAnchor, "LEFT", -G.space, 0)
        profBtns[gLine] = b
        rightAnchor = b
    end

    local ruler = UI.SkillRuler(topBar, function() return "gather" end, function(step)
        if selectedStage and step._stage ~= selectedStage then selectedStage = step._stage end
        selectedStep = step
        refresh()
        list:Reveal(step)
    end)
    ruler:SetPoint("TOPLEFT", 12, RULER_Y)
    ruler:SetPoint("TOPRIGHT", -12, RULER_Y)

    -- Left column (236 px): 6 Rank Stage cards (Apprentice 1-75 .. Grand Master 375-450).
    local stagePane = UI.Panel(view)
    stagePane:SetPoint("TOPLEFT", 0, -(TOP_H + G.gap))
    stagePane:SetPoint("BOTTOMLEFT", 0, 0)
    stagePane:SetWidth(STAGE_W)
    local rankCards = UI.RankCards(stagePane, function(stage)
        selectedStage = stage
        refresh()
    end)

    -- Middle column (460 px): Gathering 1-450 metro route with trainers and gathering tiers.
    local routePane = UI.Panel(view)
    routePane:SetPoint("TOPLEFT", stagePane, "TOPRIGHT", G.gap, 0)
    routePane:SetPoint("BOTTOMLEFT", stagePane, "BOTTOMRIGHT", G.gap, 0)
    routePane:SetWidth(ROUTE_W)
    local routeTitle = UI.Text(routePane, "GameFontNormal", C.title)
    routeTitle:SetPoint("TOPLEFT", 12, -10)

    list = UI.List(routePane, function(row)
        row.tl = UI.TimelineNode(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 32, 0)
        row.count = UI.Text(row, nil, C.muted, "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.range = UI.Text(row, nil, C.text, "RIGHT")
        row.range:SetPoint("RIGHT", -50, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", UI.ShowPlanStepTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, step)
        local pos, lastPos = step._pos or 1, list.lastPos or 1
        local up = pos > 1 and AHEAD or nil
        local down = pos < lastPos and AHEAD or nil
        local node = { top = up ~= nil, bottom = down ~= nil, topColor = up, bottomColor = down }
        row.name:ClearAllPoints()
        row.range:ClearAllPoints()
        row.range:SetPoint("RIGHT", -50, 0)
        row.range:SetWidth(66)
        row.count:SetText("")
        row.range:SetText("")
        if step.rank then
            UI.Toggle(row.icon, false)
            node.shape, node.rim = "diamond", C.title
            row.tl:Set(node)
            local first = UI.TrainersForRank(step.rank)[1]
            local level = step.rank.level > 0 and ", " .. L["lvl %d"]:format(step.rank.level) or ""
            row.count:SetText(UI.Money(step.rank.price))
            row.count:SetTextColor(unpack(C.text))
            row.range:ClearAllPoints()
            row.range:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            row.name:SetPoint("LEFT", 32, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            row.name:SetText(rankName(step.rank) .. UI.Paint("  " .. L["up to %d"]:format(step.rank.cap) .. level, C.muted))
            row.name:SetTextColor(unpack(C.title))
            row.range:SetWidth(0)
            row.range:SetText(first and first.where or "")
            local countW = math.ceil(row.count:GetStringWidth()) + 14
            local avail = math.max(120, (row:GetWidth() or (ROUTE_W - 2 * G.margin - 12)) - 32 - countW - 8)
            local nameW = math.ceil(row.name:GetStringWidth()) + 4
            local whereW = math.ceil(row.range:GetStringWidth()) + 4
            row.range:SetWidth(math.min(whereW, math.max(66, avail - nameW)))
            row.range:SetTextColor(unpack(C.muted))
        else
            local p = Gather.Prof(activeLine)
            UI.Toggle(row.icon, true)
            if step.items and step.items[1] and PF.Data.items[step.items[1]] then
                UI.SetIcon(row.icon, PF.Data.items[step.items[1]][1])
            elseif p then
                UI.SetIcon(row.icon, p.icon)
            end
            node.rim = step == selectedStep and C.activeEdge or GATHER_COLOR
            node.core = step == selectedStep and C.title or nil
            row.tl:Set(node)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
            row.name:SetText(stepTitle(step))
            row.name:SetTextColor(unpack(C.text))
            row.range:SetText(step.from .. "–" .. step.to)
            row.range:SetTextColor(unpack(GATHER_COLOR))
        end
        if step == selectedStep then row.mark:SetVertexColor(1, 0.75, 0.25, 0.20) end
    end, function(step)
        selectedStep = step
        refresh()
    end)
    list:SetPoint("TOPLEFT", G.margin, -32)
    list:SetPoint("BOTTOMRIGHT", -G.margin, G.margin)
    local empty = UI.Lines(list, ROUTE_W - 60, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -60)

    -- Right column (348 px = G.column): Top farming zones + targets on top, Paired crafting professions on bottom.
    local rightPane = UI.Panel(view)
    rightPane:SetPoint("TOPLEFT", routePane, "TOPRIGHT", G.gap, 0)
    rightPane:SetPoint("BOTTOMRIGHT", 0, 0)

    local zoneTitle = UI.Text(rightPane, "GameFontNormal", C.title)
    zoneTitle:SetPoint("TOPLEFT", 12, -10)
    local zoneHint = UI.Text(rightPane, nil, C.muted, "RIGHT")
    zoneHint:SetPoint("TOPRIGHT", -12, -11)

    local zoneList = UI.List(rightPane, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(16)
        row.icon:SetHeight(16)
        row.icon:SetPoint("LEFT", 6, 0)
        row.rightText = UI.Text(row, nil, C.muted, "RIGHT")
        row.rightText:SetPoint("RIGHT", -8, 0)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self)
            if self.value and self.value.item then UI.ShowReagentTooltip(self, self.value.item) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        row.name:ClearAllPoints()
        row.rightText:SetText(entry.right or "")
        if entry.heading then
            UI.Toggle(row.icon, false)
            row.name:SetPoint("LEFT", 8, 0)
            row.name:SetPoint("RIGHT", -8, 0)
            row.name:SetText(entry.heading)
            row.name:SetTextColor(unpack(C.title))
        elseif entry.item then
            UI.Toggle(row.icon, true)
            UI.SetIcon(row.icon, PF.Data.items[entry.item][1])
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetPoint("RIGHT", -60, 0)
            row.name:SetText(UI.ItemName(entry.item))
            row.name:SetTextColor(unpack(C.text))
        else
            UI.Toggle(row.icon, false)
            row.name:SetPoint("LEFT", 12, 0)
            row.name:SetPoint("RIGHT", -60, 0)
            row.name:SetText(entry.text)
            row.name:SetTextColor(unpack(entry.color or C.text))
        end
    end, function(entry)
        if entry and entry.item then UI.LinkItem(entry.item) end
    end)
    zoneList:SetPoint("TOPLEFT", G.margin, -32)
    zoneList:SetPoint("BOTTOMRIGHT", -G.margin, 118)

    local pairTitle = UI.Text(rightPane, "GameFontNormal", C.title)
    pairTitle:SetPoint("BOTTOMLEFT", 12, 92)
    local pairBtns = {}
    for i = 1, 3 do
        local b = UI.Button(rightPane, G.inner, function(self)
            if self.craftLine then
                if activeLine == 356 and self.craftLine == 185 then Core.SetOption("planMode", "fish") end
                onJumpCraft(self.craftLine)
            end
        end)
        b:SetPoint("BOTTOMLEFT", G.margin, 64 - (i - 1) * 26)
        b:SetPoint("BOTTOMRIGHT", -G.margin, 64 - (i - 1) * 26)
        pairBtns[i] = b
    end

    function refresh()
        local ownRank, ownMax = Storage.OwnSkill(activeLine)
        local from, cap = ownRank or 1, ownMax or 75
        local side = Character.Side()
        plan = Gather.Plan(activeLine, from, cap, side)
        if selectedStage and (#plan == 0 or from >= selectedStage * 75) then selectedStage = nil end

        local stageSteps = {}
        for _, step in ipairs(plan) do
            if not selectedStage or step._stage == selectedStage then table.insert(stageSteps, step) end
        end
        for pos, step in ipairs(stageSteps) do step._pos = pos end
        list.lastPos = #stageSteps

        local found, first
        for _, step in ipairs(stageSteps) do
            found = found or step == selectedStep
            first = first or (step.gather and step) or nil
        end
        if not found then selectedStep = first or stageSteps[1] end

        local profName = Locales.Name("professions", activeLine)
        if #plan == 0 then
            summary:SetText(profName .. " — " .. L["The profession is at its top."])
            subInfo:SetText("")
            empty:SetText(L["The profession is at its top."])
        else
            summary:SetText(profName .. ": " .. L["Skill %d to 450"]:format(from))
            local trainTotal = 0
            for _, s in ipairs(plan) do if s.rank then trainTotal = trainTotal + (s.rank.price or 0) end end
            subInfo:SetText(trainTotal > 0 and (L["Trainers:"] .. " " .. UI.Money(trainTotal)) or "")
            empty:SetText("")
        end

        backBtn.label:SetText(L["Crafting plans"])
        backBtn.hint = L["Return to crafting profession levelling plans"]
        backBtn:SetWidth(math.max(96, backBtn.label:GetStringWidth() + 18))
        for _, gLine in ipairs(Gather.PURE_LINES) do
            local b = profBtns[gLine]
            local sk = Storage.OwnSkill(gLine)
            local lbl = Locales.Name("professions", gLine)
            b.label:SetText(sk and (lbl .. " (" .. sk .. ")") or lbl)
            b:SetWidth(math.max(92, b.label:GetStringWidth() + 16))
            b:SetActive(gLine == activeLine)
        end

        local stages = Gather.StageStats(plan)
        rankCards:Set(#plan > 0, from, stages, selectedStage, 0, 0)
        if #plan > 0 and not selectedStage then
            rankCards.allBtn.label:SetText(L["Whole plan (%d steps)"]:format(#plan))
        end

        UI.Toggle(ruler, #plan > 0)
        ruler:Set(plan, from, selectedStep, selectedStage)
        routeTitle:SetText(selectedStage and L["Stage: %s"]:format(L[RANKS[selectedStage]]) or L["Gathering path"])
        list:SetValues(stageSteps, true)

        -- Right column: top zones & targets for selected gathering step (or rank trainers).
        zoneTitle:SetText(L["Best farming zones"])
        zoneHint:SetText(selectedStep and selectedStep.from and (selectedStep.from .. "–" .. selectedStep.to) or "")
        local zRows = {}
        if selectedStep and selectedStep.gather then
            for i, place in ipairs(selectedStep.zones or {}) do
                table.insert(zRows, { text = i .. ". " .. Locales.Name("places", place), color = C.enough })
            end
            if selectedStep.objs and #selectedStep.objs > 0 then
                table.insert(zRows, { heading = L["What to gather"] })
                for _, o in ipairs(selectedStep.objs) do
                    table.insert(zRows, { text = Locales.Name("objects", o[1]), right = L["Skill %d"]:format(o[2]) })
                end
            elseif selectedStep.items and #selectedStep.items > 0 then
                table.insert(zRows, { heading = selectedStep.min and L["Creatures of level %d-%d"]:format(selectedStep.min, selectedStep.max) or L["What to catch"] })
                for _, it in ipairs(selectedStep.items) do
                    table.insert(zRows, { item = it })
                end
            end
        elseif selectedStep and selectedStep.rank then
            local trainers = UI.TrainersForRank(selectedStep.rank)
            for i = 1, math.min(#trainers, 6) do
                table.insert(zRows, { text = trainers[i].name, right = trainers[i].where })
            end
        end
        zoneList:SetValues(zRows, false)

        pairTitle:SetText(L["Paired professions"])
        local paired = Gather.Paired(activeLine)
        for i, b in ipairs(pairBtns) do
            local cLine = paired[i]
            b.craftLine = cLine
            UI.Toggle(b, cLine ~= nil)
            if cLine then
                local st = TradeSkill.State(cLine)
                local tag = (activeLine == 356 and cLine == 185) and (" (" .. L["+ Fishing"] .. ")") or ""
                local sk = st and (" — " .. st.rank .. "/" .. st.max) or ""
                b.label:SetText(Locales.Name("professions", cLine) .. tag .. sk)
                b.hint = L["Open levelling plan for this paired crafting profession"]
            end
        end
    end

    function view:SelectLine(gLine)
        if gLine and Gather.Prof(gLine) then activeLine = gLine end
        selectedStage, selectedStep = nil, nil
        refresh()
    end
    view.Refresh = refresh
    return view
end
