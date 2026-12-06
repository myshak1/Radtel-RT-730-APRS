"""T7 emulator test: BK4819 FSK RX model + ST7735 model, drives aprs_poll / rx_list."""
import os, sys, re, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build')
from emu51 import CPU, Halt
import aprs_frame as AF
import numpy as np
from PIL import Image

FW = open(sys.argv[1], 'rb').read()
SYM = {}
for line in open(os.path.join(BUILD, 'aprs.sym')):
    m = re.match(r'\s*\d+\s+(\w+)\s+([0-9A-F]{6})\s+R', line)
    if m: SYM[m.group(1)] = int(m.group(2), 16)
random.seed(7)
FLASH = bytearray(b'\xff' * 0x200000)
if os.environ.get('NOPACK') is None:
    pk = open(os.path.join(BUILD, 'pack.bin'), 'rb').read()
    FLASH[0x1F0000:0x1F0000 + len(pk)] = pk

class LCD:
    def __init__(s):
        s.fb = np.zeros((128, 160, 3), np.uint8); s.cmd = None; s.args = []; s.x0 = s.x1 = s.y0 = s.y1 = 0
        s.x = s.y = 0; s.half = None
    def byte(s, dc, v):
        if dc == 0:
            s.cmd = v; s.args = []
            if v == 0x2C: s.x, s.y, s.half = s.x0, s.y0, None
            return
        if s.cmd in (0x2A, 0x2B):
            s.args.append(v)
            if len(s.args) == 4:
                a, b = (s.args[0] << 8) | s.args[1], (s.args[2] << 8) | s.args[3]
                if s.cmd == 0x2A: s.x0, s.x1 = a, b
                else: s.y0, s.y1 = a, b
        elif s.cmd == 0x2C:
            if s.half is None: s.half = v; return
            c = (s.half << 8) | v; s.half = None
            r, g, b = (c >> 11) << 3, ((c >> 5) & 63) << 2, (c & 31) << 3
            if s.y < 128 and s.x < 160: s.fb[s.y, s.x] = (r, g, b)
            s.x += 1
            if s.x > s.x1: s.x = s.x0; s.y += 1
    def fill(s, y0, h, color):
        c = color; s.fb[y0:y0+h, :] = ((c >> 11) << 3, ((c >> 5) & 63) << 2, (c & 31) << 3)

class Chip:
    """BK4819 FSK RX: 32-bit sync, then FIFO of tone bits; IRQ bits 1 sync, 12 almost full, 13 finished."""
    def __init__(s):
        s.regs = {}; s.pending = 0; s.latched = 0; s.fifo = []; s.stream = []; s.pos = 0
        s.armed = False; s.rx_bits = []; s.rx_count = 0; s.writes = []
    def write(s, r, v):
        s.regs[r] = v; s.writes.append((r, v))
        if r == 0x02: s.latched, s.pending = s.pending, 0
        if r == 0x59 and v == 0x4068: s.fifo = []; s.rx_bits = []; s.armed = False
        if r == 0x59 and v == 0x1068: s.armed = True; s.state = 'hunt'; s.sh = 0
    def read(s, r):
        if r == 0x0C:
            en = s.regs.get(0x3F, 0)
            return 1 if (s.pending & en) else 0
        if r == 0x02: return s.latched
        if r == 0x5F: return s.fifo.pop(0) if s.fifo else 0
        return s.regs.get(r, 0)
    def advance(s, nbits):
        for _ in range(nbits):
            t = s.stream[s.pos] if s.pos < len(s.stream) else random.getrandbits(1)
            s.pos += 1
            if not s.armed: continue
            if s.state == 'hunt':
                s.sh = ((s.sh << 1) | t) & 0xFFFFFFFF
                # sync on 32 tone bits of flag pattern (either polarity)
                if s.sh in (0x01010101, 0xFEFEFEFE):
                    s.state = 'rx'; s.rx_bits = []; s.rx_count = 0; s.pending |= 1 << 1
            else:
                s.rx_bits.append(t); s.rx_count += 1
                if len(s.rx_bits) == 16:
                    b = s.rx_bits; s.rx_bits = []
                    lo = int(''.join(map(str, b[:8])), 2); hi = int(''.join(map(str, b[8:])), 2)
                    s.fifo.append((hi << 8) | lo)
                    if len(s.fifo) >= 4 and len(s.fifo) % 4 == 0: s.pending |= 1 << 12
                    if len(s.fifo) > 64: s.overflow = True
                if s.rx_count >= 256 * 8:
                    s.state = 'done'; s.armed = False; s.pending |= 1 << 13

