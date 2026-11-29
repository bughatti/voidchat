----------------------------------------------------------------------
-- VoidChat trade board: who offers or asks for which service in city chat, remembered for this play session.
--
-- The user, 2026-11-29: "a lot gets lost ... who posted they're doing lockboxes, where did they say they were,
-- who's posting that they do transmute arcanite, who posted that they're enchanting two-handed BIS weapons ...
-- how could we make a chat helper to remember things without having to scroll back". Research (reports/City
-- trade chat helper addons.md): every board forgets a post within 2.5-20 minutes, none has transmutes or
-- lockboxes, none shows where the poster is; city chat is readable (secret only in M+ / PvP matches / boss
-- fights).
--
-- Reads CHAT_MSG_CHANNEL (Trade, General, LookingForGroup, Services, world channels) and say / yell in towns
-- straight from the events: sender, class (GetPlayerInfoByGUID) and the text with its links.
-- One ROW per person per service (first seen, last seen, how many posts, the last text, the word that matched),
-- and every readable post kept for search. SESSION ONLY: other players' names and posts never go to disk (the
-- user's rule since 11-09). Saved: what you watch (per character) and the words you said were wrong (account).
----------------------------------------------------------------------
local _, ns = ...
local D = ns.TradeData

local Trade = {}
ns.Trade = Trade

local rows = {}          -- [name .. "|" .. service key] = row
local posts = {}         -- every readable post, oldest first: { t, name, class, channel, text, norm, layer }
local byKey = {}         -- [service key] = the service
for _, s in ipairs(D.SERVICES) do byKey[s.key] = s end
byKey.ench_other = { key = "ench_other", group = "enchant", label = "Enchanting (other)" }
local groupOf = {}
for _, g in ipairs(D.GROUPS) do groupOf[g.key] = g end
Trade.byKey, Trade.groupOf = byKey, groupOf

local function secret(v) return ns.Secret(v) end

