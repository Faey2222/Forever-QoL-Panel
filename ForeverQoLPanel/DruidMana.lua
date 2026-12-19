local _, ns = ...

-- Druid mana in forms: in Cat and Bear Form the player frame shows energy or rage, so the mana goes out of sight. This
-- puts it back the way the game's own UI does it for classes with a second resource: the player frame swaps to its
-- art with a third bar slot (the client's "classresource" frame) and a mana bar fills that slot. Below the mana a
-- shift into Cat or Bear Form costs, the bar turns grey (colour of your choice) and a thin line marks that cost.
--
-- In combat Forever may hide the mana value from addons. A status bar still takes the hidden value, and the grey
-- comes from a colour curve the game evaluates against the real mana, so nothing here compares a hidden number.
local D = {}
ns.DruidMana = D

local function db() return ns.db.druidmana end

local PT_MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local FORMS = { 768, 5487, 9634 }   -- Cat Form, Bear Form, Dire Bear Form
local ART = "ui-hud-unitframe-player-portraiton-classresource"
local ART_FLASH = "ui-hud-unitframe-player-portraiton-classresource-incombat"
local FILLS = { "ui-hud-unitframe-player-portraiton-classresource-bar-mana", "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana" }
local MASK = "ui-hud-unitframe-player-portraiton-bar-mana-mask"
local WHITE = "Interface\\Buttons\\WHITE8x8"
-- in the client's art (198 x 71, with the slot 198 x 74) the third slot sits 11 rows below the mana slot
local ART_H, ART_H3, SLOT_STEP = 71, 74, 11

local function secret(v) return ns.Secret(v) end
local function num(v) if type(v) == "number" and not secret(v) then return v end end

local function hasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

function D.IsDruid() return select(2, UnitClass("player")) == "DRUID" end

local function known(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    return IsSpellKnown and IsSpellKnown(id) or false
end

-- The mana a shift costs: the dearest of the forms you know (Cat or Bear), read from the game (level and talents in).
function D.ShiftCost()
    local get = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not get then return nil end
    local best
    for _, id in ipairs(FORMS) do
        if known(id) then
            local ok, costs = pcall(get, id)
            for _, c in ipairs(ok and type(costs) == "table" and costs or {}) do
                if type(c) == "table" and num(c.type) == PT_MANA then
                    local v = num(c.cost) or num(c.minCost)
                    if v and v > 0 and (not best or v > best) then best = v end
                end
            end
        end
    end
    return best
end

-- the player frame's pieces: its art and its mana bar (the main power bar)
local function frameArt()
    local c = PlayerFrame and rawget(PlayerFrame, "PlayerFrameContainer")
    local t = c and rawget(c, "FrameTexture")
    return type(t) == "table" and t.GetObjectType and t or nil
end
local function flashArt()
    local c = PlayerFrame and rawget(PlayerFrame, "PlayerFrameContainer")
    local t = c and rawget(c, "FrameFlash")
    return type(t) == "table" and t.SetAtlas and t or nil
end
local function manaBar()
    if PlayerFrame_GetManaBar then
        local ok, bar = pcall(PlayerFrame_GetManaBar)
        if ok and type(bar) == "table" then return bar end
    end
    local content = PlayerFrame and rawget(PlayerFrame, "PlayerFrameContent")
    local main = content and rawget(content, "PlayerFrameContentMain")
    local area = main and rawget(main, "ManaBarArea")
    return (area and rawget(area, "ManaBar")) or rawget(_G, "PlayerFrameManaBar")
end

-- a mana bar in the frame's style: atlas fill with the rounded end, a grey copy over it (shown below the shift cost),
-- the cost line and the number. Used on the player frame and in the options' preview.
function D.MakeBar(parent)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetMinMaxValues(0, 1)
    b:SetValue(0)
    b.atlas = ns.ResolveAtlas and ns.ResolveAtlas("druidManaFill", FILLS) or FILLS[1]
    if not (b.atlas and hasAtlas(b.atlas) and pcall(b.SetStatusBarTexture, b, b.atlas)) then
        b.atlas = nil
        b:SetStatusBarTexture(WHITE)
        b:SetStatusBarColor(0, 0.45, 1)
    end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0.35)
    -- the grey copy: its own bar with the same value, so it always covers exactly the fill
    b.low = CreateFrame("StatusBar", nil, b)
    b.low:SetAllPoints()
    b.low:SetMinMaxValues(0, 1)
    b.low:SetValue(0)
    b.low:SetStatusBarTexture(b.atlas or WHITE)
    local lt = b.low:GetStatusBarTexture()
    if lt and lt.SetDesaturated then lt:SetDesaturated(true) end
    b.low:Hide()
    if hasAtlas(MASK) and b.CreateMaskTexture then
        local mask = b:CreateMaskTexture()
        pcall(mask.SetAtlas, mask, MASK, false)
        b.mask = mask
        for _, bar in ipairs({ b, b.low }) do
            local fill = bar:GetStatusBarTexture()
            if fill and fill.AddMaskTexture then pcall(fill.AddMaskTexture, fill, mask) end
        end
    end
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints()
    top:SetFrameLevel(b.low:GetFrameLevel() + 2)
    b.mark = top:CreateTexture(nil, "OVERLAY")
    b.mark:SetColorTexture(1, 1, 1, 0.9)
    b.mark:Hide()
    b.text = top:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
    b.text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    return b
end

-- size and rounded end of a bar (the mask is a little larger than the bar, like the game's own)
function D.Layout(b, w, h)
    b:SetSize(w, h)
    if b.mask then
        local kx, ky = w / 124, h / 10
        b.mask:ClearAllPoints()
        b.mask:SetPoint("TOPLEFT", b, "TOPLEFT", -2 * kx, 3 * ky)
        b.mask:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2 * kx, -3 * ky)
    end
    b.mark:SetSize(math.max(1, w / 124), h)
end

local function lowColor()
    local c = db().lowColor or { 0.55, 0.6, 0.75 }
    return c[1], c[2], c[3]
end

-- The game evaluates this against the real mana (0..1): the low colour below the cost, clear from the cost on.
local curve, curveAt, curveColor
local function lowCurve(pct)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and UnitPowerPercent and Enum and Enum.LuaCurveType
        and CreateColor) then return nil end
    local r, g, b = lowColor()
    local key = ("%.3f %.2f %.2f %.2f"):format(pct, r, g, b)
    if curve and curveAt == key then return curve end
    local ok, c = pcall(C_CurveUtil.CreateColorCurve)
    if not ok or not c then return nil end
    c:SetType(Enum.LuaCurveType.Step)
    c:AddPoint(0, CreateColor(r, g, b, 1))
    c:AddPoint(pct, CreateColor(r, g, b, 0))
    curve, curveAt = c, key
    return c
