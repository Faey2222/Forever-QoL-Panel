local _, ns = ...

-- Wealth: every character's gold over time, and a page in the options with what each has and a chart of how the
-- gold grew or shrank, by hours, days, weeks or months, for the characters you pick.
--
-- Kept in ns.db.wealth[key] = { realm, faction, name, pts = { time, copper, time, copper, ... } } (flat, to stay small):
-- a point whenever the gold changes, at most one per ten minutes (the newest replaces the one before within that);
-- older than a week one per hour, older than three months one per day.
local W = {}
ns.Wealth = W
W.STEP, W.HOURLY, W.DAILY = 600, 7 * 86400, 90 * 86400
W.UNITS = { hour = 48, day = 30, week = 26, month = 12 }   -- how many of each the chart shows
W.CHART_H = 190

local function L() return ns.L end
local function store() ns.db.wealth = ns.db.wealth or {}; return ns.db.wealth end
function W.Key(realm, faction, name) return (realm or "?") .. "|" .. (faction or "?") .. "|" .. (name or "?") end

-- a point for a character: its gold now
function W.Add(key, realm, faction, name, copper, t)
    t = t or time()
    local s = store()
    local e = s[key]
    if not e then e = { realm = realm, faction = faction, name = name, pts = {} }; s[key] = e end
    local p = e.pts
    local n = #p
    if n >= 2 and p[n] == copper then return end
    -- in the same ten minutes as the last point: that one moves on (never the first: it is where the change starts)
    if n >= 4 and math.floor(t / W.STEP) == math.floor(p[n - 1] / W.STEP) then p[n - 1], p[n] = t, copper return end
    p[n + 1], p[n + 2] = t, copper
end

function W.Record()
    local realm, faction, name = ns.Realm(), UnitFactionGroup("player"), UnitName("player")
    if not (realm and realm ~= "" and faction and name) then return end
    W.Add(W.Key(realm, faction, name), realm, faction, name, GetMoney())
end

