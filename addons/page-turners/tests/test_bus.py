from pathlib import Path
root=Path(__file__).resolve().parents[1] / "v0.6"
from lupa.luajit21 import LuaRuntime
lua=LuaRuntime()
lua.globals().folder=(root/'spotlight.koplugin').as_posix()
lua.execute(r"""
package.path=folder..'/?.lua;'..package.path
local ffi=require("ffi")
local lib={}
local it={}
local path='/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF'
local props={97,{{101,{{115,"RSSI"},{118,{{110,-54}}}}},{101,{{115,"Name"},{118,{{115,"SPOTLIGHT"}}}}}}}
local queue={
 {member="PropertiesChanged",body={{115,"org.bluez.Device1"},props},path=path},
 {member="InterfacesAdded",body={{111,path},{97,{{101,{{115,"org.bluez.Device1"},props}}}}}},
 {member="PropertiesChanged",body={{115,"org.bluez.Adapter1"},props},path="/org/bluez/hci0"}}
function lib.dbus_message_get_member(msg) return msg.member end
function lib.dbus_message_get_path(msg) return msg.path end
function lib.dbus_message_get_type(msg) return 4 end
function lib.dbus_message_iter_init(msg,i) it[i]={msg.body,1} return 1 end
local function entry(i) return it[i][1][it[i][2]] end
function lib.dbus_message_iter_get_arg_type(i) return entry(i)[1] end
function lib.dbus_message_iter_get_basic(i,v) v[0]=entry(i)[2] end
function lib.dbus_message_iter_recurse(i,j) it[j]={entry(i)[2],1} end
function lib.dbus_message_iter_next(i) it[i][2]=it[i][2]+1 return entry(i) and 1 or 0 end
local closed=false
local calls={}
local conn={}
function lib.dbus_bus_get_private(n) assert(n==1) return conn end
function lib.dbus_connection_set_exit_on_disconnect(c,n) assert(c==conn and n==0) end
function lib.dbus_bus_add_match(c,rule) assert(c==conn and rule:find("com.kobo.mtk.bluedroid",1,true)) end
function lib.dbus_connection_close(c) assert(c==conn) closed=true end
function lib.dbus_connection_unref(c) assert(closed) end
function lib.dbus_message_new_method_call(dest,adapter,interface,op) return op end
function lib.dbus_connection_send_with_reply_and_block(c,q,t)
 assert(c==conn and t==2200) calls[#calls+1]=q return {} end
function lib.dbus_message_unref() end
function lib.dbus_connection_read_write(c,n) assert(c==conn and n==0) return 1 end
function lib.dbus_connection_pop_message() return table.remove(queue,1) end
ffi.load=function(name) assert(name=="libdbus-1.so.3") return lib end
local old=ffi.string
ffi.string=function(v) if type(v)=="string" then return v end return old(v) end
package.loaded.logger={info=function() end}
local m=require('spotlight_mtk')
local s={events={}}
assert(m.startSession(s) and s.bus)
m.drain(s)
assert(not s.parseError and s.events[path].rssi==-54 and s.events[path].name=="SPOTLIGHT" and s.events[path].count==2)
assert(not s.events["/org/bluez/hci0"])
assert(m.stopSession(s) and closed and table.concat(calls,",")=="StartDiscovery,StopDiscovery")
print("PASS: simulated D-Bus signal variants, path filtering, same connection, cleanup")
""")
