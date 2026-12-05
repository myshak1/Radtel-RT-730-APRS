; =====================================================================
;  RT-730 (FW 250731) APRS add-on by SP2KMO -- code placed after original image
;  sdas8051 syntax. Bank 0 registers. Direct addresses used for SFRs.
; =====================================================================
        .module aprs
        .area   APRS (ABS,CODE)
        .org    0xE330

; ---- firmware entry points -------------------------------------------
BK_WRITE  = 0xDB5E      ; R7=reg R5=hi R3=lo
TONE_ON   = 0xD07A      ; tone path + TX link (needs bit 0x2C.4)
WDT       = 0xE295
KEYSCAN   = 0x58E7      ; updates XDATA 0x0C25 (raw key, 0 = none)
DRAWSTR   = 0xDD03      ; R5=x, 0x56=y, 0x57:58 fg, 0x59:5A bg, R3:R2:R1 str
FILL      = 0x000E      ; R7=x0 R5=y0 R3=h, 0x55:0x56 color, to x=159
EE_WRITE  = 0xCD7E      ; R7:R5 addr, R3 len, 0x3C/3D/3E src gptr
EE_READ   = 0xC686      ; R7:R5 addr, R3 len, 0x53/54/55 dst gptr
BEEP      = 0xE302
MENU_EXIT = 0xE148
ENTER_ED  = 0xC8E0      ; original "enter edit" for menu items
VAL_POS   = 0x4097      ; sets y/colors for menu value line (R3:R2:R1 given)
VAL_DRAW  = 0x2D55      ; r5=5, draw, next line, continue menu draw

; ---- SFR / bits --------------------------------------------------------
PSW = 0xD0
ACC = 0xE0
B   = 0xF0
DPL = 0x82
DPH = 0x83
IE  = 0xA8
TH0 = 0x8C
TL0 = 0x8A
EA_ = 0xAF
TR0_ = 0x8C
F0_ = 0xD5
KEYDONE = 0x2D          ; bit 0x25.5 "key handled"

; ---- XDATA --------------------------------------------------------------
KEY     = 0x0C25
MENUIDX = 0x0C20
CFG     = 0x0E00        ; 27 bytes config
LINE    = 0x0E20        ; 16 byte line buffer
LASTK   = 0x0E30
CURS    = 0x0E31
FLEN    = 0x0E32
NTB     = 0x0E33
CHBUF   = 0x0E34        ; char, 0
FRAME   = 0x0E40        ; up to 64 bytes
TONES   = 0x0E80        ; up to 128 bytes
CFGLEN  = 27
EEADR_H = 0x1F
EEADR_L = 0x80
APRS_IDX = 11
APRS_RX_IDX = 12
NSLOTS  = 23

BIT_COUNTS = 3333
F1200_H = 0x30
F1200_L = 0x65
F2200_H = 0x58
F2200_L = 0xBA

; =====================================================================
;  1) TX hook: replaces "lcall 0xD07A" at 0x6F3C (TONE path)
; =====================================================================
aprs_tx:
        push    PSW
        push    0x00
        push    0x01
        push    0x02
        push    0x03
        push    0x04
        push    0x05
        push    0x06
        push    DPL
        push    DPH
        push    IE
        push    B
        lcall   cfg_check
        lcall   build_frame
        lcall   build_tones
        lcall   TONE_ON
        clr     EA_
        setb    TR0_
        mov     r5, #F1200_H
        mov     r3, #F1200_L
        mov     r7, #0x71
        lcall   BK_WRITE
        setb    F0_
rd0:    mov     a, TH0
        mov     r0, TL0
        cjne    a, TH0, rd0
        mov     r1, a
        mov     dptr, #NTB
        movx    a, @dptr
        mov     r4, a
        mov     dptr, #TONES
p_byte: movx    a, @dptr
        inc     dptr
        mov     r2, a
        mov     r6, #8
p_bit:  mov     a, r0
        add     a, #<BIT_COUNTS
        mov     r0, a
        mov     a, r1
        addc    a, #>BIT_COUNTS
        mov     r1, a
p_wait: lcall   WDT
p_rt:   mov     a, TH0
        mov     r7, TL0
        cjne    a, TH0, p_rt
        xch     a, r7
        clr     c
        subb    a, r0
        mov     a, r7
        subb    a, r1
        jb      0xE7, p_wait
        mov     a, r2
        rlc     a
        mov     r2, a
        jc      p_hi
        jnb     F0_, p_next
        clr     F0_
        mov     r5, #F2200_H
        mov     r3, #F2200_L
        sjmp    p_set
p_hi:   jb      F0_, p_next
        setb    F0_
        mov     r5, #F1200_H
        mov     r3, #F1200_L
p_set:  mov     r7, #0x71
        push    DPL
        push    DPH
        lcall   BK_WRITE
        pop     DPH
        pop     DPL
p_next: djnz    r6, p_bit
        djnz    r4, p_byte
        clr     a
        mov     r5, a
        mov     r3, a
        mov     r7, #0x70
        lcall   BK_WRITE            ; tone off
        lcall   aprs_config         ; FSK RX back on
        pop     B
        pop     IE
        pop     DPH
        pop     DPL
        pop     0x06
        pop     0x05
        pop     0x04
        pop     0x03
        pop     0x02
        pop     0x01
        pop     0x00
        pop     PSW
        ret

; =====================================================================
;  ee_load: EEPROM 0x1F80 -> CFG; defaults if magic/version wrong
; =====================================================================
ee_load:
        mov     0x53, #0x01
        mov     0x54, #>CFG
        mov     0x55, #<CFG
        mov     r7, #EEADR_H
        mov     r5, #EEADR_L
        mov     r3, #CFGLEN
        lcall   EE_READ
cfg_check:
        mov     dptr, #CFG
        movx    a, @dptr
        cjne    a, #'A, lc_def
        inc     dptr
        movx    a, @dptr
        cjne    a, #1, lc_def
        ret
lc_def: mov     r7, #0
lc_cp:  mov     dptr, #cfg_default
        mov     a, r7
        movc    a, @a+dptr
        mov     dptr, #CFG
        xch     a, r7
        add     a, dpl
        mov     dpl, a
        xch     a, r7
        movx    @dptr, a
        inc     r7
        cjne    r7, #CFGLEN, lc_cp
        ret

; ---- helpers: XDATA page 0x0E access by low byte in A ------------------
; xget: A = XDATA[0x0E00 + A]
xget:   mov     dpl, a
        mov     dph, #0x0E
        movx    a, @dptr
        ret
; fput: FRAME[r6++] = A
fput:   push    ACC
        mov     a, #<FRAME
        add     a, r6
        mov     dpl, a
        mov     dph, #0x0E
        pop     ACC
        movx    @dptr, a
        inc     r6
        ret

; =====================================================================
;  build_frame: AX.25 UI frame in FRAME, length in FLEN (incl. FCS)
; =====================================================================
build_frame:
        mov     r6, #0
        ; destination + (no source yet)
        mov     r5, #0
bf_d:   mov     dptr, #ax_dest
        mov     a, r5
        movc    a, @a+dptr
        lcall   fput
        inc     r5
        cjne    r5, #7, bf_d
        ; source callsign (CFG+2..7) shifted left
        mov     r5, #2
bf_s:   mov     a, r5
        lcall   xget
        rl      a
        anl     a, #0xFE
        lcall   fput
        inc     r5
        cjne    r5, #8, bf_s
        ; SSID from two ASCII digits CFG+8,9
        mov     a, #8
        lcall   xget
        clr     c
        subb    a, #'0
        mov     b, #10
        mul     ab
        mov     r5, a
        mov     a, #9
        lcall   xget
        clr     c
        subb    a, #'0
        add     a, r5
        cjne    a, #16, bf_c
bf_c:   jc      bf_ok
        mov     a, #15
bf_ok:  rl      a
        orl     a, #0x60
        lcall   fput
        ; path + control + PID
        mov     r5, #0
bf_p:   mov     dptr, #ax_path
        mov     a, r5
        movc    a, @a+dptr
        lcall   fput
        inc     r5
        cjne    r5, #16, bf_p
        ; info: '!' lat '/' lon '[' comment
        mov     a, #'!
        lcall   fput
        mov     r5, #10
