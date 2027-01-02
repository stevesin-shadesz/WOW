-- generated from MaxDps_Hunter/Specialization/Beastmastery.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Hunter", "BeastMastery", function(...)
local _, addonTable = ...
local Hunter = addonTable.Hunter
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Beast Mastery Hunter for MaxDps_Hunter (Midnight) - modified module.
     Replaces MaxDps_Hunter\Specialization\Beastmastery.lua. Turn OFF any Beast Mastery custom rotation.

     * Main icon: the opener, then the single target or AoE priority. Cooldowns (Bestial Wrath,
       Barbed Shot, Kill Command) are only suggested when the GAME says they're ready - never guessed.
     * Opener (single target): Hunter's Mark > Barbed Shot > Barbed Shot > Bestial Wrath > Kill Command >
       Cobra Shot > Barbed Shot > Kill Command.  AoE: the same without the last Barbed Shot.
       Each step moves on when you cast it; a step that isn't ready (or Hunter's Mark already on the
       target) is skipped. It ends after its last step or OPENER_MAX seconds into combat.
     * Both lists: Cobra Shot instead of Barbed Shot once Cobra Fang has 3 stacks (Pack Leader)
       or 4 stacks (Dark Ranger).
     * Buffs in combat: put Nature's Ally, Cobra Fang, Howl of the Pack Leader and Bestial Wrath in
       Blizzard's Cooldown Manager (Tracked Buffs).

     Commands: /run MaxDps.BMTargets(n) (nil = auto)   /run MaxDps.BMDummyMode()   /run MaxDps.BMDebug()
               /run MaxDps.BMBoss(true|false|nil)   /run MaxDps.BMEncounter()
]]

