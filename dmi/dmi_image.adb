--  ETCS DMI
--  The decimal image of a number, implementation.

package body DMI_Image is

   function Image (N : Natural) return Wide_String is
      --  Natural'Last has ten digits
      Buffer : Wide_String (1 .. 11) := (others => ' ');
      First  : Positive := Buffer'Last;
      Rest   : Natural := N;
   begin
      loop
         Buffer (First) :=
           Wide_Character'Val (Wide_Character'Pos ('0') + Rest mod 10);
         Rest := Rest / 10;
         exit when Rest = 0;
         First := First - 1;
      end loop;
      --  the lower bound of a concatenation whose left operand is a
      --  character is the first of the index subtype: 1
      return ' ' & Buffer (First .. Buffer'Last);
   end Image;

end DMI_Image;
