-- Optional shortcut for Asterism 2.0.0 Preview 5. Load after its CWA patch.
-- No changes to the managed files, underlying gestures or Bluetooth state.
local P = package.loaded.asterism
if not (P and P.active and P.quick) then return end
local UI = require("ui/uimanager")
local Device = require("device")
local wrapped

local function append(dialog, remote, origin)
    if not (dialog and dialog.buttons and dialog.reinit and dialog.movable) then return end
    for _, row in ipairs(dialog.buttons) do
        for _, button in ipairs(row) do
            if button.text == "Bluetooth & Spotlight" or button.text == "Page turner" then return end
        end
    end
    table.insert(dialog.buttons, {{text="Page turner", callback=function()
        if P.panel ~= dialog then return end
        UI:close(dialog)
        UI:tickAfterNext(function()
            if Device.screen_saver_mode or UI._input_gestures_disabled then return end
            if UI:getTopmostVisibleWidget() == origin then remote:quickAction("status") end
        end)
    end}})
    -- ButtonDialog:reinit keeps the reader strip but rebuilds the movable
    -- container. Restore Preview 5's top anchoring and opaque panel.
    dialog.layout = nil
    dialog:reinit()
    dialog[1].ignore = "height"
    dialog.movable.unmovable = true
    dialog.movable.alpha = nil
    dialog.movable.ges_events = {}
    UI:setDirty(dialog, "ui")
end

require("userpatch").registerPatchPluginFunc("aleph", function()
    if P.quick == wrapped then return end
    local original = P.quick
    wrapped = function(b, plugin, page, more)
        local source = plugin or (b and b.plugin)
        local remote = source and source.ui and source.ui.spotlight
        if more or P.panel or not (remote and remote.quickAction) then
            return original(b, plugin, page, more)
        end
        local origin = UI:getTopmostVisibleWidget()
        original(b, plugin, page, more)
        append(P.panel, remote, origin)
    end
    P.quick = wrapped
end)