----------------------------------------------------------------------
-- Words
----------------------------------------------------------------------
-- " lower case words, links as their names " (a link's [Arcanite Bar] reads as "arcanite bar")
function Trade.Norm(text)
    local p = ns.Plain(text)
    if not p then return nil end
    p = p:lower():gsub("'", ""):gsub("[^%w]+", " ")
    return " " .. p:gsub("^%s+", ""):gsub("%s+$", "") .. " "
end

local function has(norm, w) return norm:find(" " .. w .. " ", 1, true) end

-- the first word of a list in the post: word, position
local function first(norm, list, skip)
    local best, at
    for _, w in ipairs(list or {}) do
        if not (skip and skip[w]) then
            local i = has(norm, w)
            if i and (not at or i < at) then best, at = w, i end
        end
    end
    return best, at
end

local function ignored()
    local db = VoidChatUIDB
    return type(db) == "table" and type(db.tradeIgnore) == "table" and db.tradeIgnore or {}
end

-- Where a post says the poster is: "by the bank", "at the ah" (only what the post says).
local SPOTS = {}
for _, s in ipairs(D.WHERE_SPOTS) do SPOTS[#SPOTS + 1] = s end
table.sort(SPOTS, function(a, b) return #a > #b end)
local LEADS = {}
for _, l in ipairs(D.WHERE_LEAD) do LEADS[#LEADS + 1] = l end
table.sort(LEADS, function(a, b) return #a > #b end)
function Trade.Where(norm)
    for _, s in ipairs(SPOTS) do
        local i = has(norm, s)
        if i then
            for _, l in ipairs(LEADS) do
                local j = norm:find(" " .. l .. " " .. s .. " ", 1, true)
                if j then return l .. " " .. s end
            end
            -- a short spot word alone isn't a place ("wts on ah" = selling on the AH, not standing there)
            if #s > 4 then return s end
        end
    end
    return nil
end

-- Where a portal or summon goes: the places after "to" / "for", or next to the service word ("uc port").
local ALIAS = {}
for _, p in ipairs(D.PLACES) do for _, a in ipairs(p[2]) do ALIAS[a] = p[1] end end
local TRAVEL_WORDS = { "portal", "portals", "port", "ports", "summon", "summons", "summ", "sum", "tp", "teleport" }
function Trade.Places(norm)
    local found, seen = {}, {}
    local function add(name) if name and not seen[name] then seen[name] = true; found[#found + 1] = name end end
    local words = {}
    for w in norm:gmatch("%S+") do words[#words + 1] = w end
    local isTravel = {}
    for _, w in ipairs(TRAVEL_WORDS) do isTravel[w] = true end
    -- a run of places from word k going forward (step 1) or back (step -1), across "or" / "and" / "n"
    -- ("ports tb uc", "org uc tb port", "ports org or uc"); a place after "in" / "at" is where the poster
    -- IS, not where the port goes ("<< in org >> ports tb/uc", seen in game 2026-11-29)
    local LINK = { ["or"] = true, ["and"] = true, n = true, also = true }
    local HERE = { ["in"] = true, at = true, from = true }
    local function run(k, step)
        while words[k] do
            local w2 = step > 0 and words[k + 1] and (words[k] .. " " .. words[k + 1])
                or (step < 0 and words[k - 1] and (words[k - 1] .. " " .. words[k]))
            local name, width
            if w2 and ALIAS[w2] then name, width = ALIAS[w2], 2 elseif ALIAS[words[k]] then name, width = ALIAS[words[k]], 1 end
            if name then
                local before = step > 0 and words[k - 1] or words[k - width]
                if step < 0 and HERE[before or ""] then break end
                if not (words[k] == "if" and step < 0) then add(name) end
                k = k + step * width
            elseif LINK[words[k]] then
                k = k + step
            else
                break
            end
        end
    end
    for i, w in ipairs(words) do
        -- "to org uc tb": every place right after "to" / "for"
        if (w == "to" or w == "for") and i > 1 then run(i + 1, 1) end
        -- "uc port", "port uc", "ports tb uc", "org uc tb port"
        if isTravel[w] then
            run(i + 1, 1)
            run(i - 1, -1)
        end
    end
    return found
end

----------------------------------------------------------------------
-- What a post offers or asks for
----------------------------------------------------------------------
-- -> { { key, group, label, word } ... }, ask (true / false), spam
function Trade.Classify(text)
    local norm = type(text) == "string" and Trade.Norm(text) or nil
    if not norm then return nil end
    -- gold sellers and sites: two of their words
    local spamHits = 0
    for _, w in ipairs(D.SPAM) do
        if (#w == 1 and norm:find(w, 1, true)) or has(norm, w) then spamHits = spamHits + 1 end
    end
    if spamHits >= D.SPAM_HITS then return nil, nil, true end
    local ign = ignored()
    local out, got = {}, {}
    for _, s in ipairs(D.SERVICES) do
        local skip = ign[s.key]
        local blocked = s.unless and first(norm, s.unless)
        if not blocked then
            local w = first(norm, s.solo, skip)
            if not w then
                w = first(norm, s.words, skip)
                if w and s.need and not first(norm, s.need) then w = nil end
            end
            if w then out[#out + 1] = { key = s.key, group = s.group, label = s.label, word = w, market = s.market }; got[s.key] = true end
        end
    end
    -- an enchanting post with no slot we know
    local anyEnch
    for _, m in ipairs(out) do if m.group == "enchant" then anyEnch = true end end
    if not anyEnch then
        local w = first(norm, D.ENCH_WORDS, ign.ench_other)
        if w then out[#out + 1] = { key = "ench_other", group = "enchant", label = byKey.ench_other.label, word = w }; anyEnch = true end
    end
    -- fall-backs go when something more exact matched
    local exactXm, exactCraft, other = false, false, false
    for _, m in ipairs(out) do
        if m.group == "transmute" and m.key ~= "xm_any" then exactXm = true end
        if m.group == "craft" and m.key ~= "craft_any" then exactCraft = true end
        if not m.market and m.key ~= "craft_any" then other = true end
    end
    local keep = {}
    for _, m in ipairs(out) do
        local drop = (m.key == "xm_any" and exactXm)
            or (m.key == "craft_any" and (exactCraft or other))
            or (m.market and (other or exactCraft or got.craft_any))
            -- "your mats" in an enchant or transmute post isn't a separate crafting offer
            or (m.group == "craft" and (anyEnch or exactXm) and m.key == "craft_any")
        if not drop then keep[#keep + 1] = m end
    end
    if #keep == 0 then return nil, nil, false, norm end
    -- asking (LF / WTB) or offering (WTS / LFW / doing): the earlier word wins
    local _, askAt = first(norm, D.ASK)
    local _, offerAt = first(norm, D.OFFER)
    local ask = askAt ~= nil and (offerAt == nil or askAt < offerAt)
    if got.wtb and not got.wts then ask = true end
    return keep, ask, false, norm
end

----------------------------------------------------------------------
-- The session store
----------------------------------------------------------------------
local function settings()
    VoidChatCharDB = type(VoidChatCharDB) == "table" and VoidChatCharDB or {}
    VoidChatCharDB.trade = type(VoidChatCharDB.trade) == "table" and VoidChatCharDB.trade or {}
    local t = VoidChatCharDB.trade
    t.watch = type(t.watch) == "table" and t.watch or {}
    return t
end
Trade.Settings = settings

local layerAt, layerText = 0, nil
local function layerNow()
    local now = GetTime()
    if now - layerAt < 10 then return layerText end
    layerAt, layerText = now, nil
    local c = rawget(_G, "VoidLayerCore")
    if c and c.Zone and c.Current and c.Label then
        local ok, txt = pcall(function()
            local z = c:Zone(C_Map.GetBestMapForUnit("player"))
            local cur = z and c:Current(z)
            return cur and c:Label(z, cur) or nil
        end)
        if ok and type(txt) == "string" and txt ~= "?" then layerText = txt end
    end
    return layerText
end

local function classOf(guid)
    if type(guid) ~= "string" or secret(guid) or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, cls = pcall(GetPlayerInfoByGUID, guid)
    return ok and type(cls) == "string" and cls or nil
end

local function short(name)
    if type(name) ~= "string" or secret(name) then return nil end
    return (name:gsub("%-.*$", ""))
end

local changed = false
local function notify() changed = true end
Trade.listeners = {}
local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", function(_, el)
    acc = acc + el
    if acc < 0.5 then return end
    acc = 0
    if changed then
        changed = false
        for _, fn in ipairs(Trade.listeners) do pcall(fn) end
    end
end)

local function alert(row)
    local w = settings().watch
    if not (w[row.key] or w[row.group]) or row.ask then return end
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.TELL_MESSAGE or 3081) end
    local f = DEFAULT_CHAT_FRAME
    if f and f.AddMessage then
        f:AddMessage(("|cff00c7ffVoidChat|r: |cffffd200%s|r - %s%s: %s"):format(row.label, row.name,
            row.where and (" (" .. row.where .. ")") or "", ns.Plain(row.text) or ""))
    end
end

-- one post -> the rows it makes or refreshes (and the search list)
function Trade.Add(text, sender, guid, channel, now)
    now = now or time()
    local name = short(sender)
    -- the full "Name-Realm" is who they are (two realms can share a name) and who a whisper goes to; the short
    -- name is only shown (Sol)
    local full = (type(sender) == "string" and not secret(sender) and sender ~= "") and sender or nil
    if not name or type(text) ~= "string" or secret(text) then return end
    local cls = classOf(guid)
    local list, ask, spam, norm = Trade.Classify(text)
    if spam then return end
    norm = norm or Trade.Norm(text)
    local layer = layerNow()
    posts[#posts + 1] = { t = now, name = name, full = full, class = cls, channel = channel, text = text, norm = norm, layer = layer }
    if #posts > D.MAX_POSTS then table.remove(posts, 1) end
    -- rows past their time go every 100 posts too, board open or not (the board prunes as it reads)
    Trade.seen = (Trade.seen or 0) + 1
    if Trade.seen % 100 == 0 then   -- (a count, not #posts: that stays at the cap once full)
        local keep = D.KEEP_MIN * 60
        for k, r in pairs(rows) do if now - r.last > keep then rows[k] = nil end end
    end
    if list then
        local where = Trade.Where(norm)
        local places = Trade.Places(norm)
        for _, m in ipairs(list) do
            local k = (full or name) .. "|" .. m.key
            local r = rows[k]
            local fresh = not r or (now - (r.last or 0)) > 600
            if not r then
                r = { key = m.key, group = m.group, label = m.label, name = name, full = full, first = now, count = 0 }
                rows[k] = r
            end
            r.last, r.count, r.text, r.word, r.ask, r.channel = now, r.count + 1, text, m.word, ask and true or false, channel
            r.class = cls or r.class
            r.layer = layer or r.layer
            r.where = where or r.where
            if (m.group == "travel") and #places > 0 then r.places = places end
            if fresh then alert(r) end
        end
    end
    notify()
end

-- rows still fresh, newest first; filtered by group / service / search text
function Trade.Rows(filter)
    local now, keep = time(), D.KEEP_MIN * 60
    local out = {}
    for k, r in pairs(rows) do
        if now - r.last > keep then rows[k] = nil
        elseif (not filter.group or r.group == filter.group) and (not filter.key or r.key == filter.key)
            and (not filter.offers or not r.ask) then
            if not filter.q or (Trade.Norm(r.text) or ""):find(filter.q, 1, true) or r.name:lower():find(filter.q, 1, true)
                or (r.label:lower()):find(filter.q, 1, true) then
                out[#out + 1] = r
            end
        end
    end
    table.sort(out, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.name < b.name end)
    return out
end

-- every post matching the search, newest first (the search box, for what no service caught)
function Trade.Search(q, limit)
    local out = {}
    if not q or q == "" then return out end
    for i = #posts, 1, -1 do
        local p = posts[i]
        if (p.norm or ""):find(q, 1, true) or p.name:lower():find(q, 1, true) then
            out[#out + 1] = p
            if #out >= (limit or 200) then break end
        end
    end
    return out
end

-- counts per group and per service (fresh rows)
function Trade.Counts(offersOnly)
    local now, keep = time(), D.KEEP_MIN * 60
    local g, s = {}, {}
    for _, r in pairs(rows) do
        if now - r.last <= keep and (not offersOnly or not r.ask) then
            g[r.group] = (g[r.group] or 0) + 1
            s[r.key] = (s[r.key] or 0) + 1
        end
    end
    return g, s
end

-- "don't file posts with this word under this service" (saved, account-wide: words, never names)
function Trade.Ignore(key, word)
    VoidChatUIDB = type(VoidChatUIDB) == "table" and VoidChatUIDB or {}
    VoidChatUIDB.tradeIgnore = type(VoidChatUIDB.tradeIgnore) == "table" and VoidChatUIDB.tradeIgnore or {}
    local t = VoidChatUIDB.tradeIgnore
    t[key] = type(t[key]) == "table" and t[key] or {}
    t[key][word] = true
    -- re-file what we have
    for k, r in pairs(rows) do
        if r.key == key and r.word == word then rows[k] = nil end
    end
    notify()
end

function Trade.Forget(row)
    for k, r in pairs(rows) do if r == row then rows[k] = nil end end
    notify()
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local function readChannel(base, name)
    local b = type(base) == "string" and not secret(base) and base or (type(name) == "string" and not secret(name) and name) or ""
    b = b:lower():gsub("%s*%-.*$", ""):gsub("[^%w]", "")
    local v = D.CHANNELS[b]
    if v ~= nil then return v, b end
    if b:find("world") or b:find("trade") or b:find("lfg") or b:find("service") then return true, b end
    return false, b
end

local me
local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_CHANNEL")
ev:RegisterEvent("CHAT_MSG_SAY")
ev:RegisterEvent("CHAT_MSG_YELL")
ev:SetScript("OnEvent", function(_, event, text, sender, _, chanName, _, _, _, _, baseName, _, _, guid)
    if secret(text) or secret(sender) then return end          -- M+ / PvP match / boss: not readable
    me = me or UnitName("player")
    if sender == me or (GetNormalizedRealmName and sender == me .. "-" .. (GetNormalizedRealmName() or "")) then return end
    local channel
    if event == "CHAT_MSG_CHANNEL" then
        local ok, b = readChannel(baseName, chanName)
        if not ok then return end
        channel = b
    else
        if not (IsResting and IsResting()) then return end      -- say / yell: only in towns
        channel = event == "CHAT_MSG_SAY" and "say" or "yell"
    end
    local ok, err = pcall(Trade.Add, text, sender, guid, channel)
    if not ok and ns.Debug then ns.Debug(err) end
end)
