# dos/keymouse.S (KEYMOUSE.COM) with the BIOS, the keyboard controller and the clock chip: keys go in through the controller's command
# D2h, a mouse driver of a few lines counts what arrives, and two keyboard interrupts stand for a game's. DOS is four functions here.
# In part 7 the keyboard's interrupt is off and the test takes the keys itself, as a protected-mode program does.
# Seven parts that sim/keymouse.sh runs side by side (PART=1 to 7); part 8 is the same as 7 with a USB keyboard, on the whole board.
        .include "common.inc"
        .set    SEG, 0x2000
        .macro  KEY codes:vararg
        .irp    c, \codes
        mov     al, \c
        call    key
        .endr
        .endm
        .macro  STEP n                          # shown if the test hangs
        SAY     "\n "
        .endm
main:   SAY     "keyboard mouse test\n"
        mov     dword ptr [0x21 * 4], offset int21
        mov     dword ptr [0x33 * 4], offset int33
        mov     ax, SEG
        mov     es, ax
        lea     si, com
        mov     di, 0x100
        mov     cx, offset LENGTH
        rep movsb
        mov     word ptr es:[0x80], 0x0D00
        mov     [stack], sp
        mov     ds, ax
        jmp     SEG:0x100
back:   xor     ax, ax
        mov     ds, ax
        mov     es, ax
        mov     sp, [stack]
        sti
        STEP    1                               # ---- it is there, and found the driver that was there before it
        cmp     word ptr [9 * 4 + 2], SEG
        MUST    e, 0x10
        mov     ax, 0xC2A5
        int     0x15
        MUST    nc, 0x11
        cmp     ax, 0xA5C2
        MUST    e, 0x12
        xor     ax, ax
        mov     es, ax
        .if     PART == 1
        STEP    2                               # ---- off: keys are keys
        KEY     0x1E, 0x9E, 0xE0, 0x48, 0xE0, 0xC8, 0x39, 0xB9, 0x1B, 0x9B
        mov     cx, 0x1E61
        call    typed
        MUST    e, 0x20
        mov     cx, 0x48E0
        call    typed
        MUST    e, 0x21
        mov     cx, 0x3920
        call    typed
        MUST    e, 0x22
        mov     cx, 0x1B5D
        call    typed
        MUST    e, 0x24
        cmp     word ptr [count], 0
        MUST    e, 0x23
        .endif
        .if     PART == 6
        STEP    3                               # ---- on: to the right, faster and faster
        KEY     0x46, 0x46, 0xC6
        test    byte ptr [0x417], 0x10
        MUST    nz, 0x30
        call    clear
        KEY     0xE0, 0x4D
        call    packets1
        mov     ax, [sx]
        cmp     ax, 1
        MUST    e, 0x31
        KEY     0xE0, 0x4D
        mov     ecx, 3000000                    # more steps than packets: they got longer
1:      mov     bx, [sx]
        cmp     bx, [count]
        ja      1f
        dec     ecx
        jnz     1b
