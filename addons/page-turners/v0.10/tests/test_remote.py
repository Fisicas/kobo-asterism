from pathlib import Path
import os
kr = Path(os.environ['KOREADER_TEST_ROOT']).resolve()
import re
from lupa.luajit21 import LuaRuntime
lua=LuaRuntime()
root=Path(__file__).resolve().parents[1]
lua.globals().folder=(root/'spotlight.koplugin').as_posix()
lua.globals().ko=kr.as_posix()
# Reuse the mock evdev input & the real Kobo and generic power methods.
base=(root/'tests/test_light.py').read_text('utf8').split('lua.execute(r"""')[1].split('local remote=dofile')[0]
base=base.replace('assert(e[1]==\'GotoViewRel\');','').replace('if top then return reader end','return top')
base=base.replace('local us,queue','local other={}\nlocal us,queue').replace('C.open() return 5','C.open(path) return path:match("event4$") and 6 or 5').replace('assert(fd==5)','assert(fd==5 or fd==6)').replace("path:match('event3/')","path:match('event[34]/')").replace('if #queue==0','local queue=fd==6 and other or queue\n    if #queue==0').replace(';queue={};return total',';for i=#queue,1,-1 do queue[i]=nil end;return total')
def get(file,method):
 base=kr/('plugins/aleph.koplugin' if file.startswith('aleph/') else 'frontend/apps/reader/modules')
 text=(base/(Path(file).name+'.lua')).read_text('utf8')
 return re.search('^function '+method+r'\(.*?^end$',text,re.M|re.S)[0]+'\n'
s=base+'''
local Board,Menu,ReaderToc,ReaderPaging,ReaderRolling,Opening={},{},{},{},{},{}
local Browser=Board
local function isScoped(p) return p.search or p.series end
local function _(s) return s end
'''
for cls,file,methods in [('Browser','aleph/aleph_browser',['boardFlip','loadBooks']),('ReaderToc','reader/readertoc',['getNextChapter','getPreviousChapter']),('ReaderPaging','reader/readerpaging',['onGotoNextChapter','onGotoPrevChapter']),('ReaderRolling','reader/readerrolling',['onGotoNextChapter','onGotoPrevChapter']),('Opening','aleph/aleph_opening',['goHome'])]:
 for method in methods:s+=get(file,cls+('.' if cls=='Opening' else ':')+method)
