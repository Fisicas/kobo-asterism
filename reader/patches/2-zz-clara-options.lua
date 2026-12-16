local P=package.loaded.asterism
if P and not P.active then return end
-- KOReader Clara Colour. Loaded after 2-roman-daily.lua. No polling or wake alarms.
local settings=G_reader_settings
local Device=require("device")
local Screen=Device.screen
local log=require("logger")
local lfs=require("libs/libkoreader-lfs")
local patch=require("userpatch")
local Event=require("ui/event")
local function tell(text)
    local ok=pcall(function() require("aleph_toast").show(text,{timeout=1.4}) end)
    if not ok then
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{text=text,timeout=1.4,show_icon=false})
    end
end

-- The native box is 2/3 of the display plus an info icon. Replace its content
-- before the Roman label uses the message's height for positioning.
local function compact(group,preview)
    local ss=preview or require("ui/screensaver")
    if ss.prefix~="" or (ss.screensaver_type~="random_image" and ss.screensaver_type~="cover") or not ss.show_message then return end
    local template=settings:readSetting("screensaver_message")
    if template~="Sleeping since %m   %B %b%" or not group or not group[2] then return end
    local bar=group[2]
    if not bar.widget or not bar.vertical_position then return end
    local sz=17
    if P then
        if P.v.sleep=="stock" or (P.on and not P.on("sleep")) then return end
        bar.vertical_position=({top=0.14,middle=0.50,bottom=0.93})[P.v.position] or bar.vertical_position
        sz=({small=14,large=20})[P.v.bar] or sz
        if P.v.clock=="off" then template="%B %b%"
        elseif P.v.battery=="off" then template="Sleeping since %m" end
    end
    local text
    if ss.ui and ss.ui.bookinfo then text=ss.ui.bookinfo:expandString(template)end
    if not text and preview then
        local cap=Device:getPowerDevice():getCapacity()
        text=(P.v.clock=="on" and "Sleeping since "..os.date("%H:%M") or "")..(P.v.battery=="on" and "  "..cap.."%" or "")
    end
    local extra=""
    if P and P.sky then
        if P.v.clock=="off" and P.v.battery=="off" then text="" end
        local ok,s=pcall(P.sky.extra,ss.ui)
        if ok and s and s~="" then extra=(text~="" and " · " or "")..s end
    end
    text=(text or "")..extra
    local bb=require("ffi/blitbuffer")
    local t=require("ui/widget/textwidget"):new{
        text=text, max_width=extra~="" and math.floor(Screen:getWidth()*0.84) or nil, face=require("ui/font"):getFace("smallinfofont",sz),
        fgcolor=bb.COLOR_BLACK, padding=0,
    }
    local gap=math.max(5,math.floor(Screen:getWidth()/90))
    local frame=require("ui/widget/container/framecontainer"):new{
        t, radius=gap, background=bb.COLOR_WHITE,color=bb.COLOR_BLACK,
        bordersize=math.max(1,math.floor(gap/6)),margin=0,
        padding=math.floor(gap/2),padding_left=gap*2,padding_right=gap*2,
    }
    if frame:getSize().w<=Screen:getWidth()*0.94 then
        bar.widget=frame
    end
end
if P and P.sky then P.sky.compact=compact end
local SW=require("ui/widget/screensaverwidget")
local init=SW.init
SW.init=function(self,...)
    local ok,err=pcall(compact,self.widget)
    if not ok then log.warn("Clara: native sleep message retained",err) end
    return init(self,...)
end

-- Direct corner shots. Explicitly named captures and callbacks still use
-- KOReader's normal screenshot action. Preserve diagonal screenshot gestures.
local function capture(ui)
    local dir=settings:readSetting("screenshot_dir")
    if dir~="/mnt/onboard/Screenshots" or lfs.attributes(dir,"mode")~="directory" then return false end
    local prefix="Screenshot"
    if ui and ui.document and ui.document.file then
        local name=ui.document.file:match("[^/]+$") or "Book"
        name=name:gsub('[%c<>:"/\\|%?%*]',"_")
        if #name>110 then name=name:sub(1,110):gsub("[\128-\191]+$",""):gsub("[\192-\255]$","") end
        local page=type(ui.getCurrentPage)=="function" and tonumber(ui:getCurrentPage())
        prefix=prefix.."_"..name..(page and "_p"..page or "")
    end
    local stem=dir.."/"..prefix..os.date("_%Y-%m-%d_%H%M%S")
    local path=stem..".png"
    local i=1
    while lfs.attributes(path,"mode") do
        i=i+1
        if i>100 then return false end
        path=stem.."_"..i..".png"
    end
    Screen:shot(path)
    return (lfs.attributes(path,"size") or 0)>0
end
local function snap(ui)
    local ok,saved=pcall(capture,ui)
    tell(ok and saved and "Screenshot saved" or "Screenshot failed")
    return true
end
local Shot=require("ui/widget/screenshoter")
local original=Shot.onScreenshot
Shot.onScreenshot=function(self,name,callback)
    if name or callback or settings:readSetting("screenshot_dir")~="/mnt/onboard/Screenshots" then
        return original(self,name,callback)
    end
    return snap(self.ui)
end
-- Aleph covers the reader's standard touch zones. Route just the assigned
-- gestures there. Keep taps, book handling, screen lock and other actions intact.
local function bindBrowser()
    local Browser=require("aleph_browser")
    if Browser.clara_corner_v1 then return end
    local old=Browser.onGesture
    assert(type(old)=="function")
    Browser.onGesture=function(self,ges)
        if not self.closed and not self.board_edit and not Device.screen_saver_mode and ges and self.plugin and self.plugin.ui then
            local ui=self.plugin.ui
            if ges.ges=="two_finger_tap" and ges.pos and ges.pos.y>=Screen:getHeight()*7/8 then
                if ges.pos.x>=Screen:getWidth()*7/8 and (not P or (P.v.corner~="off" and not P.capture)) then return snap(nil) end
                if ges.pos.x<=Screen:getWidth()/8 and (not P or P.v.night=="on") then
                    ui:handleEvent(Event:new("ToggleNightMode"))
                    return true
                end
            elseif ges.ges=="two_finger_swipe" and ges.direction=="southeast" and (not P or P.v.rotate=="on") then
                ui:handleEvent(Event:new("SwapRotation"))
                return true
            end
        end
        return old(self,ges)
    end
    Browser.clara_corner_v1=true
end
require("dispatcher"):registerAction("clara_cwa",{category="none",event="ClaraCWA",title="Aleph: Calibre-Web library",reader=true})
patch.registerPatchPluginFunc("aleph",function(plugin)
    plugin.onClaraCWA=function(self)
        local ok,err=pcall(function()
            self:onShowAleph()
            self.browser:loadBooks({},nil,false,"cweb")
        end)
        if not ok then log.warn("Clara: library shortcut",err); tell("Open Calibre-Web from Aleph") end
        return true
    end
    local ok,err=pcall(bindBrowser)
    if not ok then log.warn("Clara: Aleph shortcut setup",err) end
end)