-- older points thinned out: hourly after a week, daily after three months
function W.Thin(now)
    now = now or time()
    for _, e in pairs(store()) do
        local p, out = e.pts, {}
        local lastBucket
        for i = 1, #p, 2 do
            local t, m = p[i], p[i + 1]
            local age = now - t
            local size = age > W.DAILY and 86400 or (age > W.HOURLY and 3600 or nil)
            local bucket = size and math.floor(t / size) .. ":" .. size or nil
            if bucket and bucket == lastBucket then out[#out - 1], out[#out] = t, m
            else out[#out + 1], out[#out + 2] = t, m end
            lastBucket = bucket
        end
        e.pts = out
    end
end

-- characters known from the gold list get their present gold as a first point
function W.Seed()
    local s = store()
    for realm, factions in pairs(ns.db.gold or {}) do
        for faction, chars in pairs(factions) do
            for name, e in pairs(chars) do
                local key = W.Key(realm, faction, name)
                if not s[key] and realm ~= "" and type(e.money) == "number" then W.Add(key, realm, faction, name, e.money) end
                if s[key] then s[key].class = e.class end
            end
        end
    end
end

-- a character's gold at a time (the last point up to it), or nil before its first
local function at(p, t)
    local v
    for i = 1, #p, 2 do
        if p[i] <= t then v = p[i + 1] else break end
    end
    return v
end
W.At = at

-- the edges of the chart's steps, oldest first: n + 1 times, the last one now
function W.Edges(unit, now)
    now = now or time()
    local n = W.UNITS[unit] or 30
    local edges = {}
    local d = date("*t", now)
    local start
    if unit == "hour" then
        start = time({ year = d.year, month = d.month, day = d.day, hour = d.hour, min = 0, sec = 0 })
        for i = n - 1, 0, -1 do edges[#edges + 1] = start - i * 3600 end
    elseif unit == "day" then
        for i = n - 1, 0, -1 do edges[#edges + 1] = time({ year = d.year, month = d.month, day = d.day - i, hour = 0 }) end
    elseif unit == "week" then
        -- weeks start on Monday
        local back = (d.wday + 5) % 7
        for i = n - 1, 0, -1 do edges[#edges + 1] = time({ year = d.year, month = d.month, day = d.day - back - 7 * i, hour = 0 }) end
    else
        for i = n - 1, 0, -1 do edges[#edges + 1] = time({ year = d.year, month = d.month - i, day = 1, hour = 0 }) end
    end
    edges[#edges + 1] = now
    return edges
end

-- The chart's data for the picked characters: per step its start, end, the gold at its end and the change in it.
-- known: false for a step before anything was recorded.
function W.Series(keys, unit, now)
    now = now or time()
    local edges = W.Edges(unit, now)
    local list = {}
    local s = store()
    -- upTo: a character first recorded before then counts from its first point (the change starts there)
    local function total(t, upTo)
        local sum, any = 0, false
        for _, key in ipairs(keys) do
            local e = s[key]
            local v = e and at(e.pts, t)
            if not v and upTo and e and e.pts[1] and e.pts[1] <= upTo then v = e.pts[2] end
            if v then sum, any = sum + v, true end
        end
        return any and sum or nil
    end
    for i = 1, #edges - 1 do
        local a, b = edges[i], edges[i + 1]
        local va, vb = total(a, b), total(b)
        list[i] = { from = a, to = b, value = vb, change = (va and vb) and (vb - va) or (vb and 0 or nil), known = vb ~= nil }
    end
    return list
end

-- the characters of the realm you are on (both factions), richest first: { key, entry, gold now }
local function here(e)
    local realm = ns.Realm()
    return not realm or realm == "" or e.realm == realm
end
function W.Characters()
    local out = {}
    for key, e in pairs(store()) do
        if here(e) then out[#out + 1] = { key = key, e = e, gold = e.pts[#e.pts] or 0 } end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end
function W.Picked()
    local off = ns.db.wealthOff or {}
    local keys = {}
    for _, c in ipairs(W.Characters()) do if not off[c.key] then keys[#keys + 1] = c.key end end
    return keys
end
function W.Since()
    local first
    for _, e in pairs(store()) do if here(e) and e.pts[1] and (not first or e.pts[1] < first) then first = e.pts[1] end end
    return first
end

-- The view on the options page ----------------------------------------------------------------------------------------

local function money(c, short)
    local neg = c < 0
    c = math.abs(c)
    local g = math.floor(c / 10000)
    local t
    if short and g >= 1000 then t = string.format("%.1fk", g / 1000):gsub("%.0k", "k")
    elseif g > 0 then t = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)) .. "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
        .. (short and "" or (" " .. math.floor(c / 100) % 100 .. "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"))
    else t = math.floor(c / 100) % 100 .. "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t" end
    if short and g >= 1000 then t = t .. "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t" end
    return (neg and "-" or "") .. t
end
W.Money = money

local function label(unit, t)
    if unit == "hour" then return date("%H:%M", t) end
    if unit == "month" then return date("%m/%y", t) end
    return date("%d.%m.", t)
end

local function toggle(parent, text, onClick)
    local b = ns.UI.Button(parent, 74, 22, text)
    b:SetScript("OnClick", onClick)
    return b
end

function W.MakeView(parent)
    local v = CreateFrame("Frame", nil, parent)
    v:SetSize(500, 400)
    v.units = {}
    local prev
    for _, u in ipairs({ "hour", "day", "week", "month" }) do
        local b = toggle(v, "", function() ns.db.wealthUnit = u; W.FillView(v, v.width) end)
        b.unit = u
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, 0) end
        v.units[#v.units + 1] = b
        prev = b
    end
    v.none = toggle(v, "", function()
        ns.db.wealthOff = {}
        for _, c in ipairs(W.Characters()) do ns.db.wealthOff[c.key] = true end
        W.FillView(v, v.width)
    end)
    v.none:SetPoint("TOPRIGHT", 0, 0)
    v.all = toggle(v, "", function() ns.db.wealthOff = {}; W.FillView(v, v.width) end)
    v.all:SetPoint("RIGHT", v.none, "LEFT", -4, 0)
    v.sum = v:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    v.sum:SetPoint("TOPLEFT", 0, -32)
    v.sum:SetJustifyH("LEFT")
    v.chart = CreateFrame("Frame", nil, v)
    v.chart:SetPoint("TOPLEFT", 46, -56)
    v.chart.bg = v.chart:CreateTexture(nil, "BACKGROUND")
    v.chart.bg:SetAllPoints()
    v.chart.bg:SetColorTexture(0, 0, 0, 0.25)
    v.chart.zero = v.chart:CreateTexture(nil, "BORDER")
    v.chart.zero:SetColorTexture(1, 1, 1, 0.25)
    v.chart.zero:SetHeight(1)
    v.grid, v.ylab, v.xlab, v.bars, v.lines, v.dots, v.hits = {}, {}, {}, {}, {}, {}, {}
    v.empty = v.chart:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    v.empty:SetPoint("CENTER")
    v.rows = {}
    return v
end

local function pool(list, make, i)
    list[i] = list[i] or make()
    list[i]:Show()
    return list[i]
end

-- Fills the view; returns its height
function W.FillView(v, width)
    width = width or v.width or 500
    v.width = width
    local unit = ns.db.wealthUnit or "day"
    for _, b in ipairs(v.units) do
        local names = { hour = L().WEALTH_HOURS, day = L().WEALTH_DAYS, week = L().WEALTH_WEEKS, month = L().WEALTH_MONTHS }
        b:SetText(names[b.unit])
        if b.SetSelected then b:SetSelected(b.unit == unit) end
        b:SetAlpha(b.unit == unit and 1 or 0.6)
    end
    v.all:SetText(L().WEALTH_ALL)
    v.none:SetText(L().WEALTH_NONE)
    local keys = W.Picked()
    local series = W.Series(keys, unit)
    -- the sum line: what the picked have now, and the change in the time shown
    local now, change, firstKnown = 0, 0, nil
    for _, s in ipairs(series) do
        if s.known then now = s.value; change = change + (s.change or 0); firstKnown = firstKnown or s end
    end
    local col = change > 0 and "|cff1eff00+" or (change < 0 and "|cffff3030" or "|cffa0a0a0")
    v.sum:SetText(L().WEALTH_TOTAL:format(money(now)) .. "     " .. L().WEALTH_CHANGE:format(col .. money(change) .. "|r"))
    -- the chart
    local c = v.chart
    local cw, ch = width - 50, W.CHART_H
    c:SetSize(cw, ch)
    local lo, hi = 0, 0
    local maxChange = 1
    for _, s in ipairs(series) do
        if s.known then
            lo, hi = math.min(lo, s.value), math.max(hi, s.value)
            maxChange = math.max(maxChange, math.abs(s.change or 0))
        end
    end
    if hi <= lo then hi = lo + 10000 end
    local n = #series
    local slot = cw / n
    -- the gold as a line (scale hi..lo), the change as bars from the middle (scale maxChange)
    local function yValue(val) return (val - lo) / (hi - lo) * (ch - 16) + 8 end
    local mid = ch * 0.5
    c.zero:ClearAllPoints()
    c.zero:SetPoint("LEFT", c, "BOTTOMLEFT", 0, mid)
    c.zero:SetPoint("RIGHT", c, "BOTTOMRIGHT", 0, mid)
    for i = 1, 3 do
        local g = pool(v.grid, function() local t = c:CreateTexture(nil, "BORDER"); t:SetColorTexture(1, 1, 1, 0.06); t:SetHeight(1); return t end, i)
        local yy = 8 + (i - 1) / 2 * (ch - 16)
        g:ClearAllPoints()
        g:SetPoint("LEFT", c, "BOTTOMLEFT", 0, yy)
        g:SetPoint("RIGHT", c, "BOTTOMRIGHT", 0, yy)
        local yl = pool(v.ylab, function() local f = v:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); f:SetJustifyH("RIGHT"); return f end, i)
        yl:ClearAllPoints()
        yl:SetPoint("RIGHT", c, "BOTTOMLEFT", -4, yy)
        yl:SetText(money(lo + (hi - lo) * (i - 1) / 2, true))
    end
    local prevX, prevY
    local lineN, labelN = 0, 0
    local every = math.max(1, math.ceil(n / 8))
    for i, s in ipairs(series) do
        local x = (i - 0.5) * slot
        local bar = pool(v.bars, function() return c:CreateTexture(nil, "ARTWORK") end, i)
        bar:ClearAllPoints()
        local h = s.known and math.abs(s.change or 0) / maxChange * (ch * 0.45) or 0
        bar:SetWidth(math.max(2, slot * 0.6))
        bar:SetHeight(math.max(1, h))
        if (s.change or 0) >= 0 then
            bar:SetColorTexture(0.12, 1, 0, s.known and 0.45 or 0)
            bar:SetPoint("BOTTOM", c, "BOTTOMLEFT", x, mid)
        else
            bar:SetColorTexture(1, 0.19, 0.19, 0.5)
            bar:SetPoint("TOP", c, "BOTTOMLEFT", x, mid)
        end
        if s.known then
            local y = yValue(s.value)
            if prevX then
                lineN = lineN + 1
                local ln = pool(v.lines, function() local l = c:CreateLine(nil, "OVERLAY"); l:SetColorTexture(1, 0.82, 0.2, 1); l:SetThickness(2); return l end, lineN)
                ln:SetStartPoint("BOTTOMLEFT", c, prevX, prevY)
                ln:SetEndPoint("BOTTOMLEFT", c, x, y)
            end
            local dot = pool(v.dots, function() local t = c:CreateTexture(nil, "OVERLAY"); t:SetTexture("Interface\\Buttons\\WHITE8x8"); t:SetVertexColor(1, 0.82, 0.2); t:SetSize(4, 4); return t end, i)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", c, "BOTTOMLEFT", x, y)
            prevX, prevY = x, y
        elseif v.dots[i] then
            v.dots[i]:Hide()
        end
        -- pointing at a step: when, how much, the change
        local hit = pool(v.hits, function()
            local b = CreateFrame("Frame", nil, c)
            b:EnableMouse(true)
            b.hl = b:CreateTexture(nil, "BACKGROUND")
            b.hl:SetAllPoints()
            b.hl:SetColorTexture(1, 1, 1, 0.07)
            b.hl:Hide()
            b:SetScript("OnEnter", function(self)
                self.hl:Show()
                local d = self.data
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(label(self.unit, d.from) .. " – " .. label(self.unit, d.to))
                if d.known then
                    GameTooltip:AddDoubleLine(L().WEALTH_GOLD, money(d.value), 1, 0.82, 0, 1, 1, 1)
                    local chg = d.change or 0
                    GameTooltip:AddDoubleLine(L().WEALTH_DELTA, (chg >= 0 and "+" or "") .. money(chg), 1, 0.82, 0,
                        chg >= 0 and 0.12 or 1, chg >= 0 and 1 or 0.19, chg >= 0 and 0 or 0.19)
                else
                    GameTooltip:AddLine(L().WEALTH_NODATA, 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
            return b
        end, i)
        hit.data, hit.unit = s, unit
        hit:ClearAllPoints()
        hit:SetPoint("TOPLEFT", c, "TOPLEFT", (i - 1) * slot, 0)
        hit:SetSize(slot, ch)
        if (i - 1) % every == 0 or i == n then
            labelN = labelN + 1
            local xl = pool(v.xlab, function() return v:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") end, labelN)
            xl:ClearAllPoints()
            xl:SetPoint("TOP", c, "BOTTOMLEFT", x, -3)
            xl:SetText(label(unit, s.from))
        end
    end
    for i = n + 1, #v.bars do v.bars[i]:Hide() end
    for i = n + 1, #v.hits do v.hits[i]:Hide() end
    for i = lineN + 1, #v.lines do v.lines[i]:Hide() end
    for i = labelN + 1, #v.xlab do v.xlab[i]:Hide() end
    for i = n + 1, #v.dots do v.dots[i]:Hide() end
    local since = W.Since()
    v.empty:SetText(#keys == 0 and L().WEALTH_PICK or "")
    -- the characters: a box each to pick it, its gold now
    local y = 56 + ch + 22
    v.since = v.since or v:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    v.since:ClearAllPoints()
    v.since:SetPoint("TOPLEFT", 0, -y)
    v.since:SetText(since and L().WEALTH_SINCE:format(date("%d.%m.%Y", since)) or "")
    y = y + 18
    local off = ns.db.wealthOff or {}
    local colW = math.floor(width / 2)
    for i, ch2 in ipairs(W.Characters()) do
        local r = pool(v.rows, function()
            local b = CreateFrame("CheckButton", nil, v, "UICheckButtonTemplate")
            b:SetSize(22, 22)
            b.name = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.name:SetPoint("LEFT", b, "RIGHT", 2, 0)
            b.name:SetJustifyH("LEFT")
            b.gold = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.gold:SetJustifyH("RIGHT")
            b:SetScript("OnClick", function(self)
                ns.db.wealthOff = ns.db.wealthOff or {}
                ns.db.wealthOff[self.key] = not self:GetChecked() or nil
                W.FillView(v, v.width)
            end)
            return b
        end, i)
        r.key = ch2.key
        r:SetChecked(not off[ch2.key])
        local e = ch2.e
        local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class or ""]
        local nm = (cc and cc.colorStr) and ("|c" .. cc.colorStr .. (e.name or "?") .. "|r") or (e.name or "?")
        r.name:SetText(nm)
        r.name:Show(); r.gold:Show()
        local col2, row = (i - 1) % 2, math.floor((i - 1) / 2)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", v, "TOPLEFT", col2 * colW, -(y + row * 24))
        r.gold:ClearAllPoints()
        r.gold:SetPoint("RIGHT", v, "TOPLEFT", col2 * colW + colW - 12, -(y + row * 24 + 11))
        r.gold:SetText(money(ch2.gold))
    end
    local count = #W.Characters()
    for i = count + 1, #v.rows do v.rows[i]:Hide(); v.rows[i].name:Hide(); v.rows[i].gold:Hide() end
    return y + math.ceil(count / 2) * 24 + 8
end

ns.OnLogin(function()
    W.Seed()
    W.Thin()
    W.Record()
end)
ns.On("PLAYER_MONEY", function() if ns.db then W.Record() end end)