end

-- Fills a bar: real values (in combat perhaps hidden ones), or a sample (cur, max given) for the preview.
function D.Fill(b, cur, max, cost)
    local sample = cur ~= nil
    if not sample then
        cur, max = UnitPower("player", PT_MANA), UnitPowerMax("player", PT_MANA)
        cost = D.ShiftCost()
    end
    local d = db()
    pcall(b.SetMinMaxValues, b, 0, max)
    pcall(b.SetValue, b, cur)
    pcall(b.low.SetMinMaxValues, b.low, 0, max)
    pcall(b.low.SetValue, b.low, cur)
    -- the number, like the game's bars
    if d.text then
        if not pcall(b.text.SetFormattedText, b.text, "%d / %d", cur, max) then b.text:SetText("") end
        b.text:Show()
    else
        b.text:Hide()
    end
    -- the cost line
    local mx, pc = num(max), num(cost)
    if d.marker and mx and pc and mx > 0 and pc < mx then
        b.mark:ClearAllPoints()
        b.mark:SetPoint("CENTER", b, "LEFT", b:GetWidth() * pc / mx, 0)
        b.mark:Show()
    else
        b.mark:Hide()
    end
    -- grey below the cost
    D.state = "off"
    if not (d.low and pc) then b.low:Hide(); return end
    local fill = b.low:GetStatusBarTexture()
    local r, g, bl = lowColor()
    local c = num(cur)
    if c then
        if fill then fill:SetVertexColor(r, g, bl, 1) end
        b.low:SetShown(c < pc)
        D.state = c < pc and "low" or "enough"
        return
    end
    local cv = mx and mx > 0 and lowCurve(pc / mx)
    local ok, col = false, nil
    if cv then ok, col = pcall(UnitPowerPercent, "player", PT_MANA, false, cv) end
    if ok and col and col.GetRGBA and fill then
        fill:SetVertexColor(col:GetRGBA())
        b.low:Show()
        D.state = "curve"
    else
        b.low:Hide()
        D.state = "hidden value, no curve"
    end
