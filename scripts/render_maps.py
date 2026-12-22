"""Render original coordinate plots from the active gesture geometry, without image inputs."""
from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
from functools import lru_cache

dst=Path(__file__).resolve().parents[1]/'reader/data/asterism-maps-r17'
W,H=1072,1448
ink='#10263A';deep='#004F46';brown='#762F0D';blue='#133F69';slate='#2D4356'
paper='#FCFCF8';mint='#BDE4D6';ice='#CBE3FA';gold='#FAD3A9';white='#FFFFFF'
@lru_cache(None)
def face(size,weight):
 return ImageFont.truetype('C:/Windows/Fonts/'+{'b':'seguisb','h':'segoeuib','r':'segoeui'}[weight]+'.ttf',size)
def new():
 global im,d
 im=Image.new('RGB',(W,H),paper)
 d=ImageDraw.Draw(im)
def rect(x,y,r,b,col):
 d.rectangle((x,y,r-1,b-1),fill=col)
def txt(x,y,s,size=36,c=ink,k='b',limit=None):
 f=face(size,k)
 a,b,r,h=d.textbbox((x,y),s,font=f,anchor='mm')
 assert a>=0 and b>=0 and r<=W and h<=H and (not limit or r-a<=limit),(s,a,b,r,h)
 d.text((x,y),s,font=f,anchor='mm',fill=c)
def arrow(x,y,dx,dy,c=ink):
 a=x+dx;b=y+dy;u=1 if dx+dy>0 else -1
 d.line((x,y,a-(12*u if dx else 0),b-(12*u if dy else 0)),fill=c,width=8)
 if dx:points=[(a,b),(a-u*26,b-18),(a-u*26,b+18)]
 else:points=[(a,b),(a-18,b-u*26),(a+18,b-u*26)]
 d.polygon(points,c)
def ring(x,y,c):
 for r in [39,62]:d.ellipse((x-r,y-r,x+r,y+r),outline=c,width=7)
plots=[]
def save(name):
 plots.append(im)
 im.save(dst/(name+'.png'),format='PNG',optimize=True)
# Simultaneous contacts
new()
rect(0,0,W,362,mint);rect(0,966,W,H,gold)
for top,btm,col in [(0,362,deep),(966,H,brown)]:rect(534,top,538,btm,col)
rect(0,358,W,362,deep);rect(0,966,W,970,brown)
for x,l in [(268,'LEFT'),(804,'RIGHT')]:
 txt(x,43,l,30,deep,'h')
 ring(x,148,deep)
 txt(x,261,'Return Home',48,deep,'h')
 txt(x,318,'Tap together, then lift',30,deep)
 txt(x,1034,l,30,brown,'h')
 ring(x,1171,brown)
 txt(x,1305,'Screenshot',50,brown,'h')
 txt(x,1371,'Fires on contact',33,brown)
