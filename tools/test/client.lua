-- Imitation of the 3.3.5a client for offline tests: only what the addon calls.
PF_UNDER_TEST = {}
unpack = table.unpack
bit = { band = function(a, b) return a & b end }
function wipe(t) for k in pairs(t) do t[k] = nil end return t end

local locale
function SetClientLocale(name) locale = name end
function GetLocale() return locale end

Client = { now = 0, bags = {}, bank = {}, cached = {}, learned = {}, trade = nil, calls = {}, frames = {}, tooltip = { lines = {} } }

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
function CreateFrame(kind, name, parent, template)
    local f = new(kind, parent)
    if name then _G[name] = f end
    f.name, f.template, f.attributes = name, template, {}
    return f
end
function Widget:CreateTexture(_, layer)
    local region = new("Texture", self)
    region.layer = layer
    return region
end
function Widget:CreateFontString(_, layer, font)
    local region = new("FontString", self)
    region.layer, region.font = layer, font
    return region
end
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
function Widget:GetName() return type(self.name) == "string" and self.name or nil end
function Widget:IsVisible()
    local w = self
    while w do
        if not w.shown then return false end
        w = w.parent
    end
    return true
end
function Widget:GetFrameLevel() return self.level or 1 end
function Widget:SetFrameLevel(level) self.level = level end
function Widget:SetAttribute(key, value) self.attributes = self.attributes or {}; self.attributes[key] = value end
function Widget:GetAttribute(key) return self.attributes and self.attributes[key] end
function Widget:GetMinMaxValues() return self.min or 0, self.max or 0 end
function Widget:SetHeight(height) self.height = height end
function Widget:SetWidth(width) self.width = width end
function Widget:SetResizable(v) self.resizable = v end
function Widget:SetMinResize(w, h) self.minW, self.minH = w, h end
function Widget:SetMaxResize(w, h) self.maxW, self.maxH = w, h end
function Widget:StartSizing() end
function Widget:ClearAllPoints() self.points = {} end
-- SetPoint(point, [relative frame, [relative point,]] [x, y])
function Widget:SetPoint(point, relative, relativePoint, x, y)
    if type(relative) == "number" then relative, relativePoint, x, y = nil, nil, relative, relativePoint end
    if type(relativePoint) == "number" then relativePoint, x, y = nil, relativePoint, x end
    self.points = self.points or {}
    self.points[point] = { relative or self.parent or UIParent, relativePoint or point, x or 0, y or 0 }
end
function Widget:SetAllPoints()
    self:SetPoint("TOPLEFT")
    self:SetPoint("BOTTOMRIGHT")
end
function Widget:SetScrollChild(child)
    self.scrollChild = child
    child:ClearAllPoints()
    child:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self.vScroll or 0)
end
function Widget:SetVerticalScroll(v)
    self.vScroll = v or 0
    if self.scrollChild then self.scrollChild:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self.vScroll) end
end
function Widget:GetVerticalScroll() return self.vScroll or 0 end
function Widget:UpdateScrollChildRect() end

-- Position of a widget on a screen of 1365 x 768: left, bottom, right, top. Text sizes are estimates.
local function plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "  ")) end
local function textSize(w)
    local widest, lines = 0, 0
    for line in (plain(w.text or "") .. "\n"):gmatch("(.-)\n") do
        local width = utf8.len(line) * ((w.font or ""):find("Large") and 8.6 or 6.1)
        widest = math.max(widest, width)
        lines = lines + (w.width and math.max(1, math.ceil(width / w.width)) or 1)
    end
    return widest, lines * 13
end
local SIDES = { LEFT = 0, RIGHT = 1, TOP = 1, BOTTOM = 0 }
local function along(point, low, high)
    for name, at in pairs(SIDES) do if (name == low or name == high) and point:find(name, 1, true) then return at end end
    return 0.5
