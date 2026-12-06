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
SP  = 0x81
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
ed_k4:  ; digit keys: code 0x01 = '0', 0x02..0x0A = '1'..'9'
        mov     a, r7
        jz      ed_loop
        clr     c
        subb    a, #0x0B
        jnc     ed_k5
        mov     a, r7
        dec     a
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
        jnb     MENUFLAG, eq_x
        ljmp    nm_draw             ; back to the new menu list
eq_x:   ljmp    MENU_EXIT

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
        lcall   aprs_line
        mov     r3, #0x01
        mov     r2, #>LINE
        mov     r1, #<LINE
        lcall   VAL_POS
        ljmp    VAL_DRAW
aprs_line:                          ; LINE = "CALL-SSID"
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
        ljmp    lput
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
        ; DRAWSTR takes RGB565 low byte first: fg lo, fg hi, bg lo, bg hi
        .db 0xFF,0xFF, 0x00,0x00     ; 0 white on black
        .db 0x00,0x00, 0xE0,0xFF     ; 1 black on yellow (cursor)
        .db 0xE0,0xFF, 0x00,0x00     ; 2 yellow on black
        .db 0xFF,0x07, 0x00,0x00     ; 3 cyan on black
        .db 0xFF,0xFF, 0x00,0xF8     ; 4 white on red (title)
        .db 0xF7,0xBD, 0x08,0x42     ; 5 light grey on dark grey (editor cell)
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
V_POPT  = 0x0FF6        ; (unused)
V_CNT   = 0x0FF8        ; packets decoded (lo, hi)
V_IDLE  = 0x0FFA        ; ticks since last sync / config (lo, hi)
V_FLAGS = 0x0FFC        ; b0 new packet, b1 list open, b2 receiving, b3 (unused),
                        ; b4 own BK4819 writes, b5 config dirty, b6 DTMF irq pending
V_MAGIC = 0x0FFD
V_STH   = 0x0FFE        ; last REG_02 status (hi, lo)

MENUFLAG = 0x34         ; bit 0x26.4 menu active
EDITFLAG = 0x29         ; bit 0x25.1 value edit
MODEFLAG = 0x58         ; bit 0x2B.0 other mode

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
        jb      MENUFLAG, mh_m
        mov     dptr, #V_MST        ; menu left by any path
        clr     a
        movx    @dptr, a
mh_m:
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
rh_pop: ret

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
sch_ok: mov     b, #5               ; glyph from the asset pack in SPI flash
        mul     ab
        add     a, #0x10
        mov     r2, a
        clr     a
        addc    a, b
        mov     r1, a
        push    0x04
        push    0x05
        lcall   glyph_load
        pop     0x05
        pop     0x04
        mov     r3, #5
        mov     r2, #7
        lcall   lcd_win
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
        mov     dph, #>GLYPH
        mov     r2, #1              ; row mask, top row first
sch_r:  mov     r3, #0              ; column
sch_x:  mov     a, r3
        cjne    a, #5, sch_g
        sjmp    sch_bg
sch_g:  add     a, #<GLYPH
        mov     dpl, a
        movx    a, @dptr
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
sp_end: ljmp    lcd_full

; sputs_c: code string at DPTR
sputs_c:
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        sjmp    sputs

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
        cjne    a, #0x08, rl_e      ; key 7 (code 0x08): SPI flash dump
        lcall   dump_mode
        lcall   list_draw
        ljmp    rl_loop
rl_e:   cjne    a, #0x0E, rl_m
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

; =====================================================================
;  6) SPI flash dump over the programming cable (UART, 38400 8N1)
;     APRS RX list -> key 7 -> MENU starts. Read only.
;     stream: "RT730DMP", JEDEC id[3], size[3] BE,
;             then blocks: 5A A5 addr[3] data[128] sum16[2] (sum of addr+data),
;             then "END!"
; =====================================================================
UART_TX = 0xDECB        ; R7 -> SBUF 0xEB, waits TI (SFR 0xEA bit1)
FL_READ = 0xBD35        ; addr R4..R7, dst gptr R3:R2:R1, len IRAM 0x75:0x76
SPI_X   = 0xD9BA        ; R7 out -> R7 in (bit-banged, CS = bit 0xC7)
FL_CS   = 0xC7
DBUF    = 0x0E40        ; 128 bytes
D_ADR   = 0x0EF0        ; addr hi, mid, lo
D_SUM   = 0x0EF3        ; hi, lo
DBLK    = 128

; small-font line: DPTR = code string, R4 = y, B = color
dm_line:
        push    0x04
        push    DPL
        push    DPH
        lcall   set_col
        pop     DPH
        pop     DPL
        pop     0x04
        mov     r5, #2
        mov     r0, #26
        ljmp    sputs_c

dm_key:                             ; wait for a new key press -> A
        lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        mov     r6, a
        mov     dptr, #LASTK
        movx    a, @dptr
        xch     a, r6
        movx    @dptr, a
        jz      dm_key
        cjne    r6, #0, dm_key
        ret

dump_mode:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #0
        mov     r3, #128
        lcall   FILL
        mov     b, #1
        mov     dptr, #dm_t0
        mov     r4, #2
        lcall   dm_line
        mov     b, #0
        mov     dptr, #dm_t1
        mov     r4, #20
        lcall   dm_line
        mov     b, #0
        mov     dptr, #dm_t2
        mov     r4, #30
        lcall   dm_line
        mov     b, #0
        mov     dptr, #dm_t3
        mov     r4, #40
        lcall   dm_line
        mov     b, #2
        mov     dptr, #dm_t4
        mov     r4, #60
        lcall   dm_line
        mov     b, #3
        mov     dptr, #dm_t5
        mov     r4, #100
        lcall   dm_line
        mov     dptr, #D_ADR
        clr     a
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a
dm_wp:  lcall   dm_prog
dm_w:   lcall   dm_key
        cjne    a, #0x0E, dm_w1
        ret
dm_w1:  mov     r7, a
        mov     dptr, #D_ADR
        cjne    a, #0x18, dm_w2
        sjmp    dm_up
dm_w2:  cjne    a, #0x1F, dm_w3
dm_up:  movx    a, @dptr
        cjne    a, #0x1F, dm_up1
        sjmp    dm_w
dm_up1: inc     a
        movx    @dptr, a
        sjmp    dm_wp
dm_w3:  cjne    a, #0x17, dm_w4
        sjmp    dm_dn
dm_w4:  cjne    a, #0x1E, dm_w5
dm_dn:  movx    a, @dptr
        jz      dm_w
        dec     a
        movx    @dptr, a
        sjmp    dm_wp
dm_w5:  mov     a, r7
        cjne    a, #0x0C, dm_w
        mov     b, #1
        mov     dptr, #dm_run
        mov     r4, #60
        lcall   dm_line
        ; JEDEC id -> DBUF[0..2]
        clr     FL_CS
        mov     r7, #0x9F
        lcall   SPI_X
        mov     r4, #0