1:      MUST    a, 0x32
        KEY     0xE0, 0xCD
        call    rest
        MUST    e, 0x33
        cmp     word ptr [sy], 0
        MUST    e, 0x34
        test    byte ptr [seen], 7
        MUST    z, 0x35
        call    none
        MUST    z, 0x36
        .endif
        .if     PART > 1 && PART < 6
        KEY     0x46, 0xC6
        .endif
        .if     PART == 2
        STEP    4                               # ---- keypad 7: left and up; then with Shift: slower
        call    clear
        KEY     0x47
        mov     cx, 2
        call    packets
        KEY     0xC7
        call    rest
        MUST    e, 0x40
        mov     bx, [sx]
        mov     cx, [sy]
        test    bx, bx
        MUST    s, 0x41
        add     bx, cx
        MUST    z, 0x42
        KEY     0x1B, 0x9B, 0x1B, 0x9B, 0x1B, 0x9B      # at the fastest speed the first step would be two
        call    clear
        KEY     0x2A, 0x50
        call    packets1
        KEY     0xD0, 0xAA
        cmp     word ptr [sy], -1
        MUST    e, 0x43
        .endif
        .if     PART == 5
        STEP    5                               # ---- buttons, however short; a quick key between two packets is not lost
        call    clear
        KEY     0x39, 0xB9
        mov     cx, 2
        call    packets
        cmp     word ptr [count], 2
        MUST    e, 0x50
        cmp     byte ptr [seen], 9
        MUST    e, 0x51
        cmp     byte ptr [last], 8
        MUST    e, 0x52
        call    clear
        KEY     0x2D, 0x2E
        call    packets1
        KEY     0xAD, 0xAE
        call    rest
        cmp     byte ptr [seen], 0x0E
        MUST    e, 0x53
        cmp     byte ptr [last], 8
        MUST    e, 0x54
        KEY     0x1B, 0x9B, 0x1B, 0x9B, 0x1B, 0x9B, 0x1B, 0x9B      # ] four times: the fastest, with a first step of two
        call    clear
        KEY     0xE0, 0x4D
        call    packets1
        KEY     0xE0, 0xCD
        cmp     word ptr [sx], 2
        MUST    e, 0x56
        call    rest
        KEY     0x1A, 0x9A                      # [ once: one again
        call    clear
        KEY     0xE0, 0x4D
        call    packets1
        KEY     0xE0, 0xCD
        cmp     word ptr [sx], 1
        MUST    e, 0x57
        call    rest
        call    none
        MUST    z, 0x55
        .endif
        .if     PART == 3
        STEP    6                               # ---- on: the other keys, those with E0 and those with Ctrl
        call    clear
        KEY     0x1E, 0x9E, 0xE0, 0x1C, 0xE0, 0x9C, 0xE0, 0x47, 0xE0, 0xC7, 0x1D, 0x2E, 0xAE, 0x9D
        mov     cx, 0x1E61
        call    typed
        MUST    e, 0x60
        mov     cx, 0xE00D
        call    typed
        MUST    e, 0x61
        mov     cx, 0x47E0
        call    typed
        MUST    e, 0x62
        mov     cx, 0x2E03
        call    typed
        MUST    e, 0x63
        cmp     word ptr [count], 0
        MUST    e, 0x64
        STEP    7                               # ---- a wait of the BIOS while a key is held: it ends, the mouse goes on
        KEY     0xE0, 0x4B
        mov     ah, 0x86
        xor     cx, cx
        mov     dx, 20000
        int     0x15
        MUST    nc, 0x70
        mov     cx, [count]
        add     cx, 3
        call    packets
        KEY     0xE0, 0xCB
        call    rest
        MUST    e, 0x71
        .endif
        .if     PART == 4
        STEP    8                               # ---- a game with its own keyboard interrupt, and one more that passes keys on
        mov     eax, [9 * 4]
        mov     [found], eax
        mov     dword ptr [9 * 4], offset game
        int     8
        cmp     word ptr [9 * 4 + 2], SEG
        MUST    e, 0x80
        call    clear
        KEY     0xE0, 0x4D
        call    packets1
        KEY     0xE0, 0xCD
        call    rest
        MUST    e, 0x81
        cmp     word ptr [games], 0
        MUST    e, 0x82
        KEY     0x1E, 0x9E
        cmp     word ptr [games], 2
        MUST    e, 0x83
        cmp     byte ptr [game_key], 0x9E
        MUST    e, 0x84
        mov     eax, [9 * 4]
        mov     [behind], eax
        mov     dword ptr [9 * 4], offset second
        int     8
        int     8
        call    clear
        KEY     0x4C, 0xCC, 0x1F, 0x9F
        mov     cx, 2
        call    packets
        cmp     byte ptr [seen], 9
        MUST    e, 0x85
        cmp     word ptr [seconds], 2
        MUST    e, 0x86
        cmp     word ptr [games], 4
        MUST    e, 0x87
        KEY     0x46, 0xC6, 0x39, 0xB9          # the switch works in the game, too
        cmp     word ptr [games], 6
        MUST    e, 0x88
        test    byte ptr [0x417], 0x10
        MUST    z, 0x89
        mov     eax, [found]                    # the game ends and gives back what it found
        mov     [9 * 4], eax
        int     8
        KEY     0x1E, 0x9E
        mov     cx, 0x1E61
        call    typed
        MUST    e, 0x8A
        cmp     word ptr [games], 6
        MUST    e, 0x8B
        STEP    9                               # ---- switched off with a button down: it is let go
        KEY     0x46, 0xC6
        call    clear
        KEY     0x2C
        call    packets1
        cmp     byte ptr [last], 9
        MUST    e, 0x90
        KEY     0x46, 0xC6
        call    rest
        MUST    e, 0x91
        cmp     byte ptr [last], 8
        MUST    e, 0x92
        KEY     0xAC
        call    none
        MUST    z, 0x93
        mov     ax, 0xC200                      # and a driver that wants nothing gets nothing
        xor     bh, bh
        int     0x15
        MUST    nc, 0x94
        call    clear
        KEY     0x46, 0xC6, 0x39
        mov     ecx, 100000
