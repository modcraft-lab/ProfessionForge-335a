local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors

local COLUMN, ROW = 480, 19

-- Read in pairs: left and right column (8 x 2 symmetrical switches).
local SWITCHES = {
    { "replaceWindow", "Open instead of the standard window" }, { "merchantButton", "Buy button in the merchant window" },
    { "bankCounts", "Count reagents in the bank" }, { "shopAtMerchant", "Shopping list at merchants" },
    { "mailCounts", "Count reagents in the mail" }, { "shopAtBank", "Shopping list at the bank" },
    { "altsCount", "Count reagents of other characters" }, { "shopAtAuction", "Shopping list at the auction house" },
    { "merchantCounts", "Count reagents sold by merchants" }, { "autoTake", "Take from the bank without a click" },
    { "craftReagents", "Queue crafts missing reagents" }, { "autoBuy", "Buy from merchants without a click" },
    { "auctionPrices", "Prices from the auction addon" }, { "cooldownAlert", "Notify when craft cooldowns are ready" },
    { "vendorHints", "Mark unlearned recipes at vendors and trainers" }, { "mapPins", "Show unlearned recipe pins on the world map" },
}
local NUMBERS = { { "level", "Character level" }, { "skill", "Skill" }, { "none", "Nothing" } }
local LANGUAGES = { { "auto", "As in the game" }, { "enUS", "English" }, { "ruRU", "Russian" } }

local HALF, THIRD = 212, 140 -- two or three equal buttons in a column, 4 apart

