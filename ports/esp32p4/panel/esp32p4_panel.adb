with General_Parameters;      use General_Parameters;
with System.Storage_Elements; use System.Storage_Elements;

package body ESP32P4_Panel is

   use Interfaces;

   --  The turned picture before the enlarging: 480 columns, 640 lines
   Turned_Width  : constant := DMI_Height;
   Turned_Height : constant := DMI_Width;

   function Width (P : Placement_T) return Positive is
     (if P.Scale = One_To_One then Turned_Width else Turned_Width * 3 / 2);

   function Height (P : Placement_T) return Positive is
     (if P.Scale = One_To_One then Turned_Height
      else Turned_Height * 3 / 2);

   function Left (P : Placement_T) return Panel_X is
     ((Panel_Width - Width (P)) / 2);

   function Top (P : Placement_T) return Panel_Y is
     ((Panel_Height - Height (P)) / 2);

   --  A panel offset U inside the picture to the turned picture's pixel
   --  under its centre: floor ((U + 0.5) * 2 / 3) when enlarged
   function Shrink (P : Placement_T; U : Natural) return Natural is
     (if P.Scale = One_To_One then U else (2 * U + 1) / 3);

   --  A turned picture's pixel to the panel pixel under its centre:
   --  floor ((U + 0.5) * 3 / 2) when enlarged
   function Grow (P : Placement_T; U : Natural) return Natural is
     (if P.Scale = One_To_One then U else (6 * U + 3) / 4);

   function Source (P : Placement_T; X, Y : Integer) return Point_T is
      U, V : Integer;
      TU   : Natural range 0 .. Turned_Width - 1;
      TV   : Natural range 0 .. Turned_Height - 1;
   begin
      if X < 0 or else X >= Panel_Width
        or else Y < 0 or else Y >= Panel_Height
      then
         return (Inside => False, X => 0, Y => 0);
      end if;
      U := X - Left (P);
      V := Y - Top (P);
      if U < 0 or else U >= Width (P) or else V < 0 or else V >= Height (P)
      then
         return (Inside => False, X => 0, Y => 0);
      end if;
      TU := Shrink (P, U);
      TV := Shrink (P, V);
      case P.Turn is
         when Clockwise =>
            return (Inside => True, X => TV, Y => DMI_Height - 1 - TU);
         when Counter_Clockwise =>
            return (Inside => True, X => DMI_Width - 1 - TV, Y => TU);
      end case;
   end Source;

   function To_Panel (P : Placement_T; X : DMI_X; Y : DMI_Y)
                      return Panel_Point_T is
      TU, TV : Natural;
   begin
      case P.Turn is
         when Clockwise =>
            TU := DMI_Height - 1 - Y;
            TV := X;
         when Counter_Clockwise =>
            TU := Y;
            TV := DMI_Width - 1 - X;
      end case;
      return (X => Left (P) + Grow (P, TU), Y => Top (P) + Grow (P, TV));
   end To_Panel;

   procedure Panel_Line (P     : Placement_T;
                         Frame : Frame_T;
                         Y     : Panel_Y;
                         Line  : out Line_T) is
      --  Source's mapping taken apart: the panel line is one line of the
      --  turned picture (TV, a DMI column clockwise), so only the offset
      --  across (TU) changes along it
      L   : constant Panel_X := Left (P);
      V   : constant Integer := Y - Top (P);
      TV  : Natural range 0 .. Turned_Height - 1;
      TU  : Natural range 0 .. Turned_Width - 1;
      Pix : Unsigned_8;
      C   : RGB;
   begin
      Line := (others => 0);
      if V < 0 or else V >= Height (P) then
         return;
      end if;
      TV := Shrink (P, V);
      for U in 0 .. Width (P) - 1 loop
         TU := Shrink (P, U);
         case P.Turn is
            when Clockwise =>
               Pix := Frame ((DMI_Height - 1 - TU) * DMI_Width + TV);
            when Counter_Clockwise =>
               Pix := Frame (TU * DMI_Width + DMI_Width - 1 - TV);
         end case;
         if Pix <= Color'Pos (Color'Last) then
            C := RGB_Colors (Color'Val (Pix));
            Line (3 * (L + U))     := Unsigned_8 (C.B);
            Line (3 * (L + U) + 1) := Unsigned_8 (C.G);
            Line (3 * (L + U) + 2) := Unsigned_8 (C.R);
         end if;
      end loop;
   end Panel_Line;

   --  The first panel offset whose centre falls on the turned picture's
   --  pixel T or after it: Shrink (P, U) >= T exactly from here on
   --  ((2U + 1) / 3 >= T when 2U >= 3T - 1, so from the half of 3T)
   function First_Of (P : Placement_T; T : Natural) return Natural is
     (if P.Scale = One_To_One then T else 3 * T / 2);

   procedure Refresh (P       : Placement_T;
                      Frame   : Frame_T;
                      Kept    : in out Frame_T;
                      Panel   : in out Panel_Frame_T;
                      Changed : out Natural) is
      First_Row : Natural;
      Last_Row  : Integer;
   begin
      Refresh (P, Frame, Kept, Panel, Changed, First_Row, Last_Row);
   end Refresh;

   procedure Refresh (P         : Placement_T;
                      Frame     : Frame_T;
                      Kept      : in out Frame_T;
                      Panel     : in out Panel_Frame_T;
                      Changed   : out Natural;
                      First_Row : out Natural;
                      Last_Row  : out Integer) is
      L : constant Panel_X := Left (P);
      T : constant Panel_Y := Top (P);

      --  The DMI pixel I written to its panel pixels and kept
      procedure Put (I : Natural) is
         X   : constant DMI_X := I mod DMI_Width;
         Y   : constant DMI_Y := I / DMI_Width;
         Pix : constant Unsigned_8 := Frame (I);
         B, G, R : Unsigned_8 := 0;
         C   : RGB;
         TU, TV : Natural;
      begin
         if Pix <= Color'Pos (Color'Last) then
            C := RGB_Colors (Color'Val (Pix));
            B := Unsigned_8 (C.B);
            G := Unsigned_8 (C.G);
            R := Unsigned_8 (C.R);
         end if;
         case P.Turn is
            when Clockwise =>
               TU := DMI_Height - 1 - Y;
               TV := X;
            when Counter_Clockwise =>
               TU := Y;
               TV := DMI_Width - 1 - X;
         end case;
         First_Row := Natural'Min (First_Row, T + First_Of (P, TV));
         Last_Row := Integer'Max (Last_Row, T + First_Of (P, TV + 1) - 1);
         for V in First_Of (P, TV) .. First_Of (P, TV + 1) - 1 loop
            for U in First_Of (P, TU) .. First_Of (P, TU + 1) - 1 loop
               Panel (T + V) (3 * (L + U))     := B;
               Panel (T + V) (3 * (L + U) + 1) := G;
               Panel (T + V) (3 * (L + U) + 2) := R;
            end loop;
         end loop;
         Kept (I) := Pix;
         Changed := Changed + 1;
      end Put;

      type Words_T is array (0 .. Frame_T'Length / 4 - 1) of Unsigned_32;
   begin
      Changed := 0;
      First_Row := Panel_Y'Last + 1;
      Last_Row := -1;
      if To_Integer (Frame'Address) mod 4 = 0
        and then To_Integer (Kept'Address) mod 4 = 0
      then
         declare
            --  the warning that the addresses may not be a multiple of 4
            --  is wrong here: the condition above has just checked it
            pragma Warnings (Off);
            Frame_Words : Words_T with Import, Address => Frame'Address;
            Kept_Words  : Words_T with Import, Address => Kept'Address;
            pragma Warnings (On);
         begin
            for W in Words_T'Range loop
               if Frame_Words (W) /= Kept_Words (W) then
                  for I in 4 * W .. 4 * W + 3 loop
                     if Frame (I) /= Kept (I) then
                        Put (I);
                     end if;
                  end loop;
               end if;
            end loop;
         end;
      else
         for I in Frame'Range loop
            if Frame (I) /= Kept (I) then
               Put (I);
            end if;
         end loop;
      end if;
   end Refresh;

end ESP32P4_Panel;
