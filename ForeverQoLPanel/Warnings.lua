local _, ns = ...

-- Buff and consumable warnings, out of combat: own class buffs missing, food / flask in instances, weapon buffs
-- missing, own buffs about to run out. Shown as a quiet row of icons with text below the screen centre's top.
local W = {}
ns.Warnings = W

local function db() return ns.db.warnings end
local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })

-- class buffs: each group is satisfied by any of its spells (all ranks share the name)
local CLASS = {
    MAGE = { { 1459, 23028 }, { 168, 7302, 6117 } },              -- Arcane Intellect / Brilliance; an armor
    PRIEST = { { 1243, 21562 }, { 588 } },                        -- Fortitude; Inner Fire
    DRUID = { { 1126, 21849 } },                                  -- Mark / Gift of the Wild
    PALADIN = { { 19740, 19742, 20217, 1038, 19977, 20911, 25782, 25894, 25898, 25899, 25890, 25895 },
        { 465, 7294, 19746, 19876, 19888, 19891, 20218 } },       -- a blessing; an aura
    WARLOCK = { { 687, 706 } },                                   -- Demon Skin / Armor
    HUNTER = { { 13165, 13163, 5118, 13159, 20043 } },            -- an aspect
    SHAMAN = { { 324 } },                                         -- Lightning Shield
}
local WELL_FED = 19705
local FLASKS = { 17626, 17627, 17628, 17629 }
local ELIXIRS = { 17538, 11405, 11334, 3593, 17539, 11474, 26276, 21920, 11348, 17535, 11390, 11406, 3164, 2367, 7844, 11328 }
local IMBUES = { 8017, 8024, 8033, 8232, 2842 }                    -- shaman weapon imbues, rogue poisons

-- Cozy Sleeping Bag: resting on it gives "Well Rested" (more XP, up to 2 hours). The buff's id is not known for sure:
-- found by its name in the client's languages, and learned when it appears after using the bag (db().bagBuffId).
local SLEEPING_BAG, BAG_ICON = 211527, 133662
local BAG_BUFFS = { ["Well Rested"] = true, ["Gut erholt"] = true, ["Bien reposé"] = true, ["Bien descansado"] = true,
    ["Хорошо отдохнувший"] = true, ["休息充分"] = true }
local BAG_REPEAT, BAG_SHORT, BAG_STEADY = 150, 12, 300   -- a short note every 2.5 min (12 s long), steady from 5 min

local name, icon = ns.SpellName, ns.SpellIcon
local FOOD_ICON = "Interface\\Icons\\Spell_Misc_Food"      -- the "Well Fed" buff
local FLASK_ICON = "Interface\\Icons\\INV_Potion_97"       -- Flask of the Titans

local function knows(id) return IsPlayerSpell and IsPlayerSpell(id) end

local CHARGED   -- charge buffs by name, below

-- my buffs: [name] = { expires, duration, mine, icon, id (aura instance), charges }; nil while the game locks them
local function auras()
    local list = {}
    for i = 1, 40 do
        local n, dur, exp, src, ic, inst, stacks, sid, _
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            -- Forever locks auras as "secret" in combat and some encounters; reading them then throws
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok then return nil end
            if not a then break end
            n, dur, exp, src = a.name, a.duration, a.expirationTime, a.sourceUnit
            if ns.Secret(n) or ns.Secret(dur) or ns.Secret(exp) or ns.Secret(src) then n = nil end
            ic = not ns.Secret(a.icon) and a.icon or nil
            inst = not ns.Secret(a.auraInstanceID) and a.auraInstanceID or nil
            stacks = not ns.Secret(a.applications) and a.applications or nil
            sid = not ns.Secret(a.spellId) and a.spellId or nil
        else
            n, ic, stacks, _, dur, exp, src, _, _, sid = UnitBuff("player", i)
            if not n then break end
        end
        if n then
            -- a buff with one charge shows no stack and reads 0
            local charges = stacks and math.max(stacks, 1) or nil
            list[n] = { expires = exp or 0, duration = dur or 0, mine = src == "player", icon = ic, id = inst, charges = charges,
                spellId = sid }
            local rule = CHARGED[n]
            if rule and charges then rule.full = math.max(rule.full or 0, charges) end
        end
    end
    return list
end

-- Charge buffs, counted down in a fight from the hits taken (UNIT_COMBAT stays readable there):
-- the shaman's Lightning Shield loses a charge per hit, at most one every 3.5 s; on Forever Inner Fire has charges
-- too and loses one per physical hit that did damage. Filled with the localized names on first use.
local CHARGE_RULES = {
    { ids = { 324, 325, 905, 945, 8134, 10431, 10432 }, cooldown = 3.5, full = 3 },          -- Lightning Shield
    { ids = { 588, 7128, 602, 1006, 10951, 10952 }, cooldown = 0, full = 20, physical = true, damage = true }, -- Inner Fire
}
CHARGED = setmetatable({}, { __index = function(t, n)
    if rawget(t, "_built") then return nil end
    rawset(t, "_built", true)
    for _, rule in ipairs(CHARGE_RULES) do
        local rn = name(rule.ids[1])
        if rn then rawset(t, rn, rule) end
    end
    return rawget(t, n)
end })

local function anyOf(list, ids)
    for _, id in ipairs(ids) do
        local n = name(id)
        if n and list[n] then return true end
    end
    return false
end

-- While the auras are locked, the last readable list is carried on: buffs drop out when their time runs out, when
-- the game reports their aura instance removed, and come back when I cast them (UNIT_SPELLCAST_SUCCEEDED).
function W:Known()
    -- locked outside combat (encounters): readable again ends it
    if self.locked and not InCombatLockdown() then
        local list = auras()
        if list then self.locked = nil; self.last = list; return list end
    end
    if self.locked then
        local now = GetTime()
        for n, a in pairs(self.locked) do
            if a.expires > 0 and a.expires <= now then self.locked[n] = nil end
        end
        return self.locked
    end
    local list = not InCombatLockdown() and auras()
    if list then
        self.last = list
        return list
    end
    -- just became unreadable: continue from the last list
    self.locked = {}
    for n, a in pairs(self.last or {}) do
        local c = {}
        for k, v in pairs(a) do c[k] = v end
        self.locked[n] = c
    end
    return self:Known()
end

function W:Unlock() self.locked = nil end

local function safe(v) return v ~= nil and not ns.Secret(v) end

