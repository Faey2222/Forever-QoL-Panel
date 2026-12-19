local _, ns = ...

-- Threat on nameplates: your threat on each enemy as a percentage, in a small box made of the nameplate's own level
-- box art, so it reads as part of the plate. Its rim takes the game's threat colour (grey on the list, yellow
-- catching up, orange about to pull, red on you; reversed for tanks), the box fills as threat rises, and it pulses
-- from a threat you choose until the enemy is on you.
--
-- In combat Forever may hide threat values from addons. Nothing here compares or calculates with them: the game
-- writes the number (SetFormattedText), fills status bars from the threat state for the colours, and decides the
-- pulse (a status bar's range, an alpha from a boolean).
local T = { boxes = {}, tints = {} }
ns.ThreatPlates = T

local function db() return ns.db.nameplates end
local function secret(v) return ns.Secret(v) end

local BG = "ui-hud-nameplates-levelindicator"
local RIM = "ui-hud-nameplates-levelindicator-rectangle-selected"
local WHITE = "Interface\\Buttons\\WHITE8x8"

-- the game's threat colours by state (as GetThreatStatusColor), and the reverse for tanks
T.COLORS = { [0] = { 0.69, 0.69, 0.69 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
T.TANK = { [0] = { 1, 0, 0 }, { 1, 0.6, 0 }, { 1, 1, 0.47 }, { 0.2, 0.9, 0.2 } }

function T.IsTank()
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    return role == "TANK"
end

function T.Reversed()
    local mode = db().threatColors or "tank"
    return mode == "reversed" or (mode == "tank" and T.IsTank())
end

local function atlasOr(tex, name, r, g, b, a)
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) and pcall(tex.SetAtlas, tex, name, false)) then
        tex:SetColorTexture(r, g, b, a)
    end
end

-- a status bar over the range k-1..k: the game shows it full from state k on, empty below
local function step(parent, k, tex, level)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetAllPoints()
    b:SetMinMaxValues(k - 1, k)
    b:SetValue(0)
    b:SetFrameLevel(parent:GetFrameLevel() + level)
    if not pcall(b.SetStatusBarTexture, b, tex) then b:SetStatusBarTexture(WHITE) end
    return b
end

function T.MakeBox(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(34, 20)
    box:SetFrameLevel(parent:GetFrameLevel() + 14)
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    atlasOr(box.bg, BG, 0.05, 0.05, 0.05, 0.9)
    -- the fill meter: a faint bar inside the box, full at the pull point
    box.fill = CreateFrame("StatusBar", nil, box)
    box.fill:SetPoint("TOPLEFT", 3, -3)
    box.fill:SetPoint("BOTTOMRIGHT", -3, 3)
    box.fill:SetStatusBarTexture(WHITE)
    box.fill:SetStatusBarColor(1, 1, 1, 0.16)
    box.fill:SetMinMaxValues(0, 100)
    box.fill:SetFrameLevel(box:GetFrameLevel() + 1)
    -- the rim: the lowest state's colour, a step bar for each state above it
    box.rim = box:CreateTexture(nil, "BORDER")
    box.rim:SetPoint("TOPLEFT", -2, 2)
    box.rim:SetPoint("BOTTOMRIGHT", 2, -2)
    atlasOr(box.rim, RIM, 1, 1, 1, 0.8)
    box.steps = {}
    for k = 1, 3 do
        local b = step(box, k, RIM, 2 + k)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", box.rim, "TOPLEFT")
        b:SetPoint("BOTTOMRIGHT", box.rim, "BOTTOMRIGHT")
        box.steps[k] = b
    end
    -- the pulse: a glow over the box, its gate a status bar the game fills from the warning threshold on
    box.pulse = CreateFrame("Frame", nil, box)
    box.pulse:SetAllPoints()
    box.pulse:SetFrameLevel(box:GetFrameLevel() + 7)
    box.gate = CreateFrame("StatusBar", nil, box.pulse)
    box.gate:SetPoint("TOPLEFT", -4, 4)
    box.gate:SetPoint("BOTTOMRIGHT", 4, -4)
    if not pcall(box.gate.SetStatusBarTexture, box.gate, RIM) then box.gate:SetStatusBarTexture(WHITE) end
    box.gate:SetStatusBarColor(1, 0.25, 0.1, 1)
    -- the blinking is on the glow itself: the holder's alpha stays free for "not while it is on you"
    if box.gate.CreateAnimationGroup then
        local ag = box.gate:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.15)
        a:SetDuration(0.45)
        box.pulseAnim = ag
    end
    box.pulse:Hide()
    local top = CreateFrame("Frame", nil, box)
    top:SetAllPoints()
    top:SetFrameLevel(box:GetFrameLevel() + 9)
    box.text = top:CreateFontString(nil, "OVERLAY")
    if not (rawget(_G, "SystemFont_NamePlateLevel") and pcall(box.text.SetFontObject, box.text, "SystemFont_NamePlateLevel")) then
        box.text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    end
    box.text:SetPoint("CENTER", 0, 0)
    box.text:SetTextColor(1, 1, 1)
    box:Hide()
    return box
end

-- size from the level box (wider, for "100%"), at one of four spots: below / above / right of the level box,
-- left of the health bar
function T.Place(box, bar, level)
    local d = db()
    local s = d.threatScale or 1
    local lh = level and tonumber(level:GetHeight()) or nil
    if not lh or secret(lh) or lh < 8 then lh = 20 end
    box:SetSize((lh + 14) * s, lh * 0.85 * s)
    box:ClearAllPoints()
    local pos, x, y = d.threatPos or "below", d.threatX or 0, d.threatY or 0
    local ref = level or bar
    if pos == "left" then
        box:SetPoint("RIGHT", bar, "LEFT", -6 + x, y)
    elseif pos == "above" then
        box:SetPoint("BOTTOM", ref, "TOP", x, 5 + y)
    elseif pos == "right" then
        box:SetPoint("LEFT", ref, "RIGHT", 6 + x, y)
    else
        box:SetPoint("TOP", ref, "BOTTOM", x, -5 + y)
    end
end

-- shows a value (plain or hidden by the game) with its state; isTanking nil = the preview
function T.Show(box, value, status, isTanking)
    local d = db()
    local colors = T.Reversed() and T.TANK or T.COLORS
    if box.colors ~= colors then
        box.colors = colors
        box.rim:SetVertexColor(colors[0][1], colors[0][2], colors[0][3])
        for k, b in ipairs(box.steps) do b:SetStatusBarColor(colors[k][1], colors[k][2], colors[k][3]) end
    end
    for _, b in ipairs(box.steps) do if not pcall(b.SetValue, b, status) then b:SetValue(0) end end
    if not pcall(box.text.SetFormattedText, box.text, "%1.0f%%", value) then box.text:SetText("?") end
    -- fill
    if d.threatFill ~= false then
        box.fill:SetMinMaxValues(0, d.threatNumber == "raw" and 130 or 100)
        if not pcall(box.fill.SetValue, box.fill, value) then box.fill:SetValue(0) end
        box.fill:Show()
    else
        box.fill:Hide()
    end
    -- pulse: from the warning threshold (tanks: on every enemy that is not on them), never while it is on you
    local pulse = box.pulse
    if d.threatWarn then
        local at = d.threatWarnAt or 80
        if T.Reversed() then
            box.gate:SetMinMaxValues(0, 1)
            box.gate:SetValue(1)
        else
            box.gate:SetMinMaxValues(at - 0.5, at)
            if not pcall(box.gate.SetValue, box.gate, value) then box.gate:SetValue(0) end
        end
        if isTanking == nil then
            pulse:SetAlpha(1)
        elseif not (pulse.SetAlphaFromBoolean and pcall(pulse.SetAlphaFromBoolean, pulse, isTanking, 0, 1)) then
            pulse:SetAlpha((not secret(isTanking) and isTanking) and 0 or 1)
        end
        pulse:Show()
        if box.pulseAnim and not box.pulseAnim:IsPlaying() then box.pulseAnim:Play() end
    else
        pulse:Hide()
    end
    box:Show()
end

-- "hide", or the value, state and tanking flag to show (any of them may be hidden by the game)
function T.Read(unit)
    if not UnitDetailedThreatSituation then return "hide" end
    local ok, isTanking, status, scaled, raw = pcall(UnitDetailedThreatSituation, "player", unit)
    if not ok then return "hide" end
    local value = db().threatNumber == "raw" and raw or scaled
    if secret(isTanking) or secret(status) or secret(value) then return "show", value, status, isTanking end
    if status == nil or not value then return "hide" end
    -- while the enemy is on you, the lead over the next one says more than 100%
    if isTanking and UnitThreatPercentageOfLead then
        local okL, lead = pcall(UnitThreatPercentageOfLead, "player", unit)
        if okL and lead and not secret(lead) and lead > 0 then value = lead end
    elseif not isTanking and T.IsTank() and not T.Reversed() then
        status = 2   -- as the game does: a tank who has lost the enemy sees orange
    end
    if value == 0 and status == 0 then return "hide" end
    return "show", value, status, isTanking and true or false
end

local function plain(v) return v ~= nil and not secret(v) end

-- Health bar colour while an enemy is on you: its own colour for non-tanks (a warning) and for tanks (all is well),
-- each switched on and picked by itself. The game's plate is not touched: a bar of ours lies over its health bar,
-- filled by the game from the unit's health (also hidden values) and shown by the game from "is it on you".
-- nil when the colour for your role is off.
function T.TintColor()
    local d = db()
    if T.IsTank() then return d.threatTankTint and d.threatTankTintColor or nil end
    return d.threatTint and d.threatTintColor or nil
end

local FILL = "UI-HUD-CoolDownManager-Bar"
-- the frame level for the tint: over the health bar's fill, under the plate's texts (name, health) where they sit on
-- a frame above the bar; else at the bar's own level. What was found goes to the debug data.
local function tintLevel(plate, health)
    local base = tonumber(health.GetFrameLevel and health:GetFrameLevel()) or tonumber(plate:GetFrameLevel()) or 0
    local function field(t, k) if type(t) == "table" then local v = rawget(t, k); if type(v) == "table" then return v end end end
    local uf = field(plate, "UnitFrame")
    local textAt
    for _, fs in pairs({ field(uf, "name"), field(field(uf, "healthBar"), "text"), field(health, "text"), field(health, "TextString") }) do
        local okP, owner = pcall(function() return fs:GetParent() end)
        local lvl = okP and owner and owner.GetFrameLevel and owner:GetFrameLevel()
        if type(lvl) == "number" and (not textAt or lvl < textAt) then textAt = lvl end
    end
    local at = (textAt and textAt > base + 1) and base + 1 or base
    ns.Debug.Set("aggroTintLevel", { bar = base, text = textAt or "none", tint = at })
    return at
end

function T.MakeTint(parent, health)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetAllPoints(health)
    b:SetFrameLevel(tintLevel(parent, health))
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(FILL) and pcall(b.SetStatusBarTexture, b, FILL)) then
        b:SetStatusBarTexture(WHITE)
    end
    b:Hide()
    return b
