-- Imitation of the 3.3.5a client for offline tests: only what the addon calls.
PF_UNDER_TEST = {}
unpack = table.unpack
function wipe(t) for k in pairs(t) do t[k] = nil end return t end

local locale
function SetClientLocale(name) locale = name end
function GetLocale() return locale end

Client = { now = 0, bags = {}, bank = {}, cached = {}, learned = {}, trade = nil, calls = {}, frames = {}, tooltip = {} }

local Widget = {}
Widget.__index = function(_, key)
    -- Any other method (SetPoint, SetTexture, ...) has no result the addon reads.
    return Widget[key] or (type(key) == "string" and key:match("^[A-Z]") and function() end) or nil
end
local function new(kind, parent)
    local w = setmetatable({ kind = kind, parent = parent, scripts = {}, events = {}, shown = true }, Widget)
    table.insert(Client.frames, w)
    return w
end
function CreateFrame(kind, name, parent)
    local f = new(kind, parent)
    if name then _G[name] = f end
    return f
end
function Widget:CreateTexture() return new("Texture", self) end
function Widget:CreateFontString() return new("FontString", self) end
function Widget:SetHighlightTexture() self.highlight = new("Texture", self) end
function Widget:GetHighlightTexture() return self.highlight end
function Widget:SetThumbTexture() self.thumb = new("Texture", self) end
function Widget:GetThumbTexture() return self.thumb end
function Widget:SetScript(event, handler) self.scripts[event] = handler end
function Widget:RegisterEvent(event) self.events[event] = true end
function Widget:Show() self.shown = true end
function Widget:UnregisterEvent(event) self.events[event] = nil end
function Widget:Enable() self.disabled = false end
function Widget:Disable() self.disabled = true end
function Widget:Hide()
    if not self.shown then return end
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Widget:IsShown() return self.shown end
function Widget:IsVisible()
    local w = self
    while w do
        if not w.shown then return false end
        w = w.parent
    end
    return true
end
function Widget:GetWidth() return self.width or 1365 end
function Widget:SetHeight(height) self.height = height end
function Widget:GetHeight() return self.height or 436 end
function Widget:SetText(text)
    self.text = text or ""
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function Widget:GetText() return self.text or "" end
function Widget:SetMinMaxValues(min, max)
    self.min, self.max = min, max
    self:SetValue(self.value or min)
end
function Widget:SetValue(value)
    value = math.max(self.min or 0, math.min(self.max or 0, value))
    if value == self.value then return end
    self.value = value
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, value) end
end
function Widget:GetValue() return self.value or 0 end
function Widget:SetOwner() Client.tooltip = {} end
function Widget:SetHyperlink(link) Client.tooltip.link = link end

UIParent, GameTooltip = new("Frame"), new("GameTooltip")
GameTooltip.scripts = {}
GameFontHighlightSmall, UISpecialFrames, SlashCmdList = {}, {}, {}

function Client.Fire(event, ...)
    for _, f in ipairs(Client.frames) do
        if f.events[event] then f.scripts.OnEvent(f, event, ...) end
    end
end
function Client.Wait(seconds)
    Client.now = Client.now + seconds
    for _, f in ipairs(Client.frames) do
        if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end
    end
end
-- Texts on visible widgets, for checks of what the player sees.
function Client.Visible(text)
    for _, f in ipairs(Client.frames) do
        local shown, w = f.text == text, f
        while shown and w do shown, w = w.shown, w.parent end
        if shown then return f end
    end
    return nil
end

function GetTime() return Client.now end
function SecondsToTime(seconds) return math.floor(seconds / 3600) .. " h" end
function GetItemInfo(item) return Client.cached[item] end
function GetItemCount(item, withBank) return (Client.bags[item] or 0) + (withBank and Client.bank[item] or 0) end
function GetSpellInfo(spell) return type(spell) == "number" and "spell" .. spell or Client.learned[spell] end

-- Client.trade = { rank, max, linked, recipes = { spell or "header", ... } }
-- The standard window is loaded on demand, and closing it ends the session, as in the real client.
UIParent:RegisterEvent("TRADE_SKILL_SHOW")
UIParent.scripts.OnEvent = function() TradeSkillFrame_LoadUI(); TradeSkillFrame_Show() end
function TradeSkillFrame_LoadUI()
    if TradeSkillFrame then return end
    TradeSkillFrame = new("Frame", UIParent)
    TradeSkillFrame.shown = false
    TradeSkillFrame.scripts.OnHide = function() CloseTradeSkill() end
end
function TradeSkillFrame_Show() TradeSkillFrame.shown = true end
local function record(name) return function(...) table.insert(Client.calls, table.concat({ name, ... }, " ")) end end
DoTradeSkill, CastSpellByName, StopTradeSkillRepeat = record("craft"), record("cast"), record("stop")
function UnitCastingInfo() return "name", "", "name", "", 0, 2000 end
function CloseTradeSkill()
    table.insert(Client.calls, "close")
    Client.now = Client.now + 1
    Client.Fire("TRADE_SKILL_CLOSE")
end
local function nothing() end
SetTradeSkillItemNameFilter, SetTradeSkillItemLevelFilter, SetTradeSkillSubClassFilter = nothing, nothing, nothing
SetTradeSkillInvSlotFilter, TradeSkillOnlyShowMakeable = nothing, nothing
function ExpandTradeSkillSubClass() Client.trade.recipes = Client.trade.all or Client.trade.recipes end
function GetTradeskillRepeatCount() return Client.repeats end
function IsTradeSkillLinked() return Client.trade.linked end
function GetNumTradeSkills() return #Client.trade.recipes end
function GetTradeSkillLine() return "name", Client.trade.rank, Client.trade.max end
function GetTradeSkillRecipeLink(i)
    local id = Client.trade.recipes[i]
    return id ~= "header" and "|cffffd000|Henchant:" .. id .. "|h[name]|h|r" or nil
end
