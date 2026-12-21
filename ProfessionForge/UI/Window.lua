local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local TradeSkill, Queue, Shopping = PF.Game.TradeSkill, PF.Game.Queue, PF.Game.Shopping

local EDGE, HEADER, HEIGHT, ICON = 12, 56, 620, 26
local WIDTH = 3 * G.column + 2 * G.gap + 2 * EDGE -- three equal columns
local NARROW = WIDTH - G.column - G.gap          -- without the queue
local MAX_EXTRA = 320                            -- how much wider the left column can be dragged
local DRAG_STEP = 0.02                           -- seconds between two looks at the cursor while the gap is dragged
local window, drag

local function extra() return Core.char.extra or 0 end
local function base(wide) return wide and WIDTH or NARROW end

-- Everything that depends on the width of the left column. more: pixels it is wider than the others.
local function layout(wide, more)
    local step = (G.column + more - ICON) / (#window.order - 1)
    for i, line in ipairs(window.order) do window.professions[line]:SetPoint("TOPLEFT", EDGE + (i - 1) * step, -17) end
    local middle = EDGE + G.column + more + G.gap + G.column / 2
    window.title:ClearAllPoints()
    window.title:SetPoint("TOP", window, "TOPLEFT", middle, -13)
    window.skill:ClearAllPoints()
    if wide then window.skill:SetPoint("TOP", window, "TOPLEFT", middle, -34) else window.skill:SetPoint("TOPRIGHT", -EDGE, -35) end
    window.recipes:SetWidth(2 * G.column + G.gap + more)
    window.recipes:SetExtra(more)
    window.splitter:SetPoint("TOPLEFT", EDGE + G.column + more, -HEADER)
    window.splitter:SetPoint("BOTTOMLEFT", EDGE + G.column + more, EDGE)
end

local function isFavourites() return Core.char.profession == UI.FAVOURITES end

-- Three columns, or two without the queue. The settings always take three.
-- With two, the buttons stand above the skill bar, and the bar also shows the name of the profession.
local function arrange(settings)
    local wide = settings or Core.char.queueShown
    window:SetWidth(base(wide) + extra())
    window.close:ClearAllPoints()
    window.close:SetPoint("TOPRIGHT", -EDGE, wide and -19 or -8)
    window.skill:SetWidth(wide and G.inner or G.column)
    layout(wide, extra())
    UI.Toggle(window.splitter, not settings)
    UI.Toggle(window.title, wide)
    UI.Toggle(window.recipes, not settings)
    UI.Toggle(window.queue, not settings and Core.char.queueShown and Core.char.tab == "queue")
    UI.Toggle(window.plan, not settings and Core.char.queueShown and Core.char.tab == "plan")
    UI.Toggle(window.specs, not settings and Core.char.queueShown and Core.char.tab == "specs")
    return wide
end

local function refreshHeader()
    local profession = Core.char.profession
    local state = not isFavourites() and TradeSkill.State(profession)
    local settings = window.settings:IsShown()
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
    window.toggle.hint = L["Show or hide the queue and the levelling plan"]
    window.toggle:SetActive(Core.char.queueShown and not settings)
    UI.FitRow({ window.toggle, window.options, window.standard }, G.column - 22 - G.space)

    local learned = TradeSkill.Learned()
    for line, button in pairs(window.professions) do
        local favourites = line == UI.FAVOURITES
        button.hint = favourites and L["Favourites"] or Locales.Name("professions", line)
        button:SetActive(line == profession and not settings)
        button:SetAlpha((favourites or learned[line] or line == profession) and 1 or 0.4)
    end
end

local function scale() return math.min(Core.profile.scale, UIParent:GetWidth() * 0.98 / (WIDTH + extra())) end -- never wider than the screen
local function applyLook()
    UI.Rescale(window, "position", scale())
    window:SetAlpha(Core.profile.opacity)
end

local function refresh()
    if not window or not window:IsShown() then return end
    refreshHeader()
    if window.settings:IsShown() then
        window.settings:Refresh()
    else
        window.recipes:Refresh()
        if window.queue:IsShown() then window.queue:Refresh() end
        if window.plan:IsShown() then window.plan:Refresh() end
        if window.specs:IsShown() then window.specs:Refresh(window.recipes:SpecFilter() or false) end
    end
end

local function create()
    window = UI.Panel(UIParent, "ProfessionForgeWindow", true)
    window:SetWidth(WIDTH) -- the first place is the middle of the screen for all three columns
    window:SetHeight(HEIGHT)
    window:SetScale(scale())
    window:SetFrameStrata("HIGH")
    UI.Movable(window, "position", { "CENTER", "CENTER", 0, 0 })

    -- Left: favourites and professions, exactly as wide as the first column.
    local lines = {}
    for line in pairs(PF.Data.professions) do table.insert(lines, line) end
    table.sort(lines)
    table.insert(lines, 1, UI.FAVOURITES)
    window.professions, window.order = {}, lines
    for _, line in ipairs(lines) do
        local button = UI.IconButton(window, ICON, function()
            window.settings:Hide()
            UI.OpenProfession(line)
            if line ~= UI.FAVOURITES then TradeSkill.Open(line) end
        end)
        if line == UI.FAVOURITES then
            button.icon:SetTexture(UI.STAR)
            button.icon:SetVertexColor(unpack(C.star))
        else
            UI.SetIcon(button.icon, PF.Data.professions[line][2])
        end
        window.professions[line] = button
    end

    -- Middle: name and skill.
    window.title = UI.Text(window, "GameFontNormalLarge", C.title, "CENTER")
    window.skill = UI.Bar(window, G.inner, 14)
    -- A click puts a link to the profession into the chat, as the button of the standard window does. The client
    -- links only the profession open in it, so another one shown here (or one not learned) gets no link.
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
        local learned = TradeSkill.State(Core.char.profession)
        GameTooltip:SetText(link() and L["Click: a link to the profession in the chat"]
            or learned and L["Open the profession to link it"] or L["Profession not learned"])
        GameTooltip:Show()
    end)
    window.skill:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Right: three equal buttons and the cross.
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
        Core.char.queueShown = window.settings:IsShown() or not Core.char.queueShown
        window.settings:Hide()
        refresh()
    end)
    window.toggle:SetPoint("RIGHT", window.options, "LEFT", -G.space, 0)
    window:SetScript("OnHide", function(self)
        drag = nil
        -- Also runs when the whole interface is hidden; the window is still "shown" then.
        if not self:IsShown() then TradeSkill.Close() end
    end)

    window.recipes = UI.RecipesView(window)
    window.recipes:SetPoint("TOPLEFT", EDGE, -HEADER)
    window.recipes:SetPoint("BOTTOMLEFT", EDGE, EDGE)
    window.recipes:SetWidth(2 * G.column + G.gap)
    local function follow(recipe) window.recipes:Follow(recipe) end
    local function tab(key)
        Core.char.tab = key
        refresh()
    end
    window.queue = UI.QueuePanel(window, follow, tab)
    window.plan = UI.PlanPanel(window, follow, tab)
    window.specs = UI.SpecsPanel(window, follow, tab, function(specId)
        window.recipes:SetSpecFilter(specId)
        refresh()
    end, function(line)
        UI.OpenProfession(line)
    end)
    for _, panel in ipairs({ window.queue, window.plan, window.specs }) do
        panel:SetPoint("TOPRIGHT", -EDGE, -HEADER)
        panel:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
        panel:SetWidth(G.column)
    end
    window.settings = UI.SettingsView(window, function()
        applyLook()
        refresh()
    end)
    window.settings:SetPoint("TOPLEFT", EDGE, -HEADER)
    window.settings:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
    window.settings:Hide()

    -- The gap after the left column: drag it to make the list wider, right-click for the first width.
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
    -- The width follows the cursor from where the drag began. The client's own sizing (StartSizing) is not used:
    -- with a scaled window it jumped to another width at the second drag.
    local function cursor() return GetCursorPosition() / window:GetEffectiveScale() end
    local function followCursor()
        if not drag then return end
        Core.char.extra = math.max(0, math.min(MAX_EXTRA, math.floor(drag.extra + cursor() - drag.x + 0.5)))
        arrange(window.settings:IsShown())
        Core.After(DRAG_STEP, followCursor)
    end
    splitter:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        drag = { x = cursor(), extra = extra() }
        followCursor()
    end)
    splitter:SetScript("OnMouseUp", function(_, button)
        if drag then
            followCursor() -- the last position counts
            drag = nil
        elseif button == "RightButton" then
            Core.char.extra = 0
        end
        applyLook() -- the screen may need a smaller scale now; the top left corner stays
        refresh()
    end)
    window.splitter = splitter
    applyLook()
