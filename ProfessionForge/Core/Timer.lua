local _, PF = ...
local Core = PF.Core

-- The only OnUpdate in the addon. The frame is hidden while nothing is scheduled or animating, so idle cost is zero.
local frame, jobs, frames = CreateFrame("Frame"), {}, {}
local curFn, curElapsed
local function runFrame() curFn(curElapsed) end
local function runJob() curFn() end
frame:Hide()
frame:SetScript("OnUpdate", function(self, elapsed)
    local testMode = _G["PF_UNDER_TEST"] ~= nil
    local err = not testMode and geterrorhandler() or nil
    curElapsed = elapsed
    for _, run in pairs(frames) do
        if testMode then
            run(elapsed)
        else
            curFn = run
            xpcall(runFrame, err)
        end
    end
    local now = GetTime()
    for i = #jobs, 1, -1 do
        if jobs[i].at <= now then
            local job = table.remove(jobs, i)
            if testMode then
                job.run()
            else
                curFn = job.run
                xpcall(runJob, err)
            end
        end
    end
    if #jobs == 0 and not next(frames) then self:Hide() end
end)

function Core.After(seconds, run)
    table.insert(jobs, { at = GetTime() + seconds, run = run })
    frame:Show()
end

-- Per-frame callback (e.g. 60+ FPS bar animation) with zero table allocations per frame.
function Core.OnFrame(key, run)
    frames[key] = run
    frame:Show()
end

function Core.StopFrame(key)
    frames[key] = nil
    if #jobs == 0 and not next(frames) then frame:Hide() end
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
