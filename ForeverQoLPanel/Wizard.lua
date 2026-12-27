local _, ns = ...

-- Setup wizard: on the first login (and with /fqp setup) a short tour with a few recommended settings per topic and
-- a preset to start from (SETUP); after an update the pages of what is new (PAGES, newest first, at most NEWS_MAX).
-- Changes apply at once; everything else is in the options.
local Wz = {}
ns.Wizard = Wz

local L = setmetatable({}, { __index = function(_, k) return ns.L[k] end })

local function panel() return ns.db.panel end
local function ab() return ns.db.actionbar end
local function gp() return ns.db.gameplay end
local function wn() return ns.db.warnings end
local function items() return ns.db.panel.items end
local function tt() return ns.db.tooltip end
local function np() return ns.db.nameplates end
local function mm() return ns.db.minimap end
local function lo() return ns.db.lootopt end
local function btn() return ns.db.buttons end
local function cb() return ns.db.castbar end
local function popt() return ns.db.panel.opt end
local function rd() return ns.db.radar end
local RSOUNDS = { { "none", "NONE" }, { "fsEnemy", "SND_FSENEMY" }, { "fsAlarm", "SND_FSALARM" }, { "fsTarget", "SND_FSTARGET" }, { "ping", "SND_PING" }, { "raid", "SND_RAID" }, { "boss", "SND_BOSS" }, { "ready", "SND_READY" },
    { "alarm", "SND_ALARM" }, { "whisper", "SND_WHISPER" }, { "bgReady", "SND_BGREADY" } }
local RINGW = { { "thin", "RING_THIN" }, { "medium", "RING_MEDIUM" }, { "wide", "RING_WIDE" } }
-- a few of the warning sounds for the news page (all of them are in the options)
local SOUNDS = { { "none", "NONE" }, { "raid", "SND_RAID" }, { "boss", "SND_BOSS" }, { "ready", "SND_READY" },
    { "bgReady", "SND_BGREADY" }, { "alarm", "SND_ALARM" } }

