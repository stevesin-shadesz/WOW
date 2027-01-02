-- generated from MaxDps_DemonHunter/Specialization/Havoc.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("DemonHunter", "Havoc", function(...)
local _, addonTable = ...
local DemonHunter = addonTable.DemonHunter
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Havoc Demon Hunter for MaxDps_DemonHunter (Midnight) - modified module.
     Built from the Icy Veins Havoc guide (patch 12.1.7, both hero trees) and three +23/+24 Mythic+ logs of
     top Aldrachi Reaver Havoc players.

     * The hero tree is picked from your talents: Aldrachi Reaver or Fel-Scarred (force one with
       /run MaxDps.HavocBuild("reaver") / ("felscarred") / () for auto).
     * Main icon: the opener, then the single target (1-2 targets) or AoE (3+ targets) priority.
       Cooldowns are only suggested when the GAME says they're ready; spenders only with enough Fury.
     * Aldrachi Reaver single target: The Hunt > Metamorphosis (Eye Beam and Blade Dance both on cooldown) >
       Vengeful Retreat (Exergy) > Reaver's Glaive > Chaos Strike while Rending Strike is up (Reaver's Mark
       first - what the top players do after every Reaver's Glaive) > Eye Beam (not inside Essence Break) >
       Essence Break > Death Sweep / Blade Dance > Annihilation / Chaos Strike > Felblade > Immolation Aura > Fel Rush.
     * Aldrachi Reaver AoE: Metamorphosis > The Hunt > Vengeful Retreat > Reaver's Glaive > Chaos Strike with
       Rending Strike > Death Sweep inside Essence Break > Eye Beam > Essence Break > Death Sweep / Blade Dance >
       Annihilation / Chaos Strike > Immolation Aura > Felblade > Fel Rush.
     * Fel-Scarred (single target and AoE): Vengeful Retreat > Metamorphosis > The Hunt (held while Metamorphosis
       is ready, so it empowers Abyssal Gaze) > Immolation Aura at 2 charges > Death Sweep inside Essence Break or
       with Demonsurge > Annihilation with Demonsurge > Eye Beam / Abyssal Gaze > Essence Break > Death Sweep /
       Blade Dance > Consuming Fire with Demonsurge > Annihilation / Chaos Strike > Immolation Aura / Consuming Fire >
       Felblade > Fel Rush. AoE: Immolation Aura / Consuming Fire comes before Annihilation / Chaos Strike.
       AoE: Immolation Aura charges are spent before Metamorphosis (it gives them back).
     * Vengeful Retreat is only used in the opener, right before Metamorphosis; Fel Rush is OFF (they move you). With VENGEFUL_RETREAT = true, Vengeful Retreat is
       suggested right before Metamorphosis and otherwise on cooldown, unless Metamorphosis is back within VR_HOLD seconds.
     * Throw Glaive is never suggested (the top players never press it - the logged Throw Glaives are procs).
     * Openers: the guide's openers for each hero tree (single target or AoE), step by step; a step that
       isn't ready is skipped.
     * Procs in combat: if the icon misses Rending Strike / Glaive Flurry / Demonsurge, put them in Blizzard's
       Cooldown Manager (Tracked Buffs). The file also tracks them from your casts.

     Commands: /run MaxDps.HavocTargets(n) (nil = auto)   /run MaxDps.HavocDummyMode()   /run MaxDps.HavocDebug()
               /run MaxDps.HavocBoss(true|false|nil)   /run MaxDps.HavocEncounter()   /run MaxDps.HavocBuild(name)
]]

