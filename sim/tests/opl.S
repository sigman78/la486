# AdLib detection as games do it (200 reads of the status), then a sine of 1 kHz on the OPL3's channel 0 at full level. The testbench
# listens at the HDMI pins:
#   D=build/ulx3s/sim; as --32 -I sim/tests -o $D/opl.o sim/tests/opl.S; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $D/opl.bin $D/opl.o
#   python3 build/open486/bios/sys/test/mkdisk.py $D/opl.bin $D/opl.img
#   sim/ulx3s.sh opl +hdmi +want="opl: 00 C0, on" +keys=$D/space.txt +sd_bin=$D/opl.img +ms=200 +see_from=150
#   python3 -I sim/tests/speaker.py $D/run_opl/sound.raw 9190
        .include "common.inc"
        .macro  OPL r, v
        mov     ax, (\r << 8) | \v
        call    oplw
        .endm
main:   OPL     4, 0x60
        OPL     4, 0x80
        mov     dx, 0x388
        in      al, dx
        mov     bl, al
        OPL     2, 0xFF
        OPL     4, 0x21
        mov     cx, 200                 # the usual wait: 200 reads of the status port
1:      in      al, dx
        loop    1b
        mov     bh, al
        OPL     4, 0x60
        OPL     4, 0x80
        SAY     "opl: "
        mov     al, bl
        call    hex8
        SAY     " "
        mov     al, bh
        call    hex8
        OPL     0x01, 0x20
        OPL     0x20, 0x01
        OPL     0x40, 0x3F
        OPL     0x60, 0xF0
        OPL     0x80, 0x0F
        OPL     0x23, 0x21
        OPL     0x43, 0x00
        OPL     0x63, 0xF0
        OPL     0x83, 0x0F
        OPL     0xC0, 0x00
        OPL     0xA0, 0x93
        OPL     0xB0, 0x36
        SAY     ", on\n"
2:      hlt
        jmp     2b
oplw:   push    cx                      # AH = register, AL = value, with the waits of an AdLib driver
        push    dx
        push    ax
        mov     dx, 0x388
        mov     al, ah
        out     dx, al
        mov     cx, 6
1:      in      al, dx
        loop    1b
        pop     ax
        push    ax
        inc     dx
        out     dx, al
        dec     dx
        mov     cx, 35
1:      in      al, dx
        loop    1b
        pop     ax
        pop     dx
        pop     cx
        ret
hex8:   push    ax
        push    ax
        shr     al, 4
        call    hexd
        pop     ax
        call    hexd
        pop     ax
        ret
