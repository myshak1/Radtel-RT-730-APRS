#!/bin/sh
# Build the asset installer image: tools/build_installer.sh <original.BIN> <output.BIN>
set -e
cd "$(dirname "$0")/.."
mkdir -p build
python3 tools/assets/make_pack.py tools/assets/font5x7.bin build/pack.bin
python3 - <<'P'
d = open('build/pack.bin', 'rb').read()
d += b'\xff' * (-len(d) % 256)              # whole pages (0xFF = erased)
def rle(d):                                # control: 0x80|(n-1) + byte = run, (n-1) + n bytes = literal
    out = bytearray(); lit = bytearray(); i = 0
    def flush():
        nonlocal lit
        while lit:
            ch = lit[:128]; out.append(len(ch) - 1); out.extend(ch); lit = lit[128:]
    while i < len(d):
        j = i
        while j < len(d) and d[j] == d[i] and j - i < 128: j += 1
        if j - i >= 3: flush(); out += bytes([0x80 | (j - i - 1), d[i]]); i = j
        else: lit.append(d[i]); i += 1
    flush(); return out
def unrle(z):
    out = bytearray(); i = 0
    while i < len(z):
        c = z[i]; i += 1
        if c & 0x80: out += bytes([z[i]]) * ((c & 0x7F) + 1); i += 1
        else: out += z[i:i + c + 1]; i += c + 1
    return out
z = rle(d)
assert unrle(z) == d
print('pack', len(d), 'bytes, packed', len(z))
with open('build/pack.inc', 'w') as f:
    f.write('NPAGES = %d\npack:\n' % (len(d) // 256))
    for i in range(0, len(z), 16):
        f.write('        .db ' + ','.join('0x%02X' % b for b in z[i:i+16]) + '\n')
P
cp src/installer.asm build/
cd build
sdas8051 -plosgffw installer.asm
sdld -n -i installer.ihx installer.rel
cd ..
python3 - "$1" "$2" <<'P'
import sys, re, hashlib
src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, 'rb').read())
assert hashlib.sha256(d).hexdigest() == '358970c5aa86af42e4a722d11804dfb8779c3950a8fd6a5574a35025eee9a995'
mem = {}
for r in open('build/installer.ihx').read().split():
    n = int(r[1:3], 16); a = int(r[3:7], 16); t = int(r[7:9], 16)
    if t: continue
    for i in range(n): mem[a + i] = int(r[9 + 2 * i:11 + 2 * i], 16)
assert min(mem) == 0xE330 and max(mem) < 0xF800, hex(max(mem))
d += bytes(mem.get(i, 0xFF) for i in range(0xE330, max(mem) + 1))
sym = {m.group(1): int(m.group(2), 16) for m in re.finditer(r'\s*[0-9A-F]+\s+(\w+)\s+([0-9A-F]{6})\s+R', open('build/installer.sym').read())}
assert d[0x7DFB:0x7DFE] == bytes([0x12, 0xE2, 0xA9])
d[0x7DFB:0x7DFE] = bytes([0x12, sym['inst_hook'] >> 8, sym['inst_hook'] & 0xFF])
open(dst, 'wb').write(d)
print('installer image end %#x, sha256 %s' % (len(d), hashlib.sha256(d).hexdigest()))
P
