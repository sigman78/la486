# Video modes that games and demos make themselves, by the VGA's registers: MODE=1 to 10 (0: the BIOS's mode BIOSMODE, for sim/shot.sh), one in each run (sim/vgamodes.sh). Each
# draws bands with a white frame on the outermost pixels and a diagonal, or an effect that changes registers in the middle of a picture.
        .include "common.inc"
        .macro  OUTW port, val
        mov     dx, \port
        mov     ax, \val
        out     dx, ax
        .endm
main:   mov     ax, 0x13
        .if     MODE == 9
        mov     ax, 3
        .elseif MODE == 0
        mov     ax, BIOSMODE                    # a mode of the BIOS, with letters in it
        .endif
        int     0x10
        push    0xA000
        pop     es
        cld
        .if     MODE == 0
        .include "vgatext.inc"
        .else
        .if     MODE < 9 && MODE != 7                   # planes instead of a chain
        OUTW    0x3C4, 0x0604
        .endif
        mov     dx, 0x3D4                               # registers 0-7 may be written
        mov     al, 0x11
        out     dx, al
        inc     dx
        in      al, dx
        and     al, 0x7F
        out     dx, al
        .ifdef  MISC
        OUTW    0x3C4, 0x0100
        mov     dx, 0x3C2
        mov     al, MISC
        out     dx, al
        OUTW    0x3C4, 0x0300
        .endif
        lea     si, regs
        mov     dx, 0x3D4
1:      lodsw
        cmp     ax, 0xFFFF
        je      1f
        out     dx, ax
        jmp     1b
1:
        .if     MODE < 9
        # colour N of the first 128: a bright one from its bits
        mov     dx, 0x3C8
        xor     al, al
        out     dx, al
        inc     dx
        xor     cx, cx
1:      mov     al, cl
        shl     al, 3
        and     al, 0x38
        out     dx, al
        mov     al, cl
        and     al, 0x38
        out     dx, al
        mov     al, cl
        shr     al, 1
        and     al, 0x38
        out     dx, al
        inc     cx
        cmp     cx, 255
        jb      1b
        mov     al, 63
        out     dx, al
        out     dx, al
        out     dx, al
        .if     MODE == 7
        .set    STRIDE, W
        .else
        .set    STRIDE, W / 4
        OUTW    0x3C4, 0x0F02
        .endif
        xor     di, di                                  # the bands: eight lines of one colour
        xor     bx, bx
1:      mov     al, bl
        shr     al, 3
        inc     ax
        and     al, 0x7F
        mov     ah, al
        mov     cx, STRIDE / 2
        rep stosw
        inc     bx
        cmp     bx, H
        jb      1b
        mov     al, 255                                 # the frame: first and last line, first and last pixel of a line
        xor     di, di
        mov     cx, STRIDE
        rep stosb
        mov     di, STRIDE * (H - 1)
        mov     cx, STRIDE
        rep stosb
        xor     bx, bx
2:      xor     cx, cx                                  # column 0
        call    dot
        mov     cx, W - 1
        call    dot
        mov     cx, bx
        cmp     cx, W
        jae     3f
        call    dot
3:      inc     bx
        cmp     bx, H
        jb      2b
        .endif
        .if     MODE == 8                               # two pages and a split: page 2 above, from its line 20 on, the start of page 1 below
        OUTW    0x3C4, 0x0F02
        mov     di, 16000
        mov     cx, 8000
        mov     ax, 0x0707
        rep stosw
        mov     di, 16000 + 80 * 100
        mov     cx, 40
        mov     ax, 0xFFFF
        rep stosw
        OUTW    0x3D4, (((16000 + 1600) >> 8) << 8 | 0x0C)
        OUTW    0x3D4, (((16000 + 1600) & 255) << 8 | 0x0D)
        OUTW    0x3D4, 0x2C18                           # line 300 of 400: 12Ch
        OUTW    0x3D4, 0x1F07
        OUTW    0x3D4, 0x0109
        .endif
        .if     MODE == 9                               # 160 x 100 in 16 colours: text of two lines, half blocks
        push    0xB800
        pop     es
        xor     di, di
        xor     bx, bx
