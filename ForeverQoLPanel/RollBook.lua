local _, ns = ...

-- The roll book: every roll of this dungeon or raid, grouped by boss, the newest first. A click on an item shows
-- everyone's picks and rolls; a click on a boss folds its loot away. A search for a player or an item. With nothing
-- rolled yet, an example run shows what it looks like.
local B = { folded = {}, opened = {} }
ns.RollBook = B
local R = ns.Rolls
local function L() return ns.L end
B.ROW, B.W, B.H = 20, 420, 460

local function ccolor(cls)
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if c then return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
    return "|cffdddddd"
end

-- the lines to show: { kind = "boss" | "item" | "pick", ... }, filtered by the search
function B.Lines(log, query)
    query = (query or ""):lower()
    local function hit(e)
        if query == "" then return true end
        if e.link and e.link:lower():find(query, 1, true) then return true end
        for _, p in ipairs(e.picks or {}) do
            if p.name and p.name:lower():find(query, 1, true) then return true end
        end
        return false
    end
    -- bosses in the order of their newest loot, newest first
    local groups, order = {}, {}
    for i = #log, 1, -1 do
        local e = log[i]
        if hit(e) then
            local key = e.boss or L().ROLL_NO_BOSS
            if not groups[key] then groups[key] = {}; order[#order + 1] = key end
            table.insert(groups[key], e)
        end
    end
    local out = {}
    for _, key in ipairs(order) do
        out[#out + 1] = { kind = "boss", name = key, count = #groups[key] }
        if not B.folded[key] then
            for _, e in ipairs(groups[key]) do
                out[#out + 1] = { kind = "item", e = e }
                if B.opened[e] or (query ~= "" and #query > 1) then
                    local picks = {}
                    for _, p in ipairs(e.picks or {}) do picks[#picks + 1] = p end
                    table.sort(picks, function(a, b)
                        if (a.winner or false) ~= (b.winner or false) then return a.winner and true or false end
                        return (a.roll or -1) > (b.roll or -1)
                    end)
                    for _, p in ipairs(picks) do out[#out + 1] = { kind = "pick", p = p, e = e } end
                end
            end
        end
    end
    return out
end

local function row(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, f.list)
    r:SetHeight(B.ROW)
    r:SetPoint("LEFT", 0, 0)
    r:SetPoint("RIGHT", 0, 0)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.06)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right:SetPoint("RIGHT", -6, 0)
    r.right:SetJustifyH("RIGHT")
    r.text:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    r:SetScript("OnClick", function(self)
        local x = self.line
        if not x then return end
        if x.kind == "boss" then B.folded[x.name] = not B.folded[x.name]
        elseif x.kind == "item" then
            if IsModifiedClick and IsModifiedClick() and x.e.link and HandleModifiedItemClick then HandleModifiedItemClick(x.e.link) return end
            B.opened[x.e] = not B.opened[x.e]
        end
        B:Draw()
    end)
    r:SetScript("OnEnter", function(self)
        local x = self.line
        if x and x.kind == "item" and x.e.link and x.e.link:find("|Hitem:", 1, true) then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(x.e.link)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = r
    return r
end

local function fill(r, x)
    r.line = x
    r.icon:ClearAllPoints()
    r.text:ClearAllPoints()
    if x.kind == "boss" then
        r.bg:SetColorTexture(1, 0.82, 0.2, 0.10)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexture(B.folded[x.name] and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        r.icon:SetTexCoord(0, 1, 0, 1)
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetText("|cffffd100" .. x.name .. "|r")
        r.right:SetText("|cff999999" .. L().ROLL_BOOK_ITEMS:format(x.count) .. "|r")
    elseif x.kind == "item" then
        local e = x.e
        r.bg:SetColorTexture(0, 0, 0, 0)
        r.icon:SetPoint("LEFT", 22, 0)
        r.icon:SetTexture(e.icon or ns.ItemIcon(e.link) or 134400)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetText(e.link or L().ROLL_ITEM)
        local who
        if e.winner then who = ns.RollFrames.Inline("check", 12) .. " " .. ccolor(e.winner.class) .. e.winner.name .. "|r"
        elseif e.allPassed then who = "|cff999999" .. L().ROLL_ALL_PASSED .. "|r" else who = "" end
        r.right:SetText(who .. "  |cff777777" .. date("%H:%M", e.t or time()) .. "|r")
    else
        local p = x.p
        r.bg:SetColorTexture(p.winner and 1 or 0, p.winner and 0.82 or 0, p.winner and 0.2 or 0, p.winner and 0.12 or 0)
        r.icon:SetPoint("LEFT", 44, 0)
        r.icon:SetTexture(nil)
        r.text:SetPoint("LEFT", 44, 0)
        local kind = ns.RollFrames.Inline(p.kind or "pass", 12)
        local spec = p.kind == R.NEED and (p.spec == "off" and (" |cff999999" .. L().ROLL_OFFSPEC .. "|r") or (" |cff999999" .. L().ROLL_MAINSPEC .. "|r")) or ""
        r.text:SetText(kind .. " " .. ccolor(p.class) .. (p.name or "?") .. "|r" .. spec)
        r.right:SetText(p.roll and tostring(p.roll) or "|cff777777–|r")
    end
end

function B:Frame()
    if self.frame then return self.frame end
    local f = ns.LootOpt.Dialog("ForeverQoLPanelRollBook", B.W, B.H)
    f.title:SetText(L().ROLL_BOOK)
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sub:SetPoint("TOP", f.title, "BOTTOM", 0, -4)
    f.search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    f.search:SetSize(B.W - 150, 20)
    f.search:SetPoint("TOPLEFT", 24, -62)
    f.search:SetAutoFocus(false)
    f.search:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        B.query = self:GetText()
        B.offset = 0
        B:Draw()
    end)
    f.example = ns.LootOpt.Button(f, 100, L().ROLL_BOOK_EXAMPLE, "ghost")
    f.example:SetPoint("LEFT", f.search, "RIGHT", 8, 0)
    f.example:SetScript("OnClick", function() B.sample = not B.sample; B:Draw() end)
    f.list = CreateFrame("Frame", nil, f)
    f.list:SetPoint("TOPLEFT", 18, -90)
    f.list:SetPoint("BOTTOMRIGHT", -18, 20)
    f.list:EnableMouseWheel(true)
    f.list:SetScript("OnMouseWheel", function(_, delta)
        B.offset = math.max(0, math.min(B.max or 0, (B.offset or 0) - delta * 3))
        B:Draw()
    end)
    f.empty = f.list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER")
    f.rows = {}
    f:Skin()
    self.frame = f
    return f
end

function B:Draw()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local log = R.Log()
    local sample = self.sample or #log == 0
    if sample then log = self.sampleLog or R.SampleLog(); self.sampleLog = log end
    f.example:SetText(self.sample and L().ROLL_BOOK_REAL or L().ROLL_BOOK_EXAMPLE)
    f.example:SetShown(#R.Log() > 0)
    f.sub:SetText(sample and ("|cffff9933" .. L().ROLL_BOOK_IS_EXAMPLE .. "|r") or (R.RunName() or L().ROLL_BOOK_RUN))
    local lines = B.Lines(log, self.query)
    local fit = math.floor((B.H - 110) / B.ROW)
    self.max = math.max(0, #lines - fit)
    self.offset = math.min(self.offset or 0, self.max)
    for i = 1, fit do
        local x = lines[i + self.offset]
        local r = row(f, i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(i - 1) * B.ROW)
        r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(i - 1) * B.ROW)
        if x then fill(r, x); r:Show() else r:Hide() end
    end
    for i = fit + 1, #f.rows do f.rows[i]:Hide() end
    f.empty:SetText(#lines == 0 and L().ROLL_BOOK_NOTHING or "")
    self.shown = lines
end

function B:Changed()
    self.sampleLog = nil
    self:Draw()
end

-- the keys (Bindings.xml), set from our options like the emote wheel's
local function bindingOf(which) return "FOREVERQOLPANEL_ROLLS_" .. which end
function B.BindingText(which)
    local key = GetBindingKey and GetBindingKey(bindingOf(which))
    return key and (GetBindingText and GetBindingText(key) or key) or L().KEY_NONE
end
function B:ClearBinding(which)
    if InCombatLockdown() then return end
    for _, key in ipairs({ GetBindingKey and GetBindingKey(bindingOf(which)) }) do if key then SetBinding(key, nil) end end
    if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
end
function B:CaptureBinding(which, done)
    ns.Radar:CaptureKey(function(combo)
        B:ClearBinding(which)
        SetBinding(combo, bindingOf(which))
        if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
        if done then done() end
    end)
end
function ForeverQoLPanel_Rolls(what)
    local F = ns.RollFrames
    if what == "last" then F:ShowLast()
    elseif what == "lists" then F:ToggleLists()
    elseif what == "book" then B:Toggle()
    elseif what == "options" and ns.Options then ns.Options:OpenPage("SEC_ROLLS") end
end
ns.OnLogin(function()
    BINDING_NAME_FOREVERQOLPANEL_ROLLS_LAST = L().ROLL_KEY_LAST
    BINDING_NAME_FOREVERQOLPANEL_ROLLS_LISTS = L().ROLL_KEY_LISTS
    BINDING_NAME_FOREVERQOLPANEL_ROLLS_BOOK = L().ROLL_KEY_BOOK
    BINDING_NAME_FOREVERQOLPANEL_ROLLS_OPTIONS = L().ROLL_KEY_OPTIONS
end)

function B:Toggle()
    local f = self:Frame()
    if f:IsShown() then f:Hide() else f:Show(); self:Draw() end
end
