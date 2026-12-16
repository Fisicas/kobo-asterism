-- On-demand Asterism study tools. No timer, synchronization service, radio or startup indexing.
local P=assert(package.loaded.asterism)
local UI=require("ui/uimanager")
local Device=require("device")
local fs=require("libs/libkoreader-lfs")
local T={home=P.home.."/Study",cfg=P.root.."/settings/asterism-study-",P=P,fs=fs,UI=UI}
local function read(path,limit)
    local f=io.open(path,"rb")
    if not f then return end
    local raw=f:read((limit or 262144)+1) or ""
    f:close()
    if #raw<=(limit or 262144)then return raw end
end
T.read=read
function T.file(path)return type(path)=="string" and fs.attributes(path,"mode")=="file" end
function T.dir(path)
    return fs.attributes(path,"mode")=="directory" or fs.mkdir(path)
end
function T.write(path,s,replace)
    if not s or #s>8388608 or (not replace and fs.attributes(path))then return false end
    local tmp=path..".part"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(s)
    if not f:close() or not ok or read(tmp,#s)~=s then return false end
    if not replace and fs.attributes(path) then return false end
    return os.rename(tmp,path) and read(path,#s)==s
end
function T.hash(s)return require("ffi/sha2").sha256(s)end
function T.id(book)return T.hash(book.path)end
function T.reader()return (package.loaded["apps/reader/readerui"] or {}).instance end
function T.live()
    return not Device.screen_saver_mode and not UI._input_gestures_disabled
end
function T.clean(v)return (tostring(v or ""):gsub("[%c]+"," "))end
function T.author(b)
    local names={}
    for _,e in ipairs(type(b.authors)=="table" and b.authors or {})do
        names[#names+1]=T.clean(type(e)=="table" and e.name or e)
    end
    return #names>0 and table.concat(names,", ") or T.clean(type(b.authors)=="string" and b.authors or "")
end
function T.localbooks(b,skipStat)
    local lib=b and b.local_library
    if not lib then
        local l=require("aleph_local")
        lib=l.shared() or l.new(G_reader_settings:readSetting("aleph",{}),T.reader())
    end
    local books={}
    for _,book in ipairs(lib:visible(lib.books))do
        if not book.remote_only and not book.webdav and not book.kindle and book.path and
           book.path:sub(1,#P.home+5)==P.home.."/CWA/" and (skipStat or T.file(book.path)) then books[#books+1]=book end
    end
    return books
end
function T.current(b)
    local r=T.reader()
    if r and r.document then
        for _,book in ipairs(T.localbooks(b,true))do if book.path==r.document.file then return book,r end end
    end
end
function T.menu(b,title,rows)
    if #rows==0 then return P.note("No matching items.")end
    local safe={}
    for _,row in ipairs(rows)do
        local fn=row[2]
        safe[#safe+1]={row[1],function()
            if not T.live() then return end
            if not pcall(fn) then P.note("This action is unavailable. Reopen the document or check storage.")end
        end}
    end
    P.menu(b,title,safe)
end
function T.confirm(b,label,fn)T.menu(b,label,{{"Continue",fn},{"Cancel",function()end}})end
function T.text(title,s)
    UI:show(require("ui/widget/textviewer"):new{title=title,text=s})
end
function T.input(label,fn)
    local d
    d=require("ui/widget/inputdialog"):new{title=label,input="",buttons={{
        {text="Cancel",callback=function()UI:close(d)end},
        {text="OK",is_enter_default=true,callback=function()
            local q=d:getInputText()
            UI:close(d)
            if q and #q>0 then fn(T.clean(q):sub(1,160))end
        end}}}}
    UI:show(d);d:onShowKeyboard()
end
function T.list(b,title,list,selectItem)
    local opts={}
    for _,item in ipairs(list)do
        local v=item
        opts[#opts+1]={T.clean(v.title or v.name or v.path),function()selectItem(v)end}
    end
    T.menu(b,title,opts)
end
function T.competitor()
    if P.scanning or (P.sync and P.sync.job) then return true end
    local job,covers=package.loaded.aleph_job,package.loaded.aleph_cover_job
    if covers and covers.busy and covers.busy()then return true end
    return job and job.liveCount and job.liveCount()>0 or false
end
function T.busy()return T.task or T.competitor()end
function T.low()
    local ok,low=pcall(function()
        local power=Device:getPowerDevice()
        local level=power:getCapacity()
        return (P.v.charging=="on" or (level and level<(tonumber(P.v.power) or 20)))
            and not power:isCharging() and not power:isCharged()
    end)
    return ok and low
end
-- One bounded foreground job. Abort if the dialog is dismissed, the reader
-- sleeps, a different widget takes focus, or a competing transfer starts.
function T.run(label,step,done,cleanup)
    if T.busy() or T.low()then if cleanup then cleanup()end;return P.note(T.low() and "Connect power to run this task." or "Finish the active job first.")end
    local job={}
    local function finish()
        if T.task~=job then return end
        T.task=nil
        if cleanup then pcall(cleanup)end
    end
    local msg=require("ui/widget/infomessage"):new{text=label.."\nTap to stop",modal=true,show_icon=false,dismiss_callback=finish}
    function msg:onSuspend()
        finish()
        UI:close(self)
    end
    T.task=job
    UI:show(msg)
    local checkAt=os.time()+30
    local function tick()
        if T.task~=job then return end
        local good=T.live() and UI:getTopmostVisibleWidget()==msg and not T.competitor()
        if good and os.time()>=checkAt then good=not T.low();checkAt=os.time()+30 end
        local ok,more
        if good then ok,more=pcall(step)end
        if good and ok and more then UI:scheduleIn(0.015,tick);return end
        finish();UI:close(msg)
        if not good and T.live() then P.note("Task stopped. Check active jobs and battery settings.")end
        if good and (not ok or not pcall(done))then P.note("Stopped. Check the file or available space.")end
    end
    UI:nextTick(tick)
end
function T.fetch(key)
    if not T[key] then T[key]=assert(dofile(P.dir.."asterism-"..key..".lua"))(T)end
    return T[key]
end
function T.gotoPos(r,pos)
    if not pos or pos=="" then return false end
    local ev=require("ui/event")
    if r.paging then
        local page=tonumber(pos)
        if not page or page<1 or page%1~=0 or page>r.document:getPageCount()then return false end
        r:handleEvent(ev:new("GotoPage",page))
    else
        if type(pos)~="string" or #pos>4096 or pos:sub(1,1)~="/" or not r.document:isXPointerInDocument(pos) then return false end
        r:handleEvent(ev:new("GotoXPointer",pos))
    end
    return true
end
function T.position(r)
    if r.paging then return tostring(r:getCurrentPage())end
    return r.document:getXPointer()
end
function T.open(b,item,pos)
    if not T.file(item.path)then return P.note("Document missing.")end
    local function after(r)
        if pos and r.document.file==item.path then
            if not T.gotoPos(r,pos) then P.note("Exact position unavailable. Kept the reading position.")end
        end
    end
    if b and not b.closed then b:onClose()end
    UI:tickAfterNext(function()
        if not T.live() or not T.file(item.path)then return end
        local r=T.reader()
        if r and r.document then
            if r.document.file==item.path then after(r)
            elseif UI:getTopmostVisibleWidget()==r then r:switchDocument(item.path,nil,after)
            else P.note("Close overlays before switching books.")end
        else require("apps/reader/readerui"):showReader(item.path,nil,nil,nil,after)end
    end)
end
function T.previous(r)
    if not T.live() or not r or not r.document then return end
    local map={}
    for _,book in ipairs(T.localbooks(nil,true))do map[book.path]=book end
    for _,h in ipairs(require("readhistory").hist)do
        if h.file~=r.document.file and map[h.file] and T.file(h.file) then return T.open(nil,map[h.file]) end
    end
    P.note("No previous local document in history.")
end
function T.ids(name)
    local t={}
    for id in (read(T.cfg..name..".txt") or ""):gmatch("[^\r\n]+")do if #id==64 and id:match("^%x+$")then t[id]=true end end
    return t
end
function T.toggle(name,id)
    local map=T.ids(name)
    map[id]=not map[id]
    local list={}
    for k,v in pairs(map)do if v then list[#list+1]=k end end
    table.sort(list)
    if not T.write(T.cfg..name..".txt",table.concat(list,"\n").."\n",true)then return P.note("Could not save list.")end
    return true
end
function T.shelf(b)
    local map=T.ids("pins")
    local all=T.localbooks(b)
    local rows={{"Pin a book",function()
        local available={}
        for _,v in ipairs(all)do if not map[T.id(v)]then available[#available+1]=v end end
        T.list(b,"Pin a local reference",available,function(book)if T.toggle("pins",T.id(book))then T.shelf(b)end end)
    end}}
    for _,v in ipairs(all)do
        local book=v
        if map[T.id(book)] then rows[#rows+1]={T.clean(book.title),function()
            T.menu(b,T.clean(book.title),{{"Resume",function()T.open(b,book)end},
                {"Unpin",function()if T.toggle("pins",T.id(book))then T.shelf(b)end end}})
        end}end
    end
    T.menu(b,"Pinned references",rows)
end
local modefile=T.cfg.."gesture.txt"
T.gesture=read(modefile,8)=="on"
function T.hit(r,event)
    if not T.gesture or not r.document or not T.live() or UI:getTopmostVisibleWidget()~=r then return false end
    local g=event.handler=="onGesture" and event.args and event.args[1]
    if not g or g.ges~="two_finger_swipe" or g.direction~="north" or not g.pos then return false end
    local y=g.pos.y/Device.screen:getHeight()
    if y<0.30 or y>0.63 then return false end
    if not pcall(T.previous,r)then P.note("Previous document unavailable.")end
    return true
end
function T.enabled(k)return not T.off[k]end
T.off={}
for name in (read(T.cfg.."components.txt",128) or ""):gmatch("%a+")do T.off[name]=true end

local covers
local mapPath=T.cfg.."covers.txt"
function T.coverValid(p)
    return type(p)=="string" and p:sub(1,#P.home+1)==P.home.."/" and not p:find("[%c\\]") and not p:find("/%.%./")
      and (p:lower():match("%.jpe?g$") or p:lower():match("%.png$")) and T.file(p)
      and (fs.attributes(p,"size") or math.huge)<=12582912
end
function T.cover(book)
    if not book or not T.enabled("organize")then return end
    if not covers then
        covers={}
        for id,path in (read(mapPath) or ""):gmatch("(%x+)\t([^\r\n]+)")do covers[id]=path end
    end
    if not next(covers)then return end
    local path=covers[T.id(book)]
    if T.coverValid(path)then return path end
end
function T.setCover(book,path)
    T.cover(book)
    if path and not T.coverValid(path)then return P.note("Unavailable image.")end
    local rows={}
    for k,p in pairs(covers)do if k~=T.id(book)then rows[#rows+1]=k.."\t"..p end end
    if path then rows[#rows+1]=T.id(book).."\t"..path end
    local raw=table.concat(rows,"\n").."\n"
    if #raw>262144 or not T.write(mapPath,raw,true)then return P.note("Could not save cover selection.")end
    covers=nil;P.note("Display cover updated. Reopen Unified library to see it.")
end

function T.main(b)
    local rows={}
    local function add(s,f)rows[#rows+1]={s,f}end
    if T.enabled("study")then
        add("Pinned references",function()T.shelf(b)end)
        add("Annotations and Markdown",function()T.fetch("notes").menu(b)end)
        add("Equation and figure bookmarks",function()T.fetch("figures").menu(b)end)
        add("PDF presets",function()T.fetch("figures").pdf(b)end)
        add("Previous document",function()
            local r=T.reader()
            if not r or b then return P.note("Use the Asterism menu inside a book.")end
            T.previous(r)
        end)
        add("Previous gesture · "..(T.gesture and "on" or "off"),function()
            T.confirm(b,T.gesture and "Disable previous gesture?" or "Two fingers up from mid-screen?",function()
                if T.write(modefile,T.gesture and "off" or "on",true) then T.gesture=not T.gesture;T.main(b)else P.note("Could not save.")end
            end)
        end)
    end
    if T.enabled("organize")then add("Library organizer",function()T.fetch("organize").menu(b)end)end
    if T.enabled("exchange")then add("Offline exchange",function()T.fetch("exchange").menu(b)end)end
    add("Battery and components",function()
        T.text("Asterism 1.9 · offline", "Study tools · "..(T.enabled("study") and "on" or "off").."\nOrganizer · "..(T.enabled("organize") and "on" or "off").."\nExchange · "..(T.enabled("exchange") and "on" or "off").."\n\nNo new wake alarms or periodic jobs. Scans and edition checks respect the configured charge threshold. A foreground scan stops when dismissed or suspended. Automatic updates and online sync remain off in these tools.\n\nUse the desktop installer for module selection, integrity checks and rollback.")
    end)
    T.menu(b,"Study and library",rows)
end
return T
