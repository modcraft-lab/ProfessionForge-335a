local _, PF = ...
local data = PF.Data
PF.Engine.Sources = {}
local Sources = PF.Engine.Sources

-- Every kind of source, the easiest to reach first. The number also sorts the groups of the list.
local KINDS = { "auto", "trainer", "vendor", "talk", "read", "quest", "crafted", "discovery", "drop", "chest", "container", "world", "otherside", "unused", "none" }
local RANK = {}
for i, kind in ipairs(KINDS) do RANK[kind] = i end
function Sources.Rank(kind) return RANK[kind] end
function Sources.KindAt(rank) return KINDS[rank] end

-- Adds where an NPC or an object stands, plus its reputation faction (if Neutral is needed to talk) and holiday event.
local function put(fields, at, friendly)
    fields.place, fields.x, fields.y, fields.more = at[1] or nil, at[2] or nil, at[3] or nil, at[5]
    if friendly and at[6] then fields.npcFaction = at[6] end
    if at[7] and not fields.event then fields.event = at[7] end
    return fields
end

local function serves(npcSide, side) return not npcSide or npcSide == side end

-- All ways to learn a recipe for a character of this side, as { kind, ... } with the fields that apply:
--   item: the recipe item; skill, level, spell, faction, standing, npcFaction: what is needed; price in copper, cost, limited;
--   npc, object, container or quest: who has it; place, x, y, more places; chance in percent; from, to: levels of a world drop;
--   recipe: what to know for a discovery, or what makes the recipe item; achievement; questDone: to complete first;
--   starter: the item that starts a quest; event: seasonal holiday ID.
-- closed is true when a source exists, but only for the other side.
function Sources.Of(recipe, side)
    local out, closed = {}, false
    local needs -- of the source being read
    local function add(kind, fields)
        fields.kind = kind
        local skill = math.max(fields.skill or 0, needs.skill or 0) -- a quest and its reward may both ask for skill
        local event = fields.event or needs.event
        for key, value in pairs(needs) do fields[key] = value end
        fields.skill = skill
        fields.event = event
        table.insert(out, fields)
    end
    local function owner(kind, field, id, fields)
        local at = (field == "object" and data.objects or data.npcs)[id]
        fields = fields or {}
        fields[field] = id
        put(fields, at, field == "npc")
        if serves(at[4], side) then add(kind, fields) else closed = true end
    end
    local function quest(id)
        local q = data.quests[id]
        if not serves(q.side, side) then
            closed = true
            return
        end
        local fields = { quest = id, npc = q.npc, object = q.object, starter = q.item, questLevel = q.level, skill = q.skill, event = q.event }
        add("quest", put(fields, q.npc and data.npcs[q.npc] or data.objects[q.object] or {}, q.npc ~= nil))
    end
    local function item(id)
        local pattern = data.patterns[id]
        if not serves(pattern.side, side) then
            closed = true
            return
        end
        needs = { item = id, skill = pattern.skill, level = pattern.level, spell = pattern.spell, faction = pattern.faction, standing = pattern.standing, event = pattern.event }
        local limited = {}
        for _, npc in ipairs(pattern.limited or {}) do limited[npc] = true end
        for _, npc in ipairs(pattern.vendors or {}) do
            owner("vendor", "npc", npc, { price = pattern.price, cost = pattern.cost, limited = limited[npc] })
        end
        for _, by in ipairs(pattern.crafted or {}) do add("crafted", { recipe = by }) end
        -- A hostile creature has a side too, and that does not matter for a drop.
        for _, drop in ipairs(pattern.drops or {}) do add("drop", put({ npc = drop[1], chance = drop[2] }, data.npcs[drop[1]], false)) end
        for _, chest in ipairs(pattern.chests or {}) do owner("chest", "object", chest[1], { chance = chest[2] }) end
        for _, box in ipairs(pattern.containers or {}) do add("container", { container = box[1], chance = box[2] }) end
        if pattern.world then add("world", { from = pattern.world[1], to = pattern.world[2] }) end
        for _, q in ipairs(pattern.quests or {}) do quest(q) end
    end

    for _, source in ipairs(data.sources[recipe]) do
        local kind, id = source[1], source[2]
        needs = {}
        if kind == "trainer" then
            needs = { price = source[3], skill = source[4], level = source[5], spell = source[6] }
            for _, npc in ipairs(data.trainers[id]) do owner("trainer", "npc", npc) end
        elseif kind == "quest" then
            quest(id)
        elseif kind == "discovery" then
            add("discovery", { recipe = id > 0 and id or nil })
        elseif kind == "auto" then
            add("auto", {})
        elseif kind == "unused" then
            add("unused", {})
        elseif kind == "gossip" then
            needs = { skill = id.skill, spell = id.spell, achievement = id.achievement, questDone = id.quest }
            if serves(id.side, side) then owner(id.npc and "talk" or "read", id.npc and "npc" or "object", id.npc or id.object) else closed = true end
        else
            item(id)
        end
    end
    return out, closed