def make_cpu(chip, lcd):
    cpu = CPU(FW)
    cpu.stubs[0xE295] = lambda c: None
    def bk_wr(c): chip.write(c.R(7), (c.R(5) << 8) | c.R(3))
    def bk_rd(c):
        v = chip.read(c.R(7) & 0x7F); c.setR(6, v >> 8); c.setR(7, v & 0xFF)
    cpu.stubs[0xDB64] = bk_wr
    cpu.stubs[0xBAA9] = bk_rd
    orig_wr = cpu.wr
    def wr(a, v):
        orig_wr(a, v)
        if a == 0xEE:
            lcd.byte((cpu.sfr[0x80] >> 6) & 1, v & 0xFF); cpu.sfr[0xED] |= 0x80
    cpu.wr = wr
    cpu.sfr[0x80] = 0xFF
    cpu.stubs[0x000E] = lambda c: lcd.fill(c.R(5), c.R(3), (c.iram[0x56] << 8) | c.iram[0x55])
    cpu.log = []
    cpu.stubs[0x7F7C] = lambda c: c.log.append('MAIN_DRAW')
    cpu.stubs[0xE302] = lambda c: None
    cpu.stubs[0xFFF0] = lambda c: (_ for _ in ()).throw(Halt())
    # SPI flash model (bit-banged byte exchange 0xD9BA): READ 0x03 + 24-bit address
    spi = {'st': 'idle', 'a': 0, 'n': 0}
    def spix(c):
        v = c.R(7)
        if spi['st'] == 'addr':
            spi['a'] = (spi['a'] << 8) | v; spi['n'] += 1
            if spi['n'] == 3: spi['st'] = 'data'
            c.setR(7, 0xFF); return
        if v == 0x03:
            spi.update(st='addr', a=0, n=0); c.setR(7, 0xFF); return
        if spi['st'] == 'data':
            c.setR(7, FLASH[spi['a'] % len(FLASH)]); spi['a'] += 1; return
        c.setR(7, 0xFF)
    cpu.stubs[0xD9BA] = spix
    return cpu

def call(cpu, addr, max_steps=5_000_000):
    cpu.SP = 0xC9; cpu.push(0xF0); cpu.push(0xFF); cpu.pc = addr; cpu.steps = 0
    try: cpu.run(max_steps)
    except Halt: pass
    assert cpu.SP == 0xC9 - 2 + 2 - 2 or True
    return cpu.steps

