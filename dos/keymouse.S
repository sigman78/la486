# KEYMOUSE.COM [F11|F12] [1-7]: stays in memory and makes a mouse out of the keyboard. Scroll Lock (or F11, F12 as well) turns it on and off:
#   arrows, keypad 1-9      move, faster the longer they are held; slow with Shift
#   Space, Z, keypad 5      left button        X, keypad +   right        C, keypad -   middle
#   [ and ]                 slower and faster, seven speeds; the number on the command line is the one to start with
# All other keys work as before, and so do these with Ctrl or Alt. It is no mouse driver: it plays the PS/2 mouse for one (CTMOUSE).
# The BIOS hands a mouse's packets to the function that the driver gave to INT 15h C207h; here that function is called with packets
# made from the keys, 64 times a second, by the clock chip's interrupt (INT 70h). That one is on only while a key is held.
# Many games have a keyboard interrupt of their own. The timer interrupt looks for that and puts this one in front again (`levels`).
# Protected-mode programs with their own keyboard interrupt leave none for this one. But port 60h still holds the byte they took: the timer
# interrupt finds a Scroll Lock there that never came by here (`missed`), and from then on the clock chip's interrupt reads each key a second
# time (`peek`). The program gets all its keys as well. A read of port 60h holds the next key back for 1.2 ms, so 512 reads a second leave
# room for one byte between two of them: none is missed, and none has to wait long.
    .intel_syntax noprefix
    .code16
    .arch i386
    .set START, 8                               # speed in 1/16 of a step per 1/64 s: at first, what it gains each time, at most; with Shift
    .set GAIN, 2
    .set MAX, 96
    .set SLOW, 6
    .set LEVELS, 4
    .set SPEEDS, 7
    .text
    .global _start
_start:
    jmp install

old8:    .long 0
old15:   .long 0
old70:   .long 0
next:    .fill LEVELS, 4, 0                     # the keyboard interrupts behind each of ours; the first is the BIOS's
driver:  .long 0                                # the mouse driver's function
held:    .word 0                                # keys that are down, by their place in `codes`
fresh:   .word 0                                # and that went down since the last packet: a short press counts too
speed:   .word START
part:    .word 15                               # so that the first step comes at once
top:     .word 0                                # the level in front, times 4
enabled: .byte 0                                # the driver wants packets
mode:    .byte 0
toggle:  .byte 0x46
tdown:   .byte 0
e0:      .byte 0
inside:  .byte 0
running: .byte 0                                # the clock chip's interrupt is on for us
waspie:  .byte 0
divide:  .byte 1
buttons: .byte 0                                # as last told
chosen:  .byte 3                                # the speed
away:    .byte 0                                # a protected-mode program has the keyboard, and the mouse is on
last:    .byte 0                                # the byte of port 60h that is done
once:    .byte 0                                # what the timer interrupt found there the last time
slow:    .byte 0                                # Shift is down, as `peek` sees it
ours:    .byte 0                                # keys in a row that did come by here
times:   .byte 5, 7, 11, 16, 23, 32, 48         # what it does to START, GAIN and MAX, in 1/16
codes:   .byte 0x48, 0x4B, 0x4D, 0x50, 0x47, 0x49, 0x4F, 0x51, 0x39, 0x2C, 0x4C, 0x2D, 0x4E, 0x2E, 0x4A     # the arrows first: only they have E0
    .set KEYS, . - codes
does:    .byte 0x10, 0x40, 0x80, 0x20, 0x50, 0x90, 0x60, 0xA0, 1, 1, 1, 2, 2, 4, 4                         # up 10 down 20 left 40 right 80

# ---- the keyboard interrupt
levels:                                         # four bytes each
    .set n, 0
    .rept LEVELS
    push n
    jmp short key
    .set n, n + 4
    .endr
key:
    cmp byte ptr cs:[inside], 0                 # called by a program's own keyboard interrupt, which is behind another of ours
    jne 1f
    call look
    jc 2f
    mov byte ptr cs:[inside], 1
    call 3f
    mov byte ptr cs:[inside], 0
    jmp 2f
