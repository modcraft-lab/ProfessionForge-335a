local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Levelling = {}
local Levelling = PF.Engine.Levelling

local RANK_SIZE = 75            -- each rank of a profession raises the maximum skill by this much
local EFFORT = 1500             -- copper (15s) a craft costs in time & AH liquidity, stopping 100-craft green gambles
local GREEN_GUARD = 15000       -- quadratic penalty past 4 crafts/point (<25% chance) so market mode avoids deep green
local GUIDE_CRAFT = 25000       -- copper/craft when bridging an excluded Wowhead step so orange/yellow wins
local GUIDE_GREEN = 150000      -- heavy green penalty when bridging an excluded Wowhead step
local RARE_PENALTY = 120000     -- penalty per scarce reagent when bridging in Wowhead mode
local SWITCH_EFFORT = 500       -- small hysteresis (5s) in Market mode to avoid 1-point hopping
local GUIDE_SWITCH = 35000      -- stronger hysteresis (3.5g) when bridging an excluded Wowhead step
local GUESS_PENALTY = 100000    -- virtual 10g penalty per craft when auction data exists but a reagent is absent from AH
local SPECIAL_PENALTY = 5000000 -- virtual copper penalty (500g) so gold recipes beat token/award ones whenever available
local FOCUS_PENALTY = 5000000   -- virtual 500g penalty on remote crafting stations (focus > 4: Moonwell, Black Anvil, etc.)
local SELL_FIELD = 8            -- field of PF.Data.items: merchant sell price in copper

