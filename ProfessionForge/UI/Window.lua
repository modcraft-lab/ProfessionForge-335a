local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local Gather = PF.Engine.Gather
local TradeSkill, Queue, Shopping, Storage, Cooldowns = PF.Game.TradeSkill, PF.Game.Queue, PF.Game.Shopping, PF.Game.Storage, PF.Game.Cooldowns

local function cooldownLabel(entry)
    return entry.group == "transmute" and L["Transmutation"] or (Locales.Name("recipes", entry.recipe))
end

local EDGE, HEADER, HEIGHT, ICON = 12, 56, 636, 30
local RAIL_W, RAIL_PAD, RAIL_GAP, RAIL_DIV_GAP, TAB_H = 42, 14, 5, 15, 34
local CONTENT_X = EDGE + RAIL_W + G.gap -- left vertical profession rail (42 px) + gap (8 px)
local CONTENT_TOP = HEADER              -- single unified top header (workspace tabs sit directly over column 1)
local WIDTH = CONTENT_X + 3 * G.column + 2 * G.gap + EDGE -- full width for Plan, Specs, Settings (1206 px)
local CRAFT_NARROW = CONTENT_X + G.column + G.gap + G.detail + EDGE -- rail + list + RecipeDetails (400 px)
local CRAFT_WIDE = CRAFT_NARROW + G.gap + G.detail                  -- rail + list + RecipeDetails + symmetric Queue (400 px)
local MAX_EXTRA = 320                            -- how much wider the left column can be dragged in Craft
local MODES = {
    { key = "craft", label = "Craft" },
    { key = "plan", label = "Levelling" },
    { key = "specs", label = "Specializations" },
}
local window, drag, lastCraftLine

local function currentMode()
    local tab = Core.char and Core.char.tab
    if tab == "plan" or tab == "specs" then return tab end
    return "craft"
end

local function extra() return currentMode() == "craft" and not (window and window.settings and window.settings:IsShown()) and (Core.char.extra or 0) or 0 end
local function base(wide, isCraft) return isCraft and (wide and CRAFT_WIDE or CRAFT_NARROW) or WIDTH end
local function currentWidth()
    local settings = window and window.settings and window.settings:IsShown()
    local mode = currentMode()
    local isCraft = not settings and mode == "craft"
    local wide = settings or mode ~= "craft" or Core.char.queueShown
    return base(wide, isCraft) + extra()
end
local function scale(width)
    local w = width or (window and window.settings and currentWidth() or math.max(WIDTH, CRAFT_WIDE))
    return math.min(Core.profile.scale, UIParent:GetWidth() * 0.98 / w) -- never wider than the screen
end

-- Everything that depends on the width of the window and left column.
local function layout(wide, more, dragging)
    local isCraft = currentMode() == "craft" and not (window and window.settings and window.settings:IsShown())
    local middle = isCraft and (CONTENT_X + G.column + more + G.gap + G.detail / 2)
        or (CONTENT_X + G.column + G.gap + G.column / 2)
    window.title:ClearAllPoints()
    window.title:SetPoint("TOP", window, "TOPLEFT", middle, -11)
    window.skill:ClearAllPoints()
    if wide then
        window.skill:SetPoint("TOP", window, "TOPLEFT", middle, -31)
    else
        window.skill:SetPoint("TOPRIGHT", -EDGE, -33)
    end
    window.recipes:SetWidth(G.column + G.gap + G.detail + more)
    window.recipes:SetExtra(more, dragging)
    window.splitter:SetPoint("TOPLEFT", CONTENT_X + G.column + more, -CONTENT_TOP)
    window.splitter:SetPoint("BOTTOMLEFT", CONTENT_X + G.column + more, EDGE)
    if dragging then return end

    -- Three strictly equal workspace tabs anchored directly above column 1, flush with the header rule.
    local tabW = G.column / #MODES
    local tabY = -(CONTENT_TOP - 4 - TAB_H)
    for i, m in ipairs(MODES) do
        local b = window.modes[m.key]
        b:SetWidth(tabW)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", CONTENT_X + (i - 1) * tabW, tabY)
    end
end

local function isFavourites() return Core.char.profession == UI.FAVOURITES end

