local _, PF = ...
local Core, Recipes = PF.Core, PF.Engine.Recipes
PF.Game.Storage = {}
local Storage = PF.Game.Storage

local BOUND = 9 -- field of PF.Data.items: cannot be given to another character

-- Spell IDs whose localized names (GetSpellInfo) match SkillLine.dbc in both enUS and ruRU (11 crafting + 3 gathering).
local SKILL_SPELLS = {
    [171] = 2259,  -- Alchemy
    [164] = 2018,  -- Blacksmithing
    [333] = 7411,  -- Enchanting
    [202] = 4036,  -- Engineering
    [773] = 45357, -- Inscription
    [755] = 25229, -- Jewelcrafting
    [165] = 2108,  -- Leatherworking
    [197] = 3908,  -- Tailoring
    [186] = 2575,  -- Mining
    [185] = 2550,  -- Cooking
    [129] = 3273,  -- First Aid
    [182] = 9134,  -- Herbalism
    [393] = 8613,  -- Skinning
    [356] = 7620,  -- Fishing
}

-- The client knows only the bags and the bank of the character that is played. Everything else is what the addon
-- saw last: the bags and the bank of other characters when they were played, the mail when a mailbox was open.
local own          -- record of this character in Core.account.characters
local localCache   -- [item] = amount on same-account alts + own mail; nil: count again
local remoteCache  -- [item] = amount on synced other-account characters + their mail; nil: count again
local trackedItems, trackedSet, skillByName
local dirty, dirtyFull = false, false
local changedAt    -- own.seen of the last change of own.items: every copy seen since then has the same items

-- Case folding for matching syncPeers keys without depending on Locales/.
local CYR = { [string.char(208, 129)] = string.char(208, 181), [string.char(209, 145)] = string.char(208, 181) }
for i = 144, 159 do CYR[string.char(208, i)] = string.char(208, i + 32) end
for i = 160, 175 do CYR[string.char(208, i)] = string.char(209, i - 32) end
local CYR_PAT = "[" .. string.char(208, 209) .. "][" .. string.char(128) .. "-" .. string.char(191) .. "]"
local function fold(text)
    if not text then return "" end
    local clean = text:match("^%s*(.-)%s*$")
    return (clean:lower():gsub(CYR_PAT, CYR))
end
Storage.Fold = fold

-- True when `record` belongs to another WoW account (synced via Game/Sync or listed in syncPeers).
local function isRemote(name, record)
    if not record or record == own or record.localAccount then return false end
    if record.remote then return true end
    local peers = Core.account and Core.account.syncPeers and Core.account.syncPeers[GetRealmName()]
    return peers ~= nil and peers[fold(name)] ~= nil
end

local function skillMap()
    if not skillByName then
        skillByName = {}
        for line, spell in pairs(SKILL_SPELLS) do
            local name = GetSpellInfo(spell)
            if name then skillByName[name] = line end
        end
    end
    return skillByName
end

-- Every reagent, convertible raw source and recipe pattern item, as a list and as a set.
local function tracked()
    if not trackedItems then
        trackedItems, trackedSet = {}, {}
        for _, id in ipairs(Recipes.ReagentItems()) do trackedSet[id] = true end
        for _, id in ipairs(PF.Engine.Gather.ConvertibleItems()) do trackedSet[id] = true end
        for id in pairs(PF.Data.patterns) do trackedSet[id] = true end
        for id in pairs(trackedSet) do table.insert(trackedItems, id) end
    end
    return trackedItems, trackedSet
end

-- Soulbound things stay with their character.
local function isBound(item)
    local info, pattern = PF.Data.items[item], PF.Data.patterns[item]
    return info and info[BOUND] or pattern and pattern.bound
end

-- Characters that can send their items here: same realm, same faction.
local function reachable()
    local out = {}
    if not own then return out end
    for name, record in pairs(Core.account.characters[GetRealmName()] or {}) do
        if record.faction == own.faction then out[name] = record end
    end
    return out
