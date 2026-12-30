local _, ns = ...

-- Loot rolls on screen: our own Need / Greed window for every roll (in place of the game's), a list under it of who
-- picked what, their rolls and who got it, all in one stack. Once you picked, the window stays, shrinks to its line or
-- goes (your choice); a finished roll stays a few seconds, then fades and the stack closes the gap. Effects for a 100
-- and a 1. The same card plays a made-up roll in the preview beside the options.
local F = { cards = {}, free = {}, byDrop = {} }
ns.RollFrames = F
local R = ns.Rolls
local function db() return ns.db.rolls end
local function L() return ns.L end

F.W, F.H = 277, 67            -- the modern window: the game's own size and art
F.CW, F.CH = 252, 86          -- the classic one
F.LIST_W, F.ROW, F.LINE, F.ROWS, F.GAP = 264, 16, 22, 5, 8
F.LEAVE = 0.5                 -- seconds a finished roll takes to fade out
F.COMBAT_LEFT = 15            -- hidden in combat: back with this many seconds left

local NUM = { need = 1, greed = 2, pass = 0 }
local SMALL = { need = "lootroll-icon-need", greed = "lootroll-icon-greed", transmog = "lootroll-icon-transmog",
    pass = "lootroll-icon-pass", check = "lootroll-icon-checkmark" }
local BIG = { need = "lootroll-toast-icon-need", greed = "lootroll-toast-icon-greed", pass = "lootroll-toast-icon-pass",
    transmog = "lootroll-toast-icon-transmog" }
local FILE = { need = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", greed = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
    transmog = "Interface\\Buttons\\UI-GroupLoot-Coin-Up", pass = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
    check = "Interface\\RaidFrame\\ReadyCheck-Ready", waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting" }
local WHITE = "Interface\\Buttons\\WHITE8x8"
local TOAST = "Interface\\LootFrame\\LootToast"
local CLASSES = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

local function hasAtlas(name) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) and true or false end
local function art(tex, atlas, file)
    if atlas and hasAtlas(atlas) then tex:SetAtlas(atlas) else tex:SetTexture(file) end
end
local function inline(kind, size)
    size = size or 14
    if hasAtlas(SMALL[kind]) then return "|A:" .. SMALL[kind] .. ":" .. size .. ":" .. size .. "|a" end
    return "|T" .. FILE[kind] .. ":" .. size .. ":" .. size .. "|t"
end
F.Inline = inline
local function qcolor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end
local function ccolor(cls)
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if c then return c.r, c.g, c.b end
    return 0.85, 0.85, 0.85
end
local function hex(r, g, b) return string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255) end
local function classIcon(tex, cls)
    local c = cls and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cls]
    if c then tex:SetTexture(CLASSES); tex:SetTexCoord(c[1], c[2], c[3], c[4]); tex:Show() else tex:Hide() end
end
local function ease(x) x = math.max(0, math.min(1, x)); return 1 - (1 - x) ^ 3 end
local function motion() return ns.Motion() ~= "off" end
-- moves v toward t; speed: how much of the way per second
local function toward(v, t, dt, speed)
    if not motion() then return t end
    local n = v + (t - v) * math.min(1, dt * speed)
    if math.abs(n - t) < 0.002 then return t end
    return n
end
local function itemName(link) return type(link) == "string" and link:match("%[(.-)%]") or L().ROLL_ITEM end

-- The auction price of an item, read quietly from an auction price add-on the player may have, and how old it is
-- (days), or nil. Nothing is named and nothing is required.
function F.Price(link)
    if type(link) ~= "string" then return nil end
    local A = rawget(_G, "Auctionator")
    local api = A and A.API and A.API.v1
    if api and api.GetAuctionPriceByItemLink then
        local ok, v = pcall(api.GetAuctionPriceByItemLink, ns.name, link)
        if ok and type(v) == "number" and v > 0 then
            local ok2, age = pcall(api.GetAuctionAgeByItemLink or function() end, ns.name, link)
            return v, ok2 and type(age) == "number" and age or nil
        end
    end
    local T = rawget(_G, "TSM_API")
    if T and T.GetCustomPriceValue and T.ToItemString then
        local ok, v = pcall(function() return T.GetCustomPriceValue("DBMarket", T.ToItemString(link)) end)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    local AA = rawget(_G, "AucAdvanced")
    if AA and AA.API and AA.API.GetMarketValue then
        local ok, v = pcall(AA.API.GetMarketValue, link)
        if ok and type(v) == "number" and v > 0 then return v end
    end
end
local function money(c)
    local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
    local gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:1:0|t"
    local silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:10:10:1:0|t"
    if g > 0 then return g .. gold .. (g < 100 and s > 0 and (" " .. s .. silver) or "") end
    return math.max(1, s) .. silver
end
function F.PriceText(link, sample)
    local v, age = F.Price(link)
    if sample then v, age = sample, nil end   -- the preview and the made-up rolls: an example price
    if not v then return nil end
    local t = money(v)
    if age and age >= 1 then t = t .. " |cff999999(" .. L().ROLL_AGE:format(math.floor(age)) .. ")|r" end
    return t
end

