# A beep of 1 kHz on the PC speaker, as a game makes it: timer 2 in mode 3, port 61h bits 0 and 1. The testbench listens at the HDMI pins:
#   D=build/ulx3s/sim; as --32 -I sim/tests -o $D/sp.o sim/tests/speaker.S; ld -m elf_i386 -Ttext=0x7C00 --oformat binary -o $D/sp.bin $D/sp.o
#   python3 build/open486/bios/sys/test/mkdisk.py $D/sp.bin $D/speaker.img
#   sim/ulx3s.sh speaker +hdmi +want="speaker: on" +keys=$D/space.txt +sd_bin=$D/speaker.img +ms=230 +see_from=140; python3 -I sim/tests/speaker.py $D/run_speaker/sound.raw
        .include "common.inc"
main:   mov     al, 0xB6
        out     0x43, al
        mov     al, 1193 & 255
        out     0x42, al
        mov     al, 1193 >> 8
        out     0x42, al
        in      al, 0x61
        or      al, 3
        out     0x61, al
        SAY     "speaker: on\n"
1:      hlt
        jmp     1b