end

-- the tint over a plate's health bar: the unit's health as the game has it, shown while the enemy is on you
function T.Tint(plate, unit, tanking, col)
    local b = T.tints[plate]
    if not col then if b then b:Hide() end return end
    local bar = ns.Nameplates.BarOf(plate)
    local health = type(bar.healthBar) == "table" and bar.healthBar or bar
    if not b then b = T.MakeTint(plate, health); T.tints[plate] = b end
    b:SetStatusBarColor(col[1], col[2], col[3])
    if not pcall(function() b:SetMinMaxValues(0, UnitHealthMax(unit)) end) then b:SetMinMaxValues(0, 1) end
    if not pcall(function() b:SetValue(UnitHealth(unit)) end) then b:SetValue(1) end
    if b.SetAlphaFromBoolean and pcall(b.SetAlphaFromBoolean, b, tanking, 1, 0) then
        b:Show()
    else
        b:SetShown(plain(tanking) and tanking and true or false)
        b:SetAlpha(1)
    end
end

function T.Wanted()
    local d = db()
    if not d.threat then return false end
    if d.threatGroup and not (IsInGroup and IsInGroup()) then return false end
    return true
end

function T:Update()
    local seen, tinted = {}, {}
    local col = T.TintColor()
    if T.Wanted() and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        for unit in pairs(ns.Nameplates and ns.Nameplates.shown or {}) do
            local plate = C_NamePlate.GetNamePlateForUnit(unit)
            local can = UnitCanAttack and UnitCanAttack("player", unit)
            local dead = UnitIsDead(unit)
            if plate and not (plain(can) and not can) and not (plain(dead) and dead) then
                local what, value, status, tanking = T.Read(unit)
                if what == "show" and col then
                    T.Tint(plate, unit, tanking, col)
                    tinted[plate] = true
                end
                if what == "show" then
                    local box = T.boxes[plate]
                    if not box then box = T.MakeBox(plate); T.boxes[plate] = box end
                    T.Place(box, ns.Nameplates.BarOf(plate), ns.Nameplates.EdgeOf(plate))
                    T.Show(box, value, status, tanking)
                    seen[box] = true
                end
            end
        end
    end
    for _, box in pairs(T.boxes) do if not seen[box] and box:IsShown() then box:Hide() end end
    for plate, b in pairs(T.tints) do if not tinted[plate] and b:IsShown() then b:Hide() end end
end

-- the options' preview: 87 %, about to pull; with the aggro colour for your role on, the enemy on you (100 %) and
-- the colour it then takes (returned, for the preview's bar)
function T.Preview(box, bar, level)
    T.Place(box, bar, level)
    local col = db().threat and T.TintColor()
    if col then T.Show(box, 100, 3, true) else T.Show(box, 87, 2, nil) end
    box:SetShown(db().threat and true or false)
    return col
end

ns.OnLogin(function()
    local pending
    local function later()
        if pending then return end
        pending = true
        C_Timer.After(0, function() pending = false; ns.Debug.Call("ThreatPlates", T.Update, T) end)
    end
    for _, e in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "NAME_PLATE_UNIT_ADDED",
        "NAME_PLATE_UNIT_REMOVED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "GROUP_ROSTER_UPDATE",
        "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD", "UNIT_HEALTH", "UNIT_MAXHEALTH" }) do
        ns.On(e, later)
    end
    -- the percentages move without an event for each step: a quiet refresh while you fight
    C_Timer.NewTicker(0.3, function() if InCombatLockdown and InCombatLockdown() then later() end end)
    later()
end)
