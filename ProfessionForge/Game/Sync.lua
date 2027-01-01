local _, PF = ...
local Core, Storage, Prices, PriceSync = PF.Core, PF.Game.Storage, PF.Game.Prices, PF.Game.PriceSync
local Codec = PF.Game.SyncCodec
local to36, from36, factionCode, factionFromCode = Codec.To36, Codec.From36, Codec.FactionCode, Codec.FactionFromCode
local splitUtf8, encodeMap, decodeMap = Codec.SplitUtf8, Codec.EncodeMap, Codec.DecodeMap
local encodeProfs, decodeProfs = Codec.EncodeProfs, Codec.DecodeProfs
local encodeSpecs, decodeSpecs = Codec.EncodeSpecs, Codec.DecodeSpecs
local encodeCds, decodeCds = Codec.EncodeCooldowns, Codec.DecodeCooldowns
PF.Game.Sync = {}
local Sync = PF.Game.Sync

local PREFIX = "PFG1"         -- addon message prefix (3.3.5a SendAddonMessage)
local MAX_WIRE = 220          -- strict Warmane-safe payload cap per addon message
local MAX_CHUNK = 196         -- chunk body size leaving generous room for "M;<id>;<i>;<n>;"
local SEND_INTERVAL = 0.4     -- 2.5 packets/sec throttle (<= 2.5-3/sec Warmane-safe ceiling)
local DIGEST_COOLDOWN = 15    -- seconds before replying to another digest from the same peer
local HELLO_COOLDOWN = 300    -- seconds between guild/party/raid presence pings (never spam)
local ROSTER_COOLDOWN = 10    -- minimum seconds between ShowFriends/GuildRoster refreshes
local SEEN_TTL = 120          -- seconds an inbound addon message proves a peer is online
local ITEMS_INTERVAL = 3      -- seconds between messages about changed bags, so looting and crafting do not flood the queue
local SCAN_INTERVAL = 10      -- seconds between looks for a new auction scan while the auction house is open
local SCAN_TAIL = 120         -- a full scan is still being processed this long after the auction house was closed
local INBOX_TTL = 60          -- seconds before dropping incomplete multi-chunk buffers

local fold = Storage.Fold

local function shortName(sender)
    if not sender then return "" end
    return (sender:match("^([^%-]+)") or sender):match("^%s*(.-)%s*$")
end

local function peerTable()
    if not Core.account then return nil end
    Core.account.syncPeers = Core.account.syncPeers or {}
    local realm = GetRealmName()
    Core.account.syncPeers[realm] = Core.account.syncPeers[realm] or {}
    return Core.account.syncPeers[realm]
end

local outbox, inbox, queuedKeys = {}, {}, {}
local seenOnline, digestSentAt, rosterOnline, rosterOffline = {}, {}, {}, {}
local draining, pausedForCombat, nextMsgId = false, false, 0
local lastHelloAt, lastRosterAt, combatStartedAt = -HELLO_COOLDOWN, -ROSTER_COOLDOWN, nil
local sessionPrefix = to36((time() or 0) % 1296)

local dropTarget

local function markRoster(name, online)
    if not name then return end
    local clean = shortName(name)
    local k = fold(clean)
    if online then rosterOnline[k] = clean else rosterOffline[k] = true end
end

local function scanRoster()
    wipe(rosterOnline)
    wipe(rosterOffline)
    for i = 1, (GetNumFriends() or 0) do
        local name, _, _, _, connected = GetFriendInfo(i)
        markRoster(name, connected)
    end
    if IsInGuild and IsInGuild() then
        for i = 1, (GetNumGuildMembers(true) or 0) do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            markRoster(name, online)
        end
    end
    local raid = GetNumRaidMembers() or 0
    if raid > 0 then
        for i = 1, raid do
            local name, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
            markRoster(name, online)
        end
    else
        for i = 1, (GetNumPartyMembers() or 0) do
            local unit = "party" .. i
            markRoster(UnitName(unit), UnitIsConnected(unit))
        end
    end
    -- Authoritative roster offline status immediately overrides cached seenOnline and cancels queued whispers.
    for k in pairs(rosterOffline) do
        if not rosterOnline[k] then
            seenOnline[k] = nil
            if dropTarget then dropTarget(k) end
        end
    end
