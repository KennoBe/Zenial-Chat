local _,Z=...
local U={rows={},headers={},listScroll=0,dirty=false,settingsPage='appearance'};Z.UI=U
local function selected()return Z.store and Z.store:Get(Z.store.db.ui.selected)end
local function textTime(at)return Z.Format.Stamp('%H:%M',at or 0)end
local titles={guild={'Gilde','Guild'},groups={'Gruppen','Groups'},people={'Direktnachrichten','Direct messages'},channels={'Kanäle','Channels'}}
local function caption(group)local a=titles[group]or{'Gespräche','Conversations'};return Z.L(a[1],a[2])end
-- The adapter decides what the current view lists and what may be written (Adapter:Access).
function U.ListFilter(c)return not Z.adapter or Z.adapter:Listed(c)end
local function access(c)if not Z.adapter then return true,c~=nil end;return Z.adapter:Access(c)end
local function writable(c)local _,write=access(c);return c~=nil and write==true end
local function presenceOf(c)
    local p=Z.adapter and Z.adapter.presence
    if not p or not c or(c.kind~='WHISPER'and c.kind~='BN_WHISPER')then return nil,false end
    return p:State(c),true
end
-- Status dot: green online, grey offline, a faint ring colour for unknown. Only the round glyph of the atlas
-- cell is drawn, so the size is the circle's own; a dark ring sets it off from the icon behind it.
local DOT_INSET=20/64
local function roundGlyph(texture,colorKey,alpha)
    Z.Theme.SetIcon(texture,'dot',colorKey,alpha)
    local cell=Z.Theme.iconCells.dot;local column,row=cell%8,math.floor(cell/8)
    texture:SetTexCoord((column+DOT_INSET)/8,(column+1-DOT_INSET)/8,(row+DOT_INSET)/4,(row+1-DOT_INSET)/4)
end
local function newDot(parent,size)
    local f=CreateFrame('Frame',nil,parent);f:SetSize(size+4,size+4)
    f.ring=f:CreateTexture(nil,'OVERLAY',nil,1);f.ring:SetAllPoints();roundGlyph(f.ring,'side',1)
    f.fill=f:CreateTexture(nil,'OVERLAY',nil,2);f.fill:SetPoint('CENTER');f.fill:SetSize(size,size)
    return f
end
local function paintDot(dot,state)
    roundGlyph(dot.fill,state=='online'and'online'or state=='offline'and'muted'or'line',state and 1 or .7)
end
function U.Notice(message)
    U.Build();local show=message~=nil and message~=''
    U.notice:SetText(message or'')
    -- The line takes its own room above the input: the window is laid out again with the next frame.
    if U.notice:IsShown()~=show then U.notice:SetShown(show);U.composerPending=true end
end
function U.RequestRefresh(reason,key)
    -- A status change redraws only the dots, never the transcript.
    if reason=='presence'then if U.frame then U.RefreshPresence(key)end;return end
    U.dirty=true
    -- The guild view or the rights changed: a running sidebar search follows the new filter.
    if(reason=='guildview'or reason=='access'or reason=='identity')and U.frame and U.query and U.query~=''and Z.adapter then
        local a=Z.adapter.access or{}
        local signature=tostring(Z.adapter:GuildView())..'|'..tostring(a.officerRead)
        if signature~=U.filterSignature then U.filterSignature=signature;if U.QueryChanged then U.QueryChanged()end end
    end
    -- A draft stored from outside (the notice, a restored failed message) reaches an input nobody is typing
    -- in, or an empty one.
    if reason=='draft'and key and key==U.loadedKey and U.input and(not U.input:HasFocus()or U.input:GetText()=='')then
        local c=Z.store:Get(key)
        if c and U.input:GetText()~=(c.draft or'')then
            U.historyPos=nil;U.historyDraft=nil;U.historyValue=nil
            U.loadingDraft=true;U.input:SetText(c.draft or'');U.loadingDraft=false
        end
    end
    if reason=='selection'and key and U.input and U.loadedKey~=key then
        local c=Z.store:Get(key)
        if c then
            U.historyPos=nil;U.historyDraft=nil;U.historyValue=nil
            U.loadingDraft=true;U.input:SetText(c.draft or'');U.loadingDraft=false;U.loadedKey=key
        end
    end
    if reason=='message'or reason=='clear'or reason=='clear-all'then
        if not key or Z.store and key==Z.store.db.ui.selected then U.indexDirty=true end
        U.lastActivity=Z.Clock()
        if U.SearchChanged then U.SearchChanged(reason)end
    end
end
function U.SetAtEnd(value)U.atEnd=value==true end
function U.ScrollTo(value)
    if not U.frame then return end
    U.scroll=math.max(0,math.min(U.maximum or 0,tonumber(value)or 0));U.atEnd=(U.maximum or 0)-U.scroll<=2
    Z.Transcript.Render(U)
end
function U.SaveGeometry()
    if not U.frame then return end
    local d=Z.store.db.ui;d.width,d.height=U.frame:GetWidth(),U.frame:GetHeight()
    local x,y=U.frame:GetCenter();local px,py=UIParent:GetCenter();local scale=U.frame:GetScale()
    if x and y and px and py then d.x=x-px/scale;d.y=y-py/scale end
end
function U.SetSetting(key,value)
    Z.store.settings[key]=value;Z.Format.ResetDayCache()
    if U.frame then U.indexDirty=true;U.indexFull=true;U.Layout();U.Refresh();U.UpdateAlpha()end
end
function U.UpdateAlpha()
    if not U.frame then return end
    local active=U.frame:IsMouseOver()or U.input:HasFocus()or U.search:HasFocus()
    local value=active and Z.store.settings.alphaActive or Z.store.settings.alphaInactive
    if U.currentAlpha~=value then U.currentAlpha=value;Z.ChatTheme.Opacity(value)end
end
function U.ResetGeometry()
    local d=Z.store.db.ui;d.width,d.height,d.x,d.y=1060,680,0,0;Z.store.settings.locked=false
    U.frame:ClearAllPoints();U.frame:SetPoint('CENTER',UIParent,'CENTER',0,0);U.frame:SetSize(1060,680);U.Layout()
end
function U.RestoreRecovery(attempt)
    if not attempt then return end
    local c=selected();if not c then return end
    if U.input:GetText()~=''then
        U.Notice(Z.L('Dein neuer Entwurf bleibt erhalten. Kopiere den fehlgeschlagenen Text aus dem Auswahlfeld.','Your new draft is kept. Copy the failed message from the recovery field.'))
        U.ShowCopy(attempt.text);return
    end
    U.input:SetText(attempt.text);Z.adapter:DismissRecovery(attempt.id);U.recovery:Hide();U.input:SetFocus()
end
-- Up and Down walk through what was sent. The draft that was being typed is put aside while
-- browsing and comes back after the newest entry. In a text with several lines the arrows keep
-- moving the cursor until it reaches the first or the last line.
function U.HistoryArrow(key)
    local c=selected();if not c or not Z.store.settings.inputHistory then return end
    if key~='UP'and key~='DOWN'then return end
    local text=U.input:GetText();local cursor=U.input:GetCursorPosition()
    if key=='UP'and text:sub(1,cursor):find('\n',1,true)then return end
    if key=='DOWN'and(not U.historyPos or text:sub(cursor+1):find('\n',1,true))then return end
    local list=Z.store:SentList(c.key);if#list==0 then return end
    local position=U.historyPos
    if key=='UP'then
        if not position then U.historyDraft=text;position=#list else position=math.max(1,position-1)end
    else position=position+1 end
    local value
    if position>#list then position=nil;value=U.historyDraft or''else value=list[position]end
    U.historyPos=position;U.historyValue=value
    U.loadingDraft=true;U.input:SetText(value);U.loadingDraft=false
    U.input:SetCursorPosition(#value)
    if not position then U.historyDraft=nil end
end
local function endHistory()U.historyPos=nil;U.historyDraft=nil end
function U.Submit()
    local c=selected();if not c or not writable(c)then return end
    local text=U.input:GetText()
    local ok,err,_,_,rest=Z.adapter:Send(c,text)
    if ok then Z.store:AddSent(c.key,text);endHistory();U.unreadFrom=nil;U.indexDirty=true;U.indexFull=true;U.input:SetText('');Z.store:SetDraft(c.key,'');U.Notice('');U.RequestRefresh('message',c.key)
    else
        -- lines before the failed one are sent: only the rest stays in the input
        if rest then U.input:SetText(rest);Z.store:SetDraft(c.key,rest);U.RequestRefresh('message',c.key)end
        U.Notice(err or Z.L('Nachricht konnte nicht gesendet werden.','Message could not be sent.'))
    end
end
-- Blizzard's functions are only observed after they ran (hooksecurefunc), never replaced, and Blizzard's chat
-- line is never touched from here. When one native path calls the other, the hook of each sees the same call:
-- the same value within the same frame (same GetTime) is handled once.
local function repeated(slot,value)
    local now=Z.Clock();local last=U.hookLast and U.hookLast[slot]
    if last and last.value==value and last.at==now then return true end
    U.hookLast=U.hookLast or{};U.hookLast[slot]={value=value,at=now};return false
end
-- A shift-clicked link lands in this window's input only while the window is shown and the input has the keyboard.
local function onLink(link)
    if not(U.frame and U.input and U.frame:IsShown()and U.input:HasFocus())then return end
    if not Z.Safe(link)or type(link)~='string'or link==''or repeated('link',link)then return end
    U.input:Insert(link)
end
-- The whisper conversation for a character name as the game passes it; nil for the own character, a token or markup.
local function whisperSpec(name)
    local a=Z.adapter;name=a:Text(name);name=name and name:match('^%s*(.-)%s*$')
    -- A token or markup is not a character name.
    if not name or name==''or name:find('|',1,true)then return nil end
    local own=a:NameKey(a.me.name);if own and a:NameKey(name)==own then return nil end
    return{kind='WHISPER',target=a:FullName(name,a.me.realm)or name,name=name,scope=a.me.realm}
end
-- Only a friend found without doubt; the conversation is keyed by BattleTag like an incoming whisper.
local function bnetSpec(name)
    local tag,account=Z.adapter:AccountByName(name);if not tag then return nil end
    return{kind='BN_WHISPER',target=tag,name=account}
end
-- A left click on a name and "Whisper" in the game menus stay with the game chat line: only the entry below opens this window.
-- "Whisper in Zenial Chat" in the right-click menu of a chat name, a target and a group member: the conversation opens and its input takes the
-- keyboard, the game's chat line is not opened. The keyboard is only taken while no other field has it (the game's
-- chat line losing it from addon code would taint the chat type, see ZenialCommunity WHISPER-BOX.md).
local MENUS={MENU_UNIT_FRIEND='WHISPER',MENU_UNIT_BN_FRIEND='BN_WHISPER',MENU_UNIT_PLAYER='UNIT',MENU_UNIT_TARGET='UNIT',
    MENU_UNIT_PARTY='UNIT',MENU_UNIT_RAID_PLAYER='UNIT',MENU_UNIT_RAID='UNIT'}
