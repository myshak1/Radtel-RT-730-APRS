"""Build the RT-730 asset pack (written to SPI flash at 0x1F0000 by the installer).
Layout: 0x000 "RT730PK1", ver, nicons, total(BE16), sum16(BE16) of 0x010..total, 2 x 0
        0x010 5x7 font (95 chars x 5 bytes, column-major, bit0 = top)
        0x200 icons: 9 x (16 x RGB565 big endian palette + 32x32 x 4 bpp, high nibble first)"""
import os, sys, struct
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_icons

def build(font_path):
    font = open(font_path, 'rb').read()
    assert len(font) == 475
    icons = make_icons.pack(make_icons.build())
    assert len(icons) == 9 * 544
    body = bytearray(0x200 - 0x10)
    body[:len(font)] = font
    body += icons
    total = 0x10 + len(body)
    s = sum(body) & 0xFFFF
    hdr = b'RT730PK1' + bytes([2, 9]) + struct.pack('>HH', total, s) + b'\0\0'
    assert len(hdr) == 16
    return hdr + body

if __name__ == '__main__':
    pk = build(sys.argv[1])
    open(sys.argv[2], 'wb').write(pk)
    print('pack', len(pk), 'bytes')