bf_la:  mov     a, r5
        lcall   xget
        lcall   fput
        inc     r5
        cjne    r5, #18, bf_la
        mov     a, #'/
        lcall   fput
bf_lo:  mov     a, r5
        lcall   xget
        lcall   fput
        inc     r5
        cjne    r5, #27, bf_lo
        mov     r5, #0
bf_cm:  mov     dptr, #ax_comment
        mov     a, r5
        movc    a, @a+dptr
        jz      bf_fcs
        lcall   fput
        inc     r5
        sjmp    bf_cm
bf_fcs: lcall   crc16
        mov     a, r2
        lcall   fput
        mov     a, r3
        lcall   fput
        mov     dptr, #FLEN
        mov     a, r6
        movx    @dptr, a
        ret


; crc16: CRC-16/X.25 over XDATA 0x0E40[0..r6) -> r2 = lo, r3 = hi (final, complemented)
crc16:
        mov     r2, #0xFF
        mov     r3, #0xFF
        mov     r5, #0
        mov     a, r6
        jz      cr_end
cr_b:   mov     a, #<FRAME
        add     a, r5
        lcall   xget
        xrl     a, r2
        mov     r2, a
        mov     r4, #8
cr_bit: mov     a, r3
        clr     c
        rrc     a
        mov     r3, a
        mov     a, r2
        rrc     a
        mov     r2, a
        jnc     cr_n
        mov     a, r2
        xrl     a, #0x08
        mov     r2, a
        mov     a, r3
        xrl     a, #0x84
        mov     r3, a
cr_n:   djnz    r4, cr_bit
        inc     r5
        mov     a, r5
        xrl     a, r6
        jnz     cr_b
cr_end: mov     a, r2
        cpl     a
        mov     r2, a
        mov     a, r3
        cpl     a
        mov     r3, a
        ret

; =====================================================================
;  build_tones: flags + stuffed frame + flags -> NRZI tone bits in TONES
;  regs: R0 acc, R1 nbits in acc, R2 out index, R3 ones count, F0 state
; =====================================================================
build_tones:
        mov     r0, #0
        mov     r1, #0
        mov     r2, #0
        mov     r3, #0
        setb    F0_
        mov     r5, #40
bt_pre: mov     a, #0x7E
        lcall   raw_byte
        djnz    r5, bt_pre
        mov     r5, #0
bt_dat: mov     a, #<FRAME
        add     a, r5
        lcall   xget
        lcall   data_byte
        inc     r5
        mov     dptr, #FLEN
        movx    a, @dptr
        xrl     a, r5
        jnz     bt_dat
        mov     r5, #3
bt_post:
        mov     a, #0x7E
        lcall   raw_byte
        djnz    r5, bt_post
bt_pad: mov     a, r1
        jz      bt_end
        lcall   emit_same
        sjmp    bt_pad
bt_end: mov     a, r2
        mov     dptr, #NTB
        movx    @dptr, a
        ret

raw_byte:                           ; A = byte, LSB first, no stuffing
        mov     r3, #0
        mov     r4, #8
rb_l:   rrc     a
        push    ACC
        lcall   send_bit
        pop     ACC
        djnz    r4, rb_l
        ret

data_byte:                          ; A = byte, LSB first, with stuffing
        mov     r4, #8
db_l:   rrc     a
        push    ACC
        lcall   send_bit
        jnc     db_zero
        inc     r3
        cjne    r3, #5, db_nx
        clr     c
        lcall   send_bit            ; stuffed 0
db_zero:
        mov     r3, #0
db_nx:  pop     ACC
        djnz    r4, db_l
        ret

send_bit:                           ; C = bit; NRZI: 0 toggles; keeps C
        jc      emit_same
        cpl     F0_
emit_same:                          ; append current state (F0) to TONES
        push    PSW
        mov     a, r0
        mov     c, F0_
        rlc     a
        mov     r0, a
        inc     r1
        cjne    r1, #8, es_r
        mov     a, #<TONES
        add     a, r2
        mov     dpl, a
        mov     dph, #0x0E
        mov     a, r0
        movx    @dptr, a
        inc     r2
        mov     r1, #0
es_r:   pop     PSW
        ret

; =====================================================================
;  2) Menu: MENU pressed in browse mode (replaces lcall 0xC8E0 @0xBF5F)
; =====================================================================
menu_enter:
        mov     dptr, #MENUIDX
        movx    a, @dptr
        cjne    a, #APRS_IDX, me_12
        sjmp    aprs_editor
me_12:  cjne    a, #APRS_RX_IDX, me_orig
        ljmp    rx_list
me_orig:
        ljmp    ENTER_ED

aprs_editor:
        setb    KEYDONE
        lcall   cfg_check
        mov     dptr, #CURS
        clr     a
        movx    @dptr, a
        mov     dptr, #LASTK
        mov     a, #0xFF            ; ignore the MENU key still held
        movx    @dptr, a
        lcall   draw_screen
ed_loop:
        lcall   getkey
        mov     r7, a
        ; --- change char up
        cjne    a, #0x18, ed_k1
        sjmp    ed_up
ed_k1:  cjne    a, #0x1F, ed_k2
ed_up:  mov     b, #1
        lcall   change_char
        sjmp    ed_redraw
ed_k2:  cjne    a, #0x17, ed_k3
        sjmp    ed_dn
ed_k3:  cjne    a, #0x1E, ed_k4
ed_dn:  mov     b, #0xFF
        lcall   change_char
        sjmp    ed_redraw
ed_k4:  ; digits 0x01..0x0A
        mov     a, r7
        jz      ed_loop
        clr     c
        subb    a, #0x0B
        jnc     ed_k5
        mov     a, r7
        cjne    a, #0x0A, ed_dg
        clr     a
ed_dg:  add     a, #'0
        lcall   set_digit
        sjmp    ed_redraw
ed_k5:  mov     a, r7
        cjne    a, #0x0C, ed_k6
        ; MENU: next, save after last slot
        mov     dptr, #CURS
        movx    a, @dptr
        cjne    a, #NSLOTS-1, ed_fwd
        sjmp    ed_save
ed_k6:  cjne    a, #0x10, ed_k7
ed_fwd: lcall   curs_next
        sjmp    ed_redraw
ed_k7:  cjne    a, #0x0E, ed_k8
        mov     dptr, #CURS
        movx    a, @dptr
        jz      ed_cancel
        sjmp    ed_back
ed_k8:  cjne    a, #0x0F, ed_loop
ed_back:
        lcall   curs_prev
ed_redraw:
        lcall   BEEP
        lcall   draw_values
        sjmp    ed_loop

ed_save:
        mov     dptr, #CFG
        mov     a, #'A
        movx    @dptr, a
        inc     dptr
        mov     a, #1
        movx    @dptr, a
        mov     0x3C, #0x01
        mov     0x3D, #>CFG
        mov     0x3E, #<CFG
        mov     r7, #EEADR_H
        mov     r5, #EEADR_L
        mov     r3, #CFGLEN
        lcall   EE_WRITE
        mov     dptr, #saved_txt
        mov     r5, #8
        mov     r4, #108
        mov     b, #2
        lcall   puts_code
        sjmp    ed_quit
ed_cancel:
        lcall   ee_load             ; drop unsaved edits
ed_quit:
        lcall   BEEP
eq_rel: lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        jnz     eq_rel
        setb    KEYDONE
        ljmp    MENU_EXIT

; ---- key: wait for a new press, return code in A ------------------------
getkey:
gk_l:   lcall   aprs_poll
        lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        mov     r6, a
        mov     dptr, #LASTK
        movx    a, @dptr
        xch     a, r6               ; a = new, r6 = old
        movx    @dptr, a
        jz      gk_l
        cjne    r6, #0, gk_l        ; still held
        ret

; ---- slot helpers -----------------------------------------------------
; slot table: cfg_off, charset, y, x (4 bytes per slot)
slot_ptr:                           ; DPTR = &slots[CURS]
        mov     dptr, #CURS
        movx    a, @dptr
        rl      a
        rl      a
        mov     dptr, #slots
        add     a, dpl
        mov     dpl, a
        clr     a
        addc    a, dph
        mov     dph, a
        ret

curs_next:
        mov     dptr, #CURS
        movx    a, @dptr
        inc     a
        cjne    a, #NSLOTS, cn_s
        clr     a
cn_s:   movx    @dptr, a
        ret