end

local function isPeerOnline(key)
    if rosterOnline[key] then return true end
    if rosterOffline[key] then return false end
    local seen = seenOnline[key]
    return seen ~= nil and (GetTime() - seen) <= SEEN_TTL
end

function Sync.IsTrusted(name)
    local peers = peerTable()
    local key = fold(shortName(name))
    return peers ~= nil and key ~= "" and peers[key] ~= nil
end

function Sync.Peers()
    scanRoster()
    local peers, out = peerTable() or {}, {}
    for key, display in pairs(peers) do
        table.insert(out, { name = display, key = key, online = isPeerOnline(key) })
    end
    table.sort(out, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.name < b.name
    end)
    return out
end

function Sync.Accounts() return Storage.Accounts(Sync.Peers(), isPeerOnline) end

function Sync.QueueSize() return #outbox end

local drain
local function scheduleDrain(delay)
    if draining or #outbox == 0 then return end
    if InCombatLockdown() then
        pausedForCombat = true
        return
    end
    draining = true
    Core.After(delay or SEND_INTERVAL, drain)
end

dropTarget = function(key)
    for i = #outbox, 1, -1 do
        if outbox[i].key == key then
            if outbox[i].dedup then queuedKeys[outbox[i].dedup] = nil end
            table.remove(outbox, i)
        end
    end
end

drain = function()
    draining = false
    if InCombatLockdown() then
        pausedForCombat = true
        return
    end
    while #outbox > 0 do
        local pkt = table.remove(outbox, 1)
        if pkt.last and pkt.dedup then queuedKeys[pkt.dedup] = nil end
        if pkt.channel ~= "WHISPER" or (Sync.IsTrusted(pkt.target) and isPeerOnline(pkt.key)) then
            if #pkt.text <= MAX_WIRE then
                SendAddonMessage(PREFIX, pkt.text, pkt.channel, pkt.target)
            end
            if #outbox > 0 then scheduleDrain(SEND_INTERVAL) end
            return
        else
            dropTarget(pkt.key)
        end
    end
end

-- Changed bags go ahead of everything, prices behind everything: a full scan takes minutes to send, and what was
-- scanned meanwhile does not wait for it.
local URGENT, NORMAL, PRICES, BULK = 1, 2, 3, 4
local FEW = 6 -- messages
local function enqueueWhisper(target, payload, dedup, rank)
    rank = rank or NORMAL
    local key = fold(shortName(target))
    if not Sync.IsTrusted(target) or not isPeerOnline(key) then return false end
    local tag = dedup and (key .. ":" .. dedup) or nil
    if tag and queuedKeys[tag] then return false end
    if tag then queuedKeys[tag] = true end
    nextMsgId = (nextMsgId % 1295) + 1
    local msgId = sessionPrefix .. to36(nextMsgId)
    local parts = splitUtf8(payload, MAX_CHUNK)
    local tot = #parts
    local at = #outbox + 1
    while at > 1 and (outbox[at - 1].rank or NORMAL) > rank do at = at - 1 end
    for i, chunk in ipairs(parts) do
        local wire = "M;" .. msgId .. ";" .. i .. ";" .. tot .. ";" .. chunk
        table.insert(outbox, at + i - 1, {
            channel = "WHISPER", target = shortName(target), key = key,
            text = wire, dedup = tag, last = (i == tot), rank = rank,
        })
    end
    scheduleDrain(0.05)
    return true
end

-- The third field tells the peer which of its prices are already here. A character is "name:seen:mailSeen:account".
local function buildDigest(kind, key)
    local f = factionCode(UnitFactionGroup("player"))
    local chars = {}
    for name, rec in pairs(Storage.RealmCharacters()) do
        if (rec.seen or 0) > 0 or (rec.mailSeen or 0) > 0 then
            table.insert(chars, name .. ":" .. to36(rec.seen or 0) .. ":" .. to36(rec.mailSeen or 0) .. ":" .. (Storage.AccountOf(name) or ""))
        end
    end
    table.sort(chars)
    return kind .. ";" .. f .. ";" .. to36(PriceSync.Got(key)) .. ";" .. table.concat(chars, ",")
end

