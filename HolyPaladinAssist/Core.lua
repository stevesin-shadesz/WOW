local ADDON, ns = ...

local HPA = CreateFrame("Frame", "HolyPaladinAssistFrame", UIParent)
ns.addon = HPA
HPA:SetSize(40, 40)
HPA:SetClampedToScreen(true)
HPA:SetMovable(true)
HPA:Hide()

local DEFAULTS = {
    enabled    = true,
    locked     = true,
    point      = { "CENTER", "CENTER", 0, -180 },
    iconSize   = 40,
    spacing    = 4,
    columns    = 8,
    scale      = 1,
    combatOnly = false, -- only show while in combat
    readyOnly  = false, -- hide icons while they are on cooldown
    glow       = true,  -- glow icons that are ready
    sound      = false, -- play a sound when a cooldown comes back (in combat)
    desaturate = true,  -- grey out icons on cooldown
    cdAlpha    = 0.5,   -- alpha of icons on cooldown
    spells     = {},    -- [key] = true/false overrides
}

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

---------------------------------------------------------------------------
-- API helpers (secret-value safe for 12.x, with fallbacks for older APIs)
---------------------------------------------------------------------------

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function Readable(...)
    for i = 1, select("#", ...) do
        if IsSecret((select(i, ...))) then return false end
    end
    return true
end

local function IsKnown(id)
    if C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook then
        local ok, r = pcall(C_SpellBook.IsSpellKnownOrInSpellBook, id)
        if ok and r then return true end
    end
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if IsSpellKnown and IsSpellKnown(id) then return true end
    return false
end

local function GetOverride(id)
    if C_Spell and C_Spell.GetOverrideSpell then
        local ok, r = pcall(C_Spell.GetOverrideSpell, id)
        if ok and not IsSecret(r) and r and r ~= 0 then return r end
    elseif FindSpellOverrideByID then
        local r = FindSpellOverrideByID(id)
        if r and r ~= 0 then return r end
    end
    return id
end

local function GetIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(id)
    end
    return GetSpellTexture and GetSpellTexture(id)
end

local function GetName(id)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(id)
    end
    return GetSpellInfo and (GetSpellInfo(id))
end
ns.GetName, ns.GetIcon = GetName, GetIcon

local function GetCD(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(id)
        if info then
            return info.startTime, info.duration, info.isEnabled, info.modRate, info.isActive, info.isOnGCD
        end
    elseif GetSpellCooldown then
        local s, d, e, m = GetSpellCooldown(id)
        return s, d, (e == 1 or e == true), m
    end
end

local function GetCharges(id)
    if C_Spell and C_Spell.GetSpellCharges then
        local c = C_Spell.GetSpellCharges(id)
        if c then
            return c.currentCharges, c.maxCharges, c.cooldownStartTime, c.cooldownDuration, c.chargeModRate
        end
    elseif GetSpellCharges then
        return GetSpellCharges(id)
    end
end

local GCD_MAX = 1.6

-- Returns: ready (true/false/nil = unknown), charges, start, duration, modRate, isChargeSpell
local function ComputeState(id)
    local cur, max, cStart, cDur, cMod = GetCharges(id)
    if type(cur) ~= "nil" and type(max) ~= "nil" then
        if Readable(cur, max) then
            if max > 1 then
                return cur > 0, cur, cStart, cDur, cMod, true
            end
        else
            -- charges are secret (in combat); we can still show the number
            return nil, cur, cStart, cDur, cMod, true
        end
    end

    local s, d, enabled, mod, active, onGCD = GetCD(id)
    if Readable(s, d, enabled) and s ~= nil and d ~= nil then
        if enabled == false then
            return false, nil, s, d, mod, false -- e.g. waiting for an effect to end
        end
        local onCD = d > GCD_MAX and (s + d - GetTime()) > 0.05
        return not onCD, nil, s, d, mod, false
    end
    if Readable(active, onGCD) and active ~= nil then
        return not (active and not onGCD), nil, s, d, mod, false
    end
    return nil, nil, s, d, mod, false
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

local buttons = {}   -- all created buttons, keyed by spell key
local active = {}   -- ordered list of buttons for spells currently tracked
HPA.buttons, HPA.active = buttons, active

local function CreateButton(entry)
    local b = CreateFrame("Frame", nil, HPA)
    b.entry = entry
    b:EnableMouse(false)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetColorTexture(0, 0, 0, 1)

    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:SetDrawEdge(false)
    b.cd:SetHideCountdownNumbers(false)

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(b.cd:GetFrameLevel() + 2)

    b.count = overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)

    b.glow = overlay:CreateTexture(nil, "OVERLAY")
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(1, 0.82, 0.25)
    b.glow:SetPoint("CENTER")
    b.glow:Hide()
    local ag = b.glow:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.3)
    a:SetDuration(0.7)
    b.glowAnim = ag

    -- one-shot flash when the cooldown comes back
    b.flash = overlay:CreateTexture(nil, "OVERLAY")
    b.flash:SetAllPoints()
    b.flash:SetColorTexture(1, 0.9, 0.5, 0.7)
    b.flash:SetBlendMode("ADD")
    b.flash:SetAlpha(0)
    local fg = b.flash:CreateAnimationGroup()
    local f1 = fg:CreateAnimation("Alpha")
    f1:SetFromAlpha(0.8)
    f1:SetToAlpha(0)
    f1:SetDuration(0.6)
    b.flashAnim = fg

    b:SetScript("OnEnter", function(self)
        if not self.spellID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetSpellByID(self.spellID)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)

    buttons[entry.key] = b
    return b
