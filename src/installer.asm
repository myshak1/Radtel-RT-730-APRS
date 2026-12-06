; =====================================================================
;  RT-730 (FW 250731) asset installer by SP2KMO
;  Writes the asset pack (fonts, icons; stored RLE-packed) to the SPI flash at 0x1F0000,
;  verifies it, then the radio starts normally.
;  Image = original firmware + this code; only hook: 0x7DFB.
; =====================================================================
        .module installer
        .area   INST (ABS,CODE)
        .org    0xE330

WDT       = 0xE295
KEYSCAN   = 0x58E7
DRAWSTR   = 0xDD03
FILL      = 0x000E
MAIN_DRAW = 0x7F7C
FL_READ   = 0xBD35      ; addr R4..R7, dst gptr R3:R2:R1, len IRAM 0x75:0x76
FL_PROG   = 0xBC61      ; addr R4..R7, src gptr R3:R2:R1, len IRAM 0x41:0x42 (<= 256, one page)
FL_ERASE  = 0xC3AE      ; sector number R4..R7 (4 KB)
KEY       = 0x0C25
DONE      = 0x3B        ; bit 27.3 (cleared at reset by the startup code)
PBUF      = 0x0E00      ; 256 bytes: unpacked page
RBUF      = 0x0F00      ; 256 bytes: read back
Z_SRC     = 0x0D00      ; packed stream pointer (hi, lo)
Z_CNT     = 0x0D02      ; bytes left in the current block
Z_RUN     = 0x0D03      ; 0 literal block, else run
Z_VAL     = 0x0D04      ; run byte
Z_PG      = 0x0D05      ; page
PK_SEC    = 0xF0        ; sectors 0x1F0, 0x1F1 -> 0x1F0000..0x1F1FFF
ACC       = 0xE0
DPL       = 0x82
DPH       = 0x83

; ---- main loop hook (replaces lcall 0xE2A9 @0x7DFB) ---------------------
inst_hook:
        lcall   0xE2A9
        jnb     DONE, inst
        ret
inst:   setb    DONE
        lcall   cls
        mov     dptr, #t_title
        mov     r4, #20
        mov     b, #1
        lcall   line
        mov     dptr, #t_info
        mov     r4, #44
        mov     b, #0
        lcall   line
        mov     dptr, #t_keys
        mov     r4, #70
        mov     b, #0
        lcall   line
in_k:   lcall   key
        cjne    a, #0x0E, in_k1
        ljmp    in_out
in_k1:  cjne    a, #0x0C, in_k
        mov     dptr, #t_work
        mov     r4, #96
        mov     b, #1
        lcall   line
        ; erase 2 sectors
        mov     r7, #PK_SEC
        lcall   erase
        mov     r7, #PK_SEC+1
        lcall   erase
        ; pages of 256 bytes: unpack (RLE) -> XDATA, program, read back, compare
        mov     dptr, #Z_SRC
        mov     a, #>pack
        movx    @dptr, a
        inc     dptr
        mov     a, #<pack
        movx    @dptr, a
        clr     a
        mov     dptr, #Z_CNT
        movx    @dptr, a
        mov     dptr, #Z_PG
        movx    @dptr, a
in_p:   lcall   WDT
        mov     r5, #0
in_u:   lcall   unrle
        mov     dph, #>PBUF
        mov     dpl, r5
        movx    @dptr, a
        inc     r5
        mov     a, r5
        jnz     in_u
        mov     dptr, #Z_PG
        movx    a, @dptr
        mov     r6, a
        mov     0x41, #1
        mov     0x42, #0
        mov     r1, #0
        mov     r2, #>PBUF
        mov     r3, #0x01
        mov     r4, #0
        mov     r5, #0x1F
        mov     r7, #0
        lcall   FL_PROG
        lcall   WDT
        mov     dptr, #Z_PG
        movx    a, @dptr
        mov     r6, a
        mov     r7, #0
        mov     r5, #0x1F
        mov     r4, #0
        mov     r3, #0x01
        mov     r2, #>RBUF
        mov     r1, #0
        mov     0x75, #1
        mov     0x76, #0
        lcall   FL_READ
        mov     r0, #0
