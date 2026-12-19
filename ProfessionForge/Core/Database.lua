local _, PF = ...
local Core = PF.Core

local SCHEMA = 1

-- Core.account is shared by all characters, Core.char belongs to this one.
--   account = { schema, language = "auto" | "enUS" | "ruRU", scale }
--   char    = { schema, profession, position, flat, collapsed = { [group] = true },
--              queue = { { recipe, left }, ... },
--              trades = { [skill line] = { rank, max, known = { [spell] = true } } } }
function Core.LoadDatabase()
    ProfessionForgeDB = ProfessionForgeDB or {}
    ProfessionForgeCharDB = ProfessionForgeCharDB or {}
    local account, char = ProfessionForgeDB, ProfessionForgeCharDB
    account.schema, char.schema = SCHEMA, SCHEMA
    account.language = account.language or "auto"
    account.scale = account.scale or 1
    char.trades = char.trades or {}
    char.collapsed = char.collapsed or {}
    char.queue = char.queue or {}
    Core.account, Core.char = account, char
end
