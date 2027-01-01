local _, PF = ...
local Core = PF.Core

local SCHEMA = 2

-- A profile holds everything on the settings page. Each character uses one; a new character starts with this one.
local FIRST = "Default"
local LOOK = { language = "auto", scale = 1, opacity = 1 }
local OPTIONS = {
    replaceWindow = true,  -- our window opens instead of the standard one
    bankCounts = true, mailCounts = true, altsCount = true, merchantCounts = true, -- places counted besides the bags
    craftReagents = true,  -- the queue crafts missing reagents first
    shopAtMerchant = true, shopAtBank = true, shopAtAuction = true, -- the shopping list opens by itself there
    merchantButton = true, -- a button in the merchant window buys what the queue needs
    auctionPrices = true,  -- the levelling plan takes prices from TradeSkillMaster or Auctionator when one is installed
    cooldownAlert = true,  -- notify in chat when a tracked profession cooldown finishes
    vendorHints = true,    -- show unlearned recipe badges on merchants, trainers and NPC tooltips
    mapPins = true,        -- show unlearned recipe pins on the world map
    planMode = "cheap",    -- levelling strategy: "cheap" (by market & availability) or "wowhead" (Wowhead 1-450 guide)
    planUseStock = false,  -- prioritize reagents already in bags and bank before buying
    planUseDE = false,     -- count expected disenchant value of crafted gear in the levelling plan
    marketTab = true,      -- show the Market & Profit analysis tab in the main window
    autoQueue = true,      -- the queue panel opens for a queue and closes at merchants, the bank, the mail and so on
    autoBuy = false,       -- spends money without a click
    autoTake = false,      -- takes items from the bank without a click
    number = "level",      -- shown before a recipe: "level" to use the product, "skill" of the recipe or "none"
}

function Core.Option(key) return Core.profile.options[key] end
function Core.SetOption(key, value)
    Core.profile.options[key] = value
    Core.Emit("OPTION_CHANGED", key)
end

-- Adds what a profile lacks: everything for a new one, new options for an old one.
local function complete(profile)
    profile.options = profile.options or {}
    for key, value in pairs(LOOK) do
        if profile[key] == nil then profile[key] = value end
    end
    for key, value in pairs(OPTIONS) do
        if profile.options[key] == nil then profile.options[key] = value end
    end
    if profile.options.planMode == "fast" then profile.options.planMode = "wowhead" end
    return profile
end

-- A profile may be gone: another character deleted it.
local function choose(name)
    local profiles = Core.account.profiles
    Core.char.profile = profiles[name] and name or FIRST
    profiles[Core.char.profile] = complete(profiles[Core.char.profile] or {})
    Core.profile = profiles[Core.char.profile]
end

function Core.UseProfile(name)
    choose(name)
    Core.Emit("PROFILE_CHANGED")
    Core.Emit("OPTION_CHANGED")
end

-- The first profile cannot be deleted, so there is always one.
function Core.IsFirstProfile() return Core.char.profile == FIRST end

function Core.Profiles()
    local names = {}
    for name in pairs(Core.account.profiles) do
        if name ~= FIRST then table.insert(names, name) end
    end
    table.sort(names)
    table.insert(names, 1, FIRST)
    return names
end

-- Starts as a copy of the current profile. Returns false when the name is empty or taken.
function Core.CreateProfile(name)
    name = name:match("^%s*(.-)%s*$")
    if name == "" or Core.account.profiles[name] then return false end
    local copy = { options = {} }
    for key in pairs(LOOK) do copy[key] = Core.profile[key] end
    for key in pairs(OPTIONS) do copy.options[key] = Core.profile.options[key] end
    Core.account.profiles[name] = copy
    Core.UseProfile(name)
    return true
end

function Core.ResetProfile()
    Core.account.profiles[Core.char.profile] = {}
    Core.UseProfile(Core.char.profile)
end

function Core.DeleteProfile()
    Core.account.profiles[Core.char.profile] = nil
    Core.UseProfile(FIRST)
end

-- Core.account is shared by all characters, Core.char belongs to this one, Core.profile is the profile it uses.
--   account = { schema, profiles = { [name] = { language = "auto" | "enUS" | "ruRU", scale, opacity, options } },
--              characters = { [realm] = { [name] = { faction, localAccount, remote, seen, mailSeen, items, mail, professions } } },
--              syncPeers = { [realm] = { [folded] = displayName } },
--              syncId = ID of this account, made once, syncAccounts = { [realm] = { [folded name] = ID of its account } },
--              syncPrices = { [faction-realm] = { scanTime, from, items = { [item] = { market, minBuyout, scanTime } },
--                             got = { [folded peer] = everything this peer scanned until then is here } } },
--              auctionatorScan = { [faction-realm] = scanTime },
--              audit = { enabled, recipes, trainers, merchants, skillups, checked } }
--   char    = { schema, profile, profession, position, shoppingPosition, shoppingSize, extra, planRouteW, queueShown,
--              tab = "craft" | "plan" | "specs", order = "group" | "skill" | "source", favourites, collapsed,
--              excluded = { [line] = { [spell] = true } }, chosen = { [line] = { { from, to, recipe }, ... } },
--              cooldowns = { [key] = { recipe, line, group, readyAt, duration, notified } },
--              queue = { { recipe, left }, ... }, trades = { [line] = { rank, max, known = { [spell] = true } } } }
function Core.LoadDatabase()
    ProfessionForgeDB = ProfessionForgeDB or {}
    ProfessionForgeCharDB = ProfessionForgeCharDB or {}
    local account, char = ProfessionForgeDB, ProfessionForgeCharDB
    account.schema, char.schema = SCHEMA, SCHEMA
    -- Schema 1 had one set of settings for everybody.
    account.profiles = account.profiles or { [FIRST] = { language = account.language, scale = account.scale, opacity = account.opacity, options = account.options } }
    account.language, account.scale, account.opacity, account.options = nil, nil, nil, nil
    account.characters = account.characters or {}
    account.syncPeers = account.syncPeers or {}
    account.syncId = account.syncId or ("%x%02x"):format(time(), math.random(0, 255))
    account.syncAccounts = account.syncAccounts or {}
    account.syncPrices = account.syncPrices or {}
    account.priceHistory = account.priceHistory or {}
    account.audit = account.audit or {
        enabled = false,
        recipes = {}, trainers = {}, merchants = {}, skillups = {},
        checked = { recipes = {}, trainers = {}, merchants = {} },
    }
    char.order, char.flat = char.order or char.flat and "skill" or "group", nil
    char.trades = char.trades or {}
    char.collapsed = char.collapsed or {}
    char.queue = char.queue or {}
    char.favourites = char.favourites or {}
    char.excluded = char.excluded or {}
    char.chosen = char.chosen or {}
    char.cooldowns = char.cooldowns or {}
    char.tab = char.tab or "queue"
    Core.account, Core.char = account, char
    choose(char.profile or FIRST)
end
