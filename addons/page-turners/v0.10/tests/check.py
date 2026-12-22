from pathlib import Path
root = Path(__file__).resolve().parents[1]
from lupa.luajit21 import LuaRuntime
lua = LuaRuntime()
lua.globals().folder = (root/'spotlight.koplugin').as_posix()
lua.execute("""
local ffi=require('ffi')
ffi.cdef[[struct input_event {struct {int tv_sec,tv_usec;} time; unsigned short type,code; int value;};]]
local C={O_RDONLY=0,O_NONBLOCK=2048,O_CLOEXEC=524288,EAGAIN=11}
local closed,active,queue=0,true,{}
function C.open(path,flags) assert(path=='/dev/input/event7' and flags==526336) return 12 end
function C.ioctl(fd,req,name) assert(req==0x80804506) ffi.copy(name,'SPOTLIGHT') return 10 end
function C.close(fd) assert(fd==12) closed=closed+1 end
function C.read(fd,b,n)
    for i,v in ipairs(queue) do b[i-1]={{0,0},unpack(v)} end
    if #queue==0 then return -1 end
    return #queue*ffi.sizeof(b[0])
end
io.open=function(path) return {read=function() return path:match('event7/') and 'SPOTLIGHT' or 'other' end, close=function() end} end
package.loaded.ffi=setmetatable({C=C,errno=function() return 11 end},{__index=ffi})
package.loaded['ffi/linux_input_h']=true
package.loaded['ui/widget/container/widgetcontainer']={extend=function(_,x) return x end}
package.loaded.logger={info=function() end,warn=function(_,e) error(e) end}
local sent={}
local reader={handleEvent=function(_,e) table.insert(sent,e) end}
local tick
package.loaded['ui/uimanager']={
    getTopmostVisibleWidget=function() if active then return reader end end,
    event_hook={execute=function(_,s) assert(s=='InputEvent') end},
    scheduleIn=function(_,delay,f) tick=f end,unschedule=function() tick=nil end}
package.loaded['ui/event']={new=function(_,s,d) return s..(d or '') end}
assert(dofile(folder..'/_meta.lua').fullname)
package.path=folder..'/?.lua;'..package.path
package.loaded.device={model='Kobo_spaColour'}
package.loaded['ui/widget/infomessage']={}
package.loaded['ui/widget/confirmbox']={}
package.loaded['ui/time']={s=function(x) return x*1000000 end,us=function(x) return x end,monotonic=function() return 0 end,realtime=function() return 0 end}
local light=50
package.loaded.device={model='Kobo_spaColour',getPowerDevice=function() return {
 frontlightIntensity=function() return light end,setIntensity=function(_,v) light=v end} end}
local p=dofile(folder..'/main.lua')
p.ui=reader; reader.document=true
p:onReaderReady()
tick()
queue={{1,106,1},{1,106,2},{1,106,0},{1,105,1},{1,105,0},{1,272,1},{1,272,0},{2,0,1},{1,109,1},{1,109,0},{1,104,1},{1,104,0},{1,42,1}}
tick()
active=false
tick()
assert(light==40)
assert(table.concat(sent,',')=='GotoViewRel1,GotoViewRel-1,GotoViewRel1,GotoViewRel-1')
p:onSuspend()
assert(not tick and closed==1)
p:onResume()
tick()
p:onCloseDocument()
assert(not tick and closed==2)
print(jit.version,'PASS')
""")
