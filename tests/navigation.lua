-- Run in LuaJIT from the project folder. No USB dependency.
local base = assert(koreaderRoot)
package.path = base.."frontend/?.lua;"..base.."plugins/aleph.koplugin/?.lua"
local L = package.loaded
local function yes() return true end
local function noop() end
local function same(v) return v end
local function method(file,signature)
    local f=assert(io.open(base.."frontend/"..file..".lua","rb"))
    local s=f:read("*a"):gsub("\r\n","\n")
    f:close()
    local i=assert(s:find("function "..signature,1,true))
    local j=assert(s:find("\nend\n",i,true))
    assert(loadstring(s:sub(i,j+3)))()
end
local queue={}
UIManager={_window_stack={}, nextTick=function(_,cb) table.insert(queue,cb) end}
local ui=UIManager
function ui:show(w) table.insert(self._window_stack,{widget=w}) end
function ui:close(w) assert(self:getTopmostVisibleWidget()==w); table.remove(self._window_stack) end
for _,methodname in ipairs{"sendEvent","getTopmostVisibleWidget","tickAfterNext"} do
    method("ui/uimanager","UIManager:"..methodname.."(")
end
local function top() return ui:getTopmostVisibleWidget() end
local function tick() table.remove(queue,1)() end
L["ui/uimanager"]=ui
L["logger"]={warn=function(...) print(...) end,info=noop}
L["ui/geometry"]={new=function(_,o)return o end}
L["ui/font"]={}
L["ffi/blitbuffer"]={}
L["aleph_gettext"]=same
L["ffi/util"]={template=same}
L["datetime"]={secondsToHour=function()return "12:00" end}
L["aleph_prefs"]={VERSION="1.5.0"}
L["aleph_owner"]={summary=function()return "" end}
L["aleph_cweb"]={configured=yes,label=same}
L["ui/screensaver"]={}
L["ui/widget/screensaverwidget"]={init=noop}
L.dispatcher={registerAction=noop}
local callbacks={}
L.userpatch={registerPatchPluginFunc=function(k,f) assert(k=="aleph"); table.insert(callbacks,f) end}
local Screen={w=1072,h=1448,getWidth=function(s)return s.w end,getHeight=function(s)return s.h end,getDPI=function()return 300 end}
L.device={screen=Screen}

local root="/mnt/onboard"
local dir=root.."/Screenshots"
G_reader_settings={readSetting=function()return dir end,isTrue=noop}
local data={[root]="directory",[root.."/.adds"]="directory",[root.."/CWA"]="directory",
    [root.."/CWA/Sample.epub"]="sample",[root.."/System Volume Information"]="directory"}
local lfs={}
L["libs/libkoreader-lfs"]=lfs
function lfs.attributes(path,field)
    if not data[path] then return nil end
    local t={mode=data[path]=="directory" and "directory" or "file",modification=1750000000}
    return field and t[field] or t
end
function lfs.mkdir(p) assert(p==dir); data[p]="directory" end
function lfs.dir(p)
    assert(data[p]=="directory")
    local names={}
    for f in pairs(data) do
        local parent,n=f:match("^(.+)/([^/]+)$")
        if parent==p then table.insert(names,n) end
    end
    return coroutine.wrap(function() for _,n in ipairs(names)do coroutine.yield(n) end end)
