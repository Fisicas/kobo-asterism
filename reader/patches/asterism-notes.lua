-- Parse plain KOReader sidecar tables as data. Never run book-supplied Lua.
return function(T)
local P=T.P
local N={}
local function decode(src)
    local i=1
    local function space()
        while true do
            i=src:find("%S",i) or #src+1
            if src:sub(i,i+1)~="--"then return end
            i=(src:find("\n",i+2,true) or #src)+1
        end
    end
    local function accept(s)
        space();if src:sub(i,i+#s-1)==s then i=i+#s;return true end
    end
    local escapes={n="\n",r="\r",t="\t",a="\a",b="\b",v="\v",f="\f"}
    local function value(depth)
        assert(depth<40)
        space()
        local ch=src:sub(i,i)
        if ch=='"' or ch=="'"then
            i=i+1;local parts={}
            while true do
                local p=assert(src:find("["..ch.."\\]",i))
                parts[#parts+1]=src:sub(i,p-1)
                if src:sub(p,p)==ch then i=p+1;return table.concat(parts)end
                local esc=src:sub(p+1,p+1)
                local n=src:match("^%d%d?%d?",p+1)
                if n then parts[#parts+1]=string.char(tonumber(n));i=p+1+#n
                else parts[#parts+1]=escapes[esc] or esc;i=p+2 end
            end
        end
        if accept("{")then
            local t={}
            while not accept("}")do
                local k
                if accept("[")then k=value(depth+1);assert(accept("]") and accept("="))
                else
                    local key=src:match("^([%a_][%w_]*)%s*=",i)
                    if key then k=key;i=i+#key;assert(accept("="))else k=#t+1 end
                end
                assert(type(k)=="string" or type(k)=="number")
                t[k]=value(depth+1);accept(",")
            end
            return t
        end
        if accept("true")then return true end
        if accept("false")then return false end
        if accept("nil")then return nil end
        local num=assert(src:match("^[%+%-]?[%d.]+[eE]?[%+%-]?%d*",i))
        i=i+#num;return assert(tonumber(num))
    end
    assert(accept("return"))
    local t=value(0);space();assert(i>#src and type(t)=="table");return t
end
N.decode=decode
local function str(s)return type(s)=="string" and s or type(s)=="number" and tostring(s) or ""end
local function md(s)
    return (str(s):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;"):gsub("([\\%[%]_*`#|])","\\%1"):gsub("\r",""))
end
function N.record(book,x)
    local pos=str(x.page)
    local page=str(x.pageref)
    if page=="" then page=str(x.pageno) end
    if page=="" and tonumber(pos) then page=pos end
    return {book=book,pos=pos,page=page,chapter=str(x.chapter),text=str(x.text),note=str(x.note),date=str(x.datetime),
        kind=x.drawer and "Highlight" or x.note and "Note" or "Bookmark"}
end
function N.label(a)
    return (a.conflict and "Conflict · " or a.imported and "Imported · " or "")..(a.page~="" and "p. "..a.page or "Location").." · "..(a.note~="" and a.note or a.text~="" and a.text or a.kind)
end
function N.matches(a,q)
    return (table.concat({a.book.title or "",T.author(a.book),a.chapter,a.text,a.note,a.kind,a.page}," "):lower():find(q:lower(),1,true)~=nil)
end
function N.collect(book)
    local r=T.reader()
    local rows={}
    if r and r.document and r.document.file==book.path and r.annotation then
        rows=r.annotation.annotations or {}
    else
        local file=require("docsettings"):findSidecarFile(book.path,true)
        if file then
            local raw=assert(T.read(file,2097152))
            rows=decode(raw).annotations or {}
        end
    end
    local out={}
    for _,x in ipairs(rows)do out[#out+1]=N.record(book,x)end
    if T.enabled("exchange") and T.file(T.cfg.."external-"..T.id(book)..".txt")then
        local X=T.fetch("exchange")
        local extra=X.compare(out,X.external(book))
        for _,a in ipairs(extra)do a.imported=true;out[#out+1]=a end
    end
    return out
end
function N.markdown(list)
    local result={"# Reading notes","Exported "..os.date("%Y-%m-%d")..". Page references follow the edition or the recorded reader pagination."}
    local prev
    for i,a in ipairs(list)do
        local b=a.book
        if b.path~=prev then
            local props=b.props or {}
            local author=T.author(b)
            result[#result+1]="## "..md(T.clean(b.title))
            local fields={author~="" and author or "Author unavailable"}
            for _,v in ipairs{str(props.publisher),str(b.year or props.publication_year),str(props.isbn),str(b.format)}do
                if v~=""then fields[#fields+1]=T.clean(v)end
            end
            result[#result+1]=md(table.concat(fields," · "))
            prev=b.path
        end
        local label=(a.imported and "Imported " or "")..a.kind.." "..i
        if a.chapter~=""then label=label.." · "..T.clean(a.chapter)end
        if a.page~=""then label=label.." · p. "..a.page end
        result[#result+1]="### "..md(label)
        if a.date~=""then result[#result+1]=md(a.date)end
        if a.text~=""then result[#result+1]="> "..md(a.text):gsub("\n","\n> ")end
        if a.note~=""then result[#result+1]="**Note**  "..md(a.note):gsub("\n","\n    ")end
        if a.pos~="" and not tonumber(a.pos)then result[#result+1]="Location · "..md(a.pos)end
    end
    return table.concat(result,"\n\n").."\n"
end
function N.export(b,list)
    if #list==0 then return P.note("No notes to export.")end
    T.confirm(b,"Save "..#list.." private entries in Study?",function()
        local path=T.home.."/Notes-"..os.date("%Y%m%d-%H%M%S")..".md"
        if T.dir(T.home) and T.write(path,N.markdown(list))then P.note("Saved "..path:match("[^/]+$").." in Study.")
        else P.note("Export failed. Check space or try again later.")end
    end)
end
function N.select(b,a)
    T.menu(b,T.clean(N.label(a)),{
        {"Read note and citation",function()T.text(T.clean(a.book.title),N.markdown({a}))end},
        {"Go to source",function()T.open(b,a.book,a.pos)end},
        {"Export this entry",function()N.export(b,{a})end}})
end
function N.browse(b,list,skipped)
    local function show(q)
        local opts,res={},{}
        opts[1]={"Search all fields",function()T.input("Book, author, chapter, text, note or page",show)end}
        if q~=""then opts[#opts+1]={"Clear search",function()show("")end}end
        opts[#opts+1]={"Export results to Markdown",function()N.export(b,res)end}
        for _,v in ipairs(list)do
            local a=v
            if q=="" or N.matches(a,q)then
                res[#res+1]=a
                opts[#opts+1]={T.clean(N.label(a)).." · "..T.clean(a.book.title),function()N.select(b,a)end}
            end
        end
        T.menu(b,"Notes · "..#res..(skipped>0 and " · "..skipped.." skipped" or ""),opts)
    end
    show("")
end
function N.menu(b)
    local books=T.localbooks(b)
    local result,i,skipped={},1,0
    T.run("Reading local annotations",function()
        for j=1,5 do
            local book=books[i];if not book then return false end
            i=i+1
            local ok,list=pcall(N.collect,book)
            if ok then for _,v in ipairs(list)do result[#result+1]=v end
            else skipped=skipped+1 end
        end
        return true
    end,function()N.browse(b,result,skipped)end)
end
return N
end
