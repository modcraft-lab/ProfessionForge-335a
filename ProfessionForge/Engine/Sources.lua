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