dm_id:  mov     r7, #0xFF
        push    0x04
        lcall   SPI_X
        pop     0x04
        mov     a, #<DBUF
        add     a, r4
        mov     dpl, a
        mov     dph, #>DBUF
        mov     a, r7
        movx    @dptr, a
        inc     r4
        cjne    r4, #3, dm_id
        setb    FL_CS
        ; header
        mov     r4, #0
dm_h:   mov     dptr, #dm_magic
        mov     a, r4
        movc    a, @a+dptr
        lcall   dm_tx
        inc     r4
        cjne    r4, #8, dm_h
        mov     r4, #0
dm_h2:  mov     a, #<DBUF
        add     a, r4
        lcall   xget
        lcall   dm_tx
        inc     r4
        cjne    r4, #3, dm_h2
        mov     a, #0x20
        lcall   dm_tx
        clr     a
        lcall   dm_tx
        clr     a
        lcall   dm_tx
dm_blk: lcall   WDT
        ; progress every 4 KB
        mov     dptr, #D_ADR+1
        movx    a, @dptr
        anl     a, #0x0F
        jnz     dm_rd
        inc     dptr
        movx    a, @dptr
        jnz     dm_rd
        lcall   dm_prog
dm_rd:  mov     dptr, #D_ADR
        movx    a, @dptr
        mov     r5, a
        inc     dptr
        movx    a, @dptr
        mov     r6, a
        inc     dptr
        movx    a, @dptr
        mov     r7, a
        mov     r4, #0
        mov     r3, #0x01
        mov     r2, #>DBUF
        mov     r1, #<DBUF
        mov     0x75, #0
        mov     0x76, #DBLK
        lcall   FL_READ
        ; block: 5A A5 addr[3] data sum
        mov     a, #0x5A
        lcall   dm_tx
        mov     a, #0xA5
        lcall   dm_tx
        mov     dptr, #D_SUM
        clr     a
        movx    @dptr, a
        inc     dptr
        movx    @dptr, a
        mov     r4, #0
dm_ad:  mov     a, #<D_ADR
        add     a, r4
        lcall   xget
        lcall   dm_txs
        inc     r4
        cjne    r4, #3, dm_ad
        mov     r4, #0
dm_d:   mov     a, #<DBUF
        add     a, r4
        lcall   xget
        lcall   dm_txs
        inc     r4
        cjne    r4, #DBLK, dm_d
        mov     dptr, #D_SUM
        movx    a, @dptr
        lcall   dm_tx
        mov     dptr, #D_SUM+1
        movx    a, @dptr
        lcall   dm_tx
        ; addr += 128
        mov     dptr, #D_ADR+2
        movx    a, @dptr
        add     a, #DBLK
        movx    @dptr, a
        mov     dptr, #D_ADR+1
        movx    a, @dptr
        addc    a, #0
        movx    @dptr, a
        mov     dptr, #D_ADR
        movx    a, @dptr
        addc    a, #0
        movx    @dptr, a
        cjne    a, #0x20, dm_blk1
        sjmp    dm_end
dm_blk1:
        ljmp    dm_blk
dm_end: mov     r4, #0
dm_e:   mov     dptr, #dm_endm
        mov     a, r4
        movc    a, @a+dptr
        lcall   dm_tx
        inc     r4
        cjne    r4, #4, dm_e
        lcall   dm_prog
        mov     b, #1
        mov     dptr, #dm_done
        mov     r4, #60
        lcall   dm_line
dm_x:   lcall   dm_key
        cjne    a, #0x0E, dm_x
        ret

dm_prog:
        mov     r7, #0
        mov     a, #'0
        lcall   lput2
        mov     a, #'x
        lcall   lput2
        mov     r4, #0
dm_p:   mov     a, #<D_ADR
        add     a, r4
        lcall   xget
        push    ACC
        swap    a
        lcall   dm_hex
        pop     ACC
        lcall   dm_hex
        inc     r4
        cjne    r4, #3, dm_p
        clr     a
        lcall   lput2
        mov     b, #0
        lcall   set_col
        mov     r3, #0x01
        mov     r2, #>LINE
        mov     r1, #<LINE
        mov     r5, #2
        mov     r4, #80
        mov     r0, #9
        lcall   sputs
        mov     b, #3
        lcall   set_col
        mov     dptr, #dm_of
        mov     r4, #80
        mov     r5, #56
        mov     r0, #12
        ljmp    sputs_c
dm_magic:
        .ascii "RT730DMP"
dm_endm:
        .ascii "END!"
dm_t0:  .ascii "SPI FLASH DUMP (read only)"
        .db 0
dm_t1:  .ascii "Connect the cable, start"
        .db 0
dm_t2:  .ascii "RT730dump.exe on the PC,"
        .db 0
dm_t3:  .ascii "then press MENU here."
        .db 0
dm_t4:  .ascii "MENU:start  EXIT:cancel"
        .db 0
dm_t5:  .ascii "UP/DOWN: start, 64 KB step"
        .db 0
dm_run: .ascii "Sending... about 10 min"
        .db 0
dm_done:
        .ascii "DONE.  EXIT:back"
        .db 0
dm_of:  .ascii "/ 0x200000"
        .db 0

; =====================================================================
;  7) New menu: categories -> items (factory editors do the editing)
; =====================================================================
V_MST   = 0x0D00        ; 0 off, 1 categories, 2 items
V_MCAT  = 0x0D01        ; category cursor
V_MIT   = 0x0D02        ; item cursor
V_MTOP  = 0x0D03        ; first visible row
CAPDONE = 0x0D0F
V_MSG   = 0x0D0D        ; 1: a message is on screen
CAT_FM  = 7             ; icon that starts the FM broadcast radio
FM_KEY  = 0x779E        ; firmware: PF function "Radio" (FM radio on/off)
CAPBUF  = 0x0D10        ; 16 bytes
CAPF    = 0x3B          ; bit 27.3 (unused by firmware): capture, no LCD output
NROWS   = 5
ED_LOAD = 0x480F        ; firmware: load current value of item MENUIDX
ED_DRAW = 0x29BF        ; firmware: draw item screen (edit view with 2C.3)
SIDEKEY = 0xD867


; ---- 612A (factory browse redraw) -> our screen while in the menu ------
h_612a: jb      MENUFLAG, n6_m
        ret                         ; (factory list body 0x612D-0x62BD holds add-on code)
n6_m:   mov     dptr, #V_MST
        movx    a, @dptr
        jnz     nm_draw
        mov     a, #1               ; menu just opened: categories
        movx    @dptr, a
        clr     a
        mov     dptr, #V_MTOP
        movx    @dptr, a
        mov     dptr, #V_MCAT
        movx    a, @dptr
        anl     a, #7
        movx    @dptr, a
        lcall   nm_fixtop

; ---- full redraw -------------------------------------------------------
nm_draw:
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #1, nd_list
        ljmp    grid_draw
nd_list:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #36
        mov     r3, #92
        lcall   FILL
        mov     0x55, #0
        mov     0x56, #0xF8
        mov     r7, #0
        mov     r5, #18
        mov     r3, #18
        lcall   FILL
        ; title
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #1, nd_t2
        mov     dptr, #mn_title
        sjmp    nd_t3
