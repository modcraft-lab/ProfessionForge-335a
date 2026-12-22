local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors

local MEDIA = "Interface\\AddOns\\ProfessionForge\\Media\\"
local ICON = 12
local CELL -- width of one cell: the widest amount ("999+", "+999", "+99k"), its icon and a gap

-- The places reagents come from, the nearest first. Each has the same color and icon everywhere in the window.
UI.sources = {
    { key = "bags", icon = MEDIA .. "Bags", color = C.enough, name = "Bags" },
    { key = "bank", icon = MEDIA .. "Bank", color = C.bank, name = "Bank" },
    { key = "others", icon = MEDIA .. "Others", color = C.others, name = "Others" },
    { key = "vendor", icon = MEDIA .. "Vendor", color = C.vendor, name = "To buy" },
    { key = "craft", icon = MEDIA .. "Craft", color = C.craft, name = "Crafting" },
}
local LONG = { bags = "From the bags", bank = "More with the bank", others = "More from the mail and other characters",
    vendor = "More if the rest is bought from merchants", craft = "More if reagents are crafted first" }

-- "12" for what is ready now, "+4" for what another place adds.
function UI.SourceAmount(key, amount)
    if amount == math.huge then return "999+" end
    if amount > 999 then amount = math.floor(amount / 1000) .. "k" end
    return (key == "bags" and "" or "+") .. amount
end

local function icon(parent, source)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(source.icon)
    texture:SetVertexColor(unpack(source.color))
    texture:SetWidth(ICON)
    texture:SetHeight(ICON)
    return texture
end

-- Equal cells "number, icon" at the right edge of a list row. Places that add nothing take no room.
function UI.SourceCells(row)
    local cells = {}
    for i, source in ipairs(UI.sources) do
        local cell = { icon = icon(row, source), text = UI.Text(row, nil, source.color, "RIGHT") }
        cell.text:SetPoint("RIGHT", cell.icon, "LEFT", -2, 0)
        cells[i] = cell
    end
    -- amounts: from Bags.Sources, or nil to hide all. Returns the width in use.
    function cells:Set(amounts, right)
        if not CELL then
            local widest = 0
            for _, text in ipairs({ "999+", "+999", "+99k" }) do
                self[1].text:SetText(text)
                widest = math.max(widest, self[1].text:GetStringWidth())
            end
            CELL = math.ceil(widest) + 2 + ICON + 6
        end
        local used = 0
        for i = #UI.sources, 1, -1 do
            local source, cell = UI.sources[i], self[i]
            local amount = amounts and amounts[source.key] or 0
            UI.Toggle(cell.icon, amount > 0)
            UI.Toggle(cell.text, amount > 0)
            if amount > 0 then
                cell.icon:SetPoint("RIGHT", row, "RIGHT", -right - used * CELL, 0)
                cell.text:SetText(UI.SourceAmount(source.key, amount))
                used = used + 1
            end
        end
        return used * CELL
    end
    return cells
end

