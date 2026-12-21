-- Asterism 2.0.0 · local review. No account data, executable preferences or background timer.
local UI=require("ui/uimanager")
local lfs=require("libs/libkoreader-lfs")
local root=require("datastorage"):getDataDir()
local P={root=root,dir=root.."/patches/",home="/mnt/onboard",errors={}}
local schema={
 enabled={"on","off"},sky={"daily","weekly","fixed","stock"},photo={"1","2","3","4","5","6"},
 hour={"6","0","1","2","3","4","5","7","8","9","10","11","12","13","14","15","16","17","18","19","20","21","22","23"},
 sleep={"match","cover","custom","stock"},caption={"on","off"},battery={"on","off"},
 clock={"on","off"},bar={"normal","small","large"},position={"current","top","middle","bottom"},
 opacity={"current","20","40","60","80","100"},widgets={"current","40","60","80","100"},
 quick={"center","right","off"},reader={"on","off"},corner={"wide","narrow","off"},
 night={"on","off"},rotate={"on","off"},offline={"off","on"},cover={"original","gray","contrast","color"},
 filter={"all","device","remote","updates","review"},sort={"Title","Author","Series","Catalog"},
 format={"All","EPUB","PDF","DJVU","CBZ","MOBI"},remember={"on","off"},density={"normal","compact","large"},
 power={"20","30","40","50"},charging={"off","on"},limit={"50","10","25"},
}
for _,k in ipairs({"wifi","nightmode","rotation","light","warmth","refresh","capture","files","home","library","sync","suspend"}) do
    schema["show_"..k]={"on","off"}
end
local function contains(list,v)
    for _,allowed in ipairs(list or {}) do if v==allowed then return true end end
end
local function defaults()
    local v={}
    for k,values in pairs(schema) do v[k]=values[1] end
    return v
