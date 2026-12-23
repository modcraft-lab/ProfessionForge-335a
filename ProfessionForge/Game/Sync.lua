local _, PF = ...
local Core, Storage, Prices = PF.Core, PF.Game.Storage, PF.Game.Prices
PF.Game.Sync = {}
local Sync = PF.Game.Sync

local PREFIX = "PFG1"         -- addon message prefix (3.3.5a SendAddonMessage)
local MAX_WIRE = 220          -- strict Warmane-safe payload cap per addon message
local MAX_CHUNK = 196         -- chunk body size leaving generous room for "M;<id>;<i>;<n>;"
local SEND_INTERVAL = 0.4     -- 2.5 packets/sec throttle (<= 2.5-3/sec Warmane-safe ceiling)
local DIGEST_COOLDOWN = 15    -- seconds before replying to another digest from the same peer
local SEEN_TTL = 120          -- seconds an inbound addon message proves a peer is online
local INBOX_TTL = 60          -- seconds before dropping incomplete multi-chunk buffers

-- Case folding for ASCII + UTF-8 Cyrillic (Game/ cannot reference Locales/).
local CYR = { [string.char(208, 129)] = string.char(208, 181), [string.char(209, 145)] = string.char(208, 181) }
for i = 144, 159 do CYR[string.char(208, i)] = string.char(208, i + 32) end
for i = 160, 175 do CYR[string.char(208, i)] = string.char(209, i - 32) end
local CYR_PAT = "[" .. string.char(208, 209) .. "][" .. string.char(128) .. "-" .. string.char(191) .. "]"
local function fold(text)
    if not text then return "" end
    local clean = text:match("^%s*(.-)%s*$")
    return (clean:lower():gsub(CYR_PAT, CYR))
end

local function shortName(sender)
    if not sender then return "" end
    return (sender:match("^([^%-]+)") or sender):match("^%s*(.-)%s*$")
end

