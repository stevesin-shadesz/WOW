local _, ns = ...
local HPA = ns.addon

local panel, spellPanel
local currentEntry -- spell shown in the per-spell panel

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function Checkbox(parent, label, x, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb:SetSize(24, 24)
    local text = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if not cb.Text then text:SetPoint("LEFT", cb, "RIGHT", 2, 0) end
    text:SetText(label)
    cb.Refresh = function() cb:SetChecked(get() and true or false) end
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    return cb
end

local function Button(parent, text, width, x, y)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    return b
end

-- A number you can type in (Enter to apply) or change with - and +.
local function NumberInput(parent, label, x, y, get, set, step, min, max, fmt)
    fmt = fmt or "%d"
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", x, y)
    f:SetSize(230, 24)

    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", 4, 0)
    text:SetText(label)

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(48, 20)
    box:SetPoint("LEFT", 112, 0)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")

    local function Apply(v)
        v = tonumber(v)
        if v then
            v = math.max(min, math.min(max, v))
            set(tonumber(string.format("%.2f", v)))
        end
        f.Refresh()
    end
    box:SetScript("OnEnterPressed", function(self) Apply(self:GetText()) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() f.Refresh() end)
    box:SetScript("OnEditFocusLost", function() f.Refresh() end)

    local minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    minus:SetSize(22, 20)
    minus:SetPoint("LEFT", box, "RIGHT", 4, 0)
    minus:SetText("-")
    minus:SetScript("OnClick", function() Apply((get() or 0) - step) end)

    local plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    plus:SetSize(22, 20)
    plus:SetPoint("LEFT", minus, "RIGHT", 2, 0)
    plus:SetText("+")
    plus:SetScript("OnClick", function() Apply((get() or 0) + step) end)

    f.Refresh = function()
        if not box:HasFocus() then box:SetText(string.format(fmt, get() or 0)) end
    end
    return f
end

local function MakeWindow(name, width, height, title)
    local w = CreateFrame("Frame", name, UIParent, "BasicFrameTemplateWithInset")
    w:SetSize(width, height)
    w:SetFrameStrata("DIALOG")
    w:SetMovable(true)
    w:SetClampedToScreen(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", w.StopMovingOrSizing)
    tinsert(UISpecialFrames, name)
    w.title = w.TitleText or w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not w.TitleText then w.title:SetPoint("TOP", 0, -5) end
    w.title:SetText(title)
    w:Hide()
    return w
end

local function Header(parent, text, x, y, font)
    local h = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    h:SetPoint("TOPLEFT", x, y)
    h:SetText(text)
    return h
end

local function EntryName(entry)
    return ns.GetName(entry.ids[1]) or entry.key
end

---------------------------------------------------------------------------
-- Per-spell settings window
---------------------------------------------------------------------------

local function CurrentPos(key)
    local s = HPA.db.spellSettings[key]
    if s and s.x and s.y then return s.x, s.y end
    local b = HPA.buttons[key]
    if b and b:GetCenter() then
        local bx, by = b:GetCenter()
        local hx, hy = HPA:GetCenter()
        return math.floor(bx - hx + 0.5), math.floor(by - hy + 0.5)
    end
    return 0, 0
end

local function BuildSpellPanel()
    spellPanel = MakeWindow("HolyPaladinAssistSpellConfig", 270, 490, "Spell settings")
    local p = spellPanel
    local controls = {}
    local function add(c) controls[#controls + 1] = c return c end
    local function key() return currentEntry.key end
    local function opt(name)
        return function() return HPA:Opt(key(), name) end,
               function(v) HPA:SetSpellOpt(key(), name, v) end
    end

    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetSize(28, 28)
    p.icon:SetPoint("TOPLEFT", 14, -32)
    p.name = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.name:SetPoint("LEFT", p.icon, "RIGHT", 8, 0)
    p.name:SetWidth(200)
    p.name:SetJustifyH("LEFT")

    local y = -66
    add(Checkbox(p, "Track this spell", 12, y,
        function() return HPA:IsSpellEnabled(currentEntry) end,
        function(v)
            HPA.db.spells[key()] = v
            HPA:Rebuild()
            HPA:SetLocked(HPA.db.locked)
            ns.RefreshConfig()
        end)); y = y - 24
    add(Checkbox(p, "Lock this icon's position", 12, y,
        function() local s = HPA.db.spellSettings[key()] return s and s.lockPos end,
        function(v)
            HPA:SpellSettings(key()).lockPos = v or nil
            HPA:SetLocked(HPA.db.locked) -- recolour the icon
        end)); y = y - 30

    Header(p, "Position (from screen centre)", 14, y, "GameFontNormalSmall"); y = y - 18
    add(NumberInput(p, "X", 12, y, function() return (CurrentPos(key())) end,
        function(v)
            local s = HPA:SpellSettings(key())
            s.x, s.y = v, select(2, CurrentPos(key()))
            HPA:ApplyButton(HPA.buttons[key()])
        end, 1, -3000, 3000)); y = y - 26
    add(NumberInput(p, "Y", 12, y, function() return select(2, CurrentPos(key())) end,
        function(v)
            local s = HPA:SpellSettings(key())
            s.x, s.y = (CurrentPos(key())), v
            HPA:ApplyButton(HPA.buttons[key()])
        end, 1, -3000, 3000)); y = y - 30

    Header(p, "Look and behaviour", 14, y, "GameFontNormalSmall"); y = y - 18
    add(NumberInput(p, "Icon size", 12, y, function() return HPA:Opt(key(), "size") end,
        select(2, opt("size")), 2, 16, 128)); y = y - 26
    add(NumberInput(p, "Cooldown alpha", 12, y, function() return HPA:Opt(key(), "cdAlpha") end,
        select(2, opt("cdAlpha")), 0.1, 0, 1, "%.1f")); y = y - 28
    add(Checkbox(p, "Glow when ready", 12, y, opt("glow"))); y = y - 24
    add(Checkbox(p, "Sound when ready (combat)", 12, y, opt("sound"))); y = y - 24
    add(Checkbox(p, "Only show when ready", 12, y, opt("readyOnly"))); y = y - 24
    add(Checkbox(p, "Only show in combat", 12, y, opt("combatOnly"))); y = y - 24
    add(Checkbox(p, "Grey out on cooldown", 12, y, opt("desaturate"))); y = y - 32

    local useGeneral = Button(p, "Use General settings", 150, 14, y)
    useGeneral:SetScript("OnClick", function() HPA:ClearSpellOpts(key()) p.Refresh() end)
    local resetPos = Button(p, "Reset position", 150, 14, y - 26)
    resetPos:SetScript("OnClick", function() HPA:ResetPositions(key()) end)
    p.remove = Button(p, "Remove this spell", 150, 14, y - 52)
    p.remove:SetScript("OnClick", function()
        HPA:RemoveCustomSpell(currentEntry.ids[1])
        p:Hide()
        ns.RefreshConfig()
    end)

    p.Refresh = function()
        if not currentEntry then return end
        local id = currentEntry.ids[1]
        p.icon:SetTexture(ns.GetIcon(id) or 134400)
        p.name:SetText(EntryName(currentEntry))
        p.remove:SetShown(currentEntry.custom and true or false)
        for _, c in ipairs(controls) do c.Refresh() end
    end
    p:SetScript("OnShow", p.Refresh)
end

function ns.OpenSpellSettings(entry)
    if not spellPanel then BuildSpellPanel() end
    currentEntry = entry
    spellPanel:ClearAllPoints()
    if panel and panel:IsShown() then
        spellPanel:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, 0)
    else
        spellPanel:SetPoint("CENTER", 300, 0)
    end
    spellPanel:Show()
    spellPanel.Refresh()
end

---------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------

local rows = {}

local function RefreshSpellList()
    if not panel then return end
    local child = panel.listChild
    for _, r in ipairs(rows) do r:Hide() end
    local y, i, lastGroup = 0, 0, nil
    for _, entry in ipairs(HPA:GetEntries()) do
        i = i + 1
        local r = rows[i]
        if not r then
            r = CreateFrame("Frame", nil, child)
            r:SetSize(250, 20)
            r.group = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            r.group:SetPoint("BOTTOMLEFT", r, "TOPLEFT", 4, 2)
            r.cb = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
            r.cb:SetSize(20, 20)
            r.cb:SetPoint("LEFT", 0, 0)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(16, 16)
            r.icon:SetPoint("LEFT", r.cb, "RIGHT", 2, 0)
            r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
            r.name:SetWidth(150)
            r.name:SetJustifyH("LEFT")
            r.edit = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
            r.edit:SetSize(48, 18)
            r.edit:SetPoint("RIGHT", 0, 0)
            r.edit:SetText("Edit")
            rows[i] = r
        end
        if entry.group ~= lastGroup then
            lastGroup = entry.group
            y = y - 16
            r.group:SetText((entry.group:gsub("^%l", string.upper)))
            r.group:Show()
        else
            r.group:Hide()
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, y)
        r.icon:SetTexture(ns.GetIcon(entry.ids[1]) or 134400)
        r.name:SetText(EntryName(entry))
        r.cb:SetChecked(HPA:IsSpellEnabled(entry))
        r.cb:SetScript("OnClick", function(self)
            HPA.db.spells[entry.key] = self:GetChecked() and true or false
            HPA:Rebuild()
            HPA:SetLocked(HPA.db.locked)
            if spellPanel and spellPanel:IsShown() then spellPanel.Refresh() end
        end)
        r.edit:SetScript("OnClick", function() ns.OpenSpellSettings(entry) end)
        r:Show()
        y = y - 20
    end
    child:SetHeight(-y + 4)
end

local function BuildPanel()
    local db = HPA.db
    panel = MakeWindow("HolyPaladinAssistConfig", 580, 600, "HolyPaladinAssist")
    panel:SetPoint("CENTER", -140, 0)

    local controls = {}
    local function add(c) controls[#controls + 1] = c return c end
    local function global(name)
        return function() return db[name] end, function(v)
            HPA:SetGlobalOpt(name, v)
            if spellPanel and spellPanel:IsShown() then spellPanel.Refresh() end
        end
    end

    -- Left column: General
    local y = -32
    Header(panel, "General", 14, y)
    Header(panel, "(changing these applies them to every spell)", 70, y - 1, "GameFontDisableSmall")
    y = y - 20
    add(Checkbox(panel, "Enabled", 12, y,
        function() return db.enabled end,
        function(v) db.enabled = v HPA:Refresh() end)); y = y - 24
    add(Checkbox(panel, "Only show in combat", 12, y, global("combatOnly"))); y = y - 24
    add(Checkbox(panel, "Only show ready cooldowns", 12, y, global("readyOnly"))); y = y - 24
    add(Checkbox(panel, "Glow when ready", 12, y, global("glow"))); y = y - 24
    add(Checkbox(panel, "Sound when ready (combat)", 12, y, global("sound"))); y = y - 24
    add(Checkbox(panel, "Grey out on cooldown", 12, y, global("desaturate"))); y = y - 30
    add(NumberInput(panel, "Icon size", 12, y, function() return db.size end,
        select(2, global("size")), 2, 16, 128)); y = y - 26
    add(NumberInput(panel, "Cooldown alpha", 12, y, function() return db.cdAlpha end,
        select(2, global("cdAlpha")), 0.1, 0, 1, "%.1f")); y = y - 26
    add(NumberInput(panel, "Scale (all icons)", 12, y, function() return db.scale end,
        function(v) db.scale = v HPA:ApplyAll() end, 0.1, 0.5, 3, "%.1f")); y = y - 34

    Header(panel, "Positions", 14, y); y = y - 22
    local lockBtn = Button(panel, "", 130, 14, y)
    lockBtn:SetScript("OnClick", function() HPA:SetLocked(not db.locked) end)
    local resetBtn = Button(panel, "Reset positions", 120, 148, y)
    resetBtn:SetScript("OnClick", function() HPA:ResetPositions() end)
    local lockHint = Header(panel, "", 14, y - 26, "GameFontDisableSmall")
    lockHint:SetWidth(270)
    lockHint:SetJustifyH("LEFT")
    y = y - 56
    add({ Refresh = function()
        lockBtn:SetText(db.locked and "Unlock to move" or "Lock positions")
        lockHint:SetText(db.locked and "Icons are locked in place."
            or "Drag icons to move them (green). Red icons are locked on their own.")
    end })

    Header(panel, "Test", 14, y); y = y - 22
    local testBtn = Button(panel, "Test all", 130, 14, y)
    testBtn:SetScript("OnClick", function() HPA:SetTestMode(true) ns.RefreshConfig() end)
    local stopBtn = Button(panel, "Stop test", 120, 148, y)
    stopBtn:SetScript("OnClick", function() HPA:SetTestMode(false) ns.RefreshConfig() end)
    local testHint = Header(panel, "", 14, y - 26, "GameFontDisableSmall")
    y = y - 56
    add({ Refresh = function()
        testHint:SetText(HPA.testMode and "|cff00ff00Test running|r: every spell shown with fake cooldowns."
            or "Shows every spell with fake cooldowns until you stop it.")
    end })

    Header(panel, "Add a spell (ID or name)", 14, y); y = y - 22
    local addBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    addBox:SetSize(150, 20)
    addBox:SetPoint("TOPLEFT", 20, y - 1)
    addBox:SetAutoFocus(false)
    local addBtn = Button(panel, "Add", 60, 178, y)
    local addMsg = Header(panel, "", 14, y - 26, "GameFontDisableSmall")
    local function DoAdd()
        local id = ns.ResolveSpell(addBox:GetText())
        if id then
            HPA:AddCustomSpell(id)
            HPA:SetLocked(db.locked)
            addMsg:SetText("Added " .. (ns.GetName(id) or id) .. ".")
            addBox:SetText("")
            RefreshSpellList()
        else
            addMsg:SetText("|cffff5555No spell found. Try its spell ID.|r")
        end
        addBox:ClearFocus()
    end
    addBtn:SetScript("OnClick", DoAdd)
    addBox:SetScript("OnEnterPressed", DoAdd)
    addBox:SetScript("OnEscapePressed", addBox.ClearFocus)

    -- Right column: spell list
    Header(panel, "Spells", 304, -32)
    Header(panel, "Check to track. Edit for that spell's own settings.", 304, -48, "GameFontDisableSmall")
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 300, -66)
    scroll:SetPoint("BOTTOMRIGHT", -32, 34)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(250, 10)
    scroll:SetScrollChild(child)
    panel.listChild = child

    local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", 14, 12)
    note:SetText("Spells you haven't talented are hidden. Right-click an unlocked icon for its settings. /hpa help")

    panel.Refresh = function()
        for _, c in ipairs(controls) do c.Refresh() end
        RefreshSpellList()
    end
    panel:SetScript("OnShow", panel.Refresh)
end

function ns.RefreshConfig()
    if panel and panel:IsShown() then panel.Refresh() end
    if spellPanel and spellPanel:IsShown() then spellPanel.Refresh() end
end

local function ToggleConfig()
    if not panel then BuildPanel() end
    panel:SetShown(not panel:IsShown())
    if not panel:IsShown() and spellPanel then spellPanel:Hide() end
end
ns.ToggleConfig = ToggleConfig

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function FindEntry(query)
    query = query:lower()
    local id = tonumber(query)
    for _, entry in ipairs(HPA:GetEntries()) do
        local name = EntryName(entry):lower()
        if entry.ids[1] == id or entry.key == query or name == query or name:find(query, 1, true) then
            return entry
        end
    end
end

local HELP = {
    "/hpa - open options",
    "/hpa unlock | lock - move icons / lock their positions",
    "/hpa test | stop - show every spell with fake cooldowns / stop",
    "/hpa add <spell ID or name> - track another spell",
    "/hpa remove <spell ID or name> - remove a spell you added",
    "/hpa edit <spell> - open one spell's settings",
    "/hpa toggle <spell> - track or untrack a spell",
    "/hpa size <16-128>, /hpa scale <0.5-3> - for every icon",
    "/hpa reset - put all icons back in a row",
    "/hpa list - list spells",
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
            HPA:SetLocked(true) HPA:Print("positions locked.")
        elseif cmd == "unlock" then
            HPA:SetLocked(false) HPA:Print("unlocked - drag icons to move them, right-click for settings.")
        elseif cmd == "test" then
            HPA:SetTestMode(true) HPA:Print("test running. /hpa stop to end it.")
        elseif cmd == "stop" then
            HPA:SetTestMode(false) HPA:Print("test stopped.")
        elseif cmd == "add" then
            local id = ns.ResolveSpell(rest)
            if not id then return HPA:Print("no spell found for '" .. rest .. "'. Try its spell ID.") end
            HPA:AddCustomSpell(id)
            HPA:SetLocked(db.locked)
            HPA:Print("added " .. (ns.GetName(id) or id) .. ".")
        elseif cmd == "remove" then
            local entry = FindEntry(rest)
            if not entry or not entry.custom then return HPA:Print("no added spell matches '" .. rest .. "'.") end
            HPA:RemoveCustomSpell(entry.ids[1])
            HPA:Print("removed " .. EntryName(entry) .. ".")
        elseif cmd == "edit" and rest ~= "" then
            local entry = FindEntry(rest)
            if not entry then return HPA:Print("no spell matches '" .. rest .. "'.") end
            ns.OpenSpellSettings(entry)
        elseif cmd == "toggle" and rest ~= "" then
            local entry = FindEntry(rest)
            if not entry then return HPA:Print("no spell matches '" .. rest .. "'.") end
            db.spells[entry.key] = not HPA:IsSpellEnabled(entry)
            HPA:Rebuild()
            HPA:SetLocked(db.locked)
            HPA:Print(EntryName(entry) .. ": " .. (db.spells[entry.key] and "on" or "off"))
        elseif cmd == "size" and tonumber(rest) then
            HPA:SetGlobalOpt("size", math.max(16, math.min(128, tonumber(rest))))
        elseif cmd == "scale" and tonumber(rest) then
            db.scale = math.max(0.5, math.min(3, tonumber(rest))) HPA:ApplyAll()
        elseif cmd == "reset" then
            HPA:ResetPositions() HPA:Print("icons put back in a row.")
        elseif cmd == "list" then
            for _, entry in ipairs(HPA:GetEntries()) do
                local on = HPA:IsSpellEnabled(entry)
                print(("  %s %s (%d)"):format(on and "|cff00ff00on|r " or "|cff888888off|r", EntryName(entry), entry.ids[1]))
            end
        else
            for _, line in ipairs(HELP) do print(line) end
        end
        ns.RefreshConfig()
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
