-- generated from MaxDps_Rogue/Specialization/Assassination.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Rogue", "Assassination", function(...)
local _, addonTable = ...
local Rogue = addonTable.Rogue
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Assassination Rogue (Fatebound) for MaxDps_Rogue (Midnight) - custom module, from your guide.

     * Main icon, single target: Garrote (from stealth / Improved Garrote, Vanish before Deathmark),
       Rupture at 7 CP, Deathmark, Kingsbane synced with Deathmark, Envenom at 7 CP, Shiv,
       Thistle Tea when low on energy, Ambush when usable, Mutilate.
     * AoE (2+ targets on trash, 3+ on bosses, per-boss rules below): Garrote (twice from stealth),
       Rupture at 7 CP, Crimson Tempest to spread bleeds (every time it's ready at 5+ targets),
       Deathmark, Kingsbane, Vanish to re-apply Improved Garrote, Envenom at 7 CP,
       Thistle Tea, Fan of Knives.
     * Out of combat: Deadly Poison / Amplifying Poison if missing.
     * Cooldowns are only suggested when the GAME says they're ready - never guessed.
     * Empty icon = pooling energy (nothing affordable right now).
     * Buffs in combat: put Envenom, Improved Garrote and Blindside in Blizzard's Cooldown Manager
       (Tracked Buffs). Garrote, Rupture and Deathmark on the target are read from the target when
       the game allows, otherwise from your own casts.

     Commands: /run MaxDps.AssaTargets(n) (nil = auto)   /run MaxDps.AssaDummyMode()   /run MaxDps.AssaDebug()
               /run MaxDps.AssaBoss(true|false|nil)
]]

local CFG = {
    AOE_TARGETS          = 2,    -- AoE priority at this many targets or more
    FINISH_CP            = 7,    -- finishers (Rupture, Envenom) at this many combo points or more
                                 -- (top 40 season logs: ~70% at 7); your maximum if it's lower
    BOSS_AOE_TARGETS     = 3,    -- bosses: AoE priority from this many targets (unless the boss has a rule below)
    CT_SPAM_TARGETS      = 5,    -- AoE: Crimson Tempest whenever ready (before Fan of Knives) at this many targets
    GARROTE_PANDEMIC     = 5.4,  -- "Garrote in pandemic": this many seconds or less left
    RUPTURE_PANDEMIC     = 7.2,  -- "Rupture in pandemic"
    GARROTE_DURATION     = 18,   -- backup timers (used when the game hides the target's debuffs)
    RUPTURE_BASE         = 4,    -- Rupture: base + per combo point
    RUPTURE_PER_CP       = 4,
    DEATHMARK_DURATION   = 16,
    ENVENOM_PER_CP       = 1,    -- Envenom buff: 1s + 1s per combo point
    KINGSBANE_SYNC       = 15,   -- hold Kingsbane if Deathmark comes up within this many seconds
    VANISH_BEFORE_DEATHMARK = true, -- single target: Vanish -> Garrote right before Deathmark
    VANISH_DEATHMARK_WINDOW = 2, -- ...when Deathmark is ready or within this many seconds
    AOE_VANISH           = true, -- AoE: Vanish to re-apply Improved Garrote when Garrote is running out
    CT_SPREAD_CASTS      = 2,    -- AoE: Crimson Tempest casts to spread bleeds after new enemies join
    CT_REFRESH           = 14,   -- AoE: spread again when the last Crimson Tempest is this old
    THISTLE_TEA_PCT      = 30,   -- Thistle Tea below this much energy (%), or when the game says you're out
    SUGGEST_POISONS      = true, -- out of combat: Deadly Poison / Amplifying Poison if missing
    RANGE_SPELL          = "Blind", -- enemies must be in range of this spell to count (15 yd)
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.5,  -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_BOSS           = nil,  -- true / false forces boss or trash; resets when combat ends
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when the priority changes
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}
-- Per-boss AoE threshold (from the top 5 Assassination logs of the season in each dungeon, 40 runs).
-- Key = encounter name or a boss's name (spaces, capitals and punctuation don't matter).
-- Bosses not listed: AoE from CFG.BOSS_AOE_TARGETS (3). Trash: AoE from CFG.AOE_TARGETS (2).
local KYRAKKA = { aoeAt = 2, label = "Kyrakka and Erkhart Stormvein" }
local DAZAR   = { aoeAt = 2, label = "King Dazar" }
local ENCOUNTERS = {
    -- Fan of Knives from 2 targets
    ["King Dazar"] = DAZAR, ["Dazar, The First King"] = DAZAR, ["T'zala"] = DAZAR,
    ["Sentinel of Winter"] = { aoeAt = 2 },
    ["Kokia Blazehoof"] = { aoeAt = 2 },
    ["Kyrakka and Erkhart Stormvein"] = KYRAKKA, ["Kyrakka"] = KYRAKKA, ["Erkhart Stormvein"] = KYRAKKA,
    -- Fan of Knives from 4 targets
    ["Lithiel Cinderfury"] = { aoeAt = 4 },
    ["Ziekett"] = { aoeAt = 4 }, ["Ziekket"] = { aoeAt = 4, label = "Ziekett" },
    ["The Golden Serpent"] = { aoeAt = 4 }, ["Golden Serpent"] = { aoeAt = 4, label = "The Golden Serpent" },
    ["Ikuzz the Light Hunter"] = { aoeAt = 4 }, ["Ikuzz"] = { aoeAt = 4, label = "Ikuzz the Light Hunter" },
}