1:  call 3f
2:  add sp, 2
    iret
3:  push bp
    mov bp, sp
    push bx
    mov bx, [bp + 4]
    pushf
    call far ptr cs:[next + bx]
    pop bx
    pop bp
    ret

look:                                           # CF: this byte was for the mouse, and is done
    push ax
    push bx
    push cx
    push si
    push ds
    push es
    push cs
    pop ds
    push 0x40
    pop es
    in al, 0x60                                 # who comes next can read it again
    mov [last], al
    cmp byte ptr [away], 0                      # a protected-mode program, just now in real mode: it gets this key like the others
    je 1f
    inc byte ptr [ours]
    cmp byte ptr [ours], 16                     # so many of them: it has ended
    jb 2f
    call quit
    jmp pass
2:  call taken
    jmp pass
1:  mov cl, [e0]
    mov byte ptr [e0], 0
    mov ch, [mode]
    cmp al, 0xE0
    jne 1f
    inc byte ptr [e0]
    test ch, ch                                 # while the mouse is on, it goes on with the next byte or not at all
    jz pass
    jmp done
1:  mov ah, al
    and ah, 0x7F
    test cl, cl
    jnz 1f
    cmp ah, 0x46
    je turn
    cmp ah, [toggle]
    je turn
1:  test ch, ch
    jz pass
    test cl, cl                                 # the shifts that keyboards put around their arrows
    jz 1f
    cmp ah, 0x2A
    je done
    cmp ah, 0x36
    je done
1:  mov bh, ah                                  # [ and ]
    sub bh, 0x1A
    cmp bh, 1
    ja 1f
    test byte ptr es:[0x17], 0x0C
    jnz other
    test al, al
    js done
    call pick
    jmp done
1:  call find
    jc other
    test al, al
    js 4f
    test byte ptr es:[0x17], 0x0C
    jnz other
    or [held], bx
    or [fresh], bx
    call start
    jmp done
4:  test [held], bx
    jz other
    xor [held], bx
    jmp done
other:
    test cl, cl
    jz pass
    or byte ptr es:[0x96], 2                    # the E0 that was kept from the BIOS
pass:
    clc
    jmp 9f
turn:
    test al, al
    js 1f
    cmp byte ptr [tdown], 0                     # it repeats
    jne done
    test byte ptr es:[0x17], 0x04               # Ctrl+Scroll Lock is Break
    jnz pass
    inc byte ptr [tdown]
    and byte ptr es:[0x17], 0xEF                # Scroll Lock's light: the BIOS sees to it
    xor byte ptr [mode], 1
    jz 2f
    or byte ptr es:[0x17], 0x10
    jmp done
2:  mov word ptr [held], 0
    mov word ptr [fresh], 0
    jmp done
1:  cmp byte ptr [tdown], 0
    je pass
    mov byte ptr [tdown], 0
done:
    mov al, 0x20
    out 0x20, al
    stc
9:  pop es
    pop ds
    pop si
    pop cx
    pop bx
    pop ax
    ret

pick:                                           # BH: 0 slower, 1 faster
    add bh, bh
    dec bh
    add bh, [chosen]
    cmp bh, SPEEDS
    jae 1f
    mov [chosen], bh
1:  ret
find:                                           # the key AH, CL: with E0. NC: it is one of ours, BX its place in `held`
    xor si, si
    mov bx, 1
1:  cmp ah, [codes + si]
    je 2f
    inc si
    add bx, bx
    cmp si, KEYS
    jb 1b
    stc
    ret
2:  test cl, cl
    jz 3f
    cmp si, 4
    cmc
3:  ret

