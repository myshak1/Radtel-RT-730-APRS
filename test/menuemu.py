"""Emulate factory menu code: text log via DD03 stub."""
import sys, os, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu51 import CPU, Halt

def flash_image():
    """SPI flash contents for the tests: a dump of the radio if RT730_FLASH points to one, else erased (0xFF)."""
    p = os.environ.get('RT730_FLASH')
    return open(p, 'rb').read() if p else b'\xff' * 0x200000

FLASH = flash_image()

class Menu:
    def __init__(self, fw_path, sym=None):
        self.fw = open(fw_path, 'rb').read()
        c = self.c = CPU(self.fw)
        self.log = []; self.texts = []; self.eew = []
        st = c.stubs
        for a in (0xE295, 0xE1A7, 0xE274, 0xE019, 0xDE97, 0xE302, 0xE307, 0xE30C, 0xDB5E, 0xE327, 0xDECB):
            st[a] = lambda c: None
        st[0xBAA9] = lambda c: (c.setR(6, 0), c.setR(7, 0))
        st[0x000E] = self.fill
        st[0xDD03] = self.text
        st[0xC686] = self.ee_read
        st[0xCD7E] = self.ee_write
        st[0xBD35] = self.fl_read
        st[0xD9BA] = lambda c: c.setR(7, 0xFF)
        st[0xFFF0] = lambda c: (_ for _ in ()).throw(Halt())
        self.ee = bytearray(b'\xff' * 0x2000)
        ow = c.wr
        def wr(a, v):
            ow(a, v)
            if a == 0xEE: c.sfr[0xED] |= 0x80      # SPI to the LCD: always ready
        c.wr = wr
    def gstr(self, r3, r2, r1, n=40):
        a = (r2 << 8) | r1; out = bytearray()
        for i in range(n):
            b = self.fw[a + i] if r3 == 0xFF else self.c.xram[(a + i) & 0xFFFF] if r3 == 1 else self.c.iram[(a + i) & 0xFF]
            if b == 0: break
            out.append(b)
        return out.decode('latin1')
    def text(self, c):
        s = self.gstr(c.R(3), c.R(2), c.R(1))
        self.texts.append((c.R(5), c.iram[0x56], s, '%02X%02X/%02X%02X' % (c.iram[0x57], c.iram[0x58], c.iram[0x59], c.iram[0x5A])))
    def fill(self, c):
        self.log.append(('FILL', c.R(7), c.R(5), c.R(3)))
    def ee_read(self, c):
        a = (c.R(7) << 8) | c.R(5); n = c.R(3)
        dst = (c.iram[0x54] << 8) | c.iram[0x55]; sp = c.iram[0x53]
        for i in range(n):
            if sp == 1: c.xram[(dst + i) & 0xFFFF] = self.ee[a + i]
            else: c.iram[(dst + i) & 0xFF] = self.ee[a + i]
    def ee_write(self, c):
        a = (c.R(7) << 8) | c.R(5); n = c.R(3)
        self.eew.append((hex(a), n))
        t = c.iram[0x3C]; src = (c.iram[0x3D] << 8) | c.iram[0x3E]
        for i in range(n):
            self.ee[a + i] = c.xram[(src + i) & 0xFFFF] if t == 1 else self.fw[src + i] if t == 0xFF else c.iram[(src + i) & 0xFF]
    def fl_read(self, c):
        a = (c.R(4) << 24) | (c.R(5) << 16) | (c.R(6) << 8) | c.R(7)
        n = (c.iram[0x75] << 8) | c.iram[0x76]; dst = (c.R(2) << 8) | c.R(1)
        for i in range(n): c.xram[(dst + i) & 0xFFFF] = FLASH[(a + i) % len(FLASH)]
    def call(self, addr, steps=20_000_000):
        c = self.c
        c.SP = 0xC9; c.push(0xF0); c.push(0xFF); c.pc = addr; c.steps = 0
        try: c.run(steps)
        except Halt: pass
        return c.steps
    def key(self, k):
        self.c.xram[0x0C25] = k
        self.c.iram[0x25] &= ~0x20      # KEYDONE clear (bit 25.5)
        self.texts.clear()
        self.call(0xB938)
    def screen(self):
        for x, y, s, col in self.texts: print('   x=%3d y=%3d %s %r' % (x, y, col, s))
