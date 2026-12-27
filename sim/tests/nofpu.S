# The CPU without x87: how programs look for one, that x87 instructions do nothing and are skipped at their full length,
# and the "no coprocessor" exception (vector 7) with CR0.EM or TS, which x87 emulators live on.
        .include "common.inc"
main:   SAY     "no-x87 test\n"
        mov     word ptr [0x1C], offset nm      # vector 7
        mov     word ptr [0x1E], 0
        mov     eax, cr0
        test    al, 0x0C                        # the BIOS left EM and TS clear
        MUST    z, 0x01
        # ---- the usual ways to find an x87
        fninit
        mov     word ptr [m], 0x5A5A
        fnstsw  [m]
        cmp     word ptr [m], 0x5A5A
        MUST    e, 0x10
        fnstcw  [m]
        cmp     word ptr [m], 0x5A5A
        MUST    e, 0x11
        mov     eax, 0x12345678
        fnstsw  ax
        mov     ebx, eax
        cmp     eax, 0x1234FFFF
        MUST    e, 0x12
        mov     eax, 1
        cpuid
        mov     ebx, eax
        mov     ecx, edx
        test    dl, 1
        MUST    z, 0x13
        and     ax, 0x0FF0
        cmp     ax, 0x0420                      # a 486SX
        MUST    e, 0x14
        int     0x11
        test    al, 2                           # equipment: no coprocessor
        MUST    z, 0x15
        mov     al, 0x14
        out     0x70, al
        in      al, 0x71
        test    al, 2
        MUST    z, 0x16
        # ---- every form is skipped at its length, and no memory changes
        lea     di, area
        mov     cx, 64
        mov     ax, 0xC3A5
        rep stosw
        xor     cx, cx
        lea     bx, area
        xor     si, si
        xor     di, di
        mov     ebp, offset area
        fld     dword ptr [bx]
        inc     cx
        fld     qword ptr [bx + si + 8]
        inc     cx
        fstp    tbyte ptr [bx + di + 0x10]
        inc     cx
        fst     dword ptr [area]
        inc     cx
        fistp   word ptr [bp + 0x20]
        inc     cx
        fistp   qword ptr [ebp + 0x20]
        inc     cx
        fst     qword ptr [ebx + esi * 4 + 0x12]
        inc     cx
        fstp    dword ptr [esi * 8 + area]
        inc     cx
        fnstenv [area]
        inc     cx
        fnsave  [area]
        inc     cx
        fbstp   tbyte ptr [area + 3]
        inc     cx
        .byte   0x66, 0xDD, 0x36                # FNSAVE, 32-bit form: 27 pieces with an x87
        .word   area
        inc     cx
        fldcw   [area]
        inc     cx
        fldenv  [area]
        inc     cx
        frstor  [area]
        inc     cx
        fadd    st, st(3)
        inc     cx
        fxch
        inc     cx
        fsqrt
        inc     cx
        fwait
        inc     cx
        fnclex
        inc     cx
        cmp     cx, 20
        MUST    e, 0x20
        cmp     word ptr [count], 0
        MUST    e, 0x21
        lea     di, area
        mov     cx, 64
        mov     ax, 0xC3A5
        repe scasw
        MUST    e, 0x22
        # ---- EM = 1: each x87 instruction faults at its own address, WAIT does not
        mov     eax, cr0
        or      al, 0x04
        mov     cr0, eax
        mov     word ptr [skip], 2
e1:     fninit
        cmp     word ptr [at], offset e1
        MUST    e, 0x30
e2:     fnstsw  ax
        cmp     word ptr [at], offset e2
        MUST    e, 0x31
        mov     word ptr [skip], 4
e3:     fld     dword ptr [area]
        cmp     word ptr [at], offset e3
        MUST    e, 0x32
        mov     word ptr [skip], 5
e4:     fstp    qword ptr es:[area]
        cmp     word ptr [at], offset e4
        MUST    e, 0x33
        fwait
        cmp     word ptr [count], 4
        MUST    e, 0x34
        # ---- TS = 1: the same; WAIT faults if MP is set too
        mov     eax, cr0
        and     al, 0xF1
        or      al, 0x08
        mov     cr0, eax
        fwait
        cmp     word ptr [count], 4
        MUST    e, 0x40
        mov     word ptr [skip], 2
e5:     fninit
        cmp     word ptr [at], offset e5
        MUST    e, 0x41
        mov     eax, cr0
        or      al, 0x02
        mov     cr0, eax
        mov     word ptr [skip], 1
e6:     fwait
        cmp     word ptr [at], offset e6
        MUST    e, 0x42
        clts
        fninit
        fwait
        cmp     word ptr [count], 6
        MUST    e, 0x43
        # ---- an exception right after memory writes and before a jump: nothing around it is lost
        mov     eax, cr0
        and     al, 0xF1
        or      al, 0x04
        mov     cr0, eax
        mov     word ptr [skip], 2
        mov     word ptr [count], 0
        mov     cx, 200
        xor     ebx, ebx
1:      mov     [m], cx
        fadd    st, st(1)
        add     bx, [m]
        fmul    st, st(2)
        loop    1b
        cmp     ebx, 20100
        MUST    e, 0x50
        cmp     word ptr [count], 400
        MUST    e, 0x51
        mov     eax, cr0
        and     al, 0xF1
        mov     cr0, eax
        jmp     pass

nm:     push    bp                              # vector 7: note the address, go on after the instruction
        mov     bp, sp
        push    ax
        mov     ax, [bp + 2]
        mov     cs:[at], ax
        add     ax, cs:[skip]
        mov     [bp + 2], ax
        inc     word ptr cs:[count]
        pop     ax
        pop     bp
        iret
        .p2align 2
m:      .word   0
at:     .word   0
skip:   .word   2
count:  .word   0
        .p2align 4
area:   .fill   128, 1, 0
