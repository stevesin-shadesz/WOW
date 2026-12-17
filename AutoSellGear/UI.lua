-- AutoSellGear options window: /asg, the addon compartment (minimap addon list), or Esc > Options > AddOns.
local ADDON, ns = ...

local W, H = 460, 660
local ROW_H = 20
local frame -- built on first open

-- Helpers ---------------------------------------------------------------

local function CheckBox(parent, label, x, y, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    local t = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    t:SetText(label)
    cb.label = t
    cb:SetHitRectInsets(0, -(t:GetStringWidth() + 6), 0, 0)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked()) end)
    return cb
end

-- Label + [-10][-1][ value ][+1][+10]
local function Stepper(parent, label, y, key)
    local s = {}
    s.label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    s.label:SetPoint("TOPLEFT", 20, y - 4)
    s.label:SetText(label)

    local function apply(v)
        v = math.max(1, math.min(9999, math.floor(tonumber(v) or ns.DB[key])))
        ns.DB[key] = v
        ns.RefreshUI()
    end

    s.edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    s.edit:SetSize(44, 20)
    s.edit:SetPoint("TOPLEFT", 330, y)
    s.edit:SetAutoFocus(false)
    s.edit:SetNumeric(true)
    s.edit:SetMaxLetters(4)
    s.edit:SetJustifyH("CENTER")
    s.edit:SetScript("OnEnterPressed", function(self) apply(self:GetText()); self:ClearFocus() end)
    s.edit:SetScript("OnEscapePressed", function(self) self:SetText(tostring(ns.DB[key])); self:ClearFocus() end)
    s.edit:SetScript("OnEditFocusLost", function(self) apply(self:GetText()) end)

    s.buttons = {}
    local function btn(text, delta, anchor, point, relPoint, dx)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(30, 20)
        b:SetText(text)
        b:SetPoint(point, anchor, relPoint, dx, 0)
        b:SetScript("OnClick", function() apply(ns.DB[key] + delta) end)
        s.buttons[#s.buttons + 1] = b
        return b
    end
    local m1 = btn("-1", -1, s.edit, "RIGHT", "LEFT", -6)
    btn("-10", -10, m1, "RIGHT", "LEFT", -2)
    local p1 = btn("+1", 1, s.edit, "LEFT", "RIGHT", 2)
    btn("+10", 10, p1, "LEFT", "RIGHT", 2)

    function s:Refresh(enabled)
        if not self.edit:HasFocus() then self.edit:SetText(tostring(ns.DB[key])) end
        if enabled then self.edit:Enable() else self.edit:Disable() end
        self.edit:SetTextColor(enabled and 1 or 0.5, enabled and 1 or 0.5, enabled and 1 or 0.5)
        for _, b in ipairs(self.buttons) do b:SetEnabled(enabled) end
        self.label:SetFontObject(enabled and "GameFontNormal" or "GameFontDisable")
    end
    return s
end

-- Scrollable list of clickable item rows.
local function ItemList(parent, y, height)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 16, y)
    sf:SetSize(W - 56, height)
    local bg = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", sf, -4, 4)
    bg:SetPoint("BOTTOMRIGHT", sf, 4, -4)
    bg:SetColorTexture(0, 0, 0, 0.35)

    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(W - 56, 1)
    sf:SetScrollChild(child)
    sf.child, sf.rows = child, {}

    sf.empty = child:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    sf.empty:SetPoint("TOPLEFT", 6, -6)

    function sf:SetData(data, emptyText, onClick, onTooltip)
        for i, d in ipairs(data) do
            local row = self.rows[i]
            if not row then
                row = CreateFrame("Button", nil, child)
                row:SetSize(W - 56, ROW_H)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
                row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(16, 16)
                row.icon:SetPoint("LEFT", 4, 0)
                row.right = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
                row.right:SetPoint("RIGHT", -4, 0)
                row.left = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
                row.left:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
                row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
                row.left:SetJustifyH("LEFT")
                row.left:SetWordWrap(false)
                row:SetScript("OnLeave", GameTooltip_Hide)
                self.rows[i] = row
            end
            row.data = d
            row.icon:SetTexture(d.icon or 134400)
            row.left:SetText(d.left)
            row.right:SetText(d.right or "")
            row:SetScript("OnClick", function() onClick(d) end)
            row:SetScript("OnEnter", function(r)
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                onTooltip(d)
                GameTooltip:Show()
            end)
            row:Show()
        end
        for i = #data + 1, #self.rows do self.rows[i]:Hide() end
        child:SetHeight(math.max(1, #data * ROW_H))
        self.empty:SetText(emptyText)
        self.empty:SetShown(#data == 0)
    end
    return sf
end

-- Window ----------------------------------------------------------------

local function Build()
    local DB = ns.DB
    local f = CreateFrame("Frame", "AutoSellGearFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "AutoSellGearFrame") -- Esc closes it

    -- Solid backing under the template's see-through background.
    local solid = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    solid:SetPoint("TOPLEFT", 3, -3)
    solid:SetPoint("BOTTOMRIGHT", -3, 3)
    solid:SetColorTexture(0.05, 0.05, 0.06, 0.95)
    if f.TitleText then
        f.TitleText:SetText("AutoSellGear")
    else
        local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("TOP", 0, -5)
        t:SetText("AutoSellGear")
    end

    f.enable = CheckBox(f, "Auto-sell when a vendor opens", 14, -32,
        function(v) DB.enabled = v; ns.RefreshUI() end)

    f.ilvl = Stepper(f, "Sell soulbound gear below item level:", -64, "threshold")

    local ql = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    ql:SetPoint("TOPLEFT", 20, -98)
    ql:SetText("Highest quality to sell:")
    f.quality = {}
    for q = 0, 4 do
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        local name = _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q)
        if color and color.hex then name = color.hex .. name .. "|r" end
        local cb = CheckBox(f, name, 14 + q * 86, -116, function()
            DB.maxQuality = q; ns.RefreshUI()
        end)
        f.quality[q] = cb
    end

    f.boe = CheckBox(f, "Also sell Bind-on-Equip (BoE) gear", 14, -148,
        function(v) DB.sellBoE = v; ns.RefreshUI() end)
    f.boeIlvl = Stepper(f, "Sell BoE gear below item level:", -178, "boeThreshold")

    f.warbound = CheckBox(f, "Also sell Warbound gear", 14, -208,
        function(v) DB.sellWarbound = v; ns.RefreshUI() end)
    f.warboundIlvl = Stepper(f, "Sell Warbound gear below item level:", -238, "warboundThreshold")

    f.verbose = CheckBox(f, "Print each item sold in chat", 14, -268,
        function(v) DB.verbose = v; ns.RefreshUI() end)

    f.sellHeader = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    f.sellHeader:SetPoint("TOPLEFT", 16, -304)
    f.sellHeader:SetPoint("RIGHT", -16, 0)
    f.sellHeader:SetJustifyH("LEFT")
    local sh = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sh:SetPoint("TOPLEFT", 16, -320)
    sh:SetText("Click an item to keep it (never sell).")
    f.sellList = ItemList(f, -336, 160)

    local kh = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    kh:SetPoint("TOPLEFT", 16, -508)
    kh:SetText("Keep list")
    local kh2 = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    kh2:SetPoint("LEFT", kh, "RIGHT", 8, 0)
    kh2:SetText("Click an item to remove it.")
    f.keepList = ItemList(f, -526, 80)

    f.sellBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.sellBtn:SetSize(110, 24)
    f.sellBtn:SetPoint("BOTTOMLEFT", 12, 12)
    f.sellBtn:SetText("Sell now")
    f.sellBtn:SetScript("OnClick", function() ns.StartSelling() end)

    local hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("LEFT", f.sellBtn, "RIGHT", 10, 0)
    hint:SetPoint("RIGHT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText("Hold Shift when opening a vendor to skip auto-selling once.")

    f:SetScript("OnShow", function() ns.RefreshUI() end)
    f:Hide() -- new frames start shown; start hidden so the first toggle opens it
    return f
end

local function KeepEntries()
    local out = {}
    for id, v in pairs(ns.DB.keep) do
        local link = type(v) == "string" and v or select(2, C_Item.GetItemInfo(id))
        if not link then C_Item.RequestLoadItemDataByID(id) end
        out[#out + 1] = {
            id = id, link = link,
            left = link or ("Item #" .. id),
            icon = C_Item.GetItemIconByID(id),
            sortKey = (link and link:match("%[(.-)%]")) or tostring(id),
        }
    end
    table.sort(out, function(a, b) return a.sortKey < b.sortKey end)
    return out
end

function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    local DB = ns.DB
    frame.enable:SetChecked(DB.enabled)
    frame.ilvl:Refresh(true)
    for q, cb in pairs(frame.quality) do cb:SetChecked(DB.maxQuality == q) end
    frame.boe:SetChecked(DB.sellBoE)
    frame.boeIlvl:Refresh(DB.sellBoE)
    frame.warbound:SetChecked(DB.sellWarbound)
    frame.warboundIlvl:Refresh(DB.sellWarbound)
    frame.verbose:SetChecked(DB.verbose)

    -- Items that would be sold right now.
    local list, total = ns.ScanBags(), 0
    table.sort(list, function(a, b) return a.ilvl < b.ilvl end)
    for _, it in ipairs(list) do
        total = total + it.price
        local tag = it.kind == "boe" and " |cff1eff00BoE|r" or it.kind == "warbound" and " |cff00ccffWarbound|r" or ""
        it.left = ("%s |cff999999ilvl %d|r%s"):format(it.link, it.ilvl, tag)
        it.right = GetMoneyString(it.price, true)
    end
    frame.sellHeader:SetText(("Will be sold: %d item(s), %s"):format(#list, GetMoneyString(total, true)))
    frame.sellList:SetData(list, "Nothing in your bags matches.",
        function(it)
            DB.keep[it.itemID] = it.link
            ns.RefreshUI()
        end,
        function(it) GameTooltip:SetBagItem(it.bag, it.slot) end)

    frame.keepList:SetData(KeepEntries(), "Empty. Click an item above, or /asg keep <item>.",
        function(e)
            DB.keep[e.id] = nil
            ns.RefreshUI()
        end,
        function(e)
            if e.link then GameTooltip:SetHyperlink(e.link) else GameTooltip:SetItemByID(e.id) end
        end)

    frame.sellBtn:SetEnabled(ns.IsAtMerchant() and not ns.IsSelling() and #list > 0)
end

function ns.OpenUI()
    if not ns.DB then return end
    frame = frame or Build()
    frame:Show()
    frame:Raise()
end

function ns.ToggleUI()
    if not ns.DB then return end
    frame = frame or Build()
    if frame:IsShown() then frame:Hide() else ns.OpenUI() end
end

-- Addon compartment (the addon button by the minimap).
function AutoSellGear_OnAddonCompartmentClick()
    ns.ToggleUI()
end

-- Keep the window up to date while it is open.
local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local pending = false
ev:SetScript("OnEvent", function()
    if pending or not (frame and frame:IsShown()) then return end
    pending = true
    C_Timer.After(0.1, function() pending = false; ns.RefreshUI() end)
end)

-- Entry in Esc > Options > AddOns that opens the window.
if Settings and Settings.RegisterCanvasLayoutCategory then
    local panel = CreateFrame("Frame")
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("AutoSellGear")
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(200, 26)
    b:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
    b:SetText("Open AutoSellGear options")
    b:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        frame = frame or Build()
        frame:Show()
    end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, "AutoSellGear")
    Settings.RegisterAddOnCategory(category)
end
