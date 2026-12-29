local _, ns = ...

-- Bags and loot:
--  * a window when your bags are full while looting: the cheapest item in your bags, swap / delete / next / ignore
--  * our small tooltip below the item's: what disenchanting gives (Disenchant.lua), who may loot a dead enemy
--    (LootIgnore.lua)
--  * the windows' building blocks (LO.Dialog, LO.Button, LO.ItemRow), used by other windows of the addon too
local LO = {}
ns.LootOpt = LO

local min = math.min
local function L() return ns.L end
local function db() return ns.db.lootopt end
local function on(key) local d = db(); return d.enabled and (key == nil or d[key]) end

local function info(link)
    local name, _, quality, _, _, _, _, _, _, icon, sellPrice, classID = ns.ItemInfo(link)
    if not name then return nil end
    return { name = name, quality = quality, icon = icon, sellPrice = sellPrice or 0, classID = classID }
end

-- Tooltip --------------------------------------------------------------------------------

-- a tiny font for the gap below the heading of our tooltip
local gapFont
function LO.GapFont()
    if not gapFont then
        gapFont = CreateFont("ForeverQoLPanelGapFont")
        local file = GameTooltipText and GameTooltipText:GetFont()
        gapFont:SetFont(file or ns.FontFile(), 4, "")
    end
    return gapFont
end

-- Our tooltip below the item tooltip, as wide as it; above it when there is no room below
local tip
local function ourTip()
    if not tip then
        tip = CreateFrame("GameTooltip", "ForeverQoLPanelLootTip", UIParent, "GameTooltipTemplate")
        tip:SetFrameStrata("TOOLTIP")
    end
    return tip
end

-- what disenchanting gives (fqpDE, Disenchant.lua) and who may loot (fqpOwner, LootIgnore.lua), each when there is one
local function place(tt)
    local de, owner = tt.fqpDE, tt.fqpOwner
    local t = ourTip()
    if not (de or owner) or not tt:IsShown() then
        if t.owner == tt then t:Hide() end
        return
    end
    t.owner = tt
    t:SetOwner(tt, "ANCHOR_NONE")
    t:ClearLines()
    t:SetScale(tt:GetScale() or 1)
    t:AddDoubleLine("|T" .. ns.Tex("icon") .. ":12:12:0:0|t " .. ns.title, " ", 0.8, 0.8, 0.8, 1, 1, 1)
    t:AddLine(" ")
    if de then
        for _, d in ipairs(de) do t:AddLine(d[1], d[2], d[3], d[4]) end
    end
    -- who in the group may loot a dead enemy (LootIgnore.lua)
    if owner then
        if de then t:AddLine(" ") end
        for _, d in ipairs(owner) do t:AddLine(d[1], d[2], d[3], d[4]) end
    end
    -- fonts per line: the first would get the big heading font (here the normal one, grey, like a source note),
    -- the second is a small gap below it, the rest the normal tooltip font
    for n = 1, (t:NumLines() or 0) do
        local fs = _G["ForeverQoLPanelLootTipTextLeft" .. n]
        if fs then fs:SetFontObject(n == 2 and LO.GapFont() or GameTooltipText) end
    end
    if t.SetMinimumWidth then t:SetMinimumWidth(0) end
    t:Show()
    -- a nearly solid dark ground: what lies behind must not shine through the text
    -- (green when you may loot the dead enemy yourself)
    local r, g, b = 0.03, 0.03, 0.04
    if owner and not de then
        if tt.fqpOwnerColor == "green" then r, g, b = 0.02, 0.2, 0.04
        elseif tt.fqpOwnerColor == "red" then r, g, b = 0.24, 0.03, 0.03 end
    end
    if type(t.NineSlice) == "table" and t.NineSlice.SetCenterColor then
        t.NineSlice:SetCenterColor(r, g, b, 0.94)
    elseif t.SetBackdropColor then
        t:SetBackdropColor(r, g, b, 0.94)
    end
    -- as wide as the item tooltip, but never narrower than its own text (a short item name above a long line of what
    -- disenchanting gives)
    local own = t:GetWidth() or 0
    local w = tt:GetWidth()
    if w and w > 0 then t:SetWidth(math.max(w, own)) end
    t:ClearAllPoints()
    local bottom = tt:GetBottom() or 0
    if bottom * (tt:GetEffectiveScale() or 1) < (t:GetHeight() or 40) * (t:GetEffectiveScale() or 1) + 8 then
        t:SetPoint("BOTTOMLEFT", tt, "TOPLEFT", 0, 2)
    else
        t:SetPoint("TOPLEFT", tt, "BOTTOMLEFT", 0, -2)
    end
