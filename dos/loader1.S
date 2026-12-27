# The first stage, typed into DOS as a file (tools/send.py --install). It reads the second one from the keyboard controller to 2020h
# and jumps there. Every byte of this program is a character that can be typed, hence the odd numbers.
# A byte comes as two: 60h + its high digit (with bit 2 flipped, which the xor undoes), then 40h + the low one. The last low one
# is the digit alone, and its high one has no bit flipped.
    .intel_syntax noprefix
    .code16
    .arch i386
    mov al, 0x60                    # the controller's command byte: no translation, no interrupts, no mouse
    out 0x64, al
    mov al, 0x24
    out 0x60, al
    mov di, 0x2020
    push di
1:  in al, 0x64
    test al, 0x21
    jz 1b
    in al, 0x60
    .byte 0xC1, 0xE3, 0x24          # shl bx, 4: the CPU takes five bits of the count
    xor bl, al
    mov ah, al
    test al, 0x20
    jnz 1b
    mov al, bl
    stosb
    test ah, 0x40
    jnz 1b
    ret
