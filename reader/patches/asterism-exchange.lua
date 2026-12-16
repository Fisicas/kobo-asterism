-- Explicit, per-document transfers. Never execute an exchange file.
return function(T)
local P=T.P
local X={}
local N=T.fetch("notes")
local fields={"pos","page","kind","chapter","text","note","date"}
local function hex(s)return (s:gsub(".",function(c)return ("%02x"):format(c:byte())end))end
local function unhex(s)
    assert(#s%2==0 and not s:find("[^%da-f]"))
    return (s:gsub("..",function(c)return string.char(tonumber(c,16))end))
end
local function line(a)
    local out={}
    for _,k in ipairs(fields)do out[#out+1]=hex(a[k] or "")end
    return table.concat(out,"\t")
end
function X.encode(id,pos,rows)
    local lines={"Asterism-Exchange-1",id,hex(pos)}
    for _,a in ipairs(rows)do lines[#lines+1]=line(a)end
    local body=table.concat(lines,"\n").."\n"
    if #body>4000000 then return end
    return body..T.hash(body).."\n"
end
function X.parse(data,id,book)
    assert(data and #data<=4000065 and #id==64 and id:match("^%x+$"))
    local body,hash=data:match("^(.*\n)(%x+)\n$")
    assert(body and T.hash(body)==hash)
    local key,pos,rest=body:match("^Asterism%-Exchange%-1\n(%x+)\n(%x*)\n(.*)$")
    assert(key==id)
    pos=unhex(pos)
    assert(#pos>0 and #pos<=4096 and not pos:find("[%c]"))
    local rows={}
    for raw in rest:gmatch("([^\n]*)\n")do
        local row={book=book}
        local i=0
        for part in (raw.."\t"):gmatch("(.-)\t")do
            i=i+1;assert(i<=#fields)
            row[fields[i]]=unhex(part)
        end
        assert(i==#fields and #rows<20000)
        rows[#rows+1]=row
    end
    return pos,rows
end
local function identity(row)return row.pos.."\0"..row.date end
function X.compare(here,other)
    local seen,places={},{}
    for _,a in ipairs(here)do seen[line(a)]=true;places[identity(a)]=true end
    local out,n={},0
    for _,a in ipairs(other)do
        if not seen[line(a)]then
            if places[identity(a)]then n=n+1;a.conflict=true end
            out[#out+1]=a;seen[line(a)]=true;places[identity(a)]=true
        end
    end
    return out,n
end
local function store(book)return T.cfg.."external-"..T.id(book)..".txt"end
function X.external(book)
    local raw=T.read(store(book),4000300)
    if not raw then return {}end
    local id,size,time,data=raw:match("^(%x+)\t(%d+)\t(%-?%d+)\n(.*)$")
    local attr=T.fs.attributes(book.path)
    if not id or not attr or tonumber(size)~=attr.size or tonumber(time)~=attr.modification then return {}end
    local ok,_,rows=pcall(X.parse,data,id,book)
    if ok then return rows end
    return {}
end
local function location(r,pos)
    if r.paging then
        local n=tonumber(pos)
        if n and n==math.floor(n)and n>=1 and n<=r.document:getPageCount() then return "page "..n end
    elseif pos:sub(1,1)=="/" and r.document:isXPointerInDocument(pos)then
        return "reflowable location · rendered page "..r.document:getPageFromXPointer(pos)
    end
end
function X.move(r,book,pos,id)
    if T.reader()~=r or r.document.file~=book.path or not location(r,pos) then return false end
    local current=T.position(r)
    if not location(r,current)then return false end
    if not T.write(T.cfg.."return-"..T.id(book)..".txt",id.."\n"..current,true)then return false end
    return T.gotoPos(r,pos)
end
local function preview(b,r,book,id,data)
    local ok,pos,other=pcall(X.parse,data,id,book)
    if not ok then return P.note("Invalid file or different edition. Nothing changed.")end
    local here=N.collect(book)
    local additions,n=X.compare(here,other)
    local target=location(r,pos)
    local now=T.position(r)
    local opts={}
    if target and pos~=now then
        opts[#opts+1]={"Compare positions",function()
            T.menu(b,"Current "..(location(r,now) or "unknown").." · incoming "..target,{
                {"Keep current",function()end},
                {"Go to incoming position",function()
                    if T.position(r)~=now or not X.move(r,book,pos,id) then P.note("Position changed or no reliable match.")end
                end}})
        end}
    else opts[#opts+1]={target and "Positions match" or "Cannot map position · keep current",function()end}end
    if #additions>0 then
        opts[#opts+1]={"Review "..#additions.." incoming notes",function()N.browse(b,additions,0)end}
        opts[#opts+1]={"Keep alongside local notes",function()
            T.confirm(b,"Keep both versions of "..n.." possible conflicts?",function()
                local all=X.external(book)
                local add=X.compare(all,other)
                for _,a in ipairs(add)do all[#all+1]=a end
                local attr=T.fs.attributes(book.path)
                local raw=X.encode(id,pos,all)
                if raw and T.write(store(book),id.."\t"..attr.size.."\t"..attr.modification.."\n"..raw,true)then
                    P.note("Incoming notes saved separately. Original annotations unchanged.")
                else P.note("Import not saved. Check storage and size.")end
            end)
        end}
    end
    opts[#opts+1]={"Cancel",function()end}
    T.menu(b,#additions.." new · "..n.." possible conflicts",opts)
end
local function digest(book,done)
    if T.busy()then return P.note("Finish the current task first.")end
    local f=io.open(book.path,"rb")
    if not f then return P.note("Book unavailable.")end
    local init=T.fs.attributes(book.path)
    local update=require("ffi/sha2").sha256()
    local bytes=0
    T.run("Verifying edition · SHA-256",function()
        local data=f:read(262144)
        if not data then return false end
        bytes=bytes+#data;assert(bytes<=init.size);update(data);return true
    end,function()
        local a=T.fs.attributes(book.path)
        assert(bytes==init.size and a.size==bytes and a.modification==init.modification)
        done(update())
    end,function()f:close()end)
end
function X.menu(b)
    local book,r=T.current(b)
    if not r or b then return P.note("Open a local book, then use the reader’s Asterism menu.")end
    local folder=T.home.."/Exchange"
    local opts={
        {"Export position and notes",function()
            T.confirm(b,"Write private notes and location to Study/Exchange?",function()
                digest(book,function(id)
                    local data=X.encode(id,T.position(r),N.collect(book))
                    if not data then return P.note("Exchange exceeds the 4 MB limit.")end
                    local path=folder.."/"..id.."-"..os.date("%Y%m%d-%H%M%S")..".ast"
                    if T.dir(T.home) and T.dir(folder) and T.write(path,data)then P.note("Exported to Study/Exchange. Copy the .ast file to the other device’s Study/Inbox.")
                    else P.note("Export unavailable.")end
                end)
            end)
        end},
        {"Review matching inbox files",function()
            digest(book,function(id)
                local inbox=T.home.."/Inbox"
                local choices={}
                if T.fs.attributes(inbox,"mode")=="directory"then
                    for file in T.fs.dir(inbox)do
                        local name=file
                        if name:match("^"..id.."%-%d+%-%d+%.ast$")then
                            choices[#choices+1]={name:sub(66),function()preview(b,r,book,id,T.read(inbox.."/"..name,4000065))end}
                        end
                    end
                end
                if #choices==0 then return P.note("No matching edition in Study/Inbox.")end
                T.menu(b,"Matching exports",choices)
            end)
        end},
        {"Undo position change",function()
            local raw=T.read(T.cfg.."return-"..T.id(book)..".txt",4200) or ""
            local key,old=raw:match("^(%x+)\n(.*)$")
            if not old then return P.note("No previous exchange position.")end
            T.confirm(b,"Verify edition and return?",function()
                digest(book,function(id)
                    if id~=key or not X.move(r,book,old,id) then P.note("Different edition or position unavailable.")end
                end)
            end)
        end},
        {"Compare stock Kobo progress",function()
            local raw=T.read(T.home.."/Inbox/Native-progress.tsv",1048576)
            if not raw then return P.note("No stock reader comparison. Use native-import from the USB service tool.")end
            digest(book,function(id)
                for key,status,pct in raw:gmatch("(%x+)\t(%d+)\t([%d.]+)\n") do
                    if key==id and tonumber(pct) and tonumber(pct)<=100 then
                        return T.text("Stock Kobo progress",T.clean(book.title).."\n\nKobo snapshot · "..pct.."% · "..(status=="2" and "finished" or "reading").."\nKOReader · "..(location(r,T.position(r)) or "unknown").."\n\nMatched by path and size at import, then checked against the file hash. Percentages cannot identify an exact page. Reading position unchanged.")
                    end
                end
                P.note("No stock reading record matches this edition.")
            end)
        end},
        {"How exchange works",function()P.note("Only exchange files you trust. Match by full book SHA-256. Review positions separately. Notes stay in the Asterism browser and never replace native highlights. No network access.")end}}
    T.menu(b,"Offline exchange",opts)
end
return X
end
