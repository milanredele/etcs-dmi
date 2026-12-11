# The start of the DMI's trial program on QEMU's 32-bit RISC-V machine
# virt (ports/dmi/run.sh), in machine mode, in place of a board's crt0,
# which the light runtime light-rv32imafc does not have: the global
# pointer and the stack, the FPU on, a trap ends the run with exit status
# 10 + the cause (mcause, an exception: below 16), .data copied from its
# place in the flash to the RAM, .bss cleared, the main stack filled with
# a pattern for its high-water mark, then main. Also the semihosting
# call, the exit, the instructions retired (minstret, exact under
# -icount) and the calibration loop for Target_Host.

        .equ    STACK_PATTERN, 0x5AA5C33C

        .section .text.start, "ax"
        .global _start
_start:
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop
        la      sp, __stack_top

        # the FPU: mstatus.FS initial
        li      t0, 0x2000
        csrs    mstatus, t0
        csrwi   fcsr, 0

        la      t0, trap
        csrw    mtvec, t0

        # .data from its load address in the flash
        la      t0, __data_start
        la      t1, __data_end
        la      t2, __data_load
1:      bgeu    t0, t1, 2f
        lw      t3, 0(t2)
        sw      t3, 0(t0)
        addi    t0, t0, 4
        addi    t2, t2, 4
        j       1b
2:
        # .bss cleared
        la      t0, __bss_start
        la      t1, __bss_end
3:      bgeu    t0, t1, 4f
        sw      zero, 0(t0)
        addi    t0, t0, 4
        j       3b
4:
        # the main stack filled with the pattern, below the start's frame
        la      t0, __stack_bottom
        addi    t1, sp, -64
        li      t2, STACK_PATTERN
5:      bgeu    t0, t1, 6f
        sw      t2, 0(t0)
        addi    t0, t0, 4
        j       5b
6:
        call    main
        j       dmi_exit

        .text
        .balign 4
trap:
        csrr    a0, mcause
        addi    a0, a0, 10
        j       dmi_exit

# dmi_exit (status): SYS_EXIT_EXTENDED, the emulator's exit status
        .global dmi_exit
dmi_exit:
        la      a1, exit_block
        li      t0, 0x20026
        sw      t0, 0(a1)
        sw      a0, 4(a1)
        li      a0, 0x20
        call    dmi_semihost
7:      j       7b

# dmi_semihost (op, arg) return a0: one semihosting call, the three
# instructions uncompressed and in one page, as the convention asks
        .global dmi_semihost
        .balign 16
dmi_semihost:
        .option push
        .option norvc
        slli    zero, zero, 0x1f
        ebreak
        srai    zero, zero, 7
        .option pop
        ret

# dmi_counter_start: minstret counts from reset; nothing to start
        .global dmi_counter_start
dmi_counter_start:
        ret

# dmi_counter return the instructions retired (a0 low, a1 high)
        .global dmi_counter
dmi_counter:
8:      csrr    a1, minstreth
        csrr    a0, minstret
        csrr    t0, minstreth
        bne     a1, t0, 8b
        ret

# dmi_spin (count): 2 * count instructions
        .global dmi_spin
dmi_spin:
9:      addi    a0, a0, -1
        bnez    a0, 9b
        ret

# dmi_stack_used return the bytes of the main stack ever written: from
# its top down to the deepest word that no longer holds the pattern
        .global dmi_stack_used
dmi_stack_used:
        la      t0, __stack_bottom
        la      t1, __stack_top
        li      t2, STACK_PATTERN
10:     bgeu    t0, t1, 11f
        lw      t3, 0(t0)
        bne     t3, t2, 11f
        addi    t0, t0, 4
        j       10b
11:     sub     a0, t1, t0
        ret

        .bss
        .balign 4
exit_block:
        .space  8
