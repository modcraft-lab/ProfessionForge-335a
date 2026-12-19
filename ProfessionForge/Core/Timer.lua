local _, PF = ...
local Core = PF.Core

-- The only OnUpdate in the addon. The frame is hidden while nothing is scheduled, so idle cost is zero.
local frame, jobs = CreateFrame("Frame"), {}
frame:Hide()
frame:SetScript("OnUpdate", function(self)
    local now = GetTime()
    for i = #jobs, 1, -1 do
        if jobs[i].at <= now then table.remove(jobs, i).run() end
    end
    if #jobs == 0 then self:Hide() end
end)

function Core.After(seconds, run)
    table.insert(jobs, { at = GetTime() + seconds, run = run })
    frame:Show()
end

-- Runs once after a burst of calls with the same key.
local pending = {}
function Core.Debounce(key, seconds, run)
    if pending[key] then return end
    pending[key] = true
    Core.After(seconds, function()
        pending[key] = nil
        run()
    end)
end
