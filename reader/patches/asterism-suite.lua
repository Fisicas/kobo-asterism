-- Portable display settings, aggregate diagnostics and one-shot lighting.
local P=assert(package.loaded.asterism)
local S=assert(P.sky)
local fs=require("libs/libkoreader-lfs")
local dev=require("device")
local ui=require("ui/uimanager")
local layout=P.modules
local export=P.home.."/Asterism-profile.txt"
local undo=P.root.."/settings/asterism-profile-undo.txt"
local function bundle()
    return "Asterism-Profile-1\n"..P.display().."--layout--\n"..layout.export().."--sky--\n"..S.encode(S.v,true)
end
local function parse(raw)
    if type(raw)~="string" then return end
    local a,b,c=raw:match("^Asterism%-Profile%-1\n(.-)%-%-layout%-%-\n(.-)%-%-sky%-%-\n(.+)$")
    if not a then return end
    local first=P.display(a)
    local second=layout.parse(b)
    local last=S.parse(c,true)
    if first and second and last then return {first,second,last}end
end
local function set(t,b)
    if b and b.board_edit then return end
    if not P.save(t[1]) or not S.save(t[3]) or not layout.replace(t[2])then return end
    if b and b.mode=="home" and not b.closed and not pcall(b.updateItems,b) then return end
    return true
