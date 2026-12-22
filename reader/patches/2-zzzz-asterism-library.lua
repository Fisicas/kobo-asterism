local P=package.loaded.asterism
if P and not P.active then return end
-- Asterism unified library for Aleph 1.5.0. Preserve the offline ledger.
local A = {}
local Sync
local UI = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local root = require("datastorage"):getDataDir()
local function digest(s) return require("ffi/sha2").sha256(s) end
local function scope(cw)
    return digest((cw.rootURL() or "") .. "\0" .. (cw.config().user or ""))
end
local function note(s)
    UI:show(require("ui/widget/infomessage"):new{text=s,show_icon=false})
end
local function size(path)
    return lfs.attributes(path,"size")
end
local function fingerprint(path, length)
    if size(path) ~= length then return false end
    local f = io.open(path,"rb")
    if not f then return false end
    local head = f:read(4096)
    local tail = f:seek("set",math.max(0,length-4096)) and f:read(4096)
    f:close()
    return head and tail and digest(head..tail) or false
end
function A.readLinks(raw, expected)
    local lines = raw:gmatch("[^\r\n]+")
    if lines() ~= expected then return nil end
    local byID, names = {}, {}
    for line in lines do
        local id, n, stamp, cover, name = line:match("^([%x%-]+)\t(%d+)\t(%x+)\t([^\t]+)\t([^\t/\\]+)$")
        if not cover or (cover~="-" and not cover:match("^%x+%.img$")) then return nil end
        if not id or #stamp ~= 64 or name=="." or name==".." or byID[id] or names[name:lower()] then return nil end
        names[name:lower()] = true
        byID[id] = {name=name,size=tonumber(n),stamp=stamp,cover=cover~="-" and cover or nil}
    end
    return byID
end
local function fold(s)
    local util = require("util")
    if util.stringLower then return util.stringLower(s) end
    return string.lower(s)
