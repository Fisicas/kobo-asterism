-- Asterism r17. Read-only CWA projection for the Aleph local and unified views.
local P=package.loaded.asterism
if not (P and P.active and P.study and P.quick) then return end
-- Revision 17. Aleph's normal goHome path saves and closes the reader.
local Nav=P.navigation or {}
P.navigation=Nav
local function installNavigation(Browser,UI,Device)
    if Nav.bound then return end
    local function home(b)
        if not b or b.closed or b.board_edit then return end
        b.mode="home"
        b.index_kind,b.return_to_index,b.library_sheet,b.library_scoped=nil,nil,nil,false
        b.select=nil
        if b.current_context and Nav.page then
            local n=b.boardPageCount and b:boardPageCount() or 1
            b.current_context.board_page=math.max(1,math.min(Nav.page,n))
        end
        b:updateItems()
    end
    local update=Browser.updateItems
    if update then
        function Browser:updateItems(...)
            if self.mode=="home" and self.current_context and not self.board_edit then
                Nav.page=tonumber(self.current_context.board_page) or 1
            end
            return update(self,...)
        end
    end
    function Nav.back(ui,b,page)
        if Device.screen_saver_mode or UI._input_gestures_disabled then return end
        if page and not page.closed and page.close then page:close() end
        if ui and ui.document then
            if Nav.closing==ui then return end
            local wanted=Nav.page
            Nav.closing=ui
            local opening=require("aleph_opening")
            local ok,sent=pcall(opening.goHome,ui,function(board)
                Nav.closing=nil
                Nav.page=wanted
                home(board)
            end)
            if not ok or not sent then
                Nav.closing=nil
                if not ok then opening.pending_home=nil end
                P.note("Couldn't close the book. Use KOReader's Home command.")
            else
                UI:scheduleIn(1,function() if Nav.closing==ui then Nav.closing=nil end end)
            end
        elseif b then home(b) end
    end
    local function eligible(target)
        if not target or target.closed or P.panel or Device.screen_saver_mode or UI._input_gestures_disabled then return false end
        if target.document then
            return type(target.onHome)=="function" and P.on("reader") and P.v.reader=="on"
        end
        return target.plugin and target.current_context and target.updateItems and target.mode~="home"
            and not target.board_edit and not target.library_sheet and not target.select
    end
    local d=Device.input and Device.input.gesture_detector
    local screen=Device.screen
    if not d or not screen or not d.feedEvent or not d.translateCoordinates or not screen.getTouchRotation then return end
    local feed,send=d.feedEvent,UI.sendEvent
    local pair
    local function valid(c)
        local t=c.current_tev
        return c.down and c.tapState and c.state==c.tapState and c.voidState and not c.mt_gesture
            and t and t.id and t.x and t.y and (not t.tool or t.tool==0)
    end
    local function side(det,c)
        if not valid(c) or c.current_tev.id<0 then return end
        local t=c.current_tev
        local p={x=t.x,y=t.y}
        det:translateCoordinates({pos=p},screen:getTouchRotation())
        if p.x<0 or p.x>=screen:getWidth() or p.y<0 or p.y*4>=screen:getHeight() then return end
        return p.x*2<screen:getWidth() and 1 or 2
    end
    -- Arm on the second fresh contact, independently of KOReader's main slot numbers.
    -- Keep native pinch, pan and hold detection active until the first lift.
    local function arm(det,events)
        if not events[1] then return end
        for _,g in ipairs(events) do if g.ges~="touch" then return end end
        local top=UI:getTopmostVisibleWidget()
        if not eligible(top) then return end
        local a,b
        for _,c in pairs(det.active_contacts) do
            local s=side(det,c)
            if s==1 then a=c elseif s==2 then b=c end
        end
        if a and b then
            pair={a=a,b=b,top=top,ax=a.current_tev.x,ay=a.current_tev.y,bx=b.current_tev.x,by=b.current_tev.y,
                  rotation=screen:getTouchRotation(),doc=top.document}
        end
    end
    local function check(det,slots,p)
        local a,b=p.a,p.b
        if det.contact_count~=2 or det.active_contacts[a.slot]~=a or det.active_contacts[b.slot]~=b
           or not valid(a) or not valid(b) or p.rotation~=screen:getTouchRotation()
           or p.top~=UI:getTopmostVisibleWidget() or p.doc~=p.top.document or not eligible(p.top) then return false end
        for _,t in ipairs(slots) do if t.slot~=a.slot and t.slot~=b.slot then return false end end
        local x,y=a.current_tev,b.current_tev
        local limit=math.min(screen:getWidth(),screen:getHeight())*0.045
        if math.abs(x.x-p.ax)>limit or math.abs(x.y-p.ay)>limit or math.abs(y.x-p.bx)>limit or math.abs(y.y-p.by)>limit then return false end
        if x.id<0 or y.id<0 then return true end
        return nil
    end
    function d:feedEvent(slots)
        local completed
        if pair then
            -- Input updates the contact tables before feedEvent. Consume just this
            -- pair on release, before it can become two single-page taps.
            local ok,lift=pcall(check,self,slots,pair)
            if ok and lift then
                completed=pair
                pair.a.state,pair.b.state=pair.a.voidState,pair.b.voidState
            end
            if not ok or lift~=nil then pair=nil end
        end
        local events=feed(self,slots)
        if completed then
            return {{ges="asterism_return",pos={x=completed.ax,y=completed.ay},
                     time=slots[1].timev,asterism_target=completed.top,asterism_doc=completed.doc}}
        end
        if self.contact_count~=2 then pair=nil
        elseif not pair then pcall(arm,self,events) end
        return events
    end
    function UI:sendEvent(event,...)
        local g=event and event.handler=="onGesture" and event.args and event.args[1]
        if g and g.ges=="asterism_return" then
            local target,doc=g.asterism_target,g.asterism_doc
            if target and target==self:getTopmostVisibleWidget() and eligible(target) then
                self:nextTick(function()
                    if target==UI:getTopmostVisibleWidget() and doc==target.document and eligible(target) then
                        if doc then Nav.back(target) else Nav.back(nil,target) end
                    end
                end)
            end
            return true
        end
        return send(self,event,...)
    end

    Nav.bound=true