nd_t2:  mov     dptr, #V_MCAT
        movx    a, @dptr
        lcall   cat_name
nd_t3:  mov     r5, #4
        mov     r4, #19
        mov     b, #4
        lcall   puts_code
        mov     r7, #0
nd_rl:  push    0x07
        lcall   nm_row
        pop     0x07
        inc     r7
        cjne    r7, #NROWS, nd_rl
        ret

; nm_row: draw row R7 of the visible page (full width: name padded, value right)
RY      = 0x0D04
RSEL    = 0x0D05
RIDX    = 0x0D06            ; list index of the row being drawn
nm_mark:                            ; only the selection marker of row R7
        mov     r0, #1
        sjmp    nr_0
nm_row: mov     r0, #0              ; whole row R7
nr_0:   mov     dptr, #V_MTOP
        movx    a, @dptr
        add     a, r7
        mov     r6, a               ; list index
        lcall   nm_count
        mov     b, a
        mov     a, r6
        clr     c
        subb    a, b
        jc      nr_in
        ret
nr_in:  mov     dptr, #RIDX
        mov     a, r6
        movx    @dptr, a
        mov     a, r7
        mov     b, #18
        mul     ab
        add     a, #38
        mov     dptr, #RY
        movx    @dptr, a
        lcall   nm_cursor
        xrl     a, r6
        mov     dptr, #RSEL
        movx    @dptr, a            ; 0 = selected
        push    0x00
        lcall   nr_col              ; marker: yellow block or black
        mov     dptr, #mk_sp
        lcall   nr_y0
        lcall   puts_code
        pop     0x00
        mov     a, r0
        jz      nr_f
        ret
nr_f:   mov     dptr, #RIDX         ; name
        movx    a, @dptr
        mov     r6, a
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #2, nr_nm
        mov     a, r6
        lcall   cat_item
        lcall   item_name
        sjmp    nr_b
nr_nm:  mov     a, r6
        lcall   cat_name
nr_b:   lcall   nr_y0
        mov     r5, #12
        mov     b, #0
        lcall   puts_code
        mov     dptr, #V_MST        ; value (items only)
        movx    a, @dptr
        cjne    a, #2, nr_r
        mov     dptr, #RIDX
        movx    a, @dptr
        lcall   cat_item
        lcall   item_value          ; -> R3:R2:R1, R3 = 0: none
        mov     a, r3
        jz      nr_r
        lcall   str_len
        jz      nr_r
        rl      a
        rl      a
        rl      a
        cpl     a
        add     a, #161             ; x = 160 - 8 * len
        push    ACC
        lcall   nr_y0
        pop     0x05
        mov     b, #3
        ljmp    puts
nr_r:   ret
nr_y0:  push    DPL                 ; R4 = row y, R5 = 0
        push    DPH
        mov     dptr, #RY
        movx    a, @dptr
        mov     r4, a
        mov     r5, #0
        pop     DPH
        pop     DPL
        ret

; ---- helpers --------------------------------------------------------------
; A = number of entries in the current list
nm_count:
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #2, nk_8
        mov     dptr, #V_MCAT
        movx    a, @dptr
        lcall   cat_ptr
        mov     r5, #0
nk_l:   mov     a, r5
        movc    a, @a+dptr
        cjne    a, #0xFF, nk_n
        mov     a, r5
        ret
nk_n:   inc     r5
        sjmp    nk_l
nk_8:   mov     a, #9
        ret

; item_value: A = item -> R3:R2:R1 string, R3 = 0 when nothing to show
item_value:
        mov     r7, a
        cjne    a, #11, iv_1
        lcall   aprs_line
        mov     r3, #0x01
        mov     r2, #>LINE
        mov     r1, #<LINE
        ret
iv_1:   cjne    a, #12, iv_2
        mov     dptr, #ST
        movx    a, @dptr
        mov     r3, #0x01
        mov     r2, #>ST
        mov     r1, #<ST
        jnz     iv_r
        mov     dptr, #rx_dash
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
iv_r:   ret
iv_2:   cjne    a, #22, iv_3        ; actions: no value
        sjmp    iv_no
iv_3:   cjne    a, #31, iv_4
        sjmp    iv_no
iv_4:   cjne    a, #32, iv_cap
iv_no:  mov     r3, #0
        ret
iv_cap: mov     dptr, #MENUIDX
        movx    a, @dptr
        push    ACC
        mov     a, r7
        movx    @dptr, a
        push    0x2C
        setb    CAPF
        lcall   ED_LOAD
        lcall   cap_draw
        pop     0x2C
        pop     ACC
        mov     dptr, #MENUIDX
        movx    @dptr, a
        ret
cap_trim:                           ; trim spaces -> R3:R2:R1
        mov     r1, #<CAPBUF
iv_l:   mov     dpl, r1
        mov     dph, #>CAPBUF
        movx    a, @dptr
        cjne    a, #0x20, iv_t
        inc     r1
        sjmp    iv_l
iv_t:   mov     r2, #>CAPBUF
        mov     r3, #0x01
        mov     a, #<CAPBUF+12
        mov     r0, a
iv_tl:  mov     a, r0
        clr     c
        subb    a, r1
        jc      iv_te
        mov     dpl, r0
        movx    a, @dptr
        jz      iv_tn
        cjne    a, #0x20, iv_te
        clr     a
        movx    @dptr, a
iv_tn:  dec     r0
        sjmp    iv_tl
iv_te:  ret

; keep the cursor row visible
nm_fixtop:
        lcall   nm_cursor
        mov     r6, a
        mov     dptr, #V_MTOP
        movx    a, @dptr
        mov     r5, a
        mov     a, r6
        clr     c
        subb    a, r5
        jnc     ft_1
        mov     a, r6               ; cursor above: top = cursor
        movx    @dptr, a
        ret
ft_1:   clr     c
        subb    a, #NROWS
        jc      ft_r
        mov     a, r6               ; cursor below: top = cursor - rows + 1
        add     a, #1-NROWS
        movx    @dptr, a
ft_r:   ret

; ---- keys while the menu is shown (replaces lcall 0xBF28 @0xB94A) ------
nm_browse:
        jnb     KEYDONE, nb_0
        ret
nb_0:   mov     dptr, #V_MST
        movx    a, @dptr
        jnz     nb_00
        ret
nb_00:
        mov     dptr, #KEY
        movx    a, @dptr
        mov     r7, a
        lcall   msg_chk             ; a key after a message: back to the list
        cjne    a, #0x12, nb_1
        ljmp    SIDEKEY
nb_1:   cjne    a, #0x18, nb_2
        sjmp    nb_nx
nb_2:   cjne    a, #0x1F, nb_3
nb_nx:  mov     r6, #1
        sjmp    nb_mv
nb_3:   cjne    a, #0x17, nb_4
        sjmp    nb_pv
