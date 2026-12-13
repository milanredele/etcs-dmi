# The start of the first program on the ESP32-P4's HP core 0, entered by
# the ROM at the image's entry address once it has loaded the segments
# into L2MEM (ports/esp32p4/first/memory.ld): the global pointer and the
# stack, the FPU on (mstatus.FS), a trap parks the core, .bss cleared
# (the ROM loads .data in place: nothing to copy), then main, which the
# binder generates (the elaboration, then First_Main). Assumed, the
# checklist of the first hour: the ROM jumps in machine mode with the
# interrupts off.

        .section .text.start, "ax"
        .global _start
_start:
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop
        la      sp, __stack_top

        li      t0, 0x2000
        csrs    mstatus, t0
        csrwi   fcsr, 0

        la      t0, trap
        csrw    mtvec, t0

        la      t0, __bss_start
        la      t1, __bss_end
1:      bgeu    t0, t1, 2f
        sw      zero, 0(t0)
        addi    t0, t0, 4
        j       1b
2:
        call    main
3:      wfi
        j       3b

        .text
        .balign 4
trap:
        wfi
        j       trap
