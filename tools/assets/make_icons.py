"""RT-730 menu icons: 32x32, 16 colours each (4 bpp + palette), original designs.
Writes icons.bin (8 x [palette 16 x RGB565 LE? no: big endian hi,lo] + 512 B indices) and previews."""
import math, struct
from PIL import Image, ImageDraw, ImageFont

S = 8                      # supersampling
N = 32
CATS = [
    ('Radio / TX',  (30, 100, 200)),
    ('Tones/codes', (122, 63, 176)),
    ('Channels',    (30, 140, 90)),
    ('Audio / VOX', (210, 105, 30)),
    ('Display',     (42, 138, 176)),
    ('Keys / lock', (95, 94, 90)),
    ('APRS',        (192, 48, 47)),
    ('FM Radio',    (0, 128, 128)),
    ('System',      (60, 70, 80)),
]
W = (255, 255, 255)

def base(col):
    im = Image.new('RGB', (N * S, N * S), (0, 0, 0))
    d = ImageDraw.Draw(im)
    r = 7 * S
    d.rounded_rectangle([S, S, (N - 1) * S - 1, (N - 1) * S - 1], radius=r, fill=col)
    # lighter top half for a little depth (two flat tones)
    top = tuple(min(255, int(c * 1.18 + 18)) for c in col)
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([S, S, (N - 1) * S - 1, (N - 1) * S - 1], radius=r, fill=255)
    band = Image.new('RGB', im.size, top)
    bm = Image.new('L', im.size, 0)
    ImageDraw.Draw(bm).rectangle([0, 0, N * S, 13 * S], fill=255)
    from PIL import ImageChops
    im.paste(band, (0, 0), ImageChops.multiply(mask, bm))
    return im, ImageDraw.Draw(im)

def P(x, y): return (x * S, y * S)
def box(x0, y0, x1, y1): return [x0 * S, y0 * S, x1 * S, y1 * S]
LW = int(2.2 * S)

def ic_radio(d):
    d.rounded_rectangle(box(11, 12, 21, 27), radius=2 * S, fill=W)
    d.rectangle(box(18, 5, 19.6, 12), fill=W)                       # antenna
    d.rectangle(box(13, 14, 19, 18), fill=(30, 100, 200))           # display
    for i, (x, y) in enumerate([(13.5, 20.5), (16, 20.5), (18.5, 20.5), (13.5, 23), (16, 23), (18.5, 23)]):
        d.ellipse(box(x - .8, y - .8, x + .8, y + .8), fill=(30, 100, 200))
    for k, rr in enumerate((4, 7)):                                  # waves
        d.arc(box(19 - rr, 6 - rr, 19 + rr, 6 + rr), 300, 30, fill=W, width=int(1.6 * S))

def ic_tones(d):
    pts = [P(5 + i * 0.25, 13 - 6 * math.sin((i * 0.25) / 22 * 2 * math.pi * 1.5)) for i in range(0, 89)]
    d.line(pts, fill=W, width=LW, joint='curve')
    f = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 9 * S)
    d.text(P(16, 25), 'CT', font=f, fill=W, anchor='mm')

def ic_channels(d):
    for k, y in enumerate((9, 16, 23)):
        d.rounded_rectangle(box(6, y - 2.4, 10.8, y + 2.4), radius=S, fill=W)
        d.rounded_rectangle(box(13, y - 1.3, 26, y + 1.3), radius=S, fill=W)

def ic_audio(d):
    d.polygon([P(6, 13), P(10, 13), P(16, 7.5), P(16, 24.5), P(10, 19), P(6, 19)], fill=W)
    for rr in (4.5, 8.5):
        d.arc(box(15 - rr, 16 - rr, 15 + rr, 16 + rr), 300, 60, fill=W, width=int(2 * S))

def ic_display(d):
    cx, cy = 16, 16
    d.ellipse(box(cx - 5, cy - 5, cx + 5, cy + 5), fill=W)
    for k in range(8):
        a = k * math.pi / 4
        d.line([P(cx + 7.5 * math.cos(a), cy + 7.5 * math.sin(a)), P(cx + 10.5 * math.cos(a), cy + 10.5 * math.sin(a))],
               fill=W, width=int(2 * S))

def ic_keys(d):
    for r in range(3):
        for c in range(3):
            x, y = 8 + c * 6, 8 + r * 6
            d.rounded_rectangle(box(x - 2.3, y - 2.3, x + 2.3, y + 2.3), radius=S, fill=W)
    d.rounded_rectangle(box(20.5, 19, 27, 25.5), radius=S, fill=W)     # small lock
    d.arc(box(21.6, 15.5, 25.9, 21.5), 180, 360, fill=W, width=int(1.4 * S))
    d.rectangle(box(22.6, 21, 24.9, 23.6), fill=(95, 94, 90))

