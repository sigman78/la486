# BLE.COM [command]: the devices of the Bluetooth receiver, an ESP32-C6 on the board (docs/bluetooth.md). It sends its command line to the
# receiver and prints the answer; what the commands are is up to the receiver's firmware. Esc sends STOP. Without a command: a menu for
# the usual ones, or LIST if the output goes to a file. The menu shows the receiver's lines as they come and looks only at how they start.
# The way there are two ports (open486's ble_text.v): 20Ch a byte, 20Dh { 0110, still sending, overflow, signs of life, a byte is there }.
# An answer is lines of text, the last one a full stop, or "!" and the reason for a failure. A 00h says that the receiver is still at work.
# tools/ble.py is the same for the computer at the other end of the cable. Exit code: 0, or 1 for a failure.
    .intel_syntax noprefix
    .code16
    .arch i386
    .set PORT, 0x20C
    .set MOST, 160                              # of a line; the receiver's are shorter
    .set ROWS, 12                               # of the menu's list
    .set WIDTH, 80                              # of a line kept for the menu, with its 0
    .set TEXT, 0x17                             # colours: grey on blue, black on cyan, yellow on blue
    .set BAR, 0x30
    .set NOTE, 0x1E
    .text
    .global _start
_start:
    cld
    mov ax, 0x2523                              # Ctrl-C is the same as Esc
    mov dx, offset ctrl_c
    int 0x21
    movzx bx, byte ptr [0x80]
    mov byte ptr [bx + 0x81], 0
    mov si, 0x81
1:  lodsb
    cmp al, ' '
    je 1b
    cmp al, 9
    je 1b
    dec si
    test al, al
    jnz 1f
    mov si, offset list
    mov ax, 0x4400                              # is standard output the screen?
    mov bx, 1
    int 0x21
    jc 1f
    and dl, 0x82
    cmp dl, 0x82
    jne 1f
    mov byte ptr [menu], 1
1:  mov dx, offset help
    mov al, [si]
    cmp al, '?'
    je good
    cmp word ptr [si], 0x3F2F                   # /?
    je good

    mov dx, PORT + 1
    in al, dx
    and al, 0xF0
    cmp al, 0x60
    mov dx, offset no_port
    jne bad
    mov cx, 10                                  # it says every 0.1 s that it is there
    call timer
1:  mov dx, PORT + 1
    in al, dx
    test al, 2
    jnz 1f
    call late
    jnc 1b
    mov dx, offset nobody
    jmp bad

# An empty line first: that ends what the receiver was at, and all before its name and the full stop is an old answer.
1:  out dx, al
    mov word ptr [fill], offset buffer
    push si
    mov si, offset nothing
    call send
    xor bp, bp                                  # 1: it has said its name
1:  mov cx, 28
    call line
    mov dx, offset nobody
    jc bad
    mov si, offset buffer
    mov di, offset name
    mov cx, offset NAME                         # (its length)
    repe cmpsb
    jne 2f
    mov bp, 1
2:  cmp word ptr [buffer], '.'
    jne 1b
    test bp, bp
    jz 1b
    pop si
    cmp byte ptr [menu], 0
    jne menu_start
    mov byte ptr [look], 1
    mov byte ptr [working], 0
    call send

answer:
    mov cx, 55                                  # 3 s
    call line
    mov dx, offset silent
    jc bad
    cmp word ptr [buffer], '.'
    mov dx, offset nothing
    je good
    mov dx, offset buffer
    mov bx, 1
    cmp byte ptr [buffer], '!'
    je 1f
    call print
    jmp answer
1:  inc dx
    call print
    mov dx, offset nothing
bad:
    mov al, 1
    jmp 1f
good:
    mov al, 0
1:  push ax
    mov bx, 1
    call print_text
    mov dx, PORT + 1                            # (no such port: FFh)
    in al, dx
    and al, 0xF4
    cmp al, 0x64
    jne 1f
    mov dx, offset lost
    call print_text
1:  pop ax
    mov ah, 0x4C
    int 0x21

ctrl_c:
    or byte ptr cs:[stop], 1
    iret

# ---- the text at dx, and a new line: to standard output, a file if there is a > on the command line. bx: 1
print:
    call print_text
    mov dx, offset crlf
print_text:
    mov di, dx
    xor al, al
    mov cx, -1
    repne scasb
    not cx
    dec cx
    jz 1f
    mov ah, 0x40
    int 0x21
1:  ret