nb_4:   cjne    a, #0x1E, nb_5
nb_pv:  mov     r6, #0xFF
nb_mv:  setb    KEYDONE
        lcall   nm_count
        mov     r5, a
        mov     dptr, #V_MST
        movx    a, @dptr
        mov     dptr, #V_MCAT
        cjne    a, #2, nb_m1
        mov     dptr, #V_MIT
nb_m1:  movx    a, @dptr
        mov     r4, a               ; old cursor
        add     a, r6
        cjne    a, #0xFF, nb_m2
        mov     a, r5               ; wrap to the end
        dec     a
nb_m2:  cjne    a, 0x05, nb_m3
        clr     a                   ; wrap to the start
nb_m3:  movx    @dptr, a
        mov     r6, a
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #1, nb_m4
        mov     a, r6               ; icon grid: move the frame, show the name
        push    ACC
        mov     a, r4
        mov     b, #0
        lcall   grid_frame
        pop     ACC
        push    ACC
        mov     b, #1
        lcall   grid_frame
        pop     ACC
        ljmp    grid_name
nb_m4:  mov     dptr, #V_MTOP
        movx    a, @dptr
        push    ACC                 ; old top
        push    0x04
        lcall   nm_fixtop
        pop     0x04
        pop     ACC
        mov     r5, a
        mov     dptr, #V_MTOP
        movx    a, @dptr
        xrl     a, r5
        jz      nb_part
        ljmp    nm_draw             ; page scrolled: full redraw
nb_part:
        mov     a, r4               ; old row, then new row
        clr     c
        subb    a, r5
        mov     r7, a
        push    0x05
        lcall   nm_mark
        pop     0x05
        lcall   nm_cursor
        clr     c
        subb    a, r5
        mov     r7, a
        ljmp    nm_mark
nb_5:   cjne    a, #0x0C, nb_6
        setb    KEYDONE
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #1, nb_edit
nb_open:
        mov     dptr, #V_MCAT
        movx    a, @dptr
        cjne    a, #CAT_FM, nb_op2
        ljmp    fm_go               ; FM radio icon: leave the menu, radio on/off
nb_op2: mov     dptr, #V_MST
        mov     a, #2               ; open category
        movx    @dptr, a
        clr     a
        mov     dptr, #V_MIT
        movx    @dptr, a
        mov     dptr, #V_MTOP
        movx    @dptr, a
        ljmp    nm_draw
nb_edit:
        mov     dptr, #V_MIT
        movx    a, @dptr
        lcall   cat_item
        mov     dptr, #MENUIDX
        movx    @dptr, a
        clr     KEYDONE
        lcall   menu_enter          ; APRS screens or factory editor
        setb    KEYDONE
        jb      EDITFLAG, nb_hl     ; editor is running: add the help line
        jnb     MENUFLAG, nb_r
        ljmp    nm_refused          ; editor refused: message or the list again
nb_6:   cjne    a, #0x0E, nb_7
        sjmp    nb_back
nb_7:   cjne    a, #0x13, nb_8
nb_back:
        setb    KEYDONE
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #2, nb_quit
        mov     a, #1
        movx    @dptr, a
        mov     dptr, #V_MTOP
        clr     a
        movx    @dptr, a
        lcall   nm_fixtop
        ljmp    nm_draw
nb_quit:
        lcall   BEEP
        ljmp    MENU_EXIT
nb_8:   mov     a, r7               ; digits 1..9 open a category
        clr     c
        subb    a, #2
        jc      nb_r
        cjne    a, #9, nb_9
nb_9:   jnc     nb_r
        mov     b, a
        mov     dptr, #V_MST
        movx    a, @dptr
        cjne    a, #1, nb_r
        mov     a, b
        mov     dptr, #V_MCAT
        movx    @dptr, a
        setb    KEYDONE
        mov     dptr, #V_MST
        sjmp    nb_open1
nb_r:   ret
nb_hl:  ljmp    ev_help
nb_open1:
        ljmp    nb_open


; ---- asset pack in SPI flash (0x1F0000, written by the installer) -------
PK_HI   = 0x1F
GLYPH   = 0x0D30            ; 16 bytes
V_PACK  = 0x0D0E            ; 0 unknown, 1 present, 2 missing

; glyph_load: 5 font bytes at pack offset R1:R2 -> GLYPH (box if no pack)
glyph_load:
        mov     dptr, #V_PACK
        movx    a, @dptr
        jnz     gl_k
        push    0x01
        push    0x02
        mov     r1, #0
        mov     r2, #0
        mov     r0, #8
        mov     r3, #<GLYPH
        lcall   fl_rd
        mov     r1, #0              ; compare with "RT730PK1"
        mov     r2, #1
gl_c:   mov     dptr, #pk_magic
        mov     a, r1
        movc    a, @a+dptr
        mov     r7, a
        mov     a, #<GLYPH
        add     a, r1
        mov     dpl, a
        mov     dph, #>GLYPH
        movx    a, @dptr
        xrl     a, r7
        jz      gl_n
        mov     r2, #2
gl_n:   inc     r1
        cjne    r1, #8, gl_c
        mov     a, r2
        mov     dptr, #V_PACK
        movx    @dptr, a
        pop     0x02
        pop     0x01
gl_k:   cjne    a, #1, gl_box
        mov     r0, #5
        mov     r3, #<GLYPH
        sjmp    fl_rd
gl_box: mov     r1, #0
gl_b:   mov     a, r1
        mov     dptr, #pk_box
        movc    a, @a+dptr
        mov     r7, a
        mov     a, #<GLYPH
        add     a, r1
        mov     dpl, a
        mov     dph, #>GLYPH
        mov     a, r7
        movx    @dptr, a
        inc     r1
        cjne    r1, #5, gl_b
        ret

; fl_rd: R0 bytes from SPI flash 0x1F:R1:R2 -> GLYPH (own bit-bang via SPI_X)
fl_rd:  lcall   fl_open
        lcall   fl_get
fl_cls: setb    FL_CS
        ret
fl_open:                            ; READ from 0x1F:R1:R2 (CS stays low)
        clr     FL_CS
        mov     r7, #0x03
        lcall   SPI_X
        mov     r7, #PK_HI
        lcall   SPI_X
        mov     a, r1
        mov     r7, a
        lcall   SPI_X
        mov     a, r2
        mov     r7, a
        ljmp    SPI_X
fl_get: mov     r1, #0              ; next R0 bytes -> XDATA 0x0D00 + R3
fr_l:   mov     r7, #0xFF
        lcall   SPI_X
        mov     a, r3
        add     a, r1
        mov     dpl, a
        mov     dph, #>GLYPH
        mov     a, r7
        movx    @dptr, a
        inc     r1
        djnz    r0, fr_l
        ret

pk_magic:
        .ascii "RT730PK1"
pk_box: .db 0x7F,0x41,0x41,0x41,0x7F

; ---- icon grid (category screen) ---------------------------------------
ICONPAL = 0x0D40            ; 32 bytes: 16 x RGB565 (hi, lo)

grid_draw:
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #18
        mov     r3, #110
        lcall   FILL
        mov     r6, #0