end

-- The easiest kind of source, "otherside" when only the other side has one, "none" when nothing is known.
local kinds = {}
function Sources.Kind(recipe, side)
    local known = kinds[side] or {}
    kinds[side] = known
    if not known[recipe] then
        local list, closed = Sources.Of(recipe, side)
        local best = closed and "otherside" or "none"
        for _, source in ipairs(list) do
            if RANK[source.kind] < RANK[best] then best = source.kind end
        end
        known[recipe] = best
    end
    return known[recipe]
end

-- The first thing a character lacks for a source: "skill", "level", "spell", "standing", "quest" or "achievement"; nil when nothing is missing.
-- who = { rank, level, Standing = function(faction), Knows = function(spell), Achieved = function(achievement), CompletedQuest = function(quest) }
function Sources.Missing(source, who)
    if (source.skill or 0) > who.rank then return "skill" end
    if math.max(source.level or 0, source.questLevel or 0) > who.level then return "level" end
    if source.spell and not who.Knows(source.spell) then return "spell" end
    if source.faction and who.Standing(source.faction) < source.standing then return "standing" end
    if source.npcFaction and who.Standing and who.Standing(source.npcFaction) < 3 then return "standing" end
    if source.questDone and who.CompletedQuest and not who.CompletedQuest(source.questDone) then return "quest" end
    if source.achievement and not who.Achieved(source.achievement) then return "achievement" end
end

-- Sources that need no luck: going there is enough.
local SURE = { trainer = true, vendor = true, talk = true, read = true, quest = true }
function Sources.CanLearn(recipe, side, who)
    if not SURE[Sources.Kind(recipe, side)] then return false end
    for _, source in ipairs((Sources.Of(recipe, side))) do
        if SURE[source.kind] and not Sources.Missing(source, who) then return true end
    end
    return false
end

-- Reverse index: recipe pattern itemID -> { recipeID, ... } (for fast merchant scanning).
local patternRecipes
function Sources.PatternRecipes(itemID)
    if not patternRecipes then
        patternRecipes = {}
        for recipe, list in pairs(data.sources) do
            for _, src in ipairs(list) do
                if src[1] == "item" then
                    local id = src[2]
                    patternRecipes[id] = patternRecipes[id] or {}
                    table.insert(patternRecipes[id], recipe)
                end
            end
        end
        for _, list in pairs(patternRecipes) do table.sort(list) end
    end
    return patternRecipes[itemID]
end