-- Craft uses list (372) + card (400) (+ symmetric 400 px queue); Levelling, Specializations and Settings keep 1206 px.
local function arrange(settings, dragging)
    local mode = currentMode()
    local isCraft = not settings and mode == "craft"
    local wide = settings or mode ~= "craft" or Core.char.queueShown
    local more = extra()
    local w = base(wide, isCraft) + more
    window:SetWidth(w)
    if dragging then
        layout(wide, more, true)
        return wide
    end
    UI.Rescale(window, "position", scale(w))
    window.close:ClearAllPoints()
    window.close:SetPoint("TOPRIGHT", -EDGE, wide and -19 or -8)
    window.skill:SetWidth(isCraft and (wide and G.detailInner or G.detail) or G.inner)
    layout(wide, more)
    UI.Toggle(window.splitter, isCraft)
    UI.Toggle(window.title, wide)
    UI.Toggle(window.recipes, isCraft)
    UI.Toggle(window.queue, isCraft and Core.char.queueShown)
    UI.Toggle(window.plan, not settings and mode == "plan")
    UI.Toggle(window.specs, not settings and mode == "specs")
    UI.SyncStopOverlays()
    return wide
end

local function refreshHeader()
    local profession = Core.char.profession
    local isGather = Gather.IsPure(profession)
    local state
    if isGather then
        local gRank, gMax = Storage.OwnSkill(profession)
        state = gRank and { rank = gRank, max = gMax } or nil
    elseif not isFavourites() then
        state = TradeSkill.State(profession)
    end
    local settings = window.settings:IsShown()
    local mode = currentMode()
    local wide = arrange(settings)
    local name = isFavourites() and L["Favourites"] or (Locales.Name("professions", profession))
    window.title:SetText(name)
    window.skill:SetMinMaxValues(0, state and state.max or 1)
    window.skill:SetValue(state and state.rank or 0)
    local skill = state and L["Skill: %d / %d"]:format(state.rank, state.max)
        or isFavourites() and L["All professions"] or L["Skill unknown"]
    window.skill.text:SetText(wide and skill or name .. ".  " .. skill)
    window.standard.label:SetText(L["Standard window"])
    window.standard:SetUsable(TradeSkill.Current() ~= nil)
    window.options.label:SetText(L["Settings"])
    window.options:SetActive(settings)
    local count = #Queue.Entries()
    window.toggle.label:SetText(count > 0 and L["Queue: %d"]:format(count) or L["Queue"])
    window.toggle.hint = L["Show or hide the queue"]
    window.toggle:SetActive(mode == "craft" and Core.char.queueShown and not settings)
    local headerRightW = (not settings and mode == "craft") and G.detail or G.column
    UI.FitRow({ window.toggle, window.options, window.standard }, headerRightW - 22 - G.space)

    for _, m in ipairs(MODES) do
        local b = window.modes[m.key]
        b.label:SetText(L[m.label])
        b:SetActive(not settings and mode == m.key)
    end
    layout(wide, extra())

    local learned = TradeSkill.Learned()
    for line, button in pairs(window.professions) do
        local favourites = line == UI.FAVOURITES
        if Gather.IsPure(line) then
            local gRank, gMax = Storage.OwnSkill(line)
            local lbl = Locales.Name("professions", line)
            button.hint = gRank and ("%s (%d/%d)"):format(lbl, gRank, gMax) or lbl
            button:SetActive(line == profession and not settings)
            button:SetAlpha((gRank ~= nil or line == profession) and 1 or 0.4)
        else
            button.hint = favourites and L["Favourites"] or Locales.Name("professions", line)
            button:SetActive(line == profession and not settings)
            button:SetAlpha((favourites or learned[line] or line == profession) and 1 or 0.4)
            if button.cdDot then UI.Toggle(button.cdDot, not favourites and Cooldowns.HasReady(line)) end
        end
    end
end

local function applyLook()
    UI.Rescale(window, "position", scale())
    window:SetAlpha(Core.profile.opacity)
end

local function refresh()
    if not window or not window:IsShown() then return end
    refreshHeader()
    if window.settings:IsShown() then
        window.settings:Refresh()
    elseif currentMode() == "craft" then
        window.recipes:Refresh()
        if window.queue:IsShown() then window.queue:Refresh() end
    elseif currentMode() == "plan" then
        window.plan:Refresh()
    elseif currentMode() == "specs" then
        window.specs:Refresh(window.recipes:SpecFilter() or false)
    end
end

local function setMode(key)
    if (key == "craft" or key == "specs") and Gather.IsPure(Core.char.profession) then
        local back = lastCraftLine or next(TradeSkill.Learned()) or next(PF.Data.professions)
        Core.char.profession = back
        window.recipes:SetProfession(back)
    end
    Core.char.tab = key
    window.settings:Hide()
    refresh()
