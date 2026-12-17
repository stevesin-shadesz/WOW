-- AutoSellGear: sells equippable gear below a configurable item level when a vendor opens.
local ADDON, ns = ...

local DEFAULTS = {
    enabled     = true,
    threshold   = 311,   -- sell gear with item level strictly BELOW this
    maxQuality  = 4,     -- highest quality to sell (0 Poor .. 4 Epic); legendary+ is never sold
    sellBoE      = false, -- also sell Bind-on-Equip gear (tradeable, not yet bound)
    boeThreshold = 311,   -- sell BoE gear BELOW this
    sellWarbound = false, -- also sell Warbound gear (account-bound, or warbound until equipped)
    warboundThreshold = 311, -- sell Warbound gear BELOW this
    verbose     = true,  -- print each item sold
    keep        = {},    -- [itemID] = true, never sold
}

local DB
local PREFIX = "|cff33ff99AutoSellGear|r: "
local SELL_INTERVAL = 0.2 -- seconds between sales, so the server keeps up

local CLASS_WEAPON = Enum.ItemClass.Weapon
local CLASS_ARMOR  = Enum.ItemClass.Armor
local ARMOR_COSMETIC = Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cosmetic or 5
local WEAPON_FISHING = Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole or 20

-- Equip slots that are never treated as "gear" to sell.
local SKIP_EQUIPLOC = {
    [""] = true,
    INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BODY = true,            -- shirts
    INVTYPE_TABARD = true,
    INVTYPE_BAG = true,
    INVTYPE_QUIVER = true,
    INVTYPE_PROFESSION_TOOL = true,
    INVTYPE_PROFESSION_GEAR = true,
}

local function Print(msg)
    print(PREFIX .. msg)
end

-- Tooltip lines that mark account-wide (warbound) binding; used if the API checks are missing.
local WARBOUND_LINES = {}
for _, k in ipairs({ "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND", "ITEM_ACCOUNTBOUND_UNTIL_EQUIP",
                     "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT", "ITEM_BIND_TO_ACCOUNT_UNTIL_EQUIP" }) do
    if _G[k] then WARBOUND_LINES[_G[k]] = true end
end