# ---- a protected-mode program has the keyboard. DS = CS, ES = 40h; the BIOS knows nothing of these keys, so its Shift and Ctrl do not count
missed:                                         # in the timer interrupt: a Scroll Lock that went by? Its release stays in port 60h
    in al, 0x64
    test al, 1
    jnz 9f
    in al, 0x60
    cmp al, [last]
    je 9f
    mov ah, al
    xchg ah, [once]                             # a real mouse's bytes go through this port too, but do not stay
    cmp al, ah
    jne 9f
    mov [last], al
    xor al, 0x80
    cmp al, 0x46
    je 1f
    cmp al, [toggle]
    jne 9f
1:  xor al, al
    xchg al, [tdown]                            # that one had been seen going down
    test al, al
    jnz 9f
    mov [e0], al
    mov [slow], al
    mov [ours], al
    mov byte ptr [mode], 1
    mov byte ptr [away], 1
    or byte ptr es:[0x17], 0x10
    jmp start
9:  ret
peek:                                           # in the clock chip's interrupt
    in al, 0x64
    test al, 1                                  # the program has not taken it yet
    jnz 9b
    in al, 0x60
    cmp al, [last]
    je 9b
    mov [last], al
    mov byte ptr [ours], 0
taken:                                          # AL: such a key
    mov cl, [e0]
    mov byte ptr [e0], 0
    cmp al, 0xE0
    jne 1f
    inc byte ptr [e0]
    ret
1:  mov ah, al
    and ah, 0x7F
    test cl, cl
    jnz 2f
    cmp ah, 0x46
    je 4f
    cmp ah, [toggle]
    je 4f
    cmp ah, 0x2A
    je 5f
    cmp ah, 0x36
    je 5f
2:  call find
    jc 3f
    test al, al
    js 7f
    or [held], bx
    or [fresh], bx
    ret
7:  not bx
    and [held], bx
    ret
3:  mov bh, ah
    sub bh, 0x1A
    cmp bh, 1
    ja 9f
    test al, al
    jns pick
    ret
4:  test al, al                                 # off when it is let go, so that this is not taken for the next one
    js 6f
    mov byte ptr [tdown], 1
    ret
6:  cmp byte ptr [tdown], 0
    je 9f
quit:
    xor ax, ax
    mov [tdown], al
    mov [mode], al
    mov [away], al
    mov [slow], al
    mov [held], ax
    mov [fresh], ax
    and byte ptr es:[0x17], 0xEF
9:  ret
5:  not al
    and al, 0x80
    mov [slow], al
    ret

start:                                          # the clock chip's interrupt, 1024 times a second; ES = 40h
    cmp byte ptr [running], 0
    jne 9f
    inc byte ptr [running]
    mov byte ptr [divide], 1
    call getb
    and al, 0x40
    test byte ptr es:[0xA0], 1                  # on for a wait of the BIOS, which ends it
    jz 1f
    xor al, al
1:  mov [waspie], al
    call pie
    mov al, 0x0C
    out 0x70, al
    in al, 0x71
    in al, 0xA1
    and al, 0xFE
    out 0xA1, al
    in al, 0x21
    and al, 0xFB
    out 0x21, al
9:  ret
getb:
    mov al, 0x0B
    out 0x70, al
    in al, 0x71
    ret
pie:
    call getb
    test al, 0x40
    jnz 9b
    or al, 0x40
putb:
    push ax
    mov al, 0x0B
    out 0x70, al
    pop ax
    out 0x71, al
    ret

# ---- the clock chip's interrupt: move
clock:
    cmp byte ptr cs:[running], 0
    jne 1f
    jmp far ptr cs:[old70]
1:  pushad
    push ds
    push es
    push cs
    pop ds
    push 0x40
    pop es
    dec byte ptr [divide]
    cmp byte ptr [away], 0
    je 1f
    test byte ptr [divide], 1
    jz 1f
    call peek
1:  cmp byte ptr [divide], 0
    jne 8f
    mov byte ptr [divide], 16
    xor dx, dx
    xchg dx, [fresh]
    or dx, [held]
    xor ax, ax                                  # AL: all that the keys do
    mov si, offset does
1:  shr dx, 1
    jnc 2f
    or al, [si]
