local _, PF = ...
local UI, L, Locales, Recipes = PF.UI, PF.L, PF.Locales, PF.Engine.Recipes
local C, G = UI.colors, UI.grid

local SIDE = 30 -- width of the - and + buttons

-- The name from the game server wins, so the window says the same as the bags. The own table covers items not seen yet.
function UI.ItemName(item)
    return Locales.MatchesClient() and GetItemInfo(item) or Locales.Name("items", item)
end

-- Buttons and the wheel change an amount by 1, with Shift by 5, with Ctrl by 10. direction: 1 or -1.
function UI.Step(direction)
    return direction * (IsControlKeyDown() and 10 or IsShiftKeyDown() and 5 or 1)
end

-- box: from UI.EditBox. The panel around it is a little larger and takes the wheel too.
function UI.StepByWheel(box, onStep)
    for _, part in ipairs({ box, box.panel }) do
        part:EnableMouseWheel(true)
        part:SetScript("OnMouseWheel", function(_, delta) onStep(UI.Step(delta)) end)
    end
end

local function requirements(id)
    local out = {}
    local categories, items = Recipes.Tools(id)
    for _, category in ipairs(categories) do table.insert(out, (Locales.Name("tools", category))) end
    for _, item in ipairs(items) do table.insert(out, UI.ItemName(item)) end
    return table.concat(out, ", ")
end

local function hideTooltip() GameTooltip:Hide() end

