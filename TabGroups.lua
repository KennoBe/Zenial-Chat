-- Tab groups for pulled-out Blizzard chat windows. A group is a list of window ids on one position; only the
-- active member is shown and the members' own Blizzard tabs sit side by side above it. Blizzard's chat code,
-- dock and saved layout are only called, never replaced.
local _,Z=...
local G={};Z.TabGroups=G
local function maxWindows()
    local n=Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatWindows or NUM_CHAT_WINDOWS or 10
    return Z.Safe(n)and type(n)=='number'and math.max(1,math.min(20,n))or 10
end
local function frameOf(id)local f=type(id)=='number'and _G['ChatFrame'..id];return type(f)=='table'and f or nil end
local function tabOf(id)local t=_G['ChatFrame'..id..'Tab'];return type(t)=='table'and t or nil end
local function allowed(frame)
    if not frame or not Z.Safe(frame)then return false end
    for _,method in ipairs({'IsForbidden','IsProtected'})do
        if frame[method]then local ok,v=pcall(frame[method],frame);if not ok or not Z.Safe(v)or v~=false then return false end end
    end
    return Z.Safe(frame.isTemporary,frame.chatTarget)and not frame.isTemporary and not frame.chatTarget
end
local function index(items,value)for i,v in ipairs(items)do if v==value then return i end end end
function G.Eligible(id)
    if type(id)~='number'or id~=math.floor(id)or id<1 or id>maxWindows()then return false end
    if type(FCF_IsChatWindowIndexReserved)~='function'or Z.Call(FCF_IsChatWindowIndexReserved,id)~=false then return false end
    if not allowed(frameOf(id))then return false end
    return Z.Call(FCF_IsChatWindowIndexActive,id)and true or false
end
-- A member that may stay in a group: eligible and not in Blizzard's dock.
local function valid(id)return G.Eligible(id)and not frameOf(id).isDocked end
function G.State()
    local n=Z.NativeChat;local record=n and n.Record and n.Record()
    if type(record)~='table'then return nil end
    local s=record.tabGroups
    if type(s)~='table'or not Z.Safe(s)then s={off=false,list={}};record.tabGroups=s end
    if type(s.list)~='table'or not Z.Safe(s.list)then s.list={}end
    s.off=s.off==true;return s
end
function G.Enabled()
    local s=G.State();return s~=nil and not s.off and not Z.NativeChat.Conflict()
end
function G.GroupOf(id)
    local s=G.State();if not s then return nil end
    for i,group in ipairs(s.list)do if type(group)=='table'and type(group.members)=='table'and index(group.members,id)then return group,i end end
end
-- Every own window change runs once at a time; hooks fired by it must not start another.
local function guard(fn,...)
    if G.busy then return false end
    G.busy=true;local ok,result=pcall(fn,...);G.busy=false
    if not ok then G.lastError=result;return false end
    return result
end
local function hide(id,frame)
    if frame:IsShown()then frame:Hide()end
    Z.Call(SetChatWindowShown,id,true) -- Blizzard's OnHide stores the window as closed
end
local function copyLayout(from,to)
    local point,x,y=Z.Call(GetChatWindowSavedPosition,from);local w,h=Z.Call(GetChatWindowSavedDimensions,from)
    if point then Z.Call(SetChatWindowSavedPosition,to,point,x,y)end
    if w and h then Z.Call(SetChatWindowSavedDimensions,to,w,h)end
end
-- A window back on its own: shown, its tab on its own frame and drawn as selected.
local function single(id)
    local frame=frameOf(id);if not frame or frame.isDocked or not G.Eligible(id)then return end
    frame:Show();Z.Call(FCF_SetTabPosition,frame,0)
    local tab=tabOf(id);if tab then tab:Show();Z.Call(FCFTab_UpdateColors,tab,true)end
