# RECV.COM: takes files from the computer on the other end of the serial cable and writes them to the disk, or sends files back.
# tools/send.py is the other half and describes how the two talk.
#
# Bytes come in through the keyboard controller: the board types every byte of the serial port as a scan code (UART_KBD). With the
# controller's translation and its interrupt off they can be read as they are, one in 1.2 ms. A key on a real keyboard in the
# middle of it spoils a block, which is then sent again. Answers go out through port E9h, which the board prints.
# A board with the fast serial port (host_port.v) can be told to use that instead (command F): 300 KB a second, both ways.
    .intel_syntax noprefix
    .code16
    .arch i386
    .text
    .global _start
    .equ MAX, 8192
    .equ PIECE, 512                             # of a file that is read, in one answer
    .equ PORT, 0x208
    .equ SOF, 0xFC                              # a frame starts; ESC: the next byte has bit 5 flipped
    .equ ESC, 0xFD
    .equ PING, 0xFB                             # outside of a frame: are you there? No key has this code, so DOS's prompt ignores it
_start:
    cld
    mov dx, offset hello
    call print
    mov ax, 0x2524                              # disk errors: fail, do not ask
    mov dx, offset fail
    int 0x21
    call crc_table

    mov al, 0xAD                                # the controller's command byte, to put it back at the end; the keyboard is
    out 0x64, al                                # stopped first, so that no key is taken for the answer
1:  call wait_byte
    jnc 1b
    mov al, 0x20
    out 0x64, al
    call wait_byte
    and al, 0xEF
    test al, 0x40
    jnz 1f
    mov al, 0x47                                # raw already: we were started by the typed loader
1:  mov [saved], al
    mov al, 0x24                                # no translation, no interrupts, no mouse
    call set_mode
    mov word ptr [last], 0xFFFF

next:
    call frame
    jc quit
    mov al, [head + 1]                          # the same number again: our answer got lost, not the frame
    xor ah, ah
    cmp ax, [last]
    je again
    mov [last], ax
    mov di, offset answer
    mov al, '~'
    stosb
    mov al, [head]
    stosb
    mov al, [head + 1]
    call hex
    mov bx, offset commands
1:  mov al, [bx]
    test al, al
    jz unknown
    cmp al, [head]
    je 2f
    add bx, 3
    jmp 1b
2:  call [bx + 1]                               # -> al status; more digits from [answer + 6] on, di behind them
    jmp done
unknown:
    mov di, offset answer + 6
    mov al, 0xFE
done:
    push di
    mov di, offset answer + 4
    call hex
    pop di
    mov al, '.'
    stosb
    mov byte ptr [di], 0
again:
    mov si, offset answer
    call send
    cmp byte ptr [head], 'X'
    je quit
    mov al, [wanted]                            # the answer went out as before, from here on the other way
    test al, al
    jz next
    mov byte ptr [wanted], 0
    mov [port], al
    mov byte ptr [trial], 1
    call set_port
    jmp next
quit:
    call close
    cmp byte ptr [port], 0
    je 1f
    xor al, al
    call set_port
1:
    mov al, [saved]
    call set_mode
    mov dx, offset bye
    call print
    mov ax, 0x4C00
    int 0x21

# ---- commands: buf holds the argument, 0-terminated as well. Out: al = 0 or the DOS error, di behind the answer
c_mkdir:
    mov dx, offset buf
    mov ah, 0x39
    jmp simple
c_kill:
    mov dx, offset buf
    mov ah, 0x41
simple:
    mov di, offset answer + 6
    int 0x21
    jc 1f
    xor al, al
1:  ret
c_open:                                         # flag (1: replace), path
    call close
    mov dx, offset buf + 1
    push dx
    call puts
    pop dx
    xor cx, cx
    mov ah, 0x5B                                # a new file; an existing one is an error
    test byte ptr [buf], 1
    jz 1f
    mov ah, 0x3C
1:  mov di, offset answer + 6
    int 0x21
    jc 2f
    mov [handle], ax
    xor al, al
2:  ret
c_write:
    mov dx, offset buf
    mov cx, [head + 2]
    mov bx, [handle]
    mov ah, 0x40
    mov di, offset answer + 6
    int 0x21
    jc 1f
    cmp ax, cx
    mov al, 0xFF                                # the disk is full
    jne 1f
    xor al, al
1:  ret
c_close:                                        # time, date
    mov cx, [buf]
    mov dx, [buf + 2]
    mov bx, [handle]
    mov ax, 0x5701
    int 0x21
    mov di, offset answer + 6
    mov bx, [handle]
    mov word ptr [handle], 0
    mov ah, 0x3E
    int 0x21
    jc 1f
    mov dx, offset newline
    call print
    xor al, al
1:  ret
c_verify:                                       # path -> CRC-32 and size of what is on the disk
    call close
    mov di, offset answer + 6
    mov dx, offset buf
    mov ax, 0x3D00
    int 0x21
    jc 9f
    mov [handle], ax
    or ebp, -1
    xor esi, esi
