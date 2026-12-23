local _, PF = ...
local Core, Recipes, Sources = PF.Core, PF.Engine.Recipes, PF.Engine.Sources
local TradeSkill, Character = PF.Game.TradeSkill, PF.Game.Character
PF.Game.VendorHints = {}
local VendorHints = PF.Game.VendorHints

-- Detects unlearned recipes for the character's learned professions at open merchants, trainers,
-- hovered NPCs and outdoor/city world map zones. Makes zero extra server requests.

local merchantOpen, trainerOpen = false, false

function VendorHints.NpcId(unit)
    if not unit or not UnitExists(unit) or UnitIsPlayer(unit) or UnitPlayerControlled(unit) then return nil end
    local guid = UnitGUID(unit)
    return guid and tonumber(guid:sub(7, 12), 16) or nil
end

function VendorHints.MerchantOpen() return merchantOpen end
function VendorHints.TrainerOpen() return trainerOpen end

-- Unlearned recipes for `npcID` across learned professions whose known-recipe list has been scanned.
function VendorHints.ForNpc(npcID, requireScanned)
    local side = Character.Side()
    local all = Sources.NpcSources(npcID, side)
    if not all then return nil end
    local learned = TradeSkill.Learned()
    local list, learnable, hasLimited = {}, 0, false
    for _, src in ipairs(all) do
        local line = src.line
        if learned[line] and (not requireScanned or TradeSkill.State(line) ~= nil) then
            if not TradeSkill.Knows(src.recipe) and not Character.OwnedItem(src.recipe) then
                local missing = Sources.Missing(src, Character.ForProfession(line))
                local canLearn = missing == nil
                if canLearn then learnable = learnable + 1 end
                if src.limited then hasLimited = true end
                table.insert(list, {
                    recipe = src.recipe, line = line, kind = src.kind, item = src.item,
                    price = src.price, cost = src.cost, limited = src.limited, skill = src.skill or 0,
                    canLearn = canLearn, missing = missing,
                })
            end
        end
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b)
        if a.canLearn ~= b.canLearn then return a.canLearn end
        if a.skill ~= b.skill then return a.skill < b.skill end
        return a.recipe < b.recipe
    end)
    return { list = list, learnable = learnable, total = #list, limited = hasLimited }
end

-- Scans the currently open MerchantFrame for unlearned recipes of the player's learned professions.
function VendorHints.MerchantScan()
    local result = { bySlot = {}, list = {}, learnable = 0, total = 0 }
    if not merchantOpen then return result end
    local learned, seen = TradeSkill.Learned(), {}
    local side = Character.Side()
    for i = 1, GetMerchantNumItems() or 0 do
        local link = GetMerchantItemLink(i)
        local itemID = link and tonumber(link:match("item:(%d+)"))
        local recipes = itemID and Sources.PatternRecipes(itemID)
        if recipes then
            local _, _, price, _, available, usable, otherCurrency = GetMerchantItemInfo(i)
            local pat = PF.Data.patterns[itemID]
            for _, recipe in ipairs(recipes) do
                local line = Recipes.Profession(recipe)
                if line and learned[line] and not seen[recipe]
                    and not TradeSkill.Knows(recipe) and not Character.OwnedItem(recipe)
                    and (not pat or not pat.side or pat.side == side) then
                    seen[recipe] = true
                    local src = pat and {
                        skill = pat.skill or 0, level = pat.level or 0, spell = pat.spell,
                        faction = pat.faction, standing = pat.standing,
                    } or { skill = 0, level = 0 }
                    local missing = Sources.Missing(src, Character.ForProfession(line))
                    local canLearn = missing == nil and (usable and true or false)
                    local limited = available and available > 0 or false
                    local entry = {
                        slot = i, item = itemID, recipe = recipe, line = line,
                        price = not otherCurrency and price or 0, cost = otherCurrency and (pat and pat.cost) or nil,
                        limited = limited, available = available, skill = src.skill or 0,
                        canLearn = canLearn, missing = missing,
                    }
                    result.bySlot[i] = entry
                    table.insert(result.list, entry)
                    result.total = result.total + 1
                    if canLearn then result.learnable = result.learnable + 1 end
                    break
                end
            end
        end
    end
    table.sort(result.list, function(a, b)
        if a.canLearn ~= b.canLearn then return a.canLearn end
        if a.skill ~= b.skill then return a.skill < b.skill end
        return a.recipe < b.recipe
    end)
    return result
end

-- Scans the currently open tradeskill trainer via live trainer services + PF.Data matching.
function VendorHints.TrainerScan()
    local result = { available = 0, unavailable = 0, total = 0, list = {}, line = nil, firstRecipe = nil }
    if not trainerOpen or not IsTradeskillTrainer() then return result end
    for i = 1, GetNumTrainerServices() or 0 do
        local _, _, category = GetTrainerServiceInfo(i)
        if category ~= "header" and not IsTrainerServiceSkillStep(i) then
            if category == "available" then
                result.available = result.available + 1
            elseif category == "unavailable" then
                result.unavailable = result.unavailable + 1
            end
        end
    end
    local npcID = VendorHints.NpcId("npc")
    local npcInfo = npcID and VendorHints.ForNpc(npcID, false) or nil
    if npcInfo then
        result.list = npcInfo.list
        result.line = npcInfo.list[1] and npcInfo.list[1].line or nil
        result.firstRecipe = npcInfo.list[1] and npcInfo.list[1].recipe or nil
    end
    result.total = result.available + result.unavailable
    return result
end

-- Grouped world map pins for `mapFile` (GetMapInfo() string -> WorldMapArea.dbc place ID).
-- Shows only NPCs with unlearned recipes for learned professions that have been scanned at least once.
function VendorHints.ZonePins(mapFile)
    local placeID = mapFile and PF.Data.mapFiles and PF.Data.mapFiles[mapFile]
    if not placeID then return {} end
    local npcs = Sources.ZoneNpcs(placeID, Character.Side())
    if not npcs then return {} end
    local groups = {}
    for _, spot in ipairs(npcs) do
        local info = VendorHints.ForNpc(spot.npc, true)
        if info and info.total > 0 then
            local target
            for _, g in ipairs(groups) do
                if math.abs(g.x - spot.x) <= 0.85 and math.abs(g.y - spot.y) <= 0.85 then
                    target = g
                    break
                end
            end
            if not target then
                target = {
                    x = spot.x, y = spot.y,
                    learnable = 0, total = 0, limited = false,
                    firstLine = info.list[1].line, firstRecipe = info.list[1].recipe,
                    npcs = {},
                }
                table.insert(groups, target)
            end
            table.insert(target.npcs, { npc = spot.npc, list = info.list, learnable = info.learnable, total = info.total })
            target.learnable = target.learnable + info.learnable
            target.total = target.total + info.total
            if info.limited then target.limited = true end
            if info.learnable > 0 and target.firstLearnable ~= true then
                target.firstLine = info.list[1].line
                target.firstRecipe = info.list[1].recipe
                target.firstLearnable = true
            end
        end
    end
    table.sort(groups, function(a, b)
        local al, bl = a.learnable > 0 and 1 or 0, b.learnable > 0 and 1 or 0
        if al ~= bl then return al < bl end -- learnable pins draw last (on top)
        return a.npcs[1].npc < b.npcs[1].npc
    end)
    return groups
end

local function emit() Core.Emit("VENDOR_HINTS_CHANGED") end
Core.OnEvent("MERCHANT_SHOW", function() merchantOpen = true; emit() end)
Core.OnEvent("MERCHANT_UPDATE", function() if merchantOpen then Core.Debounce("vhMerch", 0.05, emit) end end)
Core.OnEvent("MERCHANT_CLOSED", function() merchantOpen = false; emit() end)
Core.OnEvent("TRAINER_SHOW", function() trainerOpen = true; emit() end)
Core.OnEvent("TRAINER_UPDATE", function() if trainerOpen then Core.Debounce("vhTrain", 0.05, emit) end end)
Core.OnEvent("TRAINER_CLOSED", function() trainerOpen = false; emit() end)
for _, msg in ipairs({ "TRADE_CHANGED", "BAGS_CHANGED", "CHARACTER_CHANGED", "OPTION_CHANGED" }) do
    Core.On(msg, function() if merchantOpen or trainerOpen then emit() end end)
end