s+=r'''
local old=UI.scheduleIn
function UI:scheduleIn(d,fn) if d==.6 then return end;old(self,d,fn) end
package.loaded.aleph_browser=Board
package.loaded.aleph_menu_page=Menu
package.loaded.aleph_opening=Opening
function Board:updateItems() self.redraw=(self.redraw or 0)+1 end
function Board:savedLibraryParams() return {sort="title"} end
local board=setmetatable({mode='home',page=1,page_count=3,settings={library_source='cweb'}},{__index=Board})
local unified=setmetatable({name='asterism_unified',n=1,on_page_key=function(self,d) self.n=self.n+d end},{__index=Menu})
local fm={menu={registerToMainMenu=function() end}}
package.loaded['libs/libkoreader-lfs']={dir=function() return function() end end,attributes=function() end}
local plugin=dofile(folder..'/main.lua')
local file=setmetatable({ui=fm},{__index=plugin})
local remote=setmetatable({ui=reader},{__index=plugin})
top=board;file:init();board:onShow();assert(file.active and tick)
local function send(edges,t,mouse)
 for _,v in ipairs(edges) do table.insert(queue,{us+v[1],1,v[2],v[3]}) end
 for _,v in ipairs(mouse or {}) do table.insert(other,{us+v[1],1,v[2],v[3]}) end
 us=us+t
 local f=assert(tick);tick=nil;f()
end
local function click(k,t)
 t=t or 60000
 send({{0,k,1},{t,k,0}},t+50000)
end
board:loadBooks({},nil,nil,'local')
assert(file.active);click(106);assert(board.page==2);click(105);click(105);assert(board.page==1)
board.library_source='cweb';click(106,1100000);assert(board.page==3)
board.index_kind='series';click(106);click(106);assert(board.page==3)
top={};click(105);assert(board.page==3)
top=board;board.library_sheet={};board:updateItems();assert(not tick)
board.library_sheet=nil;board:updateItems();assert(tick)
top=unified;unified:onShow();click(106);assert(unified.n==2 and board.page==3)
click(105);assert(unified.n==1)
unified:onCloseWidget();top=board;click(105);assert(board.page==2)
file:onSuspend();assert(not tick);file:onResume();assert(tick)
board.mode='home';board:updateItems();assert(tick)
board:loadBooks({},nil,nil,'local')
print('PASS Aleph native grid paging, index, CWA, boundaries, Unified, modal, sheet, Home listening and resume')
local ticks={1,7,18,31}
function ReaderToc:getTocTicksFlattened() return ticks end
reader.toc=ReaderToc;reader.link={addCurrentLocationToStack=function() end}
reader.document={getVisiblePageNumberCount=function()return 1 end,hasHiddenFlows=function()return false end}
reader.ui=reader
function reader:onGotoPage(n) self.current_page=n;remote:onPageUpdate() end
top=reader;remote:onReaderReady();board.mode='library';board.page=1;top=board
click(106);assert(board.page==2 and remote.active and not file.active)
top=reader
remote.testing={keys={}}
send({{0,106,1},{1300000,106,0}},1500000,{{100000,272,1},{1200000,272,0}})
assert(remote.testing.lightPair==1100000)
remote.testing=nil
local controls
function reader:handleEvent(e)
 if e[1]=='GotoViewRel' then self:onGotoPage(self.current_page+e[2]);return end
 controls['on'..e[1]](self)
end
top=reader;remote:onReaderReady();assert(not file.active and remote.active)
for _,m in ipairs({ReaderPaging,ReaderRolling}) do
 controls=m;reader.current_page=22
 click(105,549999);assert(reader.current_page==21)
 click(105,550000);assert(reader.current_page==18)
 click(105,1200000);assert(reader.current_page==7)
 send({{0,106,1}},1000000);assert(reader.current_page==18)
 send({{0,106,2},{1,106,0}},50000);assert(reader.current_page==18)
 click(106);assert(reader.current_page==19)
 ticks={};click(106,1000000);assert(reader.current_page==19);ticks={1,7,18,31}
end
print('PASS actual KOReader EPUB/PDF handlers, chapter starts 21 -> 18 -> 7 -> 18, no TOC, tap boundary and held repeat')
local home,books=0,0
package.loaded.asterism={navigation={back=function(w) assert(w==reader);home=home+1 end}}
function reader:onHome()
 books=books+1
 local cb=Opening.pending_home;Opening.pending_home=nil
 remote:onCloseDocument();top=board;cb(board)
end
send({{0,105,1},{200000,106,1},{749999,105,0},{1200001,106,0}},1300000)
assert(books==0 and reader.current_page==19 and #hw==0)
send({{100000,106,1},{1200000,106,0}},1300000,{{0,105,1},{1210000,105,0}})
assert(home==1 and reader.current_page==19 and #hw==0)
send({{0,106,1}},100000);send({},450000,{{0,105,1}})
assert(home==1);send({},100000);assert(home==2)
send({{0,106,0}},100000,{{1,105,0}});assert(home==2 and #hw==0)
send({{0,105,1},{200,106,1},{1300000,106,0},{1300200,105,0}},1400000,{{500,272,1},{1300001,272,0}})
assert(home==2 and books==0 and #hw==0)
send({{0,106,1},{40000,272,1}},1040000)
assert(books==1 and board.mode=='library' and board.library_source=='local' and board.settings.library_source=='cweb')
assert(reader.current_page==19 and board.page==1 and not remote.active and file.active)
send({{0,106,0},{1,272,0}},200000);assert(board.page==1)
click(106);assert(board.page==2)
board:onCloseWidget();file:onCloseWidget();assert(not tick)
print('PASS staggered holds across two input nodes, both orders, overlap below threshold, triple cancel, native goHome to local grid, release isolation and listener teardown')
'''
if __name__=='__main__': lua.execute(s)