1:  mov dx, offset buf
    mov cx, MAX
    mov bx, [handle]
    mov ah, 0x3F
    int 0x21
    jc 8f
    test ax, ax
    jz 3f
    movzx eax, ax
    add esi, eax
    mov cx, ax
    push si
    mov si, offset buf
    call crc32
    pop si
    jmp 1b
3:  not ebp
    mov eax, ebp
    call hex8
    mov eax, esi
    call hex8
    call close
    xor al, al
9:  ret
8:  push ax
    call close
    pop ax
    ret
c_read:                                         # offset (4), path -> up to PIECE bytes from there, as digits; none: the end
    call close
    mov di, offset answer + 6
    mov dx, offset buf + 4
    mov ax, 0x3D00
    int 0x21
    jc 9f
    mov [handle], ax
    mov bx, ax
    mov dx, [buf]
    mov cx, [buf + 2]
    mov ax, 0x4200
    int 0x21
    jc 8b
    mov dx, offset buf
    mov cx, PIECE
    mov ah, 0x3F
    int 0x21
    jc 8b
    mov cx, ax
    jcxz 2f
    mov si, offset buf
1:  lodsb
    call hex
    loop 1b
2:  call close
    xor al, al
9:  ret
c_fast:                                         # 1: the port at the old rate, 3: fast. Until a frame arrives it is on trial
    mov di, offset answer + 6
    mov dx, PORT + 1
    in al, dx
    and al, 0xF0
    cmp al, 0xA0
    mov al, 0xFE                                # a board without it
    jne 1f
    mov al, [buf]
    and al, 3
    mov [wanted], al
    xor al, al
1:  ret
c_time:                                         # year (2), month, day, hour, minute, second
    mov cx, [buf]
    mov dx, [buf + 2]
    xchg dl, dh
    mov ah, 0x2B
    int 0x21
    test al, al
    jnz 1f
    mov cx, [buf + 4]
    xchg cl, ch
    mov dh, [buf + 6]
    xor dl, dl
    mov ah, 0x2D
    int 0x21
1:  mov di, offset answer + 6                   # al: 0, or FFh, DOS does not like it
    ret

c_exit:
    mov di, offset answer + 6
    xor al, al
    ret

close:
    mov bx, [handle]
    test bx, bx
    jz 1f
    mov word ptr [handle], 0
    mov ah, 0x3E
    int 0x21
1:  ret

# ---- a frame: SOF, type, number, length (2), data, CRC-16 (2). Out: carry = the end (Esc, or two minutes of silence)
frame:
    mov [frame_sp], sp
    mov word ptr [idle], 0
1:  call getraw
    jnc 2f
    cmp byte ptr [esc_key], 0
    stc
    jne 4f
    inc word ptr [idle]
    cmp byte ptr [trial], 0                     # nothing sensible for two seconds: the other side does not hear us this way
    je 5f
    cmp word ptr [idle], 2
    jb 1b
    xor al, al
    mov [port], al
    mov [trial], al
    call set_port
    mov word ptr [idle], 0
    jmp 1b
5:
    cmp word ptr [idle], 120
    jb 1b
    stc
    ret
2:  cmp al, SOF
    je start
    cmp al, 0x76                                # Esc, after two seconds without a byte
    jne 3f
    cmp byte ptr [port], 0                      # (there it is no key)
    jne 3f
    cmp word ptr [idle], 2
    cmc
    jc 4f
3:  cmp al, PING
    je 3f
    cmp byte ptr [trial], 0
    jne 1b
    mov word ptr [idle], 0
    jmp 1b
3:  mov word ptr [idle], 0
    mov byte ptr [trial], 0
    mov si, offset pong
    call send
    jmp 1b
4:  ret
start:
    mov sp, [frame_sp]
    cmp byte ptr [port], 0
    jne fast_frame
    mov dx, 0xFFFF
    mov di, offset head
    mov cx, 4
1:  call getbyte
    stosb
    loop 1b
    mov cx, [head + 2]
    cmp cx, MAX
    ja bad
    mov di, offset buf
    jcxz 3f
2:  call getbyte
    stosb
    loop 2b
3:  mov byte ptr [di], 0
    push dx
    call getbyte
    mov cl, al
    call getbyte
    mov ch, al
    pop dx
    cmp cx, dx
    jne bad
    clc
    ret
bad:
    mov sp, [frame_sp]
    mov al, '~'
    out 0xE9, al
    mov al, 'N'
    out 0xE9, al
    mov al, '\n'
    out 0xE9, al
    jmp frame

# the same through the port: nothing is encoded, and a CRC-32 at the end
fast_frame:
    mov di, offset head
    mov cx, 4
    call bulk
    jc fast_bad
    mov cx, [head + 2]
    cmp cx, MAX
    ja fast_bad
    mov di, offset buf
    call bulk
    jc fast_bad
    mov byte ptr [di], 0
    mov di, offset sum
    mov cx, 4
    call bulk
    jc fast_bad
    or ebp, -1
    mov si, offset head
    mov cx, 4
    call crc32
    mov si, offset buf
    mov cx, [head + 2]
    call crc32
    not ebp
    cmp ebp, [sum]
    jne fast_bad
    mov byte ptr [trial], 0
    clc
    ret