-- The name comes from the unit: the two name parts of the menu context are not the name to whisper to in Forever.
-- No entry for creatures and for players of the other faction, who cannot be whispered.
local function unitSpec(unit)
    local a=Z.adapter;local p=a.api;unit=a:Text(unit)
    if not unit or a:Call(p.UnitIsPlayer,unit)~=true then return nil end
    local faction=a:Text(a:Call(p.UnitFactionGroup,unit))
    if faction and a.me.faction and faction~=a.me.faction then return nil end
    return whisperSpec(a:Call(p.GetUnitName,unit,true))
end
function U.MenuSpec(tag,context)
    if not(Z.ready and Z.store and Z.adapter)or type(context)~='table'then return nil end
    -- Menus of the friends list get no entry: an addon entry there leaves the list tainted, and the game then blocks
    -- its next refresh (C_BattleNet.SearchFriends). Menus of chat names carry no friendsList.
    if context.friendsList~=nil then return nil end
    local a=Z.adapter
    if MENUS[tag]=='BN_WHISPER'then
        local tag2,account=a:Account(context.bnetIDAccount)
        if tag2 then return{kind='BN_WHISPER',target=tag2,name=account}end
        local name=a:Text(context.name);if not name or name==''then return nil end
        return bnetSpec(name)
    end
    if MENUS[tag]=='UNIT'then return unitSpec(context.unit)end
    if MENUS[tag]~='WHISPER'then return nil end
    local name,server=a:Text(context.name),a:Text(context.server)
    if name and server and server~=''and not name:find('-',1,true)then name=name..'-'..server end
    return whisperSpec(name)
end
local function focusIfFree(c)
    if not writable(c)or type(GetCurrentKeyBoardFocus)~='function'then return end
    local ok,focus=pcall(GetCurrentKeyBoardFocus)
    if ok and(focus==nil or focus==U.input)then U.input:SetFocus()end
end
function U.OpenFromMenu(spec)
    local c=spec and Z.store:Ensure(spec);if not c or U.Select(c.key)==false then return end
    focusIfFree(c)
end
-- For other ZENIAL addons (the whisper buttons of ZENIAL Community): opens the whisper conversation with a
-- character; text (optional) replaces the input text like in Community's own whisper box. Nothing is sent. The
-- keyboard follows the menu entry's rule. Returns true when the conversation is shown.
function U.OpenFromAddon(target,text)
    if not Z.ready and Z.Initialize then Z.Initialize()end
    if not(Z.ready and Z.store and Z.adapter)then return false end
    local spec=whisperSpec(target);if not spec then return false end
    local c=Z.store:Ensure(spec);if not c or U.Select(c.key)==false or not U.frame:IsShown()then return false end
    text=Z.adapter:Text(text)
    if text and text~=''and writable(c)then U.input:SetText(text)end
    focusIfFree(c)
    return true
end
function Z.OpenWhisper(target,text)
    local ok,shown=pcall(U.OpenFromAddon,target,text)
    return ok and shown==true
end
-- For other ZENIAL addons (the guild welcome of ZENIAL Community): opens the conversation of the current guild; text
-- (optional) replaces the input text. Nothing is sent, the player presses Enter. The keyboard follows the menu entry's
-- rule. False without a guild or without the right to write there (the caller then opens its own box).
function U.OpenGuildFromAddon(text)
    if not Z.ready and Z.Initialize then Z.Initialize()end
    if not(Z.ready and Z.store and Z.adapter and Z.adapter.guildScope)then return false end
    local c=Z.store:Get(Z.Store.Key({kind='GUILD',scope=Z.adapter.guildScope}))
    if not writable(c)or U.Select(c.key)==false or not U.frame:IsShown()then return false end
    text=Z.adapter:Text(text)
    if text and text~=''then U.input:SetText(text)end
    focusIfFree(c)
    return true
end
function Z.OpenGuild(text)
    local ok,shown=pcall(U.OpenGuildFromAddon,text)
    return ok and shown==true
end
function U.AttachMenu()
    if U.menuAttached or type(Menu)~='table'or type(Menu.ModifyMenu)~='function'then return end
    U.menuAttached=true
    for tag in pairs(MENUS)do
        pcall(Menu.ModifyMenu,tag,function(_,root,context)
            local ok,spec=pcall(U.MenuSpec,tag,context)
            if not ok or not spec or type(root)~='table'or type(root.CreateButton)~='function'then return end
            if root.CreateDivider then root:CreateDivider()end
            root:CreateButton(Z.L('In Zenial Chat flüstern','Whisper in Zenial Chat'),function()U.OpenFromMenu(spec)end)
        end)
    end
end
U.hooked={}
local function hook(owner,label,key,fn)
    local id=label..'.'..key
    if U.hooked[id]or type(hooksecurefunc)~='function'or type(owner)~='table'or type(owner[key])~='function'then return end
    local ok
    if owner==_G then ok=pcall(hooksecurefunc,key,fn)else ok=pcall(hooksecurefunc,owner,key,fn)end
    U.hooked[id]=ok or nil
end
-- Idempotent: each function is hooked at most once.
function U.InstallHooks()
    local util=type(ChatFrameUtil)=='table'and ChatFrameUtil or nil
    hook(util,'ChatFrameUtil','InsertLink',onLink);hook(_G,'_G','ChatEdit_InsertLink',onLink)
    U.AttachMenu()
end
-- Bytes as the game counts them, the same limit the adapter checks before sending; shown once a text gets near the
-- limit. Every line goes out as its own message, so a text of several lines counts its longest line.
function U.UpdateCount()
    local f=U.inputCount;if not f then return end
    local c=selected();local text=U.input:GetText()or''
    local max=c and c.kind=='BN_WHISPER'and 500 or 255
    local bytes=0
    for line in(text..'\n'):gmatch('(.-)\r?\n')do if #line>bytes then bytes=#line end end
    local show=c~=nil and U.inputBackground:IsShown()and bytes>=max*.8
    f:SetShown(show);if not show then return end
    f:SetText(bytes..'/'..max);f:SetTextColor(Z.ChatTheme.Color(bytes>max and'red'or'muted'))
end
-- terms (optional) highlights what was searched for in the opened conversation.
function U.Select(key,messageId,terms)
    U.Build();local c=Z.store:Get(key);if not c then return end
    -- An officer chat without the right to read is never opened (a bookmark, a search hit). Returns false.
    local listed,_,why=access(c)
    if why=='officer'then U.Notice(Z.L('Kein Zugriff auf den Offizier-Chat.','No access to the officer chat.'));return false end
    if U.unreadOnly and key~=U.unreadKept then U.unreadKept=(tonumber(c.unread)or 0)>0 and key or nil end
    local old=selected()
    if old and U.loadedKey==old.key then Z.store:SetDraft(old.key,U.historyPos and U.historyDraft or U.input:GetText())end
    -- A guild chat opened from outside the list (notice, bookmark) brings its guild into view, so that the
    -- sidebar and the input agree and a later identity refresh keeps the choice.
    if not listed and Z.adapter and(c.kind=='GUILD'or c.kind=='OFFICER')then Z.adapter:SetGuildView(Z.adapter:CanonicalScope(c.scope))end
    endHistory()
    -- Leaving a conversation while reading further up keeps the place for the way back.
    U.scrollMemory=U.scrollMemory or{}
    if old and old.key~=key then U.scrollMemory[old.key]=not U.atEnd and U.anchor or nil end
    if U.searchPanel then U.searchPanel:Hide();U.panelSearch=nil end
    U.highlightId=messageId;U.highlightKey=key;U.highlightTerms=terms
    if old and old.key~=key then U.Notice('')end
    U.unreadFrom=nil;U.lastUnread=0
    U.input:ClearFocus();if U.CloseQuick then U.CloseQuick()end;Z.store:Select(key);Z.store:SetClosed(key,false)
    U.loadingDraft=true;U.input:SetText(c.draft or'');U.loadingDraft=false;U.loadedKey=key
    U.CloseSettings()
    local remembered=not messageId and old and old.key~=key and Z.store.settings.rememberScroll and(c.unread or 0)==0 and U.scrollMemory[key]or nil
    U.indexDirty=true;U.indexFull=true;U.indexSignature=nil;U.anchor=remembered;U.scroll=0;U.atEnd=not messageId and not remembered
    U.windowKey=nil;Z.Transcript.PrepareWindow(U,c,messageId or remembered and remembered.id or nil)
    if Z.adapter and Z.adapter.presence then Z.adapter.presence:Probe(c)end
    U.frame:Show();U.Layout();U.Refresh()
    if messageId then Z.Transcript.Reveal(U,c,messageId)end
end
-- Back from the settings to the conversation list and the chat.
function U.CloseSettings()
    if U.menu then U.menu:Hide()end
    if Z.Form and Z.Form.ClosePopups then Z.Form.ClosePopups()end
    U.settingsPanel:Hide();U.listPanel:Show();U.chatPanel:Show();U.back:Hide()
end
function U.Open()
    if not Z.ready then Z.Initialize()end
    U.Build();U.frame:Show();U.Layout();U.Refresh()
    local c=selected()
    if Z.store.settings.focusOnOpen and c and writable(c)and not U.settingsPanel:IsShown()then U.input:SetFocus()end
end
function U.Toggle()
    if U.frame and U.frame:IsShown()then U.frame:Hide()else U.Open()end