-- Icons with their names in equal parts of a container. keys: optional subset of UI.sources keys.
-- Returns a function that sets the words, and with a width also spreads the marks over it again.
function UI.PlaceLegend(parent, x, y, width, keys)
    local chosen = {}
    if keys then
        local wanted = {}
        for _, k in ipairs(keys) do wanted[k] = true end
        for _, s in ipairs(UI.sources) do if wanted[s.key] then table.insert(chosen, s) end end
    else
        chosen = UI.sources
    end
    local parts, marks = {}, {}
    local function place(across)
        for i, mark in ipairs(marks) do mark:SetPoint("BOTTOMLEFT", x + (i - 1) * across / #chosen, y) end
    end
    for i, source in ipairs(chosen) do
        marks[i] = icon(parent, source)
        local text = UI.Text(parent, nil, C.muted)
        text:SetPoint("LEFT", marks[i], "RIGHT", 3, 0)
        parts[text] = source.name
    end
    place(width)
    return function(across)
        for text, name in pairs(parts) do text:SetText(L[name]) end
        if across then place(across) end
    end
end

function UI.SourceLegend(parent, x, y, width)
    return UI.PlaceLegend(parent, x, y, width)
end

local SOURCE_BY_KEY = {}
for _, s in ipairs(UI.sources) do SOURCE_BY_KEY[s.key] = s end

-- Unified icon-based material readiness cells on the right side of a row (Plan checklist, Shopping, Queue, Specs).
-- Replaces prose like "in bank: 2  others: 4  merchant: 44" with the same colored icons used in the recipe list.
-- info = { need, have, bags, bank, others, take, missing, sold, ready, offerCost }
-- Returns total width used on the right so the caller can anchor row.name without ever colliding.
function UI.MaterialCells(row)
    local cells = {}
    local offer = UI.Text(row, nil, C.text, "RIGHT")
    local ratio = UI.Text(row, nil, C.text, "RIGHT")
    local check = row:CreateTexture(nil, "ARTWORK")
    check:SetTexture(UI.CHECK)
    check:SetWidth(13)
    check:SetHeight(13)

    local badges = {}
    for _, key in ipairs({ "vendor", "others", "bank" }) do
        local src = SOURCE_BY_KEY[key]
        badges[key] = {
            icon = icon(row, src),
            text = UI.Text(row, nil, src.color, "RIGHT"),
        }
    end

    local function placeRight(widget, x)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -x, 0)
    end

    function cells:Set(info, rightPad)
        local x = rightPad or 6
        if not info then
            offer:Hide(); ratio:Hide(); check:Hide()
            for _, b in pairs(badges) do b.icon:Hide(); b.text:Hide() end
            return x
        end

        -- 1. Optional live merchant offer price (at an open merchant).
        if info.offerCost and info.offerCost > 0 then
            offer:SetText(UI.Money(info.offerCost))
            offer:Show()
            placeRight(offer, x)
            x = x + math.ceil(offer:GetStringWidth()) + 8
        else
            offer:Hide()
        end

        -- 2. Main readiness / shortage indicator: "have / need" when need is known, else "-missing" or vendor badge.
        local need = info.need
        local missing = info.missing or 0
        if need then
            local have = info.have or 0
            local ready = info.ready or have >= need
            ratio:SetText(have .. " / " .. need)
            ratio:SetTextColor(unpack(ready and C.enough or have > 0 and C.text or C.short))
            ratio:Show()
            placeRight(ratio, x)
            x = x + math.ceil(ratio:GetStringWidth()) + 4
            if ready then
                check:Show()
                placeRight(check, x)
                x = x + 15
            else
                check:Hide()
            end
            x = x + 4
        else
            check:Hide()
            if missing > 0 and not info.sold then
                ratio:SetText("-" .. missing)
                ratio:SetTextColor(unpack(C.short))
                ratio:Show()
                placeRight(ratio, x)
                x = x + math.ceil(ratio:GetStringWidth()) + 8
            else
                ratio:Hide()
            end
        end

        -- 3. Unified source icons (only when relevant): yellow Vendor coin, violet Others, blue Bank.
        local show = {
            vendor = (missing > 0 and info.sold) and missing or 0,
            others = (not info.ready and (info.others or 0) > 0) and (missing > 0 and math.min(info.others, missing) or info.others) or 0,
            bank = (info.take or 0) > 0 and info.take or 0,
        }
        for _, key in ipairs({ "vendor", "others", "bank" }) do
            local b, n = badges[key], show[key]
            if n and n > 0 then
                b.icon:Show()
                b.text:Show()
                placeRight(b.icon, x)
                x = x + ICON + 2
                b.text:SetText(n)
                placeRight(b.text, x)
                x = x + math.ceil(b.text:GetStringWidth()) + 8
            else
                b.icon:Hide()
                b.text:Hide()
            end
        end
        return x
    end
    return cells
end

-- Tooltip lines for a recipe: what each place adds, in words.
function UI.ShowSourcesTooltip(owner, recipe)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText((Locales.Name("recipes", recipe)))
    local amounts = PF.Game.Bags.Sources(recipe)
    for _, source in ipairs(UI.sources) do
        local amount = amounts[source.key]
        if amount > 0 then
            local r, g, b = unpack(source.color)
            GameTooltip:AddDoubleLine(L[LONG[source.key]], UI.SourceAmount(source.key, amount), r, g, b, r, g, b)
        end
    end
    if amounts.total == 0 then
        GameTooltip:AddLine(L[amounts.reserved and "Reagents are reserved by the queue" or "Not enough reagents"], unpack(C.short))
    end
    GameTooltip:Show()