curs_prev:
        mov     dptr, #CURS
        movx    a, @dptr
        jnz     cp_d
        mov     a, #NSLOTS
cp_d:   dec     a
        movx    @dptr, a
        ret

; charset pointer for current slot -> DPTR
cs_ptr: lcall   slot_ptr
        mov     a, #1
        movc    a, @a+dptr          ; charset id
        rl      a
        mov     dptr, #cs_table
        movc    a, @a+dptr          ; high byte stored first
        push    ACC
        lcall   slot_ptr
        mov     a, #1
        movc    a, @a+dptr
        rl      a
        inc     a
        mov     dptr, #cs_table
        movc    a, @a+dptr
        mov     dpl, a
        pop     DPH
        ret

; current char of slot -> A ; cfg offset -> R5
cur_char:
        lcall   slot_ptr
        clr     a
        movc    a, @a+dptr
        mov     r5, a
        lcall   xget
        ret
put_char:                           ; A = char -> CFG[R5]
        push    ACC
        mov     a, r5
        mov     dpl, a
        mov     dph, #0x0E
        pop     ACC
        movx    @dptr, a
        ret

; B = +1 / -1 : cycle char within charset
change_char:
        lcall   cur_char
        mov     r6, a               ; current char
        lcall   cs_ptr
        mov     r4, #0              ; index found
cc_f:   mov     a, r4
        movc    a, @a+dptr
        jz      cc_nf
        xrl     a, r6
        jz      cc_fd
        inc     r4
        sjmp    cc_f
cc_nf:  mov     r4, #0              ; not in set -> start
        sjmp    cc_set
cc_fd:  mov     a, b
        cjne    a, #1, cc_dec
        inc     r4
        mov     a, r4
        movc    a, @a+dptr
        jnz     cc_set
        mov     r4, #0
        sjmp    cc_set
cc_dec: mov     a, r4
        jnz     cc_d1
cc_end: inc     r4                  ; find last
        mov     a, r4
        movc    a, @a+dptr
        jnz     cc_end
cc_d1:  dec     r4
cc_set: mov     a, r4
        movc    a, @a+dptr
        lcall   put_char
        ret

; A = ascii digit ; only for slots whose charset contains digits (0,1)
set_digit:
        mov     r6, a
        lcall   slot_ptr
        mov     a, #1
        movc    a, @a+dptr
        clr     c
        subb    a, #2
        jnc     sd_x                ; N/S or E/W slot: ignore
        lcall   cur_char            ; sets r5
        mov     a, r6
        lcall   put_char
        lcall   curs_next
sd_x:   ret

; ---- drawing ---------------------------------------------------------
; puts_code: DPTR = string in code, R5 = x, R4 = y, B = color scheme
puts_code:
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        sjmp    puts
; puts_x: string in XDATA, R2:R1 address
puts_x: mov     r3, #0x01
puts:   mov     0x56, r4
        mov     a, b
        rl      a
        rl      a
        mov     dptr, #colors
        push    ACC
        movc    a, @a+dptr
        mov     0x57, a
        pop     ACC
        inc     a
        push    ACC
        movc    a, @a+dptr
        mov     0x58, a
        pop     ACC
        inc     a
        push    ACC
        movc    a, @a+dptr
        mov     0x59, a
        pop     ACC
        inc     a
        movc    a, @a+dptr
        mov     0x5A, a
        ljmp    DRAWSTR

draw_screen:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #0
        mov     r3, #128
        lcall   FILL
        mov     dptr, #title_txt
        mov     r5, #8
        mov     r4, #4
        mov     b, #2
        lcall   puts_code
        mov     r7, #0
ds_l:   mov     a, r7
        push    0x07
        rl      a
        mov     dptr, #label_tab
        push    ACC
        movc    a, @a+dptr
        mov     r2, a
        pop     ACC
        inc     a
        movc    a, @a+dptr
        mov     r1, a
        mov     dph, r2
        mov     dpl, r1
        pop     0x07
        push    0x07
        mov     a, r7
        mov     b, #20
        mul     ab
        add     a, #26
        mov     r4, a
        mov     r5, #8
        mov     b, #0
        lcall   puts_code
        pop     0x07
        inc     r7
        cjne    r7, #4, ds_l
        mov     dptr, #help_txt
        mov     r5, #8
        mov     r4, #108
        mov     b, #3
        lcall   puts_code
        ; fall through
draw_values:
        ; line i: CFG[off_i .. off_i+len_i) at x=48, y=26+20*i
        mov     r7, #0
dv_l:   push    0x07
        mov     a, r7
        rl      a
        mov     dptr, #field_tab
        push    ACC
        movc    a, @a+dptr          ; offset
        mov     r6, a
        pop     ACC
        inc     a
        movc    a, @a+dptr          ; length
        mov     r4, a
        ; copy to LINE
        mov     r3, #0
dv_c:   mov     a, r6
        add     a, r3
        lcall   xget
        push    ACC
        mov     a, #<LINE
        add     a, r3
        mov     dpl, a
        mov     dph, #0x0E
        pop     ACC
        movx    @dptr, a
        inc     r3
        mov     a, r3
        xrl     a, r4
        jnz     dv_c
        mov     a, #<LINE
        add     a, r3
        mov     dpl, a
        clr     a
        movx    @dptr, a
        pop     0x07
        push    0x07
        mov     a, r7
        mov     b, #20
        mul     ab
        add     a, #26
        mov     r4, a
        mov     r5, #48
        mov     r2, #>LINE
        mov     r1, #<LINE
        mov     b, #0
        lcall   puts_x
        pop     0x07
        inc     r7
        cjne    r7, #4, dv_l
        ; cursor: char at slot position, inverted
        lcall   cur_char
        mov     dptr, #CHBUF
        movx    @dptr, a
        inc     dptr
        clr     a
        movx    @dptr, a
        lcall   slot_ptr
        mov     a, #2
        movc    a, @a+dptr
        mov     r4, a               ; y
        mov     a, #3
        movc    a, @a+dptr
        mov     r5, a               ; x
        mov     r2, #>CHBUF
        mov     r1, #<CHBUF
        mov     b, #1
        lcall   puts_x
        ret

; =====================================================================
;  3) Menu value display for item 11 (T2B1D entry) -> "CALL-SSID"
; =====================================================================
aprs_value:
        lcall   cfg_check
        mov     r6, #0              ; LINE index
        mov     r5, #2
av_c:   mov     a, r5
        lcall   xget
        cjne    a, #' , av_put
        sjmp    av_n
av_put: lcall   lput
av_n:   inc     r5
        cjne    r5, #8, av_c
        mov     a, #'-
        lcall   lput
        mov     a, #8
        lcall   xget
        cjne    a, #'0, av_t
        sjmp    av_u
av_t:   lcall   lput
av_u:   mov     a, #9
        lcall   xget
        lcall   lput
        clr     a
        lcall   lput
        mov     r3, #0x01
        mov     r2, #>LINE
        mov     r1, #<LINE
        lcall   VAL_POS
        ljmp    VAL_DRAW
lput:   push    ACC
        mov     a, #<LINE
        add     a, r6
        mov     dpl, a
        mov     dph, #0x0E
        pop     ACC
        movx    @dptr, a
        inc     r6
        ret

; =====================================================================
;  4) boot: after original settings load (replaces lcall 0xE0CD @0x7D7B)
; =====================================================================
boot_hook:
        lcall   0xE0CD
        lcall   ee_load
        ljmp    rx_init

; =====================================================================
;  constant data
; =====================================================================
cfg_default:
        .ascii  "A"
        .db     1
        .ascii  "SP2KMO"
        .ascii  "07"
        .ascii  "5415.30N"
        .ascii  "01837.92E"
ax_dest:                            ; APZ730, SSID 0, C=1
        .db     0x82,0xA0,0xB4,0x6E,0x66,0x60,0xE0
ax_path:                            ; WIDE1-1, WIDE2-1(last), ctrl, PID
        .db     0xAE,0x92,0x88,0x8A,0x62,0x40,0x62
        .db     0xAE,0x92,0x88,0x8A,0x64,0x40,0x63
        .db     0x03,0xF0
ax_comment:
        .ascii  "[RT-730"
        .db     0

