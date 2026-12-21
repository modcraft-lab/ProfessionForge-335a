local _, PF = ...
PF.Locales = { strings = {}, names = {} }
local Locales = PF.Locales

local language = "enUS"

-- The English text is the key, so a missing translation still reads correctly.
PF.L = setmetatable({}, { __index = function(_, key)
    local strings = Locales.strings[language]
    return strings and strings[key] or key
end })

-- choice: "auto", "enUS" or "ruRU". Russian tables exist only on a Russian client.
function Locales.SetLanguage(choice)
    local wanted = choice == "auto" and GetLocale() or choice
    language = Locales.names[wanted] and wanted or "enUS"
end

function Locales.Language() return language end

-- Client names (GetItemInfo and others) are usable only when both languages match.
function Locales.MatchesClient()
    local client = GetLocale()
    return language == client or (language == "enUS" and client == "enGB")
end

-- kind: a key of the tables in *_Names.lua, such as recipes, items or npcs. English stands in for a missing translation.
function Locales.Name(kind, id) return Locales.names[language][kind][id] or Locales.names.enUS[kind][id] end

-- Name in the client's own language, used for auction house searches when the addon UI is switched to English on ruRU.
function Locales.ClientName(kind, id)
    local client = Locales.names[GetLocale()]
    return client and client[kind][id] or Locales.names.enUS[kind][id]
end

-- string.lower() in Lua 5.1 handles only ASCII. Also folds the letter yo into ye, as players type it.
local map = { ["\208\129"] = "\208\181", ["\209\145"] = "\208\181" }
for i = 144, 159 do map["\208" .. string.char(i)] = "\208" .. string.char(i + 32) end
for i = 160, 175 do map["\208" .. string.char(i)] = "\209" .. string.char(i - 32) end
function Locales.Lower(text)
    return (text:lower():gsub("[\208\209][\128-\191]", map))
end
