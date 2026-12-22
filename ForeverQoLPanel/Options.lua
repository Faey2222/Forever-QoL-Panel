local _, ns = ...

-- Options in an own window, same look as the setup wizard (UI.lua): categories on the left, the settings of the
-- chosen one on the right. Blizzard's settings (Esc > Options > AddOns) only get a page with a button to open it.
local O = {}
ns.Options = O

local LANGUAGES = {
    { "auto" }, { "enUS", "English" }, { "deDE", "Deutsch" }, { "frFR", "Français" },
    { "esES", "Español" }, { "ruRU", "Русский" }, { "zhCN", "简体中文" },
}

local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })

local function db(name) return function() return name and ns.db[name] or ns.db end end
local panel, opts = db("panel"), function() return ns.db.panel.opt end
local minimap, actionbar, gameplay = db("minimap"), db("actionbar"), db("gameplay")
local nameplates, warnings, tooltip, root = db("nameplates"), db("warnings"), db("tooltip"), db(nil)
local layout = db("layout")
local lootopt = db("lootopt")
local btns = db("buttons")
local castbar = db("castbar")
local radar = db("radar")
local together = db("together")
local procs = db("procs")
local rolls = db("rolls")
local fishing = db("fishing")
local druidmana = db("druidmana")
local emotes = db("emotes")
local errors = db("errors")
local procOn = function() return ns.db.procs.on end
local procPlace = function() return ns.db.procs.place end
-- a colour setting: tbl()[key] = { r, g, b }
local function color(label, tip, tbl, key, needs)
    return { type = "color", label = label, tip = tip, needs = needs,
        get = function() return tbl()[key] end, set = function(v) tbl()[key] = v end }
end

-- the loot optimizer's weights for your class and the profile it rates for: one slider per stat that counts
local RANGE = { CritRating = 30, HitRating = 30, HasteRating = 30, ExpertiseRating = 30, DodgeRating = 30, ParryRating = 30,
    BlockRating = 15, MeleeDps = 25, RangedDps = 25, Mp5 = 6 }
local function weightSpecs()
    local LO = ns.LootOpt
    local cls = select(2, UnitClass("player"))
    local profile = LO.Profile(cls)
    local w, base = LO.Weights(cls, profile)
    local list = {}
    for _, key in ipairs(LO.ORDER) do
        if (base[key] or 0) > 0 or (w[key] or 0) > 0 then
            local top = math.max(RANGE[key] or 2, math.ceil((base[key] or 0) * 2 * 10) / 10)
            list[#list + 1] = { type = "slider", label = LO.StatName(key), min = 0, max = top,
                step = top <= 0.2 and 0.005 or (top <= 3 and 0.01 or 0.1), needs = { "lootopt" },
                get = function() return LO.Weights(cls, profile)[key] or 0 end,
                set = function(v)
                    local d = ns.db.lootopt
                    d.weights[cls] = d.weights[cls] or {}
                    d.weights[cls][profile] = type(d.weights[cls][profile]) == "table" and d.weights[cls][profile] or {}
                    d.weights[cls][profile][key] = v
                end }
        end
    end
    if (w.HitRating or 0) > 0 then
        list[#list + 1] = { type = "slider", label = L.LO_CAP:format(LO.StatName("HitRating")), tip = L.LO_CAP_TIP,
            min = 0, max = 20, step = 0.5, suffix = " %", needs = { "lootopt" },
            get = function() return LO.Caps(cls, profile).HitRating end,
            set = function(v)
                local d = ns.db.lootopt
                d.caps[cls] = type(d.caps[cls]) == "table" and d.caps[cls] or {}
                d.caps[cls][profile] = v
            end }
    end
    return list
end

-- value accessors for a spec
local function bind(s, tbl, key, onChange)
    s.tbl, s.key = tbl, key   -- to tell a setting the newest version brought (marked as new)
    s.get = function() return tbl()[key] end
    s.set = function(v) tbl()[key] = v; if onChange then onChange(v) end end
    return s
end
local function check(label, tip, tbl, key, needs, extra)
    local s = bind({ type = "check", label = label, tip = tip, needs = needs }, tbl, key)
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function choice(label, tip, tbl, key, values, needs, onChange, indent)
    return bind({ type = "choice", label = label, tip = tip, values = values, needs = needs, indent = indent }, tbl, key, onChange)
end
local function slider(label, tip, key, min, max, step, suffix, needs, tbl, indent)
    return bind({ type = "slider", label = label, tip = tip, min = min, max = max, step = step, suffix = suffix,
        needs = needs, indent = indent }, tbl or panel, key)
end
local function header(label) return { type = "header", label = label } end

