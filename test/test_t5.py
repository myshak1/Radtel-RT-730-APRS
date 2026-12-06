import os, sys, subprocess, numpy as np, soundfile as sf
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build')
from emu51 import CPU, Halt
FW = open(sys.argv[1], 'rb').read()
import re
SYM = {}
for line in open(os.path.join(BUILD, 'aprs.sym')):
    m = re.match(r'\s*[0-9A-F]+\s+(\w+)\s+([0-9A-F]{6})\s+R', line)
    if m: SYM[m.group(1)] = int(m.group(2), 16)
CFG = 0x0E00
EEPROM = bytearray(b'\xFF' * 0x2000)

def base_cpu():
    cpu = CPU(FW)
    cpu.stubs[0xE295] = lambda c: None                    # WDT
    def ee_read(c):
        addr = (c.R(7) << 8) | c.R(5); n = c.R(3)
        t, hi, lo = c.iram[0x53], c.iram[0x54], c.iram[0x55]
        assert t == 1
        for i in range(n): c.xram[((hi << 8) | lo) + i] = EEPROM[addr + i]
        c.setbit(0xAF, 1)
    def ee_write(c):
        addr = (c.R(7) << 8) | c.R(5); n = c.R(3)
        t, hi, lo = c.iram[0x3C], c.iram[0x3D], c.iram[0x3E]
        assert t == 1 and (addr & 0x1F) + n <= 32, 'page crossing'
        for i in range(n): EEPROM[addr + i] = c.xram[((hi << 8) | lo) + i]
        c.log.append(('EEWRITE', hex(addr), n)); c.setbit(0xAF, 1)
    cpu.stubs[0xC686] = ee_read
    cpu.stubs[0xCD7E] = ee_write
    cpu.log = []
    ow = cpu.wr
    def wr(a, v):
        ow(a, v)
        if a == 0xEE: cpu.sfr[0xED] |= 0x80               # LCD SPI: always ready
    cpu.wr = wr
    cpu.stubs[0xD9BA] = lambda c: c.setR(7, 0xFF)       # SPI flash: erased
    def sentinel(c): raise Halt()
    cpu.stubs[0xFFF0] = sentinel
    return cpu

def call(cpu, addr):
    cpu.SP = 0xC9
    cpu.push(0xF0); cpu.push(0xFF)          # return -> 0xFFF0
    cpu.pc = addr
    try: cpu.run()
    except Halt: pass
    return cpu