end
-- One axis of a widget; memo keeps every widget to one calculation per question.
local function span(w, low, high, memo)
    local across = low == "LEFT"
    if w == UIParent then return 0, across and 1365 or 768 end
    if memo[w] then return memo[w][1], memo[w][2] end
    local at = {}
    for point, p in pairs(w.points or {}) do
        local from, to = span(p[1], low, high, memo)
        at[along(point, low, high)] = from + (to - from) * along(p[2], low, high) + (across and p[3] or p[4])
    end
    local from, to = at[0], at[1]
    if not (from and to) then
        local textWidth, textHeight = textSize(w)
        local size = across and (w.width or textWidth) or not across and (w.height or textHeight)
        if from then to = from + size elseif to then from = to - size else
            from = (at[0.5] or 0) - size / 2
            to = from + size
        end
    end
    memo[w] = { from, to }
    return from, to
end
function Client.Rect(w)
    local left, right = span(w, "LEFT", "RIGHT", {})
    local bottom, top = span(w, "BOTTOM", "TOP", {})
    return left, bottom, right, top
end
function Widget:GetLeft() return (Client.Rect(self)) end
function Widget:GetBottom() return (select(2, Client.Rect(self))) end
function Widget:GetTop() return (select(4, Client.Rect(self))) end
function Widget:GetStringWidth() return (textSize(self)) end
function Widget:GetStringHeight() return (select(2, textSize(self))) end
function Widget:GetWidth()
    if self.width or not self.points then return self.width or 1365 end
    local left, right = span(self, "LEFT", "RIGHT", {})
    return right - left
end
function Widget:GetHeight()
    if self.height or not self.points then return self.height or 436 end
    local bottom, top = span(self, "BOTTOM", "TOP", {})
    return top - bottom
end

-- What tools/preview.mjs needs to draw the widget.
function Widget:SetTexture(file) self.texture = file end
function Widget:SetVertexColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Widget:SetTextColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Widget:SetStatusBarColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Widget:SetBackdropColor(r, g, b, a) self.back = { r, g, b, a or 1 } end
function Widget:SetBackdropBorderColor(r, g, b) self.border = { r, g, b, 1 } end
function Widget:SetJustifyH(side) self.justify = side end
function Widget:SetJustifyV(side) self.justifyV = side end
function Widget:GetFont() return "Fonts\\FRIZQT__.TTF", 11, "" end
function Widget:SetFont(font, size, flags) self.fontFile, self.fontSize, self.fontFlags = font, size, flags end
function Widget:SetShadowColor() end
function Widget:SetShadowOffset() end
function Widget:SetScale(scale) self.scale = scale end
function Widget:GetScale() return self.scale or 1 end
function Widget:GetEffectiveScale() return self.scale or 1 end
Client.mouse = 0
function GetCursorPosition() return Client.mouse, 0 end
function Widget:SetAlpha(alpha) self.alpha = alpha end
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
-- One field at a time has the keyboard; Client.focus is that field.
function Widget:HasFocus() return Client.focus == self end
function Widget:SetFocus()
    if Client.focus == self then return end
    if Client.focus then Client.focus:ClearFocus() end
    Client.focus = self
    if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
end
function Widget:ClearFocus()
    if Client.focus ~= self then return end
    Client.focus = nil
    if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function Widget:HookScript(name, f)
    local before = self.scripts[name]
    self.scripts[name] = function(...)
        if before then before(...) end
        f(...)
    end
end
function Widget:GetParent() return self.parent end
function Widget:SetOwner(owner) self.owner = owner; Client.tooltip = { lines = {} } end
function Widget:GetOwner() return self.owner end
function Widget:SetHyperlink(link) Client.tooltip.link = link end
function Widget:GetItem() return nil, Client.tooltip and Client.tooltip.link or nil end
function Widget:AddLine(text) if Client.tooltip.lines and text then table.insert(Client.tooltip.lines, text) end end
function Widget:AddDoubleLine(left, right)
    table.insert(Client.tooltip, left .. " = " .. right)
    if Client.tooltip.lines then table.insert(Client.tooltip.lines, tostring(left) .. "  " .. tostring(right)) end
end