end
function U.ShowMenu(anchor,items,atCursor)
    if not atCursor and U.menu and U.menu:IsShown()and U.menu.anchor==anchor then U.menu:Hide();return end
    if U.menu then U.menu:Hide()end
    local T=Z.ChatTheme;local menu=U.menu or T.Menu(U.frame);U.menu=menu
    menu.anchor=not atCursor and anchor or nil
    menu:SetFrameStrata('TOOLTIP');menu:SetSize(250,#items*30+12);menu:ClearAllPoints()
    if atCursor then
        -- The cursor starts inside the corner, so leaving the menu is what closes it.
        local x,y=GetCursorPosition();local scale=menu:GetEffectiveScale()
        menu:SetClampedToScreen(true);menu:SetPoint('TOPLEFT',UIParent,'BOTTOMLEFT',x/scale-6,y/scale+6)
        local idle=0
        menu:SetScript('OnUpdate',function(self,elapsed)
            if self:IsMouseOver()then idle=0 else idle=idle+elapsed;if idle>=.4 then self:Hide()end end
        end)
    else
        menu:SetPoint('TOPRIGHT',anchor,'BOTTOMRIGHT',0,-2);menu:SetScript('OnUpdate',nil)
    end
    menu.buttons=menu.buttons or{}
    for i,item in ipairs(items)do
        local b=menu.buttons[i]
        if not b then
            b=T.Button(menu,'',nil,'ghost');menu.buttons[i]=b
            b.label:ClearAllPoints();b.label:SetPoint('TOPLEFT',b,'TOPLEFT',10,-3);b.label:SetPoint('BOTTOMRIGHT',b,'BOTTOMRIGHT',-8,3);b.label:SetJustifyH('LEFT')
        end
        b.label:SetText(item.text);b:SetScript('OnClick',function()menu:Hide();item.run()end);T.Place(b,6,6+(i-1)*30,238,28,menu);b:Show()
        -- A header line shows text only and takes no clicks.
        if item.header or b.headerSet then b:EnableMouse(not item.header);b.headerSet=item.header or nil end
    end
    for i=#items+1,#menu.buttons do menu.buttons[i]:Hide()end;menu:Show()
end
function U.Confirm(text,action)
    local T=Z.ChatTheme
    U.input:ClearFocus();U.search:ClearFocus()
    if not U.confirm then
        local f=T.Dialog(U.frame);f:SetFrameStrata('DIALOG');f:SetSize(360,150);f:SetPoint('CENTER');f.label=T.Text(f,'',14,false)
        T.Place(f.label,18,18,324,65,f);f.label:SetWordWrap(true)
        f.yes=T.Button(f,Z.L('Löschen','Delete'),function()local callback=f.action;f:Hide();callback()end,'danger')
        f.no=T.Button(f,Z.L('Abbrechen','Cancel'),function()f:Hide()end)
        T.Place(f.yes,18,108,150,28,f);T.Place(f.no,192,108,150,28,f);U.confirm=f
    end
    U.confirm.label:SetText(text);U.confirm.action=action;U.confirm:Show()
end
-- large is for long texts such as an excerpt or an export.
function U.ShowCopy(text,title,large)
    if not U.copy then
        local T=Z.ChatTheme;local f=T.Dialog(U.frame);f:SetPoint('CENTER');f:SetFrameStrata('DIALOG')
        f.edit,f.background=T.Input(f);f.edit:SetMultiLine(true)
        -- Long text scrolls inside the frame instead of running out of it.
        f.scroll=CreateFrame('ScrollFrame',nil,f.background);f.scroll:SetClipsChildren(true);f.scroll:SetPoint('TOPLEFT',f.background,'TOPLEFT',2,-2);f.scroll:SetPoint('BOTTOMRIGHT',f.background,'BOTTOMRIGHT',-2,2)
        f.edit:ClearAllPoints();f.scroll:SetScrollChild(f.edit)
        f.scroll:EnableMouseWheel(true);f.scroll:SetScript('OnMouseWheel',function(self,delta)
            self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(),self:GetVerticalScroll()-delta*40)))
        end)
        f.edit:SetScript('OnCursorChanged',function(_,_,y,_,height)
            local top=f.scroll:GetVerticalScroll();local view=f.scroll:GetHeight();y=-y
            if y<top then f.scroll:SetVerticalScroll(y)elseif y+height>top+view then f.scroll:SetVerticalScroll(y+height-view)end
        end)
        f.title=Z.Kit.Text(f,'','title')
        f.header=Z.Kit.DialogHeader(f,f.title,function()f.edit:ClearFocus();f:Hide()end);f.close=f.header.close
        f.edit:SetScript('OnEscapePressed',function(self)self:ClearFocus();f:Hide()end);U.copy=f
    end
    local width,height=large and 620 or 420,large and 420 or 180
    do
        local f=U.copy;local T=Z.ChatTheme
        f:SetSize(width,height);T.Place(f.background,12,54,width-24,height-66,f);f.header:SetSubtitle('')
        f.edit:SetWidth(width-32);f.edit:SetHeight(height-70)
    end
    -- The same native dialog serves selection/search/new-target workflows.
    -- Remove old callbacks before assigning content to a different workflow.
    U.copy.edit:SetScript('OnTextChanged',nil)
    U.copy.edit:SetScript('OnEnterPressed',function(self)self:ClearFocus()end)
    U.copy.edit:SetMultiLine(true)
    U.copy.title:SetText(title or Z.L('Text kopieren · Strg+C','Copy text · Ctrl+C'))
    U.copy.scroll:SetVerticalScroll(0)
    U.copy:Show();U.copy.edit:SetText(text or'');U.copy.edit:SetFocus();U.copy.edit:HighlightText()
end
-- A single-line prompt in the copy window; Enter hands the text over.
function U.Prompt(title,text,fn)
    U.ShowCopy(text or'',title);U.copy.edit:SetMultiLine(false)
    U.copy.edit:SetScript('OnEnterPressed',function(self)
        local value=self:GetText();self:ClearFocus();U.copy:Hide();fn(value)
    end)
end
-- Puts a quote at the cursor. Nothing is sent until the user does it.
function U.QuoteMessage(msg,mode)
    local c=selected();if not c or not writable(c)or not msg or msg.deleted then return end
    U.input:SetFocus();U.input:Insert(Z.Format.Quote(c,msg,mode))
end
function U.OpenWhisper(name)
    local native=Z.adapter:FullName(name,Z.adapter.me.realm)or name
    local c=Z.store:Ensure({kind='WHISPER',target=native,name=name,scope=Z.adapter.me.realm})
    U.OpenFromMenu(c)
end
function U.ExportConversation(c)
    local text,shown,total=Z.Format.Export(c)
    local title=Z.L('Verlauf exportieren · Strg+C','Export history · Ctrl+C')
    if shown<total then title=string.format(Z.L('Die neuesten %d von %d Nachrichten · Strg+C','Newest %d of %d messages · Ctrl+C'),shown,total)end
    U.ShowCopy(text,title,true)
end
function U.ConversationMenu(anchor,c)
    if not c then return end
    U.ShowMenu(anchor,{
        {text=Z.L('Neue Nachricht …','New message …'),run=U.StartConversation},
        {text=c.pinned and Z.L('Lösen','Unpin')or Z.L('Anpinnen','Pin'),run=function()Z.store:SetPinned(c.key,not c.pinned)end},
        {text=c.muted and Z.L('Stummschaltung aufheben','Unmute')or Z.L('Stummschalten','Mute'),run=function()Z.store:SetMuted(c.key,not c.muted)end},
        {text=Z.L('Gespräch schließen','Close conversation'),run=function()Z.store:SetClosed(c.key,true);if selected()==c then Z.store:Select(nil);U.Refresh()end end},
        {text=Z.L('Verlauf löschen …','Clear history …'),run=function()U.Confirm(Z.L('Diesen lokalen Verlauf löschen?','Clear this local history?'),function()Z.store:Clear(c.key)end)end},
        {text=Z.L('Gespräch entfernen …','Remove conversation …'),run=function()U.Confirm(Z.L('Dieses Gespräch mit seinem Verlauf entfernen?','Remove this conversation and its history?'),function()Z.store:Remove(c.key);U.Refresh()end)end},
        {text=Z.L('In diesem Gespräch suchen …','Search this conversation …'),run=function()U.OpenSearch(c.key)end},
        {text=Z.L('Anzeigenamen ändern …','Change display name …'),run=function()
            U.Prompt(Z.L('Anzeigename · Leer lässt den Originalnamen','Display name · Empty keeps the original name'),c.alias or'',function(value)Z.store:SetAlias(c.key,value)end)
        end},
        {text=c.notify=='always'and Z.L('Hinweise: nach Chatart','Alerts: by chat type')or Z.L('Hinweise: immer','Alerts: always'),run=function()Z.store:SetNotify(c.key,c.notify~='always'and'always'or nil)end},
        {text=Z.L('Verlauf exportieren …','Export history …'),run=function()U.ExportConversation(c)end},
    })
