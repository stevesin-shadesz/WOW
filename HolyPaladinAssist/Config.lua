local ADDON, ns = ...
local HPA = ns.addon

local panel

local function Checkbox(parent, label, x, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb:SetSize(24, 24)
    local text = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if not cb.Text then text:SetPoint("LEFT", cb, "RIGHT", 2, 0) end
    text:SetText(label)
    cb.Refresh = function() cb:SetChecked(get()) end
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    return cb
end

local function Stepper(parent, label, x, y, get, set, step, min, max, fmt)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", x, y)
    f:SetSize(220, 24)
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", 4, 0)
    local function Btn(sym, dx, delta)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(24, 20)
        b:SetPoint("LEFT", dx, 0)
        b:SetText(sym)
        b:SetScript("OnClick", function()
            local v = get() + delta
            v = math.max(min, math.min(max, v))
            set(tonumber(string.format("%.2f", v)))
            f.Refresh()
        end)
    end
    Btn("-", 150, -step)
    Btn("+", 178, step)
    f.Refresh = function() text:SetText(label .. ": " .. string.format(fmt or "%d", get())) end
    return f
end

local function BuildPanel()
    local db = HPA.db
    panel = CreateFrame("Frame", "HolyPaladinAssistConfig", UIParent, "BasicFrameTemplateWithInset")
    panel:SetSize(470, 580)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    tinsert(UISpecialFrames, "HolyPaladinAssistConfig")

    local title = panel.TitleText or panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not panel.TitleText then title:SetPoint("TOP", 0, -5) end
    title:SetText("HolyPaladinAssist")

    local controls = {}
    local function add(c) controls[#controls + 1] = c return c end
    local function opt(key, rebuild)
        return function() return db[key] end, function(v)
            db[key] = v
            if rebuild then HPA:Rebuild() else HPA:Refresh() end
        end
    end

    -- General options (left column)
    local y = -32
    local header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetPoint("TOPLEFT", 14, y)
    header:SetText("General")
    y = y - 20
    add(Checkbox(panel, "Enabled", 12, y, opt("enabled"))); y = y - 24
    add(Checkbox(panel, "Locked", 12, y, function() return db.locked end, function(v) HPA:SetLocked(v) end)); y = y - 24
    add(Checkbox(panel, "Only show in combat", 12, y, opt("combatOnly"))); y = y - 24
    add(Checkbox(panel, "Only show ready cooldowns", 12, y, opt("readyOnly", true))); y = y - 24
    add(Checkbox(panel, "Glow when ready", 12, y, opt("glow"))); y = y - 24
    add(Checkbox(panel, "Sound when ready (combat)", 12, y, opt("sound"))); y = y - 24
    add(Checkbox(panel, "Grey out on cooldown", 12, y, opt("desaturate"))); y = y - 32

    local function layoutSet(key)
        return function() return db[key] end, function(v)
            db[key] = v
            HPA:ApplyPosition()
            HPA:Layout()
        end
    end
    add(Stepper(panel, "Icon size", 12, y, function() return db.iconSize end,
        select(2, layoutSet("iconSize")), 2, 16, 96)); y = y - 26
    add(Stepper(panel, "Spacing", 12, y, function() return db.spacing end,
        select(2, layoutSet("spacing")), 1, 0, 30)); y = y - 26
    add(Stepper(panel, "Per row", 12, y, function() return db.columns end,
        select(2, layoutSet("columns")), 1, 1, 24)); y = y - 26
    add(Stepper(panel, "Scale", 12, y, function() return db.scale end,
        select(2, layoutSet("scale")), 0.1, 0.5, 3, "%.1f")); y = y - 26
    add(Stepper(panel, "Cooldown alpha", 12, y, function() return db.cdAlpha end,
        function(v) db.cdAlpha = v HPA:Refresh() end, 0.1, 0, 1, "%.1f")); y = y - 34

    local test = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    test:SetSize(100, 22)
    test:SetPoint("TOPLEFT", 14, y)
    test:SetText("Test (30s)")
    test:SetScript("OnClick", function() HPA:SetTestMode(not HPA.testMode) end)

    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(110, 22)
    reset:SetPoint("LEFT", test, "RIGHT", 6, 0)
    reset:SetText("Reset position")
    reset:SetScript("OnClick", function()
        db.point = { "CENTER", "CENTER", 0, -180 }
        HPA:ApplyPosition()
    end)

    -- Spell list (right column)
    local sh = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sh:SetPoint("TOPLEFT", 250, -32)
    sh:SetText("Tracked cooldowns")
    local sy = -52
    local lastGroup
    for _, entry in ipairs(ns.SPELLS) do
        if entry.group ~= lastGroup then
            lastGroup = entry.group
            local g = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            g:SetPoint("TOPLEFT", 254, sy - 4)
            g:SetText((entry.group:gsub("^%l", string.upper)))
            sy = sy - 16
        end
        local name = ns.GetName(entry.ids[1]) or entry.key
        local cb = add(Checkbox(panel, "|T" .. (ns.GetIcon(entry.ids[1]) or 134400) .. ":14|t " .. name, 250, sy,
            function() return HPA:IsSpellEnabled(entry) end,
            function(v) db.spells[entry.key] = v HPA:Rebuild() end))
        cb:SetSize(20, 20)
        sy = sy - 18
    end

    local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", 14, 12)
    note:SetWidth(440)
    note:SetJustifyH("LEFT")
    note:SetText("Spells you haven't talented are hidden automatically. /hpa help for commands.")

    panel.Refresh = function() for _, c in ipairs(controls) do c.Refresh() end end
    panel:SetScript("OnShow", panel.Refresh)
end

local function ToggleConfig()
    if not panel then BuildPanel() end
    panel:SetShown(not panel:IsShown())
    if panel:IsShown() then panel.Refresh() end
end
ns.ToggleConfig = ToggleConfig

local function SpellByName(query)
    query = query:lower()
    for _, entry in ipairs(ns.SPELLS) do
        local name = (ns.GetName(entry.ids[1]) or ""):lower()
        if entry.key == query or name == query or name:find(query, 1, true) then return entry end
    end
end

local HELP = {
    "/hpa - open options",
    "/hpa lock | unlock - lock or move the icons",
    "/hpa test - show all icons with fake cooldowns for 30s",
    "/hpa size <16-96>, /hpa scale <0.5-3>, /hpa row <n>",
    "/hpa combat - toggle only showing in combat",
    "/hpa ready - toggle only showing ready cooldowns",
    "/hpa sound | glow - toggle ready sound / glow",
    "/hpa toggle <spell name> - track or untrack a spell",
    "/hpa list - list tracked spells",
    "/hpa reset - reset position",
}

function ns.InitConfig()
    SLASH_HOLYPALADINASSIST1 = "/hpa"
    SLASH_HOLYPALADINASSIST2 = "/holypaladinassist"
    SlashCmdList.HOLYPALADINASSIST = function(msg)
        local db = HPA.db
        local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
        cmd = cmd:lower()
        if cmd == "" or cmd == "config" or cmd == "options" then
            ToggleConfig()
        elseif cmd == "lock" then
            HPA:SetLocked(true) HPA:Print("locked.")
        elseif cmd == "unlock" then
            HPA:SetLocked(false) HPA:Print("unlocked - drag to move.")
        elseif cmd == "test" then
            HPA:SetTestMode(not HPA.testMode)
        elseif cmd == "size" and tonumber(rest) then
            db.iconSize = math.max(16, math.min(96, tonumber(rest))) HPA:Layout()
        elseif cmd == "scale" and tonumber(rest) then
            db.scale = math.max(0.5, math.min(3, tonumber(rest))) HPA:ApplyPosition()
        elseif cmd == "row" and tonumber(rest) then
            db.columns = math.max(1, math.floor(tonumber(rest))) HPA:Layout()
        elseif cmd == "combat" then
            db.combatOnly = not db.combatOnly HPA:Refresh()
            HPA:Print("only in combat: " .. tostring(db.combatOnly))
        elseif cmd == "ready" then
            db.readyOnly = not db.readyOnly HPA:Rebuild()
            HPA:Print("only ready cooldowns: " .. tostring(db.readyOnly))
        elseif cmd == "sound" then
            db.sound = not db.sound HPA:Print("sound: " .. tostring(db.sound))
        elseif cmd == "glow" then
            db.glow = not db.glow HPA:Refresh() HPA:Print("glow: " .. tostring(db.glow))
        elseif cmd == "toggle" and rest ~= "" then
            local entry = SpellByName(rest)
            if not entry then return HPA:Print("no tracked spell matches '" .. rest .. "'.") end
            db.spells[entry.key] = not HPA:IsSpellEnabled(entry)
            HPA:Rebuild()
            HPA:Print((ns.GetName(entry.ids[1]) or entry.key) .. ": " .. (db.spells[entry.key] and "on" or "off"))
        elseif cmd == "list" then
            for _, entry in ipairs(ns.SPELLS) do
                local on = HPA:IsSpellEnabled(entry)
                print(("  %s %s"):format(on and "|cff00ff00on|r " or "|cff888888off|r", ns.GetName(entry.ids[1]) or entry.key))
            end
        elseif cmd == "reset" then
            db.point = { "CENTER", "CENTER", 0, -180 } HPA:ApplyPosition()
        else
            for _, line in ipairs(HELP) do print(line) end
        end
    end

    -- Addon compartment (minimap addons menu)
    if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
        AddonCompartmentFrame:RegisterAddon({
            text = "HolyPaladinAssist",
            icon = 135920,
            notCheckable = true,
            func = ToggleConfig,
        })
    end
end
