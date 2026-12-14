local ADDON, ns = ...

-- Full-screen holder: every spell icon is its own frame placed anywhere on it.
local HPA = CreateFrame("Frame", "HolyPaladinAssistFrame", UIParent)
ns.addon = HPA
HPA:SetAllPoints(UIParent)
HPA:SetFrameStrata("MEDIUM")
HPA:Hide()

-- Options every spell can override. The General value is used when a spell has none.
ns.SPELL_OPTIONS = { "size", "glow", "sound", "readyOnly", "combatOnly", "desaturate", "cdAlpha" }

local DEFAULTS = {
    enabled       = true,
    locked        = true,
    scale         = 1,
    -- General values (each spell can override them)
    size          = 40,
    glow          = true,  -- glow icons that are ready
    sound         = false, -- play a sound when a cooldown comes back (in combat)
    readyOnly     = false, -- hide the icon while it is on cooldown
    combatOnly    = false, -- only show while in combat
    desaturate    = true,  -- grey out icons on cooldown
    cdAlpha       = 0.5,   -- alpha of icons on cooldown
    spells        = {},    -- [key] = true/false: track this spell or not
    custom        = {},    -- [spellID] = true for spells added by the user
    spellSettings = {},    -- [key] = { x, y, size, glow, ... } per-spell values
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

-- Turn "12345" or a spell name into a spell ID.
function ns.ResolveSpell(text)
    text = strtrim(text or "")
    if text == "" then return nil end
    local id = tonumber(text)
    if not id and C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(text)
        id = info and info.spellID
    elseif not id and GetSpellInfo then
        id = select(7, GetSpellInfo(text))
    end
    if id and GetName(id) then return id end
end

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
-- Settings
---------------------------------------------------------------------------

-- Per-spell settings table (created on first use).
function HPA:SpellSettings(key)
    local s = self.db.spellSettings[key]
    if not s then
        s = {}
        self.db.spellSettings[key] = s
    end
    return s
end

-- The value of an option for one spell: its own value, else the General one.
function HPA:Opt(key, name)
    local s = self.db.spellSettings[key]
    if s and s[name] ~= nil then return s[name] end
    return self.db[name]
end

function HPA:SetSpellOpt(key, name, value)
    self:SpellSettings(key)[name] = value
    self:ApplyButton(self.buttons[key])
    self:Refresh()
end

-- Changing a General option applies it to every spell.
function HPA:SetGlobalOpt(name, value)
    self.db[name] = value
    for _, s in pairs(self.db.spellSettings) do s[name] = nil end
    self:ApplyAll()
    self:Refresh()
end

-- Forget a spell's own values so it follows the General settings again (position is kept).
function HPA:ClearSpellOpts(key)
    local s = self.db.spellSettings[key]
    if not s then return end
    for _, name in ipairs(ns.SPELL_OPTIONS) do s[name] = nil end
    self:ApplyButton(self.buttons[key])
    self:Refresh()
end

function HPA:IsSpellEnabled(entry)
    local v = self.db.spells[entry.key]
    if v == nil then return entry.default end
    return v
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

local buttons = {}   -- all created buttons, keyed by spell key
local active = {}    -- buttons for spells currently tracked
HPA.buttons, HPA.active = buttons, active

local function SavePosition(b)
    local bx, by = b:GetCenter()
    local hx, hy = HPA:GetCenter()
    local s = HPA:SpellSettings(b.entry.key)
    s.x = math.floor(bx - hx + 0.5)
    s.y = math.floor(by - hy + 0.5)
    HPA:ApplyButton(b)
    if ns.RefreshConfig then ns.RefreshConfig() end
end

local function CreateButton(entry)
    local b = CreateFrame("Frame", nil, HPA)
    b.entry = entry
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForDrag("LeftButton")

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetColorTexture(0, 0, 0, 1)

    -- shown while unlocked
    b.unlockBg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
    b.unlockBg:SetPoint("TOPLEFT", -3, 3)
    b.unlockBg:SetPoint("BOTTOMRIGHT", 3, -3)
    b.unlockBg:SetColorTexture(0.2, 1, 0.2, 0.45)
    b.unlockBg:Hide()

    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:SetDrawEdge(false)
    b.cd:SetHideCountdownNumbers(false)

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(b.cd:GetFrameLevel() + 2)

    b.count = overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)

    b.label = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("BOTTOM", b, "TOP", 0, 4)
    b.label:Hide()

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
        GameTooltip:AddLine("Drag to move. Right-click for this spell's settings.", 0.4, 1, 0.4, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnDragStart", function(self)
        if HPA.db.locked or InCombatLockdown() then return end
        local s = HPA.db.spellSettings[self.entry.key]
        if s and s.lockPos then
            HPA:Print((GetName(self.spellID) or "This icon") .. "'s position is locked. Right-click it to unlock.")
            return
        end
        GameTooltip:Hide()
        self:StartMoving()
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    b:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" and ns.OpenSpellSettings then ns.OpenSpellSettings(self.entry) end
    end)

    b:EnableMouse(not HPA.db.locked)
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
-- Placement
---------------------------------------------------------------------------

