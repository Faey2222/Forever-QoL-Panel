local ADDON, ns = ...

ns.name = ADDON
ns.title = "Readycheck"                              -- short, in chat lines and window titles
ns.fullTitle = "Readycheck – Quality of Life Tools"
ns.subtitle = "Quality of Life Tools"   -- formerly "Forever QoL Panel" (folder and saved data keep that name)
ns.WEBSITE = "www.readycheck.org"
ns.VERSION = "2.7.0"   -- the setup wizard shows the pages of features newer than the last version seen
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"

function ns.Tex(name)
    return ns.MEDIA .. name .. ".tga"
end

-- The map and the quest log must only ever be opened by the game's own code: opened by addon code, the map's pins
-- stay tainted for the session and the game blocks them (SetPassThroughButtons), even when the map is opened with M.
-- A "/run" line in a macro counts as addon code too ("ForceTaint_Strong") - so the secure covers click one of the
-- game's own buttons instead ("/click"), and its own code opens the map or quest log.
local OPENERS = {
    map = { "MiniMapWorldMapButton", "WorldMapMicroButton", "QuestLogMicroButton" },
    quests = { "QuestLogMicroButton", "MiniMapWorldMapButton", "WorldMapMicroButton" },
    character = { "CharacterMicroButton" },
}

-- the character window on its currency tab: the micro button, then the tab named like the currencies (looked up, the
-- tab's number differs between game versions)
function ns.CurrencyMacro()
    local base = ns.OpenerMacro("character")
    if not base then return end
    local names = {}
    for _, g in ipairs({ "CURRENCY", "TOKENS" }) do
        local v = rawget(_G, g)
        if type(v) == "string" then names[v] = true end
    end
    for i = 1, 8 do
        local tab = rawget(_G, "CharacterFrameTab" .. i)
        if type(tab) == "table" and tab.GetText and tab:IsShown() then
            local ok, text = pcall(tab.GetText, tab)
            if ok and type(text) == "string" and names[text] then return base .. "\n/click CharacterFrameTab" .. i end
        end
    end
end

-- All bags through the game's own bag buttons. Opened by addon code (ToggleAllBags), the item buttons in them count as
-- the addon's, and the game then refuses to use an item with a right click (UseContainerItem). A click on the backpack
-- closes every bag when it is open; else it opens, and with separate bags the others that are still closed after it.
-- Another addon in charge of the bags (it replaced ToggleAllBags) opens them all with the backpack.
-- Which bags are open is read from the windows only (IsShown, GetID). Never through the game's own bag functions, not
-- even IsBagOpen: the first call of a session builds the game's list of bag windows, and built by addon code (2.4.1 to
-- 2.4.4, at every login) that list made every bag opened later the addon's, with items that could not be used.
local function bagOpen(bag)
    local combined = rawget(_G, "ContainerFrameCombinedBags")
    if type(combined) == "table" and combined:IsShown() and bag <= 4 then return true end
    for i = 1, 13 do
        local f = rawget(_G, "ContainerFrame" .. i)
        if type(f) == "table" and f:IsShown() and f:GetID() == bag then return true end
    end
    return false
