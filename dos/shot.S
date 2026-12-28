# SHOT.COM: stays in memory, so that tools/shot.py on the computer at the other end of the serial cable can take pictures of the screen.
# The computer sends one byte, F7h. host_port.v keeps it for the timer interrupt, which looks 18 times a second (port 20Bh: 0101011x,
# x: it came; writing clears it). A bitstream without that types it as a key that no keyboard has: then the keyboard interrupt sees it.
    .intel_syntax noprefix
    .code16
    .arch i386
    .set CALL, 0xF7
    .text
    .global _start
_start:
    jmp install
old8: .long 0
old9: .long 0

timer:
    push ax
    push dx
    mov dx, 0x20B
    in al, dx
    cmp al, 0x57
    jne 1f
    out dx, al
    pushf
    call far ptr cs:[old8]                      # the others first: the interrupt controller goes on
    cli
    call shot
    pop dx
    pop ax
    iret
1:  pop dx
    pop ax
    jmp far ptr cs:[old8]
key:
    push ax
    in al, 0x60
    cmp al, CALL
    je 1f
    pop ax
    jmp far ptr cs:[old9]
1:  mov al, 0x20
    out 0x20, al
    call shot
    pop ax
    iret
shot:
    pushad
    push ds
    push es
    push cs
    pop ds
    call shot_serve
    pop es
    pop ds
    popad
    ret
    .include "dos/shotcore.inc"

install:
    mov ax, 0x3508                              # here already?
    int 0x21
    cmp dword ptr es:[bx], 0x0BBA5250           # push ax; push dx; mov dx, 20Bh
    jne 1f
    mov dx, offset again
    mov ah, 9
    int 0x21
    mov ax, 0x4C00
    int 0x21
1:  mov [old8], bx
    mov [old8 + 2], es
    mov ax, 0x3509
    int 0x21
    mov [old9], bx
    mov [old9 + 2], es
    mov dx, offset timer
    mov ax, 0x2508
    int 0x21
    mov dx, offset key
    mov ax, 0x2509
    int 0x21
    mov es, [0x2C]                              # the environment is not needed
    mov ah, 0x49
    int 0x21
    mov dx, offset hello
    mov ah, 9
    int 0x21
    mov dx, (install - _start + 0x100 + 15) / 16
    mov ax, 0x3100
    int 0x21
hello: .ascii "SHOT: the computer on the serial cable can take pictures of the screen.\r\n$"
again: .ascii "SHOT is in memory already.\r\n$"
