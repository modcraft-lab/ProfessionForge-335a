local _, PF = ...
PF.Engine.Specs = {}
local Specs = PF.Engine.Specs

-- Race and class bitmasks match AzerothCore AllowableRaces / AllowableClasses (3.3.5a).
local RACE_MASK = {
    Human = 1, Orc = 2, Dwarf = 4, NightElf = 8, Scourge = 16,
    Tauren = 32, Gnome = 64, Troll = 128, BloodElf = 512, Draenei = 1024,
}
local CLASS_MASK = {
    WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16,
    DEATHKNIGHT = 32, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024,
}

local function hasBit(mask, bitValue)
    return bitValue ~= nil and math.floor(mask / bitValue) % 2 == 1
end

-- Professions that have specializations, sorted by skill line ID.
local profList
function Specs.Professions()
    if not profList then
        profList = {}
        for line in pairs(PF.Data.specs) do table.insert(profList, line) end
        table.sort(profList)
    end
    return profList
end

function Specs.List(line) return PF.Data.specs[line] end

local byId, recipeSet
local function buildIndex()
    if byId then return end
    byId, recipeSet = {}, {}
    for line, list in pairs(PF.Data.specs) do
        for _, spec in ipairs(list) do
            byId[spec.id] = { line = line, spec = spec }
            local set = {}
            for _, rid in ipairs(spec.recipes or {}) do set[rid] = true end
            recipeSet[spec.id] = set
        end
    end
end

function Specs.ById(specId)
    buildIndex()
    return byId[specId]
end

function Specs.HasRecipe(specId, recipeId)
    buildIndex()
    return recipeSet[specId] and recipeSet[specId][recipeId] or false
end

-- Returns mainSpec, subSpec currently known by the character for a profession.
function Specs.Active(line, knows)
    local list = PF.Data.specs[line]
    if not list then return end
    local main, sub
    for _, spec in ipairs(list) do
        if knows(spec.id) then
            if spec.parent then sub = spec else main = spec end
        end
    end
    return main, sub
end

-- Returns a competing specialization ID the character already knows in the same tier (same profession and parent).
function Specs.Competing(line, spec, knows)
    for _, other in ipairs(PF.Data.specs[line] or {}) do
        if other.id ~= spec.id and other.parent == spec.parent and knows(other.id) then
            return other.id
        end
    end
end

-- Unlearn fee in copper, resolved by character level for tiered professions (<=50 / 51-65 / 66+).
function Specs.UnlearnCost(spec, level)
    local fees = spec.unlearn
    if not fees or #fees == 0 then return 0 end
    if #fees == 1 then return fees[1] end
    level = level or 80
    if level <= 50 then return fees[1] end
    if level <= 65 then return fees[2] end
    return fees[3]
end

-- NPCs or world object where a specialization is unlearned / switched, filtered to the character's side.
function Specs.SwitchWhere(spec, side)
    local out = {}
    for _, npc in ipairs(spec.switchNpcs or {}) do
        local at = PF.Data.npcs[npc]
        if not at or not at[4] or not side or at[4] == side then
            table.insert(out, { kind = "npc", id = npc })
        end
    end
    if spec.switchObject then table.insert(out, { kind = "object", id = spec.switchObject }) end
    return out
end

local function matchesCharacter(q, who)
    if q.side and who.side and q.side ~= who.side then return false end
    if q.races and who.race and not hasBit(q.races, RACE_MASK[who.race]) then return false end
    if q.classes and who.class and not hasBit(q.classes, CLASS_MASK[who.class]) then return false end
    if q.maxLevel and who.level and who.level > q.maxLevel then return false end
    return true
end

local function sideGivers(q, side)
    local out = {}
    for _, npc in ipairs(q.givers or {}) do
        local at = PF.Data.npcs[npc]
        if not at or not at[4] or not side or at[4] == side then table.insert(out, npc) end
    end
    return out
end