; slots: cfg offset, charset, y, x   (value x = 48 + 8*col)
slots:
        .db 2,0,26,48,   3,0,26,56,   4,0,26,64,   5,0,26,72,   6,0,26,80,   7,0,26,88
        .db 8,1,46,48,   9,1,46,56
        .db 10,1,66,48,  11,1,66,56,  12,1,66,64,  13,1,66,72
        .db 15,1,66,88,  16,1,66,96,  17,2,66,104
        .db 18,1,86,48,  19,1,86,56,  20,1,86,64,  21,1,86,72,  22,1,86,80
        .db 24,1,86,96,  25,1,86,104, 26,3,86,112
cs_table:
        .db >cs_alnum, <cs_alnum
        .db >cs_digit, <cs_digit
        .db >cs_ns,    <cs_ns
        .db >cs_ew,    <cs_ew
cs_alnum:
        .ascii  " 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        .db     0
cs_digit:
        .ascii  "0123456789"
        .db     0
cs_ns:  .ascii  "NS"
        .db     0
cs_ew:  .ascii  "EW"
        .db     0
; color schemes: fg_hi, fg_lo, bg_hi, bg_lo
colors:
        .db 0xFF,0xFF, 0x00,0x00     ; 0 white on black
        .db 0x00,0x00, 0xFF,0xE0     ; 1 black on yellow (cursor)
        .db 0xFF,0xE0, 0x00,0x00     ; 2 yellow on black
        .db 0x07,0xFF, 0x00,0x00     ; 3 cyan on black
label_tab:
        .db >lb_call,<lb_call, >lb_ssid,<lb_ssid, >lb_lat,<lb_lat, >lb_lon,<lb_lon
field_tab:
        .db 2,6, 8,2, 10,8, 18,9
lb_call: .ascii "CALL"
        .db 0
lb_ssid: .ascii "SSID"
        .db 0
lb_lat: .ascii  "LAT"
        .db 0
lb_lon: .ascii  "LON"
        .db 0
title_txt:
        .ascii  "APRS SETUP"
        .db 0
help_txt:
        .ascii  "MENU:next EXIT:back"
        .db 0
saved_txt:
        .ascii  "SAVED              "
        .db 0

; =====================================================================
;  5) APRS RX: BK4819 FSK engine as Bell-202 bit slicer + AX.25 decoder
;     (register setup and HDLC logic after nsnw/uv-k5-aprs, Apache-2.0)
; =====================================================================
BK_READ   = 0xBAA9      ; R7=reg -> R6=hi, R7=lo
BK_WR2    = 0xDB64      ; BK_WRITE after its first three instructions
MAIN_DRAW = 0x7F7C      ; firmware main screen repaint
LCD_CMD   = 0xE1A7      ; R7 (only A clobbered)
LCD_DAT   = 0xE274      ; R7 (only A clobbered)
TICK      = 0x0C3F      ; free-running 10 ms counter (Timer0 ISR)
DTMF_ST   = 0x0BD6      ; firmware tests bit0 after its REG_0C read

RXBUF   = 0x0E40        ; shared with TX FRAME (192 bytes)
RXMAX   = 190
COL     = 0x0E36        ; fg hi, fg lo, bg hi, bg lo
V_R30   = 0x0E3A        ; last REG_30 written by firmware (hi, lo)
V_FW3F  = 0x0E3C        ; last REG_3F written by firmware (hi, lo)
ST      = 0x0F00        ; 4 stations x 60 bytes: call[10], info[50]
STSZ    = 60
NST     = 4
V_PREV  = 0x0FF0
V_PAT   = 0x0FF1
V_ACC   = 0x0FF2
V_BITC  = 0x0FF3
V_LEN   = 0x0FF4
V_LASTT = 0x0FF5
V_POPT  = 0x0FF6        ; popup timer, 10 ms ticks (lo, hi)
V_CNT   = 0x0FF8        ; packets decoded (lo, hi)
V_IDLE  = 0x0FFA        ; ticks since last sync / config (lo, hi)
V_FLAGS = 0x0FFC        ; b0 new packet, b1 list open, b2 receiving, b3 popup shown,
                        ; b4 own BK4819 writes, b5 config dirty, b6 DTMF irq pending
V_MAGIC = 0x0FFD
V_STH   = 0x0FFE        ; last REG_02 status (hi, lo)

MENUFLAG = 0x34         ; bit 0x26.4 menu active
EDITFLAG = 0x29         ; bit 0x25.1 value edit
MODEFLAG = 0x58         ; bit 0x2B.0 other mode
POPUP_T  = 800          ; 8 s

; ---- V_FLAGS helpers (A destroyed) ------------------------------------
fl_or:  push    ACC                 ; V_FLAGS |= A
        mov     dptr, #V_FLAGS
        pop     ACC
        push    0x00
        mov     r0, a
        movx    a, @dptr
        orl     a, r0
        movx    @dptr, a
        pop     0x00
        ret
fl_and: push    ACC                 ; V_FLAGS &= A
        mov     dptr, #V_FLAGS
        pop     ACC
        push    0x00
        mov     r0, a
        movx    a, @dptr
        anl     a, r0
        movx    @dptr, a
        pop     0x00
        ret

; ---- BK4819 write wrapper (patched over 0xDB5E) ---------------------------
; tracks firmware writes: REG_30 shadow, REG_3F shadow, dirty on FSK regs
bkw_hook:
        mov     0x3C, r7
        mov     0x3D, r5
        mov     0x3E, r3
        push    DPL
        push    DPH
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        jb      0xE4, bh_done       ; our own write
        mov     a, r7
        cjne    a, #0x30, bh_n30
        mov     dptr, #V_R30
        sjmp    bh_sh
bh_n30: cjne    a, #0x3F, bh_n3f
        mov     dptr, #V_FW3F
        mov     a, r5
        movx    @dptr, a
        inc     dptr
        mov     a, r3
        movx    @dptr, a
        sjmp    bh_dirty
bh_n3f: cjne    a, #0x72, bh_n72
        sjmp    bh_dirty
bh_n72: clr     c
        subb    a, #0x58
        jc      bh_done
        subb    a, #6               ; 0x58..0x5D
        jnc     bh_done
bh_dirty:
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        orl     a, #0x20
        movx    @dptr, a
        sjmp    bh_done
bh_sh:  mov     a, r5
        movx    @dptr, a
        inc     dptr
        mov     a, r3
        movx    @dptr, a
bh_done:
        pop     DPH
        pop     DPL
        ljmp    BK_WR2

; ---- init at boot -----------------------------------------------------
rx_init:
        mov     dptr, #ST
ri_c:   clr     a
        movx    @dptr, a
        inc     dptr
        mov     a, dpl
        jnz     ri_c                ; clears 0x0F00..0x0FFF
        mov     dptr, #TICK
        movx    a, @dptr
        mov     dptr, #V_LASTT
        movx    @dptr, a
        mov     dptr, #V_FW3F       ; firmware default: DTMF irq
        mov     a, #0x08
        movx    @dptr, a
        inc     dptr
        clr     a
        movx    @dptr, a
        mov     dptr, #V_R30        ; assume RX until firmware says otherwise
        clr     a
        movx    @dptr, a
        inc     dptr
        mov     a, #0x01
        movx    @dptr, a
        mov     a, #0x20            ; dirty: configure on first poll
        lcall   fl_or
        mov     a, #0x5A
        mov     dptr, #V_MAGIC
        movx    @dptr, a
        ret

; ---- FSK RX configuration -----------------------------------------------
aprs_config:
        mov     a, #0x10
        lcall   fl_or               ; own writes
        clr     a
        mov     r5, a
        mov     r3, a
        mov     r7, #0x3F
        lcall   BK_WRITE
        mov     r5, #0x33
        mov     r3, #0xC3
        mov     r7, #0x58
        lcall   BK_WRITE
        mov     r5, #0x30
        mov     r3, #0x65
        mov     r7, #0x72
        lcall   BK_WRITE
        mov     r5, #0xFE
        mov     r3, #0xFE
        mov     r7, #0x5A
        lcall   BK_WRITE
        mov     r5, #0xFE
        mov     r3, #0xFE
        mov     r7, #0x5B
        lcall   BK_WRITE
        mov     r5, #0xAA
        mov     r3, #0x30
        mov     r7, #0x5C
        lcall   BK_WRITE
        mov     r5, #0xFF
        mov     r3, #0x00
        mov     r7, #0x5D
        lcall   BK_WRITE
        mov     a, #0xDF            ; clean
        lcall   fl_and
