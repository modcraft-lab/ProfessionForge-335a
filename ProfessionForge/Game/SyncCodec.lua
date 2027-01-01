local _, PF = ...
PF.Game.SyncCodec = {}
local Codec = PF.Game.SyncCodec

-- Text form of the synced data: base-36 numbers and "id:amount" lists keep a message within the 3.3.5a size limit.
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
local function from36(s) return tonumber(s or "", 36) or 0 end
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

local function encodeMap(map)
    local parts = {}
    for k, v in pairs(map or {}) do if v and v > 0 then table.insert(parts, to36(k) .. ":" .. to36(v)) end end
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

local function encodeSpecs(specs)
    local parts = {}
    for id, known in pairs(specs or {}) do
        if known then table.insert(parts, to36(id)) end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function decodeSpecs(text)
    local out = {}
    for idStr in (text or ""):gmatch("[^,]+") do
        local id = from36(idStr)
        if id > 0 then out[id] = true end
    end
    return out
end

local function encodeCooldowns(cds)
    local parts = {}
    for key, e in pairs(cds or {}) do
        if type(e) == "table" and e.recipe and e.line then
            local k = key == "transmute" and "T" or to36(tonumber(key) or e.recipe)
            table.insert(parts, table.concat({
                k, to36(e.recipe), to36(e.line), to36(e.readyAt or 0), to36(e.duration or 0),
            }, ":"))
        end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function decodeCooldowns(text)
    local out = {}
    for k, r, l, ra, dur in (text or ""):gmatch("([^,:]+):([^,:]+):([^,:]+):([^,:]+):([^,:]+)") do
        local recipe, line = from36(r), from36(l)
        if recipe > 0 and line > 0 then
            local key = k == "T" and "transmute" or from36(k)
            if key == "transmute" or (type(key) == "number" and key > 0) then
                out[key] = {
                    recipe = recipe, line = line,
                    group = key == "transmute" and "transmute" or recipe,
                    readyAt = from36(ra), duration = from36(dur),
                }
            end
        end
    end
    return out
end

Codec.To36 = to36
Codec.From36 = from36
Codec.FactionCode = factionCode
Codec.FactionFromCode = factionFromCode
Codec.SplitUtf8 = splitUtf8
Codec.EncodeMap = encodeMap
Codec.DecodeMap = decodeMap
Codec.EncodeProfs = encodeProfs
Codec.DecodeProfs = decodeProfs
Codec.EncodeSpecs = encodeSpecs
Codec.DecodeSpecs = decodeSpecs
Codec.EncodeCooldowns = encodeCooldowns
Codec.DecodeCooldowns = decodeCooldowns
