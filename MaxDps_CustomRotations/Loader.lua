-- MaxDps Custom Rotations: one addon for all modified rotations.
-- The stock MaxDps_<Class> addons stay untouched. When MaxDps loads a class module, the rotations
-- for that class from this folder are installed into it (replacing the stock spec functions)
-- before MaxDps starts using them.
local addonName, ns = ...

local pending, applied = {}, {}
function ns.register(class, spec, fn)
    pending[class] = pending[class] or {}
    table.insert(pending[class], { spec = spec, fn = fn })
end

-- spec number -> rotation function name, for the specs this addon replaces
local SPEC_FN = {
    Rogue   = { [3] = "Subtlety" },
    Shaman  = { [1] = "Elemental" },
    Hunter  = { [1] = "BeastMastery", [2] = "Marksmanship" },
    Paladin = { [3] = "Retribution" },
    Druid   = { [2] = "Feral", [3] = "Guardian" },
}

local function say(msg)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MaxDps Custom Rotations|r " .. msg) end
end

-- run this folder's rotation files for a class against its loaded class module (once)
local function apply(class)
    if applied[class] then return true end
    local t = _G["MaxDps_" .. class]
    if type(t) ~= "table" or type(t[class]) ~= "table" then return false end
    applied[class] = true
    for _, e in ipairs(pending[class] or {}) do
        local ok, err = pcall(e.fn, "MaxDps_" .. class, t)
        if not ok then say("error loading " .. class .. " " .. e.spec .. ": " .. tostring(err)) end
    end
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
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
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
