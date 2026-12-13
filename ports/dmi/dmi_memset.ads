--  The C library's memset for the DMI on a bare core, in place of the
--  light runtime's (System.Memory_Set, s-memset): that one writes words
--  only when the destination is aligned and every byte apart otherwise,
--  and a row of the screen filled by Display.Screen.Fill_Area mostly
--  starts at an odd column. This one writes the bytes up to the first
--  aligned address, then words, then the bytes left; the result is the
--  same. GCC calls memset for an aggregate (others => X) and for a loop
--  that stores one value: this unit is compiled with
--  -fno-tree-loop-distribute-patterns (ports/dmi/dmi_light.gpr) so that
--  its own loops do not become a call of itself, and -funroll-loops.

with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;

function DMI_Memset (Dest  : Address;
                     Value : Integer;
                     Count : Storage_Count) return Address
  with Export, Convention => C, External_Name => "memset";
