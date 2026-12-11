@ The known loop of the cycle estimate's self-test (estimate.sh
@ --selftest): ITERATIONS times load, add, store with post-increment,
@ subtract with flags, branch; run alone under QEMU (little-endian, ARM
@ state), its instructions traced by cycle_trace.c between the entry of
@ known_loop and the return after the bl, estimated by estimate.py and
@ by hand from DDI 0460D Tables B-2, B-3, B-10 and B-12.

        .syntax unified
        .arm
        .text
        .global _start
_start:
        ldr     sp, =0x80000
        ldr     r0, =buffer
        ldr     r1, =ITERATIONS
        bl      known_loop
        mov     r0, #0x18               @ SYS_EXIT
        ldr     r1, =0x20026            @ ADP_Stopped_ApplicationExit
        svc     0x123456
1:      b       1b

        .global known_loop
        .type   known_loop, %function
known_loop:
1:      ldr     r3, [r0]
        add     r3, r3, #1
        str     r3, [r0], #4
        subs    r1, r1, #1
        bne     1b
        bx      lr
        .ltorg

        .bss
        .balign 8
buffer: .space  4 * ITERATIONS
