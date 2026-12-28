# The part of SHOT.COM that talks to tools/shot.py: the program stands still, the other side asks for what it needs to draw the
# screen. Both ways at 3 Mbit/s (host_port.v). Interrupts are off. All registers but DS and SS are used.
#   it says        "SHOT1\n", 60 times a second until the first question
#   G              "SHOT1\n"
#   R              the registers: BIOS mode, 3CCh, the indexes of 3C4h 3D4h 3CEh 3C0h, SEQ 0-4, CRTC 0-18h, GC 0-8, ATC 0-14h, 3C6h, 768 DAC
#   M plane+16*step offset length    (1, 2, 2 bytes) so many bytes of a plane, every step-th: mode 13h uses only every fourth. Length 0: 64 KB
#   X              "BYE\n", and the program goes on
# After R and M come two sums of 16 bits: of the bytes, and of the first sum after every byte. Silence of about two seconds is an X.
    .set SHOT_IO, 0x208
    .set SHOT_OUT, 0x8888
shot_serve:
    mov dx, SHOT_IO + 1
    mov al, 3                                   # the port is ours, and fast
    out dx, al
    call shot_begin
    mov di, 120
1:  call shot_hello
    mov ecx, 60000                              # a sixtieth of a second or so
    call shot_get
    jnc shot_what
    dec di
    jnz 1b
shot_end:
    call shot_restore
    mov si, offset shot_bye
    call shot_text
    mov dx, SHOT_IO + 1
1:  in al, dx                                   # until the last bit has gone
    test al, 8
    jnz 1b
    xor al, al
    out dx, al
    ret
shot_next:
    mov ecx, 6000000
    call shot_get
    jc shot_end
shot_what:
    cmp al, 'X'
    je shot_end
    push offset shot_next
    cmp al, 'G'
    je shot_hello
    xor bx, bx                                  # the sums
    xor bp, bp
    cmp al, 'R'
    je shot_registers
    cmp al, 'M'
    je shot_memory
    ret

shot_get:                                       # a byte in AL; carry: none within ECX looks
    mov dx, SHOT_IO
1:  in ax, dx
    test ah, 1
    jnz 2f
    dec ecx
    jnz 1b
    stc
2:  ret                                         # (test clears the carry)
shot_put:                                       # AL
    push dx
    mov dx, SHOT_OUT
    out dx, al
    xor ah, ah
    add bx, ax
    add bp, bx
    pop dx
    ret
shot_hello:
    mov si, offset shot_name
shot_text:
    cs lodsb
    test al, al
    jz 1f
    call shot_put
    jmp shot_text
1:  ret
shot_sums:
    mov ax, bx
    mov cx, bp
    call 1f
    mov ax, cx
1:  push ax
    call shot_put
    pop ax
    mov al, ah
    jmp shot_put

shot_crtc:                                      # DX = 3D4h or 3B4h
    mov dx, 0x3CC
    in al, dx
    mov dx, 0x3D4
    test al, 1
    jnz 1f
    mov dl, 0xB4
1:  ret
shot_begin:                                     # what will be changed
    push cs
    pop es
    mov di, offset shot_kept
    cld
    mov dx, 0x3C4
    in al, dx
    stosb
    call shot_crtc
    in al, dx
    stosb
    add dl, 6                                   # 3DAh: the attribute port takes an index next
    in al, dx
    mov dx, 0x3CE
    in al, dx
    stosb
    mov dl, 0xC0
    in al, dx
    stosb
    mov dl, 0xC8
    in al, dx
    stosb
    mov dl, 0xC4
    mov al, 4
    call shot_reg
    stosb
    mov dl, 0xCE
    mov al, 4
    call shot_reg
    stosb
    mov al, 5
    call shot_reg
    stosb
    mov al, 6
    call shot_reg
    stosb
    ret
shot_reg:                                       # register AL of DX -> AL
    out dx, al
    inc dx
    in al, dx
    dec dx
    ret
shot_restore:
    mov si, offset shot_kept + 5
    mov dx, 0x3C4
    mov al, 4
    call 1f
    mov dl, 0xCE
    mov al, 4
    call 1f
    mov al, 5
    call 1f
    mov al, 6
    call 1f
    mov si, offset shot_kept
    mov dl, 0xC4
    cs lodsb
    out dx, al
    call shot_crtc
    cs lodsb
    out dx, al
    add dl, 6
    in al, dx
    push dx
    mov dx, 0x3CE
    cs lodsb
    out dx, al
    mov dl, 0xC0
    cs lodsb
    out dx, al
    mov dl, 0xC8
    cs lodsb
    out dx, al
    pop dx
    in al, dx
    ret
1:  mov ah, cs:[si]
    inc si
    out dx, ax
    ret

shot_registers:
    push 0x40
    pop es
    mov al, es:[0x49]
    call shot_put
    mov dx, 0x3CC
    in al, dx
    call shot_put
    mov si, offset shot_kept
    mov cx, 4
1:  cs lodsb
    call shot_put
    loop 1b
    mov dx, 0x3C4
    mov cx, 5
    call shot_all
    call shot_crtc
    mov cx, 0x19
    call shot_all
    mov dx, 0x3CE
    mov cx, 9
    call shot_all
    call shot_crtc
    add dl, 6
    mov si, dx
    mov cx, 0x15
    xor di, di
1:  mov dx, si
    in al, dx
    mov dx, 0x3C0
    mov ax, di
    or al, 0x20                                 # the picture stays on
    out dx, al
    inc dx
    in al, dx
    call shot_put
    inc di
    loop 1b
    mov dx, si
    in al, dx
    mov dx, 0x3C6
    in al, dx
    call shot_put
    inc dx                                      # 3C7h: read from colour 0
    xor al, al
    out dx, al
    mov dl, 0xC9
    mov cx, 768
1:  in al, dx
    call shot_put
    loop 1b
    jmp shot_sums
shot_all:                                       # registers 0 to CX - 1 of DX
    xor di, di
1:  mov ax, di
    call shot_reg
    call shot_put
    inc di
    loop 1b
    ret

shot_memory:
    call shot_wait
    push ax
    call shot_wait
    mov ah, al
    call shot_wait
    xchg al, ah                                 # low byte first
    mov si, ax
    call shot_wait
    mov ah, al
    call shot_wait
    xchg al, ah
    mov di, ax
    pop ax
    mov cx, di
    mov ah, al
    shr al, 4
    mov di, ax
    and di, 15                                  # the step
    and ah, 3
    mov dx, 0x3CE
    mov al, 4                                   # the plane that is read
    out dx, ax
    mov ah, cs:[shot_kept + 7]                  # read mode 0, one plane after the other. The bits that the picture is made with stay
    and ah, 0x60
    mov al, 5
    out dx, ax
    mov ah, cs:[shot_kept + 8]                  # A000h, 64 KB
    and ah, 1
    or ah, 4
    mov al, 6
    out dx, ax
    mov dl, 0xC4
    mov ax, 0x0604                              # no chain
    out dx, ax
    xor bx, bx
    push 0xA000
    pop es
    mov dx, SHOT_OUT
    xor ah, ah
1:  mov al, es:[si]
    add si, di
    out dx, al
    add bx, ax
    add bp, bx
    loop 1b
    jmp shot_sums
shot_wait:                                      # the rest of a question: it comes at once
    push ax
    mov ecx, 1000000
    call shot_get
    mov cl, al
    pop ax
    mov al, cl
    ret

shot_name: .asciz "SHOT1\n"
shot_bye:  .asciz "BYE\n"
shot_kept: .space 9
