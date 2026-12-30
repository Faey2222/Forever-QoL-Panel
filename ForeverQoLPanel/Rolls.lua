local _, ns = ...

-- Loot rolls: who picked what on each Need / Greed roll, their rolls and who got it. The data side: the rolls the
-- game opens, its loot history (every player's pick, roll and the winner), the loot lines in chat where the history
-- has nothing, the run (this dungeon or raid: who won what, every finished roll for the book), made-up rolls to try
-- it out, and sharing a result. The windows and lists are RollFrames.lua, the book RollBook.lua.
--
-- It only reads. It never rolls, passes or loots for you (a test roll's buttons only ever touch the made-up one).
local R = { drops = {}, recent = {} }
ns.Rolls = R

R.NEED, R.GREED, R.TRANSMOG, R.PASS, R.WAITING = "need", "greed", "transmog", "pass", "waiting"
R.RECENT = 8           -- finished rolls "show last rolls" can bring back
R.EXPIRE = 300         -- a roll that never finishes is dropped after five minutes

local function db() return ns.db.rolls end
R.db = db
local function readable(v) if v == nil or ns.Secret(v) then return nil end return v end
R.readable = readable
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if not ok then return nil end
    return readable(a), readable(b), readable(c), readable(d), readable(e)
end
R.call = call

function R.Now() return GetTime() end
function R.ItemID(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end
-- a name without colours, links or realm
function R.Plain(name)
    name = readable(name)
    if type(name) ~= "string" or name == "" then return nil end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    name = name:gsub("%-.*$", "")
    return name ~= "" and name or nil
end

-- your name: Forever may hide names in instances; the last one known is kept
local myName
function R.MyName()
    local n = R.Plain((UnitName("player")))
    if n then myName = n end
    return myName
end
function R.IsMe(p) return p and (p.isSelf or (p.name and p.name == R.MyName())) and true or false end

-- the class of a group member by name (for colours and icons)
function R.ClassOf(name)
    if not name then return nil end
    if name == R.MyName() then return select(2, UnitClass("player")) end
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local raid = IsInRaid and IsInRaid()
    for i = 1, n do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if R.Plain((UnitName(unit))) == name then return readable(select(2, UnitClass(unit))) end
    end
end

-- Drops ------------------------------------------------------------------------------------------------------------

local nextID = 0
function R.NewDrop(link)
    nextID = nextID + 1
    local d = { id = nextID, link = link, itemID = R.ItemID(link), players = {}, born = R.Now() }
    d.expireAt = d.born + R.EXPIRE
    table.insert(R.drops, d)
    return d
end

-- the oldest unfinished roll on this item that passes the test
local function findOpen(itemID, test)
    if not itemID then return nil end
    for _, d in ipairs(R.drops) do
        if not d.done and not d.demo and d.itemID == itemID and test(d) then return d end
    end
end
local function boundTo(enc, key)
    for _, d in ipairs(R.drops) do if d.enc == enc and d.key == key then return d end end
end

-- The run: this dungeon or raid -----------------------------------------------------------------------------------
-- Who won what (so the group sees who already had loot) and every finished roll for the book. A /reload keeps it;
-- another dungeon or raid starts a new one (a corpse run back into the same one does not).
local function run()
    local d = db()
    if type(d.run) ~= "table" or type(d.run.wins) ~= "table" then d.run = { wins = {}, log = {} } end
    d.run.log = d.run.log or {}
    return d.run
end
R.Run = run

function R:CheckRun()
    local ok, name, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if not ok then return end
    name, kind, id = readable(name), readable(kind), readable(id)
    if kind == nil or kind == "none" or id == nil then return end
    local r = run()
    if r.instance ~= id then
        db().run = { instance = id, name = name, wins = {}, log = {} }
        if ns.RollBook then ns.RollBook:Changed() end
    elseif name then
        r.name = name
    end
end
function R.RunName() return run().name end
function R.Log() return run().log end

-- how many items someone won this run before this one
function R.WinsBefore(d, name)
    local list = run().wins[name]
    local n = type(list) == "table" and #list or 0
    if d and d.counted and d.winner and d.winner.name == name then n = n - 1 end
    return math.max(0, n)
end

local function recordWin(d)
    if d.demo or d.counted or not (d.winner and d.winner.name) then return end
    d.counted = true
    local w = run().wins
    w[d.winner.name] = w[d.winner.name] or {}
    table.insert(w[d.winner.name], d.link or "?")
end

-- the boss a loot history item came from
local function bossName(enc)
    if not enc or not C_LootHistory then return nil end
    local list = call(C_LootHistory.GetAllEncounterInfos)
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if readable(e.encounterID) == enc then return readable(e.encounterName) end
    end
end

local function logEntry(d)
    local e = { t = time(), link = d.link, icon = d.icon, quality = d.quality, boss = d.boss or bossName(d.enc),
        allPassed = d.allPassed or nil, winner = d.winner and { name = d.winner.name, class = d.winner.class } or nil, picks = {} }
    for _, p in ipairs(d.players) do
        if p.kind ~= R.WAITING then
            table.insert(e.picks, { name = p.name, class = p.class, kind = p.kind, spec = p.spec, roll = p.roll, winner = p.winner or nil })
        end
    end
    return e
end
local function recordLog(d)
    if d.demo then return end
    if d.logged then
        -- rolls can still come in after the winner: the entry follows
        local e = logEntry(d)
        for k, v in pairs(e) do d.logged[k] = v end
    else
        d.logged = logEntry(d)
        table.insert(run().log, d.logged)
    end
    if ns.RollBook then ns.RollBook:Changed() end
end

-- Finished: a winner, or everyone passed
function R:CheckDone(d)
    if d.done or not (d.winner or d.allPassed) then
        if d.done and not d.demo then recordLog(d) end
        return
    end
    d.done, d.doneAt = true, R.Now()
    recordWin(d)
    recordLog(d)
    table.insert(R.recent, d)
    while #R.recent > R.RECENT do table.remove(R.recent, 1) end
    if self.OnDone then self:OnDone(d) end
end

function R:Changed()
    if ns.RollFrames then ns.RollFrames:Changed() end
end

-- Who picked what, best first: the winner, then Need (main spec before off spec), Greed, Pass, each by its roll; and
-- the names of those still choosing.
local RANK = { need = 1, transmog = 2, greed = 3, pass = 4, waiting = 5 }
function R.Rows(d)
    local list, waiting = {}, {}
    for _, p in ipairs(d.players) do
        if p.kind == R.WAITING then waiting[#waiting + 1] = p else list[#list + 1] = p end
    end
    table.sort(list, function(a, b)
        if (a.winner or false) ~= (b.winner or false) then return a.winner and true or false end
        local ra, rb = RANK[a.kind] or 9, RANK[b.kind] or 9
        if ra ~= rb then return ra < rb end
        if a.kind == R.NEED and (a.spec or "main") ~= (b.spec or "main") then return (a.spec or "main") == "main" end
        if (a.roll or -1) ~= (b.roll or -1) then return (a.roll or -1) > (b.roll or -1) end
        return (a.name or "") < (b.name or "")
    end)
    return list, waiting
end

-- your own pick on an item (nil before you picked)
function R.MyPick(d)
    for _, p in ipairs(d.players) do if R.IsMe(p) then return p.kind ~= R.WAITING and p.kind or nil end end
    return d.myPick
end

-- The game's loot history -----------------------------------------------------------------------------------------

local function kindOf(state)
    local S = (Enum and Enum.EncounterLootDropRollState) or {}
    if state == (S.NeedMainSpec or 0) or state == (S.NeedOffSpec or 1) then return R.NEED end
    if state == (S.Transmog or 2) then return R.TRANSMOG end
    if state == (S.Greed or 3) then return R.GREED end
    if state == (S.Pass or 5) then return R.PASS end
    return R.WAITING
end
local function specOf(state)
    local S = (Enum and Enum.EncounterLootDropRollState) or {}
    if state == (S.NeedMainSpec or 0) then return "main" end
    if state == (S.NeedOffSpec or 1) then return "off" end
end
local function finished(info) return type(readable(info.winner)) == "table" or readable(info.allPassed) == true end

function R:ApplyHistory(d, info)
    d.fromHistory = true
    local link = readable(info.itemHyperlink)
    if type(link) == "string" then d.link, d.itemID = link, R.ItemID(link) or d.itemID end
    local players = {}
    for _, r in ipairs(type(readable(info.rollInfos)) == "table" and info.rollInfos or {}) do
        local name = type(r) == "table" and R.Plain(r.playerName)
        if name then
            local state = readable(r.state)
            local cls = readable(r.playerClass)
            local roll = readable(r.roll)
            players[#players + 1] = { name = name, class = type(cls) == "string" and cls or R.ClassOf(name),
                guid = readable(r.playerGUID), kind = kindOf(state), spec = specOf(state),
                roll = type(roll) == "number" and roll or nil, winner = readable(r.isWinner) == true,
                isSelf = readable(r.isSelf) == true or nil }
            if readable(r.isSelf) == true then myName = name end
        end
    end
    -- an empty or hidden list keeps what chat said
    d.historyRows = #players > 0
    if d.historyRows then d.players = players end
    d.winner = nil
    local w = readable(info.winner)
    local wName = type(w) == "table" and R.Plain(w.playerName)
    for _, p in ipairs(d.players) do
        if p.winner or (wName and p.name == wName) then
            p.winner = true
            d.winner = { name = p.name, class = p.class, isSelf = p.isSelf }
        end
    end
    if wName and not d.winner then
        local cls = readable(w.playerClass)
        d.winner = { name = wName, class = type(cls) == "string" and cls or R.ClassOf(wName), isSelf = readable(w.isSelf) == true or nil }
    end
    d.allPassed = readable(info.allPassed) == true
    self:CheckDone(d)
end

local function historyDrops()
    local out = {}
    local H = C_LootHistory
    if not H then return out end
    local encounters = call(H.GetAllEncounterInfos)
    for _, e in ipairs(type(encounters) == "table" and encounters or {}) do
        local enc = readable(e.encounterID)
        local drops = enc and call(H.GetSortedDropsForEncounter, enc)
        for _, info in ipairs(type(drops) == "table" and drops or {}) do out[#out + 1] = { enc = enc, info = info } end
    end
    return out
end

function R:BindFromHistory(d)
    for _, h in ipairs(historyDrops()) do
        local key = readable(h.info.lootListKey)
        if key and not boundTo(h.enc, key) and not finished(h.info) and R.ItemID(readable(h.info.itemHyperlink)) == d.itemID then
            d.enc, d.key = h.enc, key
            self:ApplyHistory(d, h.info)
            return true
        end
    end
end

function R:OnHistoryDrop(enc, key)
    enc, key = readable(enc), readable(key)
    if not (enc and key and C_LootHistory) then return end
    local info = call(C_LootHistory.GetSortedInfoForDrop, enc, key)
    if type(info) ~= "table" then return end
    local d = boundTo(enc, key)
    if not d then
        local link = readable(info.itemHyperlink)
        d = findOpen(R.ItemID(link), function(x) return x.enc == nil end)
        if not d then
            if finished(info) then return end   -- an old one, not rolled on now
            d = R.NewDrop(type(link) == "string" and link or nil)
        end
        d.enc, d.key = enc, key
    end
    self:ApplyHistory(d, info)
    self:Changed()
end

-- A roll window opened / closed -----------------------------------------------------------------------------------

function R:OnStartRoll(rollID, rollTime)
    rollID = readable(rollID)
    if not rollID then return end
    for _, d in ipairs(self.drops) do if d.rollID == rollID then return end end
    local link = call(GetLootRollItemLink, rollID)
    link = type(link) == "string" and link or nil
    local d = findOpen(R.ItemID(link), function(x) return x.rollID == nil end)
    if not d then
        d = R.NewDrop(link)
        self:BindFromHistory(d)
    end
    d.rollID, d.open = rollID, true
    local ms = readable(rollTime)
    if type(ms) ~= "number" or ms <= 0 then
        local left = call(GetLootRollTimeLeft, rollID)
        ms = (type(left) == "number" and left > 0) and left or 60000
    end
    d.rollTime = ms / 1000
    d.rollEnds = R.Now() + d.rollTime
    local icon, _, _, quality, bop = call(GetLootRollItemInfo, rollID)
    d.icon = icon or d.icon
    if type(quality) == "number" then d.quality = quality end
    if bop ~= nil then d.bop = bop and true or false end
    self:Changed()
end

function R:OnRollClosed(rollID, all)
    rollID = readable(rollID)
    local changed
    for _, d in ipairs(self.drops) do
        if d.open and (all or d.rollID == rollID) then d.open = false; changed = true end
    end
    if changed then self:Changed() end
end

-- Loot lines in chat (only where the loot history has nothing) -----------------------------------------------------

-- a chat format of the game ("%s won: %s", "%2$s ...") as a pattern; the [Loot] links come off first
local function strip(line) return (line:gsub("|HlootHistory:[^|]*|h[^|]*|h%s*:?%s*", ""):gsub("|Hlootroll:[^|]*|h[^|]*|h", "")) end
function R.Pattern(format)
    if type(format) ~= "string" then return nil end
    format = strip(format)
    local order, n = {}, 0
    local pat = format:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
    pat = pat:gsub("%%(%d)%%%$([sd])", function(i, t) n = n + 1; order[n] = tonumber(i); return t == "d" and "(%d+)" or "(.+)" end)
    pat = pat:gsub("%%([sd])", function(t) n = n + 1; order[n] = n; return t == "d" and "(%d+)" or "(.+)" end)
    return { pat = "^" .. pat .. "$", order = order }
end
local function match(rule, line)
    local caps = { strip(line):match(rule.pat) }
    if #caps == 0 then return nil end
    local args = {}
    for k, idx in ipairs(rule.order) do args[idx] = caps[k] end
    return args
end
R.Match = match

-- { format name, English, what it means, who (arg index or "self"), item, roll }; the specific ones first
local RULES = {
    { "LOOT_ROLL_YOU_WON", "You won: %s", "won", "self", 1 },
    { "LOOT_ROLL_WON", "%s won: %s", "won", 1, 2 },
    { "LOOT_ROLL_ALL_PASSED", "Everyone passed on: %s", "allpassed", nil, 1 },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", nil, R.NEED, 3, 2, 1 },
    { "LOOT_ROLL_ROLLED_NEED", "Need Roll - %d for %s by %s", R.NEED, 3, 2, 1 },
    { "LOOT_ROLL_ROLLED_TRANSMOG", nil, R.TRANSMOG, 3, 2, 1 },
    { "LOOT_ROLL_ROLLED_GREED", "Greed Roll - %d for %s by %s", R.GREED, 3, 2, 1 },
    { "LOOT_ROLL_ROLLED_DE", "Disenchant Roll - %d for %s by %s", R.GREED, 3, 2, 1 },
    { "LOOT_ROLL_NEED_SELF", "You have selected Need for: %s", R.NEED, "self", 1 },
    { "LOOT_ROLL_TRANSMOG_SELF", nil, R.TRANSMOG, "self", 1 },
    { "LOOT_ROLL_GREED_SELF", "You have selected Greed for: %s", R.GREED, "self", 1 },
    { "LOOT_ROLL_DISENCHANT_SELF", nil, R.GREED, "self", 1 },
    { "LOOT_ROLL_PASSED_SELF_AUTO", "You automatically passed on: %s because you cannot loot that item.", R.PASS, "self", 1 },
    { "LOOT_ROLL_PASSED_SELF", "You passed on: %s", R.PASS, "self", 1 },
    { "LOOT_ROLL_NEED", "%s has selected Need for: %s", R.NEED, 1, 2 },
    { "LOOT_ROLL_TRANSMOG", nil, R.TRANSMOG, 1, 2 },
    { "LOOT_ROLL_GREED", "%s has selected Greed for: %s", R.GREED, 1, 2 },
    { "LOOT_ROLL_DISENCHANT", nil, R.GREED, 1, 2 },
    { "LOOT_ROLL_PASSED_AUTO", "%s automatically passed on: %s because he cannot loot that item.", R.PASS, 1, 2 },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "%s automatically passed on: %s because she cannot loot that item.", R.PASS, 1, 2 },
    { "LOOT_ROLL_PASSED", "%s passed on: %s", R.PASS, 1, 2 },
    { "LOOT_ROLL_LOST_ROLL", nil, "rolled", "self", 3, 2 },
}
local compiled
function R.Rules(get)
    get = get or function(name) return readable(rawget(_G, name)) end
    local out = {}
    for _, r in ipairs(RULES) do
        local f = get(r[1])
        if type(f) ~= "string" then f = r[2] end
        local p = R.Pattern(f)
        if p then out[#out + 1] = { p = p, kind = r[3], who = r[4], item = r[5], roll = r[6] } end
    end
    return out
end
local function rules()
    compiled = compiled or R.Rules()
    return compiled
end

-- what a loot line says: { kind, who, item, roll, mine } or nil
function R.ReadChat(line, list)
    line = readable(line)
    if type(line) ~= "string" or not line:find("item:", 1, true) then return nil end
    for _, rule in ipairs(list or rules()) do
        local args = match(rule.p, line)
        if args then
            local mine = rule.who == "self"
            local who = (not mine and rule.who) and args[rule.who] or nil
            local item = args[rule.item]
            -- some languages put the item first without numbering: whichever holds the link is the item
            if type(who) == "string" and type(item) == "string" and who:find("item:", 1, true) and not item:find("item:", 1, true) then
                who, item = item, who
            end
            return { kind = rule.kind, who = who, item = item, roll = rule.roll and tonumber(args[rule.roll]) or nil, mine = mine }
        end
    end
end

-- a pick or roll line (what "hide roll spam" hides): not the winner, not "everyone passed"
function R.IsSpam(line, list)
    local s = R.ReadChat(line, list)
    return s ~= nil and s.kind ~= "won" and s.kind ~= "allpassed"
end

local function chatCanFill(d) return not d.demo and (not d.fromHistory or not d.historyRows) end
local function chatDrop(itemID)
    local d = findOpen(itemID, chatCanFill)
    if d or not itemID then return d end
    if findOpen(itemID, function() return true end) then return nil end
    for i = #R.drops, 1, -1 do
        local x = R.drops[i]
        if x.done and x.itemID == itemID and chatCanFill(x) then return x end
    end
end

function R:ApplyChat(kind, name, item, roll, mine)
    local d = chatDrop(R.ItemID(item))
    if not d then return end
    local function player()
        for _, p in ipairs(d.players) do if p.name == name or (mine and p.isSelf) then return p end end
        local p = { name = name, kind = R.WAITING, class = R.ClassOf(name), isSelf = mine or nil }
        table.insert(d.players, p)
        return p
    end
    local late = d.done
    if kind == "allpassed" then
        d.allPassed = true
    elseif name then
        local p = player()
        if kind == "won" then
            p.winner = true
            d.winner = { name = name, class = p.class, isSelf = p.isSelf }
        else
            if not (late and p.kind ~= R.WAITING) then p.kind = kind end
            if d.winner and d.winner.name == name then p.winner = true end
            if roll and not (late and p.roll) then p.roll = roll end
        end
    end
    self:CheckDone(d)
    self:Changed()
end

function R:OnLootChat(line)
    local s = R.ReadChat(line)
    if not s or s.kind == "rolled" then return end
    local name = s.mine and (R.MyName() or "You") or R.Plain(s.who)
    self:ApplyChat(s.kind, name, s.item, s.roll, s.mine)
end

-- Housekeeping -----------------------------------------------------------------------------------------------------

-- takes out what finished a while ago (the frames say when they are done with an item: d.gone)
function R:Prune()
    local now, keep, changed = R.Now(), {}, false
    for _, d in ipairs(self.drops) do
        if d.gone or (not d.done and not d.open and now > (d.expireAt or now)) then changed = true else keep[#keep + 1] = d end
    end
    self.drops = keep
    return changed
end

-- Sharing a result --------------------------------------------------------------------------------------------------

function R.KindName(kind)
    local L = ns.L
    if kind == R.NEED then return L.ROLL_NEED elseif kind == R.GREED then return L.ROLL_GREED
    elseif kind == R.TRANSMOG then return L.ROLL_TRANSMOG elseif kind == R.PASS then return L.ROLL_PASS end
    return L.ROLL_WAITING
end
local function say(text) print("|cffffd100" .. ns.title .. "|r: " .. text) end
R.Say = say

function R.ShareText(d)
    local item = d.link or ns.L.ROLL_ITEM
    if d.allPassed then return ns.L.ROLL_SHARE_PASSED:format(item) end
    if not d.winner then return nil end
    local roll
    for _, p in ipairs(d.players) do if p.winner then roll = p.roll; break end end
    local how = ""
    for _, p in ipairs(d.players) do
        if p.winner then how = R.KindName(p.kind) end
    end
    return ns.L.ROLL_SHARE_WON:format(d.winner.name, item, how, roll and tostring(roll) or "?")
end
local function groupChat()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end
function R:Share(d)
    local text = R.ShareText(d)
    local chat = groupChat()
    if not (text and chat) or d.demo then
        if text then say(text) end
        return false
    end
    local ok = pcall(SendChatMessage, text, chat)
    if not ok then say(ns.L.ROLL_SHARE_BLOCKED) end
    d.shared = ok or nil
    return ok
end

-- Hiding roll spam in chat ------------------------------------------------------------------------------------------
function R.ChatFilter(_, _, line)
    local d = db()
    if not (d.enabled and d.hideSpam) then return false end
    return R.IsSpam(line)
end

-- Made-up rolls to try it out ----------------------------------------------------------------------------------------
-- A test roll plays like a real one: the window with Need / Greed / Pass you can click, the others pick one by one,
-- then the rolls, then the winner. Nothing of it is real loot, and nothing is sent anywhere.
R.TEST_ITEMS = {
    { 6448, 3, "INV_Misc_Cape_02" }, { 2059, 3, "INV_Pants_06" }, { 6220, 3, "INV_Sword_27" }, { 1155, 4, "INV_Staff_08" },
    { 7685, 2, "INV_Jewelry_Ring_15" },
}
R.TEST_NAMES = {
    { "Brakka", "WARRIOR" }, { "Elowen", "DRUID" }, { "Grimtusk", "HUNTER" }, { "Mira", "MAGE" }, { "Sylas", "ROGUE" },
    { "Thalia", "PRIEST" }, { "Korvak", "PALADIN" }, { "Zuli", "SHAMAN" }, { "Morgra", "WARLOCK" }, { "Fenric", "WARRIOR" },
}
local function testLink(item)
    local name = ns.L.ROLL_TEST_ITEM
    local _, link = ns.ItemInfo(item[1])
    if type(link) == "string" then return link end
    local q = item[2]
    local col = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or "|cff0070dd"
    return col .. "|Hitem:" .. item[1] .. "::::::::|h[" .. name .. "]|h|r"
end

-- n players (5 or 40), items: how many drop at once
function R:Test(n, items)
    n, items = n or 5, items or 1
    local me = R.MyName() or "You"
    local myClass = select(2, UnitClass("player"))
    self.testRun = (self.testRun or 0) + 1
    for k = 1, items do
        local item = R.TEST_ITEMS[(k + self.testRun - 2) % #R.TEST_ITEMS + 1]
        local d = R.NewDrop(testLink(item))
        d.demo, d.open = true, true
        d.icon = "Interface\\Icons\\" .. item[3]
        d.quality, d.bop = item[2], k % 2 == 1
        d.rollTime, d.rollEnds = 30, R.Now() + 30
        d.players = { { name = me, class = myClass, kind = R.WAITING, isSelf = true } }
        local script = {}
        for i = 1, n - 1 do
            local base = R.TEST_NAMES[(i - 1) % #R.TEST_NAMES + 1]
            local name = i <= #R.TEST_NAMES and base[1] or (base[1] .. i)
            d.players[#d.players + 1] = { name = name, class = base[2], kind = R.WAITING }
            -- who picks what, and when (Need for a few, Greed for most, Pass for some)
            local r = math.random()
            local kind = r < 0.25 and R.NEED or (r < 0.8 and R.GREED or R.PASS)
            script[#script + 1] = { at = 0.6 + math.random() * (n > 5 and 6 or 4), name = name, kind = kind,
                spec = kind == R.NEED and (math.random() < 0.7 and "main" or "off") or nil }
        end
        d.script, d.scriptT = script, 0
        -- made-up upgrades for the list: better, worse, an empty slot, one who cannot wear it, one still being read
        local SAMPLE = { 12, -27, math.huge, "no", "wait", -75, 117 }
        d.samplePrice = 1500 + 2750 * k
        d.upg = {}
        for i, p in ipairs(d.players) do d.upg[p.name] = SAMPLE[(i + k - 2) % #SAMPLE + 1] end
    end
    self:Changed()
end

-- made-up rolls: everyone picks now (you Greed), so the dice fall and the windows fold at once
function R:TestHurry()
    for _, d in ipairs(self.drops) do
        if d.demo and not d.done then
            for _, sc in ipairs(d.script or {}) do sc.at = math.min(sc.at, d.scriptT or 0) end
            for _, p in ipairs(d.players) do if R.IsMe(p) and p.kind == R.WAITING then p.kind = R.GREED end end
            d.open = false
        end
    end
    self:Changed()
end

-- the test window's buttons: your pick on a made-up roll
function R:TestPick(d, kind)
    if not (d and d.demo) or d.done then return end
    for _, p in ipairs(d.players) do
        if R.IsMe(p) and p.kind == R.WAITING then
            p.kind = kind
            if kind == R.NEED then p.spec = "main" end
        end
    end
    d.open = false
    self:Changed()
end

-- the made-up rolls go on: picks by their time, then the rolls and the winner once everyone picked (or time is up)
function R:TestTick(elapsed)
    local any
    for _, d in ipairs(self.drops) do
        if d.demo and not d.done then
            any = true
            d.scriptT = (d.scriptT or 0) + elapsed
            local changed
            for _, s in ipairs(d.script or {}) do
                if not s.done and d.scriptT >= s.at then
                    s.done = true
                    for _, p in ipairs(d.players) do
                        if p.name == s.name then p.kind, p.spec = s.kind, s.spec end
                    end
                    changed = true
                end
            end
            local left = (d.rollEnds or 0) - R.Now()
            local waiting = 0
            for _, p in ipairs(d.players) do if p.kind == R.WAITING then waiting = waiting + 1 end end
            -- you did not pick in time: passed
            if left <= 0 then
                for _, p in ipairs(d.players) do if p.kind == R.WAITING then p.kind = R.PASS end end
                d.open, waiting, changed = false, 0, true
            end
            if waiting == 0 and not d.rolledAt then d.rolledAt = d.scriptT; changed = true end
            -- a moment after the last pick the dice fall, a moment later the winner
            if d.rolledAt and not d.rolled and d.scriptT >= d.rolledAt + 0.8 then
                d.rolled = true
                local best
                for _, p in ipairs(d.players) do
                    if p.kind ~= R.PASS then
                        -- now and then a 100 or a 1, for the fun effects
                        local x = math.random()
                        p.roll = x < 0.08 and 100 or (x < 0.14 and 1 or math.random(2, 99))
                        local rank = (p.kind == R.NEED and 3 or 1) * 1000 + (p.kind == R.NEED and p.spec == "main" and 500 or 0) + p.roll
                        if not best or rank > best.rank then best = { p = p, rank = rank } end
                    end
                end
                changed = true
            end
            if d.rolled and not d.done and d.scriptT >= d.rolledAt + 2 then
                local best
                for _, p in ipairs(d.players) do
                    if p.roll then
                        local rank = (p.kind == R.NEED and 3 or 1) * 1000 + (p.kind == R.NEED and p.spec == "main" and 500 or 0) + p.roll
                        if not best or rank > best.rank then best = { p = p, rank = rank } end
                    end
                end
                if best then
                    best.p.winner = true
                    d.winner = { name = best.p.name, class = best.p.class, isSelf = best.p.isSelf }
                else
                    d.allPassed = true
                end
                self:CheckDone(d)
                changed = true
            end
            if changed then self:Changed() end
        end
    end
    return any
end

function R:EndTest()
    for _, d in ipairs(self.drops) do if d.demo then d.gone = true end end
    self:Prune()
    self:Changed()
end

-- A made-up run for the book's example: a few bosses, items and who won them
function R.SampleLog()
    local out, t = {}, time() - 3 * 3600
    local bosses = { ns.L.ROLL_BOSS_A, ns.L.ROLL_BOSS_B, ns.L.ROLL_BOSS_C }
    for b = 1, 3 do
        for k = 1, 2 do
            local item = R.TEST_ITEMS[(b * 2 + k) % #R.TEST_ITEMS + 1]
            local e = { t = t, link = testLink(item), icon = "Interface\\Icons\\" .. item[3], quality = item[2],
                boss = bosses[b], picks = {} }
            local best
            for i = 1, 5 do
                local who = R.TEST_NAMES[(b + k + i) % #R.TEST_NAMES + 1]
                local kind = (i + b) % 4 == 0 and R.PASS or ((i + k) % 3 == 0 and R.NEED or R.GREED)
                local p = { name = who[1], class = who[2], kind = kind, spec = kind == R.NEED and "main" or nil,
                    roll = kind ~= R.PASS and ((b * 37 + k * 11 + i * 23) % 99 + 1) or nil }
                e.picks[#e.picks + 1] = p
                if p.roll then
                    local rank = (kind == R.NEED and 1000 or 0) + p.roll
                    if not best or rank > best.rank then best = { p = p, rank = rank } end
                end
            end
            if best then best.p.winner = true; e.winner = { name = best.p.name, class = best.p.class } end
            out[#out + 1] = e
            t = t + 900
        end
    end
    return out
end

-- Events -------------------------------------------------------------------------------------------------------------

ns.OnLogin(function()
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "LOOT_HISTORY_UPDATE_DROP",
        "CHAT_MSG_LOOT", "PLAYER_ENTERING_WORLD" }) do pcall(f.RegisterEvent, f, e) end
    f:SetScript("OnEvent", function(_, event, a, b)
        if not db().enabled then return end
        ns.Debug.Call("Rolls", function()
            if event == "START_LOOT_ROLL" then R:OnStartRoll(a, b)
            elseif event == "CANCEL_LOOT_ROLL" then R:OnRollClosed(a)
            elseif event == "CANCEL_ALL_LOOT_ROLLS" then R:OnRollClosed(nil, true)
            elseif event == "LOOT_HISTORY_UPDATE_DROP" then R:OnHistoryDrop(a, b)
            elseif event == "CHAT_MSG_LOOT" then R:OnLootChat(a)
            elseif event == "PLAYER_ENTERING_WORLD" then
                R:CheckRun()
                -- after a /reload: rolls that were open already
                local open = call(GetActiveLootRollIDs)
                for _, id in ipairs(type(open) == "table" and open or {}) do R:OnStartRoll(id) end
            end
        end)
    end)
    if ChatFrame_AddMessageEventFilter then ChatFrame_AddMessageEventFilter("CHAT_MSG_LOOT", R.ChatFilter) end
end)
