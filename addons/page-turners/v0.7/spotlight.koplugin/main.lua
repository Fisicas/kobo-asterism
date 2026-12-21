local Widget = require("ui/widget/container/widgetcontainer")
local UI = require("ui/uimanager")
local Event = require("ui/event")
local Dialog = require("ui/widget/buttondialog")
local Info = require("ui/widget/infomessage")
local Input = require("turner_input")
local Remote = Widget:extend{ name="spotlight", is_doc_only=false }
local setting = "spotlight_verified_remote_v07"
local retry = {1, 2, 4, 8, 15, 30}
local labels = {"Back", "Forward", "Frontlight"}

local function valid(p)
    return type(p) == "table" and p.verified == true and type(p.device) == "table"
        and type(p.device.uniq) == "string" and #p.device.uniq > 0
        and type(p.device.name) == "string" and type(p.codes) == "table"
        and Input.allowed(p.codes[1]) and Input.allowed(p.codes[2]) and p.codes[1] ~= p.codes[2]
        and (not p.codes[3] or (Input.allowed(p.codes[3])
            and p.codes[3] ~= p.codes[1] and p.codes[3] ~= p.codes[2]))
end

local function describe(codes)
    local lines = {}
    for i=1,3 do
        if codes[i] then lines[#lines+1] = labels[i] .. " (" .. codes[i] .. ")" end
    end
    return table.concat(lines, "  ·  ")
end

local function notice(text)
    UI:show(Info:new{text=text, timeout=5})
end

function Remote:init()
    self.ui.menu:registerToMainMenu(self)
    self.tick = function()
        self.scheduled = false
        local ok = pcall(self.poll, self)
        if not ok then
            self:stop()
            notice("Page turner stopped. Reopen Bluetooth page turners to test again.")
        end
    end
    self.expire = function()
        if self.testing then self:finish("Test timed out. No changes saved.") end
    end
end

function Remote:hide()
    if self.dialog then
        local d = self.dialog
        self.dialog = nil
        UI:close(d)
    end
end

function Remote:show(title, buttons)
    self:hide()
    local d = Dialog:new{title=title, buttons=buttons, dismissable=false, width_factor=0.93}
    self.dialog = d
    UI:show(d)
end

function Remote:stop()
    self.active, self.scheduled, self.testing, self.profile = false, false, nil, nil
    UI:unschedule(self.tick)
    UI:unschedule(self.expire)
    Input.close(self.stream)
    self.stream = nil
    self:hide()
end

function Remote:schedule(delay)
    UI:unschedule(self.tick)
    self.scheduled = delay ~= nil
    if delay then UI:scheduleIn(delay, self.tick) end
end

function Remote:onReaderReady()
    if self.active or self.dialog or not self.ui.document then return end
    local p = G_reader_settings:readSetting(setting)
    if not valid(p) then return end
    self.profile, self.active, self.misses = p, true, 0
    self:schedule(0.2)
end

function Remote:finish(text)
    self:stop()
    self:onReaderReady()
    if text then notice(text) end
end

function Remote:enable()
    local t = self.testing
    if not t or not t.done or not self.stream then return end
    local p = {device=Input.identity(t.device), codes=t.codes, verified=true}
    if t.persistent then
        if not valid(p) or not Input.find(p.device) then
            return self:finish("Device changed. Test again before enabling.")
        end
        G_reader_settings:saveSetting(setting, p)
        return self:finish("Page turner enabled. Try it in a book.")
    end
    -- Keep this exact verified descriptor only. No fallback by name, no
    -- reacquisition on hotplug and no persisted anonymous profile.
    if not self.ui.document then return self:finish("Run the test in a book.") end
    p.device.uniq = nil -- also for two indistinguishable interfaces with the same ID
    G_reader_settings:delSetting(setting)
    UI:unschedule(self.expire)
    self:hide()
    self.testing, self.profile = nil, p
    notice("Enabled for this book until sleep or disconnect.")
end

function Remote:prompt(warning)
    local t = self.testing
    UI:unschedule(self.expire)
    UI:scheduleIn(30, self.expire)
    local title, rows = t.device.name, {}
    if #t.codes > 0 then title = title .. "\n" .. describe(t.codes) end
    if t.done then
        local scope = t.persistent and "Save this remote on the Kobo?" or "Use for this book only?"
        title = title .. "\n" .. scope .. " This replaces any previous mapping."
        rows[1] = {{text="Enable", callback=function() self:enable() end}}
    else
        local label = labels[t.step]
        if t.first then
            title = title .. "\n" .. label .. " (" .. t.first .. ") — press again to confirm."
        else
            title = title .. "\nPress the button for " .. label .. "."
        end
        if t.step == 3 then
            rows[1] = {{text="Skip frontlight", callback=function()
                t.done = true
                self:prompt()
            end}}
        end
    end
    if warning then title = title .. "\n" .. warning end
    rows[#rows+1] = {{text="Cancel", callback=function() self:finish() end}}
    self:show(title, rows)
end

function Remote:learn(code)
    local t = self.testing
    if t.done then return end
    if not Input.allowed(code) then
        t.first = nil
        return self:prompt("Unsupported button (" .. code .. "). Try another.")
    end
    for _, used in ipairs(t.codes) do
        if code == used then
            t.first = nil
            return self:prompt("Already assigned (" .. code .. "). Use a different button.")
        end
    end
    if not t.first then
        t.first = code
    elseif t.first ~= code then
        t.first = nil
        return self:prompt("Different code (" .. code .. "). Try this step again.")
    else
        t.codes[t.step] = code
        t.first = nil
        t.step = t.step + 1
        t.done = t.step > 3
    end
    self:prompt()
end

function Remote:begin(d)
    local persistent = d.uniq and Input.find(d) ~= nil
    if not persistent and not self.ui.document then
        return self:finish("No unique interface. Open a book and test there for temporary use.")
    end
    self.stream = Input.open(d)
    if not self.stream then return self:finish("Cannot verify input. Wake the remote and test again.") end
    self.active = true
    self.testing = {device=d, codes={}, step=1, persistent=persistent}
    self:prompt()
    self:schedule(0.2)
end

function Remote:press(code)
    local p = self.profile
    if not p or not self.ui.document or UI:getTopmostVisibleWidget() ~= self.ui then return end
    local event
    if code == p.codes[1] then event = Event:new("GotoViewRel", -1)
    elseif code == p.codes[2] then event = Event:new("GotoViewRel", 1)
    elseif code == p.codes[3] then event = Event:new("ToggleFrontlight") end
    if event then
        UI.event_hook:execute("InputEvent")
        self.ui:handleEvent(event)
    end
end

function Remote:poll()
    if not self.active then return end
    if not self.stream then
        local d = Input.find(self.profile.device)
        if d then self.stream = Input.open(d) end
    end
    if self.stream then
        self.misses = 0
        local presses = Input.read(self.stream)
        if not presses then
            Input.close(self.stream)
            self.stream = nil
            if self.testing then return self:finish("Input lost. Test again.") end
            if not self.profile.device.uniq then return self:stop() end
        elseif self.testing then
            if UI:getTopmostVisibleWidget() == self.dialog then
                if #presses == 1 then self:learn(presses[1])
                elseif #presses > 1 and not self.testing.done then
                    self.testing.first = nil
                    self:prompt("Press just one button at a time.")
                end
            end
        else
            for _, code in ipairs(presses) do
                self:press(code)
                if not self.active then return end
            end
        end
    end
    if self.stream then return self:schedule(0.2) end
    self.misses = self.misses + 1
    self:schedule(retry[self.misses])
end

function Remote:onPageUpdate()
    if self.active and not self.scheduled and not self.stream then self:schedule(0.2) end
end

function Remote:onEvdevInputInsert()
    if self.active and not self.stream then
        self.misses = 0
        self:schedule(0.35)
    end
end

function Remote:choose(start)
    local list, rows = Input.list(), {}
    if start > #list then start = 1 end
    local title = "Select only your Bluetooth remote. Do not type during setup."
    if #list == 0 then title = "No Bluetooth input found. Connect in stock Kobo and wake the remote." end
    for i=start,math.min(#list, start+4) do
        local d = list[i]
        rows[#rows+1] = {{text=d.name .. " · event" .. d.index, callback=function() self:begin(d) end}}
    end
    if #list > 5 then
        rows[#rows+1] = {{text="More devices", callback=function() self:choose(start+5) end}}
    end
    rows[#rows+1] = {{text="Refresh", callback=function() self:choose(1) end},
        {text="Cancel", callback=function() self:finish() end}}
    self:show(title, rows)
end

function Remote:quickAction(op)
    if self.dialog then return end
    if op ~= "status" then return notice("Use stock Kobo to connect. Choose Status to test buttons.") end
    -- Leave a temporary profile active until a new test starts or Disable is chosen.
    local p = self.profile or G_reader_settings:readSetting(setting)
    local title = "Bluetooth page turners · v0.7\n"
    local rows = {{{text="Test buttons", callback=function()
        self:stop()
        self:choose(1)
    end}}}
    if p and (p == self.profile or valid(p)) then
        title = title .. p.device.name .. "\n" .. describe(p.codes)
        if not p.device.uniq then title = title .. "\nTesting again ends this temporary mapping." end
        rows[#rows+1] = {{text="Disable and clear mapping", callback=function()
            G_reader_settings:delSetting(setting)
            self:stop()
            notice("Mapping cleared. Bluetooth pairing unchanged.")
        end}}
    else
        title = title .. "Connect in stock Kobo, then test each button twice."
    end
    rows[#rows+1] = {{text="Close", callback=function() self:hide() end}}
    self:show(title, rows)
end

function Remote:addToMainMenu(items)
    items.spotlight = {text="Bluetooth page turners", sorting_hint="more_tools",
        callback=function() self:quickAction("status") end}
end

Remote.onSuspend = Remote.stop
Remote.onCloseDocument = Remote.stop
Remote.onCloseWidget = Remote.stop
Remote.onResume = Remote.onReaderReady
return Remote
