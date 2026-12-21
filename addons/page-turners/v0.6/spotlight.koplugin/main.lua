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
    log.info("Spotlight v06",label,#paths>0 and table.concat(paths,",") or "no Spotlight input")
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
    log.info("Spotlight v06 at startup: btservice",seen.btservice or false,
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
                log.warn("Spotlight v06 open failed",path,ffi.errno())
            else
                local name=ffi.new("char[128]")
                local n=C.ioctl(fd,0x80804506,name) -- EVIOCGNAME(128)
                if n>0 and n<128 and isSpotlight(ffi.string(name)) then
                    table.insert(self.inputs,{path=path,fd=fd})
                    self.misses=0
                    log.info("Spotlight v06 attached",path)
                else
                    local err=ffi.errno()
                    C.close(fd)
                    log.warn("Spotlight v06 identity check failed",path,n,err)
                end
            end
        end
    end
end

function Remote:press(code,path)
    local d=direction[code]
    if self.testing then
        local t=self.testing
        if #t.keys<12 then
            local action=d==1 and "Next" or d==-1 and "Back" or code==272 and "Light" or "Other"
            table.insert(t.keys,action.." ("..code..")")
            log.info("Spotlight v06 test",path,code,action)
        end
        return
    end
    if not self.ui.document then return end
    local visible = UI:getTopmostVisibleWidget() == self.ui
    if self.seen[code]~=visible then
        log.info("Spotlight v06 key",path,code,"reader visible",visible)
        self.seen[code]=visible
    end
    if not visible then return end
    if d or code == 272 then -- BTN_LEFT
        UI.event_hook:execute("InputEvent")
        local result=self.ui:handleEvent(d and Event:new("GotoViewRel",d) or Event:new("ToggleFrontlight"))
        if not self.actions[code] then
            self.actions[code]=true
            log.info("Spotlight v06 dispatched",code,d or "light","handler returned",tostring(result))
        end
    end
end

function Remote:disconnect()
    for _,dev in ipairs(self.inputs or {}) do C.close(dev.fd) end
    self.inputs={}
end

function Remote:poll()
    self.scheduled=false
    if #self.inputs==0 or self.recheck then
        self.recheck=false
        self:connect()
    end
    if self.testing and #self.inputs>0 then self.testing.found=true end
    local sources={}
    for j=#self.inputs,1,-1 do
        local dev=self.inputs[j]
        local n=tonumber(C.read(dev.fd,self.buf,ffi.sizeof(self.buf)))
        local err=n<0 and ffi.errno() or 0
        if n==0 or (n<0 and err~=C.EAGAIN and err~=C.EINTR) then
            C.close(dev.fd)
            table.remove(self.inputs,j)
            self.recheck=true
            log.info("Spotlight v06 detached",dev.path,err)
        elseif n > 0 then
            for i=0,math.floor(n/ffi.sizeof(self.buf[0]))-1 do
                local e = self.buf[i]
                -- EV_KEY down only. Some composite devices mirror the same
                -- press on multiple nodes. Keep repeated taps on one node.
                if e.type==1 and e.value==1 and (not sources[e.code] or sources[e.code]==dev.path) then
                    sources[e.code]=dev.path
                    self:press(e.code,dev.path)
                    if not self.active then return end
                end
            end
        end
    end
    if not self.active then return end
    local delay
    if #self.inputs>0 then
        delay=0.20
    elseif self.testing then
        delay=1
    else
        self.misses=self.misses+1
        delay=retry[self.misses]
        if not delay then log.info("Spotlight v06 waiting for page change or input insertion") end
    end
    if delay then self.scheduled=true UI:scheduleIn(delay,self.tick) end
end

function Remote:onEvdevInputInsert()
    if not self.active then return end
    self.recheck=true
    if #self.inputs==0 then
        UI:unschedule(self.tick)
        self.scheduled=true
        self.misses=0
        UI:scheduleIn(0.35,self.tick)
    end
end

function Remote:onPageUpdate()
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
    self.seen,self.actions,self.inputs={},{},{}
    self.recheck=false
    self.tick = function()
        if not self.active then return end
        local ok,err = pcall(self.poll,self)
        if not ok then
            self:stop()
            log.warn("Spotlight v06 stopped",err)
        end
    end
    self.buf = ffi.new("struct input_event[128]")
    self.scheduled=true
    self.tick()
end

function Remote:onReaderReady()
    if self.active or not self.ui.document then return end
    log.info("Spotlight v06 reader ready")
    self:startInput()
end

function Remote:stop()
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
local function notice(text)
    UI:show(Info:new{text=text,timeout=5})
end
local function failure(reason)
    log.warn("Spotlight v06 Bluetooth",reason)
    notice("Spotlight Bluetooth\n"..tostring(reason))
end
function Remote:init()
    self.ui.menu:registerToMainMenu(self)
    snapshot(self.ui.document and "opening book" or "file manager started")
    if not self.ui.document then
        local ok,err=pcall(startupState)
        if not ok then log.warn("Spotlight v06 unable to check startup services",err) end
    end
end
function Remote:refreshInput()
    if self.ui.document then
        self:stop()
        self:onReaderReady()
    end
end

-- A passive 10-second test also works on Home. It never turns a page,
-- changes the frontlight, powers a radio or calls the Bluetooth service.
function Remote:testButtons()
    if MTK.pending or MTK.session then return notice("Bluetooth is busy.") end
    self:stop()
    local t={keys={}}
    self.testing=t
    t.finish=function()
        if self.testing~=t then return end
        self:stop()
        local text
        if #t.keys>0 then
            text="Received: "..table.concat(t.keys,", ")
        elseif t.found then
            text="Spotlight input opened. No button presses received."
        else
            text="No Spotlight input opened. Check the connection in stock Kobo."
        end
        log.info("Spotlight v06 test result",text)
        if self.ui.document then self:onReaderReady() end
        notice(text)
    end
    t.dialog=Info:new{text="Press Next and Back on the Spotlight.\nTesting for 10 seconds…",dismissable=false}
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
            log.warn("Spotlight v06 StopDiscovery",err)
            return nil,err
        end
    end
    return true
end
function Remote:onSuspend()
    self.resetTicket=nil
    if MTK.pending and MTK.pending.owner==self then MTK.pending.owner=nil end
    self:stop()
    self:stopScan()
end
function Remote:onResume()
    snapshot("resume")
    if self.ui.document then self:onReaderReady() end
end
Remote.onCloseDocument = Remote.onSuspend
Remote.onCloseWidget = Remote.onSuspend

-- Wait for the MediaTek call outside the UI loop. Only one request per tap.
function Remote:connectSaved(path)
    if MTK.pending then return notice("Already connecting…") end
    local util=require("ffi/util")
    local pid=util.runInSubProcess(function()
        local ok,err=MTK.action(path,"Connect")
        log.info("Spotlight v06 worker",ok and "request complete" or tostring(err))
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
            log.info("Spotlight v06 scan result",path:sub(-5),status,"signals",r.events or 0)
        end
        rows[#rows+1]={key=(d.match and "0" or r.fresh and "1" or "2")..path,
            text=name.." · "..path:sub(-5):gsub("_",":")..(d.Paired and " · saved" or "").." · "..status}
    end
    table.sort(rows,function(a,b) return a.key<b.key end)
    local head=string.format("%d live / %d listed · %d events",n,#rows,signals)
    local state=s.lost and "bus lost" or s.parseError and "partial events" or s.mode
    local info="Discovery "..s.discovering.." · "..state
    log.info("Spotlight v06",head,info,s.radio)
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
            log.info("Spotlight v06 Discovering",value)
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