-- Evaluates every step of a specialization's quest chain against all 12 AzerothCore availability rules + spells.
-- who = { side, race, class, level, rank, Knows, CompletedQuest, InQuestLog, Standing, HasItem }
function Specs.Chain(line, spec, who)
    local out, competing = {}, Specs.Competing(line, spec, who.Knows)
    local knowsThis = who.Knows(spec.id)
    for _, group in ipairs(spec.steps or {}) do
        local matching, givers, seenGiver = {}, {}, {}
        for _, qid in ipairs(group) do
            local q = PF.Data.specQuests[qid]
            if q and matchesCharacter(q, who) then
                table.insert(matching, { id = qid, q = q })
                for _, npc in ipairs(sideGivers(q, who.side)) do
                    if not seenGiver[npc] then seenGiver[npc] = true; table.insert(givers, npc) end
                end
            end
        end
        if #matching > 0 then
            local lead = matching[1]
            local q = lead.q
            local status, missing = nil, {}
            for _, m in ipairs(matching) do
                if who.CompletedQuest(m.id) then status = "done"; lead = m; break end
            end
            if not status then
                for _, m in ipairs(matching) do
                    if who.InQuestLog(m.id) then status = "active"; lead = m; break end
                end
            end
            if not status then
                if q.skill and (who.rank or 0) < q.skill[2] then
                    table.insert(missing, { kind = "skill", need = q.skill[2] })
                end
                if q.minLevel and (who.level or 0) < q.minLevel then
                    table.insert(missing, { kind = "level", need = q.minLevel })
                end
                if q.prev and #q.prev > 0 then
                    local ok, preferred = false, nil
                    for _, pid in ipairs(q.prev) do
                        if who.CompletedQuest(pid) then ok = true; break end
                        local pq = PF.Data.specQuests[pid]
                        if not preferred and (not pq or matchesCharacter(pq, who)) then preferred = pid end
                    end
                    if not ok then table.insert(missing, { kind = "prev", quest = preferred or q.prev[1] }) end
                end
                for _, spell in ipairs(q.needsSpell or {}) do
                    if not who.Knows(spell) then table.insert(missing, { kind = "spell", spell = spell }) end
                end
                if competing and not knowsThis then
                    table.insert(missing, { kind = "otherSpec", spell = competing })
                end
                if q.exclusive and #q.exclusive > 0 and not knowsThis and not competing then
                    for _, eid in ipairs(q.exclusive) do
                        if who.CompletedQuest(eid) or who.InQuestLog(eid) then
                            -- Another quest in this exclusive group was taken/completed (e.g. another branch's breadcrumb).
                            local sameStep = false
                            for _, m in ipairs(matching) do if m.id == eid then sameStep = true end end
                            if not sameStep then
                                table.insert(missing, { kind = "exclusive", quest = eid })
                                break
                            end
                        end
                    end
                end
                if q.minRep and who.Standing(q.minRep[1]) < q.minRep[2] then
                    table.insert(missing, { kind = "rep", faction = q.minRep[1], value = q.minRep[2] })
                end
                if #givers > 0 then
                    local friendly, hostileFaction = false, nil
                    for _, npc in ipairs(givers) do
                        local at = PF.Data.npcs[npc]
                        if not at or not at[6] or who.Standing(at[6]) >= 3 then
                            friendly = true; break
                        else
                            hostileFaction = at[6]
                        end
                    end
                    if not friendly and hostileFaction then
                        table.insert(missing, { kind = "npcFaction", faction = hostileFaction })
                    end
                end
                for _, item in ipairs(q.needsItem or {}) do
                    if not (who.HasItem and who.HasItem(item)) then table.insert(missing, { kind = "item", item = item }) end
                end
                status = #missing == 0 and "available" or "locked"
            end
            table.insert(out, {
                id = lead.id, status = status, missing = missing,
                givers = givers, items = lead.q.items or {},
                skill = lead.q.skill and lead.q.skill[2] or 0,
                level = lead.q.minLevel or 0,
            })
        end
    end
    return out
end