gd_l:   push    0x06
        mov     a, r6
        lcall   grid_xy             ; R5, R4 = cell
        inc     r5
        inc     r5
        inc     r4
        inc     r4
        pop     0x06
        push    0x06
        mov     a, r6
        lcall   icon_draw
        pop     0x06
        inc     r6
        cjne    r6, #9, gd_l
        lcall   nm_cursor
        push    ACC
        mov     b, #1
        lcall   grid_frame
        pop     ACC
        ; fall through
grid_name:                          ; A = category: name in row 3, right of the last icon
        push    ACC
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #40
        mov     r5, #90
        mov     r3, #36
        lcall   FILL
        pop     ACC
        lcall   cat_name
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        lcall   str_len
        rl      a
        rl      a
        cpl     a
        add     a, #101             ; x = 100 - 4 * len
        mov     r5, a
        mov     r4, #100
        mov     b, #2
        ljmp    puts

; grid_xy: A = cell -> R5 = x (40 * col + 2), R4 = y (18 + 36 * row): 4 + 4 + 1 cells
grid_xy:
        push    ACC
        anl     a, #3
        mov     b, #40
        mul     ab
        add     a, #2
        mov     r5, a
        pop     ACC
        rr      a
        rr      a
        anl     a, #3
        mov     b, #36
        mul     ab
        add     a, #18
        mov     r4, a
        ret

; grid_frame: A = cell, B = 1 yellow / 0 black (2 px frame, 36 x 36, around the icon)
grid_frame:
        push    b
        lcall   grid_xy
        pop     b
        mov     r3, #35             ; top
        mov     r2, #1
        lcall   rect
        mov     a, r4
        add     a, #34
        mov     r4, a
        lcall   rect                ; bottom
        mov     a, r4
        add     a, #-32
        mov     r4, a
        mov     r3, #1
        mov     r2, #31
        lcall   rect                ; left
        mov     a, r5
        add     a, #34
        mov     r5, a
        lcall   rect                ; right
        sjmp    lcd_full
; rect: R5, R4, R3 = w-1, R2 = h-1, B = 0 black / 1 yellow / 2 dark grey (keeps R2-R5, B)
rect:   mov     a, b
        rl      a
        mov     dptr, #rcol
        push    ACC
        movc    a, @a+dptr
        mov     r0, a
        pop     ACC
        inc     a
        movc    a, @a+dptr
        mov     r1, a
        lcall   lcd_win
        mov     a, r3
        inc     a
        mov     r7, a
        mov     a, r2
        inc     a
        mov     r6, a
rc_y:   push    0x07
rc_x:   mov     a, r0
        lcall   spi_b
        mov     a, r1
        lcall   spi_b
        djnz    r7, rc_x
        pop     0x07
        djnz    r6, rc_y
        ret
rcol:   .db 0x00,0x00, 0xFF,0xE0, 0x42,0x08

; the firmware only ever sets the window start, so restore the full window after our drawing
lcd_full:                           ; window back to the whole panel (0..159, 0..127)
        mov     r5, #0
        mov     r4, #0
        mov     r3, #159
        mov     r2, #127
; lcd_win: window x R5..R5+R3, y R4..R4+R2, then RAMWR (A, R7)
lcd_win:
        mov     r7, #0x2A
        lcall   LCD_CMD
        mov     a, r5
        lcall   lw_0
        mov     a, r5
        add     a, r3
        lcall   lw_0
        mov     r7, #0x2B
        lcall   LCD_CMD
        mov     a, r4
        lcall   lw_0
        mov     a, r4
        add     a, r2
        lcall   lw_0
        mov     r7, #0x2C
        ljmp    LCD_CMD
lw_0:   push    ACC                 ; 00, A
        mov     r7, #0
        lcall   LCD_DAT
        pop     ACC
        mov     r7, a
        ljmp    LCD_DAT


; icon_draw: A = icon, R5 = x, R4 = y (32 x 32, 4 bpp + palette from the pack)
icon_draw:
        mov     b, #0x22            ; pack offset 0x200 + icon * 0x220 (B:A = icon * 0x22)
        mul     ab
        mov     r6, a
        swap    a
        anl     a, #0xF0
        mov     r2, a
        mov     a, b
        swap    a
        mov     r7, a
        mov     a, r6
        swap    a
        anl     a, #0x0F
        orl     a, r7
        add     a, #0x02
        mov     r1, a
        push    0x04
        push    0x05
        lcall   fl_open
        mov     r0, #32
        mov     r3, #<ICONPAL
        lcall   fl_get
        pop     0x05
        pop     0x04
        mov     r3, #31
        mov     r2, #31
        lcall   lcd_win
        mov     r2, #32             ; rows (SPI_X destroys R5-R7)
id_r:   mov     r0, #16
        mov     r3, #<GLYPH
        lcall   fl_get
        mov     r4, #0
id_b:   mov     a, #<GLYPH
        add     a, r4
        mov     dpl, a
        mov     dph, #>GLYPH
        movx    a, @dptr
        push    ACC
        swap    a
        lcall   id_px
        pop     ACC
        lcall   id_px
        inc     r4
        cjne    r4, #16, id_b
        djnz    r2, id_r
        lcall   fl_cls
        ljmp    lcd_full
id_px:  anl     a, #0x0F            ; palette entry -> 2 bytes to the LCD
        rl      a
        add     a, #<ICONPAL
        mov     dpl, a
        mov     dph, #>ICONPAL
        movx    a, @dptr
        lcall   spi_b
        inc     dptr
        movx    a, @dptr
        ljmp    spi_b

; ---- data -----------------------------------------------------------
scol:   .db 0xFF,0xFF, 0x00,0x00     ; 0 white
        .db 0xFF,0xE0, 0x00,0x00     ; 1 yellow
        .db 0x07,0xFF, 0x00,0x00     ; 2 cyan
        .db 0x84,0x10, 0x00,0x00     ; 3 grey
pow10:  .db >10000,<10000, >1000,<1000, >100,<100, >10,<10, >1,<1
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
; =====================================================================
;  Code placed in factory routines that are no longer reachable
; =====================================================================
        .area   DEAD1 (ABS,CODE)
        .org    0x9A3A              ; was: menu browse digit jump (0x9A3A-0x9AF3)
; ---- LCD / drawing hooks (all LCD output goes through these) ----------
h_e1a7: jb      CAPF, h_ret
        clr     0x86
        clr     a
        ljmp    0xE1AA
h_e274: jb      CAPF, h_ret
        clr     a
        mov     0xED, a
        ljmp    0xE277
h_e019: jb      CAPF, h_ret
        clr     a
        mov     0xED, a
        ljmp    0xE01C
h_ab29: jb      CAPF, h_ret
        mov     0x52, r6
        mov     0x53, r7
        ljmp    0xAB2D
h_000e: jb      CAPF, h_ret         ; FILL
        mov     0x52, r7
        mov     0x53, r5
        ljmp    0x0012
h_ret:  ret

; text (DD03): in capture mode keep the selected value text
h_dd03: jb      CAPF, dc_0
        ljmp    dd_norm
