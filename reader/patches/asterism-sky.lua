-- Optional local collections. No timer, radio, persistent history or network access.
local P=assert(package.loaded.asterism)
local fs=require("libs/libkoreader-lfs")
local ui=require("ui/uimanager")
local dev=require("device")
local S={base=P.home.."/Wallpapers"}
local meta=dofile(P.dir.."asterism-fields.lua")
local options={
 rotation={"inherit","daily","weekly","sleep","manual"},order={"sequence","shuffle"},
 collection={"roman","near","far","favorites"},focus={"none"},stars={""},omit={""},
 progress={"off","on"},booktitle={"off","on"},size={"normal","small","large"},
 position={"auto","top","bottom"},alpha={"100","85","65","45"},
 notice={"1","4","2","6","0"},refs={"off","on"},sort={"default","name","date","size","format"},
}
local localKeys={collection=true,focus=true,stars=true,omit=true}
local path=P.root.."/settings/asterism-sky.txt"
local function read(file)
    local f=io.open(file,"rb")
    if not f then return end
    local text=f:read(16385);f:close()
    if text and #text<=16384 then return (text:gsub("\r\n","\n")) end
end
local function write(file,data)
    if not data or #data>16384 then return false end
    local tmp=file..".part"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(data)
    return f:close() and ok and read(tmp)==data and os.rename(tmp,file) and read(file)==data
end
S.read,S.write=read,write
local function valid(k,s)
    if type(s)~="string" then return false end
    for _,v in ipairs(options[k])do if s==v then return true end end
    if k=="collection" or k=="focus" then return #s==16 and s:match("^%x+$") end
    if k=="stars" or k=="omit" then return #s<=4096 and #s%16==0 and s:match("^%x+$") end