end
function A.index(cat, links, folder, browser, cw)
    local model = {rows={},counts={all=0,device=0,remote=0,review=0,updates=0},at=cat.at,partial=cat.partial}
    local localLib = browser.local_library
    local files, candidates, seen, assigned = {}, {}, {}, {}
    -- A verified device copy belongs to its own UUID. A different book with
    -- the same title is not a candidate for it, even if the filename is close.
    for id,link in pairs(links) do
        assigned[folder.."/"..link.name]=id
    end
    for _,b in ipairs(localLib.books) do
        if b.path then
            files[b.path] = b
            local t = fold(b.title or "")
            if t ~= "" and not assigned[b.path] then
                local group = candidates[t] or {}
                group[#group+1] = b
                candidates[t] = group
            end
        end
    end
    local function hidden(b) return b and localLib:isHidden(b) end
    local entries,known={},{}
    for _,e in ipairs(cat.books) do
        entries[#entries+1]=e
        if e.uuid then known[e.uuid:lower()]=true end
    end
    -- A confirmed CWA transfer can precede Aleph's most recent OPDS snapshot.
    for id,link in pairs(links) do
        local b=files[folder.."/"..link.name]
        if (link.cover or link.receipt) and not known[id] and (b or link.receipt) then
            b=b or link
            entries[#entries+1]={uuid=id,title=b.title,authors=b.authors,series=b.series,
                series_index=b.seriesIndex,files={{ext=link.name:match("%.([^%.]+)$")}}}
        end
    end
    for _,e in ipairs(entries) do
        local id = (e.uuid or ""):lower()
        local title = e.title or "Untitled"
        local link = links[id]
        local path = link and folder.."/"..link.name
        local lb = path and files[path]
        if not lb and link and link.receipt and not link.review then
            lb={path=path,title=title,authors=e.authors or {}}
        end
        local skip = hidden(lb or (path and {path=path}))
        local review = id == "" or nil
        if link and (link.review or not lb or size(path) ~= link.size) then review=true end
        if not link then
            for _,other in ipairs(candidates[fold(title)] or {}) do
                if hidden(other) then skip=true end
                review=true
            end
            for _,fmt in ipairs(e.files or {}) do
                if fmt.ext then
                    local candidate = folder.."/"..cw.fileName(e,fmt.ext)
                    if not assigned[candidate] then
                        if hidden({path=candidate}) then skip=true end
                        if files[candidate] then review=true end
                    end
                end
            end
        end
        if not skip and not seen[id] then
            if id~="" then seen[id]=true end
            local series = (cat.series or {})[id] or {}
            local row = {id=id,title=title,author=table.concat(e.authors or {},", "),
                series=e.series or series.name or "",volume=e.series_index or series.index,
                entry=e,link=link,review=review,formats={},book=not review and lb or nil}
            for _,fmt in ipairs(e.files or {}) do
                if fmt.ext then row.formats[fmt.ext:upper()]=true end
            end
            local best = cw.bestFile(e)
            row.format = ((row.book and path:match("%.([^%.]+)$")) or (best and best.ext) or "?"):upper()
            -- A newer metadata date is only a hint. Never offer automatic replacement.
            local modified = row.book and tonumber(lb.modified)
            row.newer = modified and modified>0 and row.formats[row.format] and tonumber(e.updated)
                and tonumber(e.updated)>modified+(cw.SLACK or 300)
            row.formats[row.format]=true
            row.key = fold(title)
            row.search = fold(title.." "..row.author.." "..row.series)
            local c=model.counts
            c.all=c.all+1
            local key=row.book and "device" or "remote"
            c[key]=c[key]+1
            if review then c.review=c.review+1 end
            if row.newer then c.updates=c.updates+1 end
            model.rows[#model.rows+1]=row
        end
    end
    return model
end
function A.select(model, state)
    local out={}
    local q=fold(state.query or "")
    for _,r in ipairs(model.rows) do
        if (state.filter=="all" or state.filter=="review" and r.review or state.filter=="device" and r.book
             or state.filter=="remote" and not r.book or state.filter=="updates" and r.newer)
          and (not state.format or r.format==state.format or (not r.book and r.formats[state.format]))
          and (not state.members or state.members[r.id])
          and r.search:find(q,1,true) then
            out[#out+1]=r
        end
    end
    if state.sort~="Catalog" then
        table.sort(out,function(a,b)
            if state.sort=="Author" and a.author~=b.author then return a.author<b.author end
            if state.sort=="Series" then
                if a.series~=b.series then return a.series<b.series end
                local x,y=tonumber(a.volume) or math.huge,tonumber(b.volume) or math.huge
                if x~=y then return x<y end
            end
            if a.key~=b.key then return a.key<b.key end
            return a.id<b.id
        end)
    end
    return out
end
function A.load(browser)
    local cw=require("aleph_cweb")
    local cl=require("aleph_cweb_library")
    local folder=cw.config().folder
    if not cw.configured() or cw.bookorbit() or not folder or folder=="" then return nil,"No local CWA configuration." end
    local key=scope(cw)
    local legacy=root.."/patches/asterism-links.tsv"
    local ledger=root.."/cache/asterism/grid10/links.tsv"
    local stamp=root.."/settings/asterism-scope.txt"
    local raw=key.."\n"
    local file=lfs.attributes(legacy,"mode") and legacy or ledger
    if lfs.attributes(file,"mode") then
        local f=io.open(file,"rb")
        if not f then return nil,"Cannot read local matches." end
        raw=f:read(1048577) or ""
        f:close()
        if #raw>1048576 then return nil,"Local match file too large." end
    end
    if file==ledger then
        local known=io.open(stamp,"rb")
        if known then
            local prior=known:read(65); known:close()
            if prior~=key then return nil,"Account changed. Review the existing cache before linking a different account." end
        elseif raw:sub(1,64)==key then
            local out=io.open(stamp,"wb")
            if not out then return nil,"Cannot initialize the cache builder." end
            local wrote=out:write(key)
            if not out:close() or not wrote then return nil,"Cannot save the library scope." end
        end
    end
    local links=A.readLinks(raw,key)
    if not links then return nil,"Offline matches differ from the active account or are incomplete." end
    -- Read a private copy. CL.library() may generate cache files or start indexing.
    local got=require("aleph_file").read(root.."/cache/aleph/cweb/catalogue.lua")
    local cat=got and (got.catalogue or got)
    if not cat or cat.v~=cl.FORMAT or type(cat.books)~="table" then
        return nil,"No compatible cached catalog. Your local books remain in Library."
    end
    cl._unpackOnRead(cat)
    local sync_ok=false
    if Sync then
        local ok,result=pcall(Sync.merge,key,links,browser.local_library.books,cat)
        sync_ok=ok and result
        if not ok then links=A.readLinks(raw,key) end
    end
    local model=A.index(cat,links,folder:gsub("/+$",""),browser,cw)
    model.sync_error=not sync_ok
    model.scope=key
    return model
end

local state
local function show(browser)
    if P and P.on and not P.on("library") then return end
    local model, why=A.load(browser)
    if not model then return note(why) end
    local cw=require("aleph_cweb")
    local B=require("aleph_board_ui")
    local M=require("aleph_menu_ui")
    local px=require("aleph_board_metrics").px
    if not state or state.scope~=model.scope or P and state.revision~=P.revision then
        state={scope=model.scope,filter="all",query="",sort="Title",page=1}
        if P then
            state.revision=P.revision
            state.filter,state.sort=P.v.filter,P.v.sort
            if P.v.format~="All" then state.format=P.v.format end
        end
    end
    local s=state
    local rows=A.select(model,s)
    local pages,per
    local function build(p,w,h)
        local pad,gap=px(16),px(8)
        local iw=w-2*pad
        local right=B.hstack({gap=gap},{
            M.iconButton("search",{kind="find"}), M.iconButton("sliders-horizontal",{kind="options"})
        })
        local date=model.at and os.date("%b %d",model.at) or "unknown date"
        local sub=#rows.." results   ·   "..(model.partial and "Partial" or "Offline").."   ·   "..date
        if s.filter=="updates" then sub=#rows.." newer catalog dates · local files kept" end
        if s.filter=="review" then sub=#rows.." matches to check" end
        if s.query~="" then sub=#rows.." results for “"..s.query.."”" end
        if s.members then sub=#rows.." matches · "..s.shelf end
        if model.sync_error then sub="Offline matches only · check shelf state" end
        local parts={M.pageHeader(iw,"Unified library",{sub=sub,sub_data=true,right=right})}
        local function button(title,width,kind,active,value)
            return M.pill(title,{w=width,h=42,s=14,pad_x=4,kind=active and "dark" or "outline",
                action={kind=kind,value=value}})
        end
        local third=math.floor((iw-2*gap)/3)
        local c=model.counts
        if s.members then
            c={all=0,device=0,remote=0}
            for _,r in ipairs(model.rows) do
                if s.members[r.id] then
                    c.all=c.all+1
                    local k=r.book and "device" or "remote"
                    c[k]=c[k]+1
                end
            end
        end
        parts[#parts+1]=B.hstack({w=iw,gap=gap},{
            button("All "..c.all,third,"filter",s.filter=="all","all"),
            button("Downloaded "..c.device,third,"filter",s.filter=="device","device"),
            button("Remote "..c.remote,third,"filter",s.filter=="remote","remote"),
        })
        local bh=px(42)
        local space=h-2*pad-px(64)-bh*2-2*gap
        local density=P and P.v.density or "normal"
        per=math.max(1,math.floor(space/px(({compact=74,large=105})[density] or 86)))
        local rh=math.floor(space/per)
        pages=math.max(1,math.ceil(#rows/per))
        s.page=math.min(pages,math.max(1,s.page))
        parts[#parts+1]=B.space(nil,gap)
        local start=(s.page-1)*per
        for i=start+1,math.min(start+per,#rows) do
            local r=rows[i]
            local ch=rh-2*gap
            local width=math.floor(ch*0.69)
            local path=cw.coverFile(r.entry)
            if not path and r.link and r.link.cover then
                local extra=root.."/cache/aleph/cweb/"..r.link.cover
                if size(extra) then path=extra end
            end
            if not path and r.book and r.book.cover_path and size(r.book.cover_path) then path=r.book.cover_path end
            if P and P.coverPath then path=P.coverPath(path) end
            if P.study and r.book then path=P.study.cover(r.book) or path end
            local cover=B.cover(r,width,ch,{path=path,border=1,plate=true,crop_tol=0.3})
            local label=r.review and "Check match" or r.newer and "Newer listing" or r.book and "On Kobo" or "Remote"
            local tag=label.."  ·  "..r.format
            if r.series~="" then tag=tag.."  ·  "..r.series..(r.volume and " #"..r.volume or "") end
            local tw=iw-width-2*gap
            local function line(str,sz,bold)
                return B.text(str,{w=tw,s=sz,b=bold,data=true,col=bold and B.INK.black or B.INK.g4})
            end
            local scale=({compact=-2,large=3})[density] or 0
            local desc=B.vstack({w=tw},{line(r.title,17+scale,true),line(r.author,14+scale),line(tag,13+scale)})
            local item=B.hstack({w=iw,h=rh-1,gap=2*gap},{cover,desc})
            parts[#parts+1]=B.hit(item,{kind="item",row=r})
            parts[#parts+1]=B.rect(iw,1,B.INK.gb)
        end
        if #rows==0 then
            parts[#parts+1]=B.text("No results. Tap Reset to clear all filters.",{w=iw,s=15})
        end
        parts[#parts+1]=B.flex(gap)
        local filtered=s.members or s.query~="" or s.format or s.filter=="review" or s.filter=="updates"
        parts[#parts+1]=B.hstack({w=iw,gap=gap},{
            button("Previous",third,"prev"),
            button((filtered and "Reset  " or "Page  ")..s.page.."/"..pages,third,filtered and "reset" or "jump"),
            button("Next",third,"next"),
        })
        return B.vstack({w=w,h=h,pad=pad},parts)
    end
    local function refresh(p,reset)
        if p.closed then return end
        if reset then
            rows=A.select(model,s);s.page=1
            if P and P.v.remember=="on" and not s.members then
                local fmt=s.format or "All"
                if not ({All=true,EPUB=true,PDF=true,DJVU=true,CBZ=true,MOBI=true})[fmt] then fmt="All" end
                if s.filter~=P.v.filter or s.sort~=P.v.sort or fmt~=P.v.format then
                    if P.save({filter=s.filter,sort=s.sort,format=fmt}) then s.revision=P.revision end
                end
            end
        end
        p:refresh()
    end
    local function turn(p,delta)
        s.page=math.max(1,math.min(pages,s.page+delta))
        refresh(p)
        return true
    end
    local function act(p,a)
        local k=a.kind
        if k=="prev" or k=="next" then return turn(p,k=="prev" and -1 or 1) end
        if k=="jump" then
            browser:input("Page (1–"..pages..")",tostring(s.page),function(v)
                s.page=math.floor(tonumber(v) or s.page); refresh(p)
            end,"Go",nil,"number")
        elseif k=="reset" then
            s.members,s.shelf=nil,nil
            s.query,s.format,s.filter,s.sort="",nil,"all","Title"
            refresh(p,true)
        elseif k=="find" then
            browser:input("Search title, author or series",s.query,function(v)
                s.query=(v or ""):gsub("^%s+",""):gsub("%s+$","")
                refresh(p,true)
            end,"Search")
        elseif k=="filter" then s.filter=a.value;refresh(p,true)
        elseif k=="options" then
            browser:choices("Unified library",{
                {"CWA shelves",function()
                    if model.sync_error then return note("Check the shelf module, account and download folder.") end
                    Sync.menu(browser,model.scope,p,function(k,shelf)
                        if p.closed then return end
                        local fresh,err=A.load(browser)
                        if not fresh or fresh.scope~=model.scope then return note(err or "Account changed.") end
                        model=fresh
                        if k then
                            s.members,s.shelf=shelf.ids,shelf.name..(shelf.stale and " · stale" or "")
                            s.query,s.format,s.filter="",nil,"all"
                        else
                            s.members,s.shelf=nil,nil
                        end
                        refresh(p,true)
                    end)
                end},
                {"Transfers and previews",function()
                    if not Sync or not Sync.transfers then return note("Transfers unavailable.") end
                    Sync.transfers(browser,p)
                end},
                {"Sort by "..s.sort,function()
                    local opts={}
                    for _,val in ipairs({"Title","Author","Series","Catalog"}) do
                        local sort=val
                        opts[#opts+1]={sort,function() s.sort=sort;refresh(p,true) end}
                    end
                    browser:choices("Sort by",opts)
                end},
                {"Format · "..(s.format or "All"),function()
                    local opts={{"All formats",function() s.format=nil;refresh(p,true) end}}
                    local formats={}
                    for _,r in ipairs(model.rows) do for fmt in pairs(r.formats) do formats[fmt]=true end end
                    for fmt in pairs(formats) do
                        local pick=fmt
                        opts[#opts+1]={pick,function() s.format=pick;refresh(p,true) end}
                    end
                    browser:choices("Format",opts)
                end},
                {"Updates · "..model.counts.updates,function() s.filter="updates";refresh(p,true) end},
                {"Check matches · "..model.counts.review,function() s.filter="review";refresh(p,true) end},
                {"Clear search and filters",function() act(p,{kind="reset"}) end},
            })
        elseif k=="item" then
            local r=a.row
            if r.book then
                if scope(cw)~=model.scope or browser.local_library:isHidden(r.book)
                    or fingerprint(r.book.path,r.link.size)~=r.link.stamp then
                    return note("This copy changed. Check it in the device library.")
                end
                p:close()
                browser:openBook(r.book)
            else
                local msg=r.review and "Local match needs review. Open the device library to check it."
                    or "Remote catalog entry. Hold the book for a download preview."
                note(r.title.."\n"..r.author.."\n\n"..msg)
            end
        end
    end
    local page=require("aleph_menu_page"):new{
        name="asterism_unified",build=build,on_action=act,on_page_key=turn,
        on_hold=function(p,a)
            if a.kind=="item" and Sync and Sync.actions then Sync.actions(browser,p,a.row) end
        end,
        on_swipe=function(p,g)
            if g and (g.direction=="west" or g.direction=="east") then
                return turn(p,g.direction=="west" and 1 or -1)
            end
        end,
    }
    function page:asterismReload(k,shelf)
        if self.closed then return end
        local fresh=A.load(browser)
        if not fresh or fresh.scope~=model.scope then return end
        if k then
            s.shelf,s.members=shelf.name,shelf.ids
            s.filter,s.format,s.query="all",nil,""
        end
        model=fresh
        rows=A.select(model,s)
        self:refresh()
    end
    if P and P.hitSwipe and page.handleEvent then
        local inherited=page.handleEvent
        function page:handleEvent(e)
            if P.routeTouch then
                if P.routeTouch(self,e,browser,nil,self) then return true end
            elseif P.hitSwipe(e) and UI:getTopmostVisibleWidget()==self and pcall(P.quick,browser,nil,self) then return true end
            return inherited(self,e)
        end
    end
    UI:show(page,"ui")
end
if P then P.library=A;P.openLibrary=show end
local function install()
    local sheet=require("aleph_menu_sheet")
    if sheet.asterism_library then return end
    local B=require("aleph_board_ui")
    local M=require("aleph_menu_ui")
    local px=require("aleph_board_metrics").px
    local body,open=sheet.body,sheet.open
    function sheet.body(data,w,opts)
        local parts=body(data,w,opts)
        local mark=B.hitMark()
        local ok,button=pcall(function()
            local gap=px(10)
            if P and P.on and not P.on("library") then
                return M.pill("Asterism",{w=w,h=42,pad_x=6,action={kind="asterism_settings"}})
            end
            local left=P and math.floor((w-gap)*0.56) or w
            local lib=M.pill("Unified library",{w=left,h=42,pad_x=6,kind="outline",action={kind="asterism_unified"}})
            if not P then return lib end
            local prefs=M.pill("Asterism",{w=w-left-gap,h=42,pad_x=6,action={kind="asterism_settings"}})
            return B.hstack({w=w,gap=gap},{lib,prefs})
        end)
        if ok and #parts>=4 then
            table.insert(parts,4,B.space(nil,px(8)))
            table.insert(parts,5,button)
        else B.hitTrim(mark) end
        return parts
    end
    function sheet.open(browser,on_action)
        return open(browser,function(page,a)
            if a.kind=="asterism_settings" and P then
                page:close()
                if not pcall(P.settings,browser) then note("Asterism settings unavailable.") end
                return
            end
            if a.kind~="asterism_unified" then return on_action(page,a) end
            page:close()
            if not pcall(show,browser) then note("Could not open the offline catalog. Your original library is unchanged.") end
        end)
    end
    sheet.asterism_library=true
    local ok,module=pcall(dofile,root.."/patches/asterism-shelves.lua")
    if ok and pcall(module.install,A,scope,fingerprint,note,root) then Sync=module;if P then P.sync=Sync end end
end
require("userpatch").registerPatchPluginFunc("aleph",function()
    if not pcall(install) then require("logger").warn("Asterism unified view unavailable") end
end)
return A
