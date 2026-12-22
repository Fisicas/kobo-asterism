local Widget = require("ui/widget/container/widgetcontainer")
local UI = require("ui/uimanager")
local Event = require("ui/event")
local log = require("logger")
local ffi = require("ffi")
local bit = require("bit")
require("ffi/linux_input_h")
local C = ffi.C
local Remote = Widget:extend{ name = "spotlight", is_doc_only = false }
-- Linux KEY_RIGHT, PAGEDOWN, DOWN, and their counterparts. Keep this
-- device-specific. Never change KOReader's keymap or claim generic keyboards.
local direction = { [106]=1, [109]=1, [108]=1, [105]=-1, [104]=-1, [103]=-1 }
local retry = {1,2,4,8,15,30}
local function isSpotlight(name)
    return name and name:upper()=="SPOTLIGHT"
end
local function nodes()
    local result={}
    -- Only read device names. Re-check the actual descriptor below in case
    -- hotplug reused a number between reading sysfs and opening the device.
    for i=0,31 do
        local f=io.open("/sys/class/input/event"..i.."/device/name","r")
        if f then
            local name=f:read("*l")
            f:close()
            if isSpotlight(name) then result[#result+1]="/dev/input/event"..i end
        end
    end
    return result
end

local function snapshot(label)
    local paths=nodes()
    log.info("Spotlight v10",label,#paths>0 and table.concat(paths,",") or "no Spotlight input")
    return paths
end

local function startupState()
    -- Read-only process checks. No bus requests, service activation or Wi-Fi changes.
    local lfs=require("libs/libkoreader-lfs")
    local seen={}
    for id in lfs.dir("/proc") do
        if id:match("^%d+$") then
            local f=io.open("/proc/"..id.."/comm","r")
            if f then
                local name=f:read("*l")
                f:close()
                if name=="btservice" or name=="bluetoothd" or name=="wmt_launcher" then seen[name]=true end
            end
        end
    end
    log.info("Spotlight v10 at startup: btservice",seen.btservice or false,
        "bluetoothd",seen.bluetoothd or false,"WMT",seen.wmt_launcher or false,
        "stpbt",lfs.attributes("/dev/stpbt","mode")~=nil)
end

function Remote:connect()
    local existing={}
    for _,dev in ipairs(self.inputs) do existing[dev.path]=true end
    for _,path in ipairs(nodes()) do
        if not existing[path] then
            local fd=C.open(path,bit.bor(C.O_RDONLY,C.O_NONBLOCK,C.O_CLOEXEC))
            if fd<0 then
                log.warn("Spotlight v10 open failed",path,ffi.errno())
            else
                local name=ffi.new("char[128]")
                local n=C.ioctl(fd,0x80804506,name) -- EVIOCGNAME(128)
                if n>0 and n<128 and isSpotlight(ffi.string(name)) then
                    table.insert(self.inputs,{path=path,fd=fd})
                    self.misses=0
                    log.info("Spotlight v10 attached",path)
                else
                    local err=ffi.errno()
                    C.close(fd)
                    log.warn("Spotlight v10 identity check failed",path,n,err)
                end
            end
        end
    end
end

-- The Spotlight's top button is BTN_LEFT. Keep direction only for an
-- uninterrupted sequence in the foreground reader. Never latch a toggle.
local function eventTime(e)
    local time = require("ui/time")
    return time.s(tonumber(e.time.tv_sec)) + time.us(tonumber(e.time.tv_usec))
end

-- Logitech Bluetooth Spotlight may report only a synthetic click on the
-- evdev keyboard. REPROG_CONTROLS_V4 sends *separate* long-press IDs.
-- Protocol references and test boundaries are documented in README.md.
local HOLD_US=550000
local RAW_PATH="Spotlight HID++"
local Raw={}
local ids={0xda,0xdc,0xd8}
local keycode={[0xda]=106,[0xdc]=105,[0xd8]=272}
local labels={[0xda]="Next",[0xdc]="Back",[0xd8]="Top"}
local function summary(r)
    if not r then return "not opened" end
    if r.status then return r.status end
    if r.wait then return "starting" end
    local buttons={}
    for _,id in ipairs(ids) do
        if r.enabled[id] then buttons[#buttons+1]=labels[id] end
    end
    return #buttons>0 and table.concat(buttons,"/") or "long reports unavailable"
end
local function send(r,feature,addr,a,b,c)
    -- Bluetooth long report, peripheral slot 1. Software ID 7.
    local packet=string.char(0x11,r.slot,feature,addr,a,b,c or 0)..string.rep("\0",13)
    return tonumber(C.write(r.fd,packet,20))==20
end
function Raw.close(self)
    local r=self.raw
    self.raw=nil
    if not r or not r.fd then return end
    -- Restore only transient reporting that we enabled. Never reset,
    -- remap, persist, grab the keyboard or change pairing/radio state.
    for _,id in ipairs(ids) do
        if r.owned[id] and not send(r,r.feature,0x37,0,id,0x02) then
            log.info("Spotlight v10 hold cleanup unavailable",labels[id])
        end
    end
    C.close(r.fd)
    r.fd=nil
end
local function nextRequest(r)
    while true do
        if not r.feature then
            r.slot=r.slot==1 and 0 or 1
            r.tries=(r.tries or 0)+1
            if r.tries>3 then r.status="no HID++ reply";r.wait=nil;return end
            r.wait=0x07
            if send(r,0,r.wait,0x1b,0x04) then break end
            r.status="report write unavailable";r.wait=nil;return
        else
            r.pos=r.pos+1
            -- Retry only missing controls. Do not undo successful setup
            -- when one button's acknowledgement is lost.
            while ids[r.pos] and r.enabled[ids[r.pos]] do r.pos=r.pos+1 end
            r.cid=ids[r.pos]
            if not r.cid then r.wait=nil;return end
            r.wait=0x27
            if send(r,r.feature,r.wait,0,r.cid) then break end
        end
    end
    r.deadline=require("ui/time").monotonic()+650000
end
local function rawDevice()
    if not C.O_RDWR then return nil,"no raw interface" end
    local reason="no Spotlight hidraw"
    for i=0,31 do
        local name="hidraw"..i
        local f=io.open("/sys/class/hidraw/"..name.."/device/uevent","r")
        if f then
            local s=(f:read("*a") or ""):upper()
            f:close()
            local bus,vendor,product=s:match("HID_ID=(%x+):(%x+):(%x+)")
            local pid=product and tonumber(product,16)
            if pid and tonumber(bus,16)==5 and tonumber(vendor,16)==0x046d and (pid==0xb503 or pid==0xb506) then
                local fd=C.open("/dev/"..name,bit.bor(C.O_RDWR,C.O_NONBLOCK,C.O_CLOEXEC))
                reason="hidraw not writable"
                if fd>=0 then
                    -- HIDIOCGRAWINFO, Linux u32 bustype and two 16-bit IDs.
                    local info=ffi.new("uint32_t[2]")
                    if C.ioctl(fd,0x80084803,info)>=0 and info[0]==5
                      and bit.band(info[1],65535)==0x046d and bit.rshift(info[1],16)==pid then
                        return fd
                    end
                    C.close(fd)
                    reason="hidraw identity mismatch"
                end
            elseif s:find("HID_NAME=SPOTLIGHT",1,true) then
                reason="unrecognized Spotlight ID"
            end
        end
    end
    return nil,reason
end
local function report(self,r,b,n)
    if n~=20 or b[0]~=0x11 then return end
    local feature,addr=b[2],b[3]
    if feature==r.feature and addr==0 then
        local down={}
        for i=4,18,2 do
            local id=b[i]*256+b[i+1]
            if keycode[id] then down[id]=true end
        end
        for _,id in ipairs(ids) do
            if r.down[id] or down[id] then
                r.mask=r.mask or {}
                r.mask[keycode[id]]=true
            end
            if r.down[id]~=down[id] then
                r.down[id]=down[id]
                if down[id] then
                    r.enabled[id]=true
                    log.info("Spotlight v10 native hold",labels[id])
                end
                self:press(keycode[id],RAW_PATH,{stamp=require("ui/time").realtime(),value=down[id] and 1 or 0,native=true})
                if not self.active or self.raw~=r then return end
            end
        end
    elseif r.wait and feature==0xff and b[4]==(r.feature or 0) and b[5]==r.wait then
        log.info("Spotlight v10 setup reply error",labels[r.cid] or "feature",r.wait,b[6])
        nextRequest(r)
    elseif r.wait and addr==r.wait and feature==(r.feature or 0) then
        if not r.feature then
            if b[4]==0 or b[4]>=0xfe then r.wait=nil;r.status="no hold feature";return end
            r.slot=b[1]==0 and 0 or 1
            r.feature=b[4]
        elseif b[4]~=0 or b[5]~=r.cid then
            return
        elseif r.wait==0x27 then
            if bit.band(b[6],1)==0 then
                -- 0x03 sets only the temporary diversion bit and its valid
                -- bit. Leave raw XY streaming and all other fields alone.
                if send(r,r.feature,0x37,0,r.cid,0x03) then
                    r.owned[r.cid]=true
                    r.wait=0x37
                    r.deadline=require("ui/time").monotonic()+650000
                    return
                end
            else r.enabled[r.cid]=true end
        else r.enabled[r.cid]=true end
        nextRequest(r)
    end
end
local function complete(r)
    for _,id in ipairs(ids) do if not r.enabled[id] then return false end end
    return true
end
local function retrySetup(r,activity)
    if not r.fd or r.wait or complete(r) then return end
    if r.status and r.status~="no HID++ reply" and r.status~="report write unavailable" then return end
    local now=require("ui/time").monotonic()
    if not r.nextPass then
        r.nextPass=now+400000
        r.rounds=0
    end
    -- One automatic retry, then only after ordinary remote input or
    -- a diagnostic request. An idle device never loops on setup.
    if r.rounds>0 and not activity then return end
    if now<r.nextPass then return end
    r.rounds=r.rounds+1
    r.nextPass=now+8000000
    r.status,r.noted,r.pos,r.tries=nil,nil,0,0
    log.info("Spotlight v10 retry missing holds",summary(r))
    nextRequest(r)
end
local function pump(self,activity)
    if #self.inputs==0 then Raw.close(self);return end
    local r=self.raw
    if r and r.retryAt and require("ui/time").monotonic()>=r.retryAt then
        r=nil
    end
    if not r then
        local attempts=(self.raw and self.raw.attempts or 0)+1
        local fd,reason=rawDevice()
        r={fd=fd,status=reason,down={},owned={},enabled={},pos=0}
        self.raw=r
        if reason=="no Spotlight hidraw" and attempts<3 then
            r.attempts=attempts
            r.retryAt=require("ui/time").monotonic()+attempts*1000000
        end
        if fd then
            r.buf=ffi.new("uint8_t[64]")
            nextRequest(r)
        end
    end
    retrySetup(r,activity)
    if r.fd and not r.status then
        for i=1,32 do
            local n=tonumber(C.read(r.fd,r.buf,64))
            if n<0 and (ffi.errno()==C.EAGAIN or ffi.errno()==C.EINTR) then break end
            if n<=0 then
                self:resetLight()
                Raw.close(self)
                r.status="hidraw disconnected";self.raw=r;break
            end
            report(self,r,r.buf,n)
            if self.raw~=r or not self.active then return end
        end
        if r.wait and require("ui/time").monotonic()>=r.deadline then
            log.info("Spotlight v10 setup timeout",labels[r.cid] or "feature",r.wait)
            nextRequest(r)
        end
        if not r.wait and not r.nextPass then retrySetup(r,false) end
    end
    if not r.noted and (not r.wait or r.status) then
        r.noted=true
        log.info("Spotlight v10 hold interface",summary(r))
    end
end
function Raw.poll(self,activity)
    local ok,err=pcall(pump,self,activity)
    if not ok then
        log.info("Spotlight v10 hold interface error",tostring(err))
        Raw.close(self)
        self.raw={status="hold interface error"}
    end
end



-- Listen on Aleph Home, in the reader and in Aleph lists. Keep one
-- owner even when FileManager remains underneath ReaderUI.
local route = UI._spotlight_routes or {}
UI._spotlight_routes = route
local function menuList(w)
    return (w.name=="asterism_unified" or w.name=="aleph_cweb") and w.on_page_key
end
local function library(w)
    if not w or w.closed then return false end
    if menuList(w) then return true end
    return (w.mode=="library" or w.mode=="home") and w.boardFlip and not w.library_sheet
        and not w.select and not w.pick and not w.board_edit
end
local function syncLibrary()
    local fm=route.fm
    if not fm or fm.testing or fm.sleeping then return end
    local w=route.unified or route.board
    if not route.reader and library(w) then
        if not fm.active then fm:startInput()
        elseif not fm.scheduled and #fm.inputs==0 then fm:onPageUpdate() end
    elseif fm.active then fm:stop() end
end
local function observe(class,key,unified)
    if not class or class._spotlight10 then return end
    class._spotlight10=true
    local show,close,update=class.onShow,class.onCloseWidget,class.updateItems
    function class:onShow(...)
        if not unified or menuList(self) then
            route[key]=self
            syncLibrary()
        end
        if show then return show(self,...) end
    end
    function class:onCloseWidget(...)
        if route[key]==self then route[key]=nil; syncLibrary() end
        if close then return close(self,...) end
    end
    if not unified and update then
        function class:updateItems(...)
            if route.board~=self and UI:getTopmostVisibleWidget()==self then route.board=self end
            if route.board==self then syncLibrary() end
            return update(self,...)
        end
    end
end
local function bind()
    local browser=package.loaded.aleph_browser
    if not browser then return end
    observe(browser,"board",false)
    local ok,menu=pcall(require,"aleph_menu_page")
    if ok then observe(menu,"unified",true) end
    local w=UI:getTopmostVisibleWidget()
    if w and w.boardFlip then route.board=w end
    -- The status dialog can cover the board during a late plugin bind.
    local loader=package.loaded.pluginloader
    local plugin=loader and loader.loaded_plugins and loader.loaded_plugins.aleph
    if plugin and plugin.browser and not plugin.browser.closed and not route.board then
        route.board=plugin.browser
    end
    if w and menuList(w) then route.unified=w end
    syncLibrary()
end
function Remote:target()
    local top=UI:getTopmostVisibleWidget()
    if self.sleeping or UI._input_gestures_disabled then return end
    if self.ui.document and top==self.ui then return top end
    -- A long corner hold can also open a Library over a live book.
    if self==(route.reader or route.fm) and library(top) and
        (menuList(top) or top==route.board or top.plugin) then return top end
end

function Remote:resetLight()
    self.pending=nil
    self.lightUpAt=nil
end

function Remote:adjustLight(held)
    local power=require("device"):getPowerDevice()
    local level=power:frontlightIntensity()
    local up=level==0 or self.lightUpAt==level
    local value
    if held then value=level==0 and 100 or 0
    else value=math.max(0,math.min(100,level+(up and 10 or -10))) end
    self.lightUpAt=nil
    if value==0 then
        if level>0 then power:turnOffFrontlight() end
    else
        if level~=value then power:setIntensity(value) end
        if up and not held then self.lightUpAt=value end
    end
    log.info("Spotlight v10 frontlight",held and "hold" or "tap",level,value)
end

local function downloaded(board)
    if board and not board.closed and board.loadBooks then
        board:loadBooks({},nil,nil,"local")
    end
end
function Remote:dispatch(p,held)
    -- Consume all component releases even if the callback opens another view.
    p.done=true
    local w=self:target()
    if not w or w~=p.target then self:resetLight(); return end
    local keys=p.keys
    if held then
        log.info("Spotlight v10 held",p.native and "HID++" or "timed",
            keys.next and "Next" or "",keys.back and "Back" or "",keys.light and "Top" or "",
            w.document and "book" or w.mode or w.name or "list")
    end
    if p.count==2 then
        self.lightUpAt=nil
        if not held or not keys.next then return end
        local ast=package.loaded.asterism
        if keys.light then
            if w.document then
                require("aleph_opening").goHome(w,downloaded)
            elseif w==route.board then downloaded(w) end
        elseif keys.back and ast and ast.navigation and ast.navigation.back then
            if w.document then ast.navigation.back(w)
            elseif w==route.board then ast.navigation.back(nil,w) end
        end
    elseif p.count==1 then
        if keys.light then return self:adjustLight(held) end
        self.lightUpAt=nil
        local d=keys.next and 1 or -1
        if w.document then
            if held then
                w:handleEvent(Event:new(d==1 and "GotoNextChapter" or "GotoPrevChapter"))
            else
                w:handleEvent(Event:new("GotoViewRel",d))
            end
        elseif menuList(w) then
            -- Both menu callbacks clamp the delta to the current result set.
            -- Do not request additional server feeds or walk through pages.
            if w.name=="aleph_cweb" then
                local view=w.stack and w.stack[#w.stack]
                if not view then return end
                if held then d=(d>0 and (view.count or 1) or 1)-(view.index or 1) end
            elseif held then d=d*2147483647 end
            if d~=0 then w:on_page_key(d) end
        else
            if held and w.mode=="home" then
                d=d*(w.boardPageCount and w:boardPageCount() or 1)
            elseif held then d=(d>0 and (w.page_count or 1) or 1)-(w.page or 1) end
            if d~=0 then w:boardFlip(d) end
        end
    end
end

function Remote:press(code,path,e)
    local d=direction[code]
    local key=d==1 and "next" or d==-1 and "back" or code==272 and "light"
    if self.testing then
        local t=self.testing
        -- Passive diagnostics: measure only overlapping reports. A remote
        -- emitting sequential synthetic taps cannot trigger a simultaneous hold.
        t.down=t.down or {}
        if key and e.value==1 then
            t.down[key]=e.stamp
        elseif key and e.value==0 and t.down[key] then
            if not e.native then
                local ms=math.floor((e.stamp-t.down[key])/1000)
                if ms>=0 then
                    t.durations=t.durations or {}
                    t.durations[key]=math.max(t.durations[key] or 0,ms)
                end
            end
            for other,start in pairs(t.down) do
                if other~=key and (key=="next" or other=="next") then
                    local dt=e.stamp-math.max(start,t.down[key])
                    if dt>=0 then
                        local name=(key=="light" or other=="light") and "lightPair" or "backPair"
                        t[name]=math.max(t[name] or 0,dt)
                    end
                end
            end
            t.down[key]=nil
        end
        if e.value==1 and #t.keys<12 then
            local action=d==1 and "Next" or d==-1 and "Back" or code==272 and "Light" or "Other"
            table.insert(t.keys,action..(e.native and " HOLD" or " ("..code..")"))
            log.info("Spotlight v10 test",path,code,action)
        end
        return
    end
    if not key then return end
    if not e.native and self.raw and self.raw.mask and self.raw.mask[code] then return end
    local w=self:target()
    if not w then
        if e.native and e.value==1 then log.info("Spotlight v10 ignored hold: screen covered or locked",key) end
        self:resetLight()
        return
    end
    local p=self.pending
    if p and p.target~=w then self:resetLight(); p=nil end
    local time=require("ui/time")
    local stamp=e.stamp
    if e.value==1 then
        if not p then p={target=w,keys={},count=0}; self.pending=p end
        if p.keys[key] then
            if not e.native or p.keys[key].native then return end
            -- Prefer the explicit report over an emulated key for the same button.
        else p.count=p.count+1 end
        p.keys[key]={path=path,code=code,native=e.native}
        p.native=e.native or p.native
        if key~="light" then self.lightUpAt=nil end
        UI.event_hook:execute("InputEvent")
        if p.count>2 then p.done=true end
        -- Overlap starts on the second down, regardless of order.
        local age=time.realtime()-stamp
        if age<0 or age>time.s(2) then age=0 end
        p.stamp=stamp
        -- HID++ already qualifies a hold in firmware. Give a second
        -- report one input poll to join it, without requiring a second hold.
        p.due=time.monotonic()+(p.native and 200000 or HOLD_US)-age
    elseif p and p.keys[key] and p.keys[key].path==path and p.keys[key].code==code then
        if not p.done then
            local elapsed=stamp-p.stamp
            if elapsed<0 and not p.native then self:resetLight(); return end
            self:dispatch(p,p.native or elapsed>=HOLD_US)
        end
        p.keys[key]=nil
        if not next(p.keys) and self.pending==p then self.pending=nil end
    end
end


function Remote:disconnect()
    Raw.close(self)
    for _,dev in ipairs(self.inputs or {}) do C.close(dev.fd) end
    self.inputs={}
end

function Remote:poll()
    self.scheduled=false
    if (self.pending or self.lightUpAt) and not self:target() then
        self:resetLight()
    end
    if #self.inputs==0 or self.recheck then
        self.recheck=false
        self:connect()
    end
    if self.testing and #self.inputs>0 then self.testing.found=true end
    local sources,edges,lost={},{},false
    for j=#self.inputs,1,-1 do
        local dev=self.inputs[j]
        local n=tonumber(C.read(dev.fd,self.buf,ffi.sizeof(self.buf)))
        local err=n<0 and ffi.errno() or 0
        if n==0 or (n<0 and err~=C.EAGAIN and err~=C.EINTR) then
            self:resetLight()
            lost=true
            C.close(dev.fd)
            table.remove(self.inputs,j)
            self.recheck=true
            log.info("Spotlight v10 detached",dev.path,err)
        elseif n > 0 then
            for i=0,math.floor(n/ffi.sizeof(self.buf[0]))-1 do
                local e = self.buf[i]
                if e.type==0 and e.code==3 then lost=true -- SYN_DROPPED
                elseif e.type==1 and (e.value==1 or e.value==0) then
                    -- Merge pointer and keyboard edges by event time before deciding
                    -- whether two buttons overlapped. Keep stable ordering on ties.
                    local k=direction[e.code]==1 and "next" or direction[e.code]==-1 and "back" or "light"
                    local owner=self.pending and self.pending.keys[k]
                    if (self.testing or not owner or owner.path==dev.path) and (not sources[e.code] or sources[e.code]==dev.path) then
                        sources[e.code]=dev.path
                        edges[#edges+1]={path=dev.path,code=e.code,value=e.value,stamp=eventTime(e),seq=#edges+1}
                    end
                end
            end
        end
    end
    if lost then
        self:resetLight()
        if self.testing then self.testing.down={} end
        Raw.close(self)
    else
        if self.raw then self.raw.mask=nil end
        Raw.poll(self,#edges>0)
        if not self.active then return end
    end
    if not lost and #edges>0 then
        table.sort(edges,function(a,b) return a.stamp<b.stamp or (a.stamp==b.stamp and a.seq<b.seq) end)
        for _,edge in ipairs(edges) do
            self:press(edge.code,edge.path,edge)
            if not self.active then return end
        end
    end
    if not self.active then return end
    local delay
    if #self.inputs>0 then
        delay=(self.raw and self.raw.wait and not self.raw.status) and 0.05 or 0.20
        -- Drain releases first. Use the existing poll, with one shortened
        -- interval at the deadline. Nothing extra runs on idle or suspend.
        if self.pending and not self.pending.done and not self.testing then
            local time = require("ui/time")
            local left = self.pending.due - time.monotonic()
            if left <= 0 then
                self:dispatch(self.pending,true)
                if not self.active then return end
            else
                delay = math.min(delay, math.max(0.001, time.to_s(left)))
            end
        end
    elseif self.testing then
        delay=1
    else
        self.misses=self.misses+1
        delay=retry[self.misses]
        if not delay then log.info("Spotlight v10 waiting for page change or input insertion") end
    end
    if delay then self.scheduled=true UI:scheduleIn(delay,self.tick) end
end

function Remote:onEvdevInputInsert()
    if not self.active then return end
    self.recheck=true
    if self.raw and self.raw.status then Raw.close(self) end
    if #self.inputs==0 then
        UI:unschedule(self.tick)
        self.scheduled=true
        self.misses=0
        UI:scheduleIn(0.35,self.tick)
    end
end

function Remote:onShowMenu()
    self:resetLight()
end

function Remote:onPageUpdate()
    self:resetLight()
    -- Once the bounded probe ends, check again during normal reading only.
    if self.active and not self.scheduled and #self.inputs==0 then
        self.scheduled=true
        UI:scheduleIn(0.2,self.tick)
    end
end

function Remote:startInput()
    if self.active then return end
    self.active = true
    self.misses = 0
    self:resetLight()
    self.actions,self.inputs={},{}
    self.recheck=false
    self.tick = function()
        if not self.active then return end
        local ok,err = pcall(self.poll,self)
        if not ok then
            self:stop()
            log.warn("Spotlight v10 stopped",err)
        end
    end
    self.buf = ffi.new("struct input_event[128]")
    self.scheduled=true
    self.tick()
end

function Remote:onReaderReady()
    if self.active or not self.ui.document or self.sleeping then return end
    route.reader=self
    local fm=route.fm
    if fm and fm~=self and fm.active then
        -- Hand off a functioning HID++ session. Keep one descriptor,
        -- cancel the old gesture and never carry a press into the reader.
        if not fm.testing and fm.raw and fm.raw.fd and not fm.raw.status then
            self.raw,fm.raw=fm.raw,nil
        end
        fm:stop()
    end
    log.info("Spotlight v10 reader ready")
    self:startInput()
end

function Remote:stop()
    self:resetLight()
    self.active = false
    self.scheduled=false
    if self.tick then UI:unschedule(self.tick) end
    if self.testing then
        local t=self.testing
        self.testing=nil
        UI:unschedule(t.finish)
        if t.dialog then UI:close(t.dialog) end
    end
    self:disconnect()
end
local MTK = require("spotlight_mtk")
local Info = require("ui/widget/infomessage")
local Confirm = require("ui/widget/confirmbox")
local function notice(text,seconds)
    UI:show(Info:new{text=text,timeout=seconds or 5})
end
local function failure(reason)
    log.warn("Spotlight v10 Bluetooth",reason)
    notice("Spotlight Bluetooth\n"..tostring(reason))
end
function Remote:init()
    self.ui.menu:registerToMainMenu(self)
    bind()
    if UI.nextTick then UI:nextTick(bind) end
    snapshot(self.ui.document and "opening book" or "file manager started")
    if not self.ui.document then
        route.fm=self
        syncLibrary()
        local ok,err=pcall(startupState)
        if not ok then log.warn("Spotlight v10 unable to check startup services",err) end
    end
end
function Remote:refreshInput()
    if self.active and self.raw and self.raw.fd and not self.raw.status and #self.inputs>0 then
        self.recheck=true
        self.raw.nextPass=nil
        return
    end
    if self.ui.document then
        self:stop()
        self:onReaderReady()
    elseif route.fm==self then self:stop(); bind(); syncLibrary() end
end

-- A passive 10-second test also works on Home. It never turns a page,
-- changes the frontlight, powers a radio or calls the Bluetooth service.
function Remote:testButtons()
    if MTK.pending or MTK.session then return notice("Bluetooth is busy.") end
    if self.testing then return end
    bind()
    self:resetLight()
    if self.active and (#self.inputs==0 or not self.scheduled or (self.raw and self.raw.status)) then self:stop() end
    if self.raw then self.raw.nextPass=nil end
    local t={keys={}}
    self.testing=t
    t.finish=function()
        if self.testing~=t then return end
        local status=summary(self.raw)
        self.testing=nil
        self:resetLight()
        if t.dialog then UI:close(t.dialog) end
        -- The test is passive. Return control to the foreground without
        -- disabling the very reporting flags we just verified.
        local text
        if #t.keys>0 then
            text="Received: "..table.concat(t.keys,", ")
            if t.backPair then text=text..("\nNext + Back overlap: %d ms"):format(t.backPair/1000) end
            if t.lightPair then text=text..("\nTop + Next overlap: %d ms"):format(t.lightPair/1000) end
        elseif t.found then
            text="Spotlight input opened. No button presses received."
        else
            text="No Spotlight input opened. Check the connection in stock Kobo."
        end
        if t.found then
            text=text.."\nHID++: "..status
            local ms=t.durations or {}
            if next(ms) then
                text=text.."\nKey ms (Top/Next/Back): "..(ms.light or "-").."/"..(ms.next or "-").."/"..(ms.back or "-")
            end
        end
        log.info("Spotlight v10 test result",text)
        if self.ui.document then
            if not self.active then self:onReaderReady() end
        else
            bind()
            syncLibrary()
            if route.fm~=self then self:stop() end
        end
        notice(text.."\nTap to dismiss before using the controls.",12)
    end
    t.dialog=Info:new{text="Test only. Actions paused.\nHold Top, Next and Back separately. Release each.\nTesting for 10 seconds…",dismissable=false}
    UI:show(t.dialog)
    UI:scheduleIn(10,t.finish)
    self:startInput()
end

function Remote:inputStatus()
    local present=snapshot("input status")
    local title=#present==0 and "No Spotlight input detected" or
        "Spotlight input present · "..#present.." device(s)"
    local dialog
    local function choose(fn)
        return function()
            UI:close(dialog)
            if fn then fn() end
        end
    end
    dialog=require("ui/widget/buttondialog"):new{title=title,buttons={
        {{text="Test buttons (10 s)",callback=choose(function() self:testButtons() end)}},
        {{text="Bluetooth details / refresh",callback=choose(function() self:quickAction("details") end)}},
        {{text="Close",callback=choose()}},
    }}
    UI:show(dialog)
end

function Remote:stopScan()
    if self.sample then UI:unschedule(self.sample) self.sample=nil end
    if self.finishScan then
        UI:unschedule(self.finishScan)
        self.finishScan=nil
        local session=self.session
        self.session=nil
        MTK.session=nil
        local ok,err=MTK.stopSession(session)
        if not ok then
            log.warn("Spotlight v10 StopDiscovery",err)
            return nil,err
        end
    end
    return true
end
function Remote:onSuspend()
    self.sleeping=true
    self.resetTicket=nil
    if MTK.pending and MTK.pending.owner==self then MTK.pending.owner=nil end
    self:stop()
    self:stopScan()
end
function Remote:onResume()
    self.sleeping=nil
    snapshot("resume")
    if self.ui.document then self:onReaderReady() else syncLibrary() end
end
function Remote:onCloseDocument()
    self:onSuspend()
    if route.reader==self then route.reader=nil; syncLibrary() end
end
function Remote:onCloseWidget()
    if route.fm==self then route.fm=nil end
    self:onCloseDocument()
end

-- Wait for the MediaTek call outside the UI loop. Only one request per tap.
function Remote:connectSaved(path)
    if MTK.pending then return notice("Already connecting…") end
    local util=require("ffi/util")
    local pid=util.runInSubProcess(function()
        local ok,err=MTK.action(path,"Connect")
        log.info("Spotlight v10 worker",ok and "request complete" or tostring(err))
    end)
    if not pid then return failure("Could not start connection task.") end
    local job={owner=self}
    MTK.pending=job
    local function check()
        if not util.isSubProcessDone(pid) then return UI:scheduleIn(0.5,check) end
        MTK.pending=nil
        if not job.owner then return end
        self:refreshInput()
        local list,err=MTK.devices()
        if not list then return failure(err) end
        for _,v in ipairs(list) do
            if v.path==path then
                if v.Connected then return notice("Spotlight connected. Close the panel and try a page turn.") end
                if v.Connected==false then return notice("Spotlight disconnected. Check whether it connects in the stock Kobo reader.") end
            end
        end
        notice("Spotlight connection could not be verified.")
    end
    UI:scheduleIn(0.5,check)
    notice("Connecting to Spotlight… Allow up to 25 seconds.")
end

function Remote:showDevices(scan)
    local list,err=MTK.devices()
    if not list then return failure(err) end
    local buttons={}
    for _,dev in ipairs(list) do
        local row=scan and scan[dev.path]
        local fresh=row and row.fresh
        if dev.Paired or dev.Connected or (scan and fresh) then
            local path=dev.path
            local suffix=path:sub(-5):gsub("_",":")
            local op=dev.Connected and "Disconnect" or (dev.Paired and "Connect" or "Pair")
            local label=op.." SPOTLIGHT ("..suffix..")"
            if fresh then label=label.." · live"
            elseif not dev.Connected then label=label..(scan and " · saved only" or " · saved") end
            local function act()
                if MTK.pending or MTK.session then return notice("Bluetooth is busy.") end
                if op=="Connect" then return self:connectSaved(path) end
                local ok,why=MTK.action(path,op)
                if not ok then return failure(why) end
                if op=="Pair" then
                    local updated=MTK.devices()
                    local paired=false
                    for _,v in ipairs(updated or {}) do
                        if v.path==path and v.Paired then
                            paired=true
                            if not v.Connected then
                                return self:connectSaved(path)
                            end
                        end
                    end
                    if not paired then return failure("Pairing not confirmed. Check device status.") end
                end
                self:refreshInput()
                notice(op.." request accepted. Check Bluetooth status.")
            end
            buttons[#buttons+1]={{text=label,callback=function()
                UI:close(self.deviceDialog)
                if op=="Pair" then
                    UI:show(Confirm:new{text="Pair with SPOTLIGHT "..path:sub(-17):gsub("_",":").."?",
                        ok_text="Pair",ok_callback=act})
                else act() end
            end}}
        end
    end
    if #buttons==0 then return notice("No confirmed Spotlight here. Use Scan all to inspect all devices.") end
    buttons[#buttons+1]={{text="Cancel",callback=function() UI:close(self.deviceDialog) end}}
    local title=scan and "Saved only = no live signal confirmed" or "Saved Spotlight"
    self.deviceDialog=require("ui/widget/buttondialog"):new{title=title,buttons=buttons}
    UI:show(self.deviceDialog)
end

-- All records are keyed by exact adapter object path. Only Spotlight is actionable.
local function usable(n) return n and n>-127 and n<0 end
local function observe(s,list,baseline)
    for _,d in ipairs(list) do
        local r=s.rows[d.path] or {}
        if baseline then r.base=d.rssi end
        if not baseline and usable(d.rssi) and d.rssi~=r.base then r.fresh=d.rssi end
        r.dev=d
        s.rows[d.path]=r
    end
    for path,ev in pairs(s.events) do
        local r=s.rows[path] or {dev={path=path,name=ev.name}}
        if ev.rssi then r.fresh=ev.rssi end
        r.events=ev.count
        s.rows[path]=r
    end
end
local function summary(s)
    local rows,n,signals={},0,0
    for path,r in pairs(s.rows) do
        local d=r.dev
        local name=(d.name or "Unnamed"):gsub("[%c]"," "):sub(1,26):gsub("[\194-\244][\128-\191]*$",function(v)
            return #v==(v:byte()<224 and 2 or v:byte()<240 and 3 or 4) and v or "…"
        end)
        if r.fresh then n=n+1 end
        signals=signals+(r.events or 0)
        local status=d.Connected and "connected" or r.fresh and ("live "..r.fresh.." dBm")
            or r.events and "event only" or "unverified"
        if d.match or (d.name or ""):upper()=="SPOTLIGHT" then
            log.info("Spotlight v10 scan result",path:sub(-5),status,"signals",r.events or 0)
        end
        rows[#rows+1]={key=(d.match and "0" or r.fresh and "1" or "2")..path,
            text=name.." · "..path:sub(-5):gsub("_",":")..(d.Paired and " · saved" or "").." · "..status}
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    local head=string.format("%d live / %d listed · %d events",n,#rows,signals)
    local state=s.lost and "bus lost" or s.parseError and "partial events" or s.mode
    local info="Discovery "..s.discovering.." · "..state
    log.info("Spotlight v10",head,info,s.radio)
    return head,info,rows
end

function Remote:report(s)
    local head,info,rows=summary(s)
    local text={head,info,s.radio,""}
    for _,r in ipairs(rows) do text[#text+1]=r.text end
    UI:show(require("ui/widget/textviewer"):new{title="Bluetooth scan",text=table.concat(text,"\n")})
end

function Remote:confirmReset(s)
    local target
    for _,r in pairs(s.rows) do
        if r.dev.match and r.dev.Paired then
            if target then return notice("Multiple saved Spotlights. Pairings preserved.") end
            target=r
        end
    end
    if not target or not target.fresh or target.dev.Connected~=false or s.lost then
        return notice("Reset locked. No verified live, disconnected saved Spotlight. Pairing preserved.")
    end
    local path=target.dev.path
    local stamp=os.time()
    UI:show(Confirm:new{
        text="Forget SPOTLIGHT "..path:sub(-17):gsub("_",":").."? This removes the working Kobo pairing. Re-pairing may fail. Cancel to keep it.",
        ok_text="Forget & scan",cancel_text="Keep pairing",
        ok_callback=function()
            local age=os.time()-stamp
            if age<0 or age>20 or MTK.pending or MTK.session or self.resetTicket~=s then
                return notice("Confirmation expired. Pairing preserved.")
            end
            self.resetTicket=nil
            local list=MTK.devices()
            for _,d in ipairs(list or {}) do
                if d.path==path and d.Paired and d.Connected==false then
                    local ok,why=MTK.forget(path)
                    if not ok then return failure(why) end
                    return self:scan("scan")
                end
            end
            notice("Device state changed. No removal requested.")
        end})
end

function Remote:scan(mode)
    if MTK.session then return notice("Scan in progress.") end
    local list,err=MTK.devices(true)
    if not list then return failure(err) end
    local s={rows={},events={},radio=MTK.radio(),discovering="unknown",ticks=0}
    observe(s,list,true)
    if mode=="find" then
        for _,d in ipairs(list) do
            if d.match and d.Connected then self:refreshInput() return notice("Spotlight already connected.") end
            if d.match and d.Paired then
                if s.target then return self:showDevices(false) end
                s.target=d.path
            end
        end
        if not s.target then return notice("No saved Spotlight. Use Scan / pair.") end
    end
    local ok,why=MTK.startSession(s)
    if not ok then return failure(why) end
    s.mode=s.bus and "live monitor" or "snapshots only"
    MTK.session=s
    self.session=s
    local function finish()
        if self.session~=s then return end
        MTK.drain(s)
        observe(s,{},false)
        local stopped,msg=self:stopScan()
        if not stopped then return failure(msg) end
        if mode=="diagnose" then return self:report(s) end
        summary(s)
        if mode=="reset" then self.resetTicket=s return self:confirmReset(s) end
        if mode=="scan" then return self:showDevices(s.rows) end
        local r=s.rows[s.target]
        if r.dev.Connected then self:refreshInput() return notice("Spotlight connected.") end
        if r.fresh and r.dev.Paired and not s.lost then return self:connectSaved(s.target) end
        notice("Saved Spotlight only. No fresh signal confirmed. Run Scan all.")
    end
    local function sample()
        if self.session~=s then return end
        s.ticks=s.ticks+1
        MTK.drain(s)
        if s.ticks==1 or s.ticks==5 then
            local value=MTK.discovering()
            if s.discovering~="true" then s.discovering=value end
            log.info("Spotlight v10 Discovering",value)
        end
        local devices,reason=MTK.devices(true)
        if not devices then self:stopScan() return failure(reason) end
        observe(s,devices,false)
        local row=s.rows[s.target]
        if row and (row.fresh or row.dev.Connected) then return finish() end
        UI:scheduleIn(1,self.sample)
    end
    local function safe(fn)
        return function()
            local success,reason=pcall(fn)
            if not success then self:stopScan() failure(reason) end
        end
    end
    self.sample=safe(sample)
    self.finishScan=safe(finish)
    UI:scheduleIn(1,self.sample)
    UI:scheduleIn(10,self.finishScan)
    notice(mode=="reset" and "Checking live signal before asking for confirmation…" or "Scanning for 10 seconds. Wake Spotlight now.")
end


function Remote:manage(op)
    if MTK.pending then return notice("Spotlight connection in progress…") end
    self.resetTicket=nil
    if MTK.session and MTK.session~=self.session then return notice("Scan in progress.") end
    local armed,why=MTK.arm()
    if not armed then return failure(why) end
    local stopped,err=self:stopScan()
    if not stopped and op~="off" then return failure(err) end
    if op=="on" or op=="off" then
        local ok,e=MTK.power(op=="on")
        if not ok then return failure(e) end
        if op=="off" then self:stop() else self:refreshInput() end
        return notice("Bluetooth "..op)
    end
    local on,e=MTK.powered()
    if on==nil then return failure(e) end
    if not on then return notice("Bluetooth is off.") end
    if op=="status" then
        self:refreshInput()
        local devices,reason=MTK.devices()
        if not devices then return failure(reason) end
        local lines={"Bluetooth on"}
        for _,d in ipairs(devices) do
            lines[#lines+1]="SPOTLIGHT "..d.path:sub(-5):gsub("_",":").."  "
                ..(d.Connected and "connected" or (d.Paired and "paired" or "unpaired"))
        end
        if #devices==0 then lines[2]="No Spotlight listed" end
        return notice(table.concat(lines,"\n"))
    end
    if op=="saved" then return self:showDevices(false) end
    return self:scan(op)
end

function Remote:quickAction(op)
            if op=="status" then return self:inputStatus() end
            if op=="find" and #nodes()>0 and not (MTK.pending or MTK.session) then
                self:refreshInput()
                return notice("Spotlight input present. Try a page in a book, or use Status → Test buttons.")
            end
            if op=="details" then op="status" end
            local function run()
                local ok,err=pcall(self.manage,self,op)
                if not ok then failure(err) end
            end
            if not MTK.confirmed or op=="off" then
                UI:show(Confirm:new{
                    text=(op=="off" and "Turn off Bluetooth for all devices?\n" or "")
                        .."Using Bluetooth management makes KOReader reboot the Kobo on exit to avoid a risky return to Nickel.",
                    ok_text="Continue",ok_callback=function() MTK.confirmed=true run() end})
            else run() end
end
function Remote:addToMainMenu(items)
    local function item(label,op)
        return {text=label,callback=function() self:quickAction(op) end}
    end
    items.spotlight={text="Bluetooth & Spotlight",sorting_hint="more_tools",sub_item_table={
        item("Input test / Bluetooth status","status"),
        item("Turn Bluetooth on","on"),
        item("Connect / disconnect saved Spotlight","saved"),
        item("Scan and pair Spotlight (10 s)","scan"),
        item("Turn Bluetooth off","off"),
        item("Find & connect saved Spotlight","find"),
        item("Scan all Bluetooth devices","diagnose"),
        item("Forget & re-pair (requires live signal)","reset"),
    }}
end
return Remote