end
local function refresh(group)
    local members=group.members;if type(members)~='table'or #members==0 then return end
    if not index(members,group.active)then group.active=members[1]end
    local active=group.active;local frame=frameOf(active);if not frame then return end
    local bar=_G[frame:GetName()..'Background']
    for _,id in ipairs(members)do
        local f=frameOf(id)
        if f and id~=active then copyLayout(active,id);Z.Call(FCF_RestorePositionAndDimensions,f);hide(id,f)end
    end
    frame:Show()
    local x=0
    for _,id in ipairs(members)do
        local tab=tabOf(id)
        if tab then
            tab:ClearAllPoints();tab:SetPoint('BOTTOMLEFT',bar,'TOPLEFT',x+2,0);tab:Show()
            Z.Call(FCFTab_UpdateColors,tab,id==active);x=x+(tab:GetWidth()or 0)
        end
    end
end
-- Removes `id` from its group; a group left with one member ends and that member is a window of its own.
local function leave(id)
    local group,i=G.GroupOf(id);if not group then return nil end
    local s=G.State();local at=index(group.members,id);table.remove(group.members,at)
    if #group.members<2 then
        table.remove(s.list,i);for _,other in ipairs(group.members)do single(other)end
        return nil
    end
    if group.active==id then group.active=group.members[at]or group.members[at-1]end
    refresh(group);return group
end
function G.Refresh(group)if type(group)=='table'and G.Enabled()then guard(refresh,group)end end
function G.Move(id,targetId)
    if not G.Enabled()or id==targetId or not G.Eligible(id)or not valid(targetId)then return false end
    return guard(function()
        local frame=frameOf(id);local old=G.GroupOf(id);local target=G.GroupOf(targetId)
        if old and old==target then return false end
        if frame.isDocked then Z.Call(FCF_UnDockFrame,frame);if frame.isDocked then return false end end
        if old then leave(id)end
        target=G.GroupOf(targetId)
        if not target then target={members={targetId},active=targetId};table.insert(G.State().list,target)end
        copyLayout(target.active,id);Z.Call(FCF_RestorePositionAndDimensions,frame);table.insert(target.members,id);target.active=id
        refresh(target);return true
    end)==true
end
function G.Detach(id)
    if not G.Enabled()then return false end
    return guard(function()
        local group=G.GroupOf(id);local frame=frameOf(id);if not group or not frame then return false end
        local anchor=frameOf(group.active~=id and group.active or group.members[index(group.members,id)==1 and 2 or 1])
        leave(id);single(id)
        if anchor then frame:ClearAllPoints();frame:SetPoint('TOPLEFT',anchor,'TOPLEFT',30,-30)end
        Z.Call(FCF_SavePositionAndDimensions,frame);Z.Call(FCF_RestorePositionAndDimensions,frame)
        return true
    end)==true
end
function G.Select(id)
    local group=G.Enabled()and G.GroupOf(id);if not group then return end
    guard(function()group.active=id;refresh(group)end)
end
function G.Load()
    if not G.Enabled()then return end
    guard(function()
        local s=G.State();local kept,seen={},{}
        for _,group in ipairs(s.list)do
            if type(group)=='table'and type(group.members)=='table'and Z.Safe(group.members)then
                local members={}
                for _,id in ipairs(group.members)do if not seen[id]and valid(id)then seen[id]=true;members[#members+1]=id end end
                if #members>=2 then group.members=members;group.active=index(members,group.active)and group.active or members[1];kept[#kept+1]=group
                else for _,id in ipairs(members)do single(id)end end
            end
        end
        s.list=kept
        for _,group in ipairs(kept)do refresh(group)end
    end)
end
function G.DissolveAll(forget)
    local s=G.State();if not s then return end
    guard(function()
        for _,group in ipairs(s.list)do
            if type(group)=='table'and type(group.members)=='table'then for _,id in ipairs(group.members)do single(id)end end
        end
        if forget then s.list={}end
    end)
end