end

local function create()
    window = UI.Panel(UIParent, "ProfessionForgeWindow", true)
    window:SetWidth(WIDTH) -- the first place is the middle of the screen for all three columns
    window:SetHeight(HEIGHT)
    window:SetScale(scale())
    window:SetFrameStrata("HIGH")
    UI.Movable(window, "position", { "CENTER", "CENTER", 0, 0 })

    -- Left vertical profession rail: Favourites (star), 1 px gold divider, 11 crafting professions, 1 px divider,
    -- and 3 pure gathering professions — all 15 large 30x30 icons in one symmetrical column with zero scrollbar.
    local rail = UI.Panel(window)
    rail:SetWidth(RAIL_W)
    rail:SetPoint("TOPLEFT", EDGE, -CONTENT_TOP)
    rail:SetPoint("BOTTOMLEFT", EDGE, EDGE)
    window.rail = rail

    local lines = {}
    for line in pairs(PF.Data.professions) do table.insert(lines, line) end
    table.sort(lines)
    table.insert(lines, 1, UI.FAVOURITES)
    window.craftCount = #lines
    for _, gLine in ipairs(Gather.PURE_LINES) do table.insert(lines, gLine) end

    local function railDivider(y)
        local t = rail:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.85)
        t:SetWidth(RAIL_W - 16)
        t:SetHeight(1)
        t:SetPoint("TOPLEFT", rail, "TOPLEFT", 8, y)
        return t
    end
    local iconX = math.floor((RAIL_W - ICON) / 2)
    local iconLevel = (rail:GetFrameLevel() or 1) + 2
    window.professions, window.order = {}, lines
    local y = -RAIL_PAD
    for i, line in ipairs(lines) do
        local button = UI.IconButton(window, ICON, function()
            window.settings:Hide()
            UI.OpenProfession(line)
            if line ~= UI.FAVOURITES and not Gather.IsPure(line) then TradeSkill.Open(line) end
        end)
        button:SetFrameLevel(iconLevel)
        button:SetPoint("TOPLEFT", rail, "TOPLEFT", iconX, y)
        if line == UI.FAVOURITES then
            button.icon:SetTexture(UI.STAR)
            button.icon:SetVertexColor(unpack(C.star))
        elseif Gather.IsPure(line) then
            local gp = Gather.Prof(line)
            if gp then UI.SetIcon(button.icon, gp.icon) end
        else
            UI.SetIcon(button.icon, PF.Data.professions[line][2])
            local dot = button:CreateTexture(nil, "OVERLAY")
            dot:SetTexture("Interface\\Buttons\\WHITE8X8")
            dot:SetWidth(6)
            dot:SetHeight(6)
            dot:SetPoint("TOPRIGHT", -2, -2)
            dot:SetVertexColor(unpack(C.enough))
            dot:Hide()
            button.cdDot = dot
            button:HookScript("OnEnter", function()
                local cds = Cooldowns.List(line)
                for _, entry in ipairs(cds) do
                    local right = entry.ready and L["ready"] or SecondsToTime(entry.remaining)
                    local col = entry.ready and C.enough or C.vendor
                    GameTooltip:AddDoubleLine(cooldownLabel(entry), right, C.text[1], C.text[2], C.text[3], col[1], col[2], col[3])
                end
                if #cds > 0 then GameTooltip:Show() end
            end)
        end
        window.professions[line] = button
        if i == 1 then
            window.favDiv = railDivider(y - ICON - math.floor(RAIL_DIV_GAP / 2))
            y = y - ICON - RAIL_DIV_GAP
        elseif i == window.craftCount then
            window.profDiv = railDivider(y - ICON - math.floor(RAIL_DIV_GAP / 2))
            y = y - ICON - RAIL_DIV_GAP
        else
            y = y - ICON - RAIL_GAP
        end
    end

    -- Middle: name and skill.
    window.title = UI.Text(window, "GameFontNormalLarge", C.title, "CENTER")
    window.skill = UI.Bar(window, G.inner, 15)
    local function link()
        return Core.char.profession == TradeSkill.Current() and TradeSkill.Link() or nil
    end
    window.skill:EnableMouse(true)
    window.skill:SetScript("OnMouseUp", function()
        local text = link()
        if text and not ChatEdit_InsertLink(text) then ChatFrame_OpenChat(text) end
    end)
    window.skill:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if Gather.IsPure(Core.char.profession) then
            local gRank = Storage.OwnSkill(Core.char.profession)
            GameTooltip:SetText(gRank and Locales.Name("professions", Core.char.profession) or L["Profession not learned"])
        else
            local learned = TradeSkill.State(Core.char.profession)
            GameTooltip:SetText(link() and L["Click: a link to the profession in the chat"]
                or not learned and L["Profession not learned"]
                or TradeSkill.Linkable(Core.char.profession) and L["Open the profession to link it"]
                or L["The game has no links to this profession"])
        end
        GameTooltip:Show()
    end)
    window.skill:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Right utility buttons: Queue drawer toggle, Settings, Standard window, Close.
    local close = UI.Button(window, 22, function() window:Hide() end)
    close.label:SetText("X")
    window.close = close
    local wide = 100 -- set by UI.FitRow
    window.standard = UI.Button(window, wide, function()
        TradeSkill.ShowStandard()
        window:Hide()
    end)
    window.standard:SetPoint("RIGHT", close, "LEFT", -G.space, 0)
    window.options = UI.Button(window, wide, function()
        UI.Toggle(window.settings, not window.settings:IsShown())
        refresh()
    end)
    window.options:SetPoint("RIGHT", window.standard, "LEFT", -G.space, 0)
    window.toggle = UI.Button(window, wide, function()
        if Gather.IsPure(Core.char.profession) then
            local back = lastCraftLine or next(TradeSkill.Learned()) or next(PF.Data.professions)
            Core.char.profession = back
            window.recipes:SetProfession(back)
        end
        if window.settings:IsShown() or currentMode() ~= "craft" then
            Core.char.tab = "craft"
            Core.char.queueShown = true
        else
            Core.char.queueShown = not Core.char.queueShown
        end
        window.settings:Hide()
        refresh()
    end)
    window.toggle:SetPoint("RIGHT", window.options, "LEFT", -G.space, 0)
    window:SetScript("OnHide", function(self)
        drag = nil
        Core.StopFrame("windowSplitter")
        UI.SyncStopOverlays(true)
        if not self:IsShown() then TradeSkill.Close() end
    end)

    -- Unified top header baseline + three strictly equal Level-1 workspace tabs directly over column 1.
    local rule = window:CreateTexture(nil, "BORDER")
    rule:SetTexture("Interface\\Buttons\\WHITE8X8")
    rule:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.70)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", EDGE, -CONTENT_TOP + 4)
    rule:SetPoint("TOPRIGHT", -EDGE, -CONTENT_TOP + 4)

    window.modes = {}
    for _, m in ipairs(MODES) do
        local key = m.key
        window.modes[key] = UI.TabButton(window, G.column / #MODES, TAB_H, function() setMode(key) end)
    end

    -- Workspace 1: Craft (left recipe list + middle recipe card + slide-out Queue drawer on the right).
    window.recipes = UI.RecipesView(window)
    window.recipes:SetPoint("TOPLEFT", CONTENT_X, -CONTENT_TOP)
    window.recipes:SetPoint("BOTTOMLEFT", CONTENT_X, EDGE)
    window.recipes:SetWidth(G.column + G.gap + G.detail)
    local function openInCraft(recipe)
        Core.char.tab = "craft"
        window.settings:Hide()
        window.recipes:Follow(recipe)
        refresh()
    end
    window.queue = UI.QueuePanel(window, function(recipe) window.recipes:Follow(recipe) end)
    window.queue:SetPoint("TOPRIGHT", -EDGE, -CONTENT_TOP)
    window.queue:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
    window.queue:SetWidth(G.detail)

    -- Workspaces 2, 3, 4: full-width Levelling, Specializations and Settings.
    window.plan = UI.PlanPanel(window, openInCraft, function(line)
        UI.OpenProfession(line)
    end)
    window.specs = UI.SpecsPanel(window, openInCraft, function(specId)
        window.recipes:SetSpecFilter(specId)
        if window.recipes:SpecFilter() then
            Core.char.tab = "craft"
            window.settings:Hide()
        end
        refresh()
    end, function(line)
        UI.OpenProfession(line)
    end)
    window.settings = UI.SettingsView(window, function()
        applyLook()
        refresh()
    end)
    for _, panel in ipairs({ window.plan, window.specs, window.settings }) do
        panel:SetPoint("TOPLEFT", CONTENT_X, -CONTENT_TOP)
        panel:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
        panel:Hide()
    end

    -- The gap after the left column in Craft: drag it to make the list wider, right-click to reset.
    local splitter = CreateFrame("Frame", nil, window)
    splitter:SetWidth(G.gap)
    splitter:EnableMouse(true)
    local mark = splitter:CreateTexture(nil, "OVERLAY")
    mark:SetTexture("Interface\\Buttons\\WHITE8X8")
    mark:SetVertexColor(unpack(C.title))
    mark:SetWidth(2)
    mark:SetPoint("TOP")
    mark:SetPoint("BOTTOM")
    mark:SetAlpha(0)
    splitter:SetScript("OnEnter", function(self)
        mark:SetAlpha(0.6)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Drag: a wider list of recipes"])
        GameTooltip:AddLine(L["Right click: the first width"], 1, 1, 1)
        GameTooltip:Show()
    end)
    splitter:SetScript("OnLeave", function()
        mark:SetAlpha(0)
        GameTooltip:Hide()
    end)
    local function cursor() return GetCursorPosition() / window:GetEffectiveScale() end
    local function followCursor()
        if not drag then return end
        local nextExtra = math.max(0, math.min(MAX_EXTRA, math.floor(drag.extra + cursor() - drag.x + 0.5)))
        if nextExtra == Core.char.extra then return end
        Core.char.extra = nextExtra
        arrange(window.settings:IsShown(), true)
    end
    splitter:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        drag = { x = cursor(), extra = extra() }
        UI.SyncStopOverlays(true)
        Core.OnFrame("windowSplitter", followCursor)
    end)
    splitter:SetScript("OnMouseUp", function(_, button)
        Core.StopFrame("windowSplitter")
        if drag then
            followCursor()
            drag = nil
        elseif button == "RightButton" then
            Core.char.extra = 0
        end
        applyLook()
        refresh()
    end)
    window.splitter = splitter
    applyLook()