end
function S.encode(t,portable)
    local lines={}
    for k in pairs(options)do
        if not (portable and localKeys[k]) then
            if not valid(k,t[k]) then return end
            lines[#lines+1]=k.."="..t[k]
        end
    end
    table.sort(lines)
    return "Sky-1\n"..table.concat(lines,"\n").."\n"
end
function S.parse(text,portable)
    if not text then return end
    local t={}
    for k,v in text:gmatch("\n(%a+)=([%w]*)")do t[k]=v end
    if S.encode(t,portable)~=text then return end
    if portable then for k in pairs(localKeys)do t[k]=S.v[k] end end
    return t
end
local function defaults()
    local t={}
    for k,list in pairs(options)do t[k]=list[1] end
    return t
end
S.v=S.parse(read(path))
if not S.v and fs.attributes(path,"mode") then P.errors[#P.errors+1]="Invalid Sky settings. Using defaults." end
S.v=S.v or defaults()
local serial=0
local function copy(t)
    local o={};for k,v in pairs(t)do o[k]=v end;return o
end
function S.save(changes)
    local t=copy(S.v)
    for k,v in pairs(changes)do t[k]=v end
    if not write(path,S.encode(t)) then P.note("Could not save Sky settings.");return false end
    S.v=t;S.cache=nil
    return true
end
function S.redraw(b)
    if b and not b.closed and b.mode=="home" then pcall(b.updateItems,b) end
end
local function ident(s)return require("ffi/sha2").sha256(s):sub(1,16) end
local function has(list,id)
    for i=1,#list,16 do if list:sub(i,i+15)==id then return true end end
end
function S.mark(key,id)
    local list=S.v[key];local out=""
    for i=1,#list,16 do
        local part=list:sub(i,i+15)
        if part~=id then out=out..part end
    end
    if #list==#out then out=out..id end
    return S.save({[key]=out})
end
-- Bound decoded dimensions as well as file size before passing a custom image to the native renderer.
local function safeImage(path)
    local f=io.open(path,"rb")
    if not f then return false end
    local s=f:read(65536);f:close()
    if not s or #s<24 then return false end
    local function u16(i)return s:byte(i)*256+s:byte(i+1)end
    local function fits(w,h)
        return w>0 and h>0 and w*h<=6000000 and w<=h*4 and h<=w*4
    end
    if s:sub(1,8)=="\137PNG\r\n\26\n" and s:sub(13,16)=="IHDR"then
        return fits(u16(17)*65536+u16(19),u16(21)*65536+u16(23))
    end
    if u16(1)~=65496 then return false end
    local i=3
    while i+8<=#s and s:byte(i)==255 do
        local m=s:byte(i+1)
        if m==255 then i=i+1
        elseif m==192 or m==193 or m==194 then return fits(u16(i+7),u16(i+5))
        else
            local n=u16(i+2)
            if n<2 then return false end
            i=i+2+n
        end
    end
    return false
end
S.safeImage=safeImage
function S.scan()
    if S.cache then return S.cache end
    local all,groups={},{{id="roman",name="All Roman fields"},{id="near",name="Roman · Milky Way"},
        {id="far",name="Roman · Beyond the Milky Way"},{id="favorites",name="Favorites"}}
    for i,name in ipairs(P.photos or {})do
        all[#all+1]={name=name,path=P.root.."/roman-daily/"..name..".png",id=("%016x"):format(i),roman=i,group="roman"}
    end
    local function folder(dir,group,depth)
        if fs.attributes(dir,"mode")~="directory" then return end
        local names={}
        for n in fs.dir(dir)do if n:sub(1,1)~="." and #names<512 then names[#names+1]=n end end
        table.sort(names)
        for _,n in ipairs(names)do
            local p=dir.."/"..n
            local mode=fs.attributes(p,"mode")
            if depth==0 and mode=="directory" then
                local id=ident(n);groups[#groups+1]={id=id,name=n}
                folder(p,id,1)
            elseif mode=="file" and (n:lower():match("%.jpe?g$") or n:lower():match("%.png$"))
              and (fs.attributes(p,"size") or math.huge)<=12*1048576 and #all<262 and safeImage(p) then
                all[#all+1]={name=n:gsub("%.[^.]+$",""),path=p,group=group,id=ident(p:sub(#S.base+1))}
            end
        end
    end
    if fs.attributes(S.base,"mode")=="directory" then
        local id=ident("/")
        groups[#groups+1]={name="Wallpapers",id=id}
        pcall(folder,S.base,id,0)
    end
    S.cache={all=all,groups=groups}
    return S.cache
end
function S.pool(group,includeHidden)
    local a={}
    for _,e in ipairs(S.scan().all)do
        if (group=="all" or group==e.group or (group=="near" and e.roman and e.roman<=3)
         or (group=="far" and e.roman and e.roman>3) or (group=="favorites" and has(S.v.stars,e.id)))
         and (includeHidden or not has(S.v.omit,e.id)) and fs.attributes(e.path,"mode")=="file" then a[#a+1]=e end
    end
    return a
end
local function order(a,n)
    if S.v.order~="shuffle" or #a<2 then return end
    -- Use local arithmetic so that choosing a wallpaper never reseeds other plugins.
    local cycle=math.floor(n/#a)
    local seed=(#a==2 and 137 or (cycle*251+137)%2147483647)
    for i=#a,2,-1 do
        seed=(seed*48271)%2147483647
        local j=seed%i+1
        a[i],a[j]=a[j],a[i]
    end
    -- The first and last positions draw from disjoint groups in every bag.
    -- This avoids both boundary repeats and a fixed lead photograph.
    local ids={}
    for i,e in ipairs(a)do ids[i]=e.id end
    table.sort(ids)
    local mid=ids[math.floor(#ids/2)]
    for i=1,#a do if a[i].id<=mid then a[1],a[i]=a[i],a[1];break end end
    for i=#a,2,-1 do if a[i].id>mid then a[#a],a[i]=a[i],a[#a];break end end
end
function S.number(day)
    if S.v.rotation=="sleep" then return serial end
    if S.v.rotation=="weekly" then return math.floor(day/7) end
    if S.v.rotation=="manual" then return 0 end
    return day
end
function S.advance()
    if S.v.rotation=="sleep" then serial=serial+1 end
end
function S.custom()
    return S.v.collection~="roman" or S.v.rotation~="inherit" or S.v.omit~="" or S.v.order~="sequence" or S.v.focus~="none"
end
function S.resolve(n)
    local v=S.v
    if v.focus~="none" and n==P.day() then
        for _,e in ipairs(S.scan().all)do
            if e.id==v.focus and fs.attributes(e.path,"mode")=="file" then return e end
        end
    end
    local a=S.pool(v.collection)
    if #a==0 then return end
    order(a,n)
    return a[n%#a+1]
end
function S.info(e)
    local field=e.roman and meta[e.roman]
    local lines={e.name}
    if field then
        local function put(t)lines[#lines+1]=t end
        put(field[9]);put("NASA source field · "..field[1])
        put("RA "..field[2].." (h m s)    Dec "..field[3].." (° ′ ″)")
        put("Approximate distance · "..field[4])
        put("No formal distance error quoted on the image page.")
        put("Original field · "..field[5].." across")
        put("Kobo crop · 1072 × 1448 pixels. No astrometric calibration.")
        put("Roman Wide Field Instrument · proposal "..field[8])
        put(field[6].."\n"..field[7])
        put(field.credit);put(field.url)
    else lines[#lines+1]="Local image · "..e.path:match("[^/]+$") end
    ui:show(require("ui/widget/textviewer"):new{title=e.name,text=table.concat(lines,"\n\n")})
end
local function selectValue(b,k,label,nextMenu)
    local choices={}
    for _,value in ipairs(options[k])do
        local v=value
        choices[#choices+1]={v..(S.v[k]==v and " ✓" or ""),function()
            if S.save({[k]=v}) then S.redraw(b);if nextMenu then nextMenu()end end
        end}
    end
    P.menu(b,label,choices)
end
function S.choice(b,k,label,again)
    return {label.." · "..S.v[k],function()selectValue(b,k,label,again)end}
end
function S.collection(b)
    S.cache=nil
    local rows={}
    for _,g in ipairs(S.scan().groups)do
        local id,name=g.id,g.name
        local n=#S.pool(id)
        rows[#rows+1]={name.." · "..n..(id==S.v.collection and " ✓" or ""),function()
            if n==0 then return P.note("Empty collection. Include a photo or add favorites first.") end
            if S.save({collection=id,focus="none"}) then S.redraw(b);P.note("Collection selected · "..name) end
        end}
    end
    P.menu(b,"Choose collection",rows)
end
function S.actions(b,e,view,again)
    local star,omit=has(S.v.stars,e.id),has(S.v.omit,e.id)
    local function mark(k)
        if S.mark(k,e.id) then S.redraw(b);again() end
    end
    P.menu(b,e.name,{
        {"View full size",view},{"About this image",function()S.info(e)end},
        {star and "Remove favorite" or "Add favorite",function()mark("stars")end},
        {omit and "Include in rotation" or "Skip in rotation",function()mark("omit")end},
        {"Pin until resumed",function()if S.save({focus=e.id})then S.redraw(b);P.note("Pinned · "..e.name)end end},
        {"Back to gallery",again}})
end
function S.today()
    local path,name=P.photo(P.day())
    for _,e in ipairs(S.scan().all)do if e.path==path then return S.info(e)end end
    return S.info({name=name,path=path,roman=name=="Orion Nebula" and 1 or nil})
end
function S.menu(b)
    local function again()S.menu(b)end
    local function reset()if S.save({rotation="inherit",order="sequence",collection="roman",focus="none",omit=""})then S.redraw(b);P.note("Using your original Sky schedule.")end end
    local rows={
        {"All photographs",function()S.cache=nil;S.gallery(b,S.pool("all",true),1,true) end},
        {"Choose collection",function()S.collection(b)end},
        {"About current image",S.today},
        S.choice(b,"rotation","Schedule",again),S.choice(b,"order","Order",again),
        {"Next and hold",function()
            local now=P.photo(P.day())
            local a=S.pool(S.v.collection)
            if #a==0 then return P.note("Empty collection.")end
            order(a,P.day())
            local next=a[1]
            for i,e in ipairs(a)do if e.path==now then next=a[i%#a+1]end end
            if S.save({focus=next.id})then S.redraw(b);P.note(next.name)end
        end},
        {"Resume rotation",function()if S.save({focus="none"}) then S.redraw(b)end end},
        {"Restore original Sky schedule",reset},
        {"How collections work",function()P.note("Place PNG or JPEG files up to 12 MiB and 6 megapixels in Wallpapers or one folder below it. Reopen the gallery after USB.\n\nInherit follows Sky and appearance. Sleep advances when you put the device to sleep. Manual holds the first photo until you pick another. Pin overrides the schedule. A missing collection falls back to Roman.")end}}
    P.menu(b,"Astronomy gallery",rows)
end
return S
