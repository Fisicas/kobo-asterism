from pathlib import Path
import os
kr = Path(os.environ['KOREADER_TEST_ROOT']).resolve()
"""LuaJIT simulation using the compiled candidate and native Aleph/KOReader functions."""
from test_remote import s,root
from lupa.luajit21 import LuaRuntime
import re
def turn(path):
 return re.search(r'(?ms)^([ ]*)local function turn\(.*?^\1end$',(root/path).read_text(encoding='utf8'))[0]
mock=r'''
local files,open,ctl,read,close=io.open,C.open,C.ioctl,C.read,C.close
local packets,requests,restored={},{},{}
local fdOpen=false
C.O_RDWR=2
function io.open(path,mode)
 if not path:match('hidraw') then return files(path,mode) end
 local function handle(product)
  return {read=function()return 'HID_ID=0005:0000046D:0000'..product..'\nHID_NAME=SPOTLIGHT\n' end,close=function()end}
 end
 if path:match('/hidraw0/device/') then return handle('C52B') end
 if path:match('/hidraw1/device/') and scenario~='none' then return handle('B503') end
end
function C.open(path,flags)
 if not path:match('hidraw') then return open(path,flags) end
 assert(path=='/dev/hidraw1' and flags==526338 and not fdOpen)
 if scenario=='denied' then return -1 end
 fdOpen=true;return 17
end
function C.ioctl(fd,req,info)
 if fd~=17 then return ctl(fd,req,info) end
 assert(req==0x80084803);info[0]=5;info[1]=(scenario=='wrong' and 0xc52b or 0xb503)*65536+0x046d
 return 0
end
function C.close(fd)
 if fd~=17 then return close(fd) end
 assert(fdOpen);fdOpen=false;packets={}
end
local function frame(feature,addr,a,b,c,d)
 table.insert(packets,string.char(0x11,1,feature,addr,a or 0,b or 0,c or 0,d or 0)..string.rep('\0',12))
end
function C.write(fd,p,n)
 assert(fdOpen and fd==17 and #p==20 and n==20 and p:byte(1)==0x11)
 local slot,feature,addr,a,b,c=p:byte(2,7)
 assert((slot==0 or slot==1) and p:sub(8)==string.rep('\0',13))
 table.insert(requests,addr)
 if scenario=='silent' then return 20 end
 if addr==7 then
  assert(feature==0 and a==0x1b and b==4);frame(0,7,9)
 elseif addr==0x27 then
  assert(feature==9 and a==0 and (b==0xd8 or b==0xda or b==0xdc))
  frame(9,addr,0,b,b==0xdc and 1 or 0)
 elseif addr==0x37 then
  assert(feature==9 and a==0 and b~=0xdc and (c==3 or c==2))
  if c==2 then restored[b]=true end
  frame(9,addr,0,b,c)
 else error('unexpected report')end
 return 20
end
function C.read(fd,buf,n)
 if fd~=17 then return read(fd,buf,n) end
 assert(fdOpen and n==64)
 if not packets[1] then return -1 end
 local p=table.remove(packets,1)
 ffi.copy(buf,p,#p);return #p
end
'''
code=s[:s.index("assert(file.active);click(106)")]
code=code.replace("local plugin=dofile",mock+"\nlocal plugin=dofile")
code+=r'''
if scenario~='good' then
 if scenario=='silent' then
  for j=1,20 do send({},700000) end
  assert(#requests==6 and file.raw.status=='no HID++ reply')
 else assert(#requests==0 and not fdOpen and file.raw.status~='hold interface error') end
 click(106);assert(board.page==2);click(106,565000);assert(board.page==3)
 file:onSuspend();assert(not tick and not fdOpen)
 print('PASS fallback '..scenario);return
end
assert(file.raw and file.raw.enabled and file.raw.enabled[0xda] and file.raw.enabled[0xdc] and file.raw.enabled[0xd8])
local function native(k,ev)
 frame(9,0,0,k);frame(9,0,0,k);frame(9,0)
 send(ev or {},200000)
end
board.page_count=120
for _,src in ipairs({'local','cweb'}) do
 board.library_source=src
 board.params={sort='recently_added',ids={[22]=true}}
 local t=board.params
 board.page=46;local draws=board.redraw
 native(0xda,{{0,106,1},{1000,106,0}});assert(board.page==120 and board.redraw==draws+1)
 native(0xdc);assert(board.page==1 and board.redraw==draws+2 and board.params==t and board.library_source==src)
 click(106);assert(board.page==2);click(105);assert(board.page==1)
 click(106,550000);assert(board.page==120);click(105,2000000);assert(board.page==1)
end
local pages=47;local s={page=3};local function refresh(p)p.n=s.page end
''' +turn(root.parents[2]/'reader/patches/2-zzzz-asterism-library.lua')+r'''
unified.on_page_key=turn
top=unified;unified:onShow();native(0xda);assert(s.page==47)
native(0xdc);assert(s.page==1);click(106);assert(s.page==2)
unified:onCloseWidget();top=board
function Device:hasEinkScreen()return true end
''' .replace('function Device','local Device=device;function Device')+turn(kr/'plugins/aleph.koplugin/aleph_cweb_page.lua')+r'''
local cw=setmetatable({name='aleph_cweb',stack={{count=7,index=2},{count=80,index=4}},on_page_key=turn,
refresh=function()end,fetchCovers=function()end},{__index=Menu})
top=cw;cw:onShow()
native(0xda);assert(cw.stack[2].index==80 and cw.stack[1].index==2)
native(0xdc);assert(cw.stack[2].index==1)
click(106);assert(cw.stack[2].index==2)
cw:onCloseWidget();top=board
print('PASS actual clamped page methods for filtered, recently added, CWA, stacked CWA feeds and Unified pages')
''' + s[s.index('local ticks='):s.index("top=reader;remote:onReaderReady()")]+s[s.index("local controls\nfunction reader:"):s.index('for _,m in ipairs({ReaderPaging,ReaderRolling})')]+r'''
assert(not next(restored) and remote.raw and remote.raw.fd==17 and not file.raw)
for _,m in ipairs({ReaderPaging,ReaderRolling})do
 controls=m;reader.current_page=23
 native(0xdc);assert(reader.current_page==18)
 native(0xdc);assert(reader.current_page==7)
 frame(9,0,0,0xda);send({},200000)
 assert(reader.current_page==7);send({},200000);assert(reader.current_page==18)
 send({},6000000);assert(reader.current_page==18)
 frame(9,0);send({},200000);assert(reader.current_page==18)
 native(0xda,{{0,106,1},{100,106,0}});assert(reader.current_page==31)
end
native(0xd8);assert(power:frontlightIntensity()==0)
native(0xd8);assert(power:frontlightIntensity()==100);click(272);assert(power:frontlightIntensity()==90)
top={};native(0xd8);assert(power:frontlightIntensity()==90);top=reader
frame(9,0x10,0,0xd8);frame(7,0,0,0xda);send({},200000)
assert(power:frontlightIntensity()==90 and reader.current_page==31)
local notices={}
local info=package.loaded["ui/widget/infomessage"]
function info:new(w) return w end
function UI:show(w) notices[#notices+1]=w end
function UI:close()end
local schedule,unschedule=UI.scheduleIn,UI.unschedule
local finish
function UI:scheduleIn(d,f) if d==10 then finish=f else schedule(self,d,f)end end
function UI:unschedule(f) if finish==f then finish=nil else unschedule(self,f) end end
local heldSession=remote.raw
remote:testButtons()
send({},300000)
native(0xd8);native(0xda);native(0xdc);click(106,1300000)
assert(finish);finish()
assert(remote.raw==heldSession and not next(restored))
local msg=notices[#notices]
assert(msg.timeout==12 and msg.text:find("Light HOLD") and msg.text:find("Next HOLD") and msg.text:find("Back HOLD"))
assert(msg.text:find("Next/Back/Top",1,true) and msg.text:find("-/1300/-",1,true))
assert(reader.current_page==31 and power:frontlightIntensity()==90 and remote.active and tick)
print("PASS 10-second device test, all native hold labels, 1300 ms timed input, 12-second result, no navigation or light changes")
''' + s[s.index('local home,books='):s.index('send({{0,105,1},{200000')]+r'''
frame(9,0,0,0xda,0,0xdc);frame(9,0);send({},200000);assert(home==1 and books==0)
frame(9,0,0,0xd8);frame(9,0,0,0xd8,0,0xda);send({},200000);send({},250000)
assert(books==1 and board.library_source=='local' and board.page==1)
file:onSuspend();assert(not tick and not fdOpen and restored[0xd8] and restored[0xda] and not restored[0xdc])
print('PASS HID++ handshake, short/long reports, holds, rapid duplicates, both chords, exact temporary flag restoration, no release bounce')
'''
if __name__=='__main__':
 for case in ('good','wrong','none','denied','silent'):
  l=LuaRuntime()
  l.globals().scenario=case
  l.globals().folder=(root/'spotlight.koplugin').as_posix()
  l.globals().ko=kr.as_posix()
  try:l.execute(code)
  except Exception as e:
   match=re.search(r'\]:(\d+):',str(e))
   if match:print(code.splitlines()[int(match[1])-1])
   raise
