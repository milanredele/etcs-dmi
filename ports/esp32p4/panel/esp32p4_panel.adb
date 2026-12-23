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

   --  By area. At 3:2 the 2 x 2 DMI pixels at an even column and an even
   --  line cover 3 x 3 panel pixels exactly, a block: no panel pixel
   --  covers DMI pixels of two blocks. The three values of a colour are
   --  summed at once in one word, blue in the bits 0 .. 9, green 10 .. 19,
   --  red 20 .. 29: a sum of four values and the rounding's 2 is at most
   --  4 * 255 + 2 = 1022, below 2 ** 10, so none reaches its neighbour.
   subtype Block_X is Natural range 0 .. DMI_Width / 2 - 1;
   subtype Block_Y is Natural range 0 .. DMI_Height / 2 - 1;
   subtype Half_T is Natural range 0 .. 1;
   subtype Third_T is Natural range 0 .. 2;

   --  The colour of a DMI pixel's index as such a word, black above the
   --  twelve
   function Packed (Pix : Unsigned_8) return Unsigned_32 is
      C : RGB;
   begin
      if Pix > Color'Pos (Color'Last) then
         return 0;
      end if;
      C := RGB_Colors (Color'Val (Pix));
      return Unsigned_32 (C.B) or Shift_Left (Unsigned_32 (C.G), 10)
        or Shift_Left (Unsigned_32 (C.R), 20);
   end Packed;

   --  The mean of the four values summed in each part of S, written as
   --  the panel pixel X of Line
   procedure Put_Mean (Line : in out Line_T; X : Panel_X; S : Unsigned_32) is
      M : constant Unsigned_32 := S + (2 + 2 * 2**10 + 2 * 2**20);
   begin
      Line (3 * X)     := Unsigned_8 (Shift_Right (M, 2) and 16#FF#);
      Line (3 * X + 1) := Unsigned_8 (Shift_Right (M, 12) and 16#FF#);
      Line (3 * X + 2) := Unsigned_8 (Shift_Right (M, 22) and 16#FF#);
   end Put_Mean;
   pragma Inline (Put_Mean);

   --  The three panel pixels from X on of a panel line across a block: A
   --  the sum of the two quarters down the line of the block's first DMI
   --  pixel across, B of its second
   procedure Put_Three (Line : in out Line_T; X : Panel_X; A, B : Unsigned_32)
   is
   begin
      Put_Mean (Line, X, 2 * A);
      Put_Mean (Line, X + 1, A + B);
      Put_Mean (Line, X + 2, 2 * B);
   end Put_Three;
   pragma Inline (Put_Three);

   --  The four colours of a block as the panel has them: across the
   --  panel first, then down it
   type Block_T is array (Half_T, Half_T) of Unsigned_32;

   procedure Load (Turn  : Turn_T;
                   Frame : Frame_T;
                   BX    : Block_X;
                   BY    : Block_Y;
                   Block : out Block_T) is
      I : constant Natural := 2 * BY * DMI_Width + 2 * BX;
   begin
      case Turn is
         when Clockwise =>
            Block := ((Packed (Frame (I + DMI_Width)),
                       Packed (Frame (I + DMI_Width + 1))),
                      (Packed (Frame (I)), Packed (Frame (I + 1))));
         when Counter_Clockwise =>
            Block := ((Packed (Frame (I + 1)), Packed (Frame (I))),
                      (Packed (Frame (I + DMI_Width + 1)),
                       Packed (Frame (I + DMI_Width))));
      end case;
   end Load;

   --  The DMI pixels down the panel a block's panel line R covers half
   --  each: one twice in the first and the third line
   function Upper (R : Third_T) return Half_T is (if R = 2 then 1 else 0);
   function Lower (R : Third_T) return Half_T is (if R = 0 then 0 else 1);

   procedure Put_Block_Line (Line  : in out Line_T;
                             X     : Panel_X;
                             Block : Block_T;
                             R     : Third_T) is
   begin
      Put_Three (Line, X,
                 Block (0, Upper (R)) + Block (0, Lower (R)),
                 Block (1, Upper (R)) + Block (1, Lower (R)));
   end Put_Block_Line;
   pragma Inline (Put_Block_Line);

   --  Panel_Line by area, of a line V of the enlarged picture
   procedure Area_Line (P     : Placement_T;
                        Frame : Frame_T;
                        V     : Natural;
                        Line  : in out Line_T) is
      BX    : constant Block_X :=
        (if P.Turn = Clockwise then V / 3 else Block_X'Last - V / 3);
      L     : constant Panel_X := Left (P);
      Block : Block_T;
   begin
      for K in Block_Y loop
         Load (P.Turn, Frame, BX,
               (if P.Turn = Clockwise then Block_Y'Last - K else K), Block);
         Put_Block_Line (Line, L + 3 * K, Block, V mod 3);
      end loop;
   end Area_Line;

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
      if P.Filter = By_Area and then P.Scale = Three_Halves then
         Area_Line (P, Frame, V, Line);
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

   type Words_T is array (0 .. Frame_T'Length / 4 - 1) of Unsigned_32;
   Words_A_Line : constant := DMI_Width / 4;

   --  Refresh by area: the frames compared a pair of DMI lines at a time,
   --  so that a block with a change is drawn once
   procedure Area_Refresh (P         : Placement_T;
                           Frame     : Frame_T;
                           Kept      : in out Frame_T;
                           Panel     : in out Panel_Frame_T;
                           Changed   : in out Natural;
                           First_Row : in out Natural;
                           Last_Row  : in out Integer) is
      L : constant Panel_X := Left (P);
      T : constant Panel_Y := Top (P);

      --  The DMI pixel I kept and counted when it changed
      procedure Keep (I : Natural) is
      begin
         if Frame (I) /= Kept (I) then
            Kept (I) := Frame (I);
            Changed := Changed + 1;
         end if;
      end Keep;

      --  The block's nine panel pixels written when one of its four DMI
      --  pixels changed
      procedure Put (BX : Block_X; BY : Block_Y) is
         I      : constant Natural := 2 * BY * DMI_Width + 2 * BX;
         Before : constant Natural := Changed;
         Block  : Block_T;
         X      : Panel_X;
         Y      : Panel_Y;
      begin
         Keep (I);
         Keep (I + 1);
         Keep (I + DMI_Width);
         Keep (I + DMI_Width + 1);
         if Changed = Before then
            return;
         end if;
         case P.Turn is
            when Clockwise =>
               X := L + 3 * (Block_Y'Last - BY);
               Y := T + 3 * BX;
            when Counter_Clockwise =>
               X := L + 3 * BY;
               Y := T + 3 * (Block_X'Last - BX);
         end case;
         Load (P.Turn, Frame, BX, BY, Block);
         for R in Third_T loop
            Put_Block_Line (Panel (Y + R), X, Block, R);
         end loop;
         First_Row := Natural'Min (First_Row, Y);
         Last_Row := Integer'Max (Last_Row, Y + 2);
      end Put;
   begin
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
            W : Natural;
         begin
            for BY in Block_Y loop
               for K in 0 .. Words_A_Line - 1 loop
                  W := 2 * BY * Words_A_Line + K;
                  if Frame_Words (W) /= Kept_Words (W)
                    or else Frame_Words (W + Words_A_Line)
                            /= Kept_Words (W + Words_A_Line)
                  then
                     Put (2 * K, BY);
                     Put (2 * K + 1, BY);
                  end if;
               end loop;
            end loop;
         end;
      else
         for BY in Block_Y loop
            for BX in Block_X loop
               Put (BX, BY);
            end loop;
         end loop;
      end if;
   end Area_Refresh;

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

   begin
      Changed := 0;
      First_Row := Panel_Y'Last + 1;
      Last_Row := -1;
      if P.Filter = By_Area and then P.Scale = Three_Halves then
         Area_Refresh (P, Frame, Kept, Panel, Changed, First_Row, Last_Row);
         return;
      end if;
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