rx_arm: mov     a, #0x10
        lcall   fl_or
        mov     r5, #0x40
        mov     r3, #0x68
        mov     r7, #0x59
        lcall   BK_WRITE            ; clear RX FIFO
        mov     r5, #0x10
        mov     r3, #0x68
        mov     r7, #0x59
        lcall   BK_WRITE            ; FSK RX on, 4-byte sync
        ; IRQ: sync, FIFO almost full, RX done + whatever the firmware wanted (DTMF)
        mov     dptr, #V_FW3F
        movx    a, @dptr
        orl     a, #0x30
        mov     r5, a
        inc     dptr
        movx    a, @dptr
        orl     a, #0x02
        mov     r3, a
        mov     r7, #0x3F
        lcall   BK_WRITE
        mov     a, #0xEB            ; not own, not receiving
        lcall   fl_and
        mov     dptr, #V_IDLE
        clr     a
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a
rx_reset:
        mov     dptr, #V_PREV
        clr     a
        movx    @dptr, a            ; prev
        inc     dptr
        movx    @dptr, a            ; pat
        inc     dptr
        movx    @dptr, a            ; acc
        inc     dptr
        mov     a, #0xFF
        movx    @dptr, a            ; bitc = hunting
        inc     dptr
        clr     a
        movx    @dptr, a            ; len
        ret

; ---- main loop hook (replaces lcall 0xE2A9 @0x7DFB) --------------------
main_hook:
        lcall   0xE2A9
aprs_poll:
        lcall   aprs_svc
        jnz     ap_ret
        mov     dptr, #TICK
        movx    a, @dptr
        mov     r6, a
        mov     dptr, #V_LASTT
        movx    a, @dptr
        xch     a, r6
        movx    @dptr, a
        clr     c
        subb    a, r6               ; elapsed ticks
        jz      ap_ret
        mov     r6, a
        ljmp    rx_house
ap_ret: ret

; aprs_svc: IRQ service only; returns A = 0 when RX is initialised
aprs_svc:
        mov     dptr, #V_MAGIC
        movx    a, @dptr
        xrl     a, #0x5A
        jnz     as_r
        lcall   rx_service
        clr     a
as_r:   ret

; ---- DTMF path (patched over "mov r7,#0x0C; lcall BK_READ" @0xA4DE) ------
dtmf_irq:
        lcall   aprs_svc
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        mov     r7, #0
        jnb     0xE6, di_n
        anl     a, #0xBF
        movx    @dptr, a
        mov     r7, #1
di_n:   mov     dptr, #DTMF_ST
        mov     a, r7
        movx    @dptr, a
        ret

; ---- IRQ service --------------------------------------------------------
rx_service:
        mov     r4, #8              ; max IRQ rounds
rs_loop:
        push    0x04
        mov     r7, #0x0C
        lcall   BK_READ
        mov     a, r7
        jnb     0xE0, rs_done       ; ACC.0: IRQ pending
        clr     a
        mov     r5, a
        mov     r3, a
        mov     r7, #0x02
        lcall   BK_WRITE
        mov     r7, #0x02
        lcall   BK_READ
        mov     dptr, #V_STH
        mov     a, r6
        movx    @dptr, a
        inc     dptr
        mov     a, r7
        movx    @dptr, a
        mov     a, r6
        jnb     0xE3, rs_nd         ; bit11: DTMF found -> for firmware
        mov     a, #0x40
        lcall   fl_or
rs_nd:  mov     dptr, #V_STH+1
        movx    a, @dptr
        jnb     0xE1, rs_ns         ; bit1: sync found
        lcall   rx_reset
        mov     a, #0x04
        lcall   fl_or
        mov     dptr, #V_IDLE
        clr     a
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a
rs_ns:  mov     dptr, #V_STH
        movx    a, @dptr
        jnb     0xE4, rs_nf         ; bit12: FIFO almost full
        mov     r4, #4
rs_f:   push    0x04
        mov     r7, #0x5F
        lcall   BK_READ
        mov     a, r6
        push    ACC
        mov     a, r7
        lcall   feed_byte           ; low byte first
        pop     ACC
        lcall   feed_byte
        pop     0x04
        djnz    r4, rs_f
rs_nf:  mov     dptr, #V_STH
        movx    a, @dptr
        jnb     0xE5, rs_next       ; bit13: RX finished
        lcall   rx_arm
rs_next:
        pop     0x04
        djnz    r4, rs_loop
        ret
rs_done:
        pop     0x04
        ret

; A = 8 tone bits, MSB first
feed_byte:
        mov     r5, #8
fb_l:   rlc     a
        push    ACC
        push    0x05
        lcall   push_tone
        pop     0x05
        pop     ACC
        djnz    r5, fb_l
        ret

; C = tone bit (HDLC receiver; R0-R7 except R5 may be destroyed)
push_tone:
        clr     a
        rlc     a
        mov     r0, a               ; tone
        mov     dptr, #V_PREV
        movx    a, @dptr
        xrl     a, r0
        mov     r1, #1              ; bit = (tone == prev)
        jz      pt_eq
        mov     r1, #0
pt_eq:  mov     a, r0
        movx    @dptr, a
        inc     dptr                ; V_PAT
        movx    a, @dptr
        clr     c
        rrc     a
        cjne    r1, #0, pt_s1
        sjmp    pt_s2
pt_s1:  orl     a, #0x80
pt_s2:  movx    @dptr, a
        cjne    a, #0x7E, pt_nf
        lcall   rx_eof
        mov     dptr, #V_ACC
        clr     a
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a            ; bitc = 0
        inc     dptr
        movx    @dptr, a            ; len = 0
        ret
pt_nf:  cjne    a, #0xFE, pt_na
pt_ovf: mov     dptr, #V_BITC
        mov     a, #0xFF
        movx    @dptr, a
        inc     dptr
        clr     a
        movx    @dptr, a
        ret
pt_na:  anl     a, #0xFC
        cjne    a, #0x7C, pt_ns
        ret                         ; stuffed zero
pt_ns:  mov     dptr, #V_BITC
        movx    a, @dptr
        cjne    a, #0xFF, pt_go
        ret
pt_go:  mov     dptr, #V_ACC
        movx    a, @dptr
        clr     c
        rrc     a
        cjne    r1, #0, pt_a1
        sjmp    pt_a2
pt_a1:  orl     a, #0x80
pt_a2:  movx    @dptr, a
        mov     r3, a
        inc     dptr                ; V_BITC
        movx    a, @dptr
        inc     a
        movx    @dptr, a
        cjne    a, #8, pt_ret
        clr     a
        movx    @dptr, a
        inc     dptr                ; V_LEN
        movx    a, @dptr
        cjne    a, #RXMAX, pt_c
pt_c:   jnc     pt_ovf
        mov     r2, a
        inc     a
        movx    @dptr, a
        mov     a, #<RXBUF
        add     a, r2
        mov     dpl, a
        mov     dph, #>RXBUF
        mov     a, r3
        movx    @dptr, a
pt_ret: ret

; end of frame: byte aligned, length, FCS -> store
rx_eof: mov     dptr, #V_BITC
        movx    a, @dptr
        cjne    a, #7, re_ret
        inc     dptr
        movx    a, @dptr            ; len
        cjne    a, #17, re_c
re_c:   jc      re_ret
        add     a, #0xFE
        mov     r6, a               ; length without FCS
        lcall   crc16
        mov     a, #<RXBUF
        add     a, r6
        lcall   xget
        xrl     a, r2
        jnz     re_ret
        mov     a, #<RXBUF+1
        add     a, r6
        lcall   xget
        xrl     a, r3
        jnz     re_ret
        ljmp    rx_frame
re_ret: ret

; ---- XDATA page 0x0F helpers ----------------------------------------------
xget_f: mov     dpl, a              ; A = XDATA[0x0F00 + A]
        mov     dph, #0x0F
        movx    a, @dptr
        ret
xput_f: mov     dpl, r0             ; XDATA[0x0F00 + r0] = A
        mov     dph, #0x0F
        movx    @dptr, a
        ret
