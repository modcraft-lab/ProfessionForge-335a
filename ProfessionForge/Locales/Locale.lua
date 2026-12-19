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

-- Client names (GetItemInfo and others) are usable only when both languages match.
function Locales.MatchesClient()
    local client = GetLocale()
    return language == client or (language == "enUS" and client == "enGB")
end

-- kind: recipes, items, professions, tools, focuses. The second result is false for an English fallback.
function Locales.Name(kind, id)
    local name = Locales.names[language][kind][id]
    if name then return name, true end
    return Locales.names.enUS[kind][id], false
end

-- string.lower() in Lua 5.1 handles only ASCII. Also folds the letter yo into ye, as players type it.
local map = { ["\208\129"] = "\208\181", ["\209\145"] = "\208\181" }
for i = 144, 159 do map["\208" .. string.char(i)] = "\208" .. string.char(i + 32) end
for i = 160, 175 do map["\208" .. string.char(i)] = "\209" .. string.char(i - 32) end
function Locales.Lower(text)
    return (text:lower():gsub("[\208\209][\128-\191]", map))
end