1:      mov     cx, 80
2:      mov     al, 0xDE
        mov     ah, cl
        add     ah, bl
        stosw
        loop    2b
        inc     bx
        cmp     bx, 100
        jb      1b
        mov     dx, 0x3DA                               # 16 backgrounds instead of blinking
        in      al, dx
        mov     dx, 0x3C0
        mov     al, 0x30
        out     dx, al
        mov     al, 0x04
        out     dx, al
        .endif
        .endif
        SAY     "drawn\n"
        .if     MODE == 10                              # one colour, changed for every line
        cli
1:      mov     dx, 0x3DA
2:      in      al, dx
        test    al, 8
        jz      2b
2:      in      al, dx
        test    al, 8
        jnz     2b
        xor     bl, bl
3:      mov     dx, 0x3DA
2:      in      al, dx
        test    al, 1
        jnz     2b
2:      in      al, dx
        test    al, 1
        jz      2b
        mov     dx, 0x3C8
        xor     al, al
        out     dx, al
        inc     dx
        mov     al, bl
        and     al, 63
        out     dx, al
        mov     al, bl
        shr     al, 2
        out     dx, al
        xor     al, al
        out     dx, al
        inc     bl
        cmp     bl, 200
        jb      3b
        jmp     1b
        .endif
        .ifdef  SHOT
        cli
1:      mov     dx, 0x20B
        in      al, dx
        cmp     al, 0x57
        jne     1b
        out     dx, al
        call    shot_serve
        SAY     "goes on\n"
        .endif
        hlt
        jmp     . - 1
        .ifdef  SHOT
        .include "dos/shotcore.inc"
        .endif

        .if     MODE < 9 && MODE != 0
dot:    push    cx                                      # CX, BX in white
        mov     ax, STRIDE
        mul     bx
        mov     di, ax
        .if     MODE == 7
        add     di, cx
        .else
        mov     ax, cx
        shr     ax, 2
        add     di, ax
        and     cl, 3
        mov     ax, 0x0102
        shl     ah, cl
        mov     dx, 0x3C4
        out     dx, ax
        .endif
        mov     byte ptr es:[di], 255
        pop     cx
        ret
        .endif
regs:   .if     MODE == 1 || MODE == 8                  # 320x200 in planes
        .word   0x0014, 0xE317
        .elseif MODE == 2                               # 320x240, mode X
        .word   0x0D06, 0x3E07, 0x4109, 0xEA10, 0xAC11, 0xDF12, 0x0014, 0xE715, 0x0616, 0xE317
        .elseif MODE == 3                               # 320x400
        .word   0x4009, 0x0014, 0xE317
        .elseif MODE == 4                               # 320x480
        .word   0x0D06, 0x3E07, 0x4009, 0xEA10, 0xAC11, 0xDF12, 0x0014, 0xE715, 0x0616, 0xE317
        .elseif MODE == 5                               # 360x480
        .word   0x6B00, 0x5901, 0x5A02, 0x8E03, 0x5E04, 0x8A05, 0x0D06, 0x3E07, 0x4009, 0xEA10, 0xAC11, 0xDF12, 0x2D13, 0x0014, 0xE715, 0x0616, 0xE317
        .elseif MODE == 6                               # 360x240
        .word   0x6B00, 0x5901, 0x5A02, 0x8E03, 0x5E04, 0x8A05, 0x0D06, 0x3E07, 0x4109, 0xEA10, 0xAC11, 0xDF12, 0x2D13, 0x0014, 0xE715, 0x0616, 0xE317
        .elseif MODE == 7                               # 256x256, chained
        .word   0x5F00, 0x3F01, 0x4002, 0x8203, 0x4A04, 0x9A05, 0x2306, 0xB207, 0x0008, 0x6109, 0x0A10, 0xAC11, 0xFF12, 0x2013, 0x4014, 0x0715, 0x1A16, 0xA317
        .elseif MODE == 9
        .word   0x0109, 0x200A
        .endif
        .word   0xFFFF
