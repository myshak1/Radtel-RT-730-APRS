"""Emulator test of the asset installer image."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from menuemu import Menu, flash_image
IMG = sys.argv[1]
pack = open(os.path.join(HERE, '..', 'build', 'pack.bin'), 'rb').read()

def run(fail_page=None):
    m = Menu(IMG); c = m.c
    flash = bytearray(flash_image())
    ops = []
    def addr32(c): return (c.R(4) << 24) | (c.R(5) << 16) | (c.R(6) << 8) | c.R(7)
    def erase(c):
        a = addr32(c) * 0x1000; ops.append(('E', hex(a)))
        assert 0x182000 <= a < 0x200000, 'erase outside safe area'
        flash[a:a + 0x1000] = b'\xff' * 0x1000
    def prog(c):
        a = addr32(c); n = (c.iram[0x41] << 8) | c.iram[0x42]
        src = (c.R(2) << 8) | c.R(1); t = c.R(3)
        ops.append(('P', hex(a), n))
        assert 0x182000 <= a and a + n <= 0x200000
        if fail_page is not None and a == 0x1F0000 + fail_page * 256: return
        for i in range(n): flash[a + i] &= (m.fw[src + i] if t == 0xFF else c.xram[src + i])
    def read(c):
        a = addr32(c); n = (c.iram[0x75] << 8) | c.iram[0x76]; dst = (c.R(2) << 8) | c.R(1)
        c.xram[dst:dst + n] = flash[a:a + n]
    c.stubs[0xC3AE] = erase; c.stubs[0xBC61] = prog; c.stubs[0xBD35] = read
    keys = [0, 0x0C, 0, 0x0E, 0]
    def ks(c): c.xram[0x0C25] = keys.pop(0) if keys else 0x0E
    c.stubs[0x58E7] = ks
    c.stubs[0x7F7C] = lambda c: ops.append(('MAIN_DRAW',))
    c.stubs[0xE2A9] = lambda c: None
    import re
    sym = {mm.group(1): int(mm.group(2), 16) for mm in re.finditer(r'\s*[0-9A-F]+\s+(\w+)\s+([0-9A-F]{6})\s+R', open(os.path.join(HERE, '..', 'build', 'installer.sym')).read())}
    m.call(sym['inst_hook'], 50_000_000)
    texts = [t[2].strip() for t in m.texts]
    ok = flash[0x1F0000:0x1F0000 + len(pack)] == pack
    return texts, ops, ok, flash

texts, ops, ok, flash = run()
print('screen:', texts)
print('ops:', ops[:3], '...', ops[-2:], 'erase', sum(1 for o in ops if o[0] == 'E'), 'prog', sum(1 for o in ops if o[0] == 'P'))
print('pack in flash matches:', ok, ' rest of flash untouched:', flash[:0x1F0000] == flash_image()[:0x1F0000])
texts, ops, ok, _ = run(fail_page=7)
print('with a failed page ->', texts[-2:], 'pack ok:', ok)
