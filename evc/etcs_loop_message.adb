--  ETCS on-board (EVC)
--  The Euroloop message, implementation.

with Interfaces;     use Interfaces;
with ETCS_Catalogue; use ETCS_Catalogue;
with ETCS_Telegram;

package body ETCS_Loop_Message
  with SPARK_Mode => On
is

   --  The header of 8.4.3.1 into H; False when the bits end before it
   procedure Read_Header (R  : in out Reader;
                          H  : out Header_T;
                          OK : out Boolean)
     with Post => Limit (R) = Limit (R)'Old
                  and then (if OK then not Failed (R))
   is
      V : Unsigned_64;
   begin
      Read (R, 1, V);
      H.Q_UPDOWN := To_Q_UPDOWN (V);
      Read (R, 7, V);
      H.M_VERSION := To_M_VERSION (V);
      Read (R, 1, V);
      H.Q_MEDIA := To_Q_MEDIA (V);
      Read (R, 10, V);
      H.NID_C := To_NID_C (V);
      Read (R, 14, V);
      H.NID_LOOP := To_NID_LOOP (V);
      OK := not Failed (R);
   end Read_Header;

   procedure Parse (Data   : Byte_Array;
                    Bits   : Natural;
                    M      : out Message_T;
                    Status : out Status_T)
   is
      R      : Reader (Max_Bytes);
      E      : Entry_T;
      Result : Scan_Result_T;
      OK     : Boolean;
   begin
      M := (others => <>);
      if Bits > Max_Bits
        or else Data'Length > Max_Bytes
        or else not Holds (Data, Bits)
      then
         Status := Too_Long;
         return;
      end if;
      Load (R, Data, Bits);
      M.Data (1 .. Data'Length) := Data;
      M.Bits := Bits;
      Read_Header (R, M.Header, OK);
      if not OK then
         Status := Truncated;
         return;
      end if;
      --  3.17.3.6: X above the highest supported (c), else outside the
      --  envelope (a): Q_UPDOWN and Q_MEDIA are not judged (B6084)
      if ETCS_Telegram.Major (M.Header.M_VERSION) > 3 then
         Status := Higher_Version;
         return;
      elsif not ETCS_Telegram.Supported (M.Header.M_VERSION) then
         Status := Unsupported_Version;
         return;
      end if;

      --  the packets, to packet 255
      for Step in 1 .. Max_Packets + 1 loop
         pragma Loop_Invariant (M.Bits = Bits);
         pragma Loop_Invariant (Limit (R) = Bits);
         pragma Loop_Invariant (M.Unknown <= M.Count);
         pragma Loop_Invariant (M.Old_Layouts <= M.Count);
         pragma Loop_Invariant (M.Ignored <= M.Count);
         pragma Loop_Invariant
           (for all I in 1 .. M.Count =>
              M.Index (I).Length > 0
              and then M.Index (I).Offset + M.Index (I).Length
                       <= Position (R));
         Scan (Track_To_Train, Natural (M.Header.M_VERSION), R, E, Result,
               Sender => Euroloop);
         case Result is
            when End_Of_Data =>
               M.End_Bit := E.Offset;
               Status := Accepted;
               return;
            when Truncated =>
               --  nothing left for a NID_PACKET: packet 255 is missing
               Status := (if E.Offset + 8 > Bits then No_End else Truncated);
               return;
            when Bad_Length | Undecodable =>
               Status := Packet_Structure;
               return;
            when Invalid_Value =>
               Status := Invalid_Value;
               return;
            when Scanned =>
               --  7.4.2: a packet a loop may transmit ("Transmitted by";
               --  7.3.3.10)
               if E.Kind /= Unknown and then not Sent_By (E.Kind) (Euroloop)
               then
                  Status := Wrong_Sender;
                  return;
               end if;
               if M.Count = Max_Packets then
                  Status := Too_Many_Packets;
                  return;
               end if;
               M.Count := M.Count + 1;
               M.Index (M.Count) := E;
               case E.Layout is
                  when Current =>
                     null;
                  when Old_Layout_T =>
                     M.Old_Layouts := M.Old_Layouts + 1;
                  when Not_In_Version =>
                     if ETCS_Telegram.Major (M.Header.M_VERSION) = 1
                       and then E.NID = 76
                     then
                        --  6.6.3.1.1.1: no consistency error, ignored
                        M.Ignored := M.Ignored + 1;
                     else
                        M.Unknown := M.Unknown + 1;
                     end if;
               end case;
         end case;
      end loop;
      Status := Too_Many_Packets;
   end Parse;

   procedure Open_Packet (M : Message_T; I : Positive; R : in out Reader) is
      E : constant Entry_T := M.Index (I);
   begin
      Load (R, M.Data, M.Bits);
      Seek (R, E.Offset);
      Set_Limit (R, E.Offset + E.Length);
   end Open_Packet;

end ETCS_Loop_Message;
