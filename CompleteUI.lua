-- @-completion in the chat window's own input (C1–C4). "@" at the start of a word and at least one letter list up
-- to six matching names above the input; Tab or Enter takes the highlighted one. Only U.input is involved, never
-- Blizzard's chat line or its key handlers.
local _,Z=...
local U=Z.UI
if not U then return end
local C={MAX=6,REFRESH=5,ROW=24,WIDTH=240};Z.Complete=C
local function fold(v)return Z.Store.Fold(v)end
local function count(a,v,limit)if a:Safe(v)and type(v)=='number'and v>0 then return math.min(math.floor(v),limit)end;return 0 end
local function noSpaces(v)return(v:gsub('%s',''))end
-- A name as the player types it: the own realm left out, another realm as Name-Realm; regional names stay whole.
local function display(a,name,realm)
    name=a:Text(name);if not name or name==''or name:find('|',1,true)then return nil end
    if a.regionalNames then return name end
    realm=a:Text(realm)
    if not realm or realm==''then
        local short,rest=name:match('^([^%-]+)%-(.+)$');if short then name,realm=short,rest end
    end
    if realm and realm~=''and fold(noSpaces(realm))~=fold(noSpaces(a.me.realm or''))then return name..'-'..noSpaces(realm)end
    return name
end
-- Sources, in the order of the list: group, friends (also Battle.net friends playing a character here), guild
-- members online, conversation partners.
local function group(a,add)
    local p=a.api;local raid=a:Call(p.IsInRaid)==true;local n=count(a,a:Call(p.GetNumGroupMembers),40)
    local prefix=raid and'raid'or'party';local last=raid and n or math.min(4,n-1)
    for i=1,last do
        local unit=prefix..i
        if a.regionalNames then add(display(a,a:Call(p.GetUnitName,unit,true)))
        else local short,realm=a:Call(p.UnitFullName,unit);add(display(a,short,realm))end
    end
end
local function friends(a,add)
    local p=a.api;local list=type(p.C_FriendList)=='table'and p.C_FriendList or nil
    if list then
        for i=1,count(a,a:Call(list.GetNumFriends),200)do
            local info=a:Table(a:Call(list.GetFriendInfoByIndex,i))
            if info and a:Safe(info.connected)and info.connected==true then add(display(a,info.name))end
        end
    end
    local bn=type(p.C_BattleNet)=='table'and p.C_BattleNet or nil
    if not bn then return end
    local wow=a:Text(p.BNET_CLIENT_WOW)or'WoW'
    local project=a:Safe(p.WOW_PROJECT_ID)and type(p.WOW_PROJECT_ID)=='number'and p.WOW_PROJECT_ID or nil
    for i=1,count(a,a:Call(p.BNGetNumFriends),500)do
        local info=a:Table(a:Call(bn.GetFriendAccountInfo,i));local game=info and a:Table(info.gameAccountInfo)
        if game and a:Safe(game.isOnline)and game.isOnline==true and a:Text(game.clientProgram)==wow then
            -- Fields of a game account can raise an error since Forever 1.60.1 Live-Update 2 (see Presence.lua).
            local okProject,id=pcall(function()return game.wowProjectID end)
            local other=project and okProject and a:Safe(id)and type(id)=='number'and id~=project
            if not other then
                local okRealm,realm=pcall(function()return game.realmName end)
                add(display(a,game.characterName,okRealm and realm or nil))
            end
        end
    end
end
local function guild(a,add)
    local p=a.api
    if not a.guildScope or type(p.GetGuildRosterInfo)~='function'then return end
    for i=1,count(a,a:Call(p.GetNumGuildMembers),1000)do
        -- The ninth return is the online flag.
        local ok,name,_,_,_,_,_,_,_,online=pcall(p.GetGuildRosterInfo,i)
        if ok and a:Safe(online)and online==true then add(display(a,name))end
    end
