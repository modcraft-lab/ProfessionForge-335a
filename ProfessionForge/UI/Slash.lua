local _, PF = ...
local UI, L, Locales, Core = PF.UI, PF.L, PF.Locales, PF.Core
local Cooldowns = PF.Game.Cooldowns

local LANGUAGES = { en = "enUS", ru = "ruRU", auto = "auto" }

local function cooldownLabel(entry)
    return entry.group == "transmute" and L["Transmutation"] or (Locales.Name("recipes", entry.recipe))
end

SLASH_PROFESSIONFORGE1 = "/pf"
SLASH_PROFESSIONFORGE2 = "/professionforge"
SlashCmdList["PROFESSIONFORGE"] = function(command)
    local lower = command:lower()
    local language, forget = LANGUAGES[lower], command:match("^forget%s+(%S+)")
    local syncCmd, syncArg = command:match("^sync%s+(%S+)%s*(.*)$")
    if language then
        Core.profile.language = language
        Locales.SetLanguage(language)
        if UI.RefreshWindow then UI.RefreshWindow() end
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
    elseif lower == "market" then
        if UI.OpenMarket then UI.OpenMarket() end
    else
        if UI.ToggleWindow then UI.ToggleWindow() end
    end
end