lput2:  push    ACC                 ; LINE[r7++] = A
        mov     a, #<LINE
        add     a, r7
        mov     dpl, a
        mov     dph, #0x0E
        pop     ACC
        movx    @dptr, a
        inc     r7
        ret

; ---- store a good frame (r6 = length without FCS) ----------------------
rx_frame:
        ; source call "CALL-SS" -> LINE
        mov     r7, #0
        mov     r5, #7
rf_c:   mov     a, #<RXBUF
        add     a, r5
        lcall   xget
        rr      a
        anl     a, #0x7F
        cjne    a, #' , rf_cp
        sjmp    rf_cn
rf_cp:  lcall   lput2
rf_cn:  inc     r5
        cjne    r5, #13, rf_c
        mov     a, #<RXBUF+13
        lcall   xget
        rr      a
        anl     a, #0x0F
        jz      rf_cz
        mov     r4, a
        mov     a, #'-
        lcall   lput2
        mov     a, r4
        clr     c
        subb    a, #10
        jc      rf_one
        mov     r4, a
        mov     a, #'1
        lcall   lput2
rf_one: mov     a, r4
        add     a, #'0
        lcall   lput2
rf_cz:  clr     a
        lcall   lput2
        ; end of address field -> r5 = info start
        mov     r5, #13
rf_ad:  mov     a, #<RXBUF
        add     a, r5
        lcall   xget
        jb      0xE0, rf_ae
        mov     a, r5
        add     a, #7
        mov     r5, a
        clr     c
        subb    a, #69
        jc      rf_ad
        ret                         ; malformed
rf_ae:  mov     a, r5
        add     a, #3               ; skip ctrl, pid
        mov     r5, a
        clr     c
        subb    a, r6
        jc      rf_ok
        jz      rf_ok
        ret
rf_ok:  ; same call already listed? r2 = slot to drop (default: last)
        mov     r2, #NST-1
        mov     r1, #0
rf_fs:  mov     a, r1
        mov     b, #STSZ
        mul     ab
        mov     r0, a               ; entry base
        mov     r3, #0
rf_cmp: mov     a, r0
        add     a, r3
        lcall   xget_f
        mov     r4, a
        mov     a, #<LINE
        add     a, r3
        lcall   xget
        xrl     a, r4
        jnz     rf_nx
        mov     a, r4
        jz      rf_hit
        inc     r3
        cjne    r3, #10, rf_cmp
rf_hit: mov     a, r1
        mov     r2, a
        sjmp    rf_sh
rf_nx:  inc     r1
        cjne    r1, #NST-1, rf_fs
        ; shift entries [0..r2) down by one slot (copy backwards)
rf_sh:  mov     a, r2
        mov     b, #STSZ
        mul     ab
        mov     r3, a               ; bytes to move
        jz      rf_wr
rf_mv:  dec     r3
        mov     a, r3
        lcall   xget_f
        push    ACC
        mov     a, r3
        add     a, #STSZ
        mov     r0, a
        pop     ACC
        lcall   xput_f
        mov     a, r3
        jnz     rf_mv
        ; call -> slot 0
rf_wr:  mov     r0, #0
rf_wc:  mov     a, #<LINE
        add     a, r0
        lcall   xget
        lcall   xput_f
        inc     r0
        cjne    r0, #10, rf_wc
        mov     r0, #9
        clr     a
        lcall   xput_f
        ; info text (printable) -> slot 0 [10..59]
        mov     r0, #10
rf_wi:  mov     a, r5
        xrl     a, r6
        jz      rf_we
        mov     a, #<RXBUF
        add     a, r5
        lcall   xget
        inc     r5
        cjne    a, #0x20, rf_p1
rf_p1:  jc      rf_dot
        cjne    a, #0x7F, rf_p2
rf_p2:  jc      rf_put
rf_dot: mov     a, #'.
rf_put: lcall   xput_f
        inc     r0
        cjne    r0, #STSZ-1, rf_wi
rf_we:  clr     a                   ; NUL-fill the rest of the entry
        lcall   xput_f
        inc     r0
        cjne    r0, #STSZ, rf_we
        ; counters, flags
        mov     dptr, #V_CNT
        movx    a, @dptr
        add     a, #1
        movx    @dptr, a
        inc     dptr
        movx    a, @dptr
        addc    a, #0
        movx    @dptr, a
        mov     a, #0x01
        ljmp    fl_or

; ---- housekeeping, r6 = elapsed 10 ms ticks --------------------------
rx_house:
        mov     dptr, #V_IDLE
        movx    a, @dptr
        add     a, r6
        movx    @dptr, a
        inc     dptr
        movx    a, @dptr
        addc    a, #0
        movx    @dptr, a
        mov     r7, a               ; idle hi (x 2.56 s)
        ; re-configure: firmware touched FSK regs, or 5 s idle / 2.5 s stuck
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        mov     r5, a
        jb      0xE5, rh_cfg        ; dirty
        jb      0xE2, rh_rcv
        mov     a, r7
        clr     c
        subb    a, #2               ; >= 512 ticks
        jc      rh_pop
        sjmp    rh_cfg
rh_rcv: mov     a, r7               ; >= 256 ticks
        jz      rh_pop
rh_cfg: mov     dptr, #V_R30+1      ; only while the chip is in RX
        movx    a, @dptr
        anl     a, #0x03
        cjne    a, #0x01, rh_pop
        lcall   aprs_config
rh_pop: ; popup timer
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        jnb     0xE3, rh_new
        mov     dptr, #V_POPT
        movx    a, @dptr
        clr     c
        subb    a, r6
        movx    @dptr, a
        inc     dptr
        movx    a, @dptr
        subb    a, #0
        movx    @dptr, a
        jnc     rh_new
        mov     a, #0xF7            ; expired
        lcall   fl_and
        lcall   on_main
        jc      rh_new
        lcall   MAIN_DRAW
rh_new: mov     dptr, #V_FLAGS
        movx    a, @dptr
        jnb     0xE0, rh_end
        lcall   on_main
        jc      rh_end
        mov     a, #0xFE
        lcall   fl_and
        mov     a, #0x08
        lcall   fl_or
        mov     dptr, #V_POPT
        mov     a, #<POPUP_T
        movx    @dptr, a
        inc     dptr
        mov     a, #>POPUP_T
        movx    @dptr, a
        ljmp    popup_draw
rh_end: ret

; C = 0 when the main screen is showing
on_main:
        setb    c
        jb      MENUFLAG, om_r
        jb      EDITFLAG, om_r
        jb      MODEFLAG, om_r
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        jb      0xE1, om_r
        clr     c
om_r:   ret

; ---- small font: 5x7 glyphs in 6x8 cells, straight to the LCD SPI -------
spi_b:  mov     0xED, #0
        mov     0xEE, a
sb_w:   mov     a, 0xED
        jnb     0xE7, sb_w
        ret

; set_col: B = scheme (0 white, 1 yellow, 2 cyan, 3 grey; black background)
set_col:
        mov     a, b
        rl      a
        rl      a
        mov     r7, a
        mov     r6, #0
sc_l:   mov     dptr, #scol
        mov     a, r7
        add     a, r6
        movc    a, @a+dptr
        push    ACC
        mov     a, #<COL
        add     a, r6
        mov     dpl, a
        mov     dph, #>COL
        pop     ACC
        movx    @dptr, a
        inc     r6
        cjne    r6, #4, sc_l
        ret

; schar: A = char, R5 = x, R4 = y  (destroys A, B, DPTR, R0-R7)
schar:  clr     c
        subb    a, #0x20
        jc      sch_q
        cjne    a, #0x5F, sch_c
sch_c:  jc      sch_ok
sch_q:  mov     a, #'?-0x20
sch_ok: mov     b, #5
        mul     ab
        add     a, #<font5x7
        mov     r1, a
        mov     a, b
        addc    a, #>font5x7
        mov     r0, a
        mov     r7, #0x2A
        lcall   LCD_CMD
        mov     r7, #0
        lcall   LCD_DAT
        mov     a, r5
        mov     r7, a
        lcall   LCD_DAT
        mov     r7, #0
        lcall   LCD_DAT
        mov     a, r5
        add     a, #5
        mov     r7, a
        lcall   LCD_DAT
        mov     r7, #0x2B
        lcall   LCD_CMD
        mov     r7, #0
        lcall   LCD_DAT
        mov     a, r4
        mov     r7, a
        lcall   LCD_DAT
        mov     r7, #0
        lcall   LCD_DAT
        mov     a, r4
        add     a, #7
        mov     r7, a
        lcall   LCD_DAT
        mov     r7, #0x2C
        lcall   LCD_CMD
        mov     dptr, #COL
        movx    a, @dptr
        mov     r4, a
        inc     dptr
        movx    a, @dptr
        mov     r5, a
        inc     dptr
        movx    a, @dptr
        mov     r6, a
        inc     dptr
        movx    a, @dptr
        mov     r7, a
        mov     dph, r0
        mov     dpl, r1
        mov     r2, #1              ; row mask, top row first
