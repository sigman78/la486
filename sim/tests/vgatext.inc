        # letters in all colours through the BIOS, and the cursor behind them
        mov     bp, 9
1:      mov     bx, bp
        mov     ax, 0x0E41
        add     al, bl
        int     0x10
        mov     ah, 9
        mov     al, 0xC4                        # a line's piece: its ninth column is a copy
        mov     bx, bp
        imul    bx, bx, 0x17
        and     bx, 0x7F
        mov     cx, 7
        int     0x10
        mov     ax, 0x0E0D
        int     0x10
        mov     ax, 0x0E0A
        int     0x10
        dec     bp
        jnz     1b
