local _, PF = ...
local Core, Recipes, TradeSkill = PF.Core, PF.Engine.Recipes, PF.Game.TradeSkill
PF.Game.Audit = {}
local Audit = PF.Game.Audit

-- Passive in-game verifier for Warmane 3.3.5a. Makes zero extra server requests: it only compares what the game
-- already displays in open trade skill, trainer and merchant windows against PF.Data, and measures live skill-up
-- chances on non-grey crafts. Findings are stored in Core.account.audit for offline inspection.

local GAME_COLOR = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey" }
local MAX_ENTRIES = 200 -- cap stored audit tables so SavedVariables never grow unbounded

local function db()
    local store = Core.account and Core.account.audit
    if not store then return end
    store.checked = store.checked or { recipes = {}, trainers = {}, merchants = {} }
    store.checked.recipes = store.checked.recipes or {}
    store.checked.trainers = store.checked.trainers or {}
    store.checked.merchants = store.checked.merchants or {}
    return store
end

local function canStore(tbl, key)
    if tbl[key] ~= nil then return true end
    local n = 0
    for _ in pairs(tbl) do
        n = n + 1
        if n >= MAX_ENTRIES then return false end
    end
    return true
end

function Audit.Active()
    local store = db()
    return store ~= nil and store.enabled == true
end

function Audit.SetActive(on)
    local store = db()
    if store then store.enabled = on == true end
end

local function npcId(unit)
    local guid = UnitGUID(unit)
    return guid and tonumber(guid:sub(7, 12), 16) or nil
end

local function auditTradeSkill()
    local store = db()
    if not store or not TradeSkill.Current() or IsTradeSkillLinked() then return end
    local _, rank = GetTradeSkillLine()
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        local link = kind ~= "header" and GetTradeSkillRecipeLink(i)
        local id = link and tonumber(link:match("enchant:(%d+)"))
        if id then
            if canStore(store.checked.recipes, id) then store.checked.recipes[id] = true end
            if not PF.Data.recipes[id] then
                if canStore(store.recipes, id) then store.recipes[id] = { missing = true, name = name } end
            else
                local diff = nil
                local gameColor = GAME_COLOR[kind]
                local dataColor = Recipes.Color(id, rank)
                if gameColor and gameColor ~= dataColor then
                    diff = diff or {}
                    diff.color = { game = gameColor, data = dataColor, rank = rank }
                end
                if not Recipes.IsEnchant(id) then
                    local gmin, gmax = GetTradeSkillNumMade(i)
                    local dmin, dmax = Recipes.Made(id)
                    if gmin and (gmin ~= dmin or gmax ~= dmax) then
                        diff = diff or {}
                        diff.made = { game = { gmin, gmax }, data = { dmin, dmax } }
                    end
                end
                local n = GetTradeSkillNumReagents(i)
                if n and n > 0 then
                    local live, complete = {}, true
                    for j = 1, n do
                        local rlink = GetTradeSkillReagentItemLink(i, j)
                        local rid = rlink and tonumber(rlink:match("item:(%d+)"))
                        local _, _, count = GetTradeSkillReagentInfo(i, j)
                        if not rid or not count then complete = false; break end
                        live[rid] = (live[rid] or 0) + count
                    end
                    if complete then
                        local same, expected = true, {}
                        for rid, count in Recipes.Reagents(id) do
                            expected[rid] = count
                            if live[rid] ~= count then same = false end
                        end
                        for rid in pairs(live) do
                            if expected[rid] ~= live[rid] then same = false end
                        end
                        if not same then
                            diff = diff or {}
                            diff.reagents = { game = live, data = expected }
                        end
                    end
                end
                if diff and canStore(store.recipes, id) then
                    diff.name = name
                    store.recipes[id] = diff
                end
            end
        end
    end
end

local function auditTrainer()
    local store = db()
    local total = store and IsTradeskillTrainer() and GetNumTrainerServices() or 0
    if total == 0 then return end
    local id = npcId("npc") or UnitName("npc") or "unknown"
    local npcName = UnitName("npc")
    if canStore(store.checked.trainers, id) then store.checked.trainers[id] = npcName or true end
    local prev = store.trainers[id]
    local ranks = prev and prev.ranks or {}
    local found, services = false, 0
    for i = 1, total do
        local name, subtext, category = GetTrainerServiceInfo(i)
        if category ~= "header" then
            services = services + 1
            if IsTrainerServiceSkillStep(i) or (subtext and subtext ~= "") then
                local cost = GetTrainerServiceCost(i)
                local reqSkillName, reqSkill = GetTrainerServiceSkillReq(i)
                local reqLevel = GetTrainerServiceLevelReq(i)
                local key = (name or "") .. "|" .. (subtext or "")
                ranks[key] = {
                    name = name, subtext = subtext, cost = cost,
                    skillName = reqSkillName, skill = reqSkill, level = reqLevel,
                }
                found = true
            end
        end
    end
    if (found or prev) and canStore(store.trainers, id) then
        store.trainers[id] = { name = npcName, ranks = ranks, services = services, seen = time() }
    end