end


local function loadWeather()
    if not P.dir then return end
    local function load() return dofile(P.dir.."asterism-weather.lua") end
    if package.loaded.aleph_weather then package.loaded.aleph_weather=load()
    else package.preload.aleph_weather=load end
end
pcall(loadWeather)
local function install(plugin)
local loader=package.loaded.pluginloader
plugin=(loader and loader.loaded_plugins and loader.loaded_plugins.aleph) or plugin
local UI,Device=require("ui/uimanager"),require("device")
local CW,Local,Browser=require("aleph_cweb"),require("aleph_local"),require("aleph_browser")
local sha,File,fs=require("ffi/sha2"),require("aleph_file"),require("libs/libkoreader-lfs")
installNavigation(Browser,UI,Device)
local root=P.root.."/cache/asterism/grid10/"
local folder=P.home.."/CWA"
local prefix="\31asterism-cwa/"
local note=P.note
local function scope()
    if not P.on("library") or not CW.configured() or CW.bookorbit() then return end
    local c=CW.config()
    if (c.folder or ""):gsub("/+$","")~=folder then return end
    local url=CW.rootURL()
    if not url or not url:match("^https?://[^/?#@]+/opds$") then return end
    return sha.sha256(url.."\0"..(c.user or ""))
end
local function statepath(k) return P.root.."/settings/asterism-"..k..".lua" end
local function read(k)
    local path=statepath(k)
    local t=File.read(path)
    if not t and not fs.attributes(path,"mode") then
        return {version=2,key=k,folder=folder,receipts={},shelves={}}
    end
    if t and t.version==2 and t.key==k and t.folder==folder and type(t.shelves)=="table"
        and type(t.receipts)=="table" then return t end
end
local function uuid(id)
    if id and id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then return id:lower() end
