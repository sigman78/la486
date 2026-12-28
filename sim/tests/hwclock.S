# What a program sees of the clock, and setting it: prints INT 1Ah's date and time, and sets others unless KEEP is there.
# The chip behind it is checked by sim/hwclock.sh.
        .include "common.inc"
main:   mov     ah, 4
        int     0x1A
        push    dx
        mov     ax, cx
        call    hex4
        pop     ax
        call    hex4
        mov     ah, 2
        int     0x1A
        push    dx
        mov     ax, cx
        call    hex4
        pop     ax
        call    hex4
        .ifndef KEEP
        mov     ax, 0x0500
        mov     cx, 0x2027
        mov     dx, 0x0228
        int     0x1A
        mov     ax, 0x0300
        mov     cx, 0x2359
        mov     dx, 0x5800
        int     0x1A
        .endif
        SAY     " done\n"
        hlt
        jmp     . - 1
hex4:   mov     cx, 4
1:      rol     ax, 4
        push    ax
        and     al, 0x0F
        add     al, '0'
        cmp     al, '9'
        jbe     2f
        add     al, 7
2:      mov     dx, 0x8888
        out     dx, al
        pop     ax
        loop    1b
        mov     al, ' '
        mov     dx, 0x8888
        out     dx, al
        ret
