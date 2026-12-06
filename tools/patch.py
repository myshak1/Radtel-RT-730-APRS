"""Build the patched RT-730 image: original 730Step improvement.BIN (v250731) + APRS add-on.
Usage: python3 tools/patch.py <original.BIN> <output.BIN>   (run tools/build.sh first)"""
import os, sys, hashlib, re
BUILD = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build')
src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, 'rb').read())
assert hashlib.sha256(d).hexdigest() == '358970c5aa86af42e4a722d11804dfb8779c3950a8fd6a5574a35025eee9a995', 'not the original v250731 image'
addon = open(os.path.join(BUILD, 'aprs.bin'), 'rb').read()
sym = {}
for line in open(os.path.join(BUILD, 'aprs.sym')):
    m = re.match(r'\s*[0-9A-F]+\s+(\w+)\s+([0-9A-F]{6})\s+R', line)
    if m: sym[m.group(1)] = int(m.group(2), 16)
d_orig = bytes(d)
def patch(addr, old, new):
    assert bytes(d[addr:addr+len(old)]) == bytes(old), (hex(addr), d[addr:addr+len(old)].hex())
    assert len(new) == len(old)
    d[addr:addr+len(new)] = bytes(new)
hi = lambda a: [a >> 8, a & 0xFF]
# T5/T6: beacon, APRS setup menu, boot config load
patch(0x6F3C, [0x12,0xD0,0x7A,0x7F,0xE8,0x7E,0x03], [0x12]+hi(sym['aprs_tx'])+[0x7F,0x01,0x7E,0x00])
patch(0xBF5F, [0x12,0xC8,0xE0], [0x12]+hi(sym['menu_enter']))
patch(0x2B3E, [0x02,0x2B,0xCE], [0x02]+hi(sym['aprs_value']))
patch(0x7D7B, [0x12,0xE0,0xCD], [0x12]+hi(sym['boot_hook']))
patch(0x0918, b'Scramble\0', b'APRS\0\0\0\0\0')
# T7: APRS RX
patch(0x7DFB, [0x12,0xE2,0xA9], [0x12]+hi(sym['main_hook']))         # main loop poll
patch(0x570F, [0x12,0xA6,0x93], [0x12]+hi(sym['aprs_svc']))          # firmware FSK RX service -> ours
patch(0xA4DE, [0x7F,0x0C,0x12,0xBA,0xA9], [0x12]+hi(sym['dtmf_irq'])+[0x00,0x00])  # DTMF irq via our service
patch(0xDB5E, [0x8F,0x3C,0x8D,0x3D,0x8B,0x3E], [0x02]+hi(sym['bkw_hook'])+[0x00,0x00,0x00])  # BK4819 write tracker
patch(0x2B41, [0x02,0x2B,0xCE], [0x02]+hi(sym['aprs_rx_value']))     # value display, item 12
patch(0x0925, b'DQT Hop\0', b'APRS RX\0')
# code placed in factory routines that are no longer reachable (see src/aprs.asm, DEAD areas)
DEAD = [(0x06B0, 0x0888), (0x9A3A, 0x9AF3), (0xB4A4, 0xB520), (0xBF28, 0xBF8A), (0xA693, 0xA729), (0xCFF6, 0xD038), (0x612D, 0x62BD)]
for rec in open(os.path.join(BUILD, 'aprs.ihx')).read().split():
    n = int(rec[1:3], 16); a = int(rec[3:7], 16); t = int(rec[7:9], 16)
    if t or a >= 0xE330: continue
    for i in range(n):
        assert any(lo <= a + i <= hi for lo, hi in DEAD)
        d[a + i] = int(rec[9 + 2 * i:11 + 2 * i], 16)
# T10: new menu
patch(0xB94A, [0x12,0xBF,0x28], [0x12]+hi(sym['nm_browse']))       # browse keys -> new menu
patch(0x612A, [0x30,0x62,0x3B], [0x02]+hi(sym['h_612a']))           # browse redraw -> new menu
patch(0xDD03, [0x90,0x0A,0x5C], [0x02]+hi(sym['h_dd03']))           # text: value capture
patch(0xE1A7, [0xC2,0x86,0xE4], [0x02]+hi(sym['h_e1a7']))           # LCD command
patch(0xE274, [0xE4,0xF5,0xED], [0x02]+hi(sym['h_e274']))           # LCD data
patch(0xE019, [0xE4,0xF5,0xED], [0x02]+hi(sym['h_e019']))           # LCD pixel
patch(0x000E, [0x8F,0x52,0x8D,0x53], [0x02]+hi(sym['h_000e'])+[0x00])  # FILL: skipped while capturing
patch(0xAB29, [0x8E,0x52,0x8F,0x53], [0x02]+hi(sym['h_ab29'])+[0x00])  # fill rectangle
# T13: value editors in the new style; Chinese item names no longer used (space reused)
patch(0x29BF, [0x90,0x0C,0x20], [0x02]+hi(sym['h_29bf']))           # item screen -> our editors
patch(0x4162, [0x75,0xF0], [0x80,0xF4])                            # editor title: always English name
patch(0xB786, [0x75,0x55,0xF8], [0x02]+hi(sym['h_b786']))           # factory editor frame -> ours
patch(0x4080, [0x75,0x56,0x12], [0x75,0x56,0x13])                  # editor title text: y 19,
patch(0x4089, [0x75,0x59,0xF8,0xE4,0xF5,0x5A], [0xE4,0xF5,0x59,0x75,0x5A,0xF8])  # white on red,
patch(0x408F, [0x7D,0x05], [0x7D,0x04])                            # x 4 (as in the new menu)
patch(0x2AD8, [0x75,0x4B,0xF8,0xE4,0xF5,0x4C,0x75,0x4D,0xFF,0x75,0x4E,0xFF],
             [0x75,0x4B,0xE0,0x75,0x4C,0xFF,0xE4,0xF5,0x4D,0xF5,0x4E,0x00])  # factory option highlight: black on yellow
patch(0x2D09, [0x85,0x4D,0x57,0x85,0x4E,0x58,0x75,0x59,0xF8,0xF5,0x5A,0x02,0x2D,0x55],
             [0x75,0x57,0x00,0x75,0x58,0x00,0x75,0x59,0xE0,0x75,0x5A,0xFF,0x80,0x3E])  # ID code: same colours
# T14: FM-RX renamed (it lets the radio listen to the channel while the FM broadcast radio plays)
patch(0x0A0F, b'FM-RX\0\0\0\0\0\0\0\0', b'FM DualWatch\0')
patch(0x5540, [0x30,0x6E,0x0A], [0x02]+hi(sym['h_5540']))           # FM + DualWatch: ignore the channel when SQL = 0
patch(0xB953, [0x12,0x53,0x50], [0x12]+hi(sym['ms_key']))           # EXIT on the main screen turns the FM radio off
patch(0xB19D, [0x7F,0xDC,0x7E], [0x02]+hi(sym['boot_by']))            # start screen: "by SP2KMO" under the logo
d += addon
assert len(d) <= 0xF800, hex(len(d))
open(dst, 'wb').write(d)
print({k: hex(v) for k, v in sym.items() if k in ('main_hook','aprs_svc','dtmf_irq','bkw_hook','aprs_rx_value','rx_list','font5x7')})
print('end', hex(len(d)), 'sha256', hashlib.sha256(d).hexdigest())