end
local state,views,keys,desktop
local function reset(t)
    state=t
    views=setmetatable({},{__mode="k"})
    keys,desktop={},{}
    local data=P.study.read(root.."series.tsv",524288) or ""
    if not t or data:match("^AsterismSeries1\t(%x+)")~=t.key then return end
    for u,key,pos,name in data:gmatch("\n([%x%-]+)\t([%x%-]+)\t([^\t]+)\t([^\r\n]+)") do
        desktop[u]={name=name,n=tonumber(pos)}
    end
    data=P.study.read(root.."index.tsv",1048576) or ""
    for u,key in data:gmatch("([%x%-]+)\t[^\t\n]+\t(%x+)\t%d+") do
        if #key==32 and uuid(u) then keys[key]=u end
    end
end
local function snapshot()
    local k=scope()
    if not k then return end
    if not state or state.key~=k then reset(read(k)) end
    if state and type(state.remoteSeries)=="table" then return state end
end
local function virtual(name)
    return type(name)=="string" and name:sub(1,#prefix)==prefix and name:sub(#prefix+1)
end
local function mirror(lib)
    local t=snapshot()
    if not t or not lib.books then return lib end
    local v=views[lib]
    if v and v.src==lib.books and v.n==#lib.books then return v end
    v=setmetatable({books={},_group_cache=false,src=lib.books,n=#lib.books,byuuid={}}, {__index=lib})
    local imports=fs.attributes(root.."imports","mode")=="directory"
    for i,b in ipairs(lib.books) do
        local id
        if b.path and b.modified and b.size and b.path:sub(1,#folder+1)==folder.."/" then
            local key=sha.md5(b.path..":"..b.modified..":"..b.size)
            id=keys[key]
            if not id and imports then
                local line=P.study.read(root.."imports/"..key..".txt",96) or ""
                id=uuid(line:match("^([%x%-]+)\t[%x%-%.img]+$"))
            end
        end
        local rec=id and t.remoteSeries[id]
        if id then v.byuuid[id]=b end
        if rec then
            local orig=b
            v.books[i]=setmetatable({},{__index=function(_,k)
                if k=="series" then return rec.name end
                if k=="seriesIndex" then return rec.n end
                return orig[k]
            end,__newindex=orig})
        else v.books[i]=b end
    end
    views[lib]=v
    return v
end
local function project(lib)
    local ok,v=pcall(mirror,lib)
    return ok and v or lib
end
local function pick(t,k)
    local s=t and t.shelves[k]
    if s and not s.stale and s.mirror then return s end
end
local function title(s) return "CWA · "..s.name end
local function attach()
    local touch=Local.touch
    function Local:touch(...)
        if views then views[self]=nil end
        return touch(self,...)
    end
    for _,key in ipairs({"groups","groupEntries"}) do
        local old=Local[key]
        Local[key]=function(lib,kind,...)
            return old(kind=="series" and project(lib) or lib,kind,...)
        end
    end
    local query,collections,display=Local.query,Local.collections,Local.collectionTitle
    function Local:collections()
        local list=collections(self)
        local v=project(self)
        if v==self then return list end
        local hidden=self:hiddenSet() or {}
        local sorted={}
        for key in pairs(state.shelves) do
            local s=pick(state,key)
            if s then
                local n=0
                for id in pairs(s.ids) do
                    local b=v.byuuid[id]
                    if b and not hidden[b.path] then n=n+1 end
                end
                sorted[#sorted+1]={name=prefix..key,title=title(s),count=n}
            end
        end
        table.sort(sorted,function(a,b)return a.title<b.title end)
        for _,s in ipairs(sorted) do list[#list+1]=s end
        return list
    end
    function Local:collectionTitle(name)
        local k=virtual(name)
        if not k then return display(self,name) end
        local s=pick(snapshot(),k)
        return s and title(s) or "CWA"
    end
    function Local:query(p)
        local v=project(self)
        local k=virtual(p and p.collection)
        if not k then return query(v,p) end
        local s=v~=self and pick(state,k)
        if not s then return {} end
        local param={ids={}}
        for key,x in pairs(p) do if key~="collection" and key~="ids" then param[key]=x end end
        for id in pairs(s.ids) do
            local b=v.byuuid[id]
            if b and (not p.ids or p.ids[b.id]) then param.ids[b.id]=true end
        end
        return query(v,param)
    end
    local dashboard=Local.dashboard
    function Local:dashboard(...)
        local data=dashboard(self,...)
        if data and data.browseCounts and data.boardNames and project(self)~=self then
            local names={}
            for _,s in ipairs(self:collections()) do names[#names+1]=s.title end
            data.browseCounts.collections=#names
            data.boardNames.collections=names
        end
        return data
    end
    local hold=Browser.collectionHold
    function Browser:collectionHold(a)
        if a and virtual(a.value) then note("Manage this shelf in Calibre-Web.");return true end
        return hold(self,a)
    end
    local A=P.library
    if A and A.index then
        local index=A.index
        A.index=function(...)
            local model=index(...)
            local t=snapshot()
            for _,r in ipairs(model.rows or {}) do
                local rec=t and t.remoteSeries[r.id]
                if rec then
                    r.series,r.volume=rec.name or "",rec.n
                    r.search=(require("util").stringLower or string.lower)(r.title.." "..(r.author or "").." "..r.series)
                end
            end
            return model
        end
    end
end

-- Parse member UUIDs in the child process, including formats Aleph cannot open.
-- Keep descriptions, cover links and file links out of the saved snapshot.
local function fetch(url,member,cb)
    local http=require("aleph_https")
    local request,parse=http.request,CW.parse
    http.request=function(req,...)
        if req.url~=url then return nil,403,{} end
        return request(req,...)
    end
    CW.parse=function(xml,base)
        local head=xml:match("^(.-)<entry[%s>]") or xml
        local feed=parse(member and head or xml,base)
        feed.search_doc=nil
        if member then
            for entry in xml:gmatch("<entry[%s>](.-)</entry>") do
                feed.entries[#feed.entries+1]={uuid=entry:match("<id>%s*urn:uuid:([%x%-]+)%s*</id>")}
            end
        end
        local _,n=xml:gsub("</[%w_%-:]*entry%s*>","")
        local _,m=xml:gsub("<entry[%s>]","")
        feed.incomplete=n~=#feed.entries or m~=n or not xml:match("</feed>%s*$")
        return feed
    end
    local ok=pcall(CW.fetch,url,cb)
    CW.parse,http.request=parse,request
    if not ok then cb(nil) end
end
local job,awake,scheduled,lastTry=nil,true,0,0
local function available(t)
    if not awake or Device.screen_saver_mode or P.v.offline=="on" or t.paused or scope()~=t.key
        or not CW.online() or CW.busy() or CW.coversBusy() or (P.sync and P.sync.job)
        or require("aleph_cweb_library").state().syncing or require("aleph_mem").low()
        or require("aleph_job").heavyBusy() then return false end
    local p=Device:getPowerDevice()
    return p and (p:isCharging() or p:isCharged() or (not t.charging and P.v.charging~="on"
        and (p:getCapacity() or 0)>=(tonumber(P.v.power) or 20)))
end
local function start(auto)
    local weather=package.loaded.aleph_weather
    if weather and weather.running and weather.running() then
        if not auto then note("Weather is refreshing. Try CWA again in a moment.") end
        return
    end
    local function say(s) if not auto and awake and not Device.screen_saver_mode then note(s) end end
    if job then return say("CWA sync is running.") end
    local k=scope()
    local t=k and read(k)
    if not t or not available(t) then return say("CWA unavailable. Check Wi-Fi, sync pause and battery settings.") end
    local now=os.time()
    if auto and ((now>=(t.remoteAt or 0) and now-(t.remoteAt or 0)<1800) or (now>=lastTry and now-lastTry<90)) then return end
    lastTry=now
    reset(t)
    local base=CW.rootURL().."/"
    local paths={{"series/letter/00","series"},{"shelfindex","shelf"},{"magicshelfindex","magicshelf"}}
    local seen,groups,shelves,series={},{},{},{}
    local pos,requests,ng,ns=1,0,0,0
    local token={}
    job=token
    local function fail()
        if job~=token then return end
        job=nil
        say("CWA sync stopped. Previous snapshot retained.")
    end
    local function commit()
        local fresh=assert(read(k))
        assert(available(fresh))
        for id in pairs(desktop) do if not series[id] then series[id]={} end end
        for id in pairs(fresh.remoteSeries or {}) do if not series[id] then series[id]={} end end
        for key,s in pairs(fresh.shelves) do
            if not shelves[key] then
                if s.follow or s.auto then s.stale="Shelf unavailable";s.mirror=nil
                else fresh.shelves[key]=nil end
            end
        end
        for key,item in pairs(shelves) do
            local s=fresh.shelves[key] or {ids={},due={}}
            local due={}
            if s.auto then
                for id in pairs(item.ids) do if s.due[id] or not s.ids[id] then due[id]=true end end
            end
            s.name,s.ids,s.due,s.at,s.stale,s.mirror=item.name,item.ids,due,os.time(),nil,true
            fresh.shelves[key]=s
        end
        fresh.remoteSeries,fresh.remoteAt=series,os.time()
        assert(File.write(statepath(k),fresh))
        job=nil
        reset(fresh)
        say(("CWA updated · %d series · %d shelves\nReopen the list to see changes."):format(ng,ns))
    end
    local function finish(item)
        local path,kind=item[1],item[2]
        if not item.name then return end
        if kind~="series" then
            shelves[path]=item;ns=ns+1;item[1],item[2],item.list,item.total=nil,nil,nil,nil
            return
        end
        ng=ng+1
        local exact,prev=true,-math.huge
        for _,id in ipairs(item.list) do
            local d=desktop[id]
            if not d or not d.n or d.name~=item.name or d.n<=prev then exact=false;break end
            prev=d.n
        end
        for n,id in ipairs(item.list) do
            assert(not series[id])
            series[id]={name=item.name,n=exact and desktop[id].n or n,ordinal=not exact}
        end
    end
    local function step()
        if job~=token then return end
        assert(available(t))
        local item=paths[pos]
        if not item then return commit() end
        local path,kind=item[1],item[2]
        local url=item.next or base..path
        requests=requests+1
        assert(not seen[url] and requests<=250)
        seen[url]=true
        fetch(url,item.name~=nil,function(feed)
            if job~=token then return end
            local ok=pcall(function()
                assert(feed and not feed.incomplete and type(feed.entries)=="table")
                if feed.total then assert(not item.total or item.total==feed.total);item.total=feed.total end
                for _,e in ipairs(feed.entries) do
                    if item.name then
                        local id=assert(uuid(e.uuid))
                        assert(not item.ids[id] and #item.list<5000)
                        item.ids[id]=true;item.list[#item.list+1]=id
                    else
                        assert(e.nav and e.nav:sub(1,#base)==base)
                        local target=e.nav:sub(#base+1)
                        assert(target:match("^"..kind.."/%d+$") and not groups[target] and #paths<250)
                        assert(e.title and #e.title>0 and not e.title:find("%c"))
                        groups[target]=true
                        paths[#paths+1]={target,kind,name=e.title,ids={},list={}}
                    end
                end
                if feed.next then
                    local expected=base..path
                    assert(#feed.entries>0 and feed.next:sub(1,#expected)==expected and feed.next:sub(#expected+1):match("^%?offset=%d+$"))
                    item.next=feed.next
                else
                    assert(not item.name or not item.total or #item.list==item.total)
                    finish(item);pos=pos+1
                end
                UI:nextTick(function() if not pcall(step) then fail() end end)
            end)
            if not ok then fail() end
        end)
    end
    if not auto then
        pcall(function() UI:show(require("ui/widget/infomessage"):new{text="Refreshing CWA series and shelves…",show_icon=false,timeout=1}) end)
    end
    if not pcall(step) then fail() end
end
local function automatic()
    return G_reader_settings and G_reader_settings.readSetting and G_reader_settings:readSetting("asterism_cwa_auto")==true
end
local function schedule()
    if not automatic() then return end
    scheduled=scheduled+1
    local mark=scheduled
    UI:scheduleIn(9,function()
        if scheduled==mark and automatic() and awake and not job then
            local weather=package.loaded.aleph_weather
            if weather and weather.running and weather.running() then
                UI:scheduleIn(32,function()
                    if scheduled==mark and automatic() and awake and not job then pcall(start,true) end
                end)
            else pcall(start,true) end
        end
    end)
end
if not plugin.asterism_cwa_events then
    for _,name in ipairs({"onResume","onSuspend","onNetworkConnected","onNetworkDisconnected"}) do
        local original=plugin[name]
        plugin[name]=function(self,...)
            if name=="onSuspend" or name=="onNetworkDisconnected" then
                if name=="onSuspend" then awake=false end
                scheduled=scheduled+1;job=nil
            else
                if name=="onResume" then awake=true end
                if awake then
                    pcall(schedule)
                    local w=package.loaded.aleph_weather
                    if name=="onNetworkConnected" and w and w.reconnected then pcall(w.reconnected,self.browser) end
                end
            end
            if original then return original(self,...) end
        end
    end
    plugin.asterism_cwa_events=true
end
if Local.asterism_mirror then return end
attach()
Local.asterism_mirror=true

local function action(b,fn)
    return function()
        if b and b.closed then return end
        if not pcall(fn) then note("Control unavailable here. Try the original KOReader menu.") end
    end
end
function P.quick(b,plugin,page,more)
    if Device.screen_saver_mode or UI._input_gestures_disabled then return end
    plugin=plugin or (b and b.plugin)
    local ui=plugin and plugin.ui
    local origin=UI:getTopmostVisibleWidget()
    if P.panel then return end
    local dialog,grid,line=nil,{},{}
    local function closePanel()
        if P.panel~=dialog then return false end
        UI:close(dialog)
        return true
    end
    local function event(name,value)
        return function() ui:handleEvent(require("ui/event"):new(name,value)) end
    end
    local function item(key,text,fn,keep)
        if key and P.v["show_"..key]=="off" then return end
        if (key=="library" or key=="sync") and not P.on("library") then return end
        if key=="files" and not P.on("files") then return end
        line[#line+1]={text=text,callback=function()
            if P.panel~=dialog then return end
            if not keep and not closePanel() then return end
            if not fn then return end
            -- Let button highlights and any closing panel finish repainting.
            UI:tickAfterNext(action(b,function()
                if Device.screen_saver_mode or UI._input_gestures_disabled then return end
                if UI:getTopmostVisibleWidget()==(keep and dialog or origin) then fn() end
            end))
        end}
        if #line==3 then grid[#grid+1]=line;line={} end
    end
    local function finishLine()
        if #line>0 then grid[#grid+1]=line;line={} end
    end
    local function withBoard(fn)
        return function()
            if page and not page.closed then page:close() end
            if not b then plugin:onShowAleph(true);b=plugin.browser end
            if b and not b.closed then fn(b) end
        end
    end
    local power=Device:getPowerDevice()
    local function light(k,label,amount,cmd)
        if P.v["show_"..k]=="off" then return end
        local function shift(delta)
            return function()
                local target=math.max(0,math.min(100,amount+delta))
                if cmd=="SetFlWarmth" then target=power:toNativeWarmth(target) end
                event(cmd,target)()
                P.quick(b,plugin,page)
            end
        end
        finishLine()
        item(k,"− 10",shift(-10))
        item(k,label.." "..amount.."%",event("ShowFlDialog"))
        item(k,"+ 10",shift(10))
    end
    item(nil,"↑ Close")
    if not more then
        item("home","Return to menu",function() Nav.back(ui,b,page) end)
        item(nil,"Asterism",function() P.settings(b) end)
        finishLine()
        item("capture","Screenshot",function() P.capture(nil,"quick-page") end)
        item("sync","CWA sync",function() start(false) end)
        item(nil,"More",function() P.quick(b,plugin,page,true) end)
        finishLine()
        item("wifi","Wi-Fi",event("ToggleWifi"))
        item("nightmode","Night",event("ToggleNightMode"))
        item("rotation","Rotate",function() P.rotateQuick(ui) end)
        light("light","Light",power:frontlightIntensity(),"SetFlIntensity")
        light("warmth","Warmth",power:frontlightWarmth(),"SetFlWarmth")
        finishLine()
    else
        item(nil,"Back",function() P.quick(b,plugin,page) end)
        item("capture","Panel shot",function() P.capture(nil,"quick-panel") end,true)
        finishLine()
        item("library","Library",withBoard(P.openLibrary))
        item("files","Files",function() if P.sky then P.sky.files(b) else P.browse(b) end end)
        item("refresh","Refresh",event("FullRefresh"))
    item("sync","Transfers",withBoard(function(board) P.sync.transfers(board) end))
    item("suspend","Sleep",event("RequestSuspend"))
    item(nil,"KOReader",function() ui.menu:onShowMenu() end)
    finishLine()
    item(nil,automatic() and "Auto CWA: on" or "Auto CWA: off",function()
        G_reader_settings:saveSetting("asterism_cwa_auto",not automatic())
        note(automatic() and "Refresh after wake or reconnect enabled." or "Manual CWA refresh only.")
    end)
    item(nil,"Tap maps",function()
        local options={}
        local labels={"01 - Single taps","02 - Touch and hold","03 - Two fingers","04 - Swipes"}
        for i,name in ipairs({"02 - Reader taps","04 - Touch and hold","01 - Two thumbs","03 - Swipes"}) do
            local file=P.root.."/data/asterism-maps-r17/"..name..".png"
            options[#options+1]={labels[i],function()
                if not fs.attributes(file,"size") then return note("Map unavailable.") end
                UI:show(require("ui/widget/imageviewer"):new{file=file,modal=true,fullscreen=true,with_title_bar=false})
            end}
        end
        P.menu(b,"Tap maps · portrait",options)
    end)
    finishLine()
    end
    finishLine()
    local strip,hit
    if P.sky and not b and ui and ui.document and P.on("reader") then
        local ok,widgets,handler=pcall(P.sky.strip,ui,closePanel)
        if ok then strip,hit=widgets,handler end
    end
    dialog=require("ui/widget/buttondialog"):new{_added_widgets=strip,title=os.date("%H:%M").."     ·     "..power:getCapacity().."%",buttons=grid,width_factor=0.95,rows_per_page=6}
    -- The stock movable wrapper toggles alpha on hold. Only this instance
    -- should be fixed, opaque and anchored at the top of the screen.
    dialog[1].ignore="height"
    dialog.movable.unmovable=true
    dialog.movable.alpha=nil
    dialog.movable.ges_events={}
    local handle,closed=dialog.handleEvent,dialog.onCloseWidget
    function dialog:handleEvent(e)
        local g=e and e.handler=="onGesture" and e.args and e.args[1]
        if hit and g and not UI._input_gestures_disabled and not Device.screen_saver_mode and hit(g)then return true end
        if g and g.ges=="swipe" and g.direction=="north"
          and not UI._input_gestures_disabled and not Device.screen_saver_mode then
            -- Leave scrolling inside an overflowing grid available in landscape.
            if not self.cropping_widget or (g.pos and self.movable.dimen and
              g.pos.y<self.movable.dimen.y+self.top_to_content_offset) then
                return closePanel()
            end
        end
        local handled=handle(self,e)
        if g and not UI._input_gestures_disabled then return true end
        return handled
    end
    function dialog:onCloseWidget(...)
        if P.panel==self then P.panel=nil end
        return closed(self,...)
    end
    UI:show(dialog)
    P.panel=dialog
end

end
require("userpatch").registerPatchPluginFunc("aleph",function(plugin)
    if not pcall(install,plugin) then require("logger").warn("Asterism CWA controls unavailable") end
end)
