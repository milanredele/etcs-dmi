--  ETCS on-board (EVC)
--  The Euroloop message, SUBSET-026 8.4.3.
--
--  The LTM port delivers the user bits of one loop message (EVC_Ports):
--  the header of 8.4.3.1 (33 bits: Q_UPDOWN, M_VERSION, Q_MEDIA, NID_C,
--  NID_LOOP), the packets, packet 255 (7.4.2.39) and the bits after it,
--  which the receiver does not read.
--
--  Parse reads the header and indexes the packets without decoding them
--  into records (ETCS_Packet_Index, as ETCS_Telegram does for a balise
--  telegram): a message is kept as its bits plus the index, and a packet
--  is decoded on demand (Open_Packet, then the Decode of its package).
--  Decision (the user's, B6084): Q_UPDOWN and Q_MEDIA are read and kept
--  in the header, not judged: the medium and the direction are given by
--  the loop reader's own port, and neither bit can hold a spare value
--  (3.16.1.1.1). Rejected, by reason (Status_T), the message as a whole
--  (3.16.1.4; 3.16 gives no reaction to a loop message, so none is
--  applied):
--    - more user bits than LTM_Max_Bits, or the header or a packet going
--      past the end of the bits;
--    - M_VERSION with X above the highest X of this on-board, 3
--      (3.17.3.6 c): Higher_Version, the information ignored, no
--      reaction; M_VERSION outside the envelope of 6.4.2.2 otherwise
--      (X = 0, 1.2 .. 1.15, 2.4 .. 2.15): no chapter 6 rule interprets
--      it (3.17.3.6 a): inconsistent in the sense of 3.16.1.1;
--    - an L_PACKET shorter than the packet header, a known packet that
--      does not decode in its L_PACKET, no packet 255;
--    - a known packet with a spare value of a variable (3.16.1.1.1);
--    - a known packet that a loop does not transmit ("Transmitted by" of
--      7.4.2, 7.3.3.10).
--  The packets are read by the version of the header (3.17.3.6 a), b):
--  the packet list and the layouts of chapter 6, by the scan of a sender
--  Euroloop): a packet in the layout of 4.0.0 is indexed by its kind; one
--  in a layout of an older version is indexed with that layout and
--  counted (Old_Layouts), for its translation (EVC_Air_Gap); a packet the
--  version does not list is passed over by its L_PACKET and counted
--  (Unknown), packet 76 of X = 1 apart (Ignored, 6.6.3.1.1.1). Whether
--  an unknown packet or an untranslated layout makes the message
--  unusable (3.17.3.11 a), 7.3.3.4) is judged where it is kept
--  (EVC_Received: Unusable).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;         use ETCS_Bits;
with ETCS_Packet_Index; use ETCS_Packet_Index;
with ETCS_Variables;    use ETCS_Variables;
with EVC_Ports;

--  @req 3.17.3.6
package ETCS_Loop_Message
  with SPARK_Mode => On
is

   --  The user bits of a loop message at most (EVC_Ports)
   Max_Bits  : constant := EVC_Ports.LTM_Max_Bits;
   Max_Bytes : constant := (Max_Bits + 7) / 8;

   --  8.4.3.1
   Header_Bits : constant := 33;

   --  The most packets a message can hold: packets of 23 bits at least
   --  (the header of 7.3.3.2) between the header and packet 255
   Max_Packets : constant := (Max_Bits - Header_Bits - 8) / 23;

   type Header_T is record
      Q_UPDOWN  : Q_UPDOWN_T := 0;
      M_VERSION : M_VERSION_T := 0;
      Q_MEDIA   : Q_MEDIA_T := 0;
      NID_C     : NID_C_T := 0;
      NID_LOOP  : NID_LOOP_T := 0;
   end record;

   type Status_T is
     (Accepted,
      Too_Long,             -- more than Max_Bits, or Data too short
      Truncated,            -- the header or a packet goes past the end
      Higher_Version,       -- X above 3: ignored, no reaction (3.17.3.6 c)
      Unsupported_Version,  -- outside the envelope otherwise
      Packet_Structure,
      Too_Many_Packets,
      No_End,               -- no packet 255
      Invalid_Value,        -- a spare value (3.16.1.1.1)
      Wrong_Sender,         -- a packet a loop does not transmit
      Unusable);            -- judged by the store, never by Parse

   subtype Packet_Count_T is Natural range 0 .. Max_Packets;
   subtype Packet_Index_T is Positive range 1 .. Max_Packets;
   type Index_T is array (Packet_Index_T) of Entry_T;

   --  (every component has a default expression: (others => <>) of the
   --  type is built in place)
   type Message_T is record
      Header  : Header_T := (others => <>);
      Count   : Packet_Count_T := 0;
      Index   : Index_T := (others => No_Entry);
      --  packets of an NID_PACKET the version of the header does not
      --  list among them
      Unknown : Packet_Count_T := 0;
      --  packets in a layout of an older version (Layout of the index)
      Old_Layouts : Packet_Count_T := 0;
      --  packets not listed whose reception is no error, their content
      --  ignored (6.6.3.1.1.1: packet 76 of X = 1)
      Ignored : Packet_Count_T := 0;
      --  where packet 255 starts
      End_Bit : Bit_Count := 0;
      Bits    : Natural range 0 .. Max_Bits := 0;
      Data    : Byte_Array (1 .. Max_Bytes) := (others => 0);
   end record;

   --  Whether the header was read before the message was refused
   function Header_Read (S : Status_T) return Boolean is
     (S not in Too_Long | Truncated)
     with Post => (if S = Accepted then Header_Read'Result);

   --  The message of Bits bits held in Data from its first byte on,
   --  written into M (in place: the caller's store). The header is in M
   --  whenever it could be read; the index when Status is Accepted.
   --  Decision: as for a balise telegram, no composition rule of the
   --  trackside is judged (8.4.1.4): the packets are indexed in their
   --  order.
   --  @req 3.17.3.6 a), 3.17.3.6 b), 3.17.3.6 c)
   procedure Parse (Data   : Byte_Array;
                    Bits   : Natural;
                    M      : out Message_T;
                    Status : out Status_T)
     with Post => Status /= Unusable
                  and then (if Status = Accepted
                            then M.Bits = Bits
                                 and then (for all I in 1 .. M.Count =>
                                             M.Index (I).Length > 0
                                             and then M.Index (I).Offset
                                                      + M.Index (I).Length
                                                      <= M.End_Bit)
                                 and then M.End_Bit + 8 <= M.Bits);

   --  A reader on packet I of M, at its first bit, limited to its end
   procedure Open_Packet (M : Message_T; I : Positive; R : in out Reader)
     with Pre => I <= M.Count;

end ETCS_Loop_Message;
