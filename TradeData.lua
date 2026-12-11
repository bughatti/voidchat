----------------------------------------------------------------------
-- VoidChat trade board: the words that say what a post offers or asks for.
-- Sources (validation only, research_notes/City trade chat helper addons, 2026-11-29): Classic-era trade chat
-- habits, LFG Bulletin Board's and The Enchanter's published keyword lists, WoW Forever additions (Legionite,
-- Fel Crystal, "inv layer"). Our own words and rules; tuned on what the board sees in game.
--
-- A post is lower-cased and every non-letter/digit becomes a space, then padded with spaces, so a word matches
-- as " word " (no "port" inside "support"). Each service: key, label, group, and words (plain words or
-- phrases). A service can need a second word (need = a list: one of them must be in the post too), so "agi"
-- alone isn't an enchant but "agi" + "bracer" is.
----------------------------------------------------------------------
local _, ns = ...

local T = {}
ns.TradeData = T

-- The groups in the board's list, in this order. `forever` = shown on WoW Forever only.
T.GROUPS = {
    { key = "raid",      label = "Raid groups", forever = true },
    { key = "enchant",   label = "Enchants" },
    { key = "transmute", label = "Transmutes" },
    { key = "lockbox",   label = "Lockboxes" },
    { key = "travel",    label = "Portals & summons" },
    { key = "mage",      label = "Mage food & water" },
    { key = "craft",     label = "Crafting" },
    { key = "layer",     label = "Layer help" },
    { key = "boost",     label = "Boosts" },
    { key = "market",    label = "Buying & selling" },
}

-- Enchanting: "ench", "enchanter", ... plus a slot / stat word. Anything that says enchant but no slot we know
-- is "Enchanting (other)".
local ENCH = { "enchant", "enchants", "enchanter", "enchanting", "ench", "enchs", "chant", "chants", "enchanted" }
T.ENCH_WORDS = ENCH

