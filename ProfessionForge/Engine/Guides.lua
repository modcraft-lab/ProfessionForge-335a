local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Guides = {}
local Guides = PF.Engine.Guides

-- The steps of the Wowhead WotLK 1-450 guides, exactly as the pages name them: { upperSkill, recipe[, crafts] }.
-- crafts marks a "save for later" batch with the count of the guide.
-- A list with pool = true is a choice the guide leaves to the player ("X or Y", "any uncommon gem"): the market and the
-- player's stock decide. "glyphs" and "major_glyphs" are any glyphs that are still yellow; gems = every cut of these raw gems.
-- A list without pool goes in order: the next recipe counts only for a character who can never learn the one before it.
-- Facts only: IDs, skill bounds and craft counts.
local OUTLAND_GEMS = { 23077, 21929, 23112, 23079, 23117, 23107 }
local NORTHREND_GEMS = { 36917, 36929, 36920, 36932, 36923, 36926 }
local GLYPH = 16 -- item class

local GUIDES = {
    [171] = {
        slug = "alchemy",
        steps = {
            { 60, 2330, 59 },
            { 110, 2337 },
            { 140, 3447 },
            { 155, 3173 },
            { 185, 7181 },
            { 205, 11449 },
            { 215, 11450 },
            { 230, 11457 },
            { 231, 11459 },
            { 250, 11460 },
            { 265, 11467 },
            { 285, 17553 },
            { 300, 17556 },
            { 310, 33732 },
            { 325, 28545 },
            { 335, 45061 },
            { 340, 28551 },
            { 350, 28555 },
            { 360, 53838 },
            { 365, 53839 },
            { 375, 53842 },
            { 380, 53812 },
            { 385, 53900 },
            { 395, 54218 },
            { 405, 53840 },
            { 415, 53905 },
            { 425, 53837 },
            { 430, 60350 },
            { 435, 57427 },
            { 450, { 53903, 53901, 53902 }, pool = true },
        },
    },
    [164] = {
        slug = "blacksmithing",
        steps = {
            { 30, 2660 },
            { 65, 3320, 60 },
            { 75, 2665 },
            { 90, 3326, 35 },
            { 100, 2666 },
            { 105, 7818 },
            { 110, 2666 },
            { 125, 2668 },
            { 140, 3337, 35 },
            { 150, 2672 },
            { 155, 14379 },
            { 165, 3506 },
            { 190, 3501 },
            { 200, 7223 },
            { 210, 9920, 30 },
            { 225, 9928 },
            { 235, 9935 },
            { 250, { 9961, 9964 }, pool = true },
            { 260, 16641 },
            { 270, 16643 },
            { 275, 16644 },
            { 290, 16649 },
            { 300, 16652 },
            { 305, 34607 },
            { 316, 29547 },
            { 321, 29552 },
            { 325, 29548 },
            { 335, 32284 },
            { 340, 29556 },
            { 350, 29728 },
            { 360, 52569 },
            { 370, 54550 },
            { 375, 55835 },
            { 380, 55835 }, -- the page links a wrong spell here, with the reagents of Cobalt Gauntlets
            { 385, 54918 },
            { 390, 54941 },
            { 395, 55204 },
            { 400, 59436 },
            { 405, 54949 },
            { 416, 55206 },
            { 425, 55656 },
            { 430, 55839 },
            { 440, 59406 },
            { 450, 55303 },
        },
    },
    [333] = {
        slug = "enchanting",
        steps = {
            { 2, 7421 },
            { 90, 7418 },
            { 100, 7457 },
            { 101, 7795 },
            { 110, 14807 },
            { 135, 13419 },
            { 155, 13501 },
            { 156, 13628 },
            { 185, 13536 },
            { 200, 13661 },
            { 201, 13702 },
            { 220, 13661 },
            { 225, 13746 },
            { 230, 13815 },
            { 235, 13836 },
            { 250, 13858 },
            { 265, 25127 },
            { 290, 20017 },
            { 299, 20028 },
            { 300, 20051 },
            { 301, 32664 },
            { 310, 34002 },
            { 316, 27899 },
            { 330, 33996 },
            { 335, 34009 },
            { 340, 44383 },
            { 350, 28019 },
            { 351, 32665 },
            { 360, 60609 },
            { 375, 60616 },
            { 376, 32667 },
            { 380, 60616 },
            { 385, 44555 },
            { 395, 60623 },
            { 410, 44500 },
            { 415, 44484 },
            { 420, 44508 },
            { 425, 44489 },
            { 426, 60619 },
            { 430, 44489 },
            { 435, 47672 },
            { 445, 44625 },
            { 450, 60763 },
        },
    },
    [202] = {
        slug = "engineering",
        steps = {
            { 30, 3918, 60 },
            { 50, 3922, 30 },
            { 51, 7430 },
            { 75, 3923 },
            { 90, 3929, 60 },
            { 100, 3931 },
            { 105, 3973 },
            { 125, 3938, 25 },
            { 135, 3978 },
            { 150, 3945, 30 },
            { 150, 3942, 15 },
            { 160, 3953, 15 },
            { 175, 3955 },
            { 176, 12590 },
            { 195, 12585, 60 },
            { 200, 12589 },
            { 215, 12591, 20 },
            { 238, 12599, 40 },
            { 250, 12619 },
            { 260, 19788, 30 },
            { 285, 19791 },
            { 300, 19800 },
            { 320, 30305, 40 },
            { 320, 30303, 20 },
            { 320, 30304, 10 },
            { 325, 30310 },
            { 335, 30311 },
            { 350, 30341 },
            { 375, 56349, 35 },
            { 375, 53281, 14 },
            { 385, 56464, 10 },
            { 390, 56463 },
            { 400, 56471, 15 },
            { 405, 61471 },
            { 410, 56468 },
            { 415, 67326 },
            { 425, 56477 },
            { 430, { 56514, 61483 } }, -- the first one is for Goblin Engineers
            { 435, 56467 },
            { 450, 56462 },
        },
    },
    [773] = {
        slug = "inscription",
        steps = {
            { 18, 52738, 17 },
            { 35, 45382 },
            { 53, 52843, 22 },
            { 75, 52739 },
            { 80, 53462, 20 },
            { 100, "glyphs", pool = true },
            { 105, 57704, 40 },
            { 125, "glyphs", pool = true },
            { 130, 57706, 10 },
            { 145, "glyphs", pool = true },
            { 150, 59480 },
            { 155, 57707, 47 },
            { 200, "glyphs", pool = true },
            { 205, 57709, 55 },
            { 245, "glyphs", pool = true },
            { 250, 59488 },
            { 255, 57711, 35 },
            { 260, 50608 },
            { 275, "glyphs", pool = true },
            { 290, 57712 },
            { 305, 57713, 45 },
            { 350, "glyphs", pool = true },
            { 355, 57715, 90 },
            { 360, 50610 },
            { 365, 50603 },
            { 370, 58490 },
            { 375, 58482 },
            { 380, 57716, 50 },
            { 385, "glyphs", pool = true },
            { 386, 61177 },
            { 400, "major_glyphs", pool = true },
            { 405, 50620 },
            { 410, 50611 },
            { 415, 50604 },
            { 420, 58491 },
            { 430, 58483 },
            { 450, 61177 },
        },
    },
    [755] = {
        slug = "jewelcrafting",
        steps = {
            { 35, 25255, 55 },
            { 50, 32179 },
            { 80, 25278, 50 },
            { 100, 25287 },
            { 110, 25318 },
            { 120, 32807 },
            { 150, 25610 },
            { 180, 25615, 40 },
            { 185, 32808 },
            { 210, 25620 },
            { 220, 26874 },
            { 225, 26876 },
            { 250, 26880, 56 },
            { 260, 26883 },
            { 281, 26902 },
            { 295, 36526 },
            { 300, 34961 },
            { 325, { 28903, 28910, 28916, 28925, 28938, 28950 }, pool = true, gems = OUTLAND_GEMS },
            { 335, 38068, 12 },
            { 340, { 28905, 28914, 28917, 28936, 28948, 28953 }, pool = true, gems = OUTLAND_GEMS },
            { 350, 31052 },
            { 395, { 53831, 53872, 53852, 53894, 53934, 53859 }, pool = true, gems = NORTHREND_GEMS },
            { 400, 56193 },
            { 420, 58145 },
            { 440, { 55402, 55399, 55394, 55386 }, pool = true },
            { 450, 62242 },
        },
    },
    [165] = {
        slug = "leatherworking",
        steps = {
            { 20, 2881 },
            { 45, 2152 },
            { 55, 9058 },
            { 100, 3756 },
            { 120, 3763 },
            { 135, 2167 },
            { 150, 7135 },
            { 155, 20649 },
            { 165, 3818, 20 },
            { 180, 3780 },
            { 190, 7151 },
            { 200, 7156 },
            { 205, 10487 },
            { 235, 10507 },
            { 250, 10548 },
            { 265, 19058 },
            { 290, 19052 },
            { 300, 19071 },
            { 325, 32456 },
            { 335, 32455, 66 },
            { 350, 32473 },
            { 380, 50962 },
            { 386, 50948 },
            { 390, 50947 },
            { 405, 50936, 300 },
            { 410, 51571 },
            { 420, { 60601, 60611 }, pool = true },
            { 425, 60720 },
            { 435, 60721 },
            { 440, { 50965, 50967 }, pool = true },
            { 450, 60759 },
        },
    },
    [197] = {
        slug = "tailoring",
        steps = {
            { 45, 2963, 102 },
            { 67, 8776 },
            { 75, 2397 },
            { 100, 2964, 45 },
            { 110, 12046 },
            { 125, 3848 },
            { 145, 3839, 201 },
            { 160, 8760 },
            { 170, 8762 },
            { 175, 3871 },
            { 185, 3865, 94 },
            { 205, 8791 },
            { 215, 8799 },
            { 220, 12061 },
            { 230, 12053 },
            { 250, 12072 },
            { 260, 18401, 200 },
            { 280, 18402 },
            { 300, 18417 },
            { 325, 26745, 140 },
            { 331, 26747 },
            { 336, 26771 },
            { 346, 26772 },
            { 350, 26774 },
            { 375, 55899, 595 },
            { 380, 55908 },
            { 385, 55906 },
            { 395, 55907 },
            { 400, 55914 },
            { 405, 55900, 230 },
            { 410, 55920 },
            { 415, 55922 },
            { 425, 55924 },
            { 440, 56007 },
            { 446, { 56027, 56025, 56029 }, pool = true },
            { 450, { 56026, 56024, 56028 }, pool = true },
        },
    },
    -- Wowhead levels Mining by gathering and gives no order of smelting: this one belongs to the addon.
    [186] = {
        path = "mining/overview-leveling-routes",
        own = true,
        steps = {
            { 65, 2657 },
            { 70, 3304 },
            { 95, 2659 },
            { 125, 2658 },
            { 155, 3307 },
            { 175, 3308 },
            { 230, 10097 },
            { 250, { 10098, 16153 } },
            { 275, { 16153, 10098 } },
            { 325, 29356 },
            { 340, 29358 },
            { 350, 0 },
            { 375, { 49252, 29360 } },
        },
    },
    [185] = {
        slug = "cooking",
        steps = {
            -- 1-350: the Classic and Burning Crusade guides that the WotLK page sends the reader to.
            { 50, 7751 },
            { 100, 7753 },
            { 175, 7755 },
            { 225, 20916 },
            { 275, 18238 },
            { 300, 18246 },
            { 325, { 33290, 33291 }, pool = true },
            { 350, 33295 },
            { 365, 57421 },
            { 375, 45553 },
            { 400, 53056 },
            { 425, { 45555, 45556, 45557, 45558, 45559, 45567, 45568, 45570, 45571, 57433, 57434, 57435, 57436, 57437, 57438, 57439, 57440, 57441, 57442, 57443 }, pool = true },
            { 450, { 58528, 58527, 45555, 45556, 45557, 45558, 45559, 45567, 45568, 45570, 45571, 57433, 57435, 57436, 57438, 57439, 57440, 57441, 57442, 57443 }, pool = true },
        },
    },
    [129] = {
        path = "first-aid/overview",
        steps = {
            { 40, 3275 },
            { 80, 3276 },
            { 115, 3277 },
            { 150, 3278 },
            { 180, 7928 },
            { 210, 7929 },
            { 240, 10840 },
            { 260, 10841 },
            { 290, 18629 },
            { 300, 18630 },
            { 330, 27032 },
            { 360, 27033 },
            { 400, 45545 },
            { 450, 45546 },
        },
    },
}