-- UNIT_AURA while locked: removed instance IDs, and added auras whose data is readable
function W:AuraChanged(info)
    if not self.locked or type(info) ~= "table" or ns.Secret(info) then return false end
    local changed = false
    local removed = info.removedAuraInstanceIDs
    if safe(removed) then
        for _, inst in ipairs(removed) do
            if safe(inst) then
                for n, a in pairs(self.locked) do
                    if a.id == inst then self.locked[n] = nil; changed = true end
                end
            end
        end
    end
    local added = info.addedAuras
    if safe(added) then
        for _, a in ipairs(added) do
            if safe(a) and safe(a.name) and a.isHelpful ~= false then
                self.locked[a.name] = { expires = safe(a.expirationTime) and a.expirationTime or 0,
                    duration = safe(a.duration) and a.duration or 0, mine = true,
                    icon = safe(a.icon) and a.icon or nil, id = safe(a.auraInstanceID) and a.auraInstanceID or nil }
                changed = true
            end
        end
    end
    ns.Debug.Set("auraLocked", { removedReadable = safe(removed), addedReadable = safe(added) })
    return changed
end

-- a hit taken while locked: spends charges by the rules above; true when a buff ran out of charges
function W:Hit(action, flag, amount, school)
    if not self.locked or ns.Secret(action) or action ~= "WOUND" then return false end
    local physical = not ns.Secret(school) and school == 1
    local noDamage = (not ns.Secret(flag) and flag == "ABSORB") or (not ns.Secret(amount) and amount == 0)
    local now, gone = GetTime(), false
    for n, a in pairs(self.locked) do
        local rule = CHARGED[n]
        if rule and a.charges and a.charges > 0 and (physical or not rule.physical) and not (rule.damage and noDamage)
            and now - (a.spentAt or 0) >= rule.cooldown then
            a.charges = a.charges - 1
            a.spentAt = now
            if a.charges == 0 then self.locked[n] = nil; gone = true end
        end
    end
    return gone
end

-- my own cast while locked: a class buff counts as there again
function W:Cast(spellID)
    if not self.locked or not safe(spellID) then return false end
    local n = name(spellID)
    if not n then return false end
    local mine = CHARGED[n] ~= nil
    local _, class = UnitClass("player")
    for _, group in ipairs(CLASS[class] or {}) do
        for _, id in ipairs(group) do
            if name(id) == n then mine = true end
        end
    end
    if not mine then return false end
    -- a recast fills the charges but keeps the wait since the last one spent
    local old, rule = self.locked[n], CHARGED[n]
    self.locked[n] = { expires = 0, duration = 0, mine = true, icon = icon(spellID),
        charges = rule and rule.full or nil, spentAt = old and old.spentAt }
    return true
end

-- the sleeping bag's buff in a list of buffs: { name, aura } or nil; its id is learned on the way
function W:BagBuff(list)
    local d = db()
    for n, a in pairs(list or {}) do
        if (d.bagBuffId and a.spellId == d.bagBuffId) or BAG_BUFFS[n] then
            if a.spellId and not d.bagBuffId then d.bagBuffId = a.spellId end
            return n, a
        end
    end
    -- just used the bag: a long buff that came after it is its buff (any language)
    if self.bagUsedAt and GetTime() - self.bagUsedAt < 300 then
        for n, a in pairs(list or {}) do
            if a.spellId and a.duration >= 1800 and a.expires - a.duration >= self.bagUsedAt - 1 then
                d.bagBuffId = a.spellId
                return n, a
            end
        end
    end
end

-- the bag can be used now (not waiting for its cooldown)
local function bagReady()
    local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not f then return true end
    local ok, start, dur = pcall(f, SLEEPING_BAG)
    if not ok or ns.Secret(start) or ns.Secret(dur) or type(start) ~= "number" or type(dur) ~= "number" then return true end
    return dur <= 1.5 or start + dur - GetTime() <= 0
end
W.BagReady = bagReady

-- Sleeping bag (below level 60, while you carry it): its buff missing (the bag ready, not in a rested place: it does
-- not work there), and its buff running out - a short note from db().bagWarnAt minutes on, every 2.5 minutes, steady
-- in the last 5. Returns the warning or nil.
-- what it saw, in the debug data: the buffs (name, id, minutes left of the whole), whether the bag counts and why not
local function bagDebug(why, extra, list, now)
    local seen = {}
    for n, a in pairs(list or {}) do
        seen[#seen + 1] = ("%s #%s %s/%s"):format(tostring(n), tostring(a.spellId), a.expires and a.expires > 0 and math.floor((a.expires - now) / 60) or "-",
            a.duration and math.floor(a.duration / 60) or "-")
    end
    table.sort(seen)
    local t = { why = why, buffs = seen, count = ns.ItemCount(SLEEPING_BAG), level = UnitLevel("player"),
        resting = IsResting and IsResting() or false, ready = bagReady(), learnedId = db().bagBuffId }
    for k, v in pairs(extra or {}) do t[k] = v end
    ns.Debug.Set("bagWarning", t)
end

function W:BagWarning(list, now)
    local d = db()
    if not d.bag then return nil end
    if (UnitLevel("player") or 60) >= 60 or ns.ItemCount(SLEEPING_BAG) == 0 then bagDebug("level or no bag", nil, list, now); return nil end
    local n, a = self:BagBuff(list)
    if not n then
        -- in towns and inns too, unless switched off there
        if bagReady() and (d.bagResting ~= false or not (IsResting and IsResting())) then
            bagDebug("missing", nil, list, now)
            return { ns.ItemIcon(SLEEPING_BAG) or BAG_ICON, L.WARN_BAG, "cons", "bag" }
        end
        bagDebug("buff not found, bag not ready or resting", nil, list, now)
        return nil
    end
    if (a.expires or 0) <= 0 then bagDebug("buff without an end", { buff = n }, list, now); return nil end
    local left, at = a.expires - now, math.min(d.bagWarnAt or 15, 30) * 60
    if left <= 0 then return nil end
    -- steady from 5 minutes
    local steady = BAG_STEADY
    local show = left <= steady or (left <= at and (at - left) % BAG_REPEAT < BAG_SHORT)
    bagDebug(show and "expiring" or "buff ok", { buff = n, left = math.floor(left), at = at, steady = steady }, list, now)
    if not show then return nil end
    return { a.icon or BAG_ICON, L.WARN_BAG_EXPIRING:format(math.ceil(left / 60)), "buffs", "bagexp" }
end

