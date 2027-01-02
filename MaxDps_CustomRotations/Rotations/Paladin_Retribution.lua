-- generated from MaxDps_Paladin/Specialization/Retribution.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Paladin", "Retribution", function(...)
local _, addonTable = ...
local Paladin = addonTable.Paladin
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Retribution Paladin for MaxDps_Paladin (Midnight) - modified module.
     Replaces MaxDps_Paladin\Specialization\Retribution.lua. Turn OFF any Retribution custom rotation.

     * Main icon: the opener, then the single target or AoE priority (AoE at 2+ targets on trash,
       4+ on bosses, per-boss rules below).
       Cooldowns (Avenging Wrath, Execution Sentence, Wake of Ashes, Divine Toll, Blade of Justice,
       Hammer of Wrath, Judgment) are only suggested when the GAME says they're ready - never guessed.
     * Opener: Blade of Justice > Avenging Wrath > Execution Sentence > Wake of Ashes > Final Verdict >
       Final Verdict (Divine Storm on AoE) > Divine Toll. Each step moves on when you cast it; a step
       whose spell isn't ready or usable is skipped. It ends after Divine Toll or OPENER_MAX seconds.
     * Buffs in combat: put Divine Arbiter, Art of War, Empyrean Legacy and Avenging Wrath in
       Blizzard's Cooldown Manager (Tracked Buffs).

     Commands: /run MaxDps.RetTargets(n) (nil = auto)   /run MaxDps.RetDummyMode()   /run MaxDps.RetDebug()
               /run MaxDps.RetBoss(true|false|nil)   /run MaxDps.RetEncounter()
]]