end

-- line: a skill line (crafting or gathering) or UI.FAVOURITES. recipe: optional, the recipe to select.
function UI.OpenProfession(line, recipe, showUnknown)
    if not window then create() end
    local isGather = Gather.IsPure(line)
    if isGather then
        if Core.char.profession and not Gather.IsPure(Core.char.profession) then
            lastCraftLine = Core.char.profession
        end
        Core.char.profession = line
        Core.char.tab = "plan"
    else
        lastCraftLine = line
        Core.char.profession = line
        if recipe then window.settings:Hide() end
        if showUnknown then Core.char.tab = "craft" end
    end
    window:Show()
    refreshHeader()
    if window.settings:IsShown() then
        window.settings:Refresh()
    elseif isGather then
        window.plan:Refresh()
    else
        window.recipes:SetProfession(line, recipe, showUnknown)
        if currentMode() == "craft" and window.queue:IsShown() then window.queue:Refresh() end
        if currentMode() == "plan" then window.plan:Refresh() end
        if currentMode() == "specs" then window.specs:Refresh(window.recipes:SpecFilter() or false) end
    end
end

local function toggle()
    if window and window:IsShown() then
        window:Hide()
    else
        UI.OpenProfession(Core.char.profession or next(TradeSkill.Learned()) or next(PF.Data.professions))
    end
