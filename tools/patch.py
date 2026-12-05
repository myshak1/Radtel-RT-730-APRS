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
    m = re.match(r'\s*\d+\s+(\w+)\s+([0-9A-F]{6})\s+R', line)
    if m: sym[m.group(1)] = int(m.group(2), 16)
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
patch(0x0729, bytes.fromhex('c8c5c6b5'), b'APRS')
# T7: APRS RX
patch(0x7DFB, [0x12,0xE2,0xA9], [0x12]+hi(sym['main_hook']))         # main loop poll
patch(0x570F, [0x12,0xA6,0x93], [0x12]+hi(sym['aprs_svc']))          # firmware FSK RX service -> ours
patch(0xA4DE, [0x7F,0x0C,0x12,0xBA,0xA9], [0x12]+hi(sym['dtmf_irq'])+[0x00,0x00])  # DTMF irq via our service
patch(0xDB5E, [0x8F,0x3C,0x8D,0x3D,0x8B,0x3E], [0x02]+hi(sym['bkw_hook'])+[0x00,0x00,0x00])  # BK4819 write tracker
patch(0x2B41, [0x02,0x2B,0xCE], [0x02]+hi(sym['aprs_rx_value']))     # value display, item 12
patch(0x0925, b'DQT Hop\0', b'APRS RX\0')
patch(0x0734, bytes.fromhex('ccf8c6b500000000'), b'APRS RX\0')
d += addon
assert len(d) <= 0xF800, hex(len(d))
open(dst, 'wb').write(d)
print({k: hex(v) for k, v in sym.items() if k in ('main_hook','aprs_svc','dtmf_irq','bkw_hook','aprs_rx_value','rx_list','font5x7')})
print('end', hex(len(d)), 'sha256', hashlib.sha256(d).hexdigest())