-- page: id, since (version that brought it), title, text, controls
-- control: { "check", label, tbl, key } or { "choice", label, tbl, key, { { value, label }, ... } }
local PAGES = {
    { id = "panel", icon = "Interface\\Icons\\INV_Misc_Note_06", since = "0.1.0", title = "WZ_PANEL", text = "WZ_PANEL_TEXT", controls = {
        { "check", "OPT_PANEL", panel, "enabled", reload = true },
        { "choice", "OPT_SKIN", panel, "skin", { { "classic", "SKIN_CLASSIC" }, { "modern", "SKIN_MODERN" } } },
        { "choice", "OPT_POSITION", panel, "position", { { "top", "POS_TOP" }, { "bottom", "POS_BOTTOM" } } },
        { "choice", "OPT_BORDER", panel, "border", { { 1, "BORDER_THIN" }, { 2, "BORDER_NORMAL" }, { 3, "BORDER_THICK" } } },
    } },
    { id = "xpbar", icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight", since = "0.1.0", title = "WZ_XPBAR", text = "WZ_XPBAR_TEXT", controls = {
        { "check", "OPT_XPBAR", panel, "xpbar" },
        { "check", "OPT_DONE", panel, "questPreview" },
        { "choice", "OPT_STYLE", panel, "style", { { "edge", "STYLE_EDGE" }, { "rail", "STYLE_RAIL" } } },
    } },
    { id = "minimap", icon = "Interface\\Icons\\INV_Misc_Map_01", since = "0.1.0", title = "WZ_MINIMAP", text = "WZ_MINIMAP_TEXT", controls = {
        { "check", "OPT_COLLECT", panel, "collectButtons" },
        { "check", "OPT_FLOATING", mm, "floating" },
    } },
    { id = "actionbar", icon = "Interface\\Icons\\Spell_Arcane_StudentOfMagic", since = "0.2.0", title = "SEC_ACTIONBAR", text = "WZ_AB_TEXT", controls = {
        { "check", "OPT_AB", ab, "enabled" },
        { "check", "OPT_AB_PLACE", ab, "placeNew" },
        { "check", "OPT_AB_RANKS", ab, "replaceRanks" },
    } },
    { id = "quests", icon = "Interface\\Icons\\INV_Scroll_03", since = "0.2.0", title = "WZ_QUESTS", text = "WZ_QUESTS_TEXT", controls = {
        { "check", "OPT_GP_ACCEPT", gp, "questAccept" },
        { "check", "OPT_GP_TURNIN", gp, "questTurnIn" },
        { "check", "OPT_GP_GOSSIP", gp, "gossip" },
        { "check", "OPT_GP_REWARD", gp, "rewardValue" },
    } },
    { id = "merchant", icon = "Interface\\Icons\\INV_Misc_Coin_02", since = "0.2.0", title = "WZ_MERCHANT", text = "WZ_MERCHANT_TEXT", controls = {
        { "check", "OPT_GP_SELL", gp, "sellGrey" },
        { "check", "OPT_GP_REPAIR", gp, "repair" },
        { "check", "OPT_GP_FASTLOOT", gp, "fastLoot" },
        { "check", "OPT_GP_LOOTTEXT", gp, "lootText" },
    } },
    { id = "nameplates", icon = "Interface\\Icons\\Ability_Hunter_SniperShot", since = "0.2.0", title = "SEC_NP_QUEST", text = "WZ_NP_TEXT", controls = {
        { "check", "OPT_NP", np, "enabled" },
        { "check", "OPT_NP_PROGRESS", np, "progress" },
    } },
    { id = "warnings", icon = "Interface\\Icons\\Ability_Warrior_BattleShout", since = "0.2.0", title = "SEC_WARNINGS", text = "WZ_WARN_TEXT", controls = {
        { "check", "OPT_WARN_CLASS", wn, "classBuffs" },
        { "check", "OPT_WARN_FOOD", wn, "food" },
        { "choice", "OPT_WARN_WHERE", wn, "foodWhere", { { "instance", "WHERE_INSTANCE" }, { "world", "WHERE_WORLD" } } },
        { "check", "OPT_WARN_FLASK", wn, "flask" },
        { "check", "OPT_WARN_WEAPON", wn, "weapon" },
        { "check", "OPT_WARN_EXPIRING", wn, "expiring" },
        { "check", "OPT_WARN_COMBAT", wn, "combat" },
        { "choice", "OPT_WARN_ANIM", wn, "anim", { { "pulse", "ANIM_PULSE" }, { "bounce", "ANIM_BOUNCE" },
            { "flash", "ANIM_FLASH" }, { "wave", "ANIM_WAVE" }, { "none", "NONE" } } },
    } },
    { id = "tooltip", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", since = "0.2.0", title = "SEC_TOOLTIP", text = "WZ_TT_TEXT", controls = {
        { "check", "OPT_TT_SELL", tt, "sellValue" },
        { "check", "OPT_TT_COUNTS", tt, "counts" },
        { "check", "OPT_TT_GATHER", tt, "gather" },
    } },
    { id = "xptext", icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight", since = "1.1.0", title = "SEC_XPTEXT", text = "WZ_XPTEXT_TEXT", controls = {
        { "check", "OPT_XPTEXT", panel, "xpText" },
        { "check", "OPT_XPTEXT_VALUES", panel, "xpTextValues" },
        { "check", "OPT_XPTEXT_PERCENT", panel, "xpTextPercent" },
        { "check", "OPT_XPTEXT_TIME", panel, "xpTextTime" },
        { "check", "OPT_XPTEXT_RESTED", panel, "xpTextRested" },
        { "choice", "OPT_XPTEXT_POS", panel, "xpTextPos", { { "on", "XPTEXT_ON" }, { "below", "XPTEXT_BELOW" } } },
    } },
    { id = "mail", icon = "Interface\\Icons\\INV_Letter_15", since = "1.1.0", title = "ITEM_mail", text = "WZ_MAIL_TEXT", controls = {
        { "check", "ITEM_mail", items, "mail" },
    } },
    { id = "ammo", icon = "Interface\\Icons\\INV_Ammo_Arrow_02", since = "1.1.0", title = "WZ_AMMO_TITLE", text = "WZ_AMMO_TEXT", controls = {
        { "check", "ITEM_ammo", items, "ammo", class = "HUNTER" },
        { "check", "OPT_WARN_AMMO", wn, "ammo", class = "HUNTER" },
        { "slider", "OPT_WARN_AMMO_MIN", wn, "ammoMin", min = 100, max = 800, step = 50, class = "HUNTER" },
        { "check", "ITEM_shards", items, "shards", class = "WARLOCK" },
        { "check", "OPT_WARN_RESTING", wn, "hideResting" },
    } },
    { id = "repbar", icon = "Interface\\Icons\\INV_Misc_Note_02", since = "1.2.0", title = "SEC_REP", text = "WZ_REP_TEXT", controls = {
        { "check", "OPT_REPBAR", panel, "repBar" },
        { "choice", "OPT_REP_PLACE", panel, "repPlace", { { "attach", "REP_ATTACH" }, { "below", "REP_BELOW" }, { "free", "PLACE_FREE" }, { "minimap", "PLACE_MINIMAP" } } },
        { "choice", "OPT_XP_PLACE", panel, "xpPlace", { { "panel", "PLACE_PANEL" }, { "free", "PLACE_FREE" }, { "minimap", "PLACE_MINIMAP" } } },
        { "check", "OPT_GP_MAILALTS", gp, "mailAlts" },
    } },
    { id = "beasts", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming", since = "1.3.0", title = "WZ_BEASTS", text = "WZ_BEASTS_TEXT", controls = {
        { "check", "OPT_TT_BEASTS", tt, "beasts", class = "HUNTER" },
    } },
    { id = "lootopt", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", since = "1.4.0", title = "SEC_LOOTOPT", text = "WZ_LOOTOPT_TEXT", controls = {
        { "check", "SEC_LOOTOPT", lo, "enabled" },
        { "check", "OPT_LO_TOOLTIP", lo, "tooltip" },
        { "check", "OPT_LO_UPGRADE", lo, "upgrade" },
        { "check", "OPT_LO_FULL", lo, "bagsFull" },
    } },
    { id = "sparkle", icon = "Interface\\Icons\\INV_Enchant_ShardBrilliantSmall", since = "1.4.0", title = "OPT_GP_SPARKLE", text = "WZ_SPARKLE_TEXT", controls = {
        { "check", "OPT_GP_SPARKLE", gp, "lootSparkle" },
    } },
    { id = "buttons", icon = "Interface\\Icons\\Ability_Marksmanship", since = "1.5.0", title = "SEC_BUTTONS", text = "WZ_BUTTONS_TEXT", controls = {
        { "check", "OPT_BTN_RANGE", btn, "range" },
        { "check", "OPT_BTN_CD", btn, "cd" },
        { "slider", "OPT_XPTEXT_SIZE", btn, "cdSize", min = 8, max = 32, step = 1 },
    } },
    { id = "panellook", icon = "Interface\\Icons\\INV_Misc_Note_06", since = "1.5.0", title = "WZ_PANELLOOK", text = "WZ_PANELLOOK_TEXT", controls = {
        { "slider", "OPT_HEIGHT", panel, "height", min = 20, max = 40, step = 1 },
        { "slider", "OPT_FONTSIZE", panel, "fontSize", min = 9, max = 16, step = 1 },
        { "choice", "OPT_NOTICE", panel, "noticeEffect", { { "pulse", "NOTICE_PULSE" }, { "glow", "NOTICE_GLOW" },
            { "blink", "NOTICE_BLINK" }, { "icon", "NOTICE_ICON" }, { "none", "NONE" } } },
    } },
    { id = "castbar", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry", since = "1.6.0", title = "SEC_CASTBAR", text = "WZ_CASTBAR_TEXT", controls = {
        { "choice", "CB_TARGET", cb, "target", { { "default", "CB_DEFAULT" }, { "hide", "CB_HIDE" }, { "free", "PLACE_FREE" } } },
    } },
    { id = "warnsounds", icon = "Interface\\Icons\\INV_Misc_Bell_01", since = "1.6.0", title = "WZ_SOUNDS", text = "WZ_SOUNDS_TEXT", controls = {
        { "choice", "OPT_WARN_CLASS", wn, "soundClass", SOUNDS },
        { "choice", "OPT_WARN_FOOD", wn, "soundFood", SOUNDS },
        { "choice", "OPT_WARN_FLASK", wn, "soundFlask", SOUNDS },
        { "choice", "OPT_WARN_AMMO", wn, "soundAmmo", SOUNDS, class = "HUNTER" },
    } },
    -- 1.7.1: every new feature of 1.7.0 with all its settings (1.7.0 listed only a few)
    { id = "minimapring", icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight", since = "1.7.1", title = "WZ_RING", text = "WZ_RING_TEXT", controls = {
        { "choice", "WZ_XP_WHERE", panel, "xpPlace", { { "panel", "PLACE_PANEL" }, { "free", "PLACE_FREE" }, { "minimap", "PLACE_MINIMAP" } } },
        { "choice", "WZ_XP_RINGW", panel, "ringWidth", RINGW },
        { "slider", "WZ_XP_RINGG", panel, "ringGap", min = 0, max = 20, step = 1, suffix = " px" },
        { "choice", "WZ_REP_WHERE", panel, "repPlace", { { "attach", "REP_ATTACH" }, { "below", "REP_BELOW" }, { "free", "PLACE_FREE" }, { "minimap", "PLACE_MINIMAP" } } },
        { "choice", "WZ_REP_RINGW", panel, "repRingWidth", RINGW },
        { "slider", "WZ_REP_RINGG", panel, "repRingGap", min = 0, max = 20, step = 1, suffix = " px" },
    } },
    { id = "minimapshape", icon = "Interface\\Icons\\INV_Misc_Map_01", since = "1.7.1", title = "WZ_MINIMAP", text = "WZ_MMSHAPE_TEXT", controls = {
        { "choice", "OPT_MM_SHAPE", mm, "shape", { { "round", "MM_ROUND" }, { "square", "MM_SQUARE" } } },
        { "choice", "OPT_MM_LOOK", mm, "look", { { "classic", "SKIN_CLASSIC" }, { "modern", "SKIN_MODERN" } } },
    } },
    { id = "minimapelements", icon = "Interface\\Icons\\INV_Misc_Spyglass_02", since = "1.7.1", title = "SEC_MM_SHOW", text = "WZ_MMEL_TEXT", controls = {
        { "check", "OPT_MM_ZONE", mm, "zone" },
        { "check", "OPT_MM_CLOCK", popt, "minimapClock" },
        { "check", "OPT_MM_CALENDAR", mm, "calendar" },
        { "check", "OPT_MM_TRACKING", mm, "tracking" },
        { "check", "OPT_MM_ADDONS", mm, "addons" },
        { "check", "OPT_MM_COORDS", mm, "coords" },
    } },
    { id = "newelements", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", since = "1.7.1", title = "WZ_NEWEL", text = "WZ_NEWEL_TEXT", controls = {
        { "check", "ITEM_tracking", items, "tracking" },
        { "check", "OPT_TRACKING_ICON", popt, "trackingIconOnly" },
        { "check", "ITEM_wim", items, "wim" },
        { "check", "OPT_WIM_HIDE_BTN", popt, "wimHideButton" },
        { "check", "OPT_HIDE_EMPTY_WIM", popt, "wimHideEmpty" },
        { "check", "OPT_HIDE_EMPTY_MAIL", popt, "mailHideEmpty" },
    } },
    { id = "optionstabs", icon = "Interface\\Icons\\INV_Misc_Book_09", since = "1.7.1", title = "WZ_MORE", text = "WZ_MORE_TEXT", controls = {
        { "check", "OPT_DONE", panel, "questPreview" },
        { "choice", "OPT_QSTYLE", panel, "questStyle", { { "veil", "QSTYLE_VEIL" }, { "frame", "QSTYLE_FRAME" }, { "line", "QSTYLE_LINE" },
            { "glow", "QSTYLE_GLOW" }, { "shimmer", "QSTYLE_SHIMMER" }, { "stripes", "QSTYLE_STRIPES" } } },
    } },
    { id = "petbar", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming", since = "1.8.0", title = "SEC_PET", text = "WZ_PET_TEXT", controls = {
        { "check", "SEC_PET", panel, "petBar", class = "HUNTER" },
        { "choice", "OPT_PET_PLACE", panel, "petPlace", { { "side", "PET_SIDE" }, { "attach", "PET_ATTACH" }, { "minimap", "PLACE_MINIMAP" },
            { "free", "PLACE_FREE" }, { "portrait", "PET_PORTRAIT" } }, class = "HUNTER" },
        { "choice", "OPT_PET_COLOR", panel, "petColor", { { "orange", "COLOR_ORANGE" }, { "yellow", "COLOR_YELLOW" }, { "green", "COLOR_GREEN" },
            { "blue", "COLOR_BLUE" }, { "red", "COLOR_RED" } }, class = "HUNTER" },
        { "slider", "WZ_PET_TICKS", panel, "petTicks", min = 0, max = 25, step = 5, suffix = " %", class = "HUNTER" },
    } },
    { id = "petbarsize", icon = "Interface\\Icons\\Ability_Hunter_BeastTraining", since = "1.8.0", title = "WZ_PETSIZE", text = "WZ_PETSIZE_TEXT", controls = {
        { "choice", "OPT_PET_SIDE", panel, "petSide", { { "left", "SIDE_LEFT" }, { "right", "SIDE_RIGHT" } }, class = "HUNTER" },
        { "slider", "OPT_PET_SIDEWIDTH", panel, "petSideWidth", min = 15, max = 50, step = 1, suffix = " %", class = "HUNTER" },
        { "slider", "WZ_PET_ATTACHW", panel, "petWidth", min = 40, max = 100, step = 5, suffix = " %", class = "HUNTER" },
        { "slider", "WZ_PET_FREEW", panel, "petFreeWidth", min = 60, max = 400, step = 10, suffix = " px", class = "HUNTER" },
        { "slider", "WZ_PET_FREEH", panel, "petFreeHeight", min = 6, max = 20, step = 1, suffix = " px", class = "HUNTER" },
    } },
    { id = "petportrait", icon = "Interface\\Icons\\Ability_Hunter_BeastCall", since = "1.8.0", title = "PET_PORTRAIT", text = "WZ_PETPORT_TEXT", controls = {
        { "slider", "OPT_PET_PORTW", panel, "petPortraitWidth", min = 0, max = 300, step = 5, suffix = " px", class = "HUNTER" },
        { "slider", "OPT_PET_FREEH", panel, "petPortraitHeight", min = 6, max = 20, step = 1, suffix = " px", class = "HUNTER" },
        { "slider", "OPT_PET_PORTX", panel, "petPortraitX", min = -150, max = 150, step = 1, suffix = " px", class = "HUNTER" },
        { "slider", "OPT_PET_PORTY", panel, "petPortraitY", min = -60, max = 60, step = 1, suffix = " px", class = "HUNTER" },
    } },
    { id = "disenchant", icon = "Interface\\Icons\\Spell_Holy_RemoveCurse", since = "1.8.0", title = "OPT_TT_DE", text = "OPT_TT_DE_TIP", controls = {
        { "check", "OPT_TT_DE", tt, "disenchant" },
        { "check", "OPT_TT_DE_ONLY", tt, "deOnlyEnchanter" },
    } },
    { id = "radar", icon = "Interface\\Icons\\Ability_Hunter_EagleEye", since = "1.8.0", title = "SEC_RADAR", text = "WZ_RADAR_TEXT", controls = {
        { "check", "SEC_RADAR", rd, "enabled" },
        { "check", "WZ_RADAR_ITEM", items, "radar" },
        { "choice", "OPT_RADAR_SOUND", rd, "sound", RSOUNDS },
        { "choice", "OPT_RADAR_STEALTH_SOUND", rd, "stealthSound", RSOUNDS },
        { "check", "OPT_RADAR_STEALTH_WARN", rd, "stealthWarning" },
        { "check", "OPT_RADAR_RESTING", rd, "quietResting" },
    } },
    { id = "radartarget", icon = "Interface\\Icons\\Ability_Hunter_SniperShot", since = "1.8.0", title = "OPT_RADAR_TARGETME", text = "OPT_RADAR_TARGETME_TIP", controls = {
        { "check", "OPT_RADAR_TARGETME", rd, "targetMe" },
        { "choice", "OPT_RADAR_TARGET_SOUND", rd, "targetSound", RSOUNDS },
        { "check", "OPT_RADAR_TARGET_WARN", rd, "targetWarning" },
    } },
    { id = "radarshare", icon = "Interface\\Icons\\INV_Letter_17", since = "1.8.0", title = "SEC_RADAR_SHARE", text = "WZ_RADARSHARE_TEXT", controls = {
        { "check", "OPT_RADAR_LISTEN", rd, "shareListen" },
        { "check", "OPT_RADAR_SEND", rd, "shareSend" },
        { "check", "OPT_RADAR_SENDSPY", rd, "shareSpy" },
        { "check", "OPT_VERSIONCHECK", function() return ns.db end, "versionCheck" },
    } },
    { id = "radarpvp", icon = "Interface\\Icons\\Ability_Stealth", since = "1.8.0", title = "OPT_RADAR_BG", text = "OPT_RADAR_BG_TIP", controls = {
        { "choice", "OPT_RADAR_BG", rd, "bgMode", { { "off", "RADAR_BG_OFF" }, { "stealth", "RADAR_BG_STEALTH" }, { "all", "RADAR_BG_ALL" } } },
    } },
    { id = "radarlist", icon = "Interface\\Icons\\INV_Misc_Spyglass_01", since = "1.8.0", title = "WZ_RADARLIST", text = "WZ_RADARLIST_TEXT", controls = {
        { "check", "OPT_RADAR_AUTOLIST", rd, "autoList" },
        { "slider", "OPT_RADAR_ROWS", rd, "listRows", min = 3, max = 20, step = 1 },
        { "slider", "OPT_RADAR_TIMEOUT", rd, "timeout", min = 15, max = 300, step = 15, suffix = " s" },
        { "check", "OPT_RADAR_HIDEEMPTY", rd, "hideEmpty" },
    } },
    { id = "together", icon = "Interface\\Icons\\INV_Misc_Book_08", since = "1.8.0", title = "SEC_TOGETHER", text = "WZ_TOGETHER_TEXT", controls = {
        { "check", "SEC_TOGETHER", function() return ns.db.together end, "enabled" },
        { "check", "WZ_TOGETHER_ITEM", items, "together" },
        { "check", "OPT_TOG_WINDOW", function() return ns.db.together end, "window" },
        { "check", "OPT_TOG_LOCKED", function() return ns.db.together end, "locked" },
        { "check", "OPT_TOG_XPWIN", function() return ns.db.together end, "xpWindow" },
        { "check", "OPT_TOG_XPSEP", function() return ns.db.together end, "xpSeparate" },
    } },
    { id = "togethertracker", icon = "Interface\\Icons\\INV_Misc_Note_01", since = "1.8.0", title = "OPT_TOG_TRACKER", text = "OPT_TOG_TRACKER_TIP", controls = {
        { "check", "OPT_TOG_TRACKER", function() return ns.db.together end, "minimizeTracker" },
    } },
    { id = "togetheraccept", icon = "Interface\\Icons\\INV_Misc_Note_02", since = "1.8.0", title = "OPT_TOG_ACCEPT", text = "OPT_TOG_ACCEPT_TIP", controls = {
        { "check", "OPT_TOG_ACCEPT", function() return ns.db.together end, "autoAccept" },
    } },
    { id = "togetherdone", icon = "Interface\\Icons\\INV_Misc_Note_03", since = "1.8.0", title = "OPT_TOG_SOUNDDONE", text = "OPT_TOG_SOUNDDONE_TIP", controls = {
        { "check", "OPT_TOG_SOUNDDONE", function() return ns.db.together end, "soundAllDone" },
    } },
    { id = "togetherturnin", icon = "Interface\\Icons\\INV_Misc_PocketWatch_02", since = "1.8.0", title = "OPT_TOG_TURNIN", text = "OPT_TOG_TURNIN_TIP", controls = {
        { "check", "OPT_TOG_TURNIN", function() return ns.db.together end, "turnInWatch" },
        { "check", "OPT_TOG_SOUNDTURNIN", function() return ns.db.together end, "soundTurnIn" },
    } },
    { id = "lootclass", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", since = "1.8.0", title = "SEC_LOOTOPT", text = "WZ_LOOTCLASS_TEXT", controls = {
        { "check", "OPT_LO_UPGRADE", lo, "upgrade" },
    } },
    { id = "warnbag", icon = 133662, since = "1.8.7", title = "WZ_WARNBAG", text = "WZ_WARNBAG_TEXT", controls = {
        { "check", "OPT_WARN_BAG", wn, "bag" },
        { "slider", "OPT_WARN_BAG_AT", wn, "bagWarnAt", min = 5, max = 30, step = 1, suffix = " min" },
        { "check", "OPT_WARN_BAG_RESTING", wn, "bagResting" },
        { "choice", "OPT_WARN_SOUND_CAT", wn, "soundBag", SOUNDS },
    } },
    { id = "warngammo", icon = "Interface\\Icons\\INV_Ammo_Arrow_02", since = "1.8.7", title = "WZ_WARNGAMMO", text = "WZ_WARNGAMMO_TEXT", controls = {
        { "check", "OPT_WARN_GAMMO", wn, "groupAmmo" },
        { "slider", "OPT_WARN_GAMMO_MIN", wn, "groupAmmoMin", min = 100, max = 1500, step = 50 },
        { "choice", "OPT_WARN_SOUND_CAT", wn, "soundGroupAmmo", SOUNDS },
    } },
    { id = "warnlook", icon = "Interface\\Icons\\INV_Misc_Note_02", since = "1.8.7", title = "WZ_WARNLOOK", text = "WZ_WARNLOOK_TEXT", controls = {
        { "slider", "OPT_WARN_FONTSIZE", wn, "fontSize", min = 10, max = 26, step = 1 },
        { "choice", "OPT_BTN_OUTLINE", wn, "outline", { { "none", "NONE" }, { "shadow", "OUTLINE_SHADOW" }, { "OUTLINE", "OUTLINE_NORMAL" }, { "THICKOUTLINE", "OUTLINE_THICK" } } },
        { "choice", "OPT_WARN_BG", wn, "background", { { "none", "NONE" }, { "shadow", "WARN_BG_SHADOW" } } },
        { "choice", "OPT_WARN_TEXTANIM", wn, "textAnim", { { "none", "NONE" }, { "wave", "ANIM_TEXTWAVE" }, { "pulse", "ANIM_PULSE" }, { "glow", "ANIM_GLOW" }, { "slide", "ANIM_SLIDE" } } },
    } },
    { id = "rename", icon = "Interface\\RaidFrame\\ReadyCheck-Ready", since = "2.0.0", important = true, shot = "panel", title = "WZ_RENAME", text = "WZ_RENAME_TEXT", controls = {
        { "choice", "OPT_THEME", function() return ns.db end, "theme", { { "forever", "THEME_FOREVER" }, { "readycheck", "THEME_READYCHECK" } } },
    } },
    { id = "compare", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", since = "2.0.0", shot = "turnin", title = "WZ_COMPARE", text = "WZ_COMPARE_TEXT", controls = {
        { "button", "CMP_OPEN", buttons = { { "CMP_OPEN", function() ns.Compare:Open() end } } },
    } },
    { id = "procs", icon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon", since = "2.0.0", important = true,
        shot = { tex = 450927, aspect = 2 }, title = "WZ_PROCS", text = "WZ_PROCS_TEXT", controls = {
        { "check", "SEC_PROCS", function() return ns.db.procs end, "enabled", onChange = function() ns.Procs:Rebuild() end },
        { "check", "OPT_PROC_SOUND", function() return ns.db.procs end, "sound", onChange = function() ns.Procs:SyncSounds() end },
        { "check", "OPT_PROC_HIDEGAME", function() return ns.db.procs end, "hideGame", onChange = function() ns.Procs:Rebuild() end },
        { "slider", "OPT_PROC_TEXTSIZE", function() return ns.db.procs end, "textSize", min = 10, max = 48, step = 1, onChange = function() ns.Procs:Rebuild() end },
        { "choice", "OPT_PROC_TEXTCOLOR", function() return ns.db.procs end, "textColor", { { "gold", "PROC_COLOR_GOLD" }, { "white", "PROC_COLOR_WHITE" },
            { "orange", "COLOR_ORANGE" }, { "red", "COLOR_RED" } }, onChange = function() ns.Procs:Rebuild() end },
    } },
    { id = "optstart", icon = "Interface\\Icons\\INV_Misc_Book_09", since = "2.0.0", title = "WZ_OPTSTART", text = "WZ_OPTSTART_TEXT", controls = {} },
    { id = "togshare", icon = "Interface\\Icons\\INV_Letter_15", since = "2.0.0", title = "WZ_TOGSHARE", text = "WZ_TOGSHARE_TEXT", controls = {
        { "check", "OPT_TOG_AUTOSHARE", function() return ns.db.together end, "autoShare" },
        { "check", "OPT_TOG_SHAREBTN", function() return ns.db.together end, "shareButton" },
        { "check", "OPT_TOG_ACCEPT", function() return ns.db.together end, "autoAccept" },
    } },
    { id = "togitems", icon = "Interface\\Icons\\INV_Misc_Bag_10", since = "2.0.0", title = "WZ_TOGITEMS", text = "WZ_TOGITEMS_TEXT", controls = {
        { "check", "OPT_TOG_ITEMS", function() return ns.db.together end, "questItems" },
    } },
    { id = "sessiontime", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", since = "2.5.0", title = "WZ_SESSIONTIME", text = "WZ_SESSIONTIME_TEXT", controls = {} },
    { id = "petlevel", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming", since = "2.4.0", title = "OPT_PET_LEVEL", text = "WZ_PETLEVEL_TEXT", controls = {
        { "choice", "OPT_PET_LEVEL", panel, "petLevel", { { "beside", "PET_LEVEL_BESIDE" }, { "on", "XPTEXT_ON" }, { "off", "PET_LEVEL_OFF" } }, class = "HUNTER" },
    } },
    { id = "movelist", icon = "Interface\\Icons\\INV_Misc_Wrench_01", since = "2.3.0", title = "WZ_MOVELIST", text = "WZ_MOVELIST_TEXT", controls = {
        { "button", "OPT_MOVE", buttons = { { "OPT_WARN_MOVE_BTN", ns.Mover.OpenEdit } } },
    } },
    { id = "rollpct", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", since = "2.3.0", title = "WZ_ROLLPCT", text = "WZ_ROLLPCT_TEXT", controls = {
        { "check", "OPT_ROLLS_UPGRADES", function() return ns.db.rolls end, "upgrades" },
    } },
    { id = "npcast", icon = "Interface\\Icons\\Ability_Rogue_Eviscerate", since = "2.3.0", title = "WZ_NPCAST", text = "WZ_NPCAST_TEXT", controls = {
        { "button", "WZ_NP_OPEN", buttons = { { "WZ_NP_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_NAMEPLATES", 2) end } } },
    } },
    { id = "rolls", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", since = "2.2.0", important = true, title = "SEC_ROLLS", text = "WZ_ROLLS_TEXT", controls = {
        { "choice", "OPT_ROLLS_PICKED", function() return ns.db.rolls end, "picked", { { "keep", "ROLLS_PICKED_KEEP" }, { "shrink", "ROLLS_PICKED_SHRINK" }, { "hide", "ROLLS_PICKED_HIDE" } } },
        { "choice", "OPT_ROLLS_LOOK", function() return ns.db.rolls end, "look", { { "modern", "ROLLS_LOOK_MODERN" }, { "classic", "ROLLS_LOOK_CLASSIC" } } },
        { "choice", "OPT_ROLLS_DETAILS", function() return ns.db.rolls end, "details", { { "hover", "ROLLS_DETAILS_HOVER" }, { "click", "ROLLS_DETAILS_CLICK" }, { "always", "ROLLS_DETAILS_ALWAYS" } } },
        { "check", "OPT_ROLLS_UPGRADES", function() return ns.db.rolls end, "upgrades" },
        { "check", "OPT_ROLLS_AH", function() return ns.db.rolls end, "ah" },
        { "check", "OPT_ROLLS_FUN", function() return ns.db.rolls end, "fun" },
        { "check", "OPT_ROLLS_SPAM", function() return ns.db.rolls end, "hideSpam" },
        { "button", "OPT_ROLLS_TRY", buttons = { { "ROLLS_TRY_FIVE", function() ns.Rolls:Test(5, 1) end },
            { "WZ_ROLLS_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_ROLLS") end } } },
    } },
    { id = "wealth", icon = "Interface\\Icons\\INV_Misc_Coin_02", since = "2.2.0", title = "SEC_WEALTH", text = "WZ_WEALTH_TEXT", controls = {
        { "button", "WZ_WEALTH_OPEN", buttons = { { "WZ_WEALTH_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_WEALTH") end } } },
    } },
    { id = "editmode", icon = "Interface\\Icons\\INV_Misc_Wrench_01", since = "2.2.0", title = "OPT_MOVE", text = "WZ_EDITMODE_TEXT", controls = {
        { "button", "OPT_MOVE", buttons = { { "OPT_WARN_MOVE_BTN", ns.Mover.OpenEdit } } },
    } },
    { id = "fishing", icon = "Interface\\Icons\\Trade_Fishing", since = "2.2.0", title = "SEC_FISHING", text = "WZ_FISH_TEXT", controls = {
        { "check", "SEC_FISHING", function() return ns.db.fishing end, "enabled" },
        { "check", "OPT_FISH_LOUD", function() return ns.db.fishing end, "loud" },
        { "check", "OPT_FISH_NAMES", function() return ns.db.fishing end, "hideNames" },
        { "check", "OPT_FISH_LOOT", function() return ns.db.fishing end, "loot" },
        { "button", "WZ_FISH_OPEN", buttons = { { "WZ_FISH_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_FISHING") end } } },
    } },
    { id = "errors", icon = "Interface\\Icons\\Trade_Engineering", since = "2.2.0", title = "SEC_ERRORS", text = "WZ_ERR_TEXT", controls = {
        { "check", "SEC_ERRORS", function() return ns.db.errors end, "enabled" },
        { "check", "OPT_ERR_SOUND", function() return ns.db.errors end, "sound" },
        { "check", "OPT_ERR_MARK", function() return ns.db.errors end, "mark" },
        { "button", "WZ_ERR_OPEN", buttons = { { "WZ_ERR_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_ERRORS") end } } },
    } },
    { id = "emotes", icon = "Interface\\Icons\\Spell_Holy_Renew", since = "2.2.0", title = "SEC_EMOTES", text = "WZ_EM_TEXT", controls = {
        { "check", "SEC_EMOTES", function() return ns.db.emotes end, "enabled" },
        { "button", "OPT_EM_TRY", buttons = { { "OPT_EM_TRY_BTN", function() ns.EmoteWheel:Open(false) end } } },
        { "button", "WZ_EM_OPEN", buttons = { { "WZ_EM_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_EMOTES") end } } },
    } },
    { id = "lodual", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", since = "2.2.0", title = "OPT_LO_DUAL", text = "WZ_LODUAL_TEXT", controls = {
        { "check", "OPT_LO_DUAL", lo, "dual" },
        { "button", "WZ_LO_OPEN", buttons = { { "WZ_LO_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_LOOTOPT", 2) end } } },
    } },
    { id = "npcombo", icon = "Interface\\Icons\\Ability_Rogue_Eviscerate", since = "2.2.0", title = "SEC_NP_COMBO", text = "WZ_NPCOMBO_TEXT", controls = {
        { "check", "OPT_NP_COMBO", np, "combo", class = { ROGUE = true, DRUID = true } },
        { "check", "OPT_NP_COMBO_OTHERS", np, "comboOthers", class = { ROGUE = true, DRUID = true } },
        { "choice", "OPT_NP_COMBO_STYLE", np, "comboStyle", { { "rogue", "NP_COMBO_ROGUE" }, { "classic", "NP_COMBO_CLASSIC" } }, class = { ROGUE = true, DRUID = true } },
        { "choice", "OPT_NP_POS", np, "comboPos", { { "below", "NP_BELOW" }, { "above", "NP_ABOVE" } }, class = { ROGUE = true, DRUID = true } },
        { "button", "WZ_NP_OPEN", buttons = { { "WZ_NP_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_NAMEPLATES", 2) end } } },
    } },
    { id = "npthreat", icon = "Interface\\Icons\\Ability_Warrior_Taunt", since = "2.2.0", title = "SEC_NP_THREAT", text = "WZ_NPTHREAT_TEXT", controls = {
        { "check", "OPT_NP_THREAT", np, "threat" },
        { "choice", "OPT_NP_THREAT_COLORS", np, "threatColors", { { "normal", "NP_THREAT_NORMAL" }, { "tank", "NP_THREAT_TANK" }, { "reversed", "NP_THREAT_REVERSED" } } },
        { "check", "OPT_NP_THREAT_WARN", np, "threatWarn" },
        { "check", "OPT_NP_THREAT_GROUP", np, "threatGroup" },
        { "check", "OPT_NP_TINT", np, "threatTint" },
        { "check", "OPT_NP_TANKTINT", np, "threatTankTint" },
        { "button", "WZ_NP_OPEN", buttons = { { "WZ_NP_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenPage("SEC_NAMEPLATES", 3) end } } },
    } },
    { id = "druidmana", icon = "Interface\\Icons\\Ability_Druid_CatForm", since = "2.2.0", title = "SEC_DRUIDMANA", text = "WZ_DM_TEXT", controls = {
        { "check", "OPT_DM", function() return ns.db.druidmana end, "enabled", class = "DRUID" },
        { "check", "OPT_DM_TEXT", function() return ns.db.druidmana end, "text", class = "DRUID" },
        { "check", "OPT_DM_MARKER", function() return ns.db.druidmana end, "marker", class = "DRUID" },
        { "check", "OPT_DM_LOW", function() return ns.db.druidmana end, "low", class = "DRUID" },
    } },
    { id = "togabandon", icon = "Interface\\Icons\\Ability_Rogue_FeignDeath", since = "2.1.0", title = "WZ_TOGABANDON", text = "WZ_TOGABANDON_TEXT", controls = {
        { "check", "OPT_TOG_ABANDON", function() return ns.db.together end, "abandonSend" },
        { "choice", "OPT_TOG_ABFOLLOW", function() return ns.db.together end, "abandonFollow", { { "ask", "QA_FOLLOW_ASK" }, { "auto", "QA_FOLLOW_AUTO" }, { "off", "QA_FOLLOW_OFF" } } },
    } },
    { id = "lootskip", icon = "Interface\\Buttons\\UI-GroupLoot-Pass-Up", since = "2.0.0", title = "WZ_LOOTSKIP", text = "WZ_LOOTSKIP_TEXT", controls = {
        { "check", "OPT_LI_ON", function() return ns.db.lootopt end, "skipOn", onChange = function() ns.LootIgnore:SyncAuto(); ns.LootIgnore:BagButtons() end },
        { "choice", "OPT_LI_MODE", function() return ns.db.lootopt end, "skipMode", { { "leave", "LI_MODE_LEAVE" }, { "delete", "LI_MODE_DELETE" } } },
        { "check", "OPT_LI_BAGBTN", function() return ns.db.lootopt end, "skipBagButton", onChange = function() ns.LootIgnore:BagButtons() end },
        { "check", "OPT_TT_LOOTOWNER", function() return ns.db.tooltip end, "lootOwner" },
        { "button", "LI_OPEN", buttons = { { "LI_OPEN", function() ns.Wizard:Finish(); ns.Options:OpenIgnore() end } } },
    } },
    { id = "tour", icon = "Interface\\Icons\\INV_Misc_Note_06", since = "2.0.0", title = "WZ_TOUR", text = "WZ_TOUR_TEXT", controls = {
        { "button", "WZ_TOUR_BTN", buttons = { { "WZ_TOUR_BTN", function() Wz:Open(true) end } } },
    } },
    { id = "questmap", icon = "Interface\\Icons\\INV_Misc_Map02", since = "2.0.0", shot = "together", title = "WZ_QUESTMAP", text = "WZ_QUESTMAP_TEXT", controls = {
        { "check", "OPT_TOG_MAPGLOW", function() return ns.db.together end, "mapGlow" },
        { "choice", "OPT_TOG_MAPSTYLE", function() return ns.db.together end, "mapStyle", { { "ring", "MAPSTYLE_RING" }, { "waves", "MAPSTYLE_WAVES" },
            { "arrow", "MAPSTYLE_ARROW" }, { "subtle", "MAPSTYLE_SUBTLE" } } },
        { "check", "OPT_TOG_LOGBUTTON", function() return ns.db.together end, "logButton" },
        { "check", "OPT_TOG_TRACKACTIVE", function() return ns.db.together end, "trackActive" },
    } },
    { id = "warnpanel", icon = "Interface\\Icons\\Ability_Warrior_BattleShout", since = "2.0.0", title = "WZ_WARNPANEL", text = "WZ_WARNPANEL_TEXT", controls = {
        { "choice", "OPT_WARN_SHOWAT", function() return ns.db.warnings end, "showAt", { { "screen", "WARN_SHOWAT_SCREEN" }, { "panel", "WARN_SHOWAT_PANEL" }, { "both", "WARN_SHOWAT_BOTH" } },
            onChange = function(v) if v ~= "screen" then ns.db.panel.items.warnings = true end; ns.Warnings.dismissed = false; ns.Warnings:Update() end },
        { "check", "OPT_WARN_PANELAUTO", function() return ns.db.warnings end, "panelAuto" },
    } },
    { id = "togetherplace", icon = "Interface\\Icons\\INV_Misc_Map_01", since = "1.8.7", title = "WZ_TOGPLACE", text = "WZ_TOGPLACE_TEXT", controls = {
        { "pictures", "OPT_TOG_PLACE", function() return ns.db.together end, "place", pictures = function() return ns.Together.PlacePictures() end,
            onChange = function() ns.Together:Changed() end },
    } },
    { id = "togethertodo", icon = "Interface\\Icons\\INV_Misc_Note_01", since = "1.8.7", title = "WZ_TOGTODO", text = "WZ_TOGTODO_TEXT", controls = {} },
    { id = "togethersuggest", icon = "Interface\\Icons\\INV_Letter_16", since = "1.8.7", title = "WZ_TOGSUGGEST", text = "WZ_TOGSUGGEST_TEXT", controls = {} },
    { id = "togethersync", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", since = "1.8.5", title = "WZ_TOGSYNC", text = "WZ_TOGSYNC_TEXT", controls = {} },
    { id = "radarfade", icon = "Interface\\Icons\\Ability_Hunter_EagleEye", since = "1.8.4", title = "WZ_RADARFADE", text = "WZ_RADARFADE_TEXT", controls = {} },
    { id = "radarfree", icon = "Interface\\Icons\\INV_Misc_Spyglass_01", since = "1.8.2", title = "WZ_RADARFREE", text = "WZ_RADARFREE_TEXT", controls = {
        { "check", "OPT_RADAR_LISTFREE", function() return ns.db.radar end, "listFree" },
    } },
    { id = "togetherchat", icon = "Interface\\Icons\\INV_Letter_15", since = "1.8.1", title = "WZ_TOGCHAT", text = "WZ_TOGCHAT_TEXT", controls = {
        { "check", "OPT_TOG_ANNMINE", function() return ns.db.together end, "announceMine" },
        { "check", "OPT_TOG_ANNGROUP", function() return ns.db.together end, "announceGroup" },
        { "check", "OPT_TOG_ANNPICK", function() return ns.db.together end, "announcePick" },
        { "check", "OPT_TOG_ANNHIDE", function() return ns.db.together end, "announceHide" },
    } },
    { id = "newmarks", icon = "Interface\\Icons\\INV_Misc_Gem_Diamond_01", since = "1.8.0", title = "WZ_NEWMARKS", text = "WZ_NEWMARKS_TEXT", controls = {} },
    { id = "beastpet", icon = "Interface\\Icons\\Ability_Hunter_BeastTraining", since = "1.4.0", title = "WZ_BEASTPET", text = "WZ_BEASTPET_TEXT", controls = {
        { "check", "OPT_TT_BEASTS", tt, "beasts", class = "HUNTER" },
    } },
}

-- First start: a few topics with the settings most worth a look, the rest stays as it is (and in the options).
local function tg() return ns.db.together end
local function pr() return ns.db.procs end
local function root() return ns.db end
local SETUP = {
    { id = "s_look", icon = "Interface\\RaidFrame\\ReadyCheck-Ready", title = "WZ_S_LOOK", text = "WZ_S_LOOK_TEXT", shot = "panel", controls = {
        { "check", "OPT_PANEL", panel, "enabled", reload = true },
        { "choice", "OPT_THEME", root, "theme", { { "forever", "THEME_FOREVER" }, { "readycheck", "THEME_READYCHECK" } } },
        { "choice", "OPT_SKIN", panel, "skin", { { "classic", "SKIN_CLASSIC" }, { "modern", "SKIN_MODERN" } } },
        { "choice", "OPT_POSITION", panel, "position", { { "top", "POS_TOP" }, { "bottom", "POS_BOTTOM" } } },
    } },
    { id = "s_level", icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight", title = "WZ_S_LEVEL", text = "WZ_S_LEVEL_TEXT", shot = "xpring", controls = {
        { "check", "OPT_XPBAR", panel, "xpbar" },
        { "check", "OPT_DONE", panel, "questPreview" },
        { "check", "OPT_XPTEXT", panel, "xpText" },
        { "check", "OPT_GP_ACCEPT", gp, "questAccept" },
        { "check", "OPT_GP_TURNIN", gp, "questTurnIn" },
    } },
    { id = "s_loot", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue", title = "WZ_S_LOOT", text = "WZ_S_LOOT_TEXT", controls = {
        { "check", "OPT_GP_SELL", gp, "sellGrey" },
        { "check", "OPT_GP_REPAIR", gp, "repair" },
        { "check", "OPT_GP_FASTLOOT", gp, "fastLoot" },
        { "check", "SEC_LOOTOPT", lo, "enabled" },
        { "check", "OPT_LO_UPGRADE", lo, "upgrade" },
        { "check", "OPT_TT_SELL", tt, "sellValue" },
    } },
    { id = "s_combat", icon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon", title = "WZ_S_COMBAT", text = "WZ_S_COMBAT_TEXT",
        shot = { tex = 450927, aspect = 2 }, controls = {
        { "check", "SEC_PROCS", pr, "enabled", onChange = function() ns.Procs:Rebuild() end },
        { "check", "OPT_PROC_SOUND", pr, "sound", onChange = function() ns.Procs:SyncSounds() end },
        { "check", "OPT_BTN_RANGE", btn, "range" },
        { "check", "OPT_BTN_CD", btn, "cd" },
        { "check", "OPT_NP_PROGRESS", np, "progress" },
    } },
    { id = "s_warn", icon = "Interface\\Icons\\Ability_Warrior_BattleShout", title = "WZ_S_WARN", text = "WZ_S_WARN_TEXT", controls = {
        { "check", "OPT_WARN_CLASS", wn, "classBuffs" },
        { "check", "OPT_WARN_FOOD", wn, "food" },
        { "check", "OPT_WARN_BAG", wn, "bag" },
        { "choice", "OPT_WARN_SHOWAT", wn, "showAt", { { "screen", "WARN_SHOWAT_SCREEN" }, { "panel", "WARN_SHOWAT_PANEL" }, { "both", "WARN_SHOWAT_BOTH" } },
            onChange = function(v) if v ~= "screen" then ns.db.panel.items.warnings = true end end },
    } },
    { id = "s_social", icon = "Interface\\Icons\\INV_Misc_Book_08", title = "WZ_S_SOCIAL", text = "WZ_S_SOCIAL_TEXT", shot = "together", controls = {
        { "check", "SEC_TOGETHER", tg, "enabled" },
        { "check", "SEC_RADAR", rd, "enabled" },
        { "check", "OPT_RADAR_LISTEN", rd, "shareListen" },
    } },
    { id = "s_done", icon = "Interface\\Icons\\INV_Misc_Book_09", title = "WZ_S_DONE", text = "WZ_S_DONE_TEXT", controls = {
        { "button", "OPT_OPEN_BTN", buttons = {
            { "OPT_OPEN_BTN", function() Wz:Finish(); if ns.Options then ns.Options:Open() end end },
            { "OPT_MOVE", ns.Mover.OpenEdit } } },
    } },
}
Wz.SETUP = SETUP

-- Presets for the first start: lean (the panel and its bars, little else), recommended (as the addon comes), all.
-- Per setting: { table, key, lean, all }; "recommended" is the addon's default.
local PRESET = {
    { "gameplay", "questAccept", false, true }, { "gameplay", "questTurnIn", false, true }, { "gameplay", "gossip", false, true },
    { "gameplay", "fastLoot", false, true }, { "gameplay", "lootSparkle", false, true }, { "gameplay", "lootText", false, true },
    { "panel", "xpText", false, true }, { "panel", "questPreview", false, true }, { "panel", "repBar", false, true },
    { "lootopt", "enabled", false, true }, { "lootopt", "upgrade", false, true },
    { "procs", "enabled", false, true }, { "procs", "sound", false, true },
    { "buttons", "range", false, true }, { "buttons", "cd", false, true },
    { "nameplates", "progress", false, true },
    { "warnings", "classBuffs", false, true }, { "warnings", "food", false, true }, { "warnings", "bag", false, true },
    { "warnings", "flask", false, true },
    { "together", "enabled", false, true }, { "radar", "enabled", false, true },
    { "tooltip", "counts", false, true }, { "tooltip", "disenchant", false, true },
}
function Wz.ApplyPreset(which)
    for _, e in ipairs(PRESET) do
        local t, d = ns.db[e[1]], ns.defaults[e[1]]
        if t then
            local v
            if which == "lean" then v = e[3] elseif which == "all" then v = e[4] end
            if v == nil and d then v = d[e[2]] end
            if v ~= nil then t[e[2]] = v end
        end
    end
    ns.db.wizardPreset = which
    if ns.Procs then ns.Procs:Rebuild() end
    ns.Refresh()
end

-- an update brings at most this many pages (the newest first); the rest is marked new in the options
Wz.NEWS_MAX = 8

local function newer(a, b)
    local x, y = {}, {}
    for n in tostring(a):gmatch("%d+") do x[#x + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do y[#y + 1] = tonumber(n) end
    for i = 1, math.max(#x, #y) do
        if (x[i] or 0) ~= (y[i] or 0) then return (x[i] or 0) > (y[i] or 0) end
    end
    return false
end

-- Window -------------------------------------------------------------------------
-- Look and controls come from UI.lua (shared with the options window). The first page is an overview
-- ("Welcome" / "What's new") with a tile per following page.

local OVERVIEW = { id = "overview", icon = "Interface\\Icons\\INV_Misc_Book_07", title = "WZ_OVERVIEW", controls = {} }

-- description of a control: the option's tooltip text, if there is one
local function tipOf(key)
    local t = ns.L[key .. "_TIP"]
    if t ~= key .. "_TIP" then return t end
end

local function createWindow()
    local f = ns.UI.Window("ForeverQoLPanelWizard", { width = 780, height = 540 })
    f.tiles, f.pips = {}, {}
    f.onLayout = function() Wz:Render() end
    local function navButton(label, fn)
        local btn = ns.UI.Button(f, 120, 24, label, label == L.WZ_NEXT)
        btn:SetScript("OnClick", fn)
        return btn
    end
    f.next = navButton(L.WZ_NEXT, function() Wz:Go(1) end)
    f.next:SetPoint("BOTTOMRIGHT", -14, 14)
    f.back = navButton(L.WZ_BACK, function() Wz:Go(-1) end)
    f.back:SetPoint("RIGHT", f.next, "LEFT", -6, 0)
    f.skip = navButton(L.WZ_SKIP, function() Wz:Finish() end)
    f.skip:SetPoint("BOTTOMLEFT", 14, 14)
    return f
end

-- overview tile: icon and name of a following page, click jumps there
local function tile(f, i)
    local t = f.tiles[i]
    if t then return t end
    t = CreateFrame("Button", nil, f.content)
    t.hl = t:CreateTexture(nil, "HIGHLIGHT")
    t.hl:SetAllPoints()
    if not ns.SetAtlas(t.hl, "listHover", { "options_list_hover", "options_list_hover-c60" }) then
        t.hl:SetColorTexture(1, 1, 1, 0.08)
    end
    t.icon = ns.UI.Icon(t, 34)
    t.icon:SetPoint("LEFT", 2, 0)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t.label:SetPoint("LEFT", t.icon, "RIGHT", 10, 0)
    t.label:SetPoint("RIGHT", -6, 0)
    t.label:SetJustifyH("LEFT")
    t:SetScript("OnClick", function(b) Wz:Jump(b.index) end)
    f.tiles[i] = t
    return t
end

local function pip(f, i)
    local p = f.pips[i]
    if p then return p end
    p = f:CreateTexture(nil, "OVERLAY")
    p:SetSize(9, 9)
    f.pips[i] = p
    return p
end

function Wz:IsNew(page)
    return self.update and page.since and newer(page.since, self.from)
end

-- the page's controls as UI specs
-- a page's text as paragraphs: a line starting with "* " is a point of a list
local function prose(text)
    local paras = {}
    for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        local point = line:match("^%* (.+)")
        if point then paras[#paras + 1] = { text = point, bullet = true }
        elseif line:find("%S") then paras[#paras + 1] = { text = line } end
    end
    return { type = "prose", paras = paras }
end
Wz.Prose = prose

local function specs(page)
    local list = { prose(L[page.text]) }
    if type(page.shot) == "table" then
        list[#list + 1] = { type = "shot", tex = page.shot.tex, aspect = page.shot.aspect, height = 120 }
    elseif page.shot and ns.SHOTS and ns.SHOTS[page.shot] then
        list[#list + 1] = { type = "shot", name = page.shot, height = 150 }
    end
    local _, myClass = UnitClass("player")
    for _, c in ipairs(page.controls) do
        local kind, key, tbl, field = c[1], c[2], c[3], c[4]
        if type(c.class) == "table" and not c.class[myClass] then kind = nil
        elseif type(c.class) == "string" and c.class ~= myClass then kind = nil end
        local s = {
            label = L[key], tip = tipOf(key), reload = c.reload,
            get = function() return tbl()[field] end,
            set = function(v) tbl()[field] = v; if c.onChange then c.onChange(v) end end,
        }
        if kind == "check" then
            s.type = "check"
        elseif kind == "slider" then
            s.type, s.min, s.max, s.step, s.suffix = "slider", c.min, c.max, c.step, c.suffix
        elseif kind == "pictures" then
            s.type, s.values = "pictures", c.pictures()
        elseif kind == "button" then
            s.type, s.buttons = "button", {}
            for _, b in ipairs(c.buttons) do s.buttons[#s.buttons + 1] = { L[b[1]], b[2] } end
        elseif kind then
            s.type = "choice"
            s.values = {}
            for _, opt in ipairs(c[5]) do s.values[#s.values + 1] = { opt[1], L[opt[2]] } end
        end
        if kind then list[#list + 1] = s end
    end
    return list
end

-- The preview beside the window for a page whose feature has one (as in the options): page id -> preview
Wz.PREVIEWS = {
    rolls = { type = "rollpreview" }, rollpct = { type = "rollpreview" }, npcast = { type = "nppreview" }, emotes = { type = "emotepreview" }, druidmana = { type = "manapreview" },
    npcombo = { type = "nppreview" }, npthreat = { type = "nppreview" }, nameplates = { type = "nppreview" },
    warnings = { type = "warnpreview" }, warnlook = { type = "warnpreview" }, warnbag = { type = "warnpreview" },
    warngammo = { type = "warnpreview" }, ammo = { type = "warnpreview" }, warnsounds = { type = "warnpreview" },
    warnpanel = { type = "warnpreview" }, s_warn = { type = "warnpreview" },
    procs = { type = "procpreview" }, s_combat = { type = "procpreview" },
    radar = { type = "radarpreview" }, radartarget = { type = "radarpreview" }, radarlist = { type = "radarpreview" },
    radarfade = { type = "radarpreview" }, radarfree = { type = "radarpreview" },
    together = { type = "togpreview", mode = "window" }, togethertracker = { type = "togpreview", mode = "window" },
    togetherplace = { type = "togpreview", mode = "window" }, togetherturnin = { type = "togpreview", mode = "turnin" },
    buttons = { type = "buttonpreview" },
}
function Wz.PreviewOf(page)
    local pv = page and page.id and Wz.PREVIEWS[page.id]
    if not pv or not (ns.UI.PREVIEW_H and ns.UI.PREVIEW_H[pv.type]) then return nil end
    local copy = {}
    for k, v in pairs(pv) do copy[k] = v end
    return { copy }
end

function Wz:Render()
    local f, page = self.frame, self.pages[self.index]
    self.seen[self.index] = true
    for _, t in ipairs(f.tiles) do t:Hide() end

    local nav = {}
    for i, p in ipairs(self.pages) do
        nav[i] = { icon = p.icon, title = L[p.title],
            mark = self.seen[i] and i ~= self.index and p ~= OVERVIEW,
            new = self:IsNew(p) and not self.seen[i] and L.WZ_NEW or nil }
    end
    f:SetNav(nav, self.index, function(i) Wz:Jump(i) end)

    if page == OVERVIEW then
        f:SetHead(page.icon, self.update and L.WZ_WHATSNEW_TITLE or L.WZ_WELCOME_TITLE,
            self.update and L.WZ_UPDATE:format(ns.VERSION) or ns.title)
        -- the global animation level right on the first page
        local list = {}
        if not self.update then
            list[1] = { type = "text", label = L.WZ_WELCOME }
            list[#list + 1] = { type = "choice", label = L.WZ_PRESET, tip = L.WZ_PRESET_TIP,
                get = function() return ns.db.wizardPreset or "rec" end, set = function(v) Wz.ApplyPreset(v) end,
                values = { { "lean", L.PRESET_LEAN }, { "rec", L.PRESET_REC }, { "all", L.PRESET_ALL } } }
        elseif self.more and self.more > 0 then
            list[1] = { type = "note", label = L.WZ_MORE_NEWS:format(self.more) }
        end
        list[#list + 1] = { type = "choice", label = L.OPT_MOTION, tip = L.OPT_MOTION_TIP,
            get = function() return ns.db.motion end, set = function(v) ns.db.motion = v end,
            values = { { "full", L.MOTION_FULL }, { "reduced", L.MOTION_REDUCED }, { "off", L.MOTION_OFF } } }
        list[#list + 1] = { type = "header", label = L.WZ_INCLUDED }
        local y = f:Render(list, function() Wz:Render() end)
        -- two columns, three when the window is wide enough
        local cols = f.contentWidth >= 640 and 3 or 2
        local tw = (f.contentWidth - (cols - 1) * 12) / cols
        for i = 2, #self.pages do
            local p, t = self.pages[i], tile(f, i - 1)
            t.index = i
            t:SetSize(tw, 38)
            t.icon.icon:SetTexture(p.icon)
            t.label:SetText(L[p.title])
            local col, row = (i - 2) % cols, math.floor((i - 2) / cols)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", col * (tw + 12), -(y + row * 42))
            t:Show()
        end
        f.content:SetHeight(y + math.ceil((#self.pages - 1) / cols) * 42 + 8)
    else
        f:SetHead(page.icon, L[page.title], L.WZ_STEP:format(self.index - 1, #self.pages - 1),
            self:IsNew(page) and L.WZ_NEW or nil)
        f:Render(specs(page), function() Wz:Render() end)
    end
    -- the feature's preview beside the window, where there is one
    ns.Debug.Call("WizardPreview", ns.UI.ShowPreviews, f, page ~= OVERVIEW and Wz.PreviewOf(page) or nil)

    local n = #self.pages
    local pips = n * 15 < (f:GetWidth() or 0) - 300 and n or 0
    for i = 1, pips do
        local p = pip(f, i)
        p:ClearAllPoints()
        p:SetPoint("BOTTOM", f, "BOTTOM", (i - (n + 1) / 2) * 15, 20)
        p:SetTexture(i == self.index and "Interface\\COMMON\\Indicator-Yellow" or "Interface\\COMMON\\Indicator-Gray")
        p:Show()
    end
    for i = pips + 1, #f.pips do f.pips[i]:Hide() end
    f.back:SetEnabled(self.index > 1)
    f.back:SetText(L.WZ_BACK)
    f.skip:SetText(L.WZ_SKIP)
    f.next:SetText(self.index == 1 and L.WZ_START or self.index == n and L.WZ_DONE or L.WZ_NEXT)
end

function Wz:Jump(i)
    self.index = math.max(1, math.min(#self.pages, i))
    self:Render()
    self.frame:FadeContent()
end

function Wz:Go(delta)
    local i = self.index + delta
    if i > #self.pages then return self:Finish() end
    self:Jump(i)
end

function Wz:Finish()
    ns.db.wizard = ns.VERSION
    if self.frame then self.frame:Hide() end
end

-- all = every page (first run or /fqp setup); otherwise only what came after `from`
function Wz:Open(all)
    local from = ns.db.wizard
    self.update = not all and from ~= nil
    self.from = from
    self.pages, self.more = { OVERVIEW }, 0
    if not self.update then
        for _, p in ipairs(SETUP) do self.pages[#self.pages + 1] = p end
    else
        -- what is new since then: the important ones first, then the newest; at most NEWS_MAX
        local news = {}
        for i, p in ipairs(PAGES) do if newer(p.since, from) then news[#news + 1] = { p = p, i = i } end end
        table.sort(news, function(a, b)
            if (a.p.important or false) ~= (b.p.important or false) then return a.p.important and true or false end
            if a.p.since ~= b.p.since then return newer(a.p.since, b.p.since) end
            return a.i < b.i
        end)
        for k, e in ipairs(news) do
            if k <= Wz.NEWS_MAX then self.pages[#self.pages + 1] = e.p else self.more = self.more + 1 end
        end
    end
    if #self.pages == 1 then return self:Finish() end
    self.frame = self.frame or createWindow()
    if ns.Options and ns.Options.frame then ns.Options.frame:Hide() end
    self.index, self.seen = 1, {}
    self:Render()
    self.frame:Show()
end

-- The settings the newest version brought (its pages' controls), for the options to mark them as new:
-- { [table] = { [key] = true } }
function Wz.NewSettings()
    local latest
    for _, p in ipairs(PAGES) do if not latest or newer(p.since, latest) then latest = p.since end end
    local out = {}
    for _, p in ipairs(PAGES) do
        if p.since == latest then
            for _, c in ipairs(p.controls or {}) do
                local ok, t = pcall(c[3])
                if ok and type(t) == "table" and c[4] ~= nil then
                    out[t] = out[t] or {}
                    out[t][c[4]] = true
                end
            end
        end
    end
    return out
end

-- What's new (from the options): the pages of the newest version that brought any, as after an update
function Wz:OpenNews()
    local latest, previous
    for _, p in ipairs(PAGES) do if not latest or newer(p.since, latest) then latest = p.since end end
    for _, p in ipairs(PAGES) do
        if newer(latest, p.since) and (not previous or newer(p.since, previous)) then previous = p.since end
    end
    self.update, self.from, self.more = true, previous or "0", 0
    self.pages = { OVERVIEW }
    for _, p in ipairs(PAGES) do if p.since == latest then self.pages[#self.pages + 1] = p end end
    self.frame = self.frame or createWindow()
    if ns.Options and ns.Options.frame then ns.Options.frame:Hide() end
    self.index, self.seen = 1, {}
    self:Render()
    self.frame:Show()
end

ns.OnLogin(function()
    if ns.db.wizard and not newer(ns.VERSION, ns.db.wizard) then return end
    C_Timer.After(3, function()
        if InCombatLockdown() then return end
        ns.Debug.Call("Wizard", Wz.Open, Wz, ns.db.wizard == nil)
    end)
end)