end
LO.Place = place

-- Windows in the panel's look ----------------------------------------------------------

local function dialog(name, width, height)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOP", 0, -16)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -4, -4)
    -- the panel's look (UI.Skin), laid out again when the size changes
    function f:Skin() ns.UI.Skin(self) end
    f:SetScript("OnSizeChanged", function(self) ns.UI.Skin(self) end)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    return f
end
LO.Dialog = dialog

local function button(parent, width, text)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text or "")
    return b
end

-- The window's buttons: the game's own buttons, weighted by what they do. kind: "primary" (wider, a little taller,
-- white text: the main action), "secondary" (the game's button as it is), "ghost" (no button, quiet text that
-- lights up on hover, for an action that should not draw the eye).
function LO.Button(parent, width, text, kind)
    local b
    if kind == "ghost" then
        b = CreateFrame("Button", nil, parent)
        b:SetSize(width, 24)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        fs:SetPoint("CENTER")
        b:SetFontString(fs)
        b:SetNormalFontObject(GameFontDisable)
        b:SetHighlightFontObject(GameFontNormal)
        b:SetDisabledFontObject(GameFontDisable)
        if b.SetPushedTextOffset then b:SetPushedTextOffset(1, -1) end
    else
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width, kind == "primary" and 28 or 24)
        if kind == "primary" then
            b:SetNormalFontObject(GameFontHighlight)
            b:SetHighlightFontObject(GameFontHighlight)
        end
    end
    b.kind = kind
    b:SetText(text or "")
    return b
end

-- an item row: icon with quality border, name in quality colour, a second line
local function itemRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(200, 40)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(36, 36)
    r.icon:SetPoint("LEFT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
    r.name:SetPoint("RIGHT")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 2)
    r.sub:SetPoint("RIGHT")
    r.sub:SetJustifyH("LEFT")
    r:SetScript("OnEnter", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- fallback { icon, name, quality }: what the loot window knows about an item whose data is not loaded yet
    function r:Set(link, sub, fallback)
        self.link = link
        local i = link and info(link)
        fallback = fallback or {}
        -- each part from the item data, else from what the loot window knows, else from the link itself
        local id = link and tonumber(link:match("item:(%d+)"))
        local icon = (i and i.icon) or fallback.icon or (id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id))
        local name = (i and i.name) or fallback.name or (link and link:match("%[(.-)%]"))
        local quality = (i and i.quality) or fallback.quality
        if link and not i and id and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        self.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        self.name:SetText(name or L().LO_NOTHING)
        if c then self.name:SetTextColor(c.r, c.g, c.b) else self.name:SetTextColor(0.7, 0.7, 0.7) end
        self.sub:SetText(sub or "")
    end
    return r
end
LO.ItemRow = itemRow

-- Bags full ----------------------------------------------------------------------------

-- the items never offered to delete are offered again (options): said in the chat
function LO:ResetIgnored()
    local d, n = db(), 0
    for _ in pairs(d.ignore) do n = n + 1 end
    d.ignore = {}
    print("|cffffd100" .. ns.title .. "|r: " .. L().LO_IGNORE_RESET:format(n))
end

local CC = C_Container
local function bagItem(bag, slot)
    if CC and CC.GetContainerItemInfo then return CC.GetContainerItemInfo(bag, slot) end
end

-- items in the bags that could go, cheapest first (vendor value x stack); quest items, items without value and
-- the ones you ignore stay
function LO:Candidates()
    local list, missing = {}, 0
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, ((CC and CC.GetContainerNumSlots and CC.GetContainerNumSlots(bag)) or 0) do
            local it = bagItem(bag, slot)
            if it and it.itemID and not db().ignore[it.itemID] and not it.isLocked then
                local i = info(it.hyperlink or it.itemID)
                -- item data not loaded yet: asked for, the window looks again in a moment
                if not i then
                    missing = missing + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it.itemID) end
                end
                local quest = i and i.classID == 12
                if i and not quest and i.sellPrice > 0 then
                    list[#list + 1] = { bag = bag, slot = slot, link = it.hyperlink, id = it.itemID,
                        count = it.stackCount or 1, value = i.sellPrice * (it.stackCount or 1), quality = i.quality or 1 }
                end
            end
        end
    end
    table.sort(list, function(a, b) if a.value ~= b.value then return a.value < b.value end return a.quality < b.quality end)
    return list, missing
end

