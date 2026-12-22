from pathlib import Path
import os
kr = Path(os.environ['KOREADER_TEST_ROOT']).resolve()
"""Simulate missed feature reports and the observed Home diagnostic sequence.
Replay measured key widths only, not a raw HID trace. Native frames are modeled.
"""
from lupa.luajit21 import LuaRuntime
import re
from test_hid import code as simulation,root
prefix=simulation.split("if scenario~='good'")[0]
prefix=prefix.rstrip().removesuffix("board:loadBooks({},nil,nil,'local')")
prefix=prefix.replace('local packets,requests,restored={},{},{}','local packets,requests,restored={},{},{}\nlocal attempts={}')
prefix=prefix.replace('  frame(9,addr,0,b,b==0xdc and 1 or 0)',r'''
  attempts[b]=(attempts[b] or 0)+1
  if scenario=='drop' and attempts[b]==1 then return 20 end
  if scenario=='partial' and b==0xd8 and attempts[b]<3 then return 20 end
  if scenario=='late' and attempts[b]<3 then return 20 end
  frame(9,addr,0,b,b==0xdc and 1 or 0)''')
code=prefix+r'''
assert(board.mode=="home" and file.active and file.raw and file.raw.fd==17)
board.current_context={board_page=1}
function board:boardPage() return self.current_context.board_page end
function board:boardNextPage(p,d) local n=p+d; if n<=3 and n>=1 then return n end end
function board:boardPageCount() return 3 end
local session=file.raw
for i=1,40 do send({},700000) end
assert(file.raw==session and not next(restored))
local count=#requests
for i=1,100 do send({},500000) end
assert(count==#requests)
if scenario=='partial' then
 assert(attempts[0xda]==1 and attempts[0xdc]==1 and attempts[0xd8]==2)
elseif scenario=='drop' then
 assert(attempts[0xda]==2 and session.enabled[0xd8])
elseif scenario=='late' then
 assert(not next(session.enabled));click(106,71000);send({},200000)
 assert(session.enabled[0xda] and board:boardPage()==2)
 click(105,60000);assert(board:boardPage()==1)
end
local notice,finish
local info=package.loaded["ui/widget/infomessage"]
function info:new(w)return w end
function UI:show(w) notice=w;top=w end
function UI:close(w) if top==w then top=board end end
local schedule,unschedule=UI.scheduleIn,UI.unschedule
function UI:scheduleIn(d,f) if d==10 then finish=f else schedule(self,d,f) end end
function UI:unschedule(f) if f==finish then finish=nil else unschedule(self,f) end end
local function native(k)
 frame(9,0,0,k);frame(9,0);send({},200000)
end
file:testButtons();send({},200000);send({},600000)
click(106,59000);click(105,60000);click(106,59000);click(105,60000);click(272,59000)
native(0xd8);native(0xda);native(0xdc)
assert(#hw==0 and board:boardPage()==1)
finish()
assert(notice.text:find('59/59/60',1,true) and notice.text:find('Light HOLD, Next HOLD, Back HOLD',1,true))
assert(session==file.raw and not next(restored) and file.active)
assert(session.enabled[0xd8] and session.enabled[0xda] and session.enabled[0xdc])
native(0xd8);assert(#hw==0);UI:close(notice)
native(0xd8);assert(power:frontlightIntensity()==0)
native(0xd8);assert(power:frontlightIntensity()==100)
click(272,59000);assert(power:frontlightIntensity()==90)
native(0xda);assert(board:boardPage()==3)
native(0xdc);assert(board:boardPage()==1)
frame(9,0,0,0xd8,0,0xda);frame(9,0);send({},200000)
assert(board.mode=='library' and board.library_source=='local' and board.page==1)
native(0xda);assert(board.page==3);native(0xdc);assert(board.page==1)
package.loaded.asterism={navigation={back=function(w,b) assert(not w and b==board);b.mode="home";b:updateItems() end}}
frame(9,0,0,0xdc,0,0xda);frame(9,0);send({},200000)
assert(board.mode=='home')
board:loadBooks({},nil,nil,'local')
top=reader;remote:onReaderReady()
assert(remote.raw==session and not file.active and not next(restored))
native(0xd8);assert(power:frontlightIntensity()==0)
remote:onSuspend();assert(not fdOpen and not tick and restored[0xda] and restored[0xd8] and not restored[0xdc])
print('PASS '..scenario..' setup recovery, bounded idle, 59/59/60 ms test, Home controls, both shortcuts, library and book handoff, suspend')
'''
for case in ('drop','late','partial'):
 l=LuaRuntime()
 l.globals().scenario=case
 l.globals().folder=(root/'spotlight.koplugin').as_posix()
 l.globals().ko=kr.as_posix()
 try:l.execute(code)
 except Exception as e:
  match=re.search(r'\]:(\d+):',str(e))
  if match:print(code.splitlines()[int(match[1])-1])
  raise
