-- generated from MaxDps_Hunter/Specialization/Marksmanship.lua by tools/build_custom_addon.py - edit the source file, not this one
local _, ns = ...
ns.register("Hunter", "Marksmanship", function(...)
local _, addonTable = ...
local Hunter = addonTable.Hunter
local MaxDps = _G.MaxDps
if not MaxDps then return end

--[[ Marksmanship Hunter (Sentinel) for MaxDps_Hunter (Midnight) - modified module.
     Replaces MaxDps_Hunter\Specialization\Marksmanship.lua. Turn OFF any Marksmanship custom rotation.

     * Main icon follows three priority lists:
         - Single target (1 target, or 2 targets without Aspect of the Hydra): Arcane Shot spends Precise Shots.
         - Cleave (Aspect of the Hydra, 2+ targets): Multi-Shot replaces Arcane Shot.
         - Trick Shots (3+ targets with Trick Shots talented): Rapid Fire / Aimed Shot only with Trick Shots up.
     * Cooldowns (Explosive Shot, Volley, Trueshot, Rapid Fire, Aimed Shot, Moonlight Chakram) are only
       suggested when the GAME says they're ready, never from a guessed timer.
     * Opener: out of combat, Hunter's Mark (if your target doesn't have it), then a pre-cast Aimed Shot.
       After that the priority lists play the opener on their own
       (Explosive x2 > Volley > Trueshot > Rapid Fire > spend Precise Shots > Aimed Shot ...).
     * Buffs in combat: put Trueshot, Precise Shots and Trick Shots in Blizzard's Cooldown Manager
       (Tracked Buffs). If the game hides them, the module falls back on your own casts.

     Commands: /run MaxDps.MMTargets(n) (nil = auto)   /run MaxDps.MMDummyMode()   /run MaxDps.MMDebug()
               /run MaxDps.MMMode("st" | "cleave" | "trick" | nil)  -- force a priority list for this fight
]]

local CFG = {
    TRICKSHOTS_TARGETS   = 3,    -- Trick Shots list from this many targets (if Trick Shots is talented)
    CLEAVE_TARGETS       = 2,    -- Cleave list (Multi-Shot instead of Arcane Shot) from this many targets with Hydra
    CHAKRAM_TS_END       = 4,    -- Moonlight Chakram when Trueshot has this many seconds or less left
    CHAKRAM_AIMED_MAX    = 0,    -- "low on Aimed Shot charges": this many charges or fewer
    TRICKSHOTS_MULTI     = true, -- Trick Shots list: Multi-Shot to (re)apply Trick Shots when it's missing
    TRUESHOT_DURATION    = 15,   -- backup timer when the Trueshot buff can't be read (sec)
    PRECAST              = true, -- out of combat: Hunter's Mark, then Aimed Shot
    RANGE_SPELL          = "Steady Shot", -- enemies must be in range of this spell to count
    REQUIRE_IN_COMBAT    = true, -- skip enemies that aren't in combat (dummies always count)
    COUNT_ONLY_DAMAGED   = true, -- skip full-health enemies (idle packs) when health is readable
    COUNT_SMOOTH         = 0.3,    -- use the highest count seen in the last N seconds (stops flicker; 0 = off)
    FORCE_TARGETS        = nil,  -- a number forces the target count
    FORCE_MODE           = nil,  -- "st" / "cleave" / "trick" forces a list
    FORCE_CLEARS_AFTER_COMBAT = true,
    ANNOUNCE_SWITCH      = true, -- chat line when the priority list changes (and at the start of each fight)
    SCREEN_SWITCH        = true, -- also show those switches as yellow text on screen (like the toggle macro)
}