UIParent, GameTooltip, WorldMapTooltip = new("Frame"), new("GameTooltip"), new("GameTooltip")
UIParent.width, UIParent.height = 1365, 768
GameTooltip.scripts, WorldMapTooltip.scripts = {}, {}
GameFontHighlightSmall, UISpecialFrames, SlashCmdList = {}, {}, {}
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
function geterrorhandler() return function(err) error(err) end end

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
function GetItemInfo(item)
    local name = Client.cached[item]
    if name then return name, "link", 1, 1, 1, "type", "subtype", 20 end
end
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
function GetTradeSkillInfo(i)
    local id = Client.trade.recipes[i]
    if id == "header" then return "Header", "header" end
    local info = Client.trade.info and Client.trade.info[id]
    return info and info.name or ("spell" .. id), info and info.kind or "optimal"
end
function GetTradeSkillNumMade(i)
    local id = Client.trade.recipes[i]
    local info = Client.trade.info and Client.trade.info[id]
    if info and info.made then return info.made[1], info.made[2] end
    return nil, nil
end
function GetTradeSkillNumReagents(i)
    local id = Client.trade.recipes[i]
    local info = Client.trade.info and Client.trade.info[id]
    return info and info.reagents and #info.reagents or 0
end
function GetTradeSkillReagentItemLink(i, j)
    local id = Client.trade.recipes[i]
    local info = Client.trade.info and Client.trade.info[id]
    local r = info and info.reagents and info.reagents[j]
    return r and ("|cffffffff|Hitem:" .. r[1] .. ":0|h[r]|h|r") or nil
end
function GetTradeSkillReagentInfo(i, j)
    local id = Client.trade.recipes[i]
    local info = Client.trade.info and Client.trade.info[id]
    local r = info and info.reagents and info.reagents[j]
    if r then return "r", "tex", r[2], 0 end
end
function GetTradeSkillCooldown(i)
    local id = Client.trade.recipes[i]
    return Client.trade.cooldowns and Client.trade.cooldowns[id] or nil
end
Client.trainer = nil
Client.mouseoverGuid = nil
function IsTradeskillTrainer() return Client.trainer ~= nil end
function GetNumTrainerServices() return Client.trainer and #Client.trainer.services or 0 end
function GetTrainerServiceInfo(i)
    local s = Client.trainer.services[i]
    return s.name, s.subtext, s.category or "available"
end
function GetTrainerServiceCost(i) return Client.trainer.services[i].cost or 0 end
function GetTrainerServiceSkillReq(i)
    local s = Client.trainer.services[i]
    return s.skillName, s.skill or 0
end
function GetTrainerServiceLevelReq(i) return Client.trainer.services[i].level or 0 end
function IsTrainerServiceSkillStep(i) return Client.trainer.services[i].step or false end
function UnitExists(unit)
    if unit == "npc" then return Client.trainer ~= nil end
    if unit == "mouseover" then return Client.mouseoverGuid ~= nil end
    return unit == "player"
end
function UnitIsPlayer(unit) return unit == "player" end
function UnitPlayerControlled(unit) return unit == "player" end
function UnitGUID(unit)
    if unit == "npc" then return Client.trainer and Client.trainer.guid or nil end
    if unit == "mouseover" then return Client.mouseoverGuid end
    return nil
end

MerchantFrame = new("Frame", UIParent)
MerchantFrame.width, MerchantFrame.height, MerchantFrame.page = 384, 512, 1
MerchantFrame:SetPoint("TOPLEFT", 0, -104)
MERCHANT_ITEMS_PER_PAGE = 10
for i = 1, 10 do
    local b = new("Button", MerchantFrame)
    b.width, b.height = 37, 37
    _G["MerchantItem" .. i .. "ItemButton"] = b
end
function MerchantFrame_UpdateMerchantInfo() end
function MerchantFrame_UpdateBuybackInfo() end
function hooksecurefunc(tbl, name, fn)
    if type(tbl) == "string" then
        local orig = _G[tbl]
        local hook = name
        _G[tbl] = function(...)
            local a, b, c = orig(...)
            hook(...)
            return a, b, c
        end
    else
        local orig = tbl[name]
        tbl[name] = function(...)
            local a, b, c = orig(...)
            fn(...)
            return a, b, c
        end
    end
