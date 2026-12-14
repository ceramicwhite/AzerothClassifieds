local _, addon = ...
local Sharing = {}
addon.ListingSharing = Sharing

local PREFIX = "AZC_LIST1"
local MAX_PACKET = 240
local MAX_LISTING_QUEUE = 32
local MAX_CONTROL_QUEUE = 8
local MAX_PEERS = 8
local PROBE_INTERVAL = 30
local PROBE_COOLDOWN = 15 * 60
local LISTING_MAX_AGE = 60
local scope, receiveListing, isOwn, enabled, prefixReady
local peers, pending, whisperErrors = {}, {}, {}
local listingQueue, controlQueue = {}, {}
local probed = {}
local nextProbe, nextSend = 0, 0
local frame = CreateFrame("Frame")

local sourceCodes = { General = "G", Trade = "T", World = "W", LookingForGroup = "L" }
local sourceNames = { G = "General", T = "Trade", W = "World", L = "LookingForGroup" }
local groupChannels = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }
local safeLinks = { item = true, spell = true, enchant = true, quest = true }

local function IsName(value)
    return not issecretvalue(value) and type(value) == "string" and #value <= 64
        and value:match("^[%a\128-\255][%a%d\128-\255 '%-]+$") ~= nil
end

local function StripMarkup(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""))
end

