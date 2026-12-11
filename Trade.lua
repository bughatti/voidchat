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
-- raid groups: WoW Forever only (retail's board is unchanged)
Trade.raids = type(GetBuildInfo) == "function" and (select(4, GetBuildInfo()) or 0) < 100000 or false

local function secret(v) return ns.Secret(v) end

-- how long a row stays after its last post (seconds)
local function keepOf(r) return (r.group == "raid" and D.RAID_KEEP_MIN or D.KEEP_MIN) * 60 end
Trade.KeepOf = keepOf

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
-- Raid groups (WoW Forever): which open raid a post is a group for, LFM or LFG, and the roles it names
----------------------------------------------------------------------
local RAID_TRAVEL = {}
for _, w in ipairs(TRAVEL_WORDS) do RAID_TRAVEL[w] = true end
RAID_TRAVEL.summoning = true
local raidWords = {}     -- [raid key] = { { phrase, tokens } ... } in data order (longest first)
for _, s in ipairs(D.RAIDS) do
    local list = {}
    for _, p in ipairs(s.words) do
        local toks = {}
        for t in p:gmatch("%S+") do toks[#toks + 1] = t end
        list[#list + 1] = { p, toks }
    end
    raidWords[s.key] = list
end
local ROLE_ORDER = { "tank", "heal", "dps" }

-- norm -> { { key, group, label, word } ... } or nil, "LFM" / "LFG", roles ({ "tank", "heal" ... } in that order)
function Trade.Raids(norm, ign)
    if type(norm) ~= "string" then return nil end
    ign = ign or {}
    local w = {}
    for t in norm:gmatch("%S+") do w[#w + 1] = t end
    local R = D.RAID_ROLES
    local lfm, lfg, lf, ctx, recruit, guildy
    local anchor, roles = {}, {}
    for i, t in ipairs(w) do
        local a, b = w[i + 1], w[i + 2]
        local num = a and a:match("^%d+$")
        if D.RAID_RECRUIT[t] then recruit = true end                    -- a guild advert? decided after the loop
        if D.RAID_GUILD[t] then guildy = true end
        if t == "lfm" or t:match("^lf%d+m$") then
            lfm = true; anchor[i] = true
        elseif t == "lfg" then
            lfg = true; anchor[i] = true
        elseif t == "lf" or (t == "looking" and a == "for") then
            local j = t == "looking" and i + 2 or i + 1
            if w[j] == "a" or w[j] == "an" then j = j + 1 end   -- "lf a tank" (Sol)
            local x, y = w[j], w[j + 1]
            local n = x and x:match("^%d+$")
            lf = true; anchor[i] = true; anchor[j - 1] = true
            -- "lf tank", "lf 2 heals", "lf more", "lf 2 more": a group; "lf group / raid": a player
            if x == "more" or (n and y == "more") or R[x or ""] or (n and R[y or ""]) then lfm = true
            elseif D.RAID_LFG_AFTER_LF[x or ""] then lfg = true end
        elseif t == "need" or t == "needs" or t == "needing" then
            anchor[i] = true
            local after = (num or a == "a" or a == "an") and b or a
            local p = w[i - 1]
            if p == "anyone" or p == "anybody" or p == "any" then
                lf = true            -- "anyone need a healer for ony?": a player offering to join (Sol)
            elseif after and (R[after] or after == "more" or after == "all") then
                lfm = true
            end
        elseif t:match("^%d+$") and a == "more" then
            lfm = true
        elseif t == "anyone" or t == "anybody" or t == "any" then
            lf = true
        end
        if R[t] then roles[R[t]] = true; anchor[i] = true end
        if D.RAID_GROUP_WORDS[t] then ctx = true end
    end
    -- "<Void> is recruiting for our raid team": a guild advert. "LFM Ony recruiting healers": a pug, kept (Sol 12-10).
    if recruit and (guildy or not (lfm or lfg)) then return nil end
    if not (lfm or lfg or lf or ctx or next(roles)) then return nil end
    local dungeon = false
    for _, d in ipairs(D.RAID_DUNGEONS) do if has(norm, d) then dungeon = true break end end
    local function nearAnchor(i, j)
        for k = i - 2, j + 2 do if anchor[k] then return true end end
        return false
    end
    local out = {}
    for _, s in ipairs(D.RAIDS) do
        local skip = ign[s.key]
        local hit
        local taken = {}     -- words a longer name already used: a shorter one can't match there again (Sol)
        for _, pw in ipairs(raidWords[s.key]) do
            local phrase, toks = pw[1], pw[2]
            if not (skip and skip[phrase]) then
                local near = s.near and s.near[phrase]
                for i = 1, #w - #toks + 1 do
                    local ok = true
                    for k = 1, #toks do if w[i + k - 1] ~= toks[k] or taken[i + k - 1] then ok = false break end end
                    if ok then
                        local j = i + #toks - 1          -- last word of the mention
                        for k = i, j do taken[k] = true end
                        local prev, prev2, nxt = w[i - 1] or "", w[i - 2] or "", w[j + 1] or ""
                        -- "summon to hyjal", "port ony", "hyjal port": a trip there, not a group; an LFM post
                        -- that offers summons ("LFM hyjal, summons available") is still the group (Sol)
                        local trip = not lfm and (RAID_TRAVEL[prev] or ((prev == "to" or prev == "for") and RAID_TRAVEL[prev2])
                            or RAID_TRAVEL[nxt])
                        local weakOK = not (s.weak and s.weak[phrase]) or nearAnchor(i, j)
                        local blocked = false
                        if near then
                            for _, nw in ipairs(near.before or {}) do
                                if prev == nw or prev2 == nw then blocked = true end
                            end
                            for _, nw in ipairs(near.after or {}) do
                                if nxt == nw or (w[j + 2] or "") == nw then blocked = true end
                            end
                        end
                        -- "LFM UBRS for ony attune", "LFM BRD attunement for ony": the dungeon run is the group,
                        -- the raid only its goal
                        local attune = dungeon and (D.RAID_ATTUNE[nxt] or D.RAID_ATTUNE[w[j + 2] or ""]
                            or D.RAID_ATTUNE[prev] or D.RAID_ATTUNE[prev2])
                        if not trip and weakOK and not blocked and not attune then hit = phrase break end
                    end
                end
            end
            if hit then break end
        end
        if hit then out[#out + 1] = { key = s.key, group = "raid", label = s.label, word = hit } end
    end
    if #out == 0 then return nil end
    local kind = lfm and "LFM" or ((lfg or lf) and "LFG") or "LFM"
    local rl = {}
    for _, r in ipairs(ROLE_ORDER) do if roles[r] then rl[#rl + 1] = r end end
    return out, kind, rl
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
        local blocked = s.raid or (s.unless and first(norm, s.unless))
        if not blocked then
            local w = first(norm, s.solo, skip)
            if not w then
                w = first(norm, s.words, skip)
                if w and s.need and not first(norm, s.need) then w = nil end
            end
            if w then out[#out + 1] = { key = s.key, group = s.group, label = s.label, word = w, market = s.market }; got[s.key] = true end
        end
    end
    -- raid groups (Forever): LFM = the group offers spots, LFG = the player asks for one
    local raidList, raidKind, raidRoles
    if Trade.raids then raidList, raidKind, raidRoles = Trade.Raids(norm, ign) end
    if raidList then
        -- "LFM hyjal, summons available": the summon is the raid's, not a summon offer; a post that also names a
        -- real destination ("ports to org/uc") keeps its travel row
        local dest = false
        for _, p in ipairs(Trade.Places(norm)) do if p ~= "Hyjal" then dest = true end end
        if not dest then
            for i = #out, 1, -1 do if out[i].group == "travel" then got[out[i].key] = nil; table.remove(out, i) end end
        end
        for _, m in ipairs(raidList) do
            m.ask, m.raidKind, m.roles = raidKind == "LFG", raidKind, raidRoles
            out[#out + 1] = m; got[m.key] = true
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
        for k, r in pairs(rows) do if now - r.last > keepOf(r) then rows[k] = nil end end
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
            -- a raid match carries its own LFM / LFG (the post-wide ask is about services)
            local mAsk = ask
            if m.ask ~= nil then mAsk = m.ask end
            r.last, r.count, r.text, r.word, r.ask, r.channel = now, r.count + 1, text, m.word, mAsk and true or false, channel
            if m.raidKind then r.raidKind, r.roles = m.raidKind, m.roles end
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
    local now = time()
    local out = {}
    for k, r in pairs(rows) do
        if now - r.last > keepOf(r) then rows[k] = nil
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
    local now = time()
    local g, s = {}, {}
    for _, r in pairs(rows) do
        if now - r.last <= keepOf(r) and (not offersOnly or not r.ask) then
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
