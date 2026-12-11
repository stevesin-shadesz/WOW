--[[ MaxDPS custom rotation - Subtlety Rogue (Midnight). Paste the WHOLE file into
     /maxdps -> Custom Rotations (Class Rogue, Spec Subtlety, Enabled), then /reload.
     Buff checks in combat need Blizzard's Cooldown Manager with these in Tracked Buffs/Bars:
     Shadow Dance, Shadow Blades, Ancient Arts, Silent Storm.
     Commands:  /run MaxDps.SubDebug()      /run MaxDps.SubTargets(n)   /run MaxDps.SubDummyMode()
     (MaxDps.EleTargets / EleDebug / EleDummyMode also work here, so your Shaman macros work too) ]]
(function()
    -- MaxDPS loads every enabled custom rotation on every character: only set up on Rogues
    if select(2, UnitClass("player")) ~= "ROGUE" then return function() return 0 end end
    ---------------------------------------------------------------------------
    -- CONFIG
    ---------------------------------------------------------------------------
    local CFG = {
        AOE_TARGETS          = 3,    -- use the multi-target rules at this many targets or more
        FINISH_CP            = 6,    -- finishers / Shadow Dance / Secret Technique at this many combo points
        POOL_SECONDS         = 2.5,  -- stop casting finishers this long before a planned Shadow Dance
        BLADES_DANCE_BLOCK   = 10,   -- don't Dance while Shadow Blades is 0-10 sec from ready (save for Blades)
        DANCE_CDR_PER_CP     = 0,    -- Deepening Shadows: Shadow Dance CD reduction per combo point spent.
                                     -- Off by default: combo points are hidden in combat, so the estimate
                                     -- made Shadow Dance show early. Set e.g. 0.5 if Dance now shows late.
        BLADES_BONUS_CP      = 1,    -- extra combo points per builder during Shadow Blades (combo point estimate only)
        CD_LOOKAHEAD         = false, -- false: cooldowns only show once actually ready (not during the GCD before)
        PRESS_WINDOW = 3,
        ONLY_AVAILABLE = true,       -- only show spells you can cast right now (no fallback filler, no look-ahead)
        LOG_CASTS = false,           -- print each cast the rotation sees (toggle: /run MaxDps.SubLogCasts())            -- seconds: a cast with a hidden spell ID is matched to the button pressed this recently
        FORCE_TARGETS        = nil,  -- set a number to force the target count (or /run MaxDps.SubTargets(n))
        FORCE_CLEARS_AFTER_COMBAT = true, -- a forced target count resets to auto when combat ends
        ANNOUNCE_SWITCH      = true, -- print a chat line when the rotation switches ST / AoE
        COUNT_SMOOTH         = 2,    -- use the highest target count seen in the last N seconds (stops flicker)
        COUNT_ONLY_DAMAGED   = true, -- ignore full-health enemies (idle packs) except your target, when health is readable
        RANGE_SPELL          = "Blind", -- enemies must be in range of this spell to count (Blind = 15 yd)
        CHAT_WINDOW          = "DPS", -- name of the chat tab for messages ("" = normal chat)
        REQUIRE_IN_COMBAT    = true, -- skip enemies the game says are NOT in combat (except your target).
                                     -- Training dummies never report combat: use /run MaxDps.SubDummyMode()
        -- Cooldowns (sec) used ONLY until the real value has been learned (read when you
        -- enter/leave combat with the spell on cooldown, then saved).
        -- Cooldown lengths (sec) that always win over learned/fallback values, e.g. Vanish = 90
        CD_OVERRIDE = {},
        -- Cooldowns that only start once your NEXT spell goes off (like a "next spell" buff),
        -- e.g. { Vanish = true }. Use this if a cooldown is suggested about one GCD early.
        CD_START_ON_NEXT_CAST = {},
        NEXT_CAST_WINDOW = 20,       -- if no spell follows within this many sec, keep the press-time cooldown
        CD_FALLBACK = {
            GoremawsBite    = 45,
            ShadowDance     = 60,
            ShadowBlades    = 90,
            SecretTechnique = 60,
            Vanish          = 120,
        },
        -- Combo points gained per cast, used only when the game hides your combo points
        CP_GAIN = {
            Backstab = 1, Gloomblade = 1, Shadowstrike = 2, GoremawsBite = 3,
            ShurikenStorm = "targets",  -- 1 per enemy hit
        },
    }

    local SPELLS = {
        GoremawsBite    = "Goremaw's Bite",
        ShadowDance     = "Shadow Dance",
        ShadowBlades    = "Shadow Blades",
        SecretTechnique = "Secret Technique",
        CoupDeGrace     = "Coup de Grace",
        Eviscerate      = "Eviscerate",
        BlackPowder     = "Black Powder",
        ShurikenStorm   = "Shuriken Storm",
        Shadowstrike    = "Shadowstrike",
        Backstab        = "Backstab",
        Gloomblade      = "Gloomblade",
        Vanish          = "Vanish",
        Rupture         = "Rupture",
    }
    local AURAS = {
        ShadowDance  = "Shadow Dance",
        ShadowBlades = "Shadow Blades",
        AncientArts  = "Ancient Arts",
        SilentStorm  = "Silent Storm",
        Stealth      = "Stealth",
        Vanish       = "Vanish",
        Subterfuge   = "Subterfuge",
    }
    local FALLBACK_ID = {
        ShadowDance = 185313, ShadowBlades = 121471, SecretTechnique = 280719,
        Eviscerate = 196819, BlackPowder = 319175, ShurikenStorm = 197835,
        Shadowstrike = 185438, Backstab = 53, Gloomblade = 200758, Vanish = 1856,
        Rupture = 1943,
    }
    local CD_KEYS = { "GoremawsBite", "ShadowDance", "ShadowBlades", "SecretTechnique", "Vanish" }
    local cdKeySet = {}
    for _, k in ipairs(CD_KEYS) do cdKeySet[k] = true end
    local FINISHERS = { SecretTechnique = true, CoupDeGrace = true, Eviscerate = true,
                        BlackPowder = true, Rupture = true }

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
    local function bool(v)
        if type(v) == "boolean" and not isSecret(v) then return v end
        return nil
    end

    ---------------------------------------------------------------------------
    -- Chat output to the tab named CFG.CHAT_WINDOW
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
    local TAG = "|cff33ff99SubRot|r"

    local function spellID(key)
        local info = C_Spell.GetSpellInfo(SPELLS[key])
        return (info and num(info.spellID)) or FALLBACK_ID[key]
    end

    ---------------------------------------------------------------------------
    -- Self-tracked cooldowns (same system as the Elemental rotation)
    ---------------------------------------------------------------------------
    local cd = {}
    local learned = {}
    if MaxDps.db and MaxDps.db.global then
        MaxDps.db.global.subRogueCD = MaxDps.db.global.subRogueCD or {}
        learned = MaxDps.db.global.subRogueCD
        MaxDps.db.global.subRogueState = MaxDps.db.global.subRogueState or {}
        cd = MaxDps.db.global.subRogueState
        local t = GetTime()
        for k, st in pairs(cd) do
            if (st.readyAt and st.readyAt > t + 600) or (st.rechargeAt and st.rechargeAt > t + 600) then
                cd[k] = nil
            end
        end
    end
    local function learn(key, d)
        if d and d > 1.5 then learned[key] = d end
    end
    local plateUnits = {}
    local dbg = {}
    local unitLog = {}

    local function advance(st, now)
        if st.max then
            while st.rechargeAt and now >= st.rechargeAt do
                st.charges = math.min(st.max, (st.charges or 0) + 1)
                if st.charges < st.max then
                    st.rechargeAt = st.rechargeAt + (st.dur or 60)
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

    local function reduceCD(key, secs, now)
        local st = cd[key]
        if not st or secs <= 0 then return end
        advance(st, now)
        if st.max then
            if st.rechargeAt then st.rechargeAt = st.rechargeAt - secs; advance(st, now) end
        elseif st.readyAt and st.readyAt > now then
            st.readyAt = math.max(now, st.readyAt - secs)
        end
    end

    local function trackedRemains(key, now)
        local st = cd[key]
        if not st then return 0 end
        advance(st, now)
        if st.max then
            if (st.charges or st.max) > 0 then return 0 end
            return st.rechargeAt and math.max(0, st.rechargeAt - now) or 0
        end
        return math.max(0, (st.readyAt or 0) - now)
    end

    ---------------------------------------------------------------------------
    -- Combo points: real value when readable, else an estimate from your casts
    ---------------------------------------------------------------------------
    local cpEst = 0
    local lastTargets = 1
    local function cpMax()
        return num(UnitPowerMax("player", Enum.PowerType.ComboPoints)) or 7
    end
    local function realCP()
        return num(UnitPower("player", Enum.PowerType.ComboPoints))
    end

    local nameToKey = {}
    for k, n in pairs(SPELLS) do nameToKey[n] = k end

    local function buffUpByName(name)  -- forward-declared use in the event handler
        local a = C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
        if not isSecret(a) then
            if a ~= nil then return true end
            if not InCombatLockdown() then return false end
        end
        return nil
    end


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
    MaxDps.__RotPressListeners["sub"] = notePress

    local tracker = CreateFrame("Frame")
    tracker:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    tracker:RegisterEvent("PLAYER_REGEN_DISABLED")
    tracker:RegisterEvent("PLAYER_REGEN_ENABLED")
    tracker:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    tracker:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    -- Cooldowns listed in CFG.CD_START_ON_NEXT_CAST restart their timer when the next spell goes off
    local pendingNext = {}   -- key -> { t = press time, sid = spell id }
    local function spendPending(key, now)
        for k, p in pairs(pendingNext) do
            if k ~= key then
                pendingNext[k] = nil
                local st = cd[k]
                if st and not st.max and now - p.t <= CFG.NEXT_CAST_WINDOW then
                    local d = cdDuration(k, p.sid, st)
                    if d > 0 then st.readyAt = now + d end
                    if CFG.LOG_CASTS then
                        out(string.format("%s %s - cooldown restarted from this cast: %.1fs", TAG, k, d))
                    end
                end
            end
        end
    end
    tracker:SetScript("OnEvent", function(_, event, arg1, _, sid)
        local now = GetTime()
        if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
            local unit = str(arg1)
            if unit then plateUnits[unit] = (event == "NAME_PLATE_UNIT_ADDED") or nil end
            return
        end
        if event == "PLAYER_REGEN_ENABLED" and CFG.FORCE_CLEARS_AFTER_COMBAT and CFG.FORCE_TARGETS then
            CFG.FORCE_TARGETS = nil
            out(TAG .. " combat ended - target count back to auto")
        end
        if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
            cpEst = realCP() or cpEst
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
                out(string.format("%s saw cast with hidden spell ID -> matched to: %s", TAG,
                    sid and (str(C_Spell.GetSpellName(sid)) or tostring(sid)) or "nothing (no recent button press)"))
            end
            if not sid then spendPending(nil, now) return end
        end
        local name = str(C_Spell.GetSpellName(sid))
        local key = name and nameToKey[name]
        spendPending(key, now)
        if CFG.LOG_CASTS and name then
            out(string.format("%s saw cast: %s (spell %d)%s", TAG, name, sid, key and "" or " - not tracked"))
        end
        if not key then return end

        -- combo point estimate
        if FINISHERS[key] then
            -- cpEst mirrors the last real value seen (points are already spent by now)
            local spent = cpEst
            if CFG.DANCE_CDR_PER_CP > 0 then
                reduceCD("ShadowDance", spent * CFG.DANCE_CDR_PER_CP, now)
            end
            cpEst = 0
        elseif CFG.CP_GAIN[key] then
            local g = CFG.CP_GAIN[key]
            if g == "targets" then g = math.min(lastTargets, 5) end
            if buffUpByName(AURAS.ShadowBlades) == true then g = g + CFG.BLADES_BONUS_CP end
            cpEst = math.min(cpMax(), cpEst + g)
        end

        for _, k in ipairs(CD_KEYS) do
            if k == key then
                onCast(key, sid, now)
                if CFG.LOG_CASTS then
                    local st = cd[key]
                    local rem = st.max and (st.rechargeAt and st.rechargeAt - now or 0)
                                or math.max(0, (st.readyAt or 0) - now)
                    out(string.format("%s %s on cooldown for %.1fs%s", TAG, key, rem,
                        st.max and string.format(", charges %s/%s", tostring(st.charges), tostring(st.max)) or ""))
                end
                if CFG.CD_START_ON_NEXT_CAST[key] then pendingNext[key] = { t = now, sid = sid } end
                break
            end
        end
    end)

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
        local r = buffUpByName(name)
        if r ~= nil then return r end
        return viewerBuffActive(name) == true
    end

    ---------------------------------------------------------------------------
    -- Target counting (same logic as the Elemental rotation)
    ---------------------------------------------------------------------------
    local countHistory = {}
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
        local n, total, inCmb, dmg, hpHidden = 0, 0, 0, 0, 0
        local units = {}
        for u in pairs(plateUnits) do units[u] = true end
        local plates = (C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()) or {}
        for _, plate in ipairs(plates) do
            local u = str(plate.namePlateUnitToken)
            if u then units[u] = true end
        end
        for i = 1, 40 do
            local u = "nameplate" .. i
            local e = UnitExists(u)
            if not isSecret(e) and e then units[u] = true end
        end
        local bosses = 0
        for i = 1, 8 do
            if bool(UnitExists("boss" .. i)) then bosses = bosses + 1 end
        end
        for u in pairs(units) do
            if bool(UnitExists(u)) ~= false then
                total = total + 1
                local attackable = bool(UnitCanAttack("player", u))
                local dead = bool(UnitIsDead(u))
                local inRange = C_Spell.IsSpellInRange and bool(C_Spell.IsSpellInRange(CFG.RANGE_SPELL, u))
                local fighting = bool(UnitAffectingCombat(u))
                local isTarget = bool(UnitIsUnit(u, "target")) == true
                if fighting == true then inCmb = inCmb + 1 end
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
                        hpHidden = hpHidden + 1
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
            string.format("raw=%d MaxDPS=%s counted=%d plates=%d damaged=%d hpHidden=%d inCombat=%d bosses=%d",
                raw, tostring(smart), n, total, dmg, hpHidden, inCmb, bosses)
    end

    ---------------------------------------------------------------------------
    -- Commands (Ele* names are aliases so the same macros work on both characters)
    ---------------------------------------------------------------------------
    MaxDps.SubDummyMode = function()
        CFG.REQUIRE_IN_COMBAT = not CFG.REQUIRE_IN_COMBAT
        out(TAG .. " dummy mode " .. (CFG.REQUIRE_IN_COMBAT and "OFF (only in-combat enemies count)"
            or "ON (every enemy in range counts)"))
    end
    MaxDps.SubTargets = function(n)
        CFG.FORCE_TARGETS = tonumber(n)
        out(TAG .. " target count: " .. (CFG.FORCE_TARGETS and ("forced " .. CFG.FORCE_TARGETS) or "auto"))
    end
    MaxDps.SubDebug = function()
        local now = GetTime()
        out(string.format("%s targets=%s (%s), branch=%s, cp=%s (%s), dance=%s, blades=%s, ancientArts=%s, stealth=%s, pooling=%s",
            TAG, tostring(dbg.targets), tostring(dbg.targetSrc), tostring(dbg.branch), tostring(dbg.cp),
            tostring(dbg.cpSrc), tostring(dbg.dance), tostring(dbg.blades), tostring(dbg.aa),
            tostring(dbg.stealth), tostring(dbg.pooling)))
        out(TAG .. " casts with hidden spell ID so far: " .. hiddenCasts)
        out(TAG .. " forced=" .. tostring(CFG.FORCE_TARGETS) .. ", enemies seen:")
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
            out(string.format("%s %s: remains %.1fs (source: %s), duration %s (learned %s), charges %s/%s",
                TAG, k, rem, tostring(dbg.cdSrc and dbg.cdSrc[k]), tostring(st.dur), tostring(learned[k]),
                tostring(st.charges), tostring(st.max)))
        end
    end
    -- /run MaxDps.SubResetCD()  forgets learned cooldown lengths and running timers (do it out of combat)
    MaxDps.SubResetCD = function()
        for k in pairs(learned) do learned[k] = nil end
        for k in pairs(cd) do cd[k] = nil end
        for k in pairs(pendingNext) do pendingNext[k] = nil end
        local now = GetTime()
        for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
        out(TAG .. " cooldown data reset - lengths will be re-learned from the game")
    end
    MaxDps.EleResetCD = MaxDps.SubResetCD
    MaxDps.SubLogCasts = function()
        CFG.LOG_CASTS = not CFG.LOG_CASTS
        out(TAG .. " cast log " .. (CFG.LOG_CASTS and "ON" or "OFF"))
    end
    MaxDps.EleLogCasts  = MaxDps.SubLogCasts
    MaxDps.EleDummyMode = MaxDps.SubDummyMode
    MaxDps.EleTargets   = MaxDps.SubTargets
    MaxDps.EleDebug     = MaxDps.SubDebug

    ---------------------------------------------------------------------------
    -- The rotation function MaxDPS calls
    ---------------------------------------------------------------------------
    return function()
        local now = GetTime()
        local inCombat = InCombatLockdown()

        if not inCombat then
            for _, k in ipairs(CD_KEYS) do snapshot(k, now) end
        end

        local timeShift = 0
        local g = C_Spell.GetSpellCooldown(61304)
        local gs, gd = g and num(g.startTime), g and num(g.duration)
        if gs and gd and gs > 0 then timeShift = math.max(0, gs + gd - now) end

        local function id(key) return spellID(key) end

        local function usable(key)
            local sid = spellID(key)
            if not sid then return false end
            if MaxDps.CheckSpellUsable then
                return MaxDps:CheckSpellUsable(sid, SPELLS[key]) and true or false
            end
            return IsPlayerSpell(sid) and bool(C_Spell.IsSpellUsable(sid)) ~= false or false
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
            -- isEnabled false = cooldown waiting to start (e.g. until stealth breaks)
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
            if gr then
                r, src = gr, "game"
                -- keep the backup timer in step with the real value
                local st = cd[key] or {}
                if not st.max then st.readyAt = (r > 0) and (now + r) or 0 end
                cd[key] = st
                -- like MaxDPS: ready if it comes up before the current GCD ends
                if r <= timeShift then r = 0 end
            else
                r, src = trackedRemains(key, now), "tracked (game hides it)"
            end
            cdCache[key] = r
            dbg.cdSrc[key] = src
            return r
        end

        local function ready(key)
            if not usable(key) then return false end
            if not CFG.CD_LOOKAHEAD then return cdRemains(key) <= 0 end
            return cdRemains(key) <= timeShift + 0.1
        end

        local function known(key)
            local sid = spellID(key)
            return sid and IsPlayerSpell(sid)
        end

        -- State
        local targets, targetSrc = countTargets()
        lastTargets = targets
        local real = realCP()
        local cp = real or cpEst
        if real then cpEst = real end
        local inDance  = buffUp("ShadowDance")
        local bladesUp = buffUp("ShadowBlades")
        local stealthed = bool(IsStealthed and IsStealthed())
        if stealthed == nil then
            stealthed = buffUp("Stealth") or buffUp("Vanish") or buffUp("Subterfuge")
        end
        local stealthNoDance = stealthed and not inDance
        local enough = cp >= CFG.FINISH_CP

        -- Shadow Dance planning
        local bladesCD = known("ShadowBlades") and cdRemains("ShadowBlades") or 999
        local bladesBlock = bladesCD > 0 and bladesCD < CFG.BLADES_DANCE_BLOCK and not bladesUp
        local stCD = known("SecretTechnique") and cdRemains("SecretTechnique") or 999
        local danceCD = cdRemains("ShadowDance")
        local danceWanted = not inDance and not bladesBlock and (stCD <= CFG.POOL_SECONDS or bladesUp)
        -- stop spending a few seconds before a planned Dance so Shadow Techniques stacks up
        local pooling = danceWanted and danceCD <= CFG.POOL_SECONDS

        local function danceNow()
            return not inDance and not bladesBlock and enough and ready("ShadowDance")
                and (stCD <= (CFG.CD_LOOKAHEAD and timeShift or 0) + 0.1 or bladesUp)
        end

        local aoe = targets >= CFG.AOE_TARGETS

        local function common()
            if ready("GoremawsBite") then return id("GoremawsBite") end
            if danceNow() then return id("ShadowDance") end
            if inDance and ready("ShadowBlades") then return id("ShadowBlades") end
            if inDance and enough and ready("SecretTechnique") then return id("SecretTechnique") end
        end

        local function singleTarget()
            local s = common(); if s then return s end
            -- after a manual Vanish or Stealth: follow up with Shadowstrike
            if stealthNoDance and ready("Shadowstrike") then return id("Shadowstrike") end
            if enough and not pooling then
                if ready("CoupDeGrace") then return id("CoupDeGrace") end
                if ready("Eviscerate") then return id("Eviscerate") end
            end
            if ready("Shadowstrike") then return id("Shadowstrike") end
            if known("Gloomblade") and ready("Gloomblade") then return id("Gloomblade") end
            if ready("Backstab") then return id("Backstab") end
            return id(known("Gloomblade") and "Gloomblade" or "Backstab")
        end

        local function multiTarget()
            local s = common(); if s then return s end
            -- after a manual Vanish or Stealth: Shuriken Storm with Silent Storm
            if (stealthNoDance or buffUp("SilentStorm")) and ready("ShurikenStorm") then
                return id("ShurikenStorm")
            end
            if enough and not pooling then
                if ready("CoupDeGrace") then return id("CoupDeGrace") end
                if ready("BlackPowder") then return id("BlackPowder") end
            end
            if ready("ShurikenStorm") then return id("ShurikenStorm") end
            return id("ShurikenStorm")
        end

        local result, branch
        if aoe then
            result, branch = multiTarget(), "AoE"
        else
            result, branch = singleTarget(), "ST"
        end

        if CFG.ANNOUNCE_SWITCH and branch ~= dbg.branch and inCombat then
            out(string.format("%s %s (targets=%d%s)", TAG,
                branch == "ST" and "Single target" or "AoE", targets, CFG.FORCE_TARGETS and ", forced" or ""))
        end
        dbg.targets, dbg.targetSrc, dbg.branch = targets, targetSrc, branch
        dbg.cp, dbg.cpSrc = cp, real and "real" or "estimate"
        dbg.dance, dbg.blades, dbg.stealth, dbg.pooling = inDance, bladesUp, stealthed, pooling
        dbg.aa = buffUp("AncientArts")
        result = result or id("Backstab")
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
