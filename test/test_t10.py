import sys, os, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu51 import CPU, Halt
from menuemu import Menu
IMG = sys.argv[1]
SYM = {}
for line in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'aprs.sym')):
    mm = re.match(r'\s*\d+\s+(\w+)\s+([0-9A-F]{6})\s+R', line)
    if mm: SYM[mm.group(1)] = int(mm.group(2), 16)
m = Menu(IMG)
c = m.c
del c.stubs[0xDD03]
c.stubs[0xDD06] = m.text
for a in (0xE1A7, 0xE274, 0xE019):
    del c.stubs[a]
for a in (0xE1AA, 0xE277, 0xE01C):
    c.stubs[a] = lambda c: None
bkw = []
c.stubs[0xDB64] = lambda c: bkw.append(c.R(7))
del c.stubs[0xDB5E]
keys = []
def ks(c):
    c.xram[0x0C25] = keys.pop(0) if keys else 0
c.stubs[0x58E7] = ks
m.call(0xE0CD)
c.iram[0x21] |= 0x04
c.xram[0x0FFD] = 0   # RX not initialised (aprs_poll idle)
def st(): return 'MST=%d cat=%d it=%d top=%d 26.4=%d 25.1=%d' % (c.xram[0x0D00], c.xram[0x0D01], c.xram[0x0D02], c.xram[0x0D03], bool(c.iram[0x26] & 0x10), bool(c.iram[0x25] & 2))
def show(title):
    print('==', title, '|', st())
    for x, y, s, col in m.texts: print('   x=%3d y=%3d %s %r' % (x, y, col, s))
m.texts.clear(); m.call(0xDA09); show('enter menu')
m.key(0x18); show('next')
m.key(0x17); show('prev')
m.key(0x0C); show('open Radio/TX'); print('steps', c.steps)
bkw.clear(); m.eew.clear()
for i in range(6): m.key(0x18)
show('6x next (scroll)'); print('   BK writes during captures:', len(bkw), 'EEPROM writes:', m.eew)
for i in range(6): m.key(0x17)
m.key(0x0C); show('MENU on TX power -> factory editor')
m.key(0x18); show('next option')
m.key(0x0C); show('MENU confirm -> back to our list')
m.key(0x0E); show('EXIT -> categories')
m.key(0x07); show('digit 6 -> Keys/lock')
m.key(0x0E); m.key(0x0E); show('EXIT, EXIT -> leave menu')
m.call(SYM['main_hook']); print('after main_hook', st())
m.texts.clear(); m.call(0xDA09); show('enter menu again')
# APRS category: editor and back
m.key(0x08); show('digit 7 -> APRS')
keys[:] = [0x0C, 0, 0, 0x0E, 0x0E, 0, 0]
c.xram[0x0E30] = 0x0C
m.key(0x0C); show('MENU on APRS setup, then EXIT -> back to list')