dc_0:   mov     dptr, #CAPDONE
        movx    a, @dptr
        jnz     h_ret
        mov     a, 0x56
        cjne    a, #65, dc_1        ; value field (x 43, y 65)
        mov     a, r5
        cjne    a, #43, dc_1
        sjmp    dc_t
dc_1:   mov     a, 0x56             ; highlighted option (bg FFE0, y >= 39)
        clr     c
        subb    a, #39
        jc      h_ret
        mov     a, 0x59
        cjne    a, #0xE0, h_ret
        mov     a, 0x5A
        cjne    a, #0xFF, h_ret
dc_t:   mov     a, #1
        movx    @dptr, a
        mov     r4, #0
dc_c:   cjne    r3, #0xFF, dc_x
        mov     dph, r2
        mov     dpl, r1
        clr     a
        movc    a, @a+dptr
        sjmp    dc_g
dc_x:   cjne    r3, #0x01, dc_i
        mov     dph, r2
        mov     dpl, r1
        movx    a, @dptr
        sjmp    dc_g
dc_i:   mov     a, r1
        mov     r0, a
        mov     a, @r0
dc_g:   push    ACC
        mov     a, #<CAPBUF
        add     a, r4
        mov     dpl, a
        mov     dph, #>CAPBUF
        pop     ACC
        movx    @dptr, a
        jz      dc_e
        inc     r1
        cjne    r1, #0, dc_n
        inc     r2
dc_n:   inc     r4
        cjne    r4, #12, dc_c
        clr     a
        inc     dptr
        movx    @dptr, a
dc_e:   ret
nr_col: mov     dptr, #RSEL         ; B = colour scheme, A = 1 if selected
        movx    a, @dptr
        mov     b, #0
        jnz     nc_n
        mov     b, #1
        mov     a, #1
        ret
nc_n:   clr     a
        ret
; A = cursor of the current list
nm_cursor:
        mov     dptr, #V_MST
        movx    a, @dptr
        mov     dptr, #V_MCAT
        cjne    a, #2, nc_1
        mov     dptr, #V_MIT
nc_1:   movx    a, @dptr
        ret

        .area   DEAD2 (ABS,CODE)
        .org    0xB4A4              ; was: menu browse cursor move (0xB4A4-0xB520)
; DPTR = item list of category A
cat_ptr:
        rl      a
        mov     dptr, #cat_lists
        push    ACC
        movc    a, @a+dptr
        mov     b, a
        pop     ACC
        inc     a
        movc    a, @a+dptr
        mov     dpl, a
        mov     dph, b
        ret
; A = item index (factory menu number) of entry A in the current category
cat_item:
        push    ACC
        mov     dptr, #V_MCAT
        movx    a, @dptr
        lcall   cat_ptr
        pop     ACC
        movc    a, @a+dptr
        ret
; DPTR = name of category A
cat_name:
        mov     b, #12
        mul     ab
        add     a, #<cat_names
        mov     dpl, a
        clr     a
        addc    a, #>cat_names
        mov     dph, a
        ret
cat_lists:
        .db >cl_0,<cl_0, >cl_1,<cl_1, >cl_2,<cl_2, >cl_3,<cl_3
        .db >cl_4,<cl_4, >cl_5,<cl_5, >cl_6,<cl_6, >cl_7,<cl_7, >cl_7,<cl_7
cl_0:   .db 3, 4, 6, 7, 42, 19, 20, 8, 29, 14, 40, 15, 0xFF
cl_1:   .db 9, 10, 17, 0, 37, 38, 39, 41, 0xFF
cl_2:   .db 21, 22, 31, 32, 16, 0xFF
cl_3:   .db 5, 18, 26, 27, 28, 30, 0xFF
cl_4:   .db 1, 23, 24, 0xFF
cl_5:   .db 33, 34, 35, 36, 25, 0xFF
cl_6:   .db 11, 12, 0xFF
cl_7:   .db 2, 13, 0xFF             ; System (category 8; 7 is the FM radio icon)

        .area   DEAD3 (ABS,CODE)
        .org    0xBF28              ; was: menu browse key handler (0xBF28-0xBF8A)
; DPTR = English name of factory item A (13 bytes each at 0x0889)
item_name:
        cjne    a, #11, in_1
        mov     dptr, #nm_aprs
        ret
in_1:   cjne    a, #12, in_2
        mov     dptr, #nm_aprsrx
        ret
in_2:   mov     b, #13
        mul     ab
        add     a, #0x89
        mov     dpl, a
        mov     a, b
        addc    a, #0x08
        mov     dph, a
        ret
; A = length of string R3:R2:R1 (code or xdata), max 12
str_len:                            ; uses R6, DPTR
        mov     dph, r2
        mov     dpl, r1
        mov     r6, #0
sl_l:   mov     a, r6
        cjne    r3, #0xFF, sl_x
        movc    a, @a+dptr
        sjmp    sl_g
sl_x:   push    DPL
        add     a, dpl
        mov     dpl, a
        clr     a
        addc    a, dph
        mov     dph, a
        movx    a, @dptr
        pop     DPL
        mov     dph, r2
sl_g:   jz      sl_e
        inc     r6
        cjne    r6, #12, sl_l
sl_e:   mov     a, r6
        ret
; C = 1 while a value editor of the new menu is on screen (not capturing)
in_ed:  clr     c
        jb      CAPF, ie_r
        jnb     EDITFLAG, ie_r
        mov     dptr, #V_MST
        movx    a, @dptr
        xrl     a, #2
        jnz     ie_r
        setb    c
ie_r:   ret
; B786 (factory editor frame) -> our frame inside the new menu
h_b786: lcall   in_ed
        jc      hb_m
        mov     0x55, #0xF8
        ljmp    0xB789
hb_m:   ljmp    ev_frame

        .area   DEAD4 (ABS,CODE)
        .org    0xA693              ; was: FSK frequency copy receiver (0xA693-0xA729)
mn_title:
        .ascii "MENU"
        .db 0
mk_sp:  .ascii " "
        .db 0
nm_aprs:
        .ascii "APRS setup"
        .db 0
nm_aprsrx:
        .ascii "APRS RX"
        .db 0
cat_names:                          ; 12 bytes each
        .ascii "Radio / TX"
        .db 0,0
        .ascii "Tones/codes"
        .db 0
        .ascii "Channels"
        .db 0,0,0,0
        .ascii "Audio / VOX"
        .db 0
        .ascii "Display"
        .db 0,0,0,0,0
        .ascii "Keys / lock"
        .db 0
        .ascii "APRS"
        .db 0,0,0,0,0,0,0,0
        .ascii "FM Radio"
        .db 0,0,0,0
        .ascii "System"
        .db 0,0,0,0,0,0

        .area   DEAD5 (ABS,CODE)
        .org    0xCFF6              ; was: frequency copy packet check (0xCFF6-0xD038)
; dm_txs: send A and add to D_SUM (16 bit)
dm_txs: push    ACC
        mov     dptr, #D_SUM+1
        movx    a, @dptr
        mov     r6, a
        pop     ACC
        push    ACC
        add     a, r6
        movx    @dptr, a
        mov     dptr, #D_SUM
        movx    a, @dptr
        addc    a, #0
        movx    @dptr, a
        pop     ACC