-- Verified WotLK 1-450 Wowhead guide progressions (recipe IDs and upper skill bounds only; no guide text copied).
-- Craftable profession tools (Runed Rods, Arclight Spanner, Gyromatic Micro-Adjustor) are inserted automatically.
local GUIDES = {
    [171] = { slug = "alchemy", steps = { {60,2330}, {110,2337}, {140,3447}, {155,7845}, {185,7181}, {210,11449}, {215,11450}, {230,11457}, {250,11460}, {265,11467}, {285,17553}, {300,17556}, {315,33732}, {325,28545}, {335,45061}, {350,28551}, {360,53838}, {365,53839}, {375,53842}, {380,53812}, {385,53900}, {395,54218}, {405,53840}, {425,53905}, {435,57427}, {450,53901} } },
    [164] = { slug = "blacksmithing", steps = { {30,2660}, {65,3320}, {75,2665}, {90,3326}, {100,2666}, {105,7818}, {125,2668}, {140,3337}, {150,2672}, {155,14379}, {165,3506}, {190,3501}, {200,7223}, {205,9920}, {210,14380}, {225,9928}, {235,9935}, {250,9961}, {260,16641}, {280,16644}, {300,16652}, {305,34607}, {315,29547}, {325,29552}, {330,29548}, {335,32284}, {350,29556}, {360,52569}, {370,54550}, {375,52567}, {380,55835}, {385,54918}, {395,55202}, {400,55204}, {405,59438}, {415,59440}, {425,55206}, {430,55839}, {440,55307}, {450,55311} } },
    [333] = { slug = "enchanting", steps = { {90,7418}, {100,7457}, {120,14807}, {135,7857}, {155,13501}, {185,13631}, {220,13661}, {225,13746}, {235,13887}, {245,13858}, {265,13939}, {290,20008}, {300,20028}, {310,34002}, {320,27899}, {330,33996}, {340,33990}, {350,44383}, {360,60609}, {380,60616}, {385,44555}, {395,60623}, {405,44500}, {415,44484}, {425,44508}, {440,60663}, {450,47900} } },
    [202] = { slug = "engineering", steps = { {30,3918}, {50,3922}, {51,7430}, {75,3924}, {90,3929}, {100,3931}, {110,3973}, {125,3938}, {145,3945}, {150,3950}, {165,12584}, {175,3958}, {176,12590}, {195,12585}, {200,12589}, {215,12591}, {238,12599}, {250,12619}, {260,19788}, {285,19791}, {300,19800}, {310,30305}, {320,30304}, {335,30310}, {350,30311}, {370,56349}, {375,53281}, {385,56464}, {390,56463}, {400,56471}, {405,61471}, {415,56468}, {425,56477}, {435,56467}, {450,56462} } },
    [773] = { slug = "inscription", steps = { {19,52738}, {35,45382}, {53,52843}, {75,52739}, {80,53462}, {90,56976}, {100,56978}, {105,57704}, {115,57029}, {125,56971}, {135,57157}, {140,57188}, {150,57167}, {155,57707}, {165,56974}, {175,57197}, {185,56981}, {190,57129}, {200,57165}, {205,57709}, {215,56982}, {225,57201}, {235,56979}, {240,57132}, {250,57154}, {255,57711}, {260,50617}, {265,50608}, {275,56957}, {285,57251}, {295,57219}, {305,57713}, {315,57026}, {325,56952}, {335,57275}, {345,56972}, {350,57172}, {355,57715}, {360,50619}, {365,50610}, {370,50603}, {375,58490}, {380,57716}, {385,56980}, {400,64053}, {405,50620}, {410,50611}, {415,50604}, {420,58491}, {430,58483}, {440,59497}, {450,69385} } },
    [755] = { slug = "jewelcrafting", steps = { {30,25255}, {50,32179}, {80,25278}, {100,25284}, {110,25318}, {135,32807}, {150,25613}, {180,25615}, {200,25620}, {225,25621}, {245,26880}, {260,26883}, {280,26902}, {300,26908}, {325,28910}, {335,38068}, {350,31052}, {395,53831}, {405,56193}, {420,58145}, {440,56197}, {450,64726} } },
    [165] = { slug = "leatherworking", steps = { {20,2881}, {45,2152}, {55,9058}, {85,3756}, {100,3763}, {110,20648}, {125,2167}, {150,3766}, {155,20649}, {165,3818}, {180,3780}, {190,9198}, {205,9201}, {225,10487}, {235,10507}, {250,10548}, {265,19058}, {290,19052}, {300,19071}, {310,32454}, {325,32456}, {335,32455}, {350,32473}, {375,64661}, {380,50962}, {390,50942}, {395,50936}, {405,60607}, {420,60627}, {430,60652}, {440,50965}, {450,60640} } },
    [197] = { slug = "tailoring", steps = { {45,2963}, {70,8776}, {75,2397}, {100,2964}, {110,12046}, {125,3848}, {145,3839}, {160,8760}, {170,8762}, {175,3871}, {185,3865}, {205,8791}, {215,8799}, {220,12049}, {230,12053}, {250,12072}, {260,18401}, {280,18402}, {295,18417}, {300,18444}, {325,26745}, {335,26771}, {345,26772}, {350,26774}, {375,55899}, {380,55908}, {385,55906}, {395,55907}, {400,55914}, {405,55900}, {410,55920}, {415,55922}, {425,55924}, {440,56007}, {450,60993} } },
    [186] = { slug = "mining", steps = { {65,2657}, {75,3304}, {115,2659}, {125,2658}, {155,3307}, {175,3308}, {230,10097}, {250,10098}, {275,16153}, {325,29356}, {340,29358}, {350,0}, {375,49252} } },
    [185] = { slug = "cooking", steps = { {40,37836}, {75,8607}, {110,6499}, {130,2544}, {175,3376}, {225,15855}, {275,15933}, {300,18247}, {325,33284}, {350,33288}, {400,45549}, {425,45554}, {450,58528} } },
    [129] = { slug = "first-aid", steps = { {40,3275}, {80,3276}, {115,3277}, {150,3278}, {180,7928}, {210,7929}, {240,10840}, {260,10841}, {290,18629}, {300,18630}, {330,27032}, {360,27033}, {410,45545} } },
}

-- Direct Wowhead WotLK 1-450 guide URL for a profession in the active language ("ruRU" or "enUS").
function Levelling.GuideUrl(line, locale)
    local g = GUIDES[line]
    if not g then return nil end
    local base = locale == "ruRU" and "https://www.wowhead.com/wotlk/ru/guide/professions/"
        or "https://www.wowhead.com/wotlk/guide/professions/"
    return base .. g.slug .. "/leveling-1-450"
end

-- Stage index 1..6 (Apprentice 1-75 .. Grand Master 375-450) for each step of a plan.
function Levelling.AssignStages(plan)
    for i = #plan, 1, -1 do
        local s = plan[i]
        if s.rank then
            s._stage = math.min(6, math.max(1, math.floor(s.rank.cap / RANK_SIZE + 0.5)))
        elseif s.from then
            s._stage = math.min(6, math.max(1, math.floor(s.from / RANK_SIZE) + 1))
        else
            s._stage = plan[i + 1] and plan[i + 1]._stage or 1
        end
    end
