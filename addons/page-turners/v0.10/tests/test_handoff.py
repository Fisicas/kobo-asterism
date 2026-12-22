"""LuaJIT simulation of the plugin with Linux input and KOReader's UI mocked."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
from lupa.luajit21 import LuaRuntime

lua = LuaRuntime()
lua.globals().folder = (root / "spotlight.koplugin").as_posix()
lua.execute(r"""
package.path=folder..'/?.lua;'..package.path
local ffi=require('ffi')
ffi.cdef[[struct input_event {struct {int tv_sec,tv_usec;} time; unsigned short type,code; int value;};]]
local C={O_RDONLY=0,O_NONBLOCK=2048,O_CLOEXEC=524288,EAGAIN=11,EINTR=4}
local names={[0]="gpio-keys",[2]="Unknown Keyboard"}
local fds,keys,err,change,warns={},{},0,false,0
local function file(s) return {read=function() return s end,close=function() end} end
io.open=function(path,mode)
    assert(not mode or mode=="r")
    if path=="/proc/1/comm" then return file("btservice") end
    local i=tonumber(path:match("^/sys/class/input/event(%d+)/device/name$"))
    assert(i,path)
    if names[i] then return file(names[i]) end
end
io.popen=function() error("passive input must not use D-Bus or shell") end
function C.open(path,flags)
    local i=tonumber(path:match("^/dev/input/event(%d+)$"))
    assert(names[i]:upper()=="SPOTLIGHT" and flags==526336)
    assert(not fds[i])
    fds[i]=true
    return i+100
end
function C.ioctl(fd,req,name)
    assert(req==0x80804506)
    local n=change and "other" or names[fd-100]
    ffi.copy(name,n)
    return #n+1
end
function C.close(fd)
    assert(fds[fd-100])
    fds[fd-100]=nil
end
function C.read(fd,b,n)
    local i=fd-100
    assert(fds[i])
    if not names[i] then err=19 return -1 end
    if not keys[i] then err=11 return -1 end
    local q=keys[i]
    keys[i]=nil
    for k,v in ipairs(q) do b[k-1]={{0,0},1,v[1],v[2] or 1} end
    return #q*ffi.sizeof(b[0])
end
package.loaded.ffi=setmetatable({C=C,errno=function() return err end},{__index=ffi})
package.loaded["libs/libkoreader-lfs"]={
    attributes=function() return "char device" end,
    dir=function() return string.gmatch("1","%d+") end,
}
package.loaded["ffi/linux_input_h"]=true
package.loaded.logger={info=function() end,warn=function(s)
    assert(s:find("identity check failed"),s)
    warns=warns+1
end}
local widget={new=function(_,w) return w end,extend=function(_,w) return w end}
for _,module in ipairs({"container/widgetcontainer","infomessage","confirmbox","buttondialog"}) do
    package.loaded["ui/widget/"..module]=widget
end
local shown,top,actions,tasks,activity=nil,nil,{},{},0
local ui={menu={registerToMainMenu=function() end},handleEvent=function(_,e)
    table.insert(actions,e)
    return true
end}
package.loaded["ui/uimanager"]={
    show=function(_,w) shown=w end,
    close=function(_,w) if shown==w then shown=nil end end,
    getTopmostVisibleWidget=function() return top end,
    event_hook={execute=function(_,key) assert(key=="InputEvent") activity=activity+1 end},
    scheduleIn=function(_,delay,fn) assert(not tasks[fn]) tasks[fn]=delay end,
    unschedule=function(_,fn) tasks[fn]=nil end,
}
package.loaded["ui/event"]={new=function(_,s,d) return s..(d or '') end}
package.loaded['ui/time']={s=function(x) return x*1000000 end,us=function(x) return x end,monotonic=function() return 0 end,realtime=function() return 0 end}
local light=50
package.loaded.device={model='Kobo_spaColour',getPowerDevice=function() return {
 frontlightIntensity=function() return light end,setIntensity=function(_,v) light=v end} end}
local p=dofile(folder.."/main.lua")
p.ui=ui
local function run(delay)
    for fn,d in pairs(tasks) do
        if d==delay then tasks[fn]=nil fn() return end
    end
    error("missing timer "..delay)
end
local function idle()
    assert(not next(tasks) and not next(fds))
end
p:init()
idle()
p:quickAction("status")
assert(shown.title:find("No Spotlight"))
shown.buttons[1][1].callback()
run(1) run(10)
assert(shown.text:find("No Spotlight input opened"))
idle()
names[7]="SPOTLIGHT"
p:quickAction("status")
assert(shown.title:find("present"))
shown.buttons[1][1].callback()
keys[7]={{106},{105},{272},{44}}
run(0.2) run(10)
assert(shown.text:find("Next %(106%)") and shown.text:find("Back %(105%)") and shown.text:find("Other %(44%)"))
assert(#actions==0 and activity==0)
idle()
p:testButtons()
p:onSuspend()
idle()
p:onResume()
idle()
print("PASS File manager tests: absent, actual codes, suspend, no page moves, no radio commands")
ui.document=true top=ui
names[7]=nil
p:onReaderReady()
run(1) run(2) run(4)
names[19]="Spotlight"
run(8)
assert(fds[19])
keys[19]={{108},{108,2},{108,0},{103},{103,0},{272},{272,0}}
run(0.2)
assert(light==40)
assert(table.concat(actions,",")=="GotoViewRel1,GotoViewRel-1")
top={}
keys[19]={{105}} run(0.2)
assert(activity==3)
top=ui
names[19]=nil run(0.2)
for _,d in ipairs({1,2,4,8,15,30}) do run(d) end
idle()
names[8]="SPOTLIGHT"
p:onPageUpdate() p:onPageUpdate() run(0.2)
assert(fds[8])
names[9]="SPOTLIGHT"
p:onEvdevInputInsert("/dev/input/event9") run(0.2)
assert(fds[9])
keys[8]={{106},{106,0}} keys[9]={{106},{106,0},{106},{106,0}}
run(0.2)
assert(#actions==4 and activity==5)
p:onSuspend()
idle()
change=true
p:onResume()
assert(warns==2 and not next(fds))
change=false
p:onEvdevInputInsert("/dev/input/event9") run(0.35)
assert(fds[9] and fds[8])
p:quickAction("find")
assert(shown.text:find("input present"))
p:testButtons()
keys[9]={{105}} run(0.2) run(10)
assert(#actions==4 and fds[9])
keys[9]={{104},{104,0}} run(0.2)
assert(#actions==5 and actions[5]=="GotoViewRel-1")
p:onCloseDocument()
idle()
print("PASS late attachment, overlays, bounded retries, hotplug, two nodes, descriptor reuse, live book test, close")
""")
