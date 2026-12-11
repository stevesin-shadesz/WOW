-- DPSChat: sends MaxDPS's chat messages to the chat tab named below.
local TAB_NAME = "DPS"

local function target()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local name = GetChatWindowInfo(i)
        if name and name:lower() == TAB_NAME:lower() then
            return _G["ChatFrame" .. i]
        end
    end
    return DEFAULT_CHAT_FRAME
end

local function install()
    local M = _G.MaxDps
    if not M or M.DPSChatInstalled then return end
    M.DPSChatInstalled = true

    M.DefaultPrint = function(_, ...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        target():AddMessage("|cff33ff99MaxDps|r: " .. table.concat(parts, " "))
    end

    -- Same filtering as MaxDPS's "Chat Message Level" option, then send to the tab.
    M.Print = function(self, message, level)
        level = level or "info"
        local mode = self.db and self.db.global and self.db.global.disabledInfo
        if mode == "none" then return end
        if mode == "error" and level ~= "error" then return end
        if mode == "info" and level ~= "info" then return end
        if mode == "errorinfo" and level ~= "error" and level ~= "info" then return end
        self:DefaultPrint(message)
    end
end

install()
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", install)
