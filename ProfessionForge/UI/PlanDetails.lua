local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors

local FLAT = "Interface\\Buttons\\WHITE8X8"

local function paintMaterialBar(row, rowW, force)
    local entry = row.value
    if not entry or entry.heading then
        row._barW, row._barEntry = nil, nil
        for _, p in ipairs(row.parts) do p:Hide() end
        return
    end
    local list = row.list
    local rw = (type(rowW) == "number" and rowW > 0) and rowW
        or (list and list.knownW and (list.knownW - (list.scrollable and 12 or 0)))
        or (row:GetWidth() or 0)
    local width = math.max(0, math.floor(rw - 28 - 6))
    if not force and row._barW == width and row._barEntry == entry then return end
    row._barW, row._barEntry = width, entry
    local x, left, need = 28, entry.need or 0, entry.need or 0
    local maxX = 28 + width
    for i, count in ipairs({ entry.bags or 0, entry.bank or 0, entry.others or 0, entry.remote or 0 }) do
        local part = math.min(count, left)
        left = left - part
        local w = (need > 0 and width > 0) and math.floor(part / need * width + 0.5) or 0
        if x + w > maxX then w = math.max(0, maxX - x) end
        row.parts[i]:ClearAllPoints()
        row.parts[i]:SetPoint("BOTTOMLEFT", x, 2)
        row.parts[i]:SetWidth(math.max(1, w))
        UI.Toggle(row.parts[i], w > 0)
        x = x + w
    end
end

-- Live 4-color-bar materials checklist (Bags, Bank, same-account Others, synced other-account Remote)
-- used in the right column of the Levelling workspace.
function UI.MaterialsChecklist(parent, isStepReagent, onOpen, onPickAlt)
    local Shopping, Recipes = PF.Game.Shopping, PF.Engine.Recipes
    local list
    list = UI.List(parent, function(row)
        row.list = list
        row.track = row:CreateTexture(nil, "BORDER")
        row.track:SetTexture(FLAT)
        row.track:SetVertexColor(0.16, 0.13, 0.09, 1)
        row.track:SetHeight(2)
        row.track:SetPoint("BOTTOMLEFT", 28, 2)
        row.track:SetPoint("BOTTOMRIGHT", -6, 2)
        row.parts = {}
        for i, key in ipairs({ "enough", "bank", "others", "remote" }) do
            local part = row:CreateTexture(nil, "ARTWORK")
            part:SetTexture(FLAT)
            part:SetVertexColor(unpack(C[key]))
            part:SetHeight(2)
            row.parts[i] = part
        end
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.cells = UI.MaterialCells(row)
        row.name = UI.Text(row)
        row.name:SetHeight(14)
        row:SetScript("OnSizeChanged", function(self, w)
            if not UI._moving then paintMaterialBar(self, w) end
        end)
        row:SetScript("OnEnter", function(self)
            if self.value and self.value.item then UI.ShowReagentTooltip(self, self.value.item, self.value) end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        row.name:ClearAllPoints()
        if entry.heading then
            UI.Toggle(row.icon, false)
            UI.Toggle(row.track, false)
            for _, p in ipairs(row.parts) do p:Hide() end
            row.cells:Set(nil)
            row.name:SetPoint("LEFT", 8, 0)
            row.name:SetPoint("RIGHT", -8, 0)
            row.name:SetText(entry.heading)
            row.name:SetTextColor(unpack(C.title))
            row:SetAlpha(1)
            return
        end
        UI.Toggle(row.icon, true)
        UI.Toggle(row.track, true)
        UI.SetIcon(row.icon, PF.Data.items[entry.item][1])
        local label = UI.ItemName(entry.item)
        if entry.conv and entry.conv > 0 then
            label = label .. " " .. UI.Paint(L["(+%d from raw)"]:format(entry.conv), C.craft)
        end
        if entry.altItems and #entry.altItems > 0 then
            label = label .. UI.Paint(" (+" .. #entry.altItems .. ")", C.title)
        end
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetText(label)
        row.name:SetTextColor(unpack(entry.ready and not entry.isAlt and C.muted or C.text))
        local used = row.cells:Set(entry, 6)
        row.name:SetPoint("RIGHT", -used - 4, 0)
        paintMaterialBar(row, nil, true)
        if entry.isAlt then
            row.mark:SetVertexColor(0.24, 0.20, 0.12, 0.14)
        elseif isStepReagent(entry.item) then
            row.mark:SetVertexColor(1, 0.78, 0.28, 0.15)
        end
        row:SetAlpha(entry.isAlt and 0.88 or entry.ready and 0.72 or 1)
    end, function(entry)
        if not entry or entry.heading then return end
        if UI.LinkItem(entry.item) then return end
        if Shopping.FillSearch(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item)) then
            Shopping.Search(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item))
            return
        end
        if entry.isAlt and entry.altRecipe and onPickAlt then
            onPickAlt(entry)
            return
        end
        local maker = Recipes.Maker(entry.item)
        if maker then onOpen(maker) end
    end)
    function list:RepaintBars(listW)
        if type(listW) == "number" and listW > 0 then self.knownW = listW end
        local rowW = self.knownW and (self.knownW - (self.scrollable and 12 or 0)) or nil
        for _, row in ipairs(self.rows) do
            if row:IsShown() then paintMaterialBar(row, rowW, true) end
        end
    end
    return list
