--  ETCS on-board on the bench, host test
--  The boxes' addresses and the harness's pipe: implementation.

with GNAT.OS_Lib;
with Interfaces; use Interfaces;
with Net_Wire;

package body Join_Net is

   use type EVC_Bytes.Byte_Array;

   function MAC (Last : Net_Wire.Octet) return Net_Wire.MAC_T is
     ((16#02#, 0, 0, 0, 0, Last));

   function IP (Last : Net_Wire.Octet) return Net_Wire.IPv4_T is
     (16#0A00_0000# + Net_Wire.IPv4_T (Last));

   function Station (Box : Box_T) return Net_Wire.Octet is
     (case Box is
         when Board => 1, when PC => 10, when DMI_A => 21, when DMI_B => 22);

   function Partner (Box : Box_T) return Net_Box.Partner_Config_T is
     ((IP     => IP (Station (Box)),
       Port   => 5_000 + Unsigned_16 (Station (Box)),
       Static => True,
       MAC    => MAC (Station (Box))));

   function Config (Box : Box_T) return Net_Box.Config_T is
      C : Net_Box.Config_T;
   begin
      C.MAC := MAC (Station (Box));
      C.IP := IP (Station (Box));
      C.Port := 5_000 + Unsigned_16 (Station (Box));
      if Box = Board then
         C.Partners (1) := Partner (PC);
         C.Partners (2) := Partner (DMI_A);
         C.Partners (3) := Partner (DMI_B);
         C.Count := 3;
      else
         C.Partners (1) := Partner (Board);
         C.Count := 1;
      end if;
      return C;
   end Config;

   procedure Read_All (Data : out EVC_Bytes.Byte_Array; Ok : out Boolean) is
      Pos : Natural := Data'First;
      Got : Integer;
   begin
      Ok := True;
      while Pos <= Data'Last loop
         Got := GNAT.OS_Lib.Read (GNAT.OS_Lib.Standin, Data (Pos)'Address,
                                  Data'Last - Pos + 1);
         if Got <= 0 then
            Ok := False;
            return;
         end if;
         Pos := Pos + Got;
      end loop;
   end Read_All;

   procedure Read (Kind : out EVC_Bytes.Byte;
                   Data : out EVC_Bytes.Byte_Array;
                   Last : out Natural;
                   Ok   : out Boolean) is
      Head   : EVC_Bytes.Byte_Array (1 .. 3);
      Length : Natural;
   begin
      Kind := 0;
      Last := Data'First - 1;
      Read_All (Head, Ok);
      if not Ok then
         return;
      end if;
      Kind := Head (1);
      Length := Natural (Head (2)) + 256 * Natural (Head (3));
      if Length > Data'Length then
         Ok := False;
         return;
      end if;
      Last := Data'First + Length - 1;
      if Length > 0 then
         Read_All (Data (Data'First .. Last), Ok);
      end if;
   end Read;

   procedure Write (Kind : EVC_Bytes.Byte; Data : EVC_Bytes.Byte_Array) is
      Length : constant Natural := Natural'Min (Data'Length, Max_Message);
      Message : constant EVC_Bytes.Byte_Array :=
        (Kind, EVC_Bytes.Byte (Length mod 256), EVC_Bytes.Byte (Length / 256))
        & Data (Data'First .. Data'First + Length - 1);
      Pos : Natural := Message'First;
      Written : Integer;
   begin
      while Pos <= Message'Last loop
         Written := GNAT.OS_Lib.Write
           (GNAT.OS_Lib.Standout, Message (Pos)'Address,
            Message'Last - Pos + 1);
         exit when Written <= 0;
         Pos := Pos + Written;
      end loop;
   end Write;

   function U32 (N : Natural) return EVC_Bytes.Byte_Array is
     ((EVC_Bytes.Byte (N mod 256), EVC_Bytes.Byte (N / 256 mod 256),
       EVC_Bytes.Byte (N / 65_536 mod 256),
       EVC_Bytes.Byte (N / 16_777_216 mod 256)));

end Join_Net;
