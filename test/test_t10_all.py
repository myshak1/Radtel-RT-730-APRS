import sys
exec(open('test_t10.py').read().split("m.texts.clear(); m.call(0xDA09); show('enter menu')")[0])
m.texts.clear(); m.call(0xDA09)
cats = {0:[3,4,6,7,42,19,20,8,29,14,40,15],1:[9,10,17,0,37,38,39,41],2:[21,22,31,32,16],3:[5,18,26,27,28,30],4:[1,23,24],5:[33,34,35,36,25],8:[2,13]}
bad = []
for cat, items in cats.items():
    for i, k in enumerate(items):
        c.xram[0x0D00] = 2; c.xram[0x0D01] = cat; c.xram[0x0D02] = i; c.xram[0x0D03] = 0
        m.key(0x0C)
        ed = bool(c.iram[0x25] & 2); idx = c.xram[0x0C20]
        m.key(0x0E)
        ours = any(t[1] == 19 and t[0] == 4 for t in m.texts)
        ok = (not (c.iram[0x25] & 2)) and (c.iram[0x26] & 0x10) and c.xram[0x0D00] == 2 and ours
        print('cat %d item %2d: editor %-5s idx %2d -> after EXIT ours=%s state=%d 26.4=%d' % (cat, k, ed, idx, ours, c.xram[0x0D00], bool(c.iram[0x26]&0x10)))
        if not ok:
            bad.append(k)
            c.iram[0x26] |= 0x10; c.iram[0x25] &= ~2
print('problems:', bad)
