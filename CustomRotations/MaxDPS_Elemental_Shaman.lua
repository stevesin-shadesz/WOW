--[[ MaxDPS custom rotation - Elemental Shaman (Midnight). Paste the WHOLE file into
     /maxdps -> Custom Rotations (Class Shaman, Spec Elemental, Enabled), then /reload.
     Buff checks in combat need Blizzard's Cooldown Manager with these in Tracked Buffs/Bars:
     Lava Surge, Purging Flames, Flowing Elements, Overcharge, Stormkeeper, Call of the Ancestors. ]]
(function()
    -- MaxDPS loads every enabled custom rotation on every character: only set up on Shamans
    if select(2, UnitClass("player")) ~= "SHAMAN" then return function() return 0 end end
    ---------------------------------------------------------------------------
    -- CONFIG
    ---------------------------------------------------------------------------
    local CFG = {
        SK_MAX_HOLD          = 10,   -- never hold Stormkeeper longer than this (sec)
        SK_LEAD_GCDS         = 2,    -- cast SK this many GCDs before Ascendance is ready
        VB_FS_REFRESH        = 6,    -- ST: Voltaic Blaze when Flame Shock <= this (sec)
        FS_DURATION          = 18,   -- Flame Shock duration (self-tracked timer)
        CL_MAELSTROM_PER_TGT = 4,    -- est. Maelstrom per Chain Lightning target (3T overcap check)
        FORCE_TARGETS        = nil,  -- set a number to force the target count (or use /run MaxDps.EleTargets(n))
        FORCE_CLEARS_AFTER_COMBAT = true, -- a count set with EleTargets() resets to auto when combat ends
        ANNOUNCE_SWITCH      = true, -- print a chat line when the rotation switches ST / 2 / 3 / 4+
        COUNT_SMOOTH         = 2,    -- use the highest target count seen in the last N seconds (stops flicker)
        COUNT_ONLY_DAMAGED   = true, -- ignore full-health enemies (idle packs) except your target, when health is readable
        RANGE_SPELL          = "Lightning Bolt", -- enemies must be in range of this spell to count
        CHAT_WINDOW          = "DPS", -- name of the chat tab for MaxDPS/EleRot messages ("" = normal chat)
        REQUIRE_IN_COMBAT    = true, -- skip enemies the game says are NOT in combat (except your target).
                                     -- Training dummies never report combat: use /run MaxDps.EleDummyMode()
        ANCESTOR_DURATION    = 6,    -- backup Ancestor timer after Ancestral Swiftness (sec), used if the buff isn't visible
        AS_EXTRA_DELAY       = 0,    -- extra seconds added to Ancestral Swiftness's cooldown if it still shows early
        AS_CONSUME_WINDOW    = 20,   -- if Ancestral Swiftness buff is not used within this many sec, keep the press-time cooldown
        -- Cooldowns (sec) used ONLY until the real value has been learned. The real
        -- duration is read automatically whenever you leave combat with the spell
        -- still on cooldown, and saved for future sessions.
        -- Force a cooldown length (sec), overriding everything learned, e.g. AncestralSwiftness = 60
        CD_OVERRIDE = {
            AncestralSwiftness = nil,
        },
        LOG_CASTS = false,
        ONLY_AVAILABLE = true,       -- only show spells you can cast right now (no fallback filler, no look-ahead)
        PRESS_WINDOW = 3,            -- seconds: a cast with a hidden spell ID is matched to the button pressed this recently
        CD_LOOKAHEAD = false,        -- false: cooldowns only show once actually ready (no showing them during
                                     -- your current cast / GCD). true: show them as soon as they'll be ready by then           -- print each tracked cast and its cooldown (toggle: /run MaxDps.EleLogCasts())
        CD_FALLBACK = {
            Stormkeeper        = 60,
            AncestralSwiftness = 30,
            Ascendance         = 180,
            VoltaicBlaze       = 30,
            ElementalBlast     = 0,
            LavaBurst          = 8,
        },
    }

    local SPELLS = {
        Stormkeeper        = "Stormkeeper",
        AncestralSwiftness = "Ancestral Swiftness",
        Ascendance         = "Ascendance",
        VoltaicBlaze       = "Voltaic Blaze",
        ElementalBlast     = "Elemental Blast",
        LavaBurst          = "Lava Burst",
        LightningBolt      = "Lightning Bolt",
        ChainLightning     = "Chain Lightning",
        Earthquake         = "Earthquake",
        FlameShock         = "Flame Shock",
    }
    local AURAS = {
        LavaSurge       = "Lava Surge",
        PurgingFlames   = "Purging Flames",
        FlowingElements = "Flowing Elements",
        Overcharge      = "Overcharge",
        Stormkeeper     = "Stormkeeper",
        Ancestors       = "Call of the Ancestors",
    }
    local FALLBACK_ID = {
        Stormkeeper = 191634, AncestralSwiftness = 443454, Ascendance = 114050,
        VoltaicBlaze = 470053, ElementalBlast = 117014, LavaBurst = 51505,
        LightningBolt = 188196, ChainLightning = 188443, Earthquake = 61882,
        FlameShock = 188389,
    }
    -- spells whose cooldown we track ourselves
    local CD_KEYS = { "Stormkeeper", "AncestralSwiftness", "Ascendance", "VoltaicBlaze",
                      "ElementalBlast", "LavaBurst" }

    ---------------------------------------------------------------------------
    -- Secret-safe primitives: never test/compare/do math on a secret value
    ---------------------------------------------------------------------------
    local function isSecret(v)
        return issecretvalue ~= nil and issecretvalue(v) or false
    end
    local function num(v)
        if type(v) == "number" and not isSecret(v) then return v end
        return nil
    end
    local function str(v)
        if type(v) == "string" and not isSecret(v) then return v end
        return nil
    end
    local function bool(v) -- true/false, or nil if secret/unknown
        if type(v) == "boolean" and not isSecret(v) then return v end
        return nil
    end

    ---------------------------------------------------------------------------
    -- Chat output: send to the chat tab named CFG.CHAT_WINDOW if it exists
    ---------------------------------------------------------------------------
    local function chatFrame()
        if CFG.CHAT_WINDOW and CFG.CHAT_WINDOW ~= "" then
            for i = 1, (NUM_CHAT_WINDOWS or 10) do
                local name = GetChatWindowInfo(i)
                if name and name:lower() == CFG.CHAT_WINDOW:lower() then
                    return _G["ChatFrame" .. i]
                end
            end
        end
        return DEFAULT_CHAT_FRAME
    end
    local function out(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        local f = chatFrame()
        if f and f.AddMessage then f:AddMessage(table.concat(parts, " ")) end
    end
    -- route MaxDPS's own chat messages too (skipped if the DPSChat addon already does it)
    if not MaxDps.DPSChatInstalled then
        MaxDps.DefaultPrint = function(_, ...)
            out("|cff33ff99MaxDps|r:", ...)
        end
        MaxDps.Print = function(self, message, level)
            level = level or "info"
            local mode = self.db and self.db.global and self.db.global.disabledInfo
            if mode == "none" then return end
            if mode == "error" and level ~= "error" then return end
            if mode == "info" and level ~= "info" then return end
            if mode == "errorinfo" and level ~= "error" and level ~= "info" then return end
            self:DefaultPrint(message)
        end
    end

    local function spellID(key)
        local info = C_Spell.GetSpellInfo(SPELLS[key])
        return (info and num(info.spellID)) or FALLBACK_ID[key]
    end

    local function targetKey()
        local hidden = C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret
                       and bool(C_Secrets.ShouldUnitIdentityBeSecret("target"))
        if hidden == false or (hidden == nil and not (C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret)) then
            local g = str(UnitGUID("target"))
            if g then return g end
        end
        return "target"
    end

    ---------------------------------------------------------------------------
    -- Self-tracked cooldowns
    --   Out of combat: copy the real values from the game.
    --   In combat (values hidden): advance them from your own casts.
    ---------------------------------------------------------------------------
    local cd = {}   -- key -> { max, dur, charges, rechargeAt, readyAt }
    -- learned cooldown durations, saved in MaxDPS's saved variables
    local learned = {}
    if MaxDps.db and MaxDps.db.global then
        MaxDps.db.global.eleShamanCD = MaxDps.db.global.eleShamanCD or {}
        learned = MaxDps.db.global.eleShamanCD
        -- running cooldowns are saved too, so a /reload doesn't forget them
        MaxDps.db.global.eleShamanState = MaxDps.db.global.eleShamanState or {}
        cd = MaxDps.db.global.eleShamanState
        local t = GetTime()
        for k, st in pairs(cd) do
            -- drop stale entries (e.g. from a previous computer restart, when GetTime() reset)
            if (st.readyAt and st.readyAt > t + 600) or (st.rechargeAt and st.rechargeAt > t + 600) then
                cd[k] = nil
            end
        end
    end
    local function learn(key, d)
        if d and d > 1.5 then learned[key] = d end
    end
    local fs = {}   -- targetKey -> Flame Shock expiry
    local ancestorUntil = 0
    local asPendingAt, asPendingSid   -- Ancestral Swiftness pressed, buff not spent yet
    local plateUnits = {}  -- nameplate unit tokens seen via events
    local dbg = {}  -- last decision info for EleDebug
    local unitLog = {}  -- per-enemy details from the last count, for EleDebug

    local function advance(st, now)
        if st.max then
            while st.rechargeAt and now >= st.rechargeAt do
                st.charges = math.min(st.max, (st.charges or 0) + 1)
                if st.charges < st.max then
                    st.rechargeAt = st.rechargeAt + (st.dur or 8)
                else
                    st.rechargeAt = nil
                end
            end
        end
    end

    local function snapshot(key, now)
        local id = spellID(key)
        if not id then return end
        local st = cd[key] or {}
        local ch = C_Spell.GetSpellCharges(id)
        local mx = ch and num(ch.maxCharges)
        if mx and mx > 1 then
            local cur = num(ch.currentCharges)
            local s, d = num(ch.cooldownStartTime), num(ch.cooldownDuration)
            if cur then
                st.max, st.charges = mx, cur
                if d and d > 1.5 then st.dur = d; learn(key, d) end
                st.rechargeAt = (cur < mx and s and d and s > 0) and (s + d) or nil
            end
        else
            st.max = nil
            local c = C_Spell.GetSpellCooldown(id)
            local s, d = c and num(c.startTime), c and num(c.duration)
            if s and d then
                if s > 0 and d > 1.5 then
                    st.readyAt = s + d
                    st.dur = d
                    learn(key, d)
                elseif not (st.readyAt and st.readyAt > now + 1) then
                    -- only accept "ready" if we aren't tracking a cooldown you started;
                    -- readings around combat start can wrongly say "ready"
                    st.readyAt = 0
                end
            end
        end
        cd[key] = st
    end

    local function baseCD(sid)
        local ms = GetSpellBaseCooldown and num((GetSpellBaseCooldown(sid)))
        return (ms and ms > 1500) and ms / 1000 or 0
    end

    local function cdDuration(key, sid, st)
        if CFG.CD_OVERRIDE[key] then return CFG.CD_OVERRIDE[key] end
        if st.dur and st.dur > 1.5 then return st.dur end
        if learned[key] then return learned[key] end
        local b = baseCD(sid)
        if b > 0 then return b end
        return CFG.CD_FALLBACK[key] or 0
    end

    local function onCast(key, sid, now)
        local st = cd[key] or {}
        advance(st, now)
        if st.max then
            if (st.charges or st.max) > 0 then st.charges = (st.charges or st.max) - 1 end
            if not st.rechargeAt then st.rechargeAt = now + cdDuration(key, sid, st) end
        else
            local d = cdDuration(key, sid, st)
            st.readyAt = d > 0 and (now + d) or 0
        end
        cd[key] = st
    end

    local function trackedRemains(key, now)
        local st = cd[key]
        if not st then return 0 end          -- never seen: assume ready
        advance(st, now)
        if st.max then
            if (st.charges or st.max) > 0 then return 0 end
            return st.rechargeAt and math.max(0, st.rechargeAt - now) or 0
        end
        return math.max(0, (st.readyAt or 0) - now)
    end

    local cdKeySet = {}
    for _, k in ipairs(CD_KEYS) do cdKeySet[k] = true end
    local nameToKey = {}
    for k, n in pairs(SPELLS) do nameToKey[n] = k end


    ---------------------------------------------------------------------------
    -- Remember which spell button you pressed, for casts whose spell ID is hidden
    ---------------------------------------------------------------------------
    local lastPress
    local hiddenCasts = 0
    local function notePress(sid)
        sid = num(sid)
        if sid then lastPress = { sid = sid, t = GetTime() } end
    end
    if hooksecurefunc and not MaxDps.__ROTPRESSHOOK then
        MaxDps.__ROTPRESSHOOK = true
        -- one shared hook; each rotation registers its own listener below
        MaxDps.__RotPressListeners = MaxDps.__RotPressListeners or {}
        local function fire(sid) for _, f in pairs(MaxDps.__RotPressListeners) do f(sid) end end
        hooksecurefunc("UseAction", function(slot)
            local kind, aid = GetActionInfo(slot)
            kind = str(kind)
            if kind == "spell" then
                fire(aid)
            elseif kind == "macro" and GetMacroSpell then
                fire(GetMacroSpell(aid))
            end
        end)
        if CastSpellByName then
            hooksecurefunc("CastSpellByName", function(n)
                local info = C_Spell.GetSpellInfo(n)
                fire(info and info.spellID)
            end)
        end
        if CastSpellByID then hooksecurefunc("CastSpellByID", function(i) fire(i) end) end
    end
    MaxDps.__RotPressListeners = MaxDps.__RotPressListeners or {}
    MaxDps.__RotPressListeners["ele"] = notePress

    local tracker = CreateFrame("Frame")
    tracker:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    tracker:RegisterEvent("PLAYER_REGEN_DISABLED")
    tracker:RegisterEvent("PLAYER_REGEN_ENABLED")
    tracker:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    tracker:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    -- Ancestral Swiftness's cooldown starts when its buff is used by your next spell,
    -- so restart its timer from that cast instead of from the button press.
    --   Only a real rotation spell counts: side effects (the Ancestor summon, procs) also show
    --   up as "casts" and must not restart the timer early.
    local function spendAS(key, now, name)
        if not asPendingAt or not key or key == "AncestralSwiftness" then return end
        if now - asPendingAt < 0.15 then return end   -- same-moment side effect of the press
        local pressed, psid = asPendingAt, asPendingSid
        asPendingAt, asPendingSid = nil, nil
        if now - pressed > CFG.AS_CONSUME_WINDOW then return end
        local st = cd.AncestralSwiftness
        if st and not st.max then
            local d = cdDuration("AncestralSwiftness", psid, st)
            if d > 0 then st.readyAt = now + d + CFG.AS_EXTRA_DELAY end
            if CFG.LOG_CASTS then
                out(string.format("|cff33ff99EleRot|r Ancestral Swiftness buff used by %s %.1fs after pressing it - ready again in %.1fs",
                    tostring(name or key), now - pressed, d + CFG.AS_EXTRA_DELAY))
            end
        end
    end
    tracker:SetScript("OnEvent", function(_, event, arg1, _, sid)
        local now = GetTime()
        if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
            local unit = str(arg1)
            if unit then
                plateUnits[unit] = (event == "NAME_PLATE_UNIT_ADDED") or nil
            end
            return
        end
        if event == "PLAYER_REGEN_ENABLED" and CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_TARGETS then
            CFG.FORCE_TARGETS = nil
            out("|cff33ff99EleRot|r combat ended - target count back to auto")
        end
        if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
            return
        end
        local rawHidden = isSecret(sid)
        sid = num(sid)
        if not sid then
            -- Spell ID hidden (common inside dungeons/raids): use the button you just pressed
            if rawHidden then hiddenCasts = hiddenCasts + 1 end
            if lastPress and now - lastPress.t <= CFG.PRESS_WINDOW then
                sid = lastPress.sid
                lastPress = nil
            end
            if CFG.LOG_CASTS then
                out(string.format("%s saw cast with hidden spell ID -> matched to: %s", "|cff33ff99EleRot|r",
                    sid and (str(C_Spell.GetSpellName(sid)) or tostring(sid)) or "nothing (no recent button press)"))
            end
            if not sid then return end
        end
        local name = str(C_Spell.GetSpellName(sid))
        local key = name and nameToKey[name]
        spendAS(key, now, name)
        if not key then
            if CFG.LOG_CASTS and name then
                out(string.format("|cff33ff99EleRot|r saw cast (not tracked): %s (spell %d)", name, sid))
            end
            return
        end
        if key == "AncestralSwiftness" then
            ancestorUntil = now + CFG.ANCESTOR_DURATION
            asPendingAt, asPendingSid = now, sid
        end
        if key == "FlameShock" or key == "VoltaicBlaze" then
            local t = targetKey()
            local left = math.max(0, (fs[t] or 0) - now)
            fs[t] = now + CFG.FS_DURATION + math.min(left, CFG.FS_DURATION * 0.3)
        end
        for _, k in ipairs(CD_KEYS) do
            if k == key then
                onCast(key, sid, now)
                if CFG.LOG_CASTS then
                    local st = cd[key]
                    local rem = st.max and (st.rechargeAt and st.rechargeAt - now or 0)
                                or math.max(0, (st.readyAt or 0) - now)
                    out(string.format("|cff33ff99EleRot|r saw cast: %s (spell %d) - on cooldown for %.1fs%s",
                        name, sid, rem, st.max and string.format(", charges %s/%s", tostring(st.charges), tostring(st.max)) or ""))
                end
                break
            end
        end
        if CFG.LOG_CASTS and not cdKeySet[key] and key ~= "LightningBolt" and key ~= "ChainLightning" then
            out(string.format("|cff33ff99EleRot|r saw cast: %s (spell %d)", name, sid))
        end
    end)

    -- /run MaxDps.EleLogCasts()  toggles the cast log
    MaxDps.EleLogCasts = function()
        CFG.LOG_CASTS = not CFG.LOG_CASTS
        out("|cff33ff99EleRot|r cast log " .. (CFG.LOG_CASTS and "ON" or "OFF"))
    end

    -- /run MaxDps.EleResetCD()  forgets learned cooldown lengths and running timers (do it out of combat)
    MaxDps.EleResetCD = function()
        for k in pairs(learned) do learned[k] = nil end
        for k in pairs(cd) do cd[k] = nil end
        asPendingAt, asPendingSid = nil, nil
        local now = GetTime()
        for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
        out("|cff33ff99EleRot|r cooldown data reset - lengths will be re-learned from the game")
    end

    -- /run MaxDps.EleDebug()  -> prints what the rotation thinks about each cooldown
    MaxDps.EleDebug = function()
        local now = GetTime()
        out(string.format("|cff33ff99EleRot|r targets=%s (%s), branch=%s, ancestorsUp=%s, purgingFlames=%s, lavaSurge=%s, stormkeeper=%s, maelstrom=%s",
            tostring(dbg.targets), tostring(dbg.targetSrc), tostring(dbg.branch), tostring(dbg.ancestors),
            tostring(dbg.purging), tostring(dbg.surge), tostring(dbg.sk), tostring(dbg.maelstrom)))
        out("|cff33ff99EleRot|r casts with hidden spell ID so far: " .. hiddenCasts)
        out("|cff33ff99EleRot|r forced=" .. tostring(CFG.FORCE_TARGETS) .. ", enemies seen:")
        for _, line in ipairs(unitLog) do out("  " .. line) end
        for _, k in ipairs(CD_KEYS) do
            local st = cd[k] or {}
            advance(st, now)
            local rem
            if st.max then
                rem = ((st.charges or st.max) > 0) and 0 or (st.rechargeAt and st.rechargeAt - now or 0)
            else
                rem = math.max(0, (st.readyAt or 0) - now)
            end
            out(string.format("|cff33ff99EleRot|r %s: remains %.1fs (source: %s), duration %s (learned %s), charges %s/%s",
                k, rem, tostring(dbg.cdSrc and dbg.cdSrc[k]), tostring(st.dur), tostring(learned[k]),
                tostring(st.charges), tostring(st.max)))
        end
    end

    ---------------------------------------------------------------------------
    -- Buffs: real API when readable, else Blizzard Cooldown Manager icons
    ---------------------------------------------------------------------------
    local function viewerBuffActive(name)
        local cv = C_CooldownViewer
        if not (cv and cv.GetCooldownViewerCooldownInfo) then return nil end
        local sawFalse = false
        for _, vname in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
            local viewer = _G[vname]
            local pool = viewer and viewer.itemFramePool
            if pool and pool.EnumerateActive then
                for item in pool:EnumerateActive() do
                    local cid = item.GetCooldownID and num(item:GetCooldownID())
                    local info = cid and cv.GetCooldownViewerCooldownInfo(cid)
                    local sid = info and (num(info.overrideSpellID) or num(info.spellID))
                    if sid and str(C_Spell.GetSpellName(sid)) == name then
                        local active = bool(item.isActive)
                        if active == true then return true end
                        if active == false then sawFalse = true end
                    end
                end
            end
        end
        if sawFalse then return false end
        return nil
    end

    local function buffUp(key)
        local name = AURAS[key]
        local a = C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
        if not isSecret(a) then
            if a ~= nil then return true end
            if not InCombatLockdown() then return false end
        end
        return viewerBuffActive(name) == true
    end

    local countHistory = {}  -- { {t=time, n=count}, ... }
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

    local function countTargets()
        if CFG.FORCE_TARGETS then return CFG.FORCE_TARGETS, "forced" end
        wipe(unitLog)
        local smart = num(MaxDps.SmartAoe and MaxDps:SmartAoe())
        -- Count enemy nameplates. In Midnight most unit info about enemies is hidden
        -- in combat, so a plate counts unless the game clearly says it's friendly/dead/out of range.
        local n, total, hidden, grp, noTgt, inCmb, dmg, hpHidden = 0, 0, 0, 0, 0, 0, 0, 0
        local units = {}
        for u in pairs(plateUnits) do units[u] = true end
        local plates = (C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()) or {}
        for _, plate in ipairs(plates) do
            local u = str(plate.namePlateUnitToken)
            if u then units[u] = true end
        end
        -- also probe the numbered unit slots directly; these must say "exists" plainly
        local probeSecret = 0
        for i = 1, 40 do
            local u = "nameplate" .. i
            local e = UnitExists(u)
            if isSecret(e) then probeSecret = probeSecret + 1 elseif e then units[u] = true end
        end
        local bosses = 0
        for i = 1, 8 do
            local e = bool(UnitExists("boss" .. i))
            if e then bosses = bosses + 1 end
        end
        for u in pairs(units) do
            if bool(UnitExists(u)) ~= false then
                total = total + 1
                local attackable = bool(UnitCanAttack("player", u))
                local dead = bool(UnitIsDead(u))
                local inRange = C_Spell.IsSpellInRange and bool(C_Spell.IsSpellInRange(CFG.RANGE_SPELL, u))
                if attackable == nil then hidden = hidden + 1 end
                local fighting = bool(UnitAffectingCombat(u))
                -- Engaged with your group? Threat info is empty in Midnight, so check
                -- who the enemy is targeting instead.
                local isTarget = bool(UnitIsUnit(u, "target")) == true
                local threat = UnitThreatSituation("player", u)
                local onMyTable = (not isSecret(threat)) and threat ~= nil
                local tu = u .. "target"
                local targetsGroup -- true / false / nil (unknown)
                local hasTarget = bool(UnitExists(tu))
                if hasTarget == false then
                    noTgt = noTgt + 1
                    targetsGroup = nil   -- Midnight often hides enemy targets: treat as unknown
                elseif hasTarget == true then
                    -- anyone friendly to you: you, pet, group, NPC companions (delves/followers)
                    local me     = bool(UnitIsUnit(tu, "player"))
                    local friend = bool(UnitIsFriend("player", tu))
                    local enemy  = bool(UnitCanAttack("player", tu))
                    if me or friend or enemy == false then
                        targetsGroup = true
                    elseif friend == nil and enemy == nil then
                        targetsGroup = nil
                    else
                        targetsGroup = false
                    end
                end
                if targetsGroup then grp = grp + 1 end
                if fighting == true then inCmb = inCmb + 1 end
                -- Midnight reports enemy combat/target state unreliably, so every
                -- visible, alive, attackable nameplate in range counts. Turn OFF
                -- "Always Show Nameplates" so only enemies you're fighting have one.
                local engaged = true
                if CFG.REQUIRE_IN_COMBAT and fighting == false and not isTarget then
                    engaged = false
                end
                local hp, hpMax = num(UnitHealth(u)), num(UnitHealthMax(u))
                if hp and hp <= 0 then dead = true end
                if CFG.COUNT_ONLY_DAMAGED and not isTarget then
                    if hp and hpMax and hpMax > 0 then
                        if hp >= hpMax then engaged = false else dmg = dmg + 1 end
                    else
                        hpHidden = hpHidden + 1   -- health hidden: can't filter, count it
                    end
                end
                local counted = attackable ~= false and dead ~= true and inRange ~= false and engaged
                if counted then n = n + 1 end
                unitLog[#unitLog + 1] = string.format("%s %s: counted=%s inCombat=%s hp=%s/%s dead=%s inRange=%s attackable=%s target=%s",
                    u, str(UnitName(u)) or "?", tostring(counted), tostring(fighting), tostring(hp), tostring(hpMax),
                    tostring(dead), tostring(inRange), tostring(attackable), tostring(isTarget))
            end
        end
        local raw = math.max(smart or 1, n, bosses, 1)
        return smoothCount(raw, GetTime()),
            string.format("raw=%d ", raw) .. string.format("MaxDPS=%s counted=%d plates=%d damaged=%d hpHidden=%d inCombat=%d hiddenInfo=%d bosses=%d",
                tostring(smart), n, total, dmg, hpHidden, inCmb, hidden, bosses)
    end

    -- /run MaxDps.EleDummyMode()  toggles counting enemies that aren't flagged in combat (for dummies)
    MaxDps.EleDummyMode = function()
        CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
        out("|cff33ff99EleRot|r dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF (only in-combat enemies count)"
            or "ON (every enemy in range counts)"))
    end

    -- /run MaxDps.EleTargets(4)  forces 4 targets;  /run MaxDps.EleTargets()  goes back to auto
    MaxDps.EleTargets = function(n)
        CFG.FORCE_TARGETS = tonumber(n)
        out("|cff33ff99EleRot|r target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
    end

    local function fsRemains(now)
        local a = C_UnitAuras.GetAuraDataBySpellName("target", SPELLS.FlameShock, "HARMFUL|PLAYER")
        if not isSecret(a) then
            if a ~= nil then
                local exp = num(a.expirationTime)
                if exp then return exp == 0 and 999 or math.max(0, exp - now) end
            elseif not InCombatLockdown() then
                return 0
            end
        end
        return math.max(0, (fs[targetKey()] or 0) - now)
    end

    ---------------------------------------------------------------------------
    -- The rotation function MaxDPS calls
    ---------------------------------------------------------------------------
    return function()
        local now = GetTime()
        local inCombat = InCombatLockdown()

        -- keep self-tracked cooldowns synced while values are readable
        if not inCombat then
            for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
        end

        -- GCD / cast time (0 if unreadable)
        local timeShift = 0
        local g = C_Spell.GetSpellCooldown(61304)
        local gs, gd = g and num(g.startTime), g and num(g.duration)
        if gs and gd and gs > 0 then timeShift = math.max(0, gs + gd - now) end
        local castName, _, _, _, castEndMS = UnitCastingInfo("player")
        castName = str(castName)
        castEndMS = num(castEndMS)
        if castEndMS then timeShift = math.max(timeShift, castEndMS / 1000 - now) end

        local gcd = num(MaxDps.FrameData and MaxDps.FrameData.gcd) or 1.5

        local function known(key)
            local id = spellID(key)
            return id and IsPlayerSpell(id) and id or nil
        end

        local function usable(key)
            local id = spellID(key)
            if not id then return false end
            if MaxDps.CheckSpellUsable then
                return MaxDps:CheckSpellUsable(id, SPELLS[key]) and true or false
            end
            return IsPlayerSpell(id) and bool(C_Spell.IsSpellUsable(id)) ~= false or false
        end

        -- Cooldowns are read from the game every update (like the official module).
        -- If the game hides a value, the rotation's own timer is used instead.
        dbg.cdSrc = dbg.cdSrc or {}
        local cdCache = {}
        local function gameRemains(sid)
            local ch = C_Spell.GetSpellCharges(sid)
            if ch then
                if isSecret(ch.currentCharges) or isSecret(ch.maxCharges)
                   or isSecret(ch.cooldownStartTime) or isSecret(ch.cooldownDuration) then return nil end
                local cur, mx = num(ch.currentCharges), num(ch.maxCharges)
                if cur and mx and mx > 1 then
                    if cur >= 1 then return 0 end
                    local s0, d0 = num(ch.cooldownStartTime), num(ch.cooldownDuration)
                    if not (s0 and d0) then return nil end
                    return (s0 > 0) and math.max(0, s0 + d0 - now) or 0
                end
            end
            local c = C_Spell.GetSpellCooldown(sid)
            if not c or isSecret(c.startTime) or isSecret(c.duration) or isSecret(c.isEnabled) then return nil end
            -- isEnabled false = cooldown waiting to start (e.g. until a "next spell" buff is used)
            if c.isEnabled == false then return nil end
            local s0, d0 = num(c.startTime), num(c.duration)
            if not (s0 and d0) then return nil end
            if s0 <= 0 or d0 <= 1.5 then return 0 end   -- not on cooldown (or only the GCD)
            return math.max(0, s0 + d0 - now)
        end
        local function cdRemains(key)
            if not cdKeySet[key] then return trackedRemains(key, now) end
            if cdCache[key] then return cdCache[key] end
            local r, src
            local sid = spellID(key)
            local gr = sid and gameRemains(sid)
            if key == "AncestralSwiftness" and asPendingAt then gr = nil end  -- buff not used yet
            if gr then
                r, src = gr, "game"
                local st = cd[key] or {}
                if not st.max then st.readyAt = (r > 0) and (now + r) or 0 end
                cd[key] = st
                -- like MaxDPS: ready if it comes up before the current GCD/cast ends
                if r <= timeShift then r = 0 end
            else
                r, src = trackedRemains(key, now), "tracked (game hides it)"
            end
            cdCache[key] = r
            dbg.cdSrc[key] = src
            return r
        end

        local lavaSurge = buffUp("LavaSurge")

        local function ready(key)
            -- a cooldown you're casting right now isn't "ready" again; fillers (LB/CL) are
            if castName == SPELLS[key] and cdKeySet[key] and key ~= "LavaBurst" then return false end
            if not usable(key) then return false end
            if key == "LavaBurst" and lavaSurge then return true end
            if not CFG.CD_LOOKAHEAD and (key ~= "LavaBurst" or CFG.ONLY_AVAILABLE) then
                return cdRemains(key) <= 0
            end
            return cdRemains(key) <= timeShift + 0.1
        end

        local function ascRemains()
            if not known("Ascendance") then return nil end
            return cdRemains("Ascendance")
        end

        -- Context
        local targets, targetSrc = countTargets()
        local moving = (num(GetUnitSpeed("player")) or 0) > 0
        local maelstrom    = num(UnitPower("player", Enum.PowerType.Maelstrom))
        local maelstromMax = num(UnitPowerMax("player", Enum.PowerType.Maelstrom))
        local fsRem = fsRemains(now)
        local fsUp = fsRem > timeShift
        local ancestorsUp = buffUp("Ancestors") or now < ancestorUntil
        local function id(key) return spellID(key) end

        -- Stormkeeper aligned with Ascendance
        local function stormkeeperNow()
            if not ready("Stormkeeper") then return false end
            if buffUp("Stormkeeper") then return false end
            local asc = ascRemains()
            if asc == nil then return true end                  -- not talented: no hold
            if asc <= timeShift then return true end            -- Asc ready: SK first, Asc next
            if asc > CFG.SK_MAX_HOLD then return true end       -- too far away: don't hold
            return asc <= CFG.SK_LEAD_GCDS * gcd + timeShift    -- release 1-2 GCDs before Asc
        end

        local function opener()
            if stormkeeperNow()            then return id("Stormkeeper") end
            if ready("AncestralSwiftness") then return id("AncestralSwiftness") end
        end

        -------------------------------------------------------------------
        -- Single target
        -------------------------------------------------------------------
        local function singleTarget()
            local s = opener(); if s then return s end
            if ready("VoltaicBlaze") and fsRem <= CFG.VB_FS_REFRESH + timeShift then
                return id("VoltaicBlaze")
            end
            if ready("ElementalBlast") and buffUp("FlowingElements") and buffUp("Overcharge") then
                return id("ElementalBlast")
            end
            if ready("ElementalBlast") then return id("ElementalBlast") end
            if fsUp and ready("LavaBurst") and (not moving or lavaSurge) then
                return id("LavaBurst")
            end
            if moving and ready("VoltaicBlaze") then return id("VoltaicBlaze") end
            if ready("LightningBolt") and (not moving or buffUp("Stormkeeper")) then
                return id("LightningBolt")
            end
            if ready("VoltaicBlaze") then return id("VoltaicBlaze") end
            return id("LightningBolt")
        end

        -------------------------------------------------------------------
        -- 4+ targets
        -------------------------------------------------------------------
        local function aoe4()
            local s = opener(); if s then return s end
            if ready("VoltaicBlaze") then return id("VoltaicBlaze") end
            if not ancestorsUp and targets <= 5 and ready("ElementalBlast") then
                return id("ElementalBlast")
            end
            if (ancestorsUp or targets > 5) and ready("Earthquake") then
                return id("Earthquake")
            end
            if buffUp("PurgingFlames") and ready("LavaBurst") and (lavaSurge or not moving) then
                return id("LavaBurst")
            end
            if not moving and ready("ChainLightning") then return id("ChainLightning") end
            if moving and lavaSurge and ready("LavaBurst") then return id("LavaBurst") end
            return id("ChainLightning")
        end

        -------------------------------------------------------------------
        -- Exactly 3 targets
        -------------------------------------------------------------------
        local function aoe3()
            local s = opener(); if s then return s end
            if ready("VoltaicBlaze") then return id("VoltaicBlaze") end
            if buffUp("PurgingFlames") and ready("LavaBurst") and (lavaSurge or not moving) then
                return id("LavaBurst")
            end
            if buffUp("Stormkeeper") and ready("ChainLightning") then
                local noOvercap = not (maelstrom and maelstromMax)
                    or (maelstrom + targets * CFG.CL_MAELSTROM_PER_TGT <= maelstromMax)
                if noOvercap then return id("ChainLightning") end
            end
            if ancestorsUp and ready("Earthquake") then return id("Earthquake") end
            if not ancestorsUp and ready("ElementalBlast") then return id("ElementalBlast") end
            if moving and lavaSurge and ready("LavaBurst") then return id("LavaBurst") end
            return id("ChainLightning")
        end

        -------------------------------------------------------------------
        -- Exactly 2 targets
        -------------------------------------------------------------------
        local function aoe2()
            local s = opener(); if s then return s end
            if ready("VoltaicBlaze") then return id("VoltaicBlaze") end
            -- Lightning Rod: swap targets between spenders (manual)
            if ready("ElementalBlast") then return id("ElementalBlast") end
            if fsUp and ready("LavaBurst") and (not moving or lavaSurge) then
                return id("LavaBurst")
            end
            return id("ChainLightning")
        end

        local result, branch
        if targets >= 4 then
            result, branch = aoe4(), "4+"
        elseif targets == 3 then
            result, branch = aoe3(), "3"
        elseif targets == 2 then
            result, branch = aoe2(), "2"
        else
            result, branch = singleTarget(), "ST"
        end
        if CFG.ANNOUNCE_SWITCH and branch ~= dbg.branch and inCombat then
            out(string.format("|cff33ff99EleRot|r %s (targets=%d%s)",
                branch == "ST" and "Single target" or ("AoE " .. branch), targets,
                CFG.FORCE_TARGETS and ", forced" or ""))
        end
        dbg.targets, dbg.targetSrc, dbg.branch = targets, targetSrc, branch
        dbg.ancestors, dbg.surge, dbg.maelstrom = ancestorsUp, lavaSurge, maelstrom
        dbg.purging, dbg.sk = buffUp("PurgingFlames"), buffUp("Stormkeeper")
        result = result or id("LightningBolt")
        if CFG.ONLY_AVAILABLE and result and result ~= 0 then
            -- never show a cooldown that is still running, or a spell the game says you
            -- can't cast yet (not enough energy/Maelstrom). If the game hides that answer
            -- in combat, the spell is shown, so the icon doesn't vanish.
            for _, k in ipairs(CD_KEYS) do
                if spellID(k) == result then
                    if cdRemains(k) > 0 then result = 0 end
                    break
                end
            end
            if result ~= 0 then
                for k in pairs(SPELLS) do
                    if spellID(k) == result then
                        if not usable(k) then result = 0 end
                        break
                    end
                end
            end
        end
        return result or 0
    end
end)()
