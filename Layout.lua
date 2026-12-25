local addonName, Z = ...

local Layout = {}
Z.Layout = Layout

local function finite(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

local function clean(value, fallback)
    if not finite(value) then return fallback end
    return value
end

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function autoMode(width)
    if width >= 960 then return 'full' end
    if width >= 760 then return 'names' end
    return 'icons'
end

local function resolveAuto(width, previousMode)
    if previousMode == 'icons' then
        if width >= 984 then return 'full' end
        if width >= 784 then return 'names' end
        return 'icons'
    elseif previousMode == 'names' then
        if width < 760 then return 'icons' end
        if width >= 984 then return 'full' end
        return 'names'
    elseif previousMode == 'full' then
        if width < 760 then return 'icons' end
        if width < 960 then return 'names' end
        return 'full'
    end
    return autoMode(width)
end

function Layout.Resolve(width, height, settings, previousMode)
    settings = type(settings) == 'table' and settings or {}
    width = math.max(540, clean(width, 1060))
    height = math.max(360, clean(height, 680))
    local mode = settings.sidebar
    local manualNames = mode == 'names'
    if mode ~= 'full' and mode ~= 'names' and mode ~= 'icons' then
        mode = resolveAuto(width, previousMode)
    end
    local manualNameWidth = clamp(180 + (width - 540) * (30 / 220), 180, 210)
    local sidebarWidth = mode == 'full' and 300 or (mode == 'icons' and 60 or (manualNames and manualNameWidth or 210))
    return {
        width = width, height = height, mode = mode, sidebarWidth = sidebarWidth,
        showPreview = mode == 'full' and settings.previews ~= false, iconOnly = mode == 'icons',
        contentWidth = math.max(0, width - sidebarWidth), settingsStacked = width < 760, unreadWorded = mode == 'full',
        headerHeight = Layout.HEADER, composerHeight = Layout.COMPOSER,
    }
end

-- Heights inside the window. One header line for the window and the conversation, one line of input.
Layout.HEADER, Layout.COMPOSER, Layout.INPUT, Layout.NOTICE = 36, 44, 32, 24
local EDGE, TOOL, TOOL_GAP, SEND, QUICK = 5, 28, 2, 32, 30
Layout.COUNT = 16 -- free strip above the send button while the byte counter shows

-- Where everything stands: rectangles { x, y, width, height } from the top left of their parent. The transcript, its
-- scroll bar and everything above the input read the same numbers.
-- extra: height the input has grown by; notice: a message line shows above the input; tools: buttons in the header.
function Layout.Window(m, extra, notice, tools)
    extra = math.max(0, clean(extra, 0))
    local w, h, side = m.width, m.height, m.sidebarWidth
    local content, panel = w - side - 18, h - 50
    local r = { content = content, panelHeight = panel }
    r.header = { EDGE, EDGE, w - 2 * EDGE, Layout.HEADER }
    r.list = { 7, 43, side - 2, panel }
    r.chat = { side + 7, 43, content, panel }
    -- header: the brand above the list, the conversation above the transcript, the buttons at the right end
    r.brand = { m.iconOnly and math.floor((side - 26) / 2) or 6, 5, 26, 26 }
    r.title = { 40, 8, math.max(1, side - 46), 22 }
    local toolsWidth = (tools or 0) * (TOOL + TOOL_GAP) + TOOL_GAP
    r.tools = function(index) return { w - 2 * EDGE - toolsWidth + (index - 1) * (TOOL + TOOL_GAP), 4, TOOL, TOOL } end
    r.heading = { side + 8, 0, math.max(40, w - 2 * EDGE - toolsWidth - side - 16), Layout.HEADER }
    -- sidebar
    local inner = side - 14
    if m.iconOnly then
        r.search, r.unread = { 6, 6, inner, 26 }, { 6, 35, inner, 22 }
        r.listTop = 62
    else
        local unread = m.unreadWorded and 124 or 48
        r.unread = { 6 + inner - unread, 6, unread, 28 }
        r.search = { 6, 6, inner - unread - 4, 28 }
        r.listTop = 40
    end
    r.rows = { 6, r.listTop, inner, panel - r.listTop - 6 }
    -- conversation
    local composer = Layout.COMPOSER + extra
    r.composer = { 5, panel - composer - 2, content - 10, composer }
    local bottom = r.composer[2] - 2
    r.notice = { 12, bottom - Layout.NOTICE, content - 26, Layout.NOTICE - 2 }
    if notice then bottom = bottom - Layout.NOTICE end
    r.viewport = { 10, 6, content - 29, bottom - 6 }
    r.scrollbar = { content - 15, 7, 8, bottom - 8 }
    r.overlay = { 14, bottom - 30, content - 28, 26 } -- newest messages, restore failed text
    r.input = { 5, 6, content - 10 - SEND - 20, Layout.INPUT + extra }
    r.send = { content - 10 - SEND - 10, 6 + extra, SEND, SEND }
    r.quick = { 6, 7 + extra, QUICK, QUICK }
    r.count = { content - 10 - 46, 4, 44, 12 }
    r.readOnly = { 8, 6, content - 26, SEND }
    return r
end

-- The most an input may grow, so that the transcript keeps at least half of its height.
function Layout.InputRoom(m)
    return math.max(0, math.floor((m.height - 50 - Layout.COMPOSER - 10) / 2))
end

-- Height, icon size and text positions of a conversation row.
function Layout.Row(m, compact)
    if m.iconOnly then return { height = 50, icon = 28, iconY = 3, label = 33 } end
    if compact then return { height = 30, icon = 20, iconY = 4, name = 6 } end
    if m.showPreview then return { height = 50, icon = 32, iconY = 8, name = 7, preview = 26 } end
    return { height = 40, icon = 28, iconY = 5, name = 11 }
end

function Layout.Clamp(width, height, requestedScale, screenWidth, screenHeight)
    width = math.max(540, clean(width, 1060))
    height = math.max(360, clean(height, 680))
    requestedScale = clamp(clean(requestedScale, 1), .75, 1.5)
    screenWidth = math.max(0, clean(screenWidth, width * requestedScale))
    screenHeight = math.max(0, clean(screenHeight, height * requestedScale))
    width = math.max(540, math.min(width, screenWidth / requestedScale - 16))
    height = math.max(360, math.min(height, screenHeight / requestedScale - 16))
    local effectiveScale = math.min(requestedScale, screenWidth / (width + 16), screenHeight / (height + 16))
    if not finite(effectiveScale) then effectiveScale = requestedScale end
    return width, height, effectiveScale
end

local function firstIntersecting(prefix, position, count)
    local low, high = 1, count + 1
    while low < high do
        local mid = math.floor((low + high) / 2)
        if prefix[mid + 1] <= position then low = mid + 1 else high = mid end
    end
    return low
end

local function lastIntersecting(prefix, position, count)
    local low, high = 1, count + 1
    while low < high do
        local mid = math.floor((low + high) / 2)
        if prefix[mid] < position then low = mid + 1 else high = mid end
    end
    return low - 1
end

function Layout.VisibleRange(prefix, scroll, viewport, overscan)
    if type(prefix) ~= 'table' or #prefix < 2 then return 1, 0 end
    local count = #prefix - 1
    scroll = math.max(0, clean(scroll, 0))
    viewport = math.max(0, clean(viewport, 0))
    overscan = math.max(0, math.floor(clean(overscan, 0)))
    if viewport == 0 then return 1, 0 end
    local first = firstIntersecting(prefix, scroll, count)
    if first > count then return count + 1, count end
    local last = lastIntersecting(prefix, scroll + viewport, count)
    if last < first then last = first end
    first = math.max(1, first - overscan)
    last = math.min(count, last + overscan)
    return first, last
end

function Layout.CaptureAnchor(prefix, scroll, messages)
    if type(prefix) ~= 'table' or type(messages) ~= 'table' or #messages == 0 then return nil end
    local count = math.min(#messages, #prefix - 1)
    if count <= 0 then return nil end
    scroll = math.max(0, clean(scroll, 0))
    local index = firstIntersecting(prefix, scroll, count)
    if index > count then index = count end
    local rowHeight = math.max(0, prefix[index + 1] - prefix[index])
    return { id = messages[index].id, offset = clamp(scroll - prefix[index], 0, rowHeight) }
end

function Layout.RestoreAnchor(anchor, prefix, messages)
    if type(anchor) ~= 'table' or type(prefix) ~= 'table' or type(messages) ~= 'table' then return 0 end
    local count = math.min(#messages, #prefix - 1)
    for i = 1, count do
        if messages[i].id == anchor.id then
            local rowHeight = math.max(0, prefix[i + 1] - prefix[i])
            local offset = clamp(clean(anchor.offset, 0), 0, rowHeight)
            return math.max(0, prefix[i] + offset)
        end
    end
    return 0
end

return Layout