-- Pure fish-based Cooking 1-450 progression (Cooking + Fishing synergy: 0g raw fish caught while levelling Fishing).
local FISH_COOKING = {
    { 50, { 7751, 7752 }, pool = true },
    { 100, { 7753, 7754, 7827 }, pool = true },
    { 175, { 7755, 25704 }, pool = true },
    { 225, { 20916, 25954, 7828 }, pool = true },
    { 250, { 18238, 18239, 18241 }, pool = true },
    { 275, { 18244, 18243, 18240, 18242 }, pool = true },
    { 300, { 18247, 18246, 18245 }, pool = true },
    { 325, { 33290, 33291 }, pool = true },
    { 350, { 33293, 33294, 33295, 42296 }, pool = true },
    { 400, { 45563, 45564, 45565, 45566, 45569 }, pool = true },
    { 425, { 45567, 45568, 45570, 45571, 57433, 57437, 57439, 57441, 57442 }, pool = true },
    { 450, { 45567, 45568, 45570, 45571, 57433, 57437, 57439, 57441, 57442 }, pool = true },
}

local function stepsOf(line, mode)
    if mode == "fish" and line == 185 then return FISH_COOKING end
    local g = GUIDES[line]
    return g and g.steps
end

-- Glyphs of the Inscription list: { recipe, yellow, green, major }.
local GLYPH_AHEAD = 25 -- a glyph turns yellow at most this many points after it can be learned
local glyphs
local function glyphList()
    if not glyphs then
        glyphs = {}
        for _, id in ipairs(Recipes.List(773)) do
            local info = PF.Data.items[Recipes.Product(id)]
            if info and info[3] == GLYPH then
                local yellow, green = Recipes.Thresholds(id)
                table.insert(glyphs, { id, yellow, green, info[1]:find("Major") ~= nil })
            end
        end
    end
    return glyphs
