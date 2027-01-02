-- generated from MaxDps_Warrior/Specialization/Fury.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Warrior", "Fury", function(...)
local _, addonTable = ...
local Warrior = addonTable.Warrior
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Fury Warrior for MaxDps_Warrior (Midnight) - custom module.
     Built from SimulationCraft's Midnight Fury priority list and the top 5 Fury logs of the season in each
     Mythic+ dungeon (38 runs, +24/+25: 32 Slayer, 6 Mountain Thane). Your hero tree is picked automatically
     (Slayer: Slayer's Dominance / Bladestorm; Mountain Thane: Lightning Strikes / Thunder Blast).
     * Cooldowns (Recklessness, Avatar, Bladestorm, Odyn's Fury, Bloodthirst, Raging Blow) are only suggested
       when the GAME says they're ready - never guessed.
     * Slayer, single target: Recklessness > Avatar > Rampage (Enrage running out, or 100+ rage in
       Recklessness, or Bladestorm ready in Recklessness) > Bladestorm in Recklessness > Execute (Sudden Death)
       > Crushing Blow > Odyn's Fury in Recklessness > Bloodbath > Rampage at 100+ rage > Execute >
       Odyn's Fury > Raging Blow > Rampage > Bloodthirst > Whirlwind.
     * Slayer, AoE (2+ targets on trash): Whirlwind when its buff is gone > Recklessness > Avatar > Rampage >
       Bladestorm in Recklessness > Execute (Sudden Death) > Odyn's Fury > Crushing Blow > Bloodbath > Execute >
       Raging Blow > Bloodthirst > Whirlwind.
     * Mountain Thane, single target: Recklessness > Avatar > Rampage (Enrage running out / 100+ rage) >
       Bloodbath in Recklessness > Thunder Blast > Crushing Blow > Bloodbath > Rampage in Recklessness >
       Raging Blow > Rampage > Bloodthirst > Execute > Odyn's Fury > Thunder Clap.
     * Mountain Thane, AoE: Odyn's Fury > Recklessness > Avatar > Rampage (no Enrage) > Thunder Blast >
       Thunder Clap when the Whirlwind buff is gone > Rampage at 100+ rage > Bloodbath > Crushing Blow >
       Bloodthirst > Execute > Rampage > Thunder Clap > Raging Blow > Whirlwind.
     * Bloodbath and Crushing Blow are Bloodthirst and Raging Blow while Recklessness changes them; Thunder Blast
       is Thunder Clap while it's empowered. The icon shows whichever the game has on the button.
     * Opener: Charge (only while the target is in Charge range), then the priority.
     * Buffs in combat: if the icon misses them, put Enrage, Recklessness, Whirlwind, Sudden Death and
       Avatar in Blizzard's Cooldown Manager (Tracked Buffs). Otherwise it uses its own timers from your casts.
     Commands: /run MaxDps.FuryTargets(n) (nil = auto)   /run MaxDps.FuryDummyMode()   /run MaxDps.FuryDebug()
               /run MaxDps.FuryBoss(true|false|nil)   /run MaxDps.FuryEncounter()   /run MaxDps.FuryBuild("slayer"|"thane"|nil)
]]

