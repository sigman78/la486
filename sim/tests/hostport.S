# The fast serial port with the code of dos/recv.S: three blocks of 8 KB and their CRC-32 at 3 Mbit/s, as fast as the line carries them
# (sim/ulx3s_tb.sv +port, which also looks how full the FIFO gets). Answers k or X after each, then back to the slow rate.
#   D=build/ulx3s/sim; as --32 -I sim/tests -I . -o $D/hp.o sim/tests/hostport.S; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $D/hp.bin $D/hp.o
#   python3 build/open486/bios/sys/test/mkdisk.py $D/hp.bin $D/hostport.img; printf '%s\n' '104 29' '20 f0' '1 29' > $D/space.txt
#   sim/ulx3s.sh hostport +port +keys=$D/space.txt +sd_bin=$D/hostport.img +ms=700 +see_from=640
        .include "common.inc"
        .set    PORT, 0x208
        .set    table, 0x2000
        .set    buf, 0x3000
        .set    sum, 0x5000
        .include "dos/fast.inc"
main:   cld
        mov     dx, PORT + 1
        in      al, dx
        and     al, 0xF7
        movzx   ebx, al
        cmp     al, 0xA0
        MUST    e, 0x01
        call    crc_table
        SAY     "hostport: go\n"
        mov     al, 3
        call    set_port
        mov     bp, 3
block:  push    bp
        mov     di, buf
        mov     cx, 8192
1:      call    bulk
        jnc     2f
        cmp     cx, 8192                        # the first byte may take its time
        je      1b
        jmp     bad
2:      mov     di, sum
        mov     cx, 4
        call    bulk
        jc      bad
        or      ebp, -1
        mov     si, buf
        mov     cx, 8192
        call    crc32
        not     ebp
        cmp     ebp, [sum]
        jne     bad
        mov     al, 'k'
        jmp     3f
bad:    mov     al, 'X'
3:      out     0xE9, al
        pop     bp
        dec     bp
        jnz     block
        xor     al, al
        call    set_port
        SAY     "hostport: "
        jmp     pass