end

-- { [recipe] = its place in the step } for one step of a guide. Only glyph steps depend on the skill.
local sets = {}
local function setOf(entry, skill)
    local spec = entry[2]
    local isGlyphs = type(spec) == "string"
    local key = isGlyphs and skill or 0
    sets[entry] = sets[entry] or {}
    if sets[entry][key] then return sets[entry][key] end
    local set, n = {}, 0
    local function add(id)
        if set[id] then return end
        n = n + 1
        set[id] = n
    end
    if isGlyphs then
        for _, glyph in ipairs(glyphList()) do
            local fits = skill < glyph[3] and glyph[2] <= skill + GLYPH_AHEAD
            if fits and (spec == "glyphs" or glyph[4]) then add(glyph[1]) end
        end
    else
        for _, id in ipairs(type(spec) == "table" and spec or { spec }) do add(id) end
    end
    if entry.gems then
        local raw = {}
        for _, item in ipairs(entry.gems) do raw[item] = true end
        for _, id in ipairs(Recipes.List(755)) do
            local reagents = Recipes.Reagents(id)
            if raw[reagents()] and not reagents() then add(id) end
        end
    end
    sets[entry][key] = set
    return set
end

function Guides.Has(line, mode)
    if mode == "fish" then return line == 185 end
    return GUIDES[line] ~= nil