end

-- How many active recipes use each reagent across all professions (built once from PF.Data.recipes).
-- Items used by <= 2 recipes, not sold by merchants and not crafted (e.g. Jaggal/Shadow Pearls, obscure drops) are scarce.
local reagentUses
local function isScarce(item)
    if PF.Data.goods and PF.Data.goods[item] then return false end
    if Recipes.Maker(item) then return false end
    if not reagentUses then
        reagentUses = {}
        for id in pairs(PF.Data.recipes) do
            for reagent in Recipes.Reagents(id) do
                reagentUses[reagent] = (reagentUses[reagent] or 0) + 1
            end
        end
    end
    local info = PF.Data.items[item]
    if info and info[3] == 12 then return true end -- quest-class drops (Black Diamond, etc.)
    return (reagentUses[item] or 0) <= 2
end

local function avgMade(id)
    local min, max = Recipes.Made(id)
    return (min + max) / 2
end

local function sellPrice(item, sellFn)
    if sellFn then return sellFn(item) or 0 end
    local info = PF.Data.items[item]
    return info and info[SELL_FIELD] or 0
end

-- Ranks of a profession, Apprentice first: { cap, price in copper, skill, character level, trainers index }.
function Levelling.Ranks(line)
    local out = {}
    for i, rank in ipairs(PF.Data.professions[line][3]) do
        out[i] = { cap = RANK_SIZE * i, price = rank[1], skill = rank[2], level = rank[3], trainers = rank[4] }
    end
    return out
end

-- Friendly trainer NPCs for one profession rank, filtered to the character's side.
function Levelling.RankTrainers(rank, side)
    local out = {}
    for _, npc in ipairs(rank and rank.trainers and PF.Data.trainers[rank.trainers] or {}) do
        local at = PF.Data.npcs[npc]
        if not at or not at[4] or not side or at[4] == side then
            table.insert(out, npc)
        end
    end
    return out
end

-- Chance of a skill point from one craft, as the game counts it: sure while the recipe is orange,
-- then falling evenly from yellow to nothing at grey.
function Levelling.Chance(id, skill)
    local yellow, _, grey = Recipes.Thresholds(id)
    if skill < yellow then return 1 end
    if skill >= grey then return 0 end
    return (grey - skill) / (grey - yellow)
end

-- Marks every tool category satisfied by a crafted item (e.g. a higher Runed Rod or Gnomish Army Knife).
local function markToolItem(item, haveTool)
    if not item or not PF.Data.tools then return end
    for cat, info in pairs(PF.Data.tools) do
        for _, sat in ipairs(info[2]) do
            if sat == item then haveTool[cat] = true; break end
        end
    end
end

-- Reverse map: item ID -> tool category for crafted profession tools (e.g. Runed Copper Rod -> cat 6).
local craftedToolCat
local function toolCatOfItem(item)
    if not craftedToolCat then
        craftedToolCat = {}
        for cat, info in pairs(PF.Data.tools or {}) do
            local rec = info[1]
            local prod = rec and Recipes.Product(rec)
            if prod then craftedToolCat[prod] = cat end
        end
    end
    return craftedToolCat[item]
end

