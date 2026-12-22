-- luacheck config. Run: luacheck .
std = "lua51"
max_line_length = 140
codes = true
exclude_files = { "Libs/", ".release/" }
ignore = {
    "212/self", -- unused self in methods
    "212/_.*",  -- unused arguments starting with _
}

-- Globals the addon defines (keep this list short: one global namespace + WoW-required names)
globals = {
    "Spitlist", "SpitlistDB", "SpitlistCharDB",
    "SLASH_SPITLIST1", "SLASH_SPITLIST2",
    "Spitlist_OnAddonCompartmentClick", "Spitlist_OnAddonCompartmentEnter", "Spitlist_OnAddonCompartmentLeave",
    "SlashCmdList", "StaticPopupDialogs", "UISpecialFrames",
}

-- WoW API and FrameXML used by the addon
read_globals = {
    "ACCEPT", "CANCEL", "YES", "NO",
    "C_AddOns", "C_ChatInfo", "C_NamePlate", "C_ClassColor", "C_EncodingUtil", "C_EventUtils", "C_GuildInfo", "C_Timer",
    "ChatTypeInfo", "CreateColor", "CreateDataProvider", "CreateFrame", "CreateScrollBoxListLinearView",
    "date", "DEFAULT_CHAT_FRAME", "DoEmote", "Enum",
    "FocusFrame", "GameTooltip", "GameTooltip_Hide", "geterrorhandler",
    "GetBuildInfo", "GetGuildInfo", "GetGuildRosterInfo", "GetNormalizedRealmName", "GetNumGroupMembers",
    "GetNumGuildMembers", "GetNumSubgroupMembers", "GetPlayerInfoByGUID", "GetRealmName",
    "GetRealZoneText", "GetServerTime", "GetTime",
    "IsInGroup", "IsInGuild", "IsInRaid", "IsTrialAccount", "IsVeteranTrialAccount", "issecretvalue",
    "LibStub", "Menu", "MenuUtil", "PlaySound", "RaidNotice_AddMessage", "RaidWarningFrame",
    "ScrollBoxConstants", "ScrollUtil", "Settings", "SOUNDKIT", "StaticPopup_Hide", "StaticPopup_Show",
    "TargetFrame", "tinsert", "TooltipDataProcessor", "UIParent",
    "UnitClass", "UnitExists", "UnitFullName", "UnitGUID", "UnitIsPlayer", "UnitIsUnit", "UnitName",
}

files["tests/"] = {
    std = "+busted",
    globals = { "assert", "describe", "it", "before_each" },
}
