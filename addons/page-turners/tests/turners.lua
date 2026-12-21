-- Linux sysfs, ioctl, evdev and KOReader UI fixtures. All identifiers synthetic.
package.path = folder .. "/?.lua;" .. package.path
local ffi = require("ffi")
ffi.cdef[[struct input_event {int sec,usec; unsigned short type,code; int value;};]]
local C = {O_RDONLY=0, O_NONBLOCK=2048, O_CLOEXEC=524288, EAGAIN=11, EINTR=4}
local fd, err, keys, swap, changed, opens = nil, 11, nil, false, false, 0
local function device(name, uid, bus)
    return {name=name, uniq=uid, ["id/bustype"]=bus or "0005", ["id/vendor"]="000d",
        ["id/product"]="0010", ["id/version"]="0001", ["capabilities/key"]="1ff 0"}
end
local d = device("Demo remote", "demo-unit-A")
local nodes = {[0]=device("Kobo buttons", nil, "0019"), [1]=device("USB", "usb", "0003"),
    [2]=device("Another remote", "demo-unit-B"), [3]=d}
io.open = function(path, mode)
    local index, key = path:match("^/sys/class/input/event(%d+)/device/(.+)$")
    assert(mode == "r" and index)
    local n = nodes[tonumber(index)]
    if n and n[key] then return {read=function() return n[key] end, close=function() end} end
end
io.popen = function() error("Unexpected shell command") end
function C.open(path, flags)
    local i = tonumber(path:match("^/dev/input/event(%d+)$"))
    assert(not fd and nodes[i] == d and flags == 526336)
    fd = i + 50
    opens = opens + 1
    return fd
end
function C.close(n) assert(fd and n == fd) fd = nil end
function C.ioctl(n, op, buf)
    assert(n == fd)
    if op == 0x80084502 then
        buf[0],buf[1],buf[2],buf[3] = changed and 3 or 5,13,16,1
        return 0
    end
    assert(op == 0x80804506 or op == 0x80804508)
    local text = op == 0x80804506 and d.name or (swap and "demo-unit-B" or d.uniq)
    ffi.copy(buf, text)
    return #text+1
end
function C.read(n, b, count)
    assert(fd == n and count == ffi.sizeof(b))
    if not nodes[n-50] then err=19 return -1 end
    if not keys then err=11 return -1 end
    local q = keys
    keys = nil
    for i, e in ipairs(q) do b[i-1]={0,0,e[3] or 1,e[1],e[2] or 1} end
    return #q * ffi.sizeof(b[0])
