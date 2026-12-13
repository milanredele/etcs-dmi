/* The memory map of the ESP32-P4's network programs (ports/esp32p4/eth):
   the code, the constants and the variables' initial values loaded by the
   ROM into L2MEM at 0x4FFA_A000 (as the first program's, below the ROM's
   stack), the variables (the EMAC's rings and buffers among them, about
   25 KB), and the stack in L2MEM from 0x4FF4_0000, above a 256 KB L2
   cache (the places and their reasons: ports/esp32p4/dmi/memory.ld). */

ENTRY(_start)

MEMORY
{
  LOADER (rwx) : ORIGIN = 0x4FFAA000, LENGTH = 0x4FFBA000 - 0x4FFAA000
  RAM    (rw)  : ORIGIN = 0x4FF40000, LENGTH = 0x4FFAA000 - 0x4FF40000
}

_MAIN_STACK_SIZE = 32 * 1024;

PHDRS
{
  code  PT_LOAD FLAGS (5);
  vars  PT_LOAD FLAGS (6);
  zeros PT_LOAD FLAGS (6);
}

SECTIONS
{
  .text :
  {
    KEEP (*(.text.start))
    *(.text .text.*)
  } > LOADER :code

  .rodata :
  {
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(16);
  } > LOADER :code

  .data : ALIGN(16)
  {
    KEEP (*(SORT(.init_array.*))) KEEP (*(.init_array))
    KEEP (*(SORT(.fini_array.*))) KEEP (*(.fini_array))
    *(.data .data.*)
    . = ALIGN(8);
    __global_pointer$ = . + 0x800;
    *(.sdata .sdata.*)
    . = ALIGN(16);
  } > LOADER :vars

  .bss (NOLOAD) :
  {
    . = ALIGN(8);
    __bss_start = .;
    *(.sbss .sbss.* .bss .bss.*)
    *(COMMON)
    . = ALIGN(8);
    __bss_end = .;
  } > RAM :zeros

  .stack (NOLOAD) :
  {
    . = ALIGN(16);
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > RAM :zeros

  _end = .;

  /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
