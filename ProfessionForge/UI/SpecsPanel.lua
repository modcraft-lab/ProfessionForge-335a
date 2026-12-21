local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Specs, Recipes = PF.Engine.Specs, PF.Engine.Recipes
local Character, Bags = PF.Game.Character, PF.Game.Bags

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

local measure
local function textWidth(text)
    measure = measure or UIParent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    measure:SetText(text or "")
    return measure:GetStringWidth()
end

local function detailRows(line, spec, who)
    local rows = {}
    local function heading(text) table.insert(rows, { left = text, color = C.title, heading = true }) end
    local function info(left, right, color, rightColor, extra)
        local r = { left = left, right = right, color = color or C.text, rightColor = rightColor or C.muted, indent = true }
        if extra then for k, v in pairs(extra) do r[k] = v end end
        table.insert(rows, r)
    end
    local function infoPair(left, right, color, rightColor, extra)
        if right and right ~= "" and textWidth(left) + textWidth(right) + 34 > G.inner - 12 then
            info(left, "", color, nil, extra)
            info("", right, rightColor, rightColor, extra)
        else
            info(left, right, color, rightColor, extra)
        end
    end

    -- Effect & bonuses.
    heading(L["What it gives"])
    if spec.extra then
        local count, chance, maxExtra = spec.extra[1], spec.extra[2], spec.extra[3]
        local bonus = chance >= 100
            and L["+%d extra (%d recipes)"]:format(maxExtra, count)
            or L["~%d%% up to +%d (%d recipes)"]:format(chance, maxExtra, count)
        infoPair(L["Bonus craft"], bonus, C.text, C.enough)
    end
    local recCount = spec.recipes and #spec.recipes or 0
    if recCount > 0 then
        info(L["Exclusive recipes"], tostring(recCount), C.text, C.enough)
    end

    -- Requirements.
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

    -- Quest chain verified against AzerothCore.
    heading(L["Quest chain"])
    local chain = Specs.Chain(line, spec, who)
    for _, step in ipairs(chain) do
        local st = STATUS_INFO[step.status] or STATUS_INFO.locked
        infoPair(Locales.Name("quests", step.id), L[st.text], C.text, st.color, { tip = Locales.Name("quests", step.id) })
        if step.status == "locked" and #step.missing > 0 then
            for _, m in ipairs(step.missing) do
                local text = missingReason(m)
                if text ~= "" then
                    info(text, "", C.short, nil, { tip = text })
                end
            end
        end
        for _, npc in ipairs(step.givers) do
            local name, where = Locales.Name("npcs", npc), placeOf(PF.Data.npcs[npc])
            infoPair(name, where, C.muted, C.muted, { tip = name .. "\n" .. where })
        end
        for _, item in ipairs(step.items) do
            local have = Bags.CountWithBank(item[1])
            local need = item[2]
            local maker = Recipes.Maker(item[1])
            infoPair(UI.ItemName(item[1]), have .. " / " .. need, C.text, have >= need and C.enough or C.short,
                { item = item[1], recipe = maker })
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
        infoPair(name, where, C.muted, C.muted, { tip = name .. "\n" .. where })
    end
    return rows
end

