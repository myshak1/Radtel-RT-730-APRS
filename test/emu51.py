"""Small 8051 interpreter for testing patched RT-730 firmware routines.
Firmware calls are intercepted with Python stubs (dict addr -> fn(cpu))."""

class Halt(Exception):
    pass

class CPU:
    def __init__(self, code):
        self.code = bytearray(code) + bytearray(0x10000 - len(code))
        self.iram = bytearray(256)
        self.sfr = bytearray(256)
        self.xram = bytearray(0x10000)
        self.pc = 0
        self.stubs = {}
        self.steps = 0
        self.sfr[0x81] = 0xC9            # SP
        self.timer = 0
        self.ticks_per_insn = 1

    # ---- registers / flags
    @property
    def A(self): return self.sfr[0xE0]
    @A.setter
    def A(self, v): self.sfr[0xE0] = v & 0xFF
    @property
    def B(self): return self.sfr[0xF0]
    @B.setter
    def B(self, v): self.sfr[0xF0] = v & 0xFF
    @property
    def PSW(self): return self.sfr[0xD0]
    @PSW.setter
    def PSW(self, v): self.sfr[0xD0] = v & 0xFF
    @property
    def C(self): return self.PSW >> 7
    @C.setter
    def C(self, v): self.PSW = (self.PSW & 0x7F) | (0x80 if v else 0)
    @property
    def SP(self): return self.sfr[0x81]
    @SP.setter
    def SP(self, v): self.sfr[0x81] = v & 0xFF
    @property
    def DPTR(self): return (self.sfr[0x83] << 8) | self.sfr[0x82]
    @DPTR.setter
    def DPTR(self, v):
        v &= 0xFFFF; self.sfr[0x83] = v >> 8; self.sfr[0x82] = v & 0xFF
    def rbase(self): return self.PSW & 0x18
    def R(self, n): return self.iram[self.rbase() + n]
    def setR(self, n, v): self.iram[self.rbase() + n] = v & 0xFF

    # ---- memory spaces
    def rd(self, a):
        if a < 0x80: return self.iram[a]
        if a in (0x8C, 0x8A):
            t = self.timer & 0xFFFF
            return (t >> 8) if a == 0x8C else (t & 0xFF)
        return self.sfr[a]
    def wr(self, a, v):
        v &= 0xFF
        if a < 0x80: self.iram[a] = v
        elif a in (0x8C, 0x8A):
            t = self.timer & 0xFFFF
            t = ((v << 8) | (t & 0xFF)) if a == 0x8C else ((t & 0xFF00) | v)
            self.timer = t
        else: self.sfr[a] = v
    def bitaddr(self, b):
        if b < 0x80: return 0x20 + (b >> 3), b & 7
        return b & 0xF8, b & 7
    def getbit(self, b):
        a, n = self.bitaddr(b)
        return (self.rd(a) >> n) & 1
    def setbit(self, b, v):
        a, n = self.bitaddr(b)
        x = self.rd(a)
        x = (x | (1 << n)) if v else (x & ~(1 << n))
        self.wr(a, x)
    def push(self, v):
        self.SP += 1; self.iram[self.SP] = v & 0xFF
    def pop(self):
        v = self.iram[self.SP]; self.SP -= 1; return v
    def gptr_read(self, r3, r2, r1, i=0):
        a = ((r2 << 8) | r1) + i
        if r3 == 0xFF: return self.code[a & 0xFFFF]
        if r3 == 0x01: return self.xram[a & 0xFFFF]
        return self.iram[a & 0xFF]
    def gstr(self, r3, r2, r1):
        s = bytearray(); i = 0
        while True:
            c = self.gptr_read(r3, r2, r1, i)
            if c == 0 or i > 64: break
            s.append(c); i += 1
        return s.decode('latin-1')

    def ret(self):
        hi = self.pop(); lo = self.pop(); self.pc = (hi << 8) | lo

    def call(self, target, ret_to):
        self.push(ret_to & 0xFF); self.push(ret_to >> 8); self.pc = target

    def addsub(self, x, carry_in, sub=False):
        a = self.A
        if not sub:
            r = a + x + carry_in
            ac = ((a & 0xF) + (x & 0xF) + carry_in) > 0xF
            ov = ((a ^ r) & (x ^ r) & 0x80) != 0
            c = r > 0xFF
        else:
            r = a - x - carry_in
            ac = ((a & 0xF) - (x & 0xF) - carry_in) < 0
            ov = ((a ^ x) & (a ^ r) & 0x80) != 0
            c = r < 0
        self.A = r
        p = self.PSW & ~(0x80 | 0x40 | 0x04)
        self.PSW = p | (0x80 if c else 0) | (0x40 if ac else 0) | (0x04 if ov else 0)

    def run(self, max_steps=20_000_000):
        while True:
            if self.pc in self.stubs:
                r = self.stubs[self.pc](self)
                if r != 'continue':
                    self.ret()
                    continue
            self.step()
            if self.steps > max_steps:
                raise RuntimeError('step limit at %04x' % self.pc)

    def step(self):
        c = self.code; pc = self.pc; op = c[pc]
        b1 = c[(pc + 1) & 0xFFFF]; b2 = c[(pc + 2) & 0xFFFF]
        self.steps += 1; self.timer = (self.timer + self.ticks_per_insn) & 0xFFFF
        rel = lambda o: o - 256 if o > 127 else o
        n = op & 7
        # --- AJMP/ACALL
        if op & 0x1F == 0x01:
            self.pc = ((pc + 2) & 0xF800) | ((op & 0xE0) << 3) | b1; return
        if op & 0x1F == 0x11:
            t = ((pc + 2) & 0xF800) | ((op & 0xE0) << 3) | b1
            self.call(t, pc + 2); return
        if op == 0x00: self.pc = pc + 1; return
        if op == 0x02: self.pc = (b1 << 8) | b2; return
        if op == 0x12: self.call((b1 << 8) | b2, pc + 3); return
        if op == 0x22 or op == 0x32: self.ret(); return
        if op == 0x80: self.pc = pc + 2 + rel(b1); return
        if op == 0x73: self.pc = (self.A + self.DPTR) & 0xFFFF; return
        # --- conditional jumps
        if op in (0x40, 0x50, 0x60, 0x70):
            cond = {0x40: self.C == 1, 0x50: self.C == 0, 0x60: self.A == 0, 0x70: self.A != 0}[op]
            self.pc = pc + 2 + (rel(b1) if cond else 0); return
        if op in (0x10, 0x20, 0x30):
            bit = self.getbit(b1)
            take = (bit == 1) if op in (0x10, 0x20) else (bit == 0)
            if op == 0x10 and bit: self.setbit(b1, 0)
            self.pc = pc + 3 + (rel(b2) if take else 0); return
        if op == 0xB4:
            v = b1; self.C = 1 if self.A < v else 0
            self.pc = pc + 3 + (rel(b2) if self.A != v else 0); return
        if op == 0xB5:
            v = self.rd(b1); self.C = 1 if self.A < v else 0
            self.pc = pc + 3 + (rel(b2) if self.A != v else 0); return
        if 0xB8 <= op <= 0xBF:
            r = self.R(op - 0xB8); self.C = 1 if r < b1 else 0
            self.pc = pc + 3 + (rel(b2) if r != b1 else 0); return
        if op in (0xB6, 0xB7):
            r = self.iram[self.R(op - 0xB6)]; self.C = 1 if r < b1 else 0
            self.pc = pc + 3 + (rel(b2) if r != b1 else 0); return
        if 0xD8 <= op <= 0xDF:
            r = (self.R(op - 0xD8) - 1) & 0xFF; self.setR(op - 0xD8, r)
            self.pc = pc + 2 + (rel(b1) if r else 0); return
        if op == 0xD5:
            v = (self.rd(b1) - 1) & 0xFF; self.wr(b1, v)
            self.pc = pc + 3 + (rel(b2) if v else 0); return
        # --- moves
        if op == 0x74: self.A = b1; self.pc = pc + 2; return
        if 0x78 <= op <= 0x7F: self.setR(op - 0x78, b1); self.pc = pc + 2; return
        if op == 0x75: self.wr(b1, b2); self.pc = pc + 3; return
        if op == 0x76 or op == 0x77: self.iram[self.R(op - 0x76)] = b1; self.pc = pc + 2; return
        if op == 0x85: self.wr(b2, self.rd(b1)); self.pc = pc + 3; return
        if op == 0x90: self.DPTR = (b1 << 8) | b2; self.pc = pc + 3; return
        if op == 0xE5: self.A = self.rd(b1); self.pc = pc + 2; return
        if op == 0xF5: self.wr(b1, self.A); self.pc = pc + 2; return
        if 0xE8 <= op <= 0xEF: self.A = self.R(op - 0xE8); self.pc = pc + 1; return
        if 0xF8 <= op <= 0xFF: self.setR(op - 0xF8, self.A); self.pc = pc + 1; return
        if op in (0xE6, 0xE7): self.A = self.iram[self.R(op - 0xE6)]; self.pc = pc + 1; return
        if op in (0xF6, 0xF7): self.iram[self.R(op - 0xF6)] = self.A; self.pc = pc + 1; return
        if 0xA8 <= op <= 0xAF: self.setR(op - 0xA8, self.rd(b1)); self.pc = pc + 2; return
        if 0x88 <= op <= 0x8F: self.wr(b1, self.R(op - 0x88)); self.pc = pc + 2; return
        if op in (0x86, 0x87): self.wr(b1, self.iram[self.R(op - 0x86)]); self.pc = pc + 2; return
        if op in (0xA6, 0xA7): self.iram[self.R(op - 0xA6)] = self.rd(b1); self.pc = pc + 2; return
        if op == 0xE0: self.A = self.xram[self.DPTR]; self.pc = pc + 1; return
        if op == 0xF0: self.xram[self.DPTR] = self.A; self.pc = pc + 1; return
        if op == 0x93: self.A = self.code[(self.A + self.DPTR) & 0xFFFF]; self.pc = pc + 1; return
        if op == 0x83: self.A = self.code[(self.A + pc + 1) & 0xFFFF]; self.pc = pc + 1; return
        if op == 0xA3: self.DPTR = self.DPTR + 1; self.pc = pc + 1; return
        if op == 0xC0: self.push(self.rd(b1)); self.pc = pc + 2; return
        if op == 0xD0: self.wr(b1, self.pop()); self.pc = pc + 2; return
        if 0xC8 <= op <= 0xCF:
            r = self.R(op - 0xC8); self.setR(op - 0xC8, self.A); self.A = r; self.pc = pc + 1; return
        if op == 0xC5:
            r = self.rd(b1); self.wr(b1, self.A); self.A = r; self.pc = pc + 2; return
        # --- arithmetic
        if op in (0x24, 0x25, 0x26, 0x27) or 0x28 <= op <= 0x2F or op in (0x34, 0x35, 0x36, 0x37) or 0x38 <= op <= 0x3F \
           or op in (0x94, 0x95, 0x96, 0x97) or 0x98 <= op <= 0x9F:
            base = op & 0xF0; lo = op & 0x0F; size = 1
            if lo == 4: x = b1; size = 2
            elif lo == 5: x = self.rd(b1); size = 2
            elif lo in (6, 7): x = self.iram[self.R(lo - 6)]
            else: x = self.R(lo - 8)
            if base == 0x20: self.addsub(x, 0)
            elif base == 0x30: self.addsub(x, self.C)
            else: self.addsub(x, self.C, sub=True)
            self.pc = pc + size; return
        if op == 0x04: self.A = self.A + 1; self.pc = pc + 1; return
        if op == 0x14: self.A = self.A - 1; self.pc = pc + 1; return
        if 0x08 <= op <= 0x0F: self.setR(op - 0x08, self.R(op - 0x08) + 1); self.pc = pc + 1; return
        if 0x18 <= op <= 0x1F: self.setR(op - 0x18, self.R(op - 0x18) - 1); self.pc = pc + 1; return
        if op in (0x06, 0x07): r = self.R(op - 0x06); self.iram[r] = (self.iram[r] + 1) & 0xFF; self.pc = pc + 1; return
        if op in (0x16, 0x17): r = self.R(op - 0x16); self.iram[r] = (self.iram[r] - 1) & 0xFF; self.pc = pc + 1; return
        if op == 0x05: self.wr(b1, self.rd(b1) + 1); self.pc = pc + 2; return
        if op == 0x15: self.wr(b1, self.rd(b1) - 1); self.pc = pc + 2; return
        if op == 0xD4:   # DA A
            a = self.A; c = self.C
            if (a & 0x0F) > 9 or (self.PSW & 0x40):
                a += 6
                if a > 0xFF: c = 1
                a &= 0x1FF
            if (a >> 4) > 9 or c:
                a += 0x60
                if a > 0xFF: c = 1
            self.A = a & 0xFF; self.C = c; self.pc = pc + 1; return
        if op == 0xA4:
            r = self.A * self.B; self.A = r & 0xFF; self.B = r >> 8
            self.C = 0; self.PSW = (self.PSW & ~0x04) | (0x04 if r > 255 else 0); self.pc = pc + 1; return
        if op == 0x84:
            a, b = self.A, self.B; self.C = 0
            if b: self.A, self.B = a // b, a % b
            self.pc = pc + 1; return
        # --- logic
        if op in (0x54, 0x55) or 0x58 <= op <= 0x5F or op in (0x44, 0x45) or 0x48 <= op <= 0x4F or op in (0x64, 0x65) or 0x68 <= op <= 0x6F:
            lo = op & 0x0F; base = op & 0xF0; size = 1
            if lo == 4: x = b1; size = 2
            elif lo == 5: x = self.rd(b1); size = 2
            else: x = self.R(lo - 8)
            if base == 0x50: self.A = self.A & x
            elif base == 0x40: self.A = self.A | x
            else: self.A = self.A ^ x
            self.pc = pc + size; return
        if op in (0x52, 0x42, 0x62):
            v = self.rd(b1); v = {0x52: v & self.A, 0x42: v | self.A, 0x62: v ^ self.A}[op]
            self.wr(b1, v); self.pc = pc + 2; return
        if op in (0x53, 0x43, 0x63):
            v = self.rd(b1); v = {0x53: v & b2, 0x43: v | b2, 0x63: v ^ b2}[op]
            self.wr(b1, v); self.pc = pc + 3; return
        if op == 0xE4: self.A = 0; self.pc = pc + 1; return
        if op == 0xF4: self.A = ~self.A; self.pc = pc + 1; return
        if op == 0x23: a = self.A; self.A = ((a << 1) | (a >> 7)); self.pc = pc + 1; return
        if op == 0x03: a = self.A; self.A = ((a >> 1) | (a << 7)); self.pc = pc + 1; return
        if op == 0x33: a = self.A; c = self.C; self.C = a >> 7; self.A = (a << 1) | c; self.pc = pc + 1; return
        if op == 0x13: a = self.A; c = self.C; self.C = a & 1; self.A = (a >> 1) | (c << 7); self.pc = pc + 1; return
        if op == 0xC4: a = self.A; self.A = ((a << 4) | (a >> 4)); self.pc = pc + 1; return
        # --- bit ops
        if op == 0xC3: self.C = 0; self.pc = pc + 1; return
        if op == 0xD3: self.C = 1; self.pc = pc + 1; return
        if op == 0xB3: self.C = 1 - self.C; self.pc = pc + 1; return
        if op == 0xC2: self.setbit(b1, 0); self.pc = pc + 2; return
        if op == 0xD2: self.setbit(b1, 1); self.pc = pc + 2; return
        if op == 0xB2: self.setbit(b1, 1 - self.getbit(b1)); self.pc = pc + 2; return
        if op == 0xA2: self.C = self.getbit(b1); self.pc = pc + 2; return
        if op == 0x92: self.setbit(b1, self.C); self.pc = pc + 2; return
        if op == 0x82: self.C = self.C & self.getbit(b1); self.pc = pc + 2; return
        if op == 0x72: self.C = self.C | self.getbit(b1); self.pc = pc + 2; return
        raise NotImplementedError('opcode %02x at %04x' % (op, pc))
