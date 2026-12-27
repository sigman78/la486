# The frame of our boot-sector tests (put on the disk by open486's bios/sys/test/mkdisk.py): sector 0 loads the rest to
# 0:7E00 and runs `main`. Text goes to the console port 8888h, the exit code to 888Ch (0: PASS), as in open486's tests.
        .intel_syntax noprefix
        .code16
        .arch i486
        .arch .387
        .text
        .globl _start
_start: cli
        xor     ax, ax
        mov     ds, ax
        mov     es, ax
        mov     ss, ax
        mov     sp, 0x7C00
        sti
        mov     ax, 0x0208
        mov     cx, 0x0002
        mov     dx, 0x0080
        mov     bx, 0x7E00
        int     0x13
        jnc     main
        mov     al, 0xEE
        mov     dx, 0x888C
        out     dx, al
        hlt
        .org    510
        .byte   0x55, 0xAA

        .macro  SAY text
        jmp     9f
8:      .asciz  "\text"
9:      push    si
        lea     si, 8b
        call    puts
        pop     si
        .endm
# a check: number N fails unless the flags say so
        .macro  MUST cond, n
        j\cond  9f
        mov     ax, \n
        jmp     fail
9:
        .endm

puts:   push    ax
        push    dx
        mov     dx, 0x8888
1:      lodsb
        test    al, al
        jz      2f
        out     dx, al
        jmp     1b
2:      pop     dx
        pop     ax
        ret
hex32:  push    cx                      # EAX
        mov     cx, 8
1:      rol     eax, 4
        call    hexd
        loop    1b
        pop     cx
        ret
hexd:   push    ax
        push    dx
        and     al, 15
        add     al, '0'
        cmp     al, '9'
        jbe     1f
        add     al, 7
1:      mov     dx, 0x8888
        out     dx, al
        pop     dx
        pop     ax
        ret
pass:   SAY     "PASS\n"
        xor     al, al
        jmp     1f
fail:   push    ax                      # AX = the check's number, EBX and ECX are shown too
        SAY     "FAIL at check "
        movzx   eax, ax
        call    hex32
        SAY     " ebx "
        mov     eax, ebx
        call    hex32
        SAY     " ecx "
        mov     eax, ecx
        call    hex32
        SAY     "\n"
        pop     ax
1:      mov     dx, 0x888C
        out     dx, al
        cli
        hlt
        jmp     1b