local NAMES = {
    Garrote = "Garrote", Rupture = "Rupture", Mutilate = "Mutilate", Envenom = "Envenom",
    Deathmark = "Deathmark", Kingsbane = "Kingsbane", Ambush = "Ambush", FanOfKnives = "Fan of Knives",
    CrimsonTempest = "Crimson Tempest", Shiv = "Shiv", ThistleTea = "Thistle Tea", Vanish = "Vanish",
    DeadlyPoison = "Deadly Poison", AmplifyingPoison = "Amplifying Poison",
}
local FALLBACK_ID = {
    Garrote = 703, Rupture = 1943, Mutilate = 1329, Envenom = 32645, Deathmark = 360194, Kingsbane = 385627,
    Ambush = 8676, FanOfKnives = 51723, CrimsonTempest = 121411, Shiv = 5938, ThistleTea = 381623,
    Vanish = 1856, DeadlyPoison = 2823, AmplifyingPoison = 381664,
}
local AURAS = {
    Envenom = "Envenom", ImprovedGarrote = "Improved Garrote", Blindside = "Blindside",
    DeadlyPoison = "Deadly Poison", AmplifyingPoison = "Amplifying Poison", Subterfuge = "Subterfuge",
}
local AURA_ALT = {}
local managedNames = { ["Deathmark"] = true, ["Kingsbane"] = true, ["Vanish"] = true, ["Thistle Tea"] = true,
                       ["Shiv"] = true }
-- spells with a cooldown: only suggested when the game says they're ready
local COOLDOWNS = { Deathmark = true, Kingsbane = true, Shiv = true, ThistleTea = true, Vanish = true }
-- cooldowns that ignore the global cooldown: only when ready right now
local OFF_GCD = { Vanish = true, ThistleTea = true }
-- spells that need the energy now
local ENERGY = { Garrote = true, Rupture = true, Mutilate = true, Envenom = true, Kingsbane = true, Ambush = true,
                 FanOfKnives = true, CrimsonTempest = true, Shiv = true }
local ENERGY_COST = { Garrote = 45, Rupture = 25, Mutilate = 50, Envenom = 35, Kingsbane = 35, Ambush = 50,
                      FanOfKnives = 35, CrimsonTempest = 45, Shiv = 30 }

