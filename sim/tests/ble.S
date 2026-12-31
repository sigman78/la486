# BLE.COM itself (dos/ble.S) on the whole board, without DOS: this takes the place of the three DOS functions that it uses, runs it three times
# and compares what it prints. The C6 is a model (sim/ulx3s_tb.sv +ble_text), and the Esc that ends WATCH comes from its keyboard.
#   sim/ble_board.sh
        .include "common.inc"
        .set    SEGMENT, 0x2000
        .set    printed, 0x6000                 # and its length before it
main:   cld
        mov     word ptr [0x21 * 4], offset dos
        mov     word ptr [0x21 * 4 + 2], 0
        mov     dx, 0x20E                       # beside the two ports there is nothing
        in      ax, dx
        cmp     ax, 0xFFFF
        MUST    e, 0x01
        mov     dx, 0x210
        in      ax, dx
        cmp     ax, 0xFFFF
        MUST    e, 0x02
        mov     si, offset runs
next:   lodsw
        test    ax, ax
        jz      ended
        mov     bx, ax                          # the command line
        lodsw
        mov     [want], ax
        lodsb
        mov     [code], al
        push    si
        mov     word ptr [printed - 2], 0
        mov     ax, SEGMENT
        mov     es, ax
        mov     si, offset program
        mov     di, 0x100
        mov     cx, offset program_end - program
        rep     movsb
        mov     si, bx
        mov     di, 0x80
        movzx   cx, byte ptr [si]
        inc     cx
        rep     movsb
        mov     [stack], sp
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0xFFFE
        jmp     SEGMENT:0x100
back:   xor     bx, bx
        mov     ds, bx
        mov     es, bx
        mov     ss, bx
        mov     sp, [stack]
        sti
        cmp     al, [code]
        MUST    e, 0x03
        mov     di, offset printed              # what it had to print is all there, and no more
        mov     bx, [printed - 2]
        mov     byte ptr [bx + printed], 0
        mov     si, [want]
1:      lodsb
        cmp     al, [di]
        MUST    e, 0x04
        inc     di
        test    al, al
        jnz     1b
        pop     si
        jmp     next
ended:  SAY     "ble: "
        jmp     pass

dos:    cmp     ah, 0x4C
        je      back
        cmp     ah, 0x40
        jne     2f
        pusha
        push    es
        xor     ax, ax
        mov     es, ax
        mov     si, dx
        mov     di, es:[printed - 2]
        add     es:[printed - 2], cx
        add     di, offset printed
        mov     dx, 0x8888
1:      lodsb
        stosb
        out     dx, al
        loop    1b
        pop     es
        popa
2:      iret

stack:  .word   0
want:   .word   0
code:   .byte   0
runs:   .word   t1, w1
        .byte   0
        .word   t2, w2
        .byte   0
        .word   t3, w3
        .byte   1
        .word   0
t1:     .byte   5
        .ascii  " LIST"
t2:     .byte   6
        .ascii  " watch"
t3:     .byte   5
        .ascii  " what"
w1:     .asciz  "1  mouse     away\r\n3  keyboard  connected\r\n"
w2:     .asciz  "3 keyboard\r\n3 keyboard\r\n3 keyboard\r\n"
w3:     .asciz  "What?\r\n"
program:
        .incbin "build/dos/BLE.COM"
program_end:
