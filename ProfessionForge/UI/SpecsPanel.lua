local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Specs, Recipes = PF.Engine.Specs, PF.Engine.Recipes
local Character, Bags = PF.Game.Character, PF.Game.Bags

local LEFT_W = 380 -- spacious specialization cards on the left; quest chain & switching on the right
local CARD_H = 78

local STATUS_INFO = {
    done = { text = "Done", color = C.enough },
    active = { text = "In quest log", color = C.title },
    available = { text = "Available", color = C.enough },
    locked = { text = "Locked", color = C.short },
}

local function placeOf(at)
    if not at or not at[1] then return L["place unknown"] end
    local name = Locales.Name("places", at[1])
    if at[2] then return string.format("%s %.0f, %.0f", name, at[2], at[3]) end
    return at[5] and L["%s and elsewhere"]:format(name) or name
end

local function missingReason(m)
    if m.kind == "skill" then return L["Skill %d"]:format(m.need) end
    if m.kind == "level" then return L["Level %d"]:format(m.need) end
    if m.kind == "prev" then return L["After the quest: %s"]:format((Locales.Name("quests", m.quest))) end
    if m.kind == "spell" then return L["Missing: %s"]:format((Locales.Name("specs", m.spell))) end
    if m.kind == "otherSpec" then return L["Unlearn %s first"]:format((Locales.Name("specs", m.spell))) end
    if m.kind == "exclusive" then return L["Another branch chosen"] end
    if m.kind == "rep" or m.kind == "npcFaction" then return L["Missing: %s"]:format((Locales.Name("factions", m.faction))) end
    if m.kind == "item" then return L["Missing: %s"]:format(UI.ItemName(m.item)) end
    return ""
end

local function specBadge(line, spec, who)
    if who.Knows(spec.id) then return L["Learned"], C.enough end
    local chain = Specs.Chain(line, spec, who)
    local open = false
    for _, step in ipairs(chain) do
        if step.status == "available" or step.status == "active" then open = true; break end
    end
    if open then return L["Available"], C.title end
    if (who.rank or 0) < (spec.skill or 0) then return L["Skill %d"]:format(spec.skill), C.muted end
    if spec.parent and not who.Knows(spec.parent) then return Locales.Name("specs", spec.parent), C.muted end
    return L["Locked"], C.muted
end

