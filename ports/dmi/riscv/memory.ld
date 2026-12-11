/* The memory map of the DMI's trial program on QEMU's 32-bit RISC-V
   machine virt (ports/dmi/run.sh): one RAM from 0x80000000 (-m), split
   in two: the code and the constants first, in the place of a flash of
   2 MB, then the variables, the frame and the stack in 1 MB, the
   Cortex-M7's lengths (ports/dmi/arm/memory.ld), so that both builds
   meet the same bounds. */

ENTRY(_start)

MEMORY
{
  FLASH (rx) : ORIGIN = 0x80000000, LENGTH = 2M
  RAM (rw)   : ORIGIN = 0x80200000, LENGTH = 1M
}

_MAIN_STACK_SIZE = 32 * 1024;

SECTIONS
{
  .text :
  {
    KEEP (*(.text.start))
    *(.text .text.*)
  } > FLASH

  .rodata :
  {
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(8);
  } > FLASH

  /* the C start files' constructor tables are writable: with the
     variables, which the start copies to the RAM (nothing runs them:
     the binder's elaboration does not need them) */
  .data : ALIGN(8)
  {
    __data_start = .;
    KEEP (*(SORT(.init_array.*))) KEEP (*(.init_array))
    KEEP (*(SORT(.fini_array.*))) KEEP (*(.fini_array))
    *(.data .data.*)
    . = ALIGN(8);
    __global_pointer$ = . + 0x800;
    *(.sdata .sdata.*)
    . = ALIGN(8);
    __data_end = .;
  } > RAM AT> FLASH
  __data_load = LOADADDR(.data);

  .bss (NOLOAD) :
  {
    . = ALIGN(8);
    __bss_start = .;
    *(.sbss .sbss.* .bss .bss.*)
    *(COMMON)
    . = ALIGN(8);
    __bss_end = .;
  } > RAM

  .stack (NOLOAD) :
  {
    . = ALIGN(16);
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > RAM

  _end = .;

  /DISCARD/ : { *(.comment) }
}
