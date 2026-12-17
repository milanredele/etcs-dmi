/* The memory map of the DMI on the ESP32-P4 (ports/esp32p4/dmi): the
   code and the constants executed in place from flash through the cache
   and the MMU at 0x4001_0000 (flash offset 0x10000, mapped one to one by
   esp32p4_dmi_start.S before anything there runs;
   ports/esp32p4/tools/esp_image.py writes them apart from the image,
   --xip), the start, the variables'
   initial values and nothing else loaded by the ROM into L2MEM at
   0x4FFA_A000, the variables, the frame and the stack in L2MEM from
   0x4FF4_0000.

   Why these places (ESP-IDF's linker scripts for the chip's revision 3,
   Apache-2.0, read as documentation: components/esp_system/ld/esp32p4/
   memory.ld.in, SRAM_START = 0x4FF00000 + CONFIG_CACHE_L2_CACHE_SIZE and
   SRAM_END = 0x4FFADFC0; components/bootloader/subproject/main/ld/
   esp32p4/bootloader.memory.ld.in, the ROM's stack from 0x4FFBCFC0 down
   to its sentry 0x4FFBAFC0, the ROM's data above 0x4FFBFBB0, the
   download mode's buffers from 0x4FFA96B8): the L2 cache takes the low
   end of L2MEM, 128, 256 or 512 KB by its configuration, which the ROM
   sets and the manual leaves unsaid; above 256 KB nothing of ours lies
   in it, and the ROM loads us below its own stack, where ESP-IDF's
   bootloader is loaded too. */

ENTRY(_start)

MEMORY
{
  XIP    (rx)  : ORIGIN = 0x40010000, LENGTH = 4M - 64K
  LOADER (rwx) : ORIGIN = 0x4FFAA000, LENGTH = 0x4FFBA000 - 0x4FFAA000
  RAM    (rw)  : ORIGIN = 0x4FF40000, LENGTH = 0x4FFAA000 - 0x4FF40000
}

_MAIN_STACK_SIZE = 32 * 1024;

PHDRS
{
  loader PT_LOAD FLAGS (5);
  vars   PT_LOAD FLAGS (6);
  xip    PT_LOAD FLAGS (5);
  zeros  PT_LOAD FLAGS (6);
}

SECTIONS
{
  .loader :
  {
    KEEP (*(.text.start))
  } > LOADER :loader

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

  .text :
  {
    __xip_start = .;
    *(.text .text.*)
  } > XIP :xip

  .rodata :
  {
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(16);
    __xip_end = .;
  } > XIP :xip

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
    __stack_guard = .;
    . += 64;
    __stack_bottom = .;
    . += _MAIN_STACK_SIZE;
    __stack_top = .;
  } > RAM :zeros

  _end = .;

  /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
