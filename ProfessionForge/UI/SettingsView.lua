local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors

local COLUMN, ROW = 480, 30

-- Read in pairs: left and right column.
local SWITCHES = {
    { "replaceWindow", "Open instead of the standard window" }, { "shopAtMerchant", "Shopping list at merchants" },
    { "bankCounts", "Count reagents in the bank" }, { "shopAtBank", "Shopping list at the bank" },
    { "mailCounts", "Count reagents in the mail" }, { "shopAtAuction", "Shopping list at the auction house" },
    { "altsCount", "Count reagents of other characters" }, { "autoTake", "Take from the bank without a click" },
    { "craftReagents", "Queue crafts missing reagents" }, { "autoBuy", "Buy from merchants without a click" },
}
local LANGUAGES = { { "auto", "As in the game" }, { "enUS", "English" }, { "ruRU", "Russian" } }

-- onChange() runs after the size, the opacity or the language has changed.
function UI.SettingsView(parent, onChange)
    local view = UI.Panel(parent)
    local title = UI.Text(view, "GameFontNormalLarge", C.title, "CENTER")
    title:SetPoint("TOP", 0, -24)

    local switches = {}
    for i, switch in ipairs(SWITCHES) do
        local key = switch[1]
        switches[i] = UI.Check(view, COLUMN - 60, function() Core.SetOption(key, not Core.Option(key)) end)
        switches[i]:SetPoint("TOPLEFT", view, "TOP", (i % 2 == 1 and -COLUMN or 0) + 60, -70 - math.floor((i - 1) / 2) * ROW)
    end

    local steppers = {}
    local function stepper(x, key, name, low, high)
        local label = UI.Text(view, "GameFontNormal", C.title, "CENTER")
        label:SetPoint("TOP", x, -252)
        local value = UI.Text(view, "GameFontHighlight", nil, "CENTER")
        value:SetPoint("TOP", x, -279)
        for _, side in ipairs({ -1, 1 }) do
            local button = UI.Button(view, 40, function()
                local steps = math.floor(Core.account[key] * 20 + 0.5) + side -- 5 % each
                Core.account[key] = math.max(low, math.min(high, steps / 20))
                onChange()
            end)
            button.label:SetText(side < 0 and "-" or "+")
            button:SetPoint("TOP", x + side * 60, -274)
        end
        table.insert(steppers, function()
            label:SetText(L[name])
            value:SetText(math.floor(Core.account[key] * 100 + 0.5) .. "%")
        end)
    end
    stepper(-COLUMN / 2, "scale", "Window size", 0.6, 1.4)
    stepper(COLUMN / 2, "opacity", "Opacity", 0.4, 1)

    local languageTitle = UI.Text(view, "GameFontNormal", C.title, "CENTER")
    languageTitle:SetPoint("TOP", 0, -330)
    local languages = {}
    for i, language in ipairs(LANGUAGES) do
        languages[i] = UI.Button(view, 140, function()
            Core.account.language = language[1]
            Locales.SetLanguage(language[1])
            onChange()
        end)
        languages[i]:SetPoint("TOP", (i - 2) * 144, -352)
    end
    local keyHint = UI.Lines(view, 2 * COLUMN - 80, nil, C.muted, "CENTER")
    keyHint:SetPoint("BOTTOM", 0, 24)

    function view:Refresh()
        title:SetText(L["Settings"])
        for i, switch in ipairs(SWITCHES) do
            switches[i].label:SetText(L[switch[2]])
            switches[i]:SetActive(Core.Option(switch[1]))
        end
        for _, update in ipairs(steppers) do update() end
        languageTitle:SetText(L["Language"])
        for i, language in ipairs(LANGUAGES) do
            languages[i].label:SetText(L[language[2]])
            languages[i]:SetActive(Core.account.language == language[1])
            languages[i]:SetUsable(language[1] ~= "ruRU" or Locales.names.ruRU ~= nil)
        end
        keyHint:SetText(L["A key for the queue can be set in the game menu: Key Bindings, ProfessionForge."])
    end
    return view
end