end
-- Addons have no clipboard access: copying means the selected text in the copy window plus Ctrl+C.
function U.MessageMenu(anchor,msg)
    if not msg or msg.deleted then return end
    local text=Z.Plain(msg.text);if text==''then return end
    local c=selected()
    local items={{text=Z.L('Nachricht kopieren','Copy message'),run=function()U.ShowCopy(text)end}}
    local name=not msg.senderPending and Z.Plain(msg.outgoing and msg.ownCharacter or msg.sender)or''
    if name~=''then items[2]={text=Z.L('Name kopieren','Copy name'),run=function()U.ShowCopy(name)end}end
    if not c then U.ShowMenu(anchor,items,true);return end
    local function add(label,run)items[#items+1]={text=label,run=run}end
    add(Z.L('Mit Absender kopieren','Copy with sender'),function()U.ShowCopy(Z.Format.MessageLine(c,msg,'sender'))end)
    add(Z.L('Mit Zeit und Absender kopieren','Copy with time and sender'),function()U.ShowCopy(Z.Format.MessageLine(c,msg,'time'))end)
    if writable(c)then add(Z.L('Zitieren','Quote'),function()U.QuoteMessage(msg)end)end
    if Z.Bookmarks then
        if Z.Bookmarks.Has(c.key,msg.id)then
            add(Z.L('Lesezeichen entfernen','Remove bookmark'),function()Z.Bookmarks.Remove(c.key,msg.id);U.Refresh()end)
        else
            add(Z.L('Lesezeichen setzen','Add bookmark'),function()
                local ok,why=Z.Bookmarks.Add(c,msg)
                if ok then U.Refresh()
                elseif why=='limit'then U.Notice(string.format(Z.L('Höchstens %d Lesezeichen. Entferne zuerst einige.','At most %d bookmarks. Remove some first.'),Z.Bookmarks.MAX))end
            end)
        end
    end
    -- Character actions only for a real character name; a Battle.net account has its own native menu.
    if name~=''and not msg.outgoing and c.kind~='BN_WHISPER'then
        if c.kind~='WHISPER'then add(Z.L('Anflüstern','Whisper'),function()U.OpenWhisper(name)end)end
        local invite=C_PartyInfo and C_PartyInfo.InviteUnit
        if type(invite)=='function'then add(Z.L('In Gruppe einladen','Invite to group'),function()Z.Call(invite,name)end)end
    end
    add(Z.L('In diesem Gespräch suchen …','Search this conversation …'),function()U.OpenSearch(c.key)end)
    -- A stretch of messages: first the start, then the end, as a right-click on each.
    local start=U.rangeStart and Z.store:IndexOf(c.key,U.rangeStart)
    if start then
        local here=Z.store:IndexOf(c.key,msg.id) or start
        add(Z.L('Ausschnitt bis hier kopieren','Copy excerpt up to here'),function()
            local first,last=math.min(start,here),math.max(start,here)
            U.rangeStart=nil;U.Refresh();U.ShowCopy(Z.Format.Lines(c,first,last,'time'),nil,true)
        end)
        add(Z.L('Ausschnitt abbrechen','Cancel excerpt'),function()U.rangeStart=nil;U.Refresh()end)
    else
        add(Z.L('Ausschnitt ab hier …','Excerpt from here …'),function()
            U.rangeStart=msg.id;U.Refresh()
            U.Notice(Z.L('Rechtsklick auf die letzte Nachricht: Ausschnitt bis hier kopieren.','Right-click the last message: Copy excerpt up to here.'))
        end)
    end
    U.ShowMenu(anchor,items,true)
end
-- The Blizzard player menu is protected: its "copy name" entry is blocked for addons. A right click on a
-- player name opens this menu instead. link is a player: or BNplayer: link; conv is the whisper conversation
-- of a list row, when the click came from there. Returns false for anything that is not such a link.
local function baseName(name)return(tostring(name):lower():match('^[^%- ]+')or'')end
local function isOwnName(name)
    local me=Z.adapter and Z.adapter.me and Z.adapter.me.name
    if type(me)~='string'or me==''then return false end
    local a,b=tostring(name):lower(),me:lower()
    if a==b then return true end
    return not a:find('[%- ]')and baseName(a)==baseName(b)
end
local function bnConversation(account,conv)
    if conv and conv.kind=='BN_WHISPER'then return conv end
    local current=selected()
    local function matches(c)
        if not c or c.kind~='BN_WHISPER'or type(c.target)~='string'or not Z.adapter then return false end
        local id=Z.adapter:ResolveAccount(c.target)
        return id~=nil and tostring(id)==tostring(account)
    end
    if matches(current)then return current end
    for _,c in pairs(Z.store.conversations)do if matches(c)then return c end end
end
-- Left click on a name in this window: the whisper conversation opens here. The game's own whisper line is not used:
-- opened from addon code it taints the shared chat line values, and the game then blocks its friends list
-- (C_BattleNet.SearchFriends). Returns false for anything that is not a name link.
function U.LinkWhisper(link)
    local kind,name,account=link:match('^(%a+):([^:]+):?([^:]*)')
    if kind~='player'and kind~='BNplayer'then return false end
    if kind=='BNplayer'then
        local tag,known=Z.adapter:Account(tonumber(account))
        local c=bnConversation(account)or tag and{kind='BN_WHISPER',target=tag,name=known}
        if c then U.OpenFromMenu(c)end
        return true
    end
    name=Z.Plain(name)or''
    if name~=''and not isOwnName(name)then U.OpenWhisper(name)end
    return true
end
function U.LinkMenu(link,conv)
    if not Z.Safe(link)or type(link)~='string'then return false end
    local kind,rest=link:match('^(%a+):(.*)$')
    local bn=kind=='BNplayer'
    if kind~='player'and not bn then return false end
    local name,account=rest:match('^([^:]+):?([^:]*)')
    name=name and Z.Plain(name)or''
    if name==''then return false end
    local items={{text='|cffffd100'..name..'|r',header=true,run=function()end}}
    local function add(label,run)items[#items+1]={text=label,run=run}end
    local own=bn and Z.Call(BNIsSelf,tonumber(account))==true or not bn and isOwnName(name)
    local function copy()U.ShowCopy(name,Z.L('Name kopieren · Strg+C','Copy name · Ctrl+C'))end
    if own then
        add(Z.L('Name kopieren','Copy name'),copy)
    elseif bn then
        local target=bnConversation(account,conv)
        if target then add(Z.L('Flüstern','Whisper'),function()U.OpenFromMenu(target)end)end
        add(Z.L('Name kopieren','Copy name'),copy)
    else
        add(Z.L('Flüstern','Whisper'),function()
            if conv and conv.kind=='WHISPER'then U.OpenFromMenu(conv)else U.OpenWhisper(name)end
        end)
        local invite=C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
        if type(invite)=='function'then add(Z.L('In Gruppe einladen','Invite to group'),function()Z.Call(invite,name)end)end
        add(Z.L('Name kopieren','Copy name'),copy)
        local friends=C_FriendList
        if friends then
            local legacy=type(friends.IsLegacyFriendSystemEnabled)~='function'or Z.Call(friends.IsLegacyFriendSystemEnabled)~=false
            local known=type(friends.GetFriendInfo)=='function'and Z.Call(friends.GetFriendInfo,name)~=nil
            if legacy and not known and type(friends.AddFriend)=='function'then
                add(Z.L('Freund hinzufügen','Add friend'),function()Z.Call(friends.AddFriend,name)end)
            end
            local ignored=type(friends.IsIgnored)=='function'and Z.Call(friends.IsIgnored,name)==true
            local add_,del_,toggle=friends.AddIgnore,friends.DelIgnore,friends.AddOrDelIgnore
            if ignored and type(del_)=='function'or not ignored and type(add_)=='function'or type(toggle)=='function'then
                add(ignored and Z.L('Nicht mehr ignorieren','Stop ignoring')or Z.L('Ignorieren','Ignore'),function()
                    local fn=ignored and del_ or add_
                    if type(fn)~='function'then fn=toggle end
                    Z.Call(fn,name)
                end)
            end
        end
        -- Only offered while ZENIAL Community is loaded and exposes its rating card.
        local ok,prompt=pcall(function()local community=_G.ZenialCommunity;return type(community)=='table'and community.RatingPrompt or nil end)
        if ok and type(prompt)=='table'and type(prompt.MenuPlayer)=='function'and type(prompt.OpenFor)=='function'then
            local okMember,member=pcall(prompt.MenuPlayer,{name=name})
            if okMember and member then add(Z.L('Spieler bewerten','Rate player'),function()pcall(prompt.OpenFor,member)end)end
        end
    end
    U.ShowMenu(nil,items,true)
    return true
end
local function conversationRow(index)
    if U.rows[index]then return U.rows[index]end
    local T=Z.ChatTheme;local row=CreateFrame('Button',nil,U.listCanvas,'BackdropTemplate');T.Panel(row,'sidebar','line')
    row.icon=T.Icon(row,{});row.name=T.Text(row,'',14,true);row.preview=T.Text(row,'',12,false,'muted')
    T.LabelFont(row.preview,12,false,'muted');row.name:SetWordWrap(false);row.preview:SetWordWrap(false);T.PlainIcon(row.icon,true)
    -- Edge of the opened conversation.
    row.edge=row:CreateTexture(nil,'ARTWORK');row.edge:SetColorTexture(T.Color('gold'));row.edge:SetPoint('TOPLEFT',0,-3);row.edge:SetPoint('BOTTOMLEFT',0,3);row.edge:SetWidth(3)
    row.time=T.Text(row,'',10,false,'muted');T.LabelFont(row.time,10,false,'muted');row.time:SetJustifyH('RIGHT')
    row.badge=T.Frame(row,'count','count');row.count=T.Text(row.badge,'',11,true,'countText');T.LabelFont(row.count,10,true,'countText')
    if row.count.SetShadowColor then row.count:SetShadowColor(0,0,0,0)end
    row.count:SetPoint('CENTER');row.count:SetJustifyH('CENTER')
    -- On the icon frame and above its picture: the status of a direct-message partner.
    row.dot=newDot(row.icon,12);paintDot(row.dot,'online');row.dot:Hide()
    row:RegisterForClicks('LeftButtonUp','RightButtonUp')
    row:SetScript('OnClick',function(self,button)
        if button=='RightButton'then
            local c=self.conversation
            local _,link
            if c.kind=='WHISPER'or c.kind=='BN_WHISPER'then _,link=Z.PlayerLink(c,nil,c.name)end
            if not(link and U.LinkMenu(link,c))then U.ConversationMenu(self,c)end
        else
            -- From the running search: the newest hit, with the search terms marked.
            local run=U.query~=''and U.sidebarSearch or nil
            local hit=run and run.hits[self.conversation.key]
            local match=not hit and not(run and run.done)and U.query~=''and Z.store:Search(self.conversation,U.query)
            U.Select(self.conversation.key,hit and hit.newest or match and match.id or nil,run and run.terms or nil)
        end
    end)
    row:SetScript('OnEnter',function(self)
        local c=self.conversation
        -- The full identity stays reachable whatever the list shows.
        local full=Z.Format.FullConversationName(c);local lines={}
        if c.kind=='WHISPER'and c.target and c.target~=c.name then lines[1]=c.target end
        if U.metrics.iconOnly then
            local last=c.messages[#c.messages]
            if last and not last.deleted then lines[#lines+1]=Z.Plain(last.text):gsub('[\r\n]+',' ')end
            if(c.unread or 0)>0 then lines[#lines+1]=string.format(Z.L('%d ungelesen','%d unread'),c.unread)end
            -- Several guilds: the one this conversation belongs to.
            if(c.kind=='GUILD'or c.kind=='OFFICER')and Z.adapter then
                local guilds=Z.adapter:GuildList();local scope=Z.adapter:CanonicalScope(c.scope)
                if#guilds>1 then for _,entry in ipairs(guilds)do if entry.scope==scope then table.insert(lines,1,entry.label)end end end
            end
            T.Tooltip(self,full,table.concat(lines,'\n'))
        elseif Z.Format.ConversationLabel(c)~=full or self.name.IsTruncated and self.name:IsTruncated()then T.Tooltip(self,full,lines[1])end
    end)
    row:SetScript('OnLeave',function()if GameTooltip then GameTooltip:Hide()end end)
    row:EnableMouseWheel(true);row:SetScript('OnMouseWheel',function(_,delta)U.listScroll=math.max(0,U.listScroll-delta*50);U.RefreshList()end)
    U.rows[index]=row;return row
end
-- Original icon for a whisper partner Zenial Community has confirmed, judged by the newest incoming message's GUID.
local function whisperIcon(c)
    if c.kind~='WHISPER'or not Z.CommunityBridge or not Z.CommunityBridge.active then return''end
    for i=#c.messages,1,-1 do
        local m=c.messages[i]
        if not m.outgoing and not m.context then
            local ok,icon=pcall(Z.CommunityBridge.Icon,m.senderGuid)
            return ok and type(icon)=='string'and icon or''
        end
    end
    return''
end
-- The guild picker: only where there is a choice (an archive besides the current guild, or archives without one).
local function guildLabel(entry)
    if not entry then return Z.L('Gildenarchiv','Guild archive')end
    return(entry.current and Z.L('Gilde: ','Guild: ')or Z.L('Archiv: ','Archive: '))..entry.label
end
function U.GuildMenu(anchor)
    local a=Z.adapter;if not a then return end
    local view=a:GuildView();local items={}
    for _,entry in ipairs(a:GuildList())do
        local mark=entry.scope==view and'• 'or''
        local suffix=entry.current and Z.L(' (Aktuelle Gilde)',' (current guild)')or Z.L(' (Archiv)',' (archive)')
        items[#items+1]={text=mark..entry.label..suffix,run=function()a:SetGuildView(entry.scope);U.Refresh()end}
    end
    if#items>0 then U.ShowMenu(anchor,items)end
end
local function guildPicker()
    local a=Z.adapter;if not a then return nil end
    local list=a:GuildList()
    if#list==0 or#list==1 and list[1].current then return nil end
    local view=a:GuildView()
    for _,entry in ipairs(list)do if entry.scope==view then return entry end end
    return false -- choice exists, nothing chosen (no guild)
end
-- A conversation the list shows at all. Group conversations of other characters stay reachable through the search.
local function inList(c)
    if c.kind=='CHANNEL'and U.query==''and not(Z.store.settings.publicChannels and Z.store.settings.enabledChannels[(c.channelName or''):lower()]==true)then return false end
    return not(U.query==''and Z.store.settings.hideOtherGroups and Z.Format.GroupOwner(c))
end
-- New messages as the row badge shows them: archived guild chats do not count.
local function hasUnread(c)
    if(tonumber(c.unread)or 0)<=0 then return false end
    local _,_,why=access(c);return why~='archive'
end
-- The button above the list: only conversations with unread messages (until the next click, not saved).
function U.SetUnreadOnly(on)
    U.unreadOnly=on==true;U.unreadKept=nil;U.listScroll=0;U.RefreshList()
end
local function refreshUnreadButton(list)
    local T=Z.ChatTheme;local f=U.unreadButton;local count,messages=0,0
    for _,c in ipairs(list)do if inList(c)and hasUnread(c)then count=count+1;messages=messages+c.unread end end
    -- With room the button says what it is; the narrow ones keep the symbol with the number.
    local worded=U.metrics and U.metrics.unreadWorded
    f.label:SetText(worded and(count>0 and string.format(Z.L('Ungelesen (%d)','Unread (%d)'),count)or Z.L('Ungelesen','Unread'))or count>0 and tostring(count)or'')
    f.symbol:ClearAllPoints();f.label:ClearAllPoints()
    if worded then
        f.symbol:SetPoint('LEFT',f,'LEFT',9,0);f.label:SetPoint('LEFT',f.symbol,'RIGHT',6,0);f.label:SetPoint('RIGHT',f,'RIGHT',-4,0)
    else
        if count>0 then f.symbol:SetPoint('RIGHT',f,'CENTER',-1,0)else f.symbol:SetPoint('CENTER')end
        f.label:SetPoint('LEFT',f,'CENTER',3,0)
    end
    -- The number counts conversations; the messages in them stand in the tooltip.
    if U.unreadOnly then f.tip=Z.L('Alle Gespräche zeigen','Show all conversations')
    elseif count==0 then f.tip=Z.L('Keine ungelesenen Gespräche','No unread conversations')
    else f.tip=string.format(Z.L('Nur ungelesene zeigen · Gespräche: %d · Nachrichten: %d','Show only unread · Conversations: %d · Messages: %d'),count,messages)end
    T.SetActive(f,U.unreadOnly==true)
end
-- Two direct-message partners with the same name on different realms: the realm is written behind the name.
-- Below the symbol of the narrow list: the first word, shortened (or left out) so that the mark telling two people apart stays visible.
local function setShortLabel(text,c,short,room)
    local label=Z.Format.ConversationLabel(c)
    local guild=Z.Format.GuildShort(c)
    if guild then text:SetText(guild);return end
    local entry=c.kind=='WHISPER'and short[c.key]
    if not entry then text:SetText(label:find('|',1,true)and label or label:match('^[^%s%-]+')or label);return end
    local first,mark=entry[1],entry[2]
    text:SetText(mark==''and first or first..' '..mark)
    if mark==''or first:find('|',1,true)then return end
    while text:GetUnboundedStringWidth()>room do
        local cut=first:match('^(.+)[%z\1-\127\194-\244][\128-\191]*$')
        if not cut then text:SetText(mark);return end
        first=cut;text:SetText(first..' '..mark)
    end
end
function U.RefreshList()
    local run=U.query~=''and U.sidebarSearch or nil
    local T=Z.ChatTheme;local list=Z.store:List(U.query or'',run and run.hits or nil,U.ListFilter);local width=U.metrics.sidebarWidth-16
    local compact=Z.store.settings.sidebarCompact and not U.metrics.iconOnly;local showPreview=U.metrics.showPreview and not compact
    local height=U.listViewport:GetHeight();local entries={};local y=0;local prior
    if run and not run.empty and(run.count>0 or not run.done)then entries[1]={summary=true,y=0,height=34};y=34 end
    -- The unread count always looks at all conversations, also while a search narrows the list.
    refreshUnreadButton(U.query==''and list or Z.store:List('',nil,U.ListFilter))
    local seen=Z.Format.SameNames();local short=U.metrics.iconOnly and Z.Format.ShortNames(seen)or nil;local shape=Z.Layout.Row(U.metrics,compact)
    if U.unreadOnly then entries[#entries+1]={all=true,y=y,height=28};y=y+28 end
    -- The guild group comes first in the list; the picker takes the place of its caption.
    local picked;if not U.unreadOnly then picked=guildPicker()end
    local listed=0
    if picked~=nil then entries[#entries+1]={pickerEntry=true,picker=picked or nil,y=y,height=30};y=y+30;prior='guild'end
    for _,c in ipairs(list)do
        local include=inList(c)
        -- A conversation opened from the unread list is read at once; it stays until another one is opened.
        if include and U.unreadOnly and c.key~=U.unreadKept then include=hasUnread(c)end
        if include then
        listed=listed+1
        local group=Z.Store.Group(c.kind)
        if group~=prior and not U.metrics.iconOnly then entries[#entries+1]={header=caption(group),y=y,height=22};y=y+22;prior=group end
        local rowHeight=shape.height+2
        entries[#entries+1]={conversation=c,y=y,height=rowHeight};y=y+rowHeight
        end
    end
    U.listScroll=math.min(U.listScroll,math.max(0,y-height));local rows,headers=0,0
    local summaryShown,pickerShown,allShown=false,false,false
    for _,entry in ipairs(entries)do
        local top=entry.y-U.listScroll
        if top+entry.height>=0 and top<height then
            if entry.pickerEntry then
                pickerShown=true
                if not U.guildPicker then
                    U.guildPicker=T.Dropdown(T.Button(U.listCanvas,'',function(self)U.GuildMenu(self)end))
                    U.guildPicker:HookScript('OnEnter',function(self)T.Tooltip(self,self.tipTitle or'',Z.L('Gespeicherte Gildenchats ansehen','View stored guild chats'))end)
                end
                local text=guildLabel(entry.picker);U.guildPicker.tipTitle=text
                U.guildPicker.label:SetText(U.metrics.iconOnly and''or text)
                T.Place(U.guildPicker,2,top+2,width-4,entry.height-6,U.listCanvas);U.guildPicker:Show()
            elseif entry.summary then
                summaryShown=true
                if not U.searchSummary then U.searchSummary=T.Button(U.listCanvas,'',function()U.OpenSearch(nil,U.query)end)end
                U.searchSummary.label:SetText(run.done and string.format(Z.L('%d Treffer anzeigen','Show %d results'),run.count)or string.format(Z.L('Suche … %d Treffer','Searching … %d results'),run.count))
                T.Place(U.searchSummary,0,top,width,entry.height-4,U.listCanvas);U.searchSummary:Show()
            elseif entry.all then
                allShown=true
                if not U.showAll then
                    U.showAll=T.Button(U.listCanvas,'',function()U.SetUnreadOnly(false)end,'ghost');U.showAll.tip=Z.L('Alle Gespräche zeigen','Show all conversations')
                    T.Glyph(U.showAll,'close',12)
                end
                U.showAll.label:SetText(U.metrics.iconOnly and''or Z.L('Alle Gespräche zeigen','Show all conversations'))
                U.showAll.symbol:SetShown(U.metrics.iconOnly);T.Place(U.showAll,0,top,width,entry.height-4,U.listCanvas);U.showAll:Show()
            elseif entry.header then
                headers=headers+1;local f=U.headers[headers]
                if not f then f=T.Text(U.listCanvas,'',11,true,'muted');T.LabelFont(f,11,false,'muted');U.headers[headers]=f end
                f:SetText(entry.header);T.Place(f,8,top+5,width-16,15,U.listCanvas);f:Show()
            else
                rows=rows+1;local row=conversationRow(rows);local c=entry.conversation;row.conversation=c
                T.Place(row,0,top,width,entry.height-2,U.listCanvas);row:Show()
                local active=c.key==Z.store.db.ui.selected;local iconOnly=U.metrics.iconOnly
                row.zenialBackgroundKind=active and'selected'or'sidebar';row.opacityMultiplier=active and.45 or 0
                local col=T.colors[row.zenialBackgroundKind];row:SetBackdropColor(col[1],col[2],col[3],(U.currentAlpha or.94)*row.opacityMultiplier)
                local r,g,b=T.Color('gold');row:SetBackdropBorderColor(r,g,b,0);row.edge:SetShown(active)
                T.SetIcon(row.icon,c);local iconSize=shape.icon
                T.Place(row.icon,iconOnly and(width-iconSize)/2 or 8,shape.iconY,iconSize,iconSize,row)
                local unread=tonumber(c.unread)or 0;local _,_,why=access(c)
                local fresh=unread>0 and why~='archive'
                local badgeWidth=unread>99 and 28 or unread>9 and 22 or 17
                row.count:SetText(unread>99 and'99+'or tostring(unread))
                local x=iconSize+17
                T.LabelFont(row.name,iconOnly and 10 or compact and 12 or 13,fresh,c.muted and'muted'or(fresh or active)and'text'or'soft')
                if iconOnly then
                    -- The counter stands beside the short name, never on the symbol.
                    local room=width-4-(fresh and badgeWidth+1 or 0)
                    setShortLabel(row.name,c,short,room);row.name:SetJustifyH(fresh and'LEFT'or'CENTER')
                    T.Place(row.name,2,shape.label,room,14,row)
                    T.Place(row.badge,width-badgeWidth-1,shape.label-1,badgeWidth,14,row)
                else
                    row.name:SetText((c.pinned and'• 'or'')..whisperIcon(c)..Z.Format.DistinctLabel(c,seen)..(c.muted and'  ·'or''))
                    T.Place(row.name,x,shape.name,width-x-(showPreview and 48 or fresh and badgeWidth+14 or 8),17,row)
                    T.Place(row.badge,width-badgeWidth-7,showPreview and shape.preview or(shape.height-16)/2,badgeWidth,16,row)
                end
                local last=c.messages[#c.messages];local preview=last and(last.deleted and Z.L('Nachricht gelöscht','Message deleted')or Z.Plain(last.text))or''
                if c.draft and c.draft~=''then preview=Z.L('Entwurf: ','Draft: ')..Z.Plain(c.draft)end
                row.preview:SetText(preview:gsub('[\r\n]+',' '));T.Place(row.preview,x,shape.preview or 26,width-x-(fresh and badgeWidth+14 or 8),16,row)
                row.time:SetText(c.last and c.last>0 and textTime(c.last)or'');T.Place(row.time,width-47,shape.name and shape.name+2 or 8,40,13,row)
                row.preview:SetShown(showPreview);row.time:SetShown(showPreview)
                -- Archived guild chats keep their count, but it must not look like new messages.
                row.badge:SetShown(fresh)
                local state,person=presenceOf(c)
                row.dot:SetShown(person and state~=nil)
                if person and state then paintDot(row.dot,state);row.dot:ClearAllPoints();row.dot:SetPoint('BOTTOMRIGHT',row.icon,'BOTTOMRIGHT',3,-3)end
                row.presenceKey=person and Z.adapter.presence:Key(c)or nil;row.dotState=person and state or nil
            end
        end
    end
    for i=rows+1,#U.rows do U.rows[i]:Hide()end;for i=headers+1,#U.headers do U.headers[i]:Hide()end
    if U.searchSummary and not summaryShown then U.searchSummary:Hide()end
    if U.guildPicker and not pickerShown then U.guildPicker:Hide()end
    if U.showAll and not allShown then U.showAll:Hide()end
    if U.unreadOnly then U.listEmpty:SetText(Z.L('Keine ungelesenen Nachrichten.','No unread messages.'))
    else U.listEmpty:SetText(Z.L('Noch keine Gespräche.\n\nStarte über ••• eine Nachricht.','No conversations yet.\n\nStart a message with •••.'))end
    U.listEmpty:SetShown((U.unreadOnly and listed==0 or#list==0)and not U.metrics.iconOnly and not pickerShown)
end
local statusWords={online={'Online','Online'},offline={'Offline','Offline'}}
-- Behind the name in the header: what helps to know where the next message goes. Nothing where the name says it all.
local function detailText(c)
    local state,person=presenceOf(c)
    if person then local w=statusWords[state];return w and Z.L(w[1],w[2])or c.kind=='BN_WHISPER'and'Battle.net'or''end
    local _,_,why=access(c);local parts={}
    if(c.kind=='GUILD'or c.kind=='OFFICER')and Z.adapter then
        local scope=Z.adapter:CanonicalScope(c.scope)
        for _,entry in ipairs(Z.adapter:GuildList())do if entry.scope==scope and entry.label~=c.name then parts[1]=entry.label end end
    end
    if why=='archive'then parts[#parts+1]=Z.L('Archiv','Archive')end
    if why=='permission'then parts[#parts+1]=Z.L('Nur lesen','Read only')end
    return table.concat(parts,' · ')
end
local function placeHeading(c)
    local T=Z.ChatTheme;local r=U.rects;if not r then return end
    local x,_,width=unpack(r.heading);local _,person=presenceOf(c)
    if person then T.Place(U.presenceDot,x,11,14,14,U.titleBar);x=x+20;width=width-20 end
    local detail=math.ceil(U.channelDetail:GetUnboundedStringWidth())+4
    local name=math.min(math.ceil(U.channelName:GetUnboundedStringWidth())+4,width)
    if detail<=4 then name=width end
    -- A long name is cut before the state behind it disappears.
    if detail>4 then name=math.min(name,math.max(80,width-math.min(detail,110)-8))end
    T.Place(U.channelName,x,8,name,20,U.titleBar)
    T.Place(U.channelDetail,x+name+8,11,math.max(1,width-name-8),16,U.titleBar)
end
-- Only the dots and the header line; called on status changes and once a second (observations expire).
function U.RefreshPresence(keys)
    if not U.frame then return end
    local c=selected();local state,person=presenceOf(c)
    if person then
        local key=Z.adapter.presence:Key(c)
        if type(keys)~='table'or keys[key]then paintDot(U.presenceDot,state);U.channelDetail:SetText(detailText(c));placeHeading(c)end
    end
    -- Without keys (the one-second tick) every visible dot is looked up again: observations expire silently.
    for _,row in ipairs(U.rows)do
        if row:IsShown()and row.presenceKey and(type(keys)~='table'or keys[row.presenceKey])then
            local s=Z.adapter.presence:Lookup(row.presenceKey)
            if s~=row.dotState then
                row.dotState=s;row.dot:SetShown(s~=nil)
                if s then paintDot(row.dot,s);row.dot:ClearAllPoints();row.dot:SetPoint('BOTTOMRIGHT',row.icon,'BOTTOMRIGHT',3,-3)end
            end
        end
    end
end
function U.Refresh()
    if not U.frame then return end
    U.dirty=false;U.RefreshList();local c=selected()
    -- The header always names the conversation in full; an own display name comes first.
    local full=c and Z.Format.FullConversationName(c)
    -- Of two people with the same name the header and the empty input also name the realm: visible before sending.
    local more=Z.Format.Distinction(c);if more~=''then more=' · '..more end
    U.channelName:SetText(c and(c.alias and c.alias~=''and c.alias..' ('..full..')'or full)..more or Z.L('Deine Gespräche','Your conversations'))
    U.channelDetail:SetText(c and detailText(c)or '')
    -- The settings have a title of their own.
    local inChat=not U.settingsPanel:IsShown();local state,person=presenceOf(c)
    U.channelName:SetShown(inChat);U.channelDetail:SetShown(inChat);U.more:SetShown(inChat)
    U.presenceDot:SetShown(person and inChat);if person then paintDot(U.presenceDot,state)end
    placeHeading(c)
    -- An archived guild chat or a chat without the right to write shows a quiet note instead; the adapter refuses as well.
    local canWrite=c~=nil and writable(c)
    if canWrite then U.input:Enable()else U.input:Disable()end;U.send:SetEnabled(canWrite)
    if not canWrite then U.input:ClearFocus()end
    local _,_,why=access(c)
    local note=c~=nil and not canWrite and Z.adapter and Z.adapter:ReadOnlyText(why)or nil
    U.readOnlyNote:SetText(note or'');U.readOnlyNote:SetShown(note~=nil)
    U.inputBackground:SetShown(not note);U.send:SetShown(not note)
    -- The empty input names the recipient.
    local direct=c and(c.kind=='WHISPER'or c.kind=='BN_WHISPER')
    U.placeholder:SetText(c and string.format(direct and Z.L('Nachricht an %s …','Message %s …')or Z.L('Nachricht in %s …','Message in %s …'),Z.Format.ConversationLabel(c)..more)or Z.L('Wähle ein Gespräch.','Choose a conversation.'))
    U.placeholder:SetShown(not note and U.input:GetText()=='')
    U.UpdateCount()
    if U.LayoutQuick then U.LayoutQuick()end
    Z.Transcript.Render(U)
    U.RefreshRecovery()
    Z.ChatTheme.ButtonIcon(U.lock,Z.store.settings.locked and'Interface\\PetBattles\\PetBattle-LockIcon'or'Interface\\Icons\\INV_Misc_Key_01',nil,18)
    U.lock.tip=Z.store.settings.locked and Z.L('Fenster gesperrt · Zum Entsperren klicken','Window locked · Click to unlock')or Z.L('Fenster entsperrt · Zum Sperren klicken','Window unlocked · Click to lock')
    U.UpdateAlpha()
    if U.RefreshSearchPanel then U.RefreshSearchPanel()end
end
-- Optional: the window fades out while nothing happens and returns on hover, typing or a new message.
local FADE_SPEED=2.5
function U.UpdateFade(elapsed)
    local s=Z.store.settings;local f=U.frame
    local target=1
    if s.fadeEnabled then
        local active=f:IsMouseOver()or U.input:HasFocus()or U.search:HasFocus()or U.settingsPanel:IsShown()
            or(U.copy and U.copy:IsShown())or(U.confirm and U.confirm:IsShown())or(U.searchPanel and U.searchPanel:IsShown())
        local now=Z.Clock()
        if active or not U.lastActivity then U.lastActivity=now end
        if now-U.lastActivity>=s.fadeAfter then target=s.fadeAlpha end
    end
    local current=U.fadeValue or 1
    if current==target then return end
    local step=elapsed*FADE_SPEED
    if current<target then current=math.min(target,current+step)else current=math.max(target,current-step)end
    U.fadeValue=current;f:SetAlpha(current)
end
function U.RefreshRecovery()
    Z.adapter:ShowUnconfirmed()
    local c=selected();local all=c and Z.adapter:Recoveries(c.key)or{};local recoveries={}
    for _,r in ipairs(all)do
        -- A known reason is said once in plain words; a text already back in the input needs no button.
        if r.code and not r.announced and not U.settingsPanel:IsShown()then r.announced=true;U.Notice(r.error)end
        -- Restored counts only once the text really stands in the input (not while browsing the sent history).
        local landed=r.restored and U.loadedKey==c.key and U.input:GetText()==r.text
        if landed then if r.announced then Z.adapter:DismissRecovery(r.id)end else recoveries[#recoveries+1]=r end
    end
    U.recoveryAttempt=recoveries[1]
    local label=Z.L('Fehlgeschlagenen Text wiederherstellen','Restore failed message')
    if U.recoveryAttempt and U.recoveryAttempt.code then label=Z.L('Nicht gesendet · Text wiederherstellen','Not sent · Restore text')end
    U.recovery.label:SetText(label)
    U.recovery:SetShown(#recoveries>0 and not U.settingsPanel:IsShown())
end
-- The input grows with its text, at most over half of the transcript. U.composerExtra is the height beyond the one
-- line it always has. Growing happens with the next frame; shrinking waits a moment, so that a text the game sends
-- back at once (recipient offline) does not make the window jump.
local INPUT_PAD,SHRINK_DELAY=14,.4
local function wantedExtra()
    local text=U.input:GetText()or''
    if text==''or not U.inputBackground:IsShown()then return 0 end
    local m=U.inputMeasure;local face,size,flags=U.input:GetFont()
    if face and size then m:SetFont(face,size,flags or'')end
    m:SetWidth(math.max(40,U.input:GetWidth()-(U.inputInset or 10)-10));m:SetText(text)
    local want=math.ceil(m:GetStringHeight()or 0)+INPUT_PAD-Z.Layout.INPUT
    -- The byte counter stands above the send button.
    if U.inputCount:IsShown()then want=math.max(want,Z.Layout.COUNT)end
    return math.max(0,math.min(Z.Layout.InputRoom(U.metrics),want))
end
function U.FitInput()
    if not U.inputMeasure or not U.metrics then return end
    local want,have=wantedExtra(),U.composerExtra or 0
    if want>have then U.composerExtra=want;U.shrinkAt=nil;U.composerPending=true
    elseif want<have then U.shrinkAt=U.shrinkAt or Z.Clock()+SHRINK_DELAY
    else U.shrinkAt=nil end
end
local function fitTick()
    if U.shrinkAt and Z.Clock()>=U.shrinkAt then U.shrinkAt=nil;U.composerExtra=wantedExtra();U.composerPending=true end
    if U.composerPending then U.composerPending=false;U.Layout();return true end
end
function U.Layout()
    if not U.frame or U.layoutRunning then return end;U.layoutRunning=true
    local T=Z.ChatTheme;local s=Z.store.settings
    local w,h,scale=Z.Layout.Clamp(U.frame:GetWidth(),U.frame:GetHeight(),s.scale,UIParent:GetWidth(),UIParent:GetHeight())
    U.frame:SetScale(scale);U.frame:SetSize(w,h);U.frame:SetResizeBounds(540,360,math.max(540,UIParent:GetWidth()/scale-16),math.max(360,UIParent:GetHeight()/scale-16))
    U.metrics=Z.Layout.Resolve(w,h,s,U.metrics and U.metrics.mode)
    U.metrics.width,U.metrics.height=w,h
    local iconOnly=U.metrics.iconOnly;local inChat=not U.settingsPanel:IsShown()
    local tools={}
    if inChat then tools[1]=U.more end
    U.bookmarks:SetShown(Z.Bookmarks~=nil and U.OpenBookmarks~=nil)
    if U.bookmarks:IsShown()then tools[#tools+1]=U.bookmarks end
    tools[#tools+1]=U.gear
    -- The narrow window leaves the lock to the settings.
    U.lock:SetShown(not iconOnly);if not iconOnly then tools[#tools+1]=U.lock end
    tools[#tools+1]=U.close
    local extra=math.min(U.composerExtra or 0,Z.Layout.InputRoom(U.metrics))
    local r=Z.Layout.Window(U.metrics,extra,U.notice:IsShown(),#tools);U.rects=r;U.contentWidth=r.content
    local function at(frame,rect,parent)T.Place(frame,rect[1],rect[2],rect[3],rect[4],parent)end
    at(U.titleBar,r.header,U.frame);at(U.brand,r.brand,U.titleBar);at(U.title,r.title,U.titleBar);U.title:SetShown(not iconOnly)
    for i,button in ipairs(tools)do at(button,r.tools(i),U.titleBar)end
    at(U.listPanel,r.list,U.frame);at(U.chatPanel,r.chat,U.frame)
    at(U.searchBackground,r.search,U.listPanel);U.search:SetWidth(r.search[3]-4);U.search:SetHeight(r.search[4]-4)
    -- A query typed in the icon-mode dialog must be visible once the field returns.
    if not iconOnly and U.search:GetText()~=U.query then U.search:SetText(U.query or'')end
    U.searchHint:SetShown(not U.search:HasFocus()and U.search:GetText()==''and not iconOnly)
    U.searchBackground:SetShown(not iconOnly);U.searchIcon:SetShown(iconOnly);U.search:SetShown(not iconOnly)
    at(U.searchIcon,r.search,U.listPanel);at(U.unreadButton,r.unread,U.listPanel)
    at(U.listViewport,r.rows,U.listPanel);U.listCanvas:SetSize(r.rows[3],r.rows[4])
    T.Place(U.listEmpty,10,14,math.max(20,r.rows[3]-20),80,U.listCanvas)
    -- Everything above the composer gives way to a grown input.
    at(U.viewport,r.viewport,U.chatPanel);U.canvas:SetSize(r.viewport[3],r.viewport[4])
    T.Place(U.empty,24,math.max(12,r.viewport[4]/2-20),r.viewport[3]-48,60,U.canvas)
    at(U.scrollbar,r.scrollbar,U.chatPanel);at(U.composer,r.composer,U.chatPanel)
    at(U.inputBackground,r.input,U.composer);at(U.send,r.send,U.composer);at(U.readOnlyNote,r.readOnly,U.composer);at(U.inputCount,r.count,U.composer)
    U.input:SetWidth(r.input[3]-4);U.input:SetHeight(r.input[4]-4)
    T.Place(U.placeholder,12,8,math.max(40,r.input[3]-22),18,U.inputBackground)
    at(U.notice,r.notice,U.chatPanel)
    local function overlay(frame,limit)local width=math.min(limit,r.overlay[3]);T.Place(frame,r.overlay[1]+(r.overlay[3]-width)/2,r.overlay[2],width,r.overlay[4],U.chatPanel)end
    overlay(U.newest,270);overlay(U.recovery,300)
    T.Place(U.grip,w-25,h-25,20,20,U.frame);U.grip:SetShown(not s.locked)
    T.Place(U.settingsPanel,7,43,w-14,h-50,U.frame)
    T.Place(U.back,w-14-172,8,160,28,U.settingsPanel)
    U.frame:SetMovable(not s.locked);U.frame:SetResizable(not s.locked)
    if U.LayoutOptions then U.LayoutOptions()end
    if U.LayoutQuick then U.LayoutQuick()end
    if U.LayoutSearch then U.LayoutSearch()end
    if Z.Complete then Z.Complete.Layout()end
    U.indexDirty=true;U.indexFull=true;U.layoutRunning=false;U.Refresh();U.FitInput()
end
function U.Build()
    if U.frame then return end
    local T=Z.ChatTheme;local d=Z.store.db.ui
    local f=CreateFrame('Frame',nil,UIParent,'BackdropTemplate');T.Window(f);U.frame=f;f:SetFrameStrata('HIGH');f:SetToplevel(true);f:SetClampedToScreen(true);f:EnableMouse(true);f:SetMovable(true);f:SetResizable(true)
    f:SetSize(d.width,d.height);f:SetPoint('CENTER',UIParent,'CENTER',d.x,d.y);f:Hide()
    U.titleBar=T.Frame(f,'shell','line');U.titleBar:EnableMouse(true);U.titleBar:RegisterForDrag('LeftButton')
    U.brand=T.Icon(U.titleBar,{kind='COMMUNITY'})
    U.title=T.Text(U.titleBar,'Zenial Chat',15,true,'goldBright');U.title:SetWordWrap(false);T.PlainIcon(U.brand,true)
    U.titleBar:SetScript('OnDragStart',function()if not Z.store.settings.locked then f:StartMoving()end end)
    U.titleBar:SetScript('OnDragStop',function()f:StopMovingOrSizing();U.SaveGeometry()end)
    -- Left of the gear. Hidden while the overview (SearchUI) or the bookmark module is missing.
    U.bookmarks=T.Button(U.titleBar,'',function()if U.OpenBookmarks then U.OpenBookmarks()end end,'ghost');U.bookmarks.tip=Z.L('Lesezeichen','Bookmarks')
    T.Glyph(U.bookmarks,'star',18)
    U.gear=T.Button(U.titleBar,'',function()U.OpenSettings('appearance')end,'ghost');U.gear.tip=Z.L('Einstellungen','Settings')
    T.Glyph(U.gear,'settings',18)
    U.lock=T.Button(U.titleBar,'',function()U.SetSetting('locked',not Z.store.settings.locked)end,'ghost');U.lock.tip=Z.L('Position und Größe sperren','Lock position and size')
    U.close=Z.CloseButton(U.titleBar,function()f:Hide()end,Z.L('Schließen','Close'))
    U.listPanel=T.Frame(f,'sidebar','line')
    U.search,U.searchBackground=T.Input(U.listPanel);U.query=''
    U.searchHint=T.Text(U.searchBackground,Z.L('Gespräche suchen','Search conversations'),12,false,'muted');T.LabelFont(U.searchHint,12,false,'muted');T.LabelFont(U.search,13,false,'text');U.searchHint:SetWordWrap(false);U.searchHint:SetPoint('LEFT',10,0);U.searchHint:SetPoint('RIGHT',-6,0)
    U.search:SetScript('OnTextChanged',function(self)U.query=self:GetText();U.QueryChanged();U.searchHint:SetShown(U.query==''and not self:HasFocus())end)
    U.search:SetScript('OnEnterPressed',function(self)
        Z.store:AddSearchHistory(self:GetText());self:ClearFocus()
        if U.sidebarSearch and not U.sidebarSearch.empty then U.OpenSearch(nil,U.query)end
    end)
    U.search:SetScript('OnEditFocusGained',function()U.searchHint:Hide()end)
    U.search:SetScript('OnEditFocusLost',function()U.searchHint:SetShown(U.search:GetText()=='')end)
    U.search:SetScript('OnEscapePressed',function(self)self:ClearFocus()end)
    U.searchIcon=T.Button(U.listPanel,'',function()
        U.ShowCopy(U.query,Z.L('Gespräche und Nachrichten suchen','Search conversations and messages'));U.copy.edit:SetScript('OnTextChanged',function(self)U.query=self:GetText();U.QueryChanged()end)
        U.copy.edit:SetScript('OnEnterPressed',function(self)self:ClearFocus();U.copy:Hide()end)
    end);U.searchIcon.tip=Z.L('Gespräche und Nachrichten suchen','Search conversations and messages')
    T.Glyph(U.searchIcon,'search',20)
    U.unreadButton=T.Button(U.listPanel,'',function()U.SetUnreadOnly(not U.unreadOnly)end);T.Glyph(U.unreadButton,'filter',14)
    U.unreadButton.label:ClearAllPoints();T.LabelFont(U.unreadButton.label,12,true,'text');U.unreadButton.label:SetPoint('LEFT',U.unreadButton,'CENTER',3,0);U.unreadButton.label:SetJustifyH('LEFT')
    U.listViewport=CreateFrame('ScrollFrame',nil,U.listPanel);U.listViewport:SetClipsChildren(true)
    U.listCanvas=CreateFrame('Frame',nil,U.listViewport);U.listViewport:SetScrollChild(U.listCanvas)
    U.listViewport:EnableMouseWheel(true);U.listViewport:SetScript('OnMouseWheel',function(_,delta)U.listScroll=math.max(0,U.listScroll-delta*50);U.RefreshList()end)
    U.listEmpty=T.Text(U.listCanvas,Z.L('Noch keine Gespräche.\n\nStarte über ••• eine Nachricht.','No conversations yet.\n\nStart a message with •••.'),12,false,'muted');U.listEmpty:SetWordWrap(true)
    U.chatPanel=T.Frame(f,'shell','line')
    -- One header line for the window and the conversation.
    U.channelName=T.Text(U.titleBar,'',16,true);T.LabelFont(U.channelName,15,true,'text');U.channelName:SetWordWrap(false)
    U.channelDetail=T.Text(U.titleBar,'',12,false,'muted');T.LabelFont(U.channelDetail,11,false,'muted');U.channelDetail:SetWordWrap(false)
    U.presenceDot=newDot(U.titleBar,10);U.presenceDot:Hide()
    U.more=T.Button(U.titleBar,'•••',function(self)
        local c=selected();if c then U.ConversationMenu(self,c)
        else U.StartConversation()end
    end,'ghost');U.more.label:ClearAllPoints();U.more.label:SetPoint('CENTER');U.more.label:SetSize(28,18);U.more.label:SetJustifyH('CENTER');U.more.tip=Z.L('Gesprächsmenü · Neue Nachricht','Conversation menu · New message')
    Z.Transcript.Build(U)
    U.composer=CreateFrame('Frame',nil,U.chatPanel)
    U.input,U.inputBackground=T.Input(U.composer);U.input:SetMultiLine(true);U.input:SetHyperlinksEnabled(true)
    T.LabelFont(U.input,14,false,'text')
    U.placeholder=T.Text(U.inputBackground,'',13,false,'muted');T.LabelFont(U.placeholder,13,false,'muted');U.placeholder:SetWordWrap(false)
    U.input:SetScript('OnTextChanged',function(self)
        -- Any change to a recalled message makes it the draft, also an inserted link or quote.
        if U.historyPos and self:GetText()~=U.historyValue then U.historyPos=nil;U.historyDraft=nil end
        if not U.loadingDraft and not U.historyPos and selected()then Z.store:SetDraft(selected().key,self:GetText())end
        U.placeholder:SetShown(self:GetText()=='')
        U.UpdateCount();U.FitInput()
        if Z.Complete then Z.Complete.Update()end
    end)
    U.inputMeasure=T.Text(U.composer,'',14,false,'muted');U.inputMeasure:SetWordWrap(true);U.inputMeasure:SetPoint('TOPLEFT',U.composer,'TOPLEFT',0,0);U.inputMeasure:SetAlpha(0)
    U.inputCount=T.Text(U.composer,'',10,false,'muted');T.LabelFont(U.inputCount,10,false,'muted');U.inputCount:SetJustifyH('RIGHT');U.inputCount:Hide()
    U.input:SetScript('OnEditFocusGained',U.UpdateCount);U.input:HookScript('OnEditFocusLost',U.UpdateCount)
    U.input:HookScript('OnEditFocusLost',function()if Z.Complete then Z.Complete.Close()end end)
    U.InstallHooks()
    -- While the @-name list is open, Tab/Enter take a name, Escape closes only the list and the arrows move in it.
    local function complete(key)return Z.Complete~=nil and Z.Complete.Key(key)end
    U.input:SetScript('OnEnterPressed',function(self)
        if IsShiftKeyDown and IsShiftKeyDown()then self:Insert('\n')elseif not complete('ENTER')then U.Submit()end
    end)
    U.input:SetScript('OnTabPressed',function()complete('TAB')end)
    U.input:SetScript('OnEscapePressed',function(self)if complete('ESCAPE')then return end;if self:HasFocus()then self:ClearFocus()else f:Hide()end end)
    U.input:SetScript('OnArrowPressed',function(_,key)if not complete(key)then U.HistoryArrow(key)end end)
    U.send=T.Button(U.composer,'',U.Submit,'primary');T.Glyph(U.send,'chevronRight',16);U.send.tip=Z.L('Nachricht senden · Enter','Send message · Enter')
    U.readOnlyNote=T.Text(U.composer,'',12,false,'muted');T.LabelFont(U.readOnlyNote,12,false,'muted');U.readOnlyNote:SetJustifyV('MIDDLE');U.readOnlyNote:SetJustifyH('CENTER');U.readOnlyNote:Hide()
    U.notice=T.Text(U.chatPanel,'',11,false,'goldBright');T.LabelFont(U.notice,11,false,'goldBright');U.notice:SetWordWrap(true);U.notice:Hide()
    U.recovery=T.Button(U.chatPanel,Z.L('Fehlgeschlagenen Text wiederherstellen','Restore failed message'),function()U.RestoreRecovery(U.recoveryAttempt)end)
    -- Above the message rows of the viewport, like the newest-messages button at the same height.
    U.recovery:SetFrameLevel(U.chatPanel:GetFrameLevel()+20);U.recovery:Hide()
    -- The settings replace the list and the conversation: a title strip with the way back, the view below it (Options.lua).
    U.settingsPanel=T.Frame(f,'shell','line');U.settingsPanel:Hide()
    U.optionsTitle=T.Text(U.settingsPanel,Z.L('Einstellungen','Settings'),20,true)
    U.settingsBody=CreateFrame('Frame',nil,U.settingsPanel)
    U.back=T.Button(U.settingsPanel,Z.L('Zurück zum Chat','Back to chat'),function()U.CloseSettings();U.Layout()end);U.back:Hide()
    U.grip=CreateFrame('Button',nil,f);U.grip.texture=U.grip:CreateTexture(nil,'ARTWORK');U.grip.texture:SetAllPoints();U.grip.texture:SetTexture('Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up')
    U.grip:SetScript('OnMouseDown',function()if not Z.store.settings.locked then f:StartSizing('BOTTOMRIGHT')end end)
    U.grip:SetScript('OnMouseUp',function()f:StopMovingOrSizing();U.Layout();U.SaveGeometry()end)
    f:SetScript('OnSizeChanged',function()if not U.layoutRunning then U.resizePending=true end end)
    -- A window that was hidden for a while opens fully visible; the idle timer starts at opening.
    f:SetScript('OnShow',function(self)U.lastActivity=Z.Clock();U.fadeValue=1;self:SetAlpha(1)end)
    f:SetScript('OnHide',function()if U.CloseQuick then U.CloseQuick()end;U.input:ClearFocus();U.search:ClearFocus();U.SaveGeometry();if U.menu then U.menu:Hide()end end)
    f:SetScript('OnUpdate',function(_,elapsed)
        U.tick=(U.tick or 0)+elapsed
        U.recoveryTick=(U.recoveryTick or 0)+elapsed
        if U.recoveryTick>=1 then U.recoveryTick=0;U.RefreshRecovery();U.RefreshPresence()end
        if U.tick>=1/30 then
            local step=U.tick;U.tick=0
            if U.resizePending then U.resizePending=false;U.Layout();U.SaveGeometry()
            elseif not fitTick()and U.dirty then U.Refresh()end
            U.SearchTick()
            U.UpdateFade(step)
            U.UpdateAlpha()
        end
    end)
    local name='ZenialChatFrame';_G[name]=f
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames+1]=name end
    local saved=selected()
    if saved then U.loadingDraft=true;U.input:SetText(saved.draft or'');U.loadingDraft=false;U.loadedKey=saved.key end
    U.Layout()
end
function U.ApplyMinimapVisibility()
    if U.minimapButton then U.minimapButton:SetShown(Z.store.settings.minimapHidden~=true)end
end
-- Probed: a client without a working menu API falls back to the settings.
local function openMinimapMenu(owner)
    if type(MenuUtil)~='table'or type(MenuUtil.CreateContextMenu)~='function'then return false end
    return(pcall(MenuUtil.CreateContextMenu,owner,function(_,root)
        root:CreateTitle('Zenial Chat')
        root:CreateButton(Z.L('Einstellungen','Settings'),function()U.OpenSettings('appearance')end)
        root:CreateButton(Z.L('Icon ausblenden','Hide icon'),function()
            Z.store.settings.minimapHidden=true;U.ApplyMinimapVisibility()
            if U.settingsPanel and U.settingsPanel:IsShown()then U.RefreshSettings()end
        end)
    end))
end
function U.CreateMinimapButton()
    if U.minimapButton or not Minimap then return end
    local settings=Z.store.settings
    U.minimapButton=Z.Launcher.CreateMinimapButton({
        name='ZenialChatMinimapButton',icon=Z.ChatTheme.icons.COMMUNITY,defaultAngle=200,
        getAngle=function()return settings.minimapAngle end,
        setAngle=function(angle)settings.minimapAngle=angle end,
        onClick=function(self,mouseButton)
            if mouseButton~='RightButton'then U.Toggle()
            elseif not openMinimapMenu(self)then U.OpenSettings('appearance')end
        end,
        tooltip=function(tip)
            tip:AddLine('Zenial Chat')
            tip:AddLine(Z.L('Linksklick: Chat öffnen / schließen','Left-click: Open / close chat'),1,1,1)
            tip:AddLine(Z.L('Rechtsklick: Optionen','Right-click: Options'),1,1,1)
            tip:AddLine(Z.L('Befehl: /zchat','Command: /zchat'),1,1,1)
        end,
    })
    U.ApplyMinimapVisibility()
end
function U.StartConversation()
    U.ShowCopy('',Z.L('Neue Nachricht · Spielername oder BattleTag','New message · Player name or BattleTag'));U.copy.edit:SetMultiLine(false)
    U.copy.edit:SetScript('OnEnterPressed',function(self)
        local target=self:GetText():match('^%s*(.-)%s*$');if target==''then return end
        local kind=target:find('#',1,true)and'BN_WHISPER'or'WHISPER'
        local native=kind=='WHISPER'and Z.adapter:FullName(target,Z.adapter.me.realm)or target
        local c=Z.store:Ensure({kind=kind,target=native,name=target,scope=kind=='WHISPER'and Z.adapter.me.realm or nil})
        self:ClearFocus();U.copy:Hide();U.Select(c.key);U.input:SetFocus()
    end)
    U.Notice(Z.L('Vollständigen Spielernamen eingeben und Enter drücken.','Enter the full player name, then press Enter.'))
end
