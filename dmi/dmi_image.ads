--  ETCS DMI
--  The decimal image of a number for the texts drawn on the screen, in
--  place of the attribute 'Wide_Image, which a light runtime does not
--  give (it needs the wide character conversions of the full runtime).

package DMI_Image is

   --  The decimal digits of N after one space, as Natural'Wide_Image (N)
   function Image (N : Natural) return Wide_String
     with Post => Image'Result'First = 1
                    and then Image'Result'Length >= 2
                    and then Image'Result (1) = ' ';

end DMI_Image;
