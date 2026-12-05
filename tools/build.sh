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
assert min(mem) == 0xE330
b = bytes(mem.get(i, 0xFF) for i in range(0xE330, max(mem) + 1))
assert 0xE330 + len(b) <= 0xF800, 'add-on runs into the bootloader area'
open('aprs.bin', 'wb').write(b)
print('add-on', len(b), 'bytes, 0xE330..%#x' % (0xE330 + len(b) - 1))
P