1:      loopd   1b
        KEY     0xB9
        call    rest
        cmp     word ptr [count], 0
        MUST    e, 0x95
        .endif
        .if     PART == 7
        STEP    10                              # ---- a program that takes all keys itself: Scroll Lock works there, too
        in      al, 0x21
        or      al, 2
        out     0x21, al
        mov     byte ptr [apart], 1
        KEY     0x1E, 0x9E, 0xE0, 0x4D, 0xE0, 0xCD
        mov     cx, 4
        call    ticks
        cmp     word ptr [count], 0
        MUST    e, 0xA0
        KEY     0x46, 0xC6
        mov     cx, 4
        call    ticks
        test    byte ptr [0x417], 0x10
        MUST    nz, 0xA1
        call    clear
        KEY     0xE0, 0x4D                      # to the right, and stop
        mov     cx, 3
        call    packets
        KEY     0xE0, 0xCD
        call    still
        MUST    e, 0xA2
        cmp     word ptr [sx], 3
        MUST    ge, 0xA3
        cmp     word ptr [sy], 0
        MUST    e, 0xA4
        call    clear
        KEY     0x39, 0xB9                      # a short press of the left button
        mov     cx, 2
        call    packets
        call    still
        MUST    e, 0xA5
        cmp     byte ptr [seen], 9
        MUST    e, 0xA6
        cmp     byte ptr [last], 8
        MUST    e, 0xA7
        call    clear
        KEY     0x2A, 0x50                      # slowly down; another key at the same time
        call    packets1
        KEY     0x1E, 0x9E, 0xD0, 0xAA
        cmp     word ptr [sy], -1
        MUST    e, 0xA8
        call    still
        cmp     word ptr [taken], 20            # the program has got every key as well
        MUST    e, 0xA9
        KEY     0x46, 0xC6                      # off, and it stays off
        test    byte ptr [0x417], 0x10
        MUST    z, 0xAA
        call    rest
        MUST    e, 0xAB
        call    clear
        KEY     0x39, 0xB9
        mov     cx, 4
        call    ticks
        cmp     word ptr [count], 0
        MUST    e, 0xAC
        KEY     0x46, 0xC6                      # on again; then the program ends, and typing at the prompt ends the mouse
        mov     cx, 4
        call    ticks
        test    byte ptr [0x417], 0x10
        MUST    nz, 0xAD
        mov     byte ptr [apart], 0
        in      al, 0x21
        and     al, 0xFD
        out     0x21, al
        .rept   9
        KEY     0x1E, 0x9E
        .endr
        test    byte ptr [0x417], 0x10
        MUST    z, 0xAE
        call    rest
        MUST    e, 0xAF
        mov     cx, 0x1E61
        call    typed
        MUST    e, 0xB0
        .endif
        .if     PART == 8
        in      al, 0x21
        or      al, 2
        out     0x21, al
        mov     byte ptr [apart], 1
        KEY     0x46, 0xC6
        mov     cx, 4
        call    ticks
        test    byte ptr [0x417], 0x10
        MUST    nz, 0xC0
        call    clear
        mov     word ptr [taken], 0
        SAY     "ready\n"
        mov     ecx, 3000000
1:      in      al, 0x64
        test    al, 1
        jz      2f
        in      al, 0x60
        inc     word ptr [taken]
        cmp     word ptr [taken], 12            # Space, X, C, and Shift with an arrow: all twelve bytes arrive
        je      3f
2:      dec     ecx
        jnz     1b
3:      mov     bx, [taken]
        cmp     bx, 12
        MUST    e, 0xC1
        call    still
        MUST    e, 0xC2                         # no release was missed
        cmp     byte ptr [last], 8
        MUST    e, 0xC3
        cmp     byte ptr [seen], 0x0F           # and no press
        MUST    e, 0xC4
        cmp     word ptr [sx], 0
        MUST    g, 0xC5
        .endif
        jmp     pass

ticks:  int     8                               # CX timer interrupts, without the wait for them
        loop    ticks
        ret
still:  mov     bx, [count]                     # ZF: no more packets for 20 ms, after 20 ms for the last ones
        call    1f
        mov     bx, [count]
        call    1f
        cmp     bx, [count]
        ret
1:      mov     cx, 20
ms:     in      al, 0x61                        # its bit 4 changes every 15 us
        and     al, 0x10
        mov     ah, al
        mov     dx, 66
3:      in      al, 0x61
        and     al, 0x10
        cmp     al, ah
        je      3b
        mov     ah, al
        dec     dx
        jnz     3b
        loop    ms
        ret