# ---- time, in ticks of 55 ms: `late` sets carry when cx of them have gone by since `timer`
timer:
    call tick
    mov [last], ax
    ret
late:
    call tick
    cmp ax, [last]                              # counted one at a time: at midnight the BIOS starts at 0 again
    je 1f
    mov [last], ax
    sub cx, 1
    jnz 1f
    stc
    ret
1:  clc
    ret
tick:
    push ds
    push 0x40
    pop ds
    mov ax, [0x6C]
    pop ds
    ret

# ---- a line to the receiver: the text at si, and the end of the line
send:
    lodsb
    test al, al
    jz 1f
    call put
    jmp send
1:  mov al, 13
put:
    mov ah, al
    mov dx, PORT + 1
    mov cx, 4000                                # 10 us a byte; this is some ms
1:  in al, dx
    test al, 8
    loopnz 1b
    dec dx
    mov al, ah
    out dx, al
    ret

# ---- what the receiver has sent so far. Carry: no whole line yet, else it is in `buffer`, 0 at its end. Changes ax, dx, di
poll:
1:  mov dx, PORT
    in ax, dx
    test ah, 1
    jz 9f
    mov byte ptr [heard], 1
    test al, al
    jz 3f
    mov di, [fill]
    cmp al, 10
    je 2f
    cmp al, 13
    je 1b
    cmp di, offset buffer + MOST
    jae 1b
    stosb
    mov [fill], di
    jmp 1b
2:  mov byte ptr [di], 0
    mov word ptr [fill], offset buffer
    clc
    ret
3:  mov byte ptr [working], 1                   # a 00h: the command takes its time
    jmp 1b
9:  stc
    ret

# ---- a line from the receiver. Carry: nothing came for cx ticks. With `look` it looks at the keyboard, and sends STOP once.
# Other keys are for DOS, typed ahead; only a command that takes its time drops them, or they would hide the Esc.
line:
    mov [patience], cx
again:
    mov cx, [patience]
    call timer
1:  cmp byte ptr [look], 0
    je 4f
    mov ah, 1
    int 0x16
    jz 3f
    cmp al, 27
    je 2f
    cmp al, 3
    je 2f
    cmp byte ptr [working], 0
    je 3f
    xor ah, ah
    int 0x16
    jmp 3f
2:  xor ah, ah
    int 0x16
    or byte ptr [stop], 1
3:  cmp byte ptr [stop], 1
    jne 4f
    mov byte ptr [stop], 2
    push si
    mov si, offset stop_it
    call send
    pop si
    jmp again
4:  call poll
    jnc 5f
    cmp byte ptr [heard], 0
    mov byte ptr [heard], 0
    jne again
    call late
    jnc 1b
5:  ret

# ==== the menu
menu_start:
    mov [stack], sp
    call screen_on
    mov si, offset speed
    call set_speed
    mov byte ptr [pad_line], 0
    mov si, offset pad
    call set_pad                                # (an older receiver does not know it: then no line and no key)
    mov byte ptr [note], 0
devices:
    cmp byte ptr [pad_line], 0                  # Select and Start on the gamepad change it, too
    je 1f
    mov si, offset pad
    call set_pad
1:
    mov si, offset list
    mov di, offset paired
    mov cx, ROWS
    call collect
    mov si, offset paired                       # the devices' lines start with a number; a remark may come after them
    xor cx, cx
1:  mov word ptr [remark], offset nothing
    cmp cx, [count]
    jae 2f
    mov [remark], si
    mov al, [si]
    sub al, '1'
    cmp al, 9
    jae 2f
    inc cx
    add si, WIDTH
    jmp 1b
2:  mov [items], cx
    test cx, cx
    jnz 1f
    mov word ptr [remark], offset none
1:  mov ax, [chosen]
    call keep_in
    mov [chosen], ax
    mov word ptr [table], offset paired
    mov word ptr [title], offset title1
    mov word ptr [head], offset head1
    mov word ptr [below], offset speed_line
    mov word ptr [keys], offset keys1
    call draw
    mov cx, 18                                  # once a second: devices come and go
    call key
    jc devices
    mov byte ptr [note], 0
    cmp al, 27
    je quit
    cmp al, 3
    je quit
    cmp ah, 0x48
    je up
    cmp ah, 0x50
    je down
    cmp ah, 0x52                                # Ins
    je add_one
    cmp ah, 0x53                                # Del
    je remove
    cmp ah, 0x4D
    je faster
    cmp ah, 0x4B
    je slower
    cmp al, '+'
    je faster
    cmp al, '='
    je faster
    cmp al, '-'
    je slower
    or al, 0x20
    cmp al, 'a'
    je add_one
    cmp al, 'r'
    je remove
    cmp al, 'g'
    je other_pad
    cmp al, 'q'
    jne devices