end

local function auditMerchant()
    local store = db()
    local total = store and GetMerchantNumItems() or 0
    if total == 0 then return end
    for i = 1, total do
        local link = GetMerchantItemLink(i)
        local item = link and tonumber(link:match("item:(%d+)"))
        local goods = item and PF.Data.goods[item]
        if goods then
            if canStore(store.checked.merchants, item) then store.checked.merchants[item] = true end
            local _, _, price, bundle, available, _, otherCurrency = GetMerchantItemInfo(i)
            if (otherCurrency or (available and available > 0) or bundle ~= goods[2] or (price and price > goods[1]))
                and canStore(store.merchants, item) then
                store.merchants[item] = {
                    npc = npcId("npc"), npcName = UnitName("npc"),
                    game = { price = price, bundle = bundle, available = available, currency = otherCurrency and true or false },
                    data = { price = goods[1], bundle = goods[2] },
                }
            end
        end
    end
end

-- Empirical skill-up rate tracker: records attempts and skill gains per difficulty bucket on non-grey crafts.
local lastCraft, spellNames, spellNamesLine
local function recipeBySpellName(line, spellName)
    if spellNamesLine ~= line then
        spellNames, spellNamesLine = {}, line
        for _, id in ipairs(Recipes.List(line)) do
            local name = GetSpellInfo(id)
            if name and not spellNames[name] then spellNames[name] = id end
        end
    end
    return spellNames[spellName]
end

local function recordCraft(unit, spellName)
    if unit ~= "player" or not Audit.Active() then return end
    local line = TradeSkill.Current()
    local state = line and TradeSkill.State(line)
    local store = state and db()
    if not store then return end
    local matched = recipeBySpellName(line, spellName)
    if not matched or not state.known[matched] then return end
    local color = Recipes.Color(matched, state.rank)
    if color == "grey" then return end
    local yellow, _, grey = Recipes.Thresholds(matched)
    local bucket = color == "orange" and "orange"
        or string.format("%s:%d", color, math.floor((grey - state.rank) * 10 / math.max(1, grey - yellow)))
    store.skillups[bucket] = store.skillups[bucket] or { attempts = 0, gains = 0, points = 0 }
    store.skillups[bucket].attempts = store.skillups[bucket].attempts + 1
    lastCraft = { line = line, rank = state.rank, bucket = bucket, at = GetTime() }
end

Core.On("TRADE_CHANGED", function(line)
    if not lastCraft or lastCraft.line ~= line or GetTime() - lastCraft.at > 2 then return end
    local state = TradeSkill.State(line)
    if state and state.rank > lastCraft.rank then
        local b = db().skillups[lastCraft.bucket]
        b.gains = b.gains + 1
        b.points = b.points + (state.rank - lastCraft.rank)
        lastCraft = nil
    end
end)

local function countKeys(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

function Audit.ScanNow()
    auditTradeSkill()
    auditTrainer()
    auditMerchant()
end

function Audit.Summary()
    local store = db() or {}
    local checked = store.checked or {}
    local attempts, gains, points = 0, 0, 0
    for _, b in pairs(store.skillups or {}) do
        attempts, gains, points = attempts + b.attempts, gains + b.gains, points + b.points
    end
    return {
        recipesChecked = countKeys(checked.recipes),
        recipes = countKeys(store.recipes),
        trainersChecked = countKeys(checked.trainers),
        trainers = countKeys(store.trainers),
        merchantsChecked = countKeys(checked.merchants),
        merchants = countKeys(store.merchants),
        attempts = attempts, gains = gains, points = points,
    }
end

function Audit.Clear()
    local store = db()
    if not store then return end
    wipe(store.recipes)
    wipe(store.trainers)
    wipe(store.merchants)
    wipe(store.skillups)
    wipe(store.checked.recipes)
    wipe(store.checked.trainers)
    wipe(store.checked.merchants)
end

Core.On("TRADE_OPENED", function() if Audit.Active() then auditTradeSkill() end end)
Core.OnEvent("TRADE_SKILL_UPDATE", function() if Audit.Active() then Core.Debounce("auditTrade", 0.2, auditTradeSkill) end end)
Core.OnEvent("TRAINER_SHOW", function() if Audit.Active() then auditTrainer() end end)
Core.OnEvent("TRAINER_UPDATE", function() if Audit.Active() then Core.Debounce("auditTrainer", 0.15, auditTrainer) end end)
Core.OnEvent("MERCHANT_SHOW", function() if Audit.Active() then auditMerchant() end end)
Core.OnEvent("MERCHANT_UPDATE", function() if Audit.Active() then Core.Debounce("auditMerchant", 0.15, auditMerchant) end end)
Core.OnEvent("UNIT_SPELLCAST_SUCCEEDED", recordCraft)
