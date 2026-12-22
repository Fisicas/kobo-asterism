-- Interface references and provenance in README.md. No module loading or daemon restarts.
local M = {}
local adapter = "/org/bluez/hci0"
local props = "org.freedesktop.DBus.Properties."
local power = " string:org.bluez.Adapter1 string:Powered"
local manager = "com.kobo.bluetooth.BluedroidManager1."
local function send(path,method,ms)
    local step=method:match("([^%.%s]+)%s") or method:match("([^%.]+)$")
    ms=ms or 2200
    local log=require("logger")
    local start=os.time()
    log.info("Spotlight v06 start",step,ms,"ms limit")
    local p = io.popen("dbus-send --system --print-reply --reply-timeout="..ms
        .." --dest=com.kobo.mtk.bluedroid "..path.." "..method.." 2>&1","r")
    if not p then return nil,"Cannot start dbus-send" end
    local out = p:read("*a") or ""
    p:close()
    if not out:match("^%s*method return") then
        local reason=out:match("Error ([%w%.]+)") or "No D-Bus reply"
        local detail=(out:match("Error [%w%.]+:%s*([^\r\n]+)") or ""):lower()
        local category="unspecified"
        for _,term in ipairs({"connection timeout","timed out","authentication","rejected","not available",
            "not ready","not supported","in progress","permission denied","not connected","already connected"}) do
            if detail:find(term,1,true) then category=term break end
        end
        log.info("Spotlight v06 failed",step,reason,category,os.time()-start,"s")
        return nil,step.." - "..reason
    end
    log.info("Spotlight v06 reply",step,os.time()-start,"s")
    return out
end
M.send = send

function M.radio()
    local lfs=require("libs/libkoreader-lfs")
    local daemon="unknown"
    local wifi="absent"
    pcall(function()
        local count=0
        for id in lfs.dir("/proc") do
            if id:match("^%d+$") then
                local f=io.open("/proc/"..id.."/comm","r")
                if f then
                    local name=f:read("*l")
                    f:close()
                    count=count+1
                    if name=="wmt_launcher" then daemon="up" break end
                    local cmd=io.open("/proc/"..id.."/cmdline","r")
                    if cmd then
                        local exe=(cmd:read(128) or ""):match("^[^%z]+")
                        cmd:close()
                        if exe and exe:match("/wmt_launcher$") then daemon="up" break end
                    end
                end
            end
        end
        if count>0 and daemon=="unknown" then daemon="not seen" end
    end)
    for _,iface in ipairs({"wlan0","eth0","mlan0"}) do
        local f=io.open("/sys/class/net/"..iface.."/operstate","r")
        if f then wifi=iface.." "..(f:read("*l") or "?") f:close() break end
    end
    return "stpbt "..(lfs.attributes("/dev/stpbt","mode") and "present" or "missing")..
        " · WMT "..daemon.." · Wi-Fi interface "..wifi
end
function M.arm()
    if require("device").model ~= "Kobo_spaColour" or os.getenv("SPOTLIGHT_EXIT_GUARD") ~= "v02" then
        return nil,"Unsupported model or missing launcher guard. Restart from the guarded launcher."
    end
    if not require("libs/libkoreader-lfs").attributes("/dev/stpbt","mode") then
        return nil,"MediaTek Bluetooth driver unavailable. Enable Bluetooth in Kobo before opening KOReader."
    end
    local state=M.radio()
    require("logger").info("Spotlight v06",state)
    if not state:find("WMT up",1,true) then
        return nil,"WMT launcher not detected. Start Bluetooth in Kobo first."
    end
    local f=io.open("/tmp/spotlight-v02-used","w")
    if not f then return nil,"Cannot arm exit guard" end
    local ok=f:write("v02\n")
    if not f:close() or not ok then return nil,"Exit guard write failed" end
    return true
end

function M.powered()
    local out,err=M.send(adapter,props.."Get"..power)
    if not out then return nil,err end
    local val=out:match("boolean%s+(%a+)")
    if val=="true" then return true end
    if val=="false" then return false end
    return nil,"Unknown adapter state"
end

function M.power(on)
    local current,err=M.powered()
    if current==on then return true end
    if on then
        if current==nil and not (err or ""):match("UnknownObject") and not (err or ""):match("UnknownMethod")
            and not (err or ""):match("UnknownInterface") then return nil,err end
        local ok,e=M.send("/",manager.."On",4500)
        if not ok then return nil,e end
    elseif current==nil then return nil,err end
    local ok,e=M.send(adapter,props.."Set"..power.." variant:boolean:"..tostring(on),4500)
    if not ok then return nil,e end
    local state,why=M.powered()
    if state~=on then return nil,why or "Power change not confirmed. Check status again." end
    return true