end
ClassTrainerFrame = new("Frame", UIParent)
ClassTrainerFrame.width, ClassTrainerFrame.height = 384, 512
ClassTrainerFrame:SetPoint("TOPLEFT", 0, -104)
ClassTrainerFrame:Hide()
WorldMapFrame = new("Frame", UIParent)
WorldMapFrame.width, WorldMapFrame.height = 1024, 768
WorldMapFrame:Hide()
WorldMapDetailFrame = new("Frame", WorldMapFrame)
WorldMapDetailFrame.width, WorldMapDetailFrame.height = 1002, 668
WorldMapDetailFrame:SetPoint("TOPLEFT", 0, 0)
WORLDMAP_POI_FRAMELEVEL = 10
Client.mapFile, Client.mapFloor = nil, 0
function GetMapInfo() return Client.mapFile end
function GetCurrentMapDungeonLevel() return Client.mapFloor or 0 end
function ToggleFrame(f) if f:IsShown() then f:Hide() else f:Show() end end
-- Client.goods = { { item, price, bundle, available, otherCurrency }, ... }
Client.goods, Client.money = {}, 0
function GetMerchantNumItems() return #Client.goods end
function GetMerchantItemLink(i) return "|cffffffff|Hitem:" .. Client.goods[i][1] .. ":0|h[name]|h|r" end
function GetMerchantItemInfo(i)
    local g = Client.goods[i]
    local usable = 1
    if g[6] == false then usable = nil end
    return "name", "texture", g[2], g[3], g[4] or -1, usable, g[5]
end
function GetMerchantItemMaxStack() return 20 end
BuyMerchantItem = record("buy")

-- Client.shift and Client.ctrl are true while the key is held.
function IsShiftKeyDown() return Client.shift end
function IsControlKeyDown() return Client.ctrl end
-- Client.modifier = "CHATLINK" or "DRESSUP" while a key is held; Client.chatOpen when the chat has an edit box open.
function IsModifiedClick(kind) return Client.modifier == kind end
HandleModifiedItemClick, ChatFrame_OpenChat = record("item link"), record("open chat")
function ChatEdit_InsertLink(link)
    table.insert(Client.calls, "insert " .. tostring(link))
    return Client.chatOpen == true
end
function ChatEdit_GetActiveWindow() return Client.chatOpen end
function GetSpellLink(spell) return "spell:" .. spell end
function GetTradeSkillListLink()
    local line = Client.trade.line
    if line ~= 186 then return "trade:" .. line end -- Mining has no link in the client (SkillLine.dbc)
end
ITEM_QUALITY_COLORS = {}
for quality = 0, 7 do ITEM_QUALITY_COLORS[quality] = { hex = "|cff" .. quality .. quality .. "0000" } end
function GetMoney() return Client.money end
function GetCoinTextureString(copper) return copper .. "c" end

-- Client.slots[bag][slot] = { item, count } or false for an empty slot.
NUM_BAG_SLOTS, NUM_BANKBAGSLOTS, BANK_CONTAINER = 4, 7, -1
Client.slots, Client.bagFamily, Client.itemFamily = {}, {}, {}
function GetContainerNumSlots(bag) return Client.slots[bag] and #Client.slots[bag] or 0 end
function GetContainerNumFreeSlots(bag) return 1, Client.bagFamily[bag] or 0 end
function GetItemFamily(item) return Client.itemFamily[item] or 0 end
function GetContainerItemID(bag, slot) return Client.slots[bag][slot] and Client.slots[bag][slot][1] or nil end
function GetContainerItemInfo(bag, slot)
    local s = Client.slots[bag][slot]
    if s then return "texture", s[2] end
end
function CursorHasItem() return Client.cursor ~= nil end
function SplitContainerItem(bag, slot, count)
    local s = Client.slots[bag][slot]
    assert(not Client.cursor and count < s[2], "split")
    s[2], Client.cursor = s[2] - count, { s[1], count }