quit:
    call screen_off
    mov dx, offset nothing
    jmp good
gone:
    mov sp, [stack]
    call screen_off
    mov dx, offset silent
    jmp bad
up:
    dec word ptr [chosen]
    jmp devices
down:
    inc word ptr [chosen]
    jmp devices

faster:
    mov al, 1
    jmp 1f
slower:
    mov al, -1
1:  add al, [speed_line + SPEED_AT]
    cmp al, '1'
    jb devices
    cmp al, '7'
    ja devices
    mov [speed_n], al
    mov si, offset speed_to
    call set_speed
    jmp devices
# the command at si, and its answer as the menu's line about the speed
set_speed:
    mov di, offset found
    mov cx, ROWS
    call collect
    jc 9f
    mov si, offset found
    mov al, [si + SPEED_AT]                     # "Mouse speed 4 of 7", or else a receiver that knows no speed
    sub al, '1'
    cmp al, 7
    jae 9f
    mov di, offset speed_line
    call copy
    mov si, offset own_speed
    dec di
    call copy
9:  ret

other_pad:
    mov si, offset pad_keys
    cmp byte ptr [pad_line + PAD_AT], 'j'
    je 1f
    mov si, offset pad_joystick
    cmp byte ptr [pad_line + PAD_AT], 'k'
    jne devices
1:  call set_pad
    jmp devices
# the same for the line about the gamepad
set_pad:
    mov di, offset found
    mov cx, ROWS
    call collect
    jc 9f
    mov si, offset found
    cmp word ptr [count], 0
    je 9f
    mov di, offset pad_line
    call copy
9:  ret

remove:
    cmp word ptr [items], 0
    je devices
    mov si, offset sure
    call set_note
    call draw
1:  mov cx, 18
    call key
    jc 1b
    mov byte ptr [note], 0
    or al, 0x20
    cmp al, 'y'
    jne devices
    call item
    mov al, [si]
    mov [forget_n], al
    mov si, offset forget
    mov di, offset found
    mov cx, ROWS
    call collect
    jc devices                                  # (the reason is in the note)
    mov si, offset found
    call set_note
    jmp devices

# what is in pairing mode, as the receiver finds it
add_one:
    mov ax, [chosen]
    mov [chosen_paired], ax
scan:
    mov word ptr [items], 0
    mov word ptr [count], 0
    mov word ptr [chosen], 0
    mov si, offset scan_it
    call send
1:  mov word ptr [table], offset found
    mov word ptr [title], offset title2
    mov word ptr [head], offset head2
    mov word ptr [remark], offset nothing
    mov word ptr [below], offset nothing
    mov word ptr [keys], offset keys2
    mov ax, [chosen]
    call keep_in
    mov [chosen], ax
    call draw
2:  mov cx, 55
    call timer
3:  call poll
    jnc 4f
    cmp byte ptr [heard], 0
    mov byte ptr [heard], 0
    jne 2b
    mov ah, 1
    int 0x16
    jnz 5f
    call late
    jnc 3b
    jmp gone
4:  cmp word ptr [buffer], '.'                  # its time is over: once more
    je scan
    cmp byte ptr [buffer], '!'                  # somebody else gave it a command
    je 7f
    cmp word ptr [buffer + 1], 0x2020           # a letter and two spaces
    jne 2b
    mov word ptr [room], ROWS
    call store
    mov ax, [count]
    mov [items], ax
    jmp 1b
5:  xor ah, ah
    int 0x16
    cmp al, 27
    je 6f
    cmp al, 3
    je 6f
    cmp al, 13
    je pair
    dec word ptr [chosen]
    cmp ah, 0x48
    je 1b
    add word ptr [chosen], 2
    cmp ah, 0x50
    je 1b
    dec word ptr [chosen]
    or al, 0x20
    cmp al, 'r'
    jne 2b
    mov byte ptr [note], 0
    call end_scan
    jmp scan
6:  mov byte ptr [note], 0
    call end_scan
    jmp 8f
7:  mov si, offset buffer + 1
    call set_note
8:  mov ax, [chosen_paired]
    mov [chosen], ax
    jmp devices