end
local rawio=io.open
io.open=function(path,mode)
    if path:sub(1,1)~="/" then return rawio(path,mode) end
    assert(mode=="rb")
    if not data[path] then return nil end
    local i=1
    return {read=function(_,n)return data[path]:sub(i,i+n-1)end,
        seek=function(_,how,n)assert(how=="end"); i=#data[path]+1+n;return i-1 end,close=noop}
end
os.rename=function(a,b) assert(data[a] and not data[b]);data[b]=data[a];data[a]=nil;return true end
os.remove=function(a) assert(a:match("%.part$")); data[a]=nil end
local calls,fail=0,false
local png="\137PNG\r\n\26\n"..string.rep("x",42).."\0\0\0\0IEND\174\66\96\130"
function Screen:shot(p)
    assert(p:match("%.png.part$") and not data[p])
    calls=calls+1
    data[p]=fail and png:sub(1,20) or png
end
local W=require("ui/widget/widget")
local C=require("ui/widget/container/widgetcontainer")
local Browser=C:extend{onGesture=function()return false end}
local lib={books={{id=7,path=root.."/CWA/Sample.epub"}},visible=function(_,b)return b end,
    groups=noop,collections=noop,genres=noop}
local browser=Browser:new{plugin={ui={}},mode="home",local_library=lib,loadBookDetail=function(s,id)s.chosen=id end}
L.aleph_browser=Browser
local shot={onScreenshot=function()return "stock" end,handleEvent=function()return "native" end}
shot.onTapDiagonal=shot.onScreenshot
L["ui/widget/screenshoter"]=shot
local Page=W:extend{close=function(p)ui:close(p)end}
L.aleph_menu_page=Page

Menu=W:extend{updateItems=noop}
ImageViewer=W:extend{}
method("ui/widget/menu","Menu:switchItemTable(")
method("ui/widget/menu","Menu:onCloseAllMenus(")
method("ui/widget/imageviewer","ImageViewer:onClose(")
L["ui/widget/menu"]=Menu
L["ui/widget/imageviewer"]=ImageViewer
L["ui/widget/infomessage"]=W:extend{}
local B=require("aleph_board_metrics")
local function box(w,h)
    return {w=w or 0,h=h or 0,getSize=same,free=noop}
end
local function stack(o,rows)
    local h=0
    for _,r in ipairs(rows)do if r then h=h+r.h end end
    local pad=o.pad or {0,0,0,0}
    return box(o.w,o.h or h+pad[1]+pad[3])
end
local hits={}
L.aleph_board_ui={vstack=stack,hstack=function(o,rows)
    local h=0; for _,r in ipairs(rows) do h=math.max(h,r.h) end; return box(o.w,o.h or h) end,
    rect=box,box=function(o)return box(o.w,o.h)end,overlay=box,space=box,flex=function()return box()end,
    icon=function(_,s)return box(s,s)end,fitSize=function(_,o)return o.s end,
    text=function(_,o)return box(o.w or 30,math.ceil(B.px(o.s)*1.362))end,
    runs=function()return box(30,28)end,statusCluster=function()return box(170,55)end,
    hitMark=function()return #hits end,hitTrim=function(mark)while #hits>mark do table.remove(hits)end end,
    hit=function(child,a)table.insert(hits,a);return child end}
-- Append to the generated, in-memory Aleph harness. No access to user settings.
local build=assert(testRoot)
local event=require("ui/event")
table.pack=table.pack or function(...)return {n=select("#",...),...}end
L.datastorage={getDataDir=function()return "/test" end}
local oldDofile=dofile
dofile=function(p) return oldDofile((p:gsub("^/test/patches/",build.."/"))) end
 -- Synthetic device frames, real KOReader detector and touch handlers.
L["ffi/posix_h"]=true
L.logger.dbg=noop
L["ui/time"]={ms=same,timeval=same,huge=math.huge}
L.util={tableDeepCopy=function(t)local o={} for k,v in pairs(t) do o[k]=v end return o end}
L.optmath={round=function(x)return math.floor(x+0.5)end}
L["ui/geometry"]=dofile(base.."frontend/ui/geometry.lua")
Screen.DEVICE_ROTATED_CLOCKWISE=1
Screen.DEVICE_ROTATED_UPSIDE_DOWN=2
Screen.DEVICE_ROTATED_COUNTER_CLOCKWISE=3
function Screen:getTouchRotation()return self.mode or 0 end
function Screen:scaleByDPI(n)return n*2 end
local oldRead=G_reader_settings.readSetting
G_reader_settings.readSetting=noop
local Detector=require("device/gesturedetector")
G_reader_settings.readSetting=oldRead
Event=event
logger=L.logger
time=L["ui/time"]
_G.C={EV_ABS=3,EV_SYN=0,ABS_MT_SLOT=47,ABS_MT_TRACKING_ID=57,
    ABS_MT_POSITION_X=53,ABS_MT_POSITION_Y=54,SYN_REPORT=0,BTN_TOUCH=330,ABS_MT_TOOL_TYPE=55}
local codes=_G.C
Input={main_finger_slot=0,ev_slots={},disable_double_tap=true,snow_protocol=true}
for _,name in ipairs{"initMtSlot","getMtSlot","setMtSlot","setCurrentMtSlotChecked","setCurrentMtSlot",
 "setupSlotData","addSlot","newFrame","handleTouchEvSnow","handleTouchEv","handleKeyBoardEv","routeStylusEvents","gestureAdjustHook"} do
    method("device/input","Input:"..name.."(")
end
local timers={}
function Input:setTimeout(slot,key,cb) timers[slot..key]=cb end
function Input:clearTimeout(slot,key) timers[slot..key]=nil end
Input:newFrame()
local d=Detector:new{screen=Screen,input=Input,clock_id=1}
Input.gesture_detector=d
L.device.input=Input

local P={on=yes,v={corner="wide",reader="on",quick="center"},active=true,root="/test",home="/mnt/onboard",study={},quick=noop,note=noop}
L.asterism=P
L["aleph_local"]={}
L["aleph_file"]={}
L["ffi/sha2"]={}
dofile(build.."/2-zzz-asterism-files.lua")
dofile(build.."/asterism-tools.lua")
local basicQuick=P.quick
dofile(patch17)
local previous=ui.close
function ui:close(w)
    if w.onCloseWidget then w:handleEvent(event:new("CloseWidget")) end
    previous(self,w)
end
local closing,stock=0,0
local dialog=W:extend{}
function dialog:init()
    self[1]={}
    self.movable={ges_events={MovableHold={},MovableSwipe={}},dimen={y=0},alpha=0.7}
end
function dialog:onCloseWidget() closing=closing+1 end
function dialog:onGesture(g)
    if g.ges=="hold" and self.movable.ges_events.MovableHold then self.movable.alpha=0.7 end
    if g.ges=="tap" and g.outside then ui:close(self) end
end
L["ui/widget/buttondialog"]=dialog
local power={frontlightIntensity=function()return 42 end,frontlightWarmth=function()return 30 end,
    getCapacity=function()return 73 end,toNativeWarmth=function(_,v)return v/10 end}
L.device.getPowerDevice=function()return power end
local reader={document={},handleEvent=function()stock=stock+1;return true end}
local plugin={ui=reader}
local returned,settingsHits=0,0
local result={current_context={board_page=1},boardPageCount=function()return 2 end,updateItems=function()end}
function reader:onHome() returned=returned+1 end
L.aleph_opening={goHome=function(ui,cb) ui:onHome();P.navigation.page=1;cb(result);return true end}
function P.settings()settingsHits=settingsHits+1 end
function ui:scheduleIn(_,f) self:nextTick(f)end
browser.plugin=plugin
for i=1,2 do for _,cb in ipairs(callbacks) do cb(plugin) end end
local function send(g)ui:sendEvent(event:new("Gesture",g)) end
local function edge(direction,x)send{ges="swipe",direction=direction,pos={x=x or 535,y=15}} end
local function press(label)
    for _,row in ipairs(top().buttons) do
        for _,item in ipairs(row) do
            if item.text==label then item.callback();return end
        end
    end
    error("missing button "..label)
end
local function drain()while #queue>0 do tick() end end
local shown
local oldShot=Screen.shot
function Screen:shot(path) shown=top();oldShot(self,path) end
local function checkCapture(before,target)
    drain()
    assert(calls==before+1 and shown==target and top().text:find("Screenshot saved"))
    ui:close(top())
    assert(top()==target)
end
ui:show(browser)
do
    local fullQuick,oldHandler,oldSchedule=P.quick,reader.handleEvent,ui.scheduleIn
    assert(fullQuick~=basicQuick)
    local clock,events,scheduled=0,0,0
    time.s=function(s) return s*1000000 end
    time.boottime_or_monotonic=function() return clock end
    Screen.DEVICE_ROTATED_UPRIGHT=0
    function Screen:getRotationMode() return self.mode end
    function ui:scheduleIn() scheduled=scheduled+1 end
    function reader:handleEvent(e)
        events=events+1
        if e.handler=="onSetRotationMode" then Screen.mode=e.args[1] end
    end
    local function rotate(board,delay,expected)
        clock=clock+time.s(delay)
        local before,mode=events,Screen.mode
        P.quick(board,plugin)
        press("Rotate")
        assert(not P.panel and events==before)
        drain()
        assert(events==before+1 and Screen.mode==expected and scheduled==0,
            "Rotate from "..mode.." expected "..expected..", got "..Screen.mode)
    end
    for _,quick in ipairs{basicQuick,fullQuick} do
        P.quick=quick
        for _,target in ipairs{browser,reader} do
            local board=target==browser and browser or nil
            if not board then ui:show(reader) end
            Screen.mode=0
            rotate(board,0,3)
            rotate(board,3600,0)
            -- An unrelated action runs immediately while the window is open.
            local before=events
            P.quick(board,plugin)
            press("Night")
            drain()
            assert(events==before+1 and top()==target and Screen.mode==0)
            rotate(board,10,1)
            rotate(board,1,0)
            rotate(board,1,3)
            rotate(board,1,0)
            rotate(board,10.001,3)
            rotate(board,1,0)
            rotate(board,0.5,1)
            rotate(board,0.5,0)
            Screen.mode=2
            rotate(board,1,0)
            if not board then ui:close(reader) end
        end
    end
    P.quick,reader.handleEvent,ui.scheduleIn=fullQuick,oldHandler,oldSchedule
    Screen.mode,closing=nil,0
    print("PASS Rotate on both panels, Home and reader, CCW first, 10 s boundary, reset, no scheduled timer")
end
local function edge(direction,x)
 if direction=="south" and (not x or x>350) then P.quick(top()==browser and browser or nil,plugin)
 else send{ges="swipe",direction=direction,pos={x=x or 535,y=15}} end
end
edge("south")
local chip=top()
assert(chip==P.panel and chip[1].ignore=="height" and not chip.movable.alpha and not next(chip.movable.ges_events))
send{ges="hold",pos={x=555,y=30}}
send{ges="hold_release",pos={x=555,y=30}}
assert(top()==chip and not chip.movable.alpha)
press("More");drain();chip=P.panel;press("Panel shot")
checkCapture(0,chip)
press("Back");drain();press("Screenshot")
checkCapture(1,browser)
assert(not P.panel and closing==3)
do
    local oldmenu, oldattrs, oldviewer = P.menu, lfs.attributes, L["ui/widget/imageviewer"]
    local items
    function P.menu(_,label,opts) assert(label=="Tap maps · portrait");items=opts end
    function lfs.attributes(file,key)
        if key=="size" and file:match("asterism%-maps%-r17") then return 1024 end
        return oldattrs(file,key)
    end
    L["ui/widget/imageviewer"]={new=function(_,args) return args end}
    edge("south");press("More");drain();press("Tap maps");drain()
    assert(#items==4 and not P.panel)
    local labels={"01 - Single taps","02 - Touch and hold","03 - Two fingers","04 - Swipes"}
    local maps={"02 - Reader taps","04 - Touch and hold","01 - Two thumbs","03 - Swipes"}
    for i,item in ipairs(items) do
        assert(item[1]==labels[i])
        item[2]()
        local viewer=top()
        assert(viewer.file==P.root.."/data/asterism-maps-r17/"..maps[i]..".png")
        assert(viewer.modal and viewer.fullscreen and not viewer.with_title_bar)
        ui:close(viewer)
    end
    P.menu,lfs.attributes,L["ui/widget/imageviewer"]=oldmenu,oldattrs,oldviewer
    print("PASS four Tap maps, order, file selection and fullscreen viewer")
end
edge("south");press("↑ Close");assert(top()==browser and not P.panel)
edge("south");edge("north");assert(top()==browser and not P.panel)
edge("south");send{ges="tap",outside=true};assert(top()==browser and not P.panel)
edge("south");press("+ 10");drain();assert(top()==P.panel and top()~=browser)
edge("north")
assert(not P.panel)

stock=0
ui:show(reader)
edge("south")
assert(top()==P.panel and #ui._window_stack==3)
edge("north")
assert(top()==reader and not P.panel)
edge("south",28);assert(top()==reader)
print("PASS panel stays opaque, top anchor, hold, close and reopen, outside tap, up swipe, brightness rebuild, page vs panel PNG and reader pan")
assert(ui.asterism_thumbs)
local now,turns,taps,holds=0,0,0,0
function reader:handleEvent(e)
    local g=e.args[1]
    if g.ges=="tap" or g.ges=="swipe" then turns=turns+1 end
    if g.ges=="two_finger_tap" then taps=taps+1 end
    if g.ges=="hold" then holds=holds+1 end
    return true
end
local function frame(dt,...)
    now=now+dt
    local handler=Input.snow_protocol and Input.handleTouchEvSnow or Input.handleTouchEv
    local function emit(k,v)handler(Input,{type=3,code=k,value=v})end
    for _,pt in ipairs{...} do
        if not Input.snow_protocol then emit(47,pt[1]) end
        emit(57,pt[2] and pt[1] or -1)
        if pt[2] then
            emit(53,pt[2]);emit(54,pt[3])
            if pt[4] then emit(55,pt[4]) end
        end
    end
    for _,e in ipairs(handler(Input,{type=0,code=0,time=now})) do ui:sendEvent(e) end
end
local function fire(slot)
    local cb=timers[slot.."hold"]
    timers[slot.."hold"]=nil
    if cb then local g=cb();if g then send(d:adjustGesCoordinate(g)) end end
end
local function release()
    if Input.snow_protocol then
        Input:handleKeyBoardEv{code=codes.BTN_TOUCH,value=0}
        frame(80)
    else
        frame(40,{1})
        frame(40,{0})
    end
    assert(d.contact_count==0 and not next(timers))
end
local function pt(slot,x,y)
    local mode=Screen:getTouchRotation()
    if mode==1 then x,y=y,Screen.w-x
    elseif mode==2 then x,y=Screen.w-x,Screen.h-y
    elseif mode==3 then x,y=Screen.h-y,x end
    return {slot,x,y}
end
local function good(x,y,u,v,delay)
    local old,n,target=turns,calls,top()
    local a,b=pt(0,x,y),pt(1,u,v)
    if delay then frame(1,a);frame(delay,b) else frame(1,a,b) end
    assert(calls==n+1,"expected a screenshot on contact")
    frame(10,a,b)
    fire(0);fire(1)
    frame(620,pt(1,730,350))
    release()
    checkCapture(n,target)
    assert(turns==old)
end
local function ignore(x,y,u,v)
    local n=calls
    frame(1,pt(0,x,y),pt(1,u,v))
    release()
    assert(calls==n)
end
for mode=0,3 do
    Screen.mode=mode
    if mode%2==0 then Screen.w,Screen.h=1072,1448 else Screen.w,Screen.h=1448,1072 end
    local w,h=Screen.w,Screen.h
    local line=math.ceil(h*2/3)
    good(1,line,w-1,h-1)
    good(w/2-1,line,w/2,line,100)
    good(w*0.55,h*0.97,w*0.1,h*0.7,365)
    good(w*0.45,h*0.7,w*0.95,h*0.8,10)
    ignore(30,line-1,w-60,h-1)
    ignore(w/2-1,h-4,5,h-1)
    ignore(w/2,h-4,w-10,h-5)
    ignore(w/4,100,w*0.75,120);drain()
end
assert(taps==12 and turns==0,taps);drain();assert(returned==4,returned)
Screen.mode=0;Screen.w,Screen.h=1072,1448
ui._input_gestures_disabled=true;ignore(250,1080,780,1320);ui._input_gestures_disabled=false
L.device.screen_saver_mode=true;ignore(250,1080,780,1320);L.device.screen_saver_mode=false
P.v.corner="off";ignore(250,1080,780,1320)
P.v.corner="narrow";ignore(250,1080,780,1320);P.v.corner="wide"
local n=calls
frame(5,{0,250,1080});release()
frame(1,{0,780,1320});release()
assert(turns==2 and calls==n)
frame(5,{0,250,1080});fire(0);frame(510,{1,780,1320});release()
assert(holds==1 and calls==n)
frame(1,{0,140,1100},{1,800,1100},{2,815,600});release();assert(calls==n)
frame(1,{0,140,1100,1},{1,800,1100,0});release();assert(calls==n)
frame(1,{0,140,1100,0},{1,800,1100,0});release();checkCapture(n,reader)
ui:close(reader)
good(315,990,735,1050)
local nested=W:new{}
ui:show(nested);good(80,1340,550,1000);ui:close(nested)
edge("south");good(200,1060,905,1190);edge("north")
ui:show(reader)
Input.snow_protocol=false
good(390,1150,680,1100,150)
good(760,1100,240,1250)
ignore(80,700,650,1120)
local prev=calls
frame(20,{0,220,1300});frame(100,{0});frame(10,{1,850,1120});frame(110,{1})
assert(calls==prev and d.contact_count==0)
print("PASS both bottom thirds, all rotations, overlapping and staggered touches, long releases, one shot per pair, no turn")
print("PASS Home, reader, modal, quick panel, Snow and standard slots, same-side, above-boundary, separate taps, hold, three fingers, pen, lock, sleep, off")

assert(P.navigation.bound)
P.navigation.page=2
P.quick(nil,plugin);press("Asterism");drain();assert(settingsHits==1)
P.quick(nil,plugin);press("Return to menu");drain()
assert(returned==5 and result.current_context.board_page==2)
local function pair(a,b,c,e,delay)
 local hits=returned
 frame(5,pt(0,a,b));frame(delay or 10,pt(1,c,e));assert(hits==returned)
 release();drain();return returned-hits
end
for _,snow in ipairs{true,false} do
 Input.snow_protocol=snow
 for mode=0,3 do
  Screen.mode=mode
  if mode%2==0 then Screen.w,Screen.h=1072,1448 else Screen.w,Screen.h=1448,1072 end
  local w,h=Screen.w,Screen.h
  assert(pair(w/2-1,h/4-1,w/2,h/4-1,80)==1)
  assert(pair(50,20,w-50,50)==1)
  assert(pair(50,20,w-50,h/4)==0)
  assert(pair(50,20,w/2-1,50)==0)
  assert(pair(w/2,20,w-50,50)==0)
  L.device.screen_saver_mode=true;assert(pair(1,10,w-2,20)==0);L.device.screen_saver_mode=false
  ui._input_gestures_disabled=true;assert(pair(1,10,w-2,20)==0);ui._input_gestures_disabled=false
  local n=returned
  frame(5,pt(0,100,90),pt(1,w-100,90));frame(80,pt(0,320,100),pt(1,w-320,100));release();drain()
  assert(returned==n)
 end
end
print("PASS top quarter in all rotations, staggered overlap, both protocols, return to page 2, Asterism, pinch, same side, sleep and lock")

-- Extra release checks for non-primary slots and staggered lifts on Kobo.
Screen.mode=0;Screen.w,Screen.h=1072,1448
for _,snow in ipairs{true,false} do
    Input.snow_protocol=snow
    for _,ids in ipairs{{0,1},{0,2},{1,2},{2,0}} do
        for _,delay in ipairs{20,260,350} do
            local old,oldturns,oldshots=returned,turns,calls
            local a,b=ids[1],ids[2]
            frame(20,pt(a,145,240));frame(delay,pt(b,900,245))
            frame(6,pt(a,147,241),pt(b,898,247))
            assert(returned==old)
            if snow then release() else frame(40,{a});frame(70,{b}) end
            drain()
            assert(returned==old+1 and result.current_context.board_page==2)
            assert(turns==oldturns and calls==oldshots and d.contact_count==0)
        end
    end
    local old=returned
    local function start() frame(5,pt(0,145,240),pt(1,900,245)) end
    local function cancel() release(); drain(); assert(returned==old) end
    start();fire(0);cancel()
    start();frame(6,pt(2,480,140));if not snow then frame(20,{2}) end;cancel()
    frame(5,{0,140,210,1},{1,800,180,0});cancel()
    frame(5,{0,140,210,0},{1,800,180,0});frame(20,pt(0,400,210),pt(1,600,180));cancel()
    start();L.device.screen_saver_mode=true;cancel();L.device.screen_saver_mode=false
    start();ui._input_gestures_disabled=true;cancel();ui._input_gestures_disabled=false
    start();local modal=W:new{};ui:show(modal);cancel();ui:close(modal)
    local doc=reader.document;start();reader.document={};cancel();reader.document=doc
    P.v.reader="off";start();cancel();P.v.reader="on"
    start();release();ui:show(modal);drain();assert(returned==old);ui:close(modal)
    assert(pair(100,235,930,240)==1)
end
print("PASS non-primary slots, >300 ms contact, no extra turns, hold, third touch, stylus, modal, changed document, sleep and lock")
