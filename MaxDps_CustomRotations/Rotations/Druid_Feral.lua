-- generated from MaxDps_Druid/Specialization/Feral.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Druid", "Feral", function(...)
local _, addonTable = ...
local Druid = addonTable.Druid
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Feral Druid for MaxDps_Druid (Midnight) - modified module.
     Replaces MaxDps_Druid\Specialization\Feral.lua. Turn OFF any Feral custom rotation.

     * Main icon: the single target or AoE priority (AoE at 2+ targets on trash,
       4+ on bosses, per-boss rules below). Cooldowns (Tiger's Fury,
       Berserk, Convoke the Spirits, Feral Frenzy / Frantic Frenzy) are only suggested when the GAME
       says they're ready - never guessed. Priorities follow your guide: cooldowns, then finishers, then
       builders. Berserk waits for Tiger's Fury; Convoke needs Rip, Tiger's Fury and Berserk.
     * Not in Cat Form: Cat Form is suggested first.
     * Buffs in combat: put Apex Predator's Craving, Tiger's Fury, Berserk, Clearcasting and
       Sudden Ambush in Blizzard's Cooldown Manager (Tracked Buffs). Rip, Rake and Moonfire on the
       target are read from the target when the game allows, otherwise from your own casts.

     Commands: /run MaxDps.FeralTargets(n) (nil = auto)   /run MaxDps.FeralDummyMode()   /run MaxDps.FeralDebug()
               /run MaxDps.FeralBoss(true|false|nil)   /run MaxDps.FeralEncounter()
]]