end

local function SetGlow(b, on)
    if on then
        if not b.glow:IsShown() then
            b.glow:Show()
            b.glowAnim:Play()
        end
    elseif b.glow:IsShown() then
        b.glowAnim:Stop()
        b.glow:Hide()
    end
end

local function ClearCD(cd)
    if cd.Clear then cd:Clear() else cd:SetCooldown(0, 0) end
end

local function ApplySwipe(b, ready, isCharge, s, d, mod)
    local cd = b.cd
    if ready == true and not isCharge then
        ClearCD(cd)
        return
    end
    if Readable(s, d) and s ~= nil and d ~= nil then
        if d > GCD_MAX or (isCharge and d > 0) then
            cd:SetCooldown(s, d, (mod and Readable(mod)) and mod or 1)
        else
            ClearCD(cd)
        end
        return
    end
    -- Secret values (12.x combat): use duration objects, which widgets accept.
    if cd.SetCooldownFromDurationObject and C_Spell then
        local getter = isCharge and C_Spell.GetSpellChargeDuration or C_Spell.GetSpellCooldownDuration
        if getter then
            local ok, obj = pcall(getter, b.spellID)
            if ok and obj and pcall(cd.SetCooldownFromDurationObject, cd, obj) then
                return
            end
        end
    end
    pcall(cd.SetCooldown, cd, s, d, mod)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

local function IsHoly()
    local _, class = UnitClass("player")
    if class ~= "PALADIN" then return false end
    local idx = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization and C_SpecializationInfo.GetSpecialization())
        or (GetSpecialization and GetSpecialization())
    if not idx then return false end
    local getInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
    local specID = getInfo and getInfo(idx)
    return specID == ns.HOLY_SPEC_ID
end

function HPA:IsSpellEnabled(entry)
    local v = self.db.spells[entry.key]
    if v == nil then return entry.default end
    return v
end

function HPA:Layout()
    local db = self.db
    local size, gap, cols = db.iconSize, db.spacing, math.max(1, db.columns)
    local shown = 0
    for _, b in ipairs(active) do
        if b:IsShown() then
            local col = shown % cols
            local row = math.floor(shown / cols)
            b:SetSize(size, size)
            b.glow:SetSize(size * 1.85, size * 1.85)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self, "TOPLEFT", col * (size + gap), -row * (size + gap))
            shown = shown + 1
        end
    end
    local n = math.max(shown, 1)
    local w = math.min(n, cols)
    local h = math.ceil(n / cols)
    self:SetSize(w * size + (w - 1) * gap, h * size + (h - 1) * gap)
end

