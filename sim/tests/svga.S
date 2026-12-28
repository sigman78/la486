# The VESA modes of 640x480 (sim/svga.sh). MODE=0x101 (256 colours) or 0x111 (65,536), +0x4000: through the linear frame buffer in place of the
# window, +0x8000: the BIOS does not clear the memory. Asks the BIOS for its modes, draws a pattern in which every pixel is known (sim/svga.py draws
# the same), reads it back, says "drawn" and then copies memory for ever: the picture has to stay whole. TEXT=1: goes back to text instead.
# FLIP=1: draws below the visible part and shows that with 4F07h. BANK=n is the first one written to then.
        .include "common.inc"
        .ifndef FLIP
        .set    FLIP, 0
        .endif
        .set    DEEP, MODE >> 4 & 1                     # two bytes a pixel
        .set    LINE, 640 << DEEP
        .set    BUF, 0x1000                             # segment of the BIOS's answers, and of one line
main:   push    BUF
        pop     es
        cld
        xor     di, di                                  # what is there?
        mov     dword ptr es:[0], 0x32454256
        mov     ax, 0x4F00
        int     0x10
        cmp     ax, 0x004F
        MUST    e, 1
        cmp     dword ptr es:[0], 0x41534556            # "VESA"
        MUST    e, 2
        cmp     word ptr es:[0x12], 28                  # 1.75 MB
        MUST    e, 3
        lfs     si, es:[0x0E]
        cmp     dword ptr fs:[si], 0x01110101           # these two modes and no other
        MUST    e, 4
        cmp     word ptr fs:[si + 4], 0xFFFF
        MUST    e, 5
        mov     cx, 0x103
        mov     ax, 0x4F01
        int     0x10
        cmp     ax, 0x004F
        MUST    ne, 6
        mov     bx, 0x103
        mov     ax, 0x4F02
        int     0x10
        cmp     ax, 0x004F
        MUST    ne, 7
        mov     cx, MODE & 0x1FF
        mov     ax, 0x4F01
        int     0x10
        cmp     ax, 0x004F
        MUST    e, 8
        cmp     word ptr es:[0x10], LINE
        MUST    e, 9
        cmp     dword ptr es:[0x28], 0xE0000000
        MUST    e, 10
        mov     bx, MODE
        mov     ax, 0x4F02
        int     0x10
        cmp     ax, 0x004F
        MUST    e, 11
        mov     ax, 0x4F03
        int     0x10
        cmp     bx, MODE                                # with bit 15, if the memory was not cleared
        MUST    e, 12
        SAY     "mode set\n"

        .if     DEEP == 0                               # colour i: red bits 7-5, green 4-2, blue 1-0
        mov     dx, 0x3C8
        xor     al, al
        out     dx, al
        inc     dx
        xor     cx, cx
1:      mov     al, cl
        shr     al, 5
        shl     al, 3
        out     dx, al
        mov     al, cl
        shl     al, 1
        and     al, 0x38
        out     dx, al
        mov     al, cl
        and     al, 3
        shl     al, 4
        out     dx, al
        inc     cl
        jnz     1b
        .endif
        xor     di, di                                  # one line: pixel x is x, or 41h * x
        xor     cx, cx
        .if     DEEP
1:      imul    ax, cx, 0x41
        stosw
        .else
1:      mov     al, cl
        stosb
        .endif
        inc     cx
        cmp     cx, 640
        jb      1b

        .if     MODE & 0x4000                           # 4 GB for ES in real mode
        cli
        lgdt    gdt
        mov     eax, cr0
        or      al, 1
        mov     cr0, eax
        jmp     1f
1:      mov     bx, 8
        mov     fs, bx
        and     al, 0xFE
        mov     cr0, eax
        jmp     1f