2:  inc si
    test dx, dx
    jnz 1b
    mov ah, al
    and ah, 7
    xor cx, cx                                  # CX: how far
    test al, 0xF0
    jnz 1f
    mov word ptr [speed], START
    mov word ptr [part], 15
    jmp 3f
1:  mov cx, [speed]
    cmp cx, MAX
    jae 1f
    add word ptr [speed], GAIN
1:  movzx bx, byte ptr [chosen]
    movzx bx, byte ptr [times + bx]
    imul cx, bx
    shr cx, 4
    mov bl, es:[0x17]
    and bl, 3
    or bl, [slow]
    jz 2f
    mov cx, SLOW
    mov word ptr [speed], START
2:  add cx, [part]
    mov bx, cx
    and bx, 15
    mov [part], bx
    shr cx, 4
3:  xor bx, bx                                  # BX: to the right, DX: up
    xor dx, dx
    test al, 0x80
    jz 1f
    add bx, cx
1:  test al, 0x40
    jz 1f
    sub bx, cx
1:  test al, 0x10
    jz 1f
    add dx, cx
1:  test al, 0x20
    jz 1f
    sub dx, cx
1:  mov cx, bx
    or cx, dx
    jnz 1f
    cmp ah, [buttons]
    je 5f
1:  mov [buttons], ah
    cmp byte ptr [enabled], 0
    je 5f
    cmp dword ptr [driver], 0
    je 5f
    movzx ax, ah                                # what a PS/2 mouse sends, as the BIOS passes it on: buttons and signs, X, Y, 0
    or al, 8
    test bx, bx
    jns 1f
    or al, 0x10
1:  test dx, dx
    jns 1f
    or al, 0x20
1:  push ax
    movzx bx, bl
    push bx
    movzx dx, dl
    push dx
    push 0
    sti
    call far ptr ds:[driver]
    cli
    add sp, 8
5:  mov ax, [held]
    or ax, [fresh]
    or al, [buttons]
    or al, [away]
    test ax, ax
    jnz 8f
    mov [running], al                           # nothing held: off
    test byte ptr es:[0xA0], 1
    jnz 8f
    cmp [waspie], al
    jne 8f
    call getb
    and al, 0xBF
    call putb
8:  pop es
    pop ds
    popad
    pushf
    call far ptr cs:[old70]
    cmp byte ptr cs:[running], 0                # a wait of the BIOS that ended has switched it off
    je 9f
    push ax
    call pie
    pop ax
9:  iret

# ---- the timer interrupt: is the keyboard still ours?
timer:
    push eax
    push bx
    push ds
    push es
    push cs
    pop ds
    push 0
    pop es
    shl byte ptr [inside], 1                    # a program's keyboard interrupt that never came back
    mov ax, cs
    mov bx, es:[9 * 4]
    cmp ax, es:[9 * 4 + 2]
    jne 1f
    sub bx, offset levels                       # one of ours: those before it have gone
    mov [top], bx
    jmp 9f
1:  mov eax, es:[9 * 4]
    mov bx, [top]
    cmp eax, [next + bx]
    je 2f
    cmp bx, (LEVELS - 1) * 4
    jae 9f
    add bx, 4
    mov [top], bx
    mov [next + bx], eax
2:  add bx, offset levels
    mov es:[9 * 4], bx
    mov es:[9 * 4 + 2], cs
9:  push 0x40
    pop es
    cmp byte ptr [away], 0
    jne 1f
    call missed
1:  pop es
    pop ds
    pop bx
    pop eax
    jmp far ptr cs:[old8]

# ---- INT 15h: what the mouse driver tells the BIOS; AX = C2A5h: are we there?
bios:
    cmp ax, 0xC2A5
    je 2f
    cmp ah, 0xC2
    je 1f
    jmp far ptr cs:[old15]
1:  push ax
    pushf
    call far ptr cs:[old15]
    push bp
    mov bp, sp                                  # BP, the function, IP, CS, flags
    jc 8f
    and byte ptr [bp + 8], 0xFE
    cmp byte ptr [bp + 2], 7
    jne 1f
    mov cs:[driver], bx
    mov cs:[driver + 2], es