end
local L=package.loaded
L.ffi=setmetatable({C=C, errno=function() return err end}, {__index=ffi})
L["ffi/linux_input_h"]=true
local W={new=function(_,w) return w end,extend=function(_,w) return w end}
L["ui/widget/container/widgetcontainer"]=W
L["ui/widget/buttondialog"]=W
L["ui/widget/infomessage"]=W
L["ui/event"]={new=function(_,s,direction) return s..(direction or "") end}
local saved, writes, shown, message, actions, timers = nil,0,nil,nil,{},{}
local ui = {menu={registerToMainMenu=function() end},
    handleEvent=function(_,e) actions[#actions+1]=e end}
local overlay
local UI = {
    event_hook={execute=function(_,event) assert(event=="InputEvent") end},
    show=function(_,w)
        if w.text then message=w.text assert(not message:find("stopped"),message)
        else assert(not shown) shown=w end
    end,
    close=function(_,w) assert(w==shown) shown=nil end,
    getTopmostVisibleWidget=function() return overlay or shown or ui end,
    unschedule=function(_,f) timers[f]=nil end,
    scheduleIn=function(_,delay,f) assert(not timers[f]) timers[f]=delay end,
}
L["ui/uimanager"]=UI
G_reader_settings={
    readSetting=function(_,k) assert(k=="spotlight_verified_remote_v07") return saved end,
    saveSetting=function(_,k,p) writes=writes+1 saved=p end,
    delSetting=function() saved=nil end,
}
local p=dofile(folder.."/main.lua")
p.ui=ui
p:init()
local items={}
p:addToMainMenu(items)
local setup=items.spotlight.callback
local function fire(f)
    assert(timers[f], "timer is missing")
    timers[f]=nil
    f()
end
local function poll(...)
    if select("#",...) > 0 then keys={...} end
    fire(p.tick)
end
local function click(label)
    for _, row in ipairs(shown.buttons) do
        for _, b in ipairs(row) do
            if b.text == label then b.callback() return end
        end
    end
    error("missing button " .. label)
end
local function learn()
    setup()
    click("Test buttons")
    assert(#shown.buttons==3 and not fd) -- two BT inputs plus Refresh/Cancel
    click("Demo remote · event3")
end
local function match(label,code)
    poll({code})
    assert(shown.title:find(label.." ("..code..")",1,true),shown.title)
    poll({code})
end

p:onReaderReady()
assert(opens==0 and not next(timers))
learn()
poll({105,0},{105,2},{105,1,2})
assert(not p.testing.first)
poll({30})
assert(shown.title:find("Unsupported button (30)",1,true))
poll({105},{106})
assert(not p.testing.first)
poll({105})
poll({106})
assert(not p.testing.first and #p.testing.codes==0)
match("Back",105)
poll({105})
assert(shown.title:find("Already assigned"))
match("Forward",106)
match("Frontlight",272)
assert(not saved and #actions==0 and writes==0)
poll({106})
click("Enable")
assert(saved.device.uniq==d.uniq and not saved.device.index and writes==1 and not fd and not next(timers))
print("PASS explicit selection, unsupported codes, mismatches, duplicate/repeat suppression and test-before-enable")
ui.document={}
p:onReaderReady()
poll()
assert(fd==53)
poll({105},{106},{272},{114},{105,0},{106,2})
assert(table.concat(actions,",")=="GotoViewRel-1,GotoViewRel1,ToggleFrontlight")
overlay={}
poll({105})
overlay=nil
assert(#actions==3)
p:onSuspend()
assert(not next(timers) and not fd)
nodes[3]=nil
nodes[5]=device("Demo remote","demo-unit-B")
p:onResume()
for _,delay in ipairs({1,2,4,8,15,30}) do poll() assert(timers[p.tick]==delay) end
poll()
assert(not next(timers) and not fd)
nodes[7]=d
nodes[8]=d
p:onPageUpdate()
poll()
assert(not fd) -- ambiguous
nodes[8]=nil
p:onEvdevInputInsert()
poll()
assert(fd==57)
nodes[7]=nil
poll()
assert(not fd)
nodes[3]=d
swap=true
poll()
assert(not fd)
swap,changed=false,true
poll()
assert(not fd)
changed=false
poll()
assert(fd==53)
nodes[5]=nil
print("PASS book actions, menus, sleep, backoff, duplicate devices, hotplug, descriptor ID and unique ID checks")
learn()
poll({114})
click("Cancel")
assert(not fd and writes==1)
learn()
fire(p.expire)
assert(not shown and not fd and saved and writes==1)
learn()
nodes[3]=nil
poll()
assert(not fd and not shown and saved)
nodes[3]=d
learn()
p:onSuspend()
assert(not shown and not next(timers) and not fd)
p:onResume()
learn()
match("Back",114)
match("Forward",115)
click("Skip frontlight")
click("Enable")
poll()
poll({114},{115},{272},{106})
assert(#actions==5 and actions[4]=="GotoViewRel-1" and actions[5]=="GotoViewRel1")
setup()
click("Disable and clear mapping")
assert(not next(timers) and not saved and not fd)
print("PASS timeout, disconnect, suspend, cancel, volume-key remote, optional light and mapping removal")
d.uniq=nil
ui.document=nil
learn()
assert(not fd and not shown and not next(timers))
ui.document={}
learn()
match("Back",104)
match("Forward",109)
click("Skip frontlight")
click("Enable")
assert(not saved and fd)
poll({109})
assert(#actions==6)
nodes[3]=nil
poll()
assert(not fd and not next(timers))
nodes[3]=d
p:onEvdevInputInsert()
p:onPageUpdate()
assert(not next(timers))
d.uniq="duplicate"
nodes[6]=device(d.name,d.uniq)
setup()
click("Test buttons")
click("Demo remote · event3")
match("Back",105)
match("Forward",106)
click("Skip frontlight")
click("Enable")
assert(not saved and fd)
nodes[3]=nil
poll()
assert(not fd and not next(timers)) -- do not switch to event6
saved={verified=true,device={uniq="test",name=d.name},codes={105,105}}
p:onReaderReady()
assert(not next(timers))
p:onCloseDocument()
assert(not fd)
print("PASS anonymous current-book mapping, no anonymous reattachment and rejection of invalid settings")
