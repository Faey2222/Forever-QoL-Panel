local _, ns = ...

-- The window for better gear in your bags. This addon does not rate gear itself: the verdict (is it an upgrade, by how
-- much, against which piece) comes from the addon Pawn, asked through its public functions. Without Pawn nothing
-- happens and the option is greyed out. The window only shows the answer, with buttons to put the piece on, put it
-- off or never hear of it again.
local U = {}
ns.Upgrade = U

local min, max, floor, abs = math.min, math.max, math.floor, math.abs
local LO = ns.LootOpt
local function L() return ns.L end
local function db() return ns.db.lootopt end
local function class() return select(2, UnitClass("player")) end

local function info(link)
    local name, _, quality, _, minLevel, _, _, _, equipLoc, _, _, classID, subID, bind = ns.ItemInfo(link)
    if not name then return nil end
    return { quality = quality, minLevel = minLevel or 0, equipLoc = equipLoc, classID = classID, subID = subID, bind = bind }
end

-- Pawn ---------------------------------------------------------------------------------

-- installed and switched on (its functions are there)
function U.Available()
    return type(PawnIsReady) == "function" and type(PawnGetItemData) == "function" and type(PawnIsItemAnUpgrade) == "function"
        and type(PawnIsScaleVisible) == "function"
end
-- ... and done loading, with its ratings at hand
local function ready()
    if not U.Available() or type(PawnCommon) ~= "table" or type(PawnCommon.Scales) ~= "table" then return false end
    local ok, yes = pcall(PawnIsReady)
    return ok and yes and true or false
end
local function on() local d = db(); return d.enabled and d.upgrade and ready() end

-- The talent trees (Forever: three per class): name and points spent
-- Forever: one trait tree per class, split into three groups (the talent trees) with their own points; read for the
-- active spec group (primary / secondary) through the client's specialization and traits functions
local function traitSpecs()
    local SI, T = C_SpecializationInfo, C_Traits
    if not (SI and T and SI.GetActiveSpecGroup and SI.GetCombatConfigIDForSpecGroup and T.GetConfigInfo
        and T.GetGroupDisplayInfoByTreeID and T.GetGroupCurrencyInfo) then return nil end
    local ok, group = pcall(SI.GetActiveSpecGroup)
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

-- the points in each talent tree, in the game's order; empty when the client tells none
function U.TreePoints()
    local list = {}
    local traits = traitSpecs()
    if traits then
        for i, sp in ipairs(traits) do list[i] = sp.points end
        return list
    end
    local n = GetNumTalentTabs and GetNumTalentTabs() or 0
    if n == 0 and GetSpecialization then
        local active = GetSpecialization()
        for i = 1, 3 do list[i] = (i == active) and 1 or 0 end
        return list
    end
    for i = 1, min(n, 3) do
        local r = { GetTalentTabInfo(i) }
        list[i] = type(r[5]) == "number" and r[5] or (type(r[3]) == "number" and r[3]) or 0
    end
    return list
end

