/* The memory map of the first program on the ESP32-P4: everything in the
   64 KB of L2MEM at 0x4FFA_A000 (TRM Table 9.3-1), which the ROM loads
   from the image's segments (ports/esp32p4/tools/esp_image.py: one
   segment per loadable part of the ELF): below the ROM's own stack
   (0x4FFB_AFC0 .. 0x4FFB_CFC0) and data (from 0x4FFB_FBB0), where
   ESP-IDF's bootloader is loaded on the chip's revision 3, and above
   the L2 cache, which takes the low end of L2MEM, 128 to 512 KB (ESP-IDF's
   linker scripts, read as documentation: ports/esp32p4/dmi/memory.ld).
   The emulator loads and runs it at 0x4FF0_0000 as well: it models no
   cache in L2MEM. */

ENTRY(_start)

MEMORY
{
  L2MEM (rwx) : ORIGIN = 0x4FFAA000, LENGTH = 0x4FFBA000 - 0x4FFAA000
}

_MAIN_STACK_SIZE = 16 * 1024;

/* two loadable parts, code and variables, so that none is writable and
   executable at once */
PHDRS
{
  code PT_LOAD FLAGS (5);
  vars PT_LOAD FLAGS (6);
}

SECTIONS
{
  .text :
  {
    KEEP (*(.text.start))
    *(.text .text.*)
  } > L2MEM :code

  .rodata :
  {
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(16);
  } > L2MEM :code

  .data : ALIGN(16)
  {
    KEEP (*(SORT(.init_array.*))) KEEP (*(.init_array))
    KEEP (*(SORT(.fini_array.*))) KEEP (*(.fini_array))
    *(.data .data.*)
    . = ALIGN(8);
    __global_pointer$ = . + 0x800;
    *(.sdata .sdata.*)
    . = ALIGN(16);
  } > L2MEM :vars

  .bss (NOLOAD) :
  {
    . = ALIGN(8);
    __bss_start = .;
    *(.sbss .sbss.* .bss .bss.*)
    *(COMMON)
    . = ALIGN(8);
    __bss_end = .;
  } > L2MEM :vars

  .stack (NOLOAD) :
  {
    . = ALIGN(16);
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > L2MEM :vars

  _end = .;

  /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
