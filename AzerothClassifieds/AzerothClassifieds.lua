--[[
    AzerothClassifieds.lua
    WoW Forever 1.60.1

    Trade:
        WTS / WTB posts from General, Trade, Say, and Yell.
        Filters for All / Items / Other.

    Group Finder:
        LFG / LFM / LF#M posts from General, Trade, Say, Yell, and World.
        LookingForGroup-channel posts go here unless classified as LF / LFW.

    LF & LFW:
        Looking For / Looking for Work posts from all watched chat sources.

    Features:
        - Search
        - Full listing viewer
        - Click-only hyperlinks
        - Whisper button
        - Duplicate refresh
        - Shared listing history with adjustable expiration
        - Optional public listing exchange over addon messages
        - Lightweight reusable rows
        - Resizable window and minimap launcher
        - Adjustable fade while moving, with flight paths excluded
        - No external libraries
--]]


------------------------------------------------------------
-- CONFIG
------------------------------------------------------------

local DEFAULT_LISTING_LIFETIME = 15
local DEFAULT_LISTING_YELLOW = 5
local DEFAULT_LISTING_RED = 10
local MAX_LISTING_MINUTES = 120
local CLEANUP_INTERVAL = 1

local ADDON_NAME, addon = ...
local listingSharing = addon and addon.ListingSharing
local ADDON_TITLE = "Azeroth Classifieds"
local WINDOW_WIDTH  = 860
local WINDOW_HEIGHT = 700
local MIN_WINDOW_WIDTH  = 660
local MIN_WINDOW_HEIGHT = 475

local DETAIL_HEIGHT = 114
local PANEL_MARGIN = 18
local PANEL_GAP = 14
local TRADE_PANEL_TOP = 122
local OTHER_PANEL_TOP = 93
local PANEL_BOTTOM = PANEL_MARGIN + DETAIL_HEIGHT + 10
local ROW_TOP = 43
local ROW_FOOTER = 28
local ROW_HEIGHT = 42
local SCROLL_STEP = 2
local MINIMAP_ANGLE = 215
local DEFAULT_FADE_OPACITY = 0.4
local MIN_FADE_OPACITY = 0.1
local FADE_POLL_INTERVAL = 0.1
local FADE_RESPONSE = 8
local CHAT_RULE_PAGE_SIZE = 5
local CHAT_RULE_MAX_LENGTH = 120

local settings
local chatRules = { notify = {}, ignore = {} }


------------------------------------------------------------
-- COLORS
------------------------------------------------------------

local THEMES = {
    dark = {
        window = "14191E", header = "1B2228", panel = "1C242A", panelAlt = "232D33",
        row = "222B31", rowAlt = "252F36", rowHover = "2B3A42", rowSelected = "29443F",
        button = "28333A", buttonHover = "35444A", selected = "21453D", field = "161E23",
        brand = "F3CC87", accent = "87DCCA", accentSoft = "2C4B43",
        sell = "F1BE78", sellSoft = "493A2B", group = "C1CDF3", groupSoft = "363F56",
        border = "36434B", borderBright = "50626B",
        text = "F0F4F2", muted = "BCC9CA", dim = "A3B3B5", danger = "643739",
        ageFresh = "92E4AB", ageOlder = "F8D477", ageStale = "FFAAA2",
    },
    light = {
        window = "F1EEE7", header = "FDFAF3", panel = "FDFCF8", panelAlt = "F6F4EC",
        row = "FDFCF8", rowAlt = "F3F5F1", rowHover = "E8F0EA", rowSelected = "DCEEE4",
        button = "EFEEE7", buttonHover = "E3E8DF", selected = "D0EBDC", field = "FFFDF8",
        brand = "6B451A", accent = "146452", accentSoft = "D9ECE2",
        sell = "784508", sellSoft = "F4E5CD", group = "3E5482", groupSoft = "E4EAF7",
        border = "D0D7CE", borderBright = "A7B8AE",
        text = "192A28", muted = "445751", dim = "50635E", danger = "F2D9D6",
        ageFresh = "196531", ageOlder = "735305", ageStale = "A12929",
    },
}

for _, theme in pairs(THEMES) do
    for role, hex in pairs(theme) do
        theme[role] = {
            tonumber(hex:sub(1, 2), 16) / 255,
            tonumber(hex:sub(3, 4), 16) / 255,
            tonumber(hex:sub(5, 6), 16) / 255,
        }
    end
end

local palette = THEMES.dark
local textureRoles = setmetatable({}, { __mode = "k" })
local fontRoles = setmetatable({}, { __mode = "k" })


------------------------------------------------------------
-- DATA
------------------------------------------------------------

local classifiedListings = {}
local lfgListings   = {}

local currentView = "ALL"
local tradeView = "ALL"

local selectedListing = nil

local mainFrame
local searchBox

local listingPanels = {}

local detailPanel
local detailScroll
local detailContent
local detailText
local detailMeta

local whisperButton

local filterButtons = {}
local filterBar


------------------------------------------------------------
-- FORWARD DECLARATIONS
------------------------------------------------------------

local RenderAll
local RenderListingPanel
local ShowListingDetails


------------------------------------------------------------
-- BASIC HELPERS
------------------------------------------------------------

local function SetTextureColor(texture, role)
    local color = palette[role]
    texture:SetColorTexture(color[1], color[2], color[3], 1)
    textureRoles[texture] = role
end

local function SetFontColor(text, role)
    local color = palette[role]
    text:SetTextColor(color[1], color[2], color[3], 1)
    fontRoles[text] = role
end

local function ApplyTheme(name)
    palette = THEMES[name]
    for texture, role in pairs(textureRoles) do
        SetTextureColor(texture, role)
    end
    for text, role in pairs(fontRoles) do
        SetFontColor(text, role)
    end
end

local function CreateLabel(parent, text, font, color)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetText(text)
    SetFontColor(label, color or "text")
    return label
end

local function DisplayMessage(message)
    if palette == THEMES.dark then
        return message
    end

    -- Keep the original hyperlink intact while darkening chat colors for a light surface.
    return (message:gsub("|c(%x%x)(%x%x)(%x%x)(%x%x)", function(alpha, r, g, b)
        local red, green, blue = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
        local scale = math.min(1, 104 / math.max(1, red, green, blue))
        return string.format("|c%s%02x%02x%02x", alpha,
            math.floor(red * scale), math.floor(green * scale), math.floor(blue * scale))
    end))
end


local function Trim(text)
    if not text then
        return ""
    end

    return (
        text
        :gsub("^%s+", "")
        :gsub("%s+$", "")
    )
end


local function NormalizeChannelName(name)
    if type(name) ~= "string" then
        return ""
    end

    return (
        name
        :lower()
        :gsub("[%s%-%_]", "")
    )
end


------------------------------------------------------------
-- PANEL SKIN
------------------------------------------------------------

local function HorizontalRule(parent, y, inset, role)
    local rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", inset, y)
    rule:SetPoint("TOPRIGHT", -inset, y)
    rule:SetHeight(1)
    SetTextureColor(rule, role or "border")
    return rule
end

local function SkinPanel(frame, background, border)
    frame._background = frame:CreateTexture(nil, "BACKGROUND")
    frame._background:SetAllPoints()
    SetTextureColor(frame._background, background)

    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetPoint(edge .. "LEFT")
        line:SetPoint(edge .. "RIGHT")
        line:SetHeight(1)
        SetTextureColor(line, border)
        frame["_border" .. (edge == "TOP" and "Top" or "Bottom")] = line
    end

    for _, edge in ipairs({ "LEFT", "RIGHT" }) do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetPoint("TOP" .. edge)
        line:SetPoint("BOTTOM" .. edge)
        line:SetWidth(1)
        SetTextureColor(line, border)
    end
end


------------------------------------------------------------
-- REALM TIME
------------------------------------------------------------

local function GetRealmTimeText()
    local calendarTime =
        C_DateAndTime.GetCurrentCalendarTime()

    if not calendarTime then
        return "--:--"
    end

    local hour =
        calendarTime.hour or 0

    local minute =
        calendarTime.minute or 0

    local suffix =
        hour >= 12
        and "PM"
        or "AM"

    hour = hour % 12

    if hour == 0 then
        hour = 12
    end

    return string.format(
        "%d:%02d %s",
        hour,
        minute,
        suffix
    )
end


------------------------------------------------------------
-- CLASSIFIED PARSING
------------------------------------------------------------

local function GetClassifiedType(message)
    local token, suffix = message:upper():match("^%s*([%w_]+)(.*)$")
    if token == "WTS" or token == "WTB" then
        return token
    end
    if (token == "LF" or token == "LFW") and suffix:find("[^%s:.,!?%-]") then
        return token
    end
end


local function GetTradeCategory(message)
    if message:find(
        "|Hitem:",
        1,
        true
    ) then
        return "ITEM"
    end

    return "OTHER"
end


------------------------------------------------------------
-- LFG PARSING
------------------------------------------------------------

local function IsLFGPrefix(message)
    if type(message) ~= "string" then
        return false
    end

    local upper =
        Trim(message):upper()

    if upper == "" then
        return false
    end

    local firstWord =
        upper:match("^(%S+)")

    if not firstWord then
        return false
    end

    --------------------------------------------------------
    -- Allow:
    --
    -- LFG
    -- LFG:
    -- LFG-
    -- LFM
    -- LFM:
    -- LF1M
    -- LF2M
    -- LF3M
    -- etc.
    --------------------------------------------------------

    firstWord =
        firstWord:gsub(
            "[:%,%.!%?%-]+$",
            ""
        )

    if firstWord == "LFG"
    or firstWord == "LFM" then
        return true
    end

    if firstWord:match(
        "^LF%d+M$"
    ) then
        return true
    end

    return false
end


------------------------------------------------------------
-- SEARCH TEXT
------------------------------------------------------------