end

-- Calls add(name, record, amount, isMail, remote) for every place outside the own bags and bank.
local function eachPlace(item, add)
    for name, record in pairs(reachable()) do
        local allowed = record == own or Core.Option("altsCount") and not isBound(item)
        if allowed then
            local remote = isRemote(name, record)
            if record ~= own and record.items and record.items[item] then add(name, record, record.items[item], false, remote) end
            if Core.Option("mailCounts") and record.mail and record.mail[item] then add(name, record, record.mail[item], true, remote) end
        end
    end
end

local function buildCaches()
    if localCache and remoteCache then return end
    localCache, remoteCache = {}, {}
    for _, id in ipairs((tracked())) do
        eachPlace(id, function(_, _, amount, _, remote)
            local bucket = remote and remoteCache or localCache
            bucket[id] = (bucket[id] or 0) + amount
        end)
    end
end

-- Same-account alts + own mail (violet "Others" source).
function Storage.LocalElsewhere(item)
    if not own then return 0 end
    buildCaches()
    return localCache[item] or 0
end

-- Synced characters on other accounts + their mail (cyan "Account" source).
function Storage.RemoteElsewhere(item)
    if not own then return 0 end
    buildCaches()
    return remoteCache[item] or 0
end

-- Combined total across both same-account alts/mail and synced other accounts.
function Storage.Elsewhere(item)
    return Storage.LocalElsewhere(item) + Storage.RemoteElsewhere(item)
end

