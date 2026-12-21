-- Exercise the startup patch without loading any device modules or preferences.
local L=package.loaded
local defaults={lock_tap=false,disable_progress_bar=false,container_height=12}
L["apps/reader/modules/readerfooter"]={default_settings=defaults}
L.util={tableDeepCopy=function(t)local copy={};for k,v in pairs(t)do copy[k]=v end;return copy end}
L["ui/uimanager"]={}
L["libs/libkoreader-lfs"]={attributes=function()end}
L.datastorage={getDataDir=function()return "missing-test-root"end}
L.userpatch={registerPatchPluginFunc=function()end}
local settings
local writes=0
G_reader_settings={
    readSetting=function(_,key)return settings[key] end,
    saveSetting=function(_,key,value)settings[key]=value;writes=writes+1 end,
}
local function boot()
    dofile(testRoot.."/2-asterism.lua")
end
for _,initial in ipairs{{},{aleph={unrelated=17},footer={container_height=31},reader_footer_mode=4,copt_status_line=0}}do
    settings=initial
    boot()
    assert(settings.aleph.bookends_enabled==false and settings.reader_footer_mode==0)
    assert(settings.footer.lock_tap and settings.footer.disable_progress_bar and settings.copt_status_line==1)
    assert(not defaults.lock_tap and not defaults.disable_progress_bar)
    assert(settings.footer.container_height==(settings.aleph.unrelated==17 and 31 or 12))
    settings.aleph.bookends_enabled=nil
    settings.reader_footer_mode=3
    settings.footer.lock_tap=false
    settings.copt_status_line=0
    writes=0
    boot()
    assert(writes==0 and settings.aleph.bookends_enabled==nil and settings.reader_footer_mode==3)
    assert(not settings.footer.lock_tap and settings.copt_status_line==0)
end
print("PASS clean page on fresh start and upgrade, unrelated settings preserved, subsequent preferences respected")