pair:
    cmp word ptr [items], 0
    je 2b
    call item
    mov al, [si]
    mov [pair_n], al
    call end_scan
    mov si, offset wait_for_it
    call set_note
    mov word ptr [keys], offset keys3
    call draw
    mov byte ptr [stop], 0
    mov byte ptr [look], 1
    mov si, offset pair_it
    call send
1:  mov cx, 55
    call line
    jc gone
    cmp word ptr [buffer], '.'
    je 3f
    mov si, offset buffer
    cmp byte ptr [si], '!'
    je 2f
    call set_note                               # what it found, the code to type, and at the end what was paired
    call draw
    jmp 1b
2:  inc si
    call set_note
    mov byte ptr [look], 0
    jmp scan
3:  mov byte ptr [look], 0
    jmp 8b

end_scan:
    mov si, offset stop_it
    call send
1:  mov cx, 55
    call line
    jc gone
    cmp word ptr [buffer], '.'
    je 2f
    cmp byte ptr [buffer], '!'
    jne 1b
2:  ret

# ---- the command at si; the lines of its answer to the table at di, cx at most. Carry: it failed, the note says why
collect:
    mov [table], di
    mov [room], cx
    mov word ptr [count], 0
    call send
1:  mov cx, 55
    call line
    jc gone
    cmp word ptr [buffer], '.'
    je 3f                                       # (carry is clear)
    cmp byte ptr [buffer], '!'
    je 2f
    call store
    jmp 1b
2:  mov si, offset buffer + 1
    call set_note
    stc
3:  ret
store:                                          # `buffer` as the table's next line
    mov ax, [count]
    cmp ax, [room]
    jae copied
    inc word ptr [count]
    call at_line
    mov di, si
    mov si, offset buffer
copy:                                           # si to di, as much as a line of the menu holds; di behind the 0
    mov cx, WIDTH - 4
1:  lodsb
    stosb
    test al, al
    jz copied
    loop 1b
    mov byte ptr [di - 1], 0
copied:
    ret
set_note:
    mov di, offset note
    jmp copy
item:                                           # si: the chosen line
    mov ax, [chosen]
at_line:                                        # si: line ax of the table
    imul si, ax, WIDTH
    add si, [table]
    ret
keep_in:                                        # ax: from 0 to the last item
    cmp ax, [items]
    jl 1f
    mov ax, [items]
    dec ax
1:  test ax, ax
    jns 1f
    xor ax, ax
1:  ret
key:                                            # -> ax. Carry: none for cx ticks
    call timer
1:  mov ah, 1
    int 0x16
    jnz 2f
    call late
    jnc 1b
    ret
2:  xor ah, ah
    int 0x16
    clc
    ret

# ---- the screen: 25 lines, straight into its memory
screen_on:
    mov ah, 0x0F
    int 0x10
    mov word ptr [video], 0xB000
    cmp al, 7
    je 1f
    mov byte ptr [video + 1], 0xB8
    cmp al, 2
    je 1f
    cmp al, 3
    je 1f
    mov ax, 3
    int 0x10
    xor bh, bh
1:  mov ah, 3
    int 0x10
    mov [cursor], cx
    push ds
    push 0x40
    pop ds
    mov si, [0x4E]                              # where the page that is seen starts
    pop ds
    mov [page], si
    mov di, offset saved
    push ds
    mov ds, [video]
    mov cx, 2000
    rep movsw
    pop ds
    mov cx, 0x2000                              # no cursor
    jmp 1f
screen_off:
    mov si, offset saved
    mov di, [page]
    push es
    mov es, [video]
    mov cx, 2000
    rep movsw
    pop es
    mov cx, [cursor]
1:  mov ah, 1
    int 0x10
    ret

draw:
    push es
    mov es, [video]
    mov di, [page]
    mov ah, BAR
    mov si, [title]
    call row
    mov ah, TEXT
    mov cx, 1
    call empty_rows
    mov si, [head]
    call row
    mov cx, 1
    call empty_rows
    xor bx, bx
1:  mov ah, TEXT
    mov si, offset nothing
    cmp bx, [items]
    jae 2f
    imul si, bx, WIDTH
    add si, [table]
    cmp bx, [chosen]
    jne 2f
    mov ah, BAR
