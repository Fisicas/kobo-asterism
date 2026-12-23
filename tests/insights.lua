-- Real Aleph layout, packing and page visibility with a synthetic Home.
package.path=koreaderRoot.."plugins/aleph.koplugin/?.lua"
local L=package.loaded
local screen={w=1448,h=1072}
function screen:getWidth() return self.w end
function screen:getHeight() return self.h end
function screen:getDPI() return 300 end
L.device={screen=screen}
L["ffi/blitbuffer"]={}
L["ui/font"]={}
L["ffi/util"]={template=function(s) return s end}
L.aleph_gettext=function(s) return s end
L["libs/libkoreader-lfs"]={attributes=function() end}
local metrics=require("aleph_board_metrics")
local layout=require("aleph_board_layout")
local store=require("aleph_board_store")
metrics.setUserScale(1)
local actions,writes,draws={},0,0
local P={root="/fixture",home="/fixture",errors={},note=function() end}
L.asterism=P
function P.menu(_,_,rows)
    actions={}
    for _,row in ipairs(rows) do actions[row[1]]=row[2] end
end
local module=dofile(testRoot.."/asterism-layouts.lua")
local function page(id,items) return {id=id,items=items or {}} end
local function tile(kind,w,h) return {type=kind,cw=w,rh=h,chrome="line"} end
local widgets={tile("light",2,1),tile("toggles",2,1),tile("shelf",4,2),
    tile("clock",1,1),tile("battery",1,1),tile("weather",1,1),tile("link",1,1)}
widgets[3].props={source="recently-added"}
widgets[7].props={link="library"}
local state={version=store.VERSION,custom={
    ["4"]={pages={page("home"),page("insights",widgets),page("library"),page("decor")}},
    ["4l"]={pages={page("home",{tile("hero",2,2)}),page("insights"),page("library"),page("decor")}}
}}
local b={mode="home",settings={board_layout=state}}
function b:boardLandscape() return screen.w>screen.h end
function b:boardHasLight() return true end
function b:boardGeometry()
    local m=metrics.get()
    return layout.geometry(metrics.px,m.w,m.h,m.LW)
end
function b:persistSetting(key,value)
    assert(key==store.SETTING_KEY)
    self.settings[key]=value
    writes=writes+1
end
function b:updateItems() draws=draws+1 end
local function offer()
    module.open(b)
    return actions["Copy portrait Insights"]
end
local function copy()
    offer()()
    actions["Copy once"]()
end
local function pages() return store.pages(b.settings,4,true,b:boardLandscape()) end
assert(#store.shownPages(pages(),1)==1)
offer()()
actions.Cancel()
offer()()
screen.w,screen.h=1072,1448
actions["Copy once"]()
assert(not offer())
screen.w,screen.h=1448,1072
b.board_edit={}
copy()
b.board_edit=nil
screen.w=2000 -- six columns in landscape, four in portrait
copy()
screen.w=1448
local portrait=state.custom["4"]
state.custom["4"]=nil
copy()
state.custom["4"]=portrait
widgets[8]=tile("shelf",4,2)
copy()
widgets[8]=nil
assert(writes==0 and draws==0)
copy()
assert(writes==1 and draws==1)
local updated=b.settings.board_layout
local items=updated.custom["4l"].pages[2].items
assert(#items==7 and #state.custom["4l"].pages[2].items==0)
assert(updated.custom["4l"].pages[1].items[1].type=="hero")
assert(items[3].props~=updated.custom["4"].pages[2].items[3].props)
items[3].props.source="in-progress"
assert(updated.custom["4"].pages[2].items[3].props.source=="recently-added")
copy()
assert(writes==1 and draws==1 and items[3].props.source=="in-progress")
for i=1,100 do
    screen.w,screen.h=screen.h,screen.w
    local p=pages()
    local shown=store.shownPages(p,1)
    assert(#shown==2 and shown[2]==2 and p[2].id=="insights")
    local fit=layout.fitPage(b:boardGeometry(),p[2].base,p[2].extras)
    assert(#fit.placed==7 and #fit.dropped==0)
end
print("PASS Insights copy, cancellation, orientation, fit, edit guards, independent pages and 100 rotations")
