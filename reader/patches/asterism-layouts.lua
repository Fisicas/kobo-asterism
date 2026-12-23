-- Layout presets are transient. Only a confirmed Insights copy saves an Aleph page.
local P=assert(package.loaded.asterism)
local M={}
local fields={
 {"dashboard","Home layout","Preset","My Home"},
 {"library","Unified library","Show","Aleph only"},
 {"reader","Reader controls","Configured","KOReader"},
 {"highlights","Highlight menus","Configured","KOReader"},
 {"dictionary","Dictionary","Configured","KOReader"},
 {"contents","Table of contents","Configured","KOReader"},
 {"footnotes","Footnotes","Configured","KOReader"},
 {"files","File navigator","Show","Hide"},
 {"sleep","Sleep screen","Configured","KOReader"},
 {"astronomy","Roman photography","Configured","Off"},
 {"achievements","Goals and challenges","Configured","Hide"},
 {"social","Social shortcuts","Configured","Hide"},
}
local names={current="Current",minimal="Minimal",library="Library",study="Study"}
local description={
 current="Your saved Aleph Home in each orientation",
 minimal="Continue reading, Library and Search",
 library="Recent books, authors, series and collections",
 study="Current book, chapters, history and reference tools",
}
local function default()
    local v={layout="current"}
    for _,f in ipairs(fields) do v[f[1]]="on" end
    return v
end
local function copy(v)
    local w={layout=v.layout}
    for _,f in ipairs(fields) do w[f[1]]=v[f[1]] end
    return w
