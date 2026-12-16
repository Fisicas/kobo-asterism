-- E-ink galleries and reader shortcuts. Decode only the visible page.
local P=assert(package.loaded.asterism)
local S=assert(P.sky)
local fs=require("libs/libkoreader-lfs")
local ui=require("ui/uimanager")
local screen=require("device").screen
local floor=math.floor
local function file(p)return p and fs.attributes(p,"mode")=="file" end
local function size(n)return ("%.1f MiB"):format(n/1048576)end
local function text(t,w,pt)
    return require("ui/widget/textwidget"):new{text=t,max_width=w,face=require("ui/font"):getFace("smallinfofont",pt)}
end
local function box(w,h,child)
    return require("ui/widget/container/centercontainer"):new{dimen=require("ui/geometry"):new{w=w,h=h},child}
end
local function cards(items,cols,height,action)
    local row,widgets,hits=nil,{},{}
    local w=floor(math.min(screen:getWidth(),screen:getHeight())*.81/cols)
    local BB=require("ffi/blitbuffer")
    for i,e in ipairs(items)do
        if (i-1)%cols==0 then
            row=require("ui/widget/horizontalgroup"):new{not_focusable=true}
            widgets[#widgets+1]=row
        end
        local path=e.thumb or (not e.book and e.path)
        local pic
        if path and file(path) then
            local bb
            if path:match("%.img$")then
                local ok,img=pcall(function()return require("ui/renderimage"):renderImageFile(path,false)end)
                if ok then bb=img end
                path=nil
            end
            if path or bb then
                pic=require("ui/widget/imagewidget"):new{file=path,image=bb,image_disposable=true,file_do_cache=false,alpha=true,
                    width=w-18,height=height,scale_factor=0}
            end
        end
        local group=require("ui/widget/verticalgroup"):new{align="center",
            box(w-8,height,pic or text("Book",w-16,16)),
            text(e.name,w-18,15)}
        if e.pos then group[#group+1]=text(e.pos,w-18,14) end
        local frame=require("ui/widget/container/framecontainer"):new{bordersize=1,margin=1,padding=2,color=BB.COLOR_GRAY,group}
        row[#row+1]=frame
        hits[i]={frame=frame,item=e}
    end
    local function hit(ges)
        if not ges or ges.ges~="tap" or not ges.pos then return end
        local x,y=ges.pos.x,ges.pos.y
        for _,h in ipairs(hits)do
            local d=h.frame.dimen
            if d and d.x and x>=d.x and x<d.x+d.w and y>=d.y and y<d.y+d.h then
                action(h.item)
                return true
            end
        end
    end
    return widgets,hit
end
local function view(list,i)
    local e=list[i]
    if not e or not file(e.path) then return P.note("Image unavailable.") end
    local v=require("ui/widget/imageviewer"):new{file=e.path,modal=true,fullscreen=true,
        with_title_bar=true,title_text=i.."/"..#list.."  "..e.name,buttons_visible=true}
    local old=v.onSwipe
    function v:onSwipe(arg,g)
        if self._scale_to_fit and (g.direction=="east" or g.direction=="west") then
            local j=i+(g.direction=="west" and 1 or -1)
            if list[j] then self:onClose();ui:nextTick(function()view(list,j)end)end
            return true
        end
        return old(self,arg,g)
    end
    ui:show(v)
end
local function details(e)
    local ok,img=pcall(function()return require("ui/renderimage"):renderImageFile(e.path,false)end)
    local dims="Dimensions unavailable"
    if ok and img then
        dims=img:getWidth().." × "..img:getHeight().." px"
        img:free()
    end
    P.note(e.name.."\n"..dims.." · "..size(fs.attributes(e.path,"size") or 0).."\n"..os.date("%Y-%m-%d  %H:%M",e.changed))
end
function S.gallery(b,list,page,sky)
    if #list==0 then return P.note("No images in this collection.")end
    local count=6
    local pages=math.ceil(#list/count)
    page=math.max(1,math.min(pages,page))
    local dialog,items={},{}
    for i=(page-1)*count+1,math.min(page*count,#list)do
        items[#items+1]=list[i]
    end
    local function again()S.gallery(b,list,page,sky)end
    local function move(j)
        if j<1 or j>pages then return end
        ui:close(dialog);ui:nextTick(function()S.gallery(b,list,j,sky)end)
    end
    local function open(e)
        local idx
        for i,v in ipairs(list)do if e==v then idx=i;break end end
        local function show()view(list,idx)end
        if sky then
            ui:close(dialog)
            S.actions(b,e,function()again();show()end,again)
        else
            P.menu(b,e.name,{{"Open · swipe to browse",show},{"Image details",function()details(e)end},{"Cancel",function()end}})
        end
    end
    local widgets,hit=cards(items,3,floor(screen:getHeight()*.20),open)
    dialog=require("ui/widget/buttondialog"):new{title=(sky and "Sky" or "Screenshots").."   "..page.." / "..pages,
        _added_widgets=widgets,width_factor=.96,buttons={{
          {text="Previous",enabled=page>1,callback=function()move(page-1)end},
          {text="Close",callback=function()ui:close(dialog)end},
          {text="Next",enabled=page<pages,callback=function()move(page+1)end}}}}
    local old=dialog.handleEvent
    function dialog:handleEvent(event)
        local g=event.handler=="onGesture" and event.args and event.args[1]
        if hit(g) then return true end
        if g and g.ges=="swipe" and (g.direction=="west" or g.direction=="east") then
            move(page+(g.direction=="west" and 1 or -1));return true
        end
        return old(self,event)
    end
    ui:show(dialog)
end
function S.sort(a,mode)
    table.sort(a,function(x,y)
        if (x.folder~=nil)~=(y.folder~=nil)then return x.folder~=nil end
        if mode=="date" and x.changed~=y.changed then return x.changed>y.changed end
        if mode=="size" and x.bytes~=y.bytes then return x.bytes>y.bytes end
        if mode=="format" then
            local f,g=x.text:lower():match("%.([^%.]+)$") or "",y.text:lower():match("%.([^%.]+)$") or ""
            if f~=g then return f<g end
        end
        return x.text:lower()<y.text:lower()
    end)
end
function S.shots(b)
    local dir=P.home.."/Screenshots"
    local a={}
    if fs.attributes(dir,"mode")=="directory" then
        for n in fs.dir(dir) do
            local p=dir.."/"..n
            if n:lower():match("%.png$") and file(p) then
                local attr=fs.attributes(p)
                a[#a+1]={name=n,text=n,path=p,bytes=attr.size,changed=attr.modification}
            end
        end
    end
    S.sort(a,S.v.sort=="default" and "date" or S.v.sort)
    S.gallery(b,a,1,false)
end
function S.files(b)
    local function again()S.files(b) end
    local function folder(n)return function()
        local dir=P.home.."/"..n
        if fs.attributes(dir,"mode")~="directory" then return P.note(n.." folder unavailable.") end
        P.browse(b,dir)
    end end
    P.menu(b,"Files and screenshots",{
        {"Screenshot gallery",function()S.shots(b)end},
        {"Screenshot files",function()P.browse(b)end},
        {"Books",folder("CWA")},{"Wallpapers",folder("Wallpapers")},
        {"Device storage",function()P.browse(b,P.home)end},
        S.choice(b,"sort","Sort files",again),S.choice(b,"notice","Capture notice · seconds",again)})
end
local links
local function thumb(book,lib)
    if P.study then
        local custom=P.study.cover(book)
        if custom then return custom end
    end
    if file(book.cover_path) then return book.cover_path end
    if lib.cachedCover then
        local p=lib.cachedCover(book)
        if file(p)then return p end
    end
    if lib.thumbHeights and book.modified and book.size then
        for _,h in ipairs(lib.thumbHeights())do
            local key=require("ffi/sha2").md5(book.path..":"..book.modified..":"..book.size..":"..h)
            local p=P.root.."/cache/aleph/thumbs/"..key..".png"
            if file(p) then return p end
        end
    end
    if lib.thumbTarget then
        local p=lib.thumbTarget(book.path)
        if file(p)then return p end
    end
    if not links then
        links={}
        local f=io.open(P.dir.."asterism-links.tsv","rb")
        if f then
            for line in f:lines() do
                local len,cover,name=line:match("^[%x%-]+\t(%d+)\t%x+\t(%x+%.img)\t([^/\\\t\r\n]+)")
                if cover then links[P.home.."/CWA/"..name]={cover,tonumber(len)} end
            end
            f:close()
        end
    end
    local c=links[book.path]
    if c and c[2]==fs.attributes(book.path,"size") then return P.root.."/cache/aleph/cweb/"..c[1] end
end
function S.recents(reader)
    local Local=require("aleph_local")
    local lib=Local.shared() or Local.new(G_reader_settings:readSetting("aleph",{}),reader)
    local books={}
    for _,v in ipairs(lib:visible(lib.books))do
        if v.path and not v.webdav and not v.kindle and v.path~=reader.document.file then books[v.path]=v end
    end
    local a={}
    for _,h in ipairs(require("readhistory").hist)do
        local book=books[h.file]
        if book and file(h.file)then
            books[h.file]=nil
            local pos=tonumber(book.progressPercentage)
            local label=pos and ("%.1f%%"):format(pos) or "Resume"
            local ok,p=pcall(function()
                -- DocSettings:open can prune a damaged sidecar. Read just two numeric
                -- fields as text and fall back to the index for a large/old sidecar.
                local side=require("docsettings"):findSidecarFile(h.file,true)
                if not side or (fs.attributes(side,"size") or 0)>1048576 then return end
                local f=io.open(side,"rb");if not f then return end
                local raw=f:read(1048576);f:close()
                if not raw then return end
                local pg=tonumber(raw:match('%["last_page"%]%s*=%s*(%d+)'))
                local pct=tonumber(raw:match('%["percent_finished"%]%s*=%s*([%d.eE%+%-]+)'))
                if pg and pg>0 and h.file:lower():match("%.pdf$") then return "p. "..pg end
                if pct and pct>=0 and pct<=1 then return ("%.1f%%"):format(100*pct) end
            end)
            local found,path=pcall(thumb,book,Local)
            a[#a+1]={path=h.file,name=book.title or h.file:match("[^/]+$"),pos=ok and p or label,book=true,thumb=found and path}
            if #a==3 then break end
        end
    end
    return a
end
function S.strip(reader,close)
    if not reader or not reader.document or S.v.refs~="on" then return end
    local list=S.recents(reader)
    if #list==0 then return end
    return cards(list,3,floor(math.min(screen:getWidth(),screen:getHeight())*.125),function(e)
        if not file(e.path) then return P.note("Book no longer on device.")end
        if not close()then return end
        ui:tickAfterNext(function()
            if ui:getTopmostVisibleWidget()~=reader or reader.tearing_down or not reader.document or
               not file(e.path) or require("device").screen_saver_mode then return end
            reader:switchDocument(e.path)
        end)
    end)
end
-- Preview the real bar and caption builders without a power transition.
local function allowed(reader)
    if not reader or not reader.document or not reader.doc_settings then return false end
    local ds=reader.doc_settings
    if ds:isTrue("exclude_screensaver") then return false end
    local status=ds:readSetting("summary",{}).status
    if (status=="complete" or status=="read") and G_reader_settings:isTrue("screensaver_exclude_finished_books") then return false end
    if (status=="abandoned" or status=="on_hold") and G_reader_settings:isTrue("screensaver_exclude_on_hold_books") then return false end
    return true
end
function S.extra(reader)
    if S.v.progress=="off" and S.v.booktitle=="off" then return "" end
    if not allowed(reader) then return "" end
    local parts={}
    if S.v.progress=="on" then
        local pages=reader.document:getPageCount()
        local pg=reader:getCurrentPage()
        if pages and pg and pages>0 then parts[#parts+1]=("p. %d / %d"):format(pg,pages) end
    end
    if S.v.booktitle=="on" then
        local title=(reader.doc_props or {}).title or reader.document.file:match("[^/]+$")
        if title then parts[#parts+1]=title:gsub("[%c]"," ") end
    end
    return table.concat(parts," · ")
end
function S.preview()
    if not P.on("sleep") or P.v.sleep=="stock" then return P.note("Preview requires the Asterism sleep screen.")end
    local w,h=screen:getWidth(),screen:getHeight()
    local reader=(package.loaded["apps/reader/readerui"] or {}).instance
    local manager=(package.loaded["apps/filemanager/filemanager"] or {}).instance
    local current=reader or manager
    local photo,title,roman=P.photo(P.day())
    if not P.on("astronomy") or (P.v.sky=="stock" and P.v.sleep=="match" and not S.custom()) then
        photo=P.root.."/screensaver-orion/Orion.png";title=nil
    end
    local bb
    if P.v.sleep=="custom" then
        for _,ext in ipairs{"png","jpg","jpeg"}do
            local f=P.home.."/Images/Asterism."..ext
            if file(f) and fs.attributes(f,"size")<=12*1048576 then photo=f;title=nil;break end
        end
    elseif P.v.sleep=="cover" and allowed(reader) then
        local ok,img=pcall(function()return reader.bookinfo:getCoverImage(reader.document,reader.document.file)end)
        if ok and img then bb=img;photo=nil;title=nil end
    end
    if not bb and not file(photo) then return P.note("Preview image unavailable.")end
    local image=require("ui/widget/imagewidget"):new{file=photo,file_do_cache=false,image=bb,image_disposable=true,
        width=w,height=h,alpha=true,scale_factor=G_reader_settings:isFalse("screensaver_stretch_images") and 0 or nil,
        stretch_limit_percentage=G_reader_settings:readSetting("screensaver_stretch_limit_percentage")}
    local show=P.v.clock=="on" or P.v.battery=="on" or S.extra(reader)~=""
    local group=image
    if show then
        local bar=require("ui/widget/container/custompositioncontainer"):new{widget=text("",w,15),
            vertical_position=1-G_reader_settings:readSetting("screensaver_message_vertical_position",50)/100,
            alpha=G_reader_settings:readSetting("screensaver_message_alpha",100)/100}
        group=require("ui/widget/overlapgroup"):new{dimen={w=w,h=h},image,bar}
        S.compact(group,{ui=current,prefix="",screensaver_type="random_image",show_message=true,preview=true})
    end
    if title and P.v.caption=="on" then
        group=S.label(group,{file=photo,title=title,alone=not show,custom=roman==false}) or group
    end
    local view=require("ui/widget/container/inputcontainer"):new{modal=true,covers_fullscreen=true,
        require("ui/widget/container/framecontainer"):new{group,margin=0,bordersize=0,padding=0,background=require("ffi/blitbuffer").COLOR_BLACK}}
    function view:handleEvent(event)
        if event.handler=="onGesture" or event.handler=="onKeyPress" then
            ui:close(self);ui:setDirty("all","full");return true
        end
        return require("ui/widget/container/inputcontainer").handleEvent(self,event)
    end
    ui:show(view);ui:setDirty(view,"full")
end
function S.sleep(b)
    local function again()S.sleep(b)end
    P.menu(b,"Sleep preview and details",{
        {"Preview · tap to return",function()ui:tickAfterNext(function()
            if not pcall(S.preview)then P.note("Preview unavailable. Check image and sleep settings.")end
        end)end},
        S.choice(b,"progress","Book position",again),S.choice(b,"booktitle","Book title",again),
        S.choice(b,"size","Caption size",again),S.choice(b,"position","Caption position",again),
        S.choice(b,"alpha","Caption opacity %",again),
        {"Privacy and preview",function()P.note("Title and page are visible on the sleeping screen only with an eligible open book. Preview a book cover from the reader. An unavailable image uses the sky fallback.")end}})
end
return S