-- Three rows on the common grid: a slider, the amount and "Max", then "To queue" and "Create". The status above
-- says what is being crafted or why it cannot be. onAmount(amount) is called when the player changes it.
local function CraftBar(view, onAmount)
    local bar = {}
    local TradeSkill, Queue = PF.Game.TradeSkill, PF.Game.Queue
    -- limit: crafts from the bags as they are. now: "Max", also with reagents crafted first from the bags; what lies in
    -- the bank, on other characters or at merchants does not count, the table above shows it. top: the end of the slider.
    -- A larger amount can be typed: the queue accepts it and tells what to bring.
    local recipe, limit, top, opens, knows = nil, 0, 1, false, false

    local amount, slider, create
    local createName = ""
    local function set(n) amount:SetText(tostring(math.max(1, math.min(n, 999)))) end
    local function get() return tonumber(amount:GetText()) or 1 end

    local function follow()
        if not slider then return end
        slider:Sync(get(), top)
        -- With fewer reagents in the bags than chosen, the button tells how many it makes.
        create.label:SetText(limit > 0 and get() > limit and L["Create %d"]:format(limit) or createName)
        onAmount(get())
    end

    local less = UI.Button(view, SIDE, function() set(get() + UI.Step(-1)) end)
    less.label:SetText("-")
    less:SetPoint("BOTTOMLEFT", G.margin, G.upper)
    amount = UI.EditBox(view, G.half - 2 * (SIDE + G.space), follow)
    amount:SetNumeric(true)
    amount:SetJustifyH("CENTER")
    amount.panel:SetPoint("LEFT", less, "RIGHT", G.space, 0)
    UI.StepByWheel(amount, function(by) if knows then set(get() + by) end end)
    local more = UI.Button(view, SIDE, function() set(get() + UI.Step(1)) end)
    more.label:SetText("+")
    more:SetPoint("LEFT", amount.panel, "RIGHT", G.space, 0)
    local max = UI.Button(view, G.half, function() set(top) end)
    max:SetPoint("BOTTOMRIGHT", -G.margin, G.upper)

    local toQueue = UI.Button(view, G.half, function()
        amount:ClearFocus()
        set(get())
        Queue.Add(recipe, get())
    end)
    toQueue:SetPoint("BOTTOMLEFT", G.margin, G.lower)
    create = UI.Button(view, G.half, function()
        amount:ClearFocus()
        if Queue.IsCrafting() then
            Queue.Stop()
        elseif opens then
            TradeSkill.Open(Recipes.Profession(recipe))
        else
            local count = Recipes.IsEnchant(recipe) and 1 or math.min(get(), limit)
            set(count)
            Queue.CraftByHand(recipe, count)
        end
    end)
    create:SetPoint("BOTTOMRIGHT", -G.margin, G.lower)
    local stopOverlay = UI.StopOverlay(create, function()
        amount:ClearFocus()
        Queue.Stop()
    end)
    slider = UI.Slider(view, G.inner, set)
    slider:SetPoint("BOTTOMLEFT", G.margin, G.slider)
    -- While the shown recipe is crafted by hand the progress takes the place of the slider.
    local progress = UI.CraftBar(view, true)
    progress:SetPoint("BOTTOMLEFT", G.margin, G.slider - 1)
    local status = UI.Status(view, G.raise)

    function bar:Amount() return math.max(1, get()) end
    function bar:StatusHeight() return (status:GetText() or "") ~= "" and math.max(14, status:GetHeight()) or 0 end

    -- sources: from Bags.Sources. detail: optional Bags.Breakdown for vendor/sub-craft status context.
    function bar:SetRecipe(id, sources, detail)
        local line = Recipes.Profession(id)
        local learned = TradeSkill.Learned()[line]
        knows = TradeSkill.Knows(id)
        local crafting = Queue.IsCrafting()
        local byHand = crafting and Queue.Batch().byHand
        opens = learned and TradeSkill.Current() ~= line or false
        limit = Recipes.IsEnchant(id) and math.min(sources.bags, 1) or sources.bags
        local another = id ~= recipe
        recipe = id
        local now = math.min(PF.Game.Bags.Now(id), 999)
        top = math.max(1, now)

        local why
        if not learned then
            why = L["Profession not learned"]
        elseif not opens and not knows then
            why = L["Not learned"]
        elseif crafting and not byHand then
            why = L["The queue is crafting"]
        elseif not opens and sources.bags == 0 then
            if sources.reserved then
                why = L["Reagents are reserved for crafting"]
            elseif sources.bank > 0 then
                why = L["Reagents are in the bank"]
            elseif sources.others > 0 then
                why = L["Reagents are in the mail or with other characters"]
            elseif sources.remote > 0 then
                why = L["Reagents are on another account"]
            elseif sources.vendor > 0 then
                local places = detail and #detail.vendorPlaces > 0 and UI.FormatPlaces(detail.vendorPlaces)
                why = places and L["Reagents: %s + buy from merchants"]:format(places) or L["Buy the rest from merchants"]
            elseif sources.craft > 0 then
                local places = detail and #detail.craftPlaces > 0 and UI.FormatPlaces(detail.craftPlaces)
                local convs = detail and detail.conversions or {}
                if #convs > 0 and #(detail.craftRecipes or {}) == 0 then
                    local profConv
                    for _, c in ipairs(convs) do if c.kind == "prof" then profConv = c; break end end
                    if profConv then
                        local profName = Locales.Name("professions", profConv.line)
                        local whoTag = profConv.whoOwn and profName or (profConv.who .. ", " .. profName)
                        why = L["Convert first (%s): %s"]:format(whoTag, Locales.Name("recipes", profConv.recipe))
                    else
                        why = places and L["Raw in %s — combine or split in bags"]:format(places)
                            or L["Combine or split reagents in your bags"]
                    end
                else
                    why = places and L["Raw in %s — craft via queue"]:format(places)
                        or L["Reagents can be crafted first, use the queue"]
                end
            else
                why = L["Not enough reagents"]
            end
        end
        local text, color = UI.CraftStatus(true, id)
        UI.Toggle(slider, not progress:Refresh(id))
        status:SetText(byHand and text or why or text or "")
        status:SetTextColor(unpack((byHand or not why) and color or C.short))
        createName = byHand and L["Stop"] or opens and L["Open profession"] or Recipes.IsEnchant(id) and L["Enchant"] or L["Create"]
        if byHand or opens or Recipes.IsEnchant(id) then limit = 0 end -- these names stay as they are
        if another and not amount:HasFocus() then amount:SetText("1") end
        follow()
        create:SetUsable(byHand or not why)
        stopOverlay:SetShownSafe(byHand)
        max.label:SetText(L["Max: %d"]:format(now))
        toQueue.label:SetText(L["To queue"])
        less.hint = L["Shift: ±5, Ctrl: ±10"]
        more.hint = less.hint
        for _, part in ipairs({ less, more, max, toQueue }) do part:SetUsable(knows) end
        slider:SetUsable(knows and top > 1)
    end

    PF.Core.On("REPEAT_CHANGED", function()
        local batch = Queue.Batch()
        if not batch or not batch.byHand or batch.recipe ~= recipe or amount:HasFocus() then return end
        -- rest: a broken series, what one more click should make. The count of the client is no help: it stays at 1.
        amount:SetText(tostring(batch.rest or batch.left))
    end)
    return bar