-- A hunter of the group low on ammunition (from the group's XP data): a short note for everyone using the addon, once
-- when it drops below db().groupAmmoMin; again only after it went back up.
W.groupAmmo = {}
W.GROUP_AMMO_SECS = 10
function W:GroupAmmoWarnings(now, out)
    local d = db()
    local G, T = ns.GroupXP, ns.Together
    if not (d.groupAmmo and G and G.members and T and T.InGroup()) then return end
    local roster = T.Roster()
    for who, m in pairs(G.members) do
        local ammo = type(m) == "table" and tonumber(m.ammo)
        if roster[who] and ammo and ammo >= 0 then
            if ammo < (d.groupAmmoMin or 600) then
                self.groupAmmo[who] = self.groupAmmo[who] or now
                if now - self.groupAmmo[who] < W.GROUP_AMMO_SECS then
                    out[#out + 1] = { "Interface\\Icons\\INV_Ammo_Arrow_02", L.WARN_GROUP_AMMO:format(who, ammo), "cons", "gammo" .. who }
                end
            else
                self.groupAmmo[who] = nil
            end
        end
    end
end

-- what is missing now: { { icon, text, group ("buffs" / "cons"), key (stable, for the appear animation) } }
function W:Check()
    local out = {}
    local list = self:Known()
    local _, class = UnitClass("player")
    if db().classBuffs then
        for _, group in ipairs(CLASS[class] or {}) do
            local known
            for _, id in ipairs(group) do if knows(id) then known = known or id end end
            if known and not anyOf(list, group) then out[#out + 1] = { icon(known), L.WARN_MISSING:format(name(known) or "?"), "buffs", "class" .. known } end
        end
    end
    local inInstance, kind = IsInInstance()
    local group = inInstance and (kind == "party" or kind == "raid")
    -- where: "world" everywhere, "instance" dungeons and raids, "raid" raids only
    local function here(where)
        if where == "world" then return true end
        if where == "raid" then return inInstance and kind == "raid" end
        return group
    end
    if db().food and here(db().foodWhere) then
        local fed = name(WELL_FED)
        if fed and not list[fed] then out[#out + 1] = { icon(WELL_FED) or FOOD_ICON, L.WARN_FOOD, "cons", "food" } end
    end
    if db().flask and here(db().flaskWhere) and not anyOf(list, FLASKS) and not anyOf(list, ELIXIRS) then
        out[#out + 1] = { icon(FLASKS[1]) or FLASK_ICON, L.WARN_FLASK, "cons", "flask" }
    end
    if db().weapon and GetWeaponEnchantInfo then
        local ok, hasMain = pcall(GetWeaponEnchantInfo)
        if not ok or ns.Secret(hasMain) then hasMain = self.lastWeapon else self.lastWeapon = hasMain end
        local imbuer = false
        for _, id in ipairs(IMBUES) do if knows(id) then imbuer = true end end
        if hasMain then self.hadWeaponBuff = true end
        -- rogues and shamans always; everyone else only after a weapon buff ran out this session
        if not hasMain and (imbuer or self.hadWeaponBuff) and GetInventoryItemLink("player", 16) then
            out[#out + 1] = { GetInventoryItemTexture("player", 16), L.WARN_WEAPON, "cons", "weapon" }
        end
    end
    -- ammo: hunters only (the only class that shoots it)
    local _, myClass = UnitClass("player")
    if db().ammo and myClass == "HUNTER" and ns.Elements and ns.Elements.AmmoCount then
        local n, link = ns.Elements.AmmoCount()
        if (n or 0) < (db().ammoMin or 200) and (n ~= nil or not link) then
            local tex = link and ns.ItemIcon(link) or "Interface\\Icons\\INV_Ammo_Arrow_02"
            local text = (n or 0) == 0 and L.WARN_AMMO_NONE or L.WARN_AMMO:format(n)
            out[#out + 1] = { tex, text, "cons", "ammo" }
        end
    end
    local now = GetTime()
    local bag = self:BagWarning(list, now)
    if bag then out[#out + 1] = bag end
    self:GroupAmmoWarnings(now, out)
    if db().expiring then
        local bagBuff = self:BagBuff(list)
        for n, a in pairs(list) do
            if n ~= bagBuff and a.mine and a.duration >= 120 and a.expires > 0 and a.expires - now < 60 then
                out[#out + 1] = { a.icon, L.WARN_EXPIRING:format(n, math.max(0, math.floor(a.expires - now))), "buffs", "exp" .. n }
            end
        end
    end
    return out
end

-- Frames -------------------------------------------------------------------------
-- Two groups, each its own frame: buffs (class buffs, expiring) and consumables (food, flask, weapon buff).
-- Move mode (from the options) works like Edit Mode: blue boxes, drag them; dropped next to the other one they snap
-- together and move as a group; Shift-drag takes one out of the group; right-click finishes.
-- New warnings get a short animation (pulse, bounce, flash or wave), as often as the global animation setting allows.

local ICON, ROW_W, GAP, SNAP = 28, 340, 6, 24
local GROUPS = { "buffs", "cons" }
local OTHER = { buffs = "cons", cons = "buffs" }
local DEFAULT_POS = { "TOP", "TOP", 0, -150 }
local SIDES = {   -- follower point, leader point, x, y
    BOTTOM = { "TOP", "BOTTOM", 0, -GAP }, TOP = { "BOTTOM", "TOP", 0, GAP },
    RIGHT = { "LEFT", "RIGHT", GAP, 0 }, LEFT = { "RIGHT", "LEFT", -GAP, 0 },
}
W.frames = {}

local function link() return db().link end   -- { follower, leader, side } or nil (default: consumables below buffs)

-- snapped: dropped in move mode, onto the grid (Mover.lua)
local function savePosition(f, snapped)
    local x, y = f:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (x and ux) then return end
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local cx, cy = math.floor(x * s - ux + 0.5), math.floor(y * s - uy + 0.5)
    if snapped then cx, cy = ns.Mover.SnapCenter(f) end
    db().pos = db().pos or {}
    db().pos[f.group] = { "CENTER", "CENTER", cx, cy }
end

local function anchor(f)
    f:ClearAllPoints()
    f:SetScale(db().scale or 1)
    local l = link()
    if l and l.follower == f.group then
        local side = SIDES[l.side] or SIDES.BOTTOM
        f:SetPoint(side[1], W.frames[l.leader], side[2], side[3], side[4])
        return
    end
    local p = db().pos and db().pos[f.group] or DEFAULT_POS
    if f.group == "cons" and not (db().pos and db().pos.cons) then p = { "TOP", "TOP", 0, -150 - 3 * (ICON + 8) } end
    -- scaled frames: offsets were saved in UIParent units
    local s = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    f:SetPoint(p[1], UIParent, p[2], p[3] * s, p[4] * s)
end

local function placeAll()
    -- the leader first, so the follower can anchor to it
    local l = link()
    if l then anchor(W.frames[l.leader]); anchor(W.frames[l.follower])
    else for _, g in ipairs(GROUPS) do anchor(W.frames[g]) end end
end

-- dropped close to the other frame: which side to snap to (nil = too far)
local function snapSide(f, o)
    local l1, b1, w1, h1 = f:GetRect()
    local l2, b2, w2, h2 = o:GetRect()
    if not (l1 and l2) then return nil end
    local s1, s2 = f:GetEffectiveScale(), o:GetEffectiveScale()
    l1, b1, w1, h1 = l1 * s1, b1 * s1, w1 * s1, h1 * s1
    l2, b2, w2, h2 = l2 * s2, b2 * s2, w2 * s2, h2 * s2
    local overlapX = l1 < l2 + w2 + SNAP and l2 < l1 + w1 + SNAP
    local overlapY = b1 < b2 + h2 + SNAP and b2 < b1 + h1 + SNAP
    if not (overlapX and overlapY) then return nil end
    local dx, dy = (l1 + w1 / 2) - (l2 + w2 / 2), (b1 + h1 / 2) - (b2 + h2 / 2)
    if math.abs(dy) * w2 >= math.abs(dx) * h2 then return dy < 0 and "BOTTOM" or "TOP" end
    return dx > 0 and "RIGHT" or "LEFT"
end

local function startDrag(f)
    if not W.moving then return end
    local l = link()
    if IsShiftKeyDown() and l then
        -- out of the group: both keep their current place
        for _, g in ipairs(GROUPS) do savePosition(W.frames[g]) end
        db().link = false
        placeAll()
    end
    l = link()
    local mover = (l and l.follower == f.group) and W.frames[l.leader] or f
    W.dragging = mover
    ns.Mover:StartDrag(mover)   -- follows the cursor, on the grid
end

local function stopDrag()
    local f = W.dragging
    if not f then return end
    W.dragging = nil
    ns.Mover:StopDrag()
    savePosition(f, true)
    if not link() then
        local o = W.frames[OTHER[f.group]]
        local side = snapSide(f, o)
        if side then
            savePosition(o)
            db().link = { follower = f.group, leader = o.group, side = side }
        end
    end
    placeAll()
end

local function createFrame(group)
    local f = CreateFrame("Frame", "ForeverQoLPanelWarnings" .. (group == "buffs" and "" or "Cons"), UIParent)
    f.group = group
    f:SetSize(ROW_W, ICON + 4)
    -- above game texts like errors and raid warnings (DIALOG), still below menus and tooltips
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(500)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f.rows = {}
    f.shown = {}
    f.box = f:CreateTexture(nil, "BACKGROUND")
    f.box:SetPoint("TOPLEFT", -4, 4)
    f.box:SetPoint("BOTTOMRIGHT", 4, -4)
    if not ns.SetAtlas(f.box, "editSel", { "editmode-actionbar-selected-nineslice-center" }) then
        f.box:SetColorTexture(0.25, 0.55, 1, 0.3)
    end
    f.box:SetVertexColor(0.45, 0.7, 1, 0.55)
    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.label:SetPoint("BOTTOM", f, "TOP", 0, 8)
    f.box:Hide(); f.label:Hide()
    f:RegisterForDrag("LeftButton")
    -- drag and mouse scripts switch the mouse on: off again, so the warnings never catch clicks outside move mode
    f:SetScript("OnDragStart", startDrag)
    f:SetScript("OnDragStop", stopDrag)
    f:SetScript("OnMouseUp", function(_, button) if W.moving and button == "RightButton" then ns.Mover:Toggle(false) end end)
    f:EnableMouse(false)
    W.frames[group] = f
    return f
end

local function frames()
    if not W.frames.buffs then
        createFrame("buffs"); createFrame("cons")
        -- consumables sit below the buffs as a group until moved apart
        if db().link == nil then db().link = { follower = "cons", leader = "buffs", side = "BOTTOM" } end
        placeAll()
        W.frame = W.frames.buffs
    end
    return W.frames
end

local function styleIcon(r, tex)
    ns.StyleIcon(r, tex, db().iconShape, ICON)
end

-- Animations ---------------------------------------------------------------------
-- Driven frame by frame (OnUpdate) rather than with animation groups: the rows are re-anchored on every update,
-- which cut Blizzard's animations short. Pulse fades the row, bounce lifts it, flash brightens the icon in its own
-- shape, wave sends rings outwards from the icon.

local PERIOD = { pulse = 1.0, bounce = 0.5, flash = 0.8, wave = 1.1, pop = 0.7, shake = 0.6 }
local TEXT_PERIOD = { wave = 1.2, pulse = 1.0, glow = 1.0, slide = 1.0 }

-- how often a new warning animates: 0 = never
local function repeats()
    local m = ns.Motion and ns.Motion() or "full"
    if m == "off" or ((db().anim or "pulse") == "none" and (db().textAnim or "none") == "none") then return 0 end
    return m == "reduced" and 1 or 3
end

local function anchorRow(r)
    r:ClearAllPoints()
    r:SetPoint("TOP", r:GetParent(), "TOP", r.dx or 0, (r.baseY or 0) + (r.dy or 0))
end

local function anchorText(r, x)
    r.text:ClearAllPoints()
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 8 + (x or 0), 0)
end

local function textColor()
    local c = db().textColor or { 1, 0.82, 0 }
    return c[1], c[2], c[3]
end

local function stopAnims(r)
    r:SetScript("OnUpdate", nil)
    r:SetAlpha(1)
    r.flash:Hide()
    r.wave:Hide()
    if r.popped then r.popped = nil; r.icon:SetSize(ICON, ICON); if r.ringSize then r.ring:SetSize(r.ringSize, r.ringSize) end end
    if (r.dy or 0) ~= 0 or (r.dx or 0) ~= 0 then r.dy, r.dx = 0, 0; anchorRow(r) end
    -- the text back to its place, look and whole
    if r.textMoved then r.textMoved = nil; anchorText(r) end
    r.text:SetAlpha(1)
    r.text:SetTextColor(textColor())
    for _, l in ipairs(r.letters or {}) do l:Hide() end
    r.text:Show()
end

-- the flash is a brighter copy of the icon (additive), masked like the icon: round stays round
local function prepareFlash(r)
    r.flash:SetTexture(r.icon:GetTexture())
    r.flash:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if r.masked and r.mask and not r.flashMasked then r.flash:AddMaskTexture(r.mask); r.flashMasked = true end
    if not r.masked and r.flashMasked then r.flash:RemoveMaskTexture(r.mask); r.flashMasked = false end
end

-- the wave is the icon's frame shape (ring or square frame), growing and fading
local function prepareWave(r)
    local shape = db().iconShape
    if shape == nil or shape == "panel" then shape = ns.db.panel.iconBorder end
    if shape == "square" then
        ns.SetAtlas(r.wave, "frame", { "ui-hud-actionbar-iconframe", "ui-hud-actionbar-iconframe-c60" })
    else
        ns.SetAtlas(r.wave, "ring", { "voicechat-portrait-ring", "worldquest-tracker-ring" })
    end
    r.wave:SetVertexColor(1, 0.82, 0.3)
end

-- the letter wave: the text split into one font string per letter (UTF-8 aware), each placed where it stands in
-- the whole text, so the letters can rise one after another
local function prepareLetters(r)
    local text = r.text:GetText() or ""
    if text:find("|") then return false end   -- colour codes and textures stay whole
    local font, size, flags = r.text:GetFont()
    if not font then return false end
    r.letters = r.letters or {}
    r.measure = r.measure or r:CreateFontString(nil, "OVERLAY")
    r.measure:SetFont(font, size, flags)
    r.measure:Hide()
    local sx, sy = r.text:GetShadowOffset()
    local cr, cg, cb = textColor()
    local n, prefix = 0, ""
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        local l = r.letters[n] or r:CreateFontString(nil, "OVERLAY")
        r.letters[n] = l
        l:SetFont(font, size, flags)
        l:SetShadowOffset(sx or 0, sy or 0)
        l:SetShadowColor(0, 0, 0, 1)
        l:SetTextColor(cr, cg, cb)
        l:SetText(ch)
        r.measure:SetText(prefix)
        l.x = (prefix == "" and 0 or (r.measure:GetStringWidth() or 0))
        l:ClearAllPoints()
        l:SetPoint("LEFT", r.icon, "RIGHT", 8 + l.x, 0)
        l:Show()
        prefix = prefix .. ch
    end
    for k = n + 1, #r.letters do r.letters[k]:Hide() end
    r.letterCount = n
    r.text:Hide()
    return n > 0
end

local function playAnim(r)
    stopAnims(r)
    local n = repeats()
    if n == 0 then return end
    local kind = db().anim or "pulse"
    local tkind = db().textAnim or "none"
    local period = kind ~= "none" and (PERIOD[kind] or 1) or (TEXT_PERIOD[tkind] or 1)
    local t, total = 0, n * period
    if kind == "flash" then prepareFlash(r); r.flash:SetAlpha(0); r.flash:Show() end
    if kind == "wave" then prepareWave(r); r.wave:SetAlpha(0); r.wave:Show() end
    if kind == "pop" then r.popped = true; r.ringSize = r.ring:GetWidth() end
    if tkind == "wave" and not prepareLetters(r) then tkind = "none" end
    local cr, cg, cb = textColor()
    r:SetScript("OnUpdate", function(self, elapsed)
        t = t + elapsed
        if t >= total then stopAnims(self) return end
        local phase = (t % period) / period                    -- 0 -> 1 in each period
        local wave = 0.5 - 0.5 * math.cos(2 * math.pi * phase)  -- 0 -> 1 -> 0
        if kind == "bounce" then
            self.dy = 8 * math.abs(math.sin(math.pi * phase))
            anchorRow(self)
        elseif kind == "flash" then
            self.flash:SetAlpha(0.8 * wave)
        elseif kind == "wave" then
            local size = ICON * (1.15 + 1.1 * phase)
            self.wave:SetSize(size, size)
            self.wave:SetAlpha(0.9 * (1 - phase) * (1 - phase))
        elseif kind == "pop" then
            local k = 1 + 0.35 * math.sin(math.pi * math.min(1, phase * 1.6)) * (phase < 0.625 and 1 or 0)
            self.icon:SetSize(ICON * k, ICON * k)
            if self.ringSize then self.ring:SetSize(self.ringSize * k, self.ringSize * k) end
        elseif kind == "shake" then
            self.dx = 5 * math.sin(phase * 6 * math.pi) * (1 - phase)
            anchorRow(self)
        elseif kind == "pulse" then
            self:SetAlpha(1 - 0.65 * wave)
        end
        -- the text: its own animation on the same beat
        local tp = (t % (TEXT_PERIOD[tkind] or 1)) / (TEXT_PERIOD[tkind] or 1)
        if tkind == "wave" then
            for k = 1, self.letterCount or 0 do
                local l = self.letters[k]
                local v = math.sin(2 * math.pi * tp - (k - 1) * 0.35)
                l:SetPoint("LEFT", self.icon, "RIGHT", 8 + l.x, v > 0 and 5 * v or 0)
            end
        elseif tkind == "pulse" then
            self.text:SetAlpha(1 - 0.6 * (0.5 - 0.5 * math.cos(2 * math.pi * tp)))
        elseif tkind == "glow" then
            local g = 0.75 * (0.5 - 0.5 * math.cos(2 * math.pi * tp))
            self.text:SetTextColor(cr + (1 - cr) * g, cg + (1 - cg) * g, cb + (1 - cb) * g)
        elseif tkind == "slide" and t < 0.45 then
            -- once, at the start: the text glides in from the right and fades in
            local k = t / 0.45
            self.textMoved = true
            anchorText(self, 40 * (1 - k) * (1 - k))
            self.text:SetAlpha(k)
        elseif tkind == "slide" and self.textMoved then
            self.textMoved = nil; anchorText(self); self.text:SetAlpha(1)
        end
    end)
end

-- Showing ------------------------------------------------------------------------

local function row(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r:SetSize(ROW_W, ICON + 4)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ICON, ICON)
    r.ring = r:CreateTexture(nil, "OVERLAY")
    r.ring:SetPoint("CENTER", r.icon, "CENTER")
    r.flash = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.flash:SetBlendMode("ADD")
    r.flash:SetAllPoints(r.icon)
    r.flash:Hide()
    r.wave = r:CreateTexture(nil, "OVERLAY", nil, 3)
    r.wave:SetPoint("CENTER", r.icon, "CENTER")
    r.wave:SetBlendMode("ADD")
    r.wave:Hide()
    -- the optional background: a soft dark shadow behind icon and text (no hard edges)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:Hide()
    r.text = r:CreateFontString(nil, "OVERLAY")
    r.text:SetFont(ns.FontFile(), 15, "OUTLINE")
    r.text:SetTextColor(1, 0.82, 0)
    -- icon anchored to the row (a mask on a texture that hangs on a font string stays empty), text on the icon
    anchorText(r)
    f.rows[i] = r
    return r
end

-- the look of a row's text and background, as set in the options
local function styleRow(r, width)
    local d = db()
    local c = d.textColor or { 1, 0.82, 0 }
    local outline = d.outline or "OUTLINE"
    r.text:SetFont(ns.FontFile(), d.fontSize or 15, outline ~= "none" and outline ~= "shadow" and outline or "")
    r.text:SetTextColor(c[1], c[2], c[3])
    if outline == "shadow" then r.text:SetShadowOffset(1.5, -1.5); r.text:SetShadowColor(0, 0, 0, 1)
    else r.text:SetShadowOffset(0, 0) end
    if (d.background or "none") == "shadow" then
        if not r.bgSet then
            r.bgSet = true
            if not ns.SetAtlas(r.bg, "warnShadow", { "OBJFX_Glow" }) then r.bg:SetColorTexture(0, 0, 0, 0.35) end
            r.bg:SetVertexColor(0, 0, 0)
        end
        r.bg:ClearAllPoints()
        r.bg:SetPoint("CENTER", r.icon, "LEFT", width / 2, 0)
        r.bg:SetSize(width + 90, ICON + 26)
        r.bg:SetAlpha(d.backgroundAlpha or 0.7)
        r.bg:Show()
    else
        r.bg:Hide()
    end
end

-- row i of frame f showing warning w ({ icon, text }) in the look set in the options
local function placeRow(f, i, w)
    local r = row(f, i)
    local gap = db().rowGap or 8
    r.baseY = -(i - 1) * (ICON + gap)
    anchorRow(r)
    r.text:SetText(w[2])
    styleRow(r, 0)
    local width = ICON + 8 + (r.text:GetStringWidth() or 0)
    -- centred, or aligned to the left or right edge of the box
    r.icon:ClearAllPoints()
    local align = db().align or "center"
    if align == "left" then r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
    elseif align == "right" then r.icon:SetPoint("LEFT", r, "RIGHT", -width, 0)
    else r.icon:SetPoint("LEFT", r, "CENTER", -width / 2, 0) end
    styleRow(r, width)
    styleIcon(r, w[1])
    r:Show()
    return r
end

local function showGroup(f, list)
    local seen = {}
    for i, w in ipairs(list) do
        local r = placeRow(f, i, w)
        if i == 1 then
            -- diagnosis of the icon look (read from the SavedVariables after /reload)
            ns.Debug.Set("warnIcon", { tex = tostring(w[1]), shape = tostring(db().iconShape), panel = ns.db.panel.iconBorder,
                got = tostring((r.icon:GetTexture())), w = r.icon:GetWidth(), masked = r.masked or false })
        end
        local key = w[4] or w[2]
        -- right after a loading screen nothing animates yet (it would run unseen behind the screen); such a warning
        -- counts as new until then and animates once the world is visible
        local ready = GetTime() >= (W.readyAt or 0)
        if ready then seen[key] = true end
        if not W.moving and ready then
            -- new warnings animate; a warning that stays again every 30 s, or without pause, as set
            local again = db().animRepeat
            local idle = not r:GetScript("OnUpdate")
            if not f.shown[key] or r.key ~= key then
                playAnim(r); r.lastPlay = GetTime()
            elseif idle and (again == "always" or (again == "30" and GetTime() - (r.lastPlay or 0) >= 30)) then
                playAnim(r); r.lastPlay = GetTime()
            end
            r.key = key
        end
    end
    for i = #list + 1, #f.rows do stopAnims(f.rows[i]); f.rows[i]:Hide() end
    f.shown = seen
    -- an empty frame collapses, so a group closes up; in move mode both stay visible
    local gap = db().rowGap or 8
    f:SetHeight(#list > 0 and #list * (ICON + gap) - gap + 4 or 1)
    f:SetShown(#list > 0)
end

-- Sounds per category -------------------------------------------------------------------
-- Each kind of warning has its own sound (or none); it plays when a warning of that kind appears.
-- The game's own sounds; one this client does not have simply stays silent.
W.SOUNDS = {   -- choice -> SOUNDKIT name (or false), id when the name is missing
    raid = { "RAID_WARNING", 8959 }, ready = { "READY_CHECK", 8960 }, alarm = { "ALARM_CLOCK_WARNING_3", 12889 },
    alarmB = { "ALARM_CLOCK_WARNING_1", 18871 }, alarmC = { "ALARM_CLOCK_WARNING_2", 12867 },
    boss = { "RAID_BOSS_EMOTE_WARNING", 12197 }, whisper = { "TELL_MESSAGE", 3081 }, ping = { "MAP_PING", 3175 },
    questFail = { "IG_QUEST_FAILED", 847 }, invite = { "IG_PLAYER_INVITE", 880 }, levelUp = { false, 888 },
    bgReady = { "PVP_THROUGH_QUEUE", 8459 }, auction = { "AUCTION_WINDOW_OPEN", 5274 }, coins = { "LOOT_WINDOW_COIN_SOUND", 120 },
    -- not from the game, so they stand out (media/sounds, CC0)
    fsEnemy = { file = "enemy" }, fsAlarm = { file = "stealth" }, fsTarget = { file = "targetme" }, fsProc = { file = "powerup" },
    fsError = { file = "error" },
}
W.SOUND_ORDER = { "fsEnemy", "fsAlarm", "fsTarget", "fsProc", "fsError", "raid", "boss", "ready", "bgReady", "alarm", "alarmB", "alarmC", "whisper", "invite", "ping",
    "questFail", "levelUp", "auction", "coins" }
W.SOUND_CATS = { "Class", "Expiring", "Food", "Flask", "Weapon", "Ammo", "Bag", "GroupAmmo" }   -- db key: "sound" .. cat

-- the category of a warning, from its stable key
local function category(key)
    key = tostring(key or "")
    if key:find("^class") then return "Class" end
    if key:find("^exp") then return "Expiring" end
    if key:find("^bag") then return "Bag" end
    if key:find("^gammo") then return "GroupAmmo" end
    return ({ food = "Food", flask = "Flask", weapon = "Weapon", ammo = "Ammo" })[key]
end

function W.PlaySound(choice)
    local s = W.SOUNDS[choice or ""]
    if not s then return end
    if s.file then
        if PlaySoundFile then pcall(PlaySoundFile, ns.MEDIA .. "sounds\\" .. s.file .. ".ogg", "Master") end
        return
    end
    if not PlaySound then return end
    local id = (s[1] and SOUNDKIT and SOUNDKIT[s[1]]) or s[2]
    pcall(PlaySound, id, "Master")
end


-- The panel element "Warnings", when it is on the panel and to be seen
function W.PanelCell()
    local E = ns.Elements
    local cell = E and E.cells and E.cells.warnings
    if cell and E:Shown("warnings") and cell:IsVisible() then return cell end
end

-- the middle of the screen: always, unless the warnings go to the panel only and the element is there to take them
function W.ToScreen()
    return (db().showAt or "screen") ~= "panel" or W.PanelCell() == nil
end

function W:Show(list)
    local fr = frames()
    local split = { buffs = {}, cons = {} }
    local screen = self.moving or self.previewing or W.ToScreen()
    for _, w in ipairs(screen and list or {}) do
        local g = split[w[3] or "buffs"] or split.buffs
        g[#g + 1] = w
    end
    showGroup(fr.buffs, split.buffs)
    showGroup(fr.cons, split.cons)
    -- new warnings: each one's category sound, every sound once
    local seen, played = {}, {}
    for _, w in ipairs(list) do
        local key = w[4] or w[2]
        seen[key] = true
        if not self.moving and not (self.seen or {})[key] then
            local cat = category(w[4])
            local snd = cat and db()["sound" .. cat]
            if snd and snd ~= "none" and not played[snd] then played[snd] = true; W.PlaySound(snd) end
        end
    end
    -- something new: the list below the element opens again (if it opens by itself)
    if not self.moving and not self.previewing then
        for key in pairs(seen) do if not (self.seen or {})[key] then self.dismissed = false end end
    end
    -- while moving the samples show: they must not count as known when the real warnings come back
    if not self.moving then self.seen = seen end
    self.count = #list
    if not self.moving and not self.previewing then
        self.current = list
        self:UpdatePanel()
    end
end

-- The list below the panel element: what is missing, one row each (icon and text). It opens by itself when
-- something new comes up (setting panelAuto, with the warnings going to the panel), a click on the element closes
-- or opens it. Not a protected frame: it hangs on the element and moves with the panel.
local DROP_ROW, DROP_ICON = 22, 16
function W:DropFrame()
    if self.drop then return self.drop end
    local f = CreateFrame("Frame", "ForeverQoLPanelWarningList", UIParent, "BackdropTemplate")
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(60)
    f:SetSize(200, 40)
    f:SetScript("OnSizeChanged", function(s) ns.UI.Skin(s) end)
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function() W:Toggle() end)
    f.rows = {}
    f:Hide()
    self.drop = f
    return f
end

local function dropRow(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r:SetHeight(DROP_ROW)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(DROP_ICON, DROP_ICON)
    r.icon:SetPoint("LEFT", 0, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
    r.text:SetJustifyH("LEFT")
    f.rows[i] = r
    return r
end

function W:UpdatePanel()
    local list = self.current or {}
    -- the element's text follows at once (not with the panel's next tick)
    local sig = #list .. ":" .. tostring(db().enabled)
    if sig ~= self.panelSig and ns.Elements and ns.Elements.UpdateTexts then
        self.panelSig = sig
        ns.Elements:UpdateTexts()
    end
    self:UpdateDrop()
end

function W:UpdateDrop()
    local list = self.current or {}
    local cell = W.PanelCell()
    local d = db()
    local auto = (d.showAt or "screen") ~= "screen" and d.panelAuto ~= false and not self.dismissed
    local f = self.drop
    if not (cell and #list > 0 and (self.pinned or auto)) then
        if f then f:Hide() end
        return
    end
    f = self:DropFrame()
    local y, w = 12, 180
    for i, warn in ipairs(list) do
        local r = dropRow(f, i)
        r.icon:SetTexture(warn[1] or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.text:SetText(warn[2])
        local c = d.textColor or { 1, 0.82, 0 }
        r.text:SetTextColor(c[1], c[2], c[3])
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 14, -y)
        r:SetPoint("RIGHT", -14, 0)
        r:Show()
        y = y + DROP_ROW
        w = math.max(w, (r.text:GetStringWidth() or 0) + DROP_ICON + 8 + 28)
    end
    for i = #list + 1, #f.rows do f.rows[i]:Hide() end
    f:SetSize(w, y + 10)
    ns.UI.Skin(f)
    f:ClearAllPoints()
    if ns.db.panel.position == "bottom" then f:SetPoint("BOTTOM", cell, "TOP", 0, 6)
    else f:SetPoint("TOP", cell, "BOTTOM", 0, -6) end
    f:Show()
end

-- a click on the element: the list closes (until something new comes up) or opens
function W:Toggle()
    local f = self.drop
    if f and f:IsShown() then self.pinned, self.dismissed = false, true
    else self.pinned, self.dismissed = true, false end
    self:UpdateDrop()
end

-- examples while moving
local function samples()
    local _, class = UnitClass("player")
    local group = CLASS[class] and CLASS[class][1]
    local id = group and group[1] or 1459
    return {
        { icon(id), L.WARN_MISSING:format(name(id) or "?"), "buffs", "s1" },
        { icon(WELL_FED) or FOOD_ICON, L.WARN_FOOD, "cons", "s2" },
    }
end

-- The preview in the options: the examples in the look set there (font, colour, outline, background, icon shape,
-- alignment, row gap), on a dark piece of "screen"; the animation plays again every few seconds.
W.PREVIEW_H = 130
function W.MakePreview(parent)
    local p = CreateFrame("Frame", nil, parent)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetAllPoints()
    p.bg:SetColorTexture(0, 0, 0, 0.35)
    p.stage = CreateFrame("Frame", nil, p)
    p.stage:SetSize(ROW_W, ICON + 4)
    p.stage.rows = {}
    p:SetScript("OnUpdate", function(self, elapsed)
        self.t = (self.t or 0) + elapsed
        if self.t < 4 then return end
        self.t = 0
        for _, r in ipairs(self.stage.rows) do if r:IsShown() then playAnim(r) end end
    end)
    return p
end
function W.FillPreview(p, width)
    local list = samples()
    local gap = db().rowGap or 8
    local h = #list * (ICON + gap) - gap
    p.stage:ClearAllPoints()
    p.stage:SetPoint("TOP", p, "TOP", 0, -math.max(8, (W.PREVIEW_H - h) / 2))
    p.stage:SetSize(math.min(ROW_W, width - 16), h)
    for i, w in ipairs(list) do
        local r = placeRow(p.stage, i, w)
        r:SetWidth(math.min(ROW_W, width - 16))
        if not r.previewed then r.previewed = true; playAnim(r) end
    end
    for i = #list + 1, #p.stage.rows do p.stage.rows[i]:Hide() end
end

function W:SetMoving(on)
    if on and InCombatLockdown() then return end
    self.moving = on and true or false
    for _, f in pairs(frames()) do
        f:EnableMouse(self.moving)
        f.box:SetShown(self.moving)
        f.label:SetShown(self.moving)
        f.label:SetText((f.group == "buffs" and L.WARN_GROUP_BUFFS or L.WARN_GROUP_CONS) .. "\n|cffffffff" .. L.WARN_MOVE_HINT .. "|r")
    end
    if self.moving then self:Show(samples()) else self:Update() end
end

function W:ResetPosition()
    db().pos = nil
    db().link = nil
    frames()
    db().link = { follower = "cons", leader = "buffs", side = "BOTTOM" }
    placeAll()
end

-- preview of the chosen animation on the shown warnings (options)
function W:PreviewAnim()
    for _, f in pairs(frames()) do
        for _, r in ipairs(f.rows) do if r:IsShown() then playAnim(r) end end
    end
end

function W:ApplyLook()
    if not self.frames.buffs then return end
    placeAll()
    if self.moving or self.previewing then self:Show(samples()) else self:Update() end
end

-- "Play" in the options: the examples for a few seconds, animated, outside move mode (in move mode: animate them)
W.PREVIEW_SECS = 6
function W:Preview()
    if self.moving then return self:PreviewAnim() end
    frames()
    local seen = self.seen
    self.previewing = (self.previewing or 0) + 1
    local mine = self.previewing
    for _, f in pairs(self.frames) do f.shown = {} end
    self:Show(samples())
    self.seen = seen   -- the examples must not count as known warnings
    C_Timer.After(W.PREVIEW_SECS, function()
        if self.previewing ~= mine then return end
        self.previewing = nil
        for _, f in pairs(self.frames) do f.shown = {} end
        self:Update()
    end)
end

-- a game window that the warnings would cover: a UI panel (character, talents, professions, ...) or the map
local function windowOpen()
    if GetUIPanel then
        for _, side in ipairs({ "left", "center", "right", "doublewide", "fullscreen" }) do
            local ok, panel = pcall(GetUIPanel, side)
            if ok and panel then return true end
        end
    end
    for _, name in ipairs({ "WorldMapFrame", "PlayerSpellsFrame", "ProfessionsFrame", "ClassTalentFrame", "SpellBookFrame" }) do
        local f = _G[name]
        if type(f) == "table" and f.IsShown and f:IsShown() then return true end
    end
    return false
end

function W:Update()
    if self.moving or self.previewing then return end
    local d = db()
    local why = not d.enabled and "off" or (InCombatLockdown() and not d.combat) and "combat"
        or UnitIsDeadOrGhost("player") and "dead" or UnitOnTaxi("player") and "taxi"
        or (d.hideWithWindows and windowOpen()) and "window" or nil
    -- debug data: why the warnings are quiet or what they hold (mounted or not), to find what hides them
    local function note(list)
        local keys = {}
        for _, w in ipairs(list or {}) do keys[#keys + 1] = tostring(w[4] or w[2]) end
        local mounted = IsMounted and IsMounted()
        ns.Debug.Set("warnings", { at = date("%H:%M:%S"), quiet = why or "no", mounted = mounted and true or false,
            locked = self.locked and true or false, screen = W.ToScreen() and true or false,
            list = table.concat(keys, ","), panel = W.PanelCell() and true or false })
    end
    if why then note(); return self:Show({}) end
    local list = self:Check()
    note(list)
    -- hidden in rested areas: all but the sleeping bag (unless that is switched off there too)
    if d.hideResting and IsResting and IsResting() then
        local keep = {}
        for _, w in ipairs(list) do
            if d.bagResting ~= false and tostring(w[4] or ""):find("^bag") then keep[#keep + 1] = w end
        end
        list = keep
    end
    self:Show(list)
end

ns.OnLogin(function()
    -- the one sound switch of before: on became the raid warning for every kind
    local d = db()
    for _, cat in ipairs(W.SOUND_CATS) do
        if d["sound" .. cat] == nil then d["sound" .. cat] = d.sound and "raid" or "none" end
    end
    -- the test values of the development copy (up to 3 hours) back into the range
    if (d.bagWarnAt or 15) > 30 then d.bagWarnAt = 30 end
    d.bagSteady = nil
    C_Timer.NewTicker(2, function() ns.Debug.Call("Warnings", W.Update, W) end)
    local function afterLoading()
        W.readyAt = GetTime() + 3
        C_Timer.After(3.2, function() ns.Debug.Call("Warnings", W.Update, W) end)
    end
    afterLoading()
    ns.On("PLAYER_ENTERING_WORLD", afterLoading)
    ns.On("LOADING_SCREEN_DISABLED", afterLoading)
    -- windows opening or closing: right away, not with the next tick
    local function soon() C_Timer.After(0, function() ns.Debug.Call("Warnings", W.Update, W) end) end
    if ShowUIPanel then hooksecurefunc("ShowUIPanel", soon) end
    if HideUIPanel then hooksecurefunc("HideUIPanel", soon) end
    if WorldMapFrame and WorldMapFrame.HookScript then
        WorldMapFrame:HookScript("OnShow", soon)
        WorldMapFrame:HookScript("OnHide", soon)
    end
    ns.On("PLAYER_REGEN_DISABLED", function()
        if W.moving then W:SetMoving(false) end
        ns.Debug.Call("Warnings", W.Update, W)
    end)
    ns.On("PLAYER_REGEN_ENABLED", function() W:Unlock(); ns.Debug.Call("Warnings", W.Update, W) end)
    ns.On("PLAYER_UPDATE_RESTING", function() ns.Debug.Call("Warnings", W.Update, W) end)
    ns.On("BAG_UPDATE_DELAYED", function() ns.Debug.Call("Warnings", W.Update, W) end)
    ns.On("UNIT_AURA", function(_, unit, info)
        if unit ~= "player" then return end
        if W.locked then
            if not W:AuraChanged(info) then return end
        end
        ns.Debug.Call("Warnings", W.Update, W)
    end)
    ns.On("UNIT_COMBAT", function(_, unit, action, flag, amount, school)
        if unit == "player" and W.locked and W:Hit(action, flag, amount, school) then ns.Debug.Call("Warnings", W.Update, W) end
    end)
    ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
        if unit ~= "player" then return end
        -- the sleeping bag rolled out: the next long buff is its own (learned, see BagBuff)
        local bagSpell = GetItemSpell and select(2, GetItemSpell(SLEEPING_BAG))
        if safe(spellID) and bagSpell and spellID == bagSpell then W.bagUsedAt = GetTime() end
        if W:Cast(spellID) then ns.Debug.Call("Warnings", W.Update, W) end
    end)
end)
