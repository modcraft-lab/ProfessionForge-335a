local _, PF = ...
PF.Game.DungeonLink = {}
local DungeonLink = PF.Game.DungeonLink

-- Loose-coupled optional integration with DungeonJourney (3.3.5a):
-- when DungeonJourney is installed, recipe drop/chest/quest rows in "Where to learn" can jump
-- directly to the corresponding dungeon & boss in DungeonJourney with one click.

local cache, cachedDj

local function djAddon()
    local dj = _G["DungeonJourney"]
    if type(dj) == "table" and type(dj.Data) == "table" and type(dj.UI) == "table"
        and (type(dj.UI.PrepareBoss) == "function" or type(dj.UI.Prepare) == "function") then
        return dj
    end
    return nil
end

local function buildIndex(dj)
    if cache and cachedDj == dj then return cache end
    local byNpc, byItem, byQuest = {}, {}, {}
    local data = dj.Data
    local companion = type(data.companion) == "table" and data.companion or {}
    local dungeons = type(data.dungeons) == "table" and data.dungeons or {}
    for key, comp in pairs(companion) do
        local bosses = type(comp) == "table" and comp.bosses or nil
        if type(bosses) == "table" then
            local dInfo = dungeons[key]
            local dName = dInfo and dInfo.name or key
            for bi, boss in ipairs(bosses) do
                if type(boss) == "table" then
                    if boss.npcID and boss.npcID > 0 and not byNpc[boss.npcID] then
                        byNpc[boss.npcID] = { key = key, bossIndex = bi, bossName = boss.name, dungeonName = dName }
                    end
                    if type(boss.lootByMode) == "table" then
                        for _, items in pairs(boss.lootByMode) do
                            if type(items) == "table" then
                                for _, loot in ipairs(items) do
                                    local itemID = type(loot) == "table" and loot.itemID or nil
                                    if itemID and not byItem[itemID] then
                                        byItem[itemID] = {
                                            key = key, bossIndex = not boss.trash and bi or nil,
                                            bossName = not boss.trash and boss.name or nil, dungeonName = dName,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if type(data.bossToDungeon) == "table" then
        for npcID, keys in pairs(data.bossToDungeon) do
            local key = type(keys) == "table" and keys[1] or nil
            if key and not byNpc[npcID] then
                local dInfo = dungeons[key]
                byNpc[npcID] = { key = key, dungeonName = dInfo and dInfo.name or key }
            end
        end
    end
    if type(data.quests) == "table" then
        for qid, q in pairs(data.quests) do
            if type(q) == "table" and q.dungeon and not byQuest[qid] then
                local dInfo = dungeons[q.dungeon]
                byQuest[qid] = { key = q.dungeon, dungeonName = dInfo and dInfo.name or q.dungeon }
            end
        end
    end
    cache, cachedDj = { byNpc = byNpc, byItem = byItem, byQuest = byQuest }, dj
    return cache
end

function DungeonLink.Available()
    return djAddon() ~= nil
end

function DungeonLink.ResetCache()
    cache, cachedDj = nil, nil
end

-- Finds the matching DungeonJourney dungeon & optional bossIndex for one PF.Engine.Sources entry.
function DungeonLink.Find(source)
    if not source then return nil end
    local dj = djAddon()
    if not dj then return nil end
    local idx = buildIndex(dj)
    if source.npc and idx.byNpc[source.npc] then return idx.byNpc[source.npc] end
    if source.item and (source.kind == "drop" or source.kind == "chest") and idx.byItem[source.item] then
        return idx.byItem[source.item]
    end
    if source.quest and idx.byQuest[source.quest] then return idx.byQuest[source.quest] end
    return nil
end

-- Opens DungeonJourney directly on the matched boss (or dungeon page when no specific bossIndex exists).
function DungeonLink.Open(source)
    local dj = djAddon()
    local match = dj and DungeonLink.Find(source) or nil
    if not match then return false end
    local ui = dj.UI
    if match.bossIndex and type(ui.PrepareBoss) == "function" then
        return (pcall(ui.PrepareBoss, ui, match.key, match.bossIndex))
    elseif type(ui.Prepare) == "function" then
        return (pcall(ui.Prepare, ui, match.key))
    end
    return false
end
