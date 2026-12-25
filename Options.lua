local _,Z=...
local U=Z.UI
-- The settings are a view inside the chat window (Window, embedded) with one Form per page.
local Form,Window=Z.Form,Z.Window
local function t(de,en)return{de,en}end
local function tr(value)
    if type(value)=='table'then return Z.L(value[1],value[2])end
    return value
end
local pages={
    {key='appearance',title=t('Darstellung','Appearance')},
    {key='messages',title=t('Nachrichten','Messages')},
    {key='behavior',title=t('Verhalten','Behavior')},
    {key='notifications',title=t('Benachrichtigungen','Notifications')},
    {key='history',title=t('Verlauf & Daten','History & data')},
    {key='blizzard',title=t('Blizzard Chat','Blizzard Chat')},
}
U.settingsPages=pages
local function percent(v)return math.floor(v*100+.5)..' %'end
local function whole(v)return tostring(math.floor(v))end
local function seconds(v)return math.floor(v)..' s'end
local function sizeLabel(bytes)
    if bytes>=1048576 then return string.format('%.1f MB',bytes/1048576)end
    return string.format('%.0f KB',bytes/1024)
end
local function soundChoices()
    local list={}
    for _,sound in ipairs(Z.Notifications.SOUNDS)do
        if type(SOUNDKIT)=='table'and SOUNDKIT[sound[1]]then list[#list+1]={sound[1],Z.L(sound[2],sound[3])}end
    end
    return list
end
local function selectedConversation()return Z.store:Get(Z.store.db.ui.selected)end
-- The page being shown is read again after a change (rows that depend on a value, texts with counts).
function U.RefreshSettings()
    local view=U.settingsView;local key=view and view:CurrentPage();local page=key and view:Page(key)
    if page and page.refresh then page.refresh()end
end
function U.RebuildOptions()
    local view=U.settingsView;if not view then return end
    local key=view:CurrentPage();if key then view:Rebuild(key)end
end
-- A limit that would delete something asks first; nothing is removed if the answer is no.
local function retentionSetter(view,key,label)
    return function(v)
        local s=Z.store.settings
        local count=key=='retentionCount'and v or s.retentionCount
        local days=key=='retentionDays'and v or s.retentionDays
        local n=Z.store:CountPrunable(count,days)
        local function apply()s[key]=v;Z.store:PruneAll();U.RefreshSettings()end
        if n>0 then
            view:Confirm({title=label,accept=t('Löschen','Delete'),variant='danger',onAccept=apply,
                text=string.format(Z.L('%d Nachrichten werden dauerhaft gelöscht. Fortfahren?','%d messages will be deleted for good. Continue?'),n)})
        else apply()end
    end
end
-- Below this row width a select field, slider or input stands under its label.
local STACK_BELOW=440
-- Every setting is read from and written to the live settings table; U.SetSetting lays the window out again.
local function context()
    return{tr=tr,stackBelow=STACK_BELOW,default=function(key)return Z.Store.Defaults[key]end,
        read=function(key)return Z.store.settings[key]end,write=function(key,value)U.SetSetting(key,value)end,
        changed=function()U.RefreshSettings()end}
end
local FORM_MAX=620
local function newForm(page,view)
    -- A wide window does not pull the labels and their controls apart.
    local form=Form.New(context(),page.content,math.min(FORM_MAX,view.formWidth))
    page.form=form
    page.refresh=function()
        form:Refresh();page.content:SetHeight(math.max(1,form:Height()))
        -- Rows built or changed now need the opacity of the window as well (the preview).
        Z.ChatTheme.Opacity(U.currentAlpha or Z.store.settings.alphaActive)
    end
    return form
end
local function toggle(form,key,de,en,extra)
    local spec={key=key,label=t(de,en)};for k,v in pairs(extra or{})do spec[k]=v end
    return form:Toggle(spec)
end
local function slider(form,key,de,en,min,max,step,format,extra)
    local spec={key=key,label=t(de,en),min=min,max=max,step=step,format=format,live=true};for k,v in pairs(extra or{})do spec[k]=v end
    return form:Slider(spec)
end
local function choice(form,key,de,en,options,extra)
    local spec={key=key,label=t(de,en),options=options};for k,v in pairs(extra or{})do spec[k]=v end
    return form:Select(spec)
end
local function note(form,de,en,extra)
    local spec={text=t(de,en)};for k,v in pairs(extra or{})do spec[k]=v end
    return form:Note(spec)
end
-- Messages of the preview: a short and a long one, an answer of the player and an item link.
local function sampleMessages(kind)
    local at=Z.Now()-600;local self=Z.adapter and Z.adapter.me or{};local me=self.name
    local link='|cffa335ee|Hitem:2244|h['..Z.L('Krolklinge','Krol Blade')..']|h|r'
    if kind=='WHISPER'then return{
        {id='p1',at=at,sender='Mira',senderClass='PRIEST',text=Z.L('Bist du heute Abend dabei?','Are you in tonight?')},
        {id='p2',at=at+60,sender=me or'',senderClass=self.classFile,ownCharacter=me,outgoing=true,text=Z.L('Ja, ab acht.','Yes, from eight.')},
    }end
    return{
        {id='p3',at=at,sender='Liora',senderClass='MAGE',text=Z.L('Im Auktionshaus liegt ','There is a ')..link..Z.L('. Braucht die noch jemand für den Raid heute Abend, bevor sie weg ist?',' in the auction house. Does anyone still need it for the raid tonight before it is gone?')},
        {id='p4',at=at+30,sender='Liora',senderClass='MAGE',text=Z.L('Sofortkauf 90 Gold.','Buyout 90 gold.')},
        {id='p5',at=at+90,sender=me or'',senderClass=self.classFile,ownCharacter=me,outgoing=true,text=Z.L('Die nehme ich.','I will take it.')},
    }
end
-- Preview drawn by the transcript itself, so every choice looks here as it will in the conversation.
local function previewRow(form,kinds,inactive)
    local height=60
    form:Custom({anchor='preview',height=function()return height+8 end,
        build=function(frame)
            local T=Z.ChatTheme;local f=T.Frame(frame,'field','border');frame.sample=f;f.parts={}
            if inactive then U.optionsLivePreview=f end
            for i,kind in ipairs(kinds)do
                local guild=kind=='GUILD'
                local part={host={},conv={key='preview:'..kind,kind=kind,name=guild and Z.L('Gilde','Guild')or'Mira'},messages=sampleMessages(kind)}
                part.title=T.Text(f,guild and Z.L('Gilde','Guild')or Z.L('Flüstern','Whisper'),11,true,'goldBright')
                part.canvas=CreateFrame('Frame',nil,f);f.parts[i]=part
            end
        end,
        refresh=function(frame,width)
            local T=Z.ChatTheme;local f=frame.sample;local y=8
            if inactive then f.previewOpacity=Z.store.settings.alphaInactive end
            for _,part in ipairs(f.parts)do
                T.Place(part.title,10,y,width-20,16,f);y=y+18
                T.Place(part.canvas,8,y,width-16,10,f)
                local used=Z.Transcript.Sample(part.host,part.canvas,part.conv,part.messages,width-16)
                part.canvas:SetHeight(used);y=y+used+8
            end
            height=y;T.Place(f,0,4,width,height,frame)
        end})
end
local builders={}
function builders.appearance(page,view)
    local form=newForm(page,view)
    form:Card(t('Darstellung','Appearance'))
    slider(form,'alphaActive','Hintergrund aktiv','Active background',0,1,.01,percent,{tip=t('Schrift und Symbole bleiben gut lesbar.','Text and icons stay fully legible.')})
    slider(form,'alphaInactive','Hintergrund inaktiv','Inactive background',0,1,.01,percent)
    previewRow(form,{'GUILD'},true)
    form:Card(t('Größe & Lesbarkeit','Size & readability'))
    slider(form,'scale','UI-Skalierung','UI scale',.75,1.5,.05,percent)
    slider(form,'fontSize','Schriftgröße','Font size',12,20,1,whole)
    choice(form,'sidebar','Seitenleiste','Sidebar',{{'auto',Z.L('Automatisch','Automatic')},{'names',Z.L('Namen','Names')},{'icons',Z.L('Symbole','Icons')}},{tip=t('Bei wenig Platz entfallen zuerst Vorschauen, danach Namen.','At smaller widths, previews hide first, then names.')})
    toggle(form,'previews','Nachrichtenvorschau anzeigen','Show last-message previews')
    toggle(form,'sidebarCompact','Kompakte Seitenleiste','Compact sidebar')
    toggle(form,'hideOtherGroups','Gruppen-Chats anderer Charaktere ausblenden','Hide group chats of other characters')
    choice(form,'channelLabels','Kanal- und Gruppennamen','Channel and group names',{{'full',Z.L('Vollständig','Full')},{'short',Z.L('Kurz (Gilde: G, Schlachtzug: SZ)','Short (Guild: G, Raid: R)')},{'number',Z.L('Kanalnummer','Channel number')}},{tip=t('Eigene Anzeigenamen vergibst du im Gesprächsmenü •••. Die Kanalnummer gilt nur für Kanäle, Gruppen zeigen dort ihr Kürzel.','Set your own display names in the ••• conversation menu. The number applies to channels only; groups show their short name.')})
    form:Card(t('Fenster','Window'))
    toggle(form,'locked','Position und Größe sperren','Lock position and size')
    form:Buttons({anchor='resetGeometry',{text=t('Position und Größe zurücksetzen','Reset position and size'),onClick=function()U.ResetGeometry();U.RefreshSettings()end}})
    toggle(form,'minimapHidden','Minimap-Icon ausblenden','Hide minimap icon',{onChange=function()U.ApplyMinimapVisibility()end})
    form:Card(t('Ausblenden','Fading'))
    toggle(form,'fadeEnabled','Fenster bei Inaktivität ausblenden','Fade the window when idle',{tip=t('Überfahren, Tippen oder eine neue Nachricht blenden das Fenster wieder ein.','Hovering, typing or a new message bring the window back.')})
    slider(form,'fadeAfter','Ausblenden nach','Fade after',5,300,5,seconds)
    slider(form,'fadeAlpha','Sichtbarkeit danach','Visibility afterwards',0,1,.05,percent)
end
function builders.messages(page,view)
    local form=newForm(page,view)
    form:Card(t('Layout','Layout'))
    choice(form,'layoutStyle','Nachrichtenlayout','Message layout',{{'zenial','Zenial'},{'bubbles',Z.L('Sprechblasen','Bubbles')},{'compact',Z.L('Kompakt','Compact')},{'classic',Z.L('Klassische Liste','Classic list')}},{tip=t('Zenial zeigt Flüstern als Dialog und alle anderen Gespräche als Zeilen.','Zenial shows whispers as a dialogue and every other conversation as lines.')})
    toggle(form,'groupMessages','Aufeinanderfolgende Nachrichten gruppieren','Group consecutive messages')
    choice(form,'fontFace','Schriftart','Font',{{'noto','Noto Sans'},{'friz','Friz Quadrata'},{'arial','Arial Narrow'},{'morpheus','Morpheus'},{'skurri','Skurri'}})
    choice(form,'fontOutline','Textkontur','Text outline',{{'none',Z.L('Keine','None')},{'OUTLINE',Z.L('Dünn','Thin')},{'THICKOUTLINE',Z.L('Dick','Thick')}})
    slider(form,'lineSpacing','Zeilenabstand','Line spacing',0,8,1,whole)
    previewRow(form,{'WHISPER','GUILD'})
    form:Card(t('Namen','Names'))
    choice(form,'nameFormat','Namensformat','Name format',{{'full',Z.L('Vorname Nachname','First Last')},{'first',Z.L('Nur Vorname','First name only')},{'last',Z.L('Nur Nachname','Last name only')},{'initialLast',Z.L('V. Nachname','F. Last')},{'firstInitial',Z.L('Vorname N.','First L.')},{'initials',Z.L('Initialen','Initials')}},{tip=t('Gilt nur für Charaktere mit genau Vor- und Nachname. Andere Namen und Battle.net-Konten bleiben vollständig. Beim Überfahren steht immer der ganze Name da.','Applies only to characters with exactly a first and a last name. Other names and Battle.net accounts stay complete. Hovering always shows the whole name.')})
    toggle(form,'classColors','Klassenfarben für Namen','Class colors for names')
    form:Card(t('Symbole','Icons'))
    choice(form,'senderIcon','Symbol neben Nachrichten','Icon next to messages',{{'class',Z.L('Klasse','Class')},{'race',Z.L('Rasse','Race')},{'none',Z.L('Keines','None')}},{tip=t('Die Rasse ist erst nach einer neuen Nachricht der Person bekannt. Bis dahin steht dort die Klasse, ist auch die unbekannt, das Chat-Symbol.','A race is known only after a new message from that person. Until then the class is shown and, if that is unknown too, the chat icon.')})
    choice(form,'raceIconQuality','Rassensymbole','Race icons',{{'hd',Z.L('Hohe Auflösung','High resolution')},{'sd',Z.L('Standard','Standard')}})
    slider(form,'iconSize','Symbolgröße','Icon size',16,48,2,whole)
    form:Card(t('Zeit','Time'))
    choice(form,'timeFormat','Zeitstempel','Timestamps',{{'hm','14:05'},{'hms','14:05:30'},{'date','06.11.2026 14:05'},{'relative',Z.L('Heute 14:05','Today 14:05')},{'off',Z.L('Aus','Off')}})
    choice(form,'timeZone','Uhrzeit','Clock',{{'local',Z.L('Lokale Zeit','Local time')},{'server',Z.L('Serverzeit','Server time')}},{tip=t('Die Serverzeit gilt mit dem heutigen Abstand auch für ältere Nachrichten; über eine Zeitumstellung hinweg kann sie um eine Stunde abweichen. Überfahren zeigt Datum und Sekunden, Shift-Klick zitiert.','Server time applies today\'s offset to older messages too, so across a clock change it can be off by an hour. Hovering shows date and seconds, shift-click quotes.')})
    toggle(form,'dateSeparators','Datumstrenner anzeigen','Show date separators')
    form:Card(t('Links & Zitate','Links & quotes'))
    toggle(form,'urlLinks','Webadressen erkennen','Detect web addresses',{tip=t('Ein Klick zeigt die Adresse zum Kopieren. Addons können keinen Browser öffnen.','A click shows the address for copying. Addons cannot open a browser.')})
    choice(form,'quoteFormat','Zitat-Format','Quote format',{{'text',Z.L('Nur Text','Text only')},{'sender',Z.L('Mit Absender','With sender')},{'time',Z.L('Mit Absender und Zeit','With sender and time')}})
end
-- One checkbox per joined channel; the list follows the channels the player has joined right now.
local CHANNEL_ROW=34
local function channelList(form)
    local count=0
    form:Custom({anchor='channels',
        visible=function()return Z.store.settings.publicChannels and#Z.adapter:JoinedChannels()>0 end,
        height=function()return math.max(1,count)*CHANNEL_ROW end,
        build=function(frame)frame.checks={}end,
        refresh=function(frame,width)
            local list=Z.adapter:JoinedChannels();count=#list
            for i,channel in ipairs(list)do
                local check=frame.checks[i]
                if not check then
                    check=CreateFrame('CheckButton',nil,frame,'UICheckButtonTemplate');check:SetSize(24,24);Z.Theme.StyleCheckbox(check)
                    check.label=Z.ChatTheme.Text(check,'',12,false,'text');check.label:SetPoint('LEFT',check,'RIGHT',6,0);check.label:SetWordWrap(false)
                    check:SetScript('OnClick',function(self)Z.adapter:SetChannel(self.channel,self:GetChecked()==true)end)
                    frame.checks[i]=check
                end
                check.channel=channel.name;check:ClearAllPoints();check:SetPoint('TOPLEFT',frame,'TOPLEFT',0,-((i-1)*CHANNEL_ROW+5))
                check.label:SetWidth(math.max(40,width-40));check.label:SetText(channel.name)
                check:SetChecked(Z.store.settings.enabledChannels[channel.name:lower()]==true);check:Show()
            end
            for i=count+1,#frame.checks do frame.checks[i]:Hide()end
        end})
end
function builders.behavior(page,view)
    local form=newForm(page,view)
    form:Card(t('Eingabe & Fenster','Input & window'))
    toggle(form,'focusOnOpen','Eingabe beim Öffnen fokussieren','Focus composer when opening')
    note(form,'Enter sendet · Shift+Enter fügt einen Zeilenumbruch ein. Escape löst zuerst den Eingabefokus.','Enter sends · Shift+Enter inserts a new line. Escape first releases input focus.')
    toggle(form,'inputHistory','Gesendete Nachrichten mit Pfeil hoch/runter abrufen','Recall sent messages with arrow up/down')
    choice(form,'inputHistoryScope','Verlauf der Eingabe','Input history',{{'conversation',Z.L('Je Gespräch','Per conversation')},{'global',Z.L('Für alle Gespräche','Across conversations')}})
    toggle(form,'atComplete','Namen mit @ vervollständigen','Complete names with @')
    toggle(form,'rememberScroll','Leseposition je Gespräch merken','Remember reading position per conversation')
    toggle(form,'searchHistoryEnabled','Suchverlauf speichern','Keep search history')
    note(form,'Tastenkürzel: WoW → Tastenbelegung → Zenial Chat. /zchat öffnet das Fenster.','Shortcut: WoW → Key Bindings → Zenial Chat. /zchat opens the window.')
    form:Card(t('Öffentliche & eigene Kanäle','Public & custom channels'))
    toggle(form,'publicChannels','Öffentliche Kanäle im Messenger anbieten','Offer public channels in Messenger')
    channelList(form)
    note(form,'Noch keine beigetretenen Kanäle verfügbar.','No joined channels available yet.',{anchor='noChannels',
        visible=function()return Z.store.settings.publicChannels and#Z.adapter:JoinedChannels()==0 end})
end
-- One notification group: how it announces itself, whether it plays a sound, and which one. Wide: one line;
-- narrow: the name, the notice and the sound below each other.
local MATRIX_WIDE=520
local SOUND_TIP=t('Der Client spielt bei Flüstern und Schlachtzugswarnungen selbst einen Ton. Ein Ton hier kommt zusätzlich hinzu; pro Sekunde spielt Zenial Chat höchstens einen.','The client plays its own sound for whispers and raid warnings. A sound here comes on top; Zenial Chat plays at most one per second.')
local function matrixHead(form)
    local wide=true
    form:Custom({anchor='matrixHead',height=function()return wide and 24 or 1 end,
        visible=function()return true end,
        build=function(frame)
            local T=Z.ChatTheme
            frame.h1=T.Text(frame,Z.L('Hinweis','Notice'),11,true,'muted');frame.h2=T.Text(frame,Z.L('Ton','Sound'),11,true,'muted');frame.h3=T.Text(frame,Z.L('Klang','Tone'),11,true,'muted')
        end,
        refresh=function(frame,width)
            wide=width>=MATRIX_WIDE;local T=Z.ChatTheme
            local x0=math.min(160,width*.34);local noticeW=math.floor((width-x0)*.46);local soundX=x0+noticeW+10;local kitX=soundX+66
            T.Place(frame.h1,x0,5,noticeW,16,frame);T.Place(frame.h2,soundX,5,60,16,frame);T.Place(frame.h3,kitX,5,math.max(40,width-kitX),16,frame)
            for _,h in ipairs({frame.h1,frame.h2,frame.h3})do h:SetShown(wide)end
        end})
    return function()return wide end
end
local function matrixRow(form,group,isWide)
    local key=group[1];local label=Z.L(group[2],group[3]);local canReply=key=='whispers'or key=='bnet'
    local s=Z.store.settings;local wide=true
    local function pref()return s.notifications[key]end
    local notices={{'off',Z.L('Kein Hinweis','No notice')},{'small',Z.L('Kleiner Hinweis','Small notice')}}
    if canReply then notices[3]={'reply',Z.L('Hinweis mit Antwortfeld','Notice with reply field')}end
    form:Custom({anchor='matrix:'..key,tip=SOUND_TIP,height=function()return wide and 40 or 98 end,
        build=function(frame)
            local T=Z.ChatTheme
            frame.label=T.Text(frame,label,12,false,'text');frame.label:SetWordWrap(true)
            -- off: no notice; small: notice only; reply: notice with a reply line (direct messages only, no key elsewhere)
            frame.notice=Form.Dropdown(frame,{width=150,options=notices,tr=tr,
                get=function()
                    local p=pref();if p.toast~=true then return'off'end
                    return canReply and p.reply==true and'reply'or'small'
                end,
                set=function(value)
                    local p=pref()
                    if value=='off'then p.toast=false else p.toast=true;if canReply then p.reply=value=='reply'end end
                end})
            frame.check=CreateFrame('CheckButton',nil,frame,'UICheckButtonTemplate');frame.check:SetSize(24,24);Z.Theme.StyleCheckbox(frame.check)
            frame.check:SetScript('OnClick',function(self)pref().sound=self:GetChecked()==true end)
            Form.Tooltip(frame.check,Z.L('Ton','Sound'),tr(SOUND_TIP))
            frame.checkLabel=T.Text(frame,Z.L('Ton','Sound'),12,false,'text')
            frame.kit=Form.Dropdown(frame,{width=150,options=soundChoices,tr=tr,translate=false,placeholder=Z.L('Auswählen …','Choose …'),
                get=function()return Z.Notifications.KitName(key,pref())end,
                set=function(value)pref().soundKit=value;Z.Notifications.PlayKit(value)end})
        end,
        refresh=function(frame,width)
            local T=Z.ChatTheme;wide=isWide()
            frame.label:SetText(label)
            frame.check:SetChecked(pref().sound==true);frame.notice:Refresh();frame.kit:Refresh()
            if wide then
                local x0=math.min(160,width*.34);local noticeW=math.floor((width-x0)*.46);local soundX=x0+noticeW+10;local kitX=soundX+66
                T.Place(frame.label,0,10,x0-10,24,frame)
                frame.notice:ClearAllPoints();frame.notice:SetPoint('TOPLEFT',frame,'TOPLEFT',x0,-6);frame.notice:SetSize(noticeW,26)
                frame.check:ClearAllPoints();frame.check:SetPoint('TOPLEFT',frame,'TOPLEFT',soundX,-7);frame.checkLabel:Hide()
                frame.kit:ClearAllPoints();frame.kit:SetPoint('TOPLEFT',frame,'TOPLEFT',kitX,-6);frame.kit:SetSize(math.max(60,width-kitX),26)
            else
                T.Place(frame.label,0,6,width,18,frame)
                frame.notice:ClearAllPoints();frame.notice:SetPoint('TOPLEFT',frame,'TOPLEFT',0,-28);frame.notice:SetSize(width,26)
                frame.check:ClearAllPoints();frame.check:SetPoint('TOPLEFT',frame,'TOPLEFT',0,-61);T.Place(frame.checkLabel,30,66,40,18,frame);frame.checkLabel:Show()
                frame.kit:ClearAllPoints();frame.kit:SetPoint('TOPLEFT',frame,'TOPLEFT',76,-60);frame.kit:SetSize(math.max(60,width-76),26)
            end
        end})
end
function builders.notifications(page,view)
    local form=newForm(page,view)
    form:Card(t('Neue Nachrichten','New messages'))
    note(form,'Stummgeschaltete Gespräche behalten ihren Ungelesen-Zähler, spielen aber keinen Ton und zeigen keinen Hinweis.','Muted conversations keep unread counts, but do not play a sound or show a notification.')
    local isWide=matrixHead(form)
    for _,group in ipairs({{'whispers','Flüstern','Whispers'},{'bnet','Battle.net','Battle.net'},{'guild','Gilde & Offizier','Guild & officer'},{'groups','Gruppen','Groups'},{'raidWarning','Schlachtzugswarnungen','Raid warnings'},{'channels','Öffentliche Kanäle','Public channels'},{'mentions','Erwähnungen','Mentions'}})do
        matrixRow(form,group,isWide)
    end
    -- Keywords besides the character name; the field takes a comma separated list, the store keeps it cleaned up.
    local words=form:Input({key='mentionWords',label=t('Stichwörter für Erwähnungen','Keywords for mentions'),
        desc=t('Dein Charaktername zählt immer. Mehrere Wörter mit Komma trennen.','Your character name always counts. Separate several words with commas.'),
        maxLetters=Z.Store.MENTION_WORDS*(Z.Store.MENTION_WORD_CHARS+2),
        get=function()return table.concat(Z.store.settings.mentionWords or{},', ')end,
        set=function(value)U.SetSetting('mentionWords',Z.Store.MentionWords(value))end})
    -- The interface font of the chat window, with its fallback, like every other field here.
    Z.ChatTheme.Font(words.control,12,false,'text')
    form:Card(t('Direktnachrichten','Direct messages'))
    toggle(form,'autoOpen','Bei Direktnachrichten automatisch öffnen (nicht im Kampf)','Open automatically for direct messages (not in combat)')
    form:Card(t('Hinweis','Notice'))
    slider(form,'toastDuration','Hinweis-Dauer','Notice duration',2,15,1,seconds)
    toggle(form,'suppressInCombat','Im Kampf keine Töne und Hinweise','No sounds or notices in combat')
    form:Buttons({anchor='noticeActions',
        {text=t('Hinweis-Vorschau anzeigen','Show notice preview'),onClick=function()Z.Notifications.Preview()end},
        {text=t('Benachrichtigungston testen','Test notification sound'),onClick=function()Z.Notifications.PlayTell()end},
        {text=t('Hinweisposition zurücksetzen','Reset notification position'),onClick=function()Z.Notifications.ResetPosition()end}})
    note(form,'Den Hinweis verschiebst du mit gedrückter linker Maustaste; ein einfacher Klick öffnet das Gespräch.','Drag the notification with the left mouse button to move it; a plain click opens the conversation.')
end
function builders.history(page,view)
    local form=newForm(page,view);local s=Z.store.settings
    local function hasConversation()return selectedConversation()~=nil end
    form:Card(t('Dein lokales Archiv','Your local archive'))
    form:Note({anchor='archiveStats',text=function()
        local conversations,messages,bytes=Z.store:Stats()
        return string.format(Z.L('%d Gespräche · %d Nachrichten · %s Text. Die Datei auf der Festplatte ist wegen der Zusatzdaten größer.','%d conversations · %d messages · %s of text. The file on disk is larger because of the extra data.'),conversations,messages,sizeLabel(bytes))
    end})
    form:Note({anchor='worldConflict',tone='warning',visible=function()return Z.adapter~=nil and#Z.adapter:WorldConflicts()>0 end,
        text=Z.L('Für eine Spielwelt sind mehrere Realms bekannt. Gespräche mit leerem Realm werden dafür nicht zusammengeführt.','Several realms are known for one game world. Conversations with an empty realm are not merged for it.')})
    form:Note({anchor='archiveKept',text=function()
        if s.retentionCount>0 or s.retentionDays>0 then
            return Z.L('Ältere Nachrichten werden nach den Grenzen unten gelöscht. Das Archiv wird auf diesem Computer über deine Charaktere geteilt.','Older messages are deleted according to the limits below. The archive is shared across your characters on this computer.')
        end
        return Z.L('Nachrichten bleiben dauerhaft erhalten, bis du sie selbst löschst. Das Archiv wird auf diesem Computer über deine Charaktere geteilt.','Messages remain until you delete them. The archive is shared across your characters on this computer.')
    end})
    form:Select({key='retentionCount',label=t('Höchstens pro Gespräch','Maximum per conversation'),
        options={{0,Z.L('Unbegrenzt','Unlimited')},{500,'500'},{1000,'1.000'},{5000,'5.000'},{10000,'10.000'},{50000,'50.000'}},
        get=function()return s.retentionCount end,set=retentionSetter(view,'retentionCount',Z.L('Höchstens pro Gespräch','Maximum per conversation'))})
    form:Select({key='retentionDays',label=t('Höchstes Alter','Maximum age'),
        options={{0,Z.L('Unbegrenzt','Unlimited')},{30,Z.L('30 Tage','30 days')},{90,Z.L('90 Tage','90 days')},{180,Z.L('180 Tage','180 days')},{365,Z.L('1 Jahr','1 year')}},
        get=function()return s.retentionDays end,set=retentionSetter(view,'retentionDays',Z.L('Höchstes Alter','Maximum age'))})
    form:Toggle({anchor='keepSelected',visible=hasConversation,
        label=function()
            local c=selectedConversation()
            return string.format(Z.L('„%s“ von den Grenzen ausnehmen','Exempt "%s" from the limits'),c and Z.Format.ConversationLabel(c)or'')
        end,
        get=function()local c=selectedConversation();return c~=nil and c.keep==true end,
        set=function(value)local c=selectedConversation();if c then Z.store:SetKeep(c.key,value)end end})
    form:Buttons({anchor='exportSelected',
        {text=t('Ausgewähltes Gespräch exportieren …','Export selected conversation …'),visible=hasConversation,onClick=function()
            local c=selectedConversation();if c then U.ExportConversation(c)end
        end}})
    note(form,'Gespräch schließen blendet es aus und erhält den Verlauf. Verlauf löschen leert nur das lokale Archiv.','Closing a conversation preserves its history. Clearing history only empties the local archive.')
    form:Buttons({anchor='clearActions',
        {text=t('Verlauf des ausgewählten Gesprächs löschen …','Clear selected conversation history …'),variant='danger',onClick=function()
            local c=selectedConversation()
            if not c then U.Notice(Z.L('Wähle zuerst ein Gespräch.','Select a conversation first.'));return end
            view:Confirm({title=t('Verlauf des ausgewählten Gesprächs löschen','Clear selected conversation history'),accept=t('Löschen','Delete'),variant='danger',
                text=Z.L('Lokalen Verlauf von ','Clear local history for ')..c.name..'?',
                onAccept=function()Z.store:Clear(c.key);U.RefreshSettings()end})
        end},
        {text=t('Alle lokalen Verläufe löschen …','Clear all local history …'),variant='danger',onClick=function()
            view:Confirm({title=t('Alle lokalen Verläufe löschen','Clear all local history'),accept=t('Löschen','Delete'),variant='danger',
                text=Z.L('Alle lokalen Verläufe löschen?','Clear all local history?'),
                onAccept=function()Z.store:ClearAll();U.RefreshSettings()end})
        end}})
end
function builders.blizzard(page,view)
    local form=newForm(page,view)
    Z.NativeChatOptions.Build(form,{note=note,toggle=toggle,select=select,t=t})
end
local function spec()
    local list={}
    for i,page in ipairs(pages)do
        list[i]={key=page.key,title=page.title,icon=Z.ChatTheme.pageIcons[page.key],build=builders[page.key]}
    end
    return{label='Chat',version=Z.VERSION,tr=tr,pages=list,embeddedNav='side',embeddedMinWidth=520,
        -- The Blizzard page lists the chat tabs of its moment: a page that was left is dropped when the next page
        -- is left, so the next visit builds it again.
        onLeave=function(key)
            if key=='blizzard'then U.blizzardStale=true
            elseif U.blizzardStale and U.settingsView then U.blizzardStale=nil;U.settingsView:Rebuild('blizzard')end
        end,
        onPage=function(key)
            U.settingsPage=key
            if U.settingsView then
                U.settingsView:SetNote(key=='blizzard'and Z.L('Änderungen erst nach Vorschau bestätigen.','Confirm changes after preview.')or Z.L('Änderungen werden sofort gespeichert.','Changes are saved immediately.'))
            end
        end}
end
-- The side list of the settings is narrow by default; a wide window gives it the room for the longest page title.
local NAV_NARROW={Window.metrics.sidebarCompact,Window.metrics.navWidthCompact}
local NAV_WIDE={200,184}
-- The view for the current window width. Both are kept: the game never frees a frame, and a window can be dragged
-- across the width limit any number of times.
local views,previews={},{}
function U.SettingsView()
    local wide=not(U.metrics and U.metrics.settingsStacked)
    local old=U.settingsView
    if old and U.settingsViewWide==wide then return old end
    if old then previews[old]=U.optionsLivePreview;old.frame:Hide()end
    if views[wide]then views[wide].frame:Show()else
        local nav=wide and NAV_WIDE or NAV_NARROW
        Window.metrics.sidebarCompact,Window.metrics.navWidthCompact=nav[1],nav[2]
        views[wide]=Window.New(spec(),U.settingsBody)
    end
    U.settingsView,U.settingsViewWide=views[wide],wide;U.optionsLivePreview=previews[views[wide]]
    return U.settingsView
end
-- Title strip and the room below it for the view; called with every layout of the window.
function U.LayoutOptions()
    if not U.settingsBody then return end
    local T=Z.ChatTheme;local panel=U.settingsPanel;local w=panel:GetWidth();local h=panel:GetHeight()
    T.Place(U.optionsTitle,18,10,math.max(70,w-210),28,panel)
    T.Place(U.settingsBody,0,44,w,math.max(1,h-44),panel)
    if panel:IsShown()and U.settingsView and U.metrics and U.settingsViewWide~=not U.metrics.settingsStacked then
        local page=U.settingsPage;local view=U.SettingsView()
        if page=='blizzard'then view:Rebuild(page)end
        view:SelectPage(page);view:Refresh()
    end
    if U.optionsLivePreview then U.optionsLivePreview.previewOpacity=Z.store.settings.alphaInactive end
    if U.settingsPanel:IsShown()then T.Opacity(U.currentAlpha or Z.store.settings.alphaActive)end
end
function U.OpenSettings(page)
    U.Open();U.settingsPage=page or'appearance'
    U.input:ClearFocus();U.search:ClearFocus();if U.menu then U.menu:Hide()end
    U.listPanel:Hide();U.chatPanel:Hide();U.settingsPanel:Show();U.back:Show();U.Layout()
    local view=U.SettingsView()
    -- The Blizzard page lists the chat tabs of this moment; it is built again every time.
    if U.settingsPage=='blizzard'then view:Rebuild('blizzard')end
    view:SelectPage(U.settingsPage);U.settingsPage=view:CurrentPage()or U.settingsPage
    view:Refresh()
end