local CFG = {
    AOE_TARGETS          = 2,    -- AoE priority at this many targets or more (trash)
    BOSS_AOE_TARGETS     = 4,    -- bosses without a rule below: AoE priority at this many targets or more
    FINISH_CP            = 5,    -- finishers (Rip, Ferocious Bite, Primal Wrath) at this many combo points
    BITE_MIN_ENERGY      = 50,   -- Ferocious Bite needs this much energy (Druid of the Claw rotation)
    BUILD                = "auto", -- "auto" (from your hero talents), "dotc" (Mythic+) or "wildstalker" (raid)
    AOE_OPENER_TIME      = 12,   -- AoE pull (both builds): build the first 5 CP with Rake before Tiger's Fury
    RIP_PANDEMIC         = 7.2,  -- "Rip in pandemic": this many seconds or less left
    RAKE_PANDEMIC        = 4.5,  -- "Rake in pandemic"
    MF_PANDEMIC          = 5.4,  -- "Moonfire in pandemic"
    PW_REFRESH           = 6.5,  -- AoE: Primal Wrath when Rip has this many seconds or less (don't Bite under it)
    CONVOKE_LENGTH       = 4,    -- Convoke only if Rip lasts longer than the channel
    FF_HOLD_FOR_TF       = 5,    -- AoE: hold Frantic Frenzy for Tiger's Fury at most this long
    TF_DELAY_FOR_FF      = 2,    -- AoE: hold Tiger's Fury up to this long so Frantic Frenzy comes up inside it
    TF_DURATION          = 10,   -- Tiger's Fury duration (backup timer, and the Frantic Frenzy delay check)
    BERSERK_DURATION     = 15,   -- Berserk backup timer
    RAKE_MAX_TARGETS     = nil,  -- AoE: Rake only up to this many targets (nil = from your talents, per the guide)
    RIP_BASE             = 4,    -- backup Rip duration: base + per combo point
    RIP_PER_CP           = 4,
    PW_RIP_BASE          = 2,    -- backup Rip duration from Primal Wrath
    PW_RIP_PER_CP        = 2,
    RAKE_DURATION        = 15,   -- backup timers
    MF_DURATION          = 18,
    TF_SNAPSHOT          = 1.15, -- snapshot strength with Tiger's Fury
    STEALTH_SNAPSHOT     = 1.6,  -- Rake from stealth (Prowl). Sudden Ambush no longer snapshots Rake
    SUGGEST_CAT_FORM     = true, -- suggest Cat Form when you're not in it
    RANGE_SPELL          = "Skull Bash", -- enemies must be in range of this spell to count (13 yd)
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.3,    -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_BOSS           = nil,  -- true / false forces boss or trash; resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    TF_COOLDOWN          = 30,    -- after you cast Tiger's Fury it isn't shown again for this long (game hides the timer)
    FRENZY_COOLDOWN      = 45,    -- same for Feral / Frantic Frenzy
    SHOW_POOL_TARGET     = false, -- pooling energy: false = empty icon until it's ready, true = show the ability you're pooling for
    ANNOUNCE_SWITCH      = true, -- chat line when the priority changes (and at the start of each fight)
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.FeralEncounter()
--   aoeAt = n           : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
-- Dungeon rules from the top 5 Feral logs of the season in each dungeon (40 runs, +24/+25).
local DAZAR   = { aoeAt = 2, label = "King Dazar" }
local TRINITY = { aoeAt = 3, label = "Lightblossom Trinity" }
local ENCOUNTERS = {
    ["Ula'tek"] = { aoeAt = 3 },   -- stay on the boss with 1-2 adds; Swipe / Primal Wrath at 3+
    -- AoE from 2 targets
    ["King Dazar"] = DAZAR, ["Dazar, The First King"] = DAZAR, ["T'zala"] = DAZAR,
    ["Atroxus"]              = { aoeAt = 2 },
    ["Avatar of Sethraliss"] = { aoeAt = 2 },
    -- AoE from 3 targets
    ["Sentinel of Winter"]   = { aoeAt = 3 },
    ["Kokia Blazehoof"]      = { aoeAt = 3 },
    ["Merektha"]             = { aoeAt = 3 },
    ["The Writhing Coil"]    = { aoeAt = 3 },
    ["Uncoiled Writhe"]      = { aoeAt = 3, label = "The Writhing Coil" },
    ["Lightblossom Trinity"] = TRINITY, ["Meittik"] = TRINITY, ["Lekshi"] = TRINITY, ["Kezkitt"] = TRINITY,
    -- always single target
    ["Rav'i"]                = { singleTarget = true },
    ["Melidrussa Chillworn"] = { singleTarget = true }, ["Melidrussa Chillworm"] = { singleTarget = true, label = "Melidrussa Chillworn" },
    ["Mchimba the Embalmer"] = { singleTarget = true }, ["Mchimba"] = { singleTarget = true, label = "Mchimba the Embalmer" },
    -- every other boss: AoE at CFG.BOSS_AOE_TARGETS (4+)
}

local NAMES = {
    FerociousBite = "Ferocious Bite", Rip = "Rip", TigersFury = "Tiger's Fury", Berserk = "Berserk",
    Convoke = "Convoke the Spirits", Rake = "Rake", Moonfire = "Moonfire", Shred = "Shred",
    PrimalWrath = "Primal Wrath", FeralFrenzy = "Feral Frenzy", FranticFrenzy = "Frantic Frenzy",
    Swipe = "Swipe", CatForm = "Cat Form",
}
local FALLBACK_ID = {
    FerociousBite = 22568, Rip = 1079, TigersFury = 5217, Berserk = 106951, Convoke = 391528, Rake = 1822,
    Moonfire = 155625, Shred = 5221, PrimalWrath = 285381, FeralFrenzy = 274837, FranticFrenzy = 1243807,
    Swipe = 213764, CatForm = 768,
}
-- talents that change the priority (from your guide)
local TALENT = {
    Ravage = 441583, KillingStrikes = 441824, ClawRampage = 441835,      -- Druid of the Claw
    AshamanesGuidance = 391548, DoubleClawedRake = 391700,
    MercilessClaws = 231063, WildSlashes = 390864,
}
local LUNAR_INSPIRATION = 155580   -- talent that lets Moonfire be cast in Cat Form
local AURAS = {
    Apex = "Apex Predator's Craving", TigersFury = "Tiger's Fury", Berserk = "Berserk",
    Incarnation = "Incarnation: Avatar of Ashamane", Clearcasting = "Clearcasting", SuddenAmbush = "Sudden Ambush",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Tiger's Fury"] = true, ["Berserk"] = true, ["Convoke the Spirits"] = true,
                       ["Incarnation: Avatar of Ashamane"] = true, ["Feral Frenzy"] = true, ["Frantic Frenzy"] = true }
-- spells with a cooldown: only suggested when the game says they're ready
-- cooldowns that ignore the global cooldown: only suggested when ready right now
local OFF_GCD = { TigersFury = true, Berserk = true }
local TALENT_ONLY = { PrimalWrath = true, FeralFrenzy = true, FranticFrenzy = true, Convoke = true }
local COOLDOWNS = { TigersFury = true, Berserk = true, Convoke = true, FeralFrenzy = true, FranticFrenzy = true }
-- spells that need the energy now
local ENERGY = { FerociousBite = true, Rip = true, Rake = true, Moonfire = true, Shred = true, PrimalWrath = true,
                 Swipe = true, FeralFrenzy = true, FranticFrenzy = true }

-- energy costs, used when the game hides whether you can afford a spell (the game's own cost is read first)
local ENERGY_COST = { FerociousBite = 25, Rip = 20, Rake = 35, Moonfire = 30, Shred = 40, PrimalWrath = 20,
                      Swipe = 35, FeralFrenzy = 25, FranticFrenzy = 25 }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99FeralRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99FeralRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for FeralDebug)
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


-- returns up (true/false), expiration time or nil
-- other names a buff can show under (the Cooldown Manager lists Clearcasting as "Omen of Clarity")
local AURA_ALT = { Clearcasting = { "Omen of Clarity" } }
-- Cooldown Manager state of one buff: true = shown active, false = tracked but not active, nil = not tracked
local function viewerBuffState(name)
    local cv = C_CooldownViewer
    if not (cv and cv.GetCooldownViewerCooldownInfo) then return nil end
    local found = nil
    for _, vname in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[vname]
        local pool = viewer and viewer.itemFramePool
        if pool and pool.EnumerateActive then
            for item in pool:EnumerateActive() do
                local cid = item.GetCooldownID and num(safe(item.GetCooldownID, item))
                local info = cid and safe(cv.GetCooldownViewerCooldownInfo, cid)
                local sid = info and (num(info.overrideSpellID) or num(info.spellID))
                if sid and str(C_Spell.GetSpellName(sid)) == name then
                    if bool(item.isActive) == true then return true end
                    found = false
                end
            end
        end
    end
    return found
end
-- an alternative name is trusted only once it has been seen switching off (a real proc),
-- so an always-on passive (e.g. the Omen of Clarity talent) never counts as Clearcasting
local altSeenOff = {}
local buffSrc = {}
local function buff(key)
    local names = { AURAS[key] }
    for _, n in ipairs(AURA_ALT[key] or {}) do names[#names + 1] = n end
    local hidden = InCombatLockdown()
    for _, name in ipairs(names) do
        local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
        if a ~= nil and not isSecret(a) then buffSrc[key] = "aura" return true, num(a.expirationTime) end
        if a ~= nil then hidden = true end
    end
    if not hidden then buffSrc[key] = "not up" return false end
    if viewerBuffActive(AURAS[key]) == true then buffSrc[key] = "Cooldown Manager" return true end
    for _, name in ipairs(AURA_ALT[key] or {}) do
        local st = viewerBuffState(name)
        if st == false then altSeenOff[name] = true end
        if st == true then
            if altSeenOff[name] then buffSrc[key] = "Cooldown Manager (" .. name .. ")" return true end
            buffSrc[key] = name .. " always on: ignored (passive?)"
            return false
        end
    end
    buffSrc[key] = "not up"
    return false
end

---------------------------------------------------------------------------
-- cast tracking: Rip / Rake / Moonfire backups and snapshots on the target, TF / Berserk timers
---------------------------------------------------------------------------
local ripUntil, rakeUntil, mfUntil = 0, 0, 0
local rakeSnap, mfSnap = 1, 1        -- snapshot strength your current Rake / Moonfire was applied with
local tfUntil, berserkUntil = 0, 0
local tfCastAt, ffCastAt = -999, -999
local fightStart
local lastCastRaw = "none"
local lastCP = 0                      -- combo points before the last finisher (for the Rip backup timer)
local lastAnnounced
local encName, encID
local inEncounter = false

local function tfActive(now)
    if buff("TigersFury") then return true end
    return now < tfUntil
end
-- current snapshot strength for a new Rake / Moonfire
local function snapNow(now, forRake)
    local m = tfActive(now) and CFG.TF_SNAPSHOT or 1
    if forRake and bool(safe(IsStealthed)) == true then m = m * CFG.STEALTH_SNAPSHOT end
    return m
end

local channelSeen = nil   -- when we first saw the current channel (end time can be hidden)
-- downtime report: how long the icon was blank in a fight, and what it was waiting for
local downtime = { last = nil, total = 0, blank = 0, why = {}, tfWait = 0 }
local function downtimeReport()
    local d = downtime
    if d.total >= 10 then
        local parts = {}
        for k, v in pairs(d.why) do parts[#parts + 1] = { k, v } end
        table.sort(parts, function(a, b) return a[2] > b[2] end)
        local txt = {}
        for _, e in ipairs(parts) do txt[#txt + 1] = string.format("%s %.0fs", NAMES[e[1]] or e[1], e[2]) end
        out(string.format("fight %.0fs: waiting for energy %.0f%% (%.0fs)%s. Tiger's Fury shown but not pressed: %.1fs",
            d.total, d.blank / d.total * 100, d.blank,
            #txt > 0 and (" - waiting for energy for: " .. table.concat(txt, ", ")) or "", d.tfWait))
    end
    d.last, d.total, d.blank, d.tfWait = nil, 0, 0, 0
    wipe(d.why)
end

local castWatch = CreateFrame("Frame")
castWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castWatch:RegisterEvent("PLAYER_TARGET_CHANGED")
castWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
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
    elseif event == "PLAYER_TARGET_CHANGED" then
        ripUntil, rakeUntil, mfUntil, rakeSnap, mfSnap = 0, 0, 0, 1, 1
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        downtimeReport()
        lastAnnounced = nil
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
    if event == "UNIT_SPELLCAST_SUCCEEDED" then lastCastRaw = isSecret(sid) and "hidden" or tostring(sid) end
    sid = num(sid)
    local name = sid and str(C_Spell.GetSpellName(sid))
    if not name then return end
    if name == NAMES.Rip then
        ripUntil = now + CFG.RIP_BASE + CFG.RIP_PER_CP * math.max(lastCP, CFG.FINISH_CP)
    elseif name == NAMES.PrimalWrath then
        ripUntil = now + CFG.PW_RIP_BASE + CFG.PW_RIP_PER_CP * math.max(lastCP, CFG.FINISH_CP)
    elseif name == NAMES.Rake then
        rakeUntil, rakeSnap = now + CFG.RAKE_DURATION, snapNow(now, true)
    elseif name == NAMES.Moonfire then
        mfUntil, mfSnap = now + CFG.MF_DURATION, snapNow(now, false)
    elseif name == NAMES.TigersFury then
        tfUntil = now + CFG.TF_DURATION
        tfCastAt = now
    elseif name == NAMES.FeralFrenzy or name == NAMES.FranticFrenzy then
        ffCastAt = now
    elseif name == NAMES.Berserk or name == AURAS.Incarnation then
        berserkUntil = now + CFG.BERSERK_DURATION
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
            -- dummies you aren't targeting only count if they're AoE (Cleave) dummies: packed
            -- single-target dummies (e.g. in Silvermoon) would otherwise switch you to AoE
            if dummy and not isTarget and not uname:find("Cleave") then engaged = false end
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
local AUTO_AOE_AT = 2
local FORCED_AOE_COUNT = 2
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.FeralBoss(true) to test)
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
MaxDps.FeralBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.FeralTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.FeralDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.FeralEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
local function s1(v) return v == nil and "?" or (v >= 999 and "cd" or string.format("%.1f", v)) end
MaxDps.FeralDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.FeralEncounter()
    out(string.format("targets=%s list=%s icon=%s cp=%s energy=%s/%s catForm=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.cp), tostring(dbg.energy), tostring(dbg.energyMax), tostring(dbg.cat)))
    out(string.format("target: rip %ss  rake %ss (snap %.2f, now %.2f)  moonfire %ss (snap %.2f, now %.2f)  [%s]",
        s1(dbg.rip), s1(dbg.rake), dbg.rakeSnap or 1, dbg.rakeNow or 1, s1(dbg.mf), dbg.mfSnap or 1, dbg.mfNow or 1, tostring(dbg.dotSrc)))
    out(string.format("buffs: tigersFury=%s berserk=%s apex=%s clearcasting=%s  tigersFury in %ss  frenzy in %ss  lunarInspiration=%s",
        tostring(dbg.tf), tostring(dbg.bers), tostring(dbg.apex), tostring(dbg.cc), s1(dbg.tfIn), s1(dbg.ffIn), tostring(dbg.li)))
    out("ravage (Ferocious Bite turned into Ravage)=" .. tostring(dbg.ravage) .. "  suddenAmbush=" .. tostring(dbg.sa))
    out(string.format("talents: druidOfTheClaw=%s  ashamanesGuidance=%s  AoE Rake up to %s targets",
        tostring(dbg.dotc), tostring(dbg.ashamane), dbg.rakeMax and (dbg.rakeMax >= 99 and "any number of" or tostring(dbg.rakeMax)) or "?"))
    out("clearcasting from: " .. tostring(buffSrc.Clearcasting))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "TigersFury", "Berserk", "Convoke", "FeralFrenzy", "FranticFrenzy" }) do
        local r = dbg.cd and dbg.cd[k]
        if k == "TigersFury" then out("  last spell id from cast event: " .. tostring(dbg.lastCast)) out(string.format("  Tiger's Fury last cast seen: %s", dbg.tfSince and dbg.tfSince < 900 and string.format("%.1fs ago", dbg.tfSince) or "never (cast not detected)")) end
        out(string.format("  %s [%s]: %s", k, tostring(dbg.cdHow and dbg.cdHow[k]), r == nil and "hidden by game (not suggested)" or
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
function Druid:Feral()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    MaxDps.CustomPooling = false         -- true: the icon shows the spell you're pooling energy for
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()
    if inCombat then fightStart = fightStart or GetTime() else fightStart = nil end

    -- end of the current GCD: a cooldown that is up by then counts as ready (spell queue)
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
    local shift = shiftEnd - now
    local offShift = 0   -- off-GCD spells: ready now (or at the end of a channel)

    -- spells: your current version, only if known
    local ids, cdRem, cdHow = {}, {}, {}
    for k in pairs(NAMES) do ids[k] = idOf(k) end
    ids.Moonfire = FALLBACK_ID.Moonfire          -- the Cat Form Moonfire (Lunar Inspiration), never the caster one
    -- Moonfire in Cat Form only with the Lunar Inspiration talent (strict check: "known" can be
    -- true through regular Moonfire)
    local liTalent = safe(IsPlayerSpell, LUNAR_INSPIRATION)
    local lunarInsp
    if liTalent ~= nil and not isSecret(liTalent) then lunarInsp = liTalent == true
    else lunarInsp = known(LUNAR_INSPIRATION) end
    local function have(k)
        if k == "Moonfire" then return lunarInsp end
        -- talent spells: the game can call them "known" through a related spell when you
        -- don't have the talent (Primal Wrath, Frantic Frenzy), so trust only IsPlayerSpell
        if TALENT_ONLY[k] then
            local p = safe(IsPlayerSpell, ids[k])
            if p ~= nil and not isSecret(p) then return p == true end
        end
        -- known is enough: a spell inside a macro isn't seen "on your bars", and skipping it
        -- would hide it from the rotation
        return known(ids[k])
    end
    -- your energy, and free casts: Clearcasting (Shred / Swipe), Apex Predator's Craving (Ferocious Bite)
    local energyNow = num(UnitPower("player", Enum.PowerType.Energy))
    local ccNow, apexNow = buff("Clearcasting"), buff("Apex")
    local function costOf(k)
        local costs = safe(C_Spell.GetSpellPowerCost, ids[k])
        if type(costs) == "table" then
            for _, c in ipairs(costs) do
                local t, amt = num(c.type), num(c.cost)
                if amt and (t == nil or t == Enum.PowerType.Energy) then return amt end
            end
        end
        return ENERGY_COST[k]
    end
    local function usable(k, strict)   -- strict: also needs the energy now
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, ids[k])
        local ub = ok and bool(u)
        if ub == false then return not strict and bool(noPower) == true end
        if ub == true then return true end          -- the game's answer (includes free Clearcasting casts)
        -- the game hides it: check the energy ourselves
        if strict and energyNow then
            if (k == "Shred" or k == "Swipe") and ccNow then return true end
            if k == "FerociousBite" and apexNow then return true end
            local cost = costOf(k)
            if cost and energyNow < cost then return false end
        end
        return true
    end
    local function cd(k)
        if cdRem[k] == nil then
            local r, how = remainsNow(ids[k], now)
            cdRem[k] = r or false
            cdHow[k] = how
        end
        return cdRem[k] or nil
    end
    local poolPass = false   -- true: find the ability you're pooling energy for (energy ignored)
    local function ready(k)
        if not have(k) then return false end
        if not usable(k, ENERGY[k] and not poolPass) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            -- Tiger's Fury: the game can report it ready right after you press it (timer hidden).
            -- Trust only a real cooldown time within TF_COOLDOWN of your last cast.
            -- (in combat the game can report only the GCD for them, which reads as "ready";
            -- so after your cast they stay hidden for their whole cooldown, whatever it says)
            if k == "TigersFury" then
                if now - tfCastAt < CFG.TF_COOLDOWN - 0.2 then return false end
                if buff("TigersFury") then return false end   -- its buff is up: it was just cast
            end
            if (k == "FeralFrenzy" or k == "FranticFrenzy") and now - ffCastAt < CFG.FRENZY_COOLDOWN - 0.2 then
                return false
            end
            -- off-GCD cooldowns must be up NOW (the rest only need to be up when the GCD ends)
            return r <= (OFF_GCD[k] and offShift or shift) + 0.05
        end
        return true
    end

    -- channeling (Convoke the Spirits): show the spell to press when the channel ends.
    -- The rotation looks ahead to the end of the channel (cooldowns ready by then count).
    -- If the game hides the end time, it's timed from when the channel started (Convoke: 4s).
    local channeling = false
    do
        local chOk, chName, _, _, _, chEnd = pcall(UnitChannelInfo, "player")
        if chOk and type(chName) ~= "nil" then
            channeling = true
            channelSeen = channelSeen or now
            local e = num(chEnd)
            local left
            if e and e > 0 and e / 1000 > now then left = e / 1000 - now
            else left = math.max(0, channelSeen + CFG.CONVOKE_LENGTH - now) end
            shift = math.max(shift, left)
            offShift = left
        else
            channelSeen = nil
        end
    end

    local targets = countTargets()
    local cp = num(UnitPower("player", Enum.PowerType.ComboPoints))
    if cp and cp > 0 then lastCP = cp end   -- keep the last non-zero value: a finisher spends them all
    local energy = num(UnitPower("player", Enum.PowerType.Energy))
    local energyMax = num(UnitPowerMax("player", Enum.PowerType.Energy))
    local form = num(safe(GetShapeshiftFormID))
    local inCat = (form == nil) or form == 1             -- 1 = Cat Form (nil: can't tell, assume yes)
    local finisher = cp ~= nil and cp >= CFG.FINISH_CP
    local biteEnergy = energy == nil or energy >= CFG.BITE_MIN_ENERGY

    local ripLeft, dotSrc = targetDebuff(NAMES.Rip, ripUntil, now)
    local rakeLeft = targetDebuff(NAMES.Rake, rakeUntil, now)
    local mfLeft = targetDebuff(NAMES.Moonfire, mfUntil, now)
    local ripUp = ripLeft > shift
    local ripPandemic = ripLeft <= CFG.RIP_PANDEMIC + shift

    local tfUp = tfActive(now)
    local berserkUp = buff("Berserk") or buff("Incarnation") or now < berserkUntil
    local apex = buff("Apex")
    -- Ravage (Druid of the Claw): Ferocious Bite's button has turned into Ravage
    local ravage = false
    do
        local over = ids.FerociousBite and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, ids.FerociousBite))
        if over and over ~= 0 and over ~= ids.FerociousBite then
            local n = str(safe(C_Spell.GetSpellName, over))
            ravage = (n == nil) or n == "Ravage"
        end
    end
    local cc = buff("Clearcasting")
    local tfIn = known(ids.TigersFury) and cd("TigersFury") or nil
    local tfReady = ready("TigersFury")
    -- Feral Frenzy, or Frantic Frenzy if that's the version you have
    -- the Frenzy you actually have talented (the game can call Frantic Frenzy "known" through Feral Frenzy)
    local function talented(k) return safe(IsPlayerSpell, ids[k]) == true end
    local FF = (talented("FeralFrenzy") and "FeralFrenzy") or (talented("FranticFrenzy") and "FranticFrenzy")
        or (have("FeralFrenzy") and "FeralFrenzy") or "FranticFrenzy"
    local ffIn = have(FF) and cd(FF) or nil

    local rakeNow, mfNow = snapNow(now, true), snapNow(now, false)
    local saUp = buff("SuddenAmbush")
    local stealthed = bool(safe(IsStealthed)) == true
    -- talents (your guide's Rake target limit and Convoke rules)
    local dotc = known(TALENT.Ravage) or known(TALENT.KillingStrikes) or known(TALENT.ClawRampage)
    local ashamane = known(TALENT.AshamanesGuidance)
    local rakeMax = CFG.RAKE_MAX_TARGETS
    if not rakeMax then
        local mc, ws = known(TALENT.MercilessClaws), known(TALENT.WildSlashes)
        if known(TALENT.DoubleClawedRake) or not dotc then rakeMax = 99    -- Wildstalker / Double-Clawed Rake: always
        elseif mc and ws then rakeMax = 5
        elseif ws then rakeMax = 8
        else rakeMax = 99 end
    end

    -- Rake / Moonfire: missing or pandemic, or (single target) a stronger snapshot
    local function rakeNeeded(allowClip)
        if rakeLeft <= CFG.RAKE_PANDEMIC + shift then return true end
        return allowClip and rakeNow > rakeSnap + 0.01
    end
    local function mfNeeded()
        if mfLeft <= CFG.MF_PANDEMIC + shift then return true end
        return mfNow > mfSnap + 0.01
    end
    local notFull = cp == nil or cp < CFG.FINISH_CP
    -- Convoke: Rip outlasts the channel, Tiger's Fury up, Berserk up (TF only with Ashamane's Guidance)
    -- AoE opener (both guides): Rake to 5 CP first, then Tiger's Fury + Primal Wrath, Berserk, Frenzy
    local aoeOpener = inCombat and fightStart and (now - fightStart) < CFG.AOE_OPENER_TIME
        and not ripUp and not finisher
    -- Convoke: single target with Berserk + Tiger's Fury; AoE with Tiger's Fury (guide)
    local function convokeOK(aoeMode)
        if not ready("Convoke") then return false end
        if ripLeft <= CFG.CONVOKE_LENGTH + shift then return false end
        if not tfUp then return false end
        if aoeMode then return true end
        if not berserkUp and not ashamane then return false end
        return true
    end
    -- highest priority: cooldowns
    local function cooldowns(aoeMode)
        if aoeMode and aoeOpener then return nil end   -- opener: build 5 CP before cooldowns
        if tfReady then
            if aoeMode then
                -- AoE: never before the pull (Killing Strikes); may wait up to TF_DELAY_FOR_FF so
                -- Frantic Frenzy lands inside it
                local late = ffIn and ffIn < 999 and (ffIn - CFG.TF_DURATION)
                local hold = late and late > 0 and late <= CFG.TF_DELAY_FOR_FF
                if inCombat and not hold then return "TigersFury" end
            else
                return "TigersFury"
            end
        end
        if tfUp and ready("Berserk") then return "Berserk" end         -- held until synced with Tiger's Fury
        if ready(FF) and notFull then
            -- AoE: sync with Tiger's Fury, but never hold more than FF_HOLD_FOR_TF seconds
            local holdFF = aoeMode and not tfUp and tfIn ~= nil and tfIn <= CFG.FF_HOLD_FOR_TF
            if not holdFF then return FF end
        end
        if notFull and convokeOK(aoeMode) then return "Convoke" end
    end

    local function singleTarget()
        -- if you're in Prowl: Tiger's Fury, then Rake from stealth (the stronger opener Rake)
        if stealthed then
            if tfReady then return "TigersFury" end
            if rakeNeeded(true) and ready("Rake") then return "Rake" end
        end
        local c = cooldowns(false); if c then return c end                                          -- cooldowns
        if apex and ready("FerociousBite") then return "FerociousBite" end                         -- Apex Bite
        if finisher and ripPandemic and ready("Rip") then return "Rip" end                         -- Rip missing / pandemic
        if ravage and finisher and ripUp and ready("FerociousBite") then return "FerociousBite" end -- Ravage
        if finisher and biteEnergy and ripUp and ready("FerociousBite") then return "FerociousBite" end -- Bite 5 CP + 50 energy
        -- builders only below full combo points (at full: pool for the finisher instead)
        if notFull and saUp and ready("Shred") then return "Shred" end                             -- Sudden Ambush: Shred
        if notFull and rakeNeeded(true) and ready("Rake") then return "Rake" end                  -- Rake (clip if stronger)
        if notFull and mfNeeded() and ready("Moonfire") then return "Moonfire" end                -- Moonfire (Lunar Inspiration)
        if notFull and ready("Shred") then return "Shred" end                                     -- Shred
    end
    local function aoe()
        local c = cooldowns(true); if c then return c end                                           -- cooldowns
        if apex and ready("FerociousBite") then return "FerociousBite" end                         -- Apex Bite
        if finisher and tfReady and inCombat and not ripUp then return "TigersFury" end            -- opener: TF right before Primal Wrath
        if finisher and ripLeft <= CFG.PW_REFRESH + shift and ready("PrimalWrath") then            -- Primal Wrath < 6.5s
            return "PrimalWrath" end
        if ravage and finisher and ready("FerociousBite") then return "FerociousBite" end         -- Ravage
        if finisher and biteEnergy and ripUp and ready("FerociousBite") then return "FerociousBite" end -- Bite 5 CP + 50 energy
        if finisher and ready("PrimalWrath") then return "PrimalWrath" end                        -- full CP, short on energy for Bite: don't wait
        if not have("PrimalWrath") then                                                            -- no Primal Wrath talent:
            if finisher and ripPandemic and ready("Rip") then return "Rip" end                    --   Rip your target
            if finisher and ripUp and ready("FerociousBite") then return "FerociousBite" end      --   then Bite, no waiting
        end
        if notFull and dotc and berserkUp and ready("Swipe") then return "Swipe" end              -- Claw Rampage (DotC)
        if notFull and cc and ready("Swipe") then return "Swipe" end                              -- Clearcasting
        if notFull and saUp and ready("Swipe") then return "Swipe" end                            -- Sudden Ambush: never on Rake
        if notFull and targets <= rakeMax and rakeNeeded(false) and ready("Rake") then return "Rake" end -- Rake, no clipping
        if notFull and ready("Swipe") then return "Swipe" end                                     -- Swipe
    end

    -----------------------------------------------------------------------
    -- Wildstalker (raid) rotation, from the Icy Veins Wildstalker guide.
    -- Used when you don't have Druid of the Claw talents; the functions above stay the
    -- Druid of the Claw (Mythic+) rotation.
    -----------------------------------------------------------------------
    local function talentedHero(id) return safe(IsPlayerSpell, id) == true end
    local isDotC = talentedHero(TALENT.Ravage) or talentedHero(TALENT.KillingStrikes) or talentedHero(TALENT.ClawRampage)
    local build = CFG.BUILD
    if build ~= "dotc" and build ~= "wildstalker" then build = isDotC and "dotc" or "wildstalker" end

    local function wsConvokeOK(aoeMode)            -- ST: with Berserk + Tiger's Fury; AoE: Tiger's Fury
        if not ready("Convoke") or not tfUp then return false end
        if aoeMode then return true end
        return ripUp and (berserkUp or ashamane)
    end
    -- AoE opener: Rake to 5 CP first, then Tiger's Fury + Primal Wrath, Berserk, Frenzy, Bite, Convoke
    local wsAoeOpener = aoeOpener
    local function wsCooldowns(aoeMode)
        if aoeMode and wsAoeOpener then return nil end
        if tfReady and (inCombat or not aoeMode) then return "TigersFury" end     -- Tiger's Fury on cooldown
        if tfUp and ready("Berserk") then return "Berserk" end                     -- Berserk with Tiger's Fury
        if tfUp and notFull and ready(FF) then return FF end                       -- Feral Frenzy during Tiger's Fury
    end
    local function wsSingle()
        if stealthed then                                                           -- opener: Prowl > TF + Rake
            if tfReady then return "TigersFury" end
            if rakeNeeded(true) and ready("Rake") then return "Rake" end
        end
        local c = wsCooldowns(false); if c then return c end
        if apex and ready("FerociousBite") then return "FerociousBite" end         -- Apex Predator's Craving (free)
        if finisher and ripPandemic and ready("Rip") then return "Rip" end         -- Rip missing / pandemic
        if notFull and wsConvokeOK(false) then return "Convoke" end               -- Convoke with Berserk + TF
        if finisher and ripUp and ready("FerociousBite") then return "FerociousBite" end -- Bite at 5 CP with Rip
        if notFull and rakeNeeded(true) and ready("Rake") then return "Rake" end  -- Rake missing / pandemic
        if notFull and mfNeeded() and ready("Moonfire") then return "Moonfire" end -- Moonfire (Lunar Inspiration)
        if notFull and ready("Shred") then return "Shred" end                     -- Shred
    end
    local function wsAoe()
        local c = wsCooldowns(true); if c then return c end
        if apex and ready("FerociousBite") then return "FerociousBite" end
        if finisher and tfReady and inCombat and not ripUp then return "TigersFury" end -- opener: TF right before Primal Wrath
        if finisher and ripLeft <= CFG.PW_REFRESH + shift and ready("PrimalWrath") then return "PrimalWrath" end
        if finisher and not have("PrimalWrath") and ripPandemic and ready("Rip") then return "Rip" end
        if notFull and wsConvokeOK(true) then return "Convoke" end                -- Convoke with TF
        if finisher and ripUp and ready("FerociousBite") then return "FerociousBite" end -- Bite at 5 CP with Rips
        if finisher and ready("PrimalWrath") then return "PrimalWrath" end
        if notFull and targets <= rakeMax and rakeNeeded(false) and ready("Rake") then return "Rake" end -- Rake (cycle targets)
        if notFull and mfNeeded() and ready("Moonfire") then return "Moonfire" end -- Moonfire (cycle targets)
        if notFull and ready("Swipe") then return "Swipe" end                     -- Swipe
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    elseif isBoss then isAoe = targets >= CFG.BOSS_AOE_TARGETS
    else isAoe = targets >= CFG.AOE_TARGETS end

    local key, list
    if CFG.SUGGEST_CAT_FORM and not inCat and have("CatForm") then
        key, list = "CatForm", "not in Cat Form"
    elseif build == "wildstalker" then
        if isAoe then key, list = wsAoe(), "AoE (Wildstalker)" else key, list = wsSingle(), "single target (Wildstalker)" end
    elseif isAoe then
        key, list = aoe(), "AoE"
    else
        key, list = singleTarget(), "single target"
    end
    -- nothing affordable right now: pooling energy. The icon stays empty (CFG.SHOW_POOL_TARGET = true
    -- shows the ability you're pooling for instead); FeralDebug names it either way.
    local pooling, poolName, shownPool = false, nil, false
    if not key and list ~= "not in Cat Form" then
        poolPass = true
        local savedBite = biteEnergy
        biteEnergy = true
        local poolFor
        if isAoe then poolFor = aoe() else poolFor = singleTarget() end
        poolPass, biteEnergy = false, savedBite
        poolFor = poolFor or (isAoe and have("Swipe") and "Swipe") or "Shred"
        poolName = poolFor
        list = list .. " (pooling energy for " .. (NAMES[poolFor] or poolFor) .. ")"
        if CFG.SHOW_POOL_TARGET then key = poolFor shownPool = true else pooling = true end
    end
    if not pooling then key = key or (isAoe and have("Swipe") and "Swipe") or "Shred" end

    -- downtime report (printed when combat ends)
    if inCombat then
        local d = downtime
        if d.last then
            local step = math.min(now - d.last, 0.5)
            d.total = d.total + step
            if pooling or shownPool then
                d.blank = d.blank + step
                if poolName then d.why[poolName] = (d.why[poolName] or 0) + step end
            end
            if key == "TigersFury" then d.tfWait = d.tfWait + step end
        end
        d.last = now
    end

    if channeling then list = (list or "") .. " (next after Convoke - let the channel finish)" end
    local modeText = (isAoe and "AoE" or "Single target") .. (build == "wildstalker" and " - Wildstalker (raid)" or " - Druid of the Claw (M+)")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    -- Tiger's Fury also glows on your bar (the game hides the glow while it's on cooldown)
    if known(ids.TigersFury) then MaxDps:GlowCooldownMidnight(ids.TigersFury, true) end

    local spell = key and ids[key]
    local over = spell and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do cd(k) end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.tfSince = now - tfCastAt
    dbg.lastCast = lastCastRaw
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.cp, dbg.energy, dbg.energyMax, dbg.cat =
        targets, list, spell, cp, energy, energyMax, inCat
    dbg.rip, dbg.rake, dbg.mf, dbg.dotSrc = ripLeft, rakeLeft, mfLeft, dotSrc
    dbg.rakeSnap, dbg.rakeNow, dbg.mfSnap, dbg.mfNow = rakeSnap, rakeNow, mfSnap, mfNow
    dbg.ravage, dbg.dotc, dbg.ashamane, dbg.rakeMax, dbg.sa = ravage, dotc, ashamane, rakeMax, saUp
    dbg.tf, dbg.bers, dbg.apex, dbg.cc, dbg.tfIn, dbg.ffIn, dbg.li = tfUp, berserkUp, apex, cc, tfIn, ffIn, lunarInsp

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    MaxDps.CustomPooling = shownPool     -- lets the addon's ready check show it while energy comes in
    return spell or 0
end

end)