dm_tx:  mov     r7, a               ; UART_TX destroys A, R6, R7
        ljmp    UART_TX

t_vfo:  .ascii "VFO mode only"
        .db 0
t_ch:   .ascii "CH mode only"
        .db 0

; progress "0xHHHHHH / 0x200000" at y = 80
dm_hex: anl     a, #0x0F
        add     a, #0x90
        da      a
        addc    a, #0x40
        da      a
        ljmp    lput2


        .area   DEAD6 (ABS,CODE)
        .org    0x06B0              ; was: Chinese menu item names (0x06B0-0x0888, no longer used)
; =====================================================================
;  8) Value editors in the new style (replace the factory item screen)
;     toggle / bar / position cells, value text, title bar, help line
; =====================================================================
OPTIDX  = 0x0C21            ; firmware: option being edited
OPTMAX  = 0x0AB8            ; firmware table: highest option index per item
E_CUR   = 0x0D07
E_N     = 0x0D08            ; number of options
E_W     = 0x0D09            ; cell pitch
E_J     = 0x0D0A
E_BAR   = 0x0D0B            ; 1: fill cells up to the value (level items)
E_X0    = 0x0D0C            ; x of the first cell
CELL_Y  = 74

h_29bf: lcall   in_ed
        jnc     z_orig
        mov     dptr, #MENUIDX
        movx    a, @dptr
        mov     dptr, #ed_spec      ; items with their own factory editor
        lcall   in_list
        jnc     ev_go
z_orig: mov     dptr, #MENUIDX
        ljmp    0x29C2
ev_go:  jnb     0x63, ev_part       ; 2C.3: whole screen
        lcall   ev_frame
        mov     dptr, #MENUIDX
        movx    a, @dptr
        lcall   item_name
        mov     r5, #4
        mov     r4, #19
        mov     b, #4
        lcall   puts_code
ev_part:
        mov     dptr, #MENUIDX
        movx    a, @dptr
        push    ACC
        mov     dptr, #ed_bars
        lcall   in_list
        clr     a
        rlc     a
        mov     dptr, #E_BAR
        movx    @dptr, a
        pop     ACC
        mov     dptr, #OPTMAX
        movc    a, @a+dptr
        inc     a
        mov     dptr, #E_N
        movx    @dptr, a
        mov     b, a
        mov     a, #152
        div     ab
        mov     dptr, #E_W
        movx    @dptr, a
        mov     a, b                ; centre the row of cells
        clr     c
        rrc     a
        add     a, #5
        mov     dptr, #E_X0
        movx    @dptr, a
        mov     dptr, #OPTIDX
        movx    a, @dptr
        mov     dptr, #E_CUR
        movx    @dptr, a
        clr     a                   ; cells
ev_c:   mov     dptr, #E_J
        movx    @dptr, a
        lcall   ev_geo
        mov     a, r4
        add     a, #-3
        mov     r3, a
        mov     r4, #CELL_Y
        mov     r2, #19
        lcall   rect
        lcall   ev_next
        jc      ev_c
        lcall   lcd_full
        mov     dptr, #E_N          ; labels inside the cells (up to 3 options)
        movx    a, @dptr
        clr     c
        subb    a, #4
        jnc     ev_v
        clr     a
ev_l:   mov     dptr, #E_J
        movx    @dptr, a
        lcall   opt_text
        lcall   str_len
        rl      a
        rl      a
        push    ACC
        lcall   ev_geo
        mov     a, r4
        add     a, #-2
        clr     c
        rrc     a
        add     a, r5
        pop     0x07
        clr     c
        subb    a, r7
        mov     r5, a
        mov     r4, #CELL_Y+2
        mov     a, b
        cjne    a, #2, ev_s
        mov     b, #5
ev_s:   lcall   puts
        lcall   ev_next
        jc      ev_l
ev_v:   mov     0x55, #0            ; value text, centred
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #46
        mov     r3, #20
        lcall   FILL
        mov     dptr, #E_CUR
        movx    a, @dptr
        lcall   opt_text            ; also puts the option index back
        lcall   str_len
        rl      a
        rl      a
        cpl     a
        add     a, #81
        mov     r5, a
        mov     r4, #48
        mov     b, #2
        ljmp    puts

; text outside capture: the value of the factory special editors in yellow
dd_norm:
        mov     a, 0x56
        cjne    a, #65, dn_o
        mov     a, 0x57             ; only plain white text (not a cursor)
        anl     a, 0x58
        cpl     a
        jnz     dn_o
        lcall   in_ed
        jnc     dn_o
        mov     0x57, #0xE0
        mov     0x58, #0xFF
dn_o:   mov     dptr, #0x0A5C
        ljmp    0xDD06

; editor frame: red title bar, black body, help line (title text is drawn by the caller)
ev_frame:
        mov     0x55, #0
        mov     0x56, #0xF8
        mov     r7, #0
        mov     r5, #18
        mov     r3, #18
        lcall   FILL
        mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #36
        mov     r3, #92
        ljmp    FILL
; help line (drawn from the key handler: keeps the stack shallow)
ev_help:
        mov     b, #3
        lcall   set_col
        mov     dptr, #ed_help
        mov     r5, #11
        mov     r4, #114
        mov     r0, #23
        ljmp    sputs_c

; next cell: E_J + 1 -> A, C = 1 while below E_N
ev_next:
        mov     dptr, #E_N
        movx    a, @dptr
        mov     r7, a
        mov     dptr, #E_J
        movx    a, @dptr
        inc     a
        mov     r6, a
        clr     c
        subb    a, r7
        mov     a, r6
        ret

; cell E_J: R4 = pitch, R5 = x, B = 1 lit / 2 dark (keeps R0-R3)
ev_geo: mov     dptr, #E_W
        movx    a, @dptr
        mov     r4, a
        mov     b, a
        mov     dptr, #E_J
        movx    a, @dptr
        mov     r6, a
        mul     ab
        mov     r5, a
        mov     dptr, #E_X0
        movx    a, @dptr
        add     a, r5
        mov     r5, a
        mov     dptr, #E_CUR
        movx    a, @dptr
        mov     r7, a
        mov     b, #2
        mov     dptr, #E_BAR
        movx    a, @dptr
        jz      eg_dot
        mov     a, r7
        clr     c
        subb    a, r6
        jc      eg_r
        sjmp    eg_on
eg_dot: mov     a, r7
        xrl     a, r6
        jnz     eg_r
eg_on:  mov     b, #1
eg_r:   ret

; opt_text: A = option -> R3:R2:R1 its text, taken from the factory screen (no LCD output)
opt_text:
        mov     dptr, #OPTIDX
        movx    @dptr, a
cap_draw:
        mov     dptr, #CAPDONE
        clr     a
        movx    @dptr, a
        mov     dptr, #CAPBUF
        movx    @dptr, a
        push    0x2C
        setb    CAPF
        setb    0x63
        lcall   ED_DRAW
        clr     CAPF
        pop     0x2C
        ljmp    cap_trim