end

local function zoneListText(zones, side)
    local names = {}
    for _, place in ipairs(PF.Engine.Gather.ZonesForSide(zones, side, 3)) do
        table.insert(names, (Locales.Name("places", place)))
    end
    return table.concat(names, ", ")
end

local function formatYield(v)
    local s = string.format("%.2f", v)
    return (s:gsub("0+$", ""):gsub("%.$", ""))
end

local function addGatherTooltipLines(item)
    local Gather, Storage, Prices = PF.Engine.Gather, PF.Game.Storage, PF.Game.Prices
    local side = PF.Game.Character.Side()
    local g = Gather.Info(item)
    if g then
        local gr, gg, gb = unpack(C.enough)
        if g.herb then
            local z = zoneListText(g.herb.zones, side)
            local obj = Locales.Name("objects", g.herb.obj)
            GameTooltip:AddLine(L["%s (%d): %s — %s"]:format(Locales.Name("professions", 182), g.herb.skill, obj, z), gr, gg, gb, true)
        elseif g.mine then
            local z = zoneListText(g.mine.zones, side)
            local obj = Locales.Name("objects", g.mine.obj)
            GameTooltip:AddLine(L["%s (%d): %s — %s"]:format(Locales.Name("professions", 186), g.mine.skill, obj, z), gr, gg, gb, true)
        elseif g.skin then
            local z = zoneListText(g.skin.zones, side)
            GameTooltip:AddLine(L["%s (lvl %d-%d): %s"]:format(Locales.Name("professions", 393), g.skin.min, g.skin.max, z), gr, gg, gb, true)
        elseif g.fish then
            local z = zoneListText(g.fish.zones, side)
            GameTooltip:AddLine(L["%s (%d): %s"]:format(Locales.Name("professions", 356), g.fish.skill, z), gr, gg, gb, true)
        end

        local proc = g.mill or g.prosp
        if proc then
            local best = Gather.BestProcess(proc, Prices.Auction)
            if best then
                local act = g.mill and L["Milling"] or L["Prospecting"]
                local line = L["%s: 5x %s -> ~%s"]:format(act, UI.ItemName(best.src), formatYield(best.yield))
                local itemPrice = Prices.Auction(item)
                local cr, cg, cb = unpack(C.title)
                if best.unitCost and itemPrice and itemPrice > 0 then
                    if best.unitCost < itemPrice then
                        line = line .. " (" .. L["cheaper: %s vs %s"]:format(UI.Money(best.unitCost), UI.Money(itemPrice)) .. ")"
                        cr, cg, cb = unpack(C.enough)
                    else
                        line = line .. " (~" .. UI.Money(best.unitCost) .. ")"
                    end
                end
                GameTooltip:AddLine(line, cr, cg, cb, true)
            end
        end
    end

    -- Level 3 cross-account alt hints: who across all synced accounts can gather or craft this item.
    local gLine, gSkill = Gather.PrimarySkill(item)
    if gLine then
        local can = Storage.WhoHasProfession(gLine, gSkill)
        if #can > 0 then
            local parts = {}
            for i = 1, math.min(#can, 3) do
                table.insert(parts, can[i].name .. " (" .. Locales.Name("professions", gLine) .. " " .. can[i].skill .. ")")
            end
            local or1, og1, ob1 = unpack(C.others)
            GameTooltip:AddLine(L["Can gather: %s"]:format(table.concat(parts, ", ")), or1, og1, ob1, true)
        end
    else
        local maker = PF.Engine.Recipes.Maker(item)
        if maker and not PF.Game.TradeSkill.Knows(maker) then
            local cLine = PF.Engine.Recipes.Profession(maker)
            local yellow = PF.Engine.Recipes.Thresholds(maker)
            local can = Storage.WhoHasProfession(cLine, math.max(1, yellow - 25))
            local alts = {}
            for _, who in ipairs(can) do
                if not who.own and #alts < 3 then
                    table.insert(alts, who.name .. " (" .. Locales.Name("professions", cLine) .. " " .. who.skill .. ")")
                end
            end
            if #alts > 0 then
                local cr, cg, cb = unpack(C.craft)
                GameTooltip:AddLine(L["Can craft: %s"]:format(table.concat(alts, ", ")), cr, cg, cb, true)
            end
        end
    end
end

-- The tooltip of an item, and below it who has it, where to gather/mill/prospect it, and which alts can help.
function UI.ShowReagentTooltip(owner, item)
    PF.Core.ShowItemTooltip(owner, item, UI.ItemName(item))
    local r, g, b = unpack(C.others)
    local goods = PF.Game.Bags.Sold(item)
    if goods then
        local price = UI.Money(goods[1])
        if goods[2] > 1 then price = price .. " / " .. goods[2] end
        local red, green, blue = unpack(C.vendor)
        GameTooltip:AddDoubleLine(L["Sold by merchants"], price, red, green, blue, 1, 1, 1)
    end
    local reserved = PF.Game.Bags.Reserved(item)
    if reserved > 0 then
        local cr, cg, cb = unpack(C.craft)
        GameTooltip:AddDoubleLine(L["Reserved by the queue"], reserved, cr, cg, cb, cr, cg, cb)
    end
    for _, holder in ipairs(PF.Game.Storage.Holders(item)) do
        local place = holder.own and L["Mail"] or holder.mail and L["%s, mail"]:format(holder.name) or holder.name
        GameTooltip:AddDoubleLine(place .. " (" .. date("%d.%m", holder.seen) .. ")", holder.amount, r, g, b, r, g, b)
    end
    addGatherTooltipLines(item)
    GameTooltip:Show()
end

-- Live 3-color-bar materials checklist used in the right column of the Levelling workspace.
function UI.MaterialsChecklist(parent, isStepReagent, onOpen)
    local FLAT = "Interface\\Buttons\\WHITE8X8"
    local Shopping, Recipes = PF.Game.Shopping, PF.Engine.Recipes
    return UI.List(parent, function(row)
        row.track = row:CreateTexture(nil, "BORDER")
        row.track:SetTexture(FLAT)
        row.track:SetVertexColor(0.16, 0.13, 0.09, 1)
        row.track:SetHeight(2)
        row.track:SetPoint("BOTTOMLEFT", 28, 2)
        row.parts = {}
        for i, key in ipairs({ "enough", "bank", "others" }) do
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
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self) if self.value then UI.ShowReagentTooltip(self, self.value.item) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        UI.SetIcon(row.icon, PF.Data.items[entry.item][1])
        row.name:SetText(UI.ItemName(entry.item))
        row.name:SetTextColor(unpack(entry.ready and C.muted or C.text))
        local used = row.cells:Set(entry, 6)
        row.name:SetPoint("RIGHT", -used - 6, 0)
        local width = math.max(40, row:GetWidth() - 28 - 6)
        row.track:SetWidth(width)
        local x, left = 28, entry.need
        for i, count in ipairs({ entry.bags, entry.bank, entry.others }) do
            local part = math.min(count, left)
            left = left - part
            local w = entry.need > 0 and math.floor(part / entry.need * width + 0.5) or 0
            row.parts[i]:ClearAllPoints()
            row.parts[i]:SetPoint("BOTTOMLEFT", x, 2)
            row.parts[i]:SetWidth(math.max(1, w))
            UI.Toggle(row.parts[i], w > 0)
            x = x + w
        end
        if isStepReagent(entry.item) then
            row.mark:SetVertexColor(1, 0.78, 0.28, 0.15)
        end
        row:SetAlpha(entry.ready and 0.72 or 1)
    end, function(entry)
        if UI.LinkItem(entry.item) then return end
        if Shopping.FillSearch(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item)) then
            Shopping.Search(GetItemInfo(entry.item) or Locales.ClientName("items", entry.item))
            return
        end
        local maker = Recipes.Maker(entry.item)
        if maker then onOpen(maker) end
    end)