end
function PickupContainerItem(bag, slot)
    local s = Client.slots[bag][slot]
    if not Client.cursor then
        Client.cursor, Client.slots[bag][slot] = s, false
        return
    end
    assert(not s or s[1] == Client.cursor[1] and s[2] + Client.cursor[2] <= 20, "no room in the slot")
    Client.slots[bag][slot] = { Client.cursor[1], (s and s[2] or 0) + Client.cursor[2] }
    Client.cursor = nil
end

-- Visible widgets in drawing order, one per line, fields separated by tabs.
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
function Client.Draw()
    local children, out = {}, {}
    for _, w in ipairs(Client.frames) do
        if w.parent then
            children[w.parent] = children[w.parent] or {}
            table.insert(children[w.parent], w)
        end
    end
    local function rgba(c) return c and string.format("%.3f,%.3f,%.3f,%.3f", c[1], c[2], c[3], c[4]) or "" end
    local function draw(w, alpha)
        if not w.shown then return end
        alpha = alpha * (w.alpha or 1)
        local l, b, r, t = Client.Rect(w)
        local thumb
        if w.kind == "StatusBar" and w.max then r = l + (r - l) * (w.value or 0) / w.max end
        table.insert(out, table.concat({ w.kind, l, b, r, t, string.format("%.2f", alpha), rgba(w.color), rgba(w.back), rgba(w.border),
            w.texture or "", w.justify or "", w.justifyV or "", w.font or "", w.width and "wrap" or "", (tostring(w.text or ""):gsub("\n", "\\n")) }, "\t"))
        if w.kind == "Slider" and w.thumb.width and w.max and w.max > w.min then -- horizontal sliders set a thumb size
            local half, size = w.thumb.width / 2, w.thumb.height / 2
            local x, y = l + half + (r - l - 2 * half) * (w.value - w.min) / (w.max - w.min), (b + t) / 2
            thumb = { x - half, y - size, x + half, y + size }
        end
        local own = children[w] or {}
        for layer = 1, 4 do
            for _, c in ipairs(own) do if c.layer and LAYERS[c.layer] == layer then draw(c, alpha) end end
        end
        for _, c in ipairs(own) do if not c.layer and c.kind ~= "Texture" then draw(c, alpha) end end
        if thumb then
            table.insert(out, table.concat({ "Texture", thumb[1], thumb[2], thumb[3], thumb[4], string.format("%.2f", alpha),
                rgba(w.thumb.color), "", "", "WHITE8X8", "", "", "", "", "" }, "\t"))
        end
    end
    for _, w in ipairs(children[UIParent] or {}) do if w.name then draw(w, 1) end end
    return table.concat(out, "\n")
end

-- Client.letters = { { payment, { item, count }, ... }, ... }
ATTACHMENTS_MAX_RECEIVE, time, date = 16, function() return 1797000000 + math.floor(Client.now) end, os.date
Client.letters, Client.side, Client.completedQuests, Client.questLog = {}, "Horde", {}, {}
Client.race, Client.class = "BloodElf", "PALADIN"
Client.skills, Client.friends, Client.guild, Client.party, Client.raid, Client.addonMessages = {}, {}, {}, {}, {}, {}
function GetRealmName() return "Realm" end
function UnitName(unit)
    if unit == "npc" then return Client.trainer and Client.trainer.name end
    local pi = type(unit) == "string" and tonumber(unit:match("^party(%d+)$"))
    if pi then return Client.party[pi] and Client.party[pi].name end
    return Client.playerName or "Hero"
end
function UnitIsConnected(unit)
    local pi = type(unit) == "string" and tonumber(unit:match("^party(%d+)$"))
    if pi then return Client.party[pi] and Client.party[pi].online == true end
    return true
end
function GetNumSkillLines() return #Client.skills end
function GetSkillLineInfo(i)
    local s = Client.skills[i]
    if s then return s[1], s[2], s[3], s[4], 0, 0, s[5] end
end
function GetNumFriends() return #Client.friends end
function GetFriendInfo(i)
    local f = Client.friends[i]
    if f then return f[1], 80, "Mage", "Dalaran", f[2] end
