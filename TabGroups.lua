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
    if type(IsBuiltinChatWindow)=='function'then -- main, combat log and voice window
        local ok,builtin=pcall(IsBuiltinChatWindow,frame);if not ok or not Z.Safe(builtin)or builtin then return false end
    end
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
    -- Blizzard's OnHide stores the window as closed; written back only then (7th return: stored shown state).
    local ok,_,_,_,_,_,_,stored=pcall(FCF_GetChatWindowInfo,id)
    if not(ok and Z.Safe(stored)and stored)then Z.Call(SetChatWindowShown,id,true)end
end
local function copyLayout(from,to)
    local point,x,y=Z.Call(GetChatWindowSavedPosition,from);local w,h=Z.Call(GetChatWindowSavedDimensions,from)
    if point then Z.Call(SetChatWindowSavedPosition,to,point,x,y)end
    if w and h then Z.Call(SetChatWindowSavedDimensions,to,w,h)end
end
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
    if group.active==id then group.active=group.members[at]or group.members[at-1]end
end
-- Ends a group; what is left of it becomes windows of their own.
local function dissolve(group)
    local s=G.State();local i=s and index(s.list,group);if i then table.remove(s.list,i)end
    for _,id in ipairs(group.members)do single(id)end
end
-- The other members take the saved position and size of the active one.
local function follow(group)
    for _,id in ipairs(group.members)do
        local f=frameOf(id);if f and id~=group.active then copyLayout(group.active,id);Z.Call(FCF_RestorePositionAndDimensions,f)end
    end
end
local updating -- the window Blizzard has just updated; its isInitialized is set right after the hook
-- Blizzard has not yet applied its stored data to a member (first update after login, or a reset): its window may
-- look closed though it is open. Such a group is neither shortened nor applied until every member is initialized.
local function pending(group)
    for _,id in ipairs(group.members)do local f=frameOf(id);if f and f.isInitialized~=1 and id~=updating then return true end end
    return false
end
local function refresh(group)
    local members=group.members;if type(members)~='table'or pending(group)then return end
    -- A member Blizzard docked or closed, or one no longer allowed, leaves without being touched.
    for i=#members,1,-1 do if not valid(members[i])then drop(group,members[i])end end
    if #members<2 then dissolve(group);return end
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
function G.Move(id,targetId)
    if not G.Enabled()or id==targetId or not G.Eligible(id)or not valid(targetId)then return false end
    return guard(function()
        local frame=frameOf(id);local old=G.GroupOf(id);local target=G.GroupOf(targetId)
        if old and old==target then return false end
        if pending({members={id,targetId}})or old and pending(old)or target and pending(target)then return false end
        unminimize(frame);unminimize(frameOf(targetId))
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
        local group=G.GroupOf(id);local frame=frameOf(id);if not group or not frame or pending(group)then return false end
        leave(id);single(id)
        local anchor=frameOf(group.active) -- the member shown after leaving (or the last one, a window of its own)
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
            if type(group)=='table'and type(group.members)=='table'and Z.Safe(group.members)and pending(group)then
                kept[#kept+1]=group -- kept as saved; applied once Blizzard has initialized every member
            elseif type(group)=='table'and type(group.members)=='table'and Z.Safe(group.members)then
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
-- The windows `id` can be moved into: other pulled-out single windows and, once each, other groups (by active member).
function G.MenuTargets(id)
    local targets,seen={},{};local own=G.GroupOf(id)
    if not G.Eligible(id)or own and pending(own)then return targets end
    for other=1,maxWindows()do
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
    for other=1,maxWindows()do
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
    hookGlobal('FCF_Close',function(frame,fallback)
        local id=idOf(fallback or frame);local group=id and G.GroupOf(id);if not group or pending(group)then return end
        guard(function()Z.Call(SetChatWindowShown,id,false);leave(id)end)
    end)
    hookGlobal('FCF_DockFrame',function(frame)
        local id=idOf(frame);local group=id and G.GroupOf(id);if group and not pending(group)then guard(leave,id)end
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
