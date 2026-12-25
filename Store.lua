local addonName, Z = ...

local Store = {}
Store.__index = Store
Z.Store = Store

local defaults = {
    alphaActive = .98, alphaInactive = .94, scale = 1, fontSize = 14,
    sidebar = 'auto', previews = true, locked = false, focusOnOpen = false,
    autoOpen = false, openGameWhispers = true, publicChannels = false, enabledChannels = {},
    minimapHidden = false, minimapAngle = 200,
    nameFormat = 'full', senderIcon = 'class', raceIconQuality = 'hd', iconSize = 34, classColors = true,
    timeFormat = 'hm', timeZone = 'local', dateSeparators = true,
    channelLabels = 'full', sidebarCompact = false,
    layoutStyle = 'zenial', groupMessages = true, fontFace = 'noto', fontOutline = 'none', lineSpacing = 0,
    urlLinks = true, quoteFormat = 'sender',
    inputHistory = true, inputHistoryScope = 'conversation', atComplete = true, hideOtherGroups = true,
    rememberScroll = true, fadeEnabled = false, fadeAfter = 30, fadeAlpha = .25,
    searchHistoryEnabled = false,
    retentionCount = 5000, retentionDays = 0,
    toastDuration = 5, suppressInCombat = false,
    -- Own words that count as a mention besides the character name (B3).
    mentionWords = {},
}
Store.Defaults = defaults
local enumerations = {
    nameFormat = { full = true, first = true, last = true, initialLast = true, firstInitial = true, initials = true },
    senderIcon = { class = true, race = true, none = true },
    raceIconQuality = { hd = true, sd = true },
    timeFormat = { hm = true, hms = true, date = true, relative = true, off = true },
    timeZone = { ['local'] = true, server = true },
    channelLabels = { full = true, short = true, number = true },
    layoutStyle = { zenial = true, bubbles = true, compact = true, classic = true },
    fontFace = { noto = true, friz = true, arial = true, morpheus = true, skurri = true },
    fontOutline = { none = true, OUTLINE = true, THICKOUTLINE = true },
    quoteFormat = { text = true, sender = true, time = true },
    inputHistoryScope = { conversation = true, global = true },
}
local SENT_PER_CONVERSATION, SENT_GLOBAL, SEARCH_HISTORY, PEOPLE_LIMIT = 30, 100, 10, 20000
-- A person nobody has seen for this long is forgotten when the saved data loads.
local PERSON_LIFETIME = 180 * 86400