-- Pawn does not follow the talents in Forever: it rates for every spec ticked there, at first all of the class. Only
-- the ones for the tree with the most points count here (a druid's feral tree has two: cat and bear), and ratings
-- that belong to no spec (your own). Without talent points all ticked ones count.
local FERAL = { { [1] = true }, { [2] = true, [3] = true }, { [4] = true } }
local function wantedSpecs()
    local best, most = nil, 0
    for i, n in ipairs(U.TreePoints()) do if n > most then best, most = i, n end end
    if not best then return nil end
    return class() == "DRUID" and FERAL[best] or { [best] = true }
end
-- the ratings that count: { [Pawn's name] = name to show }, and those names as a list
function U.Scales()
    local out, names = {}, {}
    if not ready() then return out, names end
    local want = wantedSpecs()
    for name, scale in pairs(PawnCommon.Scales) do
        local ok, visible = pcall(PawnIsScaleVisible, name)
        if ok and visible and (not want or not scale.SpecID or want[scale.SpecID]) then
            out[name] = scale.LocalizedName or name
            names[#names + 1] = out[name]
        end
    end
    table.sort(names)
    return out, names
end
-- for the options: which ratings count, or that none is ticked; nil without Pawn
function U.Status()
    if not ready() then return nil end
    local _, names = U.Scales()
    if #names == 0 then return L().UP_NO_SCALE end
    return L().UP_SCALES:format(table.concat(names, ", "))
end

-- What you can wear -------------------------------------------------------------------
-- Pawn also counts pieces you cannot put on yet (a weapon skill not learned): those are left out here.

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
function U.WeaponSkills()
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
function U.ArmorLearned(subID)
    local spell = ARMOR_SKILL[subID]
    if not spell then return true end
    if knownSpell(spell) then return true end
    local readable = knownSpell(9078) or knownSpell(9077)
    ns.Debug.Set("armorSkill", { sub = subID, known = false, readable = readable })
    return not readable
end

local function canWear(classID, subID)
    local cls = class()
    if classID == 4 then
        if subID == 0 then return true end
        local lvl = ARMOR[cls] and ARMOR[cls][subID]
        if lvl == nil or (UnitLevel("player") or 1) < lvl then return false end
        -- the armor skill learned at the trainer
        if lvl > 1 and not U.ArmorLearned(subID) then return false end
        return true
    elseif classID == 2 then
        local can = false
        for _, s in ipairs(WEAPON[cls] or {}) do if s == subID then can = true end end
        if not can then return false end
        -- only weapons you have learned (fishing poles and the like have no skill and stay)
        if SKILL[subID] then
            local known = U.WeaponSkills()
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
U.ClassAllowed = classAllowed

-- equip location -> inventory slots
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

-- The verdict --------------------------------------------------------------------------

local function idOf(link) return link and tonumber(tostring(link):match("item:(%d+)")) end
local function worn(slot) return GetInventoryItemLink and GetInventoryItemLink("player", slot) or nil end

-- Is this piece an upgrade for your spec, as Pawn sees it? nil when not (or not known yet; second value "wait" when
-- the item's data is still on its way), else { slot, pct (nil: nothing to compare with), oldLink, known (oldLink is
-- not worn: Pawn can compare with the best piece it has seen), scale }
function U.Rate(link)
    if not link or not ready() then return nil end
    local i = info(link)
    if not i then
        local id = idOf(link)
        if id and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        return nil, "wait"
    end
    local slots = i.equipLoc and SLOTS[i.equipLoc]
    if not slots or i.minLevel > (UnitLevel("player") or 1) then return nil end
    if not canWear(i.classID, i.subID) or not classAllowed(link) then return nil end
    local scales = U.Scales()
    if not next(scales) then return nil end
    local ok, item = pcall(PawnGetItemData, link)
    if not ok or type(item) ~= "table" or not item.Link or item.CanEquip == false then return nil end
    local ok2, list = pcall(PawnIsItemAnUpgrade, item)
    if not ok2 or type(list) ~= "table" then return nil end
    local best
    for _, u in ipairs(list) do
        if scales[u.ScaleName] and type(u.PercentUpgrade) == "number" and (not best or u.PercentUpgrade > best.PercentUpgrade) then best = u end
    end
    if not best then return nil end
    local r = { scale = scales[best.ScaleName], key = best.ScaleName }
    local old = idOf(best.ExistingItemLink)
    if old then
        r.pct = best.PercentUpgrade * 100
        for _, s in ipairs(slots) do
            if not r.slot and idOf(worn(s)) == old then r.slot, r.oldLink = s, worn(s) end
        end
        if not r.slot then r.slot, r.oldLink, r.known = slots[1], best.ExistingItemLink, true end
    else
        for _, s in ipairs(slots) do if not r.slot and not worn(s) then r.slot = s end end
        r.slot = r.slot or slots[1]
        r.oldLink = worn(r.slot)
    end
    -- a second weapon only for those who have learned to fight with two
    if r.slot == 17 and i.classID == 2 and CanDualWield and not CanDualWield() then return nil end
    -- the stats Pawn compared: both pieces without enchants
    r.newStats = item.UnenchantedStats
    local okOld, was = pcall(PawnGetItemData, r.oldLink)
    r.oldStats = okOld and type(was) == "table" and was.UnenchantedStats or nil
    return r
end

-- In a loot roll -----------------------------------------------------------------------
-- How much better an item is for someone in the group (RollFrames.lua). Pawn itself only compares with your own gear;
-- it does rate any item for any class and spec, so the comparison with the others' gear is made here, by its rules:
-- without enchants, no trinkets, no one-hand against two-hand, for two slots against the weaker piece.

function U.Ratable(link)
    local i = info(link)
    return i and SLOTS[i.equipLoc or ""] and i.equipLoc ~= "INVTYPE_TRINKET" and i.equipLoc ~= "INVTYPE_RELIC" or false
end

local CLASS_ID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
-- the spec to rate for without talents to go by: the one for the group role, and the usual one for damage
local TANK = { WARRIOR = 3, PALADIN = 2, DRUID = 3 }
local HEALER = { PALADIN = 1, PRIEST = 2, SHAMAN = 3, DRUID = 4 }
local DAMAGE = { WARRIOR = 2, PALADIN = 3, HUNTER = 2, ROGUE = 2, PRIEST = 3, SHAMAN = 2, MAGE = 3, WARLOCK = 1, DRUID = 2 }
function U.SpecFor(cls, role, points)
    local best, most = nil, 0
    for i, n in ipairs(points or {}) do if n > most then best, most = i, n end end
    if best and cls == "DRUID" then return best == 1 and 1 or best == 3 and 4 or (role == "TANK" and 3 or 2) end
    return best or (role == "TANK" and TANK[cls]) or (role == "HEALER" and HEALER[cls]) or DAMAGE[cls]
end
local function scaleFor(cls, spec)
    for name, scale in pairs(PawnCommon.Scales) do
        if scale.Provider and scale.ClassID == CLASS_ID[cls] and scale.SpecID == spec then return name end
    end
end

-- the talent points per tree of the player being inspected; nil when the client does not tell
function U.InspectedPoints()
    if not GetTalentTabInfo then return nil end
    local n = (GetNumTalentTabs and GetNumTalentTabs(true)) or 3
    local list, any = {}, false
    for i = 1, min(n or 3, 3) do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i, true)
        local pts = ok and (type(e) == "number" and e or (type(c) == "number" and c)) or 0
        list[i] = pts
        if pts > 0 then any = true end
    end
    return any and list or nil
end

-- what Pawn finds an item worth for a rating, without enchants; nil while the item's data is loading
local function worthOf(link, scale)
    local ok, item = pcall(PawnGetItemData, link)
    if not ok or type(item) ~= "table" then return nil end
    local ok2, _, v = pcall(PawnGetSingleValueFromItem, item, scale)
    return ok2 and type(v) == "number" and v or nil
end

local HAND = { INVTYPE_WEAPON = 1, INVTYPE_WEAPONMAINHAND = 1, INVTYPE_WEAPONOFFHAND = 1, INVTYPE_SHIELD = 1,
    INVTYPE_HOLDABLE = 1, INVTYPE_2HWEAPON = 2 }
-- gear: { [slot] = link }. The change in percent, math.huge for an empty slot, false when the class cannot wear it,
-- "none" when there is no fair comparison, nil when it cannot be told yet
function U.For(link, cls, role, gear, points, level)
    if not (ready() and type(PawnGetSingleValueFromItem) == "function" and CLASS_ID[cls or ""] and gear) then return nil end
    local i = info(link)
    if not i then return nil end
    if not U.Ratable(link) then return "none" end
    level = level or UnitLevel("player") or 1
    if i.classID == 4 and i.subID ~= 0 then
        local from = ARMOR[cls][i.subID]
        if not from or level < from then return false end
    elseif i.classID == 2 then
        local can = false
        for _, s in ipairs(WEAPON[cls]) do if s == i.subID then can = true end end
        if not can then return false end
    end
    local hand = HAND[i.equipLoc]
    if hand and gear[16] then
        local main = info(gear[16])
        if not main then return nil end
        if (main.equipLoc == "INVTYPE_2HWEAPON" and 2 or 1) ~= hand then return "none" end
    end
    local scale = scaleFor(cls, U.SpecFor(cls, role, points))
    if not scale then return "none" end
    local new = worthOf(link, scale)
    if not new then return nil end
    if new < -100000 then return "none" end   -- a kind of item Pawn leaves out for this spec
    local best
    for _, slot in ipairs(SLOTS[i.equipLoc]) do
        local old = gear[slot]
        local skip = false
        -- a one-hand weapon counts for the second hand only for those who already fight with two
        if slot == 17 and i.equipLoc == "INVTYPE_WEAPON" then
            local off = old and info(old)
            if old and not off then return nil end
            skip = not off or off.classID ~= 2
        end
        if not skip then
            local pct
            if old then
                local v = worthOf(old, scale)
                if not v then return nil end
                if v > 0 then pct = (new - v) / v * 100 end
            elseif new > 0 then
                pct = math.huge
            end
            if pct and (not best or pct > best) then best = pct end
        end
    end
    return best or "none"
end

-- yours: Pawn's own verdict when it finds an upgrade, else the same comparison as for the others
function U.Mine(link)
    if not ready() then return nil end
    local i = info(link)
    if not i then return nil end
    if not U.Ratable(link) then return "none" end
    if not canWear(i.classID, i.subID) or not classAllowed(link) then return false end
    local r, wait = U.Rate(link)
    if wait then return nil end
    if r then return r.pct or math.huge end
    local gear = {}
    for slot = 1, 18 do gear[slot] = worn(slot) end
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    return U.For(link, class(), role, gear, U.TreePoints())
end

-- What changes ---------------------------------------------------------------------------
-- Both pieces' stats and what one point is worth, all as Pawn has them, so the table adds up to its verdict.

-- Pawn's stat names in the order shown, with the game's own names for them (else ours, else the one Pawn shows)
local STATS = {
    { "Strength", "SPELL_STAT1_NAME" }, { "Agility", "SPELL_STAT2_NAME" }, { "Stamina", "SPELL_STAT3_NAME" },
    { "Intellect", "SPELL_STAT4_NAME" }, { "Spirit", "SPELL_STAT5_NAME" }, { "Ap", "ITEM_MOD_ATTACK_POWER_SHORT" },
    { "Rap", "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" }, { "FeralAp", own = "STAT_FERALAP" },
    { "SpellDamage", "ITEM_MOD_SPELL_POWER_SHORT" }, { "SpellPower", "ITEM_MOD_SPELL_POWER_SHORT" },
    { "Healing", "ITEM_MOD_SPELL_HEALING_DONE_SHORT" }, { "FireSpellDamage", "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT" },
    { "FrostSpellDamage", "ITEM_MOD_FROST_DAMAGE_DONE_SHORT" }, { "NatureSpellDamage", "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT" },
    { "ShadowSpellDamage", "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT" }, { "ArcaneSpellDamage", "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT" },
    { "HolySpellDamage", "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT" }, { "Mp5", "ITEM_MOD_MANA_REGENERATION_SHORT" },
    { "Hp5", own = "STAT_HPFIVE" }, { "CritRating", "ITEM_MOD_CRIT_RATING_SHORT", pct = true },
    { "SpellCritRating", "ITEM_MOD_CRIT_SPELL_RATING_SHORT", pct = true, with = "CritRating" },
    { "HitRating", "ITEM_MOD_HIT_RATING_SHORT", pct = true },
    { "SpellHitRating", "ITEM_MOD_HIT_SPELL_RATING_SHORT", pct = true, with = "HitRating" },
    { "HasteRating", own = "STAT_HASTE", pct = true },
    { "SpellHasteRating", "ITEM_MOD_HASTE_SPELL_RATING_SHORT", pct = true, with = "HasteRating" },
    { "ExpertiseRating", own = "STAT_EXPERTISE", pct = true }, { "ArmorPenetration", own = "STAT_ARMORPEN" },
    { "SpellPenetration", own = "STAT_SPELLPEN" }, { "DefenseRating", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
    { "DodgeRating", "ITEM_MOD_DODGE_RATING_SHORT", pct = true }, { "ParryRating", "ITEM_MOD_PARRY_RATING_SHORT", pct = true },
    { "BlockRating", "ITEM_MOD_BLOCK_RATING_SHORT", pct = true }, { "BlockValue", "ITEM_MOD_BLOCK_VALUE_SHORT" },
    { "Armor", "RESISTANCE0_NAME" }, { "MeleeDps", own = "STAT_MELEEDPS", dps = true },
    { "RangedDps", own = "STAT_RANGEDDPS", dps = true }, { "Health", "ITEM_MOD_HEALTH_SHORT" }, { "Mana", "ITEM_MOD_MANA_SHORT" },
    { "AllResist" }, { "FireResist", "RESISTANCE2_NAME" }, { "NatureResist", "RESISTANCE3_NAME" },
    { "FrostResist", "RESISTANCE4_NAME" }, { "ShadowResist", "RESISTANCE5_NAME" }, { "ArcaneResist", "RESISTANCE6_NAME" },
}
local function statName(s)
    if s.own then return L()[s.own] end
    local g = s[2] and _G[s[2]]
    if type(g) == "string" and g ~= "" and not g:find("%%") then return g end
    for _, p in ipairs(type(PawnStats) == "table" and PawnStats or {}) do
        if p[2] == s[1] and type(p[1]) == "string" then return p[1] end
    end
    return s[1]
end

-- numbers with the language's decimal sign: whole ones, chances and damage per second with one decimal
local function comma(s)
    if ns.language ~= "enUS" and ns.language ~= "zhCN" then s = s:gsub("%.", ",") end
    return s
end
local function plain(v, s)
    if s.pct then return comma(("%.1f %%"):format(v)) end
    if s.dps then return comma(("%.1f"):format(v)) end
    return tostring(floor(v + 0.5))
end
local function signed(v, s) return (v >= 0 and "+" or "-") .. plain(abs(v), s) end
local function points(v) return comma(("%.1f"):format(v)) end

-- Each stat that changes, the biggest effect first, those that do not count for the spec last:
-- { { s, name, old, new, d, weight, points, counted } }
function U.Changes(r, limit)
    local scale = type(PawnCommon) == "table" and type(PawnCommon.Scales) == "table" and PawnCommon.Scales[r.key]
    local values = scale and scale.Values or {}
    local function worth(key)
        local v = values[key]
        return type(v) == "number" and v > -100000 and v or 0   -- far below: "cannot be used" to Pawn
    end
    local new, old = r.newStats, r.oldStats or {}
    local out, byKey = {}, {}
    if not new or (r.oldLink and not r.oldStats) then return out end
    for _, s in ipairs(STATS) do
        local key = s[1]
        local o, n = old[key] or 0, new[key] or 0
        if type(o) == "number" and type(n) == "number" and abs(n - o) >= ((s.pct or s.dps) and 0.05 or 0.5) then
            local w = worth(key) + (s.dps and worth("Dps") or 0)
            local base = s.with and byKey[s.with]
            if base and base.old == o and base.new == n then
                -- one line of the item that counts for weapons and spells: one row
                base.weight = base.weight + w
            else
                local e = { s = s, name = statName(s), old = o, new = n, d = n - o, weight = w }
                out[#out + 1] = e
                byKey[key] = e
            end
        end
    end
    for _, e in ipairs(out) do e.points, e.counted = e.d * e.weight, e.weight ~= 0 end
    table.sort(out, function(a, b)
        if a.counted ~= b.counted then return a.counted end
        if abs(a.points) ~= abs(b.points) then return abs(a.points) > abs(b.points) end
        if abs(a.d) ~= abs(b.d) then return abs(a.d) > abs(b.d) end
        return a.s[1] < b.s[1]
    end)
    for n = #out, (limit or 8) + 1, -1 do out[n] = nil end
    return out
end

-- The window ---------------------------------------------------------------------------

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


function U:Frame()
    if self.up then return self.up end
    local f = LO.Dialog("ForeverQoLPanelUpgrade", 460, 260)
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
    f.newRow = LO.ItemRow(f)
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
    f.oldRow = LO.ItemRow(f)
    f.oldRow:SetPoint("TOPLEFT", f.newRow, "BOTTOMLEFT", 4, -14)
    f.oldRow:SetWidth(360)
    f.oldRow:SetAlpha(0.8)
    f.pct = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.pct:SetPoint("TOPRIGHT", -24, -70)
    f.arrow = atlas(f:CreateTexture(nil, "OVERLAY"), "upArrow", { "loottoast-arrow-green", "levelup-icon-arrow" })
    f.arrow:SetSize(18, 22)
    f.arrow:SetPoint("RIGHT", f.pct, "LEFT", -6, 1)
    -- why it rates better: a small table of the stats that change (worn, new, change) with a bar for what each
    -- change is worth for your spec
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
                GameTooltip:AddLine(L().UP_ROW_SUM:format(signed(e.d, e.s), points(e.weight), (e.points >= 0 and "+" or "") .. points(e.points)), 1, 1, 1, true)
            else
                GameTooltip:AddLine(L().UP_ROW_UNCOUNTED:format(f.scale or "?"), 0.7, 0.7, 0.7, true)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[n] = row
    end
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    -- for which spec, and whose verdict it is
    f.source = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.source:SetWidth(410)
    f.source:SetWordWrap(false)
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("BOTTOM", 0, 54)
    f.note:SetWidth(400)
    -- the buttons in the panel's look: "Put on" stands out, "Later" plain, "Ignore" quiet
    f.equip = LO.Button(f, 168, L().UP_EQUIP, "primary")
    f.equip:SetPoint("BOTTOMLEFT", 24, 18)
    f.later = LO.Button(f, 120, L().UP_LATER, "secondary")
    f.later:SetPoint("LEFT", f.equip, "RIGHT", 12, 0)
    f.ignore = LO.Button(f, 104, L().LO_IGNORE, "ghost")
    f.ignore:SetPoint("BOTTOMRIGHT", -20, 18)
    -- the buttons and the close button close with a short animation (Esc closes at once: the game hides it)
    f.later:SetScript("OnClick", function() U.Close(f) end)
    f.close:SetScript("OnClick", function() U.Close(f) end)
    f.ignore:SetScript("OnClick", function()
        if f.closing then return end
        local id = f.link and tonumber(f.link:match("item:(%d+)"))
        if id and not f.testing then db().ignoreUpgrade[id] = true end
        f.result = "ignore"
        U.Close(f)
    end)
    f.equip:SetScript("OnClick", function()
        if f.closing then return end
        if f.testing then U.Close(f); return end
        if U.InFight() or not f.link then return end
        U:Equip(f.link, f.slot)
        f.result = "equip"
        U.Close(f)
    end)
    -- "Later", the close button or Esc: put aside until the next good moment
    f:SetScript("OnHide", function()
        if f.testing then f.testing = nil; return end
        if f.link then
            queued[itemKey(f.link)] = nil
            if not f.result then snoozed[itemKey(f.link)] = true end
        end
        C_Timer.After(0.2, function() U:Next() end)
    end)
    -- for the opening (see U.Animate): a soft golden halo around the window (its own frame below the window, so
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
function U.Close(f)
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

function U.Animate(f, target, pctText)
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
function U:Equip(link, slot)
    local how = "bag"
    if C_Item and C_Item.EquipItemByName then how = "C_Item"; pcall(C_Item.EquipItemByName, link, slot)
    elseif EquipItemByName then how = "global"; pcall(EquipItemByName, link, slot)
    else equipFromBag(link, slot) end
    C_Timer.After(0.4, function()
        if how ~= "bag" and not isOn(link, slot) and not asking() then how = how .. "+bag"; equipFromBag(link, slot) end
        C_Timer.After(0.8, function()
            ns.Debug.Set("lootEquip", { how = how, slot = slot, on = isOn(link, slot) })
            if not isOn(link, slot) and not asking() then
                print("|cffffd100" .. ns.title .. "|r: " .. L().UP_EQUIP_FAILED:format(link))
            end
        end)
    end)
end

-- r: see U.Rate
function U:Show(link, r)
    local f = self:Frame()
    f:Skin()
    f.link, f.slot, f.result, f.scale = link, r.slot, nil, r.scale
    f.title:SetText(L().UP_TITLE)
    f.newRow:Set(link, L().UP_NEW)
    -- the glow around the new piece in its quality colour
    local i = info(link)
    local qc = i and i.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[i.quality]
    local cr, cg, cb = 1, 0.82, 0.3
    if qc then cr, cg, cb = qc.r, qc.g, qc.b end
    f.newGlow:SetVertexColor(cr, cg, cb)
    for _, t in ipairs(f.newBorder) do t:SetColorTexture(cr, cg, cb, 0.9) end
    f.oldRow:Set(r.oldLink, r.known and L().UP_BEST_KNOWN or (r.oldLink and L().UP_WORN or L().UP_EMPTY_SLOT))
    -- against a piece worth almost nothing the percentage means little
    local function pctText(v)
        return "|cff20ff20" .. (v > 300 and "> 300 %" or ("+" .. math.max(1, floor(v + 0.5)) .. " %")) .. "|r"
    end
    f.pct:SetText(r.pct and pctText(r.pct) or ("|cff20ff20" .. (r.oldLink and L().UP_BETTER or L().UP_NEW_SLOT) .. "|r"))
    -- the table: header, one row per stat that changes, the bar showing each change's share of the verdict
    local rows = U.Changes(r, #f.rows)
    local top = -176
    local Lc = L()
    local labels = { name = Lc.UP_COL_STAT, old = r.oldLink and (r.known and Lc.UP_COL_OLD or Lc.UP_WORN) or "", new = Lc.UP_NEW, d = Lc.UP_COL_CHANGE, bar = Lc.UP_COL_WEIGHT }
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
            row.old:SetText(r.oldLink and plain(e.old, e.s) or "–")
            row.new:SetText(plain(e.new, e.s))
            row.new:SetTextColor(e.counted and 1 or 0.55, e.counted and 1 or 0.55, e.counted and 1 or 0.55)
            local col = not e.counted and "|cff8c8c8c" or (e.d > 0 and "|cff20ff20" or "|cffff5050")
            row.d:SetText(col .. signed(e.d, e.s) .. "|r")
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
    f.empty:SetText(Lc.UP_NO_CHANGE)
    f.empty:SetShown(#rows == 0 and r.newStats ~= nil and (r.oldStats ~= nil or not r.oldLink))
    if #rows == 0 then after = top - 20 end
    f.source:ClearAllPoints()
    f.source:SetPoint("TOP", 0, after - 8)
    f.source:SetText(Lc.UP_SOURCE:format(r.scale or "?"))
    local notes = {}
    if i and i.bind == 2 then notes[#notes + 1] = Lc.UP_BOE end
    -- the worn piece is enchanted: Pawn compares without, and so does the table
    local enchant = r.oldLink and tonumber(r.oldLink:match("item:%d+:(%d+)"))
    if enchant and enchant > 0 then notes[#notes + 1] = Lc.UP_NO_ENCHANT end
    f.note:SetText(table.concat(notes, "\n"))
    f.equip:SetEnabled(not InCombatLockdown())
    f:SetHeight(-after + 8 + 16 + #notes * 13 + 60)
    local was = f:IsShown()
    f:Show()
    -- counting up to "> 300 %" counts to 301
    if not was then U.Animate(f, r.pct and min(r.pct, 301) or nil, pctText) end
end

-- Development copy: the window with a worn piece against itself and a made-up percentage. Nothing is put on.
function U:Test()
    local link, slot
    for _, s in ipairs({ 5, 16, 1, 7, 3, 10, 18 }) do
        if not link then link, slot = worn(s), s end
    end
    if not link then print("|cffffd100" .. ns.title .. "|r: " .. L().LO_NOTHING); return end
    local f = self:Frame()
    f:Hide()
    f.testing = true
    -- the real stats against a third of them less, rated with the first rating that counts
    local key, scale = next((U.Scales()))
    local ok, item = false, nil
    if ready() then ok, item = pcall(PawnGetItemData, link) end
    local new = ok and type(item) == "table" and item.UnenchantedStats or { Strength = 9, Agility = 7, Stamina = 12, CritRating = 1 }
    local old = {}
    for k, v in pairs(new) do old[k] = type(v) == "number" and v * 0.7 or v end
    self:Show(link, { slot = slot, oldLink = link, pct = 42, scale = scale, key = key, newStats = new, oldStats = old })
end

-- When it opens ------------------------------------------------------------------------

-- in a fight (armour cannot be changed then): from the first blow on, not only once the game locks its frames
function U.InFight()
    if InCombatLockdown() then return true end
    local c = UnitAffectingCombat and UnitAffectingCombat("player")
    if c == nil or ns.Secret(c) then return false end
    return c and true or false
end

-- called back once the fight is over: at its end, or by looking again when the game's frames are not locked (no
-- end-of-fight event to wait for)
local function afterFight(fn)
    U.waiting = fn
    if InCombatLockdown() or U.retrying then return end
    U.retrying = true
    C_Timer.After(2, function()
        U.retrying = false
        local w = U.waiting
        U.waiting = nil
        if w then ns.Debug.Call("Upgrade", w) end
    end)
end

function U:Next()
    if self.up and self.up:IsShown() then return end
    if #queue == 0 then return end
    if U.InFight() then afterFight(function() U:Scan(true); U:Next() end) return end
    local link = table.remove(queue, 1)
    local key = itemKey(link)
    local r = on() and inBags(link) and not snoozed[key] and U.Rate(link) or nil
    if r then self:Show(link, r) else queued[key] = nil; self:Next() end
end

-- offers a piece in your bags if Pawn finds it better, unless ignored, put off or offered already
function U:Offer(link)
    local key, id = itemKey(link), idOf(link)
    if (id and db().ignoreUpgrade[id]) or snoozed[key] or queued[key] then return end
    local r, wait = U.Rate(link)
    if wait then self.missing = true end
    if not r then return end
    queued[key] = true
    queue[#queue + 1] = link
    self:Next()
end

-- the gear in your bags: all of it, or only what came in since the last look
local lastBags = {}
function U:Scan(onlyNew)
    if not on() then return end
    if U.InFight() then
        self.scanAll = self.scanAll or not onlyNew
        afterFight(function() U:Scan(not U.scanAll); U:Next() end)
        return
    end
    if self.scanAll then onlyNew, self.scanAll = false, nil end
    local now = {}
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, ((C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag)) or 0) do
            local it = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
            if it and it.hyperlink then now[itemKey(it.hyperlink)] = it.hyperlink end
        end
    end
    local before = lastBags
    lastBags = now
    for key, link in pairs(now) do
        if not onlyNew or not before[key] then
            -- something that comes in again counts as new: offered even if put off before
            if onlyNew then snoozed[key] = nil end
            self:Offer(link)
        end
    end
    -- the piece in the window is gone (sold, put on by hand): so is the window
    local f = self.up
    if f and f:IsShown() and not f.testing and not f.closing and f.link and not now[itemKey(f.link)] then
        f.result = "gone"
        f:Hide()
    end
end

-- a good moment: everything put off is offered again
function U:Revisit(delay)
    for k in pairs(snoozed) do snoozed[k] = nil end
    C_Timer.After(delay or 3, function() ns.Debug.Call("Upgrade", U.Scan, U, false) end)
end

-- the ignored pieces are offered again (options): said in the chat, and the bags looked at right away
function U:ResetIgnored()
    local d, n = db(), 0
    for _ in pairs(d.ignoreUpgrade) do n = n + 1 end
    d.ignoreUpgrade = {}
    print("|cffffd100" .. ns.title .. "|r: " .. L().LO_IGNORE_RESET:format(n))
    self:Revisit(0.3)
end

ns.OnLogin(function()
    -- a fight begins with the window open: it steps aside and comes back afterwards
    ns.On("PLAYER_REGEN_DISABLED", function()
        local f = U.up
        if f and f:IsShown() and f.link and not f.testing then
            local link = f.link
            f.result = "combat"   -- not put off as with "Later"
            f:Hide()
            table.insert(queue, 1, link)
            queued[itemKey(link)] = true
            U.waiting = U.waiting or function() U:Next() end
        end
    end)
    ns.On("PLAYER_REGEN_ENABLED", function()
        if U.up and U.up:IsShown() then U.up.equip:SetEnabled(true) end
        -- a moment later: the game may still count the last blow as combat
        if U.waiting then
            C_Timer.After(1, function()
                local w = U.waiting
                U.waiting = nil
                if w then ns.Debug.Call("Upgrade", w) end
            end)
        end
    end)
    ns.On("PLAYER_ENTERING_WORLD", function() U:Revisit(4) end)
    ns.On("PLAYER_LEVEL_UP", function() U:Revisit(2) end)
    ns.On("BAG_UPDATE_DELAYED", function()
        if U.bagTimer then return end
        U.bagTimer = true
        C_Timer.After(0.6, function() U.bagTimer = false; ns.Debug.Call("Upgrade", U.Scan, U, true) end)
    end)
    -- item data that was missing has come in: looked at again
    ns.On("GET_ITEM_INFO_RECEIVED", function()
        if not U.missing then return end
        U.missing = false
        C_Timer.After(1, function() ns.Debug.Call("Upgrade", U.Scan, U, false) end)
    end)
end)
