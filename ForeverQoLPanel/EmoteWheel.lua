local _, ns = ...

-- Quick emotes: a wheel of emotes on a key, in the look of the game's ping wheel (its own art from the client:
-- background, frame, the selected wedge, the pointer, the cancel mark in the middle).
--  * hold the key, point at an emote, let go: it is done; a short tap leaves the wheel open for a click
--  * the middle (or Esc, or the right mouse button) cancels
--  * 2 to 8 emotes, each picked from the list below
local E = { slots = {} }
ns.EmoteWheel = E

local function db() return ns.db.emotes end

E.BINDING = "FOREVERQOLPANEL_EMOTES"
E.MIN, E.MAX = 2, 8

local I = "Interface\\Icons\\"
-- token: what the game knows the emote as (not always its slash command: /lol is LAUGH); atlas: an icon of the
-- client's ping wheel, else icon
E.LIST = {
    { token = "HELLO", icon = I .. "Spell_Holy_Renew" },
    { token = "THANK", icon = I .. "Spell_Holy_SealOfSacrifice" },
    { token = "LAUGH", icon = I .. "Spell_Shadow_Charm" },
    { token = "SIT", icon = I .. "Spell_Nature_Sleep" },
    { token = "BYE", icon = I .. "Ability_Vanish" },
    { token = "WAVE", icon = I .. "Ability_Warrior_RallyingCry" },
    { token = "CHEER", icon = I .. "Spell_Holy_PowerWordShield" },
    { token = "APPLAUD", icon = I .. "Spell_Holy_HolyBolt" },
    { token = "CONGRATULATE", icon = I .. "INV_Misc_Gift_02" },
    { token = "DANCE", icon = I .. "Spell_Shadow_DeathPact" },
    { token = "BOW", icon = I .. "Spell_Holy_DivineIntervention" },
    { token = "SALUTE", icon = I .. "INV_Sword_27" },
    { token = "NOD", icon = "Interface\\RaidFrame\\ReadyCheck-Ready", raw = true },
    { token = "NO", icon = "Interface\\RaidFrame\\ReadyCheck-NotReady", raw = true },
    { token = "CRY", icon = I .. "Spell_Frost_FrostBolt02" },
    { token = "ROAR", icon = I .. "Ability_Druid_DemoralizingRoar" },
    { token = "FLEX", icon = I .. "Ability_Warrior_StrengthOfArms" },
    { token = "KISS", icon = I .. "INV_Misc_Bandana_03" },
    { token = "CHICKEN", icon = I .. "Spell_Magic_PolymorphChicken" },
    { token = "INCOMING", atlas = "Ping_Wheel_Icon_Warning", icon = I .. "Ability_Warrior_Revenge" },
    { token = "CHARGE", atlas = "Ping_Wheel_Icon_Attack", icon = I .. "Ability_Warrior_Charge" },
    { token = "FOLLOW", atlas = "Ping_Wheel_Icon_OnMyWay", icon = I .. "Ability_Hunter_Pathfinding" },
    { token = "HELPME", atlas = "Ping_Wheel_Icon_Assist", icon = I .. "Spell_Holy_SealOfProtection" },
    { token = "HEALME", icon = I .. "Spell_Holy_FlashHeal" },
    { token = "OOM", icon = I .. "Spell_Shadow_ManaBurn" },
    { token = "WAIT", icon = I .. "Spell_Holy_BorrowedTime" },
    { token = "FLEE", icon = I .. "Ability_Rogue_Sprint" },
}
E.BY = {}
for _, e in ipairs(E.LIST) do E.BY[e.token] = e end

function E.Name(token) return ns.L["EM_" .. tostring(token)] or tostring(token) end