local function IsHoly()
    local _, class = UnitClass("player")
    if class ~= "PALADIN" then return false end
    local spec = C_SpecializationInfo
    local idx = (spec and spec.GetSpecialization and spec.GetSpecialization())
        or (GetSpecialization and GetSpecialization())
    if not idx then return false end
    local getInfo = (spec and spec.GetSpecializationInfo) or GetSpecializationInfo
    local specID = getInfo and getInfo(idx)
    return specID == ns.HOLY_SPEC_ID
end

-- Size and position one icon. Icons never moved start out in a row below the centre.
function HPA:ApplyButton(b)
    if not b then return end
    local key = b.entry.key
    local size = self:Opt(key, "size")
    b:SetSize(size, size)
    b.glow:SetSize(size * 1.85, size * 1.85)

    local s = self.db.spellSettings[key]
    local x, y
    if s and s.x and s.y then
        x, y = s.x, s.y
    else
        local step = self.db.size + 6
        x = ((b.index or 1) - (#active + 1) / 2) * step
        y = -180
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER", self, "CENTER", x, y)
end

function HPA:ApplyAll()
    self:SetScale(self.db.scale)
    for _, b in ipairs(active) do self:ApplyButton(b) end
end

-- Put icons back in the default row (one spell, or all when key is nil).
function HPA:ResetPositions(key)
    for k, s in pairs(self.db.spellSettings) do
        if key == nil or k == key then s.x, s.y = nil, nil end
    end
    self:ApplyAll()
    if ns.RefreshConfig then ns.RefreshConfig() end
end

-- All entries: built-in spells plus the user's custom spells.
local customEntries = {}
function HPA:GetEntries()
    local list = {}
    for _, e in ipairs(ns.SPELLS) do list[#list + 1] = e end
    local ids = {}
    for id in pairs(self.db.custom) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local key = "custom" .. id
        customEntries[key] = customEntries[key]
            or { key = key, ids = { id }, group = "custom", default = true, custom = true }
        list[#list + 1] = customEntries[key]
    end
    return list
end

function HPA:AddCustomSpell(id)
    self.db.custom[id] = true
    self.db.spells["custom" .. id] = true
    self:Rebuild()
end

function HPA:RemoveCustomSpell(id)
    local key = "custom" .. id
    self.db.custom[id] = nil
    self.db.spells[key] = nil
    self.db.spellSettings[key] = nil
    if buttons[key] then buttons[key]:Hide() end
    self:Rebuild()
end

-- Rebuild which spells are tracked (talents / spec changes / options).
function HPA:Rebuild()
    wipe(active)
    for _, b in pairs(buttons) do b:Hide() end

    local entries = self:GetEntries()
    local known = {}
    for _, entry in ipairs(entries) do
        if entry.custom then
            known[entry.key] = entry.ids[1] -- the user asked for it: always show
        else
            for _, id in ipairs(entry.ids) do
                if IsKnown(id) then known[entry.key] = id break end
            end
        end
    end
    local hidden = {}
    for _, entry in ipairs(entries) do
        if entry.replaces and known[entry.key] then hidden[entry.replaces] = true end
    end

    for _, entry in ipairs(entries) do
        local id = known[entry.key]
        if self.testMode then id = id or entry.ids[1] end
        if id and not hidden[entry.key] and (self.testMode or self:IsSpellEnabled(entry)) then
            local b = buttons[entry.key] or CreateButton(entry)
            b.baseID = id
            b.spellID = GetOverride(id)
            b.icon:SetTexture(GetIcon(b.spellID) or 134400)
            b.label:SetText(GetName(b.spellID) or "")
            b.lastReady = nil
            b:Show()
            active[#active + 1] = b
            b.index = #active
        end
    end
    self:ApplyAll()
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
    local db, key = self.db, b.entry.key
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
        if self:Opt(key, "sound") and InCombatLockdown() then PlayReadySound() end
    end
    b.lastReady = ready

    b.icon:SetDesaturated(self:Opt(key, "desaturate") and not ready)
    b:SetAlpha(ready and 1 or self:Opt(key, "cdAlpha"))
    SetGlow(b, self:Opt(key, "glow") and ready)

    local show
    if self.testMode or not db.locked then
        show = true
    else
        show = (ready or not self:Opt(key, "readyOnly"))
            and (not self:Opt(key, "combatOnly") or InCombatLockdown())
    end
    b:SetShown(show and true or false)
end

function HPA:ShouldShow()
    local db = self.db
    if not db.enabled then return false end
    if self.testMode or not db.locked then return true end
    return IsHoly() and #active > 0
end

function HPA:Refresh()
    local show = self:ShouldShow()
    self:SetShown(show)
    if not show then return end
    for _, b in ipairs(active) do self:UpdateButton(b) end
end

---------------------------------------------------------------------------
-- Lock / test
---------------------------------------------------------------------------

function HPA:SetLocked(locked)
    self.db.locked = locked
    for key, b in pairs(buttons) do
        local s = self.db.spellSettings[key]
        b:EnableMouse(not locked)
        b.unlockBg:SetShown(not locked)
        -- green = movable, red = this icon's position is locked
        if s and s.lockPos then
            b.unlockBg:SetColorTexture(1, 0.2, 0.2, 0.45)
        else
            b.unlockBg:SetColorTexture(0.2, 1, 0.2, 0.45)
        end
        b.label:SetShown(not locked)
    end
    if ns.RefreshConfig then ns.RefreshConfig() end
    self:Refresh()
end

function HPA:SetTestMode(on)
    self.testMode = on
    for _, b in pairs(buttons) do b.fakeEnd = nil end
    self:Rebuild()
    self:SetLocked(self.db.locked) -- new buttons pick up the lock state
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
        HPA:SetLocked(HPA.db.locked)
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HolyPaladinAssistDB = HolyPaladinAssistDB or {}
        local db = HolyPaladinAssistDB
        if db.iconSize and not db.size then db.size = db.iconSize end -- from v0.1
        CopyDefaults(DEFAULTS, db)
        HPA.db = db
        HPA:SetScale(db.scale)

        for e in pairs(REBUILD_EVENTS) do events:RegisterEvent(e) end
        events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        events:RegisterEvent("SPELL_UPDATE_CHARGES")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")

        -- Cooldowns finishing don't always fire an event, so poll lightly while shown.
        C_Timer.NewTicker(0.2, function()
            if HPA:IsShown() then HPA:Refresh() end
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