local encName, encID
local inEncounter = false
local lastAnnounced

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99AssaRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99AssaRot|r " .. msg, "info")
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
-- names of the buffs Blizzard's Cooldown Manager is tracking right now (for AssaDebug)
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
-- other names a buff can show under 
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
    -- never report combat, so they stay "trash" (force with /run MaxDps.AssaBoss(true) to test)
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
-- cast tracking: Garrote / Rupture / Deathmark backups on the target, Improved Garrote snapshot,
-- Crimson Tempest spreading, stealth
---------------------------------------------------------------------------
local garroteUntil, ruptureUntil, deathmarkUntil, envenomUntil = 0, 0, 0, 0
local garroteImproved = false      -- your Garrote on the target was cast with Improved Garrote
local lastGarroteAt = 0
local stealthEndedAt = 0           -- when you last left stealth
local wasStealthed = false
local lastCP = 0
local ctCasts, ctLastAt, ctTargets = 0, 0, 0
local impGarroteActive = false     -- set each update (stealthed or Improved Garrote buff)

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
local castWatch = CreateFrame("Frame")
castWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castWatch:RegisterEvent("PLAYER_TARGET_CHANGED")
castWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
castWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
castWatch:RegisterEvent("ENCOUNTER_START")
castWatch:RegisterEvent("ENCOUNTER_END")
castWatch:SetScript("OnEvent", function(_, event, a1, a2, sid)
    local now = GetTime()
    if event == "ENCOUNTER_START" then
        encID, encName = num(a1), str(a2)
        inEncounter = true
        return
    elseif event == "ENCOUNTER_END" then
        encID, encName = nil, nil
        inEncounter = false
        return
    elseif event == "PLAYER_TARGET_CHANGED" then
        garroteUntil, ruptureUntil, deathmarkUntil, garroteImproved = 0, 0, 0, false
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        ctCasts, ctLastAt, ctTargets = 0, 0, 0
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        lastAnnounced = nil
        ctCasts, ctLastAt, ctTargets = 0, 0, 0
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
    local cp = lastCP > 0 and lastCP or 5
    if name == NAMES.Garrote then
        garroteUntil = now + CFG.GARROTE_DURATION
        garroteImproved = impGarroteActive or bool(safe(IsStealthed)) == true
        lastGarroteAt = now
    elseif name == NAMES.Rupture then
        ruptureUntil = now + CFG.RUPTURE_BASE + CFG.RUPTURE_PER_CP * cp
    elseif name == NAMES.Envenom then
        envenomUntil = now + 1 + CFG.ENVENOM_PER_CP * cp
    elseif name == NAMES.Deathmark then
        deathmarkUntil = now + CFG.DEATHMARK_DURATION
    elseif name == NAMES.CrimsonTempest then
        ctCasts, ctLastAt = ctCasts + 1, now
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
-- commands
---------------------------------------------------------------------------
local dbg = {}
MaxDps.AssaBoss = function(v)
    CFG.FORCE_BOSS = v
    out("boss mode: " .. (v == nil and "auto" or (v and "forced BOSS" or "forced TRASH")))
end
MaxDps.AssaTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.AssaDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.AssaEncounter = function()
    out(string.format("encounter=%s (id %s)", tostring(encName), tostring(encID)))
end
local function s1(v) return v == nil and "?" or (v >= 999 and "cd" or string.format("%.1f", v)) end
MaxDps.AssaDebug = function()
    out(string.format("boss=%s (%s)  targets=%s  mode=%s", tostring(dbg.boss), tostring(dbg.bossSrc),
        tostring(dbg.targets), tostring(dbg.mode)))
    out(string.format("icon=%s  why=%s  cp=%s  energy=%s/%s",
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.why), tostring(dbg.cp), tostring(dbg.energy), tostring(dbg.energyMax)))
    out(string.format("target: garrote %ss (improved=%s)  rupture %ss  deathmark %ss  [%s]",
        s1(dbg.garrote), tostring(garroteImproved), s1(dbg.rupture), s1(dbg.deathmark), tostring(dbg.dotSrc)))
    out(string.format("stealthed=%s  improvedGarrote=%s  envenom=%s  blindside=%s  crimsonTempest casts=%d (last %.0fs ago)",
        tostring(dbg.stealthed), tostring(dbg.impBuff), tostring(dbg.envenom), tostring(dbg.blindside),
        ctCasts, ctLastAt > 0 and (GetTime() - ctLastAt) or -1))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "Deathmark", "Kingsbane", "Vanish", "Shiv", "ThistleTea" }) do
        local r = dbg.cd and dbg.cd[k]
        out(string.format("  %s [%s]: %s", NAMES[k], tostring(dbg.cdHow and dbg.cdHow[k]), r == nil and "hidden by game / not known" or
            (r <= 0 and "ready" or (r >= 999 and "on cooldown" or string.format("%.1fs left", r)))))
    end
    for _, l in ipairs(unitLog) do out("  " .. l) end