end
local function encode(v)
    local lines={}
    for k,list in pairs(schema) do
        if not contains(list,v[k]) then return end
        lines[#lines+1]=k.."="..v[k]
    end
    table.sort(lines)
    return "Asterism-03\n"..table.concat(lines,"\n").."\n"
end
local function parse(text)
    if not text or #text>4096 then return end
    text=text:gsub("\r\n","\n")
    local result={}
    for k,v in text:gmatch("\n([%a_]+)=([%w]+)") do
        if not contains(schema[k],v) or result[k] then return end
        result[k]=v
    end
    if encode(result)==text then return result end
end
local path=root.."/settings/asterism-preferences.txt"
local function read(file)
    local f=io.open(file,"rb")
    if not f then return end
    local data=f:read(4097)
    f:close()
    return parse(data)
end
local function write(file,t)
    local data=encode(t)
    if not data then return end
    local tmp=file..".part"
    local f=io.open(tmp,"wb")
    if not f then return end
    local wrote=f:write(data)
    if not f:close() or not wrote or not read(tmp) then return end
    if not os.rename(tmp,file) then return end
    return encode(read(file) or {})==data
end
local saved=read(path)
P.invalid=not saved and lfs.attributes(path,"mode")~=nil
P.v=saved or defaults()
P.active=P.v.enabled=="on"
-- Set a clean page once. Keep subsequent choices in Aleph and KOReader.
local prefs=G_reader_settings
if P.active and prefs and not prefs:readSetting("asterism_clean_page_v1") then
    local aleph=prefs:readSetting("aleph") or {}
    local footer=prefs:readSetting("footer")
    if not footer then
        footer=require("util").tableDeepCopy(require("apps/reader/modules/readerfooter").default_settings)
    end
    aleph.bookends_enabled=false
    footer.lock_tap=true
    footer.disable_progress_bar=true
    prefs:saveSetting("aleph",aleph)
    prefs:saveSetting("footer",footer)
    prefs:saveSetting("reader_footer_mode",0)
    prefs:saveSetting("copt_status_line",1)
    prefs:saveSetting("asterism_clean_page_v1",true)
end
function P.note(text)
    UI:show(require("ui/widget/infomessage"):new{text=text,show_icon=false})
end
function P.save(delta)
    local nextValues={}
    for k in pairs(schema) do nextValues[k]=delta[k] or P.v[k] end
    if not write(path,nextValues) then P.note("Settings could not be saved. Check storage.");return false end
    P.invalid=false
    for k,v in pairs(nextValues) do P.v[k]=v end
    P.revision=(P.revision or 0)+1
    return true
end
-- Only display and gesture values cross devices. No account or transfer state.
local portable={}
for k in ("sky photo hour sleep caption battery clock bar position opacity widgets quick reader corner night rotate cover density"):gmatch("%a+") do portable[k]=true end
for k in pairs(schema)do if k:match("^show_")then portable[k]=true end end
function P.display(raw)
    local t={}
    if raw then
        for k,v in raw:gmatch("\n([%a_]+)=([%w]+)")do t[k]=v end
    else t=P.v end
    local rows={}
    for k in pairs(portable)do
        if not contains(schema[k],t[k]) then return end
        rows[#rows+1]=k.."="..t[k]
    end
    table.sort(rows)
    local encoded="Display-1\n"..table.concat(rows,"\n").."\n"
    if not raw then return encoded end
    if encoded==raw then return t end
end
function P.menu(b,title,choices)
    if b and not b.closed and b.choices then return b:choices(title,choices) end
    local menu,items=nil,{}
    for _,row in ipairs(choices) do
        local action=row[2]
        items[#items+1]={text=row[1],callback=function() UI:close(menu);action() end}
    end
    menu=require("ui/widget/menu"):new{title=title,item_table=items,is_popout=false,is_borderless=true,modal=true}
    UI:show(menu)
end
function P.options(b,title,fields,extra)
    local function reopen() P.options(b,title,fields,extra) end
    local rows={}
    for _,field in ipairs(fields) do
        local k,label=field[1],field[2]
        local function name(v) return (field[3] and field[3][v]) or v end
        rows[#rows+1]={label.." · "..name(P.v[k]),function()
            local opts={}
            for _,choice in ipairs(schema[k]) do
                local val=choice
                opts[#opts+1]={name(val),function()
                    if P.save({[k]=val}) then
                        if b and b.mode=="home" and not b.closed then pcall(b.updateItems,b) end
                        reopen()
                    end
                end}
            end
            P.menu(b,label,opts)
        end}
    end
    for _,row in ipairs(extra or {}) do rows[#rows+1]=row end
    P.menu(b,title,rows)
end
local function recover(b)
    local export=P.home.."/Asterism-preferences.txt"
    local function apply(v)
        if not v then return P.note("Invalid or missing Asterism-preferences.txt. No changes made.") end
        local changes={}
        for k,value in pairs(v) do
            if P.v[k]~=value then changes[#changes+1]=k.." → "..value end
        end
        if #changes==0 and not P.invalid then return P.note("These preferences already match.") end
        table.sort(changes)
        local preview={{"Apply changes · restart KOReader",function()
            if P.save(v) then P.note("Preferences saved. Restart KOReader to apply all changes.") end
        end},{"Cancel",function()end}}
        for _,line in ipairs(changes) do preview[#preview+1]={line,function()end} end
        P.menu(b,"Preview · "..#changes.." changes",preview)
    end
    local function exportNow()
        P.note(write(export,P.v) and "Saved Asterism-preferences.txt in device storage." or "Export failed.")
    end
    P.menu(b,"Preferences and recovery",{
        {"Export display and control preferences",function()
            if lfs.attributes(export,"mode") then
                P.menu(b,"Replace previous export?",{{"Replace export",exportNow},{"Cancel",function()end}})
            else exportNow() end
        end},
        {"Preview import from device storage",function() apply(read(export)) end},
        {"Restore Asterism defaults",function() apply(defaults()) end},
        {P.v.enabled=="on" and "Disable enhancements after restart" or "Enable enhancements after restart",function()
            local t=parse(encode(P.v))
            t.enabled=P.v.enabled=="on" and "off" or "on"
            apply(t)
        end},
        {"Recovery instructions",function()
            P.note("After disabling, reopen Asterism in the KOReader main menu to enable it. Over USB, rename settings/asterism-preferences.txt under KOReader to reset preferences. The original Aleph configuration stays in place.")
        end},
    })
end
local function about()
    local ver="unknown"
    pcall(function() ver=require("version"):getShortVersion() end)
    return "Asterism 2.0.0 · local review\nKOReader "..ver.." · Aleph 1.5.0 target"
end
function P.diag(b)
    local lines={about()}
    local function add(t) lines[#lines+1]=t end
    add((P.active and "Enabled" or "Disabled")..(P.invalid and " · invalid preferences, defaults in use" or ""))
    local usage=require("util").diskUsage(P.home)
    if usage and usage.available then add(("%.2f GiB free"):format(usage.available/1073741824)) end
    local dir=P.home.."/Screenshots"
    local n=0
    if lfs.attributes(dir,"mode")=="directory" then
        for f in lfs.dir(dir) do if f:lower():match("%.png$") then n=n+1 end end
        add("Screenshots folder · "..n.." PNGs")
    else add("Screenshots folder unavailable") end
    local nimg=0
    for _,s in ipairs(P.photos or {}) do
        if lfs.attributes(root.."/roman-daily/"..s..".png","mode")=="file" then nimg=nimg+1 end
    end
    add("Roman images · "..nimg.."/6")
    if P.on("library") and P.library and b and b.local_library then
        local ok,model=pcall(P.library.load,b)
        if ok and model then
            local c=model.counts
            add(("Library · %d on device · %d remote · %d to check"):format(c.device,c.remote,c.review))
            add("Catalog · "..(model.at and os.date("%b %d %H:%M",model.at) or "undated"))
            if P.sync and P.sync.status then add(P.sync.status(model.scope)) end
        else add("Offline catalog unavailable") end
    end
    if P.queueStatus then add(P.queueStatus()) end
    if P.lastCovers then add(P.lastCovers) end
    for _,err in ipairs(P.errors) do add(err) end
    P.note(table.concat(lines,"\n"))
end
local function sky(b)
    local labels={}
    for i,name in ipairs(P.photos or {}) do labels[tostring(i)]=name end
    local function preview(nextOne)
        if not P.photo then return P.note("Enable Asterism and restart first.") end
        local file,name=P.photo(P.day()+(nextOne and 1 or 0))
        if not lfs.attributes(file,"mode") then return P.note("Image unavailable.") end
        UI:show(require("ui/widget/imageviewer"):new{file=file,modal=true,fullscreen=true,with_title_bar=true,title_text=name,buttons_visible=false})
    end
    if P.sky and P.sky.custom() then
        return P.menu(b,"Sky and appearance",{
            {"Astronomy gallery · override active",function()P.sky.menu(b)end},
            {"Preview current image",function()preview(false)end},{"Preview next image",function()preview(true)end},
            {"Appearance and change hour",function()P.options(b,"Appearance",{{"hour","Change hour · local"},{"opacity","Wallpaper opacity"},{"widgets","Widget opacity"}})end},
            {"About this photograph",P.sky.today}})
    end
    P.options(b,"Sky and appearance",{{"sky","Rotation"},{"photo","Fixed photograph",labels},{"hour","Change hour · local"},
        {"opacity","Wallpaper opacity"},{"widgets","Widget opacity"}},{
        {"Preview current Roman field",function() preview(false) end},{"Preview next field",function() preview(true) end},
        {"Advance to next and hold",function()
            if not P.day then return end
            if P.sky and P.sky.custom() then return P.note("Use Next and hold in Astronomy gallery.")end
            if P.save({sky="fixed",photo=tostring((P.day()+1)%6+1)}) then
                if b then pcall(b.updateItems,b) end
                preview(false)
            end
        end},
        {"About this photograph",function()
            if not P.day then return end
            if P.sky then return P.sky.today()end
            local _,title=P.photo(P.day())
            P.note(title.."\nNancy Grace Roman Space Telescope\nNASA, STScI, Caltech/IPAC\n1072 × 1448 portrait crop\n\nDisplay photograph. No calibrated measurements.")
        end}
    })
end
function P.settings(b)
    if not P.active then return recover(b) end
    local rows={
        {"Sky and appearance",function() sky(b) end},
        {"Sleep screen",function()
            P.options(b,"Sleep screen",{{"sleep","Image",{match="Roman sky",cover="Book cover",custom="Custom image",stock="KOReader"}},
                {"caption","Astronomy caption"},{"clock","Sleeping since"},{"battery","Battery"},{"position","Bar position"},{"bar","Text size"}},
                {{"Custom image instructions",function() P.note("Place Asterism.png or Asterism.jpg in Images on device storage. Use a 1072 × 1448 portrait image. If missing, the Roman field is used.") end}})
        end},
        {"Library and downloads",function()
            P.options(b,"Library and downloads",{{"filter","Start filter"},{"sort","Sort"},{"format","Format"},{"remember","Remember changes"},
                {"density","Row size"},{"offline","Work offline · Asterism"},{"charging","Charging only"},{"power","Minimum charge %"},{"limit","Book limit in MiB"}})
        end},
        {"Gestures",function() P.options(b,"Gestures",{{"quick","Swipe down from top"},{"reader","Swipe in a book"},{"corner","Screenshot gesture",{wide="Bottom third · both sides",narrow="Lower right in Aleph",off="Off"}},
            {"night","Aleph night shortcut"},{"rotate","Aleph rotation shortcut"}}) end},
        {"Diagnostics",function() P.diag(b) end},
        {"Preferences and recovery",function() recover(b) end},
        {"About Asterism",function() P.note(about().."\n\nLocal review build for Kobo Clara Colour.\nBuilt on KOReader and Aleph. Astronomy images credit NASA, STScI and Caltech/IPAC.") end},
    }
    if P.sky and P.sky.settings then P.sky.settings(b,rows) end
    if P.tools then P.tools(b,rows) end
    if P.modules then table.insert(rows,1,{"Layouts and modules",function()P.modules.open(b)end}) end
    if P.study then
        table.insert(rows,1,{"Study and library",function()P.study.main(b)end})
    end
    P.menu(b,"Asterism",rows)
end
package.loaded.asterism=P
function P.on(k)return not P.modules or P.modules.on(k)end
if P.active then
    local ready,mod=pcall(dofile,P.dir.."asterism-layouts.lua")
    if ready and type(mod)=="table" and type(mod.on)=="function" then P.modules=mod
    else P.errors[#P.errors+1]="Layout controls unavailable. Existing settings retained." end
    local loaded=pcall(function()
        P.sky=dofile(P.dir.."asterism-sky.lua")
        dofile(P.dir.."asterism-media.lua")
        dofile(P.dir.."asterism-suite.lua")
    end)
    if not loaded then P.sky=nil;P.errors[#P.errors+1]="Sky extensions unavailable" end
    local readyStudy,study=pcall(dofile,P.dir.."asterism-study.lua")
    if readyStudy and type(study)=="table" then P.study=study
    else P.errors[#P.errors+1]="Study tools unavailable" end
    local ok=pcall(dofile,P.dir.."asterism-tools.lua")
    if not ok then P.errors[#P.errors+1]="Optional tools failed to load" end
end
require("userpatch").registerPatchPluginFunc("aleph",function(plugin)
    local loader=package.loaded.pluginloader
    if type(loader)=="table" and loader.loaded_plugins then
        plugin=loader.loaded_plugins.aleph or plugin
    end
    local ui=plugin.ui
    if ui and ui.menu and ui.menu.registerToMainMenu and not ui.asterism_menu then
        local entry={addToMainMenu=function(_,items)
            items.asterism={text="Asterism",callback=function()
                local b=plugin.browser
                P.settings(b and not b.closed and b or nil)
            end}
        end}
        ui.menu:registerToMainMenu(entry)
        ui.asterism_menu=true
    end
    if P.modules and not pcall(P.modules.bind,plugin) then
        P.errors[#P.errors+1]="Some interface controls unavailable"
    end
    if P.active and P.bindQuick then
        if not pcall(P.bindQuick,plugin) then P.errors[#P.errors+1]="Quick controls unavailable" end
    end
end)
return P