-- Reverse index per faction side:
--   npcSources[side][npcID] = { { recipe, line, kind, item, price, cost, limited, skill, level, spell, faction, standing, npcFaction, event }, ... }
--   zoneNpcs[side][placeID] = { { npc, x, y, sources = ... }, ... }
local npcCache, zoneCache = {}, {}
local function ensureNpcIndex(side)
    if npcCache[side] then return npcCache[side], zoneCache[side] end
    local byNpc, byZone, seenKey = {}, {}, {}
    local Recipes = PF.Engine.Recipes
    local function addEntry(npc, entry)
        local k = npc .. ":" .. entry.recipe .. ":" .. entry.kind
        if seenKey[k] then return end
        seenKey[k] = true
        byNpc[npc] = byNpc[npc] or {}
        table.insert(byNpc[npc], entry)
    end
    for recipe, list in pairs(data.sources) do
        local line = Recipes.Profession(recipe)
        if line then
            for _, src in ipairs(list) do
                if src[1] == "trainer" then
                    local npcs = data.trainers[src[2]] or {}
                    for _, npc in ipairs(npcs) do
                        local at = data.npcs[npc]
                        if at and serves(at[4], side) then
                            addEntry(npc, {
                                recipe = recipe, line = line, kind = "trainer",
                                price = src[3], skill = src[4] or 0, level = src[5] or 0, spell = src[6],
                                npc = npc, npcFaction = at[6], event = at[7],
                            })
                        end
                    end
                elseif src[1] == "item" then
                    local itemID = src[2]
                    local pat = data.patterns[itemID]
                    if pat and pat.vendors and serves(pat.side, side) then
                        local lim = {}
                        for _, ln in ipairs(pat.limited or {}) do lim[ln] = true end
                        for _, npc in ipairs(pat.vendors) do
                            local at = data.npcs[npc]
                            if at and serves(at[4], side) then
                                addEntry(npc, {
                                    recipe = recipe, line = line, kind = "vendor", item = itemID,
                                    price = pat.price, cost = pat.cost, limited = lim[npc] or nil,
                                    skill = pat.skill or 0, level = pat.level or 0, spell = pat.spell,
                                    faction = pat.faction, standing = pat.standing,
                                    npc = npc, npcFaction = at[6], event = pat.event or at[7],
                                })
                            end
                        end
                    end
                end
            end
        end
    end
    for npc, entries in pairs(byNpc) do
        table.sort(entries, function(a, b)
            if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) < (b.skill or 0) end
            return a.recipe < b.recipe
        end)
        local at = data.npcs[npc]
        if at and at[1] and at[1] > 0 and at[2] and at[3] then
            byZone[at[1]] = byZone[at[1]] or {}
            table.insert(byZone[at[1]], { npc = npc, x = at[2], y = at[3], sources = entries })
        end
    end
    for _, list in pairs(byZone) do
        table.sort(list, function(a, b) return a.npc < b.npc end)
    end
    npcCache[side], zoneCache[side] = byNpc, byZone
    return byNpc, byZone
end

-- Minimum skill required to learn `recipe` from any obtainable source, and true when taught automatically or by a
-- non-specialized trainer (so any character with that profession skill can learn and cast it without hunting a pattern).
local minSkills, trainerFlags
function Sources.MinSkill(recipe)
    if not minSkills then
        minSkills, trainerFlags = {}, {}
        for id, list in pairs(data.sources) do
            local best, trainer = nil, false
            for _, src in ipairs(list) do
                local kind, arg = src[1], src[2]
                local sk
                if kind == "auto" then
                    sk, trainer = 1, true
                elseif kind == "trainer" then
                    sk = math.max(1, src[4] or 1)
                    if not src[6] then trainer = true end
                elseif kind == "item" then
                    local pat = data.patterns[arg]
                    if pat then sk = math.max(1, pat.skill or 1) end
                elseif kind == "quest" then
                    local q = data.quests[arg]
                    if q then sk = math.max(1, q.skill or 1) end
                elseif kind == "gossip" then
                    sk = math.max(1, arg and arg.skill or 1)
                elseif kind == "discovery" then
                    sk = math.max(1, (PF.Engine.Recipes.Thresholds(id)))
                end
                if sk and (not best or sk < best) then best = sk end
            end
            if best then
                minSkills[id], trainerFlags[id] = best, trainer
            end
        end
    end
    return minSkills[recipe], trainerFlags[recipe] or false
end

function Sources.NpcSources(npcID, side)
    if not npcID or not side then return nil end
    local byNpc = ensureNpcIndex(side)
    return byNpc[npcID]
end

function Sources.ZoneNpcs(placeID, side)
    if not placeID or not side then return nil end
    local _, byZone = ensureNpcIndex(side)
    return byZone[placeID]
end