end

-- Builds the inline expanded detail rows (cost summary, optional Fishing hint, reagents and clickable alternatives)
-- inserted directly below the selected step in the Levelling metro route.
function UI.BuildPlanStepDetails(line, step)
    local Recipes, Levelling, Gather = PF.Engine.Recipes, PF.Engine.Levelling, PF.Engine.Gather
    local Plan, money = PF.Game.Plan, UI.Money
    local parts = {}
    if step.learn then table.insert(parts, UI.Paint(L["Learn first: %s"]:format(money(step.learn)), C.vendor)) end
    if step.special then table.insert(parts, UI.Paint(L["Learn first, for a special currency"], C.vendor)) end
    table.insert(parts, L["Costs: %s"]:format(money(step.cost or 0)))
    if step.save and step.save > 0 then table.insert(parts, L["Keep %d for later steps"]:format(step.save)) end
    local rows = { { detail = step, text = table.concat(parts, "   ") } }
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
        for _, altId in ipairs(step.others or {}) do
            local crafts, estCost, stockN, coversTo = Plan.AltSummary(line, altId, step.from, step.to)
            table.insert(rows, {
                detail = step, altRecipe = altId,
                altFrom = step.from, altTo = step.to, altCoversTo = coversTo,
                altCrafts = crafts, altCost = estCost, altStock = stockN,
                altReagent = Levelling.PrimaryReagent(altId), altCd = Recipes.Cooldown(altId),
            })
        end
    end
    return rows
