/* The memory map of the first program on the ESP32-P4: everything in the
   low 128 KB of L2MEM (0x4FF0_0000, TRM Table 9.3-1), which the ROM
   loads from the image's segments (ports/esp32p4/tools/esp_image.py: one
   segment per loadable part of the ELF). Assumed, the checklist of the
   first hour: the ROM keeps its own data and stack above it, and none of
   the four L2 cache configurations (TRM 9.3.2) takes these addresses as
   cache while the ROM runs. */

ENTRY(_start)

MEMORY
{
  L2MEM (rwx) : ORIGIN = 0x4FF00000, LENGTH = 128K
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