end
function ns.BagsMacro()
    local function button(name)
        local b = rawget(_G, name)
        return type(b) == "table" and b.Click and "/click " .. name or nil
    end
    local backpack = button("MainMenuBarBackpackButton")
    if not backpack then return end
    if bagOpen(0) or (issecurevariable and not issecurevariable("ToggleAllBags")) then return backpack end
    local lines = { backpack }
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    local ok, combined = pcall(get, "combinedBags")
    for bag = (ok and combined == "1") and 5 or 1, 5 do
        local click = button(bag == 5 and "CharacterReagentBag0Slot" or ("CharacterBag" .. (bag - 1) .. "Slot"))
        if click and not bagOpen(bag) then lines[#lines + 1] = click end
    end
    return table.concat(lines, "\n")
end

function ns.OpenerMacro(kind)
    for _, name in ipairs(OPENERS[kind] or {}) do
        local b = rawget(_G, name)
        if type(b) == "table" and b.Click then return "/click " .. name, name end
    end
end

-- Secret values: Forever hides some values from addons (aura tooltips, combat data). They can be passed on, but
-- comparing or reading them throws, so every value read from a tooltip is checked first.
function ns.Secret(v)
    return issecretvalue ~= nil and v ~= nil and issecretvalue(v) or false
end

-- API across client generations: Forever has the modern C_Item / C_Spell namespaces, the old globals are gone.
function ns.ItemInfo(item)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(item) end
    if GetItemInfo then return GetItemInfo(item) end
end

function ns.ItemCount(item, bank)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(item, bank) or 0 end
    return GetItemCount and GetItemCount(item, bank) or 0
end

-- The character's full name. Forever characters have a first and a last name; the client keeps the last name where
-- other clients keep the realm ("Kelandrik-Avornbart"), and mail needs both. What each API returns is noted in the
-- debug data.
function ns.FullName()
    local name, suffix = UnitName("player")
    local fn, fr
    if UnitFullName then fn, fr = UnitFullName("player") end
    local gun = GetUnitName and GetUnitName("player", true)
    if ns.Debug and ns.Debug.Set then
        ns.Debug.Set("names", { unitName = name, unitSuffix = suffix, fullName = fn, fullRealm = fr, getUnitName = gun,
            realm = GetRealmName and GetRealmName(), normalized = GetNormalizedRealmName and GetNormalizedRealmName() })
    end
    -- a last name has no spaces; realm names like "CAMWOW EU4 Realm 6 PvP" do
    local function lastName(v) return v and v ~= "" and v ~= GetRealmName() and not v:find(" ", 1, true) and v or nil end
    local last = lastName(suffix) or lastName(fr) or lastName(gun and gun:match("%-(.+)$"))
    -- mail takes "First Last" with a space (the hyphen is only the client's internal spelling)
    if last and name then return name .. " " .. last end
    return name
end

-- The realm's name. Forever's client may answer "" (right after loading, and lately at all times; up to 1.6.0 the gold
-- overview then filed the character under an empty realm). Then: the other realm functions, else the realm where
-- this character is known already (from earlier logins), else the last known name. nil when nothing is known.
local function plainName(v) return type(v) == "string" and not ns.Secret(v) and v ~= "" and v or nil end
-- The server's number in the character's GUID ("Player-<server>-<id>"): the same for all characters of a realm. Which
-- realm it stands for is learned whenever the realm's name is known (ns.db.realmIds) - so a new character finds its
-- realm even while the game answers "".
function ns.ServerID()
    local g = UnitGUID and plainName(UnitGUID("player"))
    return g and g:match("^Player%-(%d+)%-") or nil
end
-- The key a character's own data is kept under: its GUID. First name and realm are not enough - the game answers ""
-- for the realm, so two characters with the same first name shared one entry (the new one's spells counted as seen).
function ns.OldCharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end
function ns.CharKey()
    local g = UnitGUID and plainName(UnitGUID("player"))
    return g and g:match("^Player%-") and g or ns.OldCharKey()
end
local function learn(r)
    local sid = ns.ServerID()
    if not (r and sid and ns.db) then return end
    ns.db.realmIds = ns.db.realmIds or {}
    ns.db.realmIds[sid] = r
end
ns.LearnRealm = learn
function ns.Realm()
    local r = plainName(GetRealmName and GetRealmName()) or plainName(GetNormalizedRealmName and GetNormalizedRealmName())
    if r then learn(r) end
    local sid = not r and ns.db and ns.db.realmIds and ns.ServerID()
    if sid then r = plainName(ns.db.realmIds[sid]) end
    if not r and ns.db and ns.db.gold then
        local me, faction = UnitName("player"), UnitFactionGroup("player")
        local found
        for realm, factions in pairs(ns.db.gold) do
            if realm ~= "" and realm ~= "?" and faction and factions[faction] and factions[faction][me] then
                if found and found ~= realm then found = nil; break end
                found = realm
            end
        end
        r = found
        if r then learn(r) end
    end
    if r then ns.lastRealm = r end
    if ns.Debug and ns.db and ns.db.debug and not ns.realmNoted then
        ns.realmNoted = true
        local fn, fr = nil, nil
        if UnitFullName then fn, fr = UnitFullName("player") end
        ns.Debug.Set("realmApis", { realm = tostring(GetRealmName and GetRealmName()),
            normalized = tostring(GetNormalizedRealmName and GetNormalizedRealmName()), fullRealm = tostring(fr),
            id = tostring(GetRealmID and GetRealmID()), server = tostring(ns.ServerID()), used = tostring(r or ns.lastRealm) })
    end
    return r or ns.lastRealm
end

-- Characters filed under an empty realm (see above) go to their real one: the realm where that character is known
-- already (the character playing now: the current realm); the newer entry (higher level, else the empty realm's)
-- wins. Characters known nowhere else stay where they are until their realm can be told. Same for item counts.
function ns.FixEmptyRealm()
    local here = ns.Realm()
    if not here or here == "" then return end
    local gold, items = ns.db.gold or {}, ns.db.items or {}
    local me, myFaction = UnitName("player"), UnitFactionGroup("player")
    local function home(faction, name)
        if name == me and faction == myFaction then return here end
        local found
        for realm, factions in pairs(gold) do
            if realm ~= "" and realm ~= "?" and factions[faction] and factions[faction][name] then
                if found then return nil end       -- known on two realms: no telling
                found = realm
            end
        end
        return found
    end
    local moved = 0
    for faction, chars in pairs(gold[""] or {}) do
        for name, e in pairs(chars) do
            local realm = home(faction, name)
            if realm then
                gold[realm] = gold[realm] or {}
                gold[realm][faction] = gold[realm][faction] or {}
                local old = gold[realm][faction][name]
                if not old or (e.level or 0) >= (old.level or 0) then gold[realm][faction][name] = e end
                chars[name] = nil
                moved = moved + 1
            end
        end
        if next(chars) == nil then gold[""][faction] = nil end
    end
    if gold[""] and next(gold[""]) == nil then gold[""] = nil end
    for _, bad in ipairs({ "", "?" }) do
        for key, c in pairs(items[bad] or {}) do
            local faction, name = key:match("^(.-):(.+)$")
            local realm = faction and home(faction, name)
            if realm then
                items[realm] = items[realm] or {}
                items[realm][key] = c
                items[bad][key] = nil
            end
        end
        if items[bad] and next(items[bad]) == nil then items[bad] = nil end
    end
    if moved > 0 and ns.Debug then ns.Debug.Set("emptyRealmFixed", moved) end
end

-- A realm name as its type only: "CAMWOW EU4 Realm 6 PvP" -> "PvP", "CAMWOW EU5 Realm 9 RP PvP" -> "RP-PvP"
function ns.ShortRealm(realm)
    if not realm then return nil end
    local kind = realm:match("Realm%s+%d+%s+(.+)$")
    if kind then return (kind:gsub("%s+", "-")) end
    return realm
end

-- First and last name of a known character (the first name alone until it has logged in with 1.2.0)
function ns.CharName(name, e)
    return e and e.full and (e.full:gsub("%-", " ", 1)) or name
end

-- Characters the addon knows (from the gold overview): { realm, faction, name, entry }, sorted by realm and name.
function ns.Characters()
    local list = {}
    for realm, factions in pairs(ns.db.gold or {}) do
        for faction, chars in pairs(factions) do
            for name, e in pairs(chars) do list[#list + 1] = { realm, faction, name, e } end
        end
    end
    table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[3] < b[3] end)
    return list
end

-- A character filed under the wrong realm (an empty one: the game did not tell it) goes to another: gold overview
-- (also the mail list) and bag counts; the newer entry wins. The character playing now: its server learns the realm.
function ns.MoveCharacter(from, faction, name, to)
    if not (to and to ~= "" and from ~= to) then return end
    local gold = ns.db.gold or {}
    local e = gold[from] and gold[from][faction] and gold[from][faction][name]
    if e then
        gold[to] = gold[to] or {}
        gold[to][faction] = gold[to][faction] or {}
        local old = gold[to][faction][name]
        if not old or (e.level or 0) >= (old.level or 0) then gold[to][faction][name] = e end
        gold[from][faction][name] = nil
        if next(gold[from][faction]) == nil then gold[from][faction] = nil end
        if next(gold[from]) == nil then gold[from] = nil end
    end
    local items, key = ns.db.items, faction .. ":" .. name
    if items and items[from] and items[from][key] then
        items[to] = items[to] or {}
        items[to][key] = items[from][key]
        items[from][key] = nil
        if next(items[from]) == nil then items[from] = nil end
    end
    if name == UnitName("player") and faction == UnitFactionGroup("player") then
        learn(to)
        ns.lastRealm = to
    end
end

-- Forgets a character that no longer exists: gold overview (also the mail list), bag counts, session, action bar.
function ns.RemoveCharacter(realm, faction, name)
    local g = ns.db.gold and ns.db.gold[realm]
    local guid = g and g[faction] and g[faction][name] and g[faction][name].guid
    if g and g[faction] then g[faction][name] = nil end
    if ns.db.items and ns.db.items[realm] then ns.db.items[realm][faction .. ":" .. name] = nil end
    for _, key in ipairs({ name .. "-" .. realm, guid }) do
        if ns.db.session then ns.db.session[key] = nil end
        if ns.db.actionbar and ns.db.actionbar.seen then ns.db.actionbar.seen[key] = nil end
        if ns.db.beasts and ns.db.beasts.known then ns.db.beasts.known[key] = nil end
    end
end

-- Money with coin icons ("9 [silver] 20 [copper]"), like the game shows it. Forever has no GetCoinTextureString, so
-- the string is built here. size: icon size, 0 = the font's height.
function ns.Money(c, size)
    c = math.floor(c or 0)
    size = size or 0
    local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local function coin(n, kind)
        return n .. "|TInterface\\MoneyFrame\\UI-" .. kind .. "Icon:" .. size .. ":" .. size .. ":2:0|t"
    end
    local parts = {}
    if g > 0 then parts[#parts + 1] = coin(BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g, "Gold") end
    if s > 0 then parts[#parts + 1] = coin(s, "Silver") end
    if k > 0 or #parts == 0 then parts[#parts + 1] = coin(k, "Copper") end
    return table.concat(parts, " ")
end

function ns.ItemIcon(item)
    if C_Item and C_Item.GetItemIconByID then
        local icon = C_Item.GetItemIconByID(item)
        if icon then return icon end
    end
    if GetItemIcon then return GetItemIcon(item) end
    return select(10, ns.ItemInfo(item))
end

function ns.SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return GetSpellInfo and (GetSpellInfo(id))
end

function ns.SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    return GetSpellInfo and select(3, GetSpellInfo(id))
end

ns.defaults = {
    panel = {
        enabled = true,
        xpbar = true,            -- our XP bar replaces Blizzard's
        skin = "classic",        -- classic (Forever's bronze frame), modern (flat, thin border)
        corners = "square",      -- modern skin: square, round
        border = 2,              -- border width: 1 thin, 2 normal, 3 thick
        position = "top",        -- top, bottom (mirrored)
        style = "edge",          -- "edge": XP bar hangs from the panel's line, "rail": own bar below
        gap = 12,                -- "rail": space between the panel's line and the bar
        rim = "bronze",          -- bronze, silver, dark
        separator = "line",      -- line, dot, none
        iconBorder = "round",    -- round, square, none
        animations = true,
        logPreview = false,      -- XP of every quest in the log (pale blue)
        questPreview = true,     -- XP of finished quests (gold)
        xpText = false,          -- status text on or below the XP bar, with the parts below
        xpTextValues = true, xpTextPercent = true, xpTextTime = false, xpTextRested = false, xpTextPos = "on",
        xpTextSize = 10, xpTextGap = 2,     -- font size and the spaces around the dots between the parts
        questStyle = "veil",     -- veil, frame, line, glow, shimmer, stripes
        readyPulse = false,      -- the preview pulses when it is enough for the next level
        pad = 9,                 -- left/right padding of every element
        barWidth = 760,          -- XP bar width, never wider than the panel's straight line
        ticks = 10,              -- XP bar tick marks every 5, 10, 20 or 25 %, 0 = none
        delay = 3,               -- seconds until the panel folds up
        pinned = false,
        hideBlizzardXP = true,
        repBar = true,           -- reputation bar below the XP bar, for the watched faction
        height = 26, fontSize = 12,   -- the panel's height and the elements' font size
        noticeEffect = "pulse",  -- how an element asks for attention (new mail): pulse, glow, blink, icon, none
        repWidth = 85, repTicks = 10,
        repPlace = "attach",     -- attach (hangs from the XP bar), below (own bar), free (move mode places it)
        ringGap = 2, ringWidth = "medium",   -- the XP ring around the minimap (xpPlace "minimap")
        repRingGap = 2, repRingWidth = "thin",
        -- the hunter pet's XP bar (PetXP.lua): side / attach / minimap / free / portrait; petPos when free
        petBar = false, petPlace = "attach", petSide = "right", petSideWidth = 25, petWidth = 85,
        petFreeWidth = 160, petFreeHeight = 10, petColor = "orange", petTicks = 10,
        petLevel = "beside",     -- the pet's level: beside (round box left of the bar), on (the bar), off
        petPortraitWidth = 0, petPortraitHeight = 10, petPortraitX = 0, petPortraitY = 0,   -- below the pet's portrait (width 0 = its frame's)   -- the reputation ring (repPlace "minimap"): to the XP ring or the map
        xpPlace = "panel",       -- panel or free; xpPos / repPos: centre offsets of bars set free        -- its width in % of the XP bar, tick marks
        repText = true, repTextName = true, repTextStanding = true, repTextValues = false, repTextPercent = false,
        repTextPos = "on", repTextSize = 8,
        collectButtons = true,   -- minimap buttons of other addons go into the panel's addon menu
        order = { "hearth", "gold", "session", "bags", "mail", "wim", "together", "materials", "ammo", "shards", "durability", "honor", "pvp", "favor", "zone",
            "coords", "tracking", "radar", "warnings", "xph", "clock", "stopwatch", "latency", "fps", "addons" },
        items = {
            hearth = true, gold = true, session = true, bags = true, mail = true, materials = false, ammo = true, shards = true, durability = true,
            honor = false, pvp = false, favor = false, zone = true, coords = false, xph = true, clock = true, stopwatch = false,
            latency = true, fps = false, addons = true, tracking = false, wim = false, radar = false, together = false, warnings = false,
        },
        opt = {
            xphTime = false,     -- XP/h also shows the time to the next level
            zoneCoords = false,  -- zone also shows the coordinates
            addonsIconOnly = false,   -- the addon menu shows only its icon and the arrow
            minimapClock = true, -- Blizzard's clock at the minimap stays
            serverTime = false,  -- the clock shows the realm time
            trackingIconOnly = false,   -- tracking: just the icon
            wimHideButton = true,       -- WIM element shown: WIM's own minimap button hidden
            wimHideEmpty = false,       -- WIM: no text while there is nothing new
            mailHideEmpty = false,      -- mail: no text while there is no mail
        },
    },
    -- shape round / square, look classic / modern (the square's border); zone, calendar, tracking: the game's elements
    minimap = { show = true, angle = 205, keep = {}, floating = true, shape = "round", look = "classic",
        zone = true, calendar = true, tracking = true, addons = true, coords = true },   -- floating: collector button without panel
    actionbar = { enabled = true, placeNew = true, replaceRanks = true, general = false, messages = true, seen = {} },
    layout = { grid = true, snap = true, gridSize = 32 },   -- move mode (Mover.lua)
    -- cast bars of target and focus (CastBar.lua): default, hide or free; targetPos / focusPos when free
    castbar = { target = "default", focus = "default", targetScale = 1, focusScale = 1 },
    -- action buttons (ButtonState.lua): state colours and cooldown numbers
    buttons = { range = true, colors = { range = { 1, 0.15, 0.15 }, mana = { 0.35, 0.5, 1 }, unusable = { 0.4, 0.4, 0.4 } },
        cd = true, cdSize = 16, cdOutline = "OUTLINE", cdShadow = true, cdMin = 2, cdShort = 5, cdDecimals = false,
        cdColors = { long = { 0.8, 0.8, 0.8 }, mid = { 1, 1, 1 }, short = { 1, 0.3, 0.3 } } },
    -- bags and loot (LootOpt.lua): the window for full bags; ignore = never offered to delete. upgrade = the window for
    -- better gear (Upgrade.lua, only with Pawn), ignoreUpgrade = never offered to put on
    lootopt = { enabled = true, bagsFull = true, ignore = {}, upgrade = true, ignoreUpgrade = {},
        -- ignored loot (LootIgnore.lua): skip = { [key] = { id, name } }, skipMode "leave" / "delete"
        skip = {}, skipOn = true, skipMode = "leave", skipBagButton = true },
    gameplay = { enabled = true, questAccept = true, questTurnIn = true, gossip = true, rewardValue = true, sellGrey = true,
        repair = true, guildRepair = true, fastLoot = true, lootText = true, mailAlts = true, lootSparkle = true,
        lootShape = "panel", lootScale = 1 },   -- lootPos: own place of the loot text
    -- fishing (Fishing.lua): saved = the game's settings changed while fishing, with their values before
    fishing = { enabled = true, loud = true, volume = 100, loot = true, hideNames = true },
    -- nameplates (Nameplates.lua: quest marks; ComboPlates.lua: combo points of rogues and druids in Cat Form)
    nameplates = { enabled = true, position = "left", progress = true, size = 20, x = 0, y = 0,
        combo = true, comboStyle = "rogue", comboPos = "below", comboSize = 20, comboGap = 2, comboX = 0,
        comboOthers = true,   -- comboY: set by hand; without it the row keeps clear of the enemy's cast bar (ComboPlates.lua)
        -- threat (ThreatPlates.lua): pos below / above / right of the level box, left of the bar; number pull / raw;
        -- colors normal / tank (reversed while your role is tank) / reversed
        threat = true, threatPos = "below", threatScale = 1, threatX = 0, threatY = 0, threatNumber = "pull",
        threatColors = "tank", threatFill = true, threatWarn = true, threatWarnAt = 80, threatGroup = false,
        -- health bar colour while the enemy is on you: for non-tanks, for tanks (each off by default)
        threatTint = false, threatTintColor = { 0.75, 0.25, 1 }, threatTankTint = false, threatTankTintColor = { 0.2, 0.8, 0.3 } },
    -- druid mana in Cat and Bear Form (DruidMana.lua): number, cost line, low colour below the shift cost
    druidmana = { enabled = true, text = true, marker = true, low = true, lowColor = { 0.55, 0.6, 0.75 } },
    -- quick emotes (EmoteWheel.lua): count 2-8, slots the emote tokens in wheel order (clockwise from the top),
    -- hold: let go of the key to do the pointed emote; atCursor: open at the mouse instead of the screen's middle
    errors = { enabled = true, sound = true, soundChoice = "fsError", mark = true, list = {} },
    emotes = { enabled = true, count = 5, slots = { "HELLO", "THANK", "LAUGH", "SIT", "BYE", "WAVE", "CHEER", "DANCE" },
        hold = true, atCursor = false, scale = 1 },
    warnings = { enabled = true, classBuffs = true, food = true, weapon = true, expiring = true, sound = false,
        combat = false, scale = 1, foodWhere = "instance", flask = true, flaskWhere = "raid",
        iconShape = "panel", anim = "pulse", animRepeat = "once",
        textColor = { 1, 0.82, 0 }, fontSize = 15, outline = "OUTLINE", background = "none", backgroundAlpha = 0.7, textAnim = "none", rowGap = 8, align = "center",
        hideWithWindows = true, ammo = true, ammoMin = 200, hideResting = false,
        bag = true, bagWarnAt = 15, bagResting = true, soundBag = "ready",   -- sleeping bag: its buff missing / running out (below 60)
        groupAmmo = true, groupAmmoMin = 600, soundGroupAmmo = "raid",
        showAt = "screen", panelAuto = true },   -- showAt: screen (middle), panel (a list below the panel element) or both   -- a hunter of the group low on ammunition   -- pos / link: placement of the two groups
    -- questing together (Together.lua): window with the group's active quests (pos, locked); state: this group's
    -- proc alerts (Procs.lua): on = proc key -> switched on / off, place = proc key -> "sides" / "left" / ...
    procs = { enabled = true, scale = 1, alpha = 0.8, textSize = 24, textFont = "friz", textOutline = "THICKOUTLINE",
        textColor = "gold", textAlpha = 0.9, pulse = true, countdown = true, sound = true, soundChoice = "fsProc",
        hideGame = false, x = 0, y = 0, on = {}, place = {}, mwFrom = 1, mwText = "time", mwGlow = true },
    together = { enabled = true, window = true, place = "window", trackerCollapsed = false, locked = false, xpWindow = true, xpSeparate = false, xpLocked = false,
        minimizeTracker = true, mapGlow = true, mapStyle = "ring", logButton = true, shareButton = true, autoShare = true, questItems = true, abandonSend = true, abandonFollow = "ask", trackActive = true, autoAccept = true, soundAllDone = true, turnInWatch = true, soundTurnIn = true,
        announceMine = true, announceGroup = true, announcePick = true, announceHide = true },   -- done quests said in the group chat   -- autoAccept: quests shared through the addon are accepted   -- Blizzard's quest tracker folds up while most of the group uses the addon   -- xpPos when the XP window is moved
    -- loot rolls (Rolls.lua, RollFrames.lua, RollBook.lua): run = this dungeon's or raid's wins and log
    rolls = { enabled = true, look = "modern", spot = "loot", scale = 1, listScale = 1, picked = "shrink", linger = 10,
        details = "hover", opens = "below", spec = true, ah = false, boe = true, upgrades = true, fun = true, rightMin = true,
        combatWait = false, hideSpam = false, wins = true, share = true },
    -- enemy radar (Radar.lua): sounds, the stealth warning, the list below the element; stealthPos when moved
    radar = { enabled = true, sound = "fsEnemy", stealthSound = "fsAlarm", stealthWarning = true, stealthTime = 6,
        autoList = true, listRows = 6, timeout = 30, quietResting = true, hideEmpty = false,
        listFree = false,   -- the list placed freely with the mouse (listPos) instead of below the panel element
        bgMode = "stealth",
        targetMe = true, targetSound = "fsTarget", targetWarning = true,   -- an enemy targeting you
        levels = {},   -- enemy name -> level last read (shown when the game hides it, 10+ above you)
        shareListen = true, shareSend = true, shareSpy = false },   -- shareSend: our channel; shareSpy: also Spy's format   -- levels from Spy users' messages; own sightings to group / guild   -- battlegrounds and arenas: off, stealth (only stealthed enemies) or all
    tooltip = { enabled = true, sellValue = true, counts = true, gather = true, beasts = true, lootOwner = true,
        disenchant = true, deOnlyEnchanter = false },   -- disenchant results (Disenchant.lua)
    beasts = { known = {}, names = {} },   -- Beasts.lua: [name-realm] = { [ability] = rank }, names in the client's language
    items = {},     -- [realm]["Faction:Name"] = { class, bags = { [itemID] = count }, bank = { ... } }
    session = {},   -- [name-realm] = gold and XP of the running session, kept over /reload
    language = "auto",
    versionCheck = true,   -- tell the group and guild our version, point out a newer one (Comm.lua)
    theme = "forever",  -- colours of everything the addon draws: forever (the game's bronze), readycheck (logo / website)
    motion = "full",    -- animations: full, reduced (warnings animate once) or off
    gold = {},   -- [realm][faction][name] = { money, class }
}

local function copyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            -- lists (like the order) are only copied when missing
            if #v == 0 then copyDefaults(v, dst[k]) elseif #dst[k] == 0 then for i, x in ipairs(v) do dst[k][i] = x end end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- Small event bus: modules register with ns.On(event, fn); ns.OnLogin(fn) runs once the DB exists.
local handlers, loginHooks = {}, {}
local bus = CreateFrame("Frame")
bus:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        -- timed per event in the development copy (Debug.lua)
        local ok, err
        if ns.Debug and ns.Debug.timing then ok, err = ns.Debug.Timed("event " .. event, list[i], event, ...)
        else ok, err = pcall(list[i], event, ...) end
        if not ok then geterrorhandler()(err) end
    end
end)

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        -- events differ between client generations; an unknown one is simply never fired
        pcall(bus.RegisterEvent, bus, event)
    end
    table.insert(handlers[event], fn)
end

function ns.OnLogin(fn)
    table.insert(loginHooks, fn)
end

-- Atlases: the first name the client knows wins (Forever renames its "-c60" art now and then). What was
-- picked is noted in the debug data.
ns.atlasUsed = {}
function ns.ResolveAtlas(key, names)
    for _, name in ipairs(names) do
        local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
        if info and (info.file or info.filename) then
            ns.atlasUsed[key] = name
            return name, info
        end
    end
    ns.atlasUsed[key] = "missing: " .. table.concat(names, ", ")
end

function ns.SetAtlas(tex, key, names)
    local name = ns.ResolveAtlas(key, names)
    if name then tex:SetAtlas(name) end
    return name
end

-- The running session of this character (gold, XP). It survives /reload and starts anew on a real login.
function ns.ResetSession(s)
    s.startMoney, s.income, s.spent = GetMoney(), 0, 0
    s.xp, s.levelXP, s.levelStart = 0, 0, time()
    s.began = s.levelStart   -- levelStart moves on with every level, this one stays
end

function ns.Session()
    local key = ns.CharKey()
    local s = ns.db.session[key]
    if not s or not s.startMoney then
        s = {}
        ns.db.session[key] = s
        ns.ResetSession(s)
    end
    return s
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
    if isInitialLogin and ns.db then
        ns.ResetSession(ns.Session())
        if ns.Elements and ns.Elements.UpdateTexts and ns.Elements.band then ns.Elements:UpdateTexts() end
    end
end)

-- Tooltips open away from the screen edge the panel sits on.
function ns.TipPoint()
    if ns.db and ns.db.panel.position == "bottom" then return "ANCHOR_TOP", 0, 6 end
    return "ANCHOR_BOTTOM", 0, -6
end

-- Re-applies everything that depends on settings.
function ns.Motion() return ns.db.motion or "full" end

-- Icon look shared by panel-like displays (warnings, loot text): r needs r.icon and r.ring (textures on frame r).
-- shape: "panel" (follow the panel's icon border), "round", "square" or "none".
function ns.StyleIcon(r, tex, shape, size)
    if shape == nil or shape == "panel" then shape = ns.db.panel.iconBorder end
    r.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if r.masked then r.icon:RemoveMaskTexture(r.mask); r.masked = false end
    r.ring:Hide()
    local ring
    if shape == "round" then
        if not r.mask then
            r.mask = r:CreateMaskTexture()
            r.mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            r.mask:SetAllPoints(r.icon)
        end
        r.icon:AddMaskTexture(r.mask)
        r.masked = true
        if ns.SetAtlas(r.ring, "ring", { "voicechat-portrait-ring", "worldquest-tracker-ring" }) then ring = size * 1.25 end
    elseif shape == "square" then
        if ns.SetAtlas(r.ring, "frame", { "ui-hud-actionbar-iconframe", "ui-hud-actionbar-iconframe-c60" }) then ring = size * 1.2 end
    end
    if ring then
        r.ring:ClearAllPoints()
        r.ring:SetPoint("CENTER", r.icon, "CENTER")
        r.ring:SetSize(ring, ring)
        r.ring:Show()
    end
end

function ns.Refresh()
    ns.db.panel.animations = ns.Motion() ~= "off"
    if ns.Theme then ns.Theme.Check() end
    if ns.Dock then ns.Dock:Refresh() end
    if ns.Elements and ns.Elements.pin then ns.Elements:UpdatePin() end
    if ns.Minimap then ns.Minimap:Update() end
    if ns.Elements and ns.Elements.ApplyMinimapClock then ns.Elements:ApplyMinimapClock() end
    if ns.Elements and ns.Elements.ApplyWimButton then ns.Debug.Call("WimButton", ns.Elements.ApplyWimButton, ns.Elements) end
    if ns.Warnings and ns.Warnings.ApplyLook then ns.Warnings:ApplyLook() end
    if ns.Gameplay and ns.Gameplay.ApplyLootLook then ns.Gameplay:ApplyLootLook() end
    if ns.ButtonState then ns.ButtonState:Refresh() end
    if ns.CastBar then ns.CastBar:Refresh() end
    -- nameplate extras and the druid mana bar follow the options at once
    if ns.Nameplates and ns.Nameplates.UpdateAll then ns.Nameplates:UpdateAll() end
    if ns.ThreatPlates then ns.Debug.Call("ThreatPlates", ns.ThreatPlates.Update, ns.ThreatPlates) end
    if ns.ComboPlates and ns.ComboPlates.ForClass() then ns.Debug.Call("ComboPlates", ns.ComboPlates.Update, ns.ComboPlates) end
    if ns.DruidMana and ns.DruidMana.IsDruid() then ns.Debug.Call("DruidMana", ns.DruidMana.Update, ns.DruidMana) end
    if ns.MinimapShape then ns.MinimapShape:Apply() end
    if ns.Ring then ns.Ring.RefreshAll() end
    -- questing together: its window and the group's XP (on / off, in a window of its own) follow at once
    if ns.Together and ns.Together.Changed then ns.Debug.Call("Together", ns.Together.Changed, ns.Together) end
    if ns.GroupXP and ns.GroupXP.Update then ns.Debug.Call("GroupXP", ns.GroupXP.Update, ns.GroupXP) end
    -- the radar list: placed freely or back below the panel element at once
    if ns.Radar and ns.Radar.UpdateList then ns.Debug.Call("Radar", ns.Radar.UpdateList, ns.Radar) end
    -- loot rolls: look, place and the game's windows follow at once
    if ns.RollFrames and ns.RollFrames.Apply then ns.Debug.Call("Rolls", ns.RollFrames.Apply, ns.RollFrames) end
    -- the previews beside the options show the change at once
    if ns.UI and ns.UI.RefreshPreviews then ns.Debug.Call("Previews", ns.UI.RefreshPreviews) end
end

ns.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    ForeverQoLPanelDB = ForeverQoLPanelDB or {}
    local db = ForeverQoLPanelDB
    -- 0.1: the quest preview had a single colour
    if db.panel and db.panel.questColor then db.panel.questColor = nil end
    -- 0.2: the animation switch became a level
    if db.motion == nil and db.panel and db.panel.animations == false then db.motion = "off" end
    -- 0.2: food and flask got their own switches and places
    if db.warnings and db.warnings.foodAnywhere ~= nil then
        if db.warnings.foodAnywhere then db.warnings.foodWhere = "world" end
        db.warnings.foodAnywhere = nil
    end
    copyDefaults(ns.defaults, db)
    ns.db = db
    -- 2: Forever's colour scheme, the preview of all quests is off by default
    db.version = db.version or 1
    if db.version < 2 then db.panel.logPreview = false end
    -- 3: calm, static look for finished quests
    if db.version < 3 and db.panel.questStyle == "shimmer" then db.panel.questStyle = "veil" end
    -- 4 (1.1.1): the ammo element now counts the ammo; on once for everyone (it only shows for hunters)
    if db.version < 4 and db.panel and db.panel.items then db.panel.items.ammo = true end
    -- 6 (2.0.0): proc pictures are drawn over the scene now (no longer added to it): the default opacity 0.8
    if db.version < 6 and db.procs and (db.procs.alpha == 0.85 or db.procs.alpha == 0.6) then db.procs.alpha = 0.8 end
    -- 7 (2.3.0): combo points still at the old default height (0) move below the enemy's cast bar
    if db.version < 7 then
        if db.nameplates and db.nameplates.comboY == 0 then db.nameplates.comboY = nil end
    end
    -- 8 (2.6.0): the gear comparison is gone, and its settings with it (the window for better gear and the % in
    -- the roll list came back in 2.7.0: their switches and the ignored pieces are kept)
    if db.version < 8 then
        if db.lootopt then
            for _, k in ipairs({ "tooltip", "threshold", "spec", "dual", "dualA", "dualB", "weights", "caps" }) do
                db.lootopt[k] = nil
            end
        end
    end
    db.version = 8
    -- elements added in a later version join the saved order next to their default neighbour
    local order, defaults = db.panel.order, ns.defaults.panel.order
    for i, key in ipairs(defaults) do
        if not tContains(order, key) then
            local at = #order + 1
            for j, k in ipairs(order) do if k == defaults[i - 1] then at = j + 1 break end end
            table.insert(order, at, key)
        end
    end
    ns.SetLanguage(db.language)
end)

-- The released copy steps aside while the development copy (ForeverQoLPanel_Dev) is switched on for this
-- character, so the panel never shows twice. It loads first (alphabetical) and simply starts nothing.
local DEV_COPY, RELEASED = "ForeverQoLPanel_Dev", "ForeverQoLPanel"
local function enabledHere(name)
    local state
    if C_AddOns and C_AddOns.GetAddOnEnableState then
        local ok, value = pcall(C_AddOns.GetAddOnEnableState, name, UnitName("player"))
        if ok then state = value end
    end
    if state == nil and GetAddOnEnableState then
        local ok, value = pcall(GetAddOnEnableState, UnitName("player"), name)
        if ok then state = value end
    end
    return type(state) == "number" and state > 0
end
local function devCopyActive()
    if ADDON == DEV_COPY then return false end
    return enabledHere(DEV_COPY)
end
ns.DevCopyActive = devCopyActive

-- Both copies on: the game still loads both copies' key bindings (the same names: "loaded more than once"). So the
-- released copy is switched off for this character - by whichever copy notices it (the development copy can do it
-- before a release carries this); from the next reload on only the development copy loads. For all characters:
-- the character's name the game files it under is not the one UnitName gives on Forever ("Kelandrik" for
-- "Kelandrik-Avornbart"), switched off for that name it stayed on.
local function releasedOff()
    local off = (C_AddOns and C_AddOns.DisableAddOn) or rawget(_G, "DisableAddOn")
    if off and pcall(off, RELEASED) then
        print("|cffffd100" .. ns.title .. "|r: " .. ns.L.DEV_RELEASE_OFF)
    end
end

ns.On("PLAYER_LOGIN", function()
    if devCopyActive() then
        ns.stepAside = true
        releasedOff()
        return
    end
    if ADDON == DEV_COPY and enabledHere(RELEASED) then releasedOff() end
    for _, fn in ipairs(loginHooks) do
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
    end
end)

-- /fqp ---------------------------------------------------------------------------

local function setting(key, value, list)
    if list and not tContains(list, value) then
        print("|cffffd100" .. ns.title .. ":|r " .. key .. " = " .. table.concat(list, " | "))
        return
    end
    ns.db.panel[key] = value
    ns.Refresh()
end

SLASH_FOREVERQOLPANEL1 = "/fqp"
SlashCmdList.FOREVERQOLPANEL = function(msg)
    local cmd, arg = strsplit(" ", strtrim(msg or ""), 2)
    cmd = (cmd or ""):lower()
    local num = tonumber(arg)
    if cmd == "pin" then setting("pinned", not ns.db.panel.pinned)
    elseif cmd == "setup" then ns.Wizard:Open(true)
    elseif cmd == "ranks" then ns.ActionBar:UpdateRanks()
    elseif cmd == "place" then ns.ActionBar:PlaceMissing()
    elseif cmd == "position" then setting("position", arg, { "top", "bottom" })
    elseif cmd == "style" then setting("style", arg, { "edge", "rail" })
    elseif cmd == "rim" then setting("rim", arg, { "bronze", "silver", "dark" })
    elseif cmd == "sep" then setting("separator", arg, { "line", "dot", "none" })
    elseif cmd == "border" then setting("iconBorder", arg, { "round", "square", "none" })
    elseif cmd == "ticks" and (num == 0 or num == 5 or num == 10 or num == 20 or num == 25) then setting("ticks", num)
    elseif cmd == "pad" and num then setting("pad", math.max(2, math.min(20, num)))
    elseif cmd == "gap" and num then setting("gap", math.max(4, math.min(40, num)))
    elseif cmd == "compare" then
        if ns.Compare then ns.Compare:Toggle() end
    elseif cmd == "move" then
        ns.Mover:Open()
    elseif cmd == "dev" and ns.DevTools and ns.DevTools.Available() then
        ns.DevTools:Toggle()
    elseif cmd == "more" and ns.name == "ForeverQoLPanel_Dev" then
        -- development copy: the "More addons" page as if nothing were installed (and back)
        ns.db.devMoreMissing = not ns.db.devMoreMissing or nil
        if ns.Options.frame and ns.Options.frame:IsShown() then ns.Options:Render(true) end
        print("|cffffd100" .. ns.title .. "|r: More addons shown as " .. (ns.db.devMoreMissing and "not installed" or "they are"))
    elseif cmd == "width" and num then setting("barWidth", math.max(200, math.min(2000, num)))
    elseif cmd == "delay" and num then setting("delay", math.max(0.5, math.min(30, num)))
    elseif cmd == "toggle" and arg and ns.db.panel.items[arg] ~= nil then
        ns.db.panel.items[arg] = not ns.db.panel.items[arg]
        ns.Refresh()
    elseif cmd == "" or cmd == "options" then
        if ns.Options then ns.Options:Open() end
    elseif cmd == "reset" then
        ns.db.panel = nil
        copyDefaults(ns.defaults, ns.db)
        ns.Refresh()
    else
        print("|cffffd100" .. ns.title .. "|r: " .. ns.L.SLASH_HELP)
        print("  /fqp setup | compare | ranks | place | pin | position top|bottom | style edge|rail | gap <px> | rim bronze|silver|dark | sep line|dot|none |"
            .. " border round|square|none | ticks 0|5|10|20|25 | pad <px> | width <px> | delay <s> | toggle <element> | reset")
    end
end

-- characters filed under an empty realm by older versions go to their real realm
ns.OnLogin(function() ns.FixEmptyRealm() end)