-- onOpen(recipe), onTab(key), onFilterSpec(specId), onChooseProfession(line)
function UI.SpecsPanel(parent, onOpen, onTab, onFilterSpec, onChooseProfession)
    local panel = UI.Panel(parent)
    local line, selectedId, currentSpecs, activeFilterId
    local refresh

    panel.tabs = UI.RightTabs(panel, onTab)
    local summary = UI.Lines(panel, G.inner - 8)
    summary:SetPoint("TOPLEFT", G.margin + 4, -36)

    -- Up to 5 specialization selector rows (Blacksmithing has 5, others 2-3).
    local selector = CreateFrame("Frame", nil, panel)
    selector:SetPoint("TOPLEFT", G.margin, -56)
    selector:SetPoint("TOPRIGHT", -G.margin, -56)
    selector:SetHeight(120)
    local specRows = {}
    for i = 1, 5 do
        local row = CreateFrame("Button", nil, selector)
        row:SetHeight(24)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * 24)
        row.mark = row:CreateTexture(nil, "BACKGROUND")
        row.mark:SetTexture("Interface\\Buttons\\WHITE8X8")
        row.mark:SetAllPoints()
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.8, 0.3, 0.10)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.badge = UI.Text(row, nil, C.muted, "RIGHT")
        row.badge:SetPoint("RIGHT", -6, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.badge, "LEFT", -6, 0)
        row.name:SetHeight(14)
        row:SetScript("OnClick", function(self)
            if not self.spec then return end
            selectedId = self.spec.id
            refresh()
        end)
        specRows[i] = row
    end

    local desc = UI.Lines(panel, G.inner - 8, nil, C.muted)
    local details = UI.List(panel, function(row)
        row.right = UI.Text(row, nil, C.muted, "RIGHT")
        row.right:SetPoint("RIGHT", -4, 0)
        row.right:SetHeight(14)
        row.left = UI.Text(row)
        row.left:SetHeight(14)
        row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        row:SetScript("OnEnter", function(self)
            local v = self.value
            if not v then return end
            if v.item then
                UI.ShowReagentTooltip(self, v.item)
            elseif v.tip then
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetText(v.tip, 1, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, value)
        row.left:SetPoint("LEFT", value.indent and 12 or 4, 0)
        row.left:SetText(value.left or "")
        row.left:SetTextColor(unpack(value.color or C.text))
        row.right:SetText(value.right or "")
        row.right:SetTextColor(unpack(value.rightColor or C.muted))
    end, function(value)
        if value.item and UI.LinkItem(value.item) then return end
        if value.recipe then onOpen(value.recipe) end
    end)

    local filterBtn = UI.Button(panel, G.inner, function()
        if selectedId then onFilterSpec(selectedId) end
    end)
    filterBtn:SetPoint("BOTTOMLEFT", G.margin, G.lower)

    -- Empty state for professions without specializations: quick-jump buttons to the 5 that have them.
    local empty = UI.Lines(panel, G.inner - 32, nil, C.muted, "CENTER")
    empty:SetPoint("TOP", 0, -90)
    local jumpButtons = {}
    for i, profLine in ipairs(Specs.Professions()) do
        local btn = UI.Button(panel, G.inner - 40, function() onChooseProfession(profLine) end)
        btn:SetPoint("TOP", empty, "BOTTOM", 0, -14 - (i - 1) * 28)
        btn.profLine = profLine
        jumpButtons[i] = btn
    end

    function refresh(activeFilter)
        if activeFilter ~= nil then activeFilterId = activeFilter or nil end
        line = Core.char.profession
        panel.tabs:Refresh("specs")
        currentSpecs = line ~= UI.FAVOURITES and Specs.List(line) or nil
        local hasSpecs = currentSpecs ~= nil

        UI.Toggle(selector, hasSpecs)
        UI.Toggle(desc, hasSpecs)
        UI.Toggle(details, hasSpecs)
        UI.Toggle(filterBtn, hasSpecs)
        UI.Toggle(empty, not hasSpecs)
        for _, btn in ipairs(jumpButtons) do
            UI.Toggle(btn, not hasSpecs)
            btn.label:SetText((Locales.Name("professions", btn.profLine)))
        end

        if not hasSpecs then
            summary:SetText("")
            empty:SetText(L["This profession has no specializations. Professions with specializations:"])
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

        for i = 1, 5 do
            local spec, row = currentSpecs[i], specRows[i]
            UI.Toggle(row, spec ~= nil)
            if spec then
                row.spec = spec
                row.icon:SetPoint("LEFT", spec.parent and 18 or 4, 0)
                UI.SetIcon(row.icon, spec.icon)
                row.name:SetText((Locales.Name("specs", spec.id)))
                row.name:SetTextColor(unpack(spec.id == selectedId and C.title or C.text))
                local badge, color = specBadge(line, spec, who)
                row.badge:SetText(badge)
                row.badge:SetTextColor(unpack(color))
                row.mark:SetVertexColor(1, 0.75, 0.25, spec.id == selectedId and 0.18 or (i % 2) * 0.03)
            end
        end
        local selHeight = #currentSpecs * 24
        selector:SetHeight(selHeight)

        desc:ClearAllPoints()
        desc:SetPoint("TOPLEFT", G.margin + 4, -56 - selHeight - 8)
        desc:SetText((Locales.Name("specDesc", valid.id)))

        details:ClearAllPoints()
        details:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", -4, -6)
        details:SetPoint("BOTTOMRIGHT", -G.margin, 38)
        details:SetValues(detailRows(line, valid, who), true)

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
    end
    function panel:Refresh(activeFilter) refresh(activeFilter) end
    return panel
end