in_c:   mov     dph, #>PBUF
        mov     dpl, r0
        movx    a, @dptr
        mov     r7, a
        mov     dph, #>RBUF
        movx    a, @dptr
        xrl     a, r7
        jnz     in_bad
        inc     r0
        cjne    r0, #0, in_c
        mov     dptr, #Z_PG
        movx    a, @dptr
        inc     a
        movx    @dptr, a
        cjne    a, #NPAGES, in_p
        mov     dptr, #t_ok
        sjmp    in_res
in_bad: mov     dptr, #t_err
in_res: mov     r4, #96
        mov     b, #1
        lcall   line
        mov     dptr, #t_next
        mov     r4, #112
        mov     b, #0
        lcall   line
in_w:   lcall   key
        cjne    a, #0x0E, in_w
in_out: lcall   cls
        ljmp    MAIN_DRAW

; unrle: next byte of the packed data -> A (control byte: bit7 = run of
; (c & 0x7F) + 1 copies of the next byte, else (c + 1) literal bytes)
unrle:  mov     dptr, #Z_CNT
        movx    a, @dptr
        jnz     ur_h
        lcall   zget
        mov     b, a
        anl     a, #0x7F
        inc     a
        mov     dptr, #Z_CNT
        movx    @dptr, a
        mov     a, b
        anl     a, #0x80
        mov     dptr, #Z_RUN
        movx    @dptr, a
        jz      ur_h
        lcall   zget
        mov     dptr, #Z_VAL
        movx    @dptr, a
ur_h:   mov     dptr, #Z_CNT
        movx    a, @dptr
        dec     a
        movx    @dptr, a
        mov     dptr, #Z_RUN
        movx    a, @dptr
        jz      zget
        mov     dptr, #Z_VAL
        movx    a, @dptr
        ret
; zget: next byte of the packed stream (code) -> A
zget:   mov     dptr, #Z_SRC
        movx    a, @dptr
        mov     r6, a
        inc     dptr
        movx    a, @dptr
        mov     r7, a
        add     a, #1
        movx    @dptr, a
        jnc     zg_1
        mov     dptr, #Z_SRC
        mov     a, r6
        inc     a
        movx    @dptr, a
zg_1:   mov     dph, r6
        mov     dpl, r7
        clr     a
        movc    a, @a+dptr
        ret

; erase sector 0x100 + R7 (0x1F0, 0x1F1)
erase:  mov     r6, #0x01
        mov     r5, #0
        mov     r4, #0
        lcall   WDT
        ljmp    FL_ERASE

cls:    mov     0x55, #0
        mov     0x56, #0
        mov     r7, #0
        mov     r5, #0
        mov     r3, #128
        ljmp    FILL

; line: DPTR = code string, R4 = y, B = 1 yellow / 0 white (on black), x = 4
line:   mov     0x56, r4
        mov     0x57, #0xFF
        mov     0x58, #0xFF
        mov     a, b
        jz      ln_w
        mov     0x57, #0xE0
ln_w:   mov     0x59, #0
        mov     0x5A, #0
        mov     r3, #0xFF
        mov     r2, dph
        mov     r1, dpl
        mov     r5, #4
        ljmp    DRAWSTR

; key: wait for a new key press -> A
key:    lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        jnz     key
ky_p:   lcall   WDT
        lcall   KEYSCAN
        mov     dptr, #KEY
        movx    a, @dptr
        jz      ky_p
        ret

t_title: .ascii "ASSET INSTALLER"
        .db 0
t_info: .ascii "RT-730 menu data"
        .db 0
t_keys: .ascii "MENU:write EXIT:skip"
        .db 0
t_work: .ascii "Writing...         "
        .db 0
t_ok:   .ascii "OK, verified.      "
        .db 0
t_err:  .ascii "ERROR - try again  "
        .db 0
t_next: .ascii "Now flash firmware"
        .db 0

        .include "pack.inc"     ; NPAGES = ...; pack: RLE stream (unpacked size = NPAGES * 256)
