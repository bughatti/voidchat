----------------------------------------------------------------------
-- VoidChat Combat Log tab (the user, 2026-12-04: "i use to have a combatlog, or everything that happened to me log
-- and in voidchat it doesnt seem to exist, the default blizz chat did").
--
-- How Blizzard's own Combat Log tab works on WoW Forever (Blizzard_CombatLog, Mainline family, client 1.60.1):
--   * the game formats the lines itself (the "Self" filter by default: what you did and what happened to you) and
--     sends them to Blizzard's CombatLogDriverFrame, which writes them into ChatFrame2 (AddMessage for new lines,
--     BackFillMessage for older ones when it fills the window again, Clear before that);
--   * it only does that while C_CombatLog.SetFilteredEventsEnabled is on, and Blizzard turns it on only while
--     ChatFrame2 is on screen (its OnShow / OnHide). VoidChat hides Blizzard's chat windows, so it stayed off.
-- So: while VoidChat's Combat Log tab is the open tab, it turns the feed on and asks the game to fill it again
-- (C_CombatLog.RefilterEntries: the recent history comes back, the way Blizzard's tab does when you click it), and
-- reads what lands in ChatFrame2. Another tab open: back to what Blizzard wants (on only if its window shows).
-- No combat log events are read by VoidChat: only Blizzard's finished lines (CLEU is never touched).
-- The lines live in their own list (ns.combat): a busy fight never pushes your chat out. Session only.
----------------------------------------------------------------------
local _, ns = ...

local MAX = 1000
ns.combat = {}
local on = false
local hooked = false

local function add(text, r, g, b, older)
    if not on or type(text) == "nil" then return end
    if ns.Secret(r) or ns.Secret(g) or ns.Secret(b) then r, g, b = 1, 1, 1 end
    -- a refilled (older) line has no time of its own here: no stamp rather than a wrong one (Codex Sol 12-04)
    local line = { text = text, r = tonumber(r) or 1, g = tonumber(g) or 1, b = tonumber(b) or 1,
        t = (not older) and time() or nil, secret = ns.Secret(text), kind = "combat" }
    local C = ns.combat
    if older then
        if #C >= MAX then return end          -- the list is full of newer lines already
        table.insert(C, 1, line)
    else
        C[#C + 1] = line
        if #C > MAX then table.remove(C, 1) end
    end
    if ns.CombatLineAdded then ns.CombatLineAdded(older, line) end
end

local function hook()
    local f = _G.ChatFrame2
    if hooked or type(f) ~= "table" or type(f.AddMessage) ~= "function" then return end
    hooked = true
    hooksecurefunc(f, "AddMessage", function(_, text, r, g, b) add(text, r, g, b, false) end)
    if type(f.BackFillMessage) == "function" then
        hooksecurefunc(f, "BackFillMessage", function(_, text, r, g, b) add(text, r, g, b, true) end)
    end
    if type(f.Clear) == "function" then
        -- the game starts filling it again: start our list over too
        hooksecurefunc(f, "Clear", function() if on then wipe(ns.combat); if ns.CombatLineAdded then ns.CombatLineAdded() end end end)
    end
end
ns.CombatHook = hook

local function canFeed() return C_CombatLog and type(C_CombatLog.SetFilteredEventsEnabled) == "function" end

-- the Combat Log tab opened (true) or another tab (false)
function ns.CombatTabShown(show)
    show = show and true or false
    if show == on then return end
    hook()
    on = show
    if not canFeed() then return end
    if show then
        wipe(ns.combat)
        pcall(C_CombatLog.SetFilteredEventsEnabled, true)
        if type(C_CombatLog.RefilterEntries) == "function" then pcall(C_CombatLog.RefilterEntries) end
    else
        local cf = _G.ChatFrame2
        pcall(C_CombatLog.SetFilteredEventsEnabled, (cf and cf:IsVisible()) and true or false)
    end
end
function ns.CombatOn() return on end

-- after login (Blizzard_CombatLog loads at PLAYER_ENTERING_WORLD time): the tab may already be the open one
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(0, function()
        hook()
        local t = ns.ActiveTab and ns.ActiveTab()
        if t and t.combat then on = false; ns.CombatTabShown(true) end
    end)
end)
