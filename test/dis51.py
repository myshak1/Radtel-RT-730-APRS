"""Minimal 8051 disassembler: dis(code, start, end) -> list of (addr, bytes, text)."""
import sys

def _tbl():
    t = {}
    rn = ['R%d' % i for i in range(8)]
    def ent(op, mn, fmt, ln): t[op] = (mn, fmt, ln)
    ent(0x00,'NOP','',1); ent(0x02,'LJMP','a16',3); ent(0x03,'RR','A',1); ent(0x04,'INC','A',1)
    ent(0x05,'INC','d',2); ent(0x06,'INC','@R0',1); ent(0x07,'INC','@R1',1)
    for i in range(8):
        ent(0x08+i,'INC',rn[i],1); ent(0x18+i,'DEC',rn[i],1)
        ent(0x28+i,'ADD','A,'+rn[i],1); ent(0x38+i,'ADDC','A,'+rn[i],1)
        ent(0x48+i,'ORL','A,'+rn[i],1); ent(0x58+i,'ANL','A,'+rn[i],1)
        ent(0x68+i,'XRL','A,'+rn[i],1); ent(0x78+i,'MOV',rn[i]+',#i',2)
        ent(0x88+i,'MOV','d,'+rn[i],2); ent(0x98+i,'SUBB','A,'+rn[i],1)
        ent(0xA8+i,'MOV',rn[i]+',d',2); ent(0xB8+i,'CJNE',rn[i]+',#i,r',3)
        ent(0xC8+i,'XCH','A,'+rn[i],1); ent(0xD8+i,'DJNZ',rn[i]+',r',2)
        ent(0xE8+i,'MOV','A,'+rn[i],1); ent(0xF8+i,'MOV',rn[i]+',A',1)
    for k in range(8):
        ent(0x01+k*0x20,'AJMP','a11',2); ent(0x11+k*0x20,'ACALL','a11',2)
    ent(0x10,'JBC','b,r',3); ent(0x12,'LCALL','a16',3); ent(0x13,'RRC','A',1); ent(0x14,'DEC','A',1)
    ent(0x15,'DEC','d',2); ent(0x16,'DEC','@R0',1); ent(0x17,'DEC','@R1',1)
    ent(0x20,'JB','b,r',3); ent(0x22,'RET','',1); ent(0x23,'RL','A',1); ent(0x24,'ADD','A,#i',2)
    ent(0x25,'ADD','A,d',2); ent(0x26,'ADD','A,@R0',1); ent(0x27,'ADD','A,@R1',1)
    ent(0x30,'JNB','b,r',3); ent(0x32,'RETI','',1); ent(0x33,'RLC','A',1); ent(0x34,'ADDC','A,#i',2)
    ent(0x35,'ADDC','A,d',2); ent(0x36,'ADDC','A,@R0',1); ent(0x37,'ADDC','A,@R1',1)
    ent(0x40,'JC','r',2); ent(0x42,'ORL','d,A',2); ent(0x43,'ORL','d,#i',3); ent(0x44,'ORL','A,#i',2)
    ent(0x45,'ORL','A,d',2); ent(0x46,'ORL','A,@R0',1); ent(0x47,'ORL','A,@R1',1)
    ent(0x50,'JNC','r',2); ent(0x52,'ANL','d,A',2); ent(0x53,'ANL','d,#i',3); ent(0x54,'ANL','A,#i',2)
    ent(0x55,'ANL','A,d',2); ent(0x56,'ANL','A,@R0',1); ent(0x57,'ANL','A,@R1',1)
    ent(0x60,'JZ','r',2); ent(0x62,'XRL','d,A',2); ent(0x63,'XRL','d,#i',3); ent(0x64,'XRL','A,#i',2)
    ent(0x65,'XRL','A,d',2); ent(0x66,'XRL','A,@R0',1); ent(0x67,'XRL','A,@R1',1)
    ent(0x70,'JNZ','r',2); ent(0x72,'ORL','C,b',2); ent(0x73,'JMP','@A+DPTR',1); ent(0x74,'MOV','A,#i',2)
    ent(0x75,'MOV','d,#i',3); ent(0x76,'MOV','@R0,#i',2); ent(0x77,'MOV','@R1,#i',2)
    ent(0x80,'SJMP','r',2); ent(0x82,'ANL','C,b',2); ent(0x83,'MOVC','A,@A+PC',1); ent(0x84,'DIV','AB',1)
    ent(0x85,'MOV','d,d',3); ent(0x86,'MOV','d,@R0',2); ent(0x87,'MOV','d,@R1',2)
    ent(0x90,'MOV','DPTR,#i16',3); ent(0x92,'MOV','b,C',2); ent(0x93,'MOVC','A,@A+DPTR',1)
    ent(0x94,'SUBB','A,#i',2); ent(0x95,'SUBB','A,d',2); ent(0x96,'SUBB','A,@R0',1); ent(0x97,'SUBB','A,@R1',1)
    ent(0xA0,'ORL','C,/b',2); ent(0xA2,'MOV','C,b',2); ent(0xA3,'INC','DPTR',1); ent(0xA4,'MUL','AB',1)
    ent(0xA6,'MOV','@R0,d',2); ent(0xA7,'MOV','@R1,d',2)
    ent(0xB0,'ANL','C,/b',2); ent(0xB2,'CPL','b',2); ent(0xB3,'CPL','C',1); ent(0xB4,'CJNE','A,#i,r',3)
    ent(0xB5,'CJNE','A,d,r',3); ent(0xB6,'CJNE','@R0,#i,r',3); ent(0xB7,'CJNE','@R1,#i,r',3)
    ent(0xC0,'PUSH','d',2); ent(0xC2,'CLR','b',2); ent(0xC3,'CLR','C',1); ent(0xC4,'SWAP','A',1)
    ent(0xC5,'XCH','A,d',2); ent(0xC6,'XCH','A,@R0',1); ent(0xC7,'XCH','A,@R1',1)
    ent(0xD0,'POP','d',2); ent(0xD2,'SETB','b',2); ent(0xD3,'SETB','C',1); ent(0xD4,'DA','A',1)
    ent(0xD5,'DJNZ','d,r',3); ent(0xD6,'XCHD','A,@R0',1); ent(0xD7,'XCHD','A,@R1',1)
    ent(0xE0,'MOVX','A,@DPTR',1); ent(0xE2,'MOVX','A,@R0',1); ent(0xE3,'MOVX','A,@R1',1); ent(0xE4,'CLR','A',1)
    ent(0xE5,'MOV','A,d',2); ent(0xE6,'MOV','A,@R0',1); ent(0xE7,'MOV','A,@R1',1)
    ent(0xF0,'MOVX','@DPTR,A',1); ent(0xF2,'MOVX','@R0,A',1); ent(0xF3,'MOVX','@R1,A',1); ent(0xF4,'CPL','A',1)
    ent(0xF5,'MOV','d,A',2); ent(0xF6,'MOV','@R0,A',1); ent(0xF7,'MOV','@R1,A',1)
    ent(0xA5,'DB','',1)
    return t
