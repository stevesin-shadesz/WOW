-- generated from MaxDps_Warrior/Specialization/Arms.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Warrior", "Arms", function(...)
local _, addonTable = ...
local Warrior = addonTable.Warrior
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Arms Warrior for MaxDps_Warrior (Midnight) - modified module.
     Built from the Icy Veins Arms guide (patch 12.1.7) and two +24 Mythic+ logs of top Slayer Arms Warriors.

     * Main icon: the opener, then the single target (1-2 targets), execute (target under 35%)
       or AoE (3+ targets on trash, 4+ on bosses, per-boss rules below) priority. Cooldowns are only suggested when the GAME says they're ready.
     * Single target: Cleave to put Rend back up (under 10s with Colossus Smash ready) > Avatar >
       Colossus Smash > Execute with 2 Sudden Death stacks > Execute to stack Imminent Demise before
       Bladestorm > Bladestorm in Colossus Smash > Heroic Strike > Mortal Strike > Execute with Sudden Death >
       Overpower > Cleave to refresh Rend (under 5s) > Slam.
     * Execute phase (target under 35%, single target): Avatar > Colossus Smash > Heroic Strike > (Bladestorm, as the
       top players use it under 35% too) >
       Mortal Strike (Rend under 5s or Fierce Followthrough) > Execute (Sudden Death or 40+ rage) >
       Overpower > Execute.
     * 2 targets: single target priority plus Sweeping Strikes on cooldown.
     * AoE (3+): Sweeping Strikes > Cleave to apply Rend > Avatar with Colossus Smash > Colossus Smash >
       Cleave at 3 Collateral Damage > Bladestorm > Execute (2 Sudden Death) > Cleave > Overpower (2 charges) >
       Execute (Sudden Death) > Overpower > Execute > Mortal Strike > Slam.
     * Bladestorm waits for Colossus Smash only when Colossus Smash is back within BLADESTORM_HOLD seconds
       (that's what the top players do). During Bladestorm the icon shows the spell to press after it.
     * Heroic Strike is only shown while its proc is up (Master of Warfare); otherwise Slam.
     * Openers start with Charge when the target is in Charge range (AoE: Sweeping Strikes first, it can be
       cast before the pull). Single target: Charge > Mortal Strike > Avatar > Colossus Smash > Bladestorm.
       AoE: Sweeping Strikes > Charge > Cleave > Avatar > Colossus Smash > Bladestorm. Charge is only
       suggested in the opener, never in the middle of a fight.
     * Colossus (Demolish) is supported with Demolish in Colossus Smash; the rest follows the same priority.
     * Procs in combat: if the icon misses Sudden Death / Heroic Strike procs, put Sudden Death,
       Master of Warfare, Imminent Demise and Collateral Damage in Blizzard's Cooldown Manager (Tracked Buffs).

     Commands: /run MaxDps.ArmsTargets(n) (nil = auto)   /run MaxDps.ArmsDummyMode()   /run MaxDps.ArmsDebug()
               /run MaxDps.ArmsBoss(true|false|nil)   /run MaxDps.ArmsEncounter()
]]

