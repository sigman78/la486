# The joystick at port 201h, timed as a game does it, but with the timer's channel 2 (1.19318 MHz) instead of a loop's rounds.
# stick: BX, CX = ticks of X and Y, FFFFh for an axis that does not end (no joystick); AL = the buttons 1 to 4 in bits 0 to 3
        .set    LONGEST, 2400                   # ticks: 2 ms
stick:  push    dx
        push    si
        push    di
        cli
        in      al, 0x61
        and     al, 0xFC
        or      al, 1                           # let it count, without the speaker
        out     0x61, al
        mov     al, 0xB0                        # mode 0: down once from FFFFh
        out     0x43, al
        mov     al, 0xFF
        out     0x42, al
        out     0x42, al
0:      mov     al, 0x80                        # the old count stays until the timer's next tick: wait for the new one
        out     0x43, al
        in      al, 0x42
        in      al, 0x42
        cmp     al, 0xFF
        jne     0b
        mov     bx, 0xFFFF
        mov     cx, bx
        mov     dx, 0x201
        out     dx, al
1:      in      al, dx
        mov     ah, al
        mov     al, 0x80
        out     0x43, al
        in      al, 0x42
        mov     si, ax                          # AH: the port
        in      al, 0x42
        mov     ah, al
        xchg    ax, si
        and     si, 0xFF00
        mov     di, ax
        and     di, 0x00FF
        or      si, di
        not     si                              # ticks since the start
        test    ah, 1
        jnz     2f
        cmp     bx, 0xFFFF
        jne     2f
        mov     bx, si
2:      test    ah, 2
        jnz     3f
        cmp     cx, 0xFFFF
        jne     3f
        mov     cx, si
3:      cmp     si, LONGEST
        jb      1b
        sti
        mov     al, ah
        shr     al, 4
        xor     al, 0x0F
        pop     di
        pop     si
        pop     dx
        ret