local function sendMeta(target, name, rec)
    local metaSeen = rec.metaSeen or rec.seen or 0
    if metaSeen <= 0 or (not next(rec.specs or {}) and not next(rec.cooldowns or {})) then return end
    local payload = table.concat({
        "K", name, factionCode(rec.faction), to36(metaSeen),
        encodeSpecs(rec.specs), encodeCds(rec.cooldowns),
    }, ";")
    enqueueWhisper(target, payload, "K:" .. name .. ":" .. metaSeen)
end

local function sendCharacter(target, name, rec)
    local payload = table.concat({
        "C", name, factionCode(rec.faction),
        to36(rec.seen or 0), to36(rec.mailSeen or 0),
        encodeMap(rec.items), encodeMap(rec.mail), encodeProfs(rec.professions),
    }, ";")
    enqueueWhisper(target, payload, "C:" .. name .. ":" .. (rec.seen or 0) .. ":" .. (rec.mailSeen or 0))
    sendMeta(target, name, rec)
end

-- Prices scanned after `since`. What is still in the queue for this peer is not sent twice.
local pricesUntil, collecting = {}, {}
local function sendPrices(target, since)
    local key = fold(shortName(target))
    if collecting[key] then return end
    for _, pkt in ipairs(outbox) do
        if pkt.key == key and pkt.rank and pkt.rank >= PRICES then
            since = math.max(since, pricesUntil[key])
            break
        end
    end
    if Prices.BestScanTime() <= since then return end
    collecting[key] = true
    PriceSync.Messages(key, since, function(messages, newest)
        collecting[key] = nil
        pricesUntil[key] = newest
        local side = factionCode(UnitFactionGroup("player"))
        local rank = #messages <= FEW and PRICES or BULK
        for _, message in ipairs(messages) do enqueueWhisper(target, "Q;" .. side .. ";" .. message, nil, rank) end
    end)
end

local function sendDigestTo(target, kind)
    local key = fold(shortName(target))
    local now = GetTime()
    if kind == "D1" and digestSentAt[key] and (now - digestSentAt[key]) < DIGEST_COOLDOWN then return end
    if enqueueWhisper(target, buildDigest(kind, key), kind) then
        digestSentAt[key] = now
    end
end

-- What changed in the own bags goes out at once in one short message; the digest round would take many seconds.
local unsent, unsentFrom
local lastItemsAt = -ITEMS_INTERVAL
local function sendItems()
    lastItemsAt = GetTime()
    local own = Storage.RealmCharacters()[UnitName("player")]
    local parts = {}
    for item, amount in pairs(unsent) do table.insert(parts, to36(item) .. ":" .. to36(amount)) end
    local payload = table.concat({
        "I", UnitName("player"), factionCode(own.faction), to36(unsentFrom), to36(own.seen),
        table.concat(parts, ","), encodeProfs(own.professions),
    }, ";")
    unsent, unsentFrom = nil, nil
    scanRoster()
    for key, display in pairs(peerTable() or {}) do
        enqueueWhisper(rosterOnline[key] or display, payload, nil, URGENT)
    end
end

local function handleItems(sender, rest)
    local name, fCode, fromStr, toStr, list, profs = rest:match("^([^;]+);([^;]*);([^;]*);([^;]*);([^;]*);(.*)$")
    if not name then return end
    local items = {}
    for id, amount in list:gmatch("([^,:]+):([^,:]+)") do items[from36(id)] = from36(amount) end
    local from, to = from36(fromStr), from36(toStr)
    if not Storage.PatchRemote(name, factionFromCode(fCode), from, to, items, decodeProfs(profs)) then
        digestSentAt[fold(sender)] = nil
        sendDigestTo(sender, "D1")
    end
end

