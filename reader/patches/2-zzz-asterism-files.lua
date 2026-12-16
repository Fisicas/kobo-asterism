local P=package.loaded.asterism
if P and not P.active then return end
-- Asterism | Aleph 1.5.0, KOReader 2026.07.1, Kobo Clara Colour
-- Optional add-on loaded after 2-zz-clara-options.lua. No device settings written.
local Device = require("device")
local Screen = Device.screen
local UI = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local log = require("logger")
local root = "/mnt/onboard"
local shots = root .. "/Screenshots"

local function message(text, timeout)
    UI:show(require("ui/widget/infomessage"):new{
        text = text, timeout = timeout, show_icon = false, modal = true,
    })
end

local function ensureFolder()
    if not lfs.attributes(shots, "mode") then lfs.mkdir(shots) end
    return lfs.attributes(shots, "mode") == "directory"
end

local function completePNG(path)
    local f = io.open(path, "rb")
    if not f then return false end
    local ok = f:read(8) == "\137PNG\r\n\26\n" and f:seek("end", -12)
        and f:read(12) == "\0\0\0\0IEND\174\66\96\130"
    f:close()
    return ok
end

local function save(ui)
    if not ensureFolder() then return nil, "Cannot access the Screenshots folder." end
    local prefix = "Screenshot"
    local file = ui and ui.document and ui.document.file
    if file then
        local name = (file:match("[^/]+$") or "Book"):gsub('[%c<>:"/\\|%?%*]', "_")
        if #name > 110 then name = name:sub(1,110):gsub("[\128-\191]+$",""):gsub("[\192-\255]$","") end
        local ok, page = pcall(ui.getCurrentPage, ui)
        prefix = prefix .. "_" .. name .. (ok and tonumber(page) and "_p" .. page or "")
    end
    local stem = shots .. "/" .. prefix .. os.date("_%Y-%m-%d_%H%M%S")
    for i = 1, 100 do
        local path = stem .. (i == 1 and "" or "_" .. i) .. ".png"
        local tmp = path .. ".part"
        if not lfs.attributes(path) and not lfs.attributes(tmp) then
            local ok = pcall(Screen.shot, Screen, tmp)
            if not ok or not completePNG(tmp) then
                os.remove(tmp)
                return nil, "No complete PNG was written. Check free space and try again."
            end
            if lfs.attributes(path) or not os.rename(tmp, path) then
                os.remove(tmp)
                return nil, "Could not finalize the PNG in Screenshots."
            end
            return path
        end
    end
    return nil, "Wait a second and try again."
end