-- a page's entries without the gaps (entries only in the development copy are nil elsewhere, and ipairs would stop
-- at the first one)
function O.Compact(t)
    local out = {}
    for i = 1, table.maxn(t) do if t[i] then out[#out + 1] = t[i] end end
    return out
end

-- Settings the newest version brought get the game's "new" mark (the news pages tell which); a page holding any
-- is marked in the navigation too.
local function markNew(specs, fresh)
    local any = false
    for _, s in ipairs(specs) do
        local t = s.tbl and select(2, pcall(s.tbl))
        s.isNew = type(t) == "table" and fresh[t] and fresh[t][s.key] or nil
        if s.isNew then any = true end
    end
    return any
end
function O.FreshSettings() return ns.Wizard and ns.Wizard.NewSettings and ns.Wizard.NewSettings() or {} end

-- a whole feature the newest version brought (its page's main switch is new): marked in the navigation only, not on
-- every one of its settings
function O.FeatureIsNew(p, fresh)
    local m = p.master
    if not m then return false end
    local ok, t = pcall(m[1])
    return ok and type(t) == "table" and fresh[t] and fresh[t][m[2]] and true or false
end

function O.PageIsNew(p, fresh)
    if O.FeatureIsNew(p, fresh) then return true end
    -- a page of tab pages: new if any of them is
    if p.tabs then
        for _, tab in ipairs(p.tabs) do if O.PageIsNew(tab, fresh) then return true end end
        return false
    end
    if not p.build then return false end
    local ok, specs = pcall(p.build)
    return ok and type(specs) == "table" and markNew(O.Compact(specs), fresh)
end

-- the marks on one page's settings (none on a page that is new as a whole)
function O.MarkPage(p, specs, fresh)
    if O.FeatureIsNew(p, fresh) then
        for _, s in ipairs(specs) do s.isNew = nil end
        return
    end
    markNew(specs, fresh)
end
O.MarkNew = markNew

local function buttons(label, tip, list, needs)
    return { type = "button", label = label, tip = tip, buttons = list, needs = needs }
end
local WHERE_FOOD = function() return { { "instance", L.WHERE_INSTANCE }, { "world", L.WHERE_WORLD } } end
local WHERE_FLASK = function() return { { "raid", L.WHERE_RAID }, { "instance", L.WHERE_INSTANCE }, { "world", L.WHERE_WORLD } } end
local SHAPES = function() return { { "panel", L.SHAPE_PANEL }, { "round", L.BORDER_ROUND }, { "square", L.BORDER_SQUARE },
    { "none", L.NONE } } end

-- "More addons from us": our other addons, with a hint where to get them (shown only here, never in the game)
local MORE = {
    { folder = "DarkmoonArcade", name = "Darkmoon Arcade", logo = "more-darkmoonarcade", text = "MORE_DARKMOON",
      url = "https://www.curseforge.com/wow/addons/darkmoon-arcade" },
}
local function loaded(folder)
    local A = C_AddOns
    if A and A.IsAddOnLoaded then return A.IsAddOnLoaded(folder) or A.IsAddOnLoaded(folder .. "_Dev") end
    return IsAddOnLoaded and (IsAddOnLoaded(folder) or IsAddOnLoaded(folder .. "_Dev"))
end
-- one tile per addon: its logo (shipped with this addon, so it shows without the other one), name, what it is,
-- installed or where to get it
function O.MoreAddons()
    local tiles = {}
    for _, a in ipairs(MORE) do
        -- the development copy can show the page as if none were installed: /fqp more
        local have = loaded(a.folder) and not (ns.name == "ForeverQoLPanel_Dev" and ns.db.devMoreMissing)
        tiles[#tiles + 1] = { logo = ns.Tex(a.logo), name = a.name, text = L[a.text],
            status = have and ("|cff20ff20" .. L.MORE_INSTALLED .. "|r") or ("|cffffd100" .. L.MORE_GET:format(a.name) .. "|r"),
            -- not installed: a button with the CurseForge link to copy
            button = not have and a.url and { L.MORE_LINK, function() ns.UI.CopyLink(L.MORE_LINK_TITLE:format(a.name), a.url) end } or nil }
    end
    return { { type = "text", label = L.MORE_TIP }, { type = "tiles", tiles = tiles } }
end

-- Proc alerts: the procs of your class (with their art), where they show, look and sound
local function procSet(s)
    local set = s.set
    s.set = function(v) set(v); ns.Procs:Rebuild() end
    return s
end
function O.ProcSpecs(cls)
    local Pr = ns.Procs
    local Np = { "procs" }
    cls = cls or select(2, UnitClass("player"))
    local list = Pr.List(cls)
    local out = { { type = "text", label = L.PROCS_TEXT }, { type = "procpreview" } }
    out[#out + 1] = header(L.SEC_PROC_LIST)
    if #list == 0 then out[#out + 1] = { type = "note", label = L.PROCS_NONE } end
    local tiles = O.ProcTiles(cls)
    if #tiles > 0 then
        out[#out + 1] = { type = "proctiles", procs = tiles, needs = Np, hint = L.PROC_TILE_HINT, placeLabel = "",
            onChange = function() ns.Procs:Rebuild() end }
    end
    return O.ProcExtras(cls, out)
end
-- one tile per proc: its picture, a click switches it on / off, the button below picks where it shows
function O.ProcTiles(cls)
    local Pr = ns.Procs
    local tiles = {}
    for _, p in ipairs(Pr.List(cls)) do
        local art = p.stacks and p.stacks[#p.stacks] or p.art
        local _, shape = Pr.PlaceOf(p)
        local vals = shape == "side" and { { "sides", L.PROC_SIDES }, { "left", L.PROC_LEFT }, { "right", L.PROC_RIGHT } }
            or { { "top", L.PROC_TOP }, { "bottom", L.PROC_BOTTOM } }
        tiles[#tiles + 1] = { art = art, aspect = shape == "top" and 2 or 0.5, name = Pr.NameOf(p),
            tip = p.react and L.PROC_REACT_TIP or (p.stacks and L.PROC_STACK_TIP or L.PROC_BUFF_TIP),
            get = function() return Pr.Enabled(p) end,
            set = function(v) ns.db.procs.on[p.key] = v end,
            place = { values = vals, get = function() return (Pr.PlaceOf(p)) end, set = function(v) ns.db.procs.place[p.key] = v end } }
    end
    return tiles
end
function O.ProcExtras(cls, out)
    local Np = { "procs" }
    -- the shaman's Maelstrom Weapon
    if cls == "SHAMAN" then
        -- a section of "Your procs", not a tab of its own
        local h = header(L.SEC_MAELSTROM)
        h.inTab = true
        out[#out + 1] = h
        out[#out + 1] = procSet(slider(L.OPT_MW_FROM, L.OPT_MW_FROM_TIP, "mwFrom", 1, 5, 1, "", Np, procs))
        out[#out + 1] = procSet(choice(L.OPT_MW_TEXT, L.OPT_MW_TEXT_TIP, procs, "mwText", { { "time", L.MW_TEXT_TIME },
            { "stacks", L.MW_TEXT_STACKS }, { "none", L.NONE } }, Np))
        out[#out + 1] = procSet(check(L.OPT_MW_GLOW, L.OPT_MW_GLOW_TIP, procs, "mwGlow", Np))
    end
    out[#out + 1] = header(L.SEC_LOOK)
    out[#out + 1] = procSet(slider(L.OPT_PROC_SCALE, nil, "scale", 0.5, 2, 0.05, "x", Np, procs))
    out[#out + 1] = procSet(slider(L.OPT_PROC_ALPHA, nil, "alpha", 0.2, 1, 0.05, "", Np, procs))
    out[#out + 1] = procSet(check(L.OPT_PROC_PULSE, nil, procs, "pulse", Np))
    out[#out + 1] = procSet(check(L.OPT_PROC_COUNTDOWN, L.OPT_PROC_COUNTDOWN_TIP, procs, "countdown", Np))
    -- the numbers on the pictures
    local h = header(L.SEC_PROC_TEXT)
    h.inTab = true
    out[#out + 1] = h
    out[#out + 1] = procSet(slider(L.OPT_PROC_TEXTSIZE, L.OPT_PROC_TEXTSIZE_TIP, "textSize", 10, 48, 1, "", Np, procs))
    out[#out + 1] = procSet(choice(L.OPT_PROC_FONT, nil, procs, "textFont", { { "friz", "Friz Quadrata" }, { "arial", "Arial Narrow" },
        { "morpheus", "Morpheus" }, { "skurri", "Skurri" } }, Np))
    out[#out + 1] = procSet(choice(L.OPT_BTN_OUTLINE, nil, procs, "textOutline", { { "none", L.NONE }, { "OUTLINE", L.OUTLINE_NORMAL },
        { "THICKOUTLINE", L.OUTLINE_THICK } }, Np))
    out[#out + 1] = procSet(choice(L.OPT_PROC_TEXTCOLOR, nil, procs, "textColor", { { "gold", L.PROC_COLOR_GOLD }, { "white", L.PROC_COLOR_WHITE },
        { "orange", L.COLOR_ORANGE }, { "red", L.COLOR_RED }, { "green", L.COLOR_GREEN }, { "blue", L.COLOR_BLUE } }, Np))
    out[#out + 1] = procSet(slider(L.OPT_PROC_TEXTALPHA, nil, "textAlpha", 0.2, 1, 0.05, "", Np, procs))
    out[#out + 1] = procSet(slider(L.OPT_PROC_X, nil, "x", -600, 600, 5, " px", Np, procs))
    out[#out + 1] = procSet(slider(L.OPT_PROC_Y, L.OPT_PROC_Y_TIP, "y", -400, 400, 5, " px", Np, procs))
    out[#out + 1] = buttons(L.OPT_WARN_RESET, nil,
        { { L.OPT_WARN_RESET_BTN, function() ns.db.procs.x, ns.db.procs.y = 0, 0; ns.Procs:Rebuild(); O:Render(true) end } }, Np)
    out[#out + 1] = header(L.SEC_SOUND)
    local sounds = {}
    for _, k in ipairs(ns.Warnings.SOUND_ORDER) do sounds[#sounds + 1] = { k, L["SND_" .. k:upper()] } end
    out[#out + 1] = procSet(check(L.OPT_PROC_SOUND, L.OPT_PROC_SOUND_TIP, procs, "sound", Np))
    out[#out + 1] = procSet(choice(L.OPT_WARN_SOUND_CAT, nil, procs, "soundChoice", sounds, { "procs", "procsound" },
        function(v) ns.Warnings.PlaySound(v) end, true))
    out[#out + 1] = header(L.SEC_PROC_GAME)
    out[#out + 1] = procSet(check(L.OPT_PROC_HIDEGAME, L.OPT_PROC_HIDEGAME_TIP, procs, "hideGame", Np))
    return out
end

-- the look of the group's quests on the world map: four live pictures to pick from (the markers as on the map)
function O.MapStylePicker(needs)
    local QM = ns.QuestMap
    local values = {}
    for _, st in ipairs(QM.STYLES) do
        values[#values + 1] = { st, L["MAPSTYLE_" .. st:upper()], tex = "Interface\\QuestFrame\\QuestBG", aspect = 1.4, u = 0.58, v = 0.42,
            liveKey = "map_" .. st,
            live = function(parent) return QM.NewMarker(parent, st) end,
            play = function(r, on) QM.Animate(r, on and ns.db.panel.animations ~= false) end }
    end
    return bind({ type = "pictures", height = 90, label = L.OPT_TOG_MAPSTYLE, tip = L.OPT_TOG_MAPSTYLE_TIP, values = values,
        needs = needs, indent = true }, together, "mapStyle", function() if QM.UpdateMap then QM:UpdateMap() end end)
end

-- Ignored loot (LootIgnore.lua): a tab of the loot optimizer. Add by name / id, or shift-click in the bags while it
-- is shown; what happens with such loot; the list with a button to take each out again.
function O.SkipSpecs()
    local LI = ns.LootIgnore
    local N = { "lootopt", "loskip" }
    local out = {
        header(L.SEC_LO_SKIP),
        { type = "text", label = L.LI_TEXT },
        bind({ type = "check", label = L.OPT_LI_ON, tip = L.OPT_LI_ON_TIP, needs = { "lootopt" } }, lootopt, "skipOn",
            function() LI:SyncAuto(); LI:BagButtons() end),
        { type = "input", label = L.LI_ADD, tip = L.LI_ADD_TIP, button = L.LI_ADD_BTN, placeholder = L.LI_ADD_HINT, needs = N,
            submit = function(text)
                local ok, what = LI:Add(text)
                print("|cffffd100" .. ns.title .. "|r: " .. (ok and L.LI_ADDED:format(what) or L.LI_EXISTS))
            end },
        choice(L.OPT_LI_MODE, L.OPT_LI_MODE_TIP, lootopt, "skipMode", { { "leave", L.LI_MODE_LEAVE }, { "delete", L.LI_MODE_DELETE } }, N,
            function() O:Render(true) end),
    }
    if ns.db.lootopt.skipMode == "delete" then out[#out + 1] = { type = "note", label = L.LI_DELETE_WARN } end
    out[#out + 1] = bind({ type = "check", label = L.OPT_LI_BAGBTN, tip = L.OPT_LI_BAGBTN_TIP, needs = N }, lootopt, "skipBagButton",
        function() LI:BagButtons() end)
    -- the list
    local list = LI.List()
    local h = header(L.LI_LIST:format(#list))
    h.inTab = true
    out[#out + 1] = h
    if #list == 0 then out[#out + 1] = { type = "note", label = L.LI_EMPTY } end
    for _, e in ipairs(list) do
        out[#out + 1] = buttons("|T" .. e.icon .. ":16:16:0:0|t  " .. e.name .. (e.id and ("  |cff808080#" .. e.id .. "|r") or ""), nil,
            { { L.LI_REMOVE, function() LI:Remove(e.key) end } }, { "lootopt" })
    end
    return out
end

-- the ignore list is shown (shift-click in the bags adds to it)
function O.IgnoreShown()
    return O.frame and O.frame:IsShown() and O.shownTab == L.SEC_LO_SKIP and true or false
end

-- opens the options on the ignore list (the button on the bags)
function O:OpenIgnore()
    self:Open()
    for i, p in ipairs(O.PAGES) do
        if p.title == "SEC_LOOTOPT" then
            local n = 0
            for _, sp in ipairs(O.Compact(p.build())) do
                if sp.type == "header" and not sp.inTab then
                    n = n + 1
                    if sp.label == L.SEC_LO_SKIP then O.tabOf = O.tabOf or {}; O.tabOf[i] = n end
                end
            end
            self:Show(i)
            return
        end
    end
end

-- opens the options on a page (its title key), on one of its tabs (number) if given
function O:OpenPage(title, tab)
    self:Open()
    for i, p in ipairs(O.PAGES) do
        if p.title == title then
            if tab then O.tabOf = O.tabOf or {}; O.tabOf[i] = tab end
            self:Show(i)
            return
        end
    end
end

-- the start page: per class the settings that matter most, then buttons to the pages that belong to it
local function pageIndex(title)
    for i, p in ipairs(O.PAGES) do if p.title == title then return i end end
end
local function jump(title, tab)
    return function()
        local i = pageIndex(title)
        if not i then return end
        if tab then O.tabOf = O.tabOf or {}; O.tabOf[i] = tab end
        O:Show(i)
    end
end
local function icon(spec, tex) spec.icon = tex; return spec end
-- class -> { quick settings (function returning specs), pages to jump to { title, tab, label key } }
O.CLASS_START = {
    HUNTER = { jumps = { { "SEC_BARS", 3, "SEC_PET" }, { "SEC_WARNINGS", 2, "WARN_GROUP_CONS" } },
        quick = function() return { icon(check(L.OPT_WARN_AMMO, L.OPT_WARN_AMMO_TIP, warnings, "ammo", { "warnings", "hunter" }), "Interface\\Icons\\INV_Ammo_Arrow_02") } end },
    SHAMAN = { jumps = { { "SEC_WARNINGS", 2, "WARN_GROUP_CONS" } },
        quick = function() return {
            procSet(slider(L.OPT_MW_FROM, L.OPT_MW_FROM_TIP, "mwFrom", 1, 5, 1, "", { "procs" }, procs)),
            icon(procSet(check(L.OPT_MW_GLOW, L.OPT_MW_GLOW_TIP, procs, "mwGlow", { "procs" })), "Interface\\Icons\\Spell_Shaman_MaelstromWeapon"),
            icon(check(L.OPT_WARN_WEAPON, L.OPT_WARN_WEAPON_TIP, warnings, "weapon", { "warnings" }), "Interface\\Icons\\INV_Stone_SharpeningStone_01") } end },
    ROGUE = { jumps = { { "SEC_NAMEPLATES", 2, "SEC_NP_COMBO" }, { "SEC_WARNINGS", 2, "WARN_GROUP_CONS" } },
        quick = function() return { icon(check(L.OPT_NP_COMBO, L.OPT_NP_COMBO_TIP, nameplates, "combo"), "Interface\\Icons\\Ability_Rogue_Eviscerate"),
            icon(check(L.OPT_WARN_WEAPON, L.OPT_WARN_WEAPON_TIP, warnings, "weapon", { "warnings" }), "Interface\\Icons\\INV_Stone_SharpeningStone_01") } end },
    WARLOCK = { jumps = { { "SEC_BARS", 3, "SEC_PET" }, { "SEC_ELEMENTS" } } },
    MAGE = { jumps = { { "SEC_WARNINGS", 1, "WARN_GROUP_BUFFS" } },
        quick = function() return { icon(check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", { "warnings" }), "Interface\\Icons\\Spell_Holy_WordFortitude") } end },
    PRIEST = { jumps = { { "SEC_WARNINGS", 1, "WARN_GROUP_BUFFS" } },
        quick = function() return { icon(check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", { "warnings" }), "Interface\\Icons\\Spell_Holy_WordFortitude") } end },
    DRUID = { jumps = { { "SEC_DRUIDMANA" }, { "SEC_NAMEPLATES", 2, "SEC_NP_COMBO" }, { "SEC_WARNINGS", 1, "WARN_GROUP_BUFFS" } },
        quick = function() return { icon(check(L.OPT_DM, L.OPT_DM_TIP, druidmana, "enabled"), "Interface\\Icons\\Ability_Druid_CatForm"),
            icon(check(L.OPT_NP_COMBO, L.OPT_NP_COMBO_TIP, nameplates, "combo"), "Interface\\Icons\\Ability_Rogue_Eviscerate"),
            icon(check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", { "warnings" }), "Interface\\Icons\\Spell_Holy_WordFortitude") } end },
    PALADIN = { jumps = { { "SEC_WARNINGS", 1, "WARN_GROUP_BUFFS" } },
        quick = function() return { icon(check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", { "warnings" }), "Interface\\Icons\\Spell_Holy_WordFortitude") } end },
    WARRIOR = { jumps = { { "SEC_WARNINGS", 1, "WARN_GROUP_BUFFS" } },
        quick = function() return { icon(check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", { "warnings" }), "Interface\\Icons\\Spell_Holy_WordFortitude") } end },
}
-- cls: the class to show it for (the development tools); yours when nil
-- the start page's head: your class crest, its name in the class colour, what the page is for
function O.StartHead(cls)
    local cname, mine = UnitClass("player")
    if cls and cls ~= mine then
        cname = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls
    else
        cls = mine
    end
    local col = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls or ""]
    local shown = col and col.colorStr and ("|c" .. col.colorStr .. (cname or "") .. "|r") or (cname or "")
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cls or ""]
    return { icon = c and "Interface\\TargetingFrame\\UI-Classes-Circles" or "Interface\\Icons\\INV_Misc_Book_09",
        coords = c and { c[1], c[2], c[3], c[4] }, title = shown, sub = L.START_TEXT }
end
-- cls: the class to show it for (the development tools); yours when nil
function O.StartSpecs(cls)
    cls = cls or select(2, UnitClass("player"))
    local entry = O.CLASS_START[cls or ""] or {}
    local out = {}
    -- your procs: on / off at once and a test in one row, the procs as tiles like on their page
    out[#out + 1] = header(L.SEC_PROCS)
    out[#out + 1] = procSet(check(L.START_PROCS_ON, L.OPT_PROCS_TIP, procs, "enabled"))
    out[#out + 1] = buttons(L.OPT_PROC_TEST, L.OPT_PROC_TEST_TIP, { { L.OPT_PROC_TEST_BTN, function() ns.Procs:Test() end } }, { "procs" })
    local tiles = O.ProcTiles(cls)
    if #tiles > 0 then
        out[#out + 1] = { type = "proctiles", procs = tiles, needs = { "procs" }, hint = L.PROC_TILE_HINT, placeLabel = "",
            onChange = function() ns.Procs:Rebuild() end }
    end
    -- the class's quick settings: switches as tiles (icon, name, on / off), the rest (a slider) below in a card
    local quick = entry.quick and entry.quick() or {}
    if #quick > 0 then
        out[#out + 1] = header(L.START_SEC_QUICK)
        local toggles, rest = {}, {}
        for _, q in ipairs(quick) do
            if q.type == "check" then toggles[#toggles + 1] = q else rest[#rest + 1] = q end
        end
        if #toggles > 0 then out[#out + 1] = { type = "toggles", items = toggles } end
        for _, q in ipairs(rest) do out[#out + 1] = q end
    end
    -- jumps
    out[#out + 1] = header(L.START_SEC_JUMP)
    local jumps = { { "SEC_PROCS" } }
    for _, j in ipairs(entry.jumps or {}) do jumps[#jumps + 1] = j end
    for _, j in ipairs({ { "SEC_PANEL" }, { "SEC_TOGETHER" }, { "SEC_LOOTOPT" } }) do jumps[#jumps + 1] = j end
    -- as tiles: the page's icon and name, below it the tab it opens (else the section it is in)
    local tiles = {}
    for _, j in ipairs(jumps) do
        local i = pageIndex(j[1])
        local p = i and O.PAGES[i]
        if p then
            tiles[#tiles + 1] = { icon = p.icon, title = L[j[1]], sub = j[3] and L[j[3]] or L[p.group], onClick = jump(j[1], j[2]) }
        end
    end
    out[#out + 1] = { type = "jumps", items = tiles }
    -- the colours and the setup wizard: often looked for first
    out[#out + 1] = header(L.SEC_GENERAL)
    out[#out + 1] = choice(L.OPT_THEME, L.OPT_THEME_TIP, root, "theme", { { "forever", L.THEME_FOREVER }, { "readycheck", L.THEME_READYCHECK } })
    out[#out + 1] = buttons(L.WZ_OPEN, L.WZ_OPEN_TIP, { { L.WZ_OPEN_BTN, function() ns.Wizard:Open(true) end } })
    out[#out + 1] = buttons(L.WZ_NEWS, L.WZ_NEWS_TIP, { { L.WZ_NEWS_BTN, function() ns.Wizard:OpenNews() end } })
    return out
end

-- Pages in groups (shown as titles in the list). A page with `master` gets the feature's on/off switch in its header,
-- the list greys out switched-off features. build() -> specs (UI.lua).
local PAGES = {
    -- Start: the most important settings for the class you play, and jumps to its pages
    { group = "NAV_START", icon = "Interface\\Icons\\INV_Misc_Book_09", title = "SEC_START", head = function() return O.StartHead() end,
        build = function() return O.StartSpecs() end },
    -- General ----------------------------------------------------------------------------------------------------
    { group = "NAV_GENERAL", icon = "Interface\\Icons\\INV_Misc_Gear_01", title = "SEC_GENERAL", build = function()
        local langs = {}
        for _, l in ipairs(LANGUAGES) do langs[#langs + 1] = { l[1], l[2] or L.LANG_AUTO } end
        return {
            header(L.SEC_GENERAL),
            -- one setting for the colours of everything: panel, windows, options
            choice(L.OPT_THEME, L.OPT_THEME_TIP, root, "theme", { { "forever", L.THEME_FOREVER }, { "readycheck", L.THEME_READYCHECK } },
                nil),
            choice(L.OPT_LANGUAGE, L.OPT_LANGUAGE_TIP, root, "language", langs, nil, function(v)
                ns.SetLanguage(v)
                -- panel cells keep their widest width; texts in another language start over
                if ns.Elements and ns.Elements.ResetWidths then ns.Elements:ResetWidths() end
            end),
            choice(L.OPT_MOTION, L.OPT_MOTION_TIP, root, "motion", { { "full", L.MOTION_FULL },
                { "reduced", L.MOTION_REDUCED }, { "off", L.MOTION_OFF } }),
            check(L.OPT_VERSIONCHECK, L.OPT_VERSIONCHECK_TIP, root, "versionCheck"),
            header(L.SEC_MOVE),
            { type = "text", label = L.MOVE_TEXT },
            buttons(L.OPT_MOVE, L.OPT_MOVE_TIP, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit } }),
            header(L.WZ_OPEN),
            buttons(L.WZ_OPEN, L.WZ_OPEN_TIP, { { L.WZ_OPEN_BTN, function() ns.Wizard:Open(true) end } }),
            buttons(L.WZ_NEWS, L.WZ_NEWS_TIP, { { L.WZ_NEWS_BTN, function() ns.Wizard:OpenNews() end } }),
        }
    end },
    -- the characters the addon knows; ones that no longer exist can be removed (gold overview, mail list ...)
    { group = "NAV_GENERAL", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", title = "SEC_CHARS", build = function()
        local list = { { type = "text", label = L.CHARS_TIP } }
        local me, myRealm = UnitName("player"), ns.Realm()
        local lastRealm
        -- the realms known (for characters the game filed under none)
        local realms = {}
        for realm in pairs(ns.db.gold or {}) do if realm ~= "" and realm ~= "?" then realms[#realms + 1] = realm end end
        table.sort(realms)
        for _, c in ipairs(ns.Characters()) do
            local realm, faction, name, e = c[1], c[2], c[3], c[4]
            if realm ~= lastRealm then
                list[#list + 1] = header((realm == "" or realm == "?") and L.CHARS_NOREALM or ns.ShortRealm(realm))
                lastRealm = realm
            end
            local col = RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class or ""]
            local full = ns.CharName(name, e)
            local label = (col and col.colorStr and ("|c" .. col.colorStr .. full .. "|r") or full)
                .. (e.level and ("  |cff9d9d9d" .. L.LVL_N:format(e.level) .. "|r") or "")
            local tip = (FACTION_ALLIANCE and faction == "Alliance" and FACTION_ALLIANCE)
                or (FACTION_HORDE and faction == "Horde" and FACTION_HORDE) or faction
            if realm == "" or realm == "?" then
                -- realm not known: a button per known realm puts it there (and remove, as for the others)
                local btns = {}
                for _, r in ipairs(realms) do
                    btns[#btns + 1] = { L.CHARS_MOVE:format(ns.ShortRealm(r)), function()
                        ns.MoveCharacter(realm, faction, name, r)
                        O:Render(true)
                    end }
                end
                btns[#btns + 1] = { L.CHARS_REMOVE, function() ns.RemoveCharacter(realm, faction, name); O:Render(true) end }
                list[#list + 1] = buttons(label, L.CHARS_NOREALM_TIP, btns)
            elseif name == me and realm == myRealm then
                -- a row without a button, so it stays in its realm's card
                list[#list + 1] = buttons(label .. "  |cff9d9d9d(" .. L.CHARS_YOU .. ")|r", tip, {})
            else
                list[#list + 1] = buttons(label, tip, { { L.CHARS_REMOVE, function()
                    ns.RemoveCharacter(realm, faction, name)
                    O:Render(true)
                end } })
            end
        end
        return list
    end },
    -- Lua errors: caught from every addon, listed with their source, the text to copy and share
    { group = "NAV_GENERAL", icon = "Interface\\Icons\\Trade_Engineering", title = "SEC_ERRORS", tabsByHeader = true,
        master = { errors, "enabled", tip = "OPT_ERR_TIP" },
        -- a test error (development copy only)
        action = function()
            if ns.name ~= "ForeverQoLPanel_Dev" then return nil end
            return { L.ERR_TEST_BTN, function() ns.Errors.Test() end, L.ERR_TEST_TIP }
        end, build = function()
        local Ed = { "errors" }
        local sounds = {}
        for _, k in ipairs(ns.Warnings.SOUND_ORDER) do sounds[#sounds + 1] = { k, L["SND_" .. k:upper()] } end
        local all, ours = ns.Errors.Counts()
        return {
            -- settings and the recorded errors: a tab each
            header(L.ERR_SEC_SETTINGS),
            { type = "text", label = L.ERR_TEXT },
            -- another addon that collects errors may keep them to itself: said always, and in red when it does
            { type = "callout", warn = not ns.Errors.Active(), label = ns.Errors.Active() and L.ERR_OTHER_NOTE or L.ERR_OTHER_NOW },
            (function() local h = header(L.ERR_SEC_NOTIFY); h.inTab = true; return h end)(),
            check(L.OPT_ERR_SOUND, nil, errors, "sound", Ed),
            choice(L.OPT_WARN_SOUND_CAT, nil, errors, "soundChoice", sounds, { "errors", "errsound" },
                function() ns.Warnings.PlaySound(ns.db.errors.soundChoice) end, true),
            check(L.OPT_ERR_MARK, L.OPT_ERR_MARK_TIP, errors, "mark", Ed),
            header(L.ERR_SEC_LIST2),
            { type = "note", label = all == 0 and L.ERR_COUNT_NONE or L.ERR_COUNT:format(all, ours) },
            { type = "custom", key = "errors", make = ns.Errors.MakeView, fill = ns.Errors.FillView },
            all > 0 and { type = "errorcode" } or nil,
            buttons(L.ERR_CLEAR, nil, { { L.ERR_CLEAR_BTN, function() ns.Errors.Clear(); O:Render(true) end } }),
        }
    end },
    -- Interface --------------------------------------------------------------------------------------------------
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\INV_Misc_Note_06", title = "SEC_PANEL",
        master = { panel, "enabled", tip = "OPT_PANEL_TIP", reload = true }, build = function()
        local P = { "panel" }
        return {
            header(L.SEC_BEHAVIOUR),
            { type = "shot", name = "panel", label = L.SHOT_PANEL },
            choice(L.OPT_POSITION, L.OPT_POSITION_TIP, panel, "position", { { "top", L.POS_TOP }, { "bottom", L.POS_BOTTOM } }, P),
            check(L.PIN_PANEL, L.PIN_HINT, panel, "pinned", P),
            slider(L.OPT_DELAY, L.OPT_DELAY_TIP, "delay", 1, 15, 0.5, " s", P),
            header(L.SEC_LOOK),
            choice(L.OPT_SKIN, L.OPT_SKIN_TIP, panel, "skin", { { "classic", L.SKIN_CLASSIC }, { "modern", L.SKIN_MODERN } }, P),
            choice(L.OPT_CORNERS, nil, panel, "corners", { { "square", L.CORNERS_SQUARE }, { "round", L.CORNERS_ROUND } },
                { "panel", "modern" }, nil, true),
            choice(L.OPT_RIM, L.OPT_RIM_TIP, panel, "rim", { { "bronze", L.RIM_BRONZE }, { "silver", L.RIM_SILVER },
                { "dark", L.RIM_DARK } }, { "panel", "themeRim" }),
            choice(L.OPT_BORDER, L.OPT_BORDER_TIP, panel, "border", { { 1, L.BORDER_THIN }, { 2, L.BORDER_NORMAL },
                { 3, L.BORDER_THICK } }, P),
            choice(L.OPT_ICONBORDER, nil, panel, "iconBorder", { { "round", L.BORDER_ROUND }, { "square", L.BORDER_SQUARE },
                { "none", L.NONE } }, P),
            choice(L.OPT_SEP, L.OPT_SEP_TIP, panel, "separator", { { "line", L.SEP_LINE }, { "dot", L.SEP_DOT },
                { "none", L.NONE } }, P),
            slider(L.OPT_PAD, L.OPT_PAD_TIP, "pad", 2, 20, 1, " px", P),
            slider(L.OPT_HEIGHT, L.OPT_HEIGHT_TIP, "height", 20, 40, 1, " px", P),
            slider(L.OPT_FONTSIZE, nil, "fontSize", 9, 16, 1, " pt", P),
            choice(L.OPT_NOTICE, L.OPT_NOTICE_TIP, panel, "noticeEffect", { { "pulse", L.NOTICE_PULSE }, { "glow", L.NOTICE_GLOW },
                { "blink", L.NOTICE_BLINK }, { "icon", L.NOTICE_ICON }, { "none", L.NONE } }, P),
            -- a test for the width animation, only in the development copy
            ns.name == "ForeverQoLPanel_Dev" and buttons(L.OPT_TEST_WIDTH, L.OPT_TEST_WIDTH_TIP,
                { { L.OPT_TEST_WIDTH_BTN, function() ns.Elements:TestWidths() end } }, P) or nil,
        }
    end },
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", title = "SEC_ELEMENTS", tabsByHeader = true,
        off = function() return not ns.db.panel.enabled end, build = function()
        -- every element with its own settings right below it (indented, greyed while the element is off)
        local SUB = {
            zone = { { "zoneCoords", L.OPT_ZONE_COORDS } },
            xph = { { "xphTime", L.OPT_XPH_TIME, L.OPT_XPH_TIME_TIP } },
            clock = { { "serverTime", L.OPT_SERVER_TIME }, { "minimapClock", L.OPT_MM_CLOCK, nil, true } },
            addons = { { "addonsIconOnly", L.OPT_ADDONS_ICON } },
            tracking = { { "trackingIconOnly", L.OPT_TRACKING_ICON } },
            wim = { { "wimHideButton", L.OPT_WIM_HIDE_BTN, L.OPT_WIM_HIDE_BTN_TIP }, { "wimHideEmpty", L.OPT_HIDE_EMPTY_WIM } },
            mail = { { "mailHideEmpty", L.OPT_HIDE_EMPTY_MAIL } },
        }
        local items = function() return ns.db.panel.items end
        -- one card per theme; elements of other classes (ammo, soul shards) are left out
        local list = { { type = "text", label = L.ITEMS_TIP } }
        for _, g in ipairs(ns.Elements:Grouped()) do
            if #g[2] > 0 then
                list[#list + 1] = header(g[1])
                for _, key in ipairs(g[2]) do
                    list[#list + 1] = check(L["ITEM_" .. key], nil, items, key, { "panel" })
                    for _, s in ipairs(SUB[key] or {}) do
                        list[#list + 1] = check(s[2], s[3], opts, s[1], not s[4] and { "panel", key } or nil, { indent = true })
                    end
                end
            end
        end
        return list
    end },
    -- XP and reputation bar: one page, a tab each
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight", title = "SEC_BARS", tabs = {
    { title = "SEC_XPBAR",
        master = { panel, "xpbar", tip = "OPT_XPBAR_TIP", needs = { "panel" } }, build = function()
        local X = { "xpbar" }
        local ticks = { { 0, L.NONE } }
        for _, n in ipairs({ 5, 10, 20, 25 }) do ticks[#ticks + 1] = { n, L.TICKS_N:format(n) } end
        return {
            header(L.SEC_LAYOUT),
            choice(L.OPT_XP_PLACE, L.OPT_XP_PLACE_TIP, panel, "xpPlace", { { "panel", L.PLACE_PANEL }, { "free", L.PLACE_FREE },
                { "minimap", L.PLACE_MINIMAP } }, X, function() O:Render(true) end),
            -- the ring's picture only while the ring is chosen (else it looked as if the bar were always a ring)
            ns.db.panel.xpPlace == "minimap" and { type = "shot", name = "xpring", label = L.SHOT_XPRING, height = 150 } or nil,
            choice(L.OPT_RING_WIDTH, nil, panel, "ringWidth", { { "thin", L.RING_THIN }, { "medium", L.RING_MEDIUM },
                { "wide", L.RING_WIDE } }, { "xpbar", "xpring" }, nil, true),
            slider(L.OPT_RING_GAP, L.OPT_RING_GAP_TIP, "ringGap", 0, 20, 1, " px", { "xpbar", "xpring" }, nil, true),
            buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_RESET_BTN, function() ns.db.panel.xpPos = nil; ns.Refresh() end } }, { "xpbar", "xpfree" }),
            choice(L.OPT_STYLE, L.OPT_STYLE_TIP, panel, "style", { { "edge", L.STYLE_EDGE }, { "rail", L.STYLE_RAIL } }, X),
            slider(L.OPT_GAP, L.OPT_GAP_TIP, "gap", 4, 40, 1, " px", { "xpbar", "rail" }),
            slider(L.OPT_WIDTH, L.OPT_WIDTH_TIP, "barWidth", 200, 2000, 10, " px", X),
            choice(L.OPT_TICKS, nil, panel, "ticks", ticks, X),
            header(L.SEC_XPTEXT),
            check(L.OPT_XPTEXT, L.OPT_XPTEXT_TIP, panel, "xpText", { "xpbar", "xpnotring" }),
            check(L.OPT_XPTEXT_VALUES, nil, panel, "xpTextValues", { "xpbar", "xptext", "xpnotring" }, { indent = true }),
            check(L.OPT_XPTEXT_PERCENT, nil, panel, "xpTextPercent", { "xpbar", "xptext", "xpnotring" }, { indent = true }),
            check(L.OPT_XPTEXT_TIME, L.OPT_XPTEXT_TIME_TIP, panel, "xpTextTime", { "xpbar", "xptext", "xpnotring" }, { indent = true }),
            check(L.OPT_XPTEXT_RESTED, nil, panel, "xpTextRested", { "xpbar", "xptext", "xpnotring" }, { indent = true }),
            choice(L.OPT_XPTEXT_POS, L.OPT_XPTEXT_POS_TIP, panel, "xpTextPos", { { "on", L.XPTEXT_ON }, { "below", L.XPTEXT_BELOW } },
                { "xpbar", "xptext", "xpnotring" }, nil, true),
            slider(L.OPT_XPTEXT_SIZE, nil, "xpTextSize", 8, 16, 1, " pt", { "xpbar", "xptext", "xpnotring" }, panel, true),
            slider(L.OPT_XPTEXT_GAP, L.OPT_XPTEXT_GAP_TIP, "xpTextGap", 1, 6, 1, "", { "xpbar", "xptext", "xpnotring" }, panel, true),
            header(L.SEC_PREVIEW),
            check(L.OPT_DONE, L.OPT_DONE_TIP, panel, "questPreview", X),
            choice(L.OPT_QSTYLE, L.OPT_QSTYLE_TIP, panel, "questStyle", { { "veil", L.QSTYLE_VEIL }, { "frame", L.QSTYLE_FRAME },
                { "line", L.QSTYLE_LINE }, { "glow", L.QSTYLE_GLOW }, { "shimmer", L.QSTYLE_SHIMMER },
                { "stripes", L.QSTYLE_STRIPES } }, { "xpbar", "preview" }, nil, true),
            check(L.OPT_PULSE, L.OPT_PULSE_TIP, panel, "readyPulse", { "xpbar", "preview" }, { indent = true }),
            check(L.OPT_LOG, L.OPT_LOG_TIP, panel, "logPreview", X),
            header(L.SEC_BLIZZARD),
            check(L.OPT_HIDE_BLIZZ, L.OPT_HIDE_BLIZZ_TIP, panel, "hideBlizzardXP", X),
        }
    end },
    { title = "SEC_REP",
        master = { panel, "repBar", tip = "OPT_REPBAR_TIP", needs = { "panel" } }, build = function()
        local R, T = { "repbar" }, { "repbar", "reptext" }
        local ticks = { { 0, L.NONE } }
        for _, n in ipairs({ 5, 10, 20, 25 }) do ticks[#ticks + 1] = { n, L.TICKS_N:format(n) } end
        return {
            header(L.SEC_LAYOUT),
            choice(L.OPT_REP_PLACE, L.OPT_REP_PLACE_TIP, panel, "repPlace", { { "attach", L.REP_ATTACH },
                { "below", L.REP_BELOW }, { "free", L.PLACE_FREE }, { "minimap", L.PLACE_MINIMAP } }, R),
            choice(L.OPT_RING_WIDTH, nil, panel, "repRingWidth", { { "thin", L.RING_THIN }, { "medium", L.RING_MEDIUM },
                { "wide", L.RING_WIDE } }, { "repbar", "repring" }, nil, true),
            slider(L.OPT_RING_GAP, L.OPT_REP_RING_GAP_TIP, "repRingGap", 0, 20, 1, " px", { "repbar", "repring" }, nil, true),
            buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_RESET_BTN, function() ns.db.panel.repPos = nil; ns.Refresh() end } }, { "repbar", "repfree" }),
            slider(L.OPT_REP_WIDTH, L.OPT_REP_WIDTH_TIP, "repWidth", 50, 100, 5, " %", R),
            choice(L.OPT_TICKS, nil, panel, "repTicks", ticks, R),
            header(L.SEC_XPTEXT),
            check(L.OPT_XPTEXT, nil, panel, "repText", R),
            check(L.OPT_REPTEXT_NAME, nil, panel, "repTextName", T, { indent = true }),
            check(L.OPT_REPTEXT_STANDING, nil, panel, "repTextStanding", T, { indent = true }),
            check(L.OPT_REPTEXT_VALUES, nil, panel, "repTextValues", T, { indent = true }),
            check(L.OPT_XPTEXT_PERCENT, nil, panel, "repTextPercent", T, { indent = true }),
            choice(L.OPT_XPTEXT_POS, L.OPT_XPTEXT_POS_TIP, panel, "repTextPos", { { "on", L.XPTEXT_ON }, { "below", L.XPTEXT_BELOW } },
                T, nil, true),
            slider(L.OPT_XPTEXT_SIZE, nil, "repTextSize", 7, 14, 1, " pt", T, panel, true),
        }
    end },
    -- the hunter pet's XP bar
    { title = "SEC_PET", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming",
        master = { panel, "petBar", tip = "OPT_PETBAR_TIP", needs = { "panel", "hunter" } }, build = function()
        local P = { "petbar" }
        local ticks = { { 0, L.NONE } }
        for _, n in ipairs({ 5, 10, 20, 25 }) do ticks[#ticks + 1] = { n, L.TICKS_N:format(n) } end
        local colors = {}
        for _, c in ipairs(ns.PetXP.COLOR_ORDER) do colors[#colors + 1] = { c, L["COLOR_" .. c:upper()] } end
        return {
            header(L.SEC_LAYOUT),
            choice(L.OPT_PET_PLACE, L.OPT_PET_PLACE_TIP, panel, "petPlace", { { "side", L.PET_SIDE }, { "attach", L.PET_ATTACH },
                { "minimap", L.PLACE_MINIMAP }, { "free", L.PLACE_FREE }, { "portrait", L.PET_PORTRAIT } }, P),
            choice(L.OPT_PET_SIDE, nil, panel, "petSide", { { "left", L.SIDE_LEFT }, { "right", L.SIDE_RIGHT } }, { "petbar", "petside" }, nil, true),
            slider(L.OPT_PET_SIDEWIDTH, L.OPT_PET_SIDEWIDTH_TIP, "petSideWidth", 15, 50, 1, " %", { "petbar", "petside" }, nil, true),
            slider(L.OPT_PET_WIDTH, nil, "petWidth", 40, 100, 5, " %", { "petbar", "petattach" }, nil, true),
            slider(L.OPT_PET_FREEW, nil, "petFreeWidth", 60, 400, 10, " px", { "petbar", "petfree" }, nil, true),
            slider(L.OPT_PET_FREEH, nil, "petFreeHeight", 6, 20, 1, " px", { "petbar", "petfree" }, nil, true),
            buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_RESET_BTN, function() ns.db.panel.petPos = nil; ns.Refresh() end } }, { "petbar", "petfree" }),
            slider(L.OPT_PET_PORTW, L.OPT_PET_PORTW_TIP, "petPortraitWidth", 0, 300, 5, " px", { "petbar", "petportrait" }, nil, true),
            slider(L.OPT_PET_FREEH, nil, "petPortraitHeight", 6, 20, 1, " px", { "petbar", "petportrait" }, nil, true),
            slider(L.OPT_PET_PORTX, nil, "petPortraitX", -150, 150, 1, " px", { "petbar", "petportrait" }, nil, true),
            slider(L.OPT_PET_PORTY, nil, "petPortraitY", -60, 60, 1, " px", { "petbar", "petportrait" }, nil, true),
            header(L.SEC_LOOK),
            choice(L.OPT_PET_LEVEL, L.OPT_PET_LEVEL_TIP, panel, "petLevel", { { "beside", L.PET_LEVEL_BESIDE }, { "on", L.XPTEXT_ON }, { "off", L.PET_LEVEL_OFF } }, P),
            choice(L.OPT_PET_COLOR, nil, panel, "petColor", colors, P),
            choice(L.OPT_TICKS, nil, panel, "petTicks", ticks, P),
        }
    end },
    } },
    -- action buttons: state colours and cooldown numbers
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\Ability_Marksmanship", title = "SEC_BUTTONS", build = function()
        local colors = function() return ns.db.buttons.colors end
        local cdColors = function() return ns.db.buttons.cdColors end
        local R, C = { "btnrange" }, { "btncd" }
        return {
            { type = "text", label = L.BTN_TIP },
            { type = "buttonpreview" },
            header(L.SEC_BTN_COLORS),
            check(L.OPT_BTN_RANGE, L.OPT_BTN_RANGE_TIP, btns, "range"),
            color(L.BTN_COL_RANGE, nil, colors, "range", R),
            color(L.BTN_COL_MANA, nil, colors, "mana", R),
            color(L.BTN_COL_UNUSABLE, nil, colors, "unusable", R),
            header(L.SEC_BTN_CD),
            check(L.OPT_BTN_CD, L.OPT_BTN_CD_TIP, btns, "cd"),
            slider(L.OPT_XPTEXT_SIZE, nil, "cdSize", 8, 32, 1, " pt", C, btns),
            choice(L.OPT_BTN_OUTLINE, nil, btns, "cdOutline", { { "none", L.NONE }, { "OUTLINE", L.OUTLINE_NORMAL },
                { "THICKOUTLINE", L.OUTLINE_THICK } }, C),
            check(L.OPT_BTN_SHADOW, nil, btns, "cdShadow", C),
            slider(L.OPT_BTN_MIN, L.OPT_BTN_MIN_TIP, "cdMin", 0, 10, 0.5, " s", C, btns),
            slider(L.OPT_BTN_SHORT, L.OPT_BTN_SHORT_TIP, "cdShort", 1, 15, 1, " s", C, btns),
            check(L.OPT_BTN_DECIMALS, nil, btns, "cdDecimals", C),
            color(L.BTN_COL_LONG, nil, cdColors, "long", C),
            color(L.BTN_COL_MID, nil, cdColors, "mid", C),
            color(L.BTN_COL_SHORT, nil, cdColors, "short", C),
        }
    end },
    -- cast bars of target and focus
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry", title = "SEC_CASTBAR", build = function()
        local list = { { type = "text", label = L.CB_TIP } }
        local modes = { { "default", L.CB_DEFAULT }, { "hide", L.CB_HIDE }, { "free", L.PLACE_FREE } }
        for _, def in ipairs(ns.CastBar.BARS) do
            if def.key == "target" or ns.CastBar.Has(def.key) then
                local key = def.key
                list[#list + 1] = header(L[def.label])
                list[#list + 1] = choice(L.OPT_CB_MODE, nil, castbar, key, modes)
                list[#list + 1] = slider(L.OPT_CB_SCALE, nil, key .. "Scale", 0.5, 2, 0.05, "x", { "cb" .. key }, castbar, true)
                list[#list + 1] = buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                    { L.OPT_WARN_RESET_BTN, function() ns.db.castbar[key .. "Pos"] = nil; ns.Refresh() end } }, { "cb" .. key })
            end
        end
        return list
    end },
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\INV_Misc_Map_01", title = "WZ_MINIMAP", build = function()
        return {
            header(L.SEC_MM_SHAPE),
            choice(L.OPT_MM_SHAPE, L.OPT_MM_SHAPE_TIP, minimap, "shape", { { "round", L.MM_ROUND }, { "square", L.MM_SQUARE } }),
            choice(L.OPT_MM_LOOK, L.OPT_MM_LOOK_TIP, minimap, "look", { { "classic", L.SKIN_CLASSIC }, { "modern", L.SKIN_MODERN } },
                { "mmsquare" }, nil, true),
            header(L.SEC_MM_SHOW),
            check(L.OPT_MM_ZONE, L.OPT_MM_SHOW_TIP, minimap, "zone"),
            check(L.OPT_MM_CLOCK, L.OPT_MM_SHOW_TIP, opts, "minimapClock"),
            check(L.OPT_MM_CALENDAR, L.OPT_MM_SHOW_TIP, minimap, "calendar"),
            check(L.OPT_MM_TRACKING, L.OPT_MM_SHOW_TIP, minimap, "tracking"),
            check(L.OPT_MM_ADDONS, L.OPT_MM_SHOW_TIP, minimap, "addons"),
            check(L.OPT_MM_COORDS, L.OPT_MM_SHOW_TIP, minimap, "coords"),
            header(L.SEC_MM_BUTTONS),
            { type = "text", label = L.WZ_MINIMAP_TEXT },
            check(L.OPT_COLLECT, L.OPT_COLLECT_TIP, panel, "collectButtons", { "panel" }),
            check(L.OPT_FLOATING, L.OPT_FLOATING_TIP, minimap, "floating", { "noPanel" }),
            check(L.OPT_MM_BUTTON, L.OPT_MM_BUTTON_TIP, minimap, "show", { "noCollect" }),
        }
    end },
    -- nameplates: quest marks, combo points and threat, a tab each, both with the sample plate on top
    { group = "NAV_COMBAT", icon = "Interface\\Icons\\Ability_Hunter_SniperShot", title = "SEC_NAMEPLATES", tabs = {
    { title = "SEC_NP_QUEST", master = { nameplates, "enabled", tip = "OPT_NP_TIP" }, build = function()
        local N = { "nameplates" }
        return {
            { type = "nppreview" },
            { type = "text", label = L.WZ_NP_TEXT },
            check(L.OPT_NP_PROGRESS, nil, nameplates, "progress", N),
            header(L.SEC_LOOK),
            choice(L.OPT_NP_POS, nil, nameplates, "position", { { "left", L.NP_LEFT }, { "right", L.NP_RIGHT },
                { "top", L.NP_TOP }, { "topleft", L.NP_TOPLEFT }, { "topright", L.NP_TOPRIGHT } }, N),
            slider(L.OPT_NP_SIZE, nil, "size", 12, 36, 1, " px", N, nameplates),
            slider(L.OPT_NP_X, L.OPT_NP_OFFSET_TIP, "x", -40, 40, 1, " px", N, nameplates),
            slider(L.OPT_NP_Y, L.OPT_NP_OFFSET_TIP, "y", -40, 40, 1, " px", N, nameplates),
        }
    end },
    { title = "SEC_NP_COMBO", master = { nameplates, "combo", tip = "OPT_NP_COMBO_TIP", needs = { "combo" } }, build = function()
        local Cb = { "combo", "npcombo" }
        return {
            { type = "nppreview" },
            -- the news text without its last point (about the shared page: news, not a setting)
            { type = "text", label = (L.WZ_NPCOMBO_TEXT:gsub("\n%*[^\n]*$", "")) },
            check(L.OPT_NP_COMBO_OTHERS, L.OPT_NP_COMBO_OTHERS_TIP, nameplates, "comboOthers", Cb),
            header(L.SEC_LOOK),
            choice(L.OPT_NP_COMBO_STYLE, nil, nameplates, "comboStyle", (function()
                local out = {}
                for _, k in ipairs(ns.ComboPlates.STYLE_ORDER) do out[#out + 1] = { k, L["NP_COMBO_" .. k:upper()] } end
                return out
            end)(), Cb),
            choice(L.OPT_NP_POS, nil, nameplates, "comboPos", { { "below", L.NP_BELOW }, { "above", L.NP_ABOVE } }, Cb),
            slider(L.OPT_NP_SIZE, nil, "comboSize", 8, 30, 1, " px", Cb, nameplates),
            slider(L.OPT_NP_COMBO_GAP, nil, "comboGap", 0, 12, 1, " px", Cb, nameplates),
            slider(L.OPT_NP_X, L.OPT_NP_OFFSET_TIP, "comboX", -60, 60, 1, " px", Cb, nameplates),
            -- untouched (or back at that value) it follows the enemy's cast bar: see ComboPlates.lua
            (function()
                local s = slider(L.OPT_NP_Y, L.OPT_NP_COMBO_Y_TIP, "comboY", -40, 40, 1, " px", Cb, nameplates)
                s.get = ns.ComboPlates.OffsetY
                s.set = function(v)
                    if v == ns.ComboPlates.DefaultY() then v = nil end
                    ns.db.nameplates.comboY = v
                end
                return s
            end)(),
        }
    end },
    { title = "SEC_NP_THREAT", master = { nameplates, "threat", tip = "OPT_NP_THREAT_TIP" }, build = function()
        local Th = { "npthreat" }
        return {
            { type = "nppreview" },
            { type = "text", label = L.WZ_NPTHREAT_TEXT },
            choice(L.OPT_NP_THREAT_NUMBER, L.OPT_NP_THREAT_NUMBER_TIP, nameplates, "threatNumber",
                { { "pull", L.NP_THREAT_PULL }, { "raw", L.NP_THREAT_RAW } }, Th),
            choice(L.OPT_NP_THREAT_COLORS, L.OPT_NP_THREAT_COLORS_TIP, nameplates, "threatColors",
                { { "normal", L.NP_THREAT_NORMAL }, { "tank", L.NP_THREAT_TANK }, { "reversed", L.NP_THREAT_REVERSED } }, Th),
            check(L.OPT_NP_THREAT_FILL, nil, nameplates, "threatFill", Th),
            check(L.OPT_NP_THREAT_WARN, L.OPT_NP_THREAT_WARN_TIP, nameplates, "threatWarn", Th),
            slider(L.OPT_NP_THREAT_WARNAT, nil, "threatWarnAt", 50, 100, 5, " %", { "npthreat", "npthreatwarn" }, nameplates, true),
            check(L.OPT_NP_THREAT_GROUP, nil, nameplates, "threatGroup", Th),
            header(L.SEC_NP_TINT),
            check(L.OPT_NP_TINT, L.OPT_NP_TINT_TIP, nameplates, "threatTint", Th),
            color(L.OPT_NP_TINT_COLOR, nil, nameplates, "threatTintColor", { "npthreat", "nptint" }),
            check(L.OPT_NP_TANKTINT, L.OPT_NP_TANKTINT_TIP, nameplates, "threatTankTint", Th),
            color(L.OPT_NP_TINT_COLOR, nil, nameplates, "threatTankTintColor", { "npthreat", "nptanktint" }),
            header(L.SEC_LOOK),
            choice(L.OPT_NP_POS, nil, nameplates, "threatPos", { { "below", L.NP_THREAT_BELOW }, { "above", L.NP_THREAT_ABOVE },
                { "right", L.NP_THREAT_RIGHT }, { "left", L.NP_THREAT_LEFT } }, Th),
            slider(L.OPT_NP_THREAT_SCALE, nil, "threatScale", 0.5, 2, 0.05, "x", Th, nameplates),
            slider(L.OPT_NP_X, L.OPT_NP_OFFSET_TIP, "threatX", -60, 60, 1, " px", Th, nameplates),
            slider(L.OPT_NP_Y, L.OPT_NP_OFFSET_TIP, "threatY", -40, 40, 1, " px", Th, nameplates),
        }
    end },
    } },
    -- druid mana in Cat and Bear Form, in the player frame's third slot
    { group = "NAV_COMBAT", icon = "Interface\\Icons\\Ability_Druid_CatForm", title = "SEC_DRUIDMANA",
        master = { druidmana, "enabled", tip = "OPT_DM_TIP", needs = { "druid" } }, build = function()
        local Dm = { "druid", "dmana" }
        return {
            { type = "manapreview" },
            { type = "text", label = L.WZ_DM_TEXT },
            check(L.OPT_DM_TEXT, nil, druidmana, "text", Dm),
            check(L.OPT_DM_MARKER, L.OPT_DM_MARKER_TIP, druidmana, "marker", Dm),
            check(L.OPT_DM_LOW, L.OPT_DM_LOW_TIP, druidmana, "low", Dm),
            color(L.OPT_DM_COLOR, nil, druidmana, "lowColor", { "druid", "dmana", "dmlow" }),
        }
    end },
    { group = "NAV_INTERFACE", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", title = "SEC_TOOLTIP",
        master = { tooltip, "enabled", tip = "OPT_TOOLTIP_TIP" }, build = function()
        local Td = { "tooltip" }
        return {
            { type = "text", label = L.WZ_TT_TEXT },
            check(L.OPT_TT_SELL, nil, tooltip, "sellValue", Td),
            check(L.OPT_TT_COUNTS, L.OPT_TT_COUNTS_TIP, tooltip, "counts", Td),
            check(L.OPT_TT_GATHER, L.OPT_TT_GATHER_TIP, tooltip, "gather", Td),
            check(L.OPT_TT_LOOTOWNER, L.OPT_TT_LOOTOWNER_TIP, tooltip, "lootOwner", Td),
            check(L.OPT_TT_BEASTS, L.OPT_TT_BEASTS_TIP, tooltip, "beasts", { "tooltip", "hunter" }),
            check(L.OPT_TT_DE, L.OPT_TT_DE_TIP, tooltip, "disenchant", Td),
            check(L.OPT_TT_DE_ONLY, nil, tooltip, "deOnlyEnchanter", { "tooltip", "disenchant" }, { indent = true }),
        }
    end },
    -- Automation -------------------------------------------------------------------------------------------------
    { group = "NAV_AUTOMATION", icon = "Interface\\Icons\\Spell_Arcane_StudentOfMagic", title = "SEC_ACTIONBAR",
        master = { actionbar, "enabled", tip = "OPT_AB_TIP" }, build = function()
        local A = { "actionbar" }
        return {
            header(L.SEC_AUTOMATIC),
            check(L.OPT_AB_PLACE, L.OPT_AB_PLACE_TIP, actionbar, "placeNew", A),
            check(L.OPT_AB_RANKS, L.OPT_AB_RANKS_TIP, actionbar, "replaceRanks", A),
            check(L.OPT_AB_GENERAL, L.OPT_AB_GENERAL_TIP, actionbar, "general", A),
            check(L.OPT_AB_MSG, nil, actionbar, "messages", A),
            header(L.SEC_BY_HAND),
            buttons(L.AB_BTN_RANKS, L.AB_BTN_RANKS_TIP, { { L.AB_BTN_RUN, function() ns.ActionBar:UpdateRanks() end } }),
            buttons(L.AB_BTN_PLACE, L.AB_BTN_PLACE_TIP, { { L.AB_BTN_RUN, function() ns.ActionBar:PlaceMissing() end } }),
        }
    end },
    { group = "NAV_AUTOMATION", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", title = "SEC_LOOTOPT", tabsByHeader = true,
        master = { lootopt, "enabled", tip = "OPT_LOOTOPT_TIP" },
        -- the opening of the upgrade window: only in the development copy, from the header
        action = function()
            if ns.name ~= "ForeverQoLPanel_Dev" then return nil end
            return { L.OPT_RADAR_TEST, function() ns.LootOpt:TestUpgrade() end, L.OPT_LO_TEST_TIP }
        end, build = function()
        local O2 = { "lootopt" }
        local specs = { { "auto", L.LO_SPEC_AUTO } }
        for _, p in ipairs(ns.LootOpt.Profiles()) do specs[#specs + 1] = { p.key, p.label } end
        local list = {
            header(L.LO_SEC_SHOW),
            check(L.OPT_LO_TOOLTIP, L.OPT_LO_TOOLTIP_TIP, lootopt, "tooltip", O2),
            check(L.OPT_LO_UPGRADE, L.OPT_LO_UPGRADE_TIP, lootopt, "upgrade", O2),
            slider(L.OPT_LO_THRESHOLD, L.OPT_LO_THRESHOLD_TIP, "threshold", 1, 25, 1, " %", O2, lootopt, true),
            buttons(L.LO_IGNORED_UP, L.LO_IGNORED_UP_TIP, { { L.LO_RESET, function() ns.LootOpt:ResetIgnored("upgrade") end } }, O2),
            check(L.OPT_LO_FULL, L.OPT_LO_FULL_TIP, lootopt, "bagsFull", O2),
            buttons(L.LO_IGNORED_FULL, L.LO_IGNORED_FULL_TIP, { { L.LO_RESET, function() ns.LootOpt:ResetIgnored("full") end } }, O2),
            header(L.LO_SEC_RATING),
            choice(L.OPT_LO_SPEC, L.OPT_LO_SPEC_TIP, lootopt, "spec", specs, O2),
            -- dual spec: each piece rated for two specs, both percentages shown
            bind({ type = "check", label = L.OPT_LO_DUAL, tip = L.OPT_LO_DUAL_TIP, needs = O2 }, lootopt, "dual", function() O:Render(true) end),
            { type = "text", label = L.LO_WEIGHTS_TIP },
        }
        if ns.db.lootopt.dual then
            local function dualList(auto)
                local t = { { "auto", auto } }
                for _, p in ipairs(ns.LootOpt.Profiles()) do t[#t + 1] = { p.key, p.label } end
                return t
            end
            table.insert(list, #list, choice(L.OPT_LO_DUAL_A, L.OPT_LO_DUAL_PICK_TIP, lootopt, "dualA", dualList(L.LO_DUAL_AUTO_A), O2, nil, true))
            table.insert(list, #list, choice(L.OPT_LO_DUAL_B, L.OPT_LO_DUAL_PICK_TIP, lootopt, "dualB", dualList(L.LO_DUAL_AUTO_B), O2, nil, true))
        end
        for _, s in ipairs(weightSpecs()) do list[#list + 1] = s end
        list[#list + 1] = buttons(L.LO_SHARE, L.LO_SHARE_TIP, {
            { L.LO_EXPORT, function()
                local LO = ns.LootOpt
                ns.UI.CopyLink(L.LO_EXPORT_TITLE:format(UnitClass("player") or "?", LO.ProfileLabel(LO.Profile())), LO.Export())
            end },
            { L.LO_IMPORT, function()
                local LO = ns.LootOpt
                ns.UI.AskText(L.LO_IMPORT_TITLE:format(UnitClass("player") or "?", LO.ProfileLabel(LO.Profile())), function(text)
                    local n = ns.LootOpt.Import(text)
                    print("|cffffd100" .. ns.title .. "|r: " .. (n and L.LO_IMPORT_OK:format(n) or L.LO_IMPORT_BAD))
                    if n and O.frame and O.frame:IsShown() then O:Render(true) end
                end)
            end },
        }, O2)
        list[#list + 1] = buttons(L.LO_RESET_WEIGHTS, L.LO_RESET_TIP, {
            { L.LO_RESET, function()
                local cls = select(2, UnitClass("player"))
                local d = ns.db.lootopt
                local profile = ns.LootOpt.Profile()
                if d.weights[cls] then d.weights[cls][profile] = nil end
                if type(d.caps[cls]) == "table" then d.caps[cls][profile] = nil end
            end },
        }, O2)
        for _, sp in ipairs(O.SkipSpecs()) do list[#list + 1] = sp end
        return list
    end },
    { group = "NAV_AUTOMATION", icon = "Interface\\Icons\\INV_Scroll_03", title = "SEC_GAMEPLAY",
        master = { gameplay, "enabled", tip = "OPT_GAMEPLAY_TIP" }, build = function()
        local G = { "gameplay" }
        return {
            header(L.WZ_QUESTS),
            check(L.OPT_GP_ACCEPT, L.OPT_GP_SHIFT, gameplay, "questAccept", G),
            check(L.OPT_GP_TURNIN, L.OPT_GP_TURNIN_TIP, gameplay, "questTurnIn", G),
            check(L.OPT_GP_REWARD, L.OPT_GP_REWARD_TIP, gameplay, "rewardValue", G),
            check(L.OPT_GP_GOSSIP, L.OPT_GP_GOSSIP_TIP, gameplay, "gossip", G),
            header(L.WZ_MERCHANT),
            check(L.OPT_GP_SELL, L.OPT_GP_SHIFT, gameplay, "sellGrey", G),
            check(L.OPT_GP_REPAIR, nil, gameplay, "repair", G),
            check(L.OPT_GP_GUILD, nil, gameplay, "guildRepair", G, { indent = true }),
            header(L.SEC_MAIL),
            check(L.OPT_GP_MAILALTS, L.MAIL_ALTS_TIP, gameplay, "mailAlts", G),
        }
    end },
    -- Group: questing together ----------------------------------------------------------------------------------
    -- quick emotes: a wheel on a key, in the look of the game's ping wheel
    { group = "NAV_GROUP", icon = "Interface\\Icons\\Spell_Holy_Renew", title = "SEC_EMOTES",
        master = { emotes, "enabled", tip = "OPT_EM_TIP" }, build = function()
        local Em = { "emotes" }
        local E = ns.EmoteWheel
        local list = {
            { type = "emotepreview" },
            { type = "text", label = L.WZ_EM_TEXT },
            buttons(L.OPT_EM_KEY:format(E.BindingText()), L.OPT_EM_KEY_TIP, {
                { L.KEY_SET, function() E:CaptureBinding(function() O:Render(true) end) end },
                { L.KEY_CLEAR, function() E:ClearBinding(); O:Render(true) end } }, Em),
            buttons(L.OPT_EM_TRY, nil, { { L.OPT_EM_TRY_BTN, function() E:Open(false) end } }, Em),
            check(L.OPT_EM_HOLD, L.OPT_EM_HOLD_TIP, emotes, "hold", Em),
            check(L.OPT_EM_CURSOR, nil, emotes, "atCursor", Em),
            slider(L.OPT_EM_SCALE, nil, "scale", 0.6, 1.6, 0.05, "x", Em, emotes),
            header(L.SEC_EM_SLOTS),
            bind({ type = "slider", label = L.OPT_EM_COUNT, min = E.MIN, max = E.MAX, step = 1, suffix = "", needs = Em }, emotes, "count",
                function() O:Render(true) end),
        }
        local choices = E.Choices()
        for n = 1, E.Count() do
            list[#list + 1] = { type = "choice", label = L.OPT_EM_SLOT:format(n), values = choices, needs = Em,
                get = function() return (ns.db.emotes.slots or {})[n] or E.LIST[n].token end,
                set = function(v) ns.db.emotes.slots = ns.db.emotes.slots or {}; ns.db.emotes.slots[n] = v end }
        end
        return list
    end },
    { group = "NAV_GROUP", icon = "Interface\\Icons\\INV_Misc_Book_08", title = "SEC_TOGETHER", tabsByHeader = true,
        master = { together, "enabled", tip = "OPT_TOG_TIP" },
        -- the test with a made-up partner (development copy only; the rest of the tests are in the dev tools)
        action = function()
            if ns.name ~= "ForeverQoLPanel_Dev" then return nil end
            return { ns.Together.testing and L.TOG_TEST_STOP or L.TOG_TEST_START, function() ns.Together:Test(); O:Render(true) end,
                L.OPT_TOG_TEST_TIP }
        end, build = function()
        local Tg = { "together" }
        local function section(label) local h = header(label); h.inTab = true; return h end
        return {
            -- the window (the text how it works only here, not on every tab)
            header(L.TOG_SEC_WINDOW),
            { type = "text", label = L.TOG_TEXT },
            { type = "togpreview", mode = "window" },
            check(L.OPT_TOG_WINDOW, L.OPT_TOG_WINDOW_TIP, together, "window", Tg),
            -- where it stands: two screenshots to pick from
            bind({ type = "pictures", height = 170, label = L.OPT_TOG_PLACE, tip = L.OPT_TOG_PLACE_TIP, values = ns.Together.PlacePictures(),
                needs = { "together", "togwin" } }, together, "place", function() ns.Together:Changed() end),
            check(L.OPT_TOG_LOCKED, nil, together, "locked", { "together", "togwin", "togown" }, { indent = true }),
            check(L.OPT_TOG_TRACKER, L.OPT_TOG_TRACKER_TIP, together, "minimizeTracker", { "together", "togown" }),
            buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_RESET_BTN, function()
                ns.db.together.pos, ns.db.together.xpPos, ns.db.together.width, ns.db.together.maxHeight = nil, nil, nil, nil
                ns.Together:Changed()
            end } }, Tg),
            -- the group's XP (with bag slots and ammunition)
            header(L.SEC_GROUPXP),
            check(L.OPT_TOG_XPWIN, L.OPT_TOG_XPWIN_TIP, together, "xpWindow", Tg),
            check(L.OPT_TOG_XPSEP, L.OPT_TOG_XPSEP_TIP, together, "xpSeparate", Tg, { indent = true }),
            check(L.OPT_TOG_XPLOCKED, nil, together, "xpLocked", Tg, { indent = true }),
            -- sharing quests
            header(L.TOG_SEC_SHARE),
            check(L.OPT_TOG_ACCEPT, L.OPT_TOG_ACCEPT_TIP, together, "autoAccept", Tg),
            check(L.OPT_TOG_AUTOSHARE, L.OPT_TOG_AUTOSHARE_TIP, together, "autoShare", Tg),
            check(L.OPT_TOG_ITEMS, L.OPT_TOG_ITEMS_TIP, together, "questItems", Tg),
            check(L.OPT_TOG_ABANDON, L.OPT_TOG_ABANDON_TIP, together, "abandonSend", Tg),
            choice(L.OPT_TOG_ABFOLLOW, L.OPT_TOG_ABFOLLOW_TIP, together, "abandonFollow",
                { { "ask", L.QA_FOLLOW_ASK }, { "auto", L.QA_FOLLOW_AUTO }, { "off", L.QA_FOLLOW_OFF } }, Tg),
            buttons(L.CMP_TITLE, nil, { { L.CMP_OPEN, function() ns.Compare:Open() end } }, Tg),
            -- the game's own quest windows
            check(L.OPT_TOG_MAPGLOW, L.OPT_TOG_MAPGLOW_TIP, together, "mapGlow", Tg),
            O.MapStylePicker({ "together", "togmap" }),
            check(L.OPT_TOG_LOGBUTTON, L.OPT_TOG_LOGBUTTON_TIP, together, "logButton", Tg),
            check(L.OPT_TOG_SHAREBTN, L.OPT_TOG_SHAREBTN_TIP, together, "shareButton", { "together", "toglog" }, { indent = true }),
            check(L.OPT_TOG_TRACKACTIVE, L.OPT_TOG_TRACKACTIVE_TIP, together, "trackActive", Tg),
            -- done and turned in
            header(L.TOG_SEC_TURNIN),
            { type = "togpreview", mode = "turnin" },
            check(L.OPT_TOG_SOUNDDONE, L.OPT_TOG_SOUNDDONE_TIP, together, "soundAllDone", Tg),
            check(L.OPT_TOG_TURNIN, L.OPT_TOG_TURNIN_TIP, together, "turnInWatch", Tg),
            check(L.OPT_TOG_SOUNDTURNIN, L.OPT_TOG_SOUNDTURNIN_TIP, together, "soundTurnIn", { "together", "togturnin" }, { indent = true }),
            -- done quests said in the group chat: a section of "Done & turned in", not a tab of its own
            section(L.TOG_SEC_CHAT),
            check(L.OPT_TOG_ANNMINE, L.OPT_TOG_ANNMINE_TIP, together, "announceMine", Tg),
            check(L.OPT_TOG_ANNGROUP, L.OPT_TOG_ANNGROUP_TIP, together, "announceGroup", Tg),
            check(L.OPT_TOG_ANNPICK, L.OPT_TOG_ANNPICK_TIP, together, "announcePick", Tg),
            check(L.OPT_TOG_ANNHIDE, L.OPT_TOG_ANNHIDE_TIP, together, "announceHide", Tg),
        }
    end },
    -- Notices ----------------------------------------------------------------------------------------------------
    { group = "NAV_NOTICES", icon = "Interface\\Icons\\Ability_Warrior_BattleShout", title = "SEC_WARNINGS", tabsByHeader = true,
        master = { warnings, "enabled", tip = "OPT_WARNINGS_TIP" }, build = function()
        local Wd = { "warnings" }
        local sounds = { { "none", L.NONE } }
        for _, k in ipairs(ns.Warnings.SOUND_ORDER) do sounds[#sounds + 1] = { k, L["SND_" .. k:upper()] } end
        local function sound(cat, need)
            return choice(L.OPT_WARN_SOUND_CAT, L.OPT_WARN_SOUND_TIP, warnings, "sound" .. cat, sounds, need,
                function() ns.Warnings.PlaySound(ns.db.warnings["sound" .. cat]) end, true)
        end
        return {
            -- before the first title: on every tab
            { type = "warnpreview" },
            header(L.WARN_GROUP_BUFFS),
            check(L.OPT_WARN_CLASS, nil, warnings, "classBuffs", Wd),
            sound("Class", { "warnings", "wclass" }),
            check(L.OPT_WARN_EXPIRING, nil, warnings, "expiring", Wd),
            sound("Expiring", { "warnings", "wexpiring" }),
            header(L.WARN_GROUP_CONS),
            check(L.OPT_WARN_FOOD, L.OPT_WARN_FOOD_TIP, warnings, "food", Wd),
            choice(L.OPT_WARN_WHERE, nil, warnings, "foodWhere", WHERE_FOOD(), { "warnings", "food" }, nil, true),
            sound("Food", { "warnings", "food" }),
            check(L.OPT_WARN_FLASK, L.OPT_WARN_FLASK_TIP, warnings, "flask", Wd),
            choice(L.OPT_WARN_WHERE, nil, warnings, "flaskWhere", WHERE_FLASK(), { "warnings", "flask" }, nil, true),
            sound("Flask", { "warnings", "flask" }),
            check(L.OPT_WARN_WEAPON, L.OPT_WARN_WEAPON_TIP, warnings, "weapon", Wd),
            sound("Weapon", { "warnings", "wweapon" }),
            icon(check(L.OPT_WARN_AMMO, L.OPT_WARN_AMMO_TIP, warnings, "ammo", { "warnings", "hunter" }), "Interface\\Icons\\INV_Ammo_Arrow_02"),
            slider(L.OPT_WARN_AMMO_MIN, L.OPT_WARN_AMMO_MIN_TIP, "ammoMin", 100, 800, 50, "", { "warnings", "ammo", "hunter" }, warnings, true),
            sound("Ammo", { "warnings", "ammo", "hunter" }),
            check(L.OPT_WARN_BAG, L.OPT_WARN_BAG_TIP, warnings, "bag", Wd),
            slider(L.OPT_WARN_BAG_AT, L.OPT_WARN_BAG_AT_TIP, "bagWarnAt", 5, 30, 1, " min", { "warnings", "wbag" }, warnings, true),
            check(L.OPT_WARN_BAG_RESTING, L.OPT_WARN_BAG_RESTING_TIP, warnings, "bagResting", { "warnings", "wbag" }, { indent = true }),
            sound("Bag", { "warnings", "wbag" }),
            check(L.OPT_WARN_GAMMO, L.OPT_WARN_GAMMO_TIP, warnings, "groupAmmo", Wd),
            { type = "note", label = L.OPT_WARN_GAMMO_NOTE, indent = true },
            slider(L.OPT_WARN_GAMMO_MIN, L.OPT_WARN_GAMMO_MIN_TIP, "groupAmmoMin", 100, 1500, 50, "", { "warnings", "wgammo" }, warnings, true),
            sound("GroupAmmo", { "warnings", "wgammo" }),
            header(L.SEC_BEHAVIOUR),
            -- the middle of the screen, a list below the panel element, or both (the element is switched on with it)
            choice(L.OPT_WARN_SHOWAT, L.OPT_WARN_SHOWAT_TIP, warnings, "showAt", { { "screen", L.WARN_SHOWAT_SCREEN },
                { "panel", L.WARN_SHOWAT_PANEL }, { "both", L.WARN_SHOWAT_BOTH } }, Wd, function(v)
                    if v ~= "screen" then ns.db.panel.items.warnings = true; if ns.Dock and ns.Dock.Relayout then ns.Dock:Relayout() end end
                    ns.Warnings.dismissed = false
                    ns.Warnings:Update()
                end),
            check(L.OPT_WARN_PANELAUTO, L.OPT_WARN_PANELAUTO_TIP, warnings, "panelAuto", { "warnings", "wpanel" }, { indent = true }),
            check(L.OPT_WARN_COMBAT, L.OPT_WARN_COMBAT_TIP, warnings, "combat", Wd),
            check(L.OPT_WARN_WINDOWS, L.OPT_WARN_WINDOWS_TIP, warnings, "hideWithWindows", Wd),
            check(L.OPT_WARN_RESTING, L.OPT_WARN_RESTING_TIP, warnings, "hideResting", Wd),
            choice(L.OPT_WARN_ANIM, L.OPT_WARN_ANIM_TIP, warnings, "anim", { { "pulse", L.ANIM_PULSE }, { "bounce", L.ANIM_BOUNCE },
                { "flash", L.ANIM_FLASH }, { "wave", L.ANIM_WAVE }, { "pop", L.ANIM_POP }, { "shake", L.ANIM_SHAKE }, { "none", L.NONE } },
                Wd, function() ns.Warnings:Preview() end),
            choice(L.OPT_WARN_TEXTANIM, L.OPT_WARN_TEXTANIM_TIP, warnings, "textAnim", { { "none", L.NONE }, { "wave", L.ANIM_TEXTWAVE },
                { "pulse", L.ANIM_PULSE }, { "glow", L.ANIM_GLOW }, { "slide", L.ANIM_SLIDE } }, Wd, function() ns.Warnings:Preview() end),
            choice(L.OPT_WARN_REPEAT, L.OPT_WARN_REPEAT_TIP, warnings, "animRepeat", { { "once", L.REPEAT_ONCE },
                { "30", L.REPEAT_HALFMIN }, { "always", L.REPEAT_ALWAYS } }, Wd, nil, true),
            header(L.SEC_LOOK),
            choice(L.OPT_WARN_SHAPE, nil, warnings, "iconShape", SHAPES(), Wd),
            slider(L.OPT_WARN_SCALE, nil, "scale", 0.5, 2, 0.05, "x", Wd, warnings),
            color(L.OPT_WARN_TEXTCOLOR, nil, warnings, "textColor", Wd),
            slider(L.OPT_WARN_FONTSIZE, nil, "fontSize", 10, 26, 1, "", Wd, warnings),
            choice(L.OPT_WARN_ALIGN, L.OPT_WARN_ALIGN_TIP, warnings, "align", { { "left", L.ALIGN_LEFT }, { "center", L.ALIGN_CENTER },
                { "right", L.ALIGN_RIGHT } }, Wd),
            slider(L.OPT_WARN_GAP, nil, "rowGap", 0, 24, 1, " px", Wd, warnings),
            choice(L.OPT_BTN_OUTLINE, nil, warnings, "outline", { { "none", L.NONE }, { "shadow", L.OUTLINE_SHADOW },
                { "OUTLINE", L.OUTLINE_NORMAL }, { "THICKOUTLINE", L.OUTLINE_THICK } }, Wd),
            choice(L.OPT_WARN_BG, L.OPT_WARN_BG_TIP, warnings, "background", { { "none", L.NONE }, { "shadow", L.WARN_BG_SHADOW } }, Wd),
            slider(L.OPT_WARN_BG_ALPHA, nil, "backgroundAlpha", 0.2, 1, 0.05, "", { "warnings", "wbgshadow" }, warnings, true),
            buttons(L.OPT_WARN_MOVE, L.OPT_WARN_MOVE_TIP, {
                { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_PREVIEW_BTN, function() ns.Warnings:Preview() end },
                { L.OPT_WARN_RESET_BTN, function() ns.Warnings:ResetPosition() end },
            }, Wd),
        }
    end },
    -- enemy radar
    { group = "NAV_NOTICES", icon = "Interface\\Icons\\Ability_Hunter_EagleEye", title = "SEC_RADAR", tabsByHeader = true,
        master = { radar, "enabled", tip = "OPT_RADAR_TIP" },
        -- trying it out: made-up enemies of every kind, from the header (always in view)
        action = function() return { L.OPT_PROC_TEST_BTN, function() ns.Radar:Test("mixed") end, L.OPT_RADAR_TEST_TIP } end,
        build = function()
        local Rd = { "radar" }
        local sounds = { { "none", L.NONE } }
        for _, k in ipairs(ns.Warnings.SOUND_ORDER) do sounds[#sounds + 1] = { k, L["SND_" .. k:upper()] } end
        return {
            -- the preview on every tab; how it works only on the first
            { type = "radarpreview" },
            header(L.SEC_RADAR_DETECT),
            { type = "text", label = L.RADAR_TEXT },
            slider(L.OPT_RADAR_TIMEOUT, L.OPT_RADAR_TIMEOUT_TIP, "timeout", 15, 300, 15, " s", Rd, radar),
            check(L.OPT_RADAR_RESTING, nil, radar, "quietResting", Rd),
            choice(L.OPT_RADAR_BG, L.OPT_RADAR_BG_TIP, radar, "bgMode", { { "off", L.RADAR_BG_OFF },
                { "stealth", L.RADAR_BG_STEALTH }, { "all", L.RADAR_BG_ALL } }, Rd),
            header(L.SEC_RADAR_ALERTS),
            choice(L.OPT_RADAR_SOUND, nil, radar, "sound", sounds, Rd, function() ns.Warnings.PlaySound(ns.db.radar.sound) end),
            choice(L.OPT_RADAR_STEALTH_SOUND, nil, radar, "stealthSound", sounds, Rd, function() ns.Warnings.PlaySound(ns.db.radar.stealthSound) end),
            check(L.OPT_RADAR_STEALTH_WARN, L.OPT_RADAR_STEALTH_WARN_TIP, radar, "stealthWarning", Rd),
            check(L.OPT_RADAR_TARGETME, L.OPT_RADAR_TARGETME_TIP, radar, "targetMe", Rd),
            choice(L.OPT_RADAR_TARGET_SOUND, nil, radar, "targetSound", sounds, { "radar", "radartm" },
                function() ns.Warnings.PlaySound(ns.db.radar.targetSound) end, true),
            check(L.OPT_RADAR_TARGET_WARN, nil, radar, "targetWarning", { "radar", "radartm" }, { indent = true }),
            buttons(L.OPT_RADAR_KEY:format(ns.Radar.BindingText("stealth")), L.OPT_RADAR_KEY_TIP, {
                { L.KEY_SET, function() ns.Radar:CaptureBinding("stealth", function() O:Render(true) end) end },
                { L.KEY_CLEAR, function() ns.Radar:ClearBinding("stealth"); O:Render(true) end } }, Rd),
            buttons(L.OPT_RADAR_KEY_TM:format(ns.Radar.BindingText("target")), L.OPT_RADAR_KEY_TIP, {
                { L.KEY_SET, function() ns.Radar:CaptureBinding("target", function() O:Render(true) end) end },
                { L.KEY_CLEAR, function() ns.Radar:ClearBinding("target"); O:Render(true) end } }, { "radar", "radartm" }),
            buttons(L.OPT_WARN_MOVE, nil, { { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_RESET_BTN, function() ns.db.radar.stealthPos, ns.db.radar.targetPos = nil, nil; ns.Radar:PlaceStealth() end } }, Rd),
            -- one kind of alert at a time (the header's button shows them all)
            buttons(L.OPT_RADAR_TEST, L.OPT_RADAR_TEST_TIP, {
                { L.TEST_SEEN, function() ns.Radar:Test("seen") end },
                { L.TEST_STEALTH, function() ns.Radar:Test("stealth") end },
                { L.TEST_TARGET, function() ns.Radar:Test("target") end } }, Rd),
            header(L.SEC_RADAR_SHARE),
            check(L.OPT_RADAR_LISTEN, L.OPT_RADAR_LISTEN_TIP, radar, "shareListen", Rd),
            check(L.OPT_RADAR_SEND, L.OPT_RADAR_SEND_TIP, radar, "shareSend", Rd),
            check(L.OPT_RADAR_SENDSPY, L.OPT_RADAR_SENDSPY_TIP, radar, "shareSpy", Rd, { indent = true }),
            header(L.SEC_RADAR_LIST),
            check(L.OPT_RADAR_AUTOLIST, L.OPT_RADAR_AUTOLIST_TIP, radar, "autoList", Rd),
            slider(L.OPT_RADAR_ROWS, nil, "listRows", 3, 20, 1, "", Rd, radar),
            check(L.OPT_RADAR_HIDEEMPTY, nil, radar, "hideEmpty", Rd),
            check(L.OPT_RADAR_LISTFREE, L.OPT_RADAR_LISTFREE_TIP, radar, "listFree", Rd),
            buttons(L.OPT_POS_RESET, nil, { { L.OPT_WARN_RESET_BTN, function()
                ns.db.radar.listPos = nil
                ns.Radar:UpdateList()
            end } }, Rd),
        }
    end },
    { group = "NAV_NOTICES", icon = "Interface\\Icons\\INV_Misc_Coin_02", title = "SEC_LOOTTEXT",
        master = { gameplay, "lootText", tip = "OPT_GP_LOOTTEXT", needs = { "gameplay" } }, build = function()
        local T = { "gameplay", "lootText" }
        return {
            { type = "lootpreview" },
            header(L.SEC_LOOK),
            choice(L.OPT_WARN_SHAPE, nil, gameplay, "lootShape", SHAPES(), T),
            slider(L.OPT_WARN_SCALE, nil, "lootScale", 0.5, 2, 0.05, "x", T, gameplay),
            buttons(L.OPT_WARN_MOVE, L.OPT_LOOT_MOVE_TIP, {
                { L.OPT_WARN_MOVE_BTN, ns.Mover.OpenEdit },
                { L.OPT_WARN_RESET_BTN, function() ns.Gameplay:ResetLootPosition() end },
            }, T),
        }
    end },
    -- More addons from us: last in the list, its own page
    { group = "NAV_NOTICES", icon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon", title = "SEC_PROCS", tabsByHeader = true,
        action = function() return { L.OPT_PROC_TEST_BTN, function() ns.Procs:Test() end, L.OPT_PROC_TEST_TIP } end,
        master = { procs, "enabled", tip = "OPT_PROCS_TIP" }, build = function() return O.ProcSpecs() end },
}
-- wealth: every character's gold and a chart of it over time
table.insert(PAGES, { group = "NAV_GENERAL", icon = "Interface\\Icons\\INV_Misc_Coin_02", title = "SEC_WEALTH", build = function()
    return {
        { type = "text", label = L.WEALTH_TEXT },
        { type = "custom", key = "wealth", make = ns.Wealth.MakeView, fill = ns.Wealth.FillView },
    }
end })

-- a key of the loot rolls: set or cleared here, saved with the character's key bindings
local function rollKey(label, which, needs)
    local B = ns.RollBook
    return buttons(L.ROLL_KEY_FMT:format(label, B.BindingText(which)), L.OPT_EM_KEY_TIP, {
        { L.KEY_SET, function() B:CaptureBinding(which, function() O:Render(true) end) end },
        { L.KEY_CLEAR, function() B:ClearBinding(which); O:Render(true) end } }, needs)
end

-- loot rolls: our window and list for every Need / Greed roll, the book of the run, the extras
table.insert(PAGES, { group = "NAV_LOOT", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", title = "SEC_ROLLS", tabsByHeader = true,
    master = { rolls, "enabled", tip = "OPT_ROLLS_TIP" },
    action = function() return { L.OPT_PROC_TEST_BTN, function() ns.Rolls:Test(5, 1) end, L.OPT_ROLLS_TEST_TIP } end,
    build = function()
    local Ro = { "rolls" }
    local function apply() ns.RollFrames:Apply() end
    return {
        { type = "rollpreview" },
        header(L.SEC_ROLLS_WINDOW),
        choice(L.OPT_ROLLS_PICKED, L.OPT_ROLLS_PICKED_TIP, rolls, "picked", { { "keep", L.ROLLS_PICKED_KEEP },
            { "shrink", L.ROLLS_PICKED_SHRINK }, { "hide", L.ROLLS_PICKED_HIDE } }, Ro, apply),
        slider(L.OPT_ROLLS_LINGER, L.OPT_ROLLS_LINGER_TIP, "linger", 1, 60, 1, " s", Ro, rolls),
        choice(L.OPT_ROLLS_LOOK, nil, rolls, "look", { { "modern", L.ROLLS_LOOK_MODERN }, { "classic", L.ROLLS_LOOK_CLASSIC } }, Ro, apply),
        slider(L.OPT_ROLLS_SCALE, nil, "scale", 0.6, 1.6, 0.1, "", Ro, rolls),
        choice(L.OPT_ROLLS_SPOT, L.OPT_ROLLS_SPOT_TIP, rolls, "spot", { { "loot", L.ROLLS_SPOT_LOOT }, { "free", L.ROLLS_SPOT_FREE } }, Ro, apply),
        check(L.OPT_ROLLS_COMBAT, L.OPT_ROLLS_COMBAT_TIP, rolls, "combatWait", Ro),
        check(L.OPT_ROLLS_RIGHTMIN, L.OPT_ROLLS_RIGHTMIN_TIP, rolls, "rightMin", Ro),
        header(L.SEC_ROLLS_LIST),
        choice(L.OPT_ROLLS_DETAILS, nil, rolls, "details", { { "hover", L.ROLLS_DETAILS_HOVER }, { "click", L.ROLLS_DETAILS_CLICK },
            { "always", L.ROLLS_DETAILS_ALWAYS } }, Ro, apply),
        choice(L.OPT_ROLLS_OPENS, nil, rolls, "opens", { { "below", L.ROLLS_OPENS_BELOW }, { "above", L.ROLLS_OPENS_ABOVE },
            { "left", L.ROLLS_OPENS_LEFT }, { "right", L.ROLLS_OPENS_RIGHT } }, Ro, apply),
        slider(L.OPT_ROLLS_LISTSCALE, nil, "listScale", 0.6, 1.6, 0.1, "", Ro, rolls),
        check(L.OPT_ROLLS_SPEC, L.OPT_ROLLS_SPEC_TIP, rolls, "spec", Ro),
        check(L.OPT_ROLLS_WINS, L.OPT_ROLLS_WINS_TIP, rolls, "wins", Ro),
        check(L.OPT_ROLLS_UPGRADES, L.OPT_ROLLS_UPGRADES_TIP, rolls, "upgrades", Ro),
        header(L.SEC_ROLLS_EXTRAS),
        check(L.OPT_ROLLS_AH, L.OPT_ROLLS_AH_TIP, rolls, "ah", Ro),
        check(L.OPT_ROLLS_BOE, nil, rolls, "boe", Ro),
        check(L.OPT_ROLLS_FUN, L.OPT_ROLLS_FUN_TIP, rolls, "fun", Ro),
        check(L.OPT_ROLLS_SPAM, L.OPT_ROLLS_SPAM_TIP, rolls, "hideSpam", Ro),
        check(L.OPT_ROLLS_SHARE, L.OPT_ROLLS_SHARE_TIP, rolls, "share", Ro),
        header(L.SEC_ROLLS_MORE),
        buttons(L.OPT_ROLLS_TRY, L.OPT_ROLLS_TRY_TIP, {
            { L.ROLLS_TRY_FIVE, function() ns.Rolls:Test(5, 1) end },
            { L.ROLLS_TRY_FORTY, function() ns.Rolls:Test(40, 1) end },
            { L.ROLLS_TRY_MANY, function() ns.Rolls:Test(5, 4) end },
        }, Ro),
        buttons(L.OPT_ROLLS_MORE, nil, {
            { L.ROLL_KEY_LAST, function() ns.RollFrames:ShowLast() end },
            { L.ROLL_BOOK, function() ns.RollBook:Toggle() end },
        }, Ro),
        rollKey(L.ROLL_KEY_LAST, "LAST", Ro), rollKey(L.ROLL_KEY_LISTS, "LISTS", Ro),
        rollKey(L.ROLL_KEY_BOOK, "BOOK", Ro), rollKey(L.ROLL_KEY_OPTIONS, "OPTIONS", Ro),
    }
end })

-- fishing: one key casts and reels in; louder, without NPC names and looted at once while you fish
table.insert(PAGES, { group = "NAV_AUTOMATION", icon = "Interface\\Icons\\Trade_Fishing", title = "SEC_FISHING",
    master = { fishing, "enabled", tip = "OPT_FISH_TIP" }, build = function()
    local Fi = { "fishing" }
    local Fs = ns.Fishing
    local function apply() Fs:Apply() end
    return {
        { type = "text", label = L.FISH_TEXT },
        header(L.SEC_FISH_KEY),
        buttons(L.ROLL_KEY_FMT:format(L.FISH_KEY, Fs.BindingText()), L.OPT_FISH_KEY_TIP, {
            { L.KEY_SET, function() Fs:CaptureBinding(function() O:Render(true) end) end },
            { L.KEY_CLEAR, function() Fs:ClearBinding(); O:Render(true) end } }, Fi),
        header(L.SEC_FISH_WHILE),
        check(L.OPT_FISH_LOUD, L.OPT_FISH_LOUD_TIP, fishing, "loud", Fi),
        slider(L.OPT_FISH_VOLUME, nil, "volume", 20, 100, 5, " %", { "fishing", "fishloud" }, fishing, true),
        check(L.OPT_FISH_NAMES, L.OPT_FISH_NAMES_TIP, fishing, "hideNames", Fi),
        check(L.OPT_FISH_LOOT, L.OPT_FISH_LOOT_TIP, fishing, "loot", Fi),
    }
end })

-- looting (fast loot, the sparkle): part of "Quests and gameplay" (its switch), shown under Loot
table.insert(PAGES, { group = "NAV_LOOT", icon = "Interface\\Icons\\INV_Misc_Bag_08", title = "SEC_PLUNDER", build = function()
    local G = { "gameplay" }
    return {
        check(L.OPT_GP_FASTLOOT, L.OPT_GP_FASTLOOT_TIP, gameplay, "fastLoot", G),
        bind({ type = "check", label = L.OPT_GP_SPARKLE, tip = L.OPT_GP_SPARKLE_TIP, needs = G, restart = true }, gameplay, "lootSparkle",
            function() ns.Gameplay:SparkleChanged() end),
    }
end })

-- The main sections and their pages, in order (a page not named here keeps its section and goes last in it)
O.LAYOUT = {
    { "NAV_START", "SEC_START" },
    { "NAV_GENERAL", "SEC_GENERAL", "SEC_CHARS", "SEC_WEALTH", "SEC_ERRORS" },
    { "NAV_INTERFACE", "SEC_PANEL", "SEC_ELEMENTS", "SEC_BARS", "WZ_MINIMAP", "SEC_TOOLTIP" },
    { "NAV_COMBAT", "SEC_BUTTONS", "SEC_CASTBAR", "SEC_NAMEPLATES", "SEC_DRUIDMANA", "SEC_PROCS" },
    { "NAV_LOOT", "SEC_ROLLS", "SEC_LOOTOPT", "SEC_LOOTTEXT", "SEC_PLUNDER" },
    { "NAV_AUTOMATION", "SEC_ACTIONBAR", "SEC_GAMEPLAY", "SEC_FISHING" },
    { "NAV_GROUP", "SEC_TOGETHER", "SEC_EMOTES" },
    { "NAV_NOTICES", "SEC_WARNINGS", "SEC_RADAR" },
}
function O.ApplyLayout(pages)
    local rank, groupOf = {}, {}
    for gi, g in ipairs(O.LAYOUT) do
        for pi = 2, #g do rank[g[pi]] = gi * 100 + pi; groupOf[g[pi]] = g[1] end
        rank[g[1]] = gi * 100 + 99
    end
    for i, p in ipairs(pages) do
        p.group = groupOf[p.title] or p.group
        p.order = rank[p.title] or rank[p.group] or (10000 + i)
        p.seq = i
    end
    table.sort(pages, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.seq < b.seq end)
end
O.ApplyLayout(PAGES)
O.PAGES = PAGES

local isOff
function isOff(p)
    -- a page of tabs is off when every tab is
    if p.tabs then
        for _, t in ipairs(p.tabs) do if not isOff(t) then return false end end
        return true
    end
    if p.master then
        local missing = p.master.needs and ns.UI.Missing(p.master.needs)
        return missing ~= nil or not p.master[1]()[p.master[2]]
    end
    return p.off and p.off() or false
end

-- the icon of a main section in the icon bar (else its first page's icon)
O.GROUP_ICON = {
    NAV_GENERAL = "Interface\\Icons\\INV_Misc_Gear_01",
    NAV_INTERFACE = "Interface\\Icons\\INV_Misc_Spyglass_02",
    NAV_COMBAT = "Interface\\Icons\\Ability_DualWield",
    NAV_DEV = "Interface\\Icons\\INV_Misc_Wrench_01",
    NAV_LOOT = "Interface\\Icons\\INV_Misc_Bag_08",
    NAV_NOTICES = "Interface\\Icons\\Ability_Warrior_BattleShout",
}

function O:Render(keepScroll)
    local f = self.frame
    -- texts that are set here, not at creation: the language may change while the window is open
    if f.closeButton then f.closeButton:SetText(L.CLOSE_BTN) end
    if f.wizardButton then f.wizardButton:SetText(L.OPT_MOVE) end
    if f.SetSearchHint then f:SetSearchHint(L.SEARCH_HINT) end
    local page = PAGES[self.index]
    local fresh = O.FreshSettings()
    self.fresh = fresh
    -- the main sections in the icon bar (in the order of their first page), the list only the chosen one's pages
    local groups, gindex, gfresh = {}, {}, {}
    for _, p in ipairs(PAGES) do
        if not gindex[p.group] then
            groups[#groups + 1] = p.group
            gindex[p.group] = #groups
        end
        if O.PageIsNew(p, fresh) then gfresh[p.group] = true end
    end
    local current = page.group
    O.lastOf = O.lastOf or {}
    O.lastOf[current] = self.index
    local rail = {}
    for n, g in ipairs(groups) do
        local first
        for _, p in ipairs(PAGES) do if p.group == g then first = first or p end end
        rail[n] = { icon = O.GROUP_ICON[g] or first.icon, title = L[g], fresh = gfresh[g], bottom = g == "NAV_DEV" }
    end
    f:SetRail(rail, gindex[current], function(n)
        local g = groups[n]
        if f.search and f.search:GetText() ~= "" then O.query = ""; f.search:SetText(""); f.search:ClearFocus() end
        local target = O.lastOf[g]
        if not target then for i, p in ipairs(PAGES) do if p.group == g then target = i break end end end
        O:Show(target)
    end)
    -- a section with a single page has no list: its page takes the width
    local count = 0
    for _, p in ipairs(PAGES) do if p.group == current then count = count + 1 end end
    f:ShowNav(count > 1)
    local nav, map = {}, {}
    nav[1] = { header = L[current] }
    for i, p in ipairs(PAGES) do
        if p.group == current then
            nav[#nav + 1] = { icon = p.icon, title = L[p.title], off = isOff(p), fresh = O.PageIsNew(p, fresh) }
            map[#nav] = i
            if i == self.index then self.navActive = #nav end
        end
    end
    local searching = self.query and self.query ~= ""
    f:SetNav(nav, not searching and self.navActive or nil, function(n)
        if not map[n] then return end
        -- picking a page leaves the search
        if f.search and f.search:GetText() ~= "" then O.query = ""; f.search:SetText(""); f.search:ClearFocus() end
        O:Show(map[n])
    end)
    if searching then return self:RenderSearch(keepScroll) end
    -- a page of tabs: the chosen tab (kept per page) brings its switch and settings
    local tabs
    if page.tabs then
        self.tabOf = self.tabOf or {}
        local t = math.min(self.tabOf[self.index] or 1, #page.tabs)
        local labels = {}
        local fresh = self.fresh or O.FreshSettings()
        for n, tab in ipairs(page.tabs) do labels[n] = { title = L[tab.title], off = isOff(tab), fresh = O.PageIsNew(tab, fresh) } end
        tabs = { items = labels, active = t, onClick = function(n)
            O.tabOf[O.index] = n
            O:Render()
            f:FadeContent()
        end }
        local group = page.group
        page = page.tabs[t]
        page = setmetatable({ group = group, icon = page.icon or PAGES[self.index].icon, title = PAGES[self.index].title }, { __index = page })
    end
    local toggle
    if page.master then
        local m = page.master
        local missing = m.needs and ns.UI.Missing(m.needs)
        toggle = { get = function() return m[1]()[m[2]] end,
            set = function(v) m[1]()[m[2]] = v; if m.reload then O.pendingReload = true end end,
            tip = (m.tip and L[m.tip] or "") .. (m.reload and ("\n|cffa0a0a0" .. L.NEEDS_RELOAD .. "|r") or "")
                .. (missing and ("\n|cffff8a6a" .. missing .. "|r") or ""),
            onChange = function() O:Render(true) end }
    end
    -- a page with a head of its own (the start page: your class in place of its title)
    local head = page.head and page.head()
    if head then
        f:SetHead(head.icon, head.title, head.sub, nil, toggle, tabs, page.action and page.action())
        if head.coords then f.body.icon.icon:SetTexCoord(unpack(head.coords)) end
    else
        f:SetHead(page.icon, L[page.title], L[page.group], nil, toggle, tabs, page.action and page.action())
    end
    local scroll = keepScroll and f.scroll.GetVerticalScroll and f.scroll:GetVerticalScroll()
    local specs = O.Compact(page.build())
    O.MarkPage(page, specs, self.fresh or O.FreshSettings())
    -- a long page split into tabs at its section headers (text before the first header shows on every tab)
    O.shownTab = nil
    if page.tabsByHeader then
        local lead, parts = {}, {}
        for _, s in ipairs(specs) do
            if s.type == "header" and not s.inTab then parts[#parts + 1] = { title = s.label, items = { s } }
            elseif #parts == 0 then lead[#lead + 1] = s
            else table.insert(parts[#parts].items, s) end
        end
        if #parts > 1 then
            self.tabOf = self.tabOf or {}
            local t = math.min(self.tabOf[self.index] or 1, #parts)
            local labels = {}
            for n, part in ipairs(parts) do
                -- a tab holding a new setting carries the mark too (on a page new as a whole none is marked)
                local fresh = false
                for _, s in ipairs(part.items) do if s.isNew then fresh = true end end
                labels[n] = { title = part.title, fresh = fresh }
            end
            f:SetTabs({ items = labels, active = t, onClick = function(n)
                O.tabOf[O.index] = n
                O:Render()
                f:FadeContent()
            end })
            specs = lead
            for _, s in ipairs(parts[t].items) do specs[#specs + 1] = s end
            O.shownTab = parts[t].title
        end
    end
    -- the previews go to the preview window beside the options
    local list, previews = {}, {}
    for _, s in ipairs(specs) do
        if ns.UI.IsPreview(s) then previews[#previews + 1] = s else list[#list + 1] = s end
    end
    f:Render(O.Track(list), function() O:Render(true) end)
    ns.UI.ShowPreviews(f, previews)
    if f.scroll.SetVerticalScroll then f.scroll:SetVerticalScroll(scroll or 0) end
end

-- Search: every setting whose name or description contains the words, from all pages, under the page's title.
-- A page whose title matches brings its on/off switch and all its settings.
local function matches(text, words)
    if not text then return false end
    text = text:lower()
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

function O:RenderSearch(keepScroll)
    local f = self.frame
    ns.UI.ShowPreviews(f, nil)
    local words = {}
    for w in self.query:lower():gmatch("%S+") do words[#words + 1] = w end
    local list, count = {}, 0
    -- tabs count as pages of their own, titled with page and tab
    local all = {}
    for _, p in ipairs(PAGES) do
        if p.tabs then
            for _, t in ipairs(p.tabs) do
                all[#all + 1] = setmetatable({ searchTitle = L[p.title] .. " – " .. L[t.title] }, { __index = t })
            end
        else
            all[#all + 1] = p
        end
    end
    for _, p in ipairs(all) do
        local title = p.searchTitle or L[p.title]
        local whole = matches(title, words)
        local found = {}
        if whole and p.master then
            local m = p.master
            local s = { type = "check", label = L.OPT_ENABLED, tip = m.tip and L[m.tip], needs = m.needs, reload = m.reload,
                get = function() return m[1]()[m[2]] end, set = function(v) m[1]()[m[2]] = v end }
            O.Track({ s })
            found[#found + 1] = s
        end
        local specs = O.Compact(p.build())
        O.MarkPage(p, specs, self.fresh or O.FreshSettings())
        for _, s in ipairs(specs) do
            if s.type ~= "header" and s.type ~= "text" and (whole or matches(s.label, words) or matches(s.tip, words)) then
                found[#found + 1] = s
            end
        end
        if #found > 0 then
            list[#list + 1] = { type = "header", label = title }
            for _, s in ipairs(found) do
                -- a sub-setting found alone loses its indent
                if not whole and s.indent then
                    local c = {}
                    for k, v in pairs(s) do c[k] = v end
                    c.indent = nil
                    s = c
                end
                list[#list + 1] = s
                count = count + 1
            end
        end
    end
    if count == 0 then list[1] = { type = "text", label = L.SEARCH_NONE } end
    f:SetHead("Interface\\Icons\\INV_Misc_Spyglass_02", L.SEARCH_TITLE, L.SEARCH_RESULTS:format(count))
    local scroll = keepScroll and f.scroll.GetVerticalScroll and f.scroll:GetVerticalScroll()
    f:Render(O.Track(list), function() O:Render(true) end)
    if f.scroll.SetVerticalScroll then f.scroll:SetVerticalScroll(scroll or 0) end
end

-- Settings that only take effect after reloading the interface (reload = true) note it when changed; closing the
-- window then asks whether to reload now. A game restart (the loot sparkle) is said there too.
function O.Track(specs)
    for _, s in ipairs(specs) do
        if s.reload and s.set and not s.tracked then
            local set = s.set
            s.set = function(v) set(v); O.pendingReload = true end
            s.tracked = true
        end
    end
    return specs
end

function O:AskReload()
    if ns.Mover and ns.Mover.active then return end   -- hidden for the move mode: asked on the real close
    local reload, restart = self.pendingReload, self.pendingRestart
    if not (reload or restart) or not StaticPopupDialogs then return end
    self.pendingReload, self.pendingRestart = nil, nil
    local text = reload and L.ASK_RELOAD or L.NOTE_RESTART
    if reload and restart then text = text .. "\n\n" .. L.NOTE_RESTART end
    StaticPopupDialogs.FQP_RELOAD = {
        text = ns.title .. "\n\n" .. text,
        button1 = reload and L.RELOAD_NOW or (OKAY or "OK"),
        button2 = reload and L.RELOAD_LATER or nil,
        OnAccept = function() if reload then ReloadUI() end end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("FQP_RELOAD")
end

function O:Show(i)
    self.index = i or self.index or 1
    self:Render()
    self.frame:FadeContent()
end

-- the development copy: its tools as a main section of their own, at the bottom of the icon bar
function O.AddDevPages()
    if O.devAdded or not (ns.DevTools and ns.DevTools.Available()) then return end
    O.devAdded = true
    for _, p in ipairs(ns.DevTools.PAGES) do
        O.PAGES[#O.PAGES + 1] = { group = "NAV_DEV", icon = p.icon, title = p.title, build = p.build, dev = true }
    end
end

function O:Open(i)
    O.AddDevPages()
    if not self.frame then
        local f = ns.UI.Window("ForeverQoLPanelOptions", { width = 880, height = 600, rail = 78, minWidth = 720 })
        local close = ns.UI.Button(f, 120, 24, nil, true)
        f.closeButton = close
        close:SetPoint("BOTTOMRIGHT", -14, 14)
        close:SetScript("OnClick", function() f:Hide() end)
        local wizard = ns.UI.Button(f, 180, 24)
        f.wizardButton = wizard
        -- the version, beside it the website (a click shows the link to copy: the game opens no web pages)
        f.version = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        f.version:SetText(ns.fullTitle .. " " .. ns.VERSION .. (ns.name == "ForeverQoLPanel_Dev" and "  (dev)" or "") .. "  -  ")
        local site = CreateFrame("Button", nil, f)
        f.site = site
        site.text = site:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        site.text:SetPoint("LEFT")
        site.text:SetText(ns.WEBSITE)
        site.text:SetTextColor(0.85, 0.7, 0.3)
        site:SetSize((site.text:GetStringWidth() or 100) + 2, 16)
        site:SetScript("OnEnter", function(s)
            s.text:SetTextColor(1, 0.85, 0.4)
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:SetText(ns.L.WEBSITE_TIP, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        site:SetScript("OnLeave", function(s) s.text:SetTextColor(0.85, 0.7, 0.3); GameTooltip:Hide() end)
        site:SetScript("OnClick", function() ns.UI.CopyLink(ns.L.WEBSITE_TITLE, "https://" .. ns.WEBSITE) end)
        -- both together centred at the bottom
        local vw, sw = f.version:GetStringWidth() or 200, site:GetWidth()
        f.version:SetPoint("BOTTOMLEFT", f, "BOTTOM", -(vw + sw) / 2, 18)
        site:SetPoint("LEFT", f.version, "RIGHT", 0, 0)
        -- bottom left: the move mode (the setup wizard is on the General page)
        wizard:SetPoint("BOTTOMLEFT", 14, 14)
        wizard:SetScript("OnClick", ns.Mover.OpenEdit)
        wizard.opensEditMode = true
        ns.Mover:CoverButton(wizard)
        f.onLayout = function() O:Render(true) end
        f:HookScript("OnHide", function() O:AskReload() end)
        f:EnableSearch(function(text)
            if text == (O.query or "") then return end
            O.query = text
            O:Render()
        end)
        self.frame = f
    end
    -- Blizzard's settings stay open (ours stands above them): closing them from addon code would taint the game's
    -- window manager, and the map opened through it later gets blocked
    if ns.Wizard and ns.Wizard.frame then ns.Wizard.frame:Hide() end
    self:Show(i)
    self.frame:Show()
end

function O:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end

-- Blizzard's settings: a page that points to the own window
local function registerStub()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local f = CreateFrame("Frame")
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(128, 128)
    f.logo:SetPoint("TOP", 0, -40)
    f.logo:SetTexture(ns.Tex("logo"))
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOP", f.logo, "BOTTOM", 0, -16)
    f.text:SetWidth(420)
    f:SetScript("OnShow", function(self)
        self.text:SetText(L.OPT_WINDOW_TEXT)
        self.button:SetText(L.OPT_OPEN_BTN)
    end)
    f.button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.button:SetSize(220, 28)
    f.button:SetPoint("TOP", f.text, "BOTTOM", 0, -16)
    f.button:SetScript("OnClick", function() O:Open() end)
    local category = Settings.RegisterCanvasLayoutCategory(f, ns.title)
    Settings.RegisterAddOnCategory(category)
    O.category = category
end

ns.OnLogin(function()
    ns.Debug.Call("Options:Stub", registerStub)
end)
