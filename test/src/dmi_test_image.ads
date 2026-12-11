--  ETCS DMI
--  Regression scenarios of the number images drawn on the screen
--  (DMI_Image, which replaced the attribute 'Wide_Image).

package DMI_Test_Image is

   --  DMI_Image.Image against Natural'Wide_Image over the whole range of
   --  every type it replaced (speeds 0 .. 400, distances 0 .. 99_990,
   --  the planning area's 0 .. 65_535: all of 0 .. 100_000) and, for
   --  Natural and Positive, every power of ten and its neighbours up to
   --  Natural'Last
   procedure Scenario_Image_Range;

end DMI_Test_Image;
