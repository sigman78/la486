# NOVESA.COM: answers every VESA call (INT 10h, AH = 4Fh) with "there is none". For la486 up to v0.2: that PC has no SVGA modes, but its VGA
# BIOS says that it has, and a program that takes one draws where nobody can see it. Stays resident. A later la486 has the modes of 640x480
# and does not offer 800x600 (103h): there this program does nothing, so a card works with both.
        .intel_syntax noprefix
        .code16
        .globl _start
_start: jmp     install
old:    .long 0
int10:  cmp     ah, 0x4F
        je      1f
        ljmp    cs:[old]
1:      mov     ax, 0x0100                      # AL is not 4Fh: no such function
        iret
install:
        mov     ax, 0x4F00
        push    es
        mov     di, OFFSET buffer
        push    cs
        pop     es
        int     0x10
        pop     es
        mov     dx, OFFSET none
        cmp     ax, 0x004F
        jne     3f                              # nothing to hide, or here already
        mov     ax, 0x4F01
        mov     cx, 0x103
        push    es
        mov     di, OFFSET buffer
        push    cs
        pop     es
        int     0x10
        pop     es
        mov     dx, OFFSET honest
        cmp     ax, 0x004F
        jne     3f
        mov     ax, 0x3510
        int     0x21
        mov     word ptr [old], bx
        mov     word ptr [old + 2], es
        mov     dx, OFFSET int10
        mov     ax, 0x2510
        int     0x21
        mov     es, [0x2C]                      # the environment is not needed any more
        mov     ah, 0x49
        int     0x21
        mov     dx, OFFSET install
        int     0x27
3:      mov     ah, 9
        int     0x21
        ret
none:   .ascii  "No VESA here.\r\n$"
honest: .ascii  "SVGA: 640x480.\r\n$"
buffer: .fill   512