1:  cmp byte ptr [bp + 2], 0
    jne 1f
    mov cs:[enabled], bh
1:  cmp byte ptr [bp + 2], 1                    # reset, and 5 initialize
    je 1f
    cmp byte ptr [bp + 2], 5
    jne 9f
1:  mov byte ptr cs:[enabled], 0
    jmp 9f
8:  or byte ptr [bp + 8], 1
9:  pop bp
    add sp, 2
    iret
2:  push bp
    mov bp, sp
    and byte ptr [bp + 6], 0xFE
    pop bp
    mov ax, 0xA5C2
    push cs
    pop es
    iret
resident_end:

install:
    cld
    xor cx, cx                                  # CL: the key, CH: the speed's number, 0 if not given
    mov si, 0x81
1:  lodsb
2:  cmp al, 13
    je 3f
    mov ah, al
    and ah, 0xDF
    cmp ah, 'F'
    je 4f
    sub al, '0'
    jbe 1b
    cmp al, SPEEDS
    ja 1b
    mov ch, al
    jmp 1b
4:  lodsw
    cmp ax, '1' | '1' << 8
    je 5f
    cmp ax, '1' | '2' << 8
    jne 6f
5:  mov cl, ah
    add cl, 0x57 - '1'
    jmp 1b
6:  dec si
    dec si
    jmp 1b
3:  mov ax, 0xC2A5
    int 0x15
    jc 1f
    cmp ax, 0xA5C2
    jne 1f
    call given
    mov al, es:[chosen]
    add al, '1'
    mov [number], al
    mov dx, offset again
    call say
    mov ax, 0x4C00
    int 0x21
1:  push cs
    pop es
    call given
    mov si, offset hooks
2:  lodsw
    mov di, ax                                  # DI: where the old one goes, BX: the new one
    lodsw
    push ax
    lodsb
    mov ah, 0x35
    int 0x21
    mov [di], bx
    mov [di + 2], es
    pop dx
    mov ah, 0x25
    int 0x21
    cmp si, offset hooks_end
    jb 2b
    mov dx, offset hello
    call say
    mov ax, 0x3533                              # a mouse driver that is there already: off and on again, then it tells us its function
    int 0x21
    mov ax, es
    or ax, bx
    jz 3f
    cmp byte ptr es:[bx], 0xCF
    je 3f
    mov ax, 0x1F
    int 0x33
    mov ax, 0x20
    int 0x33
    cmp dword ptr [driver], 0
    jne 4f
3:  mov dx, offset need
    call say
4:  mov es, [0x2C]                              # the copy of the environment
    mov ah, 0x49
    int 0x21
    mov dx, offset resident_end + 15
    shr dx, 4
    mov ax, 0x3100
    int 0x21
given:                                          # into the program at ES
    test cl, cl
    jz 1f
    mov es:[toggle], cl
1:  test ch, ch
    jz 1f
    dec ch
    mov es:[chosen], ch
1:  ret
say:
    mov ah, 9
    int 0x21
    ret
hooks:
    .word old15, bios
    .byte 0x15
    .word old70, clock
    .byte 0x70
    .word next, levels
    .byte 0x09
    .word old8, timer
    .byte 0x08
hooks_end:
hello: .ascii "KEYMOUSE: Scroll Lock turns the keyboard into a mouse and back.\r\n"
    .ascii "  Move: arrows or keypad, slowly with Shift.  Slower and faster: [ and ]\r\n"
    .ascii "  Left button: Space, Z, keypad 5.  Right: X, keypad +.  Middle: C, keypad -\r\n"
    .ascii "  KEYMOUSE F12 5: F12 turns it on, too; speed 5 of 7\r\n$"
need:  .ascii "It needs a mouse driver as well: CTMOUSE.\r\n$"
again: .ascii "KEYMOUSE is in memory already, its speed is "
number: .ascii "4 of 7.\r\n$"