local CFG = {
    AOE_TARGETS          = 3,    -- AoE priority at this many targets or more
    BUILD                = nil,  -- nil = from your talents; "reaver" or "felscarred" forces one
    EB_DURATION          = 6,    -- Essence Break debuff length (4s + 2s from the tier set; 6s in the logs)
    VR_HOLD              = 5,    -- save Vengeful Retreat for Metamorphosis when it's back within this many seconds
    VENGEFUL_RETREAT     = false, -- true: suggest Vengeful Retreat (it moves you backwards)
    OPENER_VR            = true,  -- opener: Vengeful Retreat right before Metamorphosis (even with VENGEFUL_RETREAT off)
    FEL_RUSH             = false, -- true: suggest Fel Rush when nothing else is ready (it moves you forwards)
    SURGE_TIME_META      = 20,   -- Fel-Scarred: Demonsurge from Metamorphosis lasts this long (backup timer)
    SURGE_TIME_DEMONIC   = 10,   -- Fel-Scarred: Demonsurge from Eye Beam (Demonic) lasts this long (backup timer)
    RG_BUFF_TIME         = 20,   -- Rending Strike / Glaive Flurry backup timer after Reaver's Glaive
    OPENER               = true, -- play the opener at the start of each fight
    OPENER_MAX           = 18,   -- the opener ends this many seconds into combat at the latest
    RANGE_SPELL          = "Disrupt", -- enemies must be in range of this spell to count (10 yd)
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.3,  -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_BOSS           = nil,  -- true / false forces boss or trash; resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when the priority changes (and at the start of each fight)
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.HavocEncounter()
--   aoeAt = n        : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
local ENCOUNTERS = {
}

local NAMES = {
    TheHunt = "The Hunt", Metamorphosis = "Metamorphosis", EyeBeam = "Eye Beam", EssenceBreak = "Essence Break",
    BladeDance = "Blade Dance", ChaosStrike = "Chaos Strike", Felblade = "Felblade", ImmolationAura = "Immolation Aura",
    VengefulRetreat = "Vengeful Retreat", FelRush = "Fel Rush", ReaversGlaive = "Reaver's Glaive",
    ThrowGlaive = "Throw Glaive",
}
local FALLBACK_ID = {
    TheHunt = 370965, Metamorphosis = 191427, EyeBeam = 198013, EssenceBreak = 258860, BladeDance = 188499,
    ChaosStrike = 162794, Felblade = 232893, ImmolationAura = 258920, VengefulRetreat = 198793, FelRush = 195072,
    ReaversGlaive = 442294, ThrowGlaive = 185123,
}
-- what each cast counts as (the Metamorphosis / Fel-Scarred versions count as the normal spell)
local CAST_KEY = {
    ["The Hunt"] = "TheHunt", ["Metamorphosis"] = "Metamorphosis", ["Eye Beam"] = "EyeBeam", ["Abyssal Gaze"] = "EyeBeam",
    ["Essence Break"] = "EssenceBreak", ["Blade Dance"] = "BladeDance", ["Death Sweep"] = "BladeDance",
    ["Chaos Strike"] = "ChaosStrike", ["Annihilation"] = "ChaosStrike", ["Felblade"] = "Felblade",
    ["Immolation Aura"] = "ImmolationAura", ["Consuming Fire"] = "ImmolationAura",
    ["Vengeful Retreat"] = "VengefulRetreat", ["Fel Rush"] = "FelRush", ["Reaver's Glaive"] = "ReaversGlaive",
}
local DEATH_SWEEP, ANNIHILATION = 210152, 201427
-- hero tree talents (IsPlayerSpell): Art of the Glaive = Aldrachi Reaver, Demonsurge = Fel-Scarred
local HERO = { ArtOfTheGlaive = 442290, Demonsurge = 452402 }
-- buffs by spell ID (from the logs)
local AURA_ID = { RendingStrike = 442442, GlaiveFlurry = 442435, Metamorphosis = 162264 }
local AURAS = {
    RendingStrike = "Rending Strike", GlaiveFlurry = "Glaive Flurry", Metamorphosis = "Metamorphosis",
    Demonsurge = "Demonsurge",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Metamorphosis"] = true, ["The Hunt"] = true, ["Eye Beam"] = true, ["Essence Break"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { TheHunt = true, Metamorphosis = true, EyeBeam = true, EssenceBreak = true, BladeDance = true,
                    Felblade = true, ImmolationAura = true, VengefulRetreat = true, FelRush = true }

local GetItemCooldown = C_Item.GetItemCooldown
local usedTrinkets = {}

---------------------------------------------------------------------------
-- secret-safe helpers
---------------------------------------------------------------------------
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function num(v) if type(v) == "number" and not isSecret(v) then return v end end
local function str(v) if type(v) == "string" and not isSecret(v) then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
local function safe(f, ...)
    local ok, a = pcall(f, ...)
    if ok then return a end
end
-- messages go to the chat tab named "DPS" (any letter case); without that tab, MaxDps's normal chat line
local function dpsChatFrame()
    local n = tonumber(NUM_CHAT_WINDOWS) or 10
    for i = 1, n do
        local ok, name = pcall(GetChatWindowInfo, i)
        local frame = _G["ChatFrame" .. i]
        if ok and type(name) == "string" and name:lower() == "dps" and frame and frame.AddMessage then
            return frame
        end
    end
end
local function out(msg)
    local frame = dpsChatFrame()
    if frame then
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99HavocRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99HavocRot|r " .. msg, "info")
    end
end


local function idOf(key)
    local info = safe(C_Spell.GetSpellInfo, NAMES[key])
    return (info and num(info.spellID)) or FALLBACK_ID[key]
end
local function known(id)
    return id and (safe(IsSpellKnownOrOverridesKnown, id) == true or safe(IsPlayerSpell, id) == true) or false
end

---------------------------------------------------------------------------
-- buffs: real aura API when readable, else Blizzard's Cooldown Manager icons
---------------------------------------------------------------------------
local function viewerBuffActive(name)
    local cv = C_CooldownViewer
    if not (cv and cv.GetCooldownViewerCooldownInfo) then return nil end
    for _, vname in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[vname]
        local pool = viewer and viewer.itemFramePool
        if pool and pool.EnumerateActive then
            for item in pool:EnumerateActive() do
                local cid = item.GetCooldownID and num(safe(item.GetCooldownID, item))
                local info = cid and safe(cv.GetCooldownViewerCooldownInfo, cid)
                local sid = info and (num(info.overrideSpellID) or num(info.spellID))
                if sid and str(C_Spell.GetSpellName(sid)) == name and bool(item.isActive) == true then
                    return true
                end
            end
        end
    end
    return false
end
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for HavocDebug)
local function viewerTrackedNames()
    local cv, names = C_CooldownViewer, {}
    if not (cv and cv.GetCooldownViewerCooldownInfo) then return names end
    for _, vname in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[vname]
        local pool = viewer and viewer.itemFramePool
        if pool and pool.EnumerateActive then
            for item in pool:EnumerateActive() do
                local cid = item.GetCooldownID and num(safe(item.GetCooldownID, item))
                local info = cid and safe(cv.GetCooldownViewerCooldownInfo, cid)
                local sid = info and (num(info.overrideSpellID) or num(info.spellID))
                local n = sid and str(C_Spell.GetSpellName(sid))
                if n then names[#names + 1] = n .. (bool(item.isActive) == true and "(on)" or "") end
            end
        end
    end
    return names
end

-- any active Cooldown Manager buff whose name contains this text
local function viewerBuffMatching(text)
    local cv = C_CooldownViewer
    if not (cv and cv.GetCooldownViewerCooldownInfo) then return false end
    for _, vname in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[vname]
        local pool = viewer and viewer.itemFramePool
        if pool and pool.EnumerateActive then
            for item in pool:EnumerateActive() do
                local cid = item.GetCooldownID and num(safe(item.GetCooldownID, item))
                local info = cid and safe(cv.GetCooldownViewerCooldownInfo, cid)
                local sid = info and (num(info.overrideSpellID) or num(info.spellID))
                local n = sid and str(C_Spell.GetSpellName(sid))
                if n and n:find(text) and bool(item.isActive) == true then return true, n end
            end
        end
    end
    return false
end


-- returns up (true/false), stacks (number or nil)
local function buff(key)
    local name = AURAS[key]
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if a ~= nil and not isSecret(a) then return true, num(a.applications) end
    if a == nil and not InCombatLockdown() then return false, 0 end
    return viewerBuffActive(name) == true, nil
end

-- buff by spell ID: up (true/false/nil = unreadable), stacks (number or nil)
local function auraByID(key)
    local id = AURA_ID[key]
    if id and C_UnitAuras.GetPlayerAuraBySpellID then
        local a = safe(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if a ~= nil and not isSecret(a) then return true, num(a.applications) end
        if a == nil and not InCombatLockdown() then return false, 0 end
    end
    return nil, nil
end
-- buff from any source: spell ID, then name, then the Cooldown Manager
local function buffUp(key)
    local up, stacks = auraByID(key)
    if up ~= nil then return up, stacks end
    do
        local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", AURAS[key], "HELPFUL")
        if a ~= nil and not isSecret(a) then return true, num(a.applications) end
        if a == nil and not InCombatLockdown() then return false, 0 end
    end
    return viewerBuffActive(AURAS[key]) == true, nil
end
-- the game's proc glow on a spell (Reaver's Glaive)
local function overlayed(id)
    if not id then return false end
    local o = C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed
    if o then
        local v = bool(safe(o, id))
        if v ~= nil then return v end
    end
    if IsSpellOverlayed then return bool(safe(IsSpellOverlayed, id)) == true end
    return false
end

---------------------------------------------------------------------------
-- cast tracking: opener steps, Essence Break / Reaver's Glaive / Demonsurge timers, encounters, combat start
---------------------------------------------------------------------------
-- openers from the guide (a key can appear more than once: step n is done after the n-th cast)
local OPENERS = {
    reaver = {
        st  = { "ImmolationAura", "TheHunt", "ReaversGlaive", "EyeBeam", "EssenceBreak", "BladeDance", "ChaosStrike",
                "BladeDance", "VengefulRetreat", "Metamorphosis", "EyeBeam" },
        aoe = { "ImmolationAura", "TheHunt", "ReaversGlaive", "EyeBeam", "ChaosStrike", "EssenceBreak", "BladeDance",
                "BladeDance", "VengefulRetreat", "Metamorphosis", "EyeBeam", "BladeDance", "BladeDance" },
    },
    felscarred = {
        st  = { "ImmolationAura", "Felblade", "ImmolationAura", "EyeBeam", "TheHunt", "EssenceBreak", "BladeDance",
                "BladeDance", "ChaosStrike", "VengefulRetreat", "Metamorphosis", "BladeDance", "ChaosStrike",
                "ImmolationAura" },
        aoe = { "ImmolationAura", "Felblade", "ImmolationAura", "EyeBeam", "TheHunt", "ChaosStrike", "EssenceBreak",
                "BladeDance", "BladeDance", "VengefulRetreat", "Metamorphosis", "BladeDance", "ImmolationAura",
                "ChaosStrike" },
    },
}
local castCount, combatStart = {}, nil
local ebUntil, rendingUntil, flurryUntil = 0, 0, 0
local surge = {}            -- Fel-Scarred Demonsurge: key -> until
local lastAnnounced
local encName, encID
local inEncounter = false
local castWatch = CreateFrame("Frame")
castWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
castWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
castWatch:RegisterEvent("ENCOUNTER_START")
castWatch:RegisterEvent("ENCOUNTER_END")
castWatch:SetScript("OnEvent", function(_, event, a1, a2, sid)
    local now = GetTime()
    if event == "ENCOUNTER_START" then
        encID, encName = num(a1), str(a2)
        inEncounter = true
        lastAnnounced = nil
        return
    elseif event == "ENCOUNTER_END" then
        encID, encName = nil, nil
        inEncounter = false
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        combatStart = now
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        lastAnnounced = nil
        wipe(castCount)
        wipe(surge)
        combatStart = nil
        ebUntil, rendingUntil, flurryUntil = 0, 0, 0
        if inEncounter and bool(UnitExists("boss1")) ~= true then
            inEncounter, encID, encName = false, nil, nil
        end
        if CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_TARGETS then
            CFG.FORCE_TARGETS = nil
            out("combat ended - target count back to auto")
        end
        if CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_BOSS ~= nil then
            CFG.FORCE_BOSS = nil
            out("combat ended - boss mode back to auto")
        end
        return
    end
    sid = num(sid)
    local name = sid and str(C_Spell.GetSpellName(sid))
    local key = name and CAST_KEY[name]
    if not key then return end
    castCount[key] = (castCount[key] or 0) + 1
    if key == "EssenceBreak" then
        ebUntil = now + CFG.EB_DURATION
    elseif key == "ReaversGlaive" then
        rendingUntil, flurryUntil = now + CFG.RG_BUFF_TIME, now + CFG.RG_BUFF_TIME
    elseif key == "ChaosStrike" then
        rendingUntil = 0
        surge.ChaosStrike = nil
    elseif key == "BladeDance" then
        flurryUntil = 0
        surge.BladeDance = nil
    elseif key == "Metamorphosis" then
        -- Fel-Scarred: Metamorphosis empowers Death Sweep, Annihilation, Abyssal Gaze and Consuming Fire
        local t = now + CFG.SURGE_TIME_META
        surge.BladeDance, surge.ChaosStrike, surge.EyeBeam, surge.ImmolationAura = t, t, t, t
    elseif key == "EyeBeam" then
        surge.EyeBeam = nil
        -- Demonic from Eye Beam / Abyssal Gaze: a new Death Sweep and Annihilation Demonsurge
        local t = math.max(now + CFG.SURGE_TIME_DEMONIC, surge.BladeDance or 0)
        surge.BladeDance, surge.ChaosStrike = t, math.max(now + CFG.SURGE_TIME_DEMONIC, surge.ChaosStrike or 0)
    elseif key == "ImmolationAura" then
        surge.ImmolationAura = nil
    end
end)

-- your debuff on the target: seconds left (0 = missing) and where that came from
local function targetDebuff(name, backupUntil, now)
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "target", name, "HARMFUL|PLAYER")
    if not isSecret(a) then
        if a ~= nil then
            local exp = num(a.expirationTime)
            if exp then return (exp == 0 and 999 or math.max(0, exp - now)), "target" end
        elseif not InCombatLockdown() then
            return 0, "target"
        end
    end
    return math.max(0, backupUntil - now), "your casts"
