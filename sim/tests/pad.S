# A Bluetooth gamepad on the whole board: the C6's model (sim/ulx3s_tb.sv +ble_pad) goes back and forth between two states, and both have
# to be seen at the game port: the stick at 40h, C0h with A and X; the cross right and up, with B. Before that there is no joystick.
# At last the loop of Golden Axe, which reads the port 255 times however fast the PC is, and has to see the same.
#   sim/pad_board.sh
        .include "common.inc"
        .macro  CLOSE reg, us
        cmp     \reg, (\us - 12) * 1193 / 1000
        jb      8f
        cmp     \reg, (\us + 12) * 1193 / 1000
        ja      8f
        .endm
main:   call    stick
        cmp     bx, 0xFFFF
        MUST    e, 0x01
        cmp     cx, 0xFFFF
        MUST    e, 0x02
        test    al, al
        MUST    z, 0x03
        mov     al, 'g'                         # from now on it is there: sim/ulx3s_tb.sv waits for this command
        mov     dx, 0x20C
        out     dx, al
        mov     bp, 60
1:      call    stick
        CLOSE    bx, 300
        CLOSE    cx, 852
        cmp     al, 5
        je      2f
8:      dec     bp
        MUST    nz, 0x04
        jmp     1b
2:      mov     bp, 60
3:      call    stick
        CLOSE    bx, 1124
        CLOSE    cx, 24
        cmp     al, 2
        je      4f
8:      dec     bp
        MUST    nz, 0x05
        jmp     3b
4:      mov     bp, 60
5:      call    axe
        mov     ax, si                          # X: rounds of 4.7 us, 1124 us
        cmp     al, 233
        jb      8f
        cmp     al, 245
        ja      8f
        cmp     ah, 9                           # Y: 24 us
        jbe     6f
8:      dec     bp
        MUST    nz, 0x06
        jmp     5b
6:      SAY     "pad: "
        jmp     pass
axe:    push    bp                              # SI = rounds of Y, X
        mov     cx, 0xFF
        mov     dx, 0x201
        xor     si, si
        mov     bp, 0x101
        cli
        out     dx, al
1:      in      al, dx
        mov     ah, al
        shr     ah, 1
        and     bp, ax
        add     si, bp
        loop    1b
        sti
        pop     bp
        ret
        .include "stick.inc"