end

-- True when the route of this line really comes from a Wowhead guide.
function Guides.IsWowhead(line) return GUIDES[line] ~= nil and not GUIDES[line].own end

-- Recipes a guide names, as a set, without glyphs and gem cuts of a pool. The plan shows them even when they come from
-- a quest, a drop, a limited stock or a reputation vendor.
local named = {}
function Guides.Named(line)
    if not named[line] then
        named[line] = {}
        for _, entry in ipairs(GUIDES[line] and GUIDES[line].steps or {}) do
            local spec = entry[2]
            for _, id in ipairs(type(spec) == "table" and spec or { spec }) do
                if PF.Data.recipes[id] then named[line][id] = true end
            end
            -- Northrend major glyphs come from research and books, and the guide levels with whichever the player found.
            if spec == "major_glyphs" then
                for id in pairs(setOf(entry, entry[1] - 10)) do named[line][id] = true end
            end
        end
    end
    return named[line]
end

-- Direct Wowhead WotLK 1-450 guide URL for a profession in the active language ("ruRU" or "enUS").
function Guides.Url(line, locale)
    local g = GUIDES[line]
    if not g then return nil end
    local base = locale == "ruRU" and "https://www.wowhead.com/wotlk/ru/guide/professions/"
        or "https://www.wowhead.com/wotlk/guide/professions/"
    return base .. (g.path or (g.slug .. "/leveling-1-450"))