txt(536,426,'03    /    TWO FINGERS',30,blue,'h')
txt(536,505,'One thumb on each side',54,ink,'h')
txt(536,580,'Touch both halves of the same colored band.',37,ink,'r')
txt(536,639,'The upper pair works in a book or Aleph Library.',35,ink,'r')
rect(116,700,956,703,ink)
txt(536,766,'Start pinches and two-finger swipes here',40,ink,'h')
txt(536,842,'Example bindings in a book     /     Left for bookmarks',33,ink,'r')
txt(536,897,'Right for contents    ·    Up or down for light',33,ink,'r')
save('01 - Two thumbs')
# Taps. The reference profile locks the footer.
new()
rect(0,0,268,H,ice)
rect(0,0,W,181,deep);rect(268,181,804,290,deep)
rect(0,1267,W,H,gold);rect(268,1159,804,1267,gold)
for x,y in [(0,0),(938,0),(0,1267)]:rect(x,y,x+134,y+181,ink)
txt(67,66,'Page',32,white,'h');txt(67,111,'Flip',32,white,'h')
txt(1005,89,'Bookmark',24,white,'h',125)
txt(67,1334,'Light',32,white,'h');txt(67,1380,'on / off',28,white)
txt(536,70,'KOReader menu',55,white,'h')
txt(536,143,'Tap once at the top',34,white)
txt(536,222,'Also opens here',31,white)
rect(265,181,268,1267,blue)
txt(669,391,'01    /    SINGLE TAPS',32,blue,'h')
for x,delta,name in [(133,-111,'Previous'),(670,142,'Next page')]:
 arrow(x-delta//2,592,delta,0,blue if x<268 else ink)
 txt(x,692,name,44 if x<268 else 70,blue if x<268 else ink,'h')
txt(133,749,'page',43,blue,'h')
txt(670,793,'Tap the reading area',38)
rect(331,882,1009,885,ink)
txt(670,940,'Tap once, then lift',42,ink,'h')
txt(670,1015,'Use the corner targets for shortcuts.',36,ink,'r')
txt(670,1076,'Your KOReader bindings may differ.',36,ink,'r')
txt(536,1221,'Tap once',45,brown,'h')
txt(595,1333,'Reading settings',40,brown)
txt(595,1396,'Portrait  /  Example KOReader bindings',33,brown,'r')
save('02 - Reader taps')
# One-finger starts. All rectangles are half-open in screen coordinates.
new()
rect(0,0,215,H,ice);rect(858,0,W,H,gold);rect(215,0,858,181,deep)
txt(536,59,'Asterism',56,white,'h')
txt(536,131,'Swipe down here',37,white)
for x,title,more,less,col in [(107,'Brightness','Brighter','Dimmer',blue),(965,'Warmth','Warmer','Cooler',brown)]:
 txt(x,106,'20%',34,col,'h')
 arrow(x,448,0,-132,col)
 txt(x,511,more,35,col,'b',198)
 txt(x,720,title,34,col,'h',199)
 txt(x,921,less,35,col,'b',198)
 arrow(x,981,0,132,col)
 txt(x,1347,'SWIPE',28,col,'h')
arrow(536,217,0,72,deep)
txt(536,357,'04    /    ONE-FINGER SWIPES',29,blue,'h')
txt(536,435,'Center profile',42,ink,'h',620)
txt(536,510,'Swipe up on the panel to close.',34,ink,'r',614)
txt(536,569,'For KOReader, tap More,',34,ink,'r')
txt(536,622,'then KOReader.',34,ink,'r')
rect(272,685,800,688,ink)
arrow(475,776,-135,0);arrow(597,776,135,0)
txt(403,846,'Next',42,ink,'h');txt(665,846,'Previous',42,ink,'h')
txt(536,927,'Swipe across to turn pages.',35,ink,'r')
rect(272,997,800,1000,ink)
txt(536,1035,'While reading',39,ink,'h')
txt(536,1092,'Short diagonal to refresh',34,ink,'r')
txt(536,1134,'Example KOReader shortcut',29,ink,'r')
rect(215,1246,858,H,mint);rect(268,1159,804,1246,mint)
arrow(536,1302,0,-83,deep)
txt(536,1341,'Page Browser',45,deep,'h')
txt(536,1404,'Swipe up if enabled',32,deep)
save('03 - Swipes')

# The two configurable holds use KOReader's default corner rectangles.
new()
for x in [0,938]:
 rect(x,0,x+134,181,deep)
 txt(x+67,88,'L' if x==0 else 'R',54,white,'h')
txt(536,82,'02    /    TOUCH AND HOLD',34,blue,'h')
txt(536,256,'Keep one finger still',62,ink,'h')
txt(536,341,'About half a second at the default setting',38,ink,'r')
rect(80,433,992,436,ink)
for y,key,title,sub in [(535,'L','Open Aleph','Top left   /   Aleph: open'),(766,'R','Open Calibre-Web','Top right   /   Aleph: Calibre-Web library')]:
 rect(83,y-48,185,y+54,deep)
 txt(134,y,key,44,white,'h')
 txt(590,y,title,51,ink,'h',772)
 txt(590,y+79,sub,35,slate,'r',772)
rect(80,977,992,980,ink)
txt(536,1050,'Optional reader shortcuts',46,blue,'h')
txt(536,1136,'Assign these corner holds in KOReader.',37,ink,'r')
txt(536,1205,'Your existing assignments stay in place.',37,ink,'r')
rect(0,1320,W,H,ice)
txt(536,1381,'Each shaded target is 134 × 181 pixels in portrait.',34,blue,'b')
save('04 - Touch and hold')
print('Rendered four 1072 × 1448 reference maps')
