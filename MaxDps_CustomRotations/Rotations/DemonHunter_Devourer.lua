-- generated from MaxDps_DemonHunter/Specialization/Devourer.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("DemonHunter", "Devourer", function(...)
local _, addonTable = ...
local DemonHunter = addonTable.DemonHunter
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Devourer Demon Hunter for MaxDps_DemonHunter (Midnight) - custom module.
     Built from SimulationCraft's Midnight Devourer priority list and the top 5 Devourer logs of the season in
     each Mythic+ dungeon (40 runs, +24/+25: 37 Voidscarred, 3 Annihilator), with the buff timeline of two runs.
     Your hero tree is picked automatically (Annihilator: the Voidfall talent; otherwise Voidscarred).
     * Cooldowns and follow-up buttons (Reaper's Toll, Hungering Slash, Pierce the Veil, Predator's Wake,
       Collapsing Star, Cull, Void Metamorphosis) are only suggested when the GAME says they're ready / usable.
     * Outside Metamorphosis (Voidscarred): Consume with Soulburst > Voidblade > Void Metamorphosis (when
       usable) > Reap when it brings you to 100 Fury > Reaper's Toll / Hungering Slash > Soul Immolation (2+ targets) > Reap >
       Void Ray > Soul Immolation > The Hunt (4+ targets) > Consume.
     * In Metamorphosis (Voidscarred): Void Ray once early in each Metamorphosis > Reaper's Toll (2+ targets) >
       with Collapsing Star ready: Predator's Wake > Pierce the Veil > Collapsing Star > Devour with Soulburst >
       Soul Immolation (4+ targets) > Reaper's Toll > Pierce the Veil > Predator's Wake > Cull / Reap > Void Ray >
       Soul Immolation when low on Fury > Devour.
     * Annihilator: SimulationCraft's Annihilator list (Voidblade, Void Ray, Collapsing Star, Reap / Cull /
       Eradicate, Soul Immolation, Consume / Devour).
     * Vengeful Retreat (Voidstep) is never suggested: it moves you. Set CFG.VENGEFUL_RETREAT = true to add it.
     * Buffs in combat: if the icon misses them, put Soulburst, Soul Immolation and Soul Fragments in Blizzard's
       Cooldown Manager (Tracked Buffs). Otherwise it uses the game's button changes and its own timers.
     Commands: /run MaxDps.DevourerTargets(n) (nil = auto)   /run MaxDps.DevourerDummyMode()   /run MaxDps.DevourerDebug()
               /run MaxDps.DevourerBoss(true|false|nil)   /run MaxDps.DevourerEncounter()
               /run MaxDps.DevourerBuild("voidscarred"|"annihilator"|nil)
]]

