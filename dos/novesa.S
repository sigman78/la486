# NOVESA.COM: answers every VESA call (INT 10h, AH = 4Fh) with "there is none". The board's PC has no SVGA modes, but the VGA BIOS of
# open486 says that it has: a program that takes one draws where nobody can see it. Stays resident.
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
buffer: .fill   512