end

-- Builds the inline expanded detail rows (cost summary, optional Fishing hint, reagents and clickable alternatives)
-- inserted directly below the selected step in the Levelling metro route.
function UI.BuildPlanStepDetails(line, step)
    local Recipes, Levelling, Gather = PF.Engine.Recipes, PF.Engine.Levelling, PF.Engine.Gather
    local Plan, money = PF.Game.Plan, UI.Money
    local parts = {}
    if step.learn then table.insert(parts, UI.Paint(L["Learn first: %s"]:format(money(step.learn)), C.vendor)) end
    if step.special then table.insert(parts, UI.Paint(L["Learn first, for a special currency"], C.vendor)) end
    table.insert(parts, L["Reagent cost for step: %s"]:format(UI.NetMoney(step.cost or 0)))
    local worth = step.worth and step.worth[step.recipe]
    if worth and worth.own > 0 then
        table.insert(parts, L["with your reagents: %s"]:format(UI.NetMoney(worth.net - worth.learn)))
    end
    if step.save and step.save > 0 then table.insert(parts, L["Keep %d for later steps"]:format(step.save)) end
    local rows = { { detail = step, text = table.concat(parts, "   ") } }
    if step.instead then
        table.insert(rows, { detail = step, text = UI.Paint(L["The guide names %s: it is excluded or not available to you"]:format((Locales.Name("recipes", step.instead))), C.vendor) })
    end
    if step.way then table.insert(rows, { detail = step, text = UI.Paint(UI.RecipeWay(step.way), step.way == "owned" and C.enough or C.vendor) }) end
    local fishHint = Gather.RecipeFishHint(step.recipe, PF.Game.Character.Side())
    if fishHint and #fishHint.zones > 0 then
        local zn = {}
        for _, z in ipairs(fishHint.zones) do table.insert(zn, (Locales.Name("places", z))) end
        table.insert(rows, { detail = step, text = UI.Paint(L["%s (%d): %s"]:format(Locales.Name("professions", 356), fishHint.skill, table.concat(zn, ", ")), C.enough) })
    end
    for item, count in Recipes.Reagents(step.recipe) do
        table.insert(rows, { detail = step, item = item, need = count * (step.crafts or 1) })
    end
    if step.from and step.to and ((step.others and #step.others > 0) or step.pinned) then
        table.insert(rows, { detail = step, altHeader = true, pinned = step.pinned })
        local function addAltRow(altId, isPinned)
            local crafts, stockN, coversTo = Plan.AltSummary(line, altId, step.from, step.to)
            table.insert(rows, {
                detail = step, altRecipe = altId, altPinned = isPinned,
                altFrom = step.from, altTo = step.to, altCoversTo = coversTo,
                altCrafts = crafts, altWorth = step.worth and step.worth[altId], altStock = stockN,
                altReagent = Levelling.PrimaryReagent(altId), altCd = Recipes.Cooldown(altId),
            })
        end
        if step.pinned and step.recipe then addAltRow(step.recipe, true) end
        for _, altId in ipairs(step.others or {}) do
            if not step.pinned or altId ~= step.recipe then addAltRow(altId, false) end
        end
    end
    return rows
end

-- Renders one inline expanded detail row (reagent, clickable alternative recipe, alternative header, or info text).
-- Route climbs bottom-to-top, so the trunk passing below an expanded step connects downward to earlier step (pos - 1).
function UI.PaintPlanDetailRow(row, step, covered, aheadColor)
    local Recipes = PF.Engine.Recipes
    local openedIdx, openedPos = step.detail._index, step.detail._pos or 0
    local down = openedPos > 1 and (openedIdx <= covered and C.title or aheadColor) or nil
    row.tl:Set(down and { top = true, bottom = true, topColor = down, bottomColor = down, node = false } or nil)
    if step.altPinned then
        row.mark:SetVertexColor(0.22, 0.78, 0.42, 0.22)
    else
        row.mark:SetVertexColor(1, 0.75, 0.25, step.altRecipe and 0.14 or 0.10)
    end
    if step.item then
        UI.SetIcon(row.icon, PF.Data.items[step.item][1])
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -60, 0)
        row.name:SetText(UI.ItemName(step.item))
        row.name:SetTextColor(unpack(C.text))
        local p = PF.Game.Bags.PhysicalAmounts(step.item)
        local near = p.bags + p.bank
        local localAll = near + p.others
        local all = localAll + p.remote
        local conv = all < step.need and PF.Game.Bags.ConvertibleStock(step.item, true) or nil
        if conv and conv.total > 0 then
            local add = math.min(conv.total, step.need - all)
            row.count:SetText(all .. " (+" .. add .. ") / " .. step.need)
            row.count:SetTextColor(unpack(all + conv.total >= step.need and C.craft or C.short))
        else
            row.count:SetText(math.min(all, step.need) .. " / " .. step.need)
            row.count:SetTextColor(unpack(near >= step.need and C.enough or localAll >= step.need and C.others or all >= step.need and C.remote or C.short))
        end
    elseif step.altRecipe then
        UI.SetIcon(row.icon, Recipes.Icon(step.altRecipe))
        local rName = Locales.Name("recipes", step.altRecipe)
        local cdTag = step.altCd and step.altCd > 0 and UI.Paint(" (" .. L["CD %dh"]:format(math.floor(step.altCd / 3600 + 0.5)) .. ")", C.vendor) or ""
        local pinTag = step.altPinned and (" (" .. L["chosen"] .. ")") or ""
        local worth = step.altWorth
        if not step.altPinned then row.gauge:Set(worth and worth.level) end
        row.count:SetText(worth and UI.NetMoney(worth.net) or "")
        row.count:SetTextColor(unpack(step.altPinned and C.enough or C.text))
        local used = row.altCells and row.altCells:Set(step.altStock, step.altCrafts) or 74
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -used - 4, 0)
        row.name:SetText(rName .. cdTag .. pinTag)
        row.name:SetTextColor(unpack(step.altPinned and C.enough or C.text))
    elseif step.altHeader then
        row.count:SetText(L["Reagents"])
        row.count:SetTextColor(unpack(C.muted))
        row.range:ClearAllPoints()
        row.range:SetPoint("RIGHT", -78, 0)
        row.range:SetWidth(60)
        row.range:SetText(L["Stock"])
        row.range:SetTextColor(unpack(C.muted))
        row.name:SetPoint("LEFT", 52, 0)
        row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
        row.name:SetText(step.pinned and L["Chosen manually (click — auto)"] or L["Alternatives (click to switch):"])
        row.name:SetTextColor(unpack(step.pinned and C.enough or C.title))
    else
        row.name:SetPoint("LEFT", 52, 0)
        row.name:SetPoint("RIGHT", -6, 0)
        row.name:SetText(step.text)
        row.name:SetTextColor(unpack(C.muted))
    end
