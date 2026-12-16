return function(T)
local P,fs,UI=T.P,T.fs,T.UI
local dev=require("device")
local screen=dev.screen
local F={}
local function send(r,event,...)
    r:handleEvent(require("ui/event"):new(event,...))
end
local function state(r)
    return {mode=r.zooming.zoom_mode,scroll=r.view.page_scroll,factor=r.zooming.kopt_zoom_factor or r.document.configurable.zoom_factor,
        range=r.document.configurable.zoom_range_number,trim=r.document.configurable.trim_page}
end
function F.apply(r,s)
    if not r or not r.paging or not r.zooming or not r.document.file:lower():match("%.pdf$")then return false end
    local c=r.document.configurable
    if c.text_wrap==1 then P.note("Turn off PDF reflow before using fixed-page presets.");return false end
    if s.scroll~=nil and r.view.page_scroll~=s.scroll then send(r,"SetScrollMode",s.scroll)end
    c.trim_page=s.trim or (s.mode:match("^page") and 3 or 1)
    if s.range then c.zoom_range_number=s.range end
    if s.factor then send(r,"SetZoomPan",{kopt_zoom_factor=s.factor,zoom_mode=r.zooming.zoom_mode},true)end
    r.zooming:setZoomMode(s.mode,true)
    r.zooming:setZoom()
    send(r,"RedrawCurrentPage")
    return true