end

-- Returns index, spellID, crafts, upperSkill for the next uncompleted fixed-count "Save for later" batch at `skill`.
function Guides.BatchAt(line, skill, doneBatch, haveTool, toolCatOfItem, mode)
    local steps = stepsOf(line, mode)
    if not steps then return nil end
    for i, entry in ipairs(steps) do
        if skill < entry[1] then
            if entry[3] then
                if not (doneBatch and doneBatch[i]) then return i, entry[2], entry[3], entry[1] end
            else
                local spec = entry[2]
                local tCat = type(spec) == "number" and spec > 0 and toolCatOfItem
                    and toolCatOfItem(not Recipes.IsEnchant(spec) and Recipes.Product(spec) or nil)
                if not (tCat and haveTool and haveTool[tCat]) then return nil end
            end
        end
    end
    return nil
end

-- Exact Markov-chain simulation of `crafts` crafts starting at `startSkill`, bounded by rank `cap` and `grey`.
-- Returns endSkill, usedCrafts, remCrafts (non-zero remCrafts splits the batch cleanly at a rank trainer boundary).
function Guides.SimulateBatch(yellow, grey, startSkill, crafts, cap)
    local maxSkill = math.min(grey, cap)
    if startSkill >= maxSkill or crafts <= 0 then return startSkill, crafts, 0 end
    local orangeCrafts = math.min(crafts, math.max(0, math.min(yellow, maxSkill) - startSkill))
    local s, rem = startSkill + orangeCrafts, crafts - orangeCrafts
    if s >= maxSkill then
        if cap < grey and rem > 0 then return cap, orangeCrafts, rem end
        return maxSkill, crafts, 0
    end
    if rem <= 0 then return s, crafts, 0 end
    local dist, lo, hi = { [s] = 1 }, s, s
    for k = 1, rem do
        local nxt, nlo, nhi, mean = {}, grey, s, 0
        for sk = lo, hi do
            local p = dist[sk]
            if p and p > 1e-9 then
                local ch = sk < yellow and 1 or (sk >= grey and 0 or (grey - sk) / (grey - yellow))
                if ch > 0 then
                    local up = sk + 1
                    nxt[up] = (nxt[up] or 0) + p * ch
                    if up < nlo then nlo = up end
                    if up > nhi then nhi = up end
                    mean = mean + up * p * ch
                end
                if ch < 1 then
                    nxt[sk] = (nxt[sk] or 0) + p * (1 - ch)
                    if sk < nlo then nlo = sk end
                    if sk > nhi then nhi = sk end
                    mean = mean + sk * p * (1 - ch)
                end
            end
        end
        dist, lo, hi = nxt, nlo, nhi
        if cap < grey and mean >= cap then return cap, orangeCrafts + k, rem - k end
        if lo == grey then return maxSkill, crafts, 0 end
    end
    local mean = 0
    for sk = lo, hi do mean = mean + sk * (dist[sk] or 0) end
    return math.min(maxSkill, math.floor(mean + 0.5)), crafts, 0
end

-- Returns { [spellID] = priorityOrder } for the guide step active at `skill`, a tool category when the step is
-- a single craftable profession tool that has not yet been satisfied, and whether the recipes are a pool of equals.
-- nil on a gap/unknown line.
function Guides.StepAt(line, skill, haveTool, toolCatOfItem, mode, doneBatch)
    local steps = stepsOf(line, mode)
    if not steps then return nil, nil end
    for i, entry in ipairs(steps) do
        if skill < entry[1] and not (doneBatch and doneBatch[i]) then
            local spec = entry[2]
            if spec == 0 then return nil, nil end
            if type(spec) ~= "number" then return setOf(entry, skill), nil, entry.pool == true end
            local tCat = toolCatOfItem and toolCatOfItem(not Recipes.IsEnchant(spec) and Recipes.Product(spec) or nil)
            if not (tCat and haveTool and haveTool[tCat]) then
                return { [spec] = 1 }, tCat
            end
        end
    end
    return nil, nil
end
