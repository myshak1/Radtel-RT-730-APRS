#!/bin/sh
# Assemble src/aprs.asm (SDCC sdas8051/sdld) -> build/aprs.bin + build/aprs.sym
set -e
cd "$(dirname "$0")/.."
mkdir -p build
cp src/aprs.asm build/
cd build
sdas8051 -plosgffw aprs.asm
sdld -n -i aprs.ihx aprs.rel
python3 - <<'P'
recs = open('aprs.ihx').read().split(); mem = {}
for r in recs:
    n = int(r[1:3], 16); a = int(r[3:7], 16); t = int(r[7:9], 16)
    if t: continue
    for i in range(n): mem[a + i] = int(r[9 + 2 * i:11 + 2 * i], 16)
DEAD = [(0x06B0, 0x0888), (0x9A3A, 0x9AF3), (0xB4A4, 0xB520), (0xBF28, 0xBF8A), (0xA693, 0xA729), (0xCFF6, 0xD038), (0x612D, 0x62BD)]
low = sorted(a for a in mem if a < 0xE330)
for a in low:
    assert any(lo <= a <= hi for lo, hi in DEAD), 'code outside the reused areas at %04X' % a
for lo, hi in DEAD:
    used = [a for a in low if lo <= a <= hi]
    print('  reused %04X-%04X: %3d of %3d bytes' % (lo, hi, len(used), hi - lo + 1))
mem_hi = {a: v for a, v in mem.items() if a >= 0xE330}
assert min(mem_hi) == 0xE330
b = bytes(mem_hi.get(i, 0xFF) for i in range(0xE330, max(mem_hi) + 1))
assert 0xE330 + len(b) <= 0xF800, 'add-on runs into the bootloader area'
open('aprs.bin', 'wb').write(b)
print('add-on', len(b), 'bytes, 0xE330..%#x' % (0xE330 + len(b) - 1))
P
