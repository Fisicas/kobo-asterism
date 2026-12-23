-- Quick panel, local cover inspection, library actions. No startup scans.
local P=assert(package.loaded.asterism)
local UI=require("ui/uimanager")
local Device=require("device")
local lfs=require("libs/libkoreader-lfs")
local note=P.note
local function action(b,fn)
    return function()
        if b and b.closed then return end
        if not pcall(fn) then note("Control unavailable here. Try the original KOReader menu.") end
    end
end
-- Center touch layout. All coordinates are relative to the displayed
-- orientation. Reserve one-finger swipes only. Native taps, pinches, two-finger
-- motion, page turns and opposite-thumb shortcuts use their original handlers.
local function origin(g)
    if g.ges=="swipe" then return g.pos end
    if g.ges=="pan" and not g.mousewheel_direction then return g.start_pos end
end
local function center(pos)
    local w=Device.screen:getWidth()
    return pos.x*5>=w and pos.x*5<=4*w
end
function P.hitSwipe(event)
    local g=event and event.handler=="onGesture" and event.args and event.args[1]
    if not g or g.direction~="south" or UI._input_gestures_disabled or Device.screen_saver_mode then return false end
    local pos=origin(g)
    if not pos or not pos.x or not pos.y or pos.y<0 then return false end
    if P.v.quick=="center" then return pos.y*8<Device.screen:getHeight() and center(pos) end
    -- Keep the optional right-hand profile as configured.
    local x=pos.x/Device.screen:getWidth()
    return P.v.quick=="right" and pos.y<=Device.screen:getHeight()*0.06 and x>=0.68 and x<0.94
end
local function readerEnabled()
    return P.on("reader") and P.v.reader=="on"
end
function P.routeTouch(target,e,b,plugin,page)
    local g=e and e.handler=="onGesture" and e.args and e.args[1]
    if not g or (g.direction~="north" and g.direction~="south") then return false end
    local pos=origin(g)
    if not pos or not pos.x or not pos.y or target.closed or target.board_edit
      or Device.screen_saver_mode or UI._input_gestures_disabled or P.panel
      or UI:getTopmostVisibleWidget()~=target then return false end
    local reader=not b
    if reader and not readerEnabled() then return false end
    if P.hitSwipe(e) then
        if g.ges=="pan" and (g.distance or 0)<Device.screen:getHeight()*0.045 then return true end
        return pcall(P.quick,b,plugin,page)
    end
    -- The main Aleph browser already owns these exact side strips. In the
    -- reader and Unified, reuse its distance scaling and on-screen feedback.
    if P.v.quick~="center" or not (reader or page) or center(pos) then return false end
    if g.ges=="pan" then return true end -- commit once, on the final swipe
    local board=package.loaded.aleph_browser
    if not board or not board.adjustLight then return false end
    local surface={dimen={w=Device.screen:getWidth(),h=Device.screen:getHeight()}}
    local ok,handled=pcall(board.adjustLight,surface,g)
    if ok and handled then
        if reader then target:handleEvent(require("ui/event"):new("HandledAsSwipe")) end
        return true
    end
    return false
end
local function bindMenu(ui)
    local menu=ui.menu
    if not menu or menu.asterism_touch or not menu.onSwipeShowMenu then return end
    local original=menu.onSwipeShowMenu
    -- A native center extension used to open a different menu just below
    -- the quick panel. Decline only the swipe there, leaving vertical scroll
    -- and the native tap target intact. No global ReaderMenu changes.
    function menu:onSwipeShowMenu(g)
        local pos=g and origin(g)
        if pos and pos.y and g.direction=="south" and P.v.quick=="center"
          and pos.y*8>=Device.screen:getHeight() and readerEnabled()
          and UI:getTopmostVisibleWidget()==ui and not UI._input_gestures_disabled
          and not Device.screen_saver_mode then return end
        return original(self,g)
    end
    menu.asterism_touch=true
end

local labels={{"wifi","Wi-Fi"},{"nightmode","Night mode"},{"rotation","Rotate"},{"light","Brightness"},
    {"warmth","Warmth"},{"refresh","Full refresh"},{"capture","Screenshot"},{"files","Files"},
    {"home","Home"},{"library","Library"},{"sync","Transfers"},{"suspend","Sleep"}}
