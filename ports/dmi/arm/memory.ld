/* The memory map of the DMI's trial program on QEMU's machine
   mps2-an500 (Cortex-M7; ports/dmi/run.sh): the code and the constants
   in its first SSRAM at 0, in the place of the STM32H747's 2 MB of
   flash; the variables, the frame and the stack in the second at
   0x20000000, in the place of its 1 MB of RAM. The lengths are the
   board's, so that a program too large for it does not link. */

ENTRY(reset)

MEMORY
{
  FLASH (rx) : ORIGIN = 0x00000000, LENGTH = 2M
  RAM (rwx)  : ORIGIN = 0x20000000, LENGTH = 1M
}

_MAIN_STACK_SIZE = 32 * 1024;

SECTIONS
{
  .vectors : { KEEP (*(.vectors)) } > FLASH

  .text : { *(.text .text.* .gnu.linkonce.t*) } > FLASH

  .ARM.extab : { *(.ARM.extab* .gnu.linkonce.armextab.*) } > FLASH
  . = ALIGN(4);
  PROVIDE_HIDDEN (__exidx_start = .);
  .ARM.exidx : { *(.ARM.exidx* .gnu.linkonce.armexidx.*) } > FLASH
  PROVIDE_HIDDEN (__exidx_end = .);

  .rodata : { *(.rodata .rodata.* .gnu.linkonce.r*) . = ALIGN(8); } > FLASH

  /* the C start files' constructor tables are writable: with the
     variables, which the start copies to the RAM (nothing runs them:
     the binder's elaboration does not need them) */
  .data : ALIGN(8)
  {
    __data_start = .;
    KEEP (*(SORT(.init_array.*))) KEEP (*(.init_array))
    KEEP (*(SORT(.fini_array.*))) KEEP (*(.fini_array))
    *(.data .data.* .gnu.linkonce.d*)
    . = ALIGN(8);
    __data_end = .;
  } > RAM AT> FLASH
  __data_load = LOADADDR(.data);

  .bss (NOLOAD) :
  {
    . = ALIGN(8);
    __bss_start = .;
    *(.bss .bss.* .gnu.linkonce.b*)
    *(COMMON)
    . = ALIGN(8);
    __bss_end = .;
  } > RAM

  .stack (NOLOAD) :
  {
    . = ALIGN(8);
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > RAM

  _end = .;

  /DISCARD/ : { *(.comment) }
}