end

-- hero tree from talents: "reaver" or "felscarred"
local function heroBuild()
    if CFG.BUILD == "reaver" or CFG.BUILD == "felscarred" then return CFG.BUILD, "forced" end
    local ct = C_ClassTalents
    local sub = ct and ct.GetActiveHeroTalentSpec and num(safe(ct.GetActiveHeroTalentSpec))
    if sub and C_Traits and C_Traits.GetSubTreeInfo and ct.GetActiveConfigID then
        local cfg = num(safe(ct.GetActiveConfigID))
        local info = cfg and safe(C_Traits.GetSubTreeInfo, cfg, sub)
        local n = info and str(info.name)
        if n then
            n = n:lower()
            if n:find("aldrachi") then return "reaver", "hero talents" end
            if n:find("fel") and n:find("scarred") then return "felscarred", "hero talents" end
        end
    end
    if safe(IsPlayerSpell, HERO.Demonsurge) == true then return "felscarred", "Demonsurge talent" end
    if safe(IsPlayerSpell, HERO.ArtOfTheGlaive) == true then return "reaver", "Art of the Glaive talent" end
    if known(FALLBACK_ID.ReaversGlaive) then return "reaver", "Reaver's Glaive known" end
    return "reaver", "default (no hero tree found)"
end

---------------------------------------------------------------------------
-- cooldowns straight from the game. nil = the game hides it (then it is NOT suggested)
---------------------------------------------------------------------------
local function remainsNow(id, now)
    -- returns: seconds left (0 = ready, 999 = on cooldown, time unknown) or nil (no idea), and how it knows
    local ch = safe(C_Spell.GetSpellCharges, id)
    if ch then
        local cur, mx = num(ch.currentCharges), num(ch.maxCharges)
        if cur and mx and mx > 1 then
            if cur >= 1 then return 0, "charges" end
            local s0, d0 = num(ch.cooldownStartTime), num(ch.cooldownDuration)
            if s0 and d0 then return (s0 > 0) and math.max(0, s0 + d0 - now) or 0, "charges" end
        end
    end
    local c = safe(C_Spell.GetSpellCooldown, id)
    if c then
        if bool(c.isEnabled) == false then return 999, "waiting to start" end
        local s0, d0 = num(c.startTime), num(c.duration)
        if s0 and d0 then
            if s0 <= 0 or d0 <= 1.5 then return 0, "cooldown time" end
            return math.max(0, s0 + d0 - now), "cooldown time"
        end
        -- exact time hidden: the game may still say whether it's on cooldown
        if bool(c.isOnGCD) == true then return 0, "only the GCD" end
        local active = bool(c.isActive)
        if active == false then return 0, "not active" end
        if active == true then return 999, "on cooldown (time hidden)" end
    end
    return nil, "hidden"