-- Raid groups (WoW Forever only; Trade.Raids reads them, not the word loop below). Forever opened its first raids
-- on 2026-12-09: Onyxia's Lair, Hyjal Summit and Barrow Deeps, NOT Molten Core (add it here when it opens). Names
-- as the game's own data writes them: Map.csv 249 "Onyxia's Lair"; "Hyjal Summit" / "Barrow Deeps" in Forever's
-- item and spell text (no Map rows for those two in our data yet, so no raid sizes are shown: none are known).
-- words = what players write, longest first ("onyxia's lair" reads "onyxias lair" after the clean-up):
--   ony     the Classic-era short form for Onyxia (also VoidLFG's LFG-chat table).
--   hyjal   the raid's first word; also the Mount Hyjal ZONE and a summon / port destination (PLACES), so it
--           never counts next to zone words ("hyjal quests", "mount hyjal") or a travel word ("summon to hyjal").
--   barrow  "barrow deeps" / "barrow"; not "barrow den(s)" (world caves: Ban'ethil, Stormrage Barrow Dens).
--   bd      WEAK: counts only within two words of LF / LFM / LFG / need / a role ("lf tank bd", "bd lfm").
--           No dungeon uses it (Blackfathom Deeps = "bfd", Blackrock Depths = "brd").
--   "deeps" alone, "summit" alone and "mh" are NOT used: Blackfathom Deeps, Summit of Eternity (a Mount Hyjal
--   area) and main hand.
-- near = single words that, within two words `before` / `after` that alias, make it NOT the raid.
local HYJAL_ZONE = { "mount", "quest", "quests", "q", "elite", "elites", "daily", "dailies", "rep", "farm",
    "farming", "rare", "rares", "mobs", "zone" }
local RAIDS = {
    { key = "raid_ony", group = "raid", label = "Onyxia's Lair", raid = true,
        words = { "onyxias lair", "onyxia lair", "onyxia", "onys", "ony" },
        -- items, not the raid: [Onyxia Scale Cloak], [Onyxia Hide Backpack], [Onyxia Tooth Pendant],
        -- [Onyxia Blood Talisman], [Head of Onyxia] ("LFM onyxia, head HR" IS the raid: only "head of onyxia")
        near = { onyxia = { after = { "scale", "hide", "tooth", "blood" }, before = { "head" } } } },
    { key = "raid_hyjal", group = "raid", label = "Hyjal Summit", raid = true,
        words = { "hyjal summit", "hyjal" },
        near = { hyjal = { after = HYJAL_ZONE, before = HYJAL_ZONE } } },
    { key = "raid_barrow", group = "raid", label = "Barrow Deeps", raid = true,
        words = { "barrow deeps", "barrow deep", "barrow", "bd" }, weak = { bd = true },
        near = { barrow = { after = { "den", "dens" } } } },
}
T.RAIDS = RAIDS
-- LFM (a group wants players) vs LFG (a player wants a group), the same reading as VoidLFG's LFG board.
T.RAID_ROLES = { tank = "tank", tanks = "tank", mt = "tank", ot = "tank", heal = "heal", heals = "heal",
    healer = "heal", healers = "heal", healz = "heal", dps = "dps", dd = "dps", ranged = "dps", melee = "dps" }
T.RAID_LFG_AFTER_LF = { group = true, grp = true, raid = true, party = true }
-- words that make a post about a group when no LF word is there ("ony pug forming, /w for inv")
T.RAID_GROUP_WORDS = { raid = true, group = true, grp = true, pug = true, run = true, runs = true, inv = true,
    invite = true, spot = true, spots = true, sr = true, softres = true, gdkp = true, forming = true, pst = true }
-- a guild advert names raids too: not a group
T.RAID_RECRUIT = { recruit = true, recruiting = true, recruits = true, recruitment = true }
-- with a recruit word, these make it a guild advert even in an LFM post ("LFM for our raid team, guild recruiting")
T.RAID_GUILD = { guild = true, team = true, core = true, roster = true, apply = true, application = true,
    applications = true, progression = true, members = true, member = true, socials = true }
-- "LFM UBRS for ony attune": the raid named as a dungeon run's attunement goal is not a raid group. Dungeon short
-- forms as in VoidLFG's table (Forever/Data.lua).
T.RAID_ATTUNE = { attune = true, attunement = true, attunes = true, key = true, quest = true, q = true, chain = true }
T.RAID_DUNGEONS = { "ubrs", "lbrs", "brd", "upper blackrock", "lower blackrock", "blackrock depths",
    "blackrock spire", "jailbreak", "strat", "stratholme", "scholo", "scholomance", "dire maul", "dme", "dmw", "dmn" }
T.RAID_KEEP_MIN = 30    -- a raid LFM row goes 30 min after its last post (2 h is long for a group still forming)

-- Services. `words`: any one matches. `need`: if set, one of those must be in the post too. `group`.
T.SERVICES = {
    -- enchants by slot (the word that names the slot or the famous enchant)
    { key = "ench_weapon", group = "enchant", label = "Weapon enchants",
        words = { "crusader", "fiery", "lifestealing", "life stealing", "icy chill", "unholy weapon", "demonslaying",
            "spell power", "spellpower", "healing power", "mighty intellect", "mighty spirit", "agility weapon",
            "agi weapon", "agi wep", "15 agi", "wep", "weapon" },
        need = ENCH, solo = { "crusader", "fiery", "lifestealing", "icy chill", "unholy weapon", "demonslaying" } },
    { key = "ench_2h", group = "enchant", label = "Two-hand enchants",
        words = { "2h", "2 h", "two hand", "twohand", "2hander", "25 agi", "9 int 2h", "major intellect", "impact" }, solo = { "25 agi" },
        need = ENCH },
    { key = "ench_boots", group = "enchant", label = "Boot enchants",
        words = { "boots", "boot", "run speed", "minor speed", "speed boots", "feet", "speed" }, need = ENCH,
        solo = { "run speed", "minor speed", "move speed", "movement speed", "8 speed", "8 move speed", "speed enchant" } },
    { key = "ench_bracer", group = "enchant", label = "Bracer enchants",
        words = { "bracer", "bracers", "wrist", "wrists", "9 str", "healing bracer" }, need = ENCH },
    { key = "ench_chest", group = "enchant", label = "Chest enchants",
        words = { "chest", "100 hp", "100hp", "4 stats", "3 stats", "4stats", "3stats", "greater stats", "major health", "stats" }, need = ENCH },
    { key = "ench_gloves", group = "enchant", label = "Glove enchants",
        words = { "gloves", "glove", "hands", "riding skill", "7 agi gloves", "15 agi gloves", "haste" }, need = ENCH },
    { key = "ench_cloak", group = "enchant", label = "Cloak enchants",
        words = { "cloak", "cape", "back", "fire resist", "resistance cloak", "dodge" }, need = ENCH },
    { key = "ench_shield", group = "enchant", label = "Shield enchants",
        words = { "shield" }, need = ENCH },
    -- transmutes by product
    { key = "xm_arcanite", group = "transmute", label = "Arcanite",
        words = { "arcanite", "arc bar", "arc bars", "arcanite bar", "arcanite bars" } },
    { key = "xm_legionite", group = "transmute", label = "Legionite",
        words = { "legionite" } },
    { key = "xm_essence", group = "transmute", label = "Essences (water, air, life...)",
        words = { "undeath to water", "water to air", "air to fire", "fire to earth", "earth to life", "life to earth",
            "earth to water", "water to undeath", "u2w", "essence of water", "essence of air", "essence of fire",
            "essence of earth", "living essence" }, need = { "transmute", "xmute", "tmute", "trans", "xmutes",
            "transmutes", "u2w", "to water", "to air", "to fire", "to earth", "to life" } },
    { key = "xm_metal", group = "transmute", label = "Metals (truesilver, gold...)",
        words = { "truesilver", "iron to gold", "mithril to truesilver", "true silver" },
        need = { "transmute", "xmute", "tmute", "trans", "transmutes", "to gold", "to truesilver" } },
    { key = "xm_any", group = "transmute", label = "Transmutes (any)",
        words = { "transmute", "transmutes", "xmute", "xmutes", "tmute", "transmuting" } },
    -- lockboxes
    { key = "lockbox", group = "lockbox", label = "Lockboxes",
        words = { "lockbox", "lockboxes", "lock box", "lock boxes", "junkbox", "junkboxes", "junk box", "lockpick",
            "lockpicking", "lock pick", "lock picking", "pick lock", "picklock", "open boxes", "open your boxes",
            "box opening", "footlocker", "strongbox" } },
    -- travel: portals (mage) and summons (warlock)
    { key = "portal", group = "travel", label = "Portals",
        words = { "portal", "portals", "port", "ports", "teleport", "tp", "tps" } },
    { key = "summon", group = "travel", label = "Summons",
        words = { "summon", "summons", "summ", "sum", "summoning", "summ to", "summons to" } },
    -- mage food and water
    { key = "water", group = "mage", label = "Mage water & food",
        words = { "water", "mage water", "conjured", "mage food", "food and water", "food water", "manna",
            "mana biscuit" }, need = { "mage", "conjured", "food", "biscuit", "stacks", "stack", "wts", "selling", "free" },
        unless = { "to water", "undeath", "essence", "water to", "breathing" } },
    -- crafting (who can make it, or who needs it made)
    { key = "craft_bs", group = "craft", label = "Blacksmithing",
        words = { "blacksmith", "blacksmithing", "bs", "smith", "smithing" } },
    { key = "craft_lw", group = "craft", label = "Leatherworking",
        words = { "leatherworker", "leatherworking", "lw", "leather worker" } },
    { key = "craft_tailor", group = "craft", label = "Tailoring",
        words = { "tailor", "tailoring", "mooncloth", "bag", "bags" }, need = { "craft", "crafting", "make", "tailor",
            "tailoring", "mooncloth", "lf", "lfw", "wtb", "wts", "your mats", "ur mats", "tips", "slot", "slots" } },
    { key = "craft_eng", group = "craft", label = "Engineering",
        words = { "engineer", "engineering", "engi", "eng", "fel crystal" } },
    { key = "craft_alch", group = "craft", label = "Alchemy (potions, flasks)",
        words = { "alchemist", "alchemy", "alch", "flask", "flasks" },
        -- a recipe link "[Alchemy: Transmute: Arcanite]" names the profession: that post is a transmute (seen 11-29)
        unless = { "transmute", "xmute", "tmute", "arcanite", "legionite" } },
    { key = "craft_any", group = "craft", label = "Crafting (other)",
        words = { "crafter", "crafting", "can craft", "craft", "lfw", "your mats", "ur mats", "my mats" } },
    -- layer help (Forever)
    { key = "layer", group = "layer", label = "Layer invites",
        words = { "layer", "layers", "inv layer", "layer inv", "lf layer", "layer swap", "layer hop" } },
    -- boosts and carries
    { key = "boost", group = "boost", label = "Boosts",
        words = { "boost", "boosts", "boosting", "carry", "carries", "cleave", "cleaves" } },
    -- generic market: only when no service above matched
    { key = "wts", group = "market", label = "Selling", words = { "wts", "selling", "sell", "for sale" }, market = true },
    { key = "wtb", group = "market", label = "Buying", words = { "wtb", "buying", "buy", "want to buy" }, market = true },
}
-- the raids are services of the "raid" group too (the board lists them; the word loop skips `raid` entries)
for i = #RAIDS, 1, -1 do table.insert(T.SERVICES, 1, RAIDS[i]) end

-- Asking for it (LF / WTB) vs offering it (WTS / LFW / "doing"). Checked as words.
T.ASK = { "lf", "lfm", "looking for", "wtb", "buying", "need", "anyone", "any", "who can", "can someone", "inv", "pls", "plz",
    "can anyone", "seeking", "in need of", "want", "pst if you can", "anybody" }
T.OFFER = { "wts", "selling", "lfw", "doing", "offering", "can do", "have", "making", "free", "tips", "tip",
    "your mats", "ur mats", "pst", "whisper me", "w me", "/w me", "open", "available", "cheap", "fast", "spam",
    "taking", "accepting", "providing" }

-- Destinations for portals and summons: what people write -> the place.
T.PLACES = {
    { "Orgrimmar", { "org", "orgrimmar", "orgri", "og" } },
    { "Undercity", { "uc", "undercity" } },
    { "Thunder Bluff", { "tb", "thunder bluff", "thunderbluff" } },
    { "Stormwind", { "sw", "stormwind" } },
    { "Ironforge", { "if", "ironforge" } },
    { "Darnassus", { "darn", "darnassus", "darna" } },
    { "Theramore", { "theramore" } },
    { "Stonard", { "stonard" } },
    { "Booty Bay", { "bb", "booty bay", "bootybay" } },
    { "Gadgetzan", { "gadgetzan", "gadget", "tanaris" } },
    { "Winterspring", { "winterspring", "ws", "everlook" } },
    { "Silithus", { "silithus", "cenarion hold" } },
    { "Hyjal", { "hyjal" } },
    { "Moonglade", { "moonglade" } },
    { "Blackrock Mountain", { "brm", "blackrock", "brd", "ubrs", "lbrs", "mc" } },
    { "Stratholme", { "strat", "stratholme" } },
    { "Scholomance", { "scholo", "scholomance" } },
    { "Dire Maul", { "dm", "dire maul", "diremaul" } },
    { "Zul'Gurub", { "zg", "zul gurub", "zulgurub" } },
    { "Ahn'Qiraj", { "aq", "aq20", "aq40" } },
    { "Darkshore", { "darkshore" } },
    { "Ashenvale", { "ashenvale" } },
    { "Duskwood", { "duskwood" } },
    { "Stranglethorn", { "stv", "stranglethorn" } },
    { "Tarren Mill", { "tarren mill", "tm" } },
    { "Darkspear Islands", { "darkspear", "merchant coast" } },
}

-- Where in town the poster says they are: the words after these, cut at the next stop word.
T.WHERE_LEAD = { "at the", "at", "by the", "by", "near the", "near", "in front of", "outside", "inside", "next to",
    "on top of", "in the", "in" }
T.WHERE_SPOTS = { "bank", "ah", "auction house", "auctioneer", "mailbox", "mail box", "flight master", "fp",
    "zeppelin", "zep", "zepp", "inn", "valley of strength", "valley of honor", "valley of wisdom", "valley of spirits",
    "drag", "the drag", "cleft of shadow", "trade district", "cathedral", "dwarven district", "military ward",
    "magic quarter", "rogues quarter", "war quarter", "craftsmen terrace", "tradesmen terrace", "high rise",
    "elder rise", "hunter rise", "spirit rise", "portal", "fountain", "gate", "gates", "front gate", "entrance",
    "sw gate", "org gate", "keep", "throne", "mage tower", "forge" }

-- Gold sellers and site spam: never on the board.
T.SPAM = { "www", "com", "cheap gold", "gold for sale", "g4g", "level 60 boost", "powerleveling", "power leveling",
    "discount", "coupon", "usd", "paypal", "deliver", "delivery", "fast delivery", "safe", "code", "%", "$" }
T.SPAM_HITS = 2    -- this many spam words = spam

-- Channels the board reads: the city and world ones (by base name), and any numbered custom channel.
T.CHANNELS = { trade = true, general = true, lookingforgroup = true, services = true, world = true, lfg = true,
    localdefense = false, worlddefense = false, guildrecruitment = false, newcomerchat = false }

-- How long a row stays: a post older than this with no repost is dropped (minutes). Long on purpose: the point
-- is to still find who offered Arcanite an hour ago (the research: every board forgets within 2.5-20 minutes).
T.KEEP_MIN = 120
T.MAX_POSTS = 3000      -- every readable post kept for search, this session