local function handleDigest(sender, kind, rest)
    local fCode, gotStr, charStr = rest:match("^([^;]*);([^;]*);(.*)$")
    if not fCode or fCode ~= factionCode(UnitFactionGroup("player")) then return end
    if kind == "D1" then sendDigestTo(sender, "D2") end

    local remoteChars = {}
    for name, sStr, mStr, account in (charStr or ""):gmatch("([^,:]+):([^,:]+):([^,:]+):?([^,:]*)") do
        remoteChars[name] = { seen = from36(sStr), mailSeen = from36(mStr), account = account }
    end
    if Storage.LearnAccounts(sender, remoteChars) then Core.Emit("SYNC_CHANGED") end
    for name, rec in pairs(Storage.RealmCharacters()) do
        local r = remoteChars[name]
        local rSeen, rMail = r and r.seen or 0, r and r.mailSeen or 0
        if (rec.seen or 0) > rSeen or (rec.mailSeen or 0) > rMail then
            sendCharacter(sender, name, rec)
        elseif (rec.metaSeen or 0) > 0 then
            sendMeta(sender, name, rec)
        end
    end
    sendPrices(sender, from36(gotStr))
end

local function handleCharacter(_, rest)
    local name, fCode, sStr, mStr, itemsStr, mailStr, profsStr = rest:match("^([^;]+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);(.*)$")
    if not name then return end
    local rec = {
        faction = factionFromCode(fCode), seen = from36(sStr), mailSeen = from36(mStr),
        items = decodeMap(itemsStr), mail = decodeMap(mailStr), professions = decodeProfs(profsStr),
    }
    if Storage.MergeRemote(name, rec) then Core.Emit("SYNC_CHANGED") end
end

local function handlePrices(sender, rest)
    local fCode, message = rest:match("^([^;]*);(.*)$")
    if fCode ~= factionCode(UnitFactionGroup("player")) then return end
    if PriceSync.Receive(fold(sender), sender, message) then
        Core.Emit("PRICES_CHANGED")
        Core.Emit("PLAN_CHANGED")
        Core.Emit("SYNC_CHANGED")
    end
end

local function handleMeta(_, rest)
    local name, fCode, sStr, spStr, cdStr = rest:match("^([^;]+);([^;]*);([^;]*);([^;]*);(.*)$")
    if name and Storage.MergeRemoteMeta(name, factionFromCode(fCode), from36(sStr), decodeSpecs(spStr), decodeCds(cdStr)) then
        Core.Emit("SYNC_CHANGED")
    end
end

local function processPayload(sender, payload)
    local kind, rest = payload:match("^([^;]+);(.*)$")
    if kind == "D1" or kind == "D2" then handleDigest(sender, kind, rest)
    elseif kind == "C" then handleCharacter(sender, rest)
    elseif kind == "K" then handleMeta(sender, rest)
    elseif kind == "I" then handleItems(sender, rest)
    elseif kind == "Q" then handlePrices(sender, rest)
    elseif kind == "H" and rest == factionCode(UnitFactionGroup("player")) then sendDigestTo(sender, "D1")
    end
end

local function pruneInbox(now)
    if InCombatLockdown() then return end
    for senderKey, msgs in pairs(inbox) do
        for msgId, buf in pairs(msgs) do
            if (now - buf.at) > INBOX_TTL then msgs[msgId] = nil end
        end
        if next(msgs) == nil then inbox[senderKey] = nil end
    end
end

local function onAddonMessage(prefix, message, _, sender)
    if prefix ~= PREFIX or type(message) ~= "string" then return end
    local who = shortName(sender)
    if who == "" or fold(who) == fold(UnitName("player")) then return end
    if not Sync.IsTrusted(who) then return end
    local key, now = fold(who), GetTime()
    rosterOffline[key] = nil
    seenOnline[key] = now
    pruneInbox(now)

    local msgId, idxStr, totStr, chunk = message:match("^M;([^;]+);(%d+);(%d+);(.*)$")
    if not msgId then
        if message:sub(1, 2) == "H;" then processPayload(who, message) end
        return
    end
    local idx, tot = tonumber(idxStr), tonumber(totStr)
    if not idx or not tot or idx < 1 or tot < 1 or idx > tot then return end
    if tot == 1 then
        processPayload(who, chunk)
        return
    end
    inbox[key] = inbox[key] or {}
    local buf = inbox[key][msgId]
    if not buf or buf.tot ~= tot then
        buf = { tot = tot, got = 0, parts = {}, at = now }
        inbox[key][msgId] = buf
    end
    if not buf.parts[idx] then
        buf.parts[idx] = chunk
        buf.got = buf.got + 1
        buf.at = now
    end
    if buf.got == buf.tot then
        inbox[key][msgId] = nil
        processPayload(who, table.concat(buf.parts))
    end