-- Rebuild which spells are tracked (talents / spec changes).
function HPA:Rebuild()
    wipe(active)
    for _, b in pairs(buttons) do b:Hide() end

    local known = {}
    for _, entry in ipairs(ns.SPELLS) do
        for _, id in ipairs(entry.ids) do
            if IsKnown(id) then known[entry.key] = id break end
        end
    end
    local hidden = {}
    for _, entry in ipairs(ns.SPELLS) do
        if entry.replaces and known[entry.key] then hidden[entry.replaces] = true end
    end

    for _, entry in ipairs(ns.SPELLS) do
        local id = known[entry.key]
        if self.testMode then id = id or entry.ids[1] end
        if id and not hidden[entry.key] and (self.testMode or self:IsSpellEnabled(entry)) then
            local b = buttons[entry.key] or CreateButton(entry)
            b.baseID = id
            b.spellID = GetOverride(id)
            b.icon:SetTexture(GetIcon(b.spellID) or 134400)
            b.lastReady = nil
            b:Show()
            active[#active + 1] = b
        end
    end
    self:Layout()
    self:Refresh()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function PlayReadySound()
    local kit = SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12867
    PlaySound(kit, "Master")
end

function HPA:UpdateButton(b)
    local db = self.db
    local ready, charges, s, d, mod, isCharge

    if self.testMode then
        local now = GetTime()
        if not b.fakeEnd then b.fakeEnd = now + math.random(0, 12) end
        ready = now >= b.fakeEnd
        s, d = b.fakeEnd - 12, 12
        if ready then ClearCD(b.cd) else b.cd:SetCooldown(s, d) end
        b.count:SetText("")
    else
        local newID = GetOverride(b.baseID)
        if newID ~= b.spellID then
            b.spellID = newID
            b.icon:SetTexture(GetIcon(newID) or 134400)
        end
        ready, charges, s, d, mod, isCharge = ComputeState(b.spellID)
        ApplySwipe(b, ready, isCharge, s, d, mod)
        if isCharge and type(charges) ~= "nil" then
            b.count:SetText(charges)
        else
            b.count:SetText("")
        end
    end

    -- unknown state (secret values): keep last known, otherwise assume ready
    if ready == nil then
        if b.lastReady ~= nil then ready = b.lastReady else ready = true end
    end

    if b.lastReady == false and ready == true and not self.testMode then
        b.flashAnim:Play()
        if db.sound and InCombatLockdown() then PlayReadySound() end
    end
    b.lastReady = ready

    b.icon:SetDesaturated(db.desaturate and not ready)
    b:SetAlpha(ready and 1 or db.cdAlpha)
    SetGlow(b, db.glow and ready)

    local wantShown = ready or not db.readyOnly
    if wantShown ~= b:IsShown() then
        b:SetShown(wantShown)
        return true -- layout changed
    end
end

function HPA:ShouldShow()
    local db = self.db
    if not db.enabled then return false end
    if self.testMode or not db.locked then return true end
    if not IsHoly() then return false end
    if db.combatOnly and not InCombatLockdown() then return false end
    return #active > 0
end

function HPA:Refresh()
    local show = self:ShouldShow()
    self:SetShown(show)
    if not show then return end
    local relayout = false
    for _, b in ipairs(active) do
        if self:UpdateButton(b) then relayout = true end
    end
    if relayout then self:Layout() end
end

---------------------------------------------------------------------------
-- Position / lock / test
---------------------------------------------------------------------------

function HPA:ApplyPosition()
    local p = self.db.point
    self:ClearAllPoints()
    self:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    self:SetScale(self.db.scale)
end

HPA.bg = HPA:CreateTexture(nil, "BACKGROUND")
HPA.bg:SetPoint("TOPLEFT", -4, 4)
HPA.bg:SetPoint("BOTTOMRIGHT", 4, -4)
HPA.bg:SetColorTexture(1, 0.8, 0.2, 0.25)
HPA.bg:Hide()
HPA.label = HPA:CreateFontString(nil, "OVERLAY", "GameFontNormal")
HPA.label:SetPoint("BOTTOM", HPA, "TOP", 0, 6)
HPA.label:SetText("HolyPaladinAssist - drag to move, /hpa lock")
HPA.label:Hide()

HPA:SetScript("OnMouseDown", function(self, btn)
    if btn == "LeftButton" and not self.db.locked and not InCombatLockdown() then
        self:StartMoving()
    end
end)
HPA:SetScript("OnMouseUp", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    self.db.point = { point, relPoint, x, y }
end)

function HPA:SetLocked(locked)
    self.db.locked = locked
    self:EnableMouse(not locked)
    self.bg:SetShown(not locked)
    self.label:SetShown(not locked)
    for _, b in pairs(buttons) do b:EnableMouse(false) end
    self:Refresh()
end

function HPA:SetTestMode(on)
    self.testMode = on
    for _, b in pairs(buttons) do b.fakeEnd = nil end
    if self.testTimer then self.testTimer:Cancel() self.testTimer = nil end
    if on then
        self.testTimer = C_Timer.NewTimer(30, function() self:SetTestMode(false) end)
    end
    self:Rebuild()
end

function HPA:Print(msg)
    print("|cffF58CBAHolyPaladinAssist|r: " .. msg)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local REBUILD_EVENTS = {
    PLAYER_ENTERING_WORLD = true,
    PLAYER_SPECIALIZATION_CHANGED = true,
    PLAYER_TALENT_UPDATE = true,
    TRAIT_CONFIG_UPDATED = true,
    SPELLS_CHANGED = true,
}

local pendingRebuild = false
local function QueueRebuild()
    if pendingRebuild then return end
    pendingRebuild = true
    C_Timer.After(0.2, function()
        pendingRebuild = false
        HPA:Rebuild()
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HolyPaladinAssistDB = HolyPaladinAssistDB or {}
        CopyDefaults(DEFAULTS, HolyPaladinAssistDB)
        HPA.db = HolyPaladinAssistDB
        HPA:ApplyPosition()
        HPA:SetLocked(HPA.db.locked)

        for e in pairs(REBUILD_EVENTS) do events:RegisterEvent(e) end
        events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        events:RegisterEvent("SPELL_UPDATE_CHARGES")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")

        -- Cooldowns finishing don't always fire an event, so poll lightly while shown.
        C_Timer.NewTicker(0.2, function()
            if HPA:IsShown() or HPA.db.combatOnly then HPA:Refresh() end
        end)
        if ns.InitConfig then ns.InitConfig() end
        return
    end
    if not HPA.db then return end
    if REBUILD_EVENTS[event] then
        QueueRebuild()
    else
        HPA:Refresh()
    end
end)
