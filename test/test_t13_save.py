"""T13: value editors - change with arrows, MENU saves the chosen option, EXIT keeps the old one."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from menuemu import Menu
IMG = sys.argv[1]
cats = [[3, 4, 6, 7, 42, 19, 20, 8, 29, 14, 40, 15], [9, 10, 17, 0, 37, 38, 39, 41], [21, 22, 31, 32, 16], [5, 18, 26, 27, 28, 30], [1, 23, 24], [33, 34, 35, 36, 25], [11, 12], [], [2, 13]]
SPEC = (9, 10, 19, 22, 31, 32, 38, 7, 20)
fails = []
for ci, items in enumerate(cats):
    for pi, it in enumerate(items):
        if it in (11, 12) or it in SPEC: continue
        m = Menu(IMG); c = m.c
        c.stubs.pop(0xDD03, None); c.stubs[0xDD06] = m.text
        m.call(0xE0CD); c.iram[0x21] |= 0x04; c.xram[0x0FFD] = 0
        m.call(0xDA09); c.xram[0x0D01] = ci; m.key(0x0C)
        for i in range(pi): m.key(0x18)
        def row_val():
            for x, y, s, col in m.texts:
                if col.startswith('FF07') and y == 38 + 18 * (pi - c.xram[0x0D03]): return s
        m.key(0x0C)                                   # editor
        start = c.xram[0x0C21]; mx = c.iram[0x4F]
        m.key(0x18); m.key(0x18)                      # two steps
        want = c.xram[0x0C21]
        shown = [s for x, y, s, col in m.texts if y == 48]
        m.key(0x0C)                                   # save -> list
        back = c.xram[0x0D00] == 2 and not (c.iram[0x25] & 2)
        m.key(0x0C); saved = c.xram[0x0C21]           # reopen: value loaded from EEPROM
        m.key(0x18); m.key(0x0E)                      # change, cancel
        m.key(0x0C); kept = c.xram[0x0C21]; m.key(0x0E)
        ok = back and want == (start + 2) % (mx + 1) and shown and saved == want and kept == want
        print('%2d %-12s start %d -> %d  editor shows %-10r saved %d, after cancel %d  %s' % (it, m.fw[0x889+13*it:0x889+13*it+13].split(b'\0')[0].decode(), start, want, shown[-1] if shown else None, saved, kept, 'ok' if ok else 'FAIL'))
        if not ok: fails.append(it)
print('FAILS', fails)