def ic_aprs(d):
    d.ellipse(box(9, 6, 23, 20), fill=W)
    d.polygon([P(10, 16), P(22, 16), P(16, 27)], fill=W)
    d.ellipse(box(13, 9.5, 19, 15.5), fill=(192, 48, 47))

def ic_fm(d):
    T = (0, 128, 128)
    d.line([P(20, 12), P(26, 4)], fill=W, width=int(1.5 * S))            # telescopic antenna
    d.ellipse(box(25, 3, 27.6, 5.6), fill=W)
    d.rounded_rectangle(box(5, 11, 27, 26), radius=2.5 * S, fill=W)     # body
    d.ellipse(box(7.5, 14, 17.5, 24), fill=T)                           # speaker
    d.ellipse(box(10, 16.5, 15, 21.5), fill=W)
    d.ellipse(box(11.6, 18.1, 13.4, 19.9), fill=T)
    d.rectangle(box(19, 14, 25, 18), fill=T)                            # tuning scale
    d.rectangle(box(21.4, 14, 22.4, 18), fill=W)
    for k in range(2):                                                  # buttons
        d.ellipse(box(19.3 + k * 3.6, 20.5, 21.7 + k * 3.6, 22.9), fill=T)

def ic_system(d):
    cx, cy = 16, 16
    pts = []
    for k in range(16):
        a = k * 2 * math.pi / 16
        rr = 10.5 if (k % 2 == 0) else 8
        pts.append(P(cx + rr * math.cos(a), cy + rr * math.sin(a)))
    teeth = []
    for k in range(8):
        a0 = (k * 2 * math.pi / 8) - 0.2
        a1 = (k * 2 * math.pi / 8) + 0.2
        teeth += [P(cx + 7.5 * math.cos(a0), cy + 7.5 * math.sin(a0)), P(cx + 10.8 * math.cos(a0 + .05), cy + 10.8 * math.sin(a0 + .05)),
                  P(cx + 10.8 * math.cos(a1 - .05), cy + 10.8 * math.sin(a1 - .05)), P(cx + 7.5 * math.cos(a1), cy + 7.5 * math.sin(a1))]
    d.ellipse(box(cx - 8, cy - 8, cx + 8, cy + 8), fill=W)
    for k in range(8):
        d.polygon(teeth[4 * k:4 * k + 4], fill=W)
    d.ellipse(box(cx - 3.5, cy - 3.5, cx + 3.5, cy + 3.5), fill=(60, 70, 80))

GLYPHS = [ic_radio, ic_tones, ic_channels, ic_audio, ic_display, ic_keys, ic_aprs, ic_fm, ic_system]

def rgb565(c):
    r, g, b = c[:3]
    return ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)

def build():
    icons = []
    for (name, col), g in zip(CATS, GLYPHS):
        im, d = base(col)
        g(d)
        small = im.resize((N, N), Image.LANCZOS)
        q = small.quantize(colors=16, method=Image.MEDIANCUT, dither=Image.NONE)
        pal = q.getpalette()[:48]
        pal += [0] * (48 - len(pal))
        idx = list(q.getdata())
        # make sure pure black (corners) is in the palette as is
        icons.append((name, [tuple(pal[i * 3:i * 3 + 3]) for i in range(16)], idx))
    return icons

def pack(icons):
    out = bytearray()
    for name, pal, idx in icons:
        for c in pal:
            v = rgb565(c); out += bytes([v >> 8, v & 0xFF])
        for i in range(0, N * N, 2):
            out.append((idx[i] << 4) | idx[i + 1])
    return out

def render_icon(pal, idx):
    im = Image.new('RGB', (N, N))
    im.putdata([pal[i] for i in idx])
    return im

if __name__ == '__main__':
    icons = build()
    data = pack(icons)
    open('icons.bin', 'wb').write(data)
    print('icons.bin', len(data), 'bytes')
    # sheet
    sheet = Image.new('RGB', (len(icons) * 40, 40), (0, 0, 0))
    for k, (name, pal, idx) in enumerate(icons):
        sheet.paste(render_icon(pal, idx), (k * 40 + 4, 4))
    sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save('icons_sheet.png')
    # screen mock 160x128 (exact pixels), selected = 0
    f = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf', 13)
    for sel in (0, 6):
        scr = Image.new('RGB', (160, 128), (0, 0, 0))
        d = ImageDraw.Draw(scr)
        d.rectangle([0, 0, 159, 17], fill=(40, 60, 140))           # factory status bar (approx.)
        for k, (name, pal, idx) in enumerate(icons):
            cx, cy = (k % 4) * 40, 20 + (k // 4) * 40
            scr.paste(render_icon(pal, idx), (cx + 4, cy + 4))
            if k == sel:
                d.rectangle([cx + 1, cy + 1, cx + 38, cy + 38], outline=(255, 224, 0), width=2)
        d.text((80, 116), icons[sel][0], font=f, fill=(255, 224, 0), anchor='mm')
        scr.resize((640, 512), Image.NEAREST).save('menu_preview_%d.png' % sel)
