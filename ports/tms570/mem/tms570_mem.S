@ memcpy and memset for the on-board on the Cortex-R5F, linked ahead of
@ the light runtime's (libgnat.a: s-memcop.o and s-memset.o copy and
@ clear one word per loop of four and three instructions; the compiler
@ calls them for every copy and default initialisation of a large
@ record, about half the instructions of the heaviest cycle). Here
@ eight words per load-multiple and store-multiple: bytes up to the
@ destination's word boundary, aligned blocks of 32 bytes, then words,
@ then bytes; a source whose offset in a word differs from the
@ destination's (a record that packs a component at an odd offset):
@ bytes up to the destination's word boundary, then each word of the
@ destination merged from two aligned words of the source (a load
@ never leaves the aligned word of a byte of the source), then bytes.
@ The
@ same contract as the C library's: the regions of memcpy do not
@ overlap (memmove stays the runtime's), both return the destination.
@ They call nothing; their frames (36 and 32 bytes) are measured by
@ ports/tms570/stack.sh from this file's object (stack.py --object).
@ Word copies are the same in either byte order (BE-32 on the board,
@ BE-8 under QEMU).

        .syntax unified
        .arm

@ void *memcpy (void *dst r0, const void *src r1, size_t n r2)
        .section .text.memcpy, "ax"
        .global memcpy
        .type   memcpy, %function
        .align  2
memcpy:
        push    {r0, r4-r10, lr}
        eor     r3, r0, r1
        tst     r3, #3
        bne     6f                      @ offsets in a word differ
4:      tst     r0, #3                  @ bytes up to the word boundary
        beq     5f
        subs    r2, r2, #1
        blo     9f
        ldrb    r3, [r1], #1
        strb    r3, [r0], #1
        b       4b
5:      subs    r2, r2, #32
        blo     1f
0:      ldmia   r1!, {r3-r10}
        stmia   r0!, {r3-r10}
        subs    r2, r2, #32
        bhs     0b
1:      adds    r2, r2, #32             @ 0 .. 31 bytes left
3:      subs    r2, r2, #4
        ldrhs   r3, [r1], #4
        strhs   r3, [r0], #4
        bhs     3b
        add     r2, r2, #4              @ 0 .. 3 bytes left
2:      subs    r2, r2, #1
        ldrbhs  r3, [r1], #1
        strbhs  r3, [r0], #1
        bhs     2b
9:      pop     {r0, r4-r10, pc}
6:      tst     r0, #3                  @ bytes up to the word boundary
        beq     7f
        subs    r2, r2, #1
        blo     9b
        ldrb    r3, [r1], #1
        strb    r3, [r0], #1
        b       6b
7:      cmp     r2, #4
        blo     2b                      @ less than a word: bytes
        and     r8, r1, #3
        lsl     r8, r8, #3              @ the source's offset in bits
        rsb     r9, r8, #32
        bic     r1, r1, #3
        ldr     r4, [r1], #4            @ the word of the first byte
        sub     r2, r2, #4
8:      ldr     r5, [r1], #4            @ big-endian: the first byte is
        lsl     r3, r4, r8              @ the most significant
        orr     r3, r3, r5, lsr r9
        str     r3, [r0], #4
        mov     r4, r5
        subs    r2, r2, #4
        bhs     8b
        add     r2, r2, #4              @ 0 .. 3 bytes left
        sub     r1, r1, #4
        add     r1, r1, r8, lsr #3      @ the next byte of the source
        b       2b
        .size   memcpy, . - memcpy

@ void *memset (void *dst r0, int c r1, size_t n r2)
        .section .text.memset, "ax"
        .global memset
        .type   memset, %function
        .align  2
memset:
        push    {r0, r4-r9, lr}
        and     r1, r1, #255
        orr     r1, r1, r1, lsl #8
        orr     r1, r1, r1, lsl #16
4:      tst     r0, #3                  @ bytes up to the word boundary
        beq     5f
        subs    r2, r2, #1
        blo     9f
        strb    r1, [r0], #1
        b       4b
5:      subs    r2, r2, #32
        blo     1f
        mov     r3, r1
        mov     r4, r1
        mov     r5, r1
        mov     r6, r1
        mov     r7, r1
        mov     r8, r1
        mov     r9, r1
0:      stmia   r0!, {r1, r3-r9}
        subs    r2, r2, #32
        bhs     0b
1:      adds    r2, r2, #32             @ 0 .. 31 bytes left
3:      subs    r2, r2, #4
        strhs   r1, [r0], #4
        bhs     3b
        add     r2, r2, #4              @ 0 .. 3 bytes left
2:      subs    r2, r2, #1
        strbhs  r1, [r0], #1
        bhs     2b
9:      pop     {r0, r4-r9, pc}
        .size   memset, . - memset