local CFG = {
    AOE_TARGETS          = 2,    -- AoE priority at this many targets or more (trash)
    BOSS_AOE_TARGETS     = 4,    -- bosses without a rule below: AoE priority at this many targets or more
    JUDGMENT_CD          = 12,   -- Judgment base cooldown (seconds) for the backup timer, before haste
    OPENER               = true, -- play the opener at the start of each fight
    OPENER_MAX           = 15,   -- the opener ends this many seconds into combat at the latest
    AW_DURATION          = 20,   -- Avenging Wrath backup timer when the buff can't be read (sec)
    AOW_STACKS           = 2,    -- Blade of Justice step: this many Art of War stacks
    HOW_CHARGES          = 2,    -- Hammer of Wrath step: this many charges
    RANGE_SPELL          = "Hammer of Justice", -- enemies must be in range of this spell to count (10 yd)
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
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.RetEncounter()
--   aoeAt = n        : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
-- Rules from the top 5 Retribution logs of the season in each dungeon (40 runs, +24/+25).
local DAZAR   = { aoeAt = 2, label = "King Dazar" }
local TRINITY = { aoeAt = 2, label = "Lightblossom Trinity" }
local ADDERIS = { singleTarget = true, label = "Adderis and Aspix" }
local ENCOUNTERS = {
    -- AoE (Divine Storm) from 2 targets
    ["King Dazar"] = DAZAR, ["Dazar, The First King"] = DAZAR, ["T'zala"] = DAZAR,
    ["Kokia Blazehoof"]      = { aoeAt = 2 },
    ["Avatar of Sethraliss"] = { aoeAt = 2 },
    ["Merektha"]             = { aoeAt = 2 },
    ["Lightblossom Trinity"] = TRINITY, ["Meittik"] = TRINITY, ["Lekshi"] = TRINITY, ["Kezkitt"] = TRINITY,
    -- always single target (Final Verdict)
    ["Rav'i"]                = { singleTarget = true },
    ["Nalorakk"]             = { singleTarget = true },
    ["The Golden Serpent"]   = { singleTarget = true }, ["Golden Serpent"] = { singleTarget = true, label = "The Golden Serpent" },
    ["Kystia Manaheart"]     = { singleTarget = true },
    ["Melidrussa Chillworn"] = { singleTarget = true }, ["Melidrussa Chillworm"] = { singleTarget = true, label = "Melidrussa Chillworn" },
    ["Adderis and Aspix"] = ADDERIS, ["Adderis"] = ADDERIS, ["Aspix"] = ADDERIS,
}

local NAMES = {
    BladeOfJustice = "Blade of Justice", AvengingWrath = "Avenging Wrath", ExecutionSentence = "Execution Sentence",
    WakeOfAshes = "Wake of Ashes", FinalVerdict = "Final Verdict", DivineStorm = "Divine Storm",
    DivineToll = "Divine Toll", HammerOfWrath = "Hammer of Wrath", Judgment = "Judgment",
}
local FALLBACK_ID = {
    BladeOfJustice = 184575, AvengingWrath = 31884, ExecutionSentence = 343527, WakeOfAshes = 255937,
    FinalVerdict = 383328, DivineStorm = 53385, DivineToll = 375576, HammerOfWrath = 24275, Judgment = 20271,
}
local AURAS = {
    DivineArbiter = "Divine Arbiter", ArtOfWar = "Art of War", EmpyreanLegacy = "Empyrean Legacy",
    AvengingWrath = "Avenging Wrath", Crusade = "Crusade",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Avenging Wrath"] = true, ["Crusade"] = true, ["Execution Sentence"] = true,
                       ["Divine Toll"] = true, ["Wake of Ashes"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { BladeOfJustice = true, AvengingWrath = true, ExecutionSentence = true, WakeOfAshes = true,
                    DivineToll = true, HammerOfWrath = true, Judgment = true }
-- Holy Power spenders: need the Holy Power now
local SPENDERS = { FinalVerdict = true, DivineStorm = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99RetRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99RetRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for RetDebug)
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

---------------------------------------------------------------------------
-- cast tracking: opener steps, Avenging Wrath backup timer, encounters, combat start
---------------------------------------------------------------------------
local OPENER_STEPS = { "BladeOfJustice", "AvengingWrath", "ExecutionSentence", "WakeOfAshes",
                       "FinalVerdict", "Spender", "DivineToll" }   -- "Spender": Final Verdict, Divine Storm on AoE
local openerStep, combatStart, awUntil = 1, nil, 0
local lastAnnounced
local encName, encID
local inEncounter = false
-- Judgment backup timer: when you last cast it, and its cooldown length (learned from the game when
-- readable, else 12s reduced by haste). Stops Judgment showing while it's still on cooldown when the
-- game hides or misreports the cooldown.
local judgCastAt, judgDur = nil, nil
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
        openerStep, combatStart = 1, nil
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
    if name == NAMES.AvengingWrath or name == "Crusade" then awUntil = now + CFG.AW_DURATION end
    if name == NAMES.Judgment then judgCastAt = now end
    -- opener: the step you just cast is done
    local step = OPENER_STEPS[openerStep]
    if step then
        local match = (step == "Spender") and (name == NAMES.FinalVerdict or name == NAMES.DivineStorm)
            or name == NAMES[step]
        if match then openerStep = openerStep + 1 end
    end
end)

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
    -- never report combat, so they stay "trash" (force with /run MaxDps.RetBoss(true) to test)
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
MaxDps.RetBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.RetTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.RetDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.RetEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
MaxDps.RetDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.RetEncounter()
    out(string.format("targets=%s list=%s icon=%s holyPower=%s opener step=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.hp), tostring(dbg.opener)))
    out(string.format("buffs: avengingWrath=%s divineArbiter=%s artOfWar=%s (stacks %s) empyreanLegacy=%s  hammerOfWrath charges=%s",
        tostring(dbg.aw), tostring(dbg.arbiter), tostring(dbg.aow), tostring(dbg.aowStacks),
        tostring(dbg.empyrean), tostring(dbg.howCharges)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "AvengingWrath", "ExecutionSentence", "WakeOfAshes", "DivineToll", "BladeOfJustice", "HammerOfWrath", "Judgment" }) do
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
function Paladin:Retribution()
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
    local function usable(k, strict)   -- strict: also needs the Holy Power now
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
    -- Judgment: seconds left by our own timer (nil = no recent cast or it has a spare charge)
    local function judgTimerLeft()
        local id = ids.Judgment
        local c = safe(C_Spell.GetSpellCooldown, id)
        local d = c and num(c.duration)
        if d and d > 1.5 then judgDur = d end                  -- learn the real (hasted) cooldown
        if not judgCastAt then return nil end
        local ch = safe(C_Spell.GetSpellCharges, id)
        local mx = ch and num(ch.maxCharges)
        if mx and mx > 1 then return nil end                   -- charges: the game's charge count decides
        local dur = judgDur
        if not dur then
            local haste = num(safe(GetHaste)) or 0
            dur = CFG.JUDGMENT_CD / (1 + haste / 100)
        end
        local left = judgCastAt + dur - now
        return left > 0 and left or nil
    end
    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] then return false end
        if not usable(k, SPENDERS[k]) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            if k == "Judgment" then
                local left = judgTimerLeft()
                if left and left > shift + 0.05 then
                    cdRem.Judgment, cdHow.Judgment = left, "own timer"
                    return false
                end
            end
            return r <= shift + 0.05
        end
        return true
    end

    local targets = countTargets()
    local hp = num(UnitPower("player", Enum.PowerType.HolyPower))
    local hp5 = hp ~= nil and hp >= 5

    local awUp = buff("AvengingWrath") or buff("Crusade")
    if not awUp and now < awUntil then awUp = true end
    local arbiter = buff("DivineArbiter")
    local aow, aowStacks = buff("ArtOfWar")
    local aow2 = aow and aowStacks ~= nil and aowStacks >= CFG.AOW_STACKS
    local empyrean = buff("EmpyreanLegacy")
    local howCharges = nil
    do
        local ch = safe(C_Spell.GetSpellCharges, ids.HammerOfWrath)
        howCharges = ch and num(ch.currentCharges) or nil
    end
    local how2 = howCharges ~= nil and howCharges >= CFG.HOW_CHARGES

    local function singleTarget()
        if ready("AvengingWrath") and not awUp then return "AvengingWrath" end               -- 1
        if ready("ExecutionSentence") then return "ExecutionSentence" end                    -- 2
        if arbiter and hp5 and ready("DivineStorm") then return "DivineStorm" end            -- 3
        if hp5 and ready("FinalVerdict") then return "FinalVerdict" end                      -- 4
        if ready("WakeOfAshes") then return "WakeOfAshes" end                                -- 5
        if ready("DivineToll") then return "DivineToll" end                                  -- 6
        if aow2 and not awUp and ready("BladeOfJustice") then return "BladeOfJustice" end    -- 7
        if how2 and ready("HammerOfWrath") then return "HammerOfWrath" end                   -- 8
        if arbiter and ready("DivineStorm") then return "DivineStorm" end                    -- 9
        if ready("FinalVerdict") then return "FinalVerdict" end                              -- 10
        if ready("HammerOfWrath") then return "HammerOfWrath" end                            -- 11
        if ready("BladeOfJustice") then return "BladeOfJustice" end                          -- 12
        if ready("Judgment") then return "Judgment" end                                      -- 13
    end
    local function aoe()
        if ready("AvengingWrath") and not awUp then return "AvengingWrath" end               -- 1
        if ready("ExecutionSentence") then return "ExecutionSentence" end                    -- 2
        if arbiter and hp5 and ready("FinalVerdict") then return "FinalVerdict" end          -- 3
        if hp5 and ready("DivineStorm") then return "DivineStorm" end                        -- 4
        if ready("WakeOfAshes") then return "WakeOfAshes" end                                -- 5
        if ready("DivineToll") then return "DivineToll" end                                  -- 6
        if aow2 and not awUp and ready("BladeOfJustice") then return "BladeOfJustice" end    -- 7
        if how2 and ready("HammerOfWrath") then return "HammerOfWrath" end                   -- 8
        if empyrean and ready("FinalVerdict") then return "FinalVerdict" end                 -- 9
        if ready("DivineStorm") then return "DivineStorm" end                                -- 10
        if ready("HammerOfWrath") then return "HammerOfWrath" end                            -- 11
        if ready("BladeOfJustice") then return "BladeOfJustice" end                          -- 12
        if ready("Judgment") then return "Judgment" end                                      -- 13
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    elseif isBoss then isAoe = targets >= CFG.BOSS_AOE_TARGETS
    else isAoe = targets >= CFG.AOE_TARGETS end

    -- opener: the next step, if it's ready; steps that aren't ready are skipped
    local key, list
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    local openerOn = CFG.OPENER and openerStep <= #OPENER_STEPS and hasTarget
        and (not inCombat or (combatStart and now - combatStart <= CFG.OPENER_MAX))
    if openerOn then
        while openerStep <= #OPENER_STEPS do
            local step = OPENER_STEPS[openerStep]
            if step == "Spender" then step = isAoe and "DivineStorm" or "FinalVerdict" end
            if not inCombat and step ~= "BladeOfJustice" then break end   -- out of combat: only the first step
            if ready(step) then key, list = step, "opener " .. openerStep .. "/" .. #OPENER_STEPS break end
            if not inCombat then break end
            openerStep = openerStep + 1
        end
    end
    if not key then
        if isAoe then key, list = aoe(), "AoE" else key, list = singleTarget(), "single target" end
    end
    -- nothing in your list can be pressed by the end of this GCD: the icon stays empty until
    -- something is ready (never a spell that's still on cooldown, never Blizzard's suggestion)
    if not key then list = "waiting (nothing ready - icon empty)" end

    local modeText = (isAoe and "AoE" or "Single target")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    -- Avenging Wrath also glows on your bar while it's not running (the game hides the glow on cooldown)
    local awID = ids.AvengingWrath
    if known(awID) then MaxDps:GlowCooldownMidnight(awID, not awUp) end

    local spell = key and ids[key]
    local over = spell and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do cd(k) end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.hp = targets, list, spell, hp
    dbg.opener = openerStep <= #OPENER_STEPS and (openerStep .. "/" .. #OPENER_STEPS) or "done"
    dbg.aw, dbg.arbiter, dbg.aow, dbg.aowStacks, dbg.empyrean, dbg.howCharges =
        awUp, arbiter, aow, aowStacks, empyrean, howCharges

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
