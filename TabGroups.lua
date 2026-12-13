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
-- Blizzard's whisper windows (one per conversation) have ids after the permanent windows and no saved layout.
local function temporary(id)return type(id)=='number'and id>maxWindows()end
local WHISPER={WHISPER=true,BN_WHISPER=true}
local function whisper(frame)
    return Z.Safe(frame.isTemporary,frame.inUse,frame.chatType)and frame.isTemporary==true and frame.inUse==true and WHISPER[frame.chatType]==true
end
local function allowed(frame,temp)
    if not frame or not Z.Safe(frame)then return false end
    if type(IsBuiltinChatWindow)=='function'then -- main, combat log and voice window
        local ok,builtin=pcall(IsBuiltinChatWindow,frame);if not ok or not Z.Safe(builtin)or builtin then return false end
    end
    for _,method in ipairs({'IsForbidden','IsProtected'})do
        if frame[method]then local ok,v=pcall(frame[method],frame);if not ok or not Z.Safe(v)or v~=false then return false end end
    end
    if temp then return whisper(frame)end
    return Z.Safe(frame.isTemporary,frame.chatTarget)and not frame.isTemporary and not frame.chatTarget
end
local function index(items,value)for i,v in ipairs(items)do if v==value then return i end end end
function G.Eligible(id)
    if type(id)~='number'or id~=math.floor(id)or id<1 then return false end
    if temporary(id)then return allowed(frameOf(id),true)end
    if type(FCF_IsChatWindowIndexReserved)~='function'or Z.Call(FCF_IsChatWindowIndexReserved,id)~=false then return false end
    if not allowed(frameOf(id))then return false end
    return Z.Call(FCF_IsChatWindowIndexActive,id)and true or false