end

-- the frame's art with the third slot, laid over the game's own (which is only made invisible)
local function ensure()
    if D.bar then return true end
    local art, mana = frameArt(), manaBar()
    if not (art and mana and hasAtlas(ART)) then return false end
    local parent = art:GetParent() or PlayerFrame
    local layer, sub = art:GetDrawLayer()
    D.art = parent:CreateTexture(nil, layer or "BORDER", nil, math.min(7, (num(sub) or 0) + 1))
    D.art:SetAtlas(ART, false)
    D.art:Hide()
    D.holder = CreateFrame("Frame", nil, PlayerFrame)
    D.holder:SetAllPoints(mana)
    D.holder:SetFrameLevel(mana:GetFrameLevel())
    D.bar = D.MakeBar(D.holder)
    D.holder:Hide()
    D.bar:EnableMouse(false)
    return true
end

local function place()
    local art, mana = frameArt(), manaBar()
    local k = (num(art:GetHeight()) or ART_H) / ART_H
    D.art:ClearAllPoints()
    D.art:SetPoint("TOPLEFT", art, "TOPLEFT", 0, 0)
    D.art:SetSize(num(art:GetWidth()) or 198, (num(art:GetHeight()) or ART_H) * ART_H3 / ART_H)
    D.bar:ClearAllPoints()
    D.bar:SetPoint("TOPLEFT", mana, "TOPLEFT", 0, -SLOT_STEP * k)
    D.Layout(D.bar, num(mana:GetWidth()) or 124, num(mana:GetHeight()) or 10)
end

-- the in-combat glow in the matching shape (put back when the bar goes)
local function setFlash(on)
    local f = flashArt()
    if not f then return end
    if on then
        if not D.flashWas then
            local ok, a = pcall(f.GetAtlas, f)
            D.flashWas = ok and type(a) == "string" and a or false
        end
        if D.flashWas and hasAtlas(ART_FLASH) then pcall(f.SetAtlas, f, ART_FLASH, false) end
    elseif D.flashWas then
        pcall(f.SetAtlas, f, D.flashWas, false)
        D.flashWas = nil
    end
end

function D.Wanted()
    if not (db().enabled and D.IsDruid() and PlayerFrame) then return false end
    if UnitHasVehicleUI and UnitHasVehicleUI("player") then return false end
    local pt = UnitPowerType("player")
    if secret(pt) or pt == nil then return false end
    return pt ~= PT_MANA
end

function D:Update()
    local want = D.Wanted() and ensure()
    local art = frameArt()
    if not want then
        if D.shown then
            if art then art:SetAlpha(1) end
            if D.art then D.art:Hide() end
            if D.holder then D.holder:Hide() end
            setFlash(false)
            D.shown = false
        end
        return
    end
    place()
    if not D.shown then
        art:SetAlpha(0)
        D.art:Show()
        D.holder:Show()
        setFlash(true)
        D.shown = true
    end
    D.Fill(D.bar)
end

function D:Power()
    if D.shown then D.Fill(D.bar) end
end

ns.OnLogin(function()
    if not D.IsDruid() then return end
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER" }) do
        if not pcall(f.RegisterUnitEvent, f, e, "player") then pcall(f.RegisterEvent, f, e) end
    end
    f:SetScript("OnEvent", function(_, _, unit) if unit == "player" then ns.Debug.Call("DruidMana", D.Power, D) end end)
    local function update() ns.Debug.Call("DruidMana", D.Update, D) end
    for _, e in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UNIT_DISPLAYPOWER", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
        "PLAYER_LEVEL_UP", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" }) do
        ns.On(e, function(_, unit) if unit == nil or unit == "player" then update() end end)
    end
    -- the game puts its own art back when leaving a vehicle
    if PlayerFrame_ToPlayerArt then hooksecurefunc("PlayerFrame_ToPlayerArt", function() D.shown = false; update() end) end
    update()
    ns.Debug.Set("druidMana", { atlas = hasAtlas(ART), fill = D.bar and D.bar.atlas or "?", cost = D.ShiftCost() })
end)