-- The same in detail: { { name, amount, mail = true, own = true, remote = true, seen = time }, ... }, largest first.
function Storage.Holders(item)
    local out = {}
    if not own then return out end
    eachPlace(item, function(name, record, amount, isMail, remote)
        table.insert(out, {
            name = name, amount = amount, mail = isMail, own = record == own, remote = remote,
            seen = isMail and record.mailSeen or record.seen,
        })
    end)
    table.sort(out, function(a, b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        if a.name ~= b.name then return a.name < b.name end
        return a.mail and not b.mail
    end)
    return out
end

-- Current character's skill and cap for any crafting or gathering profession, or nil when not learned.
function Storage.OwnSkill(line)
    local rec = own and own.professions and own.professions[line]
    if rec then return rec[1], rec[2] end
    local state = PF.Game.TradeSkill and PF.Game.TradeSkill.State(line)
    if state then return state.rank, state.max end
    return nil, nil
end

-- All same-realm, same-faction characters (including synced accounts) that have `line` at >= `minSkill`.
function Storage.WhoHasProfession(line, minSkill)
    local out, floorSkill = {}, minSkill or 1
    if not own then return out end
    for name, record in pairs(reachable()) do
        local prof = record.professions and record.professions[line]
        if prof and prof[1] >= floorSkill then
            table.insert(out, { name = name, skill = prof[1], max = prof[2] or 75, own = record == own })
        end
    end
    table.sort(out, function(a, b)
        if a.own ~= b.own then return a.own end
        if a.skill ~= b.skill then return a.skill > b.skill end
        return a.name < b.name
    end)
    return out
end

-- True when `name` is known to be a character on THIS WoW account (current player or local alt, not a synced peer).
function Storage.IsOwnAccount(name)
    if not own or not name or name == "" then return false end
    local key = fold(name)
    if key == fold(UnitName("player")) then return true end
    local realm = GetRealmName()
    local peers = Core.account and Core.account.syncPeers and Core.account.syncPeers[realm]
    for cname, rec in pairs(Core.account.characters[realm] or {}) do
        if fold(cname) == key then
            if rec == own or rec.localAccount then return true end
            if not rec.remote and not (peers and peers[key]) then return true end
            return false
        end
    end
    return false
end

-- The ID of the account a character belongs to; nil for a character whose account has not told it yet.
function Storage.AccountOf(name)
    if Storage.IsOwnAccount(name) then return Core.account.syncId end
    local known = Core.account.syncAccounts[GetRealmName()]
    return known and known[fold(name)]
end

-- chars = { [name] = { account = ID or "" } } from a trusted character. It knows best who is on its own account;
-- what it heard about others only fills gaps. Returns true when something is new.
function Storage.LearnAccounts(sender, chars)
    local theirs, news = chars[sender] and chars[sender].account, false
    local realm = GetRealmName()
    local known = Core.account.syncAccounts[realm] or {}
    Core.account.syncAccounts[realm] = known
    for name, char in pairs(chars) do
        local id, key = char.account, fold(name)
        if id ~= "" and id ~= Core.account.syncId and known[key] ~= id and (id == theirs or not known[key])
            and not Storage.IsOwnAccount(name) then
            known[key], news = id, true
        end
    end
    return news
end

local MAX_FUTURE = 600 -- reject timestamps more than 10 min in the future (broken peer clock)

-- All same-realm, same-faction characters for Market / Profit / Shuffle engines (own -> local alts -> synced accounts).
function Storage.MarketCharacters()
    local out = {}
    if not own then return out end
    local playerName = UnitName("player")
    for name, record in pairs(reachable()) do
        local isOwn = record == own
        local known = record.known
        if isOwn and Core.char and Core.char.trades then
            known = {}
            for _, trade in pairs(Core.char.trades) do
                for rid in pairs(trade.known or {}) do known[rid] = true end
            end
        end
        table.insert(out, {
            name = name, own = isOwn or name == playerName, remote = isRemote(name, record),
            professions = record.professions or {}, specs = record.specs or {},
            cooldowns = record.cooldowns or {}, known = known,
        })
    end
    table.sort(out, function(a, b)
        if a.own ~= b.own then return a.own end
        if a.remote ~= b.remote then return not a.remote end
        return a.name < b.name
    end)
    return out
end

-- Saves the current character's tracked long cooldowns into Storage so alts and Market tab can see them.
function Storage.SaveOwnCooldowns(cdTable)
    if not own then return end
    own.cooldowns = own.cooldowns or {}
    local fresh, changed = {}, false
    for key, e in pairs(cdTable or {}) do
        if type(e) == "table" and e.recipe and e.line then
            fresh[key] = { recipe = e.recipe, line = e.line, group = e.group, readyAt = e.readyAt or 0, duration = e.duration or 0 }
            local p = own.cooldowns[key]
            if not p or p.recipe ~= e.recipe or p.readyAt ~= (e.readyAt or 0) then changed = true end
        end
    end
    if not changed then
        for key in pairs(own.cooldowns) do if not fresh[key] then changed = true; break end end
    end
    if not changed then return end
    own.cooldowns, own.metaSeen = fresh, time()
    Core.Emit("STORAGE_CHANGED")
end

-- Merges specs and cooldowns of a synced other-account character from Sync packet "K".
function Storage.MergeRemoteMeta(name, faction, metaSeen, specs, cooldowns)
    if not own or not name or name == "" or name == UnitName("player") or faction ~= own.faction then return false end
    local cur = Core.account.characters[GetRealmName()][name]
    if not cur or cur.localAccount or metaSeen > time() + MAX_FUTURE or metaSeen <= (cur.metaSeen or 0) then return false end
    cur.specs = type(specs) == "table" and specs or {}
    cur.cooldowns = type(cooldowns) == "table" and cooldowns or {}
    cur.metaSeen = metaSeen
    Core.Emit("STORAGE_CHANGED")
    return true
end

-- All same-realm, same-faction character records (used by Game/Sync for digest and mesh relay).
function Storage.RealmCharacters()
    return reachable()
end

-- The accounts of the trusted characters (Sync.Peers) with all their known characters:
-- { { known = the account has told its characters, online, chars = { { name, trusted, online }, ... } }, ... }
function Storage.Accounts(peers, isOnline)
    local out, byId, listed = {}, {}, {}
    for _, peer in ipairs(peers) do
        local id = Storage.AccountOf(peer.name)
        local account = id and byId[id]
        if not account then
            account = { known = id ~= nil, online = false, chars = {} }
            if id then byId[id] = account end
            table.insert(out, account)
        end
        listed[peer.key] = true
        account.online = account.online or peer.online
        table.insert(account.chars, { name = peer.name, trusted = true, online = peer.online })
    end
    for name in pairs(reachable()) do
        local id = Storage.AccountOf(name)
        local account = id and byId[id]
        if account and not listed[fold(name)] then
            table.insert(account.chars, { name = name, trusted = false, online = isOnline(fold(name)) })
        end
    end
    for _, account in ipairs(out) do table.sort(account.chars, function(a, b) return a.name < b.name end) end
    table.sort(out, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.chars[1].name < b.chars[1].name
    end)
    return out
end

-- Merges a remote character snapshot received via Game/Sync. Never overwrites the active character or own-account alts.
function Storage.MergeRemote(name, remote)
    if not own or not name or name == "" or name == UnitName("player") or type(remote) ~= "table" then return false end
    if remote.faction ~= own.faction then return false end
    local realm = Core.account.characters[GetRealmName()]
    local cur = realm[name]
    if cur and cur.localAccount then return false end
    local maxTs = time() + MAX_FUTURE
    local rSeen = (remote.seen or 0) <= maxTs and (remote.seen or 0) or 0
    local rMail = (remote.mailSeen or 0) <= maxTs and (remote.mailSeen or 0) or 0
    local changed = false
    if not cur then
        if rSeen <= 0 and rMail <= 0 then return false end
        cur = { faction = remote.faction, items = {}, mail = {}, professions = {}, seen = 0, mailSeen = 0, remote = true }
        realm[name] = cur
    elseif not cur.remote then
        cur.remote = true
        changed = true
    end
    if rSeen > (cur.seen or 0) then
        cur.faction = remote.faction
        cur.items = type(remote.items) == "table" and remote.items or {}
        cur.professions = type(remote.professions) == "table" and remote.professions or {}
        cur.seen = rSeen
        cur.remote = true
        changed = true
    end
    if rMail > (cur.mailSeen or 0) then
        cur.mail = type(remote.mail) == "table" and remote.mail or {}
        cur.mailSeen = rMail
        cur.remote = true
        changed = true
    end
    if changed then
        localCache, remoteCache = nil, nil
        Core.Emit("STORAGE_CHANGED")
    end
    return changed
end

function Storage.Invalidate()
    localCache, remoteCache = nil, nil
    Core.Emit("STORAGE_CHANGED")
end

-- For a character that was deleted or renamed. Returns false when there is no such record.
function Storage.Forget(name)
    local realm = Core.account.characters[GetRealmName()]
    if not realm[name] or realm[name] == own then return false end
    realm[name], localCache, remoteCache = nil, nil, nil
    Core.Emit("STORAGE_CHANGED")
    return true
end

-- Applies { [item] = amount, 0 when none is left } and the professions to a synced character. The copy here must be as of `from` or later.
-- Returns false when it is older, so that the caller asks for the full record.
function Storage.PatchRemote(name, faction, from, to, items, professions)
    if not own or name == UnitName("player") or faction ~= own.faction then return true end
    local cur = Core.account.characters[GetRealmName()][name]
    if cur and (cur.localAccount or (cur.seen or 0) >= to) or to > time() + MAX_FUTURE then return true end
    if not cur or not cur.remote or (cur.seen or 0) < from then return false end
    for item, amount in pairs(items) do cur.items[item] = amount > 0 and amount or nil end
    cur.seen, cur.professions = to, professions
    localCache, remoteCache = nil, nil
    Core.Emit("STORAGE_CHANGED")
    return true
end

-- Two saves within one second still need different times, or other accounts take the second one for known.
local function stamp()
    local now, last = time(), own.seen or 0
    own.seen = last >= now and last - now < 10 and last + 1 or now
end

-- Records all learned crafting and gathering professions via GetSkillLineInfo plus cached trade states.
-- Only prunes removed professions when no skill header is collapsed (collapsed headers hide skills from GetSkillLineInfo).
local function rememberProfessions()
    if not own then return end
    own.professions = own.professions or {}
    local map, scanned, found, anyCollapsed = skillMap(), {}, 0, false
    for i = 1, (GetNumSkillLines() or 0) do
        local name, isHeader, isExpanded, rank, _, _, maxRank = GetSkillLineInfo(i)
        if isHeader then
            if not isExpanded then anyCollapsed = true end
        elseif name and rank and maxRank then
            found = found + 1
            local line = map[name]
            if line then scanned[line] = { rank, maxRank } end
        end
    end
    local changed, complete = false, found > 0 and not anyCollapsed
    if found > 0 then
        for line, pair in pairs(scanned) do
            local prev = own.professions[line]
            if not prev or prev[1] ~= pair[1] or prev[2] ~= pair[2] then
                own.professions[line] = pair
                changed = true
            end
        end
        if complete then
            local trades = Core.char and Core.char.trades
            for line in pairs(own.professions) do
                if not scanned[line] then
                    own.professions[line] = nil
                    if trades and trades[line] then trades[line] = nil end
                    changed = true
                end
            end
            for line in pairs(trades or {}) do
                if not scanned[line] then
                    trades[line] = nil
                    changed = true
                end
            end
        end
    end
    for line, state in pairs(Core.char and Core.char.trades or {}) do
        if state.rank and state.max then
            local prev = own.professions[line]
            if not prev or prev[1] ~= state.rank or prev[2] ~= state.max then
                own.professions[line] = { state.rank, state.max }
                changed = true
            end
        end
    end
    if changed then
        stamp()
        Core.Emit("STORAGE_CHANGED")
    end
end

-- Records learned profession specializations (16 specs from PF.Data.specs) for Market proc & CD calculations.
local function rememberSpecs()
    if not own or not PF.Data.specs then return end
    own.specs = own.specs or {}
    local fresh, changed = {}, false
    for _, list in pairs(PF.Data.specs) do
        for _, sp in ipairs(list) do
            if IsSpellKnown(sp.id) then
                fresh[sp.id] = true
                if not own.specs[sp.id] then changed = true end
            end
        end
    end
    if not changed then
        for id in pairs(own.specs) do if not fresh[id] then changed = true; break end end
    end
    if not changed then return end
    own.specs, own.metaSeen = fresh, time()
    Core.Emit("STORAGE_CHANGED")
end

-- Mirrors this character's locally known crafting recipes into Storage (same account only; never sent over Sync chat).
local function rememberKnown()
    if not own or not Core.char or not Core.char.trades then return end
    local fresh, count = {}, 0
    for _, trade in pairs(Core.char.trades) do
        for rid in pairs(trade.known or {}) do fresh[rid], count = true, count + 1 end
    end
    if count > 0 then own.known = fresh end
end

-- Full scan checks all reagents and recipe items (used once at login/bank or when bag slots are unavailable).
-- Incremental scan only checks reagents currently in bags plus previously recorded items (~50-100 items, ~15x faster).
local function rememberItems(full)
    if not own then return end
    local bagSlots, delta = GetContainerNumSlots(0) or 0, {}
    if not full and bagSlots > 0 and own.seen then
        local check, _, set = {}, tracked()
        for item in pairs(own.items) do check[item] = true end
        for bag = 0, NUM_BAG_SLOTS do
            for slot = 1, GetContainerNumSlots(bag) do
                local item = GetContainerItemID(bag, slot)
                if item and set[item] then check[item] = true end
            end
        end
        for item in pairs(check) do
            local amount = GetItemCount(item, true)
            if amount ~= (own.items[item] or 0) then delta[item] = amount end
        end
    else
        local fresh, count = {}, 0
        for _, item in ipairs((tracked())) do
            local amount = GetItemCount(item, true)
            if amount > 0 then
                fresh[item] = amount
                count = count + 1
            end
        end
        -- Guard against WoW 3.3.5a returning 0 for every item when bags are not loaded yet (or torn down on logout).
        if count == 0 and bagSlots == 0 and next(own.items) ~= nil then
            dirty, dirtyFull = false, false
            return
        end
        for item, amount in pairs(fresh) do
            if own.items[item] ~= amount then delta[item] = amount end
        end
        for item in pairs(own.items) do
            if not fresh[item] then delta[item] = 0 end
        end
    end
    dirty, dirtyFull = false, false
    local from, changed = changedAt, next(delta) ~= nil
    if not changed and not full and own.seen then return end
    for item, amount in pairs(delta) do own.items[item] = amount > 0 and amount or nil end
    stamp()
    if changed or not from then changedAt = own.seen end
    if changed and from then Core.Emit("OWN_ITEMS_CHANGED", delta, from) end
end

local function scheduleSave(full)
    if full then dirtyFull = true end
    if InCombatLockdown() then dirty = true; return end
    Core.Debounce("storage", 0.3, function()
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
            if item and (PF.Data.items[item] or PF.Data.patterns[item]) then
                local _, _, amount = GetInboxItem(letter, i)
                own.mail[item] = (own.mail[item] or 0) + amount
            end
        end
    end
    own.mailSeen, localCache, remoteCache = time(), nil, nil
    Core.Emit("STORAGE_CHANGED")
end

Core.On("READY", function()
    local realms, realm, name = Core.account.characters, GetRealmName(), UnitName("player")
    realms[realm] = realms[realm] or {}
    realms[realm][name] = realms[realm][name] or { items = {}, mail = {}, professions = {} }
    own = realms[realm][name]
    own.localAccount, own.remote, own.professions, own.faction = true, nil, own.professions or {}, UnitFactionGroup("player")
    local peers = Core.account.syncPeers and Core.account.syncPeers[realm]
    if peers and peers[fold(name)] then peers[fold(name)] = nil end
    rememberProfessions(); rememberSpecs(); rememberKnown()
end)
Core.On("OPTION_CHANGED", function() localCache, remoteCache = nil, nil end)
Core.On("SYNC_CHANGED", function() localCache, remoteCache = nil, nil end)
Core.On("BAGS_CHANGED", function() scheduleSave(false) end)
Core.On("TRADE_OPENED", function() rememberProfessions(); rememberKnown() end)
Core.On("TRADE_CHANGED", function() rememberProfessions(); rememberKnown() end)
Core.OnEvent("SKILL_LINES_CHANGED", rememberProfessions)
Core.OnEvent("SPELLS_CHANGED", function() Core.Debounce("storageSpecs", 0.5, rememberSpecs) end)
Core.OnEvent("BANKFRAME_OPENED", function() scheduleSave(true) end)
Core.OnEvent("PLAYERBANKSLOTS_CHANGED", function() scheduleSave(true) end)
Core.OnEvent("PLAYER_REGEN_ENABLED", function() if dirty then rememberItems(dirtyFull) end end)
Core.OnEvent("PLAYER_LOGOUT", function() if own then rememberProfessions() end end)
Core.OnEvent("PLAYER_ENTERING_WORLD", function()
    if own then own.faction = UnitFactionGroup("player"); rememberProfessions(); rememberSpecs(); scheduleSave(true) end
end)

local mailbox = false
Core.OnEvent("MAIL_SHOW", function() mailbox = true end)
Core.OnEvent("MAIL_CLOSED", function() mailbox = false end)
Core.OnEvent("MAIL_INBOX_UPDATE", function() if mailbox then rememberMail() end end)