local function controls(b)
    local fields={}
    for _,item in ipairs(labels) do fields[#fields+1]={"show_"..item[1],item[2]} end
    P.options(b,"Quick panel controls",fields)
end
-- Only the panel's return from CCW to upright arms one clockwise turn.
-- Check elapsed time on demand so there is no scheduled wakeup or auto-rotation.
local clockwise_until
function P.rotateQuick(ui)
    local screen=Device.screen
    local time=require("ui/time")
    local mode=screen:getRotationMode()
    local target=screen.DEVICE_ROTATED_UPRIGHT
    if mode==screen.DEVICE_ROTATED_UPRIGHT then
        local clockwise=clockwise_until and time.boottime_or_monotonic()<=clockwise_until
        target=clockwise and screen.DEVICE_ROTATED_CLOCKWISE or screen.DEVICE_ROTATED_COUNTER_CLOCKWISE
    end
    clockwise_until=nil
    ui:handleEvent(require("ui/event"):new("SetRotationMode",target))
    if mode==screen.DEVICE_ROTATED_COUNTER_CLOCKWISE and screen:getRotationMode()==screen.DEVICE_ROTATED_UPRIGHT then
        clockwise_until=time.boottime_or_monotonic()+time.s(10)
    end
end

function P.quick(b,plugin,page)
    if Device.screen_saver_mode or UI._input_gestures_disabled then return end
    plugin=plugin or (b and b.plugin)
    local ui=plugin and plugin.ui
    local origin=UI:getTopmostVisibleWidget()
    if P.panel then return end
    local dialog,grid,line=nil,{},{}
    local function closePanel()
        if P.panel~=dialog then return false end
        UI:close(dialog)
        return true
    end
    local function event(name,value)
        return function() ui:handleEvent(require("ui/event"):new(name,value)) end
    end
    local function item(key,text,fn,keep)
        if key and P.v["show_"..key]=="off" then return end
        if (key=="library" or key=="sync") and not P.on("library") then return end
        if key=="files" and not P.on("files") then return end
        line[#line+1]={text=text,callback=function()
            if P.panel~=dialog then return end
            if not keep and not closePanel() then return end
            if not fn then return end
            -- Let button highlights and any closing panel finish repainting.
            UI:tickAfterNext(action(b,function()
                if Device.screen_saver_mode or UI._input_gestures_disabled then return end
                if UI:getTopmostVisibleWidget()==(keep and dialog or origin) then fn() end
            end))
        end}
        if #line==3 then grid[#grid+1]=line;line={} end
    end
    local function finishLine()
        if #line>0 then grid[#grid+1]=line;line={} end
    end
    local function withBoard(fn)
        return function()
            if page and not page.closed then page:close() end
            if not b then plugin:onShowAleph(true);b=plugin.browser end
            if b and not b.closed then fn(b) end
        end
    end
    local power=Device:getPowerDevice()
    local function light(k,label,amount,cmd)
        if P.v["show_"..k]=="off" then return end
        local function shift(delta)
            return function()
                local target=math.max(0,math.min(100,amount+delta))
                if cmd=="SetFlWarmth" then target=power:toNativeWarmth(target) end
                event(cmd,target)()
                P.quick(b,plugin,page)
            end
        end
        finishLine()
        item(k,"− 10",shift(-10))
        item(k,label.." "..amount.."%",event("ShowFlDialog"))
        item(k,"+ 10",shift(10))
    end
    item(nil,"↑ Close")
    item("capture","Screenshot",function() P.capture(nil,"quick-page") end)
    item("capture","Panel shot",function() P.capture(nil,"quick-panel") end,true)
    finishLine()
    item("wifi","Wi-Fi",event("ToggleWifi"))
    item("nightmode","Night",event("ToggleNightMode"))
    item("rotation","Rotate",function() P.rotateQuick(ui) end)
    light("light","Light",power:frontlightIntensity(),"SetFlIntensity")
    light("warmth","Warmth",power:frontlightWarmth(),"SetFlWarmth")
    item("refresh","Refresh",event("FullRefresh"))
    item("files","Files",function() if P.sky then P.sky.files(b) else P.browse(b) end end)
    item("library","Library",withBoard(P.openLibrary))
    item("sync","Transfers",withBoard(function(board) P.sync.transfers(board) end))
    item("suspend","Sleep",event("RequestSuspend"))
    item("home","Home",withBoard(function(board)
        board.mode="home";board.index_kind=nil;board.return_to_index=nil;board:updateItems()
    end))
    item(nil,"Asterism",function() P.settings(b) end)
    item(nil,"KOReader",function() ui.menu:onShowMenu() end)
    finishLine()
    local strip,hit
    if P.sky and not b and ui and ui.document and P.on("reader") then
        local ok,widgets,handler=pcall(P.sky.strip,ui,closePanel)
        if ok then strip,hit=widgets,handler end
    end
    dialog=require("ui/widget/buttondialog"):new{_added_widgets=strip,title=os.date("%H:%M").."     ·     "..power:getCapacity().."%",buttons=grid,width_factor=0.95,rows_per_page=6}
    -- The stock movable wrapper toggles alpha on hold. Only this instance
    -- should be fixed, opaque and anchored at the top of the screen.
    dialog[1].ignore="height"
    dialog.movable.unmovable=true
    dialog.movable.alpha=nil
    dialog.movable.ges_events={}
    local handle,closed=dialog.handleEvent,dialog.onCloseWidget
    function dialog:handleEvent(e)
        local g=e and e.handler=="onGesture" and e.args and e.args[1]
        if hit and g and not UI._input_gestures_disabled and not Device.screen_saver_mode and hit(g)then return true end
        if g and g.ges=="swipe" and g.direction=="north"
          and not UI._input_gestures_disabled and not Device.screen_saver_mode then
            -- Leave scrolling inside an overflowing grid available in landscape.
            if not self.cropping_widget or (g.pos and self.movable.dimen and
              g.pos.y<self.movable.dimen.y+self.top_to_content_offset) then
                return closePanel()
            end
        end
        local handled=handle(self,e)
        if g and not UI._input_gestures_disabled then return true end
        return handled
    end
    function dialog:onCloseWidget(...)
        if P.panel==self then P.panel=nil end
        return closed(self,...)
    end
    UI:show(dialog)
    P.panel=dialog
end
local function hook(target,reader,plugin)
    if not target or target.asterism_panel or not target.handleEvent then return end
    local old=target.handleEvent
    function target:handleEvent(e)
        if reader and P.study and P.study.gesture and P.study.enabled("study") and P.on("reader")
          and P.study.hit(self,e) then return true end
        local board
        if not reader then board=self end
        if P.routeTouch(self,e,board,plugin,nil) then return true end
        return old(self,e)
    end
    target.asterism_panel=true
end
function P.bindQuick(plugin)
    hook(require("aleph_browser"),false,nil)
    if plugin.ui and plugin.ui.document then hook(plugin.ui,true,plugin); bindMenu(plugin.ui) end
end

-- Derived images are local, disposable previews. The original cache is never written.
local function size(path) return path and lfs.attributes(path,"size") end
local function original(r)
    local path=require("aleph_cweb").coverFile(r.entry)
    if not path and r.link and r.link.cover then path=P.root.."/cache/aleph/cweb/"..r.link.cover end
    if not size(path) then path=r.book and r.book.cover_path end
    if size(path) then return path end
end
local function decode(path)
    local n=size(path)
    if not n or n<32 or n>12*1048576 then return end
    local ok,img=pcall(function() return require("ui/renderimage"):renderImageFile(path,false) end)
    if ok and img and img.getWidth then return img end
end
local function adjust(img,mode)
    if mode=="color" then img:adjustSaturation(1.25)
    elseif mode=="gray" then img:adjustSaturation(0)
    elseif mode=="contrast" then
        local BB=require("ffi/blitbuffer")
        local function stretch(v) return math.min(255,math.max(0,math.floor((v-128)*1.15+128.5))) end
        for y=0,img:getHeight()-1 do for x=0,img:getWidth()-1 do
            local c=img:getPixel(x,y):getColorRGB32()
            img:setPixel(x,y,BB.ColorRGB32(stretch(c.r),stretch(c.g),stretch(c.b),c.alpha))
        end end
    end
end
local cache=P.root.."/cache/asterism"
local function variant(path,mode)
    local k=require("ffi/sha2").sha256(table.concat({path,size(path) or 0,lfs.attributes(path,"modification") or 0,mode},"|"))
    return cache.."/"..k..".png"
end
function P.coverPath(path)
    if path and P.v.cover~="original" then
        local file=variant(path,P.v.cover)
        if size(file) then return file end
    end
    return path
end
local function preview(r,mode,keep)
    local path=original(r)
    local img=decode(path)
    if not img then return note("No readable cached image.") end
    local ok=pcall(function()
        if img:getWidth()*img:getHeight()>4000000 and mode~="original" then error("large") end
        adjust(img,mode)
        if keep then
            local file=variant(path,mode)
            if not size(file) then
                require("util").makePath(cache)
                local tmp=file..".part"
                img:writePNG(tmp)
                local check=assert(decode(tmp))
                check:free()
                assert(os.rename(tmp,file))
            end
            P.save({cover=mode})
        end
        UI:show(require("ui/widget/imageviewer"):new{image=img,image_disposable=true,modal=true,fullscreen=true,
            with_title_bar=true,title_text=r.title.." · "..mode,buttons_visible=false})
    end)
    if not ok then img:free();note("Preview unavailable. The original is unchanged.") end
end
function P.coverMenu(b,r)
    local rows={{"View original",function() preview(r,"original") end}}
    for _,value in ipairs({"color","contrast","gray"}) do
        local mode=value
        rows[#rows+1]={"Preview · "..mode,function() preview(r,mode) end}
        rows[#rows+1]={"Save separate copy · "..mode,function() preview(r,mode,true) end}
    end
    rows[#rows+1]={"Display originals",function() P.save({cover="original"}) end}
    P.menu(b,r.title,rows)
end
function P.scan(b)
    if (P.study and P.study.task) or (P.sync and P.sync.job) then return note("Finish the current task before scanning covers.") end
    if P.scanning then P.scanning.stop=true;return end
    local model,err=P.library.load(b)
    if not model then return note(err) end
    local scan={n=0,bytes=0,missing={},bad={},small={}}
    P.scanning=scan
    local function results()
        P.scanning=nil
        P.lastCovers=("%d covers checked · %.1f MiB\n%d missing · %d unreadable or oversized · %d small"):format(
            scan.n,scan.bytes/1048576,#scan.missing,#scan.bad,#scan.small)
        if b.closed or Device.screen_saver_mode or scan.stop or UI:getTopmostVisibleWidget()~=b then return end
        local rows={{"Summary · "..scan.n.." checked",function() note(P.lastCovers) end}}
        for _,pair in ipairs({{"Missing","missing"},{"Unreadable or oversized","bad"},{"Small · under 180 × 240","small"}}) do
            local list=scan[pair[2]]
            rows[#rows+1]={pair[1].." · "..#list,function()
                if #list==0 then return note("No matches.") end
                local opts={}
                for _,row in ipairs(list) do
                    local r=row
                    opts[#opts+1]={r.title,function()
                        if original(r) then P.coverMenu(b,r)
                        else note("Use Aleph’s missing-cover command when ready to connect. This scan is offline.") end
                    end}
                end
                P.menu(b,"Cover report",opts)
            end}
        end
        P.menu(b,"Cover Manager",rows)
    end
    local function advance()
        if scan.stop or b.closed or b.asterism_asleep or Device.screen_saver_mode then P.scanning=nil;return end
        for _=1,6 do
            local r=model.rows[scan.n+1]
            if not r then return results() end
            scan.n=scan.n+1
            local file=original(r)
            scan.bytes=scan.bytes+(size(file) or 0)
            local image=decode(file)
            if not file then table.insert(scan.missing,r)
            elseif not image then table.insert(scan.bad,r)
            else
                if image:getWidth()<180 or image:getHeight()<240 then table.insert(scan.small,r) end
                image:free()
            end
        end
        UI:scheduleIn(0.03,function()
            if not pcall(advance) then P.scanning=nil;note("Scan stopped. Original covers are unchanged.") end
        end)
    end
    pcall(function()require("aleph_toast").show("Checking covers offline…",{timeout=2})end)
    advance()
end
function P.tools(b,rows)
    if b then
        table.insert(rows,1,{"Quick settings",action(b,function() P.quick(b) end)})
    end
    if b and P.on("library") then
        table.insert(rows,2,{"Transfers and previews",action(b,function() P.sync.transfers(b) end)})
        table.insert(rows,3,{"Cover Manager",action(b,function()
            P.options(b,"Cover Manager",{{"cover","Display saved copies"}},{
                {P.scanning and "Stop scan · "..P.scanning.n or "Scan cached covers offline",function() P.scan(b) end},
                {"How to preview a cover",function() note("Hold a book in Unified library, then choose Cover. Saved variants apply on the next library draw. Originals are preserved.") end}})
        end)})
    end
    rows[#rows+1]={"Quick panel controls",function() controls(b) end}
end
