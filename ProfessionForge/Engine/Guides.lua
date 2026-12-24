local _, PF = ...
local Recipes = PF.Engine.Recipes
PF.Engine.Guides = {}
local Guides = PF.Engine.Guides

-- Verified WotLK 1-450 levelling progressions: { upperSkill, spellID_or_group[, batchCrafts][, pool = true] }.
-- The first recipe of a group is the one the guide names, the others are alternatives to it. pool = true marks a group
-- of equals ("any uncommon gem", "any glyph of this skill"), where the market and the player's stock decide.
-- Optional 3rd field marks fixed-count "Save for later" intermediate batches whose output fuels later steps.
-- Pure factual IDs, skill bounds and craft counts only (no copied guide text).
local GUIDES = {
    [171] = {
        slug = "alchemy",
        steps = {
            { 60, 2330, 59 },
            { 110, 2337 },
            { 140, 3447 },
            { 155, { 3173, 7845 } },
            { 185, 7181 },
            { 205, 11449 },
            { 215, 11450 },
            { 230, 11457 },
            { 231, 11459 },
            { 250, { 11460, 15833 } },
            { 265, { 11467, 11461, 11465 } },
            { 285, 17553 },
            { 300, { 17556, 17555 } },
            { 310, { 33732, 33738, 33740 } },
            { 325, { 28545, 28544, 33733 } },
            { 335, { 45061, 33741 } },
            { 340, { 28551, 39638 } },
            { 350, 28555 },
            { 360, 53838 },
            { 365, { 53839, 53841 } },
            { 375, 53842 },
            { 380, { 53812, 53899, 62409 } },
            { 385, 53900 },
            { 395, { 54218, 53847, 62213 } },
            { 405, { 53840, 60367 } },
            { 415, 53905 },
            { 425, { 53837, 53905, 53836 } },
            { 430, { 60350, 57427 } },
            { 435, { 57427, 57425 } },
            { 450, { 53903, 53901, 53902, 54213 }, pool = true },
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
            { 125, { 2668, 2670 } },
            { 140, 3337, 35 },
            { 150, 2672 },
            { 155, 14379 },
            { 165, 3506 },
            { 190, 3501 },
            { 200, 7223 },
            { 210, 9920, 30 },
            { 225, 9928 },
            { 235, 9935 },
            { 250, { 9961, 9964 } },
            { 260, { 16641, 16640 } },
            { 270, 16643 },
            { 275, 16644 },
            { 290, { 16649, 16644, 16652 } },
            { 300, { 16652, 16653 } },
            { 305, { 34607, 29654 } },
            { 316, { 29547, 29545 } },
            { 321, 29552 },
            { 325, 29548 },
            { 335, 32284 },
            { 340, { 29556, 29550 } },
            { 350, 29728 },
            { 360, { 52569, 52568 } },
            { 370, { 54550, 52572 } },
            { 375, { 55835, 52567 } },
            { 380, { 55835, 54917, 52570 } },
            { 385, 54918 },
            { 390, { 54941, 55202 } },
            { 395, 55204 },
            { 400, 59436 },
            { 405, { 54949, 59438, 54552 } },
            { 416, 55206 },
            { 425, 55656 },
            { 430, 55839 },
            { 440, { 59406, 55308, 55307 } },
            { 450, { 55303, 55311, 55302, 55304, 55310, 55312 } },
        },
    },
    [333] = {
        slug = "enchanting",
        steps = {
            { 2, 7421 },
            { 90, 7418 },
            { 100, 7457 },
            { 101, 7795 },
            { 110, { 14807, 7771, 7779 } },
            { 135, 13419 },
            { 155, { 13501, 7863, 13485 } },
            { 156, 13628 },
            { 185, 13536 },
            { 200, 13661 },
            { 201, 13702 },
            { 220, { 13661, 13663, 13659 } },
            { 225, 13746 },
            { 230, { 13815, 13794, 13822 } },
            { 235, { 13836, 13887 } },
            { 250, 13858 },
            { 265, 25127 },
            { 290, 20017 },
            { 299, { 20028, 20016 } },
            { 300, 20051 },
            { 301, 32664 },
            { 310, { 34002, 33991 } },
            { 316, { 27899, 33993, 34001 } },
            { 330, { 33996, 27961, 33990 } },
            { 335, 34009 },
            { 340, 44383 },
            { 350, 28019 },
            { 351, 32665 },
            { 360, { 60609, 27958 } },
            { 375, { 60616, 44592 } },
            { 376, 32667 },
            { 380, { 60616, 44592 } },
            { 385, { 44555, 44623, 60606 } },
            { 395, 60623 },
            { 410, { 44500, 44492, 44513 } },
            { 415, { 44484, 44584, 47766 } },
            { 420, { 44508, 44488, 44529 } },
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
            { 75, 7430 },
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
            { 195, 12590 },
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
            { 425, { 56477, 56476 } },
            { 430, { 56514, 61483, 56465 } },
            { 435, { 56467, 56466 } },
            { 450, { 56462, 56478 } },
        },
    },
    [773] = {
        slug = "inscription",
        steps = {
            { 18, 52738, 17 },
            { 35, { 45382, 48114, 48116 }, pool = true },
            { 53, 52843, 22 },
            { 75, 52739 },
            { 80, 53462, 20 },
            { 90, { 56976, 56955, 57004 }, pool = true },
            { 100, { 56978, 56961, 57009 }, pool = true },
            { 105, 57704, 40 },
            { 110, { 57029, 57120, 57184 }, pool = true },
            { 115, { 57163, 57238, 57265 }, pool = true },
            { 120, { 56971, 56945, 56997 }, pool = true },
            { 125, { 57030, 57121, 57186 }, pool = true },
            { 130, 57706, 10 },
            { 135, { 56951, 56973, 57005 }, pool = true },
            { 140, { 57188, 57031, 57123 }, pool = true },
            { 145, { 57167, 57245, 57269 }, pool = true },
            { 150, 59480 },
            { 155, 57707, 47 },
            { 160, { 56974, 57032 }, pool = true },
            { 165, { 57197, 57125 }, pool = true },
            { 170, { 57271, 57249 }, pool = true },
            { 175, { 56953, 57161 }, pool = true },
            { 180, { 56981, 56994 }, pool = true },
            { 185, { 57020, 57200 }, pool = true },
            { 190, { 57129, 57241 }, pool = true },
            { 200, { 57165, 57277 }, pool = true },
            { 205, 57709, 55 },
            { 210, { 56982, 57023 }, pool = true },
            { 215, { 57201, 57131 }, pool = true },
            { 220, { 57270, 57242 }, pool = true },
            { 225, { 56959, 57151 }, pool = true },
            { 230, { 56979, 57001 }, pool = true },
            { 235, { 57024, 57183 }, pool = true },
            { 240, { 57132, 57244 }, pool = true },
            { 245, { 57154, 57274 }, pool = true },
            { 250, 59488 },
            { 255, 57711, 35 },
            { 260, { 50608, 64259, 64260, 64262 } },
            { 265, { 56957, 57002 }, pool = true },
            { 270, { 57025, 57210 }, pool = true },
            { 275, { 57185, 57216 }, pool = true },
            { 290, 57712 },
            { 305, 57713, 45 },
            { 310, { 57122, 57226 }, pool = true },
            { 315, { 56952, 59338 }, pool = true },
            { 320, { 56991, 57008, 57187 }, pool = true },
            { 325, { 57168, 59339 }, pool = true },
            { 330, { 57275, 56984 }, pool = true },
            { 335, { 57224, 57252 }, pool = true },
            { 340, { 56972, 57033 }, pool = true },
            { 345, { 57113, 59340 }, pool = true },
            { 350, { 57172, 57227 }, pool = true },
            { 355, 57715, 90 },
            { 360, 50610 },
            { 365, 50603 },
            { 370, 58490 },
            { 375, 58482 },
            { 380, 57716, 50 },
            { 386, { 56980, 57006, 57036, 57198, 57225, 57248, 62162 }, pool = true },
            { 400, "northrend_glyphs", pool = true },
            { 405, 50620 },
            { 410, 50611 },
            { 415, 50604 },
            { 420, 58491 },
            { 430, 58483 },
            { 440, { 59497, 59498, 61177 } },
            { 450, { 69385, 59504, 61177 } },
        },
    },
    [755] = {
        slug = "jewelcrafting",
        steps = {
            { 35, 25255, 55 },
            { 50, { 32179, 32178 } },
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
            { 295, { 36526, 26907 } },
            { 300, { 34961, 34960, 26908 } },
            { 325, { 28903, 28910, 28916, 28925, 28938, 28950 }, pool = true },
            { 335, 38068, 12 },
            { 340, { 28905, 28914, 28917, 28936, 28948, 28953 }, pool = true },
            { 350, { 31052, 31051 } },
            { 395, { 53831, 53872, 53852, 53894, 53934, 53859 }, pool = true },
            { 400, { 56193, 56194, 58141, 58142 } },
            { 420, { 58145, 58146, 53947, 53953, 53956, 53969, 53989, 54007 } },
            { 440, { 55402, 55399, 55394, 55386, 56197, 64725, 64726, 64727, 64728 }, pool = true },
            { 450, { 55402, 55399, 55394, 55386, 64726, 56197, 64725, 64727, 64728, 62242 }, pool = true },
        },
    },
    [165] = {
        slug = "leatherworking",
        steps = {
            { 20, 2881 },
            { 45, 2152 },
            { 55, { 9058, 2149 } },
            { 100, 3756 },
            { 120, 3763 },
            { 135, 2167 },
            { 150, 7135 },
            { 155, 20649 },
            { 165, 3818, 20 },
            { 180, 3780 },
            { 190, { 7151, 3776, 9198 } },
            { 200, { 7156, 9201 } },
            { 205, 10487 },
            { 235, 10507 },
            { 250, 10548 },
            { 265, 19058 },
            { 290, 19052 },
            { 300, { 19071, 19072 } },
            { 325, 32456 },
            { 335, 32455, 66 },
            { 350, { 32473, 32465, 32469 } },
            { 380, 50962 },
            { 386, { 50948, 50940 } },
            { 390, { 50947, 50940 } },
            { 405, 50936, 320 },
            { 410, { 51571, 60607 } },
            { 420, { 60601, 60611, 51568 }, pool = true },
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
            { 170, { 8762, 8483 } },
            { 175, 3871 },
            { 185, 3865, 94 },
            { 205, 8791 },
            { 215, 8799 },
            { 220, { 12061, 12049 } },
            { 230, 12053 },
            { 250, 12072 },
            { 260, 18401, 200 },
            { 280, 18402 },
            { 300, { 18417, 18444 } },
            { 325, 26745, 140 },
            { 331, 26747 },
            { 336, 26771 },
            { 346, 26772 },
            { 350, { 26774, 26773 } },
            { 375, 55899, 670 },
            { 380, { 55908, 55904 } },
            { 385, 55906 },
            { 395, 55907 },
            { 400, 55914 },
            { 405, 55900, 170 },
            { 410, 55920 },
            { 415, 55922 },
            { 425, 55924 },
            { 440, 56007 },
            { 446, { 56027, 56025, 56029 }, pool = true },
            { 450, { 56026, 56024, 56028 }, pool = true },
        },
    },
    [186] = {
        path = "mining/overview-leveling-routes",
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
            { 35, 37836 },
            { 40, { 6414, 2539, 2538, 2540 }, pool = true },
            { 75, { 8607, 6414 }, pool = true },
            { 110, { 6499, 2541, 2542, 6415, 6416, 7753, 7754, 7827 }, pool = true },
            { 130, { 2544, 2546, 3370, 25704, 2545 }, pool = true },
            { 175, { 3376, 3398, 6500, 3373 }, pool = true },
            { 225, { 15855, 4094, 7213, 15856, 15861, 15863, 20916, 25954 }, pool = true },
            { 250, { 15933, 15915, 18238, 18239, 18241, 22480 }, pool = true },
            { 275, { 18244, 18243, 46684, 46688, 18240, 18242 }, pool = true },
            { 300, { 18247, 18246, 18245 }, pool = true },
            { 325, { 33284, 33290, 33291 }, pool = true },
            { 350, { 33288, 33287, 33289, 33295, 33293, 33294, 33286, 42296 }, pool = true },
            { 365, { 57421, 45549, 45550, 45551, 45552, 45553, 45563, 45564, 45565, 45566, 45569, 58065 } },
            { 375, { 45553, 45549, 45550, 45551, 45552, 45563, 45564, 45565, 45566, 45569, 58065 }, pool = true },
            { 400, { 53056, 45553, 45549, 45550, 45551, 45552, 45563, 45564, 45565, 45566, 45569, 58065 } },
            { 425, { 45555, 45556, 45557, 45558, 45559, 45567, 45568, 45570, 45571, 57433, 57434, 57435, 57436, 57437, 57438, 57439, 57440, 57441, 57442, 57443 }, pool = true },
            { 450, { 58528, 58527, 45555, 45556, 45557, 45558, 45559, 45567, 45568, 45570, 45571, 57433, 57435, 57436, 57438, 57439, 57440, 57441, 57442, 57443 } },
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

local guideRecipeSet, northrendGlyphSet = {}, nil
local function northrendGlyphs()
    if not northrendGlyphSet then
        northrendGlyphSet = {}
        local n = 0
        for _, id in ipairs(Recipes.List(773)) do
            local y, _, gr = Recipes.Thresholds(id)
            if y == 390 and gr == 405 then n = n + 1; northrendGlyphSet[id] = n end
        end
        northrendGlyphSet[64053] = n + 1
        northrendGlyphSet[61177] = n + 2
    end
    return northrendGlyphSet
end

function Guides.Has(line, mode)
    if mode == "fish" then return line == 185 end
    return GUIDES[line] ~= nil
end

-- True when `id` is explicitly referenced in the Wowhead guide for `line` (allows limited-stock vendor recipes in guide mode).
function Guides.AllowsLimited(line, id)
    local set = guideRecipeSet[line]
    if not set then
        set = {}
        local g = GUIDES[line]
        for _, entry in ipairs(g and g.steps or {}) do
            local spec = entry[2]
            if type(spec) == "number" and spec > 0 then set[spec] = true
            elseif type(spec) == "table" then
                for _, rid in ipairs(spec) do set[rid] = true end
            end
        end
        guideRecipeSet[line] = set
    end
    return set[id] == true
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
            if spec == "northrend_glyphs" then return northrendGlyphs(), nil, true end
            if type(spec) == "table" then
                local set = {}
                for k, id in ipairs(spec) do set[id] = k end
                return set, nil, entry.pool == true
            end
            local tCat = toolCatOfItem and toolCatOfItem(not Recipes.IsEnchant(spec) and Recipes.Product(spec) or nil)
            if not (tCat and haveTool and haveTool[tCat]) then
                return { [spec] = 1 }, tCat
            end
        end
    end
    return nil, nil
end
