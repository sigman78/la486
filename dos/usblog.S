# USBLOG.COM: stays in memory and tells the computer on the serial cable what the USB keyboard port does (ports 204h-207h, gameport.v),
# at every change seen by the timer interrupt: <U, the tick (4 digits), the 32 bits (8; without the last answer), a count of the keys
# that arrived (2), >. Which keys they are is not told. tools/usblog.py reads it.
    .intel_syntax noprefix
    .code16
    .arch i386
    .text
    .global _start
_start:
    jmp install
old:     .long 0
last:    .long 0xFFFFFFFF
tail:    .byte 0
keys:    .byte 0
timer:
    pushf
    call far ptr cs:[old]
    push eax
    push ebx
    push cx
    push dx
    push ds
    mov ax, 0x40
    mov ds, ax
    mov cx, ds:[0x6C]
    mov bl, ds:[0x1C]                           # where the BIOS puts the next key
    push cs
    pop ds
    mov dx, 0x204
    in eax, dx
    and eax, 0xFE3FFFFF
    test eax, 0x3E000000                        # the wires themselves only while nothing is attached: else they move all the time
    jz 1f
    and ah, 0x3F
1:
    cmp bl, [tail]
    je 1f
    mov [tail], bl
    inc byte ptr [keys]
    jmp 2f
1:  cmp eax, [last]
    je 9f
2:  mov [last], eax
    mov ebx, eax
    mov al, '<'
    out 0xE9, al
    mov al, 'U'
    out 0xE9, al
    mov al, ch
    call hex8
    mov al, cl
    call hex8
    mov cx, 4
3:  rol ebx, 8
    mov al, bl
    call hex8
    loop 3b
    mov al, [keys]
    call hex8
    mov al, '>'
    out 0xE9, al
9:  pop ds
    pop dx
    pop cx
    pop ebx
    pop eax
    iret
hex8:                                           # al
    push ax
    shr al, 4
    call 1f
    pop ax
    and al, 15
1:  cmp al, 10
    sbb al, 0x69
    das
    out 0xE9, al
    ret
resident_end:

install:
    mov ax, 0x3508
    int 0x21
    mov [old], bx
    mov [old + 2], es
    mov dx, offset timer
    mov ax, 0x2508
    int 0x21
    mov dx, offset hello
    mov ah, 9
    int 0x21
    mov dx, offset resident_end + 15
    shr dx, 4
    mov ax, 0x3100
    int 0x21
hello: .ascii "USBLOG: the keyboard port's state goes out over the serial cable.\r\n$"
