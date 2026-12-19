local _, ns = ...

-- Fishing: one key of your choice casts, and while the line is out the same key reels in the bobber (the game's own
-- interact key, aimed at the bobber). While you fish, the sound can turn up (effects louder, music and ambience
-- off) and the names of friendly NPCs go away, so the splash is heard and the bobber seen; the fish are looted at
-- once. A while after the last cast (or when a fight starts) everything is as it was.
--
-- The cast goes through a secure button of ours (a key may cast a spell only through one); reeling in is the
-- game's own interact binding, laid over the same key only while the line is out (override bindings, out of combat).
local F = {}
ns.Fishing = F

F.BUTTON = "ForeverQoLPanelFish"
F.BINDING = "CLICK " .. F.BUTTON .. ":LeftButton"
F.SPELL = 7620     -- Fishing (every rank carries its name)
F.IDLE = 20        -- seconds after the last cast without a new one: the fishing time is over (also: walking off)

local function db() return ns.db.fishing end
local function on(key)
    local d = db()
    return d and d.enabled and d[key] and true or false
end
local function L() return ns.L end

function F.SpellName()
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, F.SPELL)
        if ok and n then return n end
    end
    return GetSpellInfo and (GetSpellInfo(F.SPELL)) or nil
end

-- the line is out: the player channels Fishing
function F.IsFishing()
    if not UnitChannelInfo then return false end
    local name, _, _, _, _, _, _, id = UnitChannelInfo("player")
    if not name then return false end
    return id == F.SPELL or name == F.SpellName()
end

-- The secure button: casts Fishing. It listens to the key's down or up as the game's action buttons do.
function F:Button()
    if self.button then return self.button end
    local b = CreateFrame("Button", F.BUTTON, UIParent, "SecureActionButtonTemplate")
    b:SetAttribute("type", "spell")
    b:Hide()
    self.button = b
    self:UpdateButton()
    return b
end
function F:UpdateButton()
    local b = self.button
    if not b or InCombatLockdown() then return end
    local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    b:RegisterForClicks(down and "AnyDown" or "AnyUp")
    local name = F.SpellName()
    if name then b:SetAttribute("spell", name) end
end

-- the key (saved with the character's key bindings, also in the game's key binding window)
function F.BindingText()
    local key = GetBindingKey and GetBindingKey(F.BINDING)
    return key and (GetBindingText and GetBindingText(key) or key) or L().KEY_NONE
end
function F:ClearBinding()
    if InCombatLockdown() then return end
    for _, key in ipairs({ GetBindingKey and GetBindingKey(F.BINDING) }) do if key then SetBinding(key, nil) end end
    if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
end
function F:CaptureBinding(done)
    ns.Radar:CaptureKey(function(combo)
        F:ClearBinding()
        SetBinding(combo, F.BINDING)
        if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
        if done then done() end
    end)
end

-- Reeling in: while the line is out, our key is the game's interact key (aimed at the bobber, see the soft target
-- settings below); when it is in, the key casts again.
function F:Reel(onLine)
    local b = self:Button()
    if InCombatLockdown() then return end
    ClearOverrideBindings(b)
    if not (onLine and db().enabled) then return end
    for _, key in ipairs({ GetBindingKey and GetBindingKey(F.BINDING) }) do
        if key then SetOverrideBinding(b, true, key, "INTERACTTARGET") end
    end
end

-- Settings of the game changed while fishing, each kept with its value before so it goes back exactly. Kept in the
-- saved variables as well: after a crash or a /reload while fishing they are put back at the next login.
F.SOUND = { "Sound_EnableAllSound", "Sound_EnableSFX", "Sound_SFXVolume", "Sound_MusicVolume", "Sound_AmbienceVolume",
    "Sound_EnableSoundWhenGameIsInBG" }
F.NAMES = { "UnitNameNPC", "UnitNameFriendlySpecialNPCName", "UnitNameInteractiveNPC", "nameplateShowFriendlyNPCs" }
F.AIM = { "SoftTargetInteract", "SoftTargetInteractArc", "SoftTargetInteractRange" }
-- protected in combat: put back only out of it
local PROTECTED = { nameplateShowFriendlyNPCs = true }

local function cvar(name)
    local ok, v = pcall(GetCVar, name)
    return ok and v or nil
end
local function setCVar(name, value)
    if cvar(name) == nil then return end   -- not in this client
    pcall(SetCVar, name, tostring(value))
end

function F:Change(name, value)
    local d = db()
    d.saved = d.saved or {}
    if cvar(name) == nil then return end
    if d.saved[name] == nil then d.saved[name] = cvar(name) end
    setCVar(name, value)
