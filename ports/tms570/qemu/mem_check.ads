--  The target's memcpy, memmove and memset (ports/mem, Mem_C) checked on the
--  core that runs them, before the bench's scenario (qemu_bench.adb)

package Mem_Check is

   --  The number of wrong bytes and results; 0 when both are right
   function Errors return Natural;

end Mem_Check;