-- onChange() runs after the size, the opacity or the language has changed.
function UI.SettingsView(parent, onChange)
    local Sync = PF.Game.Sync
    local view = UI.Panel(parent)
    local title = UI.Text(view, "GameFontNormalLarge", C.title, "CENTER")
    title:SetPoint("TOP", 0, -10)

    local switches = {}
    for i, switch in ipairs(SWITCHES) do
        local key = switch[1]
        switches[i] = UI.Check(view, COLUMN - 60, function() Core.SetOption(key, not Core.Option(key)) end)
        switches[i]:SetPoint("TOPLEFT", view, "TOP", (i % 2 == 1 and -COLUMN or 0) + 60, -54 - math.floor((i - 1) / 2) * ROW)
    end

    local QUEUE = 340 -- width of the switch in the middle
    local queue = UI.Check(view, QUEUE, function() Core.SetOption("autoQueue", not Core.Option("autoQueue")) end)
    queue:SetPoint("TOPLEFT", view, "TOP", -QUEUE / 2, -32)

    local steppers = {}
    local function stepper(x, key, name, low, high)
        local label = UI.Text(view, "GameFontNormal", C.title, "CENTER")
        label:SetPoint("TOP", x, -212)
        local value = UI.Text(view, "GameFontHighlight", nil, "CENTER")
        value:SetPoint("TOP", x, -235)
        for _, side in ipairs({ -1, 1 }) do
            local button = UI.Button(view, 40, function()
                local steps = math.floor(Core.profile[key] * 20 + 0.5) + side -- 5 % each
                Core.profile[key] = math.max(low, math.min(high, steps / 20))
                onChange()
            end)
            button.label:SetText(side < 0 and "-" or "+")
            button:SetPoint("TOP", x + side * 60, -230)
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
            buttons[i]:SetPoint("TOP", x + (i - 2) * (THIRD + 4), -278)
        end
        return heading(x, -260), function(chosen)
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

    -- Subtle divider between general settings and Account Sync.
    local syncDiv = view:CreateTexture(nil, "ARTWORK")
    syncDiv:SetTexture("Interface\\Buttons\\WHITE8X8")
    syncDiv:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.55)
    syncDiv:SetHeight(1)
    syncDiv:SetPoint("TOPLEFT", 28, -384)
    syncDiv:SetPoint("TOPRIGHT", -28, -384)

    -- Account Sync: full visible list of trusted characters on the left, add / Friends-Guild picker & Sync on the right.
    -- Created before profile EditBox so tests locating the last EditBox keep hitting the profile name box.
    local syncTitle, addPeerTitle = heading(-COLUMN / 2, -392), heading(COLUMN / 2, -392)
    local peerPanel = UI.Panel(view)
    peerPanel:SetWidth(2 * HALF + 4)
    peerPanel:SetHeight(102)
    peerPanel:SetPoint("TOP", -COLUMN / 2, -410)
    local peerList = UI.List(peerPanel, function(row)
        row.removeBtn = UI.Button(row, 62, function()
            if row.value then Sync.RemovePeer(row.value.name) end
        end)
        row.removeBtn:SetHeight(18)
        row.removeBtn:SetPoint("RIGHT", -4, 0)
        row.status = UI.Text(row, nil, C.muted, "RIGHT")
        row.status:SetPoint("RIGHT", row.removeBtn, "LEFT", -8, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", 8, 0)
        row.name:SetPoint("RIGHT", row.status, "LEFT", -8, 0)
        row.name:SetHeight(14)
    end, function(row, entry)
        row.name:SetText(entry.name)
        row.name:SetTextColor(unpack(entry.online and C.text or C.muted))
        row.status:SetText(entry.online and L["online"] or L["offline"])
        row.status:SetTextColor(unpack(entry.online and C.enough or C.muted))
        row.removeBtn.label:SetText(L["Remove"])
    end, function() end)
    peerList:SetPoint("TOPLEFT", 4, -4)
    peerList:SetPoint("BOTTOMRIGHT", -4, 4)
    local peerEmpty = UI.Lines(peerList, 2 * HALF - 24, nil, C.muted, "CENTER")
    peerEmpty:SetPoint("TOP", 0, -38)

    local addPeerBtn, pickPeerBtn, peerPicker, peerPickerList, peerPickerTitle, peerPickerEmpty
    local peerInput = UI.EditBox(view, 2 * HALF + 4, function(text)
        if addPeerBtn then addPeerBtn:SetUsable(text:find("%S") ~= nil) end
    end)
    peerInput:SetMaxLetters(24)
    peerInput.panel:SetPoint("TOP", COLUMN / 2, -410)
    peerInput.placeholder = UI.Text(peerInput, nil, C.muted)
    peerInput.placeholder:SetPoint("LEFT", 0, 0)
    local function doAddPeer()
        peerInput:ClearFocus()
        local name = peerInput:GetText()
        local ok, reason = Sync.AddPeer(name)
        if ok then
            peerInput:SetText("")
        elseif reason == "own" then
            print("ProfessionForge: " .. L["%s is your own alt on this account"]:format(name))
        end
    end
    peerInput:SetScript("OnEnterPressed", doAddPeer)
    addPeerBtn = UI.Button(view, HALF, doAddPeer)
    addPeerBtn:SetPoint("TOP", COLUMN / 2 - (HALF + 4) / 2, -438)
    addPeerBtn:SetUsable(false)

    local SOURCE_TAG = { target = "target", group = "group", friend = "friend", guild = "guild" }
    local function refreshPicker()
        if not peerPicker or not peerPicker:IsShown() then return end
        peerPickerTitle:SetText(L["Pick from friends / guild"])
        local list = Sync.Candidates()
        peerPickerList:SetValues(list, true)
        peerPickerEmpty:SetText(#list == 0 and L["No friends or guild members found."] or "")
    end
    peerPicker = UI.Panel(view, nil, true)
    peerPicker:SetWidth(360)
    peerPicker:SetHeight(252)
    peerPicker:SetFrameStrata("DIALOG")
    peerPicker:SetPoint("BOTTOM", view, "TOP", COLUMN / 2, -394)
    peerPicker:Hide()
    peerPickerTitle = UI.Text(peerPicker, "GameFontNormal", C.title, "CENTER")
    peerPickerTitle:SetPoint("TOP", 0, -10)
    local pickerClose = UI.Button(peerPicker, 20, function()
        peerPicker:Hide()
        view:Refresh()
    end)
    pickerClose.label:SetText("X")
    pickerClose:SetPoint("TOPRIGHT", -8, -7)
    peerPickerList = UI.List(peerPicker, function(row)
        row.check = row:CreateTexture(nil, "ARTWORK")
        row.check:SetTexture(UI.CHECK)
        row.check:SetWidth(12)
        row.check:SetHeight(12)
        row.check:SetPoint("LEFT", 6, 0)
        row.tag = UI.Text(row, nil, C.muted, "RIGHT")
        row.tag:SetPoint("RIGHT", -8, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", 22, 0)
        row.name:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", function(self)
            if self.value and self.value.ownAlt then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.value.name, unpack(C.others))
                GameTooltip:AddLine(L["Same account — already shared automatically"], 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, entry)
        UI.Toggle(row.check, entry.trusted and not entry.ownAlt)
        row.name:SetText(entry.name)
        if entry.ownAlt then
            row.name:SetTextColor(unpack(C.others))
            row.tag:SetText(L["own alt"])
            row.tag:SetTextColor(unpack(C.others))
            row:SetAlpha(0.75)
        else
            row.name:SetTextColor(unpack(entry.trusted and C.enough or entry.online and C.text or C.muted))
            local src = L[SOURCE_TAG[entry.source] or "friend"]
            row.tag:SetText(entry.online and (src .. " · " .. UI.Paint(L["online"], C.enough)) or src)
            row.tag:SetTextColor(unpack(C.muted))
            row:SetAlpha(1)
        end
    end, function(entry)
        if not entry then return end
        if entry.ownAlt then
            if entry.trusted then Sync.RemovePeer(entry.name) end
            return
        end
        if entry.trusted then Sync.RemovePeer(entry.name) else Sync.AddPeer(entry.name) end
        refreshPicker()
        view:Refresh()
    end)
    peerPickerList:SetPoint("TOPLEFT", 10, -32)
    peerPickerList:SetPoint("BOTTOMRIGHT", -10, 10)
    peerPickerEmpty = UI.Lines(peerPickerList, 310, nil, C.muted, "CENTER")
    peerPickerEmpty:SetPoint("TOP", 0, -40)
    pickPeerBtn = UI.Button(view, HALF, function()
        UI.Toggle(peerPicker, not peerPicker:IsShown())
        if peerPicker:IsShown() then Sync.RequestRoster() end
        refreshPicker()
        view:Refresh()
    end)
    pickPeerBtn:SetPoint("TOP", COLUMN / 2 + (HALF + 4) / 2, -438)

    local syncNowBtn = UI.Button(view, 2 * HALF + 4, function()
        Sync.Now(true)
        view:Refresh()
    end)
    syncNowBtn:SetPoint("TOP", COLUMN / 2, -466)

    local profileHint = UI.Lines(view, 2 * HALF + 4, nil, C.muted, "CENTER")
    profileHint:SetPoint("TOP", COLUMN / 2, -494)

    view:HookScript("OnHide", function() peerPicker:Hide() end)
    Core.OnEvent("FRIENDLIST_UPDATE", refreshPicker)
    Core.OnEvent("GUILD_ROSTER_UPDATE", refreshPicker)
    Core.On("SYNC_CHANGED", refreshPicker)

    -- Profiles. Left: the one in use; right: a new one.
    local profileTitle, newTitle = heading(-COLUMN / 2, -310), heading(COLUMN / 2, -310)
    local profileName = UI.Text(view, "GameFontHighlight", nil, "CENTER")
    profileName:SetPoint("TOP", -COLUMN / 2, -333)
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
        others[i]:SetPoint("TOP", -COLUMN / 2 + side * (HALF - 18), -328)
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
        button:SetPoint("TOP", -COLUMN / 2 + side * (HALF + 4) / 2, -354)
        return button
    end
    local resetProfile, deleteProfile = careful(-1, Core.ResetProfile), careful(1, Core.DeleteProfile)

    local create
    local newName = UI.EditBox(view, 2 * HALF + 4, function(text) if create then create:SetUsable(text:find("%S") ~= nil) end end)
    newName:SetMaxLetters(24)
    newName.panel:SetPoint("TOP", COLUMN / 2, -328)
    newName.placeholder = UI.Text(newName, nil, C.muted)
    newName.placeholder:SetPoint("LEFT", 0, 0)
    local function createProfile()
        newName:ClearFocus()
        if Core.CreateProfile(newName:GetText()) then newName:SetText("") end
    end
    newName:SetScript("OnEnterPressed", createProfile)
    create = UI.Button(view, 2 * HALF + 4, createProfile)
    create:SetPoint("TOP", COLUMN / 2, -354)
    create:SetUsable(false)

    local keyHint = UI.Lines(view, 2 * COLUMN - 80, nil, C.muted, "CENTER")
    keyHint:SetPoint("BOTTOM", 0, 8)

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

        local peers = Sync.Peers()
        local online, total = Sync.OnlineCount()
        syncTitle:SetText(total > 0 and L["Account sync (%d/%d online)"]:format(online, total) or L["Account sync"])
        addPeerTitle:SetText(L["Trusted character"])
        peerList:SetValues(peers, true)
        peerEmpty:SetText(#peers == 0 and L["No trusted characters"] or "")
        syncNowBtn.label:SetText(L["Sync now"])
        syncNowBtn:SetUsable(total > 0)
        peerInput.placeholder:SetText(L["Character name"])
        addPeerBtn.label:SetText(L["Add"])
        pickPeerBtn.label:SetText(L["From friends / guild"])
        pickPeerBtn:SetActive(peerPicker:IsShown())
        refreshPicker()

        profileHint:SetText(L["Trusted characters share bags, mail, professions and auction prices automatically when online."])
        keyHint:SetText(L["A key for the queue can be set in the game menu: Key Bindings, ProfessionForge."])
    end
    return view
end