end
local function partners(a,add)
    local list={}
    for _,c in pairs(Z.store.conversations)do if c.kind=='WHISPER'then list[#list+1]=c end end
    table.sort(list,function(x,y)
        if(x.last or 0)~=(y.last or 0)then return(x.last or 0)>(y.last or 0)end
        return tostring(x.key)<tostring(y.key)
    end)
    for _,c in ipairs(list)do add(display(a,c.target))end
end
-- All names once; read again at most every REFRESH seconds, and only when a new "@" begins.
function C.Build()
    local a=Z.adapter;local list,seen={},{};local own=a:NameKey(a.me.name)
    local function add(name)
        local key=name and a:NameKey(name)
        if not key or key==own or seen[key]then return end
        seen[key]=true;list[#list+1]={name=name,folded=fold(name)}
    end
    for _,reader in ipairs({group,friends,guild,partners})do pcall(reader,a,add)end
    C.names=list;C.builtAt=Z.Clock()
end
-- Names that begin with the part come first, then names that contain it; inside each, the order of the sources.
function C.Match(part)
    local want=fold(part);local first,later,out={},{},{}
    for _,entry in ipairs(C.names or{})do
        local at=entry.folded:find(want,1,true)
        if at==1 then first[#first+1]=entry.name elseif at then later[#later+1]=entry.name end
    end
    for _,set in ipairs({first,later})do
        for _,name in ipairs(set)do if #out>=C.MAX then return out end;out[#out+1]=name end
    end
    return out
end
-- The "@part" right before the cursor: its first and last byte and the part, or nil. "@" begins a word, the
-- part has a letter and ends at the cursor; markup never counts.
function C.Context(text,cursor)
    local before=text:sub(1,cursor)
    local at,part=before:match('()@([^%s@]+)$')
    if not at or part:find('|',1,true)or not part:find('[%a\128-\255]')then return nil end
    if at>1 and not before:sub(at-1,at-1):match('%s')then return nil end
    local after=text:sub(cursor+1,cursor+1)
    if after~=''and not after:match('%s')then return nil end
    return at,cursor,part
end
function C.IsOpen()return C.frame~=nil and C.frame:IsShown()end
function C.Close()
    C.matches=nil;C.range=nil;C.active=nil
    if C.frame then C.frame:Hide()end
end
local function row(i)
    local f=C.frame;local r=f.rows[i]
    if r then return r end
    local T=Z.ChatTheme
    r=T.Button(f,'',function()C.Accept(i)end,'ghost')
    r.label:ClearAllPoints();r.label:SetPoint('TOPLEFT',r,'TOPLEFT',8,-2);r.label:SetPoint('BOTTOMRIGHT',r,'BOTTOMRIGHT',-6,2);r.label:SetJustifyH('LEFT')
    f.rows[i]=r;return r
end
-- Above the left end of the input, on top of the transcript; the composer (and its counter) stays free.
function C.Layout()
    if not C.IsOpen()or not C.matches then return end
    local T=Z.ChatTheme;local f=C.frame;local n=#C.matches
    local _,_,_,cx,cy=U.composer:GetPoint(1);local _,_,_,ix=U.inputBackground:GetPoint(1)
    local width=math.min(C.WIDTH,U.chatPanel:GetWidth()-(cx or 5)-(ix or 10)-10);local height=n*C.ROW+8
    T.Place(f,(cx or 5)+(ix or 10),math.max(0,-(cy or 0)-height-2),width,height,U.chatPanel)
    for i=1,n do
        local r=row(i);r.label:SetText(C.matches[i]);T.Place(r,4,4+(i-1)*C.ROW,width-8,C.ROW-2,f)
        T.SetActive(r,i==C.selected);r:Show()
    end
    for i=n+1,#f.rows do f.rows[i]:Hide()end
end
local function show()
    if not C.frame then
        local f=Z.ChatTheme.Frame(U.chatPanel,'surface','line');f:SetFrameLevel(U.chatPanel:GetFrameLevel()+40);f.rows={};C.frame=f
    end
    C.frame:Show();C.Layout()
end
-- Called on every change of the input text.
function C.Update()
    if C.accepting then return end
    local input=U.input
    if not Z.store.settings.atComplete or not input:HasFocus()or U.loadingDraft then C.Close();return end
    local at,stop,part=C.Context(input:GetText(),input:GetCursorPosition())
    if not at then C.Close();return end
    if not C.active and(not C.names or Z.Clock()-(C.builtAt or 0)>=C.REFRESH)then C.Build()end
    C.active=true
    local matches=C.Match(part)
    if #matches==0 then C.matches=nil;C.range=nil;if C.frame then C.frame:Hide()end;return end
    C.matches=matches;C.range={at,stop};C.selected=1
    show()
end
-- Replaces "@part" with the name and a space; the cursor goes behind it.
function C.Accept(index)
    local name=C.matches and C.matches[index or C.selected];local range=C.range
    if not name or not range then C.Close();return end
    local input=U.input;local text=input:GetText()
    C.Close()
    if text:sub(range[1],range[1])~='@'then return end
    local after=text:sub(range[2]+1);local insert=after:sub(1,1)==' 'and name or name..' '
    C.accepting=true;input:SetText(text:sub(1,range[1]-1)..insert..after);C.accepting=false
    input:SetCursorPosition(range[1]-1+#insert)
end
-- Keys of the input while the list is open. Returns true when the key was used here.
function C.Key(key)
    if not C.IsOpen()then return false end
    if key=='TAB'or key=='ENTER'then C.Accept();return true end
    if key=='ESCAPE'then C.Close();return true end
    if key=='UP'or key=='DOWN'then
        local n=#C.matches;C.selected=((C.selected or 1)-1+(key=='DOWN'and 1 or-1))%n+1
        C.Layout();return true
    end
    return false
end