local function detailRows(line, spec, who)
    local rows = {}
    local function heading(text) table.insert(rows, { left = text, color = C.title, heading = true }) end
    local function info(left, right, color, rightColor, extra)
        local r = { left = left, right = right, color = color or C.text, rightColor = rightColor or C.muted, indent = true }
        if extra then for k, v in pairs(extra) do r[k] = v end end
        table.insert(rows, r)
    end

    -- What it gives & Requirements.
    heading(L["What it gives"])
    if spec.extra then
        local count, chance, maxExtra = spec.extra[1], spec.extra[2], spec.extra[3]
        local bonus = chance >= 100
            and L["+%d extra (%d recipes)"]:format(maxExtra, count)
            or L["~%d%% up to +%d (%d recipes)"]:format(chance, maxExtra, count)
        info(L["Bonus craft"], bonus, C.text, C.enough)
    end
    local recCount = spec.recipes and #spec.recipes or 0
    if recCount > 0 then
        info(L["Exclusive recipes"], tostring(recCount), C.text, C.enough)
    end

    heading(L["Requirements"])
    local reqs = {}
    if (spec.skill or 0) > 0 then
        table.insert(reqs, UI.Paint(L["Skill %d"]:format(spec.skill), (who.rank or 0) >= spec.skill and C.enough or C.short))
    end
    if (spec.level or 0) > 0 then
        table.insert(reqs, UI.Paint(L["Level %d"]:format(spec.level), (who.level or 0) >= spec.level and C.enough or C.short))
    end
    if spec.parent then
        table.insert(reqs, UI.Paint(Locales.Name("specs", spec.parent), who.Knows(spec.parent) and C.enough or C.short))
    end
    if #reqs > 0 then info(table.concat(reqs, "   "), "") end

    -- Quest chain with visual timeline nodes (circles + vertical trunk connectors).
    heading(L["Quest chain"])
    local chain = Specs.Chain(line, spec, who)
    local chainStart = #rows + 1
    for _, step in ipairs(chain) do
        local st = STATUS_INFO[step.status] or STATUS_INFO.locked
        local node = step.status == "done" and { checked = true, color = C.enough, lineColor = C.enough }
            or step.status == "active" and { color = C.title, lineColor = C.title }
            or step.status == "available" and { color = C.enough, hollow = true, lineColor = C.enough }
            or { color = C.short, hollow = true }
        info(Locales.Name("quests", step.id), L[st.text], C.text, st.color, {
            tip = Locales.Name("quests", step.id),
            tlNode = node,
            tlChain = true,
        })
        if step.status == "locked" and #step.missing > 0 then
            for _, m in ipairs(step.missing) do
                local text = missingReason(m)
                if text ~= "" then
                    info(text, "", C.short, nil, { tip = text, tlChain = true, tlSub = true })
                end
            end
        end
        for _, npc in ipairs(step.givers) do
            local name, where = Locales.Name("npcs", npc), placeOf(PF.Data.npcs[npc])
            info(name, where, C.muted, C.muted, { tip = name .. "\n" .. where, tlChain = true, tlSub = true })
        end
        for _, item in ipairs(step.items) do
            local p = Bags.PhysicalAmounts(item[1])
            local need = item[2]
            local shortBags = math.max(0, need - p.bags)
            local take = math.min(p.bank, shortBags)
            local missing = math.max(0, shortBags - take)
            local have = p.bags + p.bank + p.others + p.remote
            info(UI.ItemName(item[1]), "", C.text, nil, {
                item = item[1],
                recipe = Recipes.Maker(item[1]),
                tlChain = true,
                tlSub = true,
                mat = {
                    need = need, have = have,
                    bags = p.bags, bank = p.bank, others = p.others, remote = p.remote,
                    take = take, missing = missing,
                    sold = Bags.Sold(item[1]) ~= nil,
                    ready = have >= need,
                },
            })
        end
    end
    -- Mark top/bottom vertical lines continuously through the quest chain block.
    local chainEnd = #rows
    for i = chainStart, chainEnd do
        if rows[i].tlChain then
            rows[i].tlTop = i > chainStart
            rows[i].tlBot = i < chainEnd
        end
    end

    -- Switching / unlearning rules.
    heading(L["Switching specialization"])
    local unlearn = Specs.UnlearnCost(spec, who.level)
    info(L["Unlearn cost"], unlearn > 0 and UI.Money(unlearn) or L["Free"], C.text, C.text)
    info(L["Learn another"], spec.relearn and UI.Money(spec.relearn) or L["Free"], C.text, spec.relearn and C.text or C.enough)
    info(L["No quest repeat needed to switch"], "", C.muted)
    if spec.dropSubFirst then
        info(L["Unlearn weapon mastery first"], "", C.vendor)
    end
    for _, target in ipairs(Specs.SwitchWhere(spec, who.side)) do
        local name = target.kind == "npc" and Locales.Name("npcs", target.id) or Locales.Name("objects", target.id)
        local at = target.kind == "npc" and PF.Data.npcs[target.id] or PF.Data.objects[target.id]
        local where = placeOf(at)
        info(name, where, C.muted, C.muted, { tip = name .. "\n" .. where })
    end
    return rows
end

