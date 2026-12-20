local _, PF = ...
local data = PF.Data
PF.Engine.Sources = {}
local Sources = PF.Engine.Sources

-- Every kind of source, the easiest to reach first. The number also sorts the groups of the list.
local KINDS = { "auto", "trainer", "vendor", "quest", "discovery", "drop", "chest", "container", "world", "otherside", "none" }
local RANK = {}
for i, kind in ipairs(KINDS) do RANK[kind] = i end
function Sources.Rank(kind) return RANK[kind] end
function Sources.KindAt(rank) return KINDS[rank] end

-- Adds where an NPC or an object stands.
local function put(fields, at)
    fields.place, fields.x, fields.y, fields.more = at[1] or nil, at[2] or nil, at[3] or nil, at[5]
    return fields
end

local function serves(npcSide, side) return not npcSide or npcSide == side end

-- All ways to learn a recipe for a character of this side, as { kind, ... } with the fields that apply:
--   item: the recipe item; skill, level, spell, faction, standing: what is needed; price in copper, cost, limited;
--   npc, object, container or quest: who has it; place, x, y, more places; chance in percent; from, to: levels of a world drop;
--   recipe: what to know for a discovery.
-- closed is true when a source exists, but only for the other side.
function Sources.Of(recipe, side)
    local out, closed = {}, false
    local needs -- of the source being read
    local function add(kind, fields)
        fields.kind = kind
        for key, value in pairs(needs) do fields[key] = value end
        table.insert(out, fields)
    end
    local function owner(kind, field, id, fields)
        local at = (field == "object" and data.objects or data.npcs)[id]
        fields = fields or {}
        fields[field] = id
        put(fields, at)
        if serves(at[4], side) then add(kind, fields) else closed = true end
    end
    local function quest(id)
        local q = data.quests[id]
        if not serves(q.side, side) then
            closed = true
            return
        end
        local at = q.npc and data.npcs[q.npc] or data.objects[q.object]
        add("quest", put({ quest = id, npc = q.npc, object = q.object, questLevel = q.level }, at))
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
        else
            local item = data.patterns[id]
            if serves(item.side, side) then
                needs = { item = id, skill = item.skill, level = item.level, spell = item.spell, faction = item.faction, standing = item.standing }
                for _, npc in ipairs(item.vendors or {}) do
                    owner("vendor", "npc", npc, { price = item.price, cost = item.cost, limited = item.limited })
                end
                for _, q in ipairs(item.quests or {}) do quest(q) end
                -- A hostile creature has a side too, and that does not matter for a drop.
                for _, drop in ipairs(item.drops or {}) do
                    add("drop", put({ npc = drop[1], chance = drop[2] }, data.npcs[drop[1]]))
                end
                for _, chest in ipairs(item.chests or {}) do owner("chest", "object", chest[1], { chance = chest[2] }) end
                for _, box in ipairs(item.containers or {}) do add("container", { container = box[1], chance = box[2] }) end
                if item.world then add("world", { from = item.world[1], to = item.world[2] }) end
            else
                closed = true
            end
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

-- The first thing a character lacks for a source: "skill", "level", "spell" or "standing"; nil when nothing is missing.
-- who = { rank, level, Standing = function(faction), Knows = function(spell) }
function Sources.Missing(source, who)
    if (source.skill or 0) > who.rank then return "skill" end
    if math.max(source.level or 0, source.questLevel or 0) > who.level then return "level" end
    if source.spell and not who.Knows(source.spell) then return "spell" end
    if source.faction and who.Standing(source.faction) < source.standing then return "standing" end
end

-- Sources that need no luck: going there is enough.
local SURE = { trainer = true, vendor = true, quest = true }
function Sources.CanLearn(recipe, side, who)
    if not SURE[Sources.Kind(recipe, side)] then return false end
    for _, source in ipairs((Sources.Of(recipe, side))) do
        if SURE[source.kind] and not Sources.Missing(source, who) then return true end
    end
    return false
end
