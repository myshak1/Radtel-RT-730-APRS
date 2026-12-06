"""T12: icon grid rendered pixel by pixel (LCD model on SFR 0xEE, SPI flash model with the asset pack)."""
import sys, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from menuemu import Menu, flash_image
from PIL import Image
import numpy as np
IMG = sys.argv[1]
BUILD = os.path.join(HERE, '..', 'build')
FLASH = bytearray(flash_image())
pk = open(os.path.join(BUILD, 'pack.bin'), 'rb').read()
FLASH[0x1F0000:0x1F0000 + len(pk)] = pk

class LCD:
    def __init__(s):
        s.fb = np.zeros((128, 160, 3), np.uint8); s.cmd = None; s.args = []
        s.x0 = s.x1 = s.y0 = s.y1 = s.x = s.y = 0; s.half = None; s.bytes = 0
    def byte(s, dc, v):
        s.bytes += 1
        if dc == 0:
            if s.cmd in (0x2A, 0x2B) and len(s.args) == 2:     # start only (firmware style)
                if s.cmd == 0x2A: s.x0 = s.args[1]
                else: s.y0 = s.args[1]
            s.cmd = v; s.args = []
            if v == 0x2C: s.x, s.y, s.half = s.x0, s.y0, None
            return
        if s.cmd in (0x2A, 0x2B):
            s.args.append(v)
            if len(s.args) == 4:
                a, b = s.args[1], s.args[3]          # panel uses the low byte (firmware sends x,x)
                if s.cmd == 0x2A: s.x0, s.x1 = a, b
                else: s.y0, s.y1 = a, b
        elif s.cmd == 0x2C:
            if s.half is None: s.half = v; return
            c = (s.half << 8) | v; s.half = None
            if s.y < 128 and s.x < 160:
                s.fb[s.y, s.x] = ((c >> 11) << 3, ((c >> 5) & 63) << 2, (c & 31) << 3)
            s.x += 1
            if s.x > s.x1: s.x = s.x0; s.y += 1

VFO = os.environ.get('VFO')
def setup():
    global m, c, lcd, spi
    m = Menu(IMG); c = m.c
    lcd = LCD()
    for a in (0xDD03, 0x000E, 0xE1A7, 0xE274, 0xE019, 0xD9BA, 0xBD35):
        c.stubs.pop(a, None)
    c.sfr[0x80] = 0xFF
    ow = c.wr
    def wr(a, v):
        ow(a, v)
        if a == 0xEE:
            lcd.byte((c.sfr[0x80] >> 6) & 1, v & 0xFF); c.sfr[0xED] |= 0x80
    c.wr = wr
    # SPI flash model for 0xD9BA (READ 0x03 only)
    spi = {'st': 'idle', 'a': 0, 'n': 0}
    def spix(c):
        v = c.R(7)
        if spi['st'] == 'addr':
            spi['a'] = (spi['a'] << 8) | v; spi['n'] += 1
            if spi['n'] == 3: spi['st'] = 'data'
            c.setR(7, 0xFF); return
        if v == 0x03: spi.update(st='addr', a=0, n=0); c.setR(7, 0xFF); return
        if spi['st'] == 'data': c.setR(7, FLASH[spi['a']]); spi['a'] += 1; return
        c.setR(7, 0xFF)
    c.stubs[0xD9BA] = spix
    def flread(c):
        a = (c.R(4) << 24) | (c.R(5) << 16) | (c.R(6) << 8) | c.R(7)
        n = (c.iram[0x75] << 8) | c.iram[0x76]; dst = (c.R(2) << 8) | c.R(1)
        for i in range(n): c.xram[dst + i] = FLASH[a + i]
    c.stubs[0xBD35] = flread
    c.stubs[0xDB64] = lambda c: None; c.stubs.pop(0xDB5E, None)
    from PIL import ImageDraw, ImageFont
    FONT = ImageFont.load_default()
    def rgb(v): return ((v >> 11) << 3, ((v >> 5) & 63) << 2, (v & 31) << 3)
    def dstr(c):            # factory DRAWSTR (8x16 font from SPI flash) drawn with a PIL font
        s = m.gstr(c.R(3), c.R(2), c.R(1)); x = c.R(5); y = c.iram[0x56]
        fg = rgb((c.iram[0x58] << 8) | c.iram[0x57]); bg = rgb((c.iram[0x5A] << 8) | c.iram[0x59])
        if not s: return
        img = Image.fromarray(lcd.fb); dr = ImageDraw.Draw(img)
        dr.rectangle([x, y, x + 8 * len(s) - 1, y + 15], fill=bg)
        for i, ch in enumerate(s): dr.text((x + 8 * i + 1, y + 2), ch, fill=fg, font=FONT)
        lcd.fb[:] = np.array(img)
    c.stubs[0xDD06] = dstr
    m.call(0xE0CD); c.iram[0x21] |= 0x04; c.xram[0x0FFD] = 0
    c.xram[0x0A5C] = c.xram[0x0A5D] = 0; c.xram[0x0A6F] = c.xram[0x0A70] = 0xFF
    if VFO is not None: a_ = 0x0242 + (c.xram[0x01A9] & 1); c.xram[a_] = (c.xram[a_] & 0xFC) | int(VFO)
    m.call(0xDA09)

shots = []
def snap(label, fn):
    lcd.bytes = 0; c.steps = 0
    fn()
    print('%-22s LCD bytes %6d  instructions %7d' % (label, lcd.bytes, c.steps))
    shots.append((label, lcd.fb.copy()))

import re
shots.clear()
def keys(*ks):
    for k in ks: m.key(k)
setup()
snap('grid: Radio / TX', lambda: None)
snap('grid: next', lambda: m.key(0x18))
for i in range(5): m.key(0x18)
snap('grid: FM Radio', lambda: m.key(0x18))
snap('grid: System', lambda: m.key(0x18))
snap('grid: wrap', lambda: m.key(0x18))
setup()
c.xram[0x0D01] = 3
snap('Audio / VOX list', lambda: m.key(0x0C))
setup()                                   # STEP in channel mode
a_ = 0x0242 + (c.xram[0x01A9] & 1); c.xram[a_] |= 1
c.xram[0x0D01] = 0; m.key(0x0C); keys(0x18, 0x18, 0x18)
snap('STEP, channel mode', lambda: m.key(0x0C))
snap('any key -> list', lambda: m.key(0x18))
setup()
c.xram[0x0D01] = 7
fm0 = (c.iram[0x2D] >> 6) & 1
c.stubs[0x58E7] = lambda c: c.xram.__setitem__(0x0C25, 0)   # key released
snap('MENU on FM Radio', lambda: m.key(0x0C))
print('FM radio bit 2D.6: %d -> %d, menu flag 26.4 = %d' % (fm0, (c.iram[0x2D] >> 6) & 1, (c.iram[0x26] >> 4) & 1))
m.call(0xDA09)
snap('menu again', lambda: None)
cols = 4; rows = (len(shots) + cols - 1) // cols
im = Image.new('RGB', (cols * 170, rows * 150), (40, 40, 40))
from PIL import ImageDraw as _D
dr = _D.Draw(im)
for i, (lab, fb) in enumerate(shots):
    x, y = (i % cols) * 170, (i // cols) * 150
    im.paste(Image.fromarray(fb), (x, y)); dr.text((x + 2, y + 131), lab, fill=(220, 220, 220))
im.resize((im.width * 2, im.height * 2), Image.NEAREST).save(os.path.join(BUILD, 't14_screens.png'))
