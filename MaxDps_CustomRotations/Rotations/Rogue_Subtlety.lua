-- generated from MaxDps_Rogue/Specialization/Subtlety.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Rogue", "Subtlety", function(...)
local _, addonTable = ...
local Rogue = addonTable.Rogue
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Subtlety Rogue for MaxDps_Rogue (Midnight) - modified module.
     Replaces MaxDps_Rogue\Specialization\Subtlety.lua. Turn OFF any Subtlety custom rotation.

     How it stays accurate in combat:
       * Cooldowns (Goremaw's Bite, Shadow Dance, Shadow Blades, Secret Technique) are action-bar
         GLOWS drawn by MaxDps's Midnight glow, which the game itself hides while the spell is on
         cooldown. They can never show early.
       * The main icon (builders / finishers) follows your priority using combo points, buffs and
         target count - none of which need cooldown timers. If the game hides your combo points,
         the main icon stays empty (Blizzard's suggestion is never used).

     Commands: /run MaxDps.SubTalentCheck() (compare talents with top players)   /run MaxDps.SubTargets(n)  (nil = auto)   /run MaxDps.SubDummyMode()   /run MaxDps.SubDebug()
]]

local CFG = {
    FINISH_CP           = 7,     -- finishers at this many combo points or more (top 40 logs: 97-98% at 7);
                                 -- your maximum if it's lower
    AOE_TARGETS         = 2,     -- Black Powder / Shuriken Storm at this many targets or more
    DANCE_POOL_ENERGY   = 70,    -- pool to this much energy before Shadow Dance (only when the game shows your energy)
    DANCE_POOL_MAX      = 2,     -- ...but never hold Shadow Dance longer than this (seconds)
    SHIV_BEFORE_COUP    = true,  -- boss fights: Shiv inside Shadow Dance right before Coup de Grace (top players)
    WAIT_FOR_ENERGY     = true,    -- empty icon until you can afford the spell (false: show it anyway)
    RANGE_SPELL         = "Blind", -- enemies must be in range of this spell to count (15 yd)
    REQUIRE_IN_COMBAT   = true,  -- skip enemies that aren't in combat (dummies: /run MaxDps.SubDummyMode())
    COUNT_ONLY_DAMAGED  = true,  -- skip full-health enemies that aren't in combat (idle packs)
    COUNT_SMOOTH        = 0.3,     -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS       = nil,   -- a number forces the target count
    BOSS_RULES          = true,  -- boss fights: single target alone; with adds (2+ enemies) the AoE
                                 -- rotation but Eviscerate / Coup de Grace instead of Black Powder
    FORCE_BOSS          = nil,   -- true / false forces boss or trash (/run MaxDps.SubBoss(true|false|nil));
                                 -- resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH     = true,  -- chat line when switching single target / AoE
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
    OPENER              = true,  -- from Stealth (single target and AoE): your opener (below), then the normal rotation
    OPENER_MAX_TIME     = 25,    -- opener gives up after this many seconds of combat
}

-- Opener (from Stealth, single target and AoE). Each step moves on when you cast it; a step whose spell
-- isn't known or ready (e.g. Vanish on cooldown) is skipped. Shadow Blades and Shadow Dance are
-- both in your burst macro, so pressing it completes both steps.
-- Before the pull (20s+): Shadow Dance once for Supercharger - do this yourself.
local OPENER_STEPS = {   -- step 7 (Shadow Blades) = your burst macro
    "Shadowstrike", "Eviscerate", "Vanish", "Shadowstrike", "Goremaw's Bite", "Eviscerate",
    "Shadow Blades", "Shadow Dance", "Shuriken Storm", "Secret Technique",
}