sch_r:  mov     r3, #0              ; column
sch_x:  mov     a, r3
        cjne    a, #5, sch_g
        sjmp    sch_bg
sch_g:  movc    a, @a+dptr
        anl     a, r2
        jz      sch_bg
        mov     a, r4
        lcall   spi_b
        mov     a, r5
        sjmp    sch_px
sch_bg: mov     a, r6
        lcall   spi_b
        mov     a, r7
sch_px: lcall   spi_b
        inc     r3
        cjne    r3, #6, sch_x
        mov     a, r2
        add     a, r2
        mov     r2, a
        jnz     sch_r
        ret

; sputs: R3:R2:R1 string (0xFF code / 0x01 xdata), R5 x, R4 y, R0 cells (pads with spaces)
sputs:  mov     a, r0
        jz      sp_end
        mov     dph, r2
        mov     dpl, r1
        cjne    r3, #0xFF, sp_x
        clr     a
        movc    a, @a+dptr
        sjmp    sp_g
sp_x:   movx    a, @dptr
sp_g:   jz      sp_pad
        inc     r1
        cjne    r1, #0, sp_ch
        inc     r2
        sjmp    sp_ch
sp_pad: mov     a, #0x20
sp_ch:  push    0x00
        push    0x01
        push    0x02
        push    0x03
        push    0x04
        push    0x05
        lcall   schar
        pop     0x05
        pop     0x04
        pop     0x03
        pop     0x02
        pop     0x01
        pop     0x00
        mov     a, r5
        add     a, #6
        mov     r5, a
        dec     r0
        sjmp    sputs
sp_end: ret

; sputs_c: code string at DPTR
sputs_c:
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        sjmp    sputs

; ---- popup on the main screen (y 110..127) --------------------------
popup_draw:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #110
        mov     r3, #18
        lcall   FILL
        mov     b, #1
        lcall   set_col
        mov     dptr, #rx_tag
        mov     r5, #2
        mov     r4, #111
        mov     r0, #3
        lcall   sputs_c
        mov     b, #2
        lcall   set_col
        mov     r3, #0x01
        mov     r2, #>ST
        mov     r1, #<ST
        mov     r5, #20
        mov     r4, #111
        mov     r0, #10
        lcall   sputs
        mov     b, #0
        lcall   set_col
        mov     r3, #0x01
        mov     r2, #>ST
        mov     r1, #<ST+10
        mov     r5, #2
        mov     r4, #120
        mov     r0, #26
        ljmp    sputs

; ---- RX list screen (menu item 12) --------------------------------------
rx_list:
        setb    KEYDONE
        mov     a, #0x02            ; list open
        lcall   fl_or
        mov     dptr, #LASTK
        mov     a, #0xFF
        movx    @dptr, a
        lcall   list_draw
rl_loop:
        lcall   aprs_poll
        mov     dptr, #V_FLAGS
        movx    a, @dptr
        jnb     0xE0, rl_k
        mov     a, #0xFE
        lcall   fl_and
        lcall   list_draw
rl_k:   lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        mov     r6, a
        mov     dptr, #LASTK
        movx    a, @dptr
        xch     a, r6
        movx    @dptr, a
        jz      rl_loop
        cjne    r6, #0, rl_loop
        cjne    a, #0x0E, rl_m
        sjmp    rl_x
rl_m:   cjne    a, #0x0C, rl_loop
rl_x:   mov     a, #0xFC            ; list closed, packet seen
        lcall   fl_and
        ljmp    ed_quit

list_draw:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #0
        mov     r3, #128
        lcall   FILL
        mov     b, #1
        lcall   set_col
        mov     dptr, #rx_title
        mov     r5, #2
        mov     r4, #1
        mov     r0, #14
        lcall   sputs_c
        lcall   cnt_text
        mov     r3, #0x01
        mov     r2, #>LINE
        mov     r1, #<LINE
        mov     r5, #86
        mov     r4, #1
        mov     r0, #5
        lcall   sputs
        mov     r7, #0              ; station index
ld_l:   mov     a, r7
        push    0x07
        mov     b, #STSZ
        mul     ab
        mov     r1, a               ; entry base (low byte)
        lcall   xget_f
        jz      ld_skip
        mov     a, r7
        mov     b, #27
        mul     ab
        add     a, #11
        mov     r4, a               ; y
        push    0x04
        push    0x01
        mov     b, #2
        lcall   set_col
        pop     0x01
        pop     0x04
        push    0x04
        push    0x01
        mov     r3, #0x01
        mov     r2, #0x0F
        mov     r5, #2
        mov     r0, #26
        lcall   sputs               ; call
        mov     b, #0
        lcall   set_col
        pop     0x01
        pop     0x04
        mov     a, r1
        add     a, #10
        mov     r1, a
        mov     a, r4
        add     a, #9
        mov     r4, a
        push    0x04
        push    0x01
        mov     r3, #0x01
        mov     r2, #0x0F
        mov     r5, #2
        mov     r0, #26
        lcall   sputs               ; info 0..25
        pop     0x01
        pop     0x04
        mov     a, r1
        add     a, #26
        mov     r1, a
        lcall   xget_f
        jz      ld_skip
        mov     a, r4
        add     a, #8
        mov     r4, a
        mov     r3, #0x01
        mov     r2, #0x0F
        mov     r5, #2
        mov     r0, #26
        lcall   sputs               ; info 26..49
ld_skip:
        pop     0x07
        inc     r7
        cjne    r7, #NST, ld_l
        mov     dptr, #ST
        movx    a, @dptr
        jnz     ld_ft
        mov     b, #3
        lcall   set_col
        mov     dptr, #rx_none
        mov     r5, #2
        mov     r4, #56
        mov     r0, #26
        lcall   sputs_c
ld_ft:  mov     b, #3
        lcall   set_col
        mov     dptr, #rx_help
        mov     r5, #2
        mov     r4, #119
        mov     r0, #26
        ljmp    sputs_c

; cnt_text: V_CNT (16 bit) -> LINE, decimal
cnt_text:
        mov     dptr, #V_CNT
        movx    a, @dptr
        mov     r6, a
        inc     dptr
        movx    a, @dptr
        mov     r5, a               ; r5:r6 = count
        mov     r7, #0              ; LINE index
        mov     r3, #0              ; digit seen
        mov     r4, #0              ; power index
ct_d:   mov     dptr, #pow10
        mov     a, r4
        rl      a
        movc    a, @a+dptr
        mov     r1, a               ; hi
        mov     a, r4
        rl      a
        inc     a
        movc    a, @a+dptr
        mov     r0, a               ; lo
        mov     r2, #'0
ct_s:   clr     c
        mov     a, r6
        subb    a, r0
        mov     b, a
        mov     a, r5
        subb    a, r1
        jc      ct_o
        mov     r5, a
        mov     r6, b
        inc     r2
        sjmp    ct_s
ct_o:   mov     a, r2
        cjne    a, #'0, ct_put
        mov     a, r3
        jnz     ct_z
        cjne    r4, #4, ct_nx
ct_z:   mov     a, r2
ct_put: mov     r3, #1
        lcall   lput2
ct_nx:  inc     r4
        cjne    r4, #5, ct_d
        clr     a
        ljmp    lput2

; ---- menu value for item 12: last heard call ------------------------
aprs_rx_value:
        mov     dptr, #ST
        movx    a, @dptr
        jnz     arv_call
        mov     dptr, #rx_dash
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        sjmp    arv_go
arv_call:
        mov     r3, #0x01
        mov     r2, #>ST
        mov     r1, #<ST
arv_go: lcall   VAL_POS
        ljmp    VAL_DRAW

