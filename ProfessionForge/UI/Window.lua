local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C, G = UI.colors, UI.grid
local TradeSkill = PF.Game.TradeSkill

local EDGE, HEADER, HEIGHT, ICON = 12, 56, 620, 26
local WIDTH = 3 * G.column + 2 * G.gap + 2 * EDGE -- three equal columns
local window

local function isFavourites() return Core.char.profession == UI.FAVOURITES end

local function refreshHeader()
    local profession = Core.char.profession
    local state = not isFavourites() and TradeSkill.State(profession)
    local settings = window.settings:IsShown()
    window.title:SetText(isFavourites() and L["Favourites"] or (Locales.Name("professions", profession)))
    window.skill:SetMinMaxValues(0, state and state.max or 1)
    window.skill:SetValue(state and state.rank or 0)
    window.skill.text:SetText(state and L["Skill: %d / %d"]:format(state.rank, state.max)
        or isFavourites() and L["All professions"] or L["Skill unknown"])
    window.standard.label:SetText(L["Standard window"])
    window.standard:SetUsable(TradeSkill.Current() ~= nil)
    window.options.label:SetText(L["Settings"])
    window.options:SetActive(settings)
    UI.Toggle(window.recipes, not settings)
    UI.Toggle(window.queue, not settings)

    local learned = TradeSkill.Learned()
    for line, button in pairs(window.professions) do
        local favourites = line == UI.FAVOURITES
        button.hint = favourites and L["Favourites"] or Locales.Name("professions", line)
        button:SetActive(line == profession and not settings)
        button:SetAlpha((favourites or learned[line] or line == profession) and 1 or 0.4)
    end
end

local function applyLook()
    window:SetScale(math.min(Core.profile.scale, UIParent:GetWidth() * 0.98 / WIDTH)) -- never wider than the screen
    window:SetAlpha(Core.profile.opacity)
end

local function refresh()
    if not window or not window:IsShown() then return end
    refreshHeader()
    if window.settings:IsShown() then
        window.settings:Refresh()
    else
        window.recipes:Refresh()
        window.queue:Refresh()
    end
end

local function create()
    window = UI.Panel(UIParent, "ProfessionForgeWindow", true)
    window:SetWidth(WIDTH)
    window:SetHeight(HEIGHT)
    window:SetFrameStrata("HIGH")
    UI.Movable(window, "position", { "CENTER", "CENTER", 0, 0 })

    -- Left: favourites and professions, exactly as wide as the first column.
    local lines = {}
    for line in pairs(PF.Data.professions) do table.insert(lines, line) end
    table.sort(lines)
    table.insert(lines, 1, UI.FAVOURITES)
    window.professions = {}
    local step = (G.column - ICON) / (#lines - 1)
    for i, line in ipairs(lines) do
        local button = UI.IconButton(window, ICON, function()
            window.settings:Hide()
            UI.OpenProfession(line)
            if line ~= UI.FAVOURITES then TradeSkill.Open(line) end
        end)
        button:SetPoint("TOPLEFT", EDGE + (i - 1) * step, -17)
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
    window.title:SetPoint("TOP", 0, -13)
    window.skill = UI.Bar(window, G.inner, 14)
    window.skill:SetPoint("TOP", 0, -34)

    -- Right: two equal buttons and the cross.
    local close = UI.Button(window, 22, function() window:Hide() end)
    close.label:SetText("X")
    close:SetPoint("TOPRIGHT", -EDGE, -19)
    local wide = (G.column - 22 - 2 * G.space) / 2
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
    window:SetScript("OnHide", function(self)
        -- Also runs when the whole interface is hidden; the window is still "shown" then.
        if not self:IsShown() then TradeSkill.Close() end
    end)

    window.recipes = UI.RecipesView(window)
    window.recipes:SetPoint("TOPLEFT", EDGE, -HEADER)
    window.recipes:SetPoint("BOTTOMRIGHT", -EDGE - G.column - G.gap, EDGE)
    window.queue = UI.QueuePanel(window, function(recipe) window.recipes:Follow(recipe) end)
    window.queue:SetPoint("TOPRIGHT", -EDGE, -HEADER)
    window.queue:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
    window.queue:SetWidth(G.column)
    window.settings = UI.SettingsView(window, function()
        applyLook()
        refresh()
    end)
    window.settings:SetPoint("TOPLEFT", EDGE, -HEADER)
    window.settings:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
    window.settings:Hide()
    applyLook()
end

-- line: a skill line or UI.FAVOURITES. recipe: optional, the recipe to select.
function UI.OpenProfession(line, recipe)
    if not window then create() end
    Core.char.profession = line
    window:Show()
    refreshHeader()
    window.recipes:SetProfession(line, recipe)
    window.queue:Refresh()
end

local function toggle()
    if window and window:IsShown() then
        window:Hide()
    else
        UI.OpenProfession(Core.char.profession or next(TradeSkill.Learned()) or next(PF.Data.professions))
    end
end

Core.On("READY", function() Locales.SetLanguage(Core.profile.language) end)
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
for _, message in ipairs({ "TRADE_CHANGED", "BAGS_CHANGED", "STORAGE_CHANGED", "CHARACTER_CHANGED", "QUEUE_CHANGED", "OPTION_CHANGED" }) do
    Core.On(message, function() refresh() end)
end

local LANGUAGES = { en = "enUS", ru = "ruRU", auto = "auto" }
SLASH_PROFESSIONFORGE1 = "/pf"
SLASH_PROFESSIONFORGE2 = "/professionforge"
SlashCmdList["PROFESSIONFORGE"] = function(command)
    local language, forget = LANGUAGES[command:lower()], command:match("^forget%s+(%S+)")
    if language then
        Core.profile.language = language
        Locales.SetLanguage(language)
        refresh()
    elseif forget then
        local done = PF.Game.Storage.Forget(forget)
        print("ProfessionForge: " .. (done and L["%s is forgotten"] or L["%s is not known"]):format(forget))
    else
        toggle()
    end
end
