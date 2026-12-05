# Build AX.25 UI frame -> stuffed, NRZI tone bitstream (1 = 1200 Hz mark, 0 = 2200 Hz space)
def addr(call, last=False, cmd=None):
    c, _, s = call.partition('-'); s = int(s or 0)
    b = bytes((ord(ch) << 1) for ch in c.upper().ljust(6))
    ssid = 0x60 | (s << 1)
    if cmd: ssid |= 0x80
    if last: ssid |= 0x01
    return b + bytes([ssid])

def crc16_x25(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8408 if crc & 1 else crc >> 1
    return crc ^ 0xFFFF

def frame(src, dst, path, info):
    a = addr(dst, cmd=True) + addr(src, last=not path)
    for i, p in enumerate(path):
        a += addr(p, last=(i == len(path) - 1))
    body = a + b'\x03\xf0' + info.encode('ascii')
    fcs = crc16_x25(body)
    return body + bytes([fcs & 0xff, fcs >> 8])

def tone_bits(fr, pre_flags=40, post_flags=3):
    raw = []
    flag = [0, 1, 1, 1, 1, 1, 1, 0]           # 0x7E LSB first
    raw += flag * pre_flags
    ones = 0
    for byte in fr:
        for i in range(8):
            b = (byte >> i) & 1
            raw.append(b)
            if b:
                ones += 1
                if ones == 5: raw.append(0); ones = 0
            else:
                ones = 0
    raw += flag * post_flags
    # NRZI: 0 -> toggle, 1 -> keep. Start in mark (1200).
    state = 1; tones = []
    for b in raw:
        if b == 0: state ^= 1
        tones.append(state)
    while len(tones) % 8: tones.append(tones[-1])   # pad (steady tone after last flag)
    packed = bytes(int(''.join(map(str, tones[i:i+8])), 2) for i in range(0, len(tones), 8))
    return tones, packed

if __name__ == '__main__':
    import sys
    fr = frame('SP2KMO-7', 'APZ730', ['WIDE1-1', 'WIDE2-1'], '!5415.30N/01837.92E[RT-730 APRS test')
    tones, packed = tone_bits(fr)
    print('frame', len(fr), 'bytes:', fr.hex())
    print('tone bits', len(tones), 'packed bytes', len(packed), 'airtime %.3f s' % (len(tones) / 1200))