-- Upgrade % --------------------------------------------------------------------------------------------------------
-- Only with the addon Pawn, whose ratings decide (Upgrade.lua). Yours against what you wear; the others' against their
-- gear, seen by inspecting them (one at a time, out of combat), rated for the spec of their talents or group role.
local function rating() return db().upgrades and ns.Upgrade.Available() end
F.gear = {}
F.gearAt = {}    -- when each was read
F.talents = {}   -- the points per talent tree, by GUID: the spec rated for (else the group role)
local inspectQueue, inspecting = {}, nil
-- a unit's GUID, or nil while the game keeps it hidden (a hidden value may be neither compared nor used as a key)
local function guidOf(unit) return UnitGUID and R.readable(UnitGUID(unit)) or nil end
-- the group unit of a player in a roll: by the GUID the roll history gives, else by name (Forever's display names
-- may carry a surname that the unit's name lacks, and names from the history may carry the realm)
local function unitOf(p)
    local units = {}
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local raid = IsInRaid and IsInRaid()
    for i = 1, n do units[#units + 1] = raid and ("raid" .. i) or ("party" .. i) end
    local pg = R.readable(p.guid)
    if pg then
        for _, u in ipairs(units) do if guidOf(u) == pg then return u end end
    end
    local name = R.Plain(p.name)
    if not name then return end
    for _, u in ipairs(units) do
        local un = R.Plain((UnitName(u)))
        if un and (un == name or name:sub(1, #un + 1) == un .. " " or un:sub(1, #name + 1) == name .. " ") then return u end
    end
end
function F.UpgradeOf(d, p)
    if not (rating() and d.link and p.name) then return nil end
    d.upg = d.upg or {}
    if d.upg[p.name] ~= nil then return d.upg[p.name] or nil end
    local v
    if R.IsMe(p) then
        local ok, pct = pcall(ns.Upgrade.Mine, d.link)
        if ok and pct == false then d.upg[p.name] = "no" return "no" end
        v = ok and pct or nil
        if v == nil then return nil end
    else
        local unit = unitOf(p)
        if not unit then ns.Debug.Set("rollNoUnit", tostring(p.name) .. " / " .. tostring(p.guid)) end
        local guid = unit and guidOf(unit)
        local gear = guid and F.gear[guid]
        if not gear then
            if unit and guid and not inspectQueue[guid] then inspectQueue[guid] = unit end
            -- still being read: a small wait in the row, for items that are worn (none for a pattern)
            local okE, worn = pcall(ns.Upgrade.Ratable, d.link)
            return (unit and guid and okE and worn) and "wait" or nil
        end
        local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) or "DAMAGER"
        local ok, pct = pcall(ns.Upgrade.For, d.link, p.class or select(2, UnitClass(unit)), role, gear, F.talents[guid],
            R.readable(UnitLevel(unit)))
        if not ok then ns.Debug.Set("rollUpgradeError", tostring(pct)) end
        if ok and pct == false then d.upg[p.name] = "no" return "no" end   -- cannot wear it
        v = ok and pct or nil
        if v == nil then return nil end   -- asked again on the next refresh (the item's data may still be loading)
    end
    if v == "none" then v = false end   -- no fair comparison: nothing shown, not asked again
    d.upg[p.name] = v
    return v or nil
end
-- three dots that fill one after another while a player's percentage is still being read
local WAIT = { "|cff888888.|r|cff333333..|r", "|cff888888..|r|cff333333.|r", "|cff888888...|r" }
local function waitDots(r, el)
    r.waitT = (r.waitT or 0) + el
    r.up:SetText(WAIT[math.floor(r.waitT / 0.3) % 3 + 1])
end
local function upgradeText(v)
    if not v then return "" end
    if v == "wait" then return WAIT[1] end
    if v == "no" then return "|cff777777–|r" end
    if v == math.huge then return "|cff33ff66" .. L().ROLL_UP_EMPTY .. "|r" end
    if v > 300 then return "|cff33ff66> 300%|r" end   -- against a piece worth almost nothing
    local s = string.format("%+.0f%%", v)
    if v >= 0.5 then return "|cff33ff66" .. s .. "|r" elseif v <= -0.5 then return "|cffff5544" .. s .. "|r" end
    return "|cffaaaaaa±0%|r"
end
-- One at a time. The game answers only within inspect range; an answer that does not come (out of range, gone) ends
-- after a few seconds, so the queue never stalls; the player is asked again on the next refresh.
F.INSPECT_WAIT = 4
function F:InspectNext()
    if InCombatLockdown and InCombatLockdown() then return end
    if inspecting then
        if GetTime() - inspecting.at < F.INSPECT_WAIT then return end
        inspecting = nil
    end
    local skipped = 0
    for guid, unit in pairs(inspectQueue) do
        local near = not CheckInteractDistance or CheckInteractDistance(unit, 1)
        if guidOf(unit) ~= guid then
            inspectQueue[guid] = nil
        elseif near and CanInspect and CanInspect(unit) and NotifyInspect then
            inspectQueue[guid] = nil
            inspecting = { guid = guid, unit = unit, at = GetTime() }
            NotifyInspect(unit)
            ns.Debug.Set("rollInspect", { asked = UnitName(unit), at = date("%H:%M:%S"), known = F.KnownGear() })
            return
        else
            skipped = skipped + 1
        end
    end
    if skipped > 0 then ns.Debug.Set("rollInspect", { waiting = skipped, why = "out of range or not inspectable", known = F.KnownGear() }) end
end
-- a group member put something on (or took it off): their gear and talents are read again on the next inspect
function F:Forget(unit)
    unit = R.readable(unit)
    if type(unit) ~= "string" or unit == "player" then return end
    local guid = guidOf(unit)
    if not guid or not F.gear[guid] then return end
    -- the game may report the change right after an inspect: those few seconds are no change
    if (F.gearAt[guid] or 0) > GetTime() - 3 then return end
    F.gear[guid], F.talents[guid] = nil, nil
    for _, d in ipairs(R.drops) do if not d.demo then d.upg = nil end end
end
function F.KnownGear()
    local n = 0
    for _ in pairs(F.gear) do n = n + 1 end
    return n
end
function F:InspectReady(guid)
    guid = R.readable(guid)
    if not guid or not inspecting or inspecting.guid ~= guid then return end
    -- an item the game has not sent in full yet has an ID but no link: kept by its ID, the player asked again later
    local gear, partial = {}, false
    for slot = 1, 18 do
        local link = GetInventoryItemLink(inspecting.unit, slot)
        local id = not link and GetInventoryItemID and GetInventoryItemID(inspecting.unit, slot)
        if id then partial = true end
        gear[slot] = link or (id and ("item:" .. id)) or nil
    end
    F.gear[guid] = gear
    F.gearAt[guid] = GetTime()
    local okT, talents = pcall(ns.Upgrade.InspectedPoints)
    F.talents[guid] = okT and talents or F.talents[guid]
    if partial then inspectQueue[guid] = inspecting.unit end
    local have = 0
    for _, l in pairs(gear) do if l then have = have + 1 end end
    ns.Debug.Set("rollInspect", { got = UnitName(inspecting.unit), items = have, talents = F.talents[guid] and table.concat(F.talents[guid], "/") or "none", known = F.KnownGear() })
    inspecting = nil
    if ClearInspectPlayer and not (InspectFrame and InspectFrame:IsShown()) then ClearInspectPlayer() end
    for _, d in ipairs(R.drops) do if not d.demo then d.upg = nil end end
    self:Changed()
end

-- The card ---------------------------------------------------------------------------------------------------------

local function backdrop(f, classic, gold)
    if not f.SetBackdrop then return end
    if classic then
        f:SetBackdrop({ bgFile = gold and "Interface\\DialogFrame\\UI-DialogBox-Gold-Background" or "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = gold and "Interface\\DialogFrame\\UI-DialogBox-Gold-Border" or "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 24, insets = { left = 7, right = 7, top = 7, bottom = 7 } })
        f:SetBackdropColor(1, 1, 1, 1)
        f:SetBackdropBorderColor(1, 1, 1, 1)
    else
        f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f:SetBackdropColor(0.04, 0.04, 0.05, 0.92)
    end
end

local function bigButton(card, kind)
    local b = CreateFrame("Button", nil, card.win)
    b:SetSize(30, 30)
    b.kind = kind
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    art(b.tex, BIG[kind] .. "-up", FILE[kind])
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    art(b.hl, BIG[kind] .. "-highlight", FILE[kind])
    b.hl:SetBlendMode("ADD")
    b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then self.tex:SetPoint("TOPLEFT", 1, -1) end end)
    b:SetScript("OnMouseUp", function(self) self.tex:ClearAllPoints(); self.tex:SetAllPoints() end)
    b:SetScript("OnClick", function(self) F.Pick(card, self.kind) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(R.KindName(self.kind))
        if self.why then GameTooltip:AddLine(self.why, 1, 0.3, 0.3, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function newRow(box)
    local r = CreateFrame("Frame", nil, box.inner)
    r:SetSize(F.LIST_W - 8, F.ROW)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0.2, 0.18)
    r.kind = r:CreateTexture(nil, "ARTWORK")
    r.kind:SetSize(13, 13)
    r.kind:SetPoint("LEFT", 2, 0)
    r.roll = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.roll:SetPoint("LEFT", 18, 0)
    r.roll:SetWidth(24)
    r.roll:SetJustifyH("RIGHT")
    r.cls = r:CreateTexture(nil, "ARTWORK")
    r.cls:SetSize(12, 12)
    r.cls:SetPoint("LEFT", 46, 0)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", 62, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.spec = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.spec:SetPoint("RIGHT", -4, 0)
    r.spec:SetJustifyH("RIGHT")
    r.up = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.up:SetPoint("RIGHT", -44, 0)
    r.up:SetJustifyH("RIGHT")
    -- the full name (with a surname) and the wins in a tooltip; the row itself shows them short
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        if not self.fullName then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.fullName, self.cr or 1, self.cg or 1, self.cb or 1)
        if self.wins and self.wins > 0 then GameTooltip:AddLine(L().ROLL_WON_N:format(self.wins), 0.8, 0.8, 0.8) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end
-- Forever's display names may carry a surname: the first name only, the rest in the row's tooltip
function F.ShortName(name)
    name = name or "?"
    return name:match("^(%S+)") or name
end

local function smallButton(parent, icon, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(icon)
    b:SetHighlightTexture(icon, "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip())
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function F.NewCard(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(F.W, F.H + F.LINE)
    c.anim = { a = 0, slide = 1, win = 1, unfold = 0, fade = 1, flash = 0, sheen = 0, glow = 0 }

    -- the window
    local w = CreateFrame("Button", nil, c, "BackdropTemplate")
    w:SetSize(F.W, F.H)
    w:SetPoint("TOPLEFT")
    c.win = w
    -- the game's roll window: its toast background, and the border in the item's quality colour
    w.plate = w:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.plate:SetAllPoints()
    w.plate:SetTexture(TOAST)
    w.plate:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
    w.edge = w:CreateTexture(nil, "BORDER")
    w.edge:SetTexture(TOAST)
    w.edge:SetTexCoord(0.00097656, 0.28027344, 0.43750000, 0.73437500)
    w.edge:SetSize(286, 76)
    w.edge:SetPoint("CENTER")
    w.dragon = w:CreateTexture(nil, "OVERLAY")
    w.dragon:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Gold-Dragon")
    w.dragon:SetSize(100, 100)
    w.dragon:SetPoint("TOPLEFT", -26, 12)
    w.sheen = w:CreateTexture(nil, "OVERLAY")
    art(w.sheen, "loottoast-sheen", WHITE)
    w.sheen:SetBlendMode("ADD")
    w.sheen:SetSize(120, F.H)
    w.glow = w:CreateTexture(nil, "BACKGROUND", nil, -2)
    art(w.glow, "loottoast-glow", WHITE)
    w.glow:SetBlendMode("ADD")
    w.glow:SetPoint("TOPLEFT", -14, 14)
    w.glow:SetPoint("BOTTOMRIGHT", 14, -14)
    w.glow:SetAlpha(0)

    local icon = CreateFrame("Button", nil, w)
    icon:SetSize(34, 34)
    c.icon = icon
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.border = icon:CreateTexture(nil, "OVERLAY")
    icon.border:SetSize(42, 42)
    icon.border:SetPoint("CENTER", 0, -2)
    icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    icon.count:SetPoint("BOTTOMRIGHT", -5, 0)
    icon:SetScript("OnEnter", function(self)
        local d = c.drop
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if d.open and d.rollID and not d.demo and GameTooltip.SetLootRollItem then GameTooltip:SetLootRollItem(d.rollID)
        elseif d.link and d.link:find("|Hitem:", 1, true) then GameTooltip:SetHyperlink(d.link)
        else GameTooltip:SetText(itemName(d.link)) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icon:SetScript("OnClick", function()
        if c.drop and c.drop.link and HandleModifiedItemClick then HandleModifiedItemClick(c.drop.link) end
    end)
    w.name = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    w.name:SetJustifyH("LEFT")
    w.name:SetJustifyV("MIDDLE")
    w.name:SetWordWrap(true)
    w.info = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    w.info:SetJustifyH("LEFT")
    c.buttons = { need = bigButton(c, "need"), greed = bigButton(c, "greed"), pass = bigButton(c, "pass") }
    w.pick = w:CreateTexture(nil, "ARTWORK")
    w.pick:SetSize(32, 32)
    -- the timer as the game draws it: a thin yellow bar on black
    w.bar = CreateFrame("StatusBar", nil, w)
    w.bar:SetMinMaxValues(0, 1)
    w.bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
    w.bar:SetStatusBarColor(1, 1, 0)
    w.bar.bg = w.bar:CreateTexture(nil, "BACKGROUND")
    w.bar.bg:SetAllPoints()
    w.bar.bg:SetColorTexture(0, 0, 0)
    w.bar.edge = w.bar:CreateTexture(nil, "OVERLAY")
    w.bar.edge:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder")
    w.bar.edge:SetPoint("TOP", w.bar, "TOP", 0, 5)
    -- your roll: the dice tumble, then your number (green when it leads, red when not)
    local dice = CreateFrame("Frame", nil, w)
    dice:SetSize(128, 128)
    dice:SetPoint("CENTER", w, "RIGHT", -52, 0)
    dice:SetFrameLevel(w:GetFrameLevel() + 8)
    dice.roll = dice:CreateTexture(nil, "ARTWORK")
    dice.roll:SetSize(58, 74)
    dice.roll:SetPoint("CENTER")
    dice.glow = dice:CreateTexture(nil, "ARTWORK", nil, 1)
    dice.glow:SetSize(70, 76)
    dice.glow:SetPoint("CENTER", 13, -13)
    dice.glow:SetBlendMode("ADD")
    dice.num = dice:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    if dice.num.SetFont then pcall(dice.num.SetFont, dice.num, STANDARD_TEXT_FONT, 26, "OUTLINE") end
    dice.num:SetPoint("CENTER", 13, -13)
    dice:Hide()
    c.dice = dice
    w:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then F.ToggleSmall(c) end end)

    -- the line under it, and the box its rows open in
    local line = CreateFrame("Button", nil, c, "BackdropTemplate")
    line:SetSize(F.LIST_W, F.LINE)
    line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c.line = line
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(16, 16)
    line.icon:SetPoint("LEFT", 4, 0)
    line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.text:SetJustifyH("LEFT")
    line.text:SetWordWrap(false)
    line.tags = line:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    line.tags:SetJustifyH("RIGHT")
    line.share = smallButton(line, "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up", function() return L().ROLL_SHARE end,
        function() if c.drop then R:Share(c.drop) end end)
    line.book = smallButton(line, "Interface\\Icons\\INV_Misc_Book_09", function() return L().ROLL_BOOK end,
        function() if ns.RollBook then ns.RollBook:Toggle() end end)
    line.book:SetPoint("RIGHT", -4, 0)
    line.share:SetPoint("RIGHT", line.book, "LEFT", -4, 0)
    line:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then F.ToggleSmall(c) return end
        local mode = db().details
        if mode == "always" then c.folded = not c.folded
        elseif mode == "click" then c.clickOpen = not c.clickOpen
        else c.folded = not c.folded end
        c.mouseAway = false
    end)
    line:EnableMouseWheel(true)
    line:SetScript("OnMouseWheel", function(_, delta) F.Scroll(c, delta) end)

    local box = CreateFrame("Frame", nil, c, "BackdropTemplate")
    box:SetClipsChildren(true)
    box:SetFrameLevel(line:GetFrameLevel() + 6)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta) F.Scroll(c, delta) end)
    box.inner = CreateFrame("Frame", nil, box)
    box.inner:SetSize(F.LIST_W, 10)
    box.rows = {}
    box.more = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.more:SetPoint("BOTTOMRIGHT", -6, 3)
    c.box = box

    -- a 100 or a 1
    local fx = CreateFrame("Frame", nil, c)
    fx:SetSize(F.LIST_W, 30)
    fx:SetFrameLevel(box:GetFrameLevel() + 6)
    fx.text = fx:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fx.text:SetPoint("CENTER", 10, 0)
    if fx.text.SetFont then pcall(fx.text.SetFont, fx.text, STANDARD_TEXT_FONT, 18, "OUTLINE") end
    fx.icon = fx:CreateTexture(nil, "OVERLAY")
    fx.icon:SetSize(26, 26)
    fx.icon:SetPoint("RIGHT", fx.text, "LEFT", -4, 0)
    fx:Hide()
    c.fx = fx
    c.fxQueue = {}
    return c
end

-- the window's two looks. Modern: the game's own roll window, at its sizes and places. Classic: the old dialog box.
local function layoutWindow(c, classic, gold)
    local w = c.win
    if c.classic == classic and c.gold == gold then return end
    c.classic, c.gold = classic, gold
    local W, H = classic and F.CW or F.W, classic and F.CH or F.H
    w:SetSize(W, H)
    if classic then backdrop(w, true, gold) elseif w.SetBackdrop then w:SetBackdrop(nil) end
    w.plate:SetShown(not classic)
    w.edge:SetShown(not classic)
    w.dragon:SetShown(classic and gold)
    local b = c.buttons
    c.icon:ClearAllPoints(); w.name:ClearAllPoints(); w.info:ClearAllPoints(); w.bar:ClearAllPoints()
    b.need:ClearAllPoints(); b.greed:ClearAllPoints(); b.pass:ClearAllPoints()
    if classic then
        c.icon:SetPoint("TOPLEFT", 16, -16)
        w.name:SetPoint("TOPLEFT", 58, -14)
        w.name:SetSize(W - 58 - 72, 30)
        w.info:SetPoint("TOPLEFT", w.name, "BOTTOMLEFT", 0, 0)
        b.need:SetPoint("TOPRIGHT", w, "TOPRIGHT", -37, -14)
        b.greed:SetPoint("TOP", b.need, "BOTTOM", -2, 2)
        b.pass:SetPoint("TOPRIGHT", w, "TOPRIGHT", -8, -9)
        w.bar:SetPoint("TOPLEFT", w, "TOPLEFT", 16, -60)
        w.bar:SetSize(W - 32 - 72, 10)
        w.bar.edge:SetSize(W - 32 - 72 + 4, 20)
        w.bar.edge:Show()
    else
        c.icon:SetPoint("TOPLEFT", 10, -11)
        w.name:SetPoint("TOPLEFT", 60, -15)
        w.name:SetSize(125, 30)
        w.info:SetPoint("TOPLEFT", 60, -45)
        b.need:SetPoint("TOPLEFT", w, "TOPLEFT", 202, -7)
        b.pass:SetPoint("LEFT", b.need, "RIGHT", 6, 2)
        b.greed:SetPoint("TOP", b.need, "BOTTOM", 0, 5)
        w.bar:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 3, 2)
        w.bar:SetSize(190, 8)
        w.bar.edge:Hide()
    end
    w.info:SetWidth(classic and (W - 58 - 72) or 128)
    for _, btn in pairs(b) do btn:SetSize(classic and 30 or 32, classic and 30 or 32) end
    w.sheen:SetHeight(H)
end

-- What the card shows for a roll --------------------------------------------------------------------------------------

local function choosing(d)
    if d.demo then return not d.done and R.MyPick(d) == nil end
    return d.open and not d.myPick
end
local function rolledFor(d)
    if d.rollID or d.demo then return true end
    for _, p in ipairs(d.players) do if p.kind ~= R.WAITING then return true end end
    return false
end
-- whether the window shows (else only the line)
local function windowShown(d)
    if choosing(d) then return true end
    if d.small then return false end
    if d.reopened then return db().picked == "keep" end
    return db().picked == "keep"
end
-- whether the card shows at all
local function cardShown(d, now)
    if d.gone or not rolledFor(d) then return false end
    if d.inCombat then return false end
    if not choosing(d) and db().picked == "hide" and not d.reopened then return false end
    return true
end
F.CardShown, F.WindowShown = cardShown, windowShown

-- the summary on the line: the winner, or the picks so far
local function summary(d)
    local list, waiting = R.Rows(d)
    if d.done then
        if d.allPassed or not d.winner then return L().ROLL_ALL_PASSED, list, waiting end
        local roll, kind
        for _, p in ipairs(d.players) do if p.winner then roll, kind = p.roll, p.kind end end
        local r, g, b = ccolor(d.winner.class or R.ClassOf(d.winner.name))
        local who = hex(r, g, b) .. d.winner.name .. "|r"
        return inline("check") .. " " .. L().ROLL_WINS:format(who, (kind and R.KindName(kind) or "") .. (roll and (" " .. roll) or "")),
            list, waiting
    end
    local n = { need = 0, greed = 0, pass = 0 }
    for _, p in ipairs(list) do
        local k = p.kind == R.TRANSMOG and "greed" or p.kind
        n[k] = (n[k] or 0) + 1
    end
    local parts = {}
    for _, k in ipairs({ "need", "greed", "pass" }) do
        if n[k] > 0 then parts[#parts + 1] = inline(k, 13) .. " " .. n[k] end
    end
    if #waiting > 0 then parts[#parts + 1] = "|cff999999" .. L().ROLL_CHOOSING:format(#waiting) .. "|r" end
    if #parts == 0 then parts[1] = "|cff999999" .. L().ROLL_NOBODY .. "|r" end
    return table.concat(parts, "   "), list, waiting
end
F.Summary = summary

local function fillRow(r, d, p)
    if p.kind == R.WAITING then
        -- still choosing: the game's question mark of a ready check
        r.kind:SetTexture(FILE.waiting)
        r.kind:SetTexCoord(0, 1, 0, 1)
        r.roll:SetText("")
    else
        art(r.kind, SMALL[p.kind] or SMALL.greed, FILE[p.kind] or FILE.greed)
        local roll = p.roll and tostring(p.roll) or "|cff777777…|r"
        if p.roll == 100 then roll = "|cffffd100100|r" elseif p.roll == 1 then roll = "|cffff4433 1|r" end
        r.roll:SetText(roll)
    end
    r.kind:SetDesaturated(false)
    classIcon(r.cls, p.class)
    local cr, cg, cb = ccolor(p.class)
    local name = F.ShortName(p.name)
    r.fullName, r.wins, r.cr, r.cg, r.cb = p.name or "?", 0, cr, cg, cb
    if db().wins then
        local n = R.WinsBefore(d, p.name)
        r.wins = n
        if n > 0 then name = name .. " |cffaaaaaa" .. n .. "×|r" end
    end
    r.name:SetText(name)
    r.name:SetTextColor(cr, cg, cb)
    r.name:SetAlpha(p.kind == R.PASS and 0.55 or 1)
    r.spec:SetText((db().spec and p.kind == R.NEED) and (p.spec == "off" and L().ROLL_OFFSPEC or L().ROLL_MAINSPEC) or "")
    local upg = p.kind ~= R.PASS and F.UpgradeOf(d, p) or nil
    r.up:SetText(upgradeText(upg))
    r:SetScript("OnUpdate", upg == "wait" and waitDots or nil)
    r.name:SetPoint("RIGHT", r, "RIGHT", -(r.up:GetText() ~= "" and 84 or 44), 0)
    r.hl:SetShown(p.winner and true or false)
    r.isWinner = p.winner
end

-- Fills the card for a roll (not the motion: that is F.Animate)
function F.Fill(c, d, now)
    c.drop = d
    local o = db()
    layoutWindow(c, o.look == "classic", d.bop and true or false)
    local w = c.win
    local q = d.quality or 2
    local r, g, b = qcolor(q)
    w.edge:SetVertexColor(r, g, b)
    c.icon.tex:SetTexture(d.icon or ns.ItemIcon(d.link) or 134400)
    local border = ({ [2] = "loottoast-itemborder-green", [3] = "loottoast-itemborder-blue", [4] = "loottoast-itemborder-purple",
        [5] = "loottoast-itemborder-orange" })[q] or "loottoast-itemborder-gray"
    if hasAtlas(border) then c.icon.border:SetAtlas(border); c.icon.border:Show() else c.icon.border:Hide() end
    c.icon.count:SetText((d.count and d.count > 1) and d.count or "")
    w.name:SetText(itemName(d.link))
    w.name:SetTextColor(r, g, b)
    local info = {}
    if o.boe and d.bop == false then info[#info + 1] = "|cff66ccff" .. L().ROLL_BOE .. "|r" end
    if o.ah then
        local p = F.PriceText(d.link, d.demo and d.samplePrice)
        if p then info[#info + 1] = p end
    end
    w.info:SetText(table.concat(info, "  "))
    -- the buttons while you choose; after, only your pick, faded
    local open = choosing(d)
    for kind, btn in pairs(c.buttons) do
        btn:SetShown(open)
        local can = true
        if kind == "need" and d.canNeed == false then can = false end
        if kind == "greed" and d.canGreed == false then can = false end
        btn:SetEnabled(can)
        btn.tex:SetDesaturated(not can)
        btn.tex:SetAlpha(can and 1 or 0.45)
        btn.why = not can and (kind == "need" and d.whyNeed or d.whyGreed) or nil
    end
    local mine = R.MyPick(d) or d.myPick
    if not open and mine and BIG[mine] then
        art(w.pick, BIG[mine] .. "-up", FILE[mine])
        w.pick:ClearAllPoints()
        w.pick:SetPoint("CENTER", c.buttons[mine == R.TRANSMOG and "greed" or mine] or c.buttons.pass, "CENTER")
        w.pick:SetAlpha(0.55)
        w.pick:Show()
    else
        w.pick:Hide()
    end
    -- the line and the rows
    local text, list, waiting = summary(d)
    c.line.text:SetText(text)
    local alone = not windowShown(d)
    c.line.icon:SetShown(alone)
    if alone then c.line.icon:SetTexture(d.icon or ns.ItemIcon(d.link) or 134400) end
    c.line.text:ClearAllPoints()
    c.line.text:SetPoint("LEFT", alone and 24 or 7, 0)
    local tags = {}
    if alone and o.boe and d.bop == false then tags[#tags + 1] = "|cff66ccff" .. L().ROLL_BOE .. "|r" end
    c.line.tags:SetText(table.concat(tags, " "))
    local canShare = d.done and d.winner and o.share
    c.line.share:SetShown(canShare and true or false)
    c.line.tags:ClearAllPoints()
    c.line.tags:SetPoint("RIGHT", canShare and c.line.share or c.line.book, "LEFT", -4, 0)
    c.line.text:SetPoint("RIGHT", c.line.tags, "LEFT", -4, 0)
    local all = {}
    for _, p in ipairs(list) do all[#all + 1] = p end
    for _, p in ipairs(waiting) do all[#all + 1] = p end
    c.rows = all
    local box = c.box
    for i, p in ipairs(all) do
        box.rows[i] = box.rows[i] or newRow(box)
        fillRow(box.rows[i], d, p)
        -- a 100 or a 1 the first time it shows
        if p.roll and (p.roll == 100 or p.roll == 1) and o.fun then
            d.cheered = d.cheered or {}
            if not d.cheered[p.name] then
                d.cheered[p.name] = true
                table.insert(c.fxQueue, { p = p, t = 0 })
            end
        end
    end
    for i = #all + 1, #box.rows do box.rows[i]:Hide() end
    c.scroll = math.max(0, math.min(c.scroll or 0, #all - F.ROWS))
    local classic = o.look == "classic"
    if c.lineLook ~= tostring(classic) .. q .. tostring(d.bop) then
        c.lineLook = tostring(classic) .. q .. tostring(d.bop)
        for _, f in ipairs({ c.line, box }) do
            if f.SetBackdrop then
                if classic then
                    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                        tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
                    f:SetBackdropColor(0.05, 0.05, 0.06, 0.95)
                    if d.bop then f:SetBackdropBorderColor(1, 0.82, 0.2) else f:SetBackdropBorderColor(0.75, 0.75, 0.8) end
                else
                    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
                    f:SetBackdropColor(0.03, 0.03, 0.04, 0.94)
                    f:SetBackdropBorderColor(r * 0.7, g * 0.7, b * 0.7, 0.8)
                end
            end
        end
    end
    -- your roll came in: the dice tumble on the window (once)
    local myRoll
    for _, p in ipairs(d.players) do if R.IsMe(p) and p.roll then myRoll = p end end
    if myRoll and not d.diceShown and windowShown(d) and motion() then
        d.diceShown = true
        local best = true
        for _, p in ipairs(d.players) do
            if not R.IsMe(p) and p.roll and p.kind == myRoll.kind and p.roll > myRoll.roll then best = false end
        end
        if d.winner then best = R.IsMe(d.winner) end
        c.dice.t, c.dice.value, c.dice.best = 0, myRoll.roll, best
        if not d.preview and not F.GameRolls(d.rollID) and PlaySound and SOUNDKIT then
            local id = best and SOUNDKIT.UI_NEED_ROLL_POSITIVE or SOUNDKIT.UI_NEED_ROLL_NEGATIVE
            if id then pcall(PlaySound, id) end
        end
    end
    -- the winner just known: a flash, and a glow when it is you
    if d.done and not c.sawDone then
        c.sawDone = true
        c.anim.flash = 1
        if d.winner and R.IsMe(d.winner) then c.anim.glow = 1 end
    elseif not d.done then
        c.sawDone = false
    end
    c.fillNow = now
end

function F.Scroll(c, delta)
    local n = c.rows and #c.rows or 0
    if n <= F.ROWS then return end
    c.scroll = math.max(0, math.min(n - F.ROWS, (c.scroll or 0) - delta))
end

-- With "right-click shrinks" on: a window you no longer roll on goes to its line, or comes back
function F.ToggleSmall(c)
    local d = c.drop
    if not d or not db().rightMin or choosing(d) then return end
    d.small = not d.small
    F:Changed()
end

-- Your pick: on real loot the game's roll, on a test roll the made-up one
function F.Pick(c, kind)
    local d = c.drop
    if not d or not choosing(d) then return end
    local btn = c.buttons[kind]
    if btn and not btn:IsEnabled() then return end
    if d.demo then
        if d.preview then d.myPick = kind; d.pickAt = d.t or 0 else R:TestPick(d, kind) end
    elseif d.rollID and RollOnLoot then
        d.myPick = kind
        RollOnLoot(d.rollID, NUM[kind])
    end
    c.anim.press = 1
    F:Changed()
end

-- Motion ------------------------------------------------------------------------------------------------------------
-- Every frame: the card comes in, the window folds to its line and back, the rows unfold, the winner flashes, a 100
-- or a 1 plays, a finished roll fades. Returns the card's height in its parent's units.
local function boxPlace(c, way, winH, winScale, listScale)
    local box, line = c.box, c.line
    box:ClearAllPoints()
    box:SetScale(listScale)
    local showWin = c.anim.win > 0.05
    if way == "above" then
        if showWin then box:SetPoint("BOTTOMLEFT", c.win, "TOPLEFT", 8 * winScale / listScale, 2)
        else box:SetPoint("BOTTOMLEFT", line, "TOPLEFT", 0, 2) end
    elseif way == "left" then
        box:SetPoint("TOPRIGHT", showWin and c.win or line, "TOPLEFT", -4, 0)
    elseif way == "right" then
        -- always at the window's right edge, also once it folded to its (narrower) line: the list stays in place
        if showWin then box:SetPoint("TOPLEFT", c.win, "TOPRIGHT", 4, 0)
        else
            -- in the card's units, divided by the list's scale (the box's own units)
            local x = c.anim.slide * 40 + (c.classic and F.CW or F.W) * winScale + 4
            box:SetPoint("TOPLEFT", c, "TOPLEFT", x / listScale, -(winH - c.anim.win) / listScale)
        end
    else
        box:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, 1)
    end
end

function F.Animate(c, dt, now)
    local d, a, o = c.drop, c.anim, db()
    if not d then return 0 end
    local winScale, listScale = o.scale or 1, o.listScale or 1
    -- coming in from the side, fading in
    a.a = toward(a.a, 1, dt, 9)
    a.slide = toward(a.slide, 0, dt, 9)
    -- the window, or only its line
    a.win = toward(a.win, windowShown(d) and 1 or 0, dt, 10)
    -- leaving: a finished roll after its time
    local leaving = d.leaving
    if leaving then a.fade = toward(a.fade, 0, dt, 1 / F.LEAVE * 3) end
    c:SetAlpha(a.a * a.fade)
    local w = c.win
    w:SetScale(winScale)
    w:SetAlpha(a.win)
    w:SetShown(a.win > 0.01)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", c, "TOPLEFT", a.slide * 40 / winScale, 0)
    local winH = (c.classic and F.CH or F.H) * winScale * a.win
    local lineScale = listScale
    c.line:SetScale(lineScale)
    c.line:ClearAllPoints()
    local inset = (c.classic and 4 or 8) * winScale * a.win
    c.line:SetPoint("TOPLEFT", c, "TOPLEFT", (a.slide * 40 + inset) / lineScale, -(winH - 1 * a.win) / lineScale)
    -- the timer
    if choosing(d) or (not d.done and d.rollEnds) then
        local left, total
        if not d.demo and d.rollID and GetLootRollTimeLeft then
            local ok, ms = pcall(GetLootRollTimeLeft, d.rollID)
            left = ok and type(ms) == "number" and ms / 1000 or nil
        end
        left = left or math.max(0, (d.rollEnds or now) - now)
        total = math.max(0.001, d.rollTime or 60)
        w.bar:SetMinMaxValues(0, total)
        w.bar:SetValue(math.min(total, left))
        w.bar:Show()
    else
        w.bar:Hide()
    end
    -- the sheen sweeps across once as the window comes in
    a.sheen = a.sheen + dt
    if motion() and a.sheen < 0.9 then
        local x = ease(a.sheen / 0.9)
        w.sheen:ClearAllPoints()
        w.sheen:SetPoint("LEFT", w, "LEFT", -120 + x * (w:GetWidth() + 120), 0)
        w.sheen:SetAlpha(0.7 * math.sin(math.pi * math.min(1, a.sheen / 0.9)))
        w.sheen:Show()
    else
        w.sheen:Hide()
    end
    -- your win: a glow that breathes out
    a.glow = math.max(0, a.glow - dt / 2.2)
    w.glow:SetAlpha(motion() and math.sin(a.glow * math.pi) * 0.9 or 0)
    -- the rows: open on hover / click / always
    local mode = o.details
    local over = c.line:IsMouseOver() or (w:IsShown() and w:IsMouseOver()) or (c.box:IsShown() and c.box:IsMouseOver())
    if not over then c.mouseAway = true end
    local want
    if mode == "always" then want = not c.folded
    elseif mode == "click" then want = c.clickOpen
    else
        if not over and c.folded then c.folded = false end
        want = over and not c.folded
    end
    if not c.rows or #c.rows == 0 then want = false end
    a.unfold = toward(a.unfold, want and 1 or 0, dt, 12)
    local way = o.opens or "below"
    local n = c.rows and #c.rows or 0
    local shown = math.min(n, F.ROWS)
    local fullH = shown * F.ROW + 8
    local box = c.box
    if a.unfold > 0.01 then
        boxPlace(c, way, winH, winScale, listScale)
        local u = ease(a.unfold)
        if way == "left" or way == "right" then box:SetSize(math.max(1, F.LIST_W * u), fullH)
        else box:SetSize(F.LIST_W, math.max(1, fullH * u)) end
        box:Show()
        box.inner:ClearAllPoints()
        if way == "left" then box.inner:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
        elseif way == "above" then box.inner:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
        else box.inner:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0) end
        box.inner:SetSize(F.LIST_W, fullH)
        local off = c.scroll or 0
        for i, r in ipairs(box.rows) do
            local vis = i <= n and i > off and i <= off + F.ROWS
            r:SetShown(vis)
            if vis then
                local k = i - off
                r:ClearAllPoints()
                -- each row slides in a little after the one before it
                local lag = math.max(0, math.min(1, u * 1.6 - (k - 1) * 0.12))
                r:SetPoint("TOPLEFT", box.inner, "TOPLEFT", 4 + (1 - lag) * 10, -4 - (k - 1) * F.ROW)
                local pulse = (r.isWinner and a.flash > 0) and (0.18 + 0.5 * a.flash) or 0.18
                r.hl:SetAlpha(r.isWinner and (pulse / 0.18) or 1)
                r:SetAlpha(lag)
            end
        end
        box.more:SetText(n > F.ROWS and string.format("%d–%d / %d", off + 1, off + shown, n) or "")
    else
        box:Hide()
    end
    a.flash = math.max(0, a.flash - dt / 1.2)
    if a.flash > 0 and c.line.SetBackdropBorderColor and not c.classic then
        local f = a.flash
        c.line:SetBackdropBorderColor(0.6 + 0.4 * f, 0.55 + 0.35 * f, 0.2, 0.8)
    end
    F.PlayFx(c, dt)
    F.PlayDice(c, dt)
    -- an open list above or below takes room in the stack: the cards next to it make way (see Tick)
    local open = a.unfold > 0.01 and fullH * ease(a.unfold) * listScale or 0
    local cardH = winH + F.LINE * listScale
    c.roomAbove = way == "above" and open or 0
    c.roomBelow = way == "below" and open or 0
    -- beside the card a list hangs down past a card folded to its line: that part takes room too
    if way == "left" or way == "right" then c.roomBelow = math.max(0, open - cardH) end
    return cardH
end

-- One picture of an atlas laid out as a grid of frames (the game's flip books)
local function flip(tex, atlas, cols, rows, k)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    if not info or not (info.file or info.filename) then tex:Hide() return end
    tex:SetTexture(info.file or info.filename)
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local col, row = k % cols, math.floor(k / cols)
    local w, h = (r - l) / cols, (b - t) / rows
    tex:SetTexCoord(l + col * w, l + (col + 1) * w, t + row * h, t + (row + 1) * h)
    tex:Show()
end
F.DICE_T, F.GLOW_T, F.NUM_T = 1.47, 1.67, 5

-- your roll, as the game shows it: the dice tumble (44 pictures), then your number with a glow; it stays a while
function F.PlayDice(c, dt)
    local dc = c.dice
    if not dc.t then dc:Hide() return end
    dc.t = dc.t + dt
    local t = dc.t
    if t >= F.NUM_T or not c.win:IsShown() then dc.t = nil; dc:Hide() return end
    dc:Show()
    if t < F.DICE_T then
        flip(dc.roll, "lootroll-animdice", 5, 9, math.min(43, math.floor(t / F.DICE_T * 44)))
        dc.glow:Hide()
        dc.num:SetText("")
    else
        dc.roll:Hide()
        local g = t - F.DICE_T
        if g < F.GLOW_T then
            flip(dc.glow, "lootroll-animdiceglow", 5, 10, math.min(49, math.floor(g / F.GLOW_T * 50)))
            dc.glow:SetAlpha(1)
        elseif g < F.GLOW_T + 0.27 then
            dc.glow:SetAlpha(1 - (g - F.GLOW_T) / 0.27)
        else
            dc.glow:Hide()
        end
        dc.num:SetText(tostring(dc.value or ""))
        if dc.best then dc.num:SetTextColor(0.1, 1, 0.1) else dc.num:SetTextColor(1, 0.13, 0.13) end
        dc.num:SetAlpha(t > F.NUM_T - 0.5 and (F.NUM_T - t) / 0.5 or 1)
    end
    -- the picked button steps aside while the dice play
    c.win.pick:SetShown(false)
end

-- 100: gold, a spinning star, floats up while it fades. 1: red, a skull, shakes and sinks.
function F.PlayFx(c, dt)
    local fx, q = c.fx, c.fxQueue
    local cur = q[1]
    if not cur or not db().fun then fx:Hide(); if cur then table.remove(q, 1) end return end
    cur.t = cur.t + dt
    local T = 1.8
    local t = cur.t / T
    if t >= 1 or not motion() then
        table.remove(q, 1)
        fx:Hide()
        return
    end
    local top = cur.p.roll == 100
    if not cur.started then
        cur.started = true
        fx.text:SetText(L()[top and "ROLL_FX_TOP" or "ROLL_FX_LOW"]:format(cur.p.name or "?"))
        if top then
            fx.text:SetTextColor(1, 0.82, 0.15)
            fx.icon:SetTexture("Interface\\Cooldown\\star4")
            fx.icon:SetBlendMode("ADD")
            fx.icon:SetVertexColor(1, 0.85, 0.3)
        else
            fx.text:SetTextColor(1, 0.25, 0.2)
            fx.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
            fx.icon:SetBlendMode("BLEND")
            fx.icon:SetVertexColor(1, 1, 1)
        end
    end
    fx:ClearAllPoints()
    local y, x, s, alpha
    if top then
        -- pops out big, settles, rises
        s = t < 0.15 and (0.6 + 2.6 * t / 0.15 * 0.25) or 1.25 - 0.25 * math.min(1, (t - 0.15) / 0.2)
        y = 18 + 30 * ease(t)
        x = 0
        alpha = t < 0.7 and 1 or (1 - (t - 0.7) / 0.3)
        if fx.icon.SetRotation then fx.icon:SetRotation(t * 6) end
    else
        -- shakes, then sinks away
        s = 1.1
        x = t < 0.45 and math.sin(t * 70) * 6 * (1 - t / 0.45) or 0
        y = 10 - (t > 0.45 and 26 * ease((t - 0.45) / 0.55) or 0)
        alpha = t < 0.6 and 1 or (1 - (t - 0.6) / 0.4)
        if fx.icon.SetRotation then fx.icon:SetRotation(0) end
    end
    fx:SetPoint("BOTTOM", c.line, "TOP", x, y)
    fx:SetScale(math.max(0.3, s * (db().listScale or 1)))
    fx:SetAlpha(math.max(0, alpha))
    fx:Show()
end

-- The stack ----------------------------------------------------------------------------------------------------------

local function stack()
    if F.stack then return F.stack end
    local s = CreateFrame("Frame", "ForeverQoLPanelRolls", UIParent)
    s:SetSize(F.W, F.H + F.LINE)
    s:SetFrameStrata("HIGH")
    s:SetClampedToScreen(true)
    s:SetScript("OnUpdate", function(_, dt) F:Tick(dt) end)
    s:Hide()
    F.stack = s
    if ns.Mover and ns.Mover.Register then
        ns.Mover:Register(s, { id = "rolls", label = function() return L().SEC_ROLLS end,
            save = function(x, y) db().pos = { x, y }; db().spot = "free"; F:Place() end,
            reset = function() db().pos = nil; db().spot = "loot"; F:Place() end,
            page = "SEC_ROLLS" })
    end
    F:Place()
    return s
end
-- Edit Mode: the stack shows (empty) so it can be dragged, also before the first roll of the session and while it sits
-- where the game shows its windows (dragged, it is placed freely from then on)
function F:SetMoving(on)
    self.moving = on and true or false
    if on then stack():Show() else self:Changed() end
end

-- where the stack sits: where the game shows its roll windows, or where you moved it. In the lower half of the screen
-- the stack grows upward, in the upper half downward.
function F:Place()
    local s = self.stack
    if not s then return end
    s:ClearAllPoints()
    local p = db().spot == "free" and db().pos
    if type(p) == "table" and p[1] and p[2] then
        s:SetPoint("CENTER", UIParent, "CENTER", p[1], p[2])
        self.up = p[2] < 0
    else
        s:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 160)
        self.up = true
    end
end

local function cardFor(d)
    local c = F.byDrop[d]
    if c then return c end
    c = table.remove(F.free) or F.NewCard(stack())
    c.drop, c.folded, c.clickOpen, c.scroll, c.sawDone, c.lineLook = d, nil, nil, 0, nil, nil
    c.fxQueue = {}
    c.anim = { a = 0, slide = 1, win = windowShown(d) and 1 or 0, unfold = 0, fade = 1, flash = 0, sheen = 0, glow = 0 }
    c.y = nil
    c:Show()
    F.byDrop[d] = c
    return c
end
local function release(d)
    local c = F.byDrop[d]
    if not c then return end
    F.byDrop[d] = nil
    c.drop = nil
    c:Hide()
    table.insert(F.free, c)
end

-- something changed: cards for the rolls that show, filled anew
function F:Changed()
    if not (ns.db and db().enabled) then
        for d in pairs(self.byDrop) do release(d) end
        if self.stack then self.stack:Hide() end
        return
    end
    local now = R.Now()
    local seen = {}
    for _, d in ipairs(R.drops) do
        if cardShown(d, now) then
            seen[d] = true
            local c = cardFor(d)
            F.Fill(c, d, now)
        end
    end
    for d in pairs(self.byDrop) do if not seen[d] then release(d) end end
    local any = next(self.byDrop) ~= nil
    for _, d in ipairs(R.drops) do if d.demo and not d.done then any = true end end
    if ns.Mover and ns.Mover.active then any = true end
    if any then stack():Show() elseif self.stack then self.stack:Hide() end
end

-- every frame while something shows
function F:Tick(dt)
    local now = R.Now()
    R:TestTick(dt)
    self.refill = (self.refill or 0) + dt
    local o = db()
    local combat = o.combatWait and InCombatLockdown and InCombatLockdown()
    local changed
    for _, d in ipairs(R.drops) do
        -- hidden in combat, back after it or with little time left
        local hide = combat and not d.demo and d.open and ((d.rollEnds or 0) - now) > F.COMBAT_LEFT or false
        if (d.inCombat or false) ~= hide then d.inCombat = hide; changed = true end
        -- a finished roll: stays its time, then fades and goes
        if d.done and not d.leaving and now - (d.doneAt or now) >= (o.linger or 10) and not choosing(d) then
            d.leaving, d.leaveAt = true, now
        end
        if d.leaving and now - d.leaveAt >= F.LEAVE then d.gone = true; changed = true end
    end
    if changed or self.refill > 0.5 then
        self.refill = 0
        if R:Prune() then changed = true end
        self:Changed()
    end
    -- the stack, oldest first; places glide when one leaves
    local order = {}
    for d, c in pairs(self.byDrop) do order[#order + 1] = c end
    table.sort(order, function(x, y) return x.drop.born < y.drop.born or (x.drop.born == y.drop.born and x.drop.id < y.drop.id) end)
    local y = 0
    for _, c in ipairs(order) do
        local h = F.Animate(c, dt, now)
        c:SetSize(math.max(F.W * (o.scale or 1), F.LIST_W * (o.listScale or 1)), math.max(1, h))
        -- room for an open list on the side the stack grows to (before the card) and on the other side (after it)
        local before = self.up and (c.roomBelow or 0) or (c.roomAbove or 0)
        local after = self.up and (c.roomAbove or 0) or (c.roomBelow or 0)
        c.y = c.y and toward(c.y, y + before, dt, 10) or (y + before)
        c:ClearAllPoints()
        if self.up then c:SetPoint("BOTTOMLEFT", self.stack, "BOTTOMLEFT", 0, c.y)
        else c:SetPoint("TOPLEFT", self.stack, "TOPLEFT", 0, -c.y) end
        y = y + (before + h + after) * c.anim.fade + F.GAP
    end
    if self.inspectAt == nil or now - self.inspectAt > 1.5 then
        self.inspectAt = now
        if rating() then self:InspectNext() end
    end
end

-- Show last rolls: the recent finished ones come back for their time
function F:ShowLast()
    local now = R.Now()
    if #R.recent == 0 then R.Say(L().ROLL_NONE_YET) return end
    for _, d in ipairs(R.recent) do
        d.gone, d.leaving, d.reopened, d.doneAt = nil, nil, true, now
        local there
        for _, x in ipairs(R.drops) do if x == d then there = true end end
        if not there then table.insert(R.drops, d) end
        local c = F.byDrop[d]
        if c then c.anim.fade = 1 end
    end
    table.sort(R.drops, function(a, b) return a.born < b.born end)
    self:Changed()
end

-- full lists on / off (a key)
function F:ToggleLists()
    local o = db()
    if o.details == "always" then o.details = o.detailsBefore or "hover" else o.detailsBefore = o.details; o.details = "always" end
    for _, c in pairs(self.byDrop) do c.folded = nil end
    self:Changed()
    if ns.Options and ns.Options.frame and ns.Options.frame:IsShown() then ns.Options:Render(true) end
end

-- The game's own windows ---------------------------------------------------------------------------------------------
-- While this is on, the game's Need / Greed windows are invisible and let every click through; ours take their place
-- (and their buttons roll the same way the game's do). They are not closed: the game takes a roll out of its container
-- (GroupLootContainer) only from a window that is open when the roll ends. Closed early, each roll stayed in there, and
-- the container, an invisible button over the lower middle of the screen, grew with every roll and took the clicks.
local function gameFrames()
    local out = {}
    for i = 1, 8 do
        local f = rawget(_G, "GroupLootFrame" .. i)
        if f then out[#out + 1] = f end
    end
    return out
end
-- one of the game's windows seen and clickable, or neither
local function quiet(f, on)
    f:SetAlpha(on and 0 or 1)
    f:EnableMouse(not on)
    if f.IconFrame then f.IconFrame:EnableMouse(not on) end
    local box = f.LootButtonContainer
    for _, b in ipairs(box and box.LootButtons or {}) do b:EnableMouse(not on) end
end
function F:TakeOver(on)
    on = on and true or false
    if self.took == on then return end
    -- nothing of the game's touched while ours were never on
    if self.took == nil and not on then self.took = false return end
    self.took = on
    local up = UIParent
    for _, f in ipairs(gameFrames()) do
        if not f.fqpHooked and f.HookScript then
            f.fqpHooked = true
            f:HookScript("OnShow", function(self) if F.took then quiet(self, true) end end)
        end
        quiet(f, on)
    end
    -- the container has nothing to click itself
    local box = rawget(_G, "GroupLootContainer")
    if box and box.EnableMouse then box:EnableMouse(not on) end
    -- Older clients hand the event to UIParent: switched off there. Newer ones (Forever too) route it through the
    -- game's own event dispatcher, which addon code must not touch.
    if on then
        if up.IsEventRegistered and up:IsEventRegistered("START_LOOT_ROLL") then
            up:UnregisterEvent("START_LOOT_ROLL")
            self.unhooked = true
        end
    elseif self.unhooked then
        up:RegisterEvent("START_LOOT_ROLL")
        self.unhooked = nil
        -- the rolls still open come back in the game's windows (elsewhere they are there already, only unseen)
        local open = rawget(_G, "GroupLootContainer_AddRoll") or rawget(_G, "GroupLootFrame_OpenNewFrame")
        if open and GetActiveLootRollIDs then
            local ok, ids = pcall(GetActiveLootRollIDs)
            for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
                pcall(open, id, GetLootRollTimeLeft(id))
            end
        end
    end
end
-- the game's unseen window plays the sound of your need roll itself
function F.GameRolls(id)
    for _, f in ipairs(gameFrames()) do
        if id and f:IsShown() and f.rollID == id and f.NeedRollAnim and f.NeedRollAnim:IsShown() then return true end
    end
    return false
end

-- what the game says about a roll that our window needs: can you need / greed on it, and why not
function F.ReadRoll(d)
    if d.demo or not d.rollID or not GetLootRollItemInfo then return end
    local ok, _, _, count, quality, bop, canNeed, canGreed, _, whyNeed, whyGreed = pcall(GetLootRollItemInfo, d.rollID)
    if not ok then return end
    d.count = R.readable(count)
    if R.readable(quality) then d.quality = quality end
    d.canNeed, d.canGreed = R.readable(canNeed) ~= false, R.readable(canGreed) ~= false
    local function why(n) n = R.readable(n); return n and n > 0 and rawget(_G, "LOOT_ROLL_INELIGIBLE_REASON" .. n) or nil end
    d.whyNeed, d.whyGreed = why(whyNeed), why(whyGreed)
end

function F:Apply()
    local o = db()
    self:TakeOver(o.enabled)
    self:Place()
    self:Changed()
end

ns.OnLogin(function()
    local orig = R.OnStartRoll
    R.OnStartRoll = function(self, id, ms)
        orig(self, id, ms)
        for _, d in ipairs(R.drops) do if d.rollID == R.readable(id) then F.ReadRoll(d) end end
        F:Changed()
    end
    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "INSPECT_READY")
    pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
    pcall(ev.RegisterEvent, ev, "UNIT_INVENTORY_CHANGED")
    ev:SetScript("OnEvent", function(_, e, arg)
        if e == "INSPECT_READY" then F:InspectReady(arg)
        elseif e == "UNIT_INVENTORY_CHANGED" then F:Forget(arg)
        else F:Changed() end
    end)
    F:Apply()
end)

-- The preview -------------------------------------------------------------------------------------------------------
-- A made-up roll on a loop, in your settings: the window comes in, the group picks, you pick Greed, what "after you
-- pick" does, the dice fall (one of them a 100), the winner. Pointing at it opens the list as on real loot.
F.PV_LOOP, F.PREVIEW_H = 13, 230
local PV = {
    { "Brakka", "WARRIOR", "need", "main", 1.4, 64 }, { "Elowen", "DRUID", "greed", nil, 2.0, 41 },
    { "Mira", "MAGE", "greed", nil, 2.6, 100 }, { "Sylas", "ROGUE", "pass", nil, 3.1 },
}
local function pvDrop(t)
    local me = R.MyName() or "You"
    local d = { id = -1, born = 0, demo = true, preview = true, t = t, link = nil, quality = 3, bop = false,
        icon = "Interface\\Icons\\INV_Misc_Cape_02", rollTime = 8, rollEnds = 8, players = {} }
    d.link = "|cff0070dd|Hitem:6448::::::::|h[" .. L().ROLL_TEST_ITEM .. "]|h|r"
    local mine = t >= 4 and "greed" or nil
    d.players[1] = { name = me, class = select(2, UnitClass("player")), kind = mine or R.WAITING, isSelf = true }
    d.myPick = mine
    for _, p in ipairs(PV) do
        local picked = t >= p[5]
        d.players[#d.players + 1] = { name = p[1], class = p[2], kind = picked and p[3] or R.WAITING, spec = p[4] }
    end
    if t >= 5.5 then
        d.players[1].roll = 37
        for i, p in ipairs(PV) do if p[6] then d.players[i + 1].roll = p[6] end end
    end
    -- an example price, and the percentages coming in one by one (dots while they are read)
    d.samplePrice = 4250
    local function after(at, v) return t >= at and v or "wait" end
    d.upg = { [me] = 12, Brakka = after(1.0, -27), Elowen = after(1.8, math.huge), Mira = after(2.6, "no"),
        Sylas = after(3.4, 117) }
    if t >= 6.8 then
        d.players[2].winner = true
        d.winner = { name = "Brakka", class = "WARRIOR" }
        d.done, d.doneAt = true, 6.8
    end
    return d
end
F.PreviewDrop = pvDrop

function F.MakePreview(parent)
    local v = CreateFrame("Frame", nil, parent)
    v:SetSize(320, F.PREVIEW_H)
    v.card = F.NewCard(v)
    v.t = 0
    v.cheered = {}
    v:SetScript("OnUpdate", function(self, dt) F.DrawPreview(self, dt) end)
    return v
end
-- the room the preview needs: the window, and beside it a list that opens left or right
F.PV_PAD = 8
local function pvSizes()
    local o = db()
    local win, list = F.W * (o.scale or 1), F.LIST_W * (o.listScale or 1)
    local side = o.opens == "left" or o.opens == "right"
    return win, list, side
end
function F.PreviewWidth()
    local win, list, side = pvSizes()
    if side then return F.PV_PAD + list + 4 + win + F.PV_PAD end
    return F.PV_PAD + math.max(win, list) + F.PV_PAD
end
function F.FillPreview(v, width)
    v:SetWidth(width or 320)
    v.t = v.t or 0
    F.DrawPreview(v, 0)
    return F.PREVIEW_H
end
function F.DrawPreview(v, dt)
    v.t = (v.t or 0) + dt
    if v.t >= F.PV_LOOP then
        v.t = 0
        v.cheered = {}
        v.card.anim = { a = 0, slide = 1, win = 1, unfold = 0, fade = 1, flash = 0, sheen = 0, glow = 0 }
        v.card.fxQueue = {}
    end
    local d = pvDrop(v.t)
    d.cheered = v.cheered
    -- the end of the loop: the roll fades as it would after its time
    if v.t > F.PV_LOOP - 1 then d.leaving = true end
    -- "hide" after you pick: the window goes at once
    if db().picked == "hide" and d.myPick then d.leaving = true end
    local c = v.card
    F.Fill(c, d, v.t)
    local h = F.Animate(c, dt, v.t)
    c:SetSize(F.W * (db().scale or 1), math.max(1, h))
    c:ClearAllPoints()
    -- room above for a list that opens upward, the rows below otherwise
    local top = db().opens == "above" and 110 or 22
    local _, list = pvSizes()
    c:SetPoint("TOPLEFT", v, "TOPLEFT", F.PV_PAD + (db().opens == "left" and list + 4 or 0), -top)
    v.state = { t = v.t, window = c.win:IsShown(), winner = d.winner and d.winner.name, rows = c.rows and #c.rows or 0 }
end
