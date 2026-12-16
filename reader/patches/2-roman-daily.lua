local P=package.loaded.asterism
if P and not P.active then return end
-- Roman photographs for Aleph Home and KOReader sleep. Clara Colour, 2026-12-14.
-- The clock is consulted only on an existing Home draw or a new sleep.
-- No alarm, background task, settings write, network call or image rewrite.
local directory = "/mnt/onboard/.adds/koreader/roman-daily/"
local original_home = "/mnt/onboard/.adds/koreader/settings/aleph_wallpaper.png"
local original_sleep = "/mnt/onboard/.adds/koreader/screensaver-orion"
local function managedSleep()
    local dir=G_reader_settings:readSetting("screensaver_dir")
    if type(dir)~="string" then return false end
    dir=dir:gsub("/+$","")
    return dir==original_sleep or dir=="/mnt/onboard/.adds/koreader/roman-daily"
        or dir==directory:gsub("/+$","") or (P and P.sky and P.sky.custom() and dir==P.sky.base)
end
local photos = {
    "Orion Nebula", "Carina Nebula Complex", "Galactic Center",
    "Fornax A", "Large Magellanic Cloud", "Abell 3128",
}
local function enabled(key)return not P or not P.on or P.on(key)end
local prefs=P and P.v or {hour="6",caption="on"}
if P then directory=P.root.."/roman-daily/" end
local lfs = require("libs/libkoreader-lfs")
local log = require("logger")
local patch = require("userpatch")
local saver = require("ui/screensaver")
local sleepWidget = require("ui/widget/screensaverwidget")
local floor = math.floor

-- A Gregorian date number in local civil time. DST can change a day's duration.
local function ordinal(y,m,d)
    if m <= 2 then y, m = y - 1, m + 12 end
    return 365*y + floor(y/4) - floor(y/100) + floor(y/400) + floor((153*(m-3)+2)/5) + d
end
local epoch = ordinal(2026,12,14)
local S=P and P.sky
local function day()
    local t = os.date("*t")
    local n=ordinal(t.year,t.month,t.day)-epoch-(t.hour<tonumber(prefs.hour) and 1 or 0)
    if S and S.v.rotation~="inherit" then return S.number(n) end
    if prefs.sky=="fixed" then return tonumber(prefs.photo)-1 end
    if prefs.sky=="weekly" then return floor(n/7) end
    return n