end
function F.pdf(b)
    local book,r=T.current(b)
    if not r or not r.paging or not r.zooming or not book.path:lower():match("%.pdf$")then return P.note("Open a local PDF in the reader first.")end
    local opts={}
    for _,def in ipairs{
        {"Textbook · fit printed width","contentwidth"},
        {"Journal · two columns","columns",2},
        {"Scan · trim to content","content"},
        {"Full page · include margins","page"},
        {"Page width · include margins","pagewidth"}}do
        local label,mode,num=unpack(def)
        opts[#opts+1]={label,function()
            local before=state(r)
            if F.apply(r,{mode=mode,scroll=false,range=num,factor=num})then r.asterism_before_pdf=before end
        end}
    end
    opts[#opts+1]={"Rotate portrait / landscape",function()send(r,"SwapRotation")end}
    opts[#opts+1]={"Manual margins · KOReader",function()r.document.configurable.trim_page=0;send(r,"PageCrop","manual")end}
    if r.asterism_before_pdf then
        opts[#opts+1]={"Undo last preset",function()
            if F.apply(r,r.asterism_before_pdf)then r.asterism_before_pdf=nil end
        end}
    end
    T.menu(b,"PDF · current document",opts)
end
function F.rect(a,b,w,h)
    local function clamp(v,n)return math.min(n,math.max(0,math.floor(v)))end
    local x,y=clamp(math.min(a.x,b.x),w),clamp(math.min(a.y,b.y),h)
    local dx,dy=clamp(math.max(a.x,b.x),w)-x,clamp(math.max(a.y,b.y),h)-y
    if dx<20 or dy<20 then return end
    return x,y,dx,dy
end
local folder=T.home.."/Figures"
local function save(bb,book,pos,page,kind,x,y,w,h)
    if not T.dir(T.home) or not T.dir(folder)then return false end
    local base=folder.."/"..kind.."-"..os.date("%Y%m%d-%H%M%S")
    local path=base..".png"
    local tmp=path..".part"
    if fs.attributes(path)or fs.attributes(tmp)or fs.attributes(base..".txt")then return false end
    local clip=require("ffi/blitbuffer").new(w,h,bb:getType())
    local ok=pcall(function()
        clip:blitFrom(bb,0,0,x,y,w,h)
        if screen.night_mode then clip:invert() end
        clip:writePNG(tmp,dev:hasBGRFrameBuffer())
    end)
    clip:free()
    if not ok then return false end
    local raw=T.read(tmp,8388608)
    if not raw or raw:sub(1,8)~="\137PNG\r\n\26\n" or raw:sub(-8,-5)~="IEND" then return false end
    if not T.write(base..".txt",T.id(book).."\n"..T.clean(pos).."\n"..page.."\n"..T.clean(book.title).."\n") then return false end
    return os.rename(tmp,path)
end
function F.start(r,book,kind)
    if not T.live() or UI:getTopmostVisibleWidget()~=r or not r.document or r.document.file~=book.path then return P.note("Return to the reading page before clipping.")end
    if T.busy()then return P.note("Finish the current job first.")end
    local BB=require("ffi/blitbuffer")
    local w,h=screen:getWidth(),screen:getHeight()
    local pos,page=T.position(r),r:getCurrentPage()
    local source=screen.bb:copy()
    local base=require("ui/widget/container/inputcontainer")
    local dialog=base:new{modal=true,covers_fullscreen=true,dimen=require("ui/geometry"):new{x=0,y=0,w=w,h=h}}
    local first,last
    local function close()
        if source then source:free();source=nil;UI:close(dialog);UI:setDirty("all","full")end
    end
    local function redraw()UI:setDirty(dialog,"ui")end
    function dialog:paintTo(bb)
        if not source then return end
        bb:blitFrom(source,0,0,0,0,w,h)
        if first and last then
            local x,y,dx,dy=F.rect(first,last,w,h)
            if x then
                bb:paintBorder(x,y,dx,dy,5,BB.COLOR_WHITE)
                bb:paintBorder(x,y,dx,dy,3,BB.COLOR_BLACK)
            end
        elseif first then
            bb:paintRect(math.max(0,math.min(first.x-7,w-16)),math.max(0,math.min(first.y-7,h-16)),15,15,BB.COLOR_BLACK)
        end
    end
    function dialog:handleEvent(ev)
        local key=ev.handler
        if key=="onSuspend" or key=="onSetDimensions" or key=="onCloseDocument" or key=="onKeyPress" then close();return key=="onKeyPress" end
        if key~="onGesture"then return base.handleEvent(self,ev)end
        local g=ev.args[1]
        if not source or not T.live()then return true end
        if g.ges=="swipe" or g.ges=="hold" then close()
        elseif g.ges=="tap"then
            if not first then first={x=g.pos.x,y=g.pos.y};redraw()
            elseif not last then
                if F.rect(first,g.pos,w,h)then last={x=g.pos.x,y=g.pos.y}else first=nil end
                redraw()
            else
                local x,y,dx,dy=F.rect(first,last,w,h)
                if g.pos.x<x or g.pos.y<y or g.pos.x>x+dx or g.pos.y>y+dy then first,last=nil,nil;redraw()
                else
                    local ok,saved=pcall(save,source,book,pos,page,kind,x,y,dx,dy)
                    close()
                    P.note(ok and saved and "Saved in Study/Figures." or "Could not save crop. Check storage.")
                end
            end
        end
        return true
    end
    UI:show(dialog)
end
function F.browse(b)
    local map,opts={},{}
    for _,book in ipairs(T.localbooks(b))do map[T.id(book)]=book end
    if fs.attributes(folder,"mode")=="directory"then
        for n in fs.dir(folder)do
            local label=n:match("^(%a+%-%d+%-%d+)%.png$")
            if label then
                local path=folder.."/"..n
                local s=T.read(folder.."/"..label..".txt",8192) or ""
                local id,pos,page=s:match("^(%x+)\n([^\n]+)\n(%d+)\n")
                local book=map[id]
                if book then
                    opts[#opts+1]={label.." · p. "..page.." · "..T.clean(book.title),function()
                        T.menu(b,T.clean(book.title),{{"View crop",function()
                            UI:show(require("ui/widget/imageviewer"):new{file=path,modal=true,fullscreen=true,title_text=label})
                        end},{"Return to source",function()T.open(b,book,pos)end}})
                    end}
                end
            end
        end
    end
    table.sort(opts,function(x,y)return x[1]>y[1]end)
    T.menu(b,"Saved figures",opts)
end
function F.menu(b)
    local rows={{"Browse saved crops",function()F.browse(b)end}}
    for _,v in ipairs{"Equation","Figure"}do
        local kind=v
        rows[#rows+1]={"Clip "..kind:lower(),function()
            local book,r=T.current(b)
            if not r or b then return P.note("Open Asterism from the quick controls while reading.")end
            T.menu(b,"Tap two corners, then tap inside to save",{
                {"Start · swipe to cancel",function()UI:tickAfterNext(function()
                    if not pcall(F.start,r,book,kind)then P.note("Capture unavailable.")end
                end)end},
                {"Cancel",function()end}})
        end}
    end
    T.menu(b,"Equations and figures",rows)
end
return F
end