local NAMES = {
    ExplosiveShot = "Explosive Shot", Volley = "Volley", Trueshot = "Trueshot",
    MoonlightChakram = "Moonlight Chakram", AimedShot = "Aimed Shot", RapidFire = "Rapid Fire",
    KillShot = "Kill Shot", ArcaneShot = "Arcane Shot", MultiShot = "Multi-Shot", SteadyShot = "Steady Shot",
    HuntersMark = "Hunter's Mark", TrickShots = "Trick Shots", Hydra = "Aspect of the Hydra",
}
local FALLBACK_ID = {
    ExplosiveShot = 212431, Volley = 260243, Trueshot = 288613, MoonlightChakram = 1264902,
    AimedShot = 19434, RapidFire = 257044, KillShot = 53351, ArcaneShot = 185358, MultiShot = 2643,
    SteadyShot = 56641, HuntersMark = 257284, TrickShots = 257621, Hydra = 470945,
}
local AURAS = { Trueshot = "Trueshot", PreciseShots = "Precise Shots", TrickShots = "Trick Shots" }
-- cooldowns this file handles itself: the generic "offensive cooldowns" glow skips them
local managedNames = { ["Trueshot"] = true, ["Volley"] = true }
-- spells with a cooldown / charges: only suggested when the game says they're ready
local COOLDOWNS = { ExplosiveShot = true, Volley = true, Trueshot = true, MoonlightChakram = true,
                    AimedShot = true, RapidFire = true, KillShot = true }
-- spells that need the Focus now (otherwise Steady Shot comes first)
local FOCUS = { ExplosiveShot = true, AimedShot = true, KillShot = true, ArcaneShot = true, MultiShot = true }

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
        frame:AddMessage("|cff33ff99MaxDps|r |cff33ff99MMRot|r " .. msg)
    else
        MaxDps:Print("|cff33ff99MMRot|r " .. msg, "info")
    end
end

local function idOf(key)
    local info = safe(C_Spell.GetSpellInfo, NAMES[key])
    return (info and num(info.spellID)) or FALLBACK_ID[key]
end
local function known(id)
    return id and (safe(IsSpellKnownOrOverridesKnown, id) == true or safe(IsPlayerSpell, id) == true) or false
end
local function talented(key)
    return known(FALLBACK_ID[key]) or known(idOf(key))
end

---------------------------------------------------------------------------
-- buffs: real aura API when readable, else Blizzard's Cooldown Manager, else our own casts
---------------------------------------------------------------------------
-- true / false if the Cooldown Manager tracks this buff, nil if it doesn't
local function viewerBuff(name)
    local cv = C_CooldownViewer
    if not (cv and cv.GetCooldownViewerCooldownInfo) then return nil end
    local seen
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
                    seen = false
                end
            end
        end
    end
    return seen
end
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

-- returns state, source. state nil = can't tell
local function buffState(key)
    local name = AURAS[key]
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if a ~= nil and not isSecret(a) then return true, "aura", a end
    if a == nil and not InCombatLockdown() then return false, "aura" end
    local v = viewerBuff(name)
    if v ~= nil then return v, "Cooldown Manager" end
    return nil, "hidden"
end

---------------------------------------------------------------------------
-- cast tracking: backups for Trueshot / Precise Shots / Trick Shots when the game hides the buffs
---------------------------------------------------------------------------
local trueshotUntil, preciseFlag, trickFlag = 0, false, false
local lastTargets = 1
local lastAnnounced   -- last mode printed in chat; cleared when combat ends so every fight prints its mode
local castWatch = CreateFrame("Frame")
castWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
castWatch:SetScript("OnEvent", function(_, event, _, _, sid)
    local now = GetTime()
    if event == "PLAYER_REGEN_ENABLED" then
        lastAnnounced = nil
        trickFlag = false
        if CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_TARGETS then
            CFG.FORCE_TARGETS = nil
            out("combat ended - target count back to auto")
        end
        if CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_MODE ~= nil then
            CFG.FORCE_MODE = nil
            out("combat ended - priority list back to auto")
        end
        return
    end
    sid = num(sid)
    local name = sid and str(C_Spell.GetSpellName(sid))
    if not name then return end
    if name == NAMES.Trueshot then
        trueshotUntil = now + CFG.TRUESHOT_DURATION
    elseif name == NAMES.AimedShot then
        preciseFlag = true
        trickFlag = false
    elseif name == NAMES.RapidFire then
        trickFlag = false
    elseif name == NAMES.ArcaneShot or name == NAMES.KillShot then
        preciseFlag = false
    elseif name == NAMES.MultiShot then
        preciseFlag = false
        if lastTargets >= CFG.TRICKSHOTS_TARGETS then trickFlag = true end
    end
end)

