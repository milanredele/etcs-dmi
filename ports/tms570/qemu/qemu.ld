/* The memory map of the on-board's program under QEMU's machine "none"
   (ports/tms570/qemu.sh): one RAM from address 0 (-m), the image loaded
   where it is linked, so .data needs no copy. The main stack is twice
   the board's budget of 32 KiB, so that a deeper stack is measured
   (qemu_stack_used) rather than written over .bss. */

ENTRY(_start)

MEMORY
{
  RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 8M
}

_MAIN_STACK_SIZE = 64 * 1024;
_MODE_STACK_SIZE = 1024;

SECTIONS
{
  .vectors 0x0 : { KEEP (*(.vectors)) } > RAM

  .text : { *(.text .text.* .gnu.linkonce.t*) *(.glue_7 .glue_7t) } > RAM

  .ARM.extab : { *(.ARM.extab* .gnu.linkonce.armextab.*) } > RAM
  . = ALIGN(4);
  PROVIDE_HIDDEN (__exidx_start = .);
  .ARM.exidx : { *(.ARM.exidx* .gnu.linkonce.armexidx.*) } > RAM
  PROVIDE_HIDDEN (__exidx_end = .);

  .rodata : { *(.rodata .rodata.* .gnu.linkonce.r*) . = ALIGN(8); } > RAM

  .init_array : { KEEP (*(SORT(.init_array.*))) KEEP (*(.init_array)) } > RAM
  .fini_array : { KEEP (*(SORT(.fini_array.*))) KEEP (*(.fini_array)) } > RAM

  .data : { *(.data .data.* .gnu.linkonce.d*) . = ALIGN(8); } > RAM

  .bss (NOLOAD) :
  {
    . = ALIGN(8);
    __bss_start = .;
    *(.bss .bss.* .gnu.linkonce.b*)
    *(COMMON)
    . = ALIGN(8);
    __bss_end = .;
  } > RAM

  .stacks (NOLOAD) :
  {
    . = ALIGN(8);
    . += _MODE_STACK_SIZE;
    __undef_stack_top = .;
    . += _MODE_STACK_SIZE;
    __abort_stack_top = .;
    . += _MODE_STACK_SIZE;
    __irq_stack_top = .;
    . += _MODE_STACK_SIZE;
    __fiq_stack_top = .;
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > RAM

  _end = .;

  /DISCARD/ : { *(.comment) }
}
