# The 32 MB memory map: what the BIOS reports, that all of the 30 MB is there once, and that nothing above it, nor the
# video memory that lives in the same SDRAM, touches it.
        .include "common.inc"
        .set    TOP, 30 << 20
main:   SAY     "memory map test\n"
        mov     ax, 0x0003                      # the BIOS's logo is still there, and B8000h is not, until someone asks
        int     0x10
        # ---- what the BIOS says
        mov     ah, 0x88
        int     0x15
        movzx   ebx, ax
        cmp     ax, 29 * 1024
        MUST    e, 0x01
        mov     ax, 0xE801
        xor     cx, cx
        xor     dx, dx
        int     0x15
        movzx   ebx, bx
        cmp     cx, 15 * 1024
        MUST    e, 0x02
        mov     bx, dx
        cmp     dx, 14 * 16
        MUST    e, 0x03
        xor     ebx, ebx
1:      mov     eax, 0xE820
        mov     edx, 0x534D4150
        mov     ecx, 20
        lea     di, e820
        int     0x15
        MUST    nc, 0x04
        test    ebx, ebx
        jnz     1b
        mov     ebx, [e820 + 8]
        mov     ecx, [e820]
        cmp     ecx, 1 << 20
        MUST    e, 0x05
        cmp     ebx, 29 << 20
        MUST    e, 0x06
        # ---- flat ES and FS, A20 on
        cli
        in      al, 0x92
        or      al, 2
        and     al, 0xFE
        out     0x92, al
        lgdt    [gdt_ptr]
        mov     eax, cr0
        or      al, 1
        mov     cr0, eax
        jmp     2f
2:      mov     bx, 8
        mov     es, bx
        and     al, 0xFE
        mov     cr0, eax
        jmp     3f
3:      xor     ax, ax
        mov     es, ax                          # the limit stays
        # ---- one dword in every 32 KB, at a moving place: every one must keep its own value (all of these share a few
        #      lines of the 64 KB L2, so they are read from the SDRAM)
        SAY     "RAM\n"
        mov     edi, 1 << 20
4:      call    spot
        mov     eax, edi
        xor     eax, 0x5A5A1234
        mov     es:[esi], eax
        add     edi, 0x8000
        cmp     edi, TOP
        jb      4b
        mov     edi, 1 << 20
5:      call    spot
        mov     ebx, es:[esi]
        mov     ecx, esi
        mov     eax, edi
        xor     eax, 0x5A5A1234
        cmp     eax, ebx
        MUST    e, 0x10
        add     edi, 0x8000
        cmp     edi, TOP
        jb      5b
        # ---- bytes and words, also across dwords and lines, up to the last byte
        SAY     "bytes\n"
        mov     edi, TOP - 0x100
        mov     ecx, 0x100
        xor     al, al
6:      mov     es:[edi + ecx - 1], cl
        dec     ecx
        jnz     6b
        mov     word ptr es:[edi + 0x0F], 0xA1A2
        mov     dword ptr es:[edi + 0x2E], 0xB1B2B3B4
        mov     word ptr es:[edi + 0x43], 0xC1C2
        mov     byte ptr es:[edi + 0xFF], 0xD1
        wbinvd
        mov     ebx, es:[edi + 0x0C]
        cmp     ebx, 0xA20F0E0D
        MUST    e, 0x20
        mov     ebx, es:[edi + 0x10]
        cmp     ebx, 0x141312A1
        MUST    e, 0x21
        mov     ebx, es:[edi + 0x2C]
        cmp     ebx, 0xB3B42E2D
        MUST    e, 0x22
        mov     ebx, es:[edi + 0x30]
        cmp     ebx, 0x3433B1B2
        MUST    e, 0x23
        mov     ebx, es:[edi + 0x40]
        cmp     ebx, 0xC2434241
        MUST    e, 0x24
        mov     ebx, es:[edi + 0xFC]
        cmp     ebx, 0xD1FFFEFD
        MUST    e, 0x25
        # ---- above the RAM: all ones, and writes reach nothing (30, 31.75, 32, 62 and 126 MB, where the SDRAM would
        #      repeat itself or the video memory is)
        SAY     "above\n"
        lea     si, holes
7:      mov     edi, [si]
        add     si, 4
        test    edi, edi
        jz      8f
        mov     ecx, edi
        mov     ebx, es:[edi]
        cmp     ebx, -1
        MUST    e, 0x30
        mov     dword ptr es:[edi], 0x12345678
        jmp     7b
8:      wbinvd
        # ---- the video memory: text at B8000h, the SVGA frame buffer at E0000000h (1.75 MB)
        SAY     "video\n"
        mov     edi, 0xB8000 + 0x7000           # (not on the screen)
        mov     ecx, 64
9:      mov     word ptr es:[edi + ecx * 2 - 2], cx
        dec     ecx
        jnz     9b
        mov     esi, 0xE0000000
        mov     dword ptr es:[esi], 0x11223344
        mov     dword ptr es:[esi + 0x1BFFFC], 0x55667788
        wbinvd
        mov     ecx, 64
9:      mov     bx, es:[edi + ecx * 2 - 2]
        cmp     bx, cx
        MUST    e, 0x40
        dec     ecx
        jnz     9b
        mov     ebx, es:[esi]
        cmp     ebx, 0x11223344
        MUST    e, 0x41
        mov     ebx, es:[esi + 0x1BFFFC]
        cmp     ebx, 0x55667788
        MUST    e, 0x42
        # ---- and none of that changed the RAM
        SAY     "RAM again\n"
        mov     esi, TOP
        mov     ebx, es:[esi - 4]
        cmp     ebx, 0xD1FFFEFD
        MUST    e, 0x50
        mov     edi, 1 << 20
10:     call    spot
        mov     ebx, es:[esi]
        mov     ecx, esi
        mov     eax, edi
        xor     eax, 0x5A5A1234
        cmp     eax, ebx
        MUST    e, 0x51
        add     edi, 0x8000
        cmp     edi, TOP - 0x8000               # (the last one was overwritten by the byte test or not: leave it)
        jb      10b
        jmp     pass

spot:   mov     esi, edi                        # ESI = a dword of the 32 KB block at EDI, another one in each block
        shr     esi, 15
        imul    esi, esi, 1236
        and     esi, 0x7FFC
        add     esi, edi
        ret
        .p2align 2
holes:  .long   TOP, TOP + 0x1BFFFC, TOP + 0x1C0000, (32 << 20) - 4, 32 << 20, (32 << 20) + 0x100000, 62 << 20, 126 << 20, (128 << 20) - 4, 128 << 20, 0
gdt:    .quad   0, 0x00CF92000000FFFF
gdt_ptr: .word  15
        .long   gdt
e820:   .fill   20, 1, 0
