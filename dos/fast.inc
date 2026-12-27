# The fast serial port (host_port.v): a block as it comes, and its check afterwards. At 3 Mbit/s a byte comes every 3.3 us, 125 clocks
# at 37.5 MHz, too few to do both at once. Also used by sim/tests/hostport.S, which measures that the CPU keeps up.
# Whoever includes this defines PORT = 208h before its first use (208h: a byte, 209h: bit 0 a byte is there, bit 3 still sending)

bulk:                                           # cx bytes to es:di; carry: nothing came for 0.2 s. Changes ax, dx, si, fs
    jcxz 9f
    mov dx, PORT
1:  in ax, dx
    test ah, 1
    jz 2f
    stosb
    dec cx
    jnz 1b
9:  clc
    ret
2:  mov si, 0x40
    mov fs, si
    mov si, fs:[0x6C]
3:  in ax, dx
    test ah, 1
    jnz 4f
    mov ax, fs:[0x6C]
    sub ax, si
    cmp ax, 4
    jb 3b
    stc
    ret
4:  stosb
    dec cx
    jnz 1b
    clc
    ret

crc32:                                          # cx bytes at si into ebp. Changes ax, bx
    jcxz 9f
    xor bh, bh
1:  lodsb
    mov bl, al
    xor bx, bp
    xor bh, bh
    shr ebp, 8
    shl bx, 2
    xor ebp, [table + bx]
    dec cx
    jnz 1b
9:  ret

crc_table:
    mov di, offset table
    xor bx, bx
1:  movzx eax, bx
    mov cx, 8
2:  shr eax, 1
    jnc 3f
    xor eax, 0xEDB88320
3:  loop 2b
    stosd
    inc bx
    cmp bx, 256
    jb 1b
    ret

set_port:                                       # al: 0 slow and typed, 1 slow, 3 fast; waits until all is sent
    push ax
    mov dx, PORT + 1
    mov cx, 50                                  # until the last byte has arrived there
1:  in al, dx
    loop 1b
2:  in al, dx
    test al, 8
    jnz 2b
    pop ax
    out dx, al
    ret