1:      xor     ax, ax
        mov     fs, ax
        sti
        mov     edi, 0xE0000000 + FLIP * LINE * 480
        .else
        push    0xA000
        pop     fs
        mov     edi, (FLIP * LINE * 480) & 0xFFFF
        mov     word ptr bank, (FLIP * LINE * 480) >> 16
        call    window
        .endif
        push    BUF
        pop     gs
        xor     bp, bp                                  # the line
2:      call    colour                                  # EBX: what it is mixed with
        xor     si, si
3:      mov     eax, gs:[si]
        xor     eax, ebx
        call    put
        add     si, 4
        cmp     si, LINE
        jb      3b
        inc     bp
        cmp     bp, 480
        jb      2b
        SAY     "written\n"
        .if     MODE & 0x4000                           # read back
        mov     edi, 0xE0000000 + FLIP * LINE * 480
        .else
        mov     edi, (FLIP * LINE * 480) & 0xFFFF
        mov     word ptr bank, (FLIP * LINE * 480) >> 16
        call    window
        .endif
        xor     bp, bp
2:      call    colour
        xor     si, si
3:      mov     ecx, gs:[si]
        xor     ecx, ebx
        cmp     ecx, fs:[edi]
        MUST    e, 13
        call    next
        add     si, 4
        cmp     si, LINE
        jb      3b
        add     bp, 7                                   # every seventh line is enough
        add     edi, LINE * 6
        .if     (MODE & 0x4000) == 0
        test    edi, 0x10000
        jz      4f
        and     edi, 0xFFFF
        inc     word ptr bank
        call    window
        .endif
4:      cmp     bp, 480
        jb      2b
        .if     FLIP
        mov     ax, 0x4F07                              # at the next retrace
        mov     bx, 0x0080
        xor     cx, cx
        mov     dx, 480
        int     0x10
        cmp     ax, 0x004F
        MUST    e, 14
        .endif
        .ifdef  TEXT
        mov     ax, 3
        int     0x10
        lea     si, hello
1:      lodsb
        test    al, al
        jz      1f
        mov     ah, 0x0E
        mov     bx, 7
        int     0x10
        jmp     1b
1:      SAY     "drawn\n"
        cli
        hlt
        .endif
        SAY     "drawn\n"
        .ifdef  SHOT                                    # sim/shot.sh: a picture over the cable
        cli
1:      mov     dx, 0x20B
        in      al, dx
        cmp     al, 0x57
        jne     1b
        out     dx, al
        call    shot_serve
        SAY     "goes on\n"
        hlt
        jmp     . - 1
        .include "dos/shotcore.inc"
        .endif
        push    0x5000                                  # 192 KB to and fro: more than the caches hold
        pop     es
5:      mov     bx, 3
6:      mov     ax, es
        sub     ax, 0x3000
        push    ds
        mov     ds, ax
        xor     si, si
        xor     di, di
        mov     cx, 0x4000
        rep movsd
        pop     ds
        mov     ax, es
        add     ax, 0x1000
        mov     es, ax
        dec     bx
        jnz     6b
        push    0x5000
        pop     es
        jmp     5b

put:    mov     fs:[edi], eax
next:   add     edi, 4                                  # the next four bytes, if need be in the next bank
        .if     (MODE & 0x4000) == 0
        test    edi, 0x10000
        jz      1f
        xor     edi, edi
        inc     word ptr bank
        call    window
1:
        .endif
        ret
        .if     (MODE & 0x4000) == 0
window: pusha
        mov     ax, 0x4F05
        xor     bx, bx
        mov     dx, bank
        int     0x10
        popa
        ret
        .endif
colour: .if     DEEP
        imul    bx, bp, 0x85
        mov     ax, bx
        shl     ebx, 16
        mov     bx, ax
        .else
        mov     ax, bp
        movzx   eax, al
        imul    ebx, eax, 0x01010101
        .endif
        ret
bank:   .word   0
hello:  .asciz  "Text again.\r\n"
        .p2align 2
gdt:    .word   15
        .long   gdt0
        .word   0
gdt0:   .quad   0, 0x00CF92000000FFFF
