local P=package.loaded.asterism
if P and not P.active then return end
-- Asterism for Aleph 1.5.0. Private state lives outside the patch directory.
local S = {}
local CW,CL = require("aleph_cweb"),require("aleph_cweb_library")
local File = require("aleph_file")
local UI,Device = require("ui/uimanager"),require("device")
local lfs = require("libs/libkoreader-lfs")
local MiB = 1048576
local A,scope,fingerprint,note,root
local function uuid(v)
    if type(v)=="string" and #v==36 and v:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then return v:lower() end
end
local function folder() return (CW.config().folder or ""):gsub("/+$","") end
local function active(key)
    return CW.configured() and not CW.bookorbit() and folder()~="" and key==scope(CW)
end
local function statePath(key)
    return root.."/settings/asterism-"..key..".lua"
end
local function read(key)
    local path=statePath(key)
    local t=File.read(path)
    if not t and not lfs.attributes(path,"mode") then
        return {version=2,key=key,folder=folder(),receipts={},shelves={}}
    end
    if t and t.version==2 and t.key==key and t.folder==folder()
      and type(t.receipts)=="table" and type(t.shelves)=="table" then return t end
end
local function save(t)
    return active(t.key) and folder()==t.folder and File.write(statePath(t.key),t)
end
local function basename(path)
    local parent,name=path:match("^(.*)/([^/\\%c]+)$")
    return parent==folder() and name or nil
end
local function embedded(path)
    if not path:lower():match("%.epub$") then return end
    local ok,id=pcall(function()
        return require("aleph_cloud_sync").parseOpfIds(require("aleph_pages").epubOpf(path))
    end)
    if ok then return uuid(id) end
end
local function proof(path,title,authors)
    local n=lfs.attributes(path,"size")
    local stamp=n and n>0 and fingerprint(path,n)
    if stamp then return {name=basename(path),size=n,stamp=stamp,title=title,authors=authors,receipt=true} end
end
local function completed(key,path,expect,why)
    local id=uuid(expect and expect.uuid)
    if not id or not active(key) or not basename(path) then return end
    local t=read(key)
    if not t then return end
    local rec=proof(path,expect.title,type(expect.author)=="table" and expect.author or expect.author and {expect.author} or {})
    if not rec then return end
    local cal=embedded(path)
    rec.review=why=="unchecked" or (cal and cal~=id) or nil
    t.receipts[id]=rec
    t.last_download=os.time()
    if not save(t) then note("Book saved. Could not save its library match.") end
end
local function hookDownload()
    if CW.asterism_receipts then return end
    local native=CW.download
    CW.download=function(file,path,cb,expect)
        local ok,key=pcall(scope,CW)
        return native(file,path,function(good,why,code)
            if good and ok and type(path)=="string" then pcall(completed,key,path,expect,why) end
            return cb(good,why,code)
        end,expect)
    end
    CW.asterism_receipts=true
end

-- Entries absent from the frozen ledger are reconciled without a network request.
function S.merge(key,links,books,cat)
    local t=read(key)
    if not t then return false end
    local used,known={},{}
    for _,e in ipairs(cat.books) do local id=uuid(e.uuid); if id then known[id]=true end end
    for id,r in pairs(links) do used[r.name:lower()]=id end
    for id,r in pairs(t.receipts) do
        if uuid(id) and type(r.name)=="string" and basename(folder().."/"..r.name)
            and type(r.size)=="number" and type(r.stamp)=="string" then
            local owner=used[r.name:lower()]
            if owner and owner~=id then
                links[owner].review=true
                r.review=true
            end
            local old=links[id]
            if old and old.name~=r.name and lfs.attributes(folder().."/"..old.name,"size") then
                old.review=true
            else
                if fingerprint(folder().."/"..r.name,r.size)~=r.stamp then r.review=true end
                r.cover=old and old.cover
                links[id]=r
            end
            used[r.name:lower()]=id
        end
    end
    -- For USB imports and interrupted callbacks trust only a unique Calibre ID.
    for _,b in ipairs(books) do
        local name=b.path and basename(b.path)
        if name and not used[name:lower()] and name:lower():match("%.epub$") then
            local id=embedded(b.path)
            if id and known[id] then
                if links[id] then links[id].review=true
                else
                    links[id]=proof(b.path,b.title,b.authors)
                    used[name:lower()]=id
                end
            end
        end
    end
    return true
