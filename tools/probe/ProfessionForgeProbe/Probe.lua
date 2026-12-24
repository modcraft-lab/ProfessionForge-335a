-- Temporary test addon for stage M0 (docs/ROADMAP.md). It answers six questions about the 3.3.5a client
-- and writes everything to ProfessionForgeProbeDB. By itself it crafts only the two recipes chosen in its window, one piece each.

local ADDON = ...
local MAX_LOG = 3000
local PROFESSIONS = { 2259, 2018, 7411, 4036, 45357, 25229, 2108, 3908, 2656, 2550, 3273 }

local db, window
local craftable, pick = {}, { A = 0, B = 0 }
local auto          -- running automatic test: { stage, deadline }
local attempt       -- finished craft whose skill gain is not known yet
local colorOf = {}  -- recipe name -> { color, rank } captured when the cast starts

local function Log(what, ...)
    if #db.log >= MAX_LOG then return end
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    db.log[#db.log + 1] = string.format("%.3f %s %s", GetTime(), what, table.concat(parts, " | "))
end

local function Say(text)
    Log("SAY", text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffc0a868PF Probe:|r " .. text)
    if window then window.status:SetText(text) end
end

-- One timer frame, hidden when there is nothing to wait for.
local timer, queue = CreateFrame("Frame"), {}
timer:Hide()
timer:SetScript("OnUpdate", function(self)
    local now = GetTime()
    for i = #queue, 1, -1 do
        if queue[i].at <= now then table.remove(queue, i).run() end
    end
    if #queue == 0 then self:Hide() end
end)
local function After(seconds, run)
    queue[#queue + 1] = { at = GetTime() + seconds, run = run }
    timer:Show()
end

local function IsOwnTradeSkill()
    local line = GetTradeSkillLine()
    return line and line ~= "UNKNOWN" and not IsTradeSkillLinked()
end

-- Question 3: are the recipe links there before the item data arrives?
local function Survey(label)
    if not IsOwnTradeSkill() then return end
    local started = debugprofilestop()
    local recipes, noRecipe, noItem, noReagent = 0, 0, 0, 0
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            recipes = recipes + 1
            if not GetTradeSkillRecipeLink(i) then noRecipe = noRecipe + 1 end
        end
    end
    local linksMs = debugprofilestop() - started
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            if not GetTradeSkillItemLink(i) then noItem = noItem + 1 end
            for r = 1, GetTradeSkillNumReagents(i) do
                if not GetTradeSkillReagentItemLink(i, r) then noReagent = noReagent + 1 end
            end
        end
    end
    db.surveys[#db.surveys + 1] = { when = date("%Y-%m-%d %H:%M:%S"), label = label, line = GetTradeSkillLine(), recipes = recipes,
        noRecipeLink = noRecipe, noItemLink = noItem, noReagentLink = noReagent, linksMs = linksMs }
end

local function RefreshCraftable()
    wipe(craftable)
    if IsOwnTradeSkill() then
        for i = 1, GetNumTradeSkills() do
            local name, kind, available = GetTradeSkillInfo(i)
            if name and kind ~= "header" and available and available > 0 and not GetTradeSkillCooldown(i) then
                craftable[#craftable + 1] = { name = name, link = GetTradeSkillRecipeLink(i), available = available }
            end
        end
    end
    for key, label in pairs(window.pick) do
        if pick[key] > #craftable then pick[key] = 0 end
        local x = craftable[pick[key]]
        label:SetText(key .. ": " .. (x and string.format("%s (%d)", x.name, x.available) or "не выбрано"))
    end
end

-- The list index moves, so it is looked up by recipe link right before the call.
local function Craft(x, how)
    for i = 1, GetNumTradeSkills() do
        if GetTradeSkillRecipeLink(i) == x.link then
            Log("DoTradeSkill", how, x.name, i)
            DoTradeSkill(i, 1)
            return true
        end
    end
    Say("Рецепт не найден: " .. x.name)
end

-- Question 1: recipe A starts from a click, recipe B from the timer.
local function StartAuto()
    local a, b = craftable[pick.A], craftable[pick.B]
    if not a or not b or a.link == b.link then Say("Выберите два разных рецепта, A и B."); return end
    auto = { a = a, b = b, stage = "A" }
    db.autoQueue = { result = "A started", a = a.name, b = b.name }
    Say("Создаю A: " .. a.name)
    Craft(a, "click")
end

local function FinishAuto(result, text)
    if not auto then return end
    db.autoQueue.result = result
    Log("AUTO", result)
    auto = nil
    Say(text)
end

local function ContinueAuto()
    After(1, function()
        if not auto or auto.stage ~= "A" then return end
        auto.stage = "B"
        Say("Запускаю B без клика: " .. auto.b.name)
        Craft(auto.b, "timer")
        After(3, function() FinishAuto("B did not start", "Тест 1: без клика второй рецепт НЕ запустился. Нажмите «B кликом».") end)
    end)
end

-- Question 5: how often a craft of each color gives a skill point.
local function SettleAttempt(only)
    if not attempt or (only and only ~= attempt) then return end
    local line, rank = GetTradeSkillLine()
    if line == attempt.line and attempt.color then
        local s = db.skillUps[attempt.color] or { tries = 0, gains = 0 }
        s.tries = s.tries + 1
        if rank > attempt.rank then s.gains = s.gains + 1 end
        db.skillUps[attempt.color] = s
    end
    attempt = nil
end

local function OnCast(event, unit, name)
    if unit ~= "player" or not IsOwnTradeSkill() then return end
    if event == "UNIT_SPELLCAST_START" then
        SettleAttempt()
        wipe(colorOf)
        local line, rank, maxRank = GetTradeSkillLine()
        for i = 1, GetNumTradeSkills() do
            local recipe, color = GetTradeSkillInfo(i)
            -- At the skill cap no craft can give a point.
            if recipe == name and color ~= "header" and rank < maxRank then colorOf[name] = { color = color, rank = rank, line = line } end
        end
        if auto and auto.stage == "B" and name == auto.b.name then
            FinishAuto("B started without a click", "Тест 1: второй рецепт запустился БЕЗ клика.")
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        attempt = colorOf[name]
        if attempt then
            local this = attempt
            After(1.2, function() SettleAttempt(this) end)
        end
        if auto and auto.stage == "A" and name == auto.a.name then ContinueAuto() end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and auto and auto.stage == "A" then
        FinishAuto("A interrupted", "Тест 1 прерван. Запустите его ещё раз.")
    end
end

local EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_CLOSE", "UPDATE_TRADESKILL_RECAST",
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED", "BAG_UPDATE", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL",
    "UI_ERROR_MESSAGE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }

local function MakeButton(text, x, y, width, onClick, template)
    local b = CreateFrame("Button", nil, window, template or "UIPanelButtonTemplate")
    b:SetWidth(width); b:SetHeight(24)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- Question 2: opening another profession from a plain button, from a timer, and from a secure button.
local function MakeProfessionButtons(y)
    local known = {}
    for _, id in ipairs(PROFESSIONS) do
        local name = GetSpellInfo(id)
        if name and GetSpellInfo(name) then known[#known + 1] = name end -- lookup by name finds only learned spells
    end
    db.professions = known
    for i, name in ipairs(known) do
        local rowY = y - (i - 1) * 26
        MakeButton(name, 16, rowY, 150, function() Log("OPEN", "plain click", name); CastSpellByName(name) end)
        MakeButton("с таймера", 170, rowY, 90, function()
            After(1, function() Log("OPEN", "timer", name); CastSpellByName(name) end)
        end)
        local secure = MakeButton("защищённая", 264, rowY, 110, nil, "SecureActionButtonTemplate,UIPanelButtonTemplate")
        secure:SetAttribute("type", "spell")
        secure:SetAttribute("spell", name)
        secure:HookScript("OnClick", function() Log("OPEN", "secure click", name) end)
    end
    return #known * 26
end

local function MakePicker(key, y)
    window.pick[key] = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    window.pick[key]:SetPoint("TOPLEFT", 50, y - 5)
    local function step(d)
        return function()
            if #craftable > 0 then pick[key] = (pick[key] - 1 + d) % #craftable + 1 end
            RefreshCraftable()
        end
    end
    MakeButton("<", 16, y, 28, step(-1))
    MakeButton(">", 346, y, 28, step(1))
end

local function CreateWindow()
    window = CreateFrame("Frame", "ProfessionForgeProbeWindow", UIParent)
    window:SetWidth(390)
    window:SetPoint("CENTER", 320, 0)
    window:SetFrameStrata("DIALOG")
    window:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    window:SetBackdropColor(0.03, 0.03, 0.03, 0.96)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window.pick = {}

    local function label(text, y)
        local fs = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", 16, y)
        fs:SetWidth(358); fs:SetJustifyH("LEFT")
        fs:SetText(text)
        return fs
    end
    label("ProfessionForge Probe", -14)
    MakeButton("X", 350, -10, 24, function() window:Hide() end)
    label("1. Два рецепта (будет создано по 1 шт.)", -44)
    MakePicker("A", -62)
    MakePicker("B", -90)
    MakeButton("Тест очереди", 16, -120, 176, StartAuto)
    MakeButton("B кликом", 198, -120, 176, function()
        local b = craftable[pick.B]
        if b then db.clickB = b.name; Craft(b, "second click") end
    end)
    label("2. Открыть профессию тремя способами", -156)
    local used = MakeProfessionButtons(-174)
    window.status = label("Откройте профессию и выберите два рецепта.", -184 - used)
    window:SetHeight(232 + used)
    RefreshCraftable()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        ProfessionForgeProbeDB = ProfessionForgeProbeDB or {}
        db = ProfessionForgeProbeDB
        db.log, db.surveys, db.skillUps = db.log or {}, db.surveys or {}, db.skillUps or {}
        db.build, db.locale = select(2, GetBuildInfo()), GetLocale()
        for _, e in ipairs(EVENTS) do frame:RegisterEvent(e) end
        return
    end
    if event:find("^UNIT_") and ... ~= "player" then return end
    Log(event, ...)
    if event == "TRADE_SKILL_SHOW" then
        Survey("opened")
        After(3, function() Survey("3 seconds later") end)
    elseif event:find("^UNIT_SPELLCAST") then
        OnCast(event, ...)
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if auto and auto.stage == "B" and (...) == ADDON then
            FinishAuto(event, "Тест 1: игра запретила запуск без клика. Нажмите «B кликом».")
        end
    end
    if window and window:IsShown() and (event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE") then RefreshCraftable() end
end)

-- Question 6: what makes the client forget a series after a few crafts. From DoTradeSkill until the crafting ends it
-- records every event of the player with the number of repeats left, the player's own lines of the combat log (it also
-- shows triggered spells that have no cast event) and who calls the functions that could cancel the series.
local MAX_SERIES, MAX_LINES, QUIET = 12, 1500, 6
local SUSPECTS = { "StopTradeSkillRepeat", "CloseTradeSkill", "SelectTradeSkill", "SetTradeSkillInvSlotFilter",
    "SetTradeSkillSubClassFilter", "SetTradeSkillItemNameFilter", "SetTradeSkillItemLevelFilter", "TradeSkillOnlyShowMakeable",
    "TradeSkillOnlyShowSkillUps", "ExpandTradeSkillSubClass", "CollapseTradeSkillSubClass", "CastSpell", "CastSpellByName",
    "UseAction", "UseInventoryItem", "UseContainerItem", "PickupContainerItem", "EquipItemByName", "SpellStopCasting",
    "SpellStopTargeting", "CancelUnitBuff", "CastShapeshiftForm", "RunMacro", "RunMacroText",
    "UseItemByName", "ExpandSkillHeader", "CollapseSkillHeader" }
local NOISE = { COMBAT_LOG_EVENT = true, CURSOR_UPDATE = true, WORLD_MAP_UPDATE = true, UPDATE_MOUSEOVER_UNIT = true,
    MODIFIER_STATE_CHANGED = true, UPDATE_WORLD_STATES = true, FRIENDLIST_UPDATE = true, GUILD_ROSTER_UPDATE = true }

local series, startedAt, lastSign
local recorder = CreateFrame("Frame")
recorder:Hide()

local function Note(what, ...)
    if not series or #series.lines >= MAX_LINES then return end
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    series.lines[#series.lines + 1] = string.format("%.3f [%s] %s %s", GetTime() - startedAt,
        tostring(GetTradeskillRepeatCount()), what, table.concat(parts, " | "))
end

local function StopRecording()
    recorder:UnregisterAllEvents()
    recorder:Hide()
    series = nil
end

recorder:SetScript("OnUpdate", function()
    if GetTime() - lastSign > QUIET then
        Note("END")
        StopRecording()
    end
end)

recorder:SetScript("OnEvent", function(_, event, ...)
    if NOISE[event] then return end
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local _, kind, source, _, _, dest, _, _, id, name = ...
        local me = UnitGUID("player")
        if source == me or dest == me then
            Note("LOG", kind, source == me and "from me" or "from other", dest == me and "to me" or "to other", id, name)
        end
        return
    end
    if event:find("^CHAT_") and event ~= "CHAT_MSG_SKILL" then return end -- other people's words are not our business
    local unit = ...
    if event:find("^UNIT_") and unit ~= "player" then return end
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then lastSign = GetTime() end
    Note(event, ...)
    -- An event fired from inside a function call keeps the caller in the stack, also a caller missing in SUSPECTS.
    if event == "UPDATE_TRADESKILL_RECAST" then Note("BY", (debugstack(2, 8, 0):gsub("\n", " < "))) end
end)

hooksecurefunc("DoTradeSkill", function(index, count)
    if not db then return end
    db.series = db.series or {}
    while #db.series >= MAX_SERIES do table.remove(db.series, 1) end
    startedAt, lastSign = GetTime(), GetTime()
    series = { when = date("%Y-%m-%d %H:%M:%S"), recipe = GetTradeSkillInfo(index), index = index, count = count or 1,
        class = select(2, UnitClass("player")), level = UnitLevel("player"), skill = select(2, GetTradeSkillLine()),
        available = select(3, GetTradeSkillInfo(index)), standard = TradeSkillFrame and TradeSkillFrame:IsVisible() and true or false,
        by = debugstack(2, 8, 0), lines = {} }
    db.series[#db.series + 1] = series
    recorder:RegisterAllEvents()
    recorder:Show()
end)

for _, name in ipairs(SUSPECTS) do
    if type(_G[name]) == "function" then
        hooksecurefunc(name, function(...)
            if series then Note("CALL " .. name, ...); Note("BY", (debugstack(2, 8, 0):gsub("\n", " < "))) end
        end)
    end
end

SLASH_PFPROBE1 = "/pfprobe"
SlashCmdList["PFPROBE"] = function(command)
    if command == "reset" then
        wipe(ProfessionForgeProbeDB)
        ReloadUI()
    elseif not window then
        if InCombatLockdown() then Say("Откройте окно вне боя.") else CreateWindow() end
    elseif window:IsShown() then window:Hide() else window:Show(); RefreshCraftable() end
end