local CFG = {
    AOE_TARGETS          = 3,    -- AoE priority at this many targets or more
    OPENER               = true, -- play the opener at the start of each fight
    OPENER_MAX           = 15,   -- the opener ends this many seconds into combat at the latest
    BS_BEFORE_BW         = 2,    -- "Bestial Wrath about to come off cooldown": this many seconds or less
    BS_CAP_SOON          = 2,    -- "Barbed Shot about to reach 2 charges": next charge in this many seconds or less
    KC_BANK_BW           = 3,    -- bank a Kill Command charge if Bestial Wrath is ready within this many seconds
    KC_BANK_HOWL         = 4,    -- ... or Howl of the Pack Leader within this many seconds
    BEAST_CLEAVE_DURATION = 6,   -- backup Beast Cleave timer from your Wild Thrash casts (the buff's own time is used when readable)
    WT_AFTER_BW          = 3,    -- AoE: "Wild Thrash right after Bestial Wrath" within this many seconds of casting it
    KC_ANY_AT            = 3,    -- AoE: Kill Command on cooldown at this many targets or more (no Nature's Ally needed)
                                 -- (top 40 season logs: Kill Command on cooldown at every target count)
    COBRA_FANG_PACK      = 3,    -- Cobra Shot ahead of Barbed Shot at this many Cobra Fang stacks (Pack Leader)
    COBRA_FANG_DARK      = 4,    -- ... (Dark Ranger, or no hero talent found)
    HERO                 = nil,  -- nil = detect; "pack" or "dark" forces it
    RANGE_SPELL          = "Cobra Shot", -- enemies must be in range of this spell to count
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
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.BMEncounter()
--   aoeAt = n           : AoE priority at n+ targets in this fight
--   singleTarget = true : always the single target priority in this fight
local ENCOUNTERS = {
}

local NAMES = {
    HuntersMark = "Hunter's Mark", BarbedShot = "Barbed Shot", BestialWrath = "Bestial Wrath",
    KillCommand = "Kill Command", CobraShot = "Cobra Shot", WildThrash = "Wild Thrash",
    HowlTalent = "Howl of the Pack Leader", BlackArrow = "Black Arrow", NaturesAllyTalent = "Nature's Ally",
}
local FALLBACK_ID = {
    HuntersMark = 257284, BarbedShot = 217200, BestialWrath = 19574, KillCommand = 34026, CobraShot = 193455,
    HowlTalent = 471876, BlackArrow = 466930, WildThrash = 1264359,
}
local AURAS = {
    NaturesAlly = "Nature's Ally", CobraFang = "Cobra Fang", Howl = "Howl of the Pack Leader",
    HowlCooldown = "Howl of the Pack Leader Cooldown", BestialWrath = "Bestial Wrath", BeastCleave = "Beast Cleave",
}
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Bestial Wrath"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
-- cooldowns that ignore the global cooldown: only suggested when ready right now
local OFF_GCD = { BestialWrath = true }
local COOLDOWNS = { BarbedShot = true, BestialWrath = true, KillCommand = true, WildThrash = true }
-- spells that need the Focus now
local FOCUS = { KillCommand = true, CobraShot = true }
-- Focus costs, used when the game hides whether you can afford a spell (the game's own cost is read first)
local FOCUS_COST = { KillCommand = 30, CobraShot = 35 }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99BMRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99BMRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for BMDebug)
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
    if a ~= nil and not isSecret(a) then return true, num(a.applications), num(a.expirationTime) end
    if a == nil and not InCombatLockdown() then return false, 0 end
    return viewerBuffActive(name) == true, nil
end

---------------------------------------------------------------------------
-- cast tracking: opener steps, encounters, combat start
---------------------------------------------------------------------------
local OPENER_ST  = { "HuntersMark", "BarbedShot", "BarbedShot", "BestialWrath", "KillCommand",
                     "CobraShot", "BarbedShot", "KillCommand" }
-- AoE: only Hunter's Mark, then straight to the AoE priority (Wild Thrash first while Beast Cleave is down,
-- then Bestial Wrath with Beast Cleave up)
local OPENER_AOE = { "HuntersMark" }
local OPENER_STEPS = OPENER_ST   -- picked at the start of each fight (single target / AoE)
local openerStep, combatStart = 1, nil
local lastAnnounced
local encName, encID
local inEncounter = false
local bcUntil, lastCastName, lastCastAt = 0, nil, 0   -- Beast Cleave backup timer, your last cast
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
    lastCastName, lastCastAt = name, now
    if name == NAMES.WildThrash then bcUntil = now + CFG.BEAST_CLEAVE_DURATION end
    -- opener: the step you just cast is done
    local step = OPENER_STEPS[openerStep]
    if step then
        local match = name == NAMES[step]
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
local AUTO_AOE_AT = 3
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.BMBoss(true) to test)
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
MaxDps.BMBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.BMTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.BMDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.BMEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
local function fmtSec(v) return v == nil and "?" or (v >= 999 and "on cooldown" or string.format("%.1fs", v)) end
MaxDps.BMDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.BMEncounter()
    out(string.format("targets=%s list=%s icon=%s focus=%s hero=%s opener step=%s",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.focus), tostring(dbg.hero), tostring(dbg.opener)))
    out(string.format("buffs: naturesAlly=%s cobraFang=%s (need %s) howlReady=%s howlIn=%s bestialWrath=%s",
        tostring(dbg.na), tostring(dbg.cf), tostring(dbg.cfNeed), tostring(dbg.howl), fmtSec(dbg.howlIn), tostring(dbg.bwUp)))
    out(string.format("AoE: beastCleave %s left  wildThrash in %s  rightAfterBestialWrath=%s",
        fmtSec(dbg.bcLeft), fmtSec(dbg.wtIn), tostring(dbg.afterBW)))
    out(string.format("barbed shot charges=%s next in %s  kill command charges=%s  bestial wrath in %s",
        tostring(dbg.bsCh), fmtSec(dbg.bsNext), tostring(dbg.kcCh), fmtSec(dbg.bwIn)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "BestialWrath", "BarbedShot", "KillCommand" }) do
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
function Hunter:BeastMastery()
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
    -- known is enough: a spell inside a macro isn't seen "on your bars", and skipping it would hide it
    local function have(k) return known(ids[k]) end
    local focusNow = num(UnitPower("player", Enum.PowerType.Focus))
    local function costOf(k)
        local costs = safe(C_Spell.GetSpellPowerCost, ids[k])
        if type(costs) == "table" then
            for _, c in ipairs(costs) do
                local t, amt = num(c.type), num(c.cost)
                if amt and (t == nil or t == Enum.PowerType.Focus) then return amt end
            end
        end
        return FOCUS_COST[k]
    end
    local function usable(k, strict)   -- strict: also needs the Focus now
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, ids[k])
        local ub = ok and bool(u)
        if ub == false then return not strict and bool(noPower) == true end
        if ub == true then return true end          -- the game's answer
        -- the game hides it: check the Focus ourselves
        if strict and focusNow then
            local cost = costOf(k)
            if cost and focusNow < cost then return false end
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
    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] then return false end
        if not usable(k, FOCUS[k]) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            -- off-GCD cooldowns must be up NOW (the rest only need to be up when the GCD ends)
            return r <= (OFF_GCD[k] and 0.05 or shift + 0.05)
        end
        return true
    end
    local function charges(k)   -- current charges, seconds to the next charge (nil if hidden)
        local ch = safe(C_Spell.GetSpellCharges, ids[k])
        if not ch then return nil end
        local cur, mx = num(ch.currentCharges), num(ch.maxCharges)
        local s0, d0 = num(ch.cooldownStartTime), num(ch.cooldownDuration)
        local nextIn
        if cur and mx and cur >= mx then nextIn = 0
        elseif s0 and d0 and s0 > 0 then nextIn = math.max(0, s0 + d0 - now) end
        return cur, nextIn
    end

    local targets = countTargets()
    local focus = num(UnitPower("player", Enum.PowerType.Focus))

    -- hero talent: Pack Leader (Howl of the Pack Leader) or Dark Ranger (Black Arrow)
    local hero = CFG.HERO
    if not hero then
        if known(FALLBACK_ID.HowlTalent) or known(idOf("HowlTalent")) then hero = "pack"
        elseif known(FALLBACK_ID.BlackArrow) or known(idOf("BlackArrow")) then hero = "dark" end
    end
    local cfNeed = (hero == "pack") and CFG.COBRA_FANG_PACK or CFG.COBRA_FANG_DARK

    local na = buff("NaturesAlly")
    if not na then
        -- Nature's Ally not talented: don't hold Kill Command for a buff that never comes
        local info = safe(C_Spell.GetSpellInfo, NAMES.NaturesAllyTalent)
        local naID = info and num(info.spellID)
        if not (naID and known(naID)) then na = true end
    end
    local cfUp, cfStacks = buff("CobraFang")
    cfStacks = cfUp and (cfStacks or 0) or 0
    local cobraFirst = cfStacks >= cfNeed and ready("CobraShot")
    local howl = hero == "pack" and buff("Howl") or false
    local howlIn
    if hero == "pack" then
        if howl then howlIn = 0
        else
            local up, _, exp = buff("HowlCooldown")
            if up and exp then howlIn = math.max(0, exp - now) end
        end
    end
    local bwIn = known(ids.BestialWrath) and cd("BestialWrath") or nil
    local bwUp = buff("BestialWrath")
    local bsCh, bsNext = charges("BarbedShot")
    local kcCh = charges("KillCommand")

    -- Barbed Shot, unless Cobra Fang says Cobra Shot first
    local function barbed()
        if cobraFirst then return "CobraShot" end
        if ready("BarbedShot") then return "BarbedShot" end
    end
    local bsCapSoon = bsCh ~= nil and ((bsCh >= 2) or (bsCh >= 1 and bsNext ~= nil and bsNext <= CFG.BS_CAP_SOON + shift))
    local bwSoon = bwIn ~= nil and bwIn > shift and bwIn <= CFG.BS_BEFORE_BW + shift

    local function singleTarget()
        if (bwSoon or bsCapSoon) and ready("BarbedShot") then return barbed() end                     -- 1
        if ready("BestialWrath") then return "BestialWrath" end                                         -- 2
        if targets > 1 and ready("WildThrash") then return "WildThrash" end                             -- 3
        if howl and ready("KillCommand") then return "KillCommand" end                                  -- 4
        if na and ready("KillCommand") then                                                             -- 4
            local lastCharge = kcCh ~= nil and kcCh <= 1
            local bankBW = bwIn ~= nil and bwIn <= CFG.KC_BANK_BW + shift
            local bankHowl = howlIn ~= nil and howlIn <= CFG.KC_BANK_HOWL + shift
            if not (lastCharge and (bankBW or bankHowl)) then return "KillCommand" end
        end
        if cfStacks >= cfNeed and ready("CobraShot") then return "CobraShot" end                        -- 5
        local s = barbed(); if s then return s end                                                      -- 6
        if ready("CobraShot") and not (bwIn ~= nil and bwIn > shift and bwIn < gcd + shift) then
            return "CobraShot"                                                                          -- 7
        end
    end
    -- Beast Cleave: the buff's own time when readable, else the Cooldown Manager / your Wild Thrash casts
    local bcLeft
    do
        local bcA, _, bcExp = buff("BeastCleave")
        local timerLeft = math.max(0, bcUntil - now)
        local tracked = false   -- Beast Cleave in the Cooldown Manager (Tracked Buffs or Tracked Bars)
        for _, n in ipairs(viewerTrackedNames()) do
            if n == AURAS.BeastCleave or n == AURAS.BeastCleave .. "(on)" then tracked = true break end
        end
        if bcExp then bcLeft = math.max(0, bcExp - now)
        elseif bcA then bcLeft = timerLeft > 0 and timerLeft or CFG.BEAST_CLEAVE_DURATION
        elseif tracked then bcLeft = 0          -- tracked and not shown as active: it's down, whatever the timer says
        else bcLeft = timerLeft end
    end
    local bcUp = bcLeft > shift
    local wtIn = have("WildThrash") and cd("WildThrash") or nil
    local afterBW = lastCastName == NAMES.BestialWrath and now - lastCastAt <= CFG.WT_AFTER_BW
    local function aoe()
        if (afterBW or not bcUp) and ready("WildThrash") then return "WildThrash" end                   -- 1
        if bsCapSoon and ready("BarbedShot") then return "BarbedShot" end                               -- 2
        if bcUp and ready("BestialWrath") then return "BestialWrath" end                                -- 3
        if ready("WildThrash") then                                                                     -- 4
            local hold = bcUp and bwIn ~= nil and bwIn < 999 and bwIn <= bcLeft
            if not hold then return "WildThrash" end
        end
        if (na or targets >= CFG.KC_ANY_AT) and ready("KillCommand") then return "KillCommand" end      -- 5
        if cfUp and bcUp and ready("CobraShot") then return "CobraShot" end                             -- 6
        if ready("BarbedShot") then return "BarbedShot" end                                             -- 7
        if ready("CobraShot") and not (wtIn ~= nil and wtIn > shift and wtIn < gcd + shift) then        -- 8
            return "CobraShot"
        end
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    local isAoe
    if rule and rule.singleTarget then isAoe = false
    elseif rule and rule.aoeAt then isAoe = targets >= rule.aoeAt
    else isAoe = targets >= CFG.AOE_TARGETS end

    -- opener: the next step, if it's ready; steps that aren't ready are skipped
    local key, list
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    -- the two openers are the same up to Cobra Shot, so the list can follow the target count until then
    if openerStep <= 6 then OPENER_STEPS = isAoe and OPENER_AOE or OPENER_ST end
    local openerOn = CFG.OPENER and openerStep <= #OPENER_STEPS and hasTarget
        and (not inCombat or (combatStart and now - combatStart <= CFG.OPENER_MAX))
    if openerOn then
        while openerStep <= #OPENER_STEPS do
            local step = OPENER_STEPS[openerStep]
            local ok = ready(step)
            if step == "HuntersMark" then
                local mark = safe(C_UnitAuras.GetAuraDataBySpellName, "target", NAMES.HuntersMark, "HARMFUL")
                if mark ~= nil then ok = false end            -- already marked (or can't tell): skip
            end
            if ok then key, list = step, "opener " .. openerStep .. "/" .. #OPENER_STEPS break end
            if not inCombat and step == "HuntersMark" then
                openerStep = openerStep + 1                   -- marked: on to the first Barbed Shot
            elseif not inCombat then
                break
            else
                openerStep = openerStep + 1
            end
        end
        if not inCombat and key and key ~= "HuntersMark" and key ~= "BarbedShot" then key = nil end
    end
    if not key then
        if isAoe then key, list = aoe(), "AoE" else key, list = singleTarget(), "single target" end
    end
    -- nothing ready or affordable (out of Focus, cooldowns not up yet, holding Cobra Shot for
    -- Bestial Wrath): the icon stays empty until something is - never a spell you can't cast yet
    if not key then list = (list or "") .. " (waiting: nothing ready)" end

    local modeText = (isAoe and "AoE" or "Single target")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    -- Bestial Wrath also glows on your bar (the game hides the glow while it's on cooldown)
    if known(ids.BestialWrath) then MaxDps:GlowCooldownMidnight(ids.BestialWrath, true) end

    local spell = key and ids[key]
    local over = spell and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do cd(k) end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.focus, dbg.hero = targets, list, spell, focus, hero or "none found"
    dbg.opener = openerStep <= #OPENER_STEPS and (openerStep .. "/" .. #OPENER_STEPS) or "done"
    dbg.na, dbg.cf, dbg.cfNeed, dbg.howl, dbg.howlIn, dbg.bwUp = na, cfStacks, cfNeed, howl, howlIn, bwUp
    dbg.bcLeft, dbg.wtIn, dbg.afterBW = bcLeft, wtIn, afterBW
    dbg.bsCh, dbg.bsNext, dbg.kcCh, dbg.bwIn = bsCh, bsNext, kcCh, bwIn

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
