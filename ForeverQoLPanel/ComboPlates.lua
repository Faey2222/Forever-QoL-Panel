local _, ns = ...

-- Combo points on nameplates (rogues, and druids in Cat Form): a row of the game's combo point sockets at your
-- target's health bar, and (optional) a quieter row on the enemy that still holds your points after you switched
-- target (Forever keeps them there until you build points on another one).
--
-- In combat Forever may hide the number from addons. Each point is its own status bar over the range i-1..i and gets
-- the plain value: the game fills it or leaves it empty, and nothing here compares a hidden number.
local C = { rows = {}, others = {} }
ns.ComboPlates = C

local function db() return ns.db.nameplates end
local function secret(v) return ns.Secret(v) end

local PT_COMBO = (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4
local PT_ENERGY = (Enum and Enum.PowerType and Enum.PowerType.Energy) or 3
local MAX = 10

-- the looks: socket and point (the game's art)
C.STYLES = {
    rogue = { bg = "ComboPoints-PointBg", fill = "ComboPoints-ComboPoint", ratio = 21 / 20 },
    classic = { bg = "ClassOverlay-ComboPoint-Off", fill = "ClassOverlay-ComboPoint", ratio = 1 },
    -- other looks of the game's art: a blue gem in gold, jade orbs, arcane orbs, golden runes, a shimmering prism
    sapphire = { bg = "ComboPoints-PointBg-Kyrian", fill = "ComboPoints-ComboPoint-Kyrian", ratio = 21 / 20 },
    jade = { bg = "MonkUI-OrbOff", fill = "MonkUI-LightOrb", ratio = 1 },
    arcane = { bg = "uf-essence-bg", fill = "Mage-ArcaneCharge", ratio = 1 },
    rune = { bg = "nameplates-holypower1-off", fill = "nameplates-holypower1-on", ratio = 19 / 25 },
    prism = { bg = "uf-essence-bg", fill = "uf-essence-icon", ratio = 1 },
}
C.STYLE_ORDER = { "rogue", "classic", "sapphire", "jade", "arcane", "rune", "prism" }

function C.ForClass()
    local cls = select(2, UnitClass("player"))
    return cls == "ROGUE" or cls == "DRUID"
end

-- rogues always; druids while they fight with energy (Cat Form)
function C.Active()
    local d = db()
    if not (d.combo and C.ForClass()) then return false end
    if select(2, UnitClass("player")) ~= "DRUID" then return true end
    local pt = UnitPowerType("player")
    return not secret(pt) and pt == PT_ENERGY
end

function C.MaxPoints()
    local ok, n = pcall(function() return UnitPowerMax("player", PT_COMBO) + 0 end)
    if ok and n and n >= 1 and n <= MAX then return n end
    return 5
end

local function pointsOn(unit)
    if GetComboPoints then return GetComboPoints("player", unit) end
    if UnitPower then return UnitPower("player", PT_COMBO) end
    return 0
end

-- a plain count, or nil while the game keeps it hidden
local function plain(v)
    if v == nil or secret(v) then return nil end
    return tonumber(v)
end

-- one row: up to MAX points, each a socket with a status bar for the point
function C.MakeRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(10, 10)
    row:SetFrameLevel(parent:GetFrameLevel() + 12)
    row.dots = {}
    for i = 1, MAX do
        local dot = CreateFrame("StatusBar", nil, row)
        dot:SetMinMaxValues(i - 1, i)
        dot:SetValue(0)
        dot.bg = dot:CreateTexture(nil, "BACKGROUND")
        dot.bg:SetAllPoints()
        dot:Hide()
        row.dots[i] = dot
    end
    row:Hide()
    return row
end

-- size, look and order of a row's points; sockets = false: points only (the quiet row on other enemies)
function C.Style(row, count, sockets)
    local d = db()
    local st = C.STYLES[d.comboStyle] or C.STYLES.rogue
    local size = d.comboSize or 20
    local gap = d.comboGap or 2
    local h = size * st.ratio
    if row.styled ~= st or row.count ~= count or row.size ~= size or row.gap ~= gap or row.sockets ~= sockets then
        row.styled, row.count, row.size, row.gap, row.sockets = st, count, size, gap, sockets
        for i, dot in ipairs(row.dots) do
            if i <= count then
                dot:SetSize(size, h)
                dot:ClearAllPoints()
                dot:SetPoint("LEFT", row, "LEFT", (i - 1) * (size + gap), 0)
                if not pcall(dot.SetStatusBarTexture, dot, st.fill) then dot:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8") end
                if not pcall(dot.bg.SetAtlas, dot.bg, st.bg, false) then dot.bg:SetColorTexture(0, 0, 0, 0.6) end
                dot.bg:SetShown(sockets)
                dot:Show()
            else
                dot:Hide()
            end
        end
        row:SetSize(count * size + (count - 1) * gap, h)
    end
end

-- the height offset: the one set by hand, else (below the bar) as far down as the enemy's cast bar reaches, so the
-- points lie below it: that depends on the size and style of the nameplates set in the game
function C.DefaultY()
    if db().comboPos == "above" then return 0 end
    return 1 - math.ceil(ns.Nameplates.CastInfo().depth)
end
function C.OffsetY() return db().comboY or C.DefaultY() end

-- the row's place at a health bar: centred above or below it, moved by the offsets
function C.PlaceAt(row, bar)
    local d = db()
    row:ClearAllPoints()
    if d.comboPos == "above" then
        row:SetPoint("BOTTOM", bar, "TOP", d.comboX or 0, 3 + C.OffsetY())
    else
        row:SetPoint("TOP", bar, "BOTTOM", d.comboX or 0, -3 + C.OffsetY())
    end
end

function C.Fill(row, points)
    for i = 1, row.count or 0 do pcall(row.dots[i].SetValue, row.dots[i], points) end
end

local function rowFor(list, plate)
    local r = list[plate]
    if not r then r = C.MakeRow(plate); list[plate] = r end
    return r
end

local function isTarget(unit)
    local ok, v = pcall(function() return UnitIsUnit(unit, "target") and true or false end)
    return ok and v
end
local function canAttack(unit)
    local ok, v = pcall(function() return UnitCanAttack("player", unit) and true or false end)
    return not ok or v
end

function C:Update()
    local seen = {}
    if C.Active() and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local count = C.MaxPoints()
        local inCombat = InCombatLockdown and InCombatLockdown()
        for unit in pairs(ns.Nameplates and ns.Nameplates.shown or {}) do
            local plate = C_NamePlate.GetNamePlateForUnit(unit)
            if plate and canAttack(unit) then
                local target = isTarget(unit)
                local points = pointsOn(target and "target" or unit)
                local n = plain(points)
                -- with a plain number: only where you have points (in combat the target always shows its sockets)
                local show = target and (n == nil or n > 0 or inCombat) or (not target and db().comboOthers and n ~= 0)
                if show then
                    local row = rowFor(target and C.rows or C.others, plate)
                    C.Style(row, count, target)
                    C.PlaceAt(row, ns.Nameplates.BarOf(plate))
                    row:SetAlpha(target and 1 or 0.6)
                    C.Fill(row, points)
                    row:Show()
                    seen[row] = true
                end
            end
        end
    end
    for _, list in ipairs({ C.rows, C.others }) do
        for _, row in pairs(list) do if not seen[row] and row:IsShown() then row:Hide() end end
    end
end

-- the options' preview: a row with 3 points of 5
function C.Preview(row, bar)
    C.Style(row, 5, true)
    C.PlaceAt(row, bar)
    C.Fill(row, 3)
    row:SetAlpha(1)
    row:SetShown(db().combo and true or false)
end

ns.OnLogin(function()
    if not C.ForClass() then return end
    local pending
    local function later()
        if pending then return end
        pending = true
        C_Timer.After(0, function() pending = false; ns.Debug.Call("ComboPlates", C.Update, C) end)
    end
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }) do
        if not pcall(f.RegisterUnitEvent, f, e, "player") then pcall(f.RegisterEvent, f, e) end
    end
    f:SetScript("OnEvent", function(_, _, unit) if unit == "player" then later() end end)
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
        "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD" }) do
        ns.On(e, later)
    end
    later()
end)