key:    cmp     byte ptr [apart], 0
        jne     5f
        push    cx                              # AL arrives from the keyboard, and its interrupt is over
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
5:      push    ecx
        mov     ah, al
        mov     al, 0xD2
        out     0x64, al
        mov     al, ah
        out     0x60, al
1:      in      al, 0x64
        test    al, 1
        jz      1b
        in      al, 0x60
        inc     word ptr [taken]
        push    dx                              # the next byte no sooner than from the keyboard: more than 2 ms
        mov     cx, 3
        call    ms
        pop     dx
        pop     ecx
        ret
clear:  xor     ax, ax
        mov     [count], ax
        mov     [sx], ax
        mov     [sy], ax
        mov     [seen], al
        ret
packets1:
        mov     cx, 1
packets:                                        # wait until there are CX
        push    ecx
        mov     dx, cx
        mov     ecx, 2000000
1:      cmp     [count], dx
        jae     2f
        dec     ecx
        jnz     1b
        mov     ax, 0xF0
        mov     bx, [count]
        jmp     fail
2:      pop     ecx
        ret
rest:   mov     ecx, 100000                     # ZF: the clock chip's interrupt has been switched off again
1:      cli
        mov     al, 0x0B
        out     0x70, al
        in      al, 0x71
        sti
        test    al, 0x40
        jz      2f
        dec     ecx
        jnz     1b
        inc     cx
2:      ret
typed:  mov     ah, 0x11                        # ZF: the next key is CX (10h and 11h tell the grey keys from the keypad's)
        int     0x16
        jz      1f
        mov     ah, 0x10
        int     0x16
        mov     bx, ax
        cmp     ax, cx
        ret
1:      mov     bx, 0xEEEE
        cmp     bx, cx
        ret
none:   mov     ah, 0x11                         # ZF: no key waits
        int     0x16
        ret

driver: push    bp                              # far, from the BIOS: IP CS 0 Y X buttons
        mov     bp, sp
        push    ax
        push    bx
        push    ds
        xor     ax, ax
        mov     ds, ax
        inc     word ptr [count]
        mov     al, [bp + 12]
        mov     [last], al
        and     byte ptr [last], 0x0F
        or      [seen], al
        and     byte ptr [seen], 0x0F
        mov     bx, [bp + 10]
        test    al, 0x10
        jz      1f
        mov     bh, 0xFF
1:      add     [sx], bx
        mov     bx, [bp + 8]
        test    al, 0x20
        jz      1f
        mov     bh, 0xFF
1:      add     [sy], bx
        pop     ds
        pop     bx
        pop     ax
        pop     bp
        retf
int33:  push    bx                              # the mouse driver: 1Fh off, 20h on
        push    es
        cmp     ax, 0x20
        jne     1f
        push    0
        pop     es
        mov     ax, 0xC205
        mov     bh, 3
        int     0x15
        mov     ax, 0xC207
        lea     bx, driver
        int     0x15
        mov     ax, 0xC200
        mov     bh, 1
        int     0x15
1:      pop     es
        pop     bx
        iret
game:   push    ax
        in      al, 0x60
        mov     cs:[game_key], al
        inc     word ptr cs:[games]
        mov     al, 0x20
        out     0x20, al
        pop     ax
        iret
second: inc     word ptr cs:[seconds]
        jmp     far ptr cs:[behind]

int21:  cmp     ah, 0x25
        je      2f
        cmp     ah, 0x35
        je      3f
        cmp     ah, 0x31
        je      back
        cmp     ah, 0x4C
        je      back
        cmp     ah, 9
        jne     4f
        push    si
        mov     si, dx
        mov     dx, 0x8888
1:      lodsb
        out     dx, al
        cmp     al, '$'
        jne     1b
        mov     dx, si
        pop     si
4:      iret
2:      push    es
        push    bx
        push    0
        pop     es
        movzx   bx, al
        shl     bx, 2
        mov     es:[bx], dx
        mov     es:[bx + 2], ds
        pop     bx
        pop     es
        iret
3:      push    0
        pop     es
        movzx   bx, al
        shl     bx, 2
        les     bx, es:[bx]
        iret
        .p2align 2
behind: .long   0
found:  .long   0
stack:  .word   0
count:  .word   0
sx:     .word   0
sy:     .word   0
games:  .word   0
seconds: .word  0
taken:  .word   0
seen:   .byte   0
apart:  .byte   0
last:   .byte   0
game_key: .byte 0
com:    .incbin "build/dos/KEYMOUSE.COM"
        .set    LENGTH, . - com
        .org    9 * 512                         # no longer than what common.inc loads
