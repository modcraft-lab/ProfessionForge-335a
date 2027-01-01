local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local C = UI.colors

-- Two-pane settings layout (1132 x 568 canvas):
-- Left (684 px): 17 switches in two balanced sub-columns, display/language controls, and profiles.
-- Right (388 px): full-height Account Sync workspace (14 visible accounts + in-place friends/guild picker).
local PAD, ROW = 18, 21
local SUB_W, SUB_GAP = 336, 12
local LEFT_X, LEFT_W = PAD, 2 * SUB_W + SUB_GAP
local LEFT_MID, SUB1_MID, SUB2_MID = LEFT_X + LEFT_W / 2, LEFT_X + SUB_W / 2, LEFT_X + SUB_W + SUB_GAP + SUB_W / 2
local DIV_X, RIGHT_X, RIGHT_W = LEFT_X + LEFT_W + 12, LEFT_X + LEFT_W + 24, 388
local RIGHT_MID = RIGHT_X + RIGHT_W / 2
local CHOICE_W, PROF_HALF, SYNC_HALF = 160, (SUB_W - 4) / 2, (RIGHT_W - 4) / 2

local LEFT_SWITCHES = {
    { "replaceWindow", "Open instead of the standard window" },
    { "autoQueue", "The queue panel opens and closes by itself" },
    { "bankCounts", "Count reagents in the bank" },
    { "mailCounts", "Count reagents in the mail" },
    { "altsCount", "Count reagents of other characters" },
    { "merchantCounts", "Count reagents sold by merchants" },
    { "craftReagents", "Queue crafts missing reagents" },
    { "auctionPrices", "Prices from the auction addon" },
    { "cooldownAlert", "Notify when craft cooldowns are ready" },
}
local RIGHT_SWITCHES = {
    { "merchantButton", "Buy button in the merchant window" },
    { "shopAtMerchant", "Shopping list at merchants" },
    { "shopAtBank", "Shopping list at the bank" },
    { "shopAtAuction", "Shopping list at the auction house" },
    { "autoTake", "Take from the bank without a click" },
    { "autoBuy", "Buy from merchants without a click" },
    { "vendorHints", "Mark unlearned recipes at vendors and trainers" },
    { "mapPins", "Show unlearned recipe pins on the world map" },
    { "marketTab", "Show Market & Profit tab" },
}
local NUMBERS = { { "level", "Character level" }, { "skill", "Skill" }, { "none", "Nothing" } }
local LANGUAGES = { { "auto", "As in the game" }, { "enUS", "English" }, { "ruRU", "Russian" } }

-- "Offline | Name, Name": one account with its characters. Those that are not trusted are grey.
function UI.AccountText(account)
    local names = {}
    for _, char in ipairs(account.chars) do
        table.insert(names, char.trusted and char.name or UI.Paint(char.name, C.muted))
    end
    local state = account.online and UI.Paint(L["Online"], C.enough) or UI.Paint(L["Offline"], C.short)
    return state .. " | " .. table.concat(names, ", ")
end

local function accountTip(row)
    local account = row.value
    if not account then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(L["Characters of this account"], unpack(C.title))
    local strangers = false
    for _, char in ipairs(account.chars) do
        strangers = strangers or not char.trusted
        local r, g, b = unpack(char.trusted and C.text or C.muted)
        GameTooltip:AddDoubleLine(char.name, char.online and L["online"] or L["offline"], r, g, b, unpack(char.online and C.enough or C.muted))
    end
    if strangers then GameTooltip:AddLine(L["Grey characters are not trusted: nothing is shared while they are played."], 1, 1, 1, true) end
    if not account.known then GameTooltip:AddLine(L["The other characters appear after the next exchange with this account."], 1, 1, 1, true) end
    GameTooltip:Show()
end

