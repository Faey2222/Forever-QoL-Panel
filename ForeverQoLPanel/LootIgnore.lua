local _, ns = ...

-- Ignored loot (part of the loot optimizer):
--  * A list of items (by name or item id; or shift-click an item in the bags while the options show the list).
--  * With auto loot, an ignored item stays on the corpse (default) - or it is picked up and a window offers to delete
--    it: only what was just looted (what the bags hold more of it than before), never what you had. The game lets an
--    addon delete only on a click of the player, so the window's button does it.
--    The game loots by itself when its auto loot is on, so while the list holds anything the addon does the auto
--    looting: the game's setting and its auto loot key are switched off and kept (skipUserAuto, skipUserMod); with
--    the list empty, the addon switched off or at logout they are put back.
--  * A button on the bags (the game's and Baganator's) opens the list.
--  * Who may loot a dead enemy: below its tooltip - the game's own "Loot: name" line, else what the members with this
--    addon tell (each its own; the game tells nobody about the others).
local LI = {}
ns.LootIgnore = LI

local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })
local function db() return ns.db.lootopt end
local function plain(v) if v == nil or ns.Secret(v) then return nil end return v end
local CC = C_Container

local function itemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end
local function lower(s) return type(s) == "string" and s:lower() or nil end
-- (Forever only has the C_Item variant)
local function itemInfo(x)
    local f = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
    if not f then return nil end
    return f(x)
end

-- The list ---------------------------------------------------------------------------------------------------------

function LI.On() local d = db(); return d.enabled ~= false and d.skipOn ~= false end
function LI.Active() return LI.On() and next(db().skip or {}) ~= nil end

local function nameOf(id)
    local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if not n then n = itemInfo(id) end
    if not n and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return plain(n)
end

-- text: an item id, an item link, or a name. Returns true and the item's name, or false and why not.
function LI:Add(text)
    local d = db()
    d.skip = d.skip or {}
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return false, "empty" end
    local id = tonumber(text) or itemID(text)
    local name
    if id then
        name = text:match("%[(.-)%]") or nameOf(id)
    else
        name = text
        local n, link = itemInfo(name)
        if plain(link) then id, name = itemID(link), plain(n) or name end
    end
    local key = id and ("i" .. id) or ("n" .. lower(name))
    if d.skip[key] then return false, "exists" end
    -- the same item kept by name before: now by its id
    if id and name and d.skip["n" .. lower(name)] then d.skip["n" .. lower(name)] = nil end
    d.skip[key] = { id = id, name = name }
    self:SyncAuto()
    return true, name or ("#" .. id)
end

function LI:Remove(key)
    if db().skip then db().skip[key] = nil end
    self:SyncAuto()
end

