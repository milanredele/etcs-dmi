--  ETCS on-board on the bench
--  The tunnel's stream in numbered, checked pieces: implementation.

with EVC_Config;

package body Bench_Pieces is

   procedure Put (S     : in out Sender_T;
                  Data  : Byte_Array;
                  Taken : out Natural) is
      Room : constant Natural := Max_Data - S.Used;
   begin
      Taken := Natural'Min (Room, Data'Length);
      S.Data (S.Used + 1 .. S.Used + Taken) :=
        Data (Data'First .. Data'First + Taken - 1);
      S.Used := S.Used + Taken;
   end Put;

   procedure Put_U32 (Piece : in out Byte_Array; At_Index : Positive;
                      Value : Unsigned_32) is
   begin
      for I in 0 .. 3 loop
         Piece (At_Index + I) := Byte (Shift_Right (Value, 8 * I) and 16#FF#);
      end loop;
   end Put_U32;

   procedure Cut (S      : in out Sender_T;
                  Piece  : out Byte_Array;
                  Length : out Natural) is
   begin
      Piece := (others => 0);
      Length := 0;
      if S.Used = 0 then
         return;
      end if;
      Put_U32 (Piece, 1, S.Next);
      Piece (5) := Byte (S.Used mod 256);
      Piece (6) := Byte (S.Used / 256);
      Piece (Head_Length + 1 .. Head_Length + S.Used) := S.Data (1 .. S.Used);
      Length := Head_Length + S.Used + Check_Length;
      Put_U32 (Piece, Head_Length + S.Used + 1,
               EVC_Config.CRC_32 (Piece (1 .. Head_Length + S.Used)));
      S.Next := S.Next + 1;
      S.Used := 0;
      if S.Pieces < Natural'Last then
         S.Pieces := S.Pieces + 1;
      end if;
   end Cut;

   procedure Check (R     : in out Receiver_T;
                    Piece : Byte_Array;
                    Ok    : out Boolean) is
      Length : Natural;
      Seq    : Unsigned_32;
   begin
      Ok := False;
      if R.Broken then
         return;
      end if;
      if Piece'Length < Head_Length + Check_Length then
         R.Reason := Short;
      else
         Seq := Get_U32 (Piece, 1);
         Length := Natural (Piece (5)) + 256 * Natural (Piece (6));
         R.Got := Seq;
         if EVC_Config.CRC_32 (Piece (1 .. Piece'Last - Check_Length))
           /= Get_U32 (Piece, Piece'Last - Check_Length + 1)
         then
            R.Reason := Damaged;
         elsif Length /= Piece'Length - Head_Length - Check_Length then
            R.Reason := Bad_Length;
         elsif Seq - R.Expected >= 2**31 then
            R.Reason := Repeated;
         elsif Seq /= R.Expected then
            R.Reason := Missing;
         else
            R.Expected := R.Expected + 1;
            if R.Pieces < Natural'Last then
               R.Pieces := R.Pieces + 1;
            end if;
            Ok := True;
            return;
         end if;
      end if;
      R.Broken := True;
   end Check;

   function Image (R : Receiver_T) return String is
     (Reason_T'Image (R.Reason) & " at piece"
      & Unsigned_32'Image (R.Got) & ", expected"
      & Unsigned_32'Image (R.Expected) & ", taken"
      & Natural'Image (R.Pieces));

end Bench_Pieces;