end

-- Initiates a digest round with every currently online trusted peer (and announces presence on guild/group if applicable).
function Sync.Now(force)
    local peers = peerTable()
    if not peers or next(peers) == nil then return 0 end
    scanRoster()
    local sent = 0
    for key, display in pairs(peers) do
        if isPeerOnline(key) then
            if force then digestSentAt[key] = nil end
            sendDigestTo(rosterOnline[key] or display, "D1")
            sent = sent + 1
        end
    end
    if sent == 0 and not InCombatLockdown() then
        local now = GetTime()
        local minGap = force and 30 or HELLO_COOLDOWN
        if (now - lastHelloAt) >= minGap then
            local f = factionCode(UnitFactionGroup("player"))
            local channel = (GetNumRaidMembers() or 0) > 0 and "RAID"
                or (GetNumPartyMembers() or 0) > 0 and "PARTY"
                or (IsInGuild and IsInGuild()) and "GUILD" or nil
            if channel and not queuedKeys["H:" .. channel] then
                lastHelloAt = now
                queuedKeys["H:" .. channel] = true
                table.insert(outbox, { channel = channel, text = "H;" .. f, dedup = "H:" .. channel, last = true })
                scheduleDrain(0.05)
            end
        end
    end
    return sent
end

-- Requests fresh friends/guild roster data from the server (throttled; never called from roster event handlers).
function Sync.RequestRoster()
    local now = GetTime()
    if (now - lastRosterAt) < ROSTER_COOLDOWN then return false end
    lastRosterAt = now
    if ShowFriends then ShowFriends() end
    if IsInGuild and IsInGuild() and GuildRoster then GuildRoster() end
    return true
end

function Sync.AddPeer(name)
    local clean = shortName(name)
    local key = fold(clean)
    if key == "" or key == fold(UnitName("player")) then return false end
    if Storage.IsOwnAccount(clean) then return false, "own" end
    local peers = peerTable()
    if not peers then return false end
    peers[key] = clean
    Core.Emit("SYNC_CHANGED")
    Sync.Now(true)
    return true
end

function Sync.RemovePeer(name)
    local key = fold(shortName(name))
    local peers = peerTable()
    if not peers or not peers[key] then return false end
    peers[key] = nil
    seenOnline[key] = nil
    digestSentAt[key] = nil
    dropTarget(key)
    Core.Emit("SYNC_CHANGED")
    return true
end

-- Lists selectable characters from target, party/raid, friends and guild (reads cached roster only; zero server queries).
function Sync.Candidates()
    local peers = peerTable() or {}
    local selfKey = fold(UnitName("player"))
    local byKey, list = {}, {}
    local function add(name, source, online, prio)
        local clean = shortName(name)
        local key = fold(clean)
        if key == "" or key == selfKey then return end
        local on = online == true or online == 1
        local cur = byKey[key]
        if cur then
            if on then cur.online = true end
            if prio < cur.prio then cur.source, cur.prio = source, prio end
            return
        end
        local entry = {
            name = clean, source = source, online = on, prio = prio,
            trusted = peers[key] ~= nil,
            ownAlt = Storage.IsOwnAccount(clean),
        }
        byKey[key] = entry
        table.insert(list, entry)
    end
    if UnitIsPlayer and UnitIsFriend and UnitIsPlayer("target") and UnitIsFriend("player", "target") then
        add(UnitName("target"), "target", true, 1)
    end
    local raid = GetNumRaidMembers and GetNumRaidMembers() or 0
    if raid > 0 then
        for i = 1, raid do
            local name, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
            if name then add(name, "group", online, 2) end
        end
    else
        for i = 1, (GetNumPartyMembers and GetNumPartyMembers() or 0) do
            local name = UnitName("party" .. i)
            if name then add(name, "group", UnitIsConnected and UnitIsConnected("party" .. i) or true, 2) end
        end
    end
    for i = 1, (GetNumFriends and GetNumFriends() or 0) do
        local name, _, _, _, connected = GetFriendInfo(i)
        if name then add(name, "friend", connected, 3) end
    end
    if IsInGuild and IsInGuild() then
        for i = 1, (GetNumGuildMembers and GetNumGuildMembers(true) or 0) do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if name then add(name, "guild", online, 4) end
        end
    end
    table.sort(list, function(a, b)
        if a.ownAlt ~= b.ownAlt then return not a.ownAlt end
        if a.online ~= b.online then return a.online end
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.name < b.name
    end)
    return list
