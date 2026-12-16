-- Local index and existing catalog only. No OPDS requests or file deletion.
return function(T)
local P=T.P
local O={}
local MiB=1048576
local function size(book)return tonumber(book.size) or 0 end
local function fmt(book)return (book.format or book.path:match("%.([^%.]+)$") or "?"):upper() end
local function progress(book)return tonumber(book.progressPercentage) or 0 end
local function norm(s)return T.clean(s):lower():gsub("%s+"," "):gsub("^ ",""):gsub(" $","")end
local function genres(book)
    local out={}
    for _,v in ipairs(type(book.genres)=="table" and book.genres or {})do out[#out+1]=T.clean(type(v)=="table" and v.name or v)end
    return table.concat(out,", ")
end
local function state(book)
    if book.readStatus=="read" or progress(book)>=100 then return "finished"end
    return progress(book)>0 and "reading" or "unread"
end
function O.matches(v,f)
    local function check(want,s)return not want or norm(s):find(norm(want),1,true)end
    return check(f.title,v.title) and check(f.author,T.author(v)) and check(f.series,v.series)
        and check(f.subject,genres(v)) and (not f.format or fmt(v)==f.format)
        and (not f.state or state(v)==f.state)
        and (not f.min or size(v)>=f.min*MiB) and (not f.max or size(v)<=f.max*MiB)
end
local function describe(v)
    return table.concat({T.clean(v.title),T.author(v),T.clean(v.series).." "..T.clean(v.seriesIndex),genres(v),
        ("%s · %.2f MiB · %.1f%%"):format(fmt(v),size(v)/MiB,progress(v))},"\n")
end
local function chooseCover(b,book)
    local chooser=require("ui/widget/pathchooser"):new{select_directory=false,path=P.home,
        file_filter=function(name)return name:lower():match("%.png$") or name:lower():match("%.jpe?g$")end,
        onConfirm=function(path)
            if not T.coverValid(path) or not P.sky or not P.sky.safeImage(path)then return P.note("Choose a PNG or JPEG in device storage up to 6 MP and 12 MiB.")end
            T.confirm(b,"Use this image in Asterism?",function()T.setCover(book,path)end)
        end}
    T.UI:show(chooser)
end
local function bookMenu(b,book)
    local pin=T.ids("pins")[T.id(book)]
    T.menu(b,book.title,{
        {"Open document",function()T.open(b,book)end},
        {"Edition details",function()T.text("Local book",describe(book))end},
        {pin and "Unpin" or "Pin to references",function()if T.toggle("pins",T.id(book))then P.note("References updated.")end end},
        {"Choose display cover",function()chooseCover(b,book)end},
        {"Restore display cover",function()T.setCover(book,nil)end}})
end
local function show(b,books,f)
    local matches={}
    for _,v in ipairs(books)do if O.matches(v,f)then matches[#matches+1]=v end end
    T.list(b,"Local results · "..#matches,matches,function(v)bookMenu(b,v)end)
end
local fields={"title","author","series","subject","format","state","min","max"}
local function rules(b,books,f)
    local choices={{"Show matching books",function()show(b,books,f)end}}
    local function refresh()rules(b,books,f)end
    for _,v in ipairs(fields)do
        local key=v
        local unit=(key=="min" or key=="max") and " MiB" or ""
        choices[#choices+1]={key..unit.." · "..(f[key] or "any"),function()
            local function set(s)
                if s=="*" then f[key]=nil
                elseif unit~="" then
                    local n=tonumber(s)
                    if not n or n<0 or n>100000 then return P.note("Enter a size in MiB.")end
                    f[key]=n
                else f[key]=key=="format" and s:upper() or s:lower() end
                refresh()
            end
            if key=="state"then
                T.menu(b,"Reading state",{{"Any",function()set("*")end},{"Unread",function()set("unread")end},
                    {"Reading",function()set("reading")end},{"Finished",function()set("finished")end}})
            else T.input(key..unit.." · * clears",set)end
        end}
    end
    choices[#choices+1]={"Save smart collection",function()
        T.input("Collection name",function(name)
            local path=T.cfg.."rules.txt"
            local raw=T.read(path) or ""
            local parts={name}
            for _,k in ipairs(fields)do parts[#parts+1]=tostring(f[k] or "")end
            if #raw>=240000 or not T.write(path,raw..table.concat(parts,"\t").."\n",true)then P.note("Collection could not be saved.")
            else P.note("Saved filter. Matching books update when reopened.")end
        end)
    end}
    choices[#choices+1]={"Clear all filters",function()rules(b,books,{})end}
    T.menu(b,"Combine filters",choices)
end
local function collections(b,books)
    local rows={{"Build a filter",function()rules(b,books,{})end}}
    local function add(label,t)rows[#rows+1]={label,function()show(b,books,t)end}end
    add("In progress",{state="reading"});add("Unread PDFs",{format="PDF",state="unread"})
    add("Small unread books",{max=5,state="unread"});add("Over 50 MiB",{min=50})
    for line in (T.read(T.cfg.."rules.txt") or ""):gmatch("[^\n]+")do
        local t={}
        for part in (line.."\t"):gmatch("(.-)\t")do t[#t+1]=part end
        if #t==9 then
            local filter={}
            for i,k in ipairs(fields)do if t[i+1]~=""then filter[k]=t[i+1]end end
            filter.min,filter.max=tonumber(filter.min),tonumber(filter.max)
            add(t[1],filter)
        end
    end
    T.menu(b,"Dynamic collections",rows)
end
function O.group(rows)
    local dup,series={},{}
    for _,row in ipairs(rows)do
        local key=norm(row.title)
        if key~=""then dup[key]=dup[key] or {};table.insert(dup[key],row)end
        if row.series and row.series~=""then
            local g=series[row.series] or {n=0,here=0,byIndex={},items={}}
            series[row.series]=g
            g.n=g.n+1;g.here=g.here+(row.book and 1 or 0)
            local num=tonumber(row.volume)
            if num then g.byIndex[num]=true end
            g.items[#g.items+1]=row
        end
    end
    return series,dup
end
function O.gaps(g)
    local max=0
    for v in pairs(g.byIndex)do if v%1==0 and v<=200 then max=math.max(v,max)end end
    local gaps={}
    for v=1,max do if not g.byIndex[v]then gaps[#gaps+1]=v end end
    return table.concat(gaps,", ")
end
local function compare(b,group,label,series)
    local opts={}
    if series then
        local missing=O.gaps(series)
        opts[1]={"Catalog coverage · "..series.here.."/"..series.n,function()
            P.note("Missing integer indices through 200 · "..(missing~="" and missing or "none found").."\nGaps and additional editions require review. Counts use only the cached catalog.")
        end}
    end
    table.sort(group,function(x,y)return (tonumber(x.volume) or math.huge)<(tonumber(y.volume) or math.huge)end)
    for _,v in ipairs(group)do
        local r=v
        local status=r.review and "Review" or r.book and "Local" or "Remote"
        opts[#opts+1]={T.clean(r.volume).." · "..status.." · "..r.format.." · "..r.title,function()
            local formats={}
            for _,f in ipairs(r.entry.files or {})do formats[#formats+1]=(f.ext or "?").." · "..(f.size and ("%.1f MiB"):format(f.size/MiB) or "size unknown")end
            T.text("Compare edition",table.concat({r.title,r.author,r.series.." "..T.clean(r.volume),status,table.concat(formats,"\n"),"Catalog ID · "..r.id},"\n"))
        end}
    end
    T.menu(b,label,opts)
end
local function catalog(b,dup)
    if not b or not b.local_library or not P.on("library")then return P.note("Open the organizer from Aleph Home with Unified library enabled.")end
    if T.busy()then return P.note("Finish the current job first.")end
    local model=P.library.load(b)
    if not model then return P.note("Offline catalog unavailable.")end
    local series,duplicates=O.group(model.rows)
    local opts={}
    for name,group in pairs(dup and duplicates or series)do
        local n,g=name,group
        if not dup or #g>1 then
            local label=dup and (#g.." · "..g[1].title) or (g.here.."/"..g.n.." · "..n)
            opts[#opts+1]={label,function()if dup then compare(b,g,label)else compare(b,g.items,n,g)end end}
        end
    end
    table.sort(opts,function(x,y)return x[1]<y[1]end)
    T.menu(b,dup and "Title matches · review only" or "Local / cached series entries",opts)
end
function O.stats(books)
    local by,states,bytes={},{},0
    for _,v in ipairs(books)do
        local k=fmt(v);local status=state(v)
        by[k]=(by[k] or 0)+1;states[status]=(states[status] or 0)+1;bytes=bytes+size(v)
    end
    local lines={}
    for k,v in pairs(by)do table.insert(lines,k.." · "..v)end
    for k,v in pairs(states)do table.insert(lines,k.." · "..v)end
    table.sort(lines)
    return ("%d books · %.1f MiB\n"):format(#books,bytes/MiB)..table.concat(lines,"\n")
end
function O.menu(b)
    local books=T.localbooks(b)
    local opts={{"Smart collections",function()collections(b,books)end},
        {"Advanced filters",function()rules(b,books,{})end},
        {"Series coverage and gaps",function()catalog(b,false)end},
        {"Compare matching titles",function()catalog(b,true)end},
        {"Local statistics",function()T.text("Books on this device",O.stats(books))end},
        {"Largest files · review only",function()
            table.sort(books,function(x,y)return size(x)>size(y)end)
            local lines={}
            for i=1,math.min(#books,20)do local v=books[i]
                lines[#lines+1]={("%.1f MiB · %s · %s"):format(size(v)/MiB,state(v),v.title),function()bookMenu(b,v)end}
            end
            T.menu(b,"Consider archiving finished files first",lines)
        end}}
    if b and P.sync and P.on("library")then
        opts[#opts+1]={"Existing batch previews and queue",function()P.sync.transfers(b)end}
    end
    T.menu(b,"Library organizer",opts)
end
return O
end
