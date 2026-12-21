local _, PF = ...
local UI, L, Locales = PF.UI, PF.L, PF.Locales
local C = UI.colors
local Queue = PF.Game.Queue

-- Words for PF.Game.Queue.Reason(); an error of the game comes with its own text.
local function reasonText(reason)
    if type(reason) == "table" then return reason.text end
    if reason == "target" then return L["Choose an item to enchant"] end
    if reason == "silent" then return L["The game did not answer. Try again."] end
    if reason == "absent" then return L["The game does not list this recipe. Open the profession again."] end
    return reason == "stopped" and L["Stopped"] or L["Interrupted"]
end

-- Text and color of what is being crafted now or why nothing is; nil when there is nothing to say.
-- byHand: for the "Create" button, otherwise for the queue. fs: the text it goes to; the name of a recipe takes
-- the first line and is cut when it is long, the count and the time stand whole on the second.
function UI.CraftStatus(byHand, fs)
    local batch = Queue.Batch()
    if Queue.IsCrafting() and batch.byHand == byHand then
        local left = L["%d left"]:format(batch.left)
        local seconds = batch.finish and math.ceil(batch.finish - GetTime()) or 0
        if seconds > 0 then left = left .. ", " .. SecondsToTime(seconds) end
        return UI.FitName(fs, fs:GetWidth(), L["Crafting: %s"], (Locales.Name("recipes", batch.recipe))) .. "\n" .. left, C.enough
    end
    local reason = Queue.Reason(byHand)
    if reason then return reasonText(reason), reason == "target" and C.title or C.short end
end