; in_list: C = 1 when A is in the 0xFF-terminated code list at DPTR (uses R7)
in_list:
        mov     r7, a
il_l:   clr     a
        movc    a, @a+dptr
        inc     dptr
        cjne    a, #0xFF, il_c
        clr     c
        ret
il_c:   xrl     a, r7
        jnz     il_l
        setb    c
        ret

ed_spec:                            ; CTCSS/DCS, offset, name edit, store/delete, ID code
        .db 9, 10, 19, 22, 31, 32, 38, 0xFF
ed_bars:                            ; levels: TX power, SQL, TOT, VOX gain/delay, TX delay/speed
        .db 3, 4, 14, 26, 27, 40, 41, 0xFF
ed_help:
        .ascii "MENU:save  EXIT:cancel"
        .db 0

        .area   DEAD7 (ABS,CODE)
        .org    0x612D              ; was: factory menu list drawing (0x612D-0x62BD, only reached from 0x612A)
; ---- start screen: "by SP2KMO" (bold, 91 x 14, 1 bpp bit stream) under the Radtel logo
; replaces the 1.5 s delay at the end of the logo routine (0xB19D), so it shows with the logo
BY_W    = 91
BY_H    = 14
BY_N    = 160             ; bytes; the last bits fall into one spare white row
boot_by:
        mov     r5, #80-BY_W/2      ; logo: x 15-145, y 46-79
        mov     r4, #90
        mov     r3, #BY_W-1
        mov     r2, #BY_H
        lcall   lcd_win
        mov     dptr, #by_bmp
        mov     r2, #BY_N
bb_b:   clr     a
        movc    a, @a+dptr
        inc     dptr
        mov     r1, a
        mov     r3, #8
bb_p:   mov     a, r1
        rlc     a
        mov     r1, a
        jc      bb_k
        mov     a, #0xFF            ; white
        lcall   spi_b
        mov     a, #0xFF
        sjmp    bb_s
bb_k:   clr     a                   ; black
        lcall   spi_b
        clr     a
bb_s:   lcall   spi_b
        djnz    r3, bb_p
        djnz    r2, bb_b
        lcall   lcd_full
        mov     r7, #0xDC           ; the logo routine's own 1.5 s delay
        mov     r6, #0x05
        ljmp    0xDE97
by_bmp:
        .db 0x70,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x0E
        .db 0x00,0x00,0x03,0xE3,0xF8,0x7C,0x38,0xE7,0x87,0x87,0xE1,0xC0
        .db 0x00,0x01,0xC4,0x73,0x91,0xC7,0x38,0xF0,0xF1,0xCE,0x3F,0x9C
        .db 0x70,0x30,0x0E,0x38,0x18,0xEE,0x1F,0x3E,0x70,0xE7,0x39,0x8C
        .db 0x07,0x01,0xC7,0x03,0x1F,0x83,0xE7,0xCE,0x1C,0xE3,0x39,0x80
        .db 0xFE,0x38,0xE0,0xE3,0xE0,0x77,0xB9,0x83,0x9C,0x63,0x70,0x0F
        .db 0xE7,0x38,0x38,0x7E,0x0E,0xF7,0x30,0x73,0x8C,0x6C,0x00,0x3C
        .db 0xFE,0x0E,0x0F,0xE1,0xDC,0xE7,0x0E,0x71,0x8F,0x80,0x03,0x9C
        .db 0x03,0x81,0xDE,0x39,0x9C,0xE1,0xCE,0x70,0xF0,0x08,0x73,0x80
        .db 0x60,0x39,0xE7,0x03,0x8E,0x71,0xFC,0x1C,0x01,0xFC,0x70,0x1F
        .db 0xE7,0x1E,0xE0,0x70,0xFC,0x00,0x03,0x80,0x00,0x00,0x00,0x00
        .db 0x00,0x00,0x00,0x00,0x00,0x00,0x60,0x00,0x00,0x00,0x00,0x00
        .db 0x00,0x00,0x00,0x00,0x00,0x3C,0x00,0x00,0x00,0x00,0x00,0x00
        .db 0x00,0x00,0x00,0x00

; ---- FM broadcast radio --------------------------------------------------
; 0x5540 (channel check while FM plays): with SQL 0 the squelch is always open,
; so "FM DualWatch" would stop the FM radio at once -> no channel watch then
h_5540: jnb     0x6E, h55_rx        ; FM radio off: normal channel check
        mov     dptr, #0x0242
        movx    a, @dptr
        jnb     0xE3, h55_sk        ; FM DualWatch (FM-RX) off
        mov     dptr, #0x0249       ; SQL level
        movx    a, @dptr
        jz      h55_sk
h55_rx: ljmp    0x554D
h55_sk: ljmp    0x5712
; main screen keys (replaces lcall 0x5350 @0xB953): EXIT turns the FM radio off
ms_key: jnb     0x6E, mk_o
        jb      KEYDONE, mk_o
        mov     dptr, #KEY
        movx    a, @dptr
        cjne    a, #0x0E, mk_o
        ljmp    FM_KEY
mk_o:   ljmp    0x5350

; ---- FM radio icon ----------------------------------------------------
; like the PF key: wait until the key is released, then act. While FM plays
; with bit 0x2D.7 set, the firmware turns it off again on any key still held (0xB922).
fm_go:  lcall   WDT
        lcall   KEYSCAN
        lcall   0x237A              ; C = 1: no key pressed
        jnc     fm_go
        lcall   MENU_EXIT
        ljmp    FM_KEY

; ---- editor refused by the firmware (VFO-only / channel-only items) -----
nm_refused:
        mov     dptr, #MENUIDX
        movx    a, @dptr
        mov     dptr, #ed_mode
        lcall   in_list
        jc      nf_m
        ljmp    nm_draw
nf_m:   lcall   ev_frame
        mov     dptr, #MENUIDX
        movx    a, @dptr
        lcall   item_name
        mov     r5, #4
        mov     r4, #19
        mov     b, #4
        lcall   puts_code
        mov     dptr, #MENUIDX
        movx    a, @dptr
        mov     dptr, #t_vfo
        cjne    a, #22, nf_1
        mov     dptr, #t_ch
nf_1:   mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        lcall   str_len
        rl      a
        rl      a
        cpl     a
        add     a, #81
        mov     r5, a
        mov     r4, #56
        mov     b, #2
        lcall   puts
        mov     dptr, #V_MSG
        mov     a, #1
        movx    @dptr, a
        ret
; A = key (also in R7): after a message any key redraws the list and ends the key handler
msg_chk:
        jz      mc_r
        mov     dptr, #V_MSG
        movx    a, @dptr
        jz      mc_a
        clr     a
        movx    @dptr, a
        setb    KEYDONE
        dec     SP
        dec     SP
        ljmp    nm_draw
mc_a:   mov     a, r7
mc_r:   ret
ed_mode:                            ; STEP, Offset, SD: VFO only; Name edit: channels only
        .db 7, 19, 20, 22, 0xFF

