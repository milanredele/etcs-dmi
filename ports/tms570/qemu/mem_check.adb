--  Every offset of the destination and of the source in a word (0 .. 3
--  each) and every length up to 80 bytes, for memcpy and memset: the
--  bytes written are the expected ones, computed (not copied, so that
--  the check does not use the routine it checks), the bytes around
--  them untouched, the result the destination; memmove in one buffer
--  over every offset of the source in a word, every distance of the
--  destination from -40 to 40 bytes and every length up to 80, against
--  the bytes the buffer held before.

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

   function Memmove (Dst, Src : Address; N : Unsigned_32) return Address
     with Import, Convention => C, External_Name => "memmove";

   --  memmove's buffer: the source at Move_Base + 0 .. 3, the
   --  destination 40 bytes below to 40 above
   type Move_Buffer is array (0 .. 191) of Unsigned_8
     with Alignment => 4, Volatile_Components;
   Move_Base : constant := 48;

   function Errors return Natural is
      Mov      : Move_Buffer;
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
      for S_Off in 0 .. 3 loop
         for Dist in -40 .. 40 loop
            for N in 0 .. Max_Length loop
               declare
                  S : constant Natural := Move_Base + S_Off;
                  D : constant Natural := S + Dist;
               begin
                  for I in Mov'Range loop
                     Mov (I) := Pattern (I);
                  end loop;
                  R := Memmove (Mov (D)'Address, Mov (S)'Address,
                                Unsigned_32 (N));
                  if R /= Mov (D)'Address then
                     Bad := Bad + 1;
                  end if;
                  for I in Mov'Range loop
                     if Mov (I) /= (if I - D in 0 .. N - 1
                                    then Pattern (I - D + S)
                                    else Pattern (I))
                     then
                        Bad := Bad + 1;
                     end if;
                  end loop;
               end;
            end loop;
         end loop;
      end loop;
      return Bad;
   end Errors;

end Mem_Check;