end


---------------------------------------------------------------------------
-- rotation
---------------------------------------------------------------------------
function Rogue:Assassination()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = inCombatGrace()

    -- end of the current GCD: a cooldown that is up by then counts as ready (spell queue)
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
    local shift = shiftEnd - now

    local ids, cdRem, cdHow = {}, {}, {}
    for k in pairs(NAMES) do ids[k] = idOf(k) end
    local noVanish = soloRaid()
    local function have(k)
        if k == "Vanish" and noVanish then return false end
        return known(ids[k])
    end

    local energy = num(UnitPower("player", Enum.PowerType.Energy))
    local energyMax = num(UnitPowerMax("player", Enum.PowerType.Energy))
    local cp = num(UnitPower("player", Enum.PowerType.ComboPoints))
    if cp and cp > 0 then lastCP = cp end
    local cpMax = num(UnitPowerMax("player", Enum.PowerType.ComboPoints))
    local finishAt = (cpMax and cpMax > 0) and math.min(CFG.FINISH_CP, cpMax) or CFG.FINISH_CP
    local finisher = cp ~= nil and cp >= finishAt
    local notFull = cp == nil or cp < finishAt

    -- stealth (Stealth, Vanish, Subterfuge) and Improved Garrote
    local stealthed = bool(safe(IsStealthed))
    if stealthed == nil then stealthed = buff("Subterfuge") end
    stealthed = stealthed and true or false
    if wasStealthed and not stealthed then stealthEndedAt = now end
    wasStealthed = stealthed
    local impBuff = buff("ImprovedGarrote")
    impGarroteActive = stealthed or impBuff
    local blindside = buff("Blindside")
    local envUp = buff("Envenom") or now < envenomUntil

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
    local lowEnergy = false
    local function usable(k, strict)   -- strict: also needs the energy now
        local ok, u, noPower = pcall(C_Spell.IsSpellUsable, ids[k])
        local ub = ok and bool(u)
        if ub == false then
            if bool(noPower) == true then
                if k == "Mutilate" or k == "FanOfKnives" then lowEnergy = true end
                return not strict
            end
            return false
        end
        if ub == true then return true end
        -- the game hides it
        if k == "Ambush" then return stealthed or blindside end
        if strict and energy then
            local cost = costOf(k)
            if cost and energy < cost then
                if k == "Mutilate" or k == "FanOfKnives" then lowEnergy = true end
                return false
            end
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
    local poolPass = false
    local function ready(k)
        if not have(k) then return false end
        if not usable(k, ENERGY[k] and not poolPass) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= (OFF_GCD[k] and 0 or shift) + 0.05
        end
        if k == "Garrote" and not impGarroteActive then   -- Garrote's own cooldown (none in stealth)
            local r = cd(k)
            if r and r > shift + 0.05 then return false end
        end
        return true
    end

    -- target debuffs
    local garroteLeft, src1 = targetDebuff(NAMES.Garrote, garroteUntil, now)
    local ruptureLeft = targetDebuff(NAMES.Rupture, ruptureUntil, now)
    local deathmarkLeft = targetDebuff(NAMES.Deathmark, deathmarkUntil, now)
    if garroteLeft <= 0 then garroteImproved = false end
    local garroteUp, ruptureUp, deathmarkUp = garroteLeft > 0, ruptureLeft > 0, deathmarkLeft > 0
    local garrotePandemic = garroteLeft <= CFG.GARROTE_PANDEMIC + shift
    local rupturePandemic = ruptureLeft <= CFG.RUPTURE_PANDEMIC + shift
    local dmIn = have("Deathmark") and cd("Deathmark") or nil
    local dmReady = ready("Deathmark")
    local dmSoon = dmIn ~= nil and dmIn <= CFG.VANISH_DEATHMARK_WINDOW + shift

    local targets = countTargets()
    local isBoss, bossSrc = bossFight()
    local aoeAt, ruleLabel = CFG.AOE_TARGETS, nil
    if isBoss then
        local rule, label = encounterRule()
        if rule and rule.aoeAt then aoeAt, ruleLabel = rule.aoeAt, label else aoeAt = CFG.BOSS_AOE_TARGETS end
    end
    local aoe = targets >= aoeAt
    local mode = (aoe and "AoE" or "Single target") .. (isBoss and (" (boss" .. (ruleLabel and (": " .. ruleLabel) or "") .. ", AoE at " .. aoeAt .. "+)") or "")
    if CFG.ANNOUNCE_SWITCH and inCombat and mode ~= lastAnnounced then
        out(mode .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, mode) end   -- yellow text on screen too
        lastAnnounced = mode
    end
    -- new enemies joined: spread bleeds again with Crimson Tempest
    if targets > ctTargets then ctCasts = 0 end
    ctTargets = targets

    local why
    local function poisons()
        if inCombat or not CFG.SUGGEST_POISONS then return end
        if have("DeadlyPoison") and not buff("DeadlyPoison") then why = "Deadly Poison missing" return "DeadlyPoison" end
        if have("AmplifyingPoison") and not buff("AmplifyingPoison") then why = "Amplifying Poison missing" return "AmplifyingPoison" end
    end
    -- Improved Garrote window (stealth, or the few seconds after it): put up a strong Garrote
    local function improvedGarrote(aoeMode)
        if not impGarroteActive or not ready("Garrote") then return end
        if not garroteImproved or garrotePandemic then why = "Garrote with Improved Garrote" return "Garrote" end
        -- re-cast once after leaving stealth to extend it (AoE: straight away; single target: after Rupture)
        if not stealthed and lastGarroteAt < stealthEndedAt and (aoeMode or ruptureUp) then
            why = "Garrote again to extend Improved Garrote" return "Garrote"
        end
    end
    local function kingsbaneOK()
        if not ready("Kingsbane") then return false end
        if deathmarkUp then return true end
        if not have("Deathmark") then return true end
        return dmIn ~= nil and dmIn > CFG.KINGSBANE_SYNC   -- Deathmark far away: don't hold it
    end
    local function thistleTea()
        if not ready("ThistleTea") then return false end
        if energy and energyMax and energyMax > 0 then return energy / energyMax * 100 < CFG.THISTLE_TEA_PCT end
        return lowEnergy
    end

    local function singleTarget()
        local p = poisons(); if p then return p end
        local s = improvedGarrote(false); if s then return s end
        -- Vanish right before Deathmark, for an Improved Garrote
        if CFG.VANISH_BEFORE_DEATHMARK and inCombat and not stealthed and not impBuff and not garroteImproved
            and dmSoon and ready("Vanish") then why = "Vanish -> Garrote before Deathmark" return "Vanish" end
        if garrotePandemic and ready("Garrote") then why = "Garrote missing / pandemic" return "Garrote" end
        if finisher and rupturePandemic and ready("Rupture") then why = "Rupture missing / pandemic" return "Rupture" end
        -- Deathmark with both bleeds up (opener: after the first Envenom)
        if dmReady and garroteUp and ruptureUp and (envUp or not have("Envenom")) then why = "Deathmark" return "Deathmark" end
        if kingsbaneOK() then why = "Kingsbane (synced with Deathmark)" return "Kingsbane" end
        if finisher and ready("Envenom") then why = "Envenom at max CP" return "Envenom" end
        if thistleTea() then why = "Thistle Tea (low energy)" return "ThistleTea" end
        if notFull and not dmReady and ready("Shiv") then why = "Shiv on cooldown" return "Shiv" end
        if notFull and ready("Ambush") then why = "Ambush" return "Ambush" end   -- usable from stealth / Blindside
        if notFull and ready("Mutilate") then why = "Mutilate" return "Mutilate" end
    end
    local function aoeRot()
        local p = poisons(); if p then return p end
        local s = improvedGarrote(true); if s then return s end
        if garrotePandemic and ready("Garrote") then
            if CFG.AOE_VANISH and inCombat and not stealthed and not impBuff and ready("Vanish") then
                why = "Vanish to re-apply Improved Garrote" return "Vanish" end
            why = "Garrote missing / pandemic" return "Garrote"
        end
        if finisher and rupturePandemic and ready("Rupture") then why = "Rupture missing / pandemic" return "Rupture" end
        if dmReady and garroteUp and ruptureUp then why = "Deathmark" return "Deathmark" end
        if kingsbaneOK() then why = "Kingsbane" return "Kingsbane" end
        if finisher and ready("Envenom") then why = "Envenom at max CP" return "Envenom" end
        if thistleTea() then why = "Thistle Tea (low energy)" return "ThistleTea" end
        -- spread bleeds with Crimson Tempest once Rupture is out, then Fan of Knives
        if notFull and targets >= CFG.CT_SPAM_TARGETS and ruptureUp and ready("CrimsonTempest") then
            why = "Crimson Tempest (" .. CFG.CT_SPAM_TARGETS .. "+ targets)" return "CrimsonTempest" end
        local spread = ruptureUp and (ctCasts < CFG.CT_SPREAD_CASTS or now - ctLastAt > CFG.CT_REFRESH)
        if notFull and spread and ready("CrimsonTempest") then why = "Crimson Tempest to spread bleeds" return "CrimsonTempest" end
        if notFull and ready("FanOfKnives") then why = "Fan of Knives" return "FanOfKnives" end
        if notFull and ready("Mutilate") then why = "Mutilate" return "Mutilate" end
    end

    local key = aoe and aoeRot() or singleTarget()
    if not key then
        -- nothing affordable: empty icon while energy comes back
        poolPass = true
        local poolFor = aoe and aoeRot() or singleTarget()
        poolPass = false
        why = "pooling energy" .. (poolFor and (" for " .. (NAMES[poolFor] or poolFor)) or "")
    end

    dbg.boss, dbg.bossSrc, dbg.targets, dbg.mode = isBoss, bossSrc, targets, mode
    dbg.cp, dbg.energy, dbg.energyMax, dbg.why = cp, energy, energyMax, why
    dbg.garrote, dbg.rupture, dbg.deathmark, dbg.dotSrc = garroteLeft, ruptureLeft, deathmarkLeft, src1
    dbg.stealthed, dbg.impBuff, dbg.envenom, dbg.blindside = stealthed, impBuff, envUp, blindside
    for _, k in ipairs({ "Deathmark", "Kingsbane", "Vanish", "Shiv", "ThistleTea" }) do if have(k) then cd(k) end end
    dbg.cd, dbg.cdHow = cdRem, cdHow

    local spell = key and ids[key]
    dbg.spell = spell
    MaxDps.customRotationEabled = true
    return spell or 0
end

end)