end

-- The queue drawer follows the situation in Craft mode.
local filled, before
local function showQueue(shown)
    Core.char.queueShown = shown
    refresh()
end
Core.On("QUEUE_CHANGED", function()
    local now = #Queue.Entries() > 0
    if now == filled then return end
    filled = now
    if not Core.Option("autoQueue") or currentMode() ~= "craft" then return end
    if Shopping.Place() then before = now else showQueue(now) end
end)
Core.On("PLACE_CHANGED", function(place)
    if place and Core.Option("autoQueue") then
        if before == nil then before = Core.char.queueShown end
        showQueue(false)
    elseif not place and before ~= nil then
        showQueue(before)
        before = nil
    end
end)

Core.On("READY", function()
    Locales.SetLanguage(Core.profile.language)
    if Core.char.tab == "queue" then Core.char.tab = "craft" end
    filled = #Queue.Entries() > 0
    if Core.char.queueShown == nil or Core.Option("autoQueue") then Core.char.queueShown = filled end
end)
Core.On("PROFILE_CHANGED", function()
    Locales.SetLanguage(Core.profile.language)
    if window then applyLook() end
    refresh()
end)
Core.On("TRADE_OPENED", function(line)
    local shown = window and window:IsShown()
    local here = shown and (line == Core.char.profession
        or isFavourites() and PF.Engine.Recipes.Profession(window.recipes:Selected()) == line)
    if here then refresh() else UI.OpenProfession(line) end
end)
Core.On("TRADE_CLOSED", function() if window then window:Hide() end end)
for _, message in ipairs({ "TRADE_CHANGED", "BAGS_CHANGED", "CHARACTER_CHANGED", "QUEUE_CHANGED", "OPTION_CHANGED", "PLAN_CHANGED" }) do
    Core.On(message, function() refresh() end)