end

local function notFoundPattern()
    local fmt = _G["ERR_CHAT_PLAYER_NOT_FOUND_S"]
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local esc = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    return "^" .. esc:gsub("%%%%s", "(.+)") .. "$"
end
local notFoundPat

local function onSystemMessage(msg)
    if type(msg) ~= "string" then return end
    notFoundPat = notFoundPat or notFoundPattern()
    local who = notFoundPat and msg:match(notFoundPat)
    if not who then return end
    local key = fold(shortName(who))
    if key ~= "" then
        seenOnline[key], rosterOnline[key], rosterOffline[key] = nil, nil, true
        dropTarget(key)
    end
end

local function onRosterChanged()
    scanRoster()
    local peers = peerTable()
    if not peers or next(peers) == nil then return end
    Core.Debounce("sync_auto", 3, function() Sync.Now(false) end)
end

Core.OnEvent("CHAT_MSG_ADDON", onAddonMessage)
Core.OnEvent("CHAT_MSG_SYSTEM", onSystemMessage)
Core.OnEvent("FRIENDLIST_UPDATE", onRosterChanged)
Core.OnEvent("GUILD_ROSTER_UPDATE", onRosterChanged)
Core.OnEvent("PARTY_MEMBERS_CHANGED", onRosterChanged)
Core.OnEvent("RAID_ROSTER_UPDATE", onRosterChanged)
Core.OnEvent("PLAYER_REGEN_DISABLED", function() combatStartedAt = GetTime() end)
Core.OnEvent("PLAYER_REGEN_ENABLED", function()
    if combatStartedAt then
        local dt = math.max(0, GetTime() - combatStartedAt)
        combatStartedAt = nil
        for _, msgs in pairs(inbox) do
            for _, buf in pairs(msgs) do buf.at = buf.at + dt end
        end
    end
    if pausedForCombat then
        pausedForCombat = false
        if #outbox > 0 then scheduleDrain(0.5) end
    end
end)
Core.OnEvent("PLAYER_ENTERING_WORLD", function()
    Core.After(3, function()
        local peers = peerTable()
        if not peers or next(peers) == nil then return end
        Sync.RequestRoster(); Sync.Now(false)
    end)
end)
-- Whoever trades with us is online, also without a common guild, group or friend list.
Core.OnEvent("TRADE_SHOW", function()
    local partner = shortName(UnitName("npc"))
    if not Sync.IsTrusted(partner) then return end
    local key = fold(partner)
    rosterOffline[key], seenOnline[key] = nil, GetTime()
    sendDigestTo(partner, "D1")
end)
-- A new auction scan goes out while the auction house is still open. The digest asks each peer what it already has.
local atAuction, watchUntil, lastScan = false, 0, nil
local function watchScan()
    Prices.ForgetScan()
    local scan = Prices.BestScanTime()
    if lastScan and scan > lastScan then wipe(digestSentAt); Sync.Now(false) end
    lastScan = scan
    if atAuction or GetTime() < watchUntil then Core.Debounce("sync_scan", SCAN_INTERVAL, watchScan) end
end
Core.OnEvent("AUCTION_HOUSE_SHOW", function() atAuction = true; watchScan() end)
Core.OnEvent("AUCTION_HOUSE_CLOSED", function() atAuction, watchUntil = false, GetTime() + SCAN_TAIL; Core.After(1, watchScan) end)
Core.On("OWN_ITEMS_CHANGED", function(items, from)
    local peers = peerTable()
    if not peers or next(peers) == nil then return end
    unsent, unsentFrom = unsent or {}, unsentFrom or from
    for item, amount in pairs(items) do unsent[item] = amount end
    Core.Debounce("sync_items", math.max(0, lastItemsAt + ITEMS_INTERVAL - GetTime()), sendItems)
end)
Core.On("STORAGE_CHANGED", function() Core.Debounce("sync_push", 5, function() Sync.Now(false) end) end)
