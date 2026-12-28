# KMTEST.COM, for DOS: KEYMOUSE.COM and CTMOUSE.EXE together. After both were loaded it presses keys (the keyboard controller's command
# D2h) and asks the mouse driver, INT 33h, where the mouse is. The answer goes to the screen and to port E9h, the serial cable.
# On the board and in the simulator (sim/ctmouse.sh). Scroll Lock has to be off.
        .intel_syntax noprefix
        .code16
        .arch   i386
        .text
        .global _start
        .macro  KEY codes:vararg
        .irp    c, \codes
        mov     al, \c
        call    key
        .endr
        .endm
        .macro  MUST cond, n
        j\cond  9f
        mov     al, \n
        jmp     fail
9:
        .endm
_start: cld
        xor     ax, ax
        int     0x33
        cmp     ax, 0xFFFF
        MUST    e, 0x01
        mov     ax, 4                           # to the middle
        mov     cx, 320
        mov     dx, 96
        int     0x33
        call    where
        MUST    z, 0x02
        KEY     0xE0, 0x4D, 0xE0, 0xCD          # off: nothing moves
        mov     cx, 2
        call    ticks
        call    where
        cmp     word ptr [x], 320
        MUST    e, 0x03
        KEY     0x46, 0xC6
        KEY     0xE0, 0x4D
        mov     cx, 9
        call    ticks
        KEY     0xE0, 0xCD
        call    where
        mov     ax, [x]
        mov     [right], ax
        cmp     ax, 340
        MUST    a, 0x04
        cmp     word ptr [y], 96
        MUST    e, 0x05
        KEY     0x48
        mov     cx, 7
        call    ticks
        KEY     0xC8
        call    where
        mov     ax, [y]
        mov     [up], ax
        cmp     ax, 96
        MUST    b, 0x06
        KEY     0x39
        mov     cx, 2
        call    ticks
        call    where
        cmp     bx, 1
        MUST    e, 0x07
        KEY     0x2D
        mov     cx, 2
        call    ticks
        call    where
        cmp     bx, 3
        MUST    e, 0x08
        KEY     0xB9, 0xAD
        mov     cx, 2
        call    ticks
        call    where
        MUST    z, 0x09
        KEY     0x46, 0xC6
        mov     ah, 1                           # and no key came through but the arrow at the start
        int     0x16
        MUST    nz, 0x0A
        xor     ah, ah
        int     0x16
        cmp     ah, 0x4D
        MUST    e, 0x0B
        mov     ah, 1
        int     0x16
        MUST    z, 0x0C
        lea     si, good
        call    say
        mov     ax, [right]
        call    number
        mov     al, ' '
        call    char
        mov     ax, [up]
        call    number
        lea     si, pass
        call    say
        mov     ax, 0x4C00
        int     0x21
fail:   push    ax
        lea     si, bad
        call    say
        pop     ax
        xor     ah, ah
        call    number
        mov     al, ' '
        call    char
        mov     ax, [x]
        call    number
        mov     al, ' '
        call    char
        mov     ax, [y]
        call    number
        lea     si, line
        call    say
        mov     ax, 0x4C01
        int     0x21
where:  mov     ax, 3                           # BX: buttons, ZF: none
        int     0x33
        mov     [x], cx
        mov     [y], dx
        test    bx, bx
        ret
ticks:  push    ds
        push    0x40
        pop     ds
        mov     ax, ds:[0x6C]
1:      mov     dx, ds:[0x6C]
        sub     dx, ax
        cmp     dx, cx
        jb      1b
        pop     ds
        ret
key:    push    cx
        mov     ah, al
        cli
        mov     al, 0xD2
        out     0x64, al
        mov     al, ah
        out     0x60, al
        sti
        xor     cx, cx
1:      in      al, 0x64
        test    al, 1
        loopnz  1b
        mov     cx, 40
1:      in      al, 0x64
        loop    1b
        pop     cx
        ret
number: xor     dx, dx
        mov     bx, 10
        div     bx
        push    dx
        test    ax, ax
        jz      1f
        call    number
1:      pop     ax
        add     al, '0'
char:   out     0xE9, al
        mov     dl, al
        mov     ah, 2
        int     0x21
        ret
say:    lodsb
        test    al, al
        jz      1f
        call    char
        jmp     say
1:      ret
good:   .asciz  "KMTEST: right and up from 320 96 to "
pass:   .asciz  " KMTEST: PASS\r\n"
bad:    .asciz  "KMTEST: FAIL at check "
line:   .asciz  "\r\n"
x:      .word   0
y:      .word   0
right:  .word   0
up:     .word   0