local function trueshotRemains(now)
    local up, src, a = buffState("Trueshot")
    if up == true and a then
        local exp = num(a.expirationTime)
        if exp then return exp == 0 and 999 or math.max(0, exp - now), src end
    end
    local timer = math.max(0, trueshotUntil - now)
    if up == false then return 0, src end
    if up == true then return timer > 0 and timer or 999, src .. " (time from cast)" end
    return timer, "timer after casting Trueshot"
end

---------------------------------------------------------------------------
-- cooldowns straight from the game. nil = the game hides it (then it is NOT suggested)
---------------------------------------------------------------------------
local function chargesOf(id)
    local ch = safe(C_Spell.GetSpellCharges, id)
    if ch then return num(ch.currentCharges), num(ch.maxCharges) end
end
local function remainsNow(id, now)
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
-- commands
---------------------------------------------------------------------------
local dbg = {}
MaxDps.MMTargets = function(n)
    CFG.FORCE_TARGETS = tonumber(n)
    out("target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
end
MaxDps.MMMode = function(m)
    m = type(m) == "string" and m:lower() or nil
    if m ~= "st" and m ~= "cleave" and m ~= "trick" then m = nil end
    CFG.FORCE_MODE = m
    out("priority list: " .. (m and ("forced " .. m) or "auto"))
end
MaxDps.MMDummyMode = function()
    CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
    CFG.COUNT_ONLY_DAMAGED = CFG.REQUIRE_IN_COMBAT
    out("dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF" or "ON (counts enemies that aren't in combat)"))