end
local function refreshSoon()
    if window and window:IsShown() then Core.Debounce("winRefresh", 0.05, refresh) end
end
for _, message in ipairs({ "STORAGE_CHANGED", "ITEM_CACHED", "SYNC_CHANGED", "COOLDOWNS_CHANGED" }) do
    Core.On(message, refreshSoon)
end
Core.On("COOLDOWNS_READY", function(list)
    local names = {}
    for _, entry in ipairs(list) do table.insert(names, cooldownLabel(entry)) end
    if #names > 0 then
        print("ProfessionForge: " .. L["Cooldown ready: %s"]:format(table.concat(names, ", ")))
    end
end)

local LANGUAGES = { en = "enUS", ru = "ruRU", auto = "auto" }
SLASH_PROFESSIONFORGE1 = "/pf"
SLASH_PROFESSIONFORGE2 = "/professionforge"
SlashCmdList["PROFESSIONFORGE"] = function(command)
    local lower = command:lower()
    local language, forget = LANGUAGES[lower], command:match("^forget%s+(%S+)")
    local syncCmd, syncArg = command:match("^sync%s+(%S+)%s*(.*)$")
    if language then
        Core.profile.language = language
        Locales.SetLanguage(language)
        refresh()
    elseif forget then
        local done = PF.Game.Storage.Forget(forget)
        print("ProfessionForge: " .. (done and L["%s is forgotten"] or L["%s is not known"]):format(forget))
    elseif lower == "sync" or (syncCmd and syncCmd:lower() == "list") then
        local accounts = PF.Game.Sync.Accounts()
        if #accounts == 0 then print("ProfessionForge: " .. L["No trusted characters"]) end
        for _, account in ipairs(accounts) do print("ProfessionForge: " .. UI.AccountText(account)) end
    elseif syncCmd and syncCmd:lower() == "add" and syncArg ~= "" then
        local ok, reason = PF.Game.Sync.AddPeer(syncArg)
        local msg = ok and L["%s added to sync"] or reason == "own" and L["%s is your own alt on this account"] or L["Cannot add %s to sync"]
        print("ProfessionForge: " .. msg:format(syncArg))
    elseif syncCmd and syncCmd:lower() == "remove" and syncArg ~= "" then
        local ok = PF.Game.Sync.RemovePeer(syncArg)
        print("ProfessionForge: " .. (ok and L["%s removed from sync"] or L["%s is not in sync list"]):format(syncArg))
    elseif syncCmd and syncCmd:lower() == "now" then
        local n = PF.Game.Sync.Now(true)
        print("ProfessionForge: " .. L["Sync requested (%d online)"]:format(n))
    elseif lower == "cd" or lower == "cooldowns" then
        Cooldowns.CheckNow()
        local cds = Cooldowns.List()
        if #cds == 0 then
            print("ProfessionForge: " .. L["No tracked craft cooldowns yet."])
        else
            local parts = {}
            for _, entry in ipairs(cds) do
                local state = entry.ready and L["ready"] or SecondsToTime(entry.remaining)
                table.insert(parts, cooldownLabel(entry) .. " (" .. state .. ")")
            end
            print("ProfessionForge: " .. L["Craft cooldowns: %s"]:format(table.concat(parts, ", ")))
        end
    elseif lower == "audit on" then
        PF.Game.Audit.SetActive(true)
        print("ProfessionForge: " .. L["Audit logging enabled"])
    elseif lower == "audit off" then
        PF.Game.Audit.SetActive(false)
        print("ProfessionForge: " .. L["Audit logging disabled"])
    elseif lower == "audit clear" then
        PF.Game.Audit.Clear()
        print("ProfessionForge: " .. L["Audit log cleared"])
    elseif lower == "audit" then
        PF.Game.Audit.ScanNow()
        local s = PF.Game.Audit.Summary()
        print("ProfessionForge: " .. L["Audit: recipes %d (%d diffs), trainers %d (%d with ranks), goods %d (%d diffs); skill-ups %d/%d (+%d)"]:format(
            s.recipesChecked, s.recipes, s.trainersChecked, s.trainers, s.merchantsChecked, s.merchants,
            s.gains, s.attempts, s.points))
    else
        toggle()
    end
end
