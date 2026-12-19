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

function Core.Emit(message, ...)
    for _, handler in ipairs(onMessage[message] or {}) do handler(...) end
end

frame:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(onEvent[event]) do handler(...) end
end)

Core.OnEvent("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    Core.LoadDatabase()
    Core.Emit("READY")
end)