end

-- Only the exact advertised OPDS resource is allowed inside each forked worker.
-- Aleph runs Job.start synchronously through runInSubProcess. Restore the parent
-- transport immediately, before handling another UI event.
local function guarded(url,launch,members)
    local http=require("aleph_https")
    local request,parse=http.request,CW.parse
    http.request=function(req,...)
        if req.url~=url and req.url~=url.."/" then return nil,403,{} end
        return request(req,...)
    end
    if members then
        CW.parse=function(xml,base)
            local feed=parse(xml,base)
            local _,n=xml:gsub("</[%w_%-:]*entry%s*>","")
            if n~=#feed.entries then feed.incomplete=true end
            return feed
        end
    end
    local ok,result=pcall(launch)
    http.request,CW.parse=request,parse
    if not ok then error("Worker unavailable") end
    return result
end
local function route(url)
    local base=CW.rootURL().."/"
    if type(url)=="string" and url:sub(1,#base)==base then return url:sub(#base+1) end
end
local function plain(url)
    local r=route(url) or ""
    return r:gsub("%?offset=%d+$",""):gsub("/$","")
end
local function count(t)
    local n=0
    for _ in pairs(t) do n=n+1 end
    return n
end
local function sorted(t)
    local keys={}
    for key in pairs(t) do keys[#keys+1]=key end
    table.sort(keys)
    return keys
end
local function usable(b,key)
    if P and P.v.offline=="on" then return false end
    if b.closed or b.asterism_asleep or Device.screen_saver_mode or not active(key) then return false end
    if CW.busy() or CW.coversBusy() or b.cweb_bulk or b.cover_fill or CL.state().syncing then return false end
    if require("aleph_mem").low() or require("aleph_job").heavyBusy() then return false end
    return CW.online()
end
local function power(t)
    local p=Device:getPowerDevice()
    return p and (p:isCharging() or p:isCharged() or (not t.charging and (not P or P.v.charging~="on") and (p:getCapacity() or 0)>=(P and tonumber(P.v.power) or 20)))
end
local function free()
    local u=require("util").diskUsage(folder())
    return u and u.available or 0
end
local function current(job)
    return job==S.job and active(job.key) and folder()==job.folder and not job.cancel
end
local function ready(job)
    if not current(job) or not usable(job.b,job.key) then return false end
    if job.auto then return job.b.mode=="home" and UI:getTopmostVisibleWidget()==job.b end
    return not job.page.closed
end
local function finish(job,msg)
    if S.job~=job then return end
    S.job=nil
    if not job.auto and not job.page.closed and not job.b.closed and not job.b.asterism_asleep and not Device.screen_saver_mode then
        job.done(msg)
    end
end
local function safe(job,fn)
    return function(...)
        if S.job~=job then return end
        if not current(job) then return finish(job,"Sync stopped.") end
        if not pcall(fn,...) then finish(job,"Sync interrupted. Check the connection and try again.") end
    end
end
-- No new request starts after suspend, account change, cancel or disconnect.
local function request(job,url,member,cb)
    if not ready(job) then return cb(nil,"Offline or busy") end
    guarded(url,function() return CW.fetch(url,safe(job,cb)) end,member)
end
local function crawl(job,url,kind,member,done)
    local seen,items={},{}
    local path=plain(url)
    local pages,n,total=0,0,nil
    local function page(link)
        if plain(link)~=path or seen[link] or pages>=80 then return done(nil,"Invalid pagination") end
        seen[link]=true
        pages=pages+1
        request(job,link,member,function(feed)
            if not feed or feed.incomplete or type(feed.entries)~="table" then return done(nil,"Incomplete feed") end
            if member and total and feed.total and total~=feed.total then return done(nil,"Feed changed") end
            total=feed.total or total
            local before=n
            for _,e in ipairs(feed.entries) do
                local id
                if member then
                    id=uuid(e.uuid)
                    if not id or items[id] then return done(nil,"Missing or repeated book ID") end
                    items[id]=e
                    n=n+1
                else
                    id=plain(e.nav):match("^"..kind.."/(%d+)$")
                    if not id then return done(nil,"Untrusted shelf link") end
                    local k=kind.."/"..id
                    if not items[k] then items[k]={name=e.title,url=e.nav};n=n+1 end
                end
                if n>5000 then return done(nil,"Shelf limit reached") end
            end
            if pages>1 and before==n then
                if not member and n>0 then return done(items,"Repeated index") end
                return done(nil,"Empty continuation")
            end
            if feed.next then return page(feed.next) end
            if member and total and total~=n then return done(nil,"Count changed") end
            done(items)
        end)
    end
    page(url)
end
local function discover(job,done)
    request(job,CW.rootURL(),false,function(feed)
        if not feed then return done(nil,"Cannot read CWA index") end
        local urls,items={},{}
        for _,e in ipairs(feed.entries) do urls[plain(e.nav)]=e.nav end
        local warning
        local function visit(i)
            local kind=({"shelf","magicshelf"})[i]
            if not kind then return done(items,warning) end
            local url=urls[kind.."index"]
            if not url then warning="Index unavailable";return visit(i+1) end
            crawl(job,url,kind,false,function(list,why)
                warning=why or warning
                for k,r in pairs(list or {}) do items[k]=r end
                visit(i+1)
            end)
        end
        visit(1)
    end)
end

local function choose(e,row)
    if not row or row.review or row.link or row.book then return end
    for _,fmt in ipairs(row.entry.files or {}) do
        if fmt.ext and lfs.attributes(folder().."/"..CW.fileName(row.entry,fmt.ext),"mode") then return end
    end
    for _,ext in ipairs({"epub","pdf","djvu"}) do
        for _,f in ipairs(e.files or {}) do
            if f.ext==ext then
                local path=folder().."/"..CW.fileName(e,ext)
                local server=plain(f.href)
                if not server:match("^download/%d+/"..ext.."$") or not f.size or f.size<=0 or f.size>(P and tonumber(P.v.limit) or 50)*MiB
                  or lfs.attributes(path,"mode") or lfs.attributes(path..".part","mode") then return end
                for _,cached in ipairs(row.entry.files or {}) do
                    if cached.ext==ext and plain(cached.href)==server then return f end
                end
                return
            end
        end
    end
end
local function rowsByID(model)
    local rows={}
    for _,r in ipairs(model.rows) do rows[r.id]=r end
    return rows
end
local function reconcile(job,idx,k,members,why)
    local t=assert(read(job.key))
    local s=t.shelves[k] or {ids={},due={}}
    local info=idx and idx[k]
    if info then s.name=info.name end
    if not members or (not next(members) and next(s.ids)) then
        s.stale=why or "Unexpected empty shelf"
    else
        local ids,due={},{}
        for id,e in pairs(members) do
            ids[id]=true
            if s.auto and (s.due[id] or not s.ids[id]) then due[id]=true end
            -- Keep the acquisition fields only, especially on large Magic shelves.
            job.entries[id]={uuid=id,title=e.title,authors=e.authors,files=e.files}
        end
        s.ids,s.due,s.at,s.stale=ids,due,os.time(),nil
        job.fresh[k]=true
    end
    t.shelves[k]=s
    assert(save(t))
end
local function plan(job,t,model)
    local rows=rowsByID(model)
    local items,held,total,localN,unknown={},0,0,0,0
    local selected={}
    for key in pairs(job.fresh) do
        local s=t.shelves[key]
        for id in pairs(job.auto and s.due or s.ids) do selected[id]=true end
    end
    for _,id in ipairs(sorted(selected)) do
        local row,e=rows[id],job.entries[id]
        if row and row.book then
            localN=localN+1
            if job.auto then
                for _,s in pairs(t.shelves) do s.due[id]=nil end
            end
        else
            local f=choose(e,row)
            if f then
                items[id]={ext=f.ext,size=f.size,href=f.href,title=e.title}
                total=total+f.size
            else
                held=held+1
                if not row then unknown=unknown+1 end
            end
        end
    end
    if job.auto and localN>0 then assert(save(t)) end
    return {items=items,bytes=total,held=held,localN=localN,unknown=unknown}
end
local function eligible(t,id,fresh)
    for k in pairs(fresh) do
        local s=t.shelves[k]
        if s and s.auto and s.due[id] and not s.stale then return true end
    end
end
-- Manual book requests are account-local. Never persist a URL or continue on boot.
local function identity(f)
    return require("ffi/sha2").sha256(f.href)
end
local function entryFor(row)
    if not row or not uuid(row.id) then return end
    return choose(row.entry,row)
end
local function valid(row,q)
    local f=entryFor(row)
    if f and f.ext==q.ext and f.size==q.size and identity(f)==q.source then return f end
end
local function queueState(b)
    local model,msg=A.load(b)
    if not model or model.sync_error or model.partial then
        note(msg or "A complete local catalog and account match are required.")
        return
    end
    local t=read(model.scope)
    if not t then note("Account state unavailable.");return end
    t.queue=t.queue or {}
    return model,t
end
local function queued(job,id,why)
    if not job.manual then return end
    local t=assert(read(job.key))
    if t.queue and t.queue[id] then
        if why then t.queue[id].reason=why else t.queue[id]=nil end
        assert(save(t))
    end
end
local function status(t)
    local failed=0
    for _,q in pairs(t.queue or {}) do if q.reason then failed=failed+1 end end
    local j=S.job
    return ("Manual queue · %d · flagged %d"):format(count(t.queue or {}),failed)
        ..(j and (" · "..(j.progress or "checking")) or "")
end
if P then
    function P.queueStatus()
        if not CW.configured() then return "Catalog not configured" end
        local t=read(scope(CW))
        return t and status(t) or "Manual queue unavailable"
    end
end
local function run(job,review)
    local queue=sorted(review.items)
    local n,ok,failed,missing=0,0,0,0
    local step
    local function advance()
        UI:scheduleIn(0.25,safe(job,step))
    end
    step=function()
        n=n+1
        local id=queue[n]
        job.progress=math.min(n,#queue).."/"..#queue
        if not id then
            return finish(job,"Saved "..ok.." · held or failed "..failed.." · covers missing "..missing)
        end
        local t=assert(read(job.key))
        if not ready(job) or not power(t) or (not job.manual and t.paused) or CW.folder(job.b)~=job.folder then
            return finish(job,"Paused. Review again to resume. Saved "..ok..".")
        end
        local e,want=job.entries[id],review.items[id]
        local model=assert(A.load(job.b))
        local row=rowsByID(model)[id]
        local f=not model.sync_error and choose(e,row)
        if not f or f.href~=want.href or f.size~=want.size or f.ext~=want.ext or model.partial
          or (job.manual and (not t.queue or not t.queue[id] or not valid(row,t.queue[id])))
          or (job.auto and not eligible(t,id,job.fresh)) then
            if row and row.book then queued(job,id,nil) else queued(job,id,"Check match") end
            failed=failed+1
            return advance()
        end
        if free()<512*MiB+2*f.size+8*MiB then return finish(job,"Low storage. Saved "..ok..".") end
        local b={cw=e,title=e.title,authors=e.authors}
        if not job.auto then
            pcall(function() require("aleph_toast").show("Downloading "..n.." of "..#queue,{timeout=2}) end)
        end
        local function result(good,why)
            local state=assert(read(job.key))
            local rec=state.receipts[id]
            if not good or why=="already" or not rec or rec.review or b.path~=job.folder.."/"..rec.name then
                queued(job,id,why=="already" and "Check match" or "Retry")
                failed=failed+1
                return advance()
            end
            ok=ok+1
            if state.queue then state.queue[id]=nil end
            for _,s in pairs(state.shelves) do s.due[id]=nil end
            assert(save(state))
            local art=row.entry
            if CW.coverFile(art) then return advance() end
            if ready(job) and art.thumb and (plain(art.thumb):match("^cover/%d+$") or plain(art.thumb):match("^cover_%d+_%d+/%d+$")) then
                local started=guarded(art.thumb,function()
                    return CW.covers({art},safe(job,function()
                        if not CW.coverFile(art) then missing=missing+1 end
                        advance()
                    end))
                end)
                if started then return end
            end
            missing=missing+1
            advance()
        end
        guarded(f.href,function()
            return CL.download(job.b,b,f,"download",safe(job,result))
        end)
    end
    step()
end
local function matches(r,kind,query)
    if kind=="book" then return r.id==query end
    if kind=="series" then return r.series~="" and r.series==query end
    for _,a in ipairs(r.entry.authors or {}) do if a==query then return true end end
    return false
end
local function reviewGroup(b,page,kind,query,key)
    local model,t=queueState(b)
    if not model or key~=model.scope then return end
    local rows,bytes,localN,held,queuedN={},0,0,0,0
    local chosen={}
    for _,r in ipairs(A.select(model,{filter="all",sort="Series"})) do
        if matches(r,kind,query) then
            local f=entryFor(r)
            if r.book then localN=localN+1
            elseif t.queue[r.id] then queuedN=queuedN+1
            elseif not f then held=held+1
            else
                rows[#rows+1]=r
                chosen[r.id]={ext=f.ext,size=f.size,source=identity(f)}
                bytes=bytes+f.size
            end
        end
    end
    local function display()
        local choices={}
        local n=count(chosen)
        if n>0 then
            choices[1]={("Queue %d · %.1f MiB"):format(n,bytes/MiB),function()
                local state=read(key)
                if S.job or not state or not active(key) then return note("Busy or account changed. Reopen the preview.") end
                state.queue=state.queue or {}
                for id,q in pairs(chosen) do if not state.queue[id] then state.queue[id]=q end end
                if not save(state) then return note("Could not save queue.") end
                S.transfers(b,page)
            end}
        end
        choices[#choices+1]={("On Kobo %d · held %d · queued %d"):format(localN,held,queuedN),function()
            note(("Eligible files · %d\nEstimated free after selection · %.1f MiB\n\nExisting books stay on the reader. Held files require a catalog, format, size or match check."):format(n,(free()-bytes)/MiB))
        end}
        for _,row in ipairs(rows) do
            local r=row
            local f=entryFor(r)
            if f then
                local number=r.volume and ("#"..r.volume.."  ") or ""
                choices[#choices+1]={(chosen[r.id] and "✓ " or "○ ")..number..r.title.." · "..f.ext:upper()..(" %.1f MiB"):format(f.size/MiB),function()
                    if chosen[r.id] then chosen[r.id]=nil;bytes=bytes-f.size
                    else chosen[r.id]={ext=f.ext,size=f.size,source=identity(f)};bytes=bytes+f.size end
                    display()
                end}
            end
        end
        P.menu(b,kind=="book" and "Book preview" or query,choices)
    end
    display()
end
function S.actions(b,page,r)
    local key=scope(CW)
    local opts={}
    local function add(label,kind,query)
        opts[#opts+1]={label,function() reviewGroup(b,page,kind,query,key) end}
    end
    if not r.book then add("Preview this book","book",r.id) end
    if r.series~="" then add("Remaining series · "..r.series,"series",r.series) end
    for _,author in ipairs(r.entry.authors or {}) do
        if author~="" then add("Books by "..author,"author",author) end
    end
    if P.coverMenu then opts[#opts+1]={"Cover",function() P.coverMenu(b,r) end} end
    opts[#opts+1]={"Transfers",function() S.transfers(b,page) end}
    P.menu(b,r.title,opts)
end
local function groups(b,page,kind)
    local model=queueState(b)
    if not model then return end
    local list,opts={},{}
    for _,r in ipairs(model.rows) do
        local labels=kind=="series" and {r.series} or r.entry.authors or {}
        for _,s in ipairs(labels) do if s~="" then list[s]=true end end
    end
    for _,name in ipairs(sorted(list)) do
        local q=name
        opts[#opts+1]={q,function()reviewGroup(b,page,kind,q,model.scope)end}
    end
    if #opts==0 then return note("No matching catalog metadata.") end
    P.menu(b,kind=="series" and "Series" or "Authors",opts)
end
function S.transfers(b,page)
    if not P then return end
    if S.job then
        return P.menu(b,"Transfer · "..(S.job.progress or "checking"),{
            {"Stop after current request",function()if S.job then S.job.cancel=true end end},
            {"Refresh progress",function()S.transfers(b,page)end}})
    end
    local model,t=queueState(b)
    if not model then return end
    local key,by=model.scope,rowsByID(model)
    local preview,entries,bytes={}, {},0
    local cleanup=false
    for id,q in pairs(t.queue) do
        local row=by[id]
        local f=valid(row,q)
        if row and row.book then t.queue[id]=nil;cleanup=true
        elseif f then
            preview[id]={href=f.href,size=f.size,ext=f.ext}
            entries[id]=row.entry
            bytes=bytes+f.size
        end
    end
    if cleanup and not save(t) then return note("Could not save queue.") end
    local opts={}
    if next(preview) then
        opts[1]={("Review %d downloads · %.1f MiB"):format(count(preview),bytes/MiB),function()
            if P.v.offline=="on" then return note("Work offline is on. Queue retained.") end
            if free()<bytes+512*MiB then return note("Low space. Remove some queued items first.") end
            P.menu(b,("Est. free after · %.1f MiB"):format((free()-bytes)/MiB),{
                {"Confirm and start downloads",function()
                    if S.job or not active(key) then return note("Busy or account changed.") end
                    local job={b=b,page=page or b,key=key,folder=t.folder,manual=true,entries=entries,
                        done=function(msg)
                            if page and not page.closed and page.asterismReload then page:asterismReload() end
                            note(msg)
                        end}
                    S.job=job
                    safe(job,function()run(job,{items=preview})end)()
                end},{"Cancel",function()end}})
        end}
    end
    opts[#opts+1]={"Preview by author",function()groups(b,page,"author")end}
    opts[#opts+1]={"Preview remaining series",function()groups(b,page,"series")end}
    if page and page.asterismReload then
        opts[#opts+1]={"CWA shelves",function() S.menu(b,key,page,function(k,s)page:asterismReload(k,s)end) end}
    end
    for _,id in ipairs(sorted(t.queue)) do
        local uid=id
        local row=by[uid]
        local reason=not preview[uid] and "Held" or t.queue[uid].reason or "Queued"
        opts[#opts+1]={reason.." · "..(row and row.title or "Unavailable entry"),function()
            P.menu(b,"Manual queue",{
                {"Remove request · keep files",function()
                    local now=read(key)
                    if now and now.queue and not S.job then
                        now.queue[uid]=nil
                        if save(now) then return S.transfers(b,page) end
                    end
                    note("Could not change queue.")
                end},{"Back",function()S.transfers(b,page)end}})
        end}
    end
    P.menu(b,status(t),opts)
end
local function sync(ctx,which,approved,auto)
    if S.job then return note("A shelf check is running.") end
    local job={key=ctx.key,b=ctx.b,folder=folder(),page=ctx.page,auto=auto,entries={},fresh={},done=ctx.done}
    S.job=job
    safe(job,function()
        local t=assert(read(job.key))
        if t.paused or not ready(job) then return finish(job,"Offline, paused or busy. Cached shelves are still available.") end
        if auto then
            if not power(t) or (t.checked and os.time()-t.checked<1800) then return finish(job) end
            t.checked=os.time()
            assert(save(t))
        end
        if not auto then
            pcall(function() require("aleph_toast").show("Checking CWA shelves…",{timeout=2}) end)
        end
        discover(job,function(idx,warning)
            if not current(job) then return finish(job,"Account changed.") end
            local state=assert(read(job.key))
            local list={}
            for k,s in pairs(state.shelves) do
                if not idx or not idx[k] then s.stale="Shelf unavailable" end
                if which==k or (auto and s.auto) or (not which and s.follow) then list[k]=true end
            end
            for k,i in pairs(idx or {}) do
                local s=state.shelves[k] or {ids={},due={}}
                s.name=i.name
                state.shelves[k]=s
            end
            assert(save(state))
            local keys=sorted(list)
            local function nextShelf(i)
                local k=keys[i]
                if k then
                    if not idx or not idx[k] then return nextShelf(i+1) end
                    return crawl(job,idx[k].url,k:match("^%a+"),true,function(members,err)
                        reconcile(job,idx,k,members,err)
                        nextShelf(i+1)
                    end)
                end
                if not which and not auto then
                    S.job=nil
                    if not job.page.closed then return ctx.menu(warning) end
                    return
                end
                if not next(job.fresh) then return finish(job,"Shelf unavailable or incomplete. Kept the previous membership.") end
                local latest=assert(read(job.key))
                local model=assert(A.load(job.b))
                if model.sync_error or model.partial then return finish(job,"Incomplete catalog. Refresh it in Aleph first.") end
                local preview=plan(job,latest,model)
                if auto then
                    if count(preview.items)>10 or preview.bytes>200*MiB then
                        for key in pairs(job.fresh) do
                            local s=latest.shelves[key]
                            if next(s.due) then s.auto=false;s.due={};s.large=true end
                        end
                        assert(save(latest))
                        return finish(job)
                    end
                elseif not approved then
                    S.job=nil
                    if not job.page.closed then return ctx.preview(which,preview) end
                    return
                else
                    for id,was in pairs(approved) do
                        local now=preview.items[id]
                        if not now or was.ext~=now.ext or was.href~=now.href or was.size~=now.size then
                            return finish(job,"Selection changed. Review the shelf again.")
                        end
                    end
                    preview.items=approved
                end
                run(job,preview)
            end
            nextShelf(1)
        end)
    end)()
end

local function label(k,s)
    local prefix=k:match("^magic") and "Magic" or "Regular"
    return prefix.." · "..s.name..(s.stale and " · stale" or s.large and " · review batch"
        or s.auto and " · auto" or s.follow and " · following" or "")
end
local function short(bytes) return ("%.1f MiB"):format(bytes/MiB) end
function S.menu(b,key,page,refresh)
    local ctx={key=key,b=b,page=page}
    local function get()
        if not page.closed and active(key) then return read(key) end
    end
    function ctx.done(msg)
        if get() then refresh(); if msg then note(msg) end end
    end
    local function update(fn)
        local t=get()
        if not t then return end
        fn(t)
        if not save(t) then return note("Could not save shelf preferences.") end
        ctx.menu()
    end
    function ctx.preview(k,preview)
        local t=get()
        if not t then return end
        local s=t.shelves[k]
        local selected={}
        for id,item in pairs(preview.items) do selected[id]=item end
        local function show()
            local n,bytes=count(selected),0
            for _,f in pairs(selected) do bytes=bytes+f.size end
            local opts={{"View members · "..count(s.ids),function() refresh(k,s) end},
                {"On Kobo "..preview.localN.." · held "..preview.held,function()
                    note("Held for review · "..preview.held.."\nOutside visible catalog · "..preview.unknown..
                        "\n\nCheck the catalog, hidden titles, local matches, format and file size. No held files are downloaded.")
                end}}
            if next(preview.items) then
                opts[#opts+1]={"Select books · "..n.." of "..count(preview.items),function()
                    local choices={{"Done",show},{"Clear selection",function() selected={};show() end}}
                    for _,id in ipairs(sorted(preview.items)) do
                        local uid,item=id,preview.items[id]
                        choices[#choices+1]={(selected[uid] and "✓ " or "○ ")..item.title.." · "..short(item.size),function()
                            if selected[uid] then selected[uid]=nil else selected[uid]=item end
                            show()
                        end}
                    end
                    b:choices("Toggle a book",choices)
                end}
                if n>0 then
                    opts[#opts+1]={"Download "..n.." · "..short(bytes),function()
                        local left=free()-bytes
                        if left<520*MiB then return note("Insufficient free space.") end
                        b:choices("Estimated free after · "..short(left),{
                            {"Confirm "..n.." downloads",function() sync(ctx,k,selected) end},{"Back",show}})
                    end}
                end
            end
            if s.follow and not s.auto then
                opts[#opts+1]={"Automatically download future additions",function()
                    b:choices("Future additions only · already online",{
                        {"Enable for this shelf",function()
                            update(function(x)
                                local r=x.shelves[k]
                                if r.follow and r.at==s.at and not r.stale then r.auto=true;r.due={};r.large=nil end
                            end)
                        end},{"Keep manual review",show}})
                end}
            elseif not s.follow then
                opts[#opts+1]={"Follow · manual review",function()
                    update(function(x) x.shelves[k].follow=true end)
                end}
            end
            b:choices("Review · "..s.name,opts)
        end
        show()
    end
    local function details(k)
        local t=get()
        if not t then return end
        local s=t.shelves[k]
        local opts={}
        if not t.paused then opts[#opts+1]={"Review changes",function() sync(ctx,k) end} end
        if s.at then
            opts[#opts+1]={"View cached members · "..count(s.ids),function() refresh(k,s) end}
            opts[#opts+1]={"Checked "..os.date("%b %d %H:%M",s.at),function()
                note((s.stale or "Last complete snapshot").."\nPending additions · "..count(s.due)..
                    (s.large and "\nLarge change. Review before enabling auto again." or ""))
            end}
        end
        if s.auto then opts[#opts+1]={"Use manual review",function()
            update(function(x) local r=x.shelves[k];r.auto=false;r.due={} end)
        end} end
        if s.follow then opts[#opts+1]={"Unfollow · keep books",function()
            update(function(x) local r=x.shelves[k];r.auto=false;r.follow=false;r.due={};r.large=nil end)
        end} end
        if #opts==0 then return note("No cached members. Resume shelf sync to review.") end
        b:choices(label(k,s),opts)
    end
    function ctx.menu(warning)
        local t=get()
        if not t then return note("Shelf state unavailable. Check the account and download folder.") end
        if S.job then
            return b:choices("Shelf sync in progress",{{"Stop after current request",function() S.job.cancel=true end}})
        end
        local opts={}
        if not t.paused then
            opts[1]={"Refresh shelves and followed lists",function() sync(ctx) end}
        end
        for _,key in ipairs(sorted(t.shelves)) do
            local k=key
            opts[#opts+1]={label(k,t.shelves[k]),function() details(k) end}
        end
        opts[#opts+1]={t.paused and "Resume shelf sync" or "Pause shelf sync",function()
            update(function(x) x.paused=not x.paused end)
        end}
        opts[#opts+1]={t.charging and "Allow downloads at 20% or plugged in" or "Require charging for downloads",function()
            update(function(x) x.charging=not x.charging end)
        end}
        b:choices("CWA shelves · "..(warning or count(t.shelves)),opts)
    end
    ctx.menu()
end
function S.status(key)
    local t=read(key)
    if not t then return "Shelf state unavailable" end
    local n,stale,last=0,0,0
    for _,s in pairs(t.shelves) do
        if s.follow then n=n+1 end
        if s.stale then stale=stale+1 end
        last=math.max(last,s.at or 0)
    end
    return ("Shelves · %d followed · %d stale"):format(n,stale)
        .."\nLast shelf check · "..(last>0 and os.date("%b %d %H:%M",last) or "none")
        .."\nLast download · "..(t.last_download and os.date("%b %d %H:%M",t.last_download) or "none")
end
local function schedule(b)
    if b.closed or b.asterism_scheduled then return end
    b.asterism_scheduled=true
    UI:scheduleIn(4,function()
        b.asterism_scheduled=nil
        pcall(function()
            if S.job or b.closed or b.asterism_asleep or b.mode~="home" or UI:getTopmostVisibleWidget()~=b then return end
            local key=scope(CW)
            if not active(key) then return end
            local t=read(key)
            if not t or t.paused then return end
            for _,s in pairs(t.shelves) do
                if s.auto then
                    local model=A.load(b)
                    if model and not model.sync_error and not model.partial then sync({b=b,key=key},nil,nil,true) end
                    return
                end
            end
        end)
    end)
end
function S.install(lib,scopeFn,stampFn,notify,data)
    A,scope,fingerprint,note,root=lib,scopeFn,stampFn,notify,data
    hookDownload()
    local Browser=require("aleph_browser")
    if Browser.asterism_sync then return end
    local init,resume,suspend=Browser.init,Browser.onResume,Browser.onSuspend
    function Browser:init(...)
        local result=init(self,...)
        pcall(schedule,self)
        return result
    end
    function Browser:onResume(...)
        self.asterism_asleep=false
        local result=resume(self,...)
        pcall(schedule,self)
        return result
    end
    function Browser:onSuspend(...)
        self.asterism_asleep=true
        if S.job then S.job.cancel=true end
        return suspend(self,...)
    end
    Browser.asterism_sync=true
end
return S
