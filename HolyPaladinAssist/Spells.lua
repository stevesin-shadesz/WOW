local ADDON, ns = ...

-- Holy Paladin cooldowns to track.
--   key       : stable id used in saved variables
--   ids       : spell IDs; the first one the player knows is used
--   replaces  : hide this other entry when this one is known (talent swaps)
--   default   : shown by default
--   group     : "major" (throughput / raid CDs), "defensive", "utility"
-- Spells you have not talented are hidden automatically.
ns.SPELLS = {
    -- Major throughput / raid cooldowns
    { key = "avengingcrusader", ids = { 216331 },  group = "major", default = true, replaces = "avengingwrath" },
    { key = "avengingwrath",    ids = { 31884 },   group = "major", default = true },
    { key = "auramastery",      ids = { 31821 },   group = "major", default = true },
    { key = "divinetoll",       ids = { 375576 },  group = "major", default = true },
    { key = "tyrsdeliverance",  ids = { 200652 },  group = "major", default = true },
    { key = "daybreak",         ids = { 414170 },  group = "major", default = true },
    { key = "divinefavor",      ids = { 210294 },  group = "major", default = true },
    { key = "handofdivinity",   ids = { 414273 },  group = "major", default = true },
    { key = "beaconofvirtue",   ids = { 200025 },  group = "major", default = true },
    { key = "blessingseasons",  ids = { 388007, 388010, 388011, 388013 }, group = "major", default = true },
    { key = "barrieroffaith",   ids = { 148039 },  group = "major", default = false },
    { key = "lightshammer",     ids = { 114158 },  group = "major", default = false },
    { key = "holyprism",        ids = { 114165 },  group = "major", default = false },
    { key = "holyshock",        ids = { 20473 },   group = "major", default = false },

    -- Externals / defensives
    { key = "layonhands",       ids = { 633 },     group = "defensive", default = true },
    { key = "sacrifice",        ids = { 6940 },    group = "defensive", default = true },
    { key = "protection",       ids = { 1022 },    group = "defensive", default = true },
    { key = "divineshield",     ids = { 642 },     group = "defensive", default = true },
    { key = "divineprotection", ids = { 498 },     group = "defensive", default = true },
    { key = "freedom",          ids = { 1044 },    group = "defensive", default = false },

    -- Utility
    { key = "hammerofjustice",  ids = { 853 },     group = "utility", default = false },
    { key = "blindinglight",    ids = { 115750 },  group = "utility", default = false },
    { key = "rebuke",           ids = { 96231 },   group = "utility", default = false },
    { key = "cleanse",          ids = { 4987 },    group = "utility", default = false },
}

ns.HOLY_SPEC_ID = 65