-- the list sorted by name: { { key, id, name, icon }, ... }
function LI.List()
    local out = {}
    for key, e in pairs(db().skip or {}) do
        if e.id and not e.name then e.name = nameOf(e.id) end
        local icon = e.id and C_Item and C_Item.GetItemIconByID and plain(C_Item.GetItemIconByID(e.id))
        out[#out + 1] = { key = key, id = e.id, name = e.name or ("#" .. tostring(e.id)), icon = icon or 134400 }
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

function LI.Matches(link, name)
    local d = db().skip or {}
    local id = itemID(link)
    if id and d["i" .. id] then return true end
    local n = lower(name)
    if n and d["n" .. n] then return true end
    -- an entry by id whose name is known matches the name too (a loot slot without a link)
    if n then
        for _, e in pairs(d) do if e.name and e.name:lower() == n then return true end end
    end
    return false
end

-- Taking over auto loot ----------------------------------------------------------------------------------------------

local function cvarAuto() return GetCVarBool and GetCVarBool("autoLootDefault") and true or false end
local function setCvar(on)
    LI.settingCVar = true
    LI.setAt = GetTime()
    pcall(SetCVar, "autoLootDefault", on and "1" or "0")
    LI.settingCVar = false
end

-- The game's "auto loot key" (Shift) turns its auto loot round: with its auto loot off meanwhile, Shift would make the
-- game loot everything itself. So the key is taken over too (set to none meanwhile, kept in skipUserMod, given back
-- like the setting) and the addon reads it itself.
local function modNow() return GetModifiedClick and GetModifiedClick("AUTOLOOTTOGGLE") or nil end
local function setMod(v)
    if not (SetModifiedClick and v) or (InCombatLockdown and InCombatLockdown()) then return false end
    return pcall(SetModifiedClick, "AUTOLOOTTOGGLE", v)
end
-- the player's key held down ("SHIFT", "CTRL", "ALT-CTRL", ...)
function LI.ToggleDown()
    local m = db().skipUserMod or modNow()
    if not m or m == "NONE" then return false end
    for part in tostring(m):gmatch("[^%-]+") do
        local down = (part == "SHIFT" and IsShiftKeyDown and IsShiftKeyDown()) or (part == "CTRL" and IsControlKeyDown and IsControlKeyDown())
            or (part == "ALT" and IsAltKeyDown and IsAltKeyDown())
        if not down then return false end
    end
    return true
end

-- the game's auto loot as the player wants it (kept while the addon loots in its place)
function LI.UserAuto()
    local d = db()
    if d.skipUserAuto ~= nil then return d.skipUserAuto end
    return cvarAuto()
end

-- the list holds something: the addon loots; otherwise the game's own setting back
function LI:SyncAuto()
    local d = db()
    if LI.Active() then
        if d.skipUserAuto == nil then d.skipUserAuto = cvarAuto() end
        if cvarAuto() then setCvar(false) end
        local m = modNow()
        if d.skipUserMod == nil and m and m ~= "NONE" then
            if setMod("NONE") then d.skipUserMod = m end
        elseif d.skipUserMod and m ~= "NONE" then
            setMod("NONE")
        end
        ns.Debug.Set("lootIgnoreSync", { at = date("%H:%M:%S"), user = d.skipUserAuto, cvar = cvarAuto() })
    else
        if d.skipUserAuto ~= nil then
            setCvar(d.skipUserAuto)
            d.skipUserAuto = nil
        end
        if d.skipUserMod and setMod(d.skipUserMod) then d.skipUserMod = nil end
    end
end

-- the player changed the game's auto loot while the addon looks after it: that is the new wish
function LI:CVarChanged(name)
    if LI.settingCVar or not (name == "autoLootDefault" or name == "AUTO_LOOT_DEFAULT_TEXT") then return end
    local d = db()
    if d.skipUserAuto == nil then return end
    -- (the note of our own switching off can come a moment later: not a wish of the player)
    if not cvarAuto() and (LI.setAt or 0) > GetTime() - 2 then return end
    d.skipUserAuto = cvarAuto()
    if cvarAuto() then setCvar(false) end
end

-- free slots in the normal bags
local function freeSlots()
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        if CC and CC.GetContainerNumFreeSlots then
            local free, family = CC.GetContainerNumFreeSlots(bag)
            if (plain(family) or 0) == 0 then n = n + (plain(free) or 0) end
        end
    end
    return n
end

-- where an item lies in the bags now: { ["bag:slot"] = count }
local function slotsOf(id)
    local out = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for s = 1, (CC and CC.GetContainerNumSlots and plain(CC.GetContainerNumSlots(bag)) or 0) do
            local it = CC.GetContainerItemInfo and CC.GetContainerItemInfo(bag, s)
            if it and plain(it.itemID) == id then out[bag .. ":" .. s] = plain(it.stackCount) or 1 end
        end
    end
    return out
end

LI.pending = {}

-- debug: the last steps as a list (lootIgnoreLog), newest last
function LI.Log(text)
    if not (ns.db and ns.db.debug) then return end
    local l = ns.db.debug.lootIgnoreLog or {}
    ns.db.debug.lootIgnoreLog = l
    l[#l + 1] = date("%H:%M:%S") .. " " .. text
    while #l > 25 do table.remove(l, 1) end
end

-- how many of an item the bags hold
local function totalOf(id)
    local n = 0
    for _, c in pairs(slotsOf(id)) do n = n + c end
    return n
end

-- the loot is ready: everything but the ignored (picked up to be deleted, if so chosen and there is room)
function LI:Loot(gameAuto)
    if not LI.Active() then return false end
    -- the game's auto loot came back on (its settings loaded after ours, another addon): off again for the next corpse
    local cvar = cvarAuto()
    if cvar then
        if db().skipUserAuto == nil then db().skipUserAuto = true end
        setCvar(false)
    end
    local want = LI.UserAuto()
    if LI.ToggleDown() or (IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE")) then want = not want end
    if not want then
        -- looting by hand: the player decides (the addon only stands aside)
        ns.Debug.Set("lootIgnore", { at = date("%H:%M:%S"), byHand = true, cvar = cvar, gameAuto = gameAuto and true or false })
        LI.Log("loot by hand (user=" .. tostring(LI.UserAuto()) .. " key=" .. tostring(db().skipUserMod or modNow()) .. " down=" .. tostring(LI.ToggleDown())
            .. " shift=" .. tostring(IsShiftKeyDown and IsShiftKeyDown()) .. ")")
        return true
    end
    if (self.lastLoot or 0) > GetTime() - 0.3 then return true end
    self.lastLoot = GetTime()
    local delete = db().skipMode == "delete" and not self.deleteBlocked
    local room = freeSlots()
    local left, seen = 0, {}
    for i = (plain(GetNumLootItems()) or 0), 1, -1 do
        local link = plain(GetLootSlotLink and GetLootSlotLink(i))
        local _, name = nil, nil
        if GetLootSlotInfo then _, name = GetLootSlotInfo(i) end
        name = plain(name)
        if (link or name) and LI.Matches(link, name) then
            local id = itemID(link)
            if delete and id and room > 0 then
                LI.pending[id] = { at = GetTime(), before = totalOf(id), name = name, link = link }
                LI.Log("picked up to delete: " .. id .. " " .. tostring(name) .. " (had " .. LI.pending[id].before .. ")")
                room = room - 1
                LootSlot(i)
            else
                left = left + 1
            end
            seen[#seen + 1] = (name or link or "?") .. (delete and " (delete)" or " (left)")
        else
            LootSlot(i)
        end
    end
    ns.Debug.Set("lootIgnore", { at = date("%H:%M:%S"), ignored = seen, left = left, mode = db().skipMode or "leave",
        cvar = cvar, gameAuto = gameAuto and true or false, want = want })
    -- only ignored items are left: the window closes, they stay on the corpse
    if left > 0 and C_Timer then C_Timer.After(0.15, function() if CloseLoot then CloseLoot() end end) end
    return true
end

-- Deleting needs a click of the player (the game blocks it otherwise): after looting, what came in of an item to
-- delete is noted (a new stack whole, on an old stack only what was added) and a button offers to delete it. Each click
-- deletes one noted stack (one item on the cursor at a time).
LI.toDelete = {}     -- { { id, bag, slot, count, name }, ... }

function LI:DeleteLooted(tries)
    tries = tries or 0
    for id, p in pairs(self.pending) do
        local now, locked = 0, false
        for where, count in pairs(slotsOf(id)) do
            now = now + count
            local bag, sl = where:match("(%d+):(%d+)")
            local it = CC.GetContainerItemInfo(tonumber(bag), tonumber(sl))
            if it and plain(it.isLocked) then locked = true end
        end
        local added = now - p.before
        if locked then
            -- still moving in: looked at again in a moment
        elseif added > 0 then
            -- what came in: noted to be deleted (merged with what is noted of it already)
            local e
            for _, x in ipairs(self.toDelete) do if x.id == id then e = x end end
            if e then e.count = e.count + added
            else self.toDelete[#self.toDelete + 1] = { id = id, count = added, name = p.name, link = p.link } end
            self.pending[id] = nil
            LI.Log("in the bags: " .. id .. " +" .. added)
        elseif GetTime() - p.at > 30 then
            self.pending[id] = nil
            LI.Log("never came: " .. id)
        end
    end
    -- something still on its way: again shortly
    if next(self.pending) and tries < 40 and C_Timer and not self.retrying then
        self.retrying = true
        C_Timer.After(0.25, function()
            LI.retrying = false
            ns.Debug.Call("LootIgnore", LI.DeleteLooted, LI, tries + 1)
        end)
    end
    self:DeleteButton()
end

-- deletes the first noted stack (called from the button's click only)
function LI:DeleteOne()
    local e = self.toDelete[1]
    if not e then return self:DeleteButton() end
    -- the stack to take from: one holding at least what is to go (split off), else the biggest
    local bag, slot, have
    local function better(count)
        if not have then return true end
        local enough, hadEnough = count >= e.count, have >= e.count
        if enough ~= hadEnough then return enough end
        if enough then return count < have end   -- the smallest stack that holds it
        return count > have                       -- else the biggest
    end
    for where, count in pairs(slotsOf(e.id)) do
        if better(count) then
            bag, slot = where:match("(%d+):(%d+)")
            bag, slot, have = tonumber(bag), tonumber(slot), count
        end
    end
    if not have then table.remove(self.toDelete, 1); return self:DeleteButton() end
    local n = math.min(e.count, have)
    e.bag, e.slot = bag, slot
    if ClearCursor then ClearCursor() end
    if n >= have then
        CC.PickupContainerItem(e.bag, e.slot)
    elseif CC.SplitContainerItem then
        CC.SplitContainerItem(e.bag, e.slot, n)
    end
    local ok = false
    if CursorHasItem and CursorHasItem() then
        self.deleting = true
        ok = pcall(DeleteCursorItem)
        self.deleting = false
        if CursorHasItem() then ClearCursor(); ok = false end
    end
    ns.Debug.Set("lootIgnoreDelete", { id = e.id, count = n, ok = ok, blocked = self.deleteBlocked, at = date("%H:%M:%S") })
    LI.Log("delete " .. e.id .. " x" .. n .. (ok and " ok" or " failed"))
    -- done with it (a rest of it on another stack: the next click)
    if ok then e.count = e.count - n end
    if not ok or e.count <= 0 then table.remove(self.toDelete, 1) end
    if ok and not self.deleteBlocked then
        print("|cffffd100" .. ns.title .. "|r: " .. L.LI_DELETED:format(n, e.name or ("#" .. e.id)))
    end
    self:DeleteButton()
end

-- the window: shown while something waits to be deleted (the panel's look, like the "bags full" window)
function LI:DeleteFrame()
    if self.delWin then return self.delWin end
    local LO = ns.LootOpt
    local f = LO.Dialog("ForeverQoLPanelLootDelete", 380, 196)
    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.label:SetPoint("TOPLEFT", 22, -46)
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.count:SetPoint("TOPRIGHT", -24, -46)
    f.row = LO.ItemRow(f)
    f.row:SetPoint("TOPLEFT", 22, -60)
    f.row:SetWidth(336)
    f.warn = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.warn:SetPoint("TOPLEFT", f.row, "BOTTOMLEFT", 0, -10)
    f.warn:SetPoint("RIGHT", -22, 0)
    f.warn:SetJustifyH("LEFT")
    f.warn:SetTextColor(1, 0.45, 0.35)
    f.delete = LO.Button(f, 120, L.LI_DELETE_DO, "primary")
    f.delete:SetPoint("BOTTOMRIGHT", -20, 16)
    f.keep = LO.Button(f, 110, L.LI_DELETE_KEEP)
    f.keep:SetPoint("RIGHT", f.delete, "LEFT", -6, 0)
    f.list = LO.Button(f, 110, L.LI_OPEN, "ghost")
    f.list:SetPoint("BOTTOMLEFT", 20, 18)
    f.delete:SetScript("OnClick", function() ns.Debug.Call("LootIgnore", LI.DeleteOne, LI) end)
    f.keep:SetScript("OnClick", function() table.remove(LI.toDelete, 1); LI:DeleteButton() end)
    f.list:SetScript("OnClick", function() if ns.Options and ns.Options.OpenIgnore then ns.Options:OpenIgnore() end end)
    -- closed: nothing deleted, the noted items stay in the bags
    f:HookScript("OnHide", function() if not LI.redrawing then for i = #LI.toDelete, 1, -1 do LI.toDelete[i] = nil end end end)
    self.delWin = f
    return f
end

function LI:DeleteButton()
    local list = self.toDelete
    if self.deleteBlocked then for i = #list, 1, -1 do list[i] = nil end end
    local f = self.delWin
    if #list == 0 then
        if f then self.redrawing = true; f:Hide(); self.redrawing = false end
        return
    end
    f = self:DeleteFrame()
    local e = list[1]
    f:Skin()
    f.title:SetText(L.SEC_LO_SKIP)
    f.label:SetText(L.LI_DELETE_LABEL)
    f.count:SetText(#list > 1 and ("1 / " .. #list) or "")
    f.row:Set(e.link or ("|Hitem:" .. e.id .. "|h[" .. (e.name or ("#" .. e.id)) .. "]|h"), e.count .. "x")
    f.warn:SetText(L.LI_DELETE_TIP)
    f:Show()
end
LI.DeleteWindow = LI.DeleteButton

-- the game refused the deleting: no more picking up to delete this session (the items stay on the corpses)
function LI:Blocked(addon, fn)
    if addon ~= ns.name then return end
    if not (self.deleting or tostring(fn or ""):find("DeleteCursorItem")) then return end
    if ClearCursor then ClearCursor() end
    if not self.deleteBlocked then
        self.deleteBlocked = true
        print("|cffffd100" .. ns.title .. "|r: " .. L.LI_DELETE_BLOCKED)
        self:DeleteButton()
    end
end

-- Shift-click in the bags while the list is shown -------------------------------------------------------------------

function LI:Clicked(link)
    if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
    local O = ns.Options
    if not (O and O.IgnoreShown and O.IgnoreShown()) then return end
    link = plain(link)
    if not (link and link:find("item:")) then return end
    local ok, what = self:Add(link)
    print("|cffffd100" .. ns.title .. "|r: " .. (ok and L.LI_ADDED:format(what) or L.LI_EXISTS))
    O:Render(true)
end

-- The button on the bags -------------------------------------------------------------------------------------------

local function bagButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    b:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
    b:SetScript("OnClick", function() if ns.Options and ns.Options.OpenIgnore then ns.Options:OpenIgnore() end end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.SEC_LO_SKIP, 1, 0.82, 0)
        GameTooltip:AddLine(L.LI_BAG_TIP:format(#LI.List()), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function LI:BagButtons()
    local show = LI.On() and db().skipBagButton ~= false
    -- the game's bags: our button in the backpack's title bar (ours, only anchored to it)
    for _, name in ipairs({ "ContainerFrameCombinedBags", "ContainerFrame1" }) do
        local bag = rawget(_G, name)
        if bag and bag.HookScript then
            self.bagBtns = self.bagBtns or {}
            local b = self.bagBtns[name]
            if not b then
                -- a child of the bag (ours, nothing of the bag changed): raised with it when the bag comes to the front
                b = bagButton(bag)
                b:Hide()
                self.bagBtns[name] = b
                bag:HookScript("OnShow", function() LI:BagButtons() end)
                bag:HookScript("OnHide", function() b:Hide() end)
            end
            -- in the title bar, left of the close button (only anchored there; the bag itself untouched)
            b:ClearAllPoints()
            b:SetSize(18, 18)
            local close = bag.CloseButton or rawget(_G, name .. "CloseButton")
            if close then
                b:SetPoint("RIGHT", close, "LEFT", -1, 0)
            else
                b:SetPoint("TOPRIGHT", bag, "TOPRIGHT", -30, -4)
            end
            b:SetFrameLevel(((close and close:GetFrameLevel()) or (bag:GetFrameLevel() or 1) + 10) + 1)
            -- ContainerFrame1 is the backpack only while it is not the combined bag
            local isBackpack = name ~= "ContainerFrame1" or not (bag.GetID and bag:GetID() ~= 0)
            b:SetShown(show and bag:IsShown() and isBackpack)
            self.bagInfo = self.bagInfo or {}
            self.bagInfo[name] = ("shown=%s on=%s bag=%s backpack=%s close=%s level=%s/%s"):format(tostring(b:IsShown()), tostring(show),
                tostring(bag:IsShown()), tostring(isBackpack), tostring(close ~= nil), tostring(b:GetFrameLevel()), tostring(bag:GetFrameLevel()))
            ns.Debug.Set("lootIgnoreBagButton", self.bagInfo)
        end
    end
    -- Baganator: its own place for buttons of other addons, bottom left in the backpack
    local B = rawget(_G, "Baganator")
    if B and B.API and B.API.RegisterRegion then
        if not self.baganator then
            local b = bagButton(UIParent)
            self.baganator = b
            pcall(B.API.RegisterRegion, ns.title, "readycheck-ignore", "backpack", "bottom_left", b)
            if B.API.RequestLayoutUpdate then pcall(B.API.RequestLayoutUpdate) end
        end
        self.baganator:SetAlpha(show and 1 or 0)
        self.baganator:EnableMouse(show)
    end
end

-- Who may loot a dead enemy ------------------------------------------------------------------------------------------

LI.owners = {}       -- [guid] = { [name] = true/false, at = time }

local function myName() return UnitName("player") end

-- may I loot it? true / false / nil (unknown)
local function canLoot(guid)
    if not CanLootUnit then return nil end
    local ok, has, can = pcall(CanLootUnit, guid)
    if not ok then return nil end
    has, can = plain(has), plain(can)
    if has == nil and can == nil then return nil end
    return (has and can) and true or false
end

function LI.OwnerOn()
    local t = ns.db.tooltip
    return t.enabled ~= false and t.lootOwner ~= false
end

-- Forever writes the looter into the unit's tooltip itself ("Loot: Name Surname"): a line ending in a group member's
-- name after a colon. Returns that member's name (as the group knows it) or nil.
function LI.OwnerFromTooltip(tt)
    local names = { [myName()] = true }
    local raid = IsInRaid and IsInRaid()
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
        local n = plain(UnitName(raid and ("raid" .. i) or ("party" .. i)))
        if n then names[n] = true end
    end
    local base = tt and tt.GetName and tt:GetName()
    for i = 1, (tt and tt.NumLines and tt:NumLines() or 0) do
        local fs = base and _G[base .. "TextLeft" .. i]
        local text = fs and plain(fs:GetText())
        local who = type(text) == "string" and text:match(":%s*([^:]+)$")
        if who then
            who = who:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local first = who:match("^([^%s%-]+)")
            if first and names[first] and not who:find("%d") then return first end
        end
    end
end

-- the tooltip shows a dead unit: ask the group, put down what is known
function LI:Unit(tt, unit)
    if not (LI.OwnerOn() and unit and UnitIsDead(unit) and not UnitIsPlayer(unit)) then return end
    local guid = plain(UnitGUID(unit))
    if not guid then return end
    local o = self.owners[guid] or {}
    self.owners[guid] = o
    o[myName()] = canLoot(guid)
    -- the game's own line names the looter: known for everyone, no answers needed
    local owner = LI.OwnerFromTooltip(tt)
    if owner then
        o.gameOwner = owner
        if owner == myName() then o[myName()] = true elseif o[myName()] == nil then o[myName()] = false end
    end
    -- tapped by someone outside the group (the game tells that much)
    if UnitIsTapDenied then o.foreign = plain(UnitIsTapDenied(unit)) and true or false end
    if IsInGroup and IsInGroup() and GetTime() - (o.asked or 0) > 5 then
        o.asked = GetTime()
        ns.Comm:SendGroup("L", guid)
    end
    tt.fqpOwnerGuid = guid
    self:Show(tt)
end

-- the lines below the tooltip: everyone in the group, who may loot (green), who not (grey), who has no addon (?)
function LI:Show(tt)
    local guid = tt.fqpOwnerGuid
    local o = guid and self.owners[guid]
    if not o then return end
    local names = { myName() }
    if IsInGroup and IsInGroup() then
        local raid = IsInRaid and IsInRaid()
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local u = raid and ("raid" .. i) or ("party" .. i)
            local n = plain(UnitName(u))
            if n and n ~= myName() then names[#names + 1] = n end
        end
    end
    -- only who may loot it: you yourself in green (green ground); you may not: who may instead in red (red ground)
    local me = o[myName()]
    local lines, unknown = {}, false
    for _, n in ipairs(names) do
        if o[n] == true or o.gameOwner == n then
            local r, g, b = 1, 1, 1
            if n == myName() then r, g, b = 0.3, 1, 0.3 elseif me == false then r, g, b = 1, 0.35, 0.3 end
            lines[#lines + 1] = { "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t " .. n, r, g, b }
        elseif o[n] == nil and n ~= myName() then
            unknown = true
        end
    end
    local color = (me == true and "green") or nil
    if me == false then
        if #lines > 0 then
            color = "red"
        elseif o.foreign then
            -- someone outside the group
            color, lines[1] = "red", { L.LI_OWNER_FOREIGN, 1, 0.35, 0.3 }
        elseif unknown then
            -- not you: someone in the group whose addon cannot tell
            color, lines[1] = "red", { L.LI_OWNER_NOTYOU, 1, 0.35, 0.3 }
        end
    end
    -- nobody known to be allowed (nothing left to loot): no box
    if #lines == 0 then tt.fqpOwner, tt.fqpOwnerMine, tt.fqpOwnerColor = nil, nil, nil; return end
    table.insert(lines, 1, { L.LI_OWNER_HEAD, 1, 0.82, 0 })
    tt.fqpOwner, tt.fqpOwnerMine, tt.fqpOwnerColor = lines, me == true, color
    if ns.LootOpt and ns.LootOpt.Place then ns.LootOpt.Place(tt) end
end

ns.OnLogin(function()
    LI:SyncAuto()
    ns.On("LOOT_READY", function(_, auto) ns.Debug.Call("LootIgnore", LI.Loot, LI, auto) end)
    -- the game may load its settings (auto loot among them) after login: taken over again then
    ns.On("PLAYER_ENTERING_WORLD", function() LI:SyncAuto() end)
    ns.On("VARIABLES_LOADED", function() LI:SyncAuto() end)
    C_Timer.After(5, function() LI:SyncAuto() end)
    ns.On("BAG_UPDATE_DELAYED", function() if next(LI.pending) then ns.Debug.Call("LootIgnore", LI.DeleteLooted, LI) end end)
    ns.On("CVAR_UPDATE", function(_, name) LI:CVarChanged(name) end)
    ns.On("ADDON_ACTION_BLOCKED", function(_, addon, fn) LI:Blocked(addon, fn) end)
    ns.On("PLAYER_LOGOUT", function()
        -- the game's own setting back (taken over again at the next login)
        local d = db()
        if d.skipUserAuto ~= nil then setCvar(d.skipUserAuto); d.skipUserAuto = nil end
        if d.skipUserMod and setMod(d.skipUserMod) then d.skipUserMod = nil end
    end)
    -- the key could not be taken over in a fight: after it
    ns.On("PLAYER_REGEN_ENABLED", function() if LI.Active() and db().skipUserMod == nil then LI:SyncAuto() end end)
    if HandleModifiedItemClick then
        hooksecurefunc("HandleModifiedItemClick", function(link) ns.Debug.Call("LootIgnore", LI.Clicked, LI, link) end)
    end
    LI:BagButtons()
    C_Timer.After(2, function() LI:BagButtons() end)
    -- the group: asked who may loot, each answers for itself
    ns.Comm:On("L", function(f)
        local guid = f[1]
        if not (guid and guid ~= "") then return end
        local v = canLoot(guid)
        if v ~= nil then ns.Comm:SendGroup("M", guid, v and 1 or 0) end
    end)
    ns.Comm:On("M", function(f, _, sender)
        local guid, v = f[1], f[2]
        if not (guid and sender) then return end
        local o = LI.owners[guid] or {}
        LI.owners[guid] = o
        o[sender] = v == "1"
        if GameTooltip:IsShown() and GameTooltip.fqpOwnerGuid == guid then LI:Show(GameTooltip) end
    end)
end)
