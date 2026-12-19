local _, ns = ...

-- Loot optimizer:
--  * gear scoring: a weight per stat for your class and talent tree (the tree with the most points, or the profile
--    you pick), hit counted only up to its cap, gear your class cannot wear left out; weights and caps can be changed
--  * tooltip: how a piece of gear compares with what you wear in that slot
--  * a window when you loot something better than what you wear: why it is better, by how much, put it on
--  * a window when your bags are full while looting: the cheapest item in your bags, swap / delete / next / ignore
-- The default weights are Pawn Forever's (WeightData.lua): one set for levelling, one for the highest level.
local LO = {}
ns.LootOpt = LO

local floor, max, min, abs, fmt = math.floor, math.max, math.min, math.abs, string.format
local function L() return ns.L end
local function db() return ns.db.lootopt end
local function on(key) local d = db(); return d.enabled and (key == nil or d[key]) end

-- Stats ------------------------------------------------------------------------------
-- Pawn's stat names, and the item stat names the client may use for them. Weapon damage per second is ranged or
-- melee by the weapon's slot.
local STAT_KEYS = {
    Strength = { "ITEM_MOD_STRENGTH_SHORT" }, Agility = { "ITEM_MOD_AGILITY_SHORT" },
    Stamina = { "ITEM_MOD_STAMINA_SHORT" }, Intellect = { "ITEM_MOD_INTELLECT_SHORT" }, Spirit = { "ITEM_MOD_SPIRIT_SHORT" },
    Ap = { "ITEM_MOD_ATTACK_POWER_SHORT" }, Rap = { "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
    FeralAp = { "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
    SpellDamage = { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
    Healing = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
    Mp5 = { "ITEM_MOD_POWER_REGEN0_SHORT", "ITEM_MOD_MANA_REGENERATION_SHORT" },
    Hp5 = { "ITEM_MOD_HEALTH_REGEN_SHORT", "ITEM_MOD_HEALTH_REGENERATION_SHORT" },
    CritRating = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT",
        "ITEM_MOD_CRIT_SPELL_RATING_SHORT" },
    HitRating = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT",
        "ITEM_MOD_HIT_SPELL_RATING_SHORT" },
    HasteRating = { "ITEM_MOD_HASTE_RATING_SHORT" }, ExpertiseRating = { "ITEM_MOD_EXPERTISE_RATING_SHORT" },
    DefenseRating = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" }, DodgeRating = { "ITEM_MOD_DODGE_RATING_SHORT" },
    ParryRating = { "ITEM_MOD_PARRY_RATING_SHORT" }, BlockRating = { "ITEM_MOD_BLOCK_RATING_SHORT" },
    BlockValue = { "ITEM_MOD_BLOCK_VALUE_SHORT" }, Armor = { "RESISTANCE0_NAME" },
    MeleeDps = { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" }, RangedDps = {},
    Health = { "ITEM_MOD_HEALTH_SHORT" }, Mana = { "ITEM_MOD_MANA_SHORT" },
    FireResist = { "RESISTANCE2_NAME", "ITEM_MOD_FIRE_RESISTANCE_SHORT" },
    NatureResist = { "RESISTANCE3_NAME", "ITEM_MOD_NATURE_RESISTANCE_SHORT" },
    FrostResist = { "RESISTANCE4_NAME", "ITEM_MOD_FROST_RESISTANCE_SHORT" },
    ShadowResist = { "RESISTANCE5_NAME", "ITEM_MOD_SHADOW_RESISTANCE_SHORT" },
    ArcaneResist = { "RESISTANCE6_NAME", "ITEM_MOD_ARCANE_RESISTANCE_SHORT" },
    -- damage of one spell school (Forever names these as item stats)
    FireSpellDamage = { "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT" }, FrostSpellDamage = { "ITEM_MOD_FROST_DAMAGE_DONE_SHORT" },
    NatureSpellDamage = { "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT" }, ShadowSpellDamage = { "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT" },
    ArcaneSpellDamage = { "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT" }, HolySpellDamage = { "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT" },
    -- weighted by the source since its raid update (December 2026)
    ArmorPenetration = { "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", "ITEM_MOD_ARMOR_PENETRATION_SHORT" },
    SpellPenetration = { "ITEM_MOD_SPELL_PENETRATION_SHORT" },
}
local ORDER = { "Strength", "Agility", "Stamina", "Intellect", "Spirit", "Ap", "Rap", "FeralAp", "SpellDamage", "Healing",
    "FireSpellDamage", "FrostSpellDamage", "NatureSpellDamage", "ShadowSpellDamage", "ArcaneSpellDamage", "HolySpellDamage",
    "Mp5", "Hp5", "CritRating", "HitRating", "HasteRating", "ExpertiseRating", "ArmorPenetration", "SpellPenetration", "DefenseRating", "DodgeRating",
    "ParryRating", "BlockRating", "BlockValue", "Armor", "MeleeDps", "RangedDps", "Health", "Mana", "FireResist",
    "FrostResist", "NatureResist", "ShadowResist", "ArcaneResist" }
LO.ORDER = ORDER
local FROM = {}
for key, list in pairs(STAT_KEYS) do for _, k in ipairs(list) do FROM[k] = key end end
-- chances in percent; a client that gives ratings instead gets them roughly turned into percent
local PERCENT = { CritRating = true, HitRating = true, HasteRating = true, ExpertiseRating = true, DodgeRating = true,
    ParryRating = true, BlockRating = true }
-- names where the client has none of its own
local OWN_NAME = { RangedDps = "STAT_RANGEDDPS", FeralAp = "STAT_FERALAP", Hp5 = "STAT_HPFIVE", HasteRating = "STAT_HASTE",
    ExpertiseRating = "STAT_EXPERTISE", MeleeDps = "STAT_MELEEDPS", ArmorPenetration = "STAT_ARMORPEN",
    SpellPenetration = "STAT_SPELLPEN" }

function LO.StatName(key)
    if OWN_NAME[key] and L()[OWN_NAME[key]] then return L()[OWN_NAME[key]] end
    for _, k in ipairs(STAT_KEYS[key] or {}) do
        local g = _G[k]
        if type(g) == "string" and g ~= "" and not g:find("%%") then return g end
    end
    return key
end

local function class() return select(2, UnitClass("player")) end

-- Profiles -----------------------------------------------------------------------------

-- The talent trees (Forever: three per class): name and points spent
-- Forever: one trait tree per class, split into three groups (the talent trees) with their own points; read for the
-- active spec group (primary / secondary) through the client's specialization and traits functions
local function traitSpecs(want)
    local SI, T = C_SpecializationInfo, C_Traits
    if not (SI and T and SI.GetActiveSpecGroup and SI.GetCombatConfigIDForSpecGroup and T.GetConfigInfo
        and T.GetGroupDisplayInfoByTreeID and T.GetGroupCurrencyInfo) then return nil end
    local ok, group = pcall(SI.GetActiveSpecGroup)
    if want then ok, group = true, want end
    local config = ok and group and select(2, pcall(SI.GetCombatConfigIDForSpecGroup, group))
    if type(config) ~= "number" then return nil end
    local okI, info = pcall(T.GetConfigInfo, config)
    local tree = okI and info and info.treeIDs and info.treeIDs[1]
    if not tree then return nil end
    local okD, groups = pcall(T.GetGroupDisplayInfoByTreeID, tree)
    if not okD or type(groups) ~= "table" or #groups == 0 then return nil end
    local ids = {}
    for _, g in ipairs(groups) do ids[#ids + 1] = g.groupID end
    local spent = {}
    local okC, currency = pcall(T.GetGroupCurrencyInfo, config, ids)
    for _, c in ipairs(okC and currency or {}) do
        local ci = c.currencyInfos and c.currencyInfos[1]
        if ci and c.traitNodeGroupID then spent[c.traitNodeGroupID] = ci.spent or 0 end
    end
    table.sort(groups, function(x, y) return (x.orderIndex or 0) < (y.orderIndex or 0) end)
    local list = {}
    for i, g in ipairs(groups) do
        if i > 3 then break end
        list[i] = { name = g.displayName or ("#" .. i), points = spent[g.groupID] or 0 }
    end
    return list
end

-- group: a spec group (1 primary, 2 secondary) instead of the active one; only where the client tells it per group
function LO.Specs(group)
    local traits = traitSpecs(group)
    if group then return traits end
    if traits then
        local pts = {}
        for i, sp in ipairs(traits) do pts[i] = sp.points end
        ns.Debug.Set("lootSpecs", { via = "traits", points = pts })
        return traits
    end
    local list = {}
    local n = GetNumTalentTabs and GetNumTalentTabs() or 0
    -- clients with specializations instead of talent tabs: the active one counts as the one with the points
    if n == 0 and GetSpecialization and GetSpecializationInfo then
        local active = GetSpecialization()
        for i = 1, 3 do
            local ok, _, name = pcall(GetSpecializationInfo, i)
            if ok and type(name) == "string" then list[i] = { name = name, points = (i == active) and 1 or 0 } end
        end
        ns.Debug.Set("lootSpecs", { via = "specialization", active = active, count = #list })
        return list
    end
    for i = 1, min(n, 3) do
        local r = { GetTalentTabInfo(i) }
        local name = type(r[2]) == "string" and r[2] or (type(r[1]) == "string" and r[1]) or ("#" .. i)
        local points = type(r[5]) == "number" and r[5] or (type(r[3]) == "number" and r[3]) or 0
        list[i] = { name = name, points = points }
    end
    return list
end

local function data(cls) return ns.WeightData[cls or class()] end

-- a profile's name in the client's language: ours (Locale), else Pawn's
local function profileName(key, d)
    local own = L()["PROFILE_" .. key:upper()]
    if own and own ~= "PROFILE_" .. key:upper() then return own end
    return d.profiles[key].label
end

-- the profiles of a class: its talent trees first (named as the game names them), then the extra ones
function LO.Profiles(cls)
    local d = data(cls)
    if not d then return {} end
    local specs = (not cls or cls == class()) and LO.Specs() or {}
    ns.Debug.Set("lootTalentTabs", { count = #specs, first = specs[1] and specs[1].name })
    local list, seen = {}, {}
    for i, key in ipairs(d.tabs) do
        local game = specs[i] and specs[i].name
        if game and game:find("^#") then game = nil end
        -- the druid's feral tree rates for the cat; the game's tree name would hide that
        if key == "feral" then game = nil end
        list[#list + 1] = { key = key, label = game or profileName(key, d) }
        seen[key] = true
    end
    for _, key in ipairs(d.order) do
        if not seen[key] then list[#list + 1] = { key = key, label = profileName(key, d) } end
    end
    return list
end

-- the profile rated for: the one picked, or the talent tree with the most points (below level 10 the first)
function LO.Profile(cls)
    local d = data(cls)
    if not d then return nil end
    local pick = db().spec
    if type(pick) == "string" and d.profiles[pick] then return pick end
    if type(pick) == "number" and d.tabs[pick] then return d.tabs[pick] end   -- picked before profiles existed
    local best, bestPts = 1, -1
    for i, sp in ipairs(LO.Specs()) do if sp.points > bestPts then best, bestPts = i, sp.points end end
    return d.tabs[best] or d.tabs[1]
end
LO.Spec = LO.Profile

-- Dual spec: the two profiles rated for, each picked or "auto" (the tree with the most points in that spec group:
-- 1 the primary, 2 the secondary). Where the client does not tell a group's points: the first spec the profile the
-- optimizer rates for anyway, the second the next talent tree. nil while dual spec is off.
local function bestOf(specs, d)
    if type(specs) ~= "table" or #specs == 0 then return nil end
    local best, bestPts = nil, 0
    for i, sp in ipairs(specs) do if (sp.points or 0) > bestPts then best, bestPts = i, sp.points end end
    return best and d.tabs[best]
end
function LO.DualProfiles(cls)
    local o = db()
    if not o.dual then return nil end
    local d = data(cls)
    if not d then return nil end
    local function pick(v, group)
        if type(v) == "string" and d.profiles[v] then return v end
        return bestOf(LO.Specs(group), d)
    end
    local a = pick(o.dualA, 1) or LO.Profile(cls)
    local b = pick(o.dualB, 2)
    if not b then
        for _, key in ipairs(d.tabs) do if key ~= a then b = key break end end
    end
    return { a, b or a }
end

function LO.ProfileLabel(key, cls)
    for _, p in ipairs(LO.Profiles(cls)) do if p.key == key then return p.label end end
    return key or "?"
end

local function maxLevel() return (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60 end

-- weights: Pawn Forever's (levelling below the highest level), your own on top
function LO.Weights(cls, profile)
    cls = cls or class()
    profile = profile or LO.Profile(cls)
    local d = data(cls)
    local prof = d and d.profiles[profile]
    local base = {}
    if prof then
        local set = (UnitLevel("player") or 1) >= maxLevel() and prof.max or prof.leveling
        for k, v in pairs(set) do if STAT_KEYS[k] then base[k] = v end end
    end
    local own = db().weights[cls] and db().weights[cls][profile]
    local w = {}
    for k, v in pairs(base) do w[k] = v end
    for k, v in pairs(type(own) == "table" and own or {}) do w[k] = v end
    return w, base
end

-- hit cap in percent: spells for casters and healers, white melee for everyone else
function LO.Caps(cls, profile)
    cls = cls or class()
    profile = profile or LO.Profile(cls)
    local own = db().caps[cls] and db().caps[cls][profile]
    if type(own) == "number" then return { HitRating = own } end
    local _, w = LO.Weights(cls, profile)
    local caster = max(w.SpellDamage or 0, w.Healing or 0) >= 0.5 and (w.Strength or 0) < 0.5 and (w.Agility or 0) < 0.5
    return { HitRating = caster and 16 or 9 }
end

-- Export / import of one profile's weights and cap: one line to copy and paste,
-- "FQPW2;MAGE;fire;SpellDamage=1;Intellect=0.9;...;cap=16"
function LO.Export(cls, profile)
    cls = cls or class()
    profile = profile or LO.Profile(cls)
    local w = LO.Weights(cls, profile)
    local parts = { "FQPW2", cls, tostring(profile) }
    for _, key in ipairs(ORDER) do
        if (w[key] or 0) ~= 0 then parts[#parts + 1] = key .. "=" .. tostring(floor(w[key] * 1000 + 0.5) / 1000) end
    end
    parts[#parts + 1] = "cap=" .. LO.Caps(cls, profile).HitRating
    return table.concat(parts, ";")
end

-- applies a line from Export to your class and current profile; returns the number of values or nil, error
function LO.Import(text)
    if type(text) ~= "string" then return nil, "empty" end
    local parts = {}
    for part in text:gmatch("[^;%s]+") do parts[#parts + 1] = part end
    if parts[1] ~= "FQPW2" then return nil, "format" end
    local cls, profile = class(), LO.Profile()
    local d = db()
    local weights, cap, n = {}, nil, 0
    for i = 4, #parts do
        local k, v = parts[i]:match("^(%w+)=([%d%.]+)$")
        v = tonumber(v)
        if k and v then
            if k == "cap" then cap = v; n = n + 1
            elseif STAT_KEYS[k] then weights[k] = v; n = n + 1 end
        end
    end
    if n == 0 then return nil, "empty" end
    -- every stat not named counts nothing
    for _, key in ipairs(ORDER) do if weights[key] == nil then weights[key] = 0 end end
    d.weights[cls] = d.weights[cls] or {}
    d.weights[cls][profile] = weights
    if cap then
        d.caps[cls] = type(d.caps[cls]) == "table" and d.caps[cls] or {}
        d.caps[cls][profile] = cap
    end
    return n
end

-- Proficiency ------------------------------------------------------------------------

-- armor subclasses (class 4): 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield, 7 libram, 8 idol, 9 totem; the number
-- is the level from which the class may wear it
local ARMOR = {
    WARRIOR = { [1] = 1, [2] = 1, [3] = 1, [4] = 40, [6] = 1 }, PALADIN = { [1] = 1, [2] = 1, [3] = 1, [4] = 40, [6] = 1, [7] = 1 },
    HUNTER = { [1] = 1, [2] = 1, [3] = 40 }, ROGUE = { [1] = 1, [2] = 1 }, PRIEST = { [1] = 1 },
    SHAMAN = { [1] = 1, [2] = 1, [3] = 40, [6] = 1, [9] = 1 }, MAGE = { [1] = 1 }, WARLOCK = { [1] = 1 },
    DRUID = { [1] = 1, [2] = 1, [8] = 1 },
}
-- weapon subclasses (class 2) a class can learn
local WEAPON = {
    WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
    HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }, ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 },
    PRIEST = { 4, 10, 15, 19 }, SHAMAN = { 0, 1, 4, 5, 10, 13, 15 }, MAGE = { 7, 10, 15, 19 },
    WARLOCK = { 7, 10, 15, 19 }, DRUID = { 4, 5, 10, 13, 15 },
}
local DUAL = { WARRIOR = true, ROGUE = true, HUNTER = true }

-- The weapon skill each weapon subclass needs (a passive spell once learned at the weapon master): a weapon your
-- class could learn but you have not learned yet is not offered either (a paladin without one-handed axes).
local SKILL = { [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200, [7] = 201, [8] = 202,
    [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567, [18] = 5011, [19] = 5009 }
local function knownSpell(id)
    if IsPlayerSpell then local ok, yes = pcall(IsPlayerSpell, id); if ok and yes then return true end end
    if IsSpellKnown then local ok, yes = pcall(IsSpellKnown, id); if ok and yes then return true end end
    return false
end
-- the weapon skills you have learned: { [subID] = true }; nil when the client tells none (then nothing is left out)
function LO.WeaponSkills()
    local out, any = {}, false
    for sub, spell in pairs(SKILL) do
        if knownSpell(spell) then out[sub] = true; any = true end
    end
    local names = {}
    for sub in pairs(out) do names[#names + 1] = sub end
    table.sort(names)
    ns.Debug.Set("weaponSkills", any and table.concat(names, ",") or "none readable")
    return any and out or nil
end

-- Mail and plate are learned from the class trainer at 40 (hunter, shaman: mail; warrior, paladin: plate): not
-- offered before that, even at level 40. Read from the armor skill (a passive spell): Mail 8737, Plate Mail 750. When
-- the client tells no armor skill at all (not even Cloth 9078), only the level counts.
local ARMOR_SKILL = { [3] = 8737, [4] = 750 }
function LO.ArmorLearned(subID)
    local spell = ARMOR_SKILL[subID]
    if not spell then return true end
    if knownSpell(spell) then return true end
    local readable = knownSpell(9078) or knownSpell(9077)
    ns.Debug.Set("armorSkill", { sub = subID, known = false, readable = readable })
    return not readable
end

local function canWear(classID, subID, cls)
    cls = cls or class()
    if classID == 4 then
        if subID == 0 then return true end
        local lvl = ARMOR[cls] and ARMOR[cls][subID]
        if lvl == nil or (UnitLevel("player") or 1) < lvl then return false end
        -- your own class: the armor skill learned at the trainer
        if lvl > 1 and cls == class() and not LO.ArmorLearned(subID) then return false end
        return true
    elseif classID == 2 then
        local can = false
        for _, s in ipairs(WEAPON[cls] or {}) do if s == subID then can = true end end
        if not can then return false end
        -- your own class: only weapons you have learned (fishing poles and the like have no skill and stay)
        if cls == class() and SKILL[subID] then
            local known = LO.WeaponSkills()
            if known and not known[subID] then return false end
        end
        return true
    end
    return false
end

-- Class-bound items ("Classes: Rogue" in the tooltip): only for the classes named there. Read from the item's tooltip
-- data, the class compared in its male and female name; the answer is kept per item.
local classOk = {}
local function classAllowed(link)
    local id = link and tonumber(tostring(link):match("item:(%d+)"))
    if not id then return true end
    if classOk[id] ~= nil then return classOk[id] end
    local TI = C_TooltipInfo
    local data = TI and TI.GetHyperlink and select(2, pcall(TI.GetHyperlink, link))
    if type(data) ~= "table" or type(data.lines) ~= "table" or not ITEM_CLASSES_ALLOWED then return true end
    local pattern = "^" .. ITEM_CLASSES_ALLOWED:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    local _, cls = UnitClass("player")
    local names = {}
    for _, t in ipairs({ LOCALIZED_CLASS_NAMES_MALE, LOCALIZED_CLASS_NAMES_FEMALE }) do
        if t and t[cls] then names[#names + 1] = t[cls] end
    end
    local mine = UnitClass("player")
    if mine then names[#names + 1] = mine end
    local ok = true
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not ns.Secret(text) then
            local list = text:match(pattern)
            if list then
                ok = false
                for part in list:gmatch("[^,]+") do
                    part = part:gsub("^%s+", ""):gsub("%s+$", "")
                    for _, n in ipairs(names) do if part == n then ok = true end end
                end
                break
            end
        end
    end
    classOk[id] = ok
    return ok
end
LO.ClassAllowed = classAllowed

-- equip location -> inventory slots
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

-- Scoring -----------------------------------------------------------------------------

local seenKeys = {}
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }
function LO.Stats(link)
    if not link then return nil end
    local get = (C_Item and C_Item.GetItemStats) or GetItemStats
    if not get then return nil end
    local ok, raw = pcall(get, link)
    if not ok or type(raw) ~= "table" then return nil end
    local s = {}
    for k, v in pairs(raw) do
        local key = FROM[k]
        seenKeys[k] = true
        if key and type(v) == "number" then
            if PERCENT[key] and v > 6 then v = v / 14 end
            s[key] = (s[key] or 0) + v
        end
    end
    -- a ranged weapon's damage per second is ranged damage
    if s.MeleeDps then
        local loc = select(9, ns.ItemInfo(link))
        if RANGED[loc] then s.RangedDps, s.MeleeDps = s.MeleeDps, nil end
    end
    return s
end

-- score of a stat table; room: how much hit (percent) still counts
local function score(stats, w, room)
    if not stats then return 0 end
    local total = 0
    for key, v in pairs(stats) do
        if key == "HitRating" and room then v = min(v, max(0, room.HitRating)) end
        total = total + (w[key] or 0) * v
    end
    return total
end

local function equipped(slot)
    return GetInventoryItemLink and GetInventoryItemLink("player", slot)
end

-- hit already on your gear, without one slot
local function hitWithout(skip)
    local hit = 0
    for slot = 1, 18 do
        if slot ~= skip then
            local st = LO.Stats(equipped(slot))
            if st then hit = hit + (st.HitRating or 0) end
        end
    end
    return hit
end

local function roomFor(slot, caps)
    return { HitRating = caps.HitRating - hitWithout(slot) }
end

local function info(link)
    local name, _, quality, _, minLevel, _, _, _, equipLoc, icon, sellPrice, classID, subID, bind = ns.ItemInfo(link)
    if not name then return nil end
    return { name = name, quality = quality, minLevel = minLevel or 0, equipLoc = equipLoc, icon = icon,
        sellPrice = sellPrice or 0, classID = classID, subID = subID, bind = bind }
end

-- Compares an item with what you wear. Returns nil (not gear, cannot wear it, no data) or
-- { pct, new, old, slot, oldLink, empty, level, newStats, oldStats }
function LO:Compare(link, profile)
    local i = info(link)
    if not i or not i.equipLoc or i.equipLoc == "" then return nil end
    local slots = SLOTS[i.equipLoc]
    if not slots then return nil end
    if not canWear(i.classID, i.subID) then return nil end
    -- an item only some classes may wear (a rogues' mask, say)
    if not classAllowed(link) then return nil end
    local newStats = LO.Stats(link)
    if not newStats then return nil end
    profile = profile or LO.Profile()
    local w, caps = LO.Weights(nil, profile), LO.Caps(nil, profile)
    local cls = class()
    local mainLink = equipped(16)
    local mainInfo = mainLink and info(mainLink)
    local twoHanded = mainInfo and mainInfo.equipLoc == "INVTYPE_2HWEAPON"
    local best
    local function consider(slot, oldScore, oldLink, oldStats)
        local newScore = score(newStats, w, roomFor(slot, caps))
        local r = { new = newScore, old = oldScore, slot = slot, oldLink = oldLink, newStats = newStats, oldStats = oldStats }
        r.empty = not oldLink
        -- against a worn piece worth nothing for you, anything that counts is far better
        if oldScore > 0 then r.pct = (newScore - oldScore) / oldScore * 100
        elseif newScore > 0 then r.pct = math.huge end
        if not best or (newScore - oldScore) > (best.new - best.old) then best = r end
    end
    if i.equipLoc == "INVTYPE_2HWEAPON" then
        -- against main and off hand together
        local off = equipped(17)
        local ms, os = LO.Stats(mainLink), LO.Stats(off)
        local old = score(ms, w, roomFor(16, caps)) + score(os, w, roomFor(17, caps))
        local both = {}
        for _, t in ipairs({ ms or {}, os or {} }) do for k, v in pairs(t) do both[k] = (both[k] or 0) + v end end
        consider(16, old, mainLink or off, both)
    else
        for _, slot in ipairs(slots) do
            local ok = true
            if slot == 17 and i.equipLoc == "INVTYPE_WEAPON" and not DUAL[cls] then ok = false end
            if slot == 17 and twoHanded then ok = false end   -- an off hand next to a two-hander: no verdict
            if ok then
                local old = equipped(slot)
                local os = LO.Stats(old)
                consider(slot, score(os, w, roomFor(slot, caps)), old, os)
            end
        end
    end
    if best then
        best.level = i.minLevel > (UnitLevel("player") or 1) and i.minLevel or nil
        best.profile = profile
    end
    ns.Debug.Set("lootStatKeys", seenKeys)
    return best
end

-- how far ahead a result is, for picking the better of two: an empty slot filled first, then the percentage
local function gain(r)
    if r.empty then return (r.new or 0) > 0 and math.huge or -math.huge end
    return r.pct or -math.huge
end

-- The rating for each profile rated for: one, or with dual spec both (each with its own percentage). Returns the
-- better of them (what the window and the offer go by) and the list in the order of the specs; nil when the
-- piece cannot be rated.
function LO:Rate(link)
    local dual = LO.DualProfiles()
    if not dual then
        local r = self:Compare(link)
        return r, r and { r }
    end
    local list = {}
    for n, p in ipairs(dual) do
        local r = self:Compare(link, p)
        if not r then return nil end
        list[n] = r
    end
    local best = list[1]
    if gain(list[2]) > gain(best) then best = list[2] end
    return best, list
end

-- Another player's gain from an item (loot rolls: Upgrade %): their class, the profile their group role suggests, and
-- the gear we saw when inspecting them (slot -> link). Our weights only; no hit cap (we do not know their hit). The
-- percentage, or nil when it cannot be told (not gear for that class, nothing seen).
local ROLE_PROFILE = {
    TANK = { "protection", "bear", "enhancement_tank" },
    HEALER = { "restoration", "holy", "discipline" },
}
function LO.ProfileForRole(cls, role)
    local d = data(cls)
    if not d then return nil end
    for _, key in ipairs(ROLE_PROFILE[role] or {}) do if d.profiles[key] then return key end end
    -- a damage dealer: the first tree that is neither a tank's nor a healer's
    local avoid = {}
    for _, list in pairs(ROLE_PROFILE) do for _, k in ipairs(list) do avoid[k] = true end end
    for _, key in ipairs(d.tabs) do if not avoid[key] or (cls == "PALADIN" and key == "retribution") then return key end end
    return d.tabs[1]
end
-- another player's profile from the points in their talent trees (seen by inspecting): the tree with the most;
-- nil without points (below level 10, or the client did not tell)
-- an item worn in a slot (so a percentage can come): not a pattern, a bag or a quest item
function LO.Equippable(link)
    local i = info(link)
    return i and i.equipLoc and SLOTS[i.equipLoc] and true or false
end
function LO.ProfileForTalents(cls, points)
    local d = data(cls)
    if not (d and type(points) == "table") then return nil end
    local best, bestPts = nil, 0
    for i, n in ipairs(points) do if (n or 0) > bestPts then best, bestPts = i, n end end
    return best and d.tabs[best] or nil
end
-- the talent points per tree of the unit being inspected
function LO.InspectedTalents()
    if not GetTalentTabInfo then return nil end
    local n = (GetNumTalentTabs and GetNumTalentTabs(true)) or 3
    local list, any = {}, false
    for i = 1, math.min(n or 3, 3) do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i, true)
        local r = ok and { a, b, c, d, e } or {}
        local points = type(r[5]) == "number" and r[5] or (type(r[3]) == "number" and r[3]) or 0
        list[i] = points
        if points > 0 then any = true end
    end
    return any and list or nil
end
function LO.CompareFor(link, cls, role, gear, talents)
    local i = info(link)
    if not (i and i.equipLoc and SLOTS[i.equipLoc] and cls and data(cls)) then return nil end
    if not canWear(i.classID, i.subID, cls) then return false end   -- the class cannot wear it (shown as such)
    local newStats = LO.Stats(link)
    if not newStats then return nil end
    local profile = LO.ProfileForTalents(cls, talents) or LO.ProfileForRole(cls, role)
    local w = LO.Weights(cls, profile)
    local new = score(newStats, w)
    local best
    for _, slot in ipairs(SLOTS[i.equipLoc]) do
        local old = gear and gear[slot]
        local pct
        if old then
            -- a worn piece: its stats may still be loading (nothing yet, asked again), and a piece without a counted
            -- stat (only armour) gives no fair percentage, so none rather than a wrong "empty slot"
            local oldStats = LO.Stats(old)
            if not oldStats then return nil end
            local oldScore = score(oldStats, w)
            if oldScore > 0 then pct = (new - oldScore) / oldScore * 100 end
        elseif new > 0 then
            pct = math.huge   -- really nothing worn there
        end
        if pct and (not best or pct > best) then best = pct end
    end
    return best
end

-- Tooltip ------------------------------------------------------------------------------

local function isEquipped(link)
    for slot = 1, 19 do if equipped(slot) == link then return true end end
    return false
end

local function signed(v, key)
    local s = key and PERCENT[key] and fmt("%.1f %%", abs(v)) or tostring(floor(abs(v) + 0.5))
    if ns.language ~= "enUS" and ns.language ~= "zhCN" then s = s:gsub("%.", ",") end
    return (v >= 0 and "+" or "-") .. s
end

-- what changes against the worn piece, the weighted most important first: { text, r, g, b }
function LO.Diffs(r, limit)
    local w = LO.Weights(nil, r.profile)
    local diff = {}
    for _, key in ipairs(ORDER) do
        local d = ((r.newStats or {})[key] or 0) - ((r.oldStats or {})[key] or 0)
        if abs(d) > 0.001 and (PERCENT[key] or abs(d) >= 0.5) then
            diff[#diff + 1] = { key = key, d = d, weight = abs(d * (w[key] or 0)), counted = (w[key] or 0) > 0 }
        end
    end
    table.sort(diff, function(a, b)
        if a.weight ~= b.weight then return a.weight > b.weight end
        return abs(a.d) > abs(b.d)
    end)
    -- only the number is coloured (green more, red less, neutral when it is not rated); the name stays white
    local out = {}
    for n = 1, min(#diff, limit or 8) do
        local e = diff[n]
        local col = not e.counted and "|cffd8d8d8" or (e.d > 0 and "|cff20ff20" or "|cffff5050")
        out[n] = { col .. signed(e.d, e.key) .. "|r " .. LO.StatName(e.key), 1, 1, 1 }
    end
    return out
end

-- Why a piece rates better: each stat that changes with worn and new value, and what the change is worth for the
-- profile you are rated for (weight times change, in points of the rating). The biggest effect first; stats your
-- profile does not count come last. { { key, name, old, new, d, weight, points, counted } }
function LO.Breakdown(r, limit)
    local w = LO.Weights(nil, r.profile)
    local out = {}
    for _, key in ipairs(ORDER) do
        local old, new = (r.oldStats or {})[key] or 0, (r.newStats or {})[key] or 0
        local d = new - old
        if abs(d) > 0.001 and (PERCENT[key] or abs(d) >= 0.5) then
            local wt = w[key] or 0
            out[#out + 1] = { key = key, name = LO.StatName(key), old = old, new = new, d = d, weight = wt,
                points = d * wt, counted = wt > 0 }
        end
    end
    table.sort(out, function(a, b)
        if a.counted ~= b.counted then return a.counted end
        if abs(a.points) ~= abs(b.points) then return abs(a.points) > abs(b.points) end
        return abs(a.d) > abs(b.d)
    end)
    for n = #out, (limit or 8) + 1, -1 do out[n] = nil end
    return out
end

-- a stat value as shown in the table: whole numbers, percent stats with one decimal, the decimal sign of the language
local function plain(v, key)
    local s = key and PERCENT[key] and fmt("%.1f %%", v) or tostring(floor(v + 0.5))
    if ns.language ~= "enUS" and ns.language ~= "zhCN" then s = s:gsub("%.", ",") end
    return s
end
local function points(v)
    local s = fmt("%.1f", v)
    if ns.language ~= "enUS" and ns.language ~= "zhCN" then s = s:gsub("%.", ",") end
    return s
end
LO.Plain, LO.Points = plain, points

function LO:Tooltip(tt, data)
    if not on("tooltip") then return end
    if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end   -- not on the comparison tooltips
    local _, link = tt:GetItem()
    if not link or ns.Secret(link) or isEquipped(link) then return end
    local r, list = self:Rate(link)
    if not r then return end
    local function verdict(x)
        if x.empty then return L().LO_TT_EMPTY, 0.12, 1, 0 end
        if not x.pct then return nil end
        -- the percentage alone: its colour says better or worse
        if x.pct >= 1 then return x.pct > 300 and "> +300 %" or ("+" .. floor(x.pct + 0.5) .. " %"), 0.12, 1, 0 end
        if x.pct <= -1 then return "-" .. floor(-x.pct + 0.5) .. " %", 1, 0.3, 0.3 end
        return "± 0 %", 0.7, 0.7, 0.7
    end
    local lines = {}
    for _, x in ipairs(list) do
        local text, cr, cg, cb = verdict(x)
        if text then
            -- each line names the spec it is rated for: "Fire: +12 %" (with dual spec one line per spec)
            if not x.empty then text = "|cffffffff" .. LO.ProfileLabel(x.profile) .. ":|r " .. text end
            lines[#lines + 1] = { text, cr, cg, cb }
        end
    end
    if #lines == 0 then return end
    if r.level then
        if #lines == 1 then lines[1][1] = lines[1][1] .. "  |cffff8040" .. L().LO_FROM_LEVEL:format(r.level) .. "|r"
        else lines[#lines + 1] = { L().LO_FROM_LEVEL:format(r.level), 1, 0.5, 0.25 } end
    end
    -- shown in our own small tooltip right below the item's (see below): nothing mixes with other addons' lines
    tt.fqpLoot = { text = lines[1][1], r = lines[1][2], g = lines[1][3], b = lines[1][4], lines = lines, diffs = LO.Diffs(r, 8) }
end

-- a tiny font for the gap below the heading of our tooltip
local gapFont
function LO.GapFont()
    if not gapFont then
        gapFont = CreateFont("ForeverQoLPanelGapFont")
        local file = GameTooltipText and GameTooltipText:GetFont()
        gapFont:SetFont(file or ns.FontFile(), 4, "")
    end
    return gapFont
end

-- Our tooltip below the item tooltip, as wide as it; above it when there is no room below
local tip
local function ourTip()
    if not tip then
        tip = CreateFrame("GameTooltip", "ForeverQoLPanelLootTip", UIParent, "GameTooltipTemplate")
        tip:SetFrameStrata("TOOLTIP")
    end
    return tip
end

-- the comparison (fqpLoot) and what disenchanting gives (fqpDE, Disenchant.lua), each when there is one
local function place(tt)
    local line, de, owner = tt.fqpLoot, tt.fqpDE, tt.fqpOwner
    local t = ourTip()
    if not (line or de or owner) or not tt:IsShown() then
        if t.owner == tt then t:Hide() end
        return
    end
    t.owner = tt
    t:SetOwner(tt, "ANCHOR_NONE")
    t:ClearLines()
    t:SetScale(tt:GetScale() or 1)
    t:AddDoubleLine("|T" .. ns.Tex("icon") .. ":12:12:0:0|t " .. ns.title, " ", 0.8, 0.8, 0.8, 1, 1, 1)
    t:AddLine(" ")
    if line then
        for _, l in ipairs(line.lines or { { line.text, line.r, line.g, line.b } }) do t:AddLine(l[1], l[2], l[3], l[4], true) end
        for _, d in ipairs(line.diffs or {}) do t:AddLine("   " .. d[1], d[2], d[3], d[4]) end
    end
    if de then
        if line then t:AddLine(" ") end
        for _, d in ipairs(de) do t:AddLine(d[1], d[2], d[3], d[4]) end
    end
    -- who in the group may loot a dead enemy (LootIgnore.lua)
    if owner then
        if line or de then t:AddLine(" ") end
        for _, d in ipairs(owner) do t:AddLine(d[1], d[2], d[3], d[4]) end
    end
    -- fonts per line: the first would get the big heading font (here the normal one, grey, like a source note),
    -- the second is a small gap below it, the rest the normal tooltip font
    for n = 1, (t:NumLines() or 0) do
        local fs = _G["ForeverQoLPanelLootTipTextLeft" .. n]
        if fs then fs:SetFontObject(n == 2 and LO.GapFont() or GameTooltipText) end
    end
    if t.SetMinimumWidth then t:SetMinimumWidth(0) end
    t:Show()
    -- a nearly solid dark ground: what lies behind must not shine through the text
    -- (green when you may loot the dead enemy yourself)
    local r, g, b = 0.03, 0.03, 0.04
    if owner and not (line or de) then
        if tt.fqpOwnerColor == "green" then r, g, b = 0.02, 0.2, 0.04
        elseif tt.fqpOwnerColor == "red" then r, g, b = 0.24, 0.03, 0.03 end
    end
    if type(t.NineSlice) == "table" and t.NineSlice.SetCenterColor then
        t.NineSlice:SetCenterColor(r, g, b, 0.94)
    elseif t.SetBackdropColor then
        t:SetBackdropColor(r, g, b, 0.94)
    end
    -- as wide as the item tooltip, but never narrower than its own text (a short item name above a long line of what
    -- disenchanting gives)
    local own = t:GetWidth() or 0
    local w = tt:GetWidth()
    if w and w > 0 then t:SetWidth(math.max(w, own)) end
    t:ClearAllPoints()
    local bottom = tt:GetBottom() or 0
    if bottom * (tt:GetEffectiveScale() or 1) < (t:GetHeight() or 40) * (t:GetEffectiveScale() or 1) + 8 then
        t:SetPoint("BOTTOMLEFT", tt, "TOPLEFT", 0, 2)
    else
        t:SetPoint("TOPLEFT", tt, "BOTTOMLEFT", 0, -2)
    end
end
LO.Place = place

-- Windows in the panel's look ----------------------------------------------------------

local function dialog(name, width, height)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOP", 0, -16)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -4, -4)
    -- the panel's look (UI.Skin), laid out again when the size changes
    function f:Skin() ns.UI.Skin(self) end
    f:SetScript("OnSizeChanged", function(self) ns.UI.Skin(self) end)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    return f
end
LO.Dialog = dialog

local function button(parent, width, text)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text or "")
    return b
end

-- The window's buttons: the game's own buttons, weighted by what they do. kind: "primary" (wider, a little taller,
-- white text: the main action), "secondary" (the game's button as it is), "ghost" (no button, quiet text that
-- lights up on hover, for an action that should not draw the eye).
function LO.Button(parent, width, text, kind)
    local b
    if kind == "ghost" then
        b = CreateFrame("Button", nil, parent)
        b:SetSize(width, 24)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        fs:SetPoint("CENTER")
        b:SetFontString(fs)
        b:SetNormalFontObject(GameFontDisable)
        b:SetHighlightFontObject(GameFontNormal)
        b:SetDisabledFontObject(GameFontDisable)
        if b.SetPushedTextOffset then b:SetPushedTextOffset(1, -1) end
    else
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width, kind == "primary" and 28 or 24)
        if kind == "primary" then
            b:SetNormalFontObject(GameFontHighlight)
            b:SetHighlightFontObject(GameFontHighlight)
        end
    end
    b.kind = kind
    b:SetText(text or "")
    return b
end

-- an item row: icon with quality border, name in quality colour, a second line
local function itemRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(200, 40)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(36, 36)
    r.icon:SetPoint("LEFT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
    r.name:SetPoint("RIGHT")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 2)
    r.sub:SetPoint("RIGHT")
    r.sub:SetJustifyH("LEFT")
    r:SetScript("OnEnter", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- fallback { icon, name, quality }: what the loot window knows about an item whose data is not loaded yet
    function r:Set(link, sub, fallback)
        self.link = link
        local i = link and info(link)
        fallback = fallback or {}
        -- each part from the item data, else from what the loot window knows, else from the link itself
        local id = link and tonumber(link:match("item:(%d+)"))
        local icon = (i and i.icon) or fallback.icon or (id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id))
        local name = (i and i.name) or fallback.name or (link and link:match("%[(.-)%]"))
        local quality = (i and i.quality) or fallback.quality
        if link and not i and id and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        self.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        self.name:SetText(name or L().LO_NOTHING)
        if c then self.name:SetTextColor(c.r, c.g, c.b) else self.name:SetTextColor(0.7, 0.7, 0.7) end
        self.sub:SetText(sub or "")
    end
    return r
end
LO.ItemRow = itemRow

-- Upgrade window -------------------------------------------------------------------------

-- Offered again later unless ignored: "Later", closing the window or a reload only put a piece aside until the
-- next good moment: a loading screen (login, reload, zone change), a level up, the piece coming into the bags anew
-- (from the bank, say). In combat the window waits until the fight is over.
local queue, queued, snoozed = {}, {}, {}
local function itemKey(link) return link and (link:match("item:([%-%d:]+)") or link) end

local function inBags(link)
    local key = itemKey(link)
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, ((C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0) do
            local it = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
            if it and it.hyperlink and itemKey(it.hyperlink) == key then return true end
        end
    end
    return false
end


function LO:UpgradeFrame()
    if self.up then return self.up end
    local f = dialog("ForeverQoLPanelUpgrade", 460, 300)
    -- the panel's window with a touch of the game's loot and level-up art (client atlases, all with soft edges):
    -- a golden glow behind the title and a fine gold line under it, the new piece large with a glow in its quality
    -- colour, the worn piece below it a little dimmer, a green arrow at the percentage
    local function atlas(tex, key, names, add)
        if not ns.SetAtlas(tex, key, names) then tex:Hide(); tex.missing = true; return tex end
        if add then tex:SetBlendMode("ADD") end
        return tex
    end
    f.titleGlow = atlas(f:CreateTexture(nil, "ARTWORK", nil, -2), "upTitleGlow", { "levelup-glow-gold" }, true)
    f.titleGlow:SetSize(300, 64)
    f.titleGlow:SetPoint("BOTTOM", f, "TOP", 0, -46)
    f.titleGlow:SetAlpha(0.5)
    f.titleBar = atlas(f:CreateTexture(nil, "ARTWORK"), "upBar", { "levelup-bar-gold" })
    f.titleBar:SetSize(380, 5)
    f.titleBar:SetPoint("TOP", 0, -44)
    f.newRow = itemRow(f)
    f.newRow:SetPoint("TOPLEFT", 26, -62)
    f.newRow:SetSize(290, 48)
    f.newRow.icon:SetSize(44, 44)
    f.newRow.name:SetFontObject(GameFontNormalLarge)
    -- a soft round glow in the quality colour behind the icon, and a fine border in that colour around it
    f.newGlow = atlas(f.newRow:CreateTexture(nil, "BACKGROUND"), "upIconGlow", { "BonusChest-CircleGlow", "OBJFX_Glow" }, true)
    f.newGlow:SetSize(84, 84)
    f.newGlow:SetPoint("CENTER", f.newRow.icon)
    f.newGlow:SetAlpha(0.35)
    f.newBorder = {}
    for n, pt in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, -1 }, { "TOPLEFT", "BOTTOMLEFT", -1, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 1, 0 } }) do
        local t = f.newRow:CreateTexture(nil, "OVERLAY")
        t:SetPoint(pt[1], f.newRow.icon, pt[1], pt[3], pt[4])
        t:SetPoint(pt[2], f.newRow.icon, pt[2], pt[3], pt[4])
        if n <= 2 then t:SetHeight(1) else t:SetWidth(1) end
        f.newBorder[n] = t
    end
    f.burst = atlas(f.newRow:CreateTexture(nil, "BACKGROUND", nil, -1), "upBurst", { "BonusChest-Burst-Uncommon" }, true)
    f.burst:SetPoint("CENTER", f.newRow.icon)
    f.burst:SetSize(150, 150)
    f.burst:SetAlpha(0)
    f.divider = atlas(f:CreateTexture(nil, "ARTWORK"), "upBar", { "levelup-bar-gold" })
    f.divider:SetSize(340, 3)
    f.divider:SetPoint("TOP", 0, -118)
    f.divider:SetAlpha(0.35)
    f.oldRow = itemRow(f)
    f.oldRow:SetPoint("TOPLEFT", f.newRow, "BOTTOMLEFT", 4, -14)
    f.oldRow:SetWidth(360)
    f.oldRow:SetAlpha(0.8)
    f.pct = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.pct:SetPoint("TOPRIGHT", -24, -70)
    f.arrow = atlas(f:CreateTexture(nil, "OVERLAY"), "upArrow", { "loottoast-arrow-green", "levelup-icon-arrow" })
    f.arrow:SetSize(18, 22)
    f.arrow:SetPoint("RIGHT", f.pct, "LEFT", -6, 1)
    -- with dual spec: one percentage per spec, each with its name, in place of the single one
    f.dual = {}
    for n = 1, 2 do
        local d = {}
        d.pct = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        d.pct:SetPoint("TOPRIGHT", -24, -62 - (n - 1) * 26)
        d.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        d.label:SetPoint("RIGHT", d.pct, "LEFT", -6, 0)
        d.label:SetJustifyH("RIGHT")
        d.label:SetWidth(100)
        d.label:SetWordWrap(false)
        f.dual[n] = d
    end
    -- why it rates better: a small table of the stats that change (worn, new, change) with a bar for what each
    -- change is worth for your profile; below it the rating in points
    local COLS = { name = 28, old = 262, new = 322, d = 380, bar = 392, barW = 50 }
    f.head = {}
    local function head(key, x, justify, w)
        local h = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        h:SetJustifyH(justify)
        h:SetWidth(w)
        f.head[key] = h
        h.x = x
        return h
    end
    head("name", COLS.name, "LEFT", 200); head("old", COLS.old - 70, "RIGHT", 70); head("new", COLS.new - 60, "RIGHT", 60)
    head("d", COLS.d - 60, "RIGHT", 60); head("bar", COLS.bar, "LEFT", COLS.barW + 20)
    f.headLine = f:CreateTexture(nil, "ARTWORK")
    f.headLine:SetColorTexture(1, 0.82, 0.3, 0.18)
    f.headLine:SetHeight(1)
    f.rows = {}
    for n = 1, 8 do
        local row = CreateFrame("Frame", nil, f)
        row:SetHeight(18)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", COLS.name, 0)
        row.name:SetWidth(COLS.old - 70 - COLS.name - 4)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.old = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.old:SetPoint("RIGHT", row, "LEFT", COLS.old, 0)
        row.old:SetTextColor(0.7, 0.7, 0.7)
        row.new = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.new:SetPoint("RIGHT", row, "LEFT", COLS.new, 0)
        row.d = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.d:SetPoint("RIGHT", row, "LEFT", COLS.d, 0)
        row.track = row:CreateTexture(nil, "ARTWORK")
        row.track:SetColorTexture(1, 1, 1, 0.07)
        row.track:SetPoint("LEFT", COLS.bar, 0)
        row.track:SetSize(COLS.barW, 6)
        row.bar = row:CreateTexture(nil, "ARTWORK", nil, 1)
        row.bar:SetPoint("LEFT", row.track, "LEFT")
        row.bar:SetHeight(6)
        -- a hover tells the sum: "+3 Intellect × 0.80 = +2.4 points"
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.name, 1, 0.82, 0)
            if e.counted then
                GameTooltip:AddLine(L().LO_ROW_SUM:format(signed(e.d, e.key), points(e.weight), (e.points >= 0 and "+" or "") .. points(e.points)), 1, 1, 1, true)
            else
                GameTooltip:AddLine(L().LO_ROW_UNCOUNTED:format(LO.ProfileLabel(f.profile or LO.Profile())), 0.7, 0.7, 0.7, true)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[n] = row
    end
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.score = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.score:SetJustifyH("CENTER")
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("BOTTOM", 0, 58)
    f.note:SetWidth(400)
    -- the buttons in the panel's look: "Put on" stands out, "Later" plain, "Ignore" quiet
    f.equip = LO.Button(f, 168, L().LO_EQUIP, "primary")
    f.equip:SetPoint("BOTTOMLEFT", 24, 18)
    f.later = LO.Button(f, 120, L().LO_LATER, "secondary")
    f.later:SetPoint("LEFT", f.equip, "RIGHT", 12, 0)
    f.ignore = LO.Button(f, 104, L().LO_IGNORE, "ghost")
    f.ignore:SetPoint("BOTTOMRIGHT", -20, 18)
    -- the buttons and the close button close with a short animation (Esc closes at once: the game hides it)
    f.later:SetScript("OnClick", function() LO.Close(f) end)
    f.close:SetScript("OnClick", function() LO.Close(f) end)
    f.ignore:SetScript("OnClick", function()
        if f.closing then return end
        local id = f.link and tonumber(f.link:match("item:(%d+)"))
        if id and not f.testing then db().ignoreUpgrade[id] = true end
        f.result = "ignore"
        LO.Close(f)
    end)
    f.equip:SetScript("OnClick", function()
        if f.closing then return end
        if f.testing then LO.Close(f); return end
        if LO.InFight() or not f.link then return end
        LO:Equip(f.link, f.slot)
        f.result = "equip"
        LO.Close(f)
    end)
    -- "Later", the close button or Esc: put aside until the next good moment
    f:SetScript("OnHide", function()
        if f.testing then f.testing = nil; return end
        if f.link then
            queued[itemKey(f.link)] = nil
            if not f.result then snoozed[itemKey(f.link)] = true end
        end
        C_Timer.After(0.2, function() LO:NextUpgrade() end)
    end)
    -- for the opening (see LO.Animate): a soft golden halo around the window (its own frame below the window, so
    -- the window covers its middle), a flash over the window, a shine across the new piece
    f.halo = CreateFrame("Frame", nil, UIParent)
    f.halo:SetFrameStrata("HIGH")
    f.halo:SetPoint("TOPLEFT", f, "TOPLEFT", -34, 30)
    f.halo:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 34, -30)
    f.halo.tex = atlas(f.halo:CreateTexture(nil, "BACKGROUND"), "upHalo", { "loottoast-glow" }, true)
    f.halo.tex:SetAllPoints()
    f.halo.tex:SetVertexColor(1, 0.78, 0.3)
    f.halo:Hide()
    f:HookScript("OnShow", function() f.halo:Show() end)
    f:HookScript("OnHide", function() f.halo:Hide() end)
    f.flash = atlas(f:CreateTexture(nil, "OVERLAY", nil, 7), "upFlash", { "Toast-Flash", "loottoast-glow" }, true)
    f.flash:SetPoint("TOPLEFT", -10, 10)
    f.flash:SetPoint("BOTTOMRIGHT", 10, -10)
    f.flash:SetVertexColor(1, 0.85, 0.45)
    f.flash:SetAlpha(0)
    f.shine = atlas(f.newRow:CreateTexture(nil, "OVERLAY", nil, 7), "upSheen", { "loottoast-sheen" }, true)
    f.shine:SetSize(120, 52)
    f.shine:SetAlpha(0)
    f.anim = CreateFrame("Frame", nil, f)
    self.up = f
    return f
end

-- Opening the upgrade window, for it is something special: the window pops up out of a golden flash (slightly too
-- big, then settling) while its halo flares up, a burst of rays turns behind the new piece, its icon bounces, a
-- shine runs across it, the percentage counts up and the green arrow rises in. With fewer animations it only fades
-- in, with none it just appears. pctText(v) makes the percentage text for a value.
local ICON_NEW, HALO_REST = 44, 0.45
local function ease(k) k = k - 1; return 1 + 2.7 * k * k * k + 1.7 * k * k end   -- back out: a little past, then back
local function fade(t, from, to) return math.min(1, math.max(0, (t - from) / (to - from))) end
-- Closing: 0.18 s, the window shrinks a little towards its centre and fades out with its halo, then hides. With
-- fewer animations it only fades, with none it hides at once.
function LO.Close(f)
    if f.closing or not f:IsShown() then return end
    local motion = ns.Motion()
    local a = f.anim
    a:SetScript("OnUpdate", nil)
    f:SetScale(1); f:SetAlpha(1)
    local cx, cy = f:GetCenter()
    local point = { f:GetPoint(1) }
    if motion == "off" or not cx or not point[1] then f:Hide(); return end
    f.closing = true
    local full = motion == "full"
    local t, total = 0, 0.18
    local function done()
        a:SetScript("OnUpdate", nil)
        f.closing = nil
        f:Hide()
        f:SetScale(1); f:SetAlpha(1); f:ClearAllPoints(); f:SetPoint(unpack(point))
        f.halo:SetAlpha(HALO_REST)
    end
    a:SetScript("OnUpdate", function(_, elapsed)
        t = t + (elapsed or 0)
        if t >= total or not f:IsShown() then return done() end
        local k = t / total
        f:SetAlpha(1 - k)
        f.halo:SetAlpha(HALO_REST * (1 - k))
        if full then
            local sc = 1 - 0.08 * k * k
            f:SetScale(sc)
            f:ClearAllPoints()
            f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
        end
    end)
end

function LO.Animate(f, target, pctText)
    local a = f.anim
    a:SetScript("OnUpdate", nil)
    f.closing = nil
    f:SetScale(1); f:SetAlpha(1)
    f.newRow.icon:SetSize(ICON_NEW, ICON_NEW)
    f.flash:SetAlpha(0); f.shine:SetAlpha(0); f.burst:SetAlpha(0)
    f.halo:SetAlpha(HALO_REST)
    f.arrow:SetAlpha(1)
    f.titleGlow:SetAlpha(0.5)
    local motion = ns.Motion()
    if motion == "off" then return end
    local cx, cy = f:GetCenter()
    local point = { f:GetPoint(1) }
    local full = motion == "full" and cx ~= nil and point[1] ~= nil
    f:SetAlpha(0)
    if full and target then f.pct:SetText(pctText(0)) end
    if full then f.arrow:SetAlpha(0); f.halo:SetAlpha(0); f.titleGlow:SetAlpha(0) end
    local t, total = 0, full and 1.7 or 0.25
    local function finish()
        a:SetScript("OnUpdate", nil)
        f:SetAlpha(1)
        if full then
            f:SetScale(1); f:ClearAllPoints(); f:SetPoint(unpack(point))
            f.newRow.icon:SetSize(ICON_NEW, ICON_NEW)
            f.flash:SetAlpha(0); f.shine:SetAlpha(0); f.burst:SetAlpha(0)
            f.halo:SetAlpha(HALO_REST); f.arrow:SetAlpha(1); f.titleGlow:SetAlpha(0.5)
            f.arrow:SetPoint("RIGHT", f.pct, "LEFT", -6, 1)
            if target then f.pct:SetText(pctText(target)) end
        end
    end
    a:SetScript("OnUpdate", function(_, elapsed)
        t = t + (elapsed or 0)
        if not f:IsShown() or t >= total then return finish() end
        if not full then f:SetAlpha(t / total); f.halo:SetAlpha(HALO_REST * t / total); return end
        -- the window: 0.35 s from 70 % to a little past full size and back, fading in; centred where it will stand
        local sc = 0.7 + 0.3 * ease(fade(t, 0, 0.35))
        f:SetAlpha(fade(t, 0, 0.2))
        f:SetScale(sc)
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
        -- flash over the window: up at once, gone after 0.6 s
        f.flash:SetAlpha(t < 0.06 and t / 0.06 * 0.7 or 0.7 * (1 - fade(t, 0.06, 0.6)))
        -- the halo flares up, then settles to its resting glow
        f.halo:SetAlpha(t < 0.3 and fade(t, 0, 0.3) or 1 - (1 - HALO_REST) * fade(t, 0.3, 1.5))
        f.titleGlow:SetAlpha(0.5 * fade(t, 0.15, 0.6))
        -- rays behind the new piece: growing, turning, fading
        local bk = fade(t, 0.1, 1.4)
        f.burst:SetAlpha(bk < 0.2 and bk / 0.2 * 0.9 or 0.9 * (1 - (bk - 0.2) / 0.8))
        f.burst:SetSize(110 + 70 * bk, 110 + 70 * bk)
        if f.burst.SetRotation then f.burst:SetRotation(bk * 1.2) end
        -- the icon bounces from 0.2 s on
        local ik = (t - 0.2) / 0.4
        if ik > 0 and ik <= 1 then
            local sz = ICON_NEW * (0.6 + 0.4 * ease(ik))
            f.newRow.icon:SetSize(sz, sz)
        end
        -- the shine runs across the new piece from 0.45 s to 1.15 s
        local sk = (t - 0.45) / 0.7
        if sk > 0 and sk < 1 then
            local w = f.newRow:GetWidth() or 270
            f.shine:ClearAllPoints()
            f.shine:SetPoint("CENTER", f.newRow, "LEFT", -60 + (w + 120) * sk, 0)
            f.shine:SetAlpha(math.sin(sk * math.pi) * 0.9)
        else
            f.shine:SetAlpha(0)
        end
        -- the percentage counts up from 0.3 s to 1.0 s, then the arrow rises in
        if target then
            local pk = fade(t, 0.3, 1.0)
            f.pct:SetText(pctText(target * (1 - (1 - pk) * (1 - pk))))
        end
        local ak = fade(t, 0.95, 1.25)
        f.arrow:SetAlpha(ak)
        f.arrow:SetPoint("RIGHT", f.pct, "LEFT", -6, 1 - 10 * (1 - ak))
    end)
end

-- Puts a piece from the bags on, into that slot: the client's own function where it has one (moved to C_Item in
-- newer clients), else picked up from the bag and put into the slot. Binding on equip asks first, as usual. A moment
-- later it checks and says so in the chat if the piece is not on.
-- picked up from the bag and put into the slot
local function equipFromBag(link, slot)
    local key = itemKey(link)
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for s = 1, ((C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0) do
            local it = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, s)
            if it and it.hyperlink and itemKey(it.hyperlink) == key then
                C_Container.PickupContainerItem(bag, s)
                if CursorHasItem and CursorHasItem() then
                    if EquipCursorItem then EquipCursorItem(slot) else PickupInventoryItem(slot) end
                end
                return true
            end
        end
    end
    return false
end

local function isOn(link, slot)
    return itemKey(GetInventoryItemLink and GetInventoryItemLink("player", slot)) == itemKey(link)
end
-- binding on equip: the game's confirmation may be open
local function asking()
    return StaticPopup_Visible and (StaticPopup_Visible("EQUIP_BIND") or StaticPopup_Visible("AUTOEQUIP_BIND")) and true or false
end

-- Puts a piece from the bags on, into that slot: the client's own function (moved to C_Item in newer clients); if
-- the piece is not on a moment later, picked up from the bag and put into the slot. Binding on equip asks first, as
-- usual. If it is still not on, the chat says so.
function LO:Equip(link, slot)
    local how = "bag"
    if C_Item and C_Item.EquipItemByName then how = "C_Item"; pcall(C_Item.EquipItemByName, link, slot)
    elseif EquipItemByName then how = "global"; pcall(EquipItemByName, link, slot)
    else equipFromBag(link, slot) end
    C_Timer.After(0.4, function()
        if how ~= "bag" and not isOn(link, slot) and not asking() then how = how .. "+bag"; equipFromBag(link, slot) end
        C_Timer.After(0.8, function()
            ns.Debug.Set("lootEquip", { how = how, slot = slot, on = isOn(link, slot) })
            if not isOn(link, slot) and not asking() then
                print("|cffffd100" .. ns.title .. "|r: " .. L().LO_EQUIP_FAILED:format(link))
            end
        end)
    end)
end

function LO:ShowUpgrade(link, r, list)
    local f = self:UpgradeFrame()
    f:Skin()
    f.link, f.slot, f.result, f.profile = link, r.slot, nil, r.profile
    f.title:SetText(L().LO_UP_TITLE)
    f.newRow:Set(link, L().LO_NEW)
    -- the glow around the new piece in its quality colour
    local q = info(link)
    local qc = q and q.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q.quality]
    local cr, cg, cb = 1, 0.82, 0.3
    if qc then cr, cg, cb = qc.r, qc.g, qc.b end
    f.newGlow:SetVertexColor(cr, cg, cb)
    for _, t in ipairs(f.newBorder) do t:SetColorTexture(cr, cg, cb, 0.9) end
    if not f.newGlow.missing then f.newGlow:SetShown(true) end
    f.oldRow:Set(r.oldLink, r.oldLink and L().LO_WORN or L().LO_EMPTY_SLOT)
    -- against a piece worth almost nothing the percentage means little
    local function pctText(v)
        return "|cff20ff20" .. (v > 300 and "> 300 %" or ("+" .. floor(v + 0.5) .. " %")) .. "|r"
    end
    if r.pct then
        f.pct:SetText(pctText(r.pct))
    else
        f.pct:SetText("|cff20ff20" .. L().LO_NEW_SLOT .. "|r")
    end
    -- dual spec: both percentages, each named, the better one bright; the single one and its arrow make way
    local dual = type(list) == "table" and #list > 1
    f.pct:SetShown(not dual)
    f.arrow:SetShown(not dual and not f.arrow.missing)
    for n, d in ipairs(f.dual) do
        local x = dual and list[n]
        if x then
            local v
            if x.empty then v = "|cff20ff20" .. L().LO_NEW_SLOT .. "|r"
            elseif not x.pct then v = "|cff8c8c8c–|r"
            elseif x.pct >= 1 then v = pctText(x.pct)
            elseif x.pct <= -1 then v = "|cffff5050" .. ("-" .. floor(-x.pct + 0.5) .. " %") .. "|r"
            else v = "|cffb3b3b3± 0 %|r" end
            d.pct:SetText(v)
            d.label:SetText(LO.ProfileLabel(x.profile))
            d.label:SetTextColor(x == r and 1 or 0.7, x == r and 0.82 or 0.7, x == r and 0 or 0.7)
        end
        d.pct:SetShown(x and true or false)
        d.label:SetShown(x and true or false)
    end
    -- the table: header, one row per stat that changes, the bar showing each change's share of the rating
    local rows = LO.Breakdown(r, #f.rows)
    local top = -176
    local Lc = L()
    local labels = { name = Lc.LO_COL_STAT, old = r.oldLink and Lc.LO_WORN or "", new = Lc.LO_NEW, d = Lc.LO_COL_CHANGE, bar = Lc.LO_COL_WEIGHT }
    for key, h in pairs(f.head) do
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", h.x, top)
        h:SetText(labels[key])
        h:SetShown(#rows > 0)
    end
    f.headLine:ClearAllPoints()
    f.headLine:SetPoint("TOPLEFT", 24, top - 14)
    f.headLine:SetPoint("TOPRIGHT", -24, top - 14)
    f.headLine:SetShown(#rows > 0)
    local most = 0
    for _, e in ipairs(rows) do most = max(most, abs(e.points)) end
    for n, row in ipairs(f.rows) do
        local e = rows[n]
        row.entry = e
        if e then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, top - 20 - (n - 1) * 18)
            row:SetPoint("RIGHT", f, "RIGHT")
            row.name:SetText(e.name)
            row.name:SetTextColor(e.counted and 1 or 0.55, e.counted and 1 or 0.55, e.counted and 1 or 0.55)
            row.old:SetText(r.oldLink and plain(e.old, e.key) or "–")
            row.new:SetText(plain(e.new, e.key))
            row.new:SetTextColor(e.counted and 1 or 0.55, e.counted and 1 or 0.55, e.counted and 1 or 0.55)
            local col = not e.counted and "|cff8c8c8c" or (e.d > 0 and "|cff20ff20" or "|cffff5050")
            row.d:SetText(col .. signed(e.d, e.key) .. "|r")
            local share = most > 0 and abs(e.points) / most or 0
            if e.counted and share > 0 then
                row.bar:SetWidth(max(2, 50 * share))
                if e.points >= 0 then row.bar:SetColorTexture(0.25, 0.9, 0.3, 0.85) else row.bar:SetColorTexture(1, 0.3, 0.3, 0.85) end
                row.bar:Show()
            else
                row.bar:Hide()
            end
            row.track:SetShown(e.counted)
            row:Show()
        else
            row:Hide()
        end
    end
    local after = top - 20 - #rows * 18
    f.empty:ClearAllPoints()
    f.empty:SetPoint("TOP", 0, top)
    f.empty:SetText(Lc.LO_NO_CHANGE)
    f.empty:SetShown(#rows == 0)
    if #rows == 0 then after = top - 20 end
    -- the rating in points: where the percentage comes from
    f.score:ClearAllPoints()
    f.score:SetPoint("TOP", 0, after - 8)
    local profile = (UnitClass("player") or "?") .. ", " .. LO.ProfileLabel(r.profile or LO.Profile())
    if r.oldLink and r.old then
        -- the game's font has no arrow sign: a small arrow texture in its place
        f.score:SetText((Lc.LO_SCORE:format(profile, points(r.old or 0), points(r.new or 0)):gsub("→", "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12:0:0|t")))
    else
        f.score:SetText(Lc.LO_SCORE_NEW:format(profile, points(r.new or 0)))
    end
    local i = info(link)
    local notes = {}
    if i and i.bind == 2 then notes[#notes + 1] = Lc.LO_BOE end
    if InCombatLockdown() then notes[#notes + 1] = Lc.LO_AFTER_COMBAT end
    f.note:SetText(table.concat(notes, "\n"))
    f.equip:SetEnabled(not InCombatLockdown())
    f:SetHeight(-after + 8 + 16 + #notes * 13 + 76)
    local was = f:IsShown()
    f:Show()
    -- counting up to "> 300 %" counts to 301
    if not was then LO.Animate(f, not dual and r.pct and min(r.pct, 301) or nil, pctText) end
end

-- Development copy: the upgrade window with a piece from the bags (else a worn one) against what is worn there, to
-- see it open. Nothing is put on: "Put on" only closes it.
function LO:TestUpgrade()
    -- a piece from the bags that the optimizer can rate against what is worn in its slot; else a worn piece against
    -- itself (the percentage is made up then)
    local link, r, list
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for s = 1, ((C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0) do
            local it = not r and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, s)
            local c, cl = nil, nil
            if it and it.hyperlink then c, cl = LO:Rate(it.hyperlink) end
            if c and c.slot then link, r, list = it.hyperlink, c, cl end
        end
    end
    if not r then
        for _, sl in ipairs({ 5, 16, 1, 7, 3, 10, 18 }) do
            local l = not r and GetInventoryItemLink and GetInventoryItemLink("player", sl)
            if l then link, r = l, { slot = sl, oldLink = l } end
        end
        -- against itself nothing changes: made-up better stats, so the table shows something
        if r then
            r.oldStats = LO.Stats(r.oldLink) or {}
            r.newStats = {}
            for k, v in pairs(r.oldStats) do r.newStats[k] = v * 1.3 + 1 end
            if not next(r.newStats) then r.newStats = { Stamina = 5, Strength = 3, Intellect = 3 } end
            -- with dual spec: the same made-up piece rated for each spec
            list = {}
            for n, p in ipairs(LO.DualProfiles() or { LO.Profile() }) do
                local x = n == 1 and r or { slot = r.slot, oldLink = r.oldLink, oldStats = r.oldStats, newStats = r.newStats }
                local w = LO.Weights(nil, p)
                x.profile = p
                x.old, x.new = score(x.oldStats, w), score(x.newStats, w)
                x.pct = x.old > 0 and (x.new - x.old) / x.old * 100 or 42
                list[n] = x
            end
            if list[2] and gain(list[2]) > gain(r) then r = list[2] end
        end
    end
    if not r then print("|cffffd100" .. ns.title .. "|r: " .. L().LO_NOTHING); return end
    if not r.pct or r.pct <= 0 then r.pct = 42 end
    local f = self:UpgradeFrame()
    f:Hide()
    f.testing = true
    self:ShowUpgrade(link, r, list)
end


-- worth a window: at least the threshold better, or an empty slot filled with something that counts
function LO.Worth(r)
    if r.empty then return (r.new or 0) > 0 end
    return r.pct ~= nil and r.pct >= (db().threshold or 3)
end

-- in a fight (armour cannot be changed then): from the first blow on, not only once the game locks its frames
function LO.InFight()
    if InCombatLockdown() then return true end
    local c = UnitAffectingCombat and UnitAffectingCombat("player")
    if c == nil or ns.Secret(c) then return false end
    return c and true or false
end

function LO:NextUpgrade()
    if self.up and self.up:IsShown() then return end
    if LO.InFight() then
        if InCombatLockdown() then
            self.afterCombat = true   -- the end of the fight brings it
        elseif not self.retrying then
            -- in combat for the game, but its frames are not locked (no end-of-fight event to wait for): look again
            self.retrying = true
            C_Timer.After(2, function() LO.retrying = false; ns.Debug.Call("LootOpt", LO.NextUpgrade, LO) end)
        end
        return
    end
    local nxt = table.remove(queue, 1)
    if not nxt then return end
    local key = itemKey(nxt)
    local r, list
    if inBags(nxt) and not snoozed[key] then r, list = self:Rate(nxt) end
    if r and LO.Worth(r) and not r.level then self:ShowUpgrade(nxt, r, list)
    else queued[key] = nil; self:NextUpgrade() end
end

-- offers a piece in your bags if it is better, not ignored, not put aside and not offered already
function LO:Offer(link)
    if not on("upgrade") or not link then return end
    local key = itemKey(link)
    local id = tonumber(link:match("item:(%d+)"))
    if (id and db().ignoreUpgrade[id]) or snoozed[key] or queued[key] then return end
    if self.up and self.up:IsShown() and self.up.link and itemKey(self.up.link) == key then return end
    local r = self:Rate(link)
    if not r or r.level or not LO.Worth(r) then return end
    queued[key] = true
    queue[#queue + 1] = link
    self:NextUpgrade()
end

function LO:Looted(link)
    if not link then return end
    -- item data may still be on its way
    C_Timer.After(0.6, function() LO:Offer(link) end)
end

-- the gear in your bags: all of it, or only what came in since the last look
local lastBags = {}
function LO:ScanBags(onlyNew)
    if not on("upgrade") then return end
    local now = {}
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, ((C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0) do
            local it = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
            if it and it.hyperlink then
                local key = itemKey(it.hyperlink)
                now[key] = it.hyperlink
            end
        end
    end
    for key, link in pairs(now) do
        if not onlyNew or not lastBags[key] then
            -- something that comes in again counts as new: offered even if put aside before
            if onlyNew then snoozed[key] = nil end
            self:Offer(link)
        end
    end
    lastBags = now
end

-- the ignore lists emptied (options): said in the chat, and the bags looked at again right away
-- which: "upgrade" (never offered to put on) or "full" (never offered to delete)
function LO:ResetIgnored(which)
    local d, n = db(), 0
    local key = which == "full" and "ignore" or "ignoreUpgrade"
    for _ in pairs(d[key]) do n = n + 1 end
    d[key] = {}
    print("|cffffd100" .. ns.title .. "|r: " .. L().LO_IGNORE_RESET:format(n))
    self:Revisit(0.3)
end

-- a good moment: everything put aside is offered again
function LO:Revisit(delay)
    for k in pairs(snoozed) do snoozed[k] = nil end
    C_Timer.After(delay or 3, function() ns.Debug.Call("LootOpt", LO.ScanBags, LO, false) end)
end

-- your own loot from a chat message ("You receive loot: [x]")
local selfPatterns
local function selfLoot(msg)
    if not selfPatterns then
        selfPatterns = {}
        for _, f in ipairs({ LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_PUSHED_SELF, LOOT_ITEM_PUSHED_SELF_MULTIPLE,
            LOOT_ITEM_CREATED_SELF }) do
            if f then
                local p = f:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "%%d+")
                selfPatterns[#selfPatterns + 1] = "^" .. p .. "$"
            end
        end
    end
    for _, p in ipairs(selfPatterns) do
        local link = msg:match(p)
        if link then return link:match("|c%x+|Hitem:.-|h.-|h|r") or link:match("|Hitem:.-|h.-|h") end
    end
end

-- Bags full ----------------------------------------------------------------------------

local CC = C_Container
local function bagItem(bag, slot)
    if CC and CC.GetContainerItemInfo then return CC.GetContainerItemInfo(bag, slot) end
end

-- items in the bags that could go, cheapest first (vendor value x stack); quest items, items without value and
-- the ones you ignore stay
function LO:Candidates()
    local list, missing = {}, 0
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, ((CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(bag)) or 0) do
            local it = bagItem(bag, slot)
            if it and it.itemID and not db().ignore[it.itemID] and not it.isLocked then
                local i = info(it.hyperlink or it.itemID)
                -- item data not loaded yet: asked for, the window looks again in a moment
                if not i then
                    missing = missing + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it.itemID) end
                end
                local quest = i and i.classID == 12
                if i and not quest and i.sellPrice > 0 then
                    list[#list + 1] = { bag = bag, slot = slot, link = it.hyperlink, id = it.itemID,
                        count = it.stackCount or 1, value = i.sellPrice * (it.stackCount or 1), quality = i.quality or 1 }
                end
            end
        end
    end
    table.sort(list, function(a, b) if a.value ~= b.value then return a.value < b.value end return a.quality < b.quality end)
    return list, missing
end

-- the first loot item still lying there, with its value. Only real items count (no coins, no currencies, nothing the
-- game keeps secret); what each slot held is kept in the debug data.
local LOOT_ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or LOOT_SLOT_ITEM or 1
local function plainStr(v) return type(v) == "string" and not ns.Secret(v) and v or nil end
local function plainNum(v) return type(v) == "number" and not ns.Secret(v) and v or nil end
local function describe(v) if ns.Secret(v) then return "secret" end return tostring(v) end
local function pendingLoot()
    local seen = {}
    local found
    for i = 1, (plainNum(GetNumLootItems and GetNumLootItems()) or 0) do
        local kind = GetLootSlotType and GetLootSlotType(i)
        local rawLink = GetLootSlotLink and GetLootSlotLink(i)
        local tex, name, count, quality, _
        if GetLootSlotInfo then tex, name, count, _, quality = GetLootSlotInfo(i) end
        seen[#seen + 1] = { slot = i, kind = describe(kind), link = describe(rawLink), name = describe(name), count = describe(count) }
        local link = plainStr(rawLink)
        local isItem = plainNum(kind) == nil or kind == LOOT_ITEM
        if not found and link and isItem and link:find("item:") then
            local inf = info(link)
            local n = plainNum(count) or 1
            local value = inf and plainNum(inf.sellPrice) and inf.sellPrice * n or nil
            found = { link, value, i, { icon = plainStr(tex) or plainNum(tex), name = plainStr(name), quality = plainNum(quality) } }
        end
    end
    ns.Debug.Set("lootSlots", seen)
    if found then return found[1], found[2], found[3], found[4] end
end

function LO:FullFrame()
    if self.full then return self.full end
    local f = dialog("ForeverQoLPanelBagsFull", 440, 236)
    f.lootLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.lootLabel:SetPoint("TOPLEFT", 22, -46)
    f.lootRow = itemRow(f)
    f.lootRow:SetPoint("TOPLEFT", 22, -60)
    f.lootRow:SetWidth(396)
    f.bagLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.bagLabel:SetPoint("TOPLEFT", f.lootRow, "BOTTOMLEFT", 0, -10)
    f.bagRow = itemRow(f)
    f.bagRow:SetPoint("TOPLEFT", f.bagLabel, "BOTTOMLEFT", 0, -4)
    f.bagRow:SetWidth(396)
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.count:SetPoint("TOPRIGHT", -24, -46)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.hint:SetPoint("BOTTOM", 0, 48)
    f.hint:SetTextColor(1, 0.55, 0.2)
    f.prev = button(f, 30, "<")
    f.prev:SetPoint("BOTTOMLEFT", 20, 16)
    f.nxt = button(f, 30, ">")
    f.nxt:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.swap = button(f, 110, L().LO_SWAP)
    f.swap:SetPoint("LEFT", f.nxt, "RIGHT", 10, 0)
    f.delete = button(f, 90, L().LO_DELETE)
    f.delete:SetPoint("LEFT", f.swap, "RIGHT", 4, 0)
    f.ign = button(f, 100, L().LO_IGNORE)
    f.ign:SetPoint("LEFT", f.delete, "RIGHT", 4, 0)
    f.prev:SetScript("OnClick", function() LO:Step(-1) end)
    f.nxt:SetScript("OnClick", function() LO:Step(1) end)
    f.ign:SetScript("OnClick", function()
        local c = f.list and f.list[f.index]
        if c then db().ignore[c.id] = true end
        LO:RefreshFull()
    end)
    f.delete:SetScript("OnClick", function() LO:Delete(false) end)
    f.swap:SetScript("OnClick", function() LO:Delete(true) end)
    self.full = f
    return f
end

function LO:RefreshFull(keepIndex)
    local f = self:FullFrame()
    local missing
    f.list, missing = self:Candidates()
    f.index = keepIndex and min(f.index or 1, #f.list) or 1
    if f.index < 1 then f.index = 1 end
    self:DrawFull()
end

function LO:Step(d)
    local f = self.full
    if not (f and f.list and #f.list > 0) then return end
    f.index = (f.index - 1 + d) % #f.list + 1
    self:DrawFull()
end

function LO:DrawFull()
    local f = self.full
    local link0 = pendingLoot()
    ns.Debug.Set("lootBagsFull", { candidates = f.list and #f.list or 0, loot = link0 ~= nil, open = self.lootOpen })
    -- nothing to swap and no loot left: no empty window
    if (not f.list or #f.list == 0) and not link0 then f:Hide() return end
    f:Skin()
    f.title:SetText(L().LO_FULL_TITLE)
    local link, lootValue, _, fallback = pendingLoot()
    f.lootLabel:SetText(L().LO_LOOT)
    f.lootRow:Set(link, link and (lootValue and ns.Money(lootValue) or "…") or nil, fallback)
    f.bagLabel:SetText(L().LO_CHEAPEST)
    local c = f.list[f.index]
    f.bagRow:Set(c and c.link, c and ((c.count > 1 and (c.count .. "x  ") or "") .. ns.Money(c.value)) or nil)
    f.count:SetText(c and (f.index .. " / " .. #f.list) or "")
    f.hint:SetText(c and link and lootValue and lootValue < c.value and L().LO_LOOT_CHEAPER or "")
    for _, b in ipairs({ f.prev, f.nxt, f.swap, f.delete, f.ign }) do b:SetEnabled(c ~= nil) end
    f.swap:SetEnabled(c ~= nil and link ~= nil)
end

-- delete the chosen bag item (green and better asks first); swap: then pick up the loot
function LO:Delete(swap)
    local f = self.full
    local c = f and f.list and f.list[f.index]
    if not c or InCombatLockdown() then return end
    local function go()
        if CC and CC.PickupContainerItem then CC.PickupContainerItem(c.bag, c.slot) end
        if CursorHasItem and CursorHasItem() then DeleteCursorItem() end
        if swap then LO:LootWhenFree(8) end
        C_Timer.After(0.4, function() if f:IsShown() then LO:RefreshFull(true) end end)
    end
    if (c.quality or 0) >= 2 and StaticPopupDialogs then
        StaticPopupDialogs.FQP_LO_DELETE = {
            text = L().LO_DELETE_ASK, button1 = YES or "Yes", button2 = NO or "No", OnAccept = go,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("FQP_LO_DELETE", c.link)
    else
        go()
    end
end

-- free slots in the normal bags
local function freeSlots()
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        if CC and CC.GetContainerNumFreeSlots then
            local free, family = CC.GetContainerNumFreeSlots(bag)
            if (family or 0) == 0 then n = n + (free or 0) end
        end
    end
    return n
end

-- after deleting: the loot is picked up as soon as the bags have room (the game takes a moment), up to `tries` times
function LO:LootWhenFree(tries)
    C_Timer.After(0.25, function()
        if not self.lootOpen then return end
        local link, _, slot = pendingLoot()
        if not slot then return end
        if freeSlots() > 0 then
            LootSlot(slot)
        elseif tries > 1 then
            self:LootWhenFree(tries - 1)
        end
    end)
end

function LO:BagsFull()
    if not on("bagsFull") or not self.lootOpen then return end
    self:RefreshFull()
    self.full:Show()
    -- the loot list and item data may not be ready at the moment of the error: drawn again shortly after
    for _, delay in ipairs({ 0.2, 0.6, 1.2 }) do
        C_Timer.After(delay, function()
            if self.full:IsShown() then ns.Debug.Call("LootOpt", LO.RefreshFull, LO, true) end
        end)
    end
end

-- Events --------------------------------------------------------------------------------

ns.OnLogin(function()
    -- registered a few seconds after login: item tooltips run their calls in the order they were registered, so the
    -- comparison line comes after what other addons add (the calls for all types run before those, not after)
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt then
            -- placed when the item tooltip shows (its size is known then), gone with it
            hooksecurefunc(tt, "Show", function(t) ns.Debug.Call("LootOpt", place, t) end)
            tt:HookScript("OnTooltipCleared", function(t) t.fqpLoot = nil; t.fqpDE = nil; t.fqpOwner = nil; t.fqpOwnerGuid = nil; t.fqpOwnerMine = nil; t.fqpOwnerColor = nil; place(t) end)
            tt:HookScript("OnHide", function(t) if tip and tip.owner == t then tip:Hide() end end)
        end
    end
    C_Timer.After(3, function()
        local TDP = TooltipDataProcessor
        if not (TDP and TDP.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
        TDP.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data) ns.Debug.Call("LootOpt", LO.Tooltip, LO, tt, data) end)
    end)
    ns.On("CHAT_MSG_LOOT", function(_, msg)
        if type(msg) ~= "string" or ns.Secret(msg) then return end
        local link = selfLoot(msg)
        if link then ns.Debug.Call("LootOpt", LO.Looted, LO, link) end
    end)
    ns.On("LOOT_OPENED", function() LO.lootOpen = true end)
    ns.On("LOOT_READY", function() LO.lootOpen = true end)
    -- the loot or the bags changed while the window is open: drawn again
    local function redraw()
        if LO.full and LO.full:IsShown() then ns.Debug.Call("LootOpt", LO.RefreshFull, LO, true) end
    end
    ns.On("LOOT_SLOT_CLEARED", redraw)
    ns.On("LOOT_SLOT_CHANGED", redraw)
    ns.On("GET_ITEM_INFO_RECEIVED", redraw)
    ns.On("BAG_UPDATE_DELAYED", redraw)
    ns.On("LOOT_CLOSED", function()
        LO.lootOpen = false
        if LO.full and LO.full:IsShown() then LO.full:Hide() end
    end)
    ns.On("UI_ERROR_MESSAGE", function(_, a, b)
        local msg = type(b) == "string" and b or a
        if msg == ERR_INV_FULL or msg == ERR_BAG_FULL then ns.Debug.Call("LootOpt", LO.BagsFull, LO) end
    end)
    -- a fight begins with the window open: it steps aside and comes back afterwards (armour cannot be changed in a
    -- fight)
    ns.On("PLAYER_REGEN_DISABLED", function()
        local f = LO.up
        if f and f:IsShown() and f.link then
            local link = f.link
            f.result = "combat"   -- not put aside as with "Later"
            f:Hide()
            table.insert(queue, 1, link)
            queued[itemKey(link)] = true
            LO.afterCombat = true
        end
    end)
    ns.On("PLAYER_REGEN_ENABLED", function()
        if LO.up and LO.up:IsShown() then LO.up.equip:SetEnabled(true) end
        -- a moment later: the game may still count the last blow as combat
        if LO.afterCombat then
            LO.afterCombat = false
            C_Timer.After(1, function() ns.Debug.Call("LootOpt", LO.NextUpgrade, LO) end)
        end
    end)
    ns.On("PLAYER_ENTERING_WORLD", function() LO:Revisit(4) end)
    ns.On("PLAYER_LEVEL_UP", function() LO:Revisit(2) end)
    ns.On("BAG_UPDATE_DELAYED", function()
        if LO.bagTimer then return end
        LO.bagTimer = true
        C_Timer.After(0.5, function() LO.bagTimer = false; ns.Debug.Call("LootOpt", LO.ScanBags, LO, true) end)
    end)
end)
