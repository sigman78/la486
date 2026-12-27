# The second stage, at 2020h: RECV.COM with this in front. Checks the sum, moves RECV.COM to 100h and starts it.
    .intel_syntax noprefix
    .code16
    .arch i386
    .text
    .global _start
_start:
    cld
    mov si, offset image
    mov cx, offset image_end - image
    push si
    push cx
    xor bx, bx
    xor ax, ax
1:  lodsb
    add bx, ax
    loop 1b
    pop cx
    pop si
    cmp bx, [image_end]             # tools/send.py puts the sum there
    jne 2f
    mov di, 0x100
    push di
    rep movsb
    ret
2:  mov al, '!'
    out 0xE9, al
    mov al, 0x60                    # the keyboard as DOS knows it
    out 0x64, al
    mov al, 0x47
    out 0x60, al
    mov ax, 0x4C01
    int 0x21
image:
    .incbin "build/dos/RECV.COM"
image_end:
