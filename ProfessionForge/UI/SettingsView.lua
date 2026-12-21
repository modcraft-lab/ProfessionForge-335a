local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors

local COLUMN, ROW = 480, 26

-- Read in pairs: left and right column.
local SWITCHES = {
    { "replaceWindow", "Open instead of the standard window" }, { "merchantButton", "Buy button in the merchant window" },
    { "bankCounts", "Count reagents in the bank" }, { "shopAtMerchant", "Shopping list at merchants" },
    { "mailCounts", "Count reagents in the mail" }, { "shopAtBank", "Shopping list at the bank" },
    { "altsCount", "Count reagents of other characters" }, { "shopAtAuction", "Shopping list at the auction house" },
    { "merchantCounts", "Count reagents sold by merchants" }, { "autoTake", "Take from the bank without a click" },
    { "craftReagents", "Queue crafts missing reagents" }, { "autoBuy", "Buy from merchants without a click" },
    { "auctionPrices", "Prices from the auction addon" },
}
local NUMBERS = { { "level", "Character level" }, { "skill", "Skill" }, { "none", "Nothing" } }
local LANGUAGES = { { "auto", "As in the game" }, { "enUS", "English" }, { "ruRU", "Russian" } }

local HALF, THIRD = 212, 140 -- two or three equal buttons in a column, 4 apart

-- onChange() runs after the size, the opacity or the language has changed.
function UI.SettingsView(parent, onChange)
    local view = UI.Panel(parent)
    local title = UI.Text(view, "GameFontNormalLarge", C.title, "CENTER")
    title:SetPoint("TOP", 0, -24)

    local switches = {}
    for i, switch in ipairs(SWITCHES) do
        local key = switch[1]
        switches[i] = UI.Check(view, COLUMN - 60, function() Core.SetOption(key, not Core.Option(key)) end)
        switches[i]:SetPoint("TOPLEFT", view, "TOP", (i % 2 == 1 and -COLUMN or 0) + 60, -82 - math.floor((i - 1) / 2) * ROW)
    end

    local QUEUE = 340 -- width of the switch in the middle
    local queue = UI.Check(view, QUEUE, function() Core.SetOption("autoQueue", not Core.Option("autoQueue")) end)
    queue:SetPoint("TOPLEFT", view, "TOP", -QUEUE / 2, -52)

    local steppers = {}
    local function stepper(x, key, name, low, high)
        local label = UI.Text(view, "GameFontNormal", C.title, "CENTER")
        label:SetPoint("TOP", x, -274)
        local value = UI.Text(view, "GameFontHighlight", nil, "CENTER")
        value:SetPoint("TOP", x, -301)
        for _, side in ipairs({ -1, 1 }) do
            local button = UI.Button(view, 40, function()
                local steps = math.floor(Core.profile[key] * 20 + 0.5) + side -- 5 % each
                Core.profile[key] = math.max(low, math.min(high, steps / 20))
                onChange()
            end)
            button.label:SetText(side < 0 and "-" or "+")
            button:SetPoint("TOP", x + side * 60, -296)
        end
        table.insert(steppers, function()
            label:SetText(L[name])
            value:SetText(math.floor(Core.profile[key] * 100 + 0.5) .. "%")
        end)
    end
    stepper(-COLUMN / 2, "scale", "Window size", 0.6, 1.4)
    stepper(COLUMN / 2, "opacity", "Opacity", 0.4, 1)

    local function heading(x, y)
        local text = UI.Text(view, "GameFontNormal", C.title, "CENTER")
        text:SetPoint("TOP", x, y)
        return text
    end
    -- Three buttons, one of them chosen.
    local function choice(x, values, onClick)
        local buttons = {}
        for i, value in ipairs(values) do
            buttons[i] = UI.Button(view, THIRD, function() onClick(value[1]) end)
            buttons[i]:SetPoint("TOP", x + (i - 2) * (THIRD + 4), -360)
        end
        return heading(x, -338), function(chosen)
            for i, value in ipairs(values) do
                buttons[i].label:SetText(L[value[2]])
                buttons[i]:SetActive(value[1] == chosen)
            end
            return buttons
        end
    end
    local numberTitle, showNumber = choice(-COLUMN / 2, NUMBERS, function(value) Core.SetOption("number", value) end)
    local languageTitle, showLanguage = choice(COLUMN / 2, LANGUAGES, function(value)
        Core.profile.language = value
        Locales.SetLanguage(value)
        onChange()
    end)

    -- Profiles. Left: the one in use; right: a new one.
    local profileTitle, newTitle = heading(-COLUMN / 2, -402), heading(COLUMN / 2, -402)
    local profileName = UI.Text(view, "GameFontHighlight", nil, "CENTER")
    profileName:SetPoint("TOP", -COLUMN / 2, -429)
    profileName:SetWidth(2 * HALF - 100)
    profileName:SetHeight(14)
    local function step(side)
        local names = Core.Profiles()
        for i, name in ipairs(names) do
            if name == Core.char.profile then return Core.UseProfile(names[(i - 1 + side) % #names + 1]) end
        end
    end
    local others = {}
    for i, side in ipairs({ -1, 1 }) do
        others[i] = UI.Button(view, 40, function() step(side) end)
        others[i].label:SetText(side < 0 and "<" or ">")
        others[i]:SetPoint("TOP", -COLUMN / 2 + side * (HALF - 18), -424)
    end
    -- Losing settings takes a second click on the same button.
    local asked
    local function careful(side, action)
        local button
        button = UI.Button(view, HALF, function()
            local sure = asked == button
            asked = not sure and button or nil
            if sure then action() else view:Refresh(true) end
        end)
        button:SetPoint("TOP", -COLUMN / 2 + side * (HALF + 4) / 2, -452)
        return button
    end
    local resetProfile, deleteProfile = careful(-1, Core.ResetProfile), careful(1, Core.DeleteProfile)

    local create
    local newName = UI.EditBox(view, 2 * HALF + 4, function(text) if create then create:SetUsable(text:find("%S") ~= nil) end end)
    newName:SetMaxLetters(24)
    newName.panel:SetPoint("TOP", COLUMN / 2, -424)
    newName.placeholder = UI.Text(newName, nil, C.muted)
    newName.placeholder:SetPoint("LEFT", 0, 0)
    local function createProfile()
        newName:ClearFocus()
        if Core.CreateProfile(newName:GetText()) then newName:SetText("") end
    end
    newName:SetScript("OnEnterPressed", createProfile)
    create = UI.Button(view, 2 * HALF + 4, createProfile)
    create:SetPoint("TOP", COLUMN / 2, -452)
    create:SetUsable(false)
    local profileHint = UI.Lines(view, 2 * COLUMN - 80, nil, C.muted, "CENTER")
    profileHint:SetPoint("TOP", 0, -490)
    local keyHint = UI.Lines(view, 2 * COLUMN - 80, nil, C.muted, "CENTER")
    keyHint:SetPoint("BOTTOM", 0, 24)

    -- asking: a button waits for its second click.
    function view:Refresh(asking)
        if not asking then asked = nil end
        title:SetText(L["Settings"])
        for i, switch in ipairs(SWITCHES) do
            switches[i].label:SetText(L[switch[2]])
            switches[i]:SetActive(Core.Option(switch[1]))
        end
        queue.label:SetText(L["The queue panel opens and closes by itself"])
        queue:SetActive(Core.Option("autoQueue"))
        for _, update in ipairs(steppers) do update() end
        languageTitle:SetText(L["Language"])
        showLanguage(Core.profile.language)[3]:SetUsable(Locales.names.ruRU ~= nil)
        numberTitle:SetText(L["Number before a recipe"])
        showNumber(Core.Option("number"))

        profileTitle:SetText(L["Settings profile of this character"])
        profileName:SetText(Core.IsFirstProfile() and L["Shared"] or Core.char.profile)
        for _, button in ipairs(others) do button:SetUsable(#Core.Profiles() > 1) end
        resetProfile.label:SetText(asked == resetProfile and L["Reset for sure?"] or L["Reset"])
        deleteProfile.label:SetText(asked == deleteProfile and L["Delete for sure?"] or L["Delete"])
        deleteProfile:SetUsable(not Core.IsFirstProfile())
        newTitle:SetText(L["New profile"])
        newName.placeholder:SetText(L["Name of the profile"])
        create.label:SetText(L["Create from the current one"])
        profileHint:SetText(L["A profile keeps everything on this page. Favourites and the queue belong to each character."])
        keyHint:SetText(L["A key for the queue can be set in the game menu: Key Bindings, ProfessionForge."])
    end
    return view
end
