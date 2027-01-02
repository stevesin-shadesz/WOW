"""Build MaxDps_CustomRotations (one addon folder) from the per-class rotation files.

Each rotation file is wrapped in ns.register(class, spec, function(...) <file> end) so the
loader can run it against the class module once MaxDps loads that class.
Usage: python3 tools/build_custom_addon.py   (run from the repo root)
"""
import os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "MaxDps_CustomRotations")
SPECS = [  # (class, spec function, source file)
    ("Rogue", "Subtlety", "MaxDps_Rogue/Specialization/Subtlety.lua"),
    ("Rogue", "Assassination", "MaxDps_Rogue/Specialization/Assassination.lua"),
    ("Shaman", "Elemental", "MaxDps_Shaman/Specialization/Elemental.lua"),
    ("Hunter", "Marksmanship", "MaxDps_Hunter/Specialization/Marksmanship.lua"),
    ("Hunter", "BeastMastery", "MaxDps_Hunter/Specialization/Beastmastery.lua"),
    ("Paladin", "Retribution", "MaxDps_Paladin/Specialization/Retribution.lua"),
    ("Druid", "Guardian", "MaxDps_Druid/Specialization/Guardian.lua"),
    ("Druid", "Feral", "MaxDps_Druid/Specialization/Feral.lua"),
    ("Warrior", "Arms", "MaxDps_Warrior/Specialization/Arms.lua"),
    ("Warrior", "Fury", "MaxDps_Warrior/Specialization/Fury.lua"),
    ("DemonHunter", "Havoc", "MaxDps_DemonHunter/Specialization/Havoc.lua"),
    ("DemonHunter", "Devourer", "MaxDps_DemonHunter/Specialization/Devourer.lua"),
]

TOC = """## Interface: 120105
## Title: MaxDps Custom Rotations
## Notes: Modified MaxDps rotations for every class in one folder. Leaves the MaxDps_<Class> addons untouched.
## Dependencies: MaxDps
## Version: {version}

Loader.lua
{files}
"""

