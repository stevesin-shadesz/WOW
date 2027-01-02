-- generated from MaxDps_Druid/Specialization/Guardian.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Druid", "Guardian", function(...)
local _, addonTable = ...
local Druid = addonTable.Druid
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Guardian Druid for MaxDps_Druid (Midnight) - modified module.
     Replaces MaxDps_Druid\Specialization\Guardian.lua. Turn OFF any Guardian custom rotation.

     * Main icon: the single target (1 target) or AoE (2+ targets) priority. Cooldowns (Red Moon,
       Mangle, Thrash) are only suggested when the GAME says they're ready - never guessed.
     * Not in Bear Form: Bear Form is suggested first.
     * Ironfur: shown first on the main icon (in combat) whenever you have the Rage for it - the top
       Guardians of the season cast it as soon as they reach 40 Rage. IRONFUR = false turns this off.
     * Other defensives (Frenzied Regeneration, Barkskin, ...) and Incarnation keep MaxDps's normal
       glows on your bars.
     * From the top 5 Guardian logs of the season in each dungeon (40 runs): Lunar Beam on cooldown,
       Moonfire as the filler (they almost never Swipe), and no Maul (Rage goes into Ironfur).
     * Buffs in combat: put Galactic Guardian in Blizzard's Cooldown Manager (Tracked Buffs).
       Moonfire and Thrash on the target are read from the target when the game allows,
       otherwise from your own casts.

     Commands: /run MaxDps.GuardTargets(n) (nil = auto)   /run MaxDps.GuardDummyMode()   /run MaxDps.GuardDebug()
               /run MaxDps.GuardBoss(true|false|nil)   /run MaxDps.GuardEncounter()
]]

local CFG = {
    AOE_TARGETS          = 2,    -- AoE priority at this many targets or more
    MF_REFRESH           = 4.5,  -- re-apply Moonfire with this many seconds or less left
    MF_DURATION          = 16,   -- Moonfire duration, for the backup timer
    THRASH_MIN_STACKS    = 3,    -- keep Thrash at this many stacks or more
    THRASH_MAX_STACKS    = 5,    -- for the backup stack count
    THRASH_REFRESH       = 4,    -- ... and re-apply it with this many seconds or less left
    THRASH_DURATION      = 15,   -- Thrash duration, for the backup timer
    IRONFUR              = true, -- main icon: Ironfur (in combat) whenever you have the Rage for it
    IRONFUR_COST_FALLBACK = 40,  -- Ironfur's Rage cost when the game doesn't report it
    MAUL                 = false, -- suggest Maul at all (top Guardians almost never Maul; Rage goes to Ironfur)
    IRONFUR_RESERVE      = 40,   -- with MAUL = true: Maul only if this much Rage is left over after it; 0 = off
    MAUL_COST_FALLBACK   = 40,   -- Maul's Rage cost when the game doesn't report it
    SUGGEST_BEAR_FORM    = true, -- suggest Bear Form when you're not in it
    RANGE_SPELL          = "Skull Bash", -- enemies must be in range of this spell to count (13 yd)
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.3,    -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_BOSS           = nil,  -- true / false forces boss or trash; resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when the priority changes (and at the start of each fight)
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.GuardEncounter()
--   aoeAt = n           : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
local ENCOUNTERS = {
}

local NAMES = {
    Moonfire = "Moonfire", Thrash = "Thrash", RedMoon = "Red Moon", Mangle = "Mangle", Maul = "Maul",
    Swipe = "Swipe", BearForm = "Bear Form", LunarBeam = "Lunar Beam", Ironfur = "Ironfur",
}
local FALLBACK_ID = {
    Moonfire = 8921, Thrash = 77758, RedMoon = 1252871, Mangle = 33917, Maul = 6807, Swipe = 213771,
    BearForm = 5487, LunarBeam = 204066, Ironfur = 192081,
}
local AURAS = { GalacticGuardian = "Galactic Guardian" }
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Red Moon"] = true, ["Lunar Beam"] = true }
-- spells with a cooldown: only suggested when the game says they're ready
local COOLDOWNS = { RedMoon = true, Mangle = true, Thrash = true, LunarBeam = true }
-- spells that need the Rage now
local RAGE = { Maul = true, Ironfur = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99GuardRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99GuardRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for GuardDebug)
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


local function buff(key)
    local name = AURAS[key]
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if a ~= nil and not isSecret(a) then return true end
    if a == nil and not InCombatLockdown() then return false end
    return viewerBuffActive(name) == true
end

---------------------------------------------------------------------------
-- cast tracking: Moonfire / Thrash backups on the target, encounters, combat state
---------------------------------------------------------------------------
local mfUntil, thrashUntil, thrashStacks = 0, 0, 0
local lastAnnounced
local encName, encID
local inEncounter = false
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
        mfUntil, thrashUntil, thrashStacks = 0, 0, 0
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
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
    sid = num(sid)
    local name = sid and str(C_Spell.GetSpellName(sid))
    if name == NAMES.Moonfire then
        mfUntil = now + CFG.MF_DURATION
    elseif name == NAMES.Thrash then
        thrashStacks = (now < thrashUntil) and math.min(CFG.THRASH_MAX_STACKS, thrashStacks + 1) or 1
        thrashUntil = now + CFG.THRASH_DURATION
    end
end)