end

function M.discovery(on)
    return M.send(adapter,"org.bluez.Adapter1."..(on and "StartDiscovery" or "StopDiscovery"))
end

local function valid(path)
    local addr=path:match("^/org/bluez/hci0/dev_(%x%x_%x%x_%x%x_%x%x_%x%x_%x%x)$")
    return addr~=nil
end

function M.parse(data,all)
    local list,d={},nil
    for line in data:gmatch("[^\r\n]+") do
        local path=line:match('^%s*object path "([^"]+)"')
        if path then
            d=nil
            if valid(path) then
                d={path=path}
                list[#list+1]=d
            end
        elseif d then
            local key=line:match('^%s*string "([%a]+)"')
            if key then d.key=key
            elseif d.key and line:find("variant") then
                if d.key=="Name" or d.key=="Alias" then
                    local name=line:match('variant%s+string "([^"]+)"')
                    if name and (not d.name or d.key=="Name") then d.name=name end
                    if name and name:upper()=="SPOTLIGHT" then d.match=true end
                elseif d.key=="RSSI" then
                    d.rssi=tonumber(line:match("int16%s+(%-?%d+)"))
                elseif d.key=="Paired" or d.key=="Connected" then
                    d[d.key]=line:match("boolean%s+(%a+)")=="true"
                end
                d.key=nil
            end
        end
    end
    local result={}
    for _,dev in ipairs(list) do if all or dev.match then result[#result+1]=dev end end
    return result
end

function M.devices(all)
    local data,err=M.send("/","org.freedesktop.DBus.ObjectManager.GetManagedObjects")
    if not data then return nil,err end
    local list=M.parse(data,all)
    for _,d in ipairs(list) do
        if d.match then
        require("logger").info("Spotlight v06 device",d.path:sub(-5),"paired",tostring(d.Paired),
            "connected",tostring(d.Connected),"RSSI",tostring(d.rssi)) end
    end
    return list
end

function M.action(path,method)
    if not valid(path) or not ({Pair=true,Connect=true,Disconnect=true})[method] then
        return nil,"Invalid device or action"
    end
    local result,err=M.send(path,"org.bluez.Device1."..method,method=="Connect" and 20000 or 6500)
    if not result and method=="Connect" and err and err:match("NoReply") then
        -- Never repeat a potentially successful request. Query only this connection.
        local found,why=M.devices()
        if not found then return nil,err.."\nStatus check failed: "..tostring(why) end
        for _,dev in ipairs(found) do
            if dev.path==path then
                if dev.Connected then
                require("logger").info("Spotlight v06 confirmed connection after NoReply")
                    return true
                end
                if dev.Connected==false then
                    return nil,err.."\nStill disconnected. Wake Spotlight and check status."
                end
                return nil,err.."\nConnection state unavailable."
            end
        end
        return nil,err.."\nSaved Spotlight absent from device list."
    end
    return result,err
end
-- Keep the same D-Bus client alive across StartDiscovery and StopDiscovery.
-- Listen only to the Kobo radio service. No monitor daemon or on-disk bus dump.
local api
local function loadbus()
    if api then return api end
    local ffi=require("ffi")
    ffi.cdef[[
    void *dbus_bus_get_private(int,void *);
    void dbus_bus_add_match(void *, const char *, void *);
    void dbus_connection_set_exit_on_disconnect(void *, int);
    void dbus_connection_close(void *);
    void dbus_connection_unref(void *);
    void *dbus_message_new_method_call(const char *,const char *,const char *,const char *);
    void *dbus_connection_send_with_reply_and_block(void *,void *,int,void *);
    void dbus_message_unref(void *);
    int dbus_connection_read_write(void *,int);
    void *dbus_connection_pop_message(void *);
    const char *dbus_message_get_member(void *);
    const char *dbus_message_get_path(void *);
    int dbus_message_get_type(void *);
    int dbus_message_iter_init(void *,void *);
    int dbus_message_iter_next(void *);
    int dbus_message_iter_get_arg_type(void *);
    void dbus_message_iter_recurse(void *,void *);
    void dbus_message_iter_get_basic(void *,void *);
    ]]
    local lib=ffi.load("libdbus-1.so.3")
    local b={}
    for _,sym in ipairs({"bus_get_private","bus_add_match","connection_set_exit_on_disconnect",
        "connection_close","connection_unref","message_new_method_call","connection_send_with_reply_and_block",
        "message_unref","connection_read_write","connection_pop_message","message_get_member","message_get_path",
        "message_get_type","message_iter_init","message_iter_next","message_iter_get_arg_type",
        "message_iter_recurse","message_iter_get_basic"}) do b[sym]=lib["dbus_"..sym] end
    b.ffi,b.lib=ffi,lib
    api=b
    return b
end
local dest="com.kobo.mtk.bluedroid"
local function call(b,c,op)
    local q=b.message_new_method_call(dest,adapter,"org.bluez.Adapter1",op)
    if q==nil then return false end
    local reply=b.connection_send_with_reply_and_block(c,q,2200,nil)
    b.message_unref(q)
    if reply==nil then return false end
    b.message_unref(reply)
    return true
end
local function release(b,c)
    b.connection_close(c)
    b.connection_unref(c)
end
local function openBus()
    local b=loadbus()
    local c=b.bus_get_private(1,nil) -- DBUS_BUS_SYSTEM
    if c==nil then return nil end
    b.connection_set_exit_on_disconnect(c,0)
    for _,member in ipairs({"PropertiesChanged","InterfacesAdded"}) do
        b.bus_add_match(c,"type='signal',sender='"..dest.."',member='"..member.."'",nil)
    end
    if not call(b,c,"StartDiscovery") then
        release(b,c)
        return false
    end
    return c
end

-- Walk only the signal's typed device property map. The aligned storage
-- exceeds the public DBusMessageIter size on both 32- and 64-bit hosts.
local function signal(s,msg)
    local b,ffi=api,api.ffi
    if b.message_get_type(msg)~=4 then return end
    local member=b.message_get_member(msg)
    if member==nil then return end
    member=ffi.string(member)
    if member~="PropertiesChanged" and member~="InterfacesAdded" then return end
    local function iter() return ffi.new("uint64_t[32]") end
    local function str(i,t)
        if b.message_iter_get_arg_type(i)~=t then return end
        local p=ffi.new("const char *[1]")
        b.message_iter_get_basic(i,p)
        if p[0]~=nil then return ffi.string(p[0]) end
    end
    local i=iter()
    if b.message_iter_init(msg,i)==0 then return end
    local path
    if member=="InterfacesAdded" then
        path=str(i,111)
    else
        local p=b.message_get_path(msg)
        if p~=nil then path=ffi.string(p) end
    end
    if not path or not valid(path) then return end
    local ev=s.events[path] or {}
    s.events[path]=ev
    ev.count=(ev.count or 0)+1
    local function walk(it,level)
        if level>5 then return end
        local key
        repeat
            local t=b.message_iter_get_arg_type(it)
            if t==0 then break end
            if t==115 then key=str(it,115)
            elseif t==118 and (key=="RSSI" or key=="Name" or key=="Alias") then
                local value=iter()
                b.message_iter_recurse(it,value)
                if key=="RSSI" and b.message_iter_get_arg_type(value)==110 then
                    local v=ffi.new("int16_t[1]")
                    b.message_iter_get_basic(value,v)
                    local n=tonumber(v[0])
                    if n > -127 and n < 0 then ev.rssi=n end
                elseif key~="RSSI" then ev.name=str(value,115) or ev.name end
            elseif t==97 or t==101 then
                local child=iter()
                b.message_iter_recurse(it,child)
                walk(child,level+1)
            end
        until b.message_iter_next(it)==0
    end
    walk(i,0)
end
function M.drain(s)
    if not s.bus then return end
    local b=api
    if b.connection_read_write(s.bus,0)==0 then s.lost=true return end
    for n=1,256 do
        local msg=b.connection_pop_message(s.bus)
        if msg==nil then break end
        local ok=pcall(signal,s,msg)
        b.message_unref(msg)
        if not ok then s.parseError=true end
    end
end
function M.startSession(s)
    local ok,c=pcall(openBus)
    if ok and c then
        s.bus=c
        require("logger").info("Spotlight v06 persistent scan")
        return true
    end
    if ok and c==false then return nil,"Persistent StartDiscovery failed" end
    require("logger").info("Spotlight v06 snapshot fallback",tostring(c))
    return M.discovery(true)
end
function M.stopSession(s)
    if not s.bus then return M.discovery(false) end
    local c=s.bus
    s.bus=nil
    local ok=call(api,c,"StopDiscovery")
    release(api,c)
    if not ok then return nil,"StopDiscovery not confirmed" end
    return true
end
function M.discovering()
    local out=M.send(adapter,props.."Get string:org.bluez.Adapter1 string:Discovering")
    return out and out:match("boolean%s+(%a+)") or "unknown"
end
function M.forget(path)
    if not valid(path) then return nil,"Invalid device" end
    return M.send(adapter,"org.bluez.Adapter1.RemoveDevice objpath:"..path,5000)
end
return M