end

-- line: a skill line or UI.FAVOURITES. recipe: optional, the recipe to select.
function UI.OpenProfession(line, recipe)
    if not window then create() end
    Core.char.profession = line
    window:Show()
    refreshHeader()
    if window.settings:IsShown() then
        window.settings:Refresh()
    else
        window.recipes:SetProfession(line, recipe)
        if window.queue:IsShown() then window.queue:Refresh() end
        if window.plan:IsShown() then window.plan:Refresh() end
        if window.specs:IsShown() then window.specs:Refresh(window.recipes:SpecFilter() or false) end
    end
end

local function toggle()
    if window and window:IsShown() then
        window:Hide()
    else
        UI.OpenProfession(Core.char.profession or next(TradeSkill.Learned()) or next(PF.Data.professions))
    end
end

-- The queue panel follows the situation: it opens when the queue gets its first recipe and closes with the last one.
-- At a merchant, the bank, the auction house and the mail it makes room, then everything is as it was before.
local filled, before
local function showQueue(shown)
    Core.char.queueShown = shown
    refresh()
end
Core.On("QUEUE_CHANGED", function()
    local now = #Queue.Entries() > 0
    if now == filled then return end
    filled = now
    if not Core.Option("autoQueue") or Core.char.tab ~= "queue" then return end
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
    -- The favourites stay on screen when the profession was opened for the recipe chosen there.
    local here = shown and (line == Core.char.profession
        or isFavourites() and PF.Engine.Recipes.Profession(window.recipes:Selected()) == line)
    if here then refresh() else UI.OpenProfession(line) end
end)
Core.On("TRADE_CLOSED", function() if window then window:Hide() end end)
for _, message in ipairs({ "TRADE_CHANGED", "BAGS_CHANGED", "STORAGE_CHANGED", "CHARACTER_CHANGED", "QUEUE_CHANGED", "OPTION_CHANGED", "PLAN_CHANGED", "ITEM_CACHED" }) do
    Core.On(message, function() refresh() end)
end

local LANGUAGES = { en = "enUS", ru = "ruRU", auto = "auto" }
SLASH_PROFESSIONFORGE1 = "/pf"
SLASH_PROFESSIONFORGE2 = "/professionforge"
SlashCmdList["PROFESSIONFORGE"] = function(command)
    local lower = command:lower()
    local language, forget = LANGUAGES[lower], command:match("^forget%s+(%S+)")
    if language then
        Core.profile.language = language
        Locales.SetLanguage(language)
        refresh()
    elseif forget then
        local done = PF.Game.Storage.Forget(forget)
        print("ProfessionForge: " .. (done and L["%s is forgotten"] or L["%s is not known"]):format(forget))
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