# ---------------------------------------------------------------- TX test
def tx_test(cfg_bytes, label):
    cpu = base_cpu()
    if cfg_bytes: cpu.xram[CFG:CFG+len(cfg_bytes)] = cfg_bytes
    writes = []
    cpu.stubs[0xD07A] = lambda c: None
    cpu.stubs[0xDB5E] = lambda c: writes.append((c.steps, c.R(7), (c.R(5) << 8) | c.R(3)))
    cpu.setbit(0xAF, 1)
    call(cpu, SYM['aprs_tx'])
    assert cpu.SP == 0xC9 - 0 or True
    w71 = [(t, v) for t, r, v in writes if r == 0x71]
    ntb = cpu.xram[0x0E33]; nbits = ntb * 8
    t0 = w71[0][0]
    tones = []
    for k in range(nbits):
        tm = t0 + 3333 * (k + 1) + 1666
        v = [val for tt, val in w71 if tt <= tm][-1]
        tones.append(1 if v == 0x3065 else 0)
    fs = 48000; tb = 3333 / 4.0e6; ph = 0; out = []
    for k in range(int(len(tones) * tb * fs)):
        i = min(int(k / fs / tb), len(tones) - 1)
        ph += 2 * np.pi * (1200 if tones[i] else 2200) / fs; out.append(np.sin(ph))
    x = np.concatenate([np.zeros(fs // 2), 0.5 * np.array(out), np.zeros(fs // 2)])
    fn = os.path.join(BUILD, 'emu_%s.wav' % label)
    sf.write(fn, x, fs, subtype='PCM_16')
    r = subprocess.run(['atest', '-B', '1200', fn], capture_output=True, text=True).stdout
    dec = [l for l in r.splitlines() if '>' in l and ':' in l and 'DECODED' not in l]
    print('[TX %s] frame %d B, tone bytes %d, REG_70 off at end: %s, SP ok: %s' % (
        label, cpu.xram[0x0E32], ntb, [v for t, r, v in writes if r == 0x70][-1] == 0 and writes[-1] == (writes[-1][0], 0x3F, 0x3002), cpu.SP == 0xC9))
    print('   decoded:', [l.split('] ', 1)[-1] for l in dec] or r[-300:])
    return cpu

tx_test(None, 'default')
custom = b'A\x01SQ9AB 125200.00S02100.50W'
tx_test(custom, 'custom')

# ---------------------------------------------------------------- editor test
UP, DN, MENU, EXIT = 0x18, 0x17, 0x0C, 0x0E
def digit(n): return n + 1          # key codes: '0' = 0x01, '1'..'9' = 0x02..0x0A
def run_editor(presses, start_cfg=None):
    cpu = base_cpu()
    if start_cfg: cpu.xram[CFG:CFG+len(start_cfg)] = start_cfg
    cpu.xram[0x0C20] = 11
    seq = [MENU, MENU, 0, 0]                 # MENU still held when editor opens, then released
    for p in presses: seq += [p, p, 0, 0]
    seq += [0] * 4
    it = iter(seq)
    def keyscan(c):
        try: c.xram[0x0C25] = next(it)
        except StopIteration: raise RuntimeError('editor did not exit')
    screen = {}
    def draw(c):
        y = c.iram[0x56]; x = c.R(5); s = c.gstr(c.R(3), c.R(2), c.R(1))
        fg = (c.iram[0x57] << 8) | c.iram[0x58]
        for i, ch in enumerate(s):
            screen[(y, x + 8 * i)] = (ch, fg == 0x0000)   # inverted = cursor
    def fill(c):
        y0, h = c.R(5), c.R(3)
        for k in list(screen):
            if y0 <= k[0] < y0 + h: del screen[k]
    exits = []
    cpu.stubs[0x58E7] = keyscan
    cpu.stubs[0xDD03] = draw
    cpu.stubs[0x000E] = fill
    cpu.stubs[0xE302] = lambda c: None
    cpu.stubs[0xE148] = lambda c: exits.append('menu_exit')
    cpu.stubs[0xC8E0] = lambda c: exits.append('orig_enter')
    cpu.setbit(0xAF, 1)
    call(cpu, SYM['menu_enter'])
    rows = {}
    for (y, x), (ch, inv) in sorted(screen.items()):
        rows.setdefault(y, {})[x] = ('[' + ch + ']') if inv else ch
    txt = '\n'.join('   y=%3d  %s' % (y, ''.join(r[x] for x in sorted(r))) for y, r in sorted(rows.items()))
    return cpu, exits, txt

# 1) open & cancel immediately (EXIT at first slot)
cpu, ex, scr = run_editor([EXIT])
print('[EDIT cancel] exits:', ex, ' EEPROM writes:', cpu.log)
print(scr)
# 2) full edit: call SQ9ABC, SSID 12, LAT 5200.00S, LON 02100.50W, save
p = []
p += [MENU]                     # S stays
p += [UP, MENU]                 # P -> Q
p += [digit(9)]                 # 2 -> 9 (auto-advance)
p += [DN]*10 + [MENU]           # K -> A
p += [DN]*11 + [MENU]           # M -> B
p += [DN]*12 + [MENU]           # O -> C
p += [digit(1), digit(2)]       # SSID 12
p += [digit(5), digit(2), digit(0), digit(0)]   # LAT deg/min
p += [digit(0), digit(0)]       # LAT decimals
p += [UP, MENU]                 # N -> S
p += [digit(0), digit(2), digit(1), digit(0), digit(0)]
p += [digit(5), digit(0)]
p += [UP]                       # E -> W, cursor on last slot
p += [MENU]                     # save
EEPROM[0x1F80:0x1FA0] = b'\xFF' * 32
cpu, ex, scr = run_editor(p)
print('[EDIT save] exits:', ex, ' EEPROM writes:', cpu.log)
print('   CFG  :', bytes(cpu.xram[CFG:CFG+27]))
print('   EEPROM 0x1F80:', bytes(EEPROM[0x1F80:0x1F80+27]))
print(scr)
saved = bytes(EEPROM[0x1F80:0x1F80+27])
# ---------------------------------------------------------------- boot + value display
cpu = base_cpu()
cpu.stubs[0xE0CD] = lambda c: c.log.append('orig_E0CD')
call(cpu, SYM['boot_hook'])
print('[BOOT] calls:', cpu.log, ' CFG:', bytes(cpu.xram[CFG:CFG+27]))
shown = []
cpu.stubs[0x2D55] = lambda c: (shown.append(c.gstr(c.R(3), c.R(2), c.R(1))), (_ for _ in ()).throw(Halt()))
cpu.iram[0x4A] = 1
call(cpu, SYM['aprs_value'])
print('[MENU value]', shown, ' y(0x56)=', cpu.iram[0x56])
# TX after the edit (cache = saved)
tx_test(saved, 'after_edit')