-- the emotes for the options' lists
function E.Choices()
    local t = {}
    for _, e in ipairs(E.LIST) do t[#t + 1] = { e.token, E.Name(e.token) } end
    return t
end

function E.Count()
    return math.max(E.MIN, math.min(E.MAX, tonumber(db().count) or 5))
end

function E.Perform(token)
    if C_ChatInfo and C_ChatInfo.PerformEmote then return pcall(C_ChatInfo.PerformEmote, token) end
    if DoEmote then return pcall(DoEmote, token) end
end

-- Wheel ------------------------------------------------------------------------------------------------------
-- The game's ping wheel measures: 378 across, icons on a ring of 80 (100 from five emotes on), the selected wedge
-- 20 further out, a dead zone of 22 in the middle.
local SIZE, RING, RING_WIDE, WEDGE_OUT, DEAD = 378, 80, 100, 20, 22
local ICON = 40
local MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8x8"
local ATLAS = {
    bg = "Radial_Wheel_BG", frame = "Radial_Wheel_Frame_Count_4", wedge = "Radial_Wheel_Select_Wedge_Count_4",
    pointer = "Radial_Wheel_Select_Pointer", closeSel = "Radial_Wheel_Select_Close", close = "Radial_Wheel_Icon_Close",
}

local function hasAtlas(name)
    return name and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function atlas(tex, name, w, h, fallback)
    if hasAtlas(name) and pcall(tex.SetAtlas, tex, name, false) then
        tex:SetSize(w, h)
        return true
    end
    if fallback then fallback(tex) end
    return false
end

local function masked(tex, parent)
    local m = parent:CreateMaskTexture()
    m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetAllPoints(tex)
    tex:AddMaskTexture(m)
    return m
end

-- one wheel (the real one, the options' preview): background, frame, dividers, wedge, pointer, cancel mark, slots
function E.BuildWheel(parent)
    local w = CreateFrame("Frame", nil, parent)
    w:SetSize(SIZE, SIZE)
    w.bg = w:CreateTexture(nil, "BACKGROUND")
    w.bg:SetPoint("CENTER")
    w.hasBg = atlas(w.bg, ATLAS.bg, SIZE, SIZE, function(t)
        t:SetTexture(WHITE); t:SetVertexColor(0, 0, 0, 0.55); t:SetSize(SIZE * 0.8, SIZE * 0.8); masked(t, w)
    end)
    -- the frame with its dividers exists for four emotes only; for other counts thin lines of our own
    w.frame = w:CreateTexture(nil, "OVERLAY", nil, 1)
    w.frame:SetPoint("CENTER")
    w.hasFrame = atlas(w.frame, ATLAS.frame, SIZE, SIZE)
    w.lines = {}
    for n = 1, E.MAX do
        local l = w:CreateLine(nil, "BORDER")
        l:SetThickness(1.5)
        l:SetColorTexture(0.55, 0.5, 0.42, 0.45)
        w.lines[n] = l
    end
    w.wedge = w:CreateTexture(nil, "ARTWORK")
    w.hasWedge = atlas(w.wedge, ATLAS.wedge, 172, 288, function(t) t:SetColorTexture(1, 0.82, 0.3, 0.12) end)
    w.wedge:Hide()
    w.pointer = w:CreateTexture(nil, "OVERLAY", nil, 2)
    w.pointer:SetPoint("CENTER")
    atlas(w.pointer, ATLAS.pointer, 84, 84, function(t) t:SetTexture(nil) end)
    w.pointer:Hide()
    w.closeSel = w:CreateTexture(nil, "ARTWORK", nil, 1)
    w.closeSel:SetPoint("CENTER")
    atlas(w.closeSel, ATLAS.closeSel, 48, 48, function(t) t:SetColorTexture(1, 0.3, 0.2, 0.4); t:SetSize(34, 34); masked(t, w) end)
    w.close = w:CreateTexture(nil, "OVERLAY", nil, 3)
    w.close:SetPoint("CENTER")
    atlas(w.close, ATLAS.close, 24, 24, function(t) t:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up"); t:SetSize(22, 22) end)
    w.slots = {}
    for n = 1, E.MAX do
        local s = CreateFrame("Frame", nil, w)
        s:SetSize(10, 10)
        s:SetFrameLevel(w:GetFrameLevel() + 2)
        s.holder = CreateFrame("Frame", nil, s)
        s.holder:SetSize(ICON, ICON)
        s.ring = s.holder:CreateTexture(nil, "ARTWORK")
        s.ring:SetTexture(WHITE)
        s.ring:SetVertexColor(0.08, 0.07, 0.05, 0.95)
        s.ring:SetPoint("CENTER")
        s.ring:SetSize(ICON + 4, ICON + 4)
        masked(s.ring, s.holder)
        s.icon = s.holder:CreateTexture(nil, "ARTWORK", nil, 1)
        s.icon:SetPoint("CENTER")
        s.mask = s.holder:CreateMaskTexture()
        s.mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        s.mask:SetAllPoints(s.icon)
        s.label = s.holder:CreateFontString(nil, "OVERLAY", rawget(_G, "Game18Font") and "Game18Font" or "GameFontHighlightLarge")
        s.label:SetTextColor(1, 1, 1)
        s.label:SetShadowOffset(1, -1)
        s.sel = 0
        w.slots[n] = s
    end
    return w
end

function E:Frame()
    if self.catcher then return self.catcher end
    -- a see-through layer over the whole screen: takes the clicks while the wheel is open; Esc closes it
    local c = CreateFrame("Frame", "ForeverQoLPanelEmoteWheel", UIParent)
    c:SetAllPoints(UIParent)
    c:SetFrameStrata("FULLSCREEN_DIALOG")
    c:EnableMouse(true)
    c:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverQoLPanelEmoteWheel") end
    c.wheel = E.BuildWheel(c)
    c.wheel:SetClampedToScreen(true)
    self.slots = c.wheel.slots
    c:SetScript("OnUpdate", function(_, elapsed) E:Tick(elapsed) end)
    c:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then E:Close() else E:Commit() end
    end)
    -- a mouse button as the key: while the wheel is open its release lands here, not at the key binding
    c:SetScript("OnMouseUp", function(_, button)
        if E.byKey and E.KeyButtons()[button] then E:Key("up") end
    end)
    c:SetScript("OnHide", function() E.hovered, E.byKey = 0, false end)
    self.catcher = c
    return c
end

local function angleOf(n, count) return math.rad(90 - (n - 1) * 360 / count) end   -- clockwise from the top

-- a wheel laid out with the emotes set: count, ring, icons, names, dividers
function E.LayoutWheel(w, scale)
    local count = E.Count()
    local d = db()
    w.count = count
    w.ring = count <= 4 and RING or RING_WIDE
    local k = w.ring / RING
    w:SetScale(scale or 1)
    local bs = SIZE * k * (w.hasBg and 1 or 0.8)
    w.bg:SetSize(bs, bs)
    local useFrame = w.hasFrame and count == 4
    w.frame:SetShown(useFrame)
    -- the wedge is made for a quarter (a fan of 90 degrees from its tip): for other counts its height is set so
    -- that the fan opens by exactly one sector (tan of the half angle), else it reaches over the dividers
    local fan = math.min(2, math.tan(math.pi / count) / math.tan(math.pi / 4))
    w.wedge:SetSize(172 * k, 288 * k * fan)
    local step = 2 * math.pi / count
    local iconScale = count <= 4 and 1 or 0.85
    for n = 1, E.MAX do
        local s, l = w.slots[n], w.lines[n]
        if n > count then
            s:Hide(); l:Hide()
        else
            local token = (d.slots or {})[n]
            local e = E.BY[token] or E.LIST[n]
            s.token = e.token
            s.angle = angleOf(n, count)
            local ca, sa = math.cos(s.angle), math.sin(s.angle)
            s:ClearAllPoints()
            s:SetPoint("CENTER", w, "CENTER", ca * w.ring, sa * w.ring)
            -- the ping wheel's own icons as they are; spell icons round in a dark ring
            local size = ICON * iconScale
            if e.atlas and hasAtlas(e.atlas) and pcall(s.icon.SetAtlas, s.icon, e.atlas, false) then
                s.icon:RemoveMaskTexture(s.mask)
                s.icon:SetSize(size + 8, size + 8)
                s.ring:Hide()
            else
                s.icon:SetTexture(e.icon)
                s.icon:SetTexCoord(0, 1, 0, 1)
                s.icon:SetSize(size, size)
                if e.raw then s.icon:RemoveMaskTexture(s.mask); s.ring:Hide()
                else s.icon:AddMaskTexture(s.mask); s.ring:SetSize(size + 4, size + 4); s.ring:Show() end
            end
            s.holder:SetSize(size, size)
            -- the name outside the icon: beside it left and right, above or below it at the top and bottom
            s.label:SetText(E.Name(e.token))
            s.label:ClearAllPoints()
            if ca > 0.3 then s.label:SetPoint("LEFT", s.holder, "RIGHT", 10, 0)
            elseif ca < -0.3 then s.label:SetPoint("RIGHT", s.holder, "LEFT", -10, 0)
            elseif sa > 0 then s.label:SetPoint("BOTTOM", s.holder, "TOP", 0, 10)
            else s.label:SetPoint("TOP", s.holder, "BOTTOM", 0, -10) end
            s.sel = 0
            s:Show()
            if useFrame then
                l:Hide()
            else
                local b = s.angle - step / 2
                l:SetStartPoint("CENTER", w, math.cos(b) * 30 * k, math.sin(b) * 30 * k)
                l:SetEndPoint("CENTER", w, math.cos(b) * 175 * k, math.sin(b) * 175 * k)
                l:Show()
            end
        end
    end
end

function E:Layout()
    local w = self:Frame().wheel
    E.LayoutWheel(w, db().scale)
    self.count, self.ring = w.count, w.ring
end

-- the cursor's direction from the middle (nil inside the dead zone) and the emote it points at (0: cancel)
function E:Pointed()
    local w = self.catcher and self.catcher.wheel
    if not w then return nil, 0 end
    local cx, cy = w:GetCenter()
    if not cx then return nil, 0 end
    local sc = w:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    local dx, dy = mx / sc - cx, my / sc - cy
    if dx * dx + dy * dy <= DEAD * DEAD then return nil, 0 end
    local a = math.atan2(dy, dx)
    local step = 360 / self.count
    local rel = (90 - math.deg(a)) % 360
    return a, math.floor((rel + step / 2) / step) % self.count + 1
end

-- the wedge behind emote n (0: the cancel mark lit)
function E.Highlight(w, n)
    w.closeSel:SetShown(n == 0)
    local s = n > 0 and w.slots[n]
    if s then
        local dist = w.ring + WEDGE_OUT * w.ring / RING
        w.wedge:ClearAllPoints()
        w.wedge:SetPoint("CENTER", w, "CENTER", math.cos(s.angle) * dist, math.sin(s.angle) * dist)
        if w.wedge.SetRotation then w.wedge:SetRotation(s.angle) end
        w.wedge:Show()
    else
        w.wedge:Hide()
    end
end

function E:Hover(n)
    if n == self.hovered then return end
    self.hovered = n
    E.Highlight(self.catcher.wheel, n)
end

-- a frame of the wheel's motion: the pointer at angle a (nil: none), emote n grows a little, the icons slide out
-- after opening
function E.Animate(w, n, a, elapsed, openedAt)
    if a then
        if w.pointer.SetRotation then w.pointer:SetRotation(a) end
        w.pointer:Show()
    else
        w.pointer:Hide()
    end
    local t = math.min(1, (GetTime() - (openedAt or 0)) / 0.2)
    local ease = t < 0.5 and 4 * t * t * t or 1 - ((-2 * t + 2) ^ 3) / 2
    local f = math.min(1, (elapsed or 0) * 20)
    for i = 1, w.count or 0 do
        local s = w.slots[i]
        s.sel = s.sel + (((i == n) and 1 or 0) - s.sel) * f
        local slide = (1 - ease) * -20
        s.holder:ClearAllPoints()
        s.holder:SetPoint("CENTER", s, "CENTER", math.cos(s.angle) * slide, math.sin(s.angle) * slide)
        s.holder:SetAlpha(ease)
        s.holder:SetScale(0.9 + 0.1 * s.sel)
        local lit = 0.8 + 0.2 * s.sel
        s.label:SetTextColor(lit, lit, lit)
    end
end

function E:Tick(elapsed)
    local a, n = self:Pointed()
    self:Hover(n)
    E.Animate(self.catcher.wheel, n, a, elapsed, self.openedAt)
end

-- The options' preview: the wheel as set (count, emotes, size), its pointer going round from emote to emote.
E.PREVIEW_H = 330
function E.MakePreview(parent)
    local p = CreateFrame("Frame", nil, parent)
    p.wheel = E.BuildWheel(p)
    p.wheel:SetPoint("CENTER")
    p.at, p.n = 0, 1
    p:SetScript("OnUpdate", function(self, elapsed)
        local w = self.wheel
        if not w.count then return end
        self.at = self.at + (elapsed or 0)
        if self.at > 1.2 then self.at = 0; self.n = self.n % w.count + 1; E.Highlight(w, self.n) end
        E.Animate(w, self.n, w.slots[self.n] and w.slots[self.n].angle, elapsed, 0)
    end)
    return p
end

-- laid out for the space it has: the set size, made smaller where the wheel and its names would not fit
function E.FillPreview(p, width, height)
    local w = p.wheel
    local count = E.Count()
    local need = (count <= 4 and SIZE or SIZE * RING_WIDE / RING) + 80
    local fit = math.min(width / need, height / need)
    E.LayoutWheel(w, math.min(db().scale or 1, fit))
    p.n = math.min(p.n or 1, w.count)
    E.Highlight(w, p.n)
    E.Animate(w, p.n, w.slots[p.n].angle, 1, 0)
end

-- the mouse buttons the wheel's key is bound to (frame names: "MiddleButton", "Button4", ...)
local FRAME_BUTTON = { BUTTON1 = "LeftButton", BUTTON2 = "RightButton", BUTTON3 = "MiddleButton", BUTTON4 = "Button4", BUTTON5 = "Button5" }
function E.KeyButtons()
    local out = {}
    for _, key in ipairs({ GetBindingKey and GetBindingKey(E.BINDING) }) do
        local b = type(key) == "string" and FRAME_BUTTON[key:match("([^%-]+)$")]
        if b then out[b] = true end
    end
    return out
end

function E:IsOpen() return self.catcher and self.catcher:IsShown() or false end

function E:Open(byKey)
    if not db().enabled then return end
    self:Layout()
    local c = self.catcher
    local w = c.wheel
    w:ClearAllPoints()
    if db().atCursor then
        local mx, my = GetCursorPosition()
        local sc = w:GetEffectiveScale()
        w:SetPoint("CENTER", UIParent, "BOTTOMLEFT", mx / sc, my / sc)
    else
        w:SetPoint("CENTER", UIParent, "CENTER")
    end
    self.hovered = -1
    self:Hover(0)
    w.pointer:Hide()
    self.openedAt = GetTime()
    self.byKey = byKey and true or false
    c:Show()
    self:Tick(0)
end

function E:Close()
    if self.catcher then self.catcher:Hide() end
end

-- does the pointed emote (nothing in the middle) and closes
function E:Commit()
    local _, n = self:Pointed()
    local token = n > 0 and self.slots[n] and self.slots[n].token
    self:Close()
    if token and GetTime() - (self.last or 0) > 0.3 then
        self.last = GetTime()
        E.Perform(token)
    end
end

-- the key (Bindings.xml): down opens (or, open already, does the pointed emote); up does the pointed emote while
-- the key was held - a short tap with nothing pointed at leaves the wheel open for a click
function E:Key(state)
    if not (ns.db and db().enabled) then return end
    if state == "down" then
        if self:IsOpen() then self:Commit() else self:Open(true) end
    elseif state == "up" then
        if not (db().hold and self.byKey and self:IsOpen()) then return end
        local _, n = self:Pointed()
        if n == 0 and GetTime() - (self.openedAt or 0) < 0.25 then self.byKey = false return end
        self:Commit()
    end
end

function ForeverQoLPanel_EmoteWheel(state)
    ns.Debug.Call("EmoteWheel", E.Key, E, state)
end

-- the key, set from our options (saved with the character's key bindings)
function E.BindingText()
    local key = GetBindingKey and GetBindingKey(E.BINDING)
    return key and (GetBindingText and GetBindingText(key) or key) or ns.L.KEY_NONE
end

function E:ClearBinding()
    if InCombatLockdown() then return end
    for _, key in ipairs({ GetBindingKey and GetBindingKey(E.BINDING) }) do if key then SetBinding(key, nil) end end
    if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
end

function E:CaptureBinding(done)
    ns.Radar:CaptureKey(function(combo)
        E:ClearBinding()
        local ok = SetBinding(combo, E.BINDING)
        if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
        -- what the game made of it, for the debug data
        ns.Debug.Set("emoteBinding", { key = combo, set = tostring(ok), now = tostring(GetBindingKey and GetBindingKey(E.BINDING)),
            action = tostring(GetBindingAction and GetBindingAction(combo)), set_ = tostring(GetCurrentBindingSet and GetCurrentBindingSet()) })
        if not ok then print("|cffffd100" .. ns.title .. "|r: " .. ns.L.EM_KEY_FAIL:format(combo)) end
        if done then done() end
    end)
end

ns.OnLogin(function()
    -- the key binding's name in the game's key binding window
    _G["BINDING_NAME_" .. E.BINDING] = ns.L.EM_BIND
end)