end
-- The permanent window ids, then the whisper windows Blizzard has created so far.
local function windowIds()
    local ids={};local n=maxWindows();for id=1,n do ids[id]=id end
    if type(CHAT_FRAMES)=='table'and Z.Safe(CHAT_FRAMES)then
        for _,name in ipairs(CHAT_FRAMES)do
            local f=type(name)=='string'and _G[name];local id=type(f)=='table'and Z.Call(f.GetID,f)
            if temporary(id)and frameOf(id)==f then ids[#ids+1]=id end
        end
    end
    return ids
end
-- The person of a whisper window, stable across sessions: the character name, or the BattleTag of a Battle.net
-- friend (the account name the game passes changes between sessions). Nil when it cannot be told.
local function person(frame)
    if not frame or not whisper(frame)then return nil end
    local target=frame.chatTarget;if type(target)~='string'or not Z.Safe(target)or target==''then return nil end
    if frame.chatType=='WHISPER'then return'W:'..target:lower()end
    local a=Z.adapter;local ok,tag=pcall(function()return a and a:AccountByName(target)end)
    return ok and type(tag)=='string'and Z.Safe(tag)and tag~=''and'B:'..tag:lower()or nil
end
-- A member that may stay in a group: eligible and not in Blizzard's dock.
local function valid(id)return G.Eligible(id)and not frameOf(id).isDocked end
-- For the hooks: the state table, whether a chat addon conflicts, and window id -> group. Refreshed by G.Enabled
-- (G.Apply runs on every lifecycle event) and after every own change, so a hook never rebuilds the record.
local cache={byId={}}
local function reindex()
    local byId,s={},cache.state
    if type(s)=='table'and type(s.list)=='table'then
        for _,group in ipairs(s.list)do
            if type(group)=='table'and type(group.members)=='table'then for _,id in ipairs(group.members)do byId[id]=byId[id]or group end end
        end
    end
    cache.byId=byId
end
function G.State()
    local n=Z.NativeChat;local record=n and n.Record and n.Record()
    if type(record)~='table'then return nil end
    local s=record.tabGroups
    if type(s)~='table'or not Z.Safe(s)then s={off=false,list={}};record.tabGroups=s end
    if type(s.list)~='table'or not Z.Safe(s.list)then s.list={}end
    s.off=s.off==true;cache.state=s;return s
end
function G.Enabled()
    local s=G.State();if not s then return false end
    cache.conflict=Z.NativeChat.Conflict()and true or false
    return not s.off and not cache.conflict
end
function G.GroupOf(id)
    local s=cache.state or G.State();if not s then return nil end
    for i,group in ipairs(s.list)do if type(group)=='table'and type(group.members)=='table'and index(group.members,id)then return group,i end end
end
-- Every own window change runs once at a time; hooks fired by it must not start another.
local function guard(fn,...)
    if G.busy then return false end
    G.busy=true;local ok,result=pcall(fn,...);G.busy=false;reindex()
    if not ok then G.lastError=result;return false end
    return result
end
local function hide(id,frame)
    if frame:IsShown()then frame:Hide()end
    if temporary(id)then return end -- a whisper window has no stored state
    -- Blizzard's OnHide stores the window as closed; written back only then (7th return: stored shown state).
    local ok,_,_,_,_,_,_,stored=pcall(FCF_GetChatWindowInfo,id)
    if not(ok and Z.Safe(stored)and stored)then Z.Call(SetChatWindowShown,id,true)end
end
local function copyLayout(from,to)
    local point,x,y=Z.Call(GetChatWindowSavedPosition,from);local w,h=Z.Call(GetChatWindowSavedDimensions,from)
    if point then Z.Call(SetChatWindowSavedPosition,to,point,x,y)end
    if w and h then Z.Call(SetChatWindowSavedDimensions,to,w,h)end
end
-- Window `to` takes the place and size of window `from`. Between permanent windows through the saved layout; a
-- whisper window has none, so with one of them the frame is placed directly and a permanent `to` saves the result.
local function place(from,to)
    local src,dst=frameOf(from),frameOf(to);if not src or not dst then return end
    if not temporary(from)and not temporary(to)then copyLayout(from,to);Z.Call(FCF_RestorePositionAndDimensions,dst);return end
    local l,b,w,h=Z.Call(src.GetRect,src)
    if type(l)~='number'or type(b)~='number'or type(w)~='number'or type(h)~='number'then return end
    dst:ClearAllPoints();dst:SetPoint('BOTTOMLEFT',UIParent,'BOTTOMLEFT',l,b);dst:SetSize(w,h)
    if not temporary(to)then Z.Call(FCF_SavePositionAndDimensions,dst)end
end
-- The people whose whisper windows a group takes back (group.people, saved). `who` holds the person of each whisper
-- member for this session, so the person is still known after Blizzard has reused the window for someone else.
local who={}
local function remember(group,id)
    local key=person(frameOf(id));if not key then return end
    if type(group.people)~='table'then group.people={}end
    group.people[key]=true;who[id]=key
end
local function forget(id)
    local key=who[id];who[id]=nil;local s=cache.state
    if not key or type(s)~='table'or type(s.list)~='table'then return end
    for _,group in ipairs(s.list)do if type(group)=='table'and type(group.people)=='table'then group.people[key]=nil end end
end
local function remembers(group)return type(group.people)=='table'and next(group.people)~=nil end
-- A group lasts while it has two windows, or one and people to take back.
local function lasts(group,n)return n>=2 or n==1 and remembers(group)end
-- Undoes a minimize the way FCF_MaximizeFrame does, without its edit box call (that would run from addon code).
local function unminimize(frame)
    if not frame.minimized then return end
    frame.minimized=false
    local minFrame=frame.minFrame;if type(minFrame)=='table'then pcall(minFrame.UnlockHighlight,minFrame);pcall(minFrame.Hide,minFrame)end
    frame:Show();local tab=tabOf(frame:GetID());if tab then tab:Show()end
end
-- Groups have no minimized state, so their members show no minimize button (Blizzard hides it in the dock alike).
local function minimizeButton(frame,shown)
    local bar=frame and frame.buttonFrame;local button=type(bar)=='table'and bar.minimizeButton
    if type(button)=='table'then pcall(button.SetShown,button,shown)end
end
-- A window back on its own: shown, its tab on its own frame and drawn as selected.
local function single(id)
    local frame=frameOf(id);if not frame or frame.isDocked or not G.Eligible(id)then return end
    unminimize(frame);frame:Show();minimizeButton(frame,true);Z.Call(FCF_SetTabPosition,frame,0)
    local tab=tabOf(id);if tab then tab:Show();Z.Call(FCFTab_UpdateColors,tab,true)end
end
-- The window (or tab) id of a chat window or its tab, else nil.
local function idOf(object)
    if type(object)~='table'or not Z.Safe(object)then return nil end
    local id=Z.Call(object.GetID,object)
    if type(id)=='number'and(frameOf(id)==object or tabOf(id)==object)then return id end
end
local hooked={} -- global function names and tabs that carry their hooks
-- Hooks react only while the function is on and no own window change is running (cached state, no record rebuild).
local function idle()local s=cache.state;return not G.busy and s~=nil and not s.off and not cache.conflict end
-- Selects only after Blizzard's OnClick has run (it sets the last active edit box before the old window hides).
local function click(id)if idle()and cache.byId[id]then G.Select(id)end end
-- Blizzard fades only the shown window's tab; the other tabs of its group follow it. Their own hooks return at once.
local function fade(group,id,alpha)
    if type(alpha)~='number'or not Z.Safe(alpha)or not idle()then return end
    for _,other in ipairs(group.members)do local t=other~=id and tabOf(other);if t then t:SetAlpha(alpha)end end
end
-- Dragging a hidden member's tab moves its hidden window; it is shown first, so the dragged window is visible.
local function dragStart(id)
    local group=idle()and cache.byId[id]
    if group and group.active~=id and frameOf(id)==MOVING_CHATFRAME then G.Select(id)end
end
local function hookTab(tab,id)
    local mark=hooked[tab]
    if not mark then
        mark={};hooked[tab]=mark
        pcall(tab.HookScript,tab,'OnClick',function(_,button)if button=='LeftButton'then pcall(click,id)end end)
    end
    if not mark.drag then mark.drag=pcall(tab.HookScript,tab,'OnDragStart',function()pcall(dragStart,id)end)end
    if not mark.alpha and type(hooksecurefunc)=='function'then
        mark.alpha=true
        pcall(hooksecurefunc,tab,'SetAlpha',function(_,alpha)
            local group=cache.byId[id];if group and group.active==id then pcall(fade,group,id,alpha)end -- every frame while fading
        end)
    end
end
local function drop(group,id)
    local at=index(group.members,id);if not at then return end
    table.remove(group.members,at)
    local frame=frameOf(id);if frame and not frame.isDocked then minimizeButton(frame,true)end
    if not frame or not whisper(frame)then who[id]=nil end -- a closed whisper window: its person stays remembered
    if group.active==id then group.active=group.members[at]or group.members[at-1]end
end
-- Ends a group; what is left of it becomes windows of their own.
local function dissolve(group)
    local s=G.State();local i=s and index(s.list,group);if i then table.remove(s.list,i)end
    for _,id in ipairs(group.members)do single(id)end
end
-- The other members take the position and size of the active one.
local function follow(group)
    for _,id in ipairs(group.members)do if id~=group.active then place(group.active,id)end end
end
local updating -- the window Blizzard has just updated; its isInitialized is set right after the hook
-- Blizzard has not yet applied its stored data to a member (first update after login, or a reset): its window may
-- look closed though it is open. Such a group is neither shortened nor applied until every member is initialized.
-- Whisper windows have no stored data and are never initialized this way.
local function pending(group)
    for _,id in ipairs(group.members)do local f=frameOf(id);if f and not temporary(id)and f.isInitialized~=1 and id~=updating then return true end end
    return false
end
local function refresh(group)
    local members=group.members;if type(members)~='table'or pending(group)then return end
    -- A member Blizzard docked or closed, or one no longer allowed, leaves without being touched.
    for i=#members,1,-1 do if not valid(members[i])then drop(group,members[i])end end
    if not lasts(group,#members)then dissolve(group);return end
    for _,id in ipairs(members)do local f=frameOf(id);unminimize(f);minimizeButton(f,false)end -- no minimized state
    if not index(members,group.active)then group.active=members[1]end
    local active=group.active;local frame=frameOf(active)
    local bar=_G[frame:GetName()..'Background']
    follow(group)
    for _,id in ipairs(members)do if id~=active then hide(id,frameOf(id))end end
    frame:Show()
    -- The side of the button bar follows the position; a moved-in member still has the side of its old one.
    Z.Call(FCF_UpdateButtonSide,frame)
    local x=0
    for _,id in ipairs(members)do
        local tab=tabOf(id)
        if tab then
            hookTab(tab,id)
            Z.Call(PanelTemplates_TabResize,tab,tab.sizePadding) -- width of the name like a Blizzard tab, not the width the dock left on it
            tab:ClearAllPoints();tab:SetPoint('BOTTOMLEFT',bar,'TOPLEFT',x+2,0);tab:Show()
            Z.Call(FCFTab_UpdateColors,tab,id==active);x=x+(tab:GetWidth()or 0)
        end
    end
end
-- Removes `id` from its group; a group left with one member ends and that member is a window of its own.
local function leave(id)
    local group=G.GroupOf(id);if not group then return end
    drop(group,id);refresh(group)
end
function G.Refresh(group)if type(group)=='table'and G.Enabled()then guard(refresh,group)end end
local function addPeople(group,people)
    if type(people)~='table'then return end
    for key in pairs(people)do if type(group.people)~='table'then group.people={}end;group.people[key]=true end
end
-- Moves `id` into the window or group of `targetId`. The moved tab is shown, unless `keep` keeps the shown one.
-- A whisper window's person moves along; the last window of a group takes the group's people with it.
function G.Move(id,targetId,keep)
    if not G.Enabled()or id==targetId or not G.Eligible(id)or not valid(targetId)then return false end
    return guard(function()
        local frame=frameOf(id);local old=G.GroupOf(id);local target=G.GroupOf(targetId)
        if old and old==target then return false end
        if pending({members={id,targetId}})or old and pending(old)or target and pending(target)then return false end
        unminimize(frame);unminimize(frameOf(targetId))
        if frame.isDocked then Z.Call(FCF_UnDockFrame,frame);if frame.isDocked then return false end end
        local carry
        if old then
            local key=who[id];if key and type(old.people)=='table'then old.people[key]=nil end
            if #old.members==1 then carry=old.people;old.people=nil end
            leave(id)
        end
        target=G.GroupOf(targetId)
        if not target then target={members={targetId},active=targetId};table.insert(G.State().list,target)end
        place(target.active,id);table.insert(target.members,id)
        if not(keep and index(target.members,target.active))then target.active=id end
        addPeople(target,carry);if temporary(id)then remember(target,id)end
        refresh(target);return true
    end)==true
end
-- Moves every tab of `id`'s group into the window or group of `targetId`; the shown tab stays shown.
function G.MoveGroup(id,targetId)
    if not G.Enabled()or not valid(targetId)then return false end
    local old=G.GroupOf(id);if not old or index(old.members,targetId)then return false end
    return guard(function()
        local target=G.GroupOf(targetId)
        if pending(old)or pending({members={targetId}})or target and pending(target)then return false end
        local s=G.State();local at=index(s.list,old);if at then table.remove(s.list,at)end
        if not target then target={members={targetId},active=targetId};table.insert(s.list,target)end
        unminimize(frameOf(targetId))
        for _,m in ipairs(old.members)do if valid(m)then place(target.active,m);table.insert(target.members,m)end end
        if index(target.members,old.active)then target.active=old.active end
        addPeople(target,old.people)
        refresh(target);return true
    end)==true
end
function G.Detach(id)
    if not G.Enabled()then return false end
    return guard(function()
        local group=G.GroupOf(id);local frame=frameOf(id);if not group or not frame or pending(group)then return false end
        forget(id);leave(id);single(id)
        local anchor=frameOf(group.active) -- the member shown after leaving (or the last one, a window of its own)
        if anchor then frame:ClearAllPoints();frame:SetPoint('TOPLEFT',anchor,'TOPLEFT',30,-30)end
        if not temporary(id)then Z.Call(FCF_SavePositionAndDimensions,frame);Z.Call(FCF_RestorePositionAndDimensions,frame)end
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
            if type(group)=='table'and type(group.members)=='table'and Z.Safe(group.members)and pending(group)then
                kept[#kept+1]=group -- kept as saved; applied once Blizzard has initialized every member
            elseif type(group)=='table'and type(group.members)=='table'and Z.Safe(group.members)then
                local members,people={},nil
                for _,id in ipairs(group.members)do if not seen[id]and valid(id)then seen[id]=true;members[#members+1]=id end end
                if type(group.people)=='table'and Z.Safe(group.people)then
                    for key,on in pairs(group.people)do if type(key)=='string'and on==true then people=people or{};people[key]=true end end
                end
                group.people=people
                if lasts(group,#members)then group.members=members;group.active=index(members,group.active)and group.active or members[1];kept[#kept+1]=group
                else for _,id in ipairs(members)do single(id)end end
            end
        end
        s.list=kept
        for _,group in ipairs(kept)do refresh(group)end
    end)
end
function G.DissolveAll(clear)
    local s=G.State();if not s then return end
    guard(function()
        for _,group in ipairs(s.list)do
            if type(group)=='table'and type(group.members)=='table'then for _,id in ipairs(group.members)do single(id)end end
        end
        if clear then s.list={}end
    end)
end
-- The windows `id` can be moved into: other pulled-out single windows and, once each, other groups (by active member).
function G.MenuTargets(id)
    local targets,seen={},{};local own=G.GroupOf(id)
    if not G.Eligible(id)or own and pending(own)then return targets end
    for _,other in ipairs(windowIds())do
        if other~=id and valid(other)then
            local group=G.GroupOf(other)
            if not group then targets[#targets+1]={id=other}
            elseif not seen[group]and not index(group.members,id)and not pending(group)then
                seen[group]=true;if valid(group.active)then targets[#targets+1]={id=group.active}end
            end
        end
    end
    for _,target in ipairs(targets)do
        local name=Z.Call(FCF_GetChatWindowInfo,target.id)
        target.name=type(name)=='string'and Z.Safe(name)and name or'#'..target.id
    end
    return targets
end
function G.SetEnabled(on)
    local s=G.State();if not s then return end
    s.off=on~=true;if s.off then G.DissolveAll(true)end
    G.Enabled();reindex()
end
local function addMenu(owner,root)
    if not G.Enabled()or type(root)~='table'or type(root.CreateButton)~='function'then return end
    local id=idOf(owner);if not id or not G.Eligible(id)then return end
    local group=G.GroupOf(id);if group and pending(group)then return end
    local targets=G.MenuTargets(id);if #targets==0 and not group then return end
    if root.CreateDivider then root:CreateDivider()end
    for _,target in ipairs(targets)do
        local targetId=target.id
        root:CreateButton(string.format(Z.L('In Fenster „%s“ verschieben','Move to window "%s"'),target.name),function()G.Move(id,targetId)end)
    end
    if group and #group.members>=2 then
        for _,target in ipairs(targets)do
            local targetId=target.id
            root:CreateButton(string.format(Z.L('Gruppe in Fenster „%s“ verschieben','Move group to window "%s"'),target.name),function()G.MoveGroup(id,targetId)end)
        end
    end
    if group then root:CreateButton(Z.L('Eigenes Fenster','Own window'),function()G.Detach(id)end)end
end
local function hookGlobal(name,fn)
    if hooked[name]or type(hooksecurefunc)~='function'or type(_G[name])~='function'then return end
    local function run(...)if idle()then fn(...)end end
    hooked[name]=pcall(hooksecurefunc,name,function(...)pcall(run,...)end)
end
-- Drag and drop: a tab dropped on the tab bar of another pulled-out window (or group) moves into it. The bar is
-- the strip of one tab height above the window's background, where the tabs sit.
local function overBar(id)
    local frame=frameOf(id);local bar=frame and _G[frame:GetName()..'Background'];local tab=tabOf(id)
    if type(bar)~='table'or not tab or not frame:IsShown()then return false end
    local h,bh=Z.Call(tab.GetHeight,tab),Z.Call(bar.GetHeight,bar)
    if type(h)~='number'or type(bh)~='number'then return false end
    return Z.Call(bar.IsMouseOver,bar,h,bh,0,0)==true -- top raised by a tab height, bottom raised to the top
end
local function dropTarget(id)
    local own=G.GroupOf(id)
    for _,other in ipairs(windowIds())do
        if other~=id and valid(other)then
            local group=G.GroupOf(other)
            if(not group or group.active==other and group~=own and not pending(group))and overBar(other)then return other end
        end
    end
end
-- The insert mark of Blizzard's dock (FCFDock_PlaceInsertHighlight), after the last tab of the target.
local dropMark
local function showDrop(target)
    if not target then if dropMark then dropMark:Hide()end return end
    local group=G.GroupOf(target);local last=tabOf(group and group.members[#group.members]or target)
    if not last then return end
    if not dropMark then
        dropMark=CreateFrame('Frame',nil,UIParent);dropMark:SetFrameStrata('DIALOG');dropMark:SetSize(32,32)
        local tex=dropMark:CreateTexture(nil,'ARTWORK');tex:SetAllPoints()
        tex:SetTexture([[Interface\ChatFrame\UI-ChatFrame-DockHighlight]]);tex:SetBlendMode('ADD')
    end
    dropMark:ClearAllPoints();dropMark:SetPoint('BOTTOMLEFT',last,'BOTTOMRIGHT',-15,-4);dropMark:Show()
end
-- Every frame of a tab drag (Blizzard's FCFTab_OnUpdate); not over Blizzard's dock, which has its own mark.
local function dragUpdate(tab)
    local id=idOf(tab);local frame=id and frameOf(id)
    if not frame or frame~=MOVING_CHATFRAME or frame.isDocked then return showDrop(nil)end
    local dock=GENERAL_CHAT_DOCK
    if type(dock)=='table'and Z.Call(dock.IsMouseOver,dock,10,-10,0,10)==true then return showDrop(nil)end
    showDrop(dropTarget(id))
end
-- The docked whisper window of chatType/chatTarget moves into the group that remembers its person. It is shown
-- there when Blizzard selected it in the dock (a whisper the player started), else the group keeps its tab.
local function comeBack(chatType,chatTarget)
    local s=cache.state;if not idle()or not Z.Safe(chatType,chatTarget)or type(s)~='table'then return end
    for _,id in ipairs(windowIds())do
        local f=temporary(id)and frameOf(id)
        if f and whisper(f)and f.chatType==chatType and f.chatTarget==chatTarget and f.isDocked then
            local key=person(f);if not key then return end
            for _,group in ipairs(s.list)do
                if type(group)=='table'and type(group.people)=='table'and group.people[key]and type(group.members)=='table'then
                    local selected=Z.Call(FCFDock_GetSelectedWindow,GENERAL_CHAT_DOCK)==f
                    G.Move(id,group.active,not selected);return
                end
            end
            return
        end
    end
end
local function refreshOf(object)local id=idOf(object);local group=id and G.GroupOf(id);if group then guard(refresh,group)end end
-- Installs the Blizzard hooks once and applies the saved groups; safe to call again at any time.
function G.Apply()
    G.Enabled();reindex()
    -- Blizzard shows every stored-open window and puts its tab back at x=0 on login, /reload and window updates.
    hookGlobal('FloatingChatFrame_Update',function(id)
        local group=G.GroupOf(id);if group then updating=id;guard(refresh,group);updating=nil end
    end)
    hookGlobal('FCF_CheckShowChatFrame',refreshOf)
    -- A window being dragged is left to the drag end below (refreshing would snap it back before Blizzard saves it).
    hookGlobal('FCF_SetTabPosition',function(frame)if frame==nil or frame~=MOVING_CHATFRAME then refreshOf(frame)end end)
    -- A renamed tab changes its width; the tabs after it move along.
    hookGlobal('FCF_SetWindowName',refreshOf)
    -- Moving or resizing the shown window moves and resizes the whole group.
    hookGlobal('FCF_SavePositionAndDimensions',function(frame)
        if frame~=nil and frame==MOVING_CHATFRAME then return end -- a drag: its end below decides
        local id=idOf(frame);local group=id and G.GroupOf(id)
        if group and group.active==id then guard(follow,group)end
    end)
    hookGlobal('FCFTab_OnUpdate',dragUpdate)
    -- Drag end, after Blizzard has saved the dragged position (or docked the window). Dropped on another window's
    -- tab bar: the tab moves into it. Else a dragged member becomes the shown one and the group takes its position.
    hookGlobal('FCF_StopDragging',function(frame)
        showDrop(nil)
        local id=idOf(frame);if not id or frame.isDocked then return end
        local target=dropTarget(id);if target then G.Move(id,target);return end
        local group=G.GroupOf(id);if not group then return end
        if pending(group)then if group.active==id then guard(follow,group)end return end
        guard(function()group.active=id;refresh(group)end)
    end)
    -- A closed member leaves. Blizzard stores a window as closed only when it hides; a hidden member is hidden already.
    -- Before its first update Blizzard may close a window it only believes closed: such a group is left alone.
    -- A closed whisper window leaves too; its person stays remembered, and Blizzard may reuse the window for another.
    hookGlobal('FCF_Close',function(frame,fallback)
        local id=idOf(fallback or frame);if id then who[id]=nil end
        local group=id and G.GroupOf(id);if not group or pending(group)then return end
        guard(function()if not temporary(id)then Z.Call(SetChatWindowShown,id,false)end;leave(id)end)
    end)
    -- A whisper tab put into Blizzard's dock is no longer taken back.
    hookGlobal('FCF_DockFrame',function(frame)
        local id=idOf(frame);if id and who[id]then guard(forget,id)end
        local group=id and G.GroupOf(id);if group and not pending(group)then guard(leave,id)end
    end)
    -- A new whisper window of a remembered person goes back into its group, one frame later: Blizzard still uses
    -- the window as docked right after opening it (it may select it in the dock).
    hookGlobal('FCF_OpenTemporaryWindow',function(chatType,chatTarget)
        local function run()pcall(comeBack,chatType,chatTarget)end
        if type(C_Timer)=='table'and type(C_Timer.After)=='function'then C_Timer.After(0,run)else run()end
    end)
    -- Groups have no minimized state: a member is restored at once.
    hookGlobal('FCF_MinimizeFrame',function(frame)
        local id=idOf(frame);local group=id and G.GroupOf(id)
        if group then guard(function()unminimize(frame);refresh(group)end)end
    end)
    hookGlobal('FCFTab_UpdateColors',function(tab,selected)
        if not selected then return end
        local id=idOf(tab);local group=id and G.GroupOf(id)
        if group and group.active~=id then guard(Z.Call,FCFTab_UpdateColors,tab,false)end
    end)
    -- The tab menu entries of Blizzard's chat tab menu.
    if not hooked.menu and type(Menu)=='table'and type(Menu.ModifyMenu)=='function'then
        hooked.menu=pcall(Menu.ModifyMenu,'MENU_FCF_TAB',function(owner,root)pcall(addMenu,owner,root)end)
    end
    G.Load()
end
