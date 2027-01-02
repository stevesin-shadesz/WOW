-- generated from MaxDps_Shaman/Specialization/Elemental.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Shaman", "Elemental", function(...)
local _, addonTable = ...
local Shaman = addonTable.Shaman
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Elemental Shaman for MaxDps_Shaman (Midnight) - modified module.
     Replaces MaxDps_Shaman\Specialization\Elemental.lua. Turn OFF any Elemental custom rotation.

     * Main icon: your priority for 1 / 2 / 3 / 4+ targets. A cooldown (Stormkeeper, Ancestral
       Swiftness, Voltaic Blaze, Elemental Blast, Lava Burst) is only suggested when the GAME says
       it is ready - never from a guessed timer. Ascendance is never suggested.
     * Stormkeeper and Ancestral Swiftness also glow on your bars; the game hides those glows while
       they're on cooldown.
     * Buffs in combat: put Lava Surge, Purging Flames, Flowing Elements, Overcharge, Stormkeeper
       and Call of the Ancestors in Blizzard's Cooldown Manager (Tracked Buffs).

     Commands: /run MaxDps.EleTargets(n) (nil = auto)   /run MaxDps.EleDummyMode()   /run MaxDps.EleDebug()
]]

local CFG = {
    SK_MAX_HOLD          = 10,   -- never hold Stormkeeper longer than this for Ascendance (sec)
    SK_LEAD_GCDS         = 2,    -- release Stormkeeper this many GCDs before Ascendance is ready
    VB_FS_REFRESH        = 6,    -- single target: Voltaic Blaze when Flame Shock has <= this left (sec)
    FS_DURATION          = 18,   -- Flame Shock duration, for the backup timer
    ANCESTOR_DURATION    = 6,    -- backup Ancestor timer after Ancestral Swiftness (sec)
    EB_MAX_TARGETS       = 4,    -- trash: Elemental Blast up to this many targets, Earthquake above it (5+),
                                 -- Ancestors or not (top 40 logs of the season). Boss rules (aoe4At) force
                                 -- Earthquake from their target count.
    CL_MAELSTROM_PER_TGT = 4,    -- est. Maelstrom per Chain Lightning target (3-target overcap check)
    RANGE_SPELL          = "Lightning Bolt", -- enemies must be in range of this spell to count
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.3,    -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    BOSS_USES_2T         = true, -- boss fights: 2-target rotation at 2+ targets, single target otherwise
    FORCE_BOSS           = nil,  -- true / false forces boss or trash (or /run MaxDps.EleBoss(true|false|nil));
                                 -- resets when combat ends, like a forced target count
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when switching between 1 / 2 / 3 / 4+ targets
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
    LB_MAX_IN_A_ROW      = 1,    -- Lava Burst at most this many times in a row (all rotations), unless Lava Surge procs
                                 -- (top +24 logs: almost never two in a row)
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.EleEncounter()
--   aoe4At = n : at n+ targets use the AoE rotation with Earthquake as the spender;
--                fewer targets keep the boss rules (2-target rules at 2+, single target alone)
local ENCOUNTERS = {
    ["The Writhing Coil"] = { aoe4At = 3 },   -- Altar of Fangs (top +24 logs: Earthquake from 3 targets)
    ["Uncoiled Writhe"]   = { aoe4At = 3, label = "The Writhing Coil" },  -- its split adds' boss frames (backup)
    ["Zaen Bladesorrow"]  = { aoe4At = 4 },   -- Murder Row
    ["Lithiel Cinderfury"] = { aoe4At = 4 },  -- Murder Row
    ["Avatar of Sethraliss"] = { aoe4At = 4 },  -- Temple of Sethraliss
    ["Lightblossom Trinity"] = { aoe4At = 3 },  -- The Blinding Vale (top logs: Earthquake from 3 targets)
    ["Ziekett"]              = { aoe4At = 5 },  -- The Blinding Vale (Earthquake at 5+ only)
    ["Kystia Manaheart"]     = { aoe4At = 5 },  -- Murder Row (Earthquake at 5+ only)
    ["Nymrissa Wavecaller"]  = { aoe4At = 4 },  -- The Tidebound Grotto (lair)
    ["Nyrmissa Wavecaller"]  = { aoe4At = 4, label = "Nymrissa Wavecaller" },  -- alternate spelling
}

local NAMES = {
    Stormkeeper = "Stormkeeper", AncestralSwiftness = "Ancestral Swiftness", Ascendance = "Ascendance",
    VoltaicBlaze = "Voltaic Blaze", ElementalBlast = "Elemental Blast", LavaBurst = "Lava Burst",
    LightningBolt = "Lightning Bolt", ChainLightning = "Chain Lightning", Earthquake = "Earthquake",
    FlameShock = "Flame Shock",
}
local FALLBACK_ID = {
    Stormkeeper = 191634, AncestralSwiftness = 443454, Ascendance = 114050, VoltaicBlaze = 470053,
    ElementalBlast = 117014, LavaBurst = 51505, LightningBolt = 188196, ChainLightning = 188443,
    Earthquake = 61882, FlameShock = 188389,
}
local AURAS = {
    LavaSurge = "Lava Surge", PurgingFlames = "Purging Flames", FlowingElements = "Flowing Elements",
    Overcharge = "Overcharge", Stormkeeper = "Stormkeeper", Ancestors = "Call of the Ancestors",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Stormkeeper"] = true, ["Ancestral Swiftness"] = true, ["Ascendance"] = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99EleRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99EleRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for EleDebug)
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

local function buffUp(key)
    local name = AURAS[key]
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if a ~= nil and not isSecret(a) then return true end
    if a == nil and not InCombatLockdown() then return false end
    return viewerBuffActive(name) == true
end

---------------------------------------------------------------------------
-- cast tracking: Flame Shock timer and the Ancestor after Ancestral Swiftness (backups)
---------------------------------------------------------------------------
local fsUntil, ancestorUntil = 0, 0
local lbStreak = 0   -- Lava Bursts cast in a row; another rotation spell resets it
-- spells that break a Lava Burst streak (off-GCD spells, trinkets and potions don't)
local BREAKS_LB_STREAK = {
    ["Lightning Bolt"] = true, ["Chain Lightning"] = true, ["Earthquake"] = true, ["Elemental Blast"] = true,
    ["Flame Shock"] = true, ["Voltaic Blaze"] = true, ["Stormkeeper"] = true, ["Earth Shock"] = true,
    ["Frost Shock"] = true, ["Icefury"] = true, ["Tempest"] = true,
}
local lastAnnounced   -- last mode printed in chat; cleared when combat ends so every fight prints its mode
local encName, encID   -- the boss encounter in progress (from the game's ENCOUNTER_START)
local inEncounter = false  -- true from ENCOUNTER_START to ENCOUNTER_END: boss mode stays on for the whole encounter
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
    end
    if event == "PLAYER_TARGET_CHANGED" then fsUntil = 0 return end
    if event == "PLAYER_REGEN_ENABLED" then
        lastAnnounced = nil
        lbStreak = 0
        -- safety net (e.g. after a /reload mid-fight the end event can be missed): out of combat with no boss frames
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
    if name == NAMES.LavaBurst then
        lbStreak = lbStreak + 1
    elseif name and BREAKS_LB_STREAK[name] then
        lbStreak = 0
    end
    if name == NAMES.FlameShock or name == NAMES.VoltaicBlaze then
        local left = math.max(0, fsUntil - now)
        fsUntil = now + CFG.FS_DURATION + math.min(left, CFG.FS_DURATION * 0.3)
    elseif name == NAMES.AncestralSwiftness then
        ancestorUntil = now + CFG.ANCESTOR_DURATION
    end
end)

local function fsRemains(now)
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "target", NAMES.FlameShock, "HARMFUL|PLAYER")
    if not isSecret(a) then
        if a ~= nil then
            local exp = num(a.expirationTime)
            if exp then return exp == 0 and 999 or math.max(0, exp - now) end
        elseif not InCombatLockdown() then
            return 0
        end
    end
    return math.max(0, fsUntil - now)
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
local AUTO_AOE_AT = 2
local FORCED_AOE_COUNT = 3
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
-- boss detection: an encounter boss frame is up, or your target is a boss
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.EleBoss(true) to test)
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
MaxDps.EleEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none (normal boss rules)"))
end
MaxDps.EleBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.EleTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.EleDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.EleDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.EleEncounter()
    out(string.format("targets=%s branch=%s icon=%s maelstrom=%s fs=%s moving=%s",
        tostring(dbg.targets), tostring(dbg.branch),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.maelstrom), dbg.fs and string.format("%.1fs", dbg.fs) or "nil", tostring(dbg.moving)))
    out(string.format("buffs: lavaSurge=%s purging=%s flowing=%s overcharge=%s stormkeeper=%s ancestors=%s",
        tostring(dbg.surge), tostring(dbg.purging), tostring(dbg.flowing), tostring(dbg.overcharge),
        tostring(dbg.skBuff), tostring(dbg.ancestors)))
    out("ancestor source: " .. tostring(dbg.ancestorSrc))
    out(string.format("lava bursts in a row: %d (max %d, Lava Surge ignores the limit)", lbStreak, CFG.LB_MAX_IN_A_ROW))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "Stormkeeper", "AncestralSwiftness", "Ascendance", "VoltaicBlaze", "FlameShock", "ElementalBlast", "LavaBurst" }) do
        local r = dbg.cd and dbg.cd[k]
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
function Shaman:Elemental()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast: a cooldown that is up by then counts as ready (spell queue)
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
    local castName, _, _, _, castEndMS = UnitCastingInfo("player")
    castName, castEndMS = str(castName), num(castEndMS)
    if castEndMS then shiftEnd = math.max(shiftEnd, castEndMS / 1000) end
    local shift = shiftEnd - now
    local gcd = num(MaxDps.FrameData and MaxDps.FrameData.gcd) or 1.5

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
    local function usable(k, strict)   -- strict: also needs the Maelstrom now
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, ids[k])
        if not ok or bool(u) ~= false then return true end
        return not strict and bool(noPower) == true
    end
    local function cd(k)
        if cdRem[k] == nil then
            local r, how = remainsNow(ids[k], now)
            cdRem[k] = r or false
            cdHow[k] = how
        end
        return cdRem[k] or nil
    end

    -- Voltaic Blaze, or Flame Shock if Voltaic Blaze isn't talented
    local VB = known(ids.VoltaicBlaze) and "VoltaicBlaze" or "FlameShock"

    local lavaSurge = buffUp("LavaSurge")
    local skBuff    = buffUp("Stormkeeper")

    -- ready = known, on bar, usable, and the GAME says it is off cooldown (by the end of this GCD/cast)
    local COOLDOWNS = { Stormkeeper = true, AncestralSwiftness = true, VoltaicBlaze = true, FlameShock = true,
                        ElementalBlast = true, LavaBurst = true }
    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] and k ~= "LavaBurst" then return false end
        if k == "LavaBurst" then
            -- no more than LB_MAX_IN_A_ROW Lava Bursts in a row (the one being cast right now counts),
            -- unless Lava Surge has procced: then it's always allowed
            local streak = lbStreak + ((castName == NAMES.LavaBurst) and 1 or 0)
            if streak >= CFG.LB_MAX_IN_A_ROW and not lavaSurge then return false end
        end
        local strict = (k == "ElementalBlast" or k == "Earthquake")
        if not usable(k, strict) then return false end
        if COOLDOWNS[k] then
            if k == "LavaBurst" and lavaSurge then return true end
            -- casting Lava Burst right now: its cooldown starts when the cast ends, so the next one
            -- needs a spare charge (2+ charges now), else it'd be suggested while about to go on cooldown
            if k == "LavaBurst" and castName == NAMES.LavaBurst then
                local ch = safe(C_Spell.GetSpellCharges, ids.LavaBurst)
                local cur, mx = ch and num(ch.currentCharges), ch and num(ch.maxCharges)
                if not (cur and mx and mx > 1 and cur >= 2) then return false end
            end
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end

    local targets = countTargets()
    local moving = (num(GetUnitSpeed("player")) or 0) > 0
    local maelstrom    = num(UnitPower("player", Enum.PowerType.Maelstrom))
    local maelstromMax = num(UnitPowerMax("player", Enum.PowerType.Maelstrom))
    local fsRem = fsRemains(now)
    local fsUp = fsRem > shift
    -- Voltaic Blaze as written; Flame Shock (no Voltaic Blaze talent) only when it's missing
    -- or has VB_FS_REFRESH (6) sec or less left on your target
    local function vbReady()
        if not ready(VB) then return false end
        if VB == "FlameShock" then return fsRem <= CFG.VB_FS_REFRESH + shift end
        return true
    end
    -- Ancestor up? Any of: Call of the Ancestors buff, any tracked buff named "...Ancestor...",
    -- a totem slot holding an Ancestor, or the timer after Ancestral Swiftness
    local ancestorsUp, ancestorSrc = false, "none seen"
    if buffUp("Ancestors") then
        ancestorsUp, ancestorSrc = true, "Call of the Ancestors buff"
    else
        local hit, n = viewerBuffMatching("Ancestor")
        if hit then ancestorsUp, ancestorSrc = true, "Cooldown Manager: " .. n end
    end
    if not ancestorsUp then
        for i = 1, 4 do
            local ok, have, tname = pcall(GetTotemInfo, i)
            tname = ok and str(tname)
            if ok and bool(have) == true and tname and tname:find("Ancestor") then
                ancestorsUp, ancestorSrc = true, "totem slot: " .. tname
                break
            end
        end
    end
    if not ancestorsUp and now < ancestorUntil then
        ancestorsUp, ancestorSrc = true, "timer after Ancestral Swiftness"
    end

    -- Stormkeeper held for Ascendance (max SK_MAX_HOLD sec, released 1-2 GCDs before)
    local function stormkeeperNow()
        if not ready("Stormkeeper") or skBuff then return false end
        if not known(ids.Ascendance) then return true end
        local asc = cd("Ascendance")
        if asc == nil then return true end
        if asc <= shift then return true end
        if asc > CFG.SK_MAX_HOLD then return true end
        return asc <= CFG.SK_LEAD_GCDS * gcd + shift
    end
    local function opener()
        if stormkeeperNow() then return "Stormkeeper" end
        if ready("AncestralSwiftness") then return "AncestralSwiftness" end
    end

    local function singleTarget()
        local s = opener(); if s then return s end
        if vbReady() and fsRem <= CFG.VB_FS_REFRESH + shift then return VB end
        if ready("ElementalBlast") and buffUp("FlowingElements") and buffUp("Overcharge") then return "ElementalBlast" end
        if ready("ElementalBlast") then return "ElementalBlast" end
        if fsUp and ready("LavaBurst") and (not moving or lavaSurge) then return "LavaBurst" end
        if moving and vbReady() then return VB end
        if ready("LightningBolt") and (not moving or skBuff) then return "LightningBolt" end
        if vbReady() then return VB end
        return "LightningBolt"
    end
    local function aoe4(forceEQ)      -- forceEQ: a boss rule says Earthquake at this target count
        local s = opener(); if s then return s end
        if vbReady() then return VB end
        local eq = forceEQ or targets > CFG.EB_MAX_TARGETS
        if not eq and ready("ElementalBlast") then return "ElementalBlast" end
        if eq and ready("Earthquake") then return "Earthquake" end
        if buffUp("PurgingFlames") and ready("LavaBurst") and (lavaSurge or not moving) then return "LavaBurst" end
        if moving and lavaSurge and ready("LavaBurst") then return "LavaBurst" end
        return "ChainLightning"
    end
    local function aoe3()
        local s = opener(); if s then return s end
        if vbReady() then return VB end
        if buffUp("PurgingFlames") and ready("LavaBurst") and (lavaSurge or not moving) then return "LavaBurst" end
        if skBuff and ready("ChainLightning") then
            local noOvercap = not (maelstrom and maelstromMax)
                or (maelstrom + targets * CFG.CL_MAELSTROM_PER_TGT <= maelstromMax)
            if noOvercap then return "ChainLightning" end
        end
        if ready("ElementalBlast") then return "ElementalBlast" end      -- 3 targets: Elemental Blast, not Earthquake
        if moving and lavaSurge and ready("LavaBurst") then return "LavaBurst" end
        return "ChainLightning"
    end
    local function aoe2()
        local s = opener(); if s then return s end
        if vbReady() then return VB end
        if ready("ElementalBlast") then return "ElementalBlast" end
        if fsUp and ready("LavaBurst") and (not moving or lavaSurge) then return "LavaBurst" end
        return "ChainLightning"
    end

    local isBoss, bossSrc = bossFight()
    local key, branch
    local encRule, encRuleName = encounterRule()
    if isBoss and encRule and encRule.aoe4At and targets >= encRule.aoe4At then key, branch = aoe4(true), "4+"
    elseif isBoss and CFG.BOSS_USES_2T and targets >= 2 then key, branch = aoe2(), "boss (2-target rules)"
    elseif isBoss and CFG.BOSS_USES_2T then key, branch = singleTarget(), "ST"
    elseif targets >= 4 then key, branch = aoe4(), "4+"
    elseif targets == 3 then key, branch = aoe3(), "3"
    elseif targets == 2 then key, branch = aoe2(), "2"
    else key, branch = singleTarget(), "ST" end
    -- filler you don't have on your bars (e.g. Chain Lightning) -> Lightning Bolt
    if not have(key) then key = have("LightningBolt") and "LightningBolt" or key end

    local modeText = branch:find("boss") and "Boss fight - 2-target rules"
        or (branch == "ST" and (isBoss and "Boss fight - single target" or "Single target"))
        or ("AoE " .. branch)
    if isBoss and encRule then modeText = encRuleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    -- glows: Stormkeeper (with the Ascendance hold) and Ancestral Swiftness; the game hides them on cooldown
    if known(ids.Stormkeeper) then
        local asc = known(ids.Ascendance) and cd("Ascendance") or nil
        local hold = asc and asc > CFG.SK_LEAD_GCDS * gcd + shift and asc <= CFG.SK_MAX_HOLD
        MaxDps:GlowCooldownMidnight(ids.Stormkeeper, not skBuff and not hold)
    end
    if known(ids.AncestralSwiftness) then MaxDps:GlowCooldownMidnight(ids.AncestralSwiftness, true) end

    local spell = ids[key]
    local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for _, k in ipairs({ "Stormkeeper", "AncestralSwiftness", "Ascendance", "VoltaicBlaze", "FlameShock", "ElementalBlast", "LavaBurst" }) do
        cd(k)
    end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.branch, dbg.spell, dbg.maelstrom, dbg.fs, dbg.moving =
        targets, branch, spell, maelstrom, fsRem, moving
    dbg.ancestorSrc = ancestorSrc
    dbg.cdHow = cdHow
    dbg.surge, dbg.purging, dbg.flowing, dbg.overcharge, dbg.skBuff, dbg.ancestors =
        lavaSurge, buffUp("PurgingFlames"), buffUp("FlowingElements"), buffUp("Overcharge"), skBuff, ancestorsUp

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
