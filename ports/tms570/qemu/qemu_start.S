@ The start of the on-board's program under QEMU's Cortex-R5F on the
@ machine "none" (ports/tms570/qemu.sh), in place of the runtime's
@ crt0, which sets up the TMS570's own registers: the vectors (every
@ trap ends the run with exit status 10 + its vector's number), a stack
@ per mode, the FPU on, the main stack filled with a pattern for its
@ high-water mark, .bss cleared (.data is in place: the emulator loads
@ the image where it is linked), then main. Also the semihosting call,
@ the high-water mark and the core's cycle counter for Qemu_Host.

        .syntax unified
        .arm

        .section .vectors, "ax"
        .global _start
_start:
        b       reset
        b       trap_undef
        b       trap_svc
        b       trap_prefetch
        b       trap_data
        b       trap_reserved
        b       trap_irq
        b       trap_fiq

trap_undef:     mov     r4, #1
                b       trap
trap_svc:       mov     r4, #2
                b       trap
trap_prefetch:  mov     r4, #3
                b       trap
trap_data:      mov     r4, #4
                b       trap
trap_reserved:  mov     r4, #5
                b       trap
trap_irq:       mov     r4, #6
                b       trap
trap_fiq:       mov     r4, #7
trap:           add     r0, r4, #10
                b       qemu_exit

        .text
        .equ    STACK_PATTERN, 0x5AA5C33C

@ a 32-bit value in a register without a literal pool: a pool is data
@ inside code, which the BE-8 link would have to tell from code
        .macro  addr reg, value
        movw    \reg, #:lower16:\value
        movt    \reg, #:upper16:\value
        .endm

reset:
        @ data big endian (CPSR.E): QEMU's reset leaves it clear, even
        @ with cfgend=on, which only sets it for the exceptions (SCTLR.EE)
        setend  be
        @ a stack per mode: undefined, abort, IRQ, FIQ, then supervisor,
        @ the mode main runs in
        cps     #0x1b
        addr    sp, __undef_stack_top
        cps     #0x17
        addr    sp, __abort_stack_top
        cps     #0x12
        addr    sp, __irq_stack_top
        cps     #0x11
        addr    sp, __fiq_stack_top
        cps     #0x13
        addr    sp, __stack_top

        @ the FPU: CP10 and CP11 full access, then FPEXC.EN
        mrc     p15, 0, r0, c1, c0, 2
        orr     r0, r0, #(0xf << 20)
        mcr     p15, 0, r0, c1, c0, 2
        isb
        mov     r0, #0x40000000
        vmsr    fpexc, r0

        @ the main stack filled with the pattern
        addr    r0, __stack_bottom
        addr    r1, __stack_top
        addr    r2, STACK_PATTERN
1:      cmp     r0, r1
        strlo   r2, [r0], #4
        blo     1b

        @ .bss cleared
        addr    r0, __bss_start
        addr    r1, __bss_end
        mov     r2, #0
2:      cmp     r0, r1
        strlo   r2, [r0], #4
        blo     2b

        bl      main
        b       qemu_exit

@ qemu_exit (status): SYS_EXIT_EXTENDED, the emulator's exit status
        .global qemu_exit
qemu_exit:
        addr    r2, exit_block
        addr    r3, 0x20026
        str     r3, [r2]
        str     r0, [r2, #4]
        mov     r1, r2
        mov     r0, #0x20
        svc     0x123456
3:      b       3b

@ qemu_semihost (op, arg) return r0: one semihosting call
        .global qemu_semihost
qemu_semihost:
        svc     0x123456
        bx      lr

@ qemu_stack_used return the bytes of the main stack ever written: from
@ its top down to the deepest word that no longer holds the pattern
        .global qemu_stack_used
qemu_stack_used:
        addr    r0, __stack_bottom
        addr    r1, __stack_top
        addr    r2, STACK_PATTERN
4:      cmp     r0, r1
        bhs     5f
        ldr     r3, [r0]
        cmp     r3, r2
        addeq   r0, r0, #4
        beq     4b
5:      sub     r0, r1, r0
        bx      lr

@ qemu_stack_refill: the pattern again below the caller's frame (64 bytes
@ under sp kept for this call), so that the next qemu_stack_used tells
@ the depth reached from here on
        .global qemu_stack_refill
qemu_stack_refill:
        addr    r0, __stack_bottom
        sub     r1, sp, #64
        addr    r2, STACK_PATTERN
7:      cmp     r0, r1
        strlo   r2, [r0], #4
        blo     7b
        bx      lr

@ qemu_cycles_start return 1: the performance monitor's cycle counter
@ (PMCCNTR) reset and started. ID_DFR0 is not asked: QEMU's Cortex-R5F
@ gives 0 in its PerfMon field (bits 27..24) yet has the counter; under
@ -icount shift=0 it counts the instructions executed
        .global qemu_cycles_start
qemu_cycles_start:
        mrc     p15, 0, r1, c9, c12, 0
        orr     r1, r1, #5
        mcr     p15, 0, r1, c9, c12, 0
        mov     r1, #0x80000000
        mcr     p15, 0, r1, c9, c12, 1
        isb
        mov     r0, #1
        bx      lr

@ qemu_cycles return the cycle counter (PMCCNTR)
        .global qemu_cycles
qemu_cycles:
        mrc     p15, 0, r0, c9, c13, 0
        bx      lr

        .bss
        .align  2
exit_block:
        .space  8
