from pathlib import Path
import os
kr = Path(os.environ['KOREADER_TEST_ROOT']).resolve()
root=Path(__file__).resolve().parents[1]
from lupa.luajit21 import LuaRuntime
lua=LuaRuntime()
lua.globals().folder=(root/'spotlight.koplugin').as_posix()
lua.globals().ko=kr.as_posix()
lua.execute(r"""
package.path=folder..'/?.lua;'..package.path
local ffi=require('ffi')
ffi.cdef[[struct timeval {long tv_sec; long tv_usec;};struct input_event {struct timeval time; unsigned short type,code; int value;};]]
local C={O_RDONLY=0,O_NONBLOCK=2048,O_CLOEXEC=524288,EAGAIN=11,EINTR=4}
local us,queue,top,tick,delay,unplug=20000000000000,{},true,nil,nil,false
local pages,hw,activity={}, {},0
function C.open() return 5 end
function C.ioctl(fd,req,name) ffi.copy(name,'SPOTLIGHT') return 10 end
function C.close(fd) assert(fd==5) end
function C.read(fd,b,n)
    if unplug then return 0 end
    if #queue==0 then return -1 end
    for i,v in ipairs(queue) do b[i-1]={{math.floor(v[1]/1e6),v[1]%1e6},v[2],v[3],v[4]} end
    local total=#queue*ffi.sizeof(b[0]);queue={};return total
end
io.open=function(path) return {read=function() return path:match('event3/') and 'SPOTLIGHT' or 'other' end, close=function() end} end
package.loaded.ffi=setmetatable({C=C,errno=function() return 11 end},{__index=ffi})
package.loaded['ffi/linux_input_h']=true
package.loaded['ui/widget/container/widgetcontainer']={extend=function(_,x) return x end}
package.loaded.logger={info=function() end,dbg=function() end,warn=function(s,e) error(tostring(s)..tostring(e)) end}
local reader={document=true,handleEvent=function(_,e) assert(e[1]=='GotoViewRel');table.insert(pages,e[2]) end}
local UI={
 getTopmostVisibleWidget=function() if top then return reader end end,
 event_hook={execute=function(_,s) assert(s=='InputEvent');activity=activity+1 end},
 scheduleIn=function(_,dt,f) assert(not tick and dt>0);tick=f;delay=dt end,unschedule=function() tick=nil end}
package.loaded['ui/uimanager']=UI
package.loaded['ui/event']={new=function(_,s,d) return {s,d} end}
package.loaded['ui/widget/infomessage']={}
package.loaded['ui/widget/confirmbox']={}
package.loaded['ui/time']={s=function(x) return x*1e6 end,us=function(x) return x end,
 to_s=function(x) return x/1e6 end,monotonic=function() return us-1e12 end,realtime=function() return us end}
for _,mod in ipairs({'optmath','device/kobo/nickel_conf','device/sysfs_light','ffi/rtc'}) do package.loaded[mod]={} end
package.loaded['device/generic/powerd']=dofile(ko..'/frontend/device/generic/powerd.lua')
local power=dofile(ko..'/frontend/device/kobo/powerd.lua')
local device={model='Kobo_spaColour',getPowerDevice=function() return power end,
 hasFrontlight=function() return true end,hasNaturalLightMixer=function() return true end}
package.loaded.device=device
power.device=device
power.fl={setBrightness=function(_,x) assert(x>=0 and x<=100);hw[#hw+1]=x end}
power.fl_warmth=31
power.fl_intensity=35;power.hw_intensity=35;power.is_fl_on=true
local remote=dofile(folder..'/main.lua')
remote.ui=reader
remote:onReaderReady()
local function poll(dt)
 us=us+(dt or 200000)
 local f=tick;tick=nil;f();assert(tick and remote.active)
end
local function level(x)
 assert(power:frontlightIntensity()==x,('expected %d got %d'):format(x,power:frontlightIntensity()))
 assert(power.fl_warmth==31)
end
local function pair(at,duration)
 queue[#queue+1]={at,1,272,1};queue[#queue+1]={at+duration,1,272,0}
end
local function tap(x)
 pair(us,80000);poll();level(x)
end
for _,x in ipairs({25,15,5,0,10,20,30}) do tap(x) end
assert(#hw==7 and #pages==0 and activity==7)
queue={{us,1,106,1},{us+1,1,106,2},{us+2,1,106,0}};poll()
tap(20);tap(10);tap(0);tap(10);tap(20)
queue={{us,1,105,1},{us+10,1,105,0}};poll();tap(10)
assert(#pages==2 and pages[1]==1 and pages[2]==-1)
tap(0);tap(10);tap(20);remote:onPageUpdate();tap(10)
tap(0);tap(10);tap(20);top=false;poll();tap(20);top=true;tap(10)
tap(0);tap(10);tap(20);remote:onShowMenu();tap(10)
tap(0);tap(10);tap(20);power:setIntensity(56);tap(46)
print('PASS 10-point steps, partial last step, Forward/Back, touch page, menu, hidden reader, external adjustment')
local count=#hw
queue={{us,1,272,1}};poll(175000)
level(46)
for j=1,1 do queue={{us,1,272,2}};poll() end
level(46);assert(math.abs(delay-.175)<0.00001)
poll(175000);level(0)
queue={{us,1,272,2},{us+10,1,272,0}};poll()
level(0);assert(#hw==count+1)
pair(us,1500000);poll(1600000);level(100);tap(90);pair(us,550000);poll(1100000);level(0)
tap(10);tap(20)
pair(us,549999);poll(1350000);level(30)
pair(us,550000);poll(1300000);level(0)
pair(us,20000);pair(us+57000,21000);poll();level(20)
print('PASS held off before release, repeat suppression, no release bounce, off hold to full then dim, queued 549999/550000 us, rapid taps')
for n=30,100,10 do tap(n) end
count=#hw;tap(100);tap(100);assert(#hw==count)
remote:onPageUpdate();tap(90)
queue={{us,1,272,1}};poll();top=false;poll();top=true;queue={{us,1,272,0}};poll();level(90)
queue={{us,1,272,1},{us+1,1,106,1},{us+2,1,272,0}};poll();level(90)
queue={{us,1,272,1},{us+1,0,3,0},{us+2,1,272,0}};poll();level(90)
queue={{us,1,272,1}};poll();remote:onSuspend();assert(not tick);us=us+3000000;remote:onResume()
queue={{us,1,272,0}};poll();level(90)
queue={{us,1,272,1}};poll();unplug=true;poll();assert(not remote.pending);level(90)
unplug=false;remote:onCloseDocument();assert(not tick)
print('PASS 100% clamp, canceled press on menu/page/input loss/sleep/unplug, original Kobo power methods and mock hardware')
""")
