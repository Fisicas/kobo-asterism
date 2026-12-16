-- Offline reader cases. A fresh LuaJIT state is used for this file.
local L=package.loaded
local function noop()end
local function loadPatch(name)return dofile(testRoot.."/"..name..".lua")end
local root="/mnt/onboard/.adds/koreader"
local P={active=true,root=root,home="/mnt/onboard",on=function()return true end,
    v={opacity="current",widgets="current",sky="daily",hour="6",sleep="match",caption="on",clock="on",battery="on"}}
L.asterism=P
L.userpatch={registerPatchPluginFunc=function(_,f)f({})end}
L.logger={warn=function(s)error(s)end}
local fs={}
L["libs/libkoreader-lfs"]=fs
local function attr(p,k)
    if p:match("%.png$") or p:match("%.jpg$") then return k=="size" and 200 or "file" end
end
fs.attributes=attr
local hour=5
os.date=function()return {year=2026,month=12,day=14,hour=hour} end
local saver={setup=function(s)s.screensaver_type="random_image" end,ui={}}
L["ui/screensaver"]=saver
L["ui/widget/screensaverwidget"]={init=noop}
local dir=root.."/roman-daily/"
local homefile=dir.."Carina Nebula Complex.png"
G_reader_settings={readSetting=function(_,k)if k=="screensaver_dir" then return dir end end}
local wp={config=function()return {file=homefile} end,Wall={paintTo=noop}}
L.aleph_wallpaper=wp
loadPatch("2-roman-daily")
local conf=wp.config()
assert(conf.file==dir.."Abell 3128.png")
saver:setup();assert(saver.image_file==conf.file)
hour=6
wp.Wall.paintTo({conf=conf})
assert(conf.file==dir.."Orion Nebula.png")
saver:setup();assert(saver.image_file==conf.file)
P.root="."
homefile="./settings/aleph_wallpaper.png"
assert(wp.config().file==dir.."Orion Nebula.png")
P.root=root
print("PASS matching Home and sleep across the 06:00 rollover")
local id="11111111-1111-4111-a111-111111111111"
local key=string.rep("b",32)
local index=id.."\t-\t"..key.."\t200\n"
local reads=0
P.study={read=function(p)assert(p:match("index.tsv$"));reads=reads+1;return index end}
L["ffi/sha2"]={md5=function()return key end,sha256=function()return string.rep("a",64)end}
local function unexpected()error("Unexpected access to the source document")end
local Browser={prepareCover=unexpected,thumbnailDisplay=unexpected}
local Local={cachedCover=unexpected,extractCover=unexpected}
local cw={coverFile=noop,download=unexpected}
L.aleph_browser=Browser;L.aleph_local=Local;L.aleph_cweb=cw
L.device={screen={getWidth=function()return 1072 end,getHeight=function()return 1448 end}}
L.docsettings={findCustomCoverFile=noop}
local board={cover=function(b,w,h,o)return {path=o.path,paintTo=noop} end,coverFailed=function(p)return p:match("jpg$") end}
L.aleph_board_ui=board
loadPatch("2-zzzzz-asterism-covers")
assert(Browser.asterism_local_covers)
local book={path="/mnt/onboard/CWA/Test.pdf",modified=1,size=9000}
for i=1,500 do
    Browser:prepareCover(book,false)
    local path,status=Browser:thumbnailDisplay(book)
    assert(status=="ready")
    local tile=board.cover(book,180,240,{path=path})
    assert(tile.path:find(id..".jpg",1,true))
    if i==500 then tile:paintTo();assert(tile.path:match("png$")) end
end
assert(reads==1 and not Local.extractCover(book.path))
print("PASS 500 grid lookups, one index read, no book extraction, fallback on decode failure")
L.datastorage={getDataDir=function()return root end}
L["ui/uimanager"]={}
L.userpatch.registerPatchPluginFunc=noop
L.aleph_cweb_library={FORMAT=1,_unpackOnRead=noop}
L.aleph_file={read=function()return {v=1,books={{uuid=id,title="Test",files={}}}} end}
L.util={}
cw.configured=function()return true end
cw.bookorbit=function()return false end
cw.config=function()return {folder="/mnt/onboard/CWA",user="demo"} end
cw.rootURL=function()return "https://example.invalid/opds"end
cw.bestFile=noop
local files={}
fs.attributes=function(path,k)
    if path==book.path then return book.size end
    return files[path] and "file"
end
io.open=function(p,mode)
    if mode=="wb" then return {write=function(_,data)files[p]=data;return true end,close=function()return true end} end
    if files[p] then return {read=function()return files[p] end,close=noop} end
end
local A=loadPatch("2-zzzz-asterism-library")
local b={local_library={books={},isHidden=noop}}
local model=assert(A.load(b))
assert(model.counts.remote==1)
local stamp=root.."/settings/asterism-scope.txt"
assert(files[stamp]==string.rep("a",64))
files[root.."/cache/asterism/grid10/links.tsv"]=files[stamp].."\n"..id.."\t9000\t"..string.rep("c",64).."\t-\tTest.pdf\n"
b.local_library.books={book}
assert(A.load(b).counts.device==1)
files[stamp]=string.rep("d",64)
assert(not A.load(b))
print("PASS new account bootstrap, local link and cross-account refusal")
