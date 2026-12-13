--  ETCS DMI
--  Bitmap font access. Total: no index ever leaves the bitmap.

pragma Ada_2012;

package body Font is

   function Row_Byte (The_Glyph  : Glyph;
                      The_Bitmap : Bitmap_T;
                      K, Y       : Natural) return Byte_T
   is
      Pitch : constant Natural := (The_Glyph.Width + 7) / 8;
      Index : Integer;
   begin
      if K >= Pitch or else Y >= The_Glyph.Height then
         return 0;
      end if;
      Index := The_Glyph.Bitmap_Pos + Y * Pitch + K;
      if Index not in The_Bitmap'Range then
         return 0;
      end if;
      return The_Bitmap (Index);
   end Row_Byte;

   function Cell (The_Glyph  : Glyph;
                  The_Bitmap : Bitmap_T;
                  X, Y       : Natural) return Boolean is
     (X < The_Glyph.Width and then Y < The_Glyph.Height
      and then (Row_Byte (The_Glyph, The_Bitmap, X / 8, Y)
                  and Bits (X mod 8)) /= 0);

end Font;
