local _, PF = ...
local Core, Recipes = PF.Core, PF.Engine.Recipes
PF.Game.Storage = {}
local Storage = PF.Game.Storage

local BOUND = 9 -- field of PF.Data.items: cannot be given to another character

-- The client knows only the bags and the bank of the character that is played. Everything else is what the addon
-- saw last: the bags and the bank of other characters when they were played, the mail when a mailbox was open.
local own       -- record of this character in Core.account.characters
local elsewhere -- [item] = amount outside the own bags and bank; nil: count again
local reagentSet
local dirty, dirtyFull = false, false

local function reagents()
    if not reagentSet then
        reagentSet = {}
        for _, id in ipairs(Recipes.ReagentItems()) do reagentSet[id] = true end
    end
    return reagentSet
end

-- Characters that can send their items here: same realm, same faction.
local function reachable()
    local out = {}
    for name, record in pairs(Core.account.characters[GetRealmName()]) do
        if record.faction == own.faction then out[name] = record end
    end
    return out
end

-- Calls add(name, record, amount, isMail) for every place outside the own bags and bank.
local function eachPlace(item, add)
    local info = PF.Data.items[item]
    for name, record in pairs(reachable()) do
        local allowed = record == own or Core.Option("altsCount") and not (info and info[BOUND])
        if allowed then
            if record ~= own and record.items[item] then add(name, record, record.items[item], false) end
            if Core.Option("mailCounts") and record.mail[item] then add(name, record, record.mail[item], true) end
        end
    end
end

-- How many are in the mail and with other characters.
function Storage.Elsewhere(item)
    if not own then return 0 end
    if not elsewhere then
        elsewhere = {}
        for _, id in ipairs(Recipes.ReagentItems()) do
            eachPlace(id, function(_, _, amount) elsewhere[id] = (elsewhere[id] or 0) + amount end)
        end
    end
    return elsewhere[item] or 0
end

-- The same in detail: { { name, amount, mail = true, own = true, seen = time }, ... }, the largest amount first.
function Storage.Holders(item)
    local out = {}
    if not own then return out end
    eachPlace(item, function(name, record, amount, isMail)
        table.insert(out, { name = name, amount = amount, mail = isMail, own = record == own, seen = isMail and record.mailSeen or record.seen })
    end)
    table.sort(out, function(a, b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        if a.name ~= b.name then return a.name < b.name end
        return a.mail and not b.mail
    end)
    return out
end

-- For a character that was deleted or renamed. Returns false when there is no such record.
function Storage.Forget(name)
    local realm = Core.account.characters[GetRealmName()]
    if not realm[name] or realm[name] == own then return false end
    realm[name], elsewhere = nil, nil
    Core.Emit("STORAGE_CHANGED")
    return true
end

-- Full scan checks all ~1,200 reagents (used once at login/bank/logout or when bag slots are unavailable).
-- Incremental scan only checks reagents currently in bags plus previously recorded items (~50-100 items, ~15x faster).
local function rememberItems(full)
    if not own then return end
    if not full and GetContainerNumSlots(0) > 0 and own.seen then
        local set, check = reagents(), {}
        for item in pairs(own.items) do check[item] = true end
        for bag = 0, NUM_BAG_SLOTS do
            for slot = 1, GetContainerNumSlots(bag) do
                local item = GetContainerItemID(bag, slot)
                if item and set[item] then check[item] = true end
            end
        end
        for item in pairs(check) do
            local amount = GetItemCount(item, true)
            own.items[item] = amount > 0 and amount or nil
        end
    else
        wipe(own.items)
        for _, item in ipairs(Recipes.ReagentItems()) do
            local amount = GetItemCount(item, true)
            if amount > 0 then own.items[item] = amount end
        end
    end
    own.seen = time()
    dirty, dirtyFull = false, false
end

local function scheduleSave(full)
    if full then dirtyFull = true end
    if InCombatLockdown() then
        dirty = true
        return
    end
    Core.Debounce("storage", 1, function()
        if InCombatLockdown() then dirty = true; return end
        rememberItems(dirtyFull)
    end)
end

local function rememberMail()
    wipe(own.mail)
    for letter = 1, (GetInboxNumItems()) do
        local _, _, _, _, _, payment = GetInboxHeaderInfo(letter)
        for i = 1, payment == 0 and ATTACHMENTS_MAX_RECEIVE or 0 do
            local link = GetInboxItemLink(letter, i)
            local item = link and tonumber(link:match("item:(%d+)"))
            if item and PF.Data.items[item] then
                local _, _, amount = GetInboxItem(letter, i)
                own.mail[item] = (own.mail[item] or 0) + amount
            end
        end
    end
    own.mailSeen, elsewhere = time(), nil
    Core.Emit("STORAGE_CHANGED")
end

Core.On("READY", function()
    local realms, realm, name = Core.account.characters, GetRealmName(), UnitName("player")
    realms[realm] = realms[realm] or {}
    realms[realm][name] = realms[realm][name] or { items = {}, mail = {} }
    own = realms[realm][name]
    own.faction = UnitFactionGroup("player")
end)
Core.On("OPTION_CHANGED", function() elsewhere = nil end)
Core.On("BAGS_CHANGED", function() scheduleSave(false) end)
Core.OnEvent("BANKFRAME_OPENED", function() scheduleSave(true) end)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", function() scheduleSave(true) end)
Core.OnEvent("PLAYER_REGEN_ENABLED", function() if dirty then rememberItems(dirtyFull) end end)
Core.OnEvent("PLAYER_LOGOUT", function() if own then rememberItems(true) end end)
Core.OnEvent("PLAYER_ENTERING_WORLD", function() if own then own.faction = UnitFactionGroup("player") end end)

-- Outside an open mailbox the client reports no letters.
local mailbox = false
Core.OnEvent("MAIL_SHOW", function() mailbox = true end)
Core.OnEvent("MAIL_CLOSED", function() mailbox = false end)
Core.OnEvent("MAIL_INBOX_UPDATE", function() if mailbox then rememberMail() end end)