local CFG = {
    AOE_TARGETS          = 3,    -- AoE (Cleave) priority at this many targets or more (trash)
    BOSS_AOE_TARGETS     = 4,    -- bosses without a rule below: AoE priority at this many targets or more
    SWEEPING_TARGETS     = 2,    -- Sweeping Strikes on cooldown at this many targets or more
    EXECUTE_PCT          = 35,   -- execute phase below this target health (Massacre)
    EXECUTE_RAGE         = 40,   -- execute phase: Execute without Sudden Death above this much rage
    REND_DURATION        = 15,   -- Rend length (from the logs) for the backup timer
    REND_REFRESH         = 5,    -- Cleave to refresh Rend under this many seconds
    REND_CS_REFRESH      = 10,   -- ...or under this many seconds when Colossus Smash is ready
    CS_DURATION          = 10,   -- Colossus Smash debuff length
    BLADESTORM_HOLD      = 5,    -- hold Bladestorm for Colossus Smash only if it's back within this many seconds
    BLADESTORM_TIME      = 4.5,  -- Bladestorm length: the icon shows what to press after it
    AVATAR_WITH_CS       = 2,    -- AoE: Avatar when Colossus Smash is ready within this many seconds
    OPENER               = true, -- play the opener at the start of each fight
    OPENER_MAX           = 12,   -- the opener ends this many seconds into combat at the latest
    RANGE_SPELL          = "Intimidating Shout", -- enemies must be in range of this spell to count (8 yd)
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.5,  -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_BOSS           = nil,  -- true / false forces boss or trash; resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when the priority changes (and at the start of each fight)
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.ArmsEncounter()
--   aoeAt = n        : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
-- Rules from the top 5 Arms logs of the season in each dungeon (37 runs, +24/+25).
-- Bosses not listed: AoE at CFG.BOSS_AOE_TARGETS (4+). These go AoE from 3 targets, like trash:
local COIL    = { aoeAt = 3, label = "The Writhing Coil" }
local DAZAR   = { aoeAt = 3, label = "King Dazar" }
local COUNCIL = { aoeAt = 3, label = "The Council of Tribes" }
local TRINITY = { aoeAt = 3, label = "Lightblossom Trinity" }
local RUIA    = { aoeAt = 3, label = "Lightwarden Ruia" }
local ENCOUNTERS = {
    ["The Writhing Coil"] = COIL, ["Uncoiled Writhe"] = COIL,
    ["The Hoardmonger"] = { aoeAt = 3 }, ["Hoardmonger"] = { aoeAt = 3, label = "The Hoardmonger" },
    ["Mchimba the Embalmer"] = { aoeAt = 3 }, ["Mchimba"] = { aoeAt = 3, label = "Mchimba the Embalmer" },
    ["The Council of Tribes"] = COUNCIL, ["Council of Tribes"] = COUNCIL,
    ["Kula the Butcher"] = COUNCIL, ["Aka'ali the Conqueror"] = COUNCIL, ["Zanazal the Wise"] = COUNCIL,
    ["King Dazar"] = DAZAR, ["Dazar, The First King"] = DAZAR, ["T'zala"] = DAZAR,
    ["Zaen Bladesorrow"] = { aoeAt = 3 },
    ["Merektha"] = { aoeAt = 3 },
    ["Lightblossom Trinity"] = TRINITY, ["Meittik"] = TRINITY, ["Lekshi"] = TRINITY, ["Kezkitt"] = TRINITY,
    ["Lightwarden Ruia"] = RUIA, ["Lightwarden Ruya"] = RUIA,
    ["Taz'Rah"] = { aoeAt = 3 },
}

local NAMES = {
    MortalStrike = "Mortal Strike", Execute = "Execute", Overpower = "Overpower", Slam = "Slam",
    HeroicStrike = "Heroic Strike", Cleave = "Cleave", ColossusSmash = "Colossus Smash", Warbreaker = "Warbreaker",
    Avatar = "Avatar", Bladestorm = "Bladestorm", SweepingStrikes = "Sweeping Strikes", Demolish = "Demolish",
    Charge = "Charge",
}
local FALLBACK_ID = {
    MortalStrike = 12294, Execute = 281000, Overpower = 7384, Slam = 1464, HeroicStrike = 1269383, Cleave = 845,
    ColossusSmash = 167105, Warbreaker = 262161, Avatar = 107574, Bladestorm = 446035, SweepingStrikes = 260708,
    Demolish = 436358, Charge = 100,
}
local EXECUTE_IDS = { 281000, 163201, 5308, 260798 }
-- buffs by spell ID (two different buffs are called Master of Warfare; 1269391 is the Heroic Strike proc)
local AURA_ID = {
    SuddenDeath = 52437, HeroicStrikeProc = 1269391, ImminentDemise = 445606, CollateralDamage = 334783,
}
local AURAS = {
    SuddenDeath = "Sudden Death", HeroicStrikeProc = "Master of Warfare", ImminentDemise = "Imminent Demise",
    CollateralDamage = "Collateral Damage", FierceFollowthrough = "Fierce Followthrough",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Avatar"] = true, ["Colossus Smash"] = true, ["Warbreaker"] = true, ["Bladestorm"] = true,
                       ["Demolish"] = true, ["Sweeping Strikes"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { MortalStrike = true, Overpower = true, Cleave = true, ColossusSmash = true, Warbreaker = true,
                    Avatar = true, Bladestorm = true, SweepingStrikes = true, Demolish = true, Charge = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99ArmsRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99ArmsRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for ArmsDebug)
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
    if key ~= "HeroicStrikeProc" then         -- two buffs share that name: only the ID or Cooldown Manager
        local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", AURAS[key], "HELPFUL")
        if a ~= nil and not isSecret(a) then return true, num(a.applications) end
        if a == nil and not InCombatLockdown() then return false, 0 end
    end
    return viewerBuffActive(AURAS[key]) == true, nil
end
-- the game's proc glow on a spell (Execute with Sudden Death, Heroic Strike)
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
-- cast tracking: opener steps, Rend / Colossus Smash / Bladestorm timers, encounters, combat start
---------------------------------------------------------------------------
local ST_OPENER  = { "Charge", "MortalStrike", "Avatar", "ColossusSmash", "Bladestorm" }
local AOE_OPENER = { "SweepingStrikes", "Charge", "Cleave", "Avatar", "ColossusSmash", "Bladestorm" }
local openerDone, combatStart = {}, nil
local rendUntil, csUntil, bsUntil = 0, 0, 0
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
        wipe(openerDone)
        combatStart = nil
        rendUntil, csUntil, bsUntil = 0, 0, 0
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
    if not name then return end
    if name == NAMES.Cleave then
        -- Rend: 15s, a refresh keeps up to 30% of what's left (pandemic)
        local left = math.max(0, rendUntil - now)
        rendUntil = now + CFG.REND_DURATION + math.min(left, CFG.REND_DURATION * 0.3)
        openerDone.Cleave = true
    elseif name == NAMES.ColossusSmash or name == NAMES.Warbreaker then
        csUntil = now + CFG.CS_DURATION
        openerDone.ColossusSmash = true
    elseif name == NAMES.Bladestorm then
        bsUntil = now + CFG.BLADESTORM_TIME
        openerDone.Bladestorm = true
    elseif name == NAMES.Avatar then
        openerDone.Avatar = true
    elseif name == NAMES.SweepingStrikes then
        openerDone.SweepingStrikes = true
    elseif name == NAMES.MortalStrike then
        openerDone.MortalStrike = true
    elseif name == NAMES.Charge then
        openerDone.Charge = true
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.ArmsBoss(true) to test)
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
MaxDps.ArmsBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.ArmsTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.ArmsDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.ArmsEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
MaxDps.ArmsDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.ArmsEncounter()
    out(string.format("targets=%s list=%s icon=%s rage=%s target health=%s%% opener=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.rage), tostring(dbg.hpPct and math.floor(dbg.hpPct) or "hidden"), tostring(dbg.opener)))
    out(string.format("procs: suddenDeath=%s (stacks %s) heroicStrike=%s imminentDemise=%s collateralDamage=%s fierceFollowthrough=%s",
        tostring(dbg.sd), tostring(dbg.sdStacks), tostring(dbg.hs), tostring(dbg.id), tostring(dbg.cdmg), tostring(dbg.ff)))
    out(string.format("rend=%.1fs (%s)  colossusSmash=%.1fs (%s)  overpower charges=%s  bladestorm running=%s",
        dbg.rend or 0, tostring(dbg.rendSrc), dbg.cs or 0, tostring(dbg.csSrc), tostring(dbg.opCharges), tostring(dbg.bsOn)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "ColossusSmash", "Avatar", "Bladestorm", "SweepingStrikes", "MortalStrike", "Overpower", "Cleave", "Demolish" }) do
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
function Warrior:Arms()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast / channel / Bladestorm: a spell ready by then counts as ready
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
    local bsOn = now < bsUntil or (chanName ~= nil and chanName == NAMES.Bladestorm)
    if now < bsUntil then shiftEnd = math.max(shiftEnd, bsUntil) end
    local shift = shiftEnd - now

    -- spells: your current version, only if known and on your bars
    local ids, cdRem, cdHow = {}, {}, {}
    for k in pairs(NAMES) do ids[k] = idOf(k) end
    local function onBar(id)
        local bars = MaxDps.Spells
        if type(bars) ~= "table" or next(bars) == nil then return true end
        if bars[id] then return true end
        local base = FindBaseSpellByID and num(safe(FindBaseSpellByID, id))
        local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, id))
        return (base and bars[base] or over and bars[over]) and true or false
    end
    local function have(k) return known(ids[k]) and onBar(ids[k]) end
    local function usableNow(k)        -- true / false / nil (hidden)
        local ok, u = pcall(C_Spell.IsSpellUsable, ids[k])
        if not ok then return nil end
        return bool(u)
    end
    local function usable(k)           -- not usable only for a reason other than rage (Execute above 35%...)
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, ids[k])
        if not ok or bool(u) ~= false then return true end
        return bool(noPower) == true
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
        if k == "Bladestorm" and bsOn then return false end
        if not usable(k) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end

    local targets = countTargets()
    local rage = num(UnitPower("player", (Enum and Enum.PowerType and Enum.PowerType.Rage) or 1))
    local csKey = have("Warbreaker") and "Warbreaker" or "ColossusSmash"
    local csKnown = have(csKey)

    -- target health (hidden in some fights)
    local hpPct
    do
        local h, hm = num(UnitHealth("target")), num(UnitHealthMax("target"))
        if h and hm and hm > 0 then hpPct = 100 * h / hm end
    end
    local exUsable = usableNow("Execute")

    -- Sudden Death: the proc glow on Execute, the buff, or Execute usable above 35% health
    local sd, sdStacks = false, nil
    for _, id in ipairs(EXECUTE_IDS) do if overlayed(id) then sd = true end end
    if overlayed(ids.Execute) then sd = true end
    do
        local up, st = buffUp("SuddenDeath")
        if up then sd = true end
        sdStacks = st
    end
    if not sd and exUsable == true and hpPct and hpPct > CFG.EXECUTE_PCT then sd = true end
    if sd and sdStacks == nil then sdStacks = 1 end
    local sd2 = sd and sdStacks ~= nil and sdStacks >= 2
    local executePhase = (hpPct ~= nil and hpPct <= CFG.EXECUTE_PCT) or (hpPct == nil and exUsable == true and not sd)

    -- Heroic Strike proc (Master of Warfare): glow, Slam turned into Heroic Strike, or the buff
    local slamOver = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, ids.Slam))
    local hsProc = overlayed(ids.HeroicStrike) or overlayed(ids.Slam)
        or (slamOver ~= nil and slamOver == ids.HeroicStrike)
    if not hsProc then hsProc = buffUp("HeroicStrikeProc") == true end
    local function hsReady()
        if not hsProc then return nil end
        if ready("HeroicStrike") then return "HeroicStrike" end
        if slamOver == ids.HeroicStrike and ready("Slam") then return "Slam" end
    end

    local idUp, idStacks = buffUp("ImminentDemise")
    if idUp == false then idStacks = 0 end
    local _, cdmgStacks = buffUp("CollateralDamage")
    local ff = buffUp("FierceFollowthrough") == true

    local rendLeft, rendSrc = targetDebuff("Rend", rendUntil, now)
    local csLeft, csSrc = targetDebuff("Colossus Smash", csUntil, now)
    local csUp = csLeft > shift
    local csCd = csKnown and cd(csKey) or nil
    local csSoon = csKnown and csCd ~= nil and csCd <= CFG.BLADESTORM_HOLD + shift
    -- Bladestorm: in Colossus Smash, or Colossus Smash isn't back within BLADESTORM_HOLD seconds
    local bsOK = csUp or not csSoon
    local opCharges
    do
        local ch = safe(C_Spell.GetSpellCharges, ids.Overpower)
        opCharges = ch and num(ch.currentCharges) or nil
    end
    local op2 = opCharges ~= nil and opCharges >= 2

    local function singleTarget(sweep)
        if sweep and ready("SweepingStrikes") then return "SweepingStrikes" end                         -- 2 targets
        if rendLeft <= CFG.REND_CS_REFRESH + shift and ready(csKey) and ready("Cleave") then return "Cleave" end  -- 1
        if ready("Avatar") then return "Avatar" end                                                     -- 2
        if ready(csKey) then return csKey end                                                           -- 3
        if sd2 and ready("Execute") then return "Execute" end                                           -- 4
        if sd and idStacks ~= nil and idStacks < 3 and ready("Bladestorm") and ready("Execute") then return "Execute" end -- 5
        if bsOK and ready("Bladestorm") then return "Bladestorm" end                                    -- 6
        if csUp and ready("Demolish") then return "Demolish" end                                        -- (Colossus)
        local hs = hsReady() if hs then return hs end                                                   -- 7
        if ready("MortalStrike") then return "MortalStrike" end                                         -- 8
        if sd and ready("Execute") then return "Execute" end                                            -- 9
        if ready("Overpower") then return "Overpower" end                                               -- 10
        if rendLeft <= CFG.REND_REFRESH + shift and ready("Cleave") then return "Cleave" end            -- 11
        if ready("Slam") then return "Slam" end                                                         -- 12
    end
    local function executeList(sweep)
        if sweep and ready("SweepingStrikes") then return "SweepingStrikes" end
        if ready("Avatar") then return "Avatar" end                                                     -- 1
        if ready(csKey) then return csKey end                                                           -- 2
        local hs = hsReady() if hs then return hs end                                                   -- 3 / 4 Heroic Strike
        if bsOK and ready("Bladestorm") then return "Bladestorm" end                                    -- (top players' logs)
        if csUp and ready("Demolish") then return "Demolish" end                                        -- (Colossus)
        if (rendLeft <= CFG.REND_REFRESH + shift or ff) and ready("MortalStrike") then return "MortalStrike" end -- 5
        if (sd or (rage ~= nil and rage > CFG.EXECUTE_RAGE)) and ready("Execute") then return "Execute" end -- 6
        if ready("Overpower") then return "Overpower" end                                               -- 7
        if ready("Execute") then return "Execute" end                                                   -- 8
    end
    local function aoe()
        if ready("SweepingStrikes") then return "SweepingStrikes" end                                   -- 1
        if rendLeft <= shift + 0.5 and ready("Cleave") then return "Cleave" end                         -- 2
        if ready("Avatar") and (not csKnown or (csCd ~= nil and csCd <= CFG.AVATAR_WITH_CS + shift)) then return "Avatar" end -- 3
        if ready(csKey) then return csKey end                                                           -- 4
        if cdmgStacks ~= nil and cdmgStacks >= 3 and ready("Cleave") then return "Cleave" end           -- 5
        if ready("Bladestorm") then return "Bladestorm" end                                             -- 6
        if csUp and ready("Demolish") then return "Demolish" end                                        -- (Colossus)
        if sd2 and ready("Execute") then return "Execute" end                                           -- 7
        if ready("Cleave") then return "Cleave" end                                                     -- 8
        if op2 and ready("Overpower") then return "Overpower" end                                       -- 9
        if sd and ready("Execute") then return "Execute" end                                            -- 10
        if ready("Overpower") then return "Overpower" end                                               -- 11
        if ready("Execute") then return "Execute" end                                                   -- 12
        if ready("MortalStrike") then return "MortalStrike" end                                         -- 13
        if ready("Slam") then return "Slam" end                                                         -- 14
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    elseif isBoss then isAoe = targets >= CFG.BOSS_AOE_TARGETS
    else isAoe = targets >= CFG.AOE_TARGETS end
    local sweep = targets >= CFG.SWEEPING_TARGETS and not (rule and rule.singleTarget)

    -- opener: the next step that's ready; steps not ready are skipped, steps you cast are done
    local key, list
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    local chargeInRange = bool(safe(C_Spell.IsSpellInRange, ids.Charge, "target")) == true
    local openerOn = CFG.OPENER and hasTarget and (not inCombat or (combatStart and now - combatStart <= CFG.OPENER_MAX))
    if openerOn then
        local steps = isAoe and AOE_OPENER or ST_OPENER
        -- 2 targets: Sweeping Strikes first, then the single target opener
        if sweep and not isAoe and not openerDone.SweepingStrikes and ready("SweepingStrikes") then
            key, list = "SweepingStrikes", "opener (Sweeping Strikes)"
        end
        for i, step in ipairs(key and {} or steps) do
            if not openerDone[step] then
                local k = (step == "ColossusSmash") and csKey or step
                -- Charge: only while the target is in Charge range (not in melee, not too far)
                local skip = (step == "Charge" and not chargeInRange)
                if not skip then
                    if ready(k) then key, list = k, "opener " .. i .. "/" .. #steps break end
                    if not inCombat then break end         -- out of combat: only the first step
                end
            end
        end
    end
    if not key then
        if isAoe then key, list = aoe(), "AoE"
        elseif executePhase then key, list = executeList(sweep), "execute"
        else key, list = singleTarget(sweep), sweep and "2 targets" or "single target" end
    end
    if not key then list = "waiting (nothing ready - icon empty)" end

    local modeText = isAoe and "AoE" or (sweep and "2 targets (Sweeping Strikes)" or "Single target")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    local spell = key and ids[key]
    local over = spell and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do if have(k) then cd(k) end end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.rage, dbg.hpPct = targets, list, spell, rage, hpPct
    local nDone = 0
    for _ in pairs(openerDone) do nDone = nDone + 1 end
    dbg.opener = openerOn and (nDone .. " steps cast") or "done"
    dbg.sd, dbg.sdStacks, dbg.hs, dbg.id, dbg.cdmg, dbg.ff = sd, sdStacks, hsProc, idStacks, cdmgStacks, ff
    dbg.rend, dbg.rendSrc, dbg.cs, dbg.csSrc, dbg.opCharges, dbg.bsOn = rendLeft, rendSrc, csLeft, csSrc, opCharges, bsOn

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