-- onChange() runs after the size, the opacity or the language has changed.
function UI.SettingsView(parent, onChange)
    local Sync = PF.Game.Sync
    local view = UI.Panel(parent)

    local function hairline()
        local t = view:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetVertexColor(C.panelEdge[1], C.panelEdge[2], C.panelEdge[3], 0.55)
        return t
    end
    local function heading(x, y, font)
        local text = UI.Text(view, font or "GameFontNormal", C.title, "CENTER")
        text:SetPoint("TOP", view, "TOPLEFT", x, y)
        return text
    end

    -- Left pane: General settings + Display + Profiles.
    local title = heading(LEFT_MID, -12, "GameFontNormalLarge")

    local switches = {}
    local function addSwitchColumn(list, x)
        for i, item in ipairs(list) do
            local key = item[1]
            local box = UI.Check(view, SUB_W, function() Core.SetOption(key, not Core.Option(key)) end)
            box:SetPoint("TOPLEFT", view, "TOPLEFT", x, -40 - (i - 1) * ROW)
            table.insert(switches, { box = box, label = item[2], key = key })
        end
    end
    addSwitchColumn(LEFT_SWITCHES, LEFT_X)
    addSwitchColumn(RIGHT_SWITCHES, LEFT_X + SUB_W + SUB_GAP)

    local leftDiv1 = hairline()
    leftDiv1:SetHeight(1)
    leftDiv1:SetWidth(LEFT_W)
    leftDiv1:SetPoint("TOPLEFT", LEFT_X, -236)

    local steppers = {}
    local function stepper(x, key, name, low, high)
        local label = heading(x, -248)
        local value = UI.Text(view, "GameFontHighlight", nil, "CENTER")
        value:SetPoint("TOP", view, "TOPLEFT", x, -273)
        for _, side in ipairs({ -1, 1 }) do
            local button = UI.Button(view, 40, function()
                local steps = math.floor(Core.profile[key] * 20 + 0.5) + side -- 5 % each
                Core.profile[key] = math.max(low, math.min(high, steps / 20))
                onChange()
            end)
            button.label:SetText(side < 0 and "-" or "+")
            button:SetPoint("TOP", view, "TOPLEFT", x + side * 60, -268)
        end
        table.insert(steppers, function()
            label:SetText(L[name])
            value:SetText(math.floor(Core.profile[key] * 100 + 0.5) .. "%")
        end)
    end
    stepper(SUB1_MID, "scale", "Window size", 0.6, 1.4)
    stepper(SUB2_MID, "opacity", "Opacity", 0.4, 1)

    local function choice(yLabel, yBtn, values, onClick)
        local buttons = {}
        for i, value in ipairs(values) do
            buttons[i] = UI.Button(view, CHOICE_W, function() onClick(value[1]) end)
            buttons[i]:SetPoint("TOP", view, "TOPLEFT", LEFT_MID + (i - 2) * (CHOICE_W + 4), yBtn)
        end
        return heading(LEFT_MID, yLabel), function(chosen)
            for i, value in ipairs(values) do
                buttons[i].label:SetText(L[value[2]])
                buttons[i]:SetActive(value[1] == chosen)
            end
            return buttons
        end
    end
    local numberTitle, showNumber = choice(-302, -320, NUMBERS, function(value) Core.SetOption("number", value) end)
    local languageTitle, showLanguage = choice(-354, -372, LANGUAGES, function(value)
        Core.profile.language = value
        Locales.SetLanguage(value)
        onChange()
    end)

    local leftDiv2 = hairline()
    leftDiv2:SetHeight(1)
    leftDiv2:SetWidth(LEFT_W)
    leftDiv2:SetPoint("TOPLEFT", LEFT_X, -408)

    -- Profiles aligned cleanly to the two left sub-columns.
    local profileTitle, newTitle = heading(SUB1_MID, -420), heading(SUB2_MID, -420)
    local profileName = UI.Text(view, "GameFontHighlight", nil, "CENTER")
    profileName:SetPoint("TOP", view, "TOPLEFT", SUB1_MID, -445)
    profileName:SetWidth(SUB_W - 88)
    profileName:SetHeight(14)
    local function step(side)
        local names = Core.Profiles()
        for i, name in ipairs(names) do
            if name == Core.char.profile then return Core.UseProfile(names[(i - 1 + side) % #names + 1]) end
        end
    end
    local others = {}
    for i, side in ipairs({ -1, 1 }) do
        others[i] = UI.Button(view, 36, function() step(side) end)
        others[i].label:SetText(side < 0 and "<" or ">")
        others[i]:SetPoint("TOPLEFT", view, "TOPLEFT", side < 0 and LEFT_X or (LEFT_X + SUB_W - 36), -440)
    end
    local asked
    local function careful(x, action)
        local button
        button = UI.Button(view, PROF_HALF, function()
            local sure = asked == button
            asked = not sure and button or nil
            if sure then action() else view:Refresh(true) end
        end)
        button:SetPoint("TOPLEFT", view, "TOPLEFT", x, -468)
        return button
    end
    local resetProfile = careful(LEFT_X, Core.ResetProfile)
    local deleteProfile = careful(LEFT_X + PROF_HALF + 4, Core.DeleteProfile)

    local create
    local newName = UI.EditBox(view, SUB_W, function(text) if create then create:SetUsable(text:find("%S") ~= nil) end end)
    newName:SetMaxLetters(24)
    view.profileInput = newName
    newName.panel:SetPoint("TOPLEFT", view, "TOPLEFT", LEFT_X + SUB_W + SUB_GAP, -440)
    newName.placeholder = UI.Text(newName, nil, C.muted)
    newName.placeholder:SetPoint("LEFT", 0, 0)
    local function createProfile()
        newName:ClearFocus()
        if Core.CreateProfile(newName:GetText()) then newName:SetText("") end
    end
    newName:SetScript("OnEnterPressed", createProfile)
    create = UI.Button(view, SUB_W, createProfile)
    create:SetPoint("TOPLEFT", view, "TOPLEFT", LEFT_X + SUB_W + SUB_GAP, -468)
    create:SetUsable(false)

    -- Vertical divider separating General Settings from Account Sync.
    local vDiv = hairline()
    vDiv:SetWidth(1)
    vDiv:SetPoint("TOPLEFT", DIV_X, -12)
    vDiv:SetPoint("BOTTOMLEFT", DIV_X, 34)

    -- Right pane: Full-height Account Sync workspace (14 visible accounts + in-place Friends/Guild picker).
    local syncTitle = heading(RIGHT_MID, -12, "GameFontNormalLarge")
    local peerPanel = UI.Panel(view)
    peerPanel:SetWidth(RIGHT_W)
    peerPanel:SetHeight(346)
    peerPanel:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X, -40)
    local peerList = UI.List(peerPanel, function(row)
        row.removeBtn = UI.Button(row, 62, function()
            for _, char in ipairs(row.value and row.value.chars or {}) do
                if char.trusted then Sync.RemovePeer(char.name) end
            end
        end)
        row.removeBtn:SetHeight(18)
        row.removeBtn:SetPoint("RIGHT", -4, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", 8, 0)
        row.name:SetPoint("RIGHT", row.removeBtn, "LEFT", -8, 0)
        row.name:SetHeight(14)
        row:SetScript("OnEnter", accountTip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, account)
        row.name:SetText(UI.AccountText(account))
        row.removeBtn.label:SetText(L["Remove"])
    end, function() end)
    peerList:SetPoint("TOPLEFT", 4, -4)
    peerList:SetPoint("BOTTOMRIGHT", -4, 4)
    local peerEmpty = UI.Lines(peerList, RIGHT_W - 32, nil, C.muted, "CENTER")
    peerEmpty:SetPoint("TOP", 0, -140)

    local addPeerBtn, pickPeerBtn, peerPicker, peerPickerList, peerPickerTitle, peerPickerEmpty
    local function refreshPicker()
        if not peerPicker or not peerPicker:IsShown() then return end
        peerPickerTitle:SetText(L["Pick from friends / guild"])
        local list = Sync.Candidates()
        peerPickerList:SetValues(list, true)
        peerPickerEmpty:SetText(#list == 0 and L["No friends or guild members found."] or "")
    end
    local function setPicker(open)
        UI.Toggle(peerPicker, open)
        UI.Toggle(peerPanel, not open)
        if open then
            Sync.RequestRoster()
            refreshPicker()
        end
    end

    peerPicker = UI.Panel(view, nil, true)
    peerPicker:SetWidth(RIGHT_W)
    peerPicker:SetHeight(346)
    peerPicker:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X, -40)
    peerPicker:Hide()
    peerPickerTitle = UI.Text(peerPicker, "GameFontNormal", C.title, "CENTER")
    peerPickerTitle:SetPoint("TOP", 0, -10)
    local pickerClose = UI.Button(peerPicker, 20, function()
        setPicker(false)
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
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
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
            local src = L[entry.source or "friend"]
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
    peerPickerEmpty = UI.Lines(peerPickerList, RIGHT_W - 40, nil, C.muted, "CENTER")
    peerPickerEmpty:SetPoint("TOP", 0, -110)

    local addPeerTitle = heading(RIGHT_MID, -396)
    local peerInput = UI.EditBox(view, RIGHT_W, function(text)
        if addPeerBtn then addPeerBtn:SetUsable(text:find("%S") ~= nil) end
    end)
    peerInput:SetMaxLetters(24)
    peerInput.panel:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X, -414)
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
    addPeerBtn = UI.Button(view, SYNC_HALF, doAddPeer)
    addPeerBtn:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X, -442)
    addPeerBtn:SetUsable(false)
    pickPeerBtn = UI.Button(view, SYNC_HALF, function()
        setPicker(not peerPicker:IsShown())
        view:Refresh()
    end)
    pickPeerBtn:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X + SYNC_HALF + 4, -442)

    local syncNowBtn = UI.Button(view, RIGHT_W, function()
        Sync.Now(true)
        view:Refresh()
    end)
    syncNowBtn:SetPoint("TOPLEFT", view, "TOPLEFT", RIGHT_X, -470)

    local profileHint = UI.Lines(view, RIGHT_W, nil, C.muted, "CENTER")
    profileHint:SetPoint("TOP", view, "TOPLEFT", RIGHT_MID, -500)

    view:HookScript("OnHide", function() setPicker(false) end)
    Core.OnEvent("FRIENDLIST_UPDATE", refreshPicker)
    Core.OnEvent("GUILD_ROSTER_UPDATE", refreshPicker)
    Core.On("SYNC_CHANGED", refreshPicker)

    local keyHint = UI.Lines(view, LEFT_W + RIGHT_W, nil, C.muted, "CENTER")
    keyHint:SetPoint("BOTTOM", 0, 8)

    -- asking: a button waits for its second click.
    function view:Refresh(asking)
        if not asking then asked = nil end
        title:SetText(L["Settings"])
        for _, sw in ipairs(switches) do
            sw.box.label:SetText(L[sw.label])
            sw.box:SetActive(Core.Option(sw.key))
        end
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

        local accounts, online = Sync.Accounts(), 0
        for _, account in ipairs(accounts) do online = online + (account.online and 1 or 0) end
        local total = #accounts
        syncTitle:SetText(total > 0 and L["Account sync (%d/%d online)"]:format(online, total) or L["Account sync"])
        addPeerTitle:SetText(L["Trusted character"])
        peerList:SetValues(accounts, true)
        peerEmpty:SetText(total == 0 and L["No trusted characters"] or "")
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
