from pathlib import Path
base=Path(__file__).resolve().parents[1] / "v0.6"
from lupa.luajit21 import LuaRuntime
lua=LuaRuntime()
lua.globals().folder=(base/'spotlight.koplugin').as_posix()
lua.execute(r"""
package.path=folder..'/?.lua;'..package.path
package.loaded.logger={info=function() end}
local m=require("spotlight_mtk")
package.loaded.device={model='Kobo_spaColour'}
os.getenv=function() return nil end
assert(not m.arm())
os.getenv=function() return 'v02' end
package.loaded['libs/libkoreader-lfs']={attributes=function() return nil end}
assert(not m.arm())
package.loaded['libs/libkoreader-lfs'].attributes=function() return 'char device' end
package.loaded['libs/libkoreader-lfs'].dir=function() return ipairs({}) end
assert(not m.arm())
package.loaded['libs/libkoreader-lfs'].dir=function() return string.gmatch("171","%d+") end
io.open=function(path,mode)
 if path:find("/proc/171/comm",1,true) then return {read=function() return "wmt_launcher" end,close=function() end} end
 if path:match("^/sys/") then return nil end
 assert(path=='/tmp/spotlight-v02-used' and mode=='w')
 return {write=function() return true end,close=function() return true end}
end
assert(m.arm())
local path='/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF'
local sample=[[
method return time=1
 object path "/org/bluez/hci0/dev_11_22_33_44_55_66"
 string "Name"
 variant string "Other"
 object path "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF"
 string "Name"
 variant string "SPOTLIGHT"
 string "Paired"
 variant boolean true
 string "Connected"
 variant boolean false
]]
local list=m.parse(sample)
assert(#list==1 and list[1].path==path and list[1].Paired and not list[1].Connected)
assert(not m.action(path..';','Pair') and not m.action(path,'Remove'))
local calls={}
local power=false
io.popen=function(cmd)
 assert(cmd:find('dbus-send --system --print-reply --reply-timeout=',1,true))
 calls[#calls+1]=cmd
 if cmd:find('Properties.Set',1,true) then power=cmd:find("boolean:true",1,true)~=nil end
 return {close=function() end,read=function()
 if cmd:match("GetManagedObjects") then return sample end
 return "method return time=3\n variant boolean "..tostring(power) end}
end
assert(m.power(true) and power and #calls==4 and calls[2]:match("Manager1.On"))
assert(m.power(true) and #calls==5)
assert(m.power(false) and not power and #calls==8)
assert(m.action(path,'Pair') and m.action(path,'Connect') and m.action(path,'Disconnect'))
assert(m.power(true))
local scheduled,shown
local tasks={}
local done=false
package.loaded['ffi/util']={runInSubProcess=function(fn) fn() return 23 end,isSubProcessDone=function(pid) assert(pid==23) return done end}
local widget={new=function(_,t) return t end,extend=function(_,t) return t end}
package.loaded['ui/widget/container/widgetcontainer']=widget
package.loaded['ui/widget/buttondialog']=widget
package.loaded['ui/widget/textviewer']=widget
package.loaded['ui/widget/infomessage']=widget
package.loaded['ui/widget/confirmbox']=widget
package.loaded['ui/uimanager']={show=function(_,w) shown=w end,close=function() end,
 scheduleIn=function(_,t,f) tasks[t]=f scheduled=f end,unschedule=function(_,f) for t,v in pairs(tasks) do if v==f then tasks[t]=nil end end scheduled=nil end}
package.loaded['ui/event']={}
package.loaded['ffi/linux_input_h']={}
package.loaded.logger={info=function() end,warn=function(_,e) error(e) end}
local p=dofile(folder..'/main.lua')
p.ui={}
local items={}
p:addToMainMenu(items)
local menu=items.spotlight.sub_item_table
menu[4].callback()
assert(shown.ok_callback and not scheduled)
shown.ok_callback()
assert(scheduled and calls[#calls]:match('StartDiscovery'))
p:onSuspend()
assert(not scheduled and calls[#calls]:match('StopDiscovery'))
menu[4].callback()
tasks[10]()
assert(not scheduled and calls[#calls-1]:match('StopDiscovery') and shown.buttons[1][1].text:match("Connect SPOTLIGHT.*saved only"))
assert(not m.pending)
local cached=sample
sample=sample:gsub("boolean true","boolean false")
p:manage("scan")
tasks[10]()
assert(shown.text:match("No confirmed"))
sample=cached
p:manage("saved")
assert(shown.buttons[1][1].text:match('Connect SPOTLIGHT'))
shown.buttons[1][1].callback()
assert(calls[#calls]:match('Device1.Connect'))
assert(m.pending and calls[#calls]:find('timeout=20000',1,true))
local n=#calls
p:manage("saved")
assert(n==#calls)
done=true
tasks[0.5]()
assert(not m.pending)
local old=sample
p:manage("find")
tasks[1]()
assert(not m.pending)
tasks[10]()
assert(not tasks[1] and calls[#calls]:match("StopDiscovery"))
p:manage("find")
sample=sample..' string "RSSI"\n variant int16 -48\n'
tasks[1]()
assert(not tasks[10] and not tasks[1] and m.pending and calls[#calls-1]:match("StopDiscovery") and calls[#calls]:match("Device1.Connect"))
sample=sample:gsub("boolean false","boolean true")
tasks[0.5]()
assert(shown.text:find("Spotlight connected") and not m.pending)
sample=old
p:manage("find")
p:onSuspend()
assert(not tasks[10] and not tasks[1] and calls[#calls]:match("StopDiscovery"))
sample=old:gsub("boolean true","boolean false")
p:manage("scan")
sample=sample..' string "RSSI"\n variant int16 -51\n'
tasks[1]()
tasks[10]()
assert(shown.buttons[1][1].text:find("Pair SPOTLIGHT"))
shown.buttons[1][1].callback()
assert(shown.ok_text=="Pair")
sample=old
assert(#m.parse(old,true)==2)
p:manage("diagnose")
tasks[1]()
tasks[10]()
assert(shown.text:find('Other') and shown.text:find('SPOTLIGHT') and shown.text:find('0 live'))
p:manage("reset")
sample=old..' string "RSSI"\n variant int16 -127\n'
tasks[1]() tasks[10]()
assert(shown.text:find("Reset locked"))
sample=old
p:manage("reset")
sample=old:gsub('string "Other"','string "Other"\n string "RSSI"\n variant int16 -53')
tasks[1]() tasks[10]()
assert(shown.text:find("Reset locked"))
sample=old
p:manage("reset")
sample=old..' string "RSSI"\n variant int16 -48\n'
tasks[1]() tasks[10]()
assert(shown.ok_text=="Forget & scan")
local stale=shown.ok_callback
p:onSuspend()
stale()
for _,cmd in ipairs(calls) do assert(not cmd:find("RemoveDevice")) end
print("PASS: unfiltered report, missing and unrelated signals, expired confirmation, no removal")
sample=old
p:manage("reset")
sample=old..' string "RSSI"\n variant int16 -48\n'
tasks[1]() tasks[10]()
shown.ok_callback()
assert(calls[#calls-2]:find("RemoveDevice objpath:"..path,1,true))
assert(calls[#calls]:match("StartDiscovery"))
p:onSuspend()
sample=old
print("PASS: signal change, cache-only timeout, background completion, duplicate suppression, scan cleanup and Pair prompt")
io.popen=function() return {read=function() return "Error org.freedesktop.DBus.Error.NoReply: timeout" end,close=function() end} end
local state,err=m.power(true)
assert(not state and err:match('NoReply'))
assert(err:find("Get - ",1,true))
local actions=0
local original=m.send
local response=sample
m.send=function(path,method,ms)
 if method:match("GetManagedObjects") then return response end
 actions=actions+1
 return original(path,method,ms)
end
local ok,why=m.action(path,"Connect")
assert(not ok and why:find("Connect - ",1,true) and why:find("Still disconnected") and actions==1)
response=sample:gsub("boolean false","boolean true")
assert(m.action(path,"Connect") and actions==2)
response=response:gsub("dev_AA","dev_BB")
ok,why=m.action(path,"Connect")
assert(not ok and why:find("absent") and actions==3)
response=sample:gsub("Connected","Other")
ok,why=m.action(path,"Connect")
assert(not ok and why:find("unavailable") and actions==4)
m.send=original
ok,why=m.action(path,"Connect")
assert(not ok and why:find("Status check failed"))
print('PASS: connection confirmation and no duplicate requests')
print('PASS: guard, device filtering, power, action validation, menu, scan timeout, suspend, timeout handling')
""")
