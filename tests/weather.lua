local L=package.loaded
local config={weather={lat=42,lon=15,place="Manual",units="c"}}
local now,charge,net,online=100000,77,"SSID TEST A",true
local cache,steps,urls={}, {}, {}
local fail,blocked,quiet,bad=false,false,false,false
local host={mode="home",updateItems=function()end}
local function no()return false end
os.time=function()return now end
os.remove=function(path)cache[path]=nil end
L["ui/uimanager"]={getTopmostVisibleWidget=function()return host end,
 nextTick=function(_,fn)steps[#steps+1]=fn end,scheduleIn=function(_,delay,fn)steps[#steps+1]=fn end}
local function drain()
 local i=0
 while #steps>0 do i=i+1;assert(i<10);table.remove(steps,1)()end
end
L.asterism={v={offline="off",power="20"}}
L.aleph_prefs={get=function()return config end,set=function(k,v)config[k]=v end}
L["ffi/util"]={template=function(x)return x end}
L.aleph_gettext=setmetatable({pgettext=function(_,s)return s end},{__call=function(_,s)return s end})
L.device={getPowerDevice=function()return {isCharging=no,isCharged=no,getCapacity=function()return charge end}end}
L.datastorage={getSettingsDir=function()return "mock"end}
L["ui/network/manager"]={isConnected=function()return online end,getCurrentNetwork=function()return {ssid=net}end}
L["ffi/sha2"]={sha256=function(s)return tostring(#s)..s:sub(-1)end}
L.aleph_file={write=function(p,v)cache[p]=v;return true end,read=function(p)return cache[p]end}
L.ltn12={sink={table=function(t)return function(s)t[1]=s end end}}
L.socketutil={set_timeout=no,reset_timeout=no}
L.aleph_https={request=function(p)
 assert(not p.url:find("SSID") and not p.url:find("Manual") and not p.headers.Authorization)
 urls[#urls+1]=p.url
 if p.url:find("ipwho.is",1,true) then
  if fail then return nil,503 end
  p.sink("location")
 else
  if bad then return nil,500 end
  p.sink("weather")
 end
 return true,200
end}
L.json={decode=function(s)
 if s=="location" then return {success=true,city="Demo",latitude=24.37,longitude=-56.77} end
 if s=="weather" then return {current={temperature_2m=11,weather_code=0,is_day=1},daily={time={"2026-12-15"}}} end
 error("no data")
end}
L.aleph_job={available=function()return true end,quiet=function()return quiet end,quietLeft=function()return 2 end,
 heavyBusy=no,liveCount=function()return 0 end,start=function(f,o)
 assert(o.optional and o.nogc and o.need_kb==128*1024)
 if blocked then return nil end
 f();return 1
end,watch=function(pid,o)assert(o.keep_free==64*1024);o.on_done(false,false)end}
local W=dofile(weatherFile)
local function draw()local v=W.view(host);drain();return v end
assert(not W.config().auto)
config.weather.auto=true
assert(W.config().auto)
quiet=true;draw();assert(#urls==0)
quiet=false;blocked=true;draw();assert(#urls==0)
blocked=false;draw();assert(#urls==2 and urls[2]:find("latitude=24.40&longitude=-56.80",1,true))
assert(draw().temp==11 and W.config().place=="Demo" and config.weather.place=="Manual")
assert(#urls==2)
now=now+3601;draw();assert(#urls==3)
net="SSID TEST B";now=now+1000;W.reconnected(host);drain();draw();assert(#urls==5)
net="SSID TEST C";now=now+1000;fail=true;draw();assert(#urls==6 and draw().temp==11)
fail=false;bad=true;now=now+1000;draw();assert(#urls==8 and draw().temp==11)
bad=false;charge=10;now=now+1000;draw();assert(#urls==8)
charge=70;online=false;draw();assert(#urls==8)
online=true;L.device.screen_saver_mode=true;draw();assert(#urls==8)
L.device.screen_saver_mode=false;L.asterism.v.offline="on";draw();assert(#urls==8)
L.asterism.v.offline="off";W.setPlace({name="Manual",lat=42,lon=15},host)
assert(not W.config().auto and W.config().place=="Manual" and #urls==9)
assert(urls[9]:find("latitude=42.00",1,true))
now=now+7200;draw();assert(#urls==10 and not urls[10]:find("ipwho.is",1,true))
config.weather.auto=true;fail=true;W.fetch(host,true)
assert(#urls==12 and W.config().place=="Manual" and cache["mock/aleph_weather.lua"].fallback)
print("PASS automatic weather, city rounding, 6h reuse, 1h refresh, change of network, private fallback, manual override, no SSID or credential in requests, offline, battery, busy and sleep")
