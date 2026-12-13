package body First_Text is

   --  The digits of N, built at run time
   function Image (N : Natural) return String is
      Rest : constant Natural := N / 10;
      Last : constant Character := Character'Val (Character'Pos ('0') + N mod 10);
   begin
      if Rest = 0 then
         return (1 => Last);
      end if;
      return Image (Rest) & Last;
   end Image;

   Text : constant String :=
     "etcs-dmi esp32p4: elaboration ran, the frame is "
     & Image (640) & " x " & Image (480);

   function Greeting return String is (Text);

begin
   Elaborated := True;
end First_Text;
