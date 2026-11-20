--  ETCS on-board (EVC)
--  The index of the packets of a telegram or a radio message,
--  implementation.

with Interfaces; use Interfaces;

package body ETCS_Packet_Index
  with SPARK_Mode => On
is

   ----------
   -- Scan --
   ----------

   procedure Scan (Direction : Direction_T;
                   Version   : Natural;
                   R         : in out Reader;
                   E         : out Entry_T;
                   Result    : out Scan_Result_T;
                   Sender    : Sender_T := Balise)
   is
      Start  : constant Bit_Count := Position (R);
      V      : Unsigned_64;
      Length : Natural;
      OK     : Boolean;
      Valid  : Boolean;
   begin
      E := (Offset => Start, others => <>);
      if Failed (R) or else Remaining (R) < 8 then
         Result := Truncated;
         return;
      end if;
      Read (R, 8, V);
      E.NID := To_NID_PACKET (V);
      E.Kind := Kind (Direction, Natural (E.NID));

      --  7.4.2.39: the end of the information (6.5.1.5.1 for X = 1)
      if Direction = Track_To_Train and then E.NID = 255 then
         E.Length := 8;
         Result := End_Of_Data;
         return;
      end if;
      E.Layout := Layout (Direction, Natural (E.NID), Version);
      if E.Layout /= Current then
         E.Kind := Unknown;
      end if;

      --  7.3.3.5: a packet without L_PACKET is as long as it decodes
      if E.Kind /= Unknown and then not Has_Length (E.Kind) then
         declare
            Probe : Reader := R;
         begin
            Seek (Probe, Start);
            Check (E.Kind, Judged_Version (E.Kind, Version, Sender),
                   Probe, OK, Valid, Sender);
            if OK
              and then Position (Probe) > Start
              and then Position (Probe) <= Limit (R)
            then
               E.Length := Position (Probe) - Start;
            end if;
         end;
         if E.Length = 0 then
            Result := Truncated;
         elsif not Valid then
            Result := Invalid_Value;
         else
            Seek (R, Start + E.Length);
            Result := (if Failed (R) then Truncated else Scanned);
         end if;
         return;
      end if;

      --  7.3.3.2: NID_PACKET, Q_DIR (track to train), L_PACKET
      if Direction = Track_To_Train then
         Read (R, 2, V);
         E.Q_DIR := To_Q_DIR (V);
      end if;
      Read (R, 13, V);
      if Failed (R) then
         Result := Truncated;
         return;
      end if;
      Length := Natural (V);
      if Length < Header_Bits (Direction) then
         Result := Bad_Length;
         return;
      end if;
      if Length > Limit (R) - Start then
         Result := Truncated;
         return;
      end if;
      E.Length := Length;
      --  3.16.1.1.1: Q_DIR spare (7.5.1.103), for an unknown packet too
      if not Is_Valid (E.Q_DIR) then
         Result := Invalid_Value;
         return;
      end if;

      --  a known packet decodes in exactly its L_PACKET bits, and holds
      --  no spare value: checked on a copy of the reader limited to the
      --  packet
      if E.Kind /= Unknown then
         declare
            Probe : Reader := R;
         begin
            Seek (Probe, Start);
            Set_Limit (Probe, Start + Length);
            pragma Warnings (GNATprove, Off, "*set by ""Check"" but not used",
                             Reason => "only whether the packet decodes");
            Check (E.Kind, Judged_Version (E.Kind, Version, Sender),
                   Probe, OK, Valid, Sender);
            pragma Warnings (GNATprove, On, "*set by ""Check"" but not used");
         end;
         if not OK then
            Result := Undecodable;
            return;
         end if;
         if not Valid then
            Result := Invalid_Value;
            return;
         end if;
      elsif E.Layout in Old_Layout_T then
         --  by its layout and the tables of its version (3.16.1.1.1)
         declare
            Probe : Reader := R;
         begin
            Seek (Probe, Start);
            Set_Limit (Probe, Start + Length);
            pragma Warnings (GNATprove, Off, "*set by ""Check_Layout"" *",
                             Reason => "only whether the packet decodes");
            Check_Layout (E.Layout, Probe, OK, Valid);
            pragma Warnings (GNATprove, On, "*set by ""Check_Layout"" *");
         end;
         if not OK then
            Result := Undecodable;
            return;
         end if;
         --  what the on-board sends is read back only by the tests and
         --  the runner: the tables chapter 6 gives the older versions for
         --  it (M_LEVEL, NC_TRAIN, M_AXLELOAD ...: 6.5.1.5.27 and
         --  following) are not language data yet, so a train-to-track
         --  packet of an older layout is judged for its structure alone
         if not Valid and then Direction = Track_To_Train then
            Result := Invalid_Value;
            return;
         end if;
      end if;

      Seek (R, Start + Length);
      Result := (if Failed (R) then Truncated else Scanned);
      if E.Layout in Old_Layout_T then
         E.Kind := Translated_Kind (E.Layout);
      end if;
   end Scan;

end ETCS_Packet_Index;
