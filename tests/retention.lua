-- Replay download callbacks with no network or real books.
local L=package.loaded
local function noop()end
local path="/mnt/onboard/CWA/Same title.pdf"
local id="bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
local entry={uuid=id,thumb="cover",files={{}}}
local source="/ko/cache/aleph/cweb/a123.img"
local bytes="\255\216"..string.rep("x",100).."\255\217"
local files,account,online,pending,done,warning,stamp,reply
local busy=false
local function start()
    local B={prepareCover=noop,thumbnailDisplay=noop}
    L.aleph_browser=B
    L.aleph_local={cachedCover=noop}
    L.aleph_board_ui={cover=noop}
    L.device={screen={getHeight=function()return 1448 end}}
    L.logger={warn=function()warning=true end}
    L.userpatch={registerPatchPluginFunc=function(_,f)f()end}
    L["libs/libkoreader-lfs"]={attributes=function(p,k)
        if p==path then return {mode="file",size=900,modification=stamp} end
        if files[p] and k=="size" then return #files[p] end
    end}
    L["ffi/sha2"]={md5=function(s)return string.rep(s:match(":101:") and "a" or "b",32)end}
    L["ui/renderimage"]={renderImageData=function(_,s)if s==bytes then return {free=noop} end end}
    L["ui/uimanager"]={scheduleIn=function(_,_,cb)pending=cb end}
    L.docsettings={findCustomCoverFile=function()if files.custom then return "custom" end
        if files["side/cover.jpg"] then return "side/cover.jpg" end end,getSidecarDir=function()return "side"end}
    L.asterism={active=true,root="/ko",home="/mnt/onboard",on=function()return true end,
        study={read=function(p)return files[p]end,dir=function()return true end,
        write=function(p,data,replace)assert(replace or not files[p]);files[p]=data;return true end}}
    L.aleph_cweb_library={entries=function()return {{uuid="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",title="Same title"},entry}end}
    local cw={rootURL=function()return "test"end,config=function()return {user=account}end,
        online=function()return online end,
        coverFile=function(e)if e==entry and files[source] then return source end end,
        coversBusy=function()return busy end,
        covers=function(es,cb,explicit)if busy then return false end;assert(es[1]==entry and explicit);pending=cb;return true end,
        download=function(_,_,cb)reply=cb;return true end}
    L.aleph_cweb=cw
    dofile(testRoot.."/2-zzzzz-asterism-covers.lua")
    return cw,B
end
local function run(ok,why,swap)
    files,account,online,pending,done,warning,stamp={},1,true,nil,0,false,101
    local cw=start()
    assert(cw.download(entry.files[1],path,function(a,b,c)
        assert(a==ok and b==why and c==42);done=done+1
    end,{uuid=id}))
    return function()
        if swap then account=2 end
        reply(ok,why,42)
        assert(done==1)
    end
end
local finish=run(true)
files[source]=bytes;finish()
assert(files["side/cover.jpg"]==bytes and not warning)
for _,c in ipairs{"a","b"}do assert(files["/ko/cache/asterism/grid10/imports/"..string.rep(c,32)..".txt"]==id.."\ta123.img") end
files={["side/cover.jpg"]=bytes};stamp=100;online=false
local _,browser=start()
assert(browser:thumbnailDisplay({path=path,size=900,modified=100})=="side/cover.jpg")
finish=run(true);files.custom=bytes;files[source]=bytes;finish();assert(not files["side/cover.jpg"])
finish=run(true);finish();assert(pending);files[source]=bytes;pending();assert(files["side/cover.jpg"]==bytes)
busy=true;finish=run(true);finish();assert(pending)
busy=false;local retry=pending;pending=nil;retry();assert(pending)
files[source]=bytes;pending();assert(files["side/cover.jpg"]==bytes)
finish=run(true);online=false;finish();assert(not pending and not files["side/cover.jpg"])
finish=run(true);finish();account=2;files[source]=bytes;pending();assert(not files["side/cover.jpg"])
finish=run(true);finish();stamp=104;files[source]=bytes;pending();assert(not files["side/cover.jpg"])
finish=run(true);files[source]="<html>login</html>";finish();assert(warning and not files["side/cover.jpg"])
for _,args in ipairs{{false,"damaged"},{true,"already"},{true,"unchecked"},{true,nil,true}}do
    finish=run(args[1],args[2],args[3]);files[source]=bytes;finish();assert(not pending and not files["side/cover.jpg"])
end
print("PASS offline covers, cache loss, FAT rounding, custom art, late fetch, account and file changes, invalid art and skipped downloads")
