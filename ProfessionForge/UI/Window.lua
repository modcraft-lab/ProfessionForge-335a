local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors

local WIDTH, HEIGHT, QUEUE = 1070, 620, 250
local window

local function refreshHeader()
    local profession = Core.char.profession
    local state = PF.Game.TradeSkill.State(profession)
    window.title:SetText((Locales.Name("professions", profession)))
    window.rank:SetText(state and L["Skill: %d / %d"]:format(state.rank, state.max) or "")
    window.standard.label:SetText(L["Standard window"])
    UI.Toggle(window.standard, PF.Game.TradeSkill.Current() ~= nil)
    local learned = PF.Game.TradeSkill.Learned()
    for line, button in pairs(window.professions) do
        button.hint = Locales.Name("professions", line)
        button:SetActive(line == profession)
        button:SetAlpha((learned[line] or line == profession) and 1 or 0.4)
    end
end

local function create()
    window = UI.Panel(UIParent, "ProfessionForgeWindow", true)
    window:SetWidth(WIDTH)
    window:SetHeight(HEIGHT)
    window:SetScale(math.min(Core.account.scale, UIParent:GetWidth() * 0.98 / WIDTH)) -- fits narrow screens too
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        Core.char.position = { point, relative, x, y }
    end)
    local p = Core.char.position or { "CENTER", "CENTER", 0, 0 }
    window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    table.insert(UISpecialFrames, "ProfessionForgeWindow") -- closes on Escape

    window.professions = {}
    local lines = {}
    for line in pairs(PF.Data.professions) do table.insert(lines, line) end
    table.sort(lines)
    for i, line in ipairs(lines) do
        local b = UI.IconButton(window, 32, function()
            UI.OpenProfession(line)
            PF.Game.TradeSkill.Open(line)
        end)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 36, -14)
        UI.SetIcon(b.icon, PF.Data.professions[line][2])
        window.professions[line] = b
    end
    window.title = UI.Text(window, "GameFontNormalLarge", C.title)
    window.title:SetPoint("TOPLEFT", 14 + #lines * 36 + 12, -16)
    window.rank = UI.Text(window)
    window.rank:SetPoint("TOPLEFT", window.title, "BOTTOMLEFT", 0, -4)
    local close = UI.Button(window, 24, function() window:Hide() end)
    close.label:SetText("X")
    close:SetPoint("TOPRIGHT", -12, -12)
    window.standard = UI.Button(window, 130, function()
        PF.Game.TradeSkill.ShowStandard()
        window:Hide()
    end)
    window.standard:SetPoint("RIGHT", close, "LEFT", -8, 0)
    window:SetScript("OnHide", function(self)
        -- Also runs when the whole interface is hidden; the window is still "shown" then.
        if not self:IsShown() then PF.Game.TradeSkill.Close() end
    end)

    window.recipes = UI.RecipesView(window)
    window.recipes:SetPoint("TOPLEFT", 12, -56)
    window.recipes:SetPoint("BOTTOMRIGHT", -12 - QUEUE - 8, 12)
    window.queue = UI.QueuePanel(window, function(recipe) window.recipes:Follow(recipe) end)
    window.queue:SetPoint("TOPRIGHT", -12, -56)
    window.queue:SetPoint("BOTTOMRIGHT", -12, 12)
    window.queue:SetWidth(QUEUE)
end

-- recipe: optional, the recipe to select.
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
        UI.OpenProfession(Core.char.profession or next(PF.Game.TradeSkill.Learned()) or next(PF.Data.professions))
    end
end

local function refresh(languageChanged)
    if window and window:IsShown() then
        refreshHeader()
        window.recipes:Refresh(languageChanged)
        window.queue:Refresh()
    end
end

Core.On("READY", function() Locales.SetLanguage(Core.account.language) end)
Core.On("TRADE_OPENED", function(line)
    if not window or not window:IsShown() or line ~= Core.char.profession then UI.OpenProfession(line) else refresh() end
end)
Core.On("TRADE_CLOSED", function() if window then window:Hide() end end)
Core.On("TRADE_CHANGED", function() refresh() end)
Core.On("BAGS_CHANGED", function() refresh() end)
Core.On("QUEUE_CHANGED", function() if window and window:IsShown() then window.recipes:Refresh() end end)

local LANGUAGES = { en = "enUS", ru = "ruRU", auto = "auto" }
SLASH_PROFESSIONFORGE1 = "/pf"
SLASH_PROFESSIONFORGE2 = "/professionforge"
SlashCmdList["PROFESSIONFORGE"] = function(command)
    local language = LANGUAGES[command:lower()]
    if language then
        Core.account.language = language
        Locales.SetLanguage(language)
        refresh(true)
    else
        toggle()
    end
end
