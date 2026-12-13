--  Every offset of the destination and of the source in a word (0 .. 3
--  each) and every length up to 80 bytes, for memcpy and memset: the
--  bytes written are the expected ones, computed (not copied, so that
--  the check does not use the routine it checks), the bytes around
--  them untouched, the result the destination.

with Interfaces; use Interfaces;
with Mem_C;
pragma Unreferenced (Mem_C);  --  linked in place of the runtime's
with System;     use System;

package body Mem_Check is

   --  size_t and int of the target's C: 32 bits
   function Memcpy (Dst, Src : Address; N : Unsigned_32)
     return Address
     with Import, Convention => C, External_Name => "memcpy";

   function Memset (Dst : Address; C : Integer;
                    N : Unsigned_32) return Address
     with Import, Convention => C, External_Name => "memset";

   type Buffer is array (0 .. 95) of Unsigned_8
     with Alignment => 4, Volatile_Components;

   Max_Length : constant := 80;
   Outside    : constant Unsigned_8 := 16#A5#;
   Filler     : constant Unsigned_8 := 16#3C#;

   function Pattern (I : Natural) return Unsigned_8 is
     (Unsigned_8 ((I * 7 + 3) mod 256));

   function Errors return Natural is
      Src, Dst : Buffer;
      Bad      : Natural := 0;
      R        : Address;
   begin
      for I in Src'Range loop
         Src (I) := Pattern (I);
      end loop;
      for D_Off in 0 .. 3 loop
         for N in 0 .. Max_Length loop
            for S_Off in 0 .. 3 loop
               for I in Dst'Range loop
                  Dst (I) := Outside;
               end loop;
               R := Memcpy (Dst (D_Off)'Address, Src (S_Off)'Address,
                            Unsigned_32 (N));
               if R /= Dst (D_Off)'Address then
                  Bad := Bad + 1;
               end if;
               for I in Dst'Range loop
                  if Dst (I) /= (if I in D_Off .. D_Off + N - 1
                                 then Pattern (S_Off + I - D_Off)
                                 else Outside)
                  then
                     Bad := Bad + 1;
                  end if;
               end loop;
            end loop;
            for I in Dst'Range loop
               Dst (I) := Outside;
            end loop;
            R := Memset (Dst (D_Off)'Address, 16#13C#,
                         Unsigned_32 (N));
            if R /= Dst (D_Off)'Address then
               Bad := Bad + 1;
            end if;
            for I in Dst'Range loop
               if Dst (I) /= (if I in D_Off .. D_Off + N - 1 then Filler
                              else Outside)
               then
                  Bad := Bad + 1;
               end if;
            end loop;
         end loop;
      end loop;
      return Bad;
   end Errors;

end Mem_Check;
