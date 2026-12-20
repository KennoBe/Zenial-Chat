-- Optional bridge to the player status API of Zenial Community: the ZENIAL icon next to confirmed players. There is no TOC
-- dependency: without Zenial Community nothing here is active, and every call into the other addon runs in pcall so a
-- failure there never reaches the chat.
local _,Z=...
local B={active=false,version=0};Z.CommunityBridge=B
local OWNER='ZenialChat'
-- The other side's API table, only when it is the version this bridge was written for.
local function remote()
    local ok,found=pcall(function()
        local community=_G.ZenialCommunity
        if type(community)~='table'then return nil end
        local xf=community.CrossFaction
        if type(xf)~='table'or xf.API_VERSION~=1 then return nil end
        return xf
    end)
    return ok and found or nil
end
-- pcall into the other addon: false when the API or the function is missing or raised.
local function call(name,...)
    local xf=remote()
    if not xf or type(xf[name])~='function'then return false end
    return pcall(xf[name],...)
end
local function refresh()
    local ui=Z.UI
    if type(ui)=='table'and type(ui.RequestRefresh)=='function'then pcall(ui.RequestRefresh,'zenialstatus')end
end
local function listener(event)
    if event=='PLAYER'then B.version=B.version+1;refresh()end
end
-- Idempotent. True when Zenial Community's API is present and this addon listens to it.
function B.Connect()
    if B.active then return true end
    local xf=remote()
    if not xf or type(xf.RegisterListener)~='function'then return false end
    local ok,registered=pcall(xf.RegisterListener,OWNER,listener)
    if not ok or registered==false then return false end
    B.active=true
    return true
end
-- 'CONFIRMED' | 'INCOMPATIBLE' | nil (unknown, no Community, or an error).
function B.Status(guid)
    if not B.active or type(guid)~='string'or guid==''or(Z.Safe and not Z.Safe(guid))then return nil end
    local ok,status=call('GetPlayerStatus',guid)
    if not ok or type(status)~='table'then return nil end
    local value=status.status
    if value=='CONFIRMED'or value=='INCOMPATIBLE'then return value end
    return nil
end
function B.IconPath()
    if not B.active then return nil end
    local xf=remote()
    local path=xf and xf.ICON_PATH
    if type(path)~='string'or path==''or path:find('[|%c]')then return nil end
    return path
end
-- Inline icon followed by a space for a confirmed player, otherwise an empty string.
function B.Icon(guid)
    if B.Status(guid)~='CONFIRMED'then return''end
    local path=B.IconPath()
    return path and'|T'..path..':0|t 'or''
end
