--  ETCS DMI
--  Regression scenarios of the number images, implementation.

with DMI_Image;
with Test_Support; use Test_Support;

package body DMI_Test_Image is

   procedure Scenario_Image_Range is
      Wrong   : Natural := 0;
      First   : Integer := -1;
      Power   : Natural := 1;

      procedure Compare (N : Natural) is
      begin
         if DMI_Image.Image (N) /= Natural'Wide_Image (N) then
            Wrong := Wrong + 1;
            if First < 0 then
               First := N;
            end if;
         end if;
      end Compare;
   begin
      for N in 0 .. 100_000 loop
         Compare (N);
      end loop;
      Check (Wrong = 0,
             "image of 0 .. 100_000 as 'Wide_Image (first wrong:"
             & Integer'Image (First) & ")");

      Wrong := 0;
      First := -1;
      loop
         Compare (Power - 1);
         Compare (Power);
         if Power < Natural'Last then
            Compare (Power + 1);
         end if;
         exit when Power > Natural'Last / 10;
         Power := Power * 10;
      end loop;
      Compare (Natural'Last - 1);
      Compare (Natural'Last);
      Check (Wrong = 0,
             "image of the powers of ten and Natural'Last as 'Wide_Image"
             & " (first wrong:" & Integer'Image (First) & ")");
      Check (DMI_Image.Image (Natural'Last) = " 2147483647",
             "image of Natural'Last");
   end Scenario_Image_Range;

end DMI_Test_Image;
