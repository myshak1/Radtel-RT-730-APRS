import sys, re, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu51 import CPU, Halt
FW=open(sys.argv[1],'rb').read()
SYM={}
for line in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'aprs.sym')):
    m=re.match(r'\s*\d+\s+(\w+)\s+([0-9A-F]{6})\s+R',line)
    if m: SYM[m.group(1)]=int(m.group(2),16)
import random
random.seed(1)
flash=bytearray(os.urandom(0x200000))
cpu=CPU(FW)
tx=bytearray()
cpu.stubs[0xDECB]=lambda c: tx.append(c.R(7))
cpu.stubs[0xE295]=lambda c: None
cpu.stubs[0x000E]=lambda c: None
cpu.stubs[0xE1A7]=lambda c: None
cpu.stubs[0xE274]=lambda c: None
cpu.stubs[SYM['spi_b']]=lambda c: None
spi=[]
idq=[]
def spix(c):
    v=c.R(7); spi.append(v)
    if v==0x9F: idq[:]=[0x85,0x60,0x15]; c.setR(7,0); return
    c.setR(7, idq.pop(0) if idq else 0xFF)
cpu.stubs[0xD9BA]=spix
nread=[0]
def flread(c):
    a=(c.R(4)<<24)|(c.R(5)<<16)|(c.R(6)<<8)|c.R(7)
    n=(c.iram[0x75]<<8)|c.iram[0x76]
    dst=(c.R(2)<<8)|c.R(1); assert c.R(3)==1
    if a==0x20000+40*128:      # jump near the end to keep the test short
        a=0x1FF000; c.xram[0x0EF0:0x0EF3]=bytes([0x1F,0xF0,0x00])
    c.xram[dst:dst+n]=flash[a:a+n]
    nread[0]+=1
cpu.stubs[0xBD35]=flread
keys=iter([8,8,0,0,0x18,0,0x1F,0,0x17,0,0x18,0,0x0C,0x0C,0,0]+[0]*5+[0x0E,0x0E,0])
def ks(c):
    try: c.xram[0x0C25]=next(keys)
    except StopIteration: c.xram[0x0C25]=0x0E if c.xram[0x0C25]==0 else 0
cpu.stubs[0x58E7]=ks
cpu.xram[0x0E30]=8
cpu.SP=0xC9; cpu.push(0xF0); cpu.push(0xFF); cpu.stubs[0xFFF0]=lambda c:(_ for _ in ()).throw(Halt())
cpu.pc=SYM['dump_mode']
try: cpu.run(200_000_000)
except Halt: pass
print('steps',cpu.steps,'tx bytes',len(tx),'reads',nread[0],'spi',[hex(x) for x in spi])
open('/tmp/stream.bin','wb').write(tx)
# expected
exp=bytearray(b'RT730DMP'+bytes([0x85,0x60,0x15,0x20,0,0]))
addrs=list(range(0x20000,0x20000+40*128,128))+list(range(0x1FF000,0x200000,128))
for a in addrs:
    ab=bytes([a>>16,(a>>8)&255,a&255]); dat=flash[a:a+128]; s=(sum(ab)+sum(dat))&0xFFFF
    exp+=b'\x5a\xa5'+ab+dat+bytes([s>>8,s&255])
exp+=b'END!'
print('stream matches expected:', bytes(tx)==bytes(exp), len(exp))
open('/tmp/flash_ref.bin','wb').write(flash)