-- Per-boss rules (dungeon or raid). Key = encounter name, or the name of one of the bosses
-- (spaces, capitals and punctuation don't matter). Check names in a fight: /run MaxDps.SubEncounter()
--   aoeAt = n : at n+ targets the normal AoE rotation with Black Powder; below n the boss rules
--               (single target alone; Shuriken Storm + Eviscerate / Coup de Grace with adds)
-- Rules from the top 5 Subtlety logs of the season in each dungeon (40 runs, +24/+25). Bosses not listed:
-- boss rules only (no Black Powder) - e.g. Rav'i, Nalorakk, Melidrussa, Charonus, Lightwarden Ruia, Ikuzz.
local TRINITY = { aoeAt = 2, label = "Lightblossom Trinity" }
local ZIEKETT = { aoeAt = 4, label = "Ziekett" }
local DAZAR   = { aoeAt = 2, label = "King Dazar" }
local COUNCIL = { aoeAt = 3, label = "The Council of Tribes" }
local KYRAKKA = { aoeAt = 2, label = "Kyrakka and Erkhart Stormvein" }
local ENCOUNTERS = {
    ["Lightblossom Trinity"] = TRINITY,
    -- the three bosses' own names (their boss frames), in case the encounter name doesn't come through
    ["Meittik"] = TRINITY, ["Lekshi"] = TRINITY, ["Kezkitt"] = TRINITY,
    ["Ziekett"] = ZIEKETT, ["Ziekket"] = ZIEKETT,                  -- Black Powder at 4+ only
    -- Murder Row: Black Powder at 4+ targets
    ["Kystia Manaheart"]   = { aoeAt = 4 },
    ["Zaen Bladesorrow"]   = { aoeAt = 4 },
    ["Lithiel Cinderfury"] = { aoeAt = 4 },
    -- Den of Nalorakk: Black Powder at 4+ targets
    ["Sentinel of Winter"] = { aoeAt = 4 },
    -- Altar of Fangs: AoE with Black Powder at 2+ targets
    ["The Writhing Coil"]  = { aoeAt = 2 },
    ["Uncoiled Writhe"]    = { aoeAt = 2, label = "The Writhing Coil" },   -- its split adds' boss frames (backup)
    -- Kings' Rest: King Dazar at 2+, The Council of Tribes at 3+
    ["King Dazar"]            = DAZAR,
    ["Dazar, The First King"] = DAZAR,   -- encounter name
    ["T'zala"]                = DAZAR,   -- his raptor (boss frame backup)
    ["The Council of Tribes"] = COUNCIL,
    ["Council of Tribes"]     = COUNCIL,
    -- the council members' own names (their boss frames), in case the encounter name doesn't come through
    ["Kula the Butcher"] = COUNCIL, ["Aka'ali the Conqueror"] = COUNCIL, ["Zanazal the Wise"] = COUNCIL,
    -- Ruby Life Pools: AoE with Black Powder at 2+ targets (not Melidrussa: boss rules)
    ["Kokia Blazehoof"]      = { aoeAt = 2 },
    ["Kyrakka and Erkhart Stormvein"] = KYRAKKA,
    -- the two bosses' own names (their boss frames)
    ["Kyrakka"] = KYRAKKA, ["Erkhart Stormvein"] = KYRAKKA,
    -- Temple of Sethraliss: AoE with Black Powder at 2+ targets
    ["Merektha"]             = { aoeAt = 2 },
    ["Avatar of Sethraliss"] = { aoeAt = 2 },
}

local SB = {
    -- poisons
    InstantPoison   = 315584,
    AtrophicPoison  = 381637,
    -- cooldowns / buffs
    ShadowDance     = 185313,
    ShadowDanceBuff = 185422,
    ShadowBlades    = 121471,
    Vanish          = 1856,
    VanishBuff      = 11327,
    Subterfuge      = 115192,
    SubterfugeStealth = 115191,
    Stealth         = 1784,
    SilentStorm     = 385722,
    -- builders / finishers
    GoremawsBite    = 426591,
    GoremawsBiteAlt = 426593,
    SecretTechnique = 280719,
    Eviscerate      = 196819,
    BlackPowder     = 319175,
    Shadowstrike    = 185438,
    Backstab        = 53,
    Gloomblade      = 200758,
    ShurikenStorm   = 197835,
}

-- spells this file glows itself (the generic "offensive cooldowns" glow skips them; Vanish is never glowed)
local danceReadyAt   -- when Shadow Dance became ready (energy pooling)
local MANAGED = { "Shadow Dance", "Shadow Blades", "Secret Technique", "Goremaw's Bite", "Vanish" }
local managedNames = {}
for _, n in ipairs(MANAGED) do managedNames[n] = true end
local managedIDs = { [185313] = true, [121471] = true, [280719] = true, [1856] = true, [426591] = true, [426593] = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99SubRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99SubRot|r " .. msg, "info")
    end
end

local function known(id)
    return id and (safe(IsPlayerSpell, id) == true or safe(IsSpellKnownOrOverridesKnown, id) == true)
end

-- buff check: MaxDps's tracked-aura system (Cooldown Manager) first, then its aura table
local function buffUp(...)
    local fd = MaxDps.FrameData
    for i = 1, select("#", ...) do
        local id = select(i, ...)
        if MaxDps.IsTrackedAuraActive then
            if bool(safe(MaxDps.IsTrackedAuraActive, id)) == true then return true end
        end
        local b = fd and fd.buff and safe(function() return fd.buff[id] end)
        if b and bool(b.up) == true then return true end
    end
    return false
end

-- buff check by NAME: the aura API when readable, else Blizzard's Cooldown Manager icons
local function viewerBuffActive(name)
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
                if sid and str(C_Spell.GetSpellName(sid)) == name and bool(item.isActive) == true then
                    return true
                end
            end
        end
    end
    return false
end
local function buffUpByName(name)
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if a ~= nil and not isSecret(a) then return true end
    return viewerBuffActive(name)
end

local function comboPoints()
    return num(safe(UnitPower, "player", Enum.PowerType.ComboPoints))
end

---------------------------------------------------------------------------
-- target counting (nameplates, range, in combat, damaged)
---------------------------------------------------------------------------
local countHistory, unitLog = {}, {}
local plateUnits = {}   -- nameplate unit tokens from NAME_PLATE events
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
local strictHistory = {}
local function smoothCount(n, now, hist)
    hist = hist or countHistory
    hist[#hist + 1] = { t = now, n = n }
    local best, keep = n, {}
    for _, e in ipairs(hist) do
        if now - e.t <= CFG.COUNT_SMOOTH then
            keep[#keep + 1] = e
            if e.n > best then best = e.n end
        end
    end
    for i = #hist, 1, -1 do hist[i] = nil end
    for i, e in ipairs(keep) do hist[i] = e end
    return best
end

local function rawCountTargets()
    if CFG.FORCE_TARGETS then return CFG.FORCE_TARGETS, CFG.FORCE_TARGETS end
    wipe(unitLog)
    local n, bosses, sure = 0, 0, 0
    local deadN = 0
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
    for u in pairs(units) do
        if bool(UnitExists(u)) ~= false then
            local attackable = bool(UnitCanAttack("player", u))
            local dead = bool(UnitIsDead(u))
            local inRange = C_Spell.IsSpellInRange and bool(safe(C_Spell.IsSpellInRange, CFG.RANGE_SPELL, u))
            local fighting = bool(UnitAffectingCombat(u))
            local isTarget = bool(UnitIsUnit(u, "target")) == true
            -- training dummies never report combat: always treat them as engaged
            local uname = str(UnitName(u))
            local dummy = uname and uname:find("Dummy") ~= nil
            local engaged = dummy or not (CFG.REQUIRE_IN_COMBAT and fighting == false and not isTarget)
            local hp, hpMax = num(UnitHealth(u)), num(UnitHealthMax(u))
            if hp and hp <= 0 then dead = true end
            if CFG.COUNT_ONLY_DAMAGED and not isTarget and hp and hpMax and hpMax > 0 and hp >= hpMax and fighting ~= true then
                engaged = false
            end
            local counted = attackable ~= false and dead ~= true and inRange ~= false and engaged
            if dead == true and attackable ~= false then deadN = deadN + 1 end
            if counted then n = n + 1 end
            -- "sure" count for boss fights: only enemies the game CONFIRMS are attackable, alive,
            -- in range and in combat (unknown answers don't count)
            local certain = attackable == true and dead ~= true and inRange == true
                and (fighting == true or dummy)
            if certain then sure = sure + 1 end
            unitLog[#unitLog + 1] = string.format("%s %s: counted=%s bossCount=%s inCombat=%s inRange=%s attackable=%s hp=%s/%s",
                u, str(UnitName(u)) or "?", tostring(counted), tostring(certain), tostring(fighting),
                tostring(inRange), tostring(attackable),
                tostring(hp), tostring(hpMax))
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
        wipe(strictHistory)
    end
    deathPending, lastDeadCount = false, deadN
    local now = GetTime()
    return smoothCount(math.max(n, bosses, 1), now), smoothCount(math.max(sure, 1), now, strictHistory)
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

local lastAoe   -- last mode printed in chat; cleared when combat ends so every fight prints its mode
local encName, encID   -- the boss encounter in progress (from the game's ENCOUNTER_START)
local inEncounter = false  -- true from ENCOUNTER_START to ENCOUNTER_END: boss mode stays on for the whole encounter
-- Vanish briefly drops you out of combat: treat the next COMBAT_GRACE seconds as still in combat
local COMBAT_GRACE = 6
local combatLeftAt = 0
do
    local w = CreateFrame("Frame")
    w:RegisterEvent("PLAYER_REGEN_ENABLED")
    w:SetScript("OnEvent", function() combatLeftAt = GetTime() end)
end
local function inCombatGrace()
    return InCombatLockdown() or (GetTime() - combatLeftAt) < COMBAT_GRACE
end
-- alone inside a raid instance (soloing old raids): no Vanish (it would drop combat and reset bosses)
local function soloRaid()
    local ok, inInst, kind = pcall(IsInInstance)
    if not ok or not inInst or kind ~= "raid" then return false end
    return not IsInGroup()
end
-- opener progress
local opener = { armed = false, step = 1, startedAt = nil }
local function openerMatch(stepName, castName)
    if stepName == castName then return true end
    return stepName == "Eviscerate" and castName == "Coup de Grace"
end
local openerWatch = CreateFrame("Frame")
openerWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
openerWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
openerWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
openerWatch:SetScript("OnEvent", function(_, event, _, _, sid)
    -- combat start: the opener timer starts (a Vanish mid-opener doesn't restart it)
    if event == "PLAYER_REGEN_DISABLED" then opener.startedAt = opener.startedAt or GetTime() return end
    if event == "PLAYER_REGEN_ENABLED" then return end   -- reset happens after the grace period (Vanish)
    if not opener.armed then return end
    local name = str(safe(C_Spell.GetSpellName, num(sid)))
    if not name then return end
    for i = opener.step, #OPENER_STEPS do
        if openerMatch(OPENER_STEPS[i], name) then
            -- Shadow Dance cast before Shadow Blades (burst macro order): Blades still counts
            opener.step = i + 1
            return
        end
    end
end)

local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatch:RegisterEvent("ENCOUNTER_START")
combatWatch:RegisterEvent("ENCOUNTER_END")
combatWatch:SetScript("OnEvent", function(_, event, id, name)
    if event == "ENCOUNTER_START" then
        encID, encName = num(id), str(name)
        inEncounter = true
        lastAoe = nil
        return
    elseif event == "ENCOUNTER_END" then
        encID, encName = nil, nil
        inEncounter = false
        return
    end
    lastAoe = nil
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
end)

-- boss detection: an encounter boss frame is up, or your target is a boss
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
MaxDps.SubEncounter = function()
    local names = {}
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        if n then names[#names + 1] = n end
    end
    local _, name = encounterRule()
    out(string.format("encounter=%s (id %s)  boss frames: %s  rule: %s", tostring(encName), tostring(encID),
        #names > 0 and table.concat(names, ", ") or "none", name or "none (normal boss rules)"))
end

MaxDps.SubBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.EleBoss = MaxDps.SubBoss

MaxDps.SubTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.SubDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.EleTargets, MaxDps.EleDummyMode = MaxDps.SubTargets, MaxDps.SubDummyMode

local dbg = {}
local lastLink, burstButtons = 0, 0   -- burst macro linking (see below)
-- Talent check against 3 top Mythic+ Subtlety players (Warcraft Logs, Altar of Fangs, Season 2):
-- /run MaxDps.SubTalentCheck()   lists each talent where your choice differs from theirs
local TOP_TALENTS = {{90636,112521,1},{90638,112523,1},{90639,112525,2},{90640,112526,1},{90684,112572,1},{90686,112574,1},{90687,112575,1},{90690,112578,1},{90692,112580,1},{90695,112583,1},{90697,112585,1},{90700,112588,1},{90703,112591,1},{90704,112592,1},{90706,112594,2},{90709,112597,1},{90710,112598,1},{90715,112603,1},{90716,112604,1},{90718,112606,1},{90721,112609,1},{90722,112610,1},{90723,112611,1},{90724,112612,1},{90726,112614,1},{90727,112615,1},{90730,112618,1},{90731,112619,1},{90732,112620,2},{90733,112621,1},{90734,112623,1},{90735,112625,1},{90738,112628,1},{90739,112629,1},{90740,112630,1},{90742,112632,1},{90743,112633,1},{90745,112635,1},{90746,112636,1},{90747,112638,1},{90748,112639,1},{90749,112640,2},{90750,112642,1},{90751,112643,2},{90752,112644,1},{90754,112646,1},{90758,112650,1},{90760,112652,1},{90762,112654,1},{90763,112655,1},{90764,112657,1},{94562,117145,1},{94580,117168,1},{94582,117170,1},{95111,117708,1},{95115,117712,1},{95116,117713,1},{95118,117715,1},{95121,117718,1},{95128,117725,1},{95133,117730,1},{95134,117731,1},{95137,117734,1},{95140,117737,1},{95141,117738,1},{90741,117740,1},{99842,123370,1},{101714,125615,1},{101715,125619,1},{109763,136021,1},{109764,136022,1},{109765,136023,1},{90701,136807,1},{110323,136881,1},{110325,136883,1}}
MaxDps.SubTalentCheck = function()
    local ok, err = pcall(function()
        local cfg = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
        if not cfg then out("talent check: your talents aren't available right now") return end
        local function entryName(e)
            local ei = C_Traits.GetEntryInfo(cfg, e)
            local di = ei and ei.definitionID and C_Traits.GetDefinitionInfo(ei.definitionID)
            local sid = di and (di.overriddenSpellID or di.spellID)
            return (sid and C_Spell.GetSpellName(sid)) or ("talent " .. e)
        end
        local diff = 0
        out("Talent check vs top Mythic+ players:")
        for _, t in ipairs(TOP_TALENTS) do
            local n = C_Traits.GetNodeInfo(cfg, t[1])
            local ae = n and n.activeEntry
            local cur = ae and ae.entryID
            local rank = (ae and ae.rank) or (n and n.activeRank) or 0
            if cur ~= t[2] or rank < t[3] then
                diff = diff + 1
                local want = entryName(t[2]) .. (t[3] > 1 and (" (" .. t[3] .. " points)") or "")
                local have = (cur and rank > 0) and (entryName(cur) .. (cur == t[2] and (" (" .. rank .. " points)") or "")) or "not taken"
                out("  top players: " .. want .. "  -  you: " .. have)
            end
        end
        out(diff == 0 and "  Your talents match the top players' build."
            or ("  " .. diff .. " talent(s) differ from the top players' build."))
    end)
    if not ok then out("talent check failed: " .. tostring(err)) end
end

MaxDps.SubDebug = function()
    out(string.format("boss=%s (%s)", tostring(dbg.boss), tostring(dbg.bossSrc)))
    MaxDps.SubEncounter()
    out(string.format("targets=%s aoe=%s cp=%s dance=%s blades=%s stealth=%s icon=%s (%s)",
        tostring(dbg.targets), tostring(dbg.aoe), tostring(dbg.cp), tostring(dbg.dance), tostring(dbg.blades),
        tostring(dbg.stealth), tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.src)))
    out("Coup de Grace active (Eviscerate turned into it)=" .. tostring(dbg.coup) .. "  opener step: " .. tostring(dbg.opener))
    out("burst macro buttons found: " .. tostring(burstButtons))
    out(string.format("Shadow Dance id=%s ready=%s (nil = game hides it) buttons=%s cooldownGlowsEnabled=%s",
        tostring(dbg.danceID), tostring(dbg.danceReady), tostring(dbg.danceOnBar), tostring(dbg.glowsOn)))
    out(string.format("Shadow Blades id=%s ready=%s (nil = game hides it)", tostring(dbg.bladesID), tostring(dbg.bladesReady)))
    out(string.format("Goremaw's Bite id=%s ready=%s", tostring(dbg.gbID), tostring(dbg.gbReady)))
    out(string.format("Secret Technique id=%s ready=%s (shown in Shadow Dance at %d+ combo points; inDance=%s cp=%s)",
        tostring(dbg.stID), tostring(dbg.stReady), CFG.FINISH_CP, tostring(dbg.dance), tostring(dbg.cp)))
    for _, l in ipairs(unitLog) do out("  " .. l) end
end
MaxDps.EleDebug = MaxDps.SubDebug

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
            if not managedNames[str(C_Spell.GetSpellName(spellID)) or ""] and not managedIDs[spellID] then
                if not MaxDps.FrameData.ACSpells or not MaxDps.FrameData.ACSpells[spellID] then
                    if MaxDps:CheckSpellUsable(spellID) then MaxDps:GlowCooldownMidnight(spellID, true) end
                end
                if MaxDps.FrameData.ACSpells and MaxDps.FrameData.ACSpells[spellID] and self.Flags[spellID] then
                    MaxDps:GlowCooldownMidnight(spellID, false)
                    self.Flags[spellID] = nil
                end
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
-- Burst macro: any action-bar macro containing "/cast Shadow Dance" is linked to
-- Shadow Dance, Shadow Blades and Secret Technique, so their glows light that button.
-- (MaxDps normally only links a macro to the one spell its icon shows at that moment.)
---------------------------------------------------------------------------
local BURST_NAMES = { "Shadow Dance", "Shadow Blades", "Secret Technique" }
local BAR_PREFIXES = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }

local function slotOf(button)
    local slot = num(safe(button.GetAttribute, button, "action"))
    if (not slot or slot == 0) and button.GetPagedID then slot = num(safe(button.GetPagedID, button)) end
    if not slot or slot == 0 then slot = num(button.action) end
    if (not slot or slot == 0) and button.CalculateAction then slot = num(safe(button.CalculateAction, button)) end
    return (slot and slot > 0) and slot or nil
end

-- returns the macro body (lower case) if this slot holds a macro that casts Shadow Dance
local function burstMacroBody(slot)
    if safe(GetActionInfo, slot) ~= "macro" then return nil end
    local mname = str(safe(GetActionText, slot))
    local idx = mname and num(safe(GetMacroIndexByName, mname))
    local body = idx and idx > 0 and str(select(3, GetMacroInfo(idx)))
    body = body and body:lower()
    if body and body:find("/cast[^\n]*shadow dance") then return body end
    return nil
end
local ourLinks = {}   -- [spellID][button] = true for links this file added
local function linkBurstMacro()
    local now = GetTime()
    if now - lastLink < 2 or type(MaxDps.Spells) ~= "table" then return end
    lastLink = now
    -- every button MaxDps knows about, plus Blizzard's standard bars
    local buttons = {}
    for _, list in pairs(MaxDps.Spells) do
        if type(list) == "table" then for _, b in pairs(list) do buttons[b] = true end end
    end
    for _, prefix in ipairs(BAR_PREFIXES) do
        for i = 1, 12 do
            local b = _G[prefix .. i]
            if b then buttons[b] = true end
        end
    end
    -- link each burst spell only to macros that actually /cast it
    local want, found = {}, 0
    for b in pairs(buttons) do
        local slot = type(b) == "table" and slotOf(b)
        local body = slot and burstMacroBody(slot)
        if body then
            found = found + 1
            for _, n in ipairs(BURST_NAMES) do
                if body:find("/cast[^\n]*" .. n:lower()) then
                    local info = safe(C_Spell.GetSpellInfo, n)
                    local id = info and num(info.spellID)
                    if id then
                        want[id] = want[id] or {}
                        want[id][b] = true
                    end
                end
            end
        end
    end
    -- remove links that are no longer in a macro (e.g. Secret Technique taken out)
    for id, set in pairs(ourLinks) do
        for b in pairs(set) do
            if not (want[id] and want[id][b]) and MaxDps.Spells[id] then
                for i = #MaxDps.Spells[id], 1, -1 do
                    if MaxDps.Spells[id][i] == b then table.remove(MaxDps.Spells[id], i) end
                end
                set[b] = nil
            end
        end
    end
    -- add the wanted links
    for id, set in pairs(want) do
        MaxDps.Spells[id] = MaxDps.Spells[id] or {}
        ourLinks[id] = ourLinks[id] or {}
        for b in pairs(set) do
            local have = false
            for _, x in pairs(MaxDps.Spells[id]) do if x == b then have = true break end end
            if not have then
                table.insert(MaxDps.Spells[id], b)
                ourLinks[id][b] = true
            end
        end
    end
    burstButtons = found
end

-- glow a cooldown only if you know it; the Midnight glow hides itself while it's on cooldown
-- your current spell ID for a spell name (falls back to the built-in ID)
local function idFor(name, fallback)
    local info = safe(C_Spell.GetSpellInfo, name)
    return (info and num(info.spellID)) or fallback
end

-- true / false when the game reveals whether a spell is off cooldown; nil when it hides it
-- offGcd: the spell ignores the GCD (Shadow Dance, Shadow Blades), so it's only ready when it
-- really is, not "by the end of the current GCD"
local function readyNow(id, offGcd)
    local ch = safe(C_Spell.GetSpellCharges, id)
    if ch then
        local cur = num(ch.currentCharges)
        if cur then return cur >= 1 end
    end
    local c = safe(C_Spell.GetSpellCooldown, id)
    if not c then return nil end
    if bool(c.isEnabled) == false then return false end   -- waiting to start (e.g. until stealth breaks)
    local st, du = num(c.startTime), num(c.duration)
    if st and du then
        if st <= 0 or du <= 1.5 then return true end
        local gcd = safe(C_Spell.GetSpellCooldown, 61304)
        local gEnd = gcd and num(gcd.startTime) and num(gcd.duration) and (gcd.startTime + gcd.duration) or 0
        if offGcd then return st + du <= GetTime() + 0.05 end
        return st + du <= math.max(gEnd, GetTime()) + 0.05
    end
    local onGCD = bool(c.isOnGCD)
    if onGCD == true then return true end
    local active = bool(c.isActive)
    if active ~= nil then return not active end
    return nil
end

-- strict glow for Shadow Dance / Shadow Blades (and the burst macro linked to them): lights only
-- once the cooldown is at zero. ready: true / false from readyNow; nil = the game hides the time,
-- then the cooldown itself decides through a step curve (fully visible at 0, invisible before)
local stepCurve, glowColor
local strictOn = {}
local function strictGlow(id, condition, ready)
    if not id or not known(id) then return end
    if not condition or ready == false then
        if strictOn[id] then MaxDps:ClearGlowIndependent(id, id) strictOn[id] = nil end
        MaxDps.Flags[id] = false
        return
    end
    if not (MaxDps.db and MaxDps.db.global and MaxDps.db.global.enableCooldowns) then return end
    local alpha = 1
    if ready == nil then
        alpha = 0
        local ok = pcall(function()
            if not stepCurve then
                stepCurve = C_CurveUtil.CreateColorCurve()
                stepCurve:SetType(Enum.LuaCurveType.Step)
                stepCurve:AddPoint(0, CreateColor(0, 1, 0, 1))
                stepCurve:AddPoint(0.05, CreateColor(0, 1, 0, 0))
            end
            local d = C_Spell.GetSpellCooldownDuration(id)
            if d then
                local _, _, _, a = d:EvaluateRemainingDuration(stepCurve):GetRGBA()
                alpha = a
            else
                alpha = 1
            end
        end)
        if not ok then alpha = 0 end
    end
    glowColor = glowColor or CreateColor(0, 1, 0, 1)
    MaxDps.Flags[id] = true
    strictOn[id] = true
    MaxDps:GlowIndependent(id, id, nil, glowColor, alpha, "defensive")
end

local function cdGlow(id, condition)
    if not known(id) then return end
    MaxDps:GlowCooldownMidnight(id, condition and true or false)
end

---------------------------------------------------------------------------
-- rotation
---------------------------------------------------------------------------

function Rogue:Subtlety()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)
    safe(linkBurstMacro)

    local cp = comboPoints()
    local inDance = buffUp(SB.ShadowDanceBuff) or buffUpByName("Shadow Dance")
    local bladesUp = buffUp(SB.ShadowBlades) or buffUpByName("Shadow Blades")
    local stealthed = bool(safe(IsStealthed))
    if stealthed == nil then
        stealthed = buffUp(SB.Stealth, SB.SubterfugeStealth, SB.VanishBuff, SB.Subterfuge)
    end
    stealthed = stealthed or inDance
    local stealthNoDance = stealthed and not inDance
    local cpMax = num(UnitPowerMax("player", Enum.PowerType.ComboPoints))
    local finishAt = (cpMax and cpMax > 0) and math.min(CFG.FINISH_CP, cpMax) or CFG.FINISH_CP
    local enough = cp and cp >= finishAt

    -- cooldowns (glows): Goremaw's Bite first, Dance at 7 CP, Blades and Secret Technique in Dance
    local gbInfo = safe(C_Spell.GetSpellInfo, "Goremaw's Bite")
    local gb = (gbInfo and num(gbInfo.spellID)) or (known(SB.GoremawsBite) and SB.GoremawsBite) or SB.GoremawsBiteAlt
    local danceID  = idFor("Shadow Dance", SB.ShadowDance)
    local bladesID = idFor("Shadow Blades", SB.ShadowBlades)
    local stID     = idFor("Secret Technique", SB.SecretTechnique)
    local shivID   = idFor("Shiv", 5938)
    local danceReady = readyNow(danceID, true)
    -- pool energy before Shadow Dance (top players press it at 70-85 energy). Only works when the
    -- game shows your energy; never held longer than DANCE_POOL_MAX
    if danceReady == true and inCombatGrace() and not inDance then
        danceReadyAt = danceReadyAt or GetTime()
    else
        danceReadyAt = nil
    end
    local eNow = num(UnitPower("player", 3))
    local danceHold = danceReadyAt ~= nil and eNow ~= nil and eNow < CFG.DANCE_POOL_ENERGY
        and (GetTime() - danceReadyAt) < CFG.DANCE_POOL_MAX
    local bladesReady = readyNow(bladesID, true)
    cdGlow(gb, true)
    -- glow only once actually ready (false = still on cooldown; nil = game hides it, MaxDps decides)
    -- in combat only: out of combat the burst macro would fire Shadow Dance (and Blades) before the pull
    local fighting = inCombatGrace()
    -- during the opener, hold the Shadow Dance / burst macro glow until its Shadow Blades step
    local burstStep = 7
    local openerHold = CFG.OPENER and opener.armed and opener.step < burstStep
    strictGlow(danceID, fighting and not inDance and not openerHold and not danceHold, danceReady)   -- on cooldown, just not while already dancing
    strictGlow(bladesID, fighting and inDance, bladesReady)
    dbg.bladesID, dbg.bladesReady = bladesID, bladesReady
    cdGlow(stID, inDance and (cp == nil or enough))
    local gbReady = readyNow(gb)
    local stReady = readyNow(stID)
    dbg.stID, dbg.stReady = stID, stReady
    dbg.gbID, dbg.gbReady = gb, gbReady
    dbg.danceID, dbg.danceReady = danceID, danceReady
    dbg.danceOnBar = type(MaxDps.Spells) == "table" and MaxDps.Spells[danceID] and #MaxDps.Spells[danceID] or 0
    dbg.glowsOn = MaxDps.db and MaxDps.db.global and MaxDps.db.global.enableCooldowns
    if self.Flags[SB.Vanish] then MaxDps:GlowCooldownMidnight(SB.Vanish, false) end

    local targets, sureTargets = countTargets()
    local isBoss, bossSrc = bossFight()
    local bossMode = isBoss and CFG.BOSS_RULES
    local aoe, noBlackPowder
    local encRule, encRuleName = encounterRule()
    if encRule and encRule.aoeAt and targets >= encRule.aoeAt then
        bossMode = false              -- this boss's rule: normal AoE rotation with Black Powder at aoeAt+ targets
        aoe = true
    elseif bossMode then
        targets = sureTargets         -- boss fights: only confirmed enemies, so a lone boss stays single target
        aoe = targets >= 2            -- boss + adds: AoE rotation, no Black Powder
        noBlackPowder = true
    else
        aoe = targets >= CFG.AOE_TARGETS
    end
    local mode = aoe and (bossMode and "Boss + adds - AoE without Black Powder" or "AoE")
        or (bossMode and "Boss fight - single target" or "Single target")
    if encRule then mode = encRuleName .. ": " .. mode end
    if CFG.ANNOUNCE_SWITCH and InCombatLockdown() and mode ~= lastAoe then
        out(mode .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, mode) end   -- yellow text on screen too
        lastAoe = mode
    end
    dbg.boss, dbg.bossSrc = isBoss, bossSrc

    dbg.targets, dbg.aoe, dbg.cp, dbg.dance, dbg.blades, dbg.stealth = targets, aoe, cp, inDance, bladesUp, stealthed

    -- main icon: your builder/finisher priority. Needs combo points; if the game hides them the
    -- main icon stays empty (never Blizzard's suggestion) - the cooldown glows still work
    if cp == nil then
        dbg.spell, dbg.src = nil, "empty (combo points hidden)"
        return 0
    end

    -- spells are looked up by NAME (your current version of the spell) and only used if you know them
    local function spellKnown(id)
        return id and (safe(IsSpellKnownOrOverridesKnown, id) == true or safe(IsPlayerSpell, id) == true)
    end
    -- on one of your action bars? (MaxDps keeps a list of spells per button)
    local function onBar(id)
        local bars = MaxDps.Spells
        if type(bars) ~= "table" or next(bars) == nil then return true end   -- list not built yet
        if bars[id] then return true end
        local base = FindBaseSpellByID and num(safe(FindBaseSpellByID, id))
        local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, id))
        if (base and bars[base]) or (over and bars[over]) then return true end
        -- MaxDps's list can miss a button (e.g. a macro); ask the game where the spell sits
        if C_ActionBar and C_ActionBar.FindSpellActionButtons then
            local slots = safe(C_ActionBar.FindSpellActionButtons, id)
            if type(slots) == "table" and #slots > 0 then return true end
        end
        return false
    end
    -- false only if the spell can't be used at all right now; short on energy still counts as usable
    local function usableIgnoringEnergy(id)
        local ok, usable, noPower = pcall(C_Spell.IsSpellUsable, id)
        if not ok then return true end
        if bool(usable) ~= false then return true end
        return bool(noPower) == true
    end
    local function pickPass(needBar, ...)
        for i = 1, select("#", ...) do
            local name = select(i, ...)
            local info = safe(C_Spell.GetSpellInfo, name)
            local id = info and num(info.spellID)
            -- must be known and not flatly unusable (e.g. Shadowstrike outside stealth);
            -- first pass prefers spells found on your bars
            if spellKnown(id) and (not needBar or onBar(id)) and usableIgnoringEnergy(id) then
                -- show what's actually on your bar (e.g. Coup de Grace replacing Eviscerate)
                local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, id))
                if over and over ~= 0 and over ~= id and spellKnown(over) then return over end
                return id
            end
        end
    end
    local function pick(...)
        return pickPass(true, ...) or pickPass(false, ...)
    end

    -- true only while Eviscerate's button currently shows Coup de Grace
    local function coupActive()
        local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, SB.Eviscerate))
        return over ~= nil and over ~= 0 and over ~= SB.Eviscerate
    end
    dbg.coup = coupActive()

    local spell
    -- your single-target opener: armed while you're in Stealth out of combat
    if not fighting then
        -- out of combat (past the Vanish grace): the next pull always starts the opener at step 1
        opener.startedAt = nil
        if stealthNoDance and CFG.OPENER then
            opener.armed, opener.step = true, 1
        else
            opener.armed, opener.step = false, 1
        end
    end
    local function openerSpell()
        if not opener.armed then return nil end   -- same opener for single target and AoE
        if fighting and opener.startedAt and GetTime() - opener.startedAt > CFG.OPENER_MAX_TIME then
            opener.armed = false
            return nil
        end
        while opener.step <= #OPENER_STEPS do
            local n = OPENER_STEPS[opener.step]
            local id
            if n == "Eviscerate" then
                id = pick("Coup de Grace", "Eviscerate")
                -- no combo point to spend (e.g. Goremaw's Bite unavailable): build one first
                if id and (cp or 0) < 1 then
                    id = aoe and pick("Shuriken Storm") or pick("Gloomblade", "Backstab") or "wait"
                end
            elseif n == "Shadowstrike" then
                id = stealthed and pick("Shadowstrike") or nil
            elseif n == "Shuriken Storm" then
                id = pick("Shuriken Storm")
            else
                local sid = idFor(n, nil)
                if n == "Vanish" and soloRaid() then sid = nil end   -- soloing a raid: skip Vanish
                if sid and known(sid) then
                    local r = readyNow(sid, n == "Vanish" or n == "Shadow Dance" or n == "Shadow Blades")
                    if r ~= false then id = sid end
                    if n == "Shadow Dance" and inDance then id = nil end
                    if n == "Shadow Blades" and bladesUp then id = nil end
                    -- your burst macro (#showtooltip Shadow Dance) casts both: show its icon, Shadow Dance
                    if n == "Shadow Blades" and id and burstButtons > 0 and not inDance
                        and known(danceID) and readyNow(danceID, true) ~= false then id = danceID end
                    if not fighting and (n == "Shadow Dance" or n == "Shadow Blades") then id = "wait" end
                end
            end
            if id == "wait" then return nil, true end
            if id then return id end
            opener.step = opener.step + 1                                       -- not known / not ready: skip
        end
        opener.armed = false
        return nil
    end
    local oSpell, oWait = openerSpell()
    dbg.opener = opener.armed and (opener.step .. "/" .. #OPENER_STEPS .. " " .. tostring(OPENER_STEPS[opener.step])) or "off"
    local stealthOpener = (not aoe or CFG.OPENER) and stealthNoDance and pick("Shadowstrike")
    if oSpell then
        spell = oSpell
    elseif oWait then
        dbg.spell, dbg.src = nil, "opener: waiting"
        return 0
    -- single target from stealth (Stealth / Vanish, not Shadow Dance): open with Shadowstrike
    elseif stealthOpener then
        spell = stealthOpener
    -- pooling energy for Shadow Dance (energy visible, below DANCE_POOL_ENERGY, at most DANCE_POOL_MAX s)
    elseif fighting and not inDance and danceHold and known(danceID) then
        dbg.spell, dbg.src = nil, "pooling energy for Shadow Dance"
        return 0
    -- Shadow Dance on cooldown: main icon too, when the game says it's ready (off the GCD, so it goes first)
    elseif fighting and not inDance and danceReady == true and known(danceID) then
        spell = danceID
    -- Goremaw's Bite on cooldown (your top priority builder)
    elseif gbReady == true and known(gb) and usableIgnoringEnergy(gb) then
        spell = gb
    -- Secret Technique during Shadow Dance at 7 combo points, when the game says it's ready
    elseif inDance and enough and stReady == true and known(stID) and usableIgnoringEnergy(stID) then
        spell = stID
    -- boss fights: Shiv right before Coup de Grace inside Shadow Dance (Secret Technique > Shiv > Coup de Grace)
    elseif CFG.SHIV_BEFORE_COUP and isBoss and inDance and enough and coupActive() and known(shivID)
        and readyNow(shivID) == true and usableIgnoringEnergy(shivID) then
        spell = shivID
    elseif aoe then
        if (stealthNoDance or buffUp(SB.SilentStorm) or buffUpByName("Silent Storm")) then
            spell = pick("Shuriken Storm")
        elseif enough then
            if noBlackPowder then
                spell = pick("Coup de Grace", "Eviscerate")
            elseif coupActive() then
                -- Coup de Grace only while Eviscerate has actually turned into it (talent "known" isn't enough)
                spell = pick("Coup de Grace", "Black Powder")
            else
                spell = pick("Black Powder")
            end
        end
        spell = spell or pick("Shuriken Storm")
    else
        if stealthNoDance then
            spell = pick("Shadowstrike")
        elseif enough then
            spell = pick("Coup de Grace", "Eviscerate")
        elseif stealthed then
            spell = pick("Shadowstrike")
        end
        spell = spell or pick("Gloomblade", "Backstab")
    end
    if not spell then
        -- nothing from the list is known / usable: main icon stays empty (never Blizzard's suggestion)
        dbg.spell, dbg.src = nil, "empty (no known spell)"
        return 0
    end

    -- not enough energy yet: empty icon while you pool (Shadow Dance is free)
    if CFG.WAIT_FOR_ENERGY and spell ~= danceID then
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, spell)
        local ub, np = ok and bool(u), ok and bool(noPower)
        local afford = true
        if ub == false and np == true then
            afford = false
        elseif ub == nil then
            -- the game hides it: compare your energy with the spell's cost when both are readable
            local energy = num(UnitPower("player", Enum.PowerType.Energy))
            local costs = safe(C_Spell.GetSpellPowerCost, spell)
            if energy and type(costs) == "table" then
                for _, c in ipairs(costs) do
                    local t, amt = num(c.type), num(c.cost)
                    if amt and (t == nil or t == Enum.PowerType.Energy) and energy < amt then afford = false end
                end
            end
        end
        if not afford then
            dbg.spell, dbg.src = nil, "empty (pooling energy for " .. (str(safe(C_Spell.GetSpellName, spell)) or "?") .. ")"
            return 0
        end
    end

    MaxDps.customRotationEabled = true   -- tells MaxDps to show this instead of Blizzard's suggestion
    dbg.spell, dbg.src = spell, "this module"
    return spell or 0
end

end)
