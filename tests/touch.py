from pathlib import Path
from lupa.luajit21 import LuaRuntime
import re
base=Path(__file__).resolve().parent
import os
ko=Path(os.environ["KOREADER_TEST_ROOT"]).resolve()
patches=base.parent/'reader/patches'
lua=LuaRuntime()
def fn(file,method):
 return re.search('^function '+re.escape(method)+r'\(.*?^end$',(ko/('plugins/aleph.koplugin' if file.startswith('aleph/') else 'frontend/apps/reader/modules')/Path(file).name).read_text(encoding='utf8'),re.S|re.M)[0]+'\n'
for path in (patches).glob('*.lua'):
 lua.execute('assert(loadstring(...))',path.read_text(encoding='utf8'))
lib=(patches/'2-zzzz-asterism-library.lua').read_text(encoding='utf8')
wrapper=lib[lib.index('    if P and P.hitSwipe'):lib.index('    UI:show(page,"ui")')]
lua.globals().tools=(patches/'asterism-tools.lua').as_posix()
s=r'''
local w,h,top,action,doc,coarse=1072,1448,nil,"none",true,false
local function act(name) assert(action=="none","double dispatch "..action.."/"..name);action=name;return true end
local UI={getTopmostVisibleWidget=function() return top end,setDirty=function() act('refresh') end}
local power={fl_min=0,fl_max=100,fl_warmth_min=0,fl_warmth_max=100,frontlightIntensity=function()return 50 end,
 frontlightWarmth=function()return 50 end,toNativeWarmth=function(_,x)return x end,fromNativeWarmth=function(_,x)return x end,
 setIntensity=function(_,x)act(x>50 and 'brighter' or 'dimmer')end,setWarmth=function(_,x)act(x>50 and 'warmer' or 'cooler')end}
local Device={screen={getWidth=function() return w end,getHeight=function() return h end},hasFrontlight=function()return true end,hasNaturalLight=function()return true end,getPowerDevice=function()return power end}
local P={active=true,v={reader='on',quick='center'},root='/fixture',on=function()return doc end}
local Event={new=function(_,x) return {handler=x} end}
local UIManager=UI
local Browser={dimen={w=w,h=h},onNext=function()return act('next')end,onPrev=function()return act('back')end,showKOReaderMenu=function()return act('menu')end}
local MenuPage={showKOReaderMenu=function() return act('menu')end}
local ReaderMenu={activation_menu='swipe_tap',onShowMenu=function()return act('menu')end,_getTabIndexFromLocation=function()end}
local G_reader_settings={nilOrTrue=function()return true end}
local function _(x) return x end
local function try(f)pcall(f)end
package.loaded.device=Device
package.loaded.asterism=P
package.loaded.aleph_browser=Browser
package.loaded["ui/uimanager"]=UI
package.loaded["ui/event"]=Event
package.loaded["libs/libkoreader-lfs"]={}
package.loaded.aleph_toast={show=function()end}
''' + fn('aleph/aleph_browser.lua','Browser:onSwipe')+fn('aleph/aleph_browser.lua','Browser:adjustLight')+fn('aleph/aleph_menu_page.lua','MenuPage:onSwipePage')+fn('reader/readermenu.lua','ReaderMenu:onSwipeShowMenu')+fn('reader/readermenu.lua','ReaderMenu:onTapShowMenu')+r'''
dofile(tools)
local reader={menu=ReaderMenu,document=true}
ReaderMenu.ui=reader
local browser=setmetatable({},{__index=Browser})
local page={dimen=Browser.dimen}
function Browser:handleEvent(e)
 local g=e.args[1]
 if g.ges=='swipe' then return self:onSwipe(nil,g) end
 return act('native')
end
function reader:handleEvent(e)
 if e.handler~='onGesture' then return true end
 local g=e.args[1]
 if g.ges=='tap' then return self.menu:onTapShowMenu(g) end
 if (g.ges=='swipe' or g.ges=='pan') and g.direction=='south' then
   local p=g.start_pos or g.pos
   if (p.y<h/8 or (p.y<h*.2 and p.x>=w/4 and p.x<.75*w)) and self.menu:onSwipeShowMenu(g) then return true end
 end
 return act('native')
end
function page:handleEvent(e)
 if e.args[1].ges=='swipe' then return MenuPage.onSwipePage(self,nil,e.args[1]) end
 return act('native')
end
function page:on_swipe(g)
 if g.direction=='west' then return act('next') elseif g.direction=='east' then return act('back')end
end
local plugin={ui=reader}
P.bindQuick(plugin);P.bindQuick(plugin)
function P.quick(b,plug,p)
 if top==reader then assert(not b and plug==plugin)
 elseif top==browser then assert(b==browser and not p)
 else assert(b==browser and p==page)end
 act('panel')
end
''' +wrapper+ r'''
local function test(t,x,y,dir,expect,kind,dist)
 action='none';top=t
 local g={pos={x=x,y=y},distance=dist or 98,direction=dir,ges=kind or 'swipe'}
 if g.ges=='pan' then g.start_pos=g.pos;g.pos={x=w/2,y=h/2}end
 t:handleEvent({handler='onGesture',args={g}})
 assert(action==expect,table.concat({w,h,x,y,dir or '',g.ges,t==reader and "book" or t==browser and "board" or "unified",expect,action},' '))
end
local count=0
for _,dims in ipairs({{1072,1448},{1448,1072}})do
 w,h=dims[1],dims[2];Browser.dimen.w=w;Browser.dimen.h=h
 for _,t in ipairs({reader,browser,page})do
  for x=0,w-1 do
   local left=x<w/5;local right=x>4*w/5
   for _,y in ipairs({0,1,math.floor(h*.06),h/8-1,h/8,math.floor(h*.19),h/2,h-1})do
    test(t,x,y,'south',left and 'dimmer' or right and 'cooler' or y<h/8 and 'panel' or t==reader and 'native' or 'none')
    test(t,x,y,'north',left and 'brighter' or right and 'warmer' or t==reader and 'native' or 'none')
    count=count+2
   end
  end
  test(t,w/2,1,'south','none','pan',.03*h)
  test(t,w/2,1,'south','panel','pan',.05*h)
  test(t,w/2,h/4,'south','native','pan')
  for _,kind in ipairs({'two_finger_swipe','two_finger_pan','inward_pan','outward_pan','pinch','spread','two_finger_tap','hold'})do
   test(t,2,1,'south','native',kind)
   test(t,w/2,1,'south','native',kind)
  end
  test(t,w/2,h/2,'west',t==reader and 'native' or 'next')
  test(t,w/2,h/2,'east',t==reader and 'native' or 'back')
  test(t,0,1,'southeast',t==browser and 'refresh' or t==reader and 'native' or 'none')
 end
 test(reader,w/2,1,'south','menu','tap')
 test(reader,w/2,h*.16,'south','menu','tap')
 for _,mode in ipairs({'off','right'})do
  P.v.quick=mode
  test(reader,w/2,1,'south','menu')
  test(reader,.85*w,1,'south',mode=='right' and 'panel' or 'menu')
  test(reader,w/2,h*.16,'south','menu')
 end
 P.v.quick='center'
 P.v.reader='off';test(reader,w/2,1,'south','menu');P.v.reader='on'
 doc=false;test(reader,w/2,1,'south','menu');doc=true
 for _,obj in ipairs({Device,UI})do
  local k=obj==Device and 'screen_saver_mode' or '_input_gestures_disabled'
  obj[k]=true;test(reader,w/2,1,'south','menu');test(reader,1,h/2,'north','native');obj[k]=false
 end
 P.panel={};test(reader,w/2,1,'south','menu');P.panel=nil
 browser.board_edit=true;test(browser,w/2,1,'south','none');browser.board_edit=nil
 top={};assert(not P.routeTouch(reader,{handler='onGesture',args={{ges='swipe',direction='south',pos={x=w/2,y=1}}}},nil,plugin,nil))
end
print('PASS '..count..' portrait and landscape swipe cases across Aleph, ReaderUI and Unified')
print('PASS tap vs swipe, pan start and threshold, edge light direction, other gestures passed through, option fallbacks, modal/lock/sleep guards')
'''
lua.execute(s)
