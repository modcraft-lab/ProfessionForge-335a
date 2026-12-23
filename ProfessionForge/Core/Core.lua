local ADDON, PF = ...
PF.Core = {}
local Core = PF.Core

local frame = CreateFrame("Frame")
local onEvent, onMessage = {}, {}

local function add(map, key, handler)
    map[key] = map[key] or {}
    table.insert(map[key], handler)
end

-- Client events.
function Core.OnEvent(event, handler)
    if not onEvent[event] then frame:RegisterEvent(event) end
    add(onEvent, event, handler)
end

-- Messages between the addon's own modules. Game/ announces changes this way and never calls UI/.
function Core.On(message, handler) add(onMessage, message, handler) end

local function invoke(handler, a, b, c, d, e, f)
    if _G["PF_UNDER_TEST"] then
        handler(a, b, c, d, e, f)
        return
    end
    xpcall(function() handler(a, b, c, d, e, f) end, geterrorhandler())
end

function Core.Emit(message, a, b, c, d, e, f)
    for _, handler in ipairs(onMessage[message] or {}) do invoke(handler, a, b, c, d, e, f) end
end

frame:SetScript("OnEvent", function(_, event, a, b, c, d, e, f)
    for _, handler in ipairs(onEvent[event]) do invoke(handler, a, b, c, d, e, f) end
end)

Core.OnEvent("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    Core.LoadDatabase()
    Core.Emit("READY")
end)