end
-- Canonical records reject extra, repeated, missing and out-of-order keys.
local function encode(v)
    if type(v)~="table" or not names[v.layout] then return end
    local lines={"Asterism-Layout-1","layout="..v.layout}
    for _,f in ipairs(fields) do
        local value=v[f[1]]
        if value~="on" and value~="off" then return end
        lines[#lines+1]=f[1].."="..value
    end
    return table.concat(lines,"\n").."\n"
end
local function parse(s)
    if type(s)~="string" or #s>1024 then return end
    local v={}
    for k,val in s:gmatch("\n([a-z]+)=([a-z]+)") do v[k]=val end
    if encode(v)==s then return v end
end
local file=P.root.."/settings/asterism-layout.txt"
local export=P.home.."/Asterism-layout.txt"
local lfs=require("libs/libkoreader-lfs")
local function read(path)
    local fp=io.open(path,"rb")
    if not fp then return end
    local raw=fp:read(2049);fp:close()
    if raw and #raw<=2048 then return (raw:gsub("\r\n","\n")) end
end
local function unpackState(raw)
    if not raw then return end
    local a,b=raw:match("^(.-)\n%-%-undo%-%-\n(.+)$")
    local v,prior=parse(a),parse(b)
    if v and prior then return v,prior end
end
local function write(path,raw)
    local tmp=path..".part"
    local f=io.open(tmp,"wb")
    if not f then return false end
    local ok=f:write(raw)
    if not f:close() or not ok or read(tmp)~=raw then return false end
    return os.rename(tmp,path) and read(path)==raw
end
local active,prior=unpackState(read(file))
if not active and lfs.attributes(file,"mode") then
    P.errors[#P.errors+1]="Invalid layout file. Using Current."
end
active=active or default()
M.parse=parse
function M.export()return encode(active)end
function M.replace(t)
    local s=encode(t)
    if not s or not write(file,s.."\n--undo--\n"..encode(active))then return false end
    prior,active=active,copy(t)
    return true
end
function M.on(key) return active[key]~="off" end
local function override()
    return M.on("dashboard") and active.layout~="current"
end
local function filtered()
    return not M.on("achievements") or not M.on("social")
end
local function commit(b,next)
    if b and b.board_edit then return P.note("Finish editing Home first.") end
    local encoded=encode(next)
    if not encoded or not write(file,encoded.."\n--undo--\n"..encode(active)) then
        return P.note("Layout could not be saved. Check device storage.")
    end
    prior,active=active,copy(next)
    if b and not b.closed and b.mode=="home" then
        local ok=pcall(b.updateItems,b)
        if not ok then
            local restore=prior
            local saved=write(file,encode(restore).."\n--undo--\n"..encode(default()))
            active,prior=restore,nil
            pcall(b.updateItems,b)
            return P.note(saved and "Home did not redraw. Previous layout restored." or
              "Home restored for this session. Check storage before restart.")
        end
    end
    P.note("Saved · "..names[active.layout].."\nReopen an existing menu or book to refresh its controls.")
end
local function preview(b,next)
    if not next then return P.note("Missing or invalid Asterism-layout.txt. No changes made.") end
    local rows={}
    local function line(label) rows[#rows+1]={label,function() P.note(label) end} end
    if next.layout~=active.layout then line("Home · "..names[active.layout].." → "..names[next.layout]) end
    for _,f in ipairs(fields) do
        local k=f[1]
        if next[k]~=active[k] then
            line(f[2].." → "..(next[k]=="on" and f[3] or f[4]))
        end
    end
    if #rows==0 then return P.note("This layout already matches.") end
    local n=#rows
    if next.dashboard=="off" then line("My Home will be used instead of the preset.")
    else line(description[next.layout]) end
    if next.layout~="current" or next.achievements=="off" or next.social=="off" then
        line("Large sizes may add a page. Swipe to see more.")
    end
    if next.reader=="off" and P.v.corner=="wide" then line("Two-thumb screenshots remain enabled.") end
    local when=active
    rows[#rows+1]={"Apply changes",function()
        if when~=active then return P.note("Layout changed. Review again.") end
        commit(b,next)
    end}
    rows[#rows+1]={"Cancel",function()end}
    P.menu(b,"Preview · "..n..(n==1 and " change" or " changes"),rows)
end
local function modules(b)
    local rows={}
    for _,field in ipairs(fields) do
        local f=field
        local key=f[1]
        local label=active[key]=="on" and f[3] or f[4]
        if key=="dashboard" and active[key]=="on" then label=names[active.layout] end
        rows[#rows+1]={f[2].." · "..label,function()
            local v=copy(active)
            v[key]=active[key]=="on" and "off" or "on"
            preview(b,v)
        end}
    end
    P.menu(b,"Modules · tap to preview",rows)
end
-- Aleph keeps separate custom pages per orientation. Copy once, never on redraw.
local function copyInsights(b)
    if b.closed or b.mode~="home" or b.board_edit or not b:boardLandscape() then
        return P.note("Open Home in landscape and finish editing first.")
    end
    if override() or filtered() then
        return P.note("Choose Current and turn off widget filters first.")
    end
    local store=require("aleph_board_store")
    local layout=require("aleph_board_layout")
    local metrics=require("aleph_board_metrics")
    local g=b:boardGeometry()
    if g.cols~=layout.columnsFor(metrics.get().LH) then
        return P.note("Portrait and landscape use different column counts. Customize Insights in landscape.")
    end
    local saved=b.settings[store.SETTING_KEY]
    local custom=store.read(b.settings).custom
    local function insights(landscape)
        local board=custom[store.layoutKey(g.cols,landscape)]
        for index,page in ipairs(board and board.pages or {}) do
            if page.id=="insights" then return page.items,index end
        end
    end
    local items,source=insights(false)
    local target,index=insights(true)
    if type(items)~="table" or #items==0 or type(target)~="table" then
        return P.note("Save a custom Home in both orientations and add widgets to portrait Insights first.")
    end
    if next(target) then return P.note("Landscape Insights already has widgets. Nothing changed.") end
    -- Use the same minimum sizes as the renderer, including older one-row shelves.
    local portrait=store.pages(b.settings,g.cols,b:boardHasLight(),false)
    if not portrait[source] or #layout.fitPage(g,portrait[source].base,{}).dropped>0 then
        return P.note("The widgets won't all fit. Try a smaller interface size.")
    end
    local updated=store.copy(saved)
    updated.custom[store.layoutKey(g.cols,true)].pages[index].items=store.copy(items)
    b:persistSetting(store.SETTING_KEY,updated)
    b:updateItems()
    P.note("Copied Insights. You can edit each orientation separately.")
end

function M.open(b)
    local rows={}
    for _,id in ipairs{"current","minimal","library","study"} do
        local key=id
        rows[#rows+1]={names[key]..(active.layout==key and active.dashboard=="on" and "  ✓" or ""),function()
            local v=copy(active); v.layout=key;v.dashboard="on"
            preview(b,v)
        end}
    end
    rows[#rows+1]={"Module switches",function() modules(b) end}
    if b and not b.closed and b.mode=="home" and b:boardLandscape() then
        rows[#rows+1]={"Copy portrait Insights",function()
            P.menu(b,"Copy widgets to empty landscape Insights?",{
                {"Copy once",function() copyInsights(b) end},
                {"Cancel",function() end}})
        end}
    end
    rows[#rows+1]={"Restore my original interface",function()preview(b,default())end}
    if prior then rows[#rows+1]={"Undo last change",function()preview(b,prior)end} end
    rows[#rows+1]={"Preview import",function()preview(b,parse(read(export)))end}
    local function save()
        P.note(write(export,encode(active)) and "Saved Asterism-layout.txt in device storage." or "Export failed.")
    end
    rows[#rows+1]={"Export layout and switches",function()
        if lfs.attributes(export,"mode") then
            P.menu(b,"Replace Asterism-layout.txt?",{{"Replace export",save},{"Cancel",function()end}})
        else save() end
    end}
    rows[#rows+1]={"How layouts work",function()
        P.note("Current uses your own Aleph Home. Presets change Home only. Use Module switches for individual features. Restore my original interface clears all overrides.\n\nUse Current with widget filters off to edit Home. Keep two-finger zoom gestures above the screenshot area.")
    end}
    P.menu(b,"Layouts and modules",rows)
end

-- Build transient pages from Aleph's own widget vocabulary. The saved
-- board_layout and per-orientation custom pages are never assigned here.
local function tile(kind,w,h,props)
    return {type=kind,cw=w,rh=h,chrome=kind=="hero" and "ink" or "line",props=props}
end
local function link(id,width)return tile("link",width or 1,1,{link=id})end
local function preset(which,cols,land,g)
    local items={}
    local function put(t)items[#items+1]=t end
    local function links(...)
        for _,id in ipairs{...} do put(link(id)) end
    end
    if which=="minimal" then
        put(tile("hero",cols==6 and 4 or (cols==4 and 2 or cols),2))
        local width=cols>=4 and 2 or 1
        put(link("library",width));put(link("search",width))
    elseif which=="library" then
        links("library","authors","series","collections")
        if cols>=4 then put(tile("cweb",2,1));links("search","history") end
        put(tile("shelf",cols,2,{source="recently-added"}))
        if cols==2 then put(tile("cweb",2,1));links("search","history") end
    else
        put(tile("hero",2,2))
        put(tile("chapters",2,1))
        links("search","history")
        if cols>=4 then
            links("collections","library")
            put(tile("also",2,1))
        end
        if not land then put(tile("shelf",cols,2,{source="in-progress"})) end
    end
    -- Home computes this geometry before asking for pages. Fit against
    -- that same grid. Carry the tail to another page at large UI sizes.
    local pages={}
    local layout=g and g.cols==cols and require("aleph_board_layout")
    repeat
        local tail=layout and layout.fitPage(g,items,{}).dropped or {}
        for i=#items,#items-#tail+1,-1 do items[i]=nil end
        pages[#pages+1]={id=#pages==0 and "home" or (#pages==1 and "library" or "p"..(#pages+1)),
            base=items,extras={}}
        items=tail
    until #items==0
    return pages,true
end
local awards={streak=true,goalpace=true,goals=true,goal_day=true,goal_month=true,
    goal_week=true,goal_pages=true,bingo=true,challenge=true,records=true,rhythm=true}
local function hide(item)
    return (not M.on("achievements") and awards[item.type])
        or (not M.on("social") and item.type=="booksheet")
end
local function bindBoard(B)
    if B.asterism_views or type(B.boardPages)~="function" then return end
    local old,edit,detail=B.boardPages,B.boardEnterEdit,B.detailSheetModel
    function B:boardPages(cols)
        if override() and not self.board_edit then
            return preset(active.layout,cols,self:boardLandscape(),self._board_geometry)
        end
        local pages,custom=old(self,cols)
        if filtered() and not self.board_edit then
            for _,page in ipairs(pages) do
                local keep={}
                for _,item in ipairs(page.base) do if not hide(item) then keep[#keep+1]=item end end
                if #page.base>0 and #keep==0 then keep[1]=link("library") end
                page.base=keep
            end
        end
        return pages,custom
    end
    if edit then
        function B:boardEnterEdit(...)
            if override() or filtered() then
                P.note("Restore my original interface in Layouts and modules before editing the saved Home.")
                return
            end
            return edit(self,...)
        end
    end
    if detail then
        function B:detailSheetModel(...)
            local model=detail(self,...)
            if not M.on("social") and model and model.rows then
                for i=#model.rows,1,-1 do
                    local a=model.rows[i].action
                    if a and a.kind=="menu-goodreads" then table.remove(model.rows,i) end
                end
            end
            return model
        end
    end
    B.asterism_views=true
end

-- Aleph installs its reader hooks before the userpatch callback. Route only
-- known Aleph 1.5.0 functions, keeping KOReader's own method as the alternative.
local hooks={
 {"reader","apps/reader/modules/readerconfig","onShowConfigMenu","aleph_reader_sheet","original"},
 {"dictionary","ui/widget/dictquicklookup","init","aleph_dictionary","original_init"},
 {"footnotes","ui/widget/footnotewidget","init","aleph_dictionary","original_init"},
 {"contents","apps/reader/modules/readertoc","onShowToc","aleph_toc","original"},
}
for name,key in pairs({showHighlightPrompt="original_prompt",showHighlightDialog="original_dialog",
    onShowHighlightMenu="original_menu",editHighlightColor="original",editHighlightStyle="original"}) do
    hooks[#hooks+1]={"highlights","apps/reader/modules/readerhighlight",name,"aleph_highlight",key}
end
local function source(fn,id)
    return type(fn)=="function" and debug.getinfo(fn,"S").source:match(id.."%.lua$")~=nil
end
local function route(h)
    local key,cls,method=h[1],package.loaded[h[2]],h[3]
    if type(cls)~="table" then return end
    local current=cls[method]
    if not source(current,h[4]) then return end
    local get=require("userpatch").getUpValue
    local native=get(current,h[5])
    if key=="contents" and source(native,"aleph_menu_skin") then native=get(native,"original") end
    if type(native)~="function" or current==native then
        P.errors[#P.errors+1]="Native menu unavailable · "..key
        return
    end
    cls[method]=function(...)
        if not M.on(key) then return native(...) end
        return current(...)
    end
end
function M.bind(plugin)
    local B=require("aleph_browser")
    bindBoard(B)
    if plugin.ui and plugin.ui.document then
        for _,h in ipairs(hooks) do
            if not pcall(route,h) then P.errors[#P.errors+1]="Reader hook unavailable · "..h[1] end
        end
        local sheet=package.loaded.aleph_reader_sheet
        if sheet and sheet.data and not sheet.asterism_social then
            local data=sheet.data
            sheet.data=function(...)
                local d=data(...)
                if not M.on("social") then d.goodreads=false end
                return d
            end
            sheet.asterism_social=true
        end
    end
end
return M