end
Client.rosterCalls = { friends = 0, guild = 0 }
Client.rosterEcho, Client.checkWhispers = false, false
function ShowFriends()
    Client.rosterCalls.friends = Client.rosterCalls.friends + 1
    if Client.rosterEcho then Client.Fire("FRIENDLIST_UPDATE") end
end
function IsInGuild() return #Client.guild > 0 end
function GetNumGuildMembers() return #Client.guild end
function GetGuildRosterInfo(i)
    local g = Client.guild[i]
    if g then return g[1], "Member", 1, 80, "Mage", "Dalaran", "", "", g[2] end
end
function GuildRoster()
    Client.rosterCalls.guild = Client.rosterCalls.guild + 1
    if Client.rosterEcho then Client.Fire("GUILD_ROSTER_UPDATE") end
end
function GetNumPartyMembers() return #Client.party end
function GetNumRaidMembers() return #Client.raid end
function GetRaidRosterInfo(i)
    local r = Client.raid[i]
    if r then return r[1], 0, 1, 80, "Mage", "MAGE", "Dalaran", r[2] end
end
function SendAddonMessage(prefix, msg, channel, target)
    table.insert(Client.addonMessages, { prefix = prefix, msg = msg, channel = channel, target = target, at = Client.now })
    if Client.checkWhispers and channel == "WHISPER" and target then
        local online = false
        for _, f in ipairs(Client.friends) do if f[1] == target and f[2] then online = true end end
        for _, g in ipairs(Client.guild) do if g[1] == target and g[2] then online = true end end
        if not online then Client.Fire("CHAT_MSG_SYSTEM", ERR_CHAT_PLAYER_NOT_FOUND_S:format(target)) end
    end
end
function Client.SetCombat(active)
    if active then
        -- In real WoW 3.3.5a, PLAYER_REGEN_DISABLED fires right before InCombatLockdown() becomes true.
        Client.Fire("PLAYER_REGEN_DISABLED")
        Client.inCombat = true
    else
        Client.inCombat = false
        Client.Fire("PLAYER_REGEN_ENABLED")
    end
end
function UnitFactionGroup() return Client.side end
function UnitRace() return Client.race, Client.race end
function UnitClass() return Client.class, Client.class end
function QueryQuestsCompleted() end
function GetQuestsCompleted() return Client.completedQuests end
function GetNumQuestLogEntries() return #Client.questLog, #Client.questLog end
function GetQuestLogTitle(i)
    local qid = Client.questLog[i]
    if qid then return "Quest " .. qid, 60, nil, nil, nil, nil, nil, nil, qid end
end
function GetInboxNumItems() return #Client.letters, #Client.letters end
function GetInboxHeaderInfo(i) return "package", "stationery", "sender", "subject", 0, Client.letters[i][1], 30 end
function GetInboxItem(i, j) return "name", "texture", Client.letters[i][j + 1][2], 1, 1 end
function GetInboxItemLink(i, j)
    local attachment = Client.letters[i][j + 1]
    return attachment and "|cffffffff|Hitem:" .. attachment[1] .. ":0|h[name]|h|r"
end

-- Client.level, Client.standings = { [faction] = 1 hated ... 8 exalted }, Client.zone
Client.level, Client.standings, Client.zone, Client.inCombat = 80, {}, "", false
function UnitLevel() return Client.level end
function InCombatLockdown() return Client.inCombat == true end
function GetFactionInfoByID(faction)
    if Client.standings[faction] then return "faction", "", Client.standings[faction] end
end
function GetAchievementInfo(id) return id, "Achievement " .. id, 10, Client.achieved ~= nil and Client.achieved[id] == true end
function IsSpellKnown(spell) return Client.learned["spell" .. spell] ~= nil end
function GetRealZoneText() return Client.zone end
function GetItemQualityColor() return 0.2, 0.7, 1, "|cff33b2ff" end
for i, name in ipairs({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }) do
    _G["FACTION_STANDING_LABEL" .. i] = name
end