local CFG = {
    AOE_TARGETS          = 2,    -- AoE priority at this many targets or more (trash and bosses; per-boss rules below)
    BOSS_AOE_TARGETS     = 2,    -- bosses without a rule below: AoE priority at this many targets or more
    BUILD                = nil,  -- nil = from your hero talents; "slayer" or "thane" forces one
    RAMPAGE_RAGE         = 100,  -- "100+ rage" Rampage steps
    ENRAGE_DURATION      = 4,    -- Enrage from Rampage, for the backup timer
    ENRAGE_REFRESH       = 1.5,  -- "Enrage running out": this many seconds or less left
    RECK_DURATION        = 12,   -- Recklessness backup timer
    AVATAR_DURATION      = 20,   -- Avatar backup timer
    WW_STACKS            = 4,    -- Whirlwind buff: attacks it lasts for (top logs: 4 attacks between Whirlwinds)
    WW_DURATION          = 20,   -- Whirlwind buff length for the backup timer
    BLADESTORM_TIME      = 4,    -- Bladestorm length: the icon shows what to press after it
    EXECUTE_PCT          = 35,   -- execute phase below this target health (Massacre; 20 without it)
    OPENER               = true, -- Charge at the start of a fight, while the target is in Charge range
    OPENER_MAX           = 6,    -- ...only this many seconds into combat
    RANGE_SPELL          = "Intimidating Shout", -- enemies must be in range of this spell to count (8 yd)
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
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.FuryEncounter()
--   aoeAt = n        : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
-- From the top Fury logs: most bosses use Whirlwind from 2 targets; these stay single target until 4.
local ADDERIS = { aoeAt = 4, label = "Adderis and Aspix" }
local ENCOUNTERS = {
    ["Lithiel Cinderfury"] = { aoeAt = 4 },
    ["Kystia Manaheart"]   = { aoeAt = 4 },
    ["Adderis and Aspix"] = ADDERIS, ["Adderis"] = ADDERIS, ["Aspix"] = ADDERIS,
}

local NAMES = {
    Bloodthirst = "Bloodthirst", RagingBlow = "Raging Blow", Rampage = "Rampage", Whirlwind = "Whirlwind",
    Execute = "Execute", Recklessness = "Recklessness", Avatar = "Avatar", Bladestorm = "Bladestorm",
    OdynsFury = "Odyn's Fury", ThunderClap = "Thunder Clap", ThunderBlast = "Thunder Blast",
    Bloodbath = "Bloodbath", CrushingBlow = "Crushing Blow", Charge = "Charge",
}
local FALLBACK_ID = {
    Bloodthirst = 23881, RagingBlow = 85288, Rampage = 184367, Whirlwind = 190411, Execute = 5308,
    Recklessness = 1719, Avatar = 107574, Bladestorm = 446035, OdynsFury = 385059, ThunderClap = 6343,
    ThunderBlast = 435222, Bloodbath = 335096, CrushingBlow = 335097, Charge = 100,
}
local EXECUTE_IDS = { 5308, 280735, 163201, 281000 }
local HERO_ID = { SlayersDominance = 444767, LightningStrikes = 434969 }
-- buffs by spell ID
local AURA_ID = { Enrage = 184362, Recklessness = 1719, SuddenDeath = 280776, Whirlwind = 85739 }
local AURAS = {
    Enrage = "Enrage", Recklessness = "Recklessness", SuddenDeath = "Sudden Death", Whirlwind = "Whirlwind",
    Avatar = "Avatar",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Recklessness"] = true, ["Avatar"] = true, ["Bladestorm"] = true, ["Odyn's Fury"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { Bloodthirst = true, RagingBlow = true, Execute = true, Recklessness = true, Avatar = true, Bladestorm = true,
                    OdynsFury = true, ThunderClap = true, Charge = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99FuryRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99FuryRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for FuryDebug)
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
-- the game's proc glow on a spell (Execute with Sudden Death, Thunder Blast)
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
-- cast tracking: Enrage / Recklessness / Avatar / Whirlwind / Bladestorm timers, encounters, combat start
---------------------------------------------------------------------------
local openerDone, combatStart = {}, nil
local enrageUntil, reckUntil, avatarUntil, bsUntil, wwUntil, wwStacks = 0, 0, 0, 0, 0, 0
local lastAnnounced
local encName, encID
local inEncounter = false
-- attacks that use up a Whirlwind stack
local WW_CONSUMERS = { ["Bloodthirst"] = true, ["Bloodbath"] = true, ["Raging Blow"] = true, ["Crushing Blow"] = true,
                       ["Rampage"] = true, ["Execute"] = true, ["Onslaught"] = true }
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
        enrageUntil, reckUntil, avatarUntil, bsUntil, wwUntil, wwStacks = 0, 0, 0, 0, 0, 0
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
    if name == NAMES.Whirlwind or name == NAMES.ThunderClap or name == NAMES.ThunderBlast then
        wwUntil, wwStacks = now + CFG.WW_DURATION, CFG.WW_STACKS
    elseif WW_CONSUMERS[name] then
        if wwStacks > 0 then wwStacks = wwStacks - 1 end
    end
    if name == NAMES.Rampage then
        enrageUntil = now + CFG.ENRAGE_DURATION
    elseif name == NAMES.Recklessness then
        reckUntil = now + CFG.RECK_DURATION
    elseif name == NAMES.Avatar then
        avatarUntil = now + CFG.AVATAR_DURATION
    elseif name == NAMES.Bladestorm then
        bsUntil = now + CFG.BLADESTORM_TIME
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.FuryBoss(true) to test)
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
MaxDps.FuryBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.FuryTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.FuryDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.FuryEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
MaxDps.FuryBuild = function(b)
    CFG.BUILD = (b == "slayer" or b == "thane") and b or nil
    out("build: " .. (CFG.BUILD or "auto (from your hero talents)"))