-- Compact base-36 integer encoding to keep wire traffic minimal (~40% smaller than decimal).
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function to36(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return "0" end
    local out = {}
    while n > 0 do
        local r = n % 36
        table.insert(out, 1, DIGITS:sub(r + 1, r + 1))
        n = math.floor(n / 36)
    end
    return table.concat(out)
end
local function from36(s)
    return tonumber(s or "", 36) or 0
end

local function factionCode(f) return f == "Alliance" and "A" or f == "Horde" and "H" or "" end
local function factionFromCode(c) return c == "A" and "Alliance" or c == "H" and "Horde" or nil end

-- Splits a UTF-8 string into chunks of at most `limit` bytes without cutting mid-character.
local function splitUtf8(text, limit)
    local chunks, i, len = {}, 1, #text
    if len == 0 then return { "" } end
    while i <= len do
        local j = math.min(len, i + limit - 1)
        if j < len then
            -- Back up while next byte is a UTF-8 continuation byte (0x80..0xBF).
            while j >= i and text:byte(j + 1) >= 128 and text:byte(j + 1) < 192 do
                j = j - 1
            end
            if j < i then j = math.min(len, i + limit - 1) end
        end
        table.insert(chunks, text:sub(i, j))
        i = j + 1
    end
    return chunks
end

local function peerTable()
    if not Core.account then return nil end
    Core.account.syncPeers = Core.account.syncPeers or {}
    local realm = GetRealmName()
    Core.account.syncPeers[realm] = Core.account.syncPeers[realm] or {}
    return Core.account.syncPeers[realm]
end

local outbox, inbox, queuedKeys = {}, {}, {}
local seenOnline, digestSentAt, rosterOnline = {}, {}, {}
local draining, pausedForCombat, nextMsgId = false, false, 0
local lastSync = nil

local function scanRoster()
    wipe(rosterOnline)
    for i = 1, (GetNumFriends() or 0) do
        local name, _, _, _, connected = GetFriendInfo(i)
        if name and connected then rosterOnline[fold(shortName(name))] = shortName(name) end
    end
    if IsInGuild and IsInGuild() then
        for i = 1, (GetNumGuildMembers(true) or 0) do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if name and online then rosterOnline[fold(shortName(name))] = shortName(name) end
        end
    end
    local raid = GetNumRaidMembers() or 0
    if raid > 0 then
        for i = 1, raid do
            local name, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
            if name and online then rosterOnline[fold(shortName(name))] = shortName(name) end
        end
    else
        for i = 1, (GetNumPartyMembers() or 0) do
            local unit = "party" .. i
            local name = UnitName(unit)
            if name and UnitIsConnected(unit) then rosterOnline[fold(shortName(name))] = shortName(name) end
        end
    end
end

local function isPeerOnline(key)
    if rosterOnline[key] then return true end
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

function Sync.OnlineCount()
    local list, online = Sync.Peers(), 0
    for _, p in ipairs(list) do if p.online then online = online + 1 end end
    return online, #list
end

function Sync.LastSync() return lastSync end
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

local function dropTarget(key)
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

local function enqueueWhisper(target, payload, dedup)
    local key = fold(shortName(target))
    if not Sync.IsTrusted(target) or not isPeerOnline(key) then return false end
    local tag = dedup and (key .. ":" .. dedup) or nil
    if tag and queuedKeys[tag] then return false end
    if tag then queuedKeys[tag] = true end
    nextMsgId = (nextMsgId % 1295) + 1
    local msgId = to36(nextMsgId)
    local parts = splitUtf8(payload, MAX_CHUNK)
    local tot = #parts
    for i, chunk in ipairs(parts) do
        local wire = "M;" .. msgId .. ";" .. i .. ";" .. tot .. ";" .. chunk
        table.insert(outbox, {
            channel = "WHISPER", target = shortName(target), key = key,
            text = wire, dedup = tag, last = (i == tot),
        })
    end
    scheduleDrain(0.05)
    return true
end

local function encodeMap(map)
    local parts = {}
    for k, v in pairs(map or {}) do
        if v and v > 0 then table.insert(parts, to36(k) .. ":" .. to36(v)) end
    end
    return table.concat(parts, ",")
end

local function decodeMap(text)
    local out = {}
    for k, v in (text or ""):gmatch("([^,:]+):([^,:]+)") do
        local id, qty = from36(k), from36(v)
        if id > 0 and qty > 0 then out[id] = qty end
    end
    return out
end

local function encodeProfs(profs)
    local parts = {}
    for line, pair in pairs(profs or {}) do
        if pair and pair[1] and pair[1] > 0 then
            table.insert(parts, to36(line) .. ":" .. to36(pair[1]) .. ":" .. to36(pair[2] or 75))
        end
    end
    return table.concat(parts, ",")
end

local function decodeProfs(text)
    local out = {}
    for l, s, m in (text or ""):gmatch("([^,:]+):([^,:]+):([^,:]+)") do
        local line, skill, max = from36(l), from36(s), from36(m)
        if line > 0 and skill > 0 then out[line] = { skill, max > 0 and max or 75 } end
    end
    return out
end

local function buildDigest(kind)
    local f = factionCode(UnitFactionGroup("player"))
    local priceTs = to36(Prices.BestScanTime())
    local chars = {}
    for name, rec in pairs(Storage.RealmCharacters()) do
        if (rec.seen or 0) > 0 or (rec.mailSeen or 0) > 0 then
            table.insert(chars, name .. ":" .. to36(rec.seen or 0) .. ":" .. to36(rec.mailSeen or 0))
        end
    end
    table.sort(chars)
    return kind .. ";" .. f .. ";" .. priceTs .. ";" .. table.concat(chars, ",")
end

local function sendCharacter(target, name, rec)
    local payload = table.concat({
        "C", name, factionCode(rec.faction),
        to36(rec.seen or 0), to36(rec.mailSeen or 0),
        encodeMap(rec.items), encodeMap(rec.mail), encodeProfs(rec.professions),
    }, ";")
    enqueueWhisper(target, payload, "C:" .. name .. ":" .. (rec.seen or 0) .. ":" .. (rec.mailSeen or 0))
end

local function sendPrices(target)
    local ts, items = Prices.ExportForSync()
    if not ts or ts <= 0 or not items then return end
    local parts = {}
    for id, pair in pairs(items) do
        local mkt = type(pair) == "table" and pair[1] or pair
        local minB = type(pair) == "table" and pair[2] or mkt
        if mkt and mkt > 0 then
            if minB and minB > 0 and minB ~= mkt then
                table.insert(parts, to36(id) .. ":" .. to36(mkt) .. ":" .. to36(minB))
            else
                table.insert(parts, to36(id) .. ":" .. to36(mkt))
            end
        end
    end
    if #parts == 0 then return end
    enqueueWhisper(target, "P;" .. to36(ts) .. ";" .. table.concat(parts, ","), "P:" .. ts)
end

local function sendDigestTo(target, kind)
    local key = fold(shortName(target))
    local now = GetTime()
    if kind == "D1" and digestSentAt[key] and (now - digestSentAt[key]) < DIGEST_COOLDOWN then return end
    if enqueueWhisper(target, buildDigest(kind), kind) then
        digestSentAt[key] = now
    end
end

local function handleDigest(sender, kind, rest)
    local fCode, pTsStr, charStr = rest:match("^([^;]*);([^;]*);(.*)$")
    if not fCode or fCode ~= factionCode(UnitFactionGroup("player")) then return end
    if kind == "D1" then sendDigestTo(sender, "D2") end

    local remoteChars = {}
    for name, sStr, mStr in (charStr or ""):gmatch("([^,:]+):([^,:]+):([^,:]+)") do
        remoteChars[name] = { seen = from36(sStr), mailSeen = from36(mStr) }
    end
    for name, rec in pairs(Storage.RealmCharacters()) do
        local r = remoteChars[name]
        local rSeen, rMail = r and r.seen or 0, r and r.mailSeen or 0
        if (rec.seen or 0) > rSeen or (rec.mailSeen or 0) > rMail then
            sendCharacter(sender, name, rec)
        end
    end
    local remotePriceTs = from36(pTsStr)
    if Prices.BestScanTime() > remotePriceTs then
        sendPrices(sender)
    end
end

local function handleCharacter(sender, rest)
    local name, fCode, sStr, mStr, itemsStr, mailStr, profsStr = rest:match("^([^;]+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);(.*)$")
    if not name then return end
    local rec = {
        faction = factionFromCode(fCode),
        seen = from36(sStr),
        mailSeen = from36(mStr),
        items = decodeMap(itemsStr),
        mail = decodeMap(mailStr),
        professions = decodeProfs(profsStr),
    }
    if Storage.MergeRemote(name, rec) then
        lastSync = { time = time(), peer = sender }
        Core.Emit("SYNC_CHANGED")
    end
end

local function handlePrices(sender, rest)
    local tsStr, listStr = rest:match("^([^;]+);(.*)$")
    local ts = from36(tsStr)
    if ts <= 0 or not listStr or listStr == "" then return end
    local items, count = {}, 0
    for entry in listStr:gmatch("[^,]+") do
        local idStr, mStr, bStr = entry:match("^([^:]+):([^:]+):?(.*)$")
        local id, mkt = from36(idStr), from36(mStr)
        local minB = (bStr and bStr ~= "") and from36(bStr) or mkt
        if id > 0 and mkt > 0 then
            items[id] = { mkt, minB > 0 and minB or mkt }
            count = count + 1
        end
    end
    if count > 0 and Prices.MergeSynced(ts, sender, items) then
        lastSync = { time = time(), peer = sender }
        Core.Emit("SYNC_CHANGED")
    end
end

local function processPayload(sender, payload)
    local kind, rest = payload:match("^([^;]+);(.*)$")
    if kind == "D1" or kind == "D2" then
        handleDigest(sender, kind, rest)
    elseif kind == "C" then
        handleCharacter(sender, rest)
    elseif kind == "P" then
        handlePrices(sender, rest)
    elseif kind == "H" then
        if rest == factionCode(UnitFactionGroup("player")) then sendDigestTo(sender, "D1") end
    end
end

local function pruneInbox(now)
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
        local f = factionCode(UnitFactionGroup("player"))
        local hello = "H;" .. f
        if GetNumRaidMembers() > 0 then
            SendAddonMessage(PREFIX, hello, "RAID")
        elseif GetNumPartyMembers() > 0 then
            SendAddonMessage(PREFIX, hello, "PARTY")
        elseif IsInGuild and IsInGuild() then
            SendAddonMessage(PREFIX, hello, "GUILD")
        end
    end
    return sent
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

-- Lists selectable characters from target, party/raid, friends and guild so the player can add peers with 1 click.
function Sync.Candidates()
    if ShowFriends then ShowFriends() end
    if IsInGuild and IsInGuild() and GuildRoster then GuildRoster() end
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

local function scheduleAutoSync()
    local peers = peerTable()
    if not peers or next(peers) == nil then return end
    Core.Debounce("sync_auto", 3, function() Sync.Now(false) end)
end

Core.OnEvent("CHAT_MSG_ADDON", onAddonMessage)
Core.OnEvent("FRIENDLIST_UPDATE", scheduleAutoSync)
Core.OnEvent("GUILD_ROSTER_UPDATE", scheduleAutoSync)
Core.OnEvent("PARTY_MEMBERS_CHANGED", scheduleAutoSync)
Core.OnEvent("RAID_ROSTER_UPDATE", scheduleAutoSync)
Core.OnEvent("PLAYER_REGEN_ENABLED", function()
    if pausedForCombat then
        pausedForCombat = false
        if #outbox > 0 then scheduleDrain(0.5) end
    end
end)
Core.OnEvent("PLAYER_ENTERING_WORLD", function()
    Core.After(3, function()
        local peers = peerTable()
        if not peers or next(peers) == nil then return end
        if ShowFriends then ShowFriends() end
        if IsInGuild and IsInGuild() and GuildRoster then GuildRoster() end
        Sync.Now(false)
    end)
end)
Core.On("STORAGE_CHANGED", function()
    Core.Debounce("sync_push", 5, function() Sync.Now(false) end)
end)