end

-- everything back as it was (what may not change in combat waits for its end)
function F:Restore(why)
    local d = db()
    if not d.saved then return end
    -- what went back and to which value, for the debug data
    local trail = {}
    for name, value in pairs(d.saved) do trail[name] = tostring(cvar(name)) .. " -> " .. tostring(value) end
    trail.why, trail.at = why or "?", date("%H:%M:%S")
    ns.Debug.Set("fishingRestore", trail)
    local left
    for name, value in pairs(d.saved) do
        if PROTECTED[name] and InCombatLockdown() then
            left = left or {}
            left[name] = value
        else
            setCVar(name, value)
        end
    end
    d.saved = left
end

-- the fishing time: starts with a cast, ends a while after the last one or when a fight starts
function F:Begin()
    self.lastCast = GetTime()
    if self.active then return end
    self.active = true
    if InCombatLockdown() then return end
    -- the bobber as the target of the interact key, also a little to the side and further away
    if GetBindingKey and GetBindingKey(F.BINDING) then
        self:Change("SoftTargetInteract", 3)
        self:Change("SoftTargetInteractArc", 2)
        self:Change("SoftTargetInteractRange", 30)
    end
    if on("loud") then
        self:Change("Sound_EnableAllSound", 1)
        self:Change("Sound_EnableSFX", 1)
        self:Change("Sound_SFXVolume", math.max(0, math.min(1, (db().volume or 100) / 100)))
        self:Change("Sound_MusicVolume", 0)
        self:Change("Sound_AmbienceVolume", 0)
        self:Change("Sound_EnableSoundWhenGameIsInBG", 1)
    end
    if on("hideNames") then
        for _, name in ipairs(F.NAMES) do self:Change(name, 0) end
    end
    local was = {}
    for name, value in pairs(db().saved or {}) do was[name] = tostring(value) end
    was.began, was.key = date("%H:%M:%S"), tostring(GetBindingKey and GetBindingKey(F.BINDING))
    ns.Debug.Set("fishing", was)
end
function F:End(why)
    if not self.active then return end
    self.active = false
    self:Reel(false)
    self:Restore(why)
end

-- the catch: looted at once (unless the game loots it already, or our loot filter does)
function F:Loot()
    if not on("loot") or not (IsFishingLoot and IsFishingLoot()) then return end
    if ns.LootIgnore and ns.LootIgnore.Active and ns.LootIgnore.Active() then return end
    local auto = GetCVarBool and GetCVarBool("autoLootDefault")
    if auto ~= (IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE")) then return end
    for i = GetNumLootItems(), 1, -1 do LootSlot(i) end
end

function F:Apply()
    if not db().enabled then self:End() end
end

ns.On("UNIT_SPELLCAST_CHANNEL_START", function(_, unit)
    if unit ~= "player" or not db().enabled or not F.IsFishing() then return end
    F:Begin()
    F:Reel(true)
end)
ns.On("UNIT_SPELLCAST_CHANNEL_STOP", function(_, unit)
    if unit ~= "player" or not F.active then return end
    F.lastCast = GetTime()
    F:Reel(false)
end)
ns.On("LOOT_READY", function() ns.Debug.Call("Fishing", F.Loot, F) end)
ns.On("PLAYER_REGEN_DISABLED", function() F:End("combat") end)
-- walking off with the line in: done fishing
ns.On("PLAYER_STARTED_MOVING", function() if F.active and not F.IsFishing() then F:End("moved") end end)
ns.On("PLAYER_REGEN_ENABLED", function()
    F:UpdateButton()
    if not F.active then F:Restore("after combat") end   -- what waited for the end of the fight
end)
ns.On("CVAR_UPDATE", function() F:UpdateButton() end)
ns.On("SPELLS_CHANGED", function() F:UpdateButton() end)
ns.On("PLAYER_LOGOUT", function() F:End("logout") end)

ns.OnLogin(function()
    _G["BINDING_NAME_" .. F.BINDING] = L().FISH_KEY
    F:Button()
    -- left over from a session that ended without us (a crash): back as it was
    F:Restore("login")
    -- the fishing time ends a while after the last cast
    local t = CreateFrame("Frame")
    local acc = 0
    t:SetScript("OnUpdate", function(_, el)
        acc = acc + el
        if acc < 1 then return end
        acc = 0
        if F.active and not F.IsFishing() and GetTime() - (F.lastCast or 0) > F.IDLE then F:End("idle") end
    end)
end)
