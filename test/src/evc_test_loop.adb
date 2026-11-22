--  ETCS on-board (EVC)
--  The Euroloop message on its port, implementation.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Loop_Message;
with ETCS_Track_Packets.P70_V2_0;
with ETCS_Variables;
with EVC_Bytes;
with EVC_Core;
with EVC_JRU_Messages;
with EVC_Loop;
with EVC_Modes;           use EVC_Modes;
with EVC_Ports;           use EVC_Ports;
with EVC_Received;
with EVC_Test_EOLM;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;

package body EVC_Test_Loop is

   package LM renames ETCS_Loop_Message;
   package V70 renames ETCS_Track_Packets.P70_V2_0;

   use type LM.Status_T;
   use type LM.Header_T;
   use type EVC_Bytes.Byte_Array;
   use type ETCS_Variables.Q_MEDIA_T;
   use type ETCS_Variables.Q_UPDOWN_T;
   use type ETCS_Variables.M_VERSION_T;
   use type ETCS_Variables.NID_PACKET_T;
   use type ETCS_Catalogue.Layout_T;
   use type ETCS_Catalogue.Packet_Kind_T;

   NID_LOOP_Of_Test : constant := 1234;
   NID_C_Of_Test    : constant := 64;

   --  The header of 8.4.3.1
   procedure Write_Header (W         : in out Writer_T;
                           Version   : Natural;
                           Q_UPDOWN  : Natural := 1;
                           Q_MEDIA   : Natural := 1) is
   begin
      ETCS_Bits.Write (W, 1, Unsigned_64 (Q_UPDOWN));
      ETCS_Bits.Write (W, 7, Unsigned_64 (Version));
      ETCS_Bits.Write (W, 1, Unsigned_64 (Q_MEDIA));
      ETCS_Bits.Write (W, 10, NID_C_Of_Test);
      ETCS_Bits.Write (W, 14, NID_LOOP_Of_Test);
   end Write_Header;

   --  A packet of NID that no version this on-board knows lists, of 31
   --  bits (its header of 7.3.3.2 and 8 bits)
   procedure Write_Unknown (W : in out Writer_T; NID : Natural) is
   begin
      ETCS_Bits.Write (W, 8, Unsigned_64 (NID));
      ETCS_Bits.Write (W, 2, 1);
      ETCS_Bits.Write (W, 13, 31);
      ETCS_Bits.Write (W, 8, 16#A5#);
   end Write_Unknown;

   --  The MA of a loop (packet 12, sent by a loop: 7.4.2.12)
   procedure Write_MA (W : in out Writer_T) is
      OK : Boolean;
   begin
      T12.Encode (MA_Of ((1 => 500), V_Main_Kmh => 40), W, OK);
      Check (OK, "loop: the packet 12 encodes");
   end Write_MA;

   --  The LTM input of the bits of W, Extra bytes more than its count
   --  says
   function LTM_Of (W : Writer_T; Extra : Natural := 0) return Byte_Array is
      Bits : constant Natural := Natural (ETCS_Bits.Position (W));
      D    : constant Byte_Array := ETCS_Bits.Data (W);
   begin
      return U16 (Unsigned_16 (Bits))
             & D (D'First .. D'First + (Bits + 7) / 8 - 1)
             & (1 .. Extra => 0);
   end LTM_Of;

   --  The JRU records 7 of the last Take
   function Records_7 return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = JRU
           and then JRU_NID (I) = EVC_JRU_Messages.NID_Loop_Message
         then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Records_7;

   --  The last JRU record 7 of the last Take carries the user bits of the
   --  LTM input Payload whole (SUBSET-027 4.2.4.7)
   function Record_7_Is (Payload : Byte_Array) return Boolean is
      Bits : constant Natural :=
        Natural (Payload (Payload'First))
        + 256 * Natural (Payload (Payload'First + 1));
   begin
      for I in reverse 1 .. Rec_Count loop
         if Recs (I).Port = JRU
           and then JRU_NID (I) = EVC_JRU_Messages.NID_Loop_Message
         then
            declare
               P : constant Byte_Array :=
                 Out_Buf (Recs (I).First .. Recs (I).Last);
               B : constant Natural := EVC_JRU_Messages.Body_Bit (P);
            begin
               if P'Length * 8 < B + Bits then
                  return False;
               end if;
               for K in 0 .. Bits / 8 - 1 loop
                  if EVC_JRU_Messages.Get_Bits (P, B + 8 * K, 8)
                     /= Unsigned_64 (Payload (Payload'First + 2 + K))
                  then
                     return False;
                  end if;
               end loop;
               return True;
            end;
         end if;
      end loop;
      return False;
   end Record_7_Is;

   --  The payload given on the LTM port, a cycle, its outputs taken
   procedure Give (Payload : Byte_Array) is
   begin
      Input (LTM, Payload);
      EVC_Core.Tick (100);
      Take;
   end Give;

   procedure Scenario_Loop_Message is
      W       : Writer_T;
      Mode_0  : Mode_T;
      Refused : Natural;
   begin
      --  level 1 FS, the EOLM of the loop of the test read at 5 m (its
      --  area to 1005 m), so that the messages of that loop are accepted
      --  (3.4.5.2.1; the header's NID_C 64 is not the group's 123)
      Start_X;
      EVC_Test_EOLM.EOLM_Group (10, 5, NID_LOOP_Of_Test, 0, 1000, 3);
      Run_X (1_500, 100);
      Check (EVC_Loop.Stored, "loop: the EOLM of the loop stored");
      Check (not ETCS_Catalogue.Sent_By (ETCS_Catalogue.Track_P16)
                   (ETCS_Catalogue.Euroloop)
             and then ETCS_Catalogue.Sent_By (ETCS_Catalogue.Track_P12)
                        (ETCS_Catalogue.Euroloop),
             "loop: 7.4.2, the packet 16 is not sent by a loop, the 12 is");

      --  8.4.3.1: a message of 3.0 with a packet 12 and the packet 255
      Write_Header (W, 48);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      declare
         P : constant Byte_Array := LTM_Of (W);
      begin
         Input (LTM, P);
         Check (not EVC_Received.Has_Loop_Message,
                "loop: the message waits for the cycle");
         EVC_Core.Tick (100);
         Take;
         Check (Records_7 = 1 and then Record_7_Is (P),
                "loop: SUBSET-027 4.2.4.7, the record 7 with the message");
         Check (EVC_Received.Has_Loop_Message
                and then EVC_Received.Loop_Count (LM.Accepted) = 1
                and then EVC_Received.Loop_Packet_Count = 1
                and then EVC_Received.Loop_Packet (1).Kind
                         = ETCS_Catalogue.Track_P12
                and then EVC_Received.Loop_Header
                         = (Q_UPDOWN => 1, M_VERSION => 48, Q_MEDIA => 1,
                            NID_C => NID_C_Of_Test,
                            NID_LOOP => NID_LOOP_Of_Test),
                "loop: the message held with its header and its packet");
      end;
      EVC_Core.Tick (100);
      Take;
      Check (not EVC_Received.Has_Loop_Message and then Records_7 = 0,
             "loop: held for its cycle only, recorded once");

      --  B6084: Q_MEDIA 0, then Q_UPDOWN 0: read, not judged
      for Bad_Bit in 1 .. 2 loop
         ETCS_Bits.Clear (W);
         Write_Header (W, 48,
                       Q_UPDOWN => (if Bad_Bit = 2 then 0 else 1),
                       Q_MEDIA  => (if Bad_Bit = 1 then 0 else 1));
         Write_MA (W);
         ETCS_Bits.Write (W, 8, 255);
         Give (LTM_Of (W));
         Check (Records_7 = 1
                and then EVC_Received.Has_Loop_Message
                and then EVC_Received.Loop_Packet_Count = 1
                and then EVC_Received.Loop_Header.Q_MEDIA
                         = (if Bad_Bit = 1 then 0 else 1)
                and then EVC_Received.Loop_Header.Q_UPDOWN
                         = (if Bad_Bit = 2 then 0 else 1),
                "loop: B6084, "
                & (if Bad_Bit = 1 then "Q_MEDIA 0" else "Q_UPDOWN 0")
                & " read and not judged: recorded, held");
      end loop;

      --  3.17.3.6 c): 4.0, recorded, ignored, no reaction
      Mode_0 := EVC_Core.Mode;
      ETCS_Bits.Clear (W);
      Write_Header (W, 64);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Count (LM.Higher_Version) = 1
             and then EVC_Received.Loop_Header.M_VERSION = 64
             and then EVC_Core.Mode = Mode_0,
             "loop: 3.17.3.6 c), a message of 4.0 recorded, not held, "
             & "no reaction");

      --  3.17.3.11 a): an unknown packet of 3.1 passed over
      ETCS_Bits.Clear (W);
      Write_Header (W, 49);
      Write_Unknown (W, 155);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Packet_Count = 2
             and then EVC_Received.Loop_Packet (1).Kind
                      = ETCS_Catalogue.Unknown
             and then EVC_Received.Loop_Packet (2).Kind
                      = ETCS_Catalogue.Track_P12,
             "loop: 3.17.3.11 a), an unknown packet of 3.1 passed over, "
             & "the rest held");
      --  of 3.0: a packet number its version does not list (7.3.3.4)
      ETCS_Bits.Clear (W);
      Write_Header (W, 48);
      Write_Unknown (W, 155);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Count (LM.Unusable) = 1,
             "loop: 7.3.3.4, an unknown packet of 3.0: not held");

      --  7.4.2: a packet a loop does not send (packet 16, the
      --  repositioning information: Q_DIR, L_PACKET, Q_SCALE, L_SECTION)
      ETCS_Bits.Clear (W);
      Write_Header (W, 48);
      ETCS_Bits.Write (W, 8, 16);
      ETCS_Bits.Write (W, 2, 1);
      ETCS_Bits.Write (W, 13, 40);
      ETCS_Bits.Write (W, 2, 1);
      ETCS_Bits.Write (W, 15, 100);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Count (LM.Wrong_Sender) = 1,
             "loop: 7.4.2, a packet 16 from a loop: refused whole");

      --  the header cut, then no packet 255
      ETCS_Bits.Clear (W);
      ETCS_Bits.Write (W, 1, 1);
      ETCS_Bits.Write (W, 7, 48);
      ETCS_Bits.Write (W, 8, 0);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Count (LM.Truncated) = 1,
             "loop: a message cut in its header refused");
      ETCS_Bits.Clear (W);
      Write_Header (W, 48);
      Write_MA (W);
      Give (LTM_Of (W));
      Check (Records_7 = 1
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Received.Loop_Count (LM.No_End) = 1,
             "loop: a message without its packet 255 refused");

      --  the port: a count that disagrees with the bytes, none, too many
      Refused := EVC_Core.Rejected (LTM);
      ETCS_Bits.Clear (W);
      Write_Header (W, 48);
      Write_MA (W);
      ETCS_Bits.Write (W, 8, 255);
      Give (LTM_Of (W, Extra => 1));
      Give (U16 (0));
      Give (U16 (831) & (1 .. 104 => 0));
      Check (Records_7 = 0
             and then not EVC_Received.Has_Loop_Message
             and then EVC_Core.Rejected (LTM) = Refused + 3,
             "loop: a length the port refuses: not received, not recorded");

      --  6.5.2: a message of 2.0 with a packet 70 in its layout of 2.0,
      --  translated (EVC_Air_Gap): held
      declare
         P70 : V70.Packet_T;
         OK  : Boolean;
      begin
         P70.Q_DIR := 1;
         P70.Q_SCALE := 1;
         P70.Q_TRACKINIT := 0;
         P70.Has_D_SUITABILITY := True;
         P70.D_SUITABILITY := 100;
         P70.Q_SUITABILITY := 1;
         P70.Has_M_AXLELOADCAT := True;
         P70.M_AXLELOADCAT := 3;
         ETCS_Bits.Clear (W);
         Write_Header (W, 32);
         V70.Encode (P70, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Give (LTM_Of (W));
         Check (OK
                and then Records_7 = 1
                and then EVC_Received.Has_Loop_Message
                and then EVC_Received.Loop_Packet_Count = 1
                and then EVC_Received.Loop_Packet (1).Layout
                         /= ETCS_Catalogue.Current
                and then EVC_Received.Loop_Packet (1).NID = 70,
                "loop: a message of 2.0, its packet 70 in the translated "
                & "layout of 2.0: held");
      end;
      Check (EVC_Core.Mode = Mode_0,
             "loop: no message changed the mode");
   end Scenario_Loop_Message;

end EVC_Test_Loop;