local CFG = {
    AOE_TARGETS          = 2,    -- 2+ targets: the "more than one enemy" steps (SimulationCraft)
    BIG_AOE_TARGETS      = 4,    -- 4+ targets: the "more than three enemies" steps
    BUILD                = nil,  -- nil = from your talents; "voidscarred" or "annihilator" forces one
    SI_DURATION          = 5,    -- Soul Immolation length (from the logs), for the backup timer
    VOID_RAY_EARLY       = 20,   -- in Metamorphosis: Void Ray first if you haven't cast it in this window yet
    REAP_SOULS           = 4,    -- Reap / Cull with this many Soul Fragments (when the count is readable)
    LOW_FURY             = 40,   -- in Metamorphosis: Soul Immolation when Fury is under this
    VENGEFUL_RETREAT     = false, -- true: suggest Vengeful Retreat when Voidstep is up (it moves you backwards)
    RANGE_SPELL          = "Consume", -- enemies must be in range of this spell to count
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
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.DevourerEncounter()
--   aoeAt = n        : the 2+ target steps from n+ targets in this fight
--   singleTarget = true : always the single target steps in this fight
-- The top Devourer logs play the same way on every boss, so there are none by default.
local ENCOUNTERS = {
}

local NAMES = {
    Consume = "Consume", Devour = "Devour", VoidRay = "Void Ray", Reap = "Reap", Cull = "Cull", Eradicate = "Eradicate",
    SoulImmolation = "Soul Immolation", CollapsingStar = "Collapsing Star", TheHunt = "The Hunt",
    PredatorsWake = "Predator's Wake", Voidblade = "Voidblade", PierceTheVeil = "Pierce the Veil",
    HungeringSlash = "Hungering Slash", ReapersToll = "Reaper's Toll", Metamorphosis = "Void Metamorphosis",
    VengefulRetreat = "Vengeful Retreat",
}
local FALLBACK_ID = {
    Consume = 473662, Devour = 1217610, VoidRay = 473728, Reap = 1226019, Cull = 1245453, Eradicate = 1226033,
    SoulImmolation = 1241937, CollapsingStar = 1221150, TheHunt = 1246167, PredatorsWake = 1259431,
    Voidblade = 1245412, PierceTheVeil = 1245483, HungeringSlash = 1239123, ReapersToll = 1245470,
    Metamorphosis = 1217605, VengefulRetreat = 198793,
}
-- looked up by ID only: "Void Metamorphosis" is also the name of a passive talent and of the stacking buff
local ID_ONLY = { Metamorphosis = true }
-- what each cast counts as
local CAST_KEY = {}
-- hero tree talent (IsPlayerSpell): Voidfall = Annihilator
local HERO = { Voidfall = 1253304 }
-- buffs by spell ID (from the logs)
local AURA_ID = { Meta = 1217607, Soulburst = 1297433, SoulImmolation = 1241937, SoulFragments = 1245577,
                  CollapsingStar = 1227702, Voidstep = 1223157 }
local AURAS = { Soulburst = "Soulburst", SoulImmolation = "Soul Immolation", SoulFragments = "Soul Fragments",
                CollapsingStar = "Collapsing Star", Voidstep = "Voidstep" }
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Void Metamorphosis"] = true, ["The Hunt"] = true, ["Collapsing Star"] = true,
                       ["Predator's Wake"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { VoidRay = true, Reap = true, Cull = true, Eradicate = true, SoulImmolation = true,
                    CollapsingStar = true, TheHunt = true, PredatorsWake = true, Voidblade = true, PierceTheVeil = true,
                    HungeringSlash = true, ReapersToll = true, Metamorphosis = true, VengefulRetreat = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99DevourerRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99DevourerRot|r " .. msg, "info")
    end
end


local function idOf(key)
    if ID_ONLY[key] then return FALLBACK_ID[key] end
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for DevourerDebug)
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
-- the game's proc glow on a spell (Soulburst)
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
-- cast tracking: Void Ray per Metamorphosis, Soul Immolation timer, encounters, combat start
---------------------------------------------------------------------------
local combatStart = nil
local lastVoidRay, siUntil, metaStart, metaCastAt = 0, 0, nil, 0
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
        combatStart = nil
        siUntil = 0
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
    if not sid then return end
    local name = str(C_Spell.GetSpellName(sid))
    if sid == FALLBACK_ID.Metamorphosis then
        metaCastAt = now
    elseif name == NAMES.VoidRay then
        lastVoidRay = now
    elseif name == NAMES.SoulImmolation then
        siUntil = now + CFG.SI_DURATION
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.DevourerBoss(true) to test)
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
MaxDps.DevourerBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.DevourerTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.DevourerDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.DevourerEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none"))
end
local function heroBuild()
    if CFG.BUILD == "voidscarred" or CFG.BUILD == "annihilator" then return CFG.BUILD, "forced" end
    local ct = C_ClassTalents
    local sub = ct and ct.GetActiveHeroTalentSpec and num(safe(ct.GetActiveHeroTalentSpec))
    if sub and C_Traits and C_Traits.GetSubTreeInfo and ct.GetActiveConfigID then
        local cfg = num(safe(ct.GetActiveConfigID))
        local info = cfg and safe(C_Traits.GetSubTreeInfo, cfg, sub)
        local n = info and str(info.name)
        if n then
            n = n:lower()
            if n:find("annihilator") then return "annihilator", "hero talents" end
            if n:find("void") and n:find("scarred") then return "voidscarred", "hero talents" end
        end
    end
    if safe(IsPlayerSpell, HERO.Voidfall) == true then return "annihilator", "Voidfall talent" end
    return "voidscarred", "default"
end
MaxDps.DevourerBuild = function(b)
    b = type(b) == "string" and b:lower():gsub("[^%a]", "") or nil
    if b ~= "voidscarred" and b ~= "annihilator" then b = nil end
    CFG.BUILD = b
    out("hero tree: " .. (b and ("forced " .. b) or ("auto (" .. heroBuild() .. ")")))
end
MaxDps.DevourerDebug = function()
    local b, src = heroBuild()
    out(string.format("hero tree=%s (%s)  boss=%s (%s)", b, src, tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.DevourerEncounter()
    out(string.format("targets=%s list=%s icon=%s fury=%s metamorphosis=%s (%s)",
        tostring(dbg.targets), tostring(dbg.list),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.fury), tostring(dbg.meta), tostring(dbg.metaSrc)))
    out(string.format("soulburst=%s soulImmolation=%s soulFragments=%s collapsingStar=%s voidRay this window=%s",
        tostring(dbg.burst), tostring(dbg.si), tostring(dbg.souls), tostring(dbg.cs), tostring(dbg.rayDone)))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "Metamorphosis", "VoidRay", "CollapsingStar", "Voidblade", "PierceTheVeil", "HungeringSlash",
                         "ReapersToll", "TheHunt", "PredatorsWake", "Reap", "Cull", "SoulImmolation" }) do
        local r = dbg.cd and dbg.cd[k]
        out(string.format("  %s [%s]: %s%s", k, tostring(dbg.cdHow and dbg.cdHow[k]), r == nil and "hidden by game / not known" or
            (r <= 0 and "ready" or (r >= 999 and "on cooldown" or string.format("%.1fs left", r))),
            dbg.use and dbg.use[k] == false and " (not usable now)" or ""))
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
function DemonHunter:Devourer()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast / channel (Void Ray, Collapsing Star): a spell ready by then counts as ready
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

    local ids, cdRem, cdHow, useMemo = {}, {}, {}, {}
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
    -- false only when the game says "not usable" (no Fury, follow-up not available, not in Metamorphosis)
    local function usable(k)
        if useMemo[k] == nil then
            local ok, u = pcall(C_Spell.IsSpellUsable, ids[k])
            useMemo[k] = not ok or bool(u) ~= false
        end
        return useMemo[k]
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
        if chanName and chanName == NAMES[k] then return false end
        if not usable(k) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end
    local function over(k)
        return FindSpellOverrideByID and num(safe(FindSpellOverrideByID, ids[k])) or nil
    end

    local build = heroBuild()
    local targets = countTargets()
    local fury = num(UnitPower("player", (Enum and Enum.PowerType and Enum.PowerType.Fury) or 17))

    -- Metamorphosis: the buff, or Consume has turned into Devour / The Hunt into Predator's Wake
    local meta, metaSrc = nil, nil
    do
        local up = auraByID("Meta")
        if up ~= nil then meta, metaSrc = up, "buff" end
        if meta == nil or meta == false then
            local co, hu = over("Consume"), over("TheHunt")
            if (co and co == ids.Devour) or (hu and hu == ids.PredatorsWake) then meta, metaSrc = true, "button changed" end
        end
        if meta == nil then meta, metaSrc = false, "not seen" end
    end
    if meta and not metaStart then metaStart = now end
    if not meta then metaStart = nil end
    local rayDone = metaStart ~= nil and lastVoidRay >= metaStart

    local burst = buffUp("Soulburst") == true
    local siUp
    do
        local up = auraByID("SoulImmolation")
        if up == nil then up = viewerBuffActive(AURAS.SoulImmolation) == true or now < siUntil end
        siUp = up
    end
    local souls
    do
        local up, st = auraByID("SoulFragments")
        if up == false then souls = 0 elseif up then souls = st or 1 end
    end
    local soulsOk = souls == nil or souls >= CFG.REAP_SOULS
    local csReady = ready("CollapsingStar")

    local function reaps()
        if ready("Eradicate") then return "Eradicate" end
        if ready("Cull") then return "Cull" end
        if ready("Reap") then return "Reap" end
    end

    local aoe2 = targets >= CFG.AOE_TARGETS
    local aoe4 = targets >= CFG.BIG_AOE_TARGETS

    local function vsMeta()
        if CFG.VENGEFUL_RETREAT and buffUp("Voidstep") == true and ready("VengefulRetreat") then return "VengefulRetreat" end
        if not rayDone and metaStart and now - metaStart <= CFG.VOID_RAY_EARLY and ready("VoidRay") then return "VoidRay" end
        if aoe2 and ready("ReapersToll") then return "ReapersToll" end
        if csReady and ready("PredatorsWake") then return "PredatorsWake" end
        if csReady and ready("PierceTheVeil") then return "PierceTheVeil" end
        if csReady then return "CollapsingStar" end
        if burst and ready("Devour") then return "Devour" end
        if aoe4 and not siUp and ready("SoulImmolation") then return "SoulImmolation" end
        if ready("ReapersToll") then return "ReapersToll" end
        if not aoe4 and ready("PierceTheVeil") then return "PierceTheVeil" end
        if ready("PredatorsWake") then return "PredatorsWake" end
        if ready("PierceTheVeil") then return "PierceTheVeil" end
        if soulsOk and not burst then local k = reaps() if k then return k end end
        if ready("VoidRay") then return "VoidRay" end
        if not siUp and fury ~= nil and fury < CFG.LOW_FURY and ready("SoulImmolation") then return "SoulImmolation" end
        if ready("Devour") then return "Devour" end
        if ready("Consume") then return "Consume" end
    end
    local function vsOut()
        if CFG.VENGEFUL_RETREAT and buffUp("Voidstep") == true and ready("VengefulRetreat") then return "VengefulRetreat" end
        if burst and ready("Consume") then return "Consume" end
        if ready("Voidblade") then return "Voidblade" end
        if ready("Metamorphosis") then return "Metamorphosis" end
        -- Reap when its Fury brings you to 100 (needs the Soul Fragment count)
        if fury ~= nil and souls ~= nil and souls >= 1 and fury < 100 and fury + 4 * souls + 10 >= 100 and not burst then
            local k = reaps() if k then return k end
        end
        if ready("ReapersToll") then return "ReapersToll" end
        if ready("HungeringSlash") then return "HungeringSlash" end
        if aoe2 and not siUp and ready("SoulImmolation") then return "SoulImmolation" end
        if soulsOk and not burst then local k = reaps() if k then return k end end
        if ready("VoidRay") then return "VoidRay" end
        if not siUp and ready("SoulImmolation") then return "SoulImmolation" end
        if aoe4 and ready("TheHunt") then return "TheHunt" end
        if ready("Consume") then return "Consume" end
    end
    local function anMeta()
        if burst and not aoe2 and ready("Devour") then return "Devour" end
        if targets <= 3 and ready("Voidblade") then return "Voidblade" end
        if aoe2 and ready("Eradicate") and ready("VoidRay") then return "VoidRay" end
        if csReady and (aoe2 or not ready("VoidRay")) then return "CollapsingStar" end
        if soulsOk then local k = reaps() if k then return k end end
        if ready("VoidRay") and (aoe2 or fury == nil or fury >= 100 or fury < 55) then return "VoidRay" end
        if csReady then return "CollapsingStar" end
        if not siUp and fury ~= nil and fury < CFG.LOW_FURY and ready("SoulImmolation") then return "SoulImmolation" end
        if ready("Devour") then return "Devour" end
        if ready("Consume") then return "Consume" end
    end
    local function anOut()
        if targets <= 3 and ready("Voidblade") then return "Voidblade" end
        if aoe2 and fury ~= nil and fury >= 100 and ready("VoidRay") then return "VoidRay" end
        if ready("Metamorphosis") then return "Metamorphosis" end
        if burst and ready("Consume") then return "Consume" end
        if soulsOk then local k = reaps() if k then return k end end
        if ready("VoidRay") then return "VoidRay" end
        if aoe2 and not siUp and ready("SoulImmolation") then return "SoulImmolation" end
        if ready("Consume") then return "Consume" end
    end

    local isBoss, bossSrc = bossFight()
    local rule, ruleName = encounterRule()
    if not isBoss then rule, ruleName = nil, nil end
    if rule and rule.singleTarget then aoe2, aoe4 = false, false
    elseif rule and rule.aoeAt then aoe2 = targets >= rule.aoeAt end

    local key, list
    if build == "annihilator" then
        if meta then key, list = anMeta(), "Annihilator - Metamorphosis" else key, list = anOut(), "Annihilator" end
    else
        if meta then key, list = vsMeta(), "Voidscarred - Metamorphosis" else key, list = vsOut(), "Voidscarred" end
    end
    if not key then list = "waiting (nothing ready - icon empty)" end

    local modeText = aoe4 and "AoE (4+)" or (aoe2 and "AoE" or "Single target")
    if isBoss then modeText = "Boss fight - " .. modeText end
    if ruleName then modeText = ruleName .. ": " .. modeText end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    local spell = key and ids[key]
    local o = spell and FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if o and o ~= 0 and o ~= spell and known(o) then spell = o end

    for k in pairs(COOLDOWNS) do if have(k) then cd(k) usable(k) end end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow, dbg.use = cdHow, useMemo
    dbg.boss, dbg.bossSrc = isBoss, bossSrc
    dbg.targets, dbg.list, dbg.spell, dbg.fury = targets, list, spell, fury
    dbg.meta, dbg.metaSrc, dbg.burst, dbg.si, dbg.souls, dbg.cs, dbg.rayDone = meta, metaSrc, burst, siUp, souls, csReady, rayDone

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