-- Full-window 2-pane Specializations workspace:
--   Left pane: active spec banner + spacious specialization cards (with hierarchy lines for Blacksmithing sub-specs).
--   Right pane: selected spec header + quest-chain timeline (unified MaterialCells icons) + switching + recipe filter button.
-- onOpen(recipe), onFilterSpec(specId), onChooseProfession(line)
function UI.SpecsPanel(parent, onOpen, onFilterSpec, onChooseProfession)
    local view = CreateFrame("Frame", nil, parent)
    local line, selectedId, currentSpecs, activeFilterId
    local refresh

    -- Left pane: active specialization + 2..5 spacious cards.
    local leftPane = UI.Panel(view)
    leftPane:SetPoint("TOPLEFT", 0, 0)
    leftPane:SetPoint("BOTTOMLEFT", 0, 0)
    leftPane:SetWidth(LEFT_W)

    local summary = UI.Lines(leftPane, LEFT_W - 24, "GameFontNormal")
    summary:SetPoint("TOPLEFT", 12, -12)

    -- Continuous 1 px tree lines drawn on leftPane connecting Blacksmithing parent -> indented sub-spec cards.
    local treeTrunk = leftPane:CreateTexture(nil, "ARTWORK")
    treeTrunk:SetTexture("Interface\\Buttons\\WHITE8X8")
    treeTrunk:SetWidth(1)
    local treeBranches = {}
    for i = 1, 5 do
        local b = leftPane:CreateTexture(nil, "ARTWORK")
        b:SetTexture("Interface\\Buttons\\WHITE8X8")
        b:SetHeight(1)
        b:Hide()
        treeBranches[i] = b
    end

    local specCards = {}
    for i = 1, 5 do
        local card = CreateFrame("Button", nil, leftPane)
        card:SetHeight(CARD_H)
        card.edge = card:CreateTexture(nil, "BACKGROUND")
        card.edge:SetTexture("Interface\\Buttons\\WHITE8X8")
        card.edge:SetAllPoints()
        card.fill = card:CreateTexture(nil, "BORDER")
        card.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
        card.fill:SetPoint("TOPLEFT", 1, -1)
        card.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        card:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        card:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.08)
        card.icon = card:CreateTexture(nil, "ARTWORK")
        card.icon:SetWidth(28)
        card.icon:SetHeight(28)
        card.icon:SetPoint("TOPLEFT", 10, -10)
        card.badge = UI.Text(card, "GameFontNormalSmall", C.muted, "RIGHT")
        card.badge:SetPoint("TOPRIGHT", -10, -10)
        card.name = UI.Text(card, "GameFontNormal")
        card.name:SetHeight(15)
        card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -1)
        card.name:SetPoint("RIGHT", card.badge, "LEFT", -8, 0)
        card.desc = UI.Lines(card, LEFT_W - 88, nil, C.muted)
        card.desc:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -19)
        card:SetScript("OnClick", function(self)
            if not self.spec then return end
            selectedId = self.spec.id
            refresh()
        end)
        specCards[i] = card
    end

    -- Right pane: selected specialization details, timeline quest chain and switching.
    local rightPane = UI.Panel(view)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", G.gap, 0)
    rightPane:SetPoint("BOTTOMRIGHT", 0, 0)

    local headIcon = rightPane:CreateTexture(nil, "ARTWORK")
    headIcon:SetWidth(34)
    headIcon:SetHeight(34)
    headIcon:SetPoint("TOPLEFT", 12, -12)
    local headTitle = UI.Text(rightPane, "GameFontNormalLarge", C.title)
    headTitle:SetPoint("TOPLEFT", headIcon, "TOPRIGHT", 10, -1)
    local headDesc = UI.Lines(rightPane, 560, nil, C.muted)
    headDesc:SetPoint("TOPLEFT", headIcon, "TOPRIGHT", 10, -20)

    local details = UI.List(rightPane, function(row)
        row.tl = UI.TimelineNode(row)
        row.cells = UI.MaterialCells(row)
        row.right = UI.Text(row, nil, C.muted, "RIGHT")
        row.right:SetPoint("RIGHT", -6, 0)
        row.right:SetHeight(14)
        row.left = UI.Text(row)
        row.left:SetHeight(14)
        row:SetScript("OnEnter", function(self)
            local v = self.value
            if not v then return end
            if v.item then
                UI.ShowReagentTooltip(self, v.item)
            elseif v.tip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(v.tip, 1, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, value)
        row.left:ClearAllPoints()
        if value.tlNode then
            row.tl:Set({
                top = value.tlTop, bottom = value.tlBot, branch = false, size = 9,
                color = value.tlNode.color, hollow = value.tlNode.hollow,
                checked = value.tlNode.checked, lineColor = value.tlNode.lineColor,
            })
            row.left:SetPoint("LEFT", 26, 0)
        elseif value.tlSub then
            row.tl:Set({ top = value.tlTop, bottom = value.tlBot, branch = true, node = false })
            row.left:SetPoint("LEFT", 32, 0)
        else
            row.tl:Set(nil)
            row.left:SetPoint("LEFT", value.indent and 14 or 4, 0)
        end
        row.left:SetText(value.left or "")
        row.left:SetTextColor(unpack(value.color or C.text))
        if value.mat then
            row.right:SetText("")
            local used = row.cells:Set(value.mat, 6)
            row.left:SetPoint("RIGHT", -used - 6, 0)
        else
            row.cells:Set(nil)
            row.right:SetText(value.right or "")
            row.right:SetTextColor(unpack(value.rightColor or C.muted))
            row.left:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
        end
    end, function(value)
        if value.item and UI.LinkItem(value.item) then return end
        if value.recipe then onOpen(value.recipe) end
    end)
    details:SetPoint("TOPLEFT", G.margin, -76)
    details:SetPoint("BOTTOMRIGHT", -G.margin, 40)

    local filterBtn = UI.Button(rightPane, 260, function()
        if selectedId then onFilterSpec(selectedId) end
    end)
    filterBtn:SetPoint("BOTTOMRIGHT", -G.margin, G.lower)
    local legend = UI.PlaceLegend(rightPane, G.margin + 8, G.lower + 4, 410, { "bags", "bank", "others", "remote", "vendor" })

    -- Spacious empty state for professions without specializations.
    local emptyPane = UI.Panel(view)
    emptyPane:SetAllPoints()
    local empty = UI.Lines(emptyPane, 560, "GameFontNormal", C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -90)
    local jumpButtons = {}
    for i, profLine in ipairs(Specs.Professions()) do
        local btn = UI.Button(emptyPane, 280, function() onChooseProfession(profLine) end)
        btn:SetHeight(30)
        btn:SetPoint("TOP", empty, "BOTTOM", 0, -24 - (i - 1) * 38)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetWidth(20)
        btn.icon:SetHeight(20)
        btn.icon:SetPoint("LEFT", 10, 0)
        UI.SetIcon(btn.icon, PF.Data.professions[profLine][2])
        btn.label:SetPoint("LEFT", 36, 0)
        btn.profLine = profLine
        jumpButtons[i] = btn
    end

    function refresh(activeFilter)
        if activeFilter ~= nil then activeFilterId = activeFilter or nil end
        line = Core.char.profession
        currentSpecs = line ~= UI.FAVOURITES and Specs.List(line) or nil
        local hasSpecs = currentSpecs ~= nil

        UI.Toggle(leftPane, hasSpecs)
        UI.Toggle(rightPane, hasSpecs)
        UI.Toggle(emptyPane, not hasSpecs)

        if not hasSpecs then
            empty:SetText(L["This profession has no specializations. Professions with specializations:"])
            for _, btn in ipairs(jumpButtons) do
                btn.label:SetText((Locales.Name("professions", btn.profLine)))
            end
            return
        end

        local who = Character.ForProfession(line)
        local main, sub = Specs.Active(line, who.Knows)
        if main and sub then
            summary:SetText(UI.Paint(L["Your specialization: %s"]:format(
                Locales.Name("specs", main.id) .. " / " .. Locales.Name("specs", sub.id)), C.enough))
        elseif main or sub then
            local active = main or sub
            summary:SetText(UI.Paint(L["Your specialization: %s"]:format((Locales.Name("specs", active.id))), C.enough))
        else
            summary:SetText(UI.Paint(L["No specialization chosen"], C.muted))
        end

        local valid
        for _, spec in ipairs(currentSpecs) do if spec.id == selectedId then valid = spec end end
        if not valid then
            valid = sub or main or currentSpecs[1]
            selectedId = valid.id
        end

        local parentIdx, lastChildIdx, parentSpec
        for i, s in ipairs(currentSpecs) do
            if s.parent then lastChildIdx = i end
        end
        if lastChildIdx then
            local pId = currentSpecs[lastChildIdx].parent
            for i, s in ipairs(currentSpecs) do
                if s.id == pId then parentIdx, parentSpec = i, s; break end
            end
        end

        local trunkX, childIndent = G.margin + 11, 24
        local lineColor = parentSpec and who.Knows(parentSpec.id) and C.enough or C.buttonEdge
        if parentIdx and lastChildIdx then
            local startY = -42 - (parentIdx - 1) * (CARD_H + 6) - CARD_H
            local endY = -42 - (lastChildIdx - 1) * (CARD_H + 6) - math.floor(CARD_H / 2)
            treeTrunk:ClearAllPoints()
            treeTrunk:SetPoint("TOPLEFT", trunkX, startY)
            treeTrunk:SetHeight(startY - endY + 1)
            treeTrunk:SetVertexColor(lineColor[1], lineColor[2], lineColor[3], 0.85)
            treeTrunk:Show()
        else
            treeTrunk:Hide()
        end

        for i = 1, 5 do
            local spec, card, br = currentSpecs[i], specCards[i], treeBranches[i]
            UI.Toggle(card, spec ~= nil)
            if spec then
                card.spec = spec
                local sel = spec.id == selectedId
                local isChild = spec.parent ~= nil
                local topY = -42 - (i - 1) * (CARD_H + 6)
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", G.margin + (isChild and childIndent or 0), topY)
                card:SetPoint("TOPRIGHT", -G.margin, topY)
                card.edge:SetVertexColor(unpack(sel and C.activeEdge or C.panelEdge))
                card.fill:SetVertexColor(unpack(sel and C.active or C.button))
                if isChild then
                    br:ClearAllPoints()
                    br:SetPoint("TOPLEFT", leftPane, "TOPLEFT", trunkX, topY - math.floor(CARD_H / 2))
                    br:SetWidth(G.margin + childIndent - trunkX)
                    local bc = who.Knows(spec.id) and C.enough or lineColor
                    br:SetVertexColor(bc[1], bc[2], bc[3], 0.85)
                    br:Show()
                else
                    br:Hide()
                end
                UI.SetIcon(card.icon, spec.icon)
                card.name:SetText((Locales.Name("specs", spec.id)))
                card.name:SetTextColor(unpack(sel and C.title or C.text))
                local badge, color = specBadge(line, spec, who)
                card.badge:SetText(badge)
                card.badge:SetTextColor(unpack(color))
                card.desc:SetWidth(LEFT_W - (isChild and childIndent or 0) - 68)
                card.desc:SetText((Locales.Name("specDesc", spec.id)))
            else
                br:Hide()
            end
        end

        UI.SetIcon(headIcon, valid.icon)
        headTitle:SetText((Locales.Name("specs", valid.id)))
        local recCount = valid.recipes and #valid.recipes or 0
        local isFiltered = activeFilterId == valid.id
        filterBtn:SetActive(isFiltered)
        filterBtn:SetUsable(recCount > 0)
        if recCount == 0 then
            filterBtn.label:SetText(L["No exclusive recipes (bonus procs)"])
        elseif isFiltered then
            filterBtn.label:SetText(L["Show all recipes"])
        else
            filterBtn.label:SetText(L["Show spec recipes (%d)"]:format(recCount))
        end
        filterBtn:SetWidth(math.max(196, filterBtn.label:GetStringWidth() + 24))
        view:Layout()
        headDesc:SetText((Locales.Name("specDesc", valid.id)))
        details:SetValues(detailRows(line, valid, who), true)
    end
    function view:Layout()
        local rightW = math.max(440, (rightPane:GetWidth() or (968 - LEFT_W - G.gap)))
        headDesc:SetWidth(math.max(260, rightW - 68))
        legend(math.max(250, rightW - (filterBtn:GetWidth() or 200) - 32))
    end
    function view:Refresh(activeFilter) refresh(activeFilter) end
    return view
end