end
MaxDps.FuryDebug = function()
    out(string.format("boss=%s (%s)  build=%s", tostring(dbg.boss), tostring(dbg.bossSrc), tostring(dbg.build)))
    MaxDps.FuryEncounter()
    out(string.format("targets=%s list=%s icon=%s rage=%s target health=%s%%",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.rage), tostring(dbg.hpPct and math.floor(dbg.hpPct) or "hidden")))
    out(string.format("enrage=%s (%.1fs)  recklessness=%s  avatar=%s  suddenDeath=%s  whirlwind buff=%s (stacks %s)  bladestorm running=%s",
        tostring(dbg.enrage), dbg.enrageLeft or 0, tostring(dbg.reck), tostring(dbg.avatar), tostring(dbg.sd),
        tostring(dbg.ww), tostring(dbg.wwStacks), tostring(dbg.bsOn)))
    out(string.format("button overrides: Bloodbath=%s  Crushing Blow=%s  Thunder Blast=%s",
        tostring(dbg.bloodbath), tostring(dbg.crushing), tostring(dbg.tblast)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "Recklessness", "Avatar", "Bladestorm", "OdynsFury", "Bloodthirst", "RagingBlow", "ThunderClap" }) do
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
-- your buff: up, seconds left (nil = unknown); real aura when readable, else Cooldown Manager, else own timer
local function buffLeft(key, backupUntil, now)
    local id = AURA_ID[key]
    local a = id and C_UnitAuras.GetPlayerAuraBySpellID and safe(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if a == nil or isSecret(a) then a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", AURAS[key], "HELPFUL") end
    if a ~= nil and not isSecret(a) then
        local exp = num(a.expirationTime)
        return true, exp and (exp == 0 and 999 or math.max(0, exp - now)) or nil, num(a.applications), "aura"
    end
    if a == nil and not InCombatLockdown() then return false, 0, 0, "aura" end
    if viewerBuffActive(AURAS[key]) == true then
        local left = backupUntil and backupUntil > now and (backupUntil - now) or nil
        return true, left, nil, "Cooldown Manager"
    end
    if backupUntil and backupUntil > now then return true, backupUntil - now, nil, "your casts" end
    return false, 0, nil, "your casts"
end

function Warrior:Fury()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast / Bladestorm: a spell ready by then counts as ready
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
    local function usableNow(k)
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
    local rage = num(UnitPower("player", (Enum and Enum.PowerType and Enum.PowerType.Rage) or 1))
    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] then return false end
        if k == "Bladestorm" and bsOn then return false end
        if not usable(k) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            if r > shift + 0.05 then return false end
        end
        if k == "Rampage" then
            -- Rampage costs rage: the game's "usable" answer, or 80 rage when it's hidden
            local u = usableNow("Rampage")
            if u == false then return false end
            if u == nil and rage ~= nil and rage < 80 then return false end
        end
        return true
    end

    local targets = countTargets()

    -- hero tree: Slayer (Slayer's Dominance / Bladestorm) or Mountain Thane (Lightning Strikes / Thunder Blast)
    local build = CFG.BUILD
    if not build then
        if known(HERO_ID.LightningStrikes) then build = "thane"
        elseif known(HERO_ID.SlayersDominance) then build = "slayer"
        elseif have("ThunderBlast") then build = "thane"
        else build = "slayer" end
    end

    -- target health (hidden in some fights); Massacre moves the execute phase to 35%
    local hpPct
    do
        local h, hm = num(UnitHealth("target")), num(UnitHealthMax("target"))
        if h and hm and hm > 0 then hpPct = 100 * h / hm end
    end
    local exPct = (known(206315) or known(281001)) and CFG.EXECUTE_PCT or 20

    -- buttons the game changed: Bloodthirst -> Bloodbath, Raging Blow -> Crushing Blow, Thunder Clap -> Thunder Blast
    local function overOf(k)
        return FindSpellOverrideByID and num(safe(FindSpellOverrideByID, ids[k])) or nil
    end
    local btOver, rbOver, tcOver = overOf("Bloodthirst"), overOf("RagingBlow"), overOf("ThunderClap")
    local bloodbath = btOver ~= nil and btOver == ids.Bloodbath
    local crushing = rbOver ~= nil and rbOver == ids.CrushingBlow
    local tblast = (tcOver ~= nil and tcOver == ids.ThunderBlast) or overlayed(ids.ThunderBlast) or overlayed(ids.ThunderClap)

    -- buffs
    local enrUp, enrLeft = buffLeft("Enrage", enrageUntil, now)
    local reck = buffLeft("Recklessness", reckUntil, now)
    if bloodbath or crushing then reck = true end       -- those buttons only change in Recklessness
    local avatarUp, avatarLeft = buffLeft("Avatar", avatarUntil, now)
    local wwUp, _, wwSt = buffLeft("Whirlwind", wwUntil, now)
    if wwSt == nil then wwSt = wwUp and wwStacks or 0 end
    if wwUp and wwSt == 0 and wwStacks == 0 then wwUp = false end
    -- Sudden Death: the proc glow on Execute, the buff, or Execute usable above the execute health
    local sd = false
    for _, id in ipairs(EXECUTE_IDS) do if overlayed(id) then sd = true end end
    if overlayed(ids.Execute) then sd = true end
    if buffLeft("SuddenDeath", nil, now) then sd = true end
    local exUsable = usableNow("Execute")
    if not sd and exUsable == true and hpPct and hpPct > exPct then sd = true end
    -- Execute allowed: Sudden Death, target in execute health, or (health hidden) the game says it's usable
    local exOK = sd or (hpPct ~= nil and hpPct <= exPct) or (hpPct == nil and exUsable == true)
    local enrageLow = not enrUp or (enrLeft ~= nil and enrLeft < CFG.ENRAGE_REFRESH + shift)
    local rage100 = rage ~= nil and rage >= CFG.RAMPAGE_RAGE

    -- Bloodbath / Crushing Blow / Thunder Blast use the base spell's cooldown
    local function bb() return bloodbath and ready("Bloodthirst") and "Bloodthirst" or nil end
    local function cb() return crushing and ready("RagingBlow") and "RagingBlow" or nil end
    local function tb()
        if not tblast then return nil end
        if ready("ThunderClap") then return "ThunderClap" end
        if have("ThunderBlast") and ready("ThunderBlast") then return "ThunderBlast" end
    end
    local function plain(k)          -- Bloodthirst / Raging Blow while they aren't changed
        if k == "Bloodthirst" and bloodbath then return nil end
        if k == "RagingBlow" and crushing then return nil end
        return ready(k) and k or nil
    end

    local function slayerST()
        if ready("Recklessness") then return "Recklessness" end
        if ready("Avatar") then return "Avatar" end
        if enrageLow and ready("Rampage") then return "Rampage" end
        if reck and rage100 and ready("Rampage") then return "Rampage" end
        if reck and ready("Bladestorm") and ready("Rampage") then return "Rampage" end
        if reck and ready("Bladestorm") then return "Bladestorm" end
        if reck and sd and ready("Execute") then return "Execute" end
        local k = cb() if k then return k end
        if reck and ready("OdynsFury") then return "OdynsFury" end
        if reck and exOK and ready("Execute") then return "Execute" end
        k = bb() if k then return k end
        if rage100 and ready("Rampage") then return "Rampage" end
        if exOK and ready("Execute") then return "Execute" end
        if ready("OdynsFury") then return "OdynsFury" end
        k = plain("RagingBlow") if k then return k end
        if ready("Rampage") then return "Rampage" end
        k = plain("Bloodthirst") if k then return k end
        if ready("Whirlwind") then return "Whirlwind" end
    end
    local function slayerAoE()
        if not wwUp and ready("Whirlwind") then return "Whirlwind" end
        if ready("Recklessness") then return "Recklessness" end
        if ready("Avatar") then return "Avatar" end
        if ready("Rampage") then return "Rampage" end
        if reck and ready("Bladestorm") then return "Bladestorm" end
        if sd and ready("Execute") then return "Execute" end
        if ready("OdynsFury") then return "OdynsFury" end
        local k = cb() if k then return k end
        k = bb() if k then return k end
        if exOK and ready("Execute") then return "Execute" end
        k = plain("RagingBlow") if k then return k end
        k = plain("Bloodthirst") if k then return k end
        if ready("Whirlwind") then return "Whirlwind" end
    end
    local function thaneST()
        if ready("Recklessness") then return "Recklessness" end
        if ready("Avatar") then return "Avatar" end
        if (enrageLow or rage100) and ready("Rampage") then return "Rampage" end
        if reck then local k = bb() if k then return k end end
        if avatarUp and avatarLeft and avatarLeft < 2 then local k = tb() if k then return k end end
        local k = cb() if k then return k end
        k = bb() if k then return k end
        if reck and ready("Rampage") then return "Rampage" end
        k = tb() if k then return k end
        k = plain("RagingBlow") if k then return k end
        if ready("Rampage") then return "Rampage" end
        k = plain("Bloodthirst") if k then return k end
        if exOK and ready("Execute") then return "Execute" end
        if ready("OdynsFury") then return "OdynsFury" end
        if ready("ThunderClap") then return "ThunderClap" end
    end
    local function thaneAoE()
        if ready("OdynsFury") then return "OdynsFury" end
        if ready("Recklessness") then return "Recklessness" end
        if ready("Avatar") then return "Avatar" end
        if not enrUp and ready("Rampage") then return "Rampage" end
        local k = tb() if k then return k end
        if not wwUp and ready("ThunderClap") then return "ThunderClap" end
        if (enrageLow or rage100) and ready("Rampage") then return "Rampage" end
        k = bb() if k then return k end
        k = cb() if k then return k end
        if reck and ready("Rampage") then return "Rampage" end
        if avatarUp and ready("ThunderClap") then return "ThunderClap" end
        k = plain("Bloodthirst") if k then return k end
        if exOK and ready("Execute") then return "Execute" end
        if ready("Rampage") then return "Rampage" end
        if ready("ThunderClap") then return "ThunderClap" end
        k = plain("RagingBlow") if k then return k end
        if ready("Whirlwind") then return "Whirlwind" end
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    elseif isBoss then isAoe = targets >= CFG.BOSS_AOE_TARGETS
    else isAoe = targets >= CFG.AOE_TARGETS end

    -- opener: Charge while the target is in Charge range, then the priority
    local key, list
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    local chargeInRange = bool(safe(C_Spell.IsSpellInRange, ids.Charge, "target")) == true
    local openerOn = CFG.OPENER and hasTarget and (not inCombat or (combatStart and now - combatStart <= CFG.OPENER_MAX))
    if openerOn and not openerDone.Charge and chargeInRange and ready("Charge") then key, list = "Charge", "opener" end
    if not key then
        if build == "thane" then
            if isAoe then key, list = thaneAoE(), "Mountain Thane AoE" else key, list = thaneST(), "Mountain Thane single target" end
        else
            if isAoe then key, list = slayerAoE(), "Slayer AoE" else key, list = slayerST(), "Slayer single target" end
        end
    end
    if not key then list = "waiting (nothing ready - icon empty)" end

    local modeText = isAoe and "AoE" or "Single target"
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
    dbg.boss, dbg.bossSrc, dbg.build = isBoss, bossSrc, build
    dbg.targets, dbg.list, dbg.spell, dbg.rage, dbg.hpPct = targets, list, spell, rage, hpPct
    dbg.enrage, dbg.enrageLeft, dbg.reck, dbg.avatar, dbg.sd = enrUp, enrLeft, reck, avatarUp, sd
    dbg.ww, dbg.wwStacks, dbg.bsOn = wwUp, wwSt, bsOn
    dbg.bloodbath, dbg.crushing, dbg.tblast = bloodbath, crushing, tblast

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
