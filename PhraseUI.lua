-- Popup "Vorlagen" with pages (tabs). Other files add pages with V.RegisterPage. The popup never changes the selected conversation and never sends by itself.
local _,Z=...
local V={};Z.PhraseUI=V
local WIDTH,PAGE_HEIGHT=520,574
local TOP,TAB_HEIGHT=44,32 -- title strip (the dialog header); tab bar (only with several pages)
local f
local pages,frames={},{} -- spec and page frame per page id
local function T()return Z.ChatTheme end
local function L(de,en)return Z.L(de,en)end
local function ordered()
    local list={};for id,spec in pairs(pages)do list[#list+1]={id=id,spec=spec}end
    table.sort(list,function(a,b)if a.spec.order~=b.spec.order then return a.spec.order<b.spec.order end;return a.id<b.id end)
    return list
end
-- Window size, tab bar (only with more than one page) and page frames.
local function layout()
    local theme=T();local list=ordered();local tabs=#list>1
    local top=TOP+(tabs and TAB_HEIGHT or 0)
    f:SetSize(WIDTH,top+PAGE_HEIGHT)
    local width=math.floor((WIDTH-24-(#list-1)*6)/math.max(1,#list))
    for i,entry in ipairs(list)do
        local b=f.tabs[entry.id]
        if not b then local id=entry.id;b=theme.Tab(f,'',function()V.SetPage(id)end);f.tabs[id]=b end
        theme.Place(b,12+(i-1)*(width+6),TOP,width,26,f)
        b.label:SetText(entry.spec.label());b:SetShown(tabs)
        local active=entry.id==V.page and tabs
        theme.SetActive(b,active)
    end
    for _,page in pairs(frames)do theme.Place(page,0,top,WIDTH,PAGE_HEIGHT,f)end
end
local function build()
    if f then return end
    local theme=T()
    f=theme.Dialog(UIParent);f:SetFrameStrata('DIALOG');f:SetSize(WIDTH,TOP+PAGE_HEIGHT);f:SetPoint('CENTER');f:EnableMouse(true)
    f:SetClampedToScreen(true);f:Hide()
    f.tabs={}
    f.title=Z.Kit.Text(f,L('Vorlagen','Templates'),'title')
    f.header=Z.Kit.DialogHeader(f,f.title,function()V.Close()end);f.close=f.header.close;f.header:SetSubtitle('')
end
-- Pages: spec={order=,label=function()->string,build=function(page,width,height),refresh=function(page),
-- show=function(page) (optional, the page became the shown one), hide=function(page) (optional, release the keyboard)}.
-- build runs once, on the first time the page is shown; page is an own frame below the tab bar.
function V.RegisterPage(id,spec)
    if type(id)~='string'or type(spec)~='table'or type(spec.build)~='function'or type(spec.refresh)~='function'or type(spec.label)~='function'then return false end
    spec.order=tonumber(spec.order)or 100
    pages[id]=spec
    if f and f:IsShown()then layout()end
    return true
end
function V.Page(id)return frames[id]end
local function release()
    local spec,page=pages[V.page],frames[V.page]
    if spec and page and spec.hide then pcall(spec.hide,page)end
end
function V.SetPage(id)
    if not f or not pages[id]then return false end
    if V.page~=id then release()end
    for other,frame in pairs(frames)do if other~=id then frame:Hide()end end
    V.page=id
    local page=frames[id]
    if not page then page=CreateFrame('Frame',nil,f);frames[id]=page;pages[id].build(page,WIDTH,PAGE_HEIGHT)end
    page:Show();layout()
    if f:IsShown()then
        if pages[id].show then pages[id].show(page)end
        pages[id].refresh(page)
    end
    return true
end
function V.Refresh()
    if not f or not f:IsShown()then return end
    local spec,page=pages[V.page],frames[V.page]
    if spec and page then spec.refresh(page)end
end
-- pageId: a registered page; nil (or unknown) opens templates.
function V.Open(pageId)
    if not Z.ready and Z.Initialize then Z.Initialize()end
    build()
    f:Show()
    V.SetPage(pages[pageId]and pageId or'templates')
end
function V.Close()
    if not f then return end
    release();f:Hide()
end
function V.IsShown()return f~=nil and f:IsShown()end