end
local function preview(b,path)
    local raw=S.read(path)
    local t=parse(raw)
    if not t then return P.note("No valid profile found. Settings unchanged.")end
    local before=bundle()
    if before==raw then return P.note("All settings already match.")end
    local changes={}
    local original=parse(before)
    for i,group in ipairs(t)do
        for k,v in pairs(group)do
            if original[i][k]~=v then
                local msg=({"Display","Modules","Sky"})[i].." · "..k.." → "..v
                changes[#changes+1]={msg,function()P.note(msg)end}
            end
        end
    end
    table.sort(changes,function(x,y)return x[1]<y[1]end)
    changes[#changes+1]={"Apply profile",function()
        if (b and b.board_edit) or bundle()~=before then return P.note("Finish editing and preview again.")end
        if not S.write(undo,before) then return P.note("Could not store undo. No changes made.")end
        if not set(t,b) or bundle()~=raw then
            local ok=bundle()==before or (set(original,b) and bundle()==before)
            return P.note(ok and "Import failed. Previous settings retained." or "Import interrupted. Check storage and use Undo profile import.")
        end
        P.note("Profile applied. Reopen menus to refresh.")
    end}
    changes[#changes+1]={"Cancel",function()end}
    P.menu(b,"Preview · "..(#changes-2).." settings",changes)
end
S.bundle,S.unbundle,S.import=bundle,parse,preview
local function saveAs(b,path,raw)
    local function put()
        P.note(S.write(path,raw) and "Saved "..path:match("[^/]+$") or "Could not save the file.")
    end
    if fs.attributes(path,"mode")then P.menu(b,"Replace "..path:match("[^/]+$").."?",{{"Replace",put},{"Cancel",function()end}})
    else put()end
end
local function profiles(b)
    P.menu(b,"Portable profile",{
        {"Export to device storage",function()saveAs(b,export,bundle())end},
        {"Preview import",function()preview(b,export)end},
        {"Undo profile import",function()preview(b,undo)end},
        {"Included settings",function()P.note("Home preset, module switches, controls, display, sleep, rotation and gallery preferences. Local collection, favorites, pinned photos and excluded files stay here. Accounts, transfer rules and books never travel.")end}})
end
local function walk(dir,depth,allow)
    local n,bytes=0,0
    if fs.attributes(dir,"mode")=="directory" then
        for name in fs.dir(dir)do
            if name:sub(1,1)~="." then
                local path=dir.."/"..name
                local attr=fs.attributes(path)
                if attr and attr.mode=="file" and (not allow or allow(name:lower()))then
                    bytes=bytes+attr.size;n=n+1
                elseif attr and attr.mode=="directory" and depth>0 and not name:match("%.sdr$")then
                    local a,c=walk(path,depth-1,allow)
                    n=n+a;bytes=bytes+c
                end
            end
        end
    end
    return n,bytes
end
local function image(n)return n:match("%.png$") or n:match("%.jpe?g$")end
function S.report(b)
    local lines={"Asterism 2.0.0 · local review"}
    local function add(s)lines[#lines+1]=s end
    local function version(s)return tostring(s or ""):match("%d%d?%d?%d?%.%d+%.%d+") or "unknown" end
    local ko,aleph="unknown","unknown"
    pcall(function()ko=version(require("version"):getShortVersion())end)
    pcall(function()
        local f=io.open(P.root.."/plugins/aleph.koplugin/_meta.lua","rb")
        if f then local info=f:read(2048);f:close();aleph=version(info:match('version%s*=%s*"([^"]+)"'))end
    end)
    add("KOReader "..ko.." · Aleph "..aleph)
    add(aleph=="1.5.0" and ko=="2026.07.1" and "Versions match target" or "Verify versions against 2026.07.1 / 1.5.0")
    add(("Module warnings · %d"):format(#P.errors))
    local methods={"boardPages","boardEnterEdit","detailSheetModel"}
    local browser=package.loaded.aleph_browser
    local okBrowser=type(browser)=="table"
    for _,method in ipairs(methods) do
        if not okBrowser or type(browser[method])~="function" then okBrowser=false;break end
    end
    add("Dashboard hooks · "..(okBrowser and browser.asterism_views and "ready" or "check from Home"))
    add("Gallery · "..(S.compact and S.label and "ready" or "check sleep patches"))
    add("Screen capture · "..(type(P.capture)=="function" and "ready" or "check"))
    if P.lastCovers then
        local n,m,bad,small=P.lastCovers:match("^(%d+) covers checked.-\n(%d+) missing · (%d+) unreadable or oversized · (%d+) small$")
        if n then add(("Last scan · %s checked · %s missing · %s damaged or large · %s small"):format(n,m,bad,small))end
    end
    add("Touch detector · "..(ui.asterism_thumbs and "ready" or "check"))
    add("Layout controls · "..(layout and "ready" or "check"))
    local missing=0
    for _,name in ipairs(P.photos or {})do
        if fs.attributes(P.root.."/roman-daily/"..name..".png","mode")~="file"then missing=missing+1 end
    end
    add("Missing Roman images · "..missing)
    local usage=require("util").diskUsage(P.home)
    if usage and usage.available then add(("%.2f GiB free"):format(usage.available/1073741824))end
    local function metric(label,path,depth,mask)
        local ok,n,bytes=pcall(walk,path,depth,mask)
        add(ok and ("%s · %d · %.1f MiB"):format(label,n,bytes/1048576) or label.." · unavailable")
    end
    metric("Books",P.home.."/CWA",3,function(n)return n:match("%.epub$") or n:match("%.pdf$") or n:match("%.djvu$") or n:match("%.cbz$") or n:match("%.mobi$") end)
    metric("Cover cache",P.root.."/cache/aleph/cweb",0,function(n)return n:match("%.img$")end)
    metric("Thumbnails",P.root.."/cache/aleph/thumbs",1)
    metric("Display copies",P.root.."/cache/asterism",2)
    metric("Screenshots",P.home.."/Screenshots",0,image)
    metric("Roman fields",P.root.."/roman-daily",0,image)
    metric("Wallpapers",S.base,1,image)
    if b and b.local_library and P.library and P.on("library") then
        local ok,model=pcall(P.library.load,b)
        if ok and model then
            local c=model.counts
            add(("Local %d · Remote %d · Review %d"):format(c.device,c.remote,c.review))
        else add("Catalog check unavailable")end
    end
    return table.concat(lines,"\n").."\n"
end
local function audit(b)
    local ok,report=pcall(S.report,b)
    if not ok then return P.note("Storage check unavailable.") end
    P.menu(b,"Storage and diagnostics",{
        {"View storage and health",function()ui:show(require("ui/widget/textviewer"):new{title="Offline diagnostics",text=report})end},
        {"Export aggregate report",function()saveAs(b,P.home.."/Asterism-health.txt",report)end},
        {"Component status",function()P.diag(b)end}})
end
local previous
local function lights(b)
    local power=dev:getPowerDevice()
    local function apply(i,w)
        local event=require("ui/event")
        previous={power:frontlightIntensity(),power:frontlightWarmth()}
        ui:broadcastEvent(event:new("SetFlIntensity",i))
        ui:broadcastEvent(event:new("SetFlWarmth",power:toNativeWarmth(w)))
    end
    local rows={}
    for _,pair in ipairs{{"Day",25,20},{"Night",5,80},{"Outdoor",0,0}}do
        local name,i,w=unpack(pair)
        rows[#rows+1]={name.." · light "..i.."% · warmth "..w.."%",function()apply(i,w)end}
    end
    if previous then rows[#rows+1]={"Undo lighting",function()apply(unpack(previous))end}end
    P.menu(b,"Lighting · apply once",rows)
end
function S.settings(b,rows)
    local function action(fn)
        return function()if not pcall(fn,b)then P.note("Unavailable here. Try again from Home.")end end
    end
    local new={}
    local function add(label,fn)new[#new+1]={label,action(fn)}end
    add("Astronomy gallery",S.menu)
    add("Sleep preview and details",S.sleep)
    if P.on("files") then add("Files and screenshots",S.files) end
    new[#new+1]=S.choice(b,"refs","Recent books in reader panel")
    add("Lighting presets",lights)
    add("Storage and health",audit)
    if layout then add("Portable profile",profiles)end
    for i=#new,1,-1 do table.insert(rows,1,new[i])end
end
return S