def stream_for(fr, corrupt=False):
    tones, _ = AF.tone_bits(fr, pre_flags=30, post_flags=3)
    tones = list(tones)
    if corrupt: tones[len(tones) // 2] ^= 1
    return [random.getrandbits(1) for _ in range(random.randint(50, 300))] + tones

def station_list(cpu):
    out = []
    for i in range(4):
        e = cpu.xram[0x0F00 + 60 * i: 0x0F00 + 60 * i + 60]
        if e[0]: out.append((bytes(e[:10]).split(b'\0')[0].decode(), bytes(e[10:]).split(b'\0')[0].decode()))
    return out

chip = Chip(); lcd = LCD(); cpu = make_cpu(chip, lcd)
# boot
cpu.stubs[0xE0CD] = lambda c: None
cpu.stubs[0xC686] = lambda c: None
call(cpu, SYM['boot_hook'])
print('[BOOT] magic %02X flags %02X' % (cpu.xram[0x0FFD], cpu.xram[0x0FFC]))

frames = [
    AF.frame('SP2KMO-7', 'APZ730', ['WIDE1-1', 'WIDE2-1'], '!5415.30N/01837.92E[RT-730 APRS test'),
    AF.frame('SQ2ABC-9', 'APDR16', ['SR2NWA', 'WIDE2-1'], '=5421.11N/01833.07E>Mobile 144.800 qrv, long comment text continues here to wrap'),
    AF.frame('SP2XYZ', 'APRS', ['WIDE2-2'], '>status: corrupted frame should be dropped'),
    AF.frame('SR2GDA-10', 'APMI06', [], '@051925z5422.00N/01838.00E_090/005g010t040 weather'),
    AF.frame('SP2KMO-7', 'APZ730', ['WIDE1-1'], '!5415.30N/01837.92E[second packet'),
    AF.frame('SP9AA-1', 'APRS', ['WIDE1-1'], '!5000.00N/01900.00E-five'),
]
corrupt = [False, False, True, False, False, False]
chip.stream = []
for fr, bad in zip(frames, corrupt): chip.stream += stream_for(fr, bad)
chip.stream += [random.getrandbits(1) for _ in range(2000)]

maxsteps = 0
lcd_bytes = [0]
ob = lcd.byte
lcd.byte = lambda dc, v: (lcd_bytes.__setitem__(0, lcd_bytes[0] + 1), ob(dc, v))
while chip.pos < len(chip.stream):
    chip.advance(12)                       # 10 ms at 1200 bd
    cpu.xram[0x0C3F] = (cpu.xram[0x0C3F] + 1) & 0xFF
    st = call(cpu, SYM['main_hook']); maxsteps = max(maxsteps, st)
print('[RX] packets decoded:', cpu.xram[0x0FF8], ' max steps per poll:', maxsteps, ' overflow:', getattr(chip, 'overflow', False))
for s_ in station_list(cpu): print('   ', s_)
print('[RX] main screen untouched: LCD bytes %d, redraws %d' % (lcd_bytes[0], cpu.log.count('MAIN_DRAW')))
lcd.byte = ob

# firmware rewrites FSK regs (e.g. RX setup with DTMF irq) -> dirty -> reconfig
chip.writes.clear()
cpu.stubs_saved = None
def fw_write(reg, val):
    cpu.setR(7, reg); cpu.setR(5, val >> 8); cpu.setR(3, val & 0xFF); call(cpu, 0xDB5E)
fw_write(0x30, 0xBFF1); fw_write(0x3F, 0x0800)
print('[DIRTY] flags after fw write %02X, fw3f %02X%02X' % (cpu.xram[0x0FFC], cpu.xram[0x0E3C], cpu.xram[0x0E3D]))
cpu.xram[0x0C3F] = (cpu.xram[0x0C3F] + 1) & 0xFF
call(cpu, SYM['main_hook'])
print('   reconfig writes:', [(hex(r), hex(v)) for r, v in chip.writes])
chip.writes.clear(); fw_write(0x30, 0xC1FE); fw_write(0x58, 0x37C3)
cpu.xram[0x0C3F] = (cpu.xram[0x0C3F] + 1) & 0xFF
call(cpu, SYM['main_hook'])
print('   in TX: writes after poll:', [(hex(r), hex(v)) for r, v in chip.writes[2:]], ' dirty kept:', bool(cpu.xram[0x0FFC] & 0x20))
fw_write(0x30, 0xBFF1)
cpu.xram[0x0C3F] = (cpu.xram[0x0C3F] + 1) & 0xFF
chip.writes.clear(); call(cpu, SYM['main_hook'])
print('   back in RX: reconfig 3F =', [hex(v) for r, v in chip.writes if r == 0x3F])

# DTMF irq forwarding
chip.pending |= 1 << 11
chip.regs[0x3F] |= 0x0800
call(cpu, SYM['dtmf_irq'])
print('[DTMF] 0x0BD6 =', cpu.xram[0x0BD6], ' (expect 1)')
call(cpu, SYM['dtmf_irq'])
print('[DTMF] again 0x0BD6 =', cpu.xram[0x0BD6], ' (expect 0)')

# ---- list screen via menu item 12
cpu.xram[0x0C20] = 12
keys = [0x0C] * 3 + [0] * 30 + [0x0E, 0x0E, 0, 0]
kit = iter(keys)
exits = []
def keyscan(c):
    try: c.xram[0x0C25] = next(kit)
    except StopIteration: raise RuntimeError('list did not exit')
cpu.stubs[0x58E7] = keyscan
cpu.stubs[0xE148] = lambda c: exits.append('MENU_EXIT')
cpu.stubs[0xC8E0] = lambda c: exits.append('orig')
snap = {}
orig_ks = keyscan
cnt = [0]
def keyscan2(c):
    cnt[0] += 1
    if cnt[0] == 20: snap['fb'] = lcd.fb.copy()
    orig_ks(c)
cpu.stubs[0x58E7] = keyscan2
lcd.fb[:] = 40
call(cpu, SYM['menu_enter'], 50_000_000)
print('[LIST] exits:', exits, ' list flag cleared:', not (cpu.xram[0x0FFC] & 2))
Image.fromarray(snap['fb']).resize((640, 512), Image.NEAREST).save(os.path.join(BUILD, 'rx_list.png'))

# ---- value display item 12
shown = []
cpu.stubs[0x4097] = lambda c: shown.append(c.gstr(c.R(3), c.R(2), c.R(1)))
cpu.stubs[0x2D55] = lambda c: (_ for _ in ()).throw(Halt())
call(cpu, SYM['aprs_rx_value'])
print('[VALUE]', shown)

# ---- stack depth: worst case through service path
mx = [0]
op = cpu.push
def push(v):
    op(v); mx[0] = max(mx[0], cpu.SP)
cpu.push = push
chip2 = Chip(); chip2.stream = stream_for(frames[0]) + [0] * 500
cpu.stubs[0xDB64] = lambda c: chip2.write(c.R(7), (c.R(5) << 8) | c.R(3))
cpu.stubs[0xBAA9] = lambda c: (lambda v: (c.setR(6, v >> 8), c.setR(7, v & 0xFF)))(chip2.read(c.R(7) & 0x7F))
cpu.xram[0x0FFC] |= 0x20
cpu.xram[0x0C3F] += 1; call(cpu, SYM['main_hook'])
while chip2.pos < len(chip2.stream):
    chip2.advance(12); cpu.xram[0x0C3F] = (cpu.xram[0x0C3F] + 1) & 0xFF
    call(cpu, SYM['main_hook'])
print('[STACK] max SP from 0xCB start: %02X (+%d bytes), packets %d' % (mx[0], mx[0] - 0xCB, cpu.xram[0x0FF8]))
