# The start of the first program on the ESP32-P4's HP core 0, entered by
# the ROM at the image's entry address once it has loaded the segments
# into L2MEM (ports/esp32p4/first/memory.ld): the interrupts off (the ROM
# jumps in machine mode with mstatus.MIE set, seen under the emulator:
# ports/esp32p4/README.md), the global pointer and the stack, the FPU on
# (mstatus.FS), a trap restarts the chip (a line first, ESP32P4_Board's
# esp32p4_trap), .bss cleared (the ROM loads .data
# in place: nothing to copy), then main, which the binder generates (the
# elaboration, then the program's main). The ROM's stack pointer is kept
# for the probe (esp32p4_rom_sp).

        .section .text.start, "ax"
        .global _start
_start:
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop
        csrci   mstatus, 8
        mv      s1, sp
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
        la      t0, esp32p4_rom_sp
        sw      s1, 0(t0)
        call    main
3:      wfi
        j       3b

        .text
        # mtvec's BASE is bits 31:6, its MODE hardwired to 3, CLIC
        # ([TRM] Register 2.9): the vector aligned to 64 bytes
        .balign 64
trap:
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop
        la      sp, __stack_top
        csrr    a0, mcause
        csrr    a1, mepc
        csrr    a2, mtval
        call    esp32p4_trap
4:      j       4b

# the stack pointer the ROM jumped to the entry with
        .section .bss.esp32p4_rom_sp, "aw", @nobits
        .balign 4
        .global esp32p4_rom_sp
esp32p4_rom_sp:
        .word   0
