# The start of the DMI on the ESP32-P4's HP core 0, entered by the ROM at
# the image's entry address once it has loaded the image's segments into
# L2MEM (ports/esp32p4/dmi/memory.ld): the interrupts off (the ROM jumps
# with mstatus.MIE set, seen under the emulator), the flash's pages that
# hold the code and the constants mapped one to one at 0x4000_0000 + the
# flash offset (an entry of the flash MMU a 64 KB page), the global
# pointer and the stack, the FPU on, a trap restarts the chip (a line
# first, ESP32P4_Board's esp32p4_trap), .bss cleared,
# then main (the elaboration, then ESP32P4_DMI_Main), in flash.
#
# The MMU's registers are not in the chip's technical reference manual;
# they are ESP-IDF's (Apache-2.0), read as documentation:
#   SPI_MEM_C_MMU_ITEM_INDEX_REG   = DR_REG_FLASH_SPI0_BASE + 0x380
#   SPI_MEM_C_MMU_ITEM_CONTENT_REG = DR_REG_FLASH_SPI0_BASE + 0x37c
#     (components/soc/esp32p4/register/soc/spi_mem_c_reg.h)
#   DR_REG_FLASH_SPI0_BASE = DR_REG_HPPERIPH0_BASE + 0x8C000 = 0x5008C000
#     (components/soc/esp32p4/register/hw_ver3/soc/reg_base.h)
#   an entry: the flash page number (SOC_MMU_FLASH_VALID_VAL_MASK 0x7ff)
#     with SOC_MMU_FLASH_VALID, bit 12, and SOC_MMU_ACCESS_FLASH, 0
#     (components/soc/esp32p4/include/soc/ext_mem_defs.h), written as
#     mmu_ll_write_entry does: the index, then the content
#     (components/hal/esp32p4/include/hal/mmu_ll.h); the page 64 KB
#     (SOC_MMU_PAGE_SIZE 0x10000), entry n for 0x4000_0000 + n * 64 KB.
# The caches are left as the ROM leaves them (enabled: the ROM's boot
# runs through them, from memory; the emulator models no cache): nothing
# is cached at these addresses before the mapping, so none is
# invalidated. On the board: the first hour's checklist.

        .section .text.start, "ax"
        .global _start
_start:
        csrci   mstatus, 8
        .option push
        .option norelax
        la      gp, __global_pointer$
        .option pop

        li      t0, 0x5008C380
        li      t1, 0x5008C37C
        li      t4, 0x40000000
        la      t2, __xip_start
        sub     t2, t2, t4
        srli    t2, t2, 16
        la      t3, __xip_end
        sub     t3, t3, t4
        li      t5, 0xFFFF
        add     t3, t3, t5
        srli    t3, t3, 16
        li      t6, 0x1000
1:      bgeu    t2, t3, 2f
        sw      t2, 0(t0)
        or      t5, t2, t6
        sw      t5, 0(t1)
        addi    t2, t2, 1
        j       1b
2:      fence

        mv      s1, sp
        la      sp, __stack_top

        li      t0, 0x2000
        csrs    mstatus, t0
        csrwi   fcsr, 0

        la      t0, trap
        csrw    mtvec, t0

        la      t0, __bss_start
        la      t1, __bss_end
3:      bgeu    t0, t1, 4f
        sw      zero, 0(t0)
        addi    t0, t0, 4
        j       3b
4:
        la      t0, esp32p4_rom_sp
        sw      s1, 0(t0)
        call    main
5:      wfi
        j       5b

# a core exception: the global pointer and a fresh stack at the stack's
# top (what was there is not needed any more), mcause, mepc and mtval to
# esp32p4_trap (ESP32P4_Board: a line on UART0, then the chip's restart).
# Aligned to 64 bytes: the HP core has the CLIC mode only, mtvec.MODE
# hardwired to 3 and its BASE the bits 31:6 ([TRM] Register 2.9 mtvec,
# 2.9.2.2): at 4 bytes an exception jumped to the 64 bytes' boundary
# below the label (on the chip, 2026-12-18: no line, the program again)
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
6:      j       6b

# the stack pointer the ROM jumped to the entry with
        .section .bss.esp32p4_rom_sp, "aw", @nobits
        .balign 4
        .global esp32p4_rom_sp
esp32p4_rom_sp:
        .word   0