local function TooltipSaysWarbound(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
    local data = C_TooltipInfo.GetBagItem(bag, slot)
    for _, line in ipairs(data and data.lines or {}) do
        if line.leftText and WARBOUND_LINES[line.leftText] then return true end
    end
    return false
end

-- Returns "soulbound", "boe" or "warbound".
local function BindKind(bag, slot, info, loc)
    -- Warbound until equipped: not bound yet, but only tradeable within your warband.
    if C_Item.IsBoundToAccountUntilEquip then
        local ok, wue = pcall(C_Item.IsBoundToAccountUntilEquip, loc)
        if ok and wue then return "warbound" end
    end
    if not info.isBound then
        if not C_Item.IsBoundToAccountUntilEquip and TooltipSaysWarbound(bag, slot) then return "warbound" end
        return "boe"
    end
    -- Bound: account-bound (warbound) items may go in the Warband bank, soulbound ones may not.
    if C_Bank and C_Bank.IsItemAllowedInBankType and Enum.BankType and Enum.BankType.Account then
        local ok, allowed = pcall(C_Bank.IsItemAllowedInBankType, Enum.BankType.Account, loc)
        if ok then return allowed and "warbound" or "soulbound" end
    end
    return TooltipSaysWarbound(bag, slot) and "warbound" or "soulbound"
end

local function ItemIDFromLink(link)
    return link and tonumber(link:match("item:(%d+)"))
end

-- Returns itemLevel, sellPrice if the item in (bag, slot) should be sold; nil otherwise.
local function ShouldSell(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or not info.hyperlink or info.isLocked or info.hasNoValue then return end
    if DB.keep[info.itemID] then return end

    local quality = info.quality
    if not quality or quality > DB.maxQuality or quality > Enum.ItemQuality.Epic then return end

    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(info.itemID)
    if classID ~= CLASS_WEAPON and classID ~= CLASS_ARMOR then return end
    if SKIP_EQUIPLOC[equipLoc or ""] then return end
    if classID == CLASS_ARMOR and subclassID == ARMOR_COSMETIC then return end
    if classID == CLASS_WEAPON and subclassID == WEAPON_FISHING then return end

    -- Never sell anything saved in an equipment set.
    if C_Container.GetContainerItemEquipmentSetInfo then
        local inSet = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
        if inSet then return end
    end

    local sellPrice = select(11, C_Item.GetItemInfo(info.hyperlink))
    if not sellPrice or sellPrice <= 0 then return end

    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if not loc:IsValid() then return end

    local kind = BindKind(bag, slot, info, loc)
    local cutoff
    if kind == "soulbound" then cutoff = DB.threshold
    elseif kind == "boe" then cutoff = DB.sellBoE and DB.boeThreshold
    else cutoff = DB.sellWarbound and DB.warboundThreshold end
    if not cutoff then return end

    local ilvl = C_Item.GetCurrentItemLevel(loc)
    if not ilvl or ilvl <= 0 or ilvl >= cutoff then return end

    return ilvl, sellPrice * (info.stackCount or 1), info.hyperlink, info.iconFileID, info.itemID, kind
end

local function ScanBags()
    local list = {}
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local ilvl, price, link, icon, itemID, kind = ShouldSell(bag, slot)
            if ilvl then
                list[#list + 1] = { bag = bag, slot = slot, ilvl = ilvl, price = price,
                                    link = link, icon = icon, itemID = itemID, kind = kind }
            end
        end
    end
    return list
end

-- Selling ---------------------------------------------------------------

local atMerchant = false
local ticker
local queue, sold, earned

local function StopSelling(reason)
    if ticker then ticker:Cancel(); ticker = nil end
    if sold and sold > 0 then
        Print(("Sold %d item(s) for %s.%s"):format(sold, GetMoneyString(earned, true), reason and (" " .. reason) or ""))
        if sold > 12 then
            Print("Note: only the last 12 sales can be bought back.")
        end
    end
    queue, sold, earned = nil, 0, 0
    if ns.RefreshUI then ns.RefreshUI() end
end

local function SellNext()
    if not atMerchant then return StopSelling("(vendor closed)") end
    local item = table.remove(queue, 1)
    if not item then return StopSelling() end

    -- Re-check the slot still holds the same item and still qualifies.
    local ilvl, price, link = ShouldSell(item.bag, item.slot)
    if ilvl and link == item.link then
        C_Container.UseContainerItem(item.bag, item.slot)
        sold = sold + 1
        earned = earned + price
        if DB.verbose then
            Print(("Sold %s (ilvl %d) for %s"):format(link, ilvl, GetMoneyString(price, true)))
        end
    end
    if #queue == 0 then StopSelling() end
end

local function StartSelling()
    if ticker then return end
    local list = ScanBags()
    if #list == 0 then return end
    queue, sold, earned = list, 0, 0
    ticker = C_Timer.NewTicker(SELL_INTERVAL, SellNext)
end

-- Events ----------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("MERCHANT_SHOW")
f:RegisterEvent("MERCHANT_CLOSED")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        AutoSellGearDB = AutoSellGearDB or {}
        DB = AutoSellGearDB
        for k, v in pairs(DEFAULTS) do
            if DB[k] == nil then DB[k] = type(v) == "table" and {} or v end
        end
        ns.DB = DB
        f:UnregisterEvent("ADDON_LOADED")
    elseif event == "MERCHANT_SHOW" then
        atMerchant = true
        if DB.enabled and not IsShiftKeyDown() then
            -- Small delay so bag/item data is ready.
            C_Timer.After(0.3, function() if atMerchant then StartSelling() end end)
        end
    elseif event == "MERCHANT_CLOSED" then
        atMerchant = false
        if ticker then StopSelling("(vendor closed)") end
    end
end)

-- Slash commands --------------------------------------------------------

local QUALITY_NAMES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic" }

local function Status()
    Print(("%s | soulbound below ilvl %d | BoE: %s | Warbound: %s | up to %s quality"):format(
        DB.enabled and "|cff00ff00ON|r" or "|cffff0000OFF|r", DB.threshold,
        DB.sellBoE and ("below " .. DB.boeThreshold) or "kept",
        DB.sellWarbound and ("below " .. DB.warboundThreshold) or "kept",
        QUALITY_NAMES[DB.maxQuality] or DB.maxQuality))
end

local function OnOff(v)
    return v and "|cff00ff00ON|r" or "|cffff0000OFF|r"
end

-- Every setting, one per line.
local function ShowSettings()
    Print("Settings:")
    print("  Auto-sell at vendor: " .. OnOff(DB.enabled))
    print(("  Soulbound gear: sold below ilvl %d"):format(DB.threshold))
    print(("  BoE gear: %s%s"):format(OnOff(DB.sellBoE),
        DB.sellBoE and (" - sold below ilvl " .. DB.boeThreshold) or ""))
    print(("  Warbound gear: %s%s"):format(OnOff(DB.sellWarbound),
        DB.sellWarbound and (" - sold below ilvl " .. DB.warboundThreshold) or ""))
    print("  Highest quality sold: " .. (QUALITY_NAMES[DB.maxQuality] or DB.maxQuality))
    print("  Per-item chat messages: " .. OnOff(DB.verbose))
    local n = 0
    for _ in pairs(DB.keep) do n = n + 1 end
    print(("  Keep list: %d item(s)"):format(n))
end

local function Help()
    Status()
    print("  /asg                 - open or close the settings window")
    print("  /asg settings        - open the settings window (also /asg config, /asg options)")
    print("  /asg toggle          - turn auto-selling on/off and show the new state")
    print("  /asg status          - show all settings and whether each is on or off")
    print("  /asg on | off        - enable or disable auto-selling")
    print("  /asg ilvl <n>        - sell soulbound gear below item level n")
    print("  /asg quality <0-4>   - highest quality to sell (0 Poor, 2 Uncommon, 3 Rare, 4 Epic)")
    print("  /asg boe             - toggle selling Bind-on-Equip gear")
    print("  /asg boeilvl <n>     - sell BoE gear below item level n")
    print("  /asg warbound        - toggle selling Warbound gear")
    print("  /asg warilvl <n>     - sell Warbound gear below item level n")
    print("  /asg list            - preview what would be sold")
    print("  /asg sell            - sell now (while at a vendor)")
    print("  /asg keep <item>     - never sell this item (shift-click it into chat)")
    print("  /asg unkeep <item>   - remove an item from the keep list")
    print("  /asg verbose         - toggle per-item messages")
    print("  Hold Shift while opening a vendor to skip auto-selling once.")
end

SLASH_AUTOSELLGEAR1 = "/asg"
SLASH_AUTOSELLGEAR2 = "/autosellgear"
SlashCmdList.AUTOSELLGEAR = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" then
        ns.ToggleUI()
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        ns.OpenUI()
    elseif cmd == "help" then
        Help()
    elseif cmd == "toggle" then
        DB.enabled = not DB.enabled
        Print("Auto-selling is now " .. OnOff(DB.enabled) .. ".")
    elseif cmd == "status" then
        ShowSettings()
    elseif cmd == "on" or cmd == "off" then
        DB.enabled = (cmd == "on"); Status()
    elseif cmd == "ilvl" or cmd == "threshold" then
        local n = tonumber(rest)
        if n and n > 0 then DB.threshold = math.floor(n); Status()
        else Print("Usage: /asg ilvl <number>") end
    elseif cmd == "quality" then
        local q = tonumber(rest)
        if q and q >= 0 and q <= 4 then DB.maxQuality = math.floor(q); Status()
        else Print("Usage: /asg quality <0-4>") end
    elseif cmd == "boeilvl" then
        local n = tonumber(rest)
        if n and n > 0 then DB.boeThreshold = math.floor(n); Status()
        else Print("Usage: /asg boeilvl <number>") end
    elseif cmd == "warilvl" or cmd == "warboundilvl" then
        local n = tonumber(rest)
        if n and n > 0 then DB.warboundThreshold = math.floor(n); Status()
        else Print("Usage: /asg warilvl <number>") end
    elseif cmd == "warbound" then
        DB.sellWarbound = not DB.sellWarbound; Status()
    elseif cmd == "boe" then
        DB.sellBoE = not DB.sellBoE; Status()
    elseif cmd == "verbose" then
        DB.verbose = not DB.verbose
        Print("Per-item messages " .. (DB.verbose and "on." or "off."))
    elseif cmd == "list" then
        local list, total = ScanBags(), 0
        if #list == 0 then return Print("Nothing to sell.") end
        for _, it in ipairs(list) do
            total = total + it.price
            print(("  %s (ilvl %d, %s) - %s"):format(it.link, it.ilvl, it.kind, GetMoneyString(it.price, true)))
        end
        Print(("%d item(s), %s total."):format(#list, GetMoneyString(total, true)))
    elseif cmd == "sell" then
        if atMerchant then StartSelling() else Print("Open a vendor first.") end
    elseif cmd == "keep" or cmd == "unkeep" then
        local id = ItemIDFromLink(rest) or tonumber(rest)
        if not id then return Print("Usage: /asg " .. cmd .. " <shift-click item>") end
        DB.keep[id] = (cmd == "keep") and (rest:find("|Hitem:") and rest or true) or nil
        Print((cmd == "keep" and "Will never sell " or "Removed from keep list: ") .. (rest ~= "" and rest or id))
    else
        Help()
    end
    if ns.RefreshUI then ns.RefreshUI() end
end

-- Shared with UI.lua ------------------------------------------------------
ns.ScanBags = ScanBags
ns.StartSelling = StartSelling
ns.Status = Status
ns.IsAtMerchant = function() return atMerchant end
ns.IsSelling = function() return ticker ~= nil end