end
MaxDps.MMDebug = function()
    out(string.format("targets=%s list=%s icon=%s focus=%s hydra=%s trickShotsTalent=%s",
        tostring(dbg.targets), tostring(dbg.mode),
        tostring(dbg.spell and ((str(C_Spell.GetSpellName(dbg.spell)) or "?") .. " #" .. dbg.spell) or dbg.spell),
        tostring(dbg.focus), tostring(dbg.hydra), tostring(dbg.trickTalent)))
    out(string.format("trueshot=%s (%s left, %s)  preciseShots=%s (%s)  trickShots=%s (%s)",
        tostring(dbg.ts), dbg.tsRem and string.format("%.1fs", dbg.tsRem) or "?", tostring(dbg.tsSrc),
        tostring(dbg.precise), tostring(dbg.preciseSrc), tostring(dbg.trick), tostring(dbg.trickSrc)))
    out("aimed shot charges: " .. tostring(dbg.aimedCharges))
    local tracked = viewerTrackedNames()
    out("Cooldown Manager tracked buffs: " .. (#tracked > 0 and table.concat(tracked, ", ") or "none"))
    for _, k in ipairs({ "ExplosiveShot", "Volley", "Trueshot", "MoonlightChakram", "AimedShot", "RapidFire", "KillShot" }) do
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
-- Per-boss rule (from the top 5 Marksmanship logs of the season in each dungeon, 40 runs): on these
-- bosses top players stay single target until 4+ targets. Other bosses and trash: the normal lists.
-- Key = encounter name or boss name (spaces, capitals and punctuation don't matter).
local BOSS_AOE_AT = {
    ["Lithiel Cinderfury"] = 4,
    ["Ikuzz the Light Hunter"] = 4, ["Ikuzz"] = 4,
    ["The Golden Serpent"] = 4, ["Golden Serpent"] = 4,
}
local function bossNorm(n) return n and n:lower():gsub("[^%a]", "") or nil end
local BOSS_AOE_NORM = {}
for k, v in pairs(BOSS_AOE_AT) do BOSS_AOE_NORM[bossNorm(k)] = { at = v, name = k } end
local mmEncName
do
    local w = CreateFrame("Frame")
    w:RegisterEvent("ENCOUNTER_START")
    w:RegisterEvent("ENCOUNTER_END")
    w:SetScript("OnEvent", function(_, event, _, name)
        if event == "ENCOUNTER_START" then mmEncName = str(name) else mmEncName = nil end
    end)
end
local function bossAoeRule()
    local e = mmEncName and BOSS_AOE_NORM[bossNorm(mmEncName)]
    if e then return e.at, e.name end
    for i = 1, 8 do
        local n = str(safe(UnitName, "boss" .. i))
        e = n and BOSS_AOE_NORM[bossNorm(n)]
        if e then return e.at, e.name end
    end
end

function Hunter:Marksmanship()
    MaxDps.customRotationEabled = true   -- always this rotation, never Blizzard's suggestion
    standardGlows(self)

    local now = GetTime()
    local inCombat = InCombatLockdown()

    -- end of the current GCD / cast / channel: a cooldown that is up by then counts as ready
    local shiftEnd = now
    local g = safe(C_Spell.GetSpellCooldown, 61304)
    local gs, gd = g and num(g.startTime), g and num(g.duration)
    if gs and gd and gs > 0 then shiftEnd = math.max(shiftEnd, gs + gd) end
    local castName, _, _, _, castEndMS = UnitCastingInfo("player")
    castName, castEndMS = str(castName), num(castEndMS)
    if not castName then
        local chName, _, _, _, chEndMS = UnitChannelInfo("player")
        castName, castEndMS = str(chName), num(chEndMS)
    end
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
    local function usable(k, strict)   -- strict: also needs the Focus now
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

    -- Aimed Shot charges (the one being cast right now is already spent)
    local aimedCur = chargesOf(ids.AimedShot)
    if aimedCur and castName == NAMES.AimedShot then aimedCur = math.max(0, aimedCur - 1) end

    local function ready(k)
        if not have(k) then return false end
        if castName and castName == NAMES[k] then
            if k == "AimedShot" then
                if not (aimedCur and aimedCur >= 1) then return false end
            elseif k ~= "SteadyShot" then
                return false
            end
        end
        if not usable(k, FOCUS[k]) then return false end
        if COOLDOWNS[k] then
            local r = cd(k)
            if r == nil then return false end      -- hidden by the game: never guess
            return r <= shift + 0.05
        end
        return true
    end

    local targets = countTargets()
    lastTargets = targets
    local focus = num(UnitPower("player", Enum.PowerType.Focus))

    local tsRem, tsSrc = trueshotRemains(now)
    local trueshotUp = tsRem > shift

    local precise, preciseSrc = buffState("PreciseShots")
    if precise == nil then precise, preciseSrc = preciseFlag, "from your casts" end
    -- the Aimed Shot being cast right now will give Precise Shots
    if castName == NAMES.AimedShot then precise, preciseSrc = true, "Aimed Shot being cast" end

    local trick, trickSrc = buffState("TrickShots")
    if trick == nil then trick, trickSrc = trickFlag, "from your casts" end

    local hydra = talented("Hydra")
    local trickTalent = talented("TrickShots")

    -------------------------------------------------------------------
    -- shared top of every list
    -------------------------------------------------------------------
    local function top()
        if ready("ExplosiveShot") then return "ExplosiveShot" end                     -- 1
        if ready("Volley") then return "Volley" end                                   -- 2
        if ready("Trueshot") and not trueshotUp then return "Trueshot" end            -- 3
        if trueshotUp and tsRem <= CFG.CHAKRAM_TS_END + shift
            and ready("MoonlightChakram") then return "MoonlightChakram" end          -- 4
    end
    local function lowAimed()
        if aimedCur then return aimedCur <= CFG.CHAKRAM_AIMED_MAX end
        return not ready("AimedShot")
    end
    local function chakramLow()   -- held during Trueshot for the end of it
        return not trueshotUp and ready("MoonlightChakram") and lowAimed()
    end

    -- Single target (spender = Arcane Shot) and Cleave (spender = Multi-Shot)
    local function standard(spender)
        local s = top(); if s then return s end
        if trueshotUp and not precise and ready("AimedShot") then return "AimedShot" end          -- 5
        if ready("RapidFire") and (trueshotUp or not precise) then return "RapidFire" end         -- 6
        if precise then
            if spender == "ArcaneShot" and ready("KillShot") then return "KillShot" end           -- 7 (ST)
            if ready(spender) then return spender end                                             -- 8 / 7
        end
        if ready("AimedShot") then return "AimedShot" end                                         -- 9 / 8
        if chakramLow() then return "MoonlightChakram" end                                        -- 10 / 9
        return "SteadyShot"                                                                       -- 11 / 10
    end
    -- Trick Shots
    local function trickList()
        local s = top(); if s then return s end
        if precise and ready("MultiShot") then return "MultiShot" end                             -- 5
        if trick and ready("RapidFire") then return "RapidFire" end                               -- 6
        if trick and ready("AimedShot") then return "AimedShot" end                               -- 7
        if CFG.TRICKSHOTS_MULTI and not trick and ready("MultiShot") then return "MultiShot" end  -- apply Trick Shots
        if chakramLow() then return "MoonlightChakram" end                                        -- 8
        return "SteadyShot"                                                                       -- 9
    end

    -- which list
    local mode = CFG.FORCE_MODE
    local bossAt, bossName = bossAoeRule()
    if not mode then
        local t = targets
        if bossAt and t < bossAt then t = 1 end   -- boss rule: single target below its count
        if trickTalent and t >= CFG.TRICKSHOTS_TARGETS then mode = "trick"
        elseif t >= CFG.CLEAVE_TARGETS and (hydra or t >= CFG.TRICKSHOTS_TARGETS) then mode = "cleave"
        else mode = "st" end
    end

    local key
    -- opener, out of combat: Hunter's Mark on the target, then pre-cast Aimed Shot
    local hasTarget = bool(UnitExists("target")) == true and bool(UnitCanAttack("player", "target")) ~= false
    if CFG.PRECAST and not inCombat and hasTarget then
        local mark = safe(C_UnitAuras.GetAuraDataBySpellName, "target", NAMES.HuntersMark, "HARMFUL")
        if mark == nil and ready("HuntersMark") and castName ~= NAMES.AimedShot then key = "HuntersMark"
        elseif ready("AimedShot") and castName ~= NAMES.AimedShot then key = "AimedShot" end
    end
    if not key then
        if mode == "trick" then key = trickList()
        elseif mode == "cleave" then key = standard("MultiShot")
        else key = standard("ArcaneShot") end
    end
    if not have(key) then key = have("SteadyShot") and "SteadyShot" or key end

    local modeText = (mode == "trick" and "AoE - Trick Shots") or (mode == "cleave" and "Cleave - Multi-Shot")
        or "Single target"
    if CFG.FORCE_MODE then modeText = modeText .. " (forced)" end
    if bossAt and not CFG.FORCE_MODE then modeText = modeText .. " (" .. bossName .. ": AoE at " .. bossAt .. "+)" end
    if CFG.ANNOUNCE_SWITCH and inCombat and modeText ~= lastAnnounced then
        out(modeText .. " (targets=" .. targets .. ")")
        if CFG.SCREEN_SWITCH ~= false then pcall(toggleScreenText, modeText) end   -- yellow text on screen too
        lastAnnounced = modeText
    end

    -- Trueshot also glows on your bar while it's ready and not running (the game hides it on cooldown)
    if known(ids.Trueshot) then MaxDps:GlowCooldownMidnight(ids.Trueshot, not trueshotUp) end

    local spell = ids[key]
    local over = FindSpellOverrideByID and num(safe(FindSpellOverrideByID, spell))
    if over and over ~= 0 and over ~= spell and known(over) then spell = over end

    for k in pairs(COOLDOWNS) do cd(k) end
    dbg.cd = {}
    for k, v in pairs(cdRem) do dbg.cd[k] = v or nil end
    dbg.cdHow = cdHow
    dbg.targets, dbg.mode, dbg.spell, dbg.focus, dbg.hydra, dbg.trickTalent =
        targets, mode, spell, focus, hydra, trickTalent
    dbg.ts, dbg.tsRem, dbg.tsSrc = trueshotUp, tsRem, tsSrc
    dbg.precise, dbg.preciseSrc, dbg.trick, dbg.trickSrc = precise, preciseSrc, trick, trickSrc
    dbg.aimedCharges = aimedCur

    MaxDps.customRotationEabled = true   -- show this instead of Blizzard's suggestion
    return spell or 0
end

end)
