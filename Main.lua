local _,Z=...
BINDING_HEADER_ZENIALCHAT='Zenial Chat'
BINDING_NAME_ZENIALCHAT_TOGGLE=Z.L('Zenial Chat öffnen / schließen','Open / close Zenial Chat')
SLASH_ZENIALCHAT1='/zchat';SLASH_ZENIALCHAT2='/zenialchat'
SlashCmdList.ZENIALCHAT=function(text)
    text=type(text)=='string'and text:match('^%s*(.-)%s*$')or''
    if text=='settings'or text=='config'or text=='einstellungen'then Z.UI.OpenSettings('appearance')
    elseif text=='phrases'then if Z.Opposite then Z.Opposite.OpenPhrases()end
    elseif text=='templates'or text=='vorlagen'then if Z.PhraseUI then pcall(Z.PhraseUI.Open,nil,'templates')end
    else Z.UI.Toggle()end
end
local frame=CreateFrame('Frame');Z.eventFrame=frame
frame:RegisterEvent('ADDON_LOADED');frame:RegisterEvent('PLAYER_LOGIN')
for _,event in ipairs(Z.Adapter.events or{})do pcall(frame.RegisterEvent,frame,event)end
for _,event in ipairs(Z.Opposite and Z.Opposite.events or{})do pcall(frame.RegisterEvent,frame,event)end
frame:SetScript('OnEvent',function(_,event,...)
    if event=='ADDON_LOADED'then local name=...;if name=='ZenialChat'then Z.Initialize()elseif name=='ZenialCommunity'and Z.CommunityBridge then pcall(Z.CommunityBridge.Connect)end;return end
    if not Z.ready then if event=='PLAYER_LOGIN'then Z.Initialize()else return end end
    if event=='PLAYER_LOGIN'and Z.CommunityBridge then pcall(Z.CommunityBridge.Connect)end
    -- Status events only feed the online status; they redraw nothing on their own.
    if Z.Adapter.quiet and Z.Adapter.quiet[event]then Z.adapter:OnEvent(event,...);return end
    local c,row,added
    if Z.Opposite and Z.Opposite.handles[event]then c,row,added=Z.Opposite.OnEvent(event,...);if Z.Calibration then pcall(Z.Calibration.OnEvent,event,...)end else c,row,added=Z.adapter:OnEvent(event,...)end
    if event=='PLAYER_LOGIN'then Z.adapter:RefreshIdentity();Z.UI.CreateMinimapButton();Z.UI.InstallHooks();Z.NativeChat.Initialize();if Z.ChatHint then pcall(Z.ChatHint.Initialize)end end
    Z.Notifications.Incoming(c,row,added)
    -- A chat line that stored nothing changes nothing on screen; stored lines and identity changes refresh via the store.
    if not c and event:find('^CHAT_MSG_')then return end
    Z.UI.RequestRefresh(event,c and c.key)
end)
