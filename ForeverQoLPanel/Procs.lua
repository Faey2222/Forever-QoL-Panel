local _, ns = ...

-- Proc alerts: big glowing pictures around your character the moment a proc worth reacting to is up (Clearcasting,
-- Shadow Trance, Fingers of Frost, ...), and for abilities that light up after a dodge or parry (Overpower, Revenge,
-- Riposte, ...). The pictures are the game's own proc art (by file number, textures\spellactivationoverlays), none
-- shipped with the addon. The shaman's Maelstrom Weapon builds up with every stack, a stage of its art each.
--
-- In combat Forever hides your buffs from addons. The game itself can still show and hide frames for an aura: an
-- aura container (CustomAuraContainerTemplate) has a slot per proc that the game fills while the buff is on you; our
-- pictures are made inside that slot (only possible out of combat), so the game shows them in a fight as well, and
-- a stack bar in the slot (SetApplicationBar) lights the Maelstrom stages without the addon ever reading the
-- number. Out of combat the addon reads the buffs itself: then also the countdown and the sound. A client without
-- the container gets the addon's own pictures (out of combat only).
-- Settings: ns.db.procs. Debug: "procs", "procArt".
local P = {}
ns.Procs = P

local function db() return ns.db.procs end
local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end

-- The art ------------------------------------------------------------------------------------------------------
-- A file of the game's proc art (or a file number). Its shape (tall for the sides, wide for top and bottom) is read
-- from the picture itself once it is loaded (a texture with a single anchor takes the file's own size); a file the
-- client does not have stays 0 x 0 and is replaced by the spell's icon.
P.MAELSTROM_STAGES = { 1028136, 1028137, 1028138, 1028139, 450927 }   -- maelstrom_weapon_1..4, then the full one

-- Procs per class. buff: the buff's spell ids (the first named in the list); react: an ability that lights up when
-- usable (Overpower after a dodge, ...); art: the picture; stacks: art per stack (Maelstrom Weapon); off: not on
-- until switched on. The names come from the game (any language).
-- The art: the game's own proc pictures by file number (textures\\spellactivationoverlays\\<name>.blp in the client; the
-- name in the comment). place: where it shows by default (a tall picture: "sides", "left", "right"; a wide one: "top",
-- "bottom").
P.CLASS = {
    WARRIOR = {
        { key = "overpower", react = 7384, art = 510822, window = 5 },                           -- berserk
        { key = "revenge", react = 6572, art = 449490, place = "right", window = 5 },             -- hot_streak
        { key = "enrage", buff = { 12880 }, art = 511104, off = true },                           -- blood_boil
    },
    PALADIN = {
        { key = "infusion", buff = { 437063 }, art = 459313 },                                    -- daybreak
    },
    HUNTER = {
        { key = "quickshots", buff = { 6150 }, art = 1029140 },                                   -- thrill_of_the_hunt_3
        { key = "rapidkilling", buff = { 415407 }, art = 450926 },                                -- lock_and_load
        { key = "counterattack", react = 19306, art = 450928, window = 5 },                       -- master_marksman
        { key = "mongoose", react = 1495, art = 774420, place = "right", window = 5 },            -- tooth_and_claw
    },
    ROGUE = {
        { key = "riposte", react = 14251, art = 1030393, place = "left", window = 5 },            -- bandits_guile
        { key = "remorseless", buff = { 14143 }, art = 962497 },                                  -- raging_blow
    },
    PRIEST = {
        { key = "holypurpose", buff = { 1284536 }, art = 459314 },                                -- hand_of_light
    },
    SHAMAN = {
        { key = "maelstrom", buff = { 408505 }, stacks = P.MAELSTROM_STAGES, art = 450927, glow = { 403, 421 }, fullBy = 403 },
        { key = "clearcasting", buff = { 16246 }, art = 1057288 },                                -- echo_of_the_elements
        { key = "flurry", buff = { 16257 }, art = 623952, off = true },                           -- monk_tiger
    },
    MAGE = {
        { key = "clearcasting", buff = { 12536 }, art = 469752 },                                 -- serendipity
        { key = "barrage", buff = { 400589 }, art = 449486 },                                     -- arcane_missiles
        { key = "frost", buff = { 400670, 400669 }, art = 449489 },                               -- frozen_fingers
        { key = "heatingup", buff = { 400625 }, art = 457658, place = "bottom" },                 -- impact
        { key = "arcaneblast", buff = { 400573 }, art = 1027133, off = true },                    -- arcane_missiles_3
        { key = "wakeoffire", buff = { 1312934 }, art = 458741, place = "left" },                 -- molten_core
    },
    WARLOCK = {
        { key = "shadowtrance", buff = { 17941 }, art = 449492 },                                 -- nightfall
        { key = "decimation", buff = { 440873 }, art = 2851787 },                                 -- demonic_core
    },
    DRUID = {
        { key = "clearcasting", buff = { 16870 }, art = 469752 },                                 -- serendipity
        { key = "naturesgrace", buff = { 16886 }, art = 450929 },                                 -- natures_grace
        { key = "eclipse", buff = { 408255 }, art = 450914, place = "left" },                     -- eclipse_moon
    },
}