-- Exact forward accounting over the rounded plan: tracks intermediates made on earlier steps, records how many
-- units to keep on the producing step (step.save) and which intermediates a later step reuses (step.used),
-- deducts owned bags/bank stock when how.Stock is active, and computes exact net step costs.
local function finalizePlan(plan, how, itemPrice)
    local pool, remStock = {}, {} -- pool[item] = { { step = s, left = count }, ... }
    local useStock = how.Stock ~= nil
    local function takeOwn(item, want)
        if not useStock or want <= 0 then return 0 end
        local avail = remStock[item]
        if avail == nil then
            avail = math.max(0, math.floor(how.Stock(item) or 0))
            remStock[item] = avail
        end
        local got = math.min(avail, want)
        remStock[item] = avail - got
        return got
    end
    for _, s in ipairs(plan) do
        if s.recipe then
            if not s.tool then s.crafts = math.ceil(s.crafts - 0.001) end
            local reagentCost, used = 0, {}
            for item, count in Recipes.Reagents(s.recipe) do
                local need, fromPlan = count * s.crafts, 0
                local queue = pool[item]
                if queue then
                    local left = need
                    for _, entry in ipairs(queue) do
                        if left <= 0 then break end
                        local take = math.min(entry.left, left)
                        if take > 0 then
                            entry.left = entry.left - take
                            left = left - take
                            fromPlan = fromPlan + take
                            entry.step.save = (entry.step.save or 0) + take
                        end
                    end
                end
                if fromPlan > 0 then table.insert(used, { item = item, count = fromPlan }) end
                local fromOwn = takeOwn(item, need - fromPlan)
                if itemPrice then
                    local buy = need - fromPlan - fromOwn
                    if buy > 0 then reagentCost = reagentCost + buy * itemPrice(item) end
                    if fromPlan > 0 then reagentCost = reagentCost + fromPlan * sellPrice(item, how.Sell) end
                end
            end
            if #used > 0 then s.used = used end
            local prod = not Recipes.IsEnchant(s.recipe) and Recipes.Product(s.recipe)
            if itemPrice then
                local back = prod and sellPrice(prod, how.Sell) * avgMade(s.recipe) * s.crafts or 0
                s.cost = reagentCost - back
            else
                s.cost = s.crafts * (s.unitCost or 0)
            end
            s.unitCost = nil
            if prod then
                local made = math.floor(avgMade(s.recipe) * s.crafts)
                if made > 0 then
                    pool[prod] = pool[prod] or {}
                    table.insert(pool[prod], { step = s, left = made })
                end
            end
        end
    end
end

