-- Asterism 1.9.0 optional cover cache, revision 11. Retain downloaded covers.
local P=package.loaded.asterism
if not (P and P.active and P.study and P.on) then return end
local fs=require("libs/libkoreader-lfs")
local root=P.root.."/cache/"
local dir=root.."asterism/grid10/"
local cweb,thumbs=root.."aleph/cweb/",root.."aleph/thumbs/"
local home=P.home.."/CWA/"
local md5=require("ffi/sha2").md5
local function enabled()return P.on("library")end
local function ours(path)return type(path)=="string" and path:sub(1,#home)==home end
local function valid(id)
    return type(id)=="string" and #id==36 and id:match("^[%x%-]+$") and id:lower()
end
local function token(path,modified,size)
    if ours(path) and modified and size then return md5(path..":"..modified..":"..size)end
end
local function install()
    local Browser=require("aleph_browser")
    local Local=require("aleph_local")
    local CW=require("aleph_cweb")
    local B=require("aleph_board_ui")
    local prepare,original,display=Browser.prepareCover,CW.coverFile,Browser.thumbnailDisplay
    local cached,quick,cover,close,extract=Local.cachedCover,Local.coverQuick,Local.cover,Local.coverOnClose,Local.extractCover
    local draw,download=B.cover,CW.download
    if Browser.asterism_local_covers or not (prepare and original and display and cached and draw and download) then return end
    local ids,files,byKey,failed={},{},{},{}
    local loaded=false
    local function present(path,bytes)
        if not path or failed[path] then return false end
        local n=fs.attributes(path,"size")
        return n and n>32 and (not bytes or n==bytes)
    end
    local function bind(id,img,key,n)
        local row=ids[id] or {id=id}
        ids[id]=row
        if img and img:match("^%x+%.img$") then row.catalog=cweb..img;files[row.catalog]=row end
        if n then
            row.seed=key
            row.small=dir..id:sub(1,2).."/"..id..".jpg";row.n=n
            files[row.small]=row
        end
        if key and #key==32 and key:match("^%x+$")then byKey[key]=row end
        return row
    end
    local function load()
        if loaded then return end
        loaded=true
        local text=P.study.read(dir.."index.tsv",524288) or ""
        for line in text:gmatch("[^\r\n]+")do
            local id,img,key,n=line:match("^([%x%-]+)\t([%x%-%.img]+)\t([%x%-]+)\t(%d+)$")
            if valid(id) then bind(id,img,key,tonumber(n))end
        end
    end
    local function small(row)
        if row and present(row.small,row.n)then return row.small end
    end
    local function linked(key)
        load()
        if not key then return end
        if byKey[key]~=nil then return byKey[key] or nil end
        local text=P.study.read(dir.."imports/"..key..".txt",96) or ""
        local id,img=text:match("^([%x%-]+)\t([%x%-%.img]+)$")
        if valid(id) then return bind(id,img,key) end
        byKey[key]=false
    end
    -- Keep the original image bytes outside both disposable caches.
    local function retain(path,source)
        local docs=require("docsettings")
        if docs:findCustomCoverFile(path) then return true end
        local data=P.study.read(source,8388608)
        if not data then return end
        local ext
        if data:sub(1,2)=="\255\216" and data:sub(-2)=="\255\217" then ext="jpg"
        elseif data:sub(1,8)=="\137PNG\r\n\26\n" then ext="png"
        elseif data:sub(1,4)=="RIFF" and data:sub(9,12)=="WEBP" then ext="webp"
        elseif data:sub(1,4)=="GIF8" then ext="gif"
        else return end
        local image=require("ui/renderimage"):renderImageData(data,#data,false,64,64)
        if not image then return end
        image:free()
        local side=docs:getSidecarDir(path,"doc")
        if side and side~="" and P.study.dir(side) and not docs:findCustomCoverFile(path) then
            return P.study.write(side.."/cover."..ext,data,false)
        end
    end
    local function scope()return CW.rootURL(),CW.config().user end
    local entries=setmetatable({},{__mode="kv"})
    local function remember(path,id,file,url,user)
        local server,owner=scope()
        if server~=url or owner~=user then return end
        local a=fs.attributes(path)
        if not a or a.mode~="file" or a.size<=0 then return end
        load()
        local entry=entries[file]
        if not entry or valid(entry.uuid)~=id then
            entry=nil
            for _,e in ipairs(require("aleph_cweb_library").entries() or {})do
                if valid(e.uuid)==id then entry=e;break end
            end
        end
        local function attempt(left)
            local now,account=scope()
            if not enabled() or now~=url or account~=user then return end
            local cur=fs.attributes(path)
            if not cur or cur.size~=a.size or math.floor(cur.modification/2)~=math.floor(a.modification/2) then return end
            local source=entry and original(entry)
            local row=ids[id]
            if source then row=bind(id,source:match("(%x+%.img)$")) end
            if row then
                local sub=dir.."imports"
                local img=row.catalog and row.catalog:match("(%x+%.img)$") or "-"
                local function link(stamp)
                    local key=token(path,stamp,a.size)
                    byKey[key]=row
                    if P.study.dir(sub) then P.study.write(sub.."/"..key..".txt",id.."\t"..img,true) end
                end
                -- FAT drops the low second on remount. Keep both exact keys.
                link(a.modification)
                if a.modification%2==1 then link(a.modification-1) end
            end
            source=CW.coverFile(entry or {uuid=id})
            if source then
                if not retain(path,source) then require("logger").warn("Asterism: cover could not be retained") end
                return
            end
            if require("docsettings"):findCustomCoverFile(path) then return end
            if left<=0 or not entry or not entry.thumb or not CW.online() then return end
            -- Aleph serializes cover jobs. Recheck its cache while another batch is busy.
            local function retry(done)
                if not pcall(attempt,done and 0 or left-1) then require("logger").warn("Asterism: cover retry failed") end
            end
            if not CW.covers({entry},function()retry(true)end,true) and CW.coversBusy() then
                require("ui/uimanager"):scheduleIn(2,retry)
            end
        end
        attempt(61)
    end
    function CW.download(file,path,cb,expect)
        local id=valid(expect and expect.uuid)
        if not (enabled() and id and ours(path))then return download(file,path,cb,expect)end
        local url,user=scope()
        return download(file,path,function(ok,why,code)
            if ok and why~="unchecked" and why~="already" and enabled() then
                if not pcall(remember,path,id,file,url,user) then
                    require("logger").warn("Asterism: cover retention failed")
                end
            end
            return cb(ok,why,code)
        end,expect)
    end
    local function catalog(row)
        if not row then return end
        if present(row.catalog)then return row.catalog end
        local localfile=root.."asterism/catalog/"..row.id..".png"
        if present(localfile)then files[localfile]=row;return localfile end
        return small(row)
    end
    function CW.coverFile(e)
        if e and valid(e.uuid) then
            for _,file in ipairs(e.files or {})do entries[file]=e end
        end
        local path=original(e)
        if not enabled()then return path end
        if path and not failed[path]then return path end
        local id=valid(e and e.uuid)
        if id then load();return catalog(ids[id] or {id=id})end
    end
    local function handles(b)
        return b and not b.cw and not b.kindle and not b.webdav and ours(b.path) and enabled()
    end
    local function resolve(b)
        local known=b.cover_path
        local row=linked(token(b.path,b.modified,b.size))
        if known and known:sub(1,#thumbs)~=thumbs and known:sub(1,#dir)~=dir
            and known:sub(1,#cweb)~=cweb and present(known) then return known end
        if not known then
            local ok,file=pcall(function()return require("docsettings"):findCustomCoverFile(b.path)end)
            if ok and present(file) then return file end
        end
        if b.modified and b.size then
            local prefix=b.path..":"..b.modified..":"..b.size..":"
            local screen=require("device").screen
            local function height(n)return math.max(360,math.min(720,math.floor(n*.4)))end
            for _,h in ipairs{height(screen:getHeight()),height(screen:getWidth())}do
                local path=thumbs..md5(prefix..h)..".png"
                if present(path)then
                    if row then files[path]=row end
                    return path
                end
            end
        end
        return catalog(row)
    end
    local function lookup(b)
        local ok,path=pcall(resolve,b)
        if ok then return path end
    end
    function Local.cachedCover(b)
        if handles(b)then return lookup(b)end
        return cached(b)
    end
    function Local:coverQuick(b)
        if not handles(b)then return quick(self,b)end
        local path=lookup(b)
        if path then b.cover_path=path end
        return path
    end
    function Local:cover(b)
        if handles(b)then return lookup(b)end
        return cover(self,b)
    end
    function Local.coverOnClose(ui)
        if enabled() and ours(ui and ui.document and ui.document.file)then return false end
        return close(ui)
    end
    function Local.extractCover(path,...)
        if enabled() and ours(path)then return false end
        return extract(path,...)
    end
    -- Fast path for verified local rows. Do not stat either the book or the
    -- images on each grid turn. BoardUI decodes on paint and caches by size.
    local memo=setmetatable({},{__mode="k"})
    local function displayPath(b)
        local screen=require("device").screen
        local height=math.max(360,math.min(720,math.floor(screen:getHeight()*.4)))
        local prev=memo[b]
        if prev and prev.height==height and prev.path==b.path and prev.size==b.size and prev.modified==b.modified
           and (not b.cover_path or b.cover_path==prev.full) and not failed[prev.full] then
            return prev.full
        end
        local key=token(b.path,b.modified,b.size)
        local row=linked(key)
        local path=b.cover_path
        if row and row.small and not failed[row.small] then
            if path and path:sub(1,#thumbs)~=thumbs and path:sub(1,#dir)~=dir and path:sub(1,#cweb)~=cweb then
                return lookup(b)
            end
            if not path then
                local ok,custom=pcall(function()return require("docsettings"):findCustomCoverFile(b.path)end)
                if ok and present(custom)then return custom end
            end
            -- An existing catalog fallback is also a valid larger source for a
            -- fresh download which has no native PNG. Older aliases are ignored.
            local full=row.catalog or row.small
            if row.seed==key then
                full=thumbs..md5(b.path..":"..b.modified..":"..b.size..":"..height)..".png"
            end
            if not failed[full] then
                files[full]=row
                memo[b]={height=height,path=b.path,size=b.size,modified=b.modified,full=full}
                return full
            end
        end
        return lookup(b)
    end
    local function localBook(self,book)
        if not book or book.cw or book.kindle or book.webdav then return end
        local b=self.by_id and self.by_id[book.id] or book
        if handles(b)then return b end
    end
    local misses=setmetatable({},{__mode="k"})
    local function restore(book)
        if book and misses[book]then book.cover_checked=nil;misses[book]=nil end
    end
    function Browser:prepareCover(book,prefetch)
        local b=localBook(self,book)
        if not b then
            restore(book)
            if book and self.by_id then restore(self.by_id[book.id])end
            return prepare(self,book,prefetch)
        end
        -- Never queue local extraction, even for the next page or on a miss.
        if not prefetch then
            local path=displayPath(b)
            b.cover_path=path;book.cover_path=path
            if path then
                restore(b);restore(book)
            else
                if not book.cover_checked then misses[book]=true end
                if not b.cover_checked then misses[b]=true end
                book.cover_checked=true;b.cover_checked=true
            end
        end
        return book
    end
    function Browser:thumbnailDisplay(book)
        local b=localBook(self,book)
        if b then
            local path=displayPath(b)
            return path,path and "ready" or "missing"
        end
        return display(self,book)
    end
    local function compact(path)
        if not path then return end
        load()
        return small(files[path])
    end
    function B.cover(book,w,h,o)
        if not (o and o.path and enabled())then return draw(book,w,h,o)end
        load()
        local full=o.path
        local row=files[full]
        if not row then return draw(book,w,h,o)end
        local tiny=row.small
        local path=full
        if tiny and not failed[tiny] and (o.plate or (w<=340 and h<=340)) then path=tiny end
        local args={}
        for k,v in pairs(o)do args[k]=v end
        args.path=path
        local widget=draw(book,w,h,args)
        local paint=widget.paintTo
        if paint and B.coverFailed then
            function widget:paintTo(bb,x,y)
                paint(self,bb,x,y)
                if not B.coverFailed(self.path)then return end
                -- Same-frame fallback. A corrupted compact image must not
                -- become an empty tile or trigger document extraction.
                failed[self.path]=true
                local alt=present(full) and full or nil
                if not alt and handles(book) then alt=lookup(book)end
                alt=alt or catalog(row)
                if alt then
                    self.path=alt
                    paint(self,bb,x,y)
                    if not B.coverFailed(alt)then return end
                    failed[alt]=true
                end
                local title=draw(book,w,h,{})
                title:paintTo(bb,x,y)
            end
        end
        return widget
    end
    if P.sky and P.sky.recents then
        local old=P.sky.recents
        function P.sky.recents(r)
            local list=old(r)
            if enabled()then
                for _,item in ipairs(list)do
                    if item.thumb and item.thumb:sub(1,#thumbs)==thumbs and not files[item.thumb]then
                        local a=fs.attributes(item.path)
                        local row=a and linked(token(item.path,a.modification,a.size))
                        if row then files[item.thumb]=row end
                    end
                    item.thumb=compact(item.thumb) or item.thumb
                end
            end
            return list
        end
    end
    Browser.asterism_local_covers=true
end
require("userpatch").registerPatchPluginFunc("aleph",function()
    if not pcall(install)then require("logger").warn("Asterism compact covers unavailable")end
end)
