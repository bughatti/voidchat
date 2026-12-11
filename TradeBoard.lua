----------------------------------------------------------------------
-- VoidChat trade board window: services on the left (with counts and a bell to be told), the people who offer
-- or ask for them on the right, newest first. Search finds any post this session, filed or not.
--   click a person    = /w them (Blizzard's chat box with "/w Name ", you press Enter: never sent for you)
--   right-click       = whisper / "wrong service" (that word stops filing posts there) / forget / watch
-- The list holds still while the mouse is over it (it redraws when you move off), so a row doesn't jump away
-- under the cursor (LFG Bulletin Board's open "pause updates" request since 2021, research 2026-11-29).
----------------------------------------------------------------------
local _, ns = ...
local Trade = ns.Trade
local D = ns.TradeData

local A = { 0, 0.78, 1 }
local W_, H_, LEFT_W, ROW_H = 720, 440, 190, 20
local B = {}            -- the board's parts
local view = { group = nil, key = nil, offers = false, q = nil, scroll = 0 }
local pending = false

local function px()
    local s = UIParent and UIParent:GetEffectiveScale()
    if s and s > 0 and PixelUtil and PixelUtil.GetPixelToUIUnitFactor then return PixelUtil.GetPixelToUIUnitFactor() / s end
    return 1
end
local function box(f, bg, edge)
    f.bg = f.bg or f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 1)
    local p = px()
    f.edges = f.edges or {}
    for i, pts in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, p }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, p },
        { "TOPLEFT", "BOTTOMLEFT", p, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", p, 0 } }) do
        local t = f.edges[i] or f:CreateTexture(nil, "BORDER")
        f.edges[i] = t
        t:ClearAllPoints()
        t:SetPoint(pts[1]); t:SetPoint(pts[2])
        if pts[3] > 0 then t:SetWidth(pts[3]) else t:SetHeight(pts[4]) end
        t:SetColorTexture(edge[1], edge[2], edge[3], edge[4] or 1)
    end
end

local function ago(t)
    local s = math.max(0, time() - t)
    if s < 60 then return "now" elseif s < 3600 then return math.floor(s / 60) .. "m" end
    return math.floor(s / 3600) .. "h"
end

local function classColor(cls)
    local c = cls and (RAID_CLASS_COLORS or {})[cls]
    if c and c.GenerateHexColor then return "|c" .. c:GenerateHexColor() end
    if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
    return "|cffdddddd"
end

local function whisper(name)
    if not name then return end
    local U = rawget(_G, "ChatFrameUtil")
    if U and U.SendTell then pcall(U.SendTell, name) return end
    if ChatFrame_SendTell then pcall(ChatFrame_SendTell, name) end
end

local function watching(key) local w = Trade.Settings().watch; return w[key] and true or false end
local function setWatch(key, on) Trade.Settings().watch[key] = on or nil end

----------------------------------------------------------------------
-- left: groups and their services
----------------------------------------------------------------------
local leftRows = {}
local function leftRow(i)
    local r = leftRows[i]
    if r then return r end
    r = CreateFrame("Button", nil, B.left)
    r:SetHeight(18)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 18)
    r:SetPoint("RIGHT", -4, 0)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(A[1], A[2], A[3], 0.18)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 4, 0)
    r.text:SetPoint("RIGHT", -40, 0)
    r.text:SetJustifyH("LEFT")
    r.count = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.count:SetPoint("RIGHT", -20, 0)
    r.bell = CreateFrame("Button", nil, r)
    r.bell:SetSize(14, 14)
    r.bell:SetPoint("RIGHT", -2, 0)
    r.bell.t = r.bell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.bell.t:SetPoint("CENTER")
    r.bell.t:SetText("!")
    r.bell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local what = (r.watchKey or ""):find("^raid") and "a group posts LFM for this" or "someone offers this"
        GameTooltip:AddLine((watching(r.watchKey) and "Watching" or "Watch") .. ": a sound and a chat line when " .. what, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r.bell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.bell:SetScript("OnClick", function() setWatch(r.watchKey, not watching(r.watchKey)); ns.TradeBoardRedraw(true) end)
    leftRows[i] = r
    return r
end

local function drawLeft()
    local g, s = Trade.Counts(view.offers)
    local items = { { label = "Everything", group = nil, key = nil, n = 0, top = true } }
    for _, n in pairs(g) do items[1].n = items[1].n + n end
    for _, grp in ipairs(D.GROUPS) do
      if not grp.forever or Trade.raids then          -- raid groups: WoW Forever only
        items[#items + 1] = { label = grp.label, group = grp.key, n = g[grp.key] or 0, watch = grp.key }
        if view.group == grp.key then
            local seen = {}
            for _, sv in ipairs(D.SERVICES) do
                if sv.group == grp.key and not seen[sv.key] then
                    seen[sv.key] = true
                    items[#items + 1] = { label = "   " .. sv.label, group = grp.key, key = sv.key, n = s[sv.key] or 0, watch = sv.key, sub = true }
                end
            end
            if grp.key == "enchant" then
                items[#items + 1] = { label = "   " .. Trade.byKey.ench_other.label, group = "enchant", key = "ench_other", n = s.ench_other or 0, watch = "ench_other", sub = true }
            end
        end
      end
    end
    for i, it in ipairs(items) do
        local r = leftRow(i)
        local on = (view.group == it.group) and (view.key == it.key)
        r.hl:SetShown(on)
        r.text:SetText((it.n > 0 and "|cffffffff" or "|cff8c8c9e") .. it.label .. "|r")
        r.count:SetText(it.n > 0 and tostring(it.n) or "")
        r.watchKey = it.watch
        r.bell:SetShown(it.watch ~= nil)
        r.bell.t:SetTextColor(watching(it.watch) and 1 or 0.4, watching(it.watch) and 0.82 or 0.4, watching(it.watch) and 0 or 0.45)
        r:SetScript("OnClick", function()
            view.group, view.key, view.scroll = it.group, it.key, 0
            ns.TradeBoardRedraw(true)
        end)
        r:Show()
    end
    for i = #items + 1, #leftRows do leftRows[i]:Hide() end
end

----------------------------------------------------------------------
-- right: people
----------------------------------------------------------------------
local listRows = {}
local function rowMenu(owner, r)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then whisper(r.full or r.name) return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(r.name .. " - " .. r.label)
        root:CreateButton("Whisper " .. r.name, function() whisper(r.full or r.name) end)
        -- a combined row: every service in it (one enchanter's Boot / Weapon / Glove ...)
        for _, p in ipairs(r.parts or { r }) do
            root:CreateButton(("Wrong service: \"%s\" isn't %s"):format(p.word or "?", p.label), function() Trade.Ignore(p.key, p.word) end)
        end
        root:CreateButton("Forget this row", function() for _, p in ipairs(r.parts or { r }) do Trade.Forget(p) end end)
        for _, p in ipairs(r.parts or { r }) do
            root:CreateButton((watching(p.key) and "Stop watching " or "Watch ") .. p.label, function()
                setWatch(p.key, not watching(p.key)); ns.TradeBoardRedraw(true)
            end)
        end
    end)
end

local function listRow(i)
    local r = listRows[i]
    if r then return r end
    r = CreateFrame("Button", nil, B.list)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", -4, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.07)
    r.age = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.age:SetPoint("LEFT", 2, 0)
    r.age:SetWidth(30)
    r.age:SetJustifyH("LEFT")
    r.who = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.who:SetPoint("LEFT", 34, 0)
    r.who:SetWidth(118)
    r.who:SetWordWrap(false)
    r.who:SetJustifyH("LEFT")
    r.what = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.what:SetPoint("LEFT", 156, 0)
    r.what:SetWidth(176)
    r.what:SetWordWrap(false)
    r.what:SetJustifyH("LEFT")
    r.msg = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.msg:SetPoint("LEFT", 336, 0)
    r.msg:SetPoint("RIGHT", -2, 0)
    r.msg:SetJustifyH("LEFT")
    r.msg:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        local d = self.data
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if d.post then
            GameTooltip:AddLine(classColor(d.class) .. d.name .. "|r  |cff8c8c9e" .. ago(d.t) .. " ago, " .. (d.channel or "") .. (d.layer and (", " .. d.layer) or "") .. "|r")
            GameTooltip:AddLine(ns.Plain(d.text) or "", 1, 1, 1, true)
        else
            if d.raidKind then
                GameTooltip:AddLine(classColor(d.class) .. d.name .. "|r  " .. (d.raidKind == "LFG" and "|cffff9944looks for a group:|r " or "|cff66ff66is filling a group:|r ") .. d.label)
                if d.roles and #d.roles > 0 then
                    GameTooltip:AddLine((d.raidKind == "LFG" and "Plays: " or "Wants: ") .. table.concat(d.roles, ", "), 0.6, 0.85, 1)
                end
            else
                GameTooltip:AddLine(classColor(d.class) .. d.name .. "|r  " .. (d.ask and "|cffff9944asks for|r " or "|cff66ff66offers|r ") .. d.label)
            end
            GameTooltip:AddLine(ns.Plain(d.text) or "", 1, 1, 1, true)
            GameTooltip:AddLine(("Posted %d time%s, first %s ago, last %s ago, in %s%s"):format(d.count, d.count == 1 and "" or "s",
                ago(d.first), ago(d.last), d.channel or "?", d.layer and (", " .. d.layer) or ""), 0.6, 0.6, 0.65, true)
            if d.where then GameTooltip:AddLine("Says they're " .. d.where, 0.6, 0.85, 1) end
            if d.places then GameTooltip:AddLine("To: " .. table.concat(d.places, ", "), 0.6, 0.85, 1) end
            if d.parts then
                for _, p in ipairs(d.parts) do
                    GameTooltip:AddLine(("%s: by the word \"%s\""):format(p.label, p.word or "?"), 0.5, 0.5, 0.55, true)
                end
                GameTooltip:AddLine("(right-click if one of those is wrong)", 0.5, 0.5, 0.55)
            else
                GameTooltip:AddLine(("Filed here by the word \"%s\" (right-click if that's wrong)"):format(d.word or "?"), 0.5, 0.5, 0.55, true)
            end
        end
        GameTooltip:AddLine("Click: whisper. Right-click: more.", 0.5, 0.5, 0.55)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self, button)
        local d = self.data
        if not d then return end
        if button == "RightButton" and not d.post then rowMenu(self, d) else whisper(d.full or d.name) end
    end)
    listRows[i] = r
    return r
end

local function visibleRows() return math.max(1, math.floor((B.list:GetHeight() - 8) / ROW_H)) end

-- One person's services of one group in ONE row ("Enchants: Boot, Weapon, Glove"): one enchanter's list took
-- 5 rows in Orgrimmar (seen 2026-11-29). Only a single service picked on the left shows one row per service.
local function shortLabel(r)
    return (r.label:gsub(" enchants$", ""):gsub("^Transmutes %(any%)$", "any"))
end
local function merge(items)
    local out, byWho = {}, {}
    for _, r in ipairs(items) do
        local k = (r.full or r.name) .. "\1" .. r.group
        local m = byWho[k]
        if not m then
            m = setmetatable({ parts = { r }, merged = true }, { __index = r })
            byWho[k] = m
            out[#out + 1] = m
        else
            m.parts[#m.parts + 1] = r
        end
    end
    for _, m in ipairs(out) do
        if #m.parts > 1 then
            local names, last, count, ask, places, seen = {}, 0, 0, true, {}, {}
            for _, p in ipairs(m.parts) do
                names[#names + 1] = shortLabel(p)
                if p.last > last then last = p.last end
                if p.count > count then count = p.count end
                if not p.ask then ask = false end
                for _, pl in ipairs(p.places or {}) do if not seen[pl] then seen[pl] = true; places[#places + 1] = pl end end
            end
            local g = Trade.groupOf[m.group]
            m.label = (g and g.label or m.group) .. ": " .. table.concat(names, ", ")
            m.last, m.count, m.ask = last, count, ask
            m.places = #places > 0 and places or nil
        end
    end
    -- a single service shows as its plain row
    for i, m in ipairs(out) do if #m.parts == 1 then out[i] = m.parts[1] end end
    table.sort(out, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.name < b.name end)
    return out
end

local function drawList()
    local items = Trade.Rows({ group = view.group, key = view.key, offers = view.offers, q = view.q })
    if not view.key then items = merge(items) end
    -- a search also lists the other posts with those words (what no service caught)
    -- (only in Everything without "Offers only": else it would bring back what the filter left out, Sol)
    if view.q and not view.group and not view.key and not view.offers then
        local filed = {}
        for _, r in ipairs(items) do
            for _, p in ipairs(r.parts or { r }) do filed[p.name .. "\1" .. (p.text or "")] = true end   -- every merged part (Sol)
        end
        local extra = Trade.Search(view.q, 200)
        local header = false
        for _, p in ipairs(extra) do
            if not filed[p.name .. "\1" .. p.text] then
                if not header then items[#items + 1] = { header = "Other posts with \"" .. view.q .. "\"" }; header = true end
                items[#items + 1] = { post = true, name = p.name, full = p.full, class = p.class, text = p.text, t = p.t, channel = p.channel, layer = p.layer }
            end
        end
    end
    local n = visibleRows()
    view.scroll = math.max(0, math.min(view.scroll, #items - n))
    for i = 1, n do
        local r = listRow(i)
        local d = items[i + view.scroll]
        r.data = d and not d.header and d or nil
        if not d then
            r:Hide()
        elseif d.header then
            r.age:SetText(""); r.who:SetText(""); r.what:SetText("")
            r.msg:SetText("|cff00c7ff" .. d.header .. "|r")
            r:Show()
        elseif d.post then
            r.age:SetText("|cff8c8c9e" .. ago(d.t) .. "|r")
            r.who:SetText(classColor(d.class) .. d.name .. "|r")
            r.what:SetText("|cff8c8c9e" .. (d.channel or "") .. "|r")
            r.msg:SetText(ns.Plain(d.text) or "")
            r:Show()
        else
            r.age:SetText("|cff8c8c9e" .. ago(d.last) .. "|r")
            r.who:SetText(classColor(d.class) .. d.name .. "|r" .. (d.count > 1 and ("|cff8c8c9e x" .. d.count .. "|r") or ""))
            local what = (d.ask and "|cffff9944LF|r " or "|cff66ff66" .. "|r") .. d.label
            if d.raidKind then
                -- "LFM Onyxia's Lair (tank, heal)": what the post says, nothing more (no raid size is known)
                what = (d.raidKind == "LFG" and "|cffff9944LFG|r " or "|cff66ff66LFM|r ") .. d.label
                    .. ((d.roles and #d.roles > 0) and (" |cff99ccff(" .. table.concat(d.roles, ", ") .. ")|r") or "")
            end
            if d.places then what = what .. " |cff99ccff" .. table.concat(d.places, "/") .. "|r" end
            r.what:SetText(what)
            r.msg:SetText((d.where and ("|cff99ccff[" .. d.where .. "]|r ") or "") .. (ns.Plain(d.text) or ""))
            r:Show()
        end
    end
    for i = n + 1, #listRows do listRows[i]:Hide() end
    local total = 0
    for _, d in ipairs(items) do if not d.header then total = total + 1 end end
    B.status:SetText(total == 0 and (view.q and "Nothing this session with those words." or "Nobody yet this session. It fills as people post in Trade, General and LFG.")
        or ("%d this session%s  |cff8c8c9e(kept %d min after their last post%s; never saved)|r"):format(total,
            view.scroll > 0 and (", from " .. (view.scroll + 1)) or "", D.KEEP_MIN,
            Trade.raids and (", raid groups " .. D.RAID_KEEP_MIN) or ""))
end

function ns.TradeBoardRedraw(force)
    if not (B.frame and B.frame:IsShown()) then return end
    -- the list holds still under the mouse
    if not force and B.list:IsMouseOver() then pending = true return end
    pending = false
    drawLeft()
    drawList()
end
Trade.listeners[#Trade.listeners + 1] = function() ns.TradeBoardRedraw(false) end

----------------------------------------------------------------------
-- the window
----------------------------------------------------------------------
local function build()
    if B.frame then return end
    local f = CreateFrame("Frame", "VoidChatTradeBoard", UIParent)
    B.frame = f
    f:SetSize(W_, H_)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    box(f, { 0.05, 0.05, 0.07, 0.96 }, { 0.2, 0.22, 0.26, 1 })
    tinsert(UISpecialFrames, "VoidChatTradeBoard")

    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
    head:SetHeight(26)
    head:EnableMouse(true)
    local title = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", 10, 0)
    title:SetText("|cff00c7ffVoidChat|r  Trade board")
    local close = CreateFrame("Button", nil, head, "UIPanelCloseButton")
    close:SetPoint("RIGHT", 2, 0)
    close:SetScript("OnClick", function() f:Hide() end)

    -- search
    local s = CreateFrame("EditBox", nil, head, "SearchBoxTemplate")
    s:SetSize(170, 20)
    s:SetPoint("RIGHT", close, "LEFT", -6, 0)
    s:SetAutoFocus(false)
    s:HookScript("OnTextChanged", function(self)
        -- the same clean-up as the posts (punctuation -> spaces), so "fel-crystal" finds "fel crystal" (Sol)
        local t = (self:GetText() or ""):lower():gsub("'", ""):gsub("[^%w]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        view.q = t ~= "" and t or nil
        view.scroll = 0
        ns.TradeBoardRedraw(true)
    end)
    s:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    B.search = s

    -- offers only
    local cb = CreateFrame("CheckButton", nil, head, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetPoint("RIGHT", s, "LEFT", -110, 0)
    cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 0, 1)
    cb.label:SetText("Offers only")
    cb:SetScript("OnClick", function(self) view.offers = self:GetChecked() and true or false; ns.TradeBoardRedraw(true) end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Only people offering a service (WTS, doing, LFW...), not people asking for one (LF, WTB).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local left = CreateFrame("Frame", nil, f)
    left:SetPoint("TOPLEFT", 6, -30)
    left:SetPoint("BOTTOMLEFT", 6, 26)
    left:SetWidth(LEFT_W)
    box(left, { 0.03, 0.03, 0.05, 1 }, { 0.16, 0.18, 0.22, 1 })
    B.left = left

    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
    list:SetPoint("BOTTOMRIGHT", -6, 26)
    box(list, { 0.03, 0.03, 0.05, 1 }, { 0.16, 0.18, 0.22, 1 })
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, d)
        view.scroll = math.max(0, view.scroll - d * 3)
        ns.TradeBoardRedraw(true)
    end)
    -- moved off the list: what came in meanwhile shows now
    list:SetScript("OnLeave", function() if pending then ns.TradeBoardRedraw(false) end end)
    list:SetScript("OnUpdate", function(self, el)
        self.t = (self.t or 0) + el
        self.age = (self.age or 0) + el
        if self.t < 0.5 then return end
        self.t = 0
        -- every 30 s even with no new post: ages move on and rows past their time go (Sol)
        if self.age >= 30 then self.age = 0; pending = true end
        if pending and not self:IsMouseOver() then ns.TradeBoardRedraw(false) end
    end)
    B.list = list

    local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("BOTTOMLEFT", 10, 8)
    status:SetPoint("RIGHT", -10, 0)
    status:SetJustifyH("LEFT")
    B.status = status

    f:SetScript("OnShow", function() ns.TradeBoardRedraw(true) end)
    if ns.Move then ns.Move(f, { db = function() VoidChatUIDB = VoidChatUIDB or {}; return VoidChatUIDB end, key = "tradeBoard", handle = head }) end
    f:Hide()
end

function ns.TradeBoardToggle(on)
    build()
    if on == nil then on = not B.frame:IsShown() end
    B.frame:SetShown(on)
end

SLASH_VOIDCHATTRADE1 = "/vtrade"
SLASH_VOIDCHATTRADE2 = "/vct"
SlashCmdList.VOIDCHATTRADE = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    ns.TradeBoardToggle(true)
    if msg ~= "" and B.search then B.search:SetText(msg) end
end