end

-- Groups other-character / other-account / mail holders across reagents of `id` (plus optional raw sub-craft items):
--   { { text = "AltOne: Frostweave Cloth x13", remote = false }, { text = "PeerChar: ...", remote = true } }
function UI.RecipeHolderLines(id, maxLines, extraItems)
    local byWho, order, seenItem = {}, {}, {}
    local function scanItem(item)
        if seenItem[item] then return end
        seenItem[item] = true
        local itemName = UI.ItemName(item)
        for _, h in ipairs(PF.Game.Storage.Holders(item)) do
            local who = h.own and L["Mail"] or h.mail and L["%s, mail"]:format(h.name) or h.name
            if not byWho[who] then
                byWho[who] = { items = {}, remote = h.remote == true }
                table.insert(order, who)
            end
            table.insert(byWho[who].items, itemName .. " x" .. h.amount)
        end
    end
    for item in Recipes.Reagents(id) do scanItem(item) end
    if extraItems then
        for _, item in ipairs(extraItems) do scanItem(item) end
    end
    local lines, limit = {}, maxLines or 4
    for i = 1, math.min(#order, limit) do
        local who = order[i]
        table.insert(lines, { text = who .. ": " .. table.concat(byWho[who].items, ", "), remote = byWho[who].remote })
    end
    if #order > limit then
        table.insert(lines, { text = L["and %d more"]:format(#order - limit), remote = false })
    end
    return lines
end

-- Shows same-account and other-account reagent holders on ANY item tooltip across the game (bags, bank, AH, mail, chat).
-- Cached per itemID and skipped during combat so raid hover tooltips cost 0 ms.
local tipHolderCache = {}
PF.Core.On("STORAGE_CHANGED", function() wipe(tipHolderCache) end)
PF.Core.On("OPTION_CHANGED", function() wipe(tipHolderCache) end)
PF.Core.On("SYNC_CHANGED", function() wipe(tipHolderCache) end)
GameTooltip:HookScript("OnTooltipSetItem", function(tip)
    if UI._inReagentTooltip or InCombatLockdown() or not PF.Core.Option or not PF.Core.Option("altsCount") then return end
    local _, link = tip:GetItem()
    local item = link and tonumber(link:match("item:(%d+)"))
    if not item then return end
    local cached = tipHolderCache[item]
    if cached == nil then
        local holders = PF.Game.Storage.Holders(item)
        if not holders or #holders == 0 then
            cached = false
        else
            local locParts, remParts = {}, {}
            for _, h in ipairs(holders) do
                local who = h.own and L["Mail"] or h.mail and L["%s, mail"]:format(h.name) or h.name
                local dst = h.remote and remParts or locParts
                if #dst < 4 then table.insert(dst, who .. " (" .. h.amount .. ")") end
            end
            cached = {
                loc = #locParts > 0 and table.concat(locParts, ", ") or nil,
                rem = #remParts > 0 and table.concat(remParts, ", ") or nil,
            }
        end
        tipHolderCache[item] = cached
    end
    if not cached then return end
    if cached.loc then
        local r, g, b = unpack(C.others)
        tip:AddLine(L["With others: %s"]:format(cached.loc), r, g, b, true)
    end
    if cached.rem then
        local r, g, b = unpack(C.remote)
        tip:AddLine(L["Another account: %s"]:format(cached.rem), r, g, b, true)
    end
end)

-- onOpen(recipe) is called when a reagent with its own recipe is clicked, onStar(recipe) by the favourites star.
function UI.RecipeDetails(parent, onOpen, onStar)
    local view = UI.Panel(parent)
    local recipe

    view.icon = UI.IconButton(view, 44)
    view.icon:SetPoint("TOPLEFT", G.margin, -G.margin)
    view.iconCount = view.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    view.iconCount:SetJustifyH("RIGHT")
    view.iconCount:SetPoint("BOTTOMRIGHT", -3, 3)
    view.icon:SetScript("OnEnter", function(self)
        local product = not Recipes.IsEnchant(recipe) and Recipes.Product(recipe)
        if product then
            PF.Core.ShowItemTooltip(self, product, UI.ItemName(product))
        else
            PF.Core.ShowRecipeTooltip(self, recipe)
        end
    end)
    view.icon:SetScript("OnLeave", hideTooltip)
    view.icon:SetScript("OnClick", function() UI.LinkRecipe(recipe) end)
    -- A long name takes more lines beside the icon; what follows moves down, see SetRecipe.
    view.name = UI.Lines(view, G.inner - 44 - 10 - 30, "GameFontNormalLarge", C.title)
    view.name:SetSpacing(0)
    view.name:SetPoint("TOPLEFT", view.icon, "TOPRIGHT", 10, -2)
    view.star = UI.IconButton(view, 24, function() onStar(recipe) end)
    view.star:SetPoint("TOPRIGHT", -G.margin, -G.margin)
    view.star.icon:SetTexture(UI.STAR)
    view.status = UI.Text(view, nil, C.muted)
    view.status:SetPoint("TOPLEFT", view.name, "BOTTOMLEFT", 0, -6)

    view.info = UI.Lines(view, G.inner - 8)
    view.info:SetPoint("TOPLEFT", G.margin + 4, -64)
    view.info:SetSpacing(3)

    view.reagents = UI.ReagentTable(view, onOpen)
    view.reagents:SetPoint("TOPLEFT", view.info, "BOTTOMLEFT", -4, -8)
    view.holders = UI.Lines(view, G.inner - 8, nil, C.others)
    view.holders:SetPoint("TOPLEFT", view.reagents, "BOTTOMLEFT", 4, -8)
    view.holders:SetSpacing(2)
    local holdersBox = CreateFrame("Frame", nil, view)
    holdersBox:SetAllPoints(view.holders)
    holdersBox:EnableMouse(true)
    local holderTipHead, holderTipLines, holderTruncated
    holdersBox:SetScript("OnEnter", function(self)
        if not holderTruncated or not holderTipLines or #holderTipLines == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(holderTipHead, unpack(C.title))
        for _, entry in ipairs(holderTipLines) do
            local r, g, b = unpack(entry.remote and C.remote or C.others)
            GameTooltip:AddLine(entry.text, r, g, b, true)
        end
        GameTooltip:Show()
    end)
    holdersBox:SetScript("OnLeave", hideTooltip)
    holdersBox:Hide()

    view.hint = UI.Text(view, nil, C.muted)
    view.hint:SetPoint("BOTTOMLEFT", G.margin + 4, G.status + G.raise + 20)
    local sources, craft
    local lastInfoTop, lastToLearn, lastMakeable = 64, false, false
    local function textHeight(fs)
        return math.max(fs:GetHeight() or 0, fs:GetStringHeight() or 0)
    end
    local function fitBottom()
        if not recipe or lastToLearn then
            view.holders:SetText(""); view.holders:Hide(); holdersBox:Hide()
            view.hint:SetText("")
            return
        end
        local statusH = craft:StatusHeight()
        local bottomFloor = G.status + G.raise + (statusH > 0 and (statusH + 6) or 4)
        local panelH = view:GetHeight()
        if not panelH or panelH < 200 then panelH = 548 end
        local infoH = math.max(14, textHeight(view.info)) + 2
        local usedTop = lastInfoTop + infoH + 8 + view.reagents:GetHeight() + 8
        local availH = panelH - usedTop - bottomFloor - 2
        local hintText = lastMakeable and L["Click a reagent to see how it is made."] or ""
        view.hint:ClearAllPoints()
        view.hint:SetPoint("BOTTOMLEFT", G.margin + 4, bottomFloor)

        holderTruncated = false
        if not holderTipLines or #holderTipLines == 0 or availH < 14 then
            view.holders:SetText(""); view.holders:Hide(); holdersBox:Hide()
            view.hint:SetText(availH >= 16 and hintText or "")
            return
        end
        local painted = {}
        for i, entry in ipairs(holderTipLines) do
            painted[i] = UI.Paint(entry.text, entry.remote and C.remote or C.others)
        end
        local headLine = UI.Paint(holderTipHead, C.title)
        view.holders:Show()
        view.holders:SetText(headLine .. "\n" .. table.concat(painted, "\n"))
        local fullH = textHeight(view.holders) + 2
        if fullH <= availH then
            holdersBox:Hide()
            view.hint:SetText((availH - fullH) >= 18 and hintText or "")
            return
        end
        view.hint:SetText("")
        holderTruncated = true
        for k = #painted - 1, 1, -1 do
            local slice = { headLine }
            for i = 1, k do table.insert(slice, painted[i]) end
            table.insert(slice, UI.Paint(L["and %d more (hover)"]:format(#painted - k), C.muted))
            view.holders:SetText(table.concat(slice, "\n"))
            if textHeight(view.holders) + 2 <= availH then
                holdersBox:Show()
                return
            end
        end
        view.holders:SetText(headLine .. " " .. UI.Paint(L["%d characters (hover)"]:format(#painted), C.muted))
        if textHeight(view.holders) + 2 <= availH then
            holdersBox:Show()
        else
            holderTruncated = false
            view.holders:SetText(""); view.holders:Hide(); holdersBox:Hide()
        end
    end
    local function showReagents(amount)
        if recipe then return view.reagents:Set(recipe, math.max(1, amount), sources) end
    end
    local controls = CreateFrame("Frame", nil, view)
    controls:SetAllPoints()
    craft = CraftBar(controls, showReagents)

    -- A recipe still to learn shows where to get it in place of the crafting controls.
    view.where = UI.WhereToLearn(view)
    view.where:SetPoint("TOPLEFT", view.reagents, "BOTTOMLEFT", 0, -6)
    view.where:SetPoint("BOTTOMRIGHT", -G.margin, G.margin)

    -- Keeps the recipe name clear of the Back button when it sits to the left of the star.
    function view:SetBack(shown)
        self.name:SetWidth(G.inner - 44 - 10 - (shown and 104 or 30))
        if recipe then
            local below = 10 + self.name:GetHeight() + (self.status:GetText() ~= "" and 6 + self.status:GetHeight() or 0)
            lastInfoTop = math.max(64, below + 10)
            self.info:SetPoint("TOPLEFT", G.margin + 4, -lastInfoTop)
            fitBottom()
        end
    end

    -- known: true, false, or nil when the profession was never opened.
    function view:SetRecipe(id, known)
        recipe, sources = id, PF.Game.Bags.Sources(id)
        UI.SetIcon(self.icon.icon, Recipes.Icon(id))
        self.name:SetText((Locales.Name("recipes", id)))
        local favourite = PF.Core.char.favourites[id]
        self.star.hint = favourite and L["Remove from favourites"] or L["Add to favourites"]
        self.star:SetActive(favourite)
        self.star.icon:SetVertexColor(unpack(favourite and C.star or C.muted))
        local learned = PF.Game.TradeSkill.Learned()[Recipes.Profession(id)]
        local toLearn = not learned or known == false
        self.status:SetText(not learned and L["Profession not learned"] or toLearn and L["Not learned"] or "")
        local below = 10 + self.name:GetHeight() + (self.status:GetText() ~= "" and 6 + self.status:GetHeight() or 0)
        lastInfoTop = math.max(64, below + 10)
        self.info:SetPoint("TOPLEFT", G.margin + 4, -lastInfoTop)

        local SEP = "  |cff8c8c8c·|r  "
        local meta = { UI.Paint(L["Skill levels"] .. ":", C.muted) .. string.format("  |cffffff00%d|r  |cff40bf40%d|r  |cff8c8c8c%d|r", Recipes.Thresholds(id)) }
        local min, max = Recipes.Made(id)
        local madeText = max > 1 and (min == max and tostring(max) or (min .. "-" .. max)) or ""
        self.iconCount:SetText(madeText)
        if max > 1 then
            table.insert(meta, UI.Paint(L["Makes:"], C.muted) .. " " .. UI.Paint(madeText, C.text))
        end
        local level = Recipes.RequiredLevel(id) or 0
        if level > 1 then
            table.insert(meta, UI.Paint(L["Lvl"], C.muted) .. " " .. UI.Paint(level, C.text))
        end
        local cooldown = Recipes.Cooldown(id)
        local cdState = not toLearn and PF.Game.Cooldowns.ForRecipe(id) or nil
        local cdText
        if cdState and not cdState.ready then
            cdText = UI.Paint(L["On cooldown: %s"]:format(SecondsToTime(cdState.remaining)), C.vendor)
        elseif cdState and cdState.ready then
            cdText = UI.Paint(L["Cooldown ready"], C.enough)
        elseif cooldown then
            cdText = UI.Paint(L["CD: %s"]:format(SecondsToTime(cooldown)), C.muted)
        end
        local lines = {}
        if cdText and #meta <= 2 then
            table.insert(meta, cdText)
            table.insert(lines, table.concat(meta, SEP))
        else
            table.insert(lines, table.concat(meta, SEP))
            if cdText then table.insert(lines, cdText) end
        end

        local reqs = {}
        local focus, tools = Recipes.Focus(id), requirements(id)
        if tools ~= "" then table.insert(reqs, UI.Paint(tools, C.text)) end
        if focus then table.insert(reqs, UI.Paint((Locales.Name("focuses", focus)), C.text)) end
        if #reqs > 0 then
            table.insert(lines, UI.Paint(L["Requires:"], C.muted) .. " " .. table.concat(reqs, SEP))
        end

        local profit, guessed, auction = PF.Game.Prices.Profit(id)
        if profit then
            local cost = PF.Game.Prices.Reagents(id)
            local mark, sign = guessed and "~" or "", profit >= 0 and "+" or "-"
            local pCol = guessed and C.muted or profit > 0 and C.enough or C.short
            table.insert(lines, table.concat({
                UI.Paint(L["Reagents:"], C.muted) .. " " .. UI.Paint(mark .. UI.ShortMoney(cost), C.text),
                UI.Paint(L["Auction:"], C.muted) .. " " .. UI.Paint(UI.ShortMoney(auction), C.text),
                UI.Paint(mark .. sign .. UI.ShortMoney(math.abs(profit)), pCol),
            }, "   |cff8c8c8c·|r  "))
        end
        local function compactList(items, limit)
            local out = {}
            for i = 1, math.min(#items, limit) do table.insert(out, items[i]) end
            if #items > limit then table.insert(out, L["and %d more"]:format(#items - limit)) end
            return table.concat(out, ", ")
        end
        local detail = (sources.vendor > 0 or sources.craft > 0) and PF.Game.Bags.Breakdown(id) or nil
        if sources.vendor > 0 then
            local buyNames = {}
            for _, item in ipairs(detail and detail.buy or {}) do table.insert(buyNames, UI.ItemName(item)) end
            local amt = UI.SourceAmount("vendor", sources.vendor)
            local head = #buyNames > 0
                and (L["Buy"] .. " (" .. amt .. "): " .. compactList(buyNames, 2))
                or (L["More if the rest is bought from merchants"] .. ": " .. amt)
            local line = (detail and #detail.vendorPlaces > 0)
                and (UI.Paint(head, C.vendor) .. SEP .. UI.FormatPlaces(detail.vendorPlaces, true))
                or UI.Paint(head, C.vendor)
            table.insert(lines, line)
        end
        if sources.craft > 0 then
            local stepNames = {}
            for _, rid in ipairs(detail and detail.craftRecipes or {}) do
                table.insert(stepNames, (Locales.Name("recipes", rid)))
            end
            for _, c in ipairs(detail and detail.conversions or {}) do
                if c.kind == "prof" then
                    local label = Locales.Name("recipes", c.recipe)
                    if not c.whoOwn and c.who then label = label .. " (" .. c.who .. ")" end
                    table.insert(stepNames, label)
                elseif c.kind == "join" then
                    table.insert(stepNames, L["combine %s"]:format(UI.ItemName(c.src)))
                elseif c.kind == "split" then
                    table.insert(stepNames, L["split %s"]:format(UI.ItemName(c.src)))
                end
            end
            local amt = UI.SourceAmount("craft", sources.craft)
            local head = #stepNames > 0
                and (L["From raw"] .. " (" .. amt .. "): " .. compactList(stepNames, 3))
                or (L["More if reagents are crafted first"] .. ": " .. amt)
            local line = (detail and #detail.craftPlaces > 0)
                and (UI.Paint(head, C.craft) .. SEP .. UI.FormatPlaces(detail.craftPlaces, true))
                or UI.Paint(head, C.craft)
            table.insert(lines, line)
        end
        self.info:SetText(table.concat(lines, "\n"))

        craft:SetRecipe(id, sources, detail)
        UI.Toggle(controls, not toLearn)
        UI.Toggle(self.where, toLearn)
        if toLearn then self.where:SetRecipe(id) end
        lastToLearn = toLearn
        lastMakeable = showReagents(toLearn and 1 or craft:Amount())
        holderTipLines = not toLearn and UI.RecipeHolderLines(id, 12, detail and detail.rawItems) or {}
        local hasLocal, hasRemote = false, false
        for _, entry in ipairs(holderTipLines) do
            if entry.remote then hasRemote = true else hasLocal = true end
        end
        holderTipHead = (hasRemote and not hasLocal) and L["On another account:"] or L["With others:"]
        fitBottom()
    end
    return view
end