end

-- Renders one inline expanded detail row (reagent, clickable alternative recipe, alternative header, or info text).
function UI.PaintPlanDetailRow(row, step, covered, lastPos, aheadColor)
    local Recipes, money = PF.Engine.Recipes, UI.Money
    local openedIdx, openedPos = step.detail._index, step.detail._pos or 0
    local down = openedPos < lastPos and (openedIdx < covered and C.title or aheadColor) or nil
    row.tl:Set(down and { top = true, bottom = true, topColor = down, bottomColor = down, node = false } or nil)
    row.mark:SetVertexColor(1, 0.75, 0.25, step.altRecipe and 0.14 or 0.10)
    if step.item then
        UI.SetIcon(row.icon, PF.Data.items[step.item][1])
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -60, 0)
        row.name:SetText(UI.ItemName(step.item))
        row.name:SetTextColor(unpack(C.text))
        local p = PF.Game.Bags.PhysicalAmounts(step.item)
        local near, all = p.bags + p.bank, p.bags + p.bank + p.others
        row.count:SetText(math.min(all, step.need) .. " / " .. step.need)
        row.count:SetTextColor(unpack(near >= step.need and C.enough or all >= step.need and C.others or C.short))
    elseif step.altRecipe then
        UI.SetIcon(row.icon, Recipes.Icon(step.altRecipe))
        local rName = Locales.Name("recipes", step.altRecipe)
        local suffix = ""
        if step.altCd and step.altCd > 0 then
            suffix = UI.Paint(" (" .. L["CD %dh"]:format(math.floor(step.altCd / 3600 + 0.5)) .. ")", C.vendor)
        elseif step.altReagent then
            local regName = UI.ItemName(step.altReagent)
            if not Locales.Lower(rName):find(Locales.Lower(regName), 1, true) then
                suffix = UI.Paint(" (" .. regName .. ")", C.muted)
            end
        end
        local c = step.altCost or 0
        row.count:SetText(c >= 0 and money(c) or UI.Paint("-" .. money(-c), C.enough))
        row.count:SetTextColor(unpack(C.text))
        if (step.altStock or 0) > 0 then
            row.range:ClearAllPoints()
            row.range:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            row.range:SetWidth(0)
            row.range:SetText(L["have %d"]:format(step.altStock))
            row.range:SetTextColor(unpack(step.altStock >= (step.altCrafts or 1) and C.enough or C.bank))
            row.name:SetPoint("RIGHT", row.range, "LEFT", -8, 0)
        else
            row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        end
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetText(rName .. suffix)
        row.name:SetTextColor(unpack(C.text))
    elseif step.altHeader then
        row.name:SetPoint("LEFT", 52, 0)
        if step.pinned then
            row.count:SetText(L["Reset to auto"])
            row.count:SetTextColor(unpack(C.title))
            row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            row.name:SetText(L["Chosen manually"])
            row.name:SetTextColor(unpack(C.enough))
        else
            row.name:SetPoint("RIGHT", -6, 0)
            row.name:SetText(L["Alternatives (click to switch):"])
            row.name:SetTextColor(unpack(C.title))
        end
    else
        row.name:SetPoint("LEFT", 52, 0)
        row.name:SetPoint("RIGHT", -6, 0)
        row.name:SetText(step.text)
        row.name:SetTextColor(unpack(C.muted))
    end
end