-- your debuff on the target: seconds left, stacks, and where that came from
local function targetDebuff(name, backupUntil, backupStacks, now)
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "target", name, "HARMFUL|PLAYER")
    if not isSecret(a) then
        if a ~= nil then
            local exp = num(a.expirationTime)
            local st = num(a.applications)
            if exp then return (exp == 0 and 999 or math.max(0, exp - now)), (st and math.max(st, 1) or 1), "target" end
        elseif not InCombatLockdown() then
            return 0, 0, "target"
        end
    end
    local left = math.max(0, backupUntil - now)
    return left, (left > 0 and backupStacks or 0), "your casts"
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.GuardBoss(true) to test)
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
MaxDps.GuardBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.GuardTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.GuardDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.GuardEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
MaxDps.GuardDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.GuardEncounter()
    out(string.format("maul needs %s Rage (%s cost + %s kept for Ironfur)", tostring((dbg.maulCost or 0) + (CFG.IRONFUR_RESERVE or 0)),
        tostring(dbg.maulCost), tostring(CFG.IRONFUR_RESERVE)))
    out(string.format("targets=%s list=%s icon=%s rage=%s bearForm=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.rage), tostring(dbg.bear)))
    out(string.format("moonfire %.1fs left (%s)  thrash %s stacks, %.1fs left (%s)  galacticGuardian=%s",
        dbg.mf or 0, tostring(dbg.mfSrc), tostring(dbg.thSt), dbg.th or 0, tostring(dbg.thSrc), tostring(dbg.gg)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "RedMoon", "Mangle", "Thrash" }) do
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
function Druid:Guardian()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD: a cooldown that is up by then counts as ready (spell queue)
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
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
    local function usable(k, strict)   -- strict: also needs the Rage now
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
    local function ready(k)
        if not have(k) then return false end
        if not usable(k, RAGE[k]) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end

    local targets = countTargets()
    local rage = num(UnitPower("player", Enum.PowerType.Rage))
    local form = num(safe(GetShapeshiftFormID))
    local inBear = (form == nil) or form == 5            -- 5 = Bear Form (nil: can't tell, assume yes)

    local mfLeft, _, mfSrc = targetDebuff(NAMES.Moonfire, mfUntil, 1, now)
    local thLeft, thStacks, thSrc = targetDebuff(NAMES.Thrash, thrashUntil, thrashStacks, now)
    local gg = buff("GalacticGuardian")
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false

    local mfNeeded = hasTarget and mfLeft <= CFG.MF_REFRESH + shift
    local thrashNeeded = thStacks < CFG.THRASH_MIN_STACKS or thLeft <= CFG.THRASH_REFRESH + shift
    -- Maul only with IRONFUR_RESERVE Rage left over after it (Rage unknown: Maul whenever usable)
    local maulCost = CFG.MAUL_COST_FALLBACK
    do
        local costs = safe(C_Spell.GetSpellPowerCost, ids.Maul)
        if type(costs) == "table" then
            for _, c in ipairs(costs) do
                local amt = num(c.cost)
                if amt and amt > 0 then maulCost = amt break end
            end
        end
    end
    local ironfurCost = CFG.IRONFUR_COST_FALLBACK
    do
        local costs = safe(C_Spell.GetSpellPowerCost, ids.Ironfur)
        if type(costs) == "table" then
            for _, c in ipairs(costs) do
                local amt = num(c.cost)
                if amt and amt > 0 then ironfurCost = amt break end
            end
        end
    end
    -- Ironfur (off the global cooldown): whenever you have the Rage, in combat
    local function ironfurOk()
        if not CFG.IRONFUR or not inCombat then return false end
        if not ready("Ironfur") then return false end
        if rage ~= nil and rage < ironfurCost then return false end
        return true
    end
    local function maulOk()
        if not CFG.MAUL then return false end
        if not ready("Maul") then return false end
        if (CFG.IRONFUR_RESERVE or 0) <= 0 or rage == nil then return true end
        return rage >= maulCost + CFG.IRONFUR_RESERVE
    end

    local function singleTarget()
        if mfNeeded and ready("Moonfire") then return "Moonfire" end               -- 1
        if thrashNeeded and ready("Thrash") then return "Thrash" end               -- 2
        if ready("RedMoon") then return "RedMoon" end                              -- 3
        if ready("LunarBeam") then return "LunarBeam" end                          -- 3
        if ready("Mangle") then return "Mangle" end                                -- 4
        if ready("Thrash") then return "Thrash" end                                -- 5
        if maulOk() then return "Maul" end                                         -- 6 (MAUL = true only)
        if ready("Moonfire") then return "Moonfire" end                            -- 7 filler (top logs)
        if ready("Swipe") then return "Swipe" end                                  -- 8
    end
    local function aoe()
        if mfNeeded and ready("Moonfire") then return "Moonfire" end               -- 1
        if thrashNeeded and ready("Thrash") then return "Thrash" end               -- 2
        if ready("LunarBeam") then return "LunarBeam" end                          -- 3
        if ready("Mangle") then return "Mangle" end                                -- 3
        if ready("Thrash") then return "Thrash" end                                -- 4
        if maulOk() then return "Maul" end                                         -- 5 (MAUL = true only)
        if ready("Moonfire") then return "Moonfire" end                            -- 6 filler (top logs)
        if ready("Swipe") then return "Swipe" end                                  -- 7
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    else isAoe = targets >= CFG.AOE_TARGETS end

    local key, list
    if CFG.SUGGEST_BEAR_FORM and not inBear and have("BearForm") then
        key, list = "BearForm", "not in Bear Form"
    elseif ironfurOk() then
        key, list = "Ironfur", "Ironfur (Rage available)"
    elseif isAoe then
        key, list = aoe(), "AoE"
    else
        key, list = singleTarget(), "single target"
    end
    key = key or (have("Swipe") and "Swipe") or "Mangle"

    local modeText = (isAoe and "AoE" or "Single target")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    local spell = ids[key]
    local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do cd(k) end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.rage, dbg.bear = targets, list, spell, rage, inBear
    dbg.maulCost = maulCost
    dbg.mf, dbg.mfSrc, dbg.th, dbg.thSt, dbg.thSrc, dbg.gg = mfLeft, mfSrc, thLeft, thStacks, thSrc, gg

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