local function EncodeMessage(text, plain)
    if text:find("[%z\1-\31\127]") then
        return
    end
    local parts, cursor = {}, 1
    while true do
        local startAt, endAt, kind, data, label = text:find("|H([^:|]+):([^|]*)|h([^|]*)|h", cursor)
        if not startAt then
            parts[#parts + 1] = StripMarkup(text:sub(cursor))
            break
        end
        parts[#parts + 1] = StripMarkup(text:sub(cursor, startAt - 1))
        if not plain and safeLinks[kind] and data:match("^%d+[%d:%-]*$")
            and label:match("^%[[^%[%]{}]+%]$") then
            parts[#parts + 1] = label .. " {" .. kind .. ":" .. data .. "}"
        else
            parts[#parts + 1] = label
        end
        cursor = endAt + 1
    end
    return table.concat(parts)
end

local function HashText(text)
    local hash = 5381
    for index = 1, #text do
        hash = (hash * 33 + text:byte(index)) % 4294967296
    end
    return string.format("%08x", hash)
end

function Sharing.MessageSignature(message)
    local plain = EncodeMessage(message, true)
    return plain and HashText(plain)
end

local function DecodeMessage(text)
    if text:find("[%z\1-\31\127]") then
        return
    end
    return (StripMarkup(text):gsub("(%[[^%[%]{}]+%]) {(%a+):(%d+[%d:%-]*)}", function(label, kind, data)
        if safeLinks[kind] then
            return "|H" .. kind .. ":" .. data .. "|h" .. label .. "|h"
        end
    end))
end

local function Enqueue(text, route, target, deadline, logged)
    local queue = logged and listingQueue or controlQueue
    local limit = logged and MAX_LISTING_QUEUE or MAX_CONTROL_QUEUE
    if #queue < limit then
        queue[#queue + 1] = { text = text, route = route, target = target, deadline = deadline, logged = logged }
        return true
    end
end

local function SendHello(name, now, onReply)
    local key = name:lower()
    if pending[key] or isOwn(name) then
        return false
    end
    if Enqueue("H|" .. scope, "WHISPER", name, now + 8) then
        pending[key] = { deadline = now + 20, onReply = onReply, name = name }
        return true
    end
    return false
end

local function RememberPeer(key, name, now)
    local peer = peers[key]
    if not peer then
        local count, oldestKey, oldest = 0, nil, math.huge
        for otherKey, other in pairs(peers) do
            count = count + 1
            if other.heard < oldest then
                oldest, oldestKey = other.heard, otherKey
            end
        end
        if count >= MAX_PEERS then
            peers[oldestKey] = nil
        end
        peer = { name = name, replied = 0 }
        peers[key] = peer
    end
    peer.heard = now
    peer.refreshAt = now + 90
    return peer
end

local function GroupRoute()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    elseif IsInRaid and IsInRaid() then
        return "RAID"
    elseif IsInGroup and IsInGroup() then
        return "PARTY"
    end
end

function Sharing.Publish(listing)
    local code = enabled and sourceCodes[listing.channel]
    if not code or not IsName(listing.player) then
        return
    end
    local fields = { "L", scope, listing.postedAt, listing.timeText, code, listing.player, "" }
    local header = table.concat(fields, "|")
    local message = EncodeMessage(listing.message)
    if message and #header + #message > MAX_PACKET then
        message = EncodeMessage(listing.message, true)
        local last = MAX_PACKET - #header
        if #message > last then
            -- Match the clipped copy against the full post without equating unrelated offers.
            fields[5] = code .. HashText(message)
            header = table.concat(fields, "|")
            last = MAX_PACKET - #header - 3
            if last <= 0 then return end
            local nextByte = message:byte(last + 1)
            while last > 0 and nextByte and nextByte >= 128 and nextByte <= 191 do
                last = last - 1
                nextByte = message:byte(last + 1)
            end
            message = message:sub(1, last) .. "..."
        end
    end
    if not message or message == "" then
        return
    end

    local text, deadline = header .. message, listing.postedAt + 20
    if IsInGuild and IsInGuild() then
        Enqueue(text, "GUILD", nil, deadline, true)
    end
    local route = GroupRoute()
    if route then
        Enqueue(text, route, nil, deadline, true)
    end
    for _, peer in pairs(peers) do
        Enqueue(text, "WHISPER", peer.name, deadline, true)
    end
end

function Sharing.Observe(name, source)
    if enabled and (source == "World" or source == "LookingForGroup") and IsName(name) then
        local now, key = GetServerTime(), name:lower()
        if now >= nextProbe and not peers[key] and not probed[key] and SendHello(name, now) then
            nextProbe = now + PROBE_INTERVAL
            probed[key] = now + PROBE_COOLDOWN
        end
    end
end

function Sharing.Connect(name, onReply)
    return enabled and IsName(name) and SendHello(name, GetServerTime(), onReply)
end

local function OnMessage(_, event, prefix, text, route, sender)
    if not enabled or issecretvalue(prefix) or issecretvalue(text) or issecretvalue(route)
        or prefix ~= PREFIX or type(text) ~= "string" or #text > MAX_PACKET
        or not IsName(sender) or isOwn(sender) then
        return
    end
    if route ~= "WHISPER" and not groupChannels[route] then
        return
    end
    local now, key = GetServerTime(), sender:lower()
    if event == "CHAT_MSG_ADDON" then
        if route ~= "WHISPER" then return end
        if text == "H|" .. scope then
            local peer = RememberPeer(key, sender, now)
            if now >= peer.replied and Enqueue("A|" .. scope, "WHISPER", sender, now + 12) then
                peer.replied = now + PROBE_INTERVAL
            end
            return
        elseif text == "A|" .. scope then
            local request = pending[key]
            if request and request.deadline >= now then
                pending[key] = nil
                RememberPeer(key, sender, now)
                if request.onReply then
                    request.onReply(sender, true)
                end
            end
        end
        return
    end
    if route == "WHISPER" and not peers[key] then
        return
    end

    local receivedScope, posted, timeText, code, player, message =
        text:match("^L|([^|]+)|(%d+)|([^|]+)|([GTWL]%x*)|([^|]+)|(.+)$")
    posted = tonumber(posted)
    if receivedScope ~= scope or not posted or posted > now + 5 or now - posted > LISTING_MAX_AGE
        or not timeText:match("^%d%d?:%d%d [AP]M$") or not IsName(player) then
        return
    end
    local signature = #code == 9 and code:sub(2):lower() or nil
    if #code ~= 1 and not signature then
        return
    end
    message = DecodeMessage(message)
    if message and message ~= "" then
        if peers[key] then
            RememberPeer(key, sender, now)
        end
        receiveListing(message, player, sourceNames[code:sub(1, 1)], math.min(posted, now), timeText, signature)
    end
end
frame:SetScript("OnEvent", OnMessage)

function Sharing.Tick(now)
    if not enabled then return end
    for key, request in pairs(pending) do
        if now > request.deadline then
            pending[key] = nil
            if request.onReply then
                request.onReply(request.name, false)
            end
        end
    end
    for key, deadline in pairs(probed) do
        if now > deadline then probed[key] = nil end
    end
    for message, deadline in pairs(whisperErrors) do
        if now > deadline then whisperErrors[message] = nil end
    end
    for key, peer in pairs(peers) do
        if now - peer.heard > 180 then
            peers[key] = nil
        elseif now >= peer.refreshAt and SendHello(peer.name, now) then
            peer.refreshAt = now + 90
        end
    end

    for _, queue in ipairs({ controlQueue, listingQueue }) do
        while queue[1] and now > queue[1].deadline do
            table.remove(queue, 1)
        end
    end
    local queue = #controlQueue > 0 and controlQueue or listingQueue
    if now < nextSend or #queue == 0 or (InCombatLockdown and InCombatLockdown())
        or (IsInInstance and IsInInstance())
        or (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) then
        return
    end
    local packet = table.remove(queue, 1)
    if (packet.route == "GUILD" and not (IsInGuild and IsInGuild()))
        or (packet.route ~= "GUILD" and packet.route ~= "WHISPER" and packet.route ~= GroupRoute()) then
        return
    end

    nextSend = now + 1
    local offlineFormat = ERR_CHAT_PLAYER_NOT_FOUND_S or ERR_CHAT_PLAYER_NOT_FOUND
    if packet.target and type(offlineFormat) == "string" then
        local ok, message = pcall(string.format, offlineFormat, packet.target)
        if ok then whisperErrors[message] = now + 3 end
    end
    -- Listing text came from a player. The logged route keeps it available to Blizzard's report tools.
    local send = packet.logged and C_ChatInfo.SendAddonMessageLogged or C_ChatInfo.SendAddonMessage
    local ok, result = pcall(send, PREFIX, packet.text, packet.route, packet.target)
    if ok and (result == 3 or result == 8) then
        nextSend = now + 3
    elseif ok and result == 12 and packet.target then
        peers[packet.target:lower()] = nil
    end
end

local function HideWhisperFailure(_, _, message)
    if enabled and not issecretvalue(message) and whisperErrors[message] then
        whisperErrors[message] = nil
        return true
    end
end

function Sharing.SetEnabled(value)
    enabled = false
    frame:UnregisterEvent("CHAT_MSG_ADDON")
    frame:UnregisterEvent("CHAT_MSG_ADDON_LOGGED")
    peers, pending, whisperErrors, probed = {}, {}, {}, {}
    listingQueue, controlQueue = {}, {}
    nextProbe, nextSend = 0, 0
    if not (value and scope and C_ChatInfo and C_ChatInfo.SendAddonMessage
        and C_ChatInfo.SendAddonMessageLogged and C_ChatInfo.RegisterAddonMessagePrefix) then
        return
    end
    if not prefixReady then
        local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
        prefixReady = ok and (result == true or result == 0 or result == 1)
        if not prefixReady then return end
        local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
        if addFilter then
            pcall(addFilter, "CHAT_MSG_SYSTEM", HideWhisperFailure)
        end
    end
    enabled = true
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("CHAT_MSG_ADDON_LOGGED")
end

function Sharing.Start(listingScope, onListing, ownAuthor, active)
    scope, receiveListing, isOwn = listingScope, onListing, ownAuthor
    Sharing.SetEnabled(active)
end