LOADER = r'''-- MaxDps Custom Rotations: one addon for all modified rotations.
-- The stock MaxDps_<Class> addons stay untouched. When MaxDps loads a class module, the rotations
-- for that class from this folder are installed into it (replacing the stock spec functions)
-- before MaxDps starts using them.
local addonName, ns = ...

local pending, applied, installed = {}, {}, {}
local lastActive
function ns.register(class, spec, fn)
    pending[class] = pending[class] or {}
    table.insert(pending[class], { spec = spec, fn = fn })
end

-- spec number -> rotation function name, for the specs this addon replaces
local SPEC_FN = {
    Rogue   = { [1] = "Assassination", [3] = "Subtlety" },
    Shaman  = { [1] = "Elemental" },
    Hunter  = { [1] = "BeastMastery", [2] = "Marksmanship" },
    Paladin = { [3] = "Retribution" },
    Druid   = { [2] = "Feral", [3] = "Guardian" },
    Warrior = { [1] = "Arms", [2] = "Fury" },
    DemonHunter = { [1] = "Havoc", [3] = "Devourer" },
}

-- messages go to the chat tab named CHAT_TAB (any letter case); without that tab, to the main chat window
local CHAT_TAB = "DPS"
local function chatFrame()
    local n = tonumber(NUM_CHAT_WINDOWS) or 10
    for i = 1, n do
        local ok, name = pcall(GetChatWindowInfo, i)
        local frame = _G["ChatFrame" .. i]
        if ok and type(name) == "string" and name:lower() == CHAT_TAB:lower() and frame and frame.AddMessage then
            return frame
        end
    end
    return DEFAULT_CHAT_FRAME
end
local function say(msg)
    local frame = chatFrame()
    if frame then frame:AddMessage("|cff33ff99MaxDps Custom Rotations|r " .. msg) end
end

-- Only show a spell that is ready to use: usable now (resources, stealth, form...) and off cooldown,
-- or coming off cooldown by the end of the current GCD (the game queues it). If the game hides the
-- answer, the rotation's own choice is kept. Anything else: empty icon.
local ONLY_READY_SPELLS = true
local function isSecretV(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function nb(v) if type(v) == "number" and not isSecretV(v) then return v end end
local function bb(v) if type(v) == "boolean" and not isSecretV(v) then return v end end
local function spellReady(spell)
    local ok, u, noPower = pcall(C_Spell.IsSpellUsable, spell)
    if ok and bb(u) == false then
        -- only short on energy, and the rotation says it's the spell you're pooling for: still shown
        local pooling = _G.MaxDps and _G.MaxDps.CustomPooling
        if not (pooling and bb(noPower) == true) then return false end
    end
    local okc, ch = pcall(C_Spell.GetSpellCharges, spell)
    if okc and type(ch) == "table" then
        local cur, mx = nb(ch.currentCharges), nb(ch.maxCharges)
        if cur and mx and mx > 1 then return cur >= 1 end
    end
    local okd, c = pcall(C_Spell.GetSpellCooldown, spell)
    if not okd or type(c) ~= "table" then return true end
    local st, du = nb(c.startTime), nb(c.duration)
    if st and du then
        if st <= 0 or du <= 1.5 then return true end      -- off cooldown, or only the GCD
        local now = GetTime()
        local gEnd = now
        local okg, g = pcall(C_Spell.GetSpellCooldown, 61304)
        local gs, gd = okg and type(g) == "table" and nb(g.startTime), okg and type(g) == "table" and nb(g.duration)
        if gs and gd and gs > 0 then gEnd = math.max(now, gs + gd) end
        return st + du <= gEnd + 0.1
    end
    -- exact time hidden: the game may still say whether it's on cooldown
    -- (only trusted when the game also says it isn't just the GCD, so the icon never blinks each GCD)
    if bb(c.isOnGCD) == false and bb(c.isActive) == true then return false end
    return true
end
local function readyOnly(fn)
    return function(...)
        if _G.MaxDps then _G.MaxDps.CustomPooling = false end
        local spell = fn(...)
        if ONLY_READY_SPELLS and type(spell) == "number" and spell ~= 0 then
            local ok, r = pcall(spellReady, spell)
            if ok and r == false then return 0 end
        end
        return spell
    end
end

-- run this folder's rotation files for a class against its loaded class module (once)
local function apply(class)
    if applied[class] then return true end
    local t = _G["MaxDps_" .. class]
    if type(t) ~= "table" or type(t[class]) ~= "table" then return false end
    applied[class] = true
    local names = {}
    for _, e in ipairs(pending[class] or {}) do
        local ok, err = pcall(e.fn, "MaxDps_" .. class, t)
        if ok and type(t[class][e.spec]) == "function" then
            t[class][e.spec] = readyOnly(t[class][e.spec])
            installed[class .. "." .. e.spec] = t[class][e.spec]
            names[#names + 1] = e.spec
        else
            say("|cffff4444error loading " .. class .. " " .. e.spec .. ":|r " .. tostring(err))
        end
    end
    if #names > 0 then say("installed " .. class .. " " .. table.concat(names, ", ")) end
    return true
end

-- make sure MaxDps runs the custom rotation for the current spec
local function point(class)
    local MaxDps = _G.MaxDps
    local t = _G["MaxDps_" .. class]
    local mod = type(t) == "table" and t[class]
    local fname = MaxDps and SPEC_FN[class] and SPEC_FN[class][MaxDps.Spec]
    if mod and fname and type(mod[fname]) == "function" and MaxDps.className == class then
        MaxDps.NextSpell = mod[fname]
        if installed[class .. "." .. fname] == mod[fname] and lastActive ~= class .. fname then
            lastActive = class .. fname   -- once per spec (MaxDps re-enables the module every pull)
            say("active: custom " .. class .. " " .. fname .. " rotation")
        end
    end
end

-- /run MaxDps.CustomStatus()
local function status()
    local MaxDps = _G.MaxDps
    local list = {}
    for k in pairs(installed) do list[#list + 1] = k:gsub("%.", " ") end
    table.sort(list)
    say("loaded. Installed so far: " .. (#list > 0 and table.concat(list, ", ")
        or "none yet (MaxDps loads your class module at your first pull if 'Enable on combat' is on)"))
    if not MaxDps then return end
    local class, spec = MaxDps.className, MaxDps.Spec
    local fname = class and SPEC_FN[class] and SPEC_FN[class][spec]
    if not class then
        say("current spec: MaxDps hasn't loaded a class module yet")
    elseif not fname then
        say("current spec: " .. class .. " spec " .. tostring(spec) .. " has no custom rotation (stock MaxDps)")
    else
        local fn = installed[class .. "." .. fname]
        if fn and MaxDps.NextSpell == fn then
            say("current spec: " .. class .. " " .. fname .. " - |cff00ff00CUSTOM rotation running|r")
        elseif fn then
            say("current spec: " .. class .. " " .. fname .. " - |cffffff00installed, but MaxDps is running something else|r (try /reload)")
        else
            say("current spec: " .. class .. " " .. fname .. " - |cffff4444custom rotation NOT installed|r")
        end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
if _G.MaxDps then _G.MaxDps.CustomStatus = status end
f:SetScript("OnEvent", function(_, event, name)
    if name == addonName then
        -- class modules that are already loaded
        for class in pairs(pending) do
            if apply(class) then point(class) end
        end
        -- MaxDps loads class modules on demand: install ours right after it enables one
        if _G.MaxDps and type(_G.MaxDps.EnableRotationModule) == "function" then
            hooksecurefunc(_G.MaxDps, "EnableRotationModule", function(_, className)
                if pending[className] and apply(className) then point(className) end
            end)
        end
        return
    end
    local class = type(name) == "string" and name:match("^MaxDps_(%a+)$")
    if class and pending[class] then apply(class) end
end)

-- Healer specs: no MaxDps spell queue. Whenever MaxDps turns its rotation on while you're in a
-- healer spec (login, each pull, talent changes), it is switched straight back off and its icon
-- hidden; switching to a DPS or tank spec turns it back on.
local HIDE_ON_HEALERS = true
local SHOW_OUT_OF_COMBAT = true      -- keep MaxDps running out of combat (see your openers)
local ONLY_ATTACKABLE_TARGET = true  -- out of combat: show the spell queue only with an attackable, living target
                                     -- (in combat it stays up between targets, e.g. right after a kill)
local combatLeftAt = 0     -- Vanish briefly drops you out of combat: 6s grace before hiding
do
    local w = CreateFrame("Frame")
    w:RegisterEvent("PLAYER_REGEN_ENABLED")
    w:SetScript("OnEvent", function() combatLeftAt = GetTime() end)
end
local function inCombatGrace() return InCombatLockdown() or (GetTime() - combatLeftAt) < 6 end
local function attackableTarget()
    local ok, res = pcall(function()
        return UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target")
    end)
    if not ok then return true end   -- the game hid the answer: show it rather than hide it
    return res and true or false
end
local function isHealer()
    if not HIDE_ON_HEALERS then return false end
    local ok, spec = pcall(GetSpecialization)
    if not ok or not spec then return false end
    local ok2, role = pcall(GetSpecializationRole, spec)
    return ok2 and role == "HEALER"
end
local function hideMaxDps()
    local MaxDps = _G.MaxDps
    if not MaxDps then return end
    if MaxDps.rotationEnabled and type(MaxDps.DisableRotation) == "function" then
        pcall(MaxDps.DisableRotation, MaxDps, true)
    end
    if _G.MaxDpsSpellFrame then _G.MaxDpsSpellFrame:Hide() end
end
local healerHooked = false
local function hookHealers()
    local MaxDps = _G.MaxDps
    if healerHooked or not MaxDps then return end
    healerHooked = true
    if type(MaxDps.EnableRotation) == "function" then
        hooksecurefunc(MaxDps, "EnableRotation", function() if isHealer() then hideMaxDps() end end)
    end
    -- no attackable target: hide the spell queue and glows until there is one
    local origInvoke = MaxDps.InvokeNextSpell
    if ONLY_ATTACKABLE_TARGET and type(origInvoke) == "function" then
        MaxDps.InvokeNextSpell = function(self, ...)
            if not inCombatGrace() and not attackableTarget() then
                if self.Spell ~= nil and type(self.GlowClear) == "function" then pcall(self.GlowClear, self) end
                self.Spell = nil
                if _G.MaxDpsSpellFrame then _G.MaxDpsSpellFrame:Hide() end
                return
            end
            return origInvoke(self, ...)
        end
    end
    -- skip "Auto enable on combat" on healers (no chat line every pull)
    local origCombat = MaxDps.PLAYER_REGEN_DISABLED
    if type(origCombat) == "function" then
        MaxDps.PLAYER_REGEN_DISABLED = function(self, ...)
            if isHealer() then return end
            return origCombat(self, ...)
        end
    end
end
local wasHealer
local hw = CreateFrame("Frame")
hw:RegisterEvent("PLAYER_LOGIN")
hw:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
hw:SetScript("OnEvent", function()
    hookHealers()
    local MaxDps = _G.MaxDps
    local healer = isHealer()
    if SHOW_OUT_OF_COMBAT and MaxDps and MaxDps.db and MaxDps.db.global then
        MaxDps.db.global.onCombatEnter = false
        if not healer and not MaxDps.rotationEnabled and not InCombatLockdown() then
            pcall(MaxDps.InitRotations, MaxDps, true)
            pcall(MaxDps.EnableRotation, MaxDps, true)
        end
    end
    if healer then
        hideMaxDps()
        if wasHealer ~= true then say("healer spec - MaxDps spell queue hidden") end
    elseif wasHealer == true and MaxDps and not MaxDps.rotationEnabled and MaxDps.db
        and MaxDps.db.global and not MaxDps.db.global.onCombatEnter and not InCombatLockdown() then
        -- back on a DPS / tank spec: turn MaxDps back on (with 'Enable on combat' it starts at your next pull)
        pcall(MaxDps.InitRotations, MaxDps, true)
        pcall(MaxDps.EnableRotation, MaxDps, true)
    end
    wasHealer = healer
end)
'''