local function capture(ui, source)
    if Device.screen_saver_mode or UI._input_gestures_disabled then return true end
    local ok, path, why = pcall(save, ui)
    if ok and path then
        log.info("Asterism capture", source, "saved")
        local seconds=P and P.sky and tonumber(P.sky.v.notice) or 4
        if seconds>0 then message("Screenshot saved\n" .. path:sub(#root+2), seconds)end
    else
        log.warn("Asterism capture", source, "failed", why or "internal error")
        message("Screenshot failed\n" .. (why or "Unable to save to Screenshots.") .. "\n\nTap to dismiss.")
    end
    return true
end

-- Leave explicit filenames, plugin callbacks and stock diagonal gestures alone.
local Shot = require("ui/widget/screenshoter")
local original = Shot.onScreenshot
function Shot:onScreenshot(name, callback)
    if name or callback or G_reader_settings:readSetting("screenshot_dir") ~= shots then
        return original(self, name, callback)
    end
    return capture(self.ui, "reader")
end

-- Enumerate a single directory. No changes to KOReader's working folder or history.
local function list(dir)
    local rows, entries = {}, {}
    if dir ~= root then
        local parent = dir:match("^(.+)/[^/]+$")
        rows[1] = { text = parent == root and "Up to device storage" or "Up one folder",
                    folder = parent, bold = true }
    end
    for name in lfs.dir(dir) do
        if name:sub(1,1) ~= "." and name ~= "System Volume Information"
            and name ~= "$RECYCLE.BIN" and not name:lower():match("%.part$") then
            local path = dir .. "/" .. name
            local attr = lfs.attributes(path)
            if attr and (attr.mode == "directory" or attr.mode == "file") then
                local folder = attr.mode == "directory"
                local changed = attr.modification or 0
                local recent = dir == shots and not folder
                entries[#entries+1] = {
                    text = folder and name .. "/" or name, folder = folder and path or nil,
                    file = not folder and path or nil, bold = folder, changed = changed, bytes=attr.size or 0,
                    mandatory = recent and os.date("%b %d  %H:%M", changed) or nil,
                }
            end
        end
    end
    table.sort(entries, function(a, b)
        if (a.folder ~= nil) ~= (b.folder ~= nil) then return a.folder ~= nil end
        if dir == shots and not a.folder then
            if a.changed ~= b.changed then return a.changed > b.changed end
            return a.text > b.text
        end
        return a.text:lower() < b.text:lower()
    end)
    if P and P.sky and P.sky.v.sort~="default" then P.sky.sort(entries,P.sky.v.sort)end
    for _, row in ipairs(entries) do rows[#rows+1] = row end
    if #entries == 0 then
        rows[#rows+1] = { text = dir == shots and "No screenshots yet. Choose Take screenshot in Aleph." or "Empty folder",
                          dim = true, select_enabled = false }
    end
    return rows
end

local function browse(browser,start)
    local menu
    local function showFolder(dir)
        local title = dir == root and "Device storage" or dir:match("([^/]+)$")
        local subtitle = dir == root and "/" or dir:sub(#root+1)
        local rows = list(dir)
        if menu then
            menu:switchItemTable(title, rows, nil, nil, subtitle)
        else
            menu = require("ui/widget/menu"):new{
                title = title, subtitle = subtitle, item_table = rows, is_popout = false,
                modal = true, is_borderless = true, covers_fullscreen = true,
            }
        end
    end
    local function open(row)
        if row.folder then return showFolder(row.folder) end
        if not row.file then return end
        local ext = (row.file:match("%.([^.]+)$") or ""):lower()
        if ext == "png" or ext == "jpg" or ext == "jpeg" then
            UI:show(require("ui/widget/imageviewer"):new{
                file = row.file, modal = true, fullscreen = true, with_title_bar = true,
                title_text = row.text, buttons_visible = false,
            })
            return
        end
        local lib = browser and browser.local_library
        if lib and not browser.closed then
            for _, book in ipairs(lib:visible(lib.books)) do
                if book.path == row.file and not book.webdav and not book.kindle then
                    menu:onCloseAllMenus()
                    browser:loadBookDetail(book.id)
                    return
                end
            end
        end
        message(row.text .. "\n\nThis browser opens PNG and JPEG images and books in Aleph.")
    end
    showFolder(start or (ensureFolder() and shots or root))
    function menu:onMenuSelect(row)
        if not pcall(open, row) then message("Unable to open this item.") end
        return true
    end
    UI:show(menu, "ui")
end

if P then P.capture,P.browse=capture,browse end
-- Claim two live contacts before KOReader reduces them to midpoint/span or
-- downgrades a slow release to a page tap. No change to global tap timings.
local detector=Device.input and Device.input.gesture_detector
local function side(d,c)
    local t=c.current_tev
    if not c.down or not c.tapState or c.state~=c.tapState or c.mt_gesture
      or not c.voidState or not t or not t.id or t.id<0 or (t.tool and t.tool~=0)
      or not t.x or not t.y then return end
    -- Never transform the device's persistent slot data in place.
    local point={x=t.x,y=t.y}
    d:translateCoordinates({pos=point},Screen:getTouchRotation())
    local w,h=Screen:getWidth(),Screen:getHeight()
    if point.x>=0 and point.x<=w and point.y*3>=h*2 and point.y<=h then
        return point.x*2<w and "left" or "right"
    end
end
local function match(d,events)
    -- Only a fresh finger-down can complete the pair. Sliding or holding
    -- two existing touches into the zones cannot start a screenshot.
    for _,g in ipairs(events) do if g.ges~="touch" then return end end
    local top=UI:getTopmostVisibleWidget()
    if not top or top.name=="ScreenSaver" then return end
    local left,right
    for _,c in pairs(d.active_contacts) do
        local half=side(d,c)
        if half=="left" then left=c elseif half=="right" then right=c end
    end
    return left,right
end

if P and not UI.asterism_thumbs and detector and type(detector.feedEvent)=="function"
  and type(detector.translateCoordinates)=="function" and type(Screen.getTouchRotation)=="function"
  and type(UI.sendEvent)=="function" then
    local feed,send=detector.feedEvent,UI.sendEvent
    function detector:feedEvent(slots)
        local events=feed(self,slots)
        if self.contact_count==2 and events[1] and P.v.corner=="wide"
          and not UI._input_gestures_disabled and not Device.screen_saver_mode then
            local ok,left,right=pcall(match,self,events)
            if ok and left and right then
                -- KOReader's own voidState ignores motion and drops each slot
                -- on lift. Its hold and double-tap callbacks test tapState.
                left.state,right.state=left.voidState,right.voidState
                -- Use the normal input loop, never draw inside feedEvent.
                local g=events[1]
                g.ges="asterism_screenshot"
                return {g}
            end
        end
        return events
    end
    function UI:sendEvent(event,...)
        local g=event and event.handler=="onGesture" and event.args and event.args[1]
        if g and g.ges=="asterism_screenshot" then
            local top=self:getTopmostVisibleWidget()
            if P.v.corner=="wide" and top and top.name~="ScreenSaver" then
                return capture(nil,top.document and "thumbs-reader" or "thumbs")
            end
            return true
        end
        return send(self,event,...)
    end
    UI.asterism_thumbs=true
elseif P and not UI.asterism_thumbs then
    log.warn("Asterism touch detector unavailable")
    P.errors[#P.errors+1]="Use Screenshot in Quick settings"
end

local function corner(event)
    if P and P.v.corner~="narrow" then return end
    local g = event.handler == "onGesture" and event.args and event.args[1]
    if g and g.ges == "two_finger_tap" and g.pos and g.pos.x >= Screen:getWidth() * 0.70
        and g.pos.y >= Screen:getHeight() * 0.70 then return g end
end

-- When a book or the native file manager is in front, honor the user's binding.
-- Defer to the stock dispatcher, including any named actions in a multi-action binding.
local shotEvent = Shot.handleEvent
function Shot:handleEvent(event)
    local g = corner(event)
    if g and self.ui and UI:getTopmostVisibleWidget() == self.ui
        and not Device.screen_saver_mode and not UI._input_gestures_disabled then
        local plugin = self.ui.gestures
        local key = "two_finger_tap_bottom_right_corner"
        local action = plugin and plugin.gestures and plugin.gestures[key]
        if type(action) == "table" and action.screenshot and plugin.gestureAction then
            return plugin:gestureAction(key, g)
        end
    end
    return shotEvent(self, event)
end

local function install()
    local Browser = require("aleph_browser")
    if not Browser.asterism_input then
        local inherited = assert(Browser.handleEvent)
        function Browser:handleEvent(event)
            local g=corner(event)
            if g and P and (g.pos.x<Screen:getWidth()*7/8 or g.pos.y<Screen:getHeight()*7/8) then g=nil end
            if g and not self.closed and not self.board_edit then
                -- Before child widgets, but never through a modal or while touch is locked.
                if UI:getTopmostVisibleWidget() == self then return capture(nil, "corner") end
                return true
            end
            return inherited(self, event)
        end
        Browser.asterism_input = true
    end
    local sheet = require("aleph_menu_sheet")
    if sheet.asterism_files then return end
    local board = require("aleph_board_ui")
    local menu = require("aleph_menu_ui")
    local px = require("aleph_board_metrics").px
    local body, open = assert(sheet.body), assert(sheet.open)
    function sheet.body(data, w, opts)
        local parts = body(data, w, opts)
        local gap = px(10)
        local left = math.floor((w - gap) / 2)
        local mark = board.hitMark()
        local ok, row = pcall(function()
            if P and P.on and not P.on("files") then
                return menu.pill("Take screenshot",{w=w,h=44,pad_x=6,action={kind="asterism_capture"}})
            end
            return board.hstack({w = w, gap = gap}, {
                menu.pill("Take screenshot", {w = left, h = 44, pad_x = 6,
                    action = {kind = "asterism_capture"}}),
                menu.pill("Screenshots", {w = w - gap - left, h = 44, pad_x = 6,
                    kind = "outline", action = {kind = "asterism_files"}}),
            })
        end)
        if ok and #parts >= 4 then
            -- Below Customize / History / Files. Preserve all existing menu actions.
            table.insert(parts, 4, board.space(nil, gap))
            table.insert(parts, 5, row)
        else
            board.hitTrim(mark)
            log.warn("Asterism menu layout unavailable")
        end
        return parts
    end
    function sheet.open(browser, on_action)
        return open(browser, function(page, action)
            if action.kind == "asterism_capture" then
                page:close()
                UI:tickAfterNext(function()
                    if Device.screen_saver_mode or browser.closed then return end
                    if UI:getTopmostVisibleWidget() ~= browser then
                        message("Screenshot canceled. Return to Aleph and try again.")
                        return
                    end
                    capture(nil, "menu")
                end)
            elseif action.kind == "asterism_files" then
                page:close()
                if P and P.on and not P.on("files") then return end
                if not pcall(P and P.sky and P.sky.shots or browse, browser) then message("Unable to open device storage.") end
            else
                return on_action(page, action)
            end
        end)
    end
    sheet.asterism_files = true
    log.info("Asterism screenshot controls ready")
end

require("userpatch").registerPatchPluginFunc("aleph", function()
    if not pcall(install) then log.warn("Asterism screenshot controls unavailable") end
end)