-- Plans from skill `from` to `to`:
--   mode == "cheap" (default): minimizes net Warmane market cost weighted by reagent availability and trainer/city access.
--   mode == "wowhead": follows the verified Wowhead WotLK 1-450 guide recipes, bridging excluded steps automatically.
function Levelling.Plan(line, from, to, how)
    local candidates = {}
    for _, id in ipairs(Recipes.List(line)) do
        if not how.excluded[id] and not Recipes.Cooldown(id) then
            local price, at, special, travel = how.Learn(id)
            if price then
                local yellow, _, grey = Recipes.Thresholds(id)
                local cost, guessed = how.Cost(id)
                local stationPen = (Recipes.Focus(id) or 0) > 4 and FOCUS_PENALTY or 0
                table.insert(candidates, {
                    id = id, price = price, at = at, special = special,
                    travel = (travel or 0) + stationPen, reqCats = (Recipes.Tools(id)),
                    cost = cost, guessed = guessed, yellow = yellow, grey = grey,
                })
            end
        end
    end

    local ranks, plan, learned, carry, stock, haveTool = Levelling.Ranks(line), {}, {}, {}, {}, {}
    local wowhead = how.mode == "wowhead" or how.mode == "fast"
    local guide = wowhead and GUIDES[line] or nil
    local useStock = how.Stock ~= nil
    local priceCache, guessCache = {}, {}
    local itemPrice = how.ItemPrice and function(item)
        local p = priceCache[item]
        if p == nil then
            local price, g = how.ItemPrice(item)
            p = price or 0
            priceCache[item], guessCache[item] = p, g == true
        end
        return p, guessCache[item]
    end or nil
    local function ownStock(item)
        if not useStock then return 0 end
        local s = stock[item]
        if s == nil then
            s = math.max(0, math.floor(how.Stock(item) or 0))
            stock[item] = s
        end
        return s
    end
    if how.HasTool then
        for cat in pairs(PF.Data.tools or {}) do
            if how.HasTool(cat) then haveTool[cat] = true end
        end
    end

    local function consumeAndProduce(id, crafts)
        for item, count in Recipes.Reagents(id) do
            local left = count * crafts
            local fromCarry = math.min(carry[item] or 0, left)
            if fromCarry > 0 then
                carry[item] = carry[item] - fromCarry
                if carry[item] <= 0 then carry[item] = nil end
                left = left - fromCarry
            end
            if left > 0 and useStock then
                local fromOwn = math.min(ownStock(item), left)
                if fromOwn > 0 then stock[item] = stock[item] - fromOwn end
            end
        end
        local prod = not Recipes.IsEnchant(id) and Recipes.Product(id)
        if prod then
            carry[prod] = (carry[prod] or 0) + avgMade(id) * crafts
            markToolItem(prod, haveTool)
        end
    end

    local function effectiveCost(c, craftsNeeded, holdItem)
        if not itemPrice then return c.cost * craftsNeeded, c.guessed, 0, 0, 0 end
        local total, grossBuy, scarceBuy, ownUsed, guessed = 0, 0, 0, 0, false
        for item, count in Recipes.Reagents(c.id) do
            local need = count * craftsNeeded
            local availCarry = item == holdItem and 0 or (carry[item] or 0)
            local fromCarry = math.min(availCarry, need)
            local rem = need - fromCarry
            local fromOwn = rem > 0 and math.min(ownStock(item), rem) or 0
            local reused = fromCarry + fromOwn
            local buy = need - reused
            ownUsed = ownUsed + fromOwn
            if reused > 0 then total = total + reused * sellPrice(item, how.Sell) end
            if buy > 0 then
                local price, g = itemPrice(item)
                total = total + buy * price
                grossBuy = grossBuy + buy * price
                if g then guessed = true end
                if isScarce(item) then scarceBuy = scarceBuy + buy end
            end
        end
        local prod = not Recipes.IsEnchant(c.id) and Recipes.Product(c.id)
        if prod then total = total - sellPrice(prod, how.Sell) * avgMade(c.id) * craftsNeeded end
        return total, guessed, grossBuy, scarceBuy, ownUsed
    end

    -- Precompute craftable tool metadata once per Plan call so inner skill-point scoring does zero extra lookups.
    local toolMeta = {}
    if how.HasTool then
        for cat, info in pairs(PF.Data.tools or {}) do
            local rec = info[1]
            if rec and Recipes.Profession(rec) == line then
                local price, at, special, travel
                if how.LearnTool then price, at, special, travel = how.LearnTool(rec) else price, at, special, travel = how.Learn(rec) end
                local subItems = {}
                for item in Recipes.Reagents(rec) do
                    local subCat = toolCatOfItem(item)
                    if subCat then table.insert(subItems, { item = item, cat = subCat }) end
                end
                toolMeta[cat] = {
                    rec = rec, price = price, at = at or 0, special = special,
                    travel = travel or 0, craftCost = math.max(0, (how.Cost(rec)) or 0),
                    reqCats = (Recipes.Tools(rec)), subItems = subItems,
                }
            end
        end
    end

    -- Checks whether all missing craftable tools of `line` required by candidate `c` can be learned and crafted at `skill`,
    -- returning their combined virtual setup cost (or nil when a required tool is excluded or above `skill`).
    local function checkToolCat(cat, skill, seen)
        if haveTool[cat] or seen[cat] then return 0 end
        local meta = toolMeta[cat]
        if not meta then return 0 end
        if how.excluded[meta.rec] or not meta.price or meta.at > skill then return nil end
        seen[cat] = true
        local sum = 0
        for _, sub in ipairs(meta.reqCats) do
            local subCost = checkToolCat(sub, skill, seen)
            if not subCost then return nil end
            sum = sum + subCost
        end
        for _, sub in ipairs(meta.subItems) do
            if (carry[sub.item] or 0) < 1 and not (how.HasItem and how.HasItem(sub.item)) then
                local subCost = checkToolCat(sub.cat, skill, seen)
                if not subCost then return nil end
                sum = sum + subCost
            end
        end
        local learnCost = learned[meta.rec] and 0 or (meta.price + meta.travel + (meta.special and SPECIAL_PENALTY or 0))
        return sum + meta.craftCost + learnCost
    end

    local function missingToolCost(c, skill)
        if not how.HasTool or #c.reqCats == 0 then return 0 end
        local sum, seen = 0, {}
        for _, cat in ipairs(c.reqCats) do
            local cost = checkToolCat(cat, skill, seen)
            if not cost then return nil end
            sum = sum + cost
        end
        return sum
    end

    -- Recursively inserts any missing craftable tool required by a recipe. Returns true if a tool step advanced skill by 1.
    local step
    local function ensureToolCat(cat, skill, seen)
        if haveTool[cat] or seen[cat] then return false end
        local info = PF.Data.tools and PF.Data.tools[cat]
        local rec = info and info[1]
        if not rec or Recipes.Profession(rec) ~= line then return false end
        seen[cat] = true
        for _, sub in ipairs((Recipes.Tools(rec))) do ensureToolCat(sub, skill, seen) end
        for item in Recipes.Reagents(rec) do
            local subCat = toolCatOfItem(item)
            if subCat and (carry[item] or 0) < 1 and not (how.HasItem and how.HasItem(item)) then
                ensureToolCat(subCat, skill, seen)
            end
        end
        local price, at, special
        if how.LearnTool then price, at, special = how.LearnTool(rec) else price, at, special = how.Learn(rec) end
        if at and at > skill then return false end
        local yellow = Recipes.Thresholds(rec)
        local givesPoint = skill < yellow and not seen.advanced
        local toolStep = { recipe = rec, crafts = 1, tool = cat, cost = 0, unitCost = (how.Cost(rec)), others = {} }
        if givesPoint then
            toolStep.from, toolStep.to = skill, skill + 1
            seen.advanced = true
        end
        if not learned[rec] and price and price > 0 then toolStep.learn = price end
        if not learned[rec] and special then toolStep.special = true end
        learned[rec] = true
        table.insert(plan, toolStep)
        consumeAndProduce(rec, 1)
        haveTool[cat] = true
        step = nil
        return givesPoint
    end

    local function ensureRecipeTools(id, skill)
        if not how.HasTool then return false end
        local reqCats = Recipes.Tools(id)
        if #reqCats == 0 then return false end
        local seen = {}
        for _, cat in ipairs(reqCats) do ensureToolCat(cat, skill, seen) end
        return seen.advanced == true
    end

    local function guideRecipeAt(skill)
        if not guide then return nil, nil end
        for _, entry in ipairs(guide.steps) do
            if skill < entry[1] then
                local id = entry[2]
                if id == 0 then return nil, nil end
                local tCat = toolCatOfItem(not Recipes.IsEnchant(id) and Recipes.Product(id) or nil)
                if not (tCat and haveTool[tCat]) then return id, tCat end
            end
        end
    end

    -- Racial bonuses (+5 Draenei JC, +10 Blood Elf Enchanting, +15 Gnome Engineering) shift every rank cap evenly.
    local bonus = how.cap > 0 and how.cap % RANK_SIZE or 0
    local rankIndex = math.floor((how.cap - bonus) / RANK_SIZE)
    local cap = rankIndex * RANK_SIZE + bonus
    for skill = from, to - 1 do
        if skill >= cap and ranks[rankIndex + 1] then
            rankIndex = rankIndex + 1
            cap = rankIndex * RANK_SIZE + bonus
            table.insert(plan, { rank = ranks[rankIndex] })
            step = nil
        end
        local activeProd = step and step.recipe and Levelling.Chance(step.recipe, skill) > 0
            and not Recipes.IsEnchant(step.recipe) and Recipes.Product(step.recipe) or nil
        local scored, guideChoice = {}, nil
        local wantedGuide, wantedToolCat = guideRecipeAt(skill)
        for _, c in ipairs(candidates) do
            if c.at <= skill and skill < c.grey then
                local toolSetup = missingToolCost(c, skill)
                if toolSetup ~= nil then
                    local chance = skill < c.yellow and 1 or (c.grey - skill) / (c.grey - c.yellow)
                    local craftsNeeded = 1 / chance
                    local hold = activeProd and c.id ~= step.recipe and activeProd or nil
                    local netCost, guessed, grossBuy, scarceBuy, ownUsed = effectiveCost(c, craftsNeeded, hold)
                    local learnCost = (learned[c.id] and 0 or (c.price + c.travel + (c.special and SPECIAL_PENALTY or 0))) + toolSetup
                    local learn = learnCost / (c.grey - skill)
                    local ownedCraft = useStock and ownUsed > 0 and grossBuy == 0
                    local ownedBonus = ownedCraft and -30000 or (useStock and ownUsed > 0 and -10000 or 0)
                    local score
                    if wowhead then
                        local greenPen = chance < 0.5 and GUIDE_GREEN * (craftsNeeded - 2) or 0
                        local switchCost = (step and step.recipe and c.id ~= step.recipe) and (ownedCraft and SWITCH_EFFORT or GUIDE_SWITCH) or 0
                        score = GUIDE_CRAFT * craftsNeeded + greenPen + scarceBuy * RARE_PENALTY
                            + math.max(netCost, 0) * 0.5 + ownedBonus + switchCost + learn
                    else
                        local extra = guessed and GUESS_PENALTY * craftsNeeded or 0
                        local greenGuard = craftsNeeded > 4 and GREEN_GUARD * (craftsNeeded - 4) * (craftsNeeded - 4) or 0
                        local scarceTie = (not how.auction or guessed) and scarceBuy * 15000 or 0
                        local switchCost = (step and step.recipe and c.id ~= step.recipe) and SWITCH_EFFORT or 0
                        score = math.max(netCost, 0) + extra + greenGuard + scarceTie + ownedBonus + EFFORT * craftsNeeded + switchCost + learn
                    end
                    local entry = { c = c, chance = chance, score = score }
                    if c.id == wantedGuide then guideChoice = entry end
                    table.insert(scored, entry)
                end
            end
        end
        table.sort(scored, function(a, b)
            if a.score ~= b.score then return a.score < b.score end
            if a.chance ~= b.chance then return a.chance > b.chance end
            return a.c.id < b.c.id
        end)
        local best = guideChoice or scored[1]
        if not best then
            if not (step and step.gap) then
                step = { gap = true, from = skill, to = skill }
                table.insert(plan, step)
            end
            step.to = skill + 1
        elseif guideChoice and wantedToolCat and ensureToolCat(wantedToolCat, skill, {}) then
            step = nil
        elseif not ensureRecipeTools(best.c.id, skill) then
            local c = best.c
            if not (step and step.recipe == c.id) then
                step = { recipe = c.id, from = skill, crafts = 0, cost = 0, unitCost = c.cost, others = {} }
                if not learned[c.id] and c.price > 0 then step.learn = c.price end
                if not learned[c.id] and c.special then step.special = true end
                for _, alt in ipairs(scored) do
                    if alt.c.id ~= c.id and #step.others < 2 then table.insert(step.others, alt.c.id) end
                end
                learned[c.id] = true
                table.insert(plan, step)
            end
            step.to = skill + 1
            local craftsNeeded = 1 / best.chance
            step.crafts = step.crafts + craftsNeeded
            consumeAndProduce(c.id, craftsNeeded)
        end
    end
    finalizePlan(plan, how, itemPrice)
    Levelling.AssignStages(plan)
    return plan