fast_bad:                                       # whatever still comes belongs to it
    mov di, offset sum
    mov cx, 1
    call bulk
    jnc fast_bad
    mov al, [port]
    call set_port
    jmp bad

# a byte of a frame, decoded and added to the CRC in dx
getbyte:
    call getraw
    jc bad
    cmp al, SOF
    je start
    cmp al, ESC
    jne 1f
    call getraw
    jc bad
    xor al, 0x20
1:  xor dh, al
    push cx
    mov cx, 8
2:  shl dx, 1
    jnc 3f
    xor dx, 0x1021
3:  loop 2b
    pop cx
    ret

# a byte as it comes; carry: none for a second
getraw:
    cmp byte ptr [port], 0
    jne getport
    push bx
    push es
    mov bx, 0x40
    mov es, bx
    mov bx, es:[0x6C]
1:  in al, 0x64
    test al, 1
    jnz 2f
    mov ax, es:[0x6C]
    sub ax, bx
    cmp ax, 19
    jb 1b
    stc
    jmp 3f
2:  in al, 0x60
    clc
3:  pop es
    pop bx
    ret

getport:                                        # the same from the port, and an eye on the keyboard
    mov dx, PORT
    mov si, 0x40
    mov fs, si
    mov si, fs:[0x6C]
1:  in ax, dx
    test ah, 1
    jnz 4f
    in al, 0x64
    test al, 1
    jz 2f
    in al, 0x60
    mov ah, al
    xchg ah, [key]
    cmp ax, 0x76                                # Esc; ah: the byte before it. F0h: only let go
    jne 3f
    mov byte ptr [esc_key], 1
    stc
    ret
3:  cmp al, 0xF0
    je 2f
    mov byte ptr [key], 0
2:  mov ax, fs:[0x6C]
    sub ax, si
    cmp ax, 19
    jb 1b
    stc
4:  ret

    .include "dos/fast.inc"

set_mode:                                       # al -> the controller's command byte; what waits in it is thrown away
    push ax
    mov al, 0x60
    out 0x64, al
    pop ax
    out 0x60, al
    in al, 0x60
    ret
wait_byte:                                      # a byte that is there or comes within a moment; carry: none
    mov cx, 200
1:  in al, 0x64
    test al, 1
    jnz 2f
    loop 1b
    stc
    ret
2:  in al, 0x60
    clc
    ret

# ---- out
send:                                           # the answer at si, with the sum of its characters
    xor bl, bl
1:  lodsb
    test al, al
    jz 2f
    add bl, al
    out 0xE9, al
    jmp 1b
2:  mov di, offset digits
    mov al, bl
    call hex
    mov ax, [digits]
    out 0xE9, al
    mov al, ah
    out 0xE9, al
    mov al, '\n'
    out 0xE9, al
    ret
hex8:
    mov cx, 4
1:  rol eax, 8
    push eax
    call hex
    pop eax
    loop 1b
    ret
hex:                                            # al -> two digits at di
    push ax
    shr al, 4
    call 1f
    pop ax
    and al, 15
1:  cmp al, 10
    sbb al, 0x69
    das
    stosb
    ret
puts:                                           # dx: 0-terminated, on the screen
    mov si, dx
1:  lodsb
    test al, al
    jz 2f
    mov dl, al
    mov ah, 2
    int 0x21
    jmp 1b
2:  ret
print:
    mov ah, 9
    int 0x21
    ret
fail:
    mov al, 3
    iret

commands:
    .byte 'M'; .word c_mkdir
    .byte 'O'; .word c_open
    .byte 'W'; .word c_write
    .byte 'C'; .word c_close
    .byte 'V'; .word c_verify
    .byte 'K'; .word c_kill
    .byte 'R'; .word c_read
    .byte 'F'; .word c_fast
    .byte 'T'; .word c_time
    .byte 'X'; .word c_exit
    .byte 0
hello:   .ascii "RECV: waiting for files from the serial cable. Esc ends.\r\n$"
newline: .ascii " ok\r\n$"
bye:     .ascii "RECV: done.\r\n$"
pong:    .asciz "~H0000012000."          # number 0, status 0, version 01, MAX in hex
handle:  .word 0
port:    .byte 0                              # 0: bytes come from the keyboard controller, else what set_port was told
wanted:  .byte 0
trial:   .byte 0
key:     .byte 0
esc_key: .byte 0

    .bss
last:     .space 2
idle:     .space 2
frame_sp: .space 2
saved:    .space 2
head:     .space 4
digits:   .space 2
answer:   .space 2 * PIECE + 16
    .balign 4
sum:      .space 4
table:    .space 1024
buf:      .space MAX + 1
