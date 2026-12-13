--  The aligned memset of the DMI on a bare core (dmi_memset.ads)

with Interfaces; use Interfaces;

function DMI_Memset (Dest  : Address;
                     Value : Integer;
                     Count : Storage_Count) return Address
is
   Byte  : constant Storage_Element := Storage_Element (Value mod 256);
   Word  : constant Unsigned_32 := Unsigned_32 (Byte) * 16#0101_0101#;
   --  the bytes before the first address that is a multiple of 4
   Head  : constant Storage_Count :=
     Storage_Count'Min (Count, (4 - Dest mod 4) mod 4);
   Words : constant Storage_Count := (Count - Head) / 4;
   Tail  : constant Storage_Count := Count - Head - 4 * Words;
begin
   declare
      Bytes : Storage_Array (1 .. Head)
        with Import, Address => Dest;
   begin
      for I in Bytes'Range loop
         Bytes (I) := Byte;
      end loop;
   end;
   --  with a word to write, Dest + Head is aligned (the check of the
   --  address clause holds)
   if Words > 0 then
      declare
         Aligned : array (1 .. Words) of Unsigned_32
           with Import, Address => Dest + Head;
      begin
         for I in Aligned'Range loop
            Aligned (I) := Word;
         end loop;
      end;
   end if;
   declare
      Bytes : Storage_Array (1 .. Tail)
        with Import, Address => Dest + Head + 4 * Words;
   begin
      for I in Bytes'Range loop
         Bytes (I) := Byte;
      end loop;
   end;
   return Dest;
end DMI_Memset;