2:  call row
    inc bx
    cmp bx, ROWS
    jb 1b
    mov ah, TEXT
    mov cx, 1
    call empty_rows
    mov si, [remark]
    call row
    mov ah, NOTE
    mov si, offset note
    call row
    mov ah, TEXT
    mov cx, 1
    call empty_rows
    mov si, [below]
    call row
    mov si, [below]                             # the gamepad's line only beside the mouse's
    cmp si, offset nothing
    je 3f
    mov si, offset pad_line
3:  call row
    mov cx, 2
    call empty_rows
    mov ah, BAR
    mov si, [keys]
    call row
    pop es
    ret
empty_rows:                                     # cx of them
    push cx
    mov si, offset nothing
    call row
    pop cx
    loop empty_rows
    ret
row:                                            # the text at si in colour ah, two columns in, and the rest of the line empty
    mov cx, 78
    mov al, ' '
    stosw
    stosw
1:  lodsb
    test al, al
    jz 2f
    stosw
    loop 1b
    ret
2:  mov al, ' '
    rep stosw
    ret

list:    .asciz "LIST"
scan_it: .asciz "SCAN 300"
pair_it: .ascii "PAIR "
pair_n:  .asciz "A"
forget:  .ascii "FORGET "
forget_n: .asciz "1"
speed:   .asciz "SPEED"
speed_to: .ascii "SPEED "
speed_n: .asciz "4"
pad:     .asciz "PAD"
pad_keys: .asciz "PAD KEYS"
pad_joystick: .asciz "PAD JOYSTICK"
    .set PAD_AT, 9                              # the first letter in "Gamepad: keys"
title1:  .asciz "Bluetooth keyboards, mice and gamepads"
head1:   .asciz "Paired devices"
keys1:   .asciz "A Add   Del Remove   + - Mouse speed   G Gamepad mode   Esc End"
title2:  .asciz "Add a device"
head2:   .asciz "Put the device into pairing mode. It appears here after a few seconds."
keys2:   .asciz "Enter Pair   R Search again   Esc Back"
keys3:   .asciz "Esc Stop"
none:    .asciz "No devices are paired. Press A to add one."
sure:    .asciz "Remove this device? Y or N"
wait_for_it: .asciz "Connecting..."
own_speed: .asciz "   (4 is the mouse's own)"
    .set SPEED_AT, 12                           # the number in "Mouse speed 4 of 7"
stop_it: .asciz "STOP"
nothing: .byte 0
crlf:    .asciz "\r\n"
name:    .ascii "la486 Bluetooth receiver"
    .set NAME, . - name
no_port: .asciz "This bitstream has no ports for a Bluetooth receiver.\r\n"
nobody:  .asciz "The Bluetooth receiver does not answer. Is the ESP32-C6 plugged in, with la486's\r\nfirmware?\r\n"
silent:  .asciz "The Bluetooth receiver has gone silent.\r\n"
lost:    .asciz "(Some of the answer was lost.)\r\n"
help:
    .ascii "Bluetooth keyboards, mice and gamepads\r\n\n"
    .ascii "BLE                 a menu\r\n"
    .ascii "BLE LIST            the paired devices\r\n"
    .ascii "BLE SCAN [seconds]  what is in pairing mode nearby, with letters\r\n"
    .ascii "BLE PAIR B          pairs one of them; or BLE PAIR KEYBOARD, MOUSE, PAD\r\n"
    .ascii "BLE FORGET 2        removes a paired device; or BLE FORGET ALL\r\n"
    .ascii "BLE SPEED [1-7]     the mouse's speed\r\n"
    .ascii "BLE PAD KEYS        the gamepad is keys; BLE PAD JOYSTICK: a joystick\r\n"
    .asciz "BLE WATCH           every report as it arrives\r\n\nEsc ends SCAN, PAIR and WATCH.\r\n"
stop:    .byte 0                                # bit 0: Esc was pressed, bit 1: the receiver knows
menu:    .byte 0
look:    .byte 0                                # Esc sends STOP while a line is waited for
heard:   .byte 0
working: .byte 0
chosen:  .word 0
speed_line: .byte 0
_end:
    .macro SPACE name, bytes
    .set \name, free
    .set free, free + \bytes
    .endm
    .set free, _end + WIDTH * 2                 # (speed_line)
    .irp name, last, patience, fill, stack, count, room, items, table, title, head, remark, below, keys, chosen_paired, video, page, cursor
    SPACE \name, 2
    .endr
    SPACE note, WIDTH
    SPACE pad_line, WIDTH
    SPACE buffer, MOST+2
    SPACE paired, WIDTH*ROWS
    SPACE found, WIDTH*ROWS
    SPACE saved, 4000