T = _tbl()

def bitname(b):
    if b < 0x80: return '%02X.%d' % (0x20 + b // 8, b % 8)
    return '%02X.%d' % (b & 0xF8, b & 7)

def dis1(code, pc):
    op = code[pc]
    mn, fmt, ln = T[op]
    ops = list(code[pc+1:pc+ln])
    out = []
    k = 0
    if op == 0x85:  # mov dst,src encoded src,dst
        return ln, 'MOV 0x%02X,0x%02X' % (ops[1], ops[0])
    for part in fmt.split(','):
        if part == 'a16': out.append('0x%04X' % (ops[k] << 8 | ops[k+1])); k += 2
        elif part == 'a11': out.append('0x%04X' % (((pc + 2) & 0xF800) | ((op >> 5) << 8) | ops[k])); k += 1
        elif part == 'd': out.append('0x%02X' % ops[k]); k += 1
        elif part in ('#i',): out.append('#0x%02X' % ops[k]); k += 1
        elif part == '#i16': out.append('#0x%04X' % (ops[k] << 8 | ops[k+1])); k += 2
        elif part in ('b', '/b'): out.append(('/' if part[0] == '/' else '') + bitname(ops[k])); k += 1
        elif part == 'r':
            rel = ops[k]; rel = rel - 256 if rel > 127 else rel; k += 1
            out.append('0x%04X' % ((pc + ln + rel) & 0xFFFF))
        elif part.startswith(('R','@','A','C','D')) and part not in ('d',):
            # register-ish literal with embedded tokens
            if '#i' in part:
                out.append(part.replace('#i', '#0x%02X' % ops[k])); k += 1
            elif part.endswith(',d'):
                out.append(part.replace(',d', ',0x%02X' % ops[k])); k += 1
            else:
                out.append(part)
        elif part == '': pass
        else: out.append(part)
    return ln, (mn + ' ' + ','.join(out)).strip()

def dis(code, start, end):
    pc = start; res = []
    while pc < end:
        ln, txt = dis1(code, pc)
        res.append((pc, code[pc:pc+ln].hex(), txt)); pc += ln
    return res

if __name__ == '__main__':
    code = open(sys.argv[1], 'rb').read()
    s = int(sys.argv[2], 16); e = int(sys.argv[3], 16)
    for a, h, t in dis(code, s, e):
        print('%04X  %-8s %s' % (a, h, t))
