local _, PF = ...
local Core = PF.Core

local SCHEMA = 1

-- Switches the player can change on the settings page.
local OPTIONS = {
    replaceWindow = true,  -- our window opens instead of the standard one
    bankCounts = true, mailCounts = true, altsCount = true, -- places counted besides the bags
    craftReagents = true,  -- the queue crafts missing reagents first
    shopAtMerchant = true, shopAtBank = true, shopAtAuction = true, -- the shopping list opens by itself there
    autoBuy = false,       -- spends money without a click
    autoTake = false,      -- takes items from the bank without a click
}

function Core.Option(key) return Core.account.options[key] end
function Core.SetOption(key, value)
    Core.account.options[key] = value
    Core.Emit("OPTION_CHANGED", key)
end

-- Core.account is shared by all characters, Core.char belongs to this one.
--   account = { schema, language = "auto" | "enUS" | "ruRU", scale, opacity, options,
--              characters = { [realm] = { [name] = { faction, seen = time, mailSeen = time,
--                items = { [reagent] = amount in the bags and the bank }, mail = { [reagent] = amount } } } } }
--   char    = { schema, profession, position, shoppingPosition, order = "group" | "skill" | "source", favourites = { [spell] = true },
--              collapsed = { [group] = true },
--              queue = { { recipe, left }, ... },
--              trades = { [skill line] = { rank, max, known = { [spell] = true } } } }
function Core.LoadDatabase()
    ProfessionForgeDB = ProfessionForgeDB or {}
    ProfessionForgeCharDB = ProfessionForgeCharDB or {}
    local account, char = ProfessionForgeDB, ProfessionForgeCharDB
    account.schema, char.schema = SCHEMA, SCHEMA
    account.language = account.language or "auto"
    account.scale = account.scale or 1
    account.opacity = account.opacity or 1
    account.options = account.options or {}
    account.characters = account.characters or {}
    for key, value in pairs(OPTIONS) do
        if account.options[key] == nil then account.options[key] = value end
    end
    char.order, char.flat = char.order or char.flat and "skill" or "group", nil
    char.trades = char.trades or {}
    char.collapsed = char.collapsed or {}
    char.queue = char.queue or {}
    char.favourites = char.favourites or {}
    Core.account, Core.char = account, char
end