; ---- data -----------------------------------------------------------
scol:   .db 0xFF,0xFF, 0x00,0x00     ; 0 white
        .db 0xFF,0xE0, 0x00,0x00     ; 1 yellow
        .db 0x07,0xFF, 0x00,0x00     ; 2 cyan
        .db 0x84,0x10, 0x00,0x00     ; 3 grey
pow10:  .db >10000,<10000, >1000,<1000, >100,<100, >10,<10, >1,<1
rx_tag: .ascii "RX:"
        .db 0
rx_title:
        .ascii "APRS RX  pkts:"
        .db 0
rx_none:
        .ascii "no packets yet"
        .db 0
rx_help:
        .ascii "EXIT:back"
        .db 0
rx_dash:
        .ascii "---"
        .db 0
; Adafruit GFX glcdfont 5x7, chars 0x20-0x7E (BSD license, Adafruit Industries)
font5x7:
        .db 0x00,0x00,0x00,0x00,0x00    ; ' '
        .db 0x00,0x00,0x5F,0x00,0x00    ; '!'
        .db 0x00,0x07,0x00,0x07,0x00    ; '"'
        .db 0x14,0x7F,0x14,0x7F,0x14    ; '#'
        .db 0x24,0x2A,0x7F,0x2A,0x12    ; '$'
        .db 0x23,0x13,0x08,0x64,0x62    ; '%'
        .db 0x36,0x49,0x56,0x20,0x50    ; '&'
        .db 0x00,0x08,0x07,0x03,0x00    ; "'"
        .db 0x00,0x1C,0x22,0x41,0x00    ; '('
        .db 0x00,0x41,0x22,0x1C,0x00    ; ')'
        .db 0x2A,0x1C,0x7F,0x1C,0x2A    ; '*'
        .db 0x08,0x08,0x3E,0x08,0x08    ; '+'
        .db 0x00,0x80,0x70,0x30,0x00    ; ','
        .db 0x08,0x08,0x08,0x08,0x08    ; '-'
        .db 0x00,0x00,0x60,0x60,0x00    ; '.'
        .db 0x20,0x10,0x08,0x04,0x02    ; '/'
        .db 0x3E,0x51,0x49,0x45,0x3E    ; '0'
        .db 0x00,0x42,0x7F,0x40,0x00    ; '1'
        .db 0x72,0x49,0x49,0x49,0x46    ; '2'
        .db 0x21,0x41,0x49,0x4D,0x33    ; '3'
        .db 0x18,0x14,0x12,0x7F,0x10    ; '4'
        .db 0x27,0x45,0x45,0x45,0x39    ; '5'
        .db 0x3C,0x4A,0x49,0x49,0x31    ; '6'
        .db 0x41,0x21,0x11,0x09,0x07    ; '7'
        .db 0x36,0x49,0x49,0x49,0x36    ; '8'
        .db 0x46,0x49,0x49,0x29,0x1E    ; '9'
        .db 0x00,0x00,0x14,0x00,0x00    ; ':'
        .db 0x00,0x40,0x34,0x00,0x00    ; ';'
        .db 0x00,0x08,0x14,0x22,0x41    ; '<'
        .db 0x14,0x14,0x14,0x14,0x14    ; '='
        .db 0x00,0x41,0x22,0x14,0x08    ; '>'
        .db 0x02,0x01,0x59,0x09,0x06    ; '?'
        .db 0x3E,0x41,0x5D,0x59,0x4E    ; '@'
        .db 0x7C,0x12,0x11,0x12,0x7C    ; 'A'
        .db 0x7F,0x49,0x49,0x49,0x36    ; 'B'
        .db 0x3E,0x41,0x41,0x41,0x22    ; 'C'
        .db 0x7F,0x41,0x41,0x41,0x3E    ; 'D'
        .db 0x7F,0x49,0x49,0x49,0x41    ; 'E'
        .db 0x7F,0x09,0x09,0x09,0x01    ; 'F'
        .db 0x3E,0x41,0x41,0x51,0x73    ; 'G'
        .db 0x7F,0x08,0x08,0x08,0x7F    ; 'H'
        .db 0x00,0x41,0x7F,0x41,0x00    ; 'I'
        .db 0x20,0x40,0x41,0x3F,0x01    ; 'J'
        .db 0x7F,0x08,0x14,0x22,0x41    ; 'K'
        .db 0x7F,0x40,0x40,0x40,0x40    ; 'L'
        .db 0x7F,0x02,0x1C,0x02,0x7F    ; 'M'
        .db 0x7F,0x04,0x08,0x10,0x7F    ; 'N'
        .db 0x3E,0x41,0x41,0x41,0x3E    ; 'O'
        .db 0x7F,0x09,0x09,0x09,0x06    ; 'P'
        .db 0x3E,0x41,0x51,0x21,0x5E    ; 'Q'
        .db 0x7F,0x09,0x19,0x29,0x46    ; 'R'
        .db 0x26,0x49,0x49,0x49,0x32    ; 'S'
        .db 0x03,0x01,0x7F,0x01,0x03    ; 'T'
        .db 0x3F,0x40,0x40,0x40,0x3F    ; 'U'
        .db 0x1F,0x20,0x40,0x20,0x1F    ; 'V'
        .db 0x3F,0x40,0x38,0x40,0x3F    ; 'W'
        .db 0x63,0x14,0x08,0x14,0x63    ; 'X'
        .db 0x03,0x04,0x78,0x04,0x03    ; 'Y'
        .db 0x61,0x59,0x49,0x4D,0x43    ; 'Z'
        .db 0x00,0x7F,0x41,0x41,0x41    ; '['
        .db 0x02,0x04,0x08,0x10,0x20    ; '\\'
        .db 0x00,0x41,0x41,0x41,0x7F    ; ']'
        .db 0x04,0x02,0x01,0x02,0x04    ; '^'
        .db 0x40,0x40,0x40,0x40,0x40    ; '_'
        .db 0x00,0x03,0x07,0x08,0x00    ; '`'
        .db 0x20,0x54,0x54,0x78,0x40    ; 'a'
        .db 0x7F,0x28,0x44,0x44,0x38    ; 'b'
        .db 0x38,0x44,0x44,0x44,0x28    ; 'c'
        .db 0x38,0x44,0x44,0x28,0x7F    ; 'd'
        .db 0x38,0x54,0x54,0x54,0x18    ; 'e'
        .db 0x00,0x08,0x7E,0x09,0x02    ; 'f'
        .db 0x18,0xA4,0xA4,0x9C,0x78    ; 'g'
        .db 0x7F,0x08,0x04,0x04,0x78    ; 'h'
        .db 0x00,0x44,0x7D,0x40,0x00    ; 'i'
        .db 0x20,0x40,0x40,0x3D,0x00    ; 'j'
        .db 0x7F,0x10,0x28,0x44,0x00    ; 'k'
        .db 0x00,0x41,0x7F,0x40,0x00    ; 'l'
        .db 0x7C,0x04,0x78,0x04,0x78    ; 'm'
        .db 0x7C,0x08,0x04,0x04,0x78    ; 'n'
        .db 0x38,0x44,0x44,0x44,0x38    ; 'o'
        .db 0xFC,0x18,0x24,0x24,0x18    ; 'p'
        .db 0x18,0x24,0x24,0x18,0xFC    ; 'q'
        .db 0x7C,0x08,0x04,0x04,0x08    ; 'r'
        .db 0x48,0x54,0x54,0x54,0x24    ; 's'
        .db 0x04,0x04,0x3F,0x44,0x24    ; 't'
        .db 0x3C,0x40,0x40,0x20,0x7C    ; 'u'
        .db 0x1C,0x20,0x40,0x20,0x1C    ; 'v'
        .db 0x3C,0x40,0x30,0x40,0x3C    ; 'w'
        .db 0x44,0x28,0x10,0x28,0x44    ; 'x'
        .db 0x4C,0x90,0x90,0x90,0x7C    ; 'y'
        .db 0x44,0x64,0x54,0x4C,0x44    ; 'z'
        .db 0x00,0x08,0x36,0x41,0x00    ; '{'
        .db 0x00,0x00,0x77,0x00,0x00    ; '|'
        .db 0x00,0x41,0x36,0x08,0x00    ; '}'
        .db 0x02,0x01,0x02,0x04,0x02    ; '~'