end


---------------------------------------------------------------------------
-- target counting (nameplates, range, in combat, damaged; dummies always count)
---------------------------------------------------------------------------
local countHistory, unitLog, plateUnits = {}, {}, {}
local deathPending, lastDeadCount = false, 0   -- mob deaths: skip the smoothing window
local plateWatch = CreateFrame("Frame")
plateWatch:RegisterEvent("NAME_PLATE_UNIT_ADDED")
plateWatch:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
plateWatch:SetScript("OnEvent", function(_, event, unit)
    local u = str(unit)
    if u then plateUnits[u] = (event == "NAME_PLATE_UNIT_ADDED") or nil end
    if u and event == "NAME_PLATE_UNIT_REMOVED" then
        -- the plate of a mob that just died: drop the target count right away (see rawCountTargets)
        local hp = num(UnitHealth(u))
        if bool(UnitIsDead(u)) == true or (hp ~= nil and hp <= 0) then deathPending = true end
    end
end)

local function smoothCount(n, now)
    countHistory[#countHistory + 1] = { t = now, n = n }
    local best, keep = n, {}
    for _, e in ipairs(countHistory) do
        if now - e.t <= CFG.COUNT_SMOOTH then
            keep[#keep + 1] = e
            if e.n > best then best = e.n end
        end
    end
    countHistory = keep
    return best
end

local function rawCountTargets()
    if CFG.FORCE_TARGETS then return CFG.FORCE_TARGETS end
    wipe(unitLog)
    local units = {}
    for u in pairs(plateUnits) do units[u] = true end
    local plates = (C_NamePlate and C_NamePlate.GetNamePlates and safe(C_NamePlate.GetNamePlates)) or {}
    for _, plate in ipairs(plates) do
        local u = str(plate.namePlateUnitToken)
        if u then units[u] = true end
    end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if bool(UnitExists(u)) == true then units[u] = true end
    end
    local n, bosses = 0, 0
    local deadN = 0
    for u in pairs(units) do
        if bool(UnitExists(u)) ~= false then
            local attackable = bool(UnitCanAttack("player", u))
            local dead = bool(UnitIsDead(u))
            local inRange = C_Spell.IsSpellInRange and bool(safe(C_Spell.IsSpellInRange, CFG.RANGE_SPELL, u))
            local fighting = bool(UnitAffectingCombat(u))
            local isTarget = bool(UnitIsUnit(u, "target")) == true
            local uname = str(UnitName(u))
            local dummy = uname and uname:find("Dummy") ~= nil
            local engaged = dummy or not (CFG.REQUIRE_IN_COMBAT and fighting == false and not isTarget)
            local hp, hpMax = num(UnitHealth(u)), num(UnitHealthMax(u))
            if hp and hp <= 0 then dead = true end
            if CFG.COUNT_ONLY_DAMAGED and not dummy and not isTarget and hp and hpMax and hpMax > 0 and hp >= hpMax and fighting ~= true then
                engaged = false
            end
            local counted = attackable ~= false and dead ~= true and inRange ~= false and engaged
            if dead == true and attackable ~= false then deadN = deadN + 1 end
            if counted then n = n + 1 end
            unitLog[#unitLog + 1] = string.format("%s %s: counted=%s inCombat=%s inRange=%s hp=%s/%s",
                u, uname or "?", tostring(counted), tostring(fighting), tostring(inRange), tostring(hp), tostring(hpMax))
        end
    end
    for i = 1, 8 do
        -- friendly boss frames (e.g. Avatar of Sethraliss, a boss you heal) don't count as targets
        local bu = "boss" .. i
        if bool(UnitExists(bu)) == true and bool(UnitCanAttack("player", bu)) ~= false then bosses = bosses + 1 end
    end
    -- a counted mob just died: the count drops now instead of waiting out COUNT_SMOOTH
    if deathPending or deadN > lastDeadCount then
        wipe(countHistory)
    end
    deathPending, lastDeadCount = false, deadN
    return smoothCount(math.max(n, bosses, 1), GetTime())
end

-- Manual single-target / AoE toggle for trash pulls (macro: /run MaxDps.ToggleMode() )
--   click: flips to the opposite of what the rotation is doing now - single target when it's on AoE
--          (AUTO_AOE_AT+ targets), AoE when it's on single target; click again (or shift-click) for automatic.
--   The forced mode clears when combat ends, so every pull starts automatic.
--   Forced AoE treats the fight as at least FORCED_AOE_COUNT targets (more if more are counted).
--   Boss fights never use the toggle: pressing it during one does nothing, and a boss fight starting
--   clears any forced mode, so the automatic count and the boss / per-boss rules always apply.
local AUTO_AOE_AT = CFG.AOE_TARGETS
local FORCED_AOE_COUNT = CFG.AOE_TARGETS
local toggleCtx
-- boss encounters from the game's ENCOUNTER_START / ENCOUNTER_END events
local toggleEnc = false
do
    local w = CreateFrame("Frame")
    w:RegisterEvent("ENCOUNTER_START")
    w:RegisterEvent("ENCOUNTER_END")
    w:RegisterEvent("PLAYER_REGEN_ENABLED")
    w:SetScript("OnEvent", function(_, event)
        if event == "ENCOUNTER_START" then toggleEnc = true
        elseif event == "ENCOUNTER_END" then toggleEnc = false
        elseif bool(safe(UnitExists, "boss1")) ~= true then toggleEnc = false end
    end)
end
-- returns true/false and why
local function toggleBossFight()
    if CFG.FORCE_BOSS ~= nil then return CFG.FORCE_BOSS, "boss mode forced" end
    if toggleEnc then return true, "boss encounter in progress" end
    for i = 1, 8 do
        if bool(safe(UnitExists, "boss" .. i)) == true then
            return true, "boss frame up: " .. (str(safe(UnitName, "boss" .. i)) or ("boss" .. i))
        end
    end
    local tName = str(safe(UnitName, "target"))
    local isDummy = tName and (tName:find("Dummy") or tName:find("Golem")) and true or false
    if not isDummy and bool(safe(UnitAffectingCombat, "target")) == true then
        if str(safe(UnitClassification, "target")) == "worldboss" then return true, "target is a boss: " .. (tName or "?") end
        if bool(safe(UnitIsBossMob, "target")) == true then return true, "target is a boss: " .. (tName or "?") end
    end
    return false, "trash"
end
local function countTargets()
    MaxDps.ToggleCtx = toggleCtx                  -- the active spec answers the macro
    local m = MaxDps.ForceMode
    if m and toggleBossFight() then               -- toggle is for trash only: a boss fight clears it
        m = nil
        if toggleCtx and toggleCtx.bossClear then toggleCtx.bossClear() end
    end
    if m == "st" then return 1, 1 end
    local t, sure = rawCountTargets()
    t = t or 0
    sure = sure or t
    if m == "aoe" then
        if t < FORCED_AOE_COUNT then t = FORCED_AOE_COUNT end
        if sure < FORCED_AOE_COUNT then sure = FORCED_AOE_COUNT end
    end
    return t, sure
end
-- toggle messages go only to the chat tab named TOGGLE_CHAT_TAB (any letter case); without that tab,
-- they fall back to the normal MaxDps chat line
local TOGGLE_CHAT_TAB = "DPS"
local TOGGLE_SCREEN_TEXT = true   -- false: no yellow on-screen text, DPS tab only
local function toggleChatFrame()
    local n = tonumber(NUM_CHAT_WINDOWS) or 10
    for i = 1, n do
        local ok, name = pcall(GetChatWindowInfo, i)
        local frame = _G["ChatFrame" .. i]
        if ok and type(name) == "string" and name:lower() == TOGGLE_CHAT_TAB:lower() and frame and frame.AddMessage then
            return frame
        end
    end
end
-- yellow on-screen text in our own frame, shared by every MaxDps module; fades out after a few seconds
local function toggleScreenText(msg)
    local f = rawget(_G, "MaxDpsToggleTextFrame")
    if not f then
        f = CreateFrame("Frame", "MaxDpsToggleTextFrame", UIParent)
        f:SetSize(900, 40)
        f:SetPoint("TOP", UIParent, "TOP", 0, -170)
        f:SetFrameStrata("HIGH")
        f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        f.text:SetAllPoints()
        f.text:SetTextColor(1, 0.82, 0)
        f:SetScript("OnUpdate", function(self)
            local age = GetTime() - (self.shownAt or 0)
            if age >= 4 then self:Hide()
            elseif age > 2.5 then self:SetAlpha(1 - (age - 2.5) / 1.5) end
        end)
    end
    f.text:SetText(msg)
    f.shownAt = GetTime()
    f:SetAlpha(1)
    f:Show()
end
local function toggleAnnounce(txt)
    local frame = toggleChatFrame()
    if frame then
        frame:AddMessage("|cff33ff99MaxDps|r mode: " .. txt)
    else
        out("mode: " .. txt)
    end
    -- also flash it in yellow near the top-centre of the screen, in our own frame
    -- (UI addons often hide the game's error-text area)
    if TOGGLE_SCREEN_TEXT then pcall(toggleScreenText, "MaxDps: " .. txt) end
end
local toggleLast = { at = nil, shift = nil, result = "never pressed" }
local function toggleFlip(toAuto)
    -- some keybind setups fire a macro twice per keypress: ignore a 2nd press within 0.25s
    local t = GetTime()
    if toggleLast.at and t - toggleLast.at < 0.25 then return end
    toggleLast.at, toggleLast.shift = t, toAuto and true or false
    toggleLast.result = "?"
    if toAuto or MaxDps.ForceMode then
        toggleLast.result = toAuto and "back to automatic (Shift was held)" or "back to automatic (2nd press)"
        MaxDps.ForceMode = nil
        toggleAnnounce("Automatic target count")
        return
    end
    local isBoss, why = toggleBossFight()
    if isBoss then
        toggleLast.result = "ignored: " .. why
        toggleAnnounce("boss fight - toggle not used (" .. why .. ")")
        return
    end
    local n = rawCountTargets() or 1
    if n >= AUTO_AOE_AT then
        MaxDps.ForceMode = "st"
        toggleLast.result = "forced single target"
        toggleAnnounce("Forced SINGLE TARGET (" .. n .. " targets counted) - until combat ends")
    else
        MaxDps.ForceMode = "aoe"
        toggleLast.result = "forced AoE"
        toggleAnnounce("Forced AoE (" .. n .. " target" .. (n == 1 and "" or "s") .. " counted) - until combat ends")
    end
end
local function toggleBossClear()
    if MaxDps.ForceMode then
        MaxDps.ForceMode = nil
        local _, why = toggleBossFight()
        toggleLast.result = "cleared: " .. tostring(why)
        toggleAnnounce("boss fight - toggle cleared, boss rules apply (" .. tostring(why) .. ")")
    end
end
local function toggleReset()
    if MaxDps.ForceMode then
        MaxDps.ForceMode = nil
        toggleAnnounce("combat ended - automatic target count")
    end
end
local function toggleStatus()
    local isBoss, why = toggleBossFight()
    local n = rawCountTargets() or 1
    local m = MaxDps.ForceMode
    out(string.format("toggle: mode=%s  boss check=%s (%s)  counted targets=%s  AoE from %s",
        m == "aoe" and "forced AoE" or m == "st" and "forced single target" or "automatic",
        tostring(isBoss), why, tostring(n), tostring(AUTO_AOE_AT)))
    out(string.format("toggle: last press %s  shift held=%s  result=%s",
        toggleLast.at and string.format("%.1fs ago", GetTime() - toggleLast.at) or "-",
        tostring(toggleLast.shift), toggleLast.result))
end
toggleCtx = { flip = toggleFlip, reset = toggleReset, status = toggleStatus, bossClear = toggleBossClear }
MaxDps.ToggleStatus = function()
    local ctx = MaxDps.ToggleCtx or toggleCtx
    ctx.status()
end
MaxDps.ToggleMode = function(toAuto)
    local ctx = MaxDps.ToggleCtx or toggleCtx
    ctx.flip(toAuto)
end
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then (MaxDps.ToggleCtx or toggleCtx).reset() end
    end)
end


---------------------------------------------------------------------------
-- boss detection: a boss encounter, an encounter boss frame, or your target is a boss
---------------------------------------------------------------------------
local function bossFight()
    if CFG.FORCE_BOSS ~= nil then return CFG.FORCE_BOSS, "forced" end
    -- dungeon / raid boss encounter: boss mode for the whole encounter (target swaps and intermissions
    -- don't turn it off); it ends when the game ends the encounter (boss dead or reset)
    if inEncounter then return true, "boss encounter" .. (encName and (": " .. encName) or "") end
    for i = 1, 8 do
        if bool(UnitExists("boss" .. i)) == true then return true, "boss frame" end
    end
    -- a boss-level target only counts if it's actually in combat: training dummies and golems
    -- never report combat, so they stay "trash" (force with /run MaxDps.HavocBoss(true) to test)
    local tName = str(safe(UnitName, "target"))
    local isDummy = tName and (tName:find("Dummy") or tName:find("Golem")) and true or false
    if not isDummy and bool(safe(UnitAffectingCombat, "target")) ~= false then
        if str(safe(UnitClassification, "target")) == "worldboss" then return true, "target is a boss" end
        if safe(UnitIsBossMob, "target") == true then return true, "target is a boss" end
    end
    return false, "trash"
end

-- per-boss rule for the current fight: matches the encounter name, then the boss frame names
local function normName(n) return n and n:lower():gsub("[^%a]", "") or nil end
local ENC_NORM = {}
for k, v in pairs(ENCOUNTERS) do ENC_NORM[normName(k)] = { name = k, rule = v } end
local function encounterRule()
    local e = encName and ENC_NORM[normName(encName)]
    if e then return e.rule, e.rule.label or e.name end
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        e = n and ENC_NORM[normName(n)]
        if e then return e.rule, e.rule.label or e.name end
    end
end


---------------------------------------------------------------------------
-- commands
---------------------------------------------------------------------------
local dbg = {}
MaxDps.HavocBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.HavocTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.HavocBuild = function(b)
    b = type(b) == "string" and b:lower():gsub("[^%a]", "") or nil
    if b == "aldrachi" or b == "aldrachireaver" then b = "reaver" end
    if b ~= "reaver" and b ~= "felscarred" then b = nil end
    CFG.BUILD = b
    out("hero tree: " .. (b and ("forced " .. b) or ("auto (" .. heroBuild() .. ")")))
end
MaxDps.HavocDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.HavocEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
MaxDps.HavocDebug = function()
    local b, src = heroBuild()
    out(string.format("hero tree=%s (%s)  boss=%s (%s)", b, src, tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.HavocEncounter()
    out(string.format("targets=%s list=%s icon=%s fury=%s meta=%s opener=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.fury), tostring(dbg.meta), tostring(dbg.opener)))
    out(string.format("reaversGlaive=%s rendingStrike=%s glaiveFlurry=%s essenceBreak=%.1fs (%s) immolation charges=%s",
        tostring(dbg.rg), tostring(dbg.rending), tostring(dbg.flurry), dbg.eb or 0, tostring(dbg.ebSrc), tostring(dbg.iaCharges)))
    out(string.format("demonsurge: deathSweep=%s annihilation=%s abyssalGaze=%s consumingFire=%s",
        tostring(dbg.sBD), tostring(dbg.sCS), tostring(dbg.sEB), tostring(dbg.sIA)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "TheHunt", "Metamorphosis", "EyeBeam", "EssenceBreak", "BladeDance", "Felblade", "ImmolationAura", "VengefulRetreat", "FelRush" }) do
        local r = dbg.cd and dbg.cd[k]
        out(string.format("  %s [%s]: %s", k, tostring(dbg.cdHow and dbg.cdHow[k]), r == nil and "hidden by game / not known" or
            (r <= 0 and "ready" or (r >= 999 and "on cooldown" or string.format("%.1fs left", r)))))
    end
    for _, l in ipairs(unitLog) do out("  " .. l) end
end

---------------------------------------------------------------------------
-- class cooldown / defensive / interrupt / trinket glows (from the original module)
---------------------------------------------------------------------------
local function standardGlows(self)
    local _, class = UnitClass("player")
    local specIndex = GetSpecializationInfo(GetSpecialization())
    local specName = specIndex and MaxDps.idtospec[specIndex]
    local cds = class and specName and MaxDps.classCooldowns[class] and MaxDps.classCooldowns[class][specName]
    if cds then
        for _, spellID in pairs(cds.defensive) do
            if MaxDps:CheckSpellUsable(spellID) then MaxDps:GlowDefensiveHPMidnight(spellID, true) end
        end
        for _, spellID in pairs(cds.offensive) do
            if not managedNames[str(C_Spell.GetSpellName(spellID)) or ""] then
                if not MaxDps.FrameData.ACSpells or not MaxDps.FrameData.ACSpells[spellID] then
                    if MaxDps:CheckSpellUsable(spellID) then MaxDps:GlowCooldownMidnight(spellID, true) end
                end
                if MaxDps.FrameData.ACSpells and MaxDps.FrameData.ACSpells[spellID] and self.Flags[spellID] then
                    MaxDps:GlowCooldownMidnight(spellID, false)
                    self.Flags[spellID] = nil
                end
            elseif self.Flags[spellID] then
                MaxDps:GlowCooldownMidnight(spellID, false)
            end
        end
    end
    local kicks = class and specName and MaxDps.classInterrupts[class] and MaxDps.classInterrupts[class][specName]
    if kicks then
        for _, spellID in pairs(kicks) do
            if MaxDps:CheckSpellUsable(spellID) then MaxDps:GlowInteruptMidnight(spellID) end
        end
    end
    local itemID1 = GetInventoryItemID("player", 13)
    local itemID2 = GetInventoryItemID("player", 14)
    for itemID, spellID in pairs(usedTrinkets) do
        if self.Flags[spellID] and itemID1 ~= itemID and itemID2 ~= itemID then
            MaxDps:GlowCooldownMidnight(spellID, false)
            self.Flags[spellID] = nil
            usedTrinkets[itemID] = nil
        end
    end
    if MaxDps.ItemSpells then
        for itemID, spellID in pairs(MaxDps.ItemSpells) do
            if itemID1 == itemID or itemID2 == itemID then
                if GetItemCooldown(itemID) == 0 then
                    if C_Item.IsUsableItem(itemID) then
                        MaxDps:GlowCooldownMidnight(spellID, true)
                        usedTrinkets[itemID] = spellID
                    end
                else
                    MaxDps:GlowCooldownMidnight(spellID, false)
                end
            end
        end
    end
end



---------------------------------------------------------------------------
-- rotation
---------------------------------------------------------------------------
function DemonHunter:Havoc()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast / channel (Eye Beam): a spell ready by then counts as ready
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
    local castName, _, _, _, castEndMS = UnitCastingInfo("player")
    castName, castEndMS = str(castName), num(castEndMS)
    if castEndMS then shiftEnd = math.max(shiftEnd, castEndMS / 1000) end
    local chanName, _, _, _, chanEndMS = UnitChannelInfo("player")
    chanName, chanEndMS = str(chanName), num(chanEndMS)
    if chanEndMS then shiftEnd = math.max(shiftEnd, chanEndMS / 1000) end
    local shift = shiftEnd - now

    -- spells: your current version (Death Sweep, Annihilation, Abyssal Gaze...), only if known and on your bars
    local ids, baseIds, cdRem, cdHow = {}, {}, {}, {}
    for k in pairs(NAMES) do
        local id = idOf(k)
        baseIds[k] = id
        local over = id and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, id))
        ids[k] = (over and over ~= 0 and k ~= "ThrowGlaive") and over or id
    end
    local function onBar(id)
        local bars = MaxDps.Spells
        if type(bars) ~= "table" or next(bars) == nil then return true end
        if bars[id] then return true end
        local base = FindBaseSpellByID and num(safe(FindBaseSpellByID, id))
        local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, id))
        return (base and bars[base] or over and bars[over]) and true or false
    end
    local function have(k)
        local id = ids[k]
        if k == "ReaversGlaive" then return onBar(id) or onBar(baseIds.ThrowGlaive) end
        return (known(id) or known(baseIds[k])) and (onBar(id) or onBar(baseIds[k]))
    end
    -- false only when the game says "not usable" (no Fury, or not available)
    local function usable(k)
        local ok, u = pcall(C_Spell.IsSpellUsable, ids[k])
        if not ok then return true end
        return bool(u) ~= false
    end
    local function cd(k)
        if cdRem[k] == nil then
            local r, how = remainsNow(ids[k], now)
            cdRem[k] = r or false
            cdHow[k] = how
        end
        return cdRem[k] or nil
    end
    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] then return false end
        if not usable(k) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end

    local build = heroBuild()
    local reaver = build == "reaver"
    local targets = countTargets()
    local fury = num(UnitPower("player", (Enum and Enum.PowerType and Enum.PowerType.Fury) or 17))

    -- Metamorphosis (or Demonic) is up when Blade Dance has turned into Death Sweep
    local meta = ids.BladeDance == DEATH_SWEEP or ids.ChaosStrike == ANNIHILATION
    if not meta then meta = buffUp("Metamorphosis") == true end

    -- Reaver's Glaive: Throw Glaive turned into it, or its glow
    local rgUp = false
    if reaver then
        local tgOver = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, baseIds.ThrowGlaive))
        rgUp = (tgOver ~= nil and tgOver == FALLBACK_ID.ReaversGlaive) or overlayed(baseIds.ThrowGlaive)
            or overlayed(FALLBACK_ID.ReaversGlaive)
        ids.ReaversGlaive = FALLBACK_ID.ReaversGlaive
    end
    -- Rending Strike (next Chaos Strike applies Reaver's Mark) / Glaive Flurry (next Blade Dance)
    local rending, flurry = now < rendingUntil, now < flurryUntil
    do
        local up = auraByID("RendingStrike") if up ~= nil then rending = up end
        up = auraByID("GlaiveFlurry") if up ~= nil then flurry = up end
    end

    -- Fel-Scarred Demonsurge: own timers, cleared if the buff is readable and gone
    local function surgeUp(k) return surge[k] ~= nil and now < surge[k] end
    -- Immolation Aura has turned into Consuming Fire (Fel-Scarred Metamorphosis)
    local consumingFire = ids.ImmolationAura ~= baseIds.ImmolationAura
        or str(C_Spell.GetSpellName(ids.ImmolationAura or 0)) == "Consuming Fire"
    do
        local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", AURAS.Demonsurge, "HELPFUL")
        if a == nil and not isSecret(a) and inCombat and viewerBuffActive(AURAS.Demonsurge) == false then wipe(surge) end
    end

    local ebLeft, ebSrc = targetDebuff("Essence Break", ebUntil, now)
    local ebUp = ebLeft > shift
    local iaCharges
    do
        local ch = safe(C_Spell.GetSpellCharges, ids.ImmolationAura)
        iaCharges = ch and num(ch.currentCharges) or nil
    end
    local metaCd = have("Metamorphosis") and cd("Metamorphosis") or nil
    -- Metamorphosis: only once Eye Beam and Blade Dance / Death Sweep are both on cooldown (Chaotic Transformation)
    local function metaOK()
        if not ready("Metamorphosis") then return false end
        if have("EyeBeam") and ready("EyeBeam") then return false end
        if have("BladeDance") and ready("BladeDance") then return false end
        return true
    end
    -- Vengeful Retreat: right before Metamorphosis, else on cooldown unless Metamorphosis is back soon
    local function vrOK()
        if not CFG.VENGEFUL_RETREAT or not ready("VengefulRetreat") then return false end
        if metaCd ~= nil and metaCd > shift + 0.05 and metaCd <= CFG.VR_HOLD + shift then return false end
        return true
    end
    local function metaStep()
        if metaOK() then
            if CFG.VENGEFUL_RETREAT and ready("VengefulRetreat") then return "VengefulRetreat" end
            return "Metamorphosis"
        end
    end
    local function eyeBeamOK() return not ebUp and ready("EyeBeam") end    -- don't cut into Essence Break
    local function felRush() if CFG.FEL_RUSH and ready("FelRush") then return "FelRush" end end

    local function reaverSingle()
        if ready("TheHunt") then return "TheHunt" end                                                 -- 1
        local m = metaStep() if m then return m end                                                   -- 2
        if vrOK() then return "VengefulRetreat" end                                                   -- 3
        if rgUp and not rending and not flurry and ready("ReaversGlaive") then return "ReaversGlaive" end -- 4
        if rending and ready("ChaosStrike") then return "ChaosStrike" end                             -- (logs: Reaver's Mark first)
        if eyeBeamOK() then return "EyeBeam" end                                                      -- 5
        if ready("EssenceBreak") then return "EssenceBreak" end                                       -- 6
        if ready("BladeDance") then return "BladeDance" end                                           -- 7
        if ready("ChaosStrike") then return "ChaosStrike" end                                         -- 8
        if ready("Felblade") then return "Felblade" end                                               -- 9
        if ready("ImmolationAura") then return "ImmolationAura" end                                   -- 10
        return felRush()                                                                              -- 11
    end
    local function reaverAoe()
        local m = metaStep() if m then return m end                                                   -- 1
        if ready("TheHunt") then return "TheHunt" end                                                 -- 2
        if vrOK() then return "VengefulRetreat" end                                                   -- 3
        if rgUp and not rending and not flurry and ready("ReaversGlaive") then return "ReaversGlaive" end -- 4
        if rending and ready("ChaosStrike") then return "ChaosStrike" end                             -- (Reaver's Mark before Glaive Flurry)
        if ebUp and ready("BladeDance") then return "BladeDance" end                                  -- 5
        if eyeBeamOK() then return "EyeBeam" end                                                      -- 6
        if ready("EssenceBreak") then return "EssenceBreak" end                                       -- 7
        if ready("BladeDance") then return "BladeDance" end                                           -- 8
        if ready("ChaosStrike") then return "ChaosStrike" end                                         -- 9
        if ready("ImmolationAura") then return "ImmolationAura" end                                   -- 10
        if ready("Felblade") then return "Felblade" end                                               -- 11
        return felRush()                                                                              -- 12
    end
    local function felScarred(aoe)
        if vrOK() and not metaOK() then return "VengefulRetreat" end                                  -- 1
        if aoe and metaOK() and iaCharges ~= nil and iaCharges >= 1 and ready("ImmolationAura") then
            return "ImmolationAura"                                  -- AoE: spend Immolation Aura before Metamorphosis
        end
        local m = metaStep() if m then return m end                                                   -- 2
        -- 3: The Hunt, held while Metamorphosis is ready (it empowers Abyssal Gaze after Metamorphosis)
        if ready("TheHunt") and not ready("Metamorphosis") then return "TheHunt" end
        if iaCharges ~= nil and iaCharges >= 2 and ready("ImmolationAura") then return "ImmolationAura" end -- 4
        if (ebUp or surgeUp("BladeDance")) and meta and ready("BladeDance") then return "BladeDance" end -- 5
        if surgeUp("ChaosStrike") and meta and ready("ChaosStrike") then return "ChaosStrike" end      -- 6
        if eyeBeamOK() then return "EyeBeam" end                                                      -- 7
        if ready("EssenceBreak") then return "EssenceBreak" end                                       -- 8
        if ready("BladeDance") then return "BladeDance" end                                           -- 9
        if aoe then
            if ready("ImmolationAura") then return "ImmolationAura" end                               -- 10 (AoE)
        elseif consumingFire and surgeUp("ImmolationAura") and ready("ImmolationAura") then
            return "ImmolationAura"                                  -- 10: Consuming Fire with Demonsurge
        end
        if ready("ChaosStrike") then return "ChaosStrike" end                                         -- 11
        if not aoe and ready("ImmolationAura") then return "ImmolationAura" end                       -- 12
        if ready("Felblade") then return "Felblade" end                                               -- 13
        return felRush()                                                                              -- 14
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    else isAoe = targets >= CFG.AOE_TARGETS end

    -- opener: the next step that's ready; steps not ready are skipped, steps you cast are done
    local key, list
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    local openerOn = CFG.OPENER and hasTarget and (not inCombat or (combatStart and now - combatStart <= CFG.OPENER_MAX))
    if openerOn then
        local steps = OPENERS[build][isAoe and "aoe" or "st"]
        local seen = {}
        for i, step in ipairs(steps) do
            seen[step] = (seen[step] or 0) + 1
            if (castCount[step] or 0) < seen[step] then
                local ok = ready(step)
                if step == "ReaversGlaive" then ok = ok and rgUp end
                if step == "VengefulRetreat" then
                    ok = ok and (CFG.VENGEFUL_RETREAT or CFG.OPENER_VR) and ready("Metamorphosis")
                end
                if ok then key, list = step, "opener " .. i .. "/" .. #steps break end
                if not inCombat then break end         -- out of combat: only the first step
            end
        end
    end
    if not key then
        if reaver then
            if isAoe then key, list = reaverAoe(), "AoE (Aldrachi Reaver)"
            else key, list = reaverSingle(), "single target (Aldrachi Reaver)" end
        else
            key, list = felScarred(isAoe), (isAoe and "AoE" or "single target") .. " (Fel-Scarred)"
        end
    end
    if not key then list = "waiting (nothing ready - icon empty)" end

    local modeText = (isAoe and "AoE" or "Single target") .. (reaver and " - Aldrachi Reaver" or " - Fel-Scarred")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    local spell = key and ids[key]

    for k in pairs(COOLDOWNS) do if have(k) then cd(k) end end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.fury, dbg.meta = targets, list, spell, fury, meta
    local nDone = 0
    for _, v in pairs(castCount) do nDone = nDone + v end
    dbg.opener = openerOn and (nDone .. " casts") or "done"
    dbg.rg, dbg.rending, dbg.flurry, dbg.eb, dbg.ebSrc, dbg.iaCharges = rgUp, rending, flurry, ebLeft, ebSrc, iaCharges
    dbg.sBD, dbg.sCS, dbg.sEB, dbg.sIA = surgeUp("BladeDance"), surgeUp("ChaosStrike"), surgeUp("EyeBeam"), surgeUp("ImmolationAura")

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