-- the first loot item still lying there, with its value. Only real items count (no coins, no currencies, nothing the
-- game keeps secret); what each slot held is kept in the debug data.
local LOOT_ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or LOOT_SLOT_ITEM or 1
local function plainStr(v) return type(v) == "string" and not ns.Secret(v) and v or nil end
local function plainNum(v) return type(v) == "number" and not ns.Secret(v) and v or nil end
local function describe(v) if ns.Secret(v) then return "secret" end return tostring(v) end
local function pendingLoot()
    local seen = {}
    local found
    for i = 1, (plainNum(GetNumLootItems and GetNumLootItems()) or 0) do
        local kind = GetLootSlotType and GetLootSlotType(i)
        local rawLink = GetLootSlotLink and GetLootSlotLink(i)
        local tex, name, count, quality, _
        if GetLootSlotInfo then tex, name, count, _, quality = GetLootSlotInfo(i) end
        seen[#seen + 1] = { slot = i, kind = describe(kind), link = describe(rawLink), name = describe(name), count = describe(count) }
        local link = plainStr(rawLink)
        local isItem = plainNum(kind) == nil or kind == LOOT_ITEM
        if not found and link and isItem and link:find("item:") then
            local inf = info(link)
            local n = plainNum(count) or 1
            local value = inf and plainNum(inf.sellPrice) and inf.sellPrice * n or nil
            found = { link, value, i, { icon = plainStr(tex) or plainNum(tex), name = plainStr(name), quality = plainNum(quality) } }
        end
    end
    ns.Debug.Set("lootSlots", seen)
    if found then return found[1], found[2], found[3], found[4] end
end

function LO:FullFrame()
    if self.full then return self.full end
    local f = dialog("ForeverQoLPanelBagsFull", 440, 236)
    f.lootLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.lootLabel:SetPoint("TOPLEFT", 22, -46)
    f.lootRow = itemRow(f)
    f.lootRow:SetPoint("TOPLEFT", 22, -60)
    f.lootRow:SetWidth(396)
    f.bagLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.bagLabel:SetPoint("TOPLEFT", f.lootRow, "BOTTOMLEFT", 0, -10)
    f.bagRow = itemRow(f)
    f.bagRow:SetPoint("TOPLEFT", f.bagLabel, "BOTTOMLEFT", 0, -4)
    f.bagRow:SetWidth(396)
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.count:SetPoint("TOPRIGHT", -24, -46)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.hint:SetPoint("BOTTOM", 0, 48)
    f.hint:SetTextColor(1, 0.55, 0.2)
    f.prev = button(f, 30, "<")
    f.prev:SetPoint("BOTTOMLEFT", 20, 16)
    f.nxt = button(f, 30, ">")
    f.nxt:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.swap = button(f, 110, L().LO_SWAP)
    f.swap:SetPoint("LEFT", f.nxt, "RIGHT", 10, 0)
    f.delete = button(f, 90, L().LO_DELETE)
    f.delete:SetPoint("LEFT", f.swap, "RIGHT", 4, 0)
    f.ign = button(f, 100, L().LO_IGNORE)
    f.ign:SetPoint("LEFT", f.delete, "RIGHT", 4, 0)
    f.prev:SetScript("OnClick", function() LO:Step(-1) end)
    f.nxt:SetScript("OnClick", function() LO:Step(1) end)
    f.ign:SetScript("OnClick", function()
        local c = f.list and f.list[f.index]
        if c then db().ignore[c.id] = true end
        LO:RefreshFull()
    end)
    f.delete:SetScript("OnClick", function() LO:Delete(false) end)
    f.swap:SetScript("OnClick", function() LO:Delete(true) end)
    self.full = f
    return f
end

function LO:RefreshFull(keepIndex)
    local f = self:FullFrame()
    local missing
    f.list, missing = self:Candidates()
    f.index = keepIndex and min(f.index or 1, #f.list) or 1
    if f.index < 1 then f.index = 1 end
    self:DrawFull()
end

function LO:Step(d)
    local f = self.full
    if not (f and f.list and #f.list > 0) then return end
    f.index = (f.index - 1 + d) % #f.list + 1
    self:DrawFull()
end

function LO:DrawFull()
    local f = self.full
    local link0 = pendingLoot()
    ns.Debug.Set("lootBagsFull", { candidates = f.list and #f.list or 0, loot = link0 ~= nil, open = self.lootOpen })
    -- nothing to swap and no loot left: no empty window
    if (not f.list or #f.list == 0) and not link0 then f:Hide() return end
    f:Skin()
    f.title:SetText(L().LO_FULL_TITLE)
    local link, lootValue, _, fallback = pendingLoot()
    f.lootLabel:SetText(L().LO_LOOT)
    f.lootRow:Set(link, link and (lootValue and ns.Money(lootValue) or "…") or nil, fallback)
    f.bagLabel:SetText(L().LO_CHEAPEST)
    local c = f.list[f.index]
    f.bagRow:Set(c and c.link, c and ((c.count > 1 and (c.count .. "x  ") or "") .. ns.Money(c.value)) or nil)
    f.count:SetText(c and (f.index .. " / " .. #f.list) or "")
    f.hint:SetText(c and link and lootValue and lootValue < c.value and L().LO_LOOT_CHEAPER or "")
    for _, b in ipairs({ f.prev, f.nxt, f.swap, f.delete, f.ign }) do b:SetEnabled(c ~= nil) end
    f.swap:SetEnabled(c ~= nil and link ~= nil)
end

-- delete the chosen bag item (green and better asks first); swap: then pick up the loot
function LO:Delete(swap)
    local f = self.full
    local c = f and f.list and f.list[f.index]
    if not c or InCombatLockdown() then return end
    local function go()
        if CC and CC.PickupContainerItem then CC.PickupContainerItem(c.bag, c.slot) end
        if CursorHasItem and CursorHasItem() then DeleteCursorItem() end
        if swap then LO:LootWhenFree(8) end
        C_Timer.After(0.4, function() if f:IsShown() then LO:RefreshFull(true) end end)
    end
    if (c.quality or 0) >= 2 and StaticPopupDialogs then
        StaticPopupDialogs.FQP_LO_DELETE = {
            text = L().LO_DELETE_ASK, button1 = YES or "Yes", button2 = NO or "No", OnAccept = go,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("FQP_LO_DELETE", c.link)
    else
        go()
    end
end

-- free slots in the normal bags
local function freeSlots()
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        if CC and CC.GetContainerNumFreeSlots then
            local free, family = CC.GetContainerNumFreeSlots(bag)
            if (family or 0) == 0 then n = n + (free or 0) end
        end
    end
    return n
end

-- after deleting: the loot is picked up as soon as the bags have room (the game takes a moment), up to `tries` times
function LO:LootWhenFree(tries)
    C_Timer.After(0.25, function()
        if not self.lootOpen then return end
        local link, _, slot = pendingLoot()
        if not slot then return end
        if freeSlots() > 0 then
            LootSlot(slot)
        elseif tries > 1 then
            self:LootWhenFree(tries - 1)
        end
    end)
end

function LO:BagsFull()
    if not on("bagsFull") or not self.lootOpen then return end
    self:RefreshFull()
    self.full:Show()
    -- the loot list and item data may not be ready at the moment of the error: drawn again shortly after
    for _, delay in ipairs({ 0.2, 0.6, 1.2 }) do
        C_Timer.After(delay, function()
            if self.full:IsShown() then ns.Debug.Call("LootOpt", LO.RefreshFull, LO, true) end
        end)
    end
end

-- Events --------------------------------------------------------------------------------

ns.OnLogin(function()
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt then
            -- placed when the item tooltip shows (its size is known then), gone with it
            hooksecurefunc(tt, "Show", function(t) ns.Debug.Call("LootOpt", place, t) end)
            tt:HookScript("OnTooltipCleared", function(t) t.fqpDE = nil; t.fqpOwner = nil; t.fqpOwnerGuid = nil; t.fqpOwnerMine = nil; t.fqpOwnerColor = nil; place(t) end)
            tt:HookScript("OnHide", function(t) if tip and tip.owner == t then tip:Hide() end end)
        end
    end
    ns.On("LOOT_OPENED", function() LO.lootOpen = true end)
    ns.On("LOOT_READY", function() LO.lootOpen = true end)
    -- the loot or the bags changed while the window is open: drawn again
    local function redraw()
        if LO.full and LO.full:IsShown() then ns.Debug.Call("LootOpt", LO.RefreshFull, LO, true) end
    end
    ns.On("LOOT_SLOT_CLEARED", redraw)
    ns.On("LOOT_SLOT_CHANGED", redraw)
    ns.On("GET_ITEM_INFO_RECEIVED", redraw)
    ns.On("BAG_UPDATE_DELAYED", redraw)
    ns.On("LOOT_CLOSED", function()
        LO.lootOpen = false
        if LO.full and LO.full:IsShown() then LO.full:Hide() end
    end)
    ns.On("UI_ERROR_MESSAGE", function(_, a, b)
        local msg = type(b) == "string" and b or a
        if msg == ERR_INV_FULL or msg == ERR_BAG_FULL then ns.Debug.Call("LootOpt", LO.BagsFull, LO) end
    end)
end)