end
local function photo(n)
    if S and S.custom() then
        local ok,e=pcall(S.resolve,n)
        if ok and e then return e.path,e.name,e.roman~=nil end
    end
    local title = photos[n % #photos + 1]
    local path = directory .. title .. ".png"
    if lfs.attributes(path,"mode") == "file" then return path,title end
    return original_sleep .. "/Orion.png","Orion Nebula"
end

if P then P.day,P.photo,P.photos=day,photo,photos end

-- Only change the temporary result of config(). The saved Aleph path remains intact.
local function bindHome()
    local wp = require("aleph_wallpaper")
    if wp.roman_daily_v1 then return end
    local config, paint = wp.config, wp.Wall.paintTo
    assert(type(config)=="function" and type(paint)=="function")
    wp.config = function(settings)
        local c = config(settings)
        if c and P then
            if prefs.opacity~="current" then c.opacity=tonumber(prefs.opacity)/100 end
            if prefs.widgets~="current" then c.widgets=tonumber(prefs.widgets)/100 end
        end
        if c and enabled("astronomy") and (prefs.sky~="stock" or S and S.custom()) and (c.file==original_home or
            (P and (c.file==P.root.."/settings/aleph_wallpaper.png" or
                (S and S.custom() and c.file:match("/settings/aleph_wallpaper%.jpe?g$")))) or
            c.file:sub(1,#directory)==directory) then
            c.roman_day = day()
            local path=photo(c.roman_day)
            if lfs.attributes(path,"mode")=="file" then c.file=path end
        end
        return c
    end
    -- Aleph refreshes on the hour. A covered Home may be painted again before
    -- its next clock tick, e.g. on resume, or after closing an overnight book.
    wp.Wall.paintTo = function(self,bb,x,y)
        local c = self.conf
        if c and c.roman_day ~= nil then
            local n = day()
            if n ~= c.roman_day then
                local path=photo(n)
                if lfs.attributes(path,"mode")=="file" then c.file=path end
                c.roman_day = n
            end
        end
        return paint(self,bb,x,y)
    end
    wp.roman_daily_v1 = true
end
patch.registerPatchPluginFunc("aleph",function()
    local ok,err = pcall(bindHome)
    if not ok then log.warn("Roman Home rotation skipped",err) end
end)

local setup = saver.setup
local init = sleepWidget.init
local pending
saver.setup = function(self,event,...)
    pending = nil
    if not enabled("sleep") then return setup(self,event,...) end
    -- Delegate cover exclusions and cover decoding to KOReader. Restore the
    -- settings method before returning, including on a native setup error.
    local result
    local useCover=not event and prefs.sleep=="cover" and self.ui and self.ui.document
        and managedSleep()
        and G_reader_settings:readSetting("screensaver_type")=="random_image"
    if useCover then
        local old=G_reader_settings.readSetting
        local own=rawget(G_reader_settings,"readSetting")
        G_reader_settings.readSetting=function(s,k,...)
            if k=="screensaver_type" then return "cover" end
            return old(s,k,...)
        end
        local ok,r=pcall(setup,self,event,...)
        G_reader_settings.readSetting=own
        if ok then result=r else result=setup(self,event,...) end
    else result=setup(self,event,...) end
    if event or prefs.sleep=="stock" then return result end
    if S and enabled("astronomy") then S.advance() end
    if prefs.clock=="off" and prefs.battery=="off" then
        local ok,extra=pcall(function()return S and S.extra(self.ui)end)
        self.show_message=ok and extra and extra~="" or false
    end
    if prefs.sleep=="custom" and self.screensaver_type=="random_image" then
        for _,ext in ipairs({"png","jpg","jpeg"}) do
            local path=P.home.."/Images/Asterism."..ext
            if lfs.attributes(path,"mode")=="file" and (lfs.attributes(path,"size") or 0)<=12*1048576 then
                local ok,img=pcall(function()return require("ui/renderimage"):renderImageFile(path,false)end)
                if ok and img then self.image=img;self.image_file=nil;return result end
            end
        end
    end
    if not event and self.ui and self.screensaver_type == "random_image"
       and managedSleep() then
        if not enabled("astronomy") or (prefs.sleep=="match" and prefs.sky=="stock" and not (S and S.custom())) then return result end
        local path,title,roman = photo(day())
        if lfs.attributes(path,"mode") == "file" then
            self.image_file = path
            if prefs.caption=="on" then pending = {file=path,title=title,custom=roman==false,alone=not self.show_message} end
        end
    end
    return result
end

-- Add a single, fitted label above the existing message. Leave KOReader's
-- time, sleep widget, close path, reboot and power-off messages in charge.
local function addLabel(group, entry)
    local screen=require("device").screen
    local w,h=screen:getWidth(),screen:getHeight()
    local top=floor(h*0.94)
    if not entry.alone then
        if not (group and group[1] and group[1].file == entry.file and group[2]) then return end
        local msg=group[2]
        if not msg.widget or not msg.vertical_position then return end
        w,h=group.dimen.w,group.dimen.h
        top=floor((h-msg.widget:getSize().h)*msg.vertical_position)
    end
    local Frame = require("ui/widget/container/framecontainer")
    local Text = require("ui/widget/textwidget")
    local Font = require("ui/font")
    local BB = require("ffi/blitbuffer")
    local gap = math.max(3,floor(w/100))
    local name = entry.custom and entry.title or entry.title .. "  ·  Nancy Grace Roman Space Telescope"
    local sizept=S and ({small=12,large=19})[S.v.size] or 15
    local text = Text:new{ text=name, face=Font:getFace("smallinfofont",sizept),
        fgcolor=BB.COLOR_WHITE, padding=0, max_width=floor(w*0.91) }
    local tag = Frame:new{ text, padding=floor(gap/2), padding_left=gap, padding_right=gap,
        radius=gap, background=BB.COLOR_BLACK, bordersize=0, margin=0 }
    local size = tag:getSize()
    local y = top-gap-size.h
    if S and S.v.position~="auto"then
        local pos=S.v.position=="top" and gap*2 or h-size.h-gap*2
        if entry.alone or pos+size.h+gap<=top or pos>=top+group[2].widget:getSize().h+gap then y=pos end
    end
    if y < 0 or size.w > w then tag:free(); return end
    if S and S.v.alpha~="100"then
        tag=require("ui/widget/container/alphacontainer"):new{alpha=tonumber(S.v.alpha)/100,tag}
    end
    tag.overlap_offset = {floor((w-size.w)/2),y}
    if entry.alone then return require("ui/widget/overlapgroup"):new{dimen={w=w,h=h},group,tag} end
    group[#group+1]=tag
end
if S then S.label=addLabel end
sleepWidget.init = function(self,...)
    local entry = pending
    pending = nil
    if entry then
        local ok,err = pcall(addLabel,self.widget,entry)
        if ok and err then self.widget=err
        elseif not ok then log.warn("Roman sleep caption skipped",err) end
    end
    return init(self,...)
end