local function StripChatMarkup(message)
    return (message:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function MakeSearchText(message, player, channel)
    return string.lower(
        StripChatMarkup(message or "")
        .. " "
        .. (player or "")
        .. " "
        .. (channel or "")
    )
end


------------------------------------------------------------
-- CHAT RULE MATCHING
------------------------------------------------------------

local function NormalizeChatText(text)
    return Trim(StripChatMarkup(text):gsub("%s+", " "))
end

local function CompileChatRule(text)
    if type(text) ~= "string" then
        return
    end
    text = NormalizeChatText(text)
    if not text:find("[^*%s]") then
        return
    end

    local key = text:lower()
    local rule = { text = text, key = key }
    local prefix, rest = key:match("^([^*]*)%*(.*)$")
    if prefix then
        rule.prefix = prefix
        rule.suffix = rest:match("([^*]*)$")
        rule.barePrefix = key:match("^([^*]+) %*+$")
        rule.parts = {}
        for part in rest:sub(1, #rest - #rule.suffix):gmatch("[^*]+") do
            table.insert(rule.parts, part)
        end
    end
    return rule
end

local function MatchesChatRule(text, rule)
    if not rule.prefix then
        return text:find(rule.key, 1, true) ~= nil
    end
    if text == rule.barePrefix then
        return true
    end

    -- Each wildcard can consume up to the next literal part. Leave room for the suffix.
    local position = #rule.prefix + 1
    local limit = #text - #rule.suffix
    if position > limit + 1 or text:sub(1, position - 1) ~= rule.prefix
        or text:sub(limit + 1) ~= rule.suffix then
        return false
    end
    for _, part in ipairs(rule.parts) do
        local _, last = text:find(part, position, true)
        if not last or last > limit then
            return false
        end
        position = last + 1
    end
    return true
end

local function MatchesAnyChatRule(text, rules)
    for _, rule in ipairs(rules) do
        if MatchesChatRule(text, rule) then
            return true
        end
    end
    return false
end

local function FindChatRule(rules, key)
    for index, rule in ipairs(rules) do
        if rule.key == key then
            return index
        end
    end
end


------------------------------------------------------------
-- SEARCH QUERY
------------------------------------------------------------

local function GetSearchQuery()
    if not searchBox then
        return ""
    end

    return string.lower(
        Trim(
            searchBox:GetText()
            or ""
        )
    )
end


------------------------------------------------------------
-- VIEW SECTIONS
------------------------------------------------------------

local function ViewSection(view)
    if view == "LFG" or view == "SERVICES" then
        return view
    end
    return "TRADE"
end


------------------------------------------------------------
-- BUTTON
------------------------------------------------------------

local function PaintButton(button)
    local background = "button"
    local foreground = button._quiet and "muted" or "text"
    if button._selected then
        background, foreground = "selected", "accent"
    elseif button._hover then
        background = button._close and "danger" or "buttonHover"
        foreground = "text"
    end

    SetTextureColor(button.background, background)
    SetTextureColor(button.bottomLine, button._selected and "accent" or "border")
    SetFontColor(button.label, foreground)
    button.bottomLine:SetHeight(button._selected and 2 or 1)
end

local function CreateFlatButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button:EnableMouse(true)

    button.background = button:CreateTexture(nil, "BACKGROUND")
    button.background:SetAllPoints()

    button.bottomLine = button:CreateTexture(nil, "ARTWORK")
    button.bottomLine:SetPoint("BOTTOMLEFT")
    button.bottomLine:SetPoint("BOTTOMRIGHT")

    button.label = CreateLabel(button, text)
    button.label:SetPoint("CENTER", 0, 1)

    button:SetScript("OnEnter", function(self)
        self._hover = true
        PaintButton(self)
    end)
    button:SetScript("OnLeave", function(self)
        self._hover = false
        PaintButton(self)
    end)
    PaintButton(button)
    return button
end

local function SetButtonSelected(button, selected)
    button._selected = selected
    PaintButton(button)
end


------------------------------------------------------------
-- SELECTED LISTING EXISTS?
------------------------------------------------------------

local function ListingStillExists(target)
    if not target then
        return false
    end

    for i = 1, #classifiedListings do
        if classifiedListings[i] == target then
            return true
        end
    end

    for i = 1, #lfgListings do
        if lfgListings[i] == target then
            return true
        end
    end

    return false
end


------------------------------------------------------------
-- FULL LISTING PANEL STATE
------------------------------------------------------------

local function ClearListingDetails()
    selectedListing = nil

    if detailMeta then
        detailMeta:SetText("")
    end

    if detailText then
        detailText:SetText("Select a listing to read its full message.")
        SetFontColor(detailText, "muted")
    end

    if detailScroll then
        detailScroll:SetVerticalScroll(0)
    end

    if detailContent
    and detailScroll then
        detailContent:SetHeight(
            math.max(
                1,
                detailScroll:GetHeight()
            )
        )
    end

    if whisperButton then
        whisperButton:Disable()
        whisperButton:SetAlpha(0.55)
    end
end


local detailLayoutPending = false

local function RefreshDetailHeight()
    if detailLayoutPending then
        return
    end

    detailLayoutPending = true
    C_Timer.After(0, function()
        detailLayoutPending = false
        detailContent:SetHeight(math.max(
            detailScroll:GetHeight(),
            detailText:GetStringHeight() + 8
        ))
        detailScroll:UpdateScrollChildRect()
        detailScroll:SetVerticalScroll(math.min(
            detailScroll:GetVerticalScroll(),
            detailScroll:GetVerticalScrollRange()
        ))
    end)
end


ShowListingDetails = function(listing)
    if not listing then
        ClearListingDetails()
        return
    end

    selectedListing =
        listing

    if whisperButton then
        whisperButton:Enable()
        whisperButton:SetAlpha(1)
    end

    detailMeta:SetText(
        listing.player
        .. "   |   "
        .. listing.channel
        .. (listing.shared and " (shared)" or "")
        .. "   |   "
        .. listing.timeText
    )

    detailText:SetText(DisplayMessage(listing.message))
    SetFontColor(detailText, "text")

    detailScroll:SetVerticalScroll(0)

    RefreshDetailHeight()
end


------------------------------------------------------------
-- WHISPER
------------------------------------------------------------

local function WhisperSelectedPlayer()
    if not selectedListing
    or not selectedListing.player then
        return
    end

    ChatFrameUtil.OpenChat(
        "/w "
        .. selectedListing.player
        .. " "
    )
end


------------------------------------------------------------
-- LISTING HISTORY
------------------------------------------------------------

local function IsListingMinutes(value)
    return type(value) == "number" and value >= 1 and value <= MAX_LISTING_MINUTES
        and math.floor(value) == value
end

local function GetListingCutoff(now)
    local minutes = settings and settings.listingLifetimeMinutes or DEFAULT_LISTING_LIFETIME
    return now - minutes * 60
end

local function CleanupList(list, cutoff)
    local changed = false
    for index = #list, 1, -1 do
        if list[index].postedAt <= cutoff then
            table.remove(list, index)
            changed = true
        end
    end
    return changed
end

local function CleanupListings(now)
    local cutoff = GetListingCutoff(now or GetServerTime())
    local changedClassifieds = CleanupList(classifiedListings, cutoff)
    local changedLFG = CleanupList(lfgListings, cutoff)
    if selectedListing and (changedClassifieds or changedLFG) and not ListingStillExists(selectedListing) then
        ClearListingDetails()
    end
    return changedClassifieds or changedLFG
end

local function MatchesListingMessage(existing, message, shared, signature)
    if listingSharing and (signature or existing.messageSignature) then
        local saved = existing.messageSignature or listingSharing.MessageSignature(existing.message)
        return saved and saved == (signature or listingSharing.MessageSignature(message))
    end
    return existing.message == message or ((shared or existing.shared)
        and StripChatMarkup(existing.message) == StripChatMarkup(message))
end

local function FindMatchingListing(list, message, player, listingType, isOwn, authorGUID, shared, signature)
    for index, existing in ipairs(list) do
        if existing.player == player and existing.listingType == listingType and existing.isOwn == isOwn
            and (not authorGUID or not existing.authorGUID or authorGUID == existing.authorGUID)
            and MatchesListingMessage(existing, message, shared, signature) then
            return index
        end
    end
end

local function AddListing(list, message, player, listingType, channel, kind, isOwn, authorGUID, postedAt, timeText, signature)
    local now = GetServerTime()
    local expired = CleanupListings(now)
    local shared = postedAt ~= nil
    local index = FindMatchingListing(list, message, player, listingType, isOwn, authorGUID, shared, signature)
    local existing = index and list[index]
    -- Give clocks a small tolerance for the same post, while allowing later reposts to refresh it.
    if shared and existing and postedAt <= existing.postedAt + 3 then
        if expired and mainFrame:IsShown() then
            RenderAll()
        end
        return
    end
    if existing and signature and not existing.messageSignature then
        -- The signature matched a full copy already in the list.
        message, signature = existing.message, nil
    end
    local freshBroadcast = not existing or now - existing.postedAt >= 10
    local alreadyAlerted = existing and existing.shared and not freshBroadcast
    local listing = index and table.remove(list, index) or {
        kind = kind,
        listingType = listingType,
        message = message,
        player = player,
        isOwn = isOwn,
    }
    listing.message = message
    listing.messageSignature = signature
    listing.category = kind == "TRADE" and GetTradeCategory(message) or nil
    listing.shared = shared or nil
    listing.authorGUID = authorGUID or listing.authorGUID
    listing.channel = channel
    listing.timeText = timeText or GetRealmTimeText()
    listing.postedAt = postedAt or now
    listing.searchText = MakeSearchText(message, player, channel)
    local position = 1
    while shared and list[position] and list[position].postedAt > listing.postedAt do
        position = position + 1
    end
    table.insert(list, position, listing)

    if selectedListing == listing then
        ShowListingDetails(listing)
    end
    if mainFrame:IsShown() and (expired or ViewSection(currentView) == kind) then
        RenderAll()
    end
    return listing, freshBroadcast, alreadyAlerted
end


------------------------------------------------------------
-- LISTING ROW
------------------------------------------------------------

local function PaintListingRow(row)
    local selected = row.listing == selectedListing
    local background = row._base
    if selected then
        background = "rowSelected"
    elseif row._hover then
        background = "rowHover"
    end
    SetTextureColor(row.background, background)
    SetTextureColor(row.accent, (selected or row._hover) and row._accent or background)
end

local function CreateListingRow(panel, index)
    local row = CreateFrame("Frame", nil, panel)
    local y = -ROW_TOP - (index - 1) * ROW_HEIGHT
    row:SetPoint("TOPLEFT", 8, y)
    row:SetPoint("TOPRIGHT", -18, y)
    row:SetHeight(ROW_HEIGHT - 3)
    row:EnableMouse(true)
    row:EnableMouseWheel(true)
    row:SetClipsChildren(true)
    row:SetHyperlinksEnabled(true)
    row._accent = panel.accentRole
    row._base = index % 2 == 1 and "row" or "rowAlt"

    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetPoint("TOPLEFT")
    row.accent:SetPoint("BOTTOMLEFT")
    row.accent:SetWidth(2)

    row.message = CreateLabel(row, "", "GameFontHighlight")
    row.message:SetPoint("TOPLEFT", 10, -5)
    row.message:SetPoint("TOPRIGHT", -9, -5)
    row.message:SetJustifyH("LEFT")
    row.message:SetWordWrap(false)

    row.age = CreateLabel(row, "", nil, "ageFresh")
    row.age:SetPoint("BOTTOMRIGHT", -9, 5)

    row.time = CreateLabel(row, "", nil, "dim")
    row.time:SetPoint("BOTTOMRIGHT", row.age, "BOTTOMLEFT", -4, 0)

    row.meta = CreateLabel(row, "", nil, "muted")
    row.meta:SetPoint("BOTTOMLEFT", 10, 5)
    row.meta:SetPoint("BOTTOMRIGHT", row.time, "BOTTOMLEFT", -8, 0)
    row.meta:SetJustifyH("LEFT")
    row.meta:SetWordWrap(false)

    row:SetScript("OnEnter", function(self)
        self._hover = true
        PaintListingRow(self)
    end)
    row:SetScript("OnLeave", function(self)
        self._hover = false
        PaintListingRow(self)
    end)
    row:SetScript("OnHide", function(self)
        self._hover = false
    end)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" and self.listing then
            ShowListingDetails(self.listing)
            RenderAll()
        end
    end)
    row:SetScript("OnHyperlinkClick", function(self, link, text, button)
        if self.listing then
            ShowListingDetails(self.listing)
            RenderAll()
        end
        SetItemRef(link, text, button)
    end)
    row:SetScript("OnMouseWheel", panel:GetScript("OnMouseWheel"))
    row:Hide()
    return row
end

local function SetVisibleRows(panel, count)
    if panel.visibleRows == count then
        return
    end
    for index = #panel.rows + 1, count do
        panel.rows[index] = CreateListingRow(panel, index)
    end
    for index = count + 1, panel.visibleRows do
        local row = panel.rows[index]
        row.listing = nil
        row:Hide()
    end
    panel.visibleRows = count
end

local function CreateListingsPanel(parent, section, title, emptyText, accentRole, badgeRole, listingType)
    local panel = CreateFrame("Frame", nil, parent)
    panel.section = section
    panel.listingType = listingType
    listingPanels[#listingPanels + 1] = panel
    panel.accentRole = accentRole
    panel.emptyState = emptyText
    panel.rows = {}
    panel.filteredListings = {}
    panel.visibleRows = 0
    panel.offset = 0
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    SkinPanel(panel, "panel", "border")

    local heading = CreateLabel(panel, title, "GameFontNormal", accentRole)
    heading:SetPoint("TOPLEFT", 13, -13)
    local badge = CreateFrame("Frame", nil, panel)
    badge:SetSize(42, 20)
    badge:SetPoint("TOPRIGHT", -11, -9)
    local badgeBackground = badge:CreateTexture(nil, "BACKGROUND")
    badgeBackground:SetAllPoints()
    SetTextureColor(badgeBackground, badgeRole)
    panel.count = CreateLabel(badge, "", nil, accentRole)
    panel.count:SetPoint("CENTER", 0, 1)

    HorizontalRule(panel, -36, 10)
    panel.emptyText = CreateLabel(panel, emptyText, "GameFontHighlight", "muted")
    panel.emptyText:SetPoint("CENTER", 0, 4)

    panel.range = CreateLabel(panel, "", nil, "dim")
    panel.range:SetPoint("BOTTOMLEFT", 13, 8)
    local function ScrollPanel(_, delta)
        panel.offset = math.max(0, panel.offset + (delta > 0 and -SCROLL_STEP or SCROLL_STEP))
        RenderListingPanel(panel)
    end
    panel:SetScript("OnMouseWheel", ScrollPanel)

    local scrollbar = CreateFrame("Slider", nil, panel)
    scrollbar:SetPoint("TOPRIGHT", -7, -ROW_TOP)
    scrollbar:SetPoint("BOTTOMRIGHT", -7, ROW_FOOTER)
    scrollbar:SetWidth(7)
    scrollbar:SetOrientation("VERTICAL")
    scrollbar:SetValueStep(1)
    scrollbar:SetObeyStepOnDrag(true)
    scrollbar:EnableMouse(true)
    scrollbar:EnableMouseWheel(true)
    scrollbar:SetScript("OnMouseWheel", ScrollPanel)
    scrollbar:Hide()
    panel.scrollbar = scrollbar

    local track = scrollbar:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("TOP")
    track:SetPoint("BOTTOM")
    track:SetWidth(3)
    SetTextureColor(track, "border")

    local thumb = scrollbar:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(6, 18)
    SetTextureColor(thumb, "borderBright")
    scrollbar:SetThumbTexture(thumb)
    scrollbar:SetScript("OnValueChanged", function(_, value)
        if not panel.updatingScroll then
            panel.offset = math.floor(value + 0.5)
            RenderListingPanel(panel)
        end
    end)
    return panel
end

local function UpdateListingAge(row, now)
    local minutes = math.max(0, math.floor((now - row.listing.postedAt) / 60))
    if minutes ~= row.ageMinutes then
        row.age:SetText(string.format("(%dm ago)", minutes))
        row.ageMinutes = minutes
    end
    local role = "ageFresh"
    if minutes >= settings.listingRedMinutes then
        role = "ageStale"
    elseif minutes >= settings.listingYellowMinutes then
        role = "ageOlder"
    end
    if role ~= row.ageRole then
        SetFontColor(row.age, role)
        row.ageRole = role
    end
end

RenderListingPanel = function(panel)
    local listings = panel.section == "LFG" and lfgListings or classifiedListings
    local query = GetSearchQuery()
    local category
    if panel.section == "TRADE" and (currentView == "ITEM" or currentView == "OTHER") then
        category = currentView
    end

    local filtered = panel.filteredListings
    for index = #filtered, 1, -1 do
        filtered[index] = nil
    end

    local available = 0
    for _, listing in ipairs(listings) do
        if not panel.listingType or listing.listingType == panel.listingType then
            available = available + 1
            local searchMatches = query == "" or listing.searchText:find(query, 1, true)
            if searchMatches and (not category or listing.category == category) then
                filtered[#filtered + 1] = listing
            end
        end
    end

    local total = #filtered
    local maxOffset = math.max(0, total - panel.visibleRows)
    panel.offset = math.min(panel.offset, maxOffset)
    panel.count:SetText(tostring(total))
    panel.emptyText:SetShown(total == 0)
    if total == 0 then
        panel.emptyText:SetText(available == 0 and panel.emptyState or "No matching listings.")
    end

    local scrollbar = panel.scrollbar
    panel.updatingScroll = true
    scrollbar:SetMinMaxValues(0, maxOffset)
    scrollbar:SetValue(panel.offset)
    scrollbar:SetShown(maxOffset > 0)
    panel.updatingScroll = false

    local now = GetServerTime()
    for index = 1, panel.visibleRows do
        local row = panel.rows[index]
        local listing = filtered[panel.offset + index]
        row.listing = listing
        if listing then
            row.message:SetText(DisplayMessage(listing.message))
            row.meta:SetText(listing.player .. "    /    " .. listing.channel .. (listing.shared and " (shared)" or ""))
            row.time:SetText(listing.timeText)
            UpdateListingAge(row, now)
            PaintListingRow(row)
            row:Show()
        else
            row:Hide()
        end
    end

    if total > panel.visibleRows then
        panel.range:SetText(string.format("%d-%d of %d",
            panel.offset + 1, panel.offset + panel.visibleRows, total))
    else
        panel.range:SetText("")
    end
end

------------------------------------------------------------
-- RENDER ALL
------------------------------------------------------------

RenderAll = function()
    CleanupListings()

    local section = ViewSection(currentView)
    for _, panel in ipairs(listingPanels) do
        local visible = panel.section == section
        panel:SetShown(visible)
        if visible then
            RenderListingPanel(panel)
        end
    end
end


local function ResetOffsets()
    for _, panel in ipairs(listingPanels) do
        panel.offset = 0
    end
end


------------------------------------------------------------
-- CHANGE VIEW
------------------------------------------------------------

local function SetView(viewName)
    local section = ViewSection(viewName)
    local trade = section == "TRADE"
    if trade then
        tradeView = viewName
    end
    if selectedListing and selectedListing.kind ~= section then
        ClearListingDetails()
    end

    currentView = viewName
    ResetOffsets()
    SetButtonSelected(filterButtons.TRADE, trade)
    SetButtonSelected(filterButtons.LFG, section == "LFG")
    SetButtonSelected(filterButtons.SERVICES, section == "SERVICES")
    filterBar:SetShown(trade)
    for _, name in ipairs({ "ALL", "ITEM", "OTHER" }) do
        SetButtonSelected(filterButtons[name], viewName == name)
    end
    RenderAll()
end


------------------------------------------------------------
-- CLEAR
------------------------------------------------------------

local function ClearListings()
    for index = #classifiedListings, 1, -1 do
        classifiedListings[index] = nil
    end

    for index = #lfgListings, 1, -1 do
        lfgListings[index] = nil
    end

    ResetOffsets()
    ClearListingDetails()
    RenderAll()
end


------------------------------------------------------------
-- MAIN FRAME
------------------------------------------------------------

mainFrame =
    CreateFrame(
        "Frame",
        "TradeWatchFrame", -- Keep the layout cache key for the saved window position.
        UIParent
    )

mainFrame:SetSize(
    WINDOW_WIDTH,
    WINDOW_HEIGHT
)

mainFrame:SetPoint("CENTER")
mainFrame:SetResizable(true)
mainFrame:Hide()

mainFrame:SetFrameStrata(
    "DIALOG"
)

mainFrame:SetClampedToScreen(false)

mainFrame:SetMovable(
    true
)

mainFrame:EnableMouse(
    true
)

mainFrame:SetToplevel(
    true
)

SkinPanel(
    mainFrame,
    "window",
    "borderBright"
)


------------------------------------------------------------
-- HEADER
------------------------------------------------------------

local header = CreateFrame("Frame", nil, mainFrame)
header:SetPoint("TOPLEFT", 1, -1)
header:SetPoint("TOPRIGHT", -1, -1)
header:SetHeight(53)
local headerFill = header:CreateTexture(nil, "BACKGROUND")
headerFill:SetAllPoints()
SetTextureColor(headerFill, "header")
HorizontalRule(header, -53, 0)

local brandIcon = header:CreateTexture(nil, "ARTWORK")
brandIcon:SetSize(31, 31)
brandIcon:SetPoint("LEFT", 17, 0)
brandIcon:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\minimap.tga")

local title = CreateLabel(header, ADDON_TITLE, "GameFontNormalLarge", "brand")
title:SetPoint("TOPLEFT", 59, -10)
local subtitle = CreateLabel(header, "Trade, services, and group listings", nil, "muted")
subtitle:SetPoint("TOPLEFT", 59, -31)

local closeButton = CreateFlatButton(header, "X", 27, 27)
closeButton._close = true
closeButton:SetPoint("RIGHT", -17, 0)
closeButton:SetScript("OnClick", function()
    mainFrame:Hide()
end)

local clearButton = CreateFlatButton(header, "Clear", 57, 27)
clearButton:SetPoint("RIGHT", closeButton, "LEFT", -7, 0)
clearButton:SetScript("OnClick", ClearListings)

local optionsButton = CreateFlatButton(header, "Options", 71, 27)
optionsButton:SetPoint("RIGHT", clearButton, "LEFT", -7, 0)
local ToggleOptions
optionsButton:SetScript("OnClick", function()
    ToggleOptions()
end)


------------------------------------------------------------
-- NAVIGATION AND SEARCH
------------------------------------------------------------

local toolbar = CreateFrame("Frame", nil, mainFrame)
toolbar:SetPoint("TOPLEFT", PANEL_MARGIN, -62)
toolbar:SetPoint("TOPRIGHT", -PANEL_MARGIN, -62)
toolbar:SetHeight(27)

filterButtons.TRADE = CreateFlatButton(toolbar, "Trade", 72, 27)
filterButtons.TRADE:SetPoint("TOPLEFT")
filterButtons.TRADE:SetScript("OnClick", function()
    SetView(tradeView)
end)

filterButtons.LFG = CreateFlatButton(toolbar, "Group Finder", 108, 27)
filterButtons.LFG:SetPoint("LEFT", filterButtons.TRADE, "RIGHT", 5, 0)
filterButtons.LFG:SetScript("OnClick", function()
    SetView("LFG")
end)

filterButtons.SERVICES = CreateFlatButton(toolbar, "LF & LFW", 86, 27)
filterButtons.SERVICES:SetPoint("LEFT", filterButtons.LFG, "RIGHT", 5, 0)
filterButtons.SERVICES:SetScript("OnClick", function()
    SetView("SERVICES")
end)

searchBox = CreateFrame("EditBox", nil, toolbar)
searchBox:SetPoint("TOPLEFT", filterButtons.SERVICES, "TOPRIGHT", 13, 0)
searchBox:SetPoint("TOPRIGHT")
searchBox:SetHeight(27)
searchBox:EnableMouse(true)
searchBox:SetFontObject(GameFontHighlightSmall)
searchBox:SetAutoFocus(false)
searchBox:SetMaxLetters(100)
searchBox:SetTextInsets(30, 34, 0, 0)
SkinPanel(searchBox, "field", "border")
SetFontColor(searchBox, "text")

local searchIcon = searchBox:CreateTexture(nil, "ARTWORK")
searchIcon:SetSize(13, 13)
searchIcon:SetPoint("LEFT", 9, 0)
searchIcon:SetAtlas("common-search-magnifyingglass")

local searchHint = CreateLabel(searchBox, "Search by item, player, or message", nil, "dim")
searchHint:SetPoint("LEFT", 30, 0)

local searchClear = CreateFlatButton(searchBox, "X", 21, 19)
searchClear:SetPoint("RIGHT", -4, 0)
searchClear:Hide()
searchClear:SetScript("OnClick", function()
    searchBox:SetText("")
    searchBox:SetFocus()
end)

local function UpdateSearchControl()
    local empty = searchBox:GetText() == ""
    searchHint:SetShown(empty and not searchBox:HasFocus())
    searchClear:SetShown(not empty)
    SetTextureColor(searchBox._borderBottom, searchBox:HasFocus() and "accent" or "border")
end

searchBox:SetScript("OnEditFocusGained", UpdateSearchControl)
searchBox:SetScript("OnEditFocusLost", UpdateSearchControl)
searchBox:SetScript("OnTextChanged", function()
    UpdateSearchControl()
    ResetOffsets()
    RenderAll()
end)
searchBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
end)
searchBox:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
end)

filterBar = CreateFrame("Frame", nil, mainFrame)
filterBar:SetPoint("TOPLEFT", PANEL_MARGIN, -95)
filterBar:SetPoint("TOPRIGHT", -PANEL_MARGIN, -95)
filterBar:SetHeight(21)

local filterLabel = CreateLabel(filterBar, "Show", nil, "muted")
filterLabel:SetPoint("LEFT", 0, 0)
local previousFilter
for _, filter in ipairs({ { "ALL", "All" }, { "ITEM", "Items" }, { "OTHER", "Other" } }) do
    local key = filter[1]
    local button = CreateFlatButton(filterBar, filter[2], 55, 21)
    if previousFilter then
        button:SetPoint("LEFT", previousFilter, "RIGHT", 4, 0)
    else
        button:SetPoint("LEFT", filterLabel, "RIGHT", 9, 0)
    end
    button:SetScript("OnClick", function()
        SetView(key)
    end)
    filterButtons[key] = button
    previousFilter = button
end


------------------------------------------------------------
-- LISTING PANELS
------------------------------------------------------------

local function CreateListingColumn(section, edge, title, emptyText, accent, badge, listingType)
    local panel = CreateListingsPanel(mainFrame, section, title, emptyText, accent, badge, listingType)
    local top = section == "TRADE" and TRADE_PANEL_TOP or OTHER_PANEL_TOP
    local inset = edge == "LEFT" and PANEL_MARGIN or -PANEL_MARGIN
    panel:SetPoint("TOP" .. edge, inset, -top)
    panel:SetPoint("BOTTOM" .. edge, inset, PANEL_BOTTOM)
end

CreateListingColumn("TRADE", "LEFT", "Selling", "No sell listings yet.", "sell", "sellSoft", "WTS")
CreateListingColumn("TRADE", "RIGHT", "Buying", "No buy listings yet.", "accent", "accentSoft", "WTB")
CreateListingColumn("SERVICES", "LEFT", "Looking For", "No LF listings yet.", "sell", "sellSoft", "LF")
CreateListingColumn("SERVICES", "RIGHT", "Looking for Work", "No LFW listings yet.", "accent", "accentSoft", "LFW")

local groupPanel = CreateListingsPanel(mainFrame, "LFG", "Group listings", "No group listings yet.", "group", "groupSoft")
groupPanel:SetPoint("TOPLEFT", PANEL_MARGIN, -OTHER_PANEL_TOP)
groupPanel:SetPoint("TOPRIGHT", -PANEL_MARGIN, -OTHER_PANEL_TOP)
groupPanel:SetPoint("BOTTOMLEFT", PANEL_MARGIN, PANEL_BOTTOM)


------------------------------------------------------------
-- FULL LISTING PANEL
------------------------------------------------------------

detailPanel = CreateFrame("Frame", nil, mainFrame)
detailPanel:SetPoint("BOTTOMLEFT", PANEL_MARGIN, PANEL_MARGIN)
detailPanel:SetPoint("BOTTOMRIGHT", -PANEL_MARGIN, PANEL_MARGIN)
detailPanel:SetHeight(DETAIL_HEIGHT)
SkinPanel(detailPanel, "panel", "border")

local detailHeader = detailPanel:CreateTexture(nil, "BACKGROUND", nil, 1)
detailHeader:SetPoint("TOPLEFT", 1, -1)
detailHeader:SetPoint("TOPRIGHT", -1, -1)
detailHeader:SetHeight(34)
SetTextureColor(detailHeader, "panelAlt")
HorizontalRule(detailPanel, -35, 0)

local detailTitle = CreateLabel(detailPanel, "Listing details", "GameFontNormal")
detailTitle:SetPoint("TOPLEFT", 13, -11)

whisperButton = CreateFlatButton(detailPanel, "Whisper", 73, 23)
whisperButton:SetPoint("TOPRIGHT", -8, -6)
whisperButton:SetScript("OnClick", WhisperSelectedPlayer)

detailMeta = CreateLabel(detailPanel, "", nil, "muted")
detailMeta:SetPoint("LEFT", detailTitle, "RIGHT", 14, 0)
detailMeta:SetPoint("RIGHT", whisperButton, "LEFT", -12, 0)
detailMeta:SetJustifyH("RIGHT")
detailMeta:SetWordWrap(false)

detailScroll = CreateFrame("ScrollFrame", nil, detailPanel)
detailScroll:SetPoint("TOPLEFT", 13, -46)
detailScroll:SetPoint("BOTTOMRIGHT", -13, 9)
detailScroll:EnableMouseWheel(true)

detailContent = CreateFrame("Frame", nil, detailScroll)
detailContent:SetWidth(WINDOW_WIDTH - 2 * PANEL_MARGIN - 26)
detailContent:SetHeight(1)
detailContent:SetHyperlinksEnabled(true)
detailScroll:SetScrollChild(detailContent)

detailText = CreateLabel(detailContent, "", "GameFontHighlight")
detailText:SetPoint("TOPLEFT")
detailText:SetPoint("TOPRIGHT")
detailText:SetJustifyH("LEFT")
detailText:SetJustifyV("TOP")
detailText:SetWordWrap(true)

detailScroll:SetScript("OnSizeChanged", function(_, width)
    detailContent:SetWidth(math.max(1, width - 2))
    RefreshDetailHeight()
end)


------------------------------------------------------------
-- DETAIL LINK CLICK
------------------------------------------------------------

detailContent:SetScript(
    "OnHyperlinkClick",
    function(
        self,
        link,
        text,
        button
    )
        SetItemRef(
            link,
            text,
            button
        )
    end
)


------------------------------------------------------------
-- DETAIL SCROLL
------------------------------------------------------------

detailScroll:SetScript(
    "OnMouseWheel",
    function(self, delta)
        local current =
            self:GetVerticalScroll()

        local maximum =
            self:GetVerticalScrollRange()

        local target =
            current
            - (
                delta * 25
            )

        if target < 0 then
            target = 0
        end

        if target > maximum then
            target = maximum
        end

        self:SetVerticalScroll(
            target
        )
    end
)


------------------------------------------------------------
-- WINDOW DRAGGING
------------------------------------------------------------

local function CenterWindow()
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint("CENTER")
end

local function Overlap(startA, lengthA, startB, lengthB)
    return math.min(startA + lengthA, startB + lengthB) - math.max(startA, startB)
end

local function KeepWindowReachable()
    local left, bottom, width, height = mainFrame:GetRect()
    local screenLeft, screenBottom, screenWidth, screenHeight = UIParent:GetRect()
    if not left or not screenLeft then
        return
    end

    -- Let the player put the window partly off-screen, while keeping a place to grab it.
    if Overlap(left, width, screenLeft, screenWidth) < 28
    or Overlap(bottom, height, screenBottom, screenHeight) < 28 then
        CenterWindow()
    end
end

local dragging = false
local detailLinkHovered = false

local function StartWindowDrag(surface, button)
    if button ~= "LeftButton" or (surface == detailContent and detailLinkHovered) then
        return
    end
    mainFrame:StartMoving()
    dragging = true
end

local function StopWindowDrag()
    if dragging then
        mainFrame:StopMovingOrSizing()
        dragging = false
        KeepWindowReachable()
    end
end

local function ReleaseWindowDrag(_, button)
    if button == "LeftButton" then
        StopWindowDrag()
    end
end

-- Interactive controls and listing rows handle their own clicks.
local dragSurfaces = { mainFrame, header, toolbar, filterBar, detailPanel, detailScroll, detailContent }
for _, panel in ipairs(listingPanels) do
    dragSurfaces[#dragSurfaces + 1] = panel
end
for _, surface in ipairs(dragSurfaces) do
    surface:EnableMouse(true)
    surface:SetScript("OnMouseDown", StartWindowDrag)
    surface:SetScript("OnMouseUp", ReleaseWindowDrag)
end

detailContent:SetScript("OnHyperlinkEnter", function()
    detailLinkHovered = true
end)
detailContent:SetScript("OnHyperlinkLeave", function()
    detailLinkHovered = false
end)


------------------------------------------------------------
-- MOVEMENT FADE
------------------------------------------------------------

local fadeElapsed = 0
local fadeAlpha = 1
local fadeTarget = 1

local function SetWindowAlpha(alpha)
    if alpha ~= fadeAlpha then
        mainFrame:SetAlpha(alpha)
        fadeAlpha = alpha
    end
end

local function ReadMovement()
    local taxi = UnitOnTaxi("player")
    if taxi == true or taxi == 1 then
        return false, true
    end
    return GetUnitSpeed("player") > 0, false
end

local function UpdateFadeTarget()
    fadeTarget = 1
    if type(GetUnitSpeed) ~= "function" or type(UnitOnTaxi) ~= "function" then
        return
    end

    local ok, moving, onTaxi = pcall(ReadMovement)
    if ok and onTaxi then
        SetWindowAlpha(1)
    elseif ok and moving then
        fadeTarget = settings.fadeOpacity
    end
end

local function StepWindowFade(_, elapsed)
    fadeElapsed = fadeElapsed + elapsed
    if fadeElapsed >= FADE_POLL_INTERVAL then
        fadeElapsed = 0
        UpdateFadeTarget()
    end

    local gap = fadeTarget - fadeAlpha
    if math.abs(gap) < 0.005 then
        SetWindowAlpha(fadeTarget)
    else
        SetWindowAlpha(fadeAlpha + gap * math.min(1, elapsed * FADE_RESPONSE))
    end
end

local function RefreshWindowFade()
    fadeElapsed = 0
    if settings and settings.fadeWhileMoving and mainFrame:IsVisible() then
        UpdateFadeTarget()
        SetWindowAlpha(fadeTarget)
        mainFrame:SetScript("OnUpdate", StepWindowFade)
    else
        mainFrame:SetScript("OnUpdate", nil)
        SetWindowAlpha(1)
    end
end


------------------------------------------------------------
-- WINDOW GEOMETRY
------------------------------------------------------------

local function LayoutWindow(_, width, height)
    local columnWidth = (width - 2 * PANEL_MARGIN - PANEL_GAP) / 2
    local listSpace = height - PANEL_BOTTOM - ROW_TOP - ROW_FOOTER
    local tradeRows = math.max(1, math.floor((listSpace - TRADE_PANEL_TOP) / ROW_HEIGHT))
    local otherRows = math.max(1, math.floor((listSpace - OTHER_PANEL_TOP) / ROW_HEIGHT))
    local rowsChanged = false
    for _, panel in ipairs(listingPanels) do
        local count = panel.section == "TRADE" and tradeRows or otherRows
        if panel.listingType then
            panel:SetWidth(columnWidth)
        end
        if panel.visibleRows ~= count then
            SetVisibleRows(panel, count)
            rowsChanged = true
        end
    end
    if rowsChanged and mainFrame:IsShown() then
        RenderAll()
    end
end

local function ApplyWindowSize(width, height)
    local maxWidth = math.max(MIN_WINDOW_WIDTH, UIParent:GetWidth())
    local maxHeight = math.max(MIN_WINDOW_HEIGHT, UIParent:GetHeight())
    if mainFrame.SetResizeBounds then
        mainFrame:SetResizeBounds(MIN_WINDOW_WIDTH, MIN_WINDOW_HEIGHT, maxWidth, maxHeight)
    else
        mainFrame:SetMinResize(MIN_WINDOW_WIDTH, MIN_WINDOW_HEIGHT)
        mainFrame:SetMaxResize(maxWidth, maxHeight)
    end

    mainFrame:SetSize(
        math.max(MIN_WINDOW_WIDTH, math.min(width, maxWidth)),
        math.max(MIN_WINDOW_HEIGHT, math.min(height, maxHeight))
    )
end

local function SaveWindowSize()
    if settings then
        settings.width, settings.height = mainFrame:GetSize()
    end
end

local resizeGrip = CreateFrame("Button", "AzerothClassifiedsResizeGrip", mainFrame)
resizeGrip:SetSize(18, 18)
resizeGrip:SetPoint("BOTTOMRIGHT", -3, 3)
resizeGrip:EnableMouse(true)

for _, length in ipairs({ 5, 9, 13 }) do
    local line = resizeGrip:CreateLine(nil, "OVERLAY")
    line:SetThickness(1.4)
    SetTextureColor(line, "accent")
    line:SetStartPoint("BOTTOMRIGHT", resizeGrip, -length, 2)
    line:SetEndPoint("BOTTOMRIGHT", resizeGrip, -2, length)
end

local resizing = false

local function StopResize()
    if resizing then
        mainFrame:StopMovingOrSizing()
        resizing = false
        SaveWindowSize()
    end
end

resizeGrip:SetScript("OnMouseDown", function(_, button)
    if button == "LeftButton" then
        mainFrame:StartSizing("BOTTOMRIGHT")
        resizing = true
    end
end)
resizeGrip:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" then
        StopResize()
    end
end)

mainFrame:SetScript("OnSizeChanged", LayoutWindow)
LayoutWindow(mainFrame, mainFrame:GetSize())
ClearListingDetails()
SetView("ALL")

mainFrame:SetScript("OnShow", function()
    ApplyWindowSize(mainFrame:GetSize())
    KeepWindowReachable()
    RefreshWindowFade()
    RenderAll()
end)
mainFrame:SetScript("OnHide", function()
    StopWindowDrag()
    StopResize()
    detailLinkHovered = false
    mainFrame:SetScript("OnUpdate", nil)
    SetWindowAlpha(1)
    searchBox:ClearFocus()
end)

local function ToggleWindow()
    mainFrame:SetShown(not mainFrame:IsShown())
end

if UISpecialFrames then
    table.insert(UISpecialFrames, mainFrame:GetName())
end


------------------------------------------------------------
-- MINIMAP BUTTON
------------------------------------------------------------

local minimapButton

local function PlaceMinimapButton()
    local angle = math.rad(settings.minimapAngle)
    local x, y = math.cos(angle), math.sin(angle)
    local radius = Minimap:GetWidth() / 2 + 5
    if GetMinimapShape and GetMinimapShape() ~= "ROUND" then
        radius = radius / math.max(math.abs(x), math.abs(y))
    end

    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function MoveMinimapButton()
    local mapX, mapY = Minimap:GetCenter()
    if not mapX or not mapY then
        return
    end

    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local atan2 = math.atan2 or math.atan
    settings.minimapAngle = math.deg(atan2(y / scale - mapY, x / scale - mapX)) % 360
    PlaceMinimapButton()
end

local function StopMinimapDrag(button)
    button:SetScript("OnUpdate", nil)
end

local function CreateMinimapButton()
    if not Minimap then
        return
    end

    local button = CreateFrame("Button", "AzerothClassifiedsMinimapButton", Minimap)
    minimapButton = button
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", button, "CENTER", 0, 1)
    icon:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\minimap.tga")

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            ToggleOptions()
        else
            ToggleWindow()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", MoveMinimapButton)
    end)
    button:SetScript("OnDragStop", StopMinimapDrag)
    button:SetScript("OnHide", function(self)
        StopMinimapDrag(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ADDON_TITLE, 0.96, 0.81, 0.54)
        GameTooltip:AddLine("Left-click to open or close", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Right-click for options", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Drag to move around the minimap", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    Minimap:HookScript("OnSizeChanged", PlaceMinimapButton)
    PlaceMinimapButton()
    button:SetShown(settings.showMinimap)
end


------------------------------------------------------------
-- OPTIONS
------------------------------------------------------------

local function CreateOptionCheck(panel, text, y, checked, onChange)
    local check = CreateFrame("CheckButton", nil, panel)
    check:SetPoint("TOPLEFT", 17, y)
    check:SetPoint("TOPRIGHT", -17, y)
    check:SetHeight(29)
    check:EnableMouse(true)

    local label = CreateLabel(check, text, "GameFontHighlight")
    label:SetPoint("LEFT", 0, 0)
    local track = check:CreateTexture(nil, "ARTWORK")
    track:SetSize(37, 18)
    track:SetPoint("RIGHT", -1, 0)
    local thumb = check:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 12)

    local function PaintCheck(value)
        SetTextureColor(track, value and "selected" or "borderBright")
        SetTextureColor(thumb, value and "accent" or "muted")
        thumb:ClearAllPoints()
        if value then
            thumb:SetPoint("RIGHT", track, "RIGHT", -3, 0)
        else
            thumb:SetPoint("LEFT", track, "LEFT", 3, 0)
        end
    end

    check:SetChecked(checked)
    PaintCheck(checked)
    check:SetScript("OnClick", function(self)
        local value = not not self:GetChecked()
        PaintCheck(value)
        onChange(value)
    end)
end

local function CreateOpacityControl(panel)
    local control = CreateFrame("Frame", nil, panel)
    control:SetPoint("TOPLEFT", 18, -218)
    control:SetPoint("TOPRIGHT", -18, -218)
    control:SetHeight(44)

    local label = CreateLabel(control, "Opacity while moving", nil, "muted")
    label:SetPoint("TOPLEFT", 0, 0)
    local valueLabel = CreateLabel(control, "", nil, "accent")
    valueLabel:SetPoint("TOPRIGHT", 0, 0)

    local slider = CreateFrame("Slider", nil, control)
    slider:SetPoint("TOPLEFT", 0, -14)
    slider:SetPoint("TOPRIGHT", 0, -14)
    slider:SetHeight(19)
    slider:EnableMouse(true)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(MIN_FADE_OPACITY * 100, 100)
    slider:SetValueStep(5)
    slider:SetObeyStepOnDrag(true)

    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    SetTextureColor(track, "borderBright")

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(8, 16)
    SetTextureColor(thumb, "accent")
    slider:SetThumbTexture(thumb)

    local function SetOpacity(_, value)
        local percent = math.floor(value + 0.5)
        settings.fadeOpacity = percent / 100
        valueLabel:SetText(string.format("%d%%", percent))
    end

    local percent = math.floor(settings.fadeOpacity * 100 + 0.5)
    slider:SetValue(percent)
    SetOpacity(slider, percent)
    slider:SetScript("OnValueChanged", SetOpacity)
    control:SetShown(settings.fadeWhileMoving)
    return control
end

local function RemoveMatchingListings(matches)
    local changed
    for _, listings in ipairs({ classifiedListings, lfgListings }) do
        for index = #listings, 1, -1 do
            local listing = listings[index]
            if matches(listing) then
                table.remove(listings, index)
                changed = true
                if listing == selectedListing then
                    ClearListingDetails()
                end
            end
        end
    end
    if changed then
        ResetOffsets()
        RenderAll()
    end
end

local function CreateChatRules()
    local panel = CreateFrame("Frame", "AzerothClassifiedsChatRules", UIParent)
    panel:SetSize(452, 354)
    panel:SetFrameStrata("FULLSCREEN_DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    SkinPanel(panel, "window", "borderBright")

    local title = CreateLabel(panel, "Chat Rules", "GameFontNormalLarge", "brand")
    title:SetPoint("TOPLEFT", 17, -14)
    local close = CreateFlatButton(panel, "X", 25, 25)
    close._close = true
    close:SetPoint("TOPRIGHT", -13, -11)
    close:SetScript("OnClick", function() panel:Hide() end)
    HorizontalRule(panel, -46, 0)

    local notify = CreateFlatButton(panel, "Notifications", 106, 25)
    notify:SetPoint("TOPLEFT", 17, -56)
    local ignore = CreateFlatButton(panel, "Ignore", 78, 25)
    ignore:SetPoint("LEFT", notify, "RIGHT", 5, 0)
    local description = CreateLabel(panel, "", nil, "muted")
    description:SetPoint("TOPLEFT", 17, -92)
    local hint = CreateLabel(panel, "Use * for any text, for example WTB port *", nil, "dim")
    hint:SetPoint("TOPLEFT", 17, -110)

    local save = CreateFlatButton(panel, "Add", 63, 26)
    save:SetPoint("TOPRIGHT", -17, -133)
    local new = CreateFlatButton(panel, "New", 52, 26)
    new:SetPoint("RIGHT", save, "LEFT", -5, 0)
    local input = CreateFrame("EditBox", nil, panel)
    input:SetHeight(26)
    input:EnableMouse(true)
    input:SetAutoFocus(false)
    input:SetFontObject(GameFontHighlightSmall)
    input:SetMaxLetters(CHAT_RULE_MAX_LENGTH)
    input:SetTextInsets(8, 8, 0, 0)
    SkinPanel(input, "field", "border")
    SetFontColor(input, "text")
    local placeholder = CreateLabel(input, "Enter a keyword or pattern", nil, "dim")
    placeholder:SetPoint("LEFT", 8, 0)
    local status = CreateLabel(panel, "", nil, "muted")
    status:SetPoint("TOPLEFT", 17, -166)

    local empty = CreateLabel(panel, "", nil, "dim")
    empty:SetPoint("TOPLEFT", 17, -194)
    local previous = CreateFlatButton(panel, "Previous", 65, 25)
    previous:SetPoint("BOTTOMLEFT", 17, 9)
    local nextPage = CreateFlatButton(panel, "Next", 55, 25)
    nextPage:SetPoint("LEFT", previous, "RIGHT", 5, 0)
    local range = CreateLabel(panel, "", nil, "dim")
    range:SetPoint("LEFT", nextPage, "RIGHT", 8, 0)
    local remove = CreateFlatButton(panel, "Remove", 68, 25)
    remove:SetPoint("BOTTOMRIGHT", -17, 9)

    local kind, page, selected = "notify", 1, nil
    local rows = {}
    local function Refresh()
        local rules = chatRules[kind]
        local pageCount = math.max(1, math.ceil(#rules / CHAT_RULE_PAGE_SIZE))
        page = math.min(page, pageCount)
        for offset, row in ipairs(rows) do
            local index = (page - 1) * CHAT_RULE_PAGE_SIZE + offset
            local rule = rules[index]
            row.ruleIndex = rule and index
            if rule then
                row.label:SetText((rule.text:gsub("|", "||")))
                SetButtonSelected(row, index == selected)
            end
            row:SetShown(rule ~= nil)
        end

        SetButtonSelected(notify, kind == "notify")
        SetButtonSelected(ignore, kind == "ignore")
        local notifications = kind == "notify"
        description:SetText(notifications and "Matches play a sound and show a local chat alert."
            or "Matches are skipped in listings and notifications.")
        empty:SetText(notifications and "No notification rules yet." or "No ignore rules yet.")
        empty:SetShown(#rules == 0)
        save.label:SetText(selected and "Save" or "Add")
        input:ClearAllPoints()
        input:SetPoint("TOPLEFT", 17, -133)
        input:SetPoint("RIGHT", selected and new or save, "LEFT", -5, 0)
        new:SetShown(selected ~= nil)
        remove:SetShown(selected ~= nil)
        previous:SetShown(pageCount > 1)
        nextPage:SetShown(pageCount > 1)
        previous:SetEnabled(page > 1)
        nextPage:SetEnabled(page < pageCount)
        previous:SetAlpha(page > 1 and 1 or 0.5)
        nextPage:SetAlpha(page < pageCount and 1 or 0.5)
        range:SetText(pageCount > 1 and string.format("%d / %d", page, pageCount) or "")
    end

    local function SelectRule(index)
        selected = index
        input:ClearFocus()
        input:SetText(index and chatRules[kind][index].text or "")
        status:SetText("")
        Refresh()
    end

    for offset = 1, CHAT_RULE_PAGE_SIZE do
        local row = CreateFlatButton(panel, "", 418, 22)
        row:SetPoint("TOPLEFT", 17, -186 - (offset - 1) * 25)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", 8, 0)
        row.label:SetPoint("RIGHT", -8, 0)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
        row:SetScript("OnClick", function(self) SelectRule(self.ruleIndex) end)
        rows[offset] = row
    end

    local function SaveRule()
        local rule = CompileChatRule(input:GetText())
        if not rule then
            status:SetText("Enter a keyword or a pattern containing text.")
            return
        end
        local rules = chatRules[kind]
        local duplicate = FindChatRule(rules, rule.key)
        if duplicate and duplicate ~= selected then
            status:SetText("That rule is already in this list.")
            return
        end
        local index = selected or (#rules + 1)
        rules[index] = rule
        settings.chatRules[kind][index] = rule.text
        if kind == "ignore" then
            RemoveMatchingListings(function(listing)
                return MatchesChatRule(NormalizeChatText(listing.message):lower(), rule)
            end)
        end
        page = math.ceil(index / CHAT_RULE_PAGE_SIZE)
        local edited = selected ~= nil
        SelectRule(nil)
        status:SetText(edited and "Rule updated." or "Rule added.")
    end

    local function ChangeTab(tab)
        kind, page = tab, 1
        SelectRule(nil)
    end
    notify:SetScript("OnClick", function() ChangeTab("notify") end)
    ignore:SetScript("OnClick", function() ChangeTab("ignore") end)
    new:SetScript("OnClick", function() SelectRule(nil) end)
    save:SetScript("OnClick", SaveRule)
    input:SetScript("OnEnterPressed", SaveRule)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local function UpdateInput()
        local focused = input:HasFocus()
        placeholder:SetShown(not focused and input:GetText() == "")
        SetTextureColor(input._borderBottom, focused and "accent" or "border")
    end
    input:SetScript("OnTextChanged", UpdateInput)
    input:SetScript("OnEditFocusGained", UpdateInput)
    input:SetScript("OnEditFocusLost", UpdateInput)
    panel:SetScript("OnHide", function() SelectRule(nil) end)
    previous:SetScript("OnClick", function()
        page = math.max(1, page - 1)
        SelectRule(nil)
    end)
    nextPage:SetScript("OnClick", function()
        page = page + 1
        SelectRule(nil)
    end)
    remove:SetScript("OnClick", function()
        if selected then
            table.remove(chatRules[kind], selected)
            table.remove(settings.chatRules[kind], selected)
            SelectRule(nil)
            status:SetText("Rule removed.")
        end
    end)

    SelectRule(nil)
    UpdateInput()
    if UISpecialFrames then
        table.insert(UISpecialFrames, panel:GetName())
    end
    return panel
end

local optionsPanel
local chatRulesPanel

local function ShowOptionsPanel(panel)
    searchBox:ClearFocus()
    panel:ClearAllPoints()
    local anchor = mainFrame:IsShown() and mainFrame or UIParent
    panel:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    panel:Show()
end

local function ToggleChatRules()
    chatRulesPanel = chatRulesPanel or CreateChatRules()
    if chatRulesPanel:IsShown() then
        chatRulesPanel:Hide()
        return
    end
    if optionsPanel then
        optionsPanel:Hide()
    end
    ShowOptionsPanel(chatRulesPanel)
end

local function CreateListingOptions(panel)
    local title = CreateLabel(panel, "Listings", "GameFontNormal")
    title:SetPoint("TOPLEFT", 17, -349)
    local units = CreateLabel(panel, "Minutes", nil, "muted")
    units:SetPoint("TOPRIGHT", -17, -351)

    local fields = {
        { key = "listingLifetimeMinutes", label = "Remove after", role = "muted" },
        { key = "listingYellowMinutes", label = "Yellow after", role = "ageOlder" },
        { key = "listingRedMinutes", label = "Red after", role = "ageStale" },
    }
    for index, field in ipairs(fields) do
        local x = 17 + (index - 1) * 78
        local label = CreateLabel(panel, field.label, nil, field.role)
        label:SetPoint("TOPLEFT", x, -376)
        local input = CreateFrame("EditBox", nil, panel)
        input:SetSize(65, 25)
        input:SetPoint("TOPLEFT", x, -393)
        input:EnableMouse(true)
        input:SetAutoFocus(false)
        input:SetFontObject(GameFontHighlightSmall)
        input:SetTextInsets(8, 8, 0, 0)
        input:SetNumeric(true)
        input:SetMaxLetters(3)
        SkinPanel(input, "field", "border")
        SetFontColor(input, "text")
        field.input = input
    end

    local status = CreateLabel(panel, "", nil, "ageStale")
    status:SetPoint("TOPLEFT", 17, -425)
    local apply = CreateFlatButton(panel, "Apply", 69, 25)
    apply:SetPoint("TOPRIGHT", -17, -393)
    local function ApplyListingOptions()
        local lifetime = tonumber(fields[1].input:GetText())
        local yellow = tonumber(fields[2].input:GetText())
        local red = tonumber(fields[3].input:GetText())
        if not (IsListingMinutes(lifetime) and IsListingMinutes(yellow) and IsListingMinutes(red)) then
            status:SetText("Enter whole minutes from 1 to " .. MAX_LISTING_MINUTES .. ".")
            return
        end
        if red <= yellow then
            status:SetText("Red must start after yellow.")
            return
        end
        for _, field in ipairs(fields) do
            field.input:ClearFocus()
        end
        settings.listingLifetimeMinutes = lifetime
        settings.listingYellowMinutes = yellow
        settings.listingRedMinutes = red
        status:SetText("")
        RenderAll()
    end
    apply:SetScript("OnClick", ApplyListingOptions)
    for _, field in ipairs(fields) do
        field.input:SetScript("OnEnterPressed", ApplyListingOptions)
        field.input:SetScript("OnEscapePressed", field.input.ClearFocus)
    end
    CreateOptionCheck(panel, "Share public listings", -442, settings.shareListings, function(enabled)
        settings.shareListings = enabled
        if listingSharing then
            listingSharing.SetEnabled(enabled)
        end
        if not enabled then
            RemoveMatchingListings(function(listing) return listing.shared end)
        end
    end)
    panel:SetScript("OnShow", function()
        for _, field in ipairs(fields) do
            field.input:SetText(tostring(settings[field.key]))
        end
        status:SetText("")
    end)
end

local function CreateOptions()
    local panel = CreateFrame("Frame", "AzerothClassifiedsOptions", UIParent)
    panel:SetSize(338, 518)
    panel:SetFrameStrata("FULLSCREEN_DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    SkinPanel(panel, "window", "borderBright")

    local title = CreateLabel(panel, ADDON_TITLE .. " Options", "GameFontNormalLarge", "brand")
    title:SetPoint("TOPLEFT", 17, -14)
    local close = CreateFlatButton(panel, "X", 25, 25)
    close._close = true
    close:SetPoint("TOPRIGHT", -13, -11)
    close:SetScript("OnClick", function()
        panel:Hide()
    end)
    HorizontalRule(panel, -46, 0)

    local appearance = CreateLabel(panel, "Appearance", "GameFontNormal")
    appearance:SetPoint("TOPLEFT", 17, -60)
    local themeLabel = CreateLabel(panel, "Theme", nil, "muted")
    themeLabel:SetPoint("TOPLEFT", 18, -93)
    local dark = CreateFlatButton(panel, "Dark", 71, 27)
    local light = CreateFlatButton(panel, "Light", 71, 27)
    light:SetPoint("TOPRIGHT", -17, -85)
    dark:SetPoint("RIGHT", light, "LEFT", -4, 0)

    local function ShowTheme(name)
        settings.theme = name
        ApplyTheme(name)
        SetButtonSelected(dark, name == "dark")
        SetButtonSelected(light, name == "light")
        if selectedListing then
            detailText:SetText(DisplayMessage(selectedListing.message))
            RefreshDetailHeight()
        end
        RenderAll()
    end
    dark:SetScript("OnClick", function() ShowTheme("dark") end)
    light:SetScript("OnClick", function() ShowTheme("light") end)
    SetButtonSelected(dark, settings.theme == "dark")
    SetButtonSelected(light, settings.theme == "light")

    HorizontalRule(panel, -125, 17)
    local windowTitle = CreateLabel(panel, "Window", "GameFontNormal")
    windowTitle:SetPoint("TOPLEFT", 17, -139)

    CreateOptionCheck(panel, "Show the minimap button", -158, settings.showMinimap, function(shown)
        settings.showMinimap = shown
        if minimapButton then
            minimapButton:SetShown(shown)
        end
    end)

    local opacityControl = CreateOpacityControl(panel)
    CreateOptionCheck(panel, "Fade while moving", -188, settings.fadeWhileMoving, function(enabled)
        settings.fadeWhileMoving = enabled
        opacityControl:SetShown(enabled)
        RefreshWindowFade()
    end)

    HorizontalRule(panel, -262, 17)
    local chatTitle = CreateLabel(panel, "Chat", "GameFontNormal")
    chatTitle:SetPoint("TOPLEFT", 17, -276)
    CreateOptionCheck(panel, "Hide your own messages", -295, settings.hideOwnMessages, function(enabled)
        settings.hideOwnMessages = enabled
        if enabled then
            RemoveMatchingListings(function(listing)
                return listing.isOwn
            end)
        end
    end)

    HorizontalRule(panel, -333, 17)
    CreateListingOptions(panel)
    HorizontalRule(panel, -478, 0)
    local reset = CreateFlatButton(panel, "Reset Window", 112, 25)
    reset:SetPoint("BOTTOMLEFT", 17, 8)
    reset:SetScript("OnClick", function()
        ApplyWindowSize(WINDOW_WIDTH, WINDOW_HEIGHT)
        CenterWindow()
        SaveWindowSize()
    end)
    local rules = CreateFlatButton(panel, "Chat Rules", 100, 25)
    rules:SetPoint("BOTTOMRIGHT", -17, 8)
    rules:SetScript("OnClick", ToggleChatRules)

    if UISpecialFrames then
        table.insert(UISpecialFrames, panel:GetName())
    end
    return panel
end

ToggleOptions = function()
    optionsPanel = optionsPanel or CreateOptions()
    if optionsPanel:IsShown() then
        optionsPanel:Hide()
        return
    end

    if chatRulesPanel then
        chatRulesPanel:Hide()
    end
    ShowOptionsPanel(optionsPanel)
end


------------------------------------------------------------
-- SETTINGS INITIALIZATION
------------------------------------------------------------

local function IsFiniteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function LoadSettings()
    if type(AzerothClassifiedsDB) ~= "table" then
        AzerothClassifiedsDB = {}
    end
    settings = AzerothClassifiedsDB
    settings.theme = settings.theme == "light" and "light" or "dark"
    ApplyTheme(settings.theme)
    settings.width = IsFiniteNumber(settings.width) and settings.width > 0 and settings.width or WINDOW_WIDTH
    settings.height = IsFiniteNumber(settings.height) and settings.height > 0 and settings.height or WINDOW_HEIGHT
    settings.minimapAngle = IsFiniteNumber(settings.minimapAngle) and settings.minimapAngle % 360 or MINIMAP_ANGLE
    settings.showMinimap = settings.showMinimap ~= false
    settings.fadeWhileMoving = settings.fadeWhileMoving ~= false
    settings.hideOwnMessages = settings.hideOwnMessages ~= false
    settings.shareListings = settings.shareListings ~= false
    if not IsListingMinutes(settings.listingLifetimeMinutes) then
        settings.listingLifetimeMinutes = DEFAULT_LISTING_LIFETIME
    end
    if not (IsListingMinutes(settings.listingYellowMinutes) and IsListingMinutes(settings.listingRedMinutes))
        or settings.listingRedMinutes <= settings.listingYellowMinutes then
        settings.listingYellowMinutes = DEFAULT_LISTING_YELLOW
        settings.listingRedMinutes = DEFAULT_LISTING_RED
    end
    local opacity = IsFiniteNumber(settings.fadeOpacity) and settings.fadeOpacity or DEFAULT_FADE_OPACITY
    settings.fadeOpacity = math.min(1, math.max(MIN_FADE_OPACITY, opacity))
    local savedRules = type(settings.chatRules) == "table" and settings.chatRules or {}
    settings.chatRules = {}
    for kind, rules in pairs(chatRules) do
        local saved = {}
        settings.chatRules[kind] = saved
        if type(savedRules[kind]) == "table" then
            for _, text in ipairs(savedRules[kind]) do
                local rule = CompileChatRule(text)
                if rule and not FindChatRule(rules, rule.key) then
                    table.insert(rules, rule)
                    table.insert(saved, rule.text)
                end
            end
        end
    end
    ApplyWindowSize(settings.width, settings.height)
    CreateMinimapButton()
end


------------------------------------------------------------
-- CHAT EVENT FRAME
------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("CHAT_MSG_CHANNEL")
eventFrame:RegisterEvent("CHAT_MSG_SAY")
eventFrame:RegisterEvent("CHAT_MSG_YELL")
for _, event in ipairs({
    "CHAT_MSG_EMOTE", "CHAT_MSG_WHISPER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
}) do
    eventFrame:RegisterEvent(event)
end

local publicChat = { CHAT_MSG_SAY = "Say", CHAT_MSG_YELL = "Yell" }
local zoneChannels = { [1] = "General", [2] = "Trade" }
local namedChannels = {
    general = "General",
    trade = "Trade",
    world = "World",
    lookingforgroup = "LookingForGroup",
}
local tradeSources = { General = true, Trade = true, Say = true, Yell = true }

local function GetChatSource(event, ...)
    if event ~= "CHAT_MSG_CHANNEL" then
        return publicChat[event]
    end

    local zoneChannelID = select(7, ...)
    local zone = not issecretvalue(zoneChannelID) and zoneChannels[zoneChannelID]
    if zone then
        return zone
    end

    local baseName = select(9, ...)
    if not issecretvalue(baseName) then
        return namedChannels[NormalizeChannelName(baseName)]
    end
end

local function IsOwnChatAuthor(author, authorGUID)
    if not issecretvalue(authorGUID) and type(authorGUID) == "string" and authorGUID ~= "" then
        local playerGUID = UnitGUID and UnitGUID("player")
        if not issecretvalue(playerGUID) and type(playerGUID) == "string" and playerGUID ~= "" then
            return authorGUID == playerGUID
        end
    end

    local fullName = GetUnitName and GetUnitName("player", true)
    if not issecretvalue(fullName) and type(fullName) == "string" and fullName:lower() == author:lower() then
        return true
    end
    local nameAPI = UnitFullName or UnitName
    if not nameAPI then
        return false
    end
    local name, realm = nameAPI("player")
    if issecretvalue(name) or type(name) ~= "string" or name == "" then
        return false
    end
    author, name = author:lower(), name:lower()
    if author == name then
        return true
    end
    return not issecretvalue(realm) and type(realm) == "string" and realm ~= ""
        and author == name .. "-" .. realm:lower()
end

local function GetListingScope()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if issecretvalue(faction) or (faction ~= "Alliance" and faction ~= "Horde") then
        return
    end

    local rules = Enum and Enum.GameRule
    if not (rules and C_GameRules and C_GameRules.IsGameRuleActive) then
        return
    end
    local flags = {}
    for _, name in ipairs({ "PvPRuleset", "RPRuleset", "HardcoreRuleset" }) do
        local rule = rules[name]
        if rule == nil then
            return
        end
        local ok, active = pcall(C_GameRules.IsGameRuleActive, rule)
        if not ok or issecretvalue(active) or type(active) ~= "boolean" then
            return
        end
        flags[#flags + 1] = active and "1" or "0"
    end

    local region = GetCurrentRegion and GetCurrentRegion()
    if issecretvalue(region) or not IsFiniteNumber(region) or region <= 0 then
        region = nil
    end

    local scope
    local regionalNames = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()
    if not issecretvalue(regionalNames) and regionalNames == true then
        -- Forever uses one regional world per ruleset. A layer name is not a persistent realm.
        if region then
            scope = "region:" .. region
        end
    else
        local realm = GetRealmName and GetRealmName()
        if not issecretvalue(realm) and type(realm) == "string" and realm ~= "" then
            scope = "realm:" .. (region or 0) .. ":" .. realm:lower()
        end
    end
    if scope then
        return scope .. ":" .. table.concat(flags) .. ":" .. faction
    end
end

local function ReadSavedListings(list, cutoff, now, isLFG)
    local valid = {}
    if type(list) == "table" then
        for _, listing in ipairs(list) do
            if type(listing) == "table" and IsFiniteNumber(listing.postedAt)
                and listing.postedAt > cutoff and listing.postedAt <= now + 60
                and type(listing.message) == "string" and type(listing.player) == "string"
                and type(listing.channel) == "string" and type(listing.timeText) == "string" then
                local kind, direction = listing.kind, listing.listingType
                if (isLFG and kind == "LFG" and direction == nil)
                    or (not isLFG and ((kind == "TRADE" and (direction == "WTS" or direction == "WTB"))
                        or (kind == "SERVICES" and (direction == "LF" or direction == "LFW")))) then
                    valid[#valid + 1] = listing
                end
            end
        end
    end
    return valid
end

local function RestoreListings(list, saved)
    local hasLiveListings = #list > 0
    for _, listing in ipairs(saved) do
        if type(listing.authorGUID) ~= "string" or listing.authorGUID == "" then
            listing.authorGUID = nil
        end
        listing.isOwn = IsOwnChatAuthor(listing.player, listing.authorGUID)
        local ignored = #chatRules.ignore > 0
            and MatchesAnyChatRule(NormalizeChatText(listing.message):lower(), chatRules.ignore)
        if not (ignored or (settings.hideOwnMessages and listing.isOwn)
            or (listing.shared and not settings.shareListings))
            and (not hasLiveListings or not FindMatchingListing(list, listing.message, listing.player,
                listing.listingType, listing.isOwn, listing.authorGUID, listing.shared, listing.messageSignature)) then
            listing.category = listing.kind == "TRADE" and GetTradeCategory(listing.message) or nil
            listing.searchText = MakeSearchText(listing.message, listing.player, listing.channel)
            list[#list + 1] = listing
        end
    end
end

local function LoadListingHistory(scope)
    if type(settings.listingHistory) ~= "table" then
        settings.listingHistory = {}
    end
    local now = GetServerTime()
    local cutoff = GetListingCutoff(now)
    for key, history in pairs(settings.listingHistory) do
        if type(history) == "table" then
            history.classified = ReadSavedListings(history.classified, cutoff, now, false)
            history.lfg = ReadSavedListings(history.lfg, cutoff, now, true)
            if #history.classified == 0 and #history.lfg == 0 then
                settings.listingHistory[key] = nil
            end
        else
            settings.listingHistory[key] = nil
        end
    end

    local saved = settings.listingHistory[scope]
    if saved then
        RestoreListings(classifiedListings, saved.classified)
        RestoreListings(lfgListings, saved.lfg)
    end
    settings.listingHistory[scope] = { classified = classifiedListings, lfg = lfgListings }
    if mainFrame:IsShown() then
        RenderAll()
    end
end

local function AlertChatMatch(message, player)
    print("|cfff3cc87" .. ADDON_TITLE .. "|r " .. player .. ": " .. message)
    local sound = SOUNDKIT and (SOUNDKIT.TELL_MESSAGE or SOUNDKIT.RAID_WARNING)
    if sound and PlaySound then
        PlaySound(sound, "Master")
    end
end

local function CheckChatRules(message)
    if #chatRules.ignore == 0 and #chatRules.notify == 0 then
        return true, false
    end
    local text = NormalizeChatText(message):lower()
    if not MatchesAnyChatRule(text, chatRules.ignore) then
        return true, MatchesAnyChatRule(text, chatRules.notify)
    end
    return false, false
end

local function RecordListing(message, player, channel, isOwn, authorGUID, postedAt, timeText, signature)
    local listingType = GetClassifiedType(message)
    if listingType == "LF" or listingType == "LFW" then
        return AddListing(classifiedListings, message, player, listingType, channel, "SERVICES",
            isOwn, authorGUID, postedAt, timeText, signature)
    elseif listingType and tradeSources[channel] then
        return AddListing(classifiedListings, message, player, listingType, channel, "TRADE",
            isOwn, authorGUID, postedAt, timeText, signature)
    elseif channel == "LookingForGroup" or IsLFGPrefix(message) then
        return AddListing(lfgListings, message, player, nil, channel, "LFG",
            isOwn, authorGUID, postedAt, timeText, signature)
    end
end

local function ReceiveSharedListing(message, player, channel, postedAt, timeText, signature)
    local isOwn = IsOwnChatAuthor(player)
    if (settings.hideOwnMessages and isOwn) or postedAt <= GetListingCutoff(GetServerTime()) then
        return
    end
    local allowed, notify = CheckChatRules(message)
    if allowed and RecordListing(message, player, channel, isOwn, nil, postedAt, timeText, signature) and notify then
        AlertChatMatch(message, player)
    end
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON_NAME then
            LoadSettings()
            self:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        local scope = settings and GetListingScope()
        if scope then
            LoadListingHistory(scope)
            if listingSharing then
                listingSharing.Start(scope, ReceiveSharedListing, IsOwnChatAuthor, settings.shareListings)
            end
            self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        end
        return
    end

    local message, player = ...
    if issecretvalue(message) or issecretvalue(player) then
        return
    end
    if not settings or type(message) ~= "string" or type(player) ~= "string" then
        return
    end

    local authorGUID = select(12, ...)
    if issecretvalue(authorGUID) or type(authorGUID) ~= "string" or authorGUID == "" then
        authorGUID = nil
    end
    local isOwn = IsOwnChatAuthor(player, authorGUID)
    if isOwn and settings.hideOwnMessages then
        return
    end

    local allowed, notify = CheckChatRules(message)
    if not allowed then
        return
    end

    local channel = GetChatSource(event, ...)
    local listing, freshBroadcast, alreadyAlerted
    if channel then
        listing, freshBroadcast, alreadyAlerted = RecordListing(message, player, channel, isOwn, authorGUID)
    end
    if notify and not alreadyAlerted then
        AlertChatMatch(message, player)
    end
    if listingSharing and event == "CHAT_MSG_CHANNEL" then
        listingSharing.Observe(player, channel)
        if listing and freshBroadcast then
            listingSharing.Publish(listing)
        end
    end
end)


------------------------------------------------------------
-- SHARED CLEANUP LOOP
------------------------------------------------------------

local function CleanupLoop()
    local now = GetServerTime()
    if listingSharing then
        listingSharing.Tick(now)
    end
    local changed = CleanupListings(now)
    if mainFrame:IsShown() then
        if changed then
            RenderAll()
        else
            for _, panel in ipairs(listingPanels) do
                if panel:IsShown() then
                    for index = 1, panel.visibleRows do
                        local row = panel.rows[index]
                        if row.listing then
                            UpdateListingAge(row, now)
                        end
                    end
                end
            end
        end
    end
    C_Timer.After(CLEANUP_INTERVAL, CleanupLoop)
end

C_Timer.After(CLEANUP_INTERVAL, CleanupLoop)


------------------------------------------------------------
-- SLASH COMMANDS
------------------------------------------------------------

SLASH_AZEROTHCLASSIFIEDS1 = "/azerothclassifieds"
SLASH_AZEROTHCLASSIFIEDS2 = "/azc"
SLASH_AZEROTHCLASSIFIEDS3 = "/cwatch"
SLASH_AZEROTHCLASSIFIEDS4 = "/chatwatch"


SlashCmdList.AZEROTHCLASSIFIEDS =
    function(message)
        local input = Trim(message or "")
        local command = input:lower()
        if command == "connect" or command:match("^connect%s") then
            local name = input:match("^%S+%s+(.+)$")
            if not name then
                print(ADDON_TITLE .. ": /azc connect First Surname")
            elseif not settings or not settings.shareListings then
                print(ADDON_TITLE .. ": Enable Share public listings in Options.")
            elseif listingSharing and listingSharing.Connect(name, function(peer, connected)
                local status = connected and "Connected to " or "No reply from "
                print(ADDON_TITLE .. ": " .. status .. peer .. ".")
            end) then
                print(ADDON_TITLE .. ": Connecting to " .. name .. ".")
            else
                print(ADDON_TITLE .. ": Could not start that connection.")
            end
            return
        end

        if command == "clear" then
            ClearListings()
            return
        end


        if command == "show" then
            mainFrame:Show()
            return
        end


        if command == "hide" then
            mainFrame:Hide()
            return
        end


        if command == "lfg" then
            SetView("LFG")
            mainFrame:Show()
            return
        end


        if command == "services" then
            SetView("SERVICES")
            mainFrame:Show()
            return
        end

        if command == "options" then
            ToggleOptions()
            return
        end

        if command == "rules" then
            ToggleChatRules()
            return
        end

        ToggleWindow()
    end