end

local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local BADGE_RIGHT = 172 -- fixed column for Learn/Keep/Craft badge so pinning (* +N alt.) never shifts icons
local RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Master", "Grand Master" }
local GATHER_COLOR = { 0.30, 0.78, 0.66 }

local function setStepBadge(row, file, color, number)
    UI.Toggle(row.badge, file ~= nil)
    if not file then
        row.badgeText:SetText("")
        return BADGE_RIGHT - 2
    end
    row.badge:SetTexture(MEDIA .. file)
    row.badge:SetVertexColor(unpack(color))
    row.badge:ClearAllPoints()
    row.badgeText:ClearAllPoints()
    if number then
        row.badgeText:SetText(tostring(number))
        row.badgeText:SetPoint("RIGHT", row, "RIGHT", -BADGE_RIGHT, 0)
        local tw = math.ceil(row.badgeText:GetStringWidth()) + 2
        row.badge:SetPoint("RIGHT", row, "RIGHT", -(BADGE_RIGHT + tw), 0)
        return BADGE_RIGHT + tw + 18
    end
    row.badgeText:SetText("")
    row.badge:SetPoint("RIGHT", row, "RIGHT", -BADGE_RIGHT, 0)
    return BADGE_RIGHT + 18
end

-- Paints one row of the Levelling metro route (climbing bottom-to-top: current skill at bottom -> 450 at top).
function UI.PaintPlanRouteRow(row, step, opts)
    local Recipes, Gather, G = PF.Engine.Recipes, PF.Engine.Gather, UI.grid
    local idx, pos, lastPos, covered, ahead = step._index, step._pos, opts.lastPos or 0, opts.covered or 0, opts.ahead
    UI.Toggle(row.icon, step.recipe ~= nil or step.excluded ~= nil or step.item ~= nil or step.altRecipe ~= nil)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", step.detail and 52 or 32, 0)
    row.icon:SetDesaturated(false)
    row.name:ClearAllPoints()
    row.range:ClearAllPoints()
    row.range:SetPoint("RIGHT", -50, 0)
    row.range:SetWidth(54)
    row.count:SetText("")
    row.range:SetText("")
    row.altTag:SetText("")
    row.altCells:Hide()
    row.gauge:Hide()
    setStepBadge(row)
    if step.detail then
        UI.PaintPlanDetailRow(row, step, covered, ahead)
        return
    end
    if idx and pos then
        local up = pos < lastPos and (idx < covered and C.title or ahead) or nil
        local down = pos > 1 and (idx <= covered and C.title or ahead) or nil
        local node = { top = up ~= nil, bottom = down ~= nil, topColor = up, bottomColor = down }
        if step.rank then
            node.shape, node.rim = "diamond", C.title
            node.core = idx <= covered and C.title or nil
        elseif step.gap then
            node.rim = step._line == 186 and GATHER_COLOR or C.short
        else
            local kind = opts.kindOf(step)
            node.rim = step == opts.selected and C.activeEdge or kind == "tool" and C.craft or idx <= covered and C.title or C.buttonText
            node.core = idx <= covered and C.title or nil
        end
        row.tl:Set(node)
    elseif step.excluded then
        row.tl:Set({ rim = C.muted, core = { 0.30, 0.28, 0.25 } })
    else
        row.tl:Set(nil)
    end
    if step.heading then
        row.name:SetPoint("LEFT", 10, 0)
        row.name:SetPoint("RIGHT", -6, 0)
        row.name:SetText(L["Excluded recipes"])
        row.name:SetTextColor(unpack(C.muted))
    elseif step.excluded then
        UI.SetIcon(row.icon, Recipes.Icon(step.excluded))
        row.icon:SetDesaturated(true)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -154, 0)
        row.name:SetText((Locales.Name("recipes", step.excluded)))
        row.name:SetTextColor(unpack(C.muted))
        row.count:SetText(L["excluded"])
    elseif step.rank then
        local first = UI.TrainersForRank(step.rank)[1]
        local level = step.rank.level > 0 and ", " .. L["lvl %d"]:format(step.rank.level) or ""
        row.count:SetText(UI.Money(step.rank.price))
        row.count:SetTextColor(unpack(C.text))
        row.range:ClearAllPoints()
        row.range:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row.name:SetPoint("LEFT", 32, 0)
        row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
        row.name:SetText(L[RANKS[step.rank.cap / 75]] .. UI.Paint("  " .. L["up to %d"]:format(step.rank.cap) .. level, C.muted))
        row.name:SetTextColor(unpack(C.title))
        row.range:SetWidth(0)
        row.range:SetText(first and first.where or "")
        local countW = math.ceil(row.count:GetStringWidth()) + 14
        local avail = math.max(120, (row:GetWidth() or ((opts.routeW or 584) - 2 * G.margin - 12)) - 32 - countW - 8)
        local nameW = math.ceil(row.name:GetStringWidth()) + 4
        local whereW = math.ceil(row.range:GetStringWidth()) + 4
        row.range:SetWidth(math.min(whereW, math.max(66, avail - nameW)))
        row.range:SetTextColor(unpack(C.muted))
    elseif step.gap then
        row.name:SetPoint("LEFT", 32, 0)
        row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
        local miningNodes = step._line == 186 and Gather.MiningGapNodes(step.from, step.to, PF.Game.Character.Side()) or nil
        if miningNodes then
            local names = {}
            for i = 1, math.min(#miningNodes.objs, 3) do table.insert(names, (Locales.Name("objects", miningNodes.objs[i].obj))) end
            row.name:SetText(L["Mine: %s"]:format(table.concat(names, ", ")))
            row.name:SetTextColor(unpack(C.enough))
            row.range:SetText(step.from .. "–" .. step.to)
            row.range:SetTextColor(unpack(GATHER_COLOR))
        else
            row.name:SetText(L["No recipe gives skill here"])
            row.name:SetTextColor(unpack(C.short))
            row.range:SetText(step.from .. "–" .. step.to)
            row.range:SetTextColor(unpack(C.short))
        end
    else
        UI.SetIcon(row.icon, Recipes.Icon(step.recipe))
        row.icon:SetDesaturated(false)
        local kind = opts.kindOf(step)
        row.range:SetText(step.from and (step.to == step.from and tostring(step.from) or (step.from .. "–" .. step.to)) or "")
        row.range:SetTextColor(unpack(C.text))
        row.count:SetText("x" .. (step.crafts or 1))
        row.count:SetTextColor(unpack(C.muted))
        local altN = step.others and #step.others or 0
        if altN > 0 or step.pinned then
            row.altTag:SetText(altN > 0 and (step.pinned and ("* " .. L["+%d alt."]:format(altN)) or L["+%d alt."]:format(altN)) or L["chosen"])
            row.altTag:SetTextColor(unpack((step.pinned or step.better) and C.enough or C.title))
        end
        local rightEdge = BADGE_RIGHT - 2
        if step.tool then
            rightEdge = setStepBadge(row, "Craft", C.craft)
        elseif step.save and step.save > 0 then
            rightEdge = setStepBadge(row, "Keep", C.text, step.save)
        elseif kind == "learn" then
            rightEdge = setStepBadge(row, "Learn", C.vendor)
        end
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -rightEdge - 4, 0)
        row.name:SetText((Locales.Name("recipes", step.recipe)))
        row.name:SetTextColor(unpack(kind == "tool" and C.craft or kind == "profit" and C.enough
            or kind == "learn" and C.vendor or C.text))
    end
    if step == opts.selected then row.mark:SetVertexColor(1, 0.75, 0.25, 0.20) end
end