end

-- Money for a plan or stage slice: crafts (net of reused intermediates & stock), recipes to learn and ranks.
function Levelling.Total(plan)
    local total = 0
    for _, s in ipairs(plan) do total = total + (s.cost or 0) + (s.learn or 0) + (s.rank and s.rank.price or 0) end
    return total
end

-- { [item] = amount } of net external materials needed for a plan or stage slice (deducting crafted intermediates).
function Levelling.Materials(plan)
    local out, made = {}, {}
    for _, s in ipairs(plan) do
        if s.recipe then
            for item, count in Recipes.Reagents(s.recipe) do
                local need = count * s.crafts
                local reused = math.min(made[item] or 0, need)
                made[item] = (made[item] or 0) - reused
                local buy = need - reused
                if buy > 0 then out[item] = (out[item] or 0) + buy end
            end
            local prod = not Recipes.IsEnchant(s.recipe) and Recipes.Product(s.recipe)
            if prod then
                local created = math.floor(avgMade(s.recipe) * s.crafts)
                if created > 0 then made[prod] = (made[prod] or 0) + created end
            end
        end
    end
    return out
end

-- { [item] = 1 } for vendor/non-crafted tools required by steps of a plan or stage slice that are still missing.
function Levelling.MissingTools(plan, hasTool, hasItem)
    local out, seenCat = {}, {}
    for _, s in ipairs(plan) do
        if s.recipe then
            local cats, items = Recipes.Tools(s.recipe)
            for _, cat in ipairs(cats) do
                if not seenCat[cat] then
                    seenCat[cat] = true
                    local info = PF.Data.tools and PF.Data.tools[cat]
                    if info and not info[1] and not (hasTool and hasTool(cat)) and info[2][1] then
                        out[info[2][1]] = 1
                    end
                end
            end
            for _, item in ipairs(items) do
                if not (hasItem and hasItem(item)) then out[item] = 1 end
            end
        end
    end
    return out
end