local function isFiniteNumber(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function valueOr(value, fallback)
    if value == nil then return fallback end
    return value
end

local function notify(self, reason, key)
    if type(self.Z.Changed) == 'function' then self.Z.Changed(reason, key) end
end

local function ensureTable(parent, key)
    if type(parent[key]) ~= 'table' then parent[key] = {} end
    return parent[key]
end

local function applyDefaults(settings)
    -- A profile from before the Zenial layout keeps the look it had; only a new profile starts with the new one.
    if next(settings) ~= nil then
        if settings.layoutStyle == nil then settings.layoutStyle = 'bubbles' end
        if settings.groupMessages == nil then settings.groupMessages = false end
    end
    -- Raise the previous default pair while preserving individually chosen opacity.
    if settings.alphaActive == .94 and settings.alphaInactive == .75 then
        settings.alphaActive, settings.alphaInactive = defaults.alphaActive, defaults.alphaInactive
    end
    local numericBounds = {
        alphaActive = { 0, 1 }, alphaInactive = { 0, 1 },
        scale = { .75, 1.5 }, fontSize = { 12, 20 },
        minimapAngle = { -360, 360 }, iconSize = { 16, 48 }, lineSpacing = { 0, 8 },
        fadeAfter = { 5, 300 }, fadeAlpha = { 0, 1 }, toastDuration = { 2, 15 },
        retentionCount = { 0, 1000000 }, retentionDays = { 0, 36500 },
    }
    for key, bounds in pairs(numericBounds) do
        local value = settings[key]
        if not isFiniteNumber(value) or value < bounds[1] or value > bounds[2] then
            settings[key] = defaults[key]
        end
    end
    local booleanKeys = { 'previews', 'locked', 'focusOnOpen', 'autoOpen', 'openGameWhispers', 'publicChannels', 'minimapHidden',
        'classColors', 'dateSeparators', 'sidebarCompact', 'groupMessages', 'urlLinks', 'inputHistory',
        'rememberScroll', 'fadeEnabled', 'searchHistoryEnabled', 'suppressInCombat', 'atComplete', 'hideOtherGroups' }
    for _, key in ipairs(booleanKeys) do
        if type(settings[key]) ~= 'boolean' then settings[key] = defaults[key] end
    end
    for key, allowed in pairs(enumerations) do
        if not allowed[settings[key]] then settings[key] = defaults[key] end
    end
    if settings.sidebar ~= 'auto' and settings.sidebar ~= 'names' and settings.sidebar ~= 'icons' then
        settings.sidebar = defaults.sidebar
    end
    -- Optional moved toast position; nil keeps the built-in default anchor.
    local anchors = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
        RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
    local pos = settings.toastPos
    if pos ~= nil and not (type(pos) == 'table' and anchors[pos.point] and anchors[pos.relPoint]
        and isFiniteNumber(pos.x) and isFiniteNumber(pos.y)) then
        settings.toastPos = nil
    end
    if type(settings.enabledChannels) ~= 'table' then settings.enabledChannels = {} end
    settings.mentionWords = Store.MentionWords(settings.mentionWords)
    -- Left behind by versions with Community chats.
    settings.clubId, settings.streams = nil, nil
    local notificationDefaults = {
        -- reply: answer line in the notice; only direct messages have one.
        whispers = { sound = true, toast = true, reply = true },
        guild = { sound = false, toast = false },
        groups = { sound = false, toast = false },
        channels = { sound = false, toast = false },
        bnet = { sound = true, toast = true, reply = true },
        -- The client plays its own raid warning sound; a second one stays opt-in.
        raidWarning = { sound = false, toast = false },
        -- The own name or a keyword in guild, group and channel chats.
        mentions = { sound = true, toast = true },
    }
    local notifications = ensureTable(settings, 'notifications')
    notifications.community = nil
    -- Battle.net used to share the whisper switches: an existing choice carries over once.
    if type(notifications.bnet) ~= 'table' and type(notifications.whispers) == 'table' then
        notifications.bnet = { sound = notifications.whispers.sound, toast = notifications.whispers.toast }
    end
    for group, values in pairs(notificationDefaults) do
        local saved = ensureTable(notifications, group)
        for key, default in pairs(values) do
            if type(saved[key]) ~= 'boolean' then saved[key] = default end
        end
        if saved.soundKit ~= nil and type(saved.soundKit) ~= 'string' then saved.soundKit = nil end
    end
end

local function lower(value)
    return string.lower(tostring(value or ''))
end

local upperToLower = {}
for byte = 65, 90 do upperToLower[string.char(byte)] = string.char(byte + 32) end

-- Case folding for searches. string.lower only knows ASCII; this also covers Latin-1 letters such
-- as Ä/Ö/Ü and keeps the byte length. Conversation keys keep using lower(): they must stay stable.
function Store.Fold(value)
    -- Explicit table: string.lower may follow the C locale and damage UTF-8 bytes.
    local text = tostring(value or ''):gsub('[A-Z]', upperToLower)
    if not text:find('\195', 1, true) then return text end
    return (text:gsub('\195([\128-\158])', function(byte)
        if byte == '\151' then return nil end
        return '\195' .. string.char(byte:byte() + 32)
    end))
end

Store.MENTION_WORDS, Store.MENTION_WORD_CHARS = 20, 32
-- The keyword list from the text field (comma separated) or a saved list: trimmed, empty and repeated words
-- dropped, at most 20 words of at most 32 characters. Always a new table.
function Store.MentionWords(value)
    local parts = {}
    if type(value) == 'string' then
        for part in (value .. ','):gmatch('([^,]*),') do parts[#parts + 1] = part end
    elseif type(value) == 'table' then
        for _, part in ipairs(value) do if type(part) == 'string' then parts[#parts + 1] = part end end
    end
    local list, seen = {}, {}
    for _, part in ipairs(parts) do
        local word = part:gsub('[\r\n]', ' '):match('^%s*(.-)%s*$')
        -- At most 32 characters, cut at a character boundary.
        local chars, stop = 0, 0
        for position, char in word:gmatch('()([%z\1-\127\194-\244][\128-\191]*)') do
            chars = chars + 1
            if chars > Store.MENTION_WORD_CHARS then break end
            stop = position + #char - 1
        end
        word = word:sub(1, stop):match('^(.-)%s*$')
        local folded = Store.Fold(word)
        if word ~= '' and not seen[folded] then
            seen[folded] = true; list[#list + 1] = word
            if #list >= Store.MENTION_WORDS then break end
        end
    end
    return list
end

-- Whole words: a letter or digit of any script continues a word. Latin-1 signs (lead byte 194), general
-- punctuation such as … – “ ” (lead byte 226) and emoji (240 and above) do not.
local function letterAt(text,i)
    local c=text:byte(i);if not c then return false end
    if c<128 then return c>=48 and c<=57 or c>=65 and c<=90 or c>=97 and c<=122 end
    return c~=194 and c~=226 and c<240
end
-- The first whole-word occurrence of term in text (both folded) from init on: start and end, or nil.
function Store.FindWord(text,term,init)
    if type(text)~='string'or type(term)~='string'or term==''then return nil end
    local pos=init or 1
    while true do
        local a,b=text:find(term,pos,true);if not a then return nil end
        local before=a-1
        while before>=1 and(text:byte(before)or 0)>=128 and(text:byte(before)or 0)<192 do before=before-1 end
        if not(before>=1 and letterAt(text,before))and not letterAt(text,b+1)then return a,b end
        pos=a+1
    end
end

local kindGroups = {
    GUILD = 'guild', OFFICER = 'guild',
    PARTY = 'groups', RAID = 'groups', INSTANCE_CHAT = 'groups',
    WHISPER = 'people', BN_WHISPER = 'people', CHANNEL = 'channels',
}
local groupOrder = { guild = 1, groups = 2, people = 3, channels = 4 }

function Store.Group(kind)
    return kindGroups[string.upper(tostring(kind or ''))]
end

local function encode(value)
    local text = lower(value)
    return (text:gsub('([^%w])', function(char) return string.format('%%%02x', string.byte(char)) end))
end

function Store.Key(spec)
    if type(spec) ~= 'table' then return nil end
    if spec.key ~= nil then return tostring(spec.key) end
    local kind = string.upper(tostring(spec.kind or ''))
    local parts = { kind }
    if kind == 'WHISPER' or kind == 'BN_WHISPER' then
        parts[#parts + 1] = encode(spec.target)
        if spec.scope ~= nil then parts[#parts + 1] = encode(spec.scope) end
    elseif kind == 'CHANNEL' then
        parts[#parts + 1] = encode(spec.scope)
        parts[#parts + 1] = encode(spec.channelName or spec.target)
    else
        parts[#parts + 1] = encode(spec.scope or spec.target)
    end
    return table.concat(parts, ':')
end

function Store.Plain(text)
    if type(text) ~= 'string' then return '' end
    text = text:gsub('|H[^|]-|h(.-)|h', '%1')
    text = text:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
    text = text:gsub('|T[^|]-|t', ''):gsub('|A[^|]-|a', '')
    return text
end

-- The game hands out the account name of a Battle.net friend as a token (|K...|k) whose number is assigned anew in every
-- session: saved, it shows the name of another friend later. Only the BattleTag is kept; Adapter:ApplyAccountNames puts
-- the current name on the conversation.
local function isToken(text) return type(text) == 'string' and text:find('|K', 1, true) ~= nil end
local function dropNameTokens(conversation)
    local tag = conversation.target
    if conversation.kind ~= 'BN_WHISPER' or type(tag) ~= 'string' or tag == '' then return end
    if isToken(conversation.name) then conversation.name = tag end
    for _, message in ipairs(conversation.messages) do
        if type(message) == 'table' and not message.outgoing and isToken(message.sender) then message.sender = tag end
    end
end

local function indexConversation(self, conversation)
    local index = {}
    local messages = type(conversation.messages) == 'table' and conversation.messages or {}
    conversation.messages = messages
    for i, message in ipairs(messages) do
        if type(message) == 'table' and message.id ~= nil then index[tostring(message.id)] = i end
    end
    self._messageIndexes[conversation.key] = index
end

function Store.New(db, nowFn)
    if type(db) ~= 'table' then db = {} end
    local self = setmetatable({ Z = Z, db = db, now = type(nowFn) == 'function' and nowFn or function() return 0 end, _messageIndexes = {}, _localId = 0 }, Store)
    self.settings = ensureTable(db, 'settings')
    applyDefaults(self.settings)
    local ui = ensureTable(db, 'ui')
    if not isFiniteNumber(ui.width) or ui.width < 540 then ui.width = 1060 end
    if not isFiniteNumber(ui.height) or ui.height < 360 then ui.height = 680 end
    if not isFiniteNumber(ui.x) then ui.x = 0 end
    if not isFiniteNumber(ui.y) then ui.y = 0 end
    if ui.selected ~= nil and type(ui.selected) ~= 'string' then ui.selected = tostring(ui.selected) end
    self.ui = ui
    self.conversations = ensureTable(db, 'conversations')
    -- The opposite-faction area is gone. What it saved stays in the file, parked in db.hiddenXfaction, where no
    -- list, search, counter or selection reaches it.
    local function parked()
        if type(db.hiddenXfaction) ~= 'table' then db.hiddenXfaction = {} end
        return db.hiddenXfaction
    end
    for key, conversation in pairs(self.conversations) do
        if type(conversation) == 'table' and conversation.kind == 'XFACTION' then
            local hidden = parked()
            if type(hidden.conversations) ~= 'table' then hidden.conversations = {} end
            hidden.conversations[key] = conversation
            self.conversations[key] = nil
            if ui.selected == tostring(conversation.key or key) then ui.selected = nil end
        end
    end
    if type(ui.selected) == 'string' and ui.selected:sub(1, 9) == 'XFACTION:' then ui.selected = nil end
    -- Community chats are gone; their cached conversations could no longer load anything.
    for key, conversation in pairs(self.conversations) do
        if type(conversation) == 'table' and conversation.kind == 'COMMUNITY' then
            self.conversations[key] = nil
            if ui.selected == tostring(conversation.key or key) then ui.selected = nil end
        end
    end
    for key, conversation in pairs(self.conversations) do
        if type(conversation) == 'table' then
            conversation.key = tostring(conversation.key or key)
            conversation.messages = type(conversation.messages) == 'table' and conversation.messages or {}
            conversation.draft = type(conversation.draft) == 'string' and conversation.draft or ''
            conversation.unread = isFiniteNumber(conversation.unread) and math.max(0, conversation.unread) or 0
            conversation.pinned = conversation.pinned == true
            conversation.muted = conversation.muted == true
            conversation.closed = conversation.closed == true
            conversation.last = isFiniteNumber(conversation.last) and conversation.last or 0
            -- A group has no class: earlier versions stored the class of whoever spoke last.
            if conversation.kind ~= 'WHISPER' then conversation.classFile = nil end
            if type(conversation.alias) ~= 'string' then conversation.alias = nil end
            if conversation.notify ~= 'always' then conversation.notify = nil end
            conversation.keep = conversation.keep == true or nil
            dropNameTokens(conversation)
            self._messageIndexes[conversation.key] = {}
            indexConversation(self, conversation)
        else
            self.conversations[key] = nil
        end
    end
    -- Empty, closed conversations nobody marked or wrote in are dropped.
    for key, conversation in pairs(self.conversations) do
        if conversation.closed and next(conversation.messages) == nil and conversation.draft == '' and conversation.unread == 0
            and not (conversation.pinned or conversation.muted or conversation.alias or conversation.notify or conversation.keep) then
            self.conversations[key] = nil
            self._messageIndexes[conversation.key] = nil
            if ui.selected == conversation.key then ui.selected = nil end
        end
    end
    -- Saved data from before the default limit: a limit nobody ever set becomes the default, once.
    if not db.retentionDefaultApplied then
        db.retentionDefaultApplied = true
        if self.settings.retentionCount == 0 and self.settings.retentionDays == 0 then self.settings.retentionCount = defaults.retentionCount end
    end
    -- Bookmarks are own copies of messages. Entries without a text or a place are dropped, damaged
    -- optional fields are reset, and no message is bookmarked twice.
    local bookmarks, listed = {}, {}
    if type(db.bookmarks) == 'table' then
        for _, entry in ipairs(db.bookmarks) do
            if type(entry) == 'table' and (entry.kind == 'XFACTION' or type(entry.key) == 'string' and entry.key:sub(1, 9) == 'XFACTION:') then
                local hidden = parked()
                if type(hidden.bookmarks) ~= 'table' then hidden.bookmarks = {} end
                hidden.bookmarks[#hidden.bookmarks + 1] = entry
            elseif type(entry) == 'table' and type(entry.key) == 'string' and type(entry.id) == 'string'
                and type(entry.text) == 'string' and not (listed[entry.key] and listed[entry.key][entry.id]) then
                listed[entry.key] = listed[entry.key] or {}
                listed[entry.key][entry.id] = true
                if not isFiniteNumber(entry.at) then entry.at = 0 end
                if not isFiniteNumber(entry.added) then entry.added = 0 end
                if type(entry.sender) ~= 'string' then entry.sender = nil end
                if type(entry.conv) ~= 'string' then entry.conv = nil end
                if type(entry.kind) ~= 'string' then entry.kind = nil end
                if entry.kind == 'BN_WHISPER' then
                    local partner = self.conversations[entry.key]; partner = partner and partner.target
                    if isToken(entry.conv) then entry.conv = partner end
                    if isToken(entry.sender) then entry.sender = partner end
                end
                entry.outgoing = entry.outgoing == true or nil
                bookmarks[#bookmarks + 1] = entry
            end
        end
    end
    db.bookmarks = bookmarks
    self.people = ensureTable(db, 'people')
    self._peopleCount = 0
    for _ in pairs(self.people) do self._peopleCount = self._peopleCount + 1 end
    self:ForgetPeople()
    if self.settings.retentionCount > 0 or self.settings.retentionDays > 0 then self:PruneAll() end
    return self
end

function Store:Get(key)
    return self.conversations[tostring(key or '')]
end

function Store:Ensure(spec)
    if type(spec) ~= 'table' then return nil end
    local key = Store.Key(spec)
    if not key or key == '' then return nil end
    local conversation = self.conversations[key]
    if not conversation then
        conversation = {
            key = key, kind = string.upper(tostring(spec.kind or '')), name = tostring(spec.name or spec.target or ''),
            target = spec.target, scope = spec.scope,
            channelName = spec.channelName, classFile = spec.classFile, messages = {}, draft = '',
            unread = 0, pinned = false, muted = false, closed = false, last = 0,
        }
        self.conversations[key] = conversation
        self._messageIndexes[key] = {}
        notify(self, 'conversation', key)
    else
        conversation.kind = conversation.kind or string.upper(tostring(spec.kind or ''))
        for _, field in ipairs({ 'name', 'target', 'scope', 'channelName', 'classFile' }) do
            if spec[field] ~= nil then conversation[field] = spec[field] end
        end
    end
    if self.worldMode and Store.EmptyRealmScope(conversation, 'x') then self:StampWorld(conversation) end
    return conversation
end

-- A conversation under an empty realm remembers the game mode (world) it was used in. A second world in the
-- same conversation marks it as mixed; it is never merged then.
function Store:StampWorld(conversation)
    local mode = self.worldMode
    if not mode then return end
    if conversation.mode == nil then conversation.mode = mode
    elseif conversation.mode ~= mode then conversation.modeMixed = true end
end

local function messageTime(message)
    return isFiniteNumber(message.at) and message.at or 0
end

local function repositionMessage(conversation, message, oldIndex, index)
    local messages = conversation.messages
    local count = #messages
    table.remove(messages, oldIndex)
    local low, high = 1, count
    local at = messageTime(message)
    while low < high do
        local mid = math.floor((low + high) / 2)
        if messageTime(messages[mid]) <= at then low = mid + 1 else high = mid end
    end
    table.insert(messages, low, message)
    local first = math.min(oldIndex, low)
    local last = math.max(oldIndex, low)
    for i = first, last do index[tostring(messages[i].id)] = i end
end

function Store:Append(conversation, message, visibleAtEnd)
    if type(conversation) ~= 'table' or type(message) ~= 'table' then return nil, false end
    local key = tostring(conversation.key or '')
    local messages = conversation.messages
    if type(messages) ~= 'table' then messages = {}; conversation.messages = messages end
    local index = self._messageIndexes[key]
    if not index then indexConversation(self, conversation); index = self._messageIndexes[key] end
    if message.id == nil or tostring(message.id) == '' then
        repeat
            self._localId = self._localId + 1
            message.id = 'local-' .. tostring(self._localId)
        until index[tostring(message.id)] == nil
    end
    local id = tostring(message.id)
    local existingIndex = index[id]
    if existingIndex then
        local existing = messages[existingIndex]
        local changed = false
        local oldAt = messageTime(existing)
        for field, value in pairs(message) do
            if existing[field] ~= value then existing[field] = value; changed = true end
        end
        if existing.deleted and existing.text ~= '' then existing.text = ''; changed = true end
        if messageTime(existing) ~= oldAt then repositionMessage(conversation, existing, existingIndex, index) end
        if changed then notify(self, 'message', key) end
        return existing, false
    end

    local stored = {}
    for field, value in pairs(message) do stored[field] = value end
    stored.id = id
    if not isFiniteNumber(stored.at) then stored.at = self.now() end
    local count = #messages
    if count == 0 or messageTime(messages[count]) <= messageTime(stored) then
        messages[count + 1] = stored
        index[id] = count + 1
    else
        local low, high = 1, count + 1
        local at = messageTime(stored)
        while low < high do
            local mid = math.floor((low + high) / 2)
            if messageTime(messages[mid]) <= at then low = mid + 1 else high = mid end
        end
        table.insert(messages, low, stored)
        for i = low, #messages do index[tostring(messages[i].id)] = i end
    end
    conversation.last = math.max(isFiniteNumber(conversation.last) and conversation.last or 0, messageTime(stored))
    local incoming = stored.outgoing ~= true and stored.context ~= true
    if incoming then
        if not visibleAtEnd then conversation.unread = (tonumber(conversation.unread) or 0) + 1 end
        conversation.closed = false
    end
    self:Prune(conversation)
    notify(self, 'message', key)
    return stored, true
end

function Store:Update(key, id, patch)
    local conversation = self:Get(key)
    if not conversation or type(patch) ~= 'table' then return nil end
    local index = self._messageIndexes[conversation.key] or {}
    local message = conversation.messages[index[tostring(id or '')] or -1]
    if not message then return nil end
    local oldAt = messageTime(message)
    local changed = false
    for field, value in pairs(patch) do
        if field ~= 'id' and message[field] ~= value then message[field] = value; changed = true end
    end
    if message.deleted and message.text ~= '' then message.text = ''; changed = true end
    if messageTime(message) ~= oldAt then repositionMessage(conversation, message, index[tostring(id)], index) end
    if changed then notify(self, 'message', conversation.key) end
    return message
end

function Store:SetDraft(key, text)
    local conversation = self:Get(key); if not conversation then return false end
    text = type(text) == 'string' and text or ''
    if conversation.draft ~= text then conversation.draft = text; notify(self, 'draft', conversation.key) end
    return true
end
function Store:Select(key)
    key = key ~= nil and tostring(key) or nil
    if self.ui.selected ~= key then self.ui.selected = key; notify(self, 'selection', key) end
end
function Store:MarkRead(key)
    local conversation = self:Get(key); if not conversation then return false end
    if conversation.unread ~= 0 then conversation.unread = 0; notify(self, 'read', conversation.key) end
    return true
end
function Store:SetPinned(key, value)
    local conversation = self:Get(key); if not conversation then return false end
    value = value == true
    if conversation.pinned ~= value then conversation.pinned = value; notify(self, 'pinned', conversation.key) end
    return true
end
function Store:SetMuted(key, value)
    local conversation = self:Get(key); if not conversation then return false end
    value = value == true
    if conversation.muted ~= value then conversation.muted = value; notify(self, 'muted', conversation.key) end
    return true
end
function Store:SetClosed(key, value)
    local conversation = self:Get(key); if not conversation then return false end
    value = value == true
    if conversation.closed ~= value then conversation.closed = value; notify(self, 'closed', conversation.key) end
    return true
end

function Store:SetAlias(key, text)
    local conversation = self:Get(key); if not conversation then return false end
    text = type(text) == 'string' and text:match('^%s*(.-)%s*$') or ''
    if text:find('|', 1, true) then return false end
    conversation.alias = text ~= '' and text or nil
    notify(self, 'alias', conversation.key)
    return true
end
function Store:SetNotify(key, mode)
    local conversation = self:Get(key); if not conversation then return false end
    conversation.notify = mode == 'always' and 'always' or nil
    notify(self, 'notify', conversation.key)
    return true
end
function Store:SetKeep(key, value)
    local conversation = self:Get(key); if not conversation then return false end
    conversation.keep = value == true or nil
    notify(self, 'keep', conversation.key)
    return true
end
function Store:IndexOf(key, id)
    local index = self._messageIndexes[tostring(key or '')]
    return index and index[tostring(id or '')] or nil
end

-- Removes one message by id and returns it, or nil when it does not exist.
function Store:RemoveMessage(key, id)
    local conversation = self:Get(key); if not conversation then return nil end
    local at = self:IndexOf(conversation.key, id); if not at then return nil end
    local messages = conversation.messages
    -- Unread messages are the newest incoming ones: this one was unread when fewer incoming messages follow it than are counted.
    local wasUnread = false
    local candidate = messages[at]
    if candidate.outgoing ~= true and candidate.context ~= true and (tonumber(conversation.unread) or 0) > 0 then
        local after = 0
        for i = at + 1, #messages do
            if messages[i].outgoing ~= true and messages[i].context ~= true then after = after + 1 end
        end
        wasUnread = after < conversation.unread
    end
    local removed = table.remove(messages, at)
    if wasUnread then conversation.unread = math.max(0, conversation.unread - 1) end
    indexConversation(self, conversation)
    notify(self, 'clear', conversation.key)
    return removed
end

-- What is known about a sender. One entry per person instead of a copy on every message.
function Store:Person(name)
    if type(name) ~= 'string' or name == '' then return nil end
    return self.people[lower(name)]
end
function Store:SetPerson(name, fields)
    if type(name) ~= 'string' or name == '' or name:find('|', 1, true) then return end
    local key = lower(name)
    local person = self.people[key]
    if not person then
        if self._peopleCount >= PEOPLE_LIMIT then return end
        person = {}; self.people[key] = person; self._peopleCount = self._peopleCount + 1
    end
    for field, value in pairs(fields) do person[field] = value end
    person.seen = self.now()
end
local function retainedNames(self)
    local names = {}
    for _, conversation in pairs(self.conversations) do
        if conversation.pinned or conversation.alias or conversation.keep or conversation.notify then
            if type(conversation.name) == 'string' then names[lower(conversation.name)] = true end
            if type(conversation.target) == 'string' then names[lower(conversation.target)] = true end
        end
    end
    return names
end
-- People without a sighting for 180 days go; one without a time stamp gets "now". People of conversations with
-- a pin, alias, keep or notify choice stay.
function Store:ForgetPeople()
    local now = self.now()
    local usable = isFiniteNumber(now) and now > 1000000000
    local retained
    for key, person in pairs(self.people) do
        if type(person) ~= 'table' then self.people[key] = nil
        elseif not isFiniteNumber(person.seen) then person.seen = now
        elseif usable and now - person.seen > PERSON_LIFETIME then
            retained = retained or retainedNames(self)
            if retained[key] then person.seen = now else self.people[key] = nil end
        end
    end
    self._peopleCount = 0
    for _ in pairs(self.people) do self._peopleCount = self._peopleCount + 1 end
end

local function pushBounded(list, text, limit)
    if list[#list] ~= text then list[#list + 1] = text end
    while #list > limit do table.remove(list, 1) end
end
function Store:SentList(key)
    if self.settings.inputHistoryScope == 'global' then return ensureTable(self.db, 'sent') end
    local conversation = self:Get(key); if not conversation then return {} end
    return ensureTable(conversation, 'sent')
end
function Store:AddSent(key, text)
    if not self.settings.inputHistory or type(text) ~= 'string' or text == '' then return end
    local limit = self.settings.inputHistoryScope == 'global' and SENT_GLOBAL or SENT_PER_CONVERSATION
    pushBounded(self:SentList(key), text, limit)
end
function Store:SearchHistory() return ensureTable(self.db, 'searchHistory') end
function Store:AddSearchHistory(text)
    if not self.settings.searchHistoryEnabled or type(text) ~= 'string' or text == '' then return end
    local list = self:SearchHistory()
    for i = #list, 1, -1 do if list[i] == text then table.remove(list, i) end end
    pushBounded(list, text, SEARCH_HISTORY)
end

-- Retention never runs unless the user sets a limit; the defaults keep everything.
local function prunableCount(self, conversation, count, days)
    if conversation.keep then return 0 end
    local messages = conversation.messages
    local total, cut = #messages, 0
    if count > 0 and total > count then cut = total - count end
    if days > 0 then
        local now = self.now()
        if isFiniteNumber(now) and now > 1000000000 then
            local threshold = now - days * 86400
            while cut < total and messageTime(messages[cut + 1]) < threshold do cut = cut + 1 end
        end
    end
    return cut
end
local function removeOldest(self, conversation, cut)
    if cut <= 0 then return end
    local kept = {}
    for i = cut + 1, #conversation.messages do kept[#kept + 1] = conversation.messages[i] end
    conversation.messages = kept
    indexConversation(self, conversation)
    notify(self, 'clear', conversation.key)
end
-- Called for each new message, so a small overshoot is allowed: the array is rebuilt in batches.
function Store:Prune(conversation)
    local count = self.settings.retentionCount
    if count <= 0 or conversation.keep then return end
    if #conversation.messages <= count + math.max(20, math.floor(count * .05)) then return end
    removeOldest(self, conversation, prunableCount(self, conversation, count, self.settings.retentionDays))
end
function Store:PruneAll()
    for _, conversation in pairs(self.conversations) do
        removeOldest(self, conversation, prunableCount(self, conversation, self.settings.retentionCount, self.settings.retentionDays))
    end
end
function Store:CountPrunable(count, days)
    local total = 0
    for _, conversation in pairs(self.conversations) do total = total + prunableCount(self, conversation, count, days) end
    return total
end
function Store:Stats()
    local conversations, messages, bytes = 0, 0, 0
    for _, conversation in pairs(self.conversations) do
        conversations = conversations + 1
        messages = messages + #conversation.messages
        for _, message in ipairs(conversation.messages) do bytes = bytes + #tostring(message.text or '') end
    end
    return conversations, messages, bytes
end

-- A conversation is named in these lists by its key; a changed key follows.
local function followKey(self, old, new)
    if self.ui.selected == old then self.ui.selected = new end
    local list = self.db.bookmarks
    if type(list) ~= 'table' then return end
    local rebuilt, listed, changed = {}, {}, false
    for _, entry in ipairs(list) do
        if entry.key == old then entry.key = new; changed = true end
        local seen = listed[entry.key] or {}; listed[entry.key] = seen
        if not seen[entry.id] then seen[entry.id] = true; rebuilt[#rebuilt + 1] = entry else changed = true end
    end
    -- A new list makes the bookmark lookup start over.
    if changed then self.db.bookmarks = rebuilt end
end
-- Removes a conversation with its messages and index.
function Store:Remove(key)
    local conversation = self:Get(key); if not conversation then return false end
    self.conversations[conversation.key] = nil
    self._messageIndexes[conversation.key] = nil
    if self.ui.selected == conversation.key then self.ui.selected = nil end
    notify(self, 'conversation', conversation.key)
    return true
end
-- Takes `from` into `into` and removes `from`: messages by time without repeated ids, flags added up, own
-- choices of `into` win, the draft of the more recent conversation stays.
function Store:Merge(fromKey, intoKey)
    local from, into = self:Get(fromKey), self:Get(intoKey)
    if not from or not into or from == into then return false end
    local seen, all = {}, {}
    for _, message in ipairs(into.messages) do
        if message.id ~= nil then seen[tostring(message.id)] = true end
        all[#all + 1] = { message, #all + 1 }
    end
    for _, message in ipairs(from.messages) do
        if type(message) == 'table' and not (message.id ~= nil and seen[tostring(message.id)]) then
            if message.id ~= nil then seen[tostring(message.id)] = true end
            all[#all + 1] = { message, #all + 1 }
        end
    end
    table.sort(all, function(a, b)
        local ta, tb = messageTime(a[1]), messageTime(b[1])
        if ta ~= tb then return ta < tb end
        return a[2] < b[2]
    end)
    local merged = {}
    for i, entry in ipairs(all) do merged[i] = entry[1] end
    into.messages = merged
    into.pinned = into.pinned or from.pinned
    into.muted = into.muted or from.muted
    into.keep = (into.keep or from.keep) or nil
    if from.notify == 'always' then into.notify = 'always' end
    into.closed = into.closed and from.closed
    into.unread = (tonumber(into.unread) or 0) + (tonumber(from.unread) or 0)
    into.alias = into.alias or from.alias
    into.classFile = into.classFile or from.classFile
    if from.last > into.last then
        if from.draft ~= '' then into.draft = from.draft end
        into.last = from.last
    elseif into.draft == '' then into.draft = from.draft end
    if type(from.sent) == 'table' then
        local sent, present = ensureTable(into, 'sent'), {}
        for _, text in ipairs(sent) do present[text] = true end
        for _, text in ipairs(from.sent) do
            if not present[text] then sent[#sent + 1] = text end
        end
        while #sent > SENT_PER_CONVERSATION do table.remove(sent, 1) end
    end
    self.conversations[from.key] = nil
    self._messageIndexes[from.key] = nil
    indexConversation(self, into)
    followKey(self, from.key, into.key)
    notify(self, 'clear', into.key)
    return true
end
-- Gives a conversation another scope, hence another key. Without a conversation under the new key it moves;
-- with one, the two are merged. Returns the conversation that holds the messages afterwards.
function Store:Relocate(key, scope)
    local conversation = self:Get(key); if not conversation then return nil end
    local newKey = Store.Key({ kind = conversation.kind, scope = scope, target = conversation.target, channelName = conversation.channelName })
    if not newKey or newKey == conversation.key then conversation.scope = scope; return conversation end
    local existing = self.conversations[newKey]
    if existing then
        self:Merge(conversation.key, newKey)
        return existing
    end
    local old = conversation.key
    self.conversations[old] = nil
    local index = self._messageIndexes[old]; self._messageIndexes[old] = nil
    conversation.key, conversation.scope = newKey, scope
    self.conversations[newKey] = conversation
    self._messageIndexes[newKey] = index or {}
    followKey(self, old, newKey)
    notify(self, 'conversation', newKey)
    return conversation
end
-- The scope a conversation gets once the realm is known, when only the empty realm kept it apart; nil for every
-- other conversation. The scope of a whisper is the realm itself, that of a channel
-- is "realm:faction".
function Store.EmptyRealmScope(conversation, realm)
    local scope = conversation.scope
    if type(scope) ~= 'string' or type(realm) ~= 'string' or realm == '' then return nil end
    local kind = conversation.kind
    if kind == 'WHISPER' and scope == '' then return realm end
    if kind == 'CHANNEL' and scope:sub(1, 1) == ':' then return realm .. scope end
end

function Store:Clear(key)
    local conversation = self:Get(key); if not conversation then return false end
    conversation.messages = {}; conversation.unread = 0; self._messageIndexes[conversation.key] = {}
    notify(self, 'clear', conversation.key)
    return true
end
function Store:ClearAll()
    for key, conversation in pairs(self.conversations) do
        conversation.messages = {}; conversation.unread = 0; self._messageIndexes[conversation.key or key] = {}
    end
    notify(self, 'clear-all', nil)
end

function Store:Search(conversation, query)
    if type(conversation) ~= 'table' then return nil end
    query = lower(Store.Plain(query))
    if query == '' then return nil end
    for _, message in ipairs(conversation.messages or {}) do
        if string.find(lower(Store.Plain(message.text)), query, 1, true) then return message end
    end
    return nil
end

-- messageHits (optional) is a table of conversation keys already known to contain the query, so
-- that a list refresh never scans all messages again. Without it the messages are scanned here.
-- filter (optional) leaves out conversations the current view does not show (another guild's archive).
function Store:List(query, messageHits, filter)
    query = Store.Fold(Store.Plain(query))
    local results = {}
    for _, conversation in pairs(self.conversations) do
        local matches = (not filter or filter(conversation)) and (query == '' or string.find(Store.Fold(Store.Plain(conversation.name)), query, 1, true)
            or string.find(Store.Fold(Store.Plain(conversation.target)), query, 1, true)
            or string.find(Store.Fold(conversation.alias), query, 1, true))
        if query ~= '' and not matches and (not filter or filter(conversation)) then
            if messageHits then matches = messageHits[conversation.key] ~= nil
            else matches = self:Search(conversation, query) ~= nil end
        end
        if (query ~= '' or not conversation.closed) and matches then results[#results + 1] = conversation end
    end
    table.sort(results, function(a, b)
        local ga = groupOrder[Store.Group(a.kind)] or 99
        local gb = groupOrder[Store.Group(b.kind)] or 99
        if ga ~= gb then return ga < gb end
        if a.pinned ~= b.pinned then return a.pinned == true end
        if a.last ~= b.last then return (a.last or 0) > (b.last or 0) end
        local an, bn = lower(a.name), lower(b.name)
        if an ~= bn then return an < bn end
        return tostring(a.key) < tostring(b.key)
    end)
    return results
end

return Store