def main():
    os.makedirs(os.path.join(OUT, "Rotations"), exist_ok=True)
    files = []
    for cls, spec, src in SPECS:
        body = open(os.path.join(ROOT, src), encoding="utf-8").read()
        assert body.startswith("local _, addonTable = ...\nlocal %s = addonTable.%s\n" % (cls, cls)), src
        assert ("function %s:%s()" % (cls, spec)) in body, (src, spec)
        name = "%s_%s.lua" % (cls, spec)
        wrapped = ("-- generated from %s by tools/build_custom_addon.py - edit the source file, not this one\n"
                   "local _, ns = ...\nns.register(%r, %r, function(...)\n%s\nend)\n") % (src, cls, spec, body)
        wrapped = wrapped.replace("ns.register('%s', '%s'," % (cls, spec), 'ns.register("%s", "%s",' % (cls, spec))
        open(os.path.join(OUT, "Rotations", name), "w", encoding="utf-8").write(wrapped)
        files.append("Rotations\\" + name)
    open(os.path.join(OUT, "Loader.lua"), "w", encoding="utf-8").write(LOADER)
    import datetime
    open(os.path.join(OUT, "MaxDps_CustomRotations.toc"), "w", encoding="utf-8").write(
        TOC.format(version=datetime.date.today().isoformat(), files="\n".join(files)))
    print("built", OUT, "with", len(files), "rotations")

if __name__ == "__main__":
    main()
