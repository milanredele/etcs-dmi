--  ETCS on-board on the bench
--  The records of the tunnel: implementation.

package body Bench_Tunnel is

   function Inc (N : Natural) return Natural is
     (if N < Natural'Last then N + 1 else N);

   function Encode (S : Status_Record_T) return Status_Bytes_T is
      Data : Status_Bytes_T := (others => 0);
   begin
      Data (1) := Boolean'Pos (S.Failed);
      Data (2) := S.Config_Status;
      Data (3) := Boolean'Pos (S.Loaded);
      Data (4) := S.Executive;
      Data (5) := Byte (S.Rejections and 16#FF#);
      Data (6) := Byte (Shift_Right (S.Rejections, 8));
      Data (7) := Byte (S.Dropped and 16#FF#);
      Data (8) := Byte (Shift_Right (S.Dropped, 8));
      for N in 0 .. 7 loop
         Data (9 + N) := Byte_Of (S.Time_Ms, N);
      end loop;
      for N in 0 .. 3 loop
         Data (17 + N) := Byte_Of (Unsigned_64 (S.Image_Check), N);
         Data (21 + N) := Byte_Of (Unsigned_64 (S.Outputs_Check), N);
      end loop;
      Data (25) := S.Cab;
      Data (26) := S.Kept_Used;
      Data (27) := S.Level_Status;
      Data (28) := S.Level;
      Data (29) := Byte (S.DMI_Handed and 16#FF#);
      Data (30) := Byte (Shift_Right (S.DMI_Handed, 8));
      Data (31) := Byte (S.DMI_Dropped and 16#FF#);
      Data (32) := Byte (Shift_Right (S.DMI_Dropped, 8));
      Data (33) := S.Mode;
      return Data;
   end Encode;

   function Decode (Data : Status_Bytes_T) return Status_Record_T is
      Time : Unsigned_64 := 0;
   begin
      for N in reverse 0 .. 7 loop
         Time := Shift_Left (Time, 8) or Unsigned_64 (Data (9 + N));
      end loop;
      return (Failed        => Data (1) /= 0,
              Config_Status => Data (2),
              Loaded        => Data (3) /= 0,
              Executive     => Data (4),
              Rejections    => Get_U16 (Data, 5),
              Dropped       => Get_U16 (Data, 7),
              Time_Ms       => Time,
              Image_Check   => Get_U32 (Data, 17),
              Outputs_Check => Get_U32 (Data, 21),
              Cab           => Data (25),
              Kept_Used     => Data (26),
              Level_Status  => Data (27),
              Level         => Data (28),
              DMI_Handed    => Get_U16 (Data, 29),
              DMI_Dropped   => Get_U16 (Data, 31),
              Mode          => Data (33));
   end Decode;

   function Header (Kind : Kind_T; Length : Natural) return Header_T is
     ((Kind, Byte (Length mod 256), Byte (Length / 256)));

   function Valid (From : Direction_T; Kind : Kind_T; Length : Natural)
                   return Boolean is
   begin
      if Length > Max_Payload then
         return False;
      elsif Kind <= Last_Port then
         return True;
      end if;
      case From is
         when From_PC =>
            case Kind is
               when Enter_Failure | Sync =>
                  return Length = 0;
               when Initialise =>
                  return Length <= 1;
               when Set_UTC | Tick =>
                  return Length = 4;
               when Configure =>
                  return Length >= 1;
               when Kept_Copy =>
                  return Length >= 2;
               when others =>
                  return False;
            end case;
         when From_Board =>
            return (Kind = Status and then Length = Status_Length)
              or else (Kind = Kept and then Length >= 2)
              or else (Kind = Epoch and then Length = 4);
      end case;
   end Valid;

   procedure Push (P        : in out Parser_T;
                   From     : Direction_T;
                   B        : Byte;
                   Complete : out Boolean)
   is
      Ended : Boolean := False;
   begin
      Complete := False;
      if P.Got < Header_Length then
         P.Got := P.Got + 1;
         P.Head (P.Got) := B;
         if P.Got = Header_Length then
            P.Kind := P.Head (1);
            P.Length := Natural (P.Head (2)) + 256 * Natural (P.Head (3));
            P.Filled := 0;
            Ended := P.Length = 0;
         end if;
      else
         --  the payload; beyond Max_Payload it is passed over
         if P.Filled < Max_Payload then
            P.Data (P.Filled + 1) := B;
         end if;
         P.Filled := P.Filled + 1;
         Ended := P.Filled >= P.Length;
      end if;
      if Ended then
         P.Got := 0;
         if Valid (From, P.Kind, P.Length) then
            P.Records := Inc (P.Records);
            Complete := True;
         else
            P.Dropped := Inc (P.Dropped);
         end if;
      end if;
   end Push;

end Bench_Tunnel;