-- Revelation, the weapon enchant: any class that casts spells can have it (a buff id per strength)
for _, cls in ipairs({ "MAGE", "WARLOCK", "PRIEST", "DRUID", "SHAMAN", "PALADIN" }) do
    local list = P.CLASS[cls]
    list[#list + 1] = { key = "revelation", buff = { 1248808, 1323377, 1323392, 1323400, 1323410, 1323418, 1323419 },
        art = 450915, place = "right" }                                                          -- eclipse_sun
end

-- The numbers on the pictures (time left, stacks): font, size (grows with the pictures' size), outline, colour
P.FONTS = { friz = nil, arial = "Fonts\\ARIALN.TTF", morpheus = "Fonts\\MORPHEUS.TTF", skurri = "Fonts\\SKURRI.TTF" }
P.COLORS = { gold = { 1, 0.82, 0 }, white = { 1, 1, 1 }, orange = { 1, 0.55, 0.1 }, red = { 1, 0.25, 0.2 },
    green = { 0.3, 1, 0.3 }, blue = { 0.4, 0.75, 1 } }
function P.StyleText(fs)
    local d = db()
    local size = math.max(8, math.floor((d.textSize or 24) * (d.scale or 1) + 0.5))
    local outline = d.textOutline or "THICKOUTLINE"
    local file = P.FONTS[d.textFont or "friz"] or ns.FontFile()
    if not pcall(fs.SetFont, fs, file, size, outline == "none" and "" or outline) then
        pcall(fs.SetFont, fs, ns.FontFile(), size, outline == "none" and "" or outline)
    end
    local c = P.COLORS[d.textColor or "gold"] or P.COLORS.gold
    fs:SetTextColor(c[1], c[2], c[3], d.textAlpha or 0.9)
    if fs.SetShadowOffset then
        if outline == "none" then fs:SetShadowOffset(1.5, -1.5) else fs:SetShadowOffset(0, 0) end
    end
end

-- the class whose procs are shown: yours, or another one picked in the development tools (P.simClass)
local function class() return P.simClass or select(2, UnitClass("player")) end
P.Class = class
function P.List(cls) return P.CLASS[cls or class()] or {} end

local function file(art) return art end
-- the wide pictures (256 x 128, for above / below); all others are tall (128 x 256, for the sides)
P.WIDE = { [510822] = true, [450926] = true, [450928] = true, [463452] = true, [459314] = true, [450927] = true,
    [469752] = true, [449489] = true, [457658] = true, [2851787] = true, [1028136] = true, [1028137] = true,
    [1028138] = true, [1028139] = true }
function P.SpellOf(p) return p.react or (p.buff and p.buff[1]) end
function P.NameOf(p)
    local n = readable(ns.SpellName(P.SpellOf(p)))
    return n or p.key
end
function P.IconOf(p) return readable(ns.SpellIcon(P.SpellOf(p))) or "Interface\\Icons\\INV_Misc_QuestionMark" end

-- the pictures' own sizes, read once per file: [file] = { w, h } (0 x 0: the client lacks it)
P.size = {}
local probe
function P.Measure(list, done)
    probe = probe or CreateFrame("Frame", nil, UIParent)
    probe:SetSize(1, 1)
    probe:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -4000, 4000)
    local texs = {}
    for _, f in ipairs(list) do
        if not P.size[f] then
            local t = probe:CreateTexture(nil, "ARTWORK")
            t:SetPoint("CENTER")
            t:SetTexture(f)
            texs[#texs + 1] = { f, t }
        end
    end
    if #texs == 0 then if done then done() end return end
    -- the size is there after the next drawn frame
    C_Timer.After(0.2, function()
        local found = {}
        for _, e in ipairs(texs) do
            local w, h = e[2]:GetWidth() or 0, e[2]:GetHeight() or 0
            P.size[e[1]] = { w, h }
            found[#found + 1] = tostring(e[1]):gsub("^.*\\", "") .. "=" .. math.floor(w) .. "x" .. math.floor(h)
            e[2]:Hide()
        end
        ns.Debug.Set("procArt", found)
        if done then done() end
    end)
end
-- "side" (taller than wide), "top" (wider), nil (not loaded yet / missing)
function P.Shape(f)
    local s = P.size[f]
    if not s or s[1] <= 0 or s[2] <= 0 then
        if type(f) == "number" then return P.WIDE[f] and "top" or "side" end
        return nil
    end
    return s[2] > s[1] and "side" or "top"
end

-- Where a proc shows ---------------------------------------------------------------------------------------------
-- around a centre point (your character; moved by the settings x / y): a tall picture at the left, the right
-- (mirrored) or both sides; a wide one above or below. Distances as the game's own proc art.
P.PLACES_SIDE = { "sides", "left", "right" }
P.PLACES_TOP = { "top", "bottom" }
function P.PlaceOf(p)
    local f = file(p.stacks and p.stacks[#p.stacks] or p.art)
    local shape = P.Shape(f) or (p.stacks and "top") or "side"
    local want = db().place and db().place[p.key] or p.place
    local ok = shape == "side" and P.PLACES_SIDE or P.PLACES_TOP
    for _, v in ipairs(ok) do if v == want then return want, shape end end
    return ok[1], shape
end
-- the boxes of a place: { point offsets x, y, w, h, mirrored }
local function boxes(place, shape)
    local s = db().scale or 1
    local L, S = 256 * s, 128 * s   -- long and short side of the art
    if shape == "side" then
        local left = { -(S + S / 2), 0, S, L, false }
        local right = { S + S / 2, 0, S, L, true }
        if place == "left" then return { left } elseif place == "right" then return { right } end
        return { left, right }
    end
    if place == "bottom" then return { { 0, -(S + S / 2), L, S, false, true } } end
    return { { 0, S + S / 2, L, S, false } }
end

-- Frames -----------------------------------------------------------------------------------------------------------
-- root: the centre point; per proc a holder with up to two boxes (our frames: their size and place can change at
-- any time, the game's slot pictures hang on them)
function P:Root()
    if self.root then return self.root end
    local r = CreateFrame("Frame", "ForeverQoLPanelProcs", UIParent)
    r:SetSize(1, 1)
    r:SetFrameStrata("MEDIUM")
    r:EnableMouse(false)
    self.root = r
    self.holders = {}
    return r
end

local function pulse(tex, on)
    if not tex.ag then
        local ag = tex:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1); a:SetToAlpha(0.5); a:SetDuration(0.75)
        if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
        tex.ag = ag
    end
    if on then tex.ag:Play() else tex.ag:Stop() end
end

local function texCoords(t, mirror, flip)
    local l, r, top, b = 0, 1, 0, 1
    if mirror then l, r = 1, 0 end
    if flip then top, b = 1, 0 end
    t:SetTexCoord(l, r, top, b)
end

function P:Holder(p)
    local h = self.holders[p.key]
    if h then return h end
    h = CreateFrame("Frame", nil, self:Root())
    h:SetAllPoints(self.root)
    h.box, h.own, h.timer = {}, {}, {}
    for i = 1, 2 do
        local b = CreateFrame("Frame", nil, h)
        b:SetSize(1, 1)
        h.box[i] = b
        -- the addon's own picture (out of combat without the game's slot, tests, abilities that light up)
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetBlendMode("BLEND")   -- drawn over the scene, not added to it (added, bright ground turns white)
        t:Hide()
        h.own[i] = t
        -- the number on a frame of its own, above every picture (other procs' pictures overlap this box)
        local top = CreateFrame("Frame", nil, b)
        top:SetAllPoints(b)
        top:SetFrameLevel(b:GetFrameLevel() + 40)
        local fs = top:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        fs:SetPoint("CENTER")
        h.timer[i] = fs
    end
    h.p = p
    self.holders[p.key] = h
    return h
end

-- places the holder's boxes for its proc
function P:Layout(h)
    local p = h.p
    local place, shape = P.PlaceOf(p)
    local list = boxes(place, shape)
    h.place, h.shape = place, shape
    for i = 1, 2 do
        local b, d = h.box[i], list[i]
        b:ClearAllPoints()
        if d then
            b:SetPoint("CENTER", self.root, "CENTER", d[1], d[2])
            b:SetSize(d[3], d[4])
            b.mirror, b.flip = d[5], d[6]
            b:Show()
        else
            b:Hide()
        end
        h.timer[i]:SetShown(false)
    end
    h.count = #list
end

-- The preview in the options: a piece of screen around your character, scaled down; your procs that are switched
-- on take turns in their place, size, transparency, pulse and countdown as set.
P.PREVIEW_H = 230
function P.MakePreview(parent)
    local v = CreateFrame("Frame", nil, parent)
    v.bg = v:CreateTexture(nil, "BACKGROUND")
    v.bg:SetAllPoints()
    v.bg:SetColorTexture(0, 0, 0, 0.35)
    v.centre = CreateFrame("Frame", nil, v)
    v.centre:SetSize(1, 1)
    -- your character: the class crest in the middle
    v.me = v:CreateTexture(nil, "BORDER")
    v.me:SetSize(30, 30)
    v.me:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    v.me:SetAlpha(0.8)
    v.art = {}
    for i = 1, 2 do
        local t = v:CreateTexture(nil, "ARTWORK")
        t:SetBlendMode("BLEND")
        v.art[i] = t
    end
    v.timer = v:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    v.name = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    v.name:SetPoint("BOTTOM", 0, 6)
    v.none = v:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    v.none:SetPoint("CENTER")
    v:SetScript("OnUpdate", function(self, elapsed)
        self.t = (self.t or 0) + elapsed
        if self.t >= 3 then self.t = 0; self.n = (self.n or 0) + 1; P.FillPreview(self) end
        if self.list and #self.list > 0 then
            local left = math.max(0, 9 - self.t * 3)
            self.timer:SetText(db().countdown ~= false and (left >= 10 and ("%d"):format(left) or ("%.1f"):format(left)) or "")
            local a = db().alpha or 0.8
            if db().pulse ~= false then a = a * (0.75 + 0.25 * math.cos(self.t * math.pi * 4 / 3)) end
            for i = 1, 2 do self.art[i]:SetAlpha(a) end
        end
    end)
    return v
end
function P.FillPreview(v, width)
    width = width or v.width or 392
    v.width = width
    local h = P.PREVIEW_H
    local list = {}
    for _, p in ipairs(P.List()) do if P.Enabled(p) then list[#list + 1] = p end end
    v.list = list
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class()]
    if c then v.me:SetTexCoord(c[1], c[2], c[3], c[4]) end
    v.centre:ClearAllPoints()
    v.centre:SetPoint("CENTER", v, "CENTER", 0, 8)
    v.me:ClearAllPoints()
    v.me:SetPoint("CENTER", v.centre, "CENTER")
    v.none:SetShown(#list == 0)
    v.none:SetText(#list == 0 and ns.L.PROCS_NONE or "")
    for i = 1, 2 do v.art[i]:Hide() end
    v.timer:SetText("")
    v.name:SetText("")
    if #list == 0 then return end
    local p = list[((v.n or 0) % #list) + 1]
    local place, shape = P.PlaceOf(p)
    -- the whole layout scaled to the preview: the outer edge of the pictures fits its height
    local s = db().scale or 1
    local reach = (shape == "side") and (256 * s) or (128 * s * 2.5)
    local k = math.min(1, (h - 40) / math.max(1, reach))
    local f = p.stacks and p.stacks[#p.stacks] or file(p.art)
    for i, d in ipairs(boxes(place, shape)) do
        local t = v.art[i]
        t:ClearAllPoints()
        t:SetPoint("CENTER", v.centre, "CENTER", d[1] * k, d[2] * k)
        t:SetSize(d[3] * k, d[4] * k)
        t:SetTexture(f)
        texCoords(t, d[5], d[6])
        t:Show()
        if i == 1 then
            v.timer:ClearAllPoints()
            v.timer:SetPoint("CENTER", t, "CENTER")
        end
    end
    P.StyleText(v.timer)
    local fontFile, size, flags = v.timer:GetFont()
    if fontFile and size then pcall(v.timer.SetFont, v.timer, fontFile, math.max(8, size * k), flags) end
    v.name:SetText(P.NameOf(p))
end

-- the game's number formatter for the stack count (a plain whole number); nil where the client has none
function P.CountFormatter()
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum and Enum.NumericRuleFormatRounding) then return end
    local ok, f = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if not ok or not f then return end
    local down = Enum.NumericRuleFormatRounding.Down
    pcall(f.SetBreakpoints, f, { { threshold = 0, min = 0, step = 1, rounding = down, format = "%d",
        components = { { div = 1, step = 1, rounding = down } } } })
    return f
end

-- the action buttons that hold one of the spells (directly or as a macro's spell), read out of combat
P.BARS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
    "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
function P.GlowButtons(spells)
    local want = {}
    for _, id in ipairs(spells) do want[id] = true; local n = readable(ns.SpellName(id)); if n then want[n] = true end end
    local out = {}
    for _, bar in ipairs(P.BARS) do
        for i = 1, 12 do
            local b = rawget(_G, bar .. i)
            local slot = b and b.action
            if slot and GetActionInfo then
                local ok, kind, id = pcall(GetActionInfo, slot)
                local spell = ok and readable(kind) == "spell" and readable(id)
                if ok and readable(kind) == "macro" and GetMacroSpell then
                    local ok2, m = pcall(GetMacroSpell, id)
                    spell = ok2 and readable(m)
                end
                if spell and (want[spell] or want[readable(ns.SpellName(spell)) or 0]) then out[#out + 1] = b end
            end
        end
    end
    return out
end

-- The game's slots (in combat too) ---------------------------------------------------------------------------------
-- How the game's aura container is used (what it allows):
--   * a slot is made for a list of buff ids; the game shows the slot's button while one of them is on you, in a
--     fight too, and the addon never learns when. Built out of combat only; a slot cannot be removed (a rebuild makes
--     a new container and leaves the old one hidden).
--   * the button and what the game drives in it must not be touched later (no hooks, no own animations on them):
--     the picture sits on a frame of our own inside it, its pulse is an animation the game plays while it shows
--     (AddAuraShownAnimation).
--   * a stack count: one bar per button that the game fills (SetApplicationBar), a number it writes
--     (SetApplicationCount), the time left it writes (SetDurationText).
-- Every slot is built on its own: one the game refuses leaves the others working. Debug: "procs".
local function quiet(b)
    pcall(b.EnableMouse, b, false)
    pcall(b.SetMouseClickEnabled, b, false)
    pcall(b.EnableMouseMotion, b, false)
end

-- the number's own frame, above every picture of every slot (frame levels: other slots' pictures overlap this box)
local function textFrame(parent, box)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(box)
    f:SetFrameLevel(parent:GetFrameLevel() + 40)
    return f
end

-- the pulse, played by the game while the slot shows (on our own frame, never on the game's)
local function shownPulse(button, beat)
    if db().pulse == false or type(button.AddAuraShownAnimation) ~= "function" then return end
    local g = beat:CreateAnimationGroup()
    local ok = pcall(function()
        g:SetLooping("BOUNCE")
        local a = g:CreateAnimation("Alpha")
        a:SetFromAlpha(1); a:SetToAlpha(0.5); a:SetDuration(0.75)
        if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
    end)
    if ok then pcall(button.AddAuraShownAnimation, button, g) end
end

function P.Container()
    local load = (C_AddOns and C_AddOns.LoadAddOn) or rawget(_G, "LoadAddOn")
    if load then pcall(load, "Blizzard_AuraContainer") end
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, P:Root(), "CustomAuraContainerTemplate")
    if not ok or type(c) ~= "table" or type(c.AddAuraSlot) ~= "function" then return nil, ok and "no aura slots" or tostring(c) end
    pcall(c.SetUnit, c, "player")
    return c
end

-- a slot for the buff ids; returns its button (or nil, why)
function P.Slot(c, key, ids)
    local ok, b = pcall(c.AddAuraSlot, c, key, "HELPFUL", { candidateFilters = { includeSpellIDs = ids } })
    if ok and type(b) ~= "table" and c.GetAuraSlotFrame then ok, b = pcall(c.GetAuraSlotFrame, c, key) end
    if not ok or type(b) ~= "table" then return nil, tostring(b) end
    return b
end

function P:BuildNative()
    if self.native == false or InCombatLockdown() then self.nativeDirty = true return end
    self.nativeDirty = false
    self:Root()
    if self.container then
        self.container:Hide()
        self.container = nil
    end
    local info = { class = class(), built = 0, failed = {} }
    self.nativeInfo = info
    for _, h in pairs(self.holders) do h.native = false end
    if not db().enabled then ns.Debug.Set("procs", info) return self:Apply() end
    local c, why = P.Container()
    if not c then
        self.native = false
        info.native, info.err = false, why
        ns.Debug.Set("procs", info)
        return self:Apply()
    end
    self.container = c
    info.native = true
    local n = 0
    for _, h in pairs(self.holders) do h.native = false end
    local cur   -- the holder whose slots are being built
    -- one slot: make, place on our box, build inside (all protected; a failure is noted, the rest goes on)
    local function slot(key, ids, place, build)
        n = n + 1
        local b, err = P.Slot(c, "fqp" .. n .. key, ids)
        if not b then info.failed[#info.failed + 1] = key .. ": " .. tostring(err) return end
        local ok, e = pcall(function()
            quiet(b)
            b:ClearAllPoints()
            place(b)
            build(b)
        end)
        if ok then info.built = info.built + 1; if cur then cur.native = true end else info.failed[#info.failed + 1] = key .. ": " .. tostring(e) end
    end
    for _, p in ipairs(P.List()) do
        if p.buff and P.Enabled(p) then
            local h = self:Holder(p)
            self:Layout(h)
            cur = h
            local ids = {}
            for _, id in ipairs(p.buff) do ids[id] = true end
            local stages = p.stacks
            for i = 1, h.count do
                local box = h.box[i]
                local onBox = function(b) b:SetAllPoints(box) end
                if stages then
                    -- Exactly one stage of the art at a time (each stage is the whole picture for that many stacks:
                    -- shown on top of each other they add up and glare). One slot: the game fills an invisible bar
                    -- 0..max, one box width per stack, starting at the box's left edge, so the end of its fill moves one
                    -- box width per stack. Each stage sits in a window of box size hung on that end, k widths back:
                    -- the window lies over the box only at exactly k stacks, and it clips the stage's picture (fixed on
                    -- the box) to itself. The addon never reads the number. Below "show from N" stacks: nothing.
                    local from = math.max(1, math.min(#stages, db().mwFrom or 1))
                    local max = #stages
                    slot(p.key .. "_" .. i, ids, onBox, function(b)
                        local W = box:GetWidth()
                        local root = CreateFrame("Frame", nil, b)
                        root:SetAllPoints(box)
                        local bar = CreateFrame("StatusBar", nil, root)
                        bar:SetPoint("LEFT", box, "LEFT", 0, 0)
                        bar:SetSize(W * max, box:GetHeight())
                        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                        bar:SetStatusBarColor(0, 0, 0, 0)
                        bar:SetMinMaxValues(0, max)
                        bar:SetValue(0)
                        local fill = bar:GetStatusBarTexture()
                        fill:SetAlpha(0)
                        b:SetApplicationBar(bar, { minApplications = 0, maxApplications = max })
                        for k = from, max do
                            local win = CreateFrame("Frame", nil, root)
                            win:SetClipsChildren(true)
                            win:SetSize(W, box:GetHeight())
                            win:SetPoint("RIGHT", fill, "RIGHT", -W * (k - 1), 0)
                            -- the full picture pulses (the game plays it while the slot shows)
                            local holder = win
                            if k == max then
                                holder = CreateFrame("Frame", nil, win)
                                holder:SetAllPoints(box)
                                shownPulse(b, holder)
                            end
                            local t = holder:CreateTexture(nil, "ARTWORK")
                            t:SetAllPoints(box)
                            t:SetTexture(stages[k])
                            t:SetBlendMode("BLEND")   -- drawn over the scene, not added to it (added, bright ground turns white)
                            texCoords(t, box.mirror, box.flip)
                        end
                        -- the number in the middle of the first box, written by the game: the time left (default) or the
                        -- stacks
                        local what = P.MwText()
                        if i == 1 and what ~= "none" then
                            local fs = textFrame(root, box):CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
                            fs:SetPoint("CENTER", box, "CENTER", 0, 0)
                            P.StyleText(fs)
                            if what == "stacks" and b.SetApplicationCount then
                                local fmt = P.CountFormatter()
                                pcall(b.SetApplicationCount, b, fs, fmt and { formatter = fmt } or {})
                            elseif what == "time" and b.SetDurationText then
                                if not pcall(b.SetDurationText, b, fs, {}) then pcall(b.SetDurationText, b, fs) end
                            end
                        end
                    end)
                else
                    slot(p.key .. "_" .. i, ids, onBox, function(b)
                        local beat = CreateFrame("Frame", nil, b)
                        beat:SetAllPoints(box)
                        local t = beat:CreateTexture(nil, "ARTWORK")
                        t:SetAllPoints(beat)
                        t:SetTexture(file(p.art))
                        t:SetBlendMode("BLEND")   -- drawn over the scene, not added to it (added, bright ground turns white)
                        texCoords(t, box.mirror, box.flip)
                        shownPulse(b, beat)
                        -- the time left, written by the game (on the first box only)
                        if i == 1 and db().countdown ~= false and b.SetDurationText then
                            local fs = textFrame(beat, box):CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
                            fs:SetPoint("CENTER", box, "CENTER", 0, 0)
                            P.StyleText(fs)
                            if not pcall(b.SetDurationText, b, fs, {}) then pcall(b.SetDurationText, b, fs) end
                        end
                    end)
                end
            end
            cur = nil
            -- the full stack lights the action buttons of the spells it is for (Lightning Bolt, ...)
            if stages and p.glow and db().mwGlow ~= false then
                for gi, btn in ipairs(P.GlowButtons(p.glow)) do
                    slot(p.key .. "glow" .. gi, ids, function(b) b:SetPoint("CENTER", btn, "CENTER"); b:SetSize(1, 1) end, function(b)
                        pcall(b.SetFrameStrata, b, "HIGH")
                        local beat = CreateFrame("Frame", nil, b)
                        local w = (btn:GetWidth() or 36) * 1.9
                        beat:SetSize(w, w)
                        beat:SetPoint("CENTER", btn, "CENTER")
                        local bar = CreateFrame("StatusBar", nil, beat)
                        bar:SetAllPoints(beat)
                        bar:SetStatusBarTexture("Interface\\Buttons\\UI-ActionButton-Border")
                        bar:SetStatusBarColor(1, 0.85, 0.3, 1)
                        local t = bar:GetStatusBarTexture()
                        if t then t:SetBlendMode("ADD") end
                        local full = #stages
                        bar:SetMinMaxValues(full - 1, full)
                        bar:SetValue(full - 1)
                        b:SetApplicationBar(bar, { minApplications = full - 1, maxApplications = full })
                        shownPulse(b, beat)
                    end)
                end
            end
        end
    end
    info.slots = n
    ns.Debug.Set("procs", info)
    self:Apply()
end

-- Reading the buffs (out of combat, or when the client lets us) ----------------------------------------------------
-- returns the aura, or nil and whether one was there but hidden (Forever hides aura data in a fight at times)
function P.Aura(p)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    local hidden = false
    for _, id in ipairs(p.buff or {}) do
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and a then
            if not ns.Secret(a) then return a end
            hidden = true
        end
    end
    return nil, hidden
end

-- an ability that lights up: usable (and known) right now
function P.Usable(p)
    local id = p.react
    if IsPlayerSpell and not IsPlayerSpell(id) then return false end
    local f = (C_Spell and C_Spell.IsSpellUsable) or IsUsableSpell
    if not f then return false end
    local ok, usable = pcall(f, id)
    return ok and readable(usable) and true or false
end

function P.Enabled(p)
    local d = db()
    if d.on and d.on[p.key] ~= nil then return d.on[p.key] end
    return not p.off
end

-- A stacking proc is "full" (Maelstrom Weapon at 5): the stacks when they can be read; in combat (where they cannot)
-- by its spell: Lightning Bolt lit by the game, or instant and without cost. nil: cannot tell.
local function spellNow(id)
    local name = readable(ns.SpellName(id))
    return name or id   -- by name: the highest rank you know
end
function P.FullBySpell(id)
    local spell = spellNow(id)
    local seen = {}
    local isOv = (C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed) or rawget(_G, "IsSpellOverlayed")
    if isOv then
        local ok, ov = pcall(isOv, id)
        seen.overlay = ok and (ns.Secret(ov) and "secret" or tostring(ov)) or "error"
        if ok and readable(ov) == true then P.fullSeen = seen; return true end
    end
    -- full Maelstrom Weapon makes Lightning Bolt instant (its cost only drops, so the cost tells nothing)
    local result
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spell)
        if ok and type(info) == "table" and not ns.Secret(info) then
            local ct = info.castTime
            seen.castTime = ns.Secret(ct) and "secret" or tostring(ct)
            ct = readable(ct)
            if type(ct) == "number" then result = ct == 0 end
        else
            seen.info = ok and (ns.Secret(info) and "secret" or type(info)) or "error"
        end
    end
    seen.result = tostring(result)
    P.fullSeen = seen
    return result
end
function P.Full(p, h)
    if h.stack then return h.stack >= #p.stacks end
    if p.fullBy then return P.FullBySpell(p.fullBy) end
end

-- Sounds the game plays itself when a buff lands on you (C_UnitAuras.AddAuraSound), fights included: for every proc
-- that is a buff without stacks, while the chosen sound is a file of the addon. Registered out of combat (refused in
-- a fight). P.gameSound[key] = the game's ids; such procs get no sound of the addon's own.
P.gameSound = {}
function P:SyncSounds()
    local api, trig = C_UnitAuras, Enum and Enum.UnitAuraSoundTrigger
    if not (api and api.AddAuraSound and api.RemoveAuraSound and trig and trig.Added) then return end
    if InCombatLockdown() then self.soundsDirty = true return end
    self.soundsDirty = nil
    for _, ids in pairs(P.gameSound) do for _, id in ipairs(ids) do pcall(api.RemoveAuraSound, id) end end
    P.gameSound = {}
    local d = db()
    local snd = ns.Warnings and ns.Warnings.SOUNDS and ns.Warnings.SOUNDS[d.soundChoice or ""]
    if not (d.enabled and d.sound ~= false and snd and snd.file) then return end
    local fileName = ns.MEDIA .. "sounds\\" .. snd.file .. ".ogg"
    local n = 0
    for _, p in ipairs(P.List()) do
        if p.buff and not p.stacks and P.Enabled(p) then
            local ids = {}
            for _, spellID in ipairs(p.buff) do
                local ok, id = pcall(api.AddAuraSound, trig.Added, { unitToken = "player", spellID = spellID,
                    soundFileName = fileName, outputChannel = "Master" })
                if ok and readable(id) then ids[#ids + 1] = id end
            end
            if #ids > 0 then P.gameSound[p.key] = ids; n = n + 1 end
        end
    end
    if self.nativeInfo then self.nativeInfo.gameSounds = n end
end

-- a proc came up (the game's slot was shown, or the addon saw the buff / the ability): the sound
function P:Started(p)
    if not db().enabled or db().sound == false then return end
    if P.gameSound[p.key] then return end   -- the game plays this one itself (in and out of combat)
    local now = GetTime()
    self.lastSound = self.lastSound or {}
    if (self.lastSound[p.key] or 0) > now - 1.5 then return end
    self.lastSound[p.key] = now
    if ns.Warnings and ns.Warnings.PlaySound then ns.Warnings.PlaySound(db().soundChoice or "ding") end
end

-- shows / hides the addon's own picture of a proc (with the countdown when known)
-- the number on a stacking proc: "time" (the time left, default), "stacks" or "none"
function P.MwText()
    local v = db().mwText
    return (v == "stacks" or v == "none") and v or "time"
end

-- textOnly: the game draws the picture, the addon only adds the countdown
function P:Own(h, on, left, textOnly)
    for i = 1, 2 do
        local t, b = h.own[i], h.box[i]
        local show = on and i <= h.count
        if show then
            local p = h.p
            local f = p.stacks and p.stacks[math.max(1, math.min(#p.stacks, h.stack or #p.stacks))] or file(p.art)
            if P.Shape(file(p.art)) == nil and not p.stacks and P.size[file(p.art)] then
                f = P.IconOf(p)   -- the client lacks the art: the spell's icon
            end
            if t.file ~= f then t:SetTexture(f); t.file = f end
            texCoords(t, b.mirror, b.flip)
            if not t:IsShown() then
                -- back within half a second of going: a flicker (debug "procFlicker")
                if t.hidAt and GetTime() - t.hidAt < 0.5 then
                    P.flickers = (P.flickers or 0) + 1
                    ns.Debug.Set("procFlicker", { key = h.p.key, times = P.flickers, gap = math.floor((GetTime() - t.hidAt) * 1000),
                        combat = InCombatLockdown() and true or false, native = h.native and true or false, at = date("%H:%M:%S") })
                end
                t:Show()
                if db().pulse ~= false then pulse(t, true) end
            end
        elseif t:IsShown() then
            pulse(t, false)
            t:Hide()
            t.hidAt = GetTime()
        end
        local fs = h.timer[i]
        P.StyleText(fs)
        local txt
        if (show or (textOnly and i <= h.count)) and i == 1 then
            local what = h.p.stacks and P.MwText() or (db().countdown ~= false and "time" or "none")
            if what == "time" and left then txt = left >= 10 and ("%d"):format(left) or ("%.1f"):format(left)
            elseif what == "stacks" and h.stack then txt = tostring(h.stack) end
        end
        fs:SetText(txt or "")
        fs:SetShown(txt and true or false)
    end
end

-- Every tenth of a second: what the addon can read itself
function P:Tick()
    local d = db()
    if not d.enabled then return end
    local now = GetTime()
    for _, p in ipairs(P.List()) do
        local h = self.holders[p.key]
        if P.Enabled(p) then
            h = h or self:Holder(p)
            if not h.place then self:Layout(h) end
            local on, left = false, nil
            if self.testUntil and now < self.testUntil then
                on, left, h.stack = true, self.testUntil - now, p.stacks and (math.floor((self.testUntil - now) * 1.2) % #p.stacks) + 1 or nil
            elseif p.react then
                on = P.Usable(p)
                -- usable for a moment not (a global cooldown, a short read): the same window goes on, no new start
                if on then h.usableAt = now
                elseif h.since and now - (h.usableAt or 0) < 0.4 then on = true end
                -- a reaction has a short window: the picture goes after it even if the ability stays usable
                if on and not h.since then h.since = now; P:Started(p) elseif not on then h.since = nil end
                if on and now - h.since > (p.window or 5) then on = false end
                if on then left = math.max(0, (p.window or 5) - (now - h.since)) end
            else
                local a, hidden = P.Aura(p)
                -- the aura there but hidden for a moment: as it was (no flicker), the time left counted on
                if not a and hidden and h.wasOn then
                    a = h.lastAura
                    if a then a = { expirationTime = a.expirationTime, applications = h.stack } end
                end
                if a and a ~= h.lastAura then h.lastAura = { expirationTime = readable(a.expirationTime) } end
                if a then
                    local exp = readable(a.expirationTime)
                    if exp and exp > 0 then left = exp - now end
                    h.stack = readable(a.applications)
                    if not h.wasOn then h.wasOn = true; if not p.stacks then P:Started(p) end end
                else
                    h.wasOn, h.stack, h.lastAura = nil, nil, nil
                end
                -- the game's slot draws it, with its countdown (in and out of combat); the own picture only where the
                -- game has no slot for it
                on = a and not h.native and true or false
                -- a stacking proc sounds when it is full (in combat told by its spell)
                if p.stacks then
                    local full = P.Full(p, h)
                    if full == true and not h.full then P:Started(p) end
                    if full ~= h.full then
                        ns.Debug.Set("procFull", { full = tostring(full), stack = h.stack, combat = InCombatLockdown() and true or false,
                            seen = P.fullSeen, sound = db().soundChoice, at = math.floor(GetTime()) })
                    end
                    if full ~= nil then h.full = full end
                end
                -- a stacking proc below "show from N stacks"
                if on and p.stacks and (h.stack or 0) < (db().mwFrom or 1) then on = false end
            end
            if on ~= nil then self:Own(h, on, left) end
        elseif h then
            self:Own(h, false)
        end
    end
end

-- after a change to the settings
function P:Apply()
    local d = db()
    local r = self:Root()
    r:ClearAllPoints()
    r:SetPoint("CENTER", UIParent, "CENTER", d.x or 0, d.y or 0)
    r:SetAlpha(d.alpha or 0.85)
    r:SetShown(d.enabled and true or false)
    for _, h in pairs(self.holders) do self:Layout(h); self:Own(h, false) end
    -- the game's own proc pictures: hidden on request (only made see-through: no game code is run)
    local g = rawget(_G, "SpellActivationOverlayFrame")
    if g and g.SetAlpha then g:SetAlpha((d.enabled and d.hideGame) and 0 or 1) end
end

-- the settings changed in a way the game's slots must follow: built again (after the fight, if in one)
function P:Rebuild()
    self:Apply()
    local list = {}
    for _, p in ipairs(P.List()) do
        if p.stacks then for _, f in ipairs(p.stacks) do list[#list + 1] = f end end
        if p.art then list[#list + 1] = file(p.art) end
    end
    P.Measure(list, function() P:BuildNative() end)
    P:SyncSounds()
end

-- development tools: show the procs of another class (nil: your own again). The pictures of the old class go.
function P:Simulate(cls)
    if cls == select(2, UnitClass("player")) then cls = nil end
    if P.simClass == cls then return end
    for _, h in pairs(self.holders or {}) do self:Own(h, false); h:Hide() end
    self.holders = {}
    P.simClass = cls
    self:Rebuild()
end

-- shows every proc of your class for a few seconds (to see and place them)
function P:Test()
    self.testUntil = GetTime() + 8
    self:Apply()
end

ns.OnLogin(function()
    ns.Debug.Call("Procs:Init", function()
        -- the first test builds' default sound: once to the power-up sound
        local d = db()
        if (d.soundV or 0) < 2 then d.soundChoice = "fsProc" end
        d.soundV = 2
        P:Rebuild()
        local acc = 0
        local driver = CreateFrame("Frame")
        driver:SetScript("OnUpdate", function(_, e)
            acc = acc + e
            if acc < 0.1 then return end
            acc = 0
            ns.Debug.Call("Procs:Tick", P.Tick, P)
        end)
    end)
end)
-- the action bars changed: the glow follows the spells (rebuilt out of combat)
ns.On("ACTIONBAR_SLOT_CHANGED", function()
    if not (P.root and db().enabled and class() == "SHAMAN" and db().mwGlow ~= false) then return end
    if P.slotTimer then return end
    P.slotTimer = true
    C_Timer.After(1, function() P.slotTimer = nil; P:BuildNative() end)
end)
-- a change waiting for the end of the fight
ns.On("PLAYER_REGEN_ENABLED", function()
    if P.nativeDirty then ns.Debug.Call("Procs:Build", P.BuildNative, P) end
    if P.soundsDirty then ns.Debug.Call("Procs:Sounds", P.SyncSounds, P) end
end)
