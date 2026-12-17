-- luacheck config for WoW addons (Lua 5.1). Run from the repo root: luacheck HolyPaladinAssist
std = "lua51"
max_line_length = false
unused_args = false
ignore = {
    "211/ADDON", -- the addon name from `local ADDON, ns = ...` is often unused
    "212/self",
}

globals = {
    -- set by the addons
    "HolyPaladinAssistDB",
    "SlashCmdList",
    "SLASH_HOLYPALADINASSIST1",
    "SLASH_HOLYPALADINASSIST2",
    "AutoSellGearDB",
    "SLASH_AUTOSELLGEAR1",
    "SLASH_AUTOSELLGEAR2",
    "AutoSellGear_OnAddonCompartmentClick",
}

read_globals = {
    -- Lua helpers WoW adds
    "wipe", "tinsert", "tremove", "strsplit", "strtrim", "format",
    -- frames and UI
    "CreateFrame", "UIParent", "GameTooltip", "GameTooltip_Hide", "UISpecialFrames",
    "AddonCompartmentFrame", "PlaySound", "SOUNDKIT",
    -- namespaces
    "C_Spell", "C_SpellBook", "C_SpecializationInfo", "C_Timer", "C_UnitAuras",
    -- functions
    "GetTime", "InCombatLockdown", "UnitClass", "GetSpecialization", "GetSpecializationInfo",
    "IsPlayerSpell", "IsSpellKnown", "FindSpellOverrideByID", "GetSpellTexture", "GetSpellInfo",
    "GetSpellCooldown", "GetSpellCharges", "issecretvalue",
    -- AutoSellGear
    "C_Container", "C_Item", "C_Bank", "C_TooltipInfo", "C_Timer", "Enum", "ItemLocation",
    "BACKPACK_CONTAINER", "NUM_BAG_SLOTS", "GetMoneyString", "IsShiftKeyDown",
    "ITEM_QUALITY_COLORS", "Settings", "SettingsPanel", "HideUIPanel",
}
